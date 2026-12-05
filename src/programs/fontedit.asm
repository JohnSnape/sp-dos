; ===========================================================================
; SP-DOS - programs\fontedit.asm
;
; FONTEDIT: draw letters, or anything else a game wants to put on the screen
; with PRINT, and save them as a typeface (a .PSF file).
;
;   FONTEDIT [file]
;
; The keys are in KeyTable, below, and what they do is in docs\FONTEDIT.SPW.
;
; There are two kinds of file, because SP-DOS and SP Basic don't number their
; characters in the same way:
;
;   KIND_GAME       for SP Basic. Letter number n is CHR$(n). The file has no
;                   table, which means the old PC's order
;   KIND_SCREEN     for SP-DOS's own screen (MODE -F), in Windows-1252's order.
;                   The file has a table that says so
;
; The letters are always in Letters, 256 of them, as MODE and the kernel want
; them: each line of a letter fills whole bytes.
;
;   fontedit\draw.asm       the screen
;   fontedit\try.asm        the letters at their real size, as pixels
;   fontedit\file.asm       opening, making and saving
;   mode\font.asm           reading a typeface (shared with MODE and BASIC)
; ===========================================================================

include 'program.inc'

        program main

include 'lib\screen.asm'

K_UP            = 0x01                  ; scan codes
K_DOWN          = 0x02
K_RIGHT         = 0x03
K_LEFT          = 0x04
K_HOME          = 0x05
K_END           = 0x06
K_INSERT        = 0x07
K_DELETE        = 0x08
K_PAGE_UP       = 0x09
K_PAGE_DOWN     = 0x0A
K_F1            = 0x0B
K_ESC           = 0x17

KIND_GAME       = 0
KIND_SCREEN     = 1

PEN_UP          = 0                     ; what moving through the grid does
PEN_DRAW        = 1
PEN_ERASE       = 2
PEN_SHIFT       = 3                     ; the arrows move the whole letter

LETTER_MAX      = FONT_MAX_H * (FONT_MAX_W / 8)
UNDO_MAX        = 64                    ; changes that can be undone
U_SIZE          = 8 + LETTER_MAX        ; which letter, and how it looked

; ---------------------------------------------------------------------------
; main
; ---------------------------------------------------------------------------
main:
        keep    rbx, rsi
        mov     rsi, rcx
        lea     rdx, [Arg]
        call    arg_next
        jc      .screen
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .file
        cmp     al, '?'
        jne     .usage
        dos     DOS_PUTS, addr t_usage
        xor     eax, eax
        jmp     .out
.usage:
        dos     DOS_EPUTS, addr t_usage
        mov     eax, 2
        jmp     .out
.file:
        mov     rcx, rsi                ; nothing may follow it
        lea     rdx, [AskBuf]
        call    arg_next
        jnc     .usage
.screen:
        dos     DOS_ISCONSOLE, STDOUT
        test    eax, eax
        jnz     .start
        dos     DOS_EPUTS, addr t_noscreen
        mov     eax, 2
        jmp     .out
.start:
        call    scr_init
        dos     DOS_CLEAR
        call    text_pixels
        mov     dword [Letter], 'A'
        cmp     byte [Arg], 0
        je      .new
        lea     rcx, [Arg]
        call    file_open
        jnc     .key
        cmp     eax, ERR_NOT_FOUND      ; not there: that's its name, then
        jne     .wrong
        lea     rcx, [FileName]
        lea     rdx, [Arg]
        call    copy_name
        call    add_psf
.new:
        call    file_new
        jnc     .key
        jmp     .leave                  ; (Esc)
.wrong:
        mov     ebx, eax
        call    give_back
        test    ebx, ebx
        jz      .not_font
        mov     ecx, ebx
        lea     rdx, [Arg]
        call    show_error
        mov     eax, 1
        jmp     .out
.not_font:
        dos     DOS_EPUTS, addr Arg
        dos     DOS_EPUTS, addr t_not_font
        dos     DOS_EPUTS, addr t_eol
        mov     eax, 1
        jmp     .out

