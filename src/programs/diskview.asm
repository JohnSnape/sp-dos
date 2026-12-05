; ===========================================================================
; SP-DOS - programs\diskview.asm
;
; Chapter 22: DISKVIEW, a look at disks as numbered blocks. It only reads,
; so it's safe to use on any disk, on any computer.
;
;   DISKVIEW                    list every disk and partition
;   DISKVIEW d [block [count]]  show blocks (block 0 if none is given)
;   DISKVIEW d -P               explain the disk's partition table
;
; d is a device's number from the list, or a volume's name (/DATA): the
; partition (or disk) that holds that volume. -P on a partition looks at
; the whole disk it's on.
; ===========================================================================

include 'program.inc'

        program main

COUNT_MAX       = 16                    ; blocks shown at most at once

main:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rsi, rcx
        mov     rcx, rsi                ; the device
        lea     rdx, [Arg]
        call    arg_next
        jc      .list
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .device
        cmp     al, '?'
        jne     .bad_option
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.list:
        call    list_devices
        xor     eax, eax
        jmp     .out
.device:
        lea     rcx, [Arg]
        call    find_device
        jc      .fail
        mov     [Device], rax
        mov     qword [First], 0        ; block 0, one block, unless the
        mov     qword [Count], 1        ; command line says otherwise
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .show
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .first
        cmp     al, 'P'
        jne     .bad_option
        call    partitions
        jmp     .result
.first:
        lea     rcx, [Arg]
        call    str_to_num
        jc      .bad_number
        mov     [First], rax
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .show
        lea     rcx, [Arg]
        call    str_to_num
        jc      .bad_number
        test    rax, rax
        jz      .bad_number
        cmp     rax, COUNT_MAX
        ja      .bad_number
        mov     [Count], rax
.show:
        call    show_blocks
.result:
        mov     eax, 0
        jnc     .out
        mov     eax, 2
        jmp     .out
.bad_number:
        mov     ecx, ERR_BAD_NUMBER
        lea     rdx, [Arg]
        call    show_error
        jmp     .fail
.bad_option:
        lea     rcx, [Arg]
        call    bad_option
.fail:
        mov     eax, 2
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; find_device: RCX = a device's number, or a volume's name (/DATA).
; Returns RAX = the device's number, with its record in Info. Carry set
; (and the error shown) if there's no such device.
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
        mov     rax, rbx
        jmp     .out
.by_name:
        xor     ebx, ebx                ; try each device's volume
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
        mov     rax, rbx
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

; @book-begin list
; ---------------------------------------------------------------------------
; list_devices: one line for each disk and partition.
; ---------------------------------------------------------------------------
list_devices:
        push    rbx
        sub     rsp, 32
        dos     DOS_CONNECT
        dos     DOS_PUTS, addr t_heading
        xor     ebx, ebx
.next:
        dos     DOS_DISKINFO, rbx, addr Info
        jc      .done
        mov     rcx, rbx                ; its number
        mov     edx, 4
        call    put_right
        lea     rax, [t_disk]           ; disk or partition
        test    qword [Info + DI.Flags], DISK_PARTITION
        jz      .kind
        lea     rax, [t_partition]
.kind:
        dos     DOS_PUTS, rax
        test    qword [Info + DI.Flags], DISK_NO_MEDIA
        jz      .sized
        dos     DOS_PUTS, addr t_nosize ; (an empty drive: no size)
        jmp     .parent
.sized:
        call    put_size                ; its size
        mov     rcx, qword [Info + DI.Blocks] ; blocks, and bytes in each
        mov     edx, 14
        call    put_right
        mov     rcx, qword [Info + DI.BlockSize]
        mov     edx, 7
        call    put_right
.parent:
        mov     rcx, qword [Info + DI.Parent] ; the disk a partition is on
        cmp     rcx, -1
        je      .no_parent
        mov     edx, 5
        call    put_right
        jmp     .volume
.no_parent:
        dos     DOS_PUTS, addr t_noparent
