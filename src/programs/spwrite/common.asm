; ===========================================================================
; SP-DOS - programs\spwrite\common.asm
;
; SPWRITE: the pieces every other part uses.
;
;   keep, give      save registers at the start of a routine; put them back
;   vec_room        a block of memory that grows as things are added to it
;   to_text         a file's bytes (UTF-8 or Windows-1252) -> SP-DOS text
;   char_unicode    an SP-DOS character -> its Unicode number
;   read_whole      read a whole file into memory
;   out_...         write a file, or standard output, through a buffer
;   is_space        is a character a space, a tab...?
; ===========================================================================

; keep rbx, rsi...: save registers, and leave 32 bytes of shadow space with
; the stack on a multiple of 16, ready for calls. give undoes it, with the
; same list, and leaves the carry flag alone.
macro keep [reg]
{
common
        local n
        n = 0
forward
        push    reg
        n = n + 1
common
        sub     rsp, 32 + 8 * ((n + 1) and 1)
}
macro give [reg]
{
common
        local n
        n = 0
forward
        n = n + 1
common
        lea     rsp, [rsp + 32 + 8 * ((n + 1) and 1)]
reverse
        pop     reg
}

; ---------------------------------------------------------------------------
; Growing blocks. VEC.Ptr = the block, VEC.Used = bytes in use, VEC.Cap = its
; size. All zeros is an empty one.
;
; vec_room: RCX = a vec, RDX = bytes wanted. Makes sure there's room for them
; after what's in use. Returns RAX = where they go (VEC.Used is the caller's
; to add to). The block may move, so keep distances into it, not addresses.
; If there's no memory, it goes to [CatchRip] with the stack as it was at
; [CatchRsp]: whoever started the job says what happens then.
; ---------------------------------------------------------------------------
VEC.Ptr         = 0
VEC.Used        = 8
VEC.Cap         = 16

vec_room:
        mov     rax, [rcx + VEC.Used]
        lea     r8, [rax + rdx]
        cmp     r8, [rcx + VEC.Cap]
        ja      .grow
        add     rax, [rcx + VEC.Ptr]
        ret
.grow:
        keep    rbx, rsi
        mov     rbx, rcx
        add     r8, r8                  ; twice what's needed now
        add     r8, 4096
        mov     rsi, r8
        mov     rax, [rbx + VEC.Ptr]
        test    rax, rax
        jnz     .resize
        dos     DOS_ALLOC, rsi
        jmp     .got
.resize:
        dos     DOS_RESIZE, rax, rsi
.got:
        jc      .none
        mov     [rbx + VEC.Ptr], rax
        mov     [rbx + VEC.Cap], rsi
        add     rax, [rbx + VEC.Used]
        give    rbx, rsi
        ret
.none:
        mov     rsp, [CatchRsp]
        jmp     qword [CatchRip]

; vec_byte: RCX = a vec, DL = a byte. Add it. (Changes RAX, RCX, RDX, R8-R11.)
vec_byte:
        mov     rax, [rcx + VEC.Used]
        cmp     rax, [rcx + VEC.Cap]
        jae     .grow
        inc     qword [rcx + VEC.Used]
        add     rax, [rcx + VEC.Ptr]
        mov     [rax], dl
        ret
.grow:
        keep    rbx, rsi
        mov     rbx, rcx
        mov     esi, edx
        mov     edx, 1
        call    vec_room
        mov     [rax], sil
        inc     qword [rbx + VEC.Used]
        give    rbx, rsi
        ret

; is_space: AL = a character. Carry set if it's a space of some kind: a
; space, a tab, a line end, or a no-break space. Changes nothing else.
is_space:
        cmp     al, ' '
        je      .yes
        cmp     al, 0xA0
        je      .yes
        cmp     al, 9
        je      .yes
        cmp     al, 10
        je      .yes
        clc
        ret
.yes:
        stc
        ret

; ---------------------------------------------------------------------------
; Characters. Inside SP-DOS text is Windows-1252, one byte a character
; (chapter 28), but a manuscript file is UTF-8 and may hold characters that
; aren't in that set: arrows, Greek letters. They mustn't be lost when the
; file is saved, so each different one gets one of the 28 control codes that
; text never uses, and OddChars remembers which character it stands for.
; ---------------------------------------------------------------------------
ODD_MAX         = 28
OddCode         db      1,2,3,4,5,6,7,8,11,12,14,15,16,17,18,19,20,21,22,23
                db      24,25,26,27,28,29,30,31
