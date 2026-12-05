; ===========================================================================
; SP-DOS - programs\spwrite\editor.asm
;
; SPWRITE: the editor's keys, and changing the text.
;
;   edit            the editor
;   text_insert     put some characters in
;   text_delete     take some out
;   undo_last       undo the last change
;   ask, ask_key    ask something in the status bar
;
; The text is one block of memory, Buf, with Len characters in it. A change
; moves everything after it, and then parse reads the whole manuscript again;
; both are over long before the next key.
; ===========================================================================

ASK_MAX         = 60                    ; the longest answer to a question
UNDO_MOST       = 16 * 1024 * 1024      ; how much undo may remember

; What the last key did, so that a run of the same thing is undone at once.
DID_OTHER       = 0
DID_TYPE        = 1
DID_BACK        = 2
DID_DELETE      = 3
DID_KILL        = 4

; One undo record. The characters that were deleted come before it.
UN.Pos          = 0
UN.Len          = 8
UN.Deleted      = 16                    ; 1 = deleted, 0 = inserted
UN.Group        = 24                    ; records of one group go together
UN_SIZE         = 32

; ---------------------------------------------------------------------------
; The keys. One entry each: 1 if it's a scan code (0 if it's a character),
; the code, 1 if it's a key that goes up or down, and where its routine is.
; ---------------------------------------------------------------------------
macro key_entry scan, code, vertical, routine
{
        db      scan, code, vertical, 0
        dd      routine - edit
}
Keys:
        key_entry 1, K_LEFT, 0, k_left
        key_entry 1, K_RIGHT, 0, k_right
        key_entry 1, K_UP, 1, k_up
        key_entry 1, K_DOWN, 1, k_down
        key_entry 1, K_PAGE_UP, 1, k_page_up
        key_entry 1, K_PAGE_DOWN, 1, k_page_down
        key_entry 1, K_HOME, 0, k_home
        key_entry 1, K_END, 0, k_end
        key_entry 1, K_DELETE, 0, k_delete
        key_entry 1, K_F1, 0, k_help
        key_entry 1, K_F2, 0, k_save
        key_entry 1, K_F3, 0, k_again
        key_entry 1, K_F4, 0, k_commands
        key_entry 1, K_F5, 0, k_view
        key_entry 1, K_F6, 0, k_margin
        key_entry 1, K_F7, 0, k_check
        key_entry 1, K_F8, 0, k_problem
        key_entry 1, K_ESC, 0, k_leave
        key_entry 0, 8, 0, k_backspace
        key_entry 0, 9, 0, k_tab
        key_entry 0, 13, 0, k_enter
        key_entry 0, 'B' - 64, 0, k_bold
        key_entry 0, 'E' - 64, 0, k_export
        key_entry 0, 'F' - 64, 0, k_find
        key_entry 0, 'G' - 64, 0, k_goto
        key_entry 0, 'K' - 64, 0, k_code
        key_entry 0, 'R' - 64, 0, k_replace
        key_entry 0, 'S' - 64, 0, k_save
        key_entry 0, 'T' - 64, 0, k_italic
        key_entry 0, 'U' - 64, 0, k_put_back
        key_entry 0, 'Y' - 64, 0, k_kill
        key_entry 0, 'Z' - 64, 0, k_undo
KEY_COUNT       = ($ - Keys) / 8

; ---------------------------------------------------------------------------
; edit: the editor, until Esc.
; ---------------------------------------------------------------------------
edit:
        keep    rbx, rsi, rdi, r12
        call    screen_forget
        mov     byte [Changed], 1
        mov     qword [Goal], -1
        cmp     byte [TooOdd], 0
        je      .new
        lea     rax, [t_odd]
        mov     [Msg], rax
.new:
        cmp     byte [NewFile], 0
        je      .key
        lea     rax, [t_new_file]
        mov     [Msg], rax
.key:
        call    draw_text
        dos     DOS_GETKEY
        movzx   ebx, ax                 ; RBX = the character
        shr     eax, 16
        mov     esi, eax                ; RSI = the scan code
        mov     qword [Msg], 0
        test    esi, esi
        jnz     .look
        cmp     ebx, ' '
        jb      .look
        cmp     ebx, 0xFF
        ja      .key
        mov     ecx, ebx                ; an ordinary character
        call    type_char
        mov     qword [Goal], -1
        jmp     .key
.look:
        lea     rdi, [Keys]
        mov     ecx, KEY_COUNT
.entry:
        cmp     byte [rdi], 1
        je      .scan
        test    esi, esi
        jnz     .next
        cmp     bl, [rdi + 1]
        je      .found
        jmp     .next
.scan:
        test    esi, esi
        jz      .next
        movzx   eax, byte [rdi + 1]
        cmp     eax, esi
        je      .found
.next:
        add     rdi, 8
        dec     ecx
        jnz     .entry
        jmp     .key                    ; a key that does nothing
.found:
        ; The column that Up and Down aim for is where the cursor was before
        ; the first of them, so a short line in between doesn't pull it left.
        cmp     byte [rdi + 2], 0
        je      .not_vertical
        cmp     qword [Goal], -1
        jne     .run
        mov     rax, [CurCol]
        sub     rax, [Margin]
        mov     [Goal], rax
        jmp     .run
.not_vertical:
        mov     qword [Goal], -1
.run:
        movzx   r12d, byte [Typing]     ; R12 = what the last key did
        mov     byte [Typing], DID_OTHER
        inc     qword [Group]
        mov     ecx, r12d
        lea     rax, [edit]
        mov     edx, [rdi + 4]
        add     rax, rdx
        call    rax                     ; carry set: leave
        jnc     .key
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; Moving the cursor. Every key's routine is called with RCX = what the last
; key did, and returns carry clear (set means leave the editor).
; ---------------------------------------------------------------------------
k_left:
        cmp     qword [Cur], 0
        je      .out
        dec     qword [Cur]
.out:
        clc
        ret

k_right:
        mov     rax, [Cur]
        cmp     rax, [Len]
        jae     .out
        inc     qword [Cur]
.out:
        clc
        ret

k_up:
        keep    rbx
        call    cursor_up
        give    rbx
        clc
        ret
k_down:
        keep    rbx
        call    cursor_down
        give    rbx
        clc
        ret
k_page_up:
        keep    rbx
        mov     rbx, [Rows]
        dec     rbx
.next:
        call    cursor_up
        dec     rbx
        jg      .next
        give    rbx
        clc
        ret
k_page_down:
        keep    rbx
        mov     rbx, [Rows]
        dec     rbx
