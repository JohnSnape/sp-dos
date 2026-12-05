; ===========================================================================
; SP-DOS - fw\console.asm
;
; Chapter 4: the screen and the keyboard.
;
; This is the first part of SP-DOS's *firmware layer*: the code that talks
; to the UEFI firmware so that the rest of SP-DOS doesn't have to. Inside
; SP-DOS, text is kept in ordinary 8-bit characters (one byte each, ending
; in a 0 byte). The firmware wants 16-bit characters, so these routines
; convert on the way out and on the way in.
;
;   con_init        find the screen and keyboard; note the screen's size
;   con_out16       print a 16-bit string (the firmware's own form)
;   con_puts        print an 8-bit string; "\n" (10) starts a new line
;   con_putc        print one character
;   con_hex         print a number in hex, with a chosen number of digits
;   con_clear       clear the screen
;   con_color       set the colors for what is printed next
;   con_goto        move the cursor
;   con_where       find out where the cursor is
;   con_cursor_on   show the cursor
;   con_readline    read a whole line, with editing
;
; Since chapter 28 the keyboard has a file of its own, fw\keyboard.asm:
; con_getkey and con_peekkey are there, with SP-DOS's key buffer.
;
; In a resolution chosen with MODE -G the firmware's text can't be used, and
; these routines go to fw\pixtext.asm instead (PxOn = 1).
;
; Every routine follows the firmware's calling convention: arguments in
; RCX, RDX, R8, R9; result in RAX; RBX, RSI, RDI, RBP and R12-R15 kept.
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; con_init: remember where the screen and keyboard tables are, and how big
; the screen is. Call once, before anything else here.
; ---------------------------------------------------------------------------
con_init:
        sub     rsp, 40
        mov     rax, [SystemTable]
        mov     rdx, [rax + SYSTEM_TABLE.ConOut]
        mov     [ConOut], rdx
        mov     rdx, [rax + SYSTEM_TABLE.ConIn]
        mov     [ConIn], rdx

        ; Ask how many columns and rows the current text mode has.
        ; QueryMode(This, ModeNumber, &Columns, &Rows)
        mov     rax, [ConOut]
        mov     rdx, [rax + TEXT_OUTPUT.Mode]
        mov     edx, [rdx + OUTPUT_MODE.Mode]   ; the mode in use
        uefi    [rax + TEXT_OUTPUT.QueryMode], rax, rdx, addr ScreenCols, addr ScreenRows
        test    rax, rax
        jns     .done
        mov     qword [ScreenCols], 80          ; if it can't say, assume 80 x 25
        mov     qword [ScreenRows], 25
.done:
        call    con_cursor_on           ; it may start out hidden
        call    key_init                ; the keyboard (chapter 28)
        add     rsp, 40
        ret

; @book-begin cursor
; ---------------------------------------------------------------------------
; con_cursor_on: show the cursor. The firmware may start a program with the
; cursor hidden, and QEMU's does.
; ---------------------------------------------------------------------------
con_cursor_on:
        sub     rsp, 40
        mov     rax, [ConOut]
        uefi    [rax + TEXT_OUTPUT.EnableCursor], rax, 1
        add     rsp, 40
        ret
; @book-end

; @book-begin modes
; ---------------------------------------------------------------------------
; con_mode_info: RCX = a text mode's number, or -1 (chapter 25).
;   -1: returns RAX = the mode in use, RDX = how many modes there are. RAX is
;     -1 if it's none of them: a resolution chosen with MODE -G.
;   A mode: returns RAX = its columns, RDX = its rows; carry set
;   (ERR_BAD_NUMBER) if there's no such mode or the screen can't use it.
;
; Every screen has mode 0, 80 x 25. The rest depend on the PC and its
; screen: the firmware numbers whatever it offers 1, 2, 3... and QueryMode
; says how big each one is, or that this screen can't show it.
; ---------------------------------------------------------------------------
con_mode_info:
        sub     rsp, 56
        mov     rax, [ConOut]
        mov     r8, [rax + TEXT_OUTPUT.Mode]
        mov     edx, [r8 + OUTPUT_MODE.MaxMode]
        cmp     rcx, -1
        jne     .one
        mov     eax, [r8 + OUTPUT_MODE.Mode]
        cmp     byte [PxOn], 0
        je      .ok
        or      rax, -1
        jmp     .ok
.one:
        cmp     rcx, rdx
        jae     .bad                    ; (also catches other negatives)
        mov     rdx, rcx
        uefi    [rax + TEXT_OUTPUT.QueryMode], rax, rdx, addr rsp + 32, addr rsp + 40
        test    rax, rax
        js      .bad
        mov     rax, [rsp + 32]
        mov     rdx, [rsp + 40]
.ok:
        lea     rsp, [rsp + 56]
        clc
        ret
.bad:
        mov     eax, ERR_BAD_NUMBER
        lea     rsp, [rsp + 56]
        stc
        ret

; ---------------------------------------------------------------------------
; con_set_mode: RCX = a text mode. Switches the screen to it, which clears
; the screen, and remembers its size for everything that asks (DOS_SCREEN).
; Carry set: ERR_BAD_NUMBER (no such mode) or ERR_FIRMWARE.
; ---------------------------------------------------------------------------
con_set_mode:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        call    con_mode_info           ; can the screen use it?
        jc      .out
        call    px_stop                 ; back from MODE -G
        mov     rax, [ConOut]
        uefi    [rax + TEXT_OUTPUT.SetMode], rax, rbx
        test    rax, rax
        js      .fail
        mov     rcx, rbx
        call    con_mode_info
        mov     [ScreenCols], rax
        mov     [ScreenRows], rdx
        call    con_cursor_on           ; the new mode may have hidden it
        clc
        jmp     .out
.fail:
        mov     eax, ERR_FIRMWARE
        stc
.out:
        lea     rsp, [rsp + 32]         ; (LEA and POP leave the carry alone)
        pop     rbx
        ret
; @book-end


; ---------------------------------------------------------------------------
; con_out16: print a 16-bit (UCS-2) string. RCX = its address. With PxOn it
; goes only to the screens that aren't pixels: con_puts has done the rest.
; ---------------------------------------------------------------------------
con_out16:
        sub     rsp, 40
        mov     rdx, rcx
        cmp     byte [PxOn], 0
        jne     .others
        mov     rax, [ConOut]
        uefi    [rax + TEXT_OUTPUT.OutputString], rax, rdx
        add     rsp, 40
        ret
.others:
        mov     ecx, TEXT_OUTPUT.OutputString
        call    px_others
        add     rsp, 40
        ret

; @book-begin puts
; ---------------------------------------------------------------------------
; con_puts: print an 8-bit string. RCX = its address (ending in a 0 byte).
;
; The firmware only takes 16-bit text, so the characters are copied into
; a 16-bit buffer on the stack, up to 64 at a time, and each full buffer is
; handed to the firmware. A line feed (10) becomes carriage return + line
; feed (13, 10), so "\n" in SP-DOS always starts a fresh line.
; ---------------------------------------------------------------------------
con_puts:
        push    rsi
        sub     rsp, 32 + 144           ; shadow space + a 72-character buffer
        mov     rsi, rcx                ; RSI walks along the 8-bit string
        cmp     byte [PxOn], 0          ; does SP-DOS draw the letters?
        je      .chunk
        xor     edx, edx
.length:
        cmp     byte [rcx + rdx], 0
        je      .draw
        inc     rdx
        jmp     .length
.draw:
        call    px_write
        cmp     qword [PxOtherN], 0     ; is there another screen?
        je      .finished

.chunk:
        lea     rdx, [rsp + 32]         ; RDX = where the next 16-bit char goes
        xor     ecx, ecx                ; ECX = characters in the buffer
.next:
        movzx   eax, byte [rsi]         ; one 8-bit character, widened
        test    eax, eax
        jz      .last                   ; the 0 at the end of the string
        inc     rsi
        cmp     eax, 0x80               ; Windows-1252's 128-159 (chapter
        jb      .ascii                  ; 28): the firmware's font hasn't
        cmp     eax, 0xA0               ; got them, so a look-alike
        jae     .ascii
        lea     r8, [Lookalike]
        movzx   eax, byte [r8 + rax - 0x80]
