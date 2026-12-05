; ===========================================================================
; SP-DOS - fw\bootlist.asm
;
; Two things INSTALL asks the firmware:
;
;   fw_disk_name    what a disk calls itself            (DOS_DISKNAME)
;   fw_boot_add     put SP-DOS on the PC's boot list    (DOS_BOOTADD)
; ===========================================================================

DISK_INFO.Interface     = 0             ; a GUID: the kind of disk
DISK_INFO.Inquiry       = 16            ; (This, Data, &Size)
DISK_INFO.Identify      = 24            ; (This, Data, &Size)

BOOT_VAR_MAX            = 1024          ; bytes in the list, so 512 entries
OPTION_MAX              = 2048          ; bytes of an entry we look at
VAR_ATTRS               = 7             ; kept when the power is off, and
                                        ; readable before and after starting
section '.text' code executable readable

; ---------------------------------------------------------------------------
; fw_disk_name: RCX = a disk's handle, RDX = a buffer of 64 bytes. Copies the
; name the disk gives itself, without the spaces around it, or "".
;
; The Disk Info protocol passes on what the disk answered when the firmware
; asked what it is. Where the name is in that answer depends on the kind of
; disk. SATA disks have the letters of each pair the wrong way round. For NVMe
; disks the protocol doesn't have the name, so those are asked directly.
; ---------------------------------------------------------------------------
fw_disk_name:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48
        mov     rdi, rdx
        mov     byte [rdi], 0
        mov     [rsp + 32], rcx
        call    nvme_name               ; an NVMe disk?
        jnc     .copy
        mov     rcx, [rsp + 32]
        lea     rdx, [DiskInfoGuid]
        call    fw_protocol
        jc      .out
        mov     rbx, rax
        mov     dword [rsp + 40], IDENTIFY_MAX
        mov     eax, [rbx + DISK_INFO.Interface]
        cmp     eax, 0x9E498932         ; SATA
        je      .identify
        cmp     eax, 0x5E948FE3         ; IDE
        je      .identify
        uefi    [rbx + DISK_INFO.Inquiry], rbx, addr Identify, addr rsp + 40
        test    rax, rax
        js      .out
        lea     rsi, [Identify + 8]     ; SCSI and USB: maker, then name
        mov     ecx, 24
        jmp     .copy
.identify:
        uefi    [rbx + DISK_INFO.Identify], rbx, addr Identify, addr rsp + 40
        test    rax, rax
        js      .out
        lea     rsi, [Identify + 54]
        mov     ecx, 40
        xor     edx, edx
.swap:
        ror     word [rsi + rdx], 8
        add     edx, 2
        cmp     edx, 40
        jb      .swap
.copy:
        mov     r8, rdi                 ; R8 = the start
        xor     edx, edx                ; EDX = 1: there was a space
.char:
        lodsb
        cmp     al, ' '
        jbe     .space
        cmp     al, 0x7E
        ja      .space
        test    edx, edx
        jz      .put
        mov     byte [rdi], ' '
        inc     rdi
.put:
        stosb
        xor     edx, edx
        jmp     .next
.space:
        xor     edx, edx
        cmp     rdi, r8
        setne   dl
.next:
        dec     ecx
        jnz     .char
        mov     byte [rdi], 0
.out:
        add     rsp, 48
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; nvme_name: RCX = a disk's handle. If it's on an NVMe controller, ask that what
; it is: RSI = the name in its answer, ECX = its length. Carry set if it isn't.
;
; LocateDevicePath(&Guid, &Path, &Handle) goes along the disk's device path, and
; gives the last handle on it that has the protocol: the controller's. The
; command is "Identify", number 6, with 1 for the controller itself.
; ---------------------------------------------------------------------------
NVME.PassThru           = 8             ; (This, Namespace, &Packet, Event)

nvme_name:
        push    rbx
        sub     rsp, 48
        call    fw_device_path
        test    rax, rax
        jz      .no
        mov     [rsp + 40], rax
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.LocateDevicePath], addr NvmeGuid, addr rsp + 40, addr rsp + 32
        test    rax, rax
        js      .no
        mov     rcx, [rsp + 32]
        lea     rdx, [NvmeGuid]
        call    fw_protocol
        jc      .no
        mov     rbx, rax
        cmp     qword [NvmePage], 0     ; a page of memory for the answer
        jne     .ask
        mov     ecx, 1
        call    fw_alloc_pages
        jc      .no
        mov     [NvmePage], rax
