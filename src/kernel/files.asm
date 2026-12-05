; ===========================================================================
; SP-DOS - kernel\files.asm
;
; Chapter 13: files, through the firmware.
;
; A program refers to an open file by a small number, its *handle*, as in
; MS-DOS. The kernel keeps a table that says what each handle is:
;
;   0  the keyboard      (standard input)
;   1  the screen        (standard output)
;   2  the screen        (standard error)
;   3 to 15              files the program opens
;
; Reading and writing work the same way whatever a handle is, so a program
; that writes to handle 1 doesn't care whether that's the screen or (once
; chapter 16 adds redirection) a file.
;
;   file_open       open a file to read or write       (DOS_OPEN)
;   file_create     create a file, or empty one        (DOS_CREATE)
;   file_close      close a handle                     (DOS_CLOSE)
;   file_read       read bytes                         (DOS_READ)
;   file_write      write bytes                        (DOS_WRITE)
;   file_seek       move to a position                 (DOS_SEEK)
;   file_info       a file's size, attributes, dates   (DOS_FILEINFO)
;   file_flush      write everything out               (DOS_FLUSH)
; ===========================================================================

HANDLE_MAX      = 16
H.Kind          = 0                     ; what the handle is (KIND_...)
H.File          = 8                     ; the firmware's open file
H_SIZE          = 16
KIND_FREE       = 0
KIND_CONSOLE    = 1
KIND_FILE       = 2
KIND_FOLDER     = 3                     ; (chapter 14)
                                        ; (SP-DOS's file information record,
                                        ; FI.Size and the rest, is in dos.inc:
                                        ; programs use it too)

section '.text' code executable readable

; ---------------------------------------------------------------------------
; files_init: handles 0, 1 and 2 are the console; the rest are free.
; ---------------------------------------------------------------------------
files_init:
        lea     rax, [FileHandles]
        mov     qword [rax + 0 * H_SIZE + H.Kind], KIND_CONSOLE
        mov     qword [rax + 1 * H_SIZE + H.Kind], KIND_CONSOLE
        mov     qword [rax + 2 * H_SIZE + H.Kind], KIND_CONSOLE
        ret

; ---------------------------------------------------------------------------
; handle_addr: RCX = a handle. Returns RAX = its entry in the table.
; Carry set (ERR_BAD_HANDLE) if it's out of range or not open.
; ---------------------------------------------------------------------------
handle_addr:
        cmp     rcx, HANDLE_MAX
        jae     .bad
        imul    rax, rcx, H_SIZE
        lea     rdx, [FileHandles]
        add     rax, rdx
        cmp     qword [rax + H.Kind], KIND_FREE
        je      .bad
        clc
        ret
.bad:
        mov     eax, ERR_BAD_HANDLE
        stc
        ret

; ---------------------------------------------------------------------------
; handle_free: Returns RAX = a free handle number. Carry set
; (ERR_TOO_MANY_OPEN) if none is free.
; ---------------------------------------------------------------------------
handle_free:
        lea     rdx, [FileHandles]
        mov     eax, 3                  ; 0-2 are always the console
.next:
        cmp     eax, HANDLE_MAX
        jae     .none
        imul    rcx, rax, H_SIZE
        cmp     qword [rdx + rcx + H.Kind], KIND_FREE
        je      .found
        inc     eax
        jmp     .next
.found:
        lea     rcx, [HandleOwner]      ; it will belong to the program
        mov     r8, [ProgLevel]         ; running now (chapter 17)
        mov     [rcx + rax], r8b
        clc
        ret
.none:
        mov     eax, ERR_TOO_MANY_OPEN
        stc
        ret

; @book-begin openpath
; ---------------------------------------------------------------------------
; open_path: open a file or folder by pathname, through the firmware.
;   RCX = a pathname (any kind: full, partial, with a designator)
;   RDX = firmware mode (FILE_MODE_READ, + WRITE, + CREATE)
;   R8  = attributes, if creating
;   Returns RAX = the firmware's open file. Carry set with an error.
;
; Three steps: make the pathname full (path_resolve), split it into a
; volume and the firmware's \ path (path_to_fw), then ask the firmware to
; open that path, starting from the volume's top folder.
; ---------------------------------------------------------------------------
open_path:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rdx                ; RBX = mode
        mov     rsi, r8                 ; RSI = attributes
        lea     rdx, [OpenFull]
        xor     r8d, r8d
        call    path_resolve
        jc      .out
        lea     rcx, [OpenFull]
        cmp     word [rcx], '/'         ; the top isn't something to open
        je      .is_top
        lea     rdx, [OpenFw]
        call    path_to_fw
        jc      .missing
        test    ebx, FILE_MODE_WRITE    ; to write on one of the PC's own
        jz      .open                   ; disks, GUARD has to be off
        cmp     qword [Guard], 0        ; (chapter 25)
        je      .open
        test    qword [rax + VOL.Flags], VOL_INTERNAL
        jz      .open
        mov     eax, ERR_GUARDED
        stc
        jmp     .out
