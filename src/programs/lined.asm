; ===========================================================================
; SP-DOS - programs\lined.asm
;
; Chapter 20: LINED, a line editor in the spirit of MS-DOS's EDLIN.
;
;   LINED file
;
; The file is read into memory, one block per line, with a table of
; pointers to keep them in order. Commands are typed at the * prompt; the
; line numbers in them can also be . (the current line) or $ (the last).
;
;   L [from [to]]   list lines (L alone: around the current line)
;   number          edit that line: type its new text (Enter alone keeps it)
;   I [n]           insert lines before line n (Ctrl-Z on an empty line stops)
;   A               add lines at the end
;   D [from [to]]   delete lines
;   S [text]        search for the next line containing the text
;   W [file]        write the file (to another name, if one is given)
;   E               write the file and leave
;   Q               leave without writing (asks, if there are changes)
;   ?               this list
;
; Nothing is freed when LINED ends: SP-DOS frees a program's memory itself.
; ===========================================================================

include 'program.inc'

        program main

LIST_LINES      = 20                    ; L with no numbers shows this many
TABLE_START     = 256                   ; room for lines; doubles as needed

main:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        mov     rcx, rsi                ; the file's name
        lea     rdx, [FileName]
        call    arg_next
        jc      .usage
        lea     rcx, [FileName]
        call    arg_option
        jc      .named
        cmp     al, '?'
        je      .help
.usage:
        dos     DOS_EPUTS, addr t_usage
        mov     eax, 2
        jmp     .out
.help:
        dos     DOS_PUTS, addr t_usage
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.named:
        dos     DOS_ALLOC, TABLE_START * 8
        jc      .no_memory
        mov     [Table], rax
        mov     qword [Cap], TABLE_START
        call    load_file
        mov     qword [Current], 1
        dos     DOS_PUTS, addr t_hint

; @book-begin loop
; --- The command loop ---------------------------------------------------------
.command:
        dos     DOS_PUTC, '*'
        dos     DOS_READLINE, addr Cmd, LINE_MAX
        jc      .end_of_input           ; (no more input: leave)
        lea     rcx, [Cmd]
        call    str_skip_spaces
        mov     rsi, rax                ; RSI = the command
        mov     al, [rsi]
        test    al, al
        jz      .command                ; an empty line: nothing to do
        cmp     al, '.'                 ; a line number: edit that line
        je      .edit
        cmp     al, '$'
        je      .edit
        cmp     al, '0'
        jb      .letter
        cmp     al, '9'
        jbe     .edit
.letter:
        mov     cl, al
        call    char_upper
        lea     rcx, [rsi + 1]          ; RCX = what follows the letter
        cmp     al, 'L'
        je      .list
        cmp     al, 'I'
        je      .insert
        cmp     al, 'A'
        je      .append
        cmp     al, 'D'
        je      .delete
        cmp     al, 'S'
        je      .search
        cmp     al, 'W'
        je      .write
        cmp     al, 'E'
        je      .save_exit
        cmp     al, 'Q'
        je      .quit
        cmp     al, '?'
        je      .show_help
        dos     DOS_PUTS, addr t_unknown
        jmp     .command
.edit:
        mov     rcx, rsi
        call    edit_line
        jmp     .command
.list:
        call    list_lines
        jmp     .command
.insert:
        xor     edx, edx
        call    insert_lines
        jmp     .command
.append:
        mov     edx, 1
        call    insert_lines
        jmp     .command
.delete:
        call    delete_lines
        jmp     .command
.search:
        call    search
        jmp     .command
.write:
        call    write_file
        jmp     .command
