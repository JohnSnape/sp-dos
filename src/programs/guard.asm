; ===========================================================================
; SP-DOS - programs\guard.asm
;
; Chapter 25: GUARD, protection for the PC's own disks. On a real PC SP-DOS
; can see the PC's own FAT volumes, such as the EFI system partition
; Windows starts from. Unless GUARD is switched off, SP-DOS won't write to
; them. A USB stick, any removable disk, and the volume SP-DOS started
; from are never protected.
;
;   GUARD           say whether the PC's own disks are protected, and
;                   which volumes are on them
;   GUARD OFF       allow writing to them (until SP-DOS restarts)
;   GUARD ON        protect them again
; ===========================================================================

include 'program.inc'

        program main

; @book-begin guard
; ---------------------------------------------------------------------------
; main: RCX = the command line. Returns RAX = 0, or 2 for a bad word.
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
        lea     rdx, [w_off]
        call    str_compare
        test    eax, eax
        jz      .off
        lea     rcx, [Arg]
        lea     rdx, [w_on]
        call    str_compare
        test    eax, eax
        jz      .on
        lea     rcx, [Arg]
        lea     rdx, [w_help]
        call    str_compare
        test    eax, eax
        jz      .help
        dos     DOS_EPUTS, addr t_usage
        mov     eax, 2
        jmp     .out
.help:
        dos     DOS_PUTS, addr t_usage
        xor     eax, eax
        jmp     .out
.off:
        dos     DOS_GUARD, 0
        dos     DOS_PUTS, addr t_now_off
        xor     eax, eax
        jmp     .out
.on:
        dos     DOS_GUARD, 1
        dos     DOS_PUTS, addr t_now_on
        xor     eax, eax
        jmp     .out

        ; GUARD on its own: the setting, then the volumes it covers.
.show:
        dos     DOS_GUARD, -1
        lea     rcx, [t_is_on]
        test    rax, rax
        jnz     .say
        lea     rcx, [t_is_off]
.say:
        dos     DOS_PUTS, rcx
        dos     DOS_PUTS, addr t_volumes
        xor     ebx, ebx                ; RBX = which volume
        xor     edi, edi                ; RDI = how many shown
.next:
        dos     DOS_VOLUME, rbx
        jc      .listed
        inc     rbx
        test    rdx, VOL_INTERNAL
        jz      .next
        mov     rsi, rax                ; (the record starts with its name)
        dos     DOS_PUTS, addr t_slash
        dos     DOS_PUTS, rsi
        inc     rdi
        jmp     .next
.listed:
        test    rdi, rdi
        jnz     .eol
        dos     DOS_PUTS, addr t_none
.eol:
        dos     DOS_PUTC, 10
        xor     eax, eax
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

w_off           db      'OFF', 0
w_on            db      'ON', 0
w_help          db      '-?', 0
t_usage         db      'GUARD       show whether this PC', 39, 's own disks are protected', 10
                db      'GUARD OFF   allow writing to them (until SP-DOS restarts)', 10
                db      'GUARD ON    protect them again', 10, 0
t_is_on         db      'This PC', 39, 's own disks are protected: SP-DOS won', 39, 't write to them.', 10, 0
t_is_off        db      'This PC', 39, 's own disks can be written to (GUARD ON protects them).', 10, 0
t_now_off       db      'This PC', 39, 's own disks can be written to now. GUARD ON protects them again.', 10, 0
t_now_on        db      'This PC', 39, 's own disks are protected again.', 10, 0
t_volumes       db      'Volumes on them:', 0
t_slash         db      ' /', 0
t_none          db      ' none', 0

include 'lib\proglib.asm'
include '..\lib\string.asm'

Arg             rb      LINE_MAX + 1