; Windows-1252's characters 128-159, in Unicode. The five it doesn't use
; stand for themselves.
High1252        dw      0x20AC, 0x81,   0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021
                dw      0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D,   0x017D, 0x8F
                dw      0x90,   0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014
                dw      0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D,   0x017E, 0x0178

; char_unicode: AL = an SP-DOS character. Returns EAX = its Unicode number.
; (Changes only RAX and RDX.)
char_unicode:
        movzx   eax, al
        cmp     eax, 32
        jb      .low
        cmp     eax, 0x80
        jb      .done
        cmp     eax, 0xA0
        jae     .done
        lea     rdx, [High1252]
        movzx   eax, word [rdx + rax*2 - 0x100]
.done:
        ret
.low:
        cmp     eax, 9
        je      .done
        cmp     eax, 10
        je      .done
        lea     rdx, [OddChars]         ; (one entry for every code below 32)
        mov     eax, [rdx + rax*4]
        ret

; char_text: ECX = a Unicode number. Returns AL = the SP-DOS character for
; it, giving it a code of its own if it's an odd one. With no codes left
; it's '?', and TooOdd is set. (Changes RAX, RDX, R8, R9.)
char_text:
        cmp     ecx, 0x80
        jae     .high
        cmp     ecx, 32
        jae     .same
        cmp     ecx, 9
        je      .same
        cmp     ecx, 10
        je      .same
        jmp     .odd
.same:
        mov     eax, ecx
        ret
.high:
        cmp     ecx, 0xA0
        jb      .table                  ; (the five that 1252 doesn't use)
        cmp     ecx, 0x100
        jb      .same
.table:
        lea     rdx, [High1252]
        xor     eax, eax
.look:
        movzx   r8d, word [rdx + rax*2]
        cmp     r8d, ecx
        je      .found
        inc     eax
        cmp     eax, 32
        jb      .look
.odd:
        lea     rdx, [OddCode]
        lea     r9, [OddChars]
        xor     r8d, r8d
.code:
        cmp     r8d, [OddCount]
        jae     .new
        movzx   eax, byte [rdx + r8]
        cmp     [r9 + rax*4], ecx
        je      .done
        inc     r8d
        jmp     .code
.new:
        cmp     r8d, ODD_MAX
        jae     .full
        movzx   eax, byte [rdx + r8]
        mov     [r9 + rax*4], ecx
        inc     dword [OddCount]
.done:
        ret
.full:
        mov     byte [TooOdd], 1
        mov     al, '?'
        ret
.found:
        add     eax, 0x80
        ret

; utf8_next: RSI = some UTF-8 bytes, RBX = their end (RSI < RBX). Returns
; ECX = the character and RSI past it; carry set if it isn't proper UTF-8.
utf8_next:
        movzx   ecx, byte [rsi]
        inc     rsi
        cmp     ecx, 0x80
        jb      .ok
        mov     edx, 1                  ; EDX = how many more bytes
        mov     r8d, 0x80               ; R8 = the smallest number allowed
        cmp     ecx, 0xC2
        jb      .bad
        cmp     ecx, 0xE0
        jb      .two
        mov     edx, 2
        mov     r8d, 0x800
        cmp     ecx, 0xF0
        jb      .three
        mov     edx, 3
        mov     r8d, 0x10000
        cmp     ecx, 0xF5
        jae     .bad
        and     ecx, 7
        jmp     .more
.two:
        and     ecx, 31
        jmp     .more
.three:
        and     ecx, 15
.more:
        cmp     rsi, rbx
        jae     .bad
        movzx   eax, byte [rsi]
        inc     rsi
        mov     r9d, eax
        and     r9d, 0xC0
        cmp     r9d, 0x80
        jne     .bad
        and     eax, 63
        shl     ecx, 6
        or      ecx, eax
        dec     edx
        jnz     .more
        cmp     ecx, r8d
        jb      .bad
.ok:
        clc
        ret
.bad:
        stc
        ret

; ---------------------------------------------------------------------------
; to_text: turn a file's bytes into SP-DOS text, in place (it never gets
; longer). RCX = the bytes, RDX = how many. Returns RAX = how many characters.
; Every line ends in a line feed afterwards. A file that isn't proper UTF-8
; is taken as Windows-1252, which is what EDIT writes. Sets SawCr if lines
; ended in carriage return + line feed.
; ---------------------------------------------------------------------------
to_text:
        keep    rbx, rsi, rdi, r12, r13
        mov     rsi, rcx
        mov     rdi, rcx
        mov     r12, rcx
        lea     rbx, [rcx + rdx]
        cmp     rdx, 3                  ; the mark some editors put first
        jb      .check
        mov     eax, [rsi]
        and     eax, 0xFFFFFF
        cmp     eax, 0xBFBBEF
        jne     .check
        add     rsi, 3