.open:
        mov     rcx, [rax + VOL.Root]
        lea     rdx, [OpenFw]
        mov     r8, rbx
        mov     r9, rsi
        call    fw_open
        jmp     .out
.is_top:
        mov     eax, ERR_IS_FOLDER
        stc
        jmp     .out
.missing:
        mov     eax, ERR_PATH_NOT_FOUND
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; is_folder: RCX = a firmware open file. Carry clear and RAX = 1 if it's a
; folder, RAX = 0 if not. (Uses FileInfoRec.)
; ---------------------------------------------------------------------------
is_folder:
        sub     rsp, 40
        lea     rdx, [FileInfoRec]
        mov     r8d, FILEINFO_MAX
        call    fw_file_info
        jc      .out
        xor     eax, eax
        test    qword [FileInfoRec + FILE_INFO.Attribute], FILE_DIRECTORY
        jz      .out
        inc     eax
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

; @book-begin fileopen
; ---------------------------------------------------------------------------
; file_open: RCX = a pathname, RDX = OPEN_READ, OPEN_WRITE or both.
; Returns RAX = a handle. Carry set with an error: ERR_NOT_FOUND,
; ERR_IS_FOLDER, ERR_TOO_MANY_OPEN, ...
; ---------------------------------------------------------------------------
file_open:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        mov     ebx, FILE_MODE_READ     ; the firmware always needs READ
        test    edx, OPEN_WRITE
        jz      .mode
        or      ebx, FILE_MODE_WRITE
.mode:
        call    handle_free
        jc      .out
        mov     rdi, rax                ; RDI = the handle we'll use
        mov     rcx, rsi
        mov     rdx, rbx
        xor     r8d, r8d
        call    open_path
        jc      .out
        mov     rsi, rax                ; RSI = the firmware's open file
        mov     rcx, rsi
        call    is_folder
        jc      .fail
        test    eax, eax
        jz      .file
        mov     eax, ERR_IS_FOLDER
.fail:
        mov     rbx, rax
        mov     rcx, rsi
        call    fw_close
        mov     rax, rbx
        stc
        jmp     .out
.file:
        imul    rax, rdi, H_SIZE
        lea     rcx, [FileHandles]
        mov     qword [rcx + rax + H.Kind], KIND_FILE
        mov     [rcx + rax + H.File], rsi
        mov     rax, rdi
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; file_create: RCX = a pathname. Creates the file (or, if it's already
; there, empties it) and opens it for writing. Returns RAX = a handle.
; ---------------------------------------------------------------------------
file_create:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        call    handle_free
        jc      .out
        mov     rdi, rax
        mov     rcx, rsi
        mov     rdx, FILE_MODE_READ + FILE_MODE_WRITE + FILE_MODE_CREATE
        xor     r8d, r8d
        call    open_path
        jc      .out
        mov     rsi, rax
        mov     rcx, rsi
        call    is_folder               ; (also reads FileInfoRec)
        jc      .fail
        test    eax, eax
        jz      .empty
        mov     eax, ERR_IS_FOLDER
.fail:
        mov     rbx, rax
        mov     rcx, rsi
        call    fw_close
        mov     rax, rbx
        stc
        jmp     .out
.empty:
        ; An existing file keeps its contents when opened, so set its size
        ; to 0: change FileSize in its info record and hand it back.
        cmp     qword [FileInfoRec + FILE_INFO.FileSize], 0
        je      .store
        mov     qword [FileInfoRec + FILE_INFO.FileSize], 0
        mov     rcx, rsi
        lea     rdx, [FileInfoGuid]
        mov     r8, qword [FileInfoRec + FILE_INFO.Size]
        lea     r9, [FileInfoRec]
        call    fw_set_info
        jc      .fail
