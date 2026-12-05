' 05-CLOCK: the time in large digits, until a key is pressed.
DIM dot$(0 TO 10)
FOR d = 0 TO 10
    READ dot$(d)
NEXT d
WIDTH 80, 25
CLS
COLOR 8
LOCATE 23, 30: PRINT "Any key ends the clock";
COLOR 10
DO
    IF TIME$ <> t$ THEN
        t$ = TIME$
        FOR row = 0 TO 4
            LOCATE 9 + row, 13
            FOR i = 1 TO 8
                c$ = MID$(t$, i, 1)
                IF c$ = ":" THEN d = 10 ELSE d = VAL(c$)
                FOR col = 1 TO 5
                    IF MID$(dot$(d), row * 5 + col, 1) = "#" THEN
                        PRINT CHR$(219);
                    ELSE
                        PRINT " ";
                    END IF
                NEXT col
                PRINT "  ";
            NEXT i
        NEXT row
    END IF
LOOP WHILE INKEY$ = ""
COLOR 7

' Each digit is five rows of five places.
DATA "######...##...##...######"
DATA "..#...##....#....#...###."
DATA "#####....#######....#####"
DATA "#####....#.####....######"
DATA "#...##...######....#....#"
DATA "######....#####....######"
DATA "######....######...######"
DATA "#####....#...#...#...#..."
DATA "######...#######...######"
DATA "######...######....######"
DATA ".......#.........#......."

' Try this: show the date (DATE$) in small characters under it.
