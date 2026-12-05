; ===========================================================================
; SP-DOS - kernel\time.asm
;
; Chapter 9: dates and times.
;
; Inside SP-DOS a date and a time each fit in one register:
;
;   date = year * 65536 + month * 256 + day       (2026-11-27 = 0x07EA0B1B)
;   time = hour * 65536 + minute * 256 + second   (14:05:09   = 0x000E0509)
;
;   time_get        read the clock             (DOS_GETDATE)
;   time_set_date   set the date               (DOS_SETDATE)
;   time_set_time   set the time               (DOS_SETTIME)
;   date_to_str     "Friday 2026-11-27"        (DOS_DATESTR)
;   time_to_str     "14:05:09"                 (DOS_TIMESTR)
;   str_to_date     read "2026-11-27"          (DOS_PARSEDATE)
;   str_to_time     read "14:05" or "14:05:09" (DOS_PARSETIME)
;   date_valid      is this a real date?
;   day_of_week     0 = Sunday ... 6 = Saturday
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; time_get: Returns RAX = today's date, RDX = the time now (packed as
; above). Carry set if the clock can't be read.
; ---------------------------------------------------------------------------
time_get:
        sub     rsp, 40
        lea     rcx, [Clock]
        call    fw_get_time
        jc      .out
        movzx   eax, word [Clock + EFI_TIME.Year]
        shl     eax, 16
        mov     ah, [Clock + EFI_TIME.Month]
        mov     al, [Clock + EFI_TIME.Day]
        movzx   edx, byte [Clock + EFI_TIME.Hour]
        shl     edx, 16
        mov     dh, [Clock + EFI_TIME.Minute]
        mov     dl, [Clock + EFI_TIME.Second]
        clc
.out:
        lea     rsp, [rsp + 40]
        ret

; ---------------------------------------------------------------------------
; time_set_date: RCX = a packed date. Carry set (ERR_BAD_DATE) if it isn't
; a real date. The time of day is left as it is.
; ---------------------------------------------------------------------------
time_set_date:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        call    date_valid
        jc      .out
        lea     rcx, [Clock]
        call    fw_get_time             ; read first, to keep the time of day
        jc      .out
        mov     eax, ebx
        shr     eax, 16
        mov     word [Clock + EFI_TIME.Year], ax
        mov     [Clock + EFI_TIME.Month], bh
        mov     [Clock + EFI_TIME.Day], bl
        lea     rcx, [Clock]
        call    fw_set_time
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; time_set_time: RCX = a packed time. Carry set (ERR_BAD_DATE) if it isn't
; a real time of day. The date is left as it is.
; ---------------------------------------------------------------------------
time_set_time:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        mov     eax, ebx
        shr     eax, 16
        cmp     eax, 23
        ja      .bad
        cmp     bh, 59
        ja      .bad
        cmp     bl, 59
        ja      .bad
        lea     rcx, [Clock]
        call    fw_get_time             ; read first, to keep the date
        jc      .out
        mov     eax, ebx
        shr     eax, 16
        mov     [Clock + EFI_TIME.Hour], al
        mov     [Clock + EFI_TIME.Minute], bh
        mov     [Clock + EFI_TIME.Second], bl
        mov     dword [Clock + EFI_TIME.Nanosecond], 0
        lea     rcx, [Clock]
        call    fw_set_time
        jmp     .out
