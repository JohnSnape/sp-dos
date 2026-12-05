; ===========================================================================
; SP-DOS - programs\spp.asm
;
; SPP, which runs procedures: text files ending in .SPP, written in the SP
; Procedure language. The language follows the procedure language of the
; Wang VS computers: PROCEDURE, DECLARE, ASSIGN, RUN, IF, GOTO, PROMPT...
; docs\SPP.SPW is its manual.
;
;   SPP [-C] [-T] name [value ...]
;
;   -C  only check the procedure for mistakes
;   -T  show each statement as it's carried out
;
; COMMAND runs SPP by itself when a procedure's name is typed (after NAME.SPX
; and NAME.BAT). The exit code is the procedure's own (RETURN CODE = n), or
; 2 if something was wrong.
;
; The parts:
;   spp\lexer.asm       the words, names, numbers and strings of the text
;   spp\values.asm      variables and expressions
;   spp\statements.asm  the statements
;   spp\files.asm       file names, and the statements about files
;   spp\form.asm        MESSAGE and PROMPT
;
; A procedure's text is carried out as it stands, statement by statement.
; Before that, the same routines go through it twice without doing anything
; (F.Dry = 1 and 2): the first time they note the labels and the variables,
; the second time they can check that every name is known. So a mistake on
; the last line is found before the first line has run.
; ===========================================================================

include 'program.inc'

        program main

include 'lib\screen.asm'

; What F.Dry says.
DRY_RUN         = 0                     ; carry it out
DRY_LABELS      = 1                     ; first look: note labels and variables
DRY_CHECK       = 2                     ; second look: check the names
DRY_SKIP        = 3                     ; after an IF that isn't so

; A value (what an expression gives).
V_ANY           = 0                     ; (while checking: it could be anything)
V_INT           = 1
V_STR           = 2
V_MAX           = 1024                  ; the longest string in an expression
V.Type          = 0
V.Num           = 8
V.Len           = 16
V.Text          = 24
V_SIZE          = 24 + V_MAX + 8        ; (a multiple of 16)

; A variable.
NAME_MAX        = 31
STR_MAX         = 256                   ; the longest STRING
R.Name          = 0
R.Type          = 32
R.Max           = 40                    ; a STRING's length
R.Num           = 48
R.Len           = 56                    ; a string's, without blanks at its end
R.Ref           = 64                    ; a parameter: the caller's variable
R.Text          = 72
R_SIZE          = 72 + STR_MAX + 8
VARS_MAX        = 150

; A label.
L.Name          = 0
L.Pos           = 32                    ; where it is in the text
L.Code          = 40                    ; its statement's return code
L_SIZE          = 48
LABELS_MAX      = 300

; A value passed with USING.
A.Ref           = 0                     ; a variable of the caller's, or 0
A.Value         = 16
A_SIZE          = 16 + V_SIZE
ARGS_MAX        = 32

; A frame: everything about one running procedure. R15 always points to it.
T_END           = 0                     ; kinds of token
T_NAME          = 1
T_VAR           = 2
T_NUM           = 3
T_STR           = 4
T_OP            = 5
F.Src           = 0                     ; the text
F.Pos           = 8                     ; where the next token starts
F.Type          = 16                    ; the token we're at: its kind,
F.Num           = 24                    ; its number, or which sign it is,
F.Len           = 32                    ; its length,
F.Start         = 40                    ; and where it started
F.NVars         = 48
F.NLabels       = 56
F.Dry           = 64
F.Ended         = 72
F.Code          = 80
F.Parent        = 88
F.Args          = 96
F.NArgs         = 104
F.Depth         = 112
F.Label         = 120                   ; this statement's label (or 0)
F.Typed         = 128                   ; 1: started from the command line
F.Stmt          = 136                   ; where this statement starts
F.Path          = 144
F.Tok           = F.Path + 264
F.Vars          = F.Tok + V_MAX + 8
F.Labels        = F.Vars + VARS_MAX * R_SIZE
F_SIZE          = F.Labels + LABELS_MAX * L_SIZE
DEPTH_MAX       = 16
SOURCE_MAX      = 4 * 1024 * 1024

