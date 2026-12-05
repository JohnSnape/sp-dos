# SP-DOS builds itself

These files build all of SP-DOS inside SP-DOS: the kernel, COMMAND, every
program, and FASM, the assembler that does the building.

| File | What it does |
|---|---|
| `BUILD.BAT` | The whole build, or only the programs you name |
| `DONE.BAT` | Puts the variable `INCLUDE` back as it was |
| `ONE.BAT` | Builds one program: assembles it at two origins, then runs `same.asm` |
| `same.asm` | Checks that the two are the same, and puts out the finished program |

`BUILD.BAT` is an SP-DOS batch file. It does nothing useful in Windows; use
`tools\build.ps1` there. The two make the same files, byte for byte, except
for the date and checksum FASM writes into `BOOTX64.EFI`'s header.

## The source disk

Building on Windows also makes `build\srcdisk`: the folders `src`, `include`,
`fasm`, `selfbuild` and `examples`, the manuals from `docs/spw`, and nothing else. A stick made with
`tools\mkusb.ps1` has them already, in its folder SRC. Or copy them to any
other disk SP-DOS can write to. (If it's one of the PC's own disks, type
`GUARD OFF` first.)

## Building

On a stick made with `mkusb.ps1`:

```
PREFIX */SRC
selfbuild/BUILD
```

The new files are in `build/esp`, laid out like the boot disk. To build only
some programs, name them: `selfbuild/BUILD HELLO SORT`. If there's a mistake
in a source file, FASM says where, and the build stops.

A new program in `src/programs` needs its name added to the long line in
`BUILD.BAT`.

## Using what you built

If SP-DOS started from a disk it can write to, such as a USB stick named
SYSTEM:

```
COPY build/esp/SPDOS/* /SYSTEM/SPDOS
COPY build/esp/EFI/BOOT/BOOTX64.EFI /SYSTEM/EFI/BOOT
RESTART
```

Keep another stick that starts SP-DOS. If the new kernel doesn't work, the
stick you changed won't start.
