; ===========================================================================
; SP-DOS - boot.asm
;
; Chapter 5: Strings and Numbers.
;
; When a PC with UEFI firmware starts, the firmware looks on each disk for
; a file named \EFI\BOOT\BOOTX64.EFI, loads it into memory and calls it like
; a subroutine. This file is that program.
;
; It switches off the watchdog, sets up the console, and tries out the
; string and number routines in string.asm, printing what each one gives.
; Then it runs a small adding machine: type numbers, get their total. An
; empty line ends the program.
; ===========================================================================

format PE64 EFI
entry start

include '..\include\uefi.inc'
include '..\include\macros.inc'

section '.text' code executable readable

start:
        sub     rsp, 40
        mov     [ImageHandle], rcx
        mov     [SystemTable], rdx

        mov     rax, [SystemTable]
        mov     rax, [rax + SYSTEM_TABLE.BootServices]
        uefi    [rax + BOOT_SERVICES.SetWatchdogTimer], 0, 0, 0, 0

        call    con_init
        call    demo

        add     rsp, 40
        xor     eax, eax                ; EFI_SUCCESS
        ret

; ---------------------------------------------------------------------------
; say: print a label, then a string in quotes, then a new line.
;   RCX = label, RDX = string
; ---------------------------------------------------------------------------
say:
        push    rbx
        sub     rsp, 32
        mov     rbx, rdx
        call    con_puts
        mov     cl, '"'
        call    con_putc
        mov     rcx, rbx
        call    con_puts
        lea     rcx, [t_endq]
        call    con_puts
        add     rsp, 32
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; saynum: print a label, then a number in decimal, then a new line.
;   RCX = label, RDX = number, R8 = 1 for commas
; ---------------------------------------------------------------------------
saynum:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rdx
        mov     rsi, r8
        call    con_puts
        mov     rcx, rbx
        mov     rdx, rsi
        call    con_dec
        lea     rcx, [t_nl]
        call    con_puts
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; demo: try out every routine in string.asm, then the adding machine.
; ---------------------------------------------------------------------------
demo:
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 32 + 16            ; 3 pushes + 48: lined up

        call    con_clear
        lea     rcx, [t_title]
        call    con_puts

        ; --- Decimal ---------------------------------------------------------
        lea     rcx, [t_d0]
        xor     edx, edx
        xor     r8d, r8d
        call    saynum                  ; 0
        lea     rcx, [t_d1]
        mov     edx, 1234567890
        xor     r8d, r8d
        call    saynum                  ; 1234567890
        lea     rcx, [t_d2]
        mov     edx, 1234567890
        mov     r8d, 1
        call    saynum                  ; 1,234,567,890
        lea     rcx, [t_d3]
        mov     rdx, -1                 ; all 64 bits set: the largest number
        mov     r8d, 1
        call    saynum                  ; 18,446,744,073,709,551,615

        ; --- Length, upper case, copy ------------------------------------------
        lea     rcx, [s_spdos]
        call    str_len
        lea     rcx, [t_len]
        mov     rdx, rax
        xor     r8d, r8d
        call    saynum                  ; 6

        lea     rcx, [Work]
        lea     rdx, [s_hello]
        call    str_copy                ; copy, so the original stays as it is
        lea     rcx, [Work]
        call    str_upper
        lea     rcx, [t_upper]
        lea     rdx, [Work]
        call    say                     ; "HELLO, WORLD"

        ; --- Comparing ---------------------------------------------------------
        lea     rcx, [s_apple]
        lea     rdx, [s_APPLE]
        lea     r8, [t_cmp1]
        call    compare_and_say         ; same
        lea     rcx, [s_apple]
        lea     rdx, [s_banana]
        lea     r8, [t_cmp2]
        call    compare_and_say         ; first comes earlier
        lea     rcx, [s_banana]
        lea     rdx, [s_apple]
        lea     r8, [t_cmp3]
        call    compare_and_say         ; first comes later

        ; --- Reading numbers -------------------------------------------------
        lea     rcx, [s_n1]
        lea     rdx, [t_p1]
        call    parse_and_say           ; "  1234" -> 1234
        lea     rcx, [s_n2]
        lea     rdx, [t_p2]
        call    parse_and_say           ; "0x1F" -> 31
        lea     rcx, [s_n3]
        lea     rdx, [t_p3]
        call    parse_and_say           ; "12abc" -> 12, then "abc"
        lea     rcx, [s_n4]
        lea     rdx, [t_p4]
        call    parse_and_say           ; "abc" -> not a number
        lea     rcx, [s_n5]
        lea     rdx, [t_p5]
        call    parse_and_say           ; 20 nines -> too big

        ; --- 8 bits to 16 bits and back ---------------------------------------
        lea     rcx, [Wide]
        lea     rdx, [s_trip]
        mov     r8d, 60
        call    str_to_utf16
        lea     rcx, [Work]
        lea     rdx, [Wide]
        mov     r8d, 60
        call    utf16_to_str
        lea     rcx, [t_trip]
        lea     rdx, [Work]
        call    say                     ; "Round trip"

        ; --- The adding machine ----------------------------------------------
        lea     rcx, [t_calc]
        call    con_puts
