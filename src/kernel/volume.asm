; ===========================================================================
; SP-DOS - kernel\volume.asm
;
; Chapter 12: the volumes SP-DOS can see, and their names.
;
; Every FAT volume the firmware finds gets a name: its volume label. A
; volume with no label gets a made-up name, UNNAMED.1, UNNAMED.2..., and a
; second volume with the same label as one already listed gets .2 (then .3)
; added. FAT labels can't contain a dot, so a made-up name can never be the
; same as a real label.
;
;   vol_scan        find the volumes and name them  (DOS_RESCAN)
;   vol_find        look a volume up by name
;   vol_entry       the Nth volume                  (DOS_VOLUME)
;   vol_space       a volume's size and free space  (DOS_VOLSPACE)
; ===========================================================================

VOL_MAX         = 32                    ; the most volumes SP-DOS tracks
VOL.Name        = 0                     ; up to 39 characters and a 0
VOL.Root        = 40                    ; its top folder, open
VOL.Handle      = 48                    ; the firmware's handle for it
VOL.Flags       = 56                    ; VOL_BOOT if SP-DOS started from it
VOL_SIZE        = 64
                                        ; (VOL_BOOT = 1: see dos.inc)
VOLNAME_MAX     = 36                    ; (leaves room for ".9")

section '.text' code executable readable

; @book-begin scan
; ---------------------------------------------------------------------------
; vol_scan: find every FAT volume, open each one's top folder, and name it.
; Carry set (ERR_NO_VOLUME) if not even the boot volume can be found.
; ---------------------------------------------------------------------------
vol_scan:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32

        ; Close the top folders from the last scan.
        xor     ebx, ebx
.close:
        cmp     rbx, [VolCount]
        jae     .closed
        imul    rax, rbx, VOL_SIZE
        lea     rcx, [VolTable]
        mov     rcx, [rcx + rax + VOL.Root]
        call    fw_close
        inc     rbx
        jmp     .close
.closed:
        mov     qword [VolCount], 0
        mov     qword [Unnamed], 0

        lea     rcx, [Handles]
        mov     edx, VOL_MAX
        call    fw_find_volumes
        mov     r12, rax                ; R12 = how many handles
        call    fw_boot_volume
        mov     r13, rax                ; R13 = the boot volume's handle

        xor     esi, esi                ; RSI = which handle
.volume:
        cmp     rsi, r12
        jae     .done
        lea     rax, [Handles]
        mov     rcx, [rax + rsi*8]
        call    fat_mount               ; our own FAT driver, if it can
        jnc     .opened                 ; (chapter 23)
        lea     rax, [Handles]
        mov     rcx, [rax + rsi*8]
        call    fw_open_volume          ; if not, the firmware's
        jc      .skip                   ; can't open it: leave it out
.opened:
        mov     rbx, [VolCount]
        imul    rdi, rbx, VOL_SIZE
        lea     rcx, [VolTable]
        add     rdi, rcx                ; RDI = its entry
        mov     [rdi + VOL.Root], rax
        lea     rcx, [Handles]
        mov     rcx, [rcx + rsi*8]
        mov     [rdi + VOL.Handle], rcx
        xor     edx, edx
        cmp     rcx, r13
        jne     .flags
        mov     edx, VOL_BOOT
.flags:
        mov     [rdi + VOL.Flags], rdx
        mov     rcx, [rdi + VOL.Handle] ; one of the PC's own disks? (ch. 25)
        call    disk_internal
        test    rax, rax
        jz      .named
        or      qword [rdi + VOL.Flags], VOL_INTERNAL
        cmp     eax, OWN_SYSTEM
        jne     .named
        or      qword [rdi + VOL.Flags], VOL_SYSTEM
.named:
        mov     rcx, rdi
        call    vol_name                ; fill in VOL.Name
        inc     qword [VolCount]
.skip:
        inc     rsi
        jmp     .volume
.done:
        cmp     qword [VolCount], 0
        jne     .ok
        mov     eax, ERR_NO_VOLUME
        stc
        jmp     .out
