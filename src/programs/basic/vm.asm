; ===========================================================================
; SP-DOS - programs\basic\vm.asm
;
; The machine that runs a compiled program. Its code is a row of 32-bit
; cells: an operation (how far its routine is from the start of BASIC), then
; what it needs. Each routine ends by jumping to the next one.
;
;   RBX = the next cell                 R12 = the frame of the procedure
;   RBP = the value stack's next free   R13 = the module's variables (a frame
;         place (8 bytes a value)             too: in the module R12 = R13)
;   R14 = the start of BASIC
;
; RAX, RCX, RDX, RSI, RDI, R8-R11 and R15 are free for every routine. On the
; value stack an INTEGER or LONG has been extended to 64 bits, a SINGLE is in
; the low 32, and a string is the address of its record. Whoever takes a
; string off the stack has to give it back (str_release) or keep it.
; ===========================================================================

; (The macros next, vpush, vpop and cell are in common.asm.)

EVAL_SIZE       = 4 shl 20              ; the value stack
FRAMES_SIZE     = 16 shl 20             ; the procedures' variables
GOSUB_SIZE      = 1 shl 20              ; 16 bytes for each GOSUB
BREAK_EVERY     = 5000                  ; loops between looks at the keyboard

; --- Arrays ----------------------------------------------------------------
A.Type          = 0                     ; dword
A.Elem          = 4                     ; dword: bytes in each element
A.Dims          = 8                     ; dword
A.Seg           = 12                    ; dword: for VARSEG, or 0
A.Count         = 16                    ; how many elements
A.Data          = 24                    ; where they are
A.Bounds        = 32                    ; for each: lowest, how many (16 bytes)

; ---------------------------------------------------------------------------
; machine_init: the machine's stacks, once. Carry set if there's no memory.
; ---------------------------------------------------------------------------
machine_init:
        sys     DOS_ALLOC, EVAL_SIZE + 4096
        jc      .out
        mov     [EvalBase], rax
        add     rax, EVAL_SIZE
        mov     [EvalEnd], rax
        sys     DOS_ALLOC, FRAMES_SIZE
        jc      .out
        mov     [FrameBase], rax
        add     rax, FRAMES_SIZE
        mov     [FrameEnd], rax
        sys     DOS_ALLOC, GOSUB_SIZE
        jc      .out
        mov     [GosubBase], rax
        add     rax, GOSUB_SIZE
        mov     [GosubEnd], rax
.out:
        ret

; ---------------------------------------------------------------------------
; run_program: run what compile made -> EAX = its exit code.
; ---------------------------------------------------------------------------
run_program:
        push    rbx
        push    rsi
        push    rdi
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rbp, rsp
        push    rbp
        and     rsp, -16
        sub     rsp, 48
        mov     [rsp + 32], rbp
        mov     [VmRsp], rsp
        lea     r14, [SpxFile]
        lea     rdi, [RunVars]          ; everything starts at 0
        lea     rcx, [RunVarsEnd]
        sub     rcx, rdi
        xor     eax, eax
        rep     stosb
        mov     dword [BreakCount], BREAK_EVERY
        mov     dword [RndSeed], 327680
        mov     ecx, [GlobSize]
        add     rcx, 64
        sys     DOS_ALLOC, rcx
        jc      .no_memory
        mov     r13, rax
        mov     [Globals], rax
        mov     rbp, [EvalBase]
        mov     rdi, r13
        mov     ecx, [GlobSize]
        add     ecx, 63
        shr     ecx, 3
        xor     eax, eax
        rep     stosq
        mov     rbx, [CodeBase]
        add     rbx, 4
        call    channels_init
        call    sound_init
        jmp     program_start
.no_memory:
        mov     eax, 7
        mov     rbx, [CodeBase]
        jmp     rt_fatal

; program_start: everything fresh (the variables are all 0): make the arrays,
; and go.
program_start:
        mov     r12, r13
        mov     rbp, [EvalBase]
        mov     [r13 + F.Eval], rbp
        mov     rax, [GosubBase]
        mov     [GosubPtr], rax
        mov     [r13 + F.Gosub], rax
        mov     rax, [FrameBase]
        mov     [FrameTop], rax
        mov     rsi, [ModInit]
        mov     rdi, r13
        call    arrays_init
        mov     rbx, [CodeBase]
        next

; arrays_init: RSI = the first of a list of arrays, RDI = the frame (or the
; globals) they're in.
arrays_init:
        test    rsi, rsi
        jz      .out
        push    rsi
        push    rdi
        mov     rdx, [rsi + S.Val]      ; the bounds as dwords
        mov     r8d, [rdx]
        add     rdx, 4
        lea     rcx, [DimBuf]
        xor     r9d, r9d
.bound:
        movsxd  rax, dword [rdx + r9 * 4]
        mov     [rcx + r9 * 8], rax
        inc     r9d
        lea     eax, [r8d + r8d]
        cmp     r9d, eax
        jb      .bound
        mov     ecx, [rsi + S.Type]
        call    array_make
        pop     rdi
        pop     rsi
        mov     ecx, [rsi + S.Off]
        mov     [rdi + rcx], rax
        mov     rsi, [rsi + S.Init]
        jmp     arrays_init
.out:
        ret

; end_run: EAX = the exit code: leave the machine, from anywhere.
end_run:
        mov     rsp, [VmRsp]
        mov     [ExitCode], eax
        call    sound_stop
        call    close_all
        call    screen_finish
        ; Give everything back.
        mov     r13, [Globals]
        test    r13, r13
        jz      .out
        call    frames_drop
        call    globals_clean
        sys     DOS_FREE, [Globals]
        mov     qword [Globals], 0
.out:
        mov     eax, [ExitCode]
        mov     rsp, [rsp + 32]
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; frames_drop: leave every procedure that's still running.
frames_drop:
        mov     r12, [LastFrame]
.next:
        test    r12, r12
        jz      .out
        cmp     r12, r13
        je      .out
        call    frame_drop
        jmp     .next
.out:
        ret

