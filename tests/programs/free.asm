; ===========================================================================
; SP-DOS test program - FREE.SPX
;
;   FREE volume      (a name without slashes, as ONLINE shows it)
;
; Says how many bytes are free on it, exactly. ch23-free.test uses it.
; ===========================================================================

include 'program.inc'

        program main

main:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx                ; RSI = the name we want
        xor     ebx, ebx
.next:
        dos     DOS_VOLUME, rbx
        jc      .none
        xor     ecx, ecx
.same:
        mov     dl, [rax + rcx]
        cmp     dl, [rsi + rcx]
        jne     .other
        inc     ecx
        test    dl, dl
        jnz     .same
        dos     DOS_VOLSPACE, rbx
        jc      .none
        dos     DOS_PUTDEC, rdx, 0
        dos     DOS_PUTS, addr t_free
        xor     eax, eax
        jmp     .out
.other:
        inc     rbx
        jmp     .next
.none:
        dos     DOS_PUTS, addr t_none
        mov     eax, 1
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

t_free          db      ' bytes free.', 10, 0
t_none          db      'No such volume.', 10, 0
