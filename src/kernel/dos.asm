; ===========================================================================
; SP-DOS - kernel\dos.asm
;
; Chapter 7: the SP-DOS call table, our INT 21h.
;
; Everything that wants a service from the kernel (COMMAND, and every
; program) calls one routine, dos_call, with a function number in EAX.
; dos_call looks the number up in a table of addresses and jumps to the
; routine that does the work. That routine returns straight to the caller,
; with the carry flag clear for success, or set with an error code in RAX.
;
; Most of the console functions are thin wrappers: they call the firmware
; layer's routine and clear the carry flag.
; ===========================================================================

section '.text' code executable readable

; @book-begin dispatch
; ---------------------------------------------------------------------------
; dos_call: the one entry point. EAX = function number; arguments in RCX,
; RDX, R8, R9 are passed through untouched.
; ---------------------------------------------------------------------------
dos_call:
        cmp     eax, DOS_FUNCTIONS
        jae     dos_bad                 ; no such function
        lea     r10, [DosTable]
        jmp     qword [r10 + rax*8]     ; jump (not call): the routine
                                        ; returns straight to our caller

; A function number that isn't in use.
dos_bad:
        mov     eax, ERR_BAD_FUNCTION
        stc
        ret

; The table: one address for each function number, in order.
section '.data' data readable writeable

DosTable:
        dq      dos_version             ; 0x00 DOS_VERSION
        dq      dos_putc                ; 0x01 DOS_PUTC
        dq      dos_puts                ; 0x02 DOS_PUTS
        dq      dos_getkey              ; 0x03 DOS_GETKEY
        dq      dos_readline            ; 0x04 DOS_READLINE
        dq      dos_clear               ; 0x05 DOS_CLEAR
        dq      dos_color               ; 0x06 DOS_COLOR
        dq      dos_goto                ; 0x07 DOS_GOTO
        dq      dos_where               ; 0x08 DOS_WHERE
        dq      dos_putdec              ; 0x09 DOS_PUTDEC
        dq      dos_puthex              ; 0x0A DOS_PUTHEX
        dq      dos_errmsg              ; 0x0B DOS_ERRMSG
        dq      dos_screen              ; 0x0C DOS_SCREEN
        dq      dos_restart             ; 0x0D DOS_RESTART
        dq      dos_shutdown            ; 0x0E DOS_SHUTDOWN
        dq      dos_eputs               ; 0x0F DOS_EPUTS
        dq      dos_alloc               ; 0x10 DOS_ALLOC
        dq      dos_free                ; 0x11 DOS_FREE
        dq      dos_resize              ; 0x12 DOS_RESIZE
        dq      dos_meminfo             ; 0x13 DOS_MEMINFO
        dq      dos_sysmem              ; 0x14 DOS_SYSMEM
        dq      dos_alloclow            ; 0x15 DOS_ALLOCLOW
        dq      dos_bad, dos_bad        ; 0x16-0x17 (unused)
        dq      dos_getdate             ; 0x18 DOS_GETDATE
        dq      dos_setdate             ; 0x19 DOS_SETDATE
        dq      dos_settime             ; 0x1A DOS_SETTIME
        dq      dos_datestr             ; 0x1B DOS_DATESTR
        dq      dos_timestr             ; 0x1C DOS_TIMESTR
        dq      dos_parsedate           ; 0x1D DOS_PARSEDATE
        dq      dos_parsetime           ; 0x1E DOS_PARSETIME
        dq      dos_bad                 ; 0x1F (unused)
        dq      dos_resolve             ; 0x20 DOS_RESOLVE
        dq      dos_getprefix           ; 0x21 DOS_GETPREFIX
        dq      dos_setprefix           ; 0x22 DOS_SETPREFIX
        dq      dos_volume              ; 0x23 DOS_VOLUME
        dq      dos_volspace            ; 0x24 DOS_VOLSPACE
        dq      dos_rescan              ; 0x25 DOS_RESCAN
        dq      10 dup (dos_bad)        ; 0x26-0x2F (unused)
        dq      dos_open                ; 0x30 DOS_OPEN
        dq      dos_create              ; 0x31 DOS_CREATE
        dq      dos_close               ; 0x32 DOS_CLOSE
        dq      dos_read                ; 0x33 DOS_READ
        dq      dos_write               ; 0x34 DOS_WRITE
        dq      dos_seek                ; 0x35 DOS_SEEK
        dq      dos_fileinfo            ; 0x36 DOS_FILEINFO
        dq      dos_flush               ; 0x37 DOS_FLUSH
        dq      dos_opendir             ; 0x38 DOS_OPENDIR
        dq      dos_readdir             ; 0x39 DOS_READDIR
        dq      dos_mkdir               ; 0x3A DOS_MKDIR
        dq      dos_delete              ; 0x3B DOS_DELETE
        dq      dos_rename              ; 0x3C DOS_RENAME
        dq      dos_setattr             ; 0x3D DOS_SETATTR
        dq      dos_redirect            ; 0x3E DOS_REDIRECT
        dq      dos_restore             ; 0x3F DOS_RESTORE
        dq      prog_exec               ; 0x40 DOS_EXEC
        dq      prog_exit               ; 0x41 DOS_EXIT
        dq      6 dup (dos_bad)         ; 0x42-0x47 (unused)
        dq      dos_getenv              ; 0x48 DOS_GETENV
        dq      dos_setenv              ; 0x49 DOS_SETENV
        dq      dos_envenum             ; 0x4A DOS_ENVENUM
        dq      5 dup (dos_bad)         ; 0x4B-0x4F (unused)
        dq      std_is_console          ; 0x50 DOS_ISCONSOLE
        dq      dos_keypeek             ; 0x51 DOS_KEYPEEK
        dq      dos_diskinfo            ; 0x52 DOS_DISKINFO
        dq      dos_readblock           ; 0x53 DOS_READBLOCK
        dq      dos_writeblock          ; 0x54 DOS_WRITEBLOCK
        dq      dos_remount             ; 0x55 DOS_REMOUNT
        dq      dos_sysinfo             ; 0x56 DOS_SYSINFO
        dq      dos_textmode            ; 0x57 DOS_TEXTMODE
        dq      dos_setmode             ; 0x58 DOS_SETMODE
        dq      dos_guard               ; 0x59 DOS_GUARD
        dq      fw_wait                 ; 0x5A DOS_WAIT
        dq      dos_gfxinfo             ; 0x5B DOS_GFXINFO
        dq      dos_blt                 ; 0x5C DOS_BLT
        dq      dos_diskname            ; 0x5D DOS_DISKNAME
        dq      dos_partinfo            ; 0x5E DOS_PARTINFO
        dq      dos_bootadd             ; 0x5F DOS_BOOTADD
        dq      dos_connect             ; 0x60 DOS_CONNECT
        dq      3 dup (dos_bad)         ; 0x61-0x63 (unused)
        dq      dos_gfxmode             ; 0x64 DOS_GFXMODE
        dq      dos_setgfx              ; 0x65 DOS_SETGFX
        dq      dos_setfont             ; 0x66 DOS_SETFONT
