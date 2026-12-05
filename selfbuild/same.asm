; ===========================================================================
; SP-DOS - selfbuild\same.asm
;
; Chapter 29: the last step of building a program inside SP-DOS. BUILD.BAT has
; assembled it twice, at two origins (see include\program.inc). If the two
; files are the same, this puts that file out as the finished program; if
; not, the program holds an address of its own, and FASM stops here.
; (tools\common.ps1 makes the same check on Windows.)
; ===========================================================================

; @book-begin same
format binary as 'SPX'

virtual at 0
        Two::   file '..\build\two.spx'
        TwoSize = $
end virtual

One:    file '..\build\one.spx'
OneSize = $ - One

if OneSize <> TwoSize
        display 'This program changes size with its address.', 13, 10
        err
end if

repeat OneSize
        load a byte from One + % - 1
        load b byte from Two:% - 1
        if a <> b
                display 'This program holds an address of its own. Use LEA, or a distance between two labels.', 13, 10
                err
        end if
end repeat
; @book-end
