; ===========================================================================
; SP-DOS - command\batch.asm
;
; Chapter 19: batch files.
;
; A batch file is a text file of commands, NAME.BAT, run one line at a time
; as if each were typed. Type its name (COMMAND looks for NAME.SPX, then
; NAME.BAT), or use EXEC. Words after its name are its parameters: %1 is
; the first, %2 the second, up to %9, and %0 is the batch file's own name.
;
; The whole file is read into memory when it starts. That makes GOTO easy
; (look for the label from the top) and keeps no file open while the
; commands run. Batch files can CALL other batch files, so each running
; one has a frame: its text, where it's up to, and its parameters.
;
;   batch_start     load a batch file and make it the one running
;   batch_line      the next line of the running batch file
;   batch_end       stop the running batch file
;   batch_arg       %0 to %9
;   CALL, EXEC, EXIT, GOTO, IF, PAUSE, REM, SHIFT, and ECHO ON / ECHO OFF
; ===========================================================================

BATCH_MAX       = 8                     ; batch files inside batch files
BATCH_SIZE_MAX  = 1024 * 1024           ; the biggest batch file

; One frame per running batch file.
BF.Text         = 0                     ; the file, in memory (ends in 0)
BF.Size         = 8                     ; its length
BF.Pos          = 16                    ; where the next line starts
BF.Shift        = 24                    ; how many times SHIFT was used
BF.Argc         = 32                    ; how many parameters, %0 included
BF.Words        = 40                    ; the parameters' text (320 bytes:
                                        ; a line's words and their 0s fit)
BF.Argv         = 360                   ; a pointer to each ((ARG_MAX + 1) * 8)
BF.Name         = 360 + (ARG_MAX + 1) * 8       ; %0: the name (256 bytes)
BF_SIZE         = BF.Name + 256

section '.text' code executable readable

; ---------------------------------------------------------------------------
; batch_frame: RAX = the running batch file's frame. (Only call it when
; BatchDepth isn't 0.)
; ---------------------------------------------------------------------------
batch_frame:
        mov     rax, [BatchDepth]
        dec     rax
        imul    rax, rax, BF_SIZE
        lea     rdx, [BatchFrames]
        add     rax, rdx
        ret