; globals_clean: give back the module's strings and arrays, and make all its
; variables 0.
globals_clean:
        mov     rsi, [ModClean]
        mov     rdi, r13
        call    clean
        lea     rdi, [r13 + F_SIZE]
        mov     ecx, [GlobSize]
        sub     ecx, F_SIZE
        shr     ecx, 3
        xor     eax, eax
        rep     stosq
        ret

; clean: RSI = a list of variables that need it, RDI = the frame they're in.
clean:
        test    rsi, rsi
        jz      .out
        mov     eax, [rsi + S.Off]
        mov     rcx, [rdi + rax]
        mov     qword [rdi + rax], 0
        test    rcx, rcx
        jz      .next
        cmp     byte [rsi + S.Kind], SK_ARRAY
        je      .array
        call    str_release
        jmp     .next
.array:
        call    array_free
.next:
        mov     rsi, [rsi + S.Clean]
        jmp     clean
.out:
        ret

; frame_drop: leave the procedure R12 is the frame of: RAX = where its caller
; goes on; R12 = the caller's frame.
frame_drop:
        mov     rcx, [r12 + F.Proc]
        mov     rsi, [rcx + P.Clean]
        mov     rdi, r12
        call    clean
        mov     rax, [r12 + F.Gosub]
        mov     [GosubPtr], rax
        mov     rax, [r12 + F.Chan]
        mov     [CurChan], rax
        mov     [FrameTop], r12
        mov     rax, [r12 + F.Ret]
        mov     r12, [r12 + F.Prev]
        mov     [LastFrame], r12
        ret

; ---------------------------------------------------------------------------
; run_constant: RCX = the code of a constant's expression -> RAX = its value.
; ---------------------------------------------------------------------------
run_constant:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        mov     [ConstRsp], rsp
        and     rsp, -16
        sub     rsp, 32
        mov     [VmRsp], rsp
        lea     r14, [SpxFile]
        mov     rbp, [EvalBase]
        mov     rbx, rcx
        next
op_const_end:
        vpop    rax
        mov     rsp, [ConstRsp]
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; rt_error: EAX = an error's number. Go to the program's handler, if it has
; one, or stop.
; ---------------------------------------------------------------------------
rt_e5:
        mov     eax, 5
        jmp     rt_error
rt_e6:
        mov     eax, 6
        jmp     rt_error
rt_e9:
        mov     eax, 9
        jmp     rt_error
rt_e11:
        mov     eax, 11
        jmp     rt_error
rt_e13:
        mov     eax, 13

rt_error:
        mov     rsp, [VmRsp]
        cmp     qword [CompileRsp], 0   ; in a constant: an error in the program
        jne     .constant
        cmp     byte [InHandler], 0
        jne     rt_fatal
        cmp     qword [OnErrorIP], 0
        je      rt_fatal
        mov     [ErrCode], eax
        ; A handler inside a SUB: leave the ones it called.
        mov     rcx, [OnErrorProc]
        test    rcx, rcx
        jz      .module
        mov     [FatalIP], rbx
        mov     [LastFrame], r12
.unwind:
        cmp     r12, r13
        je      .gone
        mov     rcx, [OnErrorProc]
        cmp     [r12 + F.Proc], rcx
        je      .here
        call    frame_drop
        mov     rbx, rax
        jmp     .unwind
.gone:
        mov     rbx, [FatalIP]
        mov     eax, [ErrCode]
        jmp     rt_fatal
.module:
        mov     [HandlerFrame], r12
        cmp     r12, r13
        je      .here
        ; The error is in a SUB and the handler in the module: the SUB's
        ; variables stay as they are, and the handler works above them.
        mov     rax, [r13 + F.Eval]
        mov     [HandlerEval], rax
        mov     [r13 + F.Eval], rbp
        call    find_statement
        mov     r12, r13
        jmp     .go
.here:
        mov     [HandlerFrame], r12
        call    find_statement
        mov     rax, [r12 + F.Eval]
        mov     [HandlerEval], rax
        mov     rbp, rax
.go:
        mov     eax, [rdx + ST.Start]
        add     rax, [CodeBase]
        mov     [ResumeIP], rax
        mov     eax, [rdx + ST.End]
        add     rax, [CodeBase]
        mov     [ResumeNext], rax
        mov     eax, [rdx + ST.Erl]
        mov     [ErlLine], eax
        mov     byte [InHandler], 1
        mov     rbx, [OnErrorIP]
        next
.constant:
        call    error_text
        lea     rdi, [ErrText]
.copy:
        mov     cl, [rax]
        mov     [rdi], cl
        inc     rax
        inc     rdi
        test    cl, cl
        jnz     .copy
        mov     rsp, [CompileRsp]
        mov     rax, [CurSt]
        mov     eax, [rax + ST.Line]
        mov     [ErrLine], eax
        mov     dword [ErrCol], 1
        stc
        ret

; find_statement: RBX = just after the cell where it went wrong -> RDX = the
; statement's record.
find_statement:
        mov     rcx, rbx
        sub     rcx, [CodeBase]
        sub     ecx, 4
        mov     r8, [StTab]             ; the last one that starts at or before it
        mov     r9, [StNext]
        sub     r9, r8
        shr     r9, 4                   ; (ST_SIZE) R9 = how many; R8 = the first
        mov     rdx, r8
.next:
        test    r9, r9
        jz      .out
        mov     r10, r9
        shr     r10, 1
        mov     rax, r10
        shl     rax, 4
        add     rax, r8
        cmp     [rax + ST.Start], ecx
        ja      .left
        mov     rdx, rax
        lea     r8, [rax + ST_SIZE]
        sub     r9, r10
        dec     r9
        jmp     .next
.left:
        mov     r9, r10
        jmp     .next
.out:
        ret

; rt_fatal: EAX = an error nobody handles: say so, and end the program.
rt_fatal:
        mov     rsp, [VmRsp]
        mov     [FatalCode], eax
        mov     [LastFrame], r12
        call    find_statement
        mov     eax, [rdx + ST.Line]
        mov     [FatalLine], eax
        mov     eax, [FatalCode]
        call    fatal_message
        mov     eax, 1
        jmp     end_run

