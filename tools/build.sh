#!/usr/bin/env bash
# SP-DOS - build.sh
# Assemble SP-DOS on Linux: the same files tools/build.ps1 makes on Windows.
#
#   bash tools/build.sh
#
# It works with every chapter's code: steps whose source isn't there yet are
# left out. The boot disk is build/esp. FASM is found on the PATH, as fasm or
# fasm.x64, or through the FASM variable (the full path of the program).

set -e
cd "$(dirname "$0")/.."

if [ -z "$FASM" ]; then
    FASM=$(command -v fasm || command -v fasm.x64 || true)
fi
if [ -z "$FASM" ]; then
    echo "Can't find fasm. Put it on the PATH, or set FASM to its full path." >&2
    exit 1
fi

esp=build/esp
mkdir -p $esp/EFI/BOOT
export INCLUDE="$PWD/include;$PWD/src/lib;$PWD/src/programs/lib"

# Run FASM, and show what it says only if something is wrong.
assemble() {
    local said
    if ! said=$("$FASM" "$@" 2>&1); then
        echo "$said" >&2
        exit 1
    fi
}

# Assemble one program, at two origins. The two files must be the same; if
# not, the program holds an address that only works at one place in memory
# (see include/program.inc).
program() {
    echo "  $2"
    assemble "$1" "$2"
    assemble -d SPX_ORG=0x20000000000 "$1" "$2.check"
    if ! cmp "$2" "$2.check"; then
        rm -f "$2" "$2.check"
        echo "$1 holds an address of its own. Use LEA, or a distance between two labels." >&2
        exit 1
    fi
    rm "$2.check"
}

# hello.asm -> HELLO.SPX
spx_name() {
    basename "$1" .asm | tr '[:lower:]' '[:upper:]'
}

echo "  $esp/EFI/BOOT/BOOTX64.EFI"
assemble src/boot.asm $esp/EFI/BOOT/BOOTX64.EFI

# The programs (from chapter 17): COMMAND, and everything in src/programs.
if [ -f src/command/main.asm ]; then
    mkdir -p $esp/SPDOS build/testprogs
    program src/command/main.asm $esp/SPDOS/COMMAND.SPX
    for f in src/programs/*.asm; do
        program "$f" "$esp/SPDOS/$(spx_name "$f").SPX"
    done
    # The test programs, and the template.
    for f in tests/programs/*.asm src/programs/template/*.asm; do
        if [ -f "$f" ]; then
            program "$f" "build/testprogs/$(spx_name "$f").SPX"
        fi
    done
fi

# FASM itself, as an SP-DOS program (chapter 29; fasm/README.md): assembled
# at three addresses, which relocs.asm compares.
if [ -d fasm ]; then
    mkdir -p build/fasm
    assemble -d CORE_ORG=0x10000000 fasm/spdos/fasm.asm build/fasm/core.bin
    assemble -d CORE_ORG=0x11000000 fasm/spdos/fasm.asm build/fasm/core2.bin
    assemble -d CORE_ORG=0x2345E000 fasm/spdos/fasm.asm build/fasm/core3.bin
    assemble fasm/spdos/relocs.asm build/fasm/core.rel
    program fasm/spdos/program.asm $esp/SPDOS/FASM.SPX
    cp fasm/LICENSE.TXT $esp/SPDOS/FASM-LICENSE.TXT

    # The manuals, which SPWRITE shows.
    mkdir -p $esp/DOCS
    cp docs/spw/*.SPW $esp/DOCS/

    # The example programs: assembled to check them, and put on the disk as
    # source only.
    mkdir -p $esp/EXAMPLES build/examples
    cp -r examples/* $esp/EXAMPLES/
    for f in examples/*.ASM; do
        program "$f" "build/examples/$(basename "$f" .ASM).SPX"
    done

    # The source, laid out as a disk, for SP-DOS to build itself from.
    rm -rf build/srcdisk
    mkdir -p build/srcdisk
    cp -r src include fasm selfbuild examples build/srcdisk/
    mkdir -p build/srcdisk/docs/spw
    cp docs/spw/*.SPW build/srcdisk/docs/spw/
fi

echo "Built $esp"
