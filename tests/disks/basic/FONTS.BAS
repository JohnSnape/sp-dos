' FONT, read back from the screen with POINT. The answers go to FONTS.OUT.
DECLARE SUB Show (a$, n%)
DEFINT A-Z
OPEN "FONTS.OUT" FOR OUTPUT AS #1
SCREEN 13
PRINT #1, "Usual": Show "A", 8
FONT 65, "8142241818244281"
PRINT #1, "Hexadecimal": Show "A", 8
a$ = "########" + "#......#" + STRING$(40, ".") + "#  ##  #"
FONT 65, a$
PRINT #1, "Dots": Show "A", 8
FONT "/DATA/GAME.PSF"
PRINT #1, "From FONTEDIT": Show "Z", 8
PRINT #1, "The others": Show "A", 8
FONT
PRINT #1, "Usual again": Show "Z", 8
SCREEN 12
FONT 65, STRING$(32, "f")
PRINT #1, "16 rows": Show "A", 16
FONT "*/EXAMPLES/FONTS/PLAIN.PSF"
PRINT #1, "With a table": Show CHR$(130), 16
PRINT #1, "Not in it": Show CHR$(196), 16
SCREEN 9
FONT 66, "FF" + STRING$(24, "0") + "81"
PRINT #1, "14 rows": Show "B", 14
' Mistakes, which change nothing
ON ERROR GOTO Wrong
FONT 66, "12"
FONT 66, "GG" + STRING$(26, "0")
FONT 256, STRING$(16, "0")
FONT -1, STRING$(16, "0")
FONT "/DATA/NOSUCH.PSF"
FONT "*/EXAMPLES/FONTS/LARGE.PSF"
FONT "*/EXAMPLES/README.TXT"
PRINT #1, "The same": Show "B", 14
' The word isn't taken from programs that use it
font = 5
font = font + 1
DIM font(3): font(2) = 7
PRINT #1, font; font(2)
SYSTEM
Wrong:
PRINT #1, "Error"; ERR
RESUME NEXT

SUB Show (a$, n)
    COLOR 15
    LOCATE 2, 2: PRINT a$;
    FOR y = n TO 2 * n - 1
        r$ = ""
        FOR x = 8 TO 15
            IF POINT(x, y) THEN r$ = r$ + "#" ELSE r$ = r$ + "."
        NEXT x
        PRINT #1, r$
    NEXT y
END SUB
