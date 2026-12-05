; ===========================================================================
; SP-DOS - fw\files.asm
;
; Chapter 12: volumes and files, through the firmware.
;
; UEFI firmware can read and write FAT volumes itself. Each volume it finds
; carries a "Simple File System" protocol, which opens the volume's top
; folder as a "file protocol"; that in turn opens files and folders inside
; it, by their path (with \ between the names, as the firmware likes).
;
;   fw_find_volumes  the handles of every FAT volume
;   fw_open_volume   open a volume's top folder
;   fw_volume_info   a volume's label, size and free space
;   fw_boot_volume   the handle of the volume SP-DOS started from
;   fw_boot_folder   the folder SP-DOS's own file is in
;   fw_open          open a file or folder
;   fw_close         close it
;   fw_file_info     what the firmware knows about an open file
;   fw_status        turn a firmware error into an SP-DOS error code
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; fw_status: RAX = a firmware status. If it's an error, return with carry
; set and RAX = the nearest SP-DOS error code; otherwise carry clear.
; ---------------------------------------------------------------------------
fw_status:
        test    rax, rax
        jns     .ok
        mov     rdx, rax
        mov     eax, ERR_NOT_FOUND
        mov     rcx, EFI_NOT_FOUND
        cmp     rdx, rcx
        je      .err
        mov     eax, ERR_WRITE_PROTECTED
        mov     rcx, EFI_WRITE_PROTECTED
        cmp     rdx, rcx
        je      .err
        mov     eax, ERR_ACCESS_DENIED
        mov     rcx, EFI_ACCESS_DENIED
        cmp     rdx, rcx
        je      .err
        mov     eax, ERR_DISK_FULL
        mov     rcx, EFI_VOLUME_FULL
        cmp     rdx, rcx
        je      .err
        mov     eax, ERR_GUARDED
        mov     rcx, EFI_SPDOS_GUARDED
        cmp     rdx, rcx
        je      .err
        mov     eax, ERR_FIRMWARE
.err:
        stc
        ret
.ok:
        clc
        ret

; ---------------------------------------------------------------------------
; fw_find_volumes: RCX = a table to fill with volume handles, RDX = its
; size (how many fit). Returns RAX = how many were found (at most RDX).
; ---------------------------------------------------------------------------
fw_find_volumes:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48 + 16            ; shadow, the 5th argument, 2 locals
        mov     rdi, rcx
        mov     rsi, rdx
        mov     qword [rsp + 48], 0     ; the count
        mov     qword [rsp + 56], 0     ; the firmware's buffer
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.LocateHandleBuffer], BY_PROTOCOL, addr SimpleFsGuid, 0, addr rsp + 48, addr rsp + 56
        xor     ebx, ebx                ; RBX = handles copied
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
        mov     rcx, [rsp + 56]         ; give the firmware its buffer back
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
; fw_open_volume: RCX = a volume handle. Returns RAX = its top folder (an
; open file protocol). Carry set on failure.
; ---------------------------------------------------------------------------
fw_open_volume:
        sub     rsp, 40 + 32
        mov     rdx, rcx
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.HandleProtocol], rdx, addr SimpleFsGuid, addr rsp + 40
        call    fw_status
        jc      .out
        mov     rax, [rsp + 40]         ; the Simple File System protocol
        uefi    [rax + SIMPLE_FS.OpenVolume], rax, addr rsp + 48
        call    fw_status
        jc      .out
        mov     rax, [rsp + 48]
.out:
        lea     rsp, [rsp + 40 + 32]
        ret

; ---------------------------------------------------------------------------
; fw_volume_info: RCX = a volume's top folder, RDX = a 512-byte buffer for
; an EFI_FILE_SYSTEM_INFO. Carry set on failure.
; ---------------------------------------------------------------------------
fw_volume_info:
        sub     rsp, 40 + 16
        mov     qword [rsp + 40], 512   ; in: the buffer's size
        mov     r9, rdx
        mov     rax, rcx
        uefi    [rax + FILE.GetInfo], rax, addr FsInfoGuid, addr rsp + 40, r9
        call    fw_status
        lea     rsp, [rsp + 40 + 16]
        ret

; ---------------------------------------------------------------------------
; fw_loaded_image: Returns RAX = our own Loaded Image protocol.
; ---------------------------------------------------------------------------
fw_loaded_image:
        sub     rsp, 40 + 16
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.HandleProtocol], [ImageHandle], addr LoadedImageGuid, addr rsp + 40
        call    fw_status
        jc      .out
        mov     rax, [rsp + 40]