; @book-begin start
; ---------------------------------------------------------------------------
; batch_start: start a batch file.
;   RCX = its pathname, RDX = its parameters (the rest of the line)
;   R8  = 1 to run it inside the one running now (CALL), 0 to run it
;         instead of it (typing a batch file's name in a batch file)
;   Carry set with an error code if it can't be read.
; ---------------------------------------------------------------------------
batch_start:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        sub     rsp, 32
        mov     rsi, rcx                ; RSI = the name
        mov     rdi, rdx                ; RDI = the parameters
        mov     r12, r8                 ; R12 = 1 for CALL

        ; Read the whole file into a block of memory, with a 0 on the end.
        dos     DOS_FILEINFO, rsi, addr BatInfo
        jc      .fail
        test    qword [BatInfo + FI.Attr], FILE_DIRECTORY
        jz      .file
        mov     eax, ERR_IS_FOLDER
        jmp     .fail
.file:
        mov     r13, qword [BatInfo + FI.Size]  ; R13 = its size
        cmp     r13, BATCH_SIZE_MAX
        jbe     .size_ok
        mov     eax, ERR_NO_MEMORY
        jmp     .fail
.size_ok:
        lea     rcx, [r13 + 1]
        dos     DOS_ALLOC, rcx
        jc      .fail
        mov     rbx, rax                ; RBX = the text
        dos     DOS_OPEN, rsi, OPEN_READ
        jc      .free_fail
        mov     [BatHandle], rax
        dos     DOS_READ, rax, rbx, r13
        jc      .close_fail
        mov     r13, rax
        mov     byte [rbx + r13], 0
        dos     DOS_CLOSE, [BatHandle]

        ; Typed in a batch file without CALL, it takes the running one's
        ; place (as in MS-DOS): that one stops first.
        test    r12, r12
        jnz     .push
        cmp     qword [BatchDepth], 0
        je      .push
        call    batch_end
.push:
        cmp     qword [BatchDepth], BATCH_MAX
        jb      .room
        mov     eax, ERR_TOO_DEEP
        jmp     .free_fail
.room:
        inc     qword [BatchDepth]
        call    batch_frame
        mov     r12, rax                ; R12 = the new frame
        mov     [r12 + BF.Text], rbx
        mov     [r12 + BF.Size], r13
        mov     qword [r12 + BF.Pos], 0
        mov     qword [r12 + BF.Shift], 0

        ; %0 is the name; %1 onward are the words of the parameters.
        lea     rcx, [r12 + BF.Name]
        mov     rdx, rsi
        call    str_copy
        lea     rax, [r12 + BF.Name]
        mov     [r12 + BF.Argv], rax
        mov     ebx, 1                  ; RBX = parameters so far
        lea     r13, [r12 + BF.Words]   ; R13 = where the next one's text goes
        test    rdi, rdi
        jz      .counted
.param:
        cmp     ebx, ARG_MAX
        jae     .counted
        lea     rax, [r12 + BF.Words + 320 - 2]
        cmp     r13, rax
        jae     .counted                ; (no room for more)
        mov     rcx, rdi
        mov     rdx, r13
        call    next_word
        jc      .counted
        mov     rdi, rax
        mov     [r12 + BF.Argv + rbx * 8], r13
        inc     ebx
        mov     rcx, r13
        call    str_len
        lea     r13, [r13 + rax + 1]
        jmp     .param
.counted:
        mov     [r12 + BF.Argc], rbx
        clc
        jmp     .out

.close_fail:
        mov     r12, rax
        dos     DOS_CLOSE, [BatHandle]
        mov     rax, r12
.free_fail:
        mov     r12, rax
        dos     DOS_FREE, rbx
        mov     rax, r12
.fail:
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; batch_end: stop the running batch file (the one that CALLed it, if any,
; carries on).
; ---------------------------------------------------------------------------
batch_end:
        sub     rsp, 40
        cmp     qword [BatchDepth], 0
        je      .out
        call    batch_frame
        dos     DOS_FREE, [rax + BF.Text]
        dec     qword [BatchDepth]
.out:
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; batch_stop_all: stop every running batch file.
; ---------------------------------------------------------------------------
batch_stop_all:
        sub     rsp, 40
.next:
        cmp     qword [BatchDepth], 0
        je      .out
        call    batch_end
        jmp     .next
.out:
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; batch_check_stop: if Esc has been pressed, stop every batch file. Called
; before each line, so even a batch file that loops for ever can be
; stopped. Any other key is left waiting, for whatever reads keys next.
; ---------------------------------------------------------------------------
batch_check_stop:
        sub     rsp, 40
        dos     DOS_KEYPEEK
        jc      .out                    ; no key
        shr     eax, 16
        cmp     eax, BAT_SCAN_ESC
        jne     .out                    ; not Esc: leave it
        dos     DOS_GETKEY              ; take the Esc
        dos     DOS_EPUTS, addr t_stopped
        call    batch_stop_all
.out:
        add     rsp, 40
        ret

; @book-begin line
; ---------------------------------------------------------------------------
; batch_line: RCX = a buffer (LINE_MAX + 1). Copies the running batch
; file's next line there. When a batch file runs out of lines it stops,
; and the one that CALLed it (if any) carries on.
;   Returns RAX = the line's length; carry set if no batch file is left.
; ---------------------------------------------------------------------------
batch_line:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rdi, rcx
.again:
        cmp     qword [BatchDepth], 0
        je      .none
        call    batch_frame
        mov     rbx, rax                ; RBX = the frame
        mov     rax, [rbx + BF.Pos]
        cmp     rax, [rbx + BF.Size]
        jb      .copy
        call    batch_end               ; this one has finished
        jmp     .again
.copy:
        mov     rsi, [rbx + BF.Text]
        xor     ecx, ecx                ; RCX = characters copied
.char:
        cmp     rax, [rbx + BF.Size]
        jae     .done
        mov     dl, [rsi + rax]
        inc     rax
        cmp     dl, 10                  ; a line feed ends the line
        je      .done
        cmp     dl, 13                  ; carriage returns are dropped
        je      .char
        cmp     ecx, LINE_MAX
        jae     .char                   ; (too long: the rest is dropped)
        mov     [rdi + rcx], dl
        inc     ecx
        jmp     .char
.done:
        mov     [rbx + BF.Pos], rax
        mov     byte [rdi + rcx], 0
        mov     eax, ecx
        clc
        jmp     .out
.none:
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; batch_arg: RCX = 0 to 9. Returns RAX = that parameter of the running
; batch file (counting SHIFTs), or an empty string if there isn't one.
; ---------------------------------------------------------------------------
batch_arg:
        lea     rax, [t_noparam]
        cmp     qword [BatchDepth], 0
        je      .out
        push    rcx
        call    batch_frame
        pop     rcx
        add     rcx, [rax + BF.Shift]
        cmp     rcx, [rax + BF.Argc]
        jae     .empty
        mov     rax, [rax + BF.Argv + rcx * 8]
        ret
.empty:
        lea     rax, [t_noparam]
.out:
        ret

; ---------------------------------------------------------------------------
; next_word: RCX = where we are in a line, RDX = a buffer (LINE_MAX + 1).
; Copies the next word there (a word in quotes may hold spaces; the quotes
; are left out). Returns RAX = where the word ended; carry set if there
; were no more words.
; ---------------------------------------------------------------------------
next_word:
        mov     rax, rcx
        xor     r8d, r8d
.skip:
        cmp     byte [rax], ' '
        jne     .start
        inc     rax
        jmp     .skip
.start:
        cmp     byte [rax], 0
        je      .none
        cmp     byte [rax], '"'
        je      .quoted
.plain:
        mov     cl, [rax]
        test    cl, cl
        jz      .done
        cmp     cl, ' '
        je      .done
        call    .store
        jmp     .plain
.quoted:
        inc     rax
.in_quotes:
        mov     cl, [rax]
        test    cl, cl
        jz      .done
        inc     rax
        cmp     cl, '"'
        je      .done
        dec     rax
        call    .store
        jmp     .in_quotes
.done:
        mov     byte [rdx + r8], 0
        clc
        ret
.none:
        mov     byte [rdx], 0
        stc
        ret
.store:
        cmp     r8, LINE_MAX
        jae     .full
        mov     [rdx + r8], cl
        inc     r8
.full:
        inc     rax
        ret

; skip_word: RCX = a line. Returns RAX = what follows its first word (and
; the spaces after it).
skip_word:
        push    rcx
        sub     rsp, 32
        lea     rdx, [SkipBuf]
        call    next_word
        add     rsp, 32
        pop     rcx
        mov     rcx, rax
        call    str_skip_spaces
        ret

; ---------------------------------------------------------------------------
; The commands. Each gets RCX = how many words, RDX = the words, R8 = the
; rest of the line after the command's name.
; ---------------------------------------------------------------------------

; REM [anything]: a remark; does nothing.
cmd_rem:
        ret

; SHIFT: %1 becomes %0, %2 becomes %1, and so on (to reach more than nine).
cmd_shift:
        sub     rsp, 40
        cmp     qword [BatchDepth], 0
        je      .not_batch
        call    batch_frame
        inc     qword [rax + BF.Shift]
        jmp     .out
.not_batch:
        dos     DOS_EPUTS, addr t_onlybatch
.out:
        add     rsp, 40
        ret

; @book-begin goto
; ---------------------------------------------------------------------------
; GOTO label: carry on from the line after ":label". The search always
; starts from the top of the file, so GOTO can jump back as well as on.
; ---------------------------------------------------------------------------
cmd_goto:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        cmp     qword [BatchDepth], 0
        je      .not_batch
        cmp     rcx, 2
        jb      .no_label
        mov     rdi, [rdx + 8]          ; RDI = the label asked for
        cmp     byte [rdi], ':'
        jne     .named
        inc     rdi                     ; (GOTO :NAME is allowed too)
.named:
        call    batch_frame
        mov     rbx, rax                ; RBX = the frame
        mov     rsi, [rbx + BF.Text]    ; RSI = a line's start
.line:
        mov     r12, rsi
.blank:
        mov     al, [r12]
        cmp     al, ' '                 ; skip spaces at the line's start
        jne     .first
        inc     r12
        jmp     .blank
.first:
        cmp     al, ':'
        jne     .next_line
        lea     rcx, [r12 + 1]
        mov     rdx, rdi
        call    label_match
        jnc     .found
.next_line:
        mov     al, [rsi]               ; on to the next line
        test    al, al
        jz      .missing
        inc     rsi
        cmp     al, 10
        jne     .next_line
        jmp     .line
.found:
        mov     rax, rsi                ; the line after the label's
.to_end:
        mov     cl, [rax]
        test    cl, cl
        jz      .there
        inc     rax
        cmp     cl, 10
        jne     .to_end
.there:
        sub     rax, [rbx + BF.Text]
        mov     [rbx + BF.Pos], rax
        jmp     .out
.missing:
        dos     DOS_EPUTS, addr t_nolabel
        dos     DOS_EPUTS, rdi
        dos     DOS_EPUTS, addr t_eol
        call    batch_end               ; (MS-DOS stopped the batch file too)
        jmp     .out
.no_label:
        dos     DOS_EPUTS, addr t_needlabel
        jmp     .out
.not_batch:
        dos     DOS_EPUTS, addr t_onlybatch
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; label_match: RCX = the text after a ':', RDX = a label. Carry clear if
; they're the same name (any case), ending at a space or the line's end.
label_match:
        push    rbx
        mov     r8, rcx
        mov     r9, rdx
.next:
        mov     cl, [r9]
        test    cl, cl
        jz      .label_end
        call    char_upper
        mov     bl, al
        mov     cl, [r8]
        call    char_upper
        cmp     al, bl
        jne     .no
        inc     r8
        inc     r9
        jmp     .next
.label_end:
        mov     al, [r8]                ; the text's name must end here too
        cmp     al, ' '
        je      .yes
        cmp     al, 13
        je      .yes
        cmp     al, 10
        je      .yes
        test    al, al
        jz      .yes
.no:
        pop     rbx
        stc
        ret
.yes:
        pop     rbx
        clc
        ret
; @book-end

; @book-begin if
; ---------------------------------------------------------------------------
; IF [NOT] EXIST name command
; IF [NOT] RESULT number command
; IF [NOT] text1==text2 command
;   Run the command only if the condition is true (or, with NOT, false).
;   RESULT is the exit code of the last program that was run; text1==text2
;   compares exactly, so IF "%1"=="" checks for a missing parameter.
; ---------------------------------------------------------------------------
cmd_if:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        sub     rsp, 40
        mov     rsi, r8                 ; RSI = where we are in the line
        xor     ebx, ebx                ; BL = 1 for NOT
        mov     rcx, rsi
        lea     rdx, [IfWord]
        call    next_word
        jc      .bad
        mov     rdi, rax                ; RDI = after the first word
        lea     rcx, [IfWord]
        lea     rdx, [w_not]
        call    str_compare
        test    eax, eax
        jnz     .condition
        mov     bl, 1                   ; NOT: on to the next word
        mov     rsi, rdi
        mov     rcx, rsi
        lea     rdx, [IfWord]
        call    next_word
        jc      .bad
        mov     rdi, rax
.condition:
        mov     r12, rsi                ; R12 = the condition's start
        mov     rsi, rdi                ; RSI = after its first word
        lea     rcx, [IfWord]
        lea     rdx, [w_exist]
        call    str_compare
        test    eax, eax
        jz      .exist
        lea     rcx, [IfWord]
        lea     rdx, [w_result]
        call    str_compare
        test    eax, eax
        jz      .result

        ; text1==text2 (either side may be next to the ==, or not)
        mov     rcx, r12
        call    str_skip_spaces
        mov     rsi, rax
        lea     rdi, [IfWord]
        call    .take_text
        cmp     word [rsi], '=='
        jne     .bad
        add     rsi, 2
        mov     rcx, rsi
        call    str_skip_spaces
        mov     rsi, rax
        mov     byte [rdi], 0
        lea     rdi, [IfOther]
        call    .take_text
        mov     byte [rdi], 0
        lea     rcx, [IfWord]           ; the same, exactly?
        lea     rdx, [IfOther]
.same:
        mov     al, [rcx]
        cmp     al, [rdx]
        jne     .false
        inc     rcx
        inc     rdx
        test    al, al
        jnz     .same
        jmp     .true

.exist:
        mov     rcx, rsi                ; EXIST name: is it there?
        lea     rdx, [IfOther]
        call    next_word
        jc      .bad
        mov     rsi, rax
        dos     DOS_FILEINFO, addr IfOther, addr IfInfo
        jc      .false
        jmp     .true
.result:
        mov     rcx, rsi                ; RESULT number: the last exit code?
        lea     rdx, [IfOther]
        call    next_word
        jc      .bad
        mov     rsi, rax
        lea     rcx, [IfOther]
        call    str_to_num
        jc      .bad
        cmp     rax, [LastResult]
        jne     .false
.true:
        xor     bl, 1                   ; true, unless NOT
.false:
        test    bl, bl                  ; BL = 1 now means "run it"
        jz      .out
        mov     rcx, rsi                ; the command after the condition
        call    str_skip_spaces
        cmp     byte [rax], 0
        je      .bad
        mov     rcx, rax
        call    cmd_dispatch
        jmp     .out
.bad:
        dos     DOS_EPUTS, addr t_badif
.out:
        add     rsp, 40
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; .take_text: copy from RSI to RDI up to a space, the end, or "==";
; then skip spaces.
.take_text:
        mov     al, [rsi]
        test    al, al
        jz      .taken
        cmp     al, ' '
        je      .taken
        cmp     word [rsi], '=='
        je      .taken
        mov     [rdi], al
        inc     rsi
        inc     rdi
        jmp     .take_text
.taken:
        cmp     byte [rsi], ' '
        jne     .text_done
        inc     rsi
        jmp     .taken
.text_done:
        ret
; @book-end

; ---------------------------------------------------------------------------
; CALL name [parameters]: run a batch file and come back to this one
; afterwards. (Anything else is simply run, as if CALL weren't there.)
; ---------------------------------------------------------------------------
cmd_call:
        push    rbx
        sub     rsp, 32
        cmp     rcx, 2
        jb      .out
        mov     rbx, r8
        mov     rcx, r8
        call    skip_word               ; RAX = the parameters
        mov     byte [BatchNest], 1
        mov     rcx, [Argv + 8]
        mov     rdx, rax
        call    cmd_program
        mov     byte [BatchNest], 0
        jnc     .out
        mov     rcx, rbx                ; not a program or batch file:
        call    cmd_dispatch            ; just run it
.out:
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; EXEC name [parameters]: run a text file of commands. The name is used as
; it is; if there's no such file and it has no extension, NAME.BAT.
; ---------------------------------------------------------------------------
cmd_exec:
        push    rbx
        push    rsi
        sub     rsp, 40
        cmp     rcx, 2
        jae     .go
        lea     rcx, [n_exec]
        call    need_name
        jmp     .out
.go:
        mov     rsi, [rdx + 8]          ; RSI = the name
        mov     rcx, r8
        call    skip_word
        mov     rbx, rax                ; RBX = the parameters
        mov     rcx, rsi
        mov     rdx, rbx
        xor     r8d, r8d
        call    batch_start
        jnc     .out
        cmp     eax, ERR_NOT_FOUND
        jne     .error
        lea     rcx, [ExecName]         ; try NAME.BAT
        mov     rdx, rsi
        call    str_copy
        lea     rcx, [ExecName]
        xor     edx, edx                ; RDX = 1 once a . is seen in the
.dot:                                   ; last name
        mov     al, [rcx]
        test    al, al
        jz      .ends
        inc     rcx
        cmp     al, '/'
        jne     .not_slash
        xor     edx, edx
.not_slash:
        cmp     al, '.'
        jne     .dot
        mov     edx, 1
        jmp     .dot
.ends:
        test    edx, edx
        jnz     .not_found              ; it had an extension
        lea     rdx, [w_bat]
        call    str_copy
        lea     rcx, [ExecName]
        mov     rdx, rbx
        xor     r8d, r8d
        call    batch_start
        jnc     .out
        jmp     .error
.not_found:
        mov     eax, ERR_NOT_FOUND
.error:
        mov     rcx, rax
        mov     rdx, rsi
        call    cmd_error
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; EXIT [number]: in a batch file, stop it (the number becomes RESULT). At
; the prompt, leave COMMAND: a COMMAND started from another program goes
; back to it; the first COMMAND is simply started again by SP-DOS.
; ---------------------------------------------------------------------------
cmd_exit:
        push    rbx
        sub     rsp, 32
        xor     ebx, ebx                ; RBX = the exit code
        cmp     rcx, 2
        jb      .code
        mov     rcx, [rdx + 8]
        call    str_to_num
        jc      .code
        mov     rbx, rax
.code:
        cmp     qword [BatchDepth], 0
        je      .leave
        mov     [LastResult], rbx
        call    batch_end
        jmp     .out
.leave:
        dos     DOS_EXIT, rbx           ; (doesn't come back)
.out:
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; PAUSE: wait for a key. Esc stops the batch files.
; ---------------------------------------------------------------------------
cmd_pause:
        push    rbx
        sub     rsp, 32
        dos     DOS_PUTS, addr t_pause
        dos     DOS_GETKEY
        mov     rbx, rax
        dos     DOS_PUTC, 10
        shr     ebx, 16
        cmp     ebx, BAT_SCAN_ESC
        jne     .out
        call    batch_stop_all
.out:
        add     rsp, 32
        pop     rbx
        ret

BAT_SCAN_ESC    = 0x17

section '.data' data readable writeable

BatchDepth      dq      0               ; batch files running (0 = none)
BatchNest       db      0               ; 1 while CALL looks for a file
EchoOn          db      0               ; ECHO ON: show each line first
BatHandle       dq      0
BatInfo         rb      FI_SIZE
IfInfo          rb      FI_SIZE
IfWord          rb      LINE_MAX + 1
IfOther         rb      LINE_MAX + 1
SkipBuf         rb      LINE_MAX + 1
ExecName        rb      PATH_MAX + 8
BatchFrames     rb      BATCH_MAX * BF_SIZE

t_noparam         db      0
w_not           db      'NOT', 0
w_exist         db      'EXIST', 0
w_result        db      'RESULT', 0
w_bat           db      '.BAT', 0
t_onlybatch     db      'That works only in a batch file.', 10, 0
t_needlabel     db      'GOTO needs a label: GOTO NAME, and a line :NAME.', 10, 0
t_nolabel       db      'Label not found: ', 0
t_badif         db      'IF needs EXIST name, RESULT number or text==text,', 10
                db      'then a command. Type IF -? for help.', 10, 0
t_stopped       db      'Batch file stopped.', 10, 0
t_pause         db      'Press a key to go on (Esc stops the batch file) . . .', 0
