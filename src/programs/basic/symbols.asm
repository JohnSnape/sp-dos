; ===========================================================================
; SP-DOS - programs\basic\symbols.asm
;
; Variables while a program is being compiled: which ones there are, what
; type they have and where they'll be.
;
; In all of the compiler, RBX points to the next token and R12 to where the
; next bit of code goes. A routine may change every other register, so a
; caller keeps what it needs on the stack.
;
;   name_type       the type a name has by its suffix or its first letter
;   sym_find        a variable, array or constant that's already there
;   sym_new         a new one
;   temp_new        one without a name
;   lvalue          something that can be assigned to
;   lv_load, lv_store, lv_addr      code to use it
; ===========================================================================

; emit: one 32-bit cell of code.
macro emit value
{
        mov     dword [r12], value
        add     r12, 4
}

; op: the cell for an operation: how far its routine is from the start of
; the program. (The machine adds that to R14.)
macro op routine
{
        mov     dword [r12], routine - SpxFile
        add     r12, 4
}

; ---------------------------------------------------------------------------
; name_type: RBX = a name's token -> EAX = its type: its suffix's, or the one
; DEFINT and so on gave its first letter.
; ---------------------------------------------------------------------------
name_type:
        movzx   eax, byte [rbx + T.Sub]
        test    eax, eax
        jnz     .out
        mov     rcx, [rbx + T.Val]
        jmp     letter_type
.out:
        ret
; letter_type: RCX = a name's record -> EAX = its first letter's type.
letter_type:
        movzx   eax, byte [rcx + N.Text]
        sub     eax, 'A'
        cmp     eax, 26
        jb      .letter
        mov     eax, T_SNG
        ret
.letter:
        lea     rdx, [DefTab]
        movzx   eax, byte [rdx + rax]
        ret

; ---------------------------------------------------------------------------
; type_size: EAX = a type -> EAX = its size in bytes. (Changes only EAX.)
; ---------------------------------------------------------------------------
type_size:
        push    rcx
        mov     ecx, eax
        and     ecx, 0xFF
        shr     eax, 8
        cmp     ecx, T_FIX
        je      .out
        cmp     ecx, T_REC
        je      .record
        lea     rax, [TypeSizes]
        movzx   eax, byte [rax + rcx]
.out:
        pop     rcx
        ret
.record:
        call    rec_ptr
        mov     eax, [rax + R.Size]
        pop     rcx
        ret
TypeSizes       db      0, 2, 4, 4, 8, 8

; rec_ptr: EAX = a TYPE's number -> RAX = its record. (Changes only RAX.)
rec_ptr:
        push    rcx
        lea     rcx, [RecTab]
        mov     rax, [rcx + rax * 8]
        pop     rcx
        ret

; ---------------------------------------------------------------------------
; sym_find: RCX = a name's record, EDX = its suffix's type (0: none), R8D =
; the type to go by without one, R9D = SK_SCALAR or SK_ARRAY.
; Returns RAX = the variable (or constant), or 0.
; ---------------------------------------------------------------------------
sym_find:
        push    rsi
        push    rdi
        push    r13
        push    r14
        test    edx, edx
        cmovnz  r8d, edx
        xor     r13d, r13d              ; R13 = 1: only what's SHARED
        mov     rax, [CurProc]
        test    rax, rax
        jz      .module
        mov     rsi, [rax + P.Syms]
        call    .scope
        test    rax, rax
        jnz     .out
        mov     rax, [CurProc]
        cmp     byte [rax + P.Kind], PK_DEF
        je      .module
        inc     r13d
.module:
        mov     rsi, [ModSyms]
        call    .scope
.out:
        pop     r14
        pop     r13
        pop     rdi
        pop     rsi
        ret
; .scope: look through the list at RSI.
.scope:
        xor     edi, edi                ; RDI = one that only its type names
.next:
        test    rsi, rsi
        jz      .end
        cmp     [rsi + S.Name], rcx
        jne     .other
        mov     al, [rsi + S.Kind]
        cmp     al, SK_CONST
        je      .const
        cmp     al, r9b
        jne     .other
        test    r13d, r13d
        jz      .visible
        test    byte [rsi + S.Flags], SF_SHARED
        jz      .other
.visible:
        mov     al, [rsi + S.Type]
        cmp     al, T_FIX
        jne     .type
        mov     al, T_STR