; ---------------------------------------------------------------------------
; main: RCX = the command line. Returns RAX = the exit code.
; ---------------------------------------------------------------------------
main:
        keep    rbx, rsi, rdi, r12, r15
        xor     r15d, r15d
        mov     rsi, rcx
.option:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .help
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .name
        cmp     al, 'C'
        je      .check
        cmp     al, 'T'
        je      .trace
        cmp     al, '?'
        je      .help
        lea     rcx, [Arg]
        call    bad_option
        mov     eax, 2
        jmp     .out
.check:
        mov     byte [CheckOnly], 1
        jmp     .option
.trace:
        mov     byte [Trace], 1
        jmp     .option
.help:
        dos     DOS_PUTS, addr t_help
        xor     eax, eax
        jmp     .out
.name:
        lea     rcx, [Arg]
        mov     edx, 1 shl KIND_SPP
        call    find_program
        jnc     .found
        mov     ecx, ERR_NOT_FOUND
        lea     rdx, [Arg]
        call    show_error
        mov     eax, 2
        jmp     .out
.found:
        lea     rcx, [FirstPath]
        lea     rdx, [RunPath]
        call    str_copy

        ; The rest of the words are the procedure's values.
        dos     DOS_ALLOC, ARGS_MAX * A_SIZE
        jc      .memory
        mov     rdi, rax
        xor     ebx, ebx                ; RBX = how many
.value:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .values
        mov     rsi, rax
        cmp     rbx, ARGS_MAX
        jae     .values
        imul    r12, rbx, A_SIZE
        add     r12, rdi
        mov     qword [r12 + A.Ref], 0
        mov     qword [r12 + A.Value + V.Type], V_STR
        lea     rcx, [r12 + A.Value + V.Text]
        lea     rdx, [Arg]
        call    str_copy
        mov     [r12 + A.Value + V.Len], rax
        inc     rbx
        jmp     .value
.values:
        lea     rcx, [FirstPath]
        mov     rdx, rdi
        mov     r8, rbx
        mov     r9d, 1
        call    run_file
        jmp     .out
.memory:
        mov     rcx, rax
        xor     edx, edx
        call    show_error
        mov     eax, 2
.out:
        give    rbx, rsi, rdi, r12, r15
        ret

; ---------------------------------------------------------------------------
; run_file: run a procedure. RCX = its pathname, RDX = the values passed to
; it, R8 = how many, R9 = 1 if they were typed. Returns RAX = its code.
; ---------------------------------------------------------------------------
run_file:
        keep    rbx, rsi, rdi, r12, r13, r14, r15
        mov     rsi, rcx
        mov     r12, rdx
        mov     r13, r8
        mov     r14, r9
        mov     rbx, r15                ; RBX = the procedure that runs it
        dos     DOS_ALLOC, F_SIZE
        jc      .failed
        mov     r15, rax
        mov     rdi, rax
        mov     ecx, F_SIZE
        xor     eax, eax
        rep     stosb
        mov     [r15 + F.Parent], rbx
        mov     [r15 + F.Args], r12
        mov     [r15 + F.NArgs], r13
        mov     [r15 + F.Typed], r14
        lea     rcx, [r15 + F.Path]
        mov     rdx, rsi
        call    str_copy
        test    rbx, rbx
        jz      .read
        mov     rax, [rbx + F.Depth]
        inc     rax
        mov     [r15 + F.Depth], rax
        cmp     rax, DEPTH_MAX
        jb      .read
        mov     eax, ERR_TOO_DEEP
        jmp     .failed
.read:
        dos     DOS_FILEINFO, rsi, addr Info
        jc      .failed
        mov     rdi, [Info + FI.Size]
        mov     eax, ERR_NO_MEMORY
        cmp     rdi, SOURCE_MAX
        ja      .failed
        lea     rcx, [rdi + 16]
        dos     DOS_ALLOC, rcx
        jc      .failed
        mov     [r15 + F.Src], rax
        dos     DOS_OPEN, rsi, OPEN_READ
        jc      .failed
        mov     r12, rax
        mov     rdx, [r15 + F.Src]
        dos     DOS_READ, r12, rdx, rdi
        jc      .failed
        mov     rcx, [r15 + F.Src]
        mov     byte [rcx + rax], 0
        dos     DOS_CLOSE, r12

        mov     qword [r15 + F.Dry], DRY_LABELS
        call    pass
        mov     qword [r15 + F.Dry], DRY_CHECK
        call    pass
        cmp     byte [CheckOnly], 0
        je      .run
        lea     rcx, [r15 + F.Path]
        dos     DOS_PUTS, rcx
        dos     DOS_PUTS, addr t_fine
        xor     esi, esi
        jmp     .free
