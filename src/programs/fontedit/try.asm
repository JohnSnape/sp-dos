; ===========================================================================
; SP-DOS - programs\fontedit\try.asm
;
; The letters as they'll really look, drawn with pixels (DOS_BLT).
;
;   k_try           F9: all of them, some text, and a pattern of this one
;   preview         the letters in the table, and this one below it
;
; The second needs to know exactly where the text is on the screen. That's only
; certain when SP-DOS draws the text itself, so it's there after MODE -G.
; ===========================================================================

; ---------------------------------------------------------------------------
; video_init: how many pixels does the screen have? Carry set if SP-DOS can't
; draw any.
; ---------------------------------------------------------------------------
video_init:
        sub     rsp, 40
        dos     DOS_GFXINFO
        jc      .out
        mov     [VideoWidth], rax
        mov     [VideoHeight], rdx
.out:
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; pixel_letter: EAX = a letter's number, RCX = the column of its left pixel,
; RDX = the row of its top one. Nothing is drawn if it isn't all on the screen.
; Keeps RCX and RDX.
; ---------------------------------------------------------------------------
pixel_letter:
        keep    rbx, rsi, rdi, r12, r13, r14, r15
        mov     r12, rcx
        mov     r13, rdx
        mov     r14, [TryScale]
        mov     rcx, [FontRec + FT.Width]
        imul    rcx, r14
        mov     rdx, [FontRec + FT.Height]
        imul    rdx, r14
        mov     [BltRec + BL.Width], rcx
        mov     [BltRec + BL.Height], rdx
        add     rcx, r12
        cmp     rcx, [VideoWidth]
        ja      .out
        add     rdx, r13
        cmp     rdx, [VideoHeight]
        ja      .out
        imul    rax, [LetterBytes]
        lea     rsi, [Letters]
        add     rsi, rax                ; RSI = its lines
        lea     rdi, [TryPixels]
        xor     ebx, ebx                ; EBX = the line
.line:
        mov     r15, r14                ; each line as often as the scale says
.again:
        xor     edx, edx                ; EDX = the dot
.dot:
        mov     eax, edx
        shr     eax, 3
        mov     al, [rsi + rax]
        mov     ecx, edx
        and     ecx, 7
        shl     al, cl                  ; its bit, at the top
        test    al, al
        mov     eax, dword [TryFore]
        js      .color
        mov     eax, dword [TryBack]
.color:
        mov     rcx, r14
        rep     stosd
        inc     edx
        cmp     edx, dword [FontRec + FT.Width]
        jb      .dot
        dec     r15
        jnz     .again
        mov     eax, dword [FontRec + FT.Width]
        add     eax, 7
        shr     eax, 3
        add     rsi, rax
        inc     ebx
        cmp     ebx, dword [FontRec + FT.Height]
        jb      .line
        lea     rax, [TryPixels]
        mov     [BltRec + BL.Pixels], rax
        mov     qword [BltRec + BL.What], BLT_DRAW
        mov     [BltRec + BL.X], r12
        mov     [BltRec + BL.Y], r13
        mov     rax, [BltRec + BL.Width]
        shl     rax, 2
        mov     [BltRec + BL.Stride], rax
        dos     DOS_BLT, addr BltRec
.out:
        mov     rcx, r12
        mov     rdx, r13
        give    rbx, rsi, rdi, r12, r13, r14, r15
        ret

; pixel_next: RCX = a letter's left: the next one's. (Keeps the others.)
pixel_next:
        push    rax
        mov     rax, [FontRec + FT.Width]
        imul    rax, [TryScale]
        add     rcx, rax
        pop     rax
        ret
; pixel_down: RDX = a row of letters' top: the next one's.
pixel_down:
        push    rax
        mov     rax, [FontRec + FT.Height]
        imul    rax, [TryScale]
        add     rdx, rax
        pop     rax
        ret

; pixel_text: RSI = a string, RCX and RDX = where. In a file for SP Basic the
; numbers of the ordinary letters are the same. Keeps RDX.
pixel_text:
        sub     rsp, 8
.next:
        lodsb
        test    al, al
        jz      .out
        movzx   eax, al
        call    pixel_letter
        call    pixel_next
        jmp     .next
.out:
        add     rsp, 8
        ret

; ---------------------------------------------------------------------------
; k_try: F9
; ---------------------------------------------------------------------------
TRY_COLS        = 32
TRY_ROWS        = 15
TRY_EDGE        = 16                    ; pixels round it

