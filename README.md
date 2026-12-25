# SP-DOS

A small disk operating system for 64-bit PCs, written entirely in x64 assembly
language, as the companion to the book *SP-DOS: Building a 64-Bit Operating
System from Scratch*.

SP-DOS runs on top of the PC's UEFI firmware, the way MS-DOS ran on top of
the BIOS. It boots in the QEMU emulator, and from a USB stick on PCs with UEFI firmware.
It has no networking.

> [!IMPORTANT]
> **New here? Start with [Getting Started with SP-DOS](docs/pdf/Getting-Started.pdf) (PDF).**
> It takes you from the download to your first commands:
>
> 1. Download the disk image, [sp-dos-usb.zip](https://github.com/JohnSnape/sp-dos/releases/latest/download/sp-dos-usb.zip),
>    from the [latest release](https://github.com/JohnSnape/sp-dos/releases/latest).
> 2. Put it on a USB stick.
> 3. Start the PC from the stick instead of the hard drive.
> 4. Turn Secure Boot off, if the PC refuses the stick.
>
> Nothing is installed on the PC. Take the stick out, and Windows is back.

## The book

*SP-DOS: Building a 64-Bit Operating System from Scratch* builds this system
from its first instruction, one chapter at a time. **[Read chapters 1 to 5 for
free](docs/pdf/Book-Chapters-1-5.pdf)** (PDF).

<!-- BOOK LINK: replace the next line with the link to the book. -->
The full book is still being written. It will be a printed book, and the link
will be here as soon as it's out.

## The manuals

| Manual | About | |
|---|---|---|
| Getting Started | Making the stick and starting the PC from it | [PDF](docs/pdf/Getting-Started.pdf) |
| User's Guide | SP-DOS from the beginning, every command and every message | [PDF](docs/pdf/Users-Guide.pdf) |
| SP-Write | The manuscript editor | [PDF](docs/pdf/SP-Write.pdf) |
| FILES | The file manager | [PDF](docs/pdf/Files.pdf) |
| FONTEDIT | Drawing letters, for the screen and for games | [PDF](docs/pdf/FontEdit.pdf) |
| INSTALL | Putting SP-DOS on a hard drive | [PDF](docs/pdf/Install.pdf) |
| SP Basic | Programming, for beginners and for those who know QBasic | [PDF](docs/pdf/SP-Basic.pdf) |
| SP Procedure | Menus, forms and jobs with several steps | [PDF](docs/pdf/SP-Procedure.pdf) |

The same documents are in `docs/docx` for Word, and in `docs/spw` for SP-Write.
The manuals are on the SP-DOS disk too, in its folder `DOCS`. In SP-DOS,
`SPWRITE -V */DOCS/GUIDE` shows the User's Guide.

## What's here

| Folder | Contents |
|---|---|
| `src/` | SP-DOS itself: the firmware layer, the kernel, the command interpreter, and the programs (editor, utilities) |
| `include/` | Shared definitions: the SP-DOS call table, UEFI structures, macros |
| `tools/` | Build and run scripts, and `mkfont.ps1`, which makes a typeface for SP-DOS from a font in Windows |
| `tests/` | Automated tests that boot SP-DOS in QEMU and check its output |
| `image/` | SP-DOS ready to use: `sp-dos-usb.zip`, with the image of a USB stick (the same file as in the [latest release](https://github.com/JohnSnape/sp-dos/releases/latest)) |
| `docs/` | The manuals and the book's first five chapters, as `pdf`, `docx` and `spw` |
| `examples/` | Nine small programs in assembly language, eleven in SP Basic and six procedures, from easy to harder, to read and change inside SP-DOS, and five typefaces, with the source of a sixth |
| `fasm/` | The flat assembler, running inside SP-DOS (by Tomasz Grysztar, under its own license) |
| `selfbuild/` | Batch files that build SP-DOS inside SP-DOS |

## Trying it without building it

Download `sp-dos-usb.zip` from the
[latest release](https://github.com/JohnSnape/sp-dos/releases/latest) (it is
also in this repository, in `image/`) and unpack it. The file in it,
`sp-dos-usb.img`, is a whole USB
stick of 64 MB. Write it to a stick with a program for disk images, such as
Rufus (choose DD mode) or balenaEtcher. **Everything on that stick is lost.**
Then turn Secure Boot off in the PC's setup screens, and choose the stick in
its boot menu. [Getting Started](docs/pdf/Getting-Started.pdf) explains each
step.

Or start it in the emulator. In PowerShell, `tools\run.ps1` does that with
SP-DOS built from the source.

SP-DOS runs from the stick and leaves the hard drive alone. It has been
tested on real PCs, and it works. The one exception is INSTALL, the program
that can put SP-DOS on the hard drive: it has only been tried in an emulator,
not on real hardware. Read [its manual](docs/pdf/Install.pdf) and make a
backup before you use it.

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

## Building and running (Linux)

Install FASM, QEMU and its UEFI firmware (on Ubuntu and Debian:
`sudo apt install fasm qemu-system-x86 ovmf`), and then:

```
bash tools/build.sh
bash tools/run.sh
```

`bash tools/run.sh -nographic` runs SP-DOS in the terminal. The automatic
tests and the disk tools (`mkfat.ps1`, `mkusb.ps1`) are for Windows only.

## The examples

The disk's folder `EXAMPLES` has the example programs: open an .ASM one with
`EDIT` and press F6, or run one from `EXAMPLES/BASIC` with `BASIC`. Those in `EXAMPLES/SPP` run when you type their name. A stick made with
`tools\mkusb.ps1` also has the folder `SRC`, with this source, so that you can
write programs in SP-DOS, or build SP-DOS itself.

## License

MIT. See [LICENSE](LICENSE). There are three exceptions:

- FASM, in `fasm/`, is under [its own license](fasm/LICENSE.TXT).
- Parts of SP Basic, in `src/programs/basic/`, follow the runtime library of
  QB64 Phoenix Edition, also under MIT. Its notice is in
  [src/programs/basic/README.md](src/programs/basic/README.md) and at the end
  of the SP Basic manual. Most of the letters in `src/fw/font.bin` are from there
  too.
- The manuals and the book's chapters, in `docs/`, are copyright John Snape. You
  may copy them along with SP-DOS. They may not be printed for sale or sold without permission.