.check:
        mov     r13, rsi
.all:
        cmp     rsi, rbx
        jae     .utf8
        call    utf8_next
        jnc     .all
        mov     rsi, r13                ; not UTF-8: the bytes are the text
.byte:
        cmp     rsi, rbx
        jae     .done
        lodsb
        cmp     al, 13
        je      .byte_cr
        cmp     al, ' '
        jae     .store
        movzx   ecx, al
        call    char_text
.store:
        stosb
        jmp     .byte
.byte_cr:
        call    .line_end
        jmp     .byte
.utf8:
        mov     rsi, r13
.char:
        cmp     rsi, rbx
        jae     .done
        call    utf8_next
        cmp     ecx, 13
        je      .char_cr
        call    char_text
        stosb
        jmp     .char
.char_cr:
        call    .line_end
        jmp     .char
.done:
        mov     rax, rdi
        sub     rax, r12
        give    rbx, rsi, rdi, r12, r13
        ret
; .line_end: a carriage return, with or without a line feed after it.
.line_end:
        cmp     rsi, rbx
        jae     .alone
        cmp     byte [rsi], 10
        jne     .alone
        inc     rsi
        mov     byte [SawCr], 1
.alone:
        mov     al, 10
        stosb
        ret

; ---------------------------------------------------------------------------
; read_whole: RCX = a pathname. Reads the whole file into a new block, with
; room for a 0 after it. Returns RAX = the block, RDX = the file's size.
; Carry set, with the error code in RAX, if it can't.
; ---------------------------------------------------------------------------
read_whole:
        keep    rbx, rsi, rdi, r12
        mov     rbx, rcx
        dos     DOS_FILEINFO, rbx, addr FileRec
        jc      .out
        test    dword [FileRec + FI.Attr], FILE_DIRECTORY
        jz      .file
        mov     eax, ERR_IS_FOLDER
        stc
        jmp     .out
.file:
        mov     r12, qword [FileRec + FI.Size]
        lea     rcx, [r12 + 16]
        dos     DOS_ALLOC, rcx
        jc      .out
        mov     rsi, rax
        dos     DOS_OPEN, rbx, OPEN_READ
        jc      .free
        mov     rbx, rax
        xor     edi, edi
.read:
        mov     r8, r12
        sub     r8, rdi
        jz      .end
        lea     rdx, [rsi + rdi]
        dos     DOS_READ, rbx, rdx, r8
        jc      .close
        add     rdi, rax
        test    rax, rax
        jnz     .read
.end:
        dos     DOS_CLOSE, rbx
        mov     byte [rsi + rdi], 0
        mov     rax, rsi
        mov     rdx, rdi
        clc
        jmp     .out
.close:
        mov     rdi, rax
        dos     DOS_CLOSE, rbx
        mov     rax, rdi
.free:
        mov     rdi, rax
        dos     DOS_FREE, rsi
        mov     rax, rdi
        stc
.out:
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; Writing. out_open gets ready to write to handle RCX. The first error is
; kept in OutErr and nothing is written after it, so the routines in between
; needn't check. out_flush returns carry set, with the code, if there was one.
; ---------------------------------------------------------------------------
OUT_SIZE        = 32768

out_open:
        mov     [OutHandle], rcx
        mov     qword [OutLen], 0
        mov     qword [OutErr], 0
        ret

out_flush:
        keep    rbx
        cmp     qword [OutErr], 0
        jne     .bad
        cmp     qword [OutLen], 0
        je      .ok
        dos     DOS_WRITE, [OutHandle], addr OutBuf, [OutLen]
        mov     qword [OutLen], 0
        jnc     .ok
        mov     [OutErr], rax
.bad:
        mov     rax, [OutErr]
        stc
        jmp     .out
.ok:
        clc
.out:
        give    rbx
        ret

; out_byte: AL = a byte to write. Changes only RAX and RDX.
out_byte:
        mov     rdx, [OutLen]
        cmp     rdx, OUT_SIZE
        jae     .full