.key:
        call    draw_all
        call    scr_show
        call    preview
        call    cursor_home
        dos     DOS_GETKEY
        mov     qword [Msg], 0
        movzx   ebx, ax                 ; EBX = the character
        shr     eax, 16                 ; EAX = the scan code
        lea     rsi, [KeyTable]
.look:
        cmp     byte [rsi], 2
        je      .typed
        movzx   edx, byte [rsi + 1]
        cmp     byte [rsi], 0
        jne     .scan
        test    eax, eax
        jnz     .next
        cmp     edx, ebx
        je      .found
        jmp     .next
.scan:
        cmp     edx, eax
        je      .found
.next:
        add     rsi, 8
        jmp     .look
.found:
        cmp     byte [Pen], PEN_SHIFT   ; moving the letter ends with any key
        jne     .go                     ; but an arrow
        test    eax, eax
        jz      .pen_up
        cmp     eax, K_LEFT
        jbe     .go
        cmp     eax, K_INSERT
        je      .go
.pen_up:
        mov     byte [Pen], PEN_UP
.go:
        movsxd  rax, dword [rsi + 4]
        lea     rcx, [KeyTable]
        add     rax, rcx
        call    rax
        cmp     byte [Quit], 0
        je      .key
        jmp     .leave
.typed:                                 ; any other character: draw that one
        test    eax, eax
        jnz     .key
        cmp     ebx, ' '
        jb      .key
        call    number_of
        mov     [Letter], eax
        mov     byte [Pen], PEN_UP
        jmp     .key

.leave:
        call    give_back
        xor     eax, eax
.out:
        give    rbx, rsi
        ret

; give_back: the screen, as a program should leave it.
give_back:
        sub     rsp, 40
        dos     DOS_COLOR, 0x07
        dos     DOS_CLEAR
        add     rsp, 40
        ret

macro key_entry kind, code, routine
{
        db      kind, code, 0, 0
        dd      routine - KeyTable
}
align 4
KeyTable:                               ; 0 a character, 1 a scan code
        key_entry 1, K_UP, k_up
        key_entry 1, K_DOWN, k_down
        key_entry 1, K_LEFT, k_left
        key_entry 1, K_RIGHT, k_right
        key_entry 1, K_HOME, k_home
        key_entry 1, K_END, k_end
        key_entry 1, K_PAGE_UP, k_before
        key_entry 1, K_PAGE_DOWN, k_after
        key_entry 1, K_INSERT, k_shift
        key_entry 1, K_DELETE, k_clear
        key_entry 0, 9, k_switch        ; Tab
        key_entry 0, 13, k_pen          ; Enter
        key_entry 0, ' ', k_dot
        key_entry 1, K_F1, k_help
        key_entry 1, K_F1 + 1, k_save
        key_entry 1, K_F1 + 2, k_open
        key_entry 1, K_F1 + 3, k_copy
        key_entry 1, K_F1 + 4, k_paste
        key_entry 1, K_F1 + 5, k_turn
        key_entry 1, K_F1 + 6, k_mirror
        key_entry 1, K_F1 + 7, k_flip
        key_entry 1, K_F1 + 8, k_try
        key_entry 1, K_F1 + 9, k_quit
        key_entry 1, K_ESC, k_quit
        key_entry 0, 14, k_new          ; Ctrl-N
        key_entry 0, 18, k_reverse      ; Ctrl-R
        key_entry 0, 26, k_undo         ; Ctrl-Z
        db      2

; ---------------------------------------------------------------------------
; Moving about: in the grid, or in the table of letters
; ---------------------------------------------------------------------------
k_up:
        xor     ecx, ecx
        mov     edx, -1
        jmp     move
k_down:
        xor     ecx, ecx
        mov     edx, 1
        jmp     move
k_left:
        mov     ecx, -1
        xor     edx, edx
        jmp     move
k_right:
        mov     ecx, 1
        xor     edx, edx

