; ===========================================================================
; SP-DOS - kernel\stdio.asm
;
; Chapter 16: standard input and output, and redirection.
;
; Everything a program prints with DOS_PUTS, DOS_PUTC, DOS_PUTDEC and
; DOS_PUTHEX goes to handle 1, "standard output". Normally that's the
; screen; while a command's output is redirected (COMMAND > FILE), it's a
; file. Lines typed with DOS_READLINE come from handle 0, "standard input",
; normally the keyboard. Error messages go to handle 2 (DOS_EPUTS), which
; stays on the screen, so they're seen even when output goes to a file.
; (A program can redirect it too, with DOS_REDIRECT, to read the messages of
; another program it runs. EDIT does that to FASM.)
;
; Redirecting is just copying a file handle's entry into handle 0, 1 or 2,
; after saving what was there; restoring puts the saved entry back.
;
;   std_redirect    make handle 0, 1 or 2 a file      (DOS_REDIRECT)
;   std_restore     put it back                       (DOS_RESTORE)
;   dos_puts ...    print, to the screen or the file
;   dos_readline    read a line, from the keyboard or the file
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; std_kind: RCX = 0, 1 or 2. Returns RAX = that handle's entry, and the
; zero flag clear if it's a file (not the console).
; ---------------------------------------------------------------------------
std_kind:
        imul    rax, rcx, H_SIZE
        lea     rdx, [FileHandles]
        add     rax, rdx
        cmp     qword [rax + H.Kind], KIND_FILE
        jne     .console
        or      edx, 1                  ; (clear the zero flag)
        ret
.console:
        cmp     eax, eax                ; (set the zero flag)
        ret

; @book-begin redirect
; ---------------------------------------------------------------------------
; std_redirect: RCX = 0, 1 or 2, RDX = a handle from DOS_OPEN or DOS_CREATE.
; From now on, handle RCX is that file; handle RDX is free again.
; ---------------------------------------------------------------------------
std_redirect:
        cmp     rcx, 2
        ja      .bad
        push    rcx
        mov     rcx, rdx
        call    handle_addr             ; RAX = the file's entry
        pop     rcx
        jc      .out
        mov     r8, rax
        imul    r9, rcx, H_SIZE
        lea     rdx, [FileHandles]
        add     r9, rdx                 ; R9 = the standard handle's entry
        imul    r10, rcx, H_SIZE
        lea     rdx, [SavedStd]
        add     r10, rdx                ; R10 = where to save it
        mov     rax, [r9 + H.Kind]      ; save what's there now
        mov     [r10 + H.Kind], rax
        mov     rax, [r9 + H.File]
        mov     [r10 + H.File], rax
        mov     rax, [r8 + H.Kind]      ; the file takes its place
        mov     [r9 + H.Kind], rax
        mov     rax, [r8 + H.File]
        mov     [r9 + H.File], rax
        mov     qword [r8 + H.Kind], KIND_FREE
        clc
.out:
        ret
.bad:
        mov     eax, ERR_BAD_HANDLE
        stc
        ret

; ---------------------------------------------------------------------------
; std_restore: RCX = 0, 1 or 2. Close the file it was redirected to (if any)
; and give it back what it was before.
; ---------------------------------------------------------------------------
std_restore:
        push    rbx
        push    rsi
        sub     rsp, 40
        cmp     rcx, 2
        ja      .done
        mov     rsi, rcx
        call    std_kind
        mov     rbx, rax                ; RBX = the standard handle's entry
        jz      .put_back               ; not a file: nothing to close
        mov     rcx, [rbx + H.File]
        call    fw_close
.put_back:
        imul    rax, rsi, H_SIZE
        lea     rdx, [SavedStd]
        add     rax, rdx
        mov     rcx, [rax + H.Kind]
        test    rcx, rcx
        jnz     .saved
        mov     ecx, KIND_CONSOLE       ; nothing saved: the console
.saved:
        mov     [rbx + H.Kind], rcx
        mov     rcx, [rax + H.File]
        mov     [rbx + H.File], rcx
        mov     qword [rax + H.Kind], 0
.done:
        clc
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret
; @book-end

; @book-begin outtext
; ---------------------------------------------------------------------------
; out_text: RCX = a string, RDX = a handle (1 or 2). Print it on the screen,
; or, if that handle is a file, write it there, with each line feed turned
; into carriage return + line feed, the way text files end their lines.
; ---------------------------------------------------------------------------
out_text:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rsi, rcx
        mov     rbx, rdx
        mov     rcx, rbx
        call    std_kind
        jnz     .file
        mov     rcx, rsi
        call    con_puts                ; the screen
        jmp     .out
.file:
        lea     rdi, [OutBuf]           ; copy into OutBuf, adding the 13s
        xor     ecx, ecx
.next:
        mov     al, [rsi]
        test    al, al
        jz      .flush
        inc     rsi
        cmp     al, 10
        jne     .store
        mov     byte [rdi + rcx], 13
        inc     ecx
