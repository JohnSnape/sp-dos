; ===========================================================================
; SP-DOS - programs\basic\common.asm
;
; What every part of SP Basic uses: types, records, small macros, and the
; memory the compiler works in.
; ===========================================================================

; --- Types -----------------------------------------------------------------
; A type fits in 32 bits. The low byte says which kind; for STRING * n the
; rest is n, and for a TYPE record it's the record's number.
T_INT           = 1                     ; INTEGER, 16 bits
T_LNG           = 2                     ; LONG, 32 bits
T_SNG           = 3                     ; SINGLE
T_DBL           = 4                     ; DOUBLE
T_STR           = 5                     ; STRING
T_FIX           = 6                     ; STRING * n
T_REC           = 7                     ; a TYPE

; --- Tokens ----------------------------------------------------------------
; The lexer turns the whole program into an array of these. While compiling,
; RBX always points to the next one.
TK_EOF          = 0
TK_EOL          = 1                     ; the end of a line
TK_NAME         = 2                     ; a word: Val = its name record
TK_INT          = 3                     ; numbers, by type (same as T_ + 2)
TK_LNG          = 4
TK_SNG          = 5
TK_DBL          = 6
TK_STR          = 7                     ; Val = a string
TK_OP           = 8                     ; Sub = the character
TK_DATA         = 9                     ; Val = how many DATA items so far
TK_META         = 10                    ; Sub = 1 $DYNAMIC, 0 $STATIC

T.Kind          = 0                     ; byte
T.Sub           = 1                     ; byte: a name's suffix type, an operator
T.First         = 2                     ; byte: 1 = the first on its line
T.Kw            = 4                     ; word: the keyword's number, or 0
T.Line          = 8                     ; dword: file * 2^24 + line
T.Col           = 12                    ; word: column, from 1
T.Len           = 14                    ; word: how long
T.Val           = 16
T.Pos           = 24                    ; where it is in the source
T_SIZE          = 32

; Operators of two characters have a letter of their own.
OP_LE           = 'L'                   ; <=
OP_GE           = 'G'                   ; >=
OP_NE           = 'N'                   ; <>

; --- Names -----------------------------------------------------------------
; Each different word in the program has one record, in capitals and
; without its suffix.
N.Next          = 0
N.Kw            = 8                     ; dword: keyword number, or 0
N.Len           = 12
N.Proc          = 16                    ; the SUB, FUNCTION or DEF FN
N.Type          = 24                    ; dword: the TYPE's number + 1
N.Data          = 28                    ; dword: a label's place in DATA + 1
N.Labels        = 32                    ; labels with this name
N.Fn            = 40                    ; the built-in function (no $)
N.FnS           = 48                    ; the built-in function with $
N.Stmt          = 56                    ; dword: the statement's routine
N.Text          = 60                    ; the characters, then 0

; --- Labels ----------------------------------------------------------------
L.Next          = 0                     ; another with the same name
L.Proc          = 8                     ; the procedure it's in (0: none)
L.Code          = 16                    ; dword: where it is + 1, or 0 yet
L.Chain         = 20                    ; dword: jumps waiting for it
L_SIZE          = 24

; --- Variables -------------------------------------------------------------
S.Next          = 0
S.Name          = 8
S.Type          = 16                    ; dword
S.Kind          = 20                    ; byte
S.Class         = 21                    ; byte
S.Flags         = 22                    ; byte
S.Dims          = 23                    ; byte: how many subscripts (0: any)
S.Off           = 24                    ; dword: where, from the frame or globals
S.Clean         = 32                    ; the next to give back at the end
S.Init          = 40                    ; the next array to make at the start
S.Val           = 48                    ; CONST: the value; array: its bounds
S_SIZE          = 56
SK_SCALAR       = 0
SK_ARRAY        = 1
SK_CONST        = 2
SC_GLOBAL       = 0                     ; at Off in the globals
SC_LOCAL        = 1                     ; at Off in the procedure's frame
SC_PARAM        = 2                     ; its address is at Off in the frame
SF_SHARED       = 1
SF_AS           = 2                     ; declared with AS
SF_DYNAMIC      = 4                     ; REDIM, $DYNAMIC

