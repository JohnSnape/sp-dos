; ===========================================================================
; SP-DOS - boot.asm
;
; Chapter 7: The SP-DOS Call Table.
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
include '..\include\errors.inc'
include '..\include\dos.inc'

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

; @book-begin calls
; ---------------------------------------------------------------------------
; banner: clear the screen and say which SP-DOS this is, and how big the
; screen is. From here on, the top layer asks the kernel for everything
; through SP-DOS calls, exactly as a program will.
; ---------------------------------------------------------------------------
banner:
        push    rbx
        sub     rsp, 32
        dos     DOS_CLEAR
        dos     DOS_PUTS, addr t_banner
        dos     DOS_VERSION             ; RAX = major * 256 + minor
        mov     rbx, rax
        movzx   ecx, bh                 ; the major number (top byte of BX)
        dos     DOS_PUTDEC, rcx, 0
        dos     DOS_PUTC, '.'
        movzx   ecx, bl                 ; the minor number
        dos     DOS_PUTDEC, rcx, 0
        dos     DOS_PUTS, addr t_screen
        dos     DOS_SCREEN              ; RAX = columns, RDX = rows
        mov     rbx, rdx
        dos     DOS_PUTDEC, rax, 0
        dos     DOS_PUTS, addr t_by
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_rows
        add     rsp, 32
        pop     rbx
        ret
; @book-end

; @book-begin badcall
; ---------------------------------------------------------------------------
; try_bad_call: call a function number that doesn't exist, and show what
; comes back: the carry flag set, an error code, and its message.
; ---------------------------------------------------------------------------
try_bad_call:
        push    rbx
        sub     rsp, 32
        dos     DOS_PUTS, addr t_try
        mov     eax, 0x7F               ; no such function
        call    dos_call
        jnc     .worked                 ; (it won't)
        mov     rbx, rax                ; the error code
        dos     DOS_PUTS, addr t_error
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_colon
        dos     DOS_ERRMSG, rbx         ; RAX = the message
        dos     DOS_PUTS, rax
        dos     DOS_PUTS, addr t_nl2
        jmp     .done
.worked:
        dos     DOS_PUTS, addr t_odd
.done:
        add     rsp, 32
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; placeholder: stands in for COMMAND until chapter 10. Reads lines and
; repeats them; an empty line ends.
; ---------------------------------------------------------------------------
placeholder:
        sub     rsp, 40
        call    try_bad_call
        dos     DOS_PUTS, addr t_hint
.line:
        dos     DOS_PUTS, addr t_prompt
        dos     DOS_READLINE, addr Line, LINE_MAX
        test    rax, rax
        jz      .done
        dos     DOS_PUTS, addr t_typed
        dos     DOS_PUTS, addr Line
        dos     DOS_PUTS, addr t_nl
        jmp     .line
.done:
        dos     DOS_PUTS, addr t_bye
        add     rsp, 40
        ret
; ---------------------------------------------------------------------------
; The layers, bottom to top.
; ---------------------------------------------------------------------------
include 'fw\console.asm'                ; firmware layer
include 'lib\string.asm'                ; shared routines
include 'kernel\kernel.asm'             ; kernel
include 'kernel\dos.asm'                ; kernel: the SP-DOS call table

section '.data' data readable writeable

Line            rb      LINE_MAX + 2

t_banner db 'SP-DOS version ', 0
t_screen db 10, 'Screen: ', 0
t_by     db ' columns by ', 0
t_rows   db ' rows', 10, 10, 0
t_try    db 'Calling SP-DOS function 0x7F, which doesn''t exist...', 10, 0
t_error  db '  Carry flag set. Error ', 0
t_colon  db ': ', 0
t_odd    db '  It worked?', 10, 10, 0
t_nl2    db 10, 10, 0
t_nl     db 10, 0
t_hint   db '(The command interpreter arrives in chapter 10. For now, SP-DOS', 10
         db 'repeats what you type. An empty line ends.)', 10, 0
t_prompt db '> ', 0
t_typed  db 'You typed: ', 0
t_bye    db 'Goodbye!', 10, 0

section '.reloc' fixups data discardable
