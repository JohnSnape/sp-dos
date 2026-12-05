; ===========================================================================
; SP-DOS - programs\basic.asm
;
; BASIC: SP Basic, a QBasic for SP-DOS.
;
;   BASIC PROGRAM [its command line]        run PROGRAM.BAS
;   BASIC -C PROGRAM                        only look for mistakes in it
;
; A program goes through three stages:
;
;   basic\lexer.asm     its text becomes tokens: words, numbers, operators
;   basic\compile.asm   the tokens become code, for a machine of our own
;   basic\vm.asm        the machine runs the code
;
; The compiler's other parts are in symbols.asm (names and variables),
; expr.asm (expressions), stmt.asm and stmt2.asm (statements) and words.asm
; (the words it knows). The machine's are in strings.asm, number.asm,
; output.asm (PRINT), page.asm (the screen), graphics.asm, input.asm (the
; keyboard), files.asm and sound.asm.
; ===========================================================================

include 'program.inc'

        program main

include 'lib\screen.asm'

include 'basic\common.asm'
include 'basic\strings.asm'
include 'basic\symbols.asm'
include 'basic\expr.asm'
include 'basic\words.asm'
include 'basic\lexer.asm'
include 'basic\compile.asm'
include 'basic\stmt.asm'
include 'basic\stmt2.asm'
include 'basic\vm.asm'
include 'basic\number.asm'
include 'basic\output.asm'
include 'basic\page.asm'
include 'basic\font.asm'
include 'mode\font.asm'
include 'basic\graphics.asm'
include 'basic\input.asm'
include 'basic\files.asm'
include 'basic\sound.asm'
include 'basic\editor.asm'

RECS_MAX        = 500                   ; TYPEs
STD_BUF         = 4096

; ---------------------------------------------------------------------------
; main
; ---------------------------------------------------------------------------
main:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
.word:
        mov     rcx, rsi
        lea     rdx, [ProgName]
        call    arg_next
        jc      .editor
        mov     rsi, rax
        lea     rcx, [ProgName]
        call    arg_option
        jc      .program
        cmp     al, 'E'
        jne     .not_edit
        mov     rcx, rsi
        lea     rdx, [ProgName]
        call    arg_next
        jnc     .editor_go
        jmp     .editor
.not_edit:
        cmp     al, 'T'
        jne     .not_text
        mov     byte [TextOnly], 1
        jmp     .word
.not_text:
        cmp     al, 'N'
        jne     .not_pause
        mov     byte [NoPause], 1
        jmp     .word
.not_pause:
        cmp     al, 'S'
        jne     .not_shot
        mov     rcx, rsi
        lea     rdx, [ShotName]
        call    arg_next
        jc      .usage
        mov     rsi, rax
        mov     byte [NoPause], 1
        jmp     .word
.not_shot:
        cmp     al, 'C'
        jne     .not_check
        mov     byte [CheckOnly], 1
        jmp     .word
.not_check:
        cmp     al, '?'
        je      .help
        lea     rcx, [ProgName]
        call    bad_option
        mov     eax, 2
        jmp     .out
.help:
        dos     DOS_PUTS, addr t_usage
        dos     DOS_PUTS, addr t_about
        xor     eax, eax
        jmp     .out
.usage:
        dos     DOS_EPUTS, addr t_usage
        mov     eax, 2
        jmp     .out

.editor:
        mov     byte [ProgName], 0
.editor_go:
        dos     DOS_ISCONSOLE, STDOUT
        test    eax, eax
        jz      .usage
        dos     DOS_ISCONSOLE, STDIN
        test    eax, eax
        jz      .usage
        call    machine_init
        jc      .memory
        lea     rcx, [ProgName]
        call    editor
        jmp     .out

.program:
        mov     al, [rsi]               ; the rest is its own command line
        cmp     al, ' '
        jne     .command
        inc     rsi
        jmp     .program
.command:
        mov     [CommandLine], rsi
        call    load_program
        jc      .not_loaded
        call    machine_init
        jc      .memory
        mov     rcx, [ProgText]
        lea     rax, [ProgName]
        mov     [MainName], rax
        call    compile
        jc      .mistake
        cmp     byte [CheckOnly], 0
        je      .run
        dos     DOS_PUTS, addr t_no_mistakes
        xor     eax, eax
        jmp     .out
.run:
        call    run_program
        jmp     .out
.memory:
        mov     rcx, rax
        xor     edx, edx
        jmp     .show
.not_loaded:
        mov     rcx, rax
        lea     rdx, [ProgName]
.show:
        call    show_error
        mov     eax, 1
        jmp     .out
.mistake:
        call    show_mistake
        mov     eax, 1
