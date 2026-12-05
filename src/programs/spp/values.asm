; ===========================================================================
; SP-DOS - programs\spp\values.asm
;
; Variables and expressions. A value is a record of V_SIZE bytes: an integer
; or a string. While a procedure is only being checked (or a statement is
; skipped), variables give a value of no type, V_ANY, and that's right
; everywhere.
;
; An expression, from the loosest to the tightest:
;   joined          sum !! sum
;   sum             product + product, -
;   product         factor * factor, /
;   factor          a constant, &NAME, &NAME(start, length), a label (its
;                   return code), LENGTH(x), INDEX(x, y), - factor, ( ... )
; ===========================================================================

; ---------------------------------------------------------------------------
; var_find: the variable whose name is in F.Tok. Returns RAX = its record;
; carry set if there's none.
; ---------------------------------------------------------------------------
var_find:
        keep    rbx, rsi
        mov     rsi, [r15 + F.NVars]
        lea     rbx, [r15 + F.Vars]
.next:
        test    rsi, rsi
        jz      .none
        mov     rcx, rbx
        lea     rdx, [r15 + F.Tok]
        call    str_compare
        test    eax, eax
        jz      .found
        add     rbx, R_SIZE
        dec     rsi
        jmp     .next
.found:
        mov     rax, rbx
        clc
        jmp     .out
.none:
        stc
.out:
        give    rbx, rsi
        ret

; var_make: the same, but if there's none, make it. (Also for a DECLARE that
; comes by again: the variable starts afresh.)
var_make:
        keep    rbx
        call    var_find
        jnc     .found
        mov     rax, [r15 + F.NVars]
        lea     rcx, [e_vars]
        cmp     rax, VARS_MAX
        jae     fail
        inc     qword [r15 + F.NVars]
        imul    rax, rax, R_SIZE
        lea     rbx, [r15 + F.Vars]
        add     rbx, rax
        mov     rcx, rbx
        lea     rdx, [r15 + F.Tok]
        call    str_copy
        mov     rax, rbx
.found:
        mov     qword [rax + R.Type], V_ANY
        mov     qword [rax + R.Max], 0
        mov     qword [rax + R.Num], 0
        mov     qword [rax + R.Len], 0
        mov     qword [rax + R.Ref], 0
        mov     byte [rax + R.Text], 0
        give    rbx
        ret

; var_here: we're at a &name: its record, in RAX (for a parameter, the
; caller's variable), and go past it. If it isn't declared, that's a mistake;
; but not on the first look, when it may be declared further on.
var_here:
        keep    rbx
        cmp     qword [r15 + F.Type], T_VAR
        je      .variable
        lea     rcx, [FailText]
        mov     dword [rcx], 'A &n'
        mov     dword [rcx + 4], 'ame'
        lea     rcx, [e_expected]
        jmp     fail
.variable:
        call    var_find
        jnc     .found
        lea     rax, [ScratchVar]
        cmp     qword [r15 + F.Dry], DRY_LABELS
        je      .have
        cmp     qword [r15 + F.Dry], DRY_SKIP
        je      .have
        call    at_token
        lea     rcx, [e_undeclared]
        jmp     fail
.found:
        mov     rcx, [rax + R.Ref]
        test    rcx, rcx
        jz      .have
        mov     rax, rcx
.have:
        mov     rbx, rax
        call    advance
        mov     rax, rbx
        give    rbx
        ret

; ---------------------------------------------------------------------------
; var_store: RCX = a variable, RDX = a value: give it that value. A string
; that's too long is cut off, and blanks at its end don't count.
; ---------------------------------------------------------------------------
var_store:
        keep    rsi, rdi
        mov     rdi, rcx
        mov     rsi, rdx
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        mov     rcx, rsi
        cmp     qword [rdi + R.Type], V_INT
        jne     .string
        call    to_num
        mov     rax, [rsi + V.Num]
        mov     [rdi + R.Num], rax
        jmp     .out
.string:
        call    to_text
        mov     rcx, [rsi + V.Len]
        cmp     rcx, [rdi + R.Max]
        jbe     .fits
        mov     rcx, [rdi + R.Max]
.fits:
        mov     rdx, rdi
        lea     rsi, [rsi + V.Text]
        lea     rdi, [rdi + R.Text]
        mov     rax, rcx
        rep     movsb
        mov     rcx, rdx
        mov     [rcx + R.Len], rax
        call    var_trim
