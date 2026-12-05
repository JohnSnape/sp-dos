; ===========================================================================
; SP-DOS - programs\basic\stmt.asm
;
; The statements. Each routine here comes after its word: RBX is at the next
; token. It makes the code and leaves RBX at the end of the statement.
; (The ones for graphics and files are in stmt2.asm.)
; ===========================================================================

; --- A statement that starts with no keyword: X = 5, or a SUB's name -------
st_plain:
        cmp     byte [rbx + T.Sub], 0
        jne     st_let
        mov     rax, [rbx + T.Val]
        mov     rcx, [rax + N.Proc]
        test    rcx, rcx
        jz      .timer
        cmp     byte [rcx + P.Kind], PK_SUB
        jne     st_let
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + '=' * 256
        je      st_let
        add     rbx, T_SIZE
        push    rcx
        call    at_end
        mov     eax, 2
        jnc     .args
        xor     eax, eax
.args:
        pop     rcx
        jmp     call_args
.timer:
        ; FONT, FONT "file", FONT 65, "..."
        cmp     dword [rax + N.Text], 'FONT'
        jne     .events
        cmp     byte [rax + N.Text + 4], 0
        jne     .events
        cmp     byte [rbx + T_SIZE + T.Kind], TK_OP
        jne     .font
        cmp     byte [rbx + T_SIZE + T.Sub], '-'
        je      .font
        cmp     byte [rbx + T_SIZE + T.Sub], ':'
        jne     .events                 ; (FONT = 5, FONT(3) = 5, FONT.X = 5)
.font:
        add     rbx, T_SIZE
        jmp     st_font
.events:
        ; TIMER ON, TIMER OFF, TIMER STOP
        cmp     qword [rax + N.Fn], 0
        je      st_let
        cmp     dword [rax + N.Text], 'TIME'
        jne     st_let
        add     rbx, T_SIZE
        call    event_state
        push    rax
        op      op_timer_state
        pop     rax
        emit    eax
        ret

; event_state: ON, OFF or STOP -> EAX = 1, 0 or 2
event_state:
        movzx   eax, word [rbx + T.Kw]
        add     rbx, T_SIZE
        mov     ecx, eax
        mov     eax, 1
        cmp     ecx, K_ON
        je      .out
        xor     eax, eax
        cmp     ecx, K_OFF
        je      .out
        mov     eax, 2
        cmp     ecx, K_STOP
        je      .out
        sub     rbx, T_SIZE
        cerr    'Expected: ON, OFF or STOP'
.out:
        ret

; --- LET and assignments ---------------------------------------------------
st_let:
        ; Is it the value of the function we're in?
        mov     rcx, [CurProc]
        test    rcx, rcx
        jz      .variable
        cmp     byte [rcx + P.Kind], PK_SUB
        je      .variable
        mov     rax, [rbx + T.Val]
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     need_variable
        cmp     rax, [rcx + P.Name]
        jne     .variable
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + '=' * 256
        jne     .variable
        add     rbx, T_SIZE * 2
        call    expr
        mov     rcx, [CurProc]
        mov     ecx, [rcx + P.Ret]
        call    convert
        mov     rcx, [CurProc]
        mov     ecx, [rcx + P.RetOff]
        mov     edx, SC_LOCAL
        jmp     lv_store
.variable:
        call    lvalue
        call    lv_before
        push    rax
        push    rcx
        push    rdx
        call    need_equal
        call    expr
        mov     r8d, eax
        pop     rdx
        pop     rcx
        pop     rax
        jmp     lv_assign

; --- CALL name(arguments) --------------------------------------------------
st_call:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     bad_syntax
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        mov     rcx, [rax + N.Proc]
        test    rcx, rcx
        jnz     .found
.missing:
        cerr    'Subprogram not defined: %'
.found:
        cmp     byte [rcx + P.Kind], PK_SUB
        jne     .missing
        add     rbx, T_SIZE
        xor     eax, eax
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        jne     call_args
        add     rbx, T_SIZE
        mov     eax, 1
        cmp     word [rbx + T.Kind], TK_OP + ')' * 256
        jne     call_args
        add     rbx, T_SIZE
        xor     eax, eax
        jmp     call_args

; ---------------------------------------------------------------------------
; jump_if: EAX = the type of the value on the stack, ECX = 1 to jump if it's
; true, 0 if it's false, RDX = the chain the jump goes in.
; ---------------------------------------------------------------------------
jump_if:
        cmp     al, T_DBL
        ja      need_number
        lea     r8, [JumpOps]
        movzx   eax, al
        lea     eax, [eax * 2 + ecx]
        mov     eax, [r8 + rax * 4]
        emit    eax
        mov     rcx, rdx
        jmp     chain_add

; jump_always: RCX = a chain
jump_always:
        op      op_jmp
        jmp     chain_add

; condition: an expression, and a jump into the chain RDX if it's false.
condition:
        push    rdx
        call    expr
        pop     rdx
        xor     ecx, ecx
        jmp     jump_if

; --- IF --------------------------------------------------------------------
st_if:
        push    0                       ; [rsp + 8] = to the end
        push    0                       ; [rsp] = to the next part
        mov     rdx, rsp
        call    condition
        call    header_end
        cmp     word [rbx + T.Kw], K_GOTO
        je      .goto
        cmp     word [rbx + T.Kw], K_THEN
        je      .then
        cerr    'Expected: THEN'
