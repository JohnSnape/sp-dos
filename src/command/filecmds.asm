; ===========================================================================
; SP-DOS - command\filecmds.asm
;
; Chapter 15: working with files.
;
;   COPY from to        copy files (wildcards allowed in "from")
;   DELETE name         delete files (wildcards allowed), or an empty folder
;   RENAME old new      rename a file or folder, or a volume (/OLD /NEW)
;   LOCK name           make files read-only (wildcards allowed)
;   UNLOCK name         make them writable again
;   VERIFY name         check that a file exists
;
; Wildcards are expanded by expand_names: it fills a list with the full
; pathname of every file that matches. The list lives in a block from the
; memory manager, taken when COMMAND first needs it.
; ===========================================================================

MATCH_MAX       = 4096                  ; the most files one wildcard can match
MATCH_SIZE      = PATH_MAX + 1          ; room for each pathname
COPYBUF_SIZE    = 32768

section '.text' code executable readable

; ---------------------------------------------------------------------------
; need_two: say that a command needs two names. RCX = the command's name.
; ---------------------------------------------------------------------------
need_two:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        dos     DOS_PUTS, rbx
        dos     DOS_PUTS, addr t_needtwo
        dos     DOS_PUTS, rbx
        dos     DOS_PUTS, addr t_needs2
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; file_buffers: make sure the match list and the copy buffer exist (taken
; from the memory manager the first time). Carry set if there's no memory.
; ---------------------------------------------------------------------------
file_buffers:
        sub     rsp, 40
        cmp     qword [MatchList], 0
        jne     .have
        dos     DOS_ALLOC, MATCH_MAX * MATCH_SIZE
        jc      .out
        mov     [MatchList], rax
        dos     DOS_ALLOC, COPYBUF_SIZE
        jc      .out
        mov     [CopyBuf], rax
.have:
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

; @book-begin expand
; ---------------------------------------------------------------------------
; expand_names: RCX = a name typed, perhaps with * or ? in its last part.
;   Returns RAX = how many pathnames are in MatchList, and WildUsed = 1 if
;   the name had wildcards. Without wildcards, the list is just the name's
;   own full pathname (whether or not it exists). With them, it's every
;   file (not folder) in that folder whose name fits.
;   Carry set (error already reported) if the name or folder is bad.
; ---------------------------------------------------------------------------
expand_names:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     r13, rcx                ; R13 = the name typed (for messages)
        mov     [TypedName], rcx
        mov     qword [WildUsed], 0
        call    file_buffers
        jc      .no_memory
        dos     DOS_RESOLVE, r13, addr ExpPath, 1       ; 1: wildcards allowed
        jc      .error
        mov     rdi, [MatchList]
        lea     rcx, [ExpPath]
        call    has_wild
        jc      .wild
        mov     rcx, rdi                ; no wildcards: a list of one
        lea     rdx, [ExpPath]
        call    str_copy
        mov     eax, 1
        clc
        jmp     .out

.wild:
        mov     qword [WildUsed], 1
        ; Split at the last /: the folder, and the pattern after it.
        lea     rcx, [ExpPath]
        call    str_len
        lea     rbx, [ExpPath]
        add     rbx, rax
.back:
        dec     rbx
        cmp     byte [rbx], '/'
        jne     .back
        mov     byte [rbx], 0           ; ExpPath is now the folder...
        inc     rbx                     ; ...and RBX the pattern
        lea     rcx, [ExpPath]
        cmp     byte [rcx], 0
        jne     .open
        mov     word [rcx], '/'         ; (the top: there are no files there)
.open:
        dos     DOS_OPENDIR, addr ExpPath
        jc      .error
        mov     rsi, rax                ; RSI = the folder's handle
        xor     r12d, r12d              ; R12 = matches so far
