; ===========================================================================
; SP-DOS - program.inc
;
; Chapter 17: everything an SP-DOS program needs. A program starts with
;
;       include 'program.inc'
;       program main            ; main = the label where it starts
;
; and FASM turns it into an .SPX file (see spx.inc). The program is called
; like any routine:
;
;   RCX = the rest of the command line, after the program's name
;   RDX = the program's own full pathname
;
; and ends by returning with its exit code in RAX (0 means all went well),
; or from anywhere with DOS_EXIT. It makes SP-DOS calls with the dos macro,
; exactly as the kernel and COMMAND do.
; ===========================================================================

include 'spdos.inc'
include 'errors.inc'
include 'macros.inc'
include 'dos.inc'
include 'spx.inc'

format binary as 'SPX'
use64

; A program is one block of bytes, so the code and data sections the
; kernel's files ask for mean nothing here: make "section" do nothing.
macro section any& { }

; @book-begin header
; ---------------------------------------------------------------------------
; program: the .SPX header, and the program's way into SP-DOS.
;
; The origin is a deliberately impossible address, 1 TB. Every [label]
; FASM can reach relative to RIP assembles normally, but an address that
; would only work at one place in memory ([label + rbx], or a label used
; as a 32-bit number) doesn't fit in 32 bits there, and FASM stops with
; "value out of range" instead of building a program that would crash.
;
; A full 64-bit address ("dq label", "mov rax, label") would fit, so the
; build also assembles every program a second time at 2 TB (FASM's -d
; option sets SPX_ORG) and checks that the two files are the same. Any
; byte that differs is an address of the program's own, and the build
; stops. (See tools\common.ps1.)
; ---------------------------------------------------------------------------
match =SPX_ORG, SPX_ORG { SPX_ORG equ 0x10000000000 }

macro program start
{
        org     SPX_ORG
SpxFile:
        dd      SPX_SIGNATURE
        dd      SPX_HDR_SIZE
        dq      start - SpxFile         ; where to start
        dq      SpxEnd - SpxFile        ; how much memory, zeros included
SpxDosCall:
        dq      0                       ; filled in by the loader

; dos_call: what the dos macro calls. Jump on to the kernel's entry point,
; wherever the loader says it is.
dos_call:
        jmp     qword [SpxDosCall]

        postpone                        ; (at the very end of the source)
        \{
        align   16
SpxEnd:
        \}
}
; @book-end