.goto:
        add     rbx, T_SIZE
        call    st_goto
        jmp     .line_else
.then:
        add     rbx, T_SIZE
        cmp     byte [rbx + T.Kind], TK_EOL
        je      .block
        ; All on one line.
        call    if_tail
.line_else:
        cmp     word [rbx + T.Kw], K_ELSE
        jne     .line_end
        add     rbx, T_SIZE
        lea     rcx, [rsp + 8]
        call    jump_always
        mov     eax, [rsp]
        mov     dword [rsp], 0
        call    chain_fix
        call    if_tail
.line_end:
        mov     eax, [rsp]
        call    chain_fix
        mov     eax, [rsp + 8]
        call    chain_fix
        add     rsp, 16
        ret
.block:
        call    block
        movzx   eax, word [rbx + T.Kw]
        cmp     eax, K_ELSEIF
        je      .elseif
        cmp     eax, K_ELSE
        je      .else
        cmp     eax, K_END
        jne     .no_end
        cmp     word [rbx + T_SIZE + T.Kw], K_IF
        je      .end
.no_end:
        cmp     byte [rbx + T.Kind], TK_EOF
        jne     bad_end
        cerr    'Block IF without END IF'
.elseif:
        lea     rcx, [rsp + 8]
        call    jump_always
        mov     eax, [rsp]
        mov     dword [rsp], 0
        call    chain_fix
        call    statement_begin         ; (its condition is a statement of its own)
        add     rbx, T_SIZE
        mov     rdx, rsp
        call    condition
        call    header_end
        cmp     word [rbx + T.Kw], K_THEN
        jne     .no_then
        add     rbx, T_SIZE
        jmp     .block
.no_then:
        cerr    'Expected: THEN'
.else:
        add     rbx, T_SIZE
        lea     rcx, [rsp + 8]
        call    jump_always
        mov     eax, [rsp]
        mov     dword [rsp], 0
        call    chain_fix
        jmp     .block
.end:
        add     rbx, T_SIZE * 2
        jmp     .line_end

; if_tail: the statements after THEN or ELSE on one line.
if_tail:
        movzx   eax, byte [rbx + T.Kind]
        cmp     eax, TK_INT
        jb      .next
        cmp     eax, TK_DBL
        jbe     st_goto                 ; just a line number
.next:
        cmp     byte [rbx + T.Kind], TK_EOL
        jbe     .out
        cmp     word [rbx + T.Kw], K_ELSE
        je      .out
        cmp     word [rbx + T.Kind], TK_OP + ':' * 256
        jne     .statement
        add     rbx, T_SIZE
        jmp     .next
.statement:
        call    ends_block
        jc      bad_end
        call    statement
        call    at_end
        jc      .next
        cerr    'Expected: end of statement'
.out:
        ret

; ---------------------------------------------------------------------------
; Loops keep a small record on the stack, so EXIT can find them:
;   +0 the one around it   +8 'F' or 'D'   +16 the chain to its end
; ---------------------------------------------------------------------------
LP.Prev         = 0
LP.Kind         = 8
LP.Exit         = 16
LP_SIZE         = 24

macro loop_open kind
{
        push    0
        push    kind
        push    qword [LoopTop]
        mov     [LoopTop], rsp
}
macro loop_close
{
        mov     rax, [rsp + LP.Prev]
        mov     [LoopTop], rax
        mov     eax, [rsp + LP.Exit]
        call    chain_fix
        add     rsp, LP_SIZE
}

; --- FOR -------------------------------------------------------------------
st_for:
        call    lvalue
        cmp     edx, LV_STACK
        je      .not_simple
        cmp     al, T_DBL
        jbe     .simple
.not_simple:
        cerr    'Type mismatch: FOR needs a numeric variable'
.simple:
        push    qword [rbx - T_SIZE + T.Val]    ; [rsp + 24] = its name
        push    rcx                             ; [rsp + 16] = its place
        push    rdx                             ; [rsp + 8]
        push    rax                             ; [rsp] = its type
        call    need_equal
        call    expr
        mov     r8d, eax
        mov     rax, [rsp]
        mov     rdx, [rsp + 8]
        mov     rcx, [rsp + 16]
        call    lv_assign
        cmp     word [rbx + T.Kw], K_TO
        je      .to
        cerr    'Expected: TO'
.to:
        add     rbx, T_SIZE
        call    expr
        mov     ecx, [rsp]
        call    .hidden                 ; the last value
        push    rax                     ; (now everything is 8 further)
        cmp     word [rbx + T.Kw], K_STEP
        je      .step
        mov     eax, T_INT
        op      op_lit
        emit    1
        jmp     .have_step
.step:
        add     rbx, T_SIZE
        call    expr
.have_step:
        mov     ecx, [rsp + 8]
        call    .hidden
        push    rax
        call    header_end
        ; Stack: step, limit, type, class, offset, name.
        loop_open 'F'
        mov     eax, [rsp + LP_SIZE + 16]
        mov     edx, [rsp + LP_SIZE + 24]
        mov     ecx, [rsp + LP_SIZE + 32]
        call    lv_addr
        lea     rcx, [ForTestOps]
        mov     eax, [rcx + rax * 4]
        emit    eax
        call    .cells
        lea     rcx, [rsp + LP.Exit]
        call    chain_add
        call    code_here
        push    rax                     ; where the body starts
        call    block
        cmp     byte [PendingNext], 0
        jne     .pending
        cmp     word [rbx + T.Kw], K_NEXT
        je      .next
        cmp     byte [rbx + T.Kind], TK_EOF
        jne     bad_end
        cerr    'FOR without NEXT'
