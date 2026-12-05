; ===========================================================================
; SP-DOS - programs\basic\expr.asm
;
; Expressions: code that leaves one value on the machine's value stack.
;
;   expr            any expression -> EAX = its type
;   expr_num        one that must be a number
;   expr_str        one that must be a string
;   expr_dbl        a number, made DOUBLE
;   convert         change the value on the stack from one type to another
;   call_args       the arguments of a SUB or FUNCTION, and the call
;
; How tightly the operators hold, from loosest to tightest:
;   1 IMP  2 EQV  3 XOR  4 OR  5 AND  6 NOT  7 = <> < > <= >=
;   8 + -  9 MOD  10 \  11 * /  12 minus sign  13 ^
; ===========================================================================

expr_num:
        call    expr
        cmp     al, T_DBL
        ja      need_number
        ret

expr_str:
        call    expr
        cmp     al, T_STR
        jne     need_string
        ret

expr_dbl:
        call    expr
        mov     ecx, T_DBL
        jmp     convert

; expr_int: a number, made LONG.
expr_lng:
        call    expr
        mov     ecx, T_LNG
        jmp     convert

; to_index: EAX = the type of the value on the stack: make it a subscript.
to_index:
        mov     ecx, T_LNG
        jmp     convert

; ---------------------------------------------------------------------------
; convert: EAX = the type the value on the stack has, ECX = the one it needs.
; Returns EAX = the new one.
; ---------------------------------------------------------------------------
convert:
        cmp     cl, T_STR
        je      .string
        cmp     al, T_DBL
        ja      need_number
        cmp     al, cl
        je      .out
        lea     rdx, [ConvertOps]
        movzx   r8d, al
        lea     r8d, [r8d * 4 + r8d]
        movzx   r9d, cl
        add     r8d, r9d
        mov     edx, [rdx + r8 * 4]
        test    edx, edx
        jz      .out
        emit    edx
.out:
        mov     eax, ecx
        ret
.string:
        cmp     al, T_STR
        jne     need_string
        ret

; convert_under: the same for the value under the top one. Keeps EAX, ECX.
convert_under:
        cmp     al, cl
        je      .out
        lea     rdx, [ConvertUnderOps]
        movzx   r8d, al
        lea     r8d, [r8d * 4 + r8d]
        movzx   r9d, cl
        add     r8d, r9d
        mov     edx, [rdx + r8 * 4]
        test    edx, edx
        jz      .out
        emit    edx
.out:
        ret

; ---------------------------------------------------------------------------
; expr, expr_level: ECX = the loosest operator that may be in it.
; ---------------------------------------------------------------------------
expr:
        mov     ecx, 1
expr_level:
        push    rcx
        inc     dword [ExprDepth]
        cmp     dword [ExprDepth], 400
        ja      .too_deep
        cmp     byte [rbx + T.Kind], TK_NAME
        je      .not
        cmp     byte [rbx + T.Kind], TK_OP
        jne     .first
        mov     al, [rbx + T.Sub]
        cmp     al, '-'
        je      .minus
        cmp     al, '+'
        je      .plus
.first:
        call    primary
        jmp     .loop
.too_deep:
        cerr    'Expression too complex'
.not:
        cmp     word [rbx + T.Kw], K_NOT
        jne     .first
        add     rbx, T_SIZE
        mov     ecx, 6
        call    expr_level
        cmp     al, T_DBL
        ja      need_number
        cmp     al, T_LNG
        jbe     .not_op
        mov     ecx, T_LNG
        call    convert
.not_op:
        op      op_not
        jmp     .loop
.plus:
        add     rbx, T_SIZE
        mov     ecx, 12
        call    expr_level
        cmp     al, T_DBL
        ja      need_number
        jmp     .loop
.minus:
        add     rbx, T_SIZE
        mov     ecx, 12
        call    expr_level
        call    negate
.loop:
        ; EAX = the type so far. An operator that's tight enough?
        call    operator_level          ; ECX = its level, EDX = which
        cmp     ecx, [rsp]
        jb      .done
        push    rax                     ; the left one's type
        push    rdx
        add     rbx, T_SIZE
        cmp     edx, OPR_POW
        je      .power
        inc     ecx
        call    expr_level
        jmp     .combine
