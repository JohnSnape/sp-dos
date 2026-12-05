; 08-PRIMES: all the prime numbers up to a limit, with the sieve of
; Eratosthenes.
;
;       08-PRIMES               up to 1,000
;       08-PRIMES 100000        up to 100,000
;       08-PRIMES 5000000 -C    only how many there are
;
; The sieve needs one byte for every number, so how much memory it needs
; depends on what's typed. DOS_ALLOC gives a program a block of memory while
; it runs.

include 'program.inc'

        program main

main:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32                 ; (three pushes)
        mov     rbx, rcx                ; RBX = what was typed after the name

        ; --- The command line ---------------------------------------------
        mov     rsi, 1000               ; RSI = the limit
        call    str_to_num              ; (RCX is still the command line)
        jc      no_number
        mov     rsi, rax
        mov     rbx, rdx                ; what comes after the number
no_number:
        mov     rcx, rbx
        call    str_skip_spaces
        mov     rcx, rax
        lea     rdx, [OnlyCount]
        call    str_compare             ; EAX = 0 if they're the same
        test    eax, eax
        sete    [CountOnly]

        ; --- The memory: one byte for each number from 0 to the limit -----
        lea     rcx, [rsi + 1]
        dos     DOS_ALLOC, rcx
        jc      no_memory
        mov     rdi, rax                ; RDI = the block
        mov     rcx, rsi                ; fill it with 1s: "could be prime"
.fill:
        mov     byte [rdi + rcx], 1
        dec     rcx
        jns     .fill

        ; --- The sieve ----------------------------------------------------
        ; Start at 2. Every multiple of 2 after that isn't prime. The next
        ; number still marked is 3: every multiple of 3 isn't prime. And so
        ; on, until a number times itself is past the limit.
        mov     ecx, 2
.number:
        mov     rax, rcx
        mul     rcx                     ; RAX = the number times itself
        jc      .sieved
        cmp     rax, rsi
        ja      .sieved
        cmp     byte [rdi + rcx], 0
        je      .next
.multiple:
        mov     byte [rdi + rax], 0
        add     rax, rcx
        cmp     rax, rsi
        jbe     .multiple
.next:
        inc     rcx
        jmp     .number
.sieved:

        ; --- Show what's left ---------------------------------------------
        mov     ebx, 2                  ; RBX = the number
.show:
        cmp     rbx, rsi
        ja      .shown
        cmp     byte [rdi + rbx], 0
        je      .not_prime
        inc     qword [Primes]
        cmp     [CountOnly], 0
        jne     .not_prime
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTC, ' '
.not_prime:
        inc     rbx
        jmp     .show
.shown:
        cmp     [CountOnly], 0
        jne     .total
        dos     DOS_PUTC, 10
.total:
        dos     DOS_PUTDEC, [Primes], 1
        dos     DOS_PUTS, addr Found
        dos     DOS_PUTDEC, rsi, 1
        dos     DOS_PUTC, 10
        dos     DOS_FREE, rdi           ; give the memory back
        xor     eax, eax
        jmp     finish
no_memory:
        dos     DOS_ERRMSG, rax
        dos     DOS_PUTS, rax
        dos     DOS_PUTC, 10
        mov     eax, 2
finish:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

OnlyCount db    '-C', 0
Found   db      ' primes up to ', 0

include 'string.asm'

Primes    dq    ?
CountOnly db    ?

; Try this: how long does it take? RDTSC puts a counter that goes up all the
; time in EDX (the high half) and EAX (the low half). Read it before and
; after the sieve, and show the difference.
