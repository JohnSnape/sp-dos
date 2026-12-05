; ===========================================================================
; SP-DOS - programs\install\gpt.asm
;
; Partition tables, for INSTALL. The kind PCs with UEFI have is a GPT:
;
;   block 0         the "protective MBR": tells older programs to keep off
;   block 1         the header
;   block 2 on      the entries, 128 bytes for each partition
;   ...             the partitions
;   at the end      the entries again, then the header again, in the disk's
;                   last block
;
; Both headers have checksums of themselves and of the entries, so a table
; that was half written can be told from a good one, and then the other copy
; is used. INSTALL writes the copy at the end first. If the PC is switched off
; in the middle, one of the two is always good.
;
; A_BLOCKS from the start and B_BLOCKS from the end hold all of that. They're
; read, changed, saved and written as two pieces.
; ===========================================================================

A_BLOCKS        = 34
B_BLOCKS        = 33

TABLE_NONE      = 0                     ; what read_table finds: nothing
TABLE_GPT       = 1                     ; a good GPT
TABLE_MBR       = 2                     ; the old kind of table
TABLE_BAD       = 3                     ; a GPT that isn't right, or that's
                                        ; laid out in a way we don't handle
TABLE_VOLUME    = 4                     ; something, but no table
TABLE_ERROR     = 5                     ; can't be read

GH.Size         = 12                    ; the header
GH.Crc          = 16
GH.Me           = 24
GH.Other        = 32
GH.First        = 40
GH.Last         = 48
GH.Guid         = 56
GH.Entries      = 72
GH.Number       = 80
GH.EntrySize    = 84
GH.EntriesCrc   = 88

GE.Type         = 0                     ; an entry
GE.Guid         = 16
GE.First        = 32
GE.Last         = 40
GE.Flags        = 48
GE.Name         = 56
GE_SIZE         = 128

; The file an old table is saved in: this block, then the two pieces.
SV.Magic        = 0
SV.Blocks       = 8                     ; the disk's size
SV.BStart       = 16
SV.Guid         = 32                    ; the GUID the new table gave the disk
SV.Crc          = 48                    ; the sum of the new entries
SV.Name         = 64                    ; what the disk calls itself
SAVE_SIZE       = 512 * (1 + A_BLOCKS + B_BLOCKS)
SAVE_MAGIC      = 'SPDOSTBL'

macro gpt_data
{
align 8
Disk            dq      ?               ; the device number of the disk
DiskBlocks      dq      ?
BStart          dq      ?               ; where the piece at the end starts
EntNum          dq      ?
FirstUse        dq      ?
LastUse         dq      ?
FreeStart       dq      ?               ; the largest free piece
FreeMB          dq      ?
DiskInfo        rb      DI_SIZE
align 16
SaveHead        rb      512             ; (these three in a row are the file)
OldA            rb      A_BLOCKS * 512
OldB            rb      B_BLOCKS * 512
NewA            rb      A_BLOCKS * 512
NewB            rb      B_BLOCKS * 512
Check           rb      A_BLOCKS * 512
PartRec         rb      PI_SIZE
}

; ---------------------------------------------------------------------------
; disk_rd, disk_wr: RCX = the first block, RDX = how many, R8 = the memory.
; Carry set if it doesn't work (RAX = the error).
; ---------------------------------------------------------------------------
disk_rd:
        sub     rsp, 40
        mov     r9, rdx
        mov     rdx, rcx
        dos     DOS_READBLOCK, [Disk], rdx, r8, r9
        lea     rsp, [rsp + 40]
        ret
disk_wr:
        sub     rsp, 40
        mov     r9, rdx
        mov     rdx, rcx
        dos     DOS_WRITEBLOCK, [Disk], rdx, r8, r9
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; sum32: RCX = some bytes, RDX = how many. Returns EAX = their CRC-32.
; ---------------------------------------------------------------------------
sum32:
        mov     eax, -1
        test    rdx, rdx
        jz      .done
.byte:
        xor     al, [rcx]
        mov     r8d, 8
.bit:
        shr     eax, 1
        jnc     .clear
        xor     eax, 0xEDB88320
.clear:
        dec     r8d
        jnz     .bit
        inc     rcx
        dec     rdx
        jnz     .byte
.done:
        not     eax
        ret

