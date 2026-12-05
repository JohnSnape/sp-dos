; ===========================================================================
; SP-DOS - programs\install\screens.asm
; What INSTALL shows, and what it asks. Nothing here writes to the drive.
; ===========================================================================

; ---------------------------------------------------------------------------
; ask: RCX = a question. Reads a line into Answer, without spaces at its end.
; Carry set if there was none to read.
; ---------------------------------------------------------------------------
ask:
        sub     rsp, 40
        dos     DOS_PUTS, rcx
        dos     DOS_READLINE, addr Answer, 100
        jc      .out
        lea     rcx, [Answer]
        call    str_len
        lea     rdx, [Answer]
.trim:
        test    rax, rax
        jz      .ok
        cmp     byte [rdx + rax - 1], ' '
        jne     .ok
        dec     rax
        mov     byte [rdx + rax], 0
        jmp     .trim
.ok:
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

; ask_word: RCX = a question, RDX = the word that means yes. Carry set for
; any other answer.
ask_word:
        push    rbx
        sub     rsp, 32
        mov     rbx, rdx
        call    ask
        jc      .out
        lea     rcx, [Answer]
        mov     rdx, rbx
        call    str_compare
        test    eax, eax
        jz      .out                    ; (TEST clears the carry flag)
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; show_drives: list the drives INSTALL can use, with what's on them, and put
; them in Drives. Carry set (and RAX = 2) if there are none.
; ---------------------------------------------------------------------------
show_drives:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        say     t_drives
        mov     qword [DriveN], 0
        xor     ebx, ebx                ; RBX = the device
.device:
        dos     DOS_DISKINFO, rbx, addr DiskInfo
        jc      .listed
        mov     rsi, rbx
        inc     rbx
        mov     rax, qword [DiskInfo + DI.Flags]
        and     eax, DISK_PARTITION + DISK_REMOVABLE + DISK_READ_ONLY + DISK_NO_MEDIA + DISK_INTERNAL
        cmp     eax, DISK_INTERNAL      ; a whole disk inside the PC that can
        jne     .device                 ; be written to
        cmp     qword [DiskInfo + DI.BlockSize], 512
        jne     .device
        dos     DOS_WRITEBLOCK, rsi, 0, addr Check, 0   ; (no blocks: just ask)
        jnc     .usable
        cmp     eax, ERR_ACCESS_DENIED  ; the one SP-DOS started from
        je      .device
.usable:
        mov     rcx, rsi
        call    read_table
        cmp     eax, TABLE_ERROR
        je      .device
        mov     rdi, [DriveN]
        cmp     rdi, DRIVE_MAX
        jae     .listed
        imul    rdi, DR_SIZE
        lea     rcx, [Drives]
        add     rdi, rcx
        mov     [rdi + DR.Dev], rsi
        mov     [rdi + DR.Table], rax
        mov     rax, [DiskBlocks]
        mov     [rdi + DR.Blocks], rax
        lea     rdx, [rdi + DR.Name]
        dos     DOS_DISKNAME, rsi, rdx
        inc     qword [DriveN]
        say     t_drive
        dos     DOS_PUTDEC, [DriveN], 0
        say     t_colon
        mov     rcx, rdi
        call    say_drive
        say     t_eol
        mov     rax, [rdi + DR.Table]
        lea     rcx, [t_isempty]
        cmp     eax, TABLE_NONE
        je      .say
        lea     rcx, [t_ismbr]
        cmp     eax, TABLE_MBR
        je      .say
        lea     rcx, [t_isvolume]
        cmp     eax, TABLE_VOLUME
        je      .say
        lea     rcx, [t_isbad]
        cmp     eax, TABLE_BAD
        je      .say
        lea     rcx, [t_indent]
        call    list_partitions
        lea     rcx, [t_nofree]
        cmp     qword [FreeMB], MB_MIN
        jb      .say
        say     t_freepiece
        dos     DOS_PUTDEC, [FreeMB], 1
        say     t_mb
        lea     rcx, [t_eol]
