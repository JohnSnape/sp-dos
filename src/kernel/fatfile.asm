; ===========================================================================
; SP-DOS - kernel\fatfile.asm
;
; Chapter 23: our own FAT driver, part 2: open files and folders.
;
; The rest of SP-DOS reaches files through the firmware's "file protocol":
; a table of routines (Open, Close, Read, Write, GetInfo...) at the start
; of each open file, called through fw_open, fw_read and the rest. So the
; simplest way to put our own driver underneath is to hand out objects
; that start with the same table, filled with OUR routines. A volume's
; top folder becomes one of ours instead of the firmware's (vol_scan), and
; everything opened from it is ours too. Nothing above the firmware layer
; needs to change, and every test written so far now tests this driver.
;
; Each routine follows the firmware's rules: the Microsoft x64 calling
; convention, and an EFI status in RAX (0 = success).
;
;   fat_mount       a volume's top folder, as one of our objects
;   fat_open, fat_close, fat_delete, fat_read, fat_write,
;   fat_get_position, fat_set_position, fat_get_info, fat_set_info,
;   fat_flush       the file protocol's routines
; ===========================================================================

OF_MAX          = 64                    ; files and folders open at once

; One open file or folder. It starts with the file protocol's table.
OF.Revision     = 0
OF.Table        = 8                     ; Open ... Flush: 10 routines
OF.InUse        = 88
OF.Vol          = 96                    ; its volume (FV)
OF.IsDir        = 104
OF.First        = 112                   ; its first cluster (0: none yet)
OF.Size         = 120                   ; (files) its length
OF.Pos          = 128                   ; files: byte position; folders: entry
OF.Attr         = 136
OF.DirCl        = 144                   ; the folder its entry is in (-1: the top)
OF.Entry        = 152                   ; its 8.3 entry's number there
OF.LfnFirst     = 160                   ; its first entry (long name)
OF.Writable     = 168
OF.Dirty        = 176                   ; its entry needs writing back
OF.CurCl        = 184                   ; a cluster of its chain we know:
OF.CurIdx       = 192                   ; the CurIdx-th
OF.CDate        = 200                   ; (16-bit FAT dates and times)
OF.CTime        = 202
OF.ADate        = 204
OF.MDate        = 206
OF.MTime        = 208
OF.Written      = 210                   ; (byte) written to: a new modified time
OF.Name         = 216                   ; its name, 16-bit (256 characters)
OF_SIZE         = 216 + 512

EFI_INVALID_PARAMETER   = 0x8000000000000002
EFI_UNSUPPORTED         = 0x8000000000000003
EFI_DEVICE_ERROR        = 0x8000000000000007

section '.text' code executable readable

; ---------------------------------------------------------------------------
; efi_error: EAX = an SP-DOS error code. Returns RAX = the EFI status for
; it (fw_status turns it back again).
; ---------------------------------------------------------------------------
efi_error:
        mov     rcx, EFI_NOT_FOUND
        cmp     eax, ERR_NOT_FOUND
        je      .is
        mov     rcx, EFI_WRITE_PROTECTED
        cmp     eax, ERR_WRITE_PROTECTED
        je      .is
        mov     rcx, EFI_SPDOS_GUARDED
        cmp     eax, ERR_GUARDED
        je      .is
        mov     rcx, EFI_VOLUME_FULL
        cmp     eax, ERR_DISK_FULL
        je      .is
        mov     rcx, EFI_ACCESS_DENIED
        cmp     eax, ERR_ACCESS_DENIED
        je      .is
        cmp     eax, ERR_EXISTS
        je      .is
        mov     rcx, EFI_INVALID_PARAMETER
        cmp     eax, ERR_BAD_NAME
        je      .is
        mov     rcx, EFI_DEVICE_ERROR
.is:
        mov     rax, rcx
        ret

; ---------------------------------------------------------------------------
; of_new: Returns RAX = a free object, its table filled in and the rest
; cleared; carry set if all OF_MAX are in use.
; ---------------------------------------------------------------------------
of_new:
        push    rdi
        lea     rdi, [OpenFiles]
        xor     ecx, ecx
.next:
        cmp     ecx, OF_MAX
        jae     .none
        cmp     qword [rdi + OF.InUse], 0
        je      .found
        add     rdi, OF_SIZE
        inc     ecx
        jmp     .next
.found:
        mov     rdx, rdi
        mov     ecx, OF_SIZE
        xor     eax, eax
        rep     stosb
        mov     rdi, rdx
        lea     rax, [FileTable]        ; the table: our routines
        xor     ecx, ecx
.copy:
        mov     r8, [rax + rcx * 8]
        mov     [rdi + rcx * 8], r8
        inc     ecx
        cmp     ecx, 11
        jb      .copy
        mov     qword [rdi + OF.InUse], 1
        mov     rax, rdi
        clc
        pop     rdi
        ret
.none:
        stc
        pop     rdi
        ret

; root_cluster: RCX = an FV. Returns RAX = how its top folder is named for
; dir_slot: 0 (FAT12/16) or the root's cluster (FAT32).
root_cluster:
        xor     eax, eax
        cmp     qword [rcx + FV.Type], 32
        jne     .out
        mov     rax, [rcx + FV.RootClus]
.out:
        ret

; ---------------------------------------------------------------------------
; of_from_entry: RCX = a new object, RDX = its folder, R8 = its 8.3
; entry's number. Fill it in from DirEnt, LongName and LfnFirst.
; ---------------------------------------------------------------------------
of_from_entry:
        mov     [rcx + OF.DirCl], rdx
        mov     [rcx + OF.Entry], r8
        mov     rax, [LfnFirst]
        mov     [rcx + OF.LfnFirst], rax
        movzx   eax, word [DirEnt + DE.ClusHi]
        shl     eax, 16
        mov     ax, word [DirEnt + DE.ClusLo]
        mov     [rcx + OF.First], rax
        mov     eax, dword [DirEnt + DE.Size]
        mov     [rcx + OF.Size], rax
        movzx   eax, byte [DirEnt + DE.Attr]
        mov     [rcx + OF.Attr], rax
        and     eax, FILE_DIRECTORY
        setnz   al
        movzx   eax, al
        mov     [rcx + OF.IsDir], rax
        test    eax, eax
        jz      .dates
        mov     qword [rcx + OF.Size], 0
.dates:
        mov     ax, word [DirEnt + DE.CDate]
        mov     [rcx + OF.CDate], ax
        mov     ax, word [DirEnt + DE.CTime]
        mov     [rcx + OF.CTime], ax
        mov     ax, word [DirEnt + DE.ADate]
        mov     [rcx + OF.ADate], ax
        mov     ax, word [DirEnt + DE.MDate]
        mov     [rcx + OF.MDate], ax
        mov     ax, word [DirEnt + DE.MTime]
        mov     [rcx + OF.MTime], ax
        lea     rdx, [LongName]         ; the name
        xor     eax, eax
.name:
        mov     r8w, [rdx + rax * 2]
        mov     [rcx + OF.Name + rax * 2], r8w
        test    r8w, r8w
        jz      .named
        inc     eax
        cmp     eax, 255
        jb      .name
        mov     word [rcx + OF.Name + rax * 2], 0
