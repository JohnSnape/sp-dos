; ===========================================================================
; SP-DOS - fw\graphics.asm
;
; The screen as pixels, and short waits.
;
; The firmware draws its text itself (or SP-DOS does: fw\pixtext.asm), but a PC made for UEFI also lets a
; program draw pixels, with the Graphics Output Protocol. SP-DOS needs only
; one of its services: Blt, which copies a rectangle of pixels from memory to
; the screen, or fills one. Each pixel is 32 bits: blue, green and red bytes,
; and one that isn't used (0x00RRGGBB).
; ===========================================================================

section '.text' code executable readable

; ---------------------------------------------------------------------------
; gfx_info: DOS_GFXINFO. RAX = the screen's width in pixels, RDX = its
; height. Carry set if this PC's firmware can't draw pixels.
; ---------------------------------------------------------------------------
gfx_info:
        push    rbx
        sub     rsp, 32
        mov     rbx, [Graphics]
        test    rbx, rbx
        jnz     .have
        ; The one that belongs to the console's screen, if it has one;
        ; otherwise the first there is.
        mov     rax, [SystemTable]
        mov     rcx, [rax + SYSTEM_TABLE.ConOutHandle]
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.HandleProtocol], rcx, addr GraphicsGuid, addr Graphics
        test    rax, rax
        jns     .found
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.LocateProtocol], addr GraphicsGuid, 0, addr Graphics
        test    rax, rax
        js      .none
.found:
        mov     rbx, [Graphics]
        test    rbx, rbx
        jz      .none
.have:
        mov     rax, [rbx + GRAPHICS.Mode]
        test    rax, rax
        jz      .none
        mov     rdx, [rax + GRAPHICS_MODE.Info]
        test    rdx, rdx
        jz      .none
        mov     eax, [rdx + GRAPHICS_INFO.Width]
        mov     edx, [rdx + GRAPHICS_INFO.Height]
        clc
        jmp     .out
.none:
        mov     qword [Graphics], 0
        mov     eax, ERR_BAD_FUNCTION
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; gfx_mode_info: DOS_GFXMODE. RCX = a resolution's number, or -1.
;   -1: returns RAX = the one in use, RDX = how many there are.
;   A number: returns RAX = its width in pixels, RDX = its height.
; Carry set: ERR_BAD_NUMBER, or ERR_BAD_FUNCTION if there are no pixels.
; ---------------------------------------------------------------------------
gfx_mode_info:
        push    rbx
        push    rsi
        sub     rsp, 56
        mov     rbx, rcx
        call    gfx_info
        jc      .out
        mov     rcx, [Graphics]
        mov     rax, [rcx + GRAPHICS.Mode]
        mov     edx, [rax + GRAPHICS_MODE.MaxMode]
        cmp     rbx, -1
        jne     .one
        mov     eax, [rax + GRAPHICS_MODE.Mode]
        jmp     .ok
.one:
        cmp     rbx, rdx
        jae     .bad
        mov     qword [rsp + 40], 0
        uefi    [rcx + GRAPHICS.QueryMode], rcx, rbx, addr rsp + 32, addr rsp + 40
        test    rax, rax
        js      .bad
        mov     rcx, [rsp + 40]         ; the firmware's record, and ours to
        mov     ebx, [rcx + GRAPHICS_INFO.Width]        ; give back
        mov     esi, [rcx + GRAPHICS_INFO.Height]
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.FreePool], rcx
        mov     rax, rbx
        mov     rdx, rsi
.ok:
        clc
        jmp     .out
.bad:
        mov     eax, ERR_BAD_NUMBER
        stc
.out:
        lea     rsp, [rsp + 56]
        pop     rsi
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; gfx_mode_now: RAX = the number of the resolution in use.
; gfx_set_mode: RCX = a resolution's number: switch to it. Nothing is drawn.
; ---------------------------------------------------------------------------
gfx_mode_now:
        mov     rax, [Graphics]
        mov     rax, [rax + GRAPHICS.Mode]
        mov     eax, [rax + GRAPHICS_MODE.Mode]
        ret

gfx_set_mode:
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        call    gfx_mode_info
        jc      .out
        mov     rcx, [Graphics]
        uefi    [rcx + GRAPHICS.SetMode], rcx, rbx
        test    rax, rax
        jns     .out                    ; (TEST cleared the carry)
        mov     eax, ERR_FIRMWARE
        stc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; gfx_draw: DOS_BLT. If SP-DOS draws the text itself, it has to know what is
; drawn over it, and the cursor mustn't be in a copy.
; ---------------------------------------------------------------------------
gfx_draw:
        cmp     byte [PxOn], 0
        je      gfx_blt
        push    rbx
        sub     rsp, 32
        mov     rbx, rcx
        cmp     qword [rbx + BL.What], BLT_READ
        jne     .blt
        call    px_cursor_off
.blt:
        mov     rcx, rbx
        call    gfx_blt
        jc      .out
        cmp     qword [rbx + BL.What], BLT_READ
        je      .ok
        mov     rcx, rbx
        call    px_covered
.ok:
        clc
.out:
        lea     rsp, [rsp + 32]
        pop     rbx
        ret

; ---------------------------------------------------------------------------
; gfx_blt: RCX = a BL_SIZE record (see dos.inc): copy a rectangle of
; pixels to the screen, fill one with a color, or copy one from the screen.
; Carry set if it doesn't fit on the screen, or the PC can't do this.
; ---------------------------------------------------------------------------
gfx_blt:
        push    rsi
        sub     rsp, 80
        mov     rsi, rcx
        call    gfx_info
        jc      .out
        mov     rcx, [Graphics]
        mov     rdx, [rsi + BL.Pixels]
        xor     eax, eax
        mov     [rsp + 32], rax         ; where in the source
        mov     [rsp + 40], rax
        mov     [rsp + 48], rax         ; where on the destination
        mov     r9, rax
        mov     r8, [rsi + BL.What]
        mov     r10, [rsi + BL.X]
        mov     r11, [rsi + BL.Y]
        cmp     r8, BLT_READ
        je      .read
        mov     [rsp + 40], r10
        mov     [rsp + 48], r11
        jmp     .size
.read:
        mov     r9, r10
        mov     [rsp + 32], r11
        mov     [rsp + 40], rax
.size:
        mov     rax, [rsi + BL.Width]
        mov     [rsp + 56], rax
        mov     rax, [rsi + BL.Height]
        mov     [rsp + 64], rax
        mov     rax, [rsi + BL.Stride]
        mov     [rsp + 72], rax
        ; Blt(This, Pixels, What, SourceX, SourceY, X, Y, Width, Height, Stride)
        call    qword [rcx + GRAPHICS.Blt]
        test    rax, rax
        jns     .ok
        mov     eax, ERR_FIRMWARE
        stc
        jmp     .out
.ok:
        clc
.out:
        lea     rsp, [rsp + 80]
        pop     rsi
        ret

; ---------------------------------------------------------------------------
; fw_wait: DOS_WAIT. RCX = how long, in millionths of a second.
; ---------------------------------------------------------------------------
fw_wait:
        sub     rsp, 40
        mov     rax, [BootServices]
        uefi    [rax + BOOT_SERVICES.Stall], rcx
        add     rsp, 40
        clc
        ret

section '.data' data readable writeable

align 8
Graphics        dq      0               ; the Graphics Output Protocol
; EFI_GRAPHICS_OUTPUT_PROTOCOL
GraphicsGuid    dd 0x9042A9DE
                dw 0x23DC, 0x4A38
                db 0x96, 0xFB, 0x7A, 0xDE, 0xD0, 0x80, 0x51, 0x6A
