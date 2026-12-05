; 03-NUMBERS: ask for two numbers, and do arithmetic with them.
;
; What's typed is text: the characters '1' and '2', not the number 12.
; str_to_num, in SP-DOS's own file string.asm, turns one into the other.

include 'program.inc'

        program main

main:
        push    rbx             ; RBX and RSI have to come back as they were,
        push    rsi             ; so they're saved here, and put back at the end
        sub     rsp, 40         ; (two pushes are 16 bytes, so it's still 40)

        lea     rcx, [AskFirst]
        call    ask_number
        mov     rbx, rax        ; RBX = the first number
        lea     rcx, [AskSecond]
        call    ask_number
        mov     rsi, rax        ; RSI = the second number

        dos     DOS_PUTS, addr Sum
        lea     rcx, [rbx + rsi]
        call    show_number

        dos     DOS_PUTS, addr Product
        mov     rcx, rbx
        imul    rcx, rsi
        call    show_number

        test    rsi, rsi        ; the processor can't divide by 0, and stops
        jz      no_division     ; the program if you try
        xor     edx, edx        ; DIV divides RDX and RAX together, so RDX
        mov     rax, rbx        ; has to be 0
        div     rsi             ; RAX = the answer, RDX = what's left over
        mov     rbx, rdx
        mov     rsi, rax
        dos     DOS_PUTS, addr Quotient
        mov     rcx, rsi
        call    show_number
        dos     DOS_PUTS, addr Rest
        mov     rcx, rbx
        call    show_number
        jmp     done
no_division:
        dos     DOS_PUTS, addr Zero
done:
        xor     eax, eax
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; ask_number: RCX = a question. Asks it until a number is typed.
; Returns RAX = the number.
ask_number:
        push    rbx
        sub     rsp, 32         ; (one push: now it's 32)
        mov     rbx, rcx
.ask:
        dos     DOS_PUTS, rbx
        dos     DOS_READLINE, addr Line, LINE_MAX
        jc      .stop           ; no more input
        lea     rcx, [Line]
        call    str_to_num      ; RAX = the number; carry set if there's none
        jnc     .out
        dos     DOS_PUTS, addr NotNumber
        jmp     .ask
.stop:
        dos     DOS_EXIT, 1     ; end the program from here
.out:
        add     rsp, 32
        pop     rbx
        ret

; show_number: RCX = a number. Prints it, with commas, and a new line.
show_number:
        sub     rsp, 40
        dos     DOS_PUTDEC, rcx, 1
        dos     DOS_PUTC, 10
        add     rsp, 40
        ret

AskFirst  db    'The first number?  ', 0
AskSecond db    'The second number? ', 0
NotNumber db    "That isn't a number.", 10, 0
Sum       db    'Added:      ', 0
Product   db    'Multiplied: ', 0
Quotient  db    'Divided:    ', 0
Rest      db    'Left over:  ', 0
Zero      db    "Nothing can be divided by 0.", 10, 0

include 'string.asm'            ; str_to_num, and other routines for text

Line    rb      LINE_MAX + 1

; Try this: subtract them too. If the second is bigger, the answer is below
; 0, and DOS_PUTDEC can't show that. Swap them first, and print a '-'.
