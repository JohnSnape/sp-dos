; ===========================================================================
; SP-DOS - fw\disk.asm
;
; Chapter 22: disks as numbered blocks, through the firmware.
;
; Underneath every volume is a "block device": something that can only
; read or write whole blocks (usually 512 bytes each), numbered from 0. The
; firmware's Block I/O protocol gives one for each whole disk, and another
; for each partition on it (a partition is just a run of the disk's
; blocks, with its own block 0).
;
; Each device also has a "device path": a list of steps saying how to
; reach it (this PCI slot, this disk, this partition). A partition's path
; is its disk's path with one more step on the end, which is how we tell
; which disk a partition belongs to.
;
;   fw_find_handles     every handle that has a given protocol
;   fw_protocol         a handle's protocol, by GUID
;   fw_read_blocks      read whole blocks
;   dp_length           a device path's length, without its end step
; ===========================================================================

; EFI_BLOCK_IO_PROTOCOL
BLOCK_IO.Media          = 8             ; -> its EFI_BLOCK_IO_MEDIA
BLOCK_IO.ReadBlocks     = 24            ; (This, MediaId, Lba, BufferSize, Buffer)
BLOCK_IO.WriteBlocks    = 32            ; (the same)
BLOCK_IO.FlushBlocks    = 40            ; (This)
; EFI_BLOCK_IO_MEDIA
MEDIA.MediaId           = 0             ; (32 bits) changes when a disk is swapped
MEDIA.Removable         = 4             ; (bytes: 1 = yes)
MEDIA.Present           = 5
MEDIA.LogicalPartition  = 6             ; a partition, not a whole disk
MEDIA.ReadOnly          = 7
MEDIA.BlockSize         = 12            ; (32 bits)
MEDIA.LastBlock         = 24            ; the last block's number (64 bits)

section '.text' code executable readable

; ---------------------------------------------------------------------------
; fw_find_handles: RCX = a protocol's GUID, RDX = a table to fill with
; handles, R8 = how many fit. Returns RAX = how many were found (at most
; R8). The firmware hands back its own list, which we copy, then free.
; ---------------------------------------------------------------------------
fw_find_handles:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48 + 16            ; shadow, the 5th argument, 2 locals
        mov     rdi, rdx
        mov     rsi, r8
        mov     rdx, rcx
        mov     qword [rsp + 48], 0     ; the count
        mov     qword [rsp + 56], 0     ; the firmware's list
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.LocateHandleBuffer], BY_PROTOCOL, rdx, 0, addr rsp + 48, addr rsp + 56
        xor     ebx, ebx
        test    rax, rax
        js      .done
        mov     rdx, [rsp + 56]
.copy:
        cmp     rbx, [rsp + 48]
        jae     .free
        cmp     rbx, rsi
        jae     .free
        mov     rax, [rdx + rbx*8]
        mov     [rdi + rbx*8], rax
        inc     rbx
        jmp     .copy
.free:
        mov     rcx, [rsp + 56]
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.FreePool], rcx
.done:
        mov     rax, rbx
        add     rsp, 48 + 16
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; fw_protocol: RCX = a handle, RDX = a protocol's GUID. Returns RAX = the
; protocol (a table of the firmware's routines); carry set if the handle
; doesn't have it.
; ---------------------------------------------------------------------------
fw_protocol:
        sub     rsp, 40                 ; shadow space + the answer at +32
        mov     r8, rdx
        mov     rdx, rcx
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.HandleProtocol], rdx, r8, addr rsp + 32
        call    fw_status
        jc      .out
        mov     rax, [rsp + 32]
.out:
        lea     rsp, [rsp + 40]
        ret

; @book-begin readblocks
; ---------------------------------------------------------------------------
; fw_read_blocks: read whole blocks.
;   RCX = a Block I/O protocol, RDX = the first block's number,
;   R8 = how many bytes (whole blocks), R9 = where to put them.
;   Carry set with an error code if the firmware can't.
; ReadBlocks takes five arguments; the fifth goes on the stack, above the
; 32 bytes of shadow space.
; ---------------------------------------------------------------------------
fw_read_blocks:
        sub     rsp, 40 + 16
        mov     [rsp + 32], r9          ; 5th: where to put them
        mov     r9, r8                  ; 4th: how many bytes
        mov     r8, rdx                 ; 3rd: the first block
        mov     rax, [rcx + BLOCK_IO.Media]
        mov     edx, [rax + MEDIA.MediaId]      ; 2nd: which disk it expects
        call    qword [rcx + BLOCK_IO.ReadBlocks]  ; 1st: RCX = the protocol
        call    fw_status
        lea     rsp, [rsp + 40 + 16]
        ret
; @book-end

