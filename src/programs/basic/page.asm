; ===========================================================================
; SP-DOS - programs\basic\page.asm
;
; The screen as a BASIC program sees it: the SCREEN modes, their pages, the
; colors, and text on them. In SCREEN 0 a page is characters (16 bits each:
; the character, and its colors * 256); in the others it's pixels, a byte
; for each: its color's number.
;
; The program's screen is only in memory. screen_show draws what has changed
; on the real one: as pixels, as large as fits, or, on a PC that can't draw
; pixels (and with BASIC -T), as plain text.
;
; The fonts, the table of modes and the colors come from libqb, the library
; of QB64 Phoenix Edition (MIT license: see docs\BASIC.SPW).
; ===========================================================================

PAGE_MEMORY     = 640 * 1024
SHOW_EVERY      = 16                    ; thousandths of a second

; mode, width, height, font, highest color, pages, color of the text
ModeTab         dw      0, 80, 25, 16, 15, 4, 7
                dw      1, 320, 200, 8, 3, 1, 3
                dw      2, 640, 200, 8, 1, 1, 1
                dw      7, 320, 200, 8, 15, 8, 15
                dw      8, 640, 200, 8, 15, 4, 15
                dw      9, 640, 350, 14, 15, 2, 15
                dw      10, 640, 350, 14, 3, 2, 3
                dw      11, 640, 480, 16, 1, 1, 1
                dw      12, 640, 480, 16, 15, 1, 15
                dw      13, 320, 200, 8, 255, 1, 15
                dw      -1

align 4
Pal256:         file    'pal256.bin'
Pal64:          file    'pal64.bin'
; Plain437: for each of the PC's characters, the nearest one SP-DOS's text has.
Plain437:       file    'cp437.bin'
Font8:          file    'font8.bin'
Font16:         file    'font16.bin'
EgaColors       db      0, 1, 2, 3, 4, 5, 20, 7, 56, 57, 58, 59, 60, 61, 62, 63

; ---------------------------------------------------------------------------
; screen_init: SCREEN 0, empty. Its memory is kept from one run to the next.
; ---------------------------------------------------------------------------
screen_init:
        cmp     qword [PageMem], 0
        jne     .have
        sys     DOS_ALLOC, PAGE_MEMORY
        jc      out_of_memory
        mov     [PageMem], rax
        sys     DOS_GFXINFO
        jc      .text
        mov     [VideoWidth], eax
        mov     [VideoHeight], edx
        jmp     .have
.text:
        mov     byte [TextOnly], 1
.have:
        call    fonts_usual
        xor     ecx, ecx
        mov     edx, 80
        mov     r8d, 25

; ---------------------------------------------------------------------------
; mode_set: ECX = a SCREEN mode; for SCREEN 0 EDX = columns, R8D = rows.
; Everything starts afresh. Carry set if there's no such mode.
; ---------------------------------------------------------------------------
mode_set:
        push    rsi
        push    rdi
        lea     rsi, [ModeTab]
.find:
        movsx   eax, word [rsi]
        cmp     eax, ecx
        je      .found
        add     rsi, 14
        test    eax, eax
        jns     .find
        pop     rdi
        pop     rsi
        stc
        ret
.found:
        mov     [ScrMode], ecx
        movzx   eax, word [rsi + 2]
        mov     [PWidth], eax
        movzx   eax, word [rsi + 4]
        mov     [PHeight], eax
        movzx   eax, word [rsi + 6]
        mov     [FontH], eax
        movzx   eax, word [rsi + 8]
        mov     [ColorMask], eax
        movzx   eax, word [rsi + 10]
        mov     [PageCount], eax
        movzx   eax, word [rsi + 12]
        mov     [Fg], eax
        mov     dword [Bg], 0
        test    ecx, ecx
        jnz     .pixels
        mov     [PWidth], edx
        mov     [PHeight], r8d
        mov     [PCols], edx
        mov     [PRows], r8d
        cmp     edx, 40
        jne     .rows
        mov     dword [PageCount], 8
.rows:
        cmp     r8d, 43
        jb      .text_size
        mov     dword [FontH], 8
.text_size:
        imul    edx, r8d
        add     edx, edx
        mov     [PageBytes], edx
        mov     eax, 0x07200720
        jmp     .clear
.pixels:
        mov     eax, [PWidth]
        mov     ecx, eax
        shr     ecx, 3
        mov     [PCols], ecx
        imul    eax, [PHeight]
        mov     [PageBytes], eax
        mov     eax, [PHeight]
        xor     edx, edx
        div     dword [FontH]
        mov     [PRows], eax
        xor     eax, eax
.clear:
        mov     rdi, [PageMem]
        mov     ecx, PAGE_MEMORY / 4
        rep     stosd
        mov     dword [ActPage], 0
        mov     dword [VisPage], 0
        call    page_addresses
        call    colors_reset
        mov     eax, [PRows]
        mov     [BotRow], eax
        mov     eax, 1
        mov     [TopRow], eax
        mov     [CurRow], eax
        mov     [CurCol], eax
        call    gfx_reset
        mov     byte [Dirty], 1
        pop     rdi
        pop     rsi
        clc
        ret

; page_addresses: after ActPage or VisPage has changed.
page_addresses:
        mov     eax, [ActPage]
        mov     ecx, [PageBytes]
        imul    rax, rcx
        add     rax, [PageMem]
        mov     [ActMem], rax
        mov     eax, [VisPage]
        imul    rax, rcx
        add     rax, [PageMem]
        mov     [VisMem], rax
        mov     byte [Dirty], 1
        ret

; mode_changed: the channel's idea of the screen, after a new mode.
mode_changed:
        mov     eax, [PCols]
        cmp     byte [OutMode], OUT_STREAM
        je      .out
        mov     [ScreenChan + C.Width], eax
