; ===========================================================================
; SP-DOS - crash.asm
;
; Chapter 3: an x64 crash course. Each example does one small thing and
; prints its result with "show" (print.asm), so you can see exactly what
; the processor did. Change the numbers, build, run, and watch the results
; change.
;
; This file is included in boot.asm's code section. It is only part of
; SP-DOS for this chapter; later chapters replace it.
; ===========================================================================

examples:
        push    rbx                     ; we use RBX below; save the caller's
        sub     rsp, 32                 ; shadow space (RSP now lined up)

        ; Clear the screen first: the firmware's logo stays on the screen
        ; until something clears it, and would sit on top of our results.
        ; ClearScreen takes one argument, the text output table itself.
        ; (Chapter 4 looks at the screen properly.)
        mov     rax, [SystemTable]
        mov     rax, [rax + SYSTEM_TABLE.ConOut]
        uefi    [rax + TEXT_OUTPUT.ClearScreen], rax

        lea     rcx, [t_title]
        call    print_str

; @book-begin registers
        ; --- 3.1 Registers and MOV ------------------------------------------
        ; MOV copies a value into a register. 0x means hexadecimal.
        mov     rax, 0x1234
        lea     rcx, [t_mov]
        mov     rdx, rax
        call    show                    ; 0000000000001234

        mov     rax, 255                ; plain numbers are decimal
        lea     rcx, [t_255]
        mov     rdx, rax
        call    show                    ; 00000000000000FF
; @book-end

; @book-begin arith
        ; --- 3.2 Arithmetic --------------------------------------------------
        mov     rax, 100
        add     rax, 23                 ; RAX = RAX + 23
        lea     rcx, [t_add]
        mov     rdx, rax
        call    show                    ; 000000000000007B (123)

        ; Below zero: 5 - 8 = -3. Negative numbers are stored in "two's
        ; complement" form, so -3 shows as a long row of Fs.
        mov     rax, 5
        sub     rax, 8                  ; RAX = RAX - 8
        lea     rcx, [t_neg]
        mov     rdx, rax
        call    show                    ; FFFFFFFFFFFFFFFD
; @book-end

; @book-begin parts
        ; --- 3.3 Parts of a register ----------------------------------------
        ; AL is the lowest 8 bits of RAX, AX the lowest 16, EAX the lowest
        ; 32. Writing AL or AX leaves the rest of RAX alone...
        mov     rax, -1                 ; all 64 bits set: FFFF...FFFF
        mov     al, 0                   ; clear the lowest 8 bits only
        lea     rcx, [t_al]
        mov     rdx, rax
        call    show                    ; FFFFFFFFFFFFFF00

        ; ...but writing EAX clears the top 32 bits of RAX.
        mov     rax, -1
        mov     eax, 0x12345678
        lea     rcx, [t_eax]
        mov     rdx, rax
        call    show                    ; 0000000012345678
; @book-end

; @book-begin memory
        ; --- 3.4 Memory ------------------------------------------------------
        ; [label] means "the memory at label". The table holds four 8-byte
        ; numbers, so the third one starts 16 bytes in.
        mov     rax, [table + 16]
        lea     rcx, [t_mem]
        mov     rdx, rax
        call    show                    ; 000000000000001E (30)

        ; An address can be built from a base, an index and a scale:
        ; [RBX + RCX*8] is entry number RCX of a table of 8-byte numbers.
        lea     rbx, [table]
        mov     rcx, 3                  ; entries are numbered from 0
        mov     rax, [rbx + rcx*8]
        lea     rcx, [t_idx]
        mov     rdx, rax
        call    show                    ; 0000000000000028 (40)
; @book-end

; @book-begin loop
        ; --- 3.5 A loop --------------------------------------------------------
        ; Add up 1 + 2 + ... + 10. CMP compares two numbers by subtracting
        ; them and setting the flags; JBE ("jump if below or equal") jumps
        ; back while the counter hasn't passed 10.
        xor     eax, eax                ; total = 0
        mov     ecx, 1                  ; counter = 1
