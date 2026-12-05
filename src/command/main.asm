; ===========================================================================
; SP-DOS - command\main.asm
;
; Chapter 17: COMMAND as a program of its own, COMMAND.SPX.
;
; This is the file FASM assembles into COMMAND.SPX. The kernel loads it
; from */SPDOS/ at start-up, the way MS-DOS loaded COMMAND.COM, and starts
; it at command_main. COMMAND reaches the kernel only through SP-DOS calls,
; and brings its own copy of the string library.
; ===========================================================================

include 'program.inc'

        program command_main

include 'command.asm'                   ; the main loop
include 'builtins.asm'                  ; the built-in commands
include 'volumes.asm'                   ; PREFIX and ONLINE
include 'files.asm'                     ; TYPE and FLUSH
include 'catalog.asm'                   ; CAT, CATALOG, CREATE
include 'filecmds.asm'                  ; COPY, DELETE, RENAME...
include 'redirect.asm'                  ; >, >>, < and |
include 'programs.asm'                  ; running programs
include 'batch.asm'                     ; batch files
include '..\lib\string.asm'             ; strings and numbers
