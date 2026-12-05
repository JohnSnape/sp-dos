; ===========================================================================
; SP-DOS - programs\basic\compile.asm
;
; From a program's text to code for the machine in vm.asm.
;
;   compile         all of it
;   pass_one        the labels, TYPEs, SUBs and FUNCTIONs, before anything else
;   block           statements, up to the word that ends them
;   statement       one statement
;   chain_..., label_...    jumps
;
; The code is made in one go, so a jump forward doesn't know its distance
; yet. Its cell holds the place of the one before that goes to the same
; spot, so they form a chain, and chain_fix fills them all in.
; ===========================================================================

; ---------------------------------------------------------------------------
; compile: RCX = the text (0 at its end; it has to stay there), [MainName] =
; the file's name. Carry set if there's an error: ErrText, ErrLine, ErrCol.
; ---------------------------------------------------------------------------
compile:
        push    rbx
        push    rsi
        push    rdi
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        call    .body
        mov     qword [CompileRsp], 0
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rdi
        pop     rsi
        pop     rbx
        ret
.body:
        mov     [CompileRsp], rsp
        push    rcx
        call    arena_free
        call    data_free
        ; Everything the compiler keeps starts at 0.
        lea     rdi, [CompileVars]
        lea     rcx, [CompileVarsEnd]
        sub     rcx, rdi
        xor     eax, eax
        rep     stosb
        mov     dword [GlobSize], F_SIZE
        mov     dword [FileCount], 1
        xor     ebx, ebx
        call    names_init
        cmp     qword [Tokens], 0
        jne     .have_tokens
        sys     DOS_ALLOC, 1 shl 20
        jc      out_of_memory
        mov     [Tokens], rax
        add     rax, 1 shl 20
        mov     [TokEnd], rax
.have_tokens:
        mov     rax, [Tokens]
        mov     [TokNext], rax
        mov     qword [rax], 0
        pop     rcx
        xor     edx, edx
        call    lex_text
        mov     rdi, [TokNext]
        xor     eax, eax
        mov     [rdi], rax
        mov     [rdi + T_SIZE], rax
        mov     [rdi + T_SIZE * 2], rax
        mov     rcx, [rdi - T_SIZE + T.Line]
        mov     [rdi + T.Line], rcx

        ; Room for the code: 64 bytes for each token is more than it takes.
        ; And a 16-byte record for each statement.
        sub     rdi, [Tokens]
        lea     rsi, [rdi * 2 + 65536]
        call    code_free
        sys     DOS_ALLOC, rsi
        jc      out_of_memory
        mov     [CodeBase], rax
        lea     rsi, [rdi + 4096]
        sys     DOS_ALLOC, rsi
        jc      out_of_memory
        mov     [StTab], rax
        mov     [StNext], rax

        call    pass_one

        ; The module's own code.
        mov     rbx, [Tokens]
        mov     r12, [CodeBase]
        op      op_nop                  ; (so that no jump is at 0)
        mov     byte [Dynamic], 0
        call    deftab_init
        call    block
        cmp     byte [rbx + T.Kind], TK_EOF
        jne     bad_end
        op      op_end

        ; The procedures.
        mov     rsi, [ProcList]
.proc:
        test    rsi, rsi
        jz      .done
        push    rsi
        call    compile_proc
        pop     rsi
        mov     rsi, [rsi + P.Next]
        jmp     .proc
.done:
        mov     [CodeEnd], r12
        clc
        ret

; compile_proc: RSI = a procedure
compile_proc:
        mov     [CurProc], rsi
        mov     al, [rsi + P.Dyn]
        mov     [Dynamic], al
        mov     eax, [rsi + P.Erl]
        mov     [CurErl], eax
        mov     dword [rsi + P.Frame], F_SIZE
        mov     rax, rsi
        mov     rsi, [rax + P.DefTab]
        lea     rdi, [DefTab]
        mov     ecx, 26
        rep     movsb
        mov     rsi, rax

        ; Each parameter's slot has its address in it.
        mov     r13d, [rsi + P.NParams]
        mov     r14, [rsi + P.Params]
.param:
        test    r13d, r13d
        jz      .params_done
        mov     ecx, S_SIZE
        call    arena
        mov     rcx, [r14 + PM.Name]
        mov     [rax + S.Name], rcx
        mov     ecx, [r14 + PM.Type]
        mov     [rax + S.Type], ecx
        mov     byte [rax + S.Class], SC_PARAM
        mov     cl, [r14 + PM.Array]
        mov     [rax + S.Kind], cl
        cmp     byte [r14 + PM.As], 0
        je      .no_as
        mov     byte [rax + S.Flags], SF_AS
