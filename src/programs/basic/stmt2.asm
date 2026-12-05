; ===========================================================================
; SP-DOS - programs\basic\stmt2.asm
;
; More statements: PRINT, INPUT, DATA, files, the screen, graphics, sound.
; The same rules as in stmt.asm: RBX is past the statement's first word.
; ===========================================================================

; --- PRINT, LPRINT, WRITE --------------------------------------------------
; print_to: #n, or the screen.
print_to:
        cmp     word [rbx + T.Kind], TK_OP + '#' * 256
        je      .file
        op      op_to_screen
        ret
.file:
        add     rbx, T_SIZE
        call    expr_dbl
        op      op_to_file
        call    at_end
        jnc     need_comma
        ret

st_print:
        call    print_to
        cmp     word [rbx + T.Kw], K_USING
        je      .using
.item:
        call    at_end
        jc      .newline
        cmp     byte [rbx + T.Kind], TK_OP
        jne     .value
        mov     al, [rbx + T.Sub]
        cmp     al, ';'
        je      .semicolon
        cmp     al, ','
        jne     .value
        add     rbx, T_SIZE
        op      op_print_comma
        jmp     .after_mark
.semicolon:
        add     rbx, T_SIZE
.after_mark:
        call    at_end
        jnc     .item
        ret                             ; it ended in ; or , so no new line
.value:
        movzx   eax, word [rbx + T.Kw]
        cmp     eax, K_TAB
        je      .tab
        cmp     eax, K_SPC
        je      .spc
.expr:
        call    expr
        lea     rcx, [PrintOps]
        cmp     al, T_REC
        je      .record
        movzx   eax, al
        mov     eax, [rcx + rax * 4]
        emit    eax
        jmp     .item
.record:
        cerr    "Type mismatch: a whole TYPE variable can't be printed"
.tab:
        mov     eax, op_tab - SpxFile
        jmp     .function
.spc:
        mov     eax, op_spc - SpxFile
.function:
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + '(' * 256
        jne     .expr
        push    rax
        add     rbx, T_SIZE * 2
        call    expr_dbl
        call    need_close
        pop     rax
        emit    eax
        jmp     .item
.newline:
        op      op_print_line
        ret

        ; PRINT USING "format"; values. All of them go on the stack first,
        ; and then one operation prints them.
.using:
        add     rbx, T_SIZE
        call    expr_str
        call    mark
        push    0                       ; how many values
        push    0                       ; [rsp] = 1: no new line at the end
        lea     rsi, [UsingTypes]
.using_item:
        call    at_end
        jc      .using_end
        mov     qword [rsp], 0
        push    rsi
        call    expr
        pop     rsi
        cmp     al, T_STR
        ja      .record
        mov     ecx, [rsp + 8]
        cmp     ecx, 60
        jae     .using_many
        lea     rsi, [UsingTypes]
        mov     [rsi + rcx], al
        inc     dword [rsp + 8]
        mov     al, [rbx + T.Sub]
        cmp     byte [rbx + T.Kind], TK_OP
        jne     .using_item
        cmp     al, ';'
        je      .using_mark
        cmp     al, ','
        jne     .using_item
.using_mark:
        add     rbx, T_SIZE
        mov     qword [rsp], 1
        jmp     .using_item
.using_many:
        cerr    'Too many values in PRINT USING'
.using_end:
        op      op_print_using
        mov     ecx, [rsp + 8]
        emit    ecx
        lea     rsi, [UsingTypes]
        xor     edx, edx
.using_type:
        cmp     edx, ecx
        jae     .using_out
        movzx   eax, byte [rsi + rdx]
        emit    eax
        inc     edx
        jmp     .using_type
.using_out:
        pop     rax
        pop     rcx
        test    eax, eax
        jz      .newline
        ret