.say:
        dos     DOS_PUTS, rcx
        jmp     .device
.listed:
        cmp     qword [DriveN], 0
        je      .none
        clc
        jmp     .out
.none:
        say     t_nodrives
        mov     eax, 2
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; say_drive: RCX = a DR record: "476,940 MB, its name".
say_drive:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        mov     rax, [rbx + DR.Blocks]
        shr     rax, 11
        dos     DOS_PUTDEC, rax, 1
        say     t_mb
        cmp     byte [rbx + DR.Name], 0
        je      .out
        say     t_comma
        lea     rcx, [rbx + DR.Name]
        dos     DOS_PUTS, rcx
.out:
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; list_partitions: RCX = what to put before each line. Lists the partitions
; in OldA, and says if Windows or Linux is among them.
; ---------------------------------------------------------------------------
list_partitions:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     r13, rcx
        lea     rsi, [OldA + 1024]
        xor     ebx, ebx
        xor     r12d, r12d              ; R12 = 1 Windows, 2 Linux, seen
.entry:
        call    entry_used
        jz      .next
        lea     rdi, [KindSpdos]        ; what kind is it?
        mov     edx, PART_SYSTEM
        call    spdos_guid
        je      .known
        lea     rdi, [KindSpdata]
        mov     edx, PART_DATA
        call    spdos_guid
        je      .known
        lea     rdi, [Kinds]
        mov     eax, [rsi + GE.Type]
.kind:
        cmp     dword [rdi], 0
        je      .known
        cmp     [rdi], eax
        je      .known
        add     rdi, 12
        jmp     .kind
.known:
        or      r12d, [rdi + 8]
        dos     DOS_PUTS, r13
        mov     rax, [rsi + GE.Last]
        sub     rax, [rsi + GE.First]
        inc     rax
        shr     rax, 11
        call    say_size
        say     t_two
        mov     ecx, [rdi + 4]
        lea     rax, [Kinds]
        add     rcx, rax
        dos     DOS_PUTS, rcx
        say     t_eol
.next:
        add     rsi, GE_SIZE
        inc     rbx
        cmp     rbx, [EntNum]
        jb      .entry
        test    r12d, 1
        jz      .linux
        say     t_haswin
.linux:
        test    r12d, 2
        jz      .out
        say     t_haslinux
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; spdos_guid: RSI = an entry, EDX = PART_SYSTEM or PART_DATA. Zero flag set
; if it's that kind of partition, made by INSTALL.
spdos_guid:
        cmp     dword [rsi + GE.Guid], SPDOS_GUID1
        jne     .out
        cmp     word [rsi + GE.Guid + 4], SPDOS_GUID2
        jne     .out
        add     edx, 0x8000
        cmp     [rsi + GE.Guid + 6], dx
.out:
        ret

; say_size: RAX = a number of MB, lined up on the right, 12 places with " MB".
say_size:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rax
        mov     esi, 9                  ; ESI = spaces before it
        lea     rcx, [NameBuf]
        mov     rdx, rcx
        mov     rcx, rbx
        mov     r8d, 1
        call    num_to_dec
        lea     rcx, [NameBuf]
        call    str_len
        sub     esi, eax
.pad:
        test    esi, esi
        jle     .number
        dos     DOS_PUTC, ' '
        dec     esi
        jmp     .pad
.number:
        say     NameBuf, t_mb
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; Kinds of partition: the start of the type's GUID, the name, and what it
; says about the drive (1 Windows, 2 Linux).
align 4
Kinds           dd      0xC12A7328, k_system - Kinds, 0
                dd      0xE3C9E316, k_reserved - Kinds, 1
                dd      0xEBD0A0A2, k_windows - Kinds, 0
                dd      0xDE94BBA4, k_recovery - Kinds, 1
                dd      0x0FC63DAF, k_linux - Kinds, 2
                dd      0x4F68BCE3, k_linux - Kinds, 2
                dd      0xE6D6D379, k_linux - Kinds, 2
                dd      0x0657FD6D, k_swap - Kinds, 2
                dd      0x48465300, k_mac - Kinds, 0
                dd      0x7C3457EF, k_mac - Kinds, 0
                dd      0, k_other - Kinds, 0
