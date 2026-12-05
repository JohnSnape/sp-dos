; ===========================================================================
; SP-DOS - programs\spp\form.asm
;
; MESSAGE and PROMPT: text on an empty screen, centered from top to bottom.
; PROMPT waits for Enter or a function key, and variables marked UPPER, UPLOW
; or NUMERIC are fields to fill in.
;
;   MESSAGE item, item; item ...
;   PROMPT [PFKEY = &N] item, item; item ...
;
; A ; starts a new line. CENTER in front of a line centers it. BRIGHT, DIM
; and BLANK (not shown) go in front of an item.
; ===========================================================================

K_UP            = 0x01
K_DOWN          = 0x02
K_RIGHT         = 0x03
K_LEFT          = 0x04
K_HOME          = 0x05
K_END           = 0x06
K_DEL           = 0x08
K_F1            = 0x0B
K_F12           = 0x16
K_ESC           = 0x17

; An item of the form.
I.Line          = 0
I.Flags         = 8
I.Var           = 16                    ; a field: its variable
I.Text          = 24                    ; its text, and its length
I.Len           = 32
I.Width         = 40                    ; how wide it is on the screen
I.Max           = 48                    ; a field: the most characters
I.Col           = 56
I.Cur           = 64                    ; a field: where the cursor is
I_SIZE          = 72
ITEMS_MAX       = 200
LINES_MAX       = 128
FORM_TEXT       = 40000
IF_FIELD        = 1
IF_UPPER        = 2
IF_NUMERIC      = 4
IF_BRIGHT       = 8
IF_DIM          = 16
IF_BLANK        = 32
C_NORMAL        = 0x07
C_BRIGHT        = 0x0F
C_DIM           = 0x08
C_FIELD         = 0x1F
C_CURSOR        = 0x70

; ---------------------------------------------------------------------------
st_message:
        keep    rbx
        call    form_read
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        call    form_layout
        mov     rbx, -1                 ; no field is the one
        call    form_draw
        mov     rdx, [FormTop]          ; what comes next goes below it
        add     rdx, [FormLines]
        mov     rax, [Rows]
        dec     rax
        cmp     rdx, rax
        cmova   rdx, rax
        dos     DOS_GOTO, 0, rdx
        dos     DOS_COLOR, C_NORMAL
.out:
        give    rbx
        ret

; ---------------------------------------------------------------------------
st_prompt:
        keep    rbx, rsi, rdi, r12
        xor     r12d, r12d              ; R12 = PFKEY's variable
        lea     rcx, [w_pfkey]
        call    take_word
        jc      .read
        mov     ecx, '='
        call    need_op
        call    var_here
        mov     r12, rax
        mov     ecx, ','
        call    take_op
.read:
        call    form_read
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        call    form_layout
        mov     rbx, -1                 ; RBX = the field we're in
        call    next_field
.draw:
        call    form_draw
        mov     qword [FormWrong], 0
.key:
        dos     DOS_GETKEY
        movzx   edi, ax                 ; EDI = the character
        shr     eax, 16
        mov     esi, eax                ; ESI = the scan code
        cmp     esi, K_ESC
        je      .escape
        cmp     edi, 27
        je      .escape
        cmp     edi, 13
        je      .enter
        cmp     esi, K_F1
        jb      .edit
        cmp     esi, K_F12
        ja      .edit
        sub     esi, K_F1 - 1
        jmp     .accept
.enter:
        xor     esi, esi
        jmp     .accept
.edit:
        cmp     rbx, -1
        je      .key                    ; no fields: nothing to edit
        call    field_key
        jmp     .draw
.accept:
        call    check_fields            ; numbers must be numbers
        jc      .draw
        call    store_fields
        test    r12, r12
        jz      .clear
        mov     qword [Val1 + V.Type], V_INT
        mov     [Val1 + V.Num], rsi
        mov     rcx, r12
        lea     rdx, [Val1]
        call    var_store
.clear:
        dos     DOS_COLOR, C_NORMAL
        dos     DOS_CLEAR
.out:
        give    rbx, rsi, rdi, r12
        ret
.escape:
        dos     DOS_COLOR, C_NORMAL
        dos     DOS_CLEAR
        jmp     stopped

