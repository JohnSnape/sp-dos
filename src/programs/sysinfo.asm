; ===========================================================================
; SP-DOS - programs\sysinfo.asm
;
; Chapter 25: SYSINFO, the first thing to run on a new PC. It shows what
; SP-DOS found out about the machine and its firmware, which is what
; differs from one PC to the next:
;
;   /SYSTEM/>sysinfo
;   Firmware:     EDK II, revision 0x00010000
;   UEFI version: 2.70
;   Secure Boot:  off
;   Processor:    QEMU Virtual CPU version 2.5+
;   Memory:       256 MB, 225 MB free
;   Screen:       80 x 25, text mode 0 of 3 (see MODE)
;   Started from: PciRoot(0x0)/Pci(0x2,0x0)
;   SP-DOS file:  \EFI\BOOT\BOOTX64.EFI
;   SP-DOS:       version 0.25
;
; It only reads, so it's safe on any computer.
; ===========================================================================

include 'program.inc'

        program main

; ---------------------------------------------------------------------------
; main: RCX = the command line. Returns RAX = 0, or 2 for a bad option.
; ---------------------------------------------------------------------------
main:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        lea     rdx, [Arg]
        call    arg_next
        jc      .show
        lea     rcx, [Arg]
        call    arg_option
        jc      .bad_option
        cmp     al, '?'
        jne     .bad_option
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.bad_option:
        lea     rcx, [Arg]
        call    bad_option
        mov     eax, 2
        jmp     .out

.show:
        dos     DOS_SYSINFO, addr Info

        ; The firmware: who made it, and their revision number.
        dos     DOS_PUTS, addr t_firmware
        lea     rcx, [Info + SI.Vendor]
        call    put_known
        dos     DOS_PUTS, addr t_revision
        mov     ecx, dword [Info + SI.FwRevision]
        dos     DOS_PUTHEX, rcx, 8
        dos     DOS_PUTC, 10

        call    show_uefi
        call    show_secure_boot

        ; The processor's own name for itself.
        dos     DOS_PUTS, addr t_processor
        call    cpu_name
        lea     rcx, [CpuName]
.skip:
        cmp     byte [rcx], ' '         ; (Intel pads the name with spaces
        jne     .named                  ; at the front)
        inc     rcx
        jmp     .skip
.named:
        dos     DOS_PUTS, rcx
        dos     DOS_PUTC, 10

        ; Memory: all of it, and how much is still free, in megabytes.
        dos     DOS_PUTS, addr t_memory
        dos     DOS_SYSMEM
        jc      .no_memory
        mov     rbx, rdx                ; what the firmware has free...
        shr     rax, 20
        dos     DOS_PUTDEC, rax, 1
        dos     DOS_MEMINFO, addr MemTable
        add     rbx, [MemTable + 16]    ; ...and what SP-DOS has
        dos     DOS_PUTS, addr t_mb
        shr     rbx, 20
        dos     DOS_PUTDEC, rbx, 1
        dos     DOS_PUTS, addr t_mb_free
        jmp     .screen
.no_memory:
        dos     DOS_PUTS, addr t_not_known
        dos     DOS_PUTC, 10

        ; The screen: its size, and which of its text modes is in use.
.screen:
        dos     DOS_PUTS, addr t_screen
        dos     DOS_SCREEN
        mov     rbx, rdx
        dos     DOS_PUTDEC, rax, 0
        dos     DOS_PUTS, addr t_by
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_mode
        dos     DOS_TEXTMODE, -1
        mov     rbx, rdx
        dos     DOS_PUTDEC, rax, 0
        dos     DOS_PUTS, addr t_of
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_see_mode

        ; Where SP-DOS started from.
        dos     DOS_PUTS, addr t_from
        lea     rcx, [Info + SI.BootDevice]
        call    put_known
        dos     DOS_PUTC, 10
        dos     DOS_PUTS, addr t_file
        lea     rcx, [Info + SI.BootFile]
        call    put_known
        dos     DOS_PUTC, 10

        dos     DOS_PUTS, addr t_spdos
        dos     DOS_VERSION
        mov     rbx, rax
        shr     rax, 8
        dos     DOS_PUTDEC, rax, 0
        dos     DOS_PUTC, '.'
        movzx   ecx, bl
        cmp     ecx, 10                 ; minor numbers have two digits
        jae     .minor
        dos     DOS_PUTC, '0'
        movzx   ecx, bl
