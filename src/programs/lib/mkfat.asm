; ===========================================================================
; SP-DOS - programs\lib\mkfat.asm
;
; Making a FAT volume, for FORMAT and INSTALL. Put the device's number in
; Device, its DOS_DISKINFO record in Info, the new name in NewLabel (capitals,
; or "") and 12, 16 or 32 in WantType (or 0). Then:
;
;   choose_layout   work out the sizes of everything; nothing is written
;   make_fat        write the volume, with a map of boxes if it takes long
;
; The program includes lib\boxmap.asm and lib\mapfont.asm too, and reserves the
; variables with the macro mkfat_data, at its end.
; ===========================================================================

CHUNK           = 128                   ; blocks written at once (64 KB)

macro mkfat_data
{
align 8
WantType  dq    ?
FatType   dq    ?
SecPerClus dq   ?
ClusBytes dq    ?
Reserved  dq    ?
NumFats   dq    ?
RootEnts  dq    ?
RootSecs  dq    ?
FatSecs   dq    ?
Clusters  dq    ?
Hidden    dq    ?
Count     dq    ?
Device    dq    ?
Serial    dd    ?
NewLabel  rb    16
Info      rb    DI_SIZE
Block     rb    512
Zeros     rb    CHUNK * 512
PartInfo  rb    PI_SIZE
}

; ---------------------------------------------------------------------------
; make_fat: RCX = the map's title. Writes the volume choose_layout worked out.
; Carry set (and the error shown) if it didn't work.
; ---------------------------------------------------------------------------
make_fat:
        sub     rsp, 40
        mov     rax, [FatSecs]          ; how many blocks that is
        imul    rax, [NumFats]
        add     rax, [Reserved]
        mov     rdx, [RootSecs]
        cmp     qword [FatType], 32
        jne     .total
        mov     rdx, [SecPerClus]
.total:
        add     rdx, rax
        mov     byte [MapNoEsc], 1
        call    map_init
        call    write_volume
        jc      .out
        call    map_end
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

; read_block0: block 0 of the device into Block.
read_block0:
        sub     rsp, 40
        dos     DOS_READBLOCK, [Device], 0, addr Block, 1
        jnc     .out
        mov     ecx, eax
        xor     edx, edx
        call    show_error
        stc
.out:
        lea     rsp, [rsp + 40]
        ret

