@REM Build one program, for BUILD.BAT: ONE source NAME
@REM It's assembled at two origins, and the two must be the same (same.asm).
ECHO %2
FASM %1 build/one.spx > build/log.txt
IF NOT RESULT 0 EXIT 1
FASM -d SPX_ORG=0x20000000000 %1 build/two.spx > build/log.txt
IF NOT RESULT 0 EXIT 1
FASM selfbuild/same.asm build/esp/SPDOS/%2.SPX > build/log.txt
IF NOT RESULT 0 EXIT 1
EXIT 0