; @book-end

section '.text' code executable readable

; ---------------------------------------------------------------------------
; wrap: make an SP-DOS function that just calls another routine and
; reports success. (ADD changes the flags, so CLC comes after it.)
; ---------------------------------------------------------------------------
macro wrap name, routine
{
name:
        sub     rsp, 40
        call    routine
        add     rsp, 40
        clc
        ret
}

; wrapc: the same, but for a routine that reports errors itself with the
; carry flag: LEA gives back the stack space without touching the flags.
macro wrapc name, routine
{
name:
        sub     rsp, 40
        call    routine
        lea     rsp, [rsp + 40]
        ret
}

wrap    dos_getkey, con_getkey
wrapc   dos_keypeek, con_peekkey
wrapc   dos_diskinfo, disk_info
wrapc   dos_readblock, disk_read
wrapc   dos_writeblock, disk_write
wrapc   dos_remount, disk_remount
wrapc   dos_sysinfo, fw_sysinfo
wrapc   dos_textmode, con_mode_info
wrapc   dos_setmode, con_set_mode
wrapc   dos_guard, disk_guard
wrapc   dos_gfxinfo, gfx_info
wrapc   dos_blt, gfx_draw
wrapc   dos_gfxmode, gfx_mode_info
wrapc   dos_setgfx, px_start
wrapc   dos_setfont, px_font
wrapc   dos_diskname, disk_name
wrapc   dos_partinfo, disk_part
wrapc   dos_bootadd, disk_boot_add
wrapc   dos_connect, disk_connect
wrap    dos_clear, con_clear
wrap    dos_color, con_color
wrap    dos_goto, con_goto
wrap    dos_where, con_where
wrapc   dos_alloc, mem_alloc
wrapc   dos_free, mem_free
wrapc   dos_resize, mem_resize
wrapc   dos_meminfo, mem_info
wrapc   dos_alloclow, low_alloc
wrapc   dos_sysmem, fw_memory_map
wrapc   dos_getdate, time_get
wrapc   dos_setdate, time_set_date
wrapc   dos_settime, time_set_time
wrap    dos_datestr, date_to_str
wrap    dos_timestr, time_to_str
wrapc   dos_parsedate, str_to_date
wrapc   dos_parsetime, str_to_time
wrapc   dos_resolve, path_resolve
wrapc   dos_getprefix, prefix_get
wrapc   dos_setprefix, prefix_set
wrapc   dos_volume, vol_entry
wrapc   dos_volspace, vol_space
wrapc   dos_rescan, vol_scan
wrapc   dos_open, file_open
wrapc   dos_create, file_create
wrapc   dos_close, file_close
wrapc   dos_read, file_read
wrapc   dos_write, file_write
wrapc   dos_seek, file_seek
wrapc   dos_fileinfo, file_info
wrapc   dos_flush, file_flush
wrapc   dos_opendir, file_opendir
wrapc   dos_readdir, file_readdir
wrapc   dos_mkdir, file_mkdir
wrapc   dos_delete, file_delete
wrapc   dos_rename, file_rename
wrapc   dos_setattr, file_setattr
wrapc   dos_redirect, std_redirect
wrapc   dos_restore, std_restore
; (DOS_PUTC, DOS_PUTS, DOS_EPUTS, DOS_PUTDEC, DOS_PUTHEX and DOS_READLINE
; are in kernel\stdio.asm: they follow standard input and output.)
wrapc   dos_getenv, env_get
wrapc   dos_setenv, env_set
wrapc   dos_envenum, env_enum

