; ===========================================================================
; SP-DOS - programs\spwrite\format.asm
;
; SPWRITE: the formatted view, the manuscript laid out as lines of text.
;
;   render          follow the steps in Ops and lay them out
;   write_lines     write the result as a text file (SPWRITE -T)
;   export_text     write the words alone, one line per paragraph (SPWRITE -S)
;
; A cell is a character and its color, 16 bits, as on a PC's text screen.
; The text of a paragraph is collected in Para first, then cut into lines,
; which go in VCells. VLines says where each line starts.
; ===========================================================================

VL.Start        = 0                     ; its first cell, as a distance in VCells
VL.Len          = 8                     ; how many cells
VL.Source       = 12                    ; the manuscript line it comes from
VL_SIZE         = 16

; The colors of the formatted view.
FC_TEXT         = 0x07
FC_HEAD1        = 0x0E                  ; yellow
FC_HEAD2        = 0x0B                  ; light cyan
FC_HEAD3        = 0x0F                  ; white
FC_BOLD         = 0x0F
FC_ITALIC       = 0x0D                  ; light magenta
FC_CODE         = 0x0A                  ; light green
FC_LINK         = 0x0B
FC_NOTE         = 0x03                  ; cyan
FC_RULE         = 0x08                  ; dark grey

; How a paragraph looks, by its command.
LOOK_BODY       = 0
LOOK_H1         = 1
LOOK_H2         = 2
LOOK_H3         = 3
LOOK_BULLET     = 4
LOOK_NUMBER     = 5
LOOK_FIRST      = 6                     ; the first item of a numbered list
LOOK_QUOTE      = 7
LOOK_NOTE       = 8
LOOK_CODE       = 9
LOOK_BOX        = 10
LOOK_TABLE      = 11
LookNames       db      '.H1', 0, LOOK_H1, '.CH', 0, LOOK_H1, '.H2', 0, LOOK_H2
                db      '.H3', 0, LOOK_H3, '.H4', 0, LOOK_H3, '.FH', 0, LOOK_H3
                db      '.CN', 0, LOOK_H3
                db      '.BL', 0, LOOK_BULLET, '.NL', 0, LOOK_NUMBER
                db      '.NL1', 0, LOOK_FIRST, '.BQ', 0, LOOK_QUOTE
                db      '.NOTE', 0, LOOK_NOTE, 0

; ---------------------------------------------------------------------------
; render: RCX = how many columns there are. Carry set if there isn't the
; memory for it.
; ---------------------------------------------------------------------------
render:
        keep    rbx, rsi, rdi, r12, r13, r14, r15
        mov     [VWidth], rcx
        lea     rax, [.no_memory]
        mov     [CatchRip], rax
        mov     [CatchRsp], rsp
        mov     qword [VLines + VEC.Used], 0
        mov     qword [VCells + VEC.Used], 0
        mov     qword [NoteOps + VEC.Used], 0
        mov     qword [LastLook], -1
        mov     qword [ItemNumber], 0
        xor     esi, esi                ; RSI = the step, as a distance into Ops
.step:
        mov     rbx, [Ops + VEC.Ptr]
        add     rbx, rsi                ; RBX = the step itself
        mov     eax, [rbx + OP.Type]
        cmp     eax, OP_PARA
        je      .para
        cmp     eax, OP_TABLE
        je      .table
        cmp     eax, OP_END
        je      .notes
        add     rsi, OP_SIZE            ; (nothing else starts a block)
        jmp     .step

.para:
        mov     rax, [rbx + OP.N]
        mov     [VSource], eax
        mov     rcx, [rbx + OP.Q]
        call    look_of
        mov     r12, rax                ; R12 = its look
        mov     rcx, rax
        call    gap_before
        mov     qword [Para + VEC.Used], 0
        lea     rax, [.look_colors]
        movzx   eax, byte [rax + r12]
        mov     [BaseColor], al
        add     rsi, OP_SIZE
        mov     rcx, rsi
        call    collect                 ; its text -> Para
        mov     rsi, rax
        lea     rax, [.look_indents]
        movzx   r13d, byte [rax + r12]  ; R13 = its indent
        cmp     byte [Straight], 0
        je      .indented
        xor     r13d, r13d
