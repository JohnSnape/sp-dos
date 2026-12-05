; ===========================================================================
; SP-DOS - programs\fontedit\file.asm
;
; FONTEDIT's files: opening one, starting a new one, and saving.
; ===========================================================================

; ---------------------------------------------------------------------------
; file_open: RCX = a file's name. Its letters take the place of the ones that
; were there, if it can be used. Carry set: RAX = the error, or 0 if it isn't a
; typeface.
; ---------------------------------------------------------------------------
file_open:
        keep    rbx, rsi, rdi
        mov     rbx, rcx
        lea     rdi, [FontRec]          ; keep what's there until it's certain
        lea     rsi, [FontRec]
        lea     rdi, [KeepRec]
        mov     ecx, FT_SIZE
        rep     movsb
        mov     rax, [LetterBytes]
        mov     [KeepBytes], rax
        mov     rcx, rbx
        call    font_load
        jnc     .loaded
        push    rax
        lea     rsi, [KeepRec]
        lea     rdi, [FontRec]
        mov     ecx, FT_SIZE
        rep     movsb
        mov     rax, [KeepBytes]
        mov     [LetterBytes], rax
        sub     rsp, 8
        call    font_done
        add     rsp, 8
        pop     rax
        stc
        jmp     .out
.loaded:
        mov     byte [Kind], KIND_SCREEN
        cmp     byte [TableKind], 0
        jne     .blank
        ; No table: letter n is simply the nth. font_load has put them in
        ; Windows's order, so take them from the file again.
        mov     byte [Kind], KIND_GAME
        mov     rsi, [First]
        lea     rdi, [Letters]
        mov     rcx, [Count]
        cmp     rcx, 256
        jbe     .count
        mov     ecx, 256
.count:
        mov     rax, rcx
        imul    rcx, [LetterBytes]
        rep     movsb
        mov     ecx, 256
        sub     rcx, rax
        imul    rcx, [LetterBytes]
        xor     eax, eax
        rep     stosb
        jmp     .name
.blank:                                 ; the first 32 are rarely there: empty,
        xor     ebx, ebx                ; and not a question mark
.control:
        lea     rax, [Which]
        cmp     dword [rax + rbx * 4], 0
        jge     .there
        mov     rdi, rbx
        imul    rdi, [LetterBytes]
        lea     rax, [Letters]
        add     rdi, rax
        mov     rcx, [LetterBytes]
        xor     eax, eax
        rep     stosb
.there:
        inc     ebx
        cmp     ebx, 32
        jb      .control
.name:
        call    font_done
        lea     rcx, [FileName]
        lea     rdx, [AskBuf]
        lea     rax, [Arg]
        cmp     byte [Started], 0
        cmove   rdx, rax
        call    copy_name
        call    start_fresh
        clc
.out:
        give    rbx, rsi, rdi
        ret

; start_fresh: new letters, with nothing changed and nothing to undo.
start_fresh:
        mov     byte [Started], 1
        mov     byte [ListStale], 1
        mov     byte [Changed], 0
        mov     byte [Pen], PEN_UP
        mov     dword [UndoCount], 0
        mov     dword [PenX], 0
        mov     dword [PenY], 0
        mov     dword [GridTop], 0
        ret

; font_done: give back the memory that held the file.
font_done:
        sub     rsp, 40
        mov     rcx, [FontFile]
        test    rcx, rcx
        jz      .out
        mov     qword [FontFile], 0
        dos     DOS_FREE, rcx
.out:
        add     rsp, 40
        ret

; copy_name: RCX = to, RDX = from, both of PATH_MAX + 1 at least.
copy_name:
        xor     eax, eax
.next:
        mov     r8b, [rdx + rax]
        cmp     eax, PATH_MAX
        jb      .put
        xor     r8d, r8d
.put:
        mov     [rcx + rax], r8b
        inc     eax
        test    r8b, r8b
        jnz     .next
        ret

