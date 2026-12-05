; 01-HELLO: print a line and end.
;
; To try it, type:
;
;       EDIT 01-HELLO.ASM
;
; and press F6. EDIT saves the file, assembles it with FASM, and runs the
; program it makes, 01-HELLO.SPX. Then change the text at the bottom and
; press F6 again. (Or do it by hand: FASM 01-HELLO.ASM, then 01-HELLO.)

include 'program.inc'           ; the names of SP-DOS's calls, and macros

        program main            ; the program starts at the label "main"

main:
        sub     rsp, 40         ; (every program starts like this: see below)

        dos     DOS_PUTS, addr Hello    ; print the text at the label Hello

        xor     eax, eax        ; the exit code: 0 means all went well
        add     rsp, 40         ; undo the first line
        ret                     ; back to SP-DOS

; The text. The 10 starts a new line, and the 0 says where the text ends.
Hello   db      'Hello from my first program!', 10, 0

; About "sub rsp, 40": RSP is where the stack is. Every routine we call may
; use 32 bytes there, and RSP has to be a multiple of 16 at the call. It's 8
; off when a program starts, so we take 32 + 8 = 40, and give it back at
; the end.
