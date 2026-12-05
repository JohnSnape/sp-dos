; ===========================================================================
; SP-DOS - programs\find.asm
;
; Chapter 18: FIND, the lines that contain some text.
;
;   FIND [-V] [-C] [-N] [-I] text [file ...]
;
;   -V  the lines that DON'T contain the text
;   -C  only count them
;   -N  put each line's number in front of it, like [12]
;   -I  upper and lower case don't matter
;
; With no file named, FIND reads standard input: CATALOG | FIND "TXT".
; Put the text in quotes if it has spaces in it. For each file it shows a
; heading, ---------- NAME, then the lines.
;
; Exit code: 0 if any line was found, 1 if none was, 2 for a mistake (no
; text given, an unknown option, a file that can't be opened). Batch files
; (chapter 19) can test it with IF RESULT.
; ===========================================================================

include 'program.inc'

        program main

main:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     r12, rcx                ; R12 = the command line

        ; --- First pass: the options and the text --------------------------
        mov     rsi, r12
        xor     ebx, ebx                ; RBX = files named
.opt:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .opts_done
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .not_option
        cmp     al, '?'
        je      .help
        cmp     al, 'V'
        je      .opt_v
        cmp     al, 'C'
        je      .opt_c
        cmp     al, 'N'
        je      .opt_n
        cmp     al, 'I'
        je      .opt_i
        lea     rcx, [Arg]
        call    bad_option
        jmp     .usage_error
.opt_v:
        mov     byte [Invert], 1
        jmp     .opt
.opt_c:
        mov     byte [CountOnly], 1
        jmp     .opt
.opt_n:
        mov     byte [Numbers], 1
        jmp     .opt
.opt_i:
        mov     byte [AnyCase], 1
        jmp     .opt
.not_option:
        cmp     byte [HaveText], 0
        jne     .a_file
        mov     byte [HaveText], 1      ; the first word that isn't an
        lea     rcx, [Text]             ; option is the text
        lea     rdx, [Arg]
        call    str_copy
        jmp     .opt
.a_file:
        inc     rbx
        jmp     .opt
.opts_done:
        cmp     byte [HaveText], 0
        jne     .have_text
        dos     DOS_EPUTS, addr t_notext
        jmp     .usage_error
.have_text:
        cmp     byte [AnyCase], 0
        je      .sources
        lea     rcx, [Text]
        call    str_upper

        ; --- Second pass: each file, or standard input ----------------------
.sources:
        test    rbx, rbx
        jnz     .files
        mov     ecx, STDIN
        xor     edx, edx                ; (no heading)
        call    find_in
        jmp     .finished
.files:
        mov     rsi, r12
        xor     r13d, r13d              ; R13 = 1 once the text was skipped
.file:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .finished
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jnc     .file                   ; options were dealt with
        test    r13, r13
        jnz     .open
        mov     r13d, 1                 ; this one's the text
        jmp     .file
.open:
        dos     DOS_OPEN, addr Arg, OPEN_READ
        jc      .no_file
        mov     rdi, rax
        mov     rcx, rdi
        lea     rdx, [Arg]
        call    find_in
        dos     DOS_CLOSE, rdi
        jmp     .file
.no_file:
        mov     ecx, eax
        lea     rdx, [Arg]
        call    show_error
        mov     byte [Failed], 1
        jmp     .file

.finished:
        mov     eax, 2                  ; a file couldn't be read: 2
        cmp     byte [Failed], 0
        jne     .out
        xor     eax, eax                ; found something: 0
        cmp     byte [FoundAny], 0
        jne     .out
        mov     eax, 1                  ; nothing found: 1
        jmp     .out
.help:
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.usage_error:
        mov     eax, 2
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; find_in: RCX = a handle to read, RDX = a name for the heading (0: none).
; Show (or count) the lines that match.
; ---------------------------------------------------------------------------
find_in:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rsi, rdx                ; RSI = the name, or 0
        mov     rdx, rcx
        lea     rcx, [Reader]
        call    rd_init
        xor     ebx, ebx                ; RBX = line number
        xor     edi, edi                ; RDI = lines that matched
        test    rsi, rsi
        jz      .line
        cmp     byte [CountOnly], 0
        jne     .line                   ; (-C: the heading comes at the end)
        call    .heading
        dos     DOS_PUTC, 10
.line:
        lea     rcx, [Reader]
        lea     rdx, [Line]
        mov     r8d, LINE_MAX
        call    rd_line
        jc      .end
        inc     rbx
        lea     rcx, [Line]             ; the line to search: as it is, or
        cmp     byte [AnyCase], 0       ; an upper-case copy for -I
        je      .search
        lea     rcx, [LineUp]
        lea     rdx, [Line]
        call    str_copy
        lea     rcx, [LineUp]
        call    str_upper
        lea     rcx, [LineUp]
.search:
        lea     rdx, [Text]
        call    find_text
        setnc   al                      ; AL = 1 if it's there
        xor     al, [Invert]            ; -V turns that round
        jz      .line
        inc     rdi
        mov     byte [FoundAny], 1
        cmp     byte [CountOnly], 0
        jne     .line
        cmp     byte [Numbers], 0
        je      .show
        dos     DOS_PUTC, '['
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTC, ']'
.show:
        dos     DOS_PUTS, addr Line
        dos     DOS_PUTC, 10
        jmp     .line
.end:
        cmp     byte [CountOnly], 0
        je      .out
        test    rsi, rsi
        jz      .count
        call    .heading
        dos     DOS_PUTS, addr t_colon
.count:
        dos     DOS_PUTDEC, rdi, 0
        dos     DOS_PUTC, 10
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; .heading: "---------- NAME" (no new line).
.heading:
        sub     rsp, 40
        dos     DOS_PUTS, addr t_dashes
        dos     DOS_PUTS, rsi
        add     rsp, 40
        ret

; @book-begin search
; ---------------------------------------------------------------------------
; find_text: is the text somewhere in the line?
;   RCX = the line, RDX = the text. Carry clear if it's there.
;
; Try the text against the line at each starting place in turn: compare
; character by character until the text runs out (found it) or a
; character differs (move the start along one and try again). If the line
; runs out first, the text isn't there.
; ---------------------------------------------------------------------------
find_text:
.start:
        xor     eax, eax                ; RAX = how far along the text
.compare:
        mov     r8b, [rdx + rax]
        test    r8b, r8b
        jz      .found                  ; all of the text matched
        mov     r9b, [rcx + rax]
        test    r9b, r9b
        jz      .not_found              ; the line ran out first
        cmp     r8b, r9b
        jne     .next_start
        inc     rax
        jmp     .compare
.next_start:
        inc     rcx                     ; try one character further along
        jmp     .start
.found:
        clc
        ret
.not_found:
        stc
        ret
; @book-end

t_help  db      'FIND [-V] [-C] [-N] [-I] text [file ...]', 10
        db      'Shows the lines of the files (or of standard input) that', 10
        db      'contain the text. Put it in quotes if it has spaces in it.', 10
        db      '  -V  the lines that don''t contain it', 10
        db      '  -C  only count them', 10
        db      '  -N  show line numbers', 10
        db      '  -I  upper and lower case don''t matter', 10, 0
t_notext db     'FIND needs some text to look for. Type FIND -? for help.', 10, 0
t_dashes db     '---------- ', 0
t_colon db      ': ', 0
Invert   db     0
CountOnly db    0
Numbers  db     0
AnyCase  db     0
HaveText db     0
FoundAny db     0
Failed   db     0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Buffers: reserved space at the very end takes no room in the file
; (the loader clears it).
Arg     rb      LINE_MAX + 1
Text    rb      LINE_MAX + 1
Line    rb      LINE_MAX + 1
LineUp  rb      LINE_MAX + 1
Reader  rb      RD_SIZE
