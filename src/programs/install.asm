; ===========================================================================
; SP-DOS - programs\install.asm
;
; INSTALL: put SP-DOS on the computer's hard drive, in a partition of its own,
; with other partitions for data if that's wanted.
;
;   INSTALL               explain, show the drives, ask, and do it
;   INSTALL -?            only explain
;   INSTALL -UNDO file    put back a partition table INSTALL saved
;
; The rules it keeps:
;   - Nothing is written before two questions have been answered with a whole
;     word each. Enter alone always stops.
;   - What's on the drive stays, unless the user chooses to erase all of it.
;   - The old partition table is saved in a file on the disk SP-DOS started
;     from, before anything else is written. If the new one can't be read back
;     just as it was written, the old one is put back.
;   - The disk SP-DOS started from can't be chosen. Nor can a USB stick.
;
; Its parts are in the folder install:
;   gpt.asm       partition tables: read, check, plan, write
;   screens.asm   what it shows and asks
;   save.asm      the old table: saving it, and -UNDO
;   copy.asm      the new volumes, and the files
; ===========================================================================

include 'program.inc'

        program main

MB_BLOCKS       = 2048                  ; blocks of 512 bytes in 1 MB
MB_MIN          = 100                   ; the smallest partition INSTALL makes
MB_MAX          = 2097151               ; the biggest: FAT32 has 32 bits for
                                        ; the number of blocks
DRIVE_MAX       = 16
PLAN_MAX        = 10                    ; SP-DOS's partition and 9 for data

; A drive INSTALL can use.
DR.Dev          = 0
DR.Table        = 8                     ; what read_table said about it
DR.Blocks       = 16
DR.Name         = 24                    ; the disk's own name
DR_SIZE         = 88

; A partition to be made.
PL.Start        = 0                     ; its first block
PL.Blocks       = 8
PL.Kind         = 16                    ; PART_SYSTEM or PART_DATA
PL.Guid         = 24
PL.Entry        = 40                    ; its number in the table, from 0
PL.Dev          = 48                    ; its device number, once it's there
PL.Name         = 56                    ; the volume's name
PL_SIZE         = 72

macro say [text]
{
        dos     DOS_PUTS, addr text
}

; ---------------------------------------------------------------------------
; main: RCX = the command line. Returns RAX = 0 done, 1 stopped by the user
; (nothing was changed), 2 something went wrong.
; ---------------------------------------------------------------------------
main:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        lea     rdx, [Arg]
        call    arg_next
        jc      .start
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .not_letter
        cmp     al, '?'
        je      .help
        jmp     .bad_option
.not_letter:
        lea     rcx, [Arg]
        lea     rdx, [w_undo]
        call    str_compare
        test    eax, eax
        jnz     .bad_option
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .usage
        call    undo
        jmp     .out
.bad_option:
        lea     rcx, [Arg]
        call    bad_option
        mov     eax, 2
        jmp     .out
.usage:
        dos     DOS_EPUTS, addr t_usage
        mov     eax, 2
        jmp     .out
.help:
        say     t_intro, t_usage
        xor     eax, eax
        jmp     .out

        ; --- Nothing is written in this part -------------------------------------
.start:
        dos     DOS_ISCONSOLE, STDIN    ; the answers must be a person's
        jc      .no_person
        test    rax, rax
        jz      .no_person
        say     t_intro
        lea     rcx, [t_look]
        lea     rdx, [w_yes]
        call    ask_word
        jc      .stopped
        say     t_looking
        dos     DOS_CONNECT             ; (the firmware may not have found all)
        call    source_files            ; what there is to copy
        jc      .failed
        call    find_system             ; is SP-DOS on this PC already?
        jc      .no_system
        call    offer_update
        jc      .stopped
        test    eax, eax
        jnz     .update
.no_system:
        call    show_drives
        jc      .out
        call    choose_drive
        jc      .stopped
        call    choose_room
        jc      .stopped
        call    choose_sizes
        jc      .stopped
        call    show_plan
        lea     rcx, [t_first]          ; the first question
        lea     rdx, [w_yes]
        call    ask_word
        jc      .stopped
        call    last_question           ; the second
        jc      .stopped

        ; --- From here on, the drive is changed -----------------------------------
        call    save_table
        jc      .failed_safe
        call    guard_off
        call    write_plan
        jc      .guard_fail
        call    make_volumes
        jc      .guard_fail
        call    copy_system
        jc      .guard_fail
        call    write_startup
        jc      .guard_fail
        dos     DOS_FLUSH
        call    boot_list
        call    guard_back
        call    show_end
        xor     eax, eax
        jmp     .out

        ; --- SP-DOS is there already: new files only ------------------------------
.update:
        call    guard_off
        call    copy_system
        jc      .guard_fail
        dos     DOS_FLUSH
        call    guard_back
        say     t_updated
        xor     eax, eax
        jmp     .out

.guard_fail:
        call    guard_back
        jmp     .failed
.failed_safe:
        say     t_unchanged
.failed:
        mov     eax, 2
        jmp     .out
.no_person:
        dos     DOS_EPUTS, addr t_noperson
        mov     eax, 2
        jmp     .out
.stopped:
        say     t_unchanged
        mov     eax, 1
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; guard_off, guard_back: GUARD is in the way while INSTALL writes. After it,
; it's as it was.
guard_off:
        sub     rsp, 40
        dos     DOS_GUARD, -1
        mov     [OldGuard], rax
        mov     [OldSystem], rdx
        dos     DOS_GUARD, 0
        dos     DOS_GUARD, 2
        add     rsp, 40
        ret
guard_back:
        sub     rsp, 40
        dos     DOS_GUARD, [OldGuard]
        mov     rcx, [OldSystem]
        add     rcx, 2
        dos     DOS_GUARD, rcx
        add     rsp, 40
        ret

include 'install\gpt.asm'
include 'install\screens.asm'
include 'install\save.asm'
include 'install\copy.asm'
include 'install\text.asm'
include 'lib\proglib.asm'
include 'lib\mkfat.asm'
include 'lib\boxmap.asm'
include 'lib\mapfont.asm'
include '..\lib\string.asm'

; Variables and buffers (reserved: no room in the file).
align 8
OldGuard        dq      ?
OldSystem       dq      ?
DriveN          dq      ?               ; how many drives can be used
Drive           dq      ?               ; the one chosen: its DR record
Whole           dq      ?               ; 1: erase the whole drive
PlanN           dq      ?               ; how many partitions to make
DataN           dq      ?
LeftMB          dq      ?               ; what's still free while asking
NextStart       dq      ?
Seed            dq      ?
Arg             rb      LINE_MAX + 1
Answer          rb      LINE_MAX + 1
SysName         rb      48
Drives          rb      DRIVE_MAX * DR_SIZE
Plan            rb      PLAN_MAX * PL_SIZE
        gpt_data
        copy_data
        mkfat_data
        map_data
