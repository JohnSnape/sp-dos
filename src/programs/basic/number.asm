; ===========================================================================
; SP-DOS - programs\basic\number.asm
;
; Numbers and text, PRINT USING, RND and the mathematics.
;
; How numbers are written, PRINT USING and RND follow libqb, the library of
; QB64 Phoenix Edition, so that programs print what they do there:
;
;   Copyright (c) 2007-2022 Galleon & The QB64 Team
;   Copyright (c) 2022-2023 QB64 Phoenix Edition Team
;   Used under the MIT license: see docs\BASIC.SPW
; ===========================================================================

DIGITS_MAX      = 1100

; ---------------------------------------------------------------------------
; text_to_double: RSI = text, with something after it that isn't part of a
; number -> XMM0. RSI = where it ended. Carry set if there's no number (and
; XMM0 = 0). Keeps RDI and R12-R15.
; ---------------------------------------------------------------------------
text_to_double:
        xor     edx, edx                ; RDX = the digits, as a whole number
        xor     r8d, r8d                ; R8 = the power of 10
        xor     r9d, r9d                ; R9B = 1: minus; R9 bit 8: past the point
        xor     r10d, r10d              ; R10 = 1: there are digits
        mov     al, [rsi]
        cmp     al, '+'
        je      .signed
        cmp     al, '-'
        jne     .digit
        inc     r9d
.signed:
        inc     rsi
.digit:
        movzx   eax, byte [rsi]
        cmp     al, '.'
        je      .point
        sub     eax, '0'
        cmp     eax, 9
        ja      .digits_done
        inc     rsi
        mov     r10d, 1
        mov     r11, 922337203685477580
        cmp     rdx, r11
        jae     .no_room
        lea     rdx, [rdx + rdx * 4]
        lea     rdx, [rax + rdx * 2]
        test    r9d, 0x100
        jz      .digit
        dec     r8d
        jmp     .digit
.no_room:
        test    r9d, 0x100
        jnz     .digit
        inc     r8d
        jmp     .digit
.point:
        test    r9d, 0x100
        jnz     .digits_done
        or      r9d, 0x100
        inc     rsi
        jmp     .digit
.digits_done:
        test    r10d, r10d
        jz      .none
        mov     al, [rsi]
        or      al, 32
        cmp     al, 'e'
        je      .exponent
        cmp     al, 'd'
        jne     .value
.exponent:
        mov     r11, rsi
        inc     rsi
        xor     ecx, ecx
        mov     al, [rsi]
        cmp     al, '+'
        je      .exp_signed
        cmp     al, '-'
        jne     .exp_first
        or      r9d, 0x200
.exp_signed:
        inc     rsi
.exp_first:
        movzx   eax, byte [rsi]
        sub     eax, '0'
        cmp     eax, 9
        ja      .no_exponent
.exp_digit:
        cmp     ecx, 100000
        jae     .exp_next
        lea     ecx, [ecx + ecx * 4]
        lea     ecx, [eax + ecx * 2]
.exp_next:
        inc     rsi
        movzx   eax, byte [rsi]
        sub     eax, '0'
        cmp     eax, 9
        jbe     .exp_digit
        test    r9d, 0x200
        jz      .exp_add
        neg     ecx
.exp_add:
        add     r8d, ecx
        jmp     .value
.no_exponent:
        mov     rsi, r11
.value:
        ; RDX * 10^R8, with the 64 bits of the old coprocessor: 10^27 is
        ; still exact there.
        mov     [TempQ], rdx
        fild    qword [TempQ]
        mov     eax, r8d
        test    eax, eax
        jz      .sign
        jns     .positive
        neg     eax
.positive:
        cmp     eax, 4900
        jbe     .power
        mov     eax, 4900
.power:
        mov     dword [TempQ], 10
        fild    dword [TempQ]           ; 10, 100, 10^4, 10^8...
        fld1                            ; and the product
.power_next:
        shr     eax, 1
        jnc     .power_square
        fmul    st0, st1
.power_square:
        jz      .power_have
        fxch    st1
        fmul    st0, st0
        fxch    st1
        jmp     .power_next
.power_have:
        fstp    st1
        test    r8d, r8d
        js      .divide
        fmulp   st1, st0
        jmp     .sign
.divide:
        fdivp   st1, st0
.sign:
        test    r9d, 1
        jz      .done
        fchs
.done:
        fstp    qword [TempQ]
        movsd   xmm0, [TempQ]
        clc
        ret
.none:
        xorps   xmm0, xmm0
        stc
        ret

; ---------------------------------------------------------------------------
; text_value: RSI = text, RCX = how long -> XMM0 = what VAL makes of it.
; ---------------------------------------------------------------------------
text_value:
        push    rdi
        lea     rdi, [NumText]
        mov     edx, 500
.copy:                                  ; without its spaces
        test    ecx, ecx
        jz      .copied
        lodsb
        dec     ecx
        cmp     al, ' '
        je      .copy
        cmp     al, 9
        je      .copy
        stosb
        dec     edx
        jnz     .copy
.copied:
        xor     eax, eax
        stosb
        pop     rdi
        lea     rsi, [NumText]
        cmp     byte [rsi], '&'
        je      .base
        call    text_to_double
        ret
.base:
        inc     rsi
        mov     al, [rsi]
        and     al, not 32
        mov     ecx, 4
        cmp     al, 'H'
        je      .based
        mov     ecx, 3
        cmp     al, 'O'
        jne     .digits
.based:
        inc     rsi
.digits:
        xor     edx, edx