; ---------------------------------------------------------------------------
; form_read: the items, into FormItems and FormText.
; ---------------------------------------------------------------------------
form_read:
        keep    rbx, rsi, rdi, r12
        lea     rdi, [FormCenter]
        mov     ecx, LINES_MAX
        xor     eax, eax
        rep     stosb
        xor     esi, esi                ; RSI = the line
        xor     edi, edi                ; EDI = the flags for the next item
        xor     r12d, r12d              ; R12 = bytes of FormText in use
        mov     qword [FormCount], 0
.next:
        mov     ecx, ';'
        call    take_op
        jc      .not_line
        inc     rsi
        lea     rcx, [e_lines]
        cmp     rsi, LINES_MAX
        jae     fail
        jmp     .next
.not_line:
        mov     ecx, ','
        call    take_op
        jnc     .next
        mov     rax, [r15 + F.Type]
        cmp     rax, T_NAME
        je      .word
        cmp     rax, T_VAR
        je      .item
        cmp     rax, T_STR
        je      .item
        cmp     rax, T_NUM
        je      .item
        mov     ecx, '('
        call    is_op
        jnc     .item
        jmp     .end
.word:
        lea     rbx, [t_attributes]
.attribute:
        movzx   eax, byte [rbx]
        test    eax, eax
        jz      .end                    ; another word: the next statement
        lea     rcx, [rbx + 1]
        call    take_word
        jnc     .attribute_found
        add     rbx, 9
        jmp     .attribute
.attribute_found:
        movzx   eax, byte [rbx]
        cmp     eax, 0xFF               ; CENTER belongs to the line
        je      .center
        or      edi, eax
        jmp     .next
.center:
        lea     rax, [FormCenter]
        mov     byte [rax + rsi], 1
        jmp     .next

.item:
        mov     rax, [FormCount]
        lea     rcx, [e_items]
        cmp     rax, ITEMS_MAX
        jae     fail
        inc     qword [FormCount]
        imul    rbx, rax, I_SIZE
        lea     rax, [FormItems]
        add     rbx, rax                ; RBX = the item
        mov     [rbx + I.Line], rsi
        mov     [rbx + I.Flags], rdi
        mov     qword [rbx + I.Cur], 0
        lea     rax, [FormText]
        add     rax, r12
        mov     [rbx + I.Text], rax
        lea     rcx, [e_items]
        cmp     r12, FORM_TEXT - V_MAX - 8
        ja      fail
        test    edi, IF_FIELD
        jz      .text
        cmp     qword [r15 + F.Type], T_VAR
        lea     rcx, [e_field]
        jne     fail
        call    var_here
        mov     [rbx + I.Var], rax
        mov     rcx, [rax + R.Max]
        mov     [rbx + I.Max], rcx
        mov     [rbx + I.Width], rcx
        cmp     qword [rax + R.Type], V_INT
        jne     .load
        or      qword [rbx + I.Flags], IF_NUMERIC
.load:
        lea     rcx, [Val1]
        mov     rdx, rax
        call    var_load
        cmp     qword [Val1 + V.Type], V_INT
        jne     .load_text
        cmp     qword [Val1 + V.Num], 0 ; an INTEGER of 0 starts empty (and
        jne     .load_text              ; an empty field is 0)
        mov     qword [Val1 + V.Type], V_STR
        mov     qword [Val1 + V.Len], 0
        mov     byte [Val1 + V.Text], 0
.load_text:
        lea     rcx, [Val1]
        call    to_text
        mov     rax, [Val1 + V.Len]
        mov     [rbx + I.Len], rax
        add     r12, STR_MAX + 8
        jmp     .copy
.text:
        lea     rcx, [Val1]
        call    expr
        lea     rcx, [Val1]
        call    to_text
        mov     rax, [Val1 + V.Len]
        mov     [rbx + I.Len], rax
        mov     [rbx + I.Width], rax
        lea     r12, [r12 + rax + 1]
.copy:
        mov     rcx, [rbx + I.Text]
        lea     rdx, [Val1 + V.Text]
        call    str_copy
        xor     edi, edi
        jmp     .next