.no_as:
        mov     ecx, [rsi + P.Frame]
        mov     [rax + S.Off], ecx
        add     dword [rsi + P.Frame], 8
        mov     rcx, [rsi + P.Syms]
        mov     [rax + S.Next], rcx
        mov     [rsi + P.Syms], rax
        add     r14, PM_SIZE
        dec     r13d
        jmp     .param
.params_done:
        ; A function's value has a slot of its own.
        cmp     byte [rsi + P.Kind], PK_SUB
        je      .code
        mov     ecx, [rsi + P.Frame]
        mov     [rsi + P.RetOff], ecx
        add     dword [rsi + P.Frame], 8
.code:
        mov     [rsi + P.Code], r12
        mov     rbx, [rsi + P.Body]
        cmp     byte [rsi + P.Kind], PK_DEF
        jne     .block
        cmp     word [rbx + T.Kind], TK_OP + '=' * 256
        jne     .block
        ; DEF FNX(...) = expression
        call    statement_begin
        add     rbx, T_SIZE
        call    expr
        mov     rsi, [CurProc]
        mov     ecx, [rsi + P.Ret]
        push    rcx
        call    convert
        pop     rax
        mov     rsi, [CurProc]
        mov     ecx, [rsi + P.RetOff]
        mov     edx, SC_LOCAL
        call    lv_store
        op      op_ret
        call    statement_end
        jmp     .end
.block:
        call    block
        mov     rsi, [CurProc]
        cmp     rbx, [rsi + P.End]
        jne     bad_end
        op      op_ret
.end:
        mov     qword [CurProc], 0
        ret

; bad_end: RBX = a word that ends something that hasn't begun.
bad_end:
        movzx   eax, word [rbx + T.Kw]
        cmp     eax, K_NEXT
        je      .next
        cmp     eax, K_LOOP
        je      .loop
        cmp     eax, K_WEND
        je      .wend
        cmp     eax, K_ELSE
        je      .else
        cmp     eax, K_ELSEIF
        je      .else
        cmp     eax, K_CASE
        je      .case
        cmp     eax, K_END
        je      .end
        cmp     byte [rbx + T.Kind], TK_EOF
        jne     bad_syntax
        cerr    'SUB, FUNCTION or DEF FN without its END'
.next:
        cerr    'NEXT without FOR'
.loop:
        cerr    'LOOP without DO'
.wend:
        cerr    'WEND without WHILE'
.else:
        cerr    'ELSE without IF'
.case:
        cerr    'CASE without SELECT'
.end:
        cerr    'END without what it belongs to'

; deftab_init: names are SINGLE until DEFINT and the others say something else.
deftab_init:
        lea     rdi, [DefTab]
        mov     al, T_SNG
        mov     ecx, 26
        rep     stosb
        ret

; code_free, data_free: give back what the program before had.
code_free:
        mov     rcx, [CodeBase]
        test    rcx, rcx
        jz      .table
        sys     DOS_FREE, rcx
        mov     qword [CodeBase], 0
.table:
        mov     rcx, [StTab]
        test    rcx, rcx
        jz      .out
        sys     DOS_FREE, rcx
        mov     qword [StTab], 0
.out:
        ret
data_free:
        mov     rcx, [DataTab]
        test    rcx, rcx
        jz      .files
        sys     DOS_FREE, rcx
        mov     qword [DataTab], 0
        mov     dword [DataRoom], 0
.files:
        ret

; ---------------------------------------------------------------------------
; load_include: PathBuf = a file's name, RDX = its length -> RAX = its text,
; EDX = its number.
; ---------------------------------------------------------------------------
load_include:
        xor     ebx, ebx
        mov     edi, [FileCount]
        cmp     edi, 15
        ja      .many
        inc     dword [FileCount]
        lea     rsi, [PathBuf]
        xor     ecx, ecx
.length:
        cmp     byte [rsi + rcx], 0
        je      .counted
        inc     ecx
        jmp     .length