.save_exit:
        call    write_file
        jc      .command                ; (it couldn't be written: stay)
        jmp     .leave
.quit:
        cmp     byte [Modified], 0
        je      .leave
        dos     DOS_PUTS, addr t_sure
        dos     DOS_GETKEY
        mov     rbx, rax
        mov     cl, bl
        dos     DOS_PUTC, rcx
        dos     DOS_PUTC, 10
        or      bl, 0x20
        cmp     bl, 'y'
        jne     .command
        jmp     .leave
.show_help:
        dos     DOS_PUTS, addr t_help
        jmp     .command
; @book-end

.end_of_input:
        cmp     byte [Modified], 0
        je      .leave
        dos     DOS_EPUTS, addr t_lost
.leave:
        xor     eax, eax
        jmp     .out
.no_memory:
        mov     ecx, ERR_NO_MEMORY
        xor     edx, edx
        call    show_error
        mov     eax, 2
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; load_file: read FileName into memory, a line at a time. A file that isn't
; there yet is a new file. Ends the program if it can't be read.
; ---------------------------------------------------------------------------
load_file:
        push    rbx
        sub     rsp, 32
        dos     DOS_OPEN, addr FileName, OPEN_READ
        jnc     .opened
        cmp     eax, ERR_NOT_FOUND
        jne     .error
        dos     DOS_PUTS, addr t_newfile
        dos     DOS_PUTS, addr FileName
        dos     DOS_PUTC, 10
        jmp     .out
.opened:
        mov     rbx, rax
        lea     rcx, [Reader]
        mov     rdx, rbx
        call    rd_init
.line:
        lea     rcx, [Reader]
        lea     rdx, [Buf]
        mov     r8d, LINE_MAX
        call    rd_line
        jc      .loaded
        mov     rcx, [Count]
        lea     rdx, [Buf]
        call    insert_line
        jnc     .line
.error:
        mov     ecx, eax
        lea     rdx, [FileName]
        call    show_error
        dos     DOS_EXIT, 2
.loaded:
        dos     DOS_CLOSE, rbx
        dos     DOS_PUTS, addr FileName
        dos     DOS_PUTS, addr t_colon
        dos     DOS_PUTDEC, [Count], 1
        dos     DOS_PUTS, addr t_lines
.out:
        mov     byte [Modified], 0
        add     rsp, 32
        pop     rbx
        ret

; @book-begin lines
; ---------------------------------------------------------------------------
; insert_line: put a copy of a line into the table.
;   RCX = where it goes (0 = before the first line, Count = at the end)
;   RDX = the line's text
;   Carry set (ERR_NO_MEMORY) if there's no room.
;
; The line gets a block of its own, just big enough. Then every pointer
; from that place on moves up one, starting from the end, to make a gap.
; ---------------------------------------------------------------------------
insert_line:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx                ; RSI = where it goes
        mov     rdi, rdx                ; RDI = the text
        mov     rcx, rdi
        call    str_len
        lea     rcx, [rax + 1]
        dos     DOS_ALLOC, rcx
        jc      .out
        mov     rbx, rax                ; RBX = its block
        mov     rcx, rbx
        mov     rdx, rdi
        call    str_copy
        mov     rax, [Count]            ; the table is full: double it
        cmp     rax, [Cap]
        jb      .room
        mov     rdx, [Cap]
        shl     rdx, 4                  ; (twice as many lines, 8 bytes each)
        dos     DOS_RESIZE, [Table], rdx
        jc      .no_room
        mov     [Table], rax            ; (it may have moved)
        shl     qword [Cap], 1
.room:
        mov     rdx, [Table]
        mov     rcx, [Count]
.up:
        cmp     rcx, rsi                ; move the pointers up, from the end
        jbe     .put
        mov     rax, [rdx + rcx * 8 - 8]
        mov     [rdx + rcx * 8], rax
        dec     rcx
        jmp     .up
.put:
        mov     [rdx + rsi * 8], rbx    ; the new line goes in the gap
        inc     qword [Count]
        mov     byte [Modified], 1
        clc
        jmp     .out
.no_room:
        dos     DOS_FREE, rbx
        mov     eax, ERR_NO_MEMORY
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; remove_line: RCX = a line (0 = the first). Free its block, and move every
; pointer after it down one to close the gap.
; ---------------------------------------------------------------------------
remove_line:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        mov     rdx, [Table]
        dos     DOS_FREE, [rdx + rbx * 8]
        mov     rdx, [Table]
        mov     rcx, rbx
.down:
        lea     rax, [rcx + 1]
        cmp     rax, [Count]
        jae     .closed
        mov     r8, [rdx + rcx * 8 + 8]
        mov     [rdx + rcx * 8], r8
        inc     rcx
        jmp     .down
.closed:
        dec     qword [Count]
        mov     byte [Modified], 1
        add     rsp, 32
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; parse_num: RCX = where we are in a command. Skips spaces and commas, then
; reads a line number: digits, . (the current line) or $ (the last line).
;   Returns RAX = the number, RDX = what follows. Carry set if there's no
;   number there.
; ---------------------------------------------------------------------------
parse_num:
        mov     al, [rcx]
        cmp     al, ' '
        je      .skip
        cmp     al, ','
        jne     .look
.skip:
        inc     rcx
        jmp     parse_num
.look:
        lea     rdx, [rcx + 1]
        cmp     al, '.'
        jne     .not_dot
        mov     rax, [Current]
        clc
        ret
.not_dot:
        cmp     al, '$'
        jne     .not_last
        mov     rax, [Count]
        clc
        ret
.not_last:
        cmp     al, '0'
        jb      .none
        cmp     al, '9'
        ja      .none
        jmp     str_to_num              ; (it returns for us)
.none:
        mov     rdx, rcx
        stc
        ret

; ---------------------------------------------------------------------------
; make_prefix: RCX = a line number. Builds "   12:*" in Prefix: the number
; in five places, a colon, and * if it's the current line.
; ---------------------------------------------------------------------------
make_prefix:
        sub     rsp, 40
        mov     [PrefixNum], rcx
        lea     rdx, [NumBuf]
        xor     r8d, r8d
        call    num_to_dec              ; RAX = how many digits
        lea     rdx, [Prefix]
        mov     dword [rdx], '    '
        mov     byte [rdx + 4], ' '
        mov     ecx, 5
        sub     rcx, rax                ; right-aligned: start 5 - digits in
        jae     .copy
        xor     ecx, ecx
.copy:
        lea     r8, [NumBuf]
.digit:
        mov     r9b, [r8]
        test    r9b, r9b
        jz      .colon
        mov     [rdx + rcx], r9b
        inc     r8
        inc     rcx
        jmp     .digit
.colon:
        mov     byte [rdx + rcx], ':'
        mov     byte [rdx + rcx + 1], ' '
        mov     rax, [PrefixNum]
        cmp     rax, [Current]
        jne     .end
        mov     byte [rdx + rcx + 1], '*'
.end:
        mov     byte [rdx + rcx + 2], 0
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; show_line: RCX = a line number (1 = the first). Print it with its prefix.
; ---------------------------------------------------------------------------
show_line:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        call    make_prefix
        dos     DOS_PUTS, addr Prefix
        mov     rdx, [Table]
        dos     DOS_PUTS, [rdx + rbx * 8 - 8]
        dos     DOS_PUTC, 10
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; L [from [to]]: list lines. L alone lists 20 lines around the current one;
; L from lists 20 from there.
; ---------------------------------------------------------------------------
list_lines:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        cmp     qword [Count], 0
        jne     .some
        dos     DOS_PUTS, addr t_empty
        jmp     .out
.some:
        call    parse_num
        jnc     .from
        mov     rax, [Current]          ; no numbers: start 10 lines back
        sub     rax, LIST_LINES / 2
        cmp     rax, 1
        jge     .start
        mov     eax, 1
.start:
        mov     rbx, rax
        lea     rdi, [rbx + LIST_LINES - 1]
        jmp     .range
.from:
        mov     rbx, rax                ; RBX = from
        lea     rdi, [rbx + LIST_LINES - 1]
        mov     rcx, rdx
        call    parse_num
        jc      .range
        mov     rdi, rax                ; RDI = to
.range:
        cmp     rdi, [Count]            ; not past the end
        jbe     .clamped
        mov     rdi, [Count]
.clamped:
        cmp     rbx, 1
        jae     .each
        mov     ebx, 1
.each:
        cmp     rbx, rdi
        ja      .out
        mov     rcx, rbx
        call    show_line
        inc     rbx
        jmp     .each
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; @book-begin edit
; ---------------------------------------------------------------------------
; edit_line: RCX = the command: a line number. Show the line, then take
; its new text. Enter alone (or Ctrl-Z) leaves it as it was.
; ---------------------------------------------------------------------------
edit_line:
        push    rbx
        push    rsi
        sub     rsp, 40
        call    parse_num
        jc      .bad
        mov     rbx, rax                ; RBX = the line number
        test    rbx, rbx
        jz      .bad
        cmp     rbx, [Count]
        ja      .bad
        mov     [Current], rbx
        mov     rcx, rbx                ; show it as it is
        call    show_line
        mov     rcx, rbx                ; then ask for the new text
        call    make_prefix
        dos     DOS_PUTS, addr Prefix
        dos     DOS_READLINE, addr Buf, LINE_MAX
        jc      .out
        cmp     byte [Buf], 0
        je      .out                    ; Enter alone: unchanged
        lea     rcx, [rbx - 1]          ; the new line goes in, the old one
        lea     rdx, [Buf]              ; (now one further on) comes out
        call    insert_line
        jc      .no_memory
        mov     rcx, rbx
        call    remove_line
        jmp     .out
.no_memory:
        mov     ecx, eax
        xor     edx, edx
        call    show_error
        jmp     .out
.bad:
        dos     DOS_PUTS, addr t_noline
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; insert_lines: RCX = after the command letter; RDX = 1 for A (add at the
; end), 0 for I [n] (before line n, or the current line). Lines are typed
; one at a time until Ctrl-Z on an empty line.
; ---------------------------------------------------------------------------
insert_lines:
        push    rbx
        sub     rsp, 32
        mov     rbx, [Count]            ; A: after the last line
        inc     rbx
        test    edx, edx
        jnz     .go
        mov     rbx, [Current]          ; I: the current line, or the
        call    parse_num               ; number given
        jc      .check
        mov     rbx, rax
.check:
        test    rbx, rbx
        jz      .bad
        mov     rax, [Count]
        inc     rax
        cmp     rbx, rax
        ja      .bad
.go:
        dos     DOS_PUTS, addr t_typelines
.next:
        mov     [Current], rbx
        mov     rcx, rbx
        call    make_prefix
        dos     DOS_PUTS, addr Prefix
        dos     DOS_READLINE, addr Buf, LINE_MAX
        jc      .out                    ; Ctrl-Z: that's all
        lea     rcx, [rbx - 1]
        lea     rdx, [Buf]
        call    insert_line
        jc      .no_memory
        inc     rbx
        jmp     .next
.no_memory:
        mov     ecx, eax
        xor     edx, edx
        call    show_error
        jmp     .out
.bad:
        dos     DOS_PUTS, addr t_noline
.out:
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; D [from [to]]: delete lines (D alone: the current line).
; ---------------------------------------------------------------------------
delete_lines:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, [Current]          ; RBX = from
        call    parse_num
        jc      .one
        mov     rbx, rax
        mov     rcx, rdx
        call    parse_num
        jnc     .two
.one:
        mov     rax, rbx
.two:
        mov     rdi, rax                ; RDI = to
        test    rbx, rbx
        jz      .bad
        cmp     rbx, rdi
        ja      .bad
        cmp     rdi, [Count]
        ja      .bad
        mov     rsi, rdi
        sub     rsi, rbx
        inc     rsi                     ; RSI = how many
.each:
        lea     rcx, [rbx - 1]          ; the same place each time: the
        call    remove_line             ; lines after it move down
        dec     rsi
        jnz     .each
        mov     rax, [Count]            ; the current line: the one after
        cmp     rbx, rax                ; them, or the new last line
        jbe     .current
        mov     rbx, rax
        test    rbx, rbx
        jnz     .current
        mov     ebx, 1
.current:
        mov     [Current], rbx
        jmp     .out
.bad:
        dos     DOS_PUTS, addr t_noline
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; S [text]: find the next line, after the current one, that contains the
; text (upper and lower case don't matter). S alone looks for the same
; text again.
; ---------------------------------------------------------------------------
search:
        push    rbx
        sub     rsp, 32
        call    str_skip_spaces
        cmp     byte [rax], 0
        je      .again
        lea     rcx, [SearchText]
        mov     rdx, rax
        call    str_copy
        lea     rcx, [SearchText]
        call    str_upper
.again:
        cmp     byte [SearchText], 0
        je      .not_found
        mov     rbx, [Current]          ; RBX = the line to try (1 = first)
.next:
        inc     rbx
        cmp     rbx, [Count]
        ja      .not_found
        mov     rdx, [Table]            ; an upper-case copy of the line
        lea     rcx, [Buf]
        mov     rdx, [rdx + rbx * 8 - 8]
        call    str_copy
        lea     rcx, [Buf]
        call    str_upper
        lea     rcx, [Buf]
        lea     rdx, [SearchText]
        call    find_text
        jc      .next
        mov     [Current], rbx
        mov     rcx, rbx
        call    show_line
        jmp     .out
.not_found:
        dos     DOS_PUTS, addr t_notfound
.out:
        add     rsp, 32
        pop     rbx
        ret

; find_text: RCX = a line, RDX = text. Carry clear if the text is in the
; line. (The same search as FIND's.)
find_text:
.start:
        xor     eax, eax
.compare:
        mov     r8b, [rdx + rax]
        test    r8b, r8b
        jz      .found
        mov     r9b, [rcx + rax]
        test    r9b, r9b
        jz      .not_found
        cmp     r8b, r9b
        jne     .next_start
        inc     rax
        jmp     .compare
.next_start:
        inc     rcx
        jmp     .start
.found:
        clc
        ret
.not_found:
        stc
        ret

; @book-begin write
; ---------------------------------------------------------------------------
; write_file: RCX = after the W (a new name, or nothing). Write every line,
; each ending in carriage return + line feed, through a 4 KB buffer.
; Carry set if the file couldn't be written.
; ---------------------------------------------------------------------------
write_file:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        call    str_skip_spaces         ; a new name?
        cmp     byte [rax], 0
        je      .create
        lea     rcx, [FileName]
        mov     rdx, rax
        call    str_copy
.create:
        dos     DOS_CREATE, addr FileName
        jc      .error
        mov     r12, rax                ; R12 = the file
        xor     ebx, ebx                ; RBX = the line
        xor     edi, edi                ; RDI = bytes in OutBuf
.line:
        cmp     rbx, [Count]
        jae     .flush
        mov     rdx, [Table]
        mov     rsi, [rdx + rbx * 8]    ; RSI = its text
.char:
        cmp     edi, OUT_SIZE - 2       ; keep room for CR LF
        jb      .room
        call    .write_out
        jc      .write_error
.room:
        mov     al, [rsi]
        test    al, al
        jz      .end_of_line
        lea     rcx, [OutBuf]
        mov     [rcx + rdi], al
        inc     rsi
        inc     edi
        jmp     .char
.end_of_line:
        lea     rcx, [OutBuf]
        mov     word [rcx + rdi], 0x0A0D        ; CR, LF
        add     edi, 2
        inc     rbx
        jmp     .line
.flush:
        call    .write_out
        jc      .write_error
        dos     DOS_CLOSE, r12
        mov     byte [Modified], 0
        dos     DOS_PUTDEC, [Count], 1
        dos     DOS_PUTS, addr t_written
        dos     DOS_PUTS, addr FileName
        dos     DOS_PUTS, addr t_dot
        clc
        jmp     .out
.write_error:
        mov     rbx, rax
        dos     DOS_CLOSE, r12
        mov     rax, rbx
.error:
        mov     ecx, eax
        lea     rdx, [FileName]
        call    show_error
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; .write_out: write OutBuf's RDI bytes to the file, and empty it.
.write_out:
        sub     rsp, 40
        test    edi, edi
        jz      .written
        dos     DOS_WRITE, r12, addr OutBuf, rdi
        jc      .write_done
        xor     edi, edi
.written:
        clc
.write_done:
        lea     rsp, [rsp + 40]
        ret
; @book-end

OUT_SIZE        = 4096

t_usage db      'LINED file', 10, 0
t_help  db      'Commands (n can be a number, . for the current line, $ for the last):', 10
        db      '  L [from [to]]   list lines        n      edit line n', 10
        db      '  I [n]           insert lines      A      add lines at the end', 10
        db      '  D [from [to]]   delete lines      S text search', 10
        db      '  W [file]        write the file    E      write it and leave', 10
        db      '  Q               leave without writing', 10, 0
t_hint  db      'Type ? for the commands.', 10, 0
t_newfile db    'New file: ', 0
t_colon db      ': ', 0
t_lines db      ' lines', 10, 0
t_empty db      'The file is empty. A adds lines.', 10, 0
t_unknown db    'Unknown command. Type ? for the commands.', 10, 0
t_noline db     'No such line.', 10, 0
t_notfound db   'Not found.', 10, 0
t_typelines db  'Type the lines; Ctrl-Z on an empty line to stop.', 10, 0
t_sure  db      'Leave without writing your changes? (Y/N) ', 0
t_lost  db      'The changes were not written.', 10, 0
t_written db    ' lines written to ', 0
t_dot   db      '.', 10, 0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Buffers: reserved space at the very end takes no room in the file.
Table   dq      ?
Cap     dq      ?
Count   dq      ?
Current dq      ?
PrefixNum dq    ?
Modified db     ?
FileName rb     LINE_MAX + 1
Cmd     rb      LINE_MAX + 1
Buf     rb      LINE_MAX + 1
SearchText rb   LINE_MAX + 1
NumBuf  rb      32
Prefix  rb      16
OutBuf  rb      OUT_SIZE
Reader  rb      RD_SIZE
