; ===========================================================================
; SP-DOS - lib\cpuname.asm
;
; Chapter 25: cpu_name, the processor's own name for itself. SYSINFO and
; COMMAND's start-up screen each include a copy. The program reserves
; CpuName, 52 bytes.
; ===========================================================================

; ---------------------------------------------------------------------------
; cpu_name: fills CpuName with the processor's name, from the CPUID
; instruction. CPUID takes a question in EAX and answers in EAX, EBX, ECX
; and EDX. Question 0x80000000 asks how many "extended" questions this
; processor answers; 0x80000002, 0x80000003 and 0x80000004 each give 16
; characters of its name, 48 in all. A processor too old for those gives
; only its maker's name, from question 0, in EBX, EDX, ECX (in that order).
; CPUID changes RBX, which a routine must keep, so it's saved first.
; ---------------------------------------------------------------------------
cpu_name:
        push    rbx
        push    rdi
        lea     rdi, [CpuName]
        mov     eax, 0x80000000
        cpuid
        cmp     eax, 0x80000004
        jb      .maker
        mov     r8d, 0x80000002
.part:
        mov     eax, r8d
        cpuid
        mov     [rdi], eax
        mov     [rdi + 4], ebx
        mov     [rdi + 8], ecx
        mov     [rdi + 12], edx
        add     rdi, 16
        inc     r8d
        cmp     r8d, 0x80000004
        jbe     .part
        mov     byte [rdi], 0
        jmp     .out
.maker:
        xor     eax, eax
        cpuid
        mov     [rdi], ebx
        mov     [rdi + 4], edx
        mov     [rdi + 8], ecx
        mov     byte [rdi + 12], 0
.out:
        pop     rdi
        pop     rbx
        ret
