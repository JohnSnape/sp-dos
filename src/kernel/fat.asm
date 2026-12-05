; ===========================================================================
; SP-DOS - kernel\fat.asm
;
; Chapter 23: our own FAT driver, part 1: the volume, the FAT, directories.
;
; A FAT volume, from block 0 on:
;
;   +-------------+---------+---------+-----------+------------------------+
;   | boot sector | FAT 1   | FAT 2   | root      | data: clusters 2, 3,   |
;   | (+ reserved)|         | (a copy)| folder    | 4 ... (FAT32: the root |
;   |             |         |         | (12/16)   | folder is in here too) |
;   +-------------+---------+---------+-----------+------------------------+
;
; The data area is cut into clusters (a few blocks each). A file's bytes
; are in a chain of clusters: its folder entry says the first, and the
; FAT, a table with one entry per cluster, says which comes next (or
; that this is the last). FAT12, FAT16 and FAT32 differ only in how big
; those entries are: 12, 16 or 32 bits (of which FAT32 uses 28).
;
; A folder is a list of 32-byte entries: an 8.3 name, attributes, dates,
; the first cluster and the size. A long name is kept in extra entries
; just before the 8.3 one, 13 characters in each.
;
;   fat_mount_volume    read the boot sector and work out the layout
;   sec_read, sec_write a 512-byte block, through a small cache
;   fat_get, fat_set    a FAT entry (in every copy of the FAT)
;   fat_alloc, fat_free_chain
;   dir_slot            the Nth entry of a folder
;   dir_next            the next file in a folder, with its long name
;   dir_find            a name in a folder
;   dir_create_entry    a new name in a folder (8.3 + long-name entries)
; ===========================================================================

FAT_VOLS        = 48
SECTOR          = 512
CACHE_N         = 32                    ; blocks kept in memory
COUNT_SIZE      = 65536                 ; bytes of the FAT counted at a time
EOC             = 0x0FFFFFFF            ; "the end of the chain", any type
EOC_MIN         = 0x0FFFFFF8            ; (anything from here up is an end)
BAD_CLUSTER     = 0x0FFFFFF7

; One mounted volume.
FV.Handle       = 0                     ; the firmware's handle for it
FV.Io           = 8                     ; its Block I/O protocol
FV.Type         = 16                    ; 12, 16 or 32
FV.SecPerClus   = 24
FV.ClusBytes    = 32
FV.FatStart     = 40                    ; the first FAT's first block
FV.FatSecs      = 48                    ; blocks in each FAT
FV.NumFats      = 56
FV.RootStart    = 64                    ; FAT12/16: the root folder's block
FV.RootEnts     = 72                    ;           and how many entries
FV.DataStart    = 80                    ; cluster 2's first block
FV.Clusters     = 88                    ; how many clusters (2 to this + 1)
FV.RootClus     = 96                    ; FAT32: the root folder's cluster
FV.ReadOnly     = 104
FV.NextFree     = 112                   ; where to start looking for a free one
FV.LabelOff     = 120                   ; the label's offset in the boot sector
FV.MediaRO      = 128                   ; 1: the disk itself is read-only
FV.Internal     = 136                   ; disk_internal's answer (chapter 25)
FV.Free         = 144                   ; free clusters, or -1: not counted yet
FV_SIZE         = 152
; FV.ReadOnly: 0 writable, 1 a read-only disk, FV_GUARDED protected by GUARD
FV_GUARDED      = 2

; One cache entry: which volume and block its buffer holds.
CE.Vol          = 0                     ; (0: empty)
CE.Sector       = 8
CE_SIZE         = 16

; Folder entries.
DE.Name         = 0                     ; 11: "NAME    EXT"
DE.Attr         = 11
DE.Case         = 12                    ; 0x08 name, 0x10 extension in lower case
DE.CTimeTenth   = 13
DE.CTime        = 14
DE.CDate        = 16
DE.ADate        = 18
DE.ClusHi       = 20
DE.MTime        = 22
DE.MDate        = 24
DE.ClusLo       = 26
DE.Size         = 28
ATTR_VOLUME     = 0x08
ATTR_LFN        = 0x0F

section '.text' code executable readable

; @book-begin mount
; ---------------------------------------------------------------------------
; fat_mount_volume: RCX = a volume's firmware handle. Read its boot sector
; and work out where everything is. Returns RAX = its FV record; carry set
; if it isn't a FAT volume we can handle (512-byte blocks only).
; ---------------------------------------------------------------------------
fat_mount_volume:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rdi, rcx                ; RDI = the handle
        cmp     qword [CacheBuf], 0     ; the cache's memory, the first time
        jne     .find
        mov     ecx, CACHE_N * SECTOR / PAGE_SIZE
        call    fw_alloc_pages
        jc      .out
        mov     [CacheBuf], rax
.find:
        xor     ebx, ebx                ; this handle's record, if it had one
.look:
        cmp     rbx, FAT_VOLS
        jae     .new
        imul    rsi, rbx, FV_SIZE
        lea     rax, [FatVols]
        add     rsi, rax
        cmp     [rsi + FV.Handle], rdi
        je      .found
        inc     rbx
        jmp     .look
.new:
        xor     ebx, ebx                ; else an empty one
.empty:
        cmp     rbx, FAT_VOLS
        jae     .reuse
        imul    rsi, rbx, FV_SIZE
        lea     rax, [FatVols]
        add     rsi, rax
        cmp     qword [rsi + FV.Handle], 0
        je      .found
        inc     rbx
        jmp     .empty
        jmp     .found
.reuse:
        xor     ebx, ebx                ; or one no open file still uses
.unused:                                ; (devices come and go: chapter 24)
        cmp     rbx, FAT_VOLS
        jae     .no
        imul    rsi, rbx, FV_SIZE
        lea     rax, [FatVols]
        add     rsi, rax
        lea     rcx, [OpenFiles]
        xor     edx, edx
.used:
        cmp     edx, OF_MAX
        jae     .found
        cmp     qword [rcx + OF.InUse], 0
        je      .not_using
        cmp     [rcx + OF.Vol], rsi
        je      .in_use
.not_using:
        add     rcx, OF_SIZE
        inc     edx
        jmp     .used
.in_use:
        inc     rbx
        jmp     .unused
.found:
        mov     rcx, rsi                ; forget what the cache holds for it
        call    cache_forget
        mov     [rsi + FV.Handle], rdi
        mov     rcx, rdi
        lea     rdx, [BlockIoGuid]
        call    fw_protocol
        jc      .drop
        mov     [rsi + FV.Io], rax
        mov     rax, [rax + BLOCK_IO.Media]
        cmp     dword [rax + MEDIA.BlockSize], SECTOR
        jne     .drop
        movzx   ecx, byte [rax + MEDIA.ReadOnly]
        mov     [rsi + FV.MediaRO], rcx
        mov     rcx, rdi                ; one of the PC's own disks? (ch. 25)
        call    disk_internal
        mov     [rsi + FV.Internal], rax
        mov     rcx, rsi
        call    fv_set_guard            ; FV.ReadOnly from those two and GUARD

        mov     rcx, rsi                ; the boot sector
        xor     edx, edx
        xor     r8d, r8d
        call    sec_read
        jc      .drop
        mov     rbx, rax                ; RBX = it
        cmp     word [rbx + 510], 0xAA55
        jne     .drop
        cmp     word [rbx + 11], SECTOR ; bytes per block
        jne     .drop
        movzx   eax, byte [rbx + 13]    ; blocks per cluster: 1, 2, 4... 128
        test    eax, eax
        jz      .drop
        lea     ecx, [rax - 1]
        test    eax, ecx
        jnz     .drop
        mov     [rsi + FV.SecPerClus], rax
        shl     eax, 9
        mov     [rsi + FV.ClusBytes], rax
        movzx   eax, word [rbx + 14]    ; reserved blocks: the FAT follows
        test    eax, eax
        jz      .drop
        mov     [rsi + FV.FatStart], rax
        movzx   eax, byte [rbx + 16]    ; how many FATs
        test    eax, eax
        jz      .drop
        mov     [rsi + FV.NumFats], rax
        movzx   eax, word [rbx + 17]    ; root folder entries (0 on FAT32)
        mov     [rsi + FV.RootEnts], rax
        movzx   eax, word [rbx + 22]    ; blocks per FAT (FAT12/16)...
        test    eax, eax
        jnz     .fat_size
        mov     eax, [rbx + 36]         ; ...or (FAT32) here