.out:
        give    rbx, rsi, rdi
        ret

; load_program: ProgName is a file, or one with .BAS after it: [ProgText].
; Carry set (RAX = the error) if it can't be read.
load_program:
        sub     rsp, 40
        lea     rcx, [ProgName]
        xor     edx, edx
        call    load_text
        jnc     .have
        mov     [rsp + 32], rax
        lea     rcx, [ProgName]         ; does it have an ending of its own?
        mov     rdx, rcx
.end:
        mov     al, [rcx]
        inc     rcx
        cmp     al, '.'
        je      .failed
        cmp     al, '/'
        jne     .not_folder
        mov     rdx, rcx
.not_folder:
        test    al, al
        jnz     .end
        mov     dword [rcx - 1], '.BAS'
        mov     byte [rcx + 3], 0
        mov     [rsp + 24], rcx
        lea     rcx, [ProgName]
        xor     edx, edx
        call    load_text
        jnc     .have
        mov     rcx, [rsp + 24]
        mov     byte [rcx - 1], 0
.failed:
        mov     rax, [rsp + 32]
        stc
        jmp     .out
.have:
        mov     [ProgText], rax
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

; show_mistake: what the compiler didn't like, and where.
;   GAME.BAS, line 12: Syntax error
show_mistake:
        sub     rsp, 40
        mov     eax, [ErrLine]
        shr     eax, 24
        mov     rcx, [MainName]
        jz      .name
        lea     rcx, [FileNames]
        mov     rcx, [rcx + rax * 8]
.name:
        dos     DOS_EPUTS, rcx
        dos     DOS_EPUTS, addr t_line
        mov     eax, [ErrLine]
        and     eax, 0xFFFFFF
        mov     ecx, T_INT
        call    number_text
        lea     rcx, [rsi + 1]
        dos     DOS_EPUTS, rcx
        dos     DOS_EPUTS, addr t_colon
        dos     DOS_EPUTS, addr ErrText
        dos     DOS_EPUTS, addr t_newline
        add     rsp, 40
        ret

t_usage         db      'Usage: BASIC [-T] [-E program]', 10
                db      '       BASIC [-C] [-T] [-N] [-S picture] program [command line]', 10, 0
t_no_mistakes   db      'No mistakes', 13, 10, 0
t_about         db      'Runs a program written in SP Basic, a language like QBasic.', 10
                db      '  -E   write or change a program in the editor (and so does BASIC alone)', 10
                db      '  -C   only look for mistakes in it', 10
                db      '  -T   show its screen as plain text', 10
                db      "  -N   don't wait for a key at the end", 10
                db      '  -S   save its last screen as a picture, a BMP file', 10, 0
t_line          db      ', line ', 0
t_colon         db      ': ', 0
t_newline       db      10, 0

include 'lib\proglib.asm'
include '..\lib\string.asm'

; ---------------------------------------------------------------------------
; Variables. They're all 0 to begin with.
; ---------------------------------------------------------------------------
align 8
ProgText        dq      ?
CommandLine     dq      ?
MainName        dq      ?
CompileRsp      dq      ?               ; not 0 while a program is compiled
ArenaPtr        dq      ?
ArenaEnd        dq      ?
ArenaList       dq      ?
Tokens          dq      ?
TokNext         dq      ?
TokEnd          dq      ?
DataTab         dq      ?
CodeBase        dq      ?
CodeEnd         dq      ?
StTab           dq      ?
StNext          dq      ?
DataRoom        dd      ?
TextOnly        db      ?
NoPause         db      ?
SkipPause       db      ?
InputStay       db      ?               ; INPUT; leaves the cursor on the line
CheckOnly       db      ?
InEditor        db      ?
EdModified      db      ?
EdTouched       db      ?               ; the cursor's line has changed
EdTyping        db      ?
EdTyped         db      ?
EdCutting       db      ?
EdHadCut        db      ?
EdNoLog         db      ?
EdScan          db      ?
EdWord          db      ?
EdChar          db      ?
EdLeaving       db      ?
align 8
EdBuf           dq      ?
EdCap           dq      ?
EdLen           dq      ?
EdCur           dq      ?
EdGoal          dq      ?
EdUndo          dq      ?
EdUndoLen       dq      ?
EdClip          dq      ?
EdClipLen       dq      ?
EdNames         dq      ?
EdRunText       dq      ?
EdRows          dd      ?
EdTopLine       dd      ?
EdLeft          dd      ?
EdGroup         dd      ?
EdMsg           dd      ?
EdNameCount     dd      ?
EdName:         rb      PATH_MAX + 16
EdWork:         rb      PATH_MAX + 16
EdAnswer:       rb      PATH_MAX + 16
EdFind          rb      64
ColorBuf        rb      ED_LINE + 8
ShotName        rb      LINE_MAX + 16

