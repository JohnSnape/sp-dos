; ===========================================================================
; SP-DOS - programs\format.asm
;
; Chapter 24: FORMAT, a fresh, empty FAT volume.
;
;   FORMAT d [name] [-F 12|16|32]
;
; d is a device's number (from DISKVIEW) or a volume's name (/DATA); name
; is the new volume's name (none: it'll show as UNNAMED.n). FORMAT picks
; FAT12, FAT16 or FAT32 by the size, unless -F says which.
;
; Everything on the device is lost, so FORMAT checks first, and asks:
;
;   - never the device SP-DOS started from, or the disk it's on (the kernel
;     refuses those writes too)
;   - never a read-only device, or a drive with no disk in it
;   - never a whole disk that has a partition table (format one of its
;     partitions instead), so partitions can't be wiped by mistake
;   - never the volume you're in (the working prefix)
;   - and you must type the volume's name (or FORMAT, if it has none)
;
; It's a "quick" format: the boot sector, the FATs and the top folder are
; written; the data area is left as it was (it's all free now anyway).
; The boot sector is written last, so a format that stops half way leaves
; something that clearly isn't a volume rather than a damaged one.
; ===========================================================================

include 'program.inc'

        program main

CHUNK           = 128                   ; blocks written at once (64 KB)

main:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx
        mov     qword [WantType], 0
        mov     byte [NewLabel], 0
        mov     qword [HaveDevice], 0

        ; --- The command line --------------------------------------------------
.word:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .words_done
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .not_option
        cmp     al, '?'
        je      .help
        cmp     al, 'F'
        jne     .bad_option
        mov     rcx, rsi                ; -F and its number
        lea     rdx, [Arg]
        call    arg_next
        jc      .bad_type
        mov     rsi, rax
        lea     rcx, [Arg]
        call    str_to_num
        jc      .bad_type
        cmp     rax, 12
        je      .type_ok
        cmp     rax, 16
        je      .type_ok
        cmp     rax, 32
        jne     .bad_type
.type_ok:
        mov     [WantType], rax
        jmp     .word
.not_option:
        cmp     qword [HaveDevice], 0
        jne     .label
        lea     rcx, [Arg]              ; the first word: the device
        call    find_device
        jc      .fail
        mov     qword [HaveDevice], 1
        jmp     .word
.label:
        cmp     byte [NewLabel], 0
        jne     .too_many
        lea     rcx, [Arg]              ; the second: the new name
        call    check_label
        jc      .fail
        jmp     .word
.words_done:
        cmp     qword [HaveDevice], 0
        jne     .checks
        dos     DOS_EPUTS, addr t_usage
        jmp     .fail

        ; --- Is it safe? ---------------------------------------------------------
.checks:
        call    safety_checks
        jc      .fail
        call    choose_layout
        jc      .fail

        ; --- Ask --------------------------------------------------------------------
        call    confirm
        jc      .unchanged

        ; --- Do it ------------------------------------------------------------------
        call    write_volume
        jc      .fail
        dos     DOS_REMOUNT, [Device]       ; (its number may change)
        jc      .reported
        mov     [Device], rax
        call    report
.reported:
        xor     eax, eax
        jmp     .out
.unchanged:
        dos     DOS_PUTS, addr t_unchanged
        mov     eax, 1
        jmp     .out
.help:
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.bad_type:
        dos     DOS_EPUTS, addr t_badtype
        jmp     .fail
.too_many:
        dos     DOS_EPUTS, addr t_usage
        jmp     .fail
.bad_option:
        lea     rcx, [Arg]
        call    bad_option
.fail:
        mov     eax, 2
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; find_device: RCX = a device number, or /NAME. Sets Device and Info.
; ---------------------------------------------------------------------------
find_device:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        cmp     byte [rsi], '/'
        je      .by_name
        mov     rcx, rsi
        call    str_to_num
        jc      .no_such
        cmp     byte [rdx], 0
        jne     .no_such
        mov     rbx, rax
        dos     DOS_DISKINFO, rbx, addr Info
        jc      .no_such
        jmp     .found
.by_name:
        xor     ebx, ebx
.next:
        dos     DOS_DISKINFO, rbx, addr Info
        jc      .no_such
        lea     rcx, [rsi + 1]
        lea     rdx, [Info + DI.Name]
        call    str_compare
        test    eax, eax
        jz      .found
        inc     rbx
        jmp     .next
.found:
        mov     [Device], rbx
        clc
        jmp     .out
.no_such:
        mov     ecx, ERR_NO_DISK
        mov     rdx, rsi
        call    show_error
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; check_label: RCX = a new name. 1 to 11 letters, digits, spaces, - or _
; (as RENAME allows for volumes); kept in capitals in NewLabel.
; ---------------------------------------------------------------------------
check_label:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        xor     ebx, ebx
.char:
        mov     cl, [rsi + rbx]
        test    cl, cl
        jz      .end
        cmp     ebx, 11
        jae     .bad
        call    char_upper
        cmp     al, ' '
        je      .ok
        cmp     al, '-'
        je      .ok
        cmp     al, '_'
        je      .ok
        cmp     al, '0'
        jb      .bad
        cmp     al, '9'
        jbe     .ok
        cmp     al, 'A'
        jb      .bad
        cmp     al, 'Z'
        ja      .bad
.ok:
        lea     rdx, [NewLabel]
        mov     [rdx + rbx], al
        inc     ebx
        jmp     .char
.end:
        test    ebx, ebx
        jz      .bad
        lea     rdx, [NewLabel]
        mov     byte [rdx + rbx], 0
        clc
        jmp     .out
.bad:
        mov     byte [NewLabel], 0
        dos     DOS_EPUTS, addr t_badlabel
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; @book-begin safety
; ---------------------------------------------------------------------------
; safety_checks: everything that must be true before FORMAT even asks.
; Carry set (and the reason shown) if any isn't.
; ---------------------------------------------------------------------------
safety_checks:
        push    rbx
        push    rsi
        sub     rsp, 40
        ; The kernel will refuse to write to the boot device: ask it now,
        ; with a write of no blocks at all.
        dos     DOS_WRITEBLOCK, [Device], 0, addr Block, 0
        jnc     .not_boot
        lea     rcx, [t_boot]
        cmp     eax, ERR_ACCESS_DENIED
        je      .refuse
        mov     ecx, eax
        xor     edx, edx
        call    show_error
        jmp     .no
.not_boot:
        mov     rax, qword [Info + DI.Flags]
        lea     rcx, [t_nomedia]
        test    eax, DISK_NO_MEDIA
        jnz     .refuse
        lea     rcx, [t_readonly]
        test    eax, DISK_READ_ONLY
        jnz     .refuse
        lea     rcx, [t_blocksize]
        cmp     qword [Info + DI.BlockSize], 512
        jne     .refuse
        ; A whole disk: not if it has partitions.
        test    qword [Info + DI.Flags], DISK_PARTITION
        jnz     .partition_ok
        xor     ebx, ebx                ; any device that's a partition of it?
.child:
        dos     DOS_DISKINFO, rbx, addr Other
        jc      .children_done
        inc     rbx
        mov     rax, qword [Other + DI.Parent]
        cmp     rax, [Device]
        jne     .child
        lea     rcx, [t_partitioned]
        jmp     .refuse
.children_done:
        dos     DOS_DISKINFO, [Device], addr Info       ; (Info again)
        call    read_block0             ; or a partition table in block 0
        jc      .no
        cmp     word [Block + 510], 0xAA55
        jne     .partition_ok
        cmp     dword [Block + 54], 'FAT1'
        je      .partition_ok
        cmp     dword [Block + 82], 'FAT3'
        je      .partition_ok
        lea     rcx, [t_partitioned]
        jmp     .refuse
.partition_ok:
        ; Not the volume we're standing in.
        cmp     byte [Info + DI.Name], 0
        je      .ok
        dos     DOS_GETPREFIX, PREFIX_WORK, addr Arg
        jc      .ok
        lea     rsi, [Arg + 1]          ; its volume's name: up to the next /
        lea     rdx, [Arg]
.cut:
        mov     al, [rsi]
        test    al, al
        jz      .cut_done
        cmp     al, '/'
        je      .cut_done
        inc     rsi
        jmp     .cut
.cut_done:
        mov     byte [rsi], 0
        lea     rcx, [Arg + 1]
        lea     rdx, [Info + DI.Name]
        call    str_compare
        test    eax, eax
        jnz     .ok
        lea     rcx, [t_inside]
.refuse:
        dos     DOS_EPUTS, rcx
.no:
        stc
        jmp     .out
.ok:
        clc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret
; @book-end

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
; that type the right number of clusters (FAT32: at least 4 KB clusters
; over 260 MB, as is usual). Carry set if the type can't fit.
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
        mov     qword [SecPerClus], 8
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
; confirm: say what will happen, and ask for the volume's name (or the
; word FORMAT) to be typed. Carry set for anything else.
; ---------------------------------------------------------------------------
confirm:
        sub     rsp, 40
        dos     DOS_PUTS, addr t_will1
        dos     DOS_PUTDEC, [Device], 0
        dos     DOS_PUTS, addr t_will2
        mov     rax, qword [Info + DI.Blocks]
        shr     rax, 11
        dos     DOS_PUTDEC, rax, 1
        dos     DOS_PUTS, addr t_mb
        cmp     byte [Info + DI.Name], 0
        je      .no_name
        dos     DOS_PUTS, addr t_now
        dos     DOS_PUTS, addr Info + DI.Name
