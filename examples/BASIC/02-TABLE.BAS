' 02-TABLE: a table of temperatures, in columns and in color.
DEFINT A-Z
CLS
COLOR 14
PRINT "  Celsius  Fahrenheit"
PRINT "  -------  ----------"
FOR c = -20 TO 40 STEP 5
    f! = c * 9 / 5 + 32
    SELECT CASE c
        CASE IS < 0: COLOR 11
        CASE 0 TO 24: COLOR 7
        CASE ELSE: COLOR 12
    END SELECT
    PRINT USING "    ####       ###.#"; c; f!
NEXT c
COLOR 7

' Try this: ask for the first and the last temperature with INPUT.
