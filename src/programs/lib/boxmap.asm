; ===========================================================================
; SP-DOS - programs\lib\boxmap.asm
;
; A map of little boxes, for programs that may take a while. Each box stands
; for a part of the work: white when it's not done yet, green when it's done,
; red when something was wrong there.
;
; The map is drawn over the screen, as pixels, only when the work has taken a
; second. What was under it is kept, and is there again afterwards. Nothing
; is drawn when the output isn't the screen, on a PC that can't draw pixels,
; or when the program has put 1 in MapQuiet.
;
;   map_init        a new piece of work
;   map_unit        which box does something belong to?
;   map_set         a box becomes green or red
;   map_tick        call this often: draws, and looks for Esc
;   map_end         take the map away
;
; The program reserves the variables with the macro map_data, at its end, and
; has to include 'lib\mapfont.asm' too.
;
; All places below are for a window of 640 by 408 pixels. On a large screen
; everything is twice, three or four times that size (MapScale).
; ===========================================================================

BOX_COLS        = 50
BOX_ROWS        = 20
BOX_MAX         = BOX_COLS * BOX_ROWS
BOX_STEP        = 12                    ; from one box to the next
BOX_X           = 20                    ; the first one
BOX_Y           = 36
MAP_WIDTH       = 640
MAP_HEIGHT      = 408
MAP_LINE        = 75                    ; characters in a line of text
MAP_DELAY       = 1000                  ; thousandths of a second to wait
MAP_EVERY       = 50                    ; and between two looks

MAP_ESC         = 0x17

BOX_TODO        = 0
BOX_OK          = 1
BOX_BAD         = 2

C_WINDOW        = 0xC0C0C0
C_TITLE         = 0x000080
C_EDGE          = 0x505050

macro map_data
{
align 8
MapTitle        dq      ?
MapUnits        dq      ?               ; how much work there is
MapBoxes        dq      ?               ; how many boxes are used
MapScale        dq      ?
MapX            dq      ?               ; the window's place, in real pixels
MapY            dq      ?
MapPerMs        dq      ?               ; the processor's counter
MapStart        dq      ?
MapLast         dq      ?
MapUnder        dq      ?               ; the pixels that were there
MapCan          db      ?               ; 1: a map can be drawn
MapShown        db      ?               ; 1: it's on the screen
MapQuiet        db      ?               ; 1: the program doesn't want one
MapNoEsc        db      ?               ; 1: Esc doesn't stop this
align 8
MapRec          rb      BL_SIZE
MapColor        rq      1
MapState        rb      BOX_MAX
MapNum          rb      96
MapPixels       rd      MAP_LINE * 8 * 4 * 16 * 4
}

; map_clock: RAX = the processor's counter.
map_clock:
        rdtsc
        shl     rdx, 32
        or      rax, rdx
        ret

; map_ms: RAX = thousandths of a second since map_init.
map_ms:
        sub     rsp, 8
        call    map_clock
        sub     rax, [MapStart]
        xor     edx, edx
        div     qword [MapPerMs]
        add     rsp, 8
        ret

; ---------------------------------------------------------------------------
; map_init: RCX = the window's title, RDX = how many units of work there are
; (clusters, or blocks).
; ---------------------------------------------------------------------------
map_init:
        push    rbx
        push    rdi
        sub     rsp, 40
        mov     [MapTitle], rcx
        test    rdx, rdx
        jnz     .some
        inc     rdx
.some:
        mov     [MapUnits], rdx
        mov     eax, BOX_MAX
        cmp     rdx, rax
        cmovb   rax, rdx
        mov     [MapBoxes], rax
        mov     byte [MapShown], 0
        mov     byte [MapCan], 0
        lea     rdi, [MapState]
        mov     ecx, BOX_MAX
        xor     eax, eax
        rep     stosb
        cmp     qword [MapPerMs], 0
        jne     .timed
        call    map_clock
        mov     rbx, rax
        dos     DOS_WAIT, 20000
        call    map_clock
        sub     rax, rbx
        xor     edx, edx
        mov     ecx, 20
        div     rcx
        or      rax, 1
        mov     [MapPerMs], rax