k_try:
        keep    rbx, rsi, rdi, r12
        call    video_init
        jc      .cant
        ; As large as fits, up to four times.
        mov     ebx, 5
.smaller:
        dec     ebx
        jz      .one
        mov     rax, [FontRec + FT.Width]
        imul    rax, rax, TRY_COLS
        imul    rax, rbx
        add     rax, TRY_EDGE * 2
        cmp     rax, [VideoWidth]
        ja      .smaller
        mov     rax, [FontRec + FT.Height]
        imul    rax, rax, TRY_ROWS
        imul    rax, rbx
        add     rax, TRY_EDGE * 2
        cmp     rax, [VideoHeight]
        ja      .smaller
        jmp     .scale
.one:
        mov     ebx, 1
.scale:
        mov     [TryScale], rbx
        mov     qword [TryFore], 0xFFFFFF
        mov     qword [TryBack], 0x000080
        lea     rax, [TryBack]          ; the whole screen blue
        mov     [BltRec + BL.Pixels], rax
        mov     qword [BltRec + BL.What], BLT_FILL
        mov     qword [BltRec + BL.X], 0
        mov     qword [BltRec + BL.Y], 0
        mov     rax, [VideoWidth]
        mov     [BltRec + BL.Width], rax
        mov     rax, [VideoHeight]
        mov     [BltRec + BL.Height], rax
        mov     qword [BltRec + BL.Stride], 0
        dos     DOS_BLT, addr BltRec

        xor     ebx, ebx                ; all 256, 32 in a row
        mov     ecx, TRY_EDGE
        mov     edx, TRY_EDGE
.letter:
        mov     eax, ebx
        call    pixel_letter
        call    pixel_next
        inc     ebx
        test    ebx, TRY_COLS - 1
        jnz     .more
        mov     ecx, TRY_EDGE
        call    pixel_down
.more:
        cmp     ebx, 256
        jb      .letter

        call    pixel_down              ; some text
        mov     ecx, TRY_EDGE
        lea     rsi, [t_try1]
        call    pixel_text
        call    pixel_down
        mov     ecx, TRY_EDGE
        lea     rsi, [t_try2]
        call    pixel_text
        call    pixel_down

        mov     qword [TryFore], 0xFFFF55
        mov     r12d, 3                 ; and this letter, side by side: a wall
.wall:                                  ; or a field of it
        call    pixel_down
        mov     ecx, TRY_EDGE
        mov     ebx, TRY_COLS
.brick:
        mov     eax, [Letter]
        call    pixel_letter
        call    pixel_next
        dec     ebx
        jnz     .brick
        dec     r12d
        jnz     .wall

        dos     DOS_GETKEY
        dos     DOS_COLOR, C_TEXT       ; all the text again
        dos     DOS_CLEAR
        call    scr_forget
        mov     byte [ListStale], 1
        jmp     .out
.cant:
        lea     rax, [t_no_pixels]
        mov     [Msg], rax