.counted:
        ; Remember its name, for messages.
        push    rcx
        inc     ecx
        call    arena
        pop     rcx
        lea     rdx, [FileNames]
        mov     [rdx + rdi * 8], rax
        push    rdi
        mov     rdi, rax
        rep     movsb
        pop     rdi
        lea     rcx, [PathBuf]
        mov     edx, 1                  ; (in the arena)
        call    load_text
        jnc     .have
        ; Not here: then in the program's own folder.
        lea     rsi, [FileNames]
        mov     rsi, [rsi + rdi * 8]
        mov     rdx, [MainName]
        xor     ecx, ecx
        xor     r8d, r8d                ; R8 = how long the folder's name is
.folder:
        mov     al, [rdx + rcx]
        inc     ecx
        cmp     al, '/'
        jne     .folder_next
        mov     r8d, ecx
.folder_next:
        test    al, al
        jnz     .folder
        test    r8d, r8d
        jz      .missing
        cmp     byte [rsi], '/'
        je      .missing
        push    rdi
        lea     rdi, [PathBuf]
        mov     r9, rsi
        mov     rsi, rdx
        mov     ecx, r8d
        rep     movsb
        mov     rsi, r9
        mov     ecx, PATH_MAX
        sub     ecx, r8d
.name:
        lodsb
        stosb
        test    al, al
        jz      .again
        dec     ecx
        jnz     .name
        mov     byte [rdi], 0
.again:
        pop     rdi
        lea     rcx, [PathBuf]
        mov     edx, 1
        call    load_text
        jc      .missing
.have:
        mov     edx, edi
        ret
.missing:
        cerr    "The $INCLUDE file isn't there"
.many:
        cerr    'Too many $INCLUDE files'

; ---------------------------------------------------------------------------
; load_text: RCX = a file's name, EDX = 1 for memory from the arena, 0 for a
; block of its own -> RAX = its text with a 0 after it, RDX = its length.
; Carry set (RAX = the error) if it can't be read.
; ---------------------------------------------------------------------------
load_text:
        push    rsi
        push    rdi
        push    r13
        push    r14
        mov     r14d, edx
        sys     DOS_OPEN, rcx, OPEN_READ
        jc      .out
        mov     rsi, rax                ; RSI = the handle
        sys     DOS_SEEK, rsi, 0, 2
        jc      .close
        mov     rdi, rax                ; RDI = its length
        sys     DOS_SEEK, rsi, 0, 0
        lea     rcx, [rdi + 16]
        test    r14d, r14d
        jnz     .arena
        sys     DOS_ALLOC, rcx
        jc      .close
        jmp     .read
.arena:
        call    arena
.read:
        mov     r13, rax                ; R13 = the text
        sys     DOS_READ, rsi, r13, rdi
        jc      .close
        mov     rdi, rax
        mov     byte [r13 + rdi], 0
        sys     DOS_CLOSE, rsi
        mov     rax, r13
        mov     rdx, rdi
        clc
.out:
        pop     r14
        pop     r13
        pop     rdi
        pop     rsi
        ret
.close:
        mov     rdi, rax
        sys     DOS_CLOSE, rsi
        mov     rax, rdi
        stc
        jmp     .out

; ---------------------------------------------------------------------------
; pass_one: find every label, TYPE, SUB, FUNCTION and DEF FN, so that the
; rest can use them before they've been seen.
; R13 = 1 at the start of a statement, R14 = the procedure we're in.
; ---------------------------------------------------------------------------
pass_one:
        call    deftab_init
        mov     rbx, [Tokens]
        xor     r14d, r14d
.statement:
        mov     r13d, 1
.token:
        movzx   eax, byte [rbx + T.Kind]
        cmp     eax, TK_EOL
        je      .end_statement
        jb      .done
        cmp     byte [rbx + T.First], 0
        je      .not_first
        ; A number in front of a line, or a name and a colon, is a label.
        cmp     eax, TK_INT
        jb      .maybe_name
        cmp     eax, TK_DBL
        jbe     .label
.maybe_name:
        cmp     eax, TK_NAME
        jne     .not_first
        call    is_label
        jc      .not_first
        call    .add_label
        add     rbx, T_SIZE * 2
        jmp     .statement
.label:
        call    .add_label
        add     rbx, T_SIZE
        jmp     .statement
