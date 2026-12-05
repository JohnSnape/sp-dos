; ===========================================================================
; SP-DOS - errors.inc
;
; Error codes. When an SP-DOS call fails, it returns with the carry flag
; set and one of these numbers in RAX. DOS_ERRMSG turns a number into a
; message in words (kernel\dos.asm holds the messages, in the same order).
; ===========================================================================

ERR_NONE            = 0
ERR_BAD_FUNCTION    = 1     ; no SP-DOS call has that number
ERR_NOT_FOUND       = 2     ; file not found
ERR_PATH_NOT_FOUND  = 3     ; a folder in the path doesn't exist
ERR_TOO_MANY_OPEN   = 4     ; no free file handles
ERR_ACCESS_DENIED   = 5     ; not allowed (for example, a folder as a file)
ERR_BAD_HANDLE      = 6     ; that file handle isn't open
ERR_NO_MEMORY       = 7     ; not enough memory
ERR_BAD_ADDRESS     = 8     ; that isn't a block from the memory manager
ERR_BAD_NAME        = 9     ; the name or path isn't written correctly
ERR_EXISTS          = 10    ; something with that name is already there
ERR_NOT_EMPTY       = 11    ; the folder isn't empty
ERR_LOCKED          = 12    ; the file is locked (read-only)
ERR_DISK_FULL       = 13    ; no room left on the volume
ERR_NO_VOLUME       = 14    ; no volume with that name is online
ERR_NOT_FOLDER      = 15    ; expected a folder, found a file
ERR_IS_FOLDER       = 16    ; expected a file, found a folder
ERR_PREFIX_NOT_SET  = 17    ; that numbered prefix is empty
ERR_PREFIX_FIXED    = 18    ; */ and 0/ can't be changed
ERR_BAD_NUMBER      = 19    ; not a number, or out of range
ERR_BAD_DATE        = 20    ; not a valid date or time
ERR_BAD_PROGRAM     = 21    ; not an SP-DOS program file
ERR_FIRMWARE        = 22    ; the firmware reported a problem
ERR_END_OF_FILE     = 23    ; nothing more to read
ERR_WRITE_PROTECTED = 24    ; the volume can't be written to
ERR_TOO_DEEP        = 25    ; too many programs running inside each other
ERR_OTHER_VOLUME    = 26    ; it can only move within its own volume
ERR_NO_DISK         = 27    ; no block device with that number
ERR_GUARDED         = 28    ; one of the PC's own disks: GUARD OFF to write
ERR_LAST            = 28