KindSpdos       dd      0, k_spdos - Kinds, 0
KindSpdata      dd      0, k_spdata - Kinds, 0

; ---------------------------------------------------------------------------
; choose_drive: ask for one of the drives. Sets Drive. Carry set to stop.
; ---------------------------------------------------------------------------
choose_drive:
        sub     rsp, 40
.again:
        lea     rcx, [t_which]
        call    ask
        jc      .out
        cmp     byte [Answer], 0
        je      .stop
        lea     rcx, [Answer]
        call    str_to_num
        jc      .no
        cmp     byte [rdx], 0
        jne     .no
        test    rax, rax
        jz      .no
        cmp     rax, [DriveN]
        ja      .no
        dec     rax
        imul    rax, DR_SIZE
        lea     rcx, [Drives]
        add     rax, rcx
        cmp     qword [rax + DR.Table], TABLE_BAD
        je      .bad
        mov     [Drive], rax
        clc
        jmp     .out
.bad:
        say     t_isbad
        jmp     .again
.no:
        say     t_nosuch
        jmp     .again
.stop:
        stc
.out:
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; choose_room: the free space, or the whole drive? Sets Whole, and makes the
; new table without the new partitions yet, in NewA. Carry set to stop.
; ---------------------------------------------------------------------------
choose_room:
        push    rbx
        sub     rsp, 32
        mov     rbx, [Drive]
        mov     qword [Whole], 0
        mov     rcx, [rbx + DR.Dev]
        call    read_table
        cmp     rax, [rbx + DR.Table]   ; (the same as a moment ago?)
        jne     .changed
        lea     rcx, [t_emptyone]
        cmp     eax, TABLE_NONE
        je      .all
        lea     rcx, [t_onlywhole]
        cmp     eax, TABLE_GPT
        jne     .ask_whole
        lea     rcx, [t_noroom]
        cmp     qword [FreeMB], MB_MIN
        jb      .ask_whole
        say     t_hasroom
        dos     DOS_PUTDEC, [FreeMB], 1
        lea     rcx, [t_hasroom2]
        call    ask
        jc      .out
        cmp     word [Answer], '1'
        je      .free
        cmp     word [Answer], '2'
        je      .whole
        jmp     .stop
.ask_whole:
        dos     DOS_PUTS, rcx
        lea     rcx, [t_wholeask]
        call    ask
        jc      .out
        cmp     word [Answer], '2'
        jne     .stop
        jmp     .whole
.all:
        dos     DOS_PUTS, rcx
.whole:
        mov     qword [Whole], 1
        call    new_table
        jmp     .out
.free:
        call    same_table
        call    free_entries
        test    rax, rax
        jnz     .ok
        say     t_noslots
        jmp     .stop
.changed:
        say     t_changed
.stop:
        stc
        jmp     .out
.ok:
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; choose_sizes: how big each partition is. Fills in Plan. Carry set to stop.
; ---------------------------------------------------------------------------
choose_sizes:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rax, [FreeMB]
        mov     [LeftMB], rax
        mov     rax, [FreeStart]
        mov     [NextStart], rax
        mov     qword [PlanN], 0
        say     t_why

        ; SP-DOS's own.
        mov     rsi, [LeftMB]           ; RSI = the most
        mov     eax, MB_MAX
        cmp     rsi, rax
        cmova   rsi, rax
        mov     edi, 500                ; RDI = what Enter means
        cmp     rdi, rsi
        cmova   rdi, rsi
.system:
        say     t_syssize
        call    ask_size
        jc      .out
        mov     rbx, rax
        mov     rax, [SourceBytes]      ; do SP-DOS's files fit, and some more?
        shr     rax, 20
        add     rax, 16
        cmp     rbx, rax
        jae     .fits
        mov     rbx, rax
        say     t_nofit
        dos     DOS_PUTDEC, rbx, 1
        say     t_mb, t_dot
        cmp     rbx, rsi
        jbe     .system
        stc
        jmp     .out
