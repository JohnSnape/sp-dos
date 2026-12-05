; ===========================================================================
; SP-DOS - kernel\memory.asm
;
; Chapter 8: SP-DOS's memory manager.
;
; At start-up the kernel takes nearly all of the free memory from the
; firmware, the *heap*, and from then on hands out blocks of it itself.
; Every block, used or free, starts with a 32-byte header, the same idea
; as MS-DOS's memory control blocks:
;
;   offset  0   'SPMB'          a signature, to catch bad addresses
;   offset  4   1 = in use, 0 = free, 2 = a gap in the memory
;   offset  8   size of the data that follows (a multiple of 16)
;   offset 16   address of the previous block's header (0 for the first)
;   offset 24   the program that owns it (chapter 17; 0 = SP-DOS)
;   offset 32   the data itself: what the caller gets
;
; The blocks lie one after another, so the next block's header is always
; at (this header + 32 + size). The computer's free memory is in several
; pieces, with gaps between them that aren't ours; each gap is covered by a
; block of its own, which is never handed out or freed.
;
;   mem_init        take the heap from the firmware
;   mem_release     give it back, when SP-DOS ends
;   mem_alloc       hand out a block          (DOS_ALLOC)
;   mem_free        give a block back         (DOS_FREE)
;   mem_resize      change a block's size     (DOS_RESIZE)
;   mem_info        how much is used and free (DOS_MEMINFO)
;   low_alloc       a block below 2 GB, straight from the firmware
;                                             (DOS_ALLOCLOW)
; ===========================================================================

SPARE_PAGES     = 16384                 ; leave at least 64 MB free
MB_GAP          = 2                     ; MB.Used for a gap
HDR_SIZE        = 32
MB_SIGNATURE    = 'SPMB'
MB.Signature    = 0
MB.Used         = 4
MB.Size         = 8
MB.Prev         = 16
MB.Owner        = 24

section '.text' code executable readable

; @book-begin meminit
; ---------------------------------------------------------------------------
; mem_init: take the heap from the firmware. Carry set on error.
;
; The firmware needs memory too, and so do programs when they're loaded, so
; some is put aside first: a sixteenth of the computer's memory, or 64 MB if
; that's more, all in one piece below 2 GB. Then every other piece of free
; memory of 1 MB or more goes into the heap, lowest first, and at the end
; the part put aside is given back.
; ---------------------------------------------------------------------------
mem_init:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        call    fw_memory_map           ; RAX = the computer's memory
        jc      .out
        shr     rax, 12 + 4             ; in pages (12), a sixteenth of it (4)
        mov     esi, SPARE_PAGES        ; RSI = pages to put aside
        cmp     rax, rsi
        jbe     .aside
        mov     rsi, rax
.aside:
        mov     rcx, rsi
        call    fw_alloc_low
        mov     rdi, rax                ; RDI = where they are
        jnc     .take
        shr     rsi, 1                  ; not that much in one piece: try half
        jnz     .aside
        xor     edi, edi                ; (nothing at all)
.take:
        mov     ebx, 0x100000           ; leave the first 1 MB alone