.ascii:
        cmp     eax, 10                 ; a line feed?
        jne     .store
        mov     word [rdx], 13          ; put a carriage return first
        add     rdx, 2
        inc     ecx
.store:
        mov     [rdx], ax               ; store it as 16 bits
        add     rdx, 2
        inc     ecx
        cmp     ecx, 64                 ; buffer nearly full?
        jb      .next
        mov     word [rdx], 0           ; yes: end it, print it, carry on
        lea     rcx, [rsp + 32]
        call    con_out16
        jmp     .chunk

.last:
        mov     word [rdx], 0           ; end the last piece and print it
        lea     rcx, [rsp + 32]
        call    con_out16
.finished:
        add     rsp, 32 + 144
        pop     rsi
        ret
; @book-end

; ---------------------------------------------------------------------------
; con_write: print RDX bytes starting at RCX (they need not end in a 0).
; A line feed (10) starts a new line; carriage returns (13) are skipped,
; since text files from Windows end their lines with 13, 10. Used for the
; console's file handles (1 and 2).
; ---------------------------------------------------------------------------
con_write:
        push    rsi
        push    rdi
        sub     rsp, 32 + 264           ; shadow space + a 256-character buffer
        mov     rsi, rcx
        mov     rdi, rdx
.chunk:
        xor     ecx, ecx                ; RCX = characters in the buffer