.next:
        call    cursor_down
        dec     rbx
        jg      .next
        give    rbx
        clc
        ret

cursor_up:
        sub     rsp, 40
        mov     rcx, [Cur]
        call    row_of
        mov     rcx, rax
        call    row_before
        jc      .out
        mov     rcx, rax
        call    cursor_in_row
.out:
        add     rsp, 40
        ret
cursor_down:
        sub     rsp, 40
        mov     rcx, [Cur]
        call    row_of
        mov     rcx, rax
        call    row_end
        cmp     rdx, -1
        je      .out
        mov     rcx, rdx
        call    cursor_in_row
.out:
        add     rsp, 40
        ret

; cursor_in_row: RCX = where a row starts. Puts the cursor in column Goal of
; it, or at its end if it's shorter.
cursor_in_row:
        keep    rbx
        mov     rbx, rcx
        call    row_last
        add     rbx, [Goal]
        cmp     rbx, rax
        jbe     .set
        mov     rbx, rax
.set:
        mov     [Cur], rbx
        give    rbx
        ret

; row_last: RCX = where a row starts. Returns RAX = the last place on it the
; cursor can be. (Where a paragraph goes on in the next row, the place after
; the last character is the start of that one.)
row_last:
        sub     rsp, 40
        call    row_end
        cmp     rax, rdx
        jne     .out
        dec     rax
.out:
        add     rsp, 40
        ret

; Home: to the start of the row, and then of the paragraph. End the same.
k_home:
        keep    rbx
        mov     rcx, [Cur]
        call    row_of
        cmp     rax, [Cur]
        jne     .set
        mov     rcx, rax
        call    line_start
.set:
        mov     [Cur], rax
        give    rbx
        clc
        ret
k_end:
        keep    rbx
        mov     rcx, [Cur]
        call    row_of
        mov     rcx, rax
        call    row_last
        cmp     rax, [Cur]
        jne     .set
        mov     rcx, rax
        call    line_stop
.set:
        mov     [Cur], rax
        give    rbx
        clc
        ret

; ---------------------------------------------------------------------------
; Changing the text. Each returns carry set, with a message set, if it can't.
;
; text_insert: RCX = where, RDX = the characters, R8 = how many.
; ---------------------------------------------------------------------------
text_insert:
        keep    rbx, rsi, rdi, r12
        cmp     byte [TooOdd], 0
        jne     .read_only
        mov     rbx, rcx                ; RBX = where
        mov     rsi, rdx                ; RSI = the characters
        mov     r12, r8                 ; R12 = how many
        test    r8, r8
        jz      .ok
        mov     rax, [Len]
        add     rax, r12
        add     rax, 16                 ; (parse needs a little more)
        cmp     rax, [Cap]
        jbe     .room
        lea     rdi, [rax + rax]
        dos     DOS_RESIZE, [Buf], rdi
        jc      .no_memory
        mov     [Buf], rax
        mov     [Cap], rdi
.room:
        mov     rcx, [Len]              ; move what's after it up, from the end
        sub     rcx, rbx
        mov     rdi, [Buf]
        add     rdi, [Len]
        lea     rdx, [rdi - 1]
        lea     rdi, [rdi + r12 - 1]
        xchg    rsi, rdx
        std
        rep     movsb
        cld
        mov     rsi, rdx
        mov     rdi, [Buf]
        add     rdi, rbx
        mov     rcx, r12
        rep     movsb
        add     [Len], r12
        mov     byte [Changed], 1
        mov     byte [Modified], 1
        cmp     byte [NoLog], 0
        jne     .ok
        mov     rcx, rbx
        mov     rdx, r12
        xor     r8d, r8d
        call    log_change
.ok:
        clc
        jmp     .out
.read_only:
        lea     rax, [t_odd]
        mov     [Msg], rax
        stc
        jmp     .out
.no_memory:
        lea     rax, [t_no_room]
        mov     [Msg], rax
        stc
.out:
        give    rbx, rsi, rdi, r12
        ret

; text_delete: RCX = where, RDX = how many characters.
text_delete:
        keep    rbx, rsi, rdi, r12
        cmp     byte [TooOdd], 0
        jne     .read_only
        mov     rbx, rcx
        mov     r12, rdx
        test    rdx, rdx
        jz      .ok
        cmp     byte [NoLog], 0
        jne     .logged
        mov     r8d, 1
        call    log_change
.logged:
        mov     rdi, [Buf]
        add     rdi, rbx
        lea     rsi, [rdi + r12]
        mov     rcx, [Len]
        sub     rcx, rbx
        sub     rcx, r12
        rep     movsb
        sub     [Len], r12
        mov     byte [Changed], 1
        mov     byte [Modified], 1
.ok:
        clc
        jmp     .out
.read_only:
        lea     rax, [t_odd]
        mov     [Msg], rax
        stc
.out:
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; log_change: remember a change, so that it can be undone. RCX = where, RDX =
; how many characters, R8 = 1 if they're about to be deleted, 0 if they've
; been put in. If there's no memory for it, everything remembered so far is
; forgotten, since undoing only the older changes would make a mess.
; ---------------------------------------------------------------------------
log_change:
        keep    rbx, rsi, rdi, r12
        mov     rbx, rcx
        mov     r12, rdx
        mov     rsi, r8
        lea     rax, [.forget]
        mov     [CatchRip], rax
        mov     [CatchRsp], rsp
        ; Typing one character after another makes one record grow.
        mov     rax, [Undo + VEC.Used]
        test    rax, rax
        jz      .new
        test    rsi, rsi
        jnz     .new
        add     rax, [Undo + VEC.Ptr]
        sub     rax, UN_SIZE
        cmp     qword [rax + UN.Deleted], 0
        jne     .new
        mov     rcx, [rax + UN.Group]
        cmp     rcx, [Group]
        jne     .new
        mov     rcx, [rax + UN.Pos]
        add     rcx, [rax + UN.Len]
        cmp     rcx, rbx
        jne     .new
        add     [rax + UN.Len], r12
        jmp     .out
.new:
        lea     rdx, [r12 + UN_SIZE]
        test    rsi, rsi
        jnz     .size
        mov     edx, UN_SIZE
.size:
        mov     rax, [Undo + VEC.Used]
        add     rax, rdx
        cmp     rax, UNDO_MOST
        ja      .forget
        lea     rcx, [Undo]
        mov     rdi, rdx
        call    vec_room
        add     [Undo + VEC.Used], rdi
        mov     rdi, rax
        test    rsi, rsi
        jz      .record
        push    rsi
        mov     rsi, [Buf]
        add     rsi, rbx
        mov     rcx, r12
        rep     movsb
        pop     rsi