; col_sync: the channel's column follows the cursor.
col_sync:
        cmp     byte [OutMode], OUT_STREAM
        je      mode_changed.out
        mov     eax, [CurCol]
        dec     eax
        mov     [ScreenChan + C.Col], eax
mode_changed.out:
        ret

; --- Colors ----------------------------------------------------------------
; colors_reset: the ones the mode starts with.
colors_reset:
        push    rsi
        push    rdi
        lea     rdi, [Palette]
        xor     eax, eax
        mov     ecx, 256
        rep     stosd
        lea     rdi, [Palette]
        lea     rsi, [Pal256]
        mov     eax, [ScrMode]
        cmp     eax, 13
        je      .all
        cmp     eax, 1
        je      .one
        cmp     eax, 2
        je      .two
        cmp     eax, 11
        je      .two
        cmp     eax, 9
        je      .nine
        cmp     eax, 10
        je      .ten
        mov     ecx, 16
        jmp     .copy
.all:
        mov     ecx, 256
.copy:
        rep     movsd
        jmp     .out
.one:
        mov     eax, [rsi]
        stosd
        mov     eax, [rsi + 12]
        stosd
        mov     eax, [rsi + 20]
        stosd
        mov     eax, [rsi + 28]
        stosd
        jmp     .out
.two:
        mov     dword [rdi + 4], 0xFFFFFF
        jmp     .out
.ten:
        mov     dword [rdi + 4], 0x808080
        mov     dword [rdi + 8], 0x808080
        mov     dword [rdi + 12], 0xFFFFFF
        jmp     .out
.nine:
        lea     rsi, [EgaColors]
        lea     rdx, [Pal64]
        mov     ecx, 16
.ega:
        movzx   eax, byte [rsi]
        inc     rsi
        mov     eax, [rdx + rax * 4]
        stosd
        dec     ecx
        jnz     .ega
.out:
        mov     byte [Dirty], 1
        pop     rdi
        pop     rsi
        ret

; vga_color: EAX = blue, green and red of 0 to 63, as PALETTE has them (red
; lowest) -> EAX = 0x00RRGGBB.
vga_color:
        push    rcx
        push    rdx
        xor     edx, edx
        mov     ecx, 3
.next:
        shl     edx, 8
        push    rax
        and     eax, 63                 ; 63 is as bright as 255
        imul    eax, eax, 255
        add     eax, 31
        push    rdx
        xor     edx, edx
        push    rcx
        mov     ecx, 63
        div     ecx
        pop     rcx
        pop     rdx
        or      edx, eax
        pop     rax
        shr     eax, 8
        dec     ecx
        jnz     .next
        mov     eax, edx
        pop     rdx
        pop     rcx
        ret

; color_set: ECX = a color's number, RAX = what it should be, as the mode
; understands it.
color_set:
        movzx   ecx, cl
        mov     edx, [ScrMode]
        lea     r8, [Palette]
        cmp     edx, 11
        jb      .ega
        cmp     edx, 13
        je      .vga
        cmp     ecx, [ColorMask]
        ja      rt_e5
.vga:
        mov     r9, 0xFFFFFFFFFFC0C0C0
        test    rax, r9
        jnz     rt_e5
        call    vga_color
        jmp     .put
.ega:
        cmp     edx, 1
        je      .cga
        cmp     edx, 2
        je      .cga
        cmp     ecx, 15
        ja      rt_e5
        cmp     rax, 63
        ja      rt_e5
        cmp     edx, 9
        je      .of_64
        test    edx, edx
        jz      .of_64
        cmp     eax, 16
        jae     .of_64
        lea     r9, [EgaColors]
        movzx   eax, byte [r9 + rax]
.of_64:
        lea     r9, [Pal64]
        mov     eax, [r9 + rax * 4]
        jmp     .put
.cga:
        cmp     ecx, [ColorMask]
        ja      rt_e5
        cmp     rax, 15
        ja      rt_e5
        lea     r9, [Pal256]
        mov     eax, [r9 + rax * 4]
.put:
        mov     [r8 + rcx * 4], eax
        mov     byte [Dirty], 1
        ret

; back_color: EAX = the color that backgrounds are filled with, in graphics.
back_color:
        mov     eax, [ScrMode]
        cmp     eax, 7
        jb      .none
        cmp     eax, 10
        je      .none
        cmp     eax, 11
        je      .none
        mov     eax, [Bg]
        and     eax, [ColorMask]
        ret
.none:
        xor     eax, eax
        ret

; --- Text ------------------------------------------------------------------
; text_cell: EAX = a space in the colors now in use.
text_cell:
        mov     eax, [Bg]
        and     eax, 7
        shl     eax, 4
        mov     ecx, [Fg]
        and     ecx, 15
        or      eax, ecx
        shl     eax, 8
        or      eax, ' '
        ret

; rows_clear: ECX = the first row, EDX = the last one.
rows_clear:
        push    rdi
        mov     byte [Dirty], 1
        sub     edx, ecx
        inc     edx                     ; EDX = how many
        dec     ecx
        cmp     dword [ScrMode], 0
        jne     .pixels
        mov     rdi, [ActMem]
        imul    ecx, [PCols]
        lea     rdi, [rdi + rcx * 2]
        imul    edx, [PCols]
        call    text_cell
        mov     ecx, edx
        rep     stosw
        pop     rdi
        ret
.pixels:
        mov     eax, [FontH]
        imul    ecx, eax
        imul    edx, eax
        mov     eax, [PHeight]
        sub     eax, ecx
        cmp     edx, eax
        jbe     .fits
        mov     edx, eax
.fits:
        mov     rdi, [ActMem]
        imul    ecx, [PWidth]
        add     rdi, rcx
        imul    edx, [PWidth]
        call    back_color
        mov     ecx, edx
        rep     stosb
        pop     rdi
        ret