; error_text: EAX = a run-time error's number -> RAX = its text.
error_text:
        lea     rdx, [ErrorTexts]
.next:
        movzx   ecx, byte [rdx]
        inc     rdx
        test    ecx, ecx
        jz      .found
        cmp     ecx, eax
        je      .found
.skip:
        mov     cl, [rdx]
        inc     rdx
        test    cl, cl
        jnz     .skip
        jmp     .next
.found:
        mov     rax, rdx
        ret
ErrorTexts:
        db      1, 'NEXT without FOR', 0
        db      2, 'Syntax error', 0
        db      3, 'RETURN without GOSUB', 0
        db      4, 'Out of DATA', 0
        db      5, 'Illegal function call', 0
        db      6, 'Overflow', 0
        db      7, 'Out of memory', 0
        db      9, 'Subscript out of range', 0
        db      10, 'Duplicate definition', 0
        db      11, 'Division by zero', 0
        db      13, 'Type mismatch', 0
        db      14, 'Out of string space', 0
        db      19, 'No RESUME', 0
        db      20, 'RESUME without error', 0
        db      24, 'Device timeout', 0
        db      25, 'Device fault', 0
        db      27, 'Out of paper', 0
        db      28, 'Out of stack space', 0
        db      39, 'CASE ELSE expected', 0
        db      50, 'FIELD overflow', 0
        db      51, 'Internal error', 0
        db      52, 'Bad file name or number', 0
        db      53, 'File not found', 0
        db      54, 'Bad file mode', 0
        db      55, 'File already open', 0
        db      57, 'Device I/O error', 0
        db      58, 'File already exists', 0
        db      59, 'Bad record length', 0
        db      61, 'Disk full', 0
        db      62, 'Input past end of file', 0
        db      63, 'Bad record number', 0
        db      64, 'Bad file name', 0
        db      67, 'Too many files', 0
        db      70, 'Permission denied', 0
        db      71, 'Disk not ready', 0
        db      73, 'Advanced feature unavailable', 0
        db      75, 'Path/File access error', 0
        db      76, 'Path not found', 0
        db      0, 'Unprintable error', 0

op_on_error:
        mov     rax, [rbx]
        mov     [OnErrorProc], rax
        add     rbx, 8
        cell    rax
        add     rax, rbx
        mov     [OnErrorIP], rax
        next
op_on_error_off:
        mov     qword [OnErrorIP], 0
        cmp     byte [InHandler], 0
        je      .out
        ; In the handler itself it means: I don't want this error after all.
        mov     rbx, [ResumeIP]
        add     rbx, 4
        mov     eax, [ErrCode]
        jmp     rt_fatal
.out:
        next

; resume_ready: out of the handler, back in the frame where the error was.
resume_ready:
        cmp     byte [InHandler], 0
        jne     .ok
        rterr   20
.ok:
        mov     byte [InHandler], 0
        mov     dword [ErrCode], 0
        mov     r12, [HandlerFrame]
        mov     rax, [HandlerEval]
        cmp     r12, r13
        je      .module
        mov     [r13 + F.Eval], rax
        cmp     qword [OnErrorProc], 0
        mov     rax, [r12 + F.Eval]
.module:
        mov     rbp, rax
        ret
op_resume:
        call    resume_ready
        mov     rbx, [ResumeIP]
        next
op_resume_next:
        call    resume_ready
        mov     rbx, [ResumeNext]
        next
op_resume_to:
        cell    r15
        add     r15, rbx
        mov     rcx, r12                ; the handler's own frame
        push    rcx
        push    rcx
        call    resume_ready
        pop     rcx
        pop     rcx
        ; The label is in the procedure the handler is in: leave the others.
        mov     [LastFrame], r12
.unwind:
        cmp     r12, rcx
        je      .there
        cmp     r12, r13
        je      .there
        push    rcx
        push    rcx
        call    frame_drop
        pop     rcx
        pop     rcx
        jmp     .unwind
.there:
        mov     rbp, [r12 + F.Eval]
        mov     rbx, r15
        next

op_error:
        vpop    rax
        test    rax, rax
        jle     rt_e5
        cmp     rax, 255
        ja      rt_e5
        jmp     rt_error
op_err:
        mov     eax, [ErrCode]
        vpush   rax
        next
op_erl:
        mov     eax, [ErlLine]
        vpush   rax
        next

; --- Calls -----------------------------------------------------------------
op_call:
        mov     rax, [rbx]              ; RAX = the procedure
        add     rbx, 8
        mov     r8, [FrameTop]          ; R8 = its frame
        mov     edx, [rax + P.Frame]
        lea     r9, [r8 + rdx]
        cmp     r9, [FrameEnd]
        ja      .too_deep
        cmp     rbp, [EvalEnd]
        ja      .too_deep
        mov     [FrameTop], r9
        mov     [r8 + F.Prev], r12
        mov     [r8 + F.Ret], rbx
        mov     [r8 + F.Proc], rax
        mov     rcx, [GosubPtr]
        mov     [r8 + F.Gosub], rcx
        mov     rcx, [CurChan]
        mov     [r8 + F.Chan], rcx
        mov     ecx, [rax + P.NParams]
        lea     rdx, [rcx * 8]
        sub     rbp, rdx
        mov     [r8 + F.Eval], rbp
        mov     rsi, rbp
        lea     rdi, [r8 + F_SIZE]
        rep     movsq
        mov     rcx, r9
        sub     rcx, rdi
        shr     ecx, 3
        mov     rdx, rax
        xor     eax, eax
        rep     stosq
        mov     r12, r8
        mov     [LastFrame], r12
        mov     rbx, [rdx + P.Code]
        mov     rsi, [rdx + P.Init]
        test    rsi, rsi
        jz      .go
        mov     rdi, r12
        call    arrays_init
.go:
        next
.too_deep:
        rterr   28

