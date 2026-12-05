; ===========================================================================
; SP-DOS - programs\spwrite\commands.asm
;
; SPWRITE: the dot commands and their style names.
;
; The commands come from a table in plain text, one to a line:
;
;       command | kind | style name | key | description
;
; which is the format SP-Write for Windows uses for its command settings and
; its stylesheets, so the same stylesheet works in both. DefaultCommands,
; below, is the built-in table. A manuscript whose first line is
; .STYLESHEET NAME.SS uses that file's commands first; without one, a file
; named SPWRITE.SS beside SPWRITE itself does the same for every manuscript.
; Either only needs the commands it adds or renames.
;
;   cmds_load       build the table for this manuscript
;   cmd_find        look up a command
; ===========================================================================

CMD.Name        = 0                     ; ".H1", "@bold"
CMD.Kind        = 8                     ; a KIND_ number
CMD.Style       = 16                    ; the style's name ("" = none)
CMD.Desc        = 24
CMD_SIZE        = 32
CMD_MAX         = 400

KIND_PARA       = 0                     ; (the order of KindNames)
KIND_CODE       = 1
KIND_BLOCK      = 2
KIND_TABLE      = 3
KIND_SPECIAL    = 4
KIND_ROLE       = 5
KIND_CHAR       = 6
KIND_OPTION     = 7
KindNames       db      'para', 0, 'code', 0, 'block', 0, 'table', 0
                db      'special', 0, 'role', 0, 'char', 0, 'option', 0, 0

; ---------------------------------------------------------------------------
; cmds_load: build the table. RCX = the stylesheet's name from the
; manuscript's first line, or 0. Sets SheetError to a message if it names a
; file that can't be read (and goes on without it).
; ---------------------------------------------------------------------------
cmds_load:
        keep    rbx, rsi, rdi
        mov     rbx, rcx
        mov     qword [CmdCount], 0
        mov     qword [SheetError], 0
        mov     rcx, [SheetBlock]       ; the last one read isn't needed now
        test    rcx, rcx
        jz      .fresh
        dos     DOS_FREE, rcx
        mov     qword [SheetBlock], 0
.fresh:
        test    rbx, rbx
        jz      .own
        cmp     byte [rbx], 0
        je      .no_name
        mov     rcx, rbx                ; beside the manuscript?
        lea     rdx, [FileName]
        call    sheet_try
        jnc     .read
        mov     rcx, rbx                ; or beside SPWRITE?
        lea     rdx, [OwnPath]
        call    sheet_try
        jnc     .read
        lea     rax, [t_sheet_none]
        mov     [SheetError], rax
        jmp     .defaults
.no_name:
        lea     rax, [t_sheet_name]
        mov     [SheetError], rax
.own:
        lea     rcx, [t_own_sheet]
        lea     rdx, [OwnPath]
        call    sheet_try
        jc      .defaults
