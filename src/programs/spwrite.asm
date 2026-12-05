; ===========================================================================
; SP-DOS - programs\spwrite.asm
;
; SPWRITE: SP-Write for SP-DOS, a manuscript editor.
;
;   SPWRITE file            write or change a manuscript
;   SPWRITE -V file         read one, formatted
;   SPWRITE -T file         the same as plain text, to standard output
;   SPWRITE -C file         check it and list its problems
;   SPWRITE -E file [out]   export it for Adobe InDesign (an .ICML file)
;   SPWRITE -S file [out]   export the words alone, as straight text (.TXT)
;
; A manuscript is plain text with short commands at the start of a line that
; say what the line is: .H1 for a heading, .BL for a bulleted item, nothing
; for an ordinary paragraph. It's the same format SP-Write for Windows uses,
; and a file can go back and forth between the two.
;
; Every line is one paragraph, as long as it likes: the screen wraps it at
; the spaces. A margin on the left shows each paragraph's number and style.
;
; The program is in several files, in the folder spwrite:
;
;   common.asm      memory that grows, characters, reading and writing files
;   commands.asm    the dot commands, and stylesheets
;   parse.asm       reading the markup
;   format.asm      the formatted view
;   icml.asm        the InDesign export
;   screen.asm      drawing
;   editor.asm      keys, and changing the text
;
; spwrite\README.md says how they fit together.
; ===========================================================================

include 'program.inc'

        program main

K_UP            = 0x01                  ; scan codes
K_DOWN          = 0x02
K_RIGHT         = 0x03
K_LEFT          = 0x04
K_HOME          = 0x05
K_END           = 0x06
K_DELETE        = 0x08
K_PAGE_UP       = 0x09
K_PAGE_DOWN     = 0x0A
K_F1            = 0x0B
K_F2            = 0x0C
K_F3            = 0x0D
K_F4            = 0x0E
K_F5            = 0x0F
K_F6            = 0x10
K_F7            = 0x11
K_F8            = 0x12
K_ESC           = 0x17

include 'spwrite\common.asm'

; ---------------------------------------------------------------------------
; main: what does the command line ask for?
; ---------------------------------------------------------------------------
main:
        keep    rbx, rsi, rdi, r12
        mov     rsi, rcx
        lea     rcx, [OwnPath]
        call    str_copy
        xor     ebx, ebx                ; RBX = the option's letter, or 0
.word:
        mov     rcx, rsi
        lea     rdx, [Arg]
        call    arg_next
        jc      .words_done
        mov     rsi, rax
        lea     rcx, [Arg]
        call    arg_option
        jc      .name
        cmp     al, '?'
        je      .help
        cmp     al, 'V'
        je      .option
        cmp     al, 'T'
        je      .option
        cmp     al, 'C'
        je      .option
        cmp     al, 'E'
        je      .option
        cmp     al, 'S'
        je      .option
        lea     rcx, [Arg]
        call    bad_option
        jmp     .bad
.option:
        movzx   ebx, al
        jmp     .word
.name:
        lea     rcx, [FileName]
        cmp     byte [rcx], 0
        je      .store
        lea     rcx, [OutName]
        cmp     byte [rcx], 0
        jne     .usage
        cmp     bl, 'E'                 ; (only an export has two names)
        je      .store
        cmp     bl, 'S'
        jne     .usage
.store:
        lea     rdx, [Arg]
        call    str_copy
        jmp     .word
.words_done:
        cmp     byte [FileName], 0
        je      .usage
        dos     DOS_SCREEN
        cmp     rax, COLS_MAX
        jbe     .cols
        mov     eax, COLS_MAX
.cols:
        mov     [Cols], rax
        cmp     rdx, ROWS_MAX
        jbe     .rows
        mov     edx, ROWS_MAX
