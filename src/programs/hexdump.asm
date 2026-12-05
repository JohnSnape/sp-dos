; ===========================================================================
; SP-DOS - programs\hexdump.asm
;
; Chapter 18: HEXDUMP, any file as hexadecimal and text.
;
;   HEXDUMP [file]          (standard input if no file is named)
;
; Each line shows where it is in the file, sixteen bytes in hex, and the
; same bytes as characters (a dot for anything that isn't printable):
;
;   00000000  53 50 58 31 20 00 00 00  26 00 00 00 00 00 00 00  |SPX1 ...&.......|
;
; Long files go well through MORE: HEXDUMP COMMAND.SPX | MORE
; ===========================================================================

include 'program.inc'

        program main

main:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rsi, rcx
        mov     qword [Handle], STDIN
.word:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .words_done
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .name
        cmp     al, '?'
        je      .help
        lea     rcx, [Arg]
        call    bad_option
        mov     eax, 2
        jmp     .out
.name:
        dos     DOS_OPEN, addr Arg, OPEN_READ
        jc      .no_file
        mov     [Handle], rax
        jmp     .word
.words_done:
        xor     r12d, r12d              ; R12 = where in the file this row starts
        xor     r13d, r13d              ; R13 = bytes in this row so far
        xor     esi, esi                ; RSI = next byte in Buf
        xor     edi, edi                ; RDI = bytes in Buf
.byte:
        cmp     rsi, rdi
        jb      .have
        dos     DOS_READ, [Handle], addr Buf, BUF_SIZE
        jc      .end
        test    rax, rax
        jz      .end
        mov     rdi, rax
        xor     esi, esi
.have:
        lea     rax, [Buf]
        mov     al, [rax + rsi]
        inc     rsi
        lea     rcx, [Row]
        mov     [rcx + r13], al
        inc     r13
        cmp     r13, 16
        jb      .byte
        call    show_row                ; a full row of 16
        add     r12, 16
        xor     r13d, r13d
        jmp     .byte
.end:
        test    r13, r13                ; the last, shorter row
        jz      .done
        call    show_row
.done:
        xor     eax, eax
        jmp     .out
.help:
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.no_file:
        mov     ecx, eax
        lea     rdx, [Arg]
        call    show_error
        mov     eax, 2
.out:
        add     rsp, 32
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; @book-begin row
; ---------------------------------------------------------------------------
; show_row: print one line for the R13 bytes in Row (1 to 16), which start
; R12 bytes into the file. The line is built in OutLine, then printed in
; one go.
; ---------------------------------------------------------------------------
show_row:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        lea     rdi, [OutLine]          ; RDI = where the next character goes
        lea     rsi, [Row]
        mov     rax, r12                ; the position: 8 hex digits
        mov     ecx, 8
        call    put_hex
        mov     word [rdi], '  '
        add     rdi, 2
        xor     ebx, ebx                ; RBX = byte number in the row
.hex:
        cmp     rbx, r13
        jae     .gap
        movzx   eax, byte [rsi + rbx]   ; two hex digits and a space
        mov     ecx, 2
        call    put_hex
        mov     byte [rdi], ' '
        inc     rdi
        jmp     .after
.gap:
        mov     dword [rdi], '   '      ; (past the end of a short row)
        add     rdi, 3
.after:
        cmp     rbx, 7                  ; an extra space down the middle
        jne     .next_hex
        mov     byte [rdi], ' '
        inc     rdi
.next_hex:
        inc     rbx
        cmp     rbx, 16
        jb      .hex
        mov     word [rdi], ' |'        ; then the same bytes as text
        add     rdi, 2
        xor     ebx, ebx
.text:
        mov     al, [rsi + rbx]
        cmp     al, ' '
        jb      .dot
        cmp     al, '~'
        jbe     .char
.dot:
        mov     al, '.'
.char:
        mov     [rdi], al
        inc     rdi
        inc     rbx
        cmp     rbx, r13
        jb      .text
        mov     byte [rdi], '|'
        mov     byte [rdi + 1], 10
        mov     byte [rdi + 2], 0
        dos     DOS_PUTS, addr OutLine
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; put_hex: RAX = a number, ECX = how many hex digits. Writes them at RDI
; (most significant first) and moves RDI past them.
put_hex:
        lea     rdx, [rdi + rcx]        ; fill from the right-hand end
.digit:
        dec     rdx
        mov     r8d, eax
        and     r8d, 0x0F
        lea     r9, [HexDigits]
        mov     r8b, [r9 + r8]
        mov     [rdx], r8b
        shr     rax, 4
        cmp     rdx, rdi
        ja      .digit
        add     rdi, rcx
        ret
; @book-end

BUF_SIZE        = 4096

t_help  db      'HEXDUMP [file]', 10
        db      'Shows a file (or standard input) as hexadecimal and text,', 10
        db      '16 bytes to a line.', 10, 0
HexDigits db    '0123456789ABCDEF'
Handle  dq      0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; Buffers: reserved space at the very end takes no room in the file
; (the loader clears it).
Arg     rb      LINE_MAX + 1
Row     rb      16
OutLine rb      100
Buf     rb      BUF_SIZE
