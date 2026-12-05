; ===========================================================================
; SP-DOS - programs\fontedit\draw.asm
;
; FONTEDIT's screen: the letter as a grid of large dots on the left, the table
; of all 256 letters on the right, and what the keys do at the bottom. It's all
; ordinary text, so it works on every screen of at least 80 x 25.
; ===========================================================================

C_TITLE         = 0x30                  ; black on cyan
C_ON            = 0x70                  ; a dot that's on: a light box
C_OFF           = 0x13                  ; off: a small dot on blue
C_PEN_ON        = 0x4F                  ; where the pen is: red
C_PEN_OFF       = 0x4F
C_TEXT          = 0x07
C_BRIGHT        = 0x0F
C_KEYS          = 0x30
C_HERE          = 0x3F                  ; the letter in the table
C_LIST          = 0x17

GRID_X          = 3
GRID_Y          = 3
LIST_X          = 42
LIST_Y          = 3

; ---------------------------------------------------------------------------
; draw_all: everything, in NewCells.
; ---------------------------------------------------------------------------
draw_all:
        keep    rbx, rsi, rdi, r12, r13
        mov     ecx, C_TEXT
        call    scr_clear

        ; The top row: the file's name, and the size and use of its letters.
        lea     rdi, [Line]
        lea     rsi, [t_title]
        call    add_text
        lea     rsi, [FileName]
        cmp     byte [rsi], 0
        jne     .named
        lea     rsi, [t_no_name]
.named:
        call    add_text
        lea     rsi, [t_changed]
        cmp     byte [Changed], 0
        je      .kept
        call    add_text
.kept:
        lea     rsi, [t_gap]
        call    add_text
        mov     rax, [FontRec + FT.Width]
        call    add_num
        lea     rsi, [t_by]
        call    add_text
        mov     rax, [FontRec + FT.Height]
        call    add_num
        lea     rsi, [t_for_game]
        cmp     byte [Kind], KIND_GAME
        je      .kind
        lea     rsi, [t_for_screen]
.kind:
        call    add_text
        xor     ecx, ecx
        xor     edx, edx
        mov     r9d, C_TITLE
        call    put_line

        ; The second: which letter this is.
        lea     rdi, [Line]
        lea     rsi, [t_letter]
        call    add_text
        mov     eax, [Letter]
        call    add_num
        mov     eax, [Letter]
        call    looks_like
        cmp     al, ' '
        jbe     .no_look
        mov     ebx, eax
        lea     rsi, [t_look]
        call    add_text
        mov     al, bl
        stosb
        mov     byte [rdi], 0
.no_look:
        mov     ecx, GRID_X
        mov     edx, 1
        mov     r9d, C_BRIGHT
        call    put_text
        lea     rdi, [Line]
        lea     rsi, [t_list]
        call    add_text
        mov     ecx, LIST_X
        mov     edx, 1
        mov     r9d, C_BRIGHT
        call    put_text

        call    draw_grid
        call    draw_list

        ; The last two rows: a message, or what the pen does; and the keys.
        mov     rsi, [Msg]
        test    rsi, rsi
        jnz     .message
        lea     rsi, [t_in_table]
        cmp     byte [InTable], 0
        jne     .message
        lea     rsi, [t_pen_draw]
        cmp     byte [Pen], PEN_DRAW
        je      .message
        lea     rsi, [t_pen_erase]
        cmp     byte [Pen], PEN_ERASE
        je      .message
        lea     rsi, [t_pen_up]
.message:
        lea     rdi, [Line]
        call    add_text
        mov     ecx, GRID_X
        mov     rdx, [Rows]
        sub     rdx, 2
        mov     r9d, C_BRIGHT
        call    put_text
        lea     rdi, [Line]
        lea     rsi, [t_keys]
        call    add_text
        xor     ecx, ecx
        mov     rdx, [Rows]
        dec     rdx
        mov     r9d, C_KEYS
        call    put_line
        give    rbx, rsi, rdi, r12, r13
        ret