.indented:
        cmp     r12, LOOK_CODE
        je      .code
        cmp     r12, LOOK_BULLET
        je      .bullet
        cmp     r12, LOOK_NUMBER
        je      .number
        cmp     r12, LOOK_FIRST
        je      .first
        mov     rcx, r13
        mov     rdx, r13
        xor     r8d, r8d
        cmp     r12, LOOK_QUOTE
        jne     .wrap
        mov     r8d, 4                  ; (a quote stays away from the right)
.wrap:
        call    wrap_para
        cmp     byte [Straight], 0
        jne     .step
        ; The two biggest headings get a line under them.
        mov     r14b, '='
        cmp     r12, LOOK_H1
        je      .underline
        mov     r14b, '-'
        cmp     r12, LOOK_H2
        jne     .step
.underline:
        mov     r13, [Para + VEC.Used]
        shr     r13, 1
        cmp     r13, [VWidth]
        jbe     .under
        mov     r13, [VWidth]
.under:
        call    line_begin
.under_next:
        test    r13, r13
        jz      .under_done
        mov     al, r14b
        mov     ah, [BaseColor]
        call    cell_put
        dec     r13
        jmp     .under_next
.under_done:
        call    line_finish
        jmp     .step

.bullet:
        mov     byte [Mark], 0x95       ; a bullet (the screen shows *)
        mov     byte [Mark + 1], 0
        mov     ecx, 2
        mov     edx, 4
        xor     r8d, r8d
        cmp     byte [Straight], 0
        je      .wrap
        mov     byte [Mark], '*'
        xor     ecx, ecx
        xor     edx, edx
        jmp     .wrap
.first:
        mov     qword [ItemNumber], 0
.number:
        inc     qword [ItemNumber]
        mov     rcx, [ItemNumber]
        lea     rdx, [Mark]
        xor     r8d, r8d
        call    num_to_dec
        lea     rdx, [Mark]
        mov     word [rdx + rax], '.'
        mov     ecx, 1
        cmp     rax, 2
        jb      .number_wrap
        xor     ecx, ecx
.number_wrap:
        mov     edx, 4
        cmp     byte [Straight], 0
        je      .number_indent
        xor     ecx, ecx
        xor     edx, edx
.number_indent:
        xor     r8d, r8d
        jmp     .wrap

; A line of a listing isn't wrapped, but it can't run off the screen either.
.code:
        mov     r14, [Para + VEC.Used]
        shr     r14, 1                  ; R14 = how many cells
        xor     ebx, ebx                ; RBX = the next one
.code_line:
        call    line_begin
        test    r14, r14                ; (an empty line stays empty)
        jz      .code_done
        mov     ecx, r13d
        call    cells_space
        mov     r15, [VWidth]
        sub     r15, 4
.code_cell:
        cmp     rbx, r14
        jae     .code_done
        test    r15, r15
        jz      .code_more
        mov     rax, [Para + VEC.Ptr]
        mov     ax, [rax + rbx*2]
        call    cell_put
        inc     rbx
        dec     r15
        jmp     .code_cell
.code_more:
        call    line_finish
        jmp     .code_line
.code_done:
        call    line_finish
        jmp     .step

.table:
        mov     rax, [rbx + OP.N]
        mov     [VSource], eax
        mov     ecx, LOOK_TABLE
        call    gap_before
        mov     rcx, rsi
        call    lay_table
        mov     rsi, rax
        jmp     .step

; The footnotes go at the end, numbered.
.notes:
        cmp     qword [NoteOps + VEC.Used], 0
        je      .done
        mov     ecx, LOOK_TABLE         ; (an empty line)
        call    gap_before
        call    line_begin
        lea     r12, [t_notes]
.notes_head:
        mov     al, [r12]
        test    al, al
        jz      .notes_headed
        mov     ah, FC_HEAD3
        call    cell_put
        inc     r12
        jmp     .notes_head
.notes_headed:
        call    line_finish
        xor     r12d, r12d
.note:
        mov     rax, r12
        shl     rax, 3
        cmp     rax, [NoteOps + VEC.Used]
        jae     .done
        mov     rsi, [NoteOps + VEC.Ptr]
        mov     rsi, [rsi + rax]
        inc     r12
        mov     byte [Mark], '['
        mov     rcx, r12
        lea     rdx, [Mark + 1]
        xor     r8d, r8d
        call    num_to_dec
        lea     rdx, [Mark + 1]
        mov     word [rdx + rax], ']'
        mov     qword [Para + VEC.Used], 0
        mov     byte [BaseColor], FC_TEXT
        mov     rcx, rsi
        call    collect
        xor     ecx, ecx
        mov     edx, 5
        cmp     byte [Straight], 0
        je      .note_wrap
        xor     edx, edx
