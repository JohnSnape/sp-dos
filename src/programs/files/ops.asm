; ===========================================================================
; SP-DOS - programs\files\ops.asm
;
; FILES: copying, moving and deleting, with everything inside a folder.
;
;   op_items        do something to every tagged item, or to the one the bar
;                   is on
;   copy_tree       copy SrcPath to DstPath
;   move_tree       move it
;   delete_tree     delete SrcPath
;
; SrcPath and DstPath are full pathnames. To go into a folder, its items'
; names are added to them one at a time and taken off again, so there's one
; copy of each path however deep the folders go. Before anything in a folder
; is touched, all its names are read (read_names): changing a folder while
; reading it could confuse the reading.
;
; The routines return with carry set if everything should stop (the user
; pressed Esc). A problem with one file is shown, and the rest goes on.
; Incomplete says whether anything was left out, so that a move to another
; volume never deletes what wasn't copied.
; ===========================================================================

COPY_SIZE       = 65536

; ---------------------------------------------------------------------------
; op_items: RCX = a routine. Calls it for each item, with SrcPath set and RDX
; = the item's name, until one returns with carry set.
; ---------------------------------------------------------------------------
op_items:
        keep    rbx, rsi, rdi, r12
        mov     r12, rcx
        mov     rbx, [Active]
        mov     byte [ReplaceAll], 0
        mov     byte [SkipAll], 0
        mov     qword [Problems], 0
        mov     qword [Done], 0
        cmp     qword [rbx + P.Tagged], 0
        jne     .tagged
        mov     rcx, rbx
        mov     rdx, [rbx + P.Cur]
        call    entry_at
        mov     rsi, rax
        call    .one
        jmp     .finished
.tagged:
        xor     edi, edi
.next:
        cmp     rdi, [rbx + P.Count]
        jae     .finished
        mov     rcx, rbx
        mov     rdx, rdi
        call    entry_at
        mov     rsi, rax
        inc     rdi
        test    qword [rsi + E.Flags], E_TAG
        jz      .next
        call    .one
        jnc     .next
.finished:
        give    rbx, rsi, rdi, r12
        ret
.one:                                   ; RSI = the entry
        sub     rsp, 40
        lea     rcx, [SrcPath]
        lea     rdx, [rbx + P.Path]
        lea     r8, [rsi + FI.Name]
        call    path_join
        jc      .too_long
        mov     byte [Incomplete], 0
        lea     rdx, [rsi + FI.Name]
        call    r12
        jmp     .one_out
.too_long:
        mov     ecx, ERR_BAD_NAME
        lea     rdx, [rsi + FI.Name]
        call    problem
.one_out:
        lea     rsp, [rsp + 40]
        ret

; path_join: RCX = a buffer (PATH_SIZE bytes), RDX = a folder, R8 = a name.
; Makes folder/name there. Carry set if that's too long for a pathname.
path_join:
        keep    rbx, rsi
        mov     rbx, rcx
        mov     rsi, r8
        call    str_copy
        lea     rcx, [rbx + rax]
        cmp     byte [rcx - 1], '/'     ; (the top, "/", has its / already)
        je      .add
        mov     byte [rcx], '/'
        inc     rcx