.named:
        ret

; @book-begin mountroot
; ---------------------------------------------------------------------------
; fat_mount: RCX = a volume's firmware handle. Returns RAX = its top
; folder, as one of our objects; carry set if our driver can't handle it
; (then the firmware's is used, as before).
; ---------------------------------------------------------------------------
fat_mount:
        push    rbx
        sub     rsp, 32
        call    fat_mount_volume
        jc      .out
        mov     rbx, rax                ; RBX = the FV
        call    of_new
        jc      .out
        mov     [rax + OF.Vol], rbx
        mov     qword [rax + OF.IsDir], 1
        mov     qword [rax + OF.Attr], FILE_DIRECTORY
        mov     qword [rax + OF.DirCl], -1      ; (it isn't in any folder)
        mov     rdx, rax
        mov     rcx, rbx
        call    root_cluster
        mov     [rdx + OF.First], rax
        mov     rax, rdx
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; fat_close: (This). Write its entry back if it changed, and free it.
; ---------------------------------------------------------------------------
fat_close:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        cmp     qword [rbx + OF.Dirty], 0
        je      .free
        mov     rcx, rbx
        call    write_back
.free:
        mov     qword [rbx + OF.InUse], 0
        xor     eax, eax
        add     rsp, 32
        pop     rbx
        ret

; fat_flush: (This). Changes go straight to the disk already; just make
; sure the entry is up to date, and ask the disk to finish its writes.
fat_flush:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        cmp     qword [rbx + OF.Dirty], 0
        je      .disk
        mov     rcx, rbx
        call    write_back
.disk:
        mov     rax, [rbx + OF.Vol]
        mov     rcx, [rax + FV.Io]
        call    fw_flush_blocks
        xor     eax, eax
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; write_back: RCX = an object. Write its first cluster, size, attributes
; and (if it was written to) a new modified date into its 8.3 entry.
; ---------------------------------------------------------------------------
write_back:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        mov     qword [rbx + OF.Dirty], 0
        cmp     qword [rbx + OF.DirCl], -1
        je      .out                    ; (the top folder has no entry)
        cmp     byte [rbx + OF.Written], 0
        je      .entry
        call    fat_now
        mov     [rbx + OF.MTime], ax
        shr     eax, 16
        mov     [rbx + OF.MDate], ax
        mov     [rbx + OF.ADate], ax
        mov     byte [rbx + OF.Written], 0
.entry:
        mov     rcx, [rbx + OF.Vol]
        mov     rdx, [rbx + OF.DirCl]
        mov     r8, [rbx + OF.Entry]
        call    dir_slot
        jc      .out
        mov     r9, [rbx + OF.First]
        mov     [rax + DE.ClusLo], r9w
        shr     r9, 16
        mov     [rax + DE.ClusHi], r9w
        mov     r9, [rbx + OF.Size]
        mov     [rax + DE.Size], r9d
        mov     r9, [rbx + OF.Attr]
        mov     [rax + DE.Attr], r9b
        mov     r9w, [rbx + OF.MDate]
        mov     [rax + DE.MDate], r9w
        mov     r9w, [rbx + OF.MTime]
        mov     [rax + DE.MTime], r9w
        mov     r9w, [rbx + OF.ADate]
        mov     [rax + DE.ADate], r9w
        mov     rcx, [rbx + OF.Vol]
        call    sec_write
.out:
        add     rsp, 32
        pop     rbx
        ret

; @book-begin open
; ---------------------------------------------------------------------------
; fat_open: (This, &New, Name, Mode, Attributes). Open the file or folder
; Name (16-bit, \ between names; starting with \ means from the top
; folder, otherwise from the folder This), or create it if Mode includes
; FILE_MODE_CREATE (a folder, if Attributes has FILE_DIRECTORY).
; ---------------------------------------------------------------------------
fat_open:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 48
        mov     r12, rcx                ; R12 = This
        mov     r13, rdx                ; R13 = where the new object goes
        mov     r14, r8                 ; R14 = the name
        mov     r15, r9                 ; R15 = the mode
        mov     rax, [rsp + 48 + 56 + 40]       ; (the 5th argument)
        mov     [OpenAttr], rax
        mov     rsi, [r12 + OF.Vol]     ; RSI = the volume
        mov     rdi, [r12 + OF.First]   ; RDI = the folder we're in
        mov     qword [OpenHave], 0     ; nothing found yet: This itself
        cmp     word [r14], '\'
        jne     .relative
        mov     rcx, rsi                ; from the top folder
        call    root_cluster
        mov     rdi, rax
        mov     qword [OpenHave], -1    ; (the top folder)
        jmp     .skip_slash
.relative:
        cmp     qword [r12 + OF.IsDir], 0
        jne     .walk
        mov     rax, EFI_NOT_FOUND      ; (only folders have names under them)
        jmp     .out
.skip_slash:
        cmp     word [r14], '\'
        jne     .walk
        add     r14, 2
        jmp     .skip_slash

        ; One name at a time, until the end of the path.
.walk:
        cmp     word [r14], 0
        je      .whole_path             ; no more names
        lea     rbx, [Comp]             ; copy the next name into Comp
        xor     ecx, ecx
.comp:
        mov     ax, [r14]
        test    ax, ax
        jz      .comp_end
        cmp     ax, '\'
        je      .comp_end
        cmp     ecx, 255
        jae     .bad_name
        mov     [rbx + rcx * 2], ax
        inc     ecx
        add     r14, 2
        jmp     .comp
.comp_end:
        mov     word [rbx + rcx * 2], 0
.slashes:
        cmp     word [r14], '\'         ; (and any \ after it)
        jne     .looked
        add     r14, 2
        jmp     .slashes
.looked:
        cmp     dword [rbx], '.'        ; "." is where we are
        je      .walk
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, rbx
        call    dir_find
        jc      .not_there
        mov     [OpenIndex], rax        ; found: remember where
        mov     [OpenDir], rdi
        mov     qword [OpenHave], 1
        cmp     word [r14], 0
        je      .found_last
        test    byte [DirEnt + DE.Attr], FILE_DIRECTORY
        jz      .not_found              ; (a file in the middle of a path)
        movzx   eax, word [DirEnt + DE.ClusHi]
        shl     eax, 16
        mov     ax, word [DirEnt + DE.ClusLo]
        mov     rdi, rax                ; into that folder
        test    rdi, rdi
        jnz     .walk
        mov     rcx, rsi                ; (cluster 0: the top folder)
        call    root_cluster
        mov     rdi, rax
        jmp     .walk
.found_last:
        call    of_new
        jc      .no_room
        mov     rbx, rax
        mov     rcx, rbx
        mov     rdx, [OpenDir]
        mov     r8, [OpenIndex]
        call    of_from_entry
        jmp     .opened

        ; The path ended without a new name: the last folder found (if it
        ; ended in \ or .), the top, or This itself.
.whole_path:
        cmp     qword [OpenHave], 0
        jg      .found_last
        call    of_new
        jc      .no_room
        mov     rbx, rax
        cmp     qword [OpenHave], -1
        je      .top
        lea     rdx, [r12 + OF.InUse]   ; a copy of This
        lea     r8, [rbx + OF.InUse]
        mov     ecx, OF_SIZE - OF.InUse
.dup:
        mov     al, [rdx]
        mov     [r8], al
        inc     rdx
        inc     r8
        dec     ecx
        jnz     .dup
        mov     qword [rbx + OF.Pos], 0
        jmp     .opened
.top:
        mov     qword [rbx + OF.IsDir], 1
        mov     qword [rbx + OF.Attr], FILE_DIRECTORY
        mov     qword [rbx + OF.DirCl], -1
        mov     [rbx + OF.First], rdi
        jmp     .opened

.not_there:
        cmp     word [r14], 0           ; only the last name can be created
        jne     .not_found
        bt      r15, 63                 ; FILE_MODE_CREATE?
        jnc     .not_found
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, rbx
        call    create_object
        jc      .error
        mov     rbx, rax
        jmp     .ready

.opened:
        mov     [rbx + OF.Vol], rsi
        ; Writing a locked file, or anything on a read-only volume: no.
        test    r15, FILE_MODE_WRITE
        jz      .ready
        cmp     qword [rsi + FV.ReadOnly], 0
        jne     .protected
        test    qword [rbx + OF.Attr], FILE_READ_ONLY
        jnz     .denied
        mov     qword [rbx + OF.Writable], 1
.ready:
        mov     [r13], rbx
        xor     eax, eax
        jmp     .out
.protected:
        mov     qword [rbx + OF.InUse], 0
        mov     rcx, [rbx + OF.Vol]
        call    fv_protected_efi
        jmp     .out
.denied:
        mov     qword [rbx + OF.InUse], 0
        mov     rax, EFI_ACCESS_DENIED
        jmp     .out
.no_room:
        mov     rax, EFI_OUT_OF_RESOURCES
        jmp     .out
.bad_name:
        mov     rax, EFI_INVALID_PARAMETER
        jmp     .out
.not_found:
        mov     rax, EFI_NOT_FOUND
        jmp     .out
.error:
        call    efi_error
.out:
        add     rsp, 48
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin createobj
; ---------------------------------------------------------------------------
; create_object: RCX = an FV, RDX = a folder, R8 = a new name (16-bit);
; OpenAttr = its attributes (FILE_DIRECTORY for a folder). Make it, and
; return RAX = a new object for it, open for writing. Carry set with an
; error code.
;
; A new folder gets a cluster of its own straight away, holding its first
; two entries: "." (itself) and ".." (the folder it's in; 0 for the top).
; ---------------------------------------------------------------------------
create_object:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rsi, rcx
        mov     rdi, rdx
        mov     r12, r8
        cmp     qword [rsi + FV.ReadOnly], 0
        je      .writable
        mov     rcx, rsi
        call    fv_protected_err
        jmp     .fail
.writable:
        mov     qword [NewFirst], 0
        mov     rbx, [OpenAttr]
        and     ebx, FILE_READ_ONLY + FILE_HIDDEN + FILE_SYSTEM + FILE_DIRECTORY
        test    ebx, FILE_DIRECTORY
        jnz     .folder
        or      ebx, FILE_ARCHIVE       ; (a new file "needs backing up")
        jmp     .entry
.folder:
        mov     rcx, rsi                ; its own cluster, cleared
        call    fat_alloc
        jc      .fail
        mov     r13, rax
        mov     [NewFirst], rax
        mov     rcx, rsi
        mov     rdx, r13
        call    zero_cluster
        jc      .fail
.entry:
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, r12
        mov     r9, rbx
        call    dir_create_entry
        jc      .fail
        mov     [OpenIndex], rax
        test    ebx, FILE_DIRECTORY
        jz      .object
        ; "." and ".." in the new folder.
        mov     rcx, rsi
        mov     rdx, r13
        mov     r8, r13
        lea     r9, [DotName]
        call    dot_entry
        jc      .fail
        mov     rcx, rsi                ; (the top folder is 0 in "..")
        call    root_cluster
        mov     r8, rdi
        cmp     rdi, rax
        jne     .dotdot
        xor     r8d, r8d
.dotdot:
        mov     rcx, rsi
        mov     rdx, r13
        lea     r9, [DotDotName]
        call    dot_entry
        jc      .fail
.object:
        mov     rcx, rsi                ; read the new entry back into DirEnt
        mov     rdx, rdi
        mov     r8, [OpenIndex]
        call    dir_slot
        jc      .fail
        lea     rcx, [DirEnt]
        mov     rdx, [rax]
        mov     [rcx], rdx
        mov     rdx, [rax + 8]
        mov     [rcx + 8], rdx
        mov     rdx, [rax + 16]
        mov     [rcx + 16], rdx
        mov     rdx, [rax + 24]
        mov     [rcx + 24], rdx
        lea     rcx, [LongName]         ; and its name as given
        xor     eax, eax
.name:
        mov     dx, [r12 + rax * 2]
        mov     [rcx + rax * 2], dx
        inc     eax
        test    dx, dx
        jnz     .name
        call    of_new
        jc      .no_room
        mov     rbx, rax
        mov     rcx, rbx
        mov     rdx, rdi
        mov     r8, [OpenIndex]
        call    of_from_entry
        mov     [rbx + OF.Vol], rsi
        mov     qword [rbx + OF.Writable], 1
        mov     rax, rbx
        clc
        jmp     .out
.no_room:
        mov     eax, ERR_TOO_MANY_OPEN
.fail:
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; dot_entry: RCX = an FV, RDX = a new folder's cluster, R8 = the cluster
; to put in the entry, R9 = "." or ".." (11 bytes). Entry 0 or 1 of it.
dot_entry:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        mov     [DotValue], r8
        mov     [DotNamePtr], r9
        xor     r8d, r8d                ; "." is entry 0, ".." entry 1
        cmp     byte [r9 + 1], '.'
        jne     .slot
        inc     r8d
.slot:
        call    dir_slot
        jc      .out
        mov     r9, [DotNamePtr]
        mov     r10, [r9]
        mov     [rax], r10
        mov     r10w, [r9 + 8]
        mov     [rax + 8], r10w
        mov     r10b, [r9 + 10]
        mov     [rax + 10], r10b
        mov     byte [rax + DE.Attr], FILE_DIRECTORY
        mov     r10, [DotValue]
        mov     [rax + DE.ClusLo], r10w
        shr     r10, 16
        mov     [rax + DE.ClusHi], r10w
        mov     rcx, rbx
        call    sec_write
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; fat_delete: (This). Delete the file (or empty folder) and close it:
; free its clusters, and mark its entries deleted. The top folder can't be
; deleted. (The firmware's own driver answers every failure with the same
; warning; this one says what went wrong.)
; ---------------------------------------------------------------------------
fat_delete:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        mov     eax, ERR_ACCESS_DENIED
        cmp     qword [rbx + OF.DirCl], -1
        je      .error                  ; (not the top folder)
        mov     eax, ERR_WRITE_PROTECTED
        mov     rcx, [rbx + OF.Vol]
        cmp     qword [rcx + FV.ReadOnly], 0
        jne     .error
        mov     rdx, [rbx + OF.First]
        call    fat_free_chain
        jc      .error
        mov     rcx, [rbx + OF.Vol]
        mov     rdx, [rbx + OF.DirCl]
        mov     r8, [rbx + OF.LfnFirst]
        mov     r9, [rbx + OF.Entry]
        call    dir_delete_entries
        jc      .error
        xor     eax, eax
        jmp     .out
.error:
        call    efi_error
.out:
        mov     qword [rbx + OF.InUse], 0       ; closed, either way
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; seek_cluster: RCX = an object, RDX = which cluster of its chain (0 =
; the first), R8 = 1 to add clusters if the chain is too short. Returns
; RAX = that cluster. Carry set with an error code.
; ---------------------------------------------------------------------------
seek_cluster:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 48                 ; (16 bytes of our own at +32)
        mov     rbx, rcx                ; RBX = the object
        mov     r12, rdx                ; R12 = which
        mov     r13, r8                 ; R13 = 1: grow
        mov     rsi, [rbx + OF.Vol]
        cmp     qword [rbx + OF.First], 0
        jne     .start
        test    r13, r13                ; no clusters yet
        jz      .broken
        mov     rcx, rsi
        call    fat_alloc
        jc      .out
        mov     [rbx + OF.First], rax
        mov     qword [rbx + OF.Dirty], 1
        mov     qword [rbx + OF.CurCl], 0
.start:
        mov     rdi, [rbx + OF.First]   ; RDI = the cluster
        xor     ecx, ecx                ; RCX = its place in the chain
        mov     rax, [rbx + OF.CurCl]   ; (from where we were, if that's
        test    rax, rax                ; not past where we're going)
        jz      .walk
        cmp     r12, [rbx + OF.CurIdx]
        jb      .walk
        mov     rdi, rax
        mov     rcx, [rbx + OF.CurIdx]
.walk:
        cmp     rcx, r12
        jae     .there
        mov     [rsp + 32], rcx
        mov     rcx, rsi
        mov     rdx, rdi
        call    fat_get
        jc      .out
        cmp     rax, 2
        jb      .end
        cmp     rax, BAD_CLUSTER
        jb      .next
.end:
        test    r13, r13                ; the chain ends here
        jz      .broken
        mov     rcx, rsi
        call    fat_alloc
        jc      .out
        mov     [rsp + 40], rax
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, rax
        call    fat_set
        jc      .out
        mov     rax, [rsp + 40]
.next:
        mov     rdi, rax
        mov     rcx, [rsp + 32]
        inc     rcx
        jmp     .walk
.there:
        mov     [rbx + OF.CurCl], rdi
        mov     [rbx + OF.CurIdx], r12
        mov     rax, rdi
        clc
        jmp     .out
.broken:
        mov     eax, ERR_FIRMWARE
        stc
.out:
        lea     rsp, [rsp + 48]
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; @book-begin readfile
; ---------------------------------------------------------------------------
; fat_read: (This, &Size, Buffer). A file: up to Size bytes from where it
; is, block by block. A folder: its next entry, as an EFI_FILE_INFO.
; Size comes back as how many bytes were put in Buffer (0: the end).
; ---------------------------------------------------------------------------
fat_read:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 48
        mov     rbx, rcx                ; RBX = the object
        mov     r12, rdx                ; R12 = &Size
        mov     r13, r8                 ; R13 = the buffer
        mov     rsi, [rbx + OF.Vol]
        cmp     qword [rbx + OF.IsDir], 0
        jne     .folder
        mov     rax, [rbx + OF.Size]    ; R14 = bytes to read: what's asked,
        sub     rax, [rbx + OF.Pos]     ; or what's left
        jae     .left
        xor     eax, eax
.left:
        mov     r14, [r12]
        cmp     r14, rax
        jbe     .count
        mov     r14, rax
.count:
        xor     r15d, r15d              ; R15 = bytes read so far
.block:
        cmp     r15, r14
        jae     .done
        mov     rax, [rbx + OF.Pos]     ; which cluster, and where in it
        xor     edx, edx
        div     qword [rsi + FV.ClusBytes]
        mov     [rsp + 32], rdx         ; (the place in the cluster)
        mov     rcx, rbx
        mov     rdx, rax
        xor     r8d, r8d
        call    seek_cluster
        jc      .error
        mov     rcx, rsi
        mov     rdx, rax
        call    cluster_sector
        mov     rdx, [rsp + 32]
        shr     rdx, 9
        add     rdx, rax                ; the block
        mov     rcx, rsi
        xor     r8d, r8d
        call    sec_read
        jc      .error
        mov     rdx, [rsp + 32]
        and     edx, SECTOR - 1         ; RDX = where in the block
        mov     rcx, SECTOR             ; RCX = bytes from it: to its end,
        sub     rcx, rdx                ; or fewer if that's all we want
        mov     r8, r14
        sub     r8, r15
        cmp     rcx, r8
        jbe     .copy
        mov     rcx, r8
.copy:
        add     [rbx + OF.Pos], rcx
        lea     rsi, [rax + rdx]        ; (RSI and RDI for the copy only)
        lea     rdi, [r13 + r15]
        add     r15, rcx
        rep     movsb
        mov     rsi, [rbx + OF.Vol]
        jmp     .block
.done:
        mov     [r12], r15
        xor     eax, eax
        jmp     .out
.folder:
        mov     rcx, rsi
        mov     rdx, [rbx + OF.First]
        mov     r8, [rbx + OF.Pos]
        call    dir_next
        jnc     .entry
        mov     qword [r12], 0          ; no more entries
        xor     eax, eax
        jmp     .out
.entry:
        mov     [rsp + 32], rax
        lea     rcx, [LongName]         ; the record's size: 80 + the name
        xor     eax, eax
.len:
        cmp     word [rcx + rax * 2], 0
        je      .measured
        inc     eax
        jmp     .len
.measured:
        lea     r14, [FILE_INFO.FileName + rax * 2 + 2]
        cmp     [r12], r14
        jae     .fits
        mov     [r12], r14              ; too small: say how big it must be
        mov     rax, EFI_BUFFER_TOO_SMALL
        jmp     .out
.fits:
        mov     rax, [rsp + 32]
        inc     rax
        mov     [rbx + OF.Pos], rax     ; next time, the entry after this
        mov     rcx, r13
        lea     rdx, [DirEnt]
        lea     r8, [LongName]
        mov     r9, [rbx + OF.Vol]
        call    entry_info
        mov     [r12], r14
        xor     eax, eax
        jmp     .out
.error:
        call    efi_error
.out:
        add     rsp, 48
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
; entry_info: RCX = an EFI_FILE_INFO to fill, RDX = a 32-byte entry, R8 =
; the name (16-bit), R9 = the FV.
; ---------------------------------------------------------------------------
entry_info:
        push    rbx
        push    rsi
        push    rdi
        mov     rbx, rcx
        mov     rsi, rdx
        xor     eax, eax                ; the name, and the record's size
.name:
        mov     dx, [r8 + rax * 2]
        mov     [rbx + FILE_INFO.FileName + rax * 2], dx
        inc     eax
        test    dx, dx
        jnz     .name
        lea     rax, [FILE_INFO.FileName + rax * 2]
        mov     [rbx + FILE_INFO.Size], rax
        mov     eax, [rsi + DE.Size]
        test    byte [rsi + DE.Attr], FILE_DIRECTORY
        jz      .size
        xor     eax, eax
.size:
        mov     [rbx + FILE_INFO.FileSize], rax
        mov     rcx, [r9 + FV.ClusBytes]        ; whole clusters on the disk
        add     rax, rcx
        dec     rax
        xor     edx, edx
        div     rcx
        mul     rcx
        mov     [rbx + FILE_INFO.PhysicalSize], rax
        movzx   eax, byte [rsi + DE.Attr]
        and     eax, 0x37
        mov     [rbx + FILE_INFO.Attribute], rax
        lea     rcx, [rbx + FILE_INFO.CreateTime]
        mov     dx, [rsi + DE.CDate]
        mov     r8w, [rsi + DE.CTime]
        call    fat_to_efi
        lea     rcx, [rbx + FILE_INFO.LastAccessTime]
        mov     dx, [rsi + DE.ADate]
        xor     r8d, r8d
        call    fat_to_efi
        lea     rcx, [rbx + FILE_INFO.ModificationTime]
        mov     dx, [rsi + DE.MDate]
        mov     r8w, [rsi + DE.MTime]
        call    fat_to_efi
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; fat_to_efi: RCX = an EFI_TIME to fill, DX = a FAT date, R8W = a FAT time.
fat_to_efi:
        xor     eax, eax
        mov     [rcx], rax
        mov     [rcx + 8], rax
        movzx   eax, dx
        shr     eax, 9
        add     eax, 1980
        mov     [rcx + EFI_TIME.Year], ax
        movzx   eax, dx
        shr     eax, 5
        and     eax, 15
        mov     [rcx + EFI_TIME.Month], al
        mov     eax, edx
        and     eax, 31
        mov     [rcx + EFI_TIME.Day], al
        movzx   eax, r8w
        shr     eax, 11
        mov     [rcx + EFI_TIME.Hour], al
        movzx   eax, r8w
        shr     eax, 5
        and     eax, 63
        mov     [rcx + EFI_TIME.Minute], al
        mov     eax, r8d
        and     eax, 31
        add     eax, eax
        mov     [rcx + EFI_TIME.Second], al
        mov     word [rcx + EFI_TIME.TimeZone], 0x07FF  ; (not known)
        ret

; @book-begin writefile
; ---------------------------------------------------------------------------
; fat_write: (This, &Size, Buffer). Write Size bytes at the file's
; position, adding clusters to its chain as it grows. Every block goes
; straight to the disk.
; ---------------------------------------------------------------------------
fat_write:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 48
        mov     rbx, rcx
        mov     r12, rdx
        mov     r13, r8
        mov     rsi, [rbx + OF.Vol]
        cmp     qword [rbx + OF.IsDir], 0
        jne     .unsupported
        cmp     qword [rsi + FV.ReadOnly], 0
        jne     .protected
        cmp     qword [rbx + OF.Writable], 0
        je      .denied
        mov     r14, [r12]              ; R14 = bytes to write
        xor     r15d, r15d              ; R15 = written so far
.block:
        cmp     r15, r14
        jae     .done
        mov     rax, [rbx + OF.Pos]
        xor     edx, edx
        div     qword [rsi + FV.ClusBytes]
        mov     [rsp + 32], rdx
        mov     rcx, rbx
        mov     rdx, rax
        mov     r8d, 1                  ; (grow the chain if need be)
        call    seek_cluster
        jc      .error
        mov     rcx, rsi
        mov     rdx, rax
        call    cluster_sector
        mov     rdx, [rsp + 32]
        shr     rdx, 9
        add     rdx, rax
        mov     [rsp + 40], rdx         ; (the block)
        mov     rax, [rsp + 32]         ; a whole block to write? Then there's
        and     eax, SECTOR - 1         ; no need to read it first
        mov     r8d, 0
        jnz     .read
        mov     rax, r14
        sub     rax, r15
        cmp     rax, SECTOR
        jb      .read
        mov     r8d, 1
.read:
        mov     rcx, rsi
        call    sec_read
        jc      .error
        mov     rdx, [rsp + 32]
        and     edx, SECTOR - 1
        mov     rcx, SECTOR
        sub     rcx, rdx
        mov     r8, r14
        sub     r8, r15
        cmp     rcx, r8
        jbe     .copy
        mov     rcx, r8
.copy:
        add     [rbx + OF.Pos], rcx
        lea     rdi, [rax + rdx]
        lea     rsi, [r13 + r15]
        add     r15, rcx
        mov     r8, rax                 ; (the block, for sec_write)
        rep     movsb
        mov     rsi, [rbx + OF.Vol]
        mov     rcx, rsi
        mov     rdx, [rsp + 40]
        call    sec_write
        jc      .error
        mov     rax, [rbx + OF.Pos]     ; longer now?
        cmp     rax, [rbx + OF.Size]
        jbe     .block
        mov     [rbx + OF.Size], rax
        jmp     .block
.done:
        mov     [r12], r15
        mov     qword [rbx + OF.Dirty], 1
        mov     byte [rbx + OF.Written], 1
        xor     eax, eax
        jmp     .out
.error:
        mov     [r12], r15              ; (what did get written)
        test    r15, r15
        jz      .status
        mov     qword [rbx + OF.Dirty], 1
        mov     byte [rbx + OF.Written], 1
.status:
        call    efi_error
        jmp     .out
.unsupported:
        mov     rax, EFI_UNSUPPORTED
        jmp     .out
.protected:
        mov     rcx, [rbx + OF.Vol]
        call    fv_protected_efi
        jmp     .out
.denied:
        mov     rax, EFI_ACCESS_DENIED
.out:
        add     rsp, 48
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; fat_get_position: (This, &Position).
fat_get_position:
        cmp     qword [rcx + OF.IsDir], 0
        jne     .folder
        mov     rax, [rcx + OF.Pos]
        mov     [rdx], rax
        xor     eax, eax
        ret
.folder:
        mov     rax, EFI_UNSUPPORTED
        ret

; fat_set_position: (This, Position). -1 means the end. A folder can only
; go back to its start.
fat_set_position:
        cmp     qword [rcx + OF.IsDir], 0
        jne     .folder
        cmp     rdx, -1
        jne     .set
        mov     rdx, [rcx + OF.Size]
.set:
        mov     [rcx + OF.Pos], rdx
        xor     eax, eax
        ret
.folder:
        test    rdx, rdx
        jnz     .no
        mov     qword [rcx + OF.Pos], 0
        xor     eax, eax
        ret
.no:
        mov     rax, EFI_UNSUPPORTED
        ret

; guid_is: RCX = a GUID, RDX = another. Zero flag set if they're the same.
guid_is:
        mov     rax, [rcx]
        cmp     rax, [rdx]
        jne     .out
        mov     rax, [rcx + 8]
        cmp     rax, [rdx + 8]
.out:
        ret

; @book-begin getinfo
; ---------------------------------------------------------------------------
; fat_get_info: (This, &Guid, &Size, Buffer). EFI_FILE_INFO for the file,
; EFI_FILE_SYSTEM_INFO (size, free space, label) or just the label for
; the volume.
; ---------------------------------------------------------------------------
fat_get_info:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rbx, rcx
        mov     rsi, rdx                ; RSI = the GUID
        mov     r12, r8                 ; R12 = &Size
        mov     r13, r9                 ; R13 = the buffer
        mov     rcx, rsi
        lea     rdx, [FileInfoGuid]
        call    guid_is
        je      .file
        mov     rcx, [rbx + OF.Vol]     ; both the others need the label
        lea     rdx, [LabelText]
        call    read_label              ; RAX = its length
        mov     rdi, rax                ; (kept: guid_is changes RAX)
        mov     rcx, rsi
        lea     rdx, [FsInfoGuid]
        call    guid_is
        je      .volume
        mov     rcx, rsi
        lea     rdx, [FsLabelGuid]
        call    guid_is
        jne     .unsupported
        lea     rdi, [rdi * 2 + 2]      ; just the label
        cmp     [r12], rdi
        jb      .small
        mov     rcx, r13
        call    copy_label
        jmp     .done
.volume:
        lea     rdi, [FS_INFO.VolumeLabel + rdi * 2 + 2]
        cmp     [r12], rdi
        jb      .small
        mov     [r13 + FS_INFO.Size], rdi
        mov     rcx, [rbx + OF.Vol]
        movzx   eax, byte [rcx + FV.ReadOnly]
        mov     [r13 + FS_INFO.ReadOnly], al
        mov     rax, [rcx + FV.Clusters]
        mul     qword [rcx + FV.ClusBytes]
        mov     [r13 + FS_INFO.VolumeSize], rax
        mov     rax, [rcx + FV.ClusBytes]
        mov     [r13 + FS_INFO.BlockSize], eax
        call    fat_count_free
        mov     rcx, [rbx + OF.Vol]
        mul     qword [rcx + FV.ClusBytes]
        mov     [r13 + FS_INFO.FreeSpace], rax
        lea     rcx, [r13 + FS_INFO.VolumeLabel]
        call    copy_label
        jmp     .done
.file:
        lea     rcx, [rbx + OF.Name]    ; its size: 80 + the name
        xor     eax, eax
.len:
        cmp     word [rcx + rax * 2], 0
        je      .measured
        inc     eax
        jmp     .len
.measured:
        lea     rdi, [FILE_INFO.FileName + rax * 2 + 2]
        cmp     [r12], rdi
        jb      .small
        ; Build an entry from the object, then the record from that.
        lea     rcx, [InfoEnt]
        mov     eax, [rbx + OF.Size]
        mov     [rcx + DE.Size], eax
        mov     rax, [rbx + OF.Attr]
        mov     [rcx + DE.Attr], al
        mov     ax, [rbx + OF.CDate]
        mov     [rcx + DE.CDate], ax
        mov     ax, [rbx + OF.CTime]
        mov     [rcx + DE.CTime], ax
        mov     ax, [rbx + OF.ADate]
        mov     [rcx + DE.ADate], ax
        mov     ax, [rbx + OF.MDate]
        mov     [rcx + DE.MDate], ax
        mov     ax, [rbx + OF.MTime]
        mov     [rcx + DE.MTime], ax
        mov     rcx, r13
        lea     rdx, [InfoEnt]
        lea     r8, [rbx + OF.Name]
        mov     r9, [rbx + OF.Vol]
        call    entry_info
.done:
        mov     [r12], rdi
        xor     eax, eax
        jmp     .out
.small:
        mov     [r12], rdi
        mov     rax, EFI_BUFFER_TOO_SMALL
        jmp     .out
.unsupported:
        mov     rax, EFI_UNSUPPORTED
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; copy_label: RCX = where to put LabelText (16-bit, with its 0).
copy_label:
        lea     rdx, [LabelText]
        xor     eax, eax
.next:
        mov     r8w, [rdx + rax * 2]
        mov     [rcx + rax * 2], r8w
        inc     eax
        test    r8w, r8w
        jnz     .next
        ret

; ---------------------------------------------------------------------------
; label_slot: RCX = an FV. Returns RAX = the top folder's volume-label
; entry (in the cache; RDX = its block, R8 = the block's start), or carry
; set if there isn't one (then R9 = the number of the first free entry,
; or -1).
; ---------------------------------------------------------------------------
label_slot:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx
        call    root_cluster
        mov     rdi, rax
        xor     ebx, ebx
        mov     r12, -1                 ; R12 = the first free entry
.next:
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8, rbx
        call    dir_slot
        jc      .none
        mov     cl, [rax]
        test    cl, cl
        jz      .free_end
        cmp     cl, 0xE5
        je      .free
        mov     cl, [rax + DE.Attr]
        cmp     cl, ATTR_LFN
        je      .skip
        test    cl, ATTR_VOLUME
        jnz     .found
        jmp     .skip
.free_end:
        cmp     r12, -1
        jne     .none
        mov     r12, rbx
        jmp     .none
.free:
        cmp     r12, -1
        jne     .skip
        mov     r12, rbx
.skip:
        inc     rbx
        jmp     .next
.found:
        clc
        jmp     .out
.none:
        mov     r9, r12
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; read_label: RCX = an FV, RDX = a 16-bit buffer (12 characters). The
; volume's label, with its padding taken off ("" if it has none).
; Returns RAX = its length.
read_label:
        push    rbx
        sub     rsp, 32
        mov     rbx, rdx
        mov     word [rbx], 0
        call    label_slot
        mov     r9d, 0
        jc      .end
        xor     ecx, ecx
.char:
        movzx   edx, byte [rax + rcx]
        mov     [rbx + rcx * 2], dx
        inc     ecx
        cmp     ecx, 11
        jb      .char
        mov     r9d, 11
.trim:
        test    r9d, r9d
        jz      .end
        cmp     word [rbx + r9 * 2 - 2], ' '
        jne     .end
        dec     r9d
        jmp     .trim
.end:
        mov     word [rbx + r9 * 2], 0
        mov     eax, r9d
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; write_label: RCX = an FV, RDX = a new label (16-bit). Write it into the
; top folder's label entry (making one if need be) and the boot sector.
; Carry set with an error code.
; ---------------------------------------------------------------------------
write_label:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        mov     rdi, rdx
        cmp     qword [rsi + FV.ReadOnly], 0
        je      .writable
        mov     rcx, rsi
        call    fv_protected_err
        stc
        jmp     .out
.writable:
        lea     rbx, [Label11]          ; 11 characters, upper case, padded
        xor     ecx, ecx
.char:
        movzx   eax, word [rdi + rcx * 2]
        test    eax, eax
        jz      .pad
        call    upper16
        mov     [rbx + rcx], al
        inc     ecx
        cmp     ecx, 11
        jb      .char
        jmp     .padded
.pad:
        mov     byte [rbx + rcx], ' '
        inc     ecx
        cmp     ecx, 11
        jb      .pad
.padded:
        mov     rcx, rsi
        call    label_slot
        jnc     .have
        cmp     r9, -1                  ; no label entry yet: use a free one
        je      .full
        mov     rcx, rsi
        call    root_cluster
        mov     rdx, rax
        mov     rcx, rsi
        mov     r8, r9
        call    dir_slot
        jc      .out
        xor     r9d, r9d
        mov     [rax], r9
        mov     [rax + 8], r9
        mov     [rax + 16], r9
        mov     [rax + 24], r9
        mov     byte [rax + DE.Attr], ATTR_VOLUME
.have:
        mov     r9, [rbx]
        mov     [rax], r9
        mov     r9w, [rbx + 8]
        mov     [rax + 8], r9w
        mov     r9b, [rbx + 10]
        mov     [rax + 10], r9b
        mov     rcx, rsi
        call    sec_write
        jc      .out
        mov     rcx, rsi                ; and in the boot sector
        xor     edx, edx
        xor     r8d, r8d
        call    sec_read
        jc      .out
        mov     rdx, [rsi + FV.LabelOff]
        mov     r9, [rbx]
        mov     [rax + rdx], r9
        mov     r9w, [rbx + 8]
        mov     [rax + rdx + 8], r9w
        mov     r9b, [rbx + 10]
        mov     [rax + rdx + 10], r9b
        mov     r8, rax
        mov     rcx, rsi
        xor     edx, edx
        call    sec_write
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

; @book-begin setinfo
; ---------------------------------------------------------------------------
; fat_set_info: (This, &Guid, Size, Buffer). For EFI_FILE_INFO: new
; attributes, a smaller size (cutting the chain short), or a new name
; (renaming, or moving it within the volume if the name is a \ path).
; For the volume's records: a new label.
; ---------------------------------------------------------------------------
fat_set_info:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rbx, rcx
        mov     rsi, rdx
        mov     rdi, r9                 ; RDI = the record
        mov     rax, [rbx + OF.Vol]
        cmp     qword [rax + FV.ReadOnly], 0
        jne     .protected
        mov     rcx, rsi
        lea     rdx, [FileInfoGuid]
        call    guid_is
        je      .file
        mov     rcx, rsi
        lea     rdx, [FsInfoGuid]
        call    guid_is
        lea     rdx, [rdi + FS_INFO.VolumeLabel]
        je      .label
        mov     rcx, rsi
        lea     rdx, [FsLabelGuid]
        call    guid_is
        mov     rdx, rdi
        jne     .unsupported
.label:
        mov     rcx, [rbx + OF.Vol]
        call    write_label
        jc      .error
        xor     eax, eax
        jmp     .out
.file:
        ; Attributes: the ones a file can choose (the folder bit stays).
        mov     rax, [rdi + FILE_INFO.Attribute]
        and     eax, FILE_READ_ONLY + FILE_HIDDEN + FILE_SYSTEM + FILE_ARCHIVE
        mov     rcx, [rbx + OF.Attr]
        and     ecx, FILE_DIRECTORY
        or      eax, ecx
        cmp     rax, [rbx + OF.Attr]
        je      .size
        mov     [rbx + OF.Attr], rax
        mov     qword [rbx + OF.Dirty], 1
.size:
        cmp     qword [rbx + OF.IsDir], 0
        jne     .name
        mov     rax, [rdi + FILE_INFO.FileSize]
        cmp     rax, [rbx + OF.Size]
        je      .name
        ja      .denied                 ; (growing this way isn't done)
        mov     rcx, rbx
        mov     rdx, rax
        call    truncate
        jc      .error
.name:
        lea     rcx, [rdi + FILE_INFO.FileName]  ; the same name, exactly?
        lea     rdx, [rbx + OF.Name]
.same:
        mov     ax, [rcx]
        cmp     ax, [rdx]
        jne     .rename
        add     rcx, 2
        add     rdx, 2
        test    ax, ax
        jnz     .same
        jmp     .write
.rename:
        mov     rcx, rbx
        lea     rdx, [rdi + FILE_INFO.FileName]
        call    rename_object
        jc      .error
.write:
        cmp     qword [rbx + OF.Dirty], 0
        je      .ok
        mov     rcx, rbx
        call    write_back
.ok:
        xor     eax, eax
        jmp     .out
.error:
        call    efi_error
        jmp     .out
.protected:
        mov     rcx, [rbx + OF.Vol]
        call    fv_protected_efi
        jmp     .out
.denied:
        mov     rax, EFI_ACCESS_DENIED
        jmp     .out
.unsupported:
        mov     rax, EFI_UNSUPPORTED
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; truncate: RCX = a file's object, RDX = a smaller size. Keep only the
; clusters that size needs; free the rest.
; ---------------------------------------------------------------------------
truncate:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48
        mov     rbx, rcx
        mov     rdi, rdx
        mov     rsi, [rbx + OF.Vol]
        mov     [rbx + OF.Size], rdi
        mov     qword [rbx + OF.Dirty], 1
        mov     byte [rbx + OF.Written], 1
        mov     qword [rbx + OF.CurCl], 0
        test    rdi, rdi
        jnz     .keep
        mov     rcx, rsi                ; nothing left: free it all
        mov     rdx, [rbx + OF.First]
        call    fat_free_chain
        jc      .out
        mov     qword [rbx + OF.First], 0
        clc
        jmp     .out
.keep:
        lea     rax, [rdi - 1]          ; the last cluster still needed
        xor     edx, edx
        div     qword [rsi + FV.ClusBytes]
        mov     rcx, rbx
        mov     rdx, rax
        xor     r8d, r8d
        call    seek_cluster
        jc      .out
        mov     rdi, rax
        mov     rcx, rsi
        mov     rdx, rdi
        call    fat_get
        jc      .out
        mov     [rsp + 32], rax         ; (what came after it)
        mov     rcx, rsi
        mov     rdx, rdi
        mov     r8d, EOC
        call    fat_set
        jc      .out
        mov     rcx, rsi
        mov     rdx, [rsp + 32]
        call    fat_free_chain
        mov     qword [rbx + OF.CurCl], 0
.out:
        lea     rsp, [rsp + 48]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; @book-begin rename
; ---------------------------------------------------------------------------
; rename_object: RCX = an object, RDX = its new name (16-bit): a name in
; the same folder, or a \ path to another folder on the volume. Make the
; new entries (with the same cluster, size, dates), then delete the old
; ones. A folder that moves gets its ".." changed to its new parent.
; Carry set with an error code.
; ---------------------------------------------------------------------------
rename_object:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 32
        mov     rbx, rcx                ; RBX = the object
        mov     r12, rdx                ; R12 = the new name
        mov     rsi, [rbx + OF.Vol]
        cmp     qword [rbx + OF.DirCl], -1
        je      .denied                 ; (not the top folder)
        mov     r13, [rbx + OF.DirCl]   ; R13 = the folder it goes to
        cmp     word [r12], '\'
        jne     .final
        mov     rcx, rsi                ; a path: walk it from the top,
        call    root_cluster            ; up to its last name
        mov     r13, rax
.skip:
        cmp     word [r12], '\'
        jne     .part
        add     r12, 2
        jmp     .skip
.part:
        mov     rcx, r12                ; is there a \ further on?
.scan:
        mov     ax, [rcx]
        test    ax, ax
        jz      .final                  ; no: R12 is the last name
        cmp     ax, '\'
        je      .folder
        add     rcx, 2
        jmp     .scan
.folder:
        lea     rdx, [Comp]             ; this name, into Comp
        mov     r8, r12
        xor     eax, eax
.copy:
        cmp     r8, rcx
        jae     .copied
        mov     r9w, [r8]
        mov     [rdx + rax * 2], r9w
        inc     eax
        add     r8, 2
        jmp     .copy
.copied:
        mov     word [rdx + rax * 2], 0
        lea     r12, [rcx + 2]
        mov     rcx, rsi
        mov     rdx, r13
        lea     r8, [Comp]
        call    dir_find
        jc      .out
        test    byte [DirEnt + DE.Attr], FILE_DIRECTORY
        jz      .not_found
        movzx   eax, word [DirEnt + DE.ClusHi]
        shl     eax, 16
        mov     ax, word [DirEnt + DE.ClusLo]
        mov     r13, rax
        test    r13, r13
        jz      .top
        cmp     r13, [rbx + OF.First]   ; the very folder we're moving?
        jne     .skip                   ; (inside itself it would be lost)
        jmp     .denied
.top:
        mov     rcx, rsi
        call    root_cluster
        mov     r13, rax
        jmp     .skip
.final:
        ; Something else called that already? (Itself, in another case,
        ; is fine.)
        mov     rcx, rsi
        mov     rdx, r13
        mov     r8, r12
        call    dir_find
        jc      .free
        cmp     r13, [rbx + OF.DirCl]
        jne     .exists
        cmp     rax, [rbx + OF.Entry]
        jne     .exists
.free:
        ; Keep a copy of the old 8.3 entry: the new one gets its details.
        mov     rcx, rsi
        mov     rdx, [rbx + OF.DirCl]
        mov     r8, [rbx + OF.Entry]
        call    dir_slot
        jc      .out
        lea     rcx, [SaveEnt]
        mov     rdx, [rax]
        mov     [rcx], rdx
        mov     rdx, [rax + 8]
        mov     [rcx + 8], rdx
        mov     rdx, [rax + 16]
        mov     [rcx + 16], rdx
        mov     rdx, [rax + 24]
        mov     [rcx + 24], rdx
        ; The old entries go first, so a new name in the same folder can
        ; reuse their places.
        mov     rcx, rsi
        mov     rdx, [rbx + OF.DirCl]
        mov     r8, [rbx + OF.LfnFirst]
        mov     r9, [rbx + OF.Entry]
        call    dir_delete_entries
        jc      .out
        mov     rax, [rbx + OF.First]
        mov     [NewFirst], rax
        mov     qword [RenameErr], 0
.create:
        mov     rcx, rsi
        mov     rdx, r13
        mov     r8, r12
        movzx   r9d, byte [SaveEnt + DE.Attr]
        call    dir_create_entry
        jc      .no_room
        mov     r14, rax                ; R14 = the new 8.3 entry
        mov     r15, [LfnFirst]
        mov     rcx, rsi                ; give it the old one's details
        mov     rdx, r13
        mov     r8, r14
        call    dir_slot
        jc      .out
        lea     rcx, [SaveEnt]
        mov     r9b, [rcx + DE.Attr]
        mov     [rax + DE.Attr], r9b
        mov     r9b, [rcx + DE.CTimeTenth]
        mov     [rax + DE.CTimeTenth], r9b
        mov     r9, [rcx + 14]          ; CTime, CDate, ADate, ClusHi
        mov     [rax + 14], r9
        mov     r9, [rcx + 22]          ; MTime, MDate, ClusLo, Size (low)
        mov     [rax + 22], r9
        mov     r9w, [rcx + 30]
        mov     [rax + 30], r9w
        mov     rcx, rsi
        call    sec_write
        jc      .out
        ; A folder moved elsewhere: its ".." now names its new parent.
        cmp     qword [rbx + OF.IsDir], 0
        je      .moved
        cmp     r13, [rbx + OF.DirCl]
        je      .moved
        mov     rcx, rsi
        mov     rdx, [rbx + OF.First]
        mov     r8d, 1
        call    dir_slot
        jc      .moved
        mov     rcx, rsi
        mov     [rsp + 24], rax
        call    root_cluster
        mov     r9, r13
        cmp     r9, rax
        jne     .parent
        xor     r9d, r9d
.parent:
        mov     rax, [rsp + 24]
        mov     [rax + DE.ClusLo], r9w
        shr     r9, 16
        mov     [rax + DE.ClusHi], r9w
        mov     rcx, rsi
        call    sec_write
.moved:
        mov     [rbx + OF.DirCl], r13   ; the object follows it
        mov     [rbx + OF.Entry], r14
        mov     [rbx + OF.LfnFirst], r15
        xor     eax, eax
.name:
        mov     dx, [r12 + rax * 2]
        mov     [rbx + OF.Name + rax * 2], dx
        inc     eax
        test    dx, dx
        jnz     .name
        mov     rax, [RenameErr]        ; (0, unless this was the old name)
        test    rax, rax
        jz      .out                    ; (TEST cleared the carry flag)
        stc
        jmp     .out
.no_room:
        ; The new folder is full and can't grow. Make the old entry again,
        ; which always fits where it was, so the file isn't lost.
        cmp     qword [RenameErr], 0
        jne     .out
        mov     [RenameErr], rax
        mov     r13, [rbx + OF.DirCl]
        lea     r12, [rbx + OF.Name]
        jmp     .create
.exists:
        mov     eax, ERR_EXISTS
        stc
        jmp     .out
.not_found:
        mov     eax, ERR_NOT_FOUND
        stc
        jmp     .out
.denied:
        mov     eax, ERR_ACCESS_DENIED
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

section '.data' data readable writeable

; The file protocol's table, as our objects carry it: a revision number,
; then our routines in the firmware's order.
FileTable       dq      0x00010000
                dq      fat_open, fat_close, fat_delete, fat_read, fat_write
                dq      fat_get_position, fat_set_position
                dq      fat_get_info, fat_set_info, fat_flush
OpenFiles       rb      OF_MAX * OF_SIZE
OpenAttr        dq      0
OpenHave        dq      0
OpenDir         dq      0
OpenIndex       dq      0
DotValue        dq      0
DotNamePtr      dq      0
Comp            rw      260
LabelText       rw      16
Label11         rb      12
InfoEnt         rb      32
RenameErr       dq      0
SaveEnt         rb      32
DotName         db      '.          '
DotDotName      db      '..         '
