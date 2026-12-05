' 04-PHONE: a phone list, kept in a file.
DECLARE SUB AddOne ()
DECLARE SUB Find ()
DECLARE SUB ShowAll ()
DECLARE FUNCTION Count% ()

TYPE Person
    FullName AS STRING * 30
    Phone AS STRING * 20
END TYPE
DIM SHARED p AS Person

OPEN "PHONE.DAT" FOR RANDOM AS #1 LEN = LEN(p)
DO
    CLS
    COLOR 15: PRINT "The phone list. Names in it:"; Count%: COLOR 7
    PRINT
    PRINT "A  Add a name"
    PRINT "F  Find one"
    PRINT "S  Show them all"
    PRINT "Q  Quit"
    PRINT
    k$ = UCASE$(INPUT$(1))
    SELECT CASE k$
        CASE "A": AddOne
        CASE "F": Find
        CASE "S": ShowAll
    END SELECT
    IF k$ = "F" OR k$ = "S" THEN
        PRINT
        PRINT "Press a key"
        k$ = INPUT$(1) + "x"
    END IF
LOOP UNTIL k$ = "Q"
CLOSE #1
END

SUB AddOne
    LINE INPUT "Name:  "; n$
    IF n$ = "" THEN EXIT SUB
    LINE INPUT "Phone: "; t$
    p.FullName = n$
    p.Phone = t$
    PUT #1, Count% + 1, p
END SUB

FUNCTION Count%
    Count% = LOF(1) \ LEN(p)
END FUNCTION

SUB Find
    LINE INPUT "Part of the name: "; f$
    FOR i% = 1 TO Count%
        GET #1, i%, p
        IF INSTR(UCASE$(p.FullName), UCASE$(f$)) > 0 THEN
            PRINT p.FullName; p.Phone
        END IF
    NEXT i%
END SUB

SUB ShowAll
    FOR i% = 1 TO Count%
        GET #1, i%, p
        PRINT p.FullName; p.Phone
    NEXT i%
END SUB

' Try this: a way to change somebody's number. PUT with the same record
' number writes over the old one.