.note_wrap:
        xor     r8d, r8d
        call    wrap_para
        jmp     .note
.done:
        clc
        jmp     .out
.no_memory:
        mov     qword [VLines + VEC.Used], 0
        stc
.out:
        give    rbx, rsi, rdi, r12, r13, r14, r15
        ret

; By LOOK_ number: the color of plain text, and the indent.
.look_colors    db      FC_TEXT, FC_HEAD1, FC_HEAD2, FC_HEAD3, FC_TEXT, FC_TEXT
                db      FC_TEXT, FC_TEXT, FC_TEXT, FC_CODE, FC_TEXT, FC_TEXT
.look_indents   db      0, 0, 0, 0, 4, 4, 4, 4, 4, 4, 4, 0

; look_of: RCX = a command's name. Returns RAX = its LOOK_ number.
look_of:
        keep    rbx, rsi
        mov     rbx, rcx
        lea     rsi, [LookNames]
.next:
        cmp     byte [rsi], 0
        je      .by_kind
        mov     rcx, rsi
        call    str_len
        add     rax, rsi                ; RAX = its 0; the number comes after
        push    rax
        push    rax
        mov     rcx, rsi
        mov     rdx, rbx
        call    same_text
        pop     rax
        pop     rax
        je      .found
        lea     rsi, [rax + 2]
        jmp     .next
.found:
        movzx   eax, byte [rax + 1]
        jmp     .out
.by_kind:
        mov     rcx, rbx                ; (.CODE and .BOX, and any others of
        call    cmd_find                ; their kinds from a stylesheet)
        test    rax, rax
        jz      .body
        mov     rcx, [rax + CMD.Kind]
        mov     eax, LOOK_CODE
        cmp     rcx, KIND_CODE
        je      .out
        mov     eax, LOOK_BOX
        cmp     rcx, KIND_BLOCK
        je      .out
.body:
        xor     eax, eax
.out:
        give    rbx, rsi
        ret

; ---------------------------------------------------------------------------
; gap_before: RCX = the look of the paragraph that comes next. Puts in an
; empty line, except at the very start and between the lines of a listing or
; the items of a list.
; ---------------------------------------------------------------------------
gap_before:
        mov     rax, [LastLook]
        mov     [LastLook], rcx
        mov     byte [Mark], 0
        cmp     rax, -1
        je      .none
        cmp     rcx, LOOK_CODE
        jne     .list
        cmp     rax, LOOK_CODE
        je      .none
.list:
        lea     rdx, [rcx - LOOK_BULLET]
        cmp     rdx, LOOK_FIRST - LOOK_BULLET
        ja      .gap
        sub     rax, LOOK_BULLET
        cmp     rax, LOOK_FIRST - LOOK_BULLET
        jbe     .none
.gap:
        sub     rsp, 40
        call    line_begin
        call    line_finish
        add     rsp, 40
.none:
        ret

; ---------------------------------------------------------------------------
; collect: RCX = a step, as a distance into Ops. Adds the text from there on
; to Para, up to the end of the paragraph, cell or footnote. Returns RAX = the
; step that ended it.
; ---------------------------------------------------------------------------
collect:
        keep    rbx, rsi, rdi, r12, r13
        mov     rsi, rcx
        xor     r13d, r13d              ; R13 = 1 inside a link
.step:
        mov     rbx, [Ops + VEC.Ptr]
        add     rbx, rsi
        mov     eax, [rbx + OP.Type]
        cmp     eax, OP_TEXT
        je      .text
        cmp     eax, OP_NOTE
        je      .note
        cmp     eax, OP_LINK
        je      .link
        cmp     eax, OP_LINK_END
        je      .link_end
        cmp     eax, OP_INDEX
        je      .skip
        cmp     eax, OP_ANCHOR
        je      .skip
        mov     rax, rsi
        give    rbx, rsi, rdi, r12, r13
        ret
.link:
        mov     r13d, 1
        jmp     .skip
.link_end:
        xor     r13d, r13d
.skip:
        add     rsi, OP_SIZE
        jmp     .step
.text:
        mov     rcx, [rbx + OP.P]
        call    style_color
        test    r13d, r13d
        jz      .colored
        cmp     al, [BaseColor]
        jne     .colored
        mov     al, FC_LINK
