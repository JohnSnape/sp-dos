; ===========================================================================
; SP-DOS - uefi.inc
;
; Where things are inside the UEFI firmware's tables.
;
; The firmware describes its services with tables of 64-bit pointers. To
; call a service we load the table's address, add the offset of the entry
; we want, and call through the pointer stored there. This file names those
; offsets so the code can say SYSTEM_TABLE.ConOut instead of 64.
;
; The offsets come from the UEFI specification. The system table and the
; tables of services start with a 24-byte header (signature, revision, size,
; checksum), so their first useful entry is at offset 24. The tables for
; devices have no header.
; ===========================================================================

; ---------------------------------------------------------------------------
; Status codes. A UEFI service returns one of these in RAX. Zero is
; success; errors have the top bit set (they are negative as signed
; numbers), so "test rax, rax / js error" catches every error.
; ---------------------------------------------------------------------------
EFI_SUCCESS             = 0

; ---------------------------------------------------------------------------
; EFI_SYSTEM_TABLE: the firmware hands us this table's address when it
; starts our program (in RDX). Everything else is reached from here.
; ---------------------------------------------------------------------------
; @book-begin systable
SYSTEM_TABLE.FirmwareVendor     = 24    ; pointer to a 16-bit text string
SYSTEM_TABLE.FirmwareRevision   = 32    ; 32-bit number
SYSTEM_TABLE.ConInHandle        = 40
SYSTEM_TABLE.ConIn              = 48    ; keyboard (chapter 4)
SYSTEM_TABLE.ConOutHandle       = 56
SYSTEM_TABLE.ConOut             = 64    ; screen text output
SYSTEM_TABLE.StdErrHandle       = 72
SYSTEM_TABLE.StdErr             = 80
SYSTEM_TABLE.RuntimeServices    = 88    ; services that last forever
SYSTEM_TABLE.BootServices       = 96    ; services for programs like ours
SYSTEM_TABLE.NumTableEntries    = 104
SYSTEM_TABLE.ConfigTable        = 112
; @book-end

; ---------------------------------------------------------------------------
; EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL: text on the screen. Every function here
; takes the protocol's own address as its first argument ("This").
; ---------------------------------------------------------------------------
TEXT_OUTPUT.Reset               = 0
TEXT_OUTPUT.OutputString        = 8     ; (This, string)
TEXT_OUTPUT.TestString          = 16
TEXT_OUTPUT.QueryMode           = 24
TEXT_OUTPUT.SetMode             = 32
TEXT_OUTPUT.SetAttribute        = 40
TEXT_OUTPUT.ClearScreen         = 48
TEXT_OUTPUT.SetCursorPosition   = 56
TEXT_OUTPUT.EnableCursor        = 64
TEXT_OUTPUT.Mode                = 72

; ---------------------------------------------------------------------------
; EFI_BOOT_SERVICES: memory, events, protocols, loading programs. Only the
; entries SP-DOS uses so far are named; more are added as chapters need
; them.
; ---------------------------------------------------------------------------
BOOT_SERVICES.SetWatchdogTimer  = 256   ; (Timeout, Code, DataSize, Data)
