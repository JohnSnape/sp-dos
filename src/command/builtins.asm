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
; ---------------------------------------------------------------------------
CommandTable:
        dq      n_bye,     cmd_bye,     s_bye,     h_bye
        dq      n_date,    cmd_date,    s_date,    h_date
        dq      n_echo,    cmd_echo,    s_echo,    h_echo
        dq      n_fre,     cmd_fre,     s_fre,     h_fre
        dq      n_help,    cmd_help,    s_help,    h_help
        dq      n_home,    cmd_home,    s_home,    h_home
        dq      n_restart, cmd_restart, s_restart, h_restart
        dq      n_time,    cmd_time,    s_time,    h_time
        dq      n_version, cmd_ver,     s_version, h_version
        dq      0
; @book-end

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
        mov     rsi, [rbx + CMD.Name]
        test    rsi, rsi
        jz      .listed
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
        dos     DOS_PUTS, [rbx + CMD.Summary]
        dos     DOS_PUTC, 10
        add     rbx, CMD_SIZE
        jmp     .list
.listed:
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
        sub     rsp, 40
        dos     DOS_PUTS, r8
        dos     DOS_PUTC, 10
        add     rsp, 40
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
n_fre      db 'FRE', 0
n_help     db 'HELP', 0
n_home     db 'HOME', 0
n_restart  db 'RESTART', 0
n_time     db 'TIME', 0
n_version  db 'VERSION', 0

s_bye      db 'Switch the computer off', 0
s_date     db 'Show or set the date', 0
s_echo     db 'Print a line of text', 0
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
           db '  Example: ECHO Hello there!', 10, 0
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
