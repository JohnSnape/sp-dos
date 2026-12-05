; ===========================================================================
; SP-DOS - fw\pixtext.asm
;
; SP-DOS's own text, for a resolution chosen with MODE -G.
;
; The firmware's text fits only the resolution the firmware chose itself:
; after a change its letters are in the wrong place, or not on the screen at
; all. So in a chosen resolution SP-DOS draws the letters, pixel by pixel.
; The routines in fw\console.asm come here when PxOn is 1.
;
;   px_font         take another typeface
;   px_start        switch to a resolution, with letters of some size
;   px_stop         go back to the firmware's resolution, and its text
;   px_write        print characters
;   px_clear        clear the screen
;   px_goto         move the cursor
;   px_covered      a program has drawn pixels over some of the text
;   px_others       the same for the screens that aren't pixels (a serial line)
;
; A letter has PxCellW x PxCellH pixels (8 x 16, unless a program brought a
; typeface of its own), or two, three... times that: its size (PxSize).
; Two tables hold a word for each place on the screen, the character and its
; color * 256: what should be there (PxWant), and what is (PxShown). Printing
; changes only PxWant, and px_flush then draws the places that differ. That
; makes scrolling quick: reading the screen's own memory is very slow on many
; PCs, so nothing is read back from it. The exception is a screen a program
; has drawn pixels on, which are in neither table (see px_scroll).
; ===========================================================================

section '.text' code executable readable

PX_COVERED      = 0                     ; PxShown: a program's pixels are there
PX_CURSOR       = 1                     ; PxShown: the cursor is
PX_OTHERS       = 4
PX_MIN_COLS     = 80                    ; SP-DOS's programs need this much
PX_MIN_ROWS     = 25

