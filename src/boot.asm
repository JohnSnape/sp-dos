; ===========================================================================
; SP-DOS - boot.asm
;
; Chapter 16: Redirection and Pipes.
;
; This is the file FASM assembles. It holds very little itself: the
; program's starting point, and the list of every other source file, layer
; by layer, the way MS-DOS was split into IO.SYS, MSDOS.SYS and COMMAND.COM:
;
;   src\fw       the firmware layer   (our IO.SYS: talks to UEFI)
;   src\kernel   the kernel           (our MSDOS.SYS: services for programs)
;   src\lib      routines every layer uses (strings and numbers)
;   src\command  the command interpreter (our COMMAND.COM)
;
; Start-up runs from the bottom layer up: the kernel keeps the firmware's
; values and starts the firmware layer and the memory manager, then COMMAND
; takes over and never gives control back. (BYE switches the computer off.)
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
        jc      .no_memory
        call    command_main            ; never returns
.no_memory:
        lea     rcx, [t_nomem]
        call    con_puts
        add     rsp, 40
        mov     rax, EFI_OUT_OF_RESOURCES
        ret
; @book-end

; ---------------------------------------------------------------------------
; The layers, bottom to top.
; ---------------------------------------------------------------------------
include 'fw\console.asm'                ; firmware layer: screen and keyboard
include 'fw\memory.asm'                 ; firmware layer: memory
include 'fw\time.asm'                   ; firmware layer: the clock
include 'fw\files.asm'                  ; firmware layer: volumes and files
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
include 'command\command.asm'           ; COMMAND: the main loop
include 'command\builtins.asm'          ; COMMAND: the built-in commands
include 'command\volumes.asm'           ; COMMAND: PREFIX and ONLINE
include 'command\files.asm'             ; COMMAND: TYPE and FLUSH
include 'command\catalog.asm'           ; COMMAND: CAT, CATALOG, CREATE
include 'command\filecmds.asm'          ; COMMAND: COPY, DELETE, RENAME...
include 'command\redirect.asm'          ; COMMAND: >, >>, < and |

section '.data' data readable writeable

t_nomem  db 'SP-DOS could not get its memory from the firmware.', 10, 0

section '.reloc' fixups data discardable
