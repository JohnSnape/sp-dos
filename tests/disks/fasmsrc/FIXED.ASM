; Holds an address of its own: the two builds must differ.
include 'program.inc'
        program main
main:
        xor     eax, eax
        ret
        dq      main