.digit:
        movzx   eax, byte [rsi]
        inc     rsi
        sub     eax, '0'
        cmp     eax, 9
        jbe     .have
        and     eax, not 32
        sub     eax, 'A' - '0' - 10
        cmp     eax, 10
        jb      .end
.have:
        mov     r8d, 1
        shl     r8d, cl
        cmp     eax, r8d
        jae     .end
        shl     rdx, cl
        add     rdx, rax
        jmp     .digit
.end:
        mov     rax, rdx
        shr     rax, 15
        cmp     rax, 1
        jne     .whole
        movsx   rdx, dx                 ; 16 bits: an INTEGER, with its sign
.whole:
        cvtsi2sd xmm0, rdx
        ret

op_val:
        mov     rcx, [rbp - 8]
        lea     rsi, [rcx + STR_TEXT]
        mov     ecx, [rcx + STR.Len]
        call    text_value
        mov     rcx, [rbp - 8]
        movsd   [rbp - 8], xmm0
        call    str_release
        next

; ---------------------------------------------------------------------------
; real_digits: XMM0 = a number -> all its digits, exactly: DigBuf (characters)
; and NDig. Its value is those digits * 10^DPoint. Neg = 1 if it's negative.
;
; The number is m * 2^e. For a negative e that's m * 5^-e / 10^-e, so either
; way the digits are those of a whole number: m multiplied by 2 or 5 again
; and again. BigNum holds it, 9 digits in each 32 bits.
; ---------------------------------------------------------------------------
real_digits:
        push    rbx
        push    rsi
        push    rdi
        movq    rax, xmm0
        mov     rdx, rax
        shr     rdx, 63
        mov     [Negative], edx
        btr     rax, 63
        mov     rcx, rax
        shr     rcx, 52                 ; RCX = the exponent
        mov     rdx, 1 shl 52
        dec     rdx
        and     rax, rdx
        jnz     .not_zero
        test    ecx, ecx
        jz      .zero
.not_zero:
        test    ecx, ecx
        jnz     .normal
        inc     ecx
        jmp     .have
.normal:
        bts     rax, 52
.have:
        sub     ecx, 1075
        mov     r8d, ecx                ; R8 = e
        bsf     rcx, rax                ; as few powers of 2 as possible
        shr     rax, cl
        add     r8d, ecx
        lea     rdi, [BigNum]
        mov     r9d, 1000000000
        xor     ebx, ebx                ; RBX = how many dwords
.first:
        xor     edx, edx
        div     r9
        mov     [rdi + rbx * 4], edx
        inc     ebx
        test    rax, rax
        jnz     .first
        mov     dword [DPoint], 0
        test    r8d, r8d
        jz      .digits
        js      .fives
.twos:
        mov     ecx, r8d
        cmp     ecx, 29
        jbe     .two
        mov     ecx, 29
.two:
        sub     r8d, ecx
        mov     esi, 1
        shl     esi, cl
        call    .multiply
        test    r8d, r8d
        jnz     .twos
        jmp     .digits
.fives:
        mov     [DPoint], r8d
        neg     r8d
.five:
        mov     esi, 1
        mov     ecx, r8d
        cmp     ecx, 13
        jbe     .five_count
        mov     ecx, 13
.five_count:
        sub     r8d, ecx
.five_power:
        lea     esi, [esi + esi * 4]
        dec     ecx
        jnz     .five_power
        call    .multiply
        test    r8d, r8d
        jnz     .five
        jmp     .digits
; .multiply: BigNum = BigNum * ESI
.multiply:
        xor     ecx, ecx
        xor     r10d, r10d              ; R10 = what's carried
.multiply_next:
        mov     eax, [rdi + rcx * 4]
        imul    rax, rsi
        add     rax, r10
        xor     edx, edx
        div     r9
        mov     [rdi + rcx * 4], edx
        mov     r10, rax
        inc     ecx
        cmp     ecx, ebx
        jb      .multiply_next
        test    r10, r10
        jz      .multiplied
        mov     rax, r10
        xor     edx, edx
        div     r9
        mov     [rdi + rcx * 4], edx
        inc     ebx
        test    eax, eax
        jz      .multiplied
        mov     [rdi + rcx * 4 + 4], eax
        inc     ebx
.multiplied:
        ret
.digits:
        lea     rsi, [DigBuf]
        mov     r10, rsi                ; R10 = where the next digits go
        mov     ecx, 10
.group:
        dec     ebx
        js      .all
        mov     eax, [rdi + rbx * 4]
        mov     r8d, 8
.digit:
        xor     edx, edx
        div     ecx
        add     dl, '0'
        mov     [r10 + r8], dl
        dec     r8d
        jns     .digit
        add     r10, 9
        jmp     .group
.all:                                   ; without the zeros in front
        xor     ecx, ecx
.front:
        cmp     byte [rsi + rcx], '0'
        jne     .front_done
        inc     ecx
        jmp     .front
.front_done:
        sub     r10, rsi
        sub     r10, rcx
        mov     [NDig], r10d
        mov     rdi, rsi
        add     rsi, rcx
        mov     ecx, r10d
        rep     movsb
        call    trim_digits
        jmp     .out
.zero:
        mov     byte [DigBuf], '0'
        mov     dword [NDig], 1
        mov     dword [DPoint], 0
.out:
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; trim_digits: without the zeros at the end.
trim_digits:
        lea     rdx, [DigBuf]
        mov     ecx, [NDig]
