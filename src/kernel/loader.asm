; ===========================================================================
; SP-DOS - kernel\loader.asm
;
; Chapter 17: loading and running programs.
;
; DOS_EXEC runs an .SPX file (see include\spx.inc). It
;
;   1. makes the pathname full and reads the file's size
;   2. checks the 32-byte header
;   3. asks the firmware for pages marked as code, clears them, and reads
;      the whole file in
;   4. writes the SP-DOS call entry's address into the header
;   5. sets 0/ to the program's folder (keeping the old 0/ to put back)
;   6. calls the program, with RCX = its command line and RDX = its name
;
; When the program returns (or calls DOS_EXIT), the kernel puts 0/ back,
; closes any files the program left open, frees any memory it left
; allocated, and gives its pages back to the firmware. That's why every
; handle and memory block records the program that owns it.
;
; Programs can run programs: COMMAND runs HELLO, which could run another.
; ProgLevel counts how deep we are (0 = only SP-DOS itself), and each
; level has a record in ProgTable.
;
;   prog_exec       load and run a program      (DOS_EXEC)
;   prog_exit       end the running program     (DOS_EXIT)
; ===========================================================================

PROG_MAX        = 8                     ; programs inside programs, at most

; One record per level.
PR.Pages        = 0                     ; where the program is in memory
PR.Count        = 8                     ; how many 4 KB pages
PR.Rsp          = 16                    ; RSP just before the program was called
PR.Zero         = 24                    ; 0/ as it was before (PATH_MAX + 1)
PR.Path         = 24 + 256              ; the program's full pathname
PR.Tail         = 24 + 512              ; its command line (LINE_MAX + 2)
PR_SIZE         = 24 + 512 + 256

section '.text' code executable readable

; @book-begin exec
; ---------------------------------------------------------------------------
; prog_exec: RCX = a program's pathname, RDX = its command line (or 0).
;   Returns RAX = the program's exit code, once it has ended. Carry set
;   with an error if it couldn't be run: ERR_NOT_FOUND, ERR_BAD_PROGRAM,
;   ERR_NO_MEMORY, ERR_TOO_DEEP...
; ---------------------------------------------------------------------------
prog_exec:
        push    rbx
        push    rbp
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 40                 ; 8 pushes + 40: RSP lined up on 16
        mov     rsi, rcx                ; RSI = the pathname
        mov     rdi, rdx                ; RDI = the command line

        mov     rax, [ProgLevel]
        cmp     rax, PROG_MAX
        jb      .room
        mov     eax, ERR_TOO_DEEP
        jmp     .fail
.room:
        lea     rbx, [rax + 1]          ; RBX = the record for the new level
        imul    rbx, rbx, PR_SIZE
        lea     rcx, [ProgTable]
        add     rbx, rcx

        ; 1. The full pathname, the command line, and the file's size.
        mov     rcx, rsi
        lea     rdx, [rbx + PR.Path]
        xor     r8d, r8d
        call    path_resolve
        jc      .fail
        lea     rcx, [rbx + PR.Tail]
        mov     byte [rcx], 0
        test    rdi, rdi
        jz      .tail_done
        xor     eax, eax
.tail:
        mov     dl, [rdi + rax]
        mov     [rcx + rax], dl
        test    dl, dl
        jz      .tail_done
        inc     eax
        cmp     eax, LINE_MAX
        jb      .tail
        mov     byte [rcx + rax], 0     ; (too long: cut short)
.tail_done:
        lea     rcx, [rbx + PR.Path]
        lea     rdx, [LoadInfo]
        call    file_info
        jc      .fail
        test    qword [LoadInfo + FI.Attr], FILE_DIRECTORY
        jz      .is_file
        mov     eax, ERR_IS_FOLDER
        jmp     .fail
.is_file:
        mov     r12, qword [LoadInfo + FI.Size]       ; R12 = the file's size
        lea     rcx, [rbx + PR.Path]
        mov     edx, OPEN_READ
        call    file_open
        jc      .fail
        mov     r13, rax                ; R13 = its handle

        ; 2. Check the header.
        mov     rcx, r13
        lea     rdx, [LoadHeader]
        mov     r8d, SPX_HDR_SIZE
        call    file_read
        jc      .close_fail
        cmp     rax, SPX_HDR_SIZE
        jne     .not_program
        cmp     dword [LoadHeader + SPX.Signature], SPX_SIGNATURE
        jne     .not_program
        cmp     dword [LoadHeader + SPX.HeaderSize], SPX_HDR_SIZE
        jne     .not_program
        mov     rax, qword [LoadHeader + SPX.Entry]
        cmp     rax, SPX_HDR_SIZE       ; the start must be inside the file,
        jb      .not_program            ; after the header
        cmp     rax, r12
        jae     .not_program
        mov     r14, qword [LoadHeader + SPX.MemSize] ; R14 = the memory it needs:
        cmp     r14, r12                ; at least the whole file
        jae     .big_enough
        mov     r14, r12
