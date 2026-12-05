; ===========================================================================
; SP-DOS - programs\basic\lexer.asm
;
; Turns the program's text into tokens, one record for each word, number,
; string and operator. Comments go no further than this, DATA lines become
; a list of items, and an $INCLUDE file's tokens go in where its line is.
;
;   name_find       a word's record, made if it's new
;   names_init      the language's own words
;   lex_text        one file's text
; ===========================================================================

HASH_SIZE       = 2048

; ---------------------------------------------------------------------------
; name_find: RSI = characters (in capitals), ECX = how many -> RAX = the
; name's record.
; ---------------------------------------------------------------------------
name_find:
        push    rbx
        push    rdi
        push    r12
        mov     r12d, ecx
        mov     eax, 5381
        xor     edx, edx
.hash:
        cmp     edx, r12d
        jae     .hashed
        movzx   r8d, byte [rsi + rdx]
        imul    eax, eax, 33
        add     eax, r8d
        inc     edx
        jmp     .hash
.hashed:
        and     eax, HASH_SIZE - 1
        lea     rbx, [NameHash]
        lea     rbx, [rbx + rax * 8]
        mov     rax, [rbx]
.look:
        test    rax, rax
        jz      .new
        cmp     [rax + N.Len], r12d
        jne     .other
        xor     edx, edx
.same:
        cmp     edx, r12d
        jae     .out
        mov     r8b, [rax + rdx + N.Text]
        cmp     r8b, [rsi + rdx]
        jne     .other
        inc     edx
        jmp     .same
.other:
        mov     rax, [rax + N.Next]
        jmp     .look
.new:
        mov     ecx, r12d
        add     ecx, N.Text + 1
        call    arena
        mov     rdx, [rbx]
        mov     [rax + N.Next], rdx
        mov     [rbx], rax
        mov     [rax + N.Len], r12d
        lea     rdi, [rax + N.Text]
        mov     ecx, r12d
        push    rsi
        rep     movsb
        pop     rsi
.out:
        mov     ecx, r12d
        pop     r12
        pop     rdi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; names_init: put the keywords and the built-in functions into the names.
; ---------------------------------------------------------------------------
names_init:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        lea     rdi, [NameHash]
        xor     eax, eax
        mov     ecx, HASH_SIZE
        rep     stosq
        lea     rsi, [Keywords]
        xor     r12d, r12d
.keyword:
        cmp     byte [rsi], 0
        je      .functions
        inc     r12d
        call    .length
        call    name_find
        mov     [rax + N.Kw], r12d
        add     rsi, rcx
        mov     edx, [rsi + 1]
        mov     [rax + N.Stmt], edx
        add     rsi, 5
        jmp     .keyword
.functions:
        lea     rsi, [Functions]
.function:
        cmp     byte [rsi], 0
        je      .done
        call    .length
        call    name_find
        lea     rsi, [rsi + rcx + 1]    ; RSI = the function's record
        cmp     byte [rsi], 0
        jne     .with_dollar
        mov     [rax + N.Fn], rsi
        jmp     .next
.with_dollar:
        mov     [rax + N.FnS], rsi
.next:
        add     rsi, FN_SIZE
        jmp     .function
.done:
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; .length: RSI = a string -> ECX = its length
.length:
        xor     ecx, ecx
.count:
        cmp     byte [rsi + rcx], 0
        je      .counted
        inc     ecx
        jmp     .count
.counted:
        ret

; ---------------------------------------------------------------------------
; lex_text: RCX = a file's text (a 0 at its end), EDX = the file's number.
;
; While it runs: RSI = where we are in the text, RDI = the next token,
; R12 = the line's number (and the file's, in the top byte), R13 = where
; the line starts, R14 = 1 until the line has a token.
; ---------------------------------------------------------------------------
lex_text:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rsi, rcx
        mov     r12d, edx
        shl     r12d, 24
        mov     rdi, [TokNext]
.line:
        inc     r12d
        mov     r13, rsi
        mov     r14d, 1
        call    tokens_room