.run:
        mov     qword [r15 + F.NVars], 0
        mov     qword [r15 + F.Dry], DRY_RUN
        call    pass
        mov     rsi, [r15 + F.Code]
.free:
        dos     DOS_FREE, [r15 + F.Src]
        dos     DOS_FREE, r15
        mov     rax, rsi
        give    rbx, rsi, rdi, r12, r13, r14, r15
        ret
.failed:
        mov     rcx, rax
        mov     rdx, rsi
        call    show_error
        call    tidy_up
        dos     DOS_EXIT, 2

; ---------------------------------------------------------------------------
; pass: go through the procedure from its first line, as F.Dry says.
; ---------------------------------------------------------------------------
pass:
        keep    rbx
        mov     rax, [r15 + F.Src]
        mov     [r15 + F.Pos], rax
        mov     [r15 + F.Stmt], rax
        mov     qword [r15 + F.Ended], 0
        call    advance
        lea     rcx, [w_procedure]      ; PROCEDURE or PROC comes first, and
        call    is_word                 ; the rest of its line is a remark
        jnc     .remark
        lea     rcx, [w_proc]
        call    is_word
        lea     rcx, [e_procedure]
        jc      fail
.remark:
        mov     rax, [r15 + F.Pos]
.eol:
        mov     cl, [rax]
        test    cl, cl
        jz      .start
        inc     rax
        cmp     cl, 10
        jne     .eol
.start:
        mov     [r15 + F.Pos], rax
        call    advance
        mov     rax, [r15 + F.Start]
        mov     [r15 + F.Stmt], rax
        call    st_using
.statement:
        cmp     qword [r15 + F.Ended], 0
        jne     .out
        cmp     qword [r15 + F.Type], T_END
        je      .out
        call    statement
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .statement
        dos     DOS_KEYPEEK             ; Esc stops it
        jc      .statement
        shr     eax, 16
        cmp     eax, K_ESC
        jne     .statement
        dos     DOS_GETKEY
        jmp     stopped
.out:
        give    rbx
        ret

; stopped: Esc was pressed. Everything ends.
stopped:
        and     rsp, -16
        sub     rsp, 32
        dos     DOS_EPUTS, addr t_stopped
        call    tidy_up
        dos     DOS_EXIT, 2

; tidy_up: before ending in the middle of things, put the input back and
; delete the temporary files of the RUNs still going on.
tidy_up:
        keep    rbx
        mov     rbx, r15
.frame:
        test    rbx, rbx
        jz      .out
        mov     rcx, [rbx + F.Depth]
        call    enter_remove
        mov     rbx, [rbx + F.Parent]
        jmp     .frame
.out:
        give    rbx
        ret

; ---------------------------------------------------------------------------
; fail: RCX = a message. A ~ in it stands for the string at FailText. Shows
; it with the line it's about, and ends everything with exit code 2.
; While checking, it's the line of the token we're at; otherwise, the line
; where the statement started.
; ---------------------------------------------------------------------------
fail:
        and     rsp, -16
        sub     rsp, 32
        mov     rsi, rcx
        mov     rax, [r15 + F.Start]
        cmp     qword [r15 + F.Dry], DRY_RUN
        jne     .where
        mov     rax, [r15 + F.Stmt]
.where:
        mov     rbx, rax
        call    line_number
        mov     rdi, rax
        lea     rcx, [r15 + F.Path]
        dos     DOS_EPUTS, rcx
        dos     DOS_EPUTS, addr t_line
        lea     rdx, [NumBuf]
        mov     rcx, rdi
        xor     r8d, r8d
        call    num_to_dec
        dos     DOS_EPUTS, addr NumBuf
        dos     DOS_EPUTS, addr t_colon
        lea     rdi, [CmdLine]          ; the message, with its ~ filled in
.copy:
        lodsb
        cmp     al, '~'
        je      .insert
        stosb
        test    al, al
        jnz     .copy
        jmp     .show