.next:
        test    rdi, rdi
        jz      .print
        mov     al, [rsi]
        inc     rsi
        dec     rdi
        cmp     al, 13
        je      .next
        test    al, al
        jz      .next
        mov     [rsp + 32 + rcx], al
        inc     ecx
        cmp     ecx, 256
        jb      .next
.print:
        mov     byte [rsp + 32 + rcx], 0
        lea     rcx, [rsp + 32]
        call    con_puts
        test    rdi, rdi
        jnz     .chunk
        add     rsp, 32 + 264
        pop     rdi
        pop     rsi
        ret

; ---------------------------------------------------------------------------
; con_putc: print one character. CL = the character.
; ---------------------------------------------------------------------------
con_putc:
        sub     rsp, 40 + 16            ; shadow space + room for 2 bytes
        mov     [rsp + 40], cl          ; make a one-character string...
        mov     byte [rsp + 41], 0      ; ...ending in 0
        lea     rcx, [rsp + 40]
        call    con_puts
        add     rsp, 40 + 16
        ret

; ---------------------------------------------------------------------------
; con_hex: print a number in hexadecimal.
;   RCX = the number
;   RDX = how many digits to print, 1 to 16 (the lowest ones)
; ---------------------------------------------------------------------------
con_hex:
        sub     rsp, 40 + 32            ; shadow space + a 17-byte buffer (+ lining up)
        lea     r8, [rsp + 40]          ; R8 = the buffer
        mov     byte [r8 + rdx], 0      ; the 0 that ends the string
        lea     r9, [rdx - 1]           ; R9 = position of the last digit
.digit:
        mov     eax, ecx
        and     eax, 0x0F
        cmp     eax, 10
        jb      .decimal
        add     eax, 'A' - '0' - 10
.decimal:
        add     eax, '0'
        mov     [r8 + r9], al
        shr     rcx, 4
        dec     r9
        jns     .digit
        mov     rcx, r8
        call    con_puts
        add     rsp, 40 + 32
        ret

; ---------------------------------------------------------------------------
; con_clear: clear the screen and put the cursor at the top left.
; ---------------------------------------------------------------------------
con_clear:
        sub     rsp, 40
        cmp     byte [PxOn], 0
        jne     .pixels
        mov     rax, [ConOut]
        uefi    [rax + TEXT_OUTPUT.ClearScreen], rax
        add     rsp, 40
        ret
.pixels:
        call    px_clear
        mov     ecx, TEXT_OUTPUT.ClearScreen
        call    px_others
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; con_color: set the colors for text printed from now on.
;   RCX = foreground + background * 16 (see the COLOR_ names in uefi.inc)
; ---------------------------------------------------------------------------
con_color:
        sub     rsp, 40
        mov     rdx, rcx
        cmp     byte [PxOn], 0
        jne     .pixels
        mov     rax, [ConOut]
        uefi    [rax + TEXT_OUTPUT.SetAttribute], rax, rdx
        add     rsp, 40
        ret
.pixels:
        and     edx, 0x7F               ; (as the firmware has them)
        mov     [PxColor], rdx
        mov     ecx, TEXT_OUTPUT.SetAttribute
        call    px_others
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; con_goto: move the cursor. RCX = column, RDX = row (both from 0).
; ---------------------------------------------------------------------------
con_goto:
        sub     rsp, 56
        cmp     byte [PxOn], 0
        jne     .pixels
        mov     r8, rdx
        mov     rdx, rcx
        mov     rax, [ConOut]
        uefi    [rax + TEXT_OUTPUT.SetCursorPosition], rax, rdx, r8
        add     rsp, 56
        ret