.ask:
        lea     rcx, [NvmePacket]
        mov     rax, [NvmePage]
        mov     [rcx + 8], rax
        lea     rax, [NvmeCommand]
        mov     [rcx + 40], rax
        lea     rax, [NvmeAnswer]
        mov     [rcx + 48], rax
        uefi    [rbx + NVME.PassThru], rbx, 0, addr NvmePacket, 0
        test    rax, rax
        js      .no
        mov     rsi, [NvmePage]
        add     rsi, 24
        mov     ecx, 40
        clc
        jmp     .out
.no:
        stc
.out:
        lea     rsp, [rsp + 48]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; fw_boot_add: RCX = the part of a partition's device path that says which
; partition of which disk it is (part_node), RDX = 1 to have the PC start it
; first, 0 to put it at the end. Returns RAX = the entry's number. Carry set
; if the firmware wouldn't.
;
; The PC's list of things to start is in the firmware's own memory: a variable
; for each entry, called Boot0000, Boot0001 and so on (the number is in hex),
; and one called BootOrder with their numbers, in order. An entry is:
;   4 bytes flags (1: in use), 2 bytes the length of the path, a name, the path
; The path here starts at the partition, which is enough for the firmware to
; find it on any disk.
;
; An entry that's called SP-DOS already, from an earlier INSTALL, is used
; again. Everything else on the list stays as it is.
; ---------------------------------------------------------------------------
fw_boot_add:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 48
        mov     r12, rdx                ; R12 = first?
        mov     rsi, rcx
        lea     rdi, [BootOption]       ; put the entry together
        mov     dword [rdi], 1
        mov     word [rdi + 4], 42 + FILE_NODE + 4
        add     rdi, 6
        mov     rdx, rsi
        lea     rsi, [BootName]
        mov     ecx, BOOT_NAME_SIZE
        rep     movsb
        mov     rsi, rdx
        mov     ecx, 42
        rep     movsb
        lea     rsi, [BootFileNode]
        mov     ecx, FILE_NODE + 4
        rep     movsb

        ; The order the PC has now.
        lea     rcx, [v_order]
        lea     rdx, [BootOrder]
        mov     r8d, BOOT_VAR_MAX
        call    fw_get_var
        mov     rbx, rax                ; RBX = how many bytes (0: none)
        and     rbx, -2
        cmp     rbx, BOOT_VAR_MAX - 2
        ja      .fail

        ; Is there an SP-DOS on it already?
        xor     esi, esi
.look:
        cmp     rsi, rbx
        jae     .not_there
        lea     rax, [BootOrder]
        movzx   r13d, word [rax + rsi]
        add     rsi, 2
        call    .read_entry
        cmp     rax, OPTION_MAX         ; (too long to be ours)
        ja      .look
        cmp     rax, 6 + BOOT_NAME_SIZE
        jb      .look
        lea     rdi, [Identify + 6]
        lea     rdx, [BootName]
        mov     ecx, BOOT_NAME_SIZE
.same:
        mov     al, [rdi]
        cmp     al, [rdx]
        jne     .look
        inc     rdi
        inc     rdx
        dec     ecx
        jnz     .same
        jmp     .write                  ; R13 = its number

        ; No: the first number that nothing uses.
.not_there:
        xor     r13d, r13d
.free:
        call    .read_entry
        test    rax, rax
        jz      .write
        inc     r13d
        cmp     r13d, 0x1000
        jb      .free
        jmp     .fail

.write:
        mov     ecx, r13d
        call    .number
        mov     rax, [SystemTable]
        mov     rax, [rax + SYSTEM_TABLE.RuntimeServices]
        uefi    [rax + RUNTIME_SERVICES.SetVariable], addr v_entry, addr GlobalVarGuid, VAR_ATTRS, OPTION_SIZE, addr BootOption
        test    rax, rax
        js      .fail

        ; Its place in the order.
        lea     rdx, [BootOrder]
        xor     esi, esi                ; is it there?
.find:
        cmp     rsi, rbx
        jae     .absent
        cmp     [rdx + rsi], r13w
        je      .there
        add     rsi, 2
        jmp     .find
.there:
        test    r12, r12
        jz      .done                   ; (then it stays where it is)
        jmp     .shift
.absent:
        add     rbx, 2
        mov     [rdx + rsi], r13w
        test    r12, r12
        jz      .order
