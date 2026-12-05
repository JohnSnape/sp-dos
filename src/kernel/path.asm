; ===========================================================================
; SP-DOS - kernel\path.asm
;
; Chapter 12: pathnames and prefixes, the ProDOS way.
;
; A full pathname starts with / and a volume's name: /SYSTEM/DATA/TABLE.TXT.
; Anything else is a partial pathname, looked up from the working prefix,
; unless it starts with a prefix designator:
;
;   */      the boot volume                       (set by SP-DOS; fixed)
;   0/      the folder the running program came from (set by SP-DOS; fixed)
;   1/-9/   folders a program or the user stored
;
; Inside the kernel, prefixes are kept as full pathnames without a / on the
; end ("/SYSTEM/DATA"); "/" on its own is the top, where the volumes are;
; an empty prefix is one that isn't set. They are shown with a / on the end,
; as ProDOS showed them.
;
;   path_init       set */, 0/ and the working prefix at start-up
;   path_resolve    any pathname -> a full one       (DOS_RESOLVE)
;   path_to_fw      a full pathname -> volume + the firmware's \ path
;   prefix_get      read a prefix                    (DOS_GETPREFIX)
;   prefix_set      set (or clear) a prefix          (DOS_SETPREFIX)
; ===========================================================================

                                        ; (PATH_MAX = 255: see spdos.inc)
PREFIX_ZERO    = 0                     ; prefix numbers for the calls:
                                        ; (PREFIX_STAR = 10 is */ and
                                        ; PREFIX_WORK = 11 the working prefix:
                                        ; see dos.inc)
PREFIX_COUNT    = 12
PATH_WILD       = 1                     ; path_resolve: allow * and ? at the end

section '.text' code executable readable

; ---------------------------------------------------------------------------
; prefix_addr: RCX = a prefix number. Returns RAX = where it's stored.
; ---------------------------------------------------------------------------
prefix_addr:
        imul    rax, rcx, PATH_MAX + 1
        lea     rdx, [Prefixes]
        add     rax, rdx
        ret

; ---------------------------------------------------------------------------
; path_init: */ = the boot volume, 0/ = the folder BOOTX64.EFI is in, and
; the working prefix = */.
; ---------------------------------------------------------------------------
path_init:
        push    rbx
        push    rsi
        sub     rsp, 40
        ; Find the boot volume's entry.
        xor     ebx, ebx
.find:
        mov     rcx, rbx
        call    vol_entry
        jc      .first                  ; none marked: use the first volume
        test    rdx, VOL_BOOT
        jnz     .found
        inc     rbx
        jmp     .find
.first:
        xor     ecx, ecx
        call    vol_entry
        jc      .out
