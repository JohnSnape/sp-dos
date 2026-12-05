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

; One entry in the command table (builtins.asm): four distances, each
; counted from the start of the table (see cmd_field).
CMD.Name        = 0                     ; the command's name
CMD.Routine     = 4                     ; the routine that does it
CMD.Summary     = 8                     ; one line, for HELP's list
CMD.Of          = 8                     ; (an alias: the command it stands for)
CMD.Help        = 12                    ; the full help, for HELP name
CMD_SIZE        = 16

section '.text' code executable readable

; ---------------------------------------------------------------------------
; command_main: COMMAND's main loop. Never returns. (Since chapter 17,
; COMMAND is a program, and this is where the loader starts it.)
; ---------------------------------------------------------------------------
command_main:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx                ; RBX = COMMAND's own command line
        dos     DOS_GETENV, addr n_path ; no PATH yet? Then programs are
        jnc     .startup                ; looked for in */SPDOS (chapter 17)
        dos     DOS_SETENV, addr n_path, addr t_defpath
.startup:
        ; Chapter 19: SP-DOS starts the first COMMAND with -S, which means
        ; "run */STARTUP.BAT, if there is one".
        mov     rcx, rbx
        call    str_skip_spaces
        mov     rcx, rax
        lea     rdx, [w_startup_opt]
        call    str_compare
        test    eax, eax
        jz      .first
        ; After the book: COMMAND -C line runs that line, and then ends. (For
        ; programs that run a command or a batch file, such as FILES.)
        mov     rcx, rbx
        call    str_skip_spaces
        cmp     byte [rax], '-'
        jne     .banner
        mov     cl, [rax + 1]
        cmp     byte [rax + 2], ' '
        lea     rbx, [rax + 3]
        jne     .banner
        call    char_upper
        cmp     al, 'C'
        jne     .banner
        mov     byte [OneLine], 1
        mov     rcx, rbx
        call    cmd_run_line
        jmp     .loop                   ; (it may have started a batch file)
.banner:
        call    cmd_banner
        jmp     .loop
.first:
        dos     DOS_CLEAR
        mov     byte [StartupDue], 1    ; (startup.asm)
        dos     DOS_FILEINFO, addr t_startup, addr StartInfo
        jc      .loop
        lea     rcx, [t_startup]
        xor     edx, edx
        xor     r8d, r8d
        call    batch_start
; @book-begin mainloop
.loop:
        cmp     qword [BatchDepth], 0   ; a batch file running? Its next line
        je      .typed
        call    batch_check_stop        ; (unless Esc was pressed)
        lea     rcx, [CmdLine]
        call    batch_line
        jc      .loop                   ; (it has just ended)
        lea     rcx, [CmdLine]
        call    batch_prepare           ; labels, @ and ECHO ON
        jc      .loop                   ; (nothing to run on this line)
        mov     rcx, rax
        call    cmd_run_line
        jmp     .loop
.typed:
        cmp     byte [OneLine], 0       ; only here for one line? It's done
        je      .stay
        dos     DOS_EXIT, [LastResult]
.stay:
        cmp     byte [StartupDue], 0    ; just started? Say what SP-DOS found
        je      .prompt
        call    startup_show
.prompt:
        call    cmd_prompt              ; otherwise, what's typed
        dos     DOS_READLINE, addr CmdLine, LINE_MAX
        lea     rcx, [CmdLine]
        call    cmd_run_line
        jmp     .loop
; @book-end

; ---------------------------------------------------------------------------
; batch_prepare: RCX = a line from a batch file. A line starting with : is
; a label, not a command; @ in front of a command keeps it from being
; shown; after ECHO ON, each line is shown (after the prompt) before it
; runs. Returns RAX = the command to run, or carry set for none.
; ---------------------------------------------------------------------------
batch_prepare:
        push    rbx
        sub     rsp, 32
        call    str_skip_spaces
        mov     rbx, rax
        mov     al, [rbx]
        test    al, al
        jz      .nothing                ; an empty line
        cmp     al, ':'
        je      .nothing                ; a label
        cmp     al, '@'
        jne     .echo
        inc     rbx                     ; @: run it quietly
        jmp     .run