.next:
        movzx   eax, byte [rsi]
        cmp     al, ' '
        je      .skip
        cmp     al, 9
        je      .skip
        mov     rbx, rsi                ; RBX = where this token starts
        mov     byte [rdi + T.First], r14b
        test    al, al
        jz      .end_text
        cmp     al, 26
        je      .end_text
        cmp     al, 13
        je      .cr
        cmp     al, 10
        je      .lf
        cmp     al, '"'
        je      .string
        cmp     al, 39
        je      .comment
        cmp     al, '&'
        je      .radix
        cmp     al, '_'
        je      .underscore
        call    is_digit
        jnc     .number
        call    is_letter
        jnc     .word
        cmp     al, '.'
        jne     .operator
        mov     al, [rsi + 1]
        call    is_digit
        jnc     .number
        mov     al, '.'
        jmp     .operator
.skip:
        inc     rsi
        jmp     .next
.cr:
        cmp     byte [rsi + 1], 10
        jne     .lf
        inc     rsi
.lf:
        inc     rsi
        mov     byte [rdi + T.Kind], TK_EOL
        call    .emit
        jmp     .line
.end_text:
        mov     byte [rdi + T.Kind], TK_EOL
        call    .emit
        mov     [TokNext], rdi
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; .emit: the token at RDI is filled in, apart from its place: on to the next.
.emit:
        xor     r14d, r14d
        mov     [rdi + T.Line], r12d
        mov     rax, rbx
        sub     rax, r13
        inc     eax
        mov     [rdi + T.Col], ax
        mov     rax, rsi
        sub     rax, rbx
        mov     [rdi + T.Len], ax
        mov     [rdi + T.Pos], rbx
        add     rdi, T_SIZE
        mov     qword [rdi], 0
        ret

; --- an underscore: a name, or the line goes on below
.underscore:
        lea     rdx, [rsi + 1]
.blank:
        mov     al, [rdx]
        inc     rdx
        cmp     al, ' '
        je      .blank
        cmp     al, 9
        je      .blank
        cmp     al, 13
        je      .continued
        cmp     al, 10
        je      .continued_lf
        jmp     .word
.continued:
        cmp     byte [rdx], 10
        jne     .continued_lf
        inc     rdx
.continued_lf:
        mov     rsi, rdx
        inc     r12d
        mov     r13, rsi
        call    tokens_room
        jmp     .next

; --- a word
.word:
        lea     rdx, [WordBuf]
        xor     ecx, ecx
.letter:
        mov     al, [rsi]
        call    is_letter
        jnc     .keep
        call    is_digit
        jnc     .keep
        cmp     al, '_'
        je      .keep
        cmp     al, '.'
        jne     .word_end
        test    ecx, ecx
        jz      .word_end
.keep:
        cmp     al, 'a'
        jb      .upper
        cmp     al, 'z'
        ja      .upper
        sub     al, 32
.upper:
        cmp     ecx, 80
        jae     .too_long
        mov     [rdx + rcx], al
        inc     ecx
.too_long:
        inc     rsi
        jmp     .letter
