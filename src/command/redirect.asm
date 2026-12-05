; ===========================================================================
; SP-DOS - command\redirect.asm
;
; Chapter 16: redirection and pipes.
;
;   command > file      the command's output goes into the file (made new)
;   command >> file     ...added to the end of the file
;   command < file      the command's input comes from the file
;   one | two           one's output becomes two's input
;   one | two | three   ...and two's output three's (chapter 27)
;
; A pipe is done the way MS-DOS did it, with a temporary file: run "one"
; with its output going to the file, then run "two" with its input coming
; from it, then delete the file. The file is SPDOS-PIPE.TMP, in the folder
; named by the TEMP variable, or in the working prefix if TEMP isn't set.
; A second | uses a second file, SPDOS-PIPE2.TMP, and the two take turns.
; ===========================================================================

section '.text' code executable readable

; @book-begin pipes
; ---------------------------------------------------------------------------
; cmd_run_line: RCX = a line typed (or read from a batch file). Replace
; %NAME%s, then run each part between the |s in turn (chapter 27: any
; number of them; chapter 16 allowed one).
;
; Each part's output goes into a temporary file, which becomes the next
; part's input. Two files take turns: part 1 writes SPDOS-PIPE.TMP, part
; 2 reads it and writes SPDOS-PIPE2.TMP, part 3 reads that and writes
; SPDOS-PIPE.TMP again (emptied first), and so on. A part never reads and
; writes the same file, and a line with one | uses just the first file,
; as in chapter 16.
; ---------------------------------------------------------------------------
cmd_run_line:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        sub     rsp, 40
        lea     rdx, [ExpLine]
        call    cmd_expand

        lea     rsi, [ExpLine]          ; RSI = the part to run next
        xor     r12d, r12d              ; R12 = its input file (none yet)
        xor     r14d, r14d              ; R14 = how many |s so far
.part:
        ; Find the end of this part: a | outside quotes, or the line's end.
        mov     rdi, rsi
        xor     ebx, ebx                ; BL = 1 inside quotes
.scan:
        mov     al, [rdi]
        test    al, al
        jz      .last                   ; no more |: the last part
        cmp     al, '"'
        jne     .not_quote
        xor     bl, 1
.not_quote:
        test    bl, bl
        jnz     .scan_next
        cmp     al, '|'
        je      .bar
.scan_next:
        inc     rdi
        jmp     .scan

.bar:
        mov     byte [rdi], 0           ; the part ends here
        inc     r14
        cmp     r14, 1
        jne     .which
        call    pipe_names              ; the first |: work out the names
.which:
        lea     r13, [PipeName]         ; odd |s write the first file,
        test    r14, 1                  ; even ones the second
        jnz     .run_part
        lea     r13, [PipeName2]