; @book-begin layout
; ---------------------------------------------------------------------------
; choose_layout: the type, cluster size, and sizes of everything, for the
; device's Blocks. The type is FAT12 up to 4 MB, FAT16 up to 512 MB, and
; FAT32 above (or -F's choice); the cluster is the smallest that gives
; that type the right number of clusters. For FAT32 it grows with the device,
; as Windows does it: 4 KB over 260 MB, 8 KB over 8 GB, 16 KB over 16 GB and
; 32 KB over 32 GB. (Otherwise the FAT of a 2 TB volume would be 2 GB long.)
; Carry set if the type can't fit.
; ---------------------------------------------------------------------------
choose_layout:
        push    rbx
        sub     rsp, 32
        mov     eax, 0xFFFFFFFF         ; the boot sector has 32 bits for the
        cmp     qword [Info + DI.Blocks], rax   ; number of blocks (2 TB)
        ja      .too_big
        mov     rax, [WantType]
        test    rax, rax
        jnz     .typed
        mov     eax, 12
        cmp     qword [Info + DI.Blocks], 8192          ; 4 MB
        jbe     .typed
        mov     eax, 16
        cmp     qword [Info + DI.Blocks], 1048576       ; 512 MB
        jbe     .typed
        mov     eax, 32
.typed:
        mov     [FatType], rax
        mov     qword [NumFats], 2
        mov     qword [Reserved], 1
        mov     qword [RootEnts], 512
        mov     qword [SecPerClus], 1
        cmp     rax, 32
        jne     .small_root
        mov     qword [Reserved], 32
        mov     qword [RootEnts], 0
        cmp     qword [Info + DI.Blocks], 532480        ; 260 MB
        jbe     .try
        mov     rcx, qword [Info + DI.Blocks]
        mov     edx, 8
        cmp     rcx, 8 * 2097152        ; (2,097,152 blocks are 1 GB)
        jbe     .cluster
        mov     edx, 16
        cmp     rcx, 16 * 2097152
        jbe     .cluster
        mov     edx, 32
        cmp     rcx, 32 * 2097152
        jbe     .cluster
        mov     edx, 64
.cluster:
        mov     [SecPerClus], rdx
        jmp     .try
.small_root:
        cmp     qword [Info + DI.Blocks], 5760          ; (a floppy's size)
        ja      .try
        mov     qword [RootEnts], 224
.try:
        call    fat_sizes               ; Clusters and FatSecs for SecPerClus
        jc      .too_small
        mov     rax, [Clusters]
        mov     rcx, [FatType]
        cmp     rcx, 32
        je      .fat32
        mov     edx, 4085               ; FAT12: under 4,085 clusters
        cmp     rcx, 12
        je      .limit
        mov     edx, 65525              ; FAT16: under 65,525...
        cmp     rax, 4085               ; ...and at least 4,085
        jb      .too_small
.limit:
        cmp     rax, rdx
        jb      .fits
        shl     qword [SecPerClus], 1   ; too many: bigger clusters
        cmp     qword [SecPerClus], 128
        jbe     .try
        jmp     .too_big
.fat32:
        cmp     rax, 65525              ; FAT32: at least 65,525...
        jb      .too_small
        cmp     rax, 268435444          ; ...and at most 268,435,444
        jbe     .fits
        shl     qword [SecPerClus], 1
        cmp     qword [SecPerClus], 128
        jbe     .try
        jmp     .too_big
.fits:
        mov     rax, [SecPerClus]
        shl     rax, 9
        mov     [ClusBytes], rax
        clc
        jmp     .out
.too_small:
        dos     DOS_EPUTS, addr t_toosmall
        stc
        jmp     .out
.too_big:
        dos     DOS_EPUTS, addr t_toobig
        stc
.out:
        lea     rsp, [rsp + 32]         ; (LEA keeps the carry flag)
        pop     rbx
        ret

; fat_sizes: from the device's size and SecPerClus, work out FatSecs (so
; the FAT has an entry for every cluster) and Clusters. Each try at the
; FAT's size changes the room left for clusters, so repeat until it stops
; changing. Carry set if nothing's left for data.
fat_sizes:
        mov     rax, [RootEnts]
        shl     rax, 5
        add     rax, 511
        shr     rax, 9
        mov     [RootSecs], rax
        mov     qword [FatSecs], 1
.again:
        mov     rax, qword [Info + DI.Blocks]
        sub     rax, [Reserved]
        sub     rax, [RootSecs]
        mov     rcx, [FatSecs]
        imul    rcx, [NumFats]
        sub     rax, rcx
        jbe     .none
        xor     edx, edx
        div     qword [SecPerClus]
        test    rax, rax
        jz      .none
        mov     [Clusters], rax
        add     rax, 2                  ; bytes of FAT needed
        mov     rcx, [FatType]
        cmp     rcx, 12
        jne     .whole
        mov     rdx, rax                ; FAT12: 1.5 bytes each
        shr     rdx, 1
        add     rax, rdx
        jmp     .blocks
.whole:
        shr     rcx, 3                  ; FAT16: 2, FAT32: 4
        imul    rax, rcx
.blocks:
        add     rax, 511
        shr     rax, 9
        cmp     rax, [FatSecs]
        jbe     .done
        mov     [FatSecs], rax
        jmp     .again
.done:
        clc
        ret
.none:
        stc
        ret
; @book-end

; ---------------------------------------------------------------------------
; write_blocks: RCX = the first block, RDX = how many, R8 = the bytes (or
; 0: zeros). Written CHUNK blocks at a time. Carry set (error shown).
; ---------------------------------------------------------------------------
write_blocks:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, rcx
        mov     rsi, rdx
        mov     rdi, r8
.next:
        test    rsi, rsi
        jz      .done
        mov     r9, rsi
        cmp     r9, CHUNK
        jbe     .size
        mov     r9d, CHUNK
.size:
        mov     r8, rdi
        test    r8, r8
        jnz     .write
        lea     r8, [Zeros]
.write:
        mov     [Count], r9
        dos     DOS_WRITEBLOCK, [Device], rbx, r8, r9
        jc      .error
        mov     edx, BOX_OK
        call    mark_boxes
        lea     rcx, [t_writing]
        lea     rdx, [rbx + 1]
        mov     r8, [MapUnits]
        call    map_tick
        mov     rax, [Count]
        add     rbx, rax
        sub     rsi, rax
        test    rdi, rdi
        jz      .next
        shl     rax, 9
        add     rdi, rax
        jmp     .next
.done:
        clc
        jmp     .out
.error:
        mov     rdi, rax
        mov     edx, BOX_BAD            ; (time to see the red box)
        call    mark_boxes
        cmp     byte [MapShown], 0
        je      .say
        dos     DOS_WAIT, 1500000
.say:
        call    map_end
        mov     rcx, rdi
        xor     edx, edx
        call    show_error
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; mark_boxes: the boxes of the Count blocks from RBX on get color DL.
mark_boxes:
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 32
        mov     r12d, edx
        mov     rcx, rbx
        call    map_unit
        mov     rsi, rax
        mov     rcx, rbx
        add     rcx, [Count]
        dec     rcx
        call    map_unit
        mov     rdi, rax
.next:
        mov     rcx, rsi
        mov     edx, r12d
        call    map_set
        inc     rsi
        cmp     rsi, rdi
        jbe     .next
        add     rsp, 32
        pop     r12
        pop     rdi
        pop     rsi
        ret

; @book-begin write
; ---------------------------------------------------------------------------
; write_volume: the new volume, block 0 last.
; ---------------------------------------------------------------------------
write_volume:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        ; "Hidden blocks" is where a partition starts on its disk. If the
        ; firmware doesn't say, keep what the old boot sector had.
        mov     qword [Hidden], 0
        dos     DOS_PARTINFO, [Device], addr PartInfo
        jc      .old_one
        mov     rax, qword [PartInfo + PI.Start]
        mov     ecx, 0xFFFFFFFF         ; (a partition that starts after 2 TB
        cmp     rax, rcx                ; has no room for it there)
        ja      .unmark
        mov     [Hidden], rax
        jmp     .unmark
.old_one:
        call    read_block0
        jc      .out
        cmp     word [Block + 510], 0xAA55
        jne     .unmark
        cmp     word [Block + 11], 512
        jne     .unmark
        mov     eax, dword [Block + 28]
        mov     [Hidden], rax
.unmark:
        xor     ecx, ecx                ; first, block 0 cleared: until the
        mov     edx, 1                  ; end, this isn't a volume at all
        xor     r8d, r8d
        call    write_blocks
        jc      .out

        ; The reserved blocks after it, and every FAT, cleared.
        mov     ecx, 1
        mov     rax, [FatSecs]
        imul    rax, [NumFats]
        add     rax, [Reserved]
        lea     rdx, [rax - 1]
        xor     r8d, r8d
        call    write_blocks
        jc      .out
        ; Each FAT's first block: entries 0 and 1 (and 2, FAT32's root).
        lea     rdi, [Block]
        mov     ecx, 512
        xor     eax, eax
        rep     stosb
        mov     rax, [FatType]
        cmp     rax, 16
        je      .f16
        ja      .f32
        mov     dword [Block], 0x00FFFFF8       ; F8 FF FF
        jmp     .fats