.next:
        cmp     ecx, 1
        jbe     .out
        cmp     byte [rdx + rcx - 1], '0'
        jne     .out
        dec     ecx
        inc     dword [DPoint]
        jmp     .next
.out:
        mov     [NDig], ecx
        ret

; round_digits: ECX = how many to keep at most.
round_digits:
        mov     eax, [NDig]
        sub     eax, ecx
        jbe     .out
        add     [DPoint], eax
        mov     [NDig], ecx
        lea     rdx, [DigBuf]
        cmp     byte [rdx + rcx], '5'
        jb      trim_digits
.up:
        test    ecx, ecx
        jz      .all_nines
        dec     ecx
        inc     byte [rdx + rcx]
        cmp     byte [rdx + rcx], '9'
        jbe     trim_digits
        mov     byte [rdx + rcx], '0'
        jmp     .up
.all_nines:
        mov     byte [rdx], '1'
        mov     eax, [NDig]
        add     [DPoint], eax
        mov     dword [NDig], 1
.out:
        ret

; ---------------------------------------------------------------------------
; number_text: ECX = a type, RAX = a number as it is on the value stack
; -> RSI = its text as STR$ gives it (in NumText), RCX = how long.
; ---------------------------------------------------------------------------
number_text:
        cmp     ecx, T_SNG
        jb      .whole
        je      .single
        movq    xmm0, rax
        call    real_digits
        mov     ecx, 16
        call    round_digits
        cmp     dword [NDig], 16        ; a 9 in the last place is most likely
        jne     .double_have            ; only a rounding error
        cmp     byte [DigBuf + 15], '9'
        jne     .double_have
        mov     ecx, 15
        call    round_digits
.double_have:
        mov     r8d, 'D'
        mov     r9d, 15                 ; with more digits than this in front
        mov     r10d, -17               ; or this far behind the point: D+20
        jmp     .real
.single:
        movd    xmm0, eax
        cvtss2sd xmm0, xmm0
        call    real_digits
        mov     ecx, 7
        call    round_digits
        mov     r8d, 'E'
        mov     r9d, 6
        mov     r10d, -8
.real:
        push    rdi
        lea     rdi, [NumText]
        mov     al, ' '
        cmp     dword [Negative], 0
        je      .sign
        mov     al, '-'
.sign:
        stosb
        lea     rsi, [DigBuf]
        mov     ecx, [NDig]
        cmp     byte [rsi], '0'
        je      .zero
        mov     edx, [DPoint]
        lea     eax, [ecx + edx - 1]    ; EAX = the exponent
        cmp     eax, r9d
        jg      .exponent
        mov     r11d, eax
        sub     r11d, ecx
        cmp     r11d, r10d
        jl      .exponent
        inc     eax                     ; EAX = digits before the point
        jle     .small
        cmp     eax, ecx
        jae     .no_point
        sub     ecx, eax
        xchg    eax, ecx
        rep     movsb
        mov     ecx, eax
        mov     al, '.'
        stosb
        rep     movsb
        jmp     .end
.no_point:
        sub     eax, ecx
        rep     movsb
        mov     ecx, eax
        mov     al, '0'
        rep     stosb
        jmp     .end
.small:
        mov     edx, ecx
        mov     ecx, eax
        neg     ecx
        mov     al, '.'
        stosb
        mov     al, '0'
        rep     stosb
        mov     ecx, edx
        rep     movsb
        jmp     .end
.zero:
        mov     byte [NumText], ' '
        mov     al, '0'
        stosb
        jmp     .end
.exponent:
        mov     edx, eax
        movsb
        dec     ecx
        jz      .exp_letter
        mov     al, '.'
        stosb
        rep     movsb
.exp_letter:
        mov     eax, r8d
        stosb
        mov     al, '+'
        test    edx, edx
        jns     .exp_sign
        mov     al, '-'
        neg     edx
.exp_sign:
        stosb
        mov     eax, edx
        mov     ecx, 100
        cmp     eax, ecx
        jb      .exp_two
        xor     edx, edx
        div     ecx
        add     al, '0'
        stosb
        mov     eax, edx
.exp_two:
        mov     ecx, 10
        xor     edx, edx
        div     ecx
        add     al, '0'
        mov     ah, dl
        add     ah, '0'
        stosw
.end:
        mov     byte [rdi], 0
        lea     rsi, [NumText]
        mov     rcx, rdi
        sub     rcx, rsi
        pop     rdi
        ret
.whole:
        push    rdi
        lea     rsi, [NumText + 40]
        mov     byte [rsi], 0
        mov     r8, rax
        test    rax, rax
        jns     .whole_digits
        neg     rax
.whole_digits:
        mov     ecx, 10
.whole_next:
        xor     edx, edx
        div     rcx
        add     dl, '0'
        dec     rsi
        mov     [rsi], dl
        test    rax, rax
        jnz     .whole_next
        dec     rsi
        mov     byte [rsi], ' '
        test    r8, r8
        jns     .whole_end
        mov     byte [rsi], '-'
.whole_end:
        lea     rcx, [NumText + 40]
        sub     rcx, rsi
        pop     rdi
        ret

op_str:
        cell    rcx
        vpop    rax
        call    number_text
        call    str_from
        vpush   rax
        next