.piece:
        mov     rcx, rbx
        call    fw_next_free            ; RAX = start, RDX = pages
        jc      .taken
        mov     r12, rax                ; R12 = where this piece starts
        mov     rbx, rdx
        shl     rbx, 12
        add     rbx, rax                ; RBX = where it ends: look there next
        mov     rcx, rdx
        mov     rdx, rax
        call    fw_alloc_at
        jc      .piece                  ; (the firmware won't: leave it out)
        mov     rcx, r12
        mov     rdx, rbx
        call    mem_add
        jmp     .piece
.taken:
        test    rdi, rdi
        jz      .check
        mov     rcx, rdi                ; give back what we put aside
        mov     rdx, rsi
        call    fw_free_pages
.check:
        mov     eax, ERR_NO_MEMORY
        cmp     qword [HeapStart], 1    ; carry set if it's still 0
.out:
        lea     rsp, [rsp + 40]         ; (LEA doesn't change the carry flag)
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; mem_add: add a piece of memory to the end of the heap, as one free block.
;   RCX = where it starts, RDX = where it ends.
; ---------------------------------------------------------------------------
mem_add:
        xor     r9d, r9d                ; R9 = the block before it: none
        mov     r8, [HeapEnd]
        test    r8, r8
        jz      .first
        ; Not the first piece. The last 32 bytes of the one before become
        ; the header of a block that covers the gap between them.
        mov     rax, [LastBlock]
        sub     qword [rax + MB.Size], HDR_SIZE
        lea     r9, [r8 - HDR_SIZE]
        mov     dword [r9 + MB.Signature], MB_SIGNATURE
        mov     dword [r9 + MB.Used], MB_GAP
        mov     [r9 + MB.Prev], rax
        mov     qword [r9 + MB.Owner], 0
        mov     rax, rcx
        sub     rax, r8                 ; the gap's size
        mov     [r9 + MB.Size], rax
        jmp     .block
.first:
        mov     [HeapStart], rcx
.block:
        mov     dword [rcx + MB.Signature], MB_SIGNATURE
        mov     dword [rcx + MB.Used], 0
        mov     [rcx + MB.Prev], r9
        mov     rax, rdx
        sub     rax, rcx
        sub     rax, HDR_SIZE           ; all of it but this header
        mov     [rcx + MB.Size], rax
        mov     [LastBlock], rcx
        mov     [HeapEnd], rdx
        ret
; @book-end

; ---------------------------------------------------------------------------
; mem_release: give the whole heap back to the firmware, piece by piece, so
; that whatever the computer starts next finds its memory free. Only for
; when SP-DOS itself ends.
; ---------------------------------------------------------------------------
mem_release:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, [HeapStart]        ; RBX = where this piece starts
        mov     rsi, rbx                ; RSI = this block
.next:
        cmp     rsi, [HeapEnd]
        jae     .last
        mov     rax, [rsi + MB.Size]
        lea     rdi, [rsi + HDR_SIZE + rax]     ; RDI = the next block
        cmp     dword [rsi + MB.Used], MB_GAP
        jne     .step
        lea     rdx, [rsi + HDR_SIZE]   ; a gap: the piece ends here
        sub     rdx, rbx
        shr     rdx, 12
        mov     rcx, rbx
        call    fw_free_pages
        mov     rbx, rdi                ; the next piece starts after the gap
.step:
        mov     rsi, rdi
        jmp     .next
.last:
        mov     rdx, [HeapEnd]
        sub     rdx, rbx
        shr     rdx, 12
        mov     rcx, rbx
        call    fw_free_pages
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; @book-begin alloc
; ---------------------------------------------------------------------------
; mem_alloc: RCX = bytes wanted.
;   Returns RAX = address of the block's data; carry set (RAX =
;   ERR_NO_MEMORY) if there's no free block big enough.
;
; "First fit": walk the blocks from the start and take the first free one
; that is big enough. If it's much bigger than needed, split it, and leave
; the rest as a new free block just after.
; ---------------------------------------------------------------------------
mem_alloc:
        add     rcx, 15                 ; round up to a multiple of 16
        jc      .none                   ; (nearly 2^64: nobody has that)
        and     rcx, -16
        jnz     .search
        mov     ecx, 16                 ; (asking for 0 bytes gets 16)
.search:
        mov     rax, [HeapStart]
.next:
        cmp     rax, [HeapEnd]
        jae     .none
        cmp     dword [rax + MB.Used], 0
        jne     .skip
        cmp     [rax + MB.Size], rcx
        jae     .found
.skip:
        mov     rdx, [rax + MB.Size]
        lea     rax, [rax + HDR_SIZE + rdx]     ; the next block
        jmp     .next
.found:
        ; Split if what's left over could hold a header and 16 bytes.
        mov     rdx, [rax + MB.Size]
        sub     rdx, rcx                ; RDX = bytes left over
        cmp     rdx, HDR_SIZE + 16
        jb      .take_all
        lea     r8, [rax + HDR_SIZE + rcx]      ; R8 = the new free block
        mov     dword [r8 + MB.Signature], MB_SIGNATURE
        mov     dword [r8 + MB.Used], 0
        sub     rdx, HDR_SIZE
        mov     [r8 + MB.Size], rdx
        mov     [r8 + MB.Prev], rax
        mov     [rax + MB.Size], rcx
        call    .fix_next_prev          ; the block after R8 points back to it
.take_all:
        mov     dword [rax + MB.Used], 1
        mov     rdx, [ProgLevel]        ; who it belongs to (chapter 17)
        mov     [rax + MB.Owner], rdx
        add     rax, HDR_SIZE           ; the caller gets the data, not the header
        clc
        ret
.none:
        mov     eax, ERR_NO_MEMORY
        stc
        ret

; .fix_next_prev: R8 = a block; make the block after it point back to it.
.fix_next_prev:
        mov     r9, [r8 + MB.Size]
        lea     r9, [r8 + HDR_SIZE + r9]
        cmp     r9, [HeapEnd]
        jae     .fixed
        mov     [r9 + MB.Prev], r8
.fixed:
        ret
; @book-end

; ---------------------------------------------------------------------------
; mem_check: RCX = an address a caller says it got from mem_alloc.
;   Returns RAX = its header; carry set (RAX = ERR_BAD_ADDRESS) if it isn't
;   a block in use.
; ---------------------------------------------------------------------------
mem_check:
        lea     rax, [rcx - HDR_SIZE]
        cmp     rax, [HeapStart]
        jb      .bad
        cmp     rax, [HeapEnd]
        jae     .bad
        cmp     dword [rax + MB.Signature], MB_SIGNATURE
        jne     .bad
        cmp     dword [rax + MB.Used], 1
        jne     .bad
        clc
        ret
.bad:
        mov     eax, ERR_BAD_ADDRESS
        stc
        ret

; @book-begin free
; ---------------------------------------------------------------------------
; mem_free: RCX = address of a block's data, as mem_alloc gave it.
;   Carry set (RAX = ERR_BAD_ADDRESS) if it isn't a block in use.
;
; The block is marked free, then joined with the block after it and the
; block before it if they are free too, so free space never ends up in
; many small pieces next to each other.
; ---------------------------------------------------------------------------
mem_free:
        call    mem_check
        jc      .out
        mov     dword [rax + MB.Used], 0
        call    mem_merge_next          ; join with the next block if free
        mov     rcx, [rax + MB.Prev]
        test    rcx, rcx
        jz      .done
        cmp     dword [rcx + MB.Used], 0
        jne     .done
        mov     rax, rcx                ; the previous block is free:
        call    mem_merge_next          ; join this block onto it
.done:
        clc
.out:
        ret

; mem_merge_next: RAX = a free block. If the block after it is free too,
; swallow it. Keeps RAX.
mem_merge_next:
        mov     rdx, [rax + MB.Size]
        lea     r8, [rax + HDR_SIZE + rdx]      ; R8 = the next block
        cmp     r8, [HeapEnd]
        jae     .no
        cmp     dword [r8 + MB.Used], 0
        jne     .no
        mov     r9, [r8 + MB.Size]
        lea     rdx, [rdx + HDR_SIZE + r9]      ; this size + its header + its size
        mov     [rax + MB.Size], rdx
        mov     dword [r8 + MB.Signature], 0    ; it's no longer a block
        mov     r8, rax
        call    mem_alloc.fix_next_prev
.no:
        ret
; @book-end

; ---------------------------------------------------------------------------
; mem_free_owned: RCX = a program's level. Free every block it still has,
; for when it ends (chapter 17). Freeing joins blocks together, so after
; each one the walk starts again from the beginning.
; ---------------------------------------------------------------------------
mem_free_owned:
        push    rbx
        mov     rbx, rcx
.again:
        mov     rax, [HeapStart]
.next:
        cmp     rax, [HeapEnd]
        jae     .done
        cmp     dword [rax + MB.Used], 0
        je      .skip
        cmp     [rax + MB.Owner], rbx
        jne     .skip
        lea     rcx, [rax + HDR_SIZE]
        call    mem_free
        jmp     .again
.skip:
        mov     rdx, [rax + MB.Size]
        lea     rax, [rax + HDR_SIZE + rdx]
        jmp     .next
.done:
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; mem_resize: RCX = a block's data address, RDX = the new size wanted.
;   Returns RAX = the block's data address, which may have moved; carry set
;   on error (RAX = ERR_BAD_ADDRESS or ERR_NO_MEMORY; the old block is
;   untouched then).
; Simple approach: if it already fits, keep it; otherwise allocate a new
; block, copy the data across, and free the old one.
; ---------------------------------------------------------------------------
mem_resize:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, rcx                ; RBX = old data
        mov     rsi, rdx                ; RSI = new size
        call    mem_check
        jc      .out
        cmp     [rax + MB.Size], rsi
        jae     .same                   ; big enough already
        mov     rdi, [rax + MB.Size]    ; RDI = bytes to copy
        mov     rcx, rsi
        call    mem_alloc
        jc      .out
        xor     ecx, ecx
.copy:
        cmp     rcx, rdi
        jae     .copied
        mov     dl, [rbx + rcx]
        mov     [rax + rcx], dl
        inc     rcx
        jmp     .copy
.copied:
        mov     rsi, rax
        mov     rcx, rbx
        call    mem_free
        mov     rax, rsi
        clc
        jmp     .out
.same:
        mov     rax, rbx
        clc
.out:
        lea     rsp, [rsp + 32]         ; (LEA doesn't change the carry flag)
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; mem_info: RCX = a table of 6 quadwords to fill in:
;   0  heap size          8  bytes in use       16  bytes free
;   24 largest free block 32 blocks in use      40  (spare)
; ---------------------------------------------------------------------------
mem_info:
        mov     r8, rcx
        xor     edx, edx
        mov     [r8 + 8], rdx
        mov     [r8 + 16], rdx
        mov     [r8 + 24], rdx
        mov     [r8 + 32], rdx
        mov     rax, [HeapEnd]
        sub     rax, [HeapStart]
        mov     [r8], rax
        mov     rax, [HeapStart]
.next:
        cmp     rax, [HeapEnd]
        jae     .done
        mov     rdx, [rax + MB.Size]
        cmp     dword [rax + MB.Used], 0
        jne     .used
        add     [r8 + 16], rdx
        cmp     rdx, [r8 + 24]
        jbe     .step
        mov     [r8 + 24], rdx
        jmp     .step
.used:
        cmp     dword [rax + MB.Used], MB_GAP
        jne     .ours
        sub     [r8], rdx               ; a gap isn't part of the heap
        jmp     .step
.ours:
        add     [r8 + 8], rdx
        inc     qword [r8 + 32]
.step:
        lea     rax, [rax + HDR_SIZE + rdx]
        jmp     .next
.done:
        clc
        ret

; @book-begin low
; ---------------------------------------------------------------------------
; low_alloc: RCX = bytes wanted.
;   Returns RAX = the address of a block below 2 GB, all zeros, where code
;   may run; carry set (RAX = ERR_NO_MEMORY) if there's no room.
;
; For a program that keeps its addresses in 32 bits (FASM, chapter 29). The
; heap could be anywhere, so these blocks come from the firmware, and
; LowTable remembers each one: its address (0 = this entry is free), how
; many pages, and the program that owns it.
; ---------------------------------------------------------------------------
LOW_MAX         = 8                     ; blocks at once, at most
LOW.Address     = 0
LOW.Pages       = 8
LOW.Owner       = 16
LOW_SIZE        = 24

low_alloc:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32                 ; 3 pushes + 32: RSP lined up on 16
        mov     rax, 0x80000000         ; 2 GB or more can't fit (and can't
        cmp     rcx, rax                ; overflow the sums below)
        jae     .none
        lea     rsi, [rcx + PAGE_SIZE - 1]
        shr     rsi, 12                 ; RSI = pages
        jz      .none                   ; (0 bytes)
        lea     rbx, [LowTable]         ; RBX = a free entry
        mov     ecx, LOW_MAX
.find:
        cmp     qword [rbx + LOW.Address], 0
        je      .found
        add     rbx, LOW_SIZE
        dec     ecx
        jnz     .find
.none:
        mov     eax, ERR_NO_MEMORY
        stc
        jmp     .out
.found:
        mov     rcx, rsi
        call    fw_alloc_low
        jc      .out
        mov     [rbx + LOW.Address], rax
        mov     [rbx + LOW.Pages], rsi
        mov     rcx, [ProgLevel]
        mov     [rbx + LOW.Owner], rcx
        mov     rdx, rax
        mov     rdi, rax                ; all zeros to start with
        mov     rcx, rsi
        shl     rcx, 12
        xor     eax, eax
        rep     stosb
        mov     rax, rdx
        clc
.out:
        lea     rsp, [rsp + 32]         ; (LEA keeps the carry flag)
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; low_free_owned: RCX = a program's level. Give back every low block it
; has, when it ends.
low_free_owned:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rdi, rcx
        lea     rbx, [LowTable]
        mov     esi, LOW_MAX
.next:
        mov     rcx, [rbx + LOW.Address]
        test    rcx, rcx
        jz      .skip
        cmp     [rbx + LOW.Owner], rdi
        jne     .skip
        mov     rdx, [rbx + LOW.Pages]
        call    fw_free_pages
        mov     qword [rbx + LOW.Address], 0
.skip:
        add     rbx, LOW_SIZE
        dec     esi
        jnz     .next
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

section '.data' data readable writeable

LowTable        rb      LOW_MAX * LOW_SIZE
HeapStart       dq      0
HeapEnd         dq      0
LastBlock       dq      0               ; the last piece's first block (mem_add)
