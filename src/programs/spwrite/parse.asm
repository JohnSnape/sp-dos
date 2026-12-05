; ===========================================================================
; SP-DOS - programs\spwrite\parse.asm
;
; SPWRITE: reading the markup.
;
; parse goes through the whole manuscript (Buf, Len) and makes three things:
;
;   Lines   one LI record per line: its style, for the margin, and what's
;           wrong with it, if anything
;   Attr    one byte per character: what the editor colors it as
;   Ops     the manuscript itself, as a list of steps: "a paragraph in style
;           h1", "this text in bold", "a footnote starts"... The formatted
;           view and the InDesign export both just follow this list.
;
; The rules are the ones in SP-Write for Windows (its Parser.cs), so a
; manuscript means the same in both:
;
;   .CMD text        a paragraph in the command's style
;   .CMD             (alone) the next line of text takes that style
;   plain line       a body paragraph (or the style of the .BOX it's in)
;   .CODE ... .END   a listing, kept as typed; only **typed code** is marked
;   .TABLE ... .END  rows, with cells split by |
;   **b** *i* ***bi*** `code` [^footnote] [#index; sub] {name:text}
;   \x               just x, for any of  \ * ` [ ] | . # ^ { }
;
; The whole manuscript is read again after every change. That sounds
; wasteful, but a megabyte takes a few thousandths of a second.
; ===========================================================================

; One line of the manuscript.
LI.Start        = 0                     ; where it starts in the text
LI.Label        = 8                     ; the margin's text, or 0
LI.Error        = 16                    ; what's wrong, or 0
LI.Kind         = 24                    ; an LK_ number
LI.Prefix       = 25                    ; LP_: goes before the label
LI.Flags        = 26
LI_SIZE         = 32
LK_BLANK        = 0
LK_TEXT         = 1
LK_COMMAND      = 2
LK_CODE         = 3
LK_ROW          = 4
LK_COMMENT      = 5
LP_NONE         = 0
LP_BEGIN        = 1
LP_END          = 2
LF_HEADING      = 1                     ; shown brighter
LF_NEXT         = 2                     ; the style is for the next line
LF_ANCHOR       = 4                     ; there's an {anchor:} in it

; What Attr says about a character (0 = nothing special).
AT_COMMAND      = 1
AT_MARKER       = 2
AT_NOTE         = 3
AT_CODE         = 4

; One step of the manuscript.
OP.Type         = 0                     ; an OP_ number
OP.Flags        = 4
OP.P            = 8
OP.N            = 16
OP.Q            = 24
OP_SIZE         = 32
OP_END          = 0
OP_PARA         = 1                     ; P = style, N = line number, Q = command
OP_TEXT         = 2                     ; P = character style or 0, Q = the text,
                                        ; N = its length
OP_NOTE         = 3                     ; a footnote, up to...
OP_NOTE_END     = 4
OP_INDEX        = 5                     ; P = its levels, a byte 1 between them
OP_ANCHOR       = 6                     ; P = its name
OP_LINK         = 7                     ; P = its target; its text follows, up to...
OP_LINK_END     = 8
OP_TABLE        = 9                     ; P = text style, N = line number,
                                        ; Q = rows * 2^32 + columns
OP_ROW          = 10                    ; N = line number
OP_CELL         = 11
OP_TABLE_END    = 12
OPF_PAGE        = 1                     ; starts a new page
OPF_HEAD        = 2                     ; a table with a header row

; An open .CODE, .TABLE or .BOX.
FR.Cmd          = 0
FR.Line         = 8                     ; the LI record of the line that opened it
FR.Table        = 16                    ; its OP_TABLE, as a distance into Ops
FRAME_SIZE      = 24
FRAME_MAX       = 64

; Text flags for span.
SF_BOLD         = 1
SF_ITALIC       = 2
SF_LISTING      = 4

ERR_ROOM        = 65536
CUTS_MAX        = 200
HASH_SIZE       = 4096

; ---------------------------------------------------------------------------
; parse: read the whole manuscript. Sets DocBad if there wasn't the memory
; for it (then Ops mustn't be used).
; ---------------------------------------------------------------------------
parse:
        keep    rbx, rsi, rdi, r12, r13, r14, r15, rbp
        mov     byte [DocBad], 0
        lea     rax, [.no_memory]
        mov     [CatchRip], rax
        mov     [CatchRsp], rsp
        mov     byte [NoteDepth], 0
        mov     byte [PageBreak], 0
        mov     qword [Problems], 0
        mov     qword [ErrUsed], 0
        mov     qword [Ops + VEC.Used], 0
        mov     qword [Anchors + VEC.Used], 0
        mov     qword [Links + VEC.Used], 0
        mov     qword [RunOp], -1
        lea     rdi, [AnchorHash]
        xor     eax, eax
        mov     ecx, HASH_SIZE / 2
        rep     stosq

        ; Find the lines.
        mov     rsi, [Buf]
        mov     rdi, rsi
        add     rdi, [Len]
        mov     byte [rdi], 10          ; (Buf always has room for this one)
        mov     qword [Lines + VEC.Used], 0
        xor     ebx, ebx                ; RBX = how many
.find_line:
        lea     rcx, [Lines]
        mov     edx, LI_SIZE * 2
        call    vec_room
        add     qword [Lines + VEC.Used], LI_SIZE
        mov     rcx, rsi
        sub     rcx, [Buf]
        mov     [rax + LI.Start], rcx
        mov     qword [rax + LI.Label], 0
        mov     qword [rax + LI.Error], 0
        mov     qword [rax + LI.Kind], 0
        inc     rbx
        push    rdi
        mov     rcx, rdi
        sub     rcx, rsi
        inc     rcx                     ; (the line feed put there just now)
        mov     rdi, rsi
        mov     al, 10
        repne   scasb
        mov     rsi, rdi
        pop     rdi
        cmp     rsi, rdi
        jbe     .find_line
        ; One more record marks the end.
        mov     [LineCount], rbx
        mov     rax, [Lines + VEC.Ptr]
        add     rax, [Lines + VEC.Used]
        mov     rcx, [Len]
        inc     rcx
        mov     [rax + LI.Start], rcx
        mov     byte [rdi], 0

        ; A color for every character, and room for all the text: what comes
        ; out is never longer than what went in, plus a little for each line.
        mov     qword [Attr + VEC.Used], 0
        lea     rcx, [Attr]
        mov     rdx, [Len]
        add     rdx, 8
        call    vec_room
        mov     rdi, rax
        mov     rcx, [Len]
        inc     rcx
        xor     eax, eax
        rep     stosb
        mov     qword [TextOut + VEC.Used], 0
        mov     rdx, [LineCount]
        shl     rdx, 4
        add     rdx, [Len]
        add     rdx, 256
        lea     rcx, [TextOut]
        call    vec_room
        mov     [TextPos], rax

        call    check_sheet             ; the first line may name a stylesheet

        xor     r12d, r12d              ; R12 = a command waiting for its text
        xor     r13d, r13d              ; R13 = blocks open
        xor     r14d, r14d              ; R14 = the line's number, from 0
.line:
        cmp     r14, [LineCount]
        jae     .lines_done
        mov     r15, r14
        shl     r15, 5
        add     r15, [Lines + VEC.Ptr]  ; R15 = its record
        mov     [CurLine], r15
        mov     [CurNumber], r14
        mov     rsi, [r15 + LI.Start]   ; RSI = its text...
        mov     rdi, [r15 + LI_SIZE + LI.Start]
        dec     rdi                     ; ...RDI = its end
        add     rsi, [Buf]
        add     rdi, [Buf]
        mov     qword [RunOp], -1

        ; Inside a listing or a table?
        xor     ebx, ebx                ; RBX = the innermost block, or 0
        test    r13, r13
        jz      .not_inside
        lea     rbx, [r13 - 1]
        imul    rbx, FRAME_SIZE
        lea     rax, [Frames]
        add     rbx, rax
        mov     rax, [rbx + FR.Cmd]
        cmp     qword [rax + CMD.Kind], KIND_CODE
        je      .listing
        cmp     qword [rax + CMD.Kind], KIND_TABLE
        je      .table
.not_inside:
        call    line_blank
        jc      .next                   ; (LK_BLANK is 0)
        cmp     byte [rsi], '.'
        jne     .plain
        lea     rax, [rsi + 1]
        cmp     rax, rdi
        jae     .plain
        mov     al, [rsi + 1]
        cmp     al, '#'
        je      .comment
        call    is_letter
        jnc     .plain
        jmp     .command

.comment:
        mov     byte [r15 + LI.Kind], LK_COMMENT
        lea     rax, [t_comment]
        mov     [r15 + LI.Label], rax
        jmp     .next

; --- A line inside .CODE -------------------------------------------------------
.listing:
        mov     rbp, [rbx + FR.Cmd]
        call    line_end_mark
        jc      .end_block
        mov     byte [r15 + LI.Kind], LK_CODE
        mov     rax, [rbp + CMD.Style]
        mov     [r15 + LI.Label], rax
        mov     rcx, [rbp + CMD.Style]
        mov     rdx, [rbp + CMD.Name]
        call    add_para
        ; \.END prints .END without ending the listing
        mov     rax, rsi
.code_space:
        cmp     rax, rdi
        jae     .code_text
        cmp     byte [rax], '\'
        je      .code_slash
        push    rax
        mov     al, [rax]
        call    is_space
        pop     rax
        jnc     .code_text
        inc     rax
        jmp     .code_space
.code_slash:
        lea     rcx, [rax + 1]
        push    rsi
        push    rax
        mov     rsi, rcx
        call    line_end_mark           ; is the rest .END? (nothing between)
        pop     rax
        pop     rsi
        jnc     .code_text
        cmp     byte [rax + 1], '.'
        jne     .code_text
        mov     rbp, rax
        mov     rcx, rax
        mov     edx, 1
        mov     r8b, AT_MARKER
        call    mark
        mov     rbx, rsi
.code_before:
        cmp     rbx, rbp
        je      .code_after
        mov     cl, [rbx]
        xor     edx, edx
        call    put_char
        inc     rbx
        jmp     .code_before
.code_after:
        inc     rbx
.code_rest:
        cmp     rbx, rdi
        jae     .next
        mov     cl, [rbx]
        xor     edx, edx
        call    put_char
        inc     rbx
        jmp     .code_rest
.code_text:
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8d, SF_LISTING
        xor     r9d, r9d
        call    span
        jmp     .next

; --- .END of a listing or a table ------------------------------------------------
.end_block:
        dec     r13
        mov     byte [r15 + LI.Kind], LK_COMMAND
        mov     byte [r15 + LI.Prefix], LP_END
        mov     rax, [rbp + CMD.Style]
        cmp     qword [rbp + CMD.Kind], KIND_TABLE
        jne     .end_label
        lea     rax, [t_table]
.end_label:
        mov     [r15 + LI.Label], rax
        mov     rcx, rsi
        mov     rdx, rdi
        sub     rdx, rsi
        mov     r8b, AT_COMMAND
        call    mark
        cmp     qword [rbp + CMD.Kind], KIND_TABLE
        jne     .next
        mov     rdx, [rbx + FR.Table]
        mov     rax, [Ops + VEC.Ptr]
        cmp     dword [rax + rdx + OP.Q + 4], 0
        jne     .end_table
        mov     [Ops + VEC.Used], rdx   ; a table with no rows is nothing
        mov     rax, [rbx + FR.Line]
        lea     rcx, [t_no_rows]
        mov     [rax + LI.Error], rcx
        jmp     .next
.end_table:
        mov     cl, [PageBreak]         ; (a .PB before it was for it)
        mov     byte [PageBreak], 0
        or      [rax + rdx + OP.Flags], cl
        mov     ecx, OP_TABLE_END
        call    add_op
        jmp     .next

; --- A line inside .TABLE ----------------------------------------------------------
.table:
        mov     rbp, [rbx + FR.Cmd]
        call    line_end_mark
        jc      .end_block
        call    line_blank
        jc      .next
        mov     rax, rsi
.row_lead:
        push    rax
        mov     al, [rax]
        call    is_space
        pop     rax
        jnc     .row_start
        inc     rax
        jmp     .row_lead
.row_start:
        cmp     byte [rax], '.'         ; a comment between the rows
        jne     .row
        cmp     byte [rax + 1], '#'
        je      .comment
.row:
        mov     byte [r15 + LI.Kind], LK_ROW
        mov     ecx, OP_ROW
        call    add_op
        lea     rcx, [r14 + 1]
        mov     [rax + OP.N], rcx
        call    split_cells             ; RAX = how many there are
        mov     rdx, [rbx + FR.Table]
        add     rdx, [Ops + VEC.Ptr]
        inc     dword [rdx + OP.Q + 4]
        cmp     eax, [rdx + OP.Q]
        jbe     .columns
        mov     [rdx + OP.Q], eax
.columns:
        mov     rax, [rdx + OP.P]       ; the first row may be the header
        test    byte [rdx + OP.Flags], OPF_HEAD
        jz      .row_label
        cmp     dword [rdx + OP.Q + 4], 1
        jne     .row_label
        mov     rax, [StyleTableHead]
.row_label:
        mov     [r15 + LI.Label], rax
        jmp     .next

; --- A dot command ---------------------------------------------------------------
.command:
        mov     rbp, rsi                ; RBP = the end of the command's name
        lea     rcx, [NameBuf]
        xor     edx, edx
.name:
        cmp     rbp, rdi
        jae     .name_done
        mov     al, [rbp]
        call    is_space
        jc      .name_done
        inc     rbp
        cmp     edx, NAME_MAX
        jae     .name
        mov     [rcx + rdx], al
        inc     edx
        jmp     .name
.name_done:
        mov     byte [rcx + rdx], 0
        mov     rcx, rsi
        mov     rdx, rbp
        sub     rdx, rsi
        mov     r8b, AT_COMMAND
        call    mark
        mov     byte [r15 + LI.Kind], LK_COMMAND
        lea     rcx, [NameBuf]
        call    is_sheet_command
        jc      .sheet
        lea     rcx, [NameBuf]
        call    cmd_find
        test    rax, rax
        jz      .unknown
        cmp     qword [rax + CMD.Kind], KIND_ROLE
        je      .unknown
        cmp     rbp, rdi                ; RAX = the command, RBP = the rest of
        jae     .rest                   ; the line, after one space
        inc     rbp
.rest:
        mov     rcx, [rax + CMD.Kind]
        cmp     rcx, KIND_PARA
        je      .para
        cmp     rcx, KIND_CODE
        je      .open_block
        cmp     rcx, KIND_BLOCK
        je      .open_block
        cmp     rcx, KIND_TABLE
        je      .open_table
        cmp     rcx, KIND_SPECIAL
        je      .special
        jmp     .next

.sheet:
        mov     byte [r15 + LI.Flags], LF_HEADING
        lea     rax, [t_stylesheet]
        mov     [r15 + LI.Label], rax
        lea     rax, [t_sheet_first]
        cmp     r14, [SheetLine]
        jne     .sheet_error
        mov     rax, [SheetError]
.sheet_error:
        mov     [r15 + LI.Error], rax
        jmp     .next

.unknown:
        mov     rcx, rsi
        mov     rdx, rbp
        lea     rax, [t_unknown_a]
        lea     r9, [t_unknown_b]
        call    say_error
        lea     rax, [t_query]
        mov     [r15 + LI.Label], rax
        call    style_for               ; (as any plain line would have)
        mov     rcx, rax
        lea     rdx, [t_body]
        call    add_para
        jmp     .text

.para:
        mov     rbx, rax                ; RBX = the command
        mov     rcx, [rbx + CMD.Style]
        mov     [r15 + LI.Label], rcx
        push    rsi
        push    rsi
        mov     rsi, rbp
        call    line_blank
        pop     rsi
        pop     rsi
        jc      .para_waits
        mov     rcx, [rbx + CMD.Style]
        mov     rdx, [rbx + CMD.Name]
        call    add_para
        mov     rcx, [rbx + CMD.Name]
        call    is_heading
        mov     [r15 + LI.Flags], al
        xor     r12d, r12d
        mov     rcx, rbp
        mov     rdx, rdi
        xor     r8d, r8d
        xor     r9d, r9d
        call    span
        jmp     .next
.para_waits:
        mov     r12, rbx                ; the next line takes it
        mov     [WaitLine], r15
        mov     byte [r15 + LI.Flags], LF_NEXT
        jmp     .next

.open_block:
        mov     rbx, rax
        mov     rcx, [rbx + CMD.Style]
        mov     [r15 + LI.Label], rcx
        mov     byte [r15 + LI.Prefix], LP_BEGIN
        call    .push_frame
        mov     rcx, rbp
        call    .rest_blank
        jc      .next
        mov     rcx, [rbx + CMD.Name]
        call    str_len
        mov     rcx, [rbx + CMD.Name]
        lea     rdx, [rcx + rax]
        lea     rax, [t_ignored_a]
        lea     r9, [t_ignored_b]
        call    say_error
        jmp     .next

.open_table:
        mov     rbx, rax
        lea     rcx, [t_table]
        mov     [r15 + LI.Label], rcx
        mov     byte [r15 + LI.Prefix], LP_BEGIN
        mov     ecx, OP_TABLE
        call    add_op
        lea     rcx, [r14 + 1]
        mov     [rax + OP.N], rcx
        mov     rcx, [rbx + CMD.Style]
        cmp     byte [rcx], 0
        jne     .table_style
        lea     rcx, [t_s_tabletext]
.table_style:
        mov     [rax + OP.P], rcx
        mov     byte [rax + OP.Flags], OPF_HEAD
        call    .push_frame
        mov     rcx, rbp
        call    .rest_blank
        jc      .next
        mov     rcx, rbp                ; .TABLE nohead?
        lea     rdx, [t_nohead]
        call    line_word
        jc      .no_header
        lea     rcx, [t_only_nohead]
        call    set_error
        jmp     .next
.no_header:
        mov     rax, [Ops + VEC.Ptr]
        add     rax, [Ops + VEC.Used]
        mov     byte [rax - OP_SIZE + OP.Flags], 0
        jmp     .next

.special:
        mov     rbx, rax
        mov     rcx, [rbx + CMD.Name]
        lea     rdx, [t_end]
        call    same_text
        je      .end
        mov     rcx, [rbx + CMD.Name]
        lea     rdx, [t_pb]
        call    same_text
        je      .page
        mov     rcx, [rbx + CMD.Name]
        lea     rdx, [t_fig]
        call    same_text
        je      .figure
        lea     rcx, [t_not_built_in]
        call    set_error
        jmp     .next
.end:
        lea     rax, [t_end_label]
        mov     [r15 + LI.Label], rax
        test    r13, r13
        jz      .stray_end
        dec     r13
        mov     rax, r13
        imul    rax, FRAME_SIZE
        lea     rcx, [Frames]
        mov     rax, [rcx + rax + FR.Cmd]
        mov     rax, [rax + CMD.Style]
        mov     [r15 + LI.Label], rax
        mov     byte [r15 + LI.Prefix], LP_END
        jmp     .next
.stray_end:
        lea     rcx, [t_stray_end]
        call    set_error
        jmp     .next
.page:
        mov     byte [PageBreak], OPF_PAGE
        lea     rax, [t_page_break]
        mov     [r15 + LI.Label], rax
        jmp     .next

; .FIG file header: the header as a paragraph, then a line naming the picture
.figure:
        mov     rcx, rbp                ; skip the spaces before the file name
.fig_lead:
        cmp     rcx, rdi
        jae     .no_figure
        mov     al, [rcx]
        call    is_space
        jnc     .fig_name
        inc     rcx
        jmp     .fig_lead
.no_figure:
        lea     rcx, [t_no_figure]
        call    set_error
        jmp     .next
.fig_name:
        mov     rsi, rcx                ; RSI = the file's name...
        mov     rbp, rcx                ; ...RBP = its end
.fig_name_next:
        cmp     rbp, rdi
        jae     .fig_named
        cmp     byte [rbp], ' '
        je      .fig_named
        cmp     byte [rbp], 9
        je      .fig_named
        inc     rbp
        jmp     .fig_name_next
.fig_named:
        mov     byte [r15 + LI.Flags], LF_HEADING
        mov     rax, [rbx + CMD.Style]
        cmp     byte [rax], 0
        jne     .fig_style
        lea     rax, [t_s_figure]
.fig_style:
        mov     [r15 + LI.Label], rax
        mov     rbx, rbp                ; RBX = the header, without the spaces
.fig_cap:                               ; round it
        cmp     rbx, rdi
        jae     .fig_picture
        mov     al, [rbx]
        call    is_space
        jnc     .fig_cap_end
        inc     rbx
        jmp     .fig_cap
.fig_cap_end:
        mov     al, [rdi - 1]
        call    is_space
        jnc     .fig_caption
        dec     rdi
        jmp     .fig_cap_end
.fig_caption:
        mov     rcx, [r15 + LI.Label]
        lea     rdx, [t_fh]
        call    add_para
        mov     rcx, rbx
        mov     rdx, rdi
        xor     r8d, r8d
        xor     r9d, r9d
        call    span
        mov     qword [RunOp], -1
.fig_picture:
        mov     rcx, [StyleBody]
        lea     rdx, [t_fig]
        call    add_para
        lea     rbx, [t_figure_a]
.fig_a:
        mov     cl, [rbx]
        test    cl, cl
        jz      .fig_file
        xor     edx, edx
        call    put_char
        inc     rbx
        jmp     .fig_a
.fig_file:
        cmp     rsi, rbp
        jae     .fig_b
        mov     cl, [rsi]
        xor     edx, edx
        call    put_char
        inc     rsi
        jmp     .fig_file
.fig_b:
        mov     cl, ']'
        xor     edx, edx
        call    put_char
        jmp     .next

; --- A plain line ------------------------------------------------------------------
.plain:
        mov     byte [r15 + LI.Kind], LK_TEXT
        call    style_for               ; RAX = its style, RDX = its command
        mov     [r15 + LI.Label], rax
        mov     rbx, rdx
        mov     rcx, rax
        call    add_para
        mov     rcx, rbx
        call    is_heading
        mov     [r15 + LI.Flags], al
.text:
        mov     rcx, rsi
        mov     rdx, rdi
        xor     r8d, r8d
        xor     r9d, r9d
        call    span
.next:
        inc     r14
        jmp     .line

; --- The end -------------------------------------------------------------------------
.lines_done:
        ; Blocks that nothing ended.
        test    r13, r13
        jz      .waiting
        dec     r13
        mov     rbx, r13
        imul    rbx, FRAME_SIZE
        lea     rax, [Frames]
        add     rbx, rax
        mov     rax, [rbx + FR.Line]
        mov     [CurLine], rax
        mov     qword [rax + LI.Error], 0
        mov     rbp, [rbx + FR.Cmd]
        mov     rcx, [rbp + CMD.Name]
        call    str_len
        mov     rcx, [rbp + CMD.Name]
        lea     rdx, [rcx + rax]
        lea     rax, [t_nothing]
        lea     r9, [t_no_end]
        call    say_error
        cmp     qword [rbp + CMD.Kind], KIND_TABLE
        jne     .lines_done
        mov     rdx, [rbx + FR.Table]
        mov     rax, [Ops + VEC.Ptr]
        cmp     dword [rax + rdx + OP.Q + 4], 0
        je      .empty_table
        mov     ecx, OP_TABLE_END
        call    add_op
        jmp     .lines_done
.empty_table:
        mov     [Ops + VEC.Used], rdx
        jmp     .lines_done
.waiting:
        test    r12, r12                ; a command still waiting for its text
        jz      .finish
        mov     rcx, [r12 + CMD.Name]
        call    str_len
        mov     rcx, [r12 + CMD.Name]
        lea     rdx, [rcx + rax]
        mov     rax, [WaitLine]
        mov     [CurLine], rax
        lea     rax, [t_nothing]
        lea     r9, [t_no_text]
        call    say_error
.finish:
        mov     ecx, OP_END
        call    add_op
        call    check_links
        ; How many problems?
        mov     rax, [Lines + VEC.Ptr]
        mov     rcx, [LineCount]
        xor     edx, edx
.count:
        cmp     qword [rax + LI.Error], 1
        sbb     rdx, -1                 ; add 1 unless it's 0
        add     rax, LI_SIZE
        dec     rcx
        jnz     .count
        mov     [Problems], rdx
.out:
        mov     rax, [Buf]
        add     rax, [Len]
        mov     byte [rax], 0
        give    rbx, rsi, rdi, r12, r13, r14, r15, rbp
        ret
.no_memory:
        mov     byte [DocBad], 1
        jmp     .out

; .push_frame: RBX = a command, the line's block just opened.
.push_frame:
        cmp     r13, FRAME_MAX
        jae     .pushed
        mov     rax, r13
        imul    rax, FRAME_SIZE
        lea     rcx, [Frames]
        add     rax, rcx
        mov     [rax + FR.Cmd], rbx
        mov     [rax + FR.Line], r15
        mov     rcx, [Ops + VEC.Used]
        sub     rcx, OP_SIZE
        mov     [rax + FR.Table], rcx
        inc     r13
.pushed:
        ret
; .rest_blank: RCX = somewhere in the line. Carry set if only spaces follow.
.rest_blank:
        push    rsi
        mov     rsi, rcx
        call    line_blank
        pop     rsi
        ret

; ---------------------------------------------------------------------------
; Small questions about the line RSI to RDI. They change only RAX and RCX.
; ---------------------------------------------------------------------------

; line_blank: carry set if there's nothing but spaces.
line_blank:
        mov     rcx, rsi
.next:
        cmp     rcx, rdi
        jae     .yes
        mov     al, [rcx]
        inc     rcx
        call    is_space
        jc      .next
        clc
        ret
.yes:
        stc
        ret

; line_end_mark: carry set if it's .END, with or without spaces round it.
line_end_mark:
        mov     rcx, rsi
        push    rdx
        lea     rdx, [t_end]
        call    line_word
        pop     rdx
        ret

; line_word: RCX = somewhere in the line, RDX = a word in capitals. Carry set
; if that's all there is from RCX on, apart from spaces, in either case.
line_word:
        cmp     rcx, rdi
        jae     .no
        mov     al, [rcx]
        call    is_space
        jnc     .word
        inc     rcx
        jmp     line_word
.word:
        mov     al, [rdx]
        test    al, al
        jz      .after
        cmp     rcx, rdi
        jae     .no
        mov     al, [rcx]
        cmp     al, 'a'
        jb      .compare
        cmp     al, 'z'
        ja      .compare
        sub     al, 32
.compare:
        cmp     al, [rdx]
        jne     .no
        inc     rcx
        inc     rdx
        jmp     .word
.after:
        cmp     rcx, rdi
        jae     .yes
        mov     al, [rcx]
        inc     rcx
        call    is_space
        jc      .after
.no:
        clc
        ret
.yes:
        stc
        ret

; is_letter: AL = a character. Carry set if it's a letter (accents too).
is_letter:
        cmp     al, 0xC0
        jae     .yes
        push    rax
        or      al, 32
        sub     al, 'a'
        cmp     al, 26                  ; (carry set if it's below 26)
        pop     rax
        ret
.yes:
        stc
        ret

; is_heading: RCX = a command's name. Returns AL = LF_HEADING for .H1 to .H9,
; .FH and .CH, otherwise 0.
is_heading:
        mov     eax, [rcx]
        cmp     eax, '.FH'              ; (three characters and a 0)
        je      .yes
        cmp     eax, '.CH'
        je      .yes
        cmp     ax, '.H'
        jne     .no
        shr     eax, 16
        sub     eax, '0'
        cmp     eax, 9
        jbe     .yes
.no:
        xor     eax, eax
        ret
.yes:
        mov     eax, LF_HEADING
        ret

; is_sheet_command: RCX = a command's name. Carry set if it's .STYLESHEET or
; .STYLESET.
is_sheet_command:
        keep    rbx
        mov     rbx, rcx
        lea     rdx, [t_sheet_a]
        call    str_compare
        test    eax, eax
        jz      .yes
        mov     rcx, rbx
        lea     rdx, [t_sheet_b]
        call    str_compare
        test    eax, eax
        jz      .yes
        clc
        jmp     .out
.yes:
        stc
.out:
        give    rbx
        ret

; style_for: the style for a line of text with no command on it: the command
; that's waiting, or the box it's in, or body. Returns RAX = the style, RDX =
; the command's name. (Uses parse's R12 and R13.)
style_for:
        test    r12, r12
        jz      .boxes
        mov     rax, [r12 + CMD.Style]
        mov     rdx, [r12 + CMD.Name]
        xor     r12d, r12d
        ret
.boxes:
        mov     rcx, r13
.next:
        test    rcx, rcx
        jz      .body
        dec     rcx
        mov     rax, rcx
        imul    rax, FRAME_SIZE
        lea     rdx, [Frames]
        mov     rdx, [rdx + rax + FR.Cmd]
        cmp     qword [rdx + CMD.Kind], KIND_BLOCK
        jne     .next
        mov     rax, [rdx + CMD.Style]
        mov     rdx, [rdx + CMD.Name]
        ret
.body:
        mov     rax, [StyleBody]
        lea     rdx, [t_body]
        ret

; ---------------------------------------------------------------------------
; check_sheet: if the first line that isn't blank or a comment is a
; .STYLESHEET line, load that stylesheet's commands; otherwise the ordinary
; ones. Does nothing if it's the same name as last time.
; ---------------------------------------------------------------------------
check_sheet:
        keep    rbx, rsi, rdi, r12
        mov     qword [SheetLine], -1
        xor     ebx, ebx
.line:
        cmp     rbx, [LineCount]
        jae     .none
        mov     rax, rbx
        shl     rax, 5
        add     rax, [Lines + VEC.Ptr]
        mov     rsi, [rax + LI.Start]
        mov     rdi, [rax + LI_SIZE + LI.Start]
        dec     rdi
        add     rsi, [Buf]
        add     rdi, [Buf]
        call    line_blank
        jc      .next
.lead:
        mov     al, [rsi]
        call    is_space
        jnc     .text
        inc     rsi
        jmp     .lead
.text:
        cmp     byte [rsi], '.'
        jne     .none
        cmp     byte [rsi + 1], '#'
        jne     .first
.next:
        inc     rbx
        jmp     .line
.first:
        mov     [SheetLine], rbx
        lea     rcx, [NameBuf]          ; its command
        xor     edx, edx
.name:
        cmp     rsi, rdi
        jae     .named
        mov     al, [rsi]
        call    is_space
        jc      .named
        cmp     edx, NAME_MAX
        jae     .none
        mov     [rcx + rdx], al
        inc     edx
        inc     rsi
        jmp     .name
.named:
        mov     byte [rcx + rdx], 0
        call    is_sheet_command
        jnc     .none
.gap:                                   ; the file's name
        cmp     rsi, rdi
        jae     .file
        mov     al, [rsi]
        call    is_space
        jc      .gap_next
        cmp     al, '"'
        jne     .file
.gap_next:
        inc     rsi
        jmp     .gap
.file:
        lea     rcx, [NameBuf]
        xor     edx, edx
.file_next:
        cmp     rsi, rdi
        jae     .file_done
        cmp     edx, NAME_MAX
        jae     .file_done
        mov     al, [rsi]
        inc     rsi
        mov     [rcx + rdx], al
        inc     edx
        jmp     .file_next
.file_done:
        test    edx, edx
        jz      .file_end
        mov     al, [rcx + rdx - 1]     ; no spaces or quote at its end
        call    is_space
        jc      .file_trim
        cmp     al, '"'
        jne     .file_end
.file_trim:
        dec     edx
        jmp     .file_done
.file_end:
        mov     byte [rcx + rdx], 0
        cmp     byte [SheetState], 2    ; the same as last time?
        jne     .load
        lea     rdx, [SheetName]
        call    same_text
        je      .out
.load:
        mov     byte [SheetState], 2
        lea     rcx, [SheetName]
        lea     rdx, [NameBuf]
        call    str_copy
        lea     rcx, [SheetName]
        call    cmds_load
        jmp     .out
.none:
        cmp     byte [SheetState], 1
        je      .out
        mov     byte [SheetState], 1
        xor     ecx, ecx
        call    cmds_load
.out:
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; Problems. set_error: RCX = a message for the line (its first one is kept).
; say_error: the message RAX, then the text RCX to RDX, then the message R9.
; ---------------------------------------------------------------------------
set_error:
        mov     rax, [CurLine]
        cmp     qword [rax + LI.Error], 0
        jne     .done
        mov     [rax + LI.Error], rcx
.done:
        ret

say_error:
        push    rsi
        push    rdi
        mov     r8, [CurLine]
        cmp     qword [r8 + LI.Error], 0
        jne     .done
        mov     rdi, [ErrUsed]
        cmp     rdi, ERR_ROOM - 400
        ja      .full
        lea     r10, [ErrText]
        add     rdi, r10
        mov     [r8 + LI.Error], rdi
        mov     rsi, rax
.a:
        lodsb
        test    al, al
        jz      .b_start
        stosb
        jmp     .a
.b_start:
        mov     r8d, 80                 ; (no more than 80 characters of it)
.b:
        cmp     rcx, rdx
        jae     .c_start
        dec     r8d
        js      .c_start
        mov     al, [rcx]
        stosb
        inc     rcx
        jmp     .b
.c_start:
        mov     rsi, r9
.c:
        lodsb
        stosb
        test    al, al
        jnz     .c
        sub     rdi, r10
        mov     [ErrUsed], rdi
        jmp     .done
.full:
        lea     rax, [t_many]
        mov     [r8 + LI.Error], rax
.done:
        pop     rdi
        pop     rsi
        ret

; mark: RCX = somewhere in Buf, RDX = how many characters, R8B = an AT_ number.
mark:
        mov     rax, rcx
        sub     rax, [Buf]
        add     rax, [Attr + VEC.Ptr]
.next:
        test    rdx, rdx
        jz      .done
        mov     [rax], r8b
        inc     rax
        dec     rdx
        jmp     .next
.done:
        ret

; ---------------------------------------------------------------------------
; add_op: ECX = an OP_ number. Adds an empty step. Returns RAX = its address
; (good until the next one is added). RunOp is closed.
; ---------------------------------------------------------------------------
add_op:
        keep    rbx
        mov     ebx, ecx
        lea     rcx, [Ops]
        mov     edx, OP_SIZE
        call    vec_room
        add     qword [Ops + VEC.Used], OP_SIZE
        mov     [rax + OP.Type], ebx
        mov     dword [rax + OP.Flags], 0
        mov     qword [rax + OP.P], 0
        mov     qword [rax + OP.N], 0
        mov     qword [rax + OP.Q], 0
        mov     qword [RunOp], -1
        give    rbx
        ret

; add_para: RCX = a style, RDX = the name of the command it came from.
add_para:
        keep    rbx, rsi
        mov     rbx, rcx
        mov     rsi, rdx
        mov     ecx, OP_PARA
        call    add_op
        mov     [rax + OP.P], rbx
        mov     [rax + OP.Q], rsi
        mov     rcx, [CurNumber]
        inc     rcx
        mov     [rax + OP.N], rcx
        mov     cl, [PageBreak]
        mov     [rax + OP.Flags], cl
        mov     byte [PageBreak], 0
        give    rbx, rsi
        ret

; ---------------------------------------------------------------------------
; put_char: CL = a character, RDX = its character style (0 = none). Adds it
; to the run of text being built, or starts a new run.
; run_start: RDX = a style. Starts a run (perhaps one that stays empty). A run
; right after one with the same style just carries it on, except in footnotes.
; ---------------------------------------------------------------------------
put_char:
        mov     rax, [RunOp]
        cmp     rax, -1
        jne     .put
        push    rcx
        sub     rsp, 32
        call    run_start
        add     rsp, 32
        pop     rcx
.put:
        mov     rax, [RunOp]
        add     rax, [Ops + VEC.Ptr]
        inc     qword [rax + OP.N]
        mov     rax, [TextPos]
        mov     [rax], cl
        inc     qword [TextPos]
        ret

run_start:
        keep    rbx
        mov     rbx, rdx
        cmp     byte [NoteDepth], 0
        jne     .new
        mov     rax, [Ops + VEC.Used]
        sub     rax, OP_SIZE
        jb      .new
        mov     r8, rax
        add     rax, [Ops + VEC.Ptr]
        cmp     dword [rax + OP.Type], OP_TEXT
        jne     .new
        mov     rcx, [rax + OP.P]
        cmp     rcx, rbx
        je      .carry_on
        test    rcx, rcx
        jz      .new
        test    rbx, rbx
        jz      .new
        mov     rdx, rbx
        call    same_text
        jne     .new
.carry_on:
        mov     [RunOp], r8
        jmp     .out
.new:
        mov     ecx, OP_TEXT
        call    add_op
        mov     [rax + OP.P], rbx
        mov     rcx, [TextPos]
        mov     [rax + OP.Q], rcx
        sub     rax, [Ops + VEC.Ptr]
        mov     [RunOp], rax
.out:
        give    rbx
        ret

; ---------------------------------------------------------------------------
; span: the text RCX to RDX, with everything inside it: R8 = SF_ flags,
; R9 = a named character style ({red:...}), or 0. A named style wins over bold
; and italic, because InDesign gives a run of text only one character style.
; Calls itself for the text inside markers.
; ---------------------------------------------------------------------------
span:
        keep    rbx, rsi, rdi, r12, r13, r14, r15
        mov     rsi, rcx                ; RSI = where we are
        mov     rdi, rdx                ; RDI = the end
        mov     r12, r8
        mov     r13, r9
        mov     r14, r9                 ; R14 = the style of plain characters
        test    r9, r9
        jnz     .go
        mov     eax, r12d
        and     eax, SF_BOLD or SF_ITALIC
        jz      .go
        mov     r14, [StyleBold]
        cmp     eax, SF_BOLD
        je      .go
        mov     r14, [StyleItalic]
        cmp     eax, SF_ITALIC
        je      .go
        mov     r14, [StyleBoldItalic]
.go:
        mov     qword [RunOp], -1
.next:
        cmp     rsi, rdi
        jae     .done
        mov     al, [rsi]
        cmp     al, '*'
        je      .stars
        test    r12b, SF_LISTING
        jnz     .plain
        cmp     al, '\'
        je      .escape
        cmp     al, '`'
        je      .tick
        cmp     al, '{'
        je      .brace
        cmp     al, '['
        je      .bracket
.plain:
        mov     cl, [rsi]
        mov     rdx, r14
        call    put_char
        inc     rsi
        jmp     .next
.done:
        mov     qword [RunOp], -1
        give    rbx, rsi, rdi, r12, r13, r14, r15
        ret

.escape:
        lea     rax, [rsi + 1]
        cmp     rax, rdi
        jae     .plain
        mov     al, [rax]
        call    can_escape
        jnc     .plain
        mov     rcx, rsi
        mov     edx, 1
        mov     r8b, AT_MARKER
        call    mark
        inc     rsi
        jmp     .plain

; --- `code` and ``code with a ` in it`` ---
.tick:
        lea     rax, [rsi + 1]
        cmp     rax, rdi
        jae     .plain
        cmp     byte [rax], '`'
        jne     .one_tick
        lea     rbx, [rsi + 2]          ; look for the next pair
.pair:
        lea     rax, [rbx + 2]
        cmp     rax, rdi
        ja      .one_tick
        cmp     word [rbx], '``'
        je      .two_ticks
        inc     rbx
        jmp     .pair
.two_ticks:
        mov     r15d, 2
        jmp     .code
.one_tick:
        lea     rbx, [rsi + 1]
.single:
        cmp     rbx, rdi
        jae     .plain
        cmp     byte [rbx], '`'
        je      .one_found
        inc     rbx
        jmp     .single
.one_found:
        mov     r15d, 1
.code:                                  ; RSI = the opening, RBX = the closing,
        mov     rcx, rsi                ; R15 = how many ticks in each
        mov     rdx, r15
        mov     r8b, AT_MARKER
        call    mark
        mov     rcx, rbx
        mov     rdx, r15
        mov     r8b, AT_MARKER
        call    mark
        add     rsi, r15
        mov     rcx, rsi
        mov     rdx, rbx
        sub     rdx, rsi
        mov     r8b, AT_CODE
        call    mark
        mov     rdx, [StyleCode]
        mov     qword [RunOp], -1
        call    run_start
        push    rbx
        push    rbx
        cmp     r15d, 2                 ; one space just inside a pair goes
        jne     .code_char
        mov     rax, rbx
        sub     rax, rsi
        cmp     rax, 2
        jb      .code_char
        cmp     byte [rsi], ' '
        jne     .code_char
        cmp     byte [rbx - 1], ' '
        jne     .code_char
        inc     rsi
        dec     rbx
.code_char:
        cmp     rsi, rbx
        jae     .code_done
        mov     cl, [rsi]
        mov     rdx, [StyleCode]
        call    put_char
        inc     rsi
        jmp     .code_char
.code_done:
        pop     rbx
        pop     rbx
        lea     rsi, [rbx + r15]
        mov     qword [RunOp], -1
        jmp     .next

; --- *italic*, **bold**, ***both*** ---
.stars:
        mov     rbx, rsi
.star:
        cmp     rbx, rdi
        jae     .starred
        cmp     byte [rbx], '*'
        jne     .starred
        inc     rbx
        jmp     .star
.starred:                               ; RBX = after the stars
        mov     r15, rbx
        sub     r15, rsi                ; R15 = how many
        cmp     r15, 3
        ja      .just_stars
        test    r12b, SF_LISTING        ; in a listing only ** means anything
        jz      .star_ok
        cmp     r15, 2
        jne     .just_stars
.star_ok:
        cmp     rbx, rdi
        jae     .just_stars
        mov     al, [rbx]
        call    is_space
        jc      .just_stars
        mov     rcx, rbx
        mov     rdx, rdi
        mov     r8, r15
        mov     r9, r12
        call    find_stars
        jc      .just_stars
        push    rax                     ; (the closing ones)
        push    rax
        mov     rcx, rsi
        mov     rdx, r15
        mov     r8b, AT_MARKER
        call    mark
        mov     rcx, [rsp]
        mov     rdx, r15
        mov     r8b, AT_MARKER
        call    mark
        mov     r8d, SF_ITALIC          ; 1 = italic, 2 = bold, 3 = both
        cmp     r15d, 1
        je      .star_flags
        mov     r8d, SF_BOLD
        cmp     r15d, 2
        je      .star_flags
        mov     r8d, SF_BOLD or SF_ITALIC
.star_flags:
        or      r8, r12
        mov     rcx, rbx
        mov     rdx, [rsp]
        mov     r9, r13
        sub     rsp, 32
        call    span
        add     rsp, 32
        pop     rsi
        pop     rsi
        add     rsi, r15
        jmp     .next
.just_stars:
        mov     cl, '*'
        mov     rdx, r14
        call    put_char
        inc     rsi
        cmp     rsi, rbx
        jb      .just_stars
        jmp     .next

; --- {name:text}, {anchor:NAME}, {link:text|NAME} ---
.brace:
        mov     rcx, rsi
        mov     rdx, rdi
        call    brace_name              ; RAX = after its colon, StyleBuf = @name
        jc      .plain
        mov     rbx, rax                ; RBX = the text inside
        lea     rcx, [StyleBuf]
        lea     rdx, [t_anchor]
        call    same_text
        je      .anchor
        lea     rcx, [StyleBuf]
        lea     rdx, [t_link]
        call    same_text
        je      .link
        lea     rcx, [StyleBuf]
        call    cmd_find
        test    rax, rax
        jz      .no_style
        cmp     qword [rax + CMD.Kind], KIND_CHAR
        jne     .no_style
        mov     r15, [rax + CMD.Style]
        mov     rcx, rbx
        mov     rdx, rdi
        mov     r8d, '{' + '}' * 256
        call    find_close
        jc      .not_closed
        push    rax
        push    rax
        mov     rcx, rsi
        mov     rdx, rbx
        sub     rdx, rsi
        mov     r8b, AT_MARKER
        call    mark
        mov     rcx, [rsp]
        mov     edx, 1
        mov     r8b, AT_MARKER
        call    mark
        mov     rcx, rbx
        mov     rdx, [rsp]
        mov     r8, r12
        mov     r9, r15
        sub     rsp, 32
        call    span
        add     rsp, 32
        pop     rsi
        pop     rsi
        inc     rsi
        jmp     .next
.no_style:
        mov     rcx, rsi
        mov     rdx, rbx
        lea     rax, [t_no_style]
        lea     r9, [t_nothing]
        call    say_error
        jmp     .plain
.not_closed:
        mov     rcx, rsi
        mov     rdx, rbx
        lea     rax, [t_nothing]
        lea     r9, [t_no_brace]
        call    say_error
        jmp     .plain

.anchor:
        mov     rcx, rbx
        mov     rdx, rdi
        mov     r8d, '{' + '}' * 256
        call    find_close
        jc      .not_closed
        mov     r15, rax                ; R15 = the }
        mov     rcx, rbx
        mov     rdx, rax
        call    plain_text              ; RAX = its name, RDX = its length
        test    rdx, rdx
        jz      .no_anchor
        mov     rbx, rax
        call    anchor_add              ; is there one already?
        jnc     .new_anchor
        mov     [TextPos], rbx          ; (the name isn't needed)
        jmp     .anchored
.new_anchor:
        mov     ecx, OP_ANCHOR
        call    add_op
        mov     [rax + OP.P], rbx
.anchored:
        mov     rax, [CurLine]
        or      byte [rax + LI.Flags], LF_ANCHOR
        mov     rcx, rsi
        lea     rdx, [r15 + 1]
        sub     rdx, rsi
        mov     r8b, AT_NOTE
        call    mark
        lea     rsi, [r15 + 1]
        mov     qword [RunOp], -1
        jmp     .next
.no_anchor:
        mov     [TextPos], rax
        lea     rcx, [t_no_anchor]
        call    set_error
        jmp     .plain

.link:
        mov     rcx, rbx
        mov     rdx, rdi
        mov     r8d, '{' + '}' * 256
        call    find_close
        jc      .not_closed
        mov     r15, rax                ; R15 = the }
        mov     rcx, rbx
        mov     rdx, rax
        call    last_bar
        jc      .no_bar
        push    rax                     ; [RSP] = the |
        push    rax
        lea     rcx, [rax + 1]
        mov     rdx, r15
        sub     rsp, 32
        call    plain_text              ; RAX = its target
        add     rsp, 32
        test    rdx, rdx
        jz      .no_target
        mov     [rsp + 8], rax
        mov     rcx, rsi
        mov     rdx, rbx
        sub     rdx, rsi
        mov     r8b, AT_MARKER
        call    mark
        mov     rcx, [rsp]
        lea     rdx, [r15 + 1]
        sub     rdx, rcx
        mov     r8b, AT_NOTE
        call    mark
        sub     rsp, 32
        mov     ecx, OP_LINK
        call    add_op
        mov     rcx, [rsp + 40]
        mov     [rax + OP.P], rcx
        sub     rax, [Ops + VEC.Ptr]
        mov     [rsp + 40], rax         ; (the link's step, from here on)
        mov     rcx, rbx
        mov     rdx, [rsp + 32]
        xor     r8d, r8d
        mov     r8, r12
        mov     r9, r13
        movzx   eax, byte [NoteDepth]   ; (runs inside a link are joined)
        mov     [rsp + 32], rax
        mov     byte [NoteDepth], 0
        call    span
        mov     rax, [rsp + 32]
        mov     [NoteDepth], al
        mov     rcx, [rsp + 40]
        call    link_tidy
        lea     rcx, [Links]
        mov     edx, 16
        call    vec_room
        add     qword [Links + VEC.Used], 16
        mov     rcx, [rsp + 40]
        add     rcx, [Ops + VEC.Ptr]
        mov     rcx, [rcx + OP.P]
        mov     [rax], rcx
        mov     rcx, [CurNumber]
        mov     [rax + 8], rcx
        mov     ecx, OP_LINK_END
        call    add_op
        add     rsp, 32 + 16
        lea     rsi, [r15 + 1]
        mov     qword [RunOp], -1
        jmp     .next
.no_target:
        pop     rcx
        pop     rcx
        mov     [TextPos], rax
        lea     rcx, [t_no_target]
        call    set_error
        jmp     .plain
.no_bar:
        lea     rcx, [t_no_bar]
        call    set_error
        jmp     .plain

; --- [^footnote] and [#index entry; subentry] ---
.bracket:
        lea     rax, [rsi + 1]
        cmp     rax, rdi
        jae     .plain
        mov     al, [rax]
        cmp     al, '^'
        je      .note
        cmp     al, '#'
        jne     .plain
.note:
        lea     rcx, [rsi + 2]
        mov     rdx, rdi
        mov     r8d, '[' + ']' * 256
        call    find_close
        jnc     .note_closed
        lea     rcx, [t_no_note_end]
        cmp     byte [rsi + 1], '^'
        je      .note_open
        lea     rcx, [t_no_index_end]
.note_open:
        call    set_error
        jmp     .plain
.note_closed:
        mov     r15, rax                ; R15 = the ]
        cmp     byte [rsi + 1], '^'
        jne     .index
        mov     rcx, rsi
        mov     edx, 2
        mov     r8b, AT_NOTE
        call    mark
        mov     rcx, r15
        mov     edx, 1
        mov     r8b, AT_NOTE
        call    mark
        mov     ecx, OP_NOTE
        call    add_op
        inc     byte [NoteDepth]
        lea     rcx, [rsi + 2]
        mov     rdx, r15
        xor     r8d, r8d
        xor     r9d, r9d
        call    span
        dec     byte [NoteDepth]
        mov     ecx, OP_NOTE_END
        call    add_op
        lea     rsi, [r15 + 1]
        jmp     .next
.index:
        mov     rcx, rsi
        lea     rdx, [r15 + 1]
        sub     rdx, rsi
        mov     r8b, AT_NOTE
        call    mark
        lea     rcx, [rsi + 2]
        mov     rdx, r15
        call    plain_text
        mov     rbx, rax
        mov     rcx, rax
        call    index_levels            ; "Topic; sub" -> "Topic", 1, "sub"
        jc      .no_index
        mov     ecx, OP_INDEX
        call    add_op
        mov     [rax + OP.P], rbx
        lea     rsi, [r15 + 1]
        jmp     .next
.no_index:
        mov     [TextPos], rbx
        lea     rcx, [t_no_index]
        call    set_error
        lea     rsi, [r15 + 1]
        mov     qword [RunOp], -1
        jmp     .next

; can_escape: AL = a character. Carry set if \ in front of it means "just
; this character".
can_escape:
        push    rcx
        push    rdx
        lea     rcx, [t_escapable]
.next:
        mov     dl, [rcx]
        inc     rcx
        test    dl, dl
        jz      .done                   ; (TEST clears the carry flag)
        cmp     dl, al
        jne     .next
        stc
.done:
        pop     rdx
        pop     rcx
        ret

; ---------------------------------------------------------------------------
; plain_text: RCX to RDX = a name or an index entry. Copies it to the text
; being built, without the \ of its escapes and without spaces at its ends,
; and puts a 0 after it. Returns RAX = the copy, RDX = its length.
; ---------------------------------------------------------------------------
plain_text:
        mov     r8, [TextPos]
        mov     r9, r8                  ; R9 = where the next one goes
        mov     r10, r8                 ; R10 = after the last non-space
.next:
        cmp     rcx, rdx
        jae     .done
        mov     al, [rcx]
        inc     rcx
        cmp     al, '\'
        jne     .store
        cmp     rcx, rdx
        jae     .store
        mov     al, [rcx]
        call    can_escape
        mov     al, '\'
        jnc     .store
        mov     al, [rcx]
        inc     rcx
.store:
        call    is_space
        jnc     .solid
        cmp     r9, r8                  ; no spaces at the start
        je      .next
        mov     [r9], al
        inc     r9
        jmp     .next
.solid:
        mov     [r9], al
        inc     r9
        mov     r10, r9
        jmp     .next
.done:
        mov     byte [r10], 0
        lea     rax, [r10 + 1]
        mov     [TextPos], rax
        mov     rax, r8
        mov     rdx, r10
        sub     rdx, r8
        ret

; index_levels: RCX = an index entry. Changes "Topic; subtopic" in place into
; its levels, with a byte 1 between them. Carry set if there's nothing in it.
index_levels:
        mov     r8, rcx                 ; R8 = where the next one goes
        mov     r9, rcx
        mov     r10, rcx                ; R10 = this level's start
        mov     rdx, rcx                ; RDX = after its last non-space
.next:
        mov     al, [rcx]
        test    al, al
        jz      .last
        inc     rcx
        cmp     al, ';'
        je      .level
        call    is_space
        jnc     .solid
        cmp     r8, r10
        je      .next
        mov     [r8], al
        inc     r8
        jmp     .next
.solid:
        mov     [r8], al
        inc     r8
        mov     rdx, r8
        jmp     .next
.level:
        cmp     r8, r10                 ; (an empty level doesn't count)
        je      .next
        mov     byte [rdx], 1
        lea     r8, [rdx + 1]
        mov     r10, r8
        mov     rdx, r8
        jmp     .next
.last:
        cmp     r8, r10
        jne     .end
        cmp     r10, r9
        je      .none
        dec     rdx                     ; ended with a ; so take the 1 off
.end:
        mov     byte [rdx], 0
        clc
        ret
.none:
        stc
        ret

; ---------------------------------------------------------------------------
; find_stars: the closing stars. RCX = where to look from, RDX = the end,
; R8 = how many stars, R9 = SF_ flags. They must come right after something
; that isn't a space, and not inside `code`. Returns RAX; carry set if there
; are none.
; ---------------------------------------------------------------------------
find_stars:
        keep    rbx
.next:
        cmp     rcx, rdx
        jae     .none
        mov     al, [rcx]
        test    r9b, SF_LISTING
        jnz     .star
        cmp     al, '\'
        jne     .not_slash
        add     rcx, 2
        jmp     .next
.not_slash:
        cmp     al, '`'
        jne     .star
        lea     rbx, [rcx + 1]          ; skip over `code`
.tick:
        cmp     rbx, rdx
        jae     .step
        cmp     byte [rbx], '`'
        je      .ticked
        inc     rbx
        jmp     .tick
.ticked:
        lea     rcx, [rbx + 1]
        jmp     .next
.star:
        cmp     al, '*'
        jne     .step
        mov     rbx, rcx
.run:
        cmp     rbx, rdx
        jae     .ran
        cmp     byte [rbx], '*'
        jne     .ran
        inc     rbx
        jmp     .run
.ran:
        sub     rbx, rcx                ; RBX = how many there are here
        mov     al, [rcx - 1]
        call    is_space
        jc      .skip
        cmp     rbx, r8
        je      .here
        jb      .skip
        cmp     r8, 3                   ; a longer run closes a shorter one
        jae     .skip
        lea     rax, [rcx + rbx]
        sub     rax, r8
        clc
        jmp     .out
.skip:
        add     rcx, rbx
        jmp     .next
.step:
        inc     rcx
        jmp     .next
.here:
        mov     rax, rcx
        clc
        jmp     .out
.none:
        stc
.out:
        give    rbx
        ret

; find_close: the closing bracket. RCX = where to look from, RDX = the end,
; R8 = the opening character + the closing one * 256. Skips pairs inside and
; anything after a \. Returns RAX; carry set if there isn't one.
find_close:
        mov     r9d, r8d
        shr     r9d, 8
        xor     r10d, r10d              ; R10 = how deep
.next:
        cmp     rcx, rdx
        jae     .none
        mov     al, [rcx]
        cmp     al, '\'
        je      .slash
        cmp     al, r8b
        je      .deeper
        cmp     al, r9b
        je      .close
        inc     rcx
        jmp     .next
.slash:
        add     rcx, 2
        jmp     .next
.deeper:
        inc     r10d
        inc     rcx
        jmp     .next
.close:
        test    r10d, r10d
        jz      .here
        dec     r10d
        inc     rcx
        jmp     .next
.here:
        mov     rax, rcx
        clc
        ret
.none:
        stc
        ret

; last_bar: the last | from RCX to RDX that isn't inside braces or after a \.
; Returns RAX; carry set if there isn't one.
last_bar:
        xor     eax, eax
        xor     r8d, r8d
.next:
        cmp     rcx, rdx
        jae     .done
        cmp     byte [rcx], '\'
        jne     .open
        add     rcx, 2
        jmp     .next
.open:
        cmp     byte [rcx], '{'
        jne     .close
        inc     r8d
.close:
        cmp     byte [rcx], '}'
        jne     .bar
        dec     r8d
.bar:
        cmp     byte [rcx], '|'
        jne     .step
        test    r8d, r8d
        jnz     .step
        mov     rax, rcx
.step:
        inc     rcx
        jmp     .next
.done:
        cmp     rax, 1                  ; (carry set if it's 0)
        ret

; brace_name: RCX = a {, RDX = the end. If it's {name: puts @name, in small
; letters, in StyleBuf and returns RAX = after the colon. Otherwise carry set.
brace_name:
        lea     r8, [StyleBuf]
        mov     byte [r8], '@'
        mov     r9d, 1
        inc     rcx
.next:
        cmp     rcx, rdx
        jae     .no
        mov     al, [rcx]
        inc     rcx
        cmp     al, ':'
        je      .colon
        cmp     al, 'a'
        jb      .not_small
        cmp     al, 'z'
        jbe     .store
        jmp     .no
.not_small:
        cmp     al, 'A'
        jb      .not_big
        cmp     al, 'Z'
        ja      .under
        add     al, 32
        jmp     .store
.under:
        cmp     al, '_'
        jne     .no
        jmp     .inside
.not_big:
        cmp     al, '-'
        je      .inside
        cmp     al, '0'
        jb      .no
        cmp     al, '9'
        ja      .no
.inside:
        cmp     r9d, 1                  ; it must start with a letter
        je      .no
.store:
        cmp     r9d, NAME_MAX
        jae     .no
        mov     [r8 + r9], al
        inc     r9d
        jmp     .next
.colon:
        cmp     r9d, 1
        je      .no
        mov     byte [r8 + r9], 0
        mov     rax, rcx
        clc
        ret
.no:
        stc
        ret

; ---------------------------------------------------------------------------
; link_tidy: RCX = an OP_LINK, as a distance into Ops; its text has just been
; added. Only text can be in a link: take anything else out, and say so.
; ---------------------------------------------------------------------------
link_tidy:
        keep    rbx, rsi, rdi
        lea     rsi, [rcx + OP_SIZE]    ; RSI = the step to look at
        mov     rdi, rsi                ; RDI = where it goes
        mov     rbx, rsi
        xor     r8d, r8d                ; R8 = how deep in a footnote or link
.next:
        cmp     rsi, [Ops + VEC.Used]
        jae     .done
        mov     rax, [Ops + VEC.Ptr]
        lea     rcx, [rax + rsi]
        lea     rdx, [rax + rdi]
        add     rsi, OP_SIZE
        mov     eax, [rcx + OP.Type]
        cmp     eax, OP_NOTE
        je      .in
        cmp     eax, OP_LINK
        je      .in
        cmp     eax, OP_NOTE_END
        je      .end
        cmp     eax, OP_LINK_END
        je      .end
        cmp     eax, OP_TEXT
        jne     .next
        test    r8d, r8d
        jnz     .next
        add     rdi, OP_SIZE
        movups  xmm0, [rcx]
        movups  xmm1, [rcx + 16]
        movups  [rdx], xmm0
        movups  [rdx + 16], xmm1
        jmp     .next
.in:
        inc     r8d
        jmp     .next
.end:
        dec     r8d
        jmp     .next
.done:
        cmp     rdi, [Ops + VEC.Used]
        je      .all_text
        mov     [Ops + VEC.Used], rdi
        lea     rcx, [t_link_text]
        call    set_error
.all_text:
        cmp     rdi, rbx
        jne     .out
        lea     rcx, [t_link_empty]
        call    set_error
.out:
        mov     qword [RunOp], -1
        give    rbx, rsi, rdi
        ret

; ---------------------------------------------------------------------------
; split_cells: the table row RSI to RDI. A | splits it, but not after a \ and
; not inside {name:...}. A | at the very start or the very end is only for
; looks. Adds an OP_CELL and the text for each cell. Returns RAX = how many.
; ---------------------------------------------------------------------------
split_cells:
        keep    rbx, rsi, rdi, r12, r13, r14
.lead:                                  ; (the row isn't blank)
        mov     al, [rsi]
        call    is_space
        jnc     .trail
        inc     rsi
        jmp     .lead
.trail:
        mov     al, [rdi - 1]
        call    is_space
        jnc     .trimmed
        dec     rdi
        jmp     .trail
.trimmed:
        xor     ebx, ebx                ; RBX = how many cuts
        xor     r12d, r12d              ; R12 = how deep in braces
        mov     r13, rsi
.next:
        cmp     r13, rdi
        jae     .cut
        mov     al, [r13]
        cmp     al, '\'
        je      .slash
        cmp     al, '{'
        je      .open
        cmp     al, '}'
        je      .close
        cmp     al, '|'
        jne     .step
        test    r12d, r12d
        jnz     .step
        cmp     ebx, CUTS_MAX
        jae     .step
        lea     rax, [Cuts]
        mov     [rax + rbx*8], r13
        inc     ebx
        mov     rcx, r13
        mov     edx, 1
        mov     r8b, AT_MARKER
        call    mark
        jmp     .step
.slash:
        add     r13, 2
        jmp     .next
.open:
        mov     rcx, r13
        mov     rdx, rdi
        call    brace_name
        jc      .step
        inc     r12d
        jmp     .step
.close:
        test    r12d, r12d
        jz      .step
        dec     r12d
.step:
        inc     r13
        jmp     .next
.cut:
        lea     rax, [Cuts]
        xor     r12d, r12d              ; R12 = the next cut
        test    ebx, ebx
        jz      .cells
        cmp     [rax], rsi              ; a | at the very start
        jne     .last
        inc     rsi
        inc     r12d
.last:
        cmp     r12d, ebx
        jae     .cells
        lea     rcx, [rdi - 1]          ; a | at the very end
        cmp     [rax + rbx*8 - 8], rcx
        jne     .cells
        dec     rdi
        dec     ebx
.cells:
        xor     r14d, r14d              ; R14 = how many cells so far
.cell:
        mov     r13, rdi                ; R13 = this cell's end
        cmp     r12d, ebx
        jae     .cell_end
        lea     rax, [Cuts]
        mov     r13, [rax + r12*8]
.cell_end:
        mov     ecx, OP_CELL
        call    add_op
        inc     r14d
        mov     rcx, rsi                ; without the spaces round it
        mov     rdx, r13
.cell_lead:
        cmp     rcx, rdx
        jae     .cell_text
        mov     al, [rcx]
        call    is_space
        jnc     .cell_trail
        inc     rcx
        jmp     .cell_lead
.cell_trail:
        mov     al, [rdx - 1]
        call    is_space
        jnc     .cell_text
        dec     rdx
        jmp     .cell_trail
.cell_text:
        xor     r8d, r8d
        xor     r9d, r9d
        call    span
        lea     rsi, [r13 + 1]
        inc     r12d
        cmp     r12d, ebx
        jbe     .cell
        mov     eax, r14d
        give    rbx, rsi, rdi, r12, r13, r14
        ret

; ---------------------------------------------------------------------------
; Anchors. Anchors holds one 24-byte entry for each: its name, the line it's
; on, and the number (from 1) of the next one in the same hash chain.
; AnchorHash holds the first in each chain, so finding one among thousands
; doesn't mean looking at them all.
;
; anchor_find: RCX = a name, RDX = a vec of entries, R8 = its hash chains.
; Returns RAX = the entry, or 0.
; anchor_add: RAX = the name of an anchor on the line being read. Adds it.
; Carry set (and the line has a problem) if there's one with that name.
; ---------------------------------------------------------------------------
AN.Name         = 0
AN.Line         = 8                     ; (in another manuscript: its file name)
AN.Next         = 16
AN_SIZE         = 24

; hash_name: RCX = a name. Returns EAX = its chain's number.
hash_name:
        mov     eax, 5381
.next:
        movzx   r9d, byte [rcx]
        test    r9d, r9d
        jz      .done
        inc     rcx
        imul    eax, eax, 33
        xor     eax, r9d
        jmp     .next
.done:
        mov     r9d, eax
        shr     r9d, 12
        xor     eax, r9d
        and     eax, HASH_SIZE - 1
        ret

anchor_find:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        mov     rdi, rdx
        call    hash_name
        mov     ebx, [r8 + rax*4]
.next:
        test    ebx, ebx
        jz      .none
        dec     ebx
        imul    rbx, rbx, AN_SIZE
        add     rbx, [rdi + VEC.Ptr]
        mov     rcx, [rbx + AN.Name]
        mov     rdx, rsi
        call    same_text
        je      .found
        mov     ebx, [rbx + AN.Next]
        jmp     .next
.found:
        mov     rax, rbx
        jmp     .out
.none:
        xor     eax, eax
.out:
        give    rbx, rsi, rdi
        ret

; hash_add: RCX = a name, RDX = a vec of entries, R8 = its hash chains, R9 =
; the entry's AN.Line. Adds it.
hash_add:
        keep    rbx, rsi, rdi, r12
        mov     rsi, rcx
        mov     rdi, rdx
        mov     rbx, r8
        mov     r12, r9
        mov     rcx, rdx
        mov     edx, AN_SIZE
        call    vec_room
        add     qword [rdi + VEC.Used], AN_SIZE
        mov     [rax + AN.Name], rsi
        mov     [rax + AN.Line], r12
        mov     r8, rax
        mov     rcx, rsi
        call    hash_name
        lea     rcx, [rbx + rax*4]
        mov     eax, [rcx]
        mov     [r8 + AN.Next], rax
        mov     r10, rcx
        mov     rax, [rdi + VEC.Used]
        xor     edx, edx
        mov     r9d, AN_SIZE
        div     r9
        mov     [r10], eax              ; its number, counting from 1
        give    rbx, rsi, rdi, r12
        ret

anchor_add:
        keep    rbx, rsi
        mov     rsi, rax
        mov     rcx, rax
        lea     rdx, [Anchors]
        lea     r8, [AnchorHash]
        call    anchor_find
        test    rax, rax
        jnz     .twice
        mov     rcx, rsi
        lea     rdx, [Anchors]
        lea     r8, [AnchorHash]
        mov     r9, [CurNumber]
        call    hash_add
        clc
        jmp     .out
.twice:
        mov     rcx, [rax + AN.Line]
        inc     rcx
        lea     rdx, [AnchorMsg + 20]   ; " is already on line " and the number
        xor     r8d, r8d
        call    num_to_dec
        mov     rcx, rsi
        call    str_len
        mov     rcx, rsi
        lea     rdx, [rsi + rax]
        lea     rax, [t_anchor_a]
        lea     r9, [AnchorMsg]
        call    say_error
        stc
.out:
        give    rbx, rsi
        ret
AnchorMsg       db      ' is already on line '
                rb      28

; ---------------------------------------------------------------------------
; check_links: every link must lead somewhere: to an anchor in this
; manuscript or in another .SPW file in its folder. (The folder is only read
; once, the first time a link needs it, and again before an export or a
; check.)
; ---------------------------------------------------------------------------
check_links:
        keep    rbx, rsi
        xor     ebx, ebx
.next:
        cmp     rbx, [Links + VEC.Used]
        jae     .out
        mov     rsi, [Links + VEC.Ptr]
        add     rsi, rbx
        add     rbx, 16
        mov     rcx, [rsi]
        lea     rdx, [Anchors]
        lea     r8, [AnchorHash]
        call    anchor_find
        test    rax, rax
        jnz     .next
        cmp     byte [FolderRead], 0
        jne     .other
        call    read_folder
.other:
        mov     rcx, [rsi]
        lea     rdx, [Others]
        lea     r8, [OtherHash]
        call    anchor_find
        test    rax, rax
        jnz     .next
        mov     rax, [rsi + 8]
        shl     rax, 5
        add     rax, [Lines + VEC.Ptr]
        mov     [CurLine], rax
        mov     rcx, [rsi]
        call    str_len
        mov     rcx, [rsi]
        lea     rdx, [rcx + rax]
        lea     rax, [t_target_a]
        lea     r9, [t_target_b]
        call    say_error
        jmp     .next
.out:
        give    rbx, rsi
        ret

; ---------------------------------------------------------------------------
; read_folder: find the anchors in the other .SPW files beside this one, in
; the order of the files' names.
; ---------------------------------------------------------------------------
read_folder:
        keep    rbx, rsi, rdi, r12
        mov     byte [FolderRead], 1
        mov     qword [Others + VEC.Used], 0
        lea     rdi, [OtherHash]
        xor     eax, eax
        mov     ecx, HASH_SIZE / 2
        rep     stosq
        mov     qword [Names + VEC.Used], 0
        lea     rcx, [PathBuf]
        lea     rdx, [FileName]
        call    folder_of
        cmp     byte [PathBuf], 0       ; no folder: the working prefix
        jne     .open
        dos     DOS_GETPREFIX, PREFIX_WORK, addr PathBuf
        jc      .out
.open:
        dos     DOS_OPENDIR, addr PathBuf
        jc      .out
        mov     r12, rax
.entry:
        dos     DOS_READDIR, r12, addr DirRec
        jc      .closed
        test    dword [DirRec + FI.Attr], FILE_DIRECTORY
        jnz     .entry
        lea     rcx, [DirRec + FI.Name]
        call    str_len
        cmp     rax, 5
        jb      .entry
        mov     rsi, rax
        lea     rcx, [DirRec + FI.Name]
        lea     rcx, [rcx + rax - 4]
        lea     rdx, [t_spw]
        call    str_compare
        test    eax, eax
        jnz     .entry
        lea     rcx, [FileName]         ; not this manuscript itself
        call    name_part
        mov     rcx, rax
        lea     rdx, [DirRec + FI.Name]
        call    str_compare
        test    eax, eax
        jz      .entry
        lea     rdx, [rsi + 1]          ; keep its name for good: the anchors
        dos     DOS_ALLOC, rdx          ; point to it
        jc      .closed
        mov     rdi, rax
        mov     rcx, rax
        lea     rdx, [DirRec + FI.Name]
        call    str_copy
        ; Into the list, in order.
        lea     rcx, [Names]
        mov     edx, 8
        call    vec_room
        add     qword [Names + VEC.Used], 8
        mov     rbx, rax
.sort:
        cmp     rbx, [Names + VEC.Ptr]
        je      .sorted
        mov     rcx, [rbx - 8]
        mov     rdx, rdi
        call    str_compare
        test    eax, eax
        jle     .sorted
        mov     rax, [rbx - 8]
        mov     [rbx], rax
        sub     rbx, 8
        jmp     .sort
.sorted:
        mov     [rbx], rdi
        jmp     .entry
.closed:
        dos     DOS_CLOSE, r12
        xor     ebx, ebx
.file:
        cmp     rbx, [Names + VEC.Used]
        jae     .out
        mov     rsi, [Names + VEC.Ptr]
        mov     rsi, [rsi + rbx]
        add     rbx, 8
        lea     rcx, [PathBuf]
        lea     rdx, [FileName]
        call    folder_of
        mov     rcx, rax
        mov     rdx, rsi
        call    path_add
        lea     rcx, [PathBuf]
        call    read_whole
        jc      .file
        mov     rcx, rax
        mov     rdi, rax
        movzx   r12d, byte [SawCr]
        call    to_text
        mov     [SawCr], r12b
        mov     rcx, rdi
        lea     rdx, [rdi + rax]
        mov     r8, rsi
        call    scan_anchors            ; (its text stays in memory, because
        jmp     .file                   ; the names point into it)
.out:
        give    rbx, rsi, rdi, r12
        ret

; name_part: RCX = a pathname. Returns RAX = what comes after its last /.
name_part:
        mov     rax, rcx
.next:
        mov     dl, [rcx]
        inc     rcx
        test    dl, dl
        jz      .done
        cmp     dl, '/'
        jne     .next
        mov     rax, rcx
        jmp     .next
.done:
        ret

; scan_anchors: the {anchor:NAME}s in the text RCX to RDX; R8 = its file's
; name. The first anchor with a name is the one that counts.
scan_anchors:
        keep    rbx, rsi, rdi, r12
        mov     rsi, rcx
        mov     rdi, rdx
        mov     r12, r8
        mov     byte [rdi], 0
.next:
        cmp     rsi, rdi
        jae     .out
        mov     al, [rsi]
        inc     rsi
        cmp     al, '\'
        je      .slash
        cmp     al, '{'
        jne     .next
        lea     rcx, [rsi - 1]
        mov     rdx, rdi
        call    brace_name
        jc      .next
        mov     rbx, rax
        lea     rcx, [StyleBuf]
        lea     rdx, [t_anchor]
        call    same_text
        jne     .next
        mov     rcx, rbx
        mov     rdx, rbx                ; it must end on the same line
.same_line:
        cmp     byte [rdx], 10
        je      .line_end
        inc     rdx
        cmp     rdx, rdi
        jb      .same_line
.line_end:
        mov     r8d, 1 + '}' * 256
        call    find_close
        jc      .next
        mov     rsi, rax
        mov     r8, [TextPos]           ; take the name out in place: it only
        push    r8                      ; gets shorter
        push    r8
        mov     [TextPos], rbx
        mov     rcx, rbx
        mov     rdx, rax
        sub     rsp, 32
        call    plain_text
        add     rsp, 32
        pop     r8
        pop     r8
        mov     [TextPos], r8
        test    rdx, rdx
        jz      .next
        mov     rbx, rax
        inc     rsi
        mov     rcx, rbx
        lea     rdx, [Others]
        lea     r8, [OtherHash]
        call    anchor_find
        test    rax, rax
        jnz     .next
        mov     rcx, rbx
        lea     rdx, [Others]
        lea     r8, [OtherHash]
        mov     r9, r12
        call    hash_add
        jmp     .next
.slash:
        inc     rsi
        jmp     .next
.out:
        give    rbx, rsi, rdi, r12
        ret

NAME_MAX        = 120
t_escapable     db      '\*`[]|.#^{}', 0
t_comment       db      'comment', 0
t_table         db      'table', 0
t_stylesheet    db      'stylesheet', 0
t_query         db      '?', 0
t_end_label     db      'end', 0
t_page_break    db      'page break', 0
t_end           db      '.END', 0
t_pb            db      '.PB', 0
t_fig           db      '.FIG', 0
t_fh            db      '.FH', 0
t_nohead        db      'NOHEAD', 0
t_sheet_a       db      '.STYLESHEET', 0
t_sheet_b       db      '.STYLESET', 0
t_anchor        db      '@anchor', 0
t_link          db      '@link', 0
t_spw           db      '.SPW', 0
t_s_tabletext   db      'table text', 0
t_s_figure      db      'figure header', 0
t_figure_a      db      '[Figure: ', 0
t_no_rows       db      'table has no rows', 0
t_sheet_first   db      '.STYLESHEET must be the first line of the manuscript', 0
t_unknown_a     db      'unknown command ', 0
t_unknown_b     db      ' (treated as plain text)', 0
t_ignored_a     db      'text after ', 0
t_ignored_b     db      ' is ignored', 0
t_only_nohead   db      'the only option for .TABLE is nohead', 0
t_not_built_in  db      'not a built-in command: use the kind para in the stylesheet', 0
t_stray_end     db      '.END without a block to end', 0
t_no_figure     db      '.FIG needs a file name', 0
t_no_end        db      ' has no .END', 0
t_no_text       db      ' has no text after it', 0
t_no_style      db      'unknown character style ', 0
t_no_brace      db      ' has no closing }', 0
t_no_anchor     db      '{anchor: needs a name, such as {anchor:PEN 230.010}', 0
t_no_bar        db      '{link: needs |target after its text, such as {link:230.020|PEN 230.020}', 0
t_no_target     db      '{link: has no target after the |', 0
t_link_text     db      'link text can hold only text and text styles', 0
t_link_empty    db      '{link: has no text before the |', 0
t_no_note_end   db      'footnote [^ has no closing ]', 0
t_no_index_end  db      'index entry [# has no closing ]', 0
t_no_index      db      'empty index entry', 0
t_anchor_a      db      'anchor ', 0
t_target_a      db      'link target ', 0
t_target_b      db      ' isn''t an anchor in this manuscript or another in its folder', 0
t_many          db      'there are too many problems to describe: fix some first', 0