.timed:
        call    map_clock
        mov     [MapStart], rax
        mov     [MapLast], rax
        cmp     byte [MapQuiet], 0
        jne     .out
        dos     DOS_ISCONSOLE, STDOUT
        jc      .out
        test    rax, rax
        jz      .out
        dos     DOS_GFXINFO
        jc      .out
        mov     rbx, rax                ; RBX = the width, RDI = the height
        mov     rdi, rdx
        cmp     rbx, MAP_WIDTH
        jb      .out
        cmp     rdi, MAP_HEIGHT
        jb      .out
        mov     rax, rdi                ; a window of about half the height
        xor     edx, edx
        mov     ecx, 700
        div     rcx
        mov     rcx, rax
        mov     rax, rbx
        xor     edx, edx
        mov     r8d, 1000
        div     r8
        cmp     rcx, rax
        cmova   rcx, rax
        mov     eax, 4
        cmp     rcx, rax
        cmova   rcx, rax
        mov     eax, 1
        cmp     rcx, rax
        cmovb   rcx, rax
        mov     [MapScale], rcx
        imul    rax, rcx, MAP_WIDTH
        sub     rbx, rax
        shr     rbx, 1
        mov     [MapX], rbx
        imul    rax, rcx, MAP_HEIGHT
        sub     rdi, rax
        shr     rdi, 1
        mov     [MapY], rdi
        mov     byte [MapCan], 1
.out:
        add     rsp, 40
        pop     rdi
        pop     rbx
        ret

; map_unit: RCX = a unit, from 0. Returns RAX = its box.
map_unit:
        mov     rax, rcx
        mul     qword [MapBoxes]
        div     qword [MapUnits]
        cmp     rax, [MapBoxes]
        jb      .out
        mov     rax, [MapBoxes]
        dec     rax
.out:
        ret

; map_set: RCX = a box, DL = BOX_OK or BOX_BAD. A red box stays red.
map_set:
        lea     rax, [MapState]
        cmp     dl, [rax + rcx]
        jbe     .out
        mov     [rax + rcx], dl
        cmp     byte [MapShown], 0
        jne     map_box
.out:
        ret

; map_box: draw box RCX.
map_box:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, rcx
        mov     rax, rcx
        xor     edx, edx
        mov     ecx, BOX_COLS
        div     rcx
        imul    rsi, rdx, BOX_STEP
        add     rsi, BOX_X
        imul    rdi, rax, BOX_STEP
        add     rdi, BOX_Y
        lea     rax, [MapState]
        movzx   ebx, byte [rax + rbx]
        call    map_draw_box
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; map_draw_box: at RSI, RDI, with color number RBX: an edge and the inside.
map_draw_box:
        sub     rsp, 40
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8d, BOX_STEP - 2
        mov     r9d, r8d
        mov     eax, C_EDGE
        call    map_fill
        lea     rcx, [rsi + 1]
        lea     rdx, [rdi + 1]
        mov     r8d, BOX_STEP - 4
        mov     r9d, r8d
        lea     rax, [BoxColors]
        mov     eax, [rax + rbx * 4]
        call    map_fill
        add     rsp, 40
        ret

; map_fill: RCX, RDX = a place in the window, R8, R9 = a size, EAX = a color.
map_fill:
        sub     rsp, 40
        mov     [MapColor], rax
        lea     rax, [MapColor]
        mov     qword [MapRec + BL.Pixels], rax
        mov     qword [MapRec + BL.What], BLT_FILL
        mov     qword [MapRec + BL.Stride], 0
        imul    r8, [MapScale]
        mov     qword [MapRec + BL.Width], r8
        imul    r9, [MapScale]
        mov     qword [MapRec + BL.Height], r9
        call    map_place
        dos     DOS_BLT, addr MapRec
        add     rsp, 40
        ret
; map_place: RCX, RDX = a place in the window, into MapRec.
map_place:
        imul    rcx, [MapScale]
        add     rcx, [MapX]
        mov     qword [MapRec + BL.X], rcx
        imul    rdx, [MapScale]
        add     rdx, [MapY]
        mov     qword [MapRec + BL.Y], rdx
        ret

; ---------------------------------------------------------------------------
; map_text: RCX, RDX = a place in the window, RAX = a string, R8 = a color for
; the letters, R9 = one behind them, R10 = how many characters to draw (up to
; MAP_LINE): spaces after a shorter string.
; ---------------------------------------------------------------------------
map_text:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 32
        mov     rsi, rax                ; RSI = the string
        mov     r12, r10
        call    map_place
        imul    r10, [MapScale]         ; R15 = bytes in a row of pixels
        shl     r10, 3
        mov     qword [MapRec + BL.Width], r10
        shl     r10, 2
        mov     r15, r10
        mov     qword [MapRec + BL.Stride], r10
        mov     rax, [MapScale]
        shl     rax, 4
        mov     qword [MapRec + BL.Height], rax
        lea     rax, [MapPixels]
        mov     qword [MapRec + BL.Pixels], rax
        mov     qword [MapRec + BL.What], BLT_DRAW
        xor     ebx, ebx                ; RBX = a row of the letters, 0 to 15