.colored:
        mov     r12d, eax               ; R12B = the color
        mov     rdi, [rbx + OP.Q]
        mov     rbx, [rbx + OP.N]
        add     rsi, OP_SIZE
.char:
        test    rbx, rbx
        jz      .step
        mov     al, [rdi]
        inc     rdi
        dec     rbx
        cmp     al, 9
        je      .tab
        mov     edx, r12d
        mov     ah, dl
        call    para_put
        jmp     .char
.tab:
        mov     al, ' '                 ; to the next multiple of 8
        mov     edx, r12d
        mov     ah, dl
        call    para_put
        test    qword [Para + VEC.Used], 15
        jnz     .tab
        jmp     .char
.note:
        lea     rcx, [NoteOps]          ; its text comes later; a number now
        mov     edx, 8
        call    vec_room
        add     qword [NoteOps + VEC.Used], 8
        add     rsi, OP_SIZE
        mov     [rax], rsi
        mov     ax, '[' + FC_NOTE * 256
        call    para_put
        mov     rcx, [NoteOps + VEC.Used]
        shr     rcx, 3
        lea     rdx, [NumBuf]
        xor     r8d, r8d
        call    num_to_dec
        lea     rdi, [NumBuf]
.digit:
        mov     al, [rdi]
        test    al, al
        jz      .digits
        mov     ah, FC_NOTE
        call    para_put
        inc     rdi
        jmp     .digit
.digits:
        mov     ax, ']' + FC_NOTE * 256
        call    para_put
        mov     ecx, 1                  ; skip to the end of the footnote
.note_skip:
        mov     rax, [Ops + VEC.Ptr]
        mov     eax, [rax + rsi]
        add     rsi, OP_SIZE
        cmp     eax, OP_NOTE
        jne     .not_in
        inc     ecx
.not_in:
        cmp     eax, OP_NOTE_END
        jne     .note_skip
        dec     ecx
        jnz     .note_skip
        jmp     .step

; style_color: RCX = a character style, or 0. Returns AL = its color.
style_color:
        test    rcx, rcx
        jz      .base
        mov     al, FC_BOLD
        cmp     rcx, [StyleBold]
        je      .done
        cmp     rcx, [StyleBoldItalic]
        je      .done
        mov     al, FC_ITALIC
        cmp     rcx, [StyleItalic]
        je      .done
        mov     al, FC_CODE
        cmp     rcx, [StyleCode]
        je      .done
        push    rcx                     ; by its name: "red text"
        sub     rsp, 32
        call    color_word
        add     rsp, 32
        pop     rcx
        test    eax, eax
        jz      .base
        lea     rdx, [.colors]
        mov     al, [rdx + rax]
.done:
        ret
.base:
        mov     al, [BaseColor]
        ret
.colors db      0, 0x0C, 0x09, 0x0A     ; light red, light blue, light green

; color_word: RCX = a style's name. Returns EAX = 1 if it has "red" in it, 2
; for "blue", 3 for "green", 0 for none of them.
color_word:
        keep    rbx, rsi
        mov     rbx, rcx
        lea     rcx, [t_red]
        mov     esi, 1
.word:
        mov     r8, rbx                 ; R8 = where in the name
.at:
        xor     edx, edx
.char:
        mov     al, [rcx + rdx]
        test    al, al
        jz      .found
        mov     r9b, [r8 + rdx]
        test    r9b, r9b
        jz      .not_in
        or      r9b, 32                 ; (in either case)
        cmp     al, r9b
        jne     .no
        inc     rdx
        jmp     .char
.no:
        inc     r8
        jmp     .at
.not_in:
        call    str_len                 ; the next word
        lea     rcx, [rcx + rax + 1]
        inc     esi
        cmp     esi, 4
        jb      .word
        xor     esi, esi
.found:
        mov     eax, esi
        give    rbx, rsi
        ret
t_red   db      'red', 0, 'blue', 0, 'green', 0

; para_put: AL = a character, AH = its color. Adds it to Para.
para_put:
        mov     edx, eax
        mov     rax, [Para + VEC.Used]
        cmp     rax, [Para + VEC.Cap]
        jae     .grow
.put:
        add     qword [Para + VEC.Used], 2
        add     rax, [Para + VEC.Ptr]
        mov     [rax], dx
        ret
