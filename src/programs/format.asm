; ===========================================================================
; SP-DOS - programs\format.asm
;
; Chapter 24: FORMAT, a fresh, empty FAT volume.
;
;   FORMAT d [name] [-F 12|16|32] [-Q]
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
;
; On a big device the FATs are big too, and writing them takes a while. Then a
; map of little boxes shows how far it is (lib\boxmap.asm), unless -Q is given.
; ===========================================================================

include 'program.inc'

        program main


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
        cmp     al, 'Q'
        je      .quiet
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
.quiet:
        mov     byte [MapQuiet], 1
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
        lea     rcx, [t_title]
        call    make_fat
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

t_help  db      'FORMAT d [name] [-F 12|16|32] [-Q]', 10
        db      'Makes a fresh, empty FAT volume on device d (a number from DISKVIEW,', 10
        db      'or a volume''s name such as /DATA), named name. Everything on it is', 10
        db      'lost, so FORMAT asks you to type the volume''s name first. It won''t', 10
        db      'touch the volume SP-DOS started from, a read-only device, the volume', 10
        db      'you''re in, or a whole disk with partitions. If it takes more than a', 10
        db      'second, a map shows how far it is (-Q: no map).', 10, 0
t_title db      'FORMAT', 0
t_usage db      'FORMAT d [name] [-F 12|16|32] [-Q]. Type FORMAT -? for help.', 10, 0
t_badtype db    '-F needs 12, 16 or 32.', 10, 0
t_badlabel db   'A volume''s name: 1 to 11 letters, digits, spaces, - or _.', 10, 0
t_nomedia db    'There''s no disk in that drive.', 10, 0
t_readonly db   'That device can''t be written to.', 10, 0
t_blocksize db  'FORMAT works on devices with 512-byte blocks only.', 10, 0
t_boot  db      'That''s where SP-DOS started from: FORMAT will never touch it.', 10, 0
t_partitioned db 'That disk has partitions: FORMAT one of them instead.', 10, 0
t_inside db     'You''re in that volume: change the working prefix first (PREFIX */).', 10, 0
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

include 'lib\proglib.asm'
include 'lib\mkfat.asm'
include 'lib\boxmap.asm'
include 'lib\mapfont.asm'
include '..\lib\string.asm'

; Variables and buffers (reserved: no room in the file; Zeros stays 0).
HaveDevice dq   ?
Expected  dq    ?
Arg       rb    LINE_MAX + 1
Answer    rb    48
Other     rb    DI_SIZE
        mkfat_data
        map_data
