' 11-MAZE: a game made of letters. Its pictures are letters 128 and up of the
' file GAME.PSF, and PRINT puts them on the screen. FONTEDIT changes them.
' Steer with the arrow keys, and take all the coins. Esc ends the game.
DEFINT A-Z
DECLARE SUB Tile (x, y, n, c)
CONST W = 20, H = 11
CONST BRICK = 128, RIGHT = 129, LEFT = 130, COIN = 131, EDGE = 132
CONST GHOST = 133, WATER = 140
DIM SHARED map(1 TO W, 1 TO H)

SCREEN 13
FONT "*/EXAMPLES/FONTS/GAME.PSF"

' A picture can also be in the program: 16 digits, two for each row. These
' two take turns, so that the water moves.
wave$(0) = "0063940800C62910"
wave$(1) = "00C6291000639408"

DO
    CLS
    RESTORE
    coins = 0
    FOR y = 1 TO H
        READ row$
        FOR x = 1 TO W
            SELECT CASE MID$(row$, x, 1)
                CASE "#": map(x, y) = BRICK: Tile x, y, BRICK, 6
                CASE "~": map(x, y) = WATER: Tile x, y, WATER, 9
                CASE ".": map(x, y) = COIN: Tile x, y, COIN, 14: coins = coins + 1
                CASE ELSE: map(x, y) = 0
            END SELECT
        NEXT x
    NEXT y
    px = 2: py = 2: face = RIGHT
    gx = W - 1: gy = H - 1
    turn = 0: score = 0: alive = 1
    DO
        Tile px, py, face, 10
        Tile gx, gy, GHOST, 12
        COLOR 15: LOCATE 23, 2: PRINT "Coins left:"; coins - score; " ";
        ' Coins spin: every other turn they're seen from the side.
        turn = turn + 1
        FONT WATER, wave$(turn \ 2 MOD 2)
        FOR y = 1 TO H
            FOR x = 1 TO W
                IF map(x, y) = COIN AND (x <> gx OR y <> gy) THEN
                    Tile x, y, COIN + (turn + x \ 4) MOD 2, 14
                END IF
                IF map(x, y) = WATER THEN Tile x, y, WATER, 9
            NEXT x
        NEXT y

        t! = TIMER: dx = 0: dy = 0
        DO
            k$ = INKEY$
            SELECT CASE k$
                CASE CHR$(0) + "H": dx = 0: dy = -1
                CASE CHR$(0) + "P": dx = 0: dy = 1
                CASE CHR$(0) + "K": dx = -1: dy = 0: face = LEFT
                CASE CHR$(0) + "M": dx = 1: dy = 0: face = RIGHT
                CASE CHR$(27): END
            END SELECT
        LOOP UNTIL TIMER - t! >= .15 OR TIMER < t!

        IF map(px + dx, py + dy) <> BRICK AND map(px + dx, py + dy) <> WATER THEN
            Tile px, py, 32, 0
            px = px + dx: py = py + dy
        END IF
        IF map(px, py) = COIN THEN
            map(px, py) = 0: score = score + 1
            SOUND 1200, .4
        END IF
        IF px = gx AND py = gy THEN alive = 0

        ' The ghost comes closer every other turn, if nothing's in its way.
        IF turn MOD 2 = 0 THEN
            Tile gx, gy, 32, 0
            nx = gx + SGN(px - gx): ny = gy + SGN(py - gy)
            IF nx <> gx AND map(nx, gy) <> BRICK AND map(nx, gy) <> WATER THEN
                gx = nx
            ELSEIF map(gx, ny) <> BRICK AND map(gx, ny) <> WATER THEN
                gy = ny
            END IF
            IF px = gx AND py = gy THEN alive = 0
        END IF
    LOOP WHILE alive AND score < coins
    COLOR 15: LOCATE 23, 2
    IF alive THEN PRINT "You have them all!  "; ELSE PRINT "The ghost has you.  ";
    LOCATE 24, 2: PRINT "Space: again   Esc: end";
    DO
        k$ = INKEY$
    LOOP UNTIL k$ = " " OR k$ = CHR$(27)
LOOP WHILE k$ = " "
END

DATA "####################"
DATA "#  .   #   .    .  #"
DATA "# ## # # #### ## # #"
DATA "# #. #   #  .  # # #"
DATA "# # ###~~~ ### #   #"
DATA "#   .  ~~~  .    # #"
DATA "# # ## ~~~ ### ### #"
DATA "# #  .     #  .    #"
DATA "# ## # ### # ## ## #"
DATA "#  .   #  .   .    #"
DATA "####################"

' Tile: picture n at square x, y of the map, in color c.
SUB Tile (x, y, n, c)
    COLOR c
    LOCATE y + 5, x + 10
    PRINT CHR$(n);
END SUB

' Try this: draw a better ghost. FONTEDIT */EXAMPLES/FONTS/GAME.PSF, go to
' letter 133, and save it as your own file. Then change the name at the top.
