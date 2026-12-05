; 09-GUESS: guess the number, a small game that uses a bit of everything.

include 'program.inc'

        program main

HIGHEST = 100                   ; the number is from 1 to this

main:
        push    rbx
        push    rsi
        sub     rsp, 40
game:
        rdtsc                   ; a counter that never stops: its low part is
        xor     edx, edx        ; as good as a random number
        mov     ecx, HIGHEST
        div     ecx             ; EDX = the remainder, 0 to HIGHEST - 1
        lea     ebx, [edx + 1]  ; RBX = the number
        xor     esi, esi        ; RSI = guesses so far

        dos     DOS_PUTS, addr Intro
        dos     DOS_PUTDEC, HIGHEST, 0
        dos     DOS_PUTS, addr Intro2
guess:
        dos     DOS_PUTS, addr Prompt
        dos     DOS_READLINE, addr Line, LINE_MAX
        jc      quit
        test    rax, rax        ; an empty line gives up
        jz      give_up
        lea     rcx, [Line]
        call    str_to_num
        jc      not_number
        inc     esi
        cmp     rax, rbx
        je      right
        lea     rcx, [TooLow]
        jb      say             ; (LEA doesn't change the flags CMP set)
        lea     rcx, [TooHigh]
say:
        dos     DOS_PUTS, rcx
        jmp     guess
not_number:
        dos     DOS_PUTS, addr NotNumber
        jmp     guess
give_up:
        dos     DOS_PUTS, addr ItWas
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTC, 10
        jmp     another
right:
        dos     DOS_COLOR, 10   ; light green
        dos     DOS_PUTS, addr Right
        dos     DOS_COLOR, 7
        dos     DOS_PUTDEC, rsi, 0
        lea     rcx, [Guesses]
        cmp     esi, 1
        jne     many
        lea     rcx, [Guess1]
many:
        dos     DOS_PUTS, rcx
another:
        dos     DOS_PUTS, addr Again
        dos     DOS_GETKEY
        or      al, 0x20        ; Y and y are the same: this makes it small
        mov     ebx, eax
        dos     DOS_PUTC, 10
        cmp     bl, 'y'
        je      game
quit:
        xor     eax, eax
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

Intro   db      10, "I'm thinking of a number from 1 to ", 0
Intro2  db      '. An empty line gives up.', 10, 0
Prompt  db      'Your guess? ', 0
TooLow  db      'Too low.', 10, 0
TooHigh db      'Too high.', 10, 0
NotNumber db    "That isn't a number.", 10, 0
Right   db      "That's it! ", 0
Guesses db      ' guesses.', 10, 0
Guess1  db      ' guess!', 10, 0
ItWas   db      'It was ', 0
Again   db      'Another game? (Y/N) ', 0

include 'string.asm'

Line    rb      LINE_MAX + 1

; Try this: let the player choose the highest number. With the best way of
; guessing, seven guesses are always enough for 1 to 100. Can you write a
; program that does the guessing?
