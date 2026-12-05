; ===========================================================================
; SP-DOS - programs\basic\editor.asm
;
; The editor: BASIC with no program's name, or BASIC -E and one. It looks the
; way QBasic's does, and F5 compiles the program and runs it.
;
; The text is one block of memory, EdBuf, with EdLen characters in it and a
; line feed after each line. A change moves everything after it. The screen is
; a page of SCREEN 0, the same one that programs draw on (page.asm), and it's
; put on the real screen in the same way.
;
;   editor          the editor, until it's left
;   ed_insert       put some characters in
;   ed_delete       take some out
;   ed_scan         a line's words: to color them, or to put them in capitals
;   ed_draw         the whole screen
;   ed_menu         the menus
;   ed_ask, ed_say  boxes with a question, or a message
; ===========================================================================

ED_COLS         = 80
ED_LINE         = 1000                  ; how much of a line can have colors
ED_NAMES        = 400                   ; the most programs Open can list
UNDO_SIZE       = 2 * 1024 * 1024

C_TEXT          = 0x17                  ; light grey on blue
C_WORD          = 0x1F                  ; the language's own words
C_STRING        = 0x1B
C_COMMENT       = 0x1A
C_BAR           = 0x70
C_BAR_KEY       = 0x7F
C_CHOSEN        = 0x0F
C_STATUS        = 0x30

KEY_UP          = 0x01                  ; scan codes
KEY_DOWN        = 0x02
KEY_RIGHT       = 0x03
KEY_LEFT        = 0x04
KEY_HOME        = 0x05
KEY_END         = 0x06
KEY_DELETE      = 0x08
KEY_PAGE_UP     = 0x09
KEY_PAGE_DOWN   = 0x0A
KEY_F1          = 0x0B
KEY_ESC         = 0x17

; One undo record; the characters that were taken out come before it.
UR.Pos          = 0
UR.Len          = 8
UR.Out          = 16                    ; 1 = taken out, 0 = put in
UR.Group        = 20                    ; records of one key's work
UR_SIZE         = 24

macro ed_key scan, code, routine
{
        db      scan, code
        dd      routine - SpxFile
}
EdKeys:
        ed_key  1, KEY_LEFT, ek_left
        ed_key  1, KEY_RIGHT, ek_right
        ed_key  1, KEY_UP, ek_up
        ed_key  1, KEY_DOWN, ek_down
        ed_key  1, KEY_PAGE_UP, ek_page_up
        ed_key  1, KEY_PAGE_DOWN, ek_page_down
        ed_key  1, KEY_HOME, ek_home
        ed_key  1, KEY_END, ek_end
        ed_key  1, KEY_DELETE, ek_delete
        ed_key  1, KEY_F1, ek_help
        ed_key  1, KEY_F1 + 1, ek_save
        ed_key  1, KEY_F1 + 2, ek_again
        ed_key  1, KEY_F1 + 3, ek_next_proc
        ed_key  1, KEY_F1 + 4, ek_run
        ed_key  1, KEY_F1 + 5, ek_lines
        ed_key  1, KEY_F1 + 6, ek_check
        ed_key  1, KEY_F1 + 9, ek_menu
        ed_key  1, KEY_ESC, ek_menu
        ed_key  0, 8, ek_backspace
        ed_key  0, 9, ek_tab
        ed_key  0, 13, ek_enter
        ed_key  0, 'F' - 64, ek_find
        ed_key  0, 'G' - 64, ek_goto
        ed_key  0, 'N' - 64, ek_new
        ed_key  0, 'O' - 64, ek_open
        ed_key  0, 'Q' - 64, ek_leave
        ed_key  0, 'S' - 64, ek_save
        ed_key  0, 'T' - 64, ek_top
        ed_key  0, 'B' - 64, ek_bottom
        ed_key  0, 'U' - 64, ek_paste
        ed_key  0, 'Y' - 64, ek_cut
        ed_key  0, 'Z' - 64, ek_undo
        db      2

; The menus: where each one is, its name, and what's in it.
macro menu_item text, routine
{
        dd      routine - SpxFile
        db      text, 0
}
EdMenus:
        db      2, 'File', 0
        menu_item 'New          Ctrl-N', ek_new
        menu_item 'Open...      Ctrl-O', ek_open
        menu_item 'Save             F2', ek_save
        menu_item 'Save As...         ', ek_save_as
        menu_item 'Exit         Ctrl-Q', ek_leave
        dd      0
        db      9, 'Edit', 0
        menu_item 'Undo         Ctrl-Z', ek_undo
        menu_item 'Cut line     Ctrl-Y', ek_cut
        menu_item 'Paste lines  Ctrl-U', ek_paste
        dd      0
        db      16, 'Search', 0
        menu_item 'Find...      Ctrl-F', ek_find
        menu_item 'Repeat Find      F3', ek_again
        menu_item 'Next SUB         F4', ek_next_proc
        menu_item 'Go to Line   Ctrl-G', ek_goto
        dd      0
        db      25, 'Run', 0
        menu_item 'Start            F5', ek_run
        menu_item 'Check            F7', ek_check
        dd      0
        db      31, 'View', 0
        menu_item '25 or 50 Lines   F6', ek_lines
        dd      0
        db      38, 'Help', 0
        menu_item 'Keys             F1', ek_help
        menu_item 'About              ', ek_about
        dd      0
        db      0
MENU_WIDTH      = 23

; ---------------------------------------------------------------------------
; editor: RCX = a program's name, or an empty string -> EAX = the exit code
; ---------------------------------------------------------------------------
editor:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rsi, rcx
        mov     byte [InEditor], 1
        mov     dword [EdRows], 25
        sys     DOS_ALLOC, 65536
        jc      .no_memory
        mov     [EdBuf], rax
        mov     qword [EdCap], 65536
        sys     DOS_ALLOC, UNDO_SIZE
        jc      .no_memory
        mov     [EdUndo], rax
        call    names_init
        call    clock_init
        call    ed_screen
        cmp     byte [rsi], 0
        je      .loop
        mov     rcx, rsi
        call    ed_load
.loop:
        call    ed_draw
        sys     DOS_GETKEY
        mov     dword [EdMsg], 0
        mov     ecx, eax
        shr     ecx, 16                 ; ECX = the scan code
        movzx   eax, ax                 ; EAX = the character
        test    ecx, ecx
        jnz     .look
        cmp     eax, ' '
        jb      .look
        call    char_437
        jc      .loop
        call    ed_type
        mov     qword [EdGoal], -1
        jmp     .loop
.look:
        call    ed_lookup
        jc      .loop
        call    ed_do
        cmp     byte [EdLeaving], 0
        je      .loop
        call    screen_finish.back
        xor     eax, eax
        jmp     .out
.no_memory:
        mov     rcx, rax
        xor     edx, edx
        call    show_error
        mov     eax, 1
.out:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ed_lookup: ECX = a scan code, EAX = a character -> RAX = the key's routine;
; carry set if it has none.
ed_lookup:
        lea     rdx, [EdKeys]
.next:
        cmp     byte [rdx], 2
        je      .none
        cmp     byte [rdx], 1
        je      .scan
        test    ecx, ecx
        jnz     .skip
        cmp     al, [rdx + 1]
        je      .found
        jmp     .skip
.scan:
        test    ecx, ecx
        jz      .skip
        cmp     cl, [rdx + 1]
        je      .found
.skip:
        add     rdx, 6
        jmp     .next
.found:
        mov     eax, [rdx + 2]
        lea     rdx, [SpxFile]
        add     rax, rdx
        clc
        ret
.none:
        stc
        ret

; ed_do: RAX = a key's routine: run it.
ed_do:
        inc     dword [EdGroup]
        mov     cl, [EdTyping]
        mov     [EdTyped], cl           ; EdTyped = was the last key typing?
        mov     byte [EdTyping], 0
        mov     cl, [EdCutting]
        mov     [EdHadCut], cl
        mov     byte [EdCutting], 0
        push    rax
        lea     rcx, [ek_up]            ; Up, Down and the pages keep the column
        cmp     rax, rcx
        jb      .forget
        lea     rcx, [ek_vertical_end]
        cmp     rax, rcx
        jb      .kept
.forget:
        mov     qword [EdGoal], -1
.kept:
        pop     rax
        jmp     rax

; ed_screen: the screen is the editor's (again).
ed_screen:
        mov     byte [OutMode], OUT_FULL
        call    screen_init
        cmp     dword [EdRows], 25
        je      .show
        xor     ecx, ecx
        mov     edx, 80
        mov     r8d, [EdRows]
        call    mode_set
.show:
        mov     byte [CursorOn], 1
        jmp     show_start

; ---------------------------------------------------------------------------
; Lines. (These change only RAX.)
; ---------------------------------------------------------------------------
; ed_bol: RCX = a place -> RAX = the start of its line
ed_bol:
        mov     rax, rcx
        add     rax, [EdBuf]
