; ===========================================================================
; SP-DOS - programs\basic\output.asm
;
; PRINT and WRITE, to the screen and to files.
;
; A channel is something that can be printed to. It knows what column it's
; in, for commas and TAB. The screen is one (ScreenChan), and each open file
; is one (files.asm).
;
; The screen works in one of three ways (OutMode):
;
;   OUT_STREAM  the output goes to a file. CLS, COLOR and the rest do nothing.
;   OUT_CONSOLE a program that only prints. Its text goes to SP-DOS's screen
;               like any other program's, and is also kept in the screen's
;               page (screen.asm).
;   OUT_FULL    from the first CLS, COLOR, LOCATE or SCREEN on, the program
;               has the whole screen, and all of it is drawn from the page.
; ===========================================================================

OUT_STREAM      = 0
OUT_CONSOLE     = 1
OUT_FULL        = 2

; --- Channels --------------------------------------------------------------
C.Mode          = 0                     ; byte: 0 the screen, or I, O, A, R, B
C.PastEnd       = 1                     ; byte: the last GET ran past the end
C.Col           = 4                     ; dword: the column, from 0
C.Width         = 8                     ; dword: how wide, or 0: no end
C.RecLen        = 12                    ; dword
C.Handle        = 16
C.Last          = 24                    ; RANDOM: the last record used
C.Data          = 32                    ; INPUT: the whole file; else a buffer
C.Len           = 40                    ; how much is in it
C.Pos           = 48                    ; where we are
C.Fields        = 56                    ; FIELD's list, or 0
C_SIZE          = 64
FILE_BUF        = 8192

; ---------------------------------------------------------------------------
; channels_init: how the screen works for this run.
; ---------------------------------------------------------------------------
channels_init:
        fninit
        lea     rax, [ScreenChan]
        mov     [CurChan], rax
        sys     DOS_ISCONSOLE, STDIN
        mov     [KeysAreKeys], al
        call    clock_init
        call    screen_init
        sys     DOS_ISCONSOLE, STDOUT
        mov     ecx, OUT_STREAM
        test    eax, eax
        jz      .have
        mov     ecx, OUT_CONSOLE
        mov     dword [ScreenChan + C.Width], 80
.have:
        mov     [OutMode], cl
        sys     DOS_SCREEN
        mov     [ConsoleCols], eax
        mov     cl, [ShotName]
        or      cl, [InEditor]
        jz      .out
        mov     byte [OutMode], OUT_CONSOLE
        call    go_full
        jmp     mode_changed
.out:
        ret

; channel_chars: RSI = characters, RCX = how many: to the channel, as they are.
; ch_text does that too, but starts a new line first if they don't fit on this
; one. (Both change only what SP-DOS calls change, RSI and RDI.)
ch_text:
        mov     r8, [CurChan]
        mov     edx, [r8 + C.Width]
        test    edx, edx
        jz      ch_raw
        mov     eax, [r8 + C.Col]
        test    eax, eax
        jz      ch_raw
        add     rax, rcx
        cmp     rax, rdx
        jbe     ch_raw
        xor     eax, eax
.line_feed:
        cmp     rax, rcx
        jae     .new_line
        cmp     byte [rsi + rax], 10
        je      ch_raw
        inc     rax
        jmp     .line_feed
.new_line:
        push    rsi
        push    rcx
        call    ch_newline
        pop     rcx
        pop     rsi
ch_raw:
        test    rcx, rcx
        jz      .out
        mov     r8, [CurChan]
        mov     al, [r8 + C.Mode]
        test    al, al
        jnz     .columns
        cmp     byte [OutMode], OUT_STREAM
        jne     screen_write
.columns:
        ; The column: from the last line feed on.
        mov     edx, [r8 + C.Col]
        xor     r9d, r9d
.column:
        inc     edx
        cmp     byte [rsi + r9], 10
        jne     .column_next
        xor     edx, edx
