; ===========================================================================
; SP-DOS - command\command.asm
;
; Chapter 10: COMMAND, the command interpreter.
;
; COMMAND shows a prompt, reads a line, splits it into words, finds the
; first word in its table of built-in commands, and runs that command's
; routine. Then it does it all again, for ever. (BYE switches the computer
; off; RESTART restarts it.)
;
; COMMAND asks the kernel for everything through SP-DOS calls, as a
; program does. It also uses the string routines in lib\string.asm.
;
; A command's routine is called with:
;   RCX = how many words there are (the command itself is word 0)
;   RDX = address of a table of pointers to the words
;   R8  = the rest of the line after the command's name, exactly as typed
; ===========================================================================

ARG_MAX         = 32                    ; the most words on one line

; One entry in the command table (builtins.asm): four addresses.
CMD.Name        = 0                     ; the command's name
CMD.Routine     = 8                     ; the routine that does it
CMD.Summary     = 16                    ; one line, for HELP's list
CMD.Help        = 24                    ; the full help, for HELP name
CMD_SIZE        = 32

section '.text' code executable readable

; ---------------------------------------------------------------------------
; command_main: COMMAND's main loop. Never returns.
; ---------------------------------------------------------------------------
command_main:
        sub     rsp, 40
        call    cmd_banner
.loop:
        call    cmd_prompt
        dos     DOS_READLINE, addr CmdLine, LINE_MAX
        lea     rcx, [CmdLine]
        call    cmd_run_line
        jmp     .loop

; ---------------------------------------------------------------------------
; cmd_banner: say who we are.
; ---------------------------------------------------------------------------
cmd_banner:
        sub     rsp, 40
        dos     DOS_CLEAR
        call    cmd_version
        dos     DOS_PUTS, addr t_helphint
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; cmd_prompt: show the prompt.
; ---------------------------------------------------------------------------
cmd_prompt:
        sub     rsp, 40
        dos     DOS_PUTS, addr t_prompt
        add     rsp, 40
        ret

; @book-begin tokenize
; ---------------------------------------------------------------------------
; cmd_tokenize: split a line into words.
;   RCX = the line. Returns RAX = the number of words; Argv holds a pointer
;   to each word, copied (each ending in 0) into TokBuf.
; Words are separated by spaces. A word in double quotes may contain
; spaces: "My Letter.txt" is one word (without the quotes).
; ---------------------------------------------------------------------------
cmd_tokenize:
        push    rbx
        push    rsi
        push    rdi
        mov     rsi, rcx                ; RSI = where we are in the line
        lea     rdi, [TokBuf]           ; RDI = where the next copy goes
        xor     ebx, ebx                ; RBX = words found
.skip:
        cmp     byte [rsi], ' '
        jne     .word
        inc     rsi
        jmp     .skip
.word:
        cmp     byte [rsi], 0
        je      .done                   ; end of the line
        cmp     ebx, ARG_MAX
        jae     .done                   ; no room for more words
        lea     rax, [Argv]
        mov     [rax + rbx*8], rdi      ; this word starts here
        inc     ebx
        cmp     byte [rsi], '"'
        je      .quoted
.plain:
        mov     al, [rsi]
        test    al, al
        jz      .end_word
        cmp     al, ' '
        je      .end_word
        mov     [rdi], al
        inc     rsi
        inc     rdi
        jmp     .plain
.quoted:
        inc     rsi                     ; step past the opening quote
.in_quotes:
        mov     al, [rsi]
        test    al, al
        jz      .end_word               ; (a missing closing quote is forgiven)
        inc     rsi
        cmp     al, '"'
        je      .end_word
        mov     [rdi], al
        inc     rdi
        jmp     .in_quotes
.end_word:
        mov     byte [rdi], 0
        inc     rdi
        jmp     .skip
.done:
        mov     eax, ebx
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin lookup
; ---------------------------------------------------------------------------
; cmd_find: RCX = a command name. Returns RAX = its entry in CommandTable,
; or carry set if there's no such command. Each entry is four addresses:
; the name, the routine, a one-line summary, and the full help text.
; ---------------------------------------------------------------------------
cmd_find:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        lea     rbx, [CommandTable]
.next:
        mov     rdx, [rbx + CMD.Name]
        test    rdx, rdx
        jz      .none                   ; the end of the table
        mov     rcx, rsi
        call    str_compare             ; (ignores upper and lower case)
        test    eax, eax
        jz      .found
        add     rbx, CMD_SIZE
        jmp     .next
.found:
        mov     rax, rbx
        clc
        jmp     .out
.none:
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; cmd_run_line: RCX = a line typed (or read from a batch file). Run it.
; ---------------------------------------------------------------------------
cmd_run_line:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        call    cmd_tokenize
        test    eax, eax
        jz      .out                    ; an empty line: nothing to do
        mov     rdi, rax                ; RDI = how many words

        ; R8 for the routine: the rest of the line after the first word.
        mov     rcx, rsi
        call    str_skip_spaces
        mov     rsi, rax
.past_name:
        mov     al, [rsi]
        test    al, al
        jz      .rest
        cmp     al, ' '
        je      .rest
        inc     rsi
        jmp     .past_name
.rest:
        mov     rcx, rsi
        call    str_skip_spaces
        mov     rsi, rax                ; RSI = the rest of the line

        mov     rcx, [Argv]
        call    cmd_find
        jc      .unknown
        mov     rbx, rax                ; RBX = the command's entry

        ; "-?" after any command shows its help instead of running it.
        cmp     rdi, 2
        jb      .run
        mov     rcx, [Argv + 8]
        lea     rdx, [w_query]
        call    str_compare
        test    eax, eax
        jnz     .run
        mov     rcx, rbx
        call    cmd_show_help
        jmp     .out
.run:
        mov     rcx, rdi
        lea     rdx, [Argv]
        mov     r8, rsi
        call    qword [rbx + CMD.Routine]
        jmp     .out
.unknown:
        dos     DOS_PUTS, addr t_unknown
        dos     DOS_PUTS, [Argv]
        dos     DOS_PUTS, addr t_unknown2
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; cmd_show_help: RCX = a command's entry. Print its full help text.
; ---------------------------------------------------------------------------
cmd_show_help:
        sub     rsp, 40
        dos     DOS_PUTS, [rcx + CMD.Help]
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; cmd_error: report a failed SP-DOS call.
;   RCX = the error code, RDX = the name it's about (or 0).
; Prints, for example, "File not found: REPORT.TXT".
; ---------------------------------------------------------------------------
cmd_error:
        push    rbx
        sub     rsp, 32
        mov     rbx, rdx
        dos     DOS_ERRMSG, rcx
        dos     DOS_PUTS, rax
        test    rbx, rbx
        jz      .nl
        dos     DOS_PUTS, addr t_colon
        dos     DOS_PUTS, rbx
.nl:
        dos     DOS_PUTC, 10
        add     rsp, 32
        pop     rbx
        ret

section '.data' data readable writeable

CmdLine         rb      LINE_MAX + 2
TokBuf          rb      LINE_MAX + ARG_MAX + 2
Argv            dq      ARG_MAX dup 0

t_prompt   db '> ', 0
t_helphint db 'Type HELP for a list of commands.', 10, 10, 0
t_unknown  db 'Unknown command: ', 0
t_unknown2 db '. Type HELP for a list of commands.', 10, 0
t_colon    db ': ', 0
w_query    db '-?', 0