.rows:
        dec     rdx                     ; the bottom row is the status bar
        mov     [Rows], rdx
        call    load_file
        jc      .error
        cmp     bl, 'T'
        je      .text
        cmp     bl, 'C'
        je      .check
        cmp     bl, 'E'
        je      .export
        cmp     bl, 'S'
        je      .export
        dos     DOS_ISCONSOLE, STDOUT   ; the rest needs the screen
        test    eax, eax
        jnz     .screen
        dos     DOS_EPUTS, addr t_noscreen
        jmp     .bad
.screen:
        cmp     bl, 'V'
        je      .view
        call    edit
        jmp     .screen_done
.view:
        cmp     byte [NewFile], 0
        jne     .not_there
        call    parse
        mov     qword [ViewLine], 0
        call    view
.screen_done:
        dos     DOS_COLOR, 0x07
        dos     DOS_CLEAR
        xor     eax, eax
        jmp     .out

; --- SPWRITE -T ---------------------------------------------------------------
.text:
        cmp     byte [NewFile], 0
        jne     .not_there
        call    parse
        cmp     byte [DocBad], 0
        jne     .no_memory
        dos     DOS_ISCONSOLE, STDOUT
        mov     ecx, 78                 ; a good width for a file...
        test    eax, eax
        jz      .text_width
        mov     rcx, [Cols]             ; ...or the screen's
        dec     rcx
.text_width:
        call    render
        jc      .no_memory
        mov     ecx, STDOUT
        call    out_open
        call    write_lines
        jc      .error
        xor     eax, eax
        jmp     .out

; --- SPWRITE -C and -E -----------------------------------------------------------
.check:
        cmp     byte [NewFile], 0
        jne     .not_there
        call    parse
        call    list_problems
        mov     r12, rax
        mov     rcx, [Problems]
        call    say_problems
        dos     DOS_PUTS, addr MsgBuf
        dos     DOS_PUTC, 10
        mov     rax, r12
        jmp     .out
.export:
        cmp     byte [NewFile], 0
        jne     .not_there
        cmp     byte [OutName], 0
        jne     .export_to
        mov     ecx, ebx
        call    export_name
.export_to:
        mov     ecx, ebx
        call    export_file
        jc      .export_error
        call    list_problems
        mov     r12, rax
        dos     DOS_PUTS, addr t_wrote
        dos     DOS_PUTS, addr OutName
        dos     DOS_PUTC, 10
        mov     rax, r12
        jmp     .out
.export_error:
        mov     ecx, eax
        lea     rdx, [OutName]
        call    show_error
        jmp     .bad

.help:
        dos     DOS_PUTS, addr t_help
        dos     DOS_PUTS, addr t_keys
        xor     eax, eax
        jmp     .out
.usage:
        dos     DOS_EPUTS, addr t_help
        jmp     .bad
.not_there:
        mov     eax, ERR_NOT_FOUND
        jmp     .error
.no_memory:
        mov     eax, ERR_NO_MEMORY
.error:
        mov     ecx, eax
        lea     rdx, [FileName]
        call    show_error
.bad:
        mov     eax, 2
.out:
        give    rbx, rsi, rdi, r12
        ret

; list_problems: print them all: "Line 12: unknown command .XYZ". Returns
; RAX = 1 if there were any, otherwise 0.
list_problems:
        keep    rbx, rsi
        xor     ebx, ebx
.next:
        cmp     rbx, [LineCount]
        jae     .done
        mov     rsi, rbx
        shl     rsi, 5
        add     rsi, [Lines + VEC.Ptr]
        inc     rbx
        cmp     qword [rsi + LI.Error], 0
        je      .next
        dos     DOS_PUTS, addr t_line
        dos     DOS_PUTDEC, rbx, 0
        dos     DOS_PUTS, addr t_colon
        dos     DOS_PUTS, [rsi + LI.Error]
        dos     DOS_PUTC, 10
        jmp     .next
.done:
        xor     eax, eax
        cmp     qword [Problems], 0
        setne   al
        give    rbx, rsi
        ret

