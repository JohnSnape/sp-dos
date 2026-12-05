; ===========================================================================
; SP-DOS - command\files.asm
;
; Chapter 13: TYPE and FLUSH, the first commands that use files.
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; need_name: say that a command needs a name. RCX = the command's name.
; ---------------------------------------------------------------------------
need_name:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        dos     DOS_PUTS, rbx
        dos     DOS_PUTS, addr t_needs
        dos     DOS_PUTS, rbx
        dos     DOS_PUTS, addr t_needs2
        add     rsp, 32
        pop     rbx
        ret

; @book-begin type
; ---------------------------------------------------------------------------
; TYPE file: show a text file. It's read a piece at a time into a buffer,
; and each piece is written to handle 1, the screen (or, from chapter 16,
; wherever > sends it).
; ---------------------------------------------------------------------------
cmd_type:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        cmp     rcx, 2
        jae     .open
        lea     rcx, [n_type]
        call    need_name
        jmp     .out
.open:
        mov     rsi, [rdx + 8]          ; RSI = the name typed
        dos     DOS_OPEN, rsi, OPEN_READ
        jc      .error
        mov     rbx, rax                ; RBX = the handle
.piece:
        dos     DOS_READ, rbx, addr TypeBuf, TYPEBUF_SIZE
        jc      .read_error
        test    rax, rax
        jz      .done                   ; 0 bytes: the end of the file
        mov     rdi, rax
        dos     DOS_WRITE, STDOUT, addr TypeBuf, rdi
        jmp     .piece
.read_error:
        mov     rdi, rax
        dos     DOS_CLOSE, rbx
        mov     rax, rdi
.error:
        mov     rcx, rax
        mov     rdx, rsi
        call    cmd_error
        jmp     .out
.done:
        dos     DOS_CLOSE, rbx
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; FLUSH: write out everything waiting in memory to the disks.
; ---------------------------------------------------------------------------
cmd_flush:
        sub     rsp, 40
        dos     DOS_FLUSH
        add     rsp, 40
        ret

section '.data' data readable writeable

TYPEBUF_SIZE    = 4096
TypeBuf         rb      TYPEBUF_SIZE

n_type     db 'TYPE', 0
n_flush    db 'FLUSH', 0
s_type     db 'Show a text file', 0
s_flush    db 'Write everything waiting in memory out to the disks', 0
h_type     db 'TYPE file', 10
           db '  Shows a text file.', 10
           db '  Example: TYPE */STARTUP.BAT', 10, 0
h_flush    db 'FLUSH', 10
           db '  Makes sure everything waiting in memory has been written to', 10
           db '  the disks: do this before removing a USB stick.', 10, 0
t_needs    db ' needs a name. Type ', 0
t_needs2   db ' -? for help.', 10, 0