.row:
        mov     rax, rbx
        imul    rax, [MapScale]
        imul    rax, r15
        lea     rdi, [MapPixels]
        add     rdi, rax                ; RDI = where the row goes
        mov     r14, rdi
        mov     r11, rsi                ; R11 = the next character
        mov     r13, r12                ; R13 = characters left
.char:
        movzx   eax, byte [r11]
        test    eax, eax
        jz      .blank
        inc     r11
        jmp     .have
.blank:
        mov     eax, ' '
.have:
        shl     eax, 4
        add     eax, ebx
        lea     rdx, [MapFont]
        movzx   r10d, byte [rdx + rax]  ; R10 = its 8 pixels
        mov     edx, 8
.pixel:
        test    r10d, 0x80
        mov     eax, r9d
        cmovnz  eax, r8d
        mov     ecx, dword [MapScale]
        rep     stosd
        add     r10d, r10d
        dec     edx
        jnz     .pixel
        dec     r13
        jnz     .char
        mov     rdx, [MapScale]         ; the same row again, on a large screen
.again:
        dec     rdx
        jz      .next
        push    rsi
        mov     rsi, r14
        mov     rcx, r15
        rep     movsb
        pop     rsi
        jmp     .again
.next:
        inc     ebx
        cmp     ebx, 16
        jb      .row
        dos     DOS_BLT, addr MapRec
        add     rsp, 32
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; map_label: as map_text, black on the window, in all of a line. RDX = its
; place from the top, RAX = the string.
map_label:
        mov     ecx, BOX_X
        xor     r8d, r8d
        mov     r9d, C_WINDOW
        mov     r10d, MAP_LINE
        jmp     map_text

; ---------------------------------------------------------------------------
; map_open: keep what's on the screen there, and draw the window. If there's
; no memory for that, there's no map.
; ---------------------------------------------------------------------------
map_open:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rcx, MAP_WIDTH * MAP_HEIGHT * 4
        imul    rcx, [MapScale]
        imul    rcx, [MapScale]
        dos     DOS_ALLOC, rcx
        jc      .cant
        mov     [MapUnder], rax
        mov     ecx, BLT_READ
        call    map_under
        jc      .free
        mov     byte [MapShown], 1
        xor     ecx, ecx
        xor     edx, edx
        mov     r8d, MAP_WIDTH
        mov     r9d, MAP_HEIGHT
        mov     eax, C_EDGE
        call    map_fill
        mov     ecx, 1
        mov     edx, 1
        mov     r8d, MAP_WIDTH - 2
        mov     r9d, MAP_HEIGHT - 2
        mov     eax, C_WINDOW
        call    map_fill
        mov     ecx, 1
        mov     edx, 1
        mov     r8d, MAP_WIDTH - 2
        mov     r9d, 23
        mov     eax, C_TITLE
        call    map_fill
        mov     ecx, 10
        mov     edx, 5
        mov     rax, [MapTitle]
        mov     r8d, 0xFFFFFF
        mov     r9d, C_TITLE
        mov     r10d, MAP_LINE
        call    map_text
        xor     ebx, ebx
.box:
        mov     rcx, rbx
        call    map_box
        inc     rbx
        cmp     rbx, [MapBoxes]
        jb      .box
        xor     ebx, ebx                ; what the colors mean
.key:
        imul    rsi, rbx, 190
        add     rsi, BOX_X
        mov     edi, 291
        call    map_draw_box
        lea     rcx, [rsi + 18]
        mov     edx, 288
        lea     rax, [BoxWords]
        imul    r8, rbx, 20
        add     rax, r8
        xor     r8d, r8d
        mov     r9d, C_WINDOW
        mov     r10d, 19
        call    map_text
        inc     ebx
        cmp     ebx, 3
        jb      .key
        lea     rax, [t_mapesc]
        cmp     byte [MapNoEsc], 0
        je      .hint
        lea     rax, [t_mapnoesc]
.hint:
        mov     edx, 380
        call    map_label
        jmp     .out
.free:
        dos     DOS_FREE, [MapUnder]