.no_name:
        dos     DOS_PUTS, addr t_will3
        dos     DOS_PUTDEC, [FatType], 0
        dos     DOS_PUTS, addr t_will4
        dos     DOS_PUTDEC, [Clusters], 1
        dos     DOS_PUTS, addr t_will5
        dos     DOS_PUTDEC, [ClusBytes], 1
        dos     DOS_PUTS, addr t_bytes
        cmp     byte [NewLabel], 0
        je      .unnamed
        dos     DOS_PUTS, addr t_named
        dos     DOS_PUTS, addr NewLabel
.unnamed:
        dos     DOS_PUTS, addr t_dot
        lea     rax, [Info + DI.Name]   ; the word to type
        cmp     byte [rax], 0
        jne     .word
        lea     rax, [w_format]
.word:
        mov     [Expected], rax
        dos     DOS_PUTS, addr t_type1
        dos     DOS_PUTS, [Expected]
        dos     DOS_PUTS, addr t_type2
        dos     DOS_READLINE, addr Answer, 40
        jc      .no
        lea     rcx, [Answer]
        mov     rdx, [Expected]
        call    str_compare
        test    eax, eax
        jnz     .no
        clc
        jmp     .out
.no:
        stc
.out:
        lea     rsp, [rsp + 40]
        ret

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
        mov     ecx, eax
        xor     edx, edx
        call    show_error
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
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
        ; Keep the old boot sector's "hidden blocks" (where a partition
        ; starts on its disk), if it had a sensible one.
        mov     qword [Hidden], 0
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