.power:
        ; a ^ -b is allowed, and means a ^ (-b)
        cmp     word [rbx + T.Kind], TK_OP + '-' * 256
        jne     .plain
        add     rbx, T_SIZE
        mov     ecx, 14
        call    expr_level
        call    negate
        jmp     .combine
.plain:
        mov     ecx, 14
        call    expr_level
.combine:
        mov     ecx, eax                ; ECX = the right one's type
        pop     rdx
        pop     rax
        call    combine
        jmp     .loop
.done:
        dec     dword [ExprDepth]
        pop     rcx
        ret

negate:
        cmp     al, T_DBL
        ja      need_number
        lea     rdx, [NegOps]
        movzx   ecx, al
        mov     edx, [rdx + rcx * 4]
        emit    edx
        ret

; ---------------------------------------------------------------------------
; operator_level: RBX = a token -> ECX = its level as an operator (0: it
; isn't one), EDX = which. Keeps EAX.
; ---------------------------------------------------------------------------
OPR_ADD         = 0
OPR_SUB         = 1
OPR_MUL         = 2
OPR_DIV         = 3
OPR_POW         = 4
OPR_IDIV        = 5
OPR_MOD         = 6
OPR_AND         = 7
OPR_OR          = 8
OPR_XOR         = 9
OPR_EQV         = 10
OPR_IMP         = 11
OPR_EQ          = 12                    ; the comparisons, in CmpOps's order
OPR_NE          = 13
OPR_LT          = 14
OPR_GT          = 15
OPR_LE          = 16
OPR_GE          = 17

operator_level:
        cmp     byte [rbx + T.Kind], TK_OP
        je      .symbol
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     .none
        movzx   r8d, word [rbx + T.Kw]
        cmp     r8d, K_AND
        mov     ecx, 5
        mov     edx, OPR_AND
        je      .out
        cmp     r8d, K_OR
        mov     ecx, 4
        mov     edx, OPR_OR
        je      .out
        cmp     r8d, K_XOR
        mov     ecx, 3
        mov     edx, OPR_XOR
        je      .out
        cmp     r8d, K_MOD
        mov     ecx, 9
        mov     edx, OPR_MOD
        je      .out
        cmp     r8d, K_EQV
        mov     ecx, 2
        mov     edx, OPR_EQV
        je      .out
        cmp     r8d, K_IMP
        mov     ecx, 1
        mov     edx, OPR_IMP
        je      .out
.none:
        xor     ecx, ecx
.out:
        ret
.symbol:
        mov     r8b, [rbx + T.Sub]
        lea     r9, [OperatorTab]
.look:
        movzx   ecx, byte [r9 + 1]
        cmp     byte [r9], 0
        je      .none
        movzx   edx, byte [r9 + 2]
        cmp     [r9], r8b
        je      .out
        add     r9, 3
        jmp     .look
OperatorTab     db      '+', 8, OPR_ADD, '-', 8, OPR_SUB
                db      '*', 11, OPR_MUL, '/', 11, OPR_DIV, '\', 10, OPR_IDIV
                db      '^', 13, OPR_POW
                db      '=', 7, OPR_EQ, OP_NE, 7, OPR_NE, '<', 7, OPR_LT
                db      '>', 7, OPR_GT, OP_LE, 7, OPR_LE, OP_GE, 7, OPR_GE
                db      0, 0, 0

; ---------------------------------------------------------------------------
; combine: EAX = the left value's type, ECX = the right one's, EDX = OPR_...:
; code for it -> EAX = the result's type.
; ---------------------------------------------------------------------------
combine:
        movzx   eax, al
        movzx   ecx, cl
        cmp     eax, T_REC
        je      .record
        cmp     ecx, T_REC
        je      .record
        cmp     eax, T_STR
        je      .string
        cmp     ecx, T_STR
        je      .mixed
        cmp     edx, OPR_EQ
        jae     .compare
        cmp     edx, OPR_IDIV
        jae     .whole
        ; + - * / ^: the wider of the two types; for / and ^ at least SINGLE
        mov     r10d, eax
        cmp     ecx, eax
        cmova   r10d, ecx
        cmp     edx, OPR_DIV
        jb      .typed
        cmp     r10d, T_SNG
        jae     .typed
        mov     r10d, T_SNG
.typed:
        call    .both
        lea     r8, [ArithOps]
        lea     edx, [edx * 4 + edx]
        add     edx, r10d
        mov     edx, [r8 + rdx * 4]
        emit    edx
        mov     eax, r10d
        ret
.both:
        ; both of them to the type R10D
        push    rdx
        push    rcx
        mov     ecx, r10d
        call    convert_under
        pop     rax
        mov     ecx, r10d
        call    convert
        pop     rdx
        ret
.whole:
        ; \ MOD AND OR XOR EQV IMP: INTEGER if both are, otherwise LONG
        mov     r10d, T_INT
        cmp     eax, T_INT
        jne     .long
        cmp     ecx, T_INT
        je      .whole_typed
.long:
        mov     r10d, T_LNG
.whole_typed:
        call    .both
        lea     r8, [ArithOps]
        lea     edx, [edx * 4 + edx]
        add     edx, r10d
        mov     edx, [r8 + rdx * 4]
        emit    edx
        mov     eax, r10d
        ret
.compare:
        mov     r10d, eax
        cmp     ecx, eax
        cmova   r10d, ecx
        cmp     r10d, T_LNG
        ja      .compare_typed
        mov     r10d, T_LNG             ; (the two whole types look the same)
.compare_typed:
        call    .both
        sub     r10d, T_LNG
.compare_op:
        sub     edx, OPR_EQ
        shl     edx, 2
        add     edx, r10d
        lea     r8, [CompareOps]
        mov     edx, [r8 + rdx * 4]
        emit    edx
        mov     eax, T_INT
        ret
.string:
        cmp     ecx, T_STR
        jne     .mixed
        mov     r10d, 3
        cmp     edx, OPR_EQ
        jae     .compare_op
        test    edx, edx
        jnz     .numbers
        op      op_concat
        mov     eax, T_STR
        ret
.mixed:
        cerr    "Type mismatch: a string and a number don't go together"
.numbers:
        cerr    'Type mismatch: that needs numbers'
.record:
        cerr    "Type mismatch: a whole TYPE variable can't be in an expression"

; ---------------------------------------------------------------------------
; primary: a number, a string, something in parentheses, a variable, an
; element, a function.
; ---------------------------------------------------------------------------
primary:
        movzx   eax, byte [rbx + T.Kind]
        cmp     eax, TK_NAME
        je      .name
        cmp     eax, TK_OP
        je      .op
        cmp     eax, TK_STR
        je      .string
        ja      bad_expression
        cmp     eax, TK_INT
        jb      bad_expression
        mov     rdx, [rbx + T.Val]
        add     rbx, T_SIZE
        cmp     eax, TK_DBL
        je      .double
        cmp     eax, TK_SNG
        je      .single
        op      op_lit
        emit    edx
        sub     eax, 2
        ret
.single:
        op      op_lit_sng
        emit    edx
        sub     eax, 2
        ret
.double:
        op      op_lit64
        mov     [r12], rdx
        add     r12, 8
        sub     eax, 2
        ret
.string:
        mov     rdx, [rbx + T.Val]
        add     rbx, T_SIZE
.string_lit:
        op      op_lit_str
        mov     [r12], rdx
        add     r12, 8
        mov     eax, T_STR
        ret
.op:
        cmp     byte [rbx + T.Sub], '('
        jne     bad_expression
        add     rbx, T_SIZE
        call    expr
        push    rax
        call    need_close
        pop     rax
        ret
.name:
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        movzx   edx, byte [rbx + T.Sub]
        ; a built-in function?
        mov     rcx, [rax + N.FnS]
        cmp     edx, T_STR
        je      .builtin
        mov     rcx, [rax + N.Fn]
        test    edx, edx
        jnz     .not_builtin
.builtin:
        test    rcx, rcx
        jnz     builtin
.not_builtin:
        cmp     word [rbx + T.Kw], 0
        je      .user
        cmp     word [rbx + T.Kw], K_SOFT
        jb      bad_expression
.user:
        ; a FUNCTION or a DEF FN?
        mov     rcx, [rax + N.Proc]
        test    rcx, rcx
        jz      .variable
        cmp     byte [rcx + P.Kind], PK_SUB
        jne     .function
.variable:
        ; FNX(...) that isn't defined?
        cmp     word [rax + N.Text], 'FN'
        jne     .not_fn
        cmp     dword [rax + N.Len], 2
        jbe     .not_fn
        call    dotted_find
        test    rax, rax
        jnz     .not_fn
        xor     r9d, r9d
        call    token_find
        test    rax, rax
        jnz     .not_fn
        cerr    'Function not defined: %'
.not_fn:
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + '(' * 256
        je      .load
        ; a constant?
        xor     r9d, r9d
        call    token_find
        test    rax, rax
        jz      .load
        cmp     byte [rax + S.Kind], SK_CONST
        je      .const
.load:
        cmp     byte [ConstOnly], 0
        jne     .not_const
        call    lvalue
        jmp     lv_load
.not_const:
        cerr    'Invalid constant: % has no fixed value'
.const:
        add     rbx, T_SIZE
        mov     rdx, [rax + S.Val]
        mov     eax, [rax + S.Type]
        cmp     eax, T_STR
        je      .string_lit
        cmp     eax, T_DBL
        je      .const_double
        cmp     eax, T_SNG
        je      .const_single
        op      op_lit
        emit    edx
        ret
.const_single:
        op      op_lit_sng
        emit    edx
        ret
.const_double:
        op      op_lit64
        mov     [r12], rdx
        add     r12, 8
        ret
.function:
        cmp     byte [ConstOnly], 0
        jne     .not_const
        cmp     byte [rcx + P.Kind], PK_DEF
        jne     .call
        mov     rax, [CurProc]
        test    rax, rax
        jz      .call
        cmp     byte [rax + P.Kind], PK_DEF
        je      .call
        cerr    'DEF FN functions can only be used in module-level code'
.call:
        add     rbx, T_SIZE
        push    rcx
        xor     eax, eax
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        jne     .call_args
        mov     eax, 1
        add     rbx, T_SIZE
        cmp     word [rbx + T.Kind], TK_OP + ')' * 256
        jne     .call_args
        add     rbx, T_SIZE
        xor     eax, eax
.call_args:
        call    call_args
        pop     rcx
        mov     eax, [rcx + P.Ret]
        ret

bad_expression:
        cerr    'Expected: expression'

; ---------------------------------------------------------------------------
; need_comma, need_open, need_close, need_equal: that token, or an error.
; accept_comma: carry clear, and past it, if it's a comma.
; ---------------------------------------------------------------------------
need_comma:
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        jne     .no
        add     rbx, T_SIZE
        ret
.no:
        cerr    'Expected: ,'
need_open:
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        jne     .no
        add     rbx, T_SIZE
        ret
.no:
        cerr    'Expected: ('
need_close:
        cmp     word [rbx + T.Kind], TK_OP + ')' * 256
        jne     .no
        add     rbx, T_SIZE
        ret
.no:
        cerr    'Expected: )'
need_equal:
        cmp     word [rbx + T.Kind], TK_OP + '=' * 256
        jne     .no
        add     rbx, T_SIZE
        ret
.no:
        cerr    'Expected: ='
accept_comma:
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        jne     .no
        add     rbx, T_SIZE
        clc
        ret
.no:
        stc
        ret

; accept_number_sign: past a # if there is one (#1).
accept_hash:
        cmp     word [rbx + T.Kind], TK_OP + '#' * 256
        jne     .no
        add     rbx, T_SIZE
.no:
        ret

; ---------------------------------------------------------------------------
; call_args: RCX = a procedure, EAX = 0 if it's given no arguments, 1 if they
; end with a ")", 2 if they don't (a SUB without CALL). Puts their addresses on
; the stack, and calls it. An argument that's a variable of the parameter's
; own type is passed itself, so the SUB can change it; for anything else its
; value goes into a variable nobody sees.
; ---------------------------------------------------------------------------
call_args:
        push    rcx
        push    rax
        mov     edx, [rcx + P.NParams]
        test    eax, eax
        jnz     .some
        test    edx, edx
        jnz     .count
        jmp     .call
.some:
        test    edx, edx
        jz      .count
        mov     rsi, [rcx + P.Params]
.arg:
        push    rdx
        push    rsi
        cmp     byte [rsi + PM.Array], 0
        jne     .array
        mov     rax, [rsp + 24]         ; a DEF FN only gets values
        cmp     byte [rax + P.Kind], PK_DEF
        je      .value
        call    is_variable
        jc      .value
        ; A variable: is it the parameter's type?
        push    r12
        push    rbx
        call    lvalue
        pop     r8                      ; (the token, in case it isn't)
        pop     r9
        mov     rsi, [rsp]
        cmp     eax, [rsi + PM.Type]
        jne     .other_type
        call    lv_addr
        jmp     .next
.other_type:
        cmp     byte [rsi + PM.Type], T_REC
        je      .mismatch
        cmp     al, T_REC
        je      .mismatch
        mov     rbx, r8
        mov     r12, r9
.value:
        mov     rsi, [rsp]
        cmp     byte [rsi + PM.Type], T_REC
        je      .mismatch
        call    expr
        mov     rsi, [rsp]
        mov     ecx, [rsi + PM.Type]
        call    convert
        mov     edx, eax
        call    temp_new
        push    rax
        movzx   edx, byte [rax + S.Class]
        mov     ecx, [rax + S.Off]
        mov     eax, [rax + S.Type]
        call    lv_store
        pop     rax
        movzx   edx, byte [rax + S.Class]
        mov     ecx, [rax + S.Off]
        call    lv_addr
        jmp     .next
.array:
        ; A whole array: A()
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     .mismatch
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        mov     r9d, SK_ARRAY
        call    token_find
        test    rax, rax
        jnz     .array_found
        cerr    'Array not defined: %'
.array_found:
        add     rbx, T_SIZE
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        jne     .array_type
        add     rbx, T_SIZE
        call    need_close
.array_type:
        mov     rsi, [rsp]
        mov     ecx, [rax + S.Type]
        cmp     ecx, [rsi + PM.Type]
        jne     .mismatch
        call    array_addr
.next:
        pop     rsi
        pop     rdx
        add     rsi, PM_SIZE
        dec     edx
        jz      .end
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        jne     .count
        add     rbx, T_SIZE
        jmp     .arg
.end:
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        je      .count
.call:
        pop     rax
        pop     rcx
        cmp     eax, 1
        jne     .no_close
        push    rcx
        call    need_close
        pop     rcx
.no_close:
        op      op_call
        mov     [r12], rcx
        add     r12, 8
        ret
.mismatch:
        cerr    'Parameter type mismatch'
.count:
        cerr    'Argument-count mismatch'

; ---------------------------------------------------------------------------
; is_variable: is the argument at RBX just a variable, an element or a part
; of a TYPE, with nothing else? Carry set if not. (Changes RAX, RCX, RDX, R8.)
; ---------------------------------------------------------------------------
is_variable:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     .no
        mov     rax, [rbx + T.Val]
        cmp     word [rbx + T.Kw], 0
        je      .word
        cmp     word [rbx + T.Kw], K_SOFT
        jb      .no
.word:
        cmp     byte [rbx + T.Sub], T_STR
        je      .dollar
        cmp     byte [rbx + T.Sub], 0
        jne     .user
        cmp     qword [rax + N.Fn], 0
        jne     .no
        jmp     .user
.dollar:
        cmp     qword [rax + N.FnS], 0
        jne     .no
.user:
        mov     rcx, [rax + N.Proc]
        test    rcx, rcx
        jz      .name
        cmp     byte [rcx + P.Kind], PK_SUB
        jne     .no
.name:
        lea     rax, [rbx + T_SIZE]
        cmp     word [rax + T.Kind], TK_OP + '(' * 256
        jne     .const
        call    count_args
        test    ecx, ecx
        jz      .no
        cmp     word [rax + T.Kind], TK_OP + '.' * 256
        jne     .end
        add     rax, T_SIZE * 2
        jmp     .end
.const:
        push    rax
        xor     r9d, r9d
        call    token_find
        mov     rcx, rax
        pop     rax
        test    rcx, rcx
        jz      .end
        cmp     byte [rcx + S.Kind], SK_CONST
        je      .no
.end:
        ; What's after it has to be the end of the argument.
        mov     cl, [rax + T.Kind]
        cmp     cl, TK_EOL
        jbe     .yes
        cmp     cl, TK_NAME
        je      .else
        cmp     cl, TK_OP
        jne     .no
        mov     cl, [rax + T.Sub]
        cmp     cl, ','
        je      .yes
        cmp     cl, ')'
        je      .yes
        cmp     cl, ':'
        je      .yes
        jmp     .no
.else:
        cmp     word [rax + T.Kw], K_ELSE
        jne     .no
.yes:
        clc
        ret
.no:
        stc
        ret

; ---------------------------------------------------------------------------
; builtin: RCX = a built-in function's record, RBX = its name's token.
; ---------------------------------------------------------------------------
FN.Dollar       = 0                     ; its name ends with $
FN.Ret          = 1                     ; the type it returns
FN.Kind         = 2                     ; 0: an operation; 1: a routine below
FN.Min          = 3                     ; how few arguments
FN.Max          = 4                     ; how many
FN.Op           = 5                     ; dword
FN.Sig          = 9                     ; a letter for each argument
FN_SIZE         = 13

builtin:
        cmp     byte [ConstOnly], 0
        jne     primary.not_const
        add     rbx, T_SIZE
        cmp     byte [rcx + FN.Kind], 0
        jne     .special
        push    rcx
        xor     edx, edx                ; EDX = arguments so far
        cmp     byte [rcx + FN.Max], 0
        je      .end
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        jne     .rest
        add     rbx, T_SIZE
.arg:
        mov     rcx, [rsp]
        cmp     dl, [rcx + FN.Max]
        jae     .too_many
        push    rdx
        movzx   eax, byte [rcx + rdx + FN.Sig]
        push    rax
        call    accept_hash
        call    expr
        pop     rdx
        call    .as_letter
        pop     rdx
        inc     edx
        call    accept_comma
        jnc     .arg
        push    rdx
        call    need_close
        pop     rdx
.rest:
        ; The ones left out: NaN says so.
        mov     rcx, [rsp]
        cmp     dl, [rcx + FN.Min]
        jb      .too_many
.missing:
        cmp     dl, [rcx + FN.Max]
        jae     .end
        op      op_missing
        inc     edx
        jmp     .missing
.end:
        pop     rcx
        mov     eax, [rcx + FN.Op]
        emit    eax
        movzx   eax, byte [rcx + FN.Ret]
        ret
.too_many:
        cerr    'Argument-count mismatch: %'
.special:
        mov     eax, [rcx + FN.Op]
        lea     rdx, [SpxFile]
        add     rax, rdx
        jmp     rax
; .as_letter: EAX = the value's type, DL = the letter for what it must be.
.as_letter:
        mov     ecx, T_STR
        cmp     dl, 'S'
        je      convert
        mov     ecx, T_DBL
        cmp     dl, 'D'
        je      convert
        mov     ecx, T_INT
        cmp     dl, 'I'
        je      convert
        mov     ecx, T_LNG
        cmp     dl, 'L'
        je      convert
        mov     ecx, T_SNG
        jmp     convert

; one_arg: ( expression ) -> EAX = its type
one_arg:
        call    need_open
        call    expr
        push    rax
        call    need_close
        pop     rax
        ret

; --- The functions that need more than that ---
fn_len:
        call    one_arg
        cmp     al, T_STR
        jne     .size
        op      op_len
        mov     eax, T_LNG
        ret
.size:
        call    type_size
        op      op_drop_lit
        emit    eax
        mov     eax, T_LNG
        ret

fn_string:
        call    need_open
        call    expr_dbl
        call    need_comma
        call    expr
        cmp     al, T_STR
        je      .string
        mov     ecx, T_DBL
        call    convert
        op      op_string_n
        jmp     .end
.string:
        op      op_string_s
.end:
        call    need_close
        mov     eax, T_STR
        ret

fn_instr:
        call    need_open
        call    expr
        cmp     al, T_STR
        je      .two
        mov     ecx, T_DBL
        call    convert
        call    need_comma
        call    expr_str
        call    need_comma
        call    expr_str
        call    need_close
        op      op_instr3
        mov     eax, T_INT
        ret
.two:
        call    need_comma
        call    expr_str
        call    need_close
        op      op_instr2
        mov     eax, T_INT
        ret

fn_str:
        call    one_arg
        cmp     al, T_DBL
        ja      need_number
        mov     edx, eax
        op      op_str
        emit    edx
        mov     eax, T_STR
        ret

fn_int:
        call    one_arg
        cmp     al, T_DBL
        ja      need_number
        cmp     al, T_SNG
        jb      .out
        je      .single
        op      op_int_dbl
.out:
        ret
.single:
        op      op_int_sng
        ret

fn_fix:
        call    one_arg
        cmp     al, T_DBL
        ja      need_number
        cmp     al, T_SNG
        jb      .out
        je      .single
        op      op_fix_dbl
.out:
        ret
.single:
        op      op_fix_sng
        ret

fn_abs:
        call    one_arg
        cmp     al, T_DBL
        ja      need_number
        lea     rdx, [AbsOps]
        movzx   ecx, al
        mov     edx, [rdx + rcx * 4]
        emit    edx
        ret

; SQR, SIN and the rest: DOUBLE if that's what they get, otherwise SINGLE.
macro math_fn name, routine
{
name:
        lea     rax, [routine]
        jmp     math_one
}
        math_fn fn_sqr, m_sqr
        math_fn fn_sin, m_sin
        math_fn fn_cos, m_cos
        math_fn fn_tan, m_tan
        math_fn fn_atn, m_atn
        math_fn fn_log, m_log
        math_fn fn_exp, m_exp
math_one:
        push    rax
        call    one_arg
        pop     rdx
        lea     rcx, [SpxFile]
        sub     rdx, rcx
        cmp     al, T_DBL
        je      .double
        push    rdx
        mov     ecx, T_SNG
        call    convert
        pop     rdx
        op      op_math_sng
        emit    edx
        mov     eax, T_SNG
        ret
.double:
        op      op_math_dbl
        emit    edx
        ret

fn_cint:
        mov     ecx, T_INT
        jmp     fn_convert
fn_clng:
        mov     ecx, T_LNG
        jmp     fn_convert
fn_csng:
        mov     ecx, T_SNG
        jmp     fn_convert
fn_cdbl:
        mov     ecx, T_DBL
fn_convert:
        push    rcx
        call    one_arg
        pop     rcx
        jmp     convert

fn_rnd:
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        je      .arg
        op      op_rnd
        mov     eax, T_SNG
        ret
.arg:
        call    one_arg
        mov     ecx, T_SNG
        call    convert
        op      op_rnd1
        mov     eax, T_SNG
        ret

fn_fre:
        call    one_arg
        op      op_fre
        mov     edx, eax
        emit    edx
        mov     eax, T_LNG
        ret

fn_lbound:
        lea     rax, [op_lbound]
        jmp     fn_bound
fn_ubound:
        lea     rax, [op_ubound]
fn_bound:
        lea     rcx, [SpxFile]
        sub     rax, rcx
        push    rax
        call    need_open
        call    array_name              ; its address on the stack
        call    accept_comma
        jc      .one
        call    expr_lng
        jmp     .end
.one:
        op      op_lit
        emit    1
.end:
        call    need_close
        pop     rdx
        emit    edx
        mov     eax, T_LNG
        ret

; array_name: the name of an array that's there, with or without (): code for
; the address of its slot -> RAX = the array.
array_name:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     need_variable
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        mov     r9d, SK_ARRAY
        call    token_find
        test    rax, rax
        jnz     .found
        cerr    'Array not defined: %'
.found:
        add     rbx, T_SIZE
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        jne     .addr
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + ')' * 256
        jne     .addr
        add     rbx, T_SIZE * 2
.addr:
        call    array_addr
        ret

fn_point:
        call    need_open
        call    expr_dbl
        call    accept_comma
        jc      .one
        call    expr_dbl
        call    need_close
        op      op_point
        mov     eax, T_INT
        ret
.one:
        call    need_close
        op      op_point_fn
        mov     eax, T_SNG
        ret

fn_varseg:
        mov     eax, op_varseg - SpxFile
        jmp     fn_var
fn_varptr:
        mov     eax, op_varptr - SpxFile
fn_var:
        push    rax
        call    need_open
        call    element_addr
        call    need_close
        pop     rax
        emit    eax
        mov     eax, T_LNG
        ret

; element_addr: an array with or without subscripts: code that puts the
; address of its slot on the stack, and then that of the element (or of the
; first one) -> EAX = the elements' type.
element_addr:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     need_variable
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + '(' * 256
        jne     .whole
        cmp     word [rbx + T_SIZE * 2 + T.Kind], TK_OP + ')' * 256
        je      .whole
        call    array_find
        push    qword [rax + S.Type]
        call    array_addr
        call    lvalue
        call    lv_addr
        pop     rax
        mov     eax, eax
        cmp     al, T_DBL
        ja      .numbers
        ret
.whole:
        call    array_name
        push    qword [rax + S.Type]
        op      op_first
        pop     rax
        mov     eax, eax
        cmp     al, T_DBL
        ja      .numbers
        ret
.numbers:
        cerr    'Type mismatch: % has to be an array of numbers'

fn_unsupported:
        cerr    "% isn't in SP Basic"