.grow:
        keep    rbx
        mov     ebx, edx
        lea     rcx, [Para]
        mov     edx, 2
        call    vec_room
        mov     edx, ebx
        mov     rax, [Para + VEC.Used]
        give    rbx
        jmp     .put

; ---------------------------------------------------------------------------
; Lines. line_begin starts one; cell_put adds a cell (AX) to it; cells_space
; adds ECX spaces; line_finish ends it. (They keep RBX, RSI and so on.)
; ---------------------------------------------------------------------------
line_begin:
        sub     rsp, 40
        lea     rcx, [VLines]
        mov     edx, VL_SIZE
        call    vec_room
        mov     rcx, [VCells + VEC.Used]
        mov     [rax + VL.Start], rcx
        mov     ecx, [VSource]
        mov     [rax + VL.Source], ecx
        add     rsp, 40
        ret
line_finish:
        mov     rax, [VLines + VEC.Ptr]
        add     rax, [VLines + VEC.Used]
        mov     rcx, [VCells + VEC.Used]
        sub     rcx, [rax + VL.Start]
        shr     rcx, 1
        mov     [rax + VL.Len], ecx
        add     qword [VLines + VEC.Used], VL_SIZE
        ret
cell_put:
        mov     edx, eax
        mov     rax, [VCells + VEC.Used]
        cmp     rax, [VCells + VEC.Cap]
        jae     .grow
.put:
        add     qword [VCells + VEC.Used], 2
        add     rax, [VCells + VEC.Ptr]
        mov     [rax], dx
        ret
.grow:
        keep    rbx
        mov     ebx, edx
        lea     rcx, [VCells]
        mov     edx, 2
        call    vec_room
        mov     edx, ebx
        mov     rax, [VCells + VEC.Used]
        give    rbx
        jmp     .put
cells_space:
        keep    rbx
        mov     ebx, ecx
.next:
        test    ebx, ebx
        jle     .done
        mov     ax, ' ' + FC_TEXT * 256
        call    cell_put
        dec     ebx
        jmp     .next
.done:
        give    rbx
        ret

; ---------------------------------------------------------------------------
; take_piece: cut off as much of Para as fits on a line. RCX = the first
; cell's number, RDX = the end, R8 = how many fit. Returns RAX = where the
; piece ends, RDX = where the next one starts (past the space it was cut at).
; ---------------------------------------------------------------------------
take_piece:
        mov     rax, rdx
        sub     rax, rcx
        cmp     rax, r8
        jbe     .all
        mov     r9, [Para + VEC.Ptr]
        lea     rax, [rcx + r8]         ; the space may come just after the last
.look:
        cmp     rax, rcx                ; one that fits
        jbe     .hard
        cmp     byte [r9 + rax*2], ' '
        je      .space
        dec     rax
        jmp     .look
.space:
        lea     r10, [rax + 1]
.after:
        cmp     r10, rdx                ; skip any more spaces
        jae     .got
        cmp     byte [r9 + r10*2], ' '
        jne     .got
        inc     r10
        jmp     .after
.got:
        mov     rdx, r10
        ret
.hard:
        lea     rax, [rcx + r8]         ; one long word: cut it
        mov     rdx, rax
        ret
.all:
        mov     rax, rdx
        ret

; ---------------------------------------------------------------------------
; wrap_para: cut Para into lines. RCX = where the mark goes (a bullet or a
; number, in Mark, if there is one), RDX = the text's indent, R8 = how much to
; leave free on the right.
; ---------------------------------------------------------------------------
wrap_para:
        keep    rbx, rsi, rdi, r12, r13, r14
        mov     r12, rcx
        mov     r13, rdx
        mov     r14, [VWidth]
        sub     r14, rdx
        sub     r14, r8                 ; R14 = how wide the text is
        cmp     r14, 10
        jge     .wide
        mov     r14d, 10
.wide:
        xor     esi, esi                ; RSI = the next cell
        mov     rdi, [Para + VEC.Used]
        shr     rdi, 1                  ; RDI = the end
.line:
        call    line_begin
        mov     ecx, r13d
        cmp     byte [Mark], 0
        je      .indent
        mov     ecx, r12d
        call    cells_space
        lea     rbx, [Mark]
.mark:
        mov     al, [rbx]
        test    al, al
        jz      .marked
        mov     ah, FC_HEAD3
        call    cell_put
        inc     rbx
        jmp     .mark
