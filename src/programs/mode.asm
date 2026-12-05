; ===========================================================================
; SP-DOS - programs\mode.asm
;
; Chapter 25: MODE, the screen's text modes. On a real PC the firmware may
; start in 80 x 25 on a large screen, or in a mode with tiny letters;
; MODE lists what this screen offers and switches between them.
;
;   MODE        list the text modes          Mode  Size
;   MODE n      switch to mode n                0  80 x 25 (in use)
;                                               1  (not on this screen)
;                                               2  100 x 31
;
;   MODE -G          list the screen's resolutions, in pixels
;   MODE -G n        switch to resolution n: SP-DOS draws the letters itself
;   MODE -G n size   the same, with letters of that size (1, 2, 3...)
;   MODE -F file     use the typeface in a file (mode\font.asm reads it)
;   MODE -F          go back to SP-DOS's own typeface
;
; The switch lasts until SP-DOS restarts; put the command in STARTUP.BAT to
; have it every time.
; ===========================================================================

include 'program.inc'

        program main

; @book-begin mode
; ---------------------------------------------------------------------------
; main: RCX = the command line. Returns RAX = 0, or 2 if something was
; wrong (a bad option, or a mode this screen can't use).
; ---------------------------------------------------------------------------
main:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        lea     rdx, [Arg]
        call    arg_next
        jc      .list
        mov     rsi, rax                ; RSI = what comes after it
        lea     rcx, [Arg]
        call    arg_option
        jc      .number
        cmp     al, 'G'
        je      .pixels
        cmp     al, 'F'
        je      .typeface
        cmp     al, '?'
        jne     .bad_option
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.pixels:
        mov     rcx, rsi
        call    pixel_modes
        jmp     .out

.typeface:
        mov     rcx, rsi
        call    typeface
        jmp     .out

        ; MODE n: switch, then say what we switched to.
.number:
        lea     rcx, [Arg]
        call    str_to_num
        jc      .bad_number
        cmp     byte [rdx], 0           ; nothing may follow the number
        jne     .bad_number
        mov     rbx, rax
        dos     DOS_SETMODE, rbx
        jc      .no_mode
        dos     DOS_PUTS, addr t_now
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_colon
        mov     rcx, rbx
        call    put_size
        dos     DOS_PUTC, 10
        xor     eax, eax
        jmp     .out

        ; MODE: one line for each mode the firmware offers.
.list:
        dos     DOS_TEXTMODE, -1
        mov     rdi, rax                ; RDI = the mode in use
        mov     rsi, rdx                ; RSI = how many there are
        dos     DOS_PUTS, addr t_heading
        xor     ebx, ebx
.next:
        cmp     rbx, rsi
        jae     .listed
        dos     DOS_PUTS, addr t_indent
        cmp     rbx, 10                 ; line the numbers up on the right
        jae     .wide
        dos     DOS_PUTC, ' '
.wide:
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_gap
        mov     rcx, rbx
        call    put_size
        cmp     rbx, rdi
        jne     .eol
        dos     DOS_PUTS, addr t_in_use
.eol:
        dos     DOS_PUTC, 10
        inc     rbx
        jmp     .next
.listed:
        xor     eax, eax
        jmp     .out

.bad_option:
        lea     rcx, [Arg]
        call    bad_option
        mov     eax, 2
        jmp     .out
.no_mode:
        cmp     eax, ERR_BAD_NUMBER     ; no such mode on this screen
        jne     .error
        dos     DOS_EPUTS, addr t_no_mode
        dos     DOS_EPUTS, addr Arg
        dos     DOS_EPUTS, addr t_see_list
        mov     eax, 2
        jmp     .out
.bad_number:
        mov     eax, ERR_BAD_NUMBER
.error:
        mov     rcx, rax
        lea     rdx, [Arg]
        call    show_error
        mov     eax, 2
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; put_size: RCX = a text mode. Prints "100 x 31", or "(not on this screen)"
; if the firmware says this screen can't show that mode.
; ---------------------------------------------------------------------------
put_size:
        push    rbx
        sub     rsp, 32
        dos     DOS_TEXTMODE, rcx
        jc      .cant
        mov     rbx, rdx
        dos     DOS_PUTDEC, rax, 0
        dos     DOS_PUTS, addr t_by
        dos     DOS_PUTDEC, rbx, 0
        jmp     .out
.cant:
        dos     DOS_PUTS, addr t_cant
.out:
        add     rsp, 32
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; pixel_modes: RCX = what comes after -G. Nothing: list the resolutions, as the
; firmware gives them. A number: switch to it, with letters of the size in the
; next number, or one that suits it. Returns RAX = the exit code.
; ---------------------------------------------------------------------------
pixel_modes:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        lea     rdx, [Arg]
        call    arg_next
        jc      .list
        mov     rsi, rax
        call    arg_number
        jc      .bad_number
        mov     rbx, rax                ; RBX = the resolution
        dos     DOS_GFXMODE, rbx
        jc      .cant
        xor     edi, edi                ; RDI = the size, 0 for "what suits it"
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .switch
        call    arg_number
        jc      .bad_number
        test    rax, rax
        jz      .bad_number
        mov     rdi, rax
.switch:
        dos     DOS_SETGFX, rbx, rdi
        jc      .no_room
        mov     rdi, rax
        dos     DOS_PUTS, addr t_now_pixels
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_colon
        mov     rcx, rbx
        mov     rdx, rdi
        call    put_state
        xor     eax, eax
        jmp     .out

.list:
        dos     DOS_GFXMODE, -1
        jc      .error
        mov     rdi, rax
        mov     rsi, rdx
        dos     DOS_PUTS, addr t_pixels
        xor     ebx, ebx
.next:
        cmp     rbx, rsi
        jae     .listed
        dos     DOS_PUTS, addr t_indent
        cmp     rbx, 10
        jae     .wide
        dos     DOS_PUTC, ' '
.wide:
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_gap
        mov     rcx, rbx
        call    put_pixels
        cmp     rbx, rdi
        jne     .eol
        dos     DOS_PUTS, addr t_in_use
.eol:
        dos     DOS_PUTC, 10
        inc     rbx
        jmp     .next
.listed:
        xor     eax, eax
        jmp     .out

.cant:
        cmp     eax, ERR_BAD_NUMBER
        jne     .error
        dos     DOS_EPUTS, addr t_no_pixels
        dos     DOS_EPUTS, addr Arg
        dos     DOS_EPUTS, addr t_see_pixels
        mov     eax, 2
        jmp     .out
.no_room:
        cmp     eax, ERR_BAD_NUMBER
        jne     .error
        dos     DOS_EPUTS, addr t_no_room
        mov     eax, 2
        jmp     .out
.bad_number:
        mov     ecx, ERR_BAD_NUMBER
        lea     rdx, [Arg]
        call    show_error
        mov     eax, 2
        jmp     .out
.error:
        lea     rcx, [t_no_gop]
        cmp     eax, ERR_BAD_FUNCTION
        je      .say
        dos     DOS_ERRMSG, rax
        dos     DOS_EPUTS, rax
        lea     rcx, [t_eol]
.say:
        dos     DOS_EPUTS, rcx
        mov     eax, 2
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; typeface: RCX = what comes after -F: a file's name, and perhaps a size. With
; nothing there, SP-DOS's own typeface. Returns RAX = the exit code.
; ---------------------------------------------------------------------------
typeface:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        xor     edi, edi                ; RDI = the size, 0 for "what suits it"
        xor     esi, esi                ; RSI = the typeface, 0 for SP-DOS's own
        lea     rdx, [Arg]
        call    arg_next
        jc      .use
        mov     rbx, rax
        lea     rcx, [Arg]
        call    font_load
        jc      .cant
        lea     rsi, [FontRec]
        mov     rcx, rbx
        lea     rdx, [Arg]
        call    arg_next
        jc      .use
        call    arg_number
        jc      .bad_number
        test    rax, rax
        jz      .bad_number
        mov     rdi, rax
.use:
        dos     DOS_GFXMODE, -1         ; the resolution stays as it is
        jc      .no_pixels
        mov     rbx, rax
        dos     DOS_SETFONT, rsi
        jc      .error
        dos     DOS_SETGFX, rbx, rdi
        jc      .no_room
        mov     rdi, rax
        test    rsi, rsi
        jz      .own
        dos     DOS_PUTS, addr t_font
        dos     DOS_PUTDEC, [FontRec + FT.Width], 0
        dos     DOS_PUTS, addr t_by
        dos     DOS_PUTDEC, [FontRec + FT.Height], 0
        dos     DOS_PUTS, addr t_colon
        jmp     .state
.own:
        dos     DOS_PUTS, addr t_own_font
.state:
        mov     rcx, rbx
        mov     rdx, rdi
        call    put_state
        xor     eax, eax
        jmp     .out
.cant:
        test    rax, rax
        jnz     .error
        dos     DOS_EPUTS, addr Arg
        dos     DOS_EPUTS, addr t_no_font
        jmp     .failed
.no_room:
        cmp     eax, ERR_BAD_NUMBER
        jne     .error
        dos     DOS_EPUTS, addr t_no_room
        jmp     .failed
.no_pixels:
        dos     DOS_EPUTS, addr t_no_gop
        jmp     .failed
.bad_number:
        mov     eax, ERR_BAD_NUMBER
.error:
        mov     rcx, rax
        lea     rdx, [Arg]
        call    show_error
.failed:
        mov     eax, 2
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; put_state: RCX = the resolution in use, RDX = the size of the letters. Prints
; "1280 x 800 pixels, 160 x 50 letters of size 1" and ends the line.
put_state:
        push    rbx
        push    rdi
        sub     rsp, 40
        mov     rdi, rdx
        call    put_pixels
        dos     DOS_PUTS, addr t_letters
        dos     DOS_SCREEN
        mov     rbx, rdx
        dos     DOS_PUTDEC, rax, 0
        dos     DOS_PUTS, addr t_by
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_size
        dos     DOS_PUTDEC, rdi, 0
        dos     DOS_PUTC, 10
        add     rsp, 40
        pop     rdi
        pop     rbx
        ret

; arg_number: RAX = the number in Arg. Carry set if it isn't one.
arg_number:
        sub     rsp, 40
        lea     rcx, [Arg]
        call    str_to_num
        jc      .out
        cmp     byte [rdx], 0
        je      .out                    ; (equal: the carry is clear)
        stc
.out:
        lea     rsp, [rsp + 40]
        ret

; put_pixels: RCX = a resolution's number. Prints "1024 x 768".
put_pixels:
        push    rbx
        sub     rsp, 32
        dos     DOS_GFXMODE, rcx
        jc      .cant
        mov     rbx, rdx
        dos     DOS_PUTDEC, rax, 0
        dos     DOS_PUTS, addr t_by
        dos     DOS_PUTDEC, rbx, 0
        jmp     .out
.cant:
        dos     DOS_PUTS, addr t_cant
.out:
        add     rsp, 32
        pop     rbx
        ret

t_help          db      'MODE      lists the screen', 39, 's text modes', 10
                db      'MODE n    switches to mode n (until SP-DOS restarts)', 10
                db      'MODE -G   lists the screen', 39, 's resolutions, in pixels', 10
                db      'MODE -G n switches to resolution n. Another number after it is', 10
                db      '          the size of the letters: 1 is the smallest', 10
                db      'MODE -F file  uses the typeface in a file (.PSF). A size can follow', 10
                db      'MODE -F   goes back to SP-DOS', 39, 's own typeface', 10
                db      'MODE 0    goes back to the firmware', 39, 's letters', 10, 0
t_pixels        db      '  No  Pixels', 10, 0
t_now_pixels    db      'Resolution ', 0
t_font          db      'Typeface ', 0
t_own_font      db      'SP-DOS', 39, 's own typeface: ', 0
t_no_font       db      ' isn', 39, 't a typeface SP-DOS can use.', 10, 0
t_letters       db      ' pixels, ', 0
t_size          db      ' letters of size ', 0
t_no_room       db      'That would leave no room for 80 x 25 letters. Choose a smaller size, or', 10
                db      'a larger resolution.', 10, 0
t_no_pixels     db      'This screen has no resolution ', 0
t_see_pixels    db      '. Type MODE -G for the list.', 10, 0
t_no_gop        db      'This PC', 39, 's firmware can', 39, 't draw pixels.', 10, 0
t_eol           db      10, 0
t_heading       db      'Mode  Size', 10, 0
t_indent        db      '  ', 0
t_gap           db      '  ', 0
t_by            db      ' x ', 0
t_in_use        db      ' (in use)', 0
t_cant          db      '(not on this screen)', 0
t_now           db      'Text mode ', 0
t_no_mode       db      'This screen has no text mode ', 0
t_see_list      db      '. Type MODE for the list.', 10, 0
t_colon         db      ': ', 0

include 'mode\font.asm'
include 'lib\proglib.asm'
include '..\lib\string.asm'

Arg             rb      LINE_MAX + 1
        font_data