.ok:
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

; @book-begin name
; ---------------------------------------------------------------------------
; vol_name: RCX = a new volume entry (VOL.Root filled in). Gives it a name:
; its label, or UNNAMED.n; then .2, .3... if that name is already taken.
; ---------------------------------------------------------------------------
vol_name:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, rcx
        mov     byte [rbx + VOL.Name], 0
        mov     rcx, [rbx + VOL.Root]
        lea     rdx, [FsInfoBuf]
        call    fw_volume_info
        jc      .unnamed
        lea     rcx, [rbx + VOL.Name]
        lea     rdx, [FsInfoBuf + FS_INFO.VolumeLabel]
        mov     r8d, VOLNAME_MAX
        call    utf16_to_str            ; RAX = its length
        ; Take spaces off the end (FAT pads labels with spaces).
.trim:
        test    rax, rax
        jz      .unnamed
        cmp     byte [rbx + VOL.Name + rax - 1], ' '
        jne     .named
        dec     rax
        mov     byte [rbx + VOL.Name + rax], 0
        jmp     .trim
.unnamed:
        inc     qword [Unnamed]
        lea     rcx, [rbx + VOL.Name]
        lea     rdx, [t_unnamed]
        call    str_copy                ; "UNNAMED."
        lea     rdx, [rbx + VOL.Name + rax]
        mov     rcx, [Unnamed]
        xor     r8d, r8d
        call    num_to_dec              ; ...and the number
        jmp     .unique
.named:
.unique:
        ; Is the name taken by a volume already in the table?
        lea     rcx, [rbx + VOL.Name]
        call    vol_find
        jc      .out                    ; no: it's unique
        ; Yes: try NAME.2, NAME.3 ... NAME.9
        lea     rcx, [rbx + VOL.Name]
        call    str_len
        lea     rdi, [rbx + VOL.Name + rax]     ; RDI = where ".n" goes
        mov     esi, 2
.suffix:
        mov     byte [rdi], '.'
        lea     eax, [esi + '0']
        mov     [rdi + 1], al
        mov     byte [rdi + 2], 0
        lea     rcx, [rbx + VOL.Name]
        call    vol_find
        jc      .out                    ; free
        inc     esi
        cmp     esi, 9
        jbe     .suffix
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; vol_find: RCX = a volume name. Returns RAX = its entry. Carry set
; (ERR_NO_VOLUME) if no volume in the table has that name.
; ---------------------------------------------------------------------------
vol_find:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        xor     ebx, ebx
.next:
        cmp     rbx, [VolCount]
        jae     .none
        imul    rdi, rbx, VOL_SIZE
        lea     rax, [VolTable]
        add     rdi, rax
        mov     rcx, rsi
        lea     rdx, [rdi + VOL.Name]
        call    str_compare
        test    eax, eax
        jz      .found
        inc     rbx
        jmp     .next
.found:
        mov     rax, rdi
        clc
        jmp     .out
.none:
        mov     eax, ERR_NO_VOLUME
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; vol_entry: RCX = 0, 1, 2... Returns RAX = that volume's entry (its name
; is at the start), RDX = its flags. Carry set past the last volume.
; ---------------------------------------------------------------------------
vol_entry:
        cmp     rcx, [VolCount]
        jae     .none
        imul    rax, rcx, VOL_SIZE
        lea     rdx, [VolTable]
        add     rax, rdx
        mov     rdx, [rax + VOL.Flags]
        clc
        ret
.none:
        mov     eax, ERR_NO_VOLUME
        stc
        ret

; ---------------------------------------------------------------------------
; vol_guarded: RDX = a volume's flags. Carry set (ERR_GUARDED) if GUARD
; protects it now. Changes only RAX.
; ---------------------------------------------------------------------------
vol_guarded:
        test    edx, VOL_INTERNAL
        jz      .no
        mov     rax, [Guard]
        test    edx, VOL_SYSTEM
        jz      .which
        mov     rax, [GuardSystem]
.which:
        test    rax, rax
        jz      .no
        mov     eax, ERR_GUARDED
        stc
        ret