; say_problems: RCX = how many problems. Puts "2 problems" and so on in MsgBuf.
say_problems:
        keep    rbx
        mov     rbx, rcx
        test    rcx, rcx
        jz      .none
        lea     rdx, [MsgBuf]
        xor     r8d, r8d
        call    num_to_dec
        lea     rcx, [MsgBuf]
        add     rcx, rax
        lea     rdx, [t_problem]
        cmp     rbx, 1
        je      .copy
        lea     rdx, [t_problems]
        jmp     .copy
.none:
        lea     rcx, [MsgBuf]
        lea     rdx, [t_no_problems]
.copy:
        call    str_copy
        give    rbx
        ret

; export_file: write OutName. CL = 'E' for InDesign, 'S' for straight text.
; Carry set, with the error code in RAX, if it can't.
export_file:
        keep    rbx
        mov     ebx, ecx
        lea     rcx, [OutName]
        lea     rdx, [FileName]
        call    str_compare
        test    eax, eax
        jz      .itself                 ; (a manuscript may be a .TXT file)
        lea     rcx, [OutName]
        cmp     bl, 'S'
        je      .text
        call    export_icml
        jmp     .out
.text:
        call    export_text
        jmp     .out
.itself:
        mov     eax, ERR_EXISTS
        stc
.out:
        give    rbx
        ret

; export_name: the manuscript's pathname with .ICML as its type, or .TXT if
; CL is 'S' -> OutName.
export_name:
        keep    rbx
        mov     ebx, ecx
        lea     rcx, [OutName]
        lea     rdx, [FileName]
        call    str_copy
        lea     rcx, [OutName]
        call    name_part
        mov     rcx, rax
        call    stem_end
        lea     rcx, [OutName + LINE_MAX - 5]
        cmp     rax, rcx
        jbe     .fits
        mov     rax, rcx
.fits:
        cmp     bl, 'S'
        je      .text
        mov     dword [rax], '.icm'
        mov     word [rax + 4], 'l'
        jmp     .out
.text:
        mov     dword [rax], '.txt'
        mov     byte [rax + 4], 0
.out:
        give    rbx
        ret

; ---------------------------------------------------------------------------
; load_file: read FileName into Buf. A name with no type gets .SPW if there's
; no file without one. A file that isn't there is a new one (NewFile = 1).
; Carry set, with the error code in RAX, if it can't be read.
; ---------------------------------------------------------------------------
load_file:
        keep    rbx, rsi, rdi, r12
        mov     byte [SawCr], 0
        lea     rcx, [FileName]
        call    read_whole
        jnc     .read
        cmp     eax, ERR_NOT_FOUND
        jne     .fail
        lea     rcx, [FileName]
        call    name_part
        mov     rcx, rax
        mov     rsi, rax
        call    stem_end
        cmp     byte [rax], 0
        jne     .new                    ; (it has a type)
        lea     rcx, [FileName + LINE_MAX - 4]
        cmp     rax, rcx
        ja      .new
        mov     dword [rax], '.spw'
        mov     byte [rax + 4], 0
        lea     rcx, [FileName]
        call    read_whole
        jnc     .read
        cmp     eax, ERR_NOT_FOUND
        jne     .fail
.new:
        mov     byte [NewFile], 1
        mov     byte [SawCr], 1
        xor     esi, esi
        xor     edi, edi
        jmp     .room
.read:
        mov     rsi, rax                ; RSI = the file's bytes
        mov     rcx, rax
        call    to_text
        mov     rdi, rax                ; RDI = how many characters
.room:
        lea     rbx, [rdi + 65536]
        dos     DOS_ALLOC, rbx
        jc      .fail
        mov     [Buf], rax
        mov     [Cap], rbx
        mov     [Len], rdi
        mov     rcx, rdi
        mov     rdi, rax
        mov     r12, rsi
        test    rsi, rsi
        jz      .ok
        rep     movsb
        dos     DOS_FREE, r12