.entry:
        dos     DOS_READDIR, rsi, addr ExpEntry
        jc      .listed
        test    qword [ExpEntry + FI.Attr], FILE_DIRECTORY
        jnz     .entry                  ; wildcards match files only
        mov     rcx, rbx
        lea     rdx, [ExpEntry + FI.Name]
        call    wild_match
        jc      .entry
        cmp     r12, MATCH_MAX
        jae     .too_many               ; (the list is full)
        mov     rcx, rdi                ; folder + "/" + name
        lea     rdx, [ExpPath]
        call    str_copy
        cmp     word [rdi], '/'         ; the top is just "/" already
        je      .slashed
        mov     byte [rdi + rax], '/'
        inc     rax
.slashed:
        lea     rcx, [rdi + rax]
        lea     rdx, [ExpEntry + FI.Name]
        call    str_copy
        add     rdi, MATCH_SIZE
        inc     r12
        jmp     .entry
.listed:
        dos     DOS_CLOSE, rsi
        mov     rax, r12
        clc
        jmp     .out
.too_many:                              ; better none than only some
        dos     DOS_CLOSE, rsi
        dos     DOS_EPUTS, addr t_toomany
        stc
        jmp     .out
.no_memory:
        mov     eax, ERR_NO_MEMORY
.error:
        mov     rcx, rax
        mov     rdx, r13
        call    cmd_error
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; name_for: RCX = a pathname from the match list. Returns RDX = the name to
; show in a message: the pathname itself if wildcards were used, otherwise
; the name exactly as typed.
; ---------------------------------------------------------------------------
name_for:
        mov     rdx, rcx
        cmp     qword [WildUsed], 0
        jne     .out
        mov     rdx, [TypedName]
.out:
        ret

; ---------------------------------------------------------------------------
; base_name: RCX = a pathname. Returns RAX = the part after the last /.
; ---------------------------------------------------------------------------
base_name:
        mov     rax, rcx
.next:
        mov     dl, [rcx]
        test    dl, dl
        jz      .done
        inc     rcx
        cmp     dl, '/'
        jne     .next
        mov     rax, rcx
        jmp     .next
.done:
        ret

; ---------------------------------------------------------------------------
; say_count: print " N file(s) <verb>." RCX = N, RDX = the verb text.
; ---------------------------------------------------------------------------
say_count:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rcx
        mov     rsi, rdx
        dos     DOS_PUTC, ' '
        dos     DOS_PUTDEC, rbx, 1
        lea     rcx, [t_files1]
        cmp     rbx, 1
        je      .one
        lea     rcx, [t_filesn]
.one:
        dos     DOS_PUTS, rcx
        dos     DOS_PUTS, rsi
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; @book-begin copyfile
; ---------------------------------------------------------------------------
; copy_file: RCX = from (a pathname), RDX = to (a pathname). Opens the one,
; creates the other, and moves the bytes across a piece at a time.
; Carry set with an error code if anything fails.
; ---------------------------------------------------------------------------
copy_file:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx
        mov     rdi, rdx
        dos     DOS_OPEN, rsi, OPEN_READ
        jc      .out
        mov     rbx, rax                ; RBX = from
        dos     DOS_CREATE, rdi
        jc      .close_from
        mov     r12, rax                ; R12 = to
.piece:
        dos     DOS_READ, rbx, [CopyBuf], COPYBUF_SIZE
        jc      .close_both
        test    rax, rax
        jz      .done
        mov     r9, rax                 ; (not RCX: the macro loads RCX first)
        dos     DOS_WRITE, r12, [CopyBuf], r9
        jc      .close_both
        jmp     .piece
.done:
        dos     DOS_CLOSE, r12
        dos     DOS_CLOSE, rbx
        clc
        jmp     .out
.close_both:
        mov     [rsp + 32], rax
        dos     DOS_CLOSE, r12
        mov     rax, [rsp + 32]
.close_from:
        mov     [rsp + 32], rax
        dos     DOS_CLOSE, rbx
        mov     rax, [rsp + 32]
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; COPY from to
; ---------------------------------------------------------------------------
cmd_copy:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        sub     rsp, 40
        cmp     rcx, 3
        jae     .go
        lea     rcx, [n_copy]
        call    need_two
        jmp     .out