; mark: past a ; or a , (between USING's format and its values).
mark:
        cmp     byte [rbx + T.Kind], TK_OP
        jne     .no
        cmp     byte [rbx + T.Sub], ';'
        je      .yes
        cmp     byte [rbx + T.Sub], ','
        je      .yes
.no:
        cerr    'Expected: ;'
.yes:
        add     rbx, T_SIZE
        ret

st_write:
        call    print_to
        call    at_end
        jc      .line
.item:
        call    expr
        cmp     al, T_STR
        ja      st_print.record
        op      op_write
        mov     edx, eax
        emit    edx
        push    r12
        emit    0
        cmp     byte [rbx + T.Kind], TK_OP
        jne     .last
        cmp     byte [rbx + T.Sub], ','
        je      .more
        cmp     byte [rbx + T.Sub], ';'
        jne     .last
.more:
        add     rbx, T_SIZE
        pop     rcx
        mov     dword [rcx], 1          ; a comma after it
        jmp     .item
.last:
        pop     rcx
.line:
        op      op_print_line
        ret

; --- INPUT, LINE INPUT -----------------------------------------------------
st_line:
        cmp     word [rbx + T.Kw], K_INPUT
        jne     gfx_line
        add     rbx, T_SIZE
        mov     byte [InputLine], 1
        jmp     st_input.any
st_input:
        mov     byte [InputLine], 0
.any:
        mov     byte [InputStay], 0
        cmp     word [rbx + T.Kind], TK_OP + '#' * 256
        je      .file
        cmp     word [rbx + T.Kind], TK_OP + ';' * 256
        jne     .prompt
        mov     byte [InputStay], 1
        add     rbx, T_SIZE
.prompt:
        mov     esi, 1                  ; ESI = 1: a question mark
        cmp     byte [rbx + T.Kind], TK_STR
        je      .has_prompt
        op      op_empty
        jmp     .ask
.has_prompt:
        push    rsi
        call    primary
        pop     rsi
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        jne     .semicolon
        xor     esi, esi
.semicolon:
        call    mark
.ask:
        cmp     byte [InputLine], 0
        jne     .line
        ; The types of the variables come first, so that a wrong answer can
        ; be asked for again before any of them changes.
        op      op_input
        emit    esi
        movzx   ecx, byte [InputStay]
        emit    ecx
        push    r12
        emit    0                       ; how many
        push    rbx
        push    r12
.type:
        call    lvalue_type
        mov     rcx, [rsp + 16]
        inc     dword [rcx]
        mov     edx, [rcx]
        mov     [rcx + rdx * 4], eax    ; (over whatever lvalue_type made)
        lea     rcx, [rcx + rdx * 4 + 4]
        mov     [rsp], rcx
        mov     r12, rcx
        call    accept_comma
        jnc     .type
        pop     r12
        pop     rbx
        pop     rax
        push    0
.target:
        call    lvalue
        call    lv_before
        push    rax
        push    rcx
        push    rdx
        op      op_input_value
        mov     ecx, [rsp + 24]
        inc     dword [rsp + 24]
        emit    ecx
        call    .value_type
        emit    r8d
        pop     rdx
        pop     rcx
        pop     rax
        call    lv_assign
        call    accept_comma
        jnc     .target
        pop     rax
        ret
; .value_type: EAX = a variable's type -> R8D = STRING or DOUBLE
.value_type:
        mov     r8d, T_STR
        cmp     al, T_STR
        jae     .typed
        mov     r8d, T_DBL
.typed:
        ret
.line:
        op      op_line_input
        movzx   ecx, byte [InputStay]
        emit    ecx
.store_line:
        ; The line is on the stack already: put the address under it.
        call    lvalue
        cmp     al, T_STR
        jb      need_string
        cmp     al, T_REC
        je      need_string
        cmp     al, T_FIX
        jae     .line_swap
        cmp     edx, LV_STACK
        jne     .line_store
.line_swap:
        call    lv_addr
        op      op_exchange
        mov     edx, LV_STACK
.line_store:
        mov     r8d, T_STR
        jmp     lv_assign
.file:
        add     rbx, T_SIZE
        call    expr_dbl
        op      op_from_file
        call    need_comma
        cmp     byte [InputLine], 0
        jne     .file_line
.file_target:
        call    lvalue
        cmp     al, T_REC
        je      st_print.record
        call    lv_before
        push    rax
        push    rcx
        push    rdx
        call    .value_type
        cmp     r8d, T_STR
        je      .file_string
        op      op_file_number
        jmp     .file_store
.file_string:
        op      op_file_string
.file_store:
        pop     rdx
        pop     rcx
        pop     rax
        call    lv_assign
        call    accept_comma
        jnc     .file_target
        ret
.file_line:
        op      op_file_line
        jmp     .store_line

; lvalue_type: like lvalue, but only for its type (the code is thrown away by
; the caller).
lvalue_type:
        call    lvalue
        cmp     al, T_REC
        je      st_print.record
        call    st_input.value_type
        mov     eax, r8d
        ret

; --- READ, RESTORE ---------------------------------------------------------
st_read:
        call    lvalue
        cmp     al, T_REC
        je      st_print.record
        call    lv_before
        push    rax
        push    rcx
        push    rdx
        call    st_input.value_type
        cmp     r8d, T_STR
        je      .string
        op      op_read_number
        jmp     .store
.string:
        op      op_read_string
.store:
        pop     rdx
        pop     rcx
        pop     rax
        call    lv_assign
        call    accept_comma
        jnc     st_read
        ret

st_restore:
        xor     esi, esi
        call    at_end
        jc      .have
        call    label_word
        mov     esi, [rax + N.Data]
        test    esi, esi
        jnz     .found
        sub     rbx, T_SIZE
        cerr    'Label not defined: %'
.found:
        dec     esi
.have:
        op      op_restore
        emit    esi
        ret

; --- OPEN, CLOSE, GET, PUT, FIELD, SEEK ------------------------------------
st_open:
        cmp     byte [rbx + T.Kind], TK_STR
        jne     .new
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + ',' * 256
        jne     .new
        ; OPEN "O", #1, "file", length
        mov     rax, [rbx + T.Val]
        movzx   esi, byte [rax + STR_TEXT]
        and     esi, not 32
        add     rbx, T_SIZE * 2
        push    rsi
        call    accept_hash
        call    expr_dbl
        call    need_comma
        call    expr_str
        op      op_exchange
        call    accept_comma
        jc      .no_length
        jmp     .length
.new:
        call    expr_str
        mov     esi, 'R'
        cmp     word [rbx + T.Kw], K_FOR
        jne     .access
        add     rbx, T_SIZE
        movzx   eax, word [rbx + T.Kw]
        add     rbx, T_SIZE
        mov     esi, 'I'
        cmp     eax, K_INPUT
        je      .access
        mov     esi, 'O'
        cmp     eax, K_OUTPUT
        je      .access
        mov     esi, 'A'
        cmp     eax, K_APPEND
        je      .access
        mov     esi, 'R'
        cmp     eax, K_RANDOM
        je      .access
        mov     esi, 'B'
        cmp     eax, K_BINARY
        je      .access
        sub     rbx, T_SIZE
        cerr    'Expected: INPUT, OUTPUT, APPEND, RANDOM or BINARY'
.access:
        ; ACCESS, SHARED and LOCK change nothing here.
        cmp     word [rbx + T.Kw], K_ACCESS
        je      .access_word
        cmp     word [rbx + T.Kw], K_LOCK
        je      .access_word
        cmp     word [rbx + T.Kw], K_READ
        je      .access_word
        cmp     word [rbx + T.Kw], K_WRITE
        je      .access_word
        cmp     word [rbx + T.Kw], K_SHARED
        jne     .as
.access_word:
        add     rbx, T_SIZE
        jmp     .access
.as:
        push    rsi
        cmp     word [rbx + T.Kw], K_AS
        jne     need_as
        add     rbx, T_SIZE
        call    accept_hash
        call    expr_dbl
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     .no_length
        mov     rax, [rbx + T.Val]
        cmp     dword [rax + N.Text], 'LEN'
        jne     .no_length
        add     rbx, T_SIZE
        call    need_equal
.length:
        call    expr_dbl
        jmp     .go
.no_length:
        op      op_missing
.go:
        pop     rsi
        op      op_open
        emit    esi
        ret

st_close:
        call    at_end
        jc      .all
.next:
        call    accept_hash
        call    expr_dbl
        op      op_close
        call    accept_comma
        jnc     .next
        ret
.all:
        op      op_close_all
        ret

st_get:
        call    is_coordinate
        jnc     gfx_get
        mov     eax, op_get_rec - SpxFile
        mov     ecx, op_get_var - SpxFile
        jmp     get_put
st_put:
        call    is_coordinate
        jnc     gfx_put
        mov     eax, op_put_rec - SpxFile
        mov     ecx, op_put_var - SpxFile
get_put:
        push    rax
        push    rcx
        call    accept_hash
        call    expr_dbl
        call    accept_comma
        jc      .no_place
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        je      .no_place
        call    expr_dbl
        jmp     .place
.no_place:
        op      op_missing
.place:
        call    accept_comma
        jc      .record
        call    lvalue
        call    lv_addr
        mov     esi, eax
        pop     rcx
        pop     rax
        emit    ecx
        emit    esi
        mov     eax, esi
        call    type_size
        emit    eax
        ret
.record:
        pop     rcx
        pop     rax
        emit    eax
        ret

; is_coordinate: carry clear if RBX is at ( or STEP: GET and PUT for graphics.
is_coordinate:
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        je      .yes
        cmp     word [rbx + T.Kw], K_STEP
        je      .yes
        stc
        ret
.yes:
        clc
        ret

st_field:
        call    accept_hash
        call    expr_dbl
        push    0
.next:
        call    accept_comma
        jc      .end
        call    expr_lng
        cmp     word [rbx + T.Kw], K_AS
        jne     need_as
        add     rbx, T_SIZE
        call    lvalue
        cmp     eax, T_STR
        je      .string
        cerr    'Type mismatch: FIELD needs string variables'
.string:
        call    lv_addr
        inc     dword [rsp]
        jmp     .next
.end:
        pop     rcx
        op      op_field
        emit    ecx
        ret

st_seek:
        call    accept_hash
        call    expr_dbl
        call    need_comma
        call    expr_dbl
        op      op_seek
        ret

; --- LSET, RSET, MID$ =, SWAP ----------------------------------------------
st_lset:
        mov     eax, op_lset - SpxFile
        jmp     set_string
st_rset:
        mov     eax, op_rset - SpxFile
set_string:
        push    rax
        call    string_twice
        push    rax
        call    need_equal
        call    expr_str
        pop     rax
        pop     rcx
        emit    ecx
        mov     edx, LV_STACK
        mov     r8d, T_STR
        jmp     lv_assign

; string_twice: a string variable: its address on the stack, and its value.
; EAX = its type.
string_twice:
        call    lvalue
        cmp     al, T_STR
        jb      need_string
        cmp     al, T_REC
        je      need_string
        call    lv_addr
        op      op_dup
        push    rax
        mov     edx, LV_STACK
        call    lv_load
        pop     rax
        ret

st_mid:
        call    need_open
        call    string_twice
        push    rax
        call    need_comma
        call    expr_dbl
        call    accept_comma
        jc      .no_length
        call    expr_dbl
        jmp     .close
.no_length:
        op      op_missing
.close:
        call    need_close
        call    need_equal
        call    expr_str
        op      op_mid_set
        pop     rax
        mov     edx, LV_STACK
        mov     r8d, T_STR
        jmp     lv_assign

st_swap:
        call    lvalue
        call    lv_addr
        push    rax
        call    need_comma
        call    lvalue
        call    lv_addr
        pop     rcx
        cmp     eax, ecx
        je      .same
        cerr    'Type mismatch: SWAP needs two variables of the same type'
.same:
        cmp     al, T_STR
        jne     .size
        mov     eax, 8
        jmp     .go
.size:
        call    type_size
.go:
        op      op_swap
        emit    eax
        ret

; ---------------------------------------------------------------------------
; numbers: numbers with commas between them, any of which may be left out;
; ECX = how many there can be. All of them are put on the stack, as DOUBLEs.
; ---------------------------------------------------------------------------
numbers:
        push    rcx
        call    at_end
        jc      .rest
.next:
        cmp     dword [rsp], 0
        je      .many
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        je      .left_out
        call    at_end
        jc      .rest
        call    expr_dbl
        jmp     .have
.left_out:
        op      op_missing
.have:
        dec     dword [rsp]
        call    accept_comma
        jnc     .next
.rest:
        cmp     dword [rsp], 0
        je      .out
        op      op_missing
        dec     dword [rsp]
        jmp     .rest
.out:
        pop     rcx
        ret
.many:
        cerr    'Too many arguments'

; A statement with up to so many numbers, and its operation.
macro number_statement name, count, routine
{
name:
        mov     ecx, count
        call    numbers
        op      routine
        ret
}
        number_statement st_cls, 1, op_cls
        number_statement st_color, 3, op_color
        number_statement st_locate, 5, op_locate
        number_statement st_screen, 4, op_screen_mode
        number_statement st_width, 2, op_width
        number_statement st_sleep, 1, op_sleep
        number_statement st_randomize, 1, op_randomize
        number_statement st_pcopy, 2, op_pcopy
        number_statement st_sound, 2, op_sound
        number_statement st_out, 2, op_out
        number_statement st_wait, 3, op_wait
        number_statement st_poke, 2, op_poke

st_beep:
        op      op_beep
        ret

st_clear:
        mov     ecx, 3
        call    numbers
        op      op_clear
        ret

st_run:
        call    at_end
        jnc     .no
        op      op_run
        ret
.no:
        cerr    "RUN with a file or a line isn't in SP Basic"

; A statement with one string.
macro string_statement name, routine
{
name:
        call    expr_str
        op      routine
        ret
}
        string_statement st_kill, op_kill
        string_statement st_chdir, op_chdir
        string_statement st_mkdir, op_mkdir
        string_statement st_rmdir, op_rmdir
        string_statement st_draw, op_draw
        string_statement st_play_string, op_play

st_play:
        movzx   eax, word [rbx + T.Kw]
        cmp     eax, K_ON
        je      .no
        cmp     eax, K_OFF
        je      .no
        cmp     eax, K_STOP
        jne     st_play_string
.no:
        cerr    "ON PLAY isn't in SP Basic"

st_files:
        call    at_end
        jc      .here
        call    expr_str
        op      op_files
        ret
.here:
        op      op_empty
        op      op_files
        ret

st_reset:
        op      op_close_all
        ret

st_shell:
        call    at_end
        jc      .plain
        call    expr_str
        op      op_shell
        ret
.plain:
        op      op_empty
        op      op_shell
        ret

st_name:
        call    expr_str
        cmp     word [rbx + T.Kw], K_AS
        jne     need_as
        add     rbx, T_SIZE
        call    expr_str
        op      op_name
        ret

st_bload:
        call    expr_str
        call    accept_comma
        jc      .no_place
        call    expr_dbl
        jmp     .go
.no_place:
        op      op_missing
.go:
        op      op_bload
        ret

st_bsave:
        call    expr_str
        call    need_comma
        call    expr_dbl
        call    need_comma
        call    expr_dbl
        op      op_bsave
        ret

st_key:
        movzx   eax, word [rbx + T.Kw]
        cmp     eax, K_ON
        je      .bar
        cmp     eax, K_OFF
        je      .bar
        cmp     eax, K_LIST
        je      .bar
        cmp     word [rbx + T.Kind], TK_OP + '(' * 256
        je      .state
        call    expr_dbl
        call    need_comma
        call    expr_str
        op      op_key_define
        ret
.bar:
        add     rbx, T_SIZE             ; there's no line of keys to show
        ret
.state:
        add     rbx, T_SIZE
        call    expr_dbl
        call    need_close
        call    event_state
        mov     esi, eax
        op      op_key_state
        emit    esi
        ret

st_unsupported:
        mov     rax, [rbx - T_SIZE + T.Val]
        mov     [ErrName], rax
        cerr    "% isn't in SP Basic"

; --- VIEW PRINT, PALETTE ---------------------------------------------------
st_view:
        cmp     word [rbx + T.Kw], K_PRINT
        jne     gfx_view
        add     rbx, T_SIZE
        call    at_end
        jc      .whole
        call    expr_dbl
        cmp     word [rbx + T.Kw], K_TO
        jne     st_for_to
        add     rbx, T_SIZE
        call    expr_dbl
        jmp     .go
.whole:
        op      op_missing
        op      op_missing
.go:
        op      op_view_print
        ret
st_for_to:
        cerr    'Expected: TO'

st_palette:
        cmp     word [rbx + T.Kw], K_USING
        je      .using
        mov     ecx, 2
        call    numbers
        op      op_palette
        ret
.using:
        add     rbx, T_SIZE
        call    element_addr
        mov     esi, eax
        op      op_palette_using
        emit    esi
        ret

; ---------------------------------------------------------------------------
; Graphics. coordinate: [STEP] (x, y): two DOUBLEs on the stack; EAX = 1 if
; STEP was there.
; ---------------------------------------------------------------------------
coordinate:
        push    0
        cmp     word [rbx + T.Kw], K_STEP
        jne     .open
        mov     dword [rsp], 1
        add     rbx, T_SIZE
.open:
        call    need_open
        call    expr_dbl
        call    need_comma
        call    expr_dbl
        call    need_close
        pop     rax
        ret

need_minus:
        cmp     word [rbx + T.Kind], TK_OP + '-' * 256
        jne     .no
        add     rbx, T_SIZE
        ret
.no:
        cerr    'Expected: -'

; optional: ", number" if it's there, with ECX of them at most.
optional:
        push    rcx
.next:
        cmp     dword [rsp], 0
        je      .out
        call    accept_comma
        jc      .missing
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        je      .missing
        call    at_end
        jc      .missing
        call    expr_dbl
        jmp     .have
.missing:
        op      op_missing
.have:
        dec     dword [rsp]
        jmp     .next
.out:
        pop     rcx
        ret

st_pset:
        mov     eax, op_pset - SpxFile
        jmp     pset_any
st_preset:
        mov     eax, op_preset - SpxFile
pset_any:
        push    rax
        call    coordinate
        push    rax
        mov     ecx, 1
        call    optional
        pop     rcx
        pop     rax
        emit    eax
        emit    ecx
        ret

; LINE [[STEP] (x, y)] - [STEP] (x, y) [, color] [, B or BF] [, style]
gfx_line:
        xor     esi, esi                ; 1 STEP, 2 STEP at the end, 4 no start,
        cmp     word [rbx + T.Kind], TK_OP + '-' * 256      ; 8 B, 16 BF
        jne     .start
        mov     esi, 4
        op      op_missing
        op      op_missing
        jmp     .minus
.start:
        call    coordinate
        mov     esi, eax
.minus:
        push    rsi
        call    need_minus
        call    coordinate
        shl     eax, 1
        or      [rsp], eax
        call    accept_comma
        jc      .no_color
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        je      .color_out
        call    expr_dbl
        jmp     .box
.no_color:
        op      op_missing
        jmp     .no_style
.color_out:
        op      op_missing
.box:
        call    accept_comma
        jc      .no_style
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        je      .style
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     .bad_box
        mov     rax, [rbx + T.Val]
        mov     ecx, 8
        cmp     word [rax + N.Text], 'B'
        je      .box_have
        mov     ecx, 16
        cmp     word [rax + N.Text], 'BF'
        jne     .bad_box
.box_have:
        or      [rsp], ecx
        add     rbx, T_SIZE
.style:
        call    accept_comma
        jc      .no_style
        call    expr_dbl
        jmp     .go
.bad_box:
        cerr    'Expected: B or BF'
.no_style:
        op      op_missing
.go:
        pop     rsi
        op      op_line
        emit    esi
        ret

; CIRCLE [STEP] (x, y), radius [, color, start, end, aspect]
st_circle:
        call    coordinate
        push    rax
        call    need_comma
        call    expr_dbl
        mov     ecx, 4
        call    optional
        pop     rcx
        op      op_circle
        emit    ecx
        ret

; PAINT [STEP] (x, y) [, color or tile$] [, border] [, background$]
st_paint:
        call    coordinate
        push    rax
        call    accept_comma
        jc      .none
        cmp     word [rbx + T.Kind], TK_OP + ',' * 256
        je      .none
        call    expr
        cmp     al, T_STR
        je      .tile
        mov     ecx, T_DBL
        call    convert
        jmp     .border
.tile:
        or      dword [rsp], 2
        jmp     .border
.none:
        op      op_missing
.border:
        mov     ecx, 1
        call    optional
        call    accept_comma
        jc      .go
        call    expr_str                ; (the background tile isn't used)
        op      op_drop_str
.go:
        pop     rcx
        op      op_paint
        emit    ecx
        ret

; VIEW [[SCREEN] (x, y)-(x, y) [, fill, border]]
gfx_view:
        mov     esi, 0
        cmp     word [rbx + T.Kw], K_SCREEN
        jne     .open
        add     rbx, T_SIZE
        inc     esi
.open:
        call    at_end
        jnc     .area
        op      op_view_off
        ret
.area:
        push    rsi
        call    coordinate
        call    need_minus
        call    coordinate
        mov     ecx, 2
        call    optional
        pop     rsi
        op      op_view
        emit    esi
        ret

; WINDOW [[SCREEN] (x, y)-(x, y)]
st_window:
        mov     esi, 0
        cmp     word [rbx + T.Kw], K_SCREEN
        jne     .open
        add     rbx, T_SIZE
        inc     esi
.open:
        call    at_end
        jnc     .area
        op      op_window_off
        ret
.area:
        push    rsi
        call    coordinate
        call    need_minus
        call    coordinate
        pop     rsi
        op      op_window
        emit    esi
        ret

; GET [STEP] (x, y)-[STEP] (x, y), array[(i)]
gfx_get:
        call    coordinate
        push    rax
        call    need_minus
        call    coordinate
        shl     eax, 1
        or      [rsp], eax
        call    need_comma
        call    element_addr
        pop     rcx
        op      op_gfx_get
        emit    ecx
        ret

; PUT [STEP] (x, y), array[(i)] [, PSET, PRESET, AND, OR or XOR]
gfx_put:
        call    coordinate
        push    rax
        call    need_comma
        call    element_addr
        mov     esi, 0
        call    accept_comma
        jc      .go
        movzx   eax, word [rbx + T.Kw]
        add     rbx, T_SIZE
        cmp     eax, K_XOR
        je      .go
        inc     esi
        cmp     eax, K_PSET
        je      .go
        inc     esi
        cmp     eax, K_PRESET
        je      .go
        inc     esi
        cmp     eax, K_AND
        je      .go
        inc     esi
        cmp     eax, K_OR
        je      .go
        sub     rbx, T_SIZE
        cerr    'Expected: PSET, PRESET, AND, OR or XOR'
.go:
        pop     rcx
        op      op_gfx_put
        emit    ecx
        emit    esi
        ret