.store:
        push    rcx
        lea     rcx, [OutBuf]
        mov     [rcx + rdx], al
        pop     rcx
        inc     qword [OutLen]
        ret
.full:
        push    rbp                     ; (the stack may be at either 8 or 16)
        mov     rbp, rsp
        push    rax
        push    rcx
        push    r8
        push    r9
        push    r10
        push    r11
        and     rsp, -16
        sub     rsp, 32
        call    out_flush
        mov     qword [OutLen], 0
        mov     rax, [rbp - 8]
        mov     rcx, [rbp - 16]
        mov     r8, [rbp - 24]
        mov     r9, [rbp - 32]
        mov     r10, [rbp - 40]
        mov     r11, [rbp - 48]
        mov     rsp, rbp
        pop     rbp
        xor     edx, edx
        jmp     .store

; out_z: RCX = a string to write as it is. Changes only RAX, RCX and RDX.
out_z:
        mov     al, [rcx]
        test    al, al
        jz      .done
        inc     rcx
        call    out_byte
        jmp     out_z
.done:
        ret

; out_char: AL = an SP-DOS character. Writes it as UTF-8. Changes only RAX
; and RDX.
out_char:
        call    char_unicode
        cmp     eax, 0x80
        jb      out_byte
        push    rcx
        mov     ecx, eax
        cmp     ecx, 0x800
        jae     .three
        shr     eax, 6
        or      al, 0xC0
        call    out_byte
        jmp     .last
.three:
        cmp     ecx, 0x10000
        jae     .four
        shr     eax, 12
        or      al, 0xE0
        call    out_byte
        jmp     .middle
.four:
        shr     eax, 18
        or      al, 0xF0
        call    out_byte
        mov     eax, ecx
        shr     eax, 12
        and     al, 63
        or      al, 0x80
        call    out_byte
.middle:
        mov     eax, ecx
        shr     eax, 6
        and     al, 63
        or      al, 0x80
        call    out_byte
.last:
        mov     eax, ecx
        and     al, 63
        or      al, 0x80
        call    out_byte
        pop     rcx
        ret

; out_num: RCX = a number to write in decimal. out_hex: in hex, small letters.
out_num:
        keep    rbx
        lea     rdx, [NumBuf]
        xor     r8d, r8d
        call    num_to_dec
        lea     rcx, [NumBuf]
        call    out_z
        give    rbx
        ret
out_hex:
        mov     r9, rcx
        mov     ecx, 60                 ; the top digit first; skip zeros
.skip:
        mov     rax, r9
        shr     rax, cl
        and     eax, 15
        jnz     .digit
        sub     ecx, 4
        jnz     .skip
.digit:
        mov     rax, r9
        shr     rax, cl
        and     al, 15
        add     al, '0'
        cmp     al, '9'
        jbe     .write
        add     al, 'a' - '0' - 10
.write:
        call    out_byte
        sub     ecx, 4
        jns     .digit
        ret

; same_text: RCX, RDX = two strings. Zero flag set if they're exactly the
; same, capitals and all. Changes RAX, RCX and RDX.
same_text:
        cmp     rcx, rdx
        je      .done
.next:
        mov     al, [rcx]
        cmp     al, [rdx]
        jne     .done
        inc     rcx
        inc     rdx
        test    al, al
        jnz     .next
.done:
        ret

; folder_of: RCX = a buffer, RDX = a pathname. Copies the pathname up to and
; including its last /. Returns RAX = the end of it (a 0 is there).
folder_of:
        mov     rax, rcx
.next:
        mov     r8b, [rdx]
        mov     [rcx], r8b
        test    r8b, r8b
        jz      .done
        inc     rdx
        inc     rcx
        cmp     r8b, '/'
        jne     .next
        mov     rax, rcx
        jmp     .next
.done:
        mov     byte [rax], 0
        ret

; path_add: RCX = the end of a pathname in PathBuf, RDX = a string to add.
; Returns RAX = the new end. Stops when PathBuf is full.
path_add:
        lea     r9, [PathBuf + PATH_MAX]
.next:
        mov     al, [rdx]
        cmp     rcx, r9
        jb      .store
        xor     eax, eax
.store:
        mov     [rcx], al
        test    al, al
        jz      .done
        inc     rcx
        inc     rdx
        jmp     .next
.done:
        mov     rax, rcx
        ret