.go:
        mov     rsi, [rdx + 8]          ; RSI = from, as typed
        mov     rdi, [rdx + 16]         ; RDI = to, as typed
        mov     rcx, rsi
        call    expand_names
        jc      .out
        mov     r12, rax                ; R12 = how many sources
        test    r12, r12
        jz      .no_match

        ; Where to? A folder means "put them in here, under the same names".
        dos     DOS_RESOLVE, rdi, addr DstPath, 0
        jc      .dst_error
        xor     r14d, r14d              ; R14 = 1 if the destination is a folder
        cmp     word [DstPath], '/'
        je      .dst_top
        dos     DOS_FILEINFO, addr DstPath, addr DstInfo
        jc      .dst_known              ; not there yet: a new file's name
        test    qword [DstInfo + FI.Attr], FILE_DIRECTORY
        jz      .dst_known
        mov     r14d, 1
        jmp     .dst_known
.dst_top:
        mov     eax, ERR_ACCESS_DENIED  ; (no files at the top, only volumes)
        jmp     .dst_error
.dst_known:
        cmp     r12, 1
        je      .copy
        test    r14, r14
        jnz     .copy
        mov     eax, ERR_NOT_FOLDER     ; many files need a folder to go into
.dst_error:
        mov     rcx, rax
        mov     rdx, rdi
        call    cmd_error
        jmp     .out

.copy:
        xor     ebx, ebx                ; RBX = which source
        xor     r13d, r13d              ; R13 = how many copied
.each:
        cmp     rbx, r12
        jae     .summary
        imul    rsi, rbx, MATCH_SIZE
        add     rsi, [MatchList]        ; RSI = this source's pathname
        lea     rcx, [Target]           ; the target's pathname
        lea     rdx, [DstPath]
        call    str_copy
        test    r14, r14
        jz      .named
        lea     rcx, [Target]
        mov     byte [rcx + rax], '/'
        lea     rcx, [rcx + rax + 1]
        push    rcx
        sub     rsp, 8
        mov     rcx, rsi
        call    base_name
        add     rsp, 8
        pop     rcx
        mov     rdx, rax
        call    str_copy
.named:
        mov     rcx, rsi                ; a file onto itself?
        lea     rdx, [Target]
        call    str_compare
        test    eax, eax
        jnz     .different
        dos     DOS_PUTS, addr t_itself
        dos     DOS_PUTS, rsi
        dos     DOS_PUTC, 10
        jmp     .next
.different:
        cmp     qword [WildUsed], 0     ; with wildcards, name each file
        je      .do_copy
        dos     DOS_PUTS, addr t_indent3
        mov     rcx, rsi
        call    base_name
        dos     DOS_PUTS, rax
        dos     DOS_PUTC, 10
.do_copy:
        mov     rcx, rsi
        lea     rdx, [Target]
        call    copy_file
        jnc     .copied
        push    rax
        sub     rsp, 8
        mov     rcx, rsi
        call    name_for
        add     rsp, 8
        pop     rcx
        call    cmd_error
        jmp     .next
.copied:
        inc     r13
.next:
        inc     rbx
        jmp     .each
.summary:
        mov     rcx, r13
        lea     rdx, [t_copied]
        call    say_count
        jmp     .out
.no_match:
        mov     ecx, ERR_NOT_FOUND
        mov     rdx, rsi
        call    cmd_error
.out:
        add     rsp, 40
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; @book-begin deletecmd
; ---------------------------------------------------------------------------
; DELETE name: delete files, or an empty folder. With wildcards matching
; more than one file, ask first.
; ---------------------------------------------------------------------------
cmd_delete:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        cmp     rcx, 2
        jae     .go
        lea     rcx, [n_delete]
        call    need_name
        jmp     .out