.marked:
        lea     rax, [Mark]
        sub     rbx, rax
        mov     byte [Mark], 0
        mov     ecx, r13d
        sub     ecx, r12d
        sub     ecx, ebx
        jg      .indent
        mov     ecx, 1
.indent:
        cmp     byte [Straight], 0
        jne     .not_box
        cmp     qword [LastLook], LOOK_BOX
        je      .box
.not_box:
        call    cells_space
        jmp     .text
.box:
        mov     ecx, 2                  ; a sidebar has a bar at its side
        call    cells_space
        mov     ax, '|' + FC_RULE * 256
        call    cell_put
        mov     ecx, 1
        call    cells_space
.text:
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, r14
        call    take_piece
        mov     rbx, rax
        push    rdx
        push    rdx
.cell:
        cmp     rsi, rbx
        jae     .cells_done
        mov     rax, [Para + VEC.Ptr]
        mov     ax, [rax + rsi*2]
        call    cell_put
        inc     rsi
        jmp     .cell
.cells_done:
        pop     rsi
        pop     rsi
        call    line_finish
        cmp     rsi, rdi
        jb      .line
        give    rbx, rsi, rdi, r12, r13, r14
        ret

; ---------------------------------------------------------------------------
; lay_table: RCX = an OP_TABLE, as a distance into Ops. Lays it out in
; columns. Returns RAX = the step after it.
;
; Every cell's text is collected in Para, one after the other, and Cells gets
; where each starts and ends (two 32-bit numbers). A column is as wide as its
; longest cell if they all fit next to each other; if they don't, the wide
; ones share what the narrow ones leave.
; ---------------------------------------------------------------------------
COL_GAP         = 2

lay_table:
        keep    rbx, rsi, rdi, r12, r13, r14, r15, rbp
        mov     rsi, rcx
        mov     rbx, [Ops + VEC.Ptr]
        add     rbx, rsi
        mov     r12d, [rbx + OP.Q]      ; R12 = how many columns
        mov     al, [rbx + OP.Flags]
        mov     [HasHead], al
        mov     qword [Para + VEC.Used], 0
        mov     qword [Cells + VEC.Used], 0
        lea     rdi, [ColWidth]
        mov     ecx, r12d
        mov     eax, 1
        rep     stosd
        mov     r13d, r12d              ; R13 = the cell in its row
        mov     byte [BaseColor], FC_HEAD3
        test    byte [HasHead], OPF_HEAD
        jnz     .headed
        mov     byte [BaseColor], FC_TEXT
.headed:
        add     rsi, OP_SIZE
        xor     r15d, r15d              ; R15 = how many rows so far
.step:
        mov     rbx, [Ops + VEC.Ptr]
        add     rbx, rsi
        mov     eax, [rbx + OP.Type]
        cmp     eax, OP_CELL
        je      .cell
        call    .fill_row               ; a short row gets empty cells
        cmp     eax, OP_ROW
        jne     .collected
        inc     r15
        cmp     r15, 2
        jne     .new_row
        mov     byte [BaseColor], FC_TEXT
.new_row:
        mov     r14d, [rbx + OP.N]      ; its line in the manuscript
        xor     r13d, r13d
        lea     rcx, [Cells]
        mov     edx, 8
        call    vec_room
        mov     [rax], r14
        add     qword [Cells + VEC.Used], 8
        add     rsi, OP_SIZE
        jmp     .step
.cell:
        mov     rbp, [Para + VEC.Used]
        shr     rbp, 1
        lea     rcx, [rsi + OP_SIZE]
        call    collect
        mov     rsi, rax
        mov     r14, [Para + VEC.Used]
        shr     r14, 1
        lea     rcx, [Cells]
        mov     edx, 8
        call    vec_room
        mov     [rax], ebp
        mov     [rax + 4], r14d
        add     qword [Cells + VEC.Used], 8
        sub     r14, rbp
        lea     rax, [ColWidth]
        cmp     [rax + r13*4], r14d
        jae     .not_wider
        mov     [rax + r13*4], r14d
.not_wider:
        inc     r13d
        jmp     .step

.collected:
        ; The widths.
        mov     rax, [VWidth]
        lea     rcx, [r12 - 1]
        imul    rcx, COL_GAP
        sub     rax, rcx                ; RAX = what there is to share out
        lea     rcx, [r12 + r12*2]
        cmp     rax, rcx
        jge     .enough
        mov     rax, rcx
.enough:
        mov     r8d, r12d               ; R8 = columns still to settle
        lea     r9, [ColDone]
        xor     ecx, ecx
