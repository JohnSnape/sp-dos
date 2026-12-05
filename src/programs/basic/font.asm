; ===========================================================================
; SP-DOS - programs\basic\font.asm
;
; FONT: a program's own letters. QBasic hasn't got this; it's SP-DOS's.
;
;   FONT "file"             use the letters in a typeface (FONTEDIT makes them)
;   FONT number, shape$     change one letter
;   FONT                    the usual ones again
;
; The letters in use are copies, in Letters8 (for the SCREEN modes with letters
; 8 rows high) and Letters16 (for those with 14 or 16). They're the usual ones
; again at the start of each program.
;
; FONT isn't a reserved word. Like TIMER ON, it's only seen as a statement when
; it can't be a variable, so old programs that have one go on working.
; ===========================================================================

; ---------------------------------------------------------------------------
; The compiler's part: RBX is after the word.
; ---------------------------------------------------------------------------
st_font:
        call    at_end
        jc      .usual
        call    expr
        cmp     al, T_STR
        je      .file
        mov     ecx, T_DBL
        call    convert
        call    need_comma
        call    expr_str
        op      op_font_letter
        ret
.file:
        op      op_font_file
        ret
.usual:
        op      op_font_usual
        ret

; ---------------------------------------------------------------------------
; fonts_usual: SP Basic's own letters. (Keeps all registers but RAX and RCX.)
; ---------------------------------------------------------------------------
fonts_usual:
        push    rsi
        push    rdi
        lea     rsi, [Font8]
        lea     rdi, [Letters8]
        mov     ecx, 256 * 8 / 4
        rep     movsd
        lea     rsi, [Font16]
        lea     rdi, [Letters16]
        mov     ecx, 256 * 16 / 4
        rep     movsd
        pop     rdi
        pop     rsi
        ret

op_font_usual:
        call    fonts_usual
        call    go_full
        mov     byte [Dirty], 1
        next

; ---------------------------------------------------------------------------
; op_font_letter: a number, and the letter's shape as a string: two hexadecimal
; digits for each row (16 of them for 8 rows, 28 for 14, 32 for 16), or a
; character for each dot (64, 112 or 128): a space or a period is off, and
; anything else on.
; ---------------------------------------------------------------------------
op_font_letter:
        cvtsd2si eax, qword [rbp - 16]
        cmp     eax, 255
        ja      .bad
        mov     edi, eax
        mov     rsi, [rbp - 8]
        mov     ecx, [rsi + STR.Len]
        add     rsi, STR_TEXT
        xor     r8d, r8d                ; R8 = 1: a character for each dot
        mov     eax, ecx
        cmp     eax, 32
        jbe     .digits
        inc     r8d
        test    eax, 3                  ; (so 64, 112 and 128 are 16, 28 and 32)
        jnz     .bad
        shr     eax, 2
.digits:
        lea     rdx, [Letters8]         ; where it goes
        cmp     eax, 16
        je      .eight
        lea     rdx, [Letters16]
        add     edi, edi
        cmp     eax, 32
        je      .eight
        inc     rdx                     ; 14 rows: the first stays, and the last
        cmp     eax, 28
        jne     .bad
.eight:
        lea     rdi, [rdx + rdi * 8]
        shr     eax, 1
        mov     r9d, eax                ; R9 = the rows
        lea     rdx, [WordBuf]          ; first there, in case there's a mistake
        mov     r10, rdx
        mov     ecx, r9d
.row:
        xor     r11d, r11d
        test    r8d, r8d
        jz      .hex
        mov     r8d, 8                  ; eight dots
.dot:
        add     r11d, r11d
        lodsb
        cmp     al, ' '
        je      .off
        cmp     al, '.'
        je      .off
        inc     r11d
.off:
        dec     r8d
        jnz     .dot
        inc     r8d
        jmp     .have
.hex:
        call    .digit
        call    .digit