.fits:
        lea     rcx, [n_spdos]
        mov     edx, PART_SYSTEM
        call    add_plan

        ; How many for data? As many as there's room for, and entries.
        call    free_entries
        lea     rsi, [rax - 1]
        mov     eax, 9
        cmp     rsi, rax
        cmova   rsi, rax
        mov     rax, [LeftMB]
        xor     edx, edx
        mov     ecx, MB_MIN
        div     rcx
        cmp     rsi, rax
        cmova   rsi, rax
        xor     r12d, r12d              ; R12 = how many
        test    rsi, rsi
        jnz     .how_many
        say     t_nomore
        jmp     .counted
.how_many:
        lea     rcx, [t_howmany]
        call    ask
        jc      .out
        mov     r12d, 1
        cmp     byte [Answer], 0
        je      .counted
        lea     rcx, [Answer]
        call    str_to_num
        jc      .bad_count
        cmp     byte [rdx], 0
        jne     .bad_count
        cmp     rax, 9
        ja      .bad_count
        mov     r12, rax
        cmp     r12, rsi
        jbe     .counted
        say     t_nomore
        jmp     .how_many
.bad_count:
        say     t_badcount
        jmp     .how_many
.counted:
        mov     [DataN], r12
        test    r12, r12
        jnz     .data
        say     t_nodata
.data:
        test    r12, r12
        jz      .done
        lea     rcx, [n_data]
        call    free_name               ; (the question has the name in it)
        lea     rax, [r12 - 1]          ; each one after it needs 100 MB
        imul    rax, MB_MIN
        mov     rsi, [LeftMB]
        sub     rsi, rax
        mov     eax, MB_MAX
        cmp     rsi, rax
        cmova   rsi, rax
        mov     rax, [LeftMB]           ; Enter: an equal share of what's left
        xor     edx, edx
        div     r12
        mov     rdi, rax
        cmp     rdi, rsi
        cmova   rdi, rsi
        say     t_datasize, NameBuf, t_datasize2
        call    ask_size
        jc      .out
        mov     rbx, rax
        lea     rcx, [n_data]
        mov     edx, PART_DATA
        call    add_plan
        dec     r12
        jmp     .data
.done:
        call    fill_table
        clc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ask_size: RSI = the most MB, RDI = what Enter means. The question's start
; has been printed. Returns RAX = MB. Carry set if there's no answer to read.
ask_size:
        sub     rsp, 40
        dos     DOS_PUTDEC, rsi, 1
        say     t_mb, t_enter500
        dos     DOS_PUTDEC, rdi, 1
        say     t_mb
.again:
        lea     rcx, [t_prompt]
        call    ask
        jc      .out
        mov     rax, rdi
        cmp     byte [Answer], 0
        je      .ok
        lea     rcx, [Answer]
        call    read_size
        jc      .bad
        cmp     rax, MB_MAX + 1         ; 2 TB means as near to it as there is
        jne     .size
        dec     rax
.size:
        cmp     rax, MB_MIN
        jb      .bad
        cmp     rax, rsi
        jbe     .ok
.bad:
        say     t_badsize
        dos     DOS_PUTDEC, rsi, 1
        say     t_mb
        jmp     .again
.ok:
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

; read_size: RCX = "500", "500 MB", "20G", "1 TB"... Returns RAX = MB. Carry
; set if it isn't one.
read_size:
        sub     rsp, 40
        call    str_to_num
        jc      .out
        mov     ecx, 0xFFFFFF           ; (far more than there is)
        cmp     rax, rcx
        ja      .bad
        mov     [rsp + 32], rax
.space:
        cmp     byte [rdx], ' '
        jne     .unit
        inc     rdx
        jmp     .space
.unit:
        mov     cl, [rdx]
        test    cl, cl
        jz      .mb
        inc     rdx
        call    char_upper
        mov     r8b, al
        mov     cl, [rdx]               ; a B after it, or nothing
        test    cl, cl
        jz      .which
        call    char_upper
        cmp     al, 'B'
        jne     .bad
        cmp     byte [rdx + 1], 0
        jne     .bad
