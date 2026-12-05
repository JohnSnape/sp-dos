; ===========================================================================
; SP-DOS - fw\time.asm
;
; Chapter 9: the firmware's clock.
;
;   fw_get_time     read the clock into a 16-byte EFI_TIME
;   fw_set_time     set the clock from a 16-byte EFI_TIME
; ===========================================================================

section '.text' code executable readable

; fw_get_time: RCX = a 16-byte EFI_TIME to fill in. Carry set on failure.
fw_get_time:
        sub     rsp, 40
        mov     rax, [RuntimeServices]
        uefi    [rax + RUNTIME_SERVICES.GetTime], rcx, 0
        jmp     fw_time_status

; fw_set_time: RCX = a 16-byte EFI_TIME to set. Carry set on failure.
fw_set_time:
        sub     rsp, 40
        mov     rax, [RuntimeServices]
        uefi    [rax + RUNTIME_SERVICES.SetTime], rcx

; Both end here: turn the firmware's status into SP-DOS's carry flag.
fw_time_status:
        add     rsp, 40
        test    rax, rax
        js      .fail
        clc
        ret
.fail:
        mov     eax, ERR_FIRMWARE
        stc
        ret