.end:
        mov     [FormLines], rsi
        test    edi, edi                ; an attribute, and then no item
        lea     rcx, [e_item]
        jnz     fail
        cmp     qword [FormCount], 0
        je      fail
        inc     qword [FormLines]
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; form_layout: which column each item starts in. There's a blank between two
; items if one of them has an attribute.
; ---------------------------------------------------------------------------
form_layout:
        keep    rbx, rsi, rdi, r12, r13
        call    scr_init
        mov     rax, [Rows]
        sub     rax, [FormLines]
        jns     .top
        xor     eax, eax
.top:
        shr     rax, 1
        mov     [FormTop], rax
        xor     esi, esi                ; RSI = an item
.line:
        cmp     rsi, [FormCount]
        jae     .out
        mov     rcx, rsi
        call    item_at
        mov     r12, [rax + I.Line]
        mov     r13, rsi                ; R13 = the line's first item
        xor     edi, edi                ; RDI = the column
        xor     ebx, ebx                ; RBX = the flags of the one before
.item:
        cmp     rsi, [FormCount]
        jae     .line_end
        mov     rcx, rsi
        call    item_at
        cmp     [rax + I.Line], r12
        jne     .line_end
        cmp     rsi, r13
        je      .no_gap
        or      rbx, [rax + I.Flags]
        jz      .no_gap
        inc     rdi
.no_gap:
        mov     rbx, [rax + I.Flags]
        mov     [rax + I.Col], rdi
        mov     rcx, [Cols]             ; a field as wide as there's room
        dec     rcx
        sub     rcx, rdi
        test    ebx, IF_FIELD
        jz      .place
        cmp     [rax + I.Width], rcx
        jle     .place
        mov     edx, 1
        cmp     rcx, 1
        cmovl   rcx, rdx
        mov     [rax + I.Width], rcx
.place:
        add     rdi, [rax + I.Width]
        inc     rsi
        jmp     .item
.line_end:
        lea     rax, [FormCenter]
        cmp     byte [rax + r12], 0
        je      .line
        mov     rdx, [Cols]             ; centered: move them all
        sub     rdx, rdi
        jle     .line
        shr     rdx, 1
.move:
        cmp     r13, rsi
        jae     .line
        mov     rcx, r13
        call    item_at
        add     [rax + I.Col], rdx
        inc     r13
        jmp     .move
.out:
        give    rbx, rsi, rdi, r12, r13
        ret

; item_at: RCX = an item's number. Returns RAX = its record. (Changes nothing
; else.)
item_at:
        imul    rax, rcx, I_SIZE
        push    rcx
        lea     rcx, [FormItems]
        add     rax, rcx
        pop     rcx
        ret

; ---------------------------------------------------------------------------
; form_draw: draw it. RBX = the field with the cursor in it, or -1.
; ---------------------------------------------------------------------------
form_draw:
        keep    rbx, rsi, rdi, r12, r13
        mov     ecx, C_NORMAL
        call    scr_clear
        xor     r12d, r12d
.next:
        cmp     r12, [FormCount]
        jae     .show
        mov     rcx, r12
        call    item_at
        mov     rsi, rax
        mov     rdi, [rsi + I.Line]
        add     rdi, [FormTop]          ; RDI = the row
        mov     rax, [rsi + I.Flags]
        test    eax, IF_FIELD
        jnz     .field
        test    eax, IF_BLANK
        jnz     .done
        mov     r9d, C_NORMAL
        test    eax, IF_DIM
        jz      .not_dim
        mov     r9d, C_DIM
.not_dim:
        test    eax, IF_BRIGHT
        jz      .text
        mov     r9d, C_BRIGHT
.text:
        mov     rcx, [rsi + I.Col]
        mov     rdx, rdi
        mov     r8, [rsi + I.Text]
        mov     r10, [rsi + I.Len]
        call    scr_text
.done:
        inc     r12
        jmp     .next

.field:
        ; The part of it that's shown starts at 0, or so far on that the
        ; cursor can be seen.
        xor     r13d, r13d
        cmp     r12, rbx
        jne     .from
        mov     r13, [rsi + I.Cur]
        sub     r13, [rsi + I.Width]
        inc     r13
        jns     .from
        xor     r13d, r13d