.volume:
        dos     DOS_PUTS, addr t_two
        cmp     byte [Info + DI.Name], 0
        je      .notes
        dos     DOS_PUTC, '/'
        dos     DOS_PUTS, addr Info + DI.Name
.notes:
        test    qword [Info + DI.Flags], DISK_REMOVABLE
        jz      .not_removable
        dos     DOS_PUTS, addr t_removable
.not_removable:
        test    qword [Info + DI.Flags], DISK_READ_ONLY
        jz      .not_ro
        dos     DOS_PUTS, addr t_readonly
.not_ro:
        test    qword [Info + DI.Flags], DISK_NO_MEDIA
        jz      .line_done
        dos     DOS_PUTS, addr t_nomedia
.line_done:
        dos     DOS_PUTC, 10
        inc     rbx
        jmp     .next
.done:
        add     rsp, 32
        pop     rbx
        ret
; @book-end

; put_size: Info's size, right-aligned in 10 places, as MB (or KB).
put_size:
        push    rbx
        sub     rsp, 32
        mov     rax, qword [Info + DI.Blocks]
        mul     qword [Info + DI.BlockSize]
        lea     rbx, [t_mb]
        shrd    rax, rdx, 20            ; (bytes / 1 MB)
        test    rax, rax
        jnz     .show
        mov     rax, qword [Info + DI.Blocks]
        mul     qword [Info + DI.BlockSize]
        shr     rax, 10
        lea     rbx, [t_kb]
.show:
        mov     rcx, rax
        mov     edx, 7
        call    put_right
        dos     DOS_PUTS, rbx
        add     rsp, 32
        pop     rbx
        ret

; put_right: RCX = a number, EDX = a width. Print it with commas, with
; spaces in front to fill the width.
put_right:
        push    rbx
        sub     rsp, 32
        mov     ebx, edx
        lea     rdx, [NumBuf]
        mov     r8d, 1
        call    num_to_dec
        sub     rbx, rax
.pad:
        test    rbx, rbx
        jle     .number
        dos     DOS_PUTC, ' '
        dec     rbx
        jmp     .pad
.number:
        dos     DOS_PUTS, addr NumBuf
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; read_block: RCX = a block number. Read it from Device into Block.
; Carry set (and the error shown) if it can't be read.
; ---------------------------------------------------------------------------
read_block:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        dos     DOS_READBLOCK, [Device], rbx, addr Block, 1
        jnc     .out
        mov     ecx, eax
        xor     edx, edx
        call    show_error
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; show_blocks: Count blocks from First, each as a heading and 16 bytes to
; a line: where in the block, the bytes in hex, then as text.
; ---------------------------------------------------------------------------
show_blocks:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rdi, [First]
        mov     r13, [Count]
.block:
        mov     rcx, rdi
        call    read_block
        jc      .out
        dos     DOS_PUTS, addr t_device
        dos     DOS_PUTDEC, [Device], 0
        dos     DOS_PUTS, addr t_block
        dos     DOS_PUTDEC, rdi, 1
        dos     DOS_PUTS, addr t_of
        mov     rcx, qword [Info + DI.Blocks]
        dec     rcx
        dos     DOS_PUTDEC, rcx, 1
        dos     DOS_PUTS, addr t_bytes1
        dos     DOS_PUTDEC, qword [Info + DI.BlockSize], 0
        dos     DOS_PUTS, addr t_bytes2
        xor     r12d, r12d              ; R12 = where in the block
.row:
        cmp     r12, qword [Info + DI.BlockSize]
        jae     .next_block
        lea     rsi, [Block]
        add     rsi, r12
        call    show_row
        add     r12, 16
        jmp     .row
.next_block:
        inc     rdi
        dec     r13
        jnz     .block
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; show_row: RSI = 16 bytes, R12 = where they are in the block.
;   0010  65 0D 0A 44 61 76 65 0D  0A 42 6F 62 0D 0A 00 00  |e..Dave..Bob....|
show_row:
        push    rbx
        push    rdi
        sub     rsp, 40
        lea     rdi, [OutLine]
        mov     rax, r12
        mov     ecx, 4
        call    put_hex
        mov     word [rdi], '  '
        add     rdi, 2
        xor     ebx, ebx