.out:
        lea     rsp, [rsp + 40 + 16]
        ret

; ---------------------------------------------------------------------------
; fw_boot_volume: Returns RAX = the handle of the volume we started from.
; ---------------------------------------------------------------------------
fw_boot_volume:
        sub     rsp, 40
        call    fw_loaded_image
        jc      .out
        mov     rax, [rax + LOADED_IMAGE.DeviceHandle]
.out:
        lea     rsp, [rsp + 40]
        ret

; @book-begin bootfolder
; ---------------------------------------------------------------------------
; fw_boot_folder: RCX = a buffer (at least 256 bytes). Writes the folder
; SP-DOS's own file is in, as an 8-bit path with / between names and no
; volume name, such as "/EFI/BOOT". Carry set if it can't be found.
;
; The firmware describes our file with a "device path": a list of nodes,
; each starting with a type, a subtype and its length. The one with type 4
; (media) and subtype 4 (file path) holds the file's path as 16-bit text,
; for example \EFI\BOOT\BOOTX64.EFI. We copy it, turning \ into /, then cut
; off the file's own name.
; ---------------------------------------------------------------------------
fw_boot_folder:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        mov     byte [rbx], 0
        call    fw_loaded_image
        jc      .out
        mov     rdx, [rax + LOADED_IMAGE.FilePath]
.node:
        mov     al, [rdx]               ; type
        cmp     al, 0x7F                ; the end of the device path
        je      .none
        cmp     al, 4
        jne     .next
        cmp     byte [rdx + 1], 4
        je      .found
.next:
        movzx   eax, word [rdx + 2]     ; this node's length
        test    eax, eax
        jz      .none
        add     rdx, rax
        jmp     .node
.found:
        add     rdx, 4                  ; the 16-bit path follows the header
        xor     ecx, ecx
        xor     r8d, r8d                ; R8 = just past the last /
.copy:
        movzx   eax, word [rdx + rcx*2]
        test    eax, eax
        jz      .copied
        cmp     ecx, 250
        jae     .copied
        cmp     eax, '\'
        jne     .store
        mov     eax, '/'
        mov     r8, rcx                 ; remember where the last / is
.store:
        mov     [rbx + rcx], al
        inc     rcx
        jmp     .copy
.copied:
        mov     byte [rbx + r8], 0      ; cut off the file name
        clc
        jmp     .out