.add:
        mov     rdx, rsi
        call    str_copy
        mov     rcx, rbx
        call    str_len
        cmp     rax, PATH_MAX + 1       ; (carry clear if it's longer)
        cmc
        give    rbx, rsi
        ret

; path_push: RCX = SrcPath or DstPath, RDX = a name. Adds /name. Returns RAX =
; the old length, for path_pop. Carry set if it's too long (and not added).
path_push:
        keep    rbx, rsi, rdi
        mov     rbx, rcx
        mov     rsi, rdx
        call    str_len
        mov     rdi, rax
        mov     rcx, rsi
        call    str_len
        lea     rax, [rax + rdi + 1]
        cmp     rax, PATH_MAX
        ja      .long
        mov     byte [rbx + rdi], '/'
        lea     rcx, [rbx + rdi + 1]
        mov     rdx, rsi
        call    str_copy
        mov     rax, rdi
        clc
        jmp     .out
.long:
        mov     rax, rdi
        stc
.out:
        give    rbx, rsi, rdi
        ret

; read_names: the names in the folder SrcPath. Returns RAX = a block (for
; DOS_FREE) with one name after another, each ending in 0, and an empty one at
; the end. Carry set with an error code if it can't be read.
read_names:
        keep    rbx, rsi, rdi, r12, r13
        dos     DOS_OPENDIR, addr SrcPath
        jc      .out
        mov     rbx, rax                ; RBX = the folder
        mov     r12d, 4096              ; R12 = the block's size
        dos     DOS_ALLOC, r12
        jc      .close
        mov     rsi, rax                ; RSI = the block
        xor     edi, edi                ; RDI = bytes used
.next:
        lea     rax, [rdi + 260]
        cmp     rax, r12
        jb      .room
        lea     r13, [r12 * 2]
        dos     DOS_RESIZE, rsi, r13
        jc      .free
        mov     rsi, rax
        mov     r12, r13
.room:
        dos     DOS_READDIR, rbx, addr DirEnt
        jc      .ended
        lea     rcx, [rsi + rdi]
        lea     rdx, [DirEnt + FI.Name]
        call    str_copy
        lea     rdi, [rdi + rax + 1]
        jmp     .next
.ended:
        cmp     eax, ERR_END_OF_FILE
        jne     .free
        mov     byte [rsi + rdi], 0
        dos     DOS_CLOSE, rbx
        mov     rax, rsi
        clc
        jmp     .out
.free:
        mov     rdi, rax
        dos     DOS_FREE, rsi
        mov     rax, rdi
.close:
        mov     rdi, rax
        dos     DOS_CLOSE, rbx
        mov     rax, rdi
        stc
.out:
        give    rbx, rsi, rdi, r12, r13
        ret

; ---------------------------------------------------------------------------
; copy_tree: copy the file or folder SrcPath to DstPath.
; ---------------------------------------------------------------------------
copy_tree:
        keep    rbx, rsi, rdi, r12
        call    esc_pressed
        jc      .out
        dos     DOS_FILEINFO, addr SrcPath, addr Info
        jc      .problem
        test    qword [Info + FI.Attr], FILE_DIRECTORY
        jnz     .folder
        call    copy_file
        jmp     .out
.folder:
        dos     DOS_MKDIR, addr DstPath
        jnc     .made
        cmp     eax, ERR_EXISTS         ; a folder that's there already is
        jne     .problem                ; added to
        dos     DOS_FILEINFO, addr DstPath, addr Info
        jc      .problem
        test    qword [Info + FI.Attr], FILE_DIRECTORY
        mov     eax, ERR_NOT_FOLDER
        jz      .problem
.made:
        call    read_names
        jc      .problem
        mov     rsi, rax                ; RSI = the block
        mov     rbx, rax                ; RBX = the name we're at
.item:
        cmp     byte [rbx], 0
        je      .items_done
        lea     rcx, [SrcPath]
        mov     rdx, rbx
        call    path_push
        jc      .long
        mov     rdi, rax                ; RDI = SrcPath's length before
        lea     rcx, [DstPath]
        mov     rdx, rbx
        call    path_push
        jc      .long_dst
        mov     r12, rax                ; R12 = DstPath's
        call    copy_tree
        lea     rcx, [SrcPath]          ; take the names off again
        mov     byte [rcx + rdi], 0     ; (MOV and LEA leave the carry flag)
        lea     rcx, [DstPath]
        mov     byte [rcx + r12], 0
        jc      .stopped
.item_next:
        mov     rcx, rbx
        call    str_len
        lea     rbx, [rbx + rax + 1]
        jmp     .item
.long_dst:
        lea     rcx, [SrcPath]
        mov     byte [rcx + rdi], 0
.long:
        mov     ecx, ERR_BAD_NAME       ; the pathname would be too long
        mov     rdx, rbx
        call    problem
        jnc     .item_next
.stopped:
        dos     DOS_FREE, rsi
        stc
        jmp     .out
.items_done:
        dos     DOS_FREE, rsi
        clc
        jmp     .out
.problem:
        mov     ecx, eax
        lea     rdx, [SrcPath]
        call    problem
.out:
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; copy_file: copy the file SrcPath to DstPath. Asks before it replaces one.
; ---------------------------------------------------------------------------
copy_file:
        keep    rbx, rsi, rdi, r12
        call    may_replace
        jc      .out                    ; (stop everything)
        test    eax, eax
        jz      .left_out
        lea     rcx, [t_copying]
        lea     rdx, [SrcPath]
        call    working
        dos     DOS_OPEN, addr SrcPath, OPEN_READ
        jc      .problem
        mov     rbx, rax                ; RBX = from
        dos     DOS_CREATE, addr DstPath
        jc      .close_from
        mov     rsi, rax                ; RSI = to
        xor     r12d, r12d              ; R12 = 1: stopped by Esc
.copy:
        dos     DOS_READ, rbx, addr CopyBuf, COPY_SIZE
        jc      .failed
        test    rax, rax
        jz      .copied
        mov     rdi, rax
        dos     DOS_WRITE, rsi, addr CopyBuf, rdi
        jc      .failed
        call    esc_pressed
        jnc     .copy
        mov     r12d, 1
.failed:
        mov     rdi, rax                ; don't leave half a file behind
        dos     DOS_CLOSE, rsi
        dos     DOS_CLOSE, rbx
        dos     DOS_DELETE, addr DstPath
        mov     rax, rdi
        test    r12d, r12d
        jz      .problem
        mov     byte [Incomplete], 1
        stc
        jmp     .out
.copied:
        dos     DOS_CLOSE, rsi
        jc      .close_from
        dos     DOS_CLOSE, rbx
        inc     qword [Done]
        clc
        jmp     .out
.close_from:
        mov     rdi, rax
        dos     DOS_CLOSE, rbx
        mov     rax, rdi
.problem:
        mov     ecx, eax
        lea     rdx, [SrcPath]
        call    problem
        jmp     .out
.left_out:
        mov     byte [Incomplete], 1
        clc
.out:
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; may_replace: is there a file DstPath already? If so, ask. Returns EAX = 1 to
; go on, 0 to leave this one out. Carry set to stop everything.
; ---------------------------------------------------------------------------
may_replace:
        sub     rsp, 40
        dos     DOS_FILEINFO, addr DstPath, addr Info
        jc      .yes                    ; (it's not there)
        cmp     byte [ReplaceAll], 0
        jne     .yes
        cmp     byte [SkipAll], 0
        jne     .no
        lea     rcx, [t_exists]
        lea     rdx, [DstPath]
        call    ask_about
        cmp     al, 'y'
        je      .yes
        cmp     al, 'n'
        je      .no
        cmp     al, 'a'
        je      .all
        cmp     al, 's'
        je      .skip_all
        mov     byte [Incomplete], 1
        stc
        jmp     .out
.all:
        mov     byte [ReplaceAll], 1
.yes:
        mov     eax, 1
        clc
        jmp     .out
.skip_all:
        mov     byte [SkipAll], 1
.no:
        xor     eax, eax
.out:
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; move_tree: move SrcPath to DstPath. On the same volume, only its entry
; moves. To another volume, it's copied, and deleted when all of it has been.
; ---------------------------------------------------------------------------
move_tree:
        keep    rbx
        lea     rcx, [SrcPath + 1]      ; the same volume? Compare the names
        lea     rdx, [DstPath + 1]      ; up to the next /
        call    same_volume
        jc      .across
        dos     DOS_FILEINFO, addr DstPath, addr Info
        jc      .rename                 ; nothing in the way
        test    qword [Info + FI.Attr], FILE_DIRECTORY
        jnz     .across                 ; a folder: add to it
        call    may_replace
        jc      .out
        test    eax, eax
        jz      .left_out
        dos     DOS_DELETE, addr DstPath
        jc      .problem
.rename:
        lea     rcx, [t_moving]
        lea     rdx, [SrcPath]
        call    working
        dos     DOS_RENAME, addr SrcPath, addr DstPath
        jc      .problem
        inc     qword [Done]
        clc
        jmp     .out
.across:
        call    copy_tree
        jc      .out
        cmp     byte [Incomplete], 0
        jne     .left_out
        mov     rbx, [Done]
        call    delete_tree
        mov     [Done], rbx             ; (it counts as moved, not deleted)
        jmp     .out
.problem:
        mov     ecx, eax
        lea     rdx, [SrcPath]
        call    problem
        jmp     .out
.left_out:
        clc
.out:
        give    rbx
        ret

; same_volume: RCX, RDX = two full pathnames after their first /. Carry set if
; the volumes' names are different.
same_volume:
        mov     r8, rcx
.next:
        mov     cl, [r8]
        call    char_upper
        mov     r9b, al
        mov     cl, [rdx]
        call    char_upper
        cmp     r9b, '/'
        jne     .a
        mov     r9b, 0
.a:
        cmp     al, '/'
        jne     .b
        mov     al, 0
.b:
        cmp     al, r9b
        jne     .no
        test    al, al
        jz      .yes
        inc     r8
        inc     rdx
        jmp     .next
.yes:
        clc
        ret
.no:
        stc
        ret

; ---------------------------------------------------------------------------
; delete_tree: delete SrcPath, and everything in it.
; ---------------------------------------------------------------------------
delete_tree:
        keep    rbx, rsi, rdi
        call    esc_pressed
        jc      .out
        dos     DOS_FILEINFO, addr SrcPath, addr Info
        jc      .problem
        test    qword [Info + FI.Attr], FILE_DIRECTORY
        jz      .delete
        call    read_names
        jc      .problem
        mov     rsi, rax
        mov     rbx, rax
.item:
        cmp     byte [rbx], 0
        je      .items_done
        lea     rcx, [SrcPath]
        mov     rdx, rbx
        call    path_push
        mov     rdi, rax
        jc      .next
        call    delete_tree
        lea     rcx, [SrcPath]
        mov     byte [rcx + rdi], 0
        jc      .stopped
.next:
        mov     rcx, rbx
        call    str_len
        lea     rbx, [rbx + rax + 1]
        jmp     .item
.stopped:
        dos     DOS_FREE, rsi
        stc
        jmp     .out
.items_done:
        dos     DOS_FREE, rsi
.delete:
        lea     rcx, [t_deleting]
        lea     rdx, [SrcPath]
        call    working
        dos     DOS_DELETE, addr SrcPath
        jc      .problem
        inc     qword [Done]
        clc
        jmp     .out
.problem:
        mov     ecx, eax
        lea     rdx, [SrcPath]
        call    problem
.out:
        give    rbx, rsi, rdi
        ret

; ---------------------------------------------------------------------------
; problem: RCX = an error code, RDX = the name it's about. Shows it and waits:
; Esc stops everything (carry set), any other key goes on with the rest.
; ---------------------------------------------------------------------------
problem:
        keep    rbx
        mov     rbx, rdx
        inc     qword [Problems]
        mov     byte [Incomplete], 1
        dos     DOS_ERRMSG, rcx
        mov     rcx, rbx
        mov     rdx, rax
        call    show_problem
        dos     DOS_GETKEY
        shr     eax, 16
        cmp     eax, K_ESC
        je      .stop
        clc
        jmp     .out
.stop:
        stc
.out:
        give    rbx
        ret

; esc_pressed: carry set if Esc has been pressed. (Other keys are dropped.)
esc_pressed:
        keep    rbx
        mov     rbx, rax
.next:
        dos     DOS_KEYPEEK
        jc      .no
        dos     DOS_GETKEY
        shr     eax, 16
        cmp     eax, K_ESC
        jne     .next
        stc
        jmp     .out
.no:
        clc
.out:
        mov     rax, rbx
        give    rbx
        ret