.column_next:
        inc     r9
        cmp     r9, rcx
        jb      .column
        mov     [r8 + C.Col], edx
        test    al, al
        jnz     file_write
; std_write: RSI, RCX: to the standard output, through a buffer.
std_write:
        mov     edx, [StdLen]
        lea     rdi, [StdBuf]
        add     rdi, rdx
.next:
        test    rcx, rcx
        jz      .done
        cmp     edx, STD_BUF
        jb      .put
        mov     [StdLen], edx
        push    rcx
        call    std_flush
        pop     rcx
        jmp     std_write
.put:
        movsb
        inc     edx
        dec     rcx
        jmp     .next
.done:
        mov     [StdLen], edx
.out:
        ret
ch_raw.out      = std_write.out

; std_flush: show what's waiting in the buffer.
std_flush:
        mov     r8d, [StdLen]
        test    r8d, r8d
        jz      .out
        mov     dword [StdLen], 0
        cmp     byte [OutMode], OUT_CONSOLE
        jne     .write
        ; SP-DOS's own text has no line-drawing characters.
        lea     rdi, [StdBuf]
        lea     rdx, [Plain437]
        mov     ecx, r8d
.char:
        movzx   eax, byte [rdi]
        test    al, al
        jns     .kept
        mov     al, [rdx + rax]
        mov     [rdi], al
.kept:
        inc     rdi
        dec     ecx
        jnz     .char
.write:
        sys     DOS_WRITE, STDOUT, addr StdBuf, r8
.out:
        ret

; ch_spaces: ECX = how many.
ch_spaces:
        test    ecx, ecx
        jle     .out
        mov     eax, ecx
        cmp     ecx, 64
        jbe     .part
        mov     ecx, 64
.part:
        sub     eax, ecx
        push    rax
        lea     rsi, [Spaces]
        call    ch_raw
        pop     rcx
        jmp     ch_spaces
.out:
        ret
ch_newline:
        lea     rsi, [NewLine]
        mov     ecx, 2
        jmp     ch_raw
NewLine         db      13, 10
Spaces          db      64 dup ' '

; ch_zero: RSI = text that ends with a 0.
ch_zero:
        xor     ecx, ecx
.next:
        cmp     byte [rsi + rcx], 0
        je      ch_text
        inc     ecx
        jmp     .next

; --- PRINT -----------------------------------------------------------------
op_to_screen:
        lea     rax, [ScreenChan]
        mov     [CurChan], rax
        next
op_to_file:
        call    file_number
        mov     [CurChan], rax
        next

op_print_int:
        mov     ecx, T_INT
        jmp     print_number
op_print_sng:
        mov     ecx, T_SNG
        jmp     print_number
op_print_dbl:
        mov     ecx, T_DBL
print_number:
        vpop    rax
        call    number_text
        mov     word [rsi + rcx], ' '   ; (and a 0 after it)
        inc     ecx
        call    ch_text
        next
op_print_str:
        mov     rax, [rbp - 8]
        lea     rsi, [rax + STR_TEXT]
        mov     ecx, [rax + STR.Len]
        call    ch_text
        vpop    rcx
        call    str_release
        next
op_print_line:
        call    ch_newline
        lea     rax, [ScreenChan]
        cmp     [CurChan], rax
        jne     .done
        cmp     byte [OutMode], OUT_CONSOLE
        jne     .done
        call    std_flush
.done:
        next
op_print_comma:
        mov     r8, [CurChan]
        mov     eax, [r8 + C.Col]
        mov     r9d, eax
        xor     edx, edx
        mov     ecx, 14
        div     ecx
        inc     eax
        imul    eax, eax, 14            ; EAX = where the next zone starts
        mov     ecx, [r8 + C.Width]
        test    ecx, ecx
        jz      .spaces
        cmp     eax, ecx
        jae     op_print_line
.spaces:
        mov     ecx, eax
        sub     ecx, r9d
        call    ch_spaces
        next