.fat_size:
        test    eax, eax
        jz      .drop
        mov     [rsi + FV.FatSecs], rax
        movzx   r8d, word [rbx + 19]    ; R8 = blocks in the volume
        test    r8d, r8d
        jnz     .total
        mov     r8d, [rbx + 32]
.total:
        ; The root folder comes after the FATs; the data after that.
        mov     rax, [rsi + FV.FatSecs]
        mul     qword [rsi + FV.NumFats]
        add     rax, [rsi + FV.FatStart]
        mov     [rsi + FV.RootStart], rax
        mov     rcx, [rsi + FV.RootEnts]
        add     rcx, 15                 ; 16 entries to a block
        shr     rcx, 4
        add     rax, rcx
        mov     [rsi + FV.DataStart], rax
        mov     rcx, r8
        sub     rcx, rax                ; blocks for data...
        jbe     .drop
        mov     rax, rcx
        xor     edx, edx
        div     qword [rsi + FV.SecPerClus]
        mov     [rsi + FV.Clusters], rax        ; ...cut into clusters
        ; The type depends only on how many clusters there are.
        mov     qword [rsi + FV.Type], 12
        mov     qword [rsi + FV.LabelOff], 43
        cmp     rax, 4085
        jb      .typed
        mov     qword [rsi + FV.Type], 16
        cmp     rax, 65525
        jb      .typed
        mov     qword [rsi + FV.Type], 32
        mov     qword [rsi + FV.LabelOff], 71
        mov     eax, [rbx + 44]         ; FAT32's root folder cluster
        mov     [rsi + FV.RootClus], rax
.typed:
        mov     qword [rsi + FV.NextFree], 2
        mov     rax, rsi
        clc
        jmp     .out
.drop:
        mov     rcx, rsi
        call    cache_forget
        mov     qword [rsi + FV.Handle], 0