.from:
        mov     rcx, [rsi + I.Col]      ; first all blanks, then the text
        mov     rdx, rdi
        mov     r8d, C_FIELD * 256 + ' '
        mov     r10, [rsi + I.Width]
        call    scr_fill
        test    qword [rsi + I.Flags], IF_BLANK
        jnz     .cursor
        mov     rcx, [rsi + I.Col]
        mov     rdx, rdi
        mov     r8, [rsi + I.Text]
        add     r8, r13
        mov     r9d, C_FIELD
        mov     r10, [rsi + I.Width]
        call    scr_text
.cursor:
        cmp     r12, rbx
        jne     .done
        mov     rcx, [rsi + I.Cur]
        mov     rax, [rsi + I.Text]
        movzx   r8d, byte [rax + rcx]
        test    r8d, r8d
        jz      .blank
        test    qword [rsi + I.Flags], IF_BLANK
        jz      .cell
.blank:
        mov     r8d, ' '
.cell:
        or      r8d, C_CURSOR * 256
        sub     rcx, r13
        add     rcx, [rsi + I.Col]
        mov     rdx, rdi
        mov     [FormX], rcx
        mov     [FormY], rdx
        call    scr_put
        jmp     .done
.show:
        cmp     qword [FormWrong], 0
        je      .changes
        mov     rdx, [Rows]
        dec     rdx
        xor     ecx, ecx
        lea     r8, [t_wrong]
        mov     r9d, C_BRIGHT
        mov     r10d, 80
        call    scr_text
.changes:
        call    scr_show
        dos     DOS_COLOR, C_NORMAL
        cmp     rbx, -1
        je      .out
        dos     DOS_GOTO, [FormX], [FormY]
.out:
        give    rbx, rsi, rdi, r12, r13
        ret

; ---------------------------------------------------------------------------
; next_field, last_field: RBX = the field after, or before, the one RBX (-1 if
; there are none). After the last one comes the first.
; ---------------------------------------------------------------------------
next_field:
        mov     rdx, [FormCount]
.next:
        test    rdx, rdx
        jz      .none
        dec     rdx
        inc     rbx
        cmp     rbx, [FormCount]
        jb      .look
        xor     ebx, ebx
.look:
        mov     rcx, rbx
        call    item_at
        test    qword [rax + I.Flags], IF_FIELD
        jz      .next
        ret
.none:
        mov     rcx, rbx                ; all the way round: the same one
        cmp     rcx, [FormCount]
        jae     .minus
        call    item_at
        test    qword [rax + I.Flags], IF_FIELD
        jnz     .out
.minus:
        mov     rbx, -1
.out:
        ret

last_field:
        mov     rdx, [FormCount]
.next:
        dec     rbx
        jns     .look
        mov     rbx, [FormCount]
        dec     rbx
.look:
        mov     rcx, rbx
        call    item_at
        test    qword [rax + I.Flags], IF_FIELD
        jnz     .out
        dec     rdx
        jnz     .next
.out:
        ret

; ---------------------------------------------------------------------------
; field_key: a key in the field RBX: ESI = its scan code, EDI = its
; character. May go to another field.
; ---------------------------------------------------------------------------
field_key:
        keep    r12, r13
        mov     rcx, rbx
        call    item_at
        mov     r12, rax                ; R12 = the item
        mov     r13, [r12 + I.Text]     ; R13 = its text
        mov     rcx, [r12 + I.Cur]
        mov     rdx, [r12 + I.Len]
        cmp     edi, 9                  ; Tab
        je      .next_field
        cmp     edi, 8
        je      .backspace
        test    edi, edi
        jnz     .character
        cmp     esi, K_DOWN
        je      .next_field
        cmp     esi, K_UP
        je      .last_field
        cmp     esi, K_LEFT
        je      .left
        cmp     esi, K_RIGHT
        je      .right
        cmp     esi, K_HOME
        je      .home
        cmp     esi, K_END
        je      .end
        cmp     esi, K_DEL
        je      .delete
        jmp     .out
.next_field:
        call    next_field
        jmp     .out
.last_field:
        call    last_field
        jmp     .out
.left:
        test    rcx, rcx
        jz      .out
        dec     qword [r12 + I.Cur]
        jmp     .out
.right:
        cmp     rcx, rdx
        jae     .out
        inc     qword [r12 + I.Cur]
        jmp     .out