.record:
        mov     [rdi + UN.Pos], rbx
        mov     [rdi + UN.Len], r12
        mov     [rdi + UN.Deleted], rsi
        mov     rax, [Group]
        mov     [rdi + UN.Group], rax
        jmp     .out
.forget:
        mov     qword [Undo + VEC.Used], 0
.out:
        give    rbx, rsi, rdi, r12
        ret

; k_undo: undo the last change: every record of the last group.
k_undo:
        keep    rbx, rsi, rdi
        mov     byte [NoLog], 1
        cmp     qword [Undo + VEC.Used], 0
        jne     .first
        lea     rax, [t_no_undo]
        mov     [Msg], rax
        jmp     .out
.first:
        mov     rbx, [Undo + VEC.Used]
        add     rbx, [Undo + VEC.Ptr]
        mov     rdi, [rbx - UN_SIZE + UN.Group]
.next:
        mov     rbx, [Undo + VEC.Used]
        test    rbx, rbx
        jz      .out
        add     rbx, [Undo + VEC.Ptr]
        sub     rbx, UN_SIZE
        cmp     [rbx + UN.Group], rdi
        jne     .out
        mov     rsi, [rbx + UN.Len]
        mov     rcx, [rbx + UN.Pos]
        mov     [Cur], rcx
        cmp     qword [rbx + UN.Deleted], 0
        jne     .deleted
        mov     rdx, rsi
        call    text_delete
        sub     qword [Undo + VEC.Used], UN_SIZE
        jmp     .next
.deleted:
        mov     rdx, rbx
        sub     rdx, rsi
        mov     r8, rsi
        call    text_insert
        jc      .out
        add     [Cur], rsi
        add     rsi, UN_SIZE
        sub     [Undo + VEC.Used], rsi
        jmp     .next
.out:
        mov     byte [NoLog], 0
        give    rbx, rsi, rdi
        clc
        ret

; ---------------------------------------------------------------------------
; Typing. A word at a time is undone: a space ends the group.
; ---------------------------------------------------------------------------
type_char:
        sub     rsp, 40
        mov     [KeyChar], cl
        cmp     byte [Typing], DID_TYPE
        jne     .group
        cmp     cl, ' '
        jne     .put
.group:
        inc     qword [Group]
.put:
        mov     byte [Typing], DID_TYPE
        call    put_one
        add     rsp, 40
        ret

; put_one: put KeyChar in at the cursor, and move past it.
put_one:
        sub     rsp, 40
        mov     rcx, [Cur]
        lea     rdx, [KeyChar]
        mov     r8d, 1
        call    text_insert
        jc      .out
        inc     qword [Cur]
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

k_enter:
        sub     rsp, 40
        mov     byte [KeyChar], 10
        call    put_one
        add     rsp, 40
        clc
        ret

; Tab: in a listing it's spaces, up to the next 8th column, because that's
; how a listing is printed. Anywhere else it's a tab.
k_tab:
        keep    rbx
        mov     byte [KeyChar], 9
        cmp     byte [DocBad], 0
        jne     .one
        mov     rcx, [Cur]
        call    line_number
        shl     rax, 5
        add     rax, [Lines + VEC.Ptr]
        cmp     byte [rax + LI.Kind], LK_CODE
        jne     .one
        mov     byte [KeyChar], ' '
        mov     rcx, [Cur]
        call    line_start
        mov     rbx, rax
.space:
        call    put_one
        jc      .out
        mov     rax, [Cur]
        sub     rax, rbx
        test    al, 7
        jnz     .space
        jmp     .out
.one:
        call    put_one
.out:
        give    rbx
        clc
        ret

k_backspace:
        sub     rsp, 40
        cmp     ecx, DID_BACK           ; a run of them is undone together
        jne     .group
        dec     qword [Group]
.group:
        mov     byte [Typing], DID_BACK
        mov     rcx, [Cur]
        test    rcx, rcx
        jz      .out
        dec     rcx
        mov     edx, 1
        call    text_delete
        jc      .out
        dec     qword [Cur]
.out:
        add     rsp, 40
        clc
        ret

k_delete:
        sub     rsp, 40
        cmp     ecx, DID_DELETE
        jne     .group
        dec     qword [Group]
.group:
        mov     byte [Typing], DID_DELETE
        mov     rcx, [Cur]
        cmp     rcx, [Len]
        jae     .out
        mov     edx, 1
        call    text_delete
.out:
        add     rsp, 40
        clc
        ret

; ---------------------------------------------------------------------------
; Ctrl-Y deletes a paragraph, and Ctrl-U puts it back, wherever the cursor is
; by then. Several in a row are kept together, so this is how to move a
; piece of the manuscript.
; ---------------------------------------------------------------------------
k_kill:
        keep    rbx, rsi, rdi
        mov     byte [Typing], DID_KILL
        cmp     ecx, DID_KILL
        je      .more
        mov     qword [Killed + VEC.Used], 0
.more:
        mov     rcx, [Cur]
        call    line_start
        mov     rbx, rax                ; RBX = where it starts
        mov     rcx, rax
        call    line_stop
        mov     rsi, rax
        sub     rsi, rbx                ; RSI = its length
        cmp     rax, [Len]
        jae     .last
        inc     rsi                     ; with its line end
.last:
        test    rsi, rsi
        jz      .out
        lea     rax, [.no_memory]
        mov     [CatchRip], rax
        mov     [CatchRsp], rsp
        lea     rcx, [Killed]
        lea     rdx, [rsi + 1]
        call    vec_room
        mov     rdi, rax
        mov     rcx, rsi
        mov     rdx, rsi
        mov     rsi, [Buf]
        add     rsi, rbx
        rep     movsb
        mov     rsi, rdx
        cmp     byte [rdi - 1], 10      ; (the very last line has none)
        je      .ended
        mov     byte [rdi], 10
        inc     rdx
.ended:
        add     [Killed + VEC.Used], rdx
        mov     rcx, rbx
        mov     rdx, rsi
        call    text_delete
        jc      .out
        mov     [Cur], rbx
        jmp     .out
.no_memory:
        lea     rax, [t_no_room]
        mov     [Msg], rax
.out:
        give    rbx, rsi, rdi
        clc
        ret

k_put_back:
        keep    rbx
        cmp     qword [Killed + VEC.Used], 0
        jne     .some
        lea     rax, [t_no_killed]
        mov     [Msg], rax
        jmp     .out
