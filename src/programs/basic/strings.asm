; ===========================================================================
; SP-DOS - programs\basic\strings.asm
;
; Strings, and the functions that work on them.
;
; A string is a record in memory that's never changed once somebody else can
; see it. It counts how many places refer to it: a variable, the value
; stack, the program's own code. When the last one lets go, its memory is
; kept for the next string of about the same size.
; ===========================================================================

STR.Ref         = 0                     ; dword: how many places refer to it
STR.Len         = 4                     ; dword
STR.Class       = 8                     ; dword: the memory has 2^this bytes
STR_TEXT        = 16                    ; the characters, then a 0
CLASS_MAX       = 16                    ; above 64 KB each has its own memory
STR_CHUNK       = 1 shl 18

align 8
EmptyStr        dd      0x40000000, 0, 0, 0
                dq      0

; ---------------------------------------------------------------------------
; str_new: RCX = a length -> RAX = a new string, its characters to be filled
; in. Changes RAX, RCX, RDX and R8-R11.
; ---------------------------------------------------------------------------
str_new:
        mov     eax, 0x7FFFFF00
        cmp     rcx, rax
        ja      .memory
        mov     edx, ecx                ; EDX = the length
        add     ecx, STR_TEXT
        or      ecx, 31
        bsr     ecx, ecx
        inc     ecx                     ; ECX = the class: 2^ECX is enough
        cmp     ecx, CLASS_MAX
        ja      .big
        lea     r8, [StrFree]
        mov     rax, [r8 + rcx * 8]
        test    rax, rax
        jz      .cut
        mov     r9, [rax]
        mov     [r8 + rcx * 8], r9
.have:
        mov     dword [rax + STR.Ref], 1
        mov     [rax + STR.Len], edx
        mov     [rax + STR.Class], ecx
        mov     byte [rax + rdx + STR_TEXT], 0
        ret
.cut:                                   ; from the memory nobody has used yet
        mov     r9d, 1
        shl     r9, cl
        mov     rax, [StrPtr]
        add     r9, rax
        cmp     r9, [StrEnd]
        ja      .more
        mov     [StrPtr], r9
        jmp     .have
.more:
        push    rcx
        push    rdx
        sys     DOS_ALLOC, STR_CHUNK
        pop     rdx
        pop     rcx
        jc      .memory
        mov     [StrPtr], rax
        add     rax, STR_CHUNK
        mov     [StrEnd], rax
        jmp     .cut
.big:
        push    rcx
        push    rdx
        mov     r9d, 1
        shl     r9, cl
        sys     DOS_ALLOC, r9
        pop     rdx
        pop     rcx
        jnc     .have
.memory:
        rterr   14

; str_release: RCX = a string: one place fewer refers to it.
; str_free: nobody does. Both keep RSI, RDI and RDX.
str_release:
        dec     dword [rcx + STR.Ref]
        jz      str_free
        ret
str_free:
        mov     eax, [rcx + STR.Class]
        cmp     eax, CLASS_MAX
        ja      .big
        lea     r8, [StrFree]
        mov     r9, [r8 + rax * 8]
        mov     [rcx], r9
        mov     [r8 + rax * 8], rcx
        ret
.big:
        push    rdx
        sys     DOS_FREE, rcx
        pop     rdx
        ret

; str_from: RSI = characters, RCX = how many -> RAX = a string with them.
; Moves RSI past them; keeps RDI.
str_from:
        push    rdi
        push    rcx
        call    str_new
        pop     rcx
        lea     rdi, [rax + STR_TEXT]
        rep     movsb
        pop     rdi
        ret

; str_zero: RSI = text that ends with a 0 -> RAX = a string.
str_zero:
        xor     ecx, ecx
.next:
        cmp     byte [rsi + rcx], 0
        je      str_from
        inc     ecx
        jmp     .next

; str_one: AL = a character -> RAX = a string of just that.
str_one:
        push    rax
        mov     ecx, 1
        call    str_new
        pop     rcx
        mov     [rax + STR_TEXT], cl
        ret

; result: RAX = a string that takes the place of the one on top of the stack.
result:
        mov     rcx, [rbp - 8]
        mov     [rbp - 8], rax
        dec     dword [rcx + STR.Ref]
        jz      str_free
        ret

; own_top: RAX = the string on top, as one that may be changed.
own_top:
        mov     rax, [rbp - 8]
        cmp     dword [rax + STR.Ref], 1
        je      .out
        push    rsi
        lea     rsi, [rax + STR_TEXT]
        mov     ecx, [rax + STR.Len]
        call    str_from
        pop     rsi
        push    rax
        call    result
        pop     rax