.out:
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; text_pixels: does SP-DOS draw the text itself? Then RealList = 1, and CellW
; and CellH are the size of a character.
; ---------------------------------------------------------------------------
text_pixels:
        sub     rsp, 40
        dos     DOS_TEXTMODE, -1
        jc      .out
        cmp     rax, -1                 ; (none of the firmware's text modes)
        jne     .out
        call    video_init
        jc      .out
        mov     rax, [VideoWidth]
        xor     edx, edx
        div     qword [Cols]
        mov     [CellW], rax
        mov     rax, [VideoHeight]
        xor     edx, edx
        div     qword [Rows]
        mov     [CellH], rax
        mov     byte [RealList], 1
.out:
        add     rsp, 40
        ret

; scale_for: RCX, RDX = a width and a height in pixels. TryScale = the largest
; scale at which a letter fits, 4 at most. Carry set if it doesn't fit at all.
scale_for:
        mov     r8, rdx
        mov     rax, rcx
        xor     edx, edx
        div     qword [FontRec + FT.Width]
        mov     r9, rax
        mov     rax, r8
        xor     edx, edx
        div     qword [FontRec + FT.Height]
        cmp     rax, r9
        cmova   rax, r9
        mov     ecx, 4
        cmp     rax, rcx
        cmova   rax, rcx
        mov     [TryScale], rax
        cmp     rax, 1                  ; (carry if it's 0)
        ret

; ---------------------------------------------------------------------------
; preview: the letters in the table, and this one at its real size below it.
; ---------------------------------------------------------------------------
preview:
        keep    rbx, rsi, rdi, r12
        cmp     byte [RealList], 0
        je      .out
        mov     rcx, [CellW]
        add     rcx, rcx
        mov     rdx, [CellH]
        call    scale_for
        jnc     .list
        mov     qword [TryScale], 1     ; (too large: the place stays empty)
.list:
        cmp     byte [ListStale], 0
        je      .changed
        mov     byte [ListStale], 0
        mov     qword [TryBack], 0      ; nothing left from a larger letter
        lea     rax, [TryBack]
        mov     [BltRec + BL.Pixels], rax
        mov     qword [BltRec + BL.What], BLT_FILL
        imul    rax, [CellW], LIST_X + 4
        mov     [BltRec + BL.X], rax
        neg     rax
        add     rax, [VideoWidth]
        mov     [BltRec + BL.Width], rax
        imul    rax, [CellH], LIST_Y + 17
        mov     [BltRec + BL.Y], rax
        mov     rax, [Rows]
        sub     rax, LIST_Y + 17 + 2
        jle     .letters
        imul    rax, [CellH]
        mov     [BltRec + BL.Height], rax
        mov     qword [BltRec + BL.Stride], 0
        dos     DOS_BLT, addr BltRec
.letters:
        xor     ebx, ebx
.all:
        mov     eax, ebx
        call    list_letter
        inc     ebx
        cmp     ebx, 256
        jb      .all
.changed:
        mov     eax, [ListLast]
        call    list_letter
        mov     eax, [Letter]
        mov     [ListLast], eax
        call    list_letter

        mov     rcx, [VideoWidth]       ; as large as fits above the message
        mov     rdx, [Rows]
        sub     rdx, LIST_Y + 17 + 2
        jle     .out
        imul    rdx, [CellH]
        call    scale_for
        jc      .out
        mov     qword [TryFore], 0xFFFFFF
        mov     qword [TryBack], 0x000080
        imul    rcx, [CellW], LIST_X + 4
        imul    rdx, [CellH], LIST_Y + 17
        mov     eax, [Letter]
        call    pixel_letter
        call    pixel_next
        call    pixel_next
        mov     ebx, 5
.row:
        mov     eax, [Letter]
        call    pixel_letter
        call    pixel_next
        dec     ebx
        jnz     .row
.out:
        give    rbx, rsi, rdi, r12
        ret

; list_letter: EAX = a letter: draw it in its place in the table, on red or
; cyan if it's the one that's being drawn.
list_letter:
        keep    rbx, rsi, rdi
        mov     ebx, eax
        mov     qword [TryFore], 0xFFFFFF
        mov     qword [TryBack], 0x0000AA
        cmp     ebx, [Letter]
        jne     .color
        mov     qword [TryBack], 0x00AAAA
        cmp     byte [InTable], 0
        je      .color
        mov     qword [TryBack], 0xAA0000
.color:
        mov     ecx, ebx
        and     ecx, 15
        add     ecx, ecx
        add     ecx, LIST_X + 4
        imul    rcx, [CellW]
        mov     edx, ebx
        shr     edx, 4
        add     edx, LIST_Y
        imul    rdx, [CellH]
        mov     rsi, rcx
        mov     rdi, rdx
        lea     rax, [TryBack]          ; its place...
        mov     [BltRec + BL.Pixels], rax
        mov     qword [BltRec + BL.What], BLT_FILL
        mov     [BltRec + BL.X], rcx
        mov     [BltRec + BL.Y], rdx
        mov     rax, [CellW]
        add     rax, rax
        mov     [BltRec + BL.Width], rax
        mov     rax, [CellH]
        mov     [BltRec + BL.Height], rax
        mov     qword [BltRec + BL.Stride], 0
        dos     DOS_BLT, addr BltRec
        mov     rax, [FontRec + FT.Width]       ; ...and the letter, if it fits
        imul    rax, [TryScale]
        mov     rcx, [CellW]
        add     rcx, rcx
        sub     rcx, rax
        jb      .out
        mov     rax, [FontRec + FT.Height]
        imul    rax, [TryScale]
        mov     rdx, [CellH]
        sub     rdx, rax
        jb      .out
        shr     rcx, 1
        add     rcx, rsi
        shr     rdx, 1
        add     rdx, rdi
        mov     eax, ebx
        call    pixel_letter
.out:
        give    rbx, rsi, rdi
        ret

t_try1          db      'The quick brown fox jumps over', 0
t_try2          db      'the lazy dog. 0123456789 !?&$%', 0
t_no_pixels     db      'This PC', 39, 's firmware can', 39, 't draw pixels.', 0