.no:
        clc
        ret

; ---------------------------------------------------------------------------
; vol_space: RCX = 0, 1, 2... Returns RAX = the volume's size in bytes,
; RDX = its free space. Carry set on failure.
; ---------------------------------------------------------------------------
vol_space:
        sub     rsp, 40
        call    vol_entry
        jc      .out
        mov     rcx, [rax + VOL.Root]
        lea     rdx, [FsInfoBuf]
        call    fw_volume_info
        jc      .out
        mov     rax, qword [FsInfoBuf + FS_INFO.VolumeSize]
        mov     rdx, qword [FsInfoBuf + FS_INFO.FreeSpace]
.out:
        lea     rsp, [rsp + 40]
        ret

section '.data' data readable writeable

VolTable        rb      VOL_MAX * VOL_SIZE
VolCount        dq      0
Unnamed         dq      0               ; UNNAMED.n numbers used so far
Handles         dq      VOL_MAX dup 0
FsInfoBuf       rb      512
t_unnamed       db      'UNNAMED.', 0

section '.text' code executable readable

; @book-begin relabel
; ---------------------------------------------------------------------------
; vol_relabel: give a volume a new name by changing its FAT label.
;   RCX = the new name (no /), RDX = the volume's full pathname (/OLDNAME)
;   Carry set: ERR_BAD_NAME (1-11 characters: letters, digits, spaces,
;   - and _; no dot, so it can't look like a made-up name), ERR_EXISTS
;   (another volume has that name), ERR_NO_VOLUME, or a firmware error.
; Prefixes that named the volume are changed to the new name.
; ---------------------------------------------------------------------------
vol_relabel:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx                ; RSI = the new name
        lea     rcx, [rdx + 1]
        call    vol_find
        jc      .out
        mov     rbx, rax                ; RBX = the volume's entry
        lea     rcx, [OldVolName]       ; keep the old name for the prefixes
        lea     rdx, [rbx + VOL.Name]
        call    str_copy

        ; Check the new name, and copy it in upper case.
        lea     r8, [NewVolName]
        xor     edi, edi
.check:
        mov     cl, [rsi + rdi]
        test    cl, cl
        jz      .checked
        cmp     edi, 11
        jae     .bad
        call    char_upper
        cmp     al, ' '
        je      .ok_char
        cmp     al, '-'
        je      .ok_char
        cmp     al, '_'
        je      .ok_char
        cmp     al, '0'
        jb      .bad
        cmp     al, '9'
        jbe     .ok_char
        cmp     al, 'A'
        jb      .bad
        cmp     al, 'Z'
        ja      .bad
.ok_char:
        mov     [r8 + rdi], al
        inc     edi
        jmp     .check
.checked:
        test    edi, edi
        jz      .bad
        mov     byte [r8 + rdi], 0

        ; Another volume (not this one) already called that?
        lea     rcx, [NewVolName]
        call    vol_find
        jc      .unique
        cmp     rax, rbx
        je      .unique
        mov     eax, ERR_EXISTS
        stc
        jmp     .out
.unique:
        mov     rdx, [rbx + VOL.Flags]  ; not if GUARD protects it (ch. 25)
        call    vol_guarded
        jc      .out
.label:
        ; Hand the firmware the new label, 16-bit.
        lea     rcx, [LabelBuf]
        lea     rdx, [NewVolName]
        mov     r8d, 11
        call    str_to_utf16
        lea     r8, [rax*2 + 2]         ; its size in bytes, with the 0
        mov     rcx, [rbx + VOL.Root]
        lea     rdx, [FsLabelGuid]
        lea     r9, [LabelBuf]
        call    fw_set_info
        jc      .out

        lea     rcx, [OldVolName]       ; prefixes follow the new name
        lea     rdx, [NewVolName]
        call    prefix_rename_volume
        call    vol_scan                ; and the volume table is read again
        clc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_NAME
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

section '.data' data readable writeable

OldVolName      rb      48
NewVolName      rb      16
LabelBuf        rw      16
