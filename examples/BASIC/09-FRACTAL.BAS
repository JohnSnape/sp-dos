' 09-FRACTAL: the Mandelbrot set in 256 colors. Each point is one small sum,
' done again and again: how soon does its answer run away?
DEFDBL A-Z
DIM i AS INTEGER, x AS INTEGER, y AS INTEGER
SCREEN 13
FOR i = 1 TO 255                        ' blue, then purple, then yellow
    r = i * 2: IF r > 63 THEN r = 63
    g = i - 40: IF g < 0 THEN g = 0
    IF g > 63 THEN g = 63
    b = 20 + i * 2: IF b > 63 THEN b = 63
    IF i > 100 THEN b = 0
    PALETTE i, INT(r) + 256 * INT(g) + 65536 * INT(b)
NEXT i
FOR y = 0 TO 199
    ci = (y - 100) / 85
    FOR x = 0 TO 319
        cr = (x - 220) / 100
        zr = 0: zi = 0: i = 0
        DO
            t = zr * zr - zi * zi + cr
            zi = 2 * zr * zi + ci
            zr = t
            i = i + 1
        LOOP WHILE zr * zr + zi * zi < 4 AND i < 120
        IF i < 120 THEN PSET (x, y), i * 2
    NEXT x
    IF INKEY$ <> "" THEN END
NEXT y

' Try this: look at a small part of it. Divide by 8000 instead of 85 and
' 100, and add .1 to ci and -.75 to cr.