; ---------------------------------------------------------------------------
; PRINT USING. The format is read again for each value: characters that mean
; nothing are copied, and the first field takes the value.
;
; op_print_using: how many, then their types. On the stack: the format and
; the values.
; ---------------------------------------------------------------------------
op_print_using:
        cell    r15                     ; R15 = how many
        mov     [UCount], r15
        mov     [UTypes], rbx
        lea     rbx, [rbx + r15 * 4]
        lea     rax, [r15 * 8 + 8]
        mov     rsi, rbp
        sub     rsi, rax                ; RSI = the format, then the values
        mov     rax, [rsi]
        mov     ecx, [rax + STR.Len]
        mov     [ULen], ecx
        add     rax, STR_TEXT
        mov     [UFormat], rax
        add     rsi, 8
        call    build_start
        xor     r8d, r8d                ; R8 = where we are in the format
        test    r15d, r15d
        jz      .print
        cmp     dword [ULen], 0
        je      rt_e5
.value:
        mov     rax, [UTypes]
        mov     ecx, [rax]
        add     qword [UTypes], 4
        mov     dword [UType], 2
        lodsq
        mov     [UString], rax
        cmp     ecx, T_STR
        je      .scan
        mov     dword [UType], 1
        push    r8
        call    load_digits
        pop     r8
.scan:
        push    rsi
        mov     [UStart], r8d
        call    using_scan
        pop     rsi
        dec     r15d
        jnz     .value
        test    r8d, r8d
        jz      .print
        mov     dword [UType], 0        ; what comes after the last one
        mov     [UStart], r8d
        call    using_scan
.print:
        mov     rsi, [BuildBase]
        mov     rcx, [BuildPtr]
        sub     rcx, rsi
        call    ch_text
        mov     r15, [UCount]           ; and take them all off the stack
        mov     rdi, [UTypes]
.drop:
        test    r15d, r15d
        jz      .drop_format
        dec     r15d
        sub     rdi, 4
        vpop    rcx
        cmp     dword [rdi], T_STR
        jne     .drop
        call    str_release
        jmp     .drop
.drop_format:
        vpop    rcx
        call    str_release
        next

; load_digits: ECX = a type, RAX = a number -> DigBuf, NDig, DPoint, Neg.
load_digits:
        mov     byte [UExpChar], 'E'
        cmp     ecx, T_SNG
        jb      .whole
        je      .single
        mov     byte [UExpChar], 'D'
        movq    xmm0, rax
        jmp     real_digits
.single:
        movd    xmm0, eax
        cvtss2sd xmm0, xmm0
        jmp     real_digits
.whole:
        push    rsi
        push    rdi
        call    number_text
        xor     eax, eax
        cmp     byte [rsi], '-'
        sete    al
        mov     [Negative], eax
        inc     rsi
        dec     ecx
        mov     [NDig], ecx
        mov     dword [DPoint], 0
        lea     rdi, [DigBuf]
        rep     movsb
        pop     rdi
        pop     rsi
        ret

; using_scan: R8D = a place in the format -> R8D = the place after the field
; that took the value (0: after the last one).
; While it runs: RSI = the format, R9D = x, a place in it.
using_scan:
        mov     rsi, [UFormat]
.scan:
        mov     dword [URounded], 0
.again:
        mov     rax, [BuildPtr]
        mov     [UMark], rax
        lea     rdi, [UZero]
        mov     ecx, (UZeroEnd - UZero) / 4
        xor     eax, eax
        rep     stosd
        lea     r9d, [r8d - 1]
.nextchar:
        inc     r9d
        cmp     r9d, [ULen]
        jae     .numeric
        movzx   eax, byte [rsi + r9]
        mov     edx, [UStage]
        cmp     edx, 2
        jb      .before
        cmp     edx, 4
        ja      .before
        cmp     al, '+'
        jne     .not_plus
        mov     dword [UTrailPlus], 1
        inc     r9d
        jmp     .numeric
.not_plus:
        cmp     al, '-'
        jne     .not_minus
        mov     dword [UTrailMinus], 1
        inc     r9d
        jmp     .numeric
.not_minus:
        cmp     edx, 4
        je      .before
        cmp     dword [rsi + r9], '^^^^'
        jne     .not_exponent
        mov     dword [UExpDigits], 2
        mov     dword [UStage], 4
        add     r9d, 3
        cmp     byte [rsi + r9 + 1], '^'
        jne     .nextchar
        inc     dword [UExpDigits]
        inc     r9d
        jmp     .nextchar
.not_exponent:
        cmp     edx, 3
        jne     .not_after
        cmp     al, '#'
        jne     .before
        inc     dword [UAfter]
        jmp     .nextchar
.not_after:
        cmp     al, ','
        jne     .before
        mov     dword [UCommas], 1
        inc     dword [UBefore]
        jmp     .nextchar
.before:
        cmp     edx, 2
        ja      .numeric
        cmp     al, '#'
        jne     .not_digit
        inc     dword [UBefore]
        mov     dword [UStage], 2
        jmp     .nextchar
.not_digit:
        cmp     al, '.'
        jne     .not_point
        mov     dword [UPoint], 1
        mov     dword [UStage], 3
        jmp     .nextchar
.not_point:
        cmp     edx, 1
        ja      .numeric
        mov     ecx, [rsi + r9]
        cmp     cx, '**'
        jne     .not_stars
        mov     dword [UStars], 1
        mov     dword [UBefore], 2
        mov     dword [UStage], 2
        inc     r9d
        cmp     byte [rsi + r9 + 1], '$'
        jne     .nextchar
        mov     dword [UDollar], 1
        inc     r9d
        jmp     .nextchar
.not_stars:
        cmp     cx, '$$'
        jne     .not_dollars
        mov     dword [UDollar], 1
        mov     dword [UBefore], 1
        mov     dword [UStage], 2
        inc     r9d
        jmp     .nextchar