op_ret:
        mov     rcx, [r12 + F.Proc]
        cmp     byte [rcx + P.Kind], PK_SUB
        je      .sub
        ; The function's value.
        mov     edx, [rcx + P.RetOff]
        mov     eax, [rcx + P.Ret]
        cmp     al, T_LNG
        je      .long
        jb      .integer
        cmp     al, T_STR
        je      .string
        mov     r15, [r12 + rdx]
        jmp     .have
.integer:
        movsx   r15, word [r12 + rdx]
        jmp     .have
.long:
        movsxd  r15, dword [r12 + rdx]
        jmp     .have
.string:
        mov     r15, [r12 + rdx]
        test    r15, r15
        jnz     .have
        lea     r15, [EmptyStr]
        inc     dword [r15]
.have:
        mov     rbp, [r12 + F.Eval]
        call    frame_drop
        mov     rbx, rax
        vpush   r15
        next
.sub:
        mov     rbp, [r12 + F.Eval]
        call    frame_drop
        mov     rbx, rax
        next

; --- Jumps -----------------------------------------------------------------
op_jmp:
        movsxd  rax, dword [rbx]
        lea     rbx, [rbx + rax + 4]
        next
op_jmp_back:
        looped
        movsxd  rax, dword [rbx]
        lea     rbx, [rbx + rax + 4]
        next

macro jump_ops type
{
op_jf_#type:
        test_#type
        je      .go
        add     rbx, 4
        next
.go:
        movsxd  rax, dword [rbx]
        lea     rbx, [rbx + rax + 4]
        next
op_jt_#type:
        test_#type
        jne     .go
        add     rbx, 4
        next
.go:
        movsxd  rax, dword [rbx]
        lea     rbx, [rbx + rax + 4]
        next
op_jf_#type#_back:
        looped
        jmp     op_jf_#type
op_jt_#type#_back:
        looped
        jmp     op_jt_#type
}
macro test_int
{
        sub     rbp, 8
        cmp     dword [rbp], 0
}
macro test_sng
{
        sub     rbp, 8
        mov     eax, [rbp]
        add     eax, eax                ; (-0 is 0 too)
}
macro test_dbl
{
        sub     rbp, 8
        mov     rax, [rbp]
        add     rax, rax
}
        jump_ops int
        jump_ops sng
        jump_ops dbl

op_gosub:
        cell    rax
        lea     r15, [rbx + rax]
        call    gosub_push
        mov     rbx, r15
        next
; gosub_push: RETURN will come back to RBX.
gosub_push:
        mov     rdx, [GosubPtr]
        cmp     rdx, [GosubEnd]
        jae     .full
        mov     [rdx], rbx
        mov     qword [rdx + 8], 0
        add     rdx, 16
        mov     [GosubPtr], rdx
        ret
.full:
        rterr   28
op_return:
        call    gosub_pop
        mov     rbx, rax
        next
op_return_to:
        call    gosub_pop
        cell    rax
        add     rbx, rax
        next
gosub_pop:
        mov     rdx, [GosubPtr]
        cmp     rdx, [r12 + F.Gosub]
        je      .none
        sub     rdx, 16
        mov     [GosubPtr], rdx
        mov     rax, [rdx]
        mov     rcx, [rdx + 8]
        test    rcx, rcx
        jz      .out
        mov     byte [InEvent], 0       ; the end of an ON KEY's or ON TIMER's
        cmp     rcx, 1
        je      .out
        mov     r12, rcx                ; ...that came while a SUB was running
        mov     [LastFrame], r12
        mov     rcx, [EventGosub]
        mov     [r13 + F.Gosub], rcx
        mov     rcx, [EventEval]
        mov     [r13 + F.Eval], rcx
.out:
        ret
.none:
        rterr   3

op_on_goto:
        call    on_which
        jc      .none
        movsxd  rcx, dword [rdx]
        lea     rbx, [rdx + rcx + 4]
.none:
        next
op_on_gosub:
        call    on_which
        jc      .none
        movsxd  rcx, dword [rdx]
        lea     r15, [rdx + rcx + 4]
        call    gosub_push
        mov     rbx, r15
.none:
        next
; on_which: the value says which label: RDX = its cell; RBX past all of them.
; Carry set if it's none of them.
on_which:
        vpop    rax
        cmp     rax, 255
        ja      rt_e5                   ; (or less than 0)
        cell    rcx
        mov     rdx, rbx
        lea     rbx, [rbx + rcx * 4]
        test    eax, eax
        jz      .none
        cmp     rax, rcx
        ja      .none
        lea     rdx, [rdx + rax * 4 - 4]
        clc
        ret
.none:
        stc
        ret

op_nop:
        next
op_end:
        xor     eax, eax
        jmp     end_run
op_system:                              ; (nothing more to see: no waiting)
        mov     byte [SkipPause], 1
op_stop:
        xor     eax, eax
        jmp     end_run

op_clear:
        sub     rbp, 24
        call    close_all
        call    globals_clean
        mov     rsi, [ModInit]
        mov     rdi, r13
        call    arrays_init
        mov     rax, [GosubBase]
        mov     [GosubPtr], rax
        next
op_run:
        call    close_all
        mov     [LastFrame], r12
        call    frames_drop
        call    globals_clean
        mov     qword [OnErrorIP], 0
        mov     byte [InHandler], 0
        mov     dword [ErrCode], 0
        mov     dword [DataPos], 0
        mov     dword [RndSeed], 327680
        jmp     program_start

; --- Constants and the stack -----------------------------------------------
op_lit:
        movsxd  rax, dword [rbx]
        add     rbx, 4
        vpush   rax
        next
op_lit_sng:
        mov     eax, [rbx]
        add     rbx, 4
        vpush   rax
        next
op_lit64:
        mov     rax, [rbx]
        add     rbx, 8
        vpush   rax
        next
op_lit_str:
        mov     rax, [rbx]
        add     rbx, 8
        inc     dword [rax]
        vpush   rax
        next
op_empty:
        lea     rax, [EmptyStr]
        inc     dword [rax]
        vpush   rax
        next
