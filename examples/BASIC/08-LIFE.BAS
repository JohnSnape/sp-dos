' 08-LIFE: the game of Life, invented by John Conway. A cell with two or
' three neighbors lives on, and an empty place with exactly three gets one.
DEFINT A-Z
CONST W = 160, H = 100
DIM a(0 TO W + 1, 0 TO H + 1), n(0 TO W + 1, 0 TO H + 1)
RANDOMIZE TIMER
SCREEN 13
WINDOW SCREEN (2, 2)-(321, 201)
DO
    FOR y = 1 TO H
        FOR x = 1 TO W
            a(x, y) = -(RND < .3)
        NEXT x
    NEXT y
    turn = 0
    DO
        turn = turn + 1
        FOR y = 1 TO H
            FOR x = 1 TO W
                s = a(x - 1, y - 1) + a(x, y - 1) + a(x + 1, y - 1)
                s = s + a(x - 1, y) + a(x + 1, y)
                s = s + a(x - 1, y + 1) + a(x, y + 1) + a(x + 1, y + 1)
                n(x, y) = -(s = 3 OR (s = 2 AND a(x, y) = 1))
            NEXT x
        NEXT y
        FOR y = 1 TO H
            FOR x = 1 TO W
                IF a(x, y) <> n(x, y) THEN
                    a(x, y) = n(x, y)
                    LINE (x * 2, y * 2)-(x * 2 + 1, y * 2 + 1), a(x, y) * 10, BF
                END IF
            NEXT x
        NEXT y
        k$ = INKEY$
    LOOP WHILE k$ = "" AND turn < 2000
    CLS
LOOP UNTIL k$ = CHR$(27)

' Any key starts again, and Esc ends it.
' Try this: make the colors go with the turn: 32 + turn MOD 72, not 10.