.pending:
        mov     byte [PendingNext], 0
        jmp     .name
.next:
        add     rbx, T_SIZE
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     .close
        cmp     word [rbx + T.Kw], K_ELSE
        je      .close
.name:
        mov     rax, [rbx + T.Val]
        cmp     rax, [rsp + 8 + LP_SIZE + 40]
        je      .same
        mov     [ErrName], rax
        cerr    'NEXT without FOR: NEXT % belongs to another loop'
.same:
        add     rbx, T_SIZE
.close:
        sub     rbx, T_SIZE
        call    statement_begin
        add     rbx, T_SIZE
        mov     eax, [rsp + 8 + LP_SIZE + 16]
        mov     edx, [rsp + 8 + LP_SIZE + 24]
        mov     ecx, [rsp + 8 + LP_SIZE + 32]
        call    lv_addr
        lea     rcx, [ForNextOps]
        mov     eax, [rcx + rax * 4]
        emit    eax
        pop     r8
        call    .cells
        mov     eax, r8d
        call    back_cell
        call    header_end
        loop_close
        add     rsp, 48
        call    accept_comma
        jc      .out
        mov     byte [PendingNext], 1
.out:
        ret
; .hidden: EAX = the type of the value on the stack, ECX = the loop's type:
; put it in a variable without a name -> EAX = its place.
.hidden:
        push    rcx
        call    convert
        pop     rdx
        call    temp_new
        mov     ecx, [rax + S.Off]
        movzx   edx, byte [rax + S.Class]
        mov     eax, [rax + S.Type]
        push    rcx
        call    lv_store
        pop     rax
        ret
; .cells: where the limit and the step are. (One call deeper.)
.cells:
        mov     eax, [rsp + 8 + LP_SIZE + 8]
        emit    eax
        mov     eax, [rsp + 8 + LP_SIZE]
        emit    eax
        ret

; --- DO, LOOP, WHILE, WEND -------------------------------------------------
st_do:
        loop_open 'D'
        call    code_here
        push    rax
        movzx   eax, word [rbx + T.Kw]
        xor     ecx, ecx
        cmp     eax, K_WHILE
        je      .test
        inc     ecx
        cmp     eax, K_UNTIL
        je      .test
        push    0
        jmp     .body
.test:
        add     rbx, T_SIZE
        push    rcx
        call    expr
        pop     rcx
        lea     rdx, [rsp + 8 + LP.Exit]
        call    jump_if
        push    1
.body:
        call    header_end
        call    block
        cmp     word [rbx + T.Kw], K_LOOP
        je      .loop
        cmp     byte [rbx + T.Kind], TK_EOF
        jne     bad_end
        cerr    'DO without LOOP'
.loop:
        call    statement_begin
        add     rbx, T_SIZE
        movzx   eax, word [rbx + T.Kw]
        mov     ecx, 1
        cmp     eax, K_WHILE
        je      .post
        dec     ecx
        cmp     eax, K_UNTIL
        je      .post
        pop     rax
        op      op_jmp_back
        pop     rax
        call    back_cell
        jmp     loop_end
.post:
        add     rbx, T_SIZE
        pop     rax
        test    eax, eax
        jz      .post_ok
        cerr    "A DO loop can't have a test at both ends"
.post_ok:
        push    rcx
        call    expr
        pop     rcx
        cmp     al, T_DBL
        ja      need_number
        lea     r8, [JumpBackOps]
        movzx   eax, al
        lea     eax, [eax * 2 + ecx]
        mov     eax, [r8 + rax * 4]
        emit    eax
        pop     rax
        call    back_cell
loop_end:
        call    header_end
        loop_close
        ret

st_while:
        loop_open 'W'
        call    code_here
        push    rax
        lea     rdx, [rsp + 8 + LP.Exit]
        call    condition
        call    header_end
        call    block
        cmp     word [rbx + T.Kw], K_WEND
        je      .wend
        cmp     byte [rbx + T.Kind], TK_EOF
        jne     bad_end
        cerr    'WHILE without WEND'
.wend:
        call    statement_begin
        add     rbx, T_SIZE
        op      op_jmp_back
        pop     rax
        call    back_cell
        jmp     loop_end

; --- EXIT ------------------------------------------------------------------
st_exit:
        movzx   eax, word [rbx + T.Kw]
        add     rbx, T_SIZE
        mov     ecx, 'F'
        cmp     eax, K_FOR
        je      .loop
        mov     ecx, 'D'
        cmp     eax, K_DO
        je      .loop
        mov     rdx, [CurProc]
        test    rdx, rdx
        jz      .outside
        movzx   edx, byte [rdx + P.Kind]
        mov     ecx, PK_SUB
        cmp     eax, K_SUB
        je      .proc
        mov     ecx, PK_FUNCTION
        cmp     eax, K_FUNCTION
        je      .proc
        mov     ecx, PK_DEF
        cmp     eax, K_DEF
        jne     .outside