.store:
        imul    rax, rdi, H_SIZE
        lea     rcx, [FileHandles]
        mov     qword [rcx + rax + H.Kind], KIND_FILE
        mov     [rcx + rax + H.File], rsi
        mov     rax, rdi
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; file_close: RCX = a handle. (Closing 0, 1 or 2 does nothing.)
; ---------------------------------------------------------------------------
file_close:
        push    rbx
        sub     rsp, 32
        call    handle_addr
        jc      .out
        mov     rbx, rax
        cmp     qword [rbx + H.Kind], KIND_CONSOLE
        je      .ok
        mov     rcx, [rbx + H.File]
        call    fw_close
        mov     qword [rbx + H.Kind], KIND_FREE
.ok:
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; @book-begin readwrite
; ---------------------------------------------------------------------------
; file_read: RCX = handle, RDX = buffer, R8 = bytes wanted.
;   Returns RAX = bytes read; 0 means the end of the file. For the
;   keyboard (handle 0), reads one line, and adds a line feed.
; file_write: RCX = handle, RDX = the bytes, R8 = how many.
;   Returns RAX = bytes written.
; ---------------------------------------------------------------------------
file_read:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rdx
        mov     rbx, r8
        call    handle_addr
        jc      .out
        cmp     qword [rax + H.Kind], KIND_CONSOLE
        je      .keyboard
        mov     rcx, [rax + H.File]
        mov     rdx, rsi
        mov     r8, rbx
        call    fw_read
        jmp     .out
.keyboard:
        mov     rcx, rsi
        lea     rdx, [rbx - 1]          ; leave room for the line feed
        call    con_readline
        cmp     rax, -1                 ; Ctrl-Z: the end, 0 bytes
        jne     .line
        xor     eax, eax
        clc
        jmp     .out
.line:
        mov     byte [rsi + rax], 10
        inc     rax
        clc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

file_write:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rdx
        mov     rbx, r8
        call    handle_addr
        jc      .out
        cmp     qword [rax + H.Kind], KIND_CONSOLE
        je      .screen
        mov     rcx, [rax + H.File]
        mov     rdx, rsi
        mov     r8, rbx
        call    fw_write
        jmp     .out
.screen:
        mov     rcx, rsi
        mov     rdx, rbx
        call    con_write
        mov     rax, rbx
        clc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; file_seek: RCX = handle, RDX = a distance, R8 = from where: 0 the start,
; 1 the current position, 2 the end. Returns RAX = the new position.
; ---------------------------------------------------------------------------
file_seek:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rdx                ; RSI = distance
        mov     rdi, r8                 ; RDI = from where
        call    handle_addr
        jc      .out
        cmp     qword [rax + H.Kind], KIND_FILE
        jne     .bad
        mov     rbx, [rax + H.File]
        test    rdi, rdi
        jz      .set                    ; from the start: RSI as it is
        cmp     rdi, 1
        jne     .from_end
        mov     rcx, rbx
        call    fw_get_pos
        jc      .out
        add     rsi, rax
        jmp     .set
.from_end:
        mov     rcx, rbx
        lea     rdx, [FileInfoRec]
        mov     r8d, FILEINFO_MAX
        call    fw_file_info
        jc      .out
        add     rsi, qword [FileInfoRec + FILE_INFO.FileSize]
.set:
        mov     rcx, rbx
        mov     rdx, rsi
        call    fw_set_pos
        jc      .out
        mov     rax, rsi
        clc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_HANDLE
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; efi_date / efi_time: RCX = an EFI_TIME. Returns EAX = SP-DOS's packed
; date or time (see kernel\time.asm).
; ---------------------------------------------------------------------------
efi_date:
        movzx   eax, word [rcx + EFI_TIME.Year]
        shl     eax, 16
        mov     ah, [rcx + EFI_TIME.Month]
        mov     al, [rcx + EFI_TIME.Day]
        ret
efi_time:
        movzx   eax, byte [rcx + EFI_TIME.Hour]
        shl     eax, 16
        mov     ah, [rcx + EFI_TIME.Minute]
        mov     al, [rcx + EFI_TIME.Second]
        ret