; header_ok: RCX = a header, RDX = the block it was read from. Carry set if
; it isn't a good one.
header_ok:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rcx
        mov     rax, 'EFI PART'
        cmp     [rbx], rax
        jne     .bad
        cmp     [rbx + GH.Me], rdx
        jne     .bad
        mov     edx, [rbx + GH.Size]
        cmp     edx, 92
        jb      .bad
        cmp     edx, 512
        ja      .bad
        mov     esi, [rbx + GH.Crc]     ; the sum is made with 0 in its place
        mov     dword [rbx + GH.Crc], 0
        mov     rcx, rbx
        call    sum32
        mov     [rbx + GH.Crc], esi
        cmp     eax, esi
        jne     .bad
        clc
        jmp     .out
.bad:
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; read_table: RCX = a disk's device number. Reads its partition table into
; OldA and OldB, and checks it. Returns RAX = one of TABLE_. With TABLE_GPT,
; EntNum, FirstUse, LastUse, FreeStart and FreeMB are filled in.
; ---------------------------------------------------------------------------
read_table:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     [Disk], rcx
        mov     qword [FreeMB], 0
        dos     DOS_DISKINFO, [Disk], addr DiskInfo
        jc      .error
        mov     rax, qword [DiskInfo + DI.Blocks]
        mov     [DiskBlocks], rax
        cmp     rax, MB_MIN * MB_BLOCKS
        jb      .error
        sub     rax, B_BLOCKS
        mov     [BStart], rax           ; (unless the header says otherwise)
        xor     ecx, ecx
        mov     edx, A_BLOCKS
        lea     r8, [OldA]
        call    disk_rd
        jc      .error
        lea     rbx, [OldA + 512]
        mov     rax, 'EFI PART'
        cmp     [rbx], rax
        je      .gpt

        ; No GPT. An MBR with partitions in it?
        cmp     word [OldA + 510], 0xAA55
        jne     .empty
        lea     rdx, [OldA + 446 + 4]   ; the four types
        mov     ecx, 4
.type:
        mov     al, [rdx]
        cmp     al, 0xEE                ; (one that protects a GPT: so there
        je      .bad                    ; should be one)
        add     rdx, 16
        dec     ecx
        jnz     .type
        mov     eax, dword [OldA + 54]  ; a FAT or NTFS volume has code or text
        cmp     eax, 'FAT1'             ; where the four would be
        je      .volume
        cmp     dword [OldA + 82], 'FAT3'
        je      .volume
        cmp     dword [OldA + 3], 'NTFS'
        je      .volume
        cmp     dword [OldA + 3], 'EXFA'
        je      .volume
        lea     rdx, [OldA + 446 + 4]
        mov     ecx, 4
.any:
        cmp     byte [rdx], 0
        jne     .mbr
        add     rdx, 16
        dec     ecx
        jnz     .any
.empty:                                 ; nothing at all?
        lea     rdx, [OldA]
        mov     ecx, A_BLOCKS * 512 / 8
.zero:
        cmp     qword [rdx], 0
        jne     .volume
        add     rdx, 8
        dec     ecx
        jnz     .zero
        mov     eax, TABLE_NONE
        jmp     .out
.mbr:
        mov     eax, TABLE_MBR
        jmp     .out
.volume:
        mov     eax, TABLE_VOLUME
        jmp     .out

        ; A GPT: both copies have to be good, and the same.
