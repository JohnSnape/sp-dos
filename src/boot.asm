; ===========================================================================
; SP-DOS - boot.asm
;
; Chapter 6: The Shape of a DOS.
;
; This is the file FASM assembles. It holds very little itself: the
; program's starting point, and the list of every other source file, layer
; by layer, the way MS-DOS was split into IO.SYS, MSDOS.SYS and COMMAND.COM:
;
;   src\fw       the firmware layer   (our IO.SYS: talks to UEFI)
;   src\kernel   the kernel           (our MSDOS.SYS: services for programs)
;   src\lib      routines every layer uses (strings and numbers)
;   (src\command, the command interpreter, arrives in chapter 10)
;
; Start-up runs from the bottom layer up: the kernel keeps the firmware's
; values and starts the firmware layer, then control passes to the top
; layer. Until COMMAND exists, the top layer is a placeholder that repeats
; what you type.
; ===========================================================================

format PE64 EFI
entry start

include '..\include\uefi.inc'
include '..\include\macros.inc'
include '..\include\spdos.inc'

section '.text' code executable readable

; @book-begin start
start:
        sub     rsp, 40
        call    kernel_init             ; RCX, RDX: as the firmware gave them
        call    banner
        call    placeholder             ; the top layer, for now
        add     rsp, 40
        xor     eax, eax                ; EFI_SUCCESS
        ret
; @book-end

; ---------------------------------------------------------------------------
; banner: clear the screen and say which SP-DOS this is.
; ---------------------------------------------------------------------------
banner:
        sub     rsp, 40
        call    con_clear
        lea     rcx, [t_banner]
        call    con_puts
        mov     ecx, SPDOS_MAJOR
        xor     edx, edx
        call    con_dec
        mov     cl, '.'
        call    con_putc
        mov     ecx, SPDOS_MINOR
        xor     edx, edx
        call    con_dec
        lea     rcx, [t_nl2]
        call    con_puts
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; placeholder: stands in for COMMAND until chapter 10. Reads lines and
; repeats them; an empty line ends.
; ---------------------------------------------------------------------------
placeholder:
        sub     rsp, 40
        lea     rcx, [t_hint]
        call    con_puts
.line:
        lea     rcx, [t_prompt]
        call    con_puts
        lea     rcx, [Line]
        mov     edx, LINE_MAX
        call    con_readline
        test    rax, rax
        jz      .done
        lea     rcx, [t_typed]
        call    con_puts
        lea     rcx, [Line]
        call    con_puts
        lea     rcx, [t_nl]
        call    con_puts
        jmp     .line
.done:
        lea     rcx, [t_bye]
        call    con_puts
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; The layers, bottom to top.
; ---------------------------------------------------------------------------
include 'fw\console.asm'                ; firmware layer
include 'lib\string.asm'                ; shared routines
include 'kernel\kernel.asm'             ; kernel

section '.data' data readable writeable

Line            rb      LINE_MAX + 2

t_banner db 'SP-DOS version ', 0
t_nl2    db 10, 10, 0
t_nl     db 10, 0
t_hint   db '(The command interpreter arrives in chapter 10. For now, SP-DOS', 10
         db 'repeats what you type. An empty line ends.)', 10, 0
t_prompt db '> ', 0
t_typed  db 'You typed: ', 0
t_bye    db 'Goodbye!', 10, 0

section '.reloc' fixups data discardable