; ---------------------------------------------------------------------------
; fill_info: copy the firmware's EFI_FILE_INFO at RCX into SP-DOS's file
; information record at RDX.
; ---------------------------------------------------------------------------
fill_info:
        mov     rax, [rcx + FILE_INFO.FileSize]
        mov     [rdx + FI.Size], rax
        mov     rax, [rcx + FILE_INFO.Attribute]
        mov     [rdx + FI.Attr], rax
        mov     r8, rcx
        lea     rcx, [r8 + FILE_INFO.CreateTime]
        call    efi_date
        mov     [rdx + FI.CDate], eax
        call    efi_time
        mov     [rdx + FI.CTime], eax
        lea     rcx, [r8 + FILE_INFO.ModificationTime]
        call    efi_date
        mov     [rdx + FI.MDate], eax
        call    efi_time
        mov     [rdx + FI.MTime], eax
        ret

; ---------------------------------------------------------------------------
; file_info: RCX = a pathname, RDX = a 32-byte record to fill (FI.Size,
; FI.Attr, created and modified dates and times). Works for folders too.
; ---------------------------------------------------------------------------
file_info:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rdx
        mov     edx, FILE_MODE_READ
        xor     r8d, r8d
        call    open_path
        jc      .out
        mov     rbx, rax
        mov     rcx, rbx
        lea     rdx, [FileInfoRec]
        mov     r8d, FILEINFO_MAX
        call    fw_file_info
        setc    byte [rsp + 32]         ; (above the shadow space: ours)
        mov     [rsp + 36], eax
        mov     rcx, rbx
        call    fw_close
        mov     eax, [rsp + 36]
        cmp     byte [rsp + 32], 0
        jne     .fail
        lea     rcx, [FileInfoRec]
        mov     rdx, rsi
        call    fill_info
        clc
        jmp     .out
.fail:
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; file_flush: write out everything waiting in memory, for every open file.
; ---------------------------------------------------------------------------
file_flush:
        push    rbx
        sub     rsp, 32
        xor     ebx, ebx
.next:
        cmp     ebx, HANDLE_MAX
        jae     .done
        imul    rax, rbx, H_SIZE
        lea     rcx, [FileHandles]
        add     rax, rcx
        cmp     qword [rax + H.Kind], KIND_FILE
        jne     .skip
        mov     rcx, [rax + H.File]
        call    fw_flush
.skip:
        inc     ebx
        jmp     .next
.done:
        clc
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; files_close_owned: RCX = a program's level. Close every file (and folder)
; it left open, for when it ends (chapter 17).
; ---------------------------------------------------------------------------
files_close_owned:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        mov     ebx, 3                  ; (0-2 are the console)
.next:
        cmp     ebx, HANDLE_MAX
        jae     .done
        imul    rax, rbx, H_SIZE
        lea     rcx, [FileHandles]
        cmp     qword [rcx + rax + H.Kind], KIND_FREE
        je      .skip
        lea     rcx, [HandleOwner]
        movzx   eax, byte [rcx + rbx]
        cmp     rax, rsi
        jne     .skip
        mov     ecx, ebx
        call    file_close
.skip:
        inc     ebx
        jmp     .next
.done:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

section '.data' data readable writeable

FileHandles     rb      HANDLE_MAX * H_SIZE
HandleOwner     rb      HANDLE_MAX      ; the program each one belongs to
OpenFull        rb      PATH_MAX + 1
OpenFw          rw      PATH_MAX + 1
FILEINFO_MAX    = 1024
FileInfoRec     rb      FILEINFO_MAX

section '.text' code executable readable

; @book-begin readdir
; ---------------------------------------------------------------------------
; file_opendir: RCX = a folder's pathname. Returns RAX = a handle for
; reading its entries with file_readdir. Carry set (ERR_NOT_FOLDER, ...)
; ---------------------------------------------------------------------------
file_opendir:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        call    handle_free
        jc      .out
        mov     rdi, rax
        mov     rcx, rsi
        mov     edx, FILE_MODE_READ
        xor     r8d, r8d
        call    open_path
        jnc     .opened
        cmp     eax, ERR_NOT_FOUND      ; a missing folder is a path problem
        jne     .error
        mov     eax, ERR_PATH_NOT_FOUND
.error:
        stc
        jmp     .out
.opened:
        mov     rsi, rax
        mov     rcx, rsi
        call    is_folder
        jc      .fail
        test    eax, eax
        jnz     .folder
        mov     eax, ERR_NOT_FOLDER