.next:
        cmp     rax, [EdBuf]
        je      .out
        cmp     byte [rax - 1], 10
        je      .out
        dec     rax
        jmp     .next
.out:
        sub     rax, [EdBuf]
        ret
; ed_eol: RCX = a place -> RAX = the end of its line
ed_eol:
        push    rdx
        mov     rdx, [EdLen]
        add     rdx, [EdBuf]
        mov     rax, rcx
        add     rax, [EdBuf]
.next:
        cmp     rax, rdx
        jae     .out
        cmp     byte [rax], 10
        je      .out
        inc     rax
        jmp     .next
.out:
        sub     rax, [EdBuf]
        pop     rdx
        ret
; ed_line_at: ECX = a line, from 0 -> RAX = where it starts (or the last one)
ed_line_at:
        push    rcx
        push    rdx
        push    r8
        mov     edx, ecx
        xor     ecx, ecx
.next:
        mov     r8, rcx
        test    edx, edx
        jz      .out
        call    ed_eol
        cmp     rax, [EdLen]
        jae     .out
        lea     rcx, [rax + 1]
        dec     edx
        jmp     .next
.out:
        mov     rax, r8
        pop     r8
        pop     rdx
        pop     rcx
        ret
; ed_count: EAX = the line the cursor's on, from 0
ed_count:
        push    rcx
        push    rdx
        mov     rdx, [EdBuf]
        mov     rcx, [EdCur]
        add     rcx, rdx
        xor     eax, eax
.next:
        cmp     rdx, rcx
        jae     .out
        cmp     byte [rdx], 10
        jne     .same
        inc     eax
.same:
        inc     rdx
        jmp     .next
.out:
        pop     rdx
        pop     rcx
        ret

; ---------------------------------------------------------------------------
; Changing the text
; ---------------------------------------------------------------------------
; ed_insert: RCX = where, RDX = characters, R8 = how many. Carry set if there's
; no memory for them.
ed_insert:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        mov     rbx, rcx
        mov     rsi, rdx
        mov     r12, r8
        test    r8, r8
        jz      .ok
        mov     rax, [EdLen]
        lea     rax, [rax + r8 + 16]
        cmp     rax, [EdCap]
        jbe     .room
        lea     rdi, [rax * 2]
        sys     DOS_RESIZE, [EdBuf], rdi
        jc      .no_memory
        mov     [EdBuf], rax
        mov     [EdCap], rdi
.room:
        mov     rdx, rsi
        mov     rcx, [EdLen]
        mov     rsi, [EdBuf]
        add     rsi, rcx
        sub     rcx, rbx                ; what's after it moves up, from its end
        dec     rsi
        lea     rdi, [rsi + r12]
        std
        rep     movsb
        cld
        mov     rsi, rdx
        mov     rdi, [EdBuf]
        add     rdi, rbx
        mov     rcx, r12
        rep     movsb
        add     [EdLen], r12
        mov     byte [EdModified], 1
        mov     byte [EdTouched], 1
        mov     rcx, rbx
        mov     rdx, r12
        xor     r8d, r8d
        call    ed_log
.ok:
        clc
        jmp     .out
.no_memory:
        mov     dword [EdMsg], t_ed_memory - SpxFile
        stc
.out:
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ed_delete: RCX = where, RDX = how many
ed_delete:
        push    rsi
        push    rdi
        test    rdx, rdx
        jz      .out
        mov     r8d, 1
        push    rcx
        push    rdx
        call    ed_log
        pop     rdx
        pop     rcx
        mov     rdi, [EdBuf]
        add     rdi, rcx
        lea     rsi, [rdi + rdx]
        sub     [EdLen], rdx
        sub     rcx, [EdLen]
        neg     rcx
        rep     movsb
        mov     byte [EdModified], 1
        mov     byte [EdTouched], 1
.out:
        pop     rdi
        pop     rsi
        ret

; ed_log: remember a change: RCX = where, RDX = how many, R8D = 1 if they're
; about to be taken out. When there's no more room, what's older is forgotten.
ed_log:
        cmp     byte [EdNoLog], 0
        jne     .out
        push    rsi
        push    rdi
        mov     rdi, [EdUndo]
        add     rdi, [EdUndoLen]
        ; Letters typed one after another go together.
        test    r8d, r8d
        jnz     .new
        cmp     byte [EdTyped], 0
        je      .new
        cmp     qword [EdUndoLen], 0
        je      .new
        cmp     dword [rdi - UR_SIZE + UR.Out], 0
        jne     .new
        mov     rax, [rdi - UR_SIZE + UR.Pos]
        add     rax, [rdi - UR_SIZE + UR.Len]
        cmp     rax, rcx
        jne     .new
        add     [rdi - UR_SIZE + UR.Len], rdx
        jmp     .done
.new:
        mov     rax, rdx
        add     rax, [EdUndoLen]
        add     rax, UR_SIZE
        cmp     rax, UNDO_SIZE
        jbe     .room
        mov     qword [EdUndoLen], 0
        mov     rdi, [EdUndo]
        lea     rax, [rdx + UR_SIZE]
        cmp     rax, UNDO_SIZE
        ja      .done
.room:
        test    r8d, r8d
        jz      .record
        push    rcx
        mov     rsi, [EdBuf]
        add     rsi, rcx
        mov     rcx, rdx
        rep     movsb
        pop     rcx
.record:
        mov     [rdi + UR.Pos], rcx
        mov     [rdi + UR.Len], rdx
        mov     [rdi + UR.Out], r8d
        mov     eax, [EdGroup]
        mov     [rdi + UR.Group], eax
        add     rdi, UR_SIZE
        sub     rdi, [EdUndo]
        mov     [EdUndoLen], rdi
.done:
        pop     rdi
        pop     rsi
.out:
        ret

ek_undo:
        push    rsi
        push    r12
        mov     rsi, [EdUndoLen]
        test    rsi, rsi
        jz      .nothing
        add     rsi, [EdUndo]
        mov     r12d, [rsi - UR_SIZE + UR.Group]
        mov     byte [EdNoLog], 1
.next:
        sub     rsi, UR_SIZE
        mov     rcx, [rsi + UR.Pos]
        mov     [EdCur], rcx
        cmp     dword [rsi + UR.Out], 0
        je      .was_put_in
        mov     r8, [rsi + UR.Len]
        sub     rsi, r8
        mov     rdx, rsi
        add     [EdCur], r8
        call    ed_insert
        jmp     .after
.was_put_in:
        mov     rdx, [rsi + UR.Len]
        call    ed_delete
.after:
        mov     rax, rsi
        sub     rax, [EdUndo]
        mov     [EdUndoLen], rax
        jz      .done
        cmp     [rsi - UR_SIZE + UR.Group], r12d
        je      .next
.done:
        mov     byte [EdNoLog], 0
        jmp     .out
.nothing:
        mov     dword [EdMsg], t_ed_no_undo - SpxFile
.out:
        pop     r12
        pop     rsi
        ret

; ed_type: AL = a character: at the cursor.
ed_type:
        mov     byte [EdCutting], 0
        mov     cl, [EdTyping]
        mov     [EdTyped], cl
        test    cl, cl
        jnz     .same
        inc     dword [EdGroup]
.same:
        mov     byte [EdTyping], 1
        mov     [EdChar], al
        mov     rcx, [EdCur]
        lea     rdx, [EdChar]
        mov     r8d, 1
        call    ed_insert
        jc      .out
        inc     qword [EdCur]
.out:
        ret

ek_enter:
        call    ed_finish
        ; The new line starts under the first word of this one.
        mov     rcx, [EdCur]
        call    ed_bol
        mov     rdx, rax
        xor     r8d, r8d
        inc     r8d
        lea     r9, [EdWork]
        mov     byte [r9], 10
.indent:
        cmp     rdx, [EdCur]
        jae     .put
        mov     rax, [EdBuf]
        cmp     byte [rax + rdx], ' '
        jne     .put
        cmp     r8d, 120
        jae     .put
        mov     byte [r9 + r8], ' '
        inc     r8d
        inc     rdx
        jmp     .indent
.put:
        push    r8
        mov     rcx, [EdCur]
        mov     rdx, r9
        call    ed_insert
        pop     r8
        jc      .out
        add     [EdCur], r8
        mov     byte [EdTouched], 0
.out:
        ret
ek_tab:                                 ; spaces, to the next multiple of 4
        mov     rcx, [EdCur]
        call    ed_bol
        mov     r8, [EdCur]
        sub     r8, rax
        and     r8d, 3
        neg     r8d
        add     r8d, 4
        push    r8
        lea     rdx, [Spaces]
        call    ed_insert
        pop     r8
        jc      .out
        add     [EdCur], r8
.out:
        ret
ek_backspace:
        mov     rcx, [EdCur]
        test    rcx, rcx
        jz      .out
        call    ed_bol
        cmp     rax, rcx
        je      .join
        ; Among the spaces a line starts with: back to the tab stop before.
        mov     rdx, rcx
        sub     rdx, rax                ; RDX = the column
        mov     r8, [EdBuf]
        add     rax, r8
        add     r8, rcx
