; ===========================================================================
; SP-DOS - programs\more.asm
;
; Chapter 18: MORE, one screenful at a time.
;
;   MORE file               show a text file
;   TYPE file | MORE        ...or whatever comes in on standard input
;
; After each screenful it shows -- More -- and waits for a key: Space for
; the next screenful, Enter for one more line, Q or Esc to stop. The keys
; come from the keyboard even when the text comes through a pipe, because
; DOS_GETKEY always reads the keyboard. When MORE's own output goes to a
; file, it never stops: there's nobody to press a key.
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
        mov     rsi, rcx
        mov     qword [Handle], STDIN
.word:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .words_done
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .name
        cmp     al, '?'
        je      .help
        lea     rcx, [Arg]
        call    bad_option
        mov     eax, 2
        jmp     .out
.name:
        dos     DOS_OPEN, addr Arg, OPEN_READ
        jc      .no_file
        mov     [Handle], rax
        jmp     .word
.words_done:
        lea     rcx, [Reader]
        mov     rdx, [Handle]
        call    rd_init

        ; Stop at each screenful only if the output is on the screen.
        dos     DOS_ISCONSOLE, STDOUT
        mov     r13, rax                ; R13 = 1: stop at each screenful
        dos     DOS_SCREEN
        mov     r12, rax                ; R12 = columns
        dec     rdx
        mov     [PageRows], rdx         ; rows, less one for -- More --
        xor     ebx, ebx                ; RBX = rows used since the last stop

; @book-begin more
; Each line is read before deciding whether to stop, so MORE never stops
; with nothing left to show.
.line:
        lea     rcx, [Reader]
        lea     rdx, [Line]
        mov     r8d, LINE_MAX
        call    rd_line
        jc      .done
        test    r13, r13
        jz      .show
        cmp     rbx, [PageRows]
        jb      .show
        ; The screen is full and there's more: wait for a key.
        dos     DOS_PUTS, addr t_more
        dos     DOS_GETKEY
        mov     rdi, rax
        dos     DOS_PUTS, addr t_unmore         ; rub out -- More --
        movzx   eax, di                 ; the character
        shr     edi, 16                 ; the scan code
        cmp     edi, SCAN_ESC
        je      .done
        cmp     al, 13                  ; Enter: one more line
        je      .one_more
        or      al, 0x20                ; Q or q: stop
        cmp     al, 'q'
        je      .done
        xor     ebx, ebx                ; anything else: a whole screenful
        jmp     .show
.one_more:
        mov     rbx, [PageRows]
        dec     rbx
.show:
        dos     DOS_PUTS, addr Line
        dos     DOS_PUTC, 10
        ; A long line takes more than one row: length / columns + 1.
        lea     rcx, [Line]
        call    str_len
        xor     edx, edx
        div     r12
        lea     rbx, [rbx + rax + 1]
        jmp     .line
; @book-end

.done:
        xor     eax, eax
        jmp     .out
.help:
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.no_file:
        mov     ecx, eax
        lea     rdx, [Arg]
        call    show_error
        mov     eax, 2
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

SCAN_ESC        = 0x17

t_help  db      'MORE [file]', 10
        db      'Shows a text file, or standard input, one screenful at a time.', 10
        db      'At -- More --: Space for the next screenful, Enter for one', 10
        db      'more line, Q or Esc to stop.', 10, 0
t_more  db      '-- More --', 0
t_unmore db     13, '          ', 13, 0
Handle  dq      0
PageRows dq     0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Buffers: reserved space at the very end takes no room in the file
; (the loader clears it).
Arg     rb      LINE_MAX + 1
Line    rb      LINE_MAX + 1
Reader  rb      RD_SIZE
