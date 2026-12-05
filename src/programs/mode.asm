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
; The switch lasts until SP-DOS restarts; put MODE n in STARTUP.BAT to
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
        lea     rcx, [Arg]
        call    arg_option
        jc      .number
        cmp     al, '?'
        jne     .bad_option
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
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

t_help          db      'MODE      lists the screen', 39, 's text modes', 10
                db      'MODE n    switches to mode n (until SP-DOS restarts)', 10, 0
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

include 'lib\proglib.asm'
include '..\lib\string.asm'

Arg             rb      LINE_MAX + 1
