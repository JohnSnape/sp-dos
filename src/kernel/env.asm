; ===========================================================================
; SP-DOS - kernel\env.asm
;
; Chapter 11: the environment: named settings, such as PATH and PROMPT.
;
; Like MS-DOS's environment, it's one block of memory holding strings of
; the form NAME=value, each ending in a 0, one after another. An empty
; string (a 0 on its own) marks the end:
;
;     P A T H = / S Y S T E M / S P D O S 0 P R O M P T = $ P > 0 0
;
; Names are kept in upper case and matched without regard to case.
;
;   env_get     find a variable's value      (DOS_GETENV)
;   env_set     set, change or remove one    (DOS_SETENV)
;   env_enum    the Nth variable, for SET    (DOS_ENVENUM)
; ===========================================================================

ENV_SIZE        = 4096

section '.text' code executable readable

; ---------------------------------------------------------------------------
; env_find: RCX = a name (ending in 0).
;   Returns RAX = the start of its "NAME=value" string, RDX = the value.
;   Carry set if there's no such variable (RAX = ERR_NOT_FOUND).
; ---------------------------------------------------------------------------
env_find:
        push    rsi
        push    rdi
        lea     rdi, [EnvArea]          ; RDI = the string being looked at
.entry:
        cmp     byte [rdi], 0
        je      .none                   ; the empty string at the end
        mov     rsi, rcx                ; compare the name, character by character
        xor     edx, edx
.char:
        mov     al, [rsi + rdx]
        cmp     al, 'a'                 ; upper-case the name's character
        jb      .cmp
        cmp     al, 'z'
        ja      .cmp
        sub     al, 32
.cmp:
        test    al, al
        jz      .name_end
        cmp     al, [rdi + rdx]         ; (stored names are upper case already)
        jne     .skip
        inc     rdx
        jmp     .char
.name_end:
        cmp     byte [rdi + rdx], '='   ; the stored name must end here too
        jne     .skip
        mov     rax, rdi
        lea     rdx, [rdi + rdx + 1]    ; the value starts after the '='
        pop     rdi
        pop     rsi
        clc
        ret
.skip:
        inc     rdi                     ; step past this string and its 0
        cmp     byte [rdi - 1], 0
        jne     .skip
        jmp     .entry
.none:
        mov     eax, ERR_NOT_FOUND
        pop     rdi
        pop     rsi
        stc
        ret

; ---------------------------------------------------------------------------
; env_end: Returns RAX = the address of the final empty string.
; ---------------------------------------------------------------------------
env_end:
        lea     rax, [EnvArea]
.entry:
        cmp     byte [rax], 0
        je      .done
.skip:
        inc     rax
        cmp     byte [rax - 1], 0
        jne     .skip
        jmp     .entry
.done:
        ret

; ---------------------------------------------------------------------------
; env_get: RCX = a name. Returns RAX = its value (a string inside the
; environment: read it, don't change it). Carry set if it isn't set.
; ---------------------------------------------------------------------------
env_get:
        call    env_find
        jc      .out
        mov     rax, rdx
.out:
        ret

; @book-begin envset
; ---------------------------------------------------------------------------
; env_set: RCX = a name, RDX = its new value (0, or an empty string, to
; remove the variable).
;   Carry set with ERR_BAD_NAME for a name that isn't letters, digits and
;   _, or ERR_NO_MEMORY if the environment is full.
;
; Any old "NAME=value" is removed first, by moving everything after it
; down over it. The new one is then added at the end.
; ---------------------------------------------------------------------------
env_set:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rbx, rcx                ; RBX = name
        mov     r12, rdx                ; R12 = value

        ; Check the name: 1 or more letters, digits or _.
        xor     ecx, ecx
.check:
        mov     al, [rbx + rcx]
        test    al, al
        jz      .checked
        inc     rcx
        cmp     al, '_'
        je      .check
        cmp     al, '0'
        jb      .bad_name
        cmp     al, '9'
        jbe     .check
        or      al, 0x20                ; letters: either case
        cmp     al, 'a'
        jb      .bad_name
        cmp     al, 'z'
        jbe     .check
.bad_name:
        mov     eax, ERR_BAD_NAME
        stc
        jmp     .out
.checked:
        test    rcx, rcx
        jz      .bad_name               ; an empty name

        ; Remove the old one, if there is one.
        mov     rcx, rbx
        call    env_find
        jc      .removed
        mov     rdi, rax                ; RDI = where it starts
        mov     rsi, rax
.past:
        inc     rsi                     ; RSI = just after its 0
        cmp     byte [rsi - 1], 0
        jne     .past
        call    env_end
        lea     rcx, [rax + 1]          ; copy up to and including the end mark
.slide:
        mov     al, [rsi]
        mov     [rdi], al
        inc     rsi
        inc     rdi
        cmp     rsi, rcx
        jb      .slide
.removed:
        test    r12, r12                ; no value: that's all
        jz      .ok
        cmp     byte [r12], 0
        je      .ok

        ; Will "NAME=value" plus the end mark fit?
        mov     rcx, rbx
        call    str_len
        mov     rsi, rax
        mov     rcx, r12
        call    str_len
        lea     rsi, [rsi + rax + 2]    ; name + '=' + value + its 0
        call    env_end
        mov     rdi, rax                ; RDI = where it goes
        lea     rcx, [rdi + rsi + 1]    ; ...and the new end mark after it
        lea     rdx, [EnvArea + ENV_SIZE]
        cmp     rcx, rdx
        ja      .full

        mov     rsi, rbx                ; the name, in upper case
.name:
        mov     cl, [rsi]
        test    cl, cl
        jz      .equals
        call    char_upper
        mov     [rdi], al
        inc     rsi
        inc     rdi
        jmp     .name
.equals:
        mov     byte [rdi], '='
        inc     rdi
        mov     rsi, r12                ; the value, as given
.value:
        mov     al, [rsi]
        mov     [rdi], al
        inc     rsi
        inc     rdi
        test    al, al
        jnz     .value
        mov     byte [rdi], 0           ; the new end mark
.ok:
        clc
        jmp     .out
.full:
        mov     eax, ERR_NO_MEMORY
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; env_enum: RCX = 0, 1, 2... Returns RAX = that variable's "NAME=value"
; string. Carry set when RCX is past the last one.
; ---------------------------------------------------------------------------
env_enum:
        lea     rax, [EnvArea]
.entry:
        cmp     byte [rax], 0
        je      .none
        test    rcx, rcx
        jz      .found
        dec     rcx
.skip:
        inc     rax
        cmp     byte [rax - 1], 0
        jne     .skip
        jmp     .entry
.found:
        clc
        ret
.none:
        mov     eax, ERR_NOT_FOUND
        stc
        ret

section '.data' data readable writeable

EnvArea         rb      ENV_SIZE        ; all zeros: an empty environment