op_missing:
        mov     rax, 0x7FF8000000000000 ; a NaN: nothing was given here
        vpush   rax
        next
op_dup:
        mov     rax, [rbp - 8]
        vpush   rax
        next
op_exchange:
        mov     rax, [rbp - 8]
        mov     rcx, [rbp - 16]
        mov     [rbp - 8], rcx
        mov     [rbp - 16], rax
        next
op_under_lit:
        mov     rax, [rbp - 8]
        cell    rcx
        mov     [rbp - 8], rcx
        vpush   rax
        next
op_drop_lit:
        cell    rax
        mov     [rbp - 8], rax
        next
op_drop_str:
        vpop    rcx
        call    str_release
        next

; --- Variables -------------------------------------------------------------
; Where each kind is: RDX = its address.
macro at_g
{
        mov     edx, [rbx]
        add     rbx, 4
        add     rdx, r13
}
macro at_l
{
        mov     edx, [rbx]
        add     rbx, 4
        add     rdx, r12
}
macro at_p
{
        mov     edx, [rbx]
        add     rbx, 4
        mov     rdx, [r12 + rdx]
}
macro at_a
{
        vpop    rdx
}
macro load_ops where
{
op_ld#where#_int:
        at_#where
        movsx   rax, word [rdx]
        vpush   rax
        next
op_ld#where#_lng:
        at_#where
        movsxd  rax, dword [rdx]
        vpush   rax
        next
op_ld#where#_sng:
        at_#where
        mov     eax, [rdx]
        vpush   rax
        next
op_ld#where#_dbl:
        at_#where
        mov     rax, [rdx]
        vpush   rax
        next
op_ld#where#_str:
        at_#where
        mov     rax, [rdx]
        test    rax, rax
        jnz     .have
        lea     rax, [EmptyStr]
.have:
        inc     dword [rax]
        vpush   rax
        next
}
        load_ops g
        load_ops l
        load_ops p
        load_ops a

macro store_ops where
{
op_st#where#_int:
        vpop    rax
        at_#where
        mov     [rdx], ax
        next
op_st#where#_lng:
op_st#where#_sng:
        vpop    rax
        at_#where
        mov     [rdx], eax
        next
op_st#where#_dbl:
        vpop    rax
        at_#where
        mov     [rdx], rax
        next
op_st#where#_str:
        vpop    rax
        at_#where
        mov     rcx, [rdx]
        mov     [rdx], rax
        test    rcx, rcx
        jz      .done
        dec     dword [rcx]
        jnz     .done
        call    str_free
.done:
        next
}
        store_ops g
        store_ops l
        store_ops p
        store_ops a

op_adrg:
        at_g
        vpush   rdx
        next
op_adrl:
        at_l
        vpush   rdx
        next
op_adrp:
        at_p
        vpush   rdx
        next
op_addk:
        cell    rax
        add     [rbp - 8], rax
        next

op_lda_fix:
        ; A STRING * n: a new string with its characters.
        cell    rcx
        mov     rsi, [rbp - 8]
        mov     r15, rcx
        call    str_new
        mov     [rbp - 8], rax
        lea     rdi, [rax + STR_TEXT]
        mov     rcx, r15
        rep     movsb
        next
op_sta_fix:
        cell    r15                     ; R15 = its length
        vpop    r8                      ; the string
        vpop    rdi
        mov     ecx, [r8 + STR.Len]
        lea     rsi, [r8 + STR_TEXT]
        cmp     rcx, r15
        jbe     .fits
        mov     rcx, r15
.fits:
        sub     r15, rcx
        rep     movsb
        mov     rcx, r15
        mov     al, ' '
        rep     stosb
        mov     rcx, r8
        call    str_release
        next
op_sta_rec:
        cell    rcx
        vpop    rsi
        vpop    rdi
        cmp     rsi, rdi
        je      .done
        rep     movsb
.done:
        next
op_swap:
        cell    rcx
        vpop    rsi
        vpop    rdi
.byte:
        mov     al, [rsi]
        mov     dl, [rdi]
        mov     [rdi], al
        mov     [rsi], dl
        inc     rsi
        inc     rdi
        dec     rcx
        jnz     .byte
        next

; --- Arrays ----------------------------------------------------------------
; array_make: ECX = a type, R8D = how many dimensions, DimBuf = the lowest and
; highest of each (8 bytes a number) -> RAX = an array, all zeros.
array_make:
        push    rsi
        push    rdi
        push    r15
        push    rcx
        mov     eax, ecx
        call    type_size
        mov     r15d, eax               ; R15 = the size of an element
        lea     rsi, [DimBuf]
        mov     eax, 1                  ; RAX = how many elements
        mov     r9d, r8d
.count:
        mov     rcx, [rsi + 8]
        sub     rcx, [rsi]
        inc     rcx
        jle     rt_e9
        mul     rcx
        test    rdx, rdx
        jnz     .memory
        mov     rdx, 1 shl 40
        cmp     rax, rdx
        ja      .memory
        add     rsi, 16
        dec     r9d
        jnz     .count
        push    rax
        push    r8
        mov     ecx, r8d
        shl     ecx, 4
        add     ecx, A.Bounds
        push    rcx
        mul     r15
        pop     rcx
        lea     rdi, [rax + 7]
        and     rdi, -8                 ; RDI = the bytes of all of them
        add     rcx, rdi
        push    rcx
        sys     DOS_ALLOC, rcx
        pop     rcx
        jc      .memory
        pop     r8
        pop     rdx
        mov     [rax + A.Elem], r15d
        mov     [rax + A.Dims], r8d
        mov     dword [rax + A.Seg], 0
        mov     [rax + A.Count], rdx
        add     rcx, rax
        sub     rcx, rdi
        mov     [rax + A.Data], rcx
        lea     rsi, [DimBuf]
        lea     rdx, [rax + A.Bounds]
