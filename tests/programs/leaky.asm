; ===========================================================================
; SP-DOS test program - LEAKY.SPX
;
; Takes memory and opens files (its own .SPX file, as often as it can),
; and ends without giving any of it back. SP-DOS should tidy up after it.
; ===========================================================================

include 'program.inc'

        program main

main:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rdx                ; RSI = our own pathname
        dos     DOS_ALLOC, 1000
        dos     DOS_ALLOC, 2000
        dos     DOS_ALLOC, 3000
        dos     DOS_MEMINFO, addr Info
        dos     DOS_PUTS, addr t_blocks
        dos     DOS_PUTDEC, [Info + 32], 0
        dos     DOS_PUTC, 10
        xor     ebx, ebx
.open:
        dos     DOS_OPEN, rsi, OPEN_READ
        jc      .full
        inc     ebx
        jmp     .open
.full:
        dos     DOS_PUTS, addr t_opened
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_files
        mov     eax, 5
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

Info            dq      6 dup 0
t_blocks        db      'LEAKY has blocks in use: ', 0
t_opened        db      'LEAKY opened ', 0
t_files         db      ' files and is leaving them open.', 10, 0
