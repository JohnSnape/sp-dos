; ===========================================================================
; SP-DOS - programs\sort.asm
;
; Chapter 18: SORT, lines in alphabetical order.
;
;   SORT [-R] [file]        -R: reverse order (Z to A)
;
; With no file named, SORT reads standard input, so it's usually at the
; end of a pipe (CAT | SORT) or fed with < (SORT < NAMES.TXT > SORTED.TXT).
; Upper and lower case count as the same letter; lines that compare equal
; stay in the order they came in.
;
; Each line gets its own block from the memory manager, and a table of
; pointers (which grows as needed) keeps them in order. None of it is
; freed: SP-DOS frees a program's memory when it ends (chapter 17).
; ===========================================================================

include 'program.inc'

        program main

main:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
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
        cmp     al, 'R'
        jne     .bad
        mov     byte [Reverse], 1
        jmp     .word
.bad:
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

        ; --- Read every line into memory ----------------------------------
        mov     r13d, 256               ; R13 = room in the table (lines)
        dos     DOS_ALLOC, 256 * 8
        jc      .no_memory
        mov     rbx, rax                ; RBX = the table of pointers
        xor     r12d, r12d              ; R12 = lines so far
.read:
        lea     rcx, [Reader]
        lea     rdx, [Line]
        mov     r8d, LINE_MAX
        call    rd_line
        jc      .sort
        lea     rcx, [rax + 1]          ; a block just big enough
        dos     DOS_ALLOC, rcx
        jc      .no_memory
        mov     rdi, rax
        mov     rcx, rdi
        lea     rdx, [Line]
        call    str_copy
        cmp     r12, r13                ; the table is full: double it
        jb      .store
        shl     r13, 1
        lea     rdx, [r13 * 8]
        dos     DOS_RESIZE, rbx, rdx
        jc      .no_memory
        mov     rbx, rax                ; (it may have moved)
.store:
        mov     [rbx + r12 * 8], rdi
        inc     r12
        jmp     .read

; @book-begin sort
        ; --- Insertion sort -------------------------------------------------
        ; Take each line in turn (from the second on) and slide it back
        ; past every line before it that should come after it. Everything
        ; before line R13 is already in order.
.sort:
        mov     r13d, 1                 ; R13 = the line being placed
.place:
        cmp     r13, r12
        jae     .print
        mov     r14, [rbx + r13 * 8]    ; R14 = it
        lea     r15, [r13 - 1]          ; R15 = the line before the gap
.slide:
        test    r15, r15
        js      .drop                   ; past the start
        mov     rcx, [rbx + r15 * 8]
        mov     rdx, r14
        call    str_compare             ; EAX > 0: that line comes after
        cmp     byte [Reverse], 0
        je      .compared
        neg     eax                     ; -R: the other way round
.compared:
        test    eax, eax
        jle     .drop
        mov     rax, [rbx + r15 * 8]    ; move it up one, into the gap
        mov     [rbx + r15 * 8 + 8], rax
        dec     r15
        jmp     .slide
.drop:
        mov     [rbx + r15 * 8 + 8], r14        ; the line goes in the gap
        inc     r13
        jmp     .place
; @book-end

        ; --- Print them in order -------------------------------------------
.print:
        xor     r13d, r13d
.print_one:
        cmp     r13, r12
        jae     .done
        dos     DOS_PUTS, [rbx + r13 * 8]
        dos     DOS_PUTC, 10
        inc     r13
        jmp     .print_one

.done:
        xor     eax, eax
        jmp     .out
.help:
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.no_memory:
        mov     ecx, ERR_NO_MEMORY
        xor     edx, edx
        call    show_error
        mov     eax, 2
        jmp     .out
.no_file:
        mov     ecx, eax
        lea     rdx, [Arg]
        call    show_error
        mov     eax, 2
.out:
        add     rsp, 32
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

t_help  db      'SORT [-R] [file]', 10
        db      'Sorts the lines of a file (or of standard input) into', 10
        db      'alphabetical order; -R for reverse order.', 10, 0
Handle  dq      0
Reverse db      0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Buffers: reserved space at the very end takes no room in the file
; (the loader clears it).
Arg     rb      LINE_MAX + 1
Line    rb      LINE_MAX + 1
Reader  rb      RD_SIZE