.ok:
        clc
        jmp     .out
.fail:
        stc
.out:
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; save_file: write the text to FileName, as UTF-8. Sets the message; carry
; set if it couldn't be written.
; ---------------------------------------------------------------------------
save_file:
        keep    rbx, rsi, rdi
        cmp     byte [TooOdd], 0        ; (some of its characters were lost)
        jne     .not_this
        dos     DOS_CREATE, addr FileName
        jc      .error
        mov     rbx, rax
        mov     rcx, rax
        call    out_open
        mov     rsi, [Buf]
        mov     rdi, rsi
        add     rdi, [Len]
.next:
        cmp     rsi, rdi
        jae     .done
        mov     al, [rsi]
        inc     rsi
        cmp     al, 10
        jne     .char
        cmp     byte [SawCr], 0         ; lines end as they did in the file
        je      .char
        mov     al, 13
        call    out_byte
        mov     al, 10
.char:
        call    out_char
        jmp     .next
.done:
        call    out_flush
        sbb     rdi, rdi
        mov     rsi, rax
        dos     DOS_CLOSE, rbx
        mov     rax, rsi
        test    rdi, rdi
        jnz     .error
        mov     byte [Modified], 0
        mov     byte [NewFile], 0
        lea     rax, [t_saved]
        mov     [Msg], rax
        clc
        jmp     .out
.not_this:
        lea     rax, [t_odd]
        mov     [Msg], rax
        stc
        jmp     .out
.error:
        dos     DOS_ERRMSG, rax
        mov     [Msg], rax
        stc
.out:
        give    rbx, rsi, rdi
        ret

t_help  db      'SPWRITE file            write or change a manuscript (.SPW)', 10
        db      'SPWRITE -V file         read one, formatted', 10
        db      'SPWRITE -T file         the same as plain text, to standard output', 10
        db      'SPWRITE -C file         check it and list its problems', 10
        db      'SPWRITE -E file [out]   export it for Adobe InDesign (.ICML)', 10
        db      'SPWRITE -S file [out]   export the words alone, as straight text (.TXT)', 10, 0
t_noscreen db   'SPWRITE needs the screen: its output can''t be redirected.', 10, 0
t_wrote db      'Wrote ', 0
t_line  db      'Line ', 0
t_colon db      ': ', 0
t_problem       db ' problem', 0
t_problems      db ' problems', 0
t_no_problems   db 'No problems', 0
t_saved db      'Saved', 0
t_odd   db      'This has too many unusual characters for SPWRITE to change it', 0

include 'spwrite\commands.asm'
include 'spwrite\parse.asm'
include 'spwrite\format.asm'
include 'spwrite\icml.asm'
include 'spwrite\screen.asm'
include 'spwrite\editor.asm'
include 'lib\proglib.asm'
include '..\lib\string.asm'