.f16:
        mov     dword [Block], 0xFFFFFFF8       ; F8 FF FF FF
        jmp     .fats
.f32:
        mov     dword [Block], 0x0FFFFFF8
        mov     dword [Block + 4], 0x0FFFFFFF
        mov     dword [Block + 8], 0x0FFFFFFF   ; (the root folder's chain)
.fats:
        xor     ebx, ebx
.each_fat:
        cmp     rbx, [NumFats]
        jae     .root
        mov     rax, rbx
        imul    rax, [FatSecs]
        add     rax, [Reserved]
        mov     rcx, rax
        mov     edx, 1
        lea     r8, [Block]
        call    write_blocks
        jc      .out
        inc     rbx
        jmp     .each_fat

        ; The top folder: cleared, with the label in its first entry.
.root:
        mov     rax, [FatSecs]
        imul    rax, [NumFats]
        add     rax, [Reserved]
        mov     rsi, rax                ; RSI = the top folder's first block
        mov     rdx, [RootSecs]         ; (FAT32: cluster 2, here too)
        cmp     qword [FatType], 32
        jne     .root_size
        mov     rdx, [SecPerClus]
.root_size:
        mov     rcx, rsi
        xor     r8d, r8d
        call    write_blocks
        jc      .out
        cmp     byte [NewLabel], 0
        je      .boot
        lea     rdi, [Block]
        mov     ecx, 512
        xor     eax, eax
        rep     stosb
        lea     rcx, [Block]
        call    put_label
        mov     byte [Block + 11], 0x08         ; a volume label
        mov     rcx, rsi
        mov     edx, 1
        lea     r8, [Block]
        call    write_blocks
        jc      .out

        ; FAT32: the FSInfo block (free count "not known"), and copies.
.boot:
        cmp     qword [FatType], 32
        jne     .boot_sector
        call    make_fsinfo
        mov     ecx, 1
        mov     edx, 1
        lea     r8, [Block]
        call    write_blocks
        jc      .out
        mov     ecx, 7
        mov     edx, 1
        lea     r8, [Block]
        call    write_blocks
        jc      .out
        call    make_boot
        mov     ecx, 6
        mov     edx, 1
        lea     r8, [Block]
        call    write_blocks
        jc      .out
.boot_sector:
        call    make_boot               ; and, last of all, block 0
        xor     ecx, ecx
        mov     edx, 1
        lea     r8, [Block]
        call    write_blocks
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; put_label: RCX = 11 bytes: NewLabel padded with spaces (or NO NAME).
put_label:
        lea     rdx, [NewLabel]
        cmp     byte [rdx], 0
        jne     .copy
        lea     rdx, [w_noname]
.copy:
        xor     eax, eax
.char:
        mov     r8b, [rdx + rax]
        test    r8b, r8b
        jz      .pad
        mov     [rcx + rax], r8b
        inc     eax
        cmp     eax, 11
        jb      .char
        ret
.pad:
        mov     byte [rcx + rax], ' '
        inc     eax
        cmp     eax, 11
        jb      .pad
        ret

; @book-begin boot
; ---------------------------------------------------------------------------
; make_boot: the boot sector, in Block: a jump (PCs once started here), a
; name for who made it, then the BIOS Parameter Block that says where
; everything is, and 55 AA at the end.
; ---------------------------------------------------------------------------
make_boot:
        push    rdi
        sub     rsp, 32
        lea     rdi, [Block]
        mov     ecx, 512
        xor     eax, eax
        rep     stosb
        lea     rdi, [Block]
        mov     byte [rdi], 0xEB
        mov     byte [rdi + 1], 0x3C
        mov     byte [rdi + 2], 0x90
        mov     rax, 'SPDOS   '
        mov     [rdi + 3], rax
        mov     word [rdi + 11], 512            ; bytes per block
        mov     rax, [SecPerClus]
        mov     [rdi + 13], al                  ; blocks per cluster
        mov     rax, [Reserved]
        mov     [rdi + 14], ax                  ; reserved blocks
        mov     rax, [NumFats]
        mov     [rdi + 16], al                  ; FATs
        mov     rax, [RootEnts]
        mov     [rdi + 17], ax                  ; top folder entries
        mov     byte [rdi + 21], 0xF8           ; "a fixed disk"
        mov     word [rdi + 24], 63             ; (old geometry: blocks per
        mov     word [rdi + 26], 255            ;  track, and heads)
        mov     rax, [Hidden]
        mov     [rdi + 28], eax                 ; blocks before it on its disk
        mov     rax, qword [Info + DI.Blocks]
        cmp     rax, 65536
        jae     .big
        cmp     qword [FatType], 32
        je      .big
        mov     [rdi + 19], ax                  ; the size: 16 bits...
        jmp     .sized
.big:
        mov     [rdi + 32], eax                 ; ...or 32
.sized:
        dos     DOS_GETDATE                     ; a serial number: today
        xor     eax, edx                        ; mixed with the time
        mov     [Serial], eax
        lea     rdi, [Block]
        cmp     qword [FatType], 32
        je      .fat32
        mov     rax, [FatSecs]
        mov     [rdi + 22], ax                  ; blocks per FAT
        mov     byte [rdi + 36], 0x80           ; drive number
        mov     byte [rdi + 38], 0x29           ; more follows:
        mov     eax, [Serial]
        mov     [rdi + 39], eax                 ; serial number,
        lea     rcx, [rdi + 43]
        call    put_label                       ; label,
        lea     rdi, [Block]
        mov     rax, 'FAT12   '                 ; and the type, as text
        cmp     qword [FatType], 12
        je      .type_text
        mov     rax, 'FAT16   '
.type_text:
        mov     [rdi + 54], rax
        jmp     .sign
.fat32:
        mov     byte [rdi + 1], 0x58            ; (a longer BPB to jump over)
        mov     rax, [FatSecs]
        mov     [rdi + 36], eax                 ; blocks per FAT
        mov     dword [rdi + 44], 2             ; the top folder: cluster 2
        mov     word [rdi + 48], 1              ; FSInfo: block 1
        mov     word [rdi + 50], 6              ; a copy of this: block 6
        mov     byte [rdi + 64], 0x80
        mov     byte [rdi + 66], 0x29
        mov     eax, [Serial]
        mov     [rdi + 67], eax
        lea     rcx, [rdi + 71]
        call    put_label
        lea     rdi, [Block]
        mov     rax, 'FAT32   '
        mov     [rdi + 82], rax
.sign:
        mov     word [rdi + 510], 0xAA55
        add     rsp, 32
        pop     rdi
        ret
; @book-end

; make_fsinfo: FAT32's FSInfo block, in Block.
make_fsinfo:
        push    rdi
        lea     rdi, [Block]
        mov     ecx, 512
        xor     eax, eax
        rep     stosb
        lea     rdi, [Block]
        mov     dword [rdi], 0x41615252
        mov     dword [rdi + 484], 0x61417272
        mov     dword [rdi + 488], -1           ; free clusters: not known
        mov     dword [rdi + 492], -1           ; where to look: not known
        mov     dword [rdi + 508], 0xAA550000
        pop     rdi
        ret

t_toosmall db   'The device is too small for that type of FAT.', 10, 0
t_toobig db     'The device is too big for that type of FAT.', 10, 0
t_writing db    'Writing the new volume', 0
w_noname db     'NO NAME', 0