.out:
        give    rsi, rdi
        ret

; var_trim: RCX = a string variable: blanks at its end don't count.
var_trim:
        mov     rax, [rcx + R.Len]
.next:
        test    rax, rax
        jz      .done
        cmp     byte [rcx + R.Text + rax - 1], ' '
        jne     .done
        dec     rax
        jmp     .next
.done:
        mov     [rcx + R.Len], rax
        mov     byte [rcx + R.Text + rax], 0
        ret

; var_load: RCX = a value, RDX = a variable: the value is what's in it.
var_load:
        push    rsi
        push    rdi
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .any
        mov     rax, [rdx + R.Type]
        mov     [rcx + V.Type], rax
        mov     rax, [rdx + R.Num]
        mov     [rcx + V.Num], rax
        lea     rsi, [rdx + R.Text]
        lea     rdi, [rcx + V.Text]
        mov     rax, [rdx + R.Len]
        mov     [rcx + V.Len], rax
        mov     rcx, rax
        rep     movsb
        mov     byte [rdi], 0
        jmp     .out
.any:
        mov     rax, [rdx + R.Type]
        mov     qword [rcx + V.Type], V_ANY
        mov     qword [rcx + V.Num], 0
        mov     qword [rcx + V.Len], 0
        mov     byte [rcx + V.Text], 0
.out:
        pop     rdi
        pop     rsi
        ret

; ---------------------------------------------------------------------------
; to_num: RCX = a value: make it an integer. Digits in a string do, with
; blanks around them, and an empty string is 0.
; ---------------------------------------------------------------------------
to_num:
        keep    rbx, rsi
        mov     rbx, rcx
        cmp     qword [rbx + V.Type], V_INT
        je      .out
        mov     qword [rbx + V.Num], 0
        cmp     qword [rbx + V.Type], V_ANY
        je      .set
        lea     rcx, [rbx + V.Text]
        call    parse_int
        jc      .not
        mov     [rbx + V.Num], rax
.set:
        mov     qword [rbx + V.Type], V_INT
.out:
        give    rbx, rsi
        ret
.not:
        lea     rcx, [FailText]
        lea     rdx, [rbx + V.Text]
        call    str_copy
        lea     rcx, [e_notnumber]
        jmp     fail

; parse_int: RCX = a string. Returns RAX = the integer in it; carry set if it
; isn't one.
parse_int:
        keep    rsi, rdi
        call    str_skip_spaces
        mov     rsi, rax
        xor     edi, edi                ; EDI = 1 for a minus sign
        cmp     byte [rsi], 0
        je      .empty
        cmp     byte [rsi], '+'
        je      .signed
        cmp     byte [rsi], '-'
        jne     .digits
        mov     edi, 1
.signed:
        inc     rsi
.digits:
        cmp     byte [rsi], '0'
        jb      .no
        cmp     byte [rsi], '9'
        ja      .no
        mov     rcx, rsi
        call    str_to_num
        jc      .no
        test    rax, rax
        js      .no
        mov     rsi, rax
        mov     rcx, rdx
        call    str_skip_spaces
        cmp     byte [rax], 0
        jne     .no
        mov     rax, rsi
        test    edi, edi
        jz      .yes
        neg     rax
.yes:
        clc
        jmp     .out
.empty:
        xor     eax, eax
        jmp     .out
.no:
        stc
.out:
        give    rsi, rdi
        ret

; ---------------------------------------------------------------------------
; to_text: RCX = a value: make it a string.
; ---------------------------------------------------------------------------
to_text:
        keep    rbx
        mov     rbx, rcx
        cmp     qword [rbx + V.Type], V_INT
        jne     .out                    ; (V_ANY has an empty string in it)
        mov     rcx, [rbx + V.Num]
        lea     rdx, [rbx + V.Text]
        call    int_to_text
        mov     [rbx + V.Len], rax
        mov     qword [rbx + V.Type], V_STR
.out:
        give    rbx
        ret

; int_to_text: RCX = an integer, RDX = where its digits go. Returns RAX = how
; many characters.
int_to_text:
        keep    rbx
        xor     ebx, ebx
        test    rcx, rcx
        jns     .digits
        neg     rcx
        mov     byte [rdx], '-'
        inc     rdx
        inc     ebx