.some:
        mov     rcx, [Cur]
        call    line_start
        mov     rbx, rax
        mov     rcx, rax
        mov     rdx, [Killed + VEC.Ptr]
        mov     r8, [Killed + VEC.Used]
        call    text_insert
        jc      .out
        add     rbx, [Killed + VEC.Used]
        mov     [Cur], rbx
.out:
        give    rbx
        clc
        ret

; ---------------------------------------------------------------------------
; Bold, italic and code: put the marks round the word the cursor is in, or
; take them off if they're there. Between words, put in an empty pair with
; the cursor in the middle.
; ---------------------------------------------------------------------------
k_bold:
        lea     rdx, [t_stars]
        mov     r8d, 2
        jmp     mark_word
k_italic:
        lea     rdx, [t_stars]
        mov     r8d, 1
        jmp     mark_word
k_code:
        lea     rdx, [t_tick]
        mov     r8d, 1
; mark_word: RDX = the mark, R8 = its length.
mark_word:
        keep    rbx, rsi, rdi, r12, r13
        mov     rsi, rdx
        mov     rdi, r8
        mov     rbx, [Cur]              ; RBX = where the word starts
        mov     r12, [Buf]
.start:
        test    rbx, rbx
        jz      .started
        mov     al, [r12 + rbx - 1]
        call    in_word
        jnc     .started
        dec     rbx
        jmp     .start
.started:
        mov     r13, [Cur]              ; R13 = where it ends
.end:
        cmp     r13, [Len]
        jae     .ended
        mov     al, [r12 + r13]
        call    in_word
        jnc     .ended
        inc     r13
        jmp     .end
.ended:
        cmp     rbx, r13
        je      .pair
        ; How many of the mark's character are round it already?
        mov     al, [rsi]
        mov     rdx, rbx
        mov     rcx, r13
        xor     r8d, r8d
.count:
        cmp     r8d, 3
        jae     .counted
        test    rdx, rdx
        jz      .counted
        cmp     rcx, [Len]
        jae     .counted
        cmp     [r12 + rdx - 1], al
        jne     .counted
        cmp     [r12 + rcx], al
        jne     .counted
        dec     rdx
        inc     rcx
        inc     r8d
        jmp     .count
.counted:
        cmp     edi, 2                  ; two or three stars: it's bold
        je      .is_bold
        test    r8d, 1                  ; one or three: it's italic (or code)
        jnz     .take_off
        jmp     .put_on
.is_bold:
        cmp     r8d, 2
        jae     .take_off
.put_on:
        mov     rcx, r13                ; the end first, so RBX still counts
        mov     rdx, rsi
        mov     r8, rdi
        call    text_insert
        jc      .out
        mov     rcx, rbx
        mov     rdx, rsi
        mov     r8, rdi
        call    text_insert
        jc      .out
        add     [Cur], rdi
        jmp     .out
.take_off:
        mov     rcx, r13
        mov     rdx, rdi
        call    text_delete
        jc      .out
        mov     rcx, rbx
        sub     rcx, rdi
        mov     rdx, rdi
        call    text_delete
        jc      .out
        sub     [Cur], rdi
        jmp     .out
.pair:
        mov     rcx, [Cur]
        mov     rdx, rsi
        mov     r8, rdi
        call    text_insert
        jc      .out
        mov     rcx, [Cur]
        mov     rdx, rsi
        mov     r8, rdi
        call    text_insert
        jc      .out
        add     [Cur], rdi
.out:
        give    rbx, rsi, rdi, r12, r13
        clc
        ret

; in_word: AL = a character. Carry set if it can be part of a word. (Changes
; nothing.)
in_word:
        cmp     al, 0xC0                ; accented letters
        jae     .yes
        cmp     al, 0x92                ; a curly apostrophe
        je      .yes
        cmp     al, "'"
        je      .yes
        cmp     al, '-'
        je      .yes
        cmp     al, '_'
        je      .yes
        cmp     al, '0'
        jb      .no
        cmp     al, '9'
        jbe     .yes
        cmp     al, 'A'
        jb      .no
        cmp     al, 'Z'
        jbe     .yes
        cmp     al, 'a'
        jb      .no
        cmp     al, 'z'
        jbe     .yes
.no:
        clc
        ret
.yes:
        stc
        ret

; ---------------------------------------------------------------------------
; Saving, exporting, leaving.
; ---------------------------------------------------------------------------
k_save:
        sub     rsp, 40
        call    save_file
        add     rsp, 40
        clc
        ret

