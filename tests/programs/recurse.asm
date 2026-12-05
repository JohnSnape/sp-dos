; ===========================================================================
; SP-DOS test program - RECURSE.SPX
;
; Prints a * and runs itself, until SP-DOS says too many programs are
; running inside each other.
; ===========================================================================

include 'program.inc'

        program main

main:
        sub     rsp, 40
        mov     [Self], rdx
        dos     DOS_PUTC, '*'
        dos     DOS_EXEC, [Self], 0
        jnc     .out
        mov     [Error], rax
        dos     DOS_PUTC, 10
        dos     DOS_ERRMSG, [Error]
        dos     DOS_PUTS, rax
        dos     DOS_PUTC, 10
.out:
        xor     eax, eax
        add     rsp, 40
        ret

Self            dq      0
Error           dq      0
