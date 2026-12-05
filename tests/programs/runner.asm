; ===========================================================================
; SP-DOS test program - RUNNER.SPX
;
; RUNNER NAME ARGS...  runs program NAME with ARGS through DOS_EXEC, then
; shows its exit code, the memory blocks in use before and after (they
; should match: SP-DOS frees what a program leaves behind), and 0/ (which
; should be RUNNER's own folder again).
; ===========================================================================

include 'program.inc'

        program main

main:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        lea     rdi, [Name]             ; the first word: the program
.word:
        mov     al, [rsi]
        test    al, al
        jz      .worded
        cmp     al, ' '
        je      .worded
        mov     [rdi], al
        inc     rsi
        inc     rdi
        jmp     .word
.worded:
        mov     byte [rdi], 0
        mov     rcx, rsi
        call    str_skip_spaces
        mov     rsi, rax                ; RSI = the rest: its command line
        dos     DOS_MEMINFO, addr Before
        dos     DOS_EXEC, addr Name, rsi
        jc      .error
        mov     rbx, rax
        dos     DOS_MEMINFO, addr After
        dos     DOS_PUTS, addr t_code
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_before
        dos     DOS_PUTDEC, [Before + 32], 0
        dos     DOS_PUTS, addr t_after
        dos     DOS_PUTDEC, [After + 32], 0
        dos     DOS_PUTS, addr t_zero
        dos     DOS_GETPREFIX, 0, addr Prefix
        dos     DOS_PUTS, addr Prefix
        dos     DOS_PUTC, 10
        xor     eax, eax
        jmp     .out
.error:
        dos     DOS_ERRMSG, rax
        dos     DOS_PUTS, rax
        dos     DOS_PUTC, 10
        mov     eax, 1
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

t_code          db      'Exit code: ', 0
t_before        db      10, 'Blocks before: ', 0
t_after         db      ', after: ', 0
t_zero          db      10, 'RUNNER 0/: ', 0
Name            rb      LINE_MAX + 2
Prefix          rb      PATH_MAX + 2
Before          dq      6 dup 0
After           dq      6 dup 0

include '..\..\src\lib\string.asm'
