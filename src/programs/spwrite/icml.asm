; ===========================================================================
; SP-DOS - programs\spwrite\icml.asm
;
; SPWRITE: the export for Adobe InDesign.
;
; An ICML file is an InCopy story: one XML file that InDesign places with
; File > Place. It holds the text, with the name of a paragraph style for
; every paragraph and of a character style for every run. The InDesign
; template says how those styles look; the plain looks written here are only
; for styles the template hasn't got.
;
; The file is the same, byte for byte, as the one SP-Write for Windows writes
; (its InDesignWriter.cs) for the same manuscript.
;
;   export_icml     write the manuscript to a file
; ===========================================================================

; lit: write a piece of text as it is.
macro lit [text]
{
common
        local ..string, ..over          ; (with two dots they don't end the
        lea     rcx, [..string]         ; routine's own .labels)
        call    out_z
        jmp     ..over
..string db     text, 0
..over:
}

NO_CHAR equ 'CharacterStyle/$ID/[No character style]'

; A topic of the index.
TP.Name         = 0                     ; its name, up to a byte 1 or 0
TP.Child        = 8                     ; the number (from 1) of its first
TP.Next         = 16                    ; subtopic, and of the next topic
TP.Id           = 24
TP_SIZE         = 32

; A link that's been written.
HL.Target       = 0
HL.Source       = 8                     ; the numbers in its names
HL.Id           = 16
HL.Key          = 24                    ; its destination's number
HL_SIZE         = 32

; ---------------------------------------------------------------------------
; export_icml: RCX = the file to write. Reads the manuscript first. Carry set,
; with the error code in RAX, if it can't be written.
; ---------------------------------------------------------------------------
export_icml:
        keep    rbx, rsi, rdi, r12
        mov     rsi, rcx
        mov     byte [FolderRead], 0    ; the other manuscripts may have changed
        call    parse
        cmp     byte [DocBad], 0
        jne     .no_room
        dos     DOS_CREATE, rsi
        jc      .out
        mov     rbx, rax
        mov     rcx, rax
        call    out_open
        lea     rax, [.no_memory]
        mov     [CatchRip], rax
        mov     [CatchRsp], rsp
        mov     [ExportFile], rbx
        call    icml_prepare
        lit     '<?xml version="1.0" encoding="utf-8" standalone="yes"?>'
        lit     '<?aid style="50" type="snippet" readerVersion="6.0" featureSet="513" product="8.0(370)"?>'
        lit     '<?aid SnippetType="InCopyInterchange"?><Document DOMVersion="8.0" Self="spw_doc">'
        call    icml_colors
        call    icml_styles
        call    icml_index
        call    icml_story
        call    icml_links
        lit     '</Document>'
        call    out_flush
        jmp     .close
.no_memory:
        mov     eax, ERR_NO_MEMORY
        stc
.close:
        sbb     rdi, rdi                ; RDI = -1 if it went wrong
        mov     rsi, rax
        dos     DOS_CLOSE, [ExportFile]
        mov     rax, rsi
        add     rdi, 1                  ; (carry set if it was -1)
        jmp     .out
.no_room:
        mov     eax, ERR_NO_MEMORY
        stc
.out:
        give    rbx, rsi, rdi, r12
        ret

; ---------------------------------------------------------------------------
; XML text. x_text: RCX = some characters, RDX = how many: text between tags.
; x_attr: RCX = a string, for inside an attribute's quotes. x_style: the same,
; for the name of a style in a Self (% and : are written as codes there).
; ---------------------------------------------------------------------------
x_text:
        keep    rbx, rsi
        mov     rsi, rcx
        mov     rbx, rdx
.next:
        test    rbx, rbx
        jz      .done
        mov     al, [rsi]
        inc     rsi
        dec     rbx
        call    x_char
        jmp     .next
.done:
        give    rbx, rsi
        ret

x_char:
        cmp     al, 9
        je      out_byte
        cmp     al, '<'
        je      .less
        cmp     al, '>'
        je      .more
        cmp     al, '&'
        je      .and
        cmp     al, ' '
        jae     out_char
        push    rax                     ; a control code can't be in XML, but an
        call    char_unicode            ; odd character can
        cmp     eax, ' '
        pop     rax
        jae     out_char
        ret
.less:
        lea     rcx, [t_lt]
        jmp     out_z
.more:
        lea     rcx, [t_gt]
        jmp     out_z
.and:
        lea     rcx, [t_amp]
        jmp     out_z

x_style:
        mov     dl, 1
        jmp     x_quoted
x_attr:
        xor     edx, edx
x_quoted:
        keep    rbx, rsi
        mov     rsi, rcx
        mov     ebx, edx
.next:
        mov     al, [rsi]
        inc     rsi
        test    al, al
        jz      .done
        cmp     al, '"'
        je      .quote
        cmp     al, 9
        je      .tab
        test    bl, bl
        jz      .plain
        cmp     al, '%'
        je      .percent
        cmp     al, ':'
        je      .colon
.plain:
        call    x_char
        jmp     .next
.quote:
        lit     '&quot;'
        jmp     .next
.tab:
        lit     '&#x9;'
        jmp     .next
.percent:
        lit     '%25'
        jmp     .next
.colon:
        lit     '%3a'
        jmp     .next
.done:
        give    rbx, rsi
        ret
t_lt    db      '&lt;', 0
t_gt    db      '&gt;', 0
t_amp   db      '&amp;', 0

; char_self: RCX = a character style, or 0 for none. Writes its Self.
char_self:
        keep    rbx
        mov     rbx, rcx
        test    rcx, rcx
        jz      .none
        lit     'CharacterStyle/'
        mov     rcx, rbx
        call    x_style
        give    rbx
        ret
.none:
        lit     NO_CHAR
        give    rbx
        ret

; range_open: RCX = a character style, or 0. Starts a run of text.
range_open:
        keep    rbx
        mov     rbx, rcx
        lit     '<CharacterStyleRange AppliedCharacterStyle="'
        mov     rcx, rbx
        call    char_self
        lit     '">'
        give    rbx
        ret

; ---------------------------------------------------------------------------
; icml_prepare: things that have to be known before the first byte is
; written: which styles are used, and the index's topics, in order.
; ---------------------------------------------------------------------------
icml_prepare:
        keep    rbx, rsi, rdi, r12
        mov     qword [CharStyles + VEC.Used], 0
        mov     qword [ParaStyles + VEC.Used], 0
        mov     qword [Topics + VEC.Used], 0
        mov     qword [FirstTopic], 0
        mov     qword [TopicCount], 0
        mov     qword [UrlText + VEC.Used], 0
        mov     qword [UrlDests + VEC.Used], 0
        mov     qword [Hyperlinks + VEC.Used], 0
        mov     qword [IdCount], 0
        mov     rax, [Anchors + VEC.Used]
        xor     edx, edx
        mov     ecx, AN_SIZE
        div     rcx
        mov     [AnchorCount], rax
        xor     r12d, r12d              ; R12 = 1 inside a table
        mov     rsi, [Ops + VEC.Ptr]    ; (nothing is added to Ops here)
.next:
        mov     eax, [rsi + OP.Type]
        cmp     eax, OP_END
        je      .done
        cmp     eax, OP_PARA
        je      .para
        cmp     eax, OP_TABLE
        je      .table
        cmp     eax, OP_TABLE_END
        je      .table_end
        cmp     eax, OP_TEXT
        je      .text
        cmp     eax, OP_NOTE
        je      .note
        cmp     eax, OP_INDEX
        je      .index
.step:
        add     rsi, OP_SIZE
        jmp     .next
.para:
        mov     rcx, [rsi + OP.P]
        mov     rdx, [rsi + OP.Q]
        call    need_para
        jmp     .step
.table:
        mov     r12d, 1
        test    byte [rsi + OP.Flags], OPF_HEAD
        jz      .no_head
        mov     rcx, [StyleTableHead]
        lea     rdx, [t_tablehead]
        call    need_para
.no_head:
        mov     rcx, [rsi + OP.P]
        lea     rdx, [t_table_cmd]
        call    need_para
        jmp     .step
.table_end:
        xor     r12d, r12d
        jmp     .step
.note:
        test    r12d, r12d
        jnz     .step
        mov     rcx, [StyleFootnote]
        lea     rdx, [t_footnote]
        call    need_para
        jmp     .step
.text:
        mov     rcx, [rsi + OP.P]
        test    rcx, rcx
        jz      .step
        call    need_char
        jmp     .step
.index:
        mov     rcx, [rsi + OP.P]
        call    topic_add
        jmp     .step
.done:
        mov     rcx, [FirstTopic]       ; number the topics, in order
        call    topic_number
        give    rbx, rsi, rdi, r12
        ret
t_table_cmd     db '.TABLE', 0

; need_para: RCX = a paragraph style, RDX = the command it came from. Adds it
; to ParaStyles, unless it's there. need_char: RCX = a character style, the
; same for CharStyles.
need_para:
        keep    rbx, rsi, rdi, r12
        mov     rsi, rcx
        mov     r12, rdx
        xor     ebx, ebx
.next:
        cmp     rbx, [ParaStyles + VEC.Used]
        jae     .add
        mov     rcx, [ParaStyles + VEC.Ptr]
        mov     rcx, [rcx + rbx]
        mov     rdx, rsi
        call    same_text
        je      .out
        add     rbx, 16
        jmp     .next
.add:
        lea     rcx, [ParaStyles]
        mov     edx, 16
        call    vec_room
        mov     [rax], rsi
        mov     [rax + 8], r12
        add     qword [ParaStyles + VEC.Used], 16
.out:
        give    rbx, rsi, rdi, r12
        ret
need_char:
        keep    rbx, rsi
        mov     rsi, rcx
        xor     ebx, ebx
.next:
        cmp     rbx, [CharStyles + VEC.Used]
        jae     .add
        mov     rcx, [CharStyles + VEC.Ptr]
        mov     rcx, [rcx + rbx]
        mov     rdx, rsi
        call    same_text
        je      .out
        add     rbx, 8
        jmp     .next
.add:
        lea     rcx, [CharStyles]
        mov     edx, 8
        call    vec_room
        mov     [rax], rsi
        add     qword [CharStyles + VEC.Used], 8
.out:
        give    rbx, rsi
        ret

; char_color: RCX = a character style. Returns EAX = 1 red, 2 blue, 3 green,
; or 0: going by its name, unless it's bold, italic or inline code.
char_color:
        keep    rbx
        mov     rbx, rcx
        mov     rdx, [StyleBoldItalic]
        call    same_text
        je      .none
        mov     rcx, rbx
        mov     rdx, [StyleBold]
        call    same_text
        je      .none
        mov     rcx, rbx
        mov     rdx, [StyleItalic]
        call    same_text
        je      .none
        mov     rcx, rbx
        mov     rdx, [StyleCode]
        call    same_text
        je      .none
        mov     rcx, rbx
        call    color_word
        jmp     .out
.none:
        xor     eax, eax
.out:
        give    rbx
        ret

icml_colors:
        keep    rbx, rsi
        xor     ebx, ebx
.next:
        cmp     rbx, [CharStyles + VEC.Used]
        jae     .done
        mov     rsi, [CharStyles + VEC.Ptr]
        mov     rsi, [rsi + rbx]
        add     rbx, 8
        mov     rcx, rsi
        call    char_color
        test    eax, eax
        jz      .next
        push    rax
        push    rax
        lit     '<Color Self="Color/SP-Write '
        mov     rcx, rsi
        call    x_style
        lit     '" Model="Process" Space="RGB" ColorValue="'
        pop     rax
        pop     rax
        lea     rcx, [t_rgb_red]
        cmp     eax, 1
        je      .rgb
        lea     rcx, [t_rgb_blue]
        cmp     eax, 2
        je      .rgb
        lea     rcx, [t_rgb_green]
.rgb:
        call    out_z
        lit     '" Name="SP-Write '
        mov     rcx, rsi
        call    x_attr
        lit     '" ColorEditable="true" ColorRemovable="true" Visible="true" />'
        jmp     .next
.done:
        give    rbx, rsi
        ret
t_rgb_red       db '192 0 0', 0
t_rgb_blue      db '0 80 192', 0
t_rgb_green     db '27 127 27', 0

icml_styles:
        keep    rbx, rsi, rdi
        lit     '<RootCharacterStyleGroup Self="u_rcsg"><CharacterStyle Self="', NO_CHAR
        lit     '" Name="$ID/[No character style]" />'
        xor     ebx, ebx
.char:
        cmp     rbx, [CharStyles + VEC.Used]
        jae     .chars_done
        mov     rsi, [CharStyles + VEC.Ptr]
        mov     rsi, [rsi + rbx]
        add     rbx, 8
        lit     '<CharacterStyle Self="'
        mov     rcx, rsi
        call    char_self
        lit     '" Name="'
        mov     rcx, rsi
        call    x_attr
        lit     '"'
        mov     rcx, rsi
        mov     rdx, [StyleBoldItalic]
        call    same_text
        je      .bold_italic
        mov     rcx, rsi
        mov     rdx, [StyleBold]
        call    same_text
        je      .bold
        mov     rcx, rsi
        mov     rdx, [StyleItalic]
        call    same_text
        je      .italic
        mov     rcx, rsi
        mov     rdx, [StyleCode]
        call    same_text
        je      .mono
        mov     rcx, rsi
        call    char_color
        test    eax, eax
        jz      .char_end
        lit     ' FillColor="Color/SP-Write '
        mov     rcx, rsi
        call    x_style
        lit     '"'
        jmp     .char_end
.bold_italic:
        lit     ' FontStyle="Bold Italic"'
        jmp     .char_end
.bold:
        lit     ' FontStyle="Bold"'
        jmp     .char_end
.italic:
        lit     ' FontStyle="Italic"'
.char_end:
        lit     ' />'
        jmp     .char
.mono:
        call    .courier
        lit     '</CharacterStyle>'
        jmp     .char
.chars_done:
        lit     '</RootCharacterStyleGroup><RootParagraphStyleGroup Self="u_rpsg">'
        lit     '<ParagraphStyle Self="ParagraphStyle/$ID/[No paragraph style]" Name="$ID/[No paragraph style]" />'
        xor     ebx, ebx
.para:
        cmp     rbx, [ParaStyles + VEC.Used]
        jae     .paras_done
        mov     rdi, [ParaStyles + VEC.Ptr]
        mov     rsi, [rdi + rbx]        ; RSI = the style
        mov     rdi, [rdi + rbx + 8]    ; RDI = its command
        add     rbx, 16
        lit     '<ParagraphStyle Self="ParagraphStyle/'
        mov     rcx, rsi
        call    x_style
        lit     '" Name="'
        mov     rcx, rsi
        call    x_attr
        lit     '" PointSize="'
        mov     rcx, rdi
        call    plain_look
        mov     rcx, rax
        call    out_z
        mov     rcx, rdi
        lea     rdx, [t_code_cmd]
        call    same_text
        je      .para_mono
        lit     ' />'
        jmp     .para
.para_mono:
        call    .courier
        lit     '</ParagraphStyle>'
        jmp     .para
.paras_done:
        lit     '</RootParagraphStyleGroup><RootTableStyleGroup Self="u_rtsg">'
        lit     '<TableStyle Self="TableStyle/$ID/[Basic Table]" Name="$ID/[Basic Table]" /></RootTableStyleGroup>'
        lit     '<RootCellStyleGroup Self="u_rcellsg"><CellStyle Self="CellStyle/$ID/[None]" Name="$ID/[None]" /></RootCellStyleGroup>'
        give    rbx, rsi, rdi
        ret
.courier:
        sub     rsp, 40
        lit     '><Properties><AppliedFont type="string">Courier New</AppliedFont></Properties>'
        add     rsp, 40
        ret
t_code_cmd      db '.CODE', 0

; plain_look: RCX = a command. Returns RAX = the rest of its style's
; attributes: the look it has until a template gives it a better one.
plain_look:
        keep    rbx, rsi
        mov     rbx, rcx
        lea     rsi, [Looks]
.next:
        cmp     byte [rsi], 0
        je      .found                  ; (the empty name fits every command)
        mov     rcx, rsi
        mov     rdx, rbx
        call    same_text
        je      .found
        call    .skip
        call    .skip
        jmp     .next
.found:
        call    .skip
        mov     rax, rsi
        give    rbx, rsi
        ret
.skip:                                  ; RSI = the next string
        lodsb
        test    al, al
        jnz     .skip
        ret

Looks   db      '.CH', 0, '28" FontStyle="Bold" SpaceBefore="0" SpaceAfter="24" KeepWithNext="1"', 0
        db      '.CN', 0, '14" SpaceBefore="36" SpaceAfter="6" KeepWithNext="1"', 0
        db      '.H1', 0, '18" FontStyle="Bold" SpaceBefore="18" SpaceAfter="6" KeepWithNext="1"', 0
        db      '.H2', 0, '14" FontStyle="Bold" SpaceBefore="12" SpaceAfter="4" KeepWithNext="1"', 0
        db      '.H3', 0, '12" FontStyle="Bold Italic" SpaceBefore="10" SpaceAfter="3" KeepWithNext="1"', 0
        db      '.H4', 0, '11" FontStyle="Bold" SpaceBefore="8" SpaceAfter="2" KeepWithNext="1"', 0
        db      '.FH', 0, '10" FontStyle="Bold" SpaceBefore="12" SpaceAfter="4" KeepWithNext="1"', 0
        db      '.BQ', 0, '11" FontStyle="Italic" SpaceBefore="0" SpaceAfter="6" LeftIndent="24" RightIndent="24"', 0
        db      '.BL', 0, '11" SpaceBefore="0" SpaceAfter="3" LeftIndent="18" FirstLineIndent="-12"'
        db      ' BulletsAndNumberingListType="BulletList"', 0
        db      '.NL', 0, '11" SpaceBefore="0" SpaceAfter="3" LeftIndent="18" FirstLineIndent="-18"'
        db      ' BulletsAndNumberingListType="NumberedList" NumberingContinue="true"', 0
        db      '.NL1', 0, '11" SpaceBefore="0" SpaceAfter="3" LeftIndent="18" FirstLineIndent="-18"'
        db      ' BulletsAndNumberingListType="NumberedList" NumberingContinue="false" NumberingStartAt="1"', 0
        db      '.NOTE', 0, '10" SpaceBefore="0" SpaceAfter="6" LeftIndent="18" RightIndent="18"', 0
        db      '.TIP', 0, '10" SpaceBefore="0" SpaceAfter="6" LeftIndent="18" RightIndent="18"', 0
        db      '.WARN', 0, '10" SpaceBefore="0" SpaceAfter="6" LeftIndent="18" RightIndent="18"', 0
        db      '.CAP', 0, '9" FontStyle="Italic" SpaceBefore="0" SpaceAfter="12"', 0
        db      '.CODE', 0, '9" SpaceBefore="0" SpaceAfter="0" LeftIndent="12"', 0
        db      '.BOX', 0, '10" SpaceBefore="0" SpaceAfter="6" LeftIndent="12" RightIndent="12"', 0
        db      '.TABLE', 0, '10" SpaceBefore="0" SpaceAfter="2"', 0
        db      '.FIG', 0, '11" SpaceBefore="12" SpaceAfter="6" Justification="CenterAlign"', 0
        db      0, '11" SpaceBefore="0" SpaceAfter="6"', 0

; ---------------------------------------------------------------------------
; The index. Topics with the same name, in either case, are one topic, and
; they're in alphabetical order.
;
; topic_order: RCX, RDX = two names, each ending at a byte 1 or 0. Compares
; them without minding capitals: EAX is negative, 0 or positive. Also returns
; R8 = the end of the first one.
; ---------------------------------------------------------------------------
topic_order:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        mov     rdi, rdx
.next:
        mov     al, [rdi]
        call    .letter
        mov     ebx, eax                ; EBX = the second one's character
        mov     al, [rsi]
        call    .letter
        sub     eax, ebx
        jnz     .out
        test    ebx, ebx
        jz      .out
        inc     rsi
        inc     rdi
        jmp     .next
.out:
        mov     r8, rsi                 ; (its end, if they were the same)
        give    rbx, rsi, rdi
        ret
; .letter: AL = a character. Returns EAX = its Unicode number, as a capital;
; 0 at the end of the name.
.letter:
        cmp     al, 1
        jbe     .end
        cmp     al, 'a'
        jb      .number
        cmp     al, 'z'
        jbe     .capital
        cmp     al, 0xE0
        jb      .number
        cmp     al, 0xF7
        je      .number
        cmp     al, 0xFF
        je      .number
.capital:
        sub     al, 32
.number:
        jmp     char_unicode
.end:
        xor     eax, eax
        ret

; topic_find: RCX = a topic's name, RDX = the address of the number of the
; first topic at its level. Returns RAX = the topic's number, or 0 with RDX =
; the address of the number it should be put in front of; R8 = the name's end.
topic_find:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        mov     rdi, rdx
.next:
        mov     rbx, [rdi]
        test    rbx, rbx
        jz      .none
        dec     rbx
        shl     rbx, 5
        add     rbx, [Topics + VEC.Ptr]
        mov     rcx, rsi
        mov     rdx, [rbx + TP.Name]
        call    topic_order
        test    eax, eax
        jz      .found
        js      .none
        lea     rdi, [rbx + TP.Next]
        jmp     .next
.found:
        mov     rax, [rdi]
        jmp     .out
.none:
        xor     eax, eax
.out:
        mov     rdx, rdi
        give    rbx, rsi, rdi
        ret

; topic_add: RCX = an index entry's levels. Adds the topics that are new.
topic_add:
        keep    rbx, rsi, rdi, r12
        mov     rsi, rcx
        xor     r12d, r12d              ; R12 = the topic it's under, or 0
.level:
        lea     rcx, [Topics]           ; (room now, so nothing moves below)
        mov     edx, TP_SIZE
        call    vec_room
        mov     rdi, rax
        lea     rdx, [FirstTopic]
        test    r12, r12
        jz      .find
        lea     rdx, [r12 - 1]
        shl     rdx, 5
        add     rdx, [Topics + VEC.Ptr]
        add     rdx, TP.Child
.find:
        mov     rcx, rsi
        call    topic_find
        test    rax, rax
        jnz     .have
        inc     qword [TopicCount]
        mov     rax, [TopicCount]
        add     qword [Topics + VEC.Used], TP_SIZE
        mov     [rdi + TP.Name], rsi
        mov     qword [rdi + TP.Child], 0
        mov     rcx, [rdx]
        mov     [rdi + TP.Next], rcx
        mov     [rdx], rax
.have:
        mov     r12, rax
.skip:                                  ; the next level of it
        mov     al, [rsi]
        inc     rsi
        test    al, al
        jz      .out
        cmp     al, 1
        jne     .skip
        jmp     .level
.out:
        give    rbx, rsi, rdi, r12
        ret

; topic_number: RCX = the first topic at some level, or 0. Gives it, its
; subtopics and the topics after it their numbers.
topic_number:
        keep    rbx
        mov     rbx, rcx
.next:
        test    rbx, rbx
        jz      .out
        dec     rbx
        shl     rbx, 5
        add     rbx, [Topics + VEC.Ptr]
        inc     qword [IdCount]         ; (borrowed; put back to 0 below)
        mov     rax, [IdCount]
        mov     [rbx + TP.Id], rax
        mov     rcx, [rbx + TP.Child]
        call    topic_number
        mov     rbx, [rbx + TP.Next]
        jmp     .next
.out:
        give    rbx
        ret

icml_index:
        keep    rbx
        mov     qword [IdCount], 0
        cmp     qword [FirstTopic], 0
        je      .out
        lit     '<Index Self="u_index">'
        mov     rcx, [FirstTopic]
        call    write_topics
        lit     '</Index>'
.out:
        give    rbx
        ret
write_topics:
        keep    rbx
        mov     rbx, rcx
.next:
        test    rbx, rbx
        jz      .out
        dec     rbx
        shl     rbx, 5
        add     rbx, [Topics + VEC.Ptr]
        lit     '<Topic Self="u_topic'
        mov     rcx, [rbx + TP.Id]
        call    out_hex
        lit     '" SortOrder="" Name="'
        mov     rcx, [rbx + TP.Name]    ; (it may end at a byte 1)
        call    topic_name
        cmp     qword [rbx + TP.Child], 0
        je      .alone
        lit     '">'
        mov     rcx, [rbx + TP.Child]
        call    write_topics
        lit     '</Topic>'
        jmp     .after
.alone:
        lit     '" />'
.after:
        mov     rbx, [rbx + TP.Next]
        jmp     .next
.out:
        give    rbx
        ret
topic_name:
        keep    rbx, rsi
        mov     rsi, rcx
.find:
        cmp     byte [rcx], 1
        jbe     .end
        inc     rcx
        jmp     .find
.end:
        mov     bl, [rcx]               ; end it here while it's written
        mov     byte [rcx], 0
        push    rcx
        push    rcx
        mov     rcx, rsi
        call    x_attr
        pop     rcx
        pop     rcx
        mov     [rcx], bl
        give    rbx, rsi
        ret

; ---------------------------------------------------------------------------
; icml_story: the text itself.
; ---------------------------------------------------------------------------
icml_story:
        keep    rbx, rsi, rdi
        lit     '<Story Self="spw_story" AppliedTOCStyle="n" TrackChanges="false" StoryTitle="$ID/" AppliedNamedGrid="n">'
        lit     '<StoryPreference OpticalMarginAlignment="false" OpticalMarginSize="12" FrameType="TextFrameType" '
        lit     'StoryOrientation="Horizontal" StoryDirection="LeftToRightDirection" />'
        mov     rsi, [Ops + VEC.Ptr]
        cmp     dword [rsi + OP.Type], OP_END
        jne     .block
        mov     rcx, [StyleBody]        ; nothing at all: one empty paragraph
        xor     edx, edx
        call    para_open
        call    empty_text
        lit     '</ParagraphStyleRange>'
        jmp     .done
.block:
        mov     eax, [rsi + OP.Type]
        cmp     eax, OP_END
        je      .done
        cmp     eax, OP_TABLE
        je      .table
        mov     rcx, [rsi + OP.P]
        mov     edx, [rsi + OP.Flags]
        call    para_open
        add     rsi, OP_SIZE
        mov     rbx, rsi
        mov     rcx, rsi
        call    icml_runs
        mov     rsi, rax
        cmp     dword [rsi + OP.Type], OP_END
        je      .last
        xor     ecx, ecx                ; the paragraph's end
        call    range_open
        lit     '<Br /></CharacterStyleRange>'
        jmp     .close
.last:
        cmp     rsi, rbx                ; the last one has no end, but it can't
        jne     .close                  ; be empty
        call    empty_text
.close:
        lit     '</ParagraphStyleRange>'
        jmp     .block
.table:
        mov     rcx, rsi
        call    icml_table
        mov     rsi, rax
        jmp     .block
.done:
        lit     '</Story>'
        give    rbx, rsi, rdi
        ret

; para_open: RCX = a paragraph style, EDX = the step's flags.
para_open:
        keep    rbx, rsi
        mov     rsi, rcx
        mov     ebx, edx
        lit     '<ParagraphStyleRange AppliedParagraphStyle="ParagraphStyle/'
        mov     rcx, rsi
        call    x_style
        lit     '"'
        test    ebx, OPF_PAGE
        jz      .end
        lit     ' StartParagraph="NextPage"'
.end:
        lit     '>'
        give    rbx, rsi
        ret

empty_text:
        sub     rsp, 40
        xor     ecx, ecx
        call    range_open
        lit     '<Content /></CharacterStyleRange>'
        add     rsp, 40
        ret

; new_id: RCX = a prefix. Writes it and the next number, in hex. Returns RAX =
; the number.
new_id:
        sub     rsp, 40
        call    out_z
        inc     qword [IdCount]
        mov     rcx, [IdCount]
        call    out_hex
        mov     rax, [IdCount]
        add     rsp, 40
        ret

; icml_runs: RCX = a step. Writes the text from there to the end of the
; paragraph, cell or footnote. Returns RAX = the step that ended it.
icml_runs:
        keep    rbx, rsi, rdi, r12
        mov     rsi, rcx
.next:
        mov     eax, [rsi + OP.Type]
        cmp     eax, OP_TEXT
        je      .text
        cmp     eax, OP_NOTE
        je      .note
        cmp     eax, OP_INDEX
        je      .index
        cmp     eax, OP_ANCHOR
        je      .anchor
        cmp     eax, OP_LINK
        je      .link
        mov     rax, rsi
        give    rbx, rsi, rdi, r12
        ret
.text:
        mov     rcx, [rsi + OP.P]
        call    range_open
        lit     '<Content>'
        mov     rcx, [rsi + OP.Q]
        mov     rdx, [rsi + OP.N]
        call    x_text
        lit     '</Content></CharacterStyleRange>'
        add     rsi, OP_SIZE
        jmp     .next
.note:
        xor     ecx, ecx
        call    range_open
        lit     '<Footnote Self="'
        lea     rcx, [t_id_note]
        call    new_id
        lit     '">'
        mov     rcx, [StyleFootnote]
        xor     edx, edx
        call    para_open
        xor     ecx, ecx
        call    range_open
        lit     '<Content><?ACE 4?></Content></CharacterStyleRange>'
        lea     rcx, [rsi + OP_SIZE]
        call    icml_runs
        lea     rsi, [rax + OP_SIZE]
        lit     '</ParagraphStyleRange></Footnote></CharacterStyleRange>'
        jmp     .next
.index:
        xor     ecx, ecx
        call    range_open
        lit     '<PageReference Self="'
        lea     rcx, [t_id_page]
        call    new_id
        lit     '" PageReferenceType="CurrentPage" ReferencedTopic="u_topic'
        mov     rbx, [rsi + OP.P]       ; down through its levels
        lea     rdx, [FirstTopic]
.level:
        mov     rcx, rbx
        call    topic_find
        mov     rbx, r8                 ; (it's always there)
        dec     rax
        shl     rax, 5
        add     rax, [Topics + VEC.Ptr]
        lea     rdx, [rax + TP.Child]
        cmp     byte [rbx], 1
        lea     rbx, [rbx + 1]
        je      .level
        mov     rcx, [rax + TP.Id]
        call    out_hex
        lit     '" /></CharacterStyleRange>'
        add     rsi, OP_SIZE
        jmp     .next
.anchor:
        xor     ecx, ecx
        call    range_open
        mov     rcx, [rsi + OP.P]
        call    link_key
        mov     rbx, rax
        lit     '<HyperlinkTextDestination Self="'
        mov     rcx, rbx
        call    dest_self
        lit     '" Name="'
        mov     rcx, [rsi + OP.P]
        call    x_attr
        lit     '" Hidden="false" DestinationUniqueKey="'
        mov     rcx, rbx
        call    out_num
        lit     '" /></CharacterStyleRange>'
        add     rsi, OP_SIZE
        jmp     .next

.link:
        mov     rbx, rsi                ; RBX = the link, RSI = its text
        add     rsi, OP_SIZE
        xor     ecx, ecx                ; in its first run's style
        cmp     dword [rsi + OP.Type], OP_TEXT
        jne     .link_style
        mov     rcx, [rsi + OP.P]
.link_style:
        call    range_open
        mov     rcx, [rbx + OP.P]
        call    link_key
        mov     r12, rax                ; R12 = where it goes, or 0
        test    rax, rax
        jz      .link_text
        lit     '<HyperlinkTextSource Self="'
        lea     rcx, [t_id_source]
        call    new_id
        mov     rdi, rax
        lea     rcx, [Hyperlinks]
        mov     edx, HL_SIZE
        call    vec_room
        mov     [rax + HL.Source], rdi
        mov     [rax + HL.Key], r12
        mov     rcx, [rbx + OP.P]
        mov     [rax + HL.Target], rcx
        mov     rdi, rax
        add     qword [Hyperlinks + VEC.Used], HL_SIZE
        lit     '" Name="'
        mov     rcx, rdi
        call    link_name
        lit     '" Hidden="false" AppliedCharacterStyle="n">'
.link_text:
        ; The text, or <Content /> if there's none.
        xor     edi, edi
.link_length:
        cmp     dword [rsi + OP.Type], OP_TEXT
        jne     .link_measured
        add     rdi, [rsi + OP.N]
        add     rsi, OP_SIZE
        jmp     .link_length
.link_measured:
        lea     rsi, [rbx + OP_SIZE]
        test    rdi, rdi
        jz      .link_empty
        lit     '<Content>'
.link_run:
        cmp     dword [rsi + OP.Type], OP_TEXT
        jne     .link_ran
        mov     rcx, [rsi + OP.Q]
        mov     rdx, [rsi + OP.N]
        call    x_text
        add     rsi, OP_SIZE
        jmp     .link_run
.link_ran:
        lit     '</Content>'
        jmp     .link_close
.link_empty:
        lit     '<Content />'
.link_skip:
        cmp     dword [rsi + OP.Type], OP_TEXT
        jne     .link_close
        add     rsi, OP_SIZE
        jmp     .link_skip
.link_close:
        test    r12, r12
        jz      .link_done
        lit     '</HyperlinkTextSource>'
        inc     qword [IdCount]         ; the hyperlink itself comes later, but
        mov     rax, [Hyperlinks + VEC.Ptr]     ; its number is taken now
        add     rax, [Hyperlinks + VEC.Used]
        mov     rcx, [IdCount]
        mov     [rax - HL_SIZE + HL.Id], rcx
.link_done:
        lit     '</CharacterStyleRange>'
        add     rsi, OP_SIZE            ; (past the OP_LINK_END)
        jmp     .next
t_id_note       db 'u_fn', 0
t_id_page       db 'u_pref', 0
t_id_source     db 'u_hs', 0
t_id_table      db 'u_tbl', 0

; link_name: RCX = a Hyperlinks entry. Writes "TARGET [manuscript n]".
link_name:
        keep    rbx, rsi, rdi
        mov     rbx, rcx
        mov     rcx, [rbx + HL.Target]
        call    x_attr
        lit     ' ['
        lea     rcx, [FileName]
        call    name_part
        mov     rcx, rax
        call    write_stem
        lit     ' '
        mov     rcx, rbx
        sub     rcx, [Hyperlinks + VEC.Ptr]
        shr     rcx, 5
        inc     rcx
        call    out_num
        lit     ']'
        give    rbx, rsi, rdi
        ret

; write_stem: RCX = a file's name. Writes it without its extension.
write_stem:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        call    stem_end
        mov     rdi, rax
        mov     bl, [rdi]
        mov     byte [rdi], 0
        mov     rcx, rsi
        call    x_attr
        mov     [rdi], bl
        give    rbx, rsi, rdi
        ret
; stem_end: RCX = a file's name. Returns RAX = its last dot, or its end.
stem_end:
        xor     eax, eax
.next:
        mov     dl, [rcx]
        test    dl, dl
        jz      .end
        cmp     dl, '.'
        jne     .step
        mov     rax, rcx
.step:
        inc     rcx
        jmp     .next
.end:
        test    rax, rax
        jnz     .out
        mov     rax, rcx
.out:
        ret

; ---------------------------------------------------------------------------
; Where links go. Every place has a number: 1, 2, 3... are the anchors of this
; manuscript in order, and after them come the web addresses, in the order the
; links use them.
;
; link_key: RCX = an anchor's name. Returns RAX = its number, or 0 if it isn't
; anywhere. dest_self: RCX = a number. Writes its Self.
; ---------------------------------------------------------------------------
link_key:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        lea     rdx, [Anchors]
        lea     r8, [AnchorHash]
        call    anchor_find
        test    rax, rax
        jz      .other
        sub     rax, [Anchors + VEC.Ptr]
        xor     edx, edx
        mov     ecx, AN_SIZE
        div     rcx
        inc     rax
        jmp     .out
.other:
        mov     rcx, rsi
        lea     rdx, [Others]
        lea     r8, [OtherHash]
        call    anchor_find
        test    rax, rax
        jz      .out
        mov     rcx, rsi
        mov     rdx, [rax + AN.Line]
        mov     rsi, [UrlText + VEC.Used]
        call    build_url               ; its address, at the end of UrlText
        xor     ebx, ebx                ; used before?
.look:
        cmp     rbx, [UrlDests + VEC.Used]
        jae     .new
        mov     rcx, [UrlDests + VEC.Ptr]
        mov     rcx, [rcx + rbx]
        add     rcx, [UrlText + VEC.Ptr]
        mov     rdx, rsi
        add     rdx, [UrlText + VEC.Ptr]
        call    same_text
        je      .again
        add     rbx, 8
        jmp     .look
.again:
        mov     [UrlText + VEC.Used], rsi
        jmp     .number
.new:
        lea     rcx, [UrlDests]
        mov     edx, 8
        call    vec_room
        mov     [rax], rsi
        add     qword [UrlDests + VEC.Used], 8
.number:
        mov     rax, rbx
        shr     rax, 3
        add     rax, [AnchorCount]
        inc     rax
.out:
        give    rbx, rsi, rdi
        ret

dest_self:
        keep    rbx
        mov     rbx, rcx
        cmp     rcx, [AnchorCount]
        ja      .address
        lit     'u_hd'
        mov     rcx, rbx
        call    out_hex
        give    rbx
        ret
.address:
        lit     'u_hu'
        mov     rcx, rbx
        sub     rcx, [AnchorCount]
        call    out_hex
        give    rbx
        ret

; build_url: RCX = an anchor's name, such as "PEN 230.010", RDX = the file
; it's in. Fills in the LinkUrl pattern at the end of UrlText:
;   {name}      the whole name           {chapter}   the section to its first .
;   {code}      up to its first space    {code-slug} the file's name, small
;   {section}   after that space                     letters and dashes
;   {file}      the file's name          {bookmark}  the name, with _ for
;                                                    everything but letters
build_url:
        keep    rbx, rsi, rdi, r12, r13
        mov     r12, rcx
        mov     r13, rdx
        mov     rsi, [LinkUrl]
.next:
        mov     al, [rsi]
        test    al, al
        jz      .done
        cmp     al, '{'
        je      .field
.plain:
        mov     dl, [rsi]
        inc     rsi
        lea     rcx, [UrlText]
        call    vec_byte
        jmp     .next
.field:
        lea     rdi, [.fields]
        xor     ebx, ebx
.try:
        cmp     byte [rdi], 0
        je      .plain
        mov     rcx, rsi                ; does the pattern go on like this one?
.match:
        mov     al, [rdi]
        test    al, al
        jz      .matched
        cmp     al, [rcx]
        jne     .no_match
        inc     rcx
        inc     rdi
        jmp     .match
.no_match:
        inc     rdi
        cmp     byte [rdi - 1], 0
        jne     .no_match
        inc     ebx
        jmp     .try
.matched:
        mov     rsi, rcx
        cmp     ebx, 1
        jb      .name
        je      .code
        cmp     ebx, 3
        jb      .section
        je      .chapter
        cmp     ebx, 5
        jb      .slug
        je      .file
.bookmark:
        mov     rdi, r12
.mark_next:
        mov     dl, [rdi]
        inc     rdi
        test    dl, dl
        jz      .next
        mov     al, dl
        sub     al, '0'
        cmp     al, 10
        jb      .mark_put
        mov     al, dl
        or      al, 32
        sub     al, 'a'
        cmp     al, 26
        jb      .mark_put
        mov     dl, '_'
.mark_put:
        lea     rcx, [UrlText]
        call    vec_byte
        jmp     .mark_next
.name:
        mov     rcx, r12
        xor     edx, edx
        call    .escape
        jmp     .next
.code:
        mov     rcx, r12
        mov     dl, ' '
        call    .escape
        jmp     .next
.section:
        xor     edx, edx
        jmp     .after_space
.chapter:
        mov     dl, '.'
.after_space:
        mov     rcx, r12
.find_space:
        mov     al, [rcx]
        test    al, al
        jz      .next
        inc     rcx
        cmp     al, ' '
        jne     .find_space
        call    .escape
        jmp     .next
.file:
        mov     rcx, r13
        call    stem_end
        mov     rdi, rax
        mov     bl, [rdi]
        mov     byte [rdi], 0
        mov     rcx, r13
        xor     edx, edx
        call    .escape
        mov     [rdi], bl
        jmp     .next
.slug:
        mov     rcx, r13
        call    stem_end
        mov     rdi, rax                ; RDI = the end
        mov     rbx, r13
        mov     r8, [UrlText + VEC.Used]
        mov     [SlugStart], r8
.slug_next:
        cmp     rbx, rdi
        jae     .slug_done
        mov     dl, [rbx]
        inc     rbx
        cmp     dl, 0xC0
        jae     .slug_accent
        mov     al, dl
        sub     al, '0'
        cmp     al, 10
        jb      .slug_put
        mov     al, dl
        or      al, 32
        sub     al, 'a'
        cmp     al, 26
        jae     .dash
        or      dl, 32
        jmp     .slug_put
.slug_accent:
        cmp     dl, 0xDF
        jae     .slug_put
        add     dl, 32
        jmp     .slug_put
.dash:
        mov     rax, [UrlText + VEC.Used]
        cmp     rax, [SlugStart]
        je      .slug_next
        add     rax, [UrlText + VEC.Ptr]
        cmp     byte [rax - 1], '-'
        je      .slug_next
        mov     dl, '-'
.slug_put:
        lea     rcx, [UrlText]
        call    vec_byte
        jmp     .slug_next
.slug_done:
        mov     rax, [UrlText + VEC.Used]
        cmp     rax, [SlugStart]
        je      .next
        add     rax, [UrlText + VEC.Ptr]
        cmp     byte [rax - 1], '-'
        jne     .next
        dec     qword [UrlText + VEC.Used]
        jmp     .next
.done:
        lea     rcx, [UrlText]
        xor     edx, edx
        call    vec_byte
        give    rbx, rsi, rdi, r12, r13
        ret
.fields db      '{name}', 0, '{code}', 0, '{section}', 0, '{chapter}', 0
        db      '{code-slug}', 0, '{file}', 0, '{bookmark}', 0, 0

; .escape: RCX = a string, DL = a character to stop at (or 0). Adds it to
; UrlText with everything but letters, digits and - . _ ~ written as %XX, the
; codes of its UTF-8 bytes. (Spaces at its start are left out.)
.escape:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        mov     ebx, edx
.escape_next:
        mov     al, [rsi]
        inc     rsi
        test    al, al
        jz      .escaped
        cmp     al, bl
        je      .escaped
        mov     dl, al
        or      dl, 32
        sub     dl, 'a'
        cmp     dl, 26
        jb      .escape_plain
        mov     dl, al
        sub     dl, '0'
        cmp     dl, 10
        jb      .escape_plain
        cmp     al, '-'
        je      .escape_plain
        cmp     al, '.'
        je      .escape_plain
        cmp     al, '_'
        je      .escape_plain
        cmp     al, '~'
        je      .escape_plain
        call    char_unicode
        mov     edi, eax
        cmp     eax, 0x80
        jb      .escape_one
        cmp     eax, 0x800
        jb      .escape_two
        shr     eax, 12
        or      al, 0xE0
        call    .percent
        mov     eax, edi
        shr     eax, 6
        and     al, 63
        or      al, 0x80
        call    .percent
        jmp     .escape_last
.escape_two:
        shr     eax, 6
        or      al, 0xC0
        call    .percent
.escape_last:
        mov     eax, edi
        and     al, 63
        or      al, 0x80
.escape_one:
        call    .percent
        jmp     .escape_next
.escape_plain:
        mov     dl, al
        lea     rcx, [UrlText]
        call    vec_byte
        jmp     .escape_next
.escaped:
        give    rbx, rsi, rdi
        ret
.percent:                               ; AL = a byte, to add as %XX
        keep    rbx
        movzx   ebx, al
        mov     dl, '%'
        lea     rcx, [UrlText]
        call    vec_byte
        mov     edx, ebx
        shr     edx, 4
        call    .hex
        mov     edx, ebx
        and     edx, 15
        call    .hex
        give    rbx
        ret
.hex:
        add     dl, '0'
        cmp     dl, '9'
        jbe     .hex_put
        add     dl, 'A' - '0' - 10
.hex_put:
        lea     rcx, [UrlText]
        jmp     vec_byte

icml_links:
        keep    rbx, rsi, rdi
        xor     ebx, ebx
.address:
        cmp     rbx, [UrlDests + VEC.Used]
        jae     .addresses_done
        mov     rsi, [UrlDests + VEC.Ptr]
        mov     rsi, [rsi + rbx]
        add     rsi, [UrlText + VEC.Ptr]
        mov     rdi, rbx
        shr     rdi, 3
        inc     rdi
        add     rdi, [AnchorCount]
        add     rbx, 8
        lit     '<HyperlinkURLDestination Self="'
        mov     rcx, rdi
        call    dest_self
        lit     '" Name="'
        mov     rcx, rsi
        call    x_attr
        lit     '" DestinationURL="'
        mov     rcx, rsi
        call    x_attr
        lit     '" Hidden="false" DestinationUniqueKey="'
        mov     rcx, rdi
        call    out_num
        lit     '" />'
        jmp     .address
.addresses_done:
        xor     ebx, ebx
.link:
        cmp     rbx, [Hyperlinks + VEC.Used]
        jae     .done
        mov     rsi, [Hyperlinks + VEC.Ptr]
        add     rsi, rbx
        add     rbx, HL_SIZE
        lit     '<Hyperlink Self="u_hl'
        mov     rcx, [rsi + HL.Id]
        call    out_hex
        lit     '" Name="'
        mov     rcx, rsi
        call    link_name
        lit     '" Source="u_hs'
        mov     rcx, [rsi + HL.Source]
        call    out_hex
        lit     '" Visible="false" Highlight="None" Width="Thin" BorderStyle="Solid" Hidden="false" DestinationUniqueKey="'
        mov     rcx, [rsi + HL.Key]
        call    out_num
        lit     '"><Properties><BorderColor type="enumeration">Black</BorderColor><Destination type="object">'
        mov     rcx, [rsi + HL.Key]
        call    dest_self
        lit     '</Destination></Properties></Hyperlink>'
        jmp     .link
.done:
        give    rbx, rsi, rdi
        ret

; ---------------------------------------------------------------------------
; icml_table: RCX = an OP_TABLE. Returns RAX = the step after the table.
; ---------------------------------------------------------------------------
icml_table:
        keep    rbx, rsi, rdi, r12, r13, r14, r15
        mov     rsi, rcx
        mov     r12d, [rsi + OP.Q]      ; R12 = columns
        mov     r13d, [rsi + OP.Q + 4]  ; R13 = rows
        xor     r14d, r14d              ; R14 = header rows
        test    byte [rsi + OP.Flags], OPF_HEAD
        jz      .shares
        mov     r14d, 1
.shares:
        mov     rcx, rsi
        call    column_shares
        mov     rcx, [rsi + OP.P]
        mov     edx, [rsi + OP.Flags]
        call    para_open
        xor     ecx, ecx
        call    range_open
        lit     '<Table Self="'
        lea     rcx, [t_id_table]
        call    new_id
        mov     r15, rax                ; R15 = its number
        lit     '" HeaderRowCount="'
        mov     rcx, r14
        call    out_num
        lit     '" FooterRowCount="0" BodyRowCount="'
        mov     rcx, r13
        sub     rcx, r14
        call    out_num
        lit     '" ColumnCount="'
        mov     rcx, r12
        call    out_num
        lit     '" AppliedTableStyle="TableStyle/$ID/[Basic Table]" TableDirection="LeftToRightDirection">'
        xor     ebx, ebx
.row:
        lit     '<Row Self="u_tbl'
        mov     rcx, r15
        call    out_hex
        lit     'Row'
        mov     rcx, rbx
        call    out_num
        lit     '" Name="'
        mov     rcx, rbx
        call    out_num
        lit     '" AutoGrow="true" />'
        inc     rbx
        cmp     rbx, r13
        jb      .row
        xor     ebx, ebx
.column:
        lit     '<Column Self="u_tbl'
        mov     rcx, r15
        call    out_hex
        lit     'Column'
        mov     rcx, rbx
        call    out_num
        lit     '" Name="'
        mov     rcx, rbx
        call    out_num
        lit     '" SingleColumnWidth="'
        lea     rax, [Shares]
        movsd   xmm0, [rax + rbx*8]
        mulsd   xmm0, [Real468]
        call    out_real
        lit     '" />'
        inc     rbx
        cmp     rbx, r12
        jb      .column

        mov     r14, rsi                ; R14 = the OP_TABLE, from here on
        add     rsi, OP_SIZE
        xor     ebx, ebx                ; RBX = the row
.cells:
        add     rsi, OP_SIZE            ; (past the OP_ROW)
        xor     edi, edi                ; RDI = the column
.cell:
        lit     '<Cell Self="u_tbl'
        mov     rcx, r15
        call    out_hex
        lit     'i'
        mov     rcx, rdi
        call    out_num
        lit     'i'
        mov     rcx, rbx
        call    out_num
        lit     '" Name="'
        mov     rcx, rdi
        call    out_num
        lit     ':'
        mov     rcx, rbx
        call    out_num
        lit     '" RowSpan="1" ColumnSpan="1" AppliedCellStyle="CellStyle/$ID/[None]">'
        mov     rcx, [r14 + OP.P]
        test    rbx, rbx
        jnz     .cell_style
        test    byte [r14 + OP.Flags], OPF_HEAD
        jz      .cell_style
        mov     rcx, [StyleTableHead]
.cell_style:
        xor     edx, edx
        call    para_open
        cmp     dword [rsi + OP.Type], OP_CELL
        jne     .cell_empty             ; (a short row)
        add     rsi, OP_SIZE
        mov     rcx, rsi
        call    icml_runs
        cmp     rax, rsi
        mov     rsi, rax
        jne     .cell_close
.cell_empty:
        call    empty_text
.cell_close:
        lit     '</ParagraphStyleRange></Cell>'
        inc     rdi
        cmp     rdi, r12
        jb      .cell
        inc     rbx
        cmp     rbx, r13
        jb      .cells
        lit     '</Table>'
        add     rsi, OP_SIZE            ; (past the OP_TABLE_END)
        cmp     dword [rsi + OP.Type], OP_END
        je      .end
        lit     '<Br />'
.end:
        lit     '</CharacterStyleRange></ParagraphStyleRange>'
        mov     rax, rsi
        give    rbx, rsi, rdi, r12, r13, r14, r15
        ret

; ---------------------------------------------------------------------------
; column_shares: RCX = an OP_TABLE. Works out each column's share of the
; table's width, into Shares (64-bit real numbers that add up to 1): its
; longest text, plus 4, to the power 0.8, so that one long cell doesn't
; starve the others; and at least 8% each.
; ---------------------------------------------------------------------------
column_shares:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        mov     ebx, [rsi + OP.Q]       ; RBX = columns
        lea     rdi, [ColWidth]
        mov     ecx, ebx
        mov     eax, 1
        rep     stosd
        lea     rdi, [ColWidth]
        xor     ecx, ecx                ; RCX = the column, from 1
        xor     edx, edx                ; RDX = its text so far
        xor     r8d, r8d                ; R8 = how deep in footnotes
.step:
        add     rsi, OP_SIZE
        mov     eax, [rsi + OP.Type]
        cmp     eax, OP_TEXT
        je      .text
        cmp     eax, OP_NOTE
        je      .in
        cmp     eax, OP_NOTE_END
        je      .back
        cmp     eax, OP_CELL
        je      .cell
        cmp     eax, OP_ROW
        je      .row
        cmp     eax, OP_TABLE_END
        jne     .step
        jmp     .measured
.in:
        inc     r8d
        jmp     .step
.back:
        dec     r8d
        jmp     .step
.text:
        test    r8d, r8d
        jnz     .step
        add     edx, [rsi + OP.N]
        cmp     edx, [rdi + rcx*4 - 4]
        jbe     .step
        mov     [rdi + rcx*4 - 4], edx
        jmp     .step
.row:
        xor     ecx, ecx
        jmp     .step
.cell:
        inc     ecx
        xor     edx, edx
        jmp     .step
.measured:
        lea     rsi, [Shares]
        xor     ecx, ecx
.power:
        mov     eax, [rdi + rcx*4]
        add     eax, 4
        mov     [RealInt], rax
        fld     qword [Real08]          ; 0.8 * log2(n)...
        fild    qword [RealInt]
        fyl2x
        fld     st0                     ; ...and 2 to the power of that: the
        frndint                         ; whole part and the rest apart
        fsub    st1, st0
        fxch    st1
        f2xm1
        fld1
        faddp   st1, st0
        fscale
        fstp    st1
        fstp    qword [rsi + rcx*8]
        inc     ecx
        cmp     ecx, ebx
        jb      .power
        call    .total                  ; XMM1 = their sum
        xor     ecx, ecx
.part:
        movsd   xmm0, [rsi + rcx*8]
        divsd   xmm0, xmm1
        maxsd   xmm0, [Real008]
        movsd   [rsi + rcx*8], xmm0
        inc     ecx
        cmp     ecx, ebx
        jb      .part
        call    .total
        xor     ecx, ecx
.even:
        movsd   xmm0, [rsi + rcx*8]
        divsd   xmm0, xmm1
        movsd   [rsi + rcx*8], xmm0
        inc     ecx
        cmp     ecx, ebx
        jb      .even
        give    rbx, rsi, rdi
        ret
.total:
        xorpd   xmm1, xmm1
        xor     ecx, ecx
.add:
        addsd   xmm1, [rsi + rcx*8]
        inc     ecx
        cmp     ecx, ebx
        jb      .add
        ret

; out_real: XMM0 = a real number. Writes it with up to three decimals.
out_real:
        keep    rbx
        mulsd   xmm0, [Real1000]
        addsd   xmm0, [RealHalf]
        cvttsd2si rax, xmm0             ; thousandths, rounded
        xor     edx, edx
        mov     ecx, 1000
        div     rcx
        mov     ebx, edx
        mov     rcx, rax
        call    out_num
        test    ebx, ebx
        jz      .out
        mov     al, '.'
        call    out_byte
        mov     ecx, 100
.digit:
        mov     eax, ebx
        xor     edx, edx
        div     ecx
        mov     ebx, edx
        add     al, '0'
        call    out_byte
        mov     eax, ecx
        xor     edx, edx
        mov     ecx, 10
        div     ecx
        mov     ecx, eax
        test    ebx, ebx                ; (no zeros at the end)
        jnz     .digit
.out:
        give    rbx
        ret
Real08          dq      0.8
Real008         dq      0.08
Real468         dq      468.0
Real1000        dq      1000.0
RealHalf        dq      0.5
