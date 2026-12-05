; ===========================================================================
; SP-DOS - command\catalog.asm
;
; Chapter 14: CAT, CATALOG and CREATE.
;
;   CAT [path]       names only, in columns; folders end in /
;   CATALOG [path]   one line per entry: name, type, size, modified,
;                    created; then how many files and folders, the bytes
;                    they hold, and the space left on the volume
;   CREATE folder    make a folder
;
; As in ProDOS, a * before a name in CATALOG means the file is locked.
; CAT / and CATALOG / list the volumes.
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; put_padded: print the string at RCX, then spaces to make it RDX wide
; (always at least one space).
; ---------------------------------------------------------------------------
put_padded:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        mov     rbx, rdx
        dos     DOS_PUTS, rsi
        mov     rcx, rsi
        call    str_len
        sub     rbx, rax
.pad:
        dos     DOS_PUTC, ' '
        dec     rbx
        jg      .pad
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; put_right: print the number RCX with commas, right-aligned in RDX
; columns.
; ---------------------------------------------------------------------------
put_right:
        push    rbx
        sub     rsp, 32
        mov     rbx, rdx
        lea     rdx, [NumText]
        mov     r8d, 1
        call    num_to_dec
        sub     rbx, rax
.pad:
        test    rbx, rbx
        jle     .num
        dos     DOS_PUTC, ' '
        dec     rbx
        jmp     .pad
.num:
        dos     DOS_PUTS, addr NumText
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; put_stamp: print a packed date (ECX) and time (EDX) as 2026-11-27 14:05.
; ---------------------------------------------------------------------------
put_stamp:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     ebx, ecx
        mov     esi, edx
        test    ebx, ebx
        jnz     .known
        dos     DOS_PUTS, addr t_nodate
        jmp     .out
.known:
        mov     ecx, ebx
        shr     ecx, 16                 ; year
        dos     DOS_PUTDEC, rcx, 0
        dos     DOS_PUTC, '-'
        movzx   ecx, bh                 ; month
        call    put_two
        dos     DOS_PUTC, '-'
        movzx   ecx, bl                 ; day
        call    put_two
        dos     DOS_PUTC, ' '
        mov     ecx, esi
        shr     ecx, 16                 ; hour
        call    put_two
        dos     DOS_PUTC, ':'
        mov     ecx, esi
        shr     ecx, 8
        and     ecx, 0xFF               ; minute
        call    put_two
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; put_two: print ECX (0-99) as two digits.
put_two:
        push    rbx
        sub     rsp, 32
        mov     ebx, ecx
        cmp     ebx, 10
        jae     .two
        dos     DOS_PUTC, '0'
