; ===========================================================================
; SP-DOS - kernel\disk.asm
;
; Chapter 22: disks as blocks, for programs.
;
; Every Block I/O device the firmware knows (whole disks and their
; partitions) gets a number, 0, 1, 2..., in the order the firmware lists
; them. Programs ask about one with DOS_DISKINFO and read its blocks with
; DOS_READBLOCK. Nothing here writes: reading raw blocks can't harm a disk.
;
;   disk_scan       list the block devices again
;   disk_info       one device's size, flags, disk and volume (DOS_DISKINFO)
;   disk_read       read blocks                               (DOS_READBLOCK)
; ===========================================================================

DISK_MAX        = 16
BOUNCE_PAGES    = 16                    ; 64 KB: the most one read can bring

section '.text' code executable readable

; ---------------------------------------------------------------------------
; disk_scan: fill DiskHandles with every Block I/O handle.
; ---------------------------------------------------------------------------
disk_scan:
        sub     rsp, 40
        lea     rcx, [BlockIoGuid]
        lea     rdx, [DiskHandles]
        mov     r8d, DISK_MAX
        call    fw_find_handles
        mov     [DiskCount], rax
        add     rsp, 40
        ret

; disk_io: RCX = a device number. Returns RAX = its Block I/O protocol,
; RDX = its handle; carry set (ERR_NO_DISK, or the firmware's error) if
; there's no such device.
disk_io:
        sub     rsp, 40
        cmp     rcx, [DiskCount]
        jb      .known
        mov     eax, ERR_NO_DISK
        stc
        jmp     .out
.known:
        lea     rax, [DiskHandles]
        mov     rcx, [rax + rcx * 8]
        mov     [rsp + 32], rcx
        lea     rdx, [BlockIoGuid]
        call    fw_protocol
        mov     rdx, [rsp + 32]
.out:
        lea     rsp, [rsp + 40]
        ret

; @book-begin info
; ---------------------------------------------------------------------------
; disk_info: DOS_DISKINFO. RCX = a device number (0 looks for devices
; again first), RDX = a record (DI_SIZE bytes) to fill:
;   DI.Blocks     how many blocks       DI.BlockSize  bytes in each
;   DI.Flags      DISK_PARTITION, DISK_REMOVABLE, DISK_READ_ONLY, DISK_NO_MEDIA
;   DI.Parent     for a partition, the number of the disk it's on (or -1)
;   DI.Name       the volume on it, if SP-DOS has one ("" if not)
; Carry set (ERR_NO_DISK) past the last device.
; ---------------------------------------------------------------------------
disk_info:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     r12, rcx                ; R12 = the device's number
        mov     rdi, rdx                ; RDI = the record
        test    r12, r12
        jnz     .look
        call    disk_scan
.look:
        mov     rcx, r12
        call    disk_io
        jc      .out
        mov     rbx, rdx                ; RBX = its handle
        mov     rsi, [rax + BLOCK_IO.Media]     ; RSI = its media record
        mov     rax, [rsi + MEDIA.LastBlock]
        inc     rax
        mov     [rdi + DI.Blocks], rax
        mov     eax, [rsi + MEDIA.BlockSize]
        mov     [rdi + DI.BlockSize], rax
        xor     eax, eax                ; the flags
        cmp     byte [rsi + MEDIA.LogicalPartition], 0
        je      .not_part
        or      eax, DISK_PARTITION
.not_part:
        cmp     byte [rsi + MEDIA.Removable], 0
        je      .fixed
        or      eax, DISK_REMOVABLE
.fixed:
        cmp     byte [rsi + MEDIA.ReadOnly], 0
        je      .writable
        or      eax, DISK_READ_ONLY
.writable:
        cmp     byte [rsi + MEDIA.Present], 0
        jne     .present
        or      eax, DISK_NO_MEDIA
.present:
        mov     [rdi + DI.Flags], rax
        mov     qword [rdi + DI.Parent], -1
        test    eax, DISK_PARTITION
        jz      .name
        mov     rcx, rbx
        call    disk_parent
        mov     [rdi + DI.Parent], rax

        ; The volume on it: SP-DOS's volumes remember their handles.
.name:
        mov     byte [rdi + DI.Name], 0
        xor     r13d, r13d
.volume:
        mov     rcx, r13
        call    vol_entry
        jc      .done
        inc     r13
        cmp     [rax + VOL.Handle], rbx
        jne     .volume
        lea     rcx, [rdi + DI.Name]
        mov     rdx, rax                ; (the name is at the entry's start)
        call    str_copy
.done:
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin parent
; ---------------------------------------------------------------------------
; disk_parent: RCX = a partition's handle. Returns RAX = the number of the
; whole disk it's on, or -1. That disk's device path is the partition's,
; less the partition's own last step: so look for a whole disk whose path
; (without its end) is the start of the partition's path.
; ---------------------------------------------------------------------------
disk_parent:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        lea     rdx, [DevicePathGuid]
        call    fw_protocol
        jc      .none
        mov     rsi, rax                ; RSI = the partition's path
        mov     rcx, rsi
        call    dp_length
        mov     r12, rax                ; R12 = its length
        xor     ebx, ebx                ; RBX = the disk to try
.try:
        cmp     rbx, [DiskCount]
        jae     .none
        mov     rcx, rbx
        call    disk_io
        jc      .next
        mov     rax, [rax + BLOCK_IO.Media]
        cmp     byte [rax + MEDIA.LogicalPartition], 0
        jne     .next                   ; (only whole disks)
        mov     rcx, rdx
        lea     rdx, [DevicePathGuid]
        call    fw_protocol
        jc      .next
        mov     rdi, rax                ; RDI = this disk's path
        mov     rcx, rdi
        call    dp_length
        mov     r13, rax
        test    r13, r13
        jz      .next
        cmp     r13, r12                ; it must be shorter...
        jae     .next
        xor     ecx, ecx                ; ...and the same, byte for byte
.same:
        cmp     rcx, r13
        jae     .found
        mov     al, [rdi + rcx]
        cmp     al, [rsi + rcx]
        jne     .next
        inc     rcx
        jmp     .same
.next:
        inc     rbx
        jmp     .try
.found:
        mov     rax, rbx
        jmp     .out
.none:
        mov     rax, -1
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin read
; ---------------------------------------------------------------------------
; disk_read: DOS_READBLOCK. RCX = a device number, RDX = the first block,
; R8 = where to put them, R9 = how many blocks (up to 64 KB in all).
; Carry set: ERR_NO_DISK, ERR_BAD_NUMBER (past the end, or too many), or
; the firmware's error.
;
; The firmware may need the memory it reads into to start on a particular
; boundary, so it reads into our own buffer, which starts on a 4 KB page,
; and the blocks are copied from there.
; ---------------------------------------------------------------------------
disk_read:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     r12, rdx                ; R12 = the first block
        mov     rdi, r8                 ; RDI = where they go
        mov     r13, r9                 ; R13 = how many
        call    disk_io
        jc      .out
        mov     rbx, rax                ; RBX = the Block I/O protocol
        test    r13, r13
        jz      .done                   ; (none: nothing to do)
        mov     rsi, [rbx + BLOCK_IO.Media]
        mov     rax, r12                ; the last one wanted must be on
        add     rax, r13                ; the disk
        jc      .bad
        dec     rax
        cmp     rax, [rsi + MEDIA.LastBlock]
        ja      .bad
        mov     eax, [rsi + MEDIA.BlockSize]
        mul     r13                     ; RAX = bytes
        test    rdx, rdx
        jnz     .bad
        cmp     rax, BOUNCE_PAGES * PAGE_SIZE
        ja      .bad
        mov     r13, rax                ; R13 = bytes from now on
        cmp     qword [Bounce], 0       ; our buffer, the first time
        jne     .read
        mov     ecx, BOUNCE_PAGES
        call    fw_alloc_pages
        jc      .out
        mov     [Bounce], rax
.read:
        mov     rcx, rbx
        mov     rdx, r12
        mov     r8, r13
        mov     r9, [Bounce]
        call    fw_read_blocks
        jc      .out
        mov     rsi, [Bounce]           ; copy them to the caller
        mov     rcx, r13
        rep     movsb
.done:
        clc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_NUMBER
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

section '.data' data readable writeable

DiskCount       dq      0
DiskHandles     dq      DISK_MAX dup 0
Bounce          dq      0               ; our 64 KB buffer for reading
