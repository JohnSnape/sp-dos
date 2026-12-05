; ===========================================================================
; SP-DOS - fasm\spdos\relocs.asm
;
; Chapter 29: makes core.rel: the list of places in core.bin that hold an address, so
; that program.asm can move FASM anywhere below 2 GB. FASM makes this list
; itself: this file produces no code, only the list.
;
; core.bin, core2.bin and core3.bin are fasm.asm assembled at three
; addresses. The first two differ only in the top byte, so each byte that
; isn't the same in both files is the top byte of a 32-bit address. The
; third checks the list: moving core.bin there must give core3.bin exactly.
; ===========================================================================

; @book-begin relocs
CORE_ORG        = 0x10000000            ; core.bin   (as in program.asm)
CORE_ORG2       = 0x11000000            ; core2.bin  (only the top byte differs)
CORE_ORG3       = 0x2345E000            ; core3.bin  (anywhere else)

format binary as 'rel'

virtual at 0
        One::   file '..\..\build\fasm\core.bin'
        OneSize = $
end virtual
virtual at 0
        Two::   file '..\..\build\fasm\core2.bin'
        TwoSize = $
end virtual
virtual at 0
        Three:: file '..\..\build\fasm\core3.bin'
        ThreeSize = $
end virtual

if OneSize <> TwoSize | OneSize <> ThreeSize
        display 'FASM changes size with its address.', 13, 10
        err
end if

repeat OneSize
        load a byte from One:% - 1
        load b byte from Two:% - 1
        if a <> b
                if % < 4 | a <> CORE_ORG shr 24 | b <> CORE_ORG2 shr 24
                        display 'A byte that differs is not part of an address.', 13, 10
                        err
                end if
                dd      % - 4           ; where the address starts
                load address dword from One:% - 4
                store dword address - CORE_ORG + CORE_ORG3 at One:% - 4
        end if
end repeat

repeat OneSize
        load a byte from One:% - 1
        load b byte from Three:% - 1
        if a <> b
                display 'FASM cannot be moved: the list is wrong.', 13, 10
                err
        end if
end repeat
; @book-end
