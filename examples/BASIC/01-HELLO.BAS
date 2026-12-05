' 01-HELLO: ask a name, and say hello.
CLS
INPUT "What's your name"; n$
IF n$ = "" THEN n$ = "whoever you are"
PRINT "Hello, "; n$; "!"
PRINT "Your name has"; LEN(n$); "characters."
PRINT "Backwards it's ";
FOR i = LEN(n$) TO 1 STEP -1
    PRINT MID$(n$, i, 1);
NEXT i
PRINT

' Try this: print the name in capitals. (UCASE$ makes them.)