.proc:
        cmp     ecx, edx
        jne     .outside
        op      op_ret
        ret
.loop:
        mov     rdx, [LoopTop]
.look:
        test    rdx, rdx
        jz      .outside
        cmp     [rdx + LP.Kind], rcx
        je      .found
        mov     rdx, [rdx + LP.Prev]
        jmp     .look
.found:
        lea     rcx, [rdx + LP.Exit]
        jmp     jump_always
.outside:
        sub     rbx, T_SIZE
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        cerr    'EXIT % not within %'

; --- SELECT CASE -----------------------------------------------------------
st_select:
        cmp     word [rbx + T.Kw], K_CASE
        je      .case_word
        cerr    'Expected: CASE'
.case_word:
        add     rbx, T_SIZE
        call    expr
        cmp     al, T_REC
        jne     .type
        cerr    'Type mismatch: SELECT CASE needs a number or a string'
.type:
        mov     edx, eax
        push    rax
        call    temp_new
        mov     ecx, [rax + S.Off]
        movzx   edx, byte [rax + S.Class]
        pop     rax
        push    rcx                     ; [rsp + 32]
        push    rdx                     ; [rsp + 24]
        push    rax                     ; [rsp + 16] = its type
        call    lv_store
        call    header_end
        push    0                       ; [rsp + 8] = to the end
        push    0                       ; [rsp] = to the next CASE
.skip:
        cmp     byte [rbx + T.Kind], TK_EOL
        je      .skip_one
        cmp     word [rbx + T.Kind], TK_OP + ':' * 256
        jne     .next_case
.skip_one:
        add     rbx, T_SIZE
        jmp     .skip
.next_case:
        mov     eax, [rsp]
        mov     dword [rsp], 0
        call    chain_fix
        movzx   eax, word [rbx + T.Kw]
        cmp     eax, K_CASE
        je      .case
        cmp     eax, K_END
        jne     .no_end
        cmp     word [rbx + T_SIZE + T.Kw], K_SELECT
        je      .end
.no_end:
        cmp     byte [rbx + T.Kind], TK_EOF
        je      .open
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     .expected
        call    ends_block
        jc      bad_end
.expected:
        cerr    'Expected: CASE or END SELECT'
.open:
        cerr    'SELECT without END SELECT'
.case:
        call    statement_begin
        add     rbx, T_SIZE
        cmp     word [rbx + T.Kw], K_ELSE
        jne     .tests
        add     rbx, T_SIZE
        call    header_end
        jmp     .body
.tests:
        push    0                       ; the chain to this CASE's statements
.test:
        ; The value, and what it's compared with.
        mov     eax, [rsp + 24]
        mov     edx, [rsp + 32]
        mov     ecx, [rsp + 40]
        call    lv_load
        cmp     word [rbx + T.Kw], K_IS
        jne     .no_is
        add     rbx, T_SIZE
        jmp     .relation
.no_is:
        cmp     byte [rbx + T.Kind], TK_OP
        jne     .value
        call    operator_level
        cmp     ecx, 7
        je      .relation
.value:
        call    expr
        cmp     word [rbx + T.Kw], K_TO
        je      .range
        mov     edx, OPR_EQ
        jmp     .compare
.relation:
        call    operator_level
        cmp     ecx, 7
        je      .relation_ok
        cerr    'Expected: a comparison after IS'
.relation_ok:
        add     rbx, T_SIZE
        push    rdx
        call    expr
        pop     rdx
.compare:
        mov     ecx, eax
        mov     eax, [rsp + 24]
        call    combine
        jmp     .tested
.range:
        add     rbx, T_SIZE
        mov     ecx, eax
        mov     eax, [rsp + 24]
        mov     edx, OPR_GE
        call    combine
        mov     eax, [rsp + 24]
        mov     edx, [rsp + 32]
        mov     ecx, [rsp + 40]
        call    lv_load
        call    expr
        mov     ecx, eax
        mov     eax, [rsp + 24]
        mov     edx, OPR_LE
        call    combine
        op      op_and
.tested:
        call    accept_comma
        jc      .last
        mov     eax, T_INT
        mov     ecx, 1
        mov     rdx, rsp
        call    jump_if
        jmp     .test
.last:
        mov     eax, T_INT
        xor     ecx, ecx
        lea     rdx, [rsp + 8]
        call    jump_if
        pop     rax
        call    chain_fix
        call    header_end
.body:
        call    block
        lea     rcx, [rsp + 8]
        call    jump_always
        jmp     .next_case
.end:
        add     rbx, T_SIZE * 2
        mov     eax, [rsp + 8]
        call    chain_fix
        add     rsp, 40
        ret

; --- GOTO, GOSUB, RETURN, ON -----------------------------------------------
st_goto:
        call    label_ref
        cmp     dword [rax + L.Code], 0
        jne     .back
        op      op_jmp
        mov     rcx, rax
        jmp     .cell
.back:
        mov     rcx, rax
        op      op_jmp_back
.cell:
        mov     rax, rcx
        jmp     label_cell

st_gosub:
        call    label_ref
        mov     rcx, rax
        op      op_gosub
        mov     rax, rcx
        jmp     label_cell

st_return:
        call    at_end
        jc      .plain
        call    label_ref
        mov     rcx, rax
        op      op_return_to
        mov     rax, rcx
        jmp     label_cell
