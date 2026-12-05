; ===========================================================================
; SP-DOS - programs\install\copy.asm
; Making the new volumes, and copying SP-DOS's files to the first of them.
; ===========================================================================

COPY_BUF        = 65536
PATH_ROOM       = 256                   ; (a pathname is 255 at most)

macro copy_data
{
align 8
SourceBytes     dq      ?               ; the size of everything to copy
CopiedBytes     dq      ?
CopiedFiles     dq      ?
Counting        dq      ?               ; 1: only add up the sizes
BootPath        rb      PATH_ROOM
SrcPath         rb      PATH_ROOM * 2
DstPath         rb      PATH_ROOM * 2
SavePath        rb      64
NameBuf         rb      64
MapName         rb      64
SysInfo         rb      SI_SIZE
FileInfo        rb      64
CopyBuf1        rb      COPY_BUF
CopyBuf2        rb      COPY_BUF
}

; ---------------------------------------------------------------------------
; source_files: find the file SP-DOS itself is in, and add up the sizes of
; everything that will be copied. Carry set (and said) if it isn't there.
; ---------------------------------------------------------------------------
source_files:
        push    rbx
        sub     rsp, 32
        dos     DOS_SYSINFO, addr SysInfo       ; the file the firmware started
        lea     rcx, [BootPath]
        mov     word [rcx], '*/'
        add     rcx, 2
        lea     rdx, [SysInfo + SI.BootFile]
.first:
        cmp     byte [rdx], '\'         ; "\EFI\BOOT\BOOTX64.EFI", with /
        jne     .char
        inc     rdx
        jmp     .first
.char:
        mov     al, [rdx]
        cmp     al, '\'
        jne     .put
        mov     al, '/'
.put:
        mov     [rcx], al
        inc     rcx
        inc     rdx
        test    al, al
        jnz     .char
        dos     DOS_FILEINFO, addr BootPath, addr FileInfo
        jc      .usual
        cmp     qword [FileInfo + FI.Size], 0
        jne     .have
.usual:
        lea     rcx, [BootPath]
        lea     rdx, [n_source]
        call    str_copy
        dos     DOS_FILEINFO, addr BootPath, addr FileInfo
        jc      .none
.have:
        mov     qword [Counting], 1
        mov     qword [CopiedBytes], 0
        call    copy_all
        jc      .none
        mov     rax, [CopiedBytes]
        mov     [SourceBytes], rax
        clc
        jmp     .out
.none:
        dos     DOS_EPUTS, addr t_nosource
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; make_volumes: a FAT32 volume on each of the new partitions. Then SysName is
; the name of the one for SP-DOS. Carry set if one couldn't be made.
; ---------------------------------------------------------------------------
make_volumes:
        push    rbx
        push    rsi
        sub     rsp, 40
        lea     rbx, [Plan]
        mov     rsi, [PlanN]
.next:
        call    find_partition          ; (the numbers change each time)
        jc      .lost
        mov     rax, [rbx + PL.Dev]
        mov     [Device], rax
        dos     DOS_DISKINFO, [Device], addr Info
        jc      .error
        mov     rax, qword [Info + DI.Blocks]
        cmp     rax, [rbx + PL.Blocks]  ; (surely the right one)
        jne     .lost
        mov     qword [WantType], 32
        lea     rcx, [NewLabel]
        lea     rdx, [rbx + PL.Name]
        call    str_copy
        say     t_making, NewLabel, t_dots
        call    choose_layout
        jc      .out
        lea     rcx, [MapName]
        lea     rdx, [t_mapname]
        call    str_copy
        lea     rcx, [MapName]
        call    str_len
        lea     rcx, [MapName]
        add     rcx, rax
        lea     rdx, [NewLabel]
        call    str_copy
        lea     rcx, [MapName]
        call    make_fat
        jc      .out
        dos     DOS_REMOUNT, [Device]
        jc      .error
        say     t_ok
        add     rbx, PL_SIZE
        dec     rsi
        jnz     .next
        lea     rbx, [Plan]
        call    find_partition
        jc      .lost
        dos     DOS_DISKINFO, [rbx + PL.Dev], addr Info
        jc      .error
        cmp     byte [Info + DI.Name], 0
        je      .lost
        lea     rcx, [SysName]
        lea     rdx, [Info + DI.Name]
        call    str_copy
        clc
        jmp     .out
