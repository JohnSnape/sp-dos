; ===========================================================================
; SP-DOS - programs\template\template.asm
;
; Chapter 18: a template for a loadable command. Copy it, rename it, and
; fill in the part marked "the work". It reads its command line one word
; at a time, knows -? (help) and one option, and reads lines from a file
; named on the command line, or from standard input if none is named, so
; it works on its own, with < and in a pipe.
;
;   TEMPLATE [-N] [file]    shows each line, -N with its number
;
; (The build checks this file but doesn't put it on the boot disk.)
; ===========================================================================

include 'program.inc'

        program main

; @book-begin template
; ---------------------------------------------------------------------------
; main: RCX = the command line, RDX = our own pathname.
; Returns RAX = the exit code: 0 all went well, 2 something was wrong.
; ---------------------------------------------------------------------------
main:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx                ; RSI = where we are in the line
        mov     qword [Handle], STDIN   ; no file named: standard input

        ; --- The command line, one word at a time -------------------------
.word:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .words_done
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .name                   ; not an option: the file's name
        cmp     al, '?'
        je      .help
        cmp     al, 'N'
        jne     .bad_option
        mov     byte [Numbers], 1
        jmp     .word
.name:
        dos     DOS_OPEN, addr Arg, OPEN_READ
        jc      .no_file
        mov     [Handle], rax
        jmp     .word
.words_done:
        lea     rcx, [Reader]
        mov     rdx, [Handle]
        call    rd_init

        ; --- The work: one line at a time ---------------------------------
        xor     ebx, ebx                ; RBX = line number
.line:
        lea     rcx, [Reader]
        lea     rdx, [Line]
        mov     r8d, LINE_MAX
        call    rd_line
        jc      .done
        inc     rbx
        cmp     byte [Numbers], 0
        je      .show
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_colon
.show:
        dos     DOS_PUTS, addr Line
        dos     DOS_PUTC, 10
        jmp     .line

.done:
        xor     eax, eax                ; (an open file is closed by SP-DOS
        jmp     .out                    ; when the program ends)
.help:
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.bad_option:
        lea     rcx, [Arg]
        call    bad_option
        mov     eax, 2
        jmp     .out
.no_file:
        mov     ecx, eax
        lea     rdx, [Arg]
        call    show_error
        mov     eax, 2
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

t_help  db      'TEMPLATE [-N] [file]', 10
        db      'Shows each line of the file (or of standard input), -N with', 10
        db      'its number.', 10, 0
t_colon db      ': ', 0
Handle  dq      0
Numbers db      0

include '..\lib\proglib.asm'
include '..\..\lib\string.asm'

; Buffers: reserved space at the very end takes no room in the file
; (the loader clears it).
Arg     rb      LINE_MAX + 1
Line    rb      LINE_MAX + 1
Reader  rb      RD_SIZE