.go:
        mov     rsi, [rdx + 8]
        mov     rcx, rsi
        call    expand_names
        jc      .out
        mov     r12, rax
        test    r12, r12
        jz      .no_match
        cmp     r12, 1
        je      .delete
        ; More than one: "Delete 3 files? (Y/N)"
        dos     DOS_PUTS, addr t_delask
        dos     DOS_PUTDEC, r12, 1
        dos     DOS_PUTS, addr t_delask2
        dos     DOS_GETKEY
        mov     ebx, eax
        dos     DOS_PUTC, rbx           ; show the key pressed
        dos     DOS_PUTC, 10
        mov     cl, bl
        call    char_upper
        cmp     al, 'Y'
        je      .delete
        dos     DOS_PUTS, addr t_nothing
        jmp     .out
.delete:
        xor     ebx, ebx
        xor     edi, edi                ; RDI = how many deleted
.each:
        cmp     rbx, r12
        jae     .summary
        imul    rsi, rbx, MATCH_SIZE
        add     rsi, [MatchList]
        dos     DOS_DELETE, rsi
        jnc     .deleted
        push    rax
        sub     rsp, 8
        mov     rcx, rsi
        call    name_for
        add     rsp, 8
        pop     rcx
        call    cmd_error
        jmp     .next
.deleted:
        inc     rdi
.next:
        inc     rbx
        jmp     .each
.summary:
        cmp     qword [WildUsed], 0     ; only worth saying for wildcards
        je      .out
        mov     rcx, rdi
        lea     rdx, [t_deleted]
        call    say_count
        jmp     .out
.no_match:
        mov     ecx, ERR_NOT_FOUND
        mov     rdx, rsi
        call    cmd_error
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; RENAME old new  (a volume: RENAME /OLDNAME /NEWNAME)
; ---------------------------------------------------------------------------
cmd_rename:
        push    rbx
        sub     rsp, 32
        cmp     rcx, 3
        jae     .go
        lea     rcx, [n_rename]
        call    need_two
        jmp     .out
.go:
        mov     rbx, [rdx + 8]
        ; RENAME keeps a file in its folder, as ProDOS's did (MOVE is for
        ; moving): the new name may have a / only at the very start, for a
        ; volume (RENAME /UNNAMED.1 /DATADISK).
        mov     rcx, [rdx + 16]
        mov     r8, rdx
        cmp     byte [rcx], 0
        je      .rename                 ; (an empty name: the kernel says no)
        inc     rcx
.slash:
        mov     al, [rcx]
        inc     rcx
        test    al, al
        jz      .rename
        cmp     al, '/'
        jne     .slash
        mov     eax, ERR_BAD_NAME
        jmp     .error
.rename:
        dos     DOS_RENAME, rbx, [r8 + 16]
        jnc     .out
.error:
        mov     rcx, rax
        mov     rdx, rbx
        call    cmd_error
.out:
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; set_lock: LOCK (RDX = 1) or UNLOCK (RDX = 0) every file that matches the
; name at RCX.
; ---------------------------------------------------------------------------
set_lock:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     r12, rdx
        mov     rsi, rcx
        call    expand_names
        jc      .out
        mov     rdi, rax
        test    rdi, rdi
        jnz     .each_start
        mov     ecx, ERR_NOT_FOUND
        mov     rdx, rsi
        call    cmd_error
        jmp     .out
.each_start:
        xor     ebx, ebx
.each:
        cmp     rbx, rdi
        jae     .out
        imul    rsi, rbx, MATCH_SIZE
        add     rsi, [MatchList]
        test    r12, r12
        jz      .unlock
        dos     DOS_SETATTR, rsi, FILE_READ_ONLY, 0
        jmp     .done
.unlock:
        dos     DOS_SETATTR, rsi, 0, FILE_READ_ONLY
.done:
        jnc     .next
        push    rax
        sub     rsp, 8
        mov     rcx, rsi
        call    name_for
        add     rsp, 8
        pop     rcx
        call    cmd_error
.next:
        inc     rbx
        jmp     .each
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

cmd_lock:
        sub     rsp, 40
        cmp     rcx, 2
        jae     .go
        lea     rcx, [n_lock]
        call    need_name
        jmp     .out
.go:
        mov     rcx, [rdx + 8]
        mov     edx, 1
        call    set_lock
.out:
        add     rsp, 40
        ret