; ---------------------------------------------------------------------------
; Variables and buffers: reserved at the very end, so they take no room in
; the file (the loader clears them).
; ---------------------------------------------------------------------------
align 8
Buf             dq ?                    ; the manuscript
Len             dq ?                    ; how many characters
Cap             dq ?                    ; the block's size
CatchRsp        dq ?                    ; where to go if memory runs out
CatchRip        dq ?
Ops             rq 3                    ; growing blocks (VEC)
Lines           rq 3
Attr            rq 3
TextOut         rq 3
Anchors         rq 3
Others          rq 3
Links           rq 3
Names           rq 3
Para            rq 3
Cells           rq 3
VLines          rq 3
VCells          rq 3
NoteOps         rq 3
CharStyles      rq 3
ParaStyles      rq 3
Topics          rq 3
UrlText         rq 3
UrlDests        rq 3
Hyperlinks      rq 3
Undo            rq 3
Killed          rq 3                    ; the paragraphs Ctrl-Y deleted
LineCount       dq ?
Problems        dq ?                    ; lines with something wrong
TextPos         dq ?                    ; where the next character of TextOut goes
RunOp           dq ?                    ; the run being built, or -1
CurLine         dq ?                    ; the LI record of the line being read
CurNumber       dq ?
WaitLine        dq ?
SheetLine       dq ?
SheetBlock      dq ?
SheetError      dq ?
ErrUsed         dq ?
CmdCount        dq ?
StyleBody       dq ?
StyleBold       dq ?
StyleItalic     dq ?
StyleBoldItalic dq ?
StyleCode       dq ?
StyleFootnote   dq ?
StyleTableHead  dq ?
LinkUrl         dq ?
OutHandle       dq ?
OutLen          dq ?
OutErr          dq ?
ExportFile      dq ?
IdCount         dq ?
AnchorCount     dq ?
FirstTopic      dq ?
TopicCount      dq ?
SlugStart       dq ?
RealInt         dq ?
VWidth          dq ?                    ; the formatted view
LastLook        dq ?
ItemNumber      dq ?
ViewLine        dq ?                    ; the manuscript line to start at
ViewTop         dq ?
Cols            dq ?                    ; the screen
Rows            dq ?                    ; rows of text (the screen less one)
Margin          dq ?                    ; how wide the margin is, or 0
Cur             dq ?                    ; the cursor, as a position in the text
Top             dq ?                    ; where the top row starts
Goal            dq ?                    ; the column Up and Down aim for
CurRow          dq ?
CurCol          dq ?
Msg             dq ?                    ; a message for the status bar, or 0
Group           dq ?                    ; the change being made (for undo)
StatusLen       dq ?
MenuTop         dq ?
MenuAt          dq ?
MenuCount       dq ?
OddCount        dd ?
OddChars        rd 32
VSource         dd ?
SawCr           db ?
TooOdd          db ?
DocBad          db ?
NoteDepth       db ?
PageBreak       db ?
FolderRead      db ?
SheetState      db ?                    ; 0 at first, 1 no stylesheet, 2 one
BaseColor       db ?
HasHead         db ?
NewFile         db ?
Modified        db ?
Changed         db ?                    ; the text has changed since parse
Typing          db ?                    ; the last key was an ordinary one
NoLog           db ?
Straight        db ?                    ; 1 = laying out straight text
BigMargin       db ?                    ; 1 = the margin is off
KeyChar         db ?
Mark            rb 32
NumBuf          rb 32
MsgBuf          rb LINE_MAX + 128
Arg             rb LINE_MAX + 1
FileName        rb LINE_MAX + 8
OutName         rb LINE_MAX + 8
OwnPath         rb PATH_MAX + 1
PathBuf         rb PATH_MAX + 8
NameBuf         rb NAME_MAX + 8
SheetName       rb NAME_MAX + 8
StyleBuf        rb NAME_MAX + 8
FindBuf         rb ASK_MAX + 8
SwapBuf         rb ASK_MAX + 8
AskBuf          rb ASK_MAX + 8
AskNumber       rb ASK_MAX + 8
FileRec         rb FI_SIZE
DirRec          rb DIRENT_SIZE
align 8
Cuts            rq CUTS_MAX
Frames          rb FRAME_SIZE * FRAME_MAX
ColWidth        rd CUTS_MAX + 2
ColDone         rb CUTS_MAX + 2
align 8
Shares          rq CUTS_MAX + 2
AnchorHash      rd HASH_SIZE
OtherHash       rd HASH_SIZE
MenuList        rq CMD_MAX
Cmds            rb CMD_SIZE * CMD_MAX
CmdText         rb DEFAULT_SIZE
RowBuf          rb COLS_MAX + 8
ErrText         rb ERR_ROOM
OutBuf          rb OUT_SIZE
NewCells        rw COLS_MAX * ROWS_MAX  ; the screen as it should be...
OldCells        rw COLS_MAX * ROWS_MAX  ; ...and as it is
