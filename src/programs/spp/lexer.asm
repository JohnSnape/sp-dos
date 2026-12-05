; ===========================================================================
; SP-DOS - programs\spp\lexer.asm
;
; The text of a procedure, one token at a time. A token is a name, a &name,
; a number, a string in quotes, or a sign such as ( or <=. advance goes to
; the next one; F.Type, F.Num, F.Tok and F.Len say what it is.
;
; Capitals and small letters are the same, so names are kept in capitals.
; Line ends are just blanks: a statement may go on over several lines.
; ===========================================================================

; F.Num for the signs of two characters (the others are their character).
OP_JOIN         = 256                   ; !!
OP_LE           = 257
OP_GE           = 258
OP_NE           = 259

; ---------------------------------------------------------------------------
; skip_blanks: RAX = a place in the text. Returns RAX = the next place with
; something to read: after blanks, line ends, [remarks], and lines that
; start with *.
; ---------------------------------------------------------------------------
skip_blanks:
.next:
        mov     cl, [rax]
        test    cl, cl
        jz      .out
        cmp     cl, ' '
        jbe     .step
        cmp     cl, '['
        je      .remark
        cmp     cl, '*'
        jne     .out
        cmp     rax, [r15 + F.Src]      ; * only counts in the first column
        je      .line
        cmp     byte [rax - 1], 10
        jne     .out
.line:
        inc     rax
        mov     cl, [rax]
        test    cl, cl
        jz      .out
        cmp     cl, 10
        jne     .line
.step:
        inc     rax
        jmp     .next
.remark:
        mov     r8, rax
        xor     edx, edx                ; EDX = how many [ are open
.inside:
        mov     cl, [rax]
        test    cl, cl
        jz      .open
        inc     rax
        cmp     cl, '['
        jne     .close
        inc     edx
        jmp     .inside
.close:
        cmp     cl, ']'
        jne     .inside
        dec     edx
        jnz     .inside
        jmp     .next
.open:
        mov     [r15 + F.Start], r8
        lea     rcx, [e_remark]
        jmp     fail
.out:
        ret

; ---------------------------------------------------------------------------
; advance: go to the next token.
; ---------------------------------------------------------------------------
advance:
        keep    rsi, rdi
        mov     rax, [r15 + F.Pos]
        call    skip_blanks
        mov     [r15 + F.Start], rax
        mov     rsi, rax
        lea     rdi, [r15 + F.Tok]
        mov     al, [rsi]
        test    al, al
        jz      .end
        cmp     al, '"'
        je      .string
        cmp     al, 39
        je      .string
        cmp     al, '&'
        je      .variable
        cmp     al, '0'
        jb      .not_digit
        cmp     al, '9'
        jbe     .number
.not_digit:
        call    name_char
        jnc     .name

        ; A sign.
        movzx   eax, byte [rsi]
        inc     rsi
        mov     [rdi], al
        mov     byte [rdi + 1], 0
        mov     cl, [rsi]
        cmp     al, '!'
        je      .bang
        cmp     al, '<'
        je      .less
        cmp     al, '>'
        je      .greater
        lea     rdx, [t_signs]
.sign:
        mov     cl, [rdx]
        inc     rdx
        test    cl, cl
        jz      .strange
        cmp     cl, al
        jne     .sign
        jmp     .op
.bang:
        cmp     cl, '!'
        jne     .strange
        mov     eax, OP_JOIN
        jmp     .two
.less:
        cmp     cl, '='
        jne     .less_greater
        mov     eax, OP_LE
        jmp     .two
.less_greater:
        cmp     cl, '>'
        jne     .op
        mov     eax, OP_NE
        jmp     .two
.greater:
        cmp     cl, '='
        jne     .op
        mov     eax, OP_GE
.two:
        mov     [rdi + 1], cl
        mov     byte [rdi + 2], 0
        inc     rsi
.op:
        mov     [r15 + F.Num], rax
        mov     qword [r15 + F.Type], T_OP
        jmp     .out
.strange:
        lea     rcx, [FailText]
        mov     [rcx], al
        mov     byte [rcx + 1], 0
        lea     rcx, [e_strange]
        jmp     fail
.end:
        mov     byte [rdi], 0
        mov     qword [r15 + F.Type], T_END
        jmp     .out

.variable:
        inc     rsi
        call    .copy_name
        mov     qword [r15 + F.Type], T_VAR
        test    ecx, ecx
        jnz     .out
        lea     rcx, [e_ampersand]
        jmp     fail
.name:
        call    .copy_name
        mov     qword [r15 + F.Type], T_NAME
        jmp     .out

.number:
        mov     rcx, rsi
        call    str_to_num
        jc      .big
        test    rax, rax
        js      .big
        mov     rsi, rdx
        mov     [r15 + F.Num], rax
        mov     qword [r15 + F.Type], T_NUM
        jmp     .out
.big:
        lea     rcx, [e_big]
        jmp     fail

.string:                                ; "a ""quoted"" word"
        mov     dl, al
        inc     rsi
        xor     ecx, ecx
.string_next:
        mov     al, [rsi]
        cmp     al, 10
        je      .unclosed
        test    al, al
        jz      .unclosed
        cmp     al, 13
        je      .unclosed
        inc     rsi
        cmp     al, dl
        jne     .string_store
        cmp     [rsi], dl               ; two of them stand for one
        jne     .string_end
        inc     rsi
.string_store:
        cmp     ecx, V_MAX
        jae     .string_next
        mov     [rdi + rcx], al
        inc     ecx
        jmp     .string_next
.unclosed:
        lea     rcx, [e_unclosed]
        jmp     fail
.string_end:
        mov     byte [rdi + rcx], 0
        mov     [r15 + F.Len], rcx
        mov     qword [r15 + F.Type], T_STR
.out:
        mov     [r15 + F.Pos], rsi
        give    rsi, rdi
        ret

; .copy_name: the name at RSI, in capitals, to RDI. ECX = its length.
.copy_name:
        sub     rsp, 8
        xor     r8d, r8d
.copy_next:
        mov     al, [rsi]
        call    name_char
        jc      .copied
        inc     rsi
        cmp     r8d, NAME_MAX
        jae     .long
        mov     cl, al
        call    char_upper
        mov     [rdi + r8], al
        inc     r8d
        jmp     .copy_next
.long:
        lea     rcx, [e_long]
        jmp     fail
.copied:
        mov     byte [rdi + r8], 0
        mov     ecx, r8d
        add     rsp, 8
        ret

; name_char: carry clear if AL can be part of a name.
name_char:
        cmp     al, '_'
        je      .yes
        cmp     al, '@'
        je      .yes
        cmp     al, '#'
        je      .yes
        cmp     al, '$'
        je      .yes
        cmp     al, '0'
        jb      .no
        cmp     al, '9'
        jbe     .yes
        cmp     al, 'A'
        jb      .no
        cmp     al, 'Z'
        jbe     .yes
        cmp     al, 'a'
        jb      .no
        cmp     al, 'z'
        jbe     .yes
.no:
        stc
        ret
.yes:
        clc
        ret

; ---------------------------------------------------------------------------
; is_word: RCX = a word in capitals. Carry clear if we're at it.
; take_word: the same, and then goes past it.
; need_word: the same, but it has to be there.
; ---------------------------------------------------------------------------
is_word:
        cmp     qword [r15 + F.Type], T_NAME
        jne     .no
        lea     rdx, [r15 + F.Tok]
.next:
        mov     al, [rcx]
        cmp     al, [rdx]
        jne     .no
        inc     rcx
        inc     rdx
        test    al, al
        jnz     .next
        clc
        ret
.no:
        stc
        ret

take_word:
        sub     rsp, 40
        call    is_word
        jc      .out
        call    advance
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

need_word:
        keep    rbx
        mov     rbx, rcx
        call    take_word
        jnc     .out
        lea     rcx, [FailText]
        mov     rdx, rbx
        call    str_copy
        lea     rcx, [e_expected]
        jmp     fail
.out:
        give    rbx
        ret

; ---------------------------------------------------------------------------
; is_op: ECX = a sign. Carry clear if we're at it.
; take_op, need_op: as for words.
; ---------------------------------------------------------------------------
is_op:
        cmp     qword [r15 + F.Type], T_OP
        jne     .no
        cmp     [r15 + F.Num], rcx
        jne     .no
        clc
        ret
.no:
        stc
        ret

take_op:
        sub     rsp, 40
        call    is_op
        jc      .out
        call    advance
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

need_op:
        keep    rbx
        mov     ebx, ecx
        call    take_op
        jnc     .out
        lea     rcx, [FailText]
        mov     [rcx], bl
        mov     byte [rcx + 1], 0
        lea     rcx, [e_expected]
        jmp     fail
.out:
        give    rbx
        ret

; at_token: copy what we're at into FailText, for a message.
at_token:
        keep    rsi
        lea     rcx, [FailText]
        cmp     qword [r15 + F.Type], T_END
        je      .end
        cmp     qword [r15 + F.Type], T_NUM
        je      .number
        cmp     qword [r15 + F.Type], T_VAR
        jne     .copy
        mov     byte [rcx], '&'
        inc     rcx
.copy:
        lea     rdx, [r15 + F.Tok]
        call    str_copy
        jmp     .out
.end:
        lea     rdx, [t_theend]
        call    str_copy
        jmp     .out
.number:
        mov     rdx, rcx
        mov     rcx, [r15 + F.Num]
        xor     r8d, r8d
        call    num_to_dec
.out:
        give    rsi
        ret

t_signs         db      '()=+-*/,;:', 0
t_theend        db      'The end', 0
e_remark        db      'A remark starts with [ here, but there''s no ] to end it.', 0
e_strange       db      'The character ~ doesn''t belong here.', 0
e_ampersand     db      'A variable''s name has to follow the &.', 0
e_big           db      'That number is too big.', 0
e_unclosed      db      'The quotation mark at the end is missing.', 0
e_long          db      'A name can have 31 characters at most.', 0
e_expected      db      '~ is missing here.', 0
