; 02-INPUT: ask for a name, and answer. An empty line ends it.

include 'program.inc'

        program main

NAME_MAX = 40                   ; the longest name we accept

main:
        sub     rsp, 40
again:
        dos     DOS_PUTS, addr Question
        dos     DOS_READLINE, addr Name, NAME_MAX
        jc      done            ; carry set: there's no more input (Ctrl-Z)
        test    rax, rax        ; RAX = how many characters were typed
        jz      done            ; none: stop

        dos     DOS_PUTS, addr Answer1
        dos     DOS_PUTS, addr Name
        dos     DOS_PUTS, addr Answer2
        jmp     again           ; and ask again
done:
        dos     DOS_PUTS, addr Bye
        xor     eax, eax
        add     rsp, 40
        ret

Question db     "What's your name? ", 0
Answer1 db      'Hello, ', 0
Answer2 db      '!', 10, 0
Bye     db      'Goodbye!', 10, 0

; Space for what's typed. "rb" reserves bytes without putting anything in
; the program's file, if it's at the very end of the source. One more than
; the longest name, for the 0 at the end.
Name    rb      NAME_MAX + 1

; Try this: make it say goodbye by name.