.hex:
        movzx   eax, byte [rsi + rbx]
        mov     ecx, 2
        call    put_hex
        mov     byte [rdi], ' '
        inc     rdi
        cmp     rbx, 7
        jne     .next_hex
        mov     byte [rdi], ' '
        inc     rdi
.next_hex:
        inc     rbx
        cmp     rbx, 16
        jb      .hex
        mov     word [rdi], ' |'
        add     rdi, 2
        xor     ebx, ebx
.text:
        mov     al, [rsi + rbx]
        cmp     al, ' '
        jb      .dot
        cmp     al, '~'
        jbe     .char
.dot:
        mov     al, '.'
.char:
        mov     [rdi], al
        inc     rdi
        inc     rbx
        cmp     rbx, 16
        jb      .text
        mov     dword [rdi], '|' + 10 * 256
        dos     DOS_PUTS, addr OutLine
        add     rsp, 40
        pop     rdi
        pop     rbx
        ret

; put_hex: RAX = a number, ECX = digits. Writes them at RDI; RDI moves on.
put_hex:
        lea     rdx, [rdi + rcx]
.digit:
        dec     rdx
        mov     r8d, eax
        and     r8d, 0x0F
        lea     r9, [HexDigits]
        mov     r8b, [r9 + r8]
        mov     [rdx], r8b
        shr     rax, 4
        cmp     rdx, rdi
        ja      .digit
        add     rdi, rcx
        ret

; @book-begin mbr
; ---------------------------------------------------------------------------
; partitions: explain block 0 of the disk: a FAT boot sector (the whole
; disk is one volume), an MBR partition table, or the protective MBR in
; front of a GPT. Carry set if a block couldn't be read.
;
; The MBR's table is at offset 446: four 16-byte entries, each with a
; boot flag (0x80), a type byte, and its first block and size in blocks
; (32 bits each). Block 0 ends with the signature 55 AA.
; ---------------------------------------------------------------------------
partitions:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rcx, qword [Info + DI.Parent] ; a partition: look at its disk
        cmp     rcx, -1
        je      .disk
        mov     [Device], rcx
        dos     DOS_PUTS, addr t_ondisk
        dos     DOS_PUTDEC, [Device], 0
        dos     DOS_PUTS, addr t_dot
        dos     DOS_DISKINFO, [Device], addr Info
.disk:
        xor     ecx, ecx
        call    read_block
        jc      .out
        cmp     word [Block + 510], 0xAA55
        je      .signed
        dos     DOS_PUTS, addr t_nosig
        jmp     .ok
.signed:
        cmp     dword [Block + 54], 'FAT1'      ; FAT12 or FAT16
        je      .superfloppy
        cmp     dword [Block + 82], 'FAT3'      ; FAT32
        jne     .mbr
.superfloppy:
        dos     DOS_PUTS, addr t_bootsector
        jmp     .ok
.mbr:
        dos     DOS_PUTS, addr t_mbr
        xor     ebx, ebx                ; RBX = entry 0 to 3
        mov     byte [HasGpt], 0
.entry:
        imul    rsi, rbx, 16
        lea     rax, [Block + 446]
        add     rsi, rax                ; RSI = the entry
        lea     rcx, [rbx + 1]
        mov     edx, 3
        call    put_right
        movzx   edi, byte [rsi + 4]     ; RDI = its type
        test    edi, edi
        jnz     .used
        dos     DOS_PUTS, addr t_empty
        jmp     .next_entry
.used:
        lea     rax, [t_noboot]
        cmp     byte [rsi], 0x80
        jne     .boot
        lea     rax, [t_boot]
.boot:
        dos     DOS_PUTS, rax
        dos     DOS_PUTS, addr t_0x
        mov     ecx, edi
        mov     edx, 2
        dos     DOS_PUTHEX, rcx, rdx
        dos     DOS_PUTC, ' '
        mov     ecx, edi
        call    mbr_type_name           ; RAX = its name
        mov     rcx, rax
        call    put_field
        mov     ecx, [rsi + 8]          ; first block
        mov     edx, 12
        call    put_right
        mov     ecx, [rsi + 12]         ; how many
        mov     edx, 14
        call    put_right
        dos     DOS_PUTC, 10
        cmp     edi, 0xEE
        jne     .next_entry
        mov     byte [HasGpt], 1
