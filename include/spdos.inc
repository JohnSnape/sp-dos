; ===========================================================================
; SP-DOS - spdos.inc
;
; Facts about SP-DOS itself, shared by every part of it.
; ===========================================================================

; The version, shown by the start-up banner (and later by VERSION).
; The minor number follows the book's chapters while SP-DOS is being built.
SPDOS_MAJOR     = 0
SPDOS_MINOR     = 20

; The longest command line COMMAND accepts.
LINE_MAX        = 250

; The longest full pathname ("/VOLUME/FOLDER/FILE.TXT").
PATH_MAX        = 255