.insert:
        lea     rdx, [FailText]
        mov     ecx, 120
.insert_next:
        mov     al, [rdx]
        test    al, al
        jz      .copy
        inc     rdx
        stosb
        loop    .insert_next
        jmp     .copy
.show:
        dos     DOS_EPUTS, addr CmdLine
        dos     DOS_EPUTS, addr t_eol
        mov     rcx, rbx
        call    show_source
        call    tidy_up
        dos     DOS_EXIT, 2

; line_number: RAX = a place in the text. Returns RAX = its line.
line_number:
        mov     rdx, [r15 + F.Src]
        mov     ecx, 1
.next:
        cmp     rdx, rax
        jae     .out
        cmp     byte [rdx], 10
        jne     .step
        inc     ecx
.step:
        inc     rdx
        jmp     .next
.out:
        mov     eax, ecx
        ret

; show_source: RCX = a place in the text. Shows its line (the first 70
; characters of it, without the spaces in front).
show_source:
        keep    rsi, rdi
        mov     rsi, rcx
.back:
        cmp     rsi, [r15 + F.Src]
        jbe     .front
        cmp     byte [rsi - 1], 10
        je      .front
        dec     rsi
        jmp     .back
.front:
        cmp     byte [rsi], ' '
        je      .skip
        cmp     byte [rsi], 9
        jne     .take
.skip:
        inc     rsi
        jmp     .front
.take:
        lea     rdi, [CmdLine]
        mov     eax, '    '
        stosd
        mov     ecx, 70
.copy:
        lodsb
        cmp     al, 9
        je      .store
        cmp     al, ' '
        jb      .end
.store:
        stosb
        loop    .copy
.end:
        mov     word [rdi], 10
        dos     DOS_EPUTS, addr CmdLine
        give    rsi, rdi
        ret

include 'spp\lexer.asm'
include 'spp\values.asm'
include 'spp\statements.asm'
include 'spp\files.asm'
include 'spp\form.asm'
include 'lib\proglib.asm'
include '..\lib\string.asm'

t_help          db      'SPP [-C] [-T] name [value ...]', 10
                db      'Runs the procedure NAME.SPP. (Typing just its name does, too.)', 10
                db      '-C only checks it for mistakes, -T shows each statement as it runs.', 10
                db      'The values go to the variables in its USING.', 10, 0
t_fine          db      ': no mistakes found.', 10, 0
t_stopped       db      10, 'Stopped.', 10, 0
t_line          db      ', line ', 0
t_colon         db      ': ', 0
t_eol           db      10, 0
w_procedure     db      'PROCEDURE', 0
w_proc          db      'PROC', 0
e_procedure     db      'A procedure starts with the word PROCEDURE.', 0

; Variables and buffers, at the very end: they take no room in the file, and
; the loader clears them.
screen_data
align 8
EnterHandle     dq      ?
EnterUsed       dq      ?
GroupCount      dq      ?
Group           rq      GROUP_MAX
Kinds           dq      ?
CheckOnly       db      ?
Trace           db      ?
align 16
Val1:           rb      V_SIZE
Val2:           rb      V_SIZE
Info:           rb      FI_SIZE
MemInfo         rq      6
FirstPath       rb      PATH_SIZE
RunPath         rb      PATH_SIZE
PathA           rb      PATH_SIZE
PathB           rb      PATH_SIZE
EnterPath       rb      PATH_SIZE
InLib           rb      PATH_SIZE
InVol           rb      PATH_SIZE
RunLib          rb      PATH_SIZE
RunVol          rb      PATH_SIZE
OpName          rb      PATH_SIZE
OpLib           rb      PATH_SIZE
OpVol           rb      PATH_SIZE
NewVol          rb      PATH_SIZE
ComLine:        rb      LINE_MAX + 16
FailText        rb      V_MAX + 8
CmdLine:        rb      V_MAX + 1024
Arg             rb      LINE_MAX + 1
NumBuf          rb      48
align 8
ScratchVar:     rb      R_SIZE
Reader:         rb      RD_SIZE
FormItems       rb      ITEMS_MAX * I_SIZE
FormCenter      rb      LINES_MAX
FormText        rb      FORM_TEXT
