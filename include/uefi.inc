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
SYSTEM_TABLE.Revision           = 8     ; UEFI version: major * 65536 + minor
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

; EFI_SIMPLE_TEXT_OUTPUT_MODE: the table TEXT_OUTPUT.Mode points to. It
; describes the screen as it is right now. Each entry is a 32-bit number.
OUTPUT_MODE.MaxMode             = 0     ; how many text modes there are
OUTPUT_MODE.Mode                = 4     ; the mode in use
OUTPUT_MODE.Attribute           = 8     ; the current colors
OUTPUT_MODE.CursorColumn        = 12    ; where the cursor is
OUTPUT_MODE.CursorRow           = 16
OUTPUT_MODE.CursorVisible       = 20    ; one byte: 1 = shown

; Colors for SetAttribute: foreground + background * 16. The background
; can only be one of the first eight.
COLOR_BLACK         = 0x00
COLOR_BLUE          = 0x01
COLOR_GREEN         = 0x02
COLOR_CYAN          = 0x03
COLOR_RED           = 0x04
COLOR_MAGENTA       = 0x05
COLOR_BROWN         = 0x06
COLOR_LIGHTGRAY     = 0x07
COLOR_DARKGRAY      = 0x08
COLOR_LIGHTBLUE     = 0x09
COLOR_LIGHTGREEN    = 0x0A
COLOR_LIGHTCYAN     = 0x0B
COLOR_LIGHTRED      = 0x0C
COLOR_LIGHTMAGENTA  = 0x0D
COLOR_YELLOW        = 0x0E
COLOR_WHITE         = 0x0F

; ---------------------------------------------------------------------------
; EFI_SIMPLE_TEXT_INPUT_PROTOCOL: the keyboard.
; ---------------------------------------------------------------------------
TEXT_INPUT.Reset                = 0
TEXT_INPUT.ReadKeyStroke        = 8     ; (This, Key) -> EFI_NOT_READY if none
TEXT_INPUT.WaitForKey           = 16    ; an event that fires when a key is ready

; EFI_INPUT_KEY: what ReadKeyStroke fills in, 4 bytes.
INPUT_KEY.ScanCode              = 0     ; 16 bits: a special key, or 0
INPUT_KEY.UnicodeChar           = 2     ; 16 bits: a character, or 0

