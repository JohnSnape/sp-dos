; ===========================================================================
; SP-DOS - command\redirect.asm
;
; Chapter 16: redirection and pipes.
;
;   command > file      the command's output goes into the file (made new)
;   command >> file     ...added to the end of the file
;   command < file      the command's input comes from the file
;   one | two           one's output becomes two's input
;
; A pipe is done the way MS-DOS did it, with a temporary file: run "one"
; with its output going to the file, then run "two" with its input coming
; from it, then delete the file. The file is SPDOS-PIPE.TMP, in the folder
; named by the TEMP variable, or in the working prefix if TEMP isn't set.
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; cmd_run_line: RCX = a line typed (or, later, read from a batch file).
; Replace %NAME%s, split it at a | if there is one, and run each part.
; ---------------------------------------------------------------------------
cmd_run_line:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        lea     rdx, [ExpLine]
        call    cmd_expand

        ; Look for a | that isn't inside quotes.
        lea     rsi, [ExpLine]
        xor     ebx, ebx                ; BL = 1 inside quotes
.scan:
        mov     al, [rsi]
        test    al, al
        jz      .no_pipe
        cmp     al, '"'
        jne     .not_quote
        xor     bl, 1
.not_quote:
        test    bl, bl
        jnz     .scan_next
        cmp     al, '|'
        je      .pipe
.scan_next:
        inc     rsi
        jmp     .scan

.no_pipe:
        lea     rcx, [ExpLine]
        xor     edx, edx
        xor     r8d, r8d
        call    cmd_stage
        jmp     .out

.pipe:
        mov     byte [rsi], 0           ; ExpLine is now the left side
        inc     rsi                     ; RSI = the right side
        ; The temporary file's name: TEMP + "/SPDOS-PIPE.TMP", or just
        ; "SPDOS-PIPE.TMP" (in the working prefix).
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
        lea     rcx, [PipeName]
        call    str_len
        lea     rcx, [PipeName]
        add     rcx, rax
        lea     rdx, [w_pipefile]
        call    str_copy
        ; One side, then the other.
        lea     rcx, [ExpLine]
        xor     edx, edx
        lea     r8, [PipeName]          ; its output: the file
        call    cmd_stage
        jc      .no_pipe_file           ; (couldn't be made: stop here)
        mov     rcx, rsi
        lea     rdx, [PipeName]         ; its input: the file
        xor     r8d, r8d
        call    cmd_stage
        dos     DOS_DELETE, addr PipeName
        jmp     .out
.no_pipe_file:
        dos     DOS_EPUTS, addr t_pipehint      ; say how to fix it
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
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
n_temp          db      'TEMP', 0
w_pipefile      db      'SPDOS-PIPE.TMP', 0
t_pipehint      db      'A pipe needs a folder it can write to. Set TEMP to one,', 10
                db      'for example: SET TEMP=/DATA', 10, 0