.digits:
        xor     r8d, r8d
        call    num_to_dec
        add     rax, rbx
        give    rbx
        ret

; ---------------------------------------------------------------------------
; expr: RCX = a value to fill in: an expression. EvalCount counts what's in
; it: 1 means it's one constant or variable and nothing else.
; ---------------------------------------------------------------------------
expr:
        keep    rbx, rsi
        sub     rsp, V_SIZE
        mov     rbx, rcx
        mov     eax, [ExprDepth]
        inc     eax
        mov     [ExprDepth], eax
        lea     rcx, [e_deep]
        cmp     eax, 20
        ja      fail
        mov     rcx, rbx
        call    sum
.more:
        mov     ecx, OP_JOIN
        call    take_op
        jc      .out
        lea     rsi, [rsp + 32]
        mov     rcx, rsi
        call    sum
        mov     rcx, rbx
        call    to_text
        mov     rcx, rsi
        call    to_text
        mov     rax, [rbx + V.Len]
        mov     rcx, [rsi + V.Len]
        lea     rdx, [rax + rcx]
        cmp     rdx, V_MAX
        ja      .long
        mov     [rbx + V.Len], rdx
        push    rsi
        push    rdi
        lea     rsi, [rsi + V.Text]
        lea     rdi, [rbx + V.Text + rax]
        rep     movsb
        mov     byte [rdi], 0
        pop     rdi
        pop     rsi
        jmp     .more
.long:
        lea     rcx, [e_toolong]
        jmp     fail
.out:
        dec     dword [ExprDepth]
        add     rsp, V_SIZE
        give    rbx, rsi
        ret

sum:
        keep    rbx, rsi, rdi
        sub     rsp, V_SIZE
        mov     rbx, rcx
        call    product
.more:
        mov     ecx, '+'
        call    is_op
        mov     edi, 0
        jnc     .do
        mov     ecx, '-'
        call    is_op
        mov     edi, 1
        jc      .out
.do:
        call    advance
        lea     rsi, [rsp + 32]
        mov     rcx, rsi
        call    product
        call    both_nums
        test    edi, edi
        jnz     .minus
        add     [rbx + V.Num], rax
        jo      overflow
        jmp     .more
.minus:
        sub     [rbx + V.Num], rax
        jo      overflow
        jmp     .more
.out:
        add     rsp, V_SIZE
        give    rbx, rsi, rdi
        ret

product:
        keep    rbx, rsi, rdi
        sub     rsp, V_SIZE
        mov     rbx, rcx
        call    factor
.more:
        mov     ecx, '*'
        call    is_op
        mov     edi, 0
        jnc     .do
        mov     ecx, '/'
        call    is_op
        mov     edi, 1
        jc      .out
.do:
        call    advance
        lea     rsi, [rsp + 32]
        mov     rcx, rsi
        call    factor
        call    both_nums
        test    edi, edi
        jnz     .divide
        imul    rax, [rbx + V.Num]
        jo      overflow
        mov     [rbx + V.Num], rax
        jmp     .more
.divide:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .more
        mov     rcx, rax
        test    rcx, rcx
        jz      .zero
        cmp     rcx, -1                 ; (the lowest number / -1 would be a
        je      .negate                 ; crash)
        mov     rax, [rbx + V.Num]
        cqo
        idiv    rcx
        mov     [rbx + V.Num], rax
        jmp     .more
.negate:
        neg     qword [rbx + V.Num]
        jo      overflow
        jmp     .more
.zero:
        lea     rcx, [e_zero]
        jmp     fail
.out:
        add     rsp, V_SIZE
        give    rbx, rsi, rdi
        ret

; both_nums: the values RBX and RSI as integers; RAX = the second one.
both_nums:
        sub     rsp, 40
        inc     dword [EvalCount]
        mov     rcx, rbx
        call    to_num
        mov     rcx, rsi
        call    to_num
        mov     rax, [rsi + V.Num]
        add     rsp, 40
        ret

overflow:
        lea     rcx, [e_big]
        jmp     fail