.type:
        test    byte [rsi + S.Flags], SF_AS
        jnz     .as
        cmp     al, r8b
        jne     .other
        mov     rdi, rsi
.other:
        mov     rsi, [rsi + S.Next]
        jmp     .next
.const:
        test    r9d, r9d
        jnz     .other
.found:
        mov     rax, rsi
        ret
.as:
        test    edx, edx
        jz      .found
        cmp     al, dl
        je      .found
        mov     [ErrName], rcx
        cerr    'Duplicate definition: % was declared with another type'
.end:
        mov     rax, rdi
        ret

; token_find: RBX = a name's token, R9D = SK_SCALAR or SK_ARRAY -> RAX.
token_find:
        call    name_type
        mov     r8d, eax
        movzx   edx, byte [rbx + T.Sub]
        mov     rcx, [rbx + T.Val]
        jmp     sym_find

; ---------------------------------------------------------------------------
; sym_new: RCX = a name's record, EDX = its type, R8D = SK_..., R9D = its
; flags. Where it goes depends on where it is: code of the module and of a
; DEF FN has the program's own variables; in a SUB they're in its frame,
; unless it's STATIC. R9D + 0x100: STATIC in a SUB. + 0x200: in the module
; wherever we are.
; Returns RAX = the variable.
; ---------------------------------------------------------------------------
sym_new:
        push    rsi
        push    rdi
        push    r13
        push    r14
        push    r15
        mov     rsi, rcx                ; RSI = the name
        mov     edi, edx                ; EDI = the type
        mov     r13d, r8d               ; R13 = the kind
        mov     r14d, r9d               ; R14 = the flags
        mov     ecx, S_SIZE
        call    arena
        mov     r15, rax                ; R15 = the variable
        mov     [r15 + S.Name], rsi
        mov     [r15 + S.Type], edi
        mov     [r15 + S.Kind], r13b
        mov     [r15 + S.Flags], r14b
        lea     rdx, [ModSyms]          ; RDX = the list it goes in
        mov     rcx, [CurProc]
        test    rcx, rcx
        jz      .global
        test    r14d, 0x200
        jnz     .global
        cmp     byte [rcx + P.Kind], PK_DEF
        je      .global
        lea     rdx, [rcx + P.Syms]
        test    r14d, 0x100
        jnz     .global
        cmp     byte [rcx + P.Static], 0
        jne     .global
        mov     byte [r15 + S.Class], SC_LOCAL
.global:
        mov     rax, [rdx]
        mov     [r15 + S.Next], rax
        mov     [rdx], r15
        mov     rax, r15
        call    sym_place
        mov     rax, r15
        pop     r15
        pop     r14
        pop     r13
        pop     rdi
        pop     rsi
        ret

; sym_place: RAX = a variable: give it a place, by its class and type, and
; put it on the list of things to clean up if it needs that.
sym_place:
        push    rcx
        push    rdx
        push    r8
        mov     r8, rax
        cmp     byte [r8 + S.Kind], SK_CONST
        je      .out
        mov     eax, 8
        cmp     byte [r8 + S.Kind], SK_ARRAY
        je      .clean
        mov     eax, [r8 + S.Type]
        cmp     al, T_STR
        je      .clean
        call    type_size
        jmp     .size
.clean:
        lea     rdx, [ModClean]
        cmp     byte [r8 + S.Class], SC_LOCAL
        jne     .clean_list
        mov     rdx, [CurProc]
        add     rdx, P.Clean
.clean_list:
        mov     rcx, [rdx]
        mov     [r8 + S.Clean], rcx
        mov     [rdx], r8
        mov     eax, 8
.size:
        add     eax, 7
        and     eax, -8
        cmp     byte [r8 + S.Class], SC_LOCAL
        je      .local
        mov     ecx, [GlobSize]
        mov     [r8 + S.Off], ecx
        add     ecx, eax
        mov     [GlobSize], ecx
        jmp     .out
.local:
        mov     rdx, [CurProc]
        mov     ecx, [rdx + P.Frame]
        mov     [r8 + S.Off], ecx
        add     ecx, eax
        mov     [rdx + P.Frame], ecx
.out:
        pop     r8
        pop     rdx
        pop     rcx
        ret

; ---------------------------------------------------------------------------
; temp_new: EDX = a type -> RAX = a variable without a name, in the frame of
; the procedure we're in (or with the module's variables).
; ---------------------------------------------------------------------------
temp_new:
        push    rdx
        mov     ecx, S_SIZE
        call    arena
        pop     rdx
        mov     [rax + S.Type], edx
        cmp     qword [CurProc], 0
        je      .place
        mov     byte [rax + S.Class], SC_LOCAL
