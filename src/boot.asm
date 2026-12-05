; ===========================================================================
; SP-DOS - boot.asm
;
; Chapter 9: Time and Date.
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
        call    mem_release             ; give the firmware its memory back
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

; ---------------------------------------------------------------------------
; kb_line / mb_line: print a label, then RDX bytes as kilobytes or
; megabytes, with commas.
; ---------------------------------------------------------------------------
kb_line:
        push    rbx
        sub     rsp, 32
        mov     rbx, rdx
        dos     DOS_PUTS, rcx
        shr     rbx, 10                 ; bytes / 1024 = KB
        dos     DOS_PUTDEC, rbx, 1
        dos     DOS_PUTS, addr t_kb
        add     rsp, 32
        pop     rbx
        ret
mb_line:
        push    rbx
        sub     rsp, 32
        mov     rbx, rdx
        dos     DOS_PUTS, rcx
        shr     rbx, 20                 ; bytes / 1,048,576 = MB
        dos     DOS_PUTDEC, rbx, 1
        dos     DOS_PUTS, addr t_mb
        add     rsp, 32
        pop     rbx
        ret

; @book-begin report
; ---------------------------------------------------------------------------
; memory_report: what FRE will show (chapter 10): the computer's memory,
; from the firmware's memory map, and SP-DOS's own heap.
; ---------------------------------------------------------------------------
memory_report:
        push    rbx
        sub     rsp, 32
        dos     DOS_PUTS, addr t_mem
        dos     DOS_SYSMEM              ; RAX = RAM, RDX = RAM still free
        mov     rbx, rdx
        mov     rdx, rax
        lea     rcx, [t_ram]
        call    mb_line
        mov     rdx, rbx
        lea     rcx, [t_ramfree]
        call    mb_line
        dos     DOS_MEMINFO, addr Info
        mov     rdx, [Info]
        lea     rcx, [t_heap]
        call    kb_line
        mov     rdx, [Info + 8]
        lea     rcx, [t_used]
        call    kb_line
        mov     rdx, [Info + 16]
        lea     rcx, [t_free]
        call    kb_line
        mov     rdx, [Info + 24]
        lea     rcx, [t_largest]
        call    kb_line
        dos     DOS_PUTS, addr t_blocks
        dos     DOS_PUTDEC, [Info + 32], 0
        dos     DOS_PUTS, addr t_nl2
        add     rsp, 32
        pop     rbx
        ret
; @book-end

; @book-begin trytime
; ---------------------------------------------------------------------------
; show_now: print today's date and the time, from the clock.
; ---------------------------------------------------------------------------
show_now:
        push    rbx
        push    rsi
        sub     rsp, 40
        dos     DOS_GETDATE             ; RAX = date, RDX = time
        mov     rbx, rax
        mov     rsi, rdx
        dos     DOS_DATESTR, rbx, addr Text
        dos     DOS_PUTS, addr Text
        dos     DOS_PUTS, addr t_at
        dos     DOS_TIMESTR, rsi, addr Text
        dos     DOS_PUTS, addr Text
        dos     DOS_PUTS, addr t_nl
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; try_date: read RCX as a date; set the clock to it, or say why not.
; ---------------------------------------------------------------------------
try_date:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        dos     DOS_PUTS, addr t_setting
        dos     DOS_PUTS, rbx
        dos     DOS_PUTS, addr t_arrow
        dos     DOS_PARSEDATE, rbx
        jc      .bad
        dos     DOS_SETDATE, rax
        jc      .bad
        call    show_now
        jmp     .out
.bad:
        mov     rbx, rax
        dos     DOS_ERRMSG, rbx
        dos     DOS_PUTS, rax
        dos     DOS_PUTS, addr t_nl
.out:
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; try_time: read RCX as a time; set the clock to it, or say why not.
; ---------------------------------------------------------------------------
try_time:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        dos     DOS_PUTS, addr t_setting
        dos     DOS_PUTS, rbx
        dos     DOS_PUTS, addr t_arrow
        dos     DOS_PARSETIME, rbx
        jc      .bad
        dos     DOS_SETTIME, rax
        jc      .bad
        call    show_now
        jmp     .out