; ---------------------------------------------------------------------------
; factor: RCX = a value to fill in.
; ---------------------------------------------------------------------------
factor:
        keep    rbx, rsi, rdi, r12
        mov     rbx, rcx
        inc     dword [EvalCount]
        mov     qword [rbx + V.Num], 0
        mov     qword [rbx + V.Len], 0
        mov     byte [rbx + V.Text], 0
        mov     rax, [r15 + F.Type]
        cmp     rax, T_STR
        je      .string
        cmp     rax, T_NUM
        je      .number
        cmp     rax, T_VAR
        je      .variable
        cmp     rax, T_NAME
        je      .name
        mov     ecx, '('
        call    take_op
        jnc     .parens
        mov     ecx, '-'
        call    take_op
        jnc     .minus
.nothing:
        call    at_token
        lea     rcx, [e_value]
        jmp     fail

.string:
        mov     qword [rbx + V.Type], V_STR
        mov     rcx, [r15 + F.Len]
        mov     [rbx + V.Len], rcx
        lea     rsi, [r15 + F.Tok]
        lea     rdi, [rbx + V.Text]
        rep     movsb
        mov     byte [rdi], 0
        call    advance
        jmp     .out
.number:
        mov     qword [rbx + V.Type], V_INT
        mov     rax, [r15 + F.Num]
        mov     [rbx + V.Num], rax
        call    advance
        jmp     .out
.parens:
        mov     rcx, rbx
        call    expr
        mov     ecx, ')'
        call    need_op
        jmp     .out
.minus:
        mov     rcx, rbx
        call    factor
        mov     rcx, rbx
        call    to_num
        neg     qword [rbx + V.Num]
        jmp     .out