cmd_unlock:
        sub     rsp, 40
        cmp     rcx, 2
        jae     .go
        lea     rcx, [n_unlock]
        call    need_name
        jmp     .out
.go:
        mov     rcx, [rdx + 8]
        xor     edx, edx
        call    set_lock
.out:
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; VERIFY name: say nothing if it exists; an error if it doesn't.
; ---------------------------------------------------------------------------
cmd_verify:
        push    rbx
        sub     rsp, 32
        cmp     rcx, 2
        jae     .go
        lea     rcx, [n_verify]
        call    need_name
        jmp     .out
.go:
        mov     rbx, [rdx + 8]
        dos     DOS_FILEINFO, rbx, addr DstInfo
        jnc     .out
        mov     rcx, rax
        mov     rdx, rbx
        call    cmd_error
.out:
        add     rsp, 32
        pop     rbx
        ret

section '.data' data readable writeable

MatchList       dq      0               ; MATCH_MAX pathnames (from DOS_ALLOC)
CopyBuf         dq      0               ; COPYBUF_SIZE bytes (from DOS_ALLOC)
WildUsed        dq      0
TypedName       dq      0               ; the name as typed, for messages
ExpPath         rb      PATH_MAX + 1
ExpEntry        rb      DIRENT_SIZE
DstPath         rb      PATH_MAX + 1
DstInfo         rb      FI_SIZE
Target          rb      PATH_MAX + 260

n_copy     db 'COPY', 0
t_toomany  db 'More than 4,096 files match. Nothing was done.', 10, 0
n_delete   db 'DELETE', 0
n_rename   db 'RENAME', 0
n_lock     db 'LOCK', 0
n_unlock   db 'UNLOCK', 0
n_verify   db 'VERIFY', 0
s_copy     db 'Copy files', 0
s_delete   db 'Delete files, or an empty folder', 0
s_rename   db 'Rename a file, a folder or a volume', 0
s_lock     db 'Lock files (make them read-only)', 0
s_unlock   db 'Unlock files', 0
s_verify   db 'Check that a file exists', 0
h_copy     db 'COPY from to', 10
           db '  Copies a file. With * or ? in "from", copies every file that', 10
           db '  matches; "to" must then be a folder. If "to" is a folder, the', 10
           db '  copies keep their names.', 10
           db '  Examples: COPY LETTER.TXT LETTER.BAK    COPY *.TXT /DATADISK/BACKUP', 10, 0
h_delete   db 'DELETE name', 10
           db '  Deletes a file, or every file matching * and ?, or an empty', 10
           db '  folder. Asks first if more than one file matches.', 10
           db '  Example: DELETE *.BAK', 10, 0
h_rename   db 'RENAME old new', 10
           db '  Renames a file or folder (the new name stays in the same folder),', 10
           db '  or a volume: RENAME /OLDNAME /NEWNAME (up to 11 letters, digits,', 10
           db '  spaces, - and _).', 10
           db '  Examples: RENAME DRAFT.TXT FINAL.TXT    RENAME /UNNAMED.1 /DATADISK', 10, 0
h_lock     db 'LOCK name', 10
           db '  Locks a file (or every file matching * and ?): it can''t be', 10
           db '  changed, renamed or deleted until it''s unlocked.', 10
           db '  Example: LOCK *.TXT', 10, 0
h_unlock   db 'UNLOCK name', 10
           db '  Unlocks a file (or every file matching * and ?).', 10, 0
h_verify   db 'VERIFY name', 10
           db '  Checks that a file or folder exists: says nothing if it does,', 10
           db '  and File not found if it doesn''t.', 10, 0
t_needtwo  db ' needs two names. Type ', 0
t_files1   db ' file ', 0
t_filesn   db ' files ', 0
t_copied   db 'copied.', 10, 0
t_deleted  db 'deleted.', 10, 0
t_itself   db 'Can''t copy a file onto itself: ', 0
t_indent3  db '  ', 0
t_delask   db 'Delete ', 0
t_delask2  db ' files? (Y/N) ', 0
t_nothing  db 'Nothing deleted.', 10, 0
