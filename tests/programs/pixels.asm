; ===========================================================================
; SP-DOS test program - PIXELS.SPX
;
; For a resolution chosen with MODE -G and letters of size 1. It prints two
; letters in the third row, draws a red square in the fifth, and scrolls the
; screen by two rows. Then it reads the pixels back and shows what's in the
; first row, as # and ., and whether the square has moved along.
; With two letters after its name, it prints those and no euro sign.
; mode-pixels.test and typeface.test use it.
; ===========================================================================

include 'program.inc'

        program main

main:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     ax, [rcx]
        test    al, al
        jz      .usual
        mov     [t_letters], ax
.usual:
        dos     DOS_CLEAR
        lea     rax, [Pixels]
        mov     [Rec + BL.Pixels], rax
        dos     DOS_GOTO, 0, 2
        dos     DOS_PUTS, addr t_letters
        mov     qword [Rec + BL.What], BLT_FILL
        mov     qword [Rec + BL.X], 24
        mov     qword [Rec + BL.Y], 64
        dos     DOS_BLT, addr Rec
        dos     DOS_SCREEN
        dec     rdx
        dos     DOS_GOTO, 0, rdx
        dos     DOS_PUTS, addr t_two
        mov     qword [Rec + BL.What], BLT_READ
        mov     qword [Rec + BL.X], 0
        mov     qword [Rec + BL.Y], 0
        dos     DOS_BLT, addr Rec
        mov     qword [Rec + BL.X], 24
        mov     qword [Rec + BL.Y], 32
        lea     rax, [Square]
        mov     [Rec + BL.Pixels], rax
        dos     DOS_BLT, addr Rec
        lea     rsi, [Pixels]
        mov     ebx, 16 * 16
.next:
        mov     ecx, '.'
        test    dword [rsi], 0xFFFFFF
        jz      .put
        mov     ecx, '#'
.put:
        add     rsi, 4
        dos     DOS_PUTC, rcx
        dec     ebx
        test    ebx, 15
        jnz     .next
        dos     DOS_PUTC, 10
        test    ebx, ebx
        jnz     .next
        lea     rsi, [Square]
        mov     ebx, 16 * 16
.red:
        mov     eax, [rsi]
        and     eax, 0xFFFFFF
        cmp     eax, 0xFF0000
        jne     .lost
        add     rsi, 4
        dec     ebx
        jnz     .red
        dos     DOS_PUTS, addr t_moved
        xor     eax, eax
        jmp     .out
.lost:
        dos     DOS_PUTS, addr t_lost
        mov     eax, 1
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

t_letters       dw      'R' + 0x80 * 256
                db      0               ; (0x80: the euro sign)
t_two           db      10, 10, 0
t_moved         db      'The square moved along.', 10, 0
t_lost          db      'The square is gone.', 10, 0

align 8
Rec             dq      0, BLT_FILL, 24, 64, 16, 16, 64
Pixels          dd      0xFF0000
                rd      16 * 16 - 1
Square          rd      16 * 16