.which:
        mov     rax, [rsp + 32]
        cmp     r8b, 'M'
        je      .ok
        shl     rax, 10
        cmp     r8b, 'G'
        je      .ok
        shl     rax, 10
        cmp     r8b, 'T'
        je      .ok
.bad:
        stc
        jmp     .out
.mb:
        mov     rax, [rsp + 32]
.ok:
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; add_plan: RBX = MB, RCX = the name (n_spdos or n_data), EDX = the kind: one
; more partition, right after the last.
; ---------------------------------------------------------------------------
add_plan:
        push    rsi
        push    rdi
        sub     rsp, 40
        mov     rdi, rdx
        call    free_name
        mov     rsi, [PlanN]
        imul    rsi, PL_SIZE
        lea     rax, [Plan]
        add     rsi, rax
        mov     [rsi + PL.Kind], rdi
        lea     rcx, [rsi + PL.Name]
        lea     rdx, [NameBuf]
        call    str_copy
        mov     rax, [NextStart]
        mov     [rsi + PL.Start], rax
        mov     rax, rbx
        shl     rax, 11
        mov     [rsi + PL.Blocks], rax
        add     [NextStart], rax
        sub     [LeftMB], rbx
        inc     qword [PlanN]
        add     rsp, 40
        pop     rdi
        pop     rsi
        ret

; free_name: RCX = n_spdos or n_data. NameBuf = SPDOS, SPDOS2, SPDOS3... or
; DATA1, DATA2...: the first that no volume has, and no partition of the plan.
; (Volumes on a drive that's going to be erased don't count.)
free_name:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
        mov     ebx, 1
.try:
        lea     rcx, [NameBuf]
        mov     rdx, rsi
        call    str_copy
        cmp     byte [rsi], 'D'
        je      .number
        cmp     ebx, 1
        je      .look
.number:
        lea     rcx, [NameBuf]
        call    str_len
        lea     rdx, [NameBuf]
        add     rdx, rax
        mov     rcx, rbx
        xor     r8d, r8d
        call    num_to_dec
.look:
        call    name_taken
        jnc     .out
        inc     ebx
        cmp     ebx, 999
        jb      .try
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; name_taken: carry set if NameBuf is in use.
name_taken:
        push    rbx
        push    rsi
        sub     rsp, 40
        lea     rsi, [Plan]
        mov     rbx, [PlanN]
.planned:
        test    rbx, rbx
        jz      .device
        lea     rcx, [rsi + PL.Name]
        lea     rdx, [NameBuf]
        call    str_compare
        test    eax, eax
        jz      .yes
        add     rsi, PL_SIZE
        dec     rbx
        jmp     .planned
.device:                                ; (RBX is 0)
        dos     DOS_DISKINFO, rbx, addr DiskInfo
        jc      .no
        cmp     qword [Whole], 0
        je      .counts
        mov     rax, qword [DiskInfo + DI.Parent]
        cmp     rax, [Disk]
        je      .next
        cmp     rbx, [Disk]
        je      .next
.counts:
        lea     rcx, [DiskInfo + DI.Name]
        lea     rdx, [NameBuf]
        call    str_compare
        test    eax, eax
        jz      .yes
.next:
        inc     rbx
        jmp     .device
.yes:
        stc
        jmp     .out
.no:
        clc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

n_spdos         db      'SPDOS', 0
n_data          db      'DATA', 0

; ---------------------------------------------------------------------------
; show_plan: the drive as it will be.
; ---------------------------------------------------------------------------
show_plan:
        push    rbx
        push    rsi
        sub     rsp, 40
        say     t_plan
        mov     rax, [Drive]
        lea     rcx, [Drives]
        sub     rax, rcx
        xor     edx, edx
        mov     ecx, DR_SIZE
        div     rcx
        inc     rax
        dos     DOS_PUTDEC, rax, 0
        say     t_open
        mov     rcx, [Drive]
        call    say_drive
        say     t_close
        cmp     qword [Whole], 0
        jne     .new
        lea     rcx, [t_stays]
        call    list_partitions