; move: ECX = columns, EDX = rows.
move:
        sub     rsp, 40
        cmp     byte [InTable], 0
        jne     .table
        cmp     byte [Pen], PEN_SHIFT
        je      .shift
        add     ecx, [PenX]             ; round the edges
        add     edx, [PenY]
        call    wrap
        mov     [PenX], ecx
        mov     [PenY], edx
        movzx   r8d, byte [Pen]
        cmp     r8d, PEN_UP
        je      .out
        and     r8d, 1                  ; (PEN_DRAW 1, PEN_ERASE 2)
        call    dot_put
        jmp     .out
.shift:
        neg     ecx                     ; each dot comes from the place before
        neg     edx
        mov     [FromX], ecx
        mov     [FromY], edx
        lea     rcx, [t_shifting]
        mov     [Msg], rcx
        lea     rcx, [from_shift]
        call    transform
        jmp     .out
.table:
        shl     edx, 4
        add     ecx, edx
        add     ecx, [Letter]
        and     ecx, 255
        mov     [Letter], ecx
.out:
        add     rsp, 40
        ret

; wrap: ECX, EDX = a place that may be just outside the letter, on one side:
; the same, on the other.
wrap:
        mov     eax, dword [FontRec + FT.Width]
        test    ecx, ecx
        jns     .right
        add     ecx, eax
.right:
        cmp     ecx, eax
        jb      .rows
        sub     ecx, eax
.rows:
        mov     eax, dword [FontRec + FT.Height]
        test    edx, edx
        jns     .down
        add     edx, eax
.down:
        cmp     edx, eax
        jb      .out
        sub     edx, eax
.out:
        ret

k_home:
        mov     dword [PenX], 0
        ret
k_end:
        mov     eax, dword [FontRec + FT.Width]
        dec     eax
        mov     [PenX], eax
        ret
k_before:
        dec     byte [Letter]           ; (after 0 comes 255)
        ret
k_after:
        inc     byte [Letter]
        ret
k_switch:                               ; Tab: the grid or the table
        xor     byte [InTable], 1
        mov     byte [Pen], PEN_UP
        ret

; ---------------------------------------------------------------------------
; Drawing
; ---------------------------------------------------------------------------
k_dot:                                  ; Space: the dot's on, or it's off
        sub     rsp, 40
        cmp     byte [InTable], 0
        jne     .back
        mov     ecx, [PenX]
        mov     edx, [PenY]
        call    dot_get
        xor     eax, 1
        mov     r8d, eax
        call    dot_put
        jmp     .out
.back:
        mov     byte [InTable], 0
.out:
        add     rsp, 40
        ret

k_pen:                                  ; Enter: the pen draws, erases, is up
        sub     rsp, 40
        cmp     byte [InTable], 0
        jne     .back
        mov     al, [Pen]
        inc     al
        cmp     al, PEN_ERASE
        jbe     .set
        mov     al, PEN_UP
.set:
        mov     [Pen], al
        cmp     al, PEN_UP
        je      .out
        movzx   r8d, al                 ; it starts with the dot it's on
        and     r8d, 1
        mov     ecx, [PenX]
        mov     edx, [PenY]
        call    dot_put
        jmp     .out
.back:
        mov     byte [InTable], 0
.out:
        add     rsp, 40
        ret

k_shift:                                ; Insert: the arrows move the letter
        mov     byte [InTable], 0
        cmp     byte [Pen], PEN_SHIFT
        je      .end
        mov     byte [Pen], PEN_SHIFT
        lea     rax, [t_shifting]
        mov     [Msg], rax
        ret
.end:
        mov     byte [Pen], PEN_UP
        ret

; letter_at: RAX = where the letter that's being drawn is.
letter_at:
        mov     eax, [Letter]
        imul    rax, [LetterBytes]
        push    rcx
        lea     rcx, [Letters]
        add     rax, rcx
        pop     rcx
        ret