; --- TYPE records ----------------------------------------------------------
R.Name          = 0
R.Size          = 8                     ; dword: bytes
R.Fields        = 16                    ; a list of fields
R_SIZE          = 24
D.Next          = 0
D.Name          = 8
D.Type          = 16                    ; dword
D.Off           = 20                    ; dword
D_SIZE          = 24

; --- SUBs, FUNCTIONs and DEF FNs -------------------------------------------
P.Next          = 0
P.Name          = 8
P.Kind          = 16                    ; byte
P.Static        = 17                    ; byte
P.Dyn           = 18                    ; byte: $DYNAMIC was on
P.NParams       = 20                    ; dword
P.Params        = 24
P.Ret           = 32                    ; dword: what a function returns
P.RetOff        = 36                    ; dword: where it's kept
P.Body          = 40                    ; its first token
P.End           = 48                    ; the token after it
P.DefTab        = 56
P.Code          = 64                    ; its code (an address)
P.Frame         = 72                    ; dword: bytes of variables
P.Line          = 76                    ; dword
P.Syms          = 80
P.Clean         = 88
P.Init          = 96
P.Erl           = 104                   ; dword: the line number before it
P_SIZE          = 112
PK_SUB          = 0
PK_FUNCTION     = 1
PK_DEF          = 2
PM.Name         = 0                     ; a parameter
PM.Type         = 8                     ; dword
PM.Array        = 12                    ; byte
PM.As           = 13                    ; byte
PM_SIZE         = 16

; --- A procedure's frame, while it runs ------------------------------------
F.Prev          = 0                     ; the caller's frame
F.Ret           = 8                     ; where to go on
F.Proc          = 16                    ; 0 = the module's code
F.Eval          = 24                    ; its own start of the value stack
F.Gosub         = 32                    ; and of the GOSUB stack
F.Chan          = 40                    ; where the caller was printing
F_SIZE          = 48

; ---------------------------------------------------------------------------
; sys: like the dos macro, for code that doesn't keep track of where the
; stack is. sys_call puts it on a multiple of 16, with the shadow space.
; ---------------------------------------------------------------------------
macro sys function*, [arg]
{
common
        local n
        n = 0
forward
        if ~ arg eq
                if n = 0
                        uefi_arg rcx, arg
                else if n = 1
                        uefi_arg rdx, arg
                else if n = 2
                        uefi_arg r8, arg
                else if n = 3
                        uefi_arg r9, arg
                end if
                n = n + 1
        end if
common
        mov     eax, function
        call    sys_call
}

sys_call:
        push    rbp
        mov     rbp, rsp
        and     rsp, -16
        sub     rsp, 32
        call    dos_call
        mov     rsp, rbp
        pop     rbp
        ret

; cerr: stop compiling, with a message. A % in it becomes the name in ErrName.
macro cerr text
{
        call    compile_error
        db      text, 0
}

; rterr: a run-time error, as ON ERROR sees it.
macro rterr code
{
        mov     eax, code
        jmp     rt_error
}

; --- For the machine's routines (see vm.asm) -------------------------------
; next: on to the next operation. vpush, vpop: the value stack.
macro next
{
        mov     eax, [rbx]
        add     rbx, 4
        add     rax, r14
        jmp     rax
}
macro vpush reg
{
        mov     [rbp], reg
        add     rbp, 8
}
macro vpop reg
{
        sub     rbp, 8
        mov     reg, [rbp]
}
; cell: the next cell, extended to 64 bits.
macro cell reg
{
        movsxd  reg, dword [rbx]
        add     rbx, 4
}

