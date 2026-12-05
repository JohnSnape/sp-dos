' 03-GUESS: the computer thinks of a number.
DEFINT A-Z
RANDOMIZE TIMER
best = 0
DO
    CLS
    number = INT(RND * 100) + 1
    tries = 0
    PRINT "I'm thinking of a number from 1 to 100."
    DO
        INPUT "Your guess"; guess
        tries = tries + 1
        IF guess < number THEN PRINT "It's higher."
        IF guess > number THEN PRINT "It's lower."
    LOOP UNTIL guess = number
    PRINT "That's it, in"; tries; "tries."
    IF best = 0 OR tries < best THEN
        best = tries
        PRINT "That's the best so far."
    END IF
    PRINT
    PRINT "Again? (Y or N)"
    DO
        k$ = UCASE$(INKEY$)
    LOOP UNTIL k$ = "Y" OR k$ = "N"
LOOP WHILE k$ = "Y"

' Try this: say so when a guess isn't from 1 to 100, and don't count it.
