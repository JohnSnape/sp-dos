; ===========================================================================
; SP-DOS - fw\keyboard.asm
;
; Chapter 28: a key buffer, Alt codes and accented letters.
;
;   key_init        find the keyboard's extended table; start the key timer
;   key_stop        stop the timer (before going back to the firmware)
;   con_getkey      wait for a key and return it
;   con_peekkey     has a key been pressed? (it stays waiting)
;
; THE KEY BUFFER. Keys are kept in SP-DOS's own buffer, KeyRing, 64 keys
; long. A timer empties the firmware's keyboard into it every 10 ms, the
; way the PC's keyboard interrupt filled the BIOS's 16-key buffer, so keys
; typed while a program is busy wait their turn instead of being lost.
;
; THE CHARACTER SET. Inside SP-DOS a character is one byte, and the bytes
; are Windows-1252: 0-127 are ASCII, 160-255 are the accented letters and
; symbols of Latin-1 (and the same numbers in Unicode), and 128-159 hold
; Windows' extras (the euro sign, curly quotes, dashes). Keys come back in
; this set; con_puts turns 128-159 back into Unicode for the screen.
;
; ALT CODES. Hold Alt and type 0 and three digits, on the number pad or
; the top row: the character with that number. Alt+0233 is e acute.
; A code without the leading 0 (Alt+233) ends when Alt is let go.
;
; ACCENTS. Type the letter, then hold Alt and press an accent key:
;
;   Alt+`  grave        a e i o u        Alt+~  tilde      a n o
;   Alt+'  acute        a e i o u y      Alt+"  diaeresis  a e i o u y
;   Alt+^  circumflex   a e i o u        Alt+,  cedilla    c
;
; (and the capitals). The letter is replaced: in the buffer, if no program
; has taken it yet; otherwise by sending Backspace and then the accented
; letter, which every SP-DOS editor and prompt understands.
;
; The plain keyboard call, ReadKeyStroke, can't tell whether Alt is held.
; Its extended twin, ReadKeyStrokeEx (EFI_SIMPLE_TEXT_INPUT_EX_PROTOCOL),
; can: it also returns the state of Shift, Ctrl and Alt. If the firmware
; doesn't have it, SP-DOS falls back to the plain call, without Alt keys.
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; key_init: called by con_init.
; ---------------------------------------------------------------------------
key_init:
        sub     rsp, 56                 ; shadow space, a 5th argument, a byte
        mov     rax, [SystemTable]
        mov     rdx, [rax + SYSTEM_TABLE.ConInHandle]
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.HandleProtocol], rdx, addr TextInputExGuid, addr ConInEx
        test    rax, rax
        jns     .have_ex
        mov     qword [ConInEx], 0
        jmp     .events
.have_ex:
        ; Ask for "partial" keys too: Alt going down or up on its own is
        ; then reported, which is how a code like Alt+233 knows it's over.
        ; NumLock goes on, so the number pad types digits.
        mov     byte [rsp + 40], TOGGLE_STATE_VALID or KEY_STATE_EXPOSED or NUM_LOCK_ACTIVE
        mov     rax, [ConInEx]
        uefi    [rax + TEXT_INPUT_EX.SetState], rax, addr rsp + 40
.events:
        ; KeyReady: a plain event, signalled whenever a key goes into the
        ; buffer, for con_getkey to wait on.
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.CreateEvent], 0, 0, 0, 0, addr KeyReady
        ; KeyTimer: calls key_tick every 10 ms (100,000 units of 100 ns).
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.CreateEvent], EVT_TIMER or EVT_NOTIFY_SIGNAL, TPL_CALLBACK, addr key_tick, 0, addr KeyTimer
        test    rax, rax
        js      .out
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.SetTimer], [KeyTimer], TIMER_PERIODIC, 100000
.out:
        add     rsp, 56
        ret

; ---------------------------------------------------------------------------
; key_stop: close the timer. Needed before SP-DOS returns to the firmware,
; or the firmware would go on calling key_tick after SP-DOS is gone.
; ---------------------------------------------------------------------------
key_stop:
        sub     rsp, 40
        mov     rcx, [KeyTimer]
        test    rcx, rcx
        jz      .out
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.CloseEvent], rcx
        mov     qword [KeyTimer], 0
.out:
        add     rsp, 40
        ret

; @book-begin keytick
; ---------------------------------------------------------------------------
; key_tick: the timer's notify function (Event, Context). The firmware
; calls it at TPL_CALLBACK, so it can't interrupt code that has raised the
; level to TPL_CALLBACK itself, as key_take does while it uses the buffer.
; ---------------------------------------------------------------------------
key_tick:
        sub     rsp, 40
        call    key_drain
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; key_drain: move every key the firmware is holding into KeyRing.
; ---------------------------------------------------------------------------
key_drain:
        sub     rsp, 56                 ; shadow space + a 16-byte key record
.next:
        mov     dword [rsp + 36], 0     ; (no Shift/Alt state known)
        mov     rax, [ConInEx]
        test    rax, rax
        jz      .plain
        uefi    [rax + TEXT_INPUT_EX.ReadKeyStrokeEx], rax, addr rsp + 32
        jmp     .read
.plain:
        mov     rax, [ConIn]
        uefi    [rax + TEXT_INPUT.ReadKeyStroke], rax, addr rsp + 32
.read:
        test    rax, rax
        js      .out                    ; EFI_NOT_READY: no more keys
        mov     ecx, [rsp + 32 + KEY_DATA.Key]
        mov     edx, [rsp + 32 + KEY_DATA.ShiftState]
        call    key_cook
        jmp     .next
.out:
        add     rsp, 56
        ret
; @book-end

; @book-begin keycook
; ---------------------------------------------------------------------------
; key_cook: one key from the firmware.
;   ECX = scan code (low 16 bits) + Unicode character (high 16 bits)
;   EDX = the Shift/Ctrl/Alt state (0 if not known)
; ---------------------------------------------------------------------------
key_cook:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        movzx   ebx, cx                 ; EBX = scan code
        mov     esi, ecx
        shr     esi, 16                 ; ESI = the character, in Unicode
        xor     edi, edi                ; EDI = 1 if Alt is held
        test    edx, SHIFT_STATE_VALID
        jz      .alt_known
        test    edx, LEFT_ALT_PRESSED or RIGHT_ALT_PRESSED
        jz      .alt_known
        inc     edi
.alt_known:
        test    edi, edi
        jnz     .alt
        cmp     dword [AltDigits], 0    ; Alt let go: an Alt code ends here
        je      .plain
        call    alt_finish
.plain:
        mov     eax, ebx
        or      eax, esi
        jz      .out                    ; a Shift, Ctrl or Alt key alone
        mov     ecx, esi
        call    to_byte_set             ; EAX = the character in Windows-1252
        jc      .out                    ; (one SP-DOS can't hold: dropped)
        mov     ecx, ebx
        shl     ecx, 16
        or      ecx, eax                ; scan code + character, as before
        call    ring_put
        jmp     .out

.alt:
        mov     eax, ebx
        or      eax, esi
        jz      .out                    ; Alt itself going down
        lea     eax, [rsi - '0']        ; a digit, from either set of keys?
        cmp     eax, 9
        jbe     .digit
        test    esi, esi
        jnz     .accent
        lea     rcx, [NumpadScans]      ; the number pad with NumLock off
        xor     eax, eax                ; sends scan codes: Insert is 0,
.pad:                                   ; End 1, Down 2...
        cmp     bl, [rcx + rax]
        je      .digit
        inc     eax
        cmp     eax, 10
        jb      .pad
        jmp     .other
.digit:
        mov     ecx, [AltCode]          ; AltCode = AltCode * 10 + digit
        imul    ecx, ecx, 10
        add     ecx, eax
        mov     [AltCode], ecx
        inc     dword [AltDigits]
        cmp     dword [AltDigits], 4    ; four digits: done (Alt+0233)
        jb      .out
        call    alt_finish
        jmp     .out
.accent:
        mov     ecx, esi
        call    compose                 ; carry clear: it was an accent key
        jnc     .out
.other:
        mov     dword [AltCode], 0      ; any other key with Alt: as if
        mov     dword [AltDigits], 0    ; Alt weren't held
        jmp     .plain
.out:
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; alt_finish: an Alt code is complete. Its number, 1 to 255, goes into the
; buffer as a character; 0 or a number over 255 is ignored.
; ---------------------------------------------------------------------------
alt_finish:
        sub     rsp, 40
        mov     ecx, [AltCode]
        mov     dword [AltCode], 0
        mov     dword [AltDigits], 0
        test    ecx, ecx
        jz      .out
        cmp     ecx, 255
        ja      .out
        call    ring_put
.out:
        add     rsp, 40
        ret

; ---------------------------------------------------------------------------
; compose: CL = a key pressed with Alt. If it's one of the accent keys,
; put the accent on the last letter typed. Returns carry clear if it was an
; accent key (even when the letter can't take that accent), carry set if
; not.
;
; Accents is a list: an accent key, then pairs of (letter, accented
; letter), then 0; and a 0 after the last list.
; ---------------------------------------------------------------------------
compose:
        push    rbx
        push    rsi
        sub     rsp, 40
        lea     rsi, [Accents]
.find:
        mov     al, [rsi]
        test    al, al
        jz      .not_accent
        inc     rsi
        cmp     al, cl
        je      .found
.skip:                                  ; step over this accent's pairs
        cmp     byte [rsi], 0
        je      .skipped
        add     rsi, 2
        jmp     .skip
.skipped:
        inc     rsi
        jmp     .find
.found:
        mov     dword [AltCode], 0
        mov     dword [AltDigits], 0
        cmp     byte [LastValid], 0
        je      .done                   ; the last key wasn't a letter
        mov     bl, [LastChar]
.pair:
        mov     al, [rsi]
        test    al, al
        jz      .done                   ; a letter that doesn't take it
        cmp     al, bl
        je      .match
        add     rsi, 2
        jmp     .pair
.match:
        movzx   ecx, byte [rsi + 1]     ; the accented letter
        call    ring_replace
.done:
        clc
        jmp     .out
.not_accent:
        stc
.out:
        lea     rsp, [rsp + 40]         ; (LEA and POP keep the carry flag)
        pop     rsi
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; to_byte_set: ECX = a Unicode character. Returns EAX = the same character
; in Windows-1252, or carry set if it has none there.
; ---------------------------------------------------------------------------
to_byte_set:
        mov     eax, ecx
        cmp     eax, 0x80
        jb      .same                   ; ASCII
        cmp     eax, 0xA0
        jb      .none                   ; Unicode's own 128-159: controls
        cmp     eax, 0x100
        jb      .same                   ; Latin-1: the same numbers
        lea     rdx, [Cp1252High]       ; one of Windows' 32 extras?
        xor     r8d, r8d
.look:
        cmp     ax, [rdx + r8*2]
        je      .extra
        inc     r8d
        cmp     r8d, 32
        jb      .look
.none:
        stc
        ret
.extra:
        lea     eax, [r8 + 0x80]
.same:
        clc
        ret

; @book-begin ring
; ---------------------------------------------------------------------------
; The ring buffer. RingHead is where the oldest key is, RingTail where the
; next one goes; both wrap round from 63 to 0 (AND with 63). RingCount
; tells a full ring from an empty one, since in both the two are equal.
;
; ring_put: ECX = a key (scan code << 16 + character). A full ring drops
; it. Also notes the key for the accent keys, and signals KeyReady.
; ---------------------------------------------------------------------------
ring_put:
        cmp     dword [RingCount], RING_SIZE
        jae     .full
        mov     eax, [RingTail]
        lea     rdx, [KeyRing]
        mov     [rdx + rax*4], ecx
        inc     eax
        and     eax, RING_SIZE - 1
        mov     [RingTail], eax
        inc     dword [RingCount]
        xor     eax, eax                ; LastValid: a character, not a
        test    ecx, 0xFFFF0000         ; special key or a control key
        jnz     .noted
        cmp     ecx, ' '
        jb      .noted
        mov     [LastChar], cl
        inc     eax
.noted:
        mov     [LastValid], al
        sub     rsp, 40
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.SignalEvent], [KeyReady]
        add     rsp, 40
.full:
        ret

; ---------------------------------------------------------------------------
; ring_replace: CL = an accented letter, to replace the last key, LastChar.
; If the ring isn't empty, its newest key is that letter, still unread:
; overwrite it. If a program has already taken it, send Backspace and
; then the new letter.
; ---------------------------------------------------------------------------
ring_replace:
        cmp     dword [RingCount], 0
        je      .resend
        mov     eax, [RingTail]
        dec     eax
        and     eax, RING_SIZE - 1
        lea     rdx, [KeyRing]
        movzx   ecx, cl
        mov     [rdx + rax*4], ecx
        mov     [LastChar], cl
        ret
.resend:
        push    rbx
        sub     rsp, 32
        movzx   ebx, cl
        mov     ecx, 8                  ; Backspace
        call    ring_put
        mov     ecx, ebx
        call    ring_put
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; ring_get: ECX = 0 to take the oldest key, 1 only to look at it. Returns
; EAX = the key, or carry set (EAX = 0) if the ring is empty.
; ---------------------------------------------------------------------------
ring_get:
        xor     eax, eax
        cmp     dword [RingCount], 0
        je      .none
        mov     eax, [RingHead]
        lea     rdx, [KeyRing]
        mov     r8d, [rdx + rax*4]
        test    ecx, ecx
        jnz     .got                    ; only looking
        inc     eax
        and     eax, RING_SIZE - 1
        mov     [RingHead], eax
        dec     dword [RingCount]
.got:
        mov     eax, r8d
        clc
        ret
.none:
        stc
        ret
; @book-end

; @book-begin getkey
; ---------------------------------------------------------------------------
; key_take: ECX = 0 to take a key, 1 to look. Empties the firmware's
; keyboard into the ring first. Returns EAX = the key, or carry set.
;
; The timer could fire in the middle of this and change the ring under us,
; so the task priority level is raised to TPL_CALLBACK, the timer's own,
; for the time it takes: the firmware holds the timer's call until we
; lower it again.
; ---------------------------------------------------------------------------
key_take:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     esi, ecx
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.RaiseTPL], TPL_CALLBACK
        mov     rbx, rax                ; the level to go back to
        call    key_drain
        mov     ecx, esi
        call    ring_get
        sbb     edi, edi                ; EDI = -1 if there was no key
        mov     esi, eax
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.RestoreTPL], rbx
        mov     eax, esi
        bt      edi, 0                  ; carry = no key
        lea     rsp, [rsp + 32]
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; con_getkey: wait for a key and return it.
;   Returns EAX = the character in the low 16 bits (0 for a special key)
;               + the scan code in the high 16 bits (0 for an ordinary key)
;
; While the ring is empty, wait for either of two events: KeyReady (the
; timer put a key in the ring) or the firmware's WaitForKey (a key is
; waiting in the firmware). Then look again.
; ---------------------------------------------------------------------------
con_getkey:
        sub     rsp, 40 + 32            ; shadow space, 2 events, an index
.try:
        xor     ecx, ecx
        call    key_take
        jnc     .got
        mov     rax, [KeyReady]
        mov     [rsp + 32], rax
        mov     rax, [ConIn]
        mov     rax, [rax + TEXT_INPUT.WaitForKey]
        mov     [rsp + 40], rax
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.WaitForEvent], 2, addr rsp + 32, addr rsp + 48
        jmp     .try
.got:
        add     rsp, 40 + 32
        ret
; @book-end

; ---------------------------------------------------------------------------
; con_peekkey: has a key been pressed? Doesn't wait (chapter 19).
;   Returns EAX = the key, as con_getkey would, which stays waiting: the
;   next con_getkey returns it. Carry set (EAX = 0) if no key is waiting.
; ---------------------------------------------------------------------------
con_peekkey:
        sub     rsp, 40
        mov     ecx, 1
        call    key_take
        lea     rsp, [rsp + 40]
        ret

section '.data' data readable writeable

TextInputExGuid dd 0xDD9E7534
                dw 0x7762, 0x4698
                db 0x8C, 0x14, 0xF5, 0x85, 0x17, 0xA6, 0x25, 0xAA

ConInEx         dq      0               ; the keyboard's extended table
KeyReady        dq      0               ; signalled when a key is buffered
KeyTimer        dq      0               ; calls key_tick every 10 ms

RING_SIZE       = 64                    ; (a power of 2, so AND can wrap)
KeyRing         dd      RING_SIZE dup 0
RingHead        dd      0
RingTail        dd      0
RingCount       dd      0
LastChar        db      0               ; the last character buffered...
LastValid       db      0               ; ...if the last key was one
AltCode         dd      0               ; an Alt code so far
AltDigits       dd      0               ; and how many digits it has

; The number pad's keys with NumLock off, in the order 0 to 9 (5 sends
; nothing, so 0xFF stands in for it).
NumpadScans     db      SCAN_INSERT, SCAN_END, SCAN_DOWN, SCAN_PAGE_DOWN
                db      SCAN_LEFT, 0xFF, SCAN_RIGHT, SCAN_HOME, SCAN_UP
                db      SCAN_PAGE_UP

; Windows-1252's characters 128-159, in Unicode. The five it leaves
; unused show as '?'.
Cp1252High      dw      0x20AC, '?',    0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021
                dw      0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, '?',    0x017D, '?'
                dw      '?',    0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014
                dw      0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, '?',    0x017E, 0x0178

; The accent keys and what each does (see compose). The numbers are
; Windows-1252 (and Latin-1) character codes.
Accents db '`', 'a',0xE0, 'e',0xE8, 'i',0xEC, 'o',0xF2, 'u',0xF9
        db      'A',0xC0, 'E',0xC8, 'I',0xCC, 'O',0xD2, 'U',0xD9, 0
        db 39,  'a',0xE1, 'e',0xE9, 'i',0xED, 'o',0xF3, 'u',0xFA, 'y',0xFD
        db      'A',0xC1, 'E',0xC9, 'I',0xCD, 'O',0xD3, 'U',0xDA, 'Y',0xDD, 0
        db '^', 'a',0xE2, 'e',0xEA, 'i',0xEE, 'o',0xF4, 'u',0xFB
        db      'A',0xC2, 'E',0xCA, 'I',0xCE, 'O',0xD4, 'U',0xDB, 0
        db '~', 'a',0xE3, 'n',0xF1, 'o',0xF5, 'A',0xC3, 'N',0xD1, 'O',0xD5, 0
        db '"', 'a',0xE4, 'e',0xEB, 'i',0xEF, 'o',0xF6, 'u',0xFC, 'y',0xFF
        db      'A',0xC4, 'E',0xCB, 'I',0xCF, 'O',0xD6, 'U',0xDC, 'Y',0x9F, 0
        db ',', 'c',0xE7, 'C',0xC7, 0
        db 0