.cant:
        mov     byte [MapCan], 0
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; map_under: RCX = BLT_READ or BLT_DRAW: the window's part of the screen.
map_under:
        sub     rsp, 40
        mov     qword [MapRec + BL.What], rcx
        mov     rax, [MapUnder]
        mov     qword [MapRec + BL.Pixels], rax
        mov     qword [MapRec + BL.Stride], 0
        mov     rax, [MapScale]
        imul    rcx, rax, MAP_WIDTH
        mov     qword [MapRec + BL.Width], rcx
        imul    rcx, rax, MAP_HEIGHT
        mov     qword [MapRec + BL.Height], rcx
        mov     rax, [MapX]
        mov     qword [MapRec + BL.X], rax
        mov     rax, [MapY]
        mov     qword [MapRec + BL.Y], rax
        dos     DOS_BLT, addr MapRec
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; map_tick: RCX = what's being done, RDX = how much is done, R8 = of how
; much. It costs next to nothing to call this often: it does something only
; every MAP_EVERY thousandths of a second. Carry set if Esc was pressed.
; ---------------------------------------------------------------------------
map_tick:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, rcx
        mov     rsi, rdx
        mov     rdi, r8
        rdtsc
        shl     rdx, 32
        or      rax, rdx
        mov     rcx, rax
        sub     rax, [MapLast]
        xor     edx, edx
        div     qword [MapPerMs]
        cmp     rax, MAP_EVERY
        jb      .go_on
        mov     [MapLast], rcx
        cmp     byte [MapNoEsc], 0      ; Esc?
        jne     .draw
        dos     DOS_KEYPEEK
        jc      .draw
        shr     eax, 16
        cmp     eax, MAP_ESC
        jne     .other
        dos     DOS_GETKEY
        jmp     .stop
.other:
        cmp     byte [MapShown], 0      ; (another key: keep it for later, but
        je      .draw                   ; not with the map on the screen)
        dos     DOS_GETKEY
.draw:
        cmp     byte [MapCan], 0
        je      .go_on
        cmp     byte [MapShown], 0
        jne     .lines
        call    map_ms
        cmp     rax, MAP_DELAY
        jb      .go_on
        call    map_open
        cmp     byte [MapShown], 0
        je      .go_on
.lines:
        mov     rax, rbx
        mov     edx, 320
        call    map_label
        mov     rax, rsi                ; how far: 45% done, 1:07
        mov     ecx, 100
        mul     rcx
        test    rdi, rdi
        jz      .go_on
        div     rdi
        mov     ecx, 100
        cmp     rax, rcx
        cmova   rax, rcx
        lea     rdi, [MapNum]
        call    map_number
        lea     rsi, [t_mapdone]
.copy:
        lodsb
        stosb
        test    al, al
        jnz     .copy
        dec     rdi
        call    map_ms
        xor     edx, edx
        mov     ecx, 60000
        div     rcx
        mov     esi, edx
        call    map_number              ; minutes
        mov     al, ':'
        stosb
        mov     eax, esi
        xor     edx, edx
        mov     ecx, 10000
        div     ecx
        add     al, '0'
        stosb
        mov     eax, edx
        xor     edx, edx
        mov     ecx, 1000
        div     ecx
        add     al, '0'
        stosb
        mov     byte [rdi], 0
        lea     rax, [MapNum]
        mov     edx, 344
        call    map_label
.go_on:
        clc
        jmp     .out
.stop:
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; map_number: the number RAX, as text, at RDI (moved past it).
map_number:
        mov     ecx, 10
        xor     edx, edx
        div     rcx
        test    rax, rax
        jz      .last
        push    rdx
        call    map_number
        pop     rdx
.last:
        lea     eax, [rdx + '0']
        stosb
        ret

; map_end: take the map away, and put back what was there.
map_end:
        sub     rsp, 40
        cmp     byte [MapShown], 0
        je      .out
        mov     ecx, BLT_DRAW
        call    map_under
        dos     DOS_FREE, [MapUnder]
        mov     byte [MapShown], 0
.out:
        mov     byte [MapCan], 0
        add     rsp, 40
        ret

BoxColors       dd      0xFFFFFF, 0x00A000, 0xE00000
BoxWords        db      'Not done yet', 8 dup 0
                db      'Done, all right', 5 dup 0
                db      'Done, with an error', 0
t_mapdone       db      '% done, time ', 0
t_mapesc        db      'Esc stops.', 0
t_mapnoesc      db      'Please wait, and don''t switch the PC off.', 0