.pixels:
        mov     [rsp + 32], rcx
        mov     [rsp + 40], rdx
        call    px_goto
        mov     rdx, [rsp + 32]
        mov     r8, [rsp + 40]
        mov     ecx, TEXT_OUTPUT.SetCursorPosition
        call    px_others
        add     rsp, 56
        ret

; ---------------------------------------------------------------------------
; con_where: where is the cursor? Returns RAX = column, RDX = row.
; No firmware call needed: the firmware keeps it in its Mode table.
; ---------------------------------------------------------------------------
con_where:
        cmp     byte [PxOn], 0
        jne     .pixels
        mov     rax, [ConOut]
        mov     rcx, [rax + TEXT_OUTPUT.Mode]
        mov     eax, [rcx + OUTPUT_MODE.CursorColumn]
        mov     edx, [rcx + OUTPUT_MODE.CursorRow]
        ret
.pixels:
        mov     rax, [PxCol]
        mov     rdx, [PxRow]
        ret

; @book-begin readline
; ---------------------------------------------------------------------------
; con_readline: read a line typed by the user, with editing.
;   RCX = address of a buffer
;   RDX = the most characters to accept (the buffer needs one more, for
;         the 0 at the end)
;   Returns RAX = the number of characters typed. The text in the buffer
;   ends with a 0 byte.
;
; Keys:  Enter          finish
;        Backspace      delete the character left of the cursor
;        Delete         delete the character under the cursor
;        Left, Right    move along the line
;        Home, End      jump to the start or end of the line
;        Esc            clear the whole line
;        Up, Down       bring back earlier lines (the last 16 are kept)
;        Ctrl-Z         on an empty line: "no more input" (chapter 18):
;                       returns RAX = -1, so a program reading lines from
;                       the keyboard knows the user has finished
;
; The line is kept in the buffer, and the screen is redrawn from the point
; of each change. Registers kept during the routine:
;   RBX = buffer    R12 = most characters    R13 = length    R14 = cursor
; ---------------------------------------------------------------------------
con_readline:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 32                 ; 5 pushes + 32 = 72: lined up again
        mov     rbx, rcx
        mov     r12, rdx
        xor     r13d, r13d              ; nothing typed yet
        xor     r14d, r14d              ; cursor at the start
        mov     byte [rbx], 0

        call    con_where               ; where the line starts on screen
        mov     [LineCol], rax
        mov     [LineRow], rdx
        mov     qword [HistPos], 0      ; not looking back through history

.key:
        call    con_getkey
        mov     r15d, eax
        shr     r15d, 16                ; R15 = scan code
        movzx   eax, ax                 ; EAX = character

        cmp     eax, 13                 ; Enter
        je      .enter
        cmp     eax, 8                  ; Backspace
        je      .backspace
        cmp     r15d, SCAN_LEFT
        je      .left
        cmp     r15d, SCAN_RIGHT
        je      .right
        cmp     r15d, SCAN_HOME
        je      .home
        cmp     r15d, SCAN_END
        je      .end
        cmp     r15d, SCAN_DELETE
        je      .delete
        cmp     r15d, SCAN_ESC
        je      .escape
        cmp     r15d, SCAN_UP
        je      .up
        cmp     r15d, SCAN_DOWN
        je      .down
        cmp     eax, 26                 ; Ctrl-Z
        je      .ctrl_z
        cmp     eax, ' '                ; anything else below a space, or
        jb      .key                    ; above the 8-bit range, is ignored
        cmp     eax, 0xFF
        ja      .key

        ; --- an ordinary character: insert it at the cursor ---------------
        cmp     r13, r12
        jae     .key                    ; the line is full
        mov     rcx, r13                ; move the rest of the line right by 1
.shift_right:
        cmp     rcx, r14
        jbe     .insert
        mov     dl, [rbx + rcx - 1]
        mov     [rbx + rcx], dl
        dec     rcx
        jmp     .shift_right
.insert:
        mov     [rbx + r14], al
        inc     r13
        mov     byte [rbx + r13], 0
        mov     rcx, r14                ; redraw from the new character
        xor     edx, edx
        call    .redraw
        inc     r14
        call    .place
        jmp     .key

.backspace:
        test    r14, r14
        jz      .key                    ; nothing to the left
        dec     r14                     ; step left, then delete there