op_tab:
        call    arg_long
        test    eax, eax
        jg      .positive
        mov     eax, 1
.positive:
        dec     eax                     ; (from 0)
        mov     r8, [CurChan]
        mov     ecx, [r8 + C.Width]
        test    ecx, ecx
        jz      .have
        cmp     eax, ecx
        jb      .have
        xor     edx, edx
        div     ecx
        mov     eax, edx
.have:
        mov     r15d, eax
        cmp     eax, [r8 + C.Col]
        jae     .spaces
        call    ch_newline
.spaces:
        mov     r8, [CurChan]
        mov     ecx, r15d
        sub     ecx, [r8 + C.Col]
        call    ch_spaces
        next
op_spc:
        call    arg_long
        test    eax, eax
        jg      .positive
        xor     eax, eax
.positive:
        mov     r8, [CurChan]
        mov     ecx, [r8 + C.Width]
        test    ecx, ecx
        jz      .have
        xor     edx, edx
        div     ecx
        mov     eax, edx
.have:
        push    rax                     ; (as one piece: it may need a new line)
        call    build_start
        pop     rcx
.next:
        test    ecx, ecx
        jz      .print
        mov     al, ' '
        call    build_char
        dec     ecx
        jmp     .next
.print:
        mov     rsi, [BuildBase]
        mov     rcx, [BuildPtr]
        sub     rcx, rsi
        call    ch_text
        next

; op_write: a type, and 1 if a comma comes after it.
op_write:
        cell    rcx
        cell    r15
        vpop    rax
        push    rax
        push    rcx
        call    build_start
        pop     rcx
        pop     rax
        cmp     ecx, T_STR
        je      .string
        call    number_text
        cmp     byte [rsi], ' '
        jne     .number
        inc     rsi
        dec     ecx
.number:
        lodsb
        call    build_char
        dec     ecx
        jnz     .number
        jmp     .comma
.string:
        mov     rdi, rax
        lea     rsi, [rax + STR_TEXT]
        mov     ecx, [rax + STR.Len]
        mov     al, '"'
        call    build_char
.string_next:
        test    ecx, ecx
        jz      .string_end
        lodsb
        call    build_char
        dec     ecx
        jmp     .string_next
.string_end:
        mov     al, '"'
        call    build_char
        mov     rcx, rdi
        call    str_release
.comma:
        test    r15d, r15d
        jz      .print
        mov     al, ','
        call    build_char
.print:
        mov     rsi, [BuildBase]
        mov     rcx, [BuildPtr]
        sub     rcx, rsi
        call    ch_text
        next

; ---------------------------------------------------------------------------
; fatal_message: "File not found (error 53) in line 9 of GAME.BAS", on a line
; of its own: [FatalCode], [FatalLine].
; ---------------------------------------------------------------------------
fatal_message:
        lea     rax, [ScreenChan]
        mov     [CurChan], rax
        cmp     dword [rax + C.Col], 0
        je      .fresh
        call    ch_newline
.fresh:
        cmp     dword [FatalCode], 0
        je      .break
        mov     eax, [FatalCode]
        call    error_text
        mov     rsi, rax
        call    ch_zero
        lea     rsi, [t_error]
        call    ch_zero
        mov     eax, [FatalCode]
        call    ch_decimal
        lea     rsi, [t_in_line]
        jmp     .line
.break:
        lea     rsi, [t_break]
.line:
        call    ch_zero
        mov     eax, [FatalLine]
        and     eax, 0xFFFFFF
        call    ch_decimal
        lea     rsi, [t_of]
        call    ch_zero
        mov     eax, [FatalLine]
        shr     eax, 24
        mov     rsi, [MainName]
        jz      .short
        lea     rsi, [FileNames]
        mov     rsi, [rsi + rax * 8]
.short:
        mov     rax, rsi                ; only its last name
