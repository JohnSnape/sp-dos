; ===========================================================================
; SP-DOS - programs\checkdisk.asm
;
; Chapter 23: CHECKDISK, does a FAT volume add up?
;
;   CHECKDISK [-Q] [/VOLUME]    (the working prefix's volume if none named)
;   CHECKDISK [-Q] -ALL         (every FAT volume, one after the other)
;
; It reads the volume's blocks itself (DOS_READBLOCK) rather than through
; any driver, so it can check what's really on the disk. It loads the
; FAT, then visits every folder from the top, and follows every file's and
; folder's cluster chain, marking each cluster it meets. Then:
;
;   a cluster met twice      two files share it ("cross-linked")
;   a chain that ends badly  a free or impossible cluster in the middle
;   a wrong length           the file's size and its chain don't agree
;   lost clusters            marked in use in the FAT, but no file has them
;   the FAT copies differ    the second FAT isn't the same as the first
;
; It only reports: it never changes anything. Exit code: 0 all is well,
; 1 problems were found, 2 it couldn't check.
;
; If it takes more than a second, it shows a map of little boxes (see
; lib\boxmap.asm), each for a piece of the volume. A box becomes green when
; all its clusters are accounted for: the free ones are as soon as the FAT is
; read, and the others when the file or folder they belong to is found.
;
; (The book's CHECKDISK is an older one, without the map, -ALL and Esc, and
; for FATs up to 8 MB. This one can check a volume of 2 TB.)
; ===========================================================================

include 'program.inc'

        program main

CHUNK           = 128                   ; blocks read at once (64 KB)
WAIT_FIRST      = 1024                  ; room for folders to visit, at first
FRAME_SIZE      = 8 + 256               ; a folder to visit: cluster + path
FOLDER_MAX      = 65536 * 32            ; the longest a folder can be, in bytes
LIST_SIZE       = 256 * 1024            ; problems kept while the map shows
EOC             = 0x0FFFFFFF
BAD_CLUSTER     = 0x0FFFFFF7

main:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rsi, rcx
.word:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .words_done
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .not_letter
        cmp     al, '?'
        je      .help
        cmp     al, 'A'
        je      .all
        cmp     al, 'Q'
        jne     .bad_option
        mov     byte [MapQuiet], 1
        jmp     .word
.not_letter:
        lea     rcx, [Arg]
        lea     rdx, [w_all]
        call    str_compare
        test    eax, eax
        jnz     .not_all
.all:
        mov     byte [CheckAll], 1
        jmp     .word
.not_all:
        cmp     byte [Arg], '-'
        je      .bad_option
        call    just_the_name
        jmp     .word
.bad_option:
        lea     rcx, [Arg]
        call    bad_option
        mov     eax, 2
        jmp     .out
.help:
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out

.words_done:
        cmp     byte [CheckAll], 0
        jne     .every
        cmp     byte [VolName], 0
        jne     .named
        dos     DOS_GETPREFIX, PREFIX_WORK, addr Arg    ; "/NAME/..."
        jc      .no_volume
        call    just_the_name
.named:
        call    find_device
        jc      .no_volume
        call    check_volume
        jmp     .out
.no_volume:
        mov     byte [Title], '/'
        lea     rcx, [Title + 1]
        lea     rdx, [VolName]
        call    str_copy
        mov     ecx, ERR_NO_VOLUME
        lea     rdx, [Title]
        call    show_error
        mov     eax, 2
        jmp     .out

        ; Every volume. RBX = the device, RDI = volumes checked, R12 = how
        ; many had problems, R13 = the exit code.
.every:
        xor     ebx, ebx
        xor     edi, edi
        xor     r12d, r12d
        xor     r13d, r13d
.device:
        dos     DOS_DISKINFO, rbx, addr Info
        jc      .every_done
        mov     [Device], rbx
        inc     rbx
        cmp     byte [Info + DI.Name], 0
        je      .device
        lea     rcx, [VolName]
        lea     rdx, [Info + DI.Name]
        call    str_copy
        call    check_volume
        cmp     byte [Stopped], 0
        jne     .out
        cmp     rax, 2
        je      .code
        inc     rdi
        test    rax, rax
        jz      .code
        inc     r12
.code:
        cmp     rax, r13
        cmova   r13, rax
        jmp     .device
.every_done:
        dos     DOS_PUTDEC, rdi, 0
        dos     DOS_PUTS, addr t_volumes
        dos     DOS_PUTDEC, r12, 0
        dos     DOS_PUTS, addr t_withprob
        mov     rax, r13
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; just_the_name: VolName = the volume's name in Arg: no / at the start, and
; nothing after the next one.
just_the_name:
        lea     rcx, [Arg]
        lea     rdx, [VolName]
        mov     r8d, 60
        cmp     byte [rcx], '/'
        jne     .copy
        inc     rcx
.copy:
        mov     al, [rcx]
        test    al, al
        jz      .done
        cmp     al, '/'
        je      .done
        mov     [rdx], al
        inc     rcx
        inc     rdx
        dec     r8d
        jnz     .copy
.done:
        mov     byte [rdx], 0
        ret

; ---------------------------------------------------------------------------
; check_volume: the volume VolName, on Device. Returns RAX = the exit code.
; ---------------------------------------------------------------------------
check_volume:
        push    rbx
        push    rdi
        sub     rsp, 40
        lea     rdi, [PerVolume]        ; nothing counted yet
        mov     ecx, PerVolumeEnd - PerVolume
        xor     eax, eax
        rep     stosb
        mov     ebx, 2
        call    read_layout
        jc      .done
        lea     rcx, [Title]            ; "CHECKDISK /NAME"
        lea     rdx, [t_title]
        call    str_copy
        lea     rcx, [Title + 11]
        lea     rdx, [VolName]
        call    str_copy
        lea     rcx, [Title]
        mov     rdx, [Clusters]
        call    map_init
        call    load_fat
        jc      .stop
        call    walk_folders
        jc      .stop
        call    count_lost
        call    map_end
        call    show_problems
        call    report
        xor     ebx, ebx
        cmp     qword [Problems], 0
        je      .done
        mov     ebx, 1
        jmp     .done
.stop:
        call    map_end
        call    show_problems
        cmp     byte [Stopped], 0
        je      .done
        dos     DOS_PUTS, addr t_stopped
.done:
        mov     rcx, [Fat]
        call    free_it
        mov     rcx, [Seen]
        call    free_it
        mov     rcx, [Waiting]
        call    free_it
        mov     rcx, [List]
        call    free_it
        mov     rax, rbx
        add     rsp, 40
        pop     rdi
        pop     rbx
        ret
free_it:
        test    rcx, rcx
        jz      .out
        sub     rsp, 40
        dos     DOS_FREE, rcx
        add     rsp, 40
.out:
        ret

; ---------------------------------------------------------------------------
; find_device: the device whose volume is VolName (DOS_DISKINFO's name).
; ---------------------------------------------------------------------------
find_device:
        push    rbx
        sub     rsp, 32
        xor     ebx, ebx
.next:
        dos     DOS_DISKINFO, rbx, addr Info
        jc      .out
        lea     rcx, [VolName]
        lea     rdx, [Info + DI.Name]
        call    str_compare
        test    eax, eax
        jz      .found
        inc     rbx
        jmp     .next
.found:
        mov     [Device], rbx
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; fail: RAX = an error, about the whole volume. The map goes away first, so
; that it can be seen. Returns with the carry flag set.
fail:
        sub     rsp, 40
        mov     [rsp + 32], rax
        call    map_end
        mov     rcx, [rsp + 32]
        lea     rdx, [VolName]
        call    show_error
        add     rsp, 40
        stc
        ret

; read_blocks: RCX = the first block, RDX = how many (up to CHUNK), R8 =
; where. Carry set (and the error shown) if they can't be read.
read_blocks:
        sub     rsp, 40
        mov     r9, rdx
        mov     rdx, rcx
        dos     DOS_READBLOCK, [Device], rdx, r8, r9
        lea     rsp, [rsp + 40]
        jc      fail
        ret

; ---------------------------------------------------------------------------
; read_layout: the boot sector, and from it where everything is (the same
; sums as the kernel's driver).
; ---------------------------------------------------------------------------
read_layout:
        push    rbx
        sub     rsp, 32
        xor     ecx, ecx
        mov     edx, 1
        lea     r8, [Chunk]
        cmp     qword [Info + DI.BlockSize], 512
        jne     .not_fat
        call    read_blocks
        jc      .out
        lea     rbx, [Chunk]
        cmp     word [rbx + 510], 0xAA55
        jne     .not_fat
        cmp     word [rbx + 11], 512
        jne     .not_fat
        movzx   eax, byte [rbx + 13]
        test    eax, eax
        jz      .not_fat
        mov     [SecPerClus], rax
        shl     eax, 9
        mov     [ClusBytes], rax
        movzx   eax, word [rbx + 14]
        mov     [FatStart], rax
        movzx   eax, byte [rbx + 16]
        test    eax, eax
        jz      .not_fat
        mov     [NumFats], rax
        movzx   eax, word [rbx + 17]
        mov     [RootEnts], rax
        movzx   eax, word [rbx + 22]
        test    eax, eax
        jnz     .fat_size
        mov     eax, [rbx + 36]
.fat_size:
        test    eax, eax
        jz      .not_fat
        mov     [FatSecs], rax
        movzx   r8d, word [rbx + 19]
        test    r8d, r8d
        jnz     .total
        mov     r8d, [rbx + 32]
.total:
        mov     rax, [FatSecs]
        mul     qword [NumFats]
        add     rax, [FatStart]
        mov     [RootStart], rax
        mov     rcx, [RootEnts]
        add     rcx, 15
        shr     rcx, 4
        mov     [RootSecs], rcx
        add     rax, rcx
        mov     [DataStart], rax
        mov     rcx, r8
        sub     rcx, rax
        jbe     .not_fat
        mov     rax, rcx
        xor     edx, edx
        div     qword [SecPerClus]
        mov     [Clusters], rax
        mov     qword [FatType], 12
        cmp     rax, 4085
        jb      .typed
        mov     qword [FatType], 16
        cmp     rax, 65525
        jb      .typed
        mov     qword [FatType], 32
        mov     eax, [rbx + 44]
        mov     [RootClus], rax
.typed:
        mov     rax, [FatSecs]          ; is there an entry for every cluster?
        call    fat_entries
        mov     rcx, [Clusters]
        test    rcx, rcx
        jz      .not_fat
        add     rcx, 2
        cmp     rax, rcx
        jb      .not_fat
        clc
        jmp     .out
.not_fat:
        dos     DOS_EPUTS, addr VolName
        dos     DOS_EPUTS, addr t_notfat
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; fat_entries: RAX = blocks of the FAT. Returns RAX = how many whole entries
; they hold.
fat_entries:
        shl     rax, 12                 ; (bits)
        xor     edx, edx
        div     qword [FatType]
        ret

; ---------------------------------------------------------------------------
; load_fat: the first FAT, all of it, into memory, and the "seen" table, a bit
; for every cluster. Each piece is compared with the same piece of the other
; FATs, and its entries are counted.
; ---------------------------------------------------------------------------
load_fat:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rcx, [FatSecs]
        shl     rcx, 9
        add     rcx, 8                  ; (FAT12's last entry may be read past)
        dos     DOS_ALLOC, rcx
        jc      .no_memory
        mov     [Fat], rax
        mov     rsi, [Clusters]
        shr     rsi, 3
        add     rsi, 16
        dos     DOS_ALLOC, rsi
        jc      .no_memory
        mov     [Seen], rax
        mov     rdi, rax                ; nothing seen yet
        mov     rcx, rsi
        xor     eax, eax
        rep     stosb
        mov     qword [Scanned], 2      ; the first cluster's number is 2
        xor     ebx, ebx                ; RBX = blocks loaded
.chunk:
        cmp     rbx, [FatSecs]
        jae     .done
        mov     rsi, [FatSecs]          ; RSI = blocks to read now
        sub     rsi, rbx
        cmp     rsi, CHUNK
        jbe     .size
        mov     esi, CHUNK
.size:
        mov     rcx, [FatStart]
        add     rcx, rbx
        mov     r8, rbx
        shl     r8, 9
        add     r8, [Fat]
        mov     rdx, rsi
        call    read_blocks
        jc      .out
        mov     r12d, 1                 ; R12 = which other FAT
.copy:
        cmp     r12, [NumFats]
        jae     .compared
        mov     rax, r12
        mul     qword [FatSecs]
        add     rax, [FatStart]
        lea     rcx, [rax + rbx]
        mov     rdx, rsi
        lea     r8, [Chunk]
        call    read_blocks
        jc      .out
        mov     [rsp + 32], rsi
        mov     rcx, rsi
        shl     rcx, 9
        lea     rsi, [Chunk]
        mov     rdi, rbx
        shl     rdi, 9
        add     rdi, [Fat]
        repe    cmpsb
        mov     rsi, [rsp + 32]
        je      .same
        call    copies_differ
.same:
        inc     r12
        jmp     .copy
.compared:
        add     rbx, rsi
        mov     rcx, rbx
        call    count_entries
        lea     rdi, [Status]           ; "Reading the FAT, 45%"
        lea     rsi, [t_reading]
        call    put_text
        imul    rax, rbx, 100
        xor     edx, edx
        div     qword [FatSecs]
        call    map_number
        mov     word [rdi], '%'
        call    tick
        jc      .out
        jmp     .chunk
.done:
        clc
        jmp     .out
.no_memory:
        call    fail
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; copies_differ: the RSI blocks of the FAT from block RBX on aren't the same in
; another copy. One message, and red for the boxes of those clusters.
copies_differ:
        push    rdi
        push    r13
        sub     rsp, 40
        cmp     byte [Differ], 0
        jne     .boxes
        mov     byte [Differ], 1
        lea     rcx, [t_copies]
        xor     edx, edx
        call    problem
.boxes:
        mov     rax, rbx
        call    fat_entries
        mov     rcx, rax                ; the first cluster there
        call    cluster_box
        mov     rdi, rax
        lea     rax, [rbx + rsi]
        call    fat_entries
        mov     rcx, rax                ; and past the last one
        call    cluster_box
        mov     r13, rax
.next:
        mov     rcx, rdi
        mov     edx, BOX_BAD
        call    map_set
        inc     rdi
        cmp     rdi, r13
        jbe     .next
        add     rsp, 40
        pop     r13
        pop     rdi
        ret

; cluster_box: RCX = a cluster. Returns RAX = its box.
cluster_box:
        sub     rcx, 2
        jae     .in
        xor     ecx, ecx
.in:
        cmp     rcx, [Clusters]
        jb      map_unit
        mov     rcx, [Clusters]
        dec     rcx
        jmp     map_unit

; ---------------------------------------------------------------------------
; count_entries: RCX = how many blocks of the FAT are loaded. Count its free,
; bad and used clusters, from where the last call stopped (Scanned). BoxLeft
; gets how many used ones each box has. One with none is done.
; ---------------------------------------------------------------------------
count_entries:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rax, rcx
        call    fat_entries
        mov     rdi, [Clusters]
        add     rdi, 2
        cmp     rax, rdi
        cmovb   rdi, rax                ; RDI = past the last one to count
        mov     rbx, [Scanned]          ; RBX = the cluster
        lea     r12, [BoxLeft]
.box:
        cmp     rbx, rdi
        jae     .done
        mov     rcx, rbx
        call    cluster_box
        mov     rsi, rax                ; RSI = its box
        ; The next box starts at (box + 1) * clusters / boxes, rounded up.
        inc     rax
        mul     qword [Clusters]
        add     rax, [MapBoxes]
        dec     rax
        div     qword [MapBoxes]
        lea     r13, [rax + 2]          ; R13 = that cluster
.next:
        cmp     rbx, r13
        jae     .box_done
        cmp     rbx, rdi
        jae     .done
        mov     rcx, rbx
        call    fat_entry
        inc     rbx
        test    rax, rax
        jz      .free
        cmp     rax, BAD_CLUSTER
        je      .bad
        inc     dword [r12 + rsi * 4]
        inc     qword [UsedCl]
        jmp     .next
.free:
        inc     qword [FreeCl]
        jmp     .next
.bad:
        inc     qword [BadCl]
        jmp     .next
.box_done:
        cmp     dword [r12 + rsi * 4], 0
        jne     .box
        mov     rcx, rsi
        mov     edx, BOX_OK
        call    map_set
        jmp     .box
.done:
        mov     [Scanned], rbx
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; put_text: copy the string RSI to RDI, and leave RDI at its end.
put_text:
        lodsb
        stosb
        test    al, al
        jnz     put_text
        dec     rdi
        ret

; tick: the map gets Status, and how many clusters are accounted for. Carry
; set if Esc was pressed.
tick:
        sub     rsp, 40
        lea     rcx, [Status]
        mov     rdx, [FreeCl]
        add     rdx, [BadCl]
        add     rdx, [InUse]
        mov     r8, [Clusters]
        call    map_tick
        jnc     .out
        mov     byte [Stopped], 1
        stc
.out:
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; fat_entry: RCX = a cluster. Returns RAX = its FAT entry (EOC for any
; "end", BAD_CLUSTER for a bad one), from the FAT in memory.
; ---------------------------------------------------------------------------
fat_entry:
        mov     rdx, [Fat]
        cmp     qword [FatType], 16
        je      .fat16
        ja      .fat32
        mov     rax, rcx                ; FAT12
        shr     rax, 1
        add     rax, rcx
        movzx   eax, word [rdx + rax]
        test    ecx, 1
        jz      .even
        shr     eax, 4
.even:
        and     eax, 0x0FFF
        cmp     eax, 0x0FF7
        jb      .done
        je      .bad
        jmp     .end
.fat16:
        movzx   eax, word [rdx + rcx * 2]
        cmp     eax, 0xFFF7
        jb      .done
        je      .bad
        jmp     .end
.fat32:
        mov     eax, [rdx + rcx * 4]
        and     eax, 0x0FFFFFFF
        cmp     eax, BAD_CLUSTER
        jbe     .done
.end:
        mov     eax, EOC
.done:
        ret
.bad:
        mov     eax, BAD_CLUSTER
        ret

; ---------------------------------------------------------------------------
; problem: RCX = a message, RDX = the path it's about (or 0). Count it and
; print it. While the map is on the screen it's kept for the end.
; ---------------------------------------------------------------------------
problem:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, rcx
        mov     rdi, rdx
        inc     qword [Problems]
        cmp     qword [List], 0
        jne     .keep
        cmp     byte [MapShown], 0
        jne     .first
        dos     DOS_PUTS, addr t_indent
        test    rdi, rdi
        jz      .message
        dos     DOS_PUTS, rdi
        dos     DOS_PUTS, addr t_colon
.message:
        dos     DOS_PUTS, rbx
        dos     DOS_PUTC, 10
        jmp     .out
.first:
        dos     DOS_ALLOC, LIST_SIZE
        jc      .unlisted
        mov     [List], rax
        mov     [ListEnd], rax
.keep:
        mov     rax, [ListEnd]
        sub     rax, [List]
        cmp     rax, LIST_SIZE - 512
        ja      .unlisted
        mov     rdx, rdi
        mov     rdi, [ListEnd]
        lea     rsi, [t_indent]
        call    put_text
        mov     rsi, rdx
        test    rsi, rsi
        jz      .keep_message
        call    put_text
        lea     rsi, [t_colon]
        call    put_text
.keep_message:
        mov     rsi, rbx
        call    put_text
        mov     word [rdi], 10
        inc     rdi
        mov     [ListEnd], rdi
        jmp     .out
.unlisted:
        inc     qword [Unlisted]
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; show_problems: the ones that were kept while the map was on the screen.
show_problems:
        sub     rsp, 40
        cmp     qword [List], 0
        je      .more
        dos     DOS_PUTS, [List]
.more:
        cmp     qword [Unlisted], 0
        je      .out
        dos     DOS_PUTS, addr t_indent
        dos     DOS_PUTDEC, [Unlisted], 1
        dos     DOS_PUTS, addr t_unlisted
.out:
        add     rsp, 40
        ret

; red: the box of cluster RCX becomes red (if there's such a cluster).
red:
        cmp     rcx, 2
        jb      .out
        mov     rax, [Clusters]
        inc     rax
        cmp     rcx, rax
        ja      .out
        sub     rsp, 40
        call    cluster_box
        mov     rcx, rax
        mov     edx, BOX_BAD
        call    map_set
        add     rsp, 40
.out:
        ret

; ---------------------------------------------------------------------------
; follow_chain: RCX = a first cluster, RDX = the path (for messages).
; Follow the chain, marking each cluster seen. Returns RAX = how many
; clusters it has. Problems found on the way are reported. (If Esc was
; pressed, Stopped is 1, and the chain isn't followed to its end.)
; ---------------------------------------------------------------------------
follow_chain:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48                 ; (16 bytes of our own at +32)
        mov     rbx, rcx                ; RBX = the cluster
        mov     rsi, rdx                ; RSI = the path
        xor     edi, edi                ; RDI = clusters counted
.next:
        cmp     rbx, 2                  ; a cluster that can't be
        jb      .impossible
        mov     rax, [Clusters]
        inc     rax
        cmp     rbx, rax
        ja      .impossible
        mov     rax, [Seen]
        bts     qword [rax], rbx
        jc      .crossed                ; seen already: shared
        inc     rdi
        test    edi, 0xFFF              ; (a long file: show that it goes on)
        jnz     .entry
        call    tick
        jc      .done
.entry:
        mov     rcx, rbx
        call    fat_entry
        test    rax, rax
        jz      .into_free              ; the chain runs into a free cluster
        cmp     rax, BAD_CLUSTER
        je      .into_bad
        mov     [rsp + 32], rax
        inc     qword [InUse]
        mov     rcx, rbx                ; one less to find in its box
        call    cluster_box
        lea     rcx, [BoxLeft]
        dec     dword [rcx + rax * 4]
        jnz     .step
        mov     rcx, rax
        mov     edx, BOX_OK
        call    map_set
.step:
        mov     rbx, [rsp + 32]
        cmp     rbx, EOC                ; its proper end?
        je      .done
        jmp     .next
.impossible:
        lea     rcx, [t_impossible]
        jmp     .report
.crossed:
        lea     rcx, [t_crossed]
        jmp     .report
.into_free:
        lea     rcx, [t_intofree]
        jmp     .report
.into_bad:
        lea     rcx, [t_intobad]
.report:
        mov     rdx, rsi
        call    problem
        mov     rcx, rbx
        call    red
.done:
        mov     rax, rdi
        add     rsp, 48
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; walk_folders: visit every folder, from the top. WaitCount still to visit
; wait on a stack (cluster + path); each one's entries are read a cluster at
; a time; files' chains are followed and their lengths checked; folders'
; chains are followed and the folders put on the stack.
; ---------------------------------------------------------------------------
walk_folders:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 48                 ; (16 bytes of our own at +32)
        mov     qword [WaitRoom], WAIT_FIRST
        dos     DOS_ALLOC, WAIT_FIRST * FRAME_SIZE
        jc      .no_memory
        mov     [Waiting], rax
        mov     rdi, rax                ; the top folder first
        xor     eax, eax
        cmp     qword [FatType], 32
        jne     .root
        mov     rcx, [RootClus]         ; (FAT32: its own chain to check)
        lea     rdx, [t_top]
        call    follow_chain
        mov     rax, [RootClus]
.root:
        mov     [rdi], rax
        mov     byte [rdi + 8], 0       ; its path: "" (shown as /)
        mov     qword [WaitCount], 1
.folder:
        cmp     byte [Stopped], 0
        jne     .stop
        cmp     qword [WaitCount], 0
        je      .done
        dec     qword [WaitCount]       ; take the folder off the stack
        imul    rsi, qword [WaitCount], FRAME_SIZE
        add     rsi, [Waiting]
        mov     r12, [rsi]              ; R12 = its cluster (0: fixed root)
        lea     rcx, [Path]             ; R13 = its path, copied out
        lea     rdx, [rsi + 8]
        call    str_copy
        lea     r13, [Path]
        inc     qword [FolderCount]
        lea     rdi, [Status]           ; "Checking /LETTERS/"
        lea     rsi, [t_checking]
        call    put_text
        mov     rsi, r13
        call    put_text
        mov     word [rdi], '/'
        xor     r14d, r14d              ; R14 = how many blocks of it are read
        mov     r15, r12                ; R15 = the cluster being read
.piece:
        ; The folder's next piece: up to 64 KB of the fixed root, or a
        ; cluster of any other.
        call    tick
        jc      .stop
        test    r12, r12
        jnz     .chained
        mov     rdx, [RootSecs]
        sub     rdx, r14
        jbe     .folder
        cmp     rdx, CHUNK
        jbe     .root_piece
        mov     edx, CHUNK
.root_piece:
        mov     rcx, [RootStart]
        add     rcx, r14
        jmp     .read
.chained:
        test    r14, r14                ; the first one, or the next in the
        jz      .in_chain               ; chain
        mov     rax, r14                ; (a chain that goes round in a circle
        shl     rax, 9                  ; has been reported; here it has to
        cmp     rax, FOLDER_MAX         ; end)
        jae     .folder
        mov     rcx, r15
        call    fat_entry
        mov     r15, rax
.in_chain:
        cmp     r15, 2
        jb      .folder
        mov     rax, [Clusters]
        inc     rax
        cmp     r15, rax
        ja      .folder
        lea     rax, [r15 - 2]
        mul     qword [SecPerClus]
        add     rax, [DataStart]
        mov     rcx, rax
        mov     rdx, [SecPerClus]
.read:
        add     r14, rdx
        mov     rax, rdx
        shl     rax, 9
        mov     [PieceEnd], rax
        lea     r8, [Chunk]
        call    read_blocks
        jc      .out
        xor     ebx, ebx                ; RBX = the entry in the piece
.entry:
        cmp     byte [Stopped], 0
        jne     .stop
        cmp     rbx, [PieceEnd]
        jae     .piece
        lea     rsi, [Chunk]
        add     rsi, rbx
        add     ebx, 32
        mov     al, [rsi]
        test    al, al
        jz      .folder                 ; no more entries in this folder
        cmp     al, 0xE5
        je      .entry                  ; deleted
        mov     al, [rsi + 11]
        cmp     al, 0x0F
        je      .entry                  ; part of a long name
        test    al, 0x08
        jnz     .entry                  ; the volume's label
        cmp     byte [rsi], '.'
        je      .entry                  ; "." and ".."
        call    entry_path              ; Child = path/NAME.EXT
        movzx   ecx, word [rsi + 20]    ; its first cluster
        shl     ecx, 16
        mov     cx, [rsi + 26]
        cmp     qword [FatType], 32
        je      .first
        movzx   ecx, word [rsi + 26]
.first:
        mov     [rsp + 40], rcx
        test    byte [rsi + 11], 0x10
        jnz     .subfolder
        ; A file: its chain must be just long enough for its size.
        inc     qword [FileCount]
        mov     eax, [rsi + 28]
        test    eax, eax
        jnz     .sized
        test    ecx, ecx
        jz      .entry                  ; empty, no clusters: fine
        lea     rcx, [t_emptychain]
        jmp     .wrong
.sized:
        test    ecx, ecx
        jz      .no_chain
        mov     [rsp + 32], rax         ; (its size)
        lea     rdx, [Child]
        call    follow_chain
        cmp     byte [Stopped], 0
        jne     .stop
        mov     rcx, rax                ; clusters it has
        mov     rax, [rsp + 32]         ; clusters it should have
        add     rax, [ClusBytes]
        dec     rax
        xor     edx, edx
        div     qword [ClusBytes]
        cmp     rax, rcx
        je      .entry
        lea     rcx, [t_length]
        jmp     .wrong
.no_chain:
        lea     rcx, [t_nochain]
.wrong:
        lea     rdx, [Child]
        call    problem
        mov     rcx, [rsp + 40]
        call    red
        jmp     .entry
.subfolder:
        test    ecx, ecx
        jz      .no_chain
        mov     rax, [InUse]
        mov     [rsp + 32], rax
        lea     rdx, [Child]
        call    follow_chain
        mov     rcx, [InUse]            ; (nothing new in its chain: another
        cmp     rcx, [rsp + 32]         ; folder has it. Going in could go
        je      .entry                  ; round in circles.)
        mov     rax, [WaitCount]
        cmp     rax, [WaitRoom]
        jb      .room
        add     rax, rax                ; the list is full: twice the room
        mov     [WaitRoom], rax
        imul    rdx, rax, FRAME_SIZE
        dos     DOS_RESIZE, [Waiting], rdx
        jc      .no_memory
        mov     [Waiting], rax
.room:
        imul    rdi, qword [WaitCount], FRAME_SIZE
        add     rdi, [Waiting]
        mov     rcx, [rsp + 40]
        mov     [rdi], rcx
        lea     rcx, [rdi + 8]
        lea     rdx, [Child]
        call    str_copy
        inc     qword [WaitCount]
        jmp     .entry
.no_memory:
        call    fail
        jmp     .out
.stop:
        stc
        jmp     .out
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

; entry_path: RSI = an entry, R13 = its folder's path. Builds
; Child = path + "/" + NAME.EXT (the 8.3 name).
entry_path:
        lea     rdx, [Child]
        xor     ecx, ecx
.path:
        mov     al, [r13 + rcx]
        test    al, al
        jz      .slash
        mov     [rdx + rcx], al
        inc     ecx
        cmp     ecx, 200
        jb      .path
.slash:
        mov     byte [rdx + rcx], '/'
        inc     ecx
        xor     r8d, r8d
.base:
        mov     al, [rsi + r8]
        cmp     al, ' '
        je      .ext
        mov     [rdx + rcx], al
        inc     ecx
        inc     r8d
        cmp     r8d, 8
        jb      .base
.ext:
        cmp     byte [rsi + 8], ' '
        je      .end
        mov     byte [rdx + rcx], '.'
        inc     ecx
        mov     r8d, 8
.ext_char:
        mov     al, [rsi + r8]
        cmp     al, ' '
        je      .end
        mov     [rdx + rcx], al
        inc     ecx
        inc     r8d
        cmp     r8d, 11
        jb      .ext_char
.end:
        mov     byte [rdx + rcx], 0
        ret

; ---------------------------------------------------------------------------
; count_lost: clusters the FAT says are used, that no chain reached. The boxes
; they're in still have some left to find.
; ---------------------------------------------------------------------------
count_lost:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rax, [UsedCl]
        sub     rax, [InUse]
        jz      .out
        mov     [LostCl], rax
        xor     ebx, ebx
.box:
        lea     rax, [BoxLeft]
        cmp     dword [rax + rbx * 4], 0
        je      .next
        mov     rcx, rbx
        mov     edx, BOX_BAD
        call    map_set
.next:
        inc     ebx
        cmp     ebx, BOX_MAX
        jb      .box
        lea     rdi, [LostText]         ; "12 clusters are marked..."
        mov     rax, [LostCl]
        call    comma_number
        lea     rsi, [t_lost]
        call    put_text
        lea     rcx, [LostText]
        xor     edx, edx
        call    problem
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; comma_number: RAX, as text with commas, at RDI (moved past it).
comma_number:
        xor     edx, edx
        mov     ecx, 1000
        div     rcx
        test    rax, rax
        jz      .first
        push    rdx
        call    comma_number
        pop     rdx
        mov     al, ','
        stosb
        mov     eax, edx                ; always three digits
        mov     ecx, 100
        xor     edx, edx
        div     ecx
        add     al, '0'
        stosb
        mov     eax, edx
        mov     ecx, 10
        xor     edx, edx
        div     ecx
        add     al, '0'
        stosb
        lea     eax, [rdx + '0']
        stosb
        ret
.first:
        mov     rax, rdx
        jmp     map_number

; ---------------------------------------------------------------------------
; report: the summary.
; ---------------------------------------------------------------------------
report:
        sub     rsp, 40
        dos     DOS_PUTS, addr t_checked
        dos     DOS_PUTS, addr VolName
        dos     DOS_PUTS, addr t_fat
        dos     DOS_PUTDEC, [FatType], 0
        dos     DOS_PUTS, addr t_comma
        dos     DOS_PUTDEC, [Clusters], 1
        dos     DOS_PUTS, addr t_clusters
        dos     DOS_PUTDEC, [ClusBytes], 1
        dos     DOS_PUTS, addr t_bytes
        dos     DOS_PUTS, addr t_indent
        dos     DOS_PUTDEC, [FileCount], 1
        dos     DOS_PUTS, addr t_files
        dos     DOS_PUTDEC, [FolderCount], 1
        dos     DOS_PUTS, addr t_folders
        dos     DOS_PUTDEC, [InUse], 1
        dos     DOS_PUTS, addr t_used
        dos     DOS_PUTDEC, [FreeCl], 1
        dos     DOS_PUTS, addr t_free
        cmp     qword [BadCl], 0
        je      .verdict
        dos     DOS_PUTS, addr t_indent
        dos     DOS_PUTDEC, [BadCl], 1
        dos     DOS_PUTS, addr t_bad
.verdict:
        lea     rax, [t_fine]
        cmp     qword [Problems], 0
        je      .say
        dos     DOS_PUTS, addr t_indent
        dos     DOS_PUTDEC, [Problems], 1
        lea     rax, [t_problems]
.say:
        dos     DOS_PUTS, rax
        add     rsp, 40
        ret

t_help  db      'CHECKDISK [-Q] [/VOLUME]', 10
        db      'CHECKDISK [-Q] -ALL', 10
        db      'Checks a FAT volume (the working prefix''s, if none is named), or every', 10
        db      'one: its FAT against its folders, and its FAT copies against each', 10
        db      'other. It only reports; it never changes anything. If it takes more', 10
        db      'than a second, a map shows how far it is. Esc stops it.', 10
        db      '  -ALL  every volume, one after the other', 10
        db      '  -Q    no map', 10, 0
t_notfat db     ': not a FAT volume CHECKDISK can read (512-byte blocks).', 10, 0
t_title db      'CHECKDISK /', 0
t_reading db    'Reading the FAT, ', 0
t_checking db   'Checking ', 0
t_stopped db    'Stopped. The volume wasn''t checked to the end.', 10, 0
t_volumes db    ' volumes checked, ', 0
t_withprob db   ' with problems.', 10, 0
t_unlisted db   ' more problems aren''t listed.', 10, 0
w_all   db      '-ALL', 0
t_copies db     'The FAT''s copies are not the same', 0
t_impossible db 'its chain has a cluster number that can''t be', 0
t_crossed db    'shares a cluster with another file (cross-linked)', 0
t_intofree db   'its chain runs into a free cluster', 0
t_intobad db    'its chain runs into a cluster marked bad', 0
t_emptychain db 'is empty, but has clusters', 0
t_nochain db    'has no clusters', 0
t_length db     'its size and its chain''s length don''t agree', 0
t_lost  db      ' clusters are marked in use, but no file has them (lost)', 0
t_top   db      '(the top folder)', 0
t_indent db     '  ', 0
t_colon db      ': ', 0
t_checked db    'Checked /', 0
t_fat   db      ': FAT', 0
t_comma db      ', ', 0
t_clusters db   ' clusters of ', 0
t_bytes db      ' bytes.', 10, 0
t_files db      ' files in ', 0
t_folders db    ' folders, using ', 0
t_used  db      ' clusters; ', 0
t_free  db      ' clusters free.', 10, 0
t_bad   db      ' clusters are marked bad.', 10, 0
t_fine  db      '  No problems found.', 10, 0
t_problems db   ' problems found.', 10, 0

include 'lib\proglib.asm'
include 'lib\boxmap.asm'
include 'lib\mapfont.asm'
include '..\lib\string.asm'

; Variables and buffers (reserved: no room in the file).
align 8
Device    dq    ?
CheckAll  db    ?
Stopped   db    ?
align 8
PerVolume:                              ; from here on, 0 for each volume
FatType   dq    ?
SecPerClus dq   ?
ClusBytes dq    ?
FatStart  dq    ?
FatSecs   dq    ?
NumFats   dq    ?
RootEnts  dq    ?
RootStart dq    ?
RootSecs  dq    ?
DataStart dq    ?
Clusters  dq    ?
RootClus  dq    ?
Fat       dq    ?
Seen      dq    ?                       ; a bit for each cluster
Scanned   dq    ?                       ; the next cluster to count
Waiting   dq    ?                       ; folders to visit,
WaitRoom  dq    ?                       ; how many fit,
WaitCount dq    ?                       ; and how many there are
PieceEnd  dq    ?
FileCount dq    ?
FolderCount dq  ?
UsedCl    dq    ?                       ; clusters the FAT says are used
InUse     dq    ?                       ; those found in a file or folder
FreeCl    dq    ?
BadCl     dq    ?
LostCl    dq    ?
Problems  dq    ?
List      dq    ?                       ; problems kept for the end
ListEnd   dq    ?
Unlisted  dq    ?
Differ    db    ?
align 8
BoxLeft   rd    BOX_MAX                 ; used clusters still to find, by box
PerVolumeEnd:
Title     rb    80
Status    rb    400
LostText  rb    100
Arg       rb    LINE_MAX + 1
VolName   rb    64
Info      rb    DI_SIZE
Path      rb    264
Child     rb    264
Chunk     rb    CHUNK * 512
        map_data