.none:
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; fw_open: open a file or folder.
;   RCX = an open folder (or a volume's top folder) to start from
;   RDX = the path from there, 16-bit, with \ between names
;   R8  = mode (FILE_MODE_READ, + FILE_MODE_WRITE, + FILE_MODE_CREATE)
;   R9  = attributes, when creating (FILE_DIRECTORY makes a folder)
; Returns RAX = the open file. Carry set (and an SP-DOS error) on failure.
; ---------------------------------------------------------------------------
fw_open:
        sub     rsp, 48 + 24
        mov     [rsp + 32], r9          ; argument 5: attributes
        mov     r9, r8                  ; argument 4: mode
        mov     r8, rdx                 ; argument 3: name
        lea     rdx, [rsp + 48]         ; argument 2: where the new handle goes
        mov     rax, rcx                ; argument 1: This
        call    qword [rax + FILE.Open]
        call    fw_status
        jc      .out
        mov     rax, [rsp + 48]
.out:
        lea     rsp, [rsp + 48 + 24]
        ret

; ---------------------------------------------------------------------------
; fw_close: RCX = an open file. Closes it.
; ---------------------------------------------------------------------------
fw_close:
        sub     rsp, 40
        mov     rax, rcx
        uefi    [rax + FILE.Close], rax
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; fw_file_info: RCX = an open file, RDX = a buffer, R8 = its size.
; Fills the buffer with an EFI_FILE_INFO. Carry set on failure.
; ---------------------------------------------------------------------------
fw_file_info:
        sub     rsp, 40 + 16
        mov     [rsp + 40], r8
        mov     r9, rdx
        mov     rax, rcx
        uefi    [rax + FILE.GetInfo], rax, addr FileInfoGuid, addr rsp + 40, r9
        call    fw_status
        lea     rsp, [rsp + 40 + 16]
        ret

; ---------------------------------------------------------------------------
; fw_read: RCX = an open file, RDX = a buffer, R8 = bytes wanted.
; Returns RAX = bytes read (0 at the end of the file). Carry on error.
; ---------------------------------------------------------------------------
fw_read:
        sub     rsp, 40 + 16
        mov     [rsp + 40], r8          ; in: wanted; out: read
        mov     r9, rdx
        mov     rax, rcx
        uefi    [rax + FILE.Read], rax, addr rsp + 40, r9
        call    fw_status
        jc      .out
        mov     rax, [rsp + 40]
.out:
        lea     rsp, [rsp + 40 + 16]
        ret

; ---------------------------------------------------------------------------
; fw_write: RCX = an open file, RDX = the bytes, R8 = how many.
; Returns RAX = bytes written. Carry on error.
; ---------------------------------------------------------------------------
fw_write:
        sub     rsp, 40 + 16
        mov     [rsp + 40], r8
        mov     r9, rdx
        mov     rax, rcx
        uefi    [rax + FILE.Write], rax, addr rsp + 40, r9
        call    fw_status
        jc      .out
        mov     rax, [rsp + 40]
.out:
        lea     rsp, [rsp + 40 + 16]
        ret

; ---------------------------------------------------------------------------
; fw_set_pos: RCX = an open file, RDX = the new position (bytes from the
; start). Carry on error.
; ---------------------------------------------------------------------------
fw_set_pos:
        sub     rsp, 40
        mov     rax, rcx
        uefi    [rax + FILE.SetPosition], rax, rdx
        call    fw_status
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; fw_get_pos: RCX = an open file. Returns RAX = its position.
; ---------------------------------------------------------------------------
fw_get_pos:
        sub     rsp, 40 + 16
        mov     rax, rcx
        uefi    [rax + FILE.GetPosition], rax, addr rsp + 40
        call    fw_status
        jc      .out
        mov     rax, [rsp + 40]
.out:
        lea     rsp, [rsp + 40 + 16]
        ret

; ---------------------------------------------------------------------------
; fw_flush: RCX = an open file. Writes out anything waiting in memory.
; ---------------------------------------------------------------------------
fw_flush:
        sub     rsp, 40
        mov     rax, rcx
        uefi    [rax + FILE.Flush], rax
        call    fw_status
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; fw_delete: RCX = an open file. Deletes it (and closes it). Carry on error.
; The firmware answers "not deleted" with a warning, which has no top bit, so
; fw_status would take it for success. Here it's an error.
; ---------------------------------------------------------------------------
fw_delete:
        sub     rsp, 40
        mov     rax, rcx
        uefi    [rax + FILE.Delete], rax
        cmp     rax, EFI_WARN_DELETE_FAILURE
        jne     .status
        mov     rax, EFI_ACCESS_DENIED
.status:
        call    fw_status
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; fw_set_info: RCX = an open file, RDX = a GUID (which kind of record),
; R8 = the record's size, R9 = the record. Carry on error.
; ---------------------------------------------------------------------------
fw_set_info:
        sub     rsp, 40
        mov     rax, rcx
        uefi    [rax + FILE.SetInfo], rax, rdx, r8, r9
        call    fw_status
        lea     rsp, [rsp + 40]
        ret

section '.data' data readable writeable

; GUIDs: the firmware's 128-bit names for each kind of protocol and record.
; They're stored as a 32-bit number, two 16-bit numbers, then 8 bytes.
SimpleFsGuid    dd 0x964E5B22
                dw 0x6459, 0x11D2
                db 0x8E, 0x39, 0x00, 0xA0, 0xC9, 0x69, 0x72, 0x3B
LoadedImageGuid dd 0x5B1B31A1
                dw 0x9562, 0x11D2
                db 0x8E, 0x3F, 0x00, 0xA0, 0xC9, 0x69, 0x72, 0x3B
FileInfoGuid    dd 0x09576E92
                dw 0x6D3F, 0x11D2
                db 0x8E, 0x39, 0x00, 0xA0, 0xC9, 0x69, 0x72, 0x3B
FsInfoGuid      dd 0x09576E93
                dw 0x6D3F, 0x11D2
                db 0x8E, 0x39, 0x00, 0xA0, 0xC9, 0x69, 0x72, 0x3B
FsLabelGuid     dd 0xDB47D7D3
                dw 0xFE81, 0x11D3
                db 0x9A, 0x35, 0x00, 0x90, 0x27, 0x3F, 0xC1, 0x4D
