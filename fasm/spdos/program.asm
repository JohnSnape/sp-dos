; ===========================================================================
; SP-DOS - fasm\spdos\program.asm
;
; Chapter 29: FASM.SPX, the flat assembler, running in SP-DOS.
;
;   FASM source [output] [-m KB] [-p passes] [-d NAME=value] [-s file]
;
; FASM keeps every address in 32 bits, so it can't be an ordinary SP-DOS
; program, which may be loaded anywhere. This small program can be, and it
; carries FASM inside it, as plain bytes:
;
;   core.bin    FASM itself, assembled to run at CORE_ORG
;   core.rel    a list of every place in core.bin that holds an address
;
; (relocs.asm makes the list.) It asks SP-DOS for memory below 2 GB,
; copies FASM there, corrects each address by the distance FASM has moved,
; and jumps to it. This file is SP-DOS's own code, under its MIT license;
; FASM has its own, in ..\LICENSE.TXT.
; ===========================================================================

include 'program.inc'

        program main

; @book-begin fasmmain
CORE_ORG        = 0x10000000            ; as in fasm.asm
CORE.MemSize    = 8                     ; in core.bin: the memory it needs

; ---------------------------------------------------------------------------
; main: RCX = the command line. Doesn't return: FASM ends with DOS_EXIT.
; ---------------------------------------------------------------------------
main:
        push    rbx
        sub     rsp, 32                 ; RSP lined up on 16, with shadow space
        mov     rbx, rcx                ; RBX = the command line
        lea     rax, [Core]
        dos     DOS_ALLOCLOW, [rax + CORE.MemSize]
        jc      .fail
        mov     r8, rax                 ; R8 = FASM's new home
        mov     rdi, rax
        lea     rsi, [Core]
        mov     ecx, CoreEnd - Core
        rep     movsb
        lea     rsi, [Relocs]
        mov     ecx, (RelocsEnd - Relocs) / 4
        mov     rdx, r8
        sub     rdx, CORE_ORG           ; RDX = how far FASM has moved
.fix:
        lodsd                           ; EAX = where an address is
        add     [r8 + rax], edx
        dec     ecx
        jnz     .fix
        mov     [SpdosRsp], rsp
        mov     rcx, rbx
        lea     rdx, [gate]
        jmp     r8
.fail:
        dos     DOS_ERRMSG, rax
        dos     DOS_EPUTS, rax
        dos     DOS_EPUTS, addr t_line
        mov     eax, 255
        add     rsp, 32
        pop     rbx
        ret
; @book-end

; @book-begin gate
; ---------------------------------------------------------------------------
; gate: how FASM makes an SP-DOS call. EAX = function; RCX, RDX, R8 = the
; arguments. Returns RAX, and R9 = what the call left in RDX; carry set on
; an error. Every other register is kept.
;
; FASM pushes 4 bytes at a time, so its RSP is rarely lined up on 16, and
; its stack is its own. The call is made on SP-DOS's stack instead, just
; below where this program left it.
; ---------------------------------------------------------------------------
gate:
        mov     [FasmRsp], rsp
        mov     rsp, [SpdosRsp]
        mov     [SaveRcx], rcx
        mov     [SaveRdx], rdx
        mov     [SaveR8], r8
        mov     [SaveR10], r10
        mov     [SaveR11], r11
        call    dos_call
        mov     r9, rdx
        mov     rcx, [SaveRcx]
        mov     rdx, [SaveRdx]
        mov     r8, [SaveR8]
        mov     r10, [SaveR10]
        mov     r11, [SaveR11]
        mov     rsp, [FasmRsp]          ; (none of these change the carry flag)
        ret
; @book-end

t_line          db      10, 0

align 16
Core:           file    '..\..\build\fasm\core.bin'
CoreEnd:
align 4
Relocs:         file    '..\..\build\fasm\core.rel'
RelocsEnd:

SpdosRsp        rq      1
FasmRsp         rq      1
SaveRcx         rq      1
SaveRdx         rq      1
SaveR8          rq      1
SaveR10         rq      1
SaveR11         rq      1
