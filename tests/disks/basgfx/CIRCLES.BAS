SCREEN 9
FOR i = 0 TO 12
    CIRCLE (320, 175), i * 37, i + 1, , , i / 6
    CIRCLE (30 + i * 50, 20), 18, 15, i / 3, 6 - i / 3
    CIRCLE (30 + i * 50, 60), i, 10
    CIRCLE (30 + i * 50, 110), 22, 12, -i / 2.1 - .01, -3.2
NEXT
CIRCLE STEP(10, 10), 5
WINDOW (-2, -1)-(2, 1)
CIRCLE (0, 0), 1, 14
CIRCLE (-1, .5), .3, 13, , , .2
CIRCLE (1, -.5), .3, 13, , , 4
PAINT (0, 0), 1, 14
PAINT (1, -.5), CHR$(&HF0) + CHR$(&HF) + CHR$(&HFF) + CHR$(0) + CHR$(&H3C), 13
LOCATE 25, 1: PRINT PMAP(1, 0); PMAP(.5, 1); PMAP(100, 2); PMAP(100, 3); POINT(0, 0);
END