.not_first:
        cmp     eax, TK_OP
        je      .op
        cmp     eax, TK_DATA
        je      .data
        cmp     eax, TK_META
        je      .meta
        cmp     eax, TK_NAME
        jne     .step
        test    r13d, r13d
        jz      .step
        movzx   eax, word [rbx + T.Kw]
        cmp     eax, K_SUB
        je      .sub
        cmp     eax, K_FUNCTION
        je      .function
        cmp     eax, K_DEF
        je      .def
        cmp     eax, K_END
        je      .end_word
        cmp     eax, K_TYPE
        je      .type
        cmp     eax, K_OPTION
        je      .option
        cmp     eax, K_ON
        je      .on
        cmp     eax, K_DEFINT
        jb      .step
        cmp     eax, K_DEFSTR
        ja      .step
        call    st_deftype
        jmp     .token
.op:
        cmp     byte [rbx + T.Sub], ':'
        jne     .step
.end_statement:
        add     rbx, T_SIZE
        jmp     .statement
.step:
        add     rbx, T_SIZE
        xor     r13d, r13d
        jmp     .token
.data:
        mov     rax, [rbx + T.Val]
        mov     [CurData], eax
        jmp     .step
.meta:
        mov     al, [rbx + T.Sub]
        mov     [Dynamic], al
        jmp     .step
.done:
        ret

.on:
        movzx   eax, word [rbx + T_SIZE + T.Kw]
        cmp     eax, K_KEY
        je      .event
        mov     rax, [rbx + T_SIZE + T.Val]
        cmp     byte [rbx + T_SIZE + T.Kind], TK_NAME
        jne     .step
        cmp     dword [rax + N.Text], 'TIME'
        jne     .step
.event:
        mov     byte [UsesEvents], 1
        jmp     .step

.option:
        add     rbx, T_SIZE * 2         ; OPTION BASE n
        cmp     byte [rbx + T.Kind], TK_INT
        jne     bad_syntax
        mov     rax, [rbx + T.Val]
        cmp     rax, 1
        ja      bad_syntax
        mov     [OptionBase], eax
        jmp     .step

; --- SUB, FUNCTION, DEF
.sub:
        mov     r15d, PK_SUB
        jmp     .proc
.function:
        mov     r15d, PK_FUNCTION
.proc:
        test    r14, r14
        jz      .proc_ok
        cerr    "A SUB or FUNCTION can't be inside another"
.proc_ok:
        add     rbx, T_SIZE
        call    proc_new
        mov     r14, rax
        jmp     .token
.def:
        cmp     word [rbx + T_SIZE + T.Kw], K_SEG
        je      .step
        add     rbx, T_SIZE
        mov     r15d, PK_DEF
        call    proc_new
        cmp     word [rbx + T.Kind], TK_OP + '=' * 256
        je      .def_line
        mov     r14, rax
        jmp     .token
.def_line:
        ; One line: it ends where the line does.
        cmp     byte [rbx + T.Kind], TK_EOL
        je      .def_end
        cmp     word [rbx + T.Kind], TK_OP + ':' * 256
        je      .def_end
        add     rbx, T_SIZE
        jmp     .def_line
.def_end:
        mov     [rax + P.End], rbx
        jmp     .token

.end_word:
        test    r14, r14
        jz      .step
        movzx   eax, word [rbx + T_SIZE + T.Kw]
        cmp     eax, K_SUB
        je      .end_proc
        cmp     eax, K_FUNCTION
        je      .end_proc
        cmp     eax, K_DEF
        jne     .step
.end_proc:
        mov     [r14 + P.End], rbx
        xor     r14d, r14d
        add     rbx, T_SIZE
        jmp     .step

; --- TYPE name ... END TYPE
.type:
        add     rbx, T_SIZE
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     bad_syntax
        mov     rsi, [rbx + T.Val]
        mov     [ErrName], rsi
        cmp     dword [rsi + N.Type], 0
        je      .type_new
        cerr    'Duplicate definition: TYPE %'
.type_new:
        add     rbx, T_SIZE
        mov     ecx, R_SIZE
        call    arena
        mov     rdi, rax                ; RDI = its record
        mov     [rdi + R.Name], rsi
        mov     eax, [RecCount]
        cmp     eax, RECS_MAX
        jae     .type_many
        lea     rcx, [RecTab]
        mov     [rcx + rax * 8], rdi
        inc     eax
        mov     [RecCount], eax
        push    rsi
        push    rax
