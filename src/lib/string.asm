; ===========================================================================
; SP-DOS - lib\string.asm
;
; Chapter 5: strings and numbers.
;
; An SP-DOS string is a row of 8-bit characters ending in a 0 byte.
;
;   str_len         how many characters
;   str_copy        copy one string to another place
;   char_upper      one character to upper case
;   str_upper       a whole string to upper case, in place
;   str_compare     compare two strings, ignoring case
;   str_skip_spaces step past spaces
;   str_to_utf16    8-bit string -> the firmware's 16-bit form
;   utf16_to_str    the firmware's 16-bit form -> 8-bit string
;   num_to_dec      a number -> decimal digits, optionally with commas
;   con_dec         print a number in decimal
;   str_to_num      decimal or 0x-hex digits -> a number
;
; All follow the firmware's calling convention (arguments in RCX, RDX, R8,
; R9; result in RAX; RBX, RSI, RDI, RBP, R12-R15 kept).
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; str_len: RCX = string. Returns RAX = number of characters before the 0.
; ---------------------------------------------------------------------------
str_len:
        xor     eax, eax
.next:
        cmp     byte [rcx + rax], 0
        je      .done
        inc     rax
        jmp     .next
.done:
        ret

; ---------------------------------------------------------------------------
; str_copy: copy a string, including its 0.
;   RCX = where to copy to, RDX = the string to copy.
;   Returns RAX = number of characters copied (not counting the 0).
; ---------------------------------------------------------------------------
str_copy:
        xor     eax, eax
.next:
        mov     r8b, [rdx + rax]
        mov     [rcx + rax], r8b
        test    r8b, r8b
        jz      .done
        inc     rax
        jmp     .next
.done:
        ret

; @book-begin upper
; ---------------------------------------------------------------------------
; char_upper: CL = a character. Returns AL = the same, in upper case.
; Lower-case letters are 32 more than their capitals ('a' = 97, 'A' = 65),
; so a letter from 'a' to 'z' just has 32 taken off.
; ---------------------------------------------------------------------------
char_upper:
        mov     al, cl
        cmp     al, 'a'
        jb      .done
        cmp     al, 'z'
        ja      .done
        sub     al, 32
.done:
        ret
; @book-end

; ---------------------------------------------------------------------------
; str_upper: change a string to upper case, in place. RCX = the string.
; ---------------------------------------------------------------------------
str_upper:
        mov     rdx, rcx
.next:
        mov     cl, [rdx]
        test    cl, cl
        jz      .done
        call    char_upper
        mov     [rdx], al
        inc     rdx
        jmp     .next
.done:
        ret

; @book-begin compare
; ---------------------------------------------------------------------------
; str_compare: compare two strings, ignoring upper and lower case.
;   RCX = first string, RDX = second string.
;   Returns EAX = 0 if they match, negative if the first comes earlier in
;   alphabetical order, positive if it comes later.
; ---------------------------------------------------------------------------
str_compare:
        push    rsi
        push    rdi
        mov     rsi, rcx
        mov     rdi, rdx
.next:
        mov     cl, [rsi]
        call    char_upper
        mov     r8b, al                 ; R8B = first string's character
        mov     cl, [rdi]
        call    char_upper              ; AL = second string's character
        cmp     r8b, al
        jne     .differ
        test    al, al                  ; both ended together: a match
        jz      .same
        inc     rsi
        inc     rdi
        jmp     .next
.differ:
        movzx   eax, al
        movzx   ecx, r8b
        sub     ecx, eax                ; first minus second
        mov     eax, ecx
        jmp     .done
.same:
        xor     eax, eax
.done:
        pop     rdi
        pop     rsi
        ret
; @book-end

; ---------------------------------------------------------------------------
; str_skip_spaces: RCX = somewhere in a string.
; Returns RAX = the first character there that isn't a space.
; ---------------------------------------------------------------------------
str_skip_spaces:
        mov     rax, rcx
.next:
        cmp     byte [rax], ' '
        jne     .done
        inc     rax
        jmp     .next
.done:
        ret

; ---------------------------------------------------------------------------
; str_to_utf16: convert an 8-bit string to the firmware's 16-bit form.
;   RCX = where to put the 16-bit string
;   RDX = the 8-bit string
;   R8  = the most characters there is room for (not counting the 0)
;   Returns RAX = characters converted. The result always ends in a 0.
; ---------------------------------------------------------------------------
str_to_utf16:
        xor     eax, eax
.next:
        cmp     rax, r8
        jae     .done
        movzx   r9d, byte [rdx + rax]
        test    r9d, r9d
        jz      .done
        mov     [rcx + rax*2], r9w      ; each 8-bit character becomes 16 bits
        inc     rax
        jmp     .next
.done:
        mov     word [rcx + rax*2], 0
        ret