.bad:
        mov     eax, ERR_BAD_DATE
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; @book-begin valid
; ---------------------------------------------------------------------------
; date_valid: RCX = a packed date. Carry set (RAX = ERR_BAD_DATE) if it
; isn't a real date. Leap years: every 4th year has a February 29th,
; except every 100th, except every 400th (so 2000 had one, 1900 didn't).
; ---------------------------------------------------------------------------
date_valid:
        mov     eax, ecx
        shr     eax, 16                 ; EAX = year
        cmp     eax, 1900
        jb      .bad
        cmp     eax, 9999
        ja      .bad
        movzx   edx, ch                 ; EDX = month
        cmp     edx, 1
        jb      .bad
        cmp     edx, 12
        ja      .bad
        lea     r8, [DaysInMonth]       ; (a label plus a register needs LEA first)
        movzx   r8d, byte [r8 + rdx - 1]
        cmp     edx, 2                  ; February in a leap year: 29 days
        jne     .check_day
        mov     r9d, eax
        and     r9d, 3
        jnz     .check_day              ; not a multiple of 4
        push    rdx
        xor     edx, edx
        mov     r9d, 100
        div     r9d                     ; EDX = year mod 100
        mov     r10d, edx
        mov     eax, ecx
        shr     eax, 16
        xor     edx, edx
        mov     r9d, 400
        div     r9d                     ; EDX = year mod 400
        mov     r9d, edx
        pop     rdx
        test    r10d, r10d
        jnz     .leap                   ; multiple of 4, not of 100
        test    r9d, r9d
        jnz     .check_day              ; multiple of 100, not of 400
.leap:
        inc     r8d                     ; 29 days
.check_day:
        movzx   eax, cl                 ; EAX = day
        test    eax, eax
        jz      .bad
        cmp     eax, r8d
        ja      .bad
        clc
        ret
.bad:
        mov     eax, ERR_BAD_DATE
        stc
        ret
; @book-end

; @book-begin weekday
; ---------------------------------------------------------------------------
; day_of_week: RCX = a packed date. Returns RAX = 0 (Sunday) to 6
; (Saturday). Tomohiko Sakamoto's method: treat January and February as
; the end of the previous year, add up the year and its leap days, plus a
; fixed amount for the month, plus the day, and take the remainder after
; dividing by 7.
; ---------------------------------------------------------------------------
day_of_week:
        push    rbx
        mov     ebx, ecx
        shr     ebx, 16                 ; EBX = y
        mov     r8d, ecx
        shr     r8d, 8
        and     r8d, 0xFF               ; R8 = m (CH can't be used with R8)
        movzx   r9d, cl                 ; R9 = d
        cmp     r8d, 3
        jae     .count
        dec     ebx                     ; January, February: y - 1
.count:
        mov     eax, ebx                ; y
        mov     r10d, ebx
        shr     r10d, 2
        add     eax, r10d               ; + y/4
        mov     r11d, eax
        mov     eax, ebx
        xor     edx, edx
        mov     ecx, 100
        div     ecx
        sub     r11d, eax               ; - y/100
        mov     eax, ebx
        xor     edx, edx
        mov     ecx, 400
        div     ecx
        add     r11d, eax               ; + y/400
        lea     rax, [MonthOffset]
        movzx   eax, byte [rax + r8 - 1]
        add     r11d, eax               ; + the month's offset
        add     r11d, r9d               ; + d
        mov     eax, r11d
        xor     edx, edx
        mov     ecx, 7
        div     ecx
        mov     eax, edx                ; the remainder: the day of the week
        pop     rbx
        ret
; @book-end

; ---------------------------------------------------------------------------
; two_digits: write AL as two decimal digits at [RDX], RDX += 2.
; ---------------------------------------------------------------------------
two_digits:
        movzx   eax, al
        mov     r8b, 10
        div     r8b                     ; AL = tens, AH = ones
        add     ax, '00'
        mov     [rdx], ax
        add     rdx, 2
        ret

; ---------------------------------------------------------------------------
; date_to_str: RCX = a packed date, RDX = a buffer (at least 24 bytes).
; Writes "Friday 2026-11-27". Returns RAX = the length.
; ---------------------------------------------------------------------------
date_to_str:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32
        mov     rbx, rcx
        mov     rdi, rdx
        call    day_of_week
        lea     rdx, [DayNames]
        mov     rdx, [rdx + rax*8]      ; the day's name
        mov     rcx, rdi
        call    str_copy
        lea     rsi, [rdi + rax]
        mov     byte [rsi], ' '
        inc     rsi
        mov     ecx, ebx
        shr     ecx, 16                 ; the year, 4 digits
        mov     rdx, rsi
        xor     r8d, r8d
        call    num_to_dec
        add     rsi, rax
        mov     byte [rsi], '-'
        lea     rdx, [rsi + 1]
        mov     al, bh                  ; month
        call    two_digits
        mov     byte [rdx], '-'
        inc     rdx
        mov     al, bl                  ; day
        call    two_digits
        mov     byte [rdx], 0
        mov     rax, rdx
        sub     rax, rdi
        add     rsp, 32
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; time_to_str: RCX = a packed time, RDX = a buffer (at least 9 bytes).
; Writes "14:05:09". Returns RAX = 8.
; ---------------------------------------------------------------------------
time_to_str:
        mov     r9, rcx
        mov     eax, r9d
        shr     eax, 16                 ; hour
        call    two_digits
        mov     byte [rdx], ':'
        inc     rdx
        mov     eax, r9d
        shr     eax, 8                  ; minute
        call    two_digits
        mov     byte [rdx], ':'
        inc     rdx
        mov     eax, r9d                ; second
        call    two_digits
        mov     byte [rdx], 0
        mov     eax, 8
        ret

; ---------------------------------------------------------------------------
; read_part: read a number at RCX, then expect the character R8B (or 0 for
; "the end of the string"). Returns RAX = the number, RCX = just past the
; separator. Carry set if anything doesn't fit.
; ---------------------------------------------------------------------------
read_part:
        push    r8
        sub     rsp, 32
        call    str_to_num
        lea     rsp, [rsp + 32]
        pop     r8
        jc      .bad
        mov     rcx, rdx
        cmp     byte [rcx], r8b
        jne     .bad
        test    r8b, r8b
        jz      .ok                     ; at the end: don't step past the 0
        inc     rcx
.ok:
        clc
        ret
.bad:
        stc
        ret

; ---------------------------------------------------------------------------
; str_to_date: RCX = text like "2026-11-27". Returns RAX = a packed date.
; Carry set (RAX = ERR_BAD_DATE) if it isn't a real date.
; ---------------------------------------------------------------------------
str_to_date:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     r8b, '-'
        call    read_part               ; year
        jc      .bad
        cmp     rax, 9999               ; (it has to fit in 16 bits)
        ja      .bad
        mov     ebx, eax
        shl     ebx, 16
        mov     r8b, '-'
        call    read_part               ; month
        jc      .bad
        cmp     rax, 255
        ja      .bad
        mov     bh, al
        xor     r8d, r8d
        call    read_part               ; day, then the end
        jc      .bad
        cmp     rax, 255
        ja      .bad
        mov     bl, al
        mov     ecx, ebx
        call    date_valid
        jc      .bad
        mov     eax, ebx
        clc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_DATE
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; str_to_time: RCX = text like "14:05" or "14:05:09". Returns RAX = a
; packed time. Carry set (RAX = ERR_BAD_DATE) if it isn't a real time.
; ---------------------------------------------------------------------------
str_to_time:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     r8b, ':'
        call    read_part               ; hour
        jc      .bad
        cmp     rax, 23
        ja      .bad
        mov     ebx, eax
        shl     ebx, 16
        mov     rsi, rcx
        mov     r8b, ':'                ; minute, then ':' and seconds...
        call    read_part
        jnc     .seconds
        mov     rcx, rsi                ; ...or minute and the end
        xor     r8d, r8d
        call    read_part
        jc      .bad
        cmp     rax, 59
        ja      .bad
        mov     bh, al
        jmp     .done
.seconds:
        cmp     rax, 59
        ja      .bad
        mov     bh, al
        xor     r8d, r8d
        call    read_part
        jc      .bad
        cmp     rax, 59
        ja      .bad
        mov     bl, al
.done:
        mov     eax, ebx
        clc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_DATE
        stc
.out:
        lea     rsp, [rsp + 40]
        pop     rsi
        pop     rbx
        ret

section '.data' data readable writeable

Clock           rb      16              ; an EFI_TIME
DaysInMonth     db      31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31
MonthOffset     db      0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4
DayNames        dq      d_sun, d_mon, d_tue, d_wed, d_thu, d_fri, d_sat
d_sun   db 'Sunday', 0
d_mon   db 'Monday', 0
d_tue   db 'Tuesday', 0
d_wed   db 'Wednesday', 0
d_thu   db 'Thursday', 0
d_fri   db 'Friday', 0
d_sat   db 'Saturday', 0