; @book-begin pxfont
; ---------------------------------------------------------------------------
; px_font: DOS_SETFONT. RCX = an FT_SIZE record (dos.inc), or 0 for SP-DOS's
; own typeface. The letters are copied, and used from the next px_start on.
; Carry set: ERR_BAD_NUMBER (a size that can't be used), ERR_NO_MEMORY.
; ---------------------------------------------------------------------------
px_font:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, rcx
        call    px_font_drop            ; one that was never used
        test    rbx, rbx
        jz      .own
        mov     rax, [rbx + FT.Width]
        mov     rdx, [rbx + FT.Height]
        lea     rcx, [rax - FONT_MIN_W]
        cmp     rcx, FONT_MAX_W - FONT_MIN_W
        ja      .bad
        lea     rcx, [rdx - FONT_MIN_H]
        cmp     rcx, FONT_MAX_H - FONT_MIN_H
        ja      .bad
        mov     [PxNewW], rax
        mov     [PxNewH], rdx
        add     eax, 7                  ; a line of a letter fills whole bytes
        shr     eax, 3
        imul    eax, edx
        shl     eax, 8                  ; 256 letters
        mov     esi, eax
        lea     rcx, [rax + 4095]
        shr     rcx, 12
        mov     [PxNewPages], rcx
        call    fw_alloc_pages
        jc      .out
        mov     [PxNewFont], rax
        mov     rdi, rax
        mov     ecx, esi
        mov     rsi, [rbx + FT.Letters]
        rep     movsb
        clc
        jmp     .out
.own:
        lea     rax, [PxOwnFont]
        mov     [PxNewFont], rax
        mov     qword [PxNewW], 8
        mov     qword [PxNewH], 16
        clc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_NUMBER
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; px_font_drop: forget the typeface that's waiting. Its memory is given back
; (SP-DOS's own has none: PxNewPages is 0).
px_font_drop:
        sub     rsp, 40
        mov     rdx, [PxNewPages]
        test    rdx, rdx
        jz      .none
        mov     rcx, [PxNewFont]
        call    fw_free_pages
.none:
        mov     qword [PxNewPages], 0
        mov     qword [PxNewFont], 0
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; px_start: DOS_SETGFX. RCX = a resolution's number (see gfx_mode_info),
; RDX = the size of the letters, or 0 for one that suits it. Clears the screen.
; Returns RAX = the size. Carry set: ERR_BAD_NUMBER (no such resolution, or it
; has no room for 80 x 25 letters of that size), or another error. Then nothing
; changes, and a typeface that was waiting is forgotten.
; ---------------------------------------------------------------------------
px_start:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 48
        mov     rbx, rcx                ; RBX = the resolution
        mov     rdi, rdx                ; RDI = the size
        mov     rax, [PxCellW]          ; the letters' width and height: of the
        mov     rdx, [PxCellH]          ; typeface in use, or the one waiting
        cmp     qword [PxNewFont], 0
        je      .cell
        mov     rax, [PxNewW]
        mov     rdx, [PxNewH]
.cell:
        mov     [rsp + 32], rax
        mov     [rsp + 40], rdx
        call    gfx_mode_info
        jc      .fail
        mov     rsi, rax                ; RSI = its width, R12 = its height
        mov     r12, rdx
        test    rdi, rdi
        jnz     .sized
        mov     rcx, [rsp + 40]         ; the largest with 30 rows...
        imul    rcx, rcx, 30
        mov     rax, r12
        xor     edx, edx
        div     rcx
        mov     rdi, rax
        mov     rcx, [rsp + 32]         ; ...and 80 columns
        imul    rcx, rcx, 80
        mov     rax, rsi
        xor     edx, edx
        div     rcx
        cmp     rdi, rax
        cmova   rdi, rax
        test    rdi, rdi
        jnz     .sized
        inc     rdi
.sized:
        cmp     rdi, 64
        ja      .bad
        mov     rcx, rdi
        imul    rcx, [rsp + 32]
        mov     rax, rsi
        xor     edx, edx
        div     rcx
        mov     r13, rax                ; R13 = columns
        mov     rcx, rdi
        imul    rcx, [rsp + 40]
        mov     rax, r12
        xor     edx, edx
        div     rcx
        mov     r14, rax                ; R14 = rows
        cmp     r13, PX_MIN_COLS
        jb      .bad
        cmp     r14, PX_MIN_ROWS
        jb      .bad

        ; Memory: the two tables, two words for each row (see px_mark), and
        ; the pixels of one row of letters.
        mov     rcx, r13
        imul    rcx, r14
        lea     rcx, [rcx + r14]
        shl     rcx, 2
        mov     rax, rsi
        imul    rax, rdi
        imul    rax, [rsp + 40]
        shl     rax, 2
        lea     rcx, [rcx + rax + 4095 + 64]
        shr     rcx, 12
        mov     r15, rcx
        call    fw_alloc_pages
        jc      .fail
        xchg    rax, rbx                ; RBX = the memory, RAX = the resolution
        mov     [PxNumber], rax
        cmp     byte [PxOn], 0
        jne     .switch
        call    gfx_mode_now
        mov     [PxBefore], rax         ; the firmware's own
.switch:
        mov     rcx, [PxNumber]
        call    gfx_set_mode
        jnc     .set
        mov     rsi, rax
        mov     rcx, rbx
        mov     rdx, r15
        call    fw_free_pages
        mov     rax, rsi
        jmp     .fail
.set:
        cmp     byte [PxOn], 0
        je      .first
        mov     rcx, [PxMemory]         ; a resolution after another one
        mov     rdx, [PxPages]
        call    fw_free_pages
        jmp     .tables
.first:
        mov     rax, [ConOut]           ; go on with the firmware's colors
        mov     rax, [rax + TEXT_OUTPUT.Mode]
        mov     eax, [rax + OUTPUT_MODE.Attribute]
        mov     [PxColor], rax
        call    px_find_others
.tables:
        cmp     qword [PxNewFont], 0
        je      .same_font
        mov     rdx, [PxFontPages]      ; the typeface that was waiting
        test    rdx, rdx
        jz      .take
        mov     rcx, [PxFont]
        call    fw_free_pages
.take:
        mov     rax, [PxNewFont]
        mov     [PxFont], rax
        mov     rax, [PxNewPages]
        mov     [PxFontPages], rax
        mov     qword [PxNewFont], 0
        mov     qword [PxNewPages], 0
        mov     rax, [rsp + 32]
        mov     [PxCellW], rax
        add     eax, 7
        shr     eax, 3
        mov     [PxCellBytes], rax
        mov     rax, [rsp + 40]
        mov     [PxCellH], rax
.same_font:
        mov     [PxMemory], rbx
        mov     [PxPages], r15
        mov     [PxWidth], rsi
        mov     [PxHeight], r12
        mov     [PxSize], rdi
        mov     [ScreenCols], r13
        mov     [ScreenRows], r14
        mov     rcx, r13
        imul    rcx, r14
        add     rcx, rcx                ; the size of a table
        mov     [PxWant], rbx
        add     rbx, rcx
        mov     [PxShown], rbx
        add     rbx, rcx
        mov     [PxDirty], rbx
        lea     rbx, [rbx + r14 * 4 + 63]
        and     rbx, -64
        mov     [PxLine], rbx
        mov     byte [PxOn], 1
        call    con_clear               ; (the other screens too)
        mov     rax, rdi
        clc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_NUMBER
.fail:
        mov     rbx, rax
        call    px_font_drop
        mov     rax, rbx
        stc
.out:
        lea     rsp, [rsp + 48]
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; px_stop: back to the firmware's resolution. con_set_mode, which calls this,
; then sets a text mode, so the firmware draws its screen afresh.
; ---------------------------------------------------------------------------
px_stop:
        sub     rsp, 40
        cmp     byte [PxOn], 0
        je      .out
        mov     byte [PxOn], 0
        mov     rcx, [PxMemory]
        mov     rdx, [PxPages]
        call    fw_free_pages
        mov     rcx, [PxBefore]
        call    gfx_set_mode
        mov     rcx, [PxColor]
        call    con_color
.out:
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; px_write: print RDX characters starting at RCX.
; ---------------------------------------------------------------------------
px_write:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        mov     rdi, rdx
        call    px_cursor_off
.next:
        test    rdi, rdi
        jz      .done
        movzx   ebx, byte [rsi]
        inc     rsi
        dec     rdi
        cmp     ebx, ' '
        jb      .control
        mov     bh, byte [PxColor]
        mov     rcx, [PxRow]
        mov     rdx, [PxCol]
        mov     rax, rcx
        imul    rax, [ScreenCols]
        add     rax, rdx
        mov     r8, [PxWant]
        mov     [r8 + rax * 2], bx
        mov     r8, rdx
        call    px_mark
        inc     qword [PxCol]
        mov     rax, [PxCol]
        cmp     rax, [ScreenCols]
        jb      .next
.newline:                               ; (also after the last column)
        mov     qword [PxCol], 0
        mov     rax, [PxRow]
        inc     rax
        cmp     rax, [ScreenRows]
        jae     .scroll
        mov     [PxRow], rax
        jmp     .next
.scroll:
        call    px_scroll
        jmp     .next
.control:
        cmp     ebx, 10
        je      .newline
        cmp     ebx, 13
        je      .return
        cmp     ebx, 8
        jne     .next                   ; nothing to see for the others
        cmp     qword [PxCol], 0
        je      .next
        dec     qword [PxCol]
        jmp     .next
.return:
        mov     qword [PxCol], 0
        jmp     .next
.done:
        call    px_flush
        call    px_cursor_on
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; px_mark: row RCX has changed, from column RDX to column R8. Changes RAX, R9.
; Each row has two words in PxDirty: its first changed column, and the one
; after its last. Equal means no change.
px_mark:
        mov     r9, [PxDirty]
        lea     r9, [r9 + rcx * 4]
        mov     ax, [r9]
        cmp     ax, [r9 + 2]
        jne     .wider
        mov     [r9], dx
        lea     eax, [r8 + 1]
        mov     [r9 + 2], ax
        ret
.wider:
        cmp     dx, ax
        jae     .right
        mov     [r9], dx
.right:
        lea     eax, [r8 + 1]
        cmp     ax, [r9 + 2]
        jbe     .out
        mov     [r9 + 2], ax
.out:
        ret

; ---------------------------------------------------------------------------
; px_scroll: everything moves up a row. With letters only, moving PxWant is
; enough: px_flush finds what differs. If a program's pixels are on the
; screen too, they have to move with the letters, and the screen's own memory
; is the only place they are.
; ---------------------------------------------------------------------------
px_scroll:
        push    rsi
        push    rdi
        push    rbx
        sub     rsp, 80
        cmp     qword [PxCover], 0
        je      .letters
        call    px_flush
        dec     qword [PxCover]         ; the lowest of them goes up too
        mov     r10, [PxSize]
        imul    r10, [PxCellH]          ; R10 = the height of a row
        mov     rax, [ScreenRows]
        dec     rax
        imul    rax, r10
        mov     rbx, [Graphics]
        uefi    [rbx + GRAPHICS.Blt], rbx, 0, BLT_MOVE, 0, r10, 0, 0, [PxWidth], rax, 0
        mov     rdi, [PxShown]
        call    .up
        xor     eax, eax                ; (PX_COVERED: so the new row is drawn)
        rep     stosw
        jmp     .want
.letters:
        mov     rbx, [ScreenRows]
.mark:
        dec     rbx
        mov     rcx, rbx
        xor     edx, edx
        mov     r8, [ScreenCols]
        dec     r8
        call    px_mark
        test    rbx, rbx
        jnz     .mark
.want:
        mov     rdi, [PxWant]
        call    .up
        mov     ah, byte [PxColor]
        mov     al, ' '
        rep     stosw
        mov     rcx, [ScreenRows]
        dec     rcx
        xor     edx, edx
        mov     r8, [ScreenCols]
        dec     r8
        call    px_mark
        add     rsp, 80
        pop     rbx
        pop     rdi
        pop     rsi
        ret
; .up: move the table at RDI up a row. After it RDI = the last row, RCX = how
; many words are in it.
.up:
        mov     rdx, [ScreenCols]
        lea     rsi, [rdi + rdx * 2]
        mov     rcx, [ScreenRows]
        dec     rcx
        imul    rcx, rdx
        rep     movsw
        mov     rcx, rdx
        ret

; @book-begin pxflush
; ---------------------------------------------------------------------------
; px_flush: draw every changed place that doesn't look right yet.
; ---------------------------------------------------------------------------
px_flush:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        xor     ebx, ebx                ; RBX = the row
.row:
        mov     rax, [PxDirty]
        lea     rax, [rax + rbx * 4]
        movzx   edx, word [rax]         ; from RDX...
        movzx   r8d, word [rax + 2]     ; ...to before R8
        mov     dword [rax], 0
        cmp     edx, r8d
        je      .next
        mov     rax, rbx
        imul    rax, [ScreenCols]
        add     rax, rax
        mov     rsi, [PxWant]
        add     rsi, rax
        mov     rdi, [PxShown]
        add     rdi, rax
.left:
        mov     ax, [rsi + rdx * 2]     ; skip what's right, on the left...
        cmp     ax, [rdi + rdx * 2]
        jne     .right
        inc     edx
        cmp     edx, r8d
        jb      .left
        jmp     .next
.right:
        mov     ax, [rsi + r8 * 2 - 2]  ; ...and on the right
        cmp     ax, [rdi + r8 * 2 - 2]
        jne     .draw
        dec     r8d
        jmp     .right
.draw:
        mov     rcx, rbx
        xor     r9d, r9d
        call    px_draw
.next:
        inc     rbx
        cmp     rbx, [ScreenRows]
        jb      .row
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin pxdraw
; ---------------------------------------------------------------------------
; px_draw: draw the letters of row RCX, from column RDX to before column R8.
; R9 = 1: with the cursor, a line under the letter.
; ---------------------------------------------------------------------------
px_draw:
        push    rbx
        push    rsi
        push    rdi
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 104
        mov     [rsp + 80], rcx         ; the row, the first column, and how
        mov     [rsp + 88], rdx         ; many letters
        sub     r8, rdx
        mov     [rsp + 96], r8
        mov     r12, rcx
        imul    r12, [ScreenCols]
        add     r12, rdx
        add     r12, r12                ; R12 = where they are in the tables
        mov     r14, [PxWidth]
        shl     r14, 2                  ; R14 = bytes in a line of pixels
        mov     r15, r14
        imul    r15, [PxSize]           ; R15 = bytes in a line of a letter's
        xor     r13d, r13d              ; R13 = the letter: 0, 1, 2...
.letter:
        mov     rax, [PxWant]
        add     rax, r12
        movzx   eax, word [rax + r13 * 2]
        mov     edx, eax
        shr     edx, 8                  ; its colors
        movzx   esi, al
        imul    rsi, [PxCellH]
        imul    rsi, [PxCellBytes]
        add     rsi, [PxFont]           ; RSI = the letter in the typeface
        mov     eax, edx
        and     eax, 15
        shr     edx, 4
        lea     r10, [PxPalette]
        mov     r8d, [r10 + rax * 4]    ; R8D = the letter's color
        mov     r10d, [r10 + rdx * 4]   ; R10D = the color behind it
        mov     rbx, r13
        imul    rbx, [PxSize]
        imul    rbx, [PxCellW]
        shl     rbx, 2
        add     rbx, [PxLine]           ; RBX = where its pixels go
        xor     ebp, ebp                ; EBP = the line in the letter
.line:
        xor     edx, edx                ; EDX = its pixels, the leftmost in
        mov     ecx, dword [PxCellBytes]      ; the highest bit
        mov     r11d, 32
.byte:
        shl     edx, 8
        movzx   eax, byte [rsi]
        or      edx, eax
        inc     rsi
        sub     r11d, 8
        dec     ecx
        jnz     .byte
        mov     ecx, r11d
        shl     edx, cl
        test    r9d, r9d                ; the cursor is the last lines: one in
        jz      .bits                   ; eight
        mov     ecx, dword [PxCellH]
        mov     eax, ecx
        shr     eax, 3
        sub     ecx, eax
        cmp     ebp, ecx
        jb      .bits
        or      edx, -1
.bits:
        mov     rdi, rbx
        mov     r11d, dword [PxCellW]
.bit:
        mov     eax, r10d
        add     edx, edx                ; the next bit goes to the carry...
        cmovc   eax, r8d                ; ...and chooses the color
        mov     rcx, [PxSize]
        rep     stosd
        dec     r11d
        jnz     .bit
        add     rbx, r15
        inc     ebp
        cmp     ebp, dword [PxCellH]
        jb      .line
        mov     rax, [PxWant]           ; this one is right now
        add     rax, r12
        mov     dx, [rax + r13 * 2]
        mov     rax, [PxShown]
        add     rax, r12
        mov     [rax + r13 * 2], dx
        inc     r13
        cmp     r13, [rsp + 96]
        jb      .letter

        ; For a size above 1, each line of pixels is there size times.
        mov     rbx, [rsp + 96]
        imul    rbx, [PxSize]
        imul    rbx, [PxCellW]          ; RBX = how many pixels wide it is
        mov     rdx, [PxLine]
        mov     ebp, dword [PxCellH]
.double:
        mov     r8, [PxSize]
        lea     rdi, [rdx + r14]
.again:
        dec     r8
        jz      .doubled
        mov     rsi, rdx
        mov     rcx, rbx
        mov     rax, rdi
        rep     movsd
        lea     rdi, [rax + r14]
        jmp     .again
.doubled:
        add     rdx, r15
        dec     ebp
        jnz     .double

        mov     r10, [PxSize]
        mov     rsi, [rsp + 88]         ; RSI = how far from the left
        imul    rsi, r10
        imul    rsi, [PxCellW]
        imul    r10, [PxCellH]          ; R10 = the height
        mov     rdi, [rsp + 80]
        imul    rdi, r10                ; RDI = how far from the top
        mov     rax, [Graphics]
        uefi    [rax + GRAPHICS.Blt], rax, [PxLine], BLT_DRAW, 0, 0, rsi, rdi, rbx, r10, r14
        add     rsp, 104
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; px_cursor_on, px_cursor_off: draw the cursor where the next character goes,
; and take it away again.
; ---------------------------------------------------------------------------
px_cursor_on:
        sub     rsp, 40
        mov     rcx, [PxRow]
        mov     rdx, [PxCol]
        mov     [PxCurRow], rcx
        mov     [PxCurCol], rdx
        lea     r8, [rdx + 1]
        mov     r9d, 1
        call    px_draw
        call    px_cursor_at
        mov     word [rax], PX_CURSOR
        add     rsp, 40
        ret

px_cursor_off:
        sub     rsp, 40
        call    px_cursor_at
        cmp     word [rax], PX_CURSOR   ; (or a program has drawn over it)
        jne     .out
        mov     rcx, [PxCurRow]
        mov     rdx, [PxCurCol]
        lea     r8, [rdx + 1]
        xor     r9d, r9d
        call    px_draw
.out:
        add     rsp, 40
        ret

; px_cursor_at: RAX = the address of the cursor's word in PxShown.
px_cursor_at:
        mov     rax, [PxCurRow]
        imul    rax, [ScreenCols]
        add     rax, [PxCurCol]
        add     rax, rax
        add     rax, [PxShown]
        ret

; ---------------------------------------------------------------------------
; px_goto: RCX = column, RDX = row. A place that isn't there changes nothing,
; as with the firmware.
; ---------------------------------------------------------------------------
px_goto:
        sub     rsp, 40
        cmp     rcx, [ScreenCols]
        jae     .out
        cmp     rdx, [ScreenRows]
        jae     .out
        mov     [PxCol], rcx
        mov     [PxRow], rdx
        call    px_cursor_off
        call    px_cursor_on
.out:
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; px_clear: the whole screen in the color behind the letters.
; ---------------------------------------------------------------------------
px_clear:
        push    rdi
        sub     rsp, 80
        mov     rcx, [ScreenCols]
        imul    rcx, [ScreenRows]
        mov     rdx, rcx
        mov     ah, byte [PxColor]
        mov     al, ' '
        mov     rdi, [PxWant]
        rep     stosw
        mov     rcx, rdx
        mov     rdi, [PxShown]
        rep     stosw
        mov     rcx, [ScreenRows]
        mov     rdi, [PxDirty]
        xor     eax, eax
        rep     stosd
        mov     [PxCover], rax
        mov     [PxCol], rax
        mov     [PxRow], rax
        mov     rax, [PxColor]
        shr     eax, 4
        and     eax, 15
        lea     rdx, [PxPalette]
        lea     rdx, [rdx + rax * 4]
        mov     rax, [Graphics]
        uefi    [rax + GRAPHICS.Blt], rax, rdx, BLT_FILL, 0, 0, 0, 0, [PxWidth], [PxHeight], 0
        call    px_cursor_on
        add     rsp, 80
        pop     rdi
        ret

; ---------------------------------------------------------------------------
; px_covered: RCX = a BL_SIZE record DOS_BLT has drawn. The letters under it
; aren't on the screen any more. They stay away until something is printed
; there again, or the screen is cleared.
; ---------------------------------------------------------------------------
px_covered:
        push    rsi
        push    rdi
        push    rbx
        cmp     qword [rcx + BL.Width], 0
        je      .out
        cmp     qword [rcx + BL.Height], 0
        je      .out
        mov     r8, [PxSize]
        imul    r8, [PxCellW]           ; R8 = the width of a letter
        xor     edx, edx
        mov     rax, [rcx + BL.X]
        div     r8
        mov     rsi, rax                ; RSI = the first column
        xor     edx, edx
        mov     rax, [rcx + BL.X]
        add     rax, [rcx + BL.Width]
        dec     rax
        div     r8
        inc     rax
        cmp     rax, [ScreenCols]       ; (some pixels on the right and at the
        cmova   rax, [ScreenCols]       ; bottom may be in no letter)
        sub     rax, rsi
        jbe     .out
        mov     rbx, rax                ; RBX = how many
        mov     r8, [PxSize]
        imul    r8, [PxCellH]           ; R8 = the height of a letter
        xor     edx, edx
        mov     rax, [rcx + BL.Y]
        div     r8
        mov     r9, rax                 ; R9 = the first row
        xor     edx, edx
        mov     rax, [rcx + BL.Y]
        add     rax, [rcx + BL.Height]
        dec     rax
        div     r8
        inc     rax                     ; RAX = the one after the last
        cmp     rax, [ScreenRows]
        cmova   rax, [ScreenRows]
        cmp     r9, rax
        jae     .out
        cmp     rax, [PxCover]
        jbe     .rows
        mov     [PxCover], rax
.rows:
        mov     rdi, r9
        imul    rdi, [ScreenCols]
        add     rdi, rsi
        add     rdi, rdi
        add     rdi, [PxShown]
        mov     rcx, rbx
        mov     rdx, rax
        xor     eax, eax                ; PX_COVERED
        rep     stosw
        mov     rax, rdx
        inc     r9
        cmp     r9, rax
        jb      .rows
.out:
        pop     rbx
        pop     rdi
        pop     rsi
        ret

; ---------------------------------------------------------------------------
; px_find_others: the firmware sends its text to every screen it has, and one
; of them may be a serial line. Those still get SP-DOS's text. They are the
; text outputs without pixels, and without the firmware's two names for "all
; of them" (the console, and the one for errors).
; ---------------------------------------------------------------------------
px_find_others:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 64
        mov     qword [PxOtherN], 0
        mov     qword [rsp + 40], 0
        mov     qword [rsp + 48], 0
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.LocateHandleBuffer], BY_PROTOCOL, addr TextOutGuid, 0, addr rsp + 40, addr rsp + 48
        test    rax, rax
        js      .out
        mov     rsi, [rsp + 48]
        mov     rdi, [rsp + 40]
        xor     ebx, ebx
.next:
        cmp     rbx, rdi
        jae     .free
        mov     rcx, [rsi + rbx * 8]
        inc     rbx
        mov     rax, [SystemTable]
        cmp     rcx, [rax + SYSTEM_TABLE.ConOutHandle]
        je      .next
        cmp     rcx, [rax + SYSTEM_TABLE.StdErrHandle]
        je      .next
        mov     [rsp + 56], rcx
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.HandleProtocol], rcx, addr GraphicsGuid, addr rsp + 40
        test    rax, rax
        jns     .next
        mov     rcx, [rsp + 56]
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.HandleProtocol], rcx, addr TextOutGuid, addr rsp + 40
        test    rax, rax
        js      .next
        mov     rax, [PxOtherN]
        cmp     rax, PX_OTHERS
        jae     .free
        mov     rcx, [rsp + 40]
        cmp     rcx, [ConOut]
        je      .next
        lea     rdx, [PxOther]
        mov     [rdx + rax * 8], rcx
        inc     qword [PxOtherN]
        jmp     .next