.plain:
        op      op_return
        ret

st_on:
        movzx   eax, word [rbx + T.Kw]
        cmp     eax, K_ERROR
        je      .error
        cmp     eax, K_KEY
        je      .key
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     .value
        mov     rcx, [rbx + T.Val]
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + '(' * 256
        jne     .value
        cmp     eax, K_PLAY
        je      .unsupported
        cmp     dword [rcx + N.Len], 5
        jne     .value
        cmp     dword [rcx + N.Text], 'TIME'
        je      .timer
.value:
        call    expr_lng
        movzx   eax, word [rbx + T.Kw]
        add     rbx, T_SIZE
        cmp     eax, K_GOTO
        je      .goto
        cmp     eax, K_GOSUB
        je      .gosub
        sub     rbx, T_SIZE
        cerr    'Expected: GOTO or GOSUB'
.gosub:
        op      op_on_gosub
        jmp     .labels
.goto:
        op      op_on_goto
.labels:
        push    r12                     ; how many there are goes here
        emit    0
.label:
        call    label_ref
        call    label_cell
        mov     rax, [rsp]
        inc     dword [rax]
        call    accept_comma
        jnc     .label
        pop     rax
        ret
.error:
        add     rbx, T_SIZE
        cmp     word [rbx + T.Kw], K_GOTO
        jne     bad_syntax
        add     rbx, T_SIZE
        cmp     byte [rbx + T.Kind], TK_INT
        jne     .handler
        cmp     qword [rbx + T.Val], 0
        jne     .handler
        add     rbx, T_SIZE
        op      op_on_error_off
        ret
.handler:
        ; A label in this SUB, or else in the module.
        call    label_word
        push    rax
        mov     rcx, [CurProc]
        call    label_find
        test    rax, rax
        jz      .module
        pop     rcx
        mov     rcx, rax
        op      op_on_error
        mov     rax, [CurProc]
        mov     [r12], rax
        add     r12, 8
        mov     rax, rcx
        jmp     label_cell
.module:
        pop     rax
        xor     ecx, ecx
        call    label_in
        mov     rcx, rax
        op      op_on_error
        mov     qword [r12], 0
        add     r12, 8
        mov     rax, rcx
        jmp     label_cell
.timer:
        add     rbx, T_SIZE
        mov     eax, op_on_timer - SpxFile
        jmp     .event
.key:
        add     rbx, T_SIZE
        mov     eax, op_on_key - SpxFile
.event:
        push    rax
        cmp     qword [CurProc], 0
        jne     .in_proc
        call    need_open
        call    expr_dbl
        call    need_close
        cmp     word [rbx + T.Kw], K_GOSUB
        jne     .no_gosub
        add     rbx, T_SIZE
        call    label_ref
        pop     rcx
        emit    ecx
        jmp     label_cell
.no_gosub:
        cerr    'Expected: GOSUB'
.in_proc:
        cerr    'ON TIMER and ON KEY belong in the module-level code'
.unsupported:
        cerr    "ON PLAY isn't in SP Basic"

; --- RESUME, ERROR, END ----------------------------------------------------
st_resume:
        call    at_end
        jc      .again
        cmp     word [rbx + T.Kw], K_NEXT
        je      .next
        cmp     byte [rbx + T.Kind], TK_INT
        jne     .label
        cmp     qword [rbx + T.Val], 0
        jne     .label
        add     rbx, T_SIZE
.again:
        op      op_resume
        ret
.next:
        add     rbx, T_SIZE
        op      op_resume_next
        ret
.label:
        call    label_ref
        mov     rcx, rax
        op      op_resume_to
        mov     rax, rcx
        jmp     label_cell

st_error:
        call    expr
        mov     ecx, T_INT
        call    convert
        op      op_error
        ret

st_end:
        call    at_end
        jnc     bad_syntax
        op      op_end
        ret
st_system:
        op      op_system
        ret

st_stop:
        op      op_stop
        ret

; --- DIM, REDIM, COMMON ----------------------------------------------------
st_dim:
        mov     byte [DimRedim], 0
        mov     al, [Dynamic]
        mov     [DimDyn], al
        jmp     dim_shared
st_redim:
        mov     byte [DimRedim], 1
        mov     byte [DimDyn], 1
dim_shared:
        mov     byte [DimCommon], 0
        mov     byte [DimShared], 0
        cmp     word [rbx + T.Kw], K_SHARED
        jne     dim_items
        add     rbx, T_SIZE
        mov     byte [DimShared], SF_SHARED
        cmp     qword [CurProc], 0
        je      dim_items
        cerr    "DIM SHARED belongs in the module, not in a SUB"
st_common:
        mov     word [DimRedim], 0      ; (and DimDyn)
        mov     byte [DimCommon], 1
        mov     byte [DimShared], 0
        cmp     word [rbx + T.Kw], K_SHARED
        jne     .block
        add     rbx, T_SIZE
        mov     byte [DimShared], SF_SHARED
.block:
        cmp     word [rbx + T.Kind], TK_OP + '/' * 256
        jne     dim_items
        add     rbx, T_SIZE * 3         ; COMMON /name/

dim_items:
        call    dim_item
        call    accept_comma
        jnc     dim_items
        ret