.none_done:
        mov     byte [r9 + rcx], 0
        inc     ecx
        cmp     ecx, r12d
        jb      .none_done
.share:
        test    r8d, r8d
        jz      .widths_done
        mov     r10, rax                ; R10 = what's left
        xor     edx, edx
        div     r8
        mov     r11, rax                ; R11 = an even share of it
        mov     rax, r10
        xor     ecx, ecx
        xor     r14d, r14d              ; R14 = 1 if one was settled this time
        lea     r10, [ColWidth]
.settle:
        cmp     byte [r9 + rcx], 0
        jne     .settle_next
        mov     edx, [r10 + rcx*4]
        cmp     rdx, r11
        ja      .settle_next
        mov     byte [r9 + rcx], 1      ; it needs no more than its share
        sub     rax, rdx
        dec     r8d
        mov     r14d, 1
.settle_next:
        inc     ecx
        cmp     ecx, r12d
        jb      .settle
        test    r14d, r14d
        jnz     .share
        xor     ecx, ecx                ; the rest all want more: they share
.rest:
        cmp     byte [r9 + rcx], 0
        jne     .rest_next
        mov     [r10 + rcx*4], r11d
.rest_next:
        inc     ecx
        cmp     ecx, r12d
        jb      .rest
.widths_done:

        ; The rows.
        xor     edi, edi                ; RDI = the row, as a distance in Cells
        xor     ebp, ebp                ; RBP = its number
.row:
        cmp     rdi, [Cells + VEC.Used]
        jae     .out
        mov     rbx, [Cells + VEC.Ptr]
        add     rbx, rdi                ; RBX = its cells (nothing adds to them
        mov     eax, [rbx]              ; now)
        mov     [VSource], eax
        add     rbx, 8
.row_line:
        call    line_begin
        xor     r13d, r13d              ; R13 = the column
        xor     r14d, r14d              ; R14 = spaces owed before the next text
        xor     r15d, r15d              ; R15 = 1 if any cell has more to come
.col:
        mov     ecx, [rbx + r13*8]
        mov     edx, [rbx + r13*8 + 4]
        lea     rax, [ColWidth]
        mov     r8d, [rax + r13*4]
        push    r8
        push    r8
        cmp     ecx, edx
        jae     .col_empty
        push    rcx
        push    rcx
        mov     ecx, r14d               ; (no spaces at the end of a line)
        call    cells_space
        xor     r14d, r14d
        pop     rcx
        pop     rcx
        mov     edx, [rbx + r13*8 + 4]
        mov     r8, [rsp]
        call    take_piece
        mov     ecx, [rbx + r13*8]
        mov     [rbx + r13*8], edx
        cmp     edx, [rbx + r13*8 + 4]
        jae     .col_last
        mov     r15d, 1
.col_last:
        sub     rax, rcx
        sub     [rsp], rax              ; the spaces that fill its column
        push    rax
        push    rcx
.col_cell:
        cmp     qword [rsp + 8], 0
        je      .col_text
        dec     qword [rsp + 8]
        mov     rcx, [rsp]
        inc     qword [rsp]
        mov     rax, [Para + VEC.Ptr]
        mov     ax, [rax + rcx*2]
        call    cell_put
        jmp     .col_cell
.col_text:
        pop     rcx
        pop     rcx
.col_empty:
        pop     rax
        pop     rcx
        add     r14d, eax
        add     r14d, COL_GAP
        inc     r13d
        cmp     r13d, r12d
        jb      .col
        call    line_finish
        test    r15d, r15d
        jnz     .row_line

        ; A rule under the header row.
        inc     ebp
        cmp     ebp, 1
        jne     .row_done
        test    byte [HasHead], OPF_HEAD
        jz      .row_done
        cmp     byte [Straight], 0
        jne     .row_done
        call    line_begin
        xor     r13d, r13d
.rule_col:
        lea     rax, [ColWidth]
        mov     r14d, [rax + r13*4]
.rule:
        mov     ax, '-' + FC_RULE * 256
        call    cell_put
        dec     r14d
        jnz     .rule
        inc     r13d
        cmp     r13d, r12d
        jae     .ruled
        mov     ecx, COL_GAP
        call    cells_space
        jmp     .rule_col
.ruled:
        call    line_finish
.row_done:
        lea     rdi, [rdi + r12*8 + 8]
        jmp     .row