.found:
        mov     rsi, rax                ; RSI = its entry
        mov     ecx, PREFIX_STAR        ; */ = "/" + its name
        call    prefix_addr
        mov     rbx, rax
        mov     byte [rbx], '/'
        lea     rcx, [rbx + 1]
        lea     rdx, [rsi + VOL.Name]
        call    str_copy
        mov     ecx, PREFIX_WORK        ; the working prefix starts there too
        call    prefix_addr
        mov     rcx, rax
        mov     rdx, rbx
        call    str_copy
        mov     ecx, PREFIX_ZERO        ; 0/ = */ + the folder we came from
        call    prefix_addr
        mov     rsi, rax
        mov     rcx, rsi
        mov     rdx, rbx
        call    str_copy
        lea     rcx, [rsi + rax]
        call    fw_boot_folder          ; appends "/EFI/BOOT"
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; @book-begin resolve
; ---------------------------------------------------------------------------
; path_resolve: turn any pathname into a full one.
;   RCX = the pathname typed
;   RDX = where to put the full pathname (PATH_MAX + 1 bytes)
;   R8  = PATH_WILD to allow * and ? in the last name, or 0
;   Returns carry set with ERR_PREFIX_NOT_SET, ERR_BAD_NAME (a character a
;   name can't have, or too long) on failure.
;
; Start from the right place (the top, */, a numbered prefix, or the
; working prefix), then take the names one at a time: "." means "here",
; ".." means "up one folder", anything else goes on the end.
; ---------------------------------------------------------------------------
path_resolve:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rsi, rcx                ; RSI = what's left of the input
        mov     rdi, rdx                ; RDI = the result
        mov     r12, r8                 ; R12 = the wildcard flag

        ; --- Where to start ---------------------------------------------------
        mov     al, [rsi]
        cmp     al, '/'
        je      .from_top
        mov     ah, [rsi + 1]
        cmp     ah, '/'
        jne     .from_work
        cmp     al, '*'
        je      .from_star
        cmp     al, '0'
        jb      .from_work
        cmp     al, '9'
        ja      .from_work
        movzx   ecx, al                 ; a numbered prefix: 0/ to 9/
        sub     ecx, '0'
        add     rsi, 2
        jmp     .from_prefix
.from_star:
        mov     ecx, PREFIX_STAR
        add     rsi, 2
        jmp     .from_prefix
.from_work:
        mov     ecx, PREFIX_WORK
.from_prefix:
        call    prefix_addr
        cmp     byte [rax], 0
        je      .not_set
        mov     rcx, rdi
        mov     rdx, rax
        call    str_copy
        cmp     word [rdi], '/'         ; just "/" (the top): start empty
        jne     .names
.from_top:
        mov     byte [rdi], 0
        cmp     byte [rsi], '/'
        jne     .names
        inc     rsi

        ; --- The names, one at a time ------------------------------------------
.names:
        cmp     byte [rsi], '/'         ; skip any number of /
        jne     .name
        inc     rsi
        jmp     .names
.name:
        cmp     byte [rsi], 0
        je      .done
        mov     rbx, rsi                ; RBX = the start of this name
.name_end:
        mov     al, [rsi]
        test    al, al
        jz      .got_name
        cmp     al, '/'
        je      .got_name
        inc     rsi
        jmp     .name_end
.got_name:
        mov     r13, rsi
        sub     r13, rbx                ; R13 = its length
        cmp     r13, 1
        jne     .not_dot
        cmp     byte [rbx], '.'
        je      .names                  ; "." : stay here
.not_dot:
        cmp     r13, 2
        jne     .check
        cmp     word [rbx], '..'
        jne     .check
        ; ".." : remove the last "/name" from the result (if there is one)
        mov     rcx, rdi
        call    str_len
.up:
        test    rax, rax
        jz      .names                  ; already at the top
        dec     rax
        cmp     byte [rdi + rax], '/'
        jne     .up
        mov     byte [rdi + rax], 0
        jmp     .names

.check:
        ; Characters no name may have (FAT can't store them).
        xor     ecx, ecx
.check_char:
        cmp     rcx, r13
        jae     .append
        mov     al, [rbx + rcx]
        inc     rcx
        cmp     al, ' '
        jb      .bad
        cmp     al, '\'
        je      .bad
        cmp     al, ':'
        je      .bad
        cmp     al, '"'
        je      .bad
        cmp     al, '<'
        je      .bad
        cmp     al, '>'
        je      .bad
        cmp     al, '|'
        je      .bad
        cmp     al, '*'
        je      .wild
        cmp     al, '?'
        jne     .check_char
.wild:
        test    r12, PATH_WILD          ; wildcards only if asked for...
        jz      .bad
        cmp     byte [rsi], 0           ; ...and only in the last name
        jne     .bad
        jmp     .check_char

.append:
        mov     rcx, rdi                ; result + "/" + name: will it fit?
        call    str_len
        lea     rdx, [rax + r13 + 1]
        cmp     rdx, PATH_MAX
        ja      .bad
        mov     byte [rdi + rax], '/'
        lea     rcx, [rdi + rax + 1]
        xor     edx, edx
.copy:
        mov     r8b, [rbx + rdx]
        mov     [rcx + rdx], r8b
        inc     rdx
        cmp     rdx, r13
        jb      .copy
        mov     byte [rcx + rdx], 0
        jmp     .names

.done:
        cmp     byte [rdi], 0           ; nothing at all: the top, "/"
        jne     .real_name
        mov     word [rdi], '/'
        jmp     .ok
.real_name:
        ; Volume names match in any case; write the volume's real name,
        ; so /docs/notes becomes /DOCS/notes. (Same length, so it fits.)
        lea     rbx, [VolNameBuf]
        lea     rcx, [rdi + 1]
.vol_char:
        mov     al, [rcx]
        test    al, al
        jz      .vol_named
        cmp     al, '/'
        je      .vol_named
        mov     [rbx], al
        inc     rbx
        inc     rcx
        jmp     .vol_char
.vol_named:
        mov     byte [rbx], 0
        lea     rcx, [VolNameBuf]
        call    vol_find
        jc      .ok                     ; no such volume: leave it as typed
        lea     rdx, [rax + VOL.Name]
        lea     rcx, [rdi + 1]
.real_char:
        mov     al, [rdx]
        test    al, al
        jz      .ok
        mov     [rcx], al
        inc     rdx
        inc     rcx
        jmp     .real_char
.ok:
        clc
        jmp     .out
.not_set:
        mov     eax, ERR_PREFIX_NOT_SET
        stc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_NAME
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

; @book-begin tofw
; ---------------------------------------------------------------------------
; path_to_fw: RCX = a full pathname, RDX = a buffer for the firmware's
; 16-bit path ((PATH_MAX + 1) * 2 bytes).
;   Returns RAX = the volume's entry, and the buffer holds the rest of the
;   path with \ between names ("\" for the volume's top folder).
;   Carry set: ERR_NO_VOLUME (no such volume, or the path is just "/").
; ---------------------------------------------------------------------------
path_to_fw:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        mov     rdi, rdx
        inc     rsi                     ; past the first /
        lea     rbx, [VolNameBuf]       ; copy the volume's name out
.vol:
        mov     al, [rsi]
        test    al, al
        jz      .vol_end
        cmp     al, '/'
        je      .vol_end
        mov     [rbx], al
        inc     rbx
        inc     rsi
        jmp     .vol
.vol_end:
        mov     byte [rbx], 0
        lea     rcx, [VolNameBuf]
        cmp     byte [rcx], 0
        je      .none                   ; "/": no volume
        call    vol_find
        jc      .out
        mov     rbx, rax                ; RBX = the volume's entry
        ; The rest: / -> \, widened to 16 bits. Nothing left: "\".
        xor     ecx, ecx
        cmp     byte [rsi], 0
        jne     .rest
        mov     word [rdi], '\'
        mov     word [rdi + 2], 0
        jmp     .found
.rest:
        movzx   eax, byte [rsi + rcx]
        cmp     eax, '/'
        jne     .store
        mov     eax, '\'
.store:
        mov     [rdi + rcx*2], ax
        inc     rcx
        test    eax, eax
        jnz     .rest
.found:
        mov     rax, rbx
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
; @book-end

; ---------------------------------------------------------------------------
; path_is_folder: RCX = a full pathname. Carry clear if it's a folder (or a
; volume, or the top "/"); carry set with ERR_PATH_NOT_FOUND or
; ERR_NOT_FOLDER if not.
; ---------------------------------------------------------------------------
path_is_folder:
        push    rbx
        sub     rsp, 48                 ; shadow space + a local (+8 to line up)
        cmp     word [rcx], '/'         ; the top
        je      .yes
        lea     rdx, [FwPath]
        call    path_to_fw
        jc      .missing
        mov     rcx, [rax + VOL.Root]
        lea     rdx, [FwPath]
        mov     r8d, FILE_MODE_READ
        xor     r9d, r9d
        call    fw_open
        jc      .missing
        mov     rbx, rax                ; RBX = the open file or folder
        mov     rcx, rbx
        lea     rdx, [InfoBuf]
        mov     r8d, INFO_MAX
        call    fw_file_info
        setc    byte [rsp + 40]         ; remember whether it failed
        mov     rcx, rbx
        call    fw_close
        cmp     byte [rsp + 40], 0
        jne     .missing
        test    qword [InfoBuf + FILE_INFO.Attribute], FILE_DIRECTORY
        jz      .not_folder
.yes:
        clc
        jmp     .out
.missing:
        mov     eax, ERR_PATH_NOT_FOUND
        stc
        jmp     .out
.not_folder:
        mov     eax, ERR_NOT_FOLDER
        stc
.out:
        lea     rsp, [rsp + 48]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; prefix_get: RCX = a prefix number (0-9, PREFIX_STAR, PREFIX_WORK),
; RDX = a buffer (PATH_MAX + 2). Copies the prefix there with a / on the
; end ("/" stays "/"). Returns RAX = its length. Carry set
; (ERR_PREFIX_NOT_SET) if it isn't set.
; ---------------------------------------------------------------------------
prefix_get:
        push    rbx
        sub     rsp, 32
        cmp     rcx, PREFIX_COUNT
        jae     .not_set
        mov     rbx, rdx
        call    prefix_addr
        cmp     byte [rax], 0
        je      .not_set
        mov     rcx, rbx
        mov     rdx, rax
        call    str_copy
        cmp     rax, 1                  ; "/" is shown as it is
        je      .ok
        mov     word [rbx + rax], '/'   ; add the / (and a new 0)
        inc     rax
.ok:
        clc
        jmp     .out
.not_set:
        mov     eax, ERR_PREFIX_NOT_SET
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; @book-begin setprefix
; ---------------------------------------------------------------------------
; prefix_set: RCX = a prefix number (1-9, or PREFIX_WORK), RDX = a path.
;   For 1-9, the path "/" clears the prefix. Otherwise the path must lead
;   to a folder (for the working prefix, "/" the top is fine too).
;   Carry set: ERR_PREFIX_FIXED for 0/ and */, or the path's own error.
; ---------------------------------------------------------------------------
prefix_set:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rcx                ; RBX = which prefix
        mov     rsi, rdx                ; RSI = the path
        cmp     rbx, PREFIX_ZERO
        je      .fixed
        cmp     rbx, PREFIX_STAR
        je      .fixed
        cmp     rbx, PREFIX_WORK
        ja      .fixed
        cmp     rbx, PREFIX_WORK
        je      .resolve
        cmp     word [rsi], '/'         ; a numbered prefix set to "/": clear it
        jne     .resolve
        mov     rcx, rbx
        call    prefix_addr
        mov     byte [rax], 0
        clc
        jmp     .out
.resolve:
        mov     rcx, rsi
        lea     rdx, [NewPrefix]
        xor     r8d, r8d
        call    path_resolve
        jc      .out
        lea     rcx, [NewPrefix]
        call    path_is_folder
        jc      .out
        mov     rcx, rbx
        call    prefix_addr
        mov     rcx, rax
        lea     rdx, [NewPrefix]
        call    str_copy
        clc
        jmp     .out
.fixed:
        mov     eax, ERR_PREFIX_FIXED
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret
; @book-end

section '.data' data readable writeable

Prefixes        rb      PREFIX_COUNT * (PATH_MAX + 1)   ; all empty at first
NewPrefix       rb      PATH_MAX + 1
VolNameBuf      rb      PATH_MAX + 1
FwPath          rw      PATH_MAX + 1
INFO_MAX        = 1024
InfoBuf         rb      INFO_MAX

section '.text' code executable readable

; ---------------------------------------------------------------------------
; prefix_rename_volume: RCX = a volume's old name, RDX = its new name.
; Every prefix that starts /OLDNAME (followed by / or the end) is changed
; to start /NEWNAME instead.
; ---------------------------------------------------------------------------
prefix_rename_volume:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rsi, rcx                ; RSI = old name
        mov     rdi, rdx                ; RDI = new name
        mov     rcx, rsi
        call    str_len
        mov     r12, rax                ; R12 = old name's length
        xor     ebx, ebx
.prefix:
        cmp     ebx, PREFIX_COUNT
        jae     .done
        mov     ecx, ebx
        call    prefix_addr
        mov     r13, rax                ; R13 = this prefix
        cmp     byte [r13], '/'
        jne     .next
        xor     ecx, ecx                ; does it start /OLDNAME?
.cmp:
        cmp     rcx, r12
        jae     .matched
        mov     al, [r13 + rcx + 1]
        cmp     al, [rsi + rcx]
        jne     .next
        inc     rcx
        jmp     .cmp
.matched:
        mov     al, [r13 + r12 + 1]     ; ...followed by / or the end?
        test    al, al
        jz      .rewrite
        cmp     al, '/'
        jne     .next
.rewrite:
        ; NewPrefix = "/" + new name + the rest; then copy it back.
        mov     byte [NewPrefix], '/'
        lea     rcx, [NewPrefix + 1]
        mov     rdx, rdi
        call    str_copy
        lea     rcx, [NewPrefix + 1 + rax]
        lea     rdx, [r13 + r12 + 1]
        call    str_copy
        mov     rcx, r13
        lea     rdx, [NewPrefix]
        call    str_copy
.next:
        inc     ebx
        jmp     .prefix
.done:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
