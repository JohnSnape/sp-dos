; ===========================================================================
; SP-DOS - macros.inc
;
; The "uefi" macro: calling a firmware service in one line.
;
; UEFI uses the Microsoft x64 calling convention:
;
;   - The first four arguments go in RCX, RDX, R8 and R9, in that order.
;   - Any further arguments go on the stack, starting 32 bytes above RSP.
;   - The caller must leave 32 bytes free at the top of the stack (the
;     "shadow space"), which the called function may use as scratch.
;   - RSP must be a multiple of 16 at the moment of the CALL.
;   - The result comes back in RAX. RAX, RCX, RDX, R8-R11 may be changed by
;     the call; RBX, RBP, RDI, RSI, R12-R15 are preserved.
;
; The macro loads the registers and the stack slots for us. The stack space
; itself is reserved once, at the start of each routine (see boot.asm).
;
; Usage:
;     uefi  target, arg1, arg2, ...
;
;   target   where the service's address is stored, for example
;            [rax + TEXT_OUTPUT.OutputString]. Because the arguments are
;            loaded first, target must not use RCX, RDX, R8, R9 or R11.
;            Use RAX or RBX to hold the table's address.
;   argN     a register, a number, a memory operand such as [x], or
;            "addr label" to pass the address of a label.
;
; Every UEFI service takes at least one argument.
; ===========================================================================

; @book-begin uefimacro
; Load one argument into a register: "addr label" becomes LEA, anything
; else becomes MOV.
macro uefi_arg reg, value
{
        local done
        done equ no
        match =addr where, value \{
                lea     reg, [where]
                done equ yes
        \}
        match =no, done \{
                mov     reg, value
        \}
}

macro uefi target*, [arg]
{
common
        local n
        n = 0
forward
        if n = 0
                uefi_arg rcx, arg
        else if n = 1
                uefi_arg rdx, arg
        else if n = 2
                uefi_arg r8, arg
        else if n = 3
                uefi_arg r9, arg
        else
                ; Fifth argument onward: on the stack, above the
                ; 32-byte shadow space (n = 4 goes to [rsp + 32]).
                uefi_arg r11, arg
                mov     [rsp + n*8], r11
        end if
        n = n + 1
common
        call    qword target
}
; @book-end