.free:
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.FreePool], rsi
.out:
        add     rsp, 64
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; px_others: RCX = a routine's place in TEXT_OUTPUT, RDX and R8 = what it
; takes. Calls it for each of the others.
; ---------------------------------------------------------------------------
px_others:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx
        mov     rdi, rdx
        mov     r12, r8
        xor     ebx, ebx
.next:
        cmp     rbx, [PxOtherN]
        jae     .out
        lea     rax, [PxOther]
        mov     rcx, [rax + rbx * 8]
        mov     rdx, rdi
        mov     r8, r12
        call    qword [rcx + rsi]
        inc     rbx
        jmp     .next
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

section '.data' data readable writeable

; The PC's sixteen colors, 0x00RRGGBB.
align 4
PxPalette       dd      0x000000, 0x0000AA, 0x00AA00, 0x00AAAA
                dd      0xAA0000, 0xAA00AA, 0xAA5500, 0xAAAAAA
                dd      0x555555, 0x5555FF, 0x55FF55, 0x55FFFF
                dd      0xFF5555, 0xFF55FF, 0xFFFF55, 0xFFFFFF

; SP-DOS's own typeface: 256 letters (Windows-1252, as everywhere in SP-DOS) of 16 bytes,
; a byte for each line and a bit for each pixel. Most are the PC's own letters
; as QB64 Phoenix Edition has them (MIT license: see docs\BASIC.SPW), put in
; SP-DOS's order. The ones the PC never had were drawn for SP-DOS.
PxOwnFont:      file    'font.bin'

; EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL
TextOutGuid     dd 0x387477C2
                dw 0x69C7, 0x11D2
                db 0x8E, 0x39, 0x00, 0xA0, 0xC9, 0x69, 0x72, 0x3B

align 8
PxOn            dq      0               ; 1: SP-DOS draws the text
PxNumber        dq      0               ; the resolution's number
PxBefore        dq      0               ; the firmware's own one's
PxMemory        dq      0
PxPages         dq      0
PxWidth         dq      0               ; in pixels
PxHeight        dq      0
PxSize          dq      1               ; the letters: this many times their size
PxFont          dq      PxOwnFont       ; the typeface in use: its letters,
PxFontPages     dq      0               ; their memory (0: SP-DOS's own),
PxCellW         dq      8               ; the width and height of each,
PxCellH         dq      16
PxCellBytes     dq      1               ; and the bytes in a line of one
PxNewFont       dq      0               ; the same for the next px_start, or 0
PxNewPages      dq      0
PxNewW          dq      0
PxNewH          dq      0
PxColor         dq      7
PxCol           dq      0               ; where the next character goes
PxRow           dq      0
PxCurCol        dq      0               ; where the cursor was drawn
PxCurRow        dq      0
PxCover         dq      0               ; a program's pixels are above this row
PxWant          dq      0               ; what should be on the screen
PxShown         dq      0               ; what is
PxDirty         dq      0               ; each row's changed part
PxLine          dq      0               ; the pixels of a row of letters
PxOtherN        dq      0
PxOther         rq      PX_OTHERS