; DOS_VERSION: RAX = major * 256 + minor.
dos_version:
        mov     eax, SPDOS_MAJOR * 256 + SPDOS_MINOR
        clc
        ret

; DOS_SCREEN: RAX = columns, RDX = rows.
dos_screen:
        mov     rax, [ScreenCols]
        mov     rdx, [ScreenRows]
        clc
        ret

; @book-begin errmsg
; ---------------------------------------------------------------------------
; DOS_ERRMSG: RCX = error code. Returns RAX = a message in words.
; The messages are stored one after another, each ending in a 0; the
; routine skips over RCX of them to find the right one.
; ---------------------------------------------------------------------------
dos_errmsg:
        cmp     rcx, ERR_LAST
        jbe     .known
        lea     rax, [m_unknown]
        clc
        ret
.known:
        lea     rax, [ErrorMessages]
.skip:
        test    rcx, rcx
        jz      .found
.to_end:
        inc     rax                     ; step past this message...
        cmp     byte [rax - 1], 0
        jne     .to_end                 ; ...and its 0
        dec     rcx
        jmp     .skip
.found:
        clc
        ret
; @book-end

section '.data' data readable writeable

; One message per error code, in the same order as errors.inc.
ErrorMessages:
        db      'No error', 0                                   ; 0
        db      'Unknown SP-DOS function', 0                    ; 1
        db      'File not found', 0                             ; 2
        db      'Path not found', 0                             ; 3
        db      'Too many files open', 0                        ; 4
        db      'Access denied', 0                              ; 5
        db      'File is not open', 0                           ; 6
        db      'Not enough memory', 0                          ; 7
        db      'Not a memory block', 0                         ; 8
        db      'Not a valid name', 0                           ; 9
        db      'Already exists', 0                             ; 10
        db      'Folder is not empty', 0                        ; 11
        db      'File is locked', 0                             ; 12
        db      'Volume is full', 0                             ; 13
        db      'No such volume', 0                             ; 14
        db      'Not a folder', 0                               ; 15
        db      'Is a folder', 0                                ; 16
        db      'Prefix is not set', 0                          ; 17
        db      'That prefix can''t be changed', 0              ; 18
        db      'Not a valid number', 0                         ; 19
        db      'Not a valid date or time', 0                   ; 20
        db      'Not an SP-DOS program', 0                      ; 21
        db      'The firmware reported an error', 0             ; 22
        db      'End of file', 0                                ; 23
        db      'The volume can''t be written to', 0            ; 24
        db      'Too many programs running', 0                  ; 25
        db      'Can''t move to another volume', 0              ; 26
        db      'No such disk', 0                               ; 27
        db      'Protected (one of this PC''s own disks; see GUARD)', 0 ; 28
m_unknown db    'Unknown error', 0