.two:
        dos     DOS_PUTDEC, rbx, 0
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; catalog_path: RCX = the words, RDX = how many. Resolve word 1 (or "."
; if there isn't one) into CatPath. Carry set (error reported) on failure.
; ---------------------------------------------------------------------------
catalog_path:
        push    rbx
        sub     rsp, 32
        lea     rbx, [w_here]
        cmp     rdx, 2
        jb      .resolve
        mov     rbx, [rcx + 8]
.resolve:
        dos     DOS_RESOLVE, rbx, addr CatPath, 0
        jnc     .out
        mov     rcx, rax
        mov     rdx, rbx
        call    cmd_error
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; open_catalog: open CatPath as a folder. Returns RAX = the handle; on
; failure the error is reported and carry is set.
; ---------------------------------------------------------------------------
open_catalog:
        sub     rsp, 40
        dos     DOS_OPENDIR, addr CatPath
        jnc     .out
        mov     rcx, rax
        lea     rdx, [CatPath]
        call    cmd_error
        stc
.out:
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; list_volumes: for CAT / and CATALOG /: one line per volume.
; ---------------------------------------------------------------------------
list_volumes:
        push    rbx
        push    rsi
        sub     rsp, 40
        xor     ebx, ebx
.next:
        dos     DOS_VOLUME, rbx
        jc      .done
        mov     rsi, rax                ; RSI = its name (calls change RCX)
        dos     DOS_PUTC, '/'
        dos     DOS_PUTS, rsi
        dos     DOS_PUTS, addr t_slashnl
        inc     rbx
        jmp     .next
.done:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; @book-begin cat
; ---------------------------------------------------------------------------
; CAT [path]: the names, in columns 16 characters wide.
; ---------------------------------------------------------------------------
cmd_cat:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rax, rcx
        mov     rcx, rdx
        mov     rdx, rax
        call    catalog_path
        jc      .out
        cmp     word [CatPath], '/'     ; the top: list the volumes
        jne     .folder
        call    list_volumes
        jmp     .out
.folder:
        call    open_catalog
        jc      .out
        mov     rbx, rax                ; RBX = the folder's handle
        dos     DOS_SCREEN              ; RAX = columns on the screen
        xor     edx, edx
        mov     ecx, 16
        div     rcx
        mov     r12, rax                ; R12 = names per line
        xor     edi, edi                ; RDI = names on this line so far
        xor     esi, esi                ; RSI = names in all
.entry:
        dos     DOS_READDIR, rbx, addr CatEntry
        jc      .end
        inc     rsi
        lea     rcx, [CatEntry + FI.Name]  ; the name, plus / for a folder
        lea     rdx, [CatName]
        xchg    rcx, rdx
        call    str_copy
        test    qword [CatEntry + FI.Attr], FILE_DIRECTORY
        jz      .show
        lea     rcx, [CatName]
        mov     word [rcx + rax], '/'
.show:
        lea     rcx, [CatName]
        mov     edx, 16
        call    put_padded
        inc     rdi
        cmp     rdi, r12
        jb      .entry
        dos     DOS_PUTC, 10            ; the line is full
        xor     edi, edi
        jmp     .entry
.end:
        test    rdi, rdi                ; finish a part-filled line
        jz      .closed
        dos     DOS_PUTC, 10
.closed:
        test    rsi, rsi
        jnz     .close
        dos     DOS_PUTS, addr t_empty
.close:
        dos     DOS_CLOSE, rbx
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin catalog
; ---------------------------------------------------------------------------
; CATALOG [path]: one line per entry, then a summary.
; ---------------------------------------------------------------------------
cmd_catalog:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rax, rcx
        mov     rcx, rdx
        mov     rdx, rax
        call    catalog_path
        jc      .out
        cmp     word [CatPath], '/'
        jne     .folder
        call    list_volumes
        jmp     .out
.folder:
        call    open_catalog
        jc      .out
        mov     rbx, rax                ; RBX = the folder's handle
        dos     DOS_PUTS, addr CatPath
        dos     DOS_PUTS, addr t_slashnl
        dos     DOS_PUTS, addr t_heading
        xor     esi, esi                ; RSI = files
        xor     edi, edi                ; RDI = folders
        xor     r12d, r12d              ; R12 = bytes in the files
.entry:
        dos     DOS_READDIR, rbx, addr CatEntry
        jc      .summary
        mov     cl, ' '                 ; * for a locked file
        test    qword [CatEntry + FI.Attr], FILE_READ_ONLY
        jz      .lock
        mov     cl, '*'
.lock:
        dos     DOS_PUTC, rcx
        lea     rcx, [CatName]
        lea     rdx, [CatEntry + FI.Name]
        call    str_copy                ; RAX = its length
        lea     rcx, [CatName]
        cmp     rax, 24                 ; too long for its column?
        jb      .name
        mov     dword [rcx + 20], '...' ; cut it short (and end it with a 0)
.name:
        mov     edx, 24
        call    put_padded
        test    qword [CatEntry + FI.Attr], FILE_DIRECTORY
        jz      .file
        inc     rdi
        lea     rcx, [t_dir]
        mov     edx, 6
        call    put_padded
        dos     DOS_PUTS, addr t_nosize
        jmp     .dates
.file:
        inc     rsi
        add     r12, qword [CatEntry + FI.Size]
        call    extension               ; RAX = the type: the extension
        mov     rcx, rax
        mov     edx, 6
        call    put_padded
        mov     rcx, qword [CatEntry + FI.Size]
        mov     edx, 11
        call    put_right
.dates:
        dos     DOS_PUTS, addr t_twospaces
        mov     ecx, dword [CatEntry + FI.MDate]
        mov     edx, dword [CatEntry + FI.MTime]
        call    put_stamp
        dos     DOS_PUTS, addr t_twospaces
        mov     ecx, dword [CatEntry + FI.CDate]
        mov     edx, dword [CatEntry + FI.CTime]
        call    put_stamp
        dos     DOS_PUTC, 10
        jmp     .entry

.summary:
        dos     DOS_CLOSE, rbx
        dos     DOS_PUTC, 10
        dos     DOS_PUTC, ' '
        dos     DOS_PUTDEC, rsi, 1
        lea     rcx, [t_files]
        cmp     rsi, 1
        jne     .files
        lea     rcx, [t_file]
.files:
        dos     DOS_PUTS, rcx
        dos     DOS_PUTDEC, rdi, 1
        lea     rcx, [t_folders]
        cmp     rdi, 1
        jne     .folders
        lea     rcx, [t_folder1]
.folders:
        dos     DOS_PUTS, rcx
        dos     DOS_PUTDEC, r12, 1
        dos     DOS_PUTS, addr t_bytes
        call    free_space              ; RAX = bytes free on this volume
        jc      .no_free
        mov     r13, rax
        shr     r13, 20
        dos     DOS_PUTDEC, r13, 1
        dos     DOS_PUTS, addr t_mbonvol
.no_free:
        dos     DOS_PUTC, 10
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; extension: Returns RAX = the type to show for CatEntry's name: what follows
; its last dot, in upper case (up to 4 characters), or "" if none.
; ---------------------------------------------------------------------------
extension:
        push    rbx
        sub     rsp, 32
        lea     rcx, [CatEntry + FI.Name]
        xor     ebx, ebx                ; RBX = just past the last dot
        xor     edx, edx
.scan:
        mov     al, [rcx + rdx]
        test    al, al
        jz      .scanned
        inc     rdx
        cmp     al, '.'
        jne     .scan
        mov     rbx, rdx
        jmp     .scan
.scanned:
        mov     byte [TypeText], 0
        test    rbx, rbx
        jz      .out
        lea     rdx, [rcx + rbx]
        lea     r9, [TypeText]          ; (LEA first: a label plus a register
        xor     ecx, ecx                ;  can't be RIP-relative)
.copy:
        cmp     ecx, 4
        jae     .end
        mov     al, [rdx + rcx]
        test    al, al
        jz      .end
        push    rcx
        push    rdx
        mov     cl, al
        call    char_upper
        pop     rdx
        pop     rcx
        mov     [r9 + rcx], al
        inc     ecx
        jmp     .copy
.end:
        mov     byte [r9 + rcx], 0
.out:
        lea     rax, [TypeText]
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; free_space: Returns RAX = the free space on CatPath's volume (carry set
; if it can't be found).
; ---------------------------------------------------------------------------
free_space:
        push    rbx
        push    rsi
        sub     rsp, 40
        lea     rsi, [CatPath + 1]      ; copy the volume's name out of the path
        lea     rbx, [VolText]
.copy:
        mov     al, [rsi]
        test    al, al
        jz      .copied
        cmp     al, '/'
        je      .copied
        mov     [rbx], al
        inc     rsi
        inc     rbx
        jmp     .copy
.copied:
        mov     byte [rbx], 0
        xor     ebx, ebx
.next:
        dos     DOS_VOLUME, rbx
        jc      .out
        mov     rcx, rax
        lea     rdx, [VolText]
        call    str_compare
        test    eax, eax
        jz      .found
        inc     rbx
        jmp     .next
.found:
        dos     DOS_VOLSPACE, rbx       ; RDX = free
        jc      .out
        mov     rax, rdx
        clc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; CREATE folder: make a folder.
; ---------------------------------------------------------------------------
cmd_create:
        push    rbx
        sub     rsp, 32
        cmp     rcx, 2
        jae     .make
        lea     rcx, [n_create]
        call    need_name
        jmp     .out
.make:
        mov     rbx, [rdx + 8]
        dos     DOS_MKDIR, rbx
        jnc     .out
        mov     rcx, rax
        mov     rdx, rbx
        call    cmd_error
.out:
        add     rsp, 32
        pop     rbx
        ret

section '.data' data readable writeable

CatPath         rb      PATH_MAX + 1
CatName         rb      260
CatEntry           rb      DIRENT_SIZE
NumText         rb      32
TypeText        rb      8
VolText         rb      64

w_here     db '.', 0
n_cat      db 'CAT', 0
n_catalog  db 'CATALOG', 0
n_create   db 'CREATE', 0
s_cat      db 'List the names in a folder', 0
s_catalog  db 'List a folder in full: types, sizes and dates', 0
s_create   db 'Make a folder', 0
h_cat      db 'CAT [path]', 10
           db '  Lists the names in a folder (the working prefix, if no path is', 10
           db '  given), in columns. Folders end in /. CAT / lists the volumes.', 10
           db '  Example: CAT */SPDOS', 10, 0
h_catalog  db 'CATALOG [path]', 10
           db '  Lists a folder in full: each name with its type, size, and the', 10
           db '  dates it was changed and made. A * before a name means the file', 10
           db '  is locked. Then the number of files and folders, the bytes they', 10
           db '  hold, and the space left on the volume.', 10
           db '  Example: CATALOG /DATADISK/LETTERS', 10, 0
h_create   db 'CREATE folder', 10
           db '  Makes a folder.', 10
           db '  Example: CREATE LETTERS', 10, 0
t_slashnl  db '/', 10, 0
t_empty    db '(empty)', 10, 0
t_heading  db 10, ' NAME                    TYPE         SIZE  MODIFIED          CREATED', 10, 0
t_dir      db 'DIR', 0
t_nosize   db '          -', 0
t_twospaces db '  ', 0
t_nodate   db '                ', 0
t_file     db ' file, ', 0
t_files    db ' files, ', 0
t_folder1  db ' folder: ', 0
t_folders  db ' folders: ', 0
t_bytes    db ' bytes in files, ', 0
t_mbonvol   db ' MB free on the volume', 0
