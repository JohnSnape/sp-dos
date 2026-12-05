; ===========================================================================
; SP-DOS - kernel\kernel.asm
;
; Chapter 6: the kernel's own start-up, and the values every layer shares.
;
; The firmware hands boot.asm two values; the kernel keeps them, along with
; the addresses of the firmware's two big service tables, so that any part
; of SP-DOS can reach the firmware.
;
;   kernel_init     keep the firmware's values, switch off the watchdog,
;                   start the firmware layer
; ===========================================================================

section '.text' code executable readable

; @book-begin kernelinit
; ---------------------------------------------------------------------------
; kernel_init: RCX = image handle, RDX = system table (as the firmware
; gave them to boot.asm).
; ---------------------------------------------------------------------------
kernel_init:
        sub     rsp, 40
        mov     [ImageHandle], rcx
        mov     [SystemTable], rdx
        mov     rax, [rdx + SYSTEM_TABLE.BootServices]
        mov     [BootServices], rax
        mov     rax, [rdx + SYSTEM_TABLE.RuntimeServices]
        mov     [RuntimeServices], rax

        ; SP-DOS runs for hours: switch off the firmware's five-minute
        ; watchdog (a timeout of 0 disables it).
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.SetWatchdogTimer], 0, 0, 0, 0

        ; Start the firmware layer.
        call    con_init

        add     rsp, 40
        ret
; @book-end

section '.data' data readable writeable

ImageHandle     dq      0               ; this program, to the firmware
SystemTable     dq      0               ; the firmware's main table
BootServices    dq      0               ; ...and its two service tables
RuntimeServices dq      0