.bounds:
        mov     r9, [rsi]
        mov     [rdx], r9
        mov     r10, [rsi + 8]
        sub     r10, r9
        inc     r10
        mov     [rdx + 8], r10
        add     rsi, 16
        add     rdx, 16
        dec     r8d
        jnz     .bounds
        mov     rdx, rax
        mov     r9, rdi
        mov     rdi, rcx
        mov     rcx, r9
        shr     rcx, 3
        xor     eax, eax
        rep     stosq
        mov     rax, rdx
        pop     rcx
        mov     [rax + A.Type], ecx
        pop     r15
        pop     rdi
        pop     rsi
        ret
.memory:
        rterr   7

; array_free: RCX = an array. Keeps RSI and RDI.
array_free:
        push    rsi
        push    rdi
        mov     rdi, rcx
        call    array_release
        sys     DOS_FREE, rdi
        pop     rdi
        pop     rsi
        ret
; array_release: RDI = an array: give back its strings, if it has them.
array_release:
        cmp     byte [rdi + A.Type], T_STR
        jne     .out
        push    rsi
        push    r15
        mov     rsi, [rdi + A.Data]
        mov     r15, [rdi + A.Count]
.next:
        mov     rcx, [rsi]
        test    rcx, rcx
        jz      .step
        mov     qword [rsi], 0
        call    str_release
.step:
        add     rsi, 8
        dec     r15
        jnz     .next
        pop     r15
        pop     rsi
.out:
        ret

; op_dim: the address of its slot and the bounds are on the stack. Cells: the
; type, the size of an element, how many dimensions (+ 256: only if it isn't
; there yet).
op_dim:
        mov     r15d, [rbx]
        mov     r8d, [rbx + 8]
        add     rbx, 12
        mov     r9d, r8d
        and     r8d, 0xFF
        mov     ecx, r8d
        shl     ecx, 4
        sub     rbp, rcx
        mov     rsi, rbp
        sub     rbp, 8
        mov     r10, [rbp]              ; R10 = the slot
        test    r9d, 0x100
        jz      .make
        cmp     qword [r10], 0
        jne     .done
.make:
        lea     rdi, [DimBuf]
        shr     ecx, 3
        rep     movsq
        push    r10
        push    r8
        mov     rcx, [r10]
        mov     qword [r10], 0
        test    rcx, rcx
        jz      .gone
        call    array_free
.gone:
        pop     r8
        mov     ecx, r15d
        call    array_make
        pop     r10
        mov     [r10], rax
.done:
        next

op_erase:
        cell    r15
        vpop    rsi
        mov     rcx, [rsi]
        test    rcx, rcx
        jz      .done
        test    r15d, r15d
        jz      .static
        mov     qword [rsi], 0
        call    array_free
        jmp     .done
.static:
        mov     rdi, rcx
        call    array_release
        mov     rcx, [rdi + A.Count]
        mov     eax, [rdi + A.Elem]
        imul    rcx, rax
        mov     rdi, [rdi + A.Data]
        xor     eax, eax
        rep     stosb
.done:
        next

; An element: the address of the array's slot and the subscripts are on the
; stack; the element's address takes their place.
op_idx1:
        vpop    rax
        mov     rdx, [rbp - 8]
        mov     rdx, [rdx]
        test    rdx, rdx
        jz      rt_e9
        cmp     dword [rdx + A.Dims], 1
        jne     rt_e9
        sub     rax, [rdx + A.Bounds]
        cmp     rax, [rdx + A.Bounds + 8]
        jae     rt_e9
        mov     ecx, [rdx + A.Elem]
        imul    rax, rcx
        add     rax, [rdx + A.Data]
        mov     [rbp - 8], rax
        next
op_idx2:
        vpop    rax
        vpop    rcx
        mov     rdx, [rbp - 8]
        mov     rdx, [rdx]
        test    rdx, rdx
        jz      rt_e9
        cmp     dword [rdx + A.Dims], 2
        jne     rt_e9
        sub     rax, [rdx + A.Bounds + 16]
        cmp     rax, [rdx + A.Bounds + 24]
        jae     rt_e9
        sub     rcx, [rdx + A.Bounds]
        cmp     rcx, [rdx + A.Bounds + 8]
        jae     rt_e9
        imul    rax, [rdx + A.Bounds + 8]
        add     rax, rcx
        mov     ecx, [rdx + A.Elem]
        imul    rax, rcx
        add     rax, [rdx + A.Data]
        mov     [rbp - 8], rax
        next
op_idxn:
        cell    r8                      ; R8 = how many subscripts
        mov     rcx, r8
        shl     rcx, 3
        mov     rdx, rbp
        sub     rdx, rcx
        mov     rdx, [rdx - 8]
        mov     rdx, [rdx]
        test    rdx, rdx
        jz      rt_e9
        cmp     [rdx + A.Dims], r8d
        jne     rt_e9
        mov     rcx, r8
        shl     rcx, 4
        lea     rsi, [rdx + rcx + A.Bounds]
        xor     eax, eax
.next:
        sub     rsi, 16
        vpop    rcx
        sub     rcx, [rsi]
        cmp     rcx, [rsi + 8]
        jae     rt_e9
        imul    rax, [rsi + 8]
        add     rax, rcx
        dec     r8
        jnz     .next
        mov     ecx, [rdx + A.Elem]
        imul    rax, rcx
        add     rax, [rdx + A.Data]
        mov     [rbp - 8], rax
        next
op_first:
        mov     rax, [rbp - 8]
        mov     rax, [rax]
        test    rax, rax
        jz      rt_e9
        mov     rax, [rax + A.Data]
        vpush   rax
        next

op_lbound:
        call    array_bound
        mov     rax, [rdx]
        mov     [rbp - 8], rax
        next
op_ubound:
        call    array_bound
        mov     rax, [rdx]
        add     rax, [rdx + 8]
        dec     rax
        mov     [rbp - 8], rax
        next
array_bound:
        vpop    rax
        mov     rdx, [rbp - 8]
        mov     rdx, [rdx]
        test    rdx, rdx
        jz      rt_e9
        dec     rax
        mov     ecx, [rdx + A.Dims]
        cmp     rax, rcx
        jae     rt_e9
        shl     rax, 4
        lea     rdx, [rdx + rax + A.Bounds]
        ret

