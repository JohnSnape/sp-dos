; ===========================================================================
; SP-DOS - command\builtins.asm
;
; Chapter 10: the built-in commands, and the table COMMAND finds them in.
;
; Each routine is called with RCX = number of words, RDX = the word table,
; R8 = the rest of the line (see command.asm).
; ===========================================================================

section '.data' data readable writeable

; @book-begin table
; ---------------------------------------------------------------------------
; The command table: name, routine, summary, full help. Kept in
; alphabetical order, so HELP lists them that way. A 0 marks the end.
; Each part is a distance from the start of the table, not an address
; (see cmd_field in command.asm): the table macro writes "n_bye -
; CommandTable" and so on, as four 32-bit numbers.
; ---------------------------------------------------------------------------
macro table name, routine, summary, help
{
        dd      name - CommandTable, routine - CommandTable
        dd      summary - CommandTable, help - CommandTable
}

CommandTable:
        table   n_bye,     cmd_bye,     s_bye,     h_bye
        table   n_cat,     cmd_cat,     s_cat,     h_cat
        table   n_catalog, cmd_catalog, s_catalog, h_catalog
        table   n_copy,    cmd_copy,    s_copy,    h_copy
        table   n_create,  cmd_create,  s_create,  h_create
        table   n_date,    cmd_date,    s_date,    h_date
        table   n_delete,  cmd_delete,  s_delete,  h_delete
        table   n_echo,    cmd_echo,    s_echo,    h_echo
        table   n_exec,    cmd_exec,    s_exec,    h_exec
        table   n_exit,    cmd_exit,    s_exit,    h_exit
        table   n_flush,   cmd_flush,   s_flush,   h_flush
        table   n_fre,     cmd_fre,     s_fre,     h_fre
        table   n_help,    cmd_help,    s_help,    h_help
        table   n_home,    cmd_home,    s_home,    h_home
        table   n_lock,    cmd_lock,    s_lock,    h_lock
        table   n_online,  cmd_online,  s_online,  h_online
        table   n_path,    cmd_path,    s_path,    h_path
        table   n_prefix,  cmd_prefix,  s_prefix,  h_prefix
        table   n_promptc, cmd_promptc, s_prompt,  h_prompt
        table   n_rename,  cmd_rename,  s_rename,  h_rename
        table   n_restart, cmd_restart, s_restart, h_restart
        table   n_set,     cmd_set,     s_set,     h_set
        table   n_time,    cmd_time,    s_time,    h_time
        table   n_type,    cmd_type,    s_type,    h_type
        table   n_unlock,  cmd_unlock,  s_unlock,  h_unlock
        table   n_verify,  cmd_verify,  s_verify,  h_verify
        table   n_version, cmd_ver,     s_version, h_version
        dd      0

; The commands used in batch files (chapter 19). HELP lists them on one
; line of their own, so the main list still fits on the screen.
BatchTable:
        table   n_call,    cmd_call,    s_call,    h_call
        table   n_goto,    cmd_goto,    s_goto,    h_goto
        table   n_if,      cmd_if,      s_if,      h_if
        table   n_pause,   cmd_pause,   s_pause,   h_pause
        table   n_rem,     cmd_rem,     s_rem,     h_rem
        table   n_shift,   cmd_shift,   s_shift,   h_shift
        dd      0
; @book-end

; @book-begin aliases
; ---------------------------------------------------------------------------
; Chapter 26: other names for the commands, most of them from MS-DOS.
; An alias's entry is built just like a command's, and holds the same
; routine, so CD runs exactly PREFIX's code. The one difference is the
; third part: where a command keeps its summary, an alias keeps the name
; of the command it stands for, so HELP can say "CD is another name for
; PREFIX". Adding an alias is one line. Kept in alphabetical order, so
; HELP lists them that way.
; ---------------------------------------------------------------------------
macro alias name, routine, command, help
{
        dd      name - CommandTable, routine - CommandTable
        dd      command - CommandTable, help - CommandTable
}