; dim_type: RBX = the token after a name (and its parentheses) -> EAX = the
; type after AS, or 0. Past it.
dim_type:
        xor     eax, eax
        cmp     word [rbx + T.Kw], K_AS
        jne     .out
        add     rbx, T_SIZE
        jmp     as_type
.out:
        ret

dim_item:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     need_variable
        cmp     word [rbx + T.Kw], 0
        je      .name
        cmp     word [rbx + T.Kw], K_SOFT
        jb      need_variable
.name:
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + '(' * 256
        je      .array

        ; --- A plain variable.
        push    rbx
        add     rbx, T_SIZE
        call    dim_type
        mov     esi, eax                ; ESI = the type after AS, or 0
        pop     rax
        push    rbx
        mov     rbx, rax
        call    .existing
        test    rax, rax
        jz      .new
        test    esi, esi
        jz      .shared
        cmp     esi, [rax + S.Type]
        jne     .duplicate
.shared:
        mov     cl, [DimShared]
        or      [rax + S.Flags], cl
        pop     rbx
        ret
.new:
        movzx   r9d, byte [DimShared]
        call    .type_flags
        mov     rcx, [rbx + T.Val]
        xor     r8d, r8d
        call    sym_new
        pop     rbx
        ret
.duplicate:
        cerr    'Duplicate definition: %'

; .existing: RBX = a name's token: is there a variable like that in the very
; place we're in? R9D = SK_... -> RAX = it, or 0.
.existing:
        xor     r9d, r9d
.existing_kind:
        test    esi, esi
        jz      .by_name
        ; AS something: any variable with that name that was declared AS
        mov     rcx, [rbx + T.Val]
        movzx   edx, byte [rbx + T.Sub]
        mov     r8d, esi
        and     r8d, 0xFF
        call    sym_find
        jmp     .own
.by_name:
        call    token_find
.own:
        test    rax, rax
        jz      .own_out
        mov     rcx, [CurProc]
        lea     rdx, [ModSyms]
        test    rcx, rcx
        jz      .own_list
        cmp     byte [rcx + P.Kind], PK_DEF
        je      .own_list
        lea     rdx, [rcx + P.Syms]
.own_list:
        mov     rdx, [rdx]
.own_next:
        test    rdx, rdx
        jz      .not_own
        cmp     rdx, rax
        je      .own_out
        mov     rdx, [rdx + S.Next]
        jmp     .own_next
.not_own:
        ; REDIM in a SUB can be for an array it shares.
        cmp     byte [DimRedim], 0
        jne     .own_out
        xor     eax, eax
.own_out:
        ret

; .type_flags: ESI = the type after AS, or 0 -> EDX = the type, R9D + SF_AS
.type_flags:
        mov     edx, esi
        test    esi, esi
        jz      .default
        movzx   eax, byte [rbx + T.Sub]
        test    eax, eax
        jz      .as
        cmp     al, sil
        jne     .duplicate
.as:
        or      r9d, SF_AS
        ret
.default:
        push    r9
        call    name_type
        pop     r9
        mov     edx, eax
        ret

        ; --- An array.
.array:
        call    count_args              ; ECX = how many, RAX = after the ")"
        push    rcx                     ; [rsp + 8] = how many subscripts
        push    rbx
        mov     rbx, rax
        call    dim_type
        mov     esi, eax
        mov     rax, rbx
        pop     rbx
        push    rax                     ; [rsp] = the token after all of it
        mov     r9d, SK_ARRAY
        push    rsi
        call    .existing_kind
        pop     rsi
        test    rax, rax
        jnz     .array_have
        movzx   r9d, byte [DimShared]
        call    .type_flags
        mov     rcx, [rbx + T.Val]
        mov     r8d, SK_ARRAY
        call    sym_new
        jmp     .array_known
.array_have:
        test    esi, esi
        jz      .array_shared
        cmp     esi, [rax + S.Type]
        jne     .duplicate
.array_shared:
        mov     cl, [DimShared]
        or      [rax + S.Flags], cl
.array_known:
        mov     rsi, rax                ; RSI = the array
        mov     rcx, [rsp + 8]
        test    ecx, ecx
        jz      .array_out              ; A(): only its name
        cmp     byte [DimCommon], 0
        jne     .array_out
        mov     [rsi + S.Dims], cl
        add     rbx, T_SIZE * 2
        cmp     byte [DimRedim], 0
        jne     .dynamic
        cmp     byte [DimDyn], 0
        jne     .dynamic
        call    bounds_constant
        jc      .dynamic

        ; Its size is known now: it's there as soon as the program (or the
        ; SUB) starts, as in QBasic, wherever the DIM is.
        mov     rcx, [rsp + 8]
        shl     ecx, 3
        add     ecx, 8
        call    arena
        mov     rdi, rax
        mov     rcx, [rsp + 8]
        mov     [rdi], ecx
        push    rdi
        add     rdi, 4
.const_bound:
        push    rdi
        push    rsi
        mov     ecx, T_LNG
        call    const_expr
        pop     rsi
        pop     rdi
        mov     edx, [OptionBase]
        cmp     word [rbx + T.Kw], K_TO
        jne     .const_hi
        push    rax
        add     rbx, T_SIZE
        push    rdi
        push    rsi
        mov     ecx, T_LNG
        call    const_expr
        pop     rsi
        pop     rdi
        pop     rdx