.word_end:
        push    rsi
        lea     rsi, [WordBuf]
        call    name_find
        pop     rsi
        mov     byte [rdi + T.Kind], TK_NAME
        mov     [rdi + T.Val], rax
        mov     dl, [rsi]               ; a suffix?
        mov     ecx, T_STR
        cmp     dl, '$'
        je      .suffix
        ; (After a keyword they aren't suffixes: PRINT#1.)
        mov     ecx, [rax + N.Kw]
        test    ecx, ecx
        jz      .name_suffix
        cmp     ecx, K_SOFT
        jb      .no_suffix
.name_suffix:
        mov     ecx, T_INT
        cmp     dl, '%'
        je      .suffix
        inc     ecx
        cmp     dl, '&'
        je      .suffix
        inc     ecx
        cmp     dl, '!'
        je      .suffix
        inc     ecx
        cmp     dl, '#'
        je      .suffix
.no_suffix:
        mov     ecx, [rax + N.Kw]
        mov     [rdi + T.Kw], cx
        cmp     ecx, K_REM
        je      .rem
        cmp     ecx, K_DATA
        je      .data
        call    .emit
        jmp     .next
.suffix:
        inc     rsi
        mov     [rdi + T.Sub], cl
        cmp     dl, '$'                 ; MID$ can start a statement
        jne     .suffixed
        cmp     dword [rax + N.Kw], K_MID
        jne     .suffixed
        mov     word [rdi + T.Kw], K_MID
.suffixed:
        call    .emit
        jmp     .next

; --- a comment: only $INCLUDE, $DYNAMIC and $STATIC matter
.rem:
        mov     qword [rdi], 0          ; (REM itself isn't a token)
        dec     rsi
.comment:
        inc     rsi
        mov     al, [rsi]
        cmp     al, ' '
        je      .comment
        cmp     al, 9
        je      .comment
        cmp     al, '$'
        jne     .comment_skip
        lea     rdx, [w_dynamic]
        call    .meta
        jnc     .dynamic
        lea     rdx, [w_static]
        call    .meta
        jnc     .static
        lea     rdx, [w_include]
        call    .meta
        jnc     .include
.comment_skip:
        mov     al, [rsi]
        test    al, al
        jz      .next
        cmp     al, 13
        je      .next
        cmp     al, 10
        je      .next
        inc     rsi
        jmp     .comment_skip
.dynamic:
        mov     byte [rdi + T.Sub], 1
        jmp     .meta_token
.static:
        mov     byte [rdi + T.Sub], 0
.meta_token:
        mov     byte [rdi + T.Kind], TK_META
        call    .emit
        mov     byte [rdi + T.Kind], TK_EOL     ; (a statement of its own)
        call    .emit
        mov     r14d, 1
        jmp     .comment_skip
; .meta: does the text at RSI + 1 start with the word at RDX? Then RAX = past it.
.meta:
        lea     rax, [rsi + 1]
.meta_next:
        mov     cl, [rdx]
        test    cl, cl
        jz      .meta_yes
        mov     r8b, [rax]
        cmp     r8b, 'a'
        jb      .meta_upper
        sub     r8b, 32
.meta_upper:
        cmp     cl, r8b
        jne     .meta_no
        inc     rax
        inc     rdx
        jmp     .meta_next
.meta_yes:
        clc
        ret
.meta_no:
        stc
        ret
.include:
        ; '$INCLUDE: 'FILE.BI'
.include_skip:
        mov     cl, [rax]
        inc     rax
        cmp     cl, 39
        je      .include_name
        test    cl, cl
        jz      .comment_skip
        cmp     cl, 13
        je      .comment_skip
        jmp     .include_skip
.include_name:
        mov     rsi, rax
        lea     rdx, [PathBuf]
        xor     ecx, ecx
.include_char:
        mov     al, [rsi]
        cmp     al, 39
        je      .include_have
        cmp     al, 32
        jb      .include_have
        inc     rsi
        cmp     al, '\'
        jne     .include_keep
        mov     al, '/'
.include_keep:
        cmp     ecx, PATH_MAX
        jae     .include_char
        mov     [rdx + rcx], al
        inc     ecx
        jmp     .include_char
.include_have:
        mov     byte [rdx + rcx], 0
        mov     [TokNext], rdi
        mov     [ErrLine], r12d
        mov     dword [ErrCol], 1
        push    rsi
        call    load_include            ; RAX = the text, EDX = its number
        mov     rcx, rax
        call    lex_text
        pop     rsi
        mov     rdi, [TokNext]
        mov     qword [rdi], 0
        mov     r14d, 1
        call    tokens_room
        jmp     .comment_skip

; --- a string
.string:
        inc     rsi
        mov     rdx, rsi
.string_next:
        mov     al, [rsi]
        cmp     al, '"'
        je      .string_end
        test    al, al
        jz      .string_end
        cmp     al, 13
        je      .string_end
        cmp     al, 10
        je      .string_end
        inc     rsi
        jmp     .string_next
.string_end:
        mov     rcx, rsi
        sub     rcx, rdx
        call    literal                 ; RDX = characters, RCX = how many
        mov     [rdi + T.Val], rax
        mov     byte [rdi + T.Kind], TK_STR
        cmp     byte [rsi], '"'
        jne     .string_done
        inc     rsi
.string_done:
        call    .emit
        jmp     .next

; --- &H and &O
.radix:
        mov     al, [rsi + 1]
        and     al, not 32
        mov     ecx, 4                  ; bits for each digit
        cmp     al, 'H'
        je      .radix_go
        mov     ecx, 3
        cmp     al, 'O'
        je      .radix_go
        mov     al, [rsi + 1]
        call    is_digit
        mov     al, '&'
        jc      .operator
        dec     rsi
.radix_go:
        add     rsi, 2
        xor     edx, edx
.radix_next:
        mov     al, [rsi]
        call    is_digit
        jnc     .radix_digit
        or      al, 32
        cmp     al, 'a'
        jb      .radix_end
        cmp     al, 'f'
        ja      .radix_end
        sub     al, 'a' - 10 - '0'
.radix_digit:
        sub     al, '0'
        movzx   eax, al
        mov     r8d, 1
        shl     r8d, cl
        cmp     eax, r8d
        jae     .radix_end
        shl     rdx, cl
        or      rdx, rax
        inc     rsi
        jmp     .radix_next
.radix_end:
        mov     eax, TK_LNG
        cmp     byte [rsi], '&'
        jne     .radix_percent
        inc     rsi
        movsxd  rdx, edx
        jmp     .radix_have
.radix_percent:
        cmp     byte [rsi], '%'
        jne     .radix_size
        inc     rsi
        jmp     .radix_int
.radix_size:
        cmp     rdx, 0xFFFF
        ja      .radix_long
.radix_int:
        mov     eax, TK_INT
        movsx   rdx, dx
        jmp     .radix_have
.radix_long:
        movsxd  rdx, edx
.radix_have:
        mov     [rdi + T.Kind], al
        mov     [rdi + T.Val], rdx
        call    .emit
        jmp     .next

; --- a number. R8 = digits, R9 = 1 a point or an E, 2 a D; R10 = digits
; that count (not the zeros in front).
.number:
        xor     r9d, r9d
        xor     r10d, r10d
        lea     rdx, [WordBuf]
        xor     ecx, ecx
.digit:
        mov     al, [rsi]
        cmp     al, '.'
        je      .point
        call    is_digit
        jc      .digits_done
        cmp     al, '0'
        jne     .counts
        test    r10d, r10d
        jz      .digit_keep
.counts:
        inc     r10d
.digit_keep:
        call    .number_char
        jmp     .digit
.point:
        test    r9d, r9d
        jnz     .digits_done
        mov     r9d, 1
        call    .number_char
        jmp     .digit
.digits_done:
        mov     r8b, al
        or      al, 32
        cmp     al, 'e'
        je      .exponent
        cmp     al, 'd'
        jne     .number_suffix
.exponent:
        mov     r11, rsi                ; only if a number follows
        inc     r11
        mov     al, [r11]
        cmp     al, '+'
        je      .exp_sign
        cmp     al, '-'
        jne     .exp_digit
.exp_sign:
        inc     r11
        mov     al, [r11]
.exp_digit:
        call    is_digit
        jc      .number_suffix
        or      r9d, 1
        and     r8b, not 32
        cmp     r8b, 'D'
        jne     .exp_copy
        or      r9d, 2
.exp_copy:
        mov     al, 'E'
        call    .number_char
        mov     al, [rsi]
        cmp     al, '+'
        je      .exp_first
        cmp     al, '-'
        jne     .exp_next
.exp_first:
        call    .number_char
.exp_next:
        mov     al, [rsi]
        call    is_digit
        jc      .number_suffix
        call    .number_char
        jmp     .exp_next
.number_char:
        cmp     ecx, 120
        jae     .number_cut
        mov     [rdx + rcx], al
        inc     ecx
.number_cut:
        inc     rsi
        ret
.number_suffix:
        mov     byte [rdx + rcx], 0
        push    rsi
        push    r9
        push    r10
        mov     rsi, rdx
        call    text_to_double          ; XMM0 = the number
        pop     r10
        pop     r9
        pop     rsi
        mov     al, [rsi]
        mov     ecx, TK_INT
        cmp     al, '%'
        je      .typed
        inc     ecx
        cmp     al, '&'
        je      .typed
        inc     ecx
        cmp     al, '!'
        je      .typed
        inc     ecx
        cmp     al, '#'
        je      .typed
        test    r9d, 2
        jnz     .number_have            ; a D: DOUBLE
        test    r9d, 1
        jnz     .by_digits
        mov     ecx, TK_INT
        cvttsd2si rax, xmm0
        cmp     r10d, 18
        ja      .by_digits
        cmp     rax, 32767
        jbe     .number_have
        inc     ecx
        mov     edx, 2147483647
        cmp     rax, rdx
        jbe     .number_have
.by_digits:
        mov     ecx, TK_SNG
        cmp     r10d, 7
        jbe     .number_have
        mov     ecx, TK_DBL
        jmp     .number_have
.typed:
        inc     rsi
.number_have:
        mov     [rdi + T.Kind], cl
        cmp     ecx, TK_SNG
        je      .number_single
        ja      .number_double
        cvtsd2si rax, xmm0
        mov     [rdi + T.Val], rax
        jmp     .number_done
.number_single:
        cvtsd2ss xmm0, xmm0
        movd    eax, xmm0
        mov     [rdi + T.Val], rax
        jmp     .number_done
.number_double:
        movsd   [rdi + T.Val], xmm0
.number_done:
        call    .emit
        jmp     .next

; --- an operator
.operator:
        inc     rsi
        cmp     al, '?'
        je      .print
        mov     ah, [rsi]
        cmp     ax, '<='
        je      .le
        cmp     ax, '=<'
        je      .le
        cmp     ax, '>='
        je      .ge
        cmp     ax, '=>'
        je      .ge
        cmp     ax, '<>'
        je      .ne
        cmp     ax, '><'
        je      .ne
.operator_have:
        mov     byte [rdi + T.Kind], TK_OP
        mov     [rdi + T.Sub], al
        call    .emit
        jmp     .next
.le:
        mov     al, OP_LE
        inc     rsi
        jmp     .operator_have
.ge:
        mov     al, OP_GE
        inc     rsi
        jmp     .operator_have
.ne:
        mov     al, OP_NE
        inc     rsi
        jmp     .operator_have
.print:
        push    rsi
        lea     rsi, [w_print]
        mov     ecx, 5
        call    name_find
        pop     rsi
        mov     byte [rdi + T.Kind], TK_NAME
        mov     [rdi + T.Val], rax
        mov     word [rdi + T.Kw], K_PRINT
        call    .emit
        jmp     .next

; --- DATA: everything up to the end of the line
.data:
        mov     r15, rdi
.data_item:
        mov     al, [rsi]
        cmp     al, ' '
        je      .data_blank
        cmp     al, 9
        jne     .data_start
.data_blank:
        inc     rsi
        jmp     .data_item
.data_start:
        cmp     al, '"'
        je      .data_quoted
        mov     rdx, rsi
.data_char:
        mov     al, [rsi]
        cmp     al, ','
        je      .data_end
        cmp     al, 26
        je      .data_end
        cmp     al, 13
        je      .data_end
        cmp     al, 10
        je      .data_end
        test    al, al
        jz      .data_end
        inc     rsi
        jmp     .data_char
.data_end:
        mov     rcx, rsi
.data_trim:
        cmp     rcx, rdx
        jbe     .data_trimmed
        cmp     byte [rcx - 1], ' '
        je      .data_shorter
        cmp     byte [rcx - 1], 9
        jne     .data_trimmed
.data_shorter:
        dec     rcx
        jmp     .data_trim
.data_trimmed:
        sub     rcx, rdx
        xor     r8d, r8d
        call    data_add
        jmp     .data_next
.data_quoted:
        inc     rsi
        mov     rdx, rsi
.data_quote:
        mov     al, [rsi]
        cmp     al, '"'
        je      .data_unquote
        cmp     al, 13
        je      .data_unquote
        cmp     al, 10
        je      .data_unquote
        test    al, al
        jz      .data_unquote
        inc     rsi
        jmp     .data_quote
.data_unquote:
        mov     rcx, rsi
        sub     rcx, rdx
        mov     r8d, 1
        call    data_add
        cmp     byte [rsi], '"'
        jne     .data_next
        inc     rsi
.data_next:
        mov     al, [rsi]               ; on to the comma
        cmp     al, ','
        je      .data_comma
        cmp     al, 26
        je      .data_done
        cmp     al, 13
        je      .data_done
        cmp     al, 10
        je      .data_done
        test    al, al
        jz      .data_done
        inc     rsi
        jmp     .data_next
.data_comma:
        inc     rsi
        jmp     .data_item
.data_done:
        mov     rdi, r15
        mov     byte [rdi + T.Kind], TK_DATA
        mov     word [rdi + T.Kw], 0
        mov     eax, [DataCount]
        mov     [rdi + T.Val], rax
        call    .emit
        jmp     .next

; data_add: RDX = characters, RCX = how many, R8 = 1 in quotes: one more item.
; (An item is 16 bytes: the string, and whether it was in quotes.)
data_add:
        push    rsi
        push    rdi
        push    r8
        call    literal
        pop     r8
        mov     rsi, rax
        mov     eax, [DataCount]
        cmp     eax, [DataRoom]
        jb      .room
        mov     edx, [DataRoom]
        add     edx, edx
        add     edx, 256
        mov     [DataRoom], edx
        shl     rdx, 4
        push    r8
        cmp     qword [DataTab], 0
        jne     .grow
        sys     DOS_ALLOC, rdx
        jmp     .got
.grow:
        sys     DOS_RESIZE, [DataTab], rdx
.got:
        pop     r8
        jc      out_of_memory
        mov     [DataTab], rax
.room:
        mov     eax, [DataCount]
        inc     dword [DataCount]
        shl     rax, 4
        add     rax, [DataTab]
        mov     [rax], rsi
        mov     [rax + 8], r8
        pop     rdi
        pop     rsi
        ret

; literal: RDX = characters, RCX = how many -> RAX = a string that stays.
literal:
        push    rsi
        push    rdi
        mov     rsi, rdx
        mov     rdi, rcx
        add     rcx, STR_TEXT + 1
        call    arena
        mov     dword [rax + STR.Ref], 0x40000000
        mov     [rax + STR.Len], edi
        mov     rcx, rdi
        lea     rdi, [rax + STR_TEXT]
        rep     movsb
        pop     rdi
        pop     rsi
        ret

; tokens_room: make sure there's room for the tokens of the line at RSI.
; RDI = the next token; it may move.
tokens_room:
        mov     rcx, rsi
.length:
        mov     al, [rcx]
        inc     rcx
        test    al, al
        jz      .have
        cmp     al, 10
        jne     .length
.have:
        sub     rcx, rsi
        add     rcx, 8
        shl     rcx, 5                  ; (T_SIZE)
        add     rcx, rdi
        cmp     rcx, [TokEnd]
        jbe     .out
        mov     rdx, [TokEnd]
        sub     rdx, [Tokens]
        add     rdx, rdx
        sub     rcx, [Tokens]
        cmp     rdx, rcx
        jae     .size
        mov     rdx, rcx
.size:
        push    rdx
        sys     DOS_RESIZE, [Tokens], rdx
        pop     rdx
        jc      out_of_memory
        sub     rdi, [Tokens]
        add     rdi, rax
        mov     [Tokens], rax
        add     rdx, rax
        mov     [TokEnd], rdx
.out:
        mov     qword [rdi], 0
        ret

; is_digit, is_letter: AL = a character -> carry clear if it is. (Change
; nothing.)
is_digit:
        cmp     al, '0'
        jb      .no
        cmp     al, '9' + 1
        cmc
        ret
.no:
        stc
        ret
is_letter:
        push    rax
        or      al, 32
        cmp     al, 'a'
        jb      .no
        cmp     al, 'z' + 1
        cmc
        pop     rax
        ret
.no:
        pop     rax
        stc
        ret

w_dynamic       db      'DYNAMIC', 0
w_static        db      'STATIC', 0
w_include       db      'INCLUDE', 0
w_print         db      'PRINT'
