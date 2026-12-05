; ===========================================================================
; SP-DOS - programs\basic\files.asm
;
; OPEN and the files it opens, and the statements that work on files and
; folders: KILL, NAME, MKDIR and so on. Also memory as a PC had it: DEF SEG,
; PEEK, POKE, BLOAD and BSAVE.
;
; A file opened FOR INPUT is read into memory at once. One opened FOR OUTPUT
; or APPEND has a buffer, so that PRINT # doesn't go to the disk each time.
; RANDOM and BINARY files are always read and written directly.
; ===========================================================================

; file_number: the number on the stack -> RAX = the open file's channel.
file_number:
        call    arg_long
        dec     eax
        cmp     eax, 255
        jae     .none
        lea     rcx, [FileTab + 8]
        mov     rax, [rcx + rax * 8]
        test    rax, rax
        jz      .none
        ret
.none:
        rterr   52

; dos_error: RAX = an SP-DOS error: the BASIC one for it.
dos_error:
        lea     rdx, [DosErrors]
        mov     ecx, 57
.next:
        cmp     byte [rdx], 0
        je      .have
        cmp     [rdx], al
        je      .found
        add     rdx, 2
        jmp     .next
.found:
        movzx   ecx, byte [rdx + 1]
.have:
        mov     eax, ecx
        jmp     rt_error
DosErrors       db      2, 53, 3, 76, 4, 67, 5, 75, 7, 7, 9, 64, 10, 58, 11, 75
                db      12, 70, 13, 61, 14, 76, 15, 76, 16, 75, 17, 76, 18, 75
                db      23, 62, 24, 70, 26, 75, 28, 70, 0

; path_name: RCX = a string -> PathBuf = the pathname, as SP-DOS wants it:
; with / for \, and no spaces at its end. (The string stays.)
path_name:
        push    rsi
        push    rdi
        lea     rsi, [rcx + STR_TEXT]
        mov     ecx, [rcx + STR.Len]
        lea     rdi, [PathBuf]
.trim:
        test    ecx, ecx
        jz      .empty
        cmp     byte [rsi + rcx - 1], ' '
        jne     .length
        dec     ecx
        jmp     .trim
.length:
        cmp     ecx, 250
        ja      .empty
.next:
        lodsb
        cmp     al, '\'
        jne     .put
        mov     al, '/'
.put:
        stosb
        dec     ecx
        jnz     .next
        mov     byte [rdi], 0
        pop     rdi
        pop     rsi
        ret
.empty:
        rterr   64

; path_top: the string on the stack, as a pathname.
path_top:
        mov     rcx, [rbp - 8]
        call    path_name
        vpop    rcx
        jmp     str_release

; ---------------------------------------------------------------------------
; OPEN: a mode (I, O, A, R, B). The name, the number and the record length
; (it can be missing) are on the stack.
; ---------------------------------------------------------------------------
op_open:
        cell    r15
        call    arg_optional
        jnc     .length
        mov     eax, 128
.length:
        cmp     eax, 32767
        ja      rt_e5
        test    eax, eax
        jnz     .has_length
        mov     eax, 128
.has_length:
        mov     edi, eax                ; EDI = the record's length
        call    arg_long
        lea     esi, [eax - 1]          ; ESI = the number - 1
        cmp     esi, 255
        jae     .bad_number
        lea     rcx, [FileTab + 8]
        cmp     qword [rcx + rsi * 8], 0
        jne     .in_use
        call    path_top
        sys     DOS_ALLOC, C_SIZE + FILE_BUF
        jc      dos_error
        push    rdi
        push    rsi
        mov     rsi, rax                ; RSI = its channel
        mov     rdi, rax
        xor     eax, eax
        mov     ecx, C_SIZE / 8
        rep     stosq
        mov     [rsi + C.Data], rdi
        pop     rdx
        pop     rdi
        push    rdx
        mov     [rsi + C.RecLen], edi
        mov     [rsi + C.Mode], r15b
        cmp     r15d, 'I'
        je      .input
        cmp     r15d, 'O'
        je      .create
        sys     DOS_OPEN, addr PathBuf, OPEN_READ + OPEN_WRITE
        jnc     .opened
        cmp     eax, 2
        jne     .failed
.create:
        sys     DOS_CREATE, addr PathBuf
        jc      .failed
        ; Files can be shared: read and write it from now on.
.opened:
        mov     [rsi + C.Handle], rax
        cmp     r15d, 'A'
        jne     .have
        sys     DOS_SEEK, rax, 0, 2
        jc      .failed_close
        jmp     .have
.input:
        sys     DOS_OPEN, addr PathBuf, OPEN_READ
        jc      .failed
        mov     [rsi + C.Handle], rax
        sys     DOS_SEEK, rax, 0, 2
        jc      .failed_close
        mov     [rsi + C.Len], rax
        mov     rdi, rax
        sys     DOS_SEEK, [rsi + C.Handle], 0, 0
        lea     rcx, [rdi + 16]
        sys     DOS_ALLOC, rcx
        jc      .failed_close
        mov     [rsi + C.Data], rax
        test    rdi, rdi
        jz      .read
        sys     DOS_READ, [rsi + C.Handle], rax, rdi
        jc      .failed_data
        mov     [rsi + C.Len], rax
.read:
        mov     rax, [rsi + C.Data]
        add     rax, [rsi + C.Len]
        mov     qword [rax], 0
        sys     DOS_CLOSE, [rsi + C.Handle]
        mov     qword [rsi + C.Handle], 0
.have:
        pop     rdx
        lea     rcx, [FileTab + 8]
        mov     [rcx + rdx * 8], rsi
        next
.failed_data:
        push    rax
        sys     DOS_FREE, [rsi + C.Data]
        pop     rax
.failed_close:
        push    rax
        sys     DOS_CLOSE, [rsi + C.Handle]
        pop     rax
.failed:
        pop     rdx
        push    rax
        sys     DOS_FREE, rsi
        pop     rax
        cmp     eax, 2
        je      .not_found
        jmp     dos_error
.not_found:
        rterr   53
.bad_number:
        rterr   52
.in_use:
        rterr   55

