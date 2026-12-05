; ===========================================================================
; SP-DOS - programs\spwrite\screen.asm
;
; SPWRITE: drawing the screen.
;
; Printing through the firmware is slow on some PCs, so nothing is drawn
; straight away. Each routine puts what the screen should look like into
; NewCells, a character and a color for every place; screen_show compares that
; with OldCells, what the screen does look like, and prints only what's
; different.
;
;   screen_clear    an empty screen
;   screen_put      one character
;   screen_show     bring the real screen up to date
;   draw_text       the editor's screen
;   draw_bar        the status bar
;   view            the formatted view, with its keys
; ===========================================================================

COLS_MAX        = 240
ROWS_MAX        = 100
COLOR_BAR       = 0x70                  ; black on light grey
MARGIN_WIDTH    = 20                    ; 5 for the number, 13 for the style
LABEL_WIDTH     = 13

; The editor's colors.
EC_TEXT         = 0x07
EC_HEADING      = 0x0F                  ; white
EC_LISTING      = 0x0A                  ; light green
EC_COMMENT      = 0x08                  ; dark grey
EC_COMMAND      = 0x0B                  ; light cyan
EC_MARKER       = 0x03                  ; cyan
EC_NOTE         = 0x02                  ; green
EC_NUMBER       = 0x08
EC_LABEL        = 0x06                  ; brown
EC_WRONG        = 0x0C                  ; light red

; screen_forget: the real screen can't be trusted: draw all of it next time.
screen_forget:
        push    rdi
        lea     rdi, [OldCells]
        mov     eax, 0xFFFF
        mov     ecx, COLS_MAX * ROWS_MAX
        rep     stosw
        pop     rdi
        ret

screen_clear:
        push    rdi
        lea     rdi, [NewCells]
        mov     eax, ' ' + EC_TEXT * 256
        mov     ecx, COLS_MAX * ROWS_MAX
        rep     stosw
        pop     rdi
        ret

; screen_put: RCX = column, RDX = row, R8 = a character and its color. The
; last column is never used: printing there can make the firmware scroll.
; (Changes only RAX and R9.)
screen_put:
        mov     rax, [Cols]
        dec     rax
        cmp     rcx, rax
        jae     .out
        imul    rax, rdx, COLS_MAX
        add     rax, rcx
        lea     r9, [NewCells]
        mov     [r9 + rax*2], r8w
.out:
        ret

; screen_text: RCX = column, RDX = row, R8 = a string, R9 = a color, R10 = the
; most characters to show. Returns RCX = the column after it.
screen_text:
        keep    rbx, rsi, rdi
        mov     rsi, r8
        mov     rdi, r10
        mov     ebx, r9d
        shl     ebx, 8
.next:
        test    rdi, rdi
        jz      .out
        mov     al, [rsi]
        test    al, al
        jz      .out
        push    rdx
        call    plain_char
        pop     rdx
        movzx   r8d, al
        or      r8d, ebx
        call    screen_put
        inc     rcx
        inc     rsi
        dec     rdi
        jmp     .next
.out:
        give    rbx, rsi, rdi
        ret

; ---------------------------------------------------------------------------
; screen_show: print whatever is different. In each row that's from the first
; change to the last one; the status bar is always printed whole.
; ---------------------------------------------------------------------------
screen_show:
        keep    rbx, rsi, rdi, r12, r13, r14, r15
        xor     r12d, r12d              ; R12 = the row
.row:
        cmp     r12, [Rows]
        ja      .done
        imul    rax, r12, COLS_MAX * 2
        lea     rsi, [NewCells]
        add     rsi, rax                ; RSI = as it should be
        lea     rdi, [OldCells]
        add     rdi, rax                ; RDI = as it is
        mov     r14, [Cols]
        dec     r14                     ; R14 = after the last change
        xor     r13d, r13d              ; R13 = the first
.first:
        cmp     r13, r14
        jae     .next
        mov     ax, [rsi + r13*2]
        cmp     ax, [rdi + r13*2]
        jne     .last
        inc     r13
        jmp     .first
.last:
        cmp     r12, [Rows]
        jne     .last_look
        xor     r13d, r13d
        jmp     .changed
.last_look:
        mov     ax, [rsi + r14*2 - 2]
        cmp     ax, [rdi + r14*2 - 2]
        jne     .changed
        dec     r14
        jmp     .last_look
.changed:
        dos     DOS_GOTO, r13, r12
