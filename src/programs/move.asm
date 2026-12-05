; ===========================================================================
; SP-DOS - programs\move.asm
;
; Chapter 18: MOVE, files to another folder or volume.
;
;   MOVE from to
;
;   MOVE LETTER.TXT OLD                 into the folder OLD (if it exists)
;   MOVE LETTER.TXT OLD/LETTER1.TXT     ...and give it a new name
;   MOVE *.TXT /BACKUP/TEXT             wildcards: "to" must be a folder
;   MOVE NOTES /DATA                    a whole folder, on the same volume
;
; On the same volume nothing is copied: DOS_RENAME moves the file's entry
; from one folder to the other. To another volume, the file is copied and
; then the original is deleted (folders can't go to another volume).
; A file that's already there is never replaced, and a locked file stays
; where it is.
;
; Exit code: 0 all moved, 1 nothing matched, 2 something went wrong.
; ===========================================================================

include 'program.inc'

        program main

main:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 32
        mov     rsi, rcx

        ; --- The two names ---------------------------------------------------
        xor     ebx, ebx                ; RBX = names found
.word:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .words_done
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .name
        cmp     al, '?'
        je      .help
        lea     rcx, [Arg]
        call    bad_option
        jmp     .fail
.name:
        inc     rbx
        lea     rcx, [FromArg]          ; the first is "from",
        cmp     rbx, 1
        je      .keep
        lea     rcx, [ToArg]            ; the second is "to"
        cmp     rbx, 2
        je      .keep
        dos     DOS_EPUTS, addr t_toomany
        jmp     .fail
.keep:
        lea     rdx, [Arg]
        call    str_copy
        jmp     .word
.words_done:
        cmp     rbx, 2
        je      .two
        dos     DOS_EPUTS, addr t_needtwo
        jmp     .fail

        ; --- Where from: a folder, and a name or a pattern in it -------------
.two:
        dos     DOS_RESOLVE, addr FromArg, addr FromDir, 1
        jc      .from_error
        lea     rcx, [FromDir]          ; split at the last /
        call    last_slash
        mov     byte [rax], 0           ; FromDir = the folder
        lea     rcx, [Pattern]
        lea     rdx, [rax + 1]          ; Pattern = the name
        call    str_copy
        lea     rcx, [Pattern]
        call    has_wild
        setc    [Wild]

        ; --- Where to: an existing folder, or a new name ----------------------
        dos     DOS_RESOLVE, addr ToArg, addr ToFull, 0
        jc      .to_error
        mov     byte [ToFolder], 0
        dos     DOS_FILEINFO, addr ToFull, addr Info
        jc      .to_known
        test    qword [Info + FI.Attr], FILE_DIRECTORY
        setnz   [ToFolder]
.to_known:
        cmp     byte [Wild], 0
        je      .one
        cmp     byte [ToFolder], 0
        jne     .many
        mov     ecx, ERR_NOT_FOLDER     ; many files need a folder to go to
        lea     rdx, [ToArg]
        call    show_error
        jmp     .fail

        ; --- One name: move just that -------------------------------------
.one:
        call    real_name               ; LETTER.TXT, however it was typed
        lea     rcx, [Pattern]
        call    move_one
        jc      .fail
        jmp     .ok

        ; --- A pattern: collect the matching names first, then move them ----
        ; (Moving files out of a folder while still reading through it could
        ; confuse the reading, so the list is made before anything moves.)
.many:
        dos     DOS_ALLOC, LIST_SIZE
        jc      .no_memory
        mov     r12, rax                ; R12 = the list of names
        mov     r13, rax                ; R13 = where the next one goes
        dos     DOS_OPENDIR, addr FromDir
        jc      .from_error
        mov     r14, rax                ; R14 = the folder's handle
.entry:
        dos     DOS_READDIR, r14, addr DirEnt
        jc      .listed
        test    qword [DirEnt + FI.Attr], FILE_DIRECTORY
        jnz     .entry                  ; (folders aren't moved by pattern)
        lea     rcx, [Pattern]
        lea     rdx, [DirEnt + FI.Name]
        call    wild_match
        jc      .entry
        lea     rax, [r12 + LIST_SIZE - 260]
        cmp     r13, rax
        jae     .too_many               ; (the list is full)
        mov     rcx, r13
        lea     rdx, [DirEnt + FI.Name]
        call    str_copy
        lea     r13, [r13 + rax + 1]
        jmp     .entry
.too_many:                              ; better none than only some
        dos     DOS_CLOSE, r14
        dos     DOS_EPUTS, addr t_fulllist
        jmp     .fail
.listed:
        dos     DOS_CLOSE, r14
        mov     byte [r13], 0           ; an empty name ends the list
        cmp     r13, r12
        jne     .move_list
        mov     ecx, ERR_NOT_FOUND
        lea     rdx, [FromArg]
        call    show_error
        mov     eax, 1
        jmp     .out
.move_list:
        xor     r15d, r15d              ; R15 = files moved
        mov     rsi, r12
.next_name:
        cmp     byte [rsi], 0
        je      .count
        dos     DOS_PUTS, addr t_indent
        dos     DOS_PUTS, rsi
        dos     DOS_PUTC, 10
        mov     rcx, rsi
        call    move_one
        jc      .skip
        inc     r15
.skip:
        mov     rcx, rsi
        call    str_len
        lea     rsi, [rsi + rax + 1]
        jmp     .next_name
.count:
        dos     DOS_PUTC, ' '
        dos     DOS_PUTDEC, r15, 0
        dos     DOS_PUTS, addr t_moved
        cmp     byte [Failed], 0
        jne     .fail

.ok:
        xor     eax, eax
        jmp     .out
.help:
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.no_memory:
        mov     eax, ERR_NO_MEMORY
.from_error:
        mov     ecx, eax
        lea     rdx, [FromArg]
        call    show_error
        jmp     .fail
.to_error:
        mov     ecx, eax
        lea     rdx, [ToArg]
        call    show_error
.fail:
        mov     eax, 2
.out:
        add     rsp, 32
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; @book-begin moveone
; ---------------------------------------------------------------------------
; move_one: RCX = a name in FromDir. Move it to ToFull: into it, if that's
; a folder, or to that name if not. Shows any error, sets Failed, and
; returns carry set.
; ---------------------------------------------------------------------------
move_one:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        lea     rcx, [FromPath]         ; FromPath = FromDir/name
        lea     rdx, [FromDir]
        call    str_copy
        lea     rcx, [FromPath]
        add     rcx, rax
        mov     byte [rcx], '/'
        inc     rcx
        mov     rdx, rsi
        call    str_copy
        lea     rcx, [ToPath]           ; ToPath = ToFull, or ToFull/name
        lea     rdx, [ToFull]
        call    str_copy
        cmp     byte [ToFolder], 0
        je      .paths
        lea     rcx, [ToPath]
        add     rcx, rax
        cmp     byte [rcx - 1], '/'     ; (the top "/" already ends in /)
        je      .add
        mov     byte [rcx], '/'
        inc     rcx
.add:
        mov     rdx, rsi
        call    str_copy
.paths:
        ; The same volume? Compare the volume names: up to the second /.
        lea     rcx, [FromPath + 1]
        lea     rdx, [ToPath + 1]
.same:
        mov     al, [rcx]
        cmp     al, [rdx]
        jne     .other_volume
        inc     rcx
        inc     rdx
        cmp     al, '/'
        je      .same_volume
        test    al, al
        jnz     .same
.same_volume:
        dos     DOS_RENAME, addr FromPath, addr ToPath  ; just move the entry
        jc      .error
        jmp     .done
.other_volume:
        call    copy_across             ; copy it, then delete the original
        jc      .error
.done:
        clc
        jmp     .out
.error:
        mov     ecx, eax
        mov     rdx, rsi
        call    show_error
        mov     byte [Failed], 1
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; copy_across: move FromPath to ToPath on another volume: copy it, then
; delete the original. Carry set with an error code.
; ---------------------------------------------------------------------------
copy_across:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        dos     DOS_FILEINFO, addr FromPath, addr Info
        jc      .out
        test    qword [Info + FI.Attr], FILE_DIRECTORY
        jz      .not_folder
        mov     eax, ERR_IS_FOLDER      ; folders stay on their volume
        jmp     .fail
.not_folder:
        test    qword [Info + FI.Attr], FILE_READ_ONLY
        jz      .unlocked
        mov     eax, ERR_LOCKED         ; it couldn't be deleted afterwards
        jmp     .fail
.unlocked:
        dos     DOS_FILEINFO, addr ToPath, addr Info
        jc      .free
        mov     eax, ERR_EXISTS         ; never replace a file that's there
        jmp     .fail
.free:
        dos     DOS_OPEN, addr FromPath, OPEN_READ
        jc      .out
        mov     rbx, rax                ; RBX = from
        dos     DOS_CREATE, addr ToPath
        jc      .close_from
        mov     rsi, rax                ; RSI = to
.copy:
        dos     DOS_READ, rbx, addr Buf, BUF_SIZE
        jc      .copy_failed
        test    rax, rax
        jz      .copied
        mov     rdi, rax
        dos     DOS_WRITE, rsi, addr Buf, rdi
        jc      .copy_failed
        jmp     .copy
.copy_failed:
        mov     rdi, rax                ; don't leave half a file behind
        dos     DOS_CLOSE, rsi
        dos     DOS_DELETE, addr ToPath
        dos     DOS_CLOSE, rbx
        mov     rax, rdi
        jmp     .fail
.copied:
        dos     DOS_CLOSE, rsi
        dos     DOS_CLOSE, rbx
        dos     DOS_DELETE, addr FromPath
        jmp     .out                    ; (its carry flag is ours)
.close_from:
        mov     rdi, rax
        dos     DOS_CLOSE, rbx
        mov     rax, rdi
.fail:
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; real_name: find Pattern in FromDir and copy the name as the folder
; really spells it back into Pattern, so that a file moved into a folder
; keeps its own name ("move letter.txt OLD" mustn't rename LETTER.TXT to
; letter.txt). If it isn't there, Pattern is left alone.
real_name:
        push    rbx
        sub     rsp, 32
        dos     DOS_OPENDIR, addr FromDir
        jc      .out
        mov     rbx, rax
.next:
        dos     DOS_READDIR, rbx, addr DirEnt
        jc      .close
        lea     rcx, [Pattern]
        lea     rdx, [DirEnt + FI.Name]
        call    str_compare             ; (any case)
        test    eax, eax
        jnz     .next
        lea     rcx, [Pattern]
        lea     rdx, [DirEnt + FI.Name]
        call    str_copy
.close:
        dos     DOS_CLOSE, rbx
.out:
        add     rsp, 32
        pop     rbx
        ret

; last_slash: RCX = a string. Returns RAX = its last /.
last_slash:
        mov     rax, rcx
.next:
        cmp     byte [rcx], 0
        je      .done
        cmp     byte [rcx], '/'
        jne     .not
        mov     rax, rcx
.not:
        inc     rcx
        jmp     .next
.done:
        ret

LIST_SIZE       = 1024 * 1024           ; (4,096 of the longest names)
BUF_SIZE        = 32768

t_help  db      'MOVE from to', 10
        db      'Moves files to another folder or volume. "from" may use', 10
        db      'wildcards; then "to" must be a folder. Within a volume,', 10
        db      'MOVE can also move a whole folder.', 10, 0
t_needtwo db    'MOVE needs two names: MOVE from to. Type MOVE -? for help.', 10, 0
t_toomany db    'MOVE takes only two names. Type MOVE -? for help.', 10, 0
t_indent db     '  ', 0
t_moved db      ' files moved.', 10, 0
t_fulllist db   'Too many files match. Nothing was moved.', 10, 0
Wild    db      0
ToFolder db     0
Failed  db      0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Buffers: reserved space at the very end takes no room in the file
; (the loader clears it).
Arg     rb      LINE_MAX + 1
FromArg rb      LINE_MAX + 1
ToArg   rb      LINE_MAX + 1
Pattern rb      PATH_MAX + 1
FromDir rb      PATH_MAX + 1
ToFull  rb      PATH_MAX + 1
FromPath rb     PATH_MAX + 260
ToPath  rb      PATH_MAX + 260
Info    rb      FI_SIZE
DirEnt   rb      DIRENT_SIZE
Buf     rb      BUF_SIZE
