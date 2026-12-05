' Strings, records, SELECT CASE, procedures and recursion
TYPE Address
    Street AS STRING * 12
    Number AS INTEGER
END TYPE
TYPE Person
    FullName AS STRING * 10
    Home AS Address
    Balance AS DOUBLE
    Score AS SINGLE
END TYPE
DECLARE SUB Show (p AS Person)
DECLARE FUNCTION Fact# (n AS INTEGER)
DECLARE FUNCTION Rev$ (t$)
DECLARE SUB Swapper (a, b, c$())
DECLARE SUB Hanoi (n%, a$, b$, c$)
DIM SHARED moves AS LONG
a$ = "Hello, World"
PRINT LEFT$(a$, 5); "|"; RIGHT$(a$, 5); "|"; MID$(a$, 4, 3); "|"; MID$(a$, 8); "|"; LEFT$(a$, 0); "|"; RIGHT$(a$, 99)
PRINT INSTR(a$, "o"); INSTR(6, a$, "o"); INSTR(a$, "xyz"); INSTR(a$, ""); INSTR("", "a")
PRINT UCASE$(a$); LCASE$(a$); LEN(a$); ASC(a$); CHR$(65); STRING$(3, "xy"); STRING$(3, 42); SPACE$(2); "|"
PRINT "["; LTRIM$("  a b  "); "]["; RTRIM$("  a b  "); "]"
MID$(a$, 1, 4) = "JELLY": PRINT a$
MID$(a$, 11) = "!!!!!!": PRINT a$
DIM f AS STRING * 5
f = "abcdefgh": PRINT f; "|": f = "x": PRINT f; "|"; LEN(f)
LSET f = "ab": PRINT f; "|": RSET f = "ab": PRINT f; "|"
DIM p AS Person, q AS Person, all(1 TO 4) AS Person
p.FullName = "Ada": p.Home.Street = "Main Street 5 and more": p.Home.Number = 12: p.Balance = 99.5
p.Score = 7.25
q = p: q.FullName = "Bob": all(3) = q: all(3).Home.Number = all(3).Home.Number + 1
Show p: Show q: Show all(3): Show all(1)
PRINT LEN(p); LEN(all(1).Home)
SWAP p, q: PRINT p.FullName; q.FullName
FOR i = 1 TO 6
    SELECT CASE i
        CASE 1: PRINT "one ";
        CASE 2, 3: PRINT "two or three ";
        CASE IS > 5: PRINT "big ";
        CASE 4 TO 5: PRINT "four to five ";
    END SELECT
NEXT
PRINT
SELECT CASE LEFT$(a$, 1)
    CASE "A" TO "I": PRINT "early"
    CASE ELSE: PRINT "late"
END SELECT
PRINT Fact#(20); Rev$("stressed")
DIM w$(2): w$(0) = "zero": w$(1) = "one"
m = 1: n = 2: Swapper m, n, w$(): PRINT m; n; w$(0); w$(1)
Swapper (m), (n), w$(): PRINT m; n; w$(0)
Hanoi 5, "A", "B", "C": PRINT moves
DEF FnSq (x) = x * x
DEF FnJoin$ (x$, y$) = x$ + "+" + y$
PRINT FnSq(5); FnJoin$("a", "b")
DATA 1, "two, too", three , &H10, -4.5
READ a1, b$, c$, d%, e!: PRINT a1; b$; c$; d%; e!
RESTORE More: READ z$: PRINT z$
More:
DATA "more data"
DIM g(1 TO 2, -1 TO 1) AS INTEGER
FOR i = 1 TO 2: FOR j = -1 TO 1: g(i, j) = i * 10 + j: NEXT j, i
FOR i = 1 TO 2: FOR j = -1 TO 1: PRINT g(i, j); : NEXT: NEXT: PRINT LBOUND(g, 2); UBOUND(g, 1)
n = 3
DO WHILE n > 0: PRINT n; : n = n - 1: IF n = 1 THEN EXIT DO
LOOP
WHILE n < 4: n = n + 1: WEND: PRINT n
10 c = c + 1: IF c < 3 THEN 10 ELSE PRINT "c ="; c
ON 2 GOSUB 100, 200
ON 3 GOTO 300, 310
PRINT "fell through"
WRITE 1, "two", 3.5, -4
PRINT DATE$ <> "", LEN(TIME$)
END
100 PRINT "sub 100": RETURN
200 PRINT "sub 200": RETURN
300 PRINT "300"
310 PRINT "310"

SUB Show (p AS Person)
    PRINT p.FullName; "|"; p.Home.Street; "|"; p.Home.Number; p.Balance; p.Score
END SUB
FUNCTION Fact# (n AS INTEGER)
    IF n <= 1 THEN Fact# = 1 ELSE Fact# = n * Fact#(n - 1)
END FUNCTION
FUNCTION Rev$ (t$)
    FOR i = LEN(t$) TO 1 STEP -1: r$ = r$ + MID$(t$, i, 1): NEXT
    Rev$ = r$
END FUNCTION
SUB Swapper (a, b, c$())
    SWAP a, b: SWAP c$(0), c$(1)
    a = a + 1
END SUB
SUB Hanoi (n%, a$, b$, c$)
    IF n% = 0 THEN EXIT SUB
    Hanoi n% - 1, a$, c$, b$
    moves = moves + 1
    Hanoi n% - 1, c$, b$, a$
END SUB
