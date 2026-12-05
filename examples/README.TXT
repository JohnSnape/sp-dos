Example programs for SP-DOS, in assembly language, from easy to harder:

  01-HELLO    print a line and end
  02-INPUT    read what's typed
  03-NUMBERS  turn text into numbers, and do arithmetic
  04-COLORS   colors, and text anywhere on the screen
  05-KEYS     the arrow keys and Esc
  06-FILES    write a file and read it back
  07-CPU      ask the processor about itself
  08-PRIMES   memory, and the command line
  09-GUESS    a small game

The folder BASIC has eleven more, in SP Basic. For those:

  BASIC -E */EXAMPLES/BASIC/10-SNAKE

and press F5. Their manual is */DOCS/BASIC.

The folder SPP has procedures: menus, forms and jobs of several steps. Typing
a name runs one:

  */EXAMPLES/SPP/02-MENU

Their manual is */DOCS/SPP.

The folder FONTS has typefaces for the screen, and MYFONT.ASM, which makes one
with letters you draw yourself. FONTEDIT is an easier way to draw them, and its
manual is */DOCS/FONTEDIT. To try one:

  MODE -F */EXAMPLES/FONTS/LARGE.PSF

LARGE has smooth edges where the usual letters have steps. On a large screen
it's the same size as they are. TERMINAL looks very different.

MODE -F alone goes back to SP-DOS's own letters.

GAME.PSF has pictures for games in SP Basic, and BASIC/11-MAZE is one.

To read, change and run one in assembly language:

  EDIT 01-HELLO.ASM

and press F6. F5 assembles it without running it. If there's a mistake, EDIT
goes to the line it's in and says what's wrong.

Each one ends with something to try. Your changes stay on the stick, so copy
the file first if you want to keep it as it was:

  COPY 02-INPUT.ASM MINE.ASM

The calls they use are listed in SP-DOS's source, with a few words about each:

  EDIT */SRC/include/dos.inc

The SP-DOS Programmer's Reference, a printed book, explains them all.