.store:
        mov     [rdi + rcx], al
        inc     ecx
        cmp     ecx, OUTBUF_SIZE - 2
        jb      .next
        push    rsi
        sub     rsp, 8
        mov     r8, rcx                 ; buffer full: write it out
        mov     rcx, rbx
        mov     rdx, rdi
        call    file_write
        add     rsp, 8
        pop     rsi
        xor     ecx, ecx
        jmp     .next
.flush:
        test    ecx, ecx
        jz      .out
        mov     r8, rcx
        mov     rcx, rbx
        mov     rdx, rdi
        call    file_write
.out:
        clc
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; The SP-DOS print calls, now through standard output.
; ---------------------------------------------------------------------------
dos_puts:                               ; DOS_PUTS: RCX = a string
        sub     rsp, 40
        mov     edx, STDOUT
        call    out_text
        add     rsp, 40
        clc
        ret

dos_eputs:                              ; DOS_EPUTS: RCX = a string, to handle 2
        sub     rsp, 40
        mov     edx, STDERR
        call    out_text
        add     rsp, 40
        clc
        ret

dos_putc:                               ; DOS_PUTC: CL = a character
        sub     rsp, 40 + 16
        mov     [rsp + 40], cl
        mov     byte [rsp + 41], 0
        lea     rcx, [rsp + 40]
        mov     edx, STDOUT
        call    out_text
        add     rsp, 40 + 16
        clc
        ret

dos_putdec:                             ; DOS_PUTDEC: RCX = number, RDX = commas
        sub     rsp, 40 + 32
        mov     r8, rdx
        lea     rdx, [rsp + 40]
        call    num_to_dec
        lea     rcx, [rsp + 40]
        mov     edx, STDOUT
        call    out_text
        add     rsp, 40 + 32
        clc
        ret

dos_puthex:                             ; DOS_PUTHEX: RCX = number, RDX = digits
        sub     rsp, 40 + 32
        lea     r8, [rsp + 40]
        mov     byte [r8 + rdx], 0
        lea     r9, [rdx - 1]
.digit:
        mov     eax, ecx
        and     eax, 0x0F
        cmp     eax, 10
        jb      .decimal
        add     eax, 'A' - '0' - 10
.decimal:
        add     eax, '0'
        mov     [r8 + r9], al
        shr     rcx, 4
        dec     r9
        jns     .digit
        mov     rcx, r8
        mov     edx, STDOUT
        call    out_text
        add     rsp, 40 + 32
        clc
        ret

; @book-begin readline
; ---------------------------------------------------------------------------
; dos_readline: DOS_READLINE, RCX = buffer, RDX = most characters.
; From the keyboard: the line editor. From a file: one line of the file,
; read a byte at a time up to its line feed (carriage returns are dropped).
; Returns RAX = the length; at the end of a file, carry set with
; ERR_END_OF_FILE.
; ---------------------------------------------------------------------------
dos_readline:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48
        mov     rsi, rcx
        mov     rdi, rdx
        xor     ecx, ecx
        call    std_kind
        jnz     .file
        mov     rcx, rsi
        mov     rdx, rdi
        call    con_readline
        cmp     rax, -1                 ; Ctrl-Z: no more input
        je      .ctrl_z
        clc
        jmp     .out
.ctrl_z:
        mov     eax, ERR_END_OF_FILE
        stc
        jmp     .out
.file:
        xor     ebx, ebx                ; RBX = characters so far
.byte:
        mov     ecx, STDIN
        lea     rdx, [rsp + 40]
        mov     r8d, 1
        call    file_read
        jc      .end
        test    rax, rax
        jz      .end                    ; the end of the file
        mov     al, [rsp + 40]
        cmp     al, 10
        je      .line
        cmp     al, 13
        je      .byte
        cmp     rbx, rdi
        jae     .byte                   ; (too long: the rest is dropped)
        mov     [rsi + rbx], al
        inc     rbx
        jmp     .byte
.end:
        test    rbx, rbx                ; a last line with no line feed
        jnz     .line
        mov     byte [rsi], 0
        mov     eax, ERR_END_OF_FILE
        stc
        jmp     .out
.line:
        mov     byte [rsi + rbx], 0
        mov     rax, rbx
        clc
.out:
        lea     rsp, [rsp + 48]
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; std_is_console: DOS_ISCONSOLE (chapter 18). RCX = a handle.
; Returns RAX = 1 if it's the keyboard or the screen, 0 if it's a file.
; MORE uses it to stop at each screenful only when it's really on screen.
; ---------------------------------------------------------------------------
std_is_console:
        call    handle_addr             ; (carry set: not an open handle)
        jc      .out
        cmp     qword [rax + H.Kind], KIND_CONSOLE
        sete    al
        movzx   eax, al
        clc
.out:
        ret

section '.data' data readable writeable

SavedStd        rb      3 * H_SIZE      ; handles 0 to 2, while redirected
OUTBUF_SIZE     = 512
OutBuf          rb      OUTBUF_SIZE