.not_dollars:
        test    edx, edx
        jnz     .numeric
        cmp     al, '+'
        jne     .numeric
        mov     dword [ULeadPlus], 1
        mov     dword [UStage], 1
        jmp     .nextchar

; --- The end of what may be a field for a number.
.numeric:
        cmp     dword [UStage], 1
        jbe     .not_numeric
        mov     eax, [UBefore]
        or      eax, [UAfter]
        jz      .not_numeric
        cmp     dword [UType], 1
        jb      .out                    ; (there's no value left)
        ja      rt_e13
        mov     [UNext], r9d
        mov     ecx, [ULeadPlus]
        or      ecx, [UTrailPlus]
        or      ecx, [UTrailMinus]      ; ECX = 0: the sign needs a place
        cmp     dword [UExpDigits], 0
        je      .plain
        test    ecx, ecx
        jnz     .signed
        mov     dword [USign], 1
        dec     dword [UBefore]
        jns     .signed
        mov     dword [UBefore], 0
        dec     dword [UAfter]
        jnz     .signed
        mov     dword [UPoint], 0
        inc     dword [UBefore]
        jmp     .signed
.plain:
        test    ecx, ecx
        jnz     .commas
        cmp     dword [Negative], 0
        je      .commas
        dec     dword [UBefore]
        mov     dword [USign], 1
.commas:
        cmp     dword [UCommas], 0
        je      .signed
        mov     eax, [UBefore]
        mov     [UWithCommas], eax
        mov     ecx, eax
        sar     ecx, 2
        sub     eax, ecx
        mov     [UBefore], eax
.signed:
        cmp     dword [UBefore], 0
        jne     .size
        mov     eax, [NDig]
        add     eax, [DPoint]
        cmp     eax, 1
        jne     .size
        cmp     byte [DigBuf], '0'
        jne     .size
        dec     dword [DPoint]
.size:
        cmp     dword [UExpDigits], 0
        je      .size_plain
        cmp     dword [USign], 0
        je      .exp_size
        cmp     dword [Negative], 0
        jne     .exp_size
        cmp     dword [UBefore], 0
        jg      .exp_size
        mov     dword [USign], 0
        inc     dword [UBefore]
        cmp     dword [UBefore], 1
        jne     .exp_size
        cmp     dword [UAfter], 0
        jle     .exp_size
        dec     dword [UBefore]
        mov     dword [USign], 2
.exp_size:
        mov     eax, [UBefore]
        or      eax, [UAfter]
        jnz     .exp_value
        mov     dword [UCantFit], 1
        mov     dword [UBefore], 1
.exp_value:
        mov     eax, [UBefore]
        dec     eax                     ; (-1 if there are none)
        mov     ecx, [NDig]
        add     ecx, [DPoint]
        dec     ecx
        sub     ecx, eax
        mov     [UExp], ecx
        mov     eax, ecx
        test    eax, eax
        jns     .exp_positive
        neg     eax
.exp_positive:
        mov     ecx, 1                  ; ECX = how many digits it has
        cmp     eax, 10
        jb      .exp_digits
        inc     ecx
        cmp     eax, 100
        jb      .exp_digits
        inc     ecx
.exp_digits:
        cmp     ecx, [UExpDigits]
        jbe     .write
        mov     dword [UCantFit], 1
        mov     [UExpDigits], ecx
        jmp     .write
.size_plain:
        mov     eax, [NDig]
        add     eax, [DPoint]
        cmp     [UBefore], eax
        jge     .write
        mov     [UBefore], eax
        mov     dword [UCantFit], 1
        cmp     dword [UCommas], 0
        je      .write
        mov     ecx, eax
        dec     eax
        mov     edx, 0x55555556         ; / 3
        mul     edx
        add     edx, ecx
        mov     [UWithCommas], edx

; --- Write it. R10D = the next digit.
.write:
        xor     r10d, r10d
        cmp     dword [UCantFit], 0
        je      .lead_plus
        mov     al, '%'
        call    build_char
.lead_plus:
        cmp     dword [ULeadPlus], 0
        je      .body
        call    .sign_char
.body:
        cmp     dword [UExpDigits], 0
        je      .plain_body
        cmp     dword [UDollar], 0
        je      .exp_sign
        mov     al, '$'
        call    build_char
.exp_sign:
        cmp     dword [USign], 0
        je      .exp_before
        mov     al, '-'
        cmp     dword [Negative], 0
        jne     .exp_sign_put
        mov     al, '0'
        cmp     dword [USign], 2
        je      .exp_sign_put
        mov     al, ' '
.exp_sign_put:
        call    build_char
.exp_before:
        mov     ecx, [UBefore]
        call    .digits
        cmp     dword [UPoint], 0
        je      .exp_after
        mov     al, '.'
        call    build_char
.exp_after:
        mov     ecx, [UAfter]
        call    .digits
        call    .round
        jc      .again
        mov     al, [UExpChar]
        call    build_char
        mov     al, '+'
        mov     edx, [UExp]
        test    edx, edx
        jns     .exp_put
        mov     al, '-'
        neg     edx
.exp_put:
        call    build_char
        mov     eax, edx
        mov     ecx, [UExpDigits]
        cmp     ecx, 2
        jbe     .exp_two
        mov     ecx, 100
        xor     edx, edx
        div     ecx
        add     al, '0'
        call    build_char
        mov     eax, edx
.exp_two:
        mov     ecx, 10
        xor     edx, edx
        div     ecx
        add     al, '0'
        call    build_char
        mov     al, dl
        add     al, '0'
        call    build_char
        jmp     .after
.plain_body:
        cmp     dword [UCommas], 0
        jne     .plain_widths
        mov     eax, [UBefore]
        mov     [UWithCommas], eax
.plain_widths:
        mov     ecx, [NDig]
        add     ecx, [DPoint]           ; ECX = digits before the point
        xor     edx, edx
        test    ecx, ecx
        jns     .no_zeros
        mov     edx, ecx
        neg     edx
        xor     ecx, ecx
.no_zeros:
        mov     [UZeros], edx           ; zeros right after the point
        cmp     dword [UCommas], 0
        je      .width
        test    ecx, ecx
        jz      .width
        lea     eax, [ecx - 1]
        mov     edx, 0x55555556
        mul     edx
        add     ecx, edx
.width:
        mov     edi, ecx                ; EDI = characters before the point
        mov     ecx, [UWithCommas]
        sub     ecx, edi
        xor     r11d, r11d
        test    edi, edi
        jnz     .fill
        test    ecx, ecx
        jle     .fill
        inc     r11d                    ; R11 = 1: a zero in front of it
        dec     ecx
.fill:
        mov     al, ' '
        cmp     dword [UStars], 0
        je      .fill_next
        mov     al, '*'
.fill_next:
        test    ecx, ecx
        jle     .filled
        call    build_char
        dec     ecx
        jmp     .fill_next
.filled:
        cmp     dword [USign], 0
        je      .dollar
        mov     al, '-'
        call    build_char
.dollar:
        cmp     dword [UDollar], 0
        je      .zero
        mov     al, '$'
        call    build_char
.zero:
        test    r11d, r11d
        jz      .whole
        mov     al, '0'
        call    build_char
.whole:
        test    edi, edi
        jz      .point
        cmp     dword [UCommas], 0
        je      .whole_digit
        test    edi, 3
        jnz     .whole_digit
        mov     al, ','
        call    build_char
        jmp     .whole_next
.whole_digit:
        mov     ecx, 1
        call    .digits
.whole_next:
        dec     edi
        jmp     .whole
.point:
        cmp     dword [UPoint], 0
        je      .decimals
        mov     al, '.'
        call    build_char
.decimals:
        mov     edi, [UAfter]
.decimal:
        test    edi, edi
        jle     .decimals_done
        dec     edi
        cmp     dword [UZeros], 0
        je      .decimal_digit
        dec     dword [UZeros]
        mov     al, '0'
        call    build_char
        jmp     .decimal
.decimal_digit:
        mov     ecx, 1
        call    .digits
        jmp     .decimal
.decimals_done:
        call    .round
        jc      .again
.after:
        cmp     dword [UTrailPlus], 0
        je      .trail_minus
        call    .sign_char
.trail_minus:
        cmp     dword [UTrailMinus], 0
        je      .taken
        mov     al, '-'
        cmp     dword [Negative], 0
        jne     .trail_put
        mov     al, ' '
.trail_put:
        call    build_char
.taken:
        mov     r8d, [UNext]
.value_done:
        mov     dword [UType], 0
        cmp     r8d, [ULen]
        jb      .scan
        xor     r8d, r8d
.out:
        ret
.sign_char:
        mov     al, '-'
        cmp     dword [Negative], 0
        jne     build_char
        mov     al, '+'
        jmp     build_char
; .digits: ECX more digits, or zeros once there are none left.
.digits:
        test    ecx, ecx
        jle     .digits_out
        dec     ecx
        mov     al, '0'
        cmp     r10d, [NDig]
        jae     .digits_put
        lea     rdx, [DigBuf]
        mov     al, [rdx + r10]
        inc     r10d
.digits_put:
        call    build_char
        jmp     .digits
.digits_out:
        ret
; .round: if the first digit left out is 5 or more: round the number up, take
; back what was written, and do the field again (carry set).
.round:
        cmp     dword [URounded], 0
        jne     .round_no
        cmp     r10d, [NDig]
        jae     .round_no
        lea     rdx, [DigBuf]
        cmp     byte [rdx + r10], '5'
        jb      .round_no
        mov     dword [URounded], 1
        mov     rax, [UMark]
        mov     [BuildPtr], rax
        mov     ecx, r10d
.round_up:
        test    ecx, ecx
        jz      .round_new
        dec     ecx
        inc     byte [rdx + rcx]
        cmp     byte [rdx + rcx], '9'
        jbe     .round_yes
        mov     byte [rdx + rcx], '0'
        jmp     .round_up
.round_new:
        mov     ecx, [NDig]             ; a 1 in front of all of them
.round_move:
        test    ecx, ecx
        jz      .round_one
        mov     al, [rdx + rcx - 1]
        mov     [rdx + rcx], al
        dec     ecx
        jmp     .round_move
.round_one:
        mov     byte [rdx], '1'
        inc     dword [NDig]
.round_yes:
        stc
        ret
.round_no:
        clc
        ret

; --- Not a field for a number: one for a string, or just a character.
.not_numeric:
        movzx   eax, byte [rsi + r8]
        mov     ecx, -1
        cmp     al, '&'
        je      .string
        mov     ecx, 1
        cmp     al, '!'
        je      .string
        cmp     al, '\'
        jne     .character
.spaces:
        lea     eax, [r8d + ecx]
        cmp     eax, [ULen]
        jae     .character
        movzx   eax, byte [rsi + rax]
        inc     ecx
        cmp     al, ' '
        je      .spaces
        cmp     al, '\'
        jne     .character
.string:
        cmp     dword [UType], 1
        jb      .out
        je      rt_e13
        mov     rdi, [UString]
        mov     edx, [rdi + STR.Len]
        add     rdi, STR_TEXT
        cmp     ecx, -1
        jne     .string_size
        mov     ecx, edx
        inc     r8d
        jmp     .string_next
.string_size:
        add     r8d, ecx
.string_next:
        test    ecx, ecx
        jz      .value_done
        dec     ecx
        mov     al, ' '
        test    edx, edx
        jz      .string_put
        dec     edx
        mov     al, [rdi]
        inc     rdi
.string_put:
        call    build_char
        jmp     .string_next
.character:
        cmp     byte [rsi + r8], '_'    ; the next one as it is
        jne     .copy
        lea     eax, [r8d + 1]
        cmp     eax, [ULen]
        jae     .copy
        mov     r8d, eax
.copy:
        mov     al, [rsi + r8]
        call    build_char
        inc     r8d
        cmp     r8d, [ULen]
        jb      .scan
        xor     r8d, r8d
        cmp     dword [UType], 0
        je      .out
        cmp     dword [UStart], 0       ; round and round, without a field
        je      rt_e5
        mov     dword [UStart], 0
        jmp     .scan

; ---------------------------------------------------------------------------
; build: a text that's put together, as long as it needs to be.
;   build_start     nothing in it yet
;   build_char      AL = a character (changes nothing)
; BuildBase to BuildPtr is the text.
; ---------------------------------------------------------------------------
build_start:
        mov     rax, [BuildBase]
        test    rax, rax
        jnz     .have
        sys     DOS_ALLOC, 4096
        jc      out_of_memory
        mov     [BuildBase], rax
        lea     rcx, [rax + 4096]
        mov     [BuildEnd], rcx
.have:
        mov     [BuildPtr], rax
        ret
build_char:
        push    rdx
        mov     rdx, [BuildPtr]
        cmp     rdx, [BuildEnd]
        jae     .more
.put:
        mov     [rdx], al
        inc     rdx
        mov     [BuildPtr], rdx
        pop     rdx
        ret
.more:
        push    rax
        push    rcx
        push    r8
        push    r9
        push    r10
        push    r11
        mov     r8, [BuildEnd]
        sub     r8, [BuildBase]
        add     r8, r8
        push    r8
        sys     DOS_RESIZE, [BuildBase], r8
        pop     r8
        jc      out_of_memory
        sub     rax, [BuildBase]        ; (how far it moved)
        add     [BuildBase], rax
        add     [BuildPtr], rax
        add     [UMark], rax
        add     r8, [BuildBase]
        mov     [BuildEnd], r8
        pop     r11
        pop     r10
        pop     r9
        pop     r8
        pop     rcx
        pop     rax
        mov     rdx, [BuildPtr]
        jmp     .put

; build_string: RAX = what was put together, as a string.
build_string:
        push    rsi
        mov     rsi, [BuildBase]
        mov     rcx, [BuildPtr]
        sub     rcx, rsi
        call    str_from
        pop     rsi
        ret

; ---------------------------------------------------------------------------
; INT, FIX, SGN, RND, RANDOMIZE
; ---------------------------------------------------------------------------
; floor_xmm0: XMM0 = the whole number that's not above it
floor_xmm0:
        call    fix_xmm0                ; (XMM1 = the number)
        comisd  xmm0, xmm1
        jbe     .out
        mov     rax, 1.0
        movq    xmm1, rax
        subsd   xmm0, xmm1
.out:
        ret
fix_xmm0:
        movapd  xmm1, xmm0
        movq    rax, xmm0
        btr     rax, 63
        mov     rcx, 4503599627370496.0 ; from 2^52 on there's nothing after
        cmp     rax, rcx                ; the point
        jae     .out
        cvttsd2si rax, xmm0
        cvtsi2sd xmm0, rax
.out:
        ret

op_int_dbl:
        movsd   xmm0, [rbp - 8]
        call    floor_xmm0
        movsd   [rbp - 8], xmm0
        next
op_int_sng:
        cvtss2sd xmm0, [rbp - 8]
        call    floor_xmm0
        cvtsd2ss xmm0, xmm0
        movss   [rbp - 8], xmm0
        next
op_fix_dbl:
        movsd   xmm0, [rbp - 8]
        call    fix_xmm0
        movsd   [rbp - 8], xmm0
        next
op_fix_sng:
        cvtss2sd xmm0, [rbp - 8]
        call    fix_xmm0
        cvtsd2ss xmm0, xmm0
        movss   [rbp - 8], xmm0
        next
op_sgn:
        mov     rax, [rbp - 8]
        mov     rcx, rax
        add     rcx, rcx
        jz      .zero
        sar     rax, 63
        or      rax, 1
        mov     [rbp - 8], rax
        next
.zero:
        mov     qword [rbp - 8], 0
        next

op_rnd:
        mov     eax, 1.0
        vpush   rax
op_rnd1:
        mov     eax, [rbp - 8]
        mov     ecx, eax
        add     ecx, ecx
        jz      .last                   ; RND(0): the last one again
        test    eax, eax
        jns     .next
        mov     ecx, eax                ; RND(-n): n says where to start
        and     eax, 0xFFFFFF
        shr     ecx, 24
        add     eax, ecx
        mov     [RndSeed], eax
.next:
        imul    eax, [RndSeed], 16598013
        add     eax, 12820163
        and     eax, 0xFFFFFF
        mov     [RndSeed], eax
.last:
        mov     eax, [RndSeed]
        cvtsi2sd xmm0, rax
        mov     rax, 16777216.0
        movq    xmm1, rax
        divsd   xmm0, xmm1
        cvtsd2ss xmm0, xmm0
        movd    eax, xmm0
        mov     [rbp - 8], rax
        next

op_randomize:
        vpop    rax
        mov     rcx, 0x7FF8000000000000
        cmp     rax, rcx
        jne     .have
        call    timer_now               ; none given: the time
        movq    rax, xmm0
.have:
        shr     rax, 32
        mov     ecx, eax
        shr     ecx, 16
        xor     eax, ecx
        movzx   eax, ax
        shl     eax, 8
        movzx   ecx, byte [RndSeed]
        or      eax, ecx
        mov     [RndSeed], eax
        next

; ---------------------------------------------------------------------------
; SQR, SIN, COS, TAN, ATN, LOG, EXP and ^: each takes and returns a DOUBLE in
; XMM0. They're worked out with the 64 bits of the coprocessor.
; ---------------------------------------------------------------------------
op_math_sng:
        cell    rax
        add     rax, r14
        cvtss2sd xmm0, [rbp - 8]
        call    rax
        cvtsd2ss xmm0, xmm0
        movd    eax, xmm0
        mov     [rbp - 8], rax
        call    check_single
        next
op_math_dbl:
        cell    rax
        add     rax, r14
        movsd   xmm0, [rbp - 8]
        call    rax
        movsd   [rbp - 8], xmm0
        movq    rax, xmm0
        call    check_double
        next

macro to_fpu
{
        movsd   [TempQ], xmm0
        fld     qword [TempQ]
}
from_fpu:
        fstp    qword [TempQ]
        movsd   xmm0, [TempQ]
        ret

m_sqr:
        xorps   xmm1, xmm1
        comisd  xmm0, xmm1
        jb      rt_e5
        sqrtsd  xmm0, xmm0
        ret
m_log:
        xorps   xmm1, xmm1
        comisd  xmm0, xmm1
        jbe     rt_e5
        fldln2
        to_fpu
        fyl2x
        jmp     from_fpu
m_exp:
        to_fpu
        fldl2e
        fmulp   st1, st0
        call    two_to
        jmp     from_fpu
; two_to: ST0 = 2 ^ ST0
two_to:
        fld     st0
        frndint
        fsub    st1, st0
        fxch    st1                     ; the part after the point
        f2xm1
        fld1
        faddp   st1, st0
        fscale
        fstp    st1
        ret
m_atn:
        to_fpu
        fld1
        fpatan
        jmp     from_fpu
m_sin:
        call    quadrant
        jmp     sine
m_cos:
        call    quadrant
        inc     eax
sine:
        test    al, 1
        jnz     .cosine
        fsin
        jmp     .sign
.cosine:
        fcos
.sign:
        test    al, 2
        jz      from_fpu
        fchs
        jmp     from_fpu
m_tan:
        call    quadrant
        fptan                           ; the tangent, and a 1
        test    al, 1
        jnz     .other
        fstp    st0
        jmp     from_fpu
.other:
        fdivrp  st1, st0
        fchs
        jmp     from_fpu

; quadrant: ST0 = XMM0 less a whole number of times pi / 2, EAX = that number.
; pi / 2 is in three pieces, the first two short enough to be multiplied
; exactly.
quadrant:
        to_fpu
        fldpi
        fld1
        fadd    st0, st0
        fdivp   st1, st0                ; pi / 2
        fdivr   st0, st1
        frndint                         ; how many times
        fld     st0
        fistp   qword [TempQ]
        fld     tbyte [HalfPi]
        fmul    st0, st1
        fsubp   st2, st0
        fld     tbyte [HalfPi + 10]
        fmul    st0, st1
        fsubp   st2, st0
        fld     tbyte [HalfPi + 20]
        fmulp   st1, st0
        fsubp   st1, st0
        mov     eax, dword [TempQ]
        ret
HalfPi          dq      0xC90FDAA220000000
                dw      0x3FFF
                dq      0xB4611A6260000000
                dw      0x3FD8
                dq      0xCC51701B839A2520
                dw      0x3FB2

; m_pow: XMM0 to the power XMM1
m_pow:
        cvtsd2si rax, xmm1
        cvtsi2sd xmm2, rax
        ucomisd xmm2, xmm1
        jne     .real
        mov     rcx, rax
        test    rcx, rcx
        jns     .count
        neg     rcx
.count:
        cmp     rcx, 1 shl 20
        ja      .real
        ; A whole number: multiply.
        to_fpu
        fld1
.next:
        shr     ecx, 1
        jnc     .square
        fmul    st0, st1
.square:
        jz      .have
        fxch    st1
        fmul    st0, st0
        fxch    st1
        jmp     .next
.have:
        fstp    st1
        test    rax, rax
        jns     from_fpu
        fld1
        fdivrp  st1, st0
        jmp     from_fpu
.real:
        xorps   xmm2, xmm2
        comisd  xmm0, xmm2
        ja      .positive
        jb      .negative
        comisd  xmm1, xmm2              ; 0 ^ something
        jb      rt_e11
        ret
.negative:
        ; Only a whole number will do, and only a huge one comes here.
        ucomisd xmm2, xmm1
        jmp     rt_e5
.positive:
        movsd   [TempQ], xmm1
        fld     qword [TempQ]
        to_fpu
        fyl2x
        call    two_to
        jmp     from_fpu
