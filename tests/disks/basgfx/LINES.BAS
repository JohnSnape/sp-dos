' Lines cut off at the edges, styles, and boxes partly outside
SCREEN 12
s& = 12345
VIEW SCREEN (50, 40)-(600, 430), 0, 8
FOR i = 1 TO 300
    GOSUB R: x1 = r * 1000 - 180
    GOSUB R: y1 = r * 800 - 160
    GOSUB R: x2 = r * 1000 - 180
    GOSUB R: y2 = r * 800 - 160
    GOSUB R: c = INT(r * 15) + 1
    IF i MOD 5 = 0 THEN
        LINE (x1, y1)-(x2, y2), c, , &H33FF
    ELSEIF i MOD 11 = 0 THEN
        LINE (x1, y1)-(x1 + 30, y1 + 20), c, BF
    ELSEIF i MOD 7 = 0 THEN
        LINE (x1, y1)-(x2, y2), c, B, &HF0F0
    ELSE
        LINE (x1, y1)-(x2, y2), c
    END IF
NEXT
LINE -STEP(50, 60), 15
PSET STEP(5, 5), 14
PRINT POINT(0); POINT(1); POINT(2); POINT(3)
END
R:
s& = (s& * 109 + 1021) MOD 65536
r = s& / 65536
RETURN