.line:
        lea     rcx, [t_prompt]
        call    con_puts
        lea     rcx, [Line]
        mov     edx, 70
        call    con_readline
        test    rax, rax
        jz      .done

        xor     ebx, ebx                ; RBX = the total
        lea     rsi, [Line]             ; RSI = where we are in the line
.number:
        mov     rcx, rsi
        call    str_skip_spaces
        cmp     byte [rax], 0
        je      .total                  ; end of the line
        mov     rcx, rax
        mov     rdi, rax                ; remember where this number began
        call    str_to_num
        jc      .bad
        add     rbx, rax
        mov     rsi, rdx
        jmp     .number
.bad:
        lea     rcx, [t_bad]
        call    con_puts
        mov     rcx, rdi
        call    con_puts
        lea     rcx, [t_nl]
        call    con_puts
        jmp     .line
.total:
        lea     rcx, [t_equals]
        mov     rdx, rbx
        mov     r8d, 1
        call    con_puts_dec            ; "  = 1,234"
        lea     rcx, [t_hex]
        call    con_puts
        mov     rcx, rbx
        mov     edx, 16
        call    con_hex
        lea     rcx, [t_close]
        call    con_puts
        jmp     .line

.done:
        lea     rcx, [t_bye]
        call    con_puts
        add     rsp, 32 + 16
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; con_puts_dec: print a label then a number in decimal (no new line).
;   RCX = label, RDX = number, R8 = commas
con_puts_dec:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, rdx
        mov     rsi, r8
        call    con_puts
        mov     rcx, rbx
        mov     rdx, rsi
        call    con_dec
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; compare_and_say: compare two strings and say how they compare.
;   RCX, RDX = the strings, R8 = label
compare_and_say:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rbx, r8
        call    str_compare
        lea     rsi, [w_same]           ; RSI, not RDX: it must survive a call
        test    eax, eax
        jz      .say
        lea     rsi, [w_earlier]
        js      .say
        lea     rsi, [w_later]
.say:
        mov     rcx, rbx
        call    con_puts
        mov     rcx, rsi
        call    con_puts
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; parse_and_say: read a number from a string and say what was found.
;   RCX = the string, RDX = label
parse_and_say:
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     rsi, rdx
        call    str_to_num
        mov     rbx, rdx                ; what came after the number
        jc      .none
        mov     rcx, rsi
        mov     rdx, rax
        xor     r8d, r8d
        call    con_puts_dec
        cmp     byte [rbx], 0
        je      .end
        lea     rcx, [t_rest]           ; there was more after the number
        call    con_puts
        mov     rcx, rbx
        call    con_puts
        mov     cl, '"'
        call    con_putc
.end:
        lea     rcx, [t_nl]
        call    con_puts
        jmp     .out
.none:
        mov     rcx, rsi
        call    con_puts
        lea     rcx, [w_nonum]
        call    con_puts
.out:
        add     rsp, 40
        pop     rsi
        pop     rbx
        ret

; The screen and keyboard routines, and the string and number routines.
include 'console.asm'
include 'string.asm'

section '.data' data readable writeable

ImageHandle     dq      0
SystemTable     dq      0
Line            rb      72
Work            rb      64
Wide            rw      64

t_title  db 'Chapter 5: strings and numbers', 10, 10, 0
t_d0     db 'Decimal: 0                    -> ', 0
t_d1     db 'Decimal: 1234567890           -> ', 0
t_d2     db 'With commas: 1234567890       -> ', 0
t_d3     db 'Largest 64-bit number         -> ', 0
t_len    db 'Length of "SP-DOS"            -> ', 0
t_upper  db 'Upper case of "Hello, World"  -> ', 0
t_cmp1   db 'Compare "apple" and "APPLE"   -> ', 0
t_cmp2   db 'Compare "apple" and "banana"  -> ', 0
t_cmp3   db 'Compare "banana" and "apple"  -> ', 0
t_p1     db 'Read "  1234"                 -> ', 0
t_p2     db 'Read "0x1F"                   -> ', 0
t_p3     db 'Read "12abc"                  -> ', 0
t_p4     db 'Read "abc"                    -> ', 0
t_p5     db 'Read 20 nines                 -> ', 0
t_trip   db '8 bits to 16 and back         -> ', 0
t_rest   db ', then "', 0
t_calc   db 10, 'Adding machine: type numbers with spaces between them', 10
         db '(decimal, or hex starting 0x). An empty line ends.', 10, 0
t_prompt db '> ', 0
t_equals db '  = ', 0
t_hex    db '  (hex ', 0
t_close  db ')', 10, 0
t_bad    db '  Not a number, or too big: ', 0
t_bye    db 'Goodbye!', 10, 0
t_endq   db '"', 10, 0
t_nl     db 10, 0
w_same   db 'the same', 10, 0
w_earlier db 'the first comes earlier', 10, 0
w_later  db 'the first comes later', 10, 0
w_nonum  db 'not a number', 10, 0

s_spdos  db 'SP-DOS', 0
s_hello  db 'Hello, World', 0
s_apple  db 'apple', 0
s_APPLE  db 'APPLE', 0
s_banana db 'banana', 0
s_n1     db '  1234', 0
s_n2     db '0x1F', 0
s_n3     db '12abc', 0
s_n4     db 'abc', 0
s_n5     db '99999999999999999999', 0
s_trip   db 'Round trip', 0

section '.reloc' fixups data discardable