; file_close: RSI = a channel. Carry set if something couldn't be written.
file_close:
        call    file_flush
        pushf
        cmp     byte [rsi + C.Mode], 'I'
        jne     .handle
        sys     DOS_FREE, [rsi + C.Data]
        jmp     .fields
.handle:
        sys     DOS_CLOSE, [rsi + C.Handle]
.fields:
        mov     rcx, [rsi + C.Fields]
        test    rcx, rcx
        jz      .record
        sys     DOS_FREE, rcx
.record:
        cmp     [CurChan], rsi
        jne     .free
        lea     rax, [ScreenChan]
        mov     [CurChan], rax
.free:
        sys     DOS_FREE, rsi
        popf
        ret

op_close:
        call    arg_long
        dec     eax
        cmp     eax, 255
        jae     .done
        lea     rcx, [FileTab + 8]
        lea     rcx, [rcx + rax * 8]
        mov     rsi, [rcx]
        mov     qword [rcx], 0
        test    rsi, rsi
        jz      .done
        call    file_close
        jc      .full
.done:
        next
.full:
        rterr   61
op_close_all:
        call    close_all
        jc      op_close.full
        next
close_all:
        push    rdi
        push    rsi
        push    rbx
        xor     ebx, ebx
        lea     rdi, [FileTab]
        mov     ecx, 256
.next:
        mov     rsi, [rdi]
        mov     qword [rdi], 0
        test    rsi, rsi
        jz      .step
        push    rcx
        call    file_close
        adc     ebx, 0
        pop     rcx
.step:
        add     rdi, 8
        dec     ecx
        jnz     .next
        neg     ebx                     ; (carry if there were any)
        pop     rbx
        pop     rsi
        pop     rdi
        ret

