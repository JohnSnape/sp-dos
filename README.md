# SP-DOS

A small disk operating system for 64-bit PCs, written entirely in x64 assembly
language, built from scratch as the companion to the book *SP-DOS: From
Power-On to a Command Line*.

SP-DOS runs on top of the PC's UEFI firmware, the way MS-DOS ran on top of
the BIOS. It boots in the QEMU emulator and on most real PCs from a USB stick.
It has no networking, by design.

> Status: in development. This repository will be published when the book is.

## What's here

| Folder | Contents |
|---|---|
| `src/` | SP-DOS itself: the firmware layer, the kernel, and the command interpreter |
| `utils/` | External commands and programs (editor, utilities) |
| `include/` | Shared definitions: the SP-DOS call table, UEFI structures, macros |
| `tools/` | Build and run scripts |
| `tests/` | Automated tests that boot SP-DOS in QEMU and check its output |
| `fasm/` | The flat assembler, running inside SP-DOS (by Tomasz Grysztar, under its own license) |
| `selfbuild/` | Batch files that build SP-DOS inside SP-DOS |

## Following along with the book

Each chapter's finished code is marked with a git tag (`ch01`, `ch02`, ...).
To see the code exactly as it stands at the end of a chapter:

```
git checkout ch05
```

or download that tag as a ZIP from the GitHub page.

## Requirements

- [flat assembler (FASM)](https://flatassembler.net/) for Windows or Linux
- [QEMU](https://www.qemu.org/) with its bundled UEFI firmware (OVMF)

The scripts find FASM and QEMU on your PATH, in their usual install folders,
or through the `FASM` and `QEMU` environment variables (set to the full path
of `FASM.EXE` and `qemu-system-x86_64.exe`).

## Building, running, testing (Windows)

From the repository folder, in PowerShell:

```
powershell -ExecutionPolicy Bypass -File tools\build.ps1
powershell -ExecutionPolicy Bypass -File tools\run.ps1
powershell -ExecutionPolicy Bypass -File tests\run-tests.ps1
```

- `build.ps1` assembles SP-DOS into `build\esp\EFI\BOOT\BOOTX64.EFI`.
- `run.ps1` builds, then starts QEMU in a window with `build\esp` as its
  boot disk. Firmware messages also appear in the console.
- `run-tests.ps1` builds, then boots SP-DOS once per test in `tests\cases`,
  with no window, and checks the output through the serial port.

## License

MIT. See [LICENSE](LICENSE). FASM, in `fasm/`, is the exception: it's under
[its own license](fasm/LICENSE.TXT).
