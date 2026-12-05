; ===========================================================================
; SP-DOS - programs\files.asm
;
; FILES: a file manager with two panels, each showing a folder.
;
;   FILES [folder [folder]]
;
; The keys are in KeyTable, below, and what they do is in docs\FILES.SPW.
;
; Each panel keeps the folder's entries in one block of memory, in the order
; they came from the disk, and a list of their numbers in the order they're
; shown. Sorting moves only the numbers.
;
;   files\ops.asm       copying, moving and deleting
;   files\view.asm      the viewer
;   lib\screen.asm      drawing the screen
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
K_F2            = 0x0C
K_F3            = 0x0D
K_F4            = 0x0E
K_F5            = 0x0F
K_F6            = 0x10
K_F7            = 0x11
K_F8            = 0x12
K_F9            = 0x13
K_F10           = 0x14
K_ESC           = 0x17

C_PANEL         = 0x17                  ; light grey on blue
C_FOLDER        = 0x1F                  ; white on blue
C_TAGGED        = 0x1E                  ; yellow on blue
C_BAR           = 0x30                  ; black on cyan: where you are
C_BARTAG        = 0x3E                  ; yellow on cyan
C_TEXT          = 0x07
C_KEY           = 0x0F
C_ASK           = 0x0F
C_WRONG         = 0x4F                  ; white on red

PATH_SIZE       = 600                   ; (room for a path and a long name)

; An entry: what DOS_READDIR gives, and our flags.
E.Flags         = DIRENT_SIZE
E_SIZE          = DIRENT_SIZE + 8
E_TAG           = 1
E_UP            = 2                     ; the ".." at the top
E_VOLUME        = 4                     ; a volume; FI.Size is what's free

; A panel.
P.Path          = 0
P.Entries       = PATH_SIZE             ; the entries
P.Order         = PATH_SIZE + 8         ; their numbers, in order (4 bytes each)
P.Room          = PATH_SIZE + 16        ; how many there's room for
P.Count         = PATH_SIZE + 24
P.Cur           = PATH_SIZE + 32        ; the one the bar is on
P.Top           = PATH_SIZE + 40        ; the first one shown
P.Tagged        = PATH_SIZE + 48        ; how many are tagged...
P.TagBytes      = PATH_SIZE + 56        ; ...and their size
P.Free          = PATH_SIZE + 64        ; what's free on the volume, or -1
P_SIZE          = PATH_SIZE + 72

; ---------------------------------------------------------------------------
; main
; ---------------------------------------------------------------------------
main:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        dos     DOS_GETPREFIX, PREFIX_WORK, addr Panel1
        lea     rcx, [Panel1]
        call    path_trim
        mov     word [Panel2], '/'      ; the other panel: the volumes
        lea     rdi, [Panel1]
.word:
        mov     rcx, rsi                ; the folders named, if any
        lea     rdx, [Arg]
        call    arg_next
        jc      .words_done
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .folder
        cmp     al, '?'
        jne     .usage
        dos     DOS_PUTS, addr t_usage
        dos     DOS_PUTS, addr t_about
        xor     eax, eax
        jmp     .out
.usage:
        dos     DOS_EPUTS, addr t_usage
        mov     eax, 2
        jmp     .out
.folder:
        lea     rax, [Panel2 + P_SIZE]
        cmp     rdi, rax
        jae     .usage                  ; (more than two)
        dos     DOS_RESOLVE, addr Arg, rdi, 0
        jc      .bad_folder
        mov     rcx, rdi
        call    path_trim
        cmp     word [rdi], '/'
        je      .folder_ok
        dos     DOS_FILEINFO, rdi, addr Info
        jc      .bad_folder
        test    qword [Info + FI.Attr], FILE_DIRECTORY
        mov     eax, ERR_NOT_FOLDER
        jz      .bad_folder
.folder_ok:
        add     rdi, P_SIZE
        jmp     .word
.bad_folder:
        mov     ecx, eax
        lea     rdx, [Arg]
        call    show_error
        mov     eax, 2
        jmp     .out
.words_done:
        dos     DOS_ISCONSOLE, STDOUT
        test    eax, eax
        jnz     .screen
        dos     DOS_EPUTS, addr t_noscreen
        mov     eax, 2
        jmp     .out
.screen:
        call    scr_init
        mov     rax, [Cols]
        sub     rax, 2
        shr     rax, 1
        mov     [PanelWidth], rax       ; two panels and a line between them
        mov     rax, [Rows]
        sub     rax, 4
        mov     [PanelRows], rax
        lea     rax, [Panel1]
        mov     [Active], rax
        dos     DOS_CLEAR
        call    load_both

.key:
        call    draw_all
        call    scr_show
        call    cursor_home
        dos     DOS_GETKEY
        mov     qword [Msg], 0
        mov     rbx, [Active]           ; (RBX = the panel, for every key)
        movzx   edi, ax                 ; EDI = the character
        shr     eax, 16                 ; EAX = the scan code
        lea     rsi, [KeyTable]
.look:
        movzx   ecx, byte [rsi]         ; 0 a character, 1 a scan code
        cmp     ecx, 2
        je      .letter
        movzx   edx, byte [rsi + 1]
        test    ecx, ecx
        jnz     .scan
        test    eax, eax
        jnz     .next
        cmp     edx, edi
        je      .found
        jmp     .next
.scan:
        cmp     edx, eax
        je      .found
.next:
        add     rsi, 8
        jmp     .look
.found:
        mov     qword [TypedLen], 0
        movsxd  rax, dword [rsi + 4]
        lea     rcx, [KeyTable]
        add     rax, rcx
        call    rax
        cmp     byte [Quit], 0
        je      .key
        jmp     .leave
.letter:                                ; letters or digits: the next name
        test    eax, eax                ; that starts with them
        jnz     .key
        mov     ecx, edi
        call    jump_to
        jmp     .key

.leave:
        mov     rbx, [Active]           ; stay where we were
        dos     DOS_SETPREFIX, PREFIX_WORK, rbx
        dos     DOS_COLOR, C_TEXT
        dos     DOS_CLEAR
        xor     eax, eax
.out:
        give    rbx, rsi, rdi
        ret

macro key_entry kind, code, routine
{
        db      kind, code, 0, 0
        dd      routine - KeyTable
}
align 4
KeyTable:
        key_entry 1, K_UP, k_up
        key_entry 1, K_DOWN, k_down
        key_entry 1, K_PAGE_UP, k_page_up
        key_entry 1, K_PAGE_DOWN, k_page_down
        key_entry 1, K_HOME, k_home
        key_entry 1, K_END, k_end
        key_entry 1, K_LEFT, k_left
        key_entry 1, K_RIGHT, k_right
        key_entry 0, 9, k_switch        ; Tab
        key_entry 0, 13, k_open         ; Enter
        key_entry 0, 8, k_parent        ; Backspace
        key_entry 0, ' ', k_tag
        key_entry 1, K_INSERT, k_tag
        key_entry 0, '*', k_tag_other
        key_entry 0, '+', k_tag_match
        key_entry 0, '-', k_untag_match
        key_entry 1, K_F1, k_help
        key_entry 1, K_F2, k_command
        key_entry 1, K_F3, k_view
        key_entry 1, K_F4, k_edit
        key_entry 1, K_F5, k_copy
        key_entry 1, K_F6, k_move
        key_entry 1, K_F7, k_make
        key_entry 1, K_F8, k_delete
        key_entry 1, K_DELETE, k_delete
        key_entry 1, K_F9, k_rename
        key_entry 1, K_F10, k_quit
        key_entry 1, K_ESC, k_quit
        key_entry 0, 15, k_order        ; Ctrl-O
        key_entry 0, 18, k_again        ; Ctrl-R
        db      2

; ---------------------------------------------------------------------------
; Moving around. RBX = the panel.
; ---------------------------------------------------------------------------
k_up:
        cmp     qword [rbx + P.Cur], 0
        je      .out
        dec     qword [rbx + P.Cur]
.out:
        ret
k_down:
        mov     rax, [rbx + P.Cur]
        inc     rax
        cmp     rax, [rbx + P.Count]
        jae     .out
        mov     [rbx + P.Cur], rax
.out:
        ret
k_page_up:
        mov     rax, [rbx + P.Cur]
        sub     rax, [PanelRows]
        jnc     .go
        xor     eax, eax
.go:
        mov     [rbx + P.Cur], rax
        ret
k_page_down:
        mov     rax, [rbx + P.Cur]
        add     rax, [PanelRows]
        cmp     rax, [rbx + P.Count]
        jae     k_end
        mov     [rbx + P.Cur], rax
        ret
k_end:
        mov     rax, [rbx + P.Count]
        dec     rax
        jns     .go
        xor     eax, eax
.go:
        mov     [rbx + P.Cur], rax
        ret
k_home:
        mov     qword [rbx + P.Cur], 0
        ret