.delete:
        cmp     r14, r13
        jae     .key                    ; nothing under the cursor
        mov     rcx, r14                ; move the rest of the line left by 1
.shift_left:
        mov     dl, [rbx + rcx + 1]
        mov     [rbx + rcx], dl
        inc     rcx
        cmp     rcx, r13
        jb      .shift_left
        dec     r13
        mov     rcx, r14
        mov     edx, 1                  ; one blank to cover the old last char
        call    .redraw
        call    .place
        jmp     .key

.left:
        test    r14, r14
        jz      .key
        dec     r14
        call    .place
        jmp     .key
.right:
        cmp     r14, r13
        jae     .key
        inc     r14
        call    .place
        jmp     .key
.home:
        xor     r14d, r14d
        call    .place
        jmp     .key
.end:
        mov     r14, r13
        call    .place
        jmp     .key

.escape:
        mov     rdx, r13                ; blank out everything that was there
        xor     r13d, r13d
        xor     r14d, r14d
        mov     byte [rbx], 0
        xor     ecx, ecx
        call    .redraw
        call    .place
        jmp     .key

; --- History: Up brings back the line before, Down the line after. ---------
.up:
        mov     rax, [HistPos]
        cmp     rax, [HistUsed]
        jae     .key                    ; no older lines
        inc     rax
        mov     [HistPos], rax
        jmp     .recall
.down:
        mov     rax, [HistPos]
        test    rax, rax
        jz      .key                    ; already on the new line
        dec     rax
        mov     [HistPos], rax
        jnz     .recall
        jmp     .escape                 ; back past the newest: an empty line
.recall:
        ; Entry number RAX (1 = the newest) is in slot (HistNext - RAX),
        ; counting round the 16 slots: AND with 15 does the wrapping.
        mov     rcx, [HistNext]
        sub     rcx, rax
        and     rcx, HIST_COUNT - 1
        imul    rcx, rcx, HIST_LEN
        lea     rdx, [History]
        add     rdx, rcx                ; RDX = the remembered line
        mov     r15, r13                ; R15 = the old length
        xor     ecx, ecx
.copy_in:
        cmp     rcx, r12
        jae     .copied
        mov     al, [rdx + rcx]
        test    al, al
        jz      .copied
        mov     [rbx + rcx], al
        inc     rcx
        jmp     .copy_in
.copied:
        mov     byte [rbx + rcx], 0
        mov     r13, rcx
        mov     r14, rcx                ; cursor at the end
        xor     edx, edx                ; blanks to cover a longer old line
        mov     rax, r15
        sub     rax, r13
        jbe     .show
        mov     rdx, rax
.show:
        xor     ecx, ecx
        call    .redraw
        call    .place
        jmp     .key

; --- .remember: keep the finished line in the history (unless it's empty,
; or the same as the newest line already there).
.remember:
        test    r13, r13
        jz      .remembered
        cmp     qword [HistUsed], 0
        je      .store
        mov     rcx, [HistNext]         ; the newest line: slot HistNext - 1
        dec     rcx
        and     rcx, HIST_COUNT - 1
        imul    rcx, rcx, HIST_LEN
        lea     r8, [History]
        add     r8, rcx
        xor     ecx, ecx
.same:
        mov     al, [rbx + rcx]
        cmp     al, [r8 + rcx]
        jne     .store
        test    al, al
        jz      .remembered             ; identical: don't keep it twice
        inc     rcx
        jmp     .same
.store:
        mov     rcx, [HistNext]
        imul    rcx, rcx, HIST_LEN
        lea     rdx, [History]
        add     rdx, rcx                ; RDX = the slot to fill
        xor     ecx, ecx
.copy_out:
        mov     al, [rbx + rcx]
        cmp     rcx, HIST_LEN - 1
        jb      .room
        xor     eax, eax                ; (cut off a line too long to keep)
.room:
        mov     [rdx + rcx], al
        test    al, al
        jz      .stored
        inc     rcx
        jmp     .copy_out
.stored:
        mov     rax, [HistNext]
        inc     rax
        and     rax, HIST_COUNT - 1
        mov     [HistNext], rax
        cmp     qword [HistUsed], HIST_COUNT
        jae     .remembered
        inc     qword [HistUsed]
.remembered:
        ret

