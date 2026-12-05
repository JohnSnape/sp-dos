; ===========================================================================
; SP-DOS - fw\firmware.asm
;
; Chapter 25: facts about the firmware and how SP-DOS was started, for the
; SYSINFO program. Real PCs differ in exactly these things (whose firmware,
; which UEFI version, whether Secure Boot is on, which device the PC
; started from), so they're the first things to look at when SP-DOS
; behaves differently on one machine.
;
;   fw_sysinfo      fill in a SYSINFO record        (DOS_SYSINFO)
;   fw_bool_var     read a one-byte firmware variable
;   fw_path_text    turn a device path into text
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; fw_sysinfo: RCX = a record of SI_SIZE bytes (see dos.inc). Fills it in.
; Anything the firmware can't say is left empty (text) or 0xFF (Secure
; Boot). Never fails.
; ---------------------------------------------------------------------------
fw_sysinfo:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, rcx                ; RBX = the record
        mov     rdi, rcx                ; start with every byte 0
        mov     ecx, SI_SIZE
        xor     eax, eax
        rep     stosb

        ; Who made the firmware, and their own revision number.
        mov     rax, [SystemTable]
        mov     rdx, [rax + SYSTEM_TABLE.FirmwareVendor]
        test    rdx, rdx
        jz      .revisions
        lea     rcx, [rbx + SI.Vendor]
        mov     r8d, 63
        call    utf16_to_str
.revisions:
        mov     rax, [SystemTable]
        mov     edx, [rax + SYSTEM_TABLE.FirmwareRevision]
        mov     [rbx + SI.FwRevision], edx
        mov     edx, [rax + SYSTEM_TABLE.Revision]
        mov     [rbx + SI.UefiRevision], edx

        ; Secure Boot: two of the firmware's variables say.
        lea     rcx, [v_secure_boot]
        call    fw_bool_var
        mov     [rbx + SI.SecureBoot], al
        lea     rcx, [v_setup_mode]
        call    fw_bool_var
        mov     [rbx + SI.SetupMode], al

        ; Where SP-DOS was started from: the device, then the file on it.
        call    fw_loaded_image
        jc      .done
        mov     rsi, rax                ; RSI = our Loaded Image protocol
        mov     rcx, [rsi + LOADED_IMAGE.DeviceHandle]
        call    fw_device_path
        mov     rcx, rax
        lea     rdx, [rbx + SI.BootDevice]
        mov     r8d, 255
        call    fw_path_text
        mov     rcx, [rsi + LOADED_IMAGE.FilePath]
        lea     rdx, [rbx + SI.BootFile]
        mov     r8d, 127
        call    fw_path_text
.done:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        clc
        ret

; @book-begin securevar
; ---------------------------------------------------------------------------
; fw_bool_var: RCX = the name of one of the firmware's global variables, a
; 16-bit string such as "SecureBoot". Returns AL = its value, 0 or 1, or
; 0xFF if the firmware has no such variable.
;
; Firmware variables are named settings the firmware keeps, many of them in
; flash memory so they survive switching off. Each belongs to a vendor,
; named by a GUID; UEFI's own standard ones belong to EFI_GLOBAL_VARIABLE.
; GetVariable(Name, &VendorGuid, &Attributes or 0, &DataSize, Data) copies
; one into our buffer; DataSize says how big the buffer is going in, and
; how big the value was coming out.
; ---------------------------------------------------------------------------
fw_bool_var:
        sub     rsp, 56
        mov     qword [rsp + 40], 1     ; DataSize: room for one byte
        mov     byte [rsp + 48], 0
        lea     rax, [rsp + 48]
        mov     [rsp + 32], rax         ; the fifth argument: Data
        mov     rax, [SystemTable]
        mov     rax, [rax + SYSTEM_TABLE.RuntimeServices]
        uefi    [rax + RUNTIME_SERVICES.GetVariable], rcx, addr GlobalVarGuid, 0, addr rsp + 40
        mov     rdx, rax
        mov     al, 0xFF                ; (MOV leaves the flags alone)
        test    rdx, rdx
        js      .out                    ; no such variable
        mov     al, [rsp + 48]
.out:
        add     rsp, 56
        ret
; @book-end

; ---------------------------------------------------------------------------
; fw_device_path: RCX = a handle. Returns RAX = its device path, or 0.
; ---------------------------------------------------------------------------
fw_device_path:
        sub     rsp, 40 + 16
        mov     qword [rsp + 40], 0
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.HandleProtocol], rcx, addr DevicePathGuid, addr rsp + 40
        mov     rdx, rax
        xor     eax, eax
        test    rdx, rdx
        js      .out
        mov     rax, [rsp + 40]
.out:
        add     rsp, 40 + 16
        ret

; @book-begin pathtext
; ---------------------------------------------------------------------------
; fw_path_text: RCX = a device path (or 0), RDX = a buffer, R8 = the most
; characters there's room for. Writes the path as 8-bit text, such as
; "PciRoot(0x0)/Pci(0x14,0x0)/USB(0x3,0x0)/HD(1,MBR,0x6E3F...)". Writes
; an empty string if the firmware can't turn it into text.
;
; A device path is the firmware's way of saying where a device is: a list
; of small records, each one step further from the processor (the PCI bus,
; then the USB controller, then port 3, then partition 1). The Device Path
; to Text protocol turns one into the text above, in a block of memory it
; allocates; we copy the text and give the memory back with FreePool.
; ---------------------------------------------------------------------------
fw_path_text:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48
        mov     byte [rdx], 0
        test    rcx, rcx
        jz      .out
        mov     rbx, rcx                ; RBX = the device path
        mov     rsi, rdx                ; RSI = the buffer
        mov     rdi, r8                 ; RDI = its room

        mov     rax, [PathToText]       ; found it already?
        test    rax, rax
        jnz     .have
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.LocateProtocol], addr DevPathTextGuid, 0, addr PathToText
        test    rax, rax
        js      .none
        mov     rax, [PathToText]
.have:
        ; ConvertDevicePathToText(Path, DisplayOnly, AllowShortcuts):
        ; DisplayOnly = 1 asks for the shorter form, meant for people.
        uefi    [rax + PATH_TO_TEXT.ConvertDevicePathToText], rbx, 1, 0
        test    rax, rax
        jz      .out                    ; it couldn't
        mov     [rsp + 32], rax
        mov     rcx, rsi
        mov     rdx, rax
        mov     r8, rdi
        call    utf16_to_str            ; 16-bit text to 8-bit
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.FreePool], [rsp + 32]
        jmp     .out
.none:
        mov     qword [PathToText], 0
.out:
        add     rsp, 48
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

section '.data' data readable writeable

PathToText      dq      0               ; the Device Path to Text protocol

v_secure_boot   du      'SecureBoot', 0 ; 1 if the firmware checks signatures
v_setup_mode    du      'SetupMode', 0  ; 1 if no Secure Boot keys are set up

; EFI_GLOBAL_VARIABLE: the vendor GUID of UEFI's own standard variables.
GlobalVarGuid   dd 0x8BE4DF61
                dw 0x93CA, 0x11D2
                db 0xAA, 0x0D, 0x00, 0xE0, 0x98, 0x03, 0x2B, 0x8C
; EFI_DEVICE_PATH_TO_TEXT_PROTOCOL
DevPathTextGuid dd 0x8B843E20
                dw 0x8132, 0x4852
                db 0x90, 0xCC, 0x55, 0x1A, 0x4E, 0x4A, 0x7F, 0x1C