.lost:
        mov     eax, ERR_NO_DISK
.error:
        mov     ecx, eax
        xor     edx, edx
        call    show_error
        dos     DOS_EPUTS, addr t_cantcopy
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; copy_system: everything SP-DOS needs, to the volume SysName. Each file is
; read back and compared. Carry set (and said) if that fails.
; ---------------------------------------------------------------------------
copy_system:
        sub     rsp, 40
        say     t_copying
        mov     byte [MapNoEsc], 1
        lea     rcx, [t_maptitle]
        mov     rdx, [SourceBytes]
        call    map_init
        mov     qword [Counting], 0
        mov     qword [CopiedBytes], 0
        mov     qword [CopiedFiles], 0
        call    copy_all
        jc      .fail
        call    map_end
        dos     DOS_PUTDEC, [CopiedFiles], 1
        say     t_files
        clc
        jmp     .out
.fail:
        dos     DOS_EPUTS, addr t_cantcopy
        stc
.out:
        lea     rsp, [rsp + 40]
        ret

; copy_all: the boot file and the folders. A folder that isn't on the disk
; SP-DOS started from is left out, except SPDOS.
copy_all:
        push    rbx
        sub     rsp, 32
        lea     rcx, [n_efi]
        call    both_paths
        call    make_folder
        jc      .out
        lea     rcx, [n_efiboot]
        call    both_paths
        call    make_folder
        jc      .out
        lea     rcx, [n_bootfile]
        call    both_paths
        lea     rcx, [SrcPath]          ; (it may have another name here)
        lea     rdx, [BootPath]
        call    str_copy
        call    copy_file
        jc      .out
        lea     rbx, [n_folders]
.folder:
        cmp     byte [rbx], 0
        je      .done
        mov     rcx, rbx
        call    both_paths
        dos     DOS_FILEINFO, addr SrcPath, addr FileInfo
        jc      .missing
        call    copy_folder
        jc      .out
.next:
        mov     rcx, rbx
        call    str_len
        lea     rbx, [rbx + rax + 1]
        jmp     .folder
.missing:
        lea     rax, [n_folders]        ; (SPDOS is the first)
        cmp     rbx, rax
        jne     .next
        stc
        jmp     .out
.done:
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; both_paths: RCX = a name: SrcPath = */name, DstPath = /SysName/name.
both_paths:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        mov     word [SrcPath], '*/'
        lea     rcx, [SrcPath + 2]
        mov     rdx, rbx
        call    str_copy
        mov     byte [DstPath], '/'
        lea     rcx, [DstPath + 1]
        lea     rdx, [SysName]
        call    str_copy
        lea     rcx, [DstPath]
        mov     rdx, rbx
        call    add_name
        add     rsp, 32
        pop     rbx
        ret

; add_name: RCX = a pathname, RDX = a name: a / and the name after it.
add_name:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rcx
        mov     rsi, rdx
        call    str_len
        add     rbx, rax
        mov     byte [rbx], '/'
        lea     rcx, [rbx + 1]
        mov     rdx, rsi
        call    str_copy
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; make_folder: DstPath. (It may be there already.)
make_folder:
        sub     rsp, 40
        cmp     qword [Counting], 0
        jne     .ok
        dos     DOS_MKDIR, addr DstPath
        jnc     .ok
        cmp     eax, ERR_EXISTS
        je      .ok
        lea     rdx, [DstPath]
        call    copy_error
        jmp     .out
.ok:
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

