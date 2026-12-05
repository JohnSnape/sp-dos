# FASM in SP-DOS

The flat assembler, the one SP-DOS is written with, running inside SP-DOS.

FASM is by Tomasz Grysztar and has its own license, [LICENSE.TXT](LICENSE.TXT),
which covers everything in `core/`, and `modes.inc`, `fasm.asm` and
`system.inc` in `spdos/`. It can't be put under another license, so SP-DOS's
MIT license doesn't apply to those files, or to the copy of FASM inside
`FASM.SPX`.

| File | What it is |
|---|---|
| `core/*.inc` | FASM 1.73.32's own source, unchanged (file names in lower case) |
| `spdos/modes.inc` | FASM's Linux x64 file of macros that let its 32-bit code run in 64-bit mode, unchanged |
| `spdos/fasm.asm` | FASM's Linux x64 main file, changed for SP-DOS |
| `spdos/system.inc` | FASM's Linux x64 system calls, replaced by SP-DOS calls |
| `spdos/program.asm` | SP-DOS's own code (MIT): the program SP-DOS loads, which puts FASM in memory and starts it |
| `spdos/relocs.asm` | SP-DOS's own code (MIT): makes the list of addresses inside FASM that `program.asm` corrects |

## Using it

```
FASM */SRC/src/programs/hello.asm /DATA/HELLO.SPX
```

The options are the Linux version's: `-m` (memory in KB; 32 MB unless given),
`-p`, `-d NAME=value` and `-s`. `INCLUDE` is a list of folders to look in,
separated by semicolons. If it isn't set, they're the ones with include files
in `*/SRC`, where a stick made by `tools\mkusb.ps1` has SP-DOS's source. `\` in a pathname counts as `/`, so SP-DOS's source
assembles as it is.

To build all of SP-DOS this way, see [selfbuild](../selfbuild/README.md).

## What changed from the Linux version

- **Where it runs.** FASM keeps every address in 32 bits, and SP-DOS loads a
  program anywhere. `program.asm` asks for memory below 2 GB (DOS_ALLOCLOW),
  copies FASM there, and corrects the addresses in it. The build finds them by
  assembling FASM at different addresses and comparing (`relocs.asm`).
- **Its stack.** FASM has its own, in the same low memory. SP-DOS calls are
  made on SP-DOS's stack.
- **The command line** comes as one string, so `fasm.asm` splits it into words.
- **The time taken** is in whole seconds.