.shift:                                 ; those before it move up by one
        test    rsi, rsi
        jz      .front
        mov     ax, [rdx + rsi - 2]
        mov     [rdx + rsi], ax
        sub     rsi, 2
        jmp     .shift
.front:
        mov     [rdx], r13w
.order:
        mov     rax, [SystemTable]
        mov     rax, [rax + SYSTEM_TABLE.RuntimeServices]
        uefi    [rax + RUNTIME_SERVICES.SetVariable], addr v_order, addr GlobalVarGuid, VAR_ATTRS, rbx, addr BootOrder
        test    rax, rax
        js      .fail
.done:
        call    .read_entry             ; some firmware says yes and does
        cmp     rax, OPTION_SIZE        ; nothing: is it really there?
        jne     .fail
        mov     eax, r13d
        clc
        jmp     .out
.fail:
        mov     eax, ERR_FIRMWARE
        stc
.out:
        lea     rsp, [rsp + 48]
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; The entry with number R13, into Identify. Returns RAX = its size, or 0.
.read_entry:
        sub     rsp, 40
        mov     ecx, r13d
        call    .number
        lea     rcx, [v_entry]
        lea     rdx, [Identify]
        mov     r8d, OPTION_MAX
        call    fw_get_var
        add     rsp, 40
        ret

; The number ECX, as four hex digits, into v_entry's name.
.number:
        lea     rdx, [v_entry + 14]
        mov     r8d, 4
.digit:
        mov     eax, ecx
        and     eax, 15
        add     eax, '0'
        cmp     eax, '9'
        jbe     .put_digit
        add     eax, 'A' - '0' - 10
.put_digit:
        mov     [rdx], ax
        sub     rdx, 2
        shr     ecx, 4
        dec     r8d
        jnz     .digit
        ret

; ---------------------------------------------------------------------------
; fw_get_var: RCX = the name of a global variable, 16-bit, RDX = a buffer,
; R8 = its size. Returns RAX = the bytes in it, 0 if there's no such variable.
; If it doesn't fit, that's -1.
; ---------------------------------------------------------------------------
fw_get_var:
        sub     rsp, 56
        mov     [rsp + 40], r8
        mov     r10, rdx
        mov     rax, [SystemTable]
        mov     rax, [rax + SYSTEM_TABLE.RuntimeServices]
        uefi    [rax + RUNTIME_SERVICES.GetVariable], rcx, addr GlobalVarGuid, 0, addr rsp + 40, r10
        mov     rdx, EFI_NOT_FOUND
        cmp     rax, rdx
        je      .none
        test    rax, rax
        js      .too_big
        mov     rax, [rsp + 40]
        jmp     .out
.none:
        xor     eax, eax
        jmp     .out
.too_big:
        mov     rax, -1
.out:
        add     rsp, 56
        ret

section '.data' data readable writeable

IDENTIFY_MAX    = 4096
align 8
Identify        rb      IDENTIFY_MAX    ; a disk's answer, or a list entry
BootOrder       rb      BOOT_VAR_MAX
BootOption      rb      256

v_order         du      'BootOrder', 0
v_entry         du      'Boot0000', 0
BootName        du      'SP-DOS', 0
BOOT_NAME_SIZE  = $ - BootName
BootFileNode    db      4, 4            ; a step that names a file
                dw      FILE_NODE
                du      '\EFI\BOOT\BOOTX64.EFI', 0
FILE_NODE       = $ - BootFileNode
                db      0x7F, 0xFF, 4, 0        ; the path's end
OPTION_SIZE     = 6 + BOOT_NAME_SIZE + 42 + FILE_NODE + 4

align 8
NvmePage        dq      0
NvmePacket      dq      50000000        ; wait up to 5 seconds (in 100 ns)
                dq      0               ; where the answer goes
                dd      4096, 0
                dq      0, 0
                dq      0               ; (the queue for questions like this)
                dq      0, 0            ; the command, and how it went
NvmeCommand     dd      6               ; "Identify"
                dd      4               ; (the number in the sixth is used)
                dd      0, 0, 0
                dd      1, 0, 0, 0, 0, 0
NvmeAnswer      dd      4 dup 0

NvmeGuid        dd 0x52C78312
                dw 0x8EDC, 0x4233
                db 0x98, 0xF2, 0x1A, 0x1A, 0xA5, 0xE3, 0x88, 0xA5
DiskInfoGuid    dd 0xD432A67F
                dw 0x14DC, 0x484B
                db 0xB3, 0xBB, 0x3F, 0x02, 0x91, 0x84, 0x93, 0x27
