; ===========================================================================
; SP-DOS - programs\lib\proglib.asm
;
; Chapter 18: routines the loadable commands share. Each program includes
; this file (and lib\string.asm), so each gets its own copy.
;
;   arg_next        take the next word from the command line
;   arg_option      is a word an option such as -V? Which letter?
;   rd_init         get a line reader ready on a handle
;   rd_line         read one line through the reader's 4 KB buffer
;   show_error      print "File not found: NAME" on the screen (handle 2)
;   bad_option      print "Unknown option: -X" the same way
; ===========================================================================

; A line reader: a handle, and a buffer that's filled 4 KB at a time, so
; there's one firmware read per 4 KB rather than one per byte.
RD.Handle       = 0                     ; the file (or 0, standard input)
RD.Pos          = 8                     ; the next byte to hand out
RD.Len          = 16                    ; how many bytes the buffer holds
RD.Buf          = 24
RD_BUF          = 4096
RD_SIZE         = RD.Buf + RD_BUF

; @book-begin args
; ---------------------------------------------------------------------------
; arg_next: RCX = where we are in the command line, RDX = a buffer
; (LINE_MAX + 1 bytes). Copies the next word there, without its quotes
; if it had any ("My Letter.txt" is one word).
;   Returns RAX = where the word ended (pass it back for the next one).
;   Carry set if there are no more words.
; ---------------------------------------------------------------------------
arg_next:
        mov     rax, rcx
        xor     r8d, r8d                ; R8 = characters copied
.skip:
        cmp     byte [rax], ' '
        jne     .start
        inc     rax
        jmp     .skip
.start:
        cmp     byte [rax], 0
        je      .none
        cmp     byte [rax], '"'
        je      .quoted
.plain:
        mov     cl, [rax]
        test    cl, cl
        jz      .done
        cmp     cl, ' '
        je      .done
        call    .store
        jmp     .plain
.quoted:
        inc     rax                     ; past the opening quote
.in_quotes:
        mov     cl, [rax]
        test    cl, cl
        jz      .done                   ; (a missing closing quote is forgiven)
        cmp     cl, '"'
        je      .closed
        call    .store
        jmp     .in_quotes
.closed:
        inc     rax
.done:
        mov     byte [rdx + r8], 0
        clc
        ret
.none:
        mov     byte [rdx], 0
        stc
        ret
; .store: CL = a character; keep it (if there's room) and step along.
.store:
        cmp     r8, LINE_MAX
        jae     .full
        mov     [rdx + r8], cl
        inc     r8
.full:
        inc     rax
        ret

; ---------------------------------------------------------------------------
; arg_option: RCX = a word. If it's an option, "-" and one letter, returns
; AL = the letter in upper case, carry clear. Otherwise carry set.
; ---------------------------------------------------------------------------
arg_option:
        cmp     byte [rcx], '-'
        jne     .no
        cmp     byte [rcx + 1], 0
        je      .no
        cmp     byte [rcx + 2], 0
        jne     .no
        push    rcx
        mov     cl, [rcx + 1]
        call    char_upper
        pop     rcx
        clc
        ret
.no:
        stc
        ret
; @book-end

; @book-begin reader
; ---------------------------------------------------------------------------
; rd_init: RCX = a reader (RD_SIZE bytes), RDX = the handle to read.
; ---------------------------------------------------------------------------
rd_init:
        mov     [rcx + RD.Handle], rdx
        mov     qword [rcx + RD.Pos], 0
        mov     qword [rcx + RD.Len], 0
        ret

; ---------------------------------------------------------------------------
; rd_line: read one line.
;   RCX = a reader, RDX = a buffer, R8 = the most characters to keep (the
;   buffer needs one more, for the 0). Longer lines are cut short.
;   Returns RAX = the line's length, without its line feed (and any
;   carriage return). Carry set at the end of the input.
;
; Handle 0 at the keyboard works too: each read brings one typed line,
; and Ctrl-Z on an empty line is the end.
; ---------------------------------------------------------------------------
rd_line:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rbx, rcx                ; RBX = the reader
        mov     rsi, rdx                ; RSI = the buffer
        mov     rdi, r8                 ; RDI = the most to keep
        xor     r12d, r12d              ; R12 = characters kept
        xor     r13d, r13d              ; R13 = 1 once anything was read
.next:
        mov     rax, [rbx + RD.Pos]
        cmp     rax, [rbx + RD.Len]
        jb      .have
        ; The buffer is used up: fill it again.
        lea     rdx, [rbx + RD.Buf]
        dos     DOS_READ, [rbx + RD.Handle], rdx, RD_BUF
        jc      .end
        test    rax, rax
        jz      .end                    ; nothing more: the end
        mov     [rbx + RD.Len], rax
        xor     eax, eax
.have:
        movzx   ecx, byte [rbx + RD.Buf + rax]
        inc     rax
        mov     [rbx + RD.Pos], rax
        mov     r13d, 1
        cmp     cl, 10                  ; a line feed ends the line
        je      .line
        cmp     cl, 13                  ; carriage returns are dropped
        je      .next
        cmp     r12, rdi
        jae     .next                   ; no room: dropped
        mov     [rsi + r12], cl
        inc     r12
        jmp     .next
.end:
        mov     qword [rbx + RD.Len], 0
        mov     qword [rbx + RD.Pos], 0
        test    r13, r13                ; a last line with no line feed
        jnz     .line
        mov     byte [rsi], 0
        stc
        jmp     .out
.line:
        mov     byte [rsi + r12], 0
        mov     rax, r12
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

; ---------------------------------------------------------------------------
; show_error: RCX = an error code, RDX = the name it's about (or 0).
; Prints "File not found: NAME" (on handle 2, so it's seen even when the
; output goes to a file).
; ---------------------------------------------------------------------------
show_error:
        push    rbx
        sub     rsp, 32
        mov     rbx, rdx
        dos     DOS_ERRMSG, rcx
        dos     DOS_EPUTS, rax
        test    rbx, rbx
        jz      .nl
        dos     DOS_EPUTS, addr pl_colon
        dos     DOS_EPUTS, rbx
.nl:
        dos     DOS_EPUTS, addr pl_eol
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; bad_option: RCX = a word that looked like an option but isn't one.
; ---------------------------------------------------------------------------
bad_option:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        dos     DOS_EPUTS, addr pl_option
        dos     DOS_EPUTS, rbx
        dos     DOS_EPUTS, addr pl_eol
        add     rsp, 32
        pop     rbx
        ret

pl_option       db      'Unknown option: ', 0
pl_colon        db      ': ', 0
pl_eol          db      10, 0