; ---------------------------------------------------------------------------
; fw_write_blocks: the same, the other way (chapter 23): RCX = protocol,
; RDX = the first block, R8 = bytes, R9 = the bytes to write.
; fw_flush_blocks: RCX = protocol. Make sure everything written so far is
; really on the disk, not waiting in a cache.
; ---------------------------------------------------------------------------
fw_write_blocks:
        sub     rsp, 40 + 16
        mov     [rsp + 32], r9
        mov     r9, r8
        mov     r8, rdx
        mov     rax, [rcx + BLOCK_IO.Media]
        mov     edx, [rax + MEDIA.MediaId]
        call    qword [rcx + BLOCK_IO.WriteBlocks]
        call    fw_status
        lea     rsp, [rsp + 40 + 16]
        ret

fw_flush_blocks:
        sub     rsp, 40
        call    qword [rcx + BLOCK_IO.FlushBlocks]
        call    fw_status
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; dp_length: RCX = a device path. Returns RAX = its length in bytes, not
; counting the end step. Each step starts with a type byte, a subtype
; byte and a 16-bit length; type 0x7F, subtype 0xFF is the end.
; ---------------------------------------------------------------------------
dp_length:
        mov     rax, rcx
.step:
        cmp     byte [rax], 0x7F
        jne     .next
        cmp     byte [rax + 1], 0xFF
        je      .end
.next:
        movzx   edx, word [rax + 2]
        cmp     edx, 4
        jb      .end                    ; (a broken path: stop)
        add     rax, rdx
        jmp     .step
.end:
        sub     rax, rcx
        ret

; ---------------------------------------------------------------------------
; fw_connect_disks: to start quickly, many PCs' firmware starts the drivers
; only for the disk the PC starts from, and then the others aren't there. This
; asks it to start them for every controller that can have disks: those of PCI
; class 1 (disk controllers, NVMe among them), USB, and SD cards.
; ---------------------------------------------------------------------------
CONNECT_MAX     = 256
PCI_IO.PciRead  = 48                    ; (This, Width, Offset, Count, Buffer)

fw_connect_disks:
        push    rbx
        push    rsi
        sub     rsp, 56
        ; The PCI buses first: only then is there a handle for each controller.
        lea     rcx, [PciRootGuid]
        lea     rdx, [PciHandles]
        mov     r8d, CONNECT_MAX
        call    fw_find_handles
        mov     rsi, rax
.bus:
        test    rsi, rsi
        jz      .controllers
        dec     rsi
        lea     rax, [PciHandles]
        mov     rbx, [rax + rsi * 8]
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.ConnectController], rbx, 0, 0, 0
        jmp     .bus
.controllers:
        lea     rcx, [PciIoGuid]
        lea     rdx, [PciHandles]
        mov     r8d, CONNECT_MAX
        call    fw_find_handles
        mov     rsi, rax
.next:
        test    rsi, rsi
        jz      .done
        dec     rsi
        lea     rax, [PciHandles]
        mov     rbx, [rax + rsi * 8]
        mov     rcx, rbx
        lea     rdx, [PciIoGuid]
        call    fw_protocol
        jc      .next
        mov     dword [rsp + 40], 0     ; 32 bits from offset 8: the revision,
        uefi    [rax + PCI_IO.PciRead], rax, 2, 8, 1, addr rsp + 40    ; then the
        test    rax, rax                ; class in the upper three bytes
        js      .next
        mov     eax, [rsp + 40]
        shr     eax, 16
        cmp     ah, 1                   ; disks
        je      .connect
        cmp     eax, 0x0C03             ; USB
        je      .connect
        cmp     eax, 0x0805             ; SD cards
        jne     .next
.connect:
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.ConnectController], rbx, 0, 0, 1
        jmp     .next
.done:
        add     rsp, 56
        pop     rsi
        pop     rbx
        ret

section '.data' data readable writeable

PciRootGuid     dd 0x2F707EBB
                dw 0x4A1A, 0x11D4
                db 0x9A, 0x38, 0x00, 0x90, 0x27, 0x3F, 0xC1, 0x4D
PciIoGuid       dd 0x4CF5B200
                dw 0x68B8, 0x4CA5
                db 0x9E, 0xEC, 0xB2, 0x3E, 0x3F, 0x50, 0x02, 0x9A
PciHandles      dq CONNECT_MAX dup 0

BlockIoGuid     dd 0x964E5B21
                dw 0x6459, 0x11D2
                db 0x8E, 0x39, 0x00, 0xA0, 0xC9, 0x69, 0x72, 0x3B
DevicePathGuid  dd 0x09576E91
                dw 0x6D3F, 0x11D2
                db 0x8E, 0x39, 0x00, 0xA0, 0xC9, 0x69, 0x72, 0x3B