; ---------------------------------------------------------------------------
; draw_grid: the letter's dots, two characters wide, or one if there are more
; than 16. A high letter that doesn't fit is shown in part, with the pen in it.
; ---------------------------------------------------------------------------
draw_grid:
        keep    rbx, rsi, rdi, r12, r13
        mov     rax, [Rows]             ; as many rows as fit above the message
        sub     eax, GRID_Y + 3
        mov     ecx, dword [FontRec + FT.Height]
        cmp     eax, ecx
        cmova   eax, ecx
        mov     [GridRows], eax
        mov     edx, [PenY]             ; keep the pen on the screen
        mov     ecx, [GridTop]
        cmp     edx, ecx
        cmovb   ecx, edx
        lea     r8d, [rcx + rax]
        cmp     edx, r8d
        jb      .top
        mov     ecx, edx
        sub     ecx, eax
        inc     ecx
.top:
        mov     r8d, dword [FontRec + FT.Height]
        sub     r8d, eax                ; (and no empty rows below)
        cmp     ecx, r8d
        cmova   ecx, r8d
        mov     [GridTop], ecx

        xor     r13d, r13d              ; R13 = the row on the screen
.row:
        cmp     r13d, [GridRows]
        jae     .done
        xor     r12d, r12d              ; R12 = the dot
.dot:
        mov     ecx, r12d
        mov     edx, r13d
        add     edx, [GridTop]
        call    dot_get
        mov     ebx, C_OFF shl 8 + 0xB7 ; a small dot in the middle
        test    eax, eax
        jz      .pen
        mov     ebx, C_ON shl 8 + ' '
.pen:
        cmp     ecx, [PenX]
        jne     .show
        cmp     edx, [PenY]
        jne     .show
        cmp     byte [InTable], 0
        jne     .show
        mov     ebx, C_PEN_OFF shl 8 + 0xB7
        test    eax, eax
        jz      .show
        mov     ebx, C_PEN_ON shl 8 + '#'
.show:
        mov     ecx, r12d
        cmp     dword [FontRec + FT.Width], 16
        ja      .narrow
        add     ecx, ecx
        add     ecx, GRID_X
        lea     rdx, [r13 + GRID_Y]
        mov     r8d, ebx
        call    scr_put
        inc     ecx
        mov     r8d, ebx                ; the second half of the box
        cmp     r8b, 0xB7
        jne     .second
        mov     r8b, ' '
.second:
        call    scr_put
        jmp     .next
.narrow:
        add     ecx, GRID_X
        lea     rdx, [r13 + GRID_Y]
        mov     r8d, ebx
        call    scr_put
.next:
        inc     r12d
        cmp     r12d, dword [FontRec + FT.Width]
        jb      .dot
        inc     r13d
        jmp     .row
.done:
        give    rbx, rsi, rdi, r12, r13
        ret

; ---------------------------------------------------------------------------
; draw_list: all the characters, 16 in a row, with the number of each row's
; first. When SP-DOS draws the text, the places are left empty, and list_pixels
; (try.asm) puts the letters themselves there.
; ---------------------------------------------------------------------------
draw_list:
        keep    rbx, rsi, rdi
        xor     ebx, ebx                ; RBX = the character
.next:
        test    ebx, 15
        jnz     .letter
        lea     rdi, [Line]
        mov     eax, ebx
        call    add_num
        lea     rax, [Line]             ; (its last digit in the same column)
        sub     rdi, rax
        mov     ecx, LIST_X + 3
        sub     rcx, rdi
        mov     edx, ebx
        shr     edx, 4
        add     edx, LIST_Y
        mov     r9d, C_TEXT
        call    put_text
.letter:
        mov     r8d, C_LIST shl 8 + ' '
        cmp     byte [RealList], 0
        jne     .color
        mov     eax, ebx
        call    looks_like
        movzx   r8d, al
        or      r8d, C_LIST shl 8
        cmp     ebx, [Letter]
        jne     .color
        movzx   r8d, al
        or      r8d, C_HERE shl 8
        cmp     byte [InTable], 0
        je      .color
        movzx   r8d, al
        or      r8d, C_PEN_ON shl 8
.color:
        mov     esi, r8d
        mov     ecx, ebx
        and     ecx, 15
        add     ecx, ecx
        add     ecx, LIST_X + 4
        mov     edx, ebx
        shr     edx, 4
        add     edx, LIST_Y
        call    scr_put
        inc     ecx
        mov     r8d, esi
        mov     r8b, ' '
        call    scr_put
        inc     ebx
        cmp     ebx, 256
        jb      .next
        give    rbx, rsi, rdi
        ret

; looks_like: EAX = a letter's number -> AL = the character it usually is, or
; the nearest one SP-DOS's text has. Keeps the others but RCX.
looks_like:
        cmp     byte [Kind], KIND_GAME
        jne     .have
        cmp     eax, 128
        jb      .have
        lea     rcx, [Plain437]
        mov     al, [rcx + rax]