; ---------------------------------------------------------------------------
; report: what it became (looking at the device again after DOS_REMOUNT).
; ---------------------------------------------------------------------------
report:
        sub     rsp, 40
        dos     DOS_PUTS, addr t_done
        dos     DOS_DISKINFO, [Device], addr Info
        jc      .type
        cmp     byte [Info + DI.Name], 0
        je      .type
        dos     DOS_PUTC, '/'
        dos     DOS_PUTS, addr Info + DI.Name
        dos     DOS_PUTS, addr t_comma
.type:
        dos     DOS_PUTS, addr t_fat
        dos     DOS_PUTDEC, [FatType], 0
        dos     DOS_PUTS, addr t_comma
        dos     DOS_PUTDEC, [Clusters], 1
        dos     DOS_PUTS, addr t_will5
        dos     DOS_PUTDEC, [ClusBytes], 1
        dos     DOS_PUTS, addr t_bytes
        dos     DOS_PUTS, addr t_dot
        add     rsp, 40
        ret

t_help  db      'FORMAT d [name] [-F 12|16|32]', 10
        db      'Makes a fresh, empty FAT volume on device d (a number from DISKVIEW,', 10
        db      'or a volume''s name such as /DATA), named name. Everything on it is', 10
        db      'lost, so FORMAT asks you to type the volume''s name first. It won''t', 10
        db      'touch the volume SP-DOS started from, a read-only device, the volume', 10
        db      'you''re in, or a whole disk with partitions.', 10, 0
t_usage db      'FORMAT d [name] [-F 12|16|32]. Type FORMAT -? for help.', 10, 0
t_badtype db    '-F needs 12, 16 or 32.', 10, 0
t_badlabel db   'A volume''s name: 1 to 11 letters, digits, spaces, - or _.', 10, 0
t_nomedia db    'There''s no disk in that drive.', 10, 0
t_readonly db   'That device can''t be written to.', 10, 0
t_blocksize db  'FORMAT works on devices with 512-byte blocks only.', 10, 0
t_boot  db      'That''s where SP-DOS started from: FORMAT will never touch it.', 10, 0
t_partitioned db 'That disk has partitions: FORMAT one of them instead.', 10, 0
t_inside db     'You''re in that volume: change the working prefix first (PREFIX */).', 10, 0
t_toosmall db   'The device is too small for that type of FAT.', 10, 0
t_toobig db     'The device is too big for that type of FAT.', 10, 0
t_will1 db      'Everything on device ', 0
t_will2 db      ' (', 0
t_mb    db      ' MB', 0
t_now   db      ', now /', 0
t_will3 db      ') will be lost.', 10, 'It will become a FAT', 0
t_will4 db      ' volume: ', 0
t_will5 db      ' clusters of ', 0
t_bytes db      ' bytes', 0
t_named db      ', named ', 0
t_dot   db      '.', 10, 0
t_type1 db      'Type ', 0
t_type2 db      ' to go on, anything else to stop: ', 0
t_unchanged db  'Nothing was changed.', 10, 0
t_done  db      'Formatted: ', 0
t_comma db      ', ', 0
t_fat   db      'FAT', 0
w_format db     'FORMAT', 0
w_noname db     'NO NAME', 0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Variables and buffers (reserved: no room in the file; Zeros stays 0).
Device    dq    ?
HaveDevice dq   ?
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
Expected  dq    ?
Count     dq    ?
Serial    dd    ?
NewLabel  rb    16
Arg       rb    LINE_MAX + 1
Answer    rb    48
Info      rb    DI_SIZE
Other     rb    DI_SIZE
Block     rb    512
Zeros     rb    CHUNK * 512
