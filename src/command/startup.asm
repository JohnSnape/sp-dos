; ===========================================================================
; SP-DOS - command\startup.asm
;
; What COMMAND shows when the computer has just started: the version, and
; what SP-DOS found, the way a PC's start-up messages did.
;
;   SP-DOS version 0.30
;
;   Processor  Intel(R) Core(TM) i5-8250U CPU @ 1.60GHz
;   Memory     7,961 MB, 7,402 MB free
;   Firmware   LENOVO, UEFI 2.70
;   Screen     80 x 25
;   Volumes    /SYSTEM (started from here), /DATA
;   Today      Friday 2026-12-04  09:30:00
;
;   Type HELP for a list of commands.
;
; It comes after STARTUP.BAT has finished, not before: a STARTUP.BAT with
; MODE in it clears the screen.
; ===========================================================================

startup_show:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     byte [StartupDue], 0
        call    cmd_version
        dos     DOS_PUTC, 10

        dos     DOS_PUTS, addr s_processor
        call    cpu_name
        lea     rcx, [CpuName]
        call    str_skip_spaces         ; (Intel puts spaces in front)
        dos     DOS_PUTS, rax
        dos     DOS_PUTC, 10

        dos     DOS_SYSMEM
        jc      .firmware
        mov     rbx, rdx                ; what the firmware has free...
        mov     rsi, rax
        dos     DOS_PUTS, addr s_memory
        shr     rsi, 20
        dos     DOS_PUTDEC, rsi, 1
        dos     DOS_PUTS, addr s_mb
        dos     DOS_MEMINFO, addr StartupMem
        add     rbx, [StartupMem + 16]  ; ...and what SP-DOS has
        shr     rbx, 20
        dos     DOS_PUTDEC, rbx, 1
        dos     DOS_PUTS, addr s_mb_free

.firmware:
        dos     DOS_SYSINFO, addr StartupInfo
        dos     DOS_PUTS, addr s_firmware
        cmp     byte [StartupInfo + SI.Vendor], 0
        je      .uefi
        dos     DOS_PUTS, addr StartupInfo + SI.Vendor
        dos     DOS_PUTS, addr t_listsep
.uefi:
        dos     DOS_PUTS, addr s_uefi
        mov     ebx, dword [StartupInfo + SI.UefiRevision]
        mov     ecx, ebx                ; major * 65536 + minor (70 is ".70")
        shr     ecx, 16
        dos     DOS_PUTDEC, rcx, 0
        dos     DOS_PUTC, '.'
        movzx   ecx, bx
        cmp     ecx, 10
        jae     .minor
        dos     DOS_PUTC, '0'
        movzx   ecx, bx
.minor:
        dos     DOS_PUTDEC, rcx, 0
        dos     DOS_PUTC, 10

        dos     DOS_PUTS, addr s_screen
        dos     DOS_SCREEN
        mov     rbx, rdx
        dos     DOS_PUTDEC, rax, 0
        dos     DOS_PUTS, addr s_by
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTC, 10

        ; The volumes, as many as there are.
        xor     ebx, ebx
.volume:
        dos     DOS_VOLUME, rbx
        jc      .volumes_done
        mov     [StartupVol], rax
        mov     rsi, rdx
        lea     rcx, [s_volumes]
        test    ebx, ebx
        jz      .volume_lead
        lea     rcx, [t_listsep]
.volume_lead:
        dos     DOS_PUTS, rcx
        dos     DOS_PUTC, '/'
        dos     DOS_PUTS, [StartupVol]
        test    rsi, VOL_BOOT
        jz      .volume_next
        dos     DOS_PUTS, addr s_boot
.volume_next:
        inc     ebx
        jmp     .volume
.volumes_done:
        test    ebx, ebx
        jz      .date
        dos     DOS_PUTC, 10

.date:
        dos     DOS_GETDATE
        jc      .help
        mov     rbx, rdx
        dos     DOS_DATESTR, rax, addr StartupText
        dos     DOS_PUTS, addr s_today
        dos     DOS_PUTS, addr StartupText
        dos     DOS_PUTS, addr s_gap
        dos     DOS_TIMESTR, rbx, addr StartupText
        dos     DOS_PUTS, addr StartupText
        dos     DOS_PUTC, 10
.help:
        dos     DOS_PUTC, 10
        dos     DOS_PUTS, addr t_helphint
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

s_processor     db      'Processor  ', 0
s_memory        db      'Memory     ', 0
s_mb            db      ' MB, ', 0
s_mb_free       db      ' MB free', 10, 0
s_firmware      db      'Firmware   ', 0
s_uefi          db      'UEFI ', 0
s_screen        db      'Screen     ', 0
s_by            db      ' x ', 0
s_volumes       db      'Volumes    ', 0
s_boot          db      ' (started from here)', 0
s_today         db      'Today      ', 0
s_gap           db      '  ', 0
StartupDue      db      0               ; 1 until it has been shown

include '..\lib\cpuname.asm'