.next_entry:
        inc     rbx
        cmp     rbx, 4
        jb      .entry
        cmp     byte [HasGpt], 0
        je      .ok
        call    gpt
        jmp     .out
.ok:
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; put_field: RCX = a string. Print it in a 22-character field.
put_field:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        call    str_len
        mov     rcx, 22
        sub     rcx, rax
        mov     [Pad], rcx
        dos     DOS_PUTS, rbx
.pad:
        cmp     qword [Pad], 0
        jle     .out
        dos     DOS_PUTC, ' '
        dec     qword [Pad]
        jmp     .pad
.out:
        add     rsp, 32
        pop     rbx
        ret

; mbr_type_name: ECX = an MBR partition type. Returns RAX = its name.
mbr_type_name:
        lea     rax, [MbrTypes]
.next:
        movzx   edx, byte [rax]
        cmp     dl, 0xFF
        je      .unknown
        cmp     edx, ecx
        je      .found
.skip:
        inc     rax                     ; past the type byte and its name
.to_end:
        cmp     byte [rax], 0
        je      .skip_zero
        inc     rax
        jmp     .to_end
.skip_zero:
        inc     rax
        jmp     .next
.found:
        inc     rax
        ret
.unknown:
        lea     rax, [t_unknowntype]
        ret

; @book-begin gpt
; ---------------------------------------------------------------------------
; gpt: the GUID Partition Table. Block 1 is its header ("EFI PART"),
; which says where the table of entries starts, how many entries there
; are and how big each is (usually 128 entries of 128 bytes, from block 2).
; Each entry: a type GUID (what kind of partition), a GUID of its own, its
; first and last blocks, flags, and a name in 16-bit characters.
; ---------------------------------------------------------------------------
gpt:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     ecx, 1
        call    read_block
        jc      .out
        cmp     dword [Block], 'EFI '
        jne     .no_header
        cmp     dword [Block + 4], 'PART'
        je      .header
.no_header:
        dos     DOS_PUTS, addr t_nogpt
        clc
        jmp     .out
.header:
        mov     rdi, qword [Block + 72] ; RDI = the entries' first block
        mov     r12d, dword [Block + 80]      ; R12 = how many entries
        mov     r13d, dword [Block + 84]      ; R13 = the size of each
        dos     DOS_PUTS, addr t_gpt1
        dos     DOS_PUTDEC, r12, 0
        dos     DOS_PUTS, addr t_gpt2
        dos     DOS_PUTDEC, r13, 0
        dos     DOS_PUTS, addr t_gpt3
        dos     DOS_PUTDEC, rdi, 1
        dos     DOS_PUTS, addr t_gpt4
        test    r13, r13
        jz      .done
        xor     ebx, ebx                ; RBX = the entry's number
        mov     rsi, qword [Info + DI.BlockSize]      ; (start by reading)
.entry:
        cmp     rbx, r12
        jae     .done
        cmp     rsi, qword [Info + DI.BlockSize]
        jb      .have
        mov     rcx, rdi                ; the next block of entries
        call    read_block
        jc      .out
        inc     rdi
        xor     esi, esi
.have:
        lea     rcx, [Block]            ; RCX = this entry
        add     rcx, rsi
        add     rsi, r13
        inc     rbx
        mov     rax, [rcx]              ; an all-zero type: unused
        or      rax, [rcx + 8]
        jz      .entry
        call    show_gpt_entry
        jmp     .entry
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

