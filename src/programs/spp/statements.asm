; ===========================================================================
; SP-DOS - programs\spp\statements.asm
;
; The statements, except those about files (files.asm) and the screen
; (form.asm). Each routine starts just after the statement's first word and
; ends at the first token that isn't part of it. While F.Dry isn't DRY_RUN,
; it only goes past the statement.
; ===========================================================================

; ---------------------------------------------------------------------------
; statement: one statement, with its labels.
; ---------------------------------------------------------------------------
statement:
        keep    rbx
        mov     qword [r15 + F.Label], 0
.label:
        mov     rax, [r15 + F.Start]
        mov     [r15 + F.Stmt], rax
        cmp     qword [r15 + F.Type], T_NAME
        jne     .body
        mov     rax, [r15 + F.Pos]      ; a name and a colon: a label
        call    skip_blanks
        cmp     byte [rax], ':'
        jne     .body
        cmp     qword [r15 + F.Dry], DRY_LABELS
        jne     .known
        call    label_make
.known:
        call    label_find
        mov     [r15 + F.Label], rax
        call    advance
        call    advance
        jmp     .label
.body:
        cmp     qword [r15 + F.Type], T_END
        je      .out
        call    statement_body
.out:
        give    rbx
        ret

; statement_body: a statement without labels (also the one after an IF).
statement_body:
        keep    rbx, rsi
        cmp     qword [r15 + F.Type], T_NAME
        jne     .unknown
        lea     rbx, [StatementTable]
.next:
        movsxd  rsi, dword [rbx]
        test    rsi, rsi
        jz      .unknown
        lea     rcx, [rbx + 4]
        call    is_word
        jnc     .found
        add     rbx, 16
        jmp     .next
.unknown:
        call    at_token
        lea     rcx, [e_statement]
        jmp     fail
.found:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .go
        cmp     byte [Trace], 0
        je      .go
        call    trace
.go:
        call    advance
        lea     rax, [StatementTable]
        add     rax, rsi
        call    rax
        give    rbx, rsi
        ret

; trace: show the line we're at, with its number.
trace:
        keep    rbx
        mov     rax, [r15 + F.Start]
        call    line_number
        lea     rdx, [NumBuf]
        mov     rcx, rax
        xor     r8d, r8d
        call    num_to_dec
        dos     DOS_EPUTS, addr NumBuf
        mov     rcx, [r15 + F.Start]
        call    show_source
        give    rbx
        ret

macro statement_word word, routine
{
        local start
start:
        dd      routine - StatementTable
        db      word
        db      16 - ($ - start) dup 0
}
align 4
StatementTable:
statement_word  'ASSIGN', st_assign
statement_word  'IF', st_if
statement_word  'GOTO', st_goto
statement_word  'RUN', st_run
statement_word  'COMMAND', st_command
statement_word  'DECLARE', st_declare
statement_word  'PROMPT', st_prompt
statement_word  'MESSAGE', st_message
statement_word  'WRITE', st_write
statement_word  'RETURN', st_return
statement_word  'STOP', st_stop
statement_word  'EXTRACT', st_extract
statement_word  'SET', st_set
statement_word  'SCRATCH', st_scratch
statement_word  'RENAME', st_rename
statement_word  'PROTECT', st_protect
statement_word  'WAIT', st_wait
                dd      0