.next:
        add     rax, rcx                ; total = total + counter
        inc     rcx                     ; counter = counter + 1
        cmp     rcx, 10
        jbe     .next                   ; again, while counter <= 10

        lea     rcx, [t_loop]
        mov     rdx, rax
        call    show                    ; 0000000000000037 (55)
; @book-end

        ; --- 3.6 A decision --------------------------------------------------
        ; Keep the larger of two numbers. JAE = "jump if above or equal".
        mov     rax, 0x1F
        mov     rdx, 0x2A
        cmp     rax, rdx
        jae     .keep                   ; RAX already the larger? keep it
        mov     rax, rdx                ; otherwise take RDX
.keep:
        lea     rcx, [t_max]
        mov     rdx, rax
        call    show                    ; 000000000000002A

; @book-begin stack
        ; --- 3.7 The stack ---------------------------------------------------
        ; PUSH lowers RSP by 8 and stores a value there; POP reads it back
        ; and raises RSP by 8.
        mov     rbx, rsp                ; remember where the stack was
        push    rax
        push    rax
        mov     rdx, rbx
        sub     rdx, rsp                ; how far did RSP move?
        pop     rax
        pop     rax                     ; RSP is back where it was
        lea     rcx, [t_stack]
        call    show                    ; 0000000000000010 (16)
; @book-end

; @book-begin call
        ; --- 3.8 Calling a subroutine ---------------------------------------
        mov     rcx, 12
        call    square                  ; RAX = 12 * 12
        lea     rcx, [t_call]
        mov     rdx, rax
        call    show                    ; 0000000000000090 (144)
; @book-end

        ; --- 3.9 Shifting --------------------------------------------------
        ; SHL moves every bit left; each place doubles the number.
        mov     rax, 1
        shl     rax, 10                 ; 1 * 2 * 2 * ... (10 times)
        lea     rcx, [t_shl]
        mov     rdx, rax
        call    show                    ; 0000000000000400 (1024)

        ; --- 3.10 Where are we? ----------------------------------------------
        ; LEA works out an address. Our code's address is wherever the
        ; firmware loaded us, so this number can differ from run to run and
        ; machine to machine.
        lea     rdx, [start]
        lea     rcx, [t_addr]
        call    show

        add     rsp, 32
        pop     rbx
        ret

; @book-begin square
; ---------------------------------------------------------------------------
; square: RAX = RCX * RCX. A subroutine: CALL comes here, RET goes back.
; ---------------------------------------------------------------------------
square:
        mov     rax, rcx
        imul    rax, rcx                ; RAX = RAX * RCX
        ret
; @book-end

; The examples' labels. Each is 28 characters wide so the numbers line up.
t_title du      13, 10, 'Chapter 3: an x64 crash course', 13, 10, 0
t_mov   du      '3.1 mov rax, 0x1234         ', 0
t_255   du      '3.1 mov rax, 255            ', 0
t_add   du      '3.2 100 + 23                ', 0
t_neg   du      '3.2 5 - 8                   ', 0
t_al    du      '3.3 mov al, 0 (RAX all Fs)  ', 0
t_eax   du      '3.3 mov eax, 0x12345678     ', 0
t_mem   du      '3.4 third number in table   ', 0
t_idx   du      '3.4 table entry 3           ', 0
t_loop  du      '3.5 1 + 2 + ... + 10        ', 0
t_max   du      '3.6 larger of 0x1F, 0x2A    ', 0
t_stack du      '3.7 two PUSHes move RSP by  ', 0
t_call  du      '3.8 square(12)              ', 0
t_shl   du      '3.9 1 shifted left 10 times ', 0
t_addr  du      '3.10 our code starts at     ', 0

; Four 8-byte numbers. A table that is only read can live with the code.
table   dq      10, 20, 30, 40
