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

; @book-begin write
; ---------------------------------------------------------------------------
; disk_write: DOS_WRITEBLOCK. RCX = a device number, RDX = the first block,
; R8 = the blocks to write, R9 = how many (up to 64 KB in all).
; Carry set: ERR_NO_DISK, ERR_BAD_NUMBER, ERR_WRITE_PROTECTED (a read-only
; device), ERR_ACCESS_DENIED (the device SP-DOS started from, or the disk
; it's on: the one write SP-DOS never lets a program make), or the
; firmware's error.
; ---------------------------------------------------------------------------
disk_write:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        sub     rsp, 40
        mov     r14, rcx                ; R14 = the device's number
        mov     r12, rdx                ; R12 = the first block
        mov     rsi, r8                 ; RSI = the blocks
        mov     r13, r9                 ; R13 = how many
        call    is_boot_device
        jc      .out
        mov     rcx, r14
        call    disk_io
        jc      .out
        mov     rbx, rax                ; RBX = the Block I/O protocol
        cmp     qword [Guard], 0        ; one of the PC's own disks, while
        je      .unguarded              ; GUARD is on? (chapter 25)
        mov     rcx, rdx
        call    disk_internal
        test    rax, rax
        jz      .unguarded
        mov     eax, ERR_GUARDED
        stc
        jmp     .out
.unguarded:
        test    r13, r13
        jz      .done
        mov     rdi, [rbx + BLOCK_IO.Media]
        cmp     byte [rdi + MEDIA.ReadOnly], 0
        je      .writable
        mov     eax, ERR_WRITE_PROTECTED
        stc
        jmp     .out
.writable:
        mov     rax, r12                ; inside the device?
        add     rax, r13
        jc      .bad
        dec     rax
        cmp     rax, [rdi + MEDIA.LastBlock]
        ja      .bad
        mov     eax, [rdi + MEDIA.BlockSize]
        mul     r13
        test    rdx, rdx
        jnz     .bad
        cmp     rax, BOUNCE_PAGES * PAGE_SIZE
        ja      .bad
        mov     r13, rax                ; R13 = bytes
        cmp     qword [Bounce], 0
        jne     .copy
        mov     ecx, BOUNCE_PAGES
        call    fw_alloc_pages
        jc      .out
        mov     [Bounce], rax
.copy:
        mov     rdi, [Bounce]           ; into our buffer (on a page boundary)
        mov     rcx, r13
        rep     movsb
        mov     rcx, rbx
        mov     rdx, r12
        mov     r8, r13
        mov     r9, [Bounce]
        call    fw_write_blocks
        jc      .out
        call    cache_forget_all        ; (the FAT driver's copies are old now)
.done:
        clc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_NUMBER
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin internal
; ---------------------------------------------------------------------------
; disk_internal: RCX = a block device's handle (a disk or a partition).
; Returns RAX = 1 if it's one of the PC's own disks, which GUARD protects
; (chapter 25), or 0.
;
; "The PC's own" means: not removable, not on USB, and not the volume
; SP-DOS started from. Removable alone isn't enough, because many USB
; hard disks and fast sticks say they're fixed; so the device path is
; walked, one node at a time, looking for a USB node on the way. Each
; node starts with its type (1 byte), sub-type (1 byte) and length (2
; bytes); type 0x7F ends the path. Type 3 is "messaging" (the cable or
; bus a device is on), and its sub-types 5, 15 and 16 are USB.
; ---------------------------------------------------------------------------
disk_internal:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rcx                ; RBX = the handle
        call    fw_boot_volume          ; never the volume we started from
        jc      .not_boot
        cmp     rax, rbx
        je      .no
.not_boot:
        mov     rcx, rbx
        lea     rdx, [BlockIoGuid]
        call    fw_protocol
        jc      .no
        mov     rax, [rax + BLOCK_IO.Media]
        cmp     byte [rax + MEDIA.Removable], 0
        jne     .no                     ; a removable disk
        mov     rcx, rbx
        call    fw_device_path
        test    rax, rax
        jz      .yes                    ; (no path: assume it's the PC's)
.node:
        movzx   ecx, byte [rax]         ; the node's type
        cmp     ecx, 0x7F
        je      .yes                    ; the end, and no USB on the way
        cmp     ecx, 3                  ; messaging?
        jne     .step
        movzx   ecx, byte [rax + 1]     ; its sub-type
        cmp     ecx, 5                  ; USB
        je      .no
        cmp     ecx, 15                 ; USB class
        je      .no
        cmp     ecx, 16                 ; USB by serial number (WWID)
        je      .no
.step:
        movzx   ecx, word [rax + 2]     ; the node's length
        cmp     ecx, 4
        jb      .yes                    ; (a broken path: stop looking)
        add     rax, rcx
        jmp     .node
.yes:
        mov     eax, 1
        jmp     .out
.no:
        xor     eax, eax
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; disk_guard: DOS_GUARD. RCX = 1 to protect the PC's own disks, 0 to allow
; writing to them, -1 to just ask. Returns RAX = 1 protected, 0 not.
; ---------------------------------------------------------------------------
disk_guard:
        cmp     rcx, -1
        je      .ask
        cmp     rcx, 1
        ja      .bad
        mov     [Guard], rcx
        sub     rsp, 40
        call    fat_guard_all           ; every mounted volume, again
        add     rsp, 40
.ask:
        mov     rax, [Guard]
        clc
        ret
.bad:
        mov     eax, ERR_BAD_NUMBER
        stc
        ret

; ---------------------------------------------------------------------------
; is_boot_device: RCX = a device number. Carry set (ERR_ACCESS_DENIED) if
; it's the volume SP-DOS started from, or the whole disk that's on.
; ---------------------------------------------------------------------------
is_boot_device:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        xor     ebx, ebx                ; the boot volume's handle
.volume:
        mov     rcx, rbx
        call    vol_entry
        jc      .fine                   ; (none marked: nothing to protect)
        inc     rbx
        test    rdx, VOL_BOOT
        jz      .volume
        mov     rbx, [rax + VOL.Handle]
        mov     rcx, rsi
        call    disk_io
        jc      .fine
        cmp     rdx, rbx                ; the boot volume itself?
        je      .denied
        mov     rcx, rbx                ; or the disk it's a partition of?
        call    disk_parent
        cmp     rax, rsi
        je      .denied
.fine:
        clc
        jmp     .out
.denied:
        mov     eax, ERR_ACCESS_DENIED
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; @book-begin remount
; ---------------------------------------------------------------------------
; disk_remount: DOS_REMOUNT. RCX = a device number. After its blocks have
; been rewritten (a new FAT volume, say), tell the firmware to let go of
; it and look again ("disconnect" and "connect" its drivers: the firmware's
; FAT driver finds the new volume, or a new partition table), then list
; the devices and the volumes again. The firmware may list the device in
; a different place now, so this returns RAX = its new number.
; ---------------------------------------------------------------------------
disk_remount:
        push    rbx
        sub     rsp, 32
        call    disk_io
        jc      .out
        mov     rbx, rdx                ; RBX = its handle
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.DisconnectController], rbx, 0, 0
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.ConnectController], rbx, 0, 0, 1
        call    cache_forget_all
        call    disk_scan
        call    vol_scan
        lea     rcx, [DiskHandles]      ; where is it now?
        xor     eax, eax
.find:
        cmp     rax, [DiskCount]
        jae     .gone
        cmp     [rcx + rax * 8], rbx
        je      .found
        inc     rax
        jmp     .find
.gone:
        mov     eax, ERR_NO_DISK
        stc
        jmp     .out
.found:
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret
; @book-end

section '.data' data readable writeable

DiskCount       dq      0
Guard           dq      1               ; 1: the PC's own disks are protected
DiskHandles     dq      DISK_MAX dup 0
Bounce          dq      0               ; our 64 KB buffer for reading
