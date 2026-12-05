; MYFONT: change some letters of a typeface, and make a new file of it.
;
; This isn't a program. FASM can also make a file of plain data, and a
; typeface is one. To try it, type:
;
;       FASM MYFONT.ASM MYFONT.PSF
;       MODE -F MYFONT.PSF
;
; and MODE -F alone to go back to SP-DOS's own letters.

; Start with all of another typeface: a header of 32 bytes, and then 16 bytes
; for each letter, a byte for each of its lines.
        file    'PLAIN.PSF'

; "letter" says which letter the lines after it belong to.
macro letter char { Where = 32 + char * 16 }

; "line" makes a byte from eight characters: a dot is empty, and anything
; else is a pixel.
macro line text
{
        local   bits, c
        bits = 0
        virtual at 0
                db      text
                repeat  8
                        load c byte from % - 1
                        bits = bits * 2
                        if c <> '.'
                                bits = bits + 1
                        end if
                end repeat
        end virtual
        store byte bits at Where
        Where = Where + 1
}

        letter  'A'
        line    '........'
        line    '........'
        line    '...##...'
        line    '...##...'
        line    '..#..#..'
        line    '..#..#..'
        line    '.##..##.'
        line    '.######.'
        line    '.#....#.'
        line    '##....##'
        line    '##....##'
        line    '##....##'
        line    '........'
        line    '........'
        line    '........'
        line    '........'

        letter  '0'
        line    '........'
        line    '........'
        line    '..####..'
        line    '.##..##.'
        line    '##....##'
        line    '##....##'
        line    '##.##.##'
        line    '##.##.##'
        line    '##....##'
        line    '##....##'
        line    '.##..##.'
        line    '..####..'
        line    '........'
        line    '........'
        line    '........'
        line    '........'

; Try this: draw your own "e". It's the letter you'll see most. Lines 5 to 11
; are the ones a small letter uses, counting from 0.