.fail:
        mov     rbx, rax
        mov     rcx, rsi
        call    fw_close
        mov     rax, rbx
        stc
        jmp     .out
.folder:
        imul    rax, rdi, H_SIZE
        lea     rcx, [FileHandles]
        mov     qword [rcx + rax + H.Kind], KIND_FOLDER
        mov     [rcx + rax + H.File], rsi
        mov     rax, rdi
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; file_readdir: RCX = a folder handle, RDX = a DIRENT_SIZE record to fill:
; the 32-byte file information, then the name (8-bit, up to 255
; characters). Carry set with ERR_END_OF_FILE after the last entry.
;
; Reading a folder through the firmware gives one EFI_FILE_INFO at a time;
; a read of 0 bytes means there are no more. The "." and ".." entries FAT
; keeps in every folder are skipped.
; ---------------------------------------------------------------------------
file_readdir:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rdx                ; RSI = the record to fill
        call    handle_addr
        jc      .out
        cmp     qword [rax + H.Kind], KIND_FOLDER
        jne     .bad
        mov     rbx, [rax + H.File]
.next:
        mov     rcx, rbx
        lea     rdx, [DirRec]
        mov     r8d, FILEINFO_MAX
        call    fw_read
        jc      .out
        test    rax, rax
        jz      .end                    ; nothing more in the folder
        lea     rcx, [rsi + FI.Name]    ; the name, as 8-bit text
        lea     rdx, [DirRec + FILE_INFO.FileName]
        mov     r8d, 255
        call    utf16_to_str
        cmp     word [rsi + FI.Name], '.'       ; "." (and its 0)
        je      .next
        cmp     word [rsi + FI.Name], '..'
        jne     .keep
        cmp     byte [rsi + FI.Name + 2], 0     ; ".." exactly
        je      .next
.keep:
        lea     rcx, [DirRec]
        mov     rdx, rsi
        call    fill_info
        clc
        jmp     .out
.end:
        mov     eax, ERR_END_OF_FILE
        stc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_HANDLE
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; file_mkdir: RCX = a pathname. Creates a folder there. Carry set with
; ERR_EXISTS if something already has that name.
; ---------------------------------------------------------------------------
file_mkdir:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        mov     edx, FILE_MODE_READ     ; is something already there?
        xor     r8d, r8d
        call    open_path
        jc      .absent
        mov     rcx, rax
        call    fw_close
        mov     eax, ERR_EXISTS
        stc
        jmp     .out
.absent:
        cmp     eax, ERR_NOT_FOUND      ; any other error is a real problem
        jne     .fail
        mov     rcx, rbx
        mov     rdx, FILE_MODE_READ + FILE_MODE_WRITE + FILE_MODE_CREATE
        mov     r8d, FILE_DIRECTORY
        call    open_path
        jc      .out
        mov     rcx, rax
        call    fw_close
        clc
        jmp     .out
.fail:
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

section '.data' data readable writeable

DirRec          rb      FILEINFO_MAX

section '.text' code executable readable

; ---------------------------------------------------------------------------
; open_info: RCX = a pathname, RDX = firmware mode. Opens it and reads its
; EFI_FILE_INFO into FileInfoRec. Returns RAX = the open file. Carry set
; (nothing left open) on failure.
; ---------------------------------------------------------------------------
open_info:
        push    rbx
        sub     rsp, 48
        xor     r8d, r8d
        call    open_path
        jc      .out
        mov     rbx, rax
        mov     rcx, rbx
        lea     rdx, [FileInfoRec]
        mov     r8d, FILEINFO_MAX
        call    fw_file_info
        jnc     .ok
        mov     [rsp + 40], rax
        mov     rcx, rbx
        call    fw_close
        mov     rax, [rsp + 40]
        stc
        jmp     .out
.ok:
        mov     rax, rbx
.out:
        lea     rsp, [rsp + 48]
        pop     rbx
        ret

; @book-begin delete
; ---------------------------------------------------------------------------
; file_delete: RCX = a pathname. Deletes a file, or a folder if it's empty.
; Carry set: ERR_LOCKED for a locked file, ERR_NOT_EMPTY for a folder that
; still holds something, ...
; ---------------------------------------------------------------------------
file_delete:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        mov     edx, FILE_MODE_READ     ; look before deleting
        call    open_info
        jc      .out
        mov     rbx, rax
        test    qword [FileInfoRec + FILE_INFO.Attribute], FILE_READ_ONLY
        jnz     .locked
        test    qword [FileInfoRec + FILE_INFO.Attribute], FILE_DIRECTORY
        jz      .reopen
        ; A folder: is anything in it besides "." and ".."?