.echo:
        cmp     byte [EchoOn], 0
        je      .run
        call    cmd_prompt
        dos     DOS_PUTS, rbx
        dos     DOS_PUTC, 10
.run:
        mov     rax, rbx
        clc
        jmp     .out
.nothing:
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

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

; @book-begin prompt
; ---------------------------------------------------------------------------
; cmd_prompt: show the prompt. It's built from the PROMPT variable (or
; "$P>" if that isn't set), where $ and a letter stand for something:
;   $P  the working prefix (chapter 12)   $G  >   $L  <   $B  |   $Q  =
;   $D  today's date   $T  the time   $V  the version
;   $_  a new line     $$  a $ sign
; ---------------------------------------------------------------------------
cmd_prompt:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        dos     DOS_GETENV, addr n_prompt
        jnc     .have
        lea     rax, [t_defprompt]
.have:
        mov     rsi, rax                ; RSI = the PROMPT text
        lea     rdi, [PromptBuf]        ; RDI = where the prompt is built
        lea     rbx, [PromptBuf + PROMPT_MAX]
.next:
        cmp     rdi, rbx
        jae     .show                   ; full: show what there is
        mov     al, [rsi]
        test    al, al
        jz      .show
        inc     rsi
        cmp     al, '$'
        je      .code
        mov     [rdi], al
        inc     rdi
        jmp     .next
.code:
        mov     cl, [rsi]
        test    cl, cl
        jz      .show
        inc     rsi
        call    char_upper
        cmp     al, 'G'
        je      .greater
        cmp     al, 'L'
        je      .less
        cmp     al, 'B'
        je      .bar
        cmp     al, 'Q'
        je      .equal
        cmp     al, '$'
        je      .dollar
        cmp     al, '_'
        je      .newline
        cmp     al, 'P'
        je      .prefix
        cmp     al, 'D'
        je      .date
        cmp     al, 'T'
        je      .time
        cmp     al, 'V'
        je      .version
        jmp     .next                   ; an unknown code shows nothing
.greater:
        mov     al, '>'
        jmp     .one
.less:
        mov     al, '<'
        jmp     .one
.bar:
        mov     al, '|'
        jmp     .one
.equal:
        mov     al, '='
        jmp     .one
.dollar:
        mov     al, '$'
        jmp     .one
.newline:
        mov     al, 10
.one:
        mov     [rdi], al
        inc     rdi
        jmp     .next
.prefix:
        mov     rcx, rdi
        call    cmd_prefix_text         ; RAX = characters written
        add     rdi, rax
        jmp     .next
.date:
        dos     DOS_GETDATE
        dos     DOS_DATESTR, rax, rdi
        add     rdi, rax
        jmp     .next
.time:
        dos     DOS_GETDATE
        dos     DOS_TIMESTR, rdx, rdi
        add     rdi, rax
        jmp     .next
.version:
        dos     DOS_VERSION
        push    rax
        sub     rsp, 40
        movzx   ecx, ah
        mov     rdx, rdi
        xor     r8d, r8d
        call    num_to_dec
        add     rdi, rax
        mov     byte [rdi], '.'
        inc     rdi
        add     rsp, 40
        pop     rax
        movzx   ecx, al
        mov     rdx, rdi
        xor     r8d, r8d
        call    num_to_dec
        add     rdi, rax
        jmp     .next
.show:
        mov     byte [rdi], 0
        dos     DOS_PUTS, addr PromptBuf
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; cmd_prefix_text: write the working prefix at RCX (with a / on the end);
; return RAX = its length.
; ---------------------------------------------------------------------------
cmd_prefix_text:
        sub     rsp, 40
        mov     rdx, rcx
        dos     DOS_GETPREFIX, PREFIX_WORK, rdx
        jnc     .out
        xor     eax, eax                ; (not set: nothing)
.out:
        add     rsp, 40
        ret