k_left:
        lea     rax, [Panel1]
        mov     [Active], rax
        ret
k_right:
        lea     rax, [Panel2]
        mov     [Active], rax
        ret
k_switch:
        call    other_panel
        mov     [Active], rax
        ret
k_quit:
        mov     byte [Quit], 1
        ret
k_again:                                ; Ctrl-R: look at the disks again
        sub     rsp, 40
        cmp     word [rbx], '/'
        jne     .load
        dos     DOS_RESCAN
.load:
        call    load_both
        add     rsp, 40
        ret
k_order:                                ; Ctrl-O: name, type, size, date
        sub     rsp, 40
        mov     eax, [SortBy]
        inc     eax
        and     eax, 3
        mov     [SortBy], eax
        lea     rdx, [t_by_name]
.find:
        test    eax, eax
        jz      .found
        add     rdx, t_by_type - t_by_name
        dec     eax
        jmp     .find
.found:
        mov     [Msg], rdx
        push    rdx
        sub     rsp, 8
        call    load_both
        add     rsp, 8
        pop     rdx
        mov     [Msg], rdx
        add     rsp, 40
        ret

; jump_to: ECX = a character. Go to the next name that starts with the letters
; typed since the last other key, so E X finds EXAMPLES. If there's none, the
; letter starts again by itself, so R R goes to the second name with an R.
jump_to:
        keep    rsi, rdi
        call    char_upper              ; (from CL)
        lea     rdx, [Typed]
        mov     rcx, [TypedLen]
        cmp     rcx, 60
        jae     .again
        mov     [rdx + rcx], al
        inc     rcx
        mov     [TypedLen], rcx
        mov     rsi, [rbx + P.Cur]      ; (the one it's on may still fit)
        cmp     rcx, 1
        ja      .search
.again:
        mov     [rdx], al
        mov     qword [TypedLen], 1
        mov     rsi, [rbx + P.Cur]
        inc     rsi
.search:
        mov     rdi, [rbx + P.Count]
.name:
        test    rdi, rdi
        jz      .none
        dec     rdi
        cmp     rsi, [rbx + P.Count]
        jb      .look
        xor     esi, esi
.look:
        mov     rcx, rbx
        mov     rdx, rsi
        call    entry_at
        lea     r8, [rax + FI.Name]
        lea     rdx, [Typed]
        xor     r9d, r9d
.letter:
        mov     cl, [r8 + r9]
        call    char_upper
        cmp     al, [rdx + r9]
        jne     .next
        inc     r9
        cmp     r9, [TypedLen]
        jb      .letter
        mov     [rbx + P.Cur], rsi
        jmp     .out
.next:
        inc     rsi
        jmp     .name
.none:
        cmp     qword [TypedLen], 1
        je      .out
        lea     rdx, [Typed]
        mov     rcx, [TypedLen]
        mov     al, [rdx + rcx - 1]
        jmp     .again
.out:
        give    rsi, rdi
        ret

; current: RAX = the entry the bar is on. Carry set if there's none.
current:
        sub     rsp, 40
        cmp     qword [rbx + P.Count], 0
        je      .none
        mov     rcx, rbx
        mov     rdx, [rbx + P.Cur]
        call    entry_at
        clc
        jmp     .out
.none:
        stc
.out:
        lea     rsp, [rsp + 40]
        ret

; entry_at: RCX = a panel, RDX = a place in its list. Returns RAX = the entry.
entry_at:
        mov     rax, [rcx + P.Order]
        mov     eax, [rax + rdx*4]
        imul    rax, rax, E_SIZE
        add     rax, [rcx + P.Entries]
        ret

; other_panel: RAX = the panel that isn't active.
other_panel:
        lea     rax, [Panel1]
        cmp     rax, [Active]
        jne     .out
        lea     rax, [Panel2]
.out:
        ret

; ---------------------------------------------------------------------------
; Going into folders, and opening files.
; ---------------------------------------------------------------------------
k_open:
        keep    rsi
        call    current
        jc      .out
        mov     rsi, rax
        test    qword [rsi + E.Flags], E_UP
        jnz     .up
        test    qword [rsi + FI.Attr], FILE_DIRECTORY
        jnz     .folder
        lea     rcx, [rsi + FI.Name]
        call    extension
        mov     rcx, rax
        lea     rdx, [x_spx]
        call    str_compare
        test    eax, eax
        jz      .program
        lea     rcx, [rsi + FI.Name]
        call    extension
        mov     rcx, rax
        lea     rdx, [x_bat]
        call    str_compare
        test    eax, eax
        jz      .batch
        lea     rcx, [rsi + FI.Name]
        call    extension
        mov     rcx, rax
        lea     rdx, [x_spp]
        call    str_compare
        test    eax, eax
        jz      .batch                  ; (COMMAND runs procedures, too)
        call    k_view
        jmp     .out
.up:
        call    k_parent
        jmp     .out
.folder:
        lea     rcx, [SrcPath]
        lea     rdx, [rbx + P.Path]
        lea     r8, [rsi + FI.Name]
        call    path_join
        jc      .out
        mov     rcx, rbx
        lea     rdx, [SrcPath]
        call    str_copy
        mov     qword [rbx + P.Cur], 0
        mov     qword [rbx + P.Top], 0
        mov     byte [WantName], 0
        mov     rcx, rbx
        call    load_panel
        jmp     .out
.program:
        lea     rcx, [SrcPath]
        lea     rdx, [rbx + P.Path]
        lea     r8, [rsi + FI.Name]
        call    path_join
        jc      .out
        lea     rcx, [SrcPath]
        xor     edx, edx
        mov     r8d, 1
        call    run
        jmp     .out
.batch:
        lea     rcx, [CmdLine]          ; COMMAND -C "name"
        lea     rdx, [t_dashc]
        call    str_copy
        lea     rcx, [CmdLine]
        add     rcx, rax
        lea     rdx, [rsi + FI.Name]
        call    add_quoted
        lea     rcx, [t_commandspx]
        lea     rdx, [CmdLine]
        mov     r8d, 1
        call    run
.out:
        give    rsi
        ret

k_parent:
        sub     rsp, 40
        cmp     word [rbx], '/'
        je      .out
        mov     rcx, rbx
        call    path_up                 ; (and the bar goes on the folder we
        mov     rcx, rbx                ; came from: WantName)
        call    load_panel
.out:
        add     rsp, 40
        ret

; path_up: RCX = a path. Takes off its last name, and puts that in WantName.
path_up:
        keep    rsi
        mov     rsi, rcx
        xor     edx, edx                ; RDX = the last /
        mov     rax, rcx
.next:
        mov     r8b, [rax]
        test    r8b, r8b
        jz      .ended
        cmp     r8b, '/'
        jne     .not
        mov     rdx, rax
.not:
        inc     rax
        jmp     .next
.ended:
        mov     rcx, rdx
        sub     rcx, rsi
        push    rcx
        push    rcx
        lea     rcx, [WantName]
        inc     rdx
        call    str_copy
        pop     rcx
        pop     rcx
        test    rcx, rcx
        jnz     .cut
        inc     rcx                     ; "/SYSTEM" becomes "/"
.cut:
        mov     byte [rsi + rcx], 0
        give    rsi
        ret

; path_trim: RCX = a path. Takes off a / at its end, unless it's only a /.
path_trim:
        keep    rsi
        mov     rsi, rcx
        call    str_len
        cmp     rax, 1
        jbe     .out
        cmp     byte [rsi + rax - 1], '/'
        jne     .out
        mov     byte [rsi + rax - 1], 0
.out:
        give    rsi
        ret

; extension: RCX = a name. Returns RAX = its last dot and what comes after it,
; or its end if it has none.
extension:
        xor     edx, edx
        mov     rax, rcx
.next:
        mov     r8b, [rax]
        test    r8b, r8b
        jz      .ended
        cmp     r8b, '.'
        jne     .not
        cmp     rax, rcx
        je      .not                    ; (a dot at the very start isn't one)
        mov     rdx, rax
.not:
        inc     rax
        jmp     .next
.ended:
        test    rdx, rdx
        cmovnz  rax, rdx
        ret

; add_quoted: RCX = where to, RDX = a string. Writes "string".
add_quoted:
        keep    rbx
        mov     byte [rcx], '"'
        lea     rbx, [rcx + 1]
        mov     rcx, rbx
        call    str_copy
        mov     word [rbx + rax], '"'
        give    rbx
        ret

; ---------------------------------------------------------------------------
; run: run a program in the panel's folder. RCX = its pathname, RDX = its
; command line (or 0), R8 = 1 to wait for a key when it ends.
; ---------------------------------------------------------------------------
run:
        keep    rsi, rdi, r12
        mov     rsi, rcx
        mov     rdi, rdx
        mov     r12, r8
        dos     DOS_COLOR, C_TEXT
        dos     DOS_CLEAR
        dos     DOS_SETPREFIX, PREFIX_WORK, rbx
        dos     DOS_EXEC, rsi, rdi
        jc      .error
        dos     DOS_COLOR, C_TEXT
        test    r12d, r12d
        jz      .back
        dos     DOS_PUTS, addr t_anykey
        dos     DOS_GETKEY
        jmp     .back
.error:
        dos     DOS_ERRMSG, rax
        mov     [Msg], rax
.back:
        dos     DOS_COLOR, C_TEXT
        dos     DOS_CLEAR
        call    scr_init                ; (MODE may have changed the screen)
        mov     rax, [Cols]
        sub     rax, 2
        shr     rax, 1
        mov     [PanelWidth], rax
        mov     rax, [Rows]
        sub     rax, 4
        mov     [PanelRows], rax
        call    load_both
        give    rsi, rdi, r12
        ret

k_command:                              ; F2
        sub     rsp, 40
        mov     byte [AskBuf], 0
        lea     rcx, [t_command]
        call    ask_line
        jc      .out
        cmp     byte [AskBuf], 0
        je      .out
        lea     rcx, [CmdLine]
        lea     rdx, [t_dashc]
        call    str_copy
        lea     rcx, [CmdLine]
        add     rcx, rax
        lea     rdx, [AskBuf]
        call    str_copy
        lea     rcx, [t_commandspx]
        lea     rdx, [CmdLine]
        mov     r8d, 1
        call    run
.out:
        add     rsp, 40
        ret

; on_file: for F3 and F4: the file the bar is on, in quotes in CmdLine and as
; a pathname in SrcPath. Carry set if it's not a file. Returns EAX = 0 if it's
; a manuscript (.SPW).
on_file:
        keep    rsi
        call    current
        jc      .out
        mov     rsi, rax
        test    qword [rsi + FI.Attr], FILE_DIRECTORY
        jnz     .not_file
        lea     rcx, [SrcPath]
        lea     rdx, [rbx + P.Path]
        lea     r8, [rsi + FI.Name]
        call    path_join
        jc      .out
        lea     rcx, [CmdLine]
        lea     rdx, [rsi + FI.Name]
        call    add_quoted
        lea     rcx, [rsi + FI.Name]
        call    extension
        mov     rcx, rax
        lea     rdx, [x_spw]
        call    str_compare
        clc
        jmp     .out
.not_file:
        lea     rax, [t_notfile]
        mov     [Msg], rax
        stc
.out:
        give    rsi
        ret

k_view:                                 ; F3
        sub     rsp, 40
        call    on_file
        jc      .out
        test    eax, eax
        jz      .manuscript
        lea     rcx, [SrcPath]
        call    view_file
        jmp     .out
.manuscript:
        lea     rcx, [AskBuf]
        lea     rdx, [CmdLine]
        call    str_copy
        lea     rcx, [CmdLine]
        lea     rdx, [t_dashv]
        call    str_copy
        lea     rcx, [CmdLine]
        add     rcx, rax
        lea     rdx, [AskBuf]
        call    str_copy
        lea     rcx, [t_spwrite]
        lea     rdx, [CmdLine]
        xor     r8d, r8d
        call    run
.out:
        add     rsp, 40
        ret

k_edit:                                 ; F4
        sub     rsp, 40
        call    on_file
        jc      .out
        lea     rcx, [t_edit]
        test    eax, eax
        jnz     .run
        lea     rcx, [t_spwrite]
.run:
        lea     rdx, [CmdLine]
        xor     r8d, r8d
        call    run
.out:
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; Tagging.
; ---------------------------------------------------------------------------
k_tag:                                  ; Space or Insert: this one, and on
        sub     rsp, 40
        call    current
        jc      .out
        call    toggle
        call    k_down
.out:
        add     rsp, 40
        ret

; toggle: RAX = an entry of panel RBX. Tags it, or takes its tag off. (Not
; "..", and not volumes.)
toggle:
        test    qword [rax + E.Flags], E_UP or E_VOLUME
        jnz     .out
        mov     rcx, [rax + FI.Size]
        test    qword [rax + FI.Attr], FILE_DIRECTORY
        jz      .file
        xor     ecx, ecx
.file:
        xor     qword [rax + E.Flags], E_TAG
        test    qword [rax + E.Flags], E_TAG
        jz      .off
        inc     qword [rbx + P.Tagged]
        add     [rbx + P.TagBytes], rcx
        ret
.off:
        dec     qword [rbx + P.Tagged]
        sub     [rbx + P.TagBytes], rcx
.out:
        ret

k_tag_other:                            ; *: the ones that weren't
        keep    rsi
        xor     esi, esi
.next:
        cmp     rsi, [rbx + P.Count]
        jae     .out
        mov     rcx, rbx
        mov     rdx, rsi
        call    entry_at
        test    qword [rax + FI.Attr], FILE_DIRECTORY
        jnz     .skip                   ; (files only)
        call    toggle
.skip:
        inc     rsi
        jmp     .next
.out:
        give    rsi
        ret

k_tag_match:                            ; +
        xor     eax, eax
        lea     rcx, [t_tag]
        jmp     tag_match
k_untag_match:                          ; -
        mov     eax, E_TAG
        lea     rcx, [t_untag]
; tag_match: toggle the files that fit a pattern and whose tag is EAX now.
tag_match:
        keep    rsi, rdi, r12
        mov     r12d, eax
        mov     dword [AskBuf], '*.*'
        call    ask_line
        jc      .out
        xor     esi, esi
.next:
        cmp     rsi, [rbx + P.Count]
        jae     .out
        mov     rcx, rbx
        mov     rdx, rsi
        call    entry_at
        mov     rdi, rax
        inc     rsi
        test    qword [rdi + FI.Attr], FILE_DIRECTORY
        jnz     .next
        mov     rax, [rdi + E.Flags]
        and     eax, E_TAG
        cmp     eax, r12d
        jne     .next
        cmp     dword [AskBuf], '*.*'   ; *.* is every file, also the ones
        je      .fits                   ; without a dot
        lea     rcx, [AskBuf]
        lea     rdx, [rdi + FI.Name]
        call    wild_match
        jc      .next
.fits:
        mov     rax, rdi
        call    toggle
        jmp     .next
.out:
        give    rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; Copy, move, make a folder, delete, rename.
; ---------------------------------------------------------------------------

; to_work_on: what F5, F6 and F8 are about. Puts it in What ("LETTER.TXT" or
; "3 items") and returns RAX = how many. Carry set if there's nothing.
to_work_on:
        keep    rsi
        cmp     word [rbx], '/'
        je      .volumes
        mov     rcx, [rbx + P.Tagged]
        test    rcx, rcx
        jnz     .many
        call    current
        jc      .out
        test    qword [rax + E.Flags], E_UP
        jnz     .nothing
        lea     rdx, [rax + FI.Name]
        lea     rcx, [What]
        call    str_copy
        mov     eax, 1
        clc
        jmp     .out
.many:
        mov     rsi, rcx
        lea     rdx, [What]
        mov     r8d, 1
        call    num_to_dec
        lea     rcx, [What]
        call    str_len
        lea     rcx, [What]
        add     rcx, rax
        lea     rdx, [t_items]
        call    str_copy
        mov     rax, rsi
        cmp     rax, 1
        jne     .counted
        lea     rcx, [What]
        call    str_len
        lea     rcx, [What]
        mov     byte [rcx + rax - 1], 0 ; "1 item"
        mov     eax, 1
.counted:
        clc
        jmp     .out
.volumes:
        lea     rax, [t_notvolume]
        mov     [Msg], rax
        jmp     .no
.nothing:
        lea     rax, [t_nothing]
        mov     [Msg], rax
.no:
        stc
.out:
        give    rsi
        ret

k_copy:
        lea     rcx, [t_copyto]
        lea     rdx, [copy_tree]
        jmp     copy_or_move
k_move:
        lea     rcx, [t_moveto]
        lea     rdx, [move_tree]
; copy_or_move: RCX = the question, RDX = the routine.
copy_or_move:
        keep    rsi, rdi, r12
        mov     rsi, rcx
        mov     [Operation], rdx
        call    to_work_on
        jc      .out
        mov     r12, rax                ; R12 = how many
        call    other_panel
        lea     rdx, [rax + P.Path]
        lea     rcx, [AskBuf]
        call    str_copy
        mov     rcx, rsi
        lea     rdx, [What]
        call    question
        lea     rcx, [AskText]
        call    ask_line
        jc      .out
        cmp     byte [AskBuf], 0
        je      .out
        dos     DOS_SETPREFIX, PREFIX_WORK, rbx
        dos     DOS_RESOLVE, addr AskBuf, addr ToPath, 0
        jc      .error
        lea     rcx, [ToPath]
        call    path_trim
        cmp     word [ToPath], '/'
        je      .need_volume
        mov     byte [IntoFolder], 1
        dos     DOS_FILEINFO, addr ToPath, addr Info
        jc      .new
        test    qword [Info + FI.Attr], FILE_DIRECTORY
        jnz     .go
        mov     byte [IntoFolder], 0    ; a file that's there
        cmp     r12, 1
        je      .go
        mov     eax, ERR_NOT_FOLDER
        jmp     .error
.new:
        mov     byte [IntoFolder], 0    ; a new name, for one item
        cmp     r12, 1
        je      .go
        lea     rcx, [t_makeit]         ; several: they need a folder
        lea     rdx, [ToPath]
        call    ask_about
        cmp     al, 'y'
        jne     .out
        dos     DOS_MKDIR, addr ToPath
        jc      .error
        mov     byte [IntoFolder], 1
.go:
        lea     rcx, [to_there]
        call    op_items
        call    op_end
        jmp     .out
.need_volume:
        lea     rax, [t_needvolume]
        mov     [Msg], rax
        jmp     .out
.error:
        dos     DOS_ERRMSG, rax
        mov     [Msg], rax
.out:
        give    rsi, rdi, r12
        ret

; to_there: for op_items: copy or move SrcPath (its name is RDX) to ToPath.
to_there:
        keep    rsi
        mov     rsi, rdx
        cmp     byte [IntoFolder], 0
        je      .named
        lea     rcx, [DstPath]
        lea     rdx, [ToPath]
        mov     r8, rsi
        call    path_join
        jnc     .inside
        mov     ecx, ERR_BAD_NAME
        mov     rdx, rsi
        call    problem
        jmp     .out
.named:
        lea     rcx, [DstPath]
        lea     rdx, [ToPath]
        call    str_copy
.inside:
        lea     rcx, [DstPath]          ; into itself? That would never end
        lea     rdx, [SrcPath]
        call    is_inside
        jnc     .itself
        call    qword [Operation]
        jmp     .out
.itself:
        inc     qword [Problems]
        mov     rcx, rsi
        lea     rdx, [t_itself]
        call    show_problem
        dos     DOS_GETKEY
        shr     eax, 16
        cmp     eax, K_ESC
        jne     .go_on
        stc
        jmp     .out
.go_on:
        clc
.out:
        give    rsi
        ret

; is_inside: carry clear if the path RCX is the path RDX or inside it.
is_inside:
        mov     r8, rcx
.next:
        mov     cl, [rdx]
        test    cl, cl
        jz      .end
        call    char_upper
        mov     r9b, al
        mov     cl, [r8]
        call    char_upper
        cmp     al, r9b
        jne     .no
        inc     rdx
        inc     r8
        jmp     .next
.end:
        mov     al, [r8]
        test    al, al
        jz      .yes
        cmp     al, '/'
        je      .yes
.no:
        stc
        ret
.yes:
        clc
        ret

; op_end: after copying, moving or deleting: say how it went, and show the
; folders as they are now.
op_end:
        sub     rsp, 40
        dos     DOS_FLUSH
        call    load_both
        mov     rcx, [Problems]
        test    rcx, rcx
        jz      .out
        lea     rdx, [AskText]
        mov     r8d, 1
        call    num_to_dec
        lea     rcx, [AskText]
        call    str_len
        lea     rcx, [AskText]
        add     rcx, rax
        lea     rdx, [t_problems]
        cmp     qword [Problems], 1
        jne     .add
        lea     rdx, [t_problem]
.add:
        call    str_copy
        lea     rax, [AskText]
        mov     [Msg], rax
.out:
        add     rsp, 40
        ret

k_make:                                 ; F7
        sub     rsp, 40
        cmp     word [rbx], '/'
        je      .volumes
        mov     byte [AskBuf], 0
        lea     rcx, [t_make]
        call    ask_line
        jc      .out
        cmp     byte [AskBuf], 0
        je      .out
        dos     DOS_SETPREFIX, PREFIX_WORK, rbx
        dos     DOS_MKDIR, addr AskBuf
        jc      .error
        lea     rcx, [WantName]         ; the bar goes on the new folder
        lea     rdx, [AskBuf]
        call    str_copy
        mov     rcx, rbx
        call    load_panel
        call    other_panel
        mov     byte [WantName], 0
        mov     rcx, rax
        call    load_panel
        jmp     .out
.volumes:
        lea     rax, [t_notvolume]
        mov     [Msg], rax
        jmp     .out
.error:
        dos     DOS_ERRMSG, rax
        mov     [Msg], rax
.out:
        add     rsp, 40
        ret

k_delete:                               ; F8
        keep    rsi
        call    to_work_on
        jc      .out
        call    any_folder              ; say so if folders go too
        lea     rcx, [t_delete]
        jc      .ask
        lea     rcx, [t_deletedir]
.ask:
        lea     rdx, [What]
        call    ask_about
        cmp     al, 'y'
        jne     .out
        lea     rcx, [delete_tree]
        call    op_items
        call    op_end
.out:
        give    rsi
        ret

; any_folder: carry clear if there's a folder in what to_work_on found.
any_folder:
        keep    rsi
        cmp     qword [rbx + P.Tagged], 0
        jne     .tagged
        call    current
        test    qword [rax + FI.Attr], FILE_DIRECTORY
        jnz     .yes
        jmp     .no
.tagged:
        xor     esi, esi
.next:
        cmp     rsi, [rbx + P.Count]
        jae     .no
        mov     rcx, rbx
        mov     rdx, rsi
        call    entry_at
        inc     rsi
        test    qword [rax + E.Flags], E_TAG
        jz      .next
        test    qword [rax + FI.Attr], FILE_DIRECTORY
        jz      .next
.yes:
        clc
        jmp     .out
.no:
        stc
.out:
        give    rsi
        ret

k_rename:                               ; F9
        keep    rsi
        call    current
        jc      .out
        mov     rsi, rax
        test    qword [rsi + E.Flags], E_UP
        jnz     .out
        lea     rcx, [AskBuf]
        lea     rdx, [rsi + FI.Name]
        call    str_copy
        lea     rcx, [t_rename]
        lea     rdx, [rsi + FI.Name]
        call    question
        lea     rcx, [AskText]
        call    ask_line
        jc      .out
        cmp     byte [AskBuf], 0
        je      .out
        lea     rcx, [SrcPath]
        lea     rdx, [rbx + P.Path]
        lea     r8, [rsi + FI.Name]
        call    path_join
        jc      .out
        lea     rdx, [AskBuf]
        test    qword [rsi + E.Flags], E_VOLUME
        jz      .rename
        mov     byte [DstPath], '/'     ; a volume's new name starts with /
        lea     rcx, [DstPath + 1]
        call    str_copy
        lea     rdx, [DstPath]
.rename:
        dos     DOS_RENAME, addr SrcPath, rdx
        jc      .error
        lea     rcx, [WantName]
        lea     rdx, [AskBuf]
        call    str_copy
        mov     rcx, rbx
        call    load_panel
        call    other_panel
        mov     byte [WantName], 0
        mov     rcx, rax
        call    load_panel
        jmp     .out
.error:
        dos     DOS_ERRMSG, rax
        mov     [Msg], rax
.out:
        give    rsi
        ret

; ---------------------------------------------------------------------------
; Reading a folder.
; ---------------------------------------------------------------------------

; load_both: both panels again, with the bars where they were.
load_both:
        keep    rsi
        lea     rsi, [Panel1]
        call    .one
        lea     rsi, [Panel2]
        call    .one
        mov     byte [WantName], 0
        give    rsi
        ret
.one:
        sub     rsp, 40
        mov     byte [WantName], 0
        cmp     qword [rsi + P.Count], 0
        je      .load
        mov     rcx, rsi
        mov     rdx, [rsi + P.Cur]
        call    entry_at
        lea     rdx, [rax + FI.Name]
        lea     rcx, [WantName]
        call    str_copy
.load:
        mov     rcx, rsi
        call    load_panel
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; load_panel: RCX = a panel. Reads its folder again and sorts it. The bar goes
; on WantName if it's there, and stays about where it was if not. If the
; folder can't be read (its disk may be gone), the one above it is shown.
; ---------------------------------------------------------------------------
load_panel:
        keep    rbx, rsi, rdi
        mov     rbx, rcx
.again:
        mov     qword [rbx + P.Count], 0
        mov     qword [rbx + P.Tagged], 0
        mov     qword [rbx + P.TagBytes], 0
        mov     qword [rbx + P.Free], -1
        cmp     word [rbx], '/'
        je      .volumes
        lea     rdi, [DirEnt]           ; the ".." at the top
        mov     ecx, E_SIZE
        xor     eax, eax
        rep     stosb
        mov     word [DirEnt + FI.Name], '..'
        mov     qword [DirEnt + FI.Attr], FILE_DIRECTORY
        mov     edx, E_UP
        call    add_entry
        dos     DOS_OPENDIR, rbx
        jc      .gone
        mov     rsi, rax
.next:
        dos     DOS_READDIR, rsi, addr DirEnt
        jc      .read
        xor     edx, edx
        call    add_entry
        jnc     .next
.read:
        dos     DOS_CLOSE, rsi
        call    volume_free
        mov     [rbx + P.Free], rax
        jmp     .sort
.gone:
        dos     DOS_ERRMSG, rax
        mov     [Msg], rax
        mov     rcx, rbx
        call    path_up
        jmp     .again

.volumes:
        xor     esi, esi
.volume:
        dos     DOS_VOLUME, rsi
        jc      .sort
        lea     rcx, [DirEnt + FI.Name]
        mov     rdx, rax
        call    str_copy
        dos     DOS_VOLSPACE, rsi
        jnc     .space
        xor     edx, edx
.space:
        mov     qword [DirEnt + FI.Size], rdx
        mov     qword [DirEnt + FI.Attr], FILE_DIRECTORY
        mov     qword [DirEnt + FI.CDate], 0
        mov     qword [DirEnt + FI.MDate], 0
        mov     edx, E_VOLUME
        call    add_entry
        inc     rsi
        jmp     .volume

.sort:
        call    sort_panel
        cmp     byte [WantName], 0
        je      .place
        xor     esi, esi
.want:
        cmp     rsi, [rbx + P.Count]
        jae     .place
        mov     rcx, rbx
        mov     rdx, rsi
        call    entry_at
        lea     rcx, [rax + FI.Name]
        lea     rdx, [WantName]
        call    str_compare
        test    eax, eax
        jz      .wanted
        inc     rsi
        jmp     .want
.wanted:
        mov     [rbx + P.Cur], rsi
.place:
        mov     rax, [rbx + P.Count]
        test    rax, rax
        jz      .first
        dec     rax
        cmp     [rbx + P.Cur], rax
        jbe     .out
        mov     [rbx + P.Cur], rax
        jmp     .out
.first:
        mov     qword [rbx + P.Cur], 0
.out:
        give    rbx, rsi, rdi
        ret

; add_entry: add DirEnt to panel RBX, with the flags RDX. Carry set if there's
; no memory for it.
add_entry:
        keep    rsi, rdi, r12
        mov     r12, rdx
        mov     rax, [rbx + P.Count]
        cmp     rax, [rbx + P.Room]
        jb      .room
        mov     rsi, [rbx + P.Room]     ; twice as much room
        add     rsi, rsi
        jnz     .more
        mov     esi, 128
.more:
        imul    rdi, rsi, E_SIZE
        mov     rcx, [rbx + P.Entries]
        call    .bigger
        jc      .out
        mov     [rbx + P.Entries], rax
        lea     rdi, [rsi * 4]
        mov     rcx, [rbx + P.Order]
        call    .bigger
        jc      .out
        mov     [rbx + P.Order], rax
        mov     [rbx + P.Room], rsi
.room:
        mov     rcx, [rbx + P.Count]
        mov     rdx, [rbx + P.Order]
        mov     [rdx + rcx*4], ecx
        imul    rdi, rcx, E_SIZE
        add     rdi, [rbx + P.Entries]
        mov     qword [DirEnt + E.Flags], r12
        lea     rsi, [DirEnt]
        mov     ecx, E_SIZE
        rep     movsb
        inc     qword [rbx + P.Count]
        clc
.out:
        give    rsi, rdi, r12
        ret
.bigger:                                ; RCX = a block or 0, RDI = its size
        sub     rsp, 40
        test    rcx, rcx
        jz      .first
        dos     DOS_RESIZE, rcx, rdi
        jmp     .sized
.first:
        dos     DOS_ALLOC, rdi
.sized:
        lea     rsp, [rsp + 40]
        ret

; volume_free: RAX = the bytes free on panel RBX's volume, or -1.
volume_free:
        keep    rsi
        xor     esi, esi
.next:
        dos     DOS_VOLUME, rsi
        jc      .none
        lea     rcx, [rbx + 1]
        mov     rdx, rax
        call    same_volume
        jnc     .found
        inc     rsi
        jmp     .next
.found:
        dos     DOS_VOLSPACE, rsi
        jc      .none
        mov     rax, rdx
        jmp     .out
.none:
        mov     rax, -1
.out:
        give    rsi
        ret

; ---------------------------------------------------------------------------
; sort_panel: put panel RBX's list in order. A Shell sort: first numbers that
; are far apart in the list are compared and swapped, then ones closer and
; closer together, so that nothing has to travel far one step at a time.
; ---------------------------------------------------------------------------
sort_panel:
        keep    rsi, rdi, r12, r13, r14
        mov     r12, [rbx + P.Count]    ; R12 = how far apart
.gap:
        shr     r12, 1
        jz      .out
        mov     rsi, r12                ; RSI = the one to put in its place
.each:
        cmp     rsi, [rbx + P.Count]
        jae     .gap
        mov     r13, [rbx + P.Order]
        mov     r14d, [r13 + rsi*4]     ; R14 = its number
        mov     rdi, rsi                ; RDI = where it might go
.back:
        cmp     rdi, r12
        jb      .here
        mov     rax, rdi
        sub     rax, r12
        mov     ecx, r14d               ; does it come before the one there?
        mov     edx, [r13 + rax*4]
        call    in_order
        jns     .here
        mov     rax, rdi
        sub     rax, r12
        mov     ecx, [r13 + rax*4]
        mov     [r13 + rdi*4], ecx
        mov     rdi, rax
        jmp     .back
.here:
        mov     [r13 + rdi*4], r14d
        inc     rsi
        jmp     .each
.out:
        give    rsi, rdi, r12, r13, r14
        ret

; in_order: ECX, EDX = the numbers of two entries of panel RBX. The sign flag
; is set if the first comes before the second. "..", then folders, then files.
in_order:
        keep    rsi, rdi, r12
        imul    rsi, rcx, E_SIZE
        add     rsi, [rbx + P.Entries]
        imul    rdi, rdx, E_SIZE
        add     rdi, [rbx + P.Entries]
        mov     eax, [rdi + E.Flags]
        and     eax, E_UP
        mov     ecx, [rsi + E.Flags]
        and     ecx, E_UP
        sub     eax, ecx
        jnz     .out
        mov     eax, dword [rdi + FI.Attr]
        and     eax, FILE_DIRECTORY
        mov     ecx, dword [rsi + FI.Attr]
        and     ecx, FILE_DIRECTORY
        sub     eax, ecx
        jnz     .out
        cmp     dword [SortBy], 1
        jb      .name
        je      .type
        test    qword [rsi + FI.Attr], FILE_DIRECTORY
        jnz     .folder
        cmp     dword [SortBy], 2
        je      .size
.date:                                  ; the newest first
        mov     eax, dword [rdi + FI.MDate]
        sub     eax, dword [rsi + FI.MDate]
        jnz     .out
        mov     eax, dword [rdi + FI.MTime]
        sub     eax, dword [rsi + FI.MTime]
        jnz     .out
        jmp     .name
.folder:
        cmp     dword [SortBy], 3
        je      .date
        jmp     .name
.size:                                  ; the biggest first
        mov     rax, [rdi + FI.Size]
        cmp     rax, [rsi + FI.Size]
        je      .name
        sbb     eax, eax                ; -1 if the second is smaller
        or      eax, 1
        jmp     .out
.type:
        lea     rcx, [rsi + FI.Name]
        call    extension
        mov     r12, rax
        lea     rcx, [rdi + FI.Name]
        call    extension
        mov     rcx, r12
        mov     rdx, rax
        call    str_compare
        test    eax, eax
        jnz     .out
.name:
        lea     rcx, [rsi + FI.Name]
        lea     rdx, [rdi + FI.Name]
        call    str_compare
.out:
        give    rsi, rdi, r12
        test    eax, eax
        ret

; ---------------------------------------------------------------------------
; Drawing.
; ---------------------------------------------------------------------------
draw_all:
        keep    rsi, rdi
        mov     ecx, C_TEXT
        call    scr_clear
        lea     rcx, [Panel1]
        xor     edx, edx
        call    draw_panel
        lea     rcx, [Panel2]
        mov     rdx, [PanelWidth]
        inc     rdx
        call    draw_panel
        xor     edi, edi                ; the line between them
.line:
        mov     rcx, [PanelWidth]
        mov     rdx, rdi
        mov     r8d, '|' + C_PANEL * 256
        call    scr_put
        inc     rdi
        mov     rax, [PanelRows]
        add     rax, 2
        cmp     rdi, rax
        jb      .line
        call    draw_info
        call    draw_keys
        give    rsi, rdi
        ret

; draw_panel: RCX = a panel, RDX = its first column.
draw_panel:
        keep    rbx, rsi, rdi, r12, r13
        mov     rbx, rcx
        mov     r12, rdx                ; R12 = the first column

        ; --- The path. If it's too long, its end is shown. ----------------
        mov     edi, C_PANEL
        cmp     rbx, [Active]
        jne     .head_color
        mov     edi, C_BAR
.head_color:
        mov     rcx, rbx
        call    str_len
        mov     rsi, rbx
        mov     rcx, [PanelWidth]
        sub     rcx, 2
        sub     rax, rcx
        jle     .path_fits
        add     rsi, rax
.path_fits:
        mov     rcx, r12
        xor     edx, edx
        mov     r8d, edi
        shl     r8d, 8
        or      r8d, ' '
        mov     r10d, 1
        call    scr_fill
        mov     r8, rsi
        mov     r9d, edi
        mov     r10, [PanelWidth]
        dec     r10
        xor     edx, edx
        call    scr_field

        ; --- Keep the bar in sight ----------------------------------------
        mov     rax, [rbx + P.Cur]
        cmp     rax, [rbx + P.Top]
        jae     .not_above
        mov     [rbx + P.Top], rax
.not_above:
        mov     rcx, [PanelRows]
        dec     rcx
        sub     rax, rcx
        jle     .not_below
        cmp     rax, [rbx + P.Top]
        jle     .not_below
        mov     [rbx + P.Top], rax
.not_below:

        ; --- The entries --------------------------------------------------
        xor     edi, edi                ; RDI = the row
.row:
        cmp     rdi, [PanelRows]
        jae     .rows_done
        mov     rsi, [rbx + P.Top]
        add     rsi, rdi
        cmp     rsi, [rbx + P.Count]
        jae     .empty
        mov     rcx, rbx
        mov     rdx, rsi
        call    entry_at
        mov     rcx, rax
        xor     r8d, r8d                ; R8 = 1: the bar is on it
        cmp     rbx, [Active]
        jne     .entry
        cmp     rsi, [rbx + P.Cur]
        sete    r8b
.entry:
        mov     rdx, r12
        lea     r9, [rdi + 1]
        call    draw_entry
        jmp     .row_next
.empty:
        mov     rcx, r12
        lea     rdx, [rdi + 1]
        mov     r8d, ' ' + C_PANEL * 256
        mov     r10, [PanelWidth]
        call    scr_fill
.row_next:
        inc     rdi
        jmp     .row
.rows_done:

        ; --- What's tagged, or how many there are, and what's free --------
        mov     rcx, r12
        mov     rdx, [PanelRows]
        inc     rdx
        mov     r8d, ' ' + C_PANEL * 256
        mov     r10, [PanelWidth]
        call    scr_fill
        lea     r13, [r12 + 1]          ; R13 = the column
        mov     rcx, [rbx + P.Tagged]
        test    rcx, rcx
        jnz     .tagged
        mov     rcx, [rbx + P.Count]
        cmp     word [rbx], '/'
        je      .items
        dec     rcx                     ; (".." doesn't count)
.items:
        mov     rsi, rcx
        call    .number
        lea     r8, [t_items]
        cmp     rsi, 1
        jne     .say_items
        lea     r8, [t_item]
.say_items:
        call    .string
        jmp     .free
.tagged:
        call    .number
        lea     r8, [t_tagged]
        call    .string
        mov     rcx, [rbx + P.TagBytes]
        call    .number
        lea     r8, [t_bytes]
        call    .string
        jmp     .done
.free:
        mov     rcx, [rbx + P.Free]
        cmp     rcx, -1
        je      .done
        lea     r8, [t_comma]
        call    .string
        mov     rcx, [rbx + P.Free]
        shr     rcx, 20
        call    .number
        lea     r8, [t_mbfree]
        call    .string
.done:
        give    rbx, rsi, rdi, r12, r13
        ret
.number:
        sub     rsp, 40
        lea     rdx, [NumBuf]
        mov     r8d, 1
        call    num_to_dec
        add     rsp, 40
        lea     r8, [NumBuf]
.string:
        mov     rcx, r13
        mov     rdx, [PanelRows]
        inc     rdx
        mov     r9d, C_PANEL
        mov     r10, r12
        add     r10, [PanelWidth]
        sub     r10, r13
        call    scr_text
        mov     r13, rcx
        ret

; draw_entry: RCX = an entry, RDX = its column, R8 = 1 if the bar is on it, R9
; = its row. A mark if it's tagged, its name, its size, and the date if there's
; room.
SIZE_WIDTH      = 11
DATE_WIDTH      = 17
draw_entry:
        keep    rbx, rsi, rdi, r12, r13
        mov     rsi, rcx
        mov     rdi, rdx                ; RDI = the column
        mov     r12, r9                 ; R12 = the row
        mov     ebx, C_PANEL            ; RBX = the color
        test    qword [rsi + FI.Attr], FILE_DIRECTORY
        jz      .file
        mov     ebx, C_FOLDER
.file:
        mov     eax, C_TAGGED
        mov     ecx, C_BARTAG
        test    qword [rsi + E.Flags], E_TAG
        jnz     .tagged
        mov     eax, ebx
        mov     ecx, C_BAR
.tagged:
        mov     ebx, eax
        test    r8d, r8d
        cmovnz  ebx, ecx

        mov     rcx, rdi                ; the mark
        mov     rdx, r12
        mov     r8d, ' '
        test    qword [rsi + E.Flags], E_TAG
        jz      .mark
        mov     r8d, '*'
.mark:
        mov     eax, ebx
        shl     eax, 8
        or      r8d, eax
        call    scr_put

        ; --- The name, with / after a folder's ----------------------------
        mov     r13, [PanelWidth]       ; R13 = how wide names can be
        sub     r13, SIZE_WIDTH + 3
        cmp     r13, 45
        jb      .no_date
        sub     r13, DATE_WIDTH
.no_date:
        lea     rcx, [NameBuf]
        lea     rdx, [rsi + FI.Name]
        call    str_copy
        test    qword [rsi + E.Flags], E_UP
        jnz     .named
        test    qword [rsi + FI.Attr], FILE_DIRECTORY
        jz      .named
        lea     rcx, [NameBuf]
        mov     word [rcx + rax], '/'
        inc     rax
.named:
        cmp     rax, r13
        jbe     .fits
        lea     rcx, [NameBuf]          ; too long: its start and "..."
        mov     dword [rcx + r13 - 3], '...'
.fits:
        lea     rcx, [rdi + 1]
        mov     rdx, r12
        lea     r8, [NameBuf]
        mov     r9d, ebx
        mov     r10, r13
        call    scr_field

        ; --- The size, at the right of its column -------------------------
        lea     rcx, [t_up]
        test    qword [rsi + E.Flags], E_UP
        jnz     .words
        test    qword [rsi + E.Flags], E_VOLUME
        jnz     .megabytes
        lea     rcx, [t_folder]
        test    qword [rsi + FI.Attr], FILE_DIRECTORY
        jnz     .words
        mov     rcx, [rsi + FI.Size]
        lea     rdx, [NumBuf]
        mov     r8d, 1
        call    num_to_dec
        lea     rcx, [NumBuf]
        call    str_len
        cmp     rax, SIZE_WIDTH
        jbe     .number
.megabytes:
        mov     rcx, [rsi + FI.Size]
        shr     rcx, 20
        lea     rdx, [NumBuf]
        mov     r8d, 1
        call    num_to_dec
        lea     rcx, [NumBuf]
        call    str_len
        lea     rcx, [NumBuf]
        add     rcx, rax
        lea     rdx, [t_mb]
        call    str_copy
.number:
        lea     rcx, [NumBuf]
.words:
        push    rcx
        push    rcx
        sub     rsp, 32
        call    str_len
        add     rsp, 32
        pop     r8
        pop     r8
        mov     r10d, SIZE_WIDTH + 1    ; spaces before it
        sub     r10, rax
        push    rax
        push    r8
        lea     rcx, [rdi + r13 + 1]
        mov     rdx, r12
        mov     r8d, ebx
        shl     r8d, 8
        or      r8d, ' '
        call    scr_fill
        pop     r8
        pop     r10
        mov     r9d, ebx
        call    scr_text
        mov     r13, rcx                ; R13 = the column after it

        ; --- What's left is the date, or spaces ---------------------------
        mov     byte [NumBuf], 0
        mov     rax, rdi
        add     rax, [PanelWidth]
        sub     rax, r13
        cmp     rax, DATE_WIDTH
        jb      .rest
        test    qword [rsi + E.Flags], E_UP or E_VOLUME
        jnz     .rest
        mov     rcx, rsi
        lea     rdx, [NumBuf + 1]
        mov     byte [NumBuf], ' '
        call    date_text
.rest:
        mov     rcx, r13
        mov     rdx, r12
        lea     r8, [NumBuf]
        mov     r9d, ebx
        mov     r10, rdi
        add     r10, [PanelWidth]
        sub     r10, r13
        call    scr_field
        give    rbx, rsi, rdi, r12, r13
        ret

; date_text: RCX = an entry, RDX = a buffer. Writes when it was last changed,
; "2026-11-26 23:06", 16 characters and a 0.
date_text:
        keep    rsi, rdi
        mov     rsi, rcx
        mov     rdi, rdx
        mov     eax, dword [rsi + FI.MDate]
        shr     eax, 16
        xor     edx, edx
        mov     ecx, 100
        div     ecx
        push    rdx
        call    .two
        pop     rax
        call    .two
        mov     al, '-'
        stosb
        movzx   eax, byte [rsi + FI.MDate + 1]
        call    .two
        mov     al, '-'
        stosb
        movzx   eax, byte [rsi + FI.MDate]
        call    .two
        mov     al, ' '
        stosb
        movzx   eax, byte [rsi + FI.MTime + 2]
        call    .two
        mov     al, ':'
        stosb
        movzx   eax, byte [rsi + FI.MTime + 1]
        call    .two
        mov     byte [rdi], 0
        give    rsi, rdi
        ret
.two:                                   ; EAX = 0 to 99, as two digits
        xor     edx, edx
        mov     ecx, 10
        div     ecx
        add     al, '0'
        mov     ah, dl
        add     ah, '0'
        stosw
        ret

; draw_info: the row below the panels: a message, or all about the entry the
; bar is on.
draw_info:
        keep    rbx, rsi, rdi
        mov     rbx, [Active]
        mov     rdi, [Rows]
        sub     rdi, 2                  ; RDI = the row
        mov     r8, [Msg]
        test    r8, r8
        jz      .entry
        mov     r9d, C_WRONG
        lea     rax, [t_by_name]        ; (only the sort orders aren't
        cmp     r8, rax                 ; problems)
        jb      .show
        lea     rax, [t_by_end]
        cmp     r8, rax
        jae     .show
        mov     r9d, C_ASK
        jmp     .show
.entry:
        call    current
        jc      .out
        mov     rsi, rax
        test    qword [rsi + E.Flags], E_UP
        jnz     .out
        lea     rcx, [InfoBuf]
        lea     rdx, [rsi + FI.Name]
        call    str_copy
        test    qword [rsi + E.Flags], E_VOLUME
        jnz     .ready
        lea     rcx, [InfoBuf]
        add     rcx, rax
        test    qword [rsi + FI.Attr], FILE_DIRECTORY
        jnz     .date
        mov     word [rcx], '  '
        lea     rdx, [rcx + 2]
        mov     rcx, [rsi + FI.Size]
        mov     r8d, 1
        call    num_to_dec
        lea     rcx, [InfoBuf]
        call    str_len
        lea     rcx, [InfoBuf]
        add     rcx, rax
        lea     rdx, [t_bytes]
        call    str_copy
        lea     rcx, [InfoBuf]
        call    str_len
        lea     rcx, [InfoBuf]
        add     rcx, rax
.date:
        mov     word [rcx], '  '
        lea     rdx, [rcx + 2]
        mov     rcx, rsi
        call    date_text
        test    qword [rsi + FI.Attr], FILE_READ_ONLY
        jz      .ready
        lea     rcx, [InfoBuf]
        call    str_len
        lea     rcx, [InfoBuf]
        add     rcx, rax
        lea     rdx, [t_locked]
        call    str_copy
.ready:
        lea     r8, [InfoBuf]
        mov     r9d, C_TEXT
.show:
        mov     ecx, 1
        mov     rdx, rdi
        mov     r10, [Cols]
        call    scr_text
.out:
        give    rbx, rsi, rdi
        ret

; draw_keys: the bottom row: 1 Help, 2 Command...
draw_keys:
        keep    rbx, rsi, rdi
        lea     rsi, [t_keybar]
        xor     edi, edi                ; RDI = the column
.next:
        cmp     byte [rsi], 0
        je      .out
        mov     rcx, rdi                ; the number, up to a space...
        mov     ebx, C_KEY
.char:
        movzx   r8d, byte [rsi]
        inc     rsi
        cmp     r8d, ' '
        jne     .not_space
        mov     ebx, C_BAR              ; ...then the word...
        jmp     .char
.not_space:
        cmp     r8d, '|'
        je      .gap
        mov     eax, ebx
        shl     eax, 8
        or      r8d, eax
        mov     rcx, rdi
        mov     rdx, [Rows]
        dec     rdx
        call    scr_put
        inc     rdi
        jmp     .char
.gap:
        inc     rdi                     ; ...and a space between them
        jmp     .next
.out:
        give    rbx, rsi, rdi
        ret

; cursor_home: the blinking cursor goes to the start of the bar.
cursor_home:
        sub     rsp, 40
        mov     rax, [Active]
        mov     rdx, [rax + P.Cur]
        sub     rdx, [rax + P.Top]
        inc     rdx
        lea     rcx, [Panel2]
        xor     r8d, r8d
        cmp     rax, rcx
        jne     .go
        mov     r8, [PanelWidth]
        inc     r8
.go:
        dos     DOS_GOTO, r8, rdx
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; Asking, in the row below the panels.
; ---------------------------------------------------------------------------

; ask_row: draw that row: RCX = a string, RDX = a color. Returns RCX = the
; column after it.
ask_row:
        keep    rsi, rdi
        mov     rsi, rcx
        mov     rdi, rdx
        xor     ecx, ecx
        mov     rdx, [Rows]
        sub     rdx, 2
        mov     r8d, edi
        shl     r8d, 8
        or      r8d, ' '
        mov     r10, [Cols]
        call    scr_fill
        mov     ecx, 1
        mov     rdx, [Rows]
        sub     rdx, 2
        mov     r8, rsi
        mov     r9, rdi
        mov     r10, [Cols]
        call    scr_text
        give    rsi, rdi
        ret

; question: RCX = a string with a ~ in it, RDX = what goes there (only its end,
; if it's long). Makes AskText.
question:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        mov     rbx, rdx
        mov     rcx, rdx
        call    str_len
        mov     rcx, [Cols]
        shr     rcx, 1
        sub     rax, rcx
        jle     .short
        add     rbx, rax
.short:
        lea     rdi, [AskText]
.next:
        lodsb
        cmp     al, '~'
        je      .name
        stosb
        test    al, al
        jnz     .next
        give    rbx, rsi, rdi
        ret
.name:
        mov     al, [rbx]
        test    al, al
        jz      .next
        stosb
        inc     rbx
        jmp     .name

; ask_about: RCX, RDX = as for question. Shows it, and returns AL = the key, as
; a small letter (or 0 for Esc and the like).
ask_about:
        sub     rsp, 40
        call    question
        lea     rcx, [AskText]
        mov     edx, C_WRONG
        call    ask_row
        call    scr_show
        dos     DOS_GETKEY
        mov     ecx, eax
        shr     ecx, 16
        jnz     .none
        cmp     al, 'A'
        jb      .out
        cmp     al, 'Z'
        ja      .out
        or      al, 0x20
        jmp     .out
.none:
        xor     eax, eax
.out:
        add     rsp, 40
        ret

; show_problem: RCX = a name, RDX = what's wrong with it.
show_problem:
        keep    rbx, rsi
        mov     rbx, rdx
        mov     rdx, rcx
        lea     rcx, [t_wrong]
        call    question
        lea     rcx, [AskText]
        call    str_len
        lea     rcx, [AskText]
        add     rcx, rax
        mov     rdx, rbx
        call    str_copy
        lea     rcx, [AskText]
        call    str_len
        lea     rcx, [AskText]
        add     rcx, rax
        lea     rdx, [t_goon]
        call    str_copy
        lea     rcx, [AskText]
        mov     edx, C_WRONG
        call    ask_row
        call    scr_show
        give    rbx, rsi
        ret

; working: RCX = "Copying ~", RDX = a name: what's being done.
working:
        sub     rsp, 40
        call    question
        lea     rcx, [AskText]
        mov     edx, C_ASK
        call    ask_row
        call    scr_show
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; ask_line: RCX = a question. The user changes what's in AskBuf. The first key
; replaces it, if it's a character; the arrows, Home and End keep it. Carry
; set for Esc.
; ---------------------------------------------------------------------------
ask_line:
        keep    rbx, rsi, rdi, r12, r13, r14
        mov     r12, rcx
        lea     rsi, [AskBuf]           ; RSI = the text
        mov     rcx, rsi
        call    str_len
        mov     rdi, rax                ; RDI = its length
        mov     rbx, rax                ; RBX = the cursor
        mov     r14d, 1                 ; R14 = 1: nothing typed yet
.show:
        mov     rcx, r12
        mov     edx, C_ASK
        call    ask_row
        mov     r13, rcx                ; R13 = where the text starts
        mov     rax, [Cols]             ; the part that fits, with the cursor
        sub     rax, r13
        sub     rax, 2
        mov     r8, rsi
        mov     rdx, rbx
        sub     rdx, rax
        jle     .from_start
        add     r8, rdx
.from_start:
        push    r8
        push    r8
        mov     rcx, r13
        mov     rdx, [Rows]
        sub     rdx, 2
        mov     r9d, C_BAR
        mov     r10, [Cols]
        call    scr_field
        call    scr_show
        pop     r8
        pop     r8
        lea     rcx, [rsi + rbx]
        sub     rcx, r8
        add     rcx, r13
        mov     rdx, [Rows]
        sub     rdx, 2
        dos     DOS_GOTO, rcx, rdx
        dos     DOS_GETKEY
        mov     ecx, eax
        shr     ecx, 16
        jnz     .special
        movzx   eax, al
        cmp     al, 13
        je      .enter
        cmp     al, 8
        je      .backspace
        cmp     al, ' '
        jb      .show
        test    r14d, r14d
        jz      .insert
        xor     edi, edi                ; the first one: start again
        xor     ebx, ebx
.insert:
        xor     r14d, r14d
        cmp     rdi, LINE_MAX - 8
        jae     .show
        mov     rcx, rdi                ; move the rest along
.along:
        cmp     rcx, rbx
        jle     .put
        mov     dl, [rsi + rcx - 1]
        mov     [rsi + rcx], dl
        dec     rcx
        jmp     .along
.put:
        mov     [rsi + rbx], al
        inc     rbx
        inc     rdi
        mov     byte [rsi + rdi], 0
        jmp     .show
.special:
        xor     r14d, r14d
        cmp     ecx, K_ESC
        je      .cancel
        cmp     ecx, K_LEFT
        je      .left
        cmp     ecx, K_RIGHT
        je      .right
        cmp     ecx, K_HOME
        je      .home
        cmp     ecx, K_END
        je      .end
        cmp     ecx, K_DELETE
        je      .delete
        jmp     .show
.left:
        test    rbx, rbx
        jz      .show
        dec     rbx
        jmp     .show
.right:
        cmp     rbx, rdi
        jae     .show
        inc     rbx
        jmp     .show
.home:
        xor     ebx, ebx
        jmp     .show
.end:
        mov     rbx, rdi
        jmp     .show
.backspace:
        xor     r14d, r14d
        test    rbx, rbx
        jz      .show
        dec     rbx
.delete:
        cmp     rbx, rdi
        jae     .show
        mov     rcx, rbx
.pull:
        mov     al, [rsi + rcx + 1]
        mov     [rsi + rcx], al
        inc     rcx
        cmp     rcx, rdi
        jb      .pull
        dec     rdi
        jmp     .show
.enter:
        clc
        jmp     .out
.cancel:
        stc
.out:
        give    rbx, rsi, rdi, r12, r13, r14
        ret

k_help:
        sub     rsp, 40
        dos     DOS_COLOR, C_TEXT
        dos     DOS_CLEAR
        dos     DOS_PUTS, addr t_help
        dos     DOS_GETKEY
        dos     DOS_CLEAR
        call    scr_forget
        add     rsp, 40
        ret

include 'files\ops.asm'
include 'files\view.asm'

t_usage         db      'FILES [folder [folder]]', 10, 0
t_about         db      'Shows two folders side by side, to look at, copy, move and', 10
                db      'delete what''s in them. F1 shows the keys.', 10, 0
t_noscreen      db      'FILES needs the screen: its output can''t be redirected.', 10, 0
t_help          db      'FILES', 10, 10
                db      '  Arrows, Page Up, Page Down, Home, End   move the bar', 10
                db      '  Tab (or Left, Right)   the other panel', 10
                db      '  Enter       open a folder, run a program, or view a file', 10
                db      '  Backspace   the folder above; above a volume are all the volumes', 10
                db      '  Letters     the next name that starts with them', 10
                db      '  Space       tag a file or folder, or take its tag off', 10
                db      '  + and -     tag or untag the files that fit a pattern', 10
                db      '  *           swap: tag the files that aren''t tagged', 10, 10
                db      '  F2 type a command for this folder     F7 make a folder', 10
                db      '  F3 view a file                        F8 delete', 10
                db      '  F4 change it, with EDIT or SPWRITE    F9 rename', 10
                db      '  F5 copy to the other panel            F10 or Esc leave', 10
                db      '  F6 move to the other panel', 10, 10
                db      '  Ctrl-O sort by name, type, size or date', 10
                db      '  Ctrl-R read the folders again (and look for new disks)', 10, 10
                db      'F5, F6 and F8 work on everything tagged, or else on the one the', 10
                db      'bar is on. Press a key.', 0
t_keybar        db      '1 Help|2 Cmd|3 View|4 Edit|5 Copy|6 Move|7 Folder|8 Delete|9 Rename|10 Leave|', 0
t_by_name       db      'Sorted by name', 0
t_by_type       db      'Sorted by type', 0
t_by_size       db      'Sorted by size', 0
t_by_date       db      'Sorted by date', 0
t_by_end:
t_item          db      ' item', 0
t_items         db      ' items', 0
t_tagged        db      ' tagged, ', 0
t_bytes         db      ' bytes', 0
t_comma         db      ', ', 0
t_mbfree        db      ' MB free', 0
t_mb            db      ' MB', 0
t_up            db      'up', 0
t_folder        db      'folder', 0
t_locked        db      '  locked', 0
t_notfile       db      'That isn''t a file.', 0
t_notvolume     db      'Open a volume first: this doesn''t work on whole volumes.', 0
t_needvolume    db      'Files need a volume to go to, such as /DATADISK.', 0
t_nothing       db      'Put the bar on a file or folder first.', 0
t_command       db      'Command: ', 0
t_tag           db      'Tag the files that fit: ', 0
t_untag         db      'Untag the files that fit: ', 0
t_copyto        db      'Copy ~ to: ', 0
t_moveto        db      'Move ~ to: ', 0
t_make          db      'The new folder''s name: ', 0
t_rename        db      'New name for ~: ', 0
t_delete        db      'Delete ~? (Y/N)', 0
t_deletedir     db      'Delete ~, with everything in the folders? (Y/N)', 0
t_makeit        db      'There''s no folder ~. Make it? (Y/N)', 0
t_exists        db      '~ exists. Replace it? Y, N, A all, S skip all, Esc stop', 0
t_copying       db      'Copying ~ (Esc stops)', 0
t_moving        db      'Moving ~', 0
t_deleting      db      'Deleting ~ (Esc stops)', 0
t_wrong         db      '~: ', 0
t_goon          db      '. Esc stops, another key goes on', 0
t_itself        db      'It can''t go into itself', 0
t_problem       db      ' problem: not everything was done.', 0
t_problems      db      ' problems: not everything was done.', 0
t_anykey        db      10, 'Press a key to go back to FILES.', 0
t_dashc         db      '-C ', 0
t_dashv         db      '-V ', 0
t_commandspx    db      '0/COMMAND.SPX', 0
t_spwrite       db      '0/SPWRITE.SPX', 0
t_edit          db      '0/EDIT.SPX', 0
x_spx           db      '.SPX', 0
x_bat           db      '.BAT', 0
x_spp           db      '.SPP', 0
x_spw           db      '.SPW', 0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Variables and buffers, at the very end: they take no room in the file, and
; the loader clears them.
screen_data
align 8
Active          dq      ?               ; the panel the bar is in
PanelWidth      dq      ?
PanelRows       dq      ?
Msg             dq      ?               ; a message for the row below, or 0
Operation       dq      ?               ; copy_tree or move_tree
Problems        dq      ?
Done            dq      ?
ViewBuf         dq      ?               ; the viewer: the file...
ViewLen         dq      ?
ViewName        dq      ?
ViewTop         dq      ?               ; ...where the screen starts in it...
ViewEnd         dq      ?               ; ...and ends
ViewHit         dq      ?               ; what was found, or -1
FindLen         dq      ?
TypedLen        dq      ?               ; letters typed to find a name
SortBy          dd      ?               ; 0 name, 1 type, 2 size, 3 date
Quit            db      ?
Typed           rb      64
ViewHex         db      ?
IntoFolder      db      ?
Incomplete      db      ?
ReplaceAll      db      ?
SkipAll         db      ?
align 8
Panel1          rb      P_SIZE
Panel2          rb      P_SIZE
Info            rb      FI_SIZE
DirEnt          rb      E_SIZE
Arg             rb      LINE_MAX + 1
CmdLine         rb      PATH_SIZE
AskBuf          rb      PATH_SIZE
AskText         rb      PATH_SIZE * 2
InfoBuf         rb      PATH_SIZE
NameBuf         rb      300
NumBuf          rb      40
What            rb      PATH_SIZE
WantName        rb      PATH_SIZE
FindText        rb      PATH_SIZE
SrcPath         rb      PATH_SIZE
DstPath         rb      PATH_SIZE
ToPath          rb      PATH_SIZE
CopyBuf         rb      COPY_SIZE