; file_write: RSI, RCX = characters for the channel in R8 (PRINT #).
file_write:
        mov     al, [r8 + C.Mode]
        cmp     al, 'O'
        je      .buffered
        cmp     al, 'A'
        je      .buffered
        cmp     al, 'B'
        je      .direct
        rterr   54
.direct:
        mov     r9, rcx
        sys     DOS_WRITE, [r8 + C.Handle], rsi, r9
        jc      dos_error
        ret
.buffered:
        mov     rdx, [r8 + C.Len]
        mov     rdi, [r8 + C.Data]
        add     rdi, rdx
.next:
        cmp     rdx, FILE_BUF
        jae     .flush
        movsb
        inc     rdx
        dec     rcx
        jnz     .next
        mov     [r8 + C.Len], rdx
        ret
.flush:
        mov     [r8 + C.Len], rdx
        push    rsi
        push    rcx
        push    r8
        mov     rsi, r8
        call    file_flush
        pop     r8
        pop     rcx
        pop     rsi
        jnc     .buffered
        rterr   61
; file_flush: RSI = a channel: write what's in its buffer.
file_flush:
        mov     al, [rsi + C.Mode]
        cmp     al, 'O'
        je      .buffered
        cmp     al, 'A'
        je      .buffered
.nothing:
        clc
        ret
.buffered:
        mov     r8, [rsi + C.Len]
        test    r8, r8
        jz      .nothing
        mov     qword [rsi + C.Len], 0
        push    r8
        sys     DOS_WRITE, [rsi + C.Handle], [rsi + C.Data], r8
        pop     r8
        jc      .out
        cmp     rax, r8
        jb      .out
        clc
.out:
        ret

; file_position: RAX = a channel -> RAX = where it is, from 0. Keeps RSI.
file_position:
        cmp     byte [rax + C.Mode], 'I'
        je      .input
        push    rsi
        mov     rsi, rax
        sys     DOS_SEEK, [rsi + C.Handle], 0, 1
        cmp     byte [rsi + C.Mode], 'R'
        je      .out
        cmp     byte [rsi + C.Mode], 'B'
        je      .out
        add     rax, [rsi + C.Len]
.out:
        pop     rsi
        ret
.input:
        mov     rax, [rax + C.Pos]
        ret
; file_size: RSI = a channel -> RAX = its length.
file_size:
        cmp     byte [rsi + C.Mode], 'I'
        je      .input
        call    file_flush
        sys     DOS_SEEK, [rsi + C.Handle], 0, 1
        push    rax
        sys     DOS_SEEK, [rsi + C.Handle], 0, 2
        pop     rdx
        push    rax
        sys     DOS_SEEK, [rsi + C.Handle], rdx, 0
        pop     rax
        ret
.input:
        mov     rax, [rsi + C.Len]
        ret

op_eof:
        call    file_number
        mov     cl, [rax + C.Mode]
        cmp     cl, 'I'
        je      .input
        cmp     cl, 'R'
        je      .direct
        cmp     cl, 'B'
        je      .direct
.yes:
        mov     rax, -1
        vpush   rax
        next
.direct:
        cmp     byte [rax + C.PastEnd], 0
        jne     .yes
.no:
        xor     eax, eax
        vpush   rax
        next
.input:
        call    at_eof
        jc      .yes
        jmp     .no
; at_eof: RAX = an INPUT file: carry set at its end (or a Ctrl-Z).
at_eof:
        mov     rcx, [rax + C.Pos]
        cmp     rcx, [rax + C.Len]
        jae     .yes
        add     rcx, [rax + C.Data]
        cmp     byte [rcx], 26
        je      .yes
        clc
        ret
.yes:
        stc
        ret
op_lof:
        call    file_number
        mov     rsi, rax
        call    file_size
        vpush   rax
        next
op_loc:
        call    file_number
        cmp     byte [rax + C.Mode], 'R'
        je      .record
        mov     rsi, rax
        call    file_position
        cmp     byte [rsi + C.Mode], 'B'
        je      .have
        add     rax, 127
        shr     rax, 7
.have:
        vpush   rax
        next
.record:
        mov     rax, [rax + C.Last]
        vpush   rax
        next
op_seek_fn:
        call    file_number
        cmp     byte [rax + C.Mode], 'R'
        je      .record
        call    file_position
        inc     rax
        vpush   rax
        next
.record:
        mov     rax, [rax + C.Last]
        inc     rax
        vpush   rax
        next
op_freefile:
        lea     rcx, [FileTab]
        mov     eax, 1
.next:
        cmp     qword [rcx + rax * 8], 0
        je      .found
        inc     eax
        cmp     eax, 256
        jb      .next
        rterr   67
.found:
        vpush   rax
        next

op_seek:
        call    arg_long
        movsxd  rdi, eax
        call    file_number
        mov     rsi, rax
        call    seek_to
        next
; seek_to: RSI = a channel, RDI = a record or a byte, from 1.
seek_to:
        dec     rdi
        js      bad_record
        cmp     byte [rsi + C.Mode], 'R'
        je      .record
        cmp     byte [rsi + C.Mode], 'I'
        je      .input
        call    file_flush
        mov     rax, rdi
        jmp     direct_seek
.record:
        mov     [rsi + C.Last], rdi
        ret
.input:
        cmp     rdi, [rsi + C.Len]
        jbe     .inside
        mov     rdi, [rsi + C.Len]
.inside:
        mov     [rsi + C.Pos], rdi
        ret
bad_record:
        rterr   63

; direct_seek: RSI = a channel, RAX = a place in its file. Past the end, the
; file is first made longer, with zeros.
direct_seek:
        push    rdi
        push    r15
        mov     rdi, rax
        call    file_size
        mov     r15, rax
        sub     r15, rdi
        jae     .inside
        neg     r15                     ; R15 = how many are missing
        cmp     byte [Extending], 0
        je      .inside                 ; (only for writing)
        sys     DOS_SEEK, [rsi + C.Handle], 0, 2
        push    rdi
        lea     rdi, [RecBuf]
        mov     ecx, 32768 / 8
        xor     eax, eax
        rep     stosq
        pop     rdi
.zeros:
        mov     r8, r15
        cmp     r8, 32768
        jbe     .part
        mov     r8d, 32768
.part:
        sub     r15, r8
        sys     DOS_WRITE, [rsi + C.Handle], addr RecBuf, r8
        jc      dos_error
        test    r15, r15
        jnz     .zeros
.inside:
        sys     DOS_SEEK, [rsi + C.Handle], rdi, 0
        pop     r15
        pop     rdi
        jc      dos_error
        ret

; --- FIELD, GET, PUT -------------------------------------------------------
; The list: how many, then for each a width and where the variable is.
op_field:
        cell    r15
        mov     rcx, r15
        shl     rcx, 4
        mov     rsi, rbp
        sub     rsi, rcx                ; RSI = the widths and variables
        mov     rbp, rsi
        push    rsi
        call    file_number
        pop     rdi
        mov     rsi, rax
        cmp     byte [rsi + C.Mode], 'R'
        jne     bad_mode
        xor     edx, edx
        mov     rcx, rdi
        mov     r8, r15
.total:
        test    r8, r8
        jz      .totaled
        add     rdx, [rcx]
        add     rcx, 16
        dec     r8
        jmp     .total
.totaled:
        mov     eax, [rsi + C.RecLen]
        cmp     rdx, rax
        ja      .too_much
        mov     rcx, [rsi + C.Fields]
        test    rcx, rcx
        jz      .new
        mov     qword [rsi + C.Fields], 0
        sys     DOS_FREE, rcx
.new:
        mov     rcx, r15
        shl     rcx, 4
        add     rcx, 16
        sys     DOS_ALLOC, rcx
        jc      dos_error
        mov     [rsi + C.Fields], rax
        mov     [rax], r15
        lea     r8, [rax + 8]
        xchg    rsi, rdi
        mov     rdi, r8
        lea     rcx, [r15 * 2]
        rep     movsq
        ; They start out as spaces.
        mov     rsi, r8
.spaces:
        test    r15, r15
        jz      .done
        mov     rcx, [rsi]
        call    str_new
        mov     rcx, [rsi]
        lea     rdi, [rax + STR_TEXT]
        mov     rdx, rax
        mov     al, ' '
        rep     stosb
        mov     rax, rdx
        mov     rdi, [rsi + 8]
        call    put_string
        add     rsi, 16
        dec     r15
        jmp     .spaces
.done:
        next
.too_much:
        rterr   50
bad_mode:
        rterr   54

; put_string: RAX = a string for the variable at RDI.
put_string:
        mov     rcx, [rdi]
        mov     [rdi], rax
        test    rcx, rcx
        jnz     str_release
        ret

; record_number: the file's number and a record (it can be missing) are on
; the stack -> RSI = the channel, RDI = the place in the file.
record_number:
        call    arg_optional
        mov     edi, 0
        jc      .missing
        movsxd  rdi, eax
        test    rdi, rdi
        jle     bad_record
.missing:
        call    file_number
        mov     rsi, rax
        cmp     byte [rsi + C.Mode], 'R'
        jne     .out
        test    rdi, rdi
        jnz     .have
        mov     rdi, [rsi + C.Last]
        inc     rdi
.have:
        mov     [rsi + C.Last], rdi
        dec     rdi
        mov     eax, [rsi + C.RecLen]
        imul    rdi, rax
.out:
        ret

; read_at: RSI = a channel, RDI = a place in its file, R15 = how many bytes
; -> RecBuf, with zeros where the file has ended.
read_at:
        push    rdi
        push    rdi
        lea     rdi, [RecBuf]
        mov     ecx, 32768 / 8
        xor     eax, eax
        rep     stosq
        pop     rax
        mov     byte [Extending], 0
        mov     byte [rsi + C.PastEnd], 1
        push    rax
        call    file_size
        pop     rcx
        cmp     rcx, rax
        jae     .out
        mov     rdx, rcx
        sys     DOS_SEEK, [rsi + C.Handle], rdx, 0
        sys     DOS_READ, [rsi + C.Handle], addr RecBuf, r15
        jc      dos_error
        cmp     rax, r15
        jb      .out
        mov     byte [rsi + C.PastEnd], 0
.out:
        pop     rdi
        ret
; write_at: the same, writing RecBuf.
write_at:
        mov     byte [Extending], 1
        mov     rax, rdi
        call    direct_seek_kept
        sys     DOS_WRITE, [rsi + C.Handle], addr RecBuf, r15
        jc      dos_error
        cmp     rax, r15
        jb      .full
        ret
.full:
        rterr   61
; direct_seek uses RecBuf for its zeros: keep what's in it.
direct_seek_kept:
        push    rax
        call    file_size
        pop     rcx
        cmp     rcx, rax
        ja      .past
        mov     rdx, rcx
        sys     DOS_SEEK, [rsi + C.Handle], rdx, 0
        jc      dos_error
        ret
.past:
        push    rsi
        push    rdi
        push    rcx
        lea     rsi, [RecBuf]
        lea     rdi, [RecKeep]
        mov     ecx, 32768 / 8
        rep     movsq
        pop     rax
        pop     rdi
        pop     rsi
        call    direct_seek
        push    rsi
        push    rdi
        lea     rsi, [RecKeep]
        lea     rdi, [RecBuf]
        mov     ecx, 32768 / 8
        rep     movsq
        pop     rdi
        pop     rsi
        ret

op_get_rec:
        call    record_number
        cmp     byte [rsi + C.Mode], 'R'
        jne     bad_mode
        mov     r15d, [rsi + C.RecLen]
        call    read_at
        mov     rdi, [rsi + C.Fields]
        test    rdi, rdi
        jz      .done
        mov     r15, [rdi]              ; R15 = how many fields
        add     rdi, 8
        lea     rsi, [RecBuf]
.next:
        test    r15, r15
        jz      .done
        mov     rcx, [rdi]
        call    str_from
        push    rdi
        mov     rdi, [rdi + 8]
        call    put_string
        pop     rdi
        add     rdi, 16
        dec     r15
        jmp     .next
.done:
        next
op_put_rec:
        call    record_number
        cmp     byte [rsi + C.Mode], 'R'
        jne     bad_mode
        push    rdi
        push    rsi
        lea     rdi, [RecBuf]
        mov     ecx, 32768 / 8
        xor     eax, eax
        rep     stosq
        mov     r8, [rsi + C.Fields]
        test    r8, r8
        jz      .write
        mov     r15, [r8]
        add     r8, 8
        lea     rdi, [RecBuf]
.next:
        test    r15, r15
        jz      .write
        mov     rdx, [r8]               ; RDX = the field's width
        mov     rsi, [r8 + 8]
        mov     rsi, [rsi]
        xor     ecx, ecx
        test    rsi, rsi
        jz      .pad
        mov     ecx, [rsi + STR.Len]
        add     rsi, STR_TEXT
        cmp     rcx, rdx
        jbe     .pad
        mov     rcx, rdx
.pad:
        sub     rdx, rcx
        rep     movsb
        mov     rcx, rdx
        mov     al, ' '
        rep     stosb
        add     r8, 16
        dec     r15
        jmp     .next
.write:
        pop     rsi
        pop     rdi
        mov     r15d, [rsi + C.RecLen]
        call    write_at
        next

; GET and PUT with a variable: its type and size. Its address is on the stack.
op_get_var:
        cell    r15                     ; R15 = the type
        cell    rax
        mov     [VarSize], eax
        vpop    rax
        mov     [VarAt], rax
        call    record_number
        cmp     byte [rsi + C.Mode], 'R'
        je      .random
        cmp     byte [rsi + C.Mode], 'B'
        jne     bad_mode
        call    binary_place
        cmp     r15d, T_STR
        jne     .binary_size
        mov     rax, [VarAt]            ; a string: as long as it is now
        mov     rax, [rax]
        xor     ecx, ecx
        test    rax, rax
        jz      .string_size
        mov     ecx, [rax + STR.Len]
.string_size:
        mov     [VarSize], ecx
.binary_size:
        push    r15
        mov     r15d, [VarSize]
        cmp     r15d, 32768
        ja      rt_e5
        call    read_at
        pop     r15
        lea     rax, [rdi + 0]
        mov     ecx, [VarSize]          ; on to what comes after it
        add     rcx, rax
        push    rcx
        call    file_size
        pop     rcx
        cmp     rcx, rax
        jbe     .after
        mov     rcx, rax
.after:
        mov     rdx, rcx
        sys     DOS_SEEK, [rsi + C.Handle], rdx, 0
        lea     rsi, [RecBuf]
        mov     ecx, [VarSize]
        jmp     .take
.random:
        push    r15
        mov     r15d, [rsi + C.RecLen]
        call    read_at
        pop     r15
        mov     edx, [rsi + C.RecLen]
        lea     rsi, [RecBuf]
        mov     ecx, [VarSize]
        cmp     r15d, T_STR
        jne     .fits
        movzx   ecx, word [rsi]         ; a string has its length in front
        add     rsi, 2
        sub     edx, 2
.fits:
        cmp     ecx, edx
        ja      .too_long
.take:
        cmp     r15d, T_STR
        je      .string
        mov     rdi, [VarAt]
        rep     movsb
        next
.string:
        call    str_from
        mov     rdi, [VarAt]
        call    put_string
        next
.too_long:
        rterr   59
op_put_var:
        cell    r15
        cell    rax
        mov     [VarSize], eax
        vpop    rax
        mov     [VarAt], rax
        call    record_number
        push    rsi
        push    rdi
        lea     rdi, [RecBuf]
        mov     ecx, 32768 / 8
        xor     eax, eax
        rep     stosq
        mov     dl, [rsi + C.Mode]
        lea     rdi, [RecBuf]
        mov     rsi, [VarAt]
        mov     ecx, [VarSize]
        cmp     r15d, T_STR
        jne     .copy
        mov     rsi, [rsi]
        xor     ecx, ecx
        test    rsi, rsi
        jz      .string
        mov     ecx, [rsi + STR.Len]
        add     rsi, STR_TEXT
.string:
        cmp     dl, 'R'
        jne     .copy
        mov     [rdi], cx
        add     rdi, 2
.copy:
        cmp     ecx, 32766
        ja      rt_e5
        rep     movsb
        lea     rax, [RecBuf]
        sub     rdi, rax
        mov     r15, rdi                ; R15 = how many
        pop     rdi
        pop     rsi
        cmp     dl, 'R'
        je      .random
        cmp     dl, 'B'
        jne     bad_mode
        call    binary_place
        test    r15, r15
        jz      .done
        call    write_at
.done:
        next
.random:
        mov     eax, [rsi + C.RecLen]
        cmp     r15, rax
        ja      op_get_var.too_long
        mov     r15, rax
        call    write_at
        next
; binary_place: RDI = a place from 1 on, or 0 for where it is now -> from 0.
binary_place:
        dec     rdi
        jns     .out
        mov     rax, rsi
        call    file_position
        mov     rdi, rax
.out:
        ret

; --- INPUT #, LINE INPUT #, INPUT$ -----------------------------------------
op_from_file:
        call    file_number
        mov     [InFile], rax
        next
; input_ready: RAX = the file, RSI = where it is; not at its end.
input_ready:
        mov     rax, [InFile]
        cmp     byte [rax + C.Mode], 'I'
        jne     bad_mode
        call    at_eof
        jc      past_end
        mov     rsi, [rax + C.Pos]
        add     rsi, [rax + C.Data]
        mov     rdi, [rax + C.Len]
        add     rdi, [rax + C.Data]     ; RDI = its end (there's a 0 there)
        ret
past_end:
        rterr   62
; input_blanks: on to the start of an item.
input_blanks:
        cmp     rsi, rdi
        jae     past_end
        mov     al, [rsi]
        cmp     al, ' '
        je      .skip
        cmp     al, 9
        je      .skip
        cmp     al, 10
        je      .skip
        cmp     al, 13
        je      .skip
        cmp     al, 26
        je      past_end
        ret
.skip:
        inc     rsi
        jmp     input_blanks
; input_end: RSI = after an item: past the comma or the end of the line.
input_end:
        mov     al, [rsi]
        cmp     al, ' '
        je      .skip
        cmp     al, 9
        je      .skip
        cmp     al, ','
        je      .one
        cmp     al, 10
        je      .one
        cmp     al, 13
        jne     .have
        inc     rsi
        cmp     byte [rsi], 10
        jne     .have
.one:
        inc     rsi
        jmp     .have
.skip:
        inc     rsi
        jmp     input_end
.have:
        cmp     rsi, rdi
        jbe     .inside
        mov     rsi, rdi
.inside:
        mov     rax, [InFile]
        sub     rsi, [rax + C.Data]
        mov     [rax + C.Pos], rsi
        ret

op_file_number:
        call    input_ready
        call    input_blanks
        mov     r15, rsi
.next:
        cmp     rsi, rdi
        jae     .end
        mov     al, [rsi]
        cmp     al, ','
        je      .end
        cmp     al, ' '
        je      .end
        cmp     al, 26
        je      .end
        cmp     al, 13
        je      .end
        cmp     al, 10
        je      .end
        cmp     al, 9
        je      .end
        inc     rsi
        jmp     .next
.end:
        mov     rcx, rsi
        sub     rcx, r15
        push    rcx
        call    input_end
        pop     rcx
        mov     rsi, r15
        call    text_value
        movq    rax, xmm0
        vpush   rax
        next
op_file_string:
        call    input_ready
        call    input_blanks
        cmp     byte [rsi], '"'
        je      .quoted
        mov     r15, rsi
.next:
        cmp     rsi, rdi
        jae     .trim
        mov     al, [rsi]
        cmp     al, ','
        je      .trim
        cmp     al, 10
        je      .trim
        cmp     al, 13
        je      .trim
        cmp     al, 26
        je      .trim
        inc     rsi
        jmp     .next
.trim:
        mov     rcx, rsi
.trim_next:
        cmp     rcx, r15
        jbe     .have
        cmp     byte [rcx - 1], ' '
        je      .trim_one
        cmp     byte [rcx - 1], 9
        jne     .have
.trim_one:
        dec     rcx
        jmp     .trim_next
.quoted:
        inc     rsi
        mov     r15, rsi
.quoted_next:
        cmp     rsi, rdi
        jae     .quoted_end
        mov     al, [rsi]
        cmp     al, '"'
        je      .quoted_end
        cmp     al, 10
        je      .quoted_end
        cmp     al, 13
        je      .quoted_end
        inc     rsi
        jmp     .quoted_next
.quoted_end:
        mov     rcx, rsi
.quoted_skip:
        cmp     rsi, rdi
        jae     .have
        mov     al, [rsi]
        cmp     al, ','
        je      .have
        cmp     al, 10
        je      .have
        cmp     al, 13
        je      .have
        inc     rsi
        jmp     .quoted_skip
.have:
        sub     rcx, r15
        push    rcx
        call    input_end
        pop     rcx
        mov     rsi, r15
        call    str_from
        vpush   rax
        next
op_file_line:
        call    input_ready
        mov     r15, rsi
.next:
        cmp     rsi, rdi
        jae     .end
        mov     al, [rsi]
        cmp     al, 10
        je      .end
        cmp     al, 13
        je      .end
        cmp     al, 26
        je      .end
        inc     rsi
        jmp     .next
.end:
        mov     rcx, rsi
        sub     rcx, r15
        push    rcx
        cmp     byte [rsi], 13
        jne     .line_feed
        inc     rsi
.line_feed:
        cmp     byte [rsi], 10
        jne     .store
        inc     rsi
.store:
        call    input_end.have
        pop     rcx
        mov     rsi, r15
        call    str_from
        vpush   rax
        next

file_chars:                             ; INPUT$(n, file)
        call    file_number
        mov     rsi, rax
        call    arg_long
        test    eax, eax
        js      rt_e5
        mov     r15d, eax
        cmp     byte [rsi + C.Mode], 'I'
        jne     .binary
        mov     rax, [rsi + C.Pos]
        lea     rcx, [rax + r15]
        cmp     rcx, [rsi + C.Len]
        ja      past_end
        mov     [rsi + C.Pos], rcx
        mov     rsi, [rsi + C.Data]
        add     rsi, rax
        mov     rcx, r15
        call    str_from
        vpush   rax
        next
.binary:
        cmp     byte [rsi + C.Mode], 'B'
        jne     bad_mode
        cmp     r15d, 32767
        ja      rt_e5
        mov     rax, rsi
        call    file_position
        mov     rdi, rax
        call    read_at
        cmp     byte [rsi + C.PastEnd], 0
        jne     past_end
        lea     rsi, [RecBuf]
        mov     rcx, r15
        call    str_from
        vpush   rax
        next

; ---------------------------------------------------------------------------
; Statements about files and folders
; ---------------------------------------------------------------------------
op_kill:
        call    path_top
        call    pattern_split
        jnc     kill_pattern
        sys     DOS_FILEINFO, addr PathBuf, addr InfoBuf
        jc      dos_error
        test    qword [InfoBuf + FI.Attr], FILE_DIRECTORY
        jnz     .none
        sys     DOS_DELETE, addr PathBuf
        jc      dos_error
        next
.none:
        rterr   53
op_chdir:
        call    path_top
        sys     DOS_SETPREFIX, PREFIX_WORK, addr PathBuf
        jc      .failed
        next
.failed:
        rterr   76
op_mkdir:
        call    path_top
        sys     DOS_MKDIR, addr PathBuf
        jc      .failed
        next
.failed:
        cmp     eax, 10
        jne     dos_error
        rterr   75
op_rmdir:
        call    path_top
        sys     DOS_FILEINFO, addr PathBuf, addr InfoBuf
        jc      .none
        test    qword [InfoBuf + FI.Attr], FILE_DIRECTORY
        jz      .none
        sys     DOS_DELETE, addr PathBuf
        jc      dos_error
        next
.none:
        rterr   76
op_name:
        ; The new name becomes a full pathname, so that it can move the file.
        call    path_top
        sys     DOS_RESOLVE, addr PathBuf, addr RecBuf, 0
        jc      dos_error
        sys     DOS_FILEINFO, addr RecBuf, addr InfoBuf
        jnc     .exists
        call    path_top
        sys     DOS_FILEINFO, addr PathBuf, addr InfoBuf
        jc      dos_error
        sys     DOS_RENAME, addr PathBuf, addr RecBuf
        jc      dos_error
        next
.exists:
        rterr   58

; SHELL: COMMAND does it. With nothing to do, it starts another COMMAND.
; FILES: the names in a folder, or those that fit a pattern in its last part.
op_files:
        mov     rcx, [rbp - 8]
        mov     byte [PathBuf], 0
        cmp     dword [rcx + STR.Len], 0
        je      .empty
        call    path_top
        jmp     .have
.empty:
        vpop    rcx
        call    str_release
.have:
        push    rbx
        push    r12
        push    rbp
        mov     rbp, rsp
        xor     r12d, r12d              ; R12 = how many
        call    pattern_split
        jnc     .folder
        cmp     byte [PathBuf], 0
        je      .folder
        sys     DOS_FILEINFO, addr PathBuf, addr InfoBuf
        jc      .dos_error
        test    qword [InfoBuf + FI.Attr], FILE_DIRECTORY
        jnz     .folder
        call    pattern_split.split     ; one file
.folder:
        call    pattern_folder
        jc      .dos_error
        mov     rbx, rax
.next:
        call    pattern_next
        jc      .close
        inc     r12d
        call    ch_zero
        test    qword [InfoBuf + FI.Attr], FILE_DIRECTORY
        jz      .gap
        lea     rsi, [.mark]
        call    ch_zero
.gap:                                   ; each starts at a multiple of 20
        mov     rax, [CurChan]
        mov     eax, [rax + C.Col]
        xor     edx, edx
        mov     ecx, 20
        div     ecx
        sub     ecx, edx
        cmp     eax, 3
        jae     .line
        call    ch_spaces
        jmp     .next
.line:
        call    ch_newline
        jmp     .next
.close:
        sys     DOS_CLOSE, rbx
        mov     rax, [CurChan]
        cmp     dword [rax + C.Col], 0
        je      .done
        call    ch_newline
.done:
        mov     eax, r12d
        mov     rsp, rbp
        pop     rbp
        pop     r12
        pop     rbx
        test    eax, eax
        jz      .none
        next
.none:
        rterr   53
.dos_error:
        mov     rsp, rbp
        pop     rbp
        pop     r12
        pop     rbx
        jmp     dos_error
.mark           db      '/', 0

; pattern_split: if the last part of PathBuf has * or ? in it, it goes to
; RecBuf, and PathBuf is the folder. Otherwise the pattern is *, and carry is
; set. (RDI = the last part: .split takes it whatever it is.)
pattern_split:
        lea     rax, [PathBuf]
        mov     rdi, rax
        xor     edx, edx
.look:
        mov     cl, [rax]
        inc     rax
        cmp     cl, '/'
        jne     .not_folder
        mov     rdi, rax
        xor     edx, edx
        jmp     .look
.not_folder:
        cmp     cl, '*'
        je      .wild
        cmp     cl, '?'
        jne     .look_next
.wild:
        mov     dl, 1
.look_next:
        test    cl, cl
        jnz     .look
        test    dl, dl
        jnz     .split
        mov     word [RecBuf], '*'
        stc
        ret
.split:
        lea     rdx, [RecBuf]
        mov     rcx, rdi
.copy:
        mov     al, [rcx]
        mov     [rdx], al
        inc     rcx
        inc     rdx
        test    al, al
        jnz     .copy
        mov     byte [rdi], 0
        lea     rax, [PathBuf + 1]
        cmp     rdi, rax
        jbe     .split_out
        mov     byte [rdi - 1], 0       ; (without its last /)
.split_out:
        clc
        ret
; pattern_folder: open PathBuf's folder -> RAX; carry set if it can't be.
pattern_folder:
        cmp     byte [PathBuf], 0
        jne     .open
        mov     word [PathBuf], '.'
.open:
        sys     DOS_OPENDIR, addr PathBuf
        ret
; pattern_next: RBX = the open folder: the next name that fits the pattern in
; RecBuf, in InfoBuf and at RSI; carry set if there are no more.
pattern_next:
        sys     DOS_READDIR, rbx, addr InfoBuf
        jc      .out
        lea     rsi, [InfoBuf + FI.Name]
        cmp     byte [rsi], '.'
        je      pattern_next
        lea     rdi, [RecBuf]
        cmp     dword [rdi], '*.*'      ; (which fits all, as in MS-DOS)
        je      .out
        call    .fits
        jc      pattern_next
        lea     rsi, [InfoBuf + FI.Name]
        clc
.out:
        ret
; .fits: does the name at RSI fit the pattern at RDI? Carry set if not.
.fits:
        mov     al, [rdi]
        cmp     al, '*'
        je      .star
        mov     ah, [rsi]
        test    al, al
        jz      .ended
        test    ah, ah
        jz      .not
        inc     rsi
        inc     rdi
        cmp     al, '?'
        je      .fits
        cmp     al, ah
        je      .fits
        or      ax, 0x2020
        cmp     al, ah
        jne     .not
        cmp     al, 'a'
        jb      .not
        cmp     al, 'z'
        jbe     .fits
.not:
        stc
        ret
.ended:
        test    ah, ah
        jnz     .not
        clc
        ret
.star:
        inc     rdi
.try:
        push    rsi
        push    rdi
        call    .fits
        pop     rdi
        pop     rsi
        jnc     .star_out
        cmp     byte [rsi], 0
        je      .not
        inc     rsi
        jmp     .try
.star_out:
        ret

; kill_pattern: every file that fits: find one, delete it, and look again.
kill_pattern:
        push    rbx
        push    r12
        push    rbp
        mov     rbp, rsp
        xor     r12d, r12d
.next:
        call    pattern_folder
        jc      .dos_error
        mov     rbx, rax
.look:
        call    pattern_next
        jc      .close
        test    qword [InfoBuf + FI.Attr], FILE_DIRECTORY
        jnz     .look
.close:
        pushf
        sys     DOS_CLOSE, rbx
        popf
        jc      .no_more
        ; PathBuf + / + the name
        lea     rdi, [PathBuf]
.end:
        inc     rdi
        cmp     byte [rdi], 0
        jne     .end
        push    rdi
        mov     al, '/'
        cmp     [rdi - 1], al
        je      .name
        stosb
.name:
        lea     rsi, [InfoBuf + FI.Name]
.copy:
        lodsb
        stosb
        test    al, al
        jnz     .copy
        inc     r12d
        sys     DOS_DELETE, addr PathBuf
        pop     rdi
        jc      .dos_error
        mov     byte [rdi], 0
        jmp     .next
.no_more:
        mov     eax, r12d
        pop     rbp
        pop     r12
        pop     rbx
        test    eax, eax
        jz      op_files.none
        next
.dos_error:
        mov     rsp, rbp
        pop     rbp
        pop     r12
        pop     rbx
        jmp     dos_error

op_shell:
        call    screen_show
        lea     rdi, [RecBuf]
        mov     rcx, [rbp - 8]
        lea     rsi, [rcx + STR_TEXT]
        mov     ecx, [rcx + STR.Len]
        test    ecx, ecx
        jz      .run
        mov     eax, '-C '
        stosd
        dec     rdi
        cmp     ecx, 250
        jbe     .copy
        mov     ecx, 250
.copy:
        rep     movsb
.run:
        mov     byte [rdi], 0
        cmp     byte [OutMode], OUT_FULL
        jne     .go
        cmp     byte [TextOnly], 0
        jne     .clear
        call    screen_black
.clear:
        sys     DOS_COLOR, 7
        sys     DOS_CLEAR
.go:
        sys     DOS_EXEC, addr t_command, addr RecBuf
        jc      .failed
        cmp     byte [OutMode], OUT_FULL
        jne     .done
        call    show_start
.done:
        vpop    rcx
        call    str_release
        next
.failed:
        cmp     byte [OutMode], OUT_FULL
        jne     dos_error
        push    rax
        call    show_start
        pop     rax
        jmp     dos_error
t_command       db      '0/COMMAND.SPX', 0

op_command:
        mov     rsi, [CommandLine]
        call    str_zero
        vpush   rax
        next
op_environ:
        mov     rcx, [rbp - 8]
        add     rcx, STR_TEXT
        sys     DOS_GETENV, rcx
        jc      .none
        mov     rsi, rax
        call    str_zero
        call    result
        next
.none:
        lea     rax, [EmptyStr]
        inc     dword [rax]
        call    result
        next

; ---------------------------------------------------------------------------
; Memory, as if this was a PC with 1 MB: DEF SEG, PEEK, POKE, BLOAD, BSAVE.
; The screen is in it where it was, and arrays that VARSEG was asked about
; get a place of their own.
; ---------------------------------------------------------------------------
op_def_seg:
        call    arg_optional
        jnc     .have
        mov     eax, 0x1234
.have:
        movzx   eax, ax
        mov     [DefSeg], eax
        next
op_peek:
        call    arg_offset
        mov     edx, [DefSeg]
        call    memory_at
        movzx   eax, byte [rax]
        vpush   rax
        next
op_poke:
        call    arg_byte
        mov     r15d, eax
        call    arg_offset
        mov     edx, [DefSeg]
        call    memory_at
        mov     [rax], r15b
        mov     byte [Dirty], 1
        next
arg_offset:
        call    arg_long
        cmp     eax, -32768
        jl      rt_e5
        cmp     eax, 65535
        jg      rt_e5
        movzx   eax, ax
        ret

; memory_at: EDX = a segment, EAX = an offset -> RAX = where that byte is.
; Keeps the others but RCX, RDX and R8-R11.
memory_at:
        shl     edx, 4
        add     eax, edx
        lea     r8, [SegTab]            ; in an array?
        mov     r9d, [SegCount]
.array:
        test    r9d, r9d
        jz      .screen
        mov     rcx, [r8]
        mov     rcx, [rcx]              ; (it may have been erased)
        test    rcx, rcx
        jz      .array_next
        mov     edx, [r8 + 8]
        shl     edx, 4
        mov     r10d, eax
        sub     r10d, edx
        jb      .array_next
        cmp     r10d, [r8 + 12]
        jae     .array_next
        mov     rax, [rcx + A.Data]
        add     rax, r10
        ret
.array_next:
        add     r8, 16
        dec     r9d
        jmp     .array
.screen:
        and     eax, 0xFFFFF
        mov     ecx, [ScrMode]
        test    ecx, ecx
        jnz     .pixels
        mov     edx, eax
        sub     edx, 0xB8000
        jb      .memory
        cmp     edx, [PageBytes]
        jae     .memory
        mov     rax, [ActMem]
        add     rax, rdx
        ret
.pixels:
        cmp     ecx, 13
        jne     .memory
        mov     edx, eax
        sub     edx, 0xA0000
        jb      .memory
        cmp     edx, 64000
        jae     .memory
        mov     rax, [ActMem]
        add     rax, rdx
        ret
.memory:
        mov     rcx, [LowMem]
        test    rcx, rcx
        jnz     .have
        push    rax
        sys     DOS_ALLOC, 1 shl 20
        jc      out_of_memory
        mov     [LowMem], rax
        push    rdi
        mov     rdi, rax
        mov     ecx, (1 shl 20) / 8
        xor     eax, eax
        rep     stosq
        pop     rdi
        pop     rax
        mov     rcx, [LowMem]
.have:
        add     rax, rcx
        ret

; VARSEG and VARPTR: an array's slot and an element's address are on the stack.
op_varseg:
        call    array_segment
        shr     eax, 4
        add     eax, edx
        vpush   rax
        next
op_varptr:
        call    array_segment
        and     eax, 15
        vpush   rax
        next
array_segment:                          ; -> EDX = its segment, EAX = the offset
        vpop    rsi
        vpop    rdi                     ; RDI = the slot
        mov     rcx, [rdi]
        mov     rax, rsi
        sub     rax, [rcx + A.Data]
        mov     r10, [rcx + A.Count]
        mov     edx, [rcx + A.Elem]
        imul    r10, rdx                ; R10 = its bytes
        lea     r8, [SegTab]
        mov     r9d, [SegCount]
.next:
        test    r9d, r9d
        jz      .new
        cmp     [r8], rdi
        je      .have
        add     r8, 16
        dec     r9d
        jmp     .next
.new:
        cmp     dword [SegCount], SEGS_MAX
        jae     rt_e5
        inc     dword [SegCount]
        mov     [r8], rdi
        mov     edx, [NextSeg]
        add     edx, 0x6000
        mov     [r8 + 8], edx
        lea     rcx, [r10 + 31]
        shr     rcx, 4
        add     [NextSeg], ecx
.have:
        mov     [r8 + 12], r10d
        mov     edx, [r8 + 8]
        ret
SEGS_MAX        = 64

; BLOAD file$ [, offset]: FD, the segment, the offset, the length, the bytes.
op_bload:
        call    arg_optional
        jnc     .offset
        mov     edi, -1
        jmp     .open
.offset:
        movzx   edi, ax
.open:
        call    path_top
        sys     DOS_OPEN, addr PathBuf, OPEN_READ
        jc      dos_error
        mov     rsi, rax
        sys     DOS_READ, rsi, addr RecBuf, 7
        cmp     eax, 7
        jne     .bad
        cmp     byte [RecBuf], 0xFD
        jne     .bad
        movzx   edx, word [RecBuf + 1]
        movzx   r15d, word [RecBuf + 5] ; R15 = how many
        mov     eax, [DefSeg]
        mov     [LoadSeg], eax
        test    edi, edi
        jns     .read
        movzx   edi, word [RecBuf + 3]
        mov     [LoadSeg], edx
.read:
        test    r15d, r15d
        jz      .close
        mov     r8d, r15d
        cmp     r8d, 4096
        jbe     .part
        mov     r8d, 4096
.part:
        sys     DOS_READ, rsi, addr RecBuf, r8
        jc      .close
        test    eax, eax
        jz      .close
        sub     r15d, eax
        push    rsi
        lea     rsi, [RecBuf]
        push    r15
        mov     r15d, eax
.byte:
        mov     eax, edi
        mov     edx, [LoadSeg]
        call    memory_at
        mov     cl, [rsi]
        mov     [rax], cl
        inc     rsi
        inc     edi
        dec     r15d
        jnz     .byte
        pop     r15
        pop     rsi
        jmp     .read
.close:
        sys     DOS_CLOSE, rsi
        mov     byte [Dirty], 1
        next
.bad:
        sys     DOS_CLOSE, rsi
        jmp     rt_e5
op_bsave:
        call    arg_long
        cmp     eax, 65535
        ja      rt_e5
        mov     r15d, eax
        call    arg_offset
        mov     edi, eax
        call    path_top
        sys     DOS_CREATE, addr PathBuf
        jc      dos_error
        mov     rsi, rax
        lea     rdx, [RecBuf]
        mov     byte [rdx], 0xFD
        mov     eax, [DefSeg]
        mov     [rdx + 1], ax
        mov     [rdx + 3], di
        mov     [rdx + 5], r15w
        push    rsi
        lea     rsi, [rdx + 7]
.byte:
        test    r15d, r15d
        jz      .write
        mov     eax, edi
        mov     edx, [DefSeg]
        call    memory_at
        mov     al, [rax]
        mov     [rsi], al
        inc     rsi
        inc     edi
        dec     r15d
        jmp     .byte
.write:
        mov     r8, rsi
        pop     rsi
        lea     rdx, [RecBuf]
        sub     r8, rdx
        sys     DOS_WRITE, rsi, rdx, r8
        pushf
        push    rax
        sys     DOS_CLOSE, rsi
        pop     rax
        popf
        jc      dos_error
        next

op_fre:
        cell    rcx
        cmp     ecx, T_STR
        jne     .size
        mov     rcx, [rbp - 8]
        call    str_release
.size:
        sys     DOS_SYSMEM
        mov     rax, rdx                ; what's free
        mov     ecx, 0x7FFFFFFF
        cmp     rax, rcx
        jbe     .have
        mov     rax, rcx
.have:
        mov     [rbp - 8], rax
        next
op_setmem:
        mov     qword [rbp - 8], 524288
        next
op_lpos:
        mov     qword [rbp - 8], 0
        next