k_leave:
        sub     rsp, 40
        cmp     byte [Modified], 0
        je      .leave
        lea     rcx, [t_ask_save]
        call    ask_key
        cmp     eax, 'n'
        je      .leave
        cmp     eax, 'y'
        jne     .stay
        call    save_file
        jnc     .leave                  ; (if it can't be saved, stay)
.stay:
        add     rsp, 40
        clc
        ret
.leave:
        add     rsp, 40
        stc
        ret

k_export:
        keep    rbx
        cmp     byte [DocBad], 0
        jne     .out
        lea     rcx, [t_ask_export]
        call    ask_key
        mov     ebx, 'E'
        cmp     eax, 'i'
        je      .write
        mov     ebx, 'S'
        cmp     eax, 't'
        jne     .out
.write:
        mov     ecx, ebx
        call    export_name
        mov     ecx, ebx
        call    export_file
        jc      .error
        lea     rcx, [MsgBuf]           ; "Wrote CHAPTER1.icml"
        lea     rdx, [t_wrote]
        call    str_copy
        mov     ebx, eax
        lea     rcx, [OutName]
        call    name_part
        mov     rdx, rax
        lea     rcx, [MsgBuf]
        add     rcx, rbx
        call    str_copy
        lea     rax, [MsgBuf]
        mov     [Msg], rax
        jmp     .out
.error:
        dos     DOS_ERRMSG, rax
        mov     [Msg], rax
.out:
        give    rbx
        clc
        ret

; ---------------------------------------------------------------------------
; The formatted view, the margin, and checking.
; ---------------------------------------------------------------------------
k_view:
        sub     rsp, 40
        mov     rcx, [Cur]
        call    line_number
        inc     rax
        mov     [ViewLine], rax
        call    view
        add     rsp, 40
        clc
        ret

k_margin:
        xor     byte [BigMargin], 1
        clc
        ret

; F7: look at the other manuscripts in the folder again too, because links
; may go to them.
k_check:
        sub     rsp, 40
        mov     byte [FolderRead], 0
        mov     byte [Changed], 0
        call    parse
        mov     rcx, [Problems]
        call    say_problems
        cmp     qword [Problems], 0
        je      .say
        lea     rcx, [MsgBuf]
        call    str_len
        lea     rcx, [MsgBuf]
        add     rcx, rax
        lea     rdx, [t_next_one]
        call    str_copy
.say:
        lea     rax, [MsgBuf]
        mov     [Msg], rax
        add     rsp, 40
        clc
        ret

; F8: go to the next line with a problem.
k_problem:
        keep    rbx
        cmp     qword [Problems], 0
        je      .none
        mov     rcx, [Cur]
        call    line_number
        mov     rbx, rax
        mov     rcx, [LineCount]
.next:
        inc     rbx
        cmp     rbx, [LineCount]
        jb      .look
        xor     ebx, ebx
.look:
        mov     rax, rbx
        shl     rax, 5
        add     rax, [Lines + VEC.Ptr]
        cmp     qword [rax + LI.Error], 0
        jne     .found
        dec     rcx
        jnz     .next
.none:
        lea     rax, [t_no_problems]
        mov     [Msg], rax
        jmp     .out
.found:
        mov     rax, [rax + LI.Start]
        mov     [Cur], rax
.out:
        give    rbx
        clc
        ret

; ---------------------------------------------------------------------------
; Finding and replacing. Capitals and small letters count as the same.
;
; text_find: RCX = where to start. Returns RAX = where FindBuf's text is
; next; carry set if it isn't anywhere from there on.
; ---------------------------------------------------------------------------
text_find:
        keep    rbx, rsi, rdi
        mov     rsi, [Buf]
        mov     rbx, rcx
.at:
        mov     rdx, rbx
        lea     rdi, [FindBuf]
.char:
        mov     cl, [rdi]
        test    cl, cl
        jz      .found
        cmp     rdx, [Len]
        jae     .none
        call    char_upper
        mov     r8b, al
        mov     cl, [rsi + rdx]
        call    char_upper
        cmp     al, r8b
        jne     .no
        inc     rdx
        inc     rdi
        jmp     .char
.no:
        inc     rbx
        jmp     .at
.found:
        mov     rax, rbx
        clc
        jmp     .out
.none:
        stc
.out:
        give    rbx, rsi, rdi
        ret

k_find:
        sub     rsp, 40
        lea     rcx, [t_find]
        lea     rdx, [FindBuf]
        call    ask
        jc      .out
        mov     rcx, [Cur]              ; (it may be right here)
        call    find_go
.out:
        add     rsp, 40
        clc
        ret
k_again:
        sub     rsp, 40
        mov     rcx, [Cur]
        inc     rcx
        call    find_go
        add     rsp, 40
        clc
        ret

; find_go: RCX = where to start. Moves the cursor there, going on from the
; start of the manuscript if it isn't in the rest.
find_go:
        sub     rsp, 40
        cmp     byte [FindBuf], 0
        je      .out
        call    text_find
        jnc     .found
        xor     ecx, ecx
        call    text_find
        jc      .none
        lea     rcx, [t_wrapped]
        mov     [Msg], rcx
.found:
        mov     [Cur], rax
        jmp     .out
.none:
        lea     rax, [t_not_found]
        mov     [Msg], rax
.out:
        add     rsp, 40
        ret

; Ctrl-R: from the cursor to the end, asking about each one.
k_replace:
        keep    rbx, rsi, rdi, r12, r13
        lea     rcx, [t_replace]
        lea     rdx, [FindBuf]
        call    ask
        jc      .out
        cmp     byte [FindBuf], 0
        je      .out
        lea     rcx, [t_with]
        lea     rdx, [SwapBuf]
        call    ask
        jc      .out
        lea     rcx, [FindBuf]
        call    str_len
        mov     rsi, rax                ; RSI, RDI = their lengths
        lea     rcx, [SwapBuf]
        call    str_len
        mov     rdi, rax
        xor     ebx, ebx                ; RBX = how many were replaced
        xor     r12d, r12d              ; R12 = 1: all the rest
        mov     r13, [Cur]              ; R13 = where to look from
.next:
        mov     rcx, r13
        call    text_find
        jc      .done
        mov     [Cur], rax
        mov     r13, rax
        test    r12, r12
        jnz     .swap
        call    draw_text
        lea     rcx, [t_this_one]
        call    ask_key
        cmp     eax, 'y'
        je      .swap
        cmp     eax, 'n'
        je      .skip
        cmp     eax, 'a'
        jne     .done
        mov     r12d, 1
.swap:
        mov     rcx, r13
        mov     rdx, rsi
        call    text_delete
        jc      .out
        mov     rcx, r13
        lea     rdx, [SwapBuf]
        mov     r8, rdi
        call    text_insert
        jc      .out
        add     r13, rdi
        mov     [Cur], r13
        inc     ebx
        jmp     .next
.skip:
        add     r13, rsi
        jmp     .next
.done:
        mov     rcx, rbx
        lea     rdx, [MsgBuf]
        xor     r8d, r8d
        call    num_to_dec
        lea     rcx, [MsgBuf]
        add     rcx, rax
        lea     rdx, [t_replaced]
        call    str_copy
        lea     rax, [MsgBuf]
        mov     [Msg], rax
.out:
        give    rbx, rsi, rdi, r12, r13
        clc
        ret

; Ctrl-G: go to a line. Past the last one is the last one.
k_goto:
        sub     rsp, 40
        mov     byte [AskNumber], 0
        lea     rcx, [t_goto]
        lea     rdx, [AskNumber]
        call    ask
        jc      .out
        lea     rcx, [AskNumber]
        call    str_to_num
        jc      .out
        test    rax, rax
        jz      .first
        dec     rax
.first:
        cmp     rax, [LineCount]
        jb      .go
        mov     rax, [LineCount]
        dec     rax
.go:
        cmp     byte [DocBad], 0
        jne     .out
        shl     rax, 5
        add     rax, [Lines + VEC.Ptr]
        mov     rax, [rax + LI.Start]
        mov     [Cur], rax
.out:
        add     rsp, 40
        clc
        ret

; ---------------------------------------------------------------------------
; F4: the list of commands, to choose one from. What's in the list comes from
; the table, so a stylesheet's own commands are there too.
; ---------------------------------------------------------------------------
k_commands:
        keep    rbx, rsi, rdi, r12, r13
        call    menu_list
        mov     r12, [MenuCount]        ; R12 = how many
        mov     rbx, [MenuAt]           ; RBX = the one that's lit
        cmp     rbx, r12
        jb      .show
        xor     ebx, ebx
.show:
        mov     [MenuAt], rbx
        mov     r13, [Rows]
        sub     r13, 2                  ; R13 = how many fit
        mov     rax, [MenuTop]          ; keep the lit one in sight
        cmp     rbx, rax
        jae     .below
        mov     rax, rbx
.below:
        mov     rcx, rbx
        sub     rcx, r13
        inc     rcx
        cmp     rax, rcx
        jge     .top
        mov     rax, rcx
.top:
        mov     [MenuTop], rax
        mov     rsi, rax                ; RSI = the one being drawn
        call    screen_clear
        mov     ecx, 1
        xor     edx, edx
        lea     r8, [t_menu]
        mov     r9d, EC_HEADING
        mov     r10d, COLS_MAX
        call    screen_text
        mov     edi, 2                  ; RDI = its row
.item:
        cmp     rsi, r12
        jae     .drawn
        cmp     rdi, [Rows]
        jae     .drawn
        mov     rcx, rsi
        mov     rdx, rdi
        call    menu_draw
        inc     rsi
        inc     rdi
        jmp     .item
.drawn:
        lea     rcx, [t_menu_keys]
        call    bar_say
        dos     DOS_GETKEY
        movzx   ecx, ax
        shr     eax, 16
        cmp     eax, K_ESC
        je      .out
        cmp     eax, K_F4
        je      .out
        cmp     eax, K_UP
        je      .up
        cmp     eax, K_DOWN
        je      .down
        cmp     eax, K_PAGE_UP
        je      .page_up
        cmp     eax, K_PAGE_DOWN
        je      .page_down
        cmp     eax, K_HOME
        je      .first
        cmp     eax, K_END
        je      .last
        test    eax, eax
        jnz     .show
        cmp     ecx, 13
        je      .chosen
        cmp     ecx, ' '                ; a letter: the next one with it
        jbe     .show
        call    char_upper
        mov     r8b, al
        mov     rdx, r12
        mov     rsi, rbx
.letter:
        inc     rsi
        cmp     rsi, r12
        jb      .letter_in
        xor     esi, esi
.letter_in:
        lea     rax, [MenuList]
        mov     rax, [rax + rsi*8]
        mov     rax, [rax + CMD.Name]
        mov     cl, [rax + 1]
        call    char_upper
        cmp     al, r8b
        je      .letter_found
        dec     rdx
        jnz     .letter
        jmp     .show
.letter_found:
        mov     rbx, rsi
        jmp     .show
.up:
        test    rbx, rbx
        jz      .show
        dec     rbx
        jmp     .show
.page_up:
        sub     rbx, r13
        jns     .show
.first:
        xor     ebx, ebx
        jmp     .show
.down:
        inc     rbx
        jmp     .limit
.page_down:
        add     rbx, r13
.limit:
        cmp     rbx, r12
        jb      .show
.last:
        lea     rbx, [r12 - 1]
        jmp     .show
.chosen:
        lea     rax, [MenuList]
        mov     rcx, [rax + rbx*8]
        call    put_command
.out:
        give    rbx, rsi, rdi, r12, r13
        clc
        ret

; menu_list: the commands that can be put in -> MenuList, MenuCount.
menu_list:
        keep    rbx, rsi, rdi
        mov     qword [MenuCount], 0
        lea     rsi, [Cmds]
        mov     rdi, [CmdCount]
.next:
        test    rdi, rdi
        jz      .out
        mov     rcx, [rsi + CMD.Name]
        call    cmd_find                ; (a later one of the same name wins)
        cmp     rax, rsi
        jne     .skip
        cmp     qword [rsi + CMD.Kind], KIND_OPTION
        je      .skip
        cmp     qword [rsi + CMD.Kind], KIND_ROLE
        jne     .add
        mov     rcx, rsi                ; these are for text that's marked;
        call    role_text               ; not all of them have a mark of
        jc      .skip                   ; their own
.add:
        mov     rax, [MenuCount]
        inc     qword [MenuCount]
        lea     rcx, [MenuList]
        mov     [rcx + rax*8], rsi
.skip:
        add     rsi, CMD_SIZE
        dec     rdi
        jmp     .next
.out:
        give    rbx, rsi, rdi
        ret

; menu_draw: RCX = which one, RDX = its row.
menu_draw:
        keep    rbx, rsi, rdi, r12
        mov     rdi, rdx
        mov     bl, EC_TEXT
        mov     r12d, EC_COMMAND
        cmp     rcx, [MenuAt]
        jne     .color
        mov     bl, COLOR_BAR           ; lit: a bar across the list
        mov     r12d, COLOR_BAR
.color:
        lea     rax, [MenuList]
        mov     rsi, [rax + rcx*8]
        cmp     bl, COLOR_BAR
        jne     .name
        mov     ecx, 1
.bar:
        mov     rdx, rdi
        mov     r8d, ' ' + COLOR_BAR * 256
        call    screen_put
        inc     ecx
        cmp     ecx, 76
        jb      .bar
.name:
        mov     ecx, 2
        mov     rdx, rdi
        mov     r8, [rsi + CMD.Name]
        mov     r9d, r12d
        mov     r10d, 14
        call    screen_text
        mov     ecx, 18
        mov     rdx, rdi
        mov     r8, [rsi + CMD.Desc]
        movzx   r9d, bl
        mov     r10d, 56
        call    screen_text
        give    rbx, rsi, rdi, r12
        ret

; role_text: RCX = the entry of something inside a paragraph. Returns RAX =
; what to put in for it, RDX = where in that the cursor goes; carry set if
; there's nothing to put in. The result is in MsgBuf or a string here.
role_text:
        keep    rbx, rsi
        mov     rbx, rcx
        lea     rsi, [RoleTexts]
        cmp     qword [rbx + CMD.Kind], KIND_CHAR
        je      .char
.next:
        cmp     byte [rsi], 0
        je      .none
        mov     rcx, rsi
        mov     rdx, [rbx + CMD.Name]
        call    str_compare
        mov     ebx, ebx
        test    eax, eax
        jz      .found
        mov     rcx, rsi
        call    str_len
        lea     rsi, [rsi + rax + 2]    ; past the name and the number
        mov     rcx, rsi
        call    str_len
        lea     rsi, [rsi + rax + 1]
        jmp     .next
.found:
        mov     rcx, rsi
        call    str_len
        movzx   edx, byte [rsi + rax + 1]
        lea     rax, [rsi + rax + 2]
        clc
        jmp     .out
.char:
        lea     rcx, [MsgBuf]           ; {red:}
        mov     byte [rcx], '{'
        inc     rcx
        mov     rdx, [rbx + CMD.Name]
        inc     rdx
        xor     eax, eax
.copy:
        mov     r8b, [rdx + rax]
        test    r8b, r8b
        jz      .copied
        cmp     eax, NAME_MAX
        jae     .copied
        mov     [rcx + rax], r8b
        inc     eax
        jmp     .copy
.copied:
        mov     word [rcx + rax], ':}'
        mov     byte [rcx + rax + 2], 0
        lea     rdx, [rax + 2]
        lea     rax, [MsgBuf]
        clc
        jmp     .out
.none:
        stc
.out:
        give    rbx, rsi
        ret
; The name, where the cursor goes, and the text.
RoleTexts       db      '@bold', 0, 2, '****', 0
                db      '@italic', 0, 1, '**', 0
                db      '@bolditalic', 0, 3, '******', 0
                db      '@code', 0, 1, '``', 0
                db      '@footnote', 0, 2, '[^]', 0
                db      '@index', 0, 2, '[#]', 0
                db      '@anchor', 0, 8, '{anchor:}', 0
                db      '@link', 0, 6, '{link:|}', 0
                db      0

; ---------------------------------------------------------------------------
; put_command: RCX = a command's entry. Puts it in where it belongs.
;   A paragraph's goes at the start of the cursor's paragraph, in place of
;   the one that's there. .CODE and the like go on a line of their own, with
;   their .END, and the cursor goes between. .PB and .END get a line too.
; ---------------------------------------------------------------------------
put_command:
        keep    rbx, rsi, rdi, r12, r13
        mov     rbx, rcx                ; RBX = the entry
        mov     r13, [Cur]
        mov     rax, [rbx + CMD.Kind]
        cmp     rax, KIND_ROLE
        je      .inside
        cmp     rax, KIND_CHAR
        je      .inside
        mov     rcx, [Cur]
        call    line_start
        mov     rsi, rax                ; RSI = where the paragraph starts
        mov     rcx, rax
        call    line_stop
        mov     rdi, rax                ; RDI = where it ends
        lea     rcx, [MsgBuf]           ; its name, in MsgBuf
        mov     rdx, [rbx + CMD.Name]
        call    str_copy
        mov     r12, rax                ; R12 = the length
        mov     rax, [rbx + CMD.Kind]
        cmp     rax, KIND_CODE
        je      .block
        cmp     rax, KIND_TABLE
        je      .block
        cmp     rax, KIND_BLOCK
        je      .block
        lea     rcx, [MsgBuf]
        lea     rdx, [t_pb]
        call    same_text
        je      .alone
        lea     rcx, [MsgBuf]
        lea     rdx, [t_end]
        call    same_text
        je      .alone

        ; Take off the command that's there, if it's a paragraph's.
        mov     rax, [Buf]
        cmp     rsi, rdi
        jae     .paragraph
        cmp     byte [rax + rsi], '.'
        jne     .paragraph
        mov     rcx, rsi
        lea     rdx, [NameBuf]
        xor     r8d, r8d
.old:
        cmp     rcx, rdi
        jae     .old_end
        mov     r9b, [rax + rcx]
        cmp     r9b, ' '
        je      .old_end
        cmp     r8d, NAME_MAX
        jae     .paragraph
        mov     [rdx + r8], r9b
        inc     rcx
        inc     r8d
        jmp     .old
.old_end:
        mov     byte [rdx + r8], 0
        mov     rdi, rcx
        sub     rdi, rsi                ; RDI = how long it is
        mov     rcx, rdx
        call    cmd_find
        test    rax, rax
        jz      .paragraph
        cmp     qword [rax + CMD.Kind], KIND_PARA
        jne     .paragraph
        mov     rax, [Buf]
        lea     rdx, [rsi + rdi]
        cmp     byte [rax + rdx], ' '   ; (reading at Len is safe: a 0 is there)
        jne     .take
        inc     rdi
.take:
        mov     rcx, rsi
        mov     rdx, rdi
        call    text_delete
        jc      .out
        lea     rax, [rsi + rdi]
        cmp     r13, rax
        jae     .moved
        lea     r13, [rsi + rdi]
.moved:
        sub     r13, rdi
.paragraph:
        lea     rax, [MsgBuf]
        mov     byte [rax + r12], ' '
        inc     r12
        mov     rcx, rsi
        mov     rdx, rax
        mov     r8, r12
        call    text_insert
        jc      .out
        add     r13, r12
        mov     [Cur], r13
        jmp     .out

.block:
        lea     rcx, [MsgBuf]
        lea     rdx, [t_block_end]      ; a line between, and .END
        add     rcx, r12
        call    str_copy
        lea     r13, [rsi + r12 + 1]    ; the cursor goes on the empty one
        add     r12, rax
        jmp     .own_line
.alone:
        lea     r13, [rsi + r12 + 1]    ; the cursor goes on the line after
.own_line:
        mov     r8, r12
        cmp     rsi, rdi                ; if this line is empty, use it
        jne     .line_end
        cmp     rdi, [Len]              ; (but the manuscript's last line
        je      .line_end               ; needs one after it)
        jmp     .put
.line_end:
        lea     rax, [MsgBuf]
        mov     byte [rax + r8], 10
        inc     r8
.put:
        mov     rcx, rsi
        lea     rdx, [MsgBuf]
        call    text_insert
        jc      .out
        mov     [Cur], r13
        jmp     .out

.inside:
        mov     rcx, rbx
        call    role_text
        jc      .out
        mov     rsi, rax
        mov     rdi, rdx
        mov     rcx, rax
        call    str_len
        mov     rcx, [Cur]
        mov     rdx, rsi
        mov     r8, rax
        call    text_insert
        jc      .out
        add     [Cur], rdi
.out:
        give    rbx, rsi, rdi, r12, r13
        ret

; ---------------------------------------------------------------------------
; F1: two screens of help.
; ---------------------------------------------------------------------------
k_help:
        sub     rsp, 40
        lea     rcx, [t_keys]
        lea     rdx, [t_help_more]
        call    help_page
        cmp     eax, K_ESC
        je      .out
        lea     rcx, [t_markup]
        lea     rdx, [t_help_end]
        call    help_page
.out:
        add     rsp, 40
        clc
        ret

; help_page: RCX = its text, RDX = what the status bar says. Waits for a key,
; and returns EAX = its scan code.
help_page:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        mov     rbx, rdx
        call    screen_clear
        xor     edi, edi                ; RDI = the row
.line:
        mov     ecx, 1
.char:
        mov     al, [rsi]
        test    al, al
        jz      .done
        inc     rsi
        cmp     al, 10
        je      .next
        movzx   r8d, al
        or      r8d, EC_TEXT * 256
        mov     rdx, rdi
        call    screen_put
        inc     ecx
        jmp     .char
.next:
        inc     rdi
        cmp     rdi, [Rows]
        jb      .line
.done:
        mov     rcx, rbx
        call    bar_say
        dos     DOS_GETKEY
        shr     eax, 16
        give    rbx, rsi, rdi
        ret

; ---------------------------------------------------------------------------
; Questions, in the status bar.
;
; bar_say: RCX = some text: show the screen with only that in the bar.
; ---------------------------------------------------------------------------
bar_say:
        keep    rbx
        mov     rbx, rcx
        call    bar_start
        lea     rcx, [t_space]
        call    bar_add
        mov     rcx, rbx
        call    bar_add
        call    bar_end
        call    screen_show
        mov     rbx, [StatusLen]
        dos     DOS_GOTO, rbx, [Rows]
        give    rbx
        ret

; ask_key: RCX = a question. Returns EAX = the key that answers it, as a small
; letter, or 27 for Esc.
ask_key:
        sub     rsp, 40
        call    bar_say
        dos     DOS_GETKEY
        movzx   ecx, ax
        shr     eax, 16
        cmp     eax, K_ESC
        je      .esc
        mov     eax, ecx
        or      eax, 32
        jmp     .out
.esc:
        mov     eax, 27
.out:
        add     rsp, 40
        ret

; ask: RCX = a question, RDX = the answer (ASK_MAX + 1 bytes). What's there
; already is offered: Enter takes it, and the first character typed replaces
; it. Carry set if it's Esc; then the answer stays as it was.
ask:
        keep    rbx, rsi, rdi, r12
        mov     rsi, rcx
        mov     rdi, rdx
        lea     rcx, [AskBuf]
        call    str_copy
        mov     rbx, rax                ; RBX = how long it is
        mov     r12d, 1                 ; R12 = 1 while it's only offered
.show:
        call    bar_start
        lea     rcx, [t_space]
        call    bar_add
        mov     rcx, rsi
        call    bar_add
        lea     rcx, [AskBuf]
        call    bar_add
        call    bar_end
        call    screen_show
        dos     DOS_GOTO, [StatusLen], [Rows]
        dos     DOS_GETKEY
        movzx   ecx, ax
        shr     eax, 16
        cmp     eax, K_ESC
        je      .esc
        test    eax, eax
        jnz     .show
        cmp     ecx, 13
        je      .enter
        cmp     ecx, 8
        je      .back
        cmp     ecx, ' '
        jb      .show
        cmp     ecx, 0xFF
        ja      .show
        test    r12, r12
        jz      .add
        xor     ebx, ebx
        xor     r12d, r12d
.add:
        cmp     rbx, ASK_MAX
        jae     .show
        lea     rax, [AskBuf]
        mov     [rax + rbx], cl
        inc     rbx
        mov     byte [rax + rbx], 0
        jmp     .show
.back:
        xor     r12d, r12d
        test    rbx, rbx
        jz      .show
        dec     rbx
        lea     rax, [AskBuf]
        mov     byte [rax + rbx], 0
        jmp     .show
.enter:
        mov     rcx, rdi
        lea     rdx, [AskBuf]
        call    str_copy
        clc
        jmp     .out
.esc:
        stc
.out:
        give    rbx, rsi, rdi, r12
        ret

t_new_file      db 'A new file', 0
t_no_undo       db 'Nothing to undo', 0
t_no_killed     db 'No paragraph has been deleted with Ctrl-Y', 0
t_ask_save      db 'Save the changes? Y or N (Esc goes back) ', 0
t_ask_export    db 'Export for I, InDesign, or T, straight text without the commands? ', 0
t_next_one      db ' (F8 goes to the next one)', 0
t_find          db 'Find: ', 0
t_replace       db 'Replace: ', 0
t_with          db 'With: ', 0
t_this_one      db 'Replace this one? Y, N, A (all the rest) or Esc ', 0
t_replaced      db ' replaced', 0
t_goto          db 'Go to line: ', 0
t_stars         db '**', 0
t_tick          db '`', 0
t_block_end     db 10, 10, '.END', 0
t_menu          db 'Put in a command', 0
t_menu_keys     db 'Arrows or its first letter, then Enter   Esc Cancel ', 0
t_help_more     db 'Any key: the marks you can type   Esc Back to the text ', 0
t_help_end      db 'Any key: back to the text ', 0

t_keys  db      10
        db      'Arrows, Home, End, Page Up, Page Down    move', 10
        db      'Backspace, Delete                        erase a character', 10
        db      'Ctrl-Y   delete a paragraph              Ctrl-U   put it back here', 10
        db      'Ctrl-Z   undo', 10
        db      10
        db      'F4       put in a command, from a list', 10
        db      'Ctrl-B   bold                            Ctrl-T   italic', 10
        db      'Ctrl-K   code', 10
        db      10
        db      'Ctrl-F   find                            F3       find the next one', 10
        db      'Ctrl-R   replace                         Ctrl-G   go to a line', 10
        db      10
        db      'F5       read it formatted               F6       the margin, on or off', 10
        db      'F7       check it                        F8       go to the next problem', 10
        db      10
        db      'F2 or Ctrl-S   save', 10
        db      'Ctrl-E   export it, for Adobe InDesign (.ICML) or as straight text (.TXT)', 10
        db      'Esc      leave', 10
        db      0

t_markup db     10
        db      'Each line is one paragraph, as long as you like. A command at the start', 10
        db      'of a line says what it is (F4 lists them all):', 10
        db      10
        db      '    .H1 A Heading', 10
        db      '    .BL An item in a list', 10
        db      '    .NL1 The first item of a numbered list, then .NL for the others', 10
        db      '    An ordinary paragraph needs no command.', 10
        db      10
        db      '.CODE starts a listing, .TABLE a table and .BOX a sidebar. Each one goes', 10
        db      'on until a line with .END on it.', 10
        db      10
        db      'Inside a paragraph:', 10
        db      10
        db      '    **bold**   *italic*   ***both***   `code`', 10
        db      '    {red:red text}   {blue:blue text}   {green:green text}', 10
        db      '    [^A footnote.]   [#an index entry; a smaller entry under it]', 10
        db      '    {anchor:NAME} a place, and {link:some text|NAME} a link to it', 10
        db      10
        db      'A \ before one of these characters makes it an ordinary one: \*', 10
        db      0
