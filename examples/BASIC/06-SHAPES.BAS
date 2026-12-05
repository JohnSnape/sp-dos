' 06-SHAPES: a picture, with every drawing statement in it.
SCREEN 12
LINE (0, 0)-(639, 299), 9, BF           ' the sky
LINE (0, 300)-(639, 479), 2, BF         ' the grass
CIRCLE (540, 80), 40, 14                ' the sun
PAINT (540, 80), 14
FOR a = 0 TO 6.28 STEP .3927            ' its rays
    x = COS(a): y = SIN(a)
    LINE (540 + 50 * x, 80 + 50 * y)-(540 + 75 * x, 80 + 75 * y), 14
NEXT a
LINE (180, 200)-(400, 360), 7, BF       ' the house
LINE (180, 200)-(400, 360), 0, B
LINE (160, 200)-(290, 110), 4           ' its roof
LINE -(420, 200), 4
LINE -(160, 200), 4
PAINT (290, 150), 4
LINE (265, 270)-(315, 360), 6, BF       ' the door
CIRCLE (307, 318), 3, 14
FOR x = 200 TO 340 STEP 140             ' two windows
    LINE (x, 230)-(x + 40, 260), 11, BF
    LINE (x, 230)-(x + 40, 260), 0, B
    LINE (x + 20, 230)-(x + 20, 260), 0
NEXT x
PSET (80, 360), 6                       ' a tree
DRAW "C6 U70 R12 D70 L12 BE5 P6,6"
CIRCLE (86, 260), 42, 10, , , 1.2
PAINT (86, 260), 10
FOR i = 1 TO 150                        ' flowers
    x = RND * 639: y = 380 + RND * 95
    PSET (x, y), 12 + INT(RND * 4)
    CIRCLE (x, y), 2, 12 + INT(RND * 4)
NEXT i
LOCATE 2, 3: COLOR 15: PRINT "Home"

' Try this: put smoke above the house, with circles of color 8.