.field:
        cmp     byte [rbx + T.Kind], TK_EOL
        je      .field_skip
        jb      .type_open
        cmp     word [rbx + T.Kind], TK_OP + ':' * 256
        je      .field_skip
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     bad_syntax
        cmp     word [rbx + T.Kw], K_END
        jne     .field_new
        cmp     word [rbx + T_SIZE + T.Kw], K_TYPE
        je      .type_end
.field_new:
        mov     ecx, D_SIZE
        call    arena
        mov     rsi, rax
        mov     rcx, [rbx + T.Val]
        mov     [ErrName], rcx
        mov     [rsi + D.Name], rcx
        add     rbx, T_SIZE
        cmp     word [rbx + T.Kw], K_AS
        jne     need_as
        add     rbx, T_SIZE
        push    rdi
        push    rsi
        call    as_type
        pop     rsi
        pop     rdi
        cmp     al, T_STR
        jne     .field_type
        cerr    'Strings inside a TYPE need a length: AS STRING * n'
.field_type:
        mov     [rsi + D.Type], eax
        mov     ecx, [rdi + R.Size]
        mov     [rsi + D.Off], ecx
        call    type_size
        add     [rdi + R.Size], eax
        mov     rax, [rdi + R.Fields]
        mov     [rsi + D.Next], rax
        mov     [rdi + R.Fields], rsi
        jmp     .field
.field_skip:
        add     rbx, T_SIZE
        jmp     .field
.type_end:
        pop     rax
        pop     rsi
        mov     [rsi + N.Type], eax
        add     rbx, T_SIZE
        jmp     .step
.type_open:
        cerr    'TYPE without END TYPE'
.type_many:
        cerr    'Too many TYPEs'

; .add_label: RBX = a label's token, in R14
.add_label:
        call    label_name
        mov     [ErrName], rax
        mov     rcx, r14
        push    rax
        call    label_find
        pop     rcx
        test    rax, rax
        jz      .label_new
        cerr    'Duplicate label: %'
.label_new:
        cmp     dword [rcx + N.Data], 0
        jne     .label_data
        mov     eax, [CurData]
        inc     eax
        mov     [rcx + N.Data], eax
.label_data:
        push    rcx
        mov     ecx, L_SIZE
        call    arena
        pop     rcx
        mov     [rax + L.Proc], r14
        mov     rdx, [rcx + N.Labels]
        mov     [rax + L.Next], rdx
        mov     [rcx + N.Labels], rax
        ; The last line number, for ERL.
        cmp     byte [rbx + T.Kind], TK_NAME
        je      .label_out
        call    label_number
        mov     [CurErl], eax
.label_out:
        ret

need_as:
        cerr    'Expected: AS'

; ---------------------------------------------------------------------------
; proc_new: RBX = the name after SUB, FUNCTION or DEF, R15D = PK_...: make its
; record, with its parameters -> RAX = it; RBX = its first token.
; ---------------------------------------------------------------------------
proc_new:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     bad_syntax
        mov     rsi, [rbx + T.Val]
        mov     [ErrName], rsi
        cmp     qword [rsi + N.Proc], 0
        je      .new
        cerr    'Duplicate definition: %'
.new:
        cmp     r15d, PK_DEF
        jne     .make
        cmp     word [rsi + N.Text], 'FN'
        je      .make
        cerr    'DEF function names must start with FN'
.make:
        mov     ecx, P_SIZE
        call    arena
        mov     rdi, rax                ; RDI = the procedure
        mov     [rdi + P.Name], rsi
        mov     [rsi + N.Proc], rdi
        mov     [rdi + P.Kind], r15b
        mov     eax, [rbx + T.Line]
        mov     [rdi + P.Line], eax
        mov     eax, [CurErl]
        mov     [rdi + P.Erl], eax
        mov     al, [Dynamic]
        mov     [rdi + P.Dyn], al
        ; At the end of the list, so they're compiled in order.
        mov     rax, [ProcLast]
        test    rax, rax
        jnz     .after
        mov     [ProcList], rdi
        jmp     .linked
.after:
        mov     [rax + P.Next], rdi
.linked:
        mov     [ProcLast], rdi
        cmp     r15d, PK_SUB
        je      .no_type
        call    name_type
        mov     [rdi + P.Ret], eax