.gpt:
        mov     rcx, rbx
        mov     edx, 1
        call    header_ok
        jc      .bad
        cmp     qword [rbx + GH.Entries], 2
        jne     .bad
        cmp     dword [rbx + GH.EntrySize], GE_SIZE
        jne     .bad
        mov     eax, [rbx + GH.Number]
        cmp     eax, 128
        ja      .bad
        test    eax, eax
        jz      .bad
        mov     [EntNum], rax
        shl     eax, 7
        mov     edx, eax
        lea     rcx, [OldA + 1024]
        call    sum32
        cmp     eax, [rbx + GH.EntriesCrc]
        jne     .bad
        mov     rax, [rbx + GH.Other]
        cmp     rax, [DiskBlocks]
        jae     .bad
        sub     rax, B_BLOCKS - 1
        jbe     .bad
        mov     [BStart], rax
        mov     rcx, rax
        mov     edx, B_BLOCKS
        lea     r8, [OldB]
        call    disk_rd
        jc      .error
        lea     rsi, [OldB + (B_BLOCKS - 1) * 512]
        mov     rcx, rsi
        mov     rdx, [rbx + GH.Other]
        call    header_ok
        jc      .bad
        cmp     qword [rsi + GH.Other], 1
        jne     .bad
        mov     eax, [rbx + GH.EntriesCrc]
        cmp     [rsi + GH.EntriesCrc], eax
        jne     .bad
        mov     eax, [rbx + GH.Number]
        cmp     [rsi + GH.Number], eax
        jne     .bad
        mov     rcx, [rsi + GH.Entries] ; its entries, in the same piece
        sub     rcx, [BStart]
        jb      .bad
        cmp     rcx, B_BLOCKS - 1
        jae     .bad
        mov     rax, [EntNum]           ; how many blocks those are
        add     rax, 3
        shr     rax, 2
        add     rax, rcx
        cmp     rax, B_BLOCKS - 1
        ja      .bad
        shl     rcx, 9
        lea     rax, [OldB]
        add     rcx, rax
        mov     rdx, [EntNum]
        shl     rdx, 7
        call    sum32
        cmp     eax, [rsi + GH.EntriesCrc]
        jne     .bad
        mov     rax, [rbx + GH.First]
        cmp     rax, A_BLOCKS
        jb      .bad
        mov     [FirstUse], rax
        mov     rax, [rbx + GH.Last]
        cmp     rax, [BStart]
        jae     .bad
        mov     [LastUse], rax
        call    find_free
        mov     eax, TABLE_GPT
        jmp     .out
.bad:
        mov     eax, TABLE_BAD
        jmp     .out
.error:
        mov     eax, TABLE_ERROR
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; find_free: the largest piece of the disk that's in no partition, from the
; entries in OldA. It starts at a multiple of 1 MB, as disks like it. A free
; piece starts at the first usable block or after a partition.
; ---------------------------------------------------------------------------
find_free:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     qword [FreeMB], 0
        mov     rcx, [FirstUse]
        call    .try
        lea     rsi, [OldA + 1024]
        mov     rbx, [EntNum]
.entry:
        call    entry_used
        jz      .next
        mov     rcx, [rsi + GE.Last]
        inc     rcx
        call    .try
.next:
        add     rsi, GE_SIZE
        dec     rbx
        jnz     .entry
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret
; .try: how much is free from block RCX on?
.try:
        add     rcx, MB_BLOCKS - 1
        and     rcx, -MB_BLOCKS
        mov     r8, [LastUse]           ; R8 = the last free block
        cmp     rcx, r8
        ja      .full
        lea     rdx, [OldA + 1024]
        mov     r9, [EntNum]
.other:
        mov     rax, [rdx + GE.Type]
        or      rax, [rdx + GE.Type + 8]
        jz      .skip
        cmp     [rdx + GE.Last], rcx    ; one that ends before it
        jb      .skip
        mov     rax, [rdx + GE.First]
        cmp     rax, rcx                ; one that's there already
        jbe     .full
        dec     rax
        cmp     rax, r8
        cmovb   r8, rax
.skip:
        add     rdx, GE_SIZE
        dec     r9
        jnz     .other
        inc     r8
        sub     r8, rcx
        jbe     .full
        shr     r8, 11                  ; blocks to MB
        cmp     r8, [FreeMB]
        jbe     .full
        mov     [FreeMB], r8
        mov     [FreeStart], rcx
.full:
        ret

; entry_used: RSI = an entry. Zero flag set if it isn't used.
entry_used:
        mov     rax, [rsi + GE.Type]
        or      rax, [rsi + GE.Type + 8]
        ret