.have:
        cmp     al, ' '
        jb      .dot
        cmp     al, 127
        jne     .out
.dot:
        mov     al, '.'
.out:
        movzx   eax, al
        ret

; ---------------------------------------------------------------------------
; Text
; ---------------------------------------------------------------------------
; wipe: an empty screen, for other text than usual. (There may be pixels on it,
; which scr_show knows nothing about.)
wipe:
        sub     rsp, 40
        dos     DOS_COLOR, C_TEXT
        dos     DOS_CLEAR
        call    scr_forget
        mov     byte [ListStale], 1
        mov     ecx, C_TEXT
        call    scr_clear
        add     rsp, 40
        ret

; add_text: RSI = a string: it's added at RDI, which moves along.
add_text:
        lodsb
        mov     [rdi], al
        test    al, al
        jz      .out
        inc     rdi
        jmp     add_text
.out:
        ret

; add_num: RAX = a number, added at RDI as digits.
add_num:
        mov     ecx, 10
        xor     r8d, r8d
.digit:
        xor     edx, edx
        div     rcx
        add     edx, '0'
        push    rdx
        inc     r8d
        test    rax, rax
        jnz     .digit
.out:
        pop     rax
        stosb
        dec     r8d
        jnz     .out
        mov     byte [rdi], 0
        ret

; put_text: Line in column ECX, row EDX, color R9. put_line: the whole row.
put_text:
        lea     r8, [Line]
        mov     r10, [Cols]
        sub     r10, rcx
        jmp     scr_text
put_line:
        lea     r8, [Line]
        mov     r10, [Cols]
        sub     r10, rcx
        jmp     scr_field

cursor_home:                            ; out of the way: the last row
        sub     rsp, 40
        mov     rdx, [Rows]
        dec     rdx
        mov     rcx, [Cols]
        sub     rcx, 2
        dos     DOS_GOTO, rcx, rdx
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; Asking, in the row for messages
; ---------------------------------------------------------------------------
; ask_key: RCX = a question. Returns AL = the key, as a capital; 0 for Esc and
; the like.
ask_key:
        sub     rsp, 40
        mov     [Msg], rcx
        call    draw_all
        call    scr_show
        call    cursor_home
        dos     DOS_GETKEY
        mov     qword [Msg], 0
        mov     ecx, eax
        shr     eax, 16
        mov     eax, 0
        jnz     .out
        cmp     ecx, 27
        je      .out
        call    char_upper              ; (from CL)
.out:
        add     rsp, 40
        ret

; ask_line: RCX = a question, RDX = a first answer, or 0. The answer is in
; AskBuf. Carry set if it was Esc, or nothing.
ask_line:
        keep    rbx, rsi, rdi
        mov     rbx, rcx
        lea     rdi, [AskBuf]
        mov     byte [rdi], 0
        test    rdx, rdx
        jz      .show
        mov     rsi, rdx
        call    add_text                ; RDI = the end of the answer
.show:
        lea     rax, [t_empty]
        mov     [Msg], rax
        call    draw_all
        mov     qword [Msg], 0
        push    rdi
        sub     rsp, 8
        lea     rdi, [Line]
        mov     rsi, rbx
        call    add_text
        lea     rsi, [AskBuf]
        call    add_text
        mov     al, '_'                 ; the cursor
        stosb
        mov     byte [rdi], 0
        lea     rax, [Line]
        sub     rdi, rax
        mov     rsi, rdi                ; a long one: its end
        mov     ecx, GRID_X
        mov     rdx, [Rows]
        sub     rdx, 2
        mov     r9d, C_BRIGHT
        lea     r8, [Line]
        mov     r10, [Cols]
        sub     r10, GRID_X + 1
        mov     rax, rsi
        sub     rax, r10
        jle     .fits
        add     r8, rax
.fits:
        call    scr_field
        add     rsp, 8
        pop     rdi
        call    scr_show
        call    cursor_home
        dos     DOS_GETKEY
        mov     ecx, eax
        shr     ecx, 16
        cmp     ecx, K_ESC
        je      .no
        test    ecx, ecx
        jnz     .show
        cmp     al, 27
        je      .no
        cmp     al, 13
        je      .enter
        lea     rcx, [AskBuf]
        cmp     al, 8
        je      .back
        cmp     al, ' '
        jb      .show
        mov     rdx, rdi
        sub     rdx, rcx
        cmp     rdx, PATH_MAX - 8
        jae     .show
        stosb
        mov     byte [rdi], 0
        jmp     .show
