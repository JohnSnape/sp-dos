INPUT "Your name"; n$
INPUT "Two numbers: ", a, b
PRINT n$; a * b
LINE INPUT "A line: "; l$
PRINT "["; l$; "]"
PRINT "Press a key"
DO: k$ = INKEY$: LOOP WHILE k$ = ""
PRINT "It was "; k$; LEN(k$)
DO: k$ = INKEY$: LOOP WHILE k$ = ""
PRINT "An arrow:"; LEN(k$); ASC(RIGHT$(k$, 1))
PRINT "Words: "; COMMAND$
SHELL "echo From SHELL"
PRINT CHR$(201); CHR$(205); CHR$(187)
ON KEY(1) GOSUB F1
KEY(1) ON
DO: LOOP UNTIL done
PRINT "Now forever"
DO: LOOP
F1:
PRINT "F1 was pressed"
done = 1
RETURN