; ---------------------------------------------------------------------------
; Labels. label_find: the one whose name is in F.Tok: RAX = its record, or
; carry set. label_make: note it (it's where this statement starts).
; ---------------------------------------------------------------------------
label_find:
        keep    rbx, rsi
        mov     rsi, [r15 + F.NLabels]
        lea     rbx, [r15 + F.Labels]
.next:
        test    rsi, rsi
        jz      .none
        mov     rcx, rbx
        lea     rdx, [r15 + F.Tok]
        call    str_compare
        test    eax, eax
        jz      .found
        add     rbx, L_SIZE
        dec     rsi
        jmp     .next
.found:
        mov     rax, rbx
        clc
        jmp     .out
.none:
        xor     eax, eax
        stc
.out:
        give    rbx, rsi
        ret

label_make:
        keep    rbx
        call    label_find
        jc      .new
        call    at_token
        lea     rcx, [e_twice]
        jmp     fail
.new:
        mov     rax, [r15 + F.NLabels]
        lea     rcx, [e_labels]
        cmp     rax, LABELS_MAX
        jae     fail
        inc     qword [r15 + F.NLabels]
        imul    rax, rax, L_SIZE
        lea     rbx, [r15 + F.Labels]
        add     rbx, rax
        mov     rcx, rbx
        lea     rdx, [r15 + F.Tok]
        call    str_copy
        mov     rax, [r15 + F.Start]
        mov     [rbx + L.Pos], rax
        mov     qword [rbx + L.Code], 0
        give    rbx
        ret

; ---------------------------------------------------------------------------
; DECLARE &A, &B [AS] STRING (n) | INTEGER [INITIAL value] [, &C ...]
; ---------------------------------------------------------------------------
st_declare:
        keep    rbx, rsi
.group:
        call    declare_group
        lea     rcx, [w_initial]
        call    take_word
        jc      .more
        lea     rcx, [Val1]
        call    expr
        cmp     qword [r15 + F.Dry], DRY_SKIP
        je      .more
        xor     ebx, ebx                ; every variable of the group gets it
.store:
        cmp     rbx, [GroupCount]
        jae     .more
        lea     rax, [Group]
        mov     rsi, [rax + rbx*8]
        lea     rcx, [Val2]             ; (a copy: storing can change it)
        lea     rdx, [Val1]
        call    value_copy
        mov     rcx, rsi
        lea     rdx, [Val2]
        call    var_store
        inc     rbx
        jmp     .store
.more:
        mov     ecx, ','
        call    take_op
        jnc     .group
        give    rbx, rsi
        ret

; value_copy: RCX = where to, RDX = a value.
value_copy:
        push    rsi
        push    rdi
        mov     rdi, rcx
        mov     rsi, rdx
        mov     ecx, V_SIZE / 8
        rep     movsq
        pop     rdi
        pop     rsi
        ret

; declare_group: &A, &B [AS] STRING (n) | INTEGER. The variables' records go
; into Group, and their number into GroupCount.
declare_group:
        keep    rbx, rsi, rdi
        xor     ebx, ebx
.name:
        cmp     qword [r15 + F.Type], T_VAR
        je      .variable
        call    at_token
        lea     rcx, [e_declare]
        jmp     fail
.variable:
        lea     rax, [ScratchVar]
        cmp     qword [r15 + F.Dry], DRY_SKIP
        je      .have
        call    var_make
.have:
        lea     rcx, [e_group]
        cmp     ebx, GROUP_MAX
        jae     fail
        lea     rcx, [Group]
        mov     [rcx + rbx*8], rax
        inc     ebx
        call    advance
        mov     ecx, ','
        call    take_op
        jnc     .name
        mov     [GroupCount], rbx

        lea     rcx, [w_as]             ; AS may be left out
        call    take_word
        lea     rcx, [w_integer]
        call    take_word
        mov     esi, V_INT              ; ESI = the type, EDI = the length
        mov     edi, 20
        jnc     .set
        lea     rcx, [w_string]
        call    need_word
        mov     esi, V_STR
        mov     edi, STR_MAX            ; no length: as long as they get
        mov     ecx, '('
        call    take_op
        jc      .set
        cmp     qword [r15 + F.Type], T_NUM
        lea     rcx, [e_length]
        jne     fail
        mov     rdi, [r15 + F.Num]
        lea     rax, [rdi - 1]
        cmp     rax, STR_MAX
        jae     fail
        call    advance
        mov     ecx, ')'
        call    need_op
.set:
        lea     rdx, [Group]
.set_next:
        dec     ebx
        js      .out
        mov     rax, [rdx + rbx*8]
        mov     [rax + R.Type], rsi
        mov     [rax + R.Max], rdi
        jmp     .set_next
.out:
        give    rbx, rsi, rdi
        ret

; ---------------------------------------------------------------------------
; USING &A AS STRING (n), &B AS INTEGER: the values passed to the procedure,
; in that order. A variable of the caller's is used itself, so what happens
; to it here happens there. (Called at the start, with or without a USING.)
; ---------------------------------------------------------------------------
st_using:
        keep    rbx, rsi, rdi, r12
        xor     ebx, ebx                ; RBX = values used
        lea     rcx, [w_using]
        call    take_word
        jc      .count
.group:
        call    declare_group
        xor     esi, esi
.bind:
        cmp     rsi, [GroupCount]
        jae     .next_group
        lea     rax, [Group]
        mov     rdi, [rax + rsi*8]      ; RDI = the variable
        inc     rsi
        inc     rbx
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .bind
        cmp     rbx, [r15 + F.NArgs]
        ja      .bind                   ; (none left: blank, or 0)
        lea     rax, [rbx - 1]
        imul    r12, rax, A_SIZE
        add     r12, [r15 + F.Args]     ; R12 = the value
        mov     rdx, [r12 + A.Ref]
        test    rdx, rdx
        jz      .value
        mov     rax, [rdx + R.Type]
        cmp     rax, [rdi + R.Type]
        jne     .type
        mov     [rdi + R.Ref], rdx
        jmp     .bind
.value:
        mov     rcx, rdi
        lea     rdx, [r12 + A.Value]
        call    var_store
        jmp     .bind
.type:
        lea     rcx, [FailText]
        mov     rdx, rdi
        call    str_copy
        lea     rcx, [e_type]
        jmp     fail
.next_group:
        mov     ecx, ','
        call    take_op
        jnc     .group
.count:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        mov     rax, [r15 + F.NArgs]
        cmp     rax, rbx
        je      .out
        ja      .number
        cmp     qword [r15 + F.Typed], 0
        jne     .out                    ; (what's typed may leave some out)
.number:
        lea     rdx, [FailText]
        mov     rcx, rbx
        xor     r8d, r8d
        call    num_to_dec
        lea     rcx, [e_number]
        jmp     fail
.out:
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; ASSIGN &A[(start, length)] = expression
; ---------------------------------------------------------------------------
st_assign:
        keep    rbx, rsi, rdi, r12
        call    var_here
        mov     rbx, rax
        xor     r12d, r12d              ; R12 = 1 for a part of a string
        mov     ecx, '('
        call    is_op
        jc      .equals
        mov     r12d, 1
        mov     rcx, rbx
        call    substring
        mov     rsi, rax                ; RSI = characters before it
        mov     rdi, rdx                ; RDI = its length
.equals:
        mov     ecx, '='
        call    need_op
        lea     rcx, [Val1]
        call    expr
        test    r12d, r12d
        jnz     .part
        mov     rcx, rbx
        lea     rdx, [Val1]
        call    var_store
        jmp     .out
.part:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        lea     rcx, [Val1]
        call    to_text
        mov     rax, [rbx + R.Len]      ; blanks up to the end of the part
        lea     rdx, [rsi + rdi]
.pad:
        cmp     rax, rdx
        jae     .padded
        mov     byte [rbx + R.Text + rax], ' '
        inc     rax
        jmp     .pad
.padded:
        mov     [rbx + R.Len], rax
        lea     rdx, [rbx + R.Text + rsi]
        lea     rcx, [Val1 + V.Text]
.copy:
        test    rdi, rdi
        jz      .trim
        mov     al, [rcx]
        test    al, al
        jz      .blank
        inc     rcx
        jmp     .put
.blank:
        mov     al, ' '
.put:
        mov     [rdx], al
        inc     rdx
        dec     rdi
        jmp     .copy
.trim:
        mov     rcx, rbx
        call    var_trim
.out:
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; IF condition [THEN] statement
; ---------------------------------------------------------------------------
st_if:
        keep    rbx
        call    condition
        mov     ebx, eax
        lea     rcx, [w_then]
        call    take_word
        mov     eax, ebx
        mov     rbx, [r15 + F.Dry]
        cmp     rbx, DRY_RUN
        jne     .statement
        test    eax, eax
        jnz     .statement
        mov     qword [r15 + F.Dry], DRY_SKIP
.statement:
        call    statement_body
        mov     [r15 + F.Dry], rbx
        give    rbx
        ret

; ---------------------------------------------------------------------------
; GOTO label
; ---------------------------------------------------------------------------
st_goto:
        keep    rbx
        cmp     qword [r15 + F.Type], T_NAME
        lea     rcx, [e_goto]
        jne     fail
        call    label_find
        jnc     .found
        cmp     qword [r15 + F.Dry], DRY_LABELS
        je      .past
        call    at_token
        lea     rcx, [e_nolabel]
        jmp     fail
.found:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .past
        mov     rax, [rax + L.Pos]
        mov     [r15 + F.Pos], rax
.past:
        call    advance
        give    rbx
        ret

; ---------------------------------------------------------------------------
; RETURN [CODE = n]: end this procedure.  STOP [CODE = n]: end them all.
; ---------------------------------------------------------------------------
st_return:
        keep    rbx
        call    code_clause
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        mov     [r15 + F.Code], rax
        mov     qword [r15 + F.Ended], 1
.out:
        give    rbx
        ret

st_stop:
        keep    rbx
        call    code_clause
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        mov     rbx, rax
        call    tidy_up
        dos     DOS_EXIT, rbx
.out:
        give    rbx
        ret

; code_clause: [CODE = n]. Returns RAX = n, or 0.
code_clause:
        sub     rsp, 40
        xor     eax, eax
        lea     rcx, [w_code]
        call    take_word
        jc      .none
        mov     ecx, '='
        call    need_op
        lea     rcx, [Val1]
        call    expr
        lea     rcx, [Val1]
        call    to_num
        mov     rax, [Val1 + V.Num]
        jmp     .out
.none:
        xor     eax, eax
.out:
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; WAIT n: n seconds. Esc stops the procedure.
; ---------------------------------------------------------------------------
st_wait:
        keep    rbx
        lea     rcx, [Val1]
        call    expr
        lea     rcx, [Val1]
        call    to_num
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        imul    rbx, [Val1 + V.Num], 10 ; tenths of a second
.tenth:
        test    rbx, rbx
        jle     .out
        dos     DOS_WAIT, 100000
        dec     rbx
        dos     DOS_KEYPEEK
        jc      .tenth
        shr     eax, 16
        cmp     eax, K_ESC
        jne     .tenth
        dos     DOS_GETKEY
        jmp     stopped
.out:
        give    rbx
        ret

; ---------------------------------------------------------------------------
; RUN name [IN folder] [ON volume] [USING value, ...] [ENTER line, ...]
; The name is looked for as COMMAND does: NAME.SPX, NAME.BAT, NAME.SPP.
; ---------------------------------------------------------------------------
st_run:
        keep    rbx, rsi, rdi, r12, r13
        lea     rcx, [OpName]
        call    name_operand
        mov     byte [OpLib], 0
        mov     byte [OpVol], 0
        xor     esi, esi                ; RSI = the values
        xor     ebx, ebx                ; RBX = how many
        xor     r12d, r12d              ; R12 = 1 once there's an ENTER
.clause:
        call    in_on
        lea     rcx, [w_using]
        call    take_word
        jnc     .using
        lea     rcx, [w_enter]
        call    take_word
        jnc     .enter
        jmp     .ready
.using:
        test    rsi, rsi
        jnz     .more_values
        mov     esi, 1
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .value
        dos     DOS_ALLOC, ARGS_MAX * A_SIZE
        jc      .no_memory
        mov     rsi, rax
.more_values:
.value:
        lea     rcx, [e_values]
        cmp     ebx, ARGS_MAX
        jae     fail
        xor     edi, edi                ; RDI = the variable, if it's one
        cmp     qword [r15 + F.Type], T_VAR
        jne     .not_var
        call    var_find
        jc      .not_var
        mov     rdi, rax
        mov     rax, [rdi + R.Ref]
        test    rax, rax
        cmovnz  rdi, rax
.not_var:
        mov     dword [EvalCount], 0
        lea     rcx, [Val1]
        call    expr
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .stored
        xor     eax, eax
        cmp     dword [EvalCount], 1    ; more than just the variable? Then
        cmovne  rdi, rax                ; it's passed as a value
        imul    r13, rbx, A_SIZE
        add     r13, rsi
        mov     [r13 + A.Ref], rdi
        lea     rcx, [r13 + A.Value]
        lea     rdx, [Val1]
        call    value_copy
.stored:
        inc     ebx
        mov     ecx, ','
        call    take_op
        jnc     .value
        jmp     .clause
.enter:
        mov     ecx, r12d
        call    enter_lines
        mov     r12d, 1
        jmp     .clause
.no_memory:
        mov     rbx, rax
        lea     rcx, [PathA]
        lea     rdx, [OpName]
        call    str_copy
        mov     rcx, rbx
        jmp     dos_fail

.ready:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .done
        mov     rcx, r12
        call    enter_close
        lea     rcx, [OpName]
        mov     edx, 1 shl KIND_SPX + 1 shl KIND_BAT + 1 shl KIND_SPP
        call    find_program            ; RunPath = its pathname, EAX = its kind
        mov     edi, ERR_NOT_FOUND
        jc      .failed
        cmp     eax, KIND_SPP
        je      .procedure
        cmp     eax, KIND_BAT
        je      .batch
        mov     byte [CmdLine], 0
        lea     rcx, [CmdLine]
        mov     rdx, rsi
        mov     r8, rbx
        call    command_words
        mov     rcx, r12
        call    enter_open
        dos     DOS_EXEC, addr RunPath, addr CmdLine
        jmp     .ran
.batch:
        mov     dword [CmdLine], '-C '  ; COMMAND does it
        lea     rcx, [CmdLine + 3]
        lea     rdx, [RunPath]
        call    add_word
        mov     rcx, rax
        mov     rdx, rsi
        mov     r8, rbx
        call    command_words
        mov     rcx, r12
        call    enter_open
        dos     DOS_EXEC, addr t_command, addr CmdLine
.ran:
        mov     rdi, rax
        jc      .failed
        mov     rcx, r12
        call    enter_done
        mov     rcx, rdi
        call    set_code
        jmp     .done
.procedure:
        mov     rcx, r12
        call    enter_open
        lea     rcx, [PathA]            ; (it uses RunPath itself)
        lea     rdx, [RunPath]
        call    str_copy
        lea     rcx, [PathA]
        mov     rdx, rsi
        mov     r8, rbx
        xor     r9d, r9d
        call    run_file
        mov     rdi, rax
        mov     rcx, r12
        call    enter_done
        mov     rcx, rdi
        call    set_code
        jmp     .done
.failed:                                ; it couldn't be started: the label's
        mov     rcx, r12                ; code is minus the error
        call    enter_done
        cmp     qword [r15 + F.Label], 0
        je      .unlabeled
        mov     rcx, rdi
        neg     rcx
        call    set_code
        jmp     .done
.unlabeled:
        lea     rcx, [PathA]
        lea     rdx, [OpName]
        call    str_copy
        mov     ecx, edi
        jmp     dos_fail
.done:
        cmp     rsi, 1
        jbe     .out
        dos     DOS_FREE, rsi
.out:
        give    rbx, rsi, rdi, r12, r13
        ret

; set_code: RCX = a return code, for this statement's label if it has one.
set_code:
        mov     rax, [r15 + F.Label]
        test    rax, rax
        jz      .out
        mov     [rax + L.Code], rcx
.out:
        ret

; command_words: put the values RDX (R8 of them) at RCX as the words of a
; command line. If that makes CmdLine too long, it's a mistake.
command_words:
        keep    rbx, rsi, rdi
        mov     rdi, rcx
        lea     rsi, [rdx + A.Value]
        mov     rbx, r8
.next:
        test    rbx, rbx
        jz      .out
        mov     rcx, rsi
        call    to_text
        mov     rcx, rsi
        call    value_trim
        lea     rax, [CmdLine + LINE_MAX - 4]
        sub     rax, [rsi + V.Len]
        lea     rcx, [e_command]
        cmp     rdi, rax
        ja      fail
        lea     rax, [CmdLine]
        cmp     rdi, rax
        je      .word
        mov     byte [rdi], ' '
        inc     rdi
.word:
        mov     rcx, rdi
        lea     rdx, [rsi + V.Text]
        call    add_word
        mov     rdi, rax
        add     rsi, A_SIZE
        dec     rbx
        jmp     .next
.out:
        give    rbx, rsi, rdi
        ret

; add_word: RCX = where, RDX = a word. It's put in quotes if it has a blank
; in it, or nothing. Returns RAX = its end.
add_word:
        mov     r8, rdx
        cmp     byte [r8], 0
        je      .quoted
.look:
        mov     al, [r8]
        test    al, al
        jz      .plain
        inc     r8
        cmp     al, ' '
        jne     .look
.quoted:
        mov     byte [rcx], '"'
        inc     rcx
        call    .plain
        mov     word [rax], '"'
        inc     rax
        ret
.plain:
        mov     al, [rdx]
        mov     [rcx], al
        test    al, al
        jz      .out
        inc     rcx
        inc     rdx
        jmp     .plain
.out:
        mov     rax, rcx
        ret

; ---------------------------------------------------------------------------
; COMMAND text [ENTER line, ...]: a line for COMMAND, with everything that
; can be typed there: its own commands, |, > and <.
; ---------------------------------------------------------------------------
st_command:
        keep    rbx, rsi, r12
        lea     rcx, [Val1]
        call    expr
        lea     rcx, [Val1]
        call    to_text
        mov     rax, [Val1 + V.Len]
        lea     rcx, [e_command]
        cmp     rax, LINE_MAX - 4
        ja      fail
        lea     rcx, [ComLine + 3]
        lea     rdx, [Val1 + V.Text]
        call    str_copy
        xor     r12d, r12d
.clause:
        lea     rcx, [w_enter]
        call    take_word
        jc      .ready
        mov     ecx, r12d
        call    enter_lines
        mov     r12d, 1
        jmp     .clause
.ready:
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .out
        mov     word [ComLine], '-C'
        mov     byte [ComLine + 2], ' '
        mov     rcx, r12
        call    enter_close
        mov     rcx, r12
        call    enter_open
        dos     DOS_EXEC, addr t_command, addr ComLine
        mov     rbx, rax
        setc    al
        movzx   esi, al
        mov     rcx, r12
        call    enter_done
        test    esi, esi
        jnz     .failed
        mov     rcx, rbx
        call    set_code
        jmp     .out
.failed:
        lea     rcx, [PathA]
        lea     rdx, [t_command]
        call    str_copy
        mov     ecx, ebx
        jmp     dos_fail
.out:
        give    rbx, rsi, r12
        ret

; ---------------------------------------------------------------------------
; ENTER line, ...: what the program will read from its standard input, as if
; it were typed. The lines go into a temporary file, as for a pipe.
;
;   enter_lines   after the word ENTER: write the lines. ECX = 0 for the
;                 statement's first ENTER.
;   enter_close   RCX = 1 if there was one: the file is complete
;   enter_open    ... the input comes from it
;   enter_done    ... the input comes from the keyboard again
;   enter_remove  the file of the procedure at depth RCX isn't needed
; ---------------------------------------------------------------------------
enter_lines:
        keep    rbx, rsi
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .line
        test    ecx, ecx
        jnz     .line
        mov     rcx, [r15 + F.Depth]
        call    enter_path
        dos     DOS_CREATE, addr EnterPath
        jc      enter_failed
        mov     [EnterHandle], rax
        mov     rcx, [r15 + F.Depth]
        bts     [EnterUsed], rcx
.line:
        lea     rcx, [Val2]
        call    expr
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .next
        lea     rcx, [Val2]
        call    to_text
        mov     rax, [Val2 + V.Len]
        lea     rcx, [Val2 + V.Text]
        mov     word [rcx + rax], 10
        inc     rax
        dos     DOS_WRITE, [EnterHandle], addr Val2 + V.Text, rax
        jc      enter_failed
.next:
        mov     ecx, ','
        call    take_op
        jnc     .line
        give    rbx, rsi
        ret

enter_failed:
        mov     rbx, rax
        lea     rcx, [PathA]
        lea     rdx, [EnterPath]
        call    str_copy
        mov     rcx, rbx
        jmp     dos_fail

enter_close:
        sub     rsp, 40
        test    ecx, ecx
        jz      .out
        dos     DOS_CLOSE, [EnterHandle]
        mov     qword [EnterHandle], 0
.out:
        add     rsp, 40
        ret

enter_open:
        sub     rsp, 40
        test    ecx, ecx
        jz      .out
        mov     rcx, [r15 + F.Depth]
        call    enter_path
        dos     DOS_OPEN, addr EnterPath, OPEN_READ
        jc      enter_failed
        dos     DOS_REDIRECT, STDIN, rax
.out:
        add     rsp, 40
        ret

enter_done:
        sub     rsp, 40
        test    ecx, ecx
        jz      .out
        dos     DOS_RESTORE, STDIN
        mov     rcx, [r15 + F.Depth]
        btr     [EnterUsed], rcx
        call    enter_path
        dos     DOS_DELETE, addr EnterPath
.out:
        add     rsp, 40
        ret

enter_remove:
        sub     rsp, 40
        mov     rax, rcx
        mov     rdx, [EnterUsed]
        bt      rdx, rax
        jnc     .out
        call    enter_path
        dos     DOS_RESTORE, STDIN
        cmp     qword [EnterHandle], 0
        je      .delete
        dos     DOS_CLOSE, [EnterHandle]
.delete:
        dos     DOS_DELETE, addr EnterPath
.out:
        add     rsp, 40
        ret

; enter_path: EnterPath = the temporary file for depth RCX: SPP-ENTERx.TMP
; in the folder TEMP, or in the working prefix.
enter_path:
        keep    rbx, rsi
        mov     rbx, rcx
        lea     rsi, [EnterPath]
        dos     DOS_GETENV, addr n_temp
        jc      .name
        mov     rcx, rsi
        mov     rdx, rax
        call    str_copy
        add     rsi, rax
        test    rax, rax
        jz      .name
        cmp     byte [rsi - 1], '/'
        je      .name
        mov     byte [rsi], '/'
        inc     rsi
.name:
        mov     rcx, rsi
        lea     rdx, [t_enterfile]
        call    str_copy
        add     [rsi + 9], bl           ; (the letter after SPP-ENTER)
        give    rbx, rsi
        ret

w_initial       db      'INITIAL', 0
w_as            db      'AS', 0
w_integer       db      'INTEGER', 0
w_string        db      'STRING', 0
w_using         db      'USING', 0
w_enter         db      'ENTER', 0
w_then          db      'THEN', 0
w_code          db      'CODE', 0
n_temp          db      'TEMP', 0
t_enterfile     db      'SPP-ENTERA.TMP', 0
t_command       db      '0/COMMAND.SPX', 0
e_statement     db      '~ isn''t a statement.', 0
e_twice         db      'The label ~ is there twice.', 0
e_labels        db      'There are too many labels (300 at most).', 0
e_declare       db      'A &name belongs here. Found: ~', 0
e_group         db      'Too many variables at once (64 at most).', 0
e_length        db      'A STRING''s length is a number from 1 to 256.', 0
e_type          db      '&~ isn''t of the same type as the variable it was given.', 0
e_number        db      'The number of values is wrong: this procedure takes ~.', 0
e_goto          db      'A label belongs after GOTO.', 0
e_nolabel       db      'There''s no label ~.', 0
e_values        db      'Too many values after USING (32 at most).', 0
e_command       db      'That command line is too long (246 characters at most).', 0
GROUP_MAX       = 64