; ---------------------------------------------------------------------------
; utf16_to_str: convert the firmware's 16-bit text to an 8-bit string.
;   RCX = where to put the 8-bit string
;   RDX = the 16-bit string
;   R8  = the most characters there is room for (not counting the 0)
;   Returns RAX = characters converted. A character that won't fit in 8
;   bits becomes '?'. The result always ends in a 0.
; ---------------------------------------------------------------------------
utf16_to_str:
        xor     eax, eax
.next:
        cmp     rax, r8
        jae     .done
        movzx   r9d, word [rdx + rax*2]
        test    r9d, r9d
        jz      .done
        cmp     r9d, 0xFF
        jbe     .fits
        mov     r9d, '?'
.fits:
        mov     [rcx + rax], r9b
        inc     rax
        jmp     .next
.done:
        mov     byte [rcx + rax], 0
        ret

; @book-begin dec
; ---------------------------------------------------------------------------
; num_to_dec: write a number as decimal digits.
;   RCX = the number (treated as never negative)
;   RDX = where to write the digits (at least 27 bytes: 20 digits,
;         6 commas and the 0)
;   R8  = 1 to put commas between thousands (1,234,567), 0 for none
;   Returns RAX = the number of characters written (not counting the 0).
;
; Dividing by 10 gives the last digit as the remainder, so the digits come
; out backwards. They are collected on the stack, then copied out in the
; right order.
; ---------------------------------------------------------------------------
num_to_dec:
        push    rdi
        sub     rsp, 32                 ; room for up to 26 characters
        mov     rdi, rdx                ; RDI = where the answer goes
        mov     rax, rcx                ; RAX = what's left of the number
        mov     r10, 10
        xor     r9d, r9d                ; R9 = characters collected
        xor     r11d, r11d              ; R11 = digits since the last comma
.digit:
        test    r8, r8                  ; commas wanted?
        jz      .no_comma
        cmp     r11, 3                  ; three digits since the last one?
        jne     .no_comma
        mov     byte [rsp + r9], ','
        inc     r9
        xor     r11d, r11d
.no_comma:
        xor     edx, edx
        div     r10                     ; RAX = number / 10, RDX = remainder
        add     dl, '0'                 ; the remainder is the next digit
        mov     [rsp + r9], dl
        inc     r9
        inc     r11
        test    rax, rax
        jnz     .digit                  ; until nothing is left

        xor     eax, eax                ; copy them out, last collected first
.copy:
        dec     r9
        mov     dl, [rsp + r9]
        mov     [rdi + rax], dl
        inc     rax
        test    r9, r9
        jnz     .copy
        mov     byte [rdi + rax], 0
        add     rsp, 32
        pop     rdi
        ret
; @book-end

; ---------------------------------------------------------------------------
; con_dec: print a number in decimal.
;   RCX = the number, RDX = 1 for commas between thousands, 0 for none.
; ---------------------------------------------------------------------------
con_dec:
        sub     rsp, 40 + 32
        mov     r8, rdx
        lea     rdx, [rsp + 40]
        call    num_to_dec
        lea     rcx, [rsp + 40]
        call    con_puts
        add     rsp, 40 + 32
        ret

; @book-begin parse
; ---------------------------------------------------------------------------
; str_to_num: read a number from a string.
;   RCX = the string. Leading spaces are skipped. Digits are decimal, or
;         hexadecimal if they start with 0x.
;   Returns RAX = the number, RDX = the first character after it.
;   The carry flag is set if there was no number there, or it was too big
;   for 64 bits.
; ---------------------------------------------------------------------------
str_to_num:
        push    rbx
        call    str_skip_spaces
        mov     rdx, rax                ; RDX walks along the digits
        xor     eax, eax                ; RAX = the number so far
        mov     ebx, 10                 ; RBX = the base: 10, or 16 for 0x
        cmp     byte [rdx], '0'
        jne     .first
        mov     cl, [rdx + 1]
        or      cl, 0x20                ; 'X' or 'x' -> 'x'
        cmp     cl, 'x'
        jne     .first
        add     rdx, 2
        mov     ebx, 16
.first:
        mov     r9, rdx                 ; to check that we saw a digit
.next:
        movzx   ecx, byte [rdx]
        sub     ecx, '0'
        cmp     ecx, 9
        jbe     .have                   ; '0'-'9'
        cmp     ebx, 16
        jne     .end
        movzx   ecx, byte [rdx]
        or      ecx, 0x20               ; 'A'-'F' -> 'a'-'f'
        sub     ecx, 'a'
        cmp     ecx, 5
        ja      .end
        add     ecx, 10                 ; 'a'-'f' are 10 to 15
.have:
        mov     r8, rdx                 ; (MUL changes RDX; keep our place)
        mul     rbx                     ; number = number * base + digit
        jc      .too_big                ; (MUL sets carry if it overflowed)
        mov     rdx, r8
        add     rax, rcx
        jc      .too_big
        inc     rdx
        jmp     .next
.end:
        cmp     rdx, r9                 ; no digits at all?
        je      .none
        clc
        pop     rbx
        ret
.too_big:
        mov     rdx, r8
.none:
        stc
        pop     rbx
        ret
; @book-end