.home:
        mov     qword [r12 + I.Cur], 0
        jmp     .out
.end:
        mov     [r12 + I.Cur], rdx
        jmp     .out
.backspace:
        test    rcx, rcx
        jz      .out
        dec     rcx
        mov     [r12 + I.Cur], rcx
.delete:
        cmp     rcx, rdx
        jae     .out
.close_up:
        mov     al, [r13 + rcx + 1]
        mov     [r13 + rcx], al
        inc     rcx
        test    al, al
        jnz     .close_up
        dec     qword [r12 + I.Len]
        jmp     .out
.character:
        cmp     edi, ' '
        jb      .out
        cmp     edi, 255
        ja      .out
        cmp     edi, 127
        je      .out
        mov     rax, [r12 + I.Flags]
        test    eax, IF_NUMERIC
        jz      .not_numeric
        cmp     edi, '-'
        je      .insert
        cmp     edi, '0'
        jb      .out
        cmp     edi, '9'
        ja      .out
.not_numeric:
        test    eax, IF_UPPER
        jz      .insert
        mov     r8, rcx
        mov     ecx, edi
        call    char_upper
        movzx   edi, al
        mov     rcx, r8
.insert:
        cmp     rdx, [r12 + I.Max]
        jae     .out                    ; full
.open_up:
        mov     al, [r13 + rdx]
        mov     [r13 + rdx + 1], al
        cmp     rdx, rcx
        je      .put
        dec     rdx
        jmp     .open_up
.put:
        mov     [r13 + rcx], dil
        inc     qword [r12 + I.Cur]
        inc     qword [r12 + I.Len]
.out:
        give    r12, r13
        ret

; check_fields: a NUMERIC field has to be a number. If one isn't, carry set
; and RBX = that field.
check_fields:
        keep    r12
        xor     r12d, r12d
.next:
        cmp     r12, [FormCount]
        jae     .fine
        mov     rcx, r12
        call    item_at
        test    qword [rax + I.Flags], IF_FIELD
        jz      .step
        test    qword [rax + I.Flags], IF_NUMERIC
        jz      .step
        mov     rcx, [rax + I.Text]
        call    parse_int
        jc      .wrong
.step:
        inc     r12
        jmp     .next
.wrong:
        mov     rbx, r12
        mov     qword [FormWrong], 1    ; (form_draw says so)
        stc
        jmp     .out
.fine:
        clc
.out:
        give    r12
        ret

; store_fields: what's been filled in goes into the variables.
store_fields:
        keep    rbx, rsi
        xor     ebx, ebx
.next:
        cmp     rbx, [FormCount]
        jae     .out
        mov     rcx, rbx
        call    item_at
        mov     rsi, rax
        inc     rbx
        test    qword [rsi + I.Flags], IF_FIELD
        jz      .next
        mov     qword [Val1 + V.Type], V_STR
        lea     rcx, [Val1 + V.Text]
        mov     rdx, [rsi + I.Text]
        call    str_copy
        mov     [Val1 + V.Len], rax
        mov     rcx, [rsi + I.Var]
        lea     rdx, [Val1]
        call    var_store
        jmp     .next
.out:
        give    rbx, rsi
        ret

t_attributes    db      0xFF, 'CENTER', 0, 0
                db      IF_FIELD + IF_UPPER, 'UPPER', 0, 0, 0
                db      IF_FIELD, 'UPLOW', 0, 0, 0
                db      IF_FIELD + IF_NUMERIC, 'NUMERIC', 0
                db      IF_BRIGHT, 'BRIGHT', 0, 0
                db      IF_DIM, 'DIM', 0, 0, 0, 0, 0
                db      IF_BLANK, 'BLANK', 0, 0, 0
                db      0
t_wrong         db      'That isn''t a whole number.', 0
w_pfkey         db      'PFKEY', 0
e_lines         db      'Too many lines.', 0
e_items         db      'There''s too much on this screen.', 0
e_field         db      'Only a variable can be a field: a &name belongs here.', 0
e_item          db      'Something to show belongs here.', 0
align 8
FormCount       dq      0
FormLines       dq      0
FormTop         dq      0
FormWrong       dq      0
FormX           dq      0
FormY           dq      0
