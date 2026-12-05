; ===========================================================================
; SP-DOS - spdos.inc
;
; Facts about SP-DOS itself, shared by every part of it.
; ===========================================================================

; The version, shown by the start-up banner (and later by VERSION).
; Up to 0.29 the minor number is the book's chapter; what came after the
; book's last chapter starts at 0.30.
SPDOS_MAJOR     = 0
SPDOS_MINOR     = 30

; The longest command line COMMAND accepts.
LINE_MAX        = 250

; The longest full pathname ("/VOLUME/FOLDER/FILE.TXT").
PATH_MAX        = 255