.minor:
        dos     DOS_PUTDEC, rcx, 0
        dos     DOS_PUTC, 10
        xor     eax, eax
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; put_known: RCX = a string. Prints it, or "(not known)" if it's empty.
; ---------------------------------------------------------------------------
put_known:
        sub     rsp, 40
        cmp     byte [rcx], 0
        jne     .put
        lea     rcx, [t_not_known]
.put:
        dos     DOS_PUTS, rcx
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; show_uefi: the UEFI version. The firmware gives it as major * 65536 +
; minor, with the minor number written as two digits: 2.70 is UEFI 2.7,
; 2.31 is 2.3.1, 2.100 is 2.10. So the minor number's last digit is a
; third part of the version, shown only when it isn't 0.
; ---------------------------------------------------------------------------
show_uefi:
        push    rbx
        sub     rsp, 32
        dos     DOS_PUTS, addr t_uefi
        mov     ebx, dword [Info + SI.UefiRevision]
        mov     ecx, ebx
        shr     ecx, 16
        dos     DOS_PUTDEC, rcx, 0
        dos     DOS_PUTC, '.'
        movzx   eax, bx                 ; the minor number
        xor     edx, edx
        mov     ecx, 10
        div     ecx                     ; EAX = tens, EDX = last digit
        mov     ebx, edx
        dos     DOS_PUTDEC, rax, 0
        test    ebx, ebx
        jz      .done
        dos     DOS_PUTC, '.'
        dos     DOS_PUTDEC, rbx, 0
.done:
        dos     DOS_PUTC, 10
        add     rsp, 32
        pop     rbx
        ret

; @book-begin secureboot
; ---------------------------------------------------------------------------
; show_secure_boot: is the firmware checking the signature of every program
; it starts? SP-DOS isn't signed, so if Secure Boot were on, the firmware
; would never have started it; on a running SP-DOS this shows "off". The
; second variable, SetupMode, says whether any keys have been set up at
; all: a PC in setup mode can't check anything yet.
; ---------------------------------------------------------------------------
show_secure_boot:
        sub     rsp, 40
        dos     DOS_PUTS, addr t_secure
        mov     al, [Info + SI.SecureBoot]
        cmp     al, 0xFF
        je      .unsupported
        lea     rcx, [t_on]
        test    al, al
        jnz     .say
        lea     rcx, [t_off]
        cmp     byte [Info + SI.SetupMode], 1
        jne     .say
        lea     rcx, [t_off_setup]
.say:
        dos     DOS_PUTS, rcx
        add     rsp, 40
        ret
.unsupported:
        dos     DOS_PUTS, addr t_no_secure
        add     rsp, 40
        ret
; @book-end

; @book-begin cpuid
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
; @book-end

t_help          db      'SYSINFO shows what SP-DOS knows about this computer:', 10
                db      'its firmware, Secure Boot, processor, memory, screen,', 10
                db      'and the device SP-DOS started from.', 10, 0
t_firmware      db      'Firmware:     ', 0
t_revision      db      ', revision 0x', 0
t_uefi          db      'UEFI version: ', 0
t_secure        db      'Secure Boot:  ', 0
t_on            db      'on', 10, 0
t_off           db      'off', 10, 0
t_off_setup     db      'off (setup mode: no keys set up)', 10, 0
t_no_secure     db      'not offered by this firmware', 10, 0
t_processor     db      'Processor:    ', 0
t_memory        db      'Memory:       ', 0
t_mb            db      ' MB, ', 0
t_mb_free       db      ' MB free', 10, 0
t_screen        db      'Screen:       ', 0
t_by            db      ' x ', 0
t_mode          db      ', text mode ', 0
t_of            db      ' of ', 0
t_see_mode      db      ' (see MODE)', 10, 0
t_from          db      'Started from: ', 0
t_file          db      'SP-DOS file:  ', 0
t_spdos         db      'SP-DOS:       version ', 0
t_not_known     db      '(not known)', 0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Buffers (reserved at the end: no room in the file).
Arg             rb      LINE_MAX + 1
CpuName         rb      52
Info            rb      SI_SIZE
MemTable        rq      6               ; for DOS_MEMINFO
