; ===========================================================================
; SP-DOS - fw\memory.asm
;
; Chapter 8: memory from the firmware.
;
;   fw_alloc_pages  ask the firmware for whole 4 KB pages
;   fw_alloc_low    the same, below 2 GB, for code (chapter 29)
;   fw_alloc_at     ask for the pages at one particular address
;   fw_free_pages   give pages back
;   fw_memory_map   read the firmware's memory map and add it up
;   fw_next_free    find the next big piece of free memory in the map
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; fw_alloc_pages: RCX = number of 4 KB pages, for data.
; fw_alloc_code:  the same, for a program's code (chapter 17). The firmware
;   may forbid running instructions from data memory, so a program has to
;   be loaded into memory marked as code.
;   Returns RAX = their address; carry set (RAX = ERR_NO_MEMORY) if the
;   firmware can't supply them.
; ---------------------------------------------------------------------------
fw_alloc_code:
        mov     edx, EFI_LOADER_CODE
        jmp     fw_alloc_type
fw_alloc_pages:
        mov     edx, EFI_LOADER_DATA
fw_alloc_type:
        sub     rsp, 40 + 16            ; shadow space + the address it fills in
        mov     r8, rcx
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.AllocatePages], ALLOCATE_ANY_PAGES, rdx, r8, addr rsp + 40
        test    rax, rax
        js      .fail
        mov     rax, [rsp + 40]
        add     rsp, 40 + 16
        clc
        ret
.fail:
        mov     eax, ERR_NO_MEMORY
        add     rsp, 40 + 16
        stc
        ret

; ---------------------------------------------------------------------------
; fw_alloc_at: RCX = number of 4 KB pages, RDX = the address they must start
;   at. Carry set (RAX = ERR_NO_MEMORY) if they aren't all free.
; ---------------------------------------------------------------------------
fw_alloc_at:
        sub     rsp, 40 + 16            ; shadow space + the address
        mov     r8, rcx
        mov     [rsp + 40], rdx
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.AllocatePages], ALLOCATE_ADDRESS, EFI_LOADER_DATA, r8, addr rsp + 40
        test    rax, rax
        js      fw_alloc_type.fail
        add     rsp, 40 + 16
        clc
        ret

; @book-begin fwlow
; ---------------------------------------------------------------------------
; fw_alloc_low: RCX = number of 4 KB pages, marked as code, all of them
;   below 2 GB, for a program that keeps its addresses in 32 bits.
;   Returns RAX = their address; carry set (RAX = ERR_NO_MEMORY) if there
;   aren't that many together down there.
; ---------------------------------------------------------------------------
fw_alloc_low:
        sub     rsp, 40 + 16            ; shadow space + the address
        mov     r8, rcx
        mov     qword [rsp + 40], 0x7FFFFFFF    ; in: the highest byte allowed
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.AllocatePages], ALLOCATE_MAX_ADDRESS, EFI_LOADER_CODE, r8, addr rsp + 40
        test    rax, rax
        js      fw_alloc_type.fail
        mov     rax, [rsp + 40]
        add     rsp, 40 + 16
        clc
        ret
; @book-end

; ---------------------------------------------------------------------------
; fw_free_pages: RCX = an address from fw_alloc_pages or fw_alloc_code,
; RDX = how many pages. Give them back to the firmware.
; ---------------------------------------------------------------------------
fw_free_pages:
        sub     rsp, 40
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.FreePages], rcx, rdx
        add     rsp, 40
        ret