.back:
        cmp     rdi, rcx
        je      .show
        dec     rdi
        mov     byte [rdi], 0
        jmp     .show
.enter:
        cmp     byte [AskBuf], 0
        je      .no
        clc
        jmp     .out
.no:
        stc
.out:
        give    rbx, rsi, rdi
        ret

; say_error: EAX = an error, or 0: the file isn't a typeface. A message, with
; AskBuf's name.
say_error:
        keep    rsi, rdi
        mov     esi, eax
        lea     rdi, [ErrLine]
        test    eax, eax
        jz      .not_font
        dos     DOS_ERRMSG, rsi
        mov     rsi, rax
        call    add_text
        jmp     .out
.not_font:
        lea     rsi, [AskBuf]
        call    add_text
        lea     rsi, [t_not_font]
        call    add_text
.out:
        lea     rax, [ErrLine]
        mov     [Msg], rax
        give    rsi, rdi
        ret

; ---------------------------------------------------------------------------
; k_help: F1
; ---------------------------------------------------------------------------
k_help:
        keep    rbx, rsi, rdi
        call    wipe
        lea     rsi, [t_help]
        xor     ebx, ebx                ; RBX = the row
.row:
        cmp     byte [rsi], 0
        je      .done
        lea     rdi, [Line]
.copy:
        lodsb
        cmp     al, 10
        je      .show
        stosb
        jmp     .copy
.show:
        mov     byte [rdi], 0
        mov     ecx, 2
        mov     rdx, rbx
        mov     r9d, C_TEXT
        test    ebx, ebx
        jnz     .color
        mov     r9d, C_BRIGHT
.color:
        call    put_text
        inc     ebx
        jmp     .row
.done:
        call    scr_show
        call    cursor_home
        dos     DOS_GETKEY
        give    rbx, rsi, rdi
        ret

t_title         db      ' FONTEDIT   ', 0
t_no_name       db      '(no name yet)', 0
t_changed       db      ' *', 0
t_gap           db      '   ', 0
t_by            db      ' x ', 0
t_for_game      db      ', for SP Basic', 0
t_for_screen    db      ', for SP-DOS', 39, 's screen', 0
t_letter        db      'Letter ', 0
t_look          db      ': ', 0
t_list          db      'All the letters (Tab goes there)', 0
t_empty         db      ' ', 0
t_in_table      db      'Choose a letter with the arrows. Enter: draw it', 0
t_pen_up        db      'Arrows move, Space: dot on or off, Enter: pen down', 0
t_pen_draw      db      'The pen draws as it moves. Enter: erase instead', 0
t_pen_erase     db      'The pen erases as it moves. Enter: pen up', 0
t_keys          db      ' F1 Help  F2 Save  F3 Open  F4 Copy  F5 Paste  F7 Mirror  F9 Try it  F10 Leave', 0
t_help          db      'FONTEDIT', 39, 's keys', 10
                db      10
                db      'Arrows           move the pen (or choose a letter, in the table)', 10
                db      'Space            the dot under the pen on or off', 10
                db      'Enter            the pen draws as it moves; again: it erases; again: up', 10
                db      'A character      go to that letter', 10
                db      'Page Up, Down    the letter before, the letter after', 10
                db      'Tab              to the table of letters and back', 10
                db      'Home, End        the start and the end of the row', 10
                db      10
                db      'F4, F5           copy the letter; paste it over another one', 10
                db      'F6               turn it a quarter (square letters only)', 10
                db      'F7, F8           mirror it left to right; turn it upside down', 10
                db      'Insert           the arrows move the whole letter, until Insert again', 10
                db      'Delete           make it empty', 10
                db      'Ctrl-R           dots on become off, and off on', 10
                db      'Ctrl-Z           undo the last change, and the ones before it', 10
                db      10
                db      'F9               see all the letters at their real size', 10
                db      'F2, F3, Ctrl-N   save; open another file; start new letters', 10
                db      'F10, Esc         leave', 10
                db      10
                db      'Press a key to go back.', 10, 0

; For each of the old PC's characters, the nearest one SP-DOS's text has.
Plain437        file    '..\basic\cp437.bin'
