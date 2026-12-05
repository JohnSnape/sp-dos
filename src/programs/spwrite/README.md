# SPWRITE

SP-Write for SP-DOS: a manuscript editor. It edits, checks and shows `.spw`
files, and exports them for Adobe InDesign or as plain text. The same files
work in SP-Write for Windows. How to use it is in `docs/spw/SPWRITE.SPW`.

`../spwrite.asm` is the main file: the command line, loading and saving, and
all the variables. It includes these:

| File | What it does |
|---|---|
| `common.asm` | Memory blocks that grow, character sets, reading and writing files |
| `commands.asm` | The dot commands, the style names, and stylesheets |
| `parse.asm` | Reads the manuscript and makes three lists: what each line is, how each character is colored, and the steps that lay the text out |
| `format.asm` | Follows the steps to make the formatted view (`-V`, `-T`) and the plain text export (`-S`) |
| `icml.asm` | Follows the same steps to make the InDesign export (`-E`) |
| `screen.asm` | Draws the screen, and prints only what has changed |
| `editor.asm` | The editor's keys, and changing the text |

The text is one block of memory. Every change is followed by reading the
whole manuscript again, so there's no second copy of anything to keep right.

The InDesign and plain text exports are the same, byte for byte, as the ones
SP-Write for Windows makes. The test `tests/cases/spwrite.test` compares them
with files in `tests/expect/spwrite` that the Windows program wrote.