; page_newline: the cursor to the start of the next row.
page_newline:
        mov     dword [CurCol], 1
        mov     eax, [CurRow]
        cmp     eax, [BotRow]
        je      .scroll
        inc     eax
        cmp     eax, [PRows]
        jbe     .have
        mov     eax, [PRows]
.have:
        mov     [CurRow], eax
        ret
.scroll:
        push    rsi
        push    rdi
        mov     ecx, [PCols]            ; ECX = bytes in a row
        add     ecx, ecx
        cmp     dword [ScrMode], 0
        je      .move
        mov     ecx, [PWidth]
        imul    ecx, [FontH]
.move:
        mov     rdi, [ActMem]
        mov     eax, [TopRow]
        dec     eax
        imul    eax, ecx
        add     rdi, rax
        lea     rsi, [rdi + rcx]
        mov     eax, [BotRow]
        sub     eax, [TopRow]
        imul    ecx, eax
        rep     movsb
        pop     rdi
        pop     rsi
        mov     ecx, [BotRow]
        mov     edx, ecx
        jmp     rows_clear

; page_put: AL = a character, at the cursor, which stays where it is.
page_put:
        push    rsi
        push    rdi
        push    rbx
        mov     byte [Dirty], 1
        movzx   r8d, al
        mov     edx, [CurRow]
        dec     edx
        mov     ecx, [CurCol]
        dec     ecx
        cmp     dword [ScrMode], 0
        jne     .pixels
        imul    edx, [PCols]
        add     edx, ecx
        mov     eax, [Bg]
        and     eax, 7
        shl     eax, 4
        mov     ecx, [Fg]
        test    ecx, 16
        jz      .steady
        or      eax, 0x80
.steady:
        and     ecx, 15
        or      eax, ecx
        shl     eax, 8
        or      eax, r8d
        mov     rdi, [ActMem]
        mov     [rdi + rdx * 2], ax
        jmp     .out
.pixels:
        mov     rdi, [ActMem]
        imul    edx, [FontH]
        imul    edx, [PWidth]
        add     rdi, rdx
        lea     rdi, [rdi + rcx * 8]
        mov     ecx, [FontH]            ; ECX = rows left
        call    glyph
        call    back_color
        mov     r9d, eax                ; R9 = the background's color
        mov     r10d, [Fg]
        and     r10d, [ColorMask]       ; R10 = the character's
        mov     r11d, [PWidth]
.line:
        mov     dl, [rsi]
        inc     rsi
        xor     ebx, ebx
.pixel:
        mov     eax, r9d
        add     dl, dl
        jnc     .put
        mov     eax, r10d
.put:
        mov     [rdi + rbx], al
        inc     ebx
        cmp     ebx, 8
        jb      .pixel
        add     rdi, r11
        dec     ecx
        jnz     .line
.out:
        pop     rbx
        pop     rdi
        pop     rsi
        ret
; glyph: R8D = a character -> RSI = its rows, in the font now in use.
; (Changes only RAX.)
glyph:
        mov     eax, r8d
        cmp     dword [FontH], 8
        jne     .large
        lea     rsi, [Letters8]
        lea     rsi, [rsi + rax * 8]
        ret
.large:
        lea     rsi, [Letters16]
        shl     eax, 4
        add     rsi, rax
        cmp     dword [FontH], 14
        jne     .out
        inc     rsi                     ; without the first row and the last
.out:
        ret

; ---------------------------------------------------------------------------
; screen_write: RSI = characters, RCX = how many: text on the page, and on
; the console while the program doesn't have the whole screen.
; ---------------------------------------------------------------------------
screen_write:
        push    rdi
        mov     rdi, rcx
.next:
        test    rdi, rdi
        jz      .done
        dec     rdi
        lodsb
        cmp     al, ' '
        jae     .character
        cmp     al, 13
        je      .return
        cmp     al, 10
        je      .line
        cmp     al, 12
        je      .clear
.character:
        mov     ecx, [CurCol]
        cmp     ecx, [PCols]
        jbe     .fits
        push    rax
        call    .newline
        pop     rax
.fits:
        cmp     byte [OutMode], OUT_CONSOLE
        jne     .put
        call    console_char
.put:
        call    page_put
        inc     dword [CurCol]
        jmp     .next
.return:
        test    rdi, rdi
        jz      .line
        cmp     byte [rsi], 10
        jne     .line
        inc     rsi
        dec     rdi
.line:
        call    .newline
        jmp     .next
.clear:
        mov     eax, -1
        call    page_cls
        jmp     .next
.newline:
        cmp     byte [OutMode], OUT_CONSOLE
        jne     page_newline
        ; If the console is as wide as our page, it's there already.
        mov     eax, [CurCol]
        dec     eax
        cmp     eax, [ConsoleCols]
        je      page_newline
        mov     al, 13
        call    console_char
        mov     al, 10
        call    console_char
        jmp     page_newline
.done:
        pop     rdi
        jmp     col_sync
console_char:
        mov     ecx, [StdLen]
        cmp     ecx, STD_BUF
        jb      .put
        push    rax
        call    std_flush
        pop     rax
        xor     ecx, ecx
.put:
        lea     rdx, [StdBuf]
        mov     [rdx + rcx], al
        inc     ecx
        mov     [StdLen], ecx
        ret

; page_cls: EAX = -1 for a plain CLS, or 0, 1 or 2.
page_cls:
        mov     byte [Dirty], 1
        cmp     eax, 2
        je      .window
        cmp     dword [ScrMode], 0
        jne     .pixels
        test    eax, eax
        jnz     .window
        mov     dword [TopRow], 1
        mov     eax, [PRows]
        mov     [BotRow], eax