; dot_where: ECX = a column, EDX = a row of the letter. Returns RAX = the byte
; it's in, R9B = its bit. Keeps ECX and EDX.
dot_where:
        call    letter_at
        mov     r9d, dword [FontRec + FT.Width]
        add     r9d, 7
        shr     r9d, 3                  ; bytes in a line
        imul    r9d, edx
        add     rax, r9
        mov     r9d, ecx
        shr     r9d, 3
        add     rax, r9
        push    rcx
        and     ecx, 7
        mov     r9d, 0x80
        shr     r9d, cl
        pop     rcx
        ret

; dot_get: EAX = 1 if the dot in column ECX, row EDX is on. Keeps both.
dot_get:
        call    dot_where
        test    [rax], r9b
        setnz   al
        movzx   eax, al
        ret

; dot_put: column ECX, row EDX becomes R8D, after keeping how it was.
dot_put:
        sub     rsp, 40
        call    dot_get
        cmp     eax, r8d
        je      .out
        mov     [rsp + 32], r8d
        call    undo_keep
        call    dot_where
        cmp     dword [rsp + 32], 0
        je      .off
        or      [rax], r9b
        jmp     .changed
.off:
        not     r9d
        and     [rax], r9b
.changed:
        mov     byte [Changed], 1
.out:
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; transform: the whole letter at once. RCX = a routine that says what a dot
; becomes: it gets ECX = the column and EDX = the row, and returns R8D = 1 or
; 0, or else R8D = -1, and the dot becomes the one it was in column ECX, row
; EDX.
; ---------------------------------------------------------------------------
transform:
        keep    rbx, rsi, rdi, r12, r13
        mov     rbx, rcx
        call    undo_keep
        call    letter_at               ; a copy to look in: Before
        mov     rsi, rax
        lea     rdi, [Before]
        mov     rcx, [LetterBytes]
        rep     movsb
        mov     byte [Changed], 1
        xor     r13d, r13d              ; R13 = the row
.row:
        xor     r12d, r12d              ; R12 = the column
.dot:
        mov     ecx, r12d
        mov     edx, r13d
        call    rbx
        test    r8d, r8d
        jns     .put
        call    dot_where               ; the same place, but in Before
        mov     r10, rax
        call    letter_at
        sub     r10, rax
        lea     rax, [Before]
        xor     r8d, r8d
        test    [rax + r10], r9b
        setnz   r8b
.put:
        mov     ecx, r12d
        mov     edx, r13d
        call    dot_where
        test    r8d, r8d
        jz      .off
        or      [rax], r9b
        jmp     .next
.off:
        not     r9d
        and     [rax], r9b
.next:
        inc     r12d
        cmp     r12d, dword [FontRec + FT.Width]
        jb      .dot
        inc     r13d
        cmp     r13d, dword [FontRec + FT.Height]
        jb      .row
        give    rbx, rsi, rdi, r12, r13
        ret

from_nothing:
        xor     r8d, r8d
        ret
from_reverse:
        call    dot_where               ; (every dot is still as it was when
        xor     r8d, r8d                ; its turn comes)
        test    [rax], r9b
        setz    r8b
        ret
from_mirror:
        neg     ecx
        add     ecx, dword [FontRec + FT.Width]
        dec     ecx
        or      r8d, -1
        ret
from_flip:
        neg     edx
        add     edx, dword [FontRec + FT.Height]
        dec     edx
        or      r8d, -1
        ret
from_turn:                              ; a quarter to the right
        mov     eax, ecx
        mov     ecx, edx
        mov     edx, dword [FontRec + FT.Height]
        dec     edx
        sub     edx, eax
        or      r8d, -1
        ret
from_shift:
        add     ecx, [FromX]
        add     edx, [FromY]
        call    wrap
        or      r8d, -1
        ret

k_clear:                                ; Delete
        lea     rcx, [from_nothing]
        jmp     transform
k_reverse:
        lea     rcx, [from_reverse]
        jmp     transform
k_mirror:
        lea     rcx, [from_mirror]
        jmp     transform
k_flip:
        lea     rcx, [from_flip]
        jmp     transform