.out:
        ret

; part: the string on top becomes its R9D characters from place R8D on (both
; have been checked).
part:
        mov     rax, [rbp - 8]
        cmp     r9d, [rax + STR.Len]
        je      .out                    ; all of it
        lea     rsi, [rax + STR_TEXT + r8]
        mov     rcx, r9
        call    str_from
        call    result
.out:
        next

; ---------------------------------------------------------------------------
op_concat:
        mov     rsi, [rbp - 16]         ; RSI = the first
        mov     rdi, [rbp - 8]          ; RDI = the second
        mov     ecx, [rdi + STR.Len]
        test    ecx, ecx
        jz      .first_only
        mov     edx, [rsi + STR.Len]
        add     rcx, rdx
        cmp     dword [rsi + STR.Ref], 1
        jne     .new
        mov     r8, rcx                 ; only we have the first: does the
        mov     ecx, [rsi + STR.Class]  ; second fit after it?
        mov     eax, 1
        shl     rax, cl
        mov     rcx, r8
        lea     r9, [rcx + STR_TEXT + 1]
        cmp     r9, rax
        ja      .new
        mov     [rsi + STR.Len], ecx
        mov     byte [rsi + rcx + STR_TEXT], 0
        mov     r10, rdi
        lea     rdi, [rsi + rdx + STR_TEXT]
        lea     rsi, [r10 + STR_TEXT]
        mov     ecx, [r10 + STR.Len]
        rep     movsb
        jmp     .first_only
.new:
        call    str_new
        mov     r15, rax
        mov     ecx, [rsi + STR.Len]
        mov     edx, [rdi + STR.Len]
        mov     r10, rdi
        lea     rdi, [rax + STR_TEXT]
        add     rsi, STR_TEXT
        rep     movsb
        lea     rsi, [r10 + STR_TEXT]
        mov     ecx, edx
        rep     movsb
        mov     rcx, [rbp - 16]
        mov     [rbp - 16], r15
        call    str_release
.first_only:
        vpop    rcx
        call    str_release
        next

; str_compare_top: compare the two strings on top; the second goes, and the
; first's place is free for the result. The flags are as after comparing two
; signed numbers.
str_compare_top:
        mov     rsi, [rbp - 16]
        vpop    rdi
        xor     r15d, r15d
        cmp     rsi, rdi
        je      .known
        mov     edx, [rsi + STR.Len]
        mov     r8d, [rdi + STR.Len]
        mov     ecx, edx
        cmp     ecx, r8d
        jbe     .shorter
        mov     ecx, r8d
.shorter:
        push    rsi
        push    rdi
        add     rsi, STR_TEXT
        add     rdi, STR_TEXT
        cmp     ecx, ecx
        repe    cmpsb
        pop     rdi
        pop     rsi
        jne     .differ
        cmp     edx, r8d
        je      .known
.differ:
        mov     r15d, 1
        ja      .known
        neg     r15d
.known:
        mov     rcx, rsi
        call    str_release
        mov     rcx, rdi
        call    str_release
        cmp     r15d, 0
        ret

; --- LEFT$, RIGHT$, MID$ ---------------------------------------------------
op_left:
        call    arg_long
        test    eax, eax
        js      rt_e5
        mov     rcx, [rbp - 8]
        mov     r9d, [rcx + STR.Len]
        cmp     eax, r9d
        jae     .all
        mov     r9d, eax
.all:
        xor     r8d, r8d
        jmp     part
op_right:
        call    arg_long
        test    eax, eax
        js      rt_e5
        mov     rcx, [rbp - 8]
        mov     r9d, [rcx + STR.Len]
        xor     r8d, r8d
        cmp     eax, r9d
        jae     part
        mov     r8d, r9d
        sub     r8d, eax
        mov     r9d, eax
        jmp     part
op_mid:
        call    arg_optional
        jnc     .length
        mov     eax, 0x7FFFFFFF
.length:
        test    eax, eax
        js      rt_e5
        mov     r9d, eax
        call    arg_long
        test    eax, eax
        jle     rt_e5
        lea     r8d, [eax - 1]
        mov     rcx, [rbp - 8]
        mov     eax, [rcx + STR.Len]
        sub     eax, r8d
        ja      .inside
        xor     eax, eax
        xor     r8d, r8d