.entry:
        mov     rcx, rbx
        lea     rdx, [DirRec]
        mov     r8d, FILEINFO_MAX
        call    fw_read
        jc      .close_fail
        test    rax, rax
        jz      .reopen                 ; nothing else: it's empty
        cmp     dword [DirRec + FILE_INFO.FileName], '.'    ; "." (16-bit)
        je      .entry
        cmp     dword [DirRec + FILE_INFO.FileName], 0x002E002E
        jne     .not_empty
        cmp     word [DirRec + FILE_INFO.FileName + 4], 0   ; ".."
        je      .entry
.not_empty:
        mov     eax, ERR_NOT_EMPTY
        jmp     .close_fail
.locked:
        mov     eax, ERR_LOCKED
.close_fail:
        mov     [rsp + 32], rax
        mov     rcx, rbx
        call    fw_close
        mov     rax, [rsp + 32]
        stc
        jmp     .out
.reopen:
        ; Deleting needs the file open for writing.
        mov     rcx, rbx
        call    fw_close
        mov     rcx, rsi
        mov     rdx, FILE_MODE_READ + FILE_MODE_WRITE
        xor     r8d, r8d
        call    open_path
        jc      .out
        mov     rcx, rax
        call    fw_delete               ; (this closes it too)
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; file_setattr: RCX = a pathname, RDX = attributes to turn on, R8 =
; attributes to turn off (FILE_READ_ONLY for LOCK and UNLOCK).
; ---------------------------------------------------------------------------
file_setattr:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48                 ; shadow space + two locals
        mov     rsi, rdx
        mov     rdi, r8
        mov     edx, FILE_MODE_READ
        call    open_info
        jc      .out
        mov     rbx, rax
        mov     rax, qword [FileInfoRec + FILE_INFO.Attribute]
        or      rax, rsi
        not     rdi
        and     rax, rdi
        mov     qword [FileInfoRec + FILE_INFO.Attribute], rax
        mov     rcx, rbx
        lea     rdx, [FileInfoGuid]
        mov     r8, qword [FileInfoRec + FILE_INFO.Size]
        lea     r9, [FileInfoRec]
        call    fw_set_info
        setc    byte [rsp + 40]         ; remember whether it failed...
        mov     [rsp + 32], rax         ; ...and the error
        mov     rcx, rbx
        call    fw_close
        mov     rax, [rsp + 32]
        cmp     byte [rsp + 40], 0
        je      .ok
        stc
        jmp     .out
.ok:
        clc
.out:
        lea     rsp, [rsp + 48]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; @book-begin rename
; ---------------------------------------------------------------------------
; file_rename: RCX = a pathname, RDX = the new name.
;   A file or folder: the new name is just a name (no /), in the same
;   folder. A volume (RCX like /UNNAMED.1): the new name is /NEWNAME, and
;   the volume's FAT label is changed.
;   Chapter 18: if the new name has a / in it, it's a pathname on the same
;   volume, and the file or folder moves there (this is how MOVE works).
;   Carry set: ERR_EXISTS, ERR_LOCKED, ERR_BAD_NAME, ERR_OTHER_VOLUME...
;
; The firmware renames a file when its info record comes back with a
; different FileName: read the record, put the new name in, write it back.
; A FileName starting with \ is a whole path from the volume's top folder,
; and then the firmware moves the file into that folder too.
; ---------------------------------------------------------------------------
file_rename:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx                ; RSI = old
        mov     rdi, rdx                ; RDI = new
        lea     rdx, [RenFull]
        xor     r8d, r8d
        call    path_resolve
        jc      .out
        ; Is it a volume: "/NAME" with no second "/"?
        lea     rcx, [RenFull + 1]
.vol_scan:
        mov     al, [rcx]
        test    al, al
        jz      .volume
        cmp     al, '/'
        je      .file
        inc     rcx
        jmp     .vol_scan

.volume:
        cmp     word [RenFull], '/'     ; the top itself: no
        je      .bad_name
        cmp     byte [rdi], '/'         ; the new name must be /NAME too
        jne     .bad_name
        lea     rcx, [rdi + 1]
        lea     rdx, [RenFull]
        call    vol_relabel
        jmp     .out