; What the compiler starts with zeros for each program.
align 8
CompileVars:
ErrName         dq      ?
CurProc         dq      ?
ModSyms         dq      ?
ModClean        dq      ?
ModInit         dq      ?
CurSt           dq      ?
ProcList        dq      ?
ProcLast        dq      ?
LoopTop         dq      ?
PendingNext     dq      ?
FileNames       rq      16
ErrLine         dd      ?
ErrCol          dd      ?
GlobSize        dd      ?
OptionBase      dd      ?
ExprDepth       dd      ?
FileCount       dd      ?
RecCount        dd      ?
CurErl          dd      ?
CurData         dd      ?
DataCount       dd      ?
ConstOnly       db      ?
Dynamic         db      ?
UsesEvents      db      ?
DimRedim        db      ?               ; (these two in this order)
DimDyn          db      ?
DimCommon       db      ?
DimShared       db      ?
InputLine       db      ?
DefTab          rb      32
CompileVarsEnd:

; The machine's: kept from one run to the next.
align 8
VmRsp           dq      ?
ConstRsp        dq      ?
EvalBase        dq      ?
EvalEnd         dq      ?
FrameBase       dq      ?
FrameEnd        dq      ?
GosubBase       dq      ?
GosubEnd        dq      ?
StrFree         rq      CLASS_MAX + 1
StrPtr          dq      ?
StrEnd          dq      ?
BuildBase       dq      ?
BuildPtr        dq      ?
BuildEnd        dq      ?
PageMem         dq      ?
BigMem          dq      ?
PaintMem        dq      ?
ShownMem        dq      ?
LowMem          dq      ?
ClockPerMs      dq      ?
ClockStart      dq      ?
TempQ           dq      ?
VideoWidth      dd      ?
VideoHeight     dd      ?
ClockDay        dd      ?
ExitCode        dd      ?
ConsoleCols     dd      ?

