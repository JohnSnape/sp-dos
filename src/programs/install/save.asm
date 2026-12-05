; ===========================================================================
; SP-DOS - programs\install\save.asm
; The old partition table: saving it in a file, and putting it back.
; ===========================================================================

; ---------------------------------------------------------------------------
; save_table: the table the drive has now, in a file on the disk SP-DOS
; started from. Carry set (and said) if that doesn't work.
; ---------------------------------------------------------------------------
save_table:
        push    rbx
        push    rdi
        sub     rsp, 40
        xor     ecx, ecx                ; is the drive still as it was read?
        mov     edx, A_BLOCKS
        lea     r8, [Check]
        call    disk_rd
        jc      .changed
        lea     rdx, [OldA]
        lea     rcx, [Check]
        mov     ebx, A_BLOCKS * 512
.same:
        mov     rax, [rcx]
        cmp     rax, [rdx]
        jne     .changed
        add     rcx, 8
        add     rdx, 8
        sub     ebx, 8
        jnz     .same

        lea     rdi, [SaveHead]
        mov     ecx, 512
        xor     eax, eax
        rep     stosb
        mov     rax, SAVE_MAGIC
        mov     qword [SaveHead + SV.Magic], rax
        mov     rax, [DiskBlocks]
        mov     qword [SaveHead + SV.Blocks], rax
        mov     rax, [BStart]
        mov     qword [SaveHead + SV.BStart], rax
        mov     rax, qword [NewA + 512 + GH.Guid]
        mov     qword [SaveHead + SV.Guid], rax
        mov     rax, qword [NewA + 512 + GH.Guid + 8]
        mov     qword [SaveHead + SV.Guid + 8], rax
        mov     eax, dword [NewA + 512 + GH.EntriesCrc]
        mov     dword [SaveHead + SV.Crc], eax
        lea     rcx, [SaveHead + SV.Name]
        mov     rdx, [Drive]
        add     rdx, DR.Name
        call    str_copy

        mov     ebx, 1                  ; a name that isn't there yet
.name:
        lea     rcx, [SavePath]
        lea     rdx, [n_save]
        call    str_copy
        lea     rdx, [SavePath + SAVE_NAME]
        mov     rcx, rbx
        xor     r8d, r8d
        call    num_to_dec
        dos     DOS_FILEINFO, addr SavePath, addr Check
        jc      .new
        inc     ebx
        cmp     ebx, 999
        jb      .name
        jmp     .cant
.new:
        dos     DOS_CREATE, addr SavePath
        jc      .cant
        mov     rdi, rax
        dos     DOS_WRITE, rdi, addr SaveHead, SAVE_SIZE
        jc      .close
        cmp     rax, SAVE_SIZE
        je      .close
        stc
.close:
        setc    bl
        dos     DOS_CLOSE, rdi
        jc      .cant
        test    bl, bl
        jnz     .cant
        dos     DOS_FLUSH
        say     t_saved, SavePath, t_dot
        clc
        jmp     .out
.changed:
        dos     DOS_EPUTS, addr t_changed
        stc
        jmp     .out
.cant:
        dos     DOS_EPUTS, addr t_cantsave
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rdi
        pop     rbx
        ret
n_save          db      '*/OLDTABLE.'
SAVE_NAME       = $ - n_save
                db      0

; ---------------------------------------------------------------------------
; undo: INSTALL -UNDO Arg. Puts back a table that save_table saved, if the
; drive still has the one INSTALL wrote. Returns RAX = the exit code.
; ---------------------------------------------------------------------------
undo:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        dos     DOS_OPEN, addr Arg, OPEN_READ
        jc      .file_error
        mov     rdi, rax
        dos     DOS_READ, rdi, addr SaveHead, SAVE_SIZE + 1
        mov     rsi, rax
        setc    bl
        dos     DOS_CLOSE, rdi
        test    bl, bl
        jnz     .not_one
        cmp     rsi, SAVE_SIZE
        jne     .not_one
        mov     rax, SAVE_MAGIC
        cmp     qword [SaveHead + SV.Magic], rax
        jne     .not_one
        dos     DOS_CONNECT             ; (the firmware may not have found all)
        xor     ebx, ebx                ; which drive is it?
.device:
        dos     DOS_DISKINFO, rbx, addr DiskInfo
        jc      .no_disk
        mov     [Disk], rbx
        inc     rbx
        test    qword [DiskInfo + DI.Flags], DISK_PARTITION
        jnz     .device
        mov     rax, qword [DiskInfo + DI.Blocks]
        cmp     rax, qword [SaveHead + SV.Blocks]
        jne     .device
        mov     ecx, 1
        mov     edx, 1
        lea     r8, [Check]
        call    disk_rd
        jc      .device
        mov     rax, qword [Check + GH.Guid]
        cmp     rax, qword [SaveHead + SV.Guid]
        jne     .device
        mov     rax, qword [Check + GH.Guid + 8]
        cmp     rax, qword [SaveHead + SV.Guid + 8]
        jne     .device
        mov     eax, dword [Check + GH.EntriesCrc]
        cmp     eax, dword [SaveHead + SV.Crc]
        jne     .device
        dos     DOS_WRITEBLOCK, [Disk], 0, addr Check, 0
        jnc     .ask
        cmp     eax, ERR_ACCESS_DENIED
        jne     .ask
        dos     DOS_EPUTS, addr t_stick
        jmp     .failed
.ask:
        say     t_undo1
        mov     rax, qword [SaveHead + SV.Blocks]
        shr     rax, 11
        dos     DOS_PUTDEC, rax, 1
        say     t_mb
        cmp     byte [SaveHead + SV.Name], 0
        je      .what
        say     t_comma, SaveHead + SV.Name
.what:
        say     t_undo2
        lea     rcx, [t_undofirst]
        lea     rdx, [w_yes]
        call    ask_word
        jc      .stopped
        lea     rcx, [t_undolast]
        lea     rdx, [w_undoit]
        call    ask_word
        jc      .stopped
        call    guard_off
        mov     rax, qword [SaveHead + SV.BStart]
        mov     [BStart], rax
        lea     rcx, [OldA]
        lea     rdx, [OldB]
        mov     r8d, 1
        call    put_table
        jc      .wrong
        dos     DOS_REMOUNT, [Disk]
        call    guard_back
        say     t_undone
        xor     eax, eax
        jmp     .out
.wrong:
        mov     rbx, rax
        call    guard_back
        mov     rcx, rbx
        xor     edx, edx
        call    show_error
        jmp     .failed
.file_error:
        mov     rcx, rax
        lea     rdx, [Arg]
        call    show_error
        jmp     .failed
.not_one:
        dos     DOS_EPUTS, addr t_notsaved
        jmp     .failed
.no_disk:
        dos     DOS_EPUTS, addr t_nodisk
.failed:
        mov     eax, 2
        jmp     .out
.stopped:
        say     t_unchanged
        mov     eax, 1
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