; @book-begin memmap
; ---------------------------------------------------------------------------
; fw_memory_map: read the firmware's memory map and add it up.
;   Returns RAX = total bytes of memory the map describes as usable RAM
;           RDX = bytes nobody is using yet ("conventional" memory)
;   Carry set if the map couldn't be read.
;
; The map is a list of descriptors, one per stretch of memory, each saying
; where the stretch starts, how many pages it has, and what it's used for.
; ---------------------------------------------------------------------------
fw_memory_map:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48 + 32            ; shadow space, stack argument, locals
        mov     qword [rsp + 48], MAP_BYTES     ; in: room we have; out: bytes used
        mov     rax, [BootServices]
        ; GetMemoryMap(&Size, Map, &Key, &DescriptorSize, &DescriptorVersion)
        uefi    [rax + BOOT_SERVICES.GetMemoryMap], addr rsp + 48, addr MemoryMap, addr rsp + 56, addr rsp + 64, addr rsp + 72
        test    rax, rax
        js      .fail

        lea     rsi, [MemoryMap]        ; RSI = this descriptor
        mov     rdi, rsi
        add     rdi, [rsp + 48]         ; RDI = just past the last one
        mov     [MapEnd], rdi           ; (kept for fw_next_free)
        mov     rax, [rsp + 64]
        mov     [MapStep], rax
        xor     ebx, ebx                ; RBX = total bytes
        xor     r8d, r8d                ; R8  = free bytes
.next:
        cmp     rsi, rdi
        jae     .done
        mov     eax, [rsi + MEMDESC.Type]
        cmp     eax, EFI_CONVENTIONAL_MEMORY
        ja      .skip                   ; types above 7 aren't ordinary RAM
        test    eax, eax
        jz      .skip                   ; type 0 is reserved
        mov     rdx, [rsi + MEMDESC.NumberOfPages]
        shl     rdx, 12                 ; pages * 4096 = bytes
        add     rbx, rdx
        cmp     eax, EFI_CONVENTIONAL_MEMORY
        jne     .skip
        add     r8, rdx                 ; and it's free
.skip:
        add     rsi, [rsp + 64]         ; step by the firmware's descriptor size
        jmp     .next
.done:
        mov     rax, rbx
        mov     rdx, r8
        add     rsp, 48 + 32
        pop     rdi
        pop     rsi
        pop     rbx
        clc
        ret
.fail:
        mov     eax, ERR_FIRMWARE
        add     rsp, 48 + 32
        pop     rdi
        pop     rsi
        pop     rbx
        stc
        ret
; @book-end

; @book-begin nextfree
; ---------------------------------------------------------------------------
; fw_next_free: RCX = an address. Find the lowest free piece of memory that
;   starts there or above it, and is at least MIN_PIECE pages.
;   Returns RAX = where it starts, RDX = how many pages it has; carry set if
;   there are no more.
; ---------------------------------------------------------------------------
MIN_PIECE       = 256                   ; 256 x 4 KB = 1 MB

fw_next_free:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        call    fw_memory_map           ; read the map as it is now
        jc      .out
        lea     rcx, [MemoryMap]        ; RCX = this descriptor
        mov     rax, -1                 ; RAX = the lowest start so far
.next:
        cmp     rcx, [MapEnd]
        jae     .done
        cmp     dword [rcx + MEMDESC.Type], EFI_CONVENTIONAL_MEMORY
        jne     .skip
        cmp     qword [rcx + MEMDESC.NumberOfPages], MIN_PIECE
        jb      .skip
        mov     r8, [rcx + MEMDESC.PhysicalStart]
        cmp     r8, rbx
        jb      .skip                   ; before where we're looking
        cmp     r8, rax
        jae     .skip                   ; we've seen a lower one
        mov     rax, r8
        mov     rdx, [rcx + MEMDESC.NumberOfPages]
.skip:
        add     rcx, [MapStep]
        jmp     .next
.done:
        cmp     rax, -1                 ; did we find one?
        je      .none
        clc
        jmp     .out
.none:
        stc
.out:
        lea     rsp, [rsp + 32]         ; (LEA doesn't change the carry flag)
        pop     rbx
        ret
; @book-end

section '.data' data readable writeable

MAP_BYTES       = 16384
MapEnd          dq      0               ; just past the last descriptor
MapStep         dq      0               ; the size of one descriptor
MemoryMap       rb      MAP_BYTES       ; room for a few hundred descriptors