.inside:
        cmp     r9d, eax
        jbe     part
        mov     r9d, eax
        jmp     part

op_ltrim:
        mov     rcx, [rbp - 8]
        mov     r9d, [rcx + STR.Len]
        xor     r8d, r8d
.next:
        test    r9d, r9d
        jz      part
        cmp     byte [rcx + r8 + STR_TEXT], ' '
        jne     part
        inc     r8d
        dec     r9d
        jmp     .next
op_rtrim:
        mov     rcx, [rbp - 8]
        mov     r9d, [rcx + STR.Len]
        xor     r8d, r8d
.next:
        test    r9d, r9d
        jz      part
        cmp     byte [rcx + r9 + STR_TEXT - 1], ' '
        jne     part
        dec     r9d
        jmp     .next

op_ucase:
        mov     r15d, 'a'
        jmp     change_case
op_lcase:
        mov     r15d, 'A'
change_case:
        call    own_top
        mov     ecx, [rax + STR.Len]
        add     rax, STR_TEXT
.next:
        test    ecx, ecx
        jz      .out
        movzx   edx, byte [rax]
        sub     edx, r15d
        cmp     edx, 26
        jae     .keep
        xor     byte [rax], 32
.keep:
        inc     rax
        dec     ecx
        jmp     .next
.out:
        next

; --- SPACE$, STRING$, CHR$, ASC --------------------------------------------
op_space:
        mov     r15d, ' '
repeated:                               ; R15 = the character; how many: on top
        call    arg_long
        test    eax, eax
        js      rt_e5
        mov     ecx, eax
        push    rax
        call    str_new
        pop     rcx
        lea     rdi, [rax + STR_TEXT]
        mov     rdx, rax
        mov     eax, r15d
        rep     stosb
        vpush   rdx
        next
op_string_n:
        call    arg_char
        mov     r15d, eax
        jmp     repeated
op_string_s:
        vpop    rcx
        cmp     dword [rcx + STR.Len], 0
        je      rt_e5
        movzx   r15d, byte [rcx + STR_TEXT]
        call    str_release
        jmp     repeated
op_chr:
        call    arg_char
        call    str_one
        vpush   rax
        next
; arg_char: a number from 0 to 255.
arg_char:
        call    arg_long
        cmp     eax, 255
        ja      rt_e5
        ret

op_asc:
        mov     rcx, [rbp - 8]
        cmp     dword [rcx + STR.Len], 0
        je      rt_e5
        movzx   eax, byte [rcx + STR_TEXT]
        mov     [rbp - 8], rax
        call    str_release
        next
op_len:
        mov     rcx, [rbp - 8]
        mov     eax, [rcx + STR.Len]
        mov     [rbp - 8], rax
        call    str_release
        next

; --- INSTR -----------------------------------------------------------------
op_instr2:
        mov     r15d, 1
        jmp     instr
op_instr3:
        movsd   xmm0, [rbp - 24]
        cvtsd2si r15, xmm0
        movsxd  rax, r15d
        cmp     rax, r15
        jne     rt_e6
        test    r15d, r15d
        jle     rt_e5
        mov     rax, [rbp - 16]
        mov     rcx, [rbp - 8]
        sub     rbp, 8
        mov     [rbp - 16], rax
        mov     [rbp - 8], rcx
instr:                                  ; R15 = where to start
        mov     rdx, [rbp - 16]         ; RDX = look in this...
        mov     r8, [rbp - 8]           ; ...for this
        mov     r9d, [rdx + STR.Len]
        mov     r10d, [r8 + STR.Len]
        cmp     r15d, r9d
        ja      .none
        test    r10d, r10d
        jz      .found                  ; (nothing is found right away)
        mov     al, [r8 + STR_TEXT]
.next:
        lea     ecx, [r15d + r10d - 1]
        cmp     ecx, r9d
        ja      .none
        cmp     al, [rdx + r15 + STR_TEXT - 1]
        jne     .step
        lea     rsi, [rdx + r15 + STR_TEXT - 1]
        lea     rdi, [r8 + STR_TEXT]
        mov     ecx, r10d
        repe    cmpsb
        je      .found
.step:
        inc     r15d
        jmp     .next
.none:
        xor     r15d, r15d
.found:
        vpop    rcx
        call    str_release
        mov     rcx, [rbp - 8]
        mov     [rbp - 8], r15
        call    str_release
        next

