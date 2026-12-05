; ===========================================================================
; SP-DOS - programs\spp\files.asm
;
; File names, and the statements about files: SCRATCH, RENAME, PROTECT, SET,
; EXTRACT and WRITE, and IF EXISTS.
;
; On a Wang VS a file is in a library, and the library is on a volume, and a
; procedure names them apart: LETTERS IN WORK ON DISK1. Here the library is a
; folder, so that's /DISK1/WORK/LETTERS, and a whole pathname does as well.
; ===========================================================================

PATH_SIZE       = 1024 + 2 * PATH_MAX   ; (longer than any pathname in use)
KIND_SPX        = 0
KIND_BAT        = 1
KIND_SPP        = 2

; ---------------------------------------------------------------------------
; name_operand: a name, into the buffer RCX: a string, a &variable or what
; they make together, or just written there, as in SCRATCH OLD.TXT. Blanks
; at its end don't count.
; ---------------------------------------------------------------------------
name_operand:
        keep    rbx, rsi, rdi
        mov     rdi, rcx
        mov     rax, [r15 + F.Type]
        cmp     rax, T_STR
        je      .expression
        cmp     rax, T_VAR
        je      .expression
        cmp     rax, T_END
        je      .missing
        mov     ecx, '('
        call    is_op
        jnc     .expression

        mov     rsi, [r15 + F.Start]    ; as it stands, up to a blank, a comma
        xor     ebx, ebx                ; or a remark
.next:
        mov     al, [rsi]
        cmp     al, ' '
        jbe     .end
        cmp     al, ','
        je      .end
        cmp     al, '='
        je      .end
        cmp     al, '['
        je      .end
        cmp     ebx, PATH_MAX
        jae     .long
        mov     [rdi + rbx], al
        inc     rbx
        inc     rsi
        jmp     .next
.end:
        mov     byte [rdi + rbx], 0
        mov     [r15 + F.Pos], rsi
        test    ebx, ebx
        jz      .missing
        call    advance
        jmp     .out
.missing:
        lea     rcx, [e_name]
        jmp     fail
.long:
        lea     rcx, [e_pathname]
        jmp     fail
.expression:
        lea     rcx, [Val1]
        call    expr
        lea     rcx, [Val1]
        call    to_text
        lea     rcx, [Val1]
        call    value_trim
        mov     rax, [Val1 + V.Len]
        cmp     rax, PATH_MAX
        ja      .long
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .copy
        test    rax, rax
        jz      .empty
.copy:
        mov     rcx, rdi
        lea     rdx, [Val1 + V.Text]
        call    str_copy
.out:
        give    rbx, rsi, rdi
        ret
.empty:
        lea     rcx, [e_empty]
        jmp     fail

; in_on: [IN folder] [ON volume], into OpLib and OpVol.
in_on:
        sub     rsp, 40
        lea     rcx, [w_in]
        call    take_word
        jc      .on
        lea     rcx, [OpLib]
        call    name_operand
.on:
        lea     rcx, [w_on]
        call    take_word
        jc      .out
        lea     rcx, [OpVol]
        call    name_operand
.out:
        add     rsp, 40
        ret

; file_operand: a file's name with its IN and ON. The pathname goes into the
; buffer RCX, from SET INLIB and SET INVOL where nothing is said.
file_operand:
        keep    rbx
        mov     rbx, rcx
        mov     byte [OpLib], 0
        mov     byte [OpVol], 0
        lea     rcx, [OpName]
        call    name_operand
        call    in_on
        mov     rcx, rbx
        lea     rdx, [InLib]
        lea     r8, [InVol]
        call    build_path
        give    rbx
        ret

