; ===========================================================================
; SP-DOS - programs\hello.asm
;
; Chapter 17: the first SP-DOS program, HELLO.SPX.
;
; It shows what a program is given when it starts: its command line, its
; own pathname, and 0/, which SP-DOS sets to the folder the program came
; from. If the command line is a number, HELLO ends with that number as
; its exit code, through DOS_EXIT, from inside a subroutine.
;
;   HELLO               /SYSTEM/>hello one two
;   HELLO 3             Hello from an SP-DOS program!
;                       Command line: one two
;                       My pathname:  /SYSTEM/SPDOS/HELLO.SPX
;                       Prefix 0/:    /SYSTEM/SPDOS/
; ===========================================================================

include 'program.inc'

        program main

; @book-begin hello
; ---------------------------------------------------------------------------
; main: RCX = the command line, RDX = this program's full pathname.
; Returns RAX = the exit code.
; ---------------------------------------------------------------------------
main:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rcx                ; RBX = the command line
        mov     rsi, rdx                ; RSI = our pathname
        dos     DOS_PUTS, addr t_hello
        dos     DOS_PUTS, addr t_line
        dos     DOS_PUTS, rbx
        dos     DOS_PUTS, addr t_path
        dos     DOS_PUTS, rsi
        dos     DOS_PUTS, addr t_zero
        dos     DOS_GETPREFIX, 0, addr Prefix
        dos     DOS_PUTS, addr Prefix
        dos     DOS_PUTC, 10

        mov     rcx, rbx                ; a number on the command line?
        call    str_to_num
        jc      .done
        mov     rcx, rax
        call    quit                    ; never comes back
.done:
        xor     eax, eax                ; exit code 0: all went well
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; quit: RCX = an exit code. End the program right here, however deep in
; subroutines it is: DOS_EXIT doesn't return.
quit:
        sub     rsp, 40
        mov     rbx, rcx
        dos     DOS_PUTS, addr t_leaving
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTC, 10
        dos     DOS_EXIT, rbx
; @book-end

t_hello         db      'Hello from an SP-DOS program!', 10, 0
t_line          db      'Command line: ', 0
t_path          db      10, 'My pathname:  ', 0
t_zero          db      10, 'Prefix 0/:    ', 0
t_leaving       db      'Leaving with exit code ', 0
Prefix          rb      PATH_MAX + 2

include '..\lib\string.asm'