; copy_error: RAX = the error, RDX = the file it's about. Carry set.
copy_error:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rax
        mov     rsi, rdx
        call    map_end
        mov     rcx, rbx
        mov     rdx, rsi
        call    show_error
        stc
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; copy_folder: SrcPath, with everything in it, to DstPath. Calls itself for
; the folders inside. Both are the same again afterwards.
; ---------------------------------------------------------------------------
copy_folder:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, DIRENT_SIZE + 32
        call    make_folder
        jc      .out
        lea     rcx, [SrcPath]          ; RSI, RDI = where each name goes
        call    str_len
        lea     rsi, [SrcPath]
        add     rsi, rax
        cmp     rax, PATH_ROOM
        ja      .too_deep
        lea     rcx, [DstPath]
        call    str_len
        lea     rdi, [DstPath]
        add     rdi, rax
        cmp     rax, PATH_ROOM
        ja      .too_deep
        dos     DOS_OPENDIR, addr SrcPath
        jc      .error
        mov     rbx, rax
.next:
        lea     rdx, [rsp + 32]
        dos     DOS_READDIR, rbx, rdx
        jc      .end
        cmp     byte [rsp + 32 + FI.Name], '.'  ; "." and ".." aren't files
        je      .next
        lea     rcx, [SrcPath]
        lea     rdx, [rsp + 32 + FI.Name]
        call    add_name
        lea     rcx, [DstPath]
        lea     rdx, [rsp + 32 + FI.Name]
        call    add_name
        test    qword [rsp + 32 + FI.Attr], FILE_DIRECTORY
        jz      .file
        call    copy_folder
        jmp     .copied
.file:
        call    copy_file
.copied:
        mov     byte [rsi], 0           ; (MOV keeps the carry flag)
        mov     byte [rdi], 0
        jnc     .next
        dos     DOS_CLOSE, rbx
        stc
        jmp     .out
.end:
        dos     DOS_CLOSE, rbx
        clc
        jmp     .out
.too_deep:
        mov     eax, ERR_BAD_NAME
.error:
        lea     rdx, [SrcPath]
        call    copy_error