; --- Changing types --------------------------------------------------------
; For the value on top (op_) and the one under it (op2_).
macro convert_ops prefix, at
{
prefix#_int_sng_cv:
        cvtsi2ss xmm0, qword [rbp - at]
        movd    eax, xmm0
        mov     [rbp - at], rax
        next
prefix#_int_dbl_cv:
        cvtsi2sd xmm0, qword [rbp - at]
        movsd   [rbp - at], xmm0
        next
prefix#_lng_int:
        mov     rax, [rbp - at]
        movsx   rcx, ax
        cmp     rax, rcx
        jne     rt_e6
        next
prefix#_sng_int:
        cvtss2si rax, dword [rbp - at]
        movsx   rcx, ax
        cmp     rax, rcx
        jne     rt_e6
        mov     [rbp - at], rax
        next
prefix#_sng_lng:
        cvtss2si rax, dword [rbp - at]
        movsxd  rcx, eax
        cmp     rax, rcx
        jne     rt_e6
        mov     [rbp - at], rax
        next
prefix#_sng_dbl:
        cvtss2sd xmm0, dword [rbp - at]
        movsd   [rbp - at], xmm0
        next
prefix#_dbl_int:
        cvtsd2si rax, qword [rbp - at]
        movsx   rcx, ax
        cmp     rax, rcx
        jne     rt_e6
        mov     [rbp - at], rax
        next
prefix#_dbl_lng:
        cvtsd2si rax, qword [rbp - at]
        movsxd  rcx, eax
        cmp     rax, rcx
        jne     rt_e6
        mov     [rbp - at], rax
        next
prefix#_dbl_sng:
        cvtsd2ss xmm0, qword [rbp - at]
        movd    eax, xmm0
        mov     [rbp - at], rax
        call    check_single
        next
}
        convert_ops op, 8
        convert_ops op2, 16

; check_single, check_double: RAX = a number: error 6 if it's infinite.
check_single:
        add     eax, eax
        cmp     eax, 0xFF000000
        je      rt_e6
        ret
check_double:
        add     rax, rax
        mov     rcx, 0xFFE0000000000000
        cmp     rax, rcx
        je      rt_e6
        ret

; --- Arithmetic ------------------------------------------------------------
macro whole_op name, instruction
{
op_#name#_int:
        vpop    rcx
        mov     rax, [rbp - 8]
        instruction rax, rcx
        mov     [rbp - 8], rax
        movsx   rcx, ax
        cmp     rax, rcx
        jne     rt_e6
        next
op_#name#_lng:
        vpop    rcx
        mov     rax, [rbp - 8]
        instruction rax, rcx
        mov     [rbp - 8], rax
        movsxd  rcx, eax
        cmp     rax, rcx
        jne     rt_e6
        next
}
        whole_op add, add
        whole_op sub, sub
        whole_op mul, imul

macro real_op name, single, double
{
op_#name#_sng:
        sub     rbp, 8
        movss   xmm0, [rbp - 8]
        single  xmm0, [rbp]
        movd    eax, xmm0
        mov     [rbp - 8], rax
        add     eax, eax
        cmp     eax, 0xFF000000
        je      rt_e6
        next
op_#name#_dbl:
        sub     rbp, 8
        movsd   xmm0, [rbp - 8]
        double  xmm0, [rbp]
        movsd   [rbp - 8], xmm0
        movq    rax, xmm0
        add     rax, rax
        mov     rcx, 0xFFE0000000000000
        cmp     rax, rcx
        je      rt_e6
        next
}
        real_op add, addss, addsd
        real_op sub, subss, subsd
        real_op mul, mulss, mulsd

op_div_sng:
        mov     eax, [rbp - 8]
        add     eax, eax
        jz      rt_e11
        sub     rbp, 8
        movss   xmm0, [rbp - 8]
        divss   xmm0, [rbp]
        movd    eax, xmm0
        mov     [rbp - 8], rax
        call    check_single
        next
op_div_dbl:
        mov     rax, [rbp - 8]
        add     rax, rax
        jz      rt_e11
        sub     rbp, 8
        movsd   xmm0, [rbp - 8]
        divsd   xmm0, [rbp]
        movsd   [rbp - 8], xmm0
        movq    rax, xmm0
        call    check_double
        next
op_pow_sng:
        sub     rbp, 8
        cvtss2sd xmm0, [rbp - 8]
        cvtss2sd xmm1, [rbp]
        call    m_pow
        cvtsd2ss xmm0, xmm0
        movd    eax, xmm0
        mov     [rbp - 8], rax
        call    check_single
        next
op_pow_dbl:
        sub     rbp, 8
        movsd   xmm0, [rbp - 8]
        movsd   xmm1, [rbp]
        call    m_pow
        movsd   [rbp - 8], xmm0
        movq    rax, xmm0
        call    check_double
        next

op_idiv_int:
        call    divide
        mov     [rbp - 8], rax
        movsx   rcx, ax
        cmp     rax, rcx
        jne     rt_e6
        next
op_idiv_lng:
        call    divide
        mov     [rbp - 8], rax
        movsxd  rcx, eax
        cmp     rax, rcx
        jne     rt_e6
        next
op_mod:
        call    divide
        mov     [rbp - 8], rdx
        next
divide:
        vpop    rcx
        test    rcx, rcx
        jz      rt_e11
        mov     rax, [rbp - 8]
        cqo
        idiv    rcx
        ret

op_and:
        vpop    rax
        and     [rbp - 8], rax
        next
op_or:
        vpop    rax
        or      [rbp - 8], rax
        next
op_xor:
        vpop    rax
        xor     [rbp - 8], rax
        next
op_eqv:
        vpop    rax
        xor     [rbp - 8], rax
        not     qword [rbp - 8]
        next
op_imp:
        vpop    rax
        not     qword [rbp - 8]
        or      [rbp - 8], rax
        next
op_not:
        not     qword [rbp - 8]
        next

op_abs_int:
        cmp     qword [rbp - 8], 0
        jns     op_nop