; looped: a jump back: every so often, look at the clock and the keyboard.
macro looped
{
        local   go
        dec     dword [BreakCount]
        jns     go
        call    machine_tick
go:
}

; ---------------------------------------------------------------------------
; arena: RCX = bytes -> RAX = memory, all zeros, that lasts until the next
; program is compiled. (Changes RAX only.)
; ---------------------------------------------------------------------------
ARENA_CHUNK     = 1 shl 18

arena:
        push    rcx
        push    rdx
        push    rdi
        add     rcx, 7
        and     rcx, -8
        mov     rax, [ArenaPtr]
        add     rax, rcx
        cmp     rax, [ArenaEnd]
        ja      .more
.have:
        mov     rdi, [ArenaPtr]
        mov     [ArenaPtr], rax
        push    rdi
        shr     rcx, 3
        xor     eax, eax
        rep     stosq
        pop     rax
        pop     rdi
        pop     rdx
        pop     rcx
        ret
.more:
        push    rcx
        push    r8
        push    r9
        push    r10
        push    r11
        mov     edx, ARENA_CHUNK - 64
        cmp     rcx, rdx
        jae     .big
        mov     rcx, rdx
.big:
        add     rcx, 16
        push    rcx
        sys     DOS_ALLOC, rcx
        pop     rcx
        jc      out_of_memory
        mov     rdx, [ArenaList]        ; the chunks are in a list, to give back
        mov     [rax], rdx
        mov     [ArenaList], rax
        add     rcx, rax
        mov     [ArenaEnd], rcx
        add     rax, 16
        mov     [ArenaPtr], rax
        pop     r11
        pop     r10
        pop     r9
        pop     r8
        pop     rcx
        add     rax, rcx
        jmp     .have

; arena_free: give all of it back.
arena_free:
        push    rsi
.next:
        mov     rcx, [ArenaList]
        test    rcx, rcx
        jz      .done
        mov     rax, [rcx]
        mov     [ArenaList], rax
        sys     DOS_FREE, rcx
        jmp     .next
.done:
        mov     [ArenaPtr], rcx
        mov     [ArenaEnd], rcx
        pop     rsi
        ret

; ---------------------------------------------------------------------------
; compile_error: comes here with a call; the message is right after it.
; Works out the text and the place, and leaves the compiler.
; ---------------------------------------------------------------------------
compile_error:
        pop     rsi
        lea     rdi, [ErrText]
        lea     r9, [ErrText + 200]
.copy:
        lodsb
        cmp     al, '%'
        je      .name
        stosb
        test    al, al
        jz      .done
        cmp     rdi, r9
        jb      .copy
        xor     eax, eax
        stosb
        jmp     .done
.name:
        mov     r8, [ErrName]
        test    r8, r8
        jz      .copy
        mov     ecx, [r8 + N.Len]
        cmp     ecx, 60
        jbe     .fits
        mov     ecx, 60
.fits:
        add     r8, N.Text
.name_next:
        test    ecx, ecx
        jz      .copy
        mov     al, [r8]
        stosb
        inc     r8
        dec     ecx
        jmp     .name_next
.done:
        test    rbx, rbx
        jz      .leave
        mov     eax, [rbx + T.Line]
        mov     [ErrLine], eax
        movzx   eax, word [rbx + T.Col]
        mov     [ErrCol], eax
.leave:
        mov     rsp, [CompileRsp]
        mov     eax, 1
        stc
        ret                             ; (to whoever called compile)

out_of_memory:
        mov     rcx, [CompileRsp]
        test    rcx, rcx
        jz      .running
        xor     ebx, ebx
        cerr    'Out of memory'
.running:
        rterr   7

; Errors said from several places. RBX = the token that's wrong.
bad_syntax:
        cerr    'Syntax error'
need_number:
        cerr    'Type mismatch: a number is needed here'
need_string:
        cerr    'Type mismatch: a string is needed here'
need_variable:
        cerr    'Expected: a variable'