.out:
        lea     rsp, [rsp + DIRENT_SIZE + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; copy_file: SrcPath to DstPath, then both again, to compare them. When only
; counting, it adds the size to CopiedBytes.
; ---------------------------------------------------------------------------
copy_file:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        cmp     qword [Counting], 0
        je      .copy
        dos     DOS_FILEINFO, addr SrcPath, addr FileInfo
        jc      .from_error
        mov     rax, qword [FileInfo + FI.Size]
        add     [CopiedBytes], rax
        clc
        jmp     .out

.copy:
        mov     r13, [CopiedBytes]      ; R13 = where this file starts
        dos     DOS_OPEN, addr SrcPath, OPEN_READ
        jc      .from_error
        mov     rbx, rax                ; RBX = the original
        dos     DOS_SETATTR, addr DstPath, 0, FILE_READ_ONLY    ; (if it's there
        dos     DOS_CREATE, addr DstPath                        ; and locked)
        jc      .create_error
        mov     rdi, rax                ; RDI = the copy
.piece:
        dos     DOS_READ, rbx, addr CopyBuf1, COPY_BUF
        jc      .read_error
        test    rax, rax
        jz      .written
        mov     r12, rax
        dos     DOS_WRITE, rdi, addr CopyBuf1, r12
        jc      .write_error
        cmp     rax, r12
        jne     .full
        add     [CopiedBytes], r12
        call    .progress
        jmp     .piece
.written:
        dos     DOS_CLOSE, rdi
        jc      .close_error

        ; Read both.
        dos     DOS_SEEK, rbx, 0, 0
        dos     DOS_OPEN, addr DstPath, OPEN_READ
        jc      .create_error
        mov     rdi, rax
.compare:
        dos     DOS_READ, rbx, addr CopyBuf1, COPY_BUF
        jc      .read_error
        mov     r12, rax
        dos     DOS_READ, rdi, addr CopyBuf2, COPY_BUF
        jc      .write_error
        cmp     rax, r12
        jne     .differs
        test    r12, r12
        jz      .same
        mov     rcx, r12
        push    rsi
        push    rdi
        lea     rsi, [CopyBuf1]
        lea     rdi, [CopyBuf2]
        repe    cmpsb
        pop     rdi
        pop     rsi
        je      .compare
.differs:
        dos     DOS_CLOSE, rdi
        dos     DOS_CLOSE, rbx
        call    .red
        call    map_end
        dos     DOS_EPUTS, addr t_differs
        dos     DOS_EPUTS, addr DstPath
        dos     DOS_EPUTS, addr t_eol
        stc
        jmp     .out
.same:
        dos     DOS_CLOSE, rdi
        dos     DOS_CLOSE, rbx
        inc     qword [CopiedFiles]
        mov     esi, BOX_OK
        call    .boxes
        clc
        jmp     .out

.full:
        mov     eax, ERR_DISK_FULL
.write_error:
        mov     r12, rax
        dos     DOS_CLOSE, rdi
        jmp     .to_error
.close_error:
.create_error:
        mov     r12, rax
.to_error:
        dos     DOS_CLOSE, rbx
        call    .red
        mov     rax, r12
        lea     rdx, [DstPath]
        call    copy_error
        jmp     .out
.read_error:
        mov     r12, rax
        dos     DOS_CLOSE, rdi
        dos     DOS_CLOSE, rbx
        call    .red
        mov     rax, r12
.from_error:
        lea     rdx, [SrcPath]
        call    copy_error
.out:
        lea     rsp, [rsp + 32]
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; .boxes: the boxes from R13 to CopiedBytes get color ESI. A box is green only
; when all of what it stands for is there, so not the one this file ends in.
.boxes:
        push    rbx
        push    rdi
        sub     rsp, 40
        mov     rcx, r13
        call    map_unit
        mov     rbx, rax
        mov     rcx, [CopiedBytes]
        call    map_unit
        mov     rdi, rax
        cmp     esi, BOX_OK
        jne     .box
        mov     rax, [CopiedBytes]
        cmp     rax, [SourceBytes]      ; (but at the very end, that one too)
        jae     .box
        dec     rdi
.box:
        cmp     rbx, rdi
        jg      .boxed
        mov     rcx, rbx
        mov     edx, esi
        call    map_set
        inc     rbx
        jmp     .box
.boxed:
        add     rsp, 40
        pop     rdi
        pop     rbx
        ret
.red:
        sub     rsp, 40
        mov     esi, BOX_BAD
        call    .boxes
        cmp     byte [MapShown], 0
        je      .seen
        dos     DOS_WAIT, 1500000       ; (time to see it)
.seen:
        add     rsp, 40
        ret
.progress:
        sub     rsp, 40
        lea     rcx, [DstPath]
        mov     rdx, [CopiedBytes]
        mov     r8, [SourceBytes]
        call    map_tick
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; write_startup: STARTUP.BAT on the new system volume: work, and pipes'
; files, on the first data partition. If there's none, SP-DOS has to be able
; to write to its own. Carry set (and said) if it can't be written.
; ---------------------------------------------------------------------------
write_startup:
        push    rbx
        push    rsi
        sub     rsp, 40
        lea     rcx, [n_startup]
        call    both_paths
        dos     DOS_CREATE, addr DstPath
        jc      .error
        mov     rbx, rax
        lea     rcx, [t_bat1]
        call    .write
        cmp     qword [DataN], 0
        je      .alone
        lea     rsi, [Plan + PL_SIZE + PL.Name]
        lea     rcx, [t_bat2]
        call    .write
        mov     rcx, rsi
        call    .write
        lea     rcx, [t_bat3]
        call    .write
        mov     rcx, rsi
        call    .write
        jmp     .end
.alone:
        lea     rcx, [t_bat4]
        call    .write
.end:
        lea     rcx, [t_crlf]
        call    .write
        dos     DOS_CLOSE, rbx
        jc      .error
        clc
        jmp     .out
.error:
        lea     rdx, [DstPath]
        call    copy_error
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret
.write:
        push    rdi
        sub     rsp, 32
        mov     rdi, rcx
        call    str_len
        dos     DOS_WRITE, rbx, rdi, rax
        add     rsp, 32
        pop     rdi
        ret

n_efi           db      'EFI', 0
n_efiboot       db      'EFI/BOOT', 0
n_bootfile      db      'EFI/BOOT/BOOTX64.EFI', 0
n_source        db      '*/EFI/BOOT/BOOTX64.EFI', 0
n_folders       db      'SPDOS', 0, 'DOCS', 0, 'EXAMPLES', 0, 'SRC', 0, 0
