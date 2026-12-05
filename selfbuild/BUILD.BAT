@REM SP-DOS builds itself. Run it in SP-DOS, from the source's top folder:
@REM     PREFIX /SRC
@REM     selfbuild/BUILD              everything
@REM     selfbuild/BUILD HELLO SORT   only those programs
@REM What it makes goes in build/esp, laid out like the boot disk.
IF NOT EXIST selfbuild/ONE.BAT GOTO WHERE
IF NOT "%BUILDING%"=="" GOTO GO
SET BUILDING=YES
SET OLDINCLUDE=%INCLUDE%
SET INCLUDE=include
:GO
IF NOT EXIST build CREATE build
IF NOT EXIST build/fasm CREATE build/fasm
IF NOT EXIST build/esp CREATE build/esp
IF NOT EXIST build/esp/EFI CREATE build/esp/EFI
IF NOT EXIST build/esp/EFI/BOOT CREATE build/esp/EFI/BOOT
IF NOT EXIST build/esp/SPDOS CREATE build/esp/SPDOS
IF NOT EXIST build/esp/DOCS CREATE build/esp/DOCS
IF NOT EXIST build/esp/EXAMPLES CREATE build/esp/EXAMPLES
IF NOT EXIST build/esp/EXAMPLES/BASIC CREATE build/esp/EXAMPLES/BASIC
IF NOT EXIST build/esp/EXAMPLES/SPP CREATE build/esp/EXAMPLES/SPP
IF NOT EXIST build/esp/EXAMPLES/FONTS CREATE build/esp/EXAMPLES/FONTS
IF NOT "%1"=="" GOTO PROGRAMS

ECHO The kernel
FASM src/boot.asm build/esp/EFI/BOOT/BOOTX64.EFI > build/log.txt
IF NOT RESULT 0 GOTO FAILED

CALL selfbuild/ONE src/command/main.asm COMMAND
IF NOT RESULT 0 GOTO FAILED

ECHO FASM itself, at three addresses (see fasm/spdos/relocs.asm)
FASM -d CORE_ORG=0x10000000 fasm/spdos/fasm.asm build/fasm/core.bin > build/log.txt
IF NOT RESULT 0 GOTO FAILED
FASM -d CORE_ORG=0x11000000 fasm/spdos/fasm.asm build/fasm/core2.bin > build/log.txt
IF NOT RESULT 0 GOTO FAILED
FASM -d CORE_ORG=0x2345E000 fasm/spdos/fasm.asm build/fasm/core3.bin > build/log.txt
IF NOT RESULT 0 GOTO FAILED
FASM fasm/spdos/relocs.asm build/fasm/core.rel > build/log.txt
IF NOT RESULT 0 GOTO FAILED
CALL selfbuild/ONE fasm/spdos/program.asm FASM
IF NOT RESULT 0 GOTO FAILED
COPY fasm/LICENSE.TXT build/esp/SPDOS/FASM-LICENSE.TXT
COPY docs/spw/* build/esp/DOCS
COPY examples/* build/esp/EXAMPLES
COPY examples/BASIC/* build/esp/EXAMPLES/BASIC
COPY examples/SPP/* build/esp/EXAMPLES/SPP
COPY examples/FONTS/* build/esp/EXAMPLES/FONTS

REM The programs: start this batch file again with their names.
selfbuild/BUILD BASIC CHECKDISK DISKVIEW EDIT FILES FIND FONTEDIT FORMAT GUARD HELLO HEXDUMP INSTALL LINED MODE MORE MOVE SORT SPP SPWRITE SYSINFO

:PROGRAMS
CALL selfbuild/ONE src/programs/%1.asm %1
IF NOT RESULT 0 GOTO FAILED
SHIFT
IF NOT "%1"=="" GOTO PROGRAMS
CALL selfbuild/DONE
ECHO Built. The files are in build/esp.
EXIT 0

:WHERE
ECHO Go to the source's top folder first (PREFIX /SRC, say), then type selfbuild/BUILD.
EXIT 1

:FAILED
CALL selfbuild/DONE
ECHO The build stopped: see the error above.
EXIT 1