.enter:
        call    .remember
        mov     r14, r13                ; cursor to the end, then a new line
        call    .place
        mov     cl, 10
        call    con_putc
        mov     rax, r13                ; the answer: the length
.out:
        add     rsp, 32
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret
; @book-end

; --- .ctrl_z: Ctrl-Z on an empty line ends the input (as in MS-DOS).
.ctrl_z:
        test    r13, r13
        jnz     .key                    ; (ignored inside a line)
        lea     rcx, [t_ctrlz]
        call    con_puts
        mov     byte [rbx], 0
        mov     rax, -1
        jmp     .out

; --- .redraw: show the line from position RCX to its end, then RDX blanks
; (to cover characters left over from before a deletion).
; If printing ran past the bottom of the screen, the screen scrolled up and
; the line now starts higher than we noted, so the starting row is fixed.
.redraw:
        push    rsi
        push    rdi
        sub     rsp, 40
        mov     rsi, rcx                ; RSI = where to start redrawing
        mov     rdi, rdx                ; RDI = blanks still to print
        mov     [rsp + 32], rdx         ; and keep the count for later
        call    .place_at               ; cursor to position RCX
        lea     rcx, [rbx + rsi]
        call    con_puts                ; the rest of the line
.blank:
        test    rdi, rdi
        jz      .scroll
        mov     cl, ' '
        call    con_putc
        dec     rdi
        jmp     .blank
.scroll:
        ; Which row should the cursor be on now? The text plus blanks end
        ; (LineCol + length + blanks) characters from the start of the
        ; line's first row.
        mov     rax, [LineCol]
        add     rax, r13
        add     rax, [rsp + 32]
        xor     edx, edx
        div     qword [ScreenCols]      ; RAX = rows below the first row
        add     rax, [LineRow]
        mov     rsi, rax                ; RSI = the row it should be on
        call    con_where               ; RDX = the row it is really on
        cmp     rsi, rdx
        jbe     .redraw_done
        sub     rsi, rdx                ; the screen scrolled this many rows
        sub     [LineRow], rsi
.redraw_done:
        add     rsp, 40
        pop     rdi
        pop     rsi
        ret

; --- .place: put the cursor on screen at the line's cursor position, R14.
.place:
        mov     rcx, r14
; --- .place_at: put the cursor on screen at line position RCX.
.place_at:
        sub     rsp, 40
        mov     rax, [LineCol]
        add     rax, rcx                ; characters from the start of the row
        xor     edx, edx
        div     qword [ScreenCols]      ; RAX = rows down, RDX = column
        add     rax, [LineRow]
        mov     rcx, rdx
        mov     rdx, rax
        call    con_goto
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; con_dec: print a number in decimal. (It's here, not in lib\string.asm,
; because it prints: programs have their own copy of the string library.)
;   RCX = the number, RDX = 1 for commas between thousands, 0 for none.
; ---------------------------------------------------------------------------
con_dec:
        sub     rsp, 40 + 32
        mov     r8, rdx
        lea     rdx, [rsp + 40]
        call    num_to_dec
        lea     rcx, [rsp + 40]
        call    con_puts
        add     rsp, 40 + 32
        ret

section '.data' data readable writeable

t_ctrlz         db      '^Z', 10, 0

; What the screen shows for Windows-1252's 128-159: the euro sign, curly
; quotes, dashes and the rest. The firmware's font has every Latin-1 letter
; (160-255) but none of these, and draws nothing at all for a character it
; hasn't got; its TestString still says yes. So the screen shows a plain
; look-alike: E for the euro sign, ' and " for curly quotes, - for dashes.
; The file keeps the real character.
Lookalike       db      'E?,f".++^%S<O?Z?'
                db      '?', 39, 39, '""*--~Ts>o?zY'

ConOut          dq      0               ; the screen's table
ConIn           dq      0               ; the keyboard's table
ScreenCols      dq      80              ; the screen's size
ScreenRows      dq      25
LineCol         dq      0               ; where con_readline's line starts
LineRow         dq      0

; The last 16 lines typed, for Up and Down. Each slot holds a whole line.
HIST_COUNT      = 16                    ; (a power of 2, so AND can wrap)
HIST_LEN        = LINE_MAX + 2
History         rb      HIST_COUNT * HIST_LEN
HistNext        dq      0               ; the slot the next line goes in
HistUsed        dq      0               ; how many slots hold a line
HistPos         dq      0               ; how far back Up has gone (0 = not)
