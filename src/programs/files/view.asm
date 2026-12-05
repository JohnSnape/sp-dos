; ===========================================================================
; SP-DOS - programs\files\view.asm
;
; FILES: the viewer (F3). The whole file is read into memory, and shown from
; ViewTop on, as text (long lines go on in the next row) or as hexadecimal,
; 16 bytes to a row.
;
;   view_file       show a file, and follow the keys
;   view_next       where the next row starts
;   view_before     where the row before starts
; ===========================================================================

C_VIEW          = 0x07
C_FOUND         = 0x70
HEX_ROW         = 16

; ---------------------------------------------------------------------------
; view_file: RCX = a pathname. Carry set, with Msg, if it can't be read.
; ---------------------------------------------------------------------------
view_file:
        keep    rbx, rsi, rdi, r12
        mov     rsi, rcx
        dos     DOS_FILEINFO, rsi, addr Info
        jc      .error
        mov     rdi, qword [Info + FI.Size]   ; RDI = its size
        lea     rcx, [rdi + 16]
        dos     DOS_ALLOC, rcx
        jc      .error
        mov     [ViewBuf], rax
        dos     DOS_OPEN, rsi, OPEN_READ
        jc      .free_error
        mov     rbx, rax                ; RBX = the file
        xor     r12d, r12d              ; R12 = bytes read
.read:
        mov     rdx, [ViewBuf]
        add     rdx, r12
        mov     r8, rdi
        sub     r8, r12
        jz      .read_all
        dos     DOS_READ, rbx, rdx, r8
        jc      .read_error
        test    rax, rax
        jz      .read_all
        add     r12, rax
        jmp     .read
.read_all:
        dos     DOS_CLOSE, rbx
        mov     [ViewLen], r12
        mov     [ViewName], rsi
        mov     qword [ViewTop], 0
        mov     qword [ViewHit], -1
        mov     qword [Msg], 0
        mov     byte [ViewHex], 0
        mov     rcx, [ViewBuf]          ; a 0 in the first 1,000 bytes: it
        mov     rdx, r12                ; isn't text, so start in hexadecimal
        cmp     rdx, 1000
        jbe     .look
        mov     edx, 1000
.look:
        test    rdx, rdx
        jz      .key
        dec     rdx
        cmp     byte [rcx + rdx], 0
        jne     .look
        mov     byte [ViewHex], 1

.key:
        call    view_draw
        call    scr_show
        mov     rdx, [Rows]
        dec     rdx
        dos     DOS_GOTO, 0, rdx
        dos     DOS_GETKEY
        mov     qword [Msg], 0
        mov     ecx, eax
        shr     ecx, 16
        movzx   eax, ax
        test    ecx, ecx
        jnz     .special
        cmp     al, 'A'
        jb      .plain
        cmp     al, 'Z'
        ja      .plain
        or      al, 0x20
.plain:
        cmp     al, ' '
        je      .page_down
        cmp     al, 13
        je      .down
        cmp     al, 'h'
        je      .hex
        cmp     al, 'f'
        je      .find
        cmp     al, 6                   ; Ctrl-F
        je      .find
        cmp     al, 'n'
        je      .again
        cmp     al, 'q'
        je      .close
        jmp     .key
.special:
        cmp     ecx, K_ESC
        je      .close
        cmp     ecx, K_F3
        je      .again
        cmp     ecx, K_F10
        je      .close
        cmp     ecx, K_UP
        je      .up
        cmp     ecx, K_DOWN
        je      .down
        cmp     ecx, K_PAGE_UP
        je      .page_up
        cmp     ecx, K_PAGE_DOWN
        je      .page_down
        cmp     ecx, K_HOME
        je      .home
        cmp     ecx, K_END
        je      .end
        jmp     .key
.up:
        mov     rcx, [ViewTop]
        call    view_before
        mov     [ViewTop], rax
        jmp     .key
.down:
        mov     ebx, 1
        jmp     .forward
.page_down:
        mov     rbx, [Rows]
        sub     rbx, 2
