; ===========================================================================
; SP-DOS - boot.asm
;
; Chapter 4: Talking to the Console.
;
; When a PC with UEFI firmware starts, the firmware looks on each disk for
; a file named \EFI\BOOT\BOOTX64.EFI, loads it into memory and calls it like
; a subroutine. This file is that program.
;
; It switches off the watchdog, sets up the console (console.asm), and then
; shows off the screen and keyboard: a title in color, a key viewer that
; shows the codes of the keys you press, and a line editor that reads what
; you type and repeats it back. An empty line ends the program, and the
; firmware carries on with the next thing on its boot list.
; ===========================================================================

format PE64 EFI
entry start

include '..\include\uefi.inc'
include '..\include\macros.inc'

section '.text' code executable readable

start:
        sub     rsp, 40
        mov     [ImageHandle], rcx
        mov     [SystemTable], rdx

        mov     rax, [SystemTable]
        mov     rax, [rax + SYSTEM_TABLE.BootServices]
        uefi    [rax + BOOT_SERVICES.SetWatchdogTimer], 0, 0, 0, 0

        call    con_init
        call    demo

        add     rsp, 40
        xor     eax, eax                ; EFI_SUCCESS
        ret

; @book-begin demo
; ---------------------------------------------------------------------------
; demo: the chapter 4 tour of the screen and keyboard.
; ---------------------------------------------------------------------------
demo:
        push    rbx
        sub     rsp, 32

        call    con_clear
        mov     ecx, COLOR_YELLOW + COLOR_BLUE * 16
        call    con_color
        lea     rcx, [t_title]
        call    con_puts
        mov     ecx, COLOR_LIGHTGRAY + COLOR_BLACK * 16
        call    con_color
        lea     rcx, [t_sub]
        call    con_puts

        ; The sixteen foreground colors, one block each.
        lea     rcx, [t_colors]
        call    con_puts
        xor     ebx, ebx
.color:
        mov     ecx, ebx                ; foreground = EBX, background black
        call    con_color
        lea     rcx, [t_block]
        call    con_out16               ; 16-bit text: see t_block
        inc     ebx
        cmp     ebx, 16
        jb      .color
        mov     ecx, COLOR_LIGHTGRAY
        call    con_color
        lea     rcx, [t_newline]
        call    con_puts

        ; --- The key viewer ------------------------------------------------
        lea     rcx, [t_keys]
        call    con_puts
.key:
        call    con_getkey
        mov     ebx, eax                ; keep the key
        lea     rcx, [t_char]
        call    con_puts
        movzx   ecx, bx                 ; the character, 4 hex digits
        mov     edx, 4
        call    con_hex
        lea     rcx, [t_scan]
        call    con_puts
        mov     ecx, ebx
        shr     ecx, 16                 ; the scan code, 4 hex digits
        mov     edx, 4
        call    con_hex
        cmp     bx, ' '                 ; a printable character? show it
        jb      .no_show
        cmp     bx, '~'
        ja      .no_show
        lea     rcx, [t_quote]
        call    con_puts
        mov     cl, bl
        call    con_putc
        mov     cl, ''''
        call    con_putc
.no_show:
        lea     rcx, [t_newline]
        call    con_puts
        cmp     bx, 13                  ; Enter ends the key viewer
        jne     .key

        ; --- The line editor -----------------------------------------------
        lea     rcx, [t_lines]
        call    con_puts
.line:
        lea     rcx, [t_prompt]
        call    con_puts
        lea     rcx, [LineBuffer]
        mov     edx, 70                 ; at most 70 characters
        call    con_readline
        test    rax, rax
        jz      .done                   ; an empty line: finish
        lea     rcx, [t_typed]
        call    con_puts
        lea     rcx, [LineBuffer]
        call    con_puts
        lea     rcx, [t_close]
        call    con_puts
        jmp     .line

.done:
        lea     rcx, [t_bye]
        call    con_puts
        add     rsp, 32
        pop     rbx
        ret
; @book-end

; The screen and keyboard routines.
include 'console.asm'

section '.data' data readable writeable

ImageHandle     dq      0
SystemTable     dq      0
LineBuffer      rb      72              ; 70 characters + the 0 + 1 spare

; 8-bit text from here on: "db" stores one byte per character, and 10 is
; the line feed that con_puts turns into a new line.
t_title    db ' SP-DOS ', 0
t_sub      db '  Chapter 4: the screen and the keyboard', 10, 10, 0
t_colors   db 'Colors: ', 0

t_newline  db 10, 0
t_keys     db 10, 'Press some keys to see their codes. Press Enter to go on.', 10, 0
t_char     db '  character ', 0
t_scan     db '  scan code ', 0
t_quote    db '  ', 39, 0                ; 39 is the ' character
t_lines    db 10, 'Now type a line. Try Left, Right, Home, End, Backspace,', 10
           db 'Delete and Esc. An empty line ends.', 10, 0
t_prompt   db '> ', 0
t_typed    db 'You typed: [', 0
t_close    db ']', 10, 0
t_bye      db 'Goodbye!', 10, 0

; The firmware's own 16-bit text: two full-block characters (U+2588,
; one of the box and block characters every UEFI console can show).
t_block    du 0x2588, 0x2588, 0

section '.reloc' fixups data discardable
