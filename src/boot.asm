; ===========================================================================
; SP-DOS - boot.asm
;
; Chapter 3: An x64 Crash Course.
;
; When a PC with UEFI firmware starts, the firmware looks on each disk for
; a file named \EFI\BOOT\BOOTX64.EFI, loads it into memory and calls it like
; a subroutine. This file is that program.
;
; It switches off the firmware's watchdog timer, prints a greeting, then
; runs the chapter 3 examples (crash.asm), each of which prints its result
; using the routines in print.asm. Then it returns, and the firmware
; carries on with the next thing on its boot list.
; ===========================================================================

; Tell FASM what kind of file to produce. "PE64" is the 64-bit Windows
; program format, which UEFI also uses; "EFI" marks it as a UEFI
; application rather than a Windows program.
format PE64 EFI

; The label where the firmware starts running our code.
entry start

; Names for the firmware's tables, and the "uefi" call macro.
include '..\include\uefi.inc'
include '..\include\macros.inc'

; ---------------------------------------------------------------------------
; The code section.
; ---------------------------------------------------------------------------
section '.text' code executable readable

; @book-begin entry
start:
        ; The firmware called us, so the top of the stack holds its return
        ; address and RSP is 8 bytes past a multiple of 16. Reserving 40
        ; bytes gives every call we make its 32 bytes of shadow space and
        ; puts RSP back on a multiple of 16.
        sub     rsp, 40

        ; The firmware passes two values. Keep them: everything we need
        ; from the firmware is reached through the system table.
        mov     [ImageHandle], rcx      ; identifies this program
        mov     [SystemTable], rdx      ; the firmware's main table

        ; The firmware gives a boot program five minutes, then restarts
        ; the PC, in case the program has hung. SP-DOS is meant to run for
        ; hours, so switch the watchdog off: a timeout of 0 disables it.
        mov     rax, [SystemTable]
        mov     rax, [rax + SYSTEM_TABLE.BootServices]
        uefi    [rax + BOOT_SERVICES.SetWatchdogTimer], 0, 0, 0, 0

        ; Print the greeting. OutputString's first argument is the text
        ; output protocol itself ("This"); the second is the text.
        mov     rax, [SystemTable]
        mov     rax, [rax + SYSTEM_TABLE.ConOut]
        uefi    [rax + TEXT_OUTPUT.OutputString], rax, addr hello

        ; Run the chapter 3 examples.
        call    examples

        ; Give back the stack space and return success to the firmware.
        add     rsp, 40
        xor     eax, eax                ; EFI_SUCCESS
        ret
; @book-end

; The printing routines, and the chapter 3 examples that use them.
include 'print.asm'
include 'crash.asm'

; ---------------------------------------------------------------------------
; The data section: variables and text. "readable writeable" because we
; store into ImageHandle and SystemTable.
; ---------------------------------------------------------------------------
section '.data' data readable writeable

; @book-begin vars
ImageHandle     dq      0               ; dq = one 64-bit value
SystemTable     dq      0
; @book-end

; @book-begin hello
; UEFI text uses 16 bits per character (UCS-2). FASM's "du" directive
; stores each character of a string as 16 bits. 13, 10 is carriage
; return and line feed (start a new line); the final 0 ends the string.
hello   du      'Hello from SP-DOS!', 13, 10, 0
; @book-end

; ---------------------------------------------------------------------------
; The relocation section. The firmware may load us at any address, and
; this table lists the places in the program that would need adjusting if
; it does. All our references to labels are relative to the instruction
; that uses them (RIP-relative), so the list is empty, but the section must
; exist for the firmware to accept the program wherever it puts it.
; ---------------------------------------------------------------------------
section '.reloc' fixups data discardable