.piece:                                 ; as much as has one color at a time
        cmp     r13, r14
        jae     .next
        mov     bl, [rsi + r13*2 + 1]
        lea     r15, [RowBuf]
.cell:
        mov     ax, [rsi + r13*2]
        cmp     ah, bl
        jne     .print
        mov     [rdi + r13*2], ax
        mov     [r15], al
        inc     r15
        inc     r13
        cmp     r13, r14
        jb      .cell
.print:
        mov     byte [r15], 0
        movzx   ecx, bl
        dos     DOS_COLOR, rcx
        dos     DOS_PUTS, addr RowBuf
        jmp     .piece
.next:
        inc     r12
        jmp     .row
.done:
        dos     DOS_COLOR, EC_TEXT
        give    rbx, rsi, rdi, r12, r13, r14, r15
        ret

; ---------------------------------------------------------------------------
; The status bar. bar_start begins it, bar_add adds a string (RCX), bar_num a
; number (RCX), and draw_bar puts it in the bottom row.
; ---------------------------------------------------------------------------
bar_start:
        mov     qword [StatusLen], 0
        ret
bar_add:
        keep    rbx, rsi
        mov     rsi, rcx
.next:
        mov     al, [rsi]
        test    al, al
        jz      .out
        call    plain_char
        movzx   r8d, al
        or      r8d, COLOR_BAR * 256
        mov     rcx, [StatusLen]
        mov     rdx, [Rows]
        call    screen_put
        inc     qword [StatusLen]
        inc     rsi
        jmp     .next
.out:
        give    rbx, rsi
        ret
bar_num:
        sub     rsp, 40
        lea     rdx, [NumBuf]
        xor     r8d, r8d
        call    num_to_dec
        lea     rcx, [NumBuf]
        call    bar_add
        add     rsp, 40
        ret
bar_end:                                ; fill the rest of it
        mov     rcx, [StatusLen]
.next:
        cmp     rcx, [Cols]
        jae     .out
        mov     rdx, [Rows]
        mov     r8d, ' ' + COLOR_BAR * 256
        call    screen_put
        inc     rcx
        jmp     .next
.out:
        ret

; draw_bar: the editor's: the file's name (with * if it has changed), where
; the cursor is, and then a message, or what's wrong with this line, or the
; keys.
draw_bar:
        keep    rbx
        call    bar_start
        lea     rcx, [t_space]
        call    bar_add
        lea     rcx, [FileName]
        call    name_part
        mov     rcx, rax
        call    bar_add
        cmp     byte [Modified], 0
        je      .named
        lea     rcx, [t_star]
        call    bar_add
.named:
        cmp     byte [DocBad], 0
        jne     .message
        lea     rcx, [t_bar_line]
        call    bar_add
        mov     rcx, [Cur]
        call    line_number
        mov     rbx, rax
        lea     rcx, [rax + 1]
        call    bar_num
        shl     rbx, 5
        add     rbx, [Lines + VEC.Ptr]  ; RBX = the line's record
        lea     rcx, [t_bar_gap]
        call    bar_add
        mov     rcx, [Msg]
        test    rcx, rcx
        jnz     .add
        mov     rcx, [rbx + LI.Error]
        test    rcx, rcx
        jz      .keys
        push    rcx
        push    rcx
        lea     rcx, [t_bar_wrong]
        call    bar_add
        pop     rcx
        pop     rcx
        jmp     .add
.keys:
        lea     rcx, [t_bar_keys]
        jmp     .add
.message:
        lea     rcx, [t_bar_gap]
        call    bar_add
        mov     rcx, [Msg]
        test    rcx, rcx
        jnz     .add
        lea     rcx, [t_no_room]
.add:
        call    bar_add
        call    bar_end
        give    rbx
        ret

; ---------------------------------------------------------------------------
; Rows. A paragraph takes as many rows as it needs, cut at spaces.
;
; row_end: RCX = where a row starts. Returns RAX = where its text ends, RDX =
; where the next row starts, or -1 if there isn't one.
; ---------------------------------------------------------------------------
row_end:
        push    rdi
        push    rsi
        mov     rdi, [Buf]
        mov     r8, [Cols]
        dec     r8
        sub     r8, [Margin]            ; R8 = how many characters fit
        lea     r9, [rcx + r8]          ; R9 = after the last that fits
        mov     rsi, [Len]
        mov     rax, rcx
.next:
        cmp     rax, rsi
        jae     .text_end
        cmp     byte [rdi + rax], 10
        je      .line_end
        cmp     rax, r9
        jae     .full
        inc     rax
        jmp     .next