; add_psf: if FileName's last part has no dot, .PSF.
add_psf:
        lea     rcx, [FileName]
        xor     edx, edx                ; DL = 1: there's a dot
.next:
        mov     al, [rcx]
        test    al, al
        jz      .end
        inc     rcx
        cmp     al, '.'
        jne     .slash
        mov     dl, 1
        jmp     .next
.slash:
        cmp     al, '/'
        jne     .next
        xor     edx, edx
        jmp     .next
.end:
        test    dl, dl
        jnz     .out
        mov     dword [rcx], '.PSF'
        mov     byte [rcx + 4], 0
.out:
        ret

; ---------------------------------------------------------------------------
; file_new: what are the letters for? They start as ordinary ones, to change.
; Carry set for Esc.
; ---------------------------------------------------------------------------
file_new:
        keep    rbx, rsi, rdi
        call    wipe
.again:
        lea     rsi, [t_new]
        mov     ebx, 2                  ; RBX = the row
.row:
        cmp     byte [rsi], 0
        je      .ask
        lea     rdi, [Line]
.copy:
        lodsb
        cmp     al, 10
        je      .show
        stosb
        jmp     .copy
.show:
        mov     byte [rdi], 0
        mov     ecx, 4
        mov     rdx, rbx
        mov     r9d, C_TEXT
        cmp     ebx, 2
        jne     .color
        mov     r9d, C_BRIGHT
.color:
        call    put_text
        inc     ebx
        jmp     .row
.ask:
        call    scr_show
        call    cursor_home
        dos     DOS_GETKEY
        mov     ecx, eax
        shr     ecx, 16
        cmp     ecx, K_ESC
        je      .no
        cmp     al, 27
        je      .no
        test    ecx, ecx
        jnz     .again
        cmp     al, '1'
        jb      .again
        cmp     al, '4'
        ja      .again
        sub     al, '1'
        movzx   ebx, al                 ; EBX = 0 to 3

        mov     qword [FontRec + FT.Width], 8
        mov     qword [FontRec + FT.Height], 16
        mov     qword [LetterBytes], 16
        lea     rax, [Letters]
        mov     [FontRec + FT.Letters], rax
        mov     byte [Kind], KIND_GAME
        lea     rsi, [Basic8]
        mov     ecx, 256 * 8
        test    ebx, ebx
        jnz     .sixteen
        mov     qword [FontRec + FT.Height], 8
        mov     qword [LetterBytes], 8
        jmp     .letters
.sixteen:
        mov     ecx, 256 * 16
        lea     rsi, [Basic16]
        cmp     ebx, 1
        je      .letters
        mov     byte [Kind], KIND_SCREEN
        lea     rsi, [Screen16]
        cmp     ebx, 2
        je      .letters
        call    double
        jmp     .made
.letters:
        lea     rdi, [Letters]
        rep     movsb
.made:
        call    start_fresh
        clc
        jmp     .out
.no:
        stc
.out:
        give    rbx, rsi, rdi
        ret

; ---------------------------------------------------------------------------
; double: SP-DOS's letters at 16 x 32. Each dot becomes four. Where two dots
; meet at a corner, a piece is filled in, so that a slope isn't a staircase.
; (The method is known as Scale2x.)
; ---------------------------------------------------------------------------
double:
        keep    rbx, rsi, rdi, r12, r13, r14, r15
        mov     qword [FontRec + FT.Width], 16
        mov     qword [FontRec + FT.Height], 32
        mov     qword [LetterBytes], 64
        lea     rdi, [Letters]
        mov     ecx, 256 * 64 / 4
        xor     eax, eax
        push    rdi
        rep     stosd
        pop     rdi
        xor     r12d, r12d              ; R12 = the letter
.letter:
        xor     r13d, r13d              ; R13 = the row
.row:
        xor     r14d, r14d              ; R14 = the column