; show_gpt_entry: RCX = an entry, RBX = its number (from 1).
show_gpt_entry:
        push    rsi
        push    rdi
        sub     rsp, 40
        mov     rsi, rcx
        mov     rcx, rbx
        mov     edx, 3
        call    put_right
        dos     DOS_PUTS, addr t_two
        mov     rcx, [rsi + 32]         ; first and last blocks
        mov     edx, 12
        call    put_right
        mov     rcx, [rsi + 40]
        mov     edx, 14
        call    put_right
        dos     DOS_PUTS, addr t_two
        mov     rcx, rsi                ; the type, by name if we know it
        call    gpt_type_name
        jc      .guid
        mov     rcx, rax
        call    put_field
        jmp     .name
.guid:
        mov     rcx, rsi
        call    put_guid
        dos     DOS_PUTC, ' '
.name:
        lea     rdi, [NameBuf]          ; its name: 16-bit to 8-bit
        xor     ecx, ecx
.char:
        cmp     ecx, 36
        jae     .named
        movzx   eax, word [rsi + 56 + rcx * 2]
        test    eax, eax
        jz      .named
        cmp     eax, 0xFF
        jbe     .keep
        mov     eax, '?'
.keep:
        mov     [rdi + rcx], al
        inc     ecx
        jmp     .char
.named:
        mov     byte [rdi + rcx], 0
        dos     DOS_PUTS, addr NameBuf
        dos     DOS_PUTC, 10
        add     rsp, 40
        pop     rdi
        pop     rsi
        ret

; gpt_type_name: RCX = a type GUID (16 bytes). Returns RAX = its name;
; carry set if it isn't one we know.
gpt_type_name:
        lea     rax, [GptTypes]
.next:
        cmp     byte [rax + 16], 0
        je      .unknown                ; (the list ends with an empty name)
        mov     rdx, [rcx]
        cmp     rdx, [rax]
        jne     .skip
        mov     rdx, [rcx + 8]
        cmp     rdx, [rax + 8]
        jne     .skip
        add     rax, 16
        clc
        ret
.skip:
        add     rax, 16                 ; past the GUID and its name
.to_end:
        cmp     byte [rax], 0
        je      .after
        inc     rax
        jmp     .to_end
.after:
        inc     rax
        jmp     .next
.unknown:
        stc
        ret

; put_guid: RCX = a GUID. Print it the usual way: 8-4-4-4-12 hex digits.
; The first three parts are stored backwards (low byte first); the rest
; in order.
put_guid:
        push    rsi
        push    rdi
        sub     rsp, 40
        mov     rsi, rcx
        lea     rdi, [OutLine]
        mov     eax, [rsi]
        mov     ecx, 8
        call    put_hex
        mov     byte [rdi], '-'
        inc     rdi
        movzx   eax, word [rsi + 4]
        mov     ecx, 4
        call    put_hex
        mov     byte [rdi], '-'
        inc     rdi
        movzx   eax, word [rsi + 6]
        mov     ecx, 4
        call    put_hex
        mov     byte [rdi], '-'
        inc     rdi
        xor     edx, edx
.bytes:
        cmp     edx, 2
        jne     .no_dash
        mov     byte [rdi], '-'
        inc     rdi
.no_dash:
        push    rdx
        movzx   eax, byte [rsi + 8 + rdx]
        mov     ecx, 2
        call    put_hex
        pop     rdx
        inc     edx
        cmp     edx, 8
        jb      .bytes
        mov     byte [rdi], 0
        dos     DOS_PUTS, addr OutLine
        add     rsp, 40
        pop     rdi
        pop     rsi
        ret

t_help  db      'DISKVIEW                    list every disk and partition', 10
        db      'DISKVIEW d [block [count]]  show blocks (up to 16), in hex and text', 10
        db      'DISKVIEW d -P               explain the partition table', 10
        db      'd is a number from the list, or a volume''s name such as /DATA.', 10
        db      'DISKVIEW only reads: it never changes a disk.', 10, 0