; ---------------------------------------------------------------------------
; new_table: forget what's on the disk: an empty GPT, in OldA and OldB's
; place in NewA and NewB, and the whole disk free. (OldA and OldB stay as
; they were read. They're what is saved.) Carry set if the disk's end can't
; be read.
; ---------------------------------------------------------------------------
new_table:
        push    rdi
        sub     rsp, 32
        mov     rax, [DiskBlocks]
        sub     rax, B_BLOCKS
        mov     [BStart], rax
        mov     rcx, rax
        mov     edx, B_BLOCKS
        lea     r8, [OldB]
        call    disk_rd
        jc      .out
        lea     rdi, [NewA]             ; (NewB comes right after it)
        mov     ecx, (A_BLOCKS + B_BLOCKS) * 512
        xor     eax, eax
        rep     stosb
        ; The protective MBR: one partition of type EE, over the whole disk.
        lea     rdi, [NewA + 446]
        mov     dword [rdi], 0x00020000
        mov     dword [rdi + 4], 0xFFFFFFEE
        mov     dword [rdi + 8], 1
        mov     rax, [DiskBlocks]
        dec     rax
        mov     ecx, 0xFFFFFFFF
        cmp     rax, rcx
        cmova   rax, rcx
        mov     [rdi + 12], eax
        mov     word [NewA + 510], 0xAA55
        ; The header.
        lea     rdi, [NewA + 512]
        mov     rax, 'EFI PART'
        mov     [rdi], rax
        mov     dword [rdi + 8], 0x00010000
        mov     dword [rdi + GH.Size], 92
        mov     qword [rdi + GH.Me], 1
        mov     rax, [DiskBlocks]
        dec     rax
        mov     [rdi + GH.Other], rax
        mov     qword [rdi + GH.First], A_BLOCKS
        mov     rax, [BStart]
        dec     rax
        mov     [rdi + GH.Last], rax
        mov     [LastUse], rax
        mov     qword [FirstUse], A_BLOCKS
        lea     rcx, [rdi + GH.Guid]
        xor     edx, edx
        call    new_guid
        mov     qword [rdi + GH.Entries], 2
        mov     dword [rdi + GH.Number], 128
        mov     dword [rdi + GH.EntrySize], GE_SIZE
        mov     qword [EntNum], 128
        mov     qword [FreeStart], MB_BLOCKS
        mov     rax, [LastUse]
        sub     rax, MB_BLOCKS - 1
        shr     rax, 11
        mov     [FreeMB], rax
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        ret

; same_table: NewA = OldA, NewB = OldB, to add partitions to.
same_table:
        push    rsi
        push    rdi
        lea     rsi, [OldA]
        lea     rdi, [NewA]
        mov     ecx, (A_BLOCKS + B_BLOCKS) * 512
        rep     movsb
        pop     rdi
        pop     rsi
        ret

; ---------------------------------------------------------------------------
; free_entries: RAX = how many entries of the table in NewA aren't used.
; ---------------------------------------------------------------------------
free_entries:
        lea     rdx, [NewA + 1024]
        mov     rcx, [EntNum]
        xor     eax, eax
.next:
        mov     r8, [rdx + GE.Type]
        or      r8, [rdx + GE.Type + 8]
        jnz     .used
        inc     rax
.used:
        add     rdx, GE_SIZE
        dec     rcx
        jnz     .next
        ret

; ---------------------------------------------------------------------------
; fill_table: put the plan into the table in NewA, and make NewB from it.
; ---------------------------------------------------------------------------
fill_table:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        lea     rbx, [Plan]
        mov     r12, [PlanN]
        lea     rsi, [NewA + 1024]
.partition:
        call    entry_used              ; the next free entry
        jz      .free
        add     rsi, GE_SIZE
        jmp     .partition
.free:
        mov     rax, rsi
        lea     rcx, [NewA + 1024]
        sub     rax, rcx
        shr     rax, 7
        mov     [rbx + PL.Entry], rax
        lea     rcx, [rbx + PL.Guid]
        mov     rdx, [rbx + PL.Kind]
        call    new_guid
        mov     rax, [rbx + PL.Guid]
        mov     [rsi + GE.Guid], rax
        mov     rax, [rbx + PL.Guid + 8]
        mov     [rsi + GE.Guid + 8], rax
        lea     rdx, [TypeSystem]
        cmp     qword [rbx + PL.Kind], PART_SYSTEM
        je      .type
        lea     rdx, [TypeData]
.type:
        mov     rax, [rdx]
        mov     [rsi + GE.Type], rax
        mov     rax, [rdx + 8]
        mov     [rsi + GE.Type + 8], rax
        mov     rax, [rbx + PL.Start]
        mov     [rsi + GE.First], rax
        add     rax, [rbx + PL.Blocks]
        dec     rax
        mov     [rsi + GE.Last], rax
        mov     qword [rsi + GE.Flags], 0
        lea     rdi, [rsi + GE.Name]    ; "SP-DOS system", "SP-DOS DATA1"
        lea     rdx, [w_part]
        call    .text
        lea     rdx, [w_systempart]
        cmp     qword [rbx + PL.Kind], PART_SYSTEM
        je      .its_name
        lea     rdx, [rbx + PL.Name]
.its_name:
        call    .text
        mov     word [rdi], 0
        add     rsi, GE_SIZE
        add     rbx, PL_SIZE
        dec     r12
        jnz     .partition

        ; The checksums.
        lea     rbx, [NewA + 512]
        lea     rcx, [NewA + 1024]
        mov     rdx, [EntNum]
        shl     rdx, 7
        call    sum32
        mov     [rbx + GH.EntriesCrc], eax
        ; The header at the end: the same, with the two places swapped. A disk
        ; that had a GPT keeps its entries where they were.
        mov     r12, [rbx + GH.Other]
        sub     r12, 32
        cmp     qword [Whole], 0
        jne     .second
        mov     r12, qword [OldB + (B_BLOCKS - 1) * 512 + GH.Entries]
.second:
        mov     rsi, rbx
        lea     rdi, [NewB + (B_BLOCKS - 1) * 512]
        mov     ecx, 512
        rep     movsb
        lea     rdi, [NewB + (B_BLOCKS - 1) * 512]
        mov     rax, [rbx + GH.Other]
        mov     [rdi + GH.Me], rax
        mov     qword [rdi + GH.Other], 1
        mov     [rdi + GH.Entries], r12
        mov     rcx, rbx
        call    header_sum
        mov     rcx, rdi
        call    header_sum
        mov     rax, r12                ; and its entries
        sub     rax, [BStart]
        shl     rax, 9
        lea     rdi, [NewB]
        add     rdi, rax
        lea     rsi, [NewA + 1024]
        mov     rcx, [EntNum]
        shl     rcx, 7
        rep     movsb
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; .text: the string RDX, as 16-bit characters at RDI.
.text:
        movzx   eax, byte [rdx]
        test    eax, eax
        jz      .text_end
        stosw
        inc     rdx
        jmp     .text
.text_end:
        ret

; header_sum: RCX = a header: its checksum.
header_sum:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        mov     dword [rbx + GH.Crc], 0
        mov     edx, [rbx + GH.Size]
        call    sum32
        mov     [rbx + GH.Crc], eax
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; put_table: RCX = the piece for the start, RDX = the piece for the end, R8 =
; 1 to write block 0 too. Writes them (the end first, and each header after
; its entries), then reads them back and compares. Carry set if it isn't all
; there (RAX = the error).
; ---------------------------------------------------------------------------
put_table:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        mov     rdi, rdx
        mov     rbx, r8
        mov     rcx, [BStart]
        mov     edx, B_BLOCKS - 1
        mov     r8, rdi
        call    disk_wr
        jc      .out
        mov     rcx, [BStart]
        add     rcx, B_BLOCKS - 1
        mov     edx, 1
        lea     r8, [rdi + (B_BLOCKS - 1) * 512]
        call    disk_wr
        jc      .out
        mov     ecx, 2
        mov     edx, A_BLOCKS - 2
        lea     r8, [rsi + 1024]
        call    disk_wr
        jc      .out
        mov     ecx, 1
        mov     edx, 1
        lea     r8, [rsi + 512]
        call    disk_wr
        jc      .out
        test    rbx, rbx
        jz      .written
        xor     ecx, ecx
        mov     edx, 1
        mov     r8, rsi
        call    disk_wr
        jc      .out
.written:
        xor     ecx, ecx                ; is it all there?
        mov     edx, A_BLOCKS
        lea     r8, [Check]
        call    disk_rd
        jc      .out
        lea     rdx, [Check]
        mov     ecx, A_BLOCKS * 512
.start:
        mov     rax, [rsi]
        cmp     rax, [rdx]
        jne     .wrong
        add     rsi, 8
        add     rdx, 8
        sub     ecx, 8
        jnz     .start
        mov     rcx, [BStart]
        mov     edx, B_BLOCKS
        lea     r8, [Check]
        call    disk_rd
        jc      .out
        lea     rdx, [Check]
        mov     ecx, B_BLOCKS * 512
.end:
        mov     rax, [rdi]
        cmp     rax, [rdx]
        jne     .wrong
        add     rdi, 8
        add     rdx, 8
        sub     ecx, 8
        jnz     .end
        clc
        jmp     .out
.wrong:
        mov     eax, ERR_FIRMWARE
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; write_plan: the new table, then have the firmware look at the disk again,
; and find the new partitions' device numbers. If anything goes wrong the old
; table is put back. Carry set (and said).
; ---------------------------------------------------------------------------
write_plan:
        push    rbx
        push    rsi
        sub     rsp, 40
        say     t_table
        lea     rcx, [NewA]
        lea     rdx, [NewB]
        mov     r8, [Whole]
        call    put_table
        jc      .back
        say     t_ok
        dos     DOS_REMOUNT, [Disk]
        jc      .back
        mov     [Disk], rax
        lea     rbx, [Plan]
        mov     rsi, [PlanN]
.find:
        call    find_partition
        jc      .not_seen
        add     rbx, PL_SIZE
        dec     rsi
        jnz     .find
        clc
        jmp     .out
.not_seen:
        mov     eax, ERR_NO_DISK
.back:
        mov     ecx, eax
        xor     edx, edx
        call    show_error
        lea     rcx, [OldA]
        lea     rdx, [OldB]
        mov     r8, [Whole]
        call    put_table
        jc      .worse
        dos     DOS_REMOUNT, [Disk]
        dos     DOS_EPUTS, addr t_putback
        stc
        jmp     .out
.worse:
        dos     DOS_EPUTS, addr t_worse
        dos     DOS_EPUTS, addr SavePath
        dos     DOS_EPUTS, addr t_eol
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; find_partition: RBX = a partition of the plan. Finds the device that has
; its GUID, and keeps its number in PL.Dev. Carry set if there's none.
find_partition:
        push    rsi
        sub     rsp, 32
        xor     esi, esi
.device:
        dos     DOS_DISKINFO, rsi, addr DiskInfo
        jc      .out
        dos     DOS_PARTINFO, rsi, addr PartRec
        jc      .next
        mov     rax, qword [PartRec + PI.Guid]
        cmp     rax, [rbx + PL.Guid]
        jne     .next
        mov     rax, qword [PartRec + PI.Guid + 8]
        cmp     rax, [rbx + PL.Guid + 8]
        je      .found
.next:
        inc     rsi
        jmp     .device
.found:
        mov     [rbx + PL.Dev], rsi
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rsi
        ret

; ---------------------------------------------------------------------------
; new_guid: RCX = 16 bytes, RDX = PART_SYSTEM or PART_DATA for one of SP-DOS's
; own (DOS_PARTINFO knows them), or 0: all of it at random.
; ---------------------------------------------------------------------------
new_guid:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rcx
        mov     rsi, rdx
        call    random
        mov     [rbx], rax
        call    random
        mov     [rbx + 8], rax
        and     byte [rbx + 8], 0x3F    ; (two bits that say "a usual GUID")
        or      byte [rbx + 8], 0x80
        test    esi, esi
        jz      .random
        mov     dword [rbx], SPDOS_GUID1
        mov     word [rbx + 4], SPDOS_GUID2
        lea     eax, [esi + 0x8000]
        mov     [rbx + 6], ax
        jmp     .out
.random:
        and     byte [rbx + 7], 0x0F    ; (version 4: at random)
        or      byte [rbx + 7], 0x40
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; random: RAX = 64 bits nobody can guess, from the processor's counter and
; the clock (the steps are those of a generator called SplitMix64).
random:
        sub     rsp, 40
        cmp     qword [Seed], 0
        jne     .seeded
        dos     DOS_GETDATE
        shl     rax, 32
        xor     rax, rdx
        mov     [Seed], rax
.seeded:
        rdtsc
        shl     rdx, 32
        or      rax, rdx
        xor     rax, [Seed]
        mov     rdx, 0x9E3779B97F4A7C15
        add     rax, rdx
        mov     [Seed], rax
        mov     rcx, rax
        shr     rcx, 30
        xor     rax, rcx
        mov     rdx, 0xBF58476D1CE4E5B9
        imul    rax, rdx
        mov     rcx, rax
        shr     rcx, 27
        xor     rax, rcx
        mov     rdx, 0x94D049BB133111EB
        imul    rax, rdx
        mov     rcx, rax
        shr     rcx, 31
        xor     rax, rcx
        add     rsp, 40
        ret

; The two types INSTALL uses.
align 8
TypeSystem      dd      0xC12A7328
                dw      0xF81F, 0x11D2
                db      0xBA, 0x4B, 0x00, 0xA0, 0xC9, 0x3E, 0xC9, 0x3B
TypeData        dd      0xEBD0A0A2
                dw      0xB9E5, 0x4433
                db      0x87, 0xC0, 0x68, 0xB6, 0xB7, 0x26, 0x99, 0xC7
w_part          db      'SP-DOS ', 0
w_systempart    db      'system', 0