.run_part:
        ; Make the file, empty, before the part runs. If the part sends
        ; its output to a file of its own (A > X | B), the next part
        ; still finds the pipe's file, with nothing in it, as in MS-DOS.
        dos     DOS_CREATE, r13
        jc      .no_pipe_file
        dos     DOS_CLOSE, rax
        mov     rcx, rsi
        mov     rdx, r12
        mov     r8, r13                 ; its output: the file
        call    cmd_stage
        jc      .no_pipe_file           ; (couldn't be made: stop here)
        mov     r12, r13                ; the next part reads it
        lea     rsi, [rdi + 1]
        jmp     .part

.last:
        mov     rcx, rsi
        mov     rdx, r12                ; (0 if there was no |)
        xor     r8d, r8d                ; its output: wherever it was going
        call    cmd_stage
        jmp     .tidy
.no_pipe_file:
        dos     DOS_EPUTS, addr t_pipehint      ; say how to fix it
.tidy:
        test    r14, r14                ; delete the files the pipes used
        jz      .out
        dos     DOS_DELETE, addr PipeName
        cmp     r14, 2
        jb      .out
        dos     DOS_DELETE, addr PipeName2
.out:
        add     rsp, 40
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; pipe_names: work out the two temporary files' names: TEMP + "/" +
; SPDOS-PIPE.TMP (or SPDOS-PIPE2.TMP), or just the file's name, in the
; working prefix, if TEMP isn't set.
; ---------------------------------------------------------------------------
pipe_names:
        push    rbx
        sub     rsp, 32
        mov     byte [PipeName], 0
        dos     DOS_GETENV, addr n_temp
        jc      .name
        lea     rcx, [PipeName]
        mov     rdx, rax
        call    str_copy
        lea     rcx, [PipeName]
        mov     byte [rcx + rax], '/'
        mov     byte [rcx + rax + 1], 0
.name:
        lea     rcx, [PipeName2]        ; the same folder for both
        lea     rdx, [PipeName]
        call    str_copy
        lea     rcx, [PipeName]
        call    str_len
        mov     rbx, rax                ; RBX = the folder's length
        lea     rcx, [PipeName]
        add     rcx, rbx
        lea     rdx, [w_pipefile]
        call    str_copy
        lea     rcx, [PipeName2]
        add     rcx, rbx
        lea     rdx, [w_pipefile2]
        call    str_copy
        add     rsp, 32
        pop     rbx
        ret

; @book-begin stage
; ---------------------------------------------------------------------------
; cmd_stage: run one command, with its redirections.
;   RCX = the command's text (it may contain >, >> and <)
;   RDX = a file to take input from anyway (for a pipe), or 0
;   R8  = a file to send output to anyway (for a pipe), or 0
;   Carry set if a redirection's file couldn't be opened or made (the
;   command wasn't run).
; ---------------------------------------------------------------------------
cmd_stage:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rdx                ; RSI = input forced by a pipe
        mov     rdi, r8                 ; RDI = output forced by a pipe
        mov     rdx, rcx
        lea     rcx, [StageLine]
        call    str_copy
        lea     rcx, [StageLine]
        call    cmd_split_redirects     ; fills InName, OutName, OutAppend

        test    rsi, rsi                ; a pipe's file, unless the command
        jz      .in_named               ; names one of its own
        cmp     byte [InName], 0
        jne     .in_named
        lea     rcx, [InName]
        mov     rdx, rsi
        call    str_copy
.in_named:
        test    rdi, rdi
        jz      .out_named
        cmp     byte [OutName], 0
        jne     .out_named
        lea     rcx, [OutName]
        mov     rdx, rdi
        call    str_copy
        mov     qword [OutAppend], 0
.out_named:
        xor     ebx, ebx                ; BL bit 0: input redirected, bit 1: output

        ; --- < file --------------------------------------------------------
        cmp     byte [InName], 0
        je      .output
        dos     DOS_OPEN, addr InName, OPEN_READ
        jc      .in_error
        dos     DOS_REDIRECT, STDIN, rax
        or      bl, 1

        ; --- > file or >> file --------------------------------------------
.output:
        cmp     byte [OutName], 0
        je      .run
        cmp     qword [OutAppend], 0
        je      .create
        dos     DOS_OPEN, addr OutName, OPEN_WRITE
        jc      .create                 ; not there yet: make it
        mov     r12, rax
        dos     DOS_SEEK, r12, 0, 2     ; to the end
        mov     rax, r12
        jmp     .redirect
.create:
        dos     DOS_CREATE, addr OutName
        jc      .out_error
.redirect:
        dos     DOS_REDIRECT, STDOUT, rax
        or      bl, 2

.run:
        lea     rcx, [StageLine]
        call    cmd_dispatch

        test    bl, 2
        jz      .no_out
        dos     DOS_RESTORE, STDOUT
.no_out:
        test    bl, 1
        jz      .done
        dos     DOS_RESTORE, STDIN
        clc
        jmp     .done

.in_error:
        mov     rcx, rax
        lea     rdx, [InName]
        call    cmd_error
        stc
        jmp     .done
.out_error:
        mov     rcx, rax
        lea     rdx, [OutName]
        call    cmd_error
        test    bl, 1
        jz      .failed
        dos     DOS_RESTORE, STDIN
.failed:
        stc
.done:
        lea     rsp, [rsp + 40]         ; (LEA keeps the carry flag)
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin split
; ---------------------------------------------------------------------------
; cmd_split_redirects: RCX = a command's text. Finds each >, >> and < that
; isn't in quotes, copies the file name after it into OutName or InName
; (and sets OutAppend for >>), and blanks the whole thing out of the text,
; so the command never sees it.
; ---------------------------------------------------------------------------
cmd_split_redirects:
        push    rbx
        push    rsi
        push    rdi
        mov     byte [InName], 0
        mov     byte [OutName], 0
        mov     qword [OutAppend], 0
        mov     rsi, rcx
        xor     ebx, ebx                ; BL = 1 inside quotes
.scan:
        mov     al, [rsi]
        test    al, al
        jz      .done
        cmp     al, '"'
        jne     .not_quote
        xor     bl, 1
.not_quote:
        test    bl, bl
        jnz     .next
        cmp     al, '>'
        je      .output
        cmp     al, '<'
        je      .input
.next:
        inc     rsi
        jmp     .scan

.input:
        lea     rdi, [InName]
        mov     byte [rsi], ' '
        inc     rsi
        jmp     .name
.output:
        lea     rdi, [OutName]
        mov     byte [rsi], ' '
        inc     rsi
        cmp     byte [rsi], '>'         ; >> : add to the end
        jne     .name
        mov     qword [OutAppend], 1
        mov     byte [rsi], ' '
        inc     rsi

.name:
        cmp     byte [rsi], ' '         ; skip spaces before the name
        jne     .take
        inc     rsi
        jmp     .name
.take:
        cmp     byte [rsi], '"'
        jne     .plain
        mov     byte [rsi], ' '         ; a quoted name
        inc     rsi
.quoted:
        mov     al, [rsi]
        test    al, al
        jz      .named
        mov     byte [rsi], ' '
        inc     rsi
        cmp     al, '"'
        je      .named
        mov     [rdi], al
        inc     rdi
        jmp     .quoted
.plain:
        mov     al, [rsi]
        test    al, al
        jz      .named
        cmp     al, ' '
        je      .named
        cmp     al, '>'
        je      .named
        cmp     al, '<'
        je      .named
        mov     [rdi], al
        mov     byte [rsi], ' '
        inc     rsi
        inc     rdi
        jmp     .plain
.named:
        mov     byte [rdi], 0
        jmp     .scan
.done:
        ; Take off the spaces left at the end where a redirection was, so
        ; that ECHO HELLO > FILE writes just HELLO.
.trim:
        cmp     rsi, rcx
        je      .trimmed
        cmp     byte [rsi - 1], ' '
        jne     .trimmed
        dec     rsi
        mov     byte [rsi], 0
        jmp     .trim
.trimmed:
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

section '.data' data readable writeable

StageLine       rb      LINE_MAX + 2
InName          rb      LINE_MAX + 2
OutName         rb      LINE_MAX + 2
OutAppend       dq      0
PipeName        rb      PATH_MAX + 32
PipeName2       rb      PATH_MAX + 32
n_temp          db      'TEMP', 0
w_pipefile      db      'SPDOS-PIPE.TMP', 0
w_pipefile2     db      'SPDOS-PIPE2.TMP', 0
t_pipehint      db      'A pipe needs a folder it can write to. Set TEMP to one,', 10
                db      'for example: SET TEMP=/DATA', 10, 0
