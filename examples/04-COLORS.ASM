; 04-COLORS: the 16 colors, and text anywhere on the screen.
;
; A color is one number: the letters' color, plus 16 times the color behind
; them. There are 16 colors for letters and 8 for behind them.

include 'program.inc'

        program main

main:
        push    rbx
        sub     rsp, 32
        dos     DOS_CLEAR

        xor     ebx, ebx                ; RBX counts from 0 to 15
each:
        lea     rcx, [rbx + 2]
        dos     DOS_GOTO, 4, rcx        ; column 4, rows 2 to 17
        dos     DOS_COLOR, rbx          ; this color, on black
        dos     DOS_PUTS, addr Letters
        dos     DOS_PUTDEC, rbx, 0
        inc     ebx
        cmp     ebx, 16
        jb      each

        xor     ebx, ebx                ; the 8 colors behind the letters
behind:
        lea     rcx, [rbx * 2 + 2]
        dos     DOS_GOTO, 24, rcx
        mov     ecx, ebx
        shl     ecx, 4                  ; 16 times the color...
        add     ecx, 15                 ; ...with white letters
        dos     DOS_COLOR, rcx
        dos     DOS_PUTS, addr Spaces
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr Spaces
        inc     ebx
        cmp     ebx, 8
        jb      behind

        dos     DOS_COLOR, 7            ; light gray on black, as it was
        dos     DOS_GOTO, 4, 20
        dos     DOS_PUTS, addr Press
        dos     DOS_GETKEY
        dos     DOS_CLEAR
        xor     eax, eax
        add     rsp, 32
        pop     rbx
        ret

Letters db      'Color ', 0
Spaces  db      '        ', 0
Press   db      'Press a key.', 0

; Try this: put your name in the middle of the screen, in yellow on blue.
; DOS_SCREEN says how big the screen is: RAX = columns, RDX = rows.