.no_type:
        mov     ecx, 32                 ; the letters' types, as they are here
        call    arena
        mov     [rdi + P.DefTab], rax
        push    rdi
        mov     rdi, rax
        lea     rsi, [DefTab]
        mov     ecx, 26
        rep     movsb
        pop     rdi
        add     rbx, T_SIZE

        ; The parameters.
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        jne     .static
        sub     rbx, T_SIZE
        call    count_args
        add     rbx, T_SIZE * 2
        mov     [rdi + P.NParams], ecx
        test    ecx, ecx
        jz      .close
        shl     ecx, 4                  ; (PM_SIZE)
        call    arena
        mov     [rdi + P.Params], rax
        mov     rsi, rax
.param:
        cmp     word [rbx + T.Kw], K_BYVAL
        jne     .param_name
        add     rbx, T_SIZE
.param_name:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     bad_syntax
        call    name_type
        mov     [rsi + PM.Type], eax
        mov     rax, [rbx + T.Val]
        mov     [rsi + PM.Name], rax
        mov     [ErrName], rax
        movzx   r8d, byte [rbx + T.Sub]
        add     rbx, T_SIZE
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        jne     .param_as
        add     rbx, T_SIZE
        call    need_close
        mov     byte [rsi + PM.Array], SK_ARRAY
.param_as:
        cmp     word [rbx + T.Kw], K_AS
        jne     .param_next
        add     rbx, T_SIZE
        push    rsi
        push    rdi
        call    as_type
        pop     rdi
        pop     rsi
        mov     [rsi + PM.Type], eax
        mov     byte [rsi + PM.As], 1
.param_next:
        add     rsi, PM_SIZE
        call    accept_comma
        jnc     .param
.close:
        call    need_close
.static:
        cmp     word [rbx + T.Kw], K_STATIC
        jne     .out
        mov     byte [rdi + P.Static], 1
        add     rbx, T_SIZE
.out:
        mov     [rdi + P.Body], rbx
        mov     rax, rdi
        ret

; ---------------------------------------------------------------------------
; as_type: RBX = the token after AS -> EAX = the type it names.
; ---------------------------------------------------------------------------
as_type:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     bad_syntax
        mov     rcx, [rbx + T.Val]
        mov     [ErrName], rcx
        movzx   edx, word [rbx + T.Kw]
        add     rbx, T_SIZE
        mov     eax, T_INT
        cmp     edx, K_INTEGER
        je      .out
        mov     eax, T_LNG
        cmp     edx, K_LONG
        je      .out
        mov     eax, T_SNG
        cmp     edx, K_SINGLE
        je      .out
        mov     eax, T_DBL
        cmp     edx, K_DOUBLE
        je      .out
        cmp     edx, K_STRING
        je      .string
        mov     eax, [rcx + N.Type]
        test    eax, eax
        jnz     .record
        cerr    'Type not defined: %'
.record:
        dec     eax
        shl     eax, 8
        add     eax, T_REC
.out:
        ret
.string:
        mov     eax, T_STR
        cmp     word [rbx + T.Kind], TK_OP + '*' * 256
        jne     .out
        add     rbx, T_SIZE
        cmp     byte [rbx + T.Kind], TK_INT
        je      .length
        ; A constant's name?
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     .bad
        xor     r9d, r9d
        call    token_find
        test    rax, rax
        jz      .bad
        cmp     byte [rax + S.Kind], SK_CONST
        jne     .bad
        cmp     dword [rax + S.Type], T_LNG
        ja      .bad
        mov     rax, [rax + S.Val]
        jmp     .check
.length:
        mov     rax, [rbx + T.Val]
.check:
        cmp     rax, 1
        jl      .bad
        cmp     rax, 32767
        jg      .bad
        add     rbx, T_SIZE
        shl     eax, 8
        add     eax, T_FIX
        ret
.bad:
        cerr    'A length from 1 to 32767 goes after STRING *'

; ---------------------------------------------------------------------------
; is_label: RBX = a name at the start of a line. Carry clear if it's a label.
; ---------------------------------------------------------------------------
is_label:
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + ':' * 256
        jne     .no
        cmp     byte [rbx + T.Sub], 0
        jne     .no
        cmp     word [rbx + T.Kw], 0
        je      .yes
        cmp     word [rbx + T.Kw], K_SOFT
        jb      .no
.yes:
        clc
        ret
.no:
        stc
        ret

; label_name: RBX = a label's token -> RAX = its name's record (a number has
; one too: its digits).
label_name:
        mov     rax, [rbx + T.Val]
        cmp     byte [rbx + T.Kind], TK_NAME
        je      .out
        push    rsi
        mov     rsi, [rbx + T.Pos]
        movzx   ecx, word [rbx + T.Len]
        call    name_find
        pop     rsi