AliasTable:
        alias   n_query,    cmd_help,    n_help,    h_help
        alias   n_cd,       cmd_prefix,  n_prefix,  h_prefix
        alias   n_chdir,    cmd_prefix,  n_prefix,  h_prefix
        alias   n_cls,      cmd_home,    n_home,    h_home
        alias   n_del,      cmd_delete,  n_delete,  h_delete
        alias   n_dir,      cmd_dir,     n_catalog, h_dir
        alias   n_dir_w,    cmd_dir,     n_cat,     h_dir
        alias   n_erase,    cmd_delete,  n_delete,  h_delete
        alias   n_md,       cmd_create,  n_create,  h_create
        alias   n_mem,      cmd_fre,     n_fre,     h_fre
        alias   n_mkdir,    cmd_create,  n_create,  h_create
        alias   n_rd,       cmd_delete,  n_delete,  h_delete
        alias   n_reboot,   cmd_restart, n_restart, h_restart
        alias   n_ren,      cmd_rename,  n_rename,  h_rename
        alias   n_rmdir,    cmd_delete,  n_delete,  h_delete
        alias   n_shutdown, cmd_bye,     n_bye,     h_bye
        alias   n_ver,      cmd_ver,     n_version, h_version
        dd      0

; "DIR -W" has a space in it, so it can never be typed as one word and
; cmd_find never finds it. It's there for HELP, so HELP CAT says "Also
; called: DIR -W". Typing DIR -W finds DIR, whose routine looks for -W.
n_query    db '?', 0
n_cd       db 'CD', 0
n_chdir    db 'CHDIR', 0
n_cls      db 'CLS', 0
n_del      db 'DEL', 0
n_dir      db 'DIR', 0
n_dir_w    db 'DIR -W', 0
n_erase    db 'ERASE', 0
n_md       db 'MD', 0
n_mem      db 'MEM', 0
n_mkdir    db 'MKDIR', 0
n_rd       db 'RD', 0
n_reboot   db 'REBOOT', 0
n_ren      db 'REN', 0
n_rmdir    db 'RMDIR', 0
n_shutdown db 'SHUTDOWN', 0
n_ver      db 'VER', 0
; @book-end
h_dir      db 'DIR [-W] [path]', 10
           db '  Lists a folder in full, as CATALOG does.', 10
           db '  DIR -W lists just the names, in columns, as CAT does.', 10
           db '  Example: DIR -W */SPDOS', 10, 0
o_wide     db '-W', 0
t_aliases  db 'Other names: ', 0
t_comma    db ',', 0
t_aliasend db '.', 10, 0

section '.text' code executable readable

; ---------------------------------------------------------------------------
; HELP [command]: list the commands, or explain one.
; ---------------------------------------------------------------------------
cmd_help:
        push    rbx
        push    rsi
        sub     rsp, 40
        cmp     rcx, 2
        jae     .one
        dos     DOS_PUTS, addr t_commands
        lea     rbx, [CommandTable]
.list:
        cmp     dword [rbx + CMD.Name], 0
        je      .listed
        mov     rcx, rbx
        mov     edx, CMD.Name
        call    cmd_field
        mov     rsi, rax
        dos     DOS_PUTS, addr t_indent
        dos     DOS_PUTS, rsi
        mov     rcx, rsi                ; pad the name to 11 characters
        call    str_len
        mov     rsi, 11
        sub     rsi, rax
.pad:
        dos     DOS_PUTC, ' '
        dec     rsi
        jg      .pad
        mov     rcx, rbx
        mov     edx, CMD.Summary
        call    cmd_field
        dos     DOS_PUTS, rax
        dos     DOS_PUTC, 10
        add     rbx, CMD_SIZE
        jmp     .list
.listed:
        dos     DOS_PUTS, addr t_batchcmds
        call    help_aliases            ; (chapter 26)
        dos     DOS_PUTS, addr t_more
        jmp     .out