.const_hi:
        cmp     eax, edx
        jge     .const_ok
        cerr    'Subscript out of range'
.const_ok:
        mov     [rdi], edx
        mov     [rdi + 4], eax
        add     rdi, 8
        call    accept_comma
        jnc     .const_bound
        pop     rdx
        mov     rax, rsi
        call    array_init
        jmp     .array_out

.dynamic:
        or      byte [rsi + S.Flags], SF_DYNAMIC
        push    rsi
        mov     rax, rsi
        call    array_addr
.bound:
        call    expr_lng
        cmp     word [rbx + T.Kw], K_TO
        je      .to
        op      op_under_lit            ; the lower bound, under the upper one
        mov     eax, [OptionBase]
        emit    eax
        jmp     .bound_next
.to:
        add     rbx, T_SIZE
        call    expr_lng
.bound_next:
        call    accept_comma
        jnc     .bound
        pop     rsi
        op      op_dim
        mov     eax, [rsi + S.Type]
        emit    eax
        call    type_size
        emit    eax
        mov     rcx, [rsp + 8]
        ; In a STATIC SUB, DIM only makes the array the first time.
        cmp     byte [DimRedim], 0
        jne     .dim_count
        cmp     qword [CurProc], 0
        je      .dim_count
        cmp     byte [rsi + S.Class], SC_GLOBAL
        jne     .dim_count
        or      ecx, 0x100
.dim_count:
        emit    ecx
.array_out:
        pop     rbx
        pop     rcx
        ret

; bounds_constant: RBX = the first token of an array's bounds. Carry set if
; there's anything but numbers, constants and operators in them.
bounds_constant:
        push    rbx
        xor     r13d, r13d
.next:
        movzx   eax, byte [rbx + T.Kind]
        cmp     eax, TK_INT
        jb      .name
        cmp     eax, TK_DBL
        jbe     .step
        cmp     eax, TK_OP
        jne     .no
        mov     al, [rbx + T.Sub]
        cmp     al, '('
        je      .open
        cmp     al, ')'
        jne     .step
        dec     r13d
        js      .yes
        jmp     .step
.open:
        inc     r13d
.step:
        add     rbx, T_SIZE
        jmp     .next
.name:
        cmp     eax, TK_NAME
        jne     .no
        cmp     word [rbx + T.Kw], K_TO
        je      .step
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + '(' * 256
        je      .no
        xor     r9d, r9d
        call    token_find
        test    rax, rax
        jz      .no
        cmp     byte [rax + S.Kind], SK_CONST
        je      .step
.no:
        pop     rbx
        stc
        ret
.yes:
        pop     rbx
        clc
        ret