.window:
        mov     ecx, [TopRow]
        mov     edx, [BotRow]
        call    rows_clear
        mov     eax, [TopRow]
        mov     [CurRow], eax
        mov     dword [CurCol], 1
        jmp     col_sync
.pixels:
        cmp     eax, 1
        je      gfx_clear_view
        test    eax, eax
        jns     .whole
        call    gfx_view_set            ; a VIEW: only that
        jc      gfx_clear_view
.whole:
        call    back_color
        push    rdi
        mov     rdi, [ActMem]
        mov     ecx, [PageBytes]
        rep     stosb
        pop     rdi
        mov     eax, [TopRow]
        mov     [CurRow], eax
        mov     dword [CurCol], 1
        call    gfx_cursor_reset
        jmp     col_sync

; ---------------------------------------------------------------------------
; The statements
; ---------------------------------------------------------------------------
; arg_opt: EAX = a number that may be left out: -1 then, or if it's negative.
arg_opt:
        call    arg_optional
        jc      .out
        test    eax, eax
        jns     .out
        mov     eax, -1
.out:
        ret

; go_full: the program wants the whole screen. Carry set if its output goes
; to a file, so that it can't have it.
go_full:
        cmp     byte [OutMode], OUT_CONSOLE
        ja      .ok
        jb      .no
        push    rax
        call    std_flush
        mov     byte [OutMode], OUT_FULL
        call    show_start
        pop     rax
.ok:
        clc
        ret
.no:
        stc
        ret

op_cls:
        call    arg_opt
        mov     r15d, eax
        call    go_full
        jc      .stream
        mov     eax, r15d
        call    page_cls
        next
.stream:
        mov     byte [NumText], 12
        lea     rsi, [NumText]
        mov     ecx, 1
        call    std_write
        mov     dword [ScreenChan + C.Col], 0
        next