.one:
        mov     rsi, [rdx + 8]          ; the name asked about
        mov     rcx, rsi
        call    cmd_find
        jc      .none
        mov     rcx, rax
        call    cmd_show_help
        jmp     .out
.none:
        dos     DOS_PUTS, addr t_nohelp
        dos     DOS_PUTS, rsi
        dos     DOS_PUTC, 10
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; @book-begin helpaliases
; ---------------------------------------------------------------------------
; help_aliases: the end of HELP's list: "Other names: ?, CD, CHDIR, ...",
; every name in AliasTable, starting a new line before a name that
; wouldn't fit on this one.
; ---------------------------------------------------------------------------
help_aliases:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        dos     DOS_PUTS, addr t_aliases
        mov     esi, 13                 ; ESI = the column ("Other names: ")
        xor     r12d, r12d              ; R12 = how many shown so far
        lea     rbx, [AliasTable]
.next:
        cmp     dword [rbx + CMD.Name], 0
        je      .done
        mov     rcx, rbx
        mov     edx, CMD.Name
        call    cmd_field
        mov     rdi, rax                ; RDI = the name
        test    r12, r12
        jz      .fits                   ; (the first follows the heading)
        dos     DOS_PUTS, addr t_comma
        inc     esi
        mov     rcx, rdi
        call    str_len
        lea     eax, [rsi + rax + 2]    ; a space, the name, and a comma
        cmp     eax, 79                 ; or full stop after it
        jbe     .space
        dos     DOS_PUTS, addr t_eol    ; no room: a new line, indented
        dos     DOS_PUTS, addr t_indent
        mov     esi, 2
        jmp     .fits
.space:
        dos     DOS_PUTC, ' '
        inc     esi
.fits:
        dos     DOS_PUTS, rdi
        mov     rcx, rdi
        call    str_len
        add     esi, eax
        inc     r12
        add     rbx, CMD_SIZE
        jmp     .next