; ---------------------------------------------------------------------------
; build_path: RCX = a buffer: the pathname of OpName in OpLib on OpVol. RDX
; and R8 = the folder and volume to use where those are empty. A name with a
; / in it is a pathname already.
; ---------------------------------------------------------------------------
build_path:
        keep    rbx, rsi, rdi
        mov     rdi, rcx
        mov     rbx, rdx
        mov     rsi, r8
        cmp     byte [OpLib], 0
        jne     .asked
        cmp     byte [OpVol], 0
        jne     .asked
        lea     rcx, [OpName]
        call    has_slash
        jc      .name
        jmp     .volume
.asked:
        lea     rbx, [OpLib]            ; IN or ON said: only those count,
        cmp     byte [OpVol], 0         ; except for the usual volume
        je      .volume
        lea     rsi, [OpVol]
.volume:
        cmp     byte [rsi], 0
        je      .folder
        cmp     byte [rbx], '/'         ; (the folder says where it is itself)
        jne     .put_volume
        cmp     byte [OpVol], 0
        je      .folder
.put_volume:
        cmp     byte [rsi], '/'
        jne     .slash
        inc     rsi
.slash:
        mov     byte [rdi], '/'
        inc     rdi
        mov     rdx, rsi
        call    .add
        cmp     byte [rbx], '/'
        jne     .folder
        inc     rbx
.folder:
        cmp     byte [rbx], 0
        je      .name
        mov     rdx, rbx
        call    .add
.name:
        lea     rdx, [OpName]
        mov     rcx, rdi
        call    str_copy
        give    rbx, rsi, rdi
        ret
; .add: the string RDX, and a /.
.add:
        sub     rsp, 8
        mov     rcx, rdi
        call    str_copy
        add     rdi, rax
        cmp     byte [rdi - 1], '/'
        je      .added
        mov     word [rdi], '/'
        inc     rdi
.added:
        add     rsp, 8
        ret

; has_slash: carry set if the string RCX has a / in it.
has_slash:
        mov     al, [rcx]
        inc     rcx
        test    al, al
        jz      .no
        cmp     al, '/'
        jne     has_slash
        stc
        ret
.no:
        clc
        ret

