; ===========================================================================
; SP-DOS - dos.inc
;
; The SP-DOS calls: what programs (and COMMAND) use to ask the kernel for
; something. Every call goes through one entry point:
;
;     put the function number in EAX, the arguments in RCX, RDX, R8, R9,
;     then call the kernel's entry point.
;
;     On return: carry flag clear = success, results in RAX (and RDX).
;                carry flag set   = failure, an error code in RAX
;                                   (see errors.inc).
;
; The same registers are kept or changed as for any firmware call.
; Functions are numbered in groups of related calls; unused numbers inside
; a group return ERR_BAD_FUNCTION.
; ===========================================================================

; --- 0x00 Console -----------------------------------------------------------
DOS_VERSION     = 0x00  ; -> RAX = major * 256 + minor
DOS_PUTC        = 0x01  ; CL = character
DOS_PUTS        = 0x02  ; RCX = string (to standard output, handle 1)
DOS_GETKEY      = 0x03  ; -> EAX = character + scan code * 65536
DOS_READLINE    = 0x04  ; RCX = buffer, RDX = most characters -> RAX = length
DOS_CLEAR       = 0x05  ; clear the screen
DOS_COLOR       = 0x06  ; RCX = foreground + background * 16
DOS_GOTO        = 0x07  ; RCX = column, RDX = row
DOS_WHERE       = 0x08  ; -> RAX = column, RDX = row
DOS_PUTDEC      = 0x09  ; RCX = number, RDX = 1 for commas
DOS_PUTHEX      = 0x0A  ; RCX = number, RDX = digits
DOS_ERRMSG      = 0x0B  ; RCX = error code -> RAX = message (a string)
DOS_SCREEN      = 0x0C  ; -> RAX = columns, RDX = rows
DOS_RESTART     = 0x0D  ; restart the computer (doesn't return)
DOS_SHUTDOWN    = 0x0E  ; switch the computer off (doesn't return)
DOS_EPUTS       = 0x0F  ; RCX = string: print to handle 2 (errors: the screen)

; --- 0x10 Memory --------------------------------------------------------------
DOS_ALLOC       = 0x10  ; RCX = bytes -> RAX = address of the block
DOS_FREE        = 0x11  ; RCX = block
DOS_RESIZE      = 0x12  ; RCX = block, RDX = new size -> RAX = block (may move)
DOS_MEMINFO     = 0x13  ; RCX = 6-quadword table: heap size, used, free,
                        ;       largest free block, blocks in use, spare
DOS_SYSMEM      = 0x14  ; -> RAX = the computer's RAM, RDX = RAM still free
DOS_ALLOCLOW    = 0x15  ; RCX = bytes -> RAX = address of a block, all zeros,
                        ;       below 2 GB, where code may run; it's freed
                        ;       when the program ends, not with
                        ;       DOS_FREE (chapter 29)

; --- 0x18 Time ----------------------------------------------------------------
; A date is packed as year * 65536 + month * 256 + day, a time as
; hour * 65536 + minute * 256 + second.
DOS_GETDATE     = 0x18  ; -> RAX = date, RDX = time
DOS_SETDATE     = 0x19  ; RCX = date
DOS_SETTIME     = 0x1A  ; RCX = time
DOS_DATESTR     = 0x1B  ; RCX = date, RDX = buffer (24) -> "Friday 2026-11-27"
DOS_TIMESTR     = 0x1C  ; RCX = time, RDX = buffer (9)  -> "14:05:09"
DOS_PARSEDATE   = 0x1D  ; RCX = text "2026-11-27" -> RAX = date
DOS_PARSETIME   = 0x1E  ; RCX = text "14:05" or "14:05:09" -> RAX = time

; --- 0x20 Volumes, pathnames and prefixes -----------------------------------
; Prefix numbers: 0-9 are 0/ to 9/, 10 is */, 11 is the working prefix.
DOS_RESOLVE     = 0x20  ; RCX = pathname, RDX = buffer (256), R8 = 1 to allow
                        ;       * and ? in the last name -> a full pathname
DOS_GETPREFIX   = 0x21  ; RCX = prefix number, RDX = buffer (257) -> RAX = length
DOS_SETPREFIX   = 0x22  ; RCX = prefix number, RDX = path ("/" clears 1-9)
DOS_VOLUME      = 0x23  ; RCX = 0, 1, 2... -> RAX = volume entry (its name
                        ;       first), RDX = flags (1 = boot volume)
DOS_VOLSPACE    = 0x24  ; RCX = 0, 1, 2... -> RAX = size, RDX = free (bytes)
DOS_RESCAN      = 0x25  ; look for volumes again
PREFIX_STAR     = 10
PREFIX_WORK     = 11
VOL_BOOT        = 1     ; DOS_VOLUME flag: SP-DOS started from this volume
VOL_INTERNAL    = 2     ; DOS_VOLUME flag: on one of the PC's own disks
                        ;       (chapter 25: protected while GUARD is on)
VOL_SYSTEM      = 4     ; DOS_VOLUME flag: the partition INSTALL made for SP-DOS
                        ;       (protected while GUARD SYSTEM is on)

; --- 0x30 Files -------------------------------------------------------------
; Handles 0, 1 and 2 are the keyboard, the screen and the screen (errors).
DOS_OPEN        = 0x30  ; RCX = pathname, RDX = 1 read, 2 write, 3 both -> RAX = handle
DOS_CREATE      = 0x31  ; RCX = pathname -> RAX = handle (an existing file is emptied)
DOS_CLOSE       = 0x32  ; RCX = handle
DOS_READ        = 0x33  ; RCX = handle, RDX = buffer, R8 = bytes -> RAX = read (0: end)
DOS_WRITE       = 0x34  ; RCX = handle, RDX = bytes, R8 = how many -> RAX = written
DOS_SEEK        = 0x35  ; RCX = handle, RDX = distance, R8 = 0 start, 1 here, 2 end
                        ;       -> RAX = new position
DOS_FILEINFO    = 0x36  ; RCX = pathname, RDX = 32-byte record: size, attributes,
                        ;       created date/time, modified date/time
DOS_FLUSH       = 0x37  ; write out everything waiting in memory
DOS_OPENDIR     = 0x38  ; RCX = folder's pathname -> RAX = handle
DOS_READDIR     = 0x39  ; RCX = handle, RDX = record (288 bytes): the 32-byte
                        ;       file information, then the name (carry: no more)
DOS_MKDIR       = 0x3A  ; RCX = pathname: make a folder
DOS_DELETE      = 0x3B  ; RCX = pathname: a file, or an empty folder
DOS_RENAME      = 0x3C  ; RCX = pathname, RDX = new name (same folder), or
                        ;       a new pathname on the same volume (moves it), or
                        ;       RCX = /VOLUME, RDX = /NEWNAME
DOS_SETATTR     = 0x3D  ; RCX = pathname, RDX = attributes on, R8 = attributes off
DOS_REDIRECT    = 0x3E  ; RCX = 0, 1 or 2, RDX = an open file's handle: from now on
                        ;       handle RCX is that file
DOS_RESTORE     = 0x3F  ; RCX = 0, 1 or 2: close the file, back to the console
FILE_READ_ONLY  = 0x01  ; (attributes: as the firmware numbers them)
FILE_DIRECTORY  = 0x10
STDIN           = 0
STDOUT          = 1
STDERR          = 2
OPEN_READ       = 1
OPEN_WRITE      = 2
DIRENT_SIZE     = 288
FI_SIZE         = 32
; The file information record (DOS_FILEINFO; DOS_READDIR adds the name).
FI.Size         = 0     ; length in bytes
FI.Attr         = 8     ; FILE_READ_ONLY, FILE_DIRECTORY...
FI.CDate        = 16    ; created: packed date (32 bits)
FI.CTime        = 20    ;          packed time
FI.MDate        = 24    ; modified
FI.MTime        = 28
FI.Name         = 32    ; (folder entries only)

; --- 0x40 Programs (chapter 17) --------------------------------------------
DOS_EXEC        = 0x40  ; RCX = a program's pathname, RDX = its command line
                        ;       -> RAX = the program's exit code once it ends
DOS_EXIT        = 0x41  ; RCX = exit code: end this program now (no return)

; --- 0x48 Environment -------------------------------------------------------
DOS_GETENV      = 0x48  ; RCX = name -> RAX = value (carry: not set)
DOS_SETENV      = 0x49  ; RCX = name, RDX = value (0 or "" removes it)
DOS_ENVENUM     = 0x4A  ; RCX = 0, 1, 2... -> RAX = "NAME=value" (carry: no more)

; --- 0x50 More calls (chapter 18 on) ----------------------------------------
DOS_ISCONSOLE   = 0x50  ; RCX = handle -> RAX = 1 keyboard/screen, 0 a file
DOS_KEYPEEK     = 0x51  ; -> EAX = a key that's waiting (it stays waiting, for
                        ;       DOS_GETKEY); carry set if none (doesn't wait)
DOS_DISKINFO    = 0x52  ; RCX = device 0, 1, 2... (0 looks again), RDX = a
                        ;       DI_SIZE record (below); carry: no such device
DOS_READBLOCK   = 0x53  ; RCX = device, RDX = first block, R8 = buffer,
                        ;       R9 = how many blocks (64 KB at most)
DOS_WRITEBLOCK  = 0x54  ; the same, writing (chapter 24). Refused for the
                        ;       device SP-DOS started from, and its disk
DOS_REMOUNT     = 0x55  ; RCX = device: after writing its blocks, have the
                        ;       firmware and SP-DOS look at it afresh
                        ;       -> RAX = its number now (it may change)
; DOS_DISKINFO's record (chapter 22).
DI.Blocks       = 0     ; how many blocks
DI.BlockSize    = 8     ; bytes in each
DI.Flags        = 16    ; DISK_ flags, below
DI.Parent       = 24    ; a partition: the device number of its disk (or -1)
DI.Name         = 32    ; the volume on it, if any (up to 39 characters + 0)
DI_SIZE         = 72
DISK_REMOVABLE  = 1
DISK_READ_ONLY  = 2
DISK_PARTITION  = 4
DISK_NO_MEDIA   = 8
DISK_INTERNAL   = 16    ; one of the PC's own disks, which GUARD protects

; --- Real PCs (chapter 25) -------------------------------------------------
DOS_SYSINFO     = 0x56  ; RCX = an SI_SIZE record (below): facts about the
                        ;       firmware and where SP-DOS started from
DOS_TEXTMODE    = 0x57  ; RCX = a text mode -> RAX = columns, RDX = rows
                        ;       (carry: the screen can't use it); RCX = -1
                        ;       -> RAX = the mode in use, RDX = how many
DOS_SETMODE     = 0x58  ; RCX = a text mode: switch to it (clears the screen)
DOS_GUARD       = 0x59  ; RCX = 1 protect the PC's own disks, 0 don't,
                        ;       3 protect SP-DOS's own partition, 2 don't,
                        ;       -1 just ask -> RAX = 1 protected, 0 not;
                        ;       RDX = the same for SP-DOS's own partition
; DOS_SYSINFO's record (chapter 25).
SI.Vendor       = 0     ; who made the firmware (up to 63 characters + 0)
SI.FwRevision   = 64    ; 32 bits: their own revision number
SI.UefiRevision = 68    ; 32 bits: the UEFI version, major * 65536 + minor
SI.SecureBoot   = 72    ; 1 on, 0 off, 0xFF the firmware doesn't say
SI.SetupMode    = 73    ; 1: no Secure Boot keys set up yet (0xFF: doesn't say)
SI.BootDevice   = 80    ; the device SP-DOS started from, as a device path
                        ;       in text (up to 255 characters + 0)
SI.BootFile     = 336   ; SP-DOS's own file on it (up to 127 characters + 0)
SI_SIZE         = 464

; --- Waiting and drawing ---------------------------------------------------
DOS_WAIT        = 0x5A  ; RCX = how long to wait, in microseconds
DOS_GFXINFO     = 0x5B  ; -> RAX = the screen's width in pixels, RDX = its height
                        ;       (carry: this PC can't draw pixels)
DOS_BLT         = 0x5C  ; RCX = a BL_SIZE record (below): copy or fill a
                        ;       rectangle of pixels on the screen
; DOS_BLT's record. Each pixel is 32 bits, 0x00RRGGBB.
BL.Pixels       = 0     ; the address of the pixels in memory
BL.What         = 8     ; one of the three below
BL.X            = 16    ; where on the screen, from its top left corner
BL.Y            = 24
BL.Width        = 32
BL.Height       = 40
BL.Stride       = 48    ; from one row of pixels to the next, in bytes
BL_SIZE         = 56
BLT_FILL        = 0     ; fill the rectangle with the first pixel
BLT_READ        = 1     ; copy from the screen to memory
BLT_DRAW        = 2     ; copy from memory to the screen

DOS_FUNCTIONS   = 0x67  ; one more than the highest number so far

; ---------------------------------------------------------------------------
; dos: make an SP-DOS call in one line, like the uefi macro.
;     dos  DOS_PUTS, addr message
; Arguments go into RCX, RDX, R8, R9 (only four: SP-DOS calls never need
; more). "addr label" passes a label's address.
; ---------------------------------------------------------------------------
macro dos function*, [arg]
{
common
        local n
        n = 0
forward
        if ~ arg eq                     ; (some calls take no arguments)
                if n = 0
                        uefi_arg rcx, arg
                else if n = 1
                        uefi_arg rdx, arg
                else if n = 2
                        uefi_arg r8, arg
                else if n = 3
                        uefi_arg r9, arg
                else
                        err     ; SP-DOS calls take at most four arguments
                end if
                n = n + 1
        end if
common
        mov     eax, function
        call    dos_call
}

; --- Partitions (INSTALL) ----------------------------------------------------
DOS_DISKNAME    = 0x5D  ; RCX = device, RDX = buffer (64) -> the disk's own name,
                        ;       such as "QEMU HARDDISK", or ""
DOS_PARTINFO    = 0x5E  ; RCX = device, RDX = a PI_SIZE record (below);
                        ;       carry: not a partition of a disk
DOS_BOOTADD     = 0x5F  ; RCX = the device of a partition with SP-DOS on it: put
                        ;       it on the PC's list of things to start, RDX = 1
                        ;       first, 0 last
DOS_CONNECT     = 0x60  ; have the firmware look for every disk in and on the PC
                        ;       (many only wake up the one they start from),
                        ;       then look for volumes again
; DOS_PARTINFO's record.
PI.Start        = 0     ; its first block on the disk
PI.Blocks       = 8     ; how many blocks
PI.Number       = 16    ; its number on the disk, from 1
PI.Kind         = 24    ; one of these three
PI.Guid         = 32    ; its own GUID (16 bytes; for an old table, less)
PI_SIZE         = 48
PART_OTHER      = 0
PART_SYSTEM     = 1     ; INSTALL made it for SP-DOS
PART_DATA       = 2     ; INSTALL made it for data
SPDOS_GUID1     = 0x5350444F    ; how the GUIDs of those two start
SPDOS_GUID2     = 0x5353

; --- The screen's resolution (MODE -G) ---------------------------------------
DOS_GFXMODE     = 0x64  ; RCX = a resolution's number -> RAX = width, RDX = height
                        ;       in pixels; -1 -> RAX = the one in use, RDX = how
                        ;       many there are
DOS_SETGFX      = 0x65  ; RCX = a resolution's number, RDX = the size of the
                        ;       letters (0: what suits it): switch to it, with
                        ;       text drawn by SP-DOS. Clears the screen. RAX =
                        ;       the size. DOS_SETMODE goes back to the firmware's
DOS_SETFONT     = 0x66  ; RCX = an FT_SIZE record (below): a typeface for the
                        ;       next DOS_SETGFX; 0: SP-DOS's own again

; DOS_SETFONT's record.
FT.Width        = 0     ; a letter's width and height in pixels
FT.Height       = 8
FT.Letters      = 16    ; the address of 256 letters, in Windows-1252's order.
                        ; Each has its lines from top to bottom, and each line
                        ; fills whole bytes, the leftmost pixel in the highest
                        ; bit of the first
FT_SIZE         = 24
FONT_MIN_W      = 4
FONT_MAX_W      = 32
FONT_MIN_H      = 6
FONT_MAX_H      = 64

