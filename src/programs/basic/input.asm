; ===========================================================================
; SP-DOS - programs\basic\input.asm
;
; The keyboard: INKEY$, INPUT, ON KEY; the time that passes: SLEEP, ON TIMER;
; and READ, which takes its values from the program's own DATA.
;
; A key is kept in 16 bits: its character, or, for one that has none, what
; INKEY$ gives after CHR$(0), * 256.
; ===========================================================================

KEYS_MAX        = 64                    ; keys waiting (a power of 2)
FIELDS_MAX      = 60                    ; values in one INPUT

; From the firmware's scan codes 1 to 20: Up, Down, Right, Left, Home, End,
; Insert, Delete, PgUp, PgDn, F1 to F10.
ScanCodes       db      72, 80, 77, 75, 71, 79, 82, 83, 73, 81
                db      59, 60, 61, 62, 63, 64, 65, 66, 67, 68
                db      133, 134

; ---------------------------------------------------------------------------
; machine_tick: now and then, while a program runs: keys, and the screen.
; ---------------------------------------------------------------------------
machine_tick:
        mov     dword [BreakCount], BREAK_EVERY
        call    clock_ms
        mov     rcx, rax
        sub     rcx, [TickAt]
        cmp     rcx, 8
        jb      .out
        mov     [TickAt], rax
        call    keys_pump
        jmp     screen_show_soon
.out:
        ret

; char_437: EAX = a character as SP-DOS has it -> EAX = where it is in the PC's
; own characters; carry set if it isn't.
char_437:
        cmp     eax, 128
        jb      .ok
        cmp     eax, 255
        ja      .no
        lea     rdx, [Plain437]
        mov     ecx, 128
.next:
        cmp     [rdx + rcx], al
        je      .found
        inc     cl
        jnz     .next
.no:
        stc
        ret
.found:
        mov     eax, ecx
.ok:
        clc
        ret

; keys_pump: take the keys that have been pressed. Ctrl-C ends the program.
keys_pump:
        call    sound_tick
        sys     DOS_KEYPEEK
        jc      .out
        sys     DOS_GETKEY
        mov     ecx, eax
        shr     ecx, 16                 ; ECX = the scan code
        movzx   eax, ax
        cmp     eax, 3
        je      .break
        test    eax, eax
        jnz     .character
        cmp     ecx, 23
        je      .escape
        dec     ecx
        cmp     ecx, 22
        jae     keys_pump
        lea     rdx, [ScanCodes]
        movzx   eax, byte [rdx + rcx]
        call    key_event
        shl     eax, 8
        jmp     .put
.escape:
        mov     eax, 27
        jmp     .put
.character:
        call    char_437
        jc      keys_pump
.put:
        mov     ecx, [KeyCount]
        cmp     ecx, KEYS_MAX
        jae     keys_pump
        inc     dword [KeyCount]
        add     ecx, [KeyFirst]
        and     ecx, KEYS_MAX - 1
        lea     rdx, [KeyQueue]
        mov     [rdx + rcx * 2], ax
        jmp     keys_pump
.break:
        xor     eax, eax
        jmp     rt_fatal
.out:
        ret

; key_take: EAX = the next key; carry set if there's none.
key_take:
        cmp     dword [KeyCount], 0
        je      .none
        dec     dword [KeyCount]
        mov     ecx, [KeyFirst]
        lea     rdx, [KeyQueue]
        movzx   eax, word [rdx + rcx * 2]
        inc     ecx
        and     ecx, KEYS_MAX - 1
        mov     [KeyFirst], ecx
        clc
        ret
.none:
        stc
        ret
; key_wait: the same, but wait for one.
key_wait:
        call    screen_show
.wait:
        call    keys_pump
        call    key_take
        jnc     .out
        sys     DOS_WAIT, 2000
        jmp     .wait
.out:
        ret

; key_string: EAX = a key -> RAX = INKEY$'s string for it.
key_string:
        test    eax, 0xFF00
        jz      str_one
        push    rax
        mov     ecx, 2
        call    str_new
        pop     rcx
        mov     byte [rax + STR_TEXT], 0
        mov     [rax + STR_TEXT + 1], ch
        ret

op_inkey:
        cmp     byte [KeysAreKeys], 0
        je      .none
        call    screen_show_soon
        cmp     byte [OutMode], OUT_CONSOLE
        jne     .take
        call    std_flush