k_turn:
        mov     rax, [FontRec + FT.Width]
        cmp     rax, [FontRec + FT.Height]
        lea     rcx, [from_turn]
        je      transform
        lea     rax, [t_not_square]
        mov     [Msg], rax
        ret

k_copy:
        push    rsi
        push    rdi
        call    letter_at
        mov     rsi, rax
        lea     rdi, [Clip]
        mov     rcx, [LetterBytes]
        rep     movsb
        mov     rax, [FontRec + FT.Width]       ; it only fits in letters of
        mov     [ClipWidth], rax                ; the same size
        mov     rax, [FontRec + FT.Height]
        mov     [ClipHeight], rax
        lea     rax, [t_copied]
        mov     [Msg], rax
        pop     rdi
        pop     rsi
        ret
k_paste:
        keep    rsi, rdi
        lea     rcx, [t_no_copy]
        mov     rax, [ClipWidth]
        test    rax, rax
        jz      .no
        lea     rcx, [t_other_size]
        cmp     rax, [FontRec + FT.Width]
        jne     .no
        mov     rax, [ClipHeight]
        cmp     rax, [FontRec + FT.Height]
        jne     .no
        call    undo_keep
        call    letter_at
        mov     rdi, rax
        lea     rsi, [Clip]
        mov     rcx, [LetterBytes]
        rep     movsb
        mov     byte [Changed], 1
        jmp     .out
.no:
        mov     [Msg], rcx
.out:
        give    rsi, rdi
        ret

