; 07-CPU: what processor is this, and what can it do?
;
; The instruction CPUID asks the processor about itself. EAX says what you
; want to know, and the answers come back in EAX, EBX, ECX and EDX, many of
; them one bit each: 1 for yes, 0 for no.

include 'program.inc'

        program main

main:
        push    rbx                     ; (CPUID changes RBX)
        push    rsi
        sub     rsp, 40

        ; --- Who made it: question 0 gives 12 letters in EBX, EDX, ECX ----
        xor     eax, eax
        cpuid
        mov     [Maker], ebx
        mov     [Maker + 4], edx
        mov     [Maker + 8], ecx
        dos     DOS_PUTS, addr MadeBy
        dos     DOS_PUTS, addr Maker
        dos     DOS_PUTC, 10

        ; --- Its name: cpu_name is in SP-DOS's own file cpuname.asm -------
        call    cpu_name
        dos     DOS_PUTS, addr Named
        dos     DOS_PUTS, addr CpuName
        dos     DOS_PUTC, 10

        ; --- What it can do: questions 1 and 7 ----------------------------
        mov     eax, 1
        cpuid
        mov     [Answers], ecx
        mov     [Answers + 4], edx
        xor     eax, eax                ; question 7 only if there are that
        cpuid                           ; many: question 0 says how many
        cmp     eax, 7
        jb      list
        mov     eax, 7
        xor     ecx, ecx
        cpuid
        mov     [Answers + 8], ebx
list:
        lea     rsi, [Features]         ; RSI walks along the table
feature:
        movzx   eax, byte [rsi]         ; which answer (0, 1 or 2)
        cmp     al, 0xFF                ; the end of the table
        je      done
        movzx   ecx, byte [rsi + 1]     ; which bit in it
        add     rsi, 2
        lea     rdx, [Answers]
        mov     edx, [rdx + rax * 4]
        bt      edx, ecx                ; copies that bit to the carry flag
        lea     rcx, [Yes]
        jc      say
        lea     rcx, [No]
say:
        dos     DOS_PUTS, rcx
        dos     DOS_PUTS, rsi           ; the feature's name
        dos     DOS_PUTC, 10
skip:
        lodsb                           ; AL = [RSI], and RSI goes up by 1
        test    al, al
        jnz     skip                    ; past the name's 0
        jmp     feature
done:
        xor     eax, eax
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

MadeBy  db      'Maker: ', 0
Named   db      'Name:  ', 0
Yes     db      '  yes  ', 0
No      db      '  no   ', 0

; The table: which answer, which bit, and what it means.
Features:
        db      1, 26, 'SSE2: arithmetic on several numbers at once', 0
        db      0, 20, 'SSE4.2: more of it, and text searching', 0
        db      0, 28, 'AVX: the same, on 32 bytes at a time', 0
        db      2,  5, 'AVX2: whole numbers too', 0
        db      0, 23, 'POPCNT: counts the bits that are 1', 0
        db      0, 25, 'AES: encryption in one instruction', 0
        db      0, 30, 'RDRAND: random numbers from the hardware', 0
        db      0, 31, 'It says it runs in an emulator or virtual machine', 0
        db      0xFF

include 'cpuname.asm'

Answers rd      3
CpuName rb      52
Maker   rd      4                       ; 12 letters, and 0s after them

; Try this: add a line to the table. Intel's and AMD's manuals list all the
; bits. Question 1's EDX, bit 4, is the counter the next program uses.
