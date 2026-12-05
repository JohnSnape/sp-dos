; ===========================================================================
; SP-DOS - boot.asm
;
; Chapter 1: the smallest UEFI program.
;
; When a PC with UEFI firmware starts, the firmware looks on each disk for
; a file named \EFI\BOOT\BOOTX64.EFI, loads it into memory and calls it like
; a subroutine. This file is that program.
;
; Right now it does the least a UEFI program can do: it starts, reports
; "success" and returns. The firmware gets control back and carries on
; with the next thing on its boot list. Every later chapter grows this file
; (and the files it includes) into SP-DOS.
; ===========================================================================

; Tell FASM what kind of file to produce. "PE64" is the 64-bit Windows
; program format, which UEFI also uses; "EFI" marks it as a UEFI
; application rather than a Windows program.
format PE64 EFI

; The label where the firmware starts running our code.
entry start

; ---------------------------------------------------------------------------
; The code section. "executable" and "readable" describe how the memory
; holding it may be used.
; ---------------------------------------------------------------------------
section '.text' code executable readable

; @book-begin smallest
start:
        ; The firmware passes two values in registers (chapter 2 uses
        ; them): RCX = our image handle, RDX = the system table.
        ;
        ; A UEFI program returns a status code in RAX. Zero means
        ; EFI_SUCCESS. Writing EAX also clears the top half of RAX, so
        ; this one instruction sets all 64 bits to zero.
        xor     eax, eax

        ; Return to the firmware, which called us.
        ret
; @book-end

; ---------------------------------------------------------------------------
; The relocation section. The firmware may load us at any address, and
; this table lists the places in the program that would need adjusting if
; it does. We have none yet, but the section must exist for the firmware
; to accept the program wherever it puts it.
; ---------------------------------------------------------------------------
section '.reloc' fixups data discardable