.take:
        call    keys_pump
        call    key_take
        jc      .none
        call    key_string
        vpush   rax
        next
.none:
        jmp     op_empty

; --- Events ----------------------------------------------------------------
; KeyState: for each of the 31 keys, 0 off, 1 on, 2 stopped. KeyPending: 1 if
; it was pressed. KeyHandlers: where its GOSUB goes, or 0.

; key_event: EAX = a key's code after CHR$(0) (kept): is ON KEY waiting for it?
key_event:
        cmp     byte [AnyEvents], 0
        je      .out
        push    rbx
        lea     ecx, [eax - 58]         ; F1 is 59
        cmp     ecx, 10
        jbe     .key
        mov     ecx, 11
        cmp     eax, 72
        je      .key
        inc     ecx
        cmp     eax, 75
        je      .key
        inc     ecx
        cmp     eax, 77
        je      .key
        inc     ecx
        cmp     eax, 80
        je      .key
        mov     ecx, 30
        cmp     eax, 133
        je      .key
        inc     ecx
        cmp     eax, 134
        je      .key
        mov     ecx, 15                 ; or one that KEY n, ... defined?
        lea     rdx, [KeyDefined]
.defined:
        cmp     [rdx + rcx], al
        je      .key
        inc     ecx
        cmp     ecx, 26
        jb      .defined
        jmp     .done
.key:
        test    ecx, ecx
        jz      .done
        lea     rdx, [KeyHandlers]
        cmp     qword [rdx + rcx * 8], 0
        je      .done
        lea     rdx, [KeyState]
        cmp     byte [rdx + rcx], 0
        je      .done
        lea     rdx, [KeyPending]
        mov     byte [rdx + rcx], 1
        mov     byte [AnyPending], 1
.done:
        pop     rbx
.out:
        ret

op_events:
        looped
        cmp     byte [AnyEvents], 0
        je      .none
        cmp     byte [InEvent], 0
        jne     .none
        cmp     byte [TimerState], 0
        je      .keys
        cmp     qword [TimerEvery], 0
        je      .keys
        call    clock_ms
        cmp     rax, [TimerNext]
        jb      .timer
        add     rax, [TimerEvery]
        mov     [TimerNext], rax
        mov     byte [TimerPending], 1
.timer:
        cmp     byte [TimerPending], 0
        je      .keys
        cmp     byte [TimerState], 1
        jne     .keys
        mov     byte [TimerPending], 0
        mov     r15, [TimerHandler]
        jmp     .go
.keys:
        cmp     byte [AnyPending], 0
        je      .none
        mov     ecx, 1
        lea     rdx, [KeyPending]
        lea     r8, [KeyState]
.key:
        cmp     byte [rdx + rcx], 0
        je      .next
        cmp     byte [r8 + rcx], 1
        jne     .next
        mov     byte [rdx + rcx], 0
        lea     rdx, [KeyHandlers]
        mov     r15, [rdx + rcx * 8]
        jmp     .go
.next:
        inc     ecx
        cmp     ecx, 32
        jb      .key
.none:
        next
.go:
        ; As if there was a GOSUB here; its RETURN lets others come.
        mov     byte [InEvent], 1
        cmp     r12, r13
        jne     .in_proc
        call    gosub_push
        mov     rdx, [GosubPtr]
        mov     qword [rdx - 8], 1
        mov     rbx, r15
        next
.in_proc:
        ; The handler is in the module's code and we're in a SUB: run it in a
        ; frame of its own, with the module's variables.
        mov     [EventFrame], r12
        call    gosub_push
        mov     rdx, [GosubPtr]
        mov     [rdx - 8], r12
        mov     rax, [r13 + F.Gosub]    ; (its RETURN has to find it)
        mov     [EventGosub], rax
        lea     rax, [rdx - 16]
        mov     [r13 + F.Gosub], rax
        mov     rax, [r13 + F.Eval]
        mov     [EventEval], rax
        mov     [r13 + F.Eval], rbp
        mov     r12, r13
        mov     rbx, r15
        next

op_on_timer:
        cell    r15
        add     r15, rbx
        movsd   xmm0, [rbp - 8]
        sub     rbp, 8
        mov     eax, 1000
        cvtsi2sd xmm1, eax
        mulsd   xmm0, xmm1
        cvtsd2si rax, xmm0
        cmp     rax, 1000
        jl      rt_e5
        cmp     rax, 86400000
        jg      rt_e5
        mov     [TimerEvery], rax
        mov     [TimerHandler], r15
        call    clock_ms
        add     rax, [TimerEvery]
        mov     [TimerNext], rax
        mov     byte [AnyEvents], 1
        next