op_neg_int:
        neg     qword [rbp - 8]
        mov     rax, [rbp - 8]
        movsx   rcx, ax
        cmp     rax, rcx
        jne     rt_e6
        next
op_abs_lng:
        cmp     qword [rbp - 8], 0
        jns     op_nop
op_neg_lng:
        neg     qword [rbp - 8]
        mov     rax, [rbp - 8]
        movsxd  rcx, eax
        cmp     rax, rcx
        jne     rt_e6
        next
op_neg_sng:
        xor     dword [rbp - 8], 0x80000000
        next
op_neg_dbl:
        btc     qword [rbp - 8], 63
        next
op_abs_sng:
        and     dword [rbp - 8], 0x7FFFFFFF
        next
op_abs_dbl:
        btr     qword [rbp - 8], 63
        next

; --- Comparisons: -1 for true, 0 for false ---------------------------------
macro compare_ops name, whole, real
{
op_#name#_int:
        vpop    rcx
        xor     eax, eax
        cmp     [rbp - 8], rcx
        set#whole al
        neg     rax
        mov     [rbp - 8], rax
        next
op_#name#_sng:
        sub     rbp, 8
        movss   xmm0, [rbp - 8]
        xor     eax, eax
        comiss  xmm0, [rbp]
        set#real al
        neg     rax
        mov     [rbp - 8], rax
        next
op_#name#_dbl:
        sub     rbp, 8
        movsd   xmm0, [rbp - 8]
        xor     eax, eax
        comisd  xmm0, [rbp]
        set#real al
        neg     rax
        mov     [rbp - 8], rax
        next
op_#name#_str:
        call    str_compare_top         ; the flags, as after CMP
        mov     eax, 0
        set#whole al
        neg     rax
        mov     [rbp - 8], rax
        next
}
        compare_ops eq, e, e
        compare_ops ne, ne, ne
        compare_ops lt, l, b
        compare_ops gt, g, a
        compare_ops le, le, be
        compare_ops ge, ge, ae

; --- FOR and NEXT ----------------------------------------------------------
; The address of the variable is on the stack. Cells: where the limit and the
; step are, and the jump: out of the loop for FOR, back into it for NEXT.
macro for_whole type, load, size, part
{
op_for_#type:
        mov     ecx, [rbx]
        mov     edx, [rbx + 4]
        add     rbx, 8
        load    rcx, size [r12 + rcx]   ; the limit
        load    rdx, size [r12 + rdx]   ; the step
        vpop    rsi
        load    rax, size [rsi]
        test    rdx, rdx
        js      .down
        cmp     rax, rcx
        jg      .leave
        add     rbx, 4
        next
.down:
        cmp     rax, rcx
        jl      .leave
        add     rbx, 4
        next
.leave:
        movsxd  rax, dword [rbx]
        lea     rbx, [rbx + rax + 4]
        next
op_next_#type:
        looped
        mov     ecx, [rbx]
        mov     edx, [rbx + 4]
        add     rbx, 8
        load    rcx, size [r12 + rcx]
        load    rdx, size [r12 + rdx]
        vpop    rsi
        load    rax, size [rsi]
        add     rax, rdx
        load    r8, part
        cmp     r8, rax
        jne     rt_e6
        mov     [rsi], part
        test    rdx, rdx
        js      .down
        cmp     rax, rcx
        jg      .leave
.again:
        movsxd  rax, dword [rbx]
        lea     rbx, [rbx + rax + 4]
        next
.down:
        cmp     rax, rcx
        jge     .again
.leave:
        add     rbx, 4
        next
}
        for_whole int, movsx, word, ax
        for_whole lng, movsxd, dword, eax

macro for_real type, move, plus, compare, size
{
op_for_#type:
        mov     ecx, [rbx]
        mov     edx, [rbx + 4]
        add     rbx, 8
        move    xmm1, size [r12 + rcx]
        move    xmm2, size [r12 + rdx]
        vpop    rsi
        move    xmm0, size [rsi]
        xorps   xmm3, xmm3
        compare xmm2, xmm3
        jb      .down
        compare xmm0, xmm1
        ja      .leave
        add     rbx, 4
        next
.down:
        compare xmm0, xmm1
        jb      .leave
        add     rbx, 4
        next
.leave:
        movsxd  rax, dword [rbx]
        lea     rbx, [rbx + rax + 4]
        next
op_next_#type:
        looped
        mov     ecx, [rbx]
        mov     edx, [rbx + 4]
        add     rbx, 8
        move    xmm1, size [r12 + rcx]
        move    xmm2, size [r12 + rdx]
        vpop    rsi
        move    xmm0, size [rsi]
        plus    xmm0, xmm2
        move    size [rsi], xmm0
        xorps   xmm3, xmm3
        compare xmm2, xmm3
        jb      .down
        compare xmm0, xmm1
        ja      .leave
.again:
        movsxd  rax, dword [rbx]
        lea     rbx, [rbx + rax + 4]
        next
.down:
        compare xmm0, xmm1
        jae     .again
.leave:
        add     rbx, 4
        next
}
        for_real sng, movss, addss, comiss, dword
        for_real dbl, movsd, addsd, comisd, qword

; ---------------------------------------------------------------------------
; Numbers from the stack, for the routines that take DOUBLEs.
;   arg_long        RAX = it as a LONG (error 6 if it's too big)
;   arg_byte        RAX = its low byte
;   arg_optional    carry set, and RAX = -1, if it was left out
; Change only RAX and RCX.
; ---------------------------------------------------------------------------
arg_optional:
        mov     rax, [rbp - 8]
        mov     rcx, 0x7FF8000000000000
        cmp     rax, rcx
        je      .missing
        call    arg_long
        clc
        ret
.missing:
        sub     rbp, 8
        mov     rax, -1
        stc
        ret
arg_long:
        sub     rbp, 8
        cvtsd2si rax, qword [rbp]
        movsxd  rcx, eax
        cmp     rax, rcx
        jne     rt_e6
        ret
arg_byte:
        call    arg_long
        movzx   eax, al
        ret