.bad:
        mov     rbx, rax
        dos     DOS_ERRMSG, rbx
        dos     DOS_PUTS, rax
        dos     DOS_PUTS, addr t_nl
.out:
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; try_clock: show the time, then set it to some dates and times, good and
; bad.
; ---------------------------------------------------------------------------
try_clock:
        sub     rsp, 40
        dos     DOS_PUTS, addr t_now
        call    show_now
        lea     rcx, [s_date1]
        call    try_date                ; 2030-01-01: a Tuesday
        lea     rcx, [s_date2]
        call    try_date                ; 2028-02-29: a leap year
        lea     rcx, [s_date3]
        call    try_date                ; 2027-02-29: not a leap year
        lea     rcx, [s_date4]
        call    try_date                ; month 13
        lea     rcx, [s_time1]
        call    try_time                ; 12:34:56
        lea     rcx, [s_time2]
        call    try_time                ; 9:15 (no seconds)
        lea     rcx, [s_time3]
        call    try_time                ; 25:00
        dos     DOS_PUTS, addr t_nl
        add     rsp, 40
        ret
; @book-end
; ---------------------------------------------------------------------------
; placeholder: stands in for COMMAND until chapter 10. Reads lines and
; repeats them; an empty line ends.
; ---------------------------------------------------------------------------
placeholder:
        sub     rsp, 40
        call    try_clock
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
include 'fw\memory.asm'                 ; firmware layer: memory
include 'fw\time.asm'                   ; firmware layer: the clock
include 'kernel\dos.asm'                ; kernel: the SP-DOS call table
include 'kernel\memory.asm'             ; kernel: the memory manager
include 'kernel\time.asm'               ; kernel: dates and times

section '.data' data readable writeable

Line            rb      LINE_MAX + 2

t_banner db 'SP-DOS version ', 0
t_screen db 10, 'Screen: ', 0
t_by     db ' columns by ', 0
t_rows   db ' rows', 10, 10, 0
t_colon  db ': ', 0
t_odd    db '  It worked?', 10, 10, 0
t_now    db 'The clock says: ', 0
t_at     db ', ', 0
t_setting db 'Set to ', 0
t_arrow  db ': ', 0
s_date1  db '2030-01-01', 0
s_date2  db '2028-02-29', 0
s_date3  db '2027-02-29', 0
s_date4  db '2026-13-01', 0
s_time1  db '12:34:56', 0
s_time2  db '9:15', 0
s_time3  db '25:00', 0
Text     rb 32
t_kb     db ' KB', 10, 0
t_mb     db ' MB', 10, 0
t_mem    db 'Memory', 10, 0
t_ram    db '  Computer RAM:        ', 0
t_ramfree db '  RAM not yet in use:  ', 0
t_heap   db '  SP-DOS heap:         ', 0
t_used   db '    in use:            ', 0
t_free   db '    free:              ', 0
t_largest db '    largest free:      ', 0
t_blocks db '    blocks in use:     ', 0
t_abc    db 'Allocated A (100 bytes), B (200) and C (300): ', 0
t_inuse  db ' blocks in use', 10, 0
t_reuse  db 'Freed B, then allocated D (150): D reused B''s space? ', 0
t_yes    db 'yes', 10, 0
t_no     db 'no', 10, 0
t_grown  db 'Put "hello" in D and grew it to 5000 bytes: "', 0
t_endq   db '"', 10, 0
t_all    db 'Freed A, C and D: ', 0
t_largest2 db ' blocks in use, largest free block ', 0
t_bytes  db ' bytes', 10, 0
t_again  db 'Freeing A a second time: error ', 0
Info     dq 6 dup 0
t_nl2    db 10, 10, 0
t_nl     db 10, 0
t_hint   db '(The command interpreter arrives in chapter 10. For now, SP-DOS', 10
         db 'repeats what you type. An empty line ends.)', 10, 0
t_prompt db '> ', 0
t_typed  db 'You typed: ', 0
t_bye    db 'Goodbye!', 10, 0

section '.reloc' fixups data discardable