.new:
        lea     rbx, [Plan]
        mov     rsi, [PlanN]
.partition:
        say     t_new
        mov     rax, [rbx + PL.Blocks]
        shr     rax, 11
        call    say_size
        say     t_two
        dos     DOS_PUTC, '/'
        lea     rcx, [rbx + PL.Name]
        dos     DOS_PUTS, rcx
        say     t_comma
        lea     rcx, [t_forsystem]
        cmp     qword [rbx + PL.Kind], PART_SYSTEM
        je      .what
        lea     rcx, [t_fordata]
.what:
        dos     DOS_PUTS, rcx
        say     t_eol
        add     rbx, PL_SIZE
        dec     rsi
        jnz     .partition
        mov     rax, [Drive]            ; (an empty drive has nothing to erase)
        cmp     qword [rax + DR.Table], TABLE_NONE
        je      .out
        lea     rcx, [t_willstay]
        cmp     qword [Whole], 0
        je      .say
        lea     rcx, [t_willerase]
.say:
        dos     DOS_PUTS, rcx
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; last_question: the second one. For a whole drive it asks for the drive's
; size too, so that nobody types it by habit. Carry set to stop.
; ---------------------------------------------------------------------------
last_question:
        sub     rsp, 40
        say     t_last
        cmp     qword [Whole], 0
        jne     .erase
        lea     rcx, [t_lastadd]
        lea     rdx, [w_install]
        call    ask_word
        jmp     .out
.erase:
        lea     rcx, [NameBuf]
        lea     rdx, [w_erase]
        call    str_copy
        lea     rdx, [NameBuf + 6]      ; (after "ERASE ")
        mov     rcx, [DiskBlocks]
        shr     rcx, 11
        xor     r8d, r8d
        call    num_to_dec
        say     t_lasterase, NameBuf
        lea     rcx, [t_lasterase2]
        lea     rdx, [NameBuf]
        call    ask_word
.out:
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; find_system: is there a partition with SP-DOS on it that isn't the one it's
; running from? SysName = its volume. Carry set if not.
; ---------------------------------------------------------------------------
find_system:
        push    rbx
        sub     rsp, 32
        xor     ebx, ebx
.volume:
        dos     DOS_VOLUME, rbx
        jc      .out
        inc     rbx
        and     edx, VOL_SYSTEM + VOL_BOOT
        cmp     edx, VOL_SYSTEM
        jne     .volume
        lea     rcx, [SysName]
        mov     rdx, rax
        call    str_copy
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; offer_update: put this SP-DOS there? Returns EAX = 1 yes (asked twice), 0
; no, go on to the drives. Carry set to stop.
offer_update:
        sub     rsp, 40
        say     t_hassystem, SysName
        lea     rcx, [t_hassystem2]
        lea     rdx, [w_update]
        call    ask_word
        jc      .no
        say     t_sure, SysName
        lea     rcx, [t_sure2]
        lea     rdx, [w_yes]
        call    ask_word
        jc      .out
        mov     eax, 1
        clc
        jmp     .out
.no:
        xor     eax, eax
.out:
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; boot_list: SP-DOS on the PC's own list of things to start.
; ---------------------------------------------------------------------------
boot_list:
        push    rbx
        push    rsi
        sub     rsp, 40
        lea     rcx, [t_order]
        lea     rdx, [w_first]
        xor     esi, esi
        call    ask_word
        jc      .add
        inc     esi
.add:
        lea     rbx, [Plan]
        call    find_partition
        jc      .not
        dos     DOS_BOOTADD, [rbx + PL.Dev], rsi
        jc      .not
        lea     rcx, [t_inlist]
        test    esi, esi
        jz      .say
        lea     rcx, [t_infirst]
        jmp     .say
.not:
        lea     rcx, [t_notinlist]
.say:
        dos     DOS_PUTS, rcx
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

show_end:
        sub     rsp, 40
        say     t_end
        add     rsp, 40
        ret