.read:
        mov     rsi, rax                ; RSI = the stylesheet's text
        mov     [SheetBlock], rax
        mov     rcx, rsi
        movzx   edi, byte [SawCr]       ; (that's about the manuscript)
        call    to_text
        mov     [SawCr], dil
        mov     byte [rsi + rax], 0
        mov     rcx, rsi
        xor     edx, edx
        call    cmds_parse
.defaults:
        lea     rdi, [CmdText]          ; a fresh copy: parsing cuts it up
        lea     rsi, [DefaultCommands]
        mov     ecx, DEFAULT_SIZE
        rep     movsb
        lea     rcx, [CmdText]
        mov     edx, 1                  ; only those not there already
        call    cmds_parse

        ; The styles that text needs all the time, looked up once.
        lea     rcx, [t_body]
        lea     rdx, [t_s_body]
        call    style_of
        mov     [StyleBody], rax
        lea     rcx, [t_bold]
        lea     rdx, [t_s_bold]
        call    style_of
        mov     [StyleBold], rax
        lea     rcx, [t_italic]
        lea     rdx, [t_s_italic]
        call    style_of
        mov     [StyleItalic], rax
        lea     rcx, [t_bolditalic]
        lea     rdx, [t_s_bolditalic]
        call    style_of
        mov     [StyleBoldItalic], rax
        lea     rcx, [t_code]
        lea     rdx, [t_s_code]
        call    style_of
        mov     [StyleCode], rax
        lea     rcx, [t_footnote]
        lea     rdx, [t_s_footnote]
        call    style_of
        mov     [StyleFootnote], rax
        lea     rcx, [t_tablehead]
        lea     rdx, [t_s_tablehead]
        call    style_of
        mov     [StyleTableHead], rax
        lea     rcx, [t_linkurl]
        lea     rdx, [t_s_linkurl]
        call    style_of
        mov     [LinkUrl], rax
        give    rbx, rsi, rdi
        ret

; sheet_try: RCX = a stylesheet's name, RDX = a pathname whose folder to look
; in. Tries the name, then the name with .SS added. Returns RAX = the file's
; contents, RDX = its size; carry set if it isn't there.
sheet_try:
        keep    rbx, rsi, rdi
        mov     rsi, rcx
        lea     rcx, [PathBuf]
        call    folder_of               ; RAX = the end of the folder's name
        mov     rcx, rax
        cmp     byte [rsi], '/'         ; a full pathname needs no folder
        jne     .name
        lea     rcx, [PathBuf]
.name:
        mov     rdx, rsi
        call    path_add
        mov     rdi, rax                ; RDI = where .SS would go
        lea     rcx, [PathBuf]
        call    read_whole
        jnc     .out
        lea     rax, [PathBuf + PATH_MAX - 4]
        cmp     rdi, rax
        ja      .none
        mov     dword [rdi], '.SS'
        lea     rcx, [PathBuf]
        call    read_whole
        jnc     .out
.none:
        stc
.out:
        give    rbx, rsi, rdi
        ret

; style_of: RCX = a command's name, RDX = the style to use if the table has
; none for it. Returns RAX = the style's name.
style_of:
        keep    rbx
        mov     rbx, rdx
        call    cmd_find
        test    rax, rax
        jz      .fallback
        mov     rax, [rax + CMD.Style]
        cmp     byte [rax], 0
        jne     .out
.fallback:
        mov     rax, rbx
.out:
        give    rbx
        ret

; ---------------------------------------------------------------------------
; cmd_find: RCX = a command's name, in either case. Returns RAX = its entry,
; or 0. A name listed twice means the later one.
; ---------------------------------------------------------------------------
cmd_find:
        keep    rbx, rsi
        mov     rsi, rcx
        mov     rbx, [CmdCount]
        shl     rbx, 5                  ; (CMD_SIZE is 32)
        lea     rax, [Cmds]
        add     rbx, rax                ; RBX = the end of the table
.next:
        lea     rax, [Cmds]
        cmp     rbx, rax
        je      .none
        sub     rbx, CMD_SIZE
        mov     rcx, [rbx + CMD.Name]
        mov     rdx, rsi
        call    str_compare
        test    eax, eax
        jnz     .next
        mov     rax, rbx
        jmp     .out
.none:
        xor     eax, eax
.out:
        give    rbx, rsi
        ret

; ---------------------------------------------------------------------------
; cmds_parse: RCX = a table's text, ending in a 0 (it's cut up in place),
; RDX = 1 to add only commands that aren't in the table yet.
; ---------------------------------------------------------------------------
cmds_parse:
        keep    rbx, rsi, rdi, r12, r13, r14
        mov     rsi, rcx                ; RSI = the line
        mov     r12, rdx
.line:
        cmp     byte [rsi], 0
        je      .out
        mov     rdi, rsi                ; RDI = its end
.find:
        mov     al, [rdi]
        test    al, al
        jz      .ended
        cmp     al, 10
        je      .cut
        inc     rdi
        jmp     .find
.cut:
        mov     byte [rdi], 0
        inc     rdi
.ended:
        mov     r13, rdi                ; R13 = the next line
        mov     rcx, rsi
        call    field_next              ; the command's name
        mov     rbx, rax                ; RBX = its name
        mov     al, [rbx]
        cmp     al, '.'
        je      .named
        cmp     al, '@'
        jne     .skip                   ; blank, or a # comment
.named:
        cmp     byte [rbx + 1], 0
        je      .skip
        test    rcx, rcx
        jz      .skip                   ; (no kind)
        call    field_next
        mov     r14, rcx
        mov     rcx, rax
        call    kind_number
        jc      .skip
        mov     rdi, rax                ; RDI = its kind
        test    r12, r12
        jz      .add
        mov     rcx, rbx
        call    cmd_find
        test    rax, rax
        jnz     .skip