; ...and what it starts with zeros for each run.
align 8
RunVars:
Globals         dq      ?
LastFrame       dq      ?
FrameTop        dq      ?
GosubPtr        dq      ?
CurChan         dq      ?
OnErrorIP       dq      ?
OnErrorProc     dq      ?
HandlerFrame    dq      ?
HandlerEval     dq      ?
ResumeIP        dq      ?
ResumeNext      dq      ?
FatalIP         dq      ?
EventFrame      dq      ?
EventGosub      dq      ?
EventEval       dq      ?
TimerEvery      dq      ?
TimerNext       dq      ?
TimerHandler    dq      ?
TickAt          dq      ?
ShownAt         dq      ?
InFile          dq      ?
InTypes         dq      ?
VarAt           dq      ?
UFormat         dq      ?
UTypes          dq      ?
UCount          dq      ?
UString         dq      ?
UMark           dq      ?
ActMem          dq      ?
VisMem          dq      ?
CAspect         dq      ?
CEnd            dq      ?
CStart          dq      ?
CX0             dq      ?
CY0             dq      ?
CXSpan          dq      ?
CYSpan          dq      ?
CRadius         dq      ?
CArc1           dq      ?
CArc2           dq      ?
CArc3           dq      ?
CArc4           dq      ?
CStep           dq      ?
CCos            dq      ?
CSin            dq      ?
CPX             dq      ?
CPY             dq      ?
DrawTa          dq      ?
DrawScale       dq      ?
DRatio          dq      ?
DInverse        dq      ?
DPX             dq      ?
DPY             dq      ?
DNX             dq      ?
DNY             dq      ?
DSign           dq      ?
DVx             dq      ?
DVy             dq      ?
DHx             dq      ?
DHy             dq      ?
DEx             dq      ?
DEy             dq      ?
DFx             dq      ?
DFy             dq      ?
PlayPart        dq      ?
NoteAt          dq      ?
NoteNew:        rq      3
NoteQueue:      rb      NOTES_MAX * NOTE_SIZE
KeyHandlers     rq      32
InValues        rq      FIELDS_MAX
FileTab         rq      256
SegTab          rq      SEGS_MAX * 2
ScreenChan:     rb      C_SIZE
Blit:           rb      BL_SIZE
VX1             dd      ?
VY1             dd      ?
VX2             dd      ?
VY2             dd      ?
VOffX           dd      ?
VOffY           dd      ?
GX              dd      ?
GY              dd      ?
ClipScale       dd      ?
ScX             dd      ?
ScY             dd      ?
SoX             dd      ?
SoY             dd      ?
WX1             dd      ?
WY1             dd      ?
WX2             dd      ?
WY2             dd      ?
DrawColor       dd      ?
LStyle          dd      ?
LColor          dd      ?
LX1             dd      ?
LY1             dd      ?
LX2             dd      ?
LY2             dd      ?
CColor          dd      ?
CIX             dd      ?
CIY             dd      ?
CLX             dd      ?
CLY             dd      ?
CPrevX          dd      ?
CPrevY          dd      ?
PBorder         dd      ?
PStart          dd      ?
TileW           dd      ?
TileH           dd      ?
PicSize         dd      ?
PicW            dd      ?
PicH            dd      ?
PicBits         dd      ?
PicParts        dd      ?
PicStride       dd      ?
PicAction       dd      ?
DacPart         dd      ?
DacColor        dd      ?
WaitLeft        dd      ?
NoteCount       dd      ?
NoteFirst       dd      ?
PlayOctave      dd      ?
PlayTempo       dd      ?
PlayLength      dd      ?
BreakCount      dd      ?
RndSeed         dd      ?
DataPos         dd      ?
ErrCode         dd      ?
ErlLine         dd      ?
FatalCode       dd      ?
FatalLine       dd      ?
InMark          dd      ?
InStay          dd      ?
InCount         dd      ?
VarSize         dd      ?
Negative          dd      ?
NDig            dd      ?
DPoint          dd      ?
ULen            dd      ?
UType           dd      ?
UStart          dd      ?
UNext           dd      ?
URounded        dd      ?
UZero:                                  ; (zeros for each field)
UStage          dd      ?
ULeadPlus       dd      ?
UDollar         dd      ?
UStars          dd      ?
UBefore         dd      ?
UCommas         dd      ?
UPoint          dd      ?
UAfter          dd      ?
UTrailPlus      dd      ?
UTrailMinus     dd      ?
UExpDigits      dd      ?
UWithCommas     dd      ?
USign           dd      ?
UCantFit        dd      ?
UExp            dd      ?
UZeros          dd      ?
UZeroEnd:
StdLen          dd      ?
StdPos          dd      ?
StdinPos        dd      ?
StdinLen        dd      ?
KeyCount        dd      ?
KeyFirst        dd      ?
DefSeg          dd      ?
LoadSeg         dd      ?
SegCount        dd      ?
NextSeg         dd      ?
ScrMode         dd      ?
PWidth          dd      ?
PHeight         dd      ?
PCols           dd      ?
PRows           dd      ?
PageCount       dd      ?
PageBytes       dd      ?
FontH           dd      ?
ColorMask       dd      ?
ActPage         dd      ?
VisPage         dd      ?
CurRow          dd      ?
CurCol          dd      ?
TopRow          dd      ?
BotRow          dd      ?
Fg              dd      ?
Bg              dd      ?
SrcWidth        dd      ?
SrcHeight       dd      ?
ShownWidth      dd      ?
ShownHeight     dd      ?
ScaleX          dd      ?
ScaleY          dd      ?
BigStride       dd      ?
ShowX           dd      ?
ShowY           dd      ?
Palette         rd      256
KeyQueue        rw      KEYS_MAX
KeyState        rb      32
KeyPending      rb      32
KeyDefined      rb      32
PHasBorder      db      ?
CFlag           db      ?
DPrefixB        db      ?
DPrefixN        db      ?
DacWrite        db      ?
DacRead         db      ?
PlayBack        db      ?
NoteGoing       db      ?
SpeakerOn       db      ?
UExpChar        db      ?
OutMode         db      ?
KeysAreKeys     db      ?
InHandler       db      ?
InEvent         db      ?
AnyEvents       db      ?
AnyPending      db      ?
TimerState      db      ?
TimerPending    db      ?
CursorOn        db      ?
Dirty           db      ?
Extending       db      ?
align 8
RunVarsEnd:

screen_data
font_data
Letters8        rb      256 * 8         ; the letters in use (font.asm)
Letters16       rb      256 * 16
align 8
DimBuf          rq      512
NameHash        rq      2048
RecTab          rq      RECS_MAX
BigNum          rd      120
LineBuf         rd      640
InfoBuf:        rb      DIRENT_SIZE
UsingTypes      rb      64
WordBuf:        rb      256
NumText:        rb      600
DigBuf          rb      DIGITS_MAX
ErrText         rb      300
ProgName        rb      LINE_MAX + 16
PathBuf         rb      PATH_MAX + 16
StdBuf          rb      STD_BUF
StdinBuf        rb      STD_BUF
RecKeep:        rb      32768 + 16
RecBuf:         rb      65536 + 16
