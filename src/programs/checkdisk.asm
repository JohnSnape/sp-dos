; ===========================================================================
; SP-DOS - programs\checkdisk.asm
;
; Chapter 23: CHECKDISK, does a FAT volume add up?
;
;   CHECKDISK [/VOLUME]         (the working prefix's volume if none named)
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
; ===========================================================================

include 'program.inc'

        program main

FAT_MAX_BYTES   = 8 * 1024 * 1024       ; the biggest FAT it will load
CHUNK           = 128                   ; blocks read at once (64 KB)
WAIT_MAX        = 1024                  ; folders waiting to be visited
FRAME_SIZE      = 8 + 256               ; a folder to visit: cluster + path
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
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .working
        lea     rcx, [Arg]
        call    arg_option
        jc      .named
        cmp     al, '?'
        jne     .bad_option
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.bad_option:
        lea     rcx, [Arg]
        call    bad_option
        mov     eax, 2
        jmp     .out
.working:
        dos     DOS_GETPREFIX, PREFIX_WORK, addr Arg    ; "/NAME/..."
        jc      .no_volume
.named:
        lea     rsi, [Arg]              ; just the volume's name: no / at
        cmp     byte [rsi], '/'         ; the start, nothing after the next
        jne     .cut
        inc     rsi
.cut:
        lea     rdi, [VolName]
.copy:
        mov     al, [rsi]
        test    al, al
        jz      .copied
        cmp     al, '/'
        je      .copied
        mov     [rdi], al
        inc     rsi
        inc     rdi
        jmp     .copy
.copied:
        mov     byte [rdi], 0
        call    find_device
        jc      .no_volume
        call    read_layout
        jc      .cant
        call    load_fat
        jc      .cant
        call    check_copies
        call    walk_folders
        jc      .cant
        call    count_lost
        call    report
        mov     eax, 1
        cmp     qword [Problems], 0
        jne     .out
        xor     eax, eax
        jmp     .out
.no_volume:
        mov     ecx, ERR_NO_VOLUME
        lea     rdx, [Arg]
        call    show_error
        mov     eax, 2
        jmp     .out
.cant:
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

; read_blocks: RCX = the first block, RDX = how many (up to CHUNK), R8 =
; where. Carry set (and the error shown) if they can't be read.
read_blocks:
        sub     rsp, 40
        mov     r9, rdx
        mov     rdx, rcx
        dos     DOS_READBLOCK, [Device], rdx, r8, r9
        jnc     .out
        mov     ecx, eax
        xor     edx, edx
        call    show_error
        stc
.out:
        lea     rsp, [rsp + 40]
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
        lea     r8, [Block]
        call    read_blocks
        jc      .out
        lea     rbx, [Block]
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
        clc
        jmp     .out
.not_fat:
        dos     DOS_EPUTS, addr t_notfat
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; load_fat: the first FAT, all of it, into memory; and the "seen" table,
; a byte for every cluster.
; ---------------------------------------------------------------------------
load_fat:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rax, [FatSecs]
        shl     rax, 9
        cmp     rax, FAT_MAX_BYTES
        ja      .too_big
        mov     rcx, rax
        dos     DOS_ALLOC, rcx
        jc      .no_memory
        mov     [Fat], rax
        mov     rcx, [Clusters]
        add     rcx, 2
        dos     DOS_ALLOC, rcx
        jc      .no_memory
        mov     [Seen], rax
        mov     rdi, rax                ; nothing seen yet
        mov     rcx, [Clusters]
        add     rcx, 2
        xor     eax, eax
        rep     stosb
        xor     ebx, ebx                ; RBX = blocks loaded
.chunk:
        cmp     rbx, [FatSecs]
        jae     .done
        mov     rdx, [FatSecs]
        sub     rdx, rbx
        cmp     rdx, CHUNK
        jbe     .size
        mov     edx, CHUNK
.size:
        mov     rcx, [FatStart]
        add     rcx, rbx
        mov     r8, rbx
        shl     r8, 9
        add     r8, [Fat]
        mov     rsi, rdx
        call    read_blocks
        jc      .out
        add     rbx, rsi
        jmp     .chunk
.done:
        clc
        jmp     .out
.too_big:
        dos     DOS_EPUTS, addr t_toobig
        stc
        jmp     .out
.no_memory:
        mov     ecx, ERR_NO_MEMORY
        xor     edx, edx
        call    show_error
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; check_copies: is every other FAT the same as the first, byte for byte?
; ---------------------------------------------------------------------------
check_copies:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     r12d, 1                 ; R12 = which copy
.copy:
        cmp     r12, [NumFats]
        jae     .out
        xor     ebx, ebx
.chunk:
        cmp     rbx, [FatSecs]
        jae     .next_copy
        mov     rdx, [FatSecs]
        sub     rdx, rbx
        cmp     rdx, CHUNK
        jbe     .size
        mov     edx, CHUNK
.size:
        mov     [rsp + 32], rdx
        mov     rax, r12
        mul     qword [FatSecs]
        add     rax, [FatStart]
        lea     rcx, [rax + rbx]
        mov     rdx, [rsp + 32]
        lea     r8, [Chunk]
        call    read_blocks
        jc      .out
        mov     rcx, [rsp + 32]         ; compare
        shl     rcx, 9
        lea     rsi, [Chunk]
        mov     rdi, rbx
        shl     rdi, 9
        add     rdi, [Fat]
        repe    cmpsb
        jne     .differ
        add     rbx, [rsp + 32]
        jmp     .chunk
.differ:
        lea     rcx, [t_copies]
        xor     edx, edx
        call    problem
.next_copy:
        inc     r12
        jmp     .copy
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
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
; print it.
; ---------------------------------------------------------------------------
problem:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rcx
        mov     rsi, rdx
        inc     qword [Problems]
        dos     DOS_PUTS, addr t_indent
        test    rsi, rsi
        jz      .message
        dos     DOS_PUTS, rsi
        dos     DOS_PUTS, addr t_colon
.message:
        dos     DOS_PUTS, rbx
        dos     DOS_PUTC, 10
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; @book-begin chain
; ---------------------------------------------------------------------------
; follow_chain: RCX = a first cluster, RDX = the path (for messages).
; Follow the chain, marking each cluster seen. Returns RAX = how many
; clusters it has. Problems found on the way are reported.
; ---------------------------------------------------------------------------
follow_chain:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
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
        cmp     byte [rax + rbx], 0
        jne     .crossed                ; seen already: shared
        mov     byte [rax + rbx], 1
        inc     rdi
        mov     rcx, rbx
        call    fat_entry
        test    rax, rax
        jz      .into_free              ; the chain runs into a free cluster
        cmp     rax, BAD_CLUSTER
        je      .into_bad
        cmp     rax, EOC
        je      .done                   ; its proper end
        mov     rbx, rax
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
.done:
        mov     rax, rdi
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin walk
; ---------------------------------------------------------------------------
; walk_folders: visit every folder, from the top. FolderCount still to visit
; wait on a stack (cluster + path); each one's entries are read a block at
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
        lea     rdi, [Waiting]            ; the top folder first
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
        cmp     qword [WaitCount], 0
        je      .done
        dec     qword [WaitCount]           ; take the folder off the stack
        imul    rax, qword [WaitCount], FRAME_SIZE
        lea     rsi, [Waiting]
        add     rsi, rax
        mov     r12, [rsi]              ; R12 = its cluster (0: fixed root)
        lea     rcx, [Path]             ; R13 = its path, copied out
        lea     rdx, [rsi + 8]
        call    str_copy
        lea     r13, [Path]
        inc     qword [FolderCount]
        xor     r14d, r14d              ; R14 = which block of it
        mov     r15, r12                ; R15 = the cluster being read
.block:
        ; Where is the folder's next block?
        test    r12, r12
        jnz     .chained
        cmp     r14, [RootSecs]         ; the fixed root: blocks in a row
        jae     .folder
        mov     rcx, [RootStart]
        add     rcx, r14
        jmp     .read
.chained:
        mov     rax, r14
        xor     edx, edx
        div     qword [SecPerClus]
        test    rdx, rdx
        jnz     .in_cluster
        test    rax, rax                ; a new cluster: the next in the chain
        jz      .in_cluster
        mov     rcx, r15
        call    fat_entry
        cmp     rax, 2
        jb      .folder
        cmp     rax, BAD_CLUSTER
        jae     .folder
        mov     r15, rax
.in_cluster:
        mov     rax, r15
        sub     rax, 2
        mul     qword [SecPerClus]
        add     rax, [DataStart]
        mov     rcx, r14
        mov     [rsp + 32], rax
        mov     rax, r14
        xor     edx, edx
        div     qword [SecPerClus]
        mov     rcx, [rsp + 32]
        add     rcx, rdx
.read:
        mov     edx, 1
        lea     r8, [Block]
        call    read_blocks
        jc      .out
        inc     r14
        xor     ebx, ebx                ; RBX = the entry in the block
.entry:
        cmp     ebx, 512
        jae     .block
        lea     rsi, [Block]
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
        lea     rdx, [Child]
        call    problem
        jmp     .entry
.sized:
        test    ecx, ecx
        jnz     .chain
        lea     rcx, [t_nochain]
        lea     rdx, [Child]
        call    problem
        jmp     .entry
.chain:
        mov     [rsp + 32], rax         ; (its size)
        lea     rdx, [Child]
        call    follow_chain
        mov     rcx, rax                ; clusters it has
        mov     rax, [rsp + 32]         ; clusters it should have
        add     rax, [ClusBytes]
        dec     rax
        xor     edx, edx
        div     qword [ClusBytes]
        cmp     rax, rcx
        je      .entry
        lea     rcx, [t_length]
        lea     rdx, [Child]
        call    problem
        jmp     .entry
.subfolder:
        test    ecx, ecx
        jnz     .folder_chain
        lea     rcx, [t_nochain]
        lea     rdx, [Child]
        call    problem
        jmp     .entry
.folder_chain:
        mov     [rsp + 32], rcx
        lea     rdx, [Child]
        call    follow_chain
        cmp     qword [WaitCount], WAIT_MAX         ; on the list, to visit
        jae     .too_deep
        imul    rax, qword [WaitCount], FRAME_SIZE
        lea     rdi, [Waiting]
        add     rdi, rax
        mov     rcx, [rsp + 32]
        mov     [rdi], rcx
        lea     rcx, [rdi + 8]
        lea     rdx, [Child]
        call    str_copy
        inc     qword [WaitCount]
        jmp     .entry
.too_deep:
        lea     rcx, [t_deep]
        lea     rdx, [Child]
        call    problem
        jmp     .entry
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
; @book-end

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
; count_lost: clusters the FAT says are used, that no chain reached.
; Counts free and bad ones on the way.
; ---------------------------------------------------------------------------
count_lost:
        push    rbx
        sub     rsp, 32
        mov     ebx, 2
.next:
        mov     rax, [Clusters]
        inc     rax
        cmp     rbx, rax
        ja      .done
        mov     rcx, rbx
        call    fat_entry
        test    rax, rax
        jnz     .not_free
        inc     qword [FreeCl]
        jmp     .skip
.not_free:
        cmp     rax, BAD_CLUSTER
        jne     .not_bad
        inc     qword [BadCl]
        jmp     .skip
.not_bad:
        mov     rax, [Seen]
        cmp     byte [rax + rbx], 0
        jne     .used
        inc     qword [LostCl]
        jmp     .skip
.used:
        inc     qword [InUse]
.skip:
        inc     rbx
        jmp     .next
.done:
        cmp     qword [LostCl], 0
        je      .out
        dos     DOS_PUTS, addr t_indent
        dos     DOS_PUTDEC, [LostCl], 1
        dos     DOS_PUTS, addr t_lost
        inc     qword [Problems]
.out:
        add     rsp, 32
        pop     rbx
        ret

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

t_help  db      'CHECKDISK [/VOLUME]', 10
        db      'Checks a FAT volume (the working prefix''s, if none is named): its', 10
        db      'FAT against its folders, and its FAT copies against each other.', 10
        db      'It only reports; it never changes anything.', 10, 0
t_notfat db     'That isn''t a FAT volume CHECKDISK can read (512-byte blocks).', 10, 0
t_toobig db     'That volume''s FAT is too big to check (over 8 MB).', 10, 0
t_copies db     'The FAT''s copies are not the same', 0
t_impossible db 'its chain has a cluster number that can''t be', 0
t_crossed db    'shares a cluster with another file (cross-linked)', 0
t_intofree db   'its chain runs into a free cluster', 0
t_intobad db    'its chain runs into a cluster marked bad', 0
t_emptychain db 'is empty, but has clusters', 0
t_nochain db    'has no clusters', 0
t_length db     'its size and its chain''s length don''t agree', 0
t_deep  db      'too many folders to check under here', 0
t_lost  db      ' clusters are marked in use, but no file has them (lost)', 10, 0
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
include '..\lib\string.asm'

; Variables and buffers (reserved: no room in the file).
Device    dq    ?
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
Seen      dq    ?
WaitCount     dq    ?
FileCount     dq    ?
FolderCount   dq    ?
InUse      dq    ?
FreeCl      dq    ?
BadCl       dq    ?
LostCl      dq    ?
Problems  dq    ?
Arg       rb    LINE_MAX + 1
VolName   rb    64
Info      rb    DI_SIZE
Path      rb    264
Child     rb    264
Block     rb    512
Waiting     rb    WAIT_MAX * FRAME_SIZE
Chunk     rb    CHUNK * 512