.dot:
        lea     edx, [r13 - 1]          ; the four neighbors, and the dot
        mov     ecx, r14d
        call    small_dot
        mov     r8d, eax                ; R8 = above
        lea     edx, [r13 + 1]
        call    small_dot
        mov     r9d, eax                ; R9 = below
        mov     edx, r13d
        lea     ecx, [r14 - 1]
        call    small_dot
        mov     r10d, eax               ; R10 = left
        lea     ecx, [r14 + 1]
        call    small_dot
        mov     r11d, eax               ; R11 = right
        mov     ecx, r14d
        call    small_dot
        imul    esi, eax, 15            ; ESI = the four parts: 8 and 4 above
        cmp     r8d, r9d                ; each other's right, 2 and 1 below
        je      .put
        cmp     r10d, r11d
        je      .put
        cmp     r10d, r8d
        mov     ecx, 8
        mov     edx, r10d
        call    .part
        cmp     r11d, r8d
        mov     ecx, 4
        mov     edx, r11d
        call    .part
        cmp     r10d, r9d
        mov     ecx, 2
        mov     edx, r10d
        call    .part
        cmp     r11d, r9d
        mov     ecx, 1
        mov     edx, r11d
        call    .part
.put:
        mov     eax, r14d               ; the byte and the place in it
        shr     eax, 2
        mov     ecx, r14d
        and     ecx, 3
        add     ecx, ecx
        mov     edx, esi
        shr     edx, 2
        shl     edx, 6
        shr     edx, cl                 ; the upper two
        mov     r15d, r13d
        shl     r15d, 2
        add     r15d, eax
        or      [rdi + r15], dl
        mov     edx, esi
        and     edx, 3
        shl     edx, 6
        shr     edx, cl
        or      [rdi + r15 + 2], dl
        inc     r14d
        cmp     r14d, 8
        jb      .dot
        inc     r13d
        cmp     r13d, 16
        jb      .row
        add     rdi, 64
        inc     r12d
        cmp     r12d, 256
        jb      .letter
        give    rbx, rsi, rdi, r12, r13, r14, r15
        ret
; .part: if the flags say the two neighbors are equal, part ECX becomes EDX.
.part:
        jne     .as_it_was
        not     ecx
        and     esi, ecx
        not     ecx
        test    edx, edx
        jz      .as_it_was
        or      esi, ecx
.as_it_was:
        ret

; small_dot: EAX = the dot in column ECX, row EDX of SP-DOS's letter R12, 0 if
; that's outside. Changes nothing else.
small_dot:
        xor     eax, eax
        cmp     ecx, 8
        jae     .out
        cmp     edx, 16
        jae     .out
        push    rcx
        push    rdx
        mov     eax, r12d
        shl     eax, 4
        add     eax, edx
        lea     rdx, [Screen16]
        mov     al, [rdx + rax]
        shl     al, cl
        shr     al, 7
        movzx   eax, al
        pop     rdx
        pop     rcx
.out:
        ret

; ---------------------------------------------------------------------------
; file_save: F2. Asks for a name if there's none yet, or if Changed is 0.
; ---------------------------------------------------------------------------
file_save:
        keep    rbx, rsi, rdi
        cmp     byte [FileName], 0
        je      .ask
        cmp     byte [Changed], 0
        jne     .make
        lea     rdx, [FileName]         ; saved already: another name?
        jmp     .ask_name
.ask:
        xor     edx, edx
