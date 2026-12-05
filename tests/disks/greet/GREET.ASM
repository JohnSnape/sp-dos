include 'program.inc'

        program main

main:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx                ; RBX = the command line
        dos     DOS_PUTS, addr t_hello
        dos     DOS_PUTS, rbx
        dos     DOS_PUTC, 10
        xor     eax, eax                ; exit code 0: all went well
        add     rsp, 32
        pop     rbx
        ret

t_hello db      'Hello, ', 0