t_heading db    'DEVICE  KIND             SIZE        BLOCKS  BYTES  DISK  VOLUME', 10, 0
t_disk  db      '    disk      ', 0
t_partition db  '    partition ', 0
t_mb    db      ' MB', 0
t_kb    db      ' KB', 0
t_noparent db   '     ', 0
t_nosize db     '         -             -      -', 0
t_two   db      '  ', 0
t_removable db  '  (removable)', 0
t_readonly db   '  (read-only)', 0
t_nomedia db    '  (no disk in it)', 0
t_device db     'Device ', 0
t_block db      ', block ', 0
t_of    db      ' of 0 to ', 0
t_bytes1 db     ' (', 0
t_bytes2 db     ' bytes):', 10, 0
t_ondisk db     'That''s a partition; its partition table is on device ', 0
t_dot   db      '.', 10, 0
t_nosig db      'Block 0 doesn''t end with 55 AA: there''s no partition table.', 10, 0
t_bootsector db 'Block 0 is a FAT boot sector, not a partition table: the whole disk', 10
        db      'is one volume, with no partitions (a "superfloppy").', 10, 0
t_mbr   db      'MBR partition table (block 0, offset 446):', 10
        db      '  #  BOOT  TYPE                        FIRST BLOCK        BLOCKS', 10, 0
t_empty db      '  (empty)', 10, 0
t_boot  db      '  *     ', 0
t_noboot db     '        ', 0
t_0x    db      '0x', 0
t_unknowntype db '?', 0
t_nogpt db      'Type 0xEE says GPT, but block 1 has no "EFI PART" header.', 10, 0
t_gpt1  db      10, 'GPT (header in block 1): ', 0
t_gpt2  db      ' entries of ', 0
t_gpt3  db      ' bytes from block ', 0
t_gpt4  db      ':', 10
        db      '  #   FIRST BLOCK    LAST BLOCK  TYPE                  NAME', 10, 0

; MBR partition types: the type byte, then its name. 0xFF ends the list.
MbrTypes:
        db      0x01, 'FAT12', 0
        db      0x04, 'FAT16 (under 32 MB)', 0
        db      0x05, 'Extended', 0
        db      0x06, 'FAT16', 0
        db      0x07, 'NTFS or exFAT', 0
        db      0x0B, 'FAT32', 0
        db      0x0C, 'FAT32 (LBA)', 0
        db      0x0E, 'FAT16 (LBA)', 0
        db      0x0F, 'Extended (LBA)', 0
        db      0x82, 'Linux swap', 0
        db      0x83, 'Linux', 0
        db      0xEE, 'GPT protective', 0
        db      0xEF, 'EFI system', 0
        db      0xFF

; GPT partition types: the GUID, then its name. An empty name ends it.
macro gpt_type d1, w1, w2, b1, b2, b3, b4, b5, b6, b7, b8, name
{
        dd      d1
        dw      w1, w2
        db      b1, b2, b3, b4, b5, b6, b7, b8
        db      name, 0
}
GptTypes:
        gpt_type 0xC12A7328, 0xF81F, 0x11D2, 0xBA,0x4B,0x00,0xA0,0xC9,0x3E,0xC9,0x3B, 'EFI system'
        gpt_type 0xEBD0A0A2, 0xB9E5, 0x4433, 0x87,0xC0,0x68,0xB6,0xB7,0x26,0x99,0xC7, 'Basic data'
        gpt_type 0xE3C9E316, 0x0B5C, 0x4DB8, 0x81,0x7D,0xF9,0x2D,0xF0,0x02,0x15,0xAE, 'Microsoft reserved'
        gpt_type 0x0FC63DAF, 0x8483, 0x4772, 0x8E,0x79,0x3D,0x69,0xD8,0x47,0x7D,0xE4, 'Linux'
        gpt_type 0x0657FD6D, 0xA4AB, 0x43C4, 0x84,0xE5,0x09,0x33,0xC8,0x4B,0x4F,0x4F, 'Linux swap'
        dq      0, 0
        db      0
HexDigits db    '0123456789ABCDEF'

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Buffers and variables (reserved at the end: no room in the file).
Device  dq      ?
First   dq      ?
Count   dq      ?
Pad     dq      ?
HasGpt  db      ?
Arg     rb      LINE_MAX + 1
Info    rb      DI_SIZE
NumBuf  rb      32
NameBuf rb      40
OutLine rb      100
Block   rb      4096                    ; (blocks can be up to 4 KB)