.ask_name:
        lea     rcx, [t_save_as]
        call    ask_line
        jc      .out
        lea     rsi, [FileName]         ; (the old one, for when it's No)
        lea     rcx, [OldName]
        mov     rdx, rsi
        call    copy_name
        lea     rcx, [FileName]
        lea     rdx, [AskBuf]
        call    copy_name
        call    add_psf
        lea     rcx, [FileName]
        lea     rdx, [OldName]
        call    str_compare
        test    eax, eax
        jz      .make
        dos     DOS_FILEINFO, addr FileName, addr KeepRec
        jc      .make
        lea     rcx, [t_exists]
        call    ask_key
        cmp     al, 'Y'
        je      .make
        lea     rcx, [FileName]
        lea     rdx, [OldName]
        call    copy_name
        jmp     .out

        ; A header of 32 bytes, the letters, and perhaps a table.
.make:
        lea     rdi, [FileOut]
        mov     eax, PSF2_MAGIC
        stosd
        xor     eax, eax                ; the version
        stosd
        mov     eax, 32                 ; where the letters start
        stosd
        movzx   eax, byte [Kind]        ; 1: there's a table
        stosd
        mov     eax, 256
        stosd
        mov     eax, dword [LetterBytes]
        stosd
        mov     eax, dword [FontRec + FT.Height]
        stosd
        mov     eax, dword [FontRec + FT.Width]
        stosd
        lea     rsi, [Letters]
        mov     rcx, [LetterBytes]
        shl     rcx, 8
        rep     movsb
        cmp     byte [Kind], KIND_GAME
        je      .write
        xor     ebx, ebx                ; for each, its character in Unicode...
.character:
        mov     eax, ebx
        cmp     ebx, 128
        jb      .utf8
        cmp     ebx, 160
        jae     .utf8
        lea     rcx, [High]
        movzx   eax, word [rcx + rbx * 2 - 256]
        test    eax, eax
        jz      .end_mark
.utf8:                                  ; ...as UTF-8
        cmp     eax, 0x80
        jb      .one
        cmp     eax, 0x800
        jb      .two
        mov     ecx, eax
        shr     ecx, 12
        or      ecx, 0xE0
        mov     [rdi], cl
        inc     rdi
        mov     ecx, eax
        shr     ecx, 6
        and     ecx, 0x3F
        or      ecx, 0x80
        mov     [rdi], cl
        inc     rdi
        jmp     .last
.two:
        mov     ecx, eax
        shr     ecx, 6
        or      ecx, 0xC0
        mov     [rdi], cl
        inc     rdi
.last:
        and     eax, 0x3F
        or      eax, 0x80
.one:
        stosb
.end_mark:
        mov     al, 0xFF
        stosb
        inc     ebx
        cmp     ebx, 256
        jb      .character
.write:
        lea     rsi, [FileOut]
        sub     rdi, rsi                ; RDI = how many bytes
        dos     DOS_CREATE, addr FileName
        jc      .error
        mov     rbx, rax
        dos     DOS_WRITE, rbx, rsi, rdi
        jc      .close
        cmp     rax, rdi
        mov     eax, ERR_DISK_FULL
        jne     .close
        dos     DOS_CLOSE, rbx
        jc      .error
        mov     byte [Changed], 0
        lea     rax, [t_saved]
        mov     [Msg], rax
        jmp     .out
.close:
        mov     rsi, rax
        dos     DOS_CLOSE, rbx
        mov     rax, rsi
.error:
        call    say_error
.out:
        give    rbx, rsi, rdi
        ret

t_new           db      'New letters. What are they for?', 10
                db      10
                db      '1   SP Basic, 8 x 8       for SCREEN 1, 2, 7, 8 and 13', 10
                db      '2   SP Basic, 8 x 16      for SCREEN 0, 9, 10, 11 and 12', 10
                db      10
                db      '3   SP-DOS', 39, 's screen, 8 x 16        for MODE -F', 10
                db      '4   SP-DOS', 39, 's screen, 16 x 32       the same, for screens with many pixels', 10
                db      10
                db      'They start as ordinary letters. Change the ones you like.', 10
                db      10
                db      'Press 1, 2, 3 or 4. Esc goes back.', 10, 0
t_save_as       db      'Save as: ', 0
t_exists        db      'There', 39, 's a file with that name. Replace it? (Y/N)', 0
t_saved         db      'Saved.', 0

; The letters a new file starts with.
Basic8          file    '..\basic\font8.bin'
Basic16         file    '..\basic\font16.bin'
Screen16        file    '..\..\fw\font.bin'