.out:
        ret

; label_number: RBX = a number's token -> EAX = it
label_number:
        mov     rax, [rbx + T.Val]
        cmp     byte [rbx + T.Kind], TK_LNG
        jbe     .out
        cmp     byte [rbx + T.Kind], TK_DBL
        jne     .single
        cvttsd2si eax, [rbx + T.Val]
        ret
.single:
        cvttss2si eax, [rbx + T.Val]
.out:
        ret

; label_find: RAX = a name's record, RCX = a procedure (0: the module) ->
; RAX = the label, or 0.
label_find:
        mov     rax, [rax + N.Labels]
.next:
        test    rax, rax
        jz      .out
        cmp     [rax + L.Proc], rcx
        je      .out
        mov     rax, [rax + L.Next]
        jmp     .next
.out:
        ret

; label_ref: RBX = the label after GOTO and the like -> RAX = the label;
; past it.
label_ref:
        call    label_word
        mov     rcx, [CurProc]
label_in:
        call    label_find
        test    rax, rax
        jz      .undefined
        ret
.undefined:
        sub     rbx, T_SIZE
        cerr    'Label not defined: %'
; label_word: the same, but only its name's record.
label_word:
        movzx   eax, byte [rbx + T.Kind]
        cmp     eax, TK_NAME
        je      .name
        cmp     eax, TK_INT
        jb      .bad
        cmp     eax, TK_DBL
        ja      .bad
.name:
        call    label_name
        mov     [ErrName], rax
        add     rbx, T_SIZE
        ret
.bad:
        cerr    'Expected: a line number or label'

; label_cell: RAX = a label: the cell that says how far it is.
label_cell:
        mov     ecx, [rax + L.Code]
        test    ecx, ecx
        jz      .later
        dec     ecx
        mov     rax, r12
        sub     rax, [CodeBase]
        add     eax, 4
        sub     ecx, eax
        emit    ecx
        ret
.later:
        lea     rcx, [rax + L.Chain]
        ; (falls into chain_add)

; chain_add: RCX = a chain (a dword, 0 at first): a cell that's filled in later.
chain_add:
        mov     eax, [rcx]
        mov     [r12], eax
        mov     rax, r12
        sub     rax, [CodeBase]
        mov     [rcx], eax
        add     r12, 4
        ret

; chain_fix: EAX = a chain: all of them come here. (Changes RAX, RCX, RDX.)
chain_fix:
        mov     rdx, r12
        sub     rdx, [CodeBase]
.next:
        test    eax, eax
        jz      .out
        mov     ecx, eax
        add     rcx, [CodeBase]
        add     eax, 4
        neg     eax
        add     eax, edx                ; how far it is from there
        xchg    eax, [rcx]
        jmp     .next
.out:
        ret

; code_here: -> EAX = where we are, for jump_back.
code_here:
        mov     rax, r12
        sub     rax, [CodeBase]
        ret

; back_cell: EAX = a place from code_here: the cell for a jump back to it.
back_cell:
        mov     rcx, r12
        sub     rcx, [CodeBase]
        add     ecx, 4
        sub     eax, ecx
        emit    eax
        ret

; ---------------------------------------------------------------------------
; statement_begin, header_end, statement_end: each statement has a record of
; where its code is, so an error knows the line, and RESUME where to go on.
; For one with others inside it (IF, FOR...), RESUME NEXT goes on after the
; header.
; ---------------------------------------------------------------------------
ST.Start        = 0
ST.End          = 4
ST.Line         = 8
ST.Erl          = 12
ST_SIZE         = 16

statement_begin:
        cmp     byte [UsesEvents], 0
        je      .no_events
        cmp     qword [CurProc], 0
        jne     .no_events
        op      op_events
.no_events:
        mov     rdx, [StNext]
        call    code_here
        mov     [rdx + ST.Start], eax
        mov     dword [rdx + ST.End], 0
        mov     eax, [rbx + T.Line]
        mov     [rdx + ST.Line], eax
        mov     eax, [CurErl]
        mov     [rdx + ST.Erl], eax
        mov     [CurSt], rdx
        add     rdx, ST_SIZE
        mov     [StNext], rdx
        ret