; @book-begin expand
; ---------------------------------------------------------------------------
; cmd_expand: copy a line, replacing each %NAME% with the variable's value
; (or nothing, if it isn't set). %% stands for a single %. A % that isn't
; followed by a name and a closing % is copied as it is.
;   RCX = the line, RDX = where to put the result (LINE_MAX + 1 bytes)
; ---------------------------------------------------------------------------
cmd_expand:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx
        mov     rdi, rdx
        lea     r12, [rdx + LINE_MAX]   ; R12 = the end of the room
.next:
        cmp     rdi, r12
        jae     .done
        mov     al, [rsi]
        test    al, al
        jz      .done
        cmp     al, '%'
        je      .percent
.copy:
        mov     [rdi], al
        inc     rsi
        inc     rdi
        jmp     .next
.percent:
        cmp     byte [rsi + 1], '%'     ; %% -> %
        jne     .param
        inc     rsi
        jmp     .copy
.param:
        ; %0 to %9 in a batch file: its parameters (chapter 19).
        movzx   ecx, byte [rsi + 1]
        sub     ecx, '0'
        cmp     ecx, 9
        ja      .name
        cmp     qword [BatchDepth], 0
        je      .name                   ; (typed at the prompt: left alone)
        add     rsi, 2
        call    batch_arg               ; RAX = its text
        jmp     .value
.name:
        ; Copy the name into NameBuf, up to a closing %.
        lea     rbx, [NameBuf]
        lea     rdx, [NameBuf + NAME_MAX]       ; RDX = the end of its room
        lea     rcx, [rsi + 1]
.name_char:
        mov     al, [rcx]
        cmp     al, '%'
        je      .name_end
        cmp     al, ' '
        jbe     .not_a_name             ; a space or the end: not a name
        cmp     rbx, rdx
        jae     .not_a_name
        mov     [rbx], al
        inc     rbx
        inc     rcx
        jmp     .name_char
.name_end:
        lea     rax, [NameBuf]
        cmp     rbx, rax
        je      .not_a_name             ; "%%" was handled; "% %" isn't a name
        mov     al, [NameBuf]
        cmp     al, '0'                 ; %1 to %9 belong to batch files
        jb      .lookup
        cmp     al, '9'
        jbe     .not_a_name
.lookup:
        mov     byte [rbx], 0
        lea     rsi, [rcx + 1]          ; carry on after the closing %
        dos     DOS_GETENV, addr NameBuf
        jc      .next                   ; not set: it becomes nothing
.value:
        cmp     rdi, r12
        jae     .done
        mov     cl, [rax]
        test    cl, cl
        jz      .next
        mov     [rdi], cl
        inc     rax
        inc     rdi
        jmp     .value
.not_a_name:
        mov     al, '%'
        jmp     .copy
.done:
        mov     byte [rdi], 0
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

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
; or carry set if there's no such command. Each entry holds four things:
; the name, the routine, a one-line summary, and the full help text.
; ---------------------------------------------------------------------------
cmd_find:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        lea     rbx, [CommandTable]
.next:
        cmp     dword [rbx + CMD.Name], 0
        jne     .compare
        lea     rax, [BatchTable]       ; the end of a table: after the
        cmp     rbx, rax                ; main one, the batch-file commands
        jb      .table                  ; (chapter 19); after those, the
        lea     rax, [AliasTable]       ; other names (chapter 26); after
        cmp     rbx, rax                ; those, no more
        jae     .none
.table:
        mov     rbx, rax
        jmp     .next
.compare:
        mov     rcx, rbx
        mov     edx, CMD.Name
        call    cmd_field
        mov     rdx, rax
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
; cmd_field: RCX = an entry in CommandTable, RDX = which part (CMD.Name,
; CMD.Routine...). Returns RAX = its address.
;
; The table can't simply hold addresses: COMMAND is a program, loaded
; wherever there's room, so it can't know any address before it runs. Each
; part holds instead how far its target is from the start of the table,
; and adding the table's address (found with LEA, relative to RIP) gives
; the real address.
; ---------------------------------------------------------------------------
cmd_field:
        movsxd  rax, dword [rcx + rdx]
        lea     rdx, [CommandTable]
        add     rax, rdx
        ret

; ---------------------------------------------------------------------------
; cmd_dispatch: RCX = one command, with its %NAME%s replaced and any
; redirections already taken out (see redirect.asm). Run it.
; ---------------------------------------------------------------------------
cmd_dispatch:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx                ; RSI = the line (%NAME%s already replaced)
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
        mov     rcx, rbx
        mov     edx, CMD.Routine
        call    cmd_field
        mov     rcx, rdi
        lea     rdx, [Argv]
        mov     r8, rsi
        call    rax
        jmp     .out
.unknown:
        mov     rcx, [Argv]             ; not built in: a program? (chapter 17)
        mov     rdx, rsi
        call    cmd_program
        jnc     .out
        dos     DOS_EPUTS, addr t_unknown       ; errors go to handle 2:
        dos     DOS_EPUTS, [Argv]               ; still on the screen when
        dos     DOS_EPUTS, addr t_unknown2      ; output is redirected
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin showhelp
; ---------------------------------------------------------------------------
; cmd_show_help: RCX = a command's entry. Print its full help text, then
; its other names (chapter 26). For an alias, first say what it stands
; for: "CD is another name for PREFIX."
; ---------------------------------------------------------------------------
cmd_show_help:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     r12, rcx                ; R12 = the entry asked about
        mov     esi, [r12 + CMD.Name]   ; ESI = the command whose other
        lea     rax, [AliasTable]       ; names to list: this one...
        cmp     r12, rax
        jb      .help
        mov     esi, [r12 + CMD.Of]     ; ...or, for an alias, the one it
        mov     rcx, r12                ; stands for
        mov     edx, CMD.Name
        call    cmd_field
        dos     DOS_PUTS, rax
        dos     DOS_PUTS, addr t_another
        movsxd  rax, esi                ; a distance from the table, like
        lea     rcx, [CommandTable]     ; every part of an entry
        add     rax, rcx
        dos     DOS_PUTS, rax
        dos     DOS_PUTS, addr t_stop
.help:
        mov     rcx, r12
        mov     edx, CMD.Help
        call    cmd_field
        dos     DOS_PUTS, rax

        ; Every alias that stands for the same command, except the one
        ; asked about: "Also called: CD, CHDIR".
        xor     edi, edi                ; EDI = how many shown so far
        lea     rbx, [AliasTable]
.scan:
        cmp     dword [rbx + CMD.Name], 0
        je      .scanned
        cmp     [rbx + CMD.Of], esi
        jne     .skip
        cmp     rbx, r12
        je      .skip
        lea     rax, [t_also]
        test    edi, edi
        jz      .label
        lea     rax, [t_listsep]
.label:
        dos     DOS_PUTS, rax
        mov     rcx, rbx
        mov     edx, CMD.Name
        call    cmd_field
        dos     DOS_PUTS, rax
        inc     edi
.skip:
        add     rbx, CMD_SIZE
        jmp     .scan
.scanned:
        test    edi, edi
        jz      .out
        dos     DOS_PUTC, 10
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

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
        dos     DOS_EPUTS, rax          ; (handle 2: always the screen)
        test    rbx, rbx
        jz      .nl
        dos     DOS_EPUTS, addr t_colon
        dos     DOS_EPUTS, rbx
.nl:
        dos     DOS_EPUTS, addr t_eol
        add     rsp, 32
        pop     rbx
        ret

section '.data' data readable writeable

CmdLine         rb      LINE_MAX + 2
ExpLine         rb      LINE_MAX + 2    ; the line after %NAME% replacement
NAME_MAX        = 32
NameBuf         rb      NAME_MAX + 1
PROMPT_MAX      = 120
PromptBuf       rb      PROMPT_MAX + 40 ; (room for a date at the very end)
TokBuf          rb      LINE_MAX + ARG_MAX + 2
Argv            dq      ARG_MAX dup 0

t_defprompt db '$P>', 0
t_defpath  db '*/SPDOS', 0
t_startup  db '*/STARTUP.BAT', 0
w_startup_opt db '-S', 0
OneLine         db      0               ; 1 after -C
StartInfo  rb FI_SIZE
n_prompt   db 'PROMPT', 0
t_helphint db 'Type HELP for a list of commands.', 10, 10, 0
t_unknown  db 'Unknown command: ', 0
t_unknown2 db '. Type HELP for a list of commands.', 10, 0
t_colon    db ': ', 0
t_eol      db 10, 0
w_query    db '-?', 0
t_another  db ' is another name for ', 0
t_stop     db '.', 10, 0
t_also     db 'Also called: ', 0
t_listsep  db ', ', 0
