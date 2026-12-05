' 07-TUNE: music on the PC's own speaker. Many new PCs don't have one, and
' then the program runs as long but nothing is heard.
PRINT "Ode to Joy, by Ludwig van Beethoven"
PLAY "T140 O3 L4"
PLAY "E E F G  G F E D  C C D E  E. D8 D2"
PLAY "E E F G  G F E D  C C D E  D. C8 C2"
PLAY "D D E C  D E8 F8 E C  D E8 F8 E D  C D <G2>"
PLAY "E E F G  G F E D  C C D E  D. C8 C2"
PRINT "And a siren"
FOR i = 1 TO 3
    FOR f = 500 TO 1200 STEP 50
        SOUND f, 1
    NEXT f
NEXT i

' Try this: T180 in the first PLAY makes it faster, and MS makes each note
' short.