.forward:
        mov     rcx, [ViewTop]
        call    view_next
        cmp     rax, [ViewLen]          ; (the last row stays in sight)
        jae     .key
        mov     [ViewTop], rax
        dec     rbx
        jnz     .forward
        jmp     .key
.end:
        mov     rax, [ViewLen]
        mov     [ViewTop], rax
        mov     rbx, [Rows]
        dec     rbx
        jmp     .back
.page_up:
        mov     rbx, [Rows]
        sub     rbx, 2
.back:
        mov     rcx, [ViewTop]
        call    view_before
        mov     [ViewTop], rax
        dec     rbx
        jnz     .back
        jmp     .key
.home:
        mov     qword [ViewTop], 0
        jmp     .key
.hex:
        xor     byte [ViewHex], 1
        cmp     byte [ViewHex], 0
        je      .to_text
        and     qword [ViewTop], -HEX_ROW
        jmp     .key
.to_text:
        mov     rcx, [ViewTop]          ; the start of the row it's in
        call    view_row_of
        mov     [ViewTop], rax
        jmp     .key
.find:
        lea     rcx, [AskBuf]
        lea     rdx, [FindText]
        call    str_copy
        lea     rcx, [t_find]
        call    ask_line
        jc      .key
        lea     rcx, [FindText]
        lea     rdx, [AskBuf]
        call    str_copy
        mov     qword [ViewHit], -1
.again:
        cmp     byte [FindText], 0
        je      .find
        mov     rcx, [ViewHit]
        inc     rcx
        jnz     .from
        mov     rcx, [ViewTop]
.from:
        call    view_search
        jc      .not_found
        mov     [ViewHit], rax
        mov     rcx, rax
        call    view_row_of
        mov     [ViewTop], rax
        jmp     .key
.not_found:
        mov     qword [ViewHit], -1
        lea     rax, [t_notfound]
        mov     [Msg], rax
        jmp     .key

.close:
        dos     DOS_FREE, [ViewBuf]
        mov     qword [Msg], 0
        clc
        jmp     .out
.read_error:
        mov     r12, rax
        dos     DOS_CLOSE, rbx
        mov     rax, r12
.free_error:
        mov     r12, rax
        dos     DOS_FREE, [ViewBuf]
        mov     rax, r12
.error:
        dos     DOS_ERRMSG, rax
        mov     [Msg], rax
        stc
.out:
        give    rbx, rsi, rdi, r12
        ret

; view_search: RCX = where to start. Looks for FindText; upper and lower case
; don't matter. Returns RAX = where it is, or carry set. It's in ViewHit's
; terms: a distance into the file.
view_search:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        lea     rcx, [FindText]
        call    str_len
        mov     [FindLen], rax
        mov     rdi, [ViewLen]
        sub     rdi, rax                ; RDI = the last place it fits
        jc      .no
.place:
        cmp     rsi, rdi
        ja      .no
        mov     rbx, [ViewBuf]
        add     rbx, rsi
        lea     rdx, [FindText]
.letter:
        mov     cl, [rdx]
        test    cl, cl
        jz      .yes
        call    char_upper
        mov     r8b, al
        mov     cl, [rbx]
        call    char_upper
        cmp     al, r8b
        jne     .next
        inc     rbx
        inc     rdx
        jmp     .letter
.next:
        inc     rsi
        jmp     .place
.yes:
        mov     rax, rsi
        clc
        jmp     .out
.no:
        stc
.out:
        give    rbx, rsi, rdi
        ret