.name:
        mov     cl, [rax]
        inc     rax
        cmp     cl, '/'
        jne     .name_next
        mov     rsi, rax
.name_next:
        test    cl, cl
        jnz     .name
        call    ch_zero
        call    ch_newline
        jmp     std_flush
t_error         db      ' (error ', 0
t_in_line       db      ') in line ', 0
t_break         db      'Break in line ', 0
t_of            db      ' of ', 0
ch_decimal:
        mov     eax, eax
        mov     ecx, T_INT
        call    number_text
        inc     rsi
        dec     ecx
        jmp     ch_text

; ---------------------------------------------------------------------------
; The time. clock_init finds out how fast the processor's own counter runs.
;   clock_ms        RAX = thousandths of a second since then
;   timer_now       XMM0 = seconds since midnight
; ---------------------------------------------------------------------------
clock_init:
        push    rsi
        cmp     qword [ClockPerMs], 0
        jne     .known
        rdtsc
        shl     rdx, 32
        lea     rsi, [rdx + rax]
        sys     DOS_WAIT, 20000
        rdtsc
        shl     rdx, 32
        add     rax, rdx
        sub     rax, rsi
        xor     edx, edx
        mov     ecx, 20
        div     rcx
        or      rax, 1
        mov     [ClockPerMs], rax
.known:
        rdtsc
        shl     rdx, 32
        add     rax, rdx
        mov     [ClockStart], rax
        sys     DOS_GETDATE
        movzx   eax, dl                 ; seconds
        shr     edx, 8
        movzx   ecx, dl                 ; minutes
        shr     edx, 8
        imul    edx, edx, 60
        add     edx, ecx
        imul    edx, edx, 60
        add     eax, edx
        mov     [ClockDay], eax
        pop     rsi
        ret
clock_ms:
        rdtsc
        shl     rdx, 32
        add     rax, rdx
        sub     rax, [ClockStart]
        xor     edx, edx
        div     qword [ClockPerMs]
        ret
timer_now:
        call    clock_ms
        mov     ecx, [ClockDay]
        imul    rcx, rcx, 1000
        add     rax, rcx
        xor     edx, edx
        mov     ecx, 86400000
        div     rcx
        cvtsi2sd xmm0, rdx
        mov     eax, 1000
        cvtsi2sd xmm1, eax
        divsd   xmm0, xmm1
        ret

op_timer:
        call    timer_now
        cvtsd2ss xmm0, xmm0
        movd    eax, xmm0
        vpush   rax
        next
op_date:                                ; MM-DD-YYYY
        sys     DOS_GETDATE
        mov     r8d, eax
        lea     rdi, [NumText]
        shr     eax, 8
        movzx   eax, al
        call    two_digits
        mov     al, '-'
        stosb
        movzx   eax, r8b
        call    two_digits
        mov     al, '-'
        stosb
        mov     eax, r8d
        shr     eax, 16
        mov     ecx, 100
        xor     edx, edx
        div     ecx
        mov     r8d, edx
        call    two_digits
        mov     eax, r8d
        call    two_digits
        jmp     time_text
op_time:                                ; HH:MM:SS
        sys     DOS_GETDATE
        mov     r8d, edx
        lea     rdi, [NumText]
        mov     eax, edx
        shr     eax, 16
        call    two_digits
        mov     al, ':'
        stosb
        mov     eax, r8d
        shr     eax, 8
        movzx   eax, al
        call    two_digits
        mov     al, ':'
        stosb
        movzx   eax, r8b
        call    two_digits
time_text:
        lea     rsi, [NumText]
        mov     rcx, rdi
        sub     rcx, rsi
        call    str_from
        vpush   rax
        next
two_digits:
        mov     ecx, 10
        xor     edx, edx
        div     ecx
        add     al, '0'
        add     dl, '0'
        mov     [rdi], al
        mov     [rdi + 1], dl
        add     rdi, 2
        ret
