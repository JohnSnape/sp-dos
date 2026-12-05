' 10-SNAKE: steer with the arrow keys. Eat the apples, and don't run into
' the wall or into yourself. Esc ends the game.
DECLARE SUB Cell (x%, y%, c%)
DECLARE SUB NewApple ()
DEFINT A-Z
CONST W = 40, H = 23, MAX = 900
DIM SHARED board(0 TO W + 1, 0 TO H + 1), ax, ay
DIM sx(MAX), sy(MAX)                    ' where the snake is, going round
RANDOMIZE TIMER
best = 0
DO
    SCREEN 13
    CLS
    FOR y = 0 TO H + 1
        FOR x = 0 TO W + 1
            board(x, y) = -(x = 0 OR y = 0 OR x > W OR y > H)
        NEXT x
    NEXT y
    LINE (0, 0)-(319, 183), 1, BF
    head = 4: tail = 1: grow = 0: score = 0: pause! = .12
    FOR i = 1 TO 4
        sx(i) = 10 + i: sy(i) = 12
        board(sx(i), sy(i)) = 1
        Cell sx(i), sy(i), 10
    NEXT i
    dx = 1: dy = 0
    NewApple
    alive = 1
    DO
        LOCATE 25, 1
        PRINT "Score"; score; TAB(28); "Best"; best;
        t! = TIMER
        nx = dx: ny = dy
        DO
            k$ = INKEY$
            SELECT CASE k$
                CASE CHR$(0) + "H": IF dy = 0 THEN nx = 0: ny = -1
                CASE CHR$(0) + "P": IF dy = 0 THEN nx = 0: ny = 1
                CASE CHR$(0) + "K": IF dx = 0 THEN nx = -1: ny = 0
                CASE CHR$(0) + "M": IF dx = 0 THEN nx = 1: ny = 0
                CASE CHR$(27): END
            END SELECT
        LOOP UNTIL TIMER - t! >= pause! OR TIMER < t!
        dx = nx: dy = ny
        x = sx(head) + dx: y = sy(head) + dy
        IF board(x, y) = 1 THEN
            alive = 0
        ELSE
            IF x = ax AND y = ay THEN
                score = score + 10: grow = grow + 5
                IF pause! > .05 THEN pause! = pause! - .004
                SOUND 880, .5
                NewApple
            END IF
            head = head + 1: IF head > MAX THEN head = 0
            sx(head) = x: sy(head) = y
            board(x, y) = 1
            Cell x, y, 10
            IF grow > 0 THEN
                grow = grow - 1
            ELSE
                board(sx(tail), sy(tail)) = 0
                Cell sx(tail), sy(tail), 1
                tail = tail + 1: IF tail > MAX THEN tail = 0
            END IF
        END IF
    LOOP WHILE alive
    IF score > best THEN best = score
    SOUND 150, 6
    LOCATE 10, 13: PRINT " The snake's dead "
    LOCATE 12, 10: PRINT " Space: again   Esc: end "
    DO
        k$ = INKEY$
    LOOP UNTIL k$ = " " OR k$ = CHR$(27)
LOOP WHILE k$ = " "
END

SUB Cell (x, y, c)
    LINE (x * 8 - 8, y * 8 - 8)-(x * 8 - 2, y * 8 - 2), c, BF
END SUB

SUB NewApple
    DO
        ax = INT(RND * W) + 1: ay = INT(RND * H) + 1
    LOOP WHILE board(ax, ay)
    CIRCLE (ax * 8 - 5, ay * 8 - 5), 3, 12
    PAINT (ax * 8 - 5, ay * 8 - 5), 12
END SUB

' Try this: a few blocks in the middle to steer around. Set board(x, y) to 1
' and draw them with Cell in color 7.