.have:
        mov     [rdx], r11b
        inc     rdx
        dec     ecx
        jnz     .row
        mov     rsi, r10                ; it's all right: put it there
        mov     ecx, r9d
        rep     movsb
        vpop    rcx
        call    str_release
        sub     rbp, 8
        call    go_full
        mov     byte [Dirty], 1
        next
.digit:
        lodsb
        shl     r11d, 4
        sub     al, '0'
        cmp     al, 9
        jbe     .put
        sub     al, 'A' - '0'
        and     al, 0xDF                ; (small letters are 32 higher)
        cmp     al, 5
        ja      .not_hex
        add     al, 10
.put:
        movzx   eax, al
        or      r11d, eax
        ret
.not_hex:
        add     rsp, 8
.bad:
        jmp     rt_e5

; ---------------------------------------------------------------------------
; op_font_file: a typeface with letters 8 dots wide, and 8, 14 or 16 high. The
; ones of 8 are used in SCREEN 1, 2, 7, 8 and 13, the others in the rest.
;
; In a file without a table (FONTEDIT's for SP Basic), letter n becomes
; CHR$(n). A table says which characters the letters are, and then each goes
; where the old PC had it. Characters the file hasn't got stay as they are.
; ---------------------------------------------------------------------------
op_font_file:
        call    path_top
        mov     rdi, rsp                ; font_load is like other programs'
        and     rsp, -16                ; routines: it needs RSP at a multiple of
        sub     rsp, 48                 ; 16 at the call
        mov     [rsp + 32], rdi
        lea     rcx, [PathBuf]
        call    font_load
        mov     rsp, [rsp + 32]
        jc      .failed
        cmp     qword [FontRec + FT.Width], 8
        jne     .unfit
        mov     rcx, [FontRec + FT.Height]
        lea     rdx, [Letters8]         ; RDX = where letter 0 goes, R8 = from
        mov     r8d, 8                  ; one to the next there
        cmp     ecx, 8
        je      .fits
        lea     rdx, [Letters16]
        mov     r8d, 16
        cmp     ecx, 16
        je      .fits
        inc     rdx
        cmp     ecx, 14
        jne     .unfit
.fits:
        xor     r9d, r9d                ; R9 = the letter
        cmp     byte [TableKind], 0
        jne     .table
        mov     rsi, [First]
.nth:
        cmp     r9, [Count]
        jae     .done
        mov     rdi, rdx
        mov     ecx, dword [LetterBytes]
        rep     movsb
        add     rdx, r8
        inc     r9d
        cmp     r9d, 256
        jb      .nth
        jmp     .done
.table:                                 ; R9 = a character of Windows-1252
        lea     rax, [Which]
        cmp     dword [rax + r9 * 4], 0
        jl      .skip
        mov     eax, r9d
        cmp     eax, 128
        jb      .place
        lea     rcx, [PcOrder]
        movzx   eax, byte [rcx + r9 - 128]
        cmp     eax, 128                ; (a plain one that only looks like it)
        jae     .place
        cmp     eax, 0x14
        je      .place
        cmp     eax, 0x15
        jne     .skip
.place:
        imul    eax, r8d
        lea     rdi, [rdx + rax]
        mov     rsi, r9
        imul    rsi, [LetterBytes]
        lea     rax, [Letters]
        add     rsi, rax
        mov     ecx, dword [LetterBytes]
        rep     movsb
.skip:
        inc     r9d
        cmp     r9d, 256
        jb      .table
.done:
        call    font_free
        call    go_full
        mov     byte [Dirty], 1
        next
.unfit:
        call    font_free
        jmp     rt_e5
.failed:
        push    rax
        call    font_free
        pop     rax
        test    eax, eax
        jz      rt_e5                   ; it isn't a typeface
        jmp     dos_error

; font_free: give back the memory that held the file.
font_free:
        mov     rcx, [FontFile]
        test    rcx, rcx
        jz      .out
        mov     qword [FontFile], 0
        sys     DOS_FREE, rcx
.out:
        ret