.full:
        mov     rdx, r9                 ; go back to a space
.back:
        cmp     rdx, rcx
        je      .hard
        cmp     byte [rdi + rdx - 1], ' '
        je      .cut
        dec     rdx
        jmp     .back
.hard:
        mov     rdx, r9                 ; one long word
.cut:
        mov     rax, rdx
        jmp     .out
.line_end:
        lea     rdx, [rax + 1]
        jmp     .out
.text_end:
        mov     rdx, -1
.out:
        pop     rsi
        pop     rdi
        ret

; row_of: RCX = a position. Returns RAX = where the row it's on starts.
row_of:
        keep    rbx, rsi
        mov     rbx, rcx
        call    line_start
        mov     rsi, rax
.next:
        mov     rcx, rsi
        call    row_end
        cmp     rdx, -1
        je      .here
        cmp     rbx, rdx
        jb      .here
        mov     rsi, rdx
        jmp     .next
.here:
        mov     rax, rsi
        give    rbx, rsi
        ret

; row_before: RCX = where a row starts. Returns RAX = where the one before it
; starts; carry set if it's the first.
row_before:
        test    rcx, rcx
        jz      .first
        sub     rsp, 40
        dec     rcx                     ; the last character before it is on it
        call    row_of
        add     rsp, 40
        clc
        ret
.first:
        xor     eax, eax
        stc
        ret

; line_start: RCX = a position. Returns RAX = where its paragraph starts.
; line_stop: the same for its end.
line_start:
        mov     rax, rcx
        mov     rdx, [Buf]
.back:
        test    rax, rax
        jz      .done
        cmp     byte [rdx + rax - 1], 10
        je      .done
        dec     rax
        jmp     .back
.done:
        ret
line_stop:
        mov     rax, rcx
        mov     rdx, [Buf]
.next:
        cmp     rax, [Len]
        jae     .done
        cmp     byte [rdx + rax], 10
        je      .done
        inc     rax
        jmp     .next
.done:
        ret

