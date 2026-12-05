; ===========================================================================
; SP-DOS - print.asm
;
; Chapter 3: small printing routines, so every example can show its result.
;
;   print_str   print a 16-bit (UCS-2) string
;   print_hex   print a 64-bit number as 16 hexadecimal digits
;   show        print a label, a number in hex, and a new line
;
; All three follow the same calling convention as the firmware: the first
; argument in RCX, the second in RDX. They may change RAX, RCX, RDX and
; R8-R11, like any firmware routine; every other register comes back as it
; was.
;
; This file is included in the middle of boot.asm's code section.
; ===========================================================================

; ---------------------------------------------------------------------------
; print_str: print a UCS-2 string.
;   RCX = address of the string (ending in a 0)
; ---------------------------------------------------------------------------
print_str:
        sub     rsp, 40                 ; shadow space, and line RSP up
        mov     rdx, rcx                ; the text becomes argument 2
        mov     rax, [SystemTable]
        mov     rax, [rax + SYSTEM_TABLE.ConOut]
        uefi    [rax + TEXT_OUTPUT.OutputString], rax, rdx
        add     rsp, 40
        ret

; @book-begin printhex
; ---------------------------------------------------------------------------
; print_hex: print a 64-bit number as 16 hexadecimal digits.
;   RCX = the number
;
; Each hex digit stands for 4 bits. The routine takes the lowest 4 bits,
; turns them into a character ('0'-'9' or 'A'-'F'), stores it, shifts the
; number right by 4 bits, and repeats, filling the text from the right-hand
; end. The text is built in a buffer on the stack.
; ---------------------------------------------------------------------------
print_hex:
        sub     rsp, 88                 ; 32 shadow + 48 buffer + 8 to align
        lea     r8, [rsp + 32]          ; R8 = the buffer's address
        mov     word [r8 + 32], 0       ; the 0 that ends the string
        mov     r9d, 15                 ; position of the last digit

.digit:
        mov     eax, ecx                ; copy the number...
        and     eax, 0x0F               ; ...and keep only its lowest 4 bits
        cmp     eax, 10                 ; 0-9 or 10-15?
        jb      .decimal
        add     eax, 'A' - '0' - 10     ; 10-15: skip ahead to 'A'-'F'
.decimal:
        add     eax, '0'                ; turn the value into a character
        mov     [r8 + r9*2], ax         ; store it (2 bytes per character)
        shr     rcx, 4                  ; bring the next 4 bits to the bottom
        dec     r9                      ; one position to the left
        jns     .digit                  ; until we've done position 0

        mov     rcx, r8                 ; print the buffer
        call    print_str
        add     rsp, 88
        ret
; @book-end

; @book-begin show
; ---------------------------------------------------------------------------
; show: print a label, then a number in hex, then a new line.
;   RCX = address of the label (a UCS-2 string)
;   RDX = the number
;
; The number is needed after the first call, but calls may change RDX, so
; it's kept in RBX, which calls leave alone. RBX belongs to our caller, so
; we save it on the stack first and put it back at the end.
; ---------------------------------------------------------------------------
show:
        push    rbx                     ; save the caller's RBX (8 bytes)
        sub     rsp, 32                 ; shadow space; RSP is now lined up
        mov     rbx, rdx                ; keep the number safe

        call    print_str               ; the label (already in RCX)
        mov     rcx, rbx
        call    print_hex               ; the number
        lea     rcx, [newline]
        call    print_str               ; and a new line

        add     rsp, 32
        pop     rbx                     ; give the caller its RBX back
        ret
; @book-end

newline du      13, 10, 0
