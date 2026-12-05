; ===========================================================================
; SP-DOS - programs\mode\font.asm
;
; MODE -F: read a typeface from a file. Three kinds of file are understood:
;
;   PSF, version 2   what Linux uses for its text screens: letters of any
;                    width and height, and perhaps a table saying which
;                    character each one is
;   PSF, version 1   an older kind, with letters of 8 pixels wide
;   raw              256 letters of 8 pixels wide in the old PC's order, and
;                    nothing else: the typefaces made for MS-DOS
;
; Whatever the file has, the kernel gets 256 letters in SP-DOS's own order,
; Windows-1252.
; ===========================================================================

FONT_FILE_MAX   = 1024 * 1024
PSF2_MAGIC      = 0x864AB572
PSF1_MAGIC      = 0x0436

PSF2.HeaderSize = 8                     ; where the letters start
PSF2.Flags      = 12                    ; 1: there's a table after them
PSF2.Count      = 16                    ; how many letters
PSF2.Bytes      = 20                    ; bytes for each
PSF2.Height     = 24
PSF2.Width      = 28

; @book-begin loadfont
; ---------------------------------------------------------------------------
; font_load: RCX = a file's name. Reads it, and fills in FontRec and Letters.
; Carry set: RAX = the error, or 0 if the file isn't a typeface.
; ---------------------------------------------------------------------------
font_load:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        dos     DOS_OPEN, rcx, 1
        jc      .out
        mov     rbx, rax
        dos     DOS_ALLOC, FONT_FILE_MAX
        jc      .close
        mov     [FontFile], rax
        mov     rsi, rax                ; RSI = the file in memory
        dos     DOS_READ, rbx, rsi, FONT_FILE_MAX
        jc      .close
        mov     rdi, rax                ; RDI = its length
        dos     DOS_CLOSE, rbx
        cmp     rdi, 1024               ; (not even half a typeface)
        jb      .bad
        lea     rax, [rsi + rdi]
        mov     [FileEnd], rax

        ; What kind is it? Find the letters' width and height, how many there
        ; are, where they start, and the table (0: there's none).
        cmp     dword [rsi], PSF2_MAGIC
        je      .psf2
        cmp     word [rsi], PSF1_MAGIC
        je      .psf1
        test    edi, 255                ; raw: the length gives the height
        jnz     .bad
        shr     rdi, 8
        mov     [FontRec + FT.Width], 8
        mov     [FontRec + FT.Height], rdi
        mov     [Count], 256
        mov     [First], rsi
        mov     byte [TableKind], 0
        jmp     .check
.psf1:
        mov     [FontRec + FT.Width], 8
        movzx   eax, byte [rsi + 3]
        mov     [FontRec + FT.Height], rax
        mov     al, [rsi + 2]
        mov     ecx, 256                ; or twice as many
        test    al, 1
        jz      .count
        add     ecx, ecx
.count:
        mov     [Count], rcx
        and     al, 6
        mov     [TableKind], al         ; 2, 4 or 6: in 16 bits
        add     rsi, 4
        mov     [First], rsi
        jmp     .check
.psf2:
        mov     eax, [rsi + PSF2.Width]
        mov     [FontRec + FT.Width], rax
        mov     eax, [rsi + PSF2.Height]
        mov     [FontRec + FT.Height], rax
        mov     eax, [rsi + PSF2.Count]
        mov     [Count], rax
        mov     al, [rsi + PSF2.Flags]
        and     al, 1
        mov     [TableKind], al         ; 1: in UTF-8
        mov     eax, [rsi + PSF2.HeaderSize]
        add     rax, rsi
        mov     [First], rax

        ; A file can say anything, so nothing in it is believed until it's
        ; certain that all the letters are inside the file.
.check:
        mov     rax, [FontRec + FT.Width]
        lea     rcx, [rax - FONT_MIN_W]
        cmp     rcx, FONT_MAX_W - FONT_MIN_W
        ja      .bad
        mov     rdx, [FontRec + FT.Height]
        lea     rcx, [rdx - FONT_MIN_H]
        cmp     rcx, FONT_MAX_H - FONT_MIN_H
        ja      .bad
        add     eax, 7
        shr     eax, 3
        imul    eax, edx
        mov     [LetterBytes], rax
        mov     rcx, [Count]
        cmp     rcx, 128
        jb      .bad
        cmp     rcx, 65536
        ja      .bad
        imul    rax, rcx
        add     rax, [First]
        mov     [Table], rax
        cmp     rax, [FileEnd]
        ja      .bad

        ; Which letter in the file is each of SP-DOS's 256 characters?
        lea     rdi, [Which]
        mov     ecx, 256
        or      eax, -1                 ; -1: not found
        rep     stosd
        call    font_match
        lea     rdi, [Letters]
        mov     [FontRec + FT.Letters], rdi
        xor     ebx, ebx                ; RBX = the character
.next:
        mov     ecx, ebx
        call    font_which
        imul    rax, [LetterBytes]
        add     rax, [First]
        mov     rsi, rax
        mov     rcx, [LetterBytes]
        rep     movsb
        inc     ebx
        cmp     ebx, 256
        jb      .next
        clc
        jmp     .out
.close:
        mov     rsi, rax
        dos     DOS_CLOSE, rbx
        mov     rax, rsi
        stc
        jmp     .out
.bad:
        xor     eax, eax
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; font_which: ECX = a character -> RAX = its letter in the file. One that isn't
; there gets a letter that looks like it, or else a question mark.
; ---------------------------------------------------------------------------
font_which:
        lea     rdx, [Which]
        mov     eax, [rdx + rcx * 4]
        test    eax, eax
        jns     .out
        cmp     ecx, 128
        jb      .none
        lea     r8, [Similar]
        movzx   ecx, byte [r8 + rcx - 128]
        mov     eax, [rdx + rcx * 4]
        test    eax, eax
        jns     .out
.none:
        mov     eax, [rdx + '?' * 4]
        test    eax, eax
        jns     .out
        xor     eax, eax
.out:
        ret

; ---------------------------------------------------------------------------
; font_match: fill in Which, from the file's table, or from the old PC's order
; if it has none.
;
; The table has an entry for each letter, in order: the characters it's used
; for, in Unicode, and then an end mark. What follows a "sequence" mark, until
; the end of the entry, is for letters made of two characters, and isn't used.
; ---------------------------------------------------------------------------
font_match:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        cmp     byte [TableKind], 0
        jne     .table
        lea     rdi, [Which]
        lea     rsi, [PcOrder]
        xor     ecx, ecx
.pc:
        mov     eax, ecx
        cmp     ecx, 128
        jb      .pc_put
        movzx   eax, byte [rsi + rcx - 128]
.pc_put:
        cmp     rax, [Count]
        jae     .pc_next
        mov     [rdi + rcx * 4], eax
.pc_next:
        inc     ecx
        cmp     ecx, 256
        jb      .pc
        jmp     .out

.table:
        mov     rsi, [Table]
        xor     ebx, ebx                ; EBX = the letter
        xor     edi, edi                ; EDI = 1: in a sequence
.next:
        cmp     byte [TableKind], 1
        je      .utf8
        lea     rax, [rsi + 2]          ; PSF 1: 16 bits each
        cmp     rax, [FileEnd]
        ja      .out
        movzx   eax, word [rsi]
        add     rsi, 2
        cmp     eax, 0xFFFF
        je      .end_mark
        cmp     eax, 0xFFFE
        je      .sequence
        jmp     .have
.utf8:
        cmp     rsi, [FileEnd]          ; PSF 2: UTF-8, where FF and FE don't
        jae     .out                    ; occur
        movzx   eax, byte [rsi]
        inc     rsi
        cmp     eax, 0xFF
        je      .end_mark
        cmp     eax, 0xFE
        je      .sequence
        cmp     eax, 0x80
        jb      .have
        mov     ecx, 0x1F               ; C0-DF: one more byte
        mov     edx, 1
        cmp     eax, 0xE0
        jb      .more
        mov     ecx, 0x0F               ; E0-EF: two
        inc     edx
        cmp     eax, 0xF0
        jb      .more
        mov     ecx, 0x07               ; F0-F7: three
        inc     edx
.more:
        and     eax, ecx
.byte:
        cmp     rsi, [FileEnd]
        jae     .out
        movzx   ecx, byte [rsi]
        mov     r8d, ecx
        and     r8d, 0xC0
        cmp     r8d, 0x80               ; (a mark, or a mistake in the file)
        jne     .next
        inc     rsi
        and     ecx, 0x3F
        shl     eax, 6
        or      eax, ecx
        dec     edx
        jnz     .byte
.have:
        test    edi, edi
        jnz     .next
        cmp     eax, 0x80               ; the same number in Windows-1252?
        jb      .same
        cmp     eax, 0xA0
        jb      .next
        cmp     eax, 0x100
        jb      .same
        lea     r8, [High]              ; or one of 128 to 159?
        xor     ecx, ecx
.high:
        cmp     ax, [r8 + rcx * 2]
        je      .found
        inc     ecx
        cmp     ecx, 32
        jb      .high
        jmp     .next
.found:
        cmp     eax, 0xFFFF
        ja      .next
        lea     eax, [rcx + 128]
.same:
        lea     r8, [Which]
        cmp     dword [r8 + rax * 4], 0
        jge     .next                   ; the first one counts
        mov     [r8 + rax * 4], ebx
        jmp     .next
.sequence:
        mov     edi, 1
        jmp     .next
.end_mark:
        xor     edi, edi
        inc     ebx
        cmp     rbx, [Count]
        jb      .next
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; Windows-1252's 128 to 159 in Unicode (0: not used).
High            dw      0x20AC, 0,      0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021
                dw      0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0,      0x017D, 0
                dw      0,      0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014
                dw      0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0,      0x017E, 0x0178

; For characters 128 to 255: an ordinary one that looks like it...
Similar         db      0x45, 0x3F, 0x2C, 0x66, 0x22, 0x2E, 0x2B, 0x2B, 0x5E, 0x25, 0x53, 0x3C, 0x4F, 0x3F, 0x5A, 0x3F
                db      0x3F, 0x27, 0x27, 0x22, 0x22, 0x2A, 0x2D, 0x2D, 0x7E, 0x54, 0x73, 0x3E, 0x6F, 0x3F, 0x7A, 0x59
                db      0x20, 0x21, 0x63, 0x4C, 0x6F, 0x59, 0x7C, 0x53, 0x22, 0x63, 0x61, 0x3C, 0x2D, 0x2D, 0x52, 0x2D
                db      0x6F, 0x2B, 0x32, 0x33, 0x27, 0x75, 0x50, 0x2E, 0x2C, 0x31, 0x6F, 0x3E, 0x2F, 0x2F, 0x2F, 0x3F
                db      0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x43, 0x45, 0x45, 0x45, 0x45, 0x49, 0x49, 0x49, 0x49
                db      0x44, 0x4E, 0x4F, 0x4F, 0x4F, 0x4F, 0x4F, 0x78, 0x4F, 0x55, 0x55, 0x55, 0x55, 0x59, 0x50, 0x42
                db      0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x63, 0x65, 0x65, 0x65, 0x65, 0x69, 0x69, 0x69, 0x69
                db      0x64, 0x6E, 0x6F, 0x6F, 0x6F, 0x6F, 0x6F, 0x2F, 0x6F, 0x75, 0x75, 0x75, 0x75, 0x79, 0x70, 0x79

; ...and where the old PC had it, or that same look-alike if it hadn't.
PcOrder         db      0x45, 0x3F, 0x2C, 0x9F, 0x22, 0x2E, 0x2B, 0x2B, 0x5E, 0x25, 0x53, 0x3C, 0x4F, 0x3F, 0x5A, 0x3F
                db      0x3F, 0x27, 0x27, 0x22, 0x22, 0x2A, 0x2D, 0x2D, 0x7E, 0x54, 0x73, 0x3E, 0x6F, 0x3F, 0x7A, 0x59
                db      0xFF, 0xAD, 0x9B, 0x9C, 0x6F, 0x9D, 0x7C, 0x15, 0x22, 0x63, 0xA6, 0xAE, 0xAA, 0x2D, 0x52, 0x2D
                db      0xF8, 0xF1, 0xFD, 0x33, 0x27, 0xE6, 0x14, 0xFA, 0x2C, 0x31, 0xA7, 0xAF, 0xAC, 0xAB, 0x2F, 0xA8
                db      0x41, 0x41, 0x41, 0x41, 0x8E, 0x8F, 0x92, 0x80, 0x45, 0x90, 0x45, 0x45, 0x49, 0x49, 0x49, 0x49
                db      0x44, 0xA5, 0x4F, 0x4F, 0x4F, 0x4F, 0x99, 0x78, 0x4F, 0x55, 0x55, 0x55, 0x9A, 0x59, 0x50, 0xE1
                db      0x85, 0xA0, 0x83, 0x61, 0x84, 0x86, 0x91, 0x87, 0x8A, 0x82, 0x88, 0x89, 0x8D, 0xA1, 0x8C, 0x8B
                db      0x64, 0xA4, 0x95, 0xA2, 0x93, 0x6F, 0x94, 0xF6, 0x6F, 0x97, 0xA3, 0x96, 0x81, 0x79, 0x70, 0x98

macro font_data
{
align 8
FontRec         rq      3
Count           dq      ?               ; how many letters are in the file
First           dq      ?               ; the address of the first
LetterBytes     dq      ?               ; bytes for each
Table           dq      ?               ; what comes after the last
FileEnd         dq      ?
FontFile        dq      ?               ; the memory it's in, for who wants it back
TableKind       db      ?               ; 0 no table, 1 in UTF-8, others: 16 bits
align 4
Which           rd      256             ; each character's letter in the file
Letters         rb      256 * FONT_MAX_H * (FONT_MAX_W / 8)
}
