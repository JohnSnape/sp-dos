; ===========================================================================
; SP-DOS - programs\edit.asm
;
; Chapter 21: EDIT, a full-screen text editor.
;
;   EDIT file
;
; The text is kept in a "gap buffer": one block of memory holding the
; text with a gap in it, a stretch of unused bytes, right where the cursor
; is. Typing a character puts it at the start of the gap (the gap gets one
; smaller); Backspace takes one off the end of the text before the gap
; (the gap gets one bigger); Delete swallows the first character after the
; gap. Nothing else in the text moves. Moving the cursor moves the gap,
; one character across at a time. When the gap is used up, the block is
; made twice as big and the text after the gap moves to the new end.
;
;   +---------------------------+---------------+----------------------+
;   | text before the cursor    |    the gap    | text after the cursor|
;   +---------------------------+---------------+----------------------+
;   0                       GapStart        GapEnd                    Cap
;
; Lines end with a line feed (10) in memory; carriage returns are dropped
; when a file is read and put back when it's written. Tabs are turned into
; spaces (to the next multiple of 8).
;
; Keys: the arrows, Home, End, Page Up, Page Down, Backspace, Delete,
; Enter, Tab; Ctrl-S or F2 saves; F1 shows the keys; Esc leaves (asking
; first if there are changes that haven't been saved).
; ===========================================================================

include 'program.inc'

        program main

FIRST_CAP       = 16384                 ; the block's first size
TAB_WIDTH       = 8
COLS_MAX        = 240                   ; (the row buffers' size)
COLOR_TEXT      = 0x07                  ; light grey on black
COLOR_BAR       = 0x70                  ; black on light grey
CTRL_S          = 0x13
K_UP            = 0x01                  ; scan codes
K_DOWN          = 0x02
K_RIGHT         = 0x03
K_LEFT          = 0x04
K_HOME          = 0x05
K_END           = 0x06
K_DELETE        = 0x08
K_PAGE_UP       = 0x09
K_PAGE_DOWN     = 0x0A
K_F1            = 0x0B
K_F2            = 0x0C
K_ESC           = 0x17

main:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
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
        jne     .usage
        dos     DOS_PUTS, addr t_usage
        dos     DOS_PUTS, addr t_keys
        xor     eax, eax
        jmp     .out
.usage:
        dos     DOS_EPUTS, addr t_usage
        mov     eax, 2
        jmp     .out
.named:
        dos     DOS_ISCONSOLE, STDOUT   ; a full-screen editor needs the screen
        test    eax, eax
        jnz     .screen
        dos     DOS_EPUTS, addr t_noscreen
        mov     eax, 2
        jmp     .out
.screen:
        dos     DOS_SCREEN
        cmp     rax, COLS_MAX
        jbe     .cols
        mov     eax, COLS_MAX
.cols:
        mov     [Cols], rax
        dec     rdx                     ; the bottom row is the status bar
        mov     [Rows], rdx
        dos     DOS_ALLOC, FIRST_CAP
        jc      .no_memory
        mov     [Buf], rax
        mov     qword [Cap], FIRST_CAP
        mov     qword [GapStart], 0
        mov     qword [GapEnd], FIRST_CAP
        call    load_file
        xor     ecx, ecx                ; the cursor at the very start
        call    move_gap
        mov     byte [Modified], 0
        dos     DOS_COLOR, COLOR_TEXT
        dos     DOS_CLEAR
        mov     byte [Redraw], 2

; @book-begin keys
; --- One key at a time ------------------------------------------------------
.key:
        call    show                    ; bring the screen up to date
        dos     DOS_GETKEY
        movzx   ebx, ax                 ; RBX = the character
        shr     eax, 16
        mov     r13d, eax               ; R13 = the scan code
        mov     qword [Msg], 0
        test    r13d, r13d
        jnz     .special
        cmp     ebx, 13
        je      .enter
        cmp     ebx, 8
        je      .backspace
        cmp     ebx, 9
        je      .tab
        cmp     ebx, CTRL_S
        je      .save
        cmp     ebx, ' '
        jb      .done                   ; other control keys: nothing
        cmp     ebx, 0xFF
        ja      .done
        mov     ecx, ebx                ; an ordinary character
        call    insert_char
        jc      .full
        or      byte [Redraw], 1        ; (only this row changes)
        jmp     .done
.special:
        cmp     r13d, K_LEFT
        je      .left
        cmp     r13d, K_RIGHT
        je      .right
        cmp     r13d, K_UP
        je      .up
        cmp     r13d, K_DOWN
        je      .down
        cmp     r13d, K_HOME
        je      .home
        cmp     r13d, K_END
        je      .end
        cmp     r13d, K_PAGE_UP
        je      .page_up
        cmp     r13d, K_PAGE_DOWN
        je      .page_down
        cmp     r13d, K_DELETE
        je      .delete
        cmp     r13d, K_F1
        je      .help
        cmp     r13d, K_F2
        je      .save
        cmp     r13d, K_ESC
        je      .leave
        jmp     .done

.left:
        mov     rcx, [GapStart]
        test    rcx, rcx
        jz      .done
        dec     rcx
        call    move_gap
        jmp     .done
.right:
        call    text_len
        mov     rcx, [GapStart]
        cmp     rcx, rax
        jae     .done
        inc     rcx
        call    move_gap
        jmp     .done
.up:
        call    cursor_up
        jmp     .kept
.down:
        call    cursor_down
        jmp     .kept
.page_up:
        mov     r12, [Rows]
        dec     r12
.pu:
        call    cursor_up
        dec     r12
        jnz     .pu
        jmp     .kept
.page_down:
        mov     r12, [Rows]
        dec     r12
.pd:
        call    cursor_down
        dec     r12
        jnz     .pd
        jmp     .kept
.home:
        mov     rcx, [GapStart]
        call    line_start
        mov     rcx, rax
        call    move_gap
        jmp     .done
.end:
        mov     rcx, [GapStart]
        call    line_end
        mov     rcx, rax
        call    move_gap
        jmp     .done
.enter:
        mov     ecx, 10                 ; a new line: a line feed
        call    insert_char
        jc      .full
        mov     byte [Redraw], 2        ; (every row below moves)
        jmp     .done
.tab:
        mov     ecx, ' '                ; spaces to the next tab stop
        call    insert_char
        jc      .full
        call    cursor_column
        test    rax, TAB_WIDTH - 1
        jnz     .tab
        or      byte [Redraw], 1
        jmp     .done
.backspace:
        mov     rcx, [GapStart]
        test    rcx, rcx
        jz      .done
        dec     rcx
        call    char_at
        mov     r12d, eax               ; (a line feed joins two lines)
        dec     qword [GapStart]        ; the gap takes one more character
        jmp     .deleted
.delete:
        call    text_len
        mov     rcx, [GapStart]
        cmp     rcx, rax
        jae     .done
        call    char_at
        mov     r12d, eax
        inc     qword [GapEnd]          ; the gap swallows the next one
.deleted:
        mov     byte [Modified], 1
        or      byte [Redraw], 1
        cmp     r12d, 10
        jne     .done
        mov     byte [Redraw], 2
        jmp     .done
.save:
        call    save_file
        jmp     .kept
.help:
        call    show_help
        jmp     .kept
.full:
        lea     rax, [t_full]
        mov     [Msg], rax
        jmp     .done
.leave:
        cmp     byte [Modified], 0
        je      .bye
        lea     rax, [t_ask]            ; changes not saved: ask
        mov     [Msg], rax
        call    draw_status
        dos     DOS_GETKEY
        mov     qword [Msg], 0
        or      al, 0x20
        cmp     al, 'n'
        je      .bye
        cmp     al, 'y'
        jne     .kept                   ; anything else: back to the text
        call    save_file
        jc      .kept                   ; (it couldn't be saved: stay)
        jmp     .bye

.done:
        ; The column Up and Down aim for: where the cursor is now (but not
        ; after Up and Down themselves, so a short line in between doesn't
        ; pull the cursor to the left for good).
        call    cursor_column
        mov     [Goal], rax
.kept:
        jmp     .key
; @book-end

.bye:
        dos     DOS_COLOR, COLOR_TEXT
        dos     DOS_CLEAR
        xor     eax, eax
        jmp     .out
.no_memory:
        mov     ecx, ERR_NO_MEMORY
        xor     edx, edx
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

; @book-begin gap
; ---------------------------------------------------------------------------
; text_len: RAX = how many characters of text there are (the gap left out).
; ---------------------------------------------------------------------------
text_len:
        mov     rax, [Cap]
        sub     rax, [GapEnd]
        add     rax, [GapStart]
        ret

; ---------------------------------------------------------------------------
; char_at: RCX = a position in the text (0 = the first character).
; Returns EAX = the character there. Positions from GapStart on are found
; after the gap. (Changes only RAX.)
; ---------------------------------------------------------------------------
char_at:
        mov     rax, rcx
        cmp     rax, [GapStart]
        jb      .before
        add     rax, [GapEnd]           ; skip over the gap
        sub     rax, [GapStart]
.before:
        add     rax, [Buf]
        movzx   eax, byte [rax]
        ret

; ---------------------------------------------------------------------------
; move_gap: RCX = a position. Move the gap (and so the cursor) there, one
; character across the gap at a time.
; ---------------------------------------------------------------------------
move_gap:
        mov     rax, [Buf]
.left:
        cmp     rcx, [GapStart]         ; to the left: the character just
        jae     .right                  ; before the gap moves to its end
        dec     qword [GapStart]
        dec     qword [GapEnd]
        mov     rdx, [GapStart]
        mov     r8b, [rax + rdx]
        mov     rdx, [GapEnd]
        mov     [rax + rdx], r8b
        jmp     .left
.right:
        cmp     rcx, [GapStart]         ; to the right: the character just
        jbe     .done                   ; after the gap moves to its start
        mov     rdx, [GapEnd]
        mov     r8b, [rax + rdx]
        mov     rdx, [GapStart]
        mov     [rax + rdx], r8b
        inc     qword [GapStart]
        inc     qword [GapEnd]
        jmp     .right
.done:
        ret

; ---------------------------------------------------------------------------
; insert_char: CL = a character. Put it in at the cursor: at the start of
; the gap. Carry set if there's no room and no more memory.
; ---------------------------------------------------------------------------
insert_char:
        push    rbx
        sub     rsp, 32
        mov     ebx, ecx
        mov     rax, [GapStart]
        cmp     rax, [GapEnd]
        jb      .room
        call    grow                    ; the gap is used up
        jc      .out
.room:
        mov     rax, [Buf]
        mov     rdx, [GapStart]
        mov     [rax + rdx], bl
        inc     qword [GapStart]
        mov     byte [Modified], 1
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; grow: make the block twice as big. DOS_RESIZE copies the old contents;
; then the text after the gap moves to the new end, so the gap is bigger.
; ---------------------------------------------------------------------------
grow:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, [Cap]              ; RBX = the old size
        lea     rsi, [rbx * 2]          ; RSI = the new size
        dos     DOS_RESIZE, [Buf], rsi
        jc      .out
        mov     [Buf], rax
        mov     rcx, rbx                ; from the old end...
        mov     rdx, rsi                ; ...to the new end, backwards
.move:
        cmp     rcx, [GapEnd]
        jbe     .moved
        dec     rcx
        dec     rdx
        mov     r8b, [rax + rcx]
        mov     [rax + rdx], r8b
        jmp     .move
.moved:
        mov     [GapEnd], rdx
        mov     [Cap], rsi
        clc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; line_start: RCX = a position. Returns RAX = the start of its line.
; line_end:   RCX = a position. Returns RAX = the end of its line (its line
;             feed, or the end of the text).
; ---------------------------------------------------------------------------
line_start:
        mov     rdx, rcx
.back:
        test    rdx, rdx
        jz      .done
        lea     rcx, [rdx - 1]
        call    char_at
        cmp     al, 10
        je      .done
        dec     rdx
        jmp     .back
.done:
        mov     rax, rdx
        ret

line_end:
        mov     rdx, rcx
        call    text_len
        mov     r8, rax                 ; R8 = the end of the text
.next:
        cmp     rdx, r8
        jae     .done
        mov     rcx, rdx
        call    char_at
        cmp     al, 10
        je      .done
        inc     rdx
        jmp     .next
.done:
        mov     rax, rdx
        ret

; cursor_column: RAX = how far the cursor is along its line.
cursor_column:
        mov     rcx, [GapStart]
        call    line_start
        mov     rdx, [GapStart]
        sub     rdx, rax
        mov     rax, rdx
        ret

; @book-begin updown
; ---------------------------------------------------------------------------
; cursor_up / cursor_down: move to the line above or below, at column Goal
; (or that line's end, if it's shorter).
; ---------------------------------------------------------------------------
cursor_up:
        mov     rcx, [GapStart]
        call    line_start
        test    rax, rax
        jz      .out                    ; already on the first line
        mov     r9, rax                 ; R9 = this line's start
        lea     rcx, [r9 - 1]
        call    line_start
        mov     r10, rax                ; R10 = the line above's start
        lea     rdx, [r9 - 1]
        sub     rdx, r10                ; RDX = its length
        mov     rax, [Goal]
        cmp     rax, rdx
        jbe     .move
        mov     rax, rdx
.move:
        lea     rcx, [r10 + rax]
        call    move_gap
.out:
        ret

cursor_down:
        mov     rcx, [GapStart]
        call    line_end
        mov     r9, rax                 ; R9 = this line's end
        call    text_len
        cmp     r9, rax
        jae     .out                    ; already on the last line
        lea     r10, [r9 + 1]           ; R10 = the line below's start
        mov     rcx, r10
        call    line_end
        sub     rax, r10                ; RAX = its length
        mov     rdx, rax
        mov     rax, [Goal]
        cmp     rax, rdx
        jbe     .move
        mov     rax, rdx
.move:
        lea     rcx, [r10 + rax]
        call    move_gap
.out:
        ret
; @book-end

; @book-begin show
; ---------------------------------------------------------------------------
; show: bring the screen up to date. First make sure the cursor's line is
; on the screen (scrolling the text up or down if not) and its column too
; (scrolling sideways); then redraw what needs it, the status bar, and put
; the cursor where it belongs.
; ---------------------------------------------------------------------------
show:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rcx, [GapStart]
        call    line_start
        mov     rsi, rax                ; RSI = the cursor line's start
        cmp     rsi, [Top]
        jae     .rows
        mov     [Top], rsi              ; above the top row: it becomes the top
        mov     byte [Redraw], 2
.rows:
        xor     ebx, ebx                ; RBX = which row it's on
        mov     rdi, [Top]
.count:
        cmp     rdi, rsi
        jae     .counted
        mov     rcx, rdi
        call    line_end
        lea     rdi, [rax + 1]
        inc     rbx
        jmp     .count
.counted:
        cmp     rbx, [Rows]
        jb      .row_ok
        mov     rcx, [Top]              ; below the bottom row: scroll the
        call    line_end                ; text up one line and count again
        inc     rax
        mov     [Top], rax
        mov     byte [Redraw], 2
        jmp     .rows
.row_ok:
        mov     [CurRow], rbx
        mov     rax, [GapStart]         ; the column, and sideways scrolling
        sub     rax, rsi
        mov     [CurCol], rax
        cmp     rax, [LeftCol]
        jae     .not_left
        mov     [LeftCol], rax
        mov     byte [Redraw], 2
        jmp     .draw
.not_left:
        mov     rdx, [Cols]
        sub     rdx, 2                  ; the last column shown
        mov     rcx, rax
        sub     rcx, [LeftCol]
        cmp     rcx, rdx
        jbe     .draw
        sub     rax, rdx
        mov     [LeftCol], rax
        mov     byte [Redraw], 2
.draw:
        cmp     byte [Redraw], 2        ; (2 or more: everything)
        jae     .all
        cmp     byte [Redraw], 1
        jne     .status
        mov     rcx, [CurRow]           ; just the cursor's row
        mov     rdx, rsi
        call    draw_row
        jmp     .status
.all:
        xor     ebx, ebx                ; every row, from Top down
        mov     rdi, [Top]
.each_row:
        cmp     rbx, [Rows]
        jae     .status
        mov     rcx, rbx
        mov     rdx, rdi
        call    draw_row
        mov     rdi, rax
        inc     rbx
        jmp     .each_row
.status:
        mov     byte [Redraw], 0
        call    draw_status
        mov     rax, [CurCol]
        sub     rax, [LeftCol]
        dos     DOS_GOTO, rax, [CurRow]
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; draw_row: RCX = a screen row, RDX = where its line starts in the text
; (past the end of the text: an empty row). Draws the part of the line
; from LeftCol on, as wide as the screen less one column (writing the very
; last column could make the firmware scroll the screen), padded with
; spaces. Returns RAX = where the next line starts.
; ---------------------------------------------------------------------------
draw_row:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     r12, rcx                ; R12 = the row
        mov     rsi, rdx                ; RSI = where we are in the text
        lea     rdi, [RowBuf]
        xor     ebx, ebx                ; RBX = characters in RowBuf
        call    text_len
        mov     r13, rax                ; R13 = the end of the text
        mov     [NextPos], rsi
        cmp     rsi, r13
        ja      .pad                    ; past the end: an empty row
        mov     r9, [LeftCol]           ; skip what's off to the left
.skip:
        test    r9, r9
        jz      .copy
        cmp     rsi, r13
        jae     .copy
        mov     rcx, rsi
        call    char_at
        cmp     al, 10
        je      .copy
        inc     rsi
        dec     r9
        jmp     .skip
.copy:
        mov     r10, [Cols]
        dec     r10                     ; R10 = how many fit
.char:
        cmp     rsi, r13
        jae     .line_done
        mov     rcx, rsi
        call    char_at
        cmp     al, 10
        je      .line_done
        cmp     rbx, r10
        jae     .off_right              ; (the rest is off to the right)
        cmp     al, ' '
        jae     .visible
        mov     al, '.'                 ; (a control character)
.visible:
        mov     [rdi + rbx], al
        inc     rbx
.off_right:
        inc     rsi
        jmp     .char
.line_done:
        lea     rax, [rsi + 1]          ; the next line starts after the
        mov     [NextPos], rax          ; line feed (or past the end)
.pad:
        mov     r10, [Cols]
        dec     r10
.space:
        cmp     rbx, r10
        jae     .padded
        mov     byte [rdi + rbx], ' '
        inc     rbx
        jmp     .space
.padded:
        mov     byte [rdi + rbx], 0
        dos     DOS_GOTO, 0, r12
        dos     DOS_PUTS, addr RowBuf
        mov     rax, [NextPos]
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; draw_status: the bottom row, in reverse colours: the file's name (with *
; if it has changed), the line and column, then a message or the keys.
; ---------------------------------------------------------------------------
draw_status:
        push    rbx
        sub     rsp, 32
        mov     qword [StatusLen], 0
        lea     rcx, [t_space]
        call    sb_add
        lea     rcx, [FileName]
        call    sb_add
        cmp     byte [Modified], 0
        je      .name_done
        lea     rcx, [t_star]
        call    sb_add
.name_done:
        lea     rcx, [t_line]
        call    sb_add
        mov     rcx, [Buf]              ; the line number: line feeds before
        xor     edx, edx                ; the cursor, plus 1
        mov     ebx, 1
.count:
        cmp     rdx, [GapStart]
        jae     .counted
        cmp     byte [rcx + rdx], 10
        jne     .not_lf
        inc     rbx
.not_lf:
        inc     rdx
        jmp     .count
.counted:
        mov     rcx, rbx
        call    sb_num
        lea     rcx, [t_col]
        call    sb_add
        mov     rcx, [CurCol]
        inc     rcx
        call    sb_num
        lea     rcx, [t_gap]
        call    sb_add
        mov     rcx, [Msg]
        test    rcx, rcx
        jnz     .message
        lea     rcx, [t_hints]
.message:
        call    sb_add
        mov     rdx, [StatusLen]        ; pad it out
        mov     r8, [Cols]
        dec     r8
        lea     rcx, [StatusBuf]
.pad:
        cmp     rdx, r8
        jae     .padded
        mov     byte [rcx + rdx], ' '
        inc     rdx
        jmp     .pad
.padded:
        mov     byte [rcx + rdx], 0
        dos     DOS_GOTO, 0, [Rows]
        dos     DOS_COLOR, COLOR_BAR
        dos     DOS_PUTS, addr StatusBuf
        dos     DOS_COLOR, COLOR_TEXT
        add     rsp, 32
        pop     rbx
        ret

; sb_add: RCX = a string. Add it to StatusBuf (as much as fits).
sb_add:
        mov     rdx, [StatusLen]
        mov     r8, [Cols]
        dec     r8
        lea     r9, [StatusBuf]
.next:
        mov     al, [rcx]
        test    al, al
        jz      .done
        cmp     rdx, r8
        jae     .done
        mov     [r9 + rdx], al
        inc     rdx
        inc     rcx
        jmp     .next
.done:
        mov     [StatusLen], rdx
        ret

; sb_num: RCX = a number. Add it to StatusBuf.
sb_num:
        sub     rsp, 40
        lea     rdx, [NumBuf]
        xor     r8d, r8d
        call    num_to_dec
        lea     rcx, [NumBuf]
        call    sb_add
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; show_help: a screen of keys; any key goes back to the text.
; ---------------------------------------------------------------------------
show_help:
        sub     rsp, 40
        dos     DOS_CLEAR
        dos     DOS_PUTS, addr t_keys
        dos     DOS_PUTS, addr t_back
        dos     DOS_GETKEY
        dos     DOS_CLEAR
        mov     byte [Redraw], 2
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; load_file: read FileName into the gap buffer, a character at a time
; through insert_char: carriage returns are dropped and tabs become
; spaces. A file that isn't there is a new file. Ends the program if the
; file can't be read.
; ---------------------------------------------------------------------------
load_file:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        dos     DOS_OPEN, addr FileName, OPEN_READ
        jnc     .opened
        cmp     eax, ERR_NOT_FOUND
        jne     .error
        lea     rax, [t_new]
        mov     [Msg], rax
        jmp     .out
.opened:
        mov     r12, rax                ; R12 = the file
        xor     edi, edi                ; RDI = the column (for tabs)
.read:
        dos     DOS_READ, r12, addr ReadBuf, READ_SIZE
        jc      .error
        test    rax, rax
        jz      .loaded
        mov     rbx, rax                ; RBX = bytes read
        xor     esi, esi                ; RSI = which one
.byte:
        cmp     rsi, rbx
        jae     .read
        lea     rax, [ReadBuf]
        movzx   ecx, byte [rax + rsi]
        inc     rsi
        cmp     cl, 13
        je      .byte
        cmp     cl, 9
        je      .tab
        inc     rdi
        cmp     cl, 10
        jne     .put
        xor     edi, edi
.put:
        call    insert_char
        jc      .no_memory
        jmp     .byte
.tab:
        mov     ecx, ' '
        call    insert_char
        jc      .no_memory
        inc     rdi
        test    rdi, TAB_WIDTH - 1
        jnz     .tab
        jmp     .byte
.loaded:
        dos     DOS_CLOSE, r12
        jmp     .out
.no_memory:
        mov     eax, ERR_NO_MEMORY
.error:
        mov     ecx, eax
        lea     rdx, [FileName]
        call    show_error
        dos     DOS_EXIT, 2
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; save_file: write the text to FileName, each line feed as carriage return
; + line feed, through a 4 KB buffer. Sets the message; carry set if it
; couldn't be written.
; ---------------------------------------------------------------------------
save_file:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        dos     DOS_CREATE, addr FileName
        jc      .error
        mov     r12, rax                ; R12 = the file
        call    text_len
        mov     rsi, rax                ; RSI = characters to write
        xor     ebx, ebx                ; RBX = position
        xor     edi, edi                ; RDI = bytes in WriteBuf
.next:
        cmp     rbx, rsi
        jae     .flush
        cmp     rdi, WRITE_SIZE - 2
        jb      .room
        call    .write_out
        jc      .write_error
.room:
        mov     rcx, rbx
        call    char_at
        lea     rcx, [WriteBuf]
        cmp     al, 10
        jne     .store
        mov     byte [rcx + rdi], 13
        inc     rdi
.store:
        mov     [rcx + rdi], al
        inc     rdi
        inc     rbx
        jmp     .next
.flush:
        test    rsi, rsi                ; a text that doesn't end with a
        jz      .last                   ; line feed gets one, so its last
        lea     rcx, [rsi - 1]          ; line is a whole line
        call    char_at
        cmp     al, 10
        je      .last
        lea     rcx, [WriteBuf]
        mov     word [rcx + rdi], 0x0A0D
        add     rdi, 2
.last:
        call    .write_out
        jc      .write_error
        dos     DOS_CLOSE, r12
        mov     byte [Modified], 0
        lea     rax, [t_saved]
        mov     [Msg], rax
        clc
        jmp     .out
.write_error:
        mov     rbx, rax
        dos     DOS_CLOSE, r12
        mov     rax, rbx
.error:
        dos     DOS_ERRMSG, rax         ; the message says why
        mov     [Msg], rax
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; .write_out: write WriteBuf's RDI bytes, and empty it.
.write_out:
        sub     rsp, 40
        test    rdi, rdi
        jz      .written
        dos     DOS_WRITE, r12, addr WriteBuf, rdi
        jc      .write_done
        xor     edi, edi
.written:
        clc
.write_done:
        lea     rsp, [rsp + 40]
        ret

READ_SIZE       = 4096
WRITE_SIZE      = 4096

t_usage db      'EDIT file', 10, 0
t_keys  db      'EDIT keys:', 10
        db      '  Arrows, Home, End     move the cursor', 10
        db      '  Page Up, Page Down    a screenful up or down', 10
        db      '  Backspace, Delete     delete before or at the cursor', 10
        db      '  Enter, Tab            a new line; spaces to the next tab stop', 10
        db      '  Ctrl-S or F2          save the file', 10
        db      '  F1                    these keys', 10
        db      '  Esc                   leave (asks first if there are changes)', 10, 0
t_back  db      10, 'Press a key to go back to the text.', 0
t_noscreen db   'EDIT needs the screen: its output can''t be redirected.', 10, 0
t_space db      ' ', 0
t_star  db      '*', 0
t_line  db      '   Line ', 0
t_col   db      ', Col ', 0
t_gap   db      '    ', 0
t_hints db      'F1 Keys  Ctrl-S Save  Esc Leave', 0
t_new   db      'New file', 0
t_saved db      'Saved', 0
t_full  db      'Not enough memory for more text', 0
t_ask   db      'Save the changes? (Y/N, any other key: back)', 0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Buffers and variables: reserved at the very end, so they take no room in
; the file (the loader clears them).
Buf       dq    ?               ; the gap buffer
Cap       dq    ?               ; its size
GapStart  dq    ?               ; the gap: from here (the cursor)...
GapEnd    dq    ?               ; ...to just before here
Top       dq    ?               ; where the top row's line starts
LeftCol   dq    ?               ; the first column shown
Goal      dq    ?               ; the column Up and Down aim for
CurRow    dq    ?               ; the cursor on the screen
CurCol    dq    ?
Cols      dq    ?
Rows      dq    ?               ; rows of text (the screen less one)
Msg       dq    ?               ; a message for the status bar, or 0
NextPos   dq    ?
StatusLen dq    ?
Modified  db    ?
Redraw    db    ?               ; 0 nothing, 1 the cursor's row, 2 all
FileName  rb    LINE_MAX + 1
RowBuf    rb    COLS_MAX + 8
StatusBuf rb    COLS_MAX + 8
NumBuf    rb    32
ReadBuf   rb    READ_SIZE
WriteBuf  rb    WRITE_SIZE
