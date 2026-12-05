; ===========================================================================
; SP-DOS - command\volumes.asm
;
; Chapter 12: the PREFIX and ONLINE commands.
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; designator: RCX = a word. If it is exactly a prefix designator ("*/" or
; one digit and "/"), returns RAX = the prefix number (PREFIX_STAR or
; 0-9); otherwise carry set.
; ---------------------------------------------------------------------------
designator:
        cmp     byte [rcx + 1], '/'
        jne     .no
        cmp     byte [rcx + 2], 0
        jne     .no
        movzx   eax, byte [rcx]
        cmp     eax, '*'
        je      .star
        sub     eax, '0'
        cmp     eax, 9
        ja      .no
        clc
        ret
.star:
        mov     eax, PREFIX_STAR
        clc
        ret
.no:
        stc
        ret

; @book-begin prefix
; ---------------------------------------------------------------------------
; PREFIX               show the working prefix
; PREFIX path          move the working prefix (path can be 2/, */, .. ...)
; PREFIX n/ path       store a numbered prefix; PREFIX n/ / clears it
;
; One word after PREFIX moves the working prefix; two words store a
; numbered prefix. "PREFIX 2/" isn't a special case: 2/ is just a path.
; ---------------------------------------------------------------------------
cmd_prefix:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, rdx                ; RBX = the words
        cmp     rcx, 2
        jb      .show
        je      .move

        ; Two words: a designator and a path.
        mov     rsi, [rbx + 8]          ; RSI = the designator
        mov     rdi, [rbx + 16]         ; RDI = the path
        mov     rcx, rsi
        call    designator
        jc      .not_designator
        dos     DOS_SETPREFIX, rax, rdi ; (*/ and 0/ refuse: ERR_PREFIX_FIXED)
        jnc     .out
        mov     rcx, rax
        mov     rdx, rsi                ; name the prefix in the message...
        cmp     ecx, ERR_PREFIX_FIXED
        je      .error
        mov     rdx, rdi                ; ...or the path
.error:
        call    cmd_error
        jmp     .out
.not_designator:
        mov     ecx, ERR_BAD_NAME
        mov     rdx, rsi
        call    cmd_error
        jmp     .out

.move:
        mov     rsi, [rbx + 8]
        dos     DOS_SETPREFIX, PREFIX_WORK, rsi
        jnc     .out
        mov     rcx, rax
        mov     rdx, rsi
        call    cmd_error
        jmp     .out

.show:
        dos     DOS_GETPREFIX, PREFIX_WORK, addr PrefixText
        dos     DOS_PUTS, addr PrefixText
        dos     DOS_PUTC, 10
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin online
; ---------------------------------------------------------------------------
; ONLINE: look for volumes again, then list every volume and every prefix
; that is set.
; ---------------------------------------------------------------------------
cmd_online:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        dos     DOS_CONNECT
        dos     DOS_PUTS, addr t_volumes
        xor     ebx, ebx                ; RBX = which volume
.volume:
        dos     DOS_VOLUME, rbx
        jc      .prefixes
        mov     rsi, rax                ; RSI = its entry (name first)
        mov     rdi, rdx                ; RDI = its flags
        dos     DOS_PUTS, addr t_indent2
        dos     DOS_PUTC, '/'
        dos     DOS_PUTS, rsi
        dos     DOS_PUTC, '/'
        mov     rcx, rsi                ; pad to line the columns up
        call    str_len
        mov     r12, 16
        sub     r12, rax
.pad:
        dos     DOS_PUTC, ' '
        dec     r12
        jg      .pad
        lea     rcx, [t_blank]
        test    rdi, VOL_BOOT
        jz      .mark
        lea     rcx, [t_boot]
.mark:
        dos     DOS_PUTS, rcx
        dos     DOS_VOLSPACE, rbx       ; RAX = size, RDX = free
        jc      .next
        mov     rsi, rax
        shr     rdx, 20
        dos     DOS_PUTDEC, rdx, 1
        dos     DOS_PUTS, addr t_mbfreeof
        shr     rsi, 20
        dos     DOS_PUTDEC, rsi, 1
        dos     DOS_PUTS, addr t_mb
.next:
        dos     DOS_PUTC, 10
        inc     rbx
        jmp     .volume

.prefixes:
        dos     DOS_PUTS, addr t_prefixes
        dos     DOS_PUTS, addr t_working
        dos     DOS_GETPREFIX, PREFIX_WORK, addr PrefixText
        dos     DOS_PUTS, addr PrefixText
        dos     DOS_PUTC, 10
        dos     DOS_PUTS, addr t_star
        dos     DOS_GETPREFIX, PREFIX_STAR, addr PrefixText
        dos     DOS_PUTS, addr PrefixText
        dos     DOS_PUTC, 10
        xor     ebx, ebx                ; 0/ to 9/, the ones that are set
.numbered:
        dos     DOS_GETPREFIX, rbx, addr PrefixText
        jc      .unset
        dos     DOS_PUTS, addr t_indent2
        lea     ecx, [ebx + '0']
        dos     DOS_PUTC, rcx
        dos     DOS_PUTS, addr t_slashpad
        dos     DOS_PUTS, addr PrefixText
        dos     DOS_PUTC, 10
.unset:
        inc     ebx
        cmp     ebx, 9
        jbe     .numbered
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

section '.data' data readable writeable

PrefixText      rb      PATH_MAX + 2

n_online   db 'ONLINE', 0
n_prefix   db 'PREFIX', 0
s_online   db 'List the volumes and the prefixes', 0
s_prefix   db 'Show or change the working prefix, or store a prefix', 0
h_online   db 'ONLINE', 10
           db '  Looks for volumes, then lists every volume with its free space,', 10
           db '  and every prefix that is set.', 10, 0
h_prefix   db 'PREFIX [path]   or   PREFIX n/ path', 10
           db '  PREFIX alone shows the working prefix (the one on the prompt).', 10
           db '  PREFIX path moves it: a full pathname (/DATADISK/NOTES), a name', 10
           db '  inside it (NOTES), .. for the folder above, / for the top, or a', 10
           db '  stored prefix: */ the boot volume, 0/ the running program''s', 10
           db '  folder, 1/ to 9/ your own.', 10
           db '  PREFIX n/ path stores prefix n (1 to 9); PREFIX n/ / clears it.', 10
           db '  Examples: PREFIX 1/ /SYSTEM/DATA    PREFIX 1/', 10, 0

t_volumes  db 'VOLUMES', 10, 0
t_prefixes db 10, 'PREFIXES', 10, 0
t_indent2  db '  ', 0
t_blank    db '               ', 0
t_boot     db 'boot volume    ', 0
t_mbfreeof db ' MB free of ', 0
t_mb       db ' MB', 0
t_working  db '  working  ', 0
t_star     db '  */       ', 0
t_slashpad db '/       ', 0