.variable:
        call    var_here
        mov     rsi, rax
        mov     rcx, rbx
        mov     rdx, rsi
        call    var_load
        mov     ecx, '('
        call    is_op
        jc      .out
        inc     dword [EvalCount]
        mov     rcx, rsi
        call    substring               ; RAX = where it starts, RDX = how many
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        lea     rdi, [rbx + V.Text]
        mov     [rbx + V.Len], rdx
        mov     r12, [rsi + R.Len]      ; (after the string's end: blanks)
        sub     r12, rax
        lea     rsi, [rsi + R.Text + rax]
        mov     rcx, rdx
.piece:
        test    rcx, rcx
        jz      .piece_end
        mov     al, ' '
        test    r12, r12
        jle     .blank
        mov     al, [rsi]
.blank:
        stosb
        inc     rsi
        dec     r12
        dec     rcx
        jmp     .piece
.piece_end:
        mov     byte [rdi], 0
        jmp     .out

.name:
        lea     rcx, [w_length]
        call    at_function
        jnc     .length
        lea     rcx, [w_index]
        call    at_function
        jnc     .index
        mov     qword [rbx + V.Type], V_INT
        call    label_find              ; a label: its statement's code
        jc      .no_label
        mov     rax, [rax + L.Code]
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .label_done
        mov     [rbx + V.Num], rax
.label_done:
        call    advance
        jmp     .out
.no_label:
        cmp     qword [r15 + F.Dry], DRY_LABELS
        je      .label_done
        call    at_token
        lea     rcx, [e_whatname]
        jmp     fail

.length:
        mov     rcx, rbx
        call    expr
        mov     rcx, rbx
        call    to_text
        mov     rax, [rbx + V.Len]
.result:
        mov     qword [rbx + V.Type], V_INT
        mov     [rbx + V.Num], rax
        mov     ecx, ')'
        call    need_op
        jmp     .out

.index:                                 ; INDEX(text, what): where it is, or 0
        sub     rsp, V_SIZE
        mov     rcx, rbx
        call    expr
        mov     ecx, ','
        call    need_op
        lea     rsi, [rsp + 32]
        mov     rcx, rsi
        call    expr
        mov     rcx, rbx
        call    to_text
        mov     rcx, rsi
        call    to_text
        lea     rcx, [rbx + V.Text]
        lea     rdx, [rsi + V.Text]
        call    text_index
        add     rsp, V_SIZE
        jmp     .result
.out:
        give    rbx, rsi, rdi, r12
        ret

; at_function: RCX = a word. Carry clear if we're at it and a ( follows; then
; go past both.
at_function:
        sub     rsp, 40
        call    is_word
        jc      .out
        mov     rax, [r15 + F.Pos]
        cmp     byte [rax], '('
        jne     .no
        call    advance
        call    advance
        clc
        jmp     .out
.no:
        stc
.out:
        lea     rsp, [rsp + 40]
        ret

; text_index: where in the string RCX the string RDX is (1 is the first
; character), or 0. Capitals and small letters are the same.
text_index:
        keep    rsi, rdi, r12, r13
        mov     rsi, rcx
        mov     rdi, rdx
        xor     r12d, r12d
        cmp     byte [rdi], 0
        je      .none
.start:
        xor     r13d, r13d
.next:
        mov     cl, [rdi + r13]
        test    cl, cl
        jz      .found
        call    char_upper
        mov     dl, al
        lea     rax, [rsi + r12]
        mov     cl, [rax + r13]
        test    cl, cl
        jz      .none
        call    char_upper
        inc     r13
        cmp     al, dl
        je      .next
        inc     r12
        jmp     .start
.found:
        lea     rax, [r12 + 1]
        jmp     .out
.none:
        xor     eax, eax
.out:
        give    rsi, rdi, r12, r13
        ret

; ---------------------------------------------------------------------------
; substring: we're at the ( of &NAME(start, length); RCX = the variable.
; Returns RAX = how many characters come before it, RDX = its length.
; Without a length, or with *, it's the rest of the string.
; ---------------------------------------------------------------------------
substring:
        keep    rbx, rsi, rdi
        sub     rsp, V_SIZE
        mov     rbx, rcx
        lea     rdi, [rsp + 32]
        call    advance
        mov     rcx, rdi
        call    expr
        mov     rcx, rdi
        call    to_num
        mov     rsi, [rdi + V.Num]      ; RSI = the start
        mov     qword [SubLen], -1
        mov     ecx, ','
        call    take_op
        jc      .close
        mov     ecx, '*'
        call    take_op
        jnc     .close
        mov     rcx, rdi
        call    expr
        mov     rcx, rdi
        call    to_num
        mov     rax, [rdi + V.Num]
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .keep
        test    rax, rax
        js      .range
.keep:
        mov     [SubLen], rax
.close:
        mov     ecx, ')'
        call    need_op
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        cmp     qword [rbx + R.Type], V_STR
        lea     rcx, [e_nosub]
        jne     fail
        dec     rsi
        js      .range
        cmp     rsi, [rbx + R.Max]
        ja      .range
        mov     rdx, [SubLen]
        test    rdx, rdx
        jns     .length
        mov     rdx, [rbx + R.Len]      ; the rest (perhaps nothing)
        sub     rdx, rsi
        jns     .length
        xor     edx, edx
.length:
        lea     rax, [rsi + rdx]
        cmp     rax, [rbx + R.Max]
        ja      .range
.out:
        mov     rax, rsi
        add     rsp, V_SIZE
        give    rbx, rsi, rdi
        ret
.range:
        lea     rcx, [FailText]
        lea     rdx, [rbx + R.Name]
        call    str_copy
        lea     rcx, [e_range]
        jmp     fail

; ---------------------------------------------------------------------------
; condition: something that's so or not. Returns EAX = 1 if it is.
;   one [AND one ...] [OR one [AND one ...] ...]
; ---------------------------------------------------------------------------
condition:
        keep    rbx, rsi
        xor     ebx, ebx                ; EBX = an OR part was so
.or_part:
        mov     esi, 1                  ; ESI = all of this part is
.and_part:
        call    one_condition
        and     esi, eax
        lea     rcx, [w_and]
        call    take_word
        jnc     .and_part
        or      ebx, esi
        lea     rcx, [w_or]
        call    take_word
        jnc     .or_part
        mov     eax, ebx
        give    rbx, rsi
        ret

; one_condition: [NOT] a EQ b, or [NOT] EXISTS ...
one_condition:
        keep    rbx, rsi
        xor     esi, esi                ; ESI = 1 after NOT
        lea     rcx, [w_not]
        call    take_word
        jc      .what
        mov     esi, 1
.what:
        lea     rcx, [w_exists]
        call    take_word
        jc      .compare
        call    exists
        jmp     .have
.compare:
        lea     rcx, [Val1]
        call    expr
        call    relation
        mov     ebx, eax                ; EBX = which of the three will do
        lea     rcx, [Val2]
        call    expr
        xor     eax, eax
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .have
        call    compare
        test    al, bl
        setnz   al
        movzx   eax, al
.have:
        xor     eax, esi
        give    rbx, rsi
        ret

; relation: EQ, <, NOT GREATER... Returns EAX = the sum of 1 (less will do),
; 2 (the same will do) and 4 (more will do).
relation:
        keep    rbx, rsi
        cmp     qword [r15 + F.Type], T_OP
        je      .sign
        lea     rbx, [t_relations]
.word:
        movzx   esi, byte [rbx]
        test    esi, esi
        jz      .none
        lea     rcx, [rbx + 1]
        call    take_word
        jnc     .found
        add     rbx, 5
        jmp     .word
.sign:
        mov     rax, [r15 + F.Num]
        mov     esi, 2
        cmp     rax, '='
        je      .take
        mov     esi, 1
        cmp     rax, '<'
        je      .take
        mov     esi, 4
        cmp     rax, '>'
        je      .take
        mov     esi, 3
        cmp     rax, OP_LE
        je      .take
        mov     esi, 6
        cmp     rax, OP_GE
        je      .take
        mov     esi, 5
        cmp     rax, OP_NE
        je      .take
.none:
        call    at_token
        lea     rcx, [e_relation]
        jmp     fail
.take:
        call    advance
.found:
        mov     eax, esi
        give    rbx, rsi
        ret

; compare: Val1 and Val2. Returns EAX = 1, 2 or 4: less, the same, more. Two
; strings are compared as strings, anything else as numbers.
compare:
        keep    rbx
        cmp     qword [Val1 + V.Type], V_STR
        jne     .numbers
        cmp     qword [Val2 + V.Type], V_STR
        jne     .numbers
        lea     rcx, [Val1]
        call    value_trim
        lea     rcx, [Val2]
        call    value_trim
        lea     rcx, [Val1 + V.Text]
        lea     rdx, [Val2 + V.Text]
        call    str_compare
        cmp     eax, 0
        jmp     .which
.numbers:
        lea     rcx, [Val1]
        call    to_num
        lea     rcx, [Val2]
        call    to_num
        mov     rax, [Val1 + V.Num]
        cmp     rax, [Val2 + V.Num]
.which:
        mov     eax, 1
        jl      .out
        mov     eax, 2
        je      .out
        mov     eax, 4
.out:
        give    rbx
        ret

; value_trim: RCX = a string value: take off the blanks at its end.
value_trim:
        mov     rax, [rcx + V.Len]
.next:
        test    rax, rax
        jz      .done
        cmp     byte [rcx + V.Text + rax - 1], ' '
        jne     .done
        dec     rax
        jmp     .next
.done:
        mov     [rcx + V.Len], rax
        mov     byte [rcx + V.Text + rax], 0
        ret

; The relations: what will do, and the word.
t_relations     db      2, 'EQ', 0, 0
                db      5, 'NE', 0, 0
                db      5, 'NEQ', 0
                db      1, 'LT', 0, 0
                db      6, 'NLT', 0
                db      4, 'GT', 0, 0
                db      3, 'NGT', 0
                db      3, 'LE', 0, 0
                db      6, 'GE', 0, 0
                db      0
w_length        db      'LENGTH', 0
w_index         db      'INDEX', 0
w_and           db      'AND', 0
w_or            db      'OR', 0
w_not           db      'NOT', 0
w_exists        db      'EXISTS', 0
e_vars          db      'There are too many variables (150 at most).', 0
e_undeclared    db      '~ isn''t declared.', 0
e_notnumber     db      '"~" isn''t a whole number.', 0
e_deep          db      'Too many parentheses inside each other.', 0
e_toolong       db      'That makes a string of more than 1024 characters.', 0
e_zero          db      'That divides by zero.', 0
e_value         db      'A value belongs here. Found: ~', 0
e_whatname      db      '~ isn''t a label here. (Text goes in quotes, and a variable starts with &.)', 0
e_nosub         db      'Only a STRING has parts. This variable is an INTEGER.', 0
e_range         db      'That part isn''t inside &~.', 0
e_relation      db      'EQ, NE, LT, GT, LE or GE belongs here. Found: ~', 0
align 8
SubLen          dq      0
EvalCount       dd      0
ExprDepth       dd      0