.add:
        mov     rax, [CmdCount]
        cmp     rax, CMD_MAX
        jae     .out
        inc     qword [CmdCount]
        shl     rax, 5
        lea     rdx, [Cmds]
        add     rdx, rax
        mov     [rdx + CMD.Name], rbx
        mov     [rdx + CMD.Kind], rdi
        mov     rdi, rdx                ; RDI = the new entry
        mov     rcx, r14
        call    field_next
        mov     [rdi + CMD.Style], rax
        call    field_next              ; (the Windows key isn't used)
        call    field_rest
        mov     [rdi + CMD.Desc], rax
        mov     rcx, rbx                ; .NAME in capitals, @name in small
        cmp     byte [rbx], '.'
        jne     .small
        call    str_upper
        jmp     .skip
.small:
        mov     al, [rcx]
        test    al, al
        jz      .skip
        cmp     al, 'A'
        jb      .not_capital
        cmp     al, 'Z'
        ja      .not_capital
        add     byte [rcx], 32
.not_capital:
        inc     rcx
        jmp     .small
.skip:
        mov     rsi, r13
        jmp     .line
.out:
        give    rbx, rsi, rdi, r12, r13, r14
        ret

; field_next: RCX = somewhere in a line, or 0. Cuts off the text up to the
; next | and returns it in RAX without the spaces round it; RCX = what comes
; after the |, or 0 if there wasn't one. field_rest does the same with the
; whole of the rest.
field_next:
        mov     r8b, '|'
        jmp     field_cut
field_rest:
        xor     r8d, r8d
field_cut:
        lea     rax, [t_nothing]
        test    rcx, rcx
        jz      .done
.lead:
        cmp     byte [rcx], ' '
        je      .lead_next
        cmp     byte [rcx], 9
        jne     .start
.lead_next:
        inc     rcx
        jmp     .lead
.start:
        mov     rax, rcx
        mov     rdx, rcx                ; RDX = after the last non-space
.next:
        mov     r9b, [rcx]
        test    r9b, r9b
        jz      .last
        cmp     r9b, r8b
        je      .bar
        inc     rcx
        cmp     r9b, ' '
        je      .next
        cmp     r9b, 9
        je      .next
        mov     rdx, rcx
        jmp     .next
.bar:
        inc     rcx
        mov     byte [rdx], 0
        ret
.last:
        mov     byte [rdx], 0
        xor     ecx, ecx
.done:
        ret

; kind_number: RCX = "para", "code"... Returns RAX = its number; carry set if
; it isn't one.
kind_number:
        keep    rbx, rsi, rdi
        mov     rdi, rcx
        lea     rsi, [KindNames]
        xor     ebx, ebx
.next:
        cmp     byte [rsi], 0
        je      .none
        mov     rcx, rdi
        mov     rdx, rsi
        call    str_compare
        test    eax, eax
        jz      .found
        mov     rcx, rsi
        call    str_len
        lea     rsi, [rsi + rax + 1]
        inc     ebx
        jmp     .next
.found:
        mov     eax, ebx
        clc
        jmp     .out
.none:
        stc
.out:
        give    rbx, rsi, rdi
        ret

t_body          db      '.P', 0
t_bold          db      '@bold', 0
t_italic        db      '@italic', 0
t_bolditalic    db      '@bolditalic', 0
t_code          db      '@code', 0
t_footnote      db      '@footnote', 0
t_tablehead     db      '@tablehead', 0
t_linkurl       db      '@linkurl', 0
t_s_body        db      'body', 0
t_s_bold        db      'bold', 0
t_s_italic      db      'italic', 0
t_s_bolditalic  db      'bold italic', 0
t_s_code        db      'inline code', 0
t_s_footnote    db      'footnote', 0
t_s_tablehead   db      'table header', 0
t_s_linkurl     db      'https://federaldeskbook.com/california-recodified/codes/'
                db      '{code-slug}/ch-{chapter}.html#s-{section}', 0
t_own_sheet     db      'SPWRITE.SS', 0
t_sheet_none    db      'that stylesheet isn''t beside the manuscript, or beside SPWRITE', 0
t_sheet_name    db      '.STYLESHEET needs a file name, such as .STYLESHEET CA.SS', 0
t_nothing       db      0

; The built-in commands: the same ones, and the same style names, as in
; SP-Write for Windows.
DefaultCommands:
        db      '.H1|para|h1||Main heading', 10
        db      '.H2|para|h2||Subheading', 10
        db      '.H3|para|h3||Minor heading', 10
        db      '.H4|para|h4||Smallest heading', 10
        db      '.P|para|body||Body paragraph (so is a plain line)', 10
        db      '.P1|para|body first||First paragraph after a heading', 10
        db      '.FH|para|figure header||Figure header', 10
        db      '.BL|para|bullet||Bulleted list item', 10
        db      '.NL1|para|numbered list first||Numbered list, first item (1)', 10
        db      '.NL|para|numbered list||Numbered list, next item', 10
        db      '.BQ|para|quote||Block quotation', 10
        db      '.NOTE|para|note||Note or callout', 10
        db      '.CODE|code|code||Program listing, to .END', 10
        db      '.TABLE|table|table text||Table, cells split by |, to .END', 10
        db      '.BOX|block|sidebar||Sidebar, to .END', 10
        db      '.END|special|||Ends .CODE, .TABLE or .BOX', 10
        db      '.FIG|special|figure header||Figure: file name, then header', 10
        db      '.PB|special|||Next paragraph on a new page', 10
        db      '.#|special|||Comment, never exported', 10
        db      '.STYLESHEET|special|||Use a stylesheet (first line)', 10
        db      '@bold|role|bold||**bold**', 10
        db      '@italic|role|italic||*italic*', 10
        db      '@bolditalic|role|bold italic||***bold italic***', 10
        db      '@code|role|inline code||`code`', 10
        db      '@red|char|red text||{red:text}', 10
        db      '@blue|char|blue text||{blue:text}', 10
        db      '@green|char|green text||{green:text}', 10
        db      '@footnote|role|footnote||[^Footnote text.]', 10
        db      '@index|role|||[#Index entry; subentry]', 10
        db      '@tablehead|role|table header||', 10
        db      '@anchor|role|||{anchor:NAME}, a place to link to', 10
        db      '@link|role|||{link:text|NAME}, a link to it', 10
        db      0
DEFAULT_SIZE    = $ - DefaultCommands