; line_number: RCX = a position. Returns RAX = its paragraph's number, from 0.
; (Lines is in order, so each look halves what's left to search.)
line_number:
        xor     eax, eax                ; it's at RAX or after...
        mov     rdx, [LineCount]        ; ...and before RDX
        mov     r8, [Lines + VEC.Ptr]
.next:
        lea     r9, [rax + 1]
        cmp     r9, rdx
        jae     .done
        lea     r9, [rax + rdx]
        shr     r9, 1
        mov     r10, r9
        shl     r10, 5
        cmp     [r8 + r10 + LI.Start], rcx
        ja      .before
        mov     rax, r9
        jmp     .next
.before:
        mov     rdx, r9
        jmp     .next
.done:
        ret

; ---------------------------------------------------------------------------
; draw_text: the editor's whole screen. Scrolls first, if the cursor has gone
; off it. Leaves the cursor in its place.
; ---------------------------------------------------------------------------
draw_text:
        keep    rbx, rsi, rdi, r12, r13, r14, r15
        cmp     byte [Changed], 0
        je      .parsed
        mov     byte [Changed], 0
        call    parse
.parsed:
        mov     qword [Margin], 0
        cmp     byte [BigMargin], 0
        jne     .margin_done
        cmp     byte [DocBad], 0
        jne     .margin_done
        mov     qword [Margin], MARGIN_WIDTH
.margin_done:
        mov     rcx, [Top]              ; the top row may start somewhere else
        cmp     rcx, [Len]              ; after a change
        jbe     .top_in
        mov     rcx, [Len]
.top_in:
        call    row_of
        mov     [Top], rax
        mov     rcx, [Cur]
        call    row_of
        mov     rsi, rax                ; RSI = the cursor's row
        cmp     rsi, [Top]
        jae     .count
        mov     [Top], rsi              ; above the top: it becomes the top
.count:
        xor     ebx, ebx                ; RBX = which row of the screen it's on
        mov     rdi, [Top]
.count_next:
        cmp     rdi, rsi
        je      .on_screen
        inc     rbx
        cmp     rbx, [Rows]
        jae     .below
        mov     rcx, rdi
        call    row_end
        mov     rdi, rdx
        jmp     .count_next
.below:
        mov     [Top], rsi              ; below the bottom: it becomes the
        mov     rbx, [Rows]             ; bottom row
        dec     rbx
.up:
        mov     rcx, [Top]
        call    row_before
        jc      .count
        mov     [Top], rax
        dec     rbx
        jnz     .up
        jmp     .count
.on_screen:
        mov     [CurRow], rbx
        mov     rax, [Cur]
        sub     rax, rsi
        add     rax, [Margin]
        mov     [CurCol], rax

        call    screen_clear
        xor     r12d, r12d              ; R12 = the row
        mov     rsi, [Top]              ; RSI = where it starts
.row:
        cmp     r12, [Rows]
        jae     .rows_done
        xor     r15d, r15d
        mov     bl, EC_TEXT             ; BL = this paragraph's color
        cmp     byte [DocBad], 0
        jne     .text
        mov     rcx, rsi
        call    line_number
        mov     r13, rax
        shl     rax, 5
        add     rax, [Lines + VEC.Ptr]
        mov     r15, rax                ; R15 = the line's record
        test    byte [r15 + LI.Flags], LF_HEADING
        jz      .not_heading
        mov     bl, EC_HEADING
.not_heading:
        cmp     byte [r15 + LI.Kind], LK_CODE
        jne     .not_listing
        mov     bl, EC_LISTING
.not_listing:
        cmp     byte [r15 + LI.Kind], LK_COMMENT
        jne     .not_comment
        mov     bl, EC_COMMENT
.not_comment:
        cmp     qword [Margin], 0
        je      .text
        cmp     rsi, [r15 + LI.Start]
        jne     .text                   ; (only on a paragraph's first row)
        mov     rcx, r13
        call    draw_margin
.text:
        mov     rcx, rsi
        call    row_end
        mov     rdi, rax                ; RDI = where its text ends
        mov     r14, rdx                ; R14 = the next row
        mov     r13, [Margin]
.char:
        cmp     rsi, rdi
        jae     .row_done
        mov     r11b, bl
        test    r15, r15
        jz      .colored
        mov     rax, [Attr + VEC.Ptr]
        movzx   eax, byte [rax + rsi]
        test    eax, eax
        jz      .colored
        lea     rdx, [.colors]
        mov     r11b, [rdx + rax]
.colored:
        mov     rax, [Buf]
        mov     al, [rax + rsi]
        cmp     al, 9
        jne     .not_tab
        mov     al, 0xBB                ; a tab shows as a double arrow
        mov     r11b, EC_COMMENT
.not_tab:
        call    plain_char
        mov     edx, r11d
        mov     ah, dl
        movzx   r8d, ax
        mov     rcx, r13
        mov     rdx, r12
        call    screen_put
        inc     r13
        inc     rsi
        jmp     .char
.row_done:
        inc     r12
        mov     rsi, r14
        cmp     rsi, -1
        jne     .row
.rows_done:
        call    draw_bar
        call    screen_show
        dos     DOS_GOTO, [CurCol], [CurRow]
        give    rbx, rsi, rdi, r12, r13, r14, r15
        ret
.colors db      0, EC_COMMAND, EC_MARKER, EC_NOTE, EC_LISTING

; draw_margin: RCX = a paragraph's number, from 0; draw_text's R12 = the row
; and R15 = its record.
draw_margin:
        keep    rbx, rsi, rdi, r13
        inc     rcx
        lea     rdx, [NumBuf]
        xor     r8d, r8d
        call    num_to_dec
        mov     ecx, 5                  ; the number, at the right of 5 columns
        sub     rcx, rax
        jns     .number
        xor     ecx, ecx
.number:
        mov     rdx, r12
        lea     r8, [NumBuf]
        mov     r9d, EC_NUMBER
        mov     r10d, 5
        call    screen_text
        mov     bl, EC_LABEL
        cmp     qword [r15 + LI.Error], 0
        je      .label
        mov     bl, EC_WRONG            ; a problem: red, with a !
        mov     ecx, 5
        mov     rdx, r12
        mov     r8d, '!' + EC_WRONG * 256
        call    screen_put
.label:
        mov     rcx, 6
        mov     rdi, LABEL_WIDTH        ; RDI = how much room there is
        test    byte [r15 + LI.Flags], LF_ANCHOR
        jz      .prefix
        lea     r8, [t_at]
        call    .part
.prefix:
        lea     r8, [t_begin]
        cmp     byte [r15 + LI.Prefix], LP_BEGIN
        je      .prefixed
        lea     r8, [t_ends]
        cmp     byte [r15 + LI.Prefix], LP_END
        jne     .style
.prefixed:
        call    .part
.style:
        mov     r8, [r15 + LI.Label]
        test    r8, r8
        jz      .out
        call    .part
        test    byte [r15 + LI.Flags], LF_NEXT
        jz      .out
        lea     r8, [t_down]
        call    .part
.out:
        give    rbx, rsi, rdi, r13
        ret
.part:                                  ; R8 = some text, RCX = the column
        sub     rsp, 40
        mov     rdx, r12
        movzx   r9d, bl
        mov     r10, rdi
        mov     rsi, rcx
        call    screen_text
        mov     rax, rcx
        sub     rax, rsi
        sub     rdi, rax
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; view: the formatted view. Starts at the paragraph ViewLine. Esc, F5 or Q
; leaves.
; ---------------------------------------------------------------------------
view:
        keep    rbx, rsi, rdi, r12, r13
        call    screen_forget
        mov     qword [Msg], 0
        cmp     byte [DocBad], 0
        jne     .no_memory
        mov     rcx, [Cols]
        dec     rcx
        cmp     rcx, 100                ; longer lines are hard to read
        jbe     .width
        mov     ecx, 100
.width:
        call    render
        jc      .no_memory
        xor     ebx, ebx                ; start at the paragraph asked for
        mov     rax, [VLines + VEC.Ptr]
        mov     rcx, [VLines + VEC.Used]
        shr     rcx, 4
.start:
        cmp     rbx, rcx
        jae     .start_top
        mov     edx, [rax + VL.Source]
        cmp     rdx, [ViewLine]
        jae     .started
        add     rax, VL_SIZE
        inc     rbx
        jmp     .start
.start_top:
        xor     ebx, ebx
.started:
        mov     [ViewTop], rbx
.show:
        ; Not past the end.
        mov     rax, [VLines + VEC.Used]
        shr     rax, 4
        sub     rax, [Rows]
        jns     .limit
        xor     eax, eax
.limit:
        mov     rbx, [ViewTop]
        cmp     rbx, rax
        jle     .top_ok
        mov     rbx, rax
.top_ok:
        test    rbx, rbx
        jns     .draw
        xor     ebx, ebx
.draw:
        mov     [ViewTop], rbx
        call    screen_clear
        xor     r12d, r12d              ; R12 = the row, RBX = its line
.line:
        cmp     r12, [Rows]
        jae     .lines_done
        mov     rax, rbx
        shl     rax, 4
        cmp     rax, [VLines + VEC.Used]
        jae     .lines_done
        add     rax, [VLines + VEC.Ptr]
        mov     rsi, [rax + VL.Start]
        add     rsi, [VCells + VEC.Ptr]
        mov     edi, [rax + VL.Len]
        xor     r13d, r13d
.cell:
        cmp     r13, rdi
        jae     .line_done
        mov     al, [rsi + r13*2]
        call    plain_char
        mov     dl, [rsi + r13*2 + 1]
        mov     ah, dl
        movzx   r8d, ax
        mov     rcx, r13
        mov     rdx, r12
        call    screen_put
        inc     r13
        jmp     .cell
.line_done:
        inc     rbx
        inc     r12
        jmp     .line
.lines_done:
        call    bar_start
        lea     rcx, [t_space]
        call    bar_add
        lea     rcx, [FileName]
        call    name_part
        mov     rcx, rax
        call    bar_add
        lea     rcx, [t_view_gap]
        call    bar_add
        mov     rax, rbx                ; how far through it
        imul    rax, rax, 100
        mov     rcx, [VLines + VEC.Used]
        shr     rcx, 4
        jnz     .divide
        inc     rcx
.divide:
        xor     edx, edx
        div     rcx
        cmp     rax, 100
        jbe     .percent
        mov     eax, 100
.percent:
        mov     rcx, rax
        call    bar_num
        lea     rcx, [t_percent]
        call    bar_add
        mov     rcx, [Msg]
        test    rcx, rcx
        jnz     .bar
        lea     rcx, [t_view_keys]
.bar:
        call    bar_add
        call    bar_end
        call    screen_show
        dos     DOS_GOTO, 0, [Rows]
        mov     qword [Msg], 0
        dos     DOS_GETKEY
        movzx   ecx, ax                 ; the character
        shr     eax, 16                 ; the scan code
        mov     rbx, [ViewTop]
        mov     rdx, [Rows]
        dec     rdx                     ; a screenful, less one line
        cmp     eax, K_UP
        je      .up
        cmp     eax, K_DOWN
        je      .down
        cmp     eax, K_PAGE_UP
        je      .page_up
        cmp     eax, K_PAGE_DOWN
        je      .page_down
        cmp     eax, K_HOME
        je      .home
        cmp     eax, K_END
        je      .end
        cmp     eax, K_ESC
        je      .leave
        cmp     eax, K_F5
        je      .leave
        cmp     eax, K_F3
        je      .again
        test    eax, eax
        jnz     .show
        cmp     ecx, ' '
        je      .page_down
        cmp     ecx, 13
        je      .down
        cmp     ecx, 6                  ; Ctrl-F
        je      .find
        or      ecx, 32
        cmp     ecx, 'q'
        je      .leave
        jmp     .show
.up:
        dec     rbx
        jmp     .move
.down:
        inc     rbx
        jmp     .move
.page_up:
        sub     rbx, rdx
        jmp     .move
.page_down:
        add     rbx, rdx
        jmp     .move
.home:
        xor     ebx, ebx
        jmp     .move
.end:
        mov     rbx, [VLines + VEC.Used]
.move:
        mov     [ViewTop], rbx
        jmp     .show
.find:
        lea     rcx, [t_find]
        lea     rdx, [FindBuf]
        call    ask
        jc      .show
.again:
        cmp     byte [FindBuf], 0
        je      .show
        call    view_find
        jmp     .show
.no_memory:
        lea     rax, [t_no_room]
        mov     [Msg], rax
        jmp     .out
.leave:
        mov     rax, [ViewTop]          ; the paragraph at the top, for whoever
        shl     rax, 4                  ; wants to know
        cmp     rax, [VLines + VEC.Used]
        jae     .out
        add     rax, [VLines + VEC.Ptr]
        mov     eax, [rax + VL.Source]
        mov     [ViewLine], rax
.out:
        call    screen_forget
        give    rbx, rsi, rdi, r12, r13
        ret

; view_find: the next line after the top one that has FindBuf in it; after the
; last line it goes on from the first.
view_find:
        keep    rbx, rsi, rdi, r12, r13
        mov     r12, [VLines + VEC.Used]
        shr     r12, 4                  ; R12 = how many lines
        jz      .none
        mov     r13, r12                ; R13 = how many left to look at
        mov     rbx, [ViewTop]
.line:
        inc     rbx
        cmp     rbx, r12
        jb      .in
        xor     ebx, ebx
        lea     rax, [t_wrapped]
        mov     [Msg], rax
.in:
        mov     rax, rbx
        shl     rax, 4
        add     rax, [VLines + VEC.Ptr]
        mov     rsi, [rax + VL.Start]
        add     rsi, [VCells + VEC.Ptr]
        mov     edi, [rax + VL.Len]
        lea     rdi, [rsi + rdi*2]      ; RDI = the line's end
.at:
        cmp     rsi, rdi
        jae     .next
        mov     rdx, rsi
        lea     r8, [FindBuf]
.char:
        mov     cl, [r8]
        test    cl, cl
        jz      .found
        cmp     rdx, rdi
        jae     .next
        call    char_upper
        mov     ah, al
        mov     cl, [rdx]
        push    rax
        call    char_upper
        mov     cl, al
        pop     rax
        cmp     ah, cl
        jne     .no
        add     rdx, 2
        inc     r8
        jmp     .char
.no:
        add     rsi, 2
        jmp     .at
.next:
        dec     r13
        jnz     .line
.none:
        lea     rax, [t_not_found]
        mov     [Msg], rax
        jmp     .out
.found:
        mov     [ViewTop], rbx
.out:
        give    rbx, rsi, rdi, r12, r13
        ret

t_space         db ' ', 0
t_star          db '*', 0
t_at            db '@', 0
t_begin         db 'begin ', 0
t_ends          db 'end ', 0
t_down          db ' v', 0
t_bar_line      db '  Line ', 0
t_bar_gap       db '   ', 0
t_bar_wrong     db '! ', 0
t_bar_keys      db 'F1 Help  F4 Commands  F5 View  F2 Save  Esc Leave', 0
t_view_gap      db '  ', 0
t_percent       db '%   ', 0
t_view_keys     db 'Arrows, Page Up/Down  Ctrl-F Find  Esc Leave', 0
t_no_room       db 'Not enough memory for that', 0
t_wrapped       db 'Reached the end, so this is from the start', 0
t_not_found     db 'Not found', 0
