; ===========================================================================
; SP-DOS - spx.inc
;
; Chapter 17: the SP-DOS program file, .SPX.
;
; An .SPX file is a program's bytes exactly as they'll sit in memory, with
; a 32-byte header at the front:
;
;   offset  0   'SPX1'          the signature: this is an SP-DOS program
;   offset  4   32              the header's size
;   offset  8   entry           where the program starts, counted from the
;                               start of the file
;   offset 16   memory          how many bytes the program needs: the file,
;                               plus room after it that starts out as zeros
;   offset 24   (0 in the file) the loader writes the address of the
;                               SP-DOS call entry here
;
; The loader can put the program anywhere in memory, so a program must
; never contain an address of its own: it reaches its labels relative to
; the instruction pointer (RIP), which is what FASM does for [label] in
; 64-bit code. See program.inc for how mistakes are caught.
; ===========================================================================

SPX_SIGNATURE   = 'SPX1'
SPX.Signature   = 0
SPX.HeaderSize  = 4
SPX.Entry       = 8
SPX.MemSize     = 16
SPX.DosCall     = 24
SPX_HDR_SIZE    = 32

SPX_MEM_MAX     = 64 * 1024 * 1024      ; the most memory a program may ask for