.blank:
        cmp     rax, r8
        jae     .blanks
        cmp     byte [rax], ' '
        jne     .one
        inc     rax
        jmp     .blank
.blanks:
        dec     edx
        and     edx, 3
        inc     edx
        jmp     .delete
.join:
        call    ed_finish
        mov     rcx, [EdCur]
.one:
        mov     edx, 1
.delete:
        sub     rcx, rdx
        mov     [EdCur], rcx
        jmp     ed_delete
.out:
        ret
ek_delete:
        mov     rcx, [EdCur]
        cmp     rcx, [EdLen]
        jae     .out
        mov     edx, 1
        jmp     ed_delete
.out:
        ret

; Ctrl-Y takes the line away, and Ctrl-U puts back what's been taken since the
; last key that did something else.
ek_cut:
        push    rsi
        push    rdi
        mov     rcx, [EdCur]
        call    ed_bol
        mov     rsi, rax                ; RSI = the line's start
        call    ed_eol
        cmp     rax, [EdLen]
        jae     .last
        inc     rax
.last:
        mov     rdi, rax
        sub     rdi, rsi                ; RDI = its length
        jz      .out
        cmp     byte [EdHadCut], 0
        jne     .more
        mov     qword [EdClipLen], 0
.more:
        mov     rdx, [EdClipLen]
        lea     rdx, [rdx + rdi + 16]
        sys     DOS_RESIZE, [EdClip], rdx
        jnc     .memory
        mov     rdx, [EdClipLen]        ; (there's no block yet)
        lea     rdx, [rdx + rdi + 16]
        sys     DOS_ALLOC, rdx
        jc      .out
.memory:
        mov     [EdClip], rax
        push    rsi
        push    rdi
        mov     rcx, rdi
        mov     rdi, rax
        add     rdi, [EdClipLen]
        add     rsi, [EdBuf]
        rep     movsb
        mov     byte [rdi], 10
        pop     rdi
        pop     rsi
        mov     rax, [EdClip]
        add     rax, [EdClipLen]
        add     [EdClipLen], rdi
        cmp     byte [rax + rdi - 1], 10
        je      .whole
        inc     qword [EdClipLen]
.whole:
        mov     [EdCur], rsi
        mov     rcx, rsi
        mov     rdx, rdi
        call    ed_delete
        mov     byte [EdTouched], 0
        mov     byte [EdCutting], 1
.out:
        pop     rdi
        pop     rsi
        ret
ek_paste:
        call    ed_finish
        mov     rcx, [EdCur]
        call    ed_bol
        mov     [EdCur], rax
        mov     rcx, rax
        mov     rdx, [EdClip]
        mov     r8, [EdClipLen]
        call    ed_insert
        jc      .out
        mov     rax, [EdClipLen]
        add     [EdCur], rax
        mov     byte [EdTouched], 0
.out:
        ret

; ed_finish: the cursor's leaving this line: if it has changed, the language's
; words in it become capitals.
ed_finish:
        cmp     byte [EdTouched], 0
        je      .out
        mov     byte [EdTouched], 0
        push    rsi
        push    rdi
        mov     rcx, [EdCur]
        call    ed_bol
        mov     rsi, rax
        call    ed_eol
        mov     rdi, rax
        add     rsi, [EdBuf]
        add     rdi, [EdBuf]
        mov     byte [EdScan], 1
        call    ed_scan
        pop     rdi
        pop     rsi
.out:
        ret

; ---------------------------------------------------------------------------
; Moving
; ---------------------------------------------------------------------------
ek_left:
        mov     rcx, [EdCur]
        test    rcx, rcx
        jz      .out
        call    ed_bol
        cmp     rax, rcx
        jne     .same
        call    ed_finish
.same:
        dec     qword [EdCur]
.out:
        ret
ek_right:
        mov     rcx, [EdCur]
        cmp     rcx, [EdLen]
        jae     .out
        call    ed_eol
        cmp     rax, rcx
        jne     .same
        call    ed_finish
.same:
        inc     qword [EdCur]
.out:
        ret
ek_home:                                ; to the first word, and then the edge
        mov     rcx, [EdCur]
        call    ed_bol
        mov     rcx, rax
        mov     rdx, [EdBuf]
.blank:
        cmp     rcx, [EdLen]
        jae     .have
        cmp     byte [rdx + rcx], ' '
        jne     .have
        inc     rcx
        jmp     .blank
.have:
        cmp     rcx, [EdCur]
        jne     .set
        mov     rcx, rax
.set:
        mov     [EdCur], rcx
        ret
ek_end:
        mov     rcx, [EdCur]
        call    ed_eol
        mov     [EdCur], rax
        ret
ek_top:
        call    ed_finish
        mov     qword [EdCur], 0
        ret
ek_bottom:
        call    ed_finish
        mov     rax, [EdLen]
        mov     [EdCur], rax
        ret

ek_up:
        mov     r8d, -1
        jmp     ed_vertical
ek_down:
        mov     r8d, 1
        jmp     ed_vertical
ek_page_up:
        mov     r8d, 4
        sub     r8d, [EdRows]
        jmp     ed_vertical
ek_page_down:
        mov     r8d, [EdRows]
        sub     r8d, 4
; ed_vertical: R8D = how many lines down
ed_vertical:
        push    r8
        call    ed_finish
        pop     r8
        cmp     qword [EdGoal], -1
        jne     .goal
        mov     rcx, [EdCur]
        call    ed_bol
        sub     rcx, rax
        mov     [EdGoal], rcx
.goal:
        call    ed_count
        add     eax, r8d
        jns     .line
        xor     eax, eax
.line:
        mov     ecx, eax
        call    ed_line_at
        mov     rcx, rax
        call    ed_eol
        add     rcx, [EdGoal]
        cmp     rcx, rax
        jbe     .set
        mov     rcx, rax
.set:
        mov     [EdCur], rcx
        ret
ek_vertical_end:

; ---------------------------------------------------------------------------
; The language's words. ed_scan: RSI = a line, RDI = its end. EdScan = 1: put
; them in capitals; 0: ColorBuf = a color for each character.
; ---------------------------------------------------------------------------
ed_scan:
        push    rbx
        push    r12
        push    r13
        lea     rbx, [ColorBuf]         ; RBX = the next character's color
        mov     r13, rsi
.next:
        cmp     rsi, rdi
        jae     .done
        mov     al, [rsi]
        cmp     al, 39
        je      .comment
        cmp     al, '"'
        je      .string
        call    is_letter
        jnc     .word
        call    is_digit
        jnc     .number
        mov     ecx, 1
        mov     dl, C_TEXT
        call    .paint
        jmp     .next
.number:                                ; (its letters aren't a word)
        xor     ecx, ecx
.number_next:
        inc     ecx
        lea     rax, [rsi + rcx]
        cmp     rax, rdi
        jae     .number_paint
        mov     al, [rax]
        call    is_digit
        jnc     .number_next
        cmp     al, '.'
        je      .number_next
.number_paint:
        mov     dl, C_TEXT
        call    .paint
        jmp     .next
.comment:
        mov     rcx, rdi
        sub     rcx, rsi
        mov     dl, C_COMMENT
        call    .paint
        jmp     .done
.string:
        xor     ecx, ecx
.string_next:
        inc     ecx
        lea     rax, [rsi + rcx]
        cmp     rax, rdi
        jae     .string_paint
        cmp     byte [rax], '"'
        jne     .string_next
        inc     ecx
.string_paint:
        mov     dl, C_STRING
        call    .paint
        jmp     .next
.word:
        xor     ecx, ecx
        lea     rdx, [WordBuf]
.letter:
        lea     rax, [rsi + rcx]
        cmp     rax, rdi
        jae     .word_end
        mov     al, [rax]
        call    is_letter
        jnc     .take
        call    is_digit
        jnc     .take
        cmp     al, '.'
        je      .take
        cmp     al, '_'
        jne     .word_end
.take:
        cmp     al, 'a'
        jb      .upper
        sub     al, 32
.upper:
        cmp     ecx, 80
        jae     .letter_next
        mov     [rdx + rcx], al
.letter_next:
        inc     ecx
        jmp     .letter
.word_end:
        mov     r12d, ecx               ; R12 = its length
        call    .is_word
        mov     dl, C_TEXT
        jc      .word_paint
        mov     dl, C_WORD
        cmp     byte [EdScan], 0
        je      .word_paint
        xor     ecx, ecx                ; in capitals
        lea     rdx, [WordBuf]
.capital:
        mov     al, [rdx + rcx]
        mov     [rsi + rcx], al
        inc     ecx
        cmp     ecx, r12d
        jb      .capital
.word_paint:
        mov     ecx, r12d
        call    .paint
        cmp     dl, C_WORD              ; the $ of LEFT$ is part of it
        jne     .painted_word
        cmp     rsi, rdi
        jae     .painted_word
        cmp     byte [rsi], '$'
        jne     .painted_word
        mov     ecx, 1
        call    .paint
.painted_word:
        cmp     byte [EdWord], 1
        je      .comment                ; REM
        cmp     byte [EdWord], 2
        jne     .next
        xor     ecx, ecx                ; DATA: its items stay as they are
.data_next:
        lea     rax, [rsi + rcx]
        cmp     rax, rdi
        jae     .data_end
        cmp     byte [rax], ':'
        je      .data_end
        inc     ecx
        jmp     .data_next
.data_end:
        mov     dl, C_STRING
        call    .paint
        jmp     .next
.done:
        pop     r13
        pop     r12
        pop     rbx
        ret
; .paint: ECX characters in the color DL
.paint:
        test    ecx, ecx
        jz      .painted
        mov     rax, rsi
        sub     rax, r13
        cmp     rax, ED_LINE
        jae     .skip
        mov     [rbx], dl
        inc     rbx
.skip:
        inc     rsi
        dec     ecx
        jmp     .paint
.painted:
        ret
; .is_word: the ECX characters in WordBuf: carry clear if they're one of the
; language's words. EdWord = 1 for REM, 2 for DATA.
.is_word:
        mov     byte [EdWord], 0
        cmp     ecx, 80
        ja      .no
        lea     r9, [WordBuf]
        mov     eax, 5381
        xor     edx, edx
.hash:
        movzx   r8d, byte [r9 + rdx]
        imul    eax, eax, 33
        add     eax, r8d
        inc     edx
        cmp     edx, ecx
        jb      .hash
        and     eax, HASH_SIZE - 1
        lea     rdx, [NameHash]
        mov     rax, [rdx + rax * 8]
.look:
        test    rax, rax
        jz      .no
        cmp     [rax + N.Len], ecx
        jne     .other
        xor     edx, edx
.same:
        mov     r8b, [rax + rdx + N.Text]
        cmp     r8b, [r9 + rdx]
        jne     .other
        inc     edx
        cmp     edx, ecx
        jb      .same
        jmp     .found
.other:
        mov     rax, [rax + N.Next]
        jmp     .look
.found:
        mov     edx, [rax + N.Kw]
        cmp     edx, K_REM
        jne     .not_rem
        mov     byte [EdWord], 1
.not_rem:
        cmp     edx, K_DATA
        jne     .not_data
        mov     byte [EdWord], 2
.not_data:
        lea     r8, [rsi + rcx]
        xor     r9d, r9d                ; R9 = what comes after it
        cmp     r8, rdi
        jae     .after
        mov     r9b, [r8]
.after:
        cmp     r9b, '$'
        je      .dollar
        test    edx, edx
        jnz     .keyword
        cmp     qword [rax + N.Fn], 0
        je      .no
        jmp     .yes
.keyword:
        cmp     edx, K_SOFT
        jb      .yes
        cmp     r9b, '%'                ; these can be a variable's name
        je      .no
        cmp     r9b, '&'
        je      .no
        cmp     r9b, '!'
        je      .no
        cmp     r9b, '#'
        je      .no
.blank:
        cmp     r8, rdi
        jae     .yes
        mov     r9b, [r8]
        inc     r8
        cmp     r9b, ' '
        je      .blank
        cmp     r9b, '='
        je      .no
        jmp     .yes
.dollar:
        cmp     qword [rax + N.FnS], 0
        jne     .yes
        cmp     edx, K_MID
        jne     .no
.yes:
        clc
        ret
.no:
        stc
        ret

; ---------------------------------------------------------------------------
; Files
; ---------------------------------------------------------------------------
; ed_load: RCX = a program's name: read it. If there's no such file, it's the
; name of a new one.
ed_load:
        push    rsi
        push    rdi
        push    rbx
        lea     rdi, [EdWork]
        call    ed_full_name
        jc      .failed
        lea     rcx, [EdWork]
        xor     edx, edx
        call    load_text
        jnc     .read
        cmp     eax, ERR_NOT_FOUND
        jne     .failed
        call    ed_clear
        lea     rsi, [EdWork]
        lea     rdi, [EdName]
        call    ed_copy
        mov     dword [EdMsg], t_ed_new_file - SpxFile
        jmp     .out
.read:
        mov     rsi, rax                ; RSI = its text, RDX = its length
        push    rax
        push    rdx
        call    ed_clear
        push    rsi
        lea     rsi, [EdWork]
        lea     rdi, [EdName]
        call    ed_copy
        pop     rsi
        pop     rdx
        ; Carriage returns go, and tabs become spaces: room for eight each.
        lea     rcx, [rdx + 65536]
        xor     eax, eax
.tabs:
        cmp     rax, rdx
        jae     .counted
        cmp     byte [rsi + rax], 9
        jne     .not_tab
        add     rcx, 8
.not_tab:
        inc     rax
        jmp     .tabs
.counted:
        push    rcx
        push    rdx
        sys     DOS_RESIZE, [EdBuf], rcx
        pop     rdx
        pop     rcx
        jc      .no_memory
        mov     [EdBuf], rax
        mov     [EdCap], rcx
        mov     rdi, rax
        lea     rbx, [rsi + rdx]
        xor     ecx, ecx                ; RCX = the column
.char:
        cmp     rsi, rbx
        jae     .end
        lodsb
        cmp     al, 13
        je      .char
        cmp     al, 26
        je      .end
        cmp     al, 10
        je      .newline
        cmp     al, 9
        je      .tab
        stosb
        inc     ecx
        jmp     .char
.newline:
        stosb
        xor     ecx, ecx
        jmp     .char
.tab:
        mov     al, ' '
        stosb
        inc     ecx
        test    ecx, 7
        jnz     .tab
        jmp     .char
.end:
        sub     rdi, [EdBuf]
        mov     [EdLen], rdi
        pop     rcx
        sys     DOS_FREE, rcx
        jmp     .out
.no_memory:
        pop     rcx
        sys     DOS_FREE, rcx
        mov     dword [EdMsg], t_ed_memory - SpxFile
        jmp     .out
.failed:
        call    ed_error
.out:
        pop     rbx
        pop     rdi
        pop     rsi
        ret

; ed_full_name: RCX = a name as it was typed -> EdWork = the whole pathname,
; with .BAS if it had no ending. Carry set (RAX = the error) if it's wrong.
ed_full_name:
        push    rsi
        push    rdi
        mov     rsi, rcx
        sys     DOS_RESOLVE, rsi, addr EdWork, 0
        jc      .out
        lea     rsi, [EdWork]
        xor     edx, edx                ; EDX = 1: it has an ending
.next:
        lodsb
        cmp     al, '/'
        jne     .not_folder
        xor     edx, edx
.not_folder:
        cmp     al, '.'
        jne     .not_point
        inc     edx
.not_point:
        test    al, al
        jnz     .next
        test    edx, edx
        jnz     .ok
        mov     dword [rsi - 1], '.BAS'
        mov     byte [rsi + 3], 0
.ok:
        clc
.out:
        pop     rdi
        pop     rsi
        ret
; ed_copy: the string at RSI to RDI
ed_copy:
        lodsb
        stosb
        test    al, al
        jnz     ed_copy
        ret
; ed_clear: an empty program with no name
ed_clear:
        xor     eax, eax
        mov     [EdLen], rax
        mov     [EdCur], rax
        mov     [EdUndoLen], rax
        mov     [EdTopLine], eax
        mov     [EdLeft], eax
        mov     [EdName], al
        mov     [EdModified], al
        mov     [EdTouched], al
        mov     qword [EdGoal], -1
        ret
; ed_error: RAX = SP-DOS's error: in a box.
ed_error:
        sys     DOS_ERRMSG, rax
        mov     rcx, rax
        jmp     ed_say

; ed_write: the program to its file. Carry set if it can't be.
ed_write:
        push    rsi
        push    rdi
        push    r12
        call    ed_finish
        ; With carriage returns
        mov     rcx, [EdBuf]
        mov     rdx, [EdLen]
        xor     eax, eax
        mov     r12, rdx
.count:
        cmp     rax, rdx
        jae     .counted
        cmp     byte [rcx + rax], 10
        jne     .count_next
        inc     r12
.count_next:
        inc     rax
        jmp     .count
.counted:                               ; R12 = how many bytes
        lea     rcx, [r12 + 16]
        sys     DOS_ALLOC, rcx
        jc      .failed
        mov     rdi, rax
        push    rax
        mov     rsi, [EdBuf]
        mov     rcx, [EdLen]
        jrcxz   .copied
.copy:
        lodsb
        cmp     al, 10
        jne     .put
        mov     byte [rdi], 13
        inc     rdi
.put:
        stosb
        dec     rcx
        jnz     .copy
.copied:
        pop     rsi                     ; RSI = the bytes
        sys     DOS_CREATE, addr EdName
        jc      .free
        mov     rdi, rax
        sys     DOS_WRITE, rdi, rsi, r12
        jc      .close
        cmp     rax, r12
        mov     eax, ERR_DISK_FULL
        jb      .close
        sys     DOS_CLOSE, rdi
        jc      .free
        sys     DOS_FREE, rsi
        mov     byte [EdModified], 0
        mov     dword [EdMsg], t_ed_saved - SpxFile
        clc
        jmp     .out
.close:
        push    rax
        sys     DOS_CLOSE, rdi
        pop     rax
.free:
        push    rax
        sys     DOS_FREE, rsi
        pop     rax
.failed:
        call    ed_error
        stc
.out:
        pop     r12
        pop     rdi
        pop     rsi
        ret

ek_save:
        cmp     byte [EdName], 0
        jne     ed_write
ek_save_as:
        push    rsi
        push    rdi
        lea     rsi, [EdName]
        lea     rdi, [EdAnswer]
        call    ed_copy
        lea     rcx, [t_ed_save_as]
        mov     edx, PATH_MAX
        call    ed_ask
        jc      .cancel
        cmp     byte [EdAnswer], 0
        je      .cancel
        lea     rcx, [EdAnswer]
        call    ed_full_name
        jc      .failed
        ; Another program's already there?
        lea     rsi, [EdWork]
        lea     rdi, [EdName]
        call    .same
        je      .write
        sys     DOS_FILEINFO, addr EdWork, addr InfoBuf
        jc      .write
        lea     rcx, [t_ed_replace]
        call    ed_yes
        jc      .cancel
.write:
        lea     rsi, [EdWork]
        lea     rdi, [EdName]
        call    ed_copy
        pop     rdi
        pop     rsi
        jmp     ed_write
.failed:
        call    ed_error
.cancel:
        pop     rdi
        pop     rsi
        stc
        ret
; .same: ZF set if the strings at RSI and RDI are the same
.same:
        mov     al, [rsi]
        cmp     al, [rdi]
        jne     .same_out
        inc     rsi
        inc     rdi
        test    al, al
        jnz     .same
.same_out:
        ret

; ed_keep: if there are changes, save them? Carry set: stay here.
ed_keep:
        cmp     byte [EdModified], 0
        je      .ok
        lea     rcx, [t_ed_changes]
        lea     rdx, [t_ed_yes_no]
        call    ed_box
        call    ed_letter
        cmp     al, 'Y'
        je      ek_save
        cmp     al, 'N'
        je      .ok
        cmp     al, 27
        jne     ed_keep
        stc
        ret
.ok:
        clc
        ret
ek_new:
        call    ed_keep
        jc      .out
        jmp     ed_clear
.out:
        ret
ek_leave:
        call    ed_keep
        jc      .out
        mov     byte [EdLeaving], 1
.out:
        ret

; ---------------------------------------------------------------------------
; Open: a name can be typed, or chosen from the programs in this folder.
; ---------------------------------------------------------------------------
ek_open:
        call    ed_keep
        jc      .out
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        call    ed_list
        mov     byte [EdAnswer], 0
        mov     r12d, -1                ; R12 = the one that's chosen, or -1
        xor     r13d, r13d              ; R13 = the first one that shows
.draw:
        call    ed_paint
        lea     rcx, [t_ed_open]
        mov     edx, 18
        call    ed_frame                ; EBX = its first row
        mov     eax, r12d
        sub     eax, 13
        cmp     eax, r13d
        jl      .not_below
        mov     r13d, eax
.not_below:
        cmp     r12d, r13d
        jge     .not_above
        mov     r13d, r12d
        test    r13d, r13d
        jns     .not_above
        xor     r13d, r13d
.not_above:
        lea     edx, [ebx + 1]
        mov     ecx, 12
        lea     rsi, [t_ed_name]
        mov     ah, C_BAR
        call    ed_text
        lea     rsi, [EdAnswer]
        mov     ah, C_BAR_KEY
        call    ed_text
        mov     [CurCol], ecx
        inc     dword [CurCol]
        inc     edx
        mov     [CurRow], edx
        mov     esi, r13d
.name:
        cmp     esi, [EdNameCount]
        jae     .shown
        mov     eax, esi
        sub     eax, r13d
        cmp     eax, 14
        jae     .shown
        lea     edx, [ebx + eax + 3]
        mov     ecx, 14
        mov     ah, C_BAR
        cmp     esi, r12d
        jne     .color
        mov     ah, C_CHOSEN
.color:
        push    rsi
        imul    esi, esi, 64
        add     rsi, [EdNames]
        call    ed_text
        pop     rsi
        inc     esi
        jmp     .name
.shown:
        call    ed_show
        sys     DOS_GETKEY
        mov     ecx, eax
        shr     ecx, 16
        movzx   eax, ax
        cmp     ecx, KEY_ESC
        je      .cancel
        cmp     ecx, KEY_DOWN
        je      .down
        cmp     ecx, KEY_UP
        je      .up
        test    ecx, ecx
        jnz     .draw
        cmp     eax, 13
        je      .enter
        lea     rdi, [EdAnswer]
        mov     edx, 50
        call    ed_edit
        mov     r12d, -1
        jmp     .draw
.down:
        lea     eax, [r12d + 1]
        cmp     eax, [EdNameCount]
        jae     .draw
        mov     r12d, eax
        jmp     .choose
.up:
        test    r12d, r12d
        jle     .draw
        dec     r12d
.choose:
        mov     esi, r12d
        imul    esi, esi, 64
        add     rsi, [EdNames]
        lea     rdi, [EdAnswer]
        call    ed_copy
        jmp     .draw
.enter:
        cmp     byte [EdAnswer], 0
        je      .draw
        lea     rcx, [EdAnswer]
        call    ed_load
.cancel:
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
.out:
        ret

; ed_list: EdNames = the programs in this folder, 64 bytes for each.
ed_list:
        push    rbx
        push    rsi
        push    rdi
        mov     dword [EdNameCount], 0
        cmp     qword [EdNames], 0
        jne     .have
        sys     DOS_ALLOC, ED_NAMES * 64
        jc      .out
        mov     [EdNames], rax
.have:
        sys     DOS_RESOLVE, addr t_ed_here, addr EdWork, 0
        jc      .out
        sys     DOS_OPENDIR, addr EdWork
        jc      .out
        mov     rbx, rax
.next:
        sys     DOS_READDIR, rbx, addr InfoBuf
        jc      .close
        lea     rsi, [InfoBuf + FI.Name]
        xor     ecx, ecx
.length:
        inc     ecx
        cmp     byte [rsi + rcx], 0
        jne     .length
        cmp     ecx, 5
        jb      .next
        cmp     ecx, 50
        ja      .next
        mov     eax, [rsi + rcx - 4]
        or      eax, 0x20202000
        cmp     eax, '.bas'
        jne     .next
        ; In its place, in order
        mov     edx, [EdNameCount]
        cmp     edx, ED_NAMES
        jae     .close
        inc     dword [EdNameCount]
        mov     rdi, [EdNames]
        imul    eax, edx, 64
        add     rdi, rax
.place:
        cmp     rdi, [EdNames]
        je      .put
        xor     ecx, ecx
.compare:
        mov     al, [rsi + rcx]
        mov     ah, [rdi + rcx - 64]
        inc     ecx
        cmp     al, ah
        ja      .put
        jb      .move
        test    al, al
        jnz     .compare
        jmp     .put
.move:
        push    rsi
        push    rdi
        lea     rsi, [rdi - 64]
        mov     ecx, 8
        rep     movsq
        pop     rdi
        pop     rsi
        sub     rdi, 64
        jmp     .place
.put:
        call    ed_copy
        jmp     .next
.close:
        sys     DOS_CLOSE, rbx
.out:
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; Running
; ---------------------------------------------------------------------------
; ed_compile: carry set if there's a mistake: then the cursor's on it, and a
; box says what it is.
ed_compile:
        push    rsi
        push    rdi
        call    ed_finish
        mov     rcx, [EdRunText]
        test    rcx, rcx
        jz      .none
        sys     DOS_FREE, rcx
        mov     qword [EdRunText], 0
.none:
        mov     rcx, [EdLen]
        add     rcx, 16
        sys     DOS_ALLOC, rcx
        jc      .no_memory
        mov     [EdRunText], rax
        mov     rdi, rax
        mov     rsi, [EdBuf]
        mov     rcx, [EdLen]
        rep     movsb
        mov     byte [rdi], 0
        lea     rax, [EdName]
        cmp     byte [rax], 0
        jne     .named
        lea     rax, [t_ed_untitled]
.named:
        mov     [MainName], rax
        mov     rcx, [EdRunText]
        mov     rax, rsp
        and     rsp, -16
        sub     rsp, 48
        mov     [rsp + 32], rax
        call    compile
        mov     rsp, [rsp + 32]
        jnc     .out
        mov     eax, [ErrLine]
        mov     ecx, [ErrCol]
        call    ed_go_to
        lea     rcx, [ErrText]
        call    ed_say
        stc
.out:
        pop     rdi
        pop     rsi
        ret
.no_memory:
        call    ed_error
        stc
        jmp     .out

; ed_go_to: EAX = a line as the compiler numbers them, ECX = a column, from 1:
; the cursor goes there, if it's in this file.
ed_go_to:
        test    eax, 0xFF000000
        jnz     .out
        push    rcx
        lea     ecx, [eax - 1]
        call    ed_line_at
        mov     rcx, rax
        call    ed_eol
        pop     rdx
        lea     rcx, [rcx + rdx - 1]
        cmp     rcx, rax
        jbe     .set
        mov     rcx, rax
.set:
        mov     [EdCur], rcx
        mov     qword [EdGoal], -1
.out:
        ret

ek_check:
        call    ed_compile
        jc      .out
        mov     dword [EdMsg], t_ed_fine - SpxFile
.out:
        ret
ek_run:
        call    ed_compile
        jc      .out
        lea     rax, [t_ed_nothing]
        mov     [CommandLine], rax
        mov     rax, rsp
        and     rsp, -16
        sub     rsp, 48
        mov     [rsp + 32], rax
        call    run_program
        mov     rsp, [rsp + 32]
        push    qword [FatalCode]       ; (and FatalLine, which is next)
        call    ed_screen
        pop     rax
        mov     rcx, rax
        shr     rcx, 32
        jz      .out
        ; It stopped at an error: there's the line.
        push    rax
        mov     eax, ecx
        mov     ecx, 1
        call    ed_go_to
        pop     rax
        test    eax, eax
        jz      .out
        call    error_text
        mov     rcx, rax
        call    ed_say
.out:
        ret

; ---------------------------------------------------------------------------
; Searching
; ---------------------------------------------------------------------------
ek_find:
        push    rsi
        push    rdi
        lea     rsi, [EdFind]
        lea     rdi, [EdAnswer]
        call    ed_copy
        lea     rcx, [t_ed_find]
        mov     edx, 50
        call    ed_ask
        jc      .out
        lea     rsi, [EdAnswer]
        lea     rdi, [EdFind]
        call    ed_copy
        pop     rdi
        pop     rsi
        jmp     ek_again
.out:
        pop     rdi
        pop     rsi
        ret
; F3: the next place it's in, and after the last one the first again. Capitals
; and small letters are the same.
ek_again:
        cmp     byte [EdFind], 0
        je      ek_find
        call    ed_finish
        push    rbx
        push    rsi
        push    rdi
        mov     rbx, [EdLen]
        mov     rsi, [EdCur]            ; RSI = the place, RBX = how many to try
        mov     rdx, [EdBuf]
        lea     rdi, [EdFind]
.next:
        inc     rsi
        cmp     rsi, [EdLen]
        jbe     .try
        xor     esi, esi
.try:
        lea     r8, [rdx + rsi]
        xor     ecx, ecx
.char:
        mov     al, [rdi + rcx]
        test    al, al
        jz      .found
        lea     r9, [r8 + rcx]
        mov     r10, rdx
        add     r10, [EdLen]
        cmp     r9, r10
        jae     .not
        call    .lower
        mov     r11b, al
        mov     al, [r9]
        call    .lower
        cmp     al, r11b
        jne     .not
        inc     ecx
        jmp     .char
.not:
        dec     rbx
        jns     .next
        mov     dword [EdMsg], t_ed_not_found - SpxFile
        jmp     .out
.found:
        mov     [EdCur], rsi
.out:
        pop     rdi
        pop     rsi
        pop     rbx
        ret
.lower:
        cmp     al, 'A'
        jb      .lowered
        cmp     al, 'Z'
        ja      .lowered
        or      al, 32
.lowered:
        ret

; F4: the next line that starts with SUB or FUNCTION
ek_next_proc:
        call    ed_finish
        push    rbx
        push    rsi
        xor     ebx, ebx                ; EBX = 1 after starting again
        mov     rcx, [EdCur]
.next:
        call    ed_eol
        lea     rcx, [rax + 1]
        cmp     rcx, [EdLen]
        jb      .line
        test    ebx, ebx
        jnz     .none
        inc     ebx
        xor     ecx, ecx
        cmp     qword [EdLen], 0
        je      .none
.line:
        mov     rsi, [EdBuf]
        add     rsi, rcx
        lea     rdx, [t_ed_sub]
        call    .starts
        je      .found
        lea     rdx, [t_ed_function]
        call    .starts
        jne     .next
.found:
        mov     [EdCur], rcx
        call    ed_count                ; near the top of the screen
        mov     [EdTopLine], eax
        jmp     .out
.none:
        mov     dword [EdMsg], t_ed_no_proc - SpxFile
.out:
        pop     rsi
        pop     rbx
        ret
.starts:                                ; (the text ends with other things)
        xor     r8d, r8d
.start_next:
        mov     al, [rdx + r8]
        test    al, al
        jz      .starts_out
        mov     r9b, [rsi + r8]
        or      r9b, 32
        inc     r8d
        cmp     al, r9b
        je      .start_next
.starts_out:
        ret

ek_goto:
        mov     byte [EdAnswer], 0
        lea     rcx, [t_ed_goto]
        mov     edx, 8
        call    ed_ask
        jc      .out
        call    ed_finish
        lea     rdx, [EdAnswer]
        xor     ecx, ecx
.digit:
        movzx   eax, byte [rdx]
        inc     rdx
        sub     eax, '0'
        cmp     eax, 9
        ja      .have
        imul    ecx, ecx, 10
        add     ecx, eax
        jmp     .digit
.have:
        dec     ecx
        js      .out
        call    ed_line_at
        mov     [EdCur], rax
.out:
        ret

ek_lines:
        cmp     byte [TextOnly], 0      ; (SP-DOS's screen has its own rows)
        jne     .out
        mov     eax, 75
        sub     eax, [EdRows]
        mov     [EdRows], eax
        jmp     ed_screen
.out:
        ret

; ---------------------------------------------------------------------------
; Drawing
; ---------------------------------------------------------------------------
; ed_put: AL = a character, AH = its color: to column ECX of row EDX, from 0.
; Then ECX is the next column.
ed_put:
        cmp     ecx, ED_COLS
        jae     .out
        push    rdx
        imul    edx, edx, ED_COLS
        add     edx, ecx
        shl     edx, 1
        add     rdx, [VisMem]
        mov     [rdx], ax
        pop     rdx
.out:
        inc     ecx
        ret
; ed_text: RSI = a string, AH = its color, at ECX, EDX
ed_text:
        push    rsi
.next:
        mov     al, [rsi]
        inc     rsi
        test    al, al
        jz      .out
        call    ed_put
        jmp     .next
.out:
        pop     rsi
        ret
; ed_fill: R8D times the same
ed_fill:
        test    r8d, r8d
        jle     .out
        call    ed_put
        dec     r8d
        jmp     ed_fill
.out:
        ret
; ed_number: EAX = a number, R8D = how many digits, R9B = its color
ed_number:
        push    rbx
        add     ecx, r8d
        push    rcx
        mov     ebx, 10
.next:
        dec     ecx
        push    rdx
        xor     edx, edx
        div     ebx
        mov     r10d, eax
        movzx   eax, r9b
        shl     eax, 8
        lea     eax, [rax + rdx + '0']
        pop     rdx
        call    ed_put
        dec     ecx
        mov     eax, r10d
        dec     r8d
        jnz     .next
        pop     rcx
        pop     rbx
        ret

; ed_show: the page to the real screen.
ed_show:
        mov     byte [Dirty], 1
        jmp     screen_show

; ed_draw: everything, and show it.
ed_draw:
        call    ed_paint
        jmp     ed_show

; ed_paint: everything, in memory.
ed_paint:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        mov     r14d, [EdRows]
        sub     r14d, 4                 ; R14 = rows of text

        ; Keep the cursor on the screen.
        call    ed_count
        mov     r12d, eax               ; R12 = its line
        cmp     eax, [EdTopLine]
        jae     .not_above
        mov     [EdTopLine], eax
.not_above:
        sub     eax, r14d
        inc     eax
        js      .not_below
        cmp     eax, [EdTopLine]
        jbe     .not_below
        mov     [EdTopLine], eax
.not_below:
        mov     rcx, [EdCur]
        call    ed_bol
        sub     ecx, eax
        mov     r13d, ecx               ; R13 = its column
        cmp     ecx, [EdLeft]
        jae     .not_left
        sub     ecx, 20
        jns     .left
        xor     ecx, ecx
.left:
        mov     [EdLeft], ecx
.not_left:
        sub     ecx, ED_COLS - 3
        js      .not_right
        cmp     ecx, [EdLeft]
        jbe     .not_right
        mov     [EdLeft], ecx
.not_right:

        ; The bar with the menus
        xor     ecx, ecx
        xor     edx, edx
        mov     ax, ' ' + C_BAR * 256
        mov     r8d, ED_COLS
        call    ed_fill
        lea     rsi, [EdMenus]
.title:
        movzx   ecx, byte [rsi]
        test    ecx, ecx
        jz      .titles_done
        inc     rsi
        mov     al, [rsi]
        mov     ah, C_BAR_KEY
        call    ed_put
        inc     rsi
        mov     ah, C_BAR
        call    ed_text
        call    menu_next
        jmp     .title
.titles_done:

        ; The frame, with the program's name in it
        mov     edx, 1
        xor     ecx, ecx
        mov     ax, 0xDA + C_TEXT * 256
        call    ed_put
        mov     al, 0xC4
        mov     r8d, ED_COLS - 2
        call    ed_fill
        mov     al, 0xBF
        call    ed_put
        lea     rsi, [EdName]
        cmp     byte [rsi], 0
        jne     .named
        lea     rsi, [t_ed_untitled]
.named:
        mov     rax, rsi                ; (its last part)
.short:
        mov     cl, [rax]
        inc     rax
        cmp     cl, '/'
        jne     .short_next
        mov     rsi, rax
.short_next:
        test    cl, cl
        jnz     .short
        sub     rax, rsi                ; its length + 1
        mov     ecx, ED_COLS - 3
        sub     ecx, eax
        shr     ecx, 1
        mov     ax, ' ' + 0x71 * 256
        call    ed_put
        call    ed_text
        cmp     byte [EdModified], 0
        je      .unchanged
        mov     al, '*'
        call    ed_put
.unchanged:
        mov     al, ' '
        call    ed_put

        ; The text
        mov     ecx, [EdTopLine]
        call    ed_line_at
        mov     rbx, rax                ; RBX = the next line
        mov     r8d, 2                  ; R8 = its row
.row:
        lea     eax, [r14d + 2]
        cmp     r8d, eax
        jae     .rows_done
        mov     edx, r8d
        push    r8
        xor     ecx, ecx
        mov     ax, 0xB3 + C_TEXT * 256
        call    ed_put
        mov     al, ' '
        mov     r8d, ED_COLS - 2
        call    ed_fill
        mov     al, 0xB3
        call    ed_put
        cmp     rbx, [EdLen]
        ja      .row_next
        mov     rcx, rbx
        call    ed_eol
        mov     rdi, rax
        push    rdx
        mov     rsi, rbx
        add     rsi, [EdBuf]
        push    rdi
        push    rsi
        add     rdi, [EdBuf]
        mov     byte [EdScan], 0
        call    ed_scan
        pop     rsi
        pop     rdi
        pop     rdx
        mov     r9d, edi
        sub     r9d, ebx                ; R9 = its length
        lea     rbx, [rdi + 1]
        mov     r10d, [EdLeft]
        lea     rdi, [ColorBuf]
        mov     ecx, 1
.char:
        cmp     r10d, r9d
        jae     .row_next
        mov     eax, C_TEXT
        cmp     r10d, ED_LINE
        jae     .char_put
        movzx   eax, byte [rdi + r10]
.char_put:
        shl     eax, 8
        mov     al, [rsi + r10]
        call    ed_put
        inc     r10d
        cmp     ecx, ED_COLS - 1
        jb      .char
.row_next:
        pop     r8
        inc     r8d
        jmp     .row
.rows_done:
        mov     edx, r8d
        xor     ecx, ecx
        mov     ax, 0xC0 + C_TEXT * 256
        call    ed_put
        mov     al, 0xC4
        mov     r8d, ED_COLS - 2
        call    ed_fill
        mov     al, 0xD9
        call    ed_put

        ; The bar at the bottom
        inc     edx
        xor     ecx, ecx
        mov     ax, ' ' + C_STATUS * 256
        mov     r8d, ED_COLS
        call    ed_fill
        mov     ecx, 1
        mov     eax, [EdMsg]
        test    eax, eax
        jnz     .message
        mov     eax, t_ed_keys - SpxFile
.message:
        lea     rsi, [SpxFile]
        add     rsi, rax
        mov     ah, C_STATUS
        call    ed_text
        mov     ecx, ED_COLS - 11
        lea     eax, [r12d + 1]
        mov     r8d, 5
        mov     r9b, C_STATUS
        call    ed_number
        mov     ax, ':' + C_STATUS * 256
        call    ed_put
        lea     eax, [r13d + 1]
        mov     r8d, 3
        call    ed_number

        ; The cursor
        mov     eax, r12d
        sub     eax, [EdTopLine]
        add     eax, 3
        mov     [CurRow], eax
        mov     eax, r13d
        sub     eax, [EdLeft]
        add     eax, 2
        mov     [CurCol], eax
        mov     byte [CursorOn], 1
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; Boxes. ed_frame: RCX = a title, EDX = how many rows inside -> EBX = its first
; row (the one its top edge is in). Columns 10 to 69.
; ---------------------------------------------------------------------------
ed_frame:
        push    rsi
        push    rdi
        mov     rsi, rcx
        mov     edi, edx
        mov     ebx, [EdRows]
        sub     ebx, edx
        sub     ebx, 2
        shr     ebx, 1
        mov     edx, ebx
        mov     ecx, 10
        mov     ax, 0xDA + C_BAR * 256
        call    ed_put
        mov     al, 0xC4
        mov     r8d, 58
        call    ed_fill
        mov     al, 0xBF
        call    ed_put
        cmp     byte [rsi], 0
        je      .inside
        mov     ecx, 13
        mov     al, ' '
        call    ed_put
        call    ed_text
        mov     al, ' '
        call    ed_put
.inside:
        test    edi, edi
        jz      .bottom
        inc     edx
        mov     ecx, 10
        mov     ax, 0xB3 + C_BAR * 256
        call    ed_put
        mov     al, ' '
        mov     r8d, 58
        call    ed_fill
        mov     al, 0xB3
        call    ed_put
        dec     edi
        jmp     .inside
.bottom:
        inc     edx
        mov     ecx, 10
        mov     ax, 0xC0 + C_BAR * 256
        call    ed_put
        mov     al, 0xC4
        mov     r8d, 58
        call    ed_fill
        mov     al, 0xD9
        call    ed_put
        mov     byte [CursorOn], 0
        pop     rdi
        pop     rsi
        ret

; ed_box: RCX = a message (up to 54 characters in a row), RDX = what can be
; done about it.
ed_box:
        push    rbx
        push    rsi
        push    rdi
        mov     rsi, rcx
        mov     rdi, rdx
        call    ed_paint
        lea     rcx, [t_ed_nothing]
        mov     edx, 5
        call    ed_frame
        lea     edx, [ebx + 2]
        xor     r8d, r8d                ; R8 = its length
.length:
        cmp     byte [rsi + r8], 0
        je      .one_row
        inc     r8d
        cmp     r8d, 54
        jb      .length
        ; In two rows: break it at a space.
        dec     edx
.back:
        dec     r8d
        jz      .one_row
        cmp     byte [rsi + r8], ' '
        jne     .back
        mov     ecx, 12
        mov     ah, C_BAR
.first:
        mov     al, [rsi]
        inc     rsi
        call    ed_put
        dec     r8d
        jnz     .first
        inc     rsi
        inc     edx
.one_row:
        mov     ecx, 12
        mov     ah, C_BAR
        call    ed_text
        lea     edx, [ebx + 4]
        mov     ecx, 12
        mov     rsi, rdi
        mov     ah, C_BAR_KEY
        call    ed_text
        call    ed_show
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; ed_say: RCX = a message: wait for a key.
ed_say:
        lea     rdx, [t_ed_any]
        call    ed_box
; ed_letter: wait for a key -> AL = it, in capitals (27: Esc)
ed_letter:
        sys     DOS_GETKEY
        mov     ecx, eax
        shr     ecx, 16
        cmp     ecx, KEY_ESC
        jne     .not_esc
        mov     eax, 27
.not_esc:
        cmp     al, 'a'
        jb      .out
        cmp     al, 'z'
        ja      .out
        sub     al, 32
.out:
        ret
; ed_yes: RCX = a question. Carry set if the answer isn't yes.
ed_yes:
        lea     rdx, [t_ed_yes]
        call    ed_box
        call    ed_letter
        cmp     al, 'Y'
        jne     .no
        clc
        ret
.no:
        stc
        ret

; ed_ask: RCX = a title, EDX = the most characters; EdAnswer = what's there to
; begin with, and then the answer. Carry set after Esc.
ed_ask:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        mov     rsi, rcx
        mov     r12d, edx
.draw:
        call    ed_paint
        mov     rcx, rsi
        mov     edx, 3
        call    ed_frame
        push    rsi
        lea     rsi, [EdAnswer]         ; its end, if it's long
        xor     ecx, ecx
.length:
        cmp     byte [rsi + rcx], 0
        je      .counted
        inc     ecx
        jmp     .length
.counted:
        sub     ecx, 53
        jbe     .fits
        add     rsi, rcx
.fits:
        lea     edx, [ebx + 2]
        mov     ecx, 12
        mov     ah, C_BAR_KEY
        call    ed_text
        inc     edx
        mov     [CurRow], edx
        inc     ecx
        mov     [CurCol], ecx
        mov     byte [CursorOn], 1
        call    ed_show
        pop     rsi
        sys     DOS_GETKEY
        mov     ecx, eax
        shr     ecx, 16
        movzx   eax, ax
        cmp     ecx, KEY_ESC
        je      .cancel
        test    ecx, ecx
        jnz     .draw
        cmp     eax, 13
        je      .enter
        lea     rdi, [EdAnswer]
        mov     edx, r12d
        call    ed_edit
        jmp     .draw
.enter:
        clc
        jmp     .out
.cancel:
        stc
.out:
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ed_edit: EAX = a character typed into the string at RDI, of EDX characters at
; most.
ed_edit:
        push    rcx
        xor     ecx, ecx
.length:
        cmp     byte [rdi + rcx], 0
        je      .counted
        inc     ecx
        jmp     .length
.counted:
        cmp     eax, 8
        jne     .not_back
        test    ecx, ecx
        jz      .out
        mov     byte [rdi + rcx - 1], 0
        jmp     .out
.not_back:
        cmp     eax, ' '
        jb      .out
        cmp     ecx, edx
        jae     .out
        push    rcx
        push    rdx
        call    char_437
        pop     rdx
        pop     rcx
        jc      .out
        mov     [rdi + rcx], al
        mov     byte [rdi + rcx + 1], 0
.out:
        pop     rcx
        ret

; ---------------------------------------------------------------------------
; The menus. menu_next: RSI = a menu's record, or somewhere in its name -> the
; next record. (It keeps the other registers.)
; ---------------------------------------------------------------------------
menu_next:
        push    rax
.name:
        lodsb
        test    al, al
        jnz     .name
.item:
        lodsd
        test    eax, eax
        jz      .out
.text:
        lodsb
        test    al, al
        jnz     .text
        jmp     .item
.out:
        pop     rax
        ret

ek_menu:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        xor     r12d, r12d              ; R12 = the menu
.open:
        xor     r13d, r13d              ; R13 = the item
.draw:
        call    ed_paint
        mov     byte [CursorOn], 0
        lea     rsi, [EdMenus]
        mov     ecx, r12d
.find:
        test    ecx, ecx
        jz      .found
        inc     rsi
        call    menu_next
        dec     ecx
        jmp     .find
.found:
        movzx   ecx, byte [rsi]
        inc     rsi
        mov     edi, ecx                ; RDI = its column
        dec     ecx
        xor     edx, edx
        mov     ax, ' ' + C_CHOSEN * 256
        call    ed_put
        call    ed_text
        call    ed_put_space
.name:
        lodsb
        test    al, al
        jnz     .name
        mov     rbx, rsi                ; RBX = its first item
        dec     edi
        mov     ecx, edi
        mov     edx, 1
        mov     ax, 0xDA + C_BAR * 256
        call    ed_put
        mov     al, 0xC4
        mov     r8d, MENU_WIDTH - 2
        call    ed_fill
        mov     al, 0xBF
        call    ed_put
        xor     r14d, r14d              ; R14 = how many there are
        mov     qword [EdWork], 0
.item:
        lodsd
        test    eax, eax
        jz      .items_done
        inc     edx
        cmp     r14d, r13d
        jne     .not_this
        mov     dword [EdWork], eax
.not_this:
        mov     ecx, edi
        mov     ax, 0xB3 + C_BAR * 256
        call    ed_put
        mov     ax, ' ' + C_BAR * 256
        cmp     r14d, r13d
        jne     .color
        mov     ah, C_CHOSEN
.color:
        call    ed_put
        call    ed_text
        call    ed_put_space
        mov     ax, 0xB3 + C_BAR * 256
        call    ed_put
.skip:
        lodsb
        test    al, al
        jnz     .skip
        inc     r14d
        jmp     .item
.items_done:
        inc     edx
        mov     ecx, edi
        mov     ax, 0xC0 + C_BAR * 256
        call    ed_put
        mov     al, 0xC4
        mov     r8d, MENU_WIDTH - 2
        call    ed_fill
        mov     al, 0xD9
        call    ed_put
        call    ed_show
        call    ed_letter
        cmp     al, 27
        je      .leave
        cmp     al, 13
        je      .run
        cmp     ecx, KEY_UP
        je      .up
        cmp     ecx, KEY_DOWN
        je      .down
        cmp     ecx, KEY_LEFT
        je      .left
        cmp     ecx, KEY_RIGHT
        je      .right
        test    ecx, ecx
        jnz     .draw
        ; An item's first letter
        mov     rsi, rbx
        xor     edx, edx
        mov     cl, al
.letter:
        lodsd
        test    eax, eax
        jz      .draw
        cmp     cl, [rsi]
        je      .this
        inc     edx
.letter_skip:
        lodsb
        test    al, al
        jnz     .letter_skip
        jmp     .letter
.this:
        mov     dword [EdWork], eax
        jmp     .run
.up:
        dec     r13d
        jns     .draw
        lea     r13d, [r14d - 1]
        jmp     .draw
.down:
        inc     r13d
        cmp     r13d, r14d
        jb      .draw
        xor     r13d, r13d
        jmp     .draw
.left:
        dec     r12d
        jns     .open
        mov     r12d, 5
        jmp     .open
.right:
        inc     r12d
        cmp     r12d, 6
        jb      .open
        xor     r12d, r12d
        jmp     .open
.run:
        mov     eax, [EdWork]
        lea     rdx, [SpxFile]
        add     rax, rdx
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        jmp     ed_do
.leave:
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
ed_put_space:
        mov     al, ' '
        jmp     ed_put

ek_help:
        push    rbx
        push    rsi
        call    ed_paint
        lea     rcx, [t_ed_help]
        mov     edx, 19
        call    ed_frame
        mov     edx, ebx
        lea     rsi, [t_ed_help_text]
.row:
        inc     edx
        mov     ecx, 12
        mov     ah, C_BAR
        call    ed_text
.skip:
        lodsb
        test    al, al
        jnz     .skip
        cmp     byte [rsi], 1
        jne     .row
        call    ed_show
        call    ed_letter
        pop     rsi
        pop     rbx
        ret
ek_about:
        lea     rcx, [t_ed_about]
        jmp     ed_say

t_ed_nothing    db      0
t_ed_here       db      '.', 0
t_ed_untitled   db      'Untitled', 0
t_ed_keys       db      'F1 Help  F2 Save  F5 Run  F7 Check  Esc Menu', 0
t_ed_memory     db      "There isn't enough memory for that", 0
t_ed_no_undo    db      'Nothing to undo', 0
t_ed_new_file   db      'A new program', 0
t_ed_saved      db      'Saved', 0
t_ed_fine       db      'No mistakes', 0
t_ed_not_found  db      'Not found', 0
t_ed_no_proc    db      'No SUB or FUNCTION', 0
t_ed_save_as    db      'Save As', 0
t_ed_open       db      'Open', 0
t_ed_name       db      'Name: ', 0
t_ed_find       db      'Find', 0
t_ed_goto       db      'Go to Line', 0
t_ed_replace    db      'There is a file with that name. Replace it?', 0
t_ed_changes    db      "This program has changes that haven't been saved.", 0
t_ed_yes_no     db      'Y  Save them    N  Lose them    Esc  Go back', 0
t_ed_yes        db      'Y  Yes    N  No', 0
t_ed_any        db      'Press any key', 0
t_ed_sub        db      'sub ', 0
t_ed_function   db      'function ', 0
t_ed_about      db      'SP Basic for SP-DOS: a language and an editor like QBasic.', 0
t_ed_help       db      'Keys', 0
t_ed_help_text  db      'F2      Save                Ctrl-N  New', 0
                db      'F3      Find again          Ctrl-O  Open', 0
                db      'F4      Next SUB            Ctrl-F  Find', 0
                db      'F5      Run                 Ctrl-G  Go to a line', 0
                db      'F6      25 or 50 lines      Ctrl-Q  Leave', 0
                db      'F7      Check               Esc     The menus', 0
                db      ' ', 0
                db      'Home    To the first word, and then to the edge', 0
                db      'End     To the end of the line', 0
                db      'Ctrl-T  To the top          Ctrl-B  To the bottom', 0
                db      'Tab     Spaces to the next multiple of 4', 0
                db      ' ', 0
                db      'Ctrl-Y  Cut this line. Several in a row go together.', 0
                db      'Ctrl-U  Put back what Ctrl-Y cut', 0
                db      'Ctrl-Z  Undo', 0
                db      ' ', 0
                db      'While a program runs, Ctrl-C stops it.', 0
                db      ' ', 0
                db      'Press any key', 0
                db      1
