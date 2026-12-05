; 05-KEYS: move a star around the screen with the arrow keys. Esc ends it.
;
; DOS_GETKEY waits for a key. In what it returns, the low 16 bits of EAX are
; the character. Keys that have none, such as the arrows, have a number of
; their own in the high 16 bits instead, the "scan code".

include 'program.inc'

        program main

KEY_UP    = 1                           ; scan codes
KEY_DOWN  = 2
KEY_RIGHT = 3
KEY_LEFT  = 4
KEY_ESC   = 23

main:
        push    rbx
        push    rsi
        sub     rsp, 40
        dos     DOS_SCREEN              ; how big is the screen?
        sub     rax, 2                  ; leave the last column alone: writing
        mov     [LastColumn], rax       ; in the corner can scroll the screen
        sub     rdx, 1
        mov     [LastRow], rdx
        dos     DOS_CLEAR
        dos     DOS_PUTS, addr Keys
        mov     ebx, 10                 ; RBX = the star's column
        mov     esi, 5                  ; RSI = its row
show:
        dos     DOS_GOTO, rbx, rsi
        dos     DOS_PUTC, '*'
        dos     DOS_GETKEY
        mov     [Key], eax
        dos     DOS_GOTO, rbx, rsi      ; take the star away...
        dos     DOS_PUTC, ' '
        mov     eax, [Key]
        shr     eax, 16                 ; ...and look at the scan code
        cmp     eax, KEY_ESC
        je      done
        cmp     eax, KEY_LEFT
        je      left
        cmp     eax, KEY_RIGHT
        je      right
        cmp     eax, KEY_UP
        je      up
        cmp     eax, KEY_DOWN
        je      down
        jmp     show                    ; another key: nothing happens
left:
        test    rbx, rbx                ; already at the edge?
        jz      show
        dec     rbx
        jmp     show
right:
        cmp     rbx, [LastColumn]
        jae     show
        inc     rbx
        jmp     show
up:
        cmp     rsi, 1                  ; (row 0 has the text)
        jbe     show
        dec     rsi
        jmp     show
down:
        cmp     rsi, [LastRow]
        jae     show
        inc     rsi
        jmp     show
done:
        dos     DOS_CLEAR
        xor     eax, eax
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

Keys    db      'The arrows move the star. Esc ends it.', 0

LastColumn dq   ?
LastRow    dq   ?
Key        dd   ?

; Try this: leave out the two lines that take the star away. Now it draws.
; Then let the keys 1 to 9 change the color.
