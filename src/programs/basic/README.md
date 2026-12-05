# BASIC

SP Basic for SP-DOS: a language like QBasic, with graphics, sound and an
editor. How to use it is in `docs/spw/BASIC.SPW`.

`../basic.asm` is the main file: the command line and all the variables. It
includes these:

| File | What it does |
|---|---|
| `common.asm` | Types, records, macros, and the compiler's memory |
| `strings.asm` | Strings, and the functions that work on them |
| `words.asm` | The language's words, and which routine belongs to each |
| `lexer.asm` | Turns the program's text into tokens |
| `symbols.asm` | Variables, arrays, TYPEs and constants |
| `expr.asm` | Expressions and built-in functions |
| `compile.asm` | Labels, SUBs and blocks: from tokens to code |
| `stmt.asm`, `stmt2.asm` | The statements |
| `vm.asm` | The machine that runs the code |
| `number.asm` | Numbers to text and back, arithmetic functions, RND |
| `output.asm` | PRINT, WRITE, error messages, the clock |
| `page.asm` | The SCREEN modes, text on them, and showing them |
| `font.asm` | FONT: a program's own letters (the file is read by `../mode/font.asm`) |
| `graphics.asm` | PSET, LINE, CIRCLE, PAINT, DRAW, GET, PUT and the rest |
| `input.asm` | The keyboard, INPUT, READ, and the events |
| `files.asm` | Files, folders, SHELL, and the PC's memory as programs see it |
| `sound.asm` | BEEP, SOUND and PLAY |
| `editor.asm` | The editor |

The `.bin` files are the characters' shapes (`font8`, `font16`), the colors of
256-color and EGA screens (`pal256`, `pal64`), and a plain character for each
of the PC's own (`cp437`).

`tests/cases/basic.test` runs test programs and compares what they print and
draw with SP Basic for Windows and QB64 Phoenix Edition.

## What comes from QB64 Phoenix Edition

These follow its runtime library, libqb: how numbers become text and PRINT
USING (`number.asm`), RND and RANDOMIZE, the fonts and colors, the table of
SCREEN modes and PALETTE's colors (`page.asm`), all of `graphics.asm` but the
ports, and how PLAY reads its string (`sound.asm`). Its license:

```
Copyright 2007-2022 Galleon & The QB64 Team
Copyright 2022-2023 QB64 Phoenix Edition Team

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```