.done:
        dos     DOS_PUTS, addr t_aliasend
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin dir
; ---------------------------------------------------------------------------
; DIR [-W] [path] (chapter 26): MS-DOS's DIR is CATALOG, and DIR /W is CAT
; (SP-DOS options start with -, so here it's DIR -W). The one alias that
; looks at its words: it takes -W out, if it's there, and hands the rest
; to CAT's or CATALOG's routine, which never know DIR was typed.
; ---------------------------------------------------------------------------
cmd_dir:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rdi, rcx                ; RDI = how many words
        mov     rsi, rdx                ; RSI = the words
        mov     ebx, 1
.find:
        cmp     rbx, rdi
        jae     .catalog                ; no -W: it's CATALOG
        mov     rcx, [rsi + rbx*8]
        lea     rdx, [o_wide]
        call    str_compare             ; -W or -w
        test    eax, eax
        jz      .close_up
        inc     rbx
        jmp     .find
.close_up:
        lea     rax, [rbx + 1]          ; move each later word down one,
        cmp     rax, rdi                ; over the -W
        jae     .cat
        mov     rcx, [rsi + rax*8]
        mov     [rsi + rbx*8], rcx
        inc     rbx
        jmp     .close_up
.cat:
        lea     rcx, [rdi - 1]          ; one word fewer
        mov     rdx, rsi
        call    cmd_cat
        jmp     .out
.catalog:
        mov     rcx, rdi
        mov     rdx, rsi
        call    cmd_catalog
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; HOME: clear the screen.
; ---------------------------------------------------------------------------
cmd_home:
        sub     rsp, 40
        dos     DOS_CLEAR
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; ECHO [text]: print the text, exactly as typed.
; ---------------------------------------------------------------------------
cmd_echo:
        push    rbx
        sub     rsp, 32
        mov     rbx, r8
        mov     rcx, rbx                ; ECHO ON / ECHO OFF (chapter 19):
        lea     rdx, [w_on]             ; show batch-file lines as they run,
        call    str_compare             ; or don't
        test    eax, eax
        jnz     .not_on
        mov     byte [EchoOn], 1
        jmp     .out
.not_on:
        mov     rcx, rbx
        lea     rdx, [w_off]
        call    str_compare
        test    eax, eax
        jnz     .print
        mov     byte [EchoOn], 0
        jmp     .out
.print:
        dos     DOS_PUTS, rbx
        dos     DOS_PUTC, 10
.out:
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; VERSION: show the version.
; ---------------------------------------------------------------------------
cmd_ver:
cmd_version:
        push    rbx
        sub     rsp, 32
        dos     DOS_PUTS, addr t_version
        dos     DOS_VERSION
        mov     rbx, rax
        movzx   ecx, bh
        dos     DOS_PUTDEC, rcx, 0
        dos     DOS_PUTC, '.'
        movzx   ecx, bl
        dos     DOS_PUTDEC, rcx, 0
        dos     DOS_PUTC, 10
        add     rsp, 32
        pop     rbx
        ret

; @book-begin date
; ---------------------------------------------------------------------------
; DATE [date]: show today's date, or set it.
; ---------------------------------------------------------------------------
cmd_date:
        push    rbx
        sub     rsp, 32
        cmp     rcx, 2
        jae     .set
        dos     DOS_GETDATE
        jc      .error
        dos     DOS_DATESTR, rax, addr CmdText
        dos     DOS_PUTS, addr t_today
        dos     DOS_PUTS, addr CmdText
        dos     DOS_PUTC, 10
        jmp     .out
.set:
        mov     rbx, [rdx + 8]          ; the date typed
        dos     DOS_PARSEDATE, rbx
        jc      .bad
        dos     DOS_SETDATE, rax
        jnc     .out
.bad:
        mov     rcx, rax
        mov     rdx, rbx
        call    cmd_error               ; "Not a valid date or time: 2026-13-01"
        jmp     .out
.error:
        mov     rcx, rax
        xor     edx, edx
        call    cmd_error
.out:
        add     rsp, 32
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; TIME [time]: show the time, or set it.
; ---------------------------------------------------------------------------
cmd_time:
        push    rbx
        sub     rsp, 32
        cmp     rcx, 2
        jae     .set
        dos     DOS_GETDATE             ; RDX = the time
        jc      .error
        dos     DOS_TIMESTR, rdx, addr CmdText
        dos     DOS_PUTS, addr t_timeis
        dos     DOS_PUTS, addr CmdText
        dos     DOS_PUTC, 10
        jmp     .out
.set:
        mov     rbx, [rdx + 8]
        dos     DOS_PARSETIME, rbx
        jc      .bad
        dos     DOS_SETTIME, rax
        jnc     .out
.bad:
        mov     rcx, rax
        mov     rdx, rbx
        call    cmd_error
        jmp     .out
.error:
        mov     rcx, rax
        xor     edx, edx
        call    cmd_error
.out:
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; FRE: show the computer's memory and SP-DOS's own.
; ---------------------------------------------------------------------------
cmd_fre:
        push    rbx
        push    rsi
        sub     rsp, 40
        dos     DOS_SYSMEM              ; RAX = RAM, RDX = RAM still free
        mov     rsi, rax                ; (calls change RAX and RDX: keep both)
        mov     rbx, rdx
        dos     DOS_PUTS, addr t_ram
        shr     rsi, 20
        dos     DOS_PUTDEC, rsi, 1
        dos     DOS_PUTS, addr t_mbtotal
        shr     rbx, 20
        dos     DOS_PUTDEC, rbx, 1
        dos     DOS_PUTS, addr t_mbfree
        dos     DOS_MEMINFO, addr MemTable
        dos     DOS_PUTS, addr t_heap
        mov     rcx, [MemTable]
        shr     rcx, 10
        dos     DOS_PUTDEC, rcx, 1
        dos     DOS_PUTS, addr t_kbtotal
        mov     rcx, [MemTable + 16]
        shr     rcx, 10
        dos     DOS_PUTDEC, rcx, 1
        dos     DOS_PUTS, addr t_kbfree
        dos     DOS_PUTS, addr t_largest
        mov     rcx, [MemTable + 24]
        shr     rcx, 10
        dos     DOS_PUTDEC, rcx, 1
        dos     DOS_PUTS, addr t_kbinuse
        dos     DOS_PUTDEC, [MemTable + 32], 0
        dos     DOS_PUTS, addr t_blocks
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; @book-begin set
; ---------------------------------------------------------------------------
; SET                  list every variable
; SET name             show one variable
; SET name=value       set a variable (SET name= removes it)
; ---------------------------------------------------------------------------
cmd_set:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, r8                 ; RSI = the rest of the line
        cmp     byte [rsi], 0
        je      .list

        ; Copy the name (up to '=' or the end) into SetName.
        lea     rdi, [SetName]
        lea     rdx, [SetName + SETNAME_MAX]    ; RDX = the end of its room
        xor     ebx, ebx                ; RBX = 0: no '=' seen yet
.name:
        mov     al, [rsi]
        test    al, al
        jz      .named
        inc     rsi
        cmp     al, '='
        je      .equals
        cmp     rdi, rdx
        jae     .name                   ; (too long: the rest is dropped)
        mov     [rdi], al
        inc     rdi
        jmp     .name
.equals:
        mov     ebx, 1
.named:
        ; Take any spaces off the end of the name.
        lea     rax, [SetName]
.trim:
        cmp     rdi, rax
        je      .trimmed
        cmp     byte [rdi - 1], ' '
        jne     .trimmed
        dec     rdi
        jmp     .trim
.trimmed:
        mov     byte [rdi], 0
        test    ebx, ebx
        jz      .show_one
        dos     DOS_SETENV, addr SetName, rsi   ; RSI = the value, as typed
        jnc     .out
        mov     rcx, rax
        lea     rdx, [SetName]
        call    cmd_error
        jmp     .out

.show_one:
        dos     DOS_GETENV, addr SetName
        jc      .not_set
        mov     rbx, rax
        dos     DOS_PUTS, addr SetName
        dos     DOS_PUTC, '='
        dos     DOS_PUTS, rbx
        dos     DOS_PUTC, 10
        jmp     .out
.not_set:
        dos     DOS_PUTS, addr SetName
        dos     DOS_PUTS, addr t_notset
        jmp     .out

.list:
        xor     ebx, ebx
.each:
        dos     DOS_ENVENUM, rbx
        jc      .listed
        dos     DOS_PUTS, rax
        dos     DOS_PUTC, 10
        inc     rbx
        jmp     .each
.listed:
        test    rbx, rbx
        jnz     .out
        dos     DOS_PUTS, addr t_noenv
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; PATH                 show where COMMAND looks for programs
; PATH folders         set it (folders separated by ;)
; PATH ;               clear it
; ---------------------------------------------------------------------------
cmd_path:
        push    rbx
        sub     rsp, 32
        cmp     byte [r8], 0
        je      .show
        mov     rdx, r8
        cmp     word [r8], ';'          ; just ";" (and its 0): clear
        jne     .set
        xor     edx, edx
.set:
        dos     DOS_SETENV, addr n_path, rdx
        jmp     .out
.show:
        dos     DOS_GETENV, addr n_path
        jc      .none
        mov     rbx, rax
        dos     DOS_PUTS, addr t_pathis
        dos     DOS_PUTS, rbx
        dos     DOS_PUTC, 10
        jmp     .out
.none:
        dos     DOS_PUTS, addr t_nopath
.out:
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; PROMPT [text]: change the prompt; PROMPT alone goes back to $P>.
; ---------------------------------------------------------------------------
cmd_promptc:
        sub     rsp, 40
        dos     DOS_SETENV, addr n_promptc, r8  ; (empty text removes it)
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; RESTART: restart the computer.
; ---------------------------------------------------------------------------
cmd_restart:
        sub     rsp, 40
        dos     DOS_PUTS, addr t_restart
        dos     DOS_RESTART

; ---------------------------------------------------------------------------
; BYE: switch the computer off.
; ---------------------------------------------------------------------------
cmd_bye:
        sub     rsp, 40
        dos     DOS_PUTS, addr t_bye
        dos     DOS_SHUTDOWN

section '.data' data readable writeable

CmdText         rb      32
MemTable        dq      6 dup 0

n_bye      db 'BYE', 0
n_date     db 'DATE', 0
n_echo     db 'ECHO', 0
n_exec     db 'EXEC', 0
n_exit     db 'EXIT', 0
n_call     db 'CALL', 0
n_goto     db 'GOTO', 0
n_if       db 'IF', 0
n_pause    db 'PAUSE', 0
n_rem      db 'REM', 0
n_shift    db 'SHIFT', 0
w_on       db 'ON', 0
w_off      db 'OFF', 0
n_fre      db 'FRE', 0
n_help     db 'HELP', 0
n_home     db 'HOME', 0
n_restart  db 'RESTART', 0
n_time     db 'TIME', 0
n_version  db 'VERSION', 0

s_bye      db 'Switch the computer off', 0
s_date     db 'Show or set the date', 0
s_echo     db 'Print a line of text', 0
s_exec     db 'Run a batch file (a text file of commands)', 0
s_exit     db 'Leave a batch file, or COMMAND', 0
s_call     db 'Run a batch file, then carry on', 0
s_goto     db 'Jump to a :label', 0
s_if       db 'Run a command only if...', 0
s_pause    db 'Wait for a key', 0
s_rem      db 'A remark: does nothing', 0
s_shift    db 'Move the parameters down one', 0
s_fre      db 'Show how much memory is free', 0
s_help     db 'List the commands, or explain one', 0
s_home     db 'Clear the screen', 0
s_restart  db 'Restart the computer', 0
s_time     db 'Show or set the time', 0
s_version  db 'Show which version of SP-DOS this is', 0

h_bye      db 'BYE', 10
           db '  Switches the computer off.', 10, 0
h_date     db 'DATE [date]', 10
           db '  Shows today''s date. With a date, sets it.', 10
           db '  Example: DATE 2026-11-27', 10, 0
h_echo     db 'ECHO [text]', 10
           db '  Prints the text, exactly as typed.', 10
           db '  Example: ECHO Hello there!', 10
           db '  In batch files, ECHO ON shows each line before it runs; ECHO', 10
           db '  OFF (the start) doesn''t. @ before a line keeps it quiet.', 10, 0
h_exec     db 'EXEC file [parameters]', 10
           db '  Runs a batch file: a text file of commands, one per line.', 10
           db '  Typing a batch file''s name does the same (NAME.SPX is looked', 10
           db '  for first, then NAME.BAT, then NAME.SPP).', 10
           db '  In the file, %1 to %9 are the parameters.', 10
           db '  Example: EXEC BACKUP.BAT /DATA', 10, 0
h_exit     db 'EXIT [number]', 10
           db '  In a batch file: stops it; the number becomes the RESULT.', 10
           db '  At the prompt: leaves COMMAND (SP-DOS starts it again).', 10, 0
h_call     db 'CALL name [parameters]', 10
           db '  In a batch file: runs another batch file, then carries on', 10
           db '  with the next line. (Without CALL, the other one would take', 10
           db '  over.)', 10, 0
h_goto     db 'GOTO label', 10
           db '  In a batch file: carries on after the line :label.', 10
           db '  Example: GOTO DONE ... :DONE', 10, 0
h_if       db 'IF [NOT] EXIST name command', 10
           db 'IF [NOT] RESULT number command', 10
           db 'IF [NOT] text1==text2 command', 10
           db '  Runs the command only if the name exists, the last program''s', 10
           db '  exit code was the number, or the two texts are the same.', 10
           db '  Example: IF "%1"=="" GOTO HELP', 10, 0
h_pause    db 'PAUSE', 10
           db '  Waits for a key. Esc stops the batch file.', 10, 0
h_rem      db 'REM [text]', 10
           db '  A remark, for whoever reads the batch file. Does nothing.', 10, 0
h_shift    db 'SHIFT', 10
           db '  Moves the parameters down: %2 becomes %1, and so on, so a', 10
           db '  batch file can work through more than nine.', 10, 0
t_batchcmds db 'In batch files: CALL, GOTO, IF, PAUSE, REM, SHIFT.', 10, 0
h_fre      db 'FRE', 10
           db '  Shows the computer''s memory, and SP-DOS''s own memory.', 10, 0
h_help     db 'HELP [command]', 10
           db '  Lists the commands. With a command''s name, explains it.', 10
           db '  Typing a command followed by -? does the same.', 10
           db '  Example: HELP DATE', 10, 0
h_home     db 'HOME', 10
           db '  Clears the screen.', 10, 0
h_restart  db 'RESTART', 10
           db '  Restarts the computer.', 10, 0
h_time     db 'TIME [time]', 10
           db '  Shows the time. With a time, sets it (seconds are optional).', 10
           db '  Example: TIME 14:30', 10, 0
h_version  db 'VERSION', 10
           db '  Shows which version of SP-DOS this is.', 10, 0

t_commands db 'Commands:', 10, 0
t_indent   db '  ', 0
t_more     db 'Type HELP and a command''s name, or the command and -?, for more.', 10, 0
t_nohelp   db 'No command called ', 0
t_version  db 'SP-DOS version ', 0
t_today    db 'Today is ', 0
t_timeis   db 'The time is ', 0
t_ram      db 'Computer memory: ', 0
t_mbtotal  db ' MB, ', 0
t_mbfree   db ' MB not yet in use', 10, 0
t_heap     db 'SP-DOS memory:   ', 0
t_kbtotal  db ' KB, ', 0
t_kbfree   db ' KB free', 10, 0
t_largest  db 'Largest free block: ', 0
t_kbinuse  db ' KB. Blocks in use: ', 0
t_blocks   db 10, 0
t_restart  db 'Restarting...', 10, 0
t_bye      db 'Goodbye!', 10, 0

SETNAME_MAX     = 63
SetName         rb      SETNAME_MAX + 1

n_set      db 'SET', 0
n_path     db 'PATH', 0
n_promptc  db 'PROMPT', 0

s_set      db 'Show or set variables', 0
s_path     db 'Show or set where programs are looked for', 0
s_prompt   db 'Change the prompt', 0

h_set      db 'SET [name[=value]]', 10
           db '  SET alone lists every variable. SET name shows one.', 10
           db '  SET name=value sets one; SET name= removes it.', 10
           db '  Anywhere in a command line, %name% is replaced by its value.', 10
           db '  Example: SET GREETING=Hello', 10, 0
h_path     db 'PATH [folders]', 10
           db '  Shows or sets the folders COMMAND looks in for programs,', 10
           db '  separated by ; (PATH ; clears it).', 10
           db '  Example: PATH */SPDOS;/DATADISK/TOOLS', 10, 0
h_prompt   db 'PROMPT [text]', 10
           db '  Changes the prompt. In the text, $P is the working prefix,', 10
           db '  $G is >, $L <, $B |, $Q =, $D the date, $T the time,', 10
           db '  $V the version, $_ a new line and $$ a $ sign.', 10
           db '  PROMPT alone goes back to the usual prompt, $P>.', 10
           db '  Example: PROMPT $T $P$G', 10, 0

t_notset   db ' is not set', 10, 0
t_noenv    db 'No variables are set.', 10, 0
t_pathis   db 'PATH=', 0
t_nopath   db 'No PATH is set.', 10, 0
