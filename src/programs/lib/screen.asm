; ===========================================================================
; SP-DOS - programs\lib\screen.asm
;
; Drawing a whole screen, for programs with a full-screen display.
;
; Printing through the firmware is slow on some PCs, so nothing is drawn
; straight away. Each routine puts what the screen should look like into
; NewCells, a character and a color for every place; scr_show compares that
; with OldCells, what the screen does look like, and prints only what's
; different. (A cell is 16 bits: the character, and its color * 256.)
;
;   scr_init        find out how big the screen is; nothing is on it yet
;   scr_clear       an empty screen
;   scr_put         one character
;   scr_fill        the same character several times
;   scr_text        a string
;   scr_field       a string, with spaces after it up to a width
;   scr_show        bring the real screen up to date
;   scr_forget      the real screen can't be trusted: draw all of it next time
;
; The last column is never used: printing there can make the firmware scroll.
; The program reserves the variables with the macro screen_data, at its end.
; ===========================================================================

COLS_MAX        = 240
ROWS_MAX        = 100

macro screen_data
{
align 8
Cols            dq      ?               ; the screen's size
Rows            dq      ?
NewCells        rw      COLS_MAX * ROWS_MAX
OldCells        rw      COLS_MAX * ROWS_MAX
ScrRow          rb      COLS_MAX + 8
}

; keep rbx, rsi...: save registers, and leave 32 bytes of shadow space with
; the stack on a multiple of 16, ready for calls. give undoes it, with the
; same list, and leaves the carry flag alone.
macro keep [reg]
{
common
        local n
        n = 0
forward
        push    reg
        n = n + 1
common
        sub     rsp, 32 + 8 * ((n + 1) and 1)
}
macro give [reg]
{
common
        local n
        n = 0
forward
        n = n + 1
common
        lea     rsp, [rsp + 32 + 8 * ((n + 1) and 1)]
reverse
        pop     reg
}

scr_init:
        sub     rsp, 40
        dos     DOS_SCREEN
        cmp     rax, COLS_MAX
        jbe     .cols
        mov     eax, COLS_MAX
.cols:
        cmp     rdx, ROWS_MAX
        jbe     .rows
        mov     edx, ROWS_MAX
.rows:
        mov     [Cols], rax
        mov     [Rows], rdx
        call    scr_forget
        add     rsp, 40
        ret

scr_forget:
        push    rdi
        lea     rdi, [OldCells]
        mov     eax, 0xFFFF
        mov     ecx, COLS_MAX * ROWS_MAX
        rep     stosw
        pop     rdi
        ret

; scr_clear: RCX = a color. Every place becomes a space in that color.
scr_clear:
        push    rdi
        lea     rdi, [NewCells]
        mov     eax, ecx
        shl     eax, 8
        or      eax, ' '
        mov     ecx, COLS_MAX * ROWS_MAX
        rep     stosw
        pop     rdi
        ret

; scr_put: RCX = column, RDX = row, R8 = a cell. (Changes only RAX and R9.)
scr_put:
        mov     rax, [Cols]
        dec     rax
        cmp     rcx, rax
        jae     .out
        cmp     rdx, [Rows]
        jae     .out
        imul    rax, rdx, COLS_MAX
        add     rax, rcx
        lea     r9, [NewCells]
        mov     [r9 + rax*2], r8w
.out:
        ret

; scr_fill: RCX = column, RDX = row, R8 = a cell, R10 = how many. Returns RCX
; = the column after them.
scr_fill:
        test    r10, r10
        jle     .out
        call    scr_put
        inc     rcx
        dec     r10
        jmp     scr_fill
.out:
        ret

; scr_text: RCX = column, RDX = row, R8 = a string, R9 = a color, R10 = the
; most characters to show. Returns RCX = the column after it, R10 = how many
; more would have fitted. Control characters show as dots.
scr_text:
        push    rsi
        mov     rsi, r8
        mov     r11d, r9d
        shl     r11d, 8
.next:
        test    r10, r10
        jle     .out
        movzx   r8d, byte [rsi]
        test    r8d, r8d
        jz      .out
        cmp     r8d, ' '
        jae     .visible
        mov     r8d, '.'
.visible:
        or      r8d, r11d
        call    scr_put
        inc     rcx
        inc     rsi
        dec     r10
        jmp     .next
.out:
        pop     rsi
        ret

; scr_field: as scr_text, and then spaces for what's left of R10.
scr_field:
        call    scr_text                ; (it leaves the color in R11)
        mov     r8d, r11d
        or      r8d, ' '
        jmp     scr_fill

; ---------------------------------------------------------------------------
; scr_show: print whatever is different, in each row from the first change to
; the last one.
; ---------------------------------------------------------------------------
scr_show:
        keep    rbx, rsi, rdi, r12, r13, r14, r15
        xor     r12d, r12d              ; R12 = the row
.row:
        cmp     r12, [Rows]
        jae     .done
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
        mov     ax, [rsi + r14*2 - 2]
        cmp     ax, [rdi + r14*2 - 2]
        jne     .changed
        dec     r14
        jmp     .last
.changed:
        dos     DOS_GOTO, r13, r12
.piece:                                 ; as much as has one color at a time
        cmp     r13, r14
        jae     .next
        mov     bl, [rsi + r13*2 + 1]
        lea     r15, [ScrRow]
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
        dos     DOS_PUTS, addr ScrRow
        jmp     .piece
.next:
        inc     r12
        jmp     .row
.done:
        dos     DOS_COLOR, 0x07
        give    rbx, rsi, rdi, r12, r13, r14, r15
        ret