; ---------------------------------------------------------------------------
; view_next: RCX = where a row starts. Returns RAX = where the next one does
; (the end of the file, if it's the last).
; ---------------------------------------------------------------------------
view_next:
        cmp     byte [ViewHex], 0
        je      .text
        lea     rax, [rcx + HEX_ROW]
        cmp     rax, [ViewLen]
        jbe     .out
        mov     rax, [ViewLen]
.out:
        ret
.text:
        push    rbx
        mov     rax, rcx
        mov     rbx, [ViewBuf]
        mov     r9, [Cols]
        dec     r9                      ; R9 = how wide the screen is
        xor     r8d, r8d                ; R8 = the column
.char:
        cmp     rax, [ViewLen]
        jae     .done
        mov     dl, [rbx + rax]
        cmp     dl, 10
        je      .line
        cmp     dl, 13
        je      .nothing                ; (carriage returns take no room)
        cmp     dl, 9
        jne     .one
        or      r8, 7                   ; a tab: to the next multiple of 8
.one:
        cmp     r8, r9
        jae     .done                   ; the row is full
        inc     r8
.nothing:
        inc     rax
        jmp     .char
.line:
        inc     rax
.done:
        cmp     rax, rcx                ; (always go on, even if a tab
        jne     .moved                  ; doesn't fit a very narrow screen)
        cmp     rax, [ViewLen]
        jae     .moved
        inc     rax
.moved:
        pop     rbx
        ret

; view_before: RCX = where a row starts. Returns RAX = where the one before it
; does, or 0.
view_before:
        test    rcx, rcx
        jz      .first
        dec     rcx
        cmp     byte [ViewHex], 0
        je      view_row_of
        mov     rax, rcx
        and     rax, -HEX_ROW
        ret
.first:
        xor     eax, eax
        ret

; view_row_of: RCX = a place in the file. Returns RAX = where the row it's in
; starts: go back to the start of the line (not farther than 64 KB, for files
; that aren't text), then forward a row at a time.
view_row_of:
        keep    rbx, rsi
        cmp     byte [ViewHex], 0
        je      .text
        mov     rax, rcx
        and     rax, -HEX_ROW
        jmp     .out
.text:
        mov     rbx, rcx
        mov     rdx, [ViewBuf]
        mov     eax, 65536
.back:
        test    rcx, rcx
        jz      .line
        cmp     byte [rdx + rcx - 1], 10
        je      .line
        dec     rcx
        dec     eax
        jnz     .back
.line:
        mov     rsi, rcx
        call    view_next
        cmp     rax, rbx
        ja      .this
        cmp     rax, [ViewLen]
        jae     .this
        mov     rcx, rax
        jmp     .line
.this:
        mov     rax, rsi
.out:
        give    rbx, rsi
        ret

; ---------------------------------------------------------------------------
; view_draw: the rows, and the bar at the bottom.
; ---------------------------------------------------------------------------
view_draw:
        keep    rbx, rsi, rdi, r12, r13
        mov     ecx, C_VIEW
        call    scr_clear
        mov     rsi, [ViewTop]          ; RSI = where we are in the file
        xor     r12d, r12d              ; R12 = the row
.row:
        mov     rax, [Rows]
        dec     rax
        cmp     r12, rax
        jae     .rows_done
        cmp     rsi, [ViewLen]
        jae     .rows_done
        mov     rcx, rsi
        call    view_next
        mov     rdi, rax                ; RDI = where this row ends
        cmp     byte [ViewHex], 0
        jne     .hex
        xor     r13d, r13d              ; R13 = the column
.char:
        cmp     rsi, rdi
        jae     .next_row
        mov     rax, [ViewBuf]
        movzx   r8d, byte [rax + rsi]
        cmp     r8d, 10
        je      .skip
        cmp     r8d, 13
        je      .skip
        cmp     r8d, 9
        jne     .not_tab
        or      r13, 7
        jmp     .place
.not_tab:
        call    view_cell
        mov     rcx, r13
        mov     rdx, r12
        call    scr_put
.place:
        inc     r13
.skip:
        inc     rsi
        jmp     .char
.hex:
        mov     rcx, rsi                ; "00000120  48 65 6C ...  Hel"
        mov     edx, 8
        lea     r8, [NumBuf]
        call    hex_text
        xor     ecx, ecx
        mov     rdx, r12
        lea     r8, [NumBuf]
        mov     r9d, 0x03
        mov     r10d, 8
        call    scr_text
        xor     r13d, r13d              ; R13 = which byte in the row
.byte:
        cmp     rsi, rdi
        jae     .next_row
        mov     rax, [ViewBuf]
        movzx   ebx, byte [rax + rsi]
        mov     ecx, ebx
        mov     edx, 2
        lea     r8, [NumBuf]
        call    hex_text
        mov     r8d, ebx
        call    view_cell               ; R8 = the cell for the character
        mov     rcx, r13
        add     rcx, 10 + HEX_ROW * 3 + 2
        mov     rdx, r12
        mov     ebx, r8d
        call    scr_put
        shr     ebx, 8                  ; the number in the same color
        lea     rcx, [r13 + r13*2 + 10]
        cmp     r13, HEX_ROW / 2
        jb      .half
        inc     rcx                     ; (a gap in the middle)
.half:
        mov     rdx, r12
        lea     r8, [NumBuf]
        mov     r9d, ebx
        mov     r10d, 2
        call    scr_text
        inc     r13
        inc     rsi
        jmp     .byte
.next_row:
        mov     rsi, rdi
        inc     r12
        jmp     .row
.rows_done:
        ; --- The bar ------------------------------------------------------
        mov     [ViewEnd], rsi
        mov     rdx, [Rows]
        dec     rdx
        xor     ecx, ecx
        mov     r8d, ' ' + C_BAR * 256
        mov     r10, [Cols]
        call    scr_fill
        mov     ecx, 1
        mov     rdx, [Rows]
        dec     rdx
        mov     r8, [ViewName]
        mov     r9d, C_BAR
        mov     r10, [Cols]
        sub     r10, 45
        call    scr_text
        mov     r12, rcx
        mov     rax, [ViewEnd]          ; how far it is, in percent
        mov     ecx, 100
        mul     rcx
        mov     rcx, [ViewLen]
        test    rcx, rcx
        jnz     .percent
        mov     eax, 100
        mov     ecx, 1
.percent:
        xor     edx, edx
        div     rcx
        mov     rcx, rax
        lea     rdx, [NumBuf]
        xor     r8d, r8d
        call    num_to_dec
        lea     rcx, [r12 + 2]
        lea     r8, [NumBuf]
        call    .bar_text
        lea     r8, [t_percent]
        call    .bar_text
        mov     r8, [Msg]
        test    r8, r8
        jnz     .say
        lea     r8, [t_viewkeys]
.say:
        add     rcx, 2
        call    .bar_text
        give    rbx, rsi, rdi, r12, r13
        ret
.bar_text:
        mov     rdx, [Rows]
        dec     rdx
        mov     r9d, C_BAR
        mov     r10, [Cols]
        jmp     scr_text

; view_cell: R8 = a byte at RSI in the file. Returns R8 = its cell: dots for
; control characters, and the text that was found in another color.
view_cell:
        cmp     r8d, ' '
        jae     .visible
        mov     r8d, '.'
.visible:
        mov     rax, [ViewHit]
        cmp     rax, -1
        je      .plain
        cmp     rsi, rax
        jb      .plain
        add     rax, [FindLen]
        cmp     rsi, rax
        jae     .plain
        or      r8d, C_FOUND * 256
        ret
.plain:
        or      r8d, C_VIEW * 256
        ret

; hex_text: RCX = a number, RDX = how many digits, R8 = where they go (and a 0
; after them).
hex_text:
        mov     byte [r8 + rdx], 0
.digit:
        dec     rdx
        js      .out
        mov     eax, ecx
        and     eax, 15
        cmp     eax, 10
        jb      .low
        add     eax, 'A' - '0' - 10
.low:
        add     eax, '0'
        mov     [r8 + rdx], al
        shr     rcx, 4
        jmp     .digit
.out:
        ret

t_find          db      'Find: ', 0
t_notfound      db      'Not found.', 0
t_percent       db      '%', 0
t_viewkeys      db      'H Hex/text  F Find  N Next  Esc Back', 0