.big_enough:
        cmp     r14, SPX_MEM_MAX
        jbe     .size_ok
        mov     eax, ERR_NO_MEMORY
        jmp     .close_fail

        ; 3. Pages marked as code, cleared, with the file read into them.
.size_ok:
        lea     r15, [r14 + PAGE_SIZE - 1]
        shr     r15, 12                 ; R15 = pages
        mov     rcx, r15
        call    fw_alloc_code
        jc      .close_fail
        mov     rbp, rax                ; RBP = where the program goes
        mov     rdi, rbp
        mov     rcx, r15
        shl     rcx, 12
        xor     eax, eax
        rep     stosb                   ; all zeros to start with
        mov     rcx, r13
        xor     edx, edx
        xor     r8d, r8d
        call    file_seek               ; back to the start of the file
        mov     rcx, r13
        mov     rdx, rbp
        mov     r8, r12
        call    file_read               ; the whole file at once
        jc      .free_fail
        cmp     rax, r12
        je      .loaded
        mov     eax, ERR_BAD_PROGRAM
.free_fail:
        mov     r12, rax
        mov     rcx, rbp
        mov     rdx, r15
        call    fw_free_pages
        mov     rax, r12
        jmp     .close_fail
.loaded:
        mov     rcx, r13
        call    file_close

        ; 4. Tell the program where SP-DOS is.
        lea     rax, [dos_call]
        mov     [rbp + SPX.DosCall], rax
        mov     [rbx + PR.Pages], rbp
        mov     [rbx + PR.Count], r15

        ; 5. 0/ becomes the program's folder: its pathname up to the last /.
        mov     ecx, PREFIX_ZERO
        call    prefix_addr
        mov     r12, rax                ; R12 = where 0/ is kept
        lea     rcx, [rbx + PR.Zero]
        mov     rdx, r12
        call    str_copy                ; keep the old one
        mov     rcx, r12
        lea     rdx, [rbx + PR.Path]
        call    str_copy
        mov     rcx, r12                ; RCX = after the last / so far
.find_slash:
        mov     al, [r12]
        test    al, al
        jz      .cut
        inc     r12
        cmp     al, '/'
        jne     .find_slash
        lea     rcx, [r12 - 1]
        jmp     .find_slash
.cut:
        mov     byte [rcx], 0

        ; 6. Run it.
        inc     qword [ProgLevel]
        mov     rax, [rbp + SPX.Entry]
        add     rax, rbp
        mov     [rbx + PR.Rsp], rsp     ; for DOS_EXIT
        lea     rcx, [rbx + PR.Tail]
        lea     rdx, [rbx + PR.Path]
        call    rax

; The program has ended: by returning, or through DOS_EXIT, which puts RSP
; back as it was here and jumps in. Either way RAX = the exit code, and
; only RSP can be trusted, so the record is found again from ProgLevel.
.ended:
        cld
        mov     r12, rax                ; R12 = the exit code
        mov     rbx, [ProgLevel]
        imul    rbx, rbx, PR_SIZE
        lea     rcx, [ProgTable]
        add     rbx, rcx
        mov     ecx, PREFIX_ZERO        ; 0/ back as it was
        call    prefix_addr
        mov     rcx, rax
        lea     rdx, [rbx + PR.Zero]
        call    str_copy
        mov     rcx, [ProgLevel]        ; tidy up after it
        call    files_close_owned
        mov     rcx, [ProgLevel]
        call    mem_free_owned
        mov     rcx, [ProgLevel]
        call    low_free_owned
        mov     rcx, [rbx + PR.Pages]
        mov     rdx, [rbx + PR.Count]
        call    fw_free_pages
        dec     qword [ProgLevel]
        mov     rax, r12
        clc
        jmp     .out

.not_program:
        mov     eax, ERR_BAD_PROGRAM
.close_fail:
        mov     r12, rax
        mov     rcx, r13
        call    file_close
        mov     rax, r12
.fail:
        stc
.out:
        lea     rsp, [rsp + 40]         ; (LEA keeps the carry flag)
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbp
        pop     rbx
        ret
; @book-end

; @book-begin exit
; ---------------------------------------------------------------------------
; prog_exit: RCX = an exit code. End the running program now, from however
; deep inside it we are: put RSP back to where prog_exec called the
; program, and carry on as if the program had returned.
; ---------------------------------------------------------------------------
prog_exit:
        mov     rax, [ProgLevel]
        test    rax, rax
        jz      .none                   ; no program is running
        imul    rax, rax, PR_SIZE
        lea     rdx, [ProgTable]
        mov     rsp, [rdx + rax + PR.Rsp]
        mov     rax, rcx
        jmp     prog_exec.ended
.none:
        mov     eax, ERR_BAD_FUNCTION
        stc
        ret
; @book-end

section '.data' data readable writeable

ProgLevel       dq      0               ; 0 = no program running
ProgTable       rb      (PROG_MAX + 1) * PR_SIZE
LoadHeader      rb      SPX_HDR_SIZE
LoadInfo        rb      FI_SIZE