.place:
        push    rax
        call    sym_place
        pop     rax
        ret

; ---------------------------------------------------------------------------
; array_init: RAX = an array, RDX = its bounds (a dword count, then lo and hi
; for each): it's to be made when the program starts, or when its SUB does.
; ---------------------------------------------------------------------------
array_init:
        cmp     qword [rax + S.Val], 0
        mov     [rax + S.Val], rdx
        jne     .out                    ; (it's on the list already)
        lea     rcx, [ModInit]
        cmp     byte [rax + S.Class], SC_LOCAL
        jne     .list
        mov     rcx, [CurProc]
        add     rcx, P.Init
.list:
        mov     rdx, [rcx]
        mov     [rax + S.Init], rdx
        mov     [rcx], rax
.out:
        ret

; ---------------------------------------------------------------------------
; array_find: RBX = an array's token, with "(" after it -> RAX = the array,
; ECX = how many subscripts. One that's never been declared goes to 10.
; ---------------------------------------------------------------------------
array_find:
        mov     r9d, SK_ARRAY
        call    token_find
        push    rax
        call    count_args
        pop     rax
        test    ecx, ecx
        jz      .out                    ; A(): the whole array
        test    rax, rax
        jnz     .out
        push    rcx
        call    name_type
        mov     edx, eax
        mov     rcx, [rbx + T.Val]
        mov     r8d, SK_ARRAY
        xor     r9d, r9d
        call    sym_new
        mov     rcx, [rsp]
        mov     [rax + S.Dims], cl
        push    rax
        lea     ecx, [rcx * 8 + 8]
        call    arena
        mov     rdx, rax
        mov     rcx, [rsp + 8]
        mov     [rdx], ecx
        add     rax, 4
.bound:
        mov     r8d, [OptionBase]
        mov     [rax], r8d
        mov     dword [rax + 4], 10
        add     rax, 8
        dec     ecx
        jnz     .bound
        mov     rax, [rsp]
        call    array_init
        pop     rax
        pop     rcx
.out:
        ret

; count_args: RBX = a token with "(" after it -> ECX = how many things with
; commas between them are in the parentheses, RAX = the token after the ")".
count_args:
        lea     rax, [rbx + T_SIZE * 2]
        xor     edx, edx
        mov     ecx, 1
        cmp     word [rax + T.Kind], TK_OP + ')' * 256
        jne     .next
        xor     ecx, ecx
.next:
        mov     r8b, [rax + T.Kind]
        cmp     r8b, TK_EOL
        jbe     .out
        cmp     r8b, TK_OP
        jne     .step
        mov     r8b, [rax + T.Sub]
        cmp     r8b, '('
        je      .open
        cmp     r8b, ')'
        je      .close
        cmp     r8b, ','
        jne     .step
        cmp     edx, 1
        adc     ecx, 0                  ; a comma that isn't inside others
        jmp     .step
.open:
        inc     edx
        jmp     .step
.close:
        dec     edx
        js      .end
.step:
        add     rax, T_SIZE
        jmp     .next
.end:
        add     rax, T_SIZE
.out:
        ret

; ---------------------------------------------------------------------------
; lvalue: RBX = the token of something that can be assigned to: a variable,
; an array's element, part of a TYPE. Emits code only if it has to work out
; an address.
;   Returns EAX = its type, EDX = where it is: SC_GLOBAL, SC_LOCAL or
;   SC_PARAM at ECX, or 3: its address is on the stack.
; ---------------------------------------------------------------------------
LV_STACK        = 3

lvalue:
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     need_variable
        movzx   eax, word [rbx + T.Kw]
        test    eax, eax
        jz      .name
        cmp     eax, K_SOFT
        jb      need_variable
.name:
        mov     rax, [rbx + T.Val]
        mov     [ErrName], rax
        cmp     word [rbx + T_SIZE + T.Kind], TK_OP + '(' * 256
        je      .element
        call    dotted_find             ; it.Nam: RAX = it, RSI = Nam
        test    rax, rax
        jnz     .dotted
        xor     r9d, r9d
        call    token_find
        test    rax, rax
        jnz     .have
        call    name_type
        mov     edx, eax
        mov     rcx, [rbx + T.Val]
        xor     r8d, r8d
        xor     r9d, r9d
        call    sym_new
.have:
        cmp     byte [rax + S.Kind], SK_CONST
        jne     .simple
        cerr    'Duplicate definition: % is a constant'
.simple:
        add     rbx, T_SIZE
        movzx   edx, byte [rax + S.Class]
        mov     ecx, [rax + S.Off]
        mov     eax, [rax + S.Type]
        ret
.dotted:
        add     rbx, T_SIZE
        movzx   edx, byte [rax + S.Class]
        mov     ecx, [rax + S.Off]
        mov     eax, [rax + S.Type]
        xor     r8d, r8d                ; R8 = how far into the record
        call    fields
        cmp     edx, SC_PARAM
        jne     .direct
        test    r8d, r8d
        jz      .direct
        op      op_adrp
        emit    ecx
        jmp     .offset
.direct:
        add     ecx, r8d
        ret
.offset:
        test    r8d, r8d
        jz      .on_stack
        op      op_addk
        emit    r8d
.on_stack:
        mov     edx, LV_STACK
        xor     ecx, ecx
        ret
.element:
        mov     rax, [rbx + T.Val]
        movzx   edx, byte [rbx + T.Sub]
        cmp     edx, T_STR
        je      .fn_dollar
        test    edx, edx
        jnz     .array
        cmp     qword [rax + N.Fn], 0
        jne     .function
        jmp     .array
.fn_dollar:
        cmp     qword [rax + N.FnS], 0
        je      .array
.function:
        cerr    "% is a function and can't be assigned to"
.array:
        call    array_find
        test    ecx, ecx
        jnz     .subscripts
        cerr    'A whole array (%) can only be passed to a SUB or FUNCTION'
.subscripts:
        movzx   edx, byte [rax + S.Dims]
        test    edx, edx
        jz      .index
        cmp     edx, ecx
        je      .index
        cerr    'Wrong number of dimensions: %'
.index:
        push    rcx
        push    qword [rax + S.Type]
        call    array_addr
        add     rbx, T_SIZE * 2
        push    0
.subscript:
        call    expr
        call    to_index
        inc     dword [rsp]
        mov     eax, [rsp]
        cmp     eax, [rsp + 16]
        je      .last
        call    need_comma
        jmp     .subscript
.last:
        call    need_close
        pop     rcx
        pop     rax
        pop     rcx
        cmp     ecx, 2
        ja      .many
        je      .two
        op      op_idx1
        jmp     .indexed
.two:
        op      op_idx2
        jmp     .indexed
.many:
        op      op_idxn
        emit    ecx
.indexed:
        ; .Field after the ")"?
        mov     eax, eax                ; (only the type's 32 bits)
        xor     r8d, r8d
        cmp     word [rbx + T.Kind], TK_OP + '.' * 256
        jne     .on_stack
        add     rbx, T_SIZE
        cmp     byte [rbx + T.Kind], TK_NAME
        jne     bad_syntax
        mov     rsi, [rbx + T.Val]
        add     rsi, N.Text
        add     rbx, T_SIZE
        call    fields
        jmp     .offset

; array_addr: RAX = an array: code for the address of its slot.
array_addr:
        movzx   edx, byte [rax + S.Class]
        mov     ecx, [rax + S.Off]
        ; (falls into lv_addr)

; ---------------------------------------------------------------------------
; lv_addr: EDX and ECX as lvalue gave them: code to put its address on the
; stack (if it isn't there already). Keeps EAX.
; ---------------------------------------------------------------------------
lv_addr:
        cmp     edx, LV_STACK
        je      .out
        cmp     edx, SC_LOCAL
        ja      .param
        je      .local
        op      op_adrg
        jmp     .offset
.local:
        op      op_adrl
        jmp     .offset
.param:
        op      op_adrp
.offset:
        emit    ecx
.out:
        ret

; ---------------------------------------------------------------------------
; dotted_find: RBX = a name's token. If it has a point in it and the part
; before that is a TYPE variable, RAX = the variable and RSI = the text
; after the point. Otherwise RAX = 0.
; ---------------------------------------------------------------------------
dotted_find:
        mov     rsi, [rbx + T.Val]
        mov     edx, [rsi + N.Len]
        add     rsi, N.Text
        xor     ecx, ecx
.look:
        cmp     ecx, edx
        jae     .none
        cmp     byte [rsi + rcx], '.'
        je      .point
        inc     ecx
        jmp     .look
.point:
        push    rsi
        push    rcx
        call    name_find
        mov     rcx, rax
        call    letter_type
        mov     r8d, eax
        xor     edx, edx
        xor     r9d, r9d
        call    sym_find
        pop     rcx
        pop     rsi
        test    rax, rax
        jz      .out
        cmp     byte [rax + S.Type], T_REC
        jne     .none
        lea     rsi, [rsi + rcx + 1]
.out:
        ret
.none:
        xor     eax, eax
        ret

; ---------------------------------------------------------------------------
; fields: EAX = a TYPE, RSI = text such as POS.X, R8D = how far in we are.
; Returns EAX = the last part's type and R8D. Keeps ECX and EDX.
; ---------------------------------------------------------------------------
fields:
        push    rcx
        push    rdx
.part:
        cmp     al, T_REC
        je      .record
        cerr    'Element not defined: %'
.record:
        shr     eax, 8
        call    rec_ptr
        push    rax
        xor     ecx, ecx
.length:
        mov     al, [rsi + rcx]
        test    al, al
        jz      .name
        cmp     al, '.'
        je      .name
        inc     ecx
        jmp     .length
.name:
        push    rcx
        push    r8
        call    name_find
        pop     r8
        pop     rcx
        pop     rdx
        mov     [ErrName], rax
        mov     rdx, [rdx + R.Fields]
.field:
        test    rdx, rdx
        jnz     .check
        cerr    'Element not defined: %'
.check:
        cmp     [rdx + D.Name], rax
        je      .found
        mov     rdx, [rdx + D.Next]
        jmp     .field
.found:
        add     r8d, [rdx + D.Off]
        mov     eax, [rdx + D.Type]
        add     rsi, rcx
        cmp     byte [rsi], 0
        je      .out
        inc     rsi
        jmp     .part
.out:
        pop     rdx
        pop     rcx
        ret

; ---------------------------------------------------------------------------
; lv_load: EAX, EDX, ECX as lvalue gave them: code to put its value on the
; stack. Returns EAX = the value's type (a STRING * n becomes a STRING; for
; a TYPE it's the address).
; ---------------------------------------------------------------------------
lv_load:
        cmp     al, T_FIX
        je      .fixed
        cmp     al, T_REC
        je      .record
        push    rax
        shl     edx, 3
        add     edx, eax
        lea     rax, [LoadOps]
        mov     eax, [rax + rdx * 4]
        emit    eax
        cmp     edx, LV_STACK * 8
        jae     .done
        emit    ecx
.done:
        pop     rax
        ret
.record:
        jmp     lv_addr
.fixed:
        call    lv_addr
        op      op_lda_fix
        shr     eax, 8
        emit    eax
        mov     eax, T_STR
        ret

; ---------------------------------------------------------------------------
; lv_store: EAX, EDX, ECX: code to store the value on the stack there. It
; must have the right type already. For a STRING * n or a TYPE the address
; was put on the stack before the value (see lv_before).
; ---------------------------------------------------------------------------
lv_store:
        cmp     al, T_FIX
        je      .fixed
        cmp     al, T_REC
        je      .record
        shl     edx, 3
        add     edx, eax
        lea     rax, [StoreOps]
        mov     eax, [rax + rdx * 4]
        emit    eax
        cmp     edx, LV_STACK * 8
        jae     .done
        emit    ecx
.done:
        ret
.fixed:
        shr     eax, 8
        op      op_sta_fix
        emit    eax
        ret
.record:
        call    type_size
        op      op_sta_rec
        emit    eax
        ret

; lv_before: what has to be on the stack before the value that's stored.
; Keeps EAX; EDX and ECX say where it is now.
lv_before:
        cmp     al, T_FIX
        jb      .out
        call    lv_addr
        mov     edx, LV_STACK
.out:
        ret

; lv_assign: EAX, EDX, ECX (after lv_before), with a value of type R8D on the
; stack: make it the right type and store it.
lv_assign:
        push    rax
        push    rcx
        push    rdx
        mov     ecx, eax
        mov     eax, r8d
        cmp     cl, T_REC
        jne     .plain
        cmp     eax, ecx
        je      .store
        cerr    "Type mismatch: the two TYPEs aren't the same"
.plain:
        cmp     cl, T_FIX
        jne     .convert
        mov     ecx, T_STR
.convert:
        call    convert
.store:
        pop     rdx
        pop     rcx
        pop     rax
        jmp     lv_store