; --- LSET, RSET, MID$ = : old value, new value -> what to store --------------
op_lset:
        vpop    r15                     ; R15 = the new one
        call    own_top
        mov     r9, rax                 ; R9 = the result, as long as the old one
        mov     edx, [rax + STR.Len]
        mov     ecx, [r15 + STR.Len]
        cmp     ecx, edx
        jbe     .fits
        mov     ecx, edx
.fits:
        sub     edx, ecx
        lea     rsi, [r15 + STR_TEXT]
        lea     rdi, [rax + STR_TEXT]
        rep     movsb
        mov     ecx, edx
        mov     al, ' '
        rep     stosb
        mov     rcx, r15
        call    str_release
        next
op_rset:
        vpop    r15
        call    own_top
        mov     edx, [rax + STR.Len]
        mov     ecx, [r15 + STR.Len]
        cmp     ecx, edx
        jbe     .fits
        mov     ecx, edx
.fits:
        mov     r8d, ecx
        lea     rdi, [rax + STR_TEXT]
        mov     ecx, edx
        sub     ecx, r8d
        mov     al, ' '
        rep     stosb
        lea     rsi, [r15 + STR_TEXT]
        mov     ecx, r8d
        rep     movsb
        mov     rcx, r15
        call    str_release
        next
op_mid_set:
        vpop    rdi                     ; RDI = what to put in
        call    arg_optional
        jnc     .length
        mov     eax, 0x7FFFFFFF
.length:
        test    eax, eax
        js      rt_e5
        mov     r15d, eax
        call    arg_long
        test    eax, eax
        jle     rt_e5
        mov     esi, eax
        mov     rcx, [rbp - 8]
        cmp     esi, [rcx + STR.Len]
        ja      rt_e5
        call    own_top
        mov     ecx, [rax + STR.Len]    ; as many as there's room for
        sub     ecx, esi
        inc     ecx
        cmp     ecx, r15d
        jbe     .room
        mov     ecx, r15d
.room:
        cmp     ecx, [rdi + STR.Len]
        jbe     .have
        mov     ecx, [rdi + STR.Len]
.have:
        mov     r15, rdi
        lea     rdi, [rax + rsi + STR_TEXT - 1]
        lea     rsi, [r15 + STR_TEXT]
        rep     movsb
        mov     rcx, r15
        call    str_release
        next

; --- HEX$, OCT$ ------------------------------------------------------------
op_hex:
        mov     r15d, 4
        jmp     in_base
op_oct:
        mov     r15d, 3
in_base:                                ; R15 = bits for each digit
        call    arg_long
        mov     edx, eax
        lea     rsi, [WordBuf + 40]
        mov     ecx, r15d
        mov     r8d, 1
        shl     r8d, cl
        dec     r8d
.next:
        mov     eax, edx
        and     eax, r8d
        add     al, '0'
        cmp     al, '9'
        jbe     .digit
        add     al, 'A' - '0' - 10
.digit:
        dec     rsi
        mov     [rsi], al
        shr     edx, cl
        jnz     .next
        lea     rcx, [WordBuf + 40]
        sub     rcx, rsi
        call    str_from
        vpush   rax
        next

; --- MKI$ and CVI, and the rest --------------------------------------------
op_mki:
        mov     ecx, 2
        jmp     make_bytes
op_mkl:
        mov     ecx, 4
        jmp     make_bytes
op_mkd:
        mov     ecx, 8
make_bytes:
        push    rcx
        call    str_new
        pop     rcx
        mov     rdx, [rbp - 8]
        lea     rdi, [rax + STR_TEXT]
.next:
        mov     [rdi], dl
        shr     rdx, 8
        inc     rdi
        dec     ecx
        jnz     .next
        mov     [rbp - 8], rax
        next
op_cvi:
        mov     ecx, 2
        call    from_bytes
        movsx   rax, ax
        mov     [rbp - 8], rax
        next
op_cvl:
        mov     ecx, 4
        call    from_bytes
        movsxd  rax, eax
        mov     [rbp - 8], rax
        next
op_cvs:
        mov     ecx, 4
        call    from_bytes
        mov     eax, eax
        mov     [rbp - 8], rax
        next
op_cvd:
        mov     ecx, 8
        call    from_bytes
        mov     [rbp - 8], rax
        next
from_bytes:                             ; ECX = how many it needs
        mov     r8, [rbp - 8]
        cmp     [r8 + STR.Len], ecx
        jb      rt_e5
        mov     r15, [r8 + STR_TEXT]
        mov     rcx, r8
        call    str_release
        mov     rax, r15
        ret