statement_end:
header_end:
        mov     rdx, [CurSt]
        cmp     dword [rdx + ST.End], 0
        jne     .out
        call    code_here
        mov     [rdx + ST.End], eax
.out:
        ret

; ---------------------------------------------------------------------------
; block: statements, up to a word that ends a block (ELSE, NEXT, END IF...)
; or the end of the program. Whoever called it looks at which word it is.
; ---------------------------------------------------------------------------
block:
.next:
        movzx   eax, byte [rbx + T.Kind]
        cmp     eax, TK_EOL
        je      .skip
        jb      .out
        cmp     word [rbx + T.Kind], TK_OP + ':' * 256
        je      .skip
        cmp     byte [rbx + T.First], 0
        je      .statement
        cmp     eax, TK_NAME
        je      .name
        cmp     eax, TK_INT
        jb      .statement
        cmp     eax, TK_DBL
        ja      .statement
        call    label_number
        mov     [CurErl], eax
        call    label_here
        add     rbx, T_SIZE
        jmp     .next
.name:
        call    is_label
        jc      .statement
        call    label_here
        add     rbx, T_SIZE * 2
        jmp     .next
.skip:
        add     rbx, T_SIZE
        jmp     .next
.statement:
        call    ends_block
        jc      .out
        call    statement
        cmp     byte [PendingNext], 0
        jne     .out
        call    at_end
        jc      .next
        cerr    'Expected: end of statement'
.out:
        ret

; label_here: RBX = a label's token: it's here.
label_here:
        call    label_name
        mov     rcx, [CurProc]
        call    label_find
        test    rax, rax
        jz      .out
        mov     rcx, rax
        call    code_here
        inc     eax
        mov     [rcx + L.Code], eax
        mov     eax, [rcx + L.Chain]
        mov     dword [rcx + L.Chain], 0
        call    chain_fix
.out:
        ret

; ends_block: carry set if RBX is at a word that ends a block.
ends_block:
        movzx   eax, word [rbx + T.Kw]
        cmp     eax, K_END
        je      .end
        cmp     eax, K_ELSE
        je      .yes
        cmp     eax, K_ELSEIF
        je      .yes
        cmp     eax, K_NEXT
        je      .yes
        cmp     eax, K_LOOP
        je      .yes
        cmp     eax, K_WEND
        je      .yes
        cmp     eax, K_CASE
        je      .yes
.no:
        clc
        ret
.end:
        movzx   eax, word [rbx + T_SIZE + T.Kw]
        cmp     eax, K_IF
        je      .yes
        cmp     eax, K_SELECT
        je      .yes
        cmp     eax, K_SUB
        je      .yes
        cmp     eax, K_FUNCTION
        je      .yes
        cmp     eax, K_DEF
        jne     .no
.yes:
        stc
        ret

; at_end: carry set if RBX is at the end of a statement.
at_end:
        cmp     byte [rbx + T.Kind], TK_EOL
        jbe     .yes
        cmp     word [rbx + T.Kind], TK_OP + ':' * 256
        je      .yes
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     .no
        cmp     word [rbx + T.Kw], K_ELSE
        je      .yes
.no:
        clc
        ret
.yes:
        stc
        ret

; ---------------------------------------------------------------------------
; statement: one statement, at RBX.
; ---------------------------------------------------------------------------
statement:
        movzx   eax, byte [rbx + T.Kind]
        cmp     eax, TK_NAME
        je      .name
        cmp     eax, TK_DATA
        je      .skip
        cmp     eax, TK_META
        je      .meta
        jmp     bad_syntax
.meta:
        mov     al, [rbx + T.Sub]
        mov     [Dynamic], al
.skip:
        add     rbx, T_SIZE
        ret
.name:
        push    qword [CurSt]
        call    statement_begin
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        movzx   ecx, word [rbx + T.Kw]
        test    ecx, ecx
        jz      .plain
        mov     edx, [rax + N.Stmt]
        test    edx, edx
        jz      .not_first
        ; A soft keyword with = after it is a variable: SEEK = 3.
        cmp     ecx, K_SOFT
        jb      .routine
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + '=' * 256
        je      .plain
.routine:
        lea     rax, [SpxFile]
        add     rdx, rax
        add     rbx, T_SIZE
        call    rdx
        jmp     .done
.not_first:
        cmp     ecx, K_SOFT
        jb      bad_syntax
.plain:
        call    st_plain
.done:
        call    statement_end
        pop     qword [CurSt]
        ret
