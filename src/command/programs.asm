; ===========================================================================
; SP-DOS - command\programs.asm
;
; Chapter 17: running programs from the command line.
;
; When the first word isn't a built-in command, COMMAND looks for a
; program with that name: NAME.SPX in the working prefix, then in each
; folder listed in PATH (separated by ;). A word with a / in it is a
; pathname, and only that place is tried. The first one found is run with
; DOS_EXEC, which passes it the rest of the line.
;
; -name runs a file whatever its name: "-HELLO" finds HELLO.SPX the same
; way, but "-/DOCS/TOOL.BIN" runs TOOL.BIN too (if it's really a program),
; and a built-in command's name can't get in the way.
;
; Batch files join the search in chapter 19: NAME.SPX, then NAME.BAT.
; After the book, procedures do too: NAME.SPP, which SPP.SPX runs.
; ===========================================================================

section '.text' code executable readable

; @book-begin search
; ---------------------------------------------------------------------------
; cmd_program: RCX = the first word, RDX = the rest of the line.
;   Carry clear if a program was found (and run, or its error shown);
;   carry set if there's no such program.
; ---------------------------------------------------------------------------
cmd_program:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx                ; RSI = the name
        mov     r12, rdx                ; R12 = the rest of the line
        xor     ebx, ebx                ; RBX = 1 for -name
        cmp     byte [rsi], '-'
        jne     .named
        inc     rsi
        mov     ebx, 1
        cmp     byte [rsi], 0
        je      .none                   ; just "-"
.named:
        ; First the name as it is: a pathname, or a partial one (that is,
        ; from the working prefix).
        lea     rcx, [ProgTry]
        mov     rdx, rsi
        call    str_copy
        lea     rcx, [ProgTry]
        mov     rdx, r12
        mov     r8, rbx
        call    prog_try
        jnc     .out
        mov     rcx, rsi                ; a / in it: that was the only place
.slash:
        mov     al, [rcx]
        inc     rcx
        cmp     al, '/'
        je      .none
        test    al, al
        jnz     .slash

        ; Then each folder in PATH.
        dos     DOS_GETENV, addr n_path
        jc      .none
        mov     rdi, rax                ; RDI = where we are in PATH
.folder:
        mov     al, [rdi]
        test    al, al
        jz      .none                   ; no folders left
        inc     rdi
        cmp     al, ';'
        je      .folder
        cmp     al, ' '
        je      .folder
        dec     rdi
        lea     rcx, [ProgTry]          ; copy the folder's name
        lea     rdx, [ProgTry + PATH_MAX - 16]
.copy:
        mov     al, [rdi]
        test    al, al
        jz      .copied
        cmp     al, ';'
        je      .copied
        inc     rdi
        cmp     rcx, rdx
        jae     .copy                   ; (too long: the rest is dropped)
        mov     [rcx], al
        inc     rcx
        jmp     .copy
.copied:
        cmp     byte [rcx - 1], ' '     ; no spaces on the end
        jne     .trimmed
        dec     rcx
        jmp     .copied
.trimmed:
        cmp     byte [rcx - 1], '/'     ; then a / and the name
        je      .add_name
        mov     byte [rcx], '/'
        inc     rcx
.add_name:
        mov     rdx, rsi
        call    str_copy
        lea     rcx, [ProgTry]
        mov     rdx, r12
        mov     r8, rbx
        call    prog_try
        jnc     .out
        jmp     .folder

.none:
        test    ebx, ebx                ; for -name, say so here;
        jz      .unknown                ; otherwise it's an unknown command
        mov     ecx, ERR_NOT_FOUND
        mov     rdx, rsi
        call    cmd_error
        clc
        jmp     .out
.unknown:
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin try
; ---------------------------------------------------------------------------
; prog_try: is there a program or batch file here? If so, run it.
;   RCX = a pathname to try (in a buffer with room to add ".SPX")
;   RDX = the command line to give it
;   R8  = 1 to accept any extension (for -name), 0 for .SPX, .BAT and .SPP
;   Carry set if there's nothing to run there.
; With no extension, NAME.SPX is tried, then NAME.BAT (chapter 19), then
; NAME.SPP.
; ---------------------------------------------------------------------------
prog_try:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, rcx
        mov     rdi, rdx
        mov     rbx, r8

        ; Find the last name's extension: the last . after the last /.
        xor     edx, edx                ; RDX = the extension, if any
        mov     rcx, rsi
.scan:
        mov     al, [rcx]
        test    al, al
        jz      .scanned
        cmp     al, '/'
        jne     .not_slash
        xor     edx, edx
.not_slash:
        cmp     al, '.'
        jne     .next
        mov     rdx, rcx
.next:
        inc     rcx
        jmp     .scan
.scanned:
        test    rdx, rdx
        jnz     .has_ext
        mov     r12, rcx                ; R12 = the end of the name
        lea     rdx, [w_spx]            ; none: NAME.SPX...
        call    str_copy
        call    .exists
        jnc     .program
        mov     rcx, r12                ; ...then NAME.BAT
        lea     rdx, [w_bat]
        call    str_copy
        call    .exists
        jnc     .batch
        mov     rcx, r12                ; ...then NAME.SPP
        lea     rdx, [w_spp]
        call    str_copy
        call    .exists
        jnc     .procedure
        jmp     .nothing
.has_ext:
        mov     r12, rdx                ; R12 = the extension
        mov     rcx, r12
        lea     rdx, [w_spp]
        call    str_compare
        test    eax, eax
        jz      .spp_ext
        mov     rcx, r12
        lea     rdx, [w_bat]
        call    str_compare
        test    eax, eax
        jz      .bat_ext
        mov     rcx, r12
        lea     rdx, [w_spx]
        call    str_compare
        test    eax, eax
        jz      .spx_ext
        test    rbx, rbx
        jz      .nothing                ; another extension: only for -name
.spx_ext:
        call    .exists
        jc      .nothing
.program:
        dos     DOS_EXEC, rsi, rdi      ; run it
        jc      .error
        mov     [LastResult], rax       ; its exit code (for IF RESULT)
        clc
        jmp     .out
.spp_ext:
        call    .exists
        jc      .nothing
.procedure:                             ; SPP "pathname" the rest of the line
        mov     byte [ProcLine], '"'
        lea     rcx, [ProcLine + 1]
        mov     rdx, rsi
        call    str_copy
        lea     rcx, [ProcLine + 1]
        mov     word [rcx + rax], '" '
        lea     rcx, [rcx + rax + 2]
        mov     rdx, rdi
        call    str_copy
        dos     DOS_EXEC, addr t_spp, addr ProcLine
        jc      .error
        mov     [LastResult], rax
        clc
        jmp     .out
.bat_ext:
        call    .exists
        jc      .nothing
.batch:
        mov     rcx, rsi                ; a batch file: start it; COMMAND's
        mov     rdx, rdi                ; main loop reads its lines
        movzx   r8d, byte [BatchNest]
        call    batch_start
        jc      .error
        clc
        jmp     .out
.error:
        mov     rcx, rax                ; found, but it couldn't be run
        mov     rdx, rsi
        call    cmd_error
        clc
        jmp     .out
.nothing:
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; .exists: carry clear if RSI names a file (not a folder).
.exists:
        sub     rsp, 40
        dos     DOS_FILEINFO, rsi, addr ProgInfo
        jc      .exists_out
        test    qword [ProgInfo + FI.Attr], FILE_DIRECTORY
        jz      .exists_out             ; (TEST clears the carry flag)
        stc
.exists_out:
        lea     rsp, [rsp + 40]
        ret
; @book-end

section '.data' data readable writeable

ProgTry         rb      PATH_MAX + LINE_MAX + 8
ProcLine:       rb      PATH_MAX + 2 * LINE_MAX + 16
ProgInfo        rb      FI_SIZE
LastResult      dq      0               ; the last program's exit code
w_spx           db      '.SPX', 0
w_spp           db      '.SPP', 0
t_spp           db      '0/SPP.SPX', 0