; --- CONST -----------------------------------------------------------------
st_const:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     need_variable
        push    rbx
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        xor     r9d, r9d
        call    token_find
        test    rax, rax
        jz      .free
        cmp     byte [rax + S.Kind], SK_CONST
        jne     .free
        ; (A SUB can have a constant with the name of one of the module's.)
        cmp     qword [CurProc], 0
        jne     .free
        cerr    'Duplicate definition: %'
.free:
        movzx   ecx, byte [rbx + T.Sub]
        add     rbx, T_SIZE
        call    need_equal
        call    const_expr              ; RAX = the value, EDX = its type
        pop     rcx
        push    rax
        mov     rcx, [rcx + T.Val]
        mov     r8d, SK_CONST
        mov     r9d, SF_SHARED
        call    sym_new
        pop     rcx
        mov     [rax + S.Val], rcx
        call    accept_comma
        jnc     st_const
        ret

; ---------------------------------------------------------------------------
; const_expr: an expression with a value that's known now; ECX = the type it
; has to be, or 0. Its code is run straight away.
;   Returns RAX = the value, EDX = its type.
; ---------------------------------------------------------------------------
const_expr:
        push    rcx
        push    r12
        mov     byte [ConstOnly], 1
        call    expr
        mov     rcx, [rsp + 8]
        test    ecx, ecx
        jz      .run
        call    convert
.run:
        mov     byte [ConstOnly], 0
        cmp     al, T_STR
        ja      need_number
        op      op_const_end
        pop     r12
        push    rax
        mov     rcx, r12
        call    run_constant
        pop     rdx
        pop     rcx
        ret

; --- SHARED and STATIC in a SUB --------------------------------------------
st_shared:
        mov     rax, [CurProc]
        test    rax, rax
        jnz     .item
        cerr    'SHARED is only allowed inside a SUB or FUNCTION'
.item:
        call    own_name                ; R15 = SK_..., ESI = AS type or 0
        push    rbx
        mov     rbx, r14
        ; The module's variable, or a new one there.
        push    qword [CurProc]
        mov     qword [CurProc], 0
        mov     r9d, r15d
        test    esi, esi
        jz      .by_name
        mov     rcx, [rbx + T.Val]
        movzx   edx, byte [rbx + T.Sub]
        mov     r8d, esi
        and     r8d, 0xFF
        call    sym_find
        jmp     .looked
.by_name:
        call    token_find
.looked:
        test    rax, rax
        jnz     .have
        xor     r9d, r9d
        call    dim_item.type_flags
        mov     rcx, [rbx + T.Val]
        mov     r8d, r15d
        call    sym_new
.have:
        mov     rsi, rax
        pop     qword [CurProc]
        ; The SUB gets a copy of its record.
        mov     ecx, S_SIZE
        call    arena
        mov     rdi, rax
        push    rdi
        mov     ecx, S_SIZE
        rep     movsb
        pop     rdi
        mov     rcx, [CurProc]
        mov     rax, [rcx + P.Syms]
        mov     [rdi + S.Next], rax
        mov     [rcx + P.Syms], rdi
        pop     rbx
        call    accept_comma
        jnc     .item
        ret

; own_name: a name, with () if it's an array and AS if it has that: R14 = its
; token, R15 = SK_SCALAR or SK_ARRAY, ESI = the type after AS, or 0.
own_name:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     need_variable
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        mov     r14, rbx
        xor     r15d, r15d
        add     rbx, T_SIZE
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        jne     .as
        mov     r15d, SK_ARRAY
        add     rbx, T_SIZE
        call    need_close
.as:
        call    dim_type
        mov     esi, eax
        ret

st_static:
        mov     rax, [CurProc]
        test    rax, rax
        jnz     .item
        cerr    'STATIC is only allowed inside a SUB, FUNCTION or DEF FN'
.item:
        call    own_name
        push    rbx
        mov     rbx, r14
        mov     r9d, 0x100
        call    dim_item.type_flags
        mov     rcx, [rbx + T.Val]
        mov     r8d, r15d
        call    sym_new
        pop     rbx
        call    accept_comma
        jnc     .item
        ret

; --- ERASE -----------------------------------------------------------------
st_erase:
        call    array_name
        push    rax
        op      op_erase
        pop     rax
        xor     ecx, ecx
        test    byte [rax + S.Flags], SF_DYNAMIC
        setnz   cl
        emit    ecx
        call    accept_comma
        jnc     st_erase
        ret

; --- The words pass one has dealt with -------------------------------------
st_deftype:
        ; DEFINT A-Z, B: RBX is at the DEFINT itself in pass one.
        movzx   eax, word [rbx + T.Kw]
        cmp     eax, K_DEFINT
        jb      .after
        cmp     eax, K_DEFSTR
        ja      .after
        add     rbx, T_SIZE
        jmp     .kind
.after:
        movzx   eax, word [rbx - T_SIZE + T.Kw]
.kind:
        sub     eax, K_DEFINT - T_INT   ; (they're in the order of the types)
        mov     esi, eax
.letters:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     bad_syntax
        mov     rcx, [rbx + T.Val]
        movzx   eax, byte [rcx + N.Text]
        mov     edx, eax
        add     rbx, T_SIZE
        cmp     word [rbx + T.Kind], TK_OP + '-' * 256
        jne     .set
        add     rbx, T_SIZE
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     bad_syntax
        mov     rcx, [rbx + T.Val]
        movzx   edx, byte [rcx + N.Text]
        add     rbx, T_SIZE
.set:
        sub     eax, 'A'
        sub     edx, 'A'
        lea     rdi, [DefTab]
.next:
        cmp     eax, edx
        ja      .set_done
        cmp     eax, 25
        ja      .set_done
        mov     [rdi + rax], sil
        inc     eax
        jmp     .next
.set_done:
        call    accept_comma
        jnc     .letters
        ret

st_option:
        add     rbx, T_SIZE * 2
        ret

st_skip:
        ; DECLARE: to the end of the statement
.next:
        cmp     byte [rbx + T.Kind], TK_EOL
        jbe     .out
        cmp     word [rbx + T.Kind], TK_OP + ':' * 256
        je      .out
        add     rbx, T_SIZE
        jmp     .next
.out:
        ret

st_type:
        cmp     byte [rbx + T.Kind], TK_EOF
        je      bad_syntax
        cmp     word [rbx + T.Kw], K_END
        jne     .next
        cmp     word [rbx + T_SIZE + T.Kw], K_TYPE
        je      .end
.next:
        add     rbx, T_SIZE
        jmp     st_type
.end:
        add     rbx, T_SIZE * 2
        ret

st_proc:
        ; A SUB or FUNCTION between the module's code: its turn comes later.
        cmp     qword [CurProc], 0
        jne     bad_syntax
        mov     rax, [rbx + T.Val]
        mov     rax, [rax + N.Proc]
        mov     rbx, [rax + P.End]
        test    rbx, rbx
        jz      .open
        add     rbx, T_SIZE * 2
        ret
.open:
        cerr    'SUB or FUNCTION without its END'

st_def:
        cmp     word [rbx + T.Kw], K_SEG
        je      .seg
        mov     rax, [rbx + T.Val]
        cmp     qword [CurProc], 0
        jne     bad_syntax
        mov     rax, [rax + N.Proc]
        test    rax, rax
        jz      bad_syntax
        mov     rbx, [rax + P.End]
        test    rbx, rbx
        jz      st_proc.open
        cmp     word [rbx + T.Kw], K_END
        jne     .line
        add     rbx, T_SIZE * 2
.line:
        ret
.seg:
        add     rbx, T_SIZE
        cmp     word [rbx + T.Kind], TK_OP + '=' * 256
        je      .seg_value
        op      op_missing
        jmp     .seg_op
.seg_value:
        add     rbx, T_SIZE
        call    expr_dbl
.seg_op:
        op      op_def_seg
        ret