.file:
        ; The new name: one name, no / (it stays in the same folder), or
        ; a pathname (it moves).
        xor     r12d, r12d              ; R12 = 1 when moving
        mov     rcx, rdi
.check:
        mov     al, [rcx]
        test    al, al
        jz      .checked
        cmp     al, '/'
        je      .move
        inc     rcx
        jmp     .check
.move:
        mov     r12d, 1
        mov     rcx, rdi
        lea     rdx, [RenNew]
        xor     r8d, r8d
        call    path_resolve
        jc      .out
        lea     rcx, [RenFull + 1]      ; the same volume? Compare the names
        lea     rdx, [RenNew + 1]       ; up to the second /
.same:
        mov     al, [rcx]
        cmp     al, [rdx]
        jne     .other_volume
        test    al, al
        jz      .bad_name               ; (only a volume: not a place for a file)
        inc     rcx
        inc     rdx
        cmp     al, '/'
        jne     .same
        cmp     byte [rdx], 0
        je      .bad_name
        jmp     .exists
.checked:
        cmp     byte [rdi], 0
        je      .bad_name
        ; Build the new full pathname: the old one's folder + the new name.
        lea     rcx, [RenNew]
        lea     rdx, [RenFull]
        call    str_copy
        lea     rcx, [RenNew + rax]
.back:
        dec     rcx
        cmp     byte [rcx], '/'
        jne     .back
        inc     rcx
        mov     rdx, rdi
        call    str_copy
.exists:
        ; Something already called that?
        lea     rcx, [RenNew]
        mov     edx, FILE_MODE_READ
        call    open_info
        jc      .free
        mov     rcx, rax
        call    fw_close
        mov     eax, ERR_EXISTS
        stc
        jmp     .out
.free:
        cmp     eax, ERR_NOT_FOUND
        jne     .fail
        ; Check it isn't locked first: the firmware won't even open a
        ; locked file for writing, and would only say "access denied".
        lea     rcx, [RenFull]
        mov     edx, FILE_MODE_READ
        call    open_info
        jc      .out
        mov     rcx, rax
        call    fw_close
        test    qword [FileInfoRec + FILE_INFO.Attribute], FILE_READ_ONLY
        jz      .unlocked
        mov     eax, ERR_LOCKED
        stc
        jmp     .out
.unlocked:
        ; Open it for writing, read its record again, and rename it.
        lea     rcx, [RenFull]
        mov     rdx, FILE_MODE_READ + FILE_MODE_WRITE
        call    open_info
        jc      .out
        mov     rbx, rax
.newname:
        ; Put the new name (16-bit) into the record, and fix its size.
        test    r12, r12
        jnz     .new_path
        lea     rcx, [FileInfoRec + FILE_INFO.FileName]
        mov     rdx, rdi
        mov     r8d, 255
        call    str_to_utf16
        jmp     .new_size
.new_path:
        ; Moving: the firmware's own form of the whole new path, "\A\B.TXT".
        lea     rcx, [RenNew]
        lea     rdx, [RenFw]
        call    path_to_fw
        jc      .close_fail
        lea     rcx, [RenFw]
        lea     rdx, [FileInfoRec + FILE_INFO.FileName]
        xor     eax, eax
.copy16:
        mov     r8w, [rcx + rax*2]
        mov     [rdx + rax*2], r8w
        test    r8w, r8w
        jz      .new_size
        inc     rax
        jmp     .copy16
.new_size:
        lea     r8, [FILE_INFO.FileName + rax*2 + 2]
        mov     qword [FileInfoRec + FILE_INFO.Size], r8
        mov     rcx, rbx
        lea     rdx, [FileInfoGuid]
        lea     r9, [FileInfoRec]
        call    fw_set_info
        jc      .close_fail
        mov     rcx, rbx
        call    fw_close
        clc
        jmp     .out
.close_fail:
        mov     r12, rax
        mov     rcx, rbx
        call    fw_close
        mov     rax, r12
.fail:
        stc
        jmp     .out
.bad_name:
        mov     eax, ERR_BAD_NAME
        stc
        jmp     .out
.other_volume:
        mov     eax, ERR_OTHER_VOLUME
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

section '.data' data readable writeable

RenFull         rb      PATH_MAX + 1
RenNew          rb      PATH_MAX + 260
RenFw           rw      PATH_MAX + 1