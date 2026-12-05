' Numbers: printing, converting, operators, and the mathematics
DEFDBL D
DEFSTR S
FOR i = -12 TO 12
    PRINT 10 ^ i; -3.7 * 10 ^ i, 10# ^ i; 1.23456789012# * 10# ^ i
NEXT
PRINT 1 / 3; 2 / 3; 100 / 3; 1# / 3; 12345678; 123456789; .00001; 1E+20; 1D+20
PRINT 16777216!; 16777217#; 99999.99; 999999.9; 9999999; 9999999.5#; .1 + .2; .1# + .2#
PRINT 7 \ 2; -7 \ 2; 7 MOD 3; -7 MOD 3; 7.5 \ 2; 8.5 MOD 3; 2 ^ .5; -2 ^ 2; (-2) ^ 3
PRINT CINT(2.5); CINT(3.5); CINT(-2.5); FIX(-2.7); INT(-2.7); CLNG(70000.4); CSNG(1.23456789#); CDBL(.1)
PRINT NOT 5; 5 AND 3; 5 OR 3; 5 XOR 3; 5 EQV 3; 5 IMP 3; -1 AND 255; NOT 0
PRINT 1 < 2; 2 < 1; "a" < "b"; "abc" < "ab"; "A" = "a"; 1 = 1 AND 2 = 2
PRINT HEX$(255); " "; HEX$(-1); " "; HEX$(65536); " "; OCT$(8); " "; OCT$(-1); &HFF; &O17; &H7FFF; &HFFFF; &HFFFF&
PRINT SIN(1); COS(1); TAN(1); ATN(1); EXP(1); LOG(10); SQR(2); ABS(-3.5); SGN(-2); SGN(0); SGN(9)
PRINT SIN(1#); COS(1#); ATN(1#) * 4; EXP(1#); LOG(10#); SQR(2#)
PRINT VAL("12.5abc"); VAL("  -3e2"); VAL("&HFF"); VAL("&O10"); VAL("abc"); VAL("1 2 3"); VAL(".5"); VAL("1D3")
PRINT STR$(5); STR$(-5); STR$(1.5); STR$(1E+10); STR$(.5#)
PRINT USING "###.##"; 3.14159; 1234.5; -1.005; .5
PRINT USING "+##.#  ##.#-  **##.#  $$##.##  **$##.##"; 1.25; -1.25; 3.75; 4.5; 6.125
PRINT USING "#,###,###.##"; 1234567.891
PRINT USING "##.##^^^^  #.###^^^^^"; 12345.678; .00012345
PRINT USING "!  &  \   \  _#"; "hello"; "world"; "testing"
PRINT USING "## and ## "; 1; 2; 3; 4
PRINT USING "#"; 12
PRINT TAB(10); "ten"; TAB(5); "five"; SPC(3); "three"
PRINT 1, 2, 3, 4, 5, 6
PRINT "a", "b"; "c", ; "d"
x% = 32767: y& = 2147483647: z! = 3.4E+38
PRINT x%; y&; z!
PRINT CVI(MKI$(-2)); CVL(MKL$(100000)); CVS(MKS$(1.5)); CVD(MKD$(2.25)); LEN(MKD$(1))
RANDOMIZE 5: PRINT RND; RND; RND(0); INT(RND * 100)
RANDOMIZE 77.5: PRINT RND; RND
PRINT RND(-3); RND
d1 = 1: FOR i = 1 TO 20: d1 = d1 * i: NEXT: PRINT d1
FOR q = 0 TO 1 STEP .1: PRINT q; : NEXT: PRINT
FOR q# = 1 TO 0 STEP -.25: PRINT q#; : NEXT: PRINT q#
END