; ---------------------------------------------------------------------------
; undo_keep: the letter is going to change: remember how it looks. (The
; oldest change is forgotten when there's no room.) Keeps RCX, RDX and R8.
; ---------------------------------------------------------------------------
undo_keep:
        push    rcx
        push    rsi
        push    rdi
        mov     eax, [UndoNext]
        inc     dword [UndoNext]
        and     dword [UndoNext], UNDO_MAX - 1
        cmp     dword [UndoCount], UNDO_MAX - 1
        jae     .full
        inc     dword [UndoCount]
.full:
        imul    eax, eax, U_SIZE
        lea     rdi, [Undo]
        add     rdi, rax
        mov     eax, [Letter]
        mov     [rdi], rax
        add     rdi, 8
        call    letter_at
        mov     rsi, rax
        mov     rcx, [LetterBytes]
        rep     movsb
        pop     rdi
        pop     rsi
        pop     rcx
        ret

k_undo:                                 ; Ctrl-Z
        cmp     dword [UndoCount], 0
        je      .none
        push    rsi
        push    rdi
        dec     dword [UndoCount]
        mov     eax, [UndoNext]
        dec     eax
        and     eax, UNDO_MAX - 1
        mov     [UndoNext], eax
        imul    eax, eax, U_SIZE
        lea     rsi, [Undo]
        add     rsi, rax
        mov     rax, [rsi]
        mov     [Letter], eax
        add     rsi, 8
        call    letter_at
        mov     rdi, rax
        mov     rcx, [LetterBytes]
        rep     movsb
        mov     byte [Changed], 1
        pop     rdi
        pop     rsi
        ret
.none:
        lea     rax, [t_no_undo]
        mov     [Msg], rax
        ret

; number_of: EBX = a character that was typed -> EAX = its letter's number.
; In a file for SP Basic the characters have the old PC's numbers.
number_of:
        mov     eax, ebx
        cmp     byte [Kind], KIND_GAME
        jne     .out
        cmp     eax, 128
        jb      .out
        lea     rcx, [PcOrder]
        movzx   eax, byte [rcx + rax - 128]
.out:
        ret

; ---------------------------------------------------------------------------
; Files, help and leaving
; ---------------------------------------------------------------------------
k_save:
        jmp     file_save

k_open:
        sub     rsp, 40
        call    may_lose
        jc      .out
        lea     rcx, [t_open]
        xor     edx, edx
        call    ask_line
        jc      .out
        lea     rcx, [AskBuf]
        call    file_open
        jnc     .out
        call    say_error
.out:
        add     rsp, 40
        ret

k_new:                                  ; Ctrl-N
        sub     rsp, 40
        call    may_lose
        jc      .out
        call    file_new
        jc      .out
        mov     byte [FileName], 0
.out:
        add     rsp, 40
        ret

k_quit:
        sub     rsp, 40
        call    may_lose
        jc      .out
        mov     byte [Quit], 1
.out:
        add     rsp, 40
        ret

; may_lose: carry set if there are changes, and the user wants to keep them.
may_lose:
        sub     rsp, 40
        cmp     byte [Changed], 0
        je      .yes
        lea     rcx, [t_lose]
        call    ask_key
        cmp     al, 'Y'
        je      .yes
        cmp     al, 'S'
        jne     .no
        call    file_save
        cmp     byte [Changed], 0
        je      .yes
.no:
        add     rsp, 40
        stc
        ret
.yes:
        add     rsp, 40
        clc
        ret

include 'fontedit\draw.asm'
include 'fontedit\try.asm'
include 'fontedit\file.asm'

t_usage         db      'FONTEDIT [file]', 10
                db      'Draws letters, or pictures for games, and saves them in a .PSF file.', 10
                db      'MODE -F uses such a file for SP-DOS', 39, 's screen, and FONT in SP Basic.', 10
                db      'F1 shows the keys.', 10, 0
t_noscreen      db      'FONTEDIT needs the screen.', 10, 0
t_eol           db      10, 0
t_not_font      db      ' isn', 39, 't a typeface.', 0
t_open          db      'Open which file? ', 0
t_lose          db      'There are changes. S saves them, Y loses them, Esc goes back', 0
t_copied        db      'Copied. Go to another letter, and F5 puts it there.', 0
t_no_copy       db      'Nothing has been copied yet (F4).', 0
t_other_size    db      'The copied letter has another size.', 0
t_not_square    db      'Only a square letter can be turned.', 0
t_no_undo       db      'There', 39, 's nothing to undo.', 0
t_shifting      db      'The arrows move the whole letter. Insert ends that.', 0

include 'mode\font.asm'
include 'lib\proglib.asm'
include '..\lib\string.asm'

; Variables and buffers, at the very end: they take no room in the file, and
; the loader clears them.
screen_data
font_data
align 8
Msg             dq      ?               ; a message for the row below, or 0
ClipWidth       dq      ?               ; the letter that was copied
ClipHeight      dq      ?
VideoWidth      dq      ?               ; the screen in pixels, 0 if it has none
VideoHeight     dq      ?
TryFore         dq      ?               ; colors for drawing with pixels
TryBack         dq      ?
TryScale        dq      ?
CellW           dq      ?               ; a character of the text, in pixels
CellH           dq      ?
Letter          dd      ?               ; which letter, 0 to 255
PenX            dd      ?               ; where in the grid
PenY            dd      ?
ListLast        dd      ?               ; the letter the bar was on
GridTop         dd      ?               ; the first row of the letter shown
GridRows        dd      ?               ; how many fit
FromX           dd      ?
FromY           dd      ?
UndoNext        dd      ?
UndoCount       dd      ?
Kind            db      ?
InTable         db      ?               ; 1: the arrows move in the table
Pen             db      ?
Changed         db      ?
Quit            db      ?
RealList        db      ?               ; 1: the table has the letters themselves
ListStale       db      ?               ; 1: all of it has to be drawn
align 8
BltRec:         rb      BL_SIZE
Clip            rb      LETTER_MAX
Before          rb      LETTER_MAX
Undo            rb      UNDO_MAX * U_SIZE
FileName        rb      PATH_MAX + 16
Arg             rb      LINE_MAX + 1
AskBuf          rb      PATH_MAX + 16
OldName         rb      PATH_MAX + 16
ErrLine         rb      PATH_MAX + 100
KeepRec         rb      FI_SIZE
KeepBytes       dq      ?
Started         db      ?               ; 1: there are letters
Line            rb      600
FileOut         rb      32 + 256 * LETTER_MAX + 256 * 4
TryPixels       rd      FONT_MAX_W * FONT_MAX_H * 16