.out:
        lea     rax, [rsi + OP_SIZE]    ; (past the OP_TABLE_END)
        give    rbx, rsi, rdi, r12, r13, r14, r15, rbp
        ret
; .fill_row: empty cells up to R12. Keeps EAX.
.fill_row:
        push    rax
        sub     rsp, 32
.fill_next:
        cmp     r13d, r12d
        jae     .filled
        lea     rcx, [Cells]
        mov     edx, 8
        call    vec_room
        mov     qword [rax], 0
        add     qword [Cells + VEC.Used], 8
        inc     r13d
        jmp     .fill_next
.filled:
        add     rsp, 32
        pop     rax
        ret

; ---------------------------------------------------------------------------
; write_lines: write the laid-out lines to the handle in OutHandle, as plain
; text. Carry set, with the error code, if it can't be done.
; ---------------------------------------------------------------------------
write_lines:
        keep    rbx, rsi, rdi
        mov     rbx, [VLines + VEC.Ptr]
        mov     rdi, rbx
        add     rdi, [VLines + VEC.Used]
.line:
        cmp     rbx, rdi
        jae     .done
        mov     rsi, [rbx + VL.Start]
        add     rsi, [VCells + VEC.Ptr]
        mov     ecx, [rbx + VL.Len]
.char:
        test    ecx, ecx
        jz      .end
        mov     al, [rsi]
        cmp     byte [Straight], 0
        jne     .as_it_is
        call    plain_char
        call    out_byte
        jmp     .written
.as_it_is:
        call    out_char                ; (as UTF-8, with every odd character)
.written:
        add     rsi, 2
        dec     ecx
        jmp     .char
.end:
        mov     al, 13
        call    out_byte
        mov     al, 10
        call    out_byte
        add     rbx, VL_SIZE
        jmp     .line
.done:
        call    out_flush
        give    rbx, rsi, rdi
        ret

; ---------------------------------------------------------------------------
; export_text: RCX = the file to write: the words alone, without any markup,
; one line per paragraph. It's the same layout on a page so wide that nothing
; ever wraps, with the indents and rules left out (Straight). Carry set, with
; the error code in RAX, if it can't be written.
; ---------------------------------------------------------------------------
export_text:
        keep    rbx, rsi, rdi
        mov     rbx, rcx
        call    parse
        mov     byte [Straight], 1
        cmp     byte [DocBad], 0
        jne     .no_memory
        mov     ecx, 0x1000000
        call    render
        jc      .no_memory
        dos     DOS_CREATE, rbx
        jc      .out
        mov     rbx, rax
        mov     rcx, rax
        call    out_open
        call    write_lines
        sbb     rdi, rdi                ; RDI = -1 if it went wrong
        mov     rsi, rax
        dos     DOS_CLOSE, rbx
        mov     rax, rsi
        add     rdi, 1                  ; (carry set if it was -1)
        jmp     .out
.no_memory:
        mov     eax, ERR_NO_MEMORY
        stc
.out:
        mov     byte [Straight], 0
        give    rbx, rsi, rdi
        ret

; plain_char: AL = a character. Returns AL = one the screen can show: a
; look-alike for an arrow, say. (Changes only RAX and RDX.)
plain_char:
        cmp     al, 0xA0
        je      .space
        cmp     al, ' '
        jb      .odd
        ret
.space:
        mov     al, ' '
        ret
.odd:
        push    rcx
        call    char_unicode
        lea     rdx, [.alike]
.next:
        movzx   ecx, word [rdx]
        test    ecx, ecx
        jz      .unknown
        cmp     ecx, eax
        je      .found
        add     rdx, 4
        jmp     .next
.found:
        mov     al, [rdx + 2]
        pop     rcx
        ret
.unknown:
        mov     al, 0xA4                ; the "any currency" sign
        pop     rcx
        ret
.alike  dw      0x2190, '<', 0x2191, '^', 0x2192, '>', 0x2193, 'v'
        dw      0x2212, '-', 0x2010, '-', 0x2011, '-', 0x2015, '-'
        dw      0x2009, ' ', 0x200A, ' ', 0x2002, ' ', 0x2003, ' ', 0x202F, ' '
        dw      0x2032, "'", 0x2033, '"', 0x2022, '*', 0x2500, '-', 0x2502, '|'
        dw      0x2713, 'x', 0x03BC, 0xB5, 0

t_notes db      'Notes', 0