op_timer_state:
        cell    r15
        cmp     r15d, 1
        jne     .put
        cmp     [TimerState], r15b
        je      .put
        call    clock_ms
        add     rax, [TimerEvery]
        mov     [TimerNext], rax
.put:
        mov     [TimerState], r15b
        test    r15d, r15d
        jnz     .done
        mov     byte [TimerPending], 0
.done:
        next
op_on_key:
        cell    r15
        add     r15, rbx
        call    arg_long
        dec     eax
        cmp     eax, 31
        jae     rt_e5
        lea     rdx, [KeyHandlers + 8]
        mov     [rdx + rax * 8], r15
        mov     byte [AnyEvents], 1
        next
op_key_state:
        cell    r15
        call    arg_long
        cmp     eax, 31
        ja      rt_e5
        lea     rdx, [KeyState]
        lea     r8, [KeyPending]
        mov     ecx, eax
        test    eax, eax
        jnz     .next
        inc     ecx                     ; KEY(0): all of them
.next:
        mov     [rdx + rcx], r15b
        test    r15d, r15d
        jnz     .step
        mov     [r8 + rcx], r15b
.step:
        inc     ecx
        test    eax, eax
        jnz     .done
        cmp     ecx, 32
        jb      .next
.done:
        next
op_key_define:
        vpop    rsi
        call    arg_long
        lea     ecx, [eax - 1]
        cmp     ecx, 10
        jb      .done                   ; (the text for F1 to F10: there's no bar)
        sub     ecx, 14
        cmp     ecx, 11
        jae     rt_e5
        cmp     dword [rsi + STR.Len], 2
        jne     rt_e5
        mov     cl, [rsi + STR_TEXT + 1]
        lea     rdx, [KeyDefined]
        mov     [rdx + rax], cl
.done:
        mov     rcx, rsi
        call    str_release
        next

; SLEEP: so many seconds, or until a key.
op_sleep:
        call    screen_show
        mov     rdx, [rbp - 8]
        sub     rbp, 8
        mov     rcx, 0x7FF8000000000000
        xor     esi, esi                ; ESI = 1: there's an end
        cmp     rdx, rcx
        je      .start
        movq    xmm0, rdx
        mov     eax, 1000
        cvtsi2sd xmm1, eax
        mulsd   xmm0, xmm1
        cvtsd2si rax, xmm0
        test    rax, rax
        jz      .start
        js      .done
        inc     esi
        mov     rdi, rax
        call    clock_ms
        add     rdi, rax                ; RDI = when
.start:
        test    esi, esi
        jnz     .wait
        cmp     byte [KeysAreKeys], 0
        je      .done
.wait:
        mov     r15d, [KeyCount]
        call    keys_pump
        cmp     [KeyCount], r15d
        ja      .done
        test    esi, esi
        jz      .nap
        call    clock_ms
        cmp     rax, rdi
        jae     .done
.nap:
        sys     DOS_WAIT, 1000
        jmp     .wait
.done:
        next

; ---------------------------------------------------------------------------
; input_line: one line from the keyboard (or from the standard input, if
; that's a file), in the build buffer.
; ---------------------------------------------------------------------------
input_line:
        call    build_start
        call    screen_show
        cmp     byte [KeysAreKeys], 0
        je      .file
        mov     byte [CursorOn], 1
.key:
        mov     byte [Dirty], 1
        call    key_wait
        cmp     eax, 13
        je      .enter
        cmp     eax, 8
        je      .back
        cmp     eax, 27
        je      .clear
        cmp     eax, 32
        jb      .key
        cmp     eax, 255
        ja      .key
        mov     rcx, [BuildPtr]
        sub     rcx, [BuildBase]
        cmp     ecx, 255
        jae     .key
        call    build_char
        mov     [NumText], al
        lea     rsi, [NumText]
        mov     ecx, 1
        call    ch_raw
        call    screen_show
        jmp     .key
.back:
        call    .erase
        jmp     .key
.clear:
        call    .erase
        jnc     .clear
        jmp     .key
.erase:                                 ; carry set if there's nothing
        mov     rax, [BuildPtr]
        cmp     rax, [BuildBase]
        je      .nothing
        dec     qword [BuildPtr]
        cmp     byte [OutMode], OUT_STREAM
        je      .erase_console
        cmp     dword [CurCol], 1
        jbe     .erased
        dec     dword [CurCol]
        mov     al, ' '
        call    page_put
        call    col_sync
        cmp     byte [OutMode], OUT_CONSOLE
        jne     .erased
.erase_console:
        lea     rsi, [t_erase]
        mov     ecx, 3
        call    std_write
        call    std_flush
.erased:
        clc
        ret
.nothing:
        stc
        ret
.enter:
        mov     byte [CursorOn], 0
        mov     byte [Dirty], 1
        ret
.file:
        call    stdin_char
        jc      .end
.file_next:
        cmp     al, 10
        je      .out
        cmp     al, 13
        je      .skip
        call    build_char
.skip:
        call    stdin_char
        jnc     .file_next
.out:
        cmp     byte [OutMode], OUT_STREAM
        je      .done
        mov     rsi, [BuildBase]        ; so that the screen looks right
        mov     rcx, [BuildPtr]
        sub     rcx, rsi
        jmp     ch_raw
.done:
        ret
.end:
        rterr   62
t_erase         db      8, ' ', 8

; stdin_char: AL = the next character of the standard input. Carry: the end.
stdin_char:
        mov     ecx, [StdinPos]
        cmp     ecx, [StdinLen]
        jb      .have
        sys     DOS_READ, STDIN, addr StdinBuf, STD_BUF
        jc      .none
        test    eax, eax
        jz      .none
        mov     [StdinLen], eax
        xor     ecx, ecx
.have:
        lea     rdx, [StdinBuf]
        mov     al, [rdx + rcx]
        inc     ecx
        mov     [StdinPos], ecx
        clc
        ret
.none:
        mov     dword [StdinPos], 0
        mov     dword [StdinLen], 0
        stc
        ret

; ---------------------------------------------------------------------------
; INPUT: 1 for a question mark, how many, and their types. The prompt is on
; the stack. The answers wait in InValues, as strings, for op_input_value.
; ---------------------------------------------------------------------------
op_input:
        cell    rax
        mov     [InMark], eax
        cell    rax
        mov     [InStay], eax
        cell    rax
        mov     [InCount], eax
        cmp     eax, FIELDS_MAX
        ja      rt_e5
        mov     [InTypes], rbx
        lea     rbx, [rbx + rax * 4]
        lea     rax, [ScreenChan]
        mov     [CurChan], rax
.ask:
        mov     rax, [rbp - 8]
        lea     rsi, [rax + STR_TEXT]
        mov     ecx, [rax + STR.Len]
        call    ch_text
        cmp     dword [InMark], 0
        je      .read
        lea     rsi, [t_question]
        mov     ecx, 2
        call    ch_text
.read:
        call    input_line
        call    answer_end
        call    input_free
        xor     eax, eax
        call    build_char              ; a 0 at the end
        mov     rsi, [BuildBase]
        xor     r15d, r15d              ; R15 = how many so far
.field:
        cmp     byte [rsi], ' '
        jne     .first
        inc     rsi
        jmp     .field
.first:
        cmp     byte [rsi], '"'
        je      .quoted
        mov     rdi, rsi
.next:
        mov     al, [rsi]
        test    al, al
        jz      .trim
        cmp     al, ','
        je      .trim
        inc     rsi
        jmp     .next
.trim:
        mov     rcx, rsi
.trim_next:
        cmp     rcx, rdi
        jbe     .have
        cmp     byte [rcx - 1], ' '
        jne     .have
        dec     rcx
        jmp     .trim_next
.quoted:
        inc     rsi
        mov     rdi, rsi
.quoted_next:
        mov     al, [rsi]
        test    al, al
        jz      .quoted_end
        cmp     al, '"'
        je      .quoted_end
        inc     rsi
        jmp     .quoted_next
.quoted_end:
        mov     rcx, rsi
.quoted_skip:
        mov     al, [rsi]
        test    al, al
        jz      .have
        cmp     al, ','
        je      .have
        inc     rsi
        jmp     .quoted_skip
.have:                                  ; RDI to RCX
        cmp     r15d, [InCount]
        jae     .again
        sub     rcx, rdi
        push    rsi
        mov     rsi, rdi
        call    str_from
        pop     rsi
        lea     rcx, [InValues]
        mov     [rcx + r15 * 8], rax
        mov     rcx, [InTypes]
        cmp     dword [rcx + r15 * 4], T_STR
        je      .good
        ; It has to look like a number.
        push    rsi
        lea     rsi, [rax + STR_TEXT]
        cmp     byte [rsi], 0
        je      .number
        cmp     byte [rsi], '&'
        je      .number
        call    text_to_double
        jc      .not_number
        cmp     byte [rsi], 0
        je      .number
.not_number:
        pop     rsi
        inc     r15d
        jmp     .again
.number:
        pop     rsi
.good:
        inc     r15d
        cmp     byte [rsi], 0
        je      .end
        inc     rsi
        jmp     .field
.end:
        cmp     r15d, [InCount]
        jne     .again
        vpop    rcx
        call    str_release
        next
.again:
        cmp     dword [InStay], 0
        je      .redo
        call    ch_newline
.redo:
        lea     rsi, [t_redo]
        call    ch_zero
        call    ch_newline
        jmp     .ask
t_question      db      '? '
t_redo          db      'Redo from start', 0

; answer_end: to the next line after an answer, unless it was INPUT; or
; LINE INPUT;.
answer_end:
        cmp     dword [InStay], 0
        je      ch_newline
        ret

; input_free: the answers of the INPUT before.
input_free:
        push    rsi
        lea     rsi, [InValues]
        mov     r8d, FIELDS_MAX
.next:
        mov     rcx, [rsi]
        test    rcx, rcx
        jz      .step
        mov     qword [rsi], 0
        push    r8
        call    str_release
        pop     r8
.step:
        add     rsi, 8
        dec     r8d
        jnz     .next
        pop     rsi
        ret

op_input_value:
        cell    rdx
        cell    r15
        lea     rcx, [InValues]
        mov     rax, [rcx + rdx * 8]
        cmp     r15d, T_STR
        je      .string
        lea     rsi, [rax + STR_TEXT]
        mov     ecx, [rax + STR.Len]
        call    text_value
        movq    rax, xmm0
        vpush   rax
        next
.string:
        inc     dword [rax + STR.Ref]
        vpush   rax
        next

op_line_input:
        cell    rax
        mov     [InStay], eax
        lea     rax, [ScreenChan]
        mov     [CurChan], rax
        mov     rax, [rbp - 8]
        lea     rsi, [rax + STR_TEXT]
        mov     ecx, [rax + STR.Len]
        call    ch_text
        call    input_line
        call    answer_end
        call    build_string
        call    result
        next

; INPUT$(n [, file])
op_input_chars:
        mov     rax, [rbp - 8]
        mov     rcx, 0x7FF8000000000000
        cmp     rax, rcx
        jne     file_chars
        sub     rbp, 8
        call    arg_long
        lea     ecx, [eax - 1]
        cmp     ecx, 32767
        jae     rt_e5
        mov     r15d, eax
        call    build_start
        call    screen_show
.next:
        cmp     byte [KeysAreKeys], 0
        je      .file
        call    key_wait
        test    eax, 0xFF00
        jz      .character
        push    rax
        xor     eax, eax
        call    build_char
        pop     rax
        mov     al, ah
.character:
        call    build_char
        jmp     .step
.file:
        call    stdin_char
        jc      input_line.end
        call    build_char
.step:
        dec     r15d
        jnz     .next
        call    build_string
        vpush   rax
        next

; --- READ and RESTORE ------------------------------------------------------
; DataTab: for each item its string, and 1 if it was in quotes.
op_read_number:
        call    read_item
        cmp     qword [rdx + 8], 0
        je      .number
        rterr   2
.number:
        inc     dword [DataPos]
        lea     rsi, [rax + STR_TEXT]
        mov     ecx, [rax + STR.Len]
        call    text_value
        movq    rax, xmm0
        vpush   rax
        next
op_read_string:
        call    read_item
        inc     dword [DataPos]
        inc     dword [rax + STR.Ref]
        vpush   rax
        next
read_item:
        mov     edx, [DataPos]
        cmp     edx, [DataCount]
        jae     .none
        shl     rdx, 4
        add     rdx, [DataTab]
        mov     rax, [rdx]
        ret
.none:
        rterr   4
op_restore:
        cell    rax
        mov     [DataPos], eax
        next
