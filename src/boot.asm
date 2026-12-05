; ===========================================================================
; SP-DOS - boot.asm
;
; Chapter 24: FORMAT.
;
; This is the file FASM assembles into BOOTX64.EFI. It holds very little
; itself: the program's starting point, and the list of every other source
; file, layer by layer, the way MS-DOS was split into IO.SYS, MSDOS.SYS and
; COMMAND.COM:
;
;   src\fw       the firmware layer   (our IO.SYS: talks to UEFI)
;   src\kernel   the kernel           (our MSDOS.SYS: services for programs)
;   src\lib      routines every layer uses (strings and numbers)
;
; The command interpreter, our COMMAND.COM, is no longer part of this file:
; since chapter 17 it's a program of its own, */SPDOS/COMMAND.SPX, built
; from src\command\main.asm.
;
; Start-up runs from the bottom layer up: the kernel keeps the firmware's
; values and starts the firmware layer and the memory manager, then loads
; and runs COMMAND. If COMMAND ever ends, it's simply run again.
; ===========================================================================

format PE64 EFI
entry start

include '..\include\uefi.inc'
include '..\include\macros.inc'
include '..\include\spdos.inc'
include '..\include\errors.inc'
include '..\include\dos.inc'
include '..\include\spx.inc'

section '.text' code executable readable

; @book-begin start
start:
        sub     rsp, 40
        call    kernel_init             ; RCX, RDX: as the firmware gave them
        jc      .no_memory
.command:
        lea     rcx, [CommandName]      ; run COMMAND...
        mov     rdx, [CommandLine]      ; (-S the first time: STARTUP.BAT)
        mov     qword [CommandLine], 0
        call    prog_exec
        jnc     .command                ; ...and again, if it ever ends
        mov     rcx, rax                ; it couldn't be loaded: say why
        call    dos_errmsg
        mov     rcx, rax
        call    con_puts
        lea     rcx, [t_nocommand]
        call    con_puts
        call    con_getkey              ; wait for a key, then go back to
        call    key_stop                ; the firmware (without our timer
        call    mem_release             ; or our memory)
        add     rsp, 40
        mov     rax, EFI_LOAD_ERROR
        ret
.no_memory:
        lea     rcx, [t_nomem]
        call    con_puts
        call    key_stop
        add     rsp, 40
        mov     rax, EFI_OUT_OF_RESOURCES
        ret
; @book-end

; ---------------------------------------------------------------------------
; The layers, bottom to top.
; ---------------------------------------------------------------------------
include 'fw\console.asm'                ; firmware layer: screen and keyboard
include 'fw\keyboard.asm'               ; firmware layer: the key buffer
include 'fw\memory.asm'                 ; firmware layer: memory
include 'fw\time.asm'                   ; firmware layer: the clock
include 'fw\files.asm'                  ; firmware layer: volumes and files
include 'fw\disk.asm'                   ; firmware layer: raw blocks
include 'fw\firmware.asm'               ; firmware layer: facts about it
include 'fw\bootlist.asm'               ; firmware layer: a disk's name, the boot list
include 'fw\graphics.asm'               ; firmware layer: pixels, waiting
include 'fw\pixtext.asm'                ; firmware layer: text as pixels
include 'lib\string.asm'                ; shared: strings and numbers
include 'kernel\kernel.asm'             ; kernel: start-up, restart, shutdown
include 'kernel\dos.asm'                ; kernel: the SP-DOS call table
include 'kernel\memory.asm'             ; kernel: the memory manager
include 'kernel\time.asm'               ; kernel: dates and times
include 'kernel\env.asm'                ; kernel: the environment
include 'kernel\volume.asm'             ; kernel: volumes and their names
include 'kernel\path.asm'               ; kernel: pathnames and prefixes
include 'kernel\files.asm'              ; kernel: files and handles
include 'kernel\stdio.asm'              ; kernel: standard input and output
include 'kernel\loader.asm'             ; kernel: running programs
include 'kernel\disk.asm'               ; kernel: disks as blocks
include 'kernel\fat.asm'                ; kernel: our FAT driver
include 'kernel\fatfile.asm'            ; kernel: ...its files and folders

section '.data' data readable writeable

t_nomem     db 'SP-DOS could not get its memory from the firmware.', 10, 0
CommandName db '*/SPDOS/COMMAND.SPX', 0
CommandLine dq t_startup                ; (a pointer: fine in the kernel,
t_startup   db '-S', 0                  ; which the firmware relocates)
t_nocommand db ': */SPDOS/COMMAND.SPX', 10
            db 'SP-DOS can''t start without it. Press a key.', 10, 0

section '.reloc' fixups data discardable