; ---------------------------------------------------------------------------
; find_program: RCX = a name (if it's OpName, OpLib and OpVol go with it), RDX
; = the kinds that will do, one bit each. Returns RunPath = its pathname and
; EAX = its kind; carry set if it isn't there.
;
; A pathname, or a name with IN or ON, is only looked for where it says. Any
; other is looked for where SET RUNLIB and RUNVOL say, in the working prefix,
; in the folder of the procedure that's running, and in the folders of PATH.
; ---------------------------------------------------------------------------
find_program:
        keep    rsi, rdi
        mov     [Kinds], rdx
        mov     rsi, rcx
        lea     rax, [OpName]
        cmp     rsi, rax
        je      .named
        mov     rcx, rax
        mov     rdx, rsi
        call    str_copy
        mov     byte [OpLib], 0
        mov     byte [OpVol], 0
.named:
        lea     rcx, [OpName]
        call    has_slash
        jc      .only_here
        cmp     byte [OpLib], 0
        jne     .only_here
        cmp     byte [OpVol], 0
        jne     .only_here
        mov     al, [RunLib]
        or      al, [RunVol]
        jz      .prefix
        lea     rcx, [RunPath]          ; SET RUNLIB, RUNVOL
        lea     rdx, [RunLib]
        lea     r8, [RunVol]
        call    build_path
        call    try_kinds
        jnc     .out
.prefix:
        lea     rcx, [RunPath]          ; the working prefix
        lea     rdx, [OpName]
        call    str_copy
        call    try_kinds
        jnc     .out
        test    r15, r15                ; the running procedure's folder
        jz      .path
        lea     rcx, [RunPath]
        lea     rdx, [r15 + F.Path]
        call    str_copy
        lea     rcx, [RunPath]
.last_slash:
        test    rax, rax
        jz      .path
        dec     rax
        cmp     byte [rcx + rax], '/'
        jne     .last_slash
        lea     rcx, [rcx + rax + 1]
        lea     rdx, [OpName]
        call    str_copy
        call    try_kinds
        jnc     .out
.path:
        dos     DOS_GETENV, addr n_path
        jc      .out
        mov     rsi, rax
.folder:
        lea     rdi, [RunPath]
.copy:
        mov     al, [rsi]
        test    al, al
        jz      .copied
        inc     rsi
        cmp     al, ';'
        je      .copied
        stosb
        jmp     .copy
.copied:
        lea     rax, [RunPath]
        cmp     rdi, rax
        je      .next_folder
        cmp     byte [rdi - 1], '/'
        je      .add_name
        mov     al, '/'
        stosb
.add_name:
        mov     rcx, rdi
        lea     rdx, [OpName]
        call    str_copy
        call    try_kinds
        jnc     .out
.next_folder:
        cmp     byte [rsi], 0
        jne     .folder
        stc
        jmp     .out
.only_here:
        lea     rcx, [RunPath]
        lea     rdx, [t_nothing]
        lea     r8, [t_nothing]
        call    build_path
        call    try_kinds
.out:
        give    rsi, rdi
        ret

; try_kinds: is there a file RunPath, as it is (if it has one of the endings)
; or with .SPX, .BAT or .SPP added? Returns EAX = its kind, or carry set.
try_kinds:
        keep    rbx, rsi, rdi
        lea     rcx, [RunPath]
        call    str_len
        lea     rsi, [RunPath]
        add     rsi, rax                ; RSI = the end of the name
        xor     ebx, ebx
.ending:                                ; does it have one already?
        lea     rdi, [t_kinds]
        lea     rdi, [rdi + rbx*8]
        lea     rcx, [RunPath + 4]
        cmp     rsi, rcx
        jbe     .next_ending
        lea     rcx, [rsi - 4]
        mov     rdx, rdi
        call    str_compare
        test    eax, eax
        jz      .as_is
.next_ending:
        inc     ebx
        cmp     ebx, 3
        jb      .ending
        xor     ebx, ebx
.kind:
        mov     rax, [Kinds]
        bt      eax, ebx
        jnc     .next
        lea     rdx, [t_kinds]
        lea     rdx, [rdx + rbx*8]
        mov     rcx, rsi
        call    str_copy
        lea     rcx, [RunPath]
        call    file_there
        jnc     .found
.next:
        inc     ebx
        cmp     ebx, 3
        jb      .kind
        mov     byte [rsi], 0
        stc
        jmp     .out
.as_is:
        mov     rax, [Kinds]
        bt      eax, ebx
        cmc
        jc      .out
        lea     rcx, [RunPath]
        call    file_there
        jc      .out
.found:
        dos     DOS_RESOLVE, addr RunPath, addr PathB, 0
        jc      .out
        lea     rcx, [RunPath]
        lea     rdx, [PathB]
        call    str_copy
        mov     eax, ebx
        clc
.out:
        give    rbx, rsi, rdi
        ret

; file_there: carry clear if RCX names a file. folder_there: a folder.
file_there:
        sub     rsp, 40
        dos     DOS_FILEINFO, rcx, addr Info
        jc      .out
        test    qword [Info + FI.Attr], FILE_DIRECTORY
        jz      .out                    ; (TEST clears the carry flag)
        stc
.out:
        lea     rsp, [rsp + 40]
        ret
folder_there:
        sub     rsp, 40
        dos     DOS_FILEINFO, rcx, addr Info
        jc      .out
        test    qword [Info + FI.Attr], FILE_DIRECTORY
        jnz     .out
        stc
.out:
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; outcome: RAX = an SP-DOS error, or 0 if all went well, for the file PathA.
; With a label it's the label's code; without one, an error ends everything.
; dos_fail: ECX = the error; the same, whatever there is.
; ---------------------------------------------------------------------------
outcome:
        mov     rcx, [r15 + F.Label]
        test    rcx, rcx
        jz      .unlabeled
        mov     [rcx + L.Code], rax
        ret
.unlabeled:
        mov     rcx, rax
        test    rax, rax
        jnz     dos_fail
        ret

dos_fail:
        and     rsp, -16
        sub     rsp, 32
        dos     DOS_ERRMSG, rcx
        mov     rdx, rax
        lea     rcx, [FailText]
        call    str_copy
        lea     rcx, [FailText]
        add     rcx, rax
        mov     word [rcx], ': '
        add     rcx, 2
        lea     rdx, [PathA]
        call    str_copy
        lea     rcx, [e_dos]
        jmp     fail

; ---------------------------------------------------------------------------
; SCRATCH [FILE | FOLDER] name [IN folder] [ON volume]
; ---------------------------------------------------------------------------
st_scratch:
        keep    rbx
        call    file_or_folder
        lea     rcx, [PathA]
        call    file_operand
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        dos     DOS_DELETE, addr PathA
        call    code_of
        call    outcome
.out:
        give    rbx
        ret

; file_or_folder: go past the word FILE, FOLDER or LIBRARY, if it's there and
; a name comes after it. Returns EAX = 1 for a folder.
file_or_folder:
        sub     rsp, 40
        lea     rcx, [w_folder]
        call    take_word
        mov     eax, 1
        jnc     .out
        lea     rcx, [w_library]
        call    take_word
        mov     eax, 1
        jnc     .out
        lea     rcx, [w_file]
        call    take_word
        mov     eax, 0
.out:
        add     rsp, 40
        ret

; code_of: after an SP-DOS call: RAX = 0 if it went well, its error if not.
code_of:
        jc      .out
        xor     eax, eax
.out:
        ret

; ---------------------------------------------------------------------------
; RENAME [FILE | FOLDER] name [IN] [ON] TO newname [IN folder]
; With IN, it moves to another folder of the same volume.
; ---------------------------------------------------------------------------
st_rename:
        keep    rbx
        call    file_or_folder
        lea     rcx, [PathA]
        call    file_operand
        lea     rcx, [NewVol]
        lea     rdx, [OpVol]
        call    str_copy
        lea     rcx, [w_to]
        call    need_word
        mov     byte [OpLib], 0
        mov     byte [OpVol], 0
        lea     rcx, [OpName]
        call    name_operand
        lea     rcx, [w_in]
        call    take_word
        jc      .here
        lea     rcx, [OpLib]
        call    name_operand
        lea     rcx, [OpVol]
        lea     rdx, [NewVol]
        call    str_copy
        lea     rcx, [PathB]
        lea     rdx, [InLib]
        lea     r8, [InVol]
        call    build_path
        jmp     .ready
.here:
        lea     rcx, [PathB]
        lea     rdx, [OpName]
        call    str_copy
.ready:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        dos     DOS_RENAME, addr PathA, addr PathB
        call    code_of
        call    outcome
.out:
        give    rbx
        ret

; ---------------------------------------------------------------------------
; PROTECT name [IN] [ON] TO LOCKED | UNLOCKED
; ---------------------------------------------------------------------------
st_protect:
        keep    rbx
        call    file_or_folder
        lea     rcx, [PathA]
        call    file_operand
        lea     rcx, [w_to]
        call    need_word
        xor     ebx, ebx
        lea     rcx, [w_unlocked]
        call    take_word
        jnc     .ready
        mov     ebx, 1
        lea     rcx, [w_locked]
        call    need_word
.ready:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        test    ebx, ebx
        jz      .unlock
        dos     DOS_SETATTR, addr PathA, FILE_READ_ONLY, 0
        jmp     .done
.unlock:
        dos     DOS_SETATTR, addr PathA, 0, FILE_READ_ONLY
.done:
        call    code_of
        call    outcome
.out:
        give    rbx
        ret

; ---------------------------------------------------------------------------
; [IF] EXISTS FILE name [IN] [ON] | FOLDER name [IN] [ON] | VOLUME name
; Returns EAX = 1 if it does.
; ---------------------------------------------------------------------------
exists:
        keep    rbx, rsi
        lea     rcx, [w_volume]
        call    take_word
        jnc     .volume
        call    file_or_folder
        mov     ebx, eax
        lea     rcx, [PathA]
        call    file_operand
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .no
        lea     rcx, [PathA]
        test    ebx, ebx
        jnz     .folder
        call    file_there
        jmp     .answer
.folder:
        call    folder_there
.answer:
        jc      .no
.yes:
        mov     eax, 1
        jmp     .out
.no:
        xor     eax, eax
.out:
        give    rbx, rsi
        ret
.volume:
        lea     rcx, [OpVol]
        call    name_operand
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .no
        lea     rsi, [OpVol]
        cmp     byte [rsi], '/'
        jne     .look
        inc     rsi
.look:
        dos     DOS_RESCAN
        xor     ebx, ebx
.next:
        dos     DOS_VOLUME, rbx
        jc      .no
        mov     rcx, rax
        mov     rdx, rsi
        call    str_compare
        test    eax, eax
        jz      .yes
        inc     ebx
        jmp     .next

; ---------------------------------------------------------------------------
; SET INLIB = f, INVOL = v, RUNLIB = f, RUNVOL = v: what's meant where IN and
; ON aren't written (INLIB and INVOL for files, the others for RUN).
; SET PREFIX = folder: the working prefix.
; SET VARIABLE name = text: one of SP-DOS's variables.
; ---------------------------------------------------------------------------
st_set:
        keep    rbx, rsi
.next:
        lea     rcx, [w_prefix]
        call    take_word
        jnc     .prefix
        lea     rcx, [w_variable]
        call    take_word
        jnc     .variable
        call    default_word
        jc      .what
        mov     rbx, rax
        mov     ecx, '='
        call    need_op
        mov     rax, [r15 + F.Type]     ; text, a variable, or a name just
        cmp     rax, T_STR              ; written there
        je      .text
        cmp     rax, T_VAR
        je      .text
        cmp     rax, T_END
        je      .text
        mov     ecx, '('
        call    is_op
        jnc     .text
        lea     rcx, [PathA]
        call    name_operand
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .more
        mov     rcx, rbx
        lea     rdx, [PathA]
        call    str_copy
        jmp     .more
.text:
        lea     rcx, [Val1]             ; (it may be empty: none any more)
        call    expr
        lea     rcx, [Val1]
        call    to_text
        lea     rcx, [Val1]
        call    value_trim
        cmp     qword [Val1 + V.Len], PATH_MAX
        lea     rcx, [e_pathname]
        ja      fail
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .more
        mov     rcx, rbx
        lea     rdx, [Val1 + V.Text]
        call    str_copy
        jmp     .more
.what:
        call    at_token
        lea     rcx, [e_set]
        jmp     fail
.prefix:
        mov     ecx, '='
        call    need_op
        lea     rcx, [PathA]
        call    name_operand
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .more
        dos     DOS_SETPREFIX, PREFIX_WORK, addr PathA
        call    code_of
        call    outcome
        jmp     .more
.variable:
        lea     rcx, [OpName]
        call    name_operand
        mov     ecx, '='
        call    need_op
        lea     rcx, [Val1]
        call    expr
        lea     rcx, [Val1]
        call    to_text
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .more
        lea     rcx, [PathA]
        lea     rdx, [OpName]
        call    str_copy
        dos     DOS_SETENV, addr OpName, addr Val1 + V.Text
        call    code_of
        call    outcome
.more:
        mov     ecx, ','
        call    take_op
        jnc     .next
        give    rbx, rsi
        ret

; default_word: are we at INLIB, INVOL, RUNLIB or RUNVOL? Go past it: RAX =
; where its value is. Carry set if not.
default_word:
        keep    rbx
        lea     rcx, [w_inlib]
        call    take_word
        lea     rax, [InLib]
        jnc     .out
        lea     rcx, [w_invol]
        call    take_word
        lea     rax, [InVol]
        jnc     .out
        lea     rcx, [w_runlib]
        call    take_word
        lea     rax, [RunLib]
        jnc     .out
        lea     rcx, [w_runvol]
        call    take_word
        lea     rax, [RunVol]
.out:
        give    rbx
        ret

; ---------------------------------------------------------------------------
; EXTRACT &A = something to know [, &B = ...]
; ---------------------------------------------------------------------------
st_extract:
        keep    rbx, rsi, rdi
.next:
        call    var_here
        mov     rbx, rax
        mov     ecx, '='
        call    need_op
        mov     qword [Val2 + V.Type], V_STR
        mov     qword [Val2 + V.Len], 0
        mov     byte [Val2 + V.Text], 0
        lea     rcx, [w_variable]
        call    take_word
        jnc     .variable
        lea     rcx, [w_records]
        call    take_word
        jnc     .records
        lea     rcx, [w_bytes]
        call    take_word
        jnc     .bytes
        lea     rcx, [w_record]
        call    take_word
        jnc     .record
        call    default_word
        jnc     .string
        lea     rsi, [t_facts]          ; the others are a word each
.fact:
        movsxd  rdi, dword [rsi]
        test    rdi, rdi
        jz      .what
        lea     rcx, [rsi + 4]
        call    take_word
        jnc     .fact_found
        add     rsi, 16
        jmp     .fact
.fact_found:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .more
        lea     rax, [t_facts]
        add     rax, rdi
        call    rax
        jmp     .store
.what:
        call    at_token
        lea     rcx, [e_extract]
        jmp     fail

.variable:
        lea     rcx, [OpName]
        call    name_operand
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .more
        dos     DOS_GETENV, addr OpName
        jc      .store                  ; (not set: blank)
.string:
        mov     rdx, rax
        call    give_string
        jmp     .store

.records:                               ; RECORDS USED BY file: its lines
        call    used_by
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .more
        call    open_lines
        mov     rax, -1
        jc      .number
        xor     esi, esi
.count:
        call    next_line
        jc      .counted
        inc     rsi
        jmp     .count
.counted:
        dos     DOS_CLOSE, [Reader + RD.Handle]
        mov     rax, rsi
        jmp     .number
.bytes:                                 ; BYTES USED BY file
        call    used_by
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .more
        lea     rcx, [PathA]
        call    file_there
        mov     rax, -1
        jc      .number
        mov     rax, [Info + FI.Size]
.number:
        call    give_number
        jmp     .store

.record:                                ; RECORD n OF file: a line of it
        lea     rcx, [Val1]
        call    expr
        lea     rcx, [Val1]
        call    to_num
        mov     rsi, [Val1 + V.Num]
        lea     rcx, [w_of]
        call    need_word
        lea     rcx, [PathA]
        call    file_operand
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .more
        call    open_lines
        jc      .cannot
.read:
        call    next_line
        jc      .past_end
        dec     rsi
        jg      .read
        dos     DOS_CLOSE, [Reader + RD.Handle]
        lea     rcx, [Val2 + V.Text]
        call    str_len
        mov     [Val2 + V.Len], rax
        jmp     .store
.past_end:
        dos     DOS_CLOSE, [Reader + RD.Handle]
        mov     byte [Val2 + V.Text], 0
        jmp     .store
.cannot:
        mov     rcx, rax
        jmp     dos_fail

.store:
        mov     rcx, rbx
        lea     rdx, [Val2]
        call    var_store
.more:
        mov     ecx, ','
        call    take_op
        jnc     .next
        give    rbx, rsi, rdi
        ret

; used_by: USED BY file, into PathA.
used_by:
        sub     rsp, 40
        lea     rcx, [w_used]
        call    need_word
        lea     rcx, [w_by]
        call    need_word
        lea     rcx, [PathA]
        call    file_operand
        add     rsp, 40
        ret

; open_lines: open PathA, to read its lines. next_line: one, into Val2.
open_lines:
        sub     rsp, 40
        lea     rcx, [PathA]            ; (a folder would open, too)
        call    file_there
        jc      .out
        dos     DOS_OPEN, addr PathA, OPEN_READ
        jc      .out
        lea     rcx, [Reader]
        mov     rdx, rax
        call    rd_init
        clc
.out:
        lea     rsp, [rsp + 40]
        ret
next_line:
        sub     rsp, 40
        lea     rcx, [Reader]
        lea     rdx, [Val2 + V.Text]
        mov     r8d, V_MAX
        call    rd_line
        lea     rsp, [rsp + 40]
        ret

; give_string: Val2 = the string RDX. give_number: the number RAX.
give_string:
        sub     rsp, 40
        mov     r8d, V_MAX
        lea     rcx, [Val2 + V.Text]
        xor     eax, eax
.next:
        mov     r9b, [rdx + rax]
        mov     [rcx + rax], r9b
        test    r9b, r9b
        jz      .out
        inc     rax
        cmp     rax, r8
        jb      .next
        mov     byte [rcx + rax], 0
.out:
        mov     [Val2 + V.Len], rax
        mov     qword [Val2 + V.Type], V_STR
        add     rsp, 40
        ret
give_number:
        mov     [Val2 + V.Num], rax
        mov     qword [Val2 + V.Type], V_INT
        ret

; The facts of one word.
macro fact word, routine
{
        local start
start:
        dd      routine - t_facts
        db      word
        db      16 - ($ - start) dup 0
}
align 4
t_facts:
fact    'DATE', fact_date
fact    'TIME', fact_time
fact    'WEEKDAY', fact_weekday
fact    'PREFIX', fact_prefix
fact    'BOOTVOL', fact_bootvol
fact    'PROCEDURE', fact_procedure
fact    'VERSION', fact_version
fact    'COLUMNS', fact_columns
fact    'ROWS', fact_rows
fact    'MEMORY', fact_memory
        dd      0

fact_weekday:                           ; "Friday 2026-11-27": up to the blank
        sub     rsp, 40
        call    .text
.next:
        mov     al, [rdx]
        test    al, al
        jz      .out
        inc     rdx
        cmp     al, ' '
        jne     .next
        mov     byte [rdx - 1], 0
.out:
        lea     rdx, [NumBuf]
        call    give_string
        add     rsp, 40
        ret
.text:
        sub     rsp, 40
        dos     DOS_GETDATE
        dos     DOS_DATESTR, rax, addr NumBuf
        lea     rdx, [NumBuf]
        add     rsp, 40
        ret
fact_date:                              ; from the blank on
        sub     rsp, 40
        call    fact_weekday.text
.next:
        mov     al, [rdx]
        test    al, al
        jz      .out
        inc     rdx
        cmp     al, ' '
        jne     .next
.out:
        call    give_string
        add     rsp, 40
        ret
fact_time:
        sub     rsp, 40
        dos     DOS_GETDATE
        mov     rcx, rdx
        dos     DOS_TIMESTR, rcx, addr NumBuf
        lea     rdx, [NumBuf]
        call    give_string
        add     rsp, 40
        ret
fact_prefix:
        sub     rsp, 40
        dos     DOS_GETPREFIX, PREFIX_WORK, addr PathB
        lea     rdx, [PathB]
        call    give_string
        add     rsp, 40
        ret
fact_bootvol:
        sub     rsp, 40
        dos     DOS_GETPREFIX, PREFIX_STAR, addr PathB
        lea     rdx, [PathB]
        call    give_string
        add     rsp, 40
        ret
fact_procedure:
        lea     rdx, [r15 + F.Path]
        jmp     give_string
fact_version:                           ; 0.30
        keep    rbx
        dos     DOS_VERSION
        movzx   ebx, al
        movzx   ecx, ah
        lea     rdx, [NumBuf]
        xor     r8d, r8d
        call    num_to_dec
        lea     rdx, [NumBuf]
        add     rdx, rax
        mov     byte [rdx], '.'
        inc     rdx
        mov     ecx, ebx
        xor     r8d, r8d
        call    num_to_dec
        lea     rdx, [NumBuf]
        call    give_string
        give    rbx
        ret
fact_columns:
        sub     rsp, 40
        dos     DOS_SCREEN
        call    give_number
        add     rsp, 40
        ret
fact_rows:
        sub     rsp, 40
        dos     DOS_SCREEN
        mov     rax, rdx
        call    give_number
        add     rsp, 40
        ret
fact_memory:
        sub     rsp, 40
        dos     DOS_MEMINFO, addr MemInfo
        dos     DOS_SYSMEM
        mov     rax, rdx                ; what the firmware has free...
        add     rax, [MemInfo + 16]     ; ...and what SP-DOS has
        call    give_number
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; WRITE text [TO file]: a line on the screen, or at the end of a file (which
; is made if it isn't there).
; ---------------------------------------------------------------------------
st_write:
        keep    rbx, rsi
        lea     rcx, [Val2]
        call    expr
        lea     rcx, [Val2]
        call    to_text
        xor     ebx, ebx
        lea     rcx, [w_to]
        call    take_word
        jc      .ready
        mov     ebx, 1
        lea     rcx, [PathA]
        call    file_operand
.ready:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        mov     rax, [Val2 + V.Len]
        lea     rcx, [Val2 + V.Text]
        mov     word [rcx + rax], 10
        inc     rax
        mov     rsi, rax
        test    ebx, ebx
        jnz     .file
        dos     DOS_PUTS, addr Val2 + V.Text
        jmp     .out
.file:
        dos     DOS_OPEN, addr PathA, OPEN_WRITE
        jnc     .opened
        cmp     rax, ERR_NOT_FOUND
        jne     .done
        dos     DOS_CREATE, addr PathA
        jc      .done
.opened:
        mov     rbx, rax
        dos     DOS_SEEK, rbx, 0, 2
        jc      .close
        dos     DOS_WRITE, rbx, addr Val2 + V.Text, rsi
        jc      .close
        xor     eax, eax
.close:
        mov     rsi, rax
        dos     DOS_CLOSE, rbx
        mov     rax, rsi
        call    outcome
        jmp     .out
.done:
        call    outcome
.out:
        give    rbx, rsi
        ret

t_kinds         db      '.SPX', 0, 0, 0, 0
                db      '.BAT', 0, 0, 0, 0
                db      '.SPP', 0, 0, 0, 0
t_nothing       db      0
n_path          db      'PATH', 0
w_in            db      'IN', 0
w_on            db      'ON', 0
w_to            db      'TO', 0
w_of            db      'OF', 0
w_by            db      'BY', 0
w_used          db      'USED', 0
w_file          db      'FILE', 0
w_folder        db      'FOLDER', 0
w_library       db      'LIBRARY', 0
w_volume        db      'VOLUME', 0
w_locked        db      'LOCKED', 0
w_unlocked      db      'UNLOCKED', 0
w_prefix        db      'PREFIX', 0
w_variable      db      'VARIABLE', 0
w_inlib         db      'INLIB', 0
w_invol         db      'INVOL', 0
w_runlib        db      'RUNLIB', 0
w_runvol        db      'RUNVOL', 0
w_records       db      'RECORDS', 0
w_record        db      'RECORD', 0
w_bytes         db      'BYTES', 0
e_dos           db      '~', 0
e_name          db      'A name is missing here.', 0
e_empty         db      'That name is empty.', 0
e_pathname      db      'That name is too long (255 characters at most).', 0
e_set           db      'SET doesn''t know ~.', 0
e_extract       db      'EXTRACT doesn''t know ~.', 0
