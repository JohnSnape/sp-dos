; 06-FILES: write a text file, then open it again, show it and count its
; lines.
;
; An open file has a number, its "handle". DOS_CREATE and DOS_OPEN give you
; one, and the other calls want it.

include 'program.inc'

        program main

main:
        push    rbx
        push    rsi
        sub     rsp, 40

        ; --- Write it -----------------------------------------------------
        dos     DOS_CREATE, addr FileName       ; (an old one is emptied)
        jc      failed                  ; carry set: it can't be made
        mov     rbx, rax                ; RBX = its handle
        dos     DOS_WRITE, rbx, addr Text, TEXT_SIZE
        jc      failed
        dos     DOS_CLOSE, rbx          ; now it's really on the disk

        ; --- Read it back -------------------------------------------------
        dos     DOS_OPEN, addr FileName, OPEN_READ
        jc      failed
        mov     rbx, rax
        xor     esi, esi                ; RSI = lines so far
block:
        dos     DOS_READ, rbx, addr Buffer, BUFFER_SIZE
        jc      failed
        test    rax, rax                ; RAX = how many bytes; 0 at the end
        jz      ended
        mov     [Count], rax
        dos     DOS_WRITE, STDOUT, addr Buffer, rax     ; to the screen
        lea     rdx, [Buffer]
        mov     rcx, [Count]
next:
        cmp     byte [rdx], 10          ; every line ends in 13, 10
        jne     not_an_end
        inc     rsi
not_an_end:
        inc     rdx
        dec     rcx
        jnz     next
        jmp     block
ended:
        dos     DOS_CLOSE, rbx
        dos     DOS_PUTDEC, rsi, 0
        dos     DOS_PUTS, addr Lines
        xor     eax, eax
        jmp     finish

; Whatever went wrong, RAX has the error's number, and DOS_ERRMSG knows what
; to say about it.
failed:
        dos     DOS_ERRMSG, rax
        dos     DOS_PUTS, rax
        dos     DOS_PUTC, 10
        mov     eax, 2                  ; exit code 2: something was wrong
finish:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

FileName db     'GARDEN.TXT', 0
Lines   db      ' lines in GARDEN.TXT', 10, 0

Text    db      'Beans, May to August', 13, 10
        db      'Leeks, March to November', 13, 10
        db      'Garlic, October to July', 13, 10
TEXT_SIZE = $ - Text                    ; $ is "here": the distance from Text

BUFFER_SIZE = 512
Count   dq      ?
Buffer  rb      BUFFER_SIZE

; Try this: lock the file (LOCK GARDEN.TXT) and run the program again.
; Then make it show the file named on its command line. When a program
; starts, RCX is the address of what was typed after its name.