; Scan codes for the special keys (keys that aren't characters).
SCAN_NULL           = 0x00
SCAN_UP             = 0x01
SCAN_DOWN           = 0x02
SCAN_RIGHT          = 0x03
SCAN_LEFT           = 0x04
SCAN_HOME           = 0x05
SCAN_END            = 0x06
SCAN_INSERT         = 0x07
SCAN_DELETE         = 0x08
SCAN_PAGE_UP        = 0x09
SCAN_PAGE_DOWN      = 0x0A
SCAN_F1             = 0x0B          ; F1 to F10 are 0x0B to 0x14
SCAN_ESC            = 0x17

; EFI_SIMPLE_TEXT_INPUT_EX_PROTOCOL: the keyboard again, with the state of
; Shift, Ctrl and Alt (chapter 28).
TEXT_INPUT_EX.ReadKeyStrokeEx   = 8     ; (This, KeyData) -> EFI_NOT_READY if none
TEXT_INPUT_EX.WaitForKeyEx      = 16
TEXT_INPUT_EX.SetState          = 24    ; (This, &ToggleState)

; EFI_KEY_DATA: what ReadKeyStrokeEx fills in, 12 bytes.
KEY_DATA.Key                    = 0     ; an EFI_INPUT_KEY, as above
KEY_DATA.ShiftState             = 4     ; 32 bits: which of these are down
KEY_DATA.ToggleState            = 8     ; 8 bits: NumLock, CapsLock...

SHIFT_STATE_VALID   = 0x80000000        ; the other bits mean something
RIGHT_ALT_PRESSED   = 0x00000010
LEFT_ALT_PRESSED    = 0x00000020
TOGGLE_STATE_VALID  = 0x80
KEY_STATE_EXPOSED   = 0x40              ; report Shift/Ctrl/Alt on their own
NUM_LOCK_ACTIVE     = 0x02

; ---------------------------------------------------------------------------
; EFI_BOOT_SERVICES: memory, events, protocols, loading programs. Only the
; entries SP-DOS uses so far are named; more are added as chapters need
; them.
; ---------------------------------------------------------------------------
BOOT_SERVICES.AllocatePages     = 40    ; (Type, MemoryType, Pages, &Memory)
BOOT_SERVICES.FreePages         = 48    ; (Memory, Pages)
BOOT_SERVICES.GetMemoryMap      = 56    ; (&Size, Map, &Key, &DescSize, &DescVersion)
BOOT_SERVICES.RaiseTPL          = 24    ; (NewTpl) -> the old level
BOOT_SERVICES.RestoreTPL        = 32    ; (OldTpl)
BOOT_SERVICES.CreateEvent       = 80    ; (Type, NotifyTpl, Function, Context, &Event)
BOOT_SERVICES.SetTimer          = 88    ; (Event, Type, TriggerTime in 100 ns)
BOOT_SERVICES.WaitForEvent      = 96    ; (NumberOfEvents, Events, Index)
BOOT_SERVICES.SignalEvent       = 104   ; (Event)
BOOT_SERVICES.CloseEvent        = 112   ; (Event)

; Events and task priority levels (chapter 28).
EVT_TIMER               = 0x80000000
EVT_NOTIFY_SIGNAL       = 0x00000200
TIMER_PERIODIC          = 1
TPL_APPLICATION         = 4
TPL_CALLBACK            = 8
BOOT_SERVICES.Stall             = 248   ; (Microseconds)
BOOT_SERVICES.SetWatchdogTimer  = 256   ; (Timeout, Code, DataSize, Data)
BOOT_SERVICES.LocateDevicePath  = 184   ; (&Guid, &Path, &Handle)
BOOT_SERVICES.ConnectController = 264  ; (Handle, Driver, RemainingPath, Recursive)
BOOT_SERVICES.DisconnectController = 272 ; (Handle, Driver, Child)

; AllocatePages: how to choose the pages, and what they'll be used for.
ALLOCATE_ANY_PAGES      = 0
ALLOCATE_MAX_ADDRESS    = 1             ; nothing above the address given
ALLOCATE_ADDRESS        = 2             ; exactly at the address given
EFI_LOADER_CODE         = 1             ; a loaded program's code: may be run
EFI_LOADER_DATA         = 2             ; a loaded program's data: may not be run
PAGE_SIZE               = 4096          ; the firmware hands out 4 KB pages

; EFI_MEMORY_DESCRIPTOR: one entry of the memory map. The firmware says how
; big each entry really is (DescriptorSize); use that to step through.
MEMDESC.Type            = 0             ; 32 bits: what the memory is for
MEMDESC.PhysicalStart   = 8
MEMDESC.NumberOfPages   = 24
EFI_CONVENTIONAL_MEMORY = 7             ; free for anyone to use

EFI_BUFFER_TOO_SMALL    = 0x8000000000000005
EFI_LOAD_ERROR          = 0x8000000000000001
EFI_OUT_OF_RESOURCES    = 0x8000000000000009

BOOT_SERVICES.FreePool          = 72    ; (Buffer)
BOOT_SERVICES.HandleProtocol    = 152   ; (Handle, &Guid, &Interface)
BOOT_SERVICES.LocateHandleBuffer = 312  ; (SearchType, &Guid, Key, &Count, &Buffer)
BY_PROTOCOL             = 2             ; LocateHandleBuffer: every handle with...
BOOT_SERVICES.LocateProtocol    = 320   ; (&Guid, 0, &Interface): the first one

; EFI_GRAPHICS_OUTPUT_PROTOCOL: the screen as pixels.
GRAPHICS.QueryMode              = 0     ; (This, Mode, &Size, &Info)
GRAPHICS.SetMode                = 8     ; (This, Mode)
GRAPHICS.Blt                    = 16    ; (This, Pixels, What, SourceX, SourceY,
                                        ;       X, Y, Width, Height, Stride)
GRAPHICS.Mode                   = 24    ; the address of its mode's record
BLT_MOVE                        = 3     ; Blt: copy from one place on the screen
                                        ; to another (the rest: dos.inc)
GRAPHICS_MODE.MaxMode           = 0     ; 32 bits: how many modes there are
GRAPHICS_MODE.Mode              = 4     ; 32 bits: the one in use
GRAPHICS_MODE.Info              = 8     ; the address of more about it
GRAPHICS_INFO.Width             = 4     ; 32 bits
GRAPHICS_INFO.Height            = 8     ; 32 bits

; EFI_DEVICE_PATH_TO_TEXT_PROTOCOL (chapter 25).
PATH_TO_TEXT.ConvertDevicePathToText = 8 ; (Path, DisplayOnly, AllowShortcuts)

; ---------------------------------------------------------------------------
; Files and volumes.
; ---------------------------------------------------------------------------
; EFI_LOADED_IMAGE_PROTOCOL: about our own program.
LOADED_IMAGE.DeviceHandle       = 24    ; the volume we were loaded from
LOADED_IMAGE.FilePath           = 32    ; our file's path on it (a device path)

; EFI_SIMPLE_FILE_SYSTEM_PROTOCOL: one FAT volume.
SIMPLE_FS.OpenVolume            = 8     ; (This, &Root)

; EFI_FILE_PROTOCOL: an open file or folder.
FILE.Open                       = 8     ; (This, &New, Name, Mode, Attributes)
FILE.Close                      = 16    ; (This)
FILE.Delete                     = 24    ; (This) - also closes it
FILE.Read                       = 32    ; (This, &Size, Buffer)
FILE.Write                      = 40    ; (This, &Size, Buffer)
FILE.GetPosition                = 48    ; (This, &Position)
FILE.SetPosition                = 56    ; (This, Position)
FILE.GetInfo                    = 64    ; (This, &Guid, &Size, Buffer)
FILE.SetInfo                    = 72    ; (This, &Guid, Size, Buffer)
FILE.Flush                      = 80    ; (This)

FILE_MODE_READ          = 0x0000000000000001
FILE_MODE_WRITE         = 0x0000000000000002
FILE_MODE_CREATE        = 0x8000000000000000

FILE_READ_ONLY          = 0x01          ; file attributes
FILE_HIDDEN             = 0x02
FILE_SYSTEM             = 0x04
FILE_DIRECTORY          = 0x10
FILE_ARCHIVE            = 0x20

; EFI_FILE_INFO: what GetInfo says about a file (and what a folder's Read
; returns, one per entry).
FILE_INFO.Size                  = 0     ; the size of this record
FILE_INFO.FileSize              = 8     ; the file's length in bytes
FILE_INFO.PhysicalSize          = 16
FILE_INFO.CreateTime            = 24    ; an EFI_TIME
FILE_INFO.LastAccessTime        = 40
FILE_INFO.ModificationTime      = 56
FILE_INFO.Attribute             = 72
FILE_INFO.FileName              = 80    ; 16-bit text

; EFI_FILE_SYSTEM_INFO: what GetInfo says about a whole volume.
FS_INFO.Size                    = 0
FS_INFO.ReadOnly                = 8
FS_INFO.VolumeSize              = 16
FS_INFO.FreeSpace               = 24
FS_INFO.BlockSize               = 32
FS_INFO.VolumeLabel             = 36    ; 16-bit text

EFI_NOT_FOUND           = 0x800000000000000E
EFI_WRITE_PROTECTED     = 0x8000000000000008
EFI_ACCESS_DENIED       = 0x800000000000000F
EFI_VOLUME_FULL         = 0x800000000000000B
EFI_WARN_DELETE_FAILURE = 2             ; a warning: no top bit
; Not the firmware's: our FAT driver's way of saying "protected by GUARD"
; through the firmware-style interface (chapter 25). Statuses with both
; top bits set are free for a program's own use.
EFI_SPDOS_GUARDED       = 0xC000000000000001

; ---------------------------------------------------------------------------
; EFI_RUNTIME_SERVICES: services that last as long as the computer is on.
; ---------------------------------------------------------------------------
RUNTIME_SERVICES.GetTime        = 24    ; (&Time, &Capabilities or 0)
RUNTIME_SERVICES.SetTime        = 32    ; (&Time)
RUNTIME_SERVICES.GetVariable    = 72    ; (Name, &Guid, &Attributes, &Size, Data)
RUNTIME_SERVICES.SetVariable    = 88    ; (Name, &Guid, Attributes, Size, Data)
RUNTIME_SERVICES.ResetSystem    = 104   ; (Type, Status, DataSize, Data)
RESET_COLD              = 0             ; restart the computer
RESET_SHUTDOWN          = 2             ; switch it off

; EFI_TIME: 16 bytes.
EFI_TIME.Year           = 0             ; 16 bits, e.g. 2026
EFI_TIME.Month          = 2             ; 8 bits each from here
EFI_TIME.Day            = 3
EFI_TIME.Hour           = 4
EFI_TIME.Minute         = 5
EFI_TIME.Second         = 6
EFI_TIME.Nanosecond     = 8             ; 32 bits
EFI_TIME.TimeZone       = 12            ; 16 bits
EFI_TIME.Daylight       = 14