.no:
        mov     eax, ERR_BAD_NAME
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; cache_forget_all: empty the whole cache (after raw blocks were written,
; chapter 24: what it holds may no longer be what's on the disk), and the
; counts of free clusters with it.
; ---------------------------------------------------------------------------
cache_forget_all:
        lea     rdx, [FatVols]
        mov     eax, FAT_VOLS
.volume:
        mov     qword [rdx + FV.Free], -1
        add     rdx, FV_SIZE
        dec     eax
        jnz     .volume
        lea     rdx, [Cache]
        xor     eax, eax
.next:
        cmp     eax, CACHE_N
        jae     .done
        imul    r8, rax, CE_SIZE
        mov     qword [rdx + r8 + CE.Vol], 0
        inc     eax
        jmp     .next
.done:
        ret

; ---------------------------------------------------------------------------
; cache_forget: RCX = an FV. Empty every cache entry that belongs to it,
; and forget how many free clusters it has.
; ---------------------------------------------------------------------------
cache_forget:
        mov     qword [rcx + FV.Free], -1
        lea     rdx, [Cache]
        xor     eax, eax
.next:
        cmp     eax, CACHE_N
        jae     .done
        imul    r8, rax, CE_SIZE
        cmp     [rdx + r8 + CE.Vol], rcx
        jne     .skip
        mov     qword [rdx + r8 + CE.Vol], 0
.skip:
        inc     eax
        jmp     .next
.done:
        ret

; @book-begin cache
; ---------------------------------------------------------------------------
; sec_read: RCX = an FV, RDX = a block number, R8 = 1 for "I'm about to
; fill it all; don't read it, just clear it". Returns RAX = the block, in
; the cache (valid until 32 other blocks have been read). Carry set with
; an error code if it can't be read.
;
; The cache remembers the last 32 blocks used. A block that's already
; there isn't read again; otherwise the oldest entry makes way.
; ---------------------------------------------------------------------------
sec_read:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx                ; RSI = the FV
        mov     rdi, rdx                ; RDI = the block
        mov     r12, r8                 ; R12 = 1: clear, don't read
        lea     rbx, [Cache]
        xor     ecx, ecx
.look:
        cmp     ecx, CACHE_N
        jae     .miss
        imul    rax, rcx, CE_SIZE
        cmp     [rbx + rax + CE.Vol], rsi
        jne     .next
        cmp     [rbx + rax + CE.Sector], rdi
        jne     .next
        mov     rax, rcx                ; there already
        test    r12, r12
        jz      .have
        jmp     .entry                  ; (but it's to be cleared)
.next:
        inc     ecx
        jmp     .look
.miss:
        mov     rax, [CacheNext]        ; take the next entry round
        lea     rcx, [rax + 1]
        cmp     rcx, CACHE_N
        jb      .wrap
        xor     ecx, ecx
.wrap:
        mov     [CacheNext], rcx
.entry:
        imul    rcx, rax, CE_SIZE
        mov     qword [rbx + rcx + CE.Vol], 0
        mov     [rsp + 32], rax         ; (the entry's number)
        shl     rax, 9
        add     rax, [CacheBuf]
        test    r12, r12
        jz      .read
        mov     rdi, rax                ; clear it instead of reading
        mov     ecx, SECTOR
        mov     r8, rax
        xor     eax, eax
        rep     stosb
        mov     rax, r8
        mov     rdi, rdx                ; (RDX was the block number)
        jmp     .fill
.read:
        mov     rcx, [rsi + FV.Io]
        mov     rdx, rdi
        mov     r8d, SECTOR
        mov     r9, rax
        call    fw_read_blocks
        jc      .out
.fill:
        mov     rax, [rsp + 32]
        imul    rcx, rax, CE_SIZE
        mov     [rbx + rcx + CE.Vol], rsi
        mov     [rbx + rcx + CE.Sector], rdi
.have:
        shl     rax, 9
        add     rax, [CacheBuf]
        clc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; sec_write: RCX = an FV, RDX = a block number, R8 = that block in the
; cache (from sec_read, just changed). Write it to the disk now: every
; change goes straight to the disk ("write-through"), so pulling a USB
; stick out can never leave a change only half made in memory.
; ---------------------------------------------------------------------------
sec_write:
        sub     rsp, 40
        cmp     qword [rcx + FV.ReadOnly], 0
        jne     .protected
        mov     r9, r8
        mov     r8d, SECTOR
        mov     rcx, [rcx + FV.Io]
        call    fw_write_blocks
        jmp     .out
.protected:
        call    fv_protected_err        ; (RCX is still the FV)
.out:
        lea     rsp, [rsp + 40]
        ret
; @book-end

; @book-begin guardfv
; ---------------------------------------------------------------------------
; fv_set_guard: RCX = an FV. Works out whether it may be written, from what
; we know about its disk and whether GUARD is on (chapter 25):
;   a read-only disk                        -> 1, never
;   one of the PC's own disks, GUARD on     -> FV_GUARDED, not for now
;   SP-DOS's own partition, GUARD SYSTEM on -> FV_GUARDED too
;   anything else                           -> 0, yes
; Every routine that writes checks FV.ReadOnly, so this is the one place
; protection is decided.
; ---------------------------------------------------------------------------
fv_set_guard:
        xor     eax, eax
        cmp     qword [rcx + FV.MediaRO], 0
        je      .internal
        mov     eax, 1
        jmp     .set
.internal:
        cmp     qword [rcx + FV.Internal], 0
        je      .set
        cmp     qword [FV.Internal + rcx], OWN_SYSTEM
        je      .system
        cmp     qword [Guard], 0
        je      .set
        mov     eax, FV_GUARDED
        jmp     .set
.system:
        cmp     qword [GuardSystem], 0
        je      .set
        mov     eax, FV_GUARDED
.set:
        mov     [rcx + FV.ReadOnly], rax
        ret

; ---------------------------------------------------------------------------
; fat_guard_all: GUARD has changed: work out every mounted volume again.
; ---------------------------------------------------------------------------
fat_guard_all:
        lea     rcx, [FatVols]
        mov     edx, FAT_VOLS
.next:
        cmp     qword [rcx + FV.Handle], 0
        je      .skip
        call    fv_set_guard            ; (changes only RAX)
.skip:
        add     rcx, FV_SIZE
        dec     edx
        jnz     .next
        ret
; @book-end

; ---------------------------------------------------------------------------
; fv_protected_err: RCX = an FV that can't be written. Returns EAX = the
; reason, ERR_GUARDED or ERR_WRITE_PROTECTED, with the carry flag set.
; fv_protected_efi: the same, as RAX = an EFI status, for the routines
; that answer like the firmware's file protocol.
; ---------------------------------------------------------------------------
fv_protected_err:
        mov     eax, ERR_GUARDED
        cmp     qword [rcx + FV.ReadOnly], FV_GUARDED
        je      .out
        mov     eax, ERR_WRITE_PROTECTED
.out:
        stc
        ret

fv_protected_efi:
        mov     rax, EFI_SPDOS_GUARDED
        cmp     qword [rcx + FV.ReadOnly], FV_GUARDED
        je      .out
        mov     rax, EFI_WRITE_PROTECTED
.out:
        ret

; ---------------------------------------------------------------------------
; cluster_sector: RCX = an FV, RDX = a cluster. Returns RAX = its first
; block.
; ---------------------------------------------------------------------------
cluster_sector:
        lea     rax, [rdx - 2]
        mul     qword [rcx + FV.SecPerClus]
        add     rax, [rcx + FV.DataStart]
        ret

; fat_offset: RCX = an FV, RDX = a cluster. Returns RAX = the byte offset
; of its entry in the FAT.
fat_offset:
        mov     rax, rdx
        cmp     qword [rcx + FV.Type], 16
        je      .two
        ja      .four
        shr     rax, 1                  ; FAT12: one and a half bytes each
        add     rax, rdx
        ret
.two:
        add     rax, rax
        ret
.four:
        shl     rax, 2
        ret

; @book-begin fatget
; ---------------------------------------------------------------------------
; fat_get: RCX = an FV, RDX = a cluster. Returns RAX = its FAT entry: the
; next cluster, 0 (free), BAD_CLUSTER, or EOC (the last), whatever the
; FAT's type. Carry set if the FAT can't be read.
;
; FAT12 packs two entries into three bytes: an even cluster's entry is the
; low 12 bits of the 16 bits at its offset, an odd one's the high 12. Its
; two bytes can even be split across two blocks.
; ---------------------------------------------------------------------------
fat_get:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        mov     rdi, rdx
        call    fat_offset
        mov     rbx, rax                ; RBX = the byte offset
        mov     rdx, rax
        shr     rdx, 9
        add     rdx, [rsi + FV.FatStart]
        mov     rcx, rsi
        xor     r8d, r8d
        call    sec_read
        jc      .out
        mov     rdx, rbx
        and     edx, SECTOR - 1
        cmp     qword [rsi + FV.Type], 16
        je      .fat16
        ja      .fat32
        ; FAT12
        movzx   ecx, byte [rax + rdx]   ; the low byte
        cmp     edx, SECTOR - 1
        jne     .same_block
        push    rcx                     ; the high byte is in the next block
        sub     rsp, 8
        mov     rdx, rbx
        shr     rdx, 9
        add     rdx, [rsi + FV.FatStart]
        inc     rdx
        mov     rcx, rsi
        xor     r8d, r8d
        call    sec_read
        add     rsp, 8
        pop     rcx
        jc      .out
        movzx   eax, byte [rax]
        jmp     .both
.same_block:
        movzx   eax, byte [rax + rdx + 1]
.both:
        shl     eax, 8
        or      eax, ecx                ; the 16 bits
        test    edi, 1
        jz      .even
        shr     eax, 4
.even:
        and     eax, 0x0FFF
        cmp     eax, 0x0FF7
        jb      .done
        je      .bad
        jmp     .end
.fat16:
        movzx   eax, word [rax + rdx]
        cmp     eax, 0xFFF7
        jb      .done
        je      .bad
        jmp     .end
.fat32:
        mov     eax, [rax + rdx]
        and     eax, 0x0FFFFFFF
        cmp     eax, BAD_CLUSTER
        jb      .done
        je      .done
.end:
        mov     eax, EOC
        jmp     .done
.bad:
        mov     eax, BAD_CLUSTER
.done:
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; fat_set: RCX = an FV, RDX = a cluster, R8 = its new entry (0, a cluster
; or EOC). Written to every copy of the FAT. Carry set on an error.
; ---------------------------------------------------------------------------
fat_set:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 48                 ; shadow space + 16 bytes of our own
        mov     rsi, rcx                ; RSI = the FV
        mov     rdi, rdx                ; RDI = the cluster
        mov     r12, r8                 ; R12 = the value
        call    fat_offset
        mov     r13, rax                ; R13 = the byte offset
        xor     r14d, r14d              ; R14 = which copy
.copy:
        cmp     r14, [rsi + FV.NumFats]
        jae     .done
        mov     rax, r14
        mul     qword [rsi + FV.FatSecs]
        add     rax, [rsi + FV.FatStart]
        mov     r15, r13
        shr     r15, 9
        add     r15, rax                ; R15 = the block
        mov     rcx, rsi
        mov     rdx, r15
        xor     r8d, r8d
        call    sec_read
        jc      .out
        mov     rbx, rax                ; RBX = the block's bytes
        mov     rdx, r13
        and     edx, SECTOR - 1         ; RDX = where in it
        cmp     qword [rsi + FV.Type], 16
        je      .fat16
        ja      .fat32
        ; FAT12: change 12 of the 16 bits at RDX, which may be split
        ; across two blocks. Even cluster: the whole low byte and the low
        ; nibble of the high byte. Odd: the low byte's top nibble and the
        ; whole high byte.
        mov     eax, r12d
        and     eax, 0x0FFF
        mov     [rsp + 32], eax         ; the value
        mov     [rsp + 36], edx         ; where its low byte is
        mov     cl, [rbx + rdx]
        test    edi, 1
        jnz     .odd_low
        mov     cl, al
        jmp     .low_done
.odd_low:
        and     cl, 0x0F
        shl     al, 4
        or      cl, al
.low_done:
        mov     [rbx + rdx], cl
        mov     rcx, rsi
        mov     rdx, r15
        mov     r8, rbx
        call    sec_write
        jc      .out
        mov     edx, [rsp + 36]         ; the high byte: the same block, or
        inc     edx                     ; the first byte of the next
        mov     rcx, r15
        cmp     edx, SECTOR
        jb      .high_here
        inc     rcx
        xor     edx, edx
.high_here:
        mov     [rsp + 36], edx
        mov     [rsp + 40], rcx
        mov     rdx, rcx
        mov     rcx, rsi
        xor     r8d, r8d
        call    sec_read
        jc      .out
        mov     rbx, rax
        mov     edx, [rsp + 36]
        mov     eax, [rsp + 32]
        mov     cl, [rbx + rdx]
        test    edi, 1
        jnz     .odd_high
        and     cl, 0xF0
        shr     eax, 8
        or      cl, al
        jmp     .high_done
.odd_high:
        shr     eax, 4
        mov     cl, al
.high_done:
        mov     [rbx + rdx], cl
        mov     rcx, rsi
        mov     rdx, [rsp + 40]
        mov     r8, rbx
        call    sec_write
        jc      .out
        jmp     .next_copy
.fat16:
        mov     [rbx + rdx], r12w
        jmp     .write
.fat32:
        mov     eax, [rbx + rdx]        ; keep the top 4 bits
        and     eax, 0xF0000000
        mov     ecx, r12d
        and     ecx, 0x0FFFFFFF
        or      eax, ecx
        mov     [rbx + rdx], eax
.write:
        mov     rcx, rsi
        mov     rdx, r15
        mov     r8, rbx
        call    sec_write
        jc      .out
.next_copy:
        inc     r14
        jmp     .copy
.done:
        clc
.out:
        lea     rsp, [rsp + 48]
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; fat_alloc: RCX = an FV. Find a free cluster, mark it as the end of a
; chain, and return RAX = its number. Carry set (ERR_DISK_FULL) if there
; are none.
; ---------------------------------------------------------------------------
fat_alloc:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        mov     rbx, [rsi + FV.NextFree]        ; start where we left off
        mov     rdi, [rsi + FV.Clusters]        ; RDI = clusters left to try
.try:
        test    rdi, rdi
        jz      .full
        mov     rax, [rsi + FV.Clusters]
        inc     rax
        cmp     rbx, rax
        jbe     .in_range
        mov     ebx, 2                  ; past the last: wrap round
.in_range:
        mov     rcx, rsi
        mov     rdx, rbx
        call    fat_get
        jc      .out
        test    rax, rax
        jz      .free
        inc     rbx
        dec     rdi
        jmp     .try
.free:
        mov     rcx, rsi
        mov     rdx, rbx
        mov     r8d, EOC
        call    fat_set
        jc      .unsure
        cmp     qword [rsi + FV.Free], -1       ; one fewer, if we've counted
        je      .taken
        dec     qword [rsi + FV.Free]
.taken:
        lea     rax, [rbx + 1]
        mov     [rsi + FV.NextFree], rax
        mov     rax, rbx
        clc
        jmp     .out
.unsure:
        mov     qword [rsi + FV.Free], -1       ; (who knows what got written)
        stc
        jmp     .out
.full:
        mov     eax, ERR_DISK_FULL
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; fat_free_chain: RCX = an FV, RDX = a chain's first cluster (0: none).
; Mark every cluster in it free.
; ---------------------------------------------------------------------------
fat_free_chain:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        mov     rbx, rdx
.next:
        cmp     rbx, 2
        jb      .done
        mov     rax, [rsi + FV.Clusters]
        inc     rax
        cmp     rbx, rax
        ja      .done
        mov     rcx, rsi
        mov     rdx, rbx
        call    fat_get
        jc      .out
        mov     [rsp + 32], rax
        mov     rcx, rsi
        mov     rdx, rbx
        xor     r8d, r8d
        call    fat_set
        jc      .unsure
        cmp     qword [rsp + 32], 0     ; one more, unless it was free already
        je      .freed
        cmp     qword [rsi + FV.Free], -1       ; or we haven't counted
        je      .freed
        inc     qword [rsi + FV.Free]
.freed:
        mov     rbx, [rsp + 32]
        jmp     .next
.unsure:
        mov     qword [rsi + FV.Free], -1
        stc
        jmp     .out
.done:
        clc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; fat_count_free: RCX = an FV. Returns RAX = how many clusters are free.
;
; Every entry of the FAT has to be looked at, and a big stick's FAT is
; thousands of blocks: when they were read one by one through the cache,
; FILES took 7 seconds to start from a real 8 GB stick. So the FAT is read
; COUNT_SIZE bytes at a time, and the answer is kept in FV.Free, which fat_alloc and
; fat_free_chain keep right from then on. (The cache is written through, so
; what's on the disk is never out of date.)
;
; A FAT12 volume's FAT is 12 blocks at most, and its entries are awkward to
; pick apart, so that one still goes through fat_get.
; ---------------------------------------------------------------------------
fat_count_free:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rsi, rcx                ; RSI = the FV
        mov     rax, [rsi + FV.Free]    ; counted before?
        cmp     rax, -1
        jne     .out
        xor     edi, edi                ; RDI = free ones so far
        mov     ebx, 2                  ; RBX = the cluster we're at
        cmp     qword [rsi + FV.Type], 12
        je      .one_by_one
        cmp     qword [CountBuf], 0     ; the buffer, the first time
        jne     .have_buf
        mov     ecx, COUNT_SIZE / PAGE_SIZE
        call    fw_alloc_pages
        jc      .one_by_one             ; (no memory: the slow way)
        mov     [CountBuf], rax
.have_buf:
        mov     r12, [rsi + FV.FatStart]        ; R12 = the next block to read
        mov     r13, [rsi + FV.Clusters]
        add     r13, 2                  ; R13 = entries still to read,
                                        ; with the two that aren't clusters
.piece:
        mov     rcx, r13                ; what's left, in bytes...
        shl     rcx, 1
        cmp     qword [rsi + FV.Type], 16
        je      .bytes
        shl     rcx, 1
.bytes:
        add     rcx, SECTOR - 1         ; ...and whole blocks...
        and     rcx, -SECTOR
        mov     r8d, COUNT_SIZE         ; ...but no more than fits
        cmp     rcx, r8
        cmovb   r8, rcx
        mov     rcx, [rsi + FV.Io]
        mov     rdx, r12
        mov     r9, [CountBuf]
        call    fw_read_blocks
        jc      .partly
        add     r12, COUNT_SIZE / SECTOR
        mov     rdx, [CountBuf]
        mov     r8, rbx                 ; (2 in the first piece, then 0)
        cmp     qword [rsi + FV.Type], 16
        jne     .fat32
        mov     ecx, COUNT_SIZE / 2     ; ECX = entries in this piece
        cmp     r13, rcx
        cmovb   rcx, r13
        sub     r13, rcx
.next16:
        cmp     word [rdx + r8 * 2], 1  ; carry set if it's 0
        adc     rdi, 0
        inc     r8
        cmp     r8, rcx
        jb      .next16
        jmp     .more
.fat32:
        mov     ecx, COUNT_SIZE / 4
        cmp     r13, rcx
        cmovb   rcx, r13
        sub     r13, rcx
.next32:
        mov     eax, [rdx + r8 * 4]
        and     eax, 0x0FFFFFFF         ; (the top 4 bits don't count)
        cmp     eax, 1
        adc     rdi, 0
        inc     r8
        cmp     r8, rcx
        jb      .next32
.more:
        xor     ebx, ebx
        test    r13, r13
        jnz     .piece
        jmp     .counted

.one_by_one:
        mov     rax, [rsi + FV.Clusters]
        inc     rax
        cmp     rbx, rax
        ja      .counted
        mov     rcx, rsi
        mov     rdx, rbx
        call    fat_get
        jc      .partly
        test    rax, rax
        jnz     .used
        inc     rdi
.used:
        inc     rbx
        jmp     .one_by_one
.counted:
        mov     [rsi + FV.Free], rdi
.partly:                                ; (couldn't read it all: don't keep it)
        mov     rax, rdi
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; zero_cluster: RCX = an FV, RDX = a cluster. Fill it with zeros (a new
; folder's cluster must read as "no more entries").
; ---------------------------------------------------------------------------
zero_cluster:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        call    cluster_sector
        mov     rbx, rax                ; RBX = the block
        mov     rdi, [rsi + FV.SecPerClus]
.next:
        mov     rcx, rsi
        mov     rdx, rbx
        mov     r8d, 1                  ; (cleared, not read)
        call    sec_read
        jc      .out
        mov     rcx, rsi
        mov     rdx, rbx
        mov     r8, rax
        call    sec_write
        jc      .out
        inc     rbx
        dec     rdi
        jnz     .next
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; @book-begin slot
; ---------------------------------------------------------------------------
; dir_slot: RCX = an FV, RDX = a folder (its first cluster; 0 = the root
; folder of FAT12/16, which isn't in a cluster chain), R8 = an entry's
; number. Returns RAX = the entry (in the cache), RDX = its block, R8 =
; that block's start. Carry set past the folder's end.
; ---------------------------------------------------------------------------
dir_slot:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx
        mov     rdi, rdx
        mov     r12, r8                 ; R12 = the entry's number
        test    rdi, rdi
        jnz     .chain
        cmp     r12, [rsi + FV.RootEnts]        ; the fixed root folder
        jae     .end
        mov     rdx, r12
        shr     rdx, 4                  ; 16 entries to a block
        add     rdx, [rsi + FV.RootStart]
        jmp     .read
.chain:
        mov     rax, r12                ; which cluster of the chain...
        mov     rcx, [rsi + FV.ClusBytes]
        shr     rcx, 5                  ; (entries in a cluster)
        xor     edx, edx
        div     rcx
        mov     rbx, rax                ; RBX = clusters to step past
        mov     [rsp + 32], rdx         ; and which entry in that one
.step:
        test    rbx, rbx
        jz      .there
        mov     rcx, rsi
        mov     rdx, rdi
        call    fat_get
        jc      .out
        cmp     rax, 2
        jb      .end
        cmp     rax, BAD_CLUSTER
        jae     .end
        mov     rdi, rax
        dec     rbx
        jmp     .step
.there:
        mov     rcx, rsi
        mov     rdx, rdi
        call    cluster_sector
        mov     rdx, [rsp + 32]
        shr     rdx, 4
        add     rdx, rax
.read:
        mov     [rsp + 32], rdx
        mov     rcx, rsi
        xor     r8d, r8d
        call    sec_read
        jc      .out
        mov     r8, rax                 ; R8 = the block
        mov     rdx, [rsp + 32]
        mov     rax, r12
        and     eax, 15
        shl     eax, 5
        add     rax, r8                 ; RAX = the entry
        clc
        jmp     .out
.end:
        mov     eax, ERR_END_OF_FILE
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; dir_extend: RCX = an FV, RDX = a folder's first cluster. Add a cleared
; cluster to the end of its chain. Carry set if that can't be done (the
; FAT12/16 root folder has a fixed size).
; ---------------------------------------------------------------------------
dir_extend:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        mov     rbx, rdx
        test    rbx, rbx
        jz      .full
.last:
        mov     rcx, rsi
        mov     rdx, rbx
        call    fat_get
        jc      .out
        cmp     rax, 2
        jb      .found
        cmp     rax, BAD_CLUSTER
        jae     .found
        mov     rbx, rax
        jmp     .last
.found:
        mov     rcx, rsi
        call    fat_alloc
        jc      .out
        mov     rdi, rax
        mov     rcx, rsi
        mov     rdx, rdi
        call    zero_cluster
        jc      .out
        mov     rcx, rsi
        mov     rdx, rbx
        mov     r8, rdi
        call    fat_set
        jmp     .out
.full:
        mov     eax, ERR_DISK_FULL
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; lfn_checksum: RCX = an 8.3 name (11 bytes). Returns AL = the checksum
; each of its long-name entries carries, so a long name can be matched to
; its 8.3 entry: rotate right by one bit, add the next byte.
; ---------------------------------------------------------------------------
lfn_checksum:
        xor     eax, eax
        xor     edx, edx
.next:
        ror     al, 1
        add     al, [rcx + rdx]
        inc     edx
        cmp     edx, 11
        jb      .next
        ret

; ---------------------------------------------------------------------------
; short_to_name: RCX = a folder entry, RDX = a buffer for 16-bit text.
; Writes its 8.3 name as "NAME.EXT" (no dot without an extension; lower
; case where the entry's case flags say so).
; ---------------------------------------------------------------------------
short_to_name:
        push    rbx
        mov     r8, rcx
        xor     r9d, r9d                ; R9 = characters written
        xor     ecx, ecx
        mov     bl, [r8 + DE.Case]
.base:
        cmp     ecx, 8
        jae     .ext
        movzx   eax, byte [r8 + rcx]
        cmp     eax, ' '
        je      .ext
        cmp     ecx, 0
        jne     .base_char
        cmp     eax, 0x05               ; (stands for a real 0xE5)
        jne     .base_char
        mov     eax, 0xE5
.base_char:
        test    bl, 0x08
        jz      .base_store
        call    .lower
.base_store:
        mov     [rdx + r9 * 2], ax
        inc     r9
        inc     ecx
        jmp     .base
.ext:
        cmp     byte [r8 + 8], ' '
        je      .done
        mov     word [rdx + r9 * 2], '.'
        inc     r9
        mov     ecx, 8
.ext_char:
        cmp     ecx, 11
        jae     .done
        movzx   eax, byte [r8 + rcx]
        cmp     eax, ' '
        je      .done
        test    bl, 0x10
        jz      .ext_store
        call    .lower
.ext_store:
        mov     [rdx + r9 * 2], ax
        inc     r9
        inc     ecx
        jmp     .ext_char
.done:
        mov     word [rdx + r9 * 2], 0
        pop     rbx
        ret
.lower:
        cmp     eax, 'A'
        jb      .not
        cmp     eax, 'Z'
        ja      .not
        add     eax, 32
.not:
        ret

; ---------------------------------------------------------------------------
; upper16: AX = a 16-bit character. Returns AX in upper case (a-z, and the
; accented Latin-1 letters).
; ---------------------------------------------------------------------------
upper16:
        cmp     ax, 'a'
        jb      .done
        cmp     ax, 'z'
        jbe     .up
        cmp     ax, 0xE0
        jb      .done
        cmp     ax, 0xFE
        ja      .done
        cmp     ax, 0xF7                ; (the division sign has no capital)
        je      .done
.up:
        sub     ax, 32
.done:
        ret

; ---------------------------------------------------------------------------
; name16_equal: RCX, RDX = two 16-bit names. Zero flag set if they're the
; same, upper and lower case aside.
; ---------------------------------------------------------------------------
name16_equal:
        push    rbx
.next:
        movzx   eax, word [rcx]
        call    upper16
        mov     bx, ax
        movzx   eax, word [rdx]
        call    upper16
        cmp     ax, bx
        jne     .out
        test    ax, ax
        jz      .out                    ; (equal, and the zero flag is set)
        add     rcx, 2
        add     rdx, 2
        jmp     .next
.out:
        pop     rbx
        ret

; @book-begin next
; ---------------------------------------------------------------------------
; dir_next: RCX = an FV, RDX = a folder, R8 = the entry to start looking
; from. Finds the next file or folder there, skipping deleted entries and
; the volume label, and putting its long name back together.
;   Returns RAX = its 8.3 entry's number, with DirEnt = a copy of that
;   entry, LongName = its name (16-bit; the 8.3 name if it has no long
;   one) and LfnFirst = the number of its first entry (its long name's).
;   Carry set at the end of the folder.
;
; A long name is split over entries of 13 characters, stored last part
; first; the first has 0x40 added to its number. Each carries the 8.3
; name's checksum, so a long name left behind by a careless program (or
; an old DOS that didn't know about them) is noticed and ignored.
; ---------------------------------------------------------------------------
dir_next:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 32
        mov     rsi, rcx                ; RSI = the FV
        mov     rdi, rdx                ; RDI = the folder
        mov     r12, r8                 ; R12 = the entry
        xor     r13d, r13d              ; R13 = long-name parts expected (0: none)
.entry:
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, r12
        call    dir_slot
        jc      .out                    ; past the end
        mov     rbx, rax                ; RBX = the entry
        mov     al, [rbx]
        test    al, al
        jz      .end                    ; 0: no more entries after this
        cmp     al, 0xE5
        je      .forget                 ; deleted
        mov     al, [rbx + DE.Attr]
        cmp     al, ATTR_LFN
        je      .long
        test    al, ATTR_VOLUME
        jnz     .forget                 ; the volume's label
        ; An 8.3 entry: a file or folder.
        lea     rcx, [DirEnt]
        mov     rax, [rbx]
        mov     [rcx], rax
        mov     rax, [rbx + 8]
        mov     [rcx + 8], rax
        mov     rax, [rbx + 16]
        mov     [rcx + 16], rax
        mov     rax, [rbx + 24]
        mov     [rcx + 24], rax
        mov     [LfnFirst], r12
        test    r13, r13
        jz      .short_name
        cmp     r13, -1
        jne     .short_name             ; (parts missing)
        lea     rcx, [DirEnt]
        call    lfn_checksum
        cmp     al, r14b
        jne     .short_name
        mov     [LfnFirst], r15         ; the long name belongs to it
        jmp     .found
.short_name:
        lea     rcx, [DirEnt]
        lea     rdx, [LongName]
        call    short_to_name
.found:
        mov     rax, r12
        clc
        jmp     .out
.long:
        movzx   eax, byte [rbx]         ; the part's number
        test    al, 0x40
        jz      .part
        and     eax, 0x1F               ; the first (and last) part:
        jz      .forget
        cmp     eax, 20
        ja      .forget
        mov     r13, rax                ; R13 = parts to come, counting down
        mov     r14b, [rbx + 13]        ; R14 = the checksum
        mov     r15, r12                ; R15 = where the name starts
        imul    ecx, eax, 13            ; the name ends after its last part
        lea     rdx, [LongName]
        mov     word [rdx + rcx * 2], 0
        movzx   eax, byte [rbx]
        and     eax, 0x1F
.part:
        and     eax, 0x1F
        cmp     rax, r13                ; the part expected next?
        jne     .forget
        cmp     r14b, [rbx + 13]
        jne     .forget
        lea     ecx, [eax - 1]
        imul    ecx, ecx, 13            ; its characters' place in the name
        lea     rdx, [LongName]
        lea     rdx, [rdx + rcx * 2]
        lea     r8, [LfnOffsets]
        xor     ecx, ecx
.char:
        movzx   r9d, byte [r8 + rcx]
        mov     ax, [rbx + r9]
        mov     [rdx + rcx * 2], ax
        inc     ecx
        cmp     ecx, 13
        jb      .char
        dec     r13
        jnz     .next
        mov     r13, -1                 ; all the parts are here
        jmp     .next
.forget:
        xor     r13d, r13d
.next:
        inc     r12
        jmp     .entry
.end:
        mov     eax, ERR_END_OF_FILE
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; dir_find: RCX = an FV, RDX = a folder, R8 = a 16-bit name. Look for it
; (by its long name or its 8.3 name, any case). Returns RAX = its 8.3
; entry's number, with DirEnt, LongName and LfnFirst as dir_next leaves
; them. Carry set (ERR_NOT_FOUND) if it isn't there.
; ---------------------------------------------------------------------------
dir_find:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx
        mov     rdi, rdx
        mov     r12, r8
        xor     ebx, ebx
.next:
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, rbx
        call    dir_next
        jc      .missing
        mov     rbx, rax
        lea     rcx, [LongName]
        mov     rdx, r12
        call    name16_equal
        je      .found
        lea     rcx, [DirEnt]           ; its 8.3 name, too
        lea     rdx, [ShortText]
        call    short_to_name
        lea     rcx, [ShortText]
        mov     rdx, r12
        call    name16_equal
        je      .found
        inc     rbx
        jmp     .next
.found:
        mov     rax, rbx
        clc
        jmp     .out
.missing:
        mov     eax, ERR_NOT_FOUND
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; fat_now: Returns EAX = the date and time now, as FAT keeps them: the
; date (high 16 bits) is (year - 1980) * 512 + month * 32 + day; the time
; (low 16 bits) is hour * 2048 + minute * 32 + seconds / 2.
; ---------------------------------------------------------------------------
fat_now:
        sub     rsp, 40
        call    time_get                ; RAX = year/month/day, RDX = h/m/s
        jnc     .have
        mov     eax, 2026 * 65536 + 1 * 256 + 1
        xor     edx, edx
.have:
        mov     ecx, eax
        shr     ecx, 16
        sub     ecx, 1980
        shl     ecx, 9                  ; year
        mov     r8d, eax
        shr     r8d, 8
        and     r8d, 0xFF
        shl     r8d, 5                  ; month
        or      ecx, r8d
        movzx   r8d, al
        or      ecx, r8d                ; day
        shl     ecx, 16
        mov     eax, edx
        shr     eax, 16
        shl     eax, 11                 ; hour
        or      ecx, eax
        movzx   eax, dh
        shl     eax, 5                  ; minute
        or      ecx, eax
        movzx   eax, dl
        shr     eax, 1                  ; seconds / 2
        or      ecx, eax
        mov     eax, ecx
        add     rsp, 40
        ret

; @book-begin shortname
; ---------------------------------------------------------------------------
; make_short: RCX = a 16-bit name, RDX = 11 bytes for its 8.3 form.
; Returns RAX = 1 if the name IS a proper 8.3 name (capitals, 8 + 3
; characters at most, nothing a FAT name can't have); 0 if it needs a long
; name too, in which case the 8.3 form is only a start: dir_create_entry
; puts ~1, ~2... on its end to make it different from its neighbours'.
; ---------------------------------------------------------------------------
make_short:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        mov     rsi, rcx
        mov     rdi, rdx
        mov     ebx, 1                  ; RBX = 1 while it's a proper 8.3 name
        mov     rax, '        '
        mov     [rdi], rax
        mov     dword [rdi + 7], '    '
        xor     r12d, r12d              ; R12 = the last dot's place, if any
        xor     ecx, ecx
.find_dot:
        mov     ax, [rsi + rcx * 2]
        test    ax, ax
        jz      .dot_found
        cmp     ax, '.'
        jne     .not_dot
        lea     r12, [rcx + 1]
.not_dot:
        inc     ecx
        jmp     .find_dot
.dot_found:
        mov     r9, rcx                 ; R9 = the name's length
        test    r12, r12
        jz      .base_all
        cmp     r12, 1
        jne     .has_ext
        xor     r12d, r12d              ; ".name": no extension
.base_all:
        mov     r10, r9                 ; R10 = the base's end
        jmp     .base
.has_ext:
        lea     r10, [r12 - 1]
.base:
        xor     ecx, ecx                ; characters taken
        xor     edx, edx                ; place in the name
.base_char:
        cmp     rdx, r10
        jae     .base_done
        mov     ax, [rsi + rdx * 2]
        inc     rdx
        call    .short_char             ; AL = what it becomes (0: dropped)
        test    al, al
        jz      .base_char
        cmp     ecx, 8
        jae     .long_base
        mov     [rdi + rcx], al
        inc     ecx
        jmp     .base_char
.long_base:
        xor     ebx, ebx                ; too long for 8
        jmp     .base_char
.base_done:
        test    ecx, ecx
        jnz     .ext
        mov     byte [rdi], '_'         ; (nothing usable in it)
        xor     ebx, ebx
.ext:
        test    r12, r12
        jz      .done
        mov     rdx, r12
        mov     ecx, 8
.ext_char:
        cmp     rdx, r9
        jae     .done
        mov     ax, [rsi + rdx * 2]
        inc     rdx
        call    .short_char
        test    al, al
        jz      .ext_char
        cmp     ecx, 11
        jae     .long_ext
        mov     [rdi + rcx], al
        inc     ecx
        jmp     .ext_char
.long_ext:
        xor     ebx, ebx
        jmp     .ext_char
.done:
        cmp     byte [rdi], 0xE5        ; (a name can't start with 0xE5)
        jne     .answer
        mov     byte [rdi], 0x05
.answer:
        mov     eax, ebx
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; .short_char: AX = a character of the name. Returns AL = the character
; an 8.3 name uses for it (0 to leave it out); a change clears RBX.
.short_char:
        cmp     ax, ' '
        je      .drop
        cmp     ax, '.'
        je      .drop
        cmp     ax, 0x7F
        jae     .replace
        cmp     ax, 'a'
        jb      .not_lower
        cmp     ax, 'z'
        ja      .not_lower
        sub     al, 32                  ; lower case: a long name is needed
        xor     ebx, ebx                ; to keep it
        ret
.not_lower:
        cmp     ax, '+'                 ; allowed in long names only
        je      .replace
        cmp     ax, ','
        je      .replace
        cmp     ax, ';'
        je      .replace
        cmp     ax, '='
        je      .replace
        cmp     ax, '['
        je      .replace
        cmp     ax, ']'
        je      .replace
        ret
.replace:
        mov     al, '_'
        xor     ebx, ebx
        ret
.drop:
        xor     ebx, ebx
        xor     eax, eax
        ret
; @book-end

; ---------------------------------------------------------------------------
; short_exists: RCX = an FV, RDX = a folder, R8 = an 8.3 name (11 bytes).
; Zero flag set if an entry in the folder already has it.
; ---------------------------------------------------------------------------
short_exists:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx
        mov     rdi, rdx
        mov     r12, r8
        xor     ebx, ebx
.next:
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, rbx
        call    dir_slot
        jc      .no
        cmp     byte [rax], 0
        je      .no
        cmp     byte [rax + DE.Attr], ATTR_LFN
        je      .skip
        mov     rcx, [rax]
        cmp     rcx, [r12]
        jne     .skip
        mov     cx, [rax + 8]
        cmp     cx, [r12 + 8]
        jne     .skip
        mov     cl, [rax + 10]
        cmp     cl, [r12 + 10]
        je      .yes
.skip:
        inc     rbx
        jmp     .next
.no:
        or      eax, 1                  ; (clears the zero flag)
        jmp     .out
.yes:
        xor     eax, eax                ; (sets it)
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; @book-begin create
; ---------------------------------------------------------------------------
; dir_create_entry: put a new name in a folder.
;   RCX = an FV, RDX = the folder, R8 = the name (16-bit), R9 = attributes
;   NewFirst = the first cluster (0 for an empty file)
; Returns RAX = its 8.3 entry's number (LfnFirst = its first entry's).
; Carry set with an error code.
;
; A proper 8.3 name needs one entry. Any other name gets an 8.3 name made
; from it (LETTER~1.TXT) and, before it, enough long-name entries for its
; characters, 13 to each. They must be next to each other, so look for a
; run of free entries that long, making the folder bigger if need be.
; ---------------------------------------------------------------------------
dir_create_entry:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 32
        mov     rsi, rcx                ; RSI = the FV
        mov     rdi, rdx                ; RDI = the folder
        mov     r12, r8                 ; R12 = the name
        mov     [NewAttr], r9
        cmp     qword [rsi + FV.ReadOnly], 0
        je      .writable
        mov     rcx, rsi
        call    fv_protected_err
        jmp     .fail
.writable:
        mov     rcx, r12                ; its length
        xor     eax, eax
.len:
        cmp     word [rcx + rax * 2], 0
        je      .measured
        inc     eax
        jmp     .len
.measured:
        test    eax, eax
        jz      .bad
        cmp     eax, 255
        ja      .bad
        mov     [NewLen], rax
        mov     rcx, r12
        lea     rdx, [ShortName]
        call    make_short
        mov     rcx, qword [ShortName]  ; keep the base, for each ~n tried
        mov     qword [ShortBase], rcx
        mov     ecx, dword [ShortName + 7]
        mov     dword [ShortBase + 7], ecx
        xor     r13d, r13d              ; R13 = long-name entries needed
        test    eax, eax
        jnz     .unique
        mov     rax, [NewLen]           ; one for each 13 characters
        add     rax, 12
        xor     edx, edx
        mov     ecx, 13
        div     rcx
        mov     r13, rax
        ; Make the 8.3 name unique: NAME~1, NAME~2 ...
        mov     ebx, 1
.tilde:
        lea     rcx, [ShortName]        ; "~n" over the end of the base
        mov     rax, qword [ShortBase]
        mov     [rcx], rax
        mov     eax, dword [ShortBase + 7]
        mov     [rcx + 7], eax
        mov     eax, ebx
        mov     r8d, 1                  ; R8 = the number's digits
        cmp     eax, 10
        jb      .digits
        inc     r8d
.digits:
        mov     r9d, 7
        sub     r9d, r8d                ; where the ~ goes, at most
.shorten:
        cmp     r9d, 0
        je      .place
        cmp     byte [rcx + r9 - 1], ' '
        jne     .place
        dec     r9d                     ; (closer, if the base is shorter)
        jmp     .shorten
.place:
        mov     byte [rcx + r9], '~'
        cmp     r8d, 2
        jne     .one_digit
        xor     edx, edx
        mov     eax, ebx
        mov     r10d, 10
        div     r10d
        add     al, '0'
        mov     [rcx + r9 + 1], al
        add     dl, '0'
        mov     [rcx + r9 + 2], dl
        jmp     .placed
.one_digit:
        mov     eax, ebx
        add     al, '0'
        mov     [rcx + r9 + 1], al
.placed:
        mov     rcx, rsi
        mov     rdx, rdi
        lea     r8, [ShortName]
        call    short_exists
        jne     .unique
        inc     ebx
        cmp     ebx, 99
        jbe     .tilde
        mov     eax, ERR_EXISTS
        jmp     .fail

        ; Find R13 + 1 free entries in a row.
.unique:
        xor     ebx, ebx                ; RBX = the entry looked at
        xor     r14d, r14d              ; R14 = the run's start
        xor     r15d, r15d              ; R15 = its length so far
.free:
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, rbx
        call    dir_slot
        jnc     .look
        mov     rcx, rsi                ; past the end: a bigger folder
        mov     rdx, rdi
        call    dir_extend
        jc      .fail
        jmp     .free
.look:
        mov     al, [rax]
        test    al, al
        jz      .is_free
        cmp     al, 0xE5
        je      .is_free
        xor     r15d, r15d              ; in use: start again after it
        lea     r14, [rbx + 1]
        jmp     .next_free
.is_free:
        inc     r15
        lea     rax, [r13 + 1]
        cmp     r15, rax
        jae     .room
.next_free:
        inc     rbx
        jmp     .free

        ; Write the long-name entries, last part first, then the 8.3 one.
.room:
        mov     [LfnFirst], r14
        lea     rcx, [ShortName]
        call    lfn_checksum
        mov     [NewSum], al
        xor     ebx, ebx                ; RBX = which long-name entry
.lfn:
        cmp     rbx, r13
        jae     .short
        mov     rcx, rsi
        mov     rdx, rdi
        lea     r8, [r14 + rbx]
        call    dir_slot
        jc      .fail
        mov     [SlotSector], rdx
        mov     [SlotBlock], r8
        mov     r15, rax                ; R15 = the entry
        xor     eax, eax
        mov     [r15], rax
        mov     [r15 + 8], rax
        mov     [r15 + 16], rax
        mov     [r15 + 24], rax
        mov     rax, r13                ; its part number
        sub     rax, rbx
        mov     [rsp + 24], rax
        test    rbx, rbx
        jnz     .numbered
        or      al, 0x40                ; (the first one stored: the last part)
.numbered:
        mov     [r15], al
        mov     byte [r15 + DE.Attr], ATTR_LFN
        mov     al, [NewSum]
        mov     [r15 + 13], al
        mov     rax, [rsp + 24]         ; its 13 characters
        dec     rax
        imul    rax, rax, 13            ; RAX = the first one's place
        lea     r8, [LfnOffsets]
        xor     ecx, ecx
.lfn_char:
        mov     rdx, rax
        add     rdx, rcx
        cmp     rdx, [NewLen]
        jb      .name_char
        je      .name_end
        mov     r9w, 0xFFFF             ; after the end: padding
        jmp     .lfn_store
.name_end:
        xor     r9d, r9d                ; just after the end: a 0
        jmp     .lfn_store
.name_char:
        mov     r9w, [r12 + rdx * 2]
.lfn_store:
        movzx   edx, byte [r8 + rcx]
        mov     [r15 + rdx], r9w
        inc     ecx
        cmp     ecx, 13
        jb      .lfn_char
        mov     rcx, rsi
        mov     rdx, [SlotSector]
        mov     r8, [SlotBlock]
        call    sec_write
        jc      .fail
        inc     rbx
        jmp     .lfn
.short:
        lea     r8, [r14 + r13]
        mov     [NewIndex], r8
        mov     rcx, rsi
        mov     rdx, rdi
        call    dir_slot
        jc      .fail
        mov     [SlotSector], rdx
        mov     [SlotBlock], r8
        mov     r15, rax
        lea     rcx, [ShortName]
        mov     rdx, [rcx]
        mov     [r15], rdx
        mov     dx, [rcx + 8]
        mov     [r15 + 8], dx
        mov     dl, [rcx + 10]
        mov     [r15 + 10], dl
        mov     rax, [NewAttr]
        mov     [r15 + DE.Attr], al
        mov     byte [r15 + DE.Case], 0
        mov     byte [r15 + DE.CTimeTenth], 0
        call    fat_now
        mov     [r15 + DE.CTime], ax
        mov     [r15 + DE.MTime], ax
        shr     eax, 16
        mov     [r15 + DE.CDate], ax
        mov     [r15 + DE.MDate], ax
        mov     [r15 + DE.ADate], ax
        mov     rax, [NewFirst]
        mov     [r15 + DE.ClusLo], ax
        shr     eax, 16
        mov     [r15 + DE.ClusHi], ax
        mov     dword [r15 + DE.Size], 0
        mov     rcx, rsi
        mov     rdx, [SlotSector]
        mov     r8, [SlotBlock]
        call    sec_write
        jc      .fail
        mov     rax, [NewIndex]
        clc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_NAME
.fail:
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; dir_delete_entries: RCX = an FV, RDX = a folder, R8 = the first entry,
; R9 = the last (the 8.3 one). Mark them all deleted (0xE5).
; ---------------------------------------------------------------------------
dir_delete_entries:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx
        mov     rdi, rdx
        mov     rbx, r8
        mov     r12, r9
.next:
        cmp     rbx, r12
        ja      .done
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, rbx
        call    dir_slot
        jc      .out
        mov     byte [rax], 0xE5
        mov     rcx, rsi
        call    sec_write
        jc      .out
        inc     rbx
        jmp     .next
.done:
        clc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

section '.data' data readable writeable

FatVols         rb      FAT_VOLS * FV_SIZE
Cache           rb      CACHE_N * CE_SIZE
CacheBuf        dq      0               ; CACHE_N blocks, from fw_alloc_pages
CacheNext       dq      0
CountBuf        dq      0               ; COUNT_SIZE bytes, from fw_alloc_pages
DirEnt          rb      32              ; dir_next's results
LongName        rw      262
LfnFirst        dq      0
ShortText       rw      16
ShortName       rb      12
ShortBase       rb      12
NewFirst        dq      0               ; dir_create_entry's other inputs
NewAttr         dq      0
NewLen          dq      0
NewIndex        dq      0
NewSum          db      0
SlotSector      dq      0
SlotBlock       dq      0
; Where a long-name entry keeps its 13 characters (16 bits each).
LfnOffsets      db      1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30