op_locate:
        call    arg_opt                 ; (the cursor's shape)
        call    arg_opt
        call    arg_opt
        mov     r15d, eax
        call    arg_opt
        mov     edi, eax
        call    arg_opt
        mov     esi, eax
        call    go_full
        jc      .done
        test    esi, esi
        js      .column
        jz      rt_e5
        cmp     esi, [PRows]
        ja      rt_e5
.column:
        test    edi, edi
        js      .ok
        jz      rt_e5
        cmp     edi, [PCols]
        ja      rt_e5
        mov     [CurCol], edi
.ok:
        test    esi, esi
        js      .cursor
        mov     [CurRow], esi
.cursor:
        test    r15d, r15d
        js      .sync
        setnz   [CursorOn]
        mov     byte [Dirty], 1
.sync:
        call    col_sync
.done:
        next

op_color:
        call    arg_opt                 ; (the border)
        call    arg_opt
        mov     edi, eax                ; EDI = the second
        call    arg_opt
        mov     esi, eax                ; ESI = the first
        call    go_full
        jc      .done
        mov     byte [Dirty], 1
        mov     eax, [ScrMode]
        mov     ecx, 31                 ; ECX, EDX = how high they can be
        mov     edx, 15
        test    eax, eax
        jz      .plain
        cmp     eax, 1
        je      .one
        cmp     eax, 2
        je      rt_e5
        cmp     eax, 11
        je      rt_e5
        mov     ecx, 15
        cmp     eax, 10
        jb      .plain
        mov     ecx, 3
        mov     edx, 8
        je      .plain
        mov     ecx, [ColorMask]
        mov     edx, ecx
.plain:
        test    esi, esi
        js      .back
        cmp     esi, ecx
        ja      rt_e5
        mov     [Fg], esi
.back:
        test    edi, edi
        js      .done
        cmp     edi, edx
        ja      rt_e5
        cmp     dword [ScrMode], 0
        jne     .back_put
        and     edi, 7
.back_put:
        mov     [Bg], edi
.done:
        next
.one:                                   ; COLOR background, palette
        lea     r8, [Pal256]
        lea     r9, [Palette]
        test    esi, esi
        js      .one_palette
        cmp     esi, 255
        ja      rt_e5
        and     esi, 15
        mov     eax, [r8 + rsi * 4]
        mov     [r9], eax
.one_palette:
        test    edi, edi
        js      .done
        and     edi, 1
        mov     eax, [r8 + rdi * 4 + 8]
        mov     [r9 + 4], eax
        mov     eax, [r8 + rdi * 4 + 16]
        mov     [r9 + 8], eax
        mov     eax, [r8 + rdi * 4 + 24]
        mov     [r9 + 12], eax
        jmp     .done

; SCREEN mode, (color), active page, visible page
op_screen_mode:
        call    arg_opt
        mov     esi, eax                ; ESI = the visible page
        call    arg_opt
        mov     edi, eax                ; EDI = the active one
        call    arg_opt
        call    arg_optional
        jc      .pages
        test    eax, eax
        js      rt_e5
        cmp     eax, [ScrMode]
        je      .pages
        mov     r15d, eax
        cmp     eax, 13
        ja      rt_e5
        mov     ecx, 0x3F87             ; the ones there are
        bt      ecx, eax
        jnc     rt_e5
        call    go_full
        jc      .unavailable
        cmp     byte [TextOnly], 0
        je      .set
        test    r15d, r15d
        jnz     .unavailable
.set:
        mov     ecx, r15d
        mov     edx, 80
        mov     r8d, 25
        call    mode_set
        jc      rt_e5
        call    mode_changed
.pages:
        test    esi, esi
        jns     .active
        mov     esi, edi
.active:
        test    edi, edi
        js      .visible
        cmp     edi, [PageCount]
        jae     rt_e5
        mov     [ActPage], edi
.visible:
        test    esi, esi
        js      .done
        cmp     esi, [PageCount]
        jae     rt_e5
        mov     [VisPage], esi
        call    page_addresses
.done:
        next
.unavailable:
        rterr   73

; WIDTH columns, rows
op_width:
        call    arg_opt
        mov     esi, eax
        call    arg_opt
        mov     edi, eax
        cmp     byte [OutMode], OUT_STREAM
        je      .done
        test    edi, edi
        jns     .have_cols
        mov     edi, [PCols]
.have_cols:
        test    esi, esi
        jns     .have_rows
        mov     esi, [PRows]
.have_rows:
        cmp     edi, [PCols]
        jne     .change
        cmp     esi, [PRows]
        je      .done
.change:
        cmp     edi, 40
        je      .cols_ok
        cmp     edi, 80
        jne     rt_e5
.cols_ok:
        call    go_full
        mov     ecx, [ScrMode]
        test    ecx, ecx
        jnz     .graphics
        cmp     esi, 25
        je      .rows_ok
        cmp     esi, 43
        je      .rows_ok
        cmp     esi, 50
        jne     rt_e5
.rows_ok:
        mov     edx, edi
        mov     r8d, esi
        call    mode_set
        jmp     .changed
.graphics:                              ; 1 and 2, 7 and 8: the other width
        cmp     edi, [PCols]
        je      .rows
        mov     eax, ecx
        cmp     ecx, 2
        jbe     .small
        cmp     ecx, 8
        ja      rt_e5
        xor     ecx, 7 xor 8
        jmp     .other
.small:
        xor     ecx, 1 xor 2
.other:
        call    mode_set
.rows:
        cmp     esi, [PRows]
        je      .changed
        cmp     dword [ScrMode], 9
        jb      rt_e5
        cmp     dword [ScrMode], 13
        je      .changed
        mov     eax, [PHeight]          ; another font
        xor     edx, edx
        div     esi
        cmp     eax, 8
        je      .font
        cmp     eax, 14
        je      .font
        cmp     eax, 16
        jne     rt_e5
.font:
        mov     [FontH], eax
        mov     [PRows], esi
        mov     [BotRow], esi
        mov     eax, 1
        mov     [TopRow], eax
        mov     [CurRow], eax
        mov     [CurCol], eax
        mov     rdi, [PageMem]
        mov     ecx, PAGE_MEMORY / 8
        xor     eax, eax
        rep     stosq
        mov     byte [Dirty], 1
.changed:
        call    mode_changed
.done:
        next

op_pcopy:
        call    arg_long
        mov     edi, eax
        call    arg_long
        cmp     eax, [PageCount]
        jae     rt_e5
        cmp     edi, [PageCount]
        jae     rt_e5
        mov     ecx, [PageBytes]
        mov     esi, eax
        imul    rsi, rcx
        add     rsi, [PageMem]
        imul    rdi, rcx
        add     rdi, [PageMem]
        rep     movsb
        mov     byte [Dirty], 1
        next

op_view_print:
        call    arg_optional
        jc      .whole
        mov     esi, eax
        call    arg_long
        test    eax, eax
        jle     rt_e5
        cmp     esi, [PRows]
        jg      rt_e5
        cmp     eax, esi
        jg      rt_e5
        mov     [TopRow], eax
        mov     [BotRow], esi
        push    rax
        call    go_full
        pop     rax
        jmp     .home
.whole:
        sub     rbp, 8
        mov     eax, [PRows]
        mov     [BotRow], eax
        mov     eax, 1
        mov     [TopRow], eax
        cmp     byte [OutMode], OUT_FULL
        jne     .done
.home:
        mov     [CurRow], eax
        mov     dword [CurCol], 1
        call    col_sync
.done:
        next

op_palette:
        call    arg_optional
        jc      .reset
        mov     edi, eax
        call    arg_optional
        jc      .done
        mov     ecx, eax
        movsxd  rax, edi
        call    color_set
        next
.reset:
        sub     rbp, 8
        call    colors_reset
.done:
        next

; PALETTE USING: a type. An array's slot and an element are on the stack.
op_palette_using:
        cell    r15                     ; R15 = the elements' type
        vpop    rsi                     ; RSI = the element
        vpop    rax
        mov     rdx, [rax]
        mov     rdi, [rdx + A.Count]
        mov     ecx, [rdx + A.Elem]
        imul    rdi, rcx
        add     rdi, [rdx + A.Data]     ; RDI = the array's end
        xor     edx, edx                ; EDX = the color
.next:
        cmp     rsi, rdi
        jae     .done
        cmp     edx, [ColorMask]
        ja      .done
        cmp     r15d, T_LNG
        jb      .integer
        je      .long
        cmp     r15d, T_DBL
        je      .double
        cvtss2si rax, [rsi]
        add     rsi, 4
        jmp     .have
.double:
        cvtsd2si rax, [rsi]
        add     rsi, 8
        jmp     .have
.long:
        movsxd  rax, dword [rsi]
        add     rsi, 4
        jmp     .have
.integer:
        movsx   rax, word [rsi]
        add     rsi, 2
.have:
        cmp     rax, -1                 ; -1 leaves it as it is
        je      .step
        mov     ecx, edx
        push    rdx
        call    color_set
        pop     rdx
.step:
        inc     edx
        jmp     .next
.done:
        next

; SCREEN(row, column [, 1]): the character there, or its colors.
op_screen_fn:
        mov     rax, [rbp - 8]
        mov     rcx, 0x7FF8000000000000
        xor     r15d, r15d
        sub     rbp, 8
        cmp     rax, rcx
        je      .place
        add     rax, rax
        setnz   r15b
.place:
        call    arg_long
        mov     edi, eax
        call    arg_long
        dec     eax
        cmp     eax, [PRows]
        jae     rt_e5
        dec     edi
        cmp     edi, [PCols]
        jae     rt_e5
        cmp     dword [ScrMode], 0
        jne     .pixels
        imul    eax, [PCols]
        add     eax, edi
        mov     rdx, [ActMem]
        movzx   eax, word [rdx + rax * 2]
        test    r15d, r15d
        jz      .character
        shr     eax, 8
.character:
        movzx   eax, al
        vpush   rax
        next
.pixels:
        test    r15d, r15d
        jnz     .none
        ; Which character has just these pixels?
        imul    eax, [FontH]
        imul    eax, [PWidth]
        mov     rdx, [ActMem]
        add     rdx, rax
        lea     rdx, [rdx + rdi * 8]    ; RDX = its first pixel
        call    back_color
        mov     r9d, eax
        lea     rdi, [WordBuf]
        mov     ecx, [FontH]
.row:
        xor     r10d, r10d
        xor     eax, eax
.bit:
        add     al, al
        cmp     [rdx + r10], r9b
        je      .bit_next
        inc     eax
.bit_next:
        inc     r10d
        cmp     r10d, 8
        jb      .bit
        stosb
        mov     eax, [PWidth]
        add     rdx, rax
        dec     ecx
        jnz     .row
        xor     r8d, r8d
.try:
        call    glyph
        lea     rdi, [WordBuf]
        mov     ecx, [FontH]
        repe    cmpsb
        je      .found
        inc     r8d
        cmp     r8d, 256
        jb      .try
.none:
        xor     r8d, r8d
.found:
        vpush   r8
        next

op_csrlin:
        mov     eax, [CurRow]
        cmp     byte [OutMode], OUT_STREAM
        jne     .have
        mov     eax, 1
.have:
        vpush   rax
        next
op_pos:
        mov     eax, [ScreenChan + C.Col]
        inc     eax
        mov     ecx, [ScreenChan + C.Width]
        test    ecx, ecx
        jz      .have
        cmp     eax, ecx
        jbe     .have
        mov     eax, ecx
.have:
        mov     [rbp - 8], rax
        next

; ---------------------------------------------------------------------------
; Showing it.
;   show_start      the whole screen is ours now
;   screen_show     draw what has changed, if anything has
;   screen_finish   the program has ended
; ---------------------------------------------------------------------------
show_start:
        cmp     byte [TextOnly], 0
        jne     .text
        ; Black, and nothing shown yet.
        call    screen_black
        mov     dword [ShownWidth], 0
        mov     byte [Dirty], 1
        ret
.text:
        mov     rax, rsp
        and     rsp, -16
        sub     rsp, 48
        mov     [rsp + 32], rax
        call    scr_init
        mov     ecx, 7
        call    scr_clear
        call    scr_forget
        mov     rsp, [rsp + 32]
        mov     byte [Dirty], 1
        ret
screen_black:
        lea     rcx, [Blit]
        lea     rax, [BlackPixel]
        mov     [rcx + BL.Pixels], rax
        xor     eax, eax
        mov     qword [rcx + BL.What], BLT_FILL
        mov     [rcx + BL.X], rax
        mov     [rcx + BL.Y], rax
        mov     [rcx + BL.Stride], rax
        mov     eax, [VideoWidth]
        mov     [rcx + BL.Width], rax
        mov     eax, [VideoHeight]
        mov     [rcx + BL.Height], rax
        sys     DOS_BLT, rcx
        ret
BlackPixel      dd      0

; screen_show_soon: not more often than the screen can.
screen_show_soon:
        cmp     byte [OutMode], OUT_FULL
        jne     show_out
        cmp     byte [Dirty], 0
        je      show_out
        call    clock_ms
        mov     rcx, rax
        sub     rcx, [ShownAt]
        cmp     rcx, SHOW_EVERY
        jb      show_out
screen_show:
        cmp     byte [OutMode], OUT_FULL
        je      .full
        jmp     std_flush
.full:
        cmp     byte [Dirty], 0
        je      show_out
        mov     byte [Dirty], 0
        push    rbx
        push    rsi
        push    rdi
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rbp, rsp
        and     rsp, -16
        sub     rsp, 64
        call    clock_ms
        mov     [ShownAt], rax
        cmp     byte [TextOnly], 0
        jne     .text
        call    show_pixels
        jmp     .out
.text:
        call    show_text
.out:
        mov     rsp, rbp
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rdi
        pop     rsi
        pop     rbx
show_out:
        ret

; show_text: SCREEN 0's page with SP-DOS's own characters.
show_text:
        mov     rsi, [VisMem]
        ; If it has more rows than the real screen: those around the cursor.
        xor     r14d, r14d              ; R14 = how many rows are above
        mov     eax, [PRows]
        sub     eax, dword [Rows]
        jle     .top
        mov     r14d, [CurRow]
        sub     r14d, dword [Rows]
        jg      .below
        xor     r14d, r14d
.below:
        cmp     r14d, eax
        jle     .top
        mov     r14d, eax
.top:
        mov     eax, r14d
        imul    eax, [PCols]
        lea     rsi, [rsi + rax * 2]
        mov     r12d, r14d              ; R12 = the row
.row:
        cmp     r12d, [PRows]
        jae     .show
        xor     r13d, r13d              ; R13 = the column
.cell:
        movzx   r8d, word [rsi]
        add     rsi, 2
        and     r8d, 0x7FFF             ; (nothing blinks)
        movzx   eax, r8b
        lea     r9, [Plain437]
        mov     r8b, [r9 + rax]
        mov     ecx, r13d
        mov     edx, r12d
        sub     edx, r14d
        call    scr_put
        inc     r13d
        cmp     r13d, [PCols]
        jb      .cell
        inc     r12d
        jmp     .row
.show:
        call    scr_show
        mov     ecx, [CurCol]
        dec     ecx
        mov     edx, [CurRow]
        dec     edx
        sub     edx, r14d
        sys     DOS_GOTO, rcx, rdx
        ret

; show_pixels: each row of pixels is worked out; if it's different from
; what's there, it's enlarged into BigMem; and each run of changed rows is
; copied to the screen.
show_pixels:
        mov     eax, [PWidth]
        mov     ecx, [PHeight]
        cmp     dword [ScrMode], 0
        jne     .size
        shl     eax, 3
        imul    ecx, [FontH]
.size:
        mov     [SrcWidth], eax
        mov     [SrcHeight], ecx
        cmp     eax, [ShownWidth]
        jne     .new_size
        cmp     ecx, [ShownHeight]
        je      .same_size
.new_size:
        call    show_resize
.same_size:
        xor     r12d, r12d              ; R12 = the row
        mov     r13d, -1                ; R13 = the first of a run, or -1
        mov     r14, [ShownMem]         ; R14 = what it looks like now
.row:
        cmp     r12d, [SrcHeight]
        jae     .last
        call    pixel_row               ; -> LineBuf
        lea     rsi, [LineBuf]
        mov     rdi, r14
        mov     ecx, [SrcWidth]
        repe    cmpsd
        jne     .changed
        test    r13d, r13d
        js      .next
        call    show_run
        mov     r13d, -1
        jmp     .next
.changed:
        test    r13d, r13d
        jns     .copy
        mov     r13d, r12d
.copy:
        lea     rsi, [LineBuf]
        mov     rdi, r14
        mov     ecx, [SrcWidth]
        rep     movsd
        ; Enlarge it.
        mov     edi, r12d
        imul    edi, [ScaleY]
        mov     eax, [BigStride]
        imul    rdi, rax
        add     rdi, [BigMem]
        mov     r8, rdi
        lea     rsi, [LineBuf]
        mov     edx, [SrcWidth]
.pixel:
        lodsd
        mov     ecx, [ScaleX]
        rep     stosd
        dec     edx
        jnz     .pixel
        mov     edx, [ScaleY]
.again:
        dec     edx
        jz      .next
        mov     rsi, r8
        mov     ecx, [BigStride]
        shr     ecx, 2
        rep     movsd
        jmp     .again
.next:
        mov     eax, [SrcWidth]
        lea     r14, [r14 + rax * 4]
        inc     r12d
        jmp     .row
.last:
        test    r13d, r13d
        jns     show_run
        ret

; show_run: rows R13 to R12 - 1, to the screen.
show_run:
        lea     rcx, [Blit]
        mov     qword [rcx + BL.What], BLT_DRAW
        mov     eax, [ScaleY]
        mov     edx, r13d
        imul    edx, eax
        mov     r8d, r12d
        sub     r8d, r13d
        imul    r8d, eax
        mov     [rcx + BL.Height], r8
        mov     eax, [BigStride]
        mov     [rcx + BL.Stride], rax
        mov     r8d, eax
        shr     r8d, 2
        mov     [rcx + BL.Width], r8
        imul    rax, rdx
        add     rax, [BigMem]
        mov     [rcx + BL.Pixels], rax
        mov     eax, [ShowX]
        mov     [rcx + BL.X], rax
        add     edx, [ShowY]
        mov     [rcx + BL.Y], rdx
        sys     DOS_BLT, rcx
        ret

; show_resize: how much to enlarge it, where it goes, and memory for it.
show_resize:
        mov     [ShownWidth], eax
        mov     [ShownHeight], ecx
        ; Some modes' pixels are oblong: SCREEN 2's are twice as high as they're
        ; wide, and those of 40 columns of text are twice as wide as they're high.
        mov     dword [ScaleX], 1
        mov     dword [ScaleY], 1
        mov     r8d, eax
        mov     r9d, ecx
        cmp     ecx, 200
        ja      .not_flat
        cmp     eax, 640
        jb      .shape
        inc     dword [ScaleY]
        add     r9d, r9d
        jmp     .shape
.not_flat:
        cmp     eax, 320
        ja      .shape
        inc     dword [ScaleX]
        add     r8d, r8d
.shape:
        mov     eax, [VideoWidth]
        xor     edx, edx
        div     r8d
        mov     ecx, eax
        mov     eax, [VideoHeight]
        xor     edx, edx
        div     r9d
        cmp     eax, ecx
        jbe     .smaller
        mov     eax, ecx
.smaller:
        test    eax, eax
        jnz     .scale
        inc     eax
.scale:
        imul    r8d, eax
        imul    r9d, eax
        mov     ecx, [ScaleX]
        imul    ecx, eax
        mov     [ScaleX], ecx
        imul    eax, [ScaleY]
        mov     [ScaleY], eax
        lea     ecx, [r8d * 4]
        mov     [BigStride], ecx
        mov     eax, [VideoWidth]
        sub     eax, r8d
        jns     .x
        xor     eax, eax
.x:
        shr     eax, 1
        mov     [ShowX], eax
        mov     eax, [VideoHeight]
        sub     eax, r9d
        jns     .y
        xor     eax, eax
.y:
        shr     eax, 1
        mov     [ShowY], eax
        mov     rsi, rcx
        imul    rsi, r9
        mov     rcx, [BigMem]
        test    rcx, rcx
        jz      .big
        mov     qword [BigMem], 0
        sys     DOS_FREE, rcx
.big:
        sys     DOS_ALLOC, rsi
        jc      out_of_memory
        mov     [BigMem], rax
        cmp     qword [ShownMem], 0
        jne     .shown
        sys     DOS_ALLOC, 640 * 480 * 4
        jc      out_of_memory
        mov     [ShownMem], rax
.shown:
        mov     rdi, [ShownMem]
        mov     ecx, 640 * 480
        mov     eax, -1                 ; (a color there isn't)
        rep     stosd
        jmp     screen_black

; pixel_row: R12D = a row -> its pixels in LineBuf.
pixel_row:
        lea     rdi, [LineBuf]
        lea     r9, [Palette]
        cmp     dword [ScrMode], 0
        je      .text
        mov     eax, r12d
        mov     ecx, [PWidth]
        imul    eax, ecx
        mov     rsi, [VisMem]
        add     rsi, rax
.pixel:
        movzx   eax, byte [rsi]
        inc     rsi
        mov     eax, [r9 + rax * 4]
        stosd
        dec     ecx
        jnz     .pixel
        ret
.text:
        mov     eax, r12d
        xor     edx, edx
        div     dword [FontH]           ; EAX = the line of text, EDX = its row
        mov     r8d, eax
        imul    eax, [PCols]
        mov     rsi, [VisMem]
        lea     rsi, [rsi + rax * 2]
        lea     r10, [Letters16]
        cmp     dword [FontH], 8
        jne     .font
        lea     r10, [Letters8]
.font:
        add     r10, rdx
        xor     ecx, ecx                ; ECX = the column
.cell:
        movzx   eax, word [rsi]
        add     rsi, 2
        movzx   r11d, al
        imul    r11d, [FontH]
        mov     r11b, [r10 + r11]       ; R11 = its pixels
        shr     eax, 8
        mov     ebx, eax
        and     ebx, 15
        mov     ebx, [r9 + rbx * 4]     ; EBX = the character's color
        shr     eax, 4
        and     eax, 7
        mov     eax, [r9 + rax * 4]     ; EAX = the background's
        ; The cursor, in the last two rows.
        cmp     byte [CursorOn], 0
        je      .eight
        lea     r15d, [r8d + 1]
        cmp     r15d, [CurRow]
        jne     .eight
        lea     r15d, [ecx + 1]
        cmp     r15d, [CurCol]
        jne     .eight
        lea     r15d, [edx + 2]
        cmp     r15d, [FontH]
        jb      .eight
        mov     r11b, 0xFF
.eight:
        mov     r15d, 8
.bit:
        add     r11b, r11b
        jc      .fore
        mov     [rdi], eax
        jmp     .bit_next
.fore:
        mov     [rdi], ebx
.bit_next:
        add     rdi, 4
        dec     r15d
        jnz     .bit
        inc     ecx
        cmp     ecx, [PCols]
        jb      .cell
        ret

; screen_finish: let the last screen be seen, and give it back to SP-DOS.
screen_finish:
        mov     byte [CursorOn], 0
        cmp     byte [OutMode], OUT_FULL
        jne     std_flush
        cmp     byte [ShotName], 0
        je      .pause
        call    screen_save
.pause:
        cmp     byte [SkipPause], 0     ; it ended with SYSTEM
        mov     byte [SkipPause], 0
        jne     .back
        cmp     byte [NoPause], 0
        jne     .back
        cmp     byte [KeysAreKeys], 0
        je      .back
        lea     rax, [ScreenChan]
        mov     [CurChan], rax
        cmp     dword [ScrMode], 0
        jne     .message
        mov     dword [Fg], 7
        mov     dword [Bg], 0
.message:
        mov     eax, [PRows]
        mov     [CurRow], eax
        mov     [BotRow], eax
        mov     dword [CurCol], 1
        mov     dword [ScreenChan + C.Col], 0
        lea     rsi, [t_any_key]
        call    ch_zero
        mov     byte [Dirty], 1
        call    screen_show
        mov     dword [KeyCount], 0
        call    key_wait
.back:
        cmp     byte [TextOnly], 0
        jne     .clear
        call    screen_black
.clear:
        mov     byte [OutMode], OUT_CONSOLE
        sys     DOS_COLOR, 7
        sys     DOS_CLEAR
        ret

; screen_save: BASIC -S: the page that shows, as a picture in the file ShotName.
screen_save:
        push    rbx
        push    r12
        sys     DOS_CREATE, addr ShotName
        jc      .cant
        mov     rsi, rax
        mov     eax, [PWidth]
        mov     ecx, [PHeight]
        cmp     dword [ScrMode], 0
        jne     .size
        shl     eax, 3
        imul    ecx, [FontH]
.size:
        mov     [SrcWidth], eax
        mov     [SrcHeight], ecx
        lea     rdi, [RecBuf]
        push    rdi
        mov     edx, ecx
        mov     ecx, 54 / 2
        xor     eax, eax
        rep     stosw
        pop     rdi
        mov     word [rdi], 'BM'
        mov     eax, [SrcWidth]
        mov     [rdi + 18], eax
        mov     [rdi + 22], edx
        imul    eax, edx
        lea     eax, [eax * 3]          ; (the widths are all multiples of 4)
        mov     [rdi + 34], eax
        add     eax, 54
        mov     [rdi + 2], eax
        mov     dword [rdi + 10], 54
        mov     dword [rdi + 14], 40
        mov     dword [rdi + 26], 1 + 24 shl 16
        sys     DOS_WRITE, rsi, addr RecBuf, 54
        jc      .close
        mov     r12d, [SrcHeight]       ; from the bottom row up
.row:
        dec     r12d
        js      .close
        push    rsi
        call    pixel_row
        lea     rsi, [LineBuf]
        lea     rdi, [RecBuf]
        mov     ecx, [SrcWidth]
.pixel:
        lodsd
        mov     [rdi], ax
        shr     eax, 16
        mov     [rdi + 2], al
        add     rdi, 3
        dec     ecx
        jnz     .pixel
        pop     rsi
        mov     ecx, [SrcWidth]
        lea     r15d, [ecx * 3]
        sys     DOS_WRITE, rsi, addr RecBuf, r15
        jnc     .row
.close:
        sys     DOS_CLOSE, rsi
.cant:
        pop     r12
        pop     rbx
        ret
t_any_key       db      'Press any key to continue', 0
