; ===========================================================================
; SP-DOS - programs\basic\graphics.asm
;
; Drawing: PSET, PRESET, LINE, CIRCLE, PAINT, DRAW, POINT, PMAP, VIEW and
; WINDOW, and GET and PUT of pictures. The PC's ports that programs use for
; colors are here too.
;
; A program's coordinates are SINGLEs. map_x and map_y turn them into pixels:
; WINDOW gives each axis a scale and an offset, and VIEW moves everything into
; its own area of the screen and cuts off what's outside.
;
; How the pixels are chosen follows libqb, the library of QB64 Phoenix
; Edition (MIT license: see docs\BASIC.SPW), down to the rounding, so that
; pictures come out as they do there and in SP Basic for Windows.
; ===========================================================================

PAINT_PIXELS    = 640 * 480

align 8
g_half          dq      0.5
g_two_pi        dq      6.2831853071795865
g_pi            dq      3.1415926535897932
g_four          dq      4.0
g_three         dq      3.0
g_one           dq      1.0
g_degree        dq      0.0174532925199433
g_tenth         dq      0.1
g_ten           dq      10.0
g_90            dq      90.0
g_abs           dq      0x7FFFFFFFFFFFFFFF
g_half_s        dd      0.5
g_two_s         dd      2.0
g_one_s         dd      1.0

; ---------------------------------------------------------------------------
; The state a mode starts with
; ---------------------------------------------------------------------------
gfx_reset:
        xor     eax, eax
        mov     [VX1], eax
        mov     [VY1], eax
        mov     [VOffX], eax
        mov     [VOffY], eax
        mov     [ClipScale], eax
        mov     eax, [PWidth]
        dec     eax
        mov     [VX2], eax
        mov     eax, [PHeight]
        dec     eax
        mov     [VY2], eax
        call    window_default
        mov     eax, [Fg]
        mov     [DrawColor], eax
; gfx_cursor_reset: the last point goes to the middle, and DRAW starts afresh.
gfx_cursor_reset:
        mov     qword [DrawTa], 0
        mov     rax, [g_one]
        mov     [DrawScale], rax
        mov     eax, [VX2]
        sub     eax, [VX1]
        inc     eax
        cvtsi2ss xmm0, eax
        mov     eax, [VY2]
        sub     eax, [VY1]
        inc     eax
        cvtsi2ss xmm1, eax
        cmp     dword [ClipScale], 2
        jne     .plain
        divss   xmm0, [ScX]
        divss   xmm1, [ScY]
        divss   xmm0, [g_two_s]
        divss   xmm1, [g_two_s]
        addss   xmm0, [SoX]
        addss   xmm1, [SoY]
        jmp     .put
.plain:
        divss   xmm0, [g_two_s]
        divss   xmm1, [g_two_s]
.put:
        movss   [GX], xmm0
        movss   [GY], xmm1
        ret

; window_default: a program's coordinates are pixels.
window_default:
        mov     eax, [g_one_s]
        mov     [ScX], eax
        mov     [ScY], eax
        xor     eax, eax
        mov     [SoX], eax
        mov     [SoY], eax
        mov     [WX1], eax
        mov     [WY1], eax
        mov     eax, [PWidth]
        dec     eax
        cvtsi2ss xmm0, eax
        movss   [WX2], xmm0
        mov     eax, [PHeight]
        dec     eax
        cvtsi2ss xmm0, eax
        movss   [WY2], xmm0
        ret

; gfx_view_set: carry set if VIEW has made the area smaller than the screen.
gfx_view_set:
        mov     eax, [VX1]
        or      eax, [VY1]
        jnz     .yes
        mov     eax, [VX2]
        inc     eax
        cmp     eax, [PWidth]
        jne     .yes
        mov     eax, [VY2]
        inc     eax
        cmp     eax, [PHeight]
        jne     .yes
        clc
        ret
.yes:
        stc
        ret

; gfx_clear_view: CLS 1, or CLS while there's a VIEW: only that area.
gfx_clear_view:
        call    back_color
        call    window_fill
        mov     byte [Dirty], 1
        jmp     gfx_cursor_reset
; window_fill: EAX = a color, for all of the WINDOW.
window_fill:
        push    rax
        movss   xmm0, [WX1]
        call    map_x
        push    rax
        movss   xmm0, [WY1]
        call    map_y
        push    rax
        movss   xmm0, [WX2]
        call    map_x
        mov     r8d, eax
        movss   xmm0, [WY2]
        call    map_y
        mov     r9d, eax
        pop     rdx
        pop     rcx
        pop     rax
        jmp     box_fill

; ---------------------------------------------------------------------------
; Helpers
; ---------------------------------------------------------------------------
; not_text: these statements don't work in SCREEN 0.
not_text:
        cmp     dword [ScrMode], 0
        je      rt_e5
        mov     byte [Dirty], 1
        ret

; map_x, map_y: XMM0 = a coordinate -> EAX = the pixel.
map_x:
        cmp     dword [ClipScale], 2
        jne     .plain
        mulss   xmm0, [ScX]
        addss   xmm0, [SoX]
.plain:
        cvtss2si eax, xmm0
        add     eax, [VOffX]
        ret
map_y:
        cmp     dword [ClipScale], 2
        jne     .plain
        mulss   xmm0, [ScY]
        addss   xmm0, [SoY]
.plain:
        cvtss2si eax, xmm0
        add     eax, [VOffY]
        ret

; last_point: ECX, EDX = the last point's pixel.
last_point:
        movss   xmm0, [GY]
        call    map_y
        mov     edx, eax
        movss   xmm0, [GX]
        call    map_x
        mov     ecx, eax
        ret

; take_point: two DOUBLEs from the stack become the last point. ECX = 1 if
; they're relative to it (STEP).
take_point:
        sub     rbp, 16
        cvtsd2ss xmm0, qword [rbp]
        cvtsd2ss xmm1, qword [rbp + 8]
        test    ecx, 1
        jz      .put
        addss   xmm0, [GX]
        addss   xmm1, [GY]
.put:
        movss   [GX], xmm0
        movss   [GY], xmm1
        ret

; arg_color: EAX = a color from the stack; carry set if it was left out.
arg_color:
        sub     rbp, 8
        mov     rax, [rbp]
        mov     rcx, 0x7FF8000000000000
        cmp     rax, rcx
        je      .missing
        cvtsd2si rax, qword [rbp]
        mov     ecx, -1                 ; (4294967295)
        cmp     rax, rcx
        jg      rt_e6
        cmp     rax, -0x80000000
        jl      rt_e6
        clc
        ret
.missing:
        stc
        ret
color_or_fg:
        call    arg_color
        jnc     .out
        mov     eax, [Fg]
.out:
        ret
; arg_double: XMM0 = a number from the stack; carry set if it was left out.
arg_double:
        sub     rbp, 8
        mov     rax, [rbp]
        mov     rcx, 0x7FF8000000000000
        cmp     rax, rcx
        je      .missing
        movsd   xmm0, [rbp]
        clc
        ret
.missing:
        stc
        ret

; plot_clip: ECX, EDX = a pixel, EAX = its color (no more than ColorMask).
plot_clip:
        cmp     ecx, [VX1]
        jl      .out
        cmp     ecx, [VX2]
        jg      .out
        cmp     edx, [VY1]
        jl      .out
        cmp     edx, [VY2]
        jg      .out
        push    rdx
        imul    edx, [PWidth]
        add     edx, ecx
        add     rdx, [ActMem]
        mov     [rdx], al
        pop     rdx
.out:
        ret

; ---------------------------------------------------------------------------
; clip_end: a line's end ECX, EDX is outside the VIEW; its other end is R8D,
; R9D. ECX, EDX = where it crosses the edge; carry set if it doesn't.
; ---------------------------------------------------------------------------
clip_end:
        mov     eax, r8d
        sub     eax, ecx
        cvtsi2sd xmm2, eax
        mov     eax, r9d
        sub     eax, edx
        cvtsi2sd xmm3, eax
        movq    xmm1, [g_abs]
        movapd  xmm4, xmm2
        andpd   xmm4, xmm1              ; XMM4 = how far across
        movapd  xmm5, xmm3
        andpd   xmm5, xmm1              ; XMM5 = how far down
        divsd   xmm2, xmm5              ; XMM2 = across for each one down
        divsd   xmm3, xmm4              ; XMM3 = down for each one across
        xorpd   xmm1, xmm1
        cvtsi2sd xmm4, ecx
        cvtsi2sd xmm5, edx
        cmp     ecx, [VX2]              ; the right edge?
        jle     .left
        comisd  xmm1, xmm2
        jbe     .left
        movapd  xmm0, xmm4
        cvtsi2sd xmm1, dword [VX2]
        subsd   xmm0, xmm1
        call    .across
        jc      .left
        mov     ecx, [VX2]
        clc
        ret
.left:
        xorpd   xmm1, xmm1
        cmp     ecx, [VX1]
        jge     .top
        comisd  xmm2, xmm1
        jbe     .top
        cvtsi2sd xmm0, dword [VX1]
        subsd   xmm0, xmm4
        call    .across
        jc      .top
        mov     ecx, [VX1]
        clc
        ret
.top:
        xorpd   xmm1, xmm1
        cmp     edx, [VY1]
        jge     .bottom
        comisd  xmm3, xmm1
        jbe     .bottom
        cvtsi2sd xmm0, dword [VY1]
        subsd   xmm0, xmm5
        call    .down
        jc      .bottom
        mov     edx, [VY1]
        clc
        ret
.bottom:
        xorpd   xmm1, xmm1
        cmp     edx, [VY2]
        jle     .none
        comisd  xmm1, xmm3
        jbe     .none
        movapd  xmm0, xmm5
        cvtsi2sd xmm1, dword [VY2]
        subsd   xmm0, xmm1
        call    .down
        jc      .none
        mov     edx, [VY2]
        clc
        ret
.none:
        stc
        ret
; .across: XMM0 = how far across to the edge -> EDX = the row there
.across:
        mulsd   xmm0, xmm3
        addsd   xmm0, xmm5
        cvtsi2sd xmm1, dword [VY1]
        comisd  xmm0, xmm1
        jb      .outside
        cvtsi2sd xmm1, dword [VY2]
        comisd  xmm1, xmm0
        jb      .outside
        cvtsd2ss xmm0, xmm0
        cvtss2si edx, xmm0
        clc
        ret
.down:
        mulsd   xmm0, xmm2
        addsd   xmm0, xmm4
        cvtsi2sd xmm1, dword [VX1]
        comisd  xmm0, xmm1
        jb      .outside
        cvtsi2sd xmm1, dword [VX2]
        comisd  xmm1, xmm0
        jb      .outside
        cvtsd2ss xmm0, xmm0
        cvtss2si ecx, xmm0
        clc
        ret
.outside:
        stc
        ret

; in_view: is the pixel ECX, EDX inside the VIEW? Carry set if not.
in_view:
        cmp     ecx, [VX1]
        jl      .no
        cmp     ecx, [VX2]
        jg      .no
        cmp     edx, [VY1]
        jl      .no
        cmp     edx, [VY2]
        jg      .no
        clc
        ret
.no:
        stc
        ret

; ---------------------------------------------------------------------------
; pixel_line: a line from the pixel ECX, EDX to R8D, R9D in LColor. LStyle is
; 16 bits, one for each pixel in turn: those with a 0 are left as they are.
; (Keeps RSI, RDI and R15.)
; ---------------------------------------------------------------------------
pixel_line:
        push    rsi
        push    rdi
        push    r15
        xor     esi, esi                ; ESI = how many pixels were cut off
        call    in_view
        jnc     .start_in
        cmp     ecx, r8d
        jne     .not_point
        cmp     edx, r9d
        je      .out
.not_point:
        cmp     ecx, [VX1]              ; both ends beyond the same edge?
        jge     .test_right
        cmp     r8d, [VX1]
        jl      .out
.test_right:
        cmp     ecx, [VX2]
        jle     .test_top
        cmp     r8d, [VX2]
        jg      .out
.test_top:
        cmp     edx, [VY1]
        jge     .test_bottom
        cmp     r9d, [VY1]
        jl      .out
.test_bottom:
        cmp     edx, [VY2]
        jle     .cut
        cmp     r9d, [VY2]
        jg      .out
.cut:
        push    rcx
        push    rdx
        call    clip_end
        pop     rdi
        pop     rax
        jc      .out
        sub     eax, ecx
        jns     .across
        neg     eax
.across:
        sub     edi, edx
        jns     .down
        neg     edi
.down:
        cmp     eax, edi
        jge     .cut_have
        mov     eax, edi
.cut_have:
        mov     esi, eax
.start_in:
        xchg    ecx, r8d                ; the same for the other end
        xchg    edx, r9d
        call    in_view
        jnc     .end_in
        call    clip_end
        jc      .out
.end_in:
        xchg    ecx, r8d
        xchg    edx, r9d

        movzx   eax, word [LStyle]
        mov     r10d, eax
        shl     eax, 16
        or      r10d, eax               ; R10 = the style, twice
        push    rcx
        mov     ecx, esi
        and     ecx, 15
        rol     r10d, cl
        pop     rcx

        ; The address of the first pixel, and a step for each axis.
        mov     edi, edx
        imul    edi, [PWidth]
        mov     r11d, [LColor]
        mov     eax, r8d
        sub     eax, ecx
        mov     r8d, eax                ; R8 = how far across (signed)
        jns     .abs_x
        neg     eax
.abs_x:
        mov     esi, eax                ; ESI = |across|
        mov     eax, r9d
        sub     eax, edx
        mov     r9d, eax                ; R9 = how far down
        jns     .abs_y
        neg     eax
.abs_y:
        cmp     esi, eax
        jg      .flat

        ; Steep: one pixel on each row.
        mov     r15d, eax
        cvtsi2ss xmm0, ecx              ; XMM0 = the column
        xorps   xmm1, xmm1
        test    eax, eax
        jz      .steep_go
        cvtsi2ss xmm1, r8d
        cvtsi2ss xmm2, eax
        divss   xmm1, xmm2
.steep_go:
        mov     esi, [PWidth]
        movsxd  rsi, esi
        test    r9d, r9d
        jns     .steep_down
        neg     rsi
.steep_down:
        add     rdi, [ActMem]
.steep_next:
        rol     r10d, 1
        test    r10d, 1
        jz      .steep_skip
        movaps  xmm2, xmm0
        addss   xmm2, [g_half_s]
        cvttss2si eax, xmm2
        mov     [rdi + rax], r11b
.steep_skip:
        add     rdi, rsi
        addss   xmm0, xmm1
        dec     r15d
        jns     .steep_next
        jmp     .out

.flat:  ; Flat: one pixel in each column.
        mov     r15d, esi
        cvtsi2ss xmm0, edx              ; XMM0 = the row
        cvtsi2ss xmm1, r9d
        cvtsi2ss xmm2, esi
        divss   xmm1, xmm2
        mov     esi, 1
        test    r8d, r8d
        jns     .flat_right
        neg     rsi
.flat_right:
        mov     edi, ecx
        add     rdi, [ActMem]
.flat_next:
        rol     r10d, 1
        test    r10d, 1
        jz      .flat_skip
        movaps  xmm2, xmm0
        addss   xmm2, [g_half_s]
        cvttss2si eax, xmm2
        imul    eax, [PWidth]
        mov     [rdi + rax], r11b
.flat_skip:
        add     rdi, rsi
        addss   xmm0, xmm1
        dec     r15d
        jns     .flat_next
.out:
        pop     r15
        pop     rdi
        pop     rsi
        ret

; box_fill: EAX = a color, ECX, EDX and R8D, R9D = two corners. (Keeps RSI,
; RDI and R15.)
box_fill:
        and     eax, [ColorMask]
        cmp     ecx, r8d
        jle     .x
        xchg    ecx, r8d
.x:
        cmp     edx, r9d
        jle     .y
        xchg    edx, r9d
.y:
        cmp     r8d, [VX1]
        jl      .out
        cmp     ecx, [VX2]
        jg      .out
        cmp     r9d, [VY1]
        jl      .out
        cmp     edx, [VY2]
        jg      .out
        cmp     ecx, [VX1]
        jge     .left
        mov     ecx, [VX1]
.left:
        cmp     edx, [VY1]
        jge     .top
        mov     edx, [VY1]
.top:
        cmp     r8d, [VX2]
        jle     .right
        mov     r8d, [VX2]
.right:
        cmp     r9d, [VY2]
        jle     .bottom
        mov     r9d, [VY2]
.bottom:
        push    rdi
        sub     r8d, ecx
        inc     r8d                     ; R8 = how many on each row
        sub     r9d, edx
        inc     r9d                     ; R9 = how many rows
        imul    edx, [PWidth]
        add     edx, ecx
        add     rdx, [ActMem]
.row:
        mov     rdi, rdx
        mov     ecx, r8d
        rep     stosb
        mov     ecx, [PWidth]
        add     rdx, rcx
        dec     r9d
        jnz     .row
        pop     rdi
.out:
        ret

; ---------------------------------------------------------------------------
; PSET, PRESET and LINE
; ---------------------------------------------------------------------------
op_pset:
        call    not_text
        call    color_or_fg
        jmp     pset_point
op_preset:
        call    not_text
        call    arg_color
        jnc     pset_point
        call    back_color
pset_point:
        mov     [DrawColor], eax
        cell    rcx
        call    take_point
        call    last_point
        mov     eax, [DrawColor]
        and     eax, [ColorMask]
        call    plot_clip
        next

; LINE: in the next cell 1 = STEP, 2 = STEP at the end, 4 = no start, 8 = B,
; 16 = BF.
op_line:
        call    not_text
        cell    r15
        call    arg_color
        jnc     .style
        mov     eax, 0xFFFF
.style:
        mov     [LStyle], eax
        call    color_or_fg
        mov     [DrawColor], eax
        and     eax, [ColorMask]
        mov     [LColor], eax
        sub     rbp, 16
        test    r15d, 4
        jz      .start
        sub     rbp, 16
        jmp     .started
.start:
        mov     ecx, r15d
        call    take_point
.started:
        call    last_point
        mov     [LX1], ecx
        mov     [LY1], edx
        add     rbp, 32
        mov     ecx, r15d
        shr     ecx, 1
        call    take_point
        sub     rbp, 16
        call    last_point
        mov     [LX2], ecx
        mov     [LY2], edx
        test    r15d, 16
        jnz     .filled
        test    r15d, 8
        jnz     .box
        mov     r8d, ecx
        mov     r9d, edx
        mov     ecx, [LX1]
        mov     edx, [LY1]
        call    pixel_line
        next
.filled:
        mov     r8d, ecx
        mov     r9d, edx
        mov     ecx, [LX1]
        mov     edx, [LY1]
        mov     eax, [LColor]
        call    box_fill
        next
.box:
        mov     ecx, [LX1]
        mov     edx, [LY1]
        mov     r8d, [LX2]
        mov     r9d, edx
        call    pixel_line
        mov     ecx, [LX2]
        mov     edx, [LY1]
        mov     r8d, ecx
        mov     r9d, [LY2]
        call    pixel_line
        mov     ecx, [LX2]
        mov     edx, [LY2]
        mov     r8d, [LX1]
        mov     r9d, edx
        call    pixel_line
        mov     ecx, [LX1]
        mov     edx, [LY2]
        mov     r8d, ecx
        mov     r9d, [LY1]
        call    pixel_line
        next

; ---------------------------------------------------------------------------
; CIRCLE: a quarter of it is worked out, and the other three mirror it.
; ---------------------------------------------------------------------------
op_circle:
        call    not_text
        mov     dword [LStyle], 0xFFFF
        call    arg_double              ; the aspect
        jnc     .aspect_put
        mov     eax, [PHeight]          ; what makes it look round
        cvtsi2sd xmm0, eax
        mov     eax, [PWidth]
        cvtsi2sd xmm1, eax
        divsd   xmm0, xmm1
        mulsd   xmm0, [g_four]
        divsd   xmm0, [g_three]
.aspect_put:
        movsd   [CAspect], xmm0
        xor     r15d, r15d              ; R15: 1 a line to the start, 2 from the
        call    arg_double              ; end, 4 what's between them isn't drawn
        jnc     .end
        movsd   xmm0, [g_two_pi]
.end:
        xorpd   xmm1, xmm1
        comisd  xmm1, xmm0
        jbe     .end_put
        or      r15d, 2
        subsd   xmm1, xmm0
        movapd  xmm0, xmm1
.end_put:
        movsd   [CEnd], xmm0
        call    arg_double
        jnc     .start
        xorpd   xmm0, xmm0
.start:
        xorpd   xmm1, xmm1
        comisd  xmm1, xmm0
        jbe     .start_put
        or      r15d, 1
        subsd   xmm1, xmm0
        movapd  xmm0, xmm1
.start_put:
        movsd   [CStart], xmm0
        comisd  xmm0, [g_two_pi]
        ja      rt_e5
        movsd   xmm1, [CEnd]
        comisd  xmm1, [g_two_pi]
        ja      rt_e5
        comisd  xmm0, xmm1
        jbe     .angles
        movsd   [CStart], xmm1
        movsd   [CEnd], xmm0
        mov     eax, r15d               ; (the lines change places too)
        mov     ecx, r15d
        shl     eax, 1
        shr     ecx, 1
        or      eax, ecx
        and     eax, 3
        or      eax, 4
        mov     r15d, eax
.angles:
        call    color_or_fg
        mov     [CColor], eax
        sub     rbp, 8
        movsd   xmm2, [rbp]             ; XMM2 = the radius
        sub     rbp, 16
        movsd   xmm0, [rbp]
        movsd   xmm1, [rbp + 8]
        cell    rcx
        test    ecx, ecx
        jz      .place
        cvtss2sd xmm3, [GX]
        addsd   xmm0, xmm3
        cvtss2sd xmm3, [GY]
        addsd   xmm1, xmm3
.place:
        cvtsd2ss xmm3, xmm0
        movss   [GX], xmm3
        cvtsd2ss xmm3, xmm1
        movss   [GY], xmm3
        addsd   xmm2, xmm0              ; XMM2 = its right side
        cmp     dword [ClipScale], 0
        je      .mapped
        cmp     dword [ClipScale], 2
        jne     .moved
        cvtss2sd xmm3, [ScX]
        cvtss2sd xmm4, [SoX]
        mulsd   xmm0, xmm3
        addsd   xmm0, xmm4
        mulsd   xmm2, xmm3
        addsd   xmm2, xmm4
        cvtss2sd xmm3, [ScY]
        cvtss2sd xmm4, [SoY]
        mulsd   xmm1, xmm3
        addsd   xmm1, xmm4
.moved:
        cvtsi2sd xmm3, dword [VOffX]
        addsd   xmm0, xmm3
        addsd   xmm2, xmm3
        cvtsi2sd xmm3, dword [VOffY]
        addsd   xmm1, xmm3
.mapped:
        movsd   [CX0], xmm0
        movsd   [CY0], xmm1
        subsd   xmm2, xmm0
        movq    xmm3, [g_abs]
        andpd   xmm2, xmm3
        movsd   [CXSpan], xmm2
        movsd   [CYSpan], xmm2
        movsd   [CRadius], xmm2
        call    .round
        mov     [CIX], eax
        movapd  xmm0, xmm1
        call    .round
        mov     [CIY], eax

        ; A circle that isn't as wide as it's high
        movsd   xmm0, [CAspect]
        movsd   xmm1, [g_one]
        xorpd   xmm3, xmm3
        comisd  xmm0, xmm3
        jb      .negative
        comisd  xmm0, xmm1
        ja      .narrow
        mulsd   xmm2, xmm0
        movsd   [CYSpan], xmm2
        jmp     .spans
.narrow:
        divsd   xmm2, xmm0
        movsd   [CXSpan], xmm2
        jmp     .spans
.negative:
        addsd   xmm0, xmm1
        comisd  xmm0, xmm3
        jbe     .spans
        mulsd   xmm2, xmm0
        movsd   [CYSpan], xmm2
.spans:
        ; None of it on the screen?
        movsd   xmm0, [CX0]
        addsd   xmm0, [CXSpan]
        addsd   xmm0, [g_half]
        cvtsi2sd xmm1, dword [VX1]
        comisd  xmm1, xmm0
        ja      .done
        movsd   xmm0, [CY0]
        addsd   xmm0, [CYSpan]
        addsd   xmm0, [g_half]
        cvtsi2sd xmm1, dword [VY1]
        comisd  xmm1, xmm0
        ja      .done
        movsd   xmm0, [CX0]
        subsd   xmm0, [CXSpan]
        subsd   xmm0, [g_half]
        cvtsi2sd xmm1, dword [VX2]
        comisd  xmm0, xmm1
        ja      .done
        movsd   xmm0, [CY0]
        subsd   xmm0, [CYSpan]
        subsd   xmm0, [g_half]
        cvtsi2sd xmm1, dword [VY2]
        comisd  xmm0, xmm1
        ja      .done

        mov     eax, [CColor]
        mov     [DrawColor], eax
        and     eax, [ColorMask]
        mov     [LColor], eax
        test    r15d, 1
        jz      .arc
        lea     rcx, [CStart]
        call    .spoke
.arc:
        movsd   xmm0, [g_two_pi]
        mulsd   xmm0, [CRadius]
        divsd   xmm0, [g_four]
        addsd   xmm0, [g_half]
        cvttsd2si edi, xmm0             ; EDI = pixels in a quarter
        xorpd   xmm0, xmm0
        movsd   [CArc1], xmm0
        movsd   xmm1, [g_pi]
        movsd   [CArc2], xmm1
        movsd   [CArc3], xmm1
        movsd   xmm0, [g_two_pi]
        movsd   [CArc4], xmm0
        mulsd   xmm1, [g_half]
        cvtsi2sd xmm0, edi
        divsd   xmm1, xmm0
        movsd   [CStep], xmm1
        fld     qword [CStep]
        fsincos
        fstp    qword [CCos]
        fstp    qword [CSin]
        mov     rax, [g_one]
        mov     [CPX], rax
        mov     qword [CPY], 0
        xor     esi, esi                ; ESI = how many have been done
.next:
        movsd   xmm0, [CPX]
        mulsd   xmm0, [CXSpan]
        addsd   xmm0, [g_half]
        cvttsd2si ecx, xmm0
        movsd   xmm0, [CPY]
        mulsd   xmm0, [CYSpan]
        subsd   xmm0, [g_half]
        cvttsd2si edx, xmm0
        test    esi, esi
        jnz     .far
        mov     [CLX], ecx
        mov     [CLY], edx
        jmp     .plot
.far:
        ; A pixel is drawn once the curve is two away from the last one drawn.
        mov     eax, ecx
        sub     eax, [CPrevX]
        inc     eax
        cmp     eax, 2
        ja      .plot
        mov     eax, edx
        sub     eax, [CPrevY]
        inc     eax
        cmp     eax, 2
        jbe     .step
.plot:
        push    rcx
        push    rdx
        call    .four
        pop     rdx
        pop     rcx
        mov     eax, [CLX]
        mov     [CPrevX], eax
        mov     eax, [CLY]
        mov     [CPrevY], eax
.step:
        mov     [CLX], ecx
        mov     [CLY], edx
        inc     esi
        cmp     esi, edi
        jg      .last
        movsd   xmm0, [CPX]
        movsd   xmm1, [CPY]
        movapd  xmm2, xmm0
        mulsd   xmm2, [CCos]
        movapd  xmm3, xmm1
        mulsd   xmm3, [CSin]
        addsd   xmm2, xmm3
        mulsd   xmm1, [CCos]
        mulsd   xmm0, [CSin]
        subsd   xmm1, xmm0
        movsd   [CPX], xmm2
        movsd   [CPY], xmm1
        movsd   xmm4, [CStep]
        movsd   xmm0, [CArc1]
        addsd   xmm0, xmm4
        movsd   [CArc1], xmm0
        movsd   xmm0, [CArc2]
        subsd   xmm0, xmm4
        movsd   [CArc2], xmm0
        movsd   xmm0, [CArc3]
        addsd   xmm0, xmm4
        movsd   [CArc3], xmm0
        movsd   xmm0, [CArc4]
        subsd   xmm0, xmm4
        movsd   [CArc4], xmm0
        jmp     .next
.last:
        call    .four
        test    r15d, 2
        jz      .done
        lea     rcx, [CEnd]
        call    .spoke
.done:
        next

; .round: XMM0 -> EAX, halves away from 0
.round:
        xorpd   xmm3, xmm3
        comisd  xmm3, xmm0
        ja      .below
        addsd   xmm0, [g_half]
        cvttsd2si eax, xmm0
        ret
.below:
        subsd   xmm0, [g_half]
        cvttsd2si eax, xmm0
        ret
; .spoke: a line from the middle to the angle at RCX
.spoke:
        fld     qword [rcx]
        fsincos
        fstp    qword [CPX]
        fstp    qword [CPY]
        movsd   xmm0, [CPX]
        mulsd   xmm0, [CXSpan]
        addsd   xmm0, [g_half]
        cvttsd2si r8d, xmm0
        movsd   xmm0, [CPY]
        mulsd   xmm0, [CYSpan]
        subsd   xmm0, [g_half]
        cvttsd2si eax, xmm0
        mov     ecx, [CIX]
        mov     edx, [CIY]
        add     r8d, ecx
        mov     r9d, edx
        sub     r9d, eax
        jmp     pixel_line
; .four: the pixel CLX, CLY away from the middle, in each quarter
.four:
        movsd   xmm0, [CArc1]
        call    .wanted
        jc      .two
        mov     ecx, [CIX]
        add     ecx, [CLX]
        mov     edx, [CIY]
        add     edx, [CLY]
        call    .pixel
.two:
        movsd   xmm0, [CArc2]
        call    .wanted
        jc      .three
        mov     ecx, [CIX]
        sub     ecx, [CLX]
        mov     edx, [CIY]
        add     edx, [CLY]
        call    .pixel
.three:
        movsd   xmm0, [CArc3]
        call    .wanted
        jc      .fourth
        mov     ecx, [CIX]
        sub     ecx, [CLX]
        mov     edx, [CIY]
        sub     edx, [CLY]
        call    .pixel
.fourth:
        movsd   xmm0, [CArc4]
        call    .wanted
        jc      .four_out
        mov     ecx, [CIX]
        add     ecx, [CLX]
        mov     edx, [CIY]
        sub     edx, [CLY]
.pixel:
        mov     eax, [LColor]
        jmp     plot_clip
.four_out:
        ret
; .wanted: carry set if the angle XMM0 isn't part of the arc
.wanted:
        test    r15d, 4
        jnz     .not_between
        comisd  xmm0, [CStart]
        jb      .no
        movsd   xmm1, [CEnd]
        comisd  xmm1, xmm0
        jb      .no
.yes:
        clc
        ret
.not_between:
        movsd   xmm1, [CStart]
        comisd  xmm1, xmm0
        jae     .yes
        comisd  xmm0, [CEnd]
        jae     .yes
.no:
        stc
        ret

; ---------------------------------------------------------------------------
; PAINT. TileW (1, 4 or 8) by TileH pixels are in RecBuf, 8 bytes for a row;
; a color on its own is a tile of one pixel.
; ---------------------------------------------------------------------------
op_paint:
        call    not_text
        cell    r15                     ; 1 = STEP, 2 = there's a tile
        call    arg_color
        mov     [PBorder], eax
        setnc   [PHasBorder]
        test    r15d, 2
        jnz     .tile
        call    color_or_fg
        call    paint_color
        jmp     .go
.tile:
        vpop    rsi
        push    rsi
        mov     edx, 0
        test    rsi, rsi
        jz      rt_e5
        mov     edx, [rsi + STR.Len]    ; EDX = its length
        add     rsi, STR_TEXT
        test    edx, edx
        jz      rt_e5
        cmp     edx, 8000
        ja      rt_e5
        mov     dword [TileW], 8
        mov     [TileH], edx
        lea     rdi, [RecBuf]
        mov     eax, [ColorMask]
        cmp     eax, 3
        je      .tile_2
        ja      .tile_more
.tile_1:                                ; a bit for each pixel
        lodsb
        mov     ecx, 8
.bit_1:
        rol     al, 1
        mov     ah, al
        and     ah, 1
        mov     [rdi], ah
        inc     rdi
        dec     ecx
        jnz     .bit_1
        dec     edx
        jnz     .tile_1
        jmp     .tile_done
.tile_2:
        mov     dword [TileW], 4
.byte_2:
        lodsb
        mov     ecx, 8
.bit_2:
        rol     al, 2
        mov     ah, al
        and     ah, 3
        mov     [rdi], ah
        inc     rdi
        dec     ecx
        jnz     .bit_2
        dec     edx
        jnz     .byte_2
        jmp     .tile_done
.tile_more:
        cmp     eax, 255
        je      .tile_8
        lea     eax, [edx + 3]          ; four bytes for a row: a bit of the
        shr     eax, 2                  ; color in each
        mov     [TileH], eax
        mov     r8d, eax
.row_4:
        xor     eax, eax
        mov     qword [rdi], rax
        mov     r9d, 1                  ; R9 = this byte's bit
.plane:
        test    edx, edx
        jz      .plane_next
        dec     edx
        lodsb
        xor     ecx, ecx
.bit_4:
        rol     al, 1
        test    al, 1
        jz      .bit_next
        or      [rdi + rcx], r9b
.bit_next:
        inc     ecx
        cmp     ecx, 8
        jb      .bit_4
.plane_next:
        shl     r9d, 1
        cmp     r9d, 16
        jb      .plane
        add     rdi, 8
        dec     r8d
        jnz     .row_4
        jmp     .tile_done
.tile_8:
        mov     dword [TileW], 1
.byte_8:
        lodsb
        mov     [rdi], al
        add     rdi, 8
        dec     edx
        jnz     .byte_8
.tile_done:
        pop     rcx
        call    str_release
.go:
        mov     ecx, r15d
        call    take_point
        call    paint_area
        next

; paint_color: EAX = a color to paint with. The border's the same if there's
; none.
paint_color:
        and     eax, [ColorMask]
        mov     [DrawColor], eax
        mov     [RecBuf], al
        mov     dword [TileW], 1
        mov     dword [TileH], 1
        cmp     byte [PHasBorder], 0
        jne     .out
        mov     [PBorder], eax
        mov     byte [PHasBorder], 1
.out:
        ret

; paint_area: from the last point on, as far as the border; with a tile and no
; border, as far as the color there goes.
paint_area:
        mov     eax, [ColorMask]
        and     [PBorder], eax
        cmp     qword [PaintMem], 0
        jne     .memory
        sys     DOS_ALLOC, PAINT_PIXELS * 5 + 16
        jc      out_of_memory
        mov     [PaintMem], rax
.memory:
        call    last_point
        call    in_view
        jc      .out
        push    rsi
        push    rdi
        push    r15
        push    rcx
        mov     rdi, [PaintMem]
        mov     ecx, PAINT_PIXELS / 8
        xor     eax, eax
        rep     stosq
        pop     rcx
        mov     r8, [PaintMem]          ; R8 = a byte for each pixel: seen?
        mov     r9, [ActMem]            ; R9 = the pixels
        lea     r10, [r8 + PAINT_PIXELS] ; R10 = those still to look around
        mov     r11, r10
        mov     eax, edx
        imul    eax, [PWidth]
        add     eax, ecx
        movzx   eax, byte [r9 + rax]
        mov     [PStart], eax
        call    .visit
.next:
        cmp     r10, r11
        je      .done
        sub     r10, 4
        movzx   esi, word [r10]
        movzx   edi, word [r10 + 2]
        lea     ecx, [esi - 1]
        mov     edx, edi
        call    .visit
        lea     ecx, [esi + 1]
        mov     edx, edi
        call    .visit
        mov     ecx, esi
        lea     edx, [edi - 1]
        call    .visit
        mov     ecx, esi
        lea     edx, [edi + 1]
        call    .visit
        jmp     .next
.done:
        pop     r15
        pop     rdi
        pop     rsi
.out:
        ret
.visit:
        cmp     ecx, [VX1]
        jl      .visited
        cmp     ecx, [VX2]
        jg      .visited
        cmp     edx, [VY1]
        jl      .visited
        cmp     edx, [VY2]
        jg      .visited
        mov     r15d, edx
        imul    r15d, [PWidth]
        add     r15d, ecx
        cmp     byte [r8 + r15], 0
        jne     .visited
        mov     byte [r8 + r15], 1
        movzx   eax, byte [r9 + r15]
        cmp     byte [PHasBorder], 0
        je      .same
        cmp     eax, [PBorder]
        je      .visited
        jmp     .inside
.same:
        cmp     eax, [PStart]
        jne     .visited
.inside:
        mov     [r10], cx
        mov     [r10 + 2], dx
        add     r10, 4
        mov     eax, edx
        xor     edx, edx
        div     dword [TileH]
        mov     eax, [TileW]
        dec     eax
        and     eax, ecx
        lea     eax, [eax + edx * 8]
        lea     rdx, [RecBuf]
        mov     al, [rdx + rax]
        mov     [r9 + r15], al
.visited:
        ret

; ---------------------------------------------------------------------------
; DRAW. RSI = where we are in the string, RDI = its end, R15 = the string.
; ---------------------------------------------------------------------------
op_draw:
        call    not_text
        vpop    r15
        test    r15, r15
        jz      .nothing
        lea     rsi, [r15 + STR_TEXT]
        mov     edi, [r15 + STR.Len]
        add     rdi, rsi
        mov     dword [LStyle], 0xFFFF
        mov     eax, [DrawColor]
        and     eax, [ColorMask]
        mov     [LColor], eax
        mov     word [DPrefixB], 0      ; (and DPrefixN)
        movsd   xmm0, [g_three]         ; DRatio = how wide a pixel is
        cvtsi2sd xmm1, dword [PHeight]
        divsd   xmm0, xmm1
        cvtsi2sd xmm1, dword [PWidth]
        mulsd   xmm0, xmm1
        movsd   xmm1, [g_four]
        divsd   xmm1, xmm0
        movsd   [DRatio], xmm1
        movsd   xmm0, [g_one]
        divsd   xmm0, xmm1
        movsd   [DInverse], xmm0
        call    .directions
        cvtss2sd xmm0, [GX]
        cvtss2sd xmm1, [GY]
        cmp     dword [ClipScale], 2
        jne     .moved
        cvtss2sd xmm2, [ScX]
        mulsd   xmm0, xmm2
        cvtss2sd xmm2, [SoX]
        addsd   xmm0, xmm2
        cvtss2sd xmm2, [ScY]
        mulsd   xmm1, xmm2
        cvtss2sd xmm2, [SoY]
        addsd   xmm1, xmm2
.moved:
        cvtsi2sd xmm2, dword [VOffX]
        addsd   xmm0, xmm2
        cvtsi2sd xmm2, dword [VOffY]
        addsd   xmm1, xmm2
        movsd   [DPX], xmm0
        movsd   [DPY], xmm1

.command:
        cmp     rsi, rdi
        jae     .finished
        movzx   eax, byte [rsi]
        inc     rsi
        cmp     al, 'a'
        jb      .upper
        sub     al, 32
.upper:
        cmp     al, ' '
        je      .command
        cmp     al, 9
        je      .command
        cmp     al, ';'
        je      .command
        lea     rdx, [DVx]
        cmp     al, 'U'
        je      .along
        cmp     al, 'D'
        je      .against
        lea     rdx, [DHx]
        cmp     al, 'R'
        je      .along
        cmp     al, 'L'
        je      .against
        lea     rdx, [DEx]
        cmp     al, 'E'
        je      .along
        cmp     al, 'G'
        je      .against
        lea     rdx, [DFx]
        cmp     al, 'F'
        je      .along
        cmp     al, 'H'
        je      .against
        cmp     al, 'M'
        je      .move
        cmp     al, 'T'
        je      .turn
        cmp     al, 'C'
        je      .color
        cmp     al, 'S'
        je      .scale
        cmp     al, 'A'
        je      .quarter
        cmp     al, 'P'
        je      .paint
        mov     byte [DPrefixB], 1
        cmp     al, 'B'
        je      .command
        mov     byte [DPrefixB], 0
        mov     byte [DPrefixN], 1
        cmp     al, 'N'
        je      .command
        jmp     rt_e5
.finished:
        movsd   xmm0, [DPX]
        movsd   xmm1, [DPY]
        call    .to_world
        movss   [GX], xmm0
        movss   [GY], xmm1
        mov     rcx, r15
        call    str_release
.nothing:
        next

; one of the eight directions: RDX = it, for one unit
.along:
        movsd   xmm3, [g_one]
        jmp     .direction
.against:
        xorpd   xmm3, xmm3
        subsd   xmm3, [g_one]
.direction:
        push    rdx
        movsd   [DSign], xmm3
        call    .number
        test    ecx, 2
        jnz     rt_e5
        test    ecx, 1
        jz      .units
        movsd   xmm0, [g_one]
.units:
        pop     rdx
        movsd   xmm1, [rdx]
        mulsd   xmm1, [DSign]
        mulsd   xmm1, xmm0
        mulsd   xmm1, [DInverse]
        movsd   xmm2, [rdx + 8]
        mulsd   xmm2, [DSign]
        mulsd   xmm2, xmm0
        mulsd   xmm1, [DrawScale]
        mulsd   xmm2, [DrawScale]
        addsd   xmm1, [DPX]
        addsd   xmm2, [DPY]
; .to: a line to XMM1, XMM2
.to:
        movsd   [DNX], xmm1
        movsd   [DNY], xmm2
        cmp     byte [DPrefixB], 0
        jne     .to_move
        cvtsd2si ecx, [DPX]
        cvtsd2si edx, [DPY]
        cvtsd2si r8d, [DNX]
        cvtsd2si r9d, [DNY]
        call    pixel_line
.to_move:
        cmp     byte [DPrefixN], 0
        jne     .to_done
        mov     rax, [DNX]
        mov     [DPX], rax
        mov     rax, [DNY]
        mov     [DPY], rax
.to_done:
        mov     word [DPrefixB], 0
        jmp     .command

.move:
        call    .first
        xor     edx, edx
        cmp     al, '+'
        je      .move_by
        cmp     al, '-'
        jne     .move_to
.move_by:
        inc     edx
.move_to:
        push    rdx
        call    .need_number
        movsd   [DNX], xmm0
        call    .comma
        call    .need_number
        movapd  xmm2, xmm0
        movsd   xmm1, [DNX]
        pop     rdx
        test    edx, edx
        jz      .to
        movapd  xmm3, xmm1              ; XMM1, XMM2 = how far, before turning
        mulsd   xmm3, [DInverse]
        mulsd   xmm3, [DHx]
        movapd  xmm4, xmm2
        mulsd   xmm4, [DInverse]
        mulsd   xmm4, [DVx]
        subsd   xmm3, xmm4
        mulsd   xmm1, [DHy]
        mulsd   xmm2, [DVy]
        subsd   xmm1, xmm2
        movapd  xmm2, xmm1
        movapd  xmm1, xmm3
        mulsd   xmm1, [DrawScale]
        mulsd   xmm2, [DrawScale]
        addsd   xmm1, [DPX]
        addsd   xmm2, [DPY]
        jmp     .to

.turn:
        call    .first
        or      al, 32
        cmp     al, 'a'
        jne     rt_e5
        inc     rsi
        call    .need_number
        movsd   [DrawTa], xmm0
        call    .directions
        jmp     .command
.quarter:
        call    .need_whole
        cmp     rax, 3
        ja      rt_e5
        cvtsi2sd xmm0, eax
        mulsd   xmm0, [g_90]
        movsd   [DrawTa], xmm0
        call    .directions
        jmp     .command
.color:
        call    .need_whole
        mov     [DrawColor], eax
        and     eax, [ColorMask]
        mov     [LColor], eax
        jmp     .command
.scale:
        call    .need_number
        xorpd   xmm1, xmm1
        comisd  xmm1, xmm0
        ja      rt_e5
        divsd   xmm0, [g_four]
        movsd   [DrawScale], xmm0
        jmp     .command
.paint:
        call    .need_whole
        push    rax
        call    .comma
        call    .need_whole
        mov     [PBorder], eax
        mov     byte [PHasBorder], 1
        pop     rax
        call    paint_color
        mov     [LColor], eax
        movsd   xmm0, [DPX]
        movsd   xmm1, [DPY]
        call    .to_world
        movss   [GX], xmm0
        movss   [GY], xmm1
        call    paint_area
        jmp     .command

; .first: AL = the next character that isn't a space
.first:
        cmp     rsi, rdi
        jae     rt_e5
        mov     al, [rsi]
        cmp     al, ' '
        je      .first_skip
        cmp     al, 9
        je      .first_skip
        ret
.first_skip:
        inc     rsi
        jmp     .first
.comma:
        cmp     rsi, rdi
        jae     rt_e5
        cmp     byte [rsi], ','
        jne     rt_e5
        inc     rsi
        ret
.need_number:
        call    .number
        test    ecx, ecx
        jnz     rt_e5
        ret
.need_whole:
        call    .need_number
        cvttsd2si rax, xmm0
        cvtsi2sd xmm1, rax
        comisd  xmm0, xmm1
        jne     rt_e5
        ret

; .number: XMM0 = the number at RSI; ECX = 1 if there is none, 2 if it's wrong
.number:
        xorpd   xmm0, xmm0
        xorpd   xmm2, xmm2              ; XMM2 = what a digit after the point counts
        movsd   xmm3, [g_one]
        mov     ecx, 1
        xor     edx, edx                ; EDX = 1 after the point
.digit:
        cmp     rsi, rdi
        jae     .number_end
        movzx   eax, byte [rsi]
        cmp     al, ' '
        je      .number_next
        cmp     al, 9
        je      .number_next
        cmp     al, '-'
        je      .sign
        cmp     al, '+'
        je      .sign
        cmp     al, '.'
        je      .point
        cmp     al, '='                 ; (=VARPTR$ isn't in SP Basic)
        je      .wrong
        sub     al, '0'
        cmp     al, 9
        ja      .number_end
        cvtsi2sd xmm1, eax
        xor     ecx, ecx
        test    edx, edx
        jnz     .fraction
        mulsd   xmm0, [g_ten]
        addsd   xmm0, xmm1
        jmp     .number_next
.fraction:
        mulsd   xmm1, xmm2
        addsd   xmm0, xmm1
        divsd   xmm2, [g_ten]
.number_next:
        inc     rsi
        jmp     .digit
.sign:
        test    edx, edx
        jnz     .number_end
        test    ecx, 1
        jz      .number_end
        cmp     al, '-'
        jne     .sign_put
        xorpd   xmm1, xmm1
        subsd   xmm1, xmm3
        movapd  xmm3, xmm1
.sign_put:
        mov     ecx, 3
        jmp     .number_next
.point:
        test    edx, edx
        jnz     .number_end
        inc     edx
        movsd   xmm2, [g_tenth]
        test    ecx, 1
        jnz     .number_next
        or      ecx, 2                  ; (a number can't end with it)
        jmp     .number_next
.wrong:
        mov     ecx, 2
.number_end:
        mulsd   xmm0, xmm3
        ret

; .to_world: XMM0, XMM1 = a pixel -> the program's coordinates, as SINGLEs
.to_world:
        cvtsi2sd xmm2, dword [VOffX]
        subsd   xmm0, xmm2
        cvtsi2sd xmm2, dword [VOffY]
        subsd   xmm1, xmm2
        cmp     dword [ClipScale], 2
        jne     .world_have
        cvtss2sd xmm2, [SoX]
        subsd   xmm0, xmm2
        cvtss2sd xmm2, [ScX]
        divsd   xmm0, xmm2
        cvtss2sd xmm2, [SoY]
        subsd   xmm1, xmm2
        cvtss2sd xmm2, [ScY]
        divsd   xmm1, xmm2
.world_have:
        cvtsd2ss xmm0, xmm0
        cvtsd2ss xmm1, xmm1
        ret

; .directions: up, right, up to the right and down to the right, turned by TA
.directions:
        xorpd   xmm0, xmm0
        movsd   xmm1, [g_one]
        movapd  xmm2, xmm0
        subsd   xmm2, xmm1
        movsd   xmm3, [DRatio]
        movsd   [DVx], xmm0
        movsd   [DVy], xmm2
        movsd   [DHx], xmm3
        movsd   [DHy], xmm0
        movsd   [DEx], xmm3
        movsd   [DEy], xmm2
        movsd   [DFx], xmm3
        movsd   [DFy], xmm1
        movsd   xmm1, [DrawTa]
        comisd  xmm1, xmm0
        je      .unturned
        mulsd   xmm1, [g_degree]
        movsd   [CPX], xmm1
        fld     qword [CPX]
        fsincos
        fstp    qword [CCos]
        fstp    qword [CSin]
        lea     rdx, [DVx]
        mov     ecx, 4
.rotate:
        movsd   xmm0, [rdx]
        movsd   xmm1, [rdx + 8]
        movapd  xmm2, xmm0
        mulsd   xmm2, [CCos]
        movapd  xmm3, xmm1
        mulsd   xmm3, [CSin]
        addsd   xmm2, xmm3
        mulsd   xmm1, [CCos]
        mulsd   xmm0, [CSin]
        subsd   xmm1, xmm0
        movsd   [rdx], xmm2
        movsd   [rdx + 8], xmm1
        add     rdx, 16
        dec     ecx
        jnz     .rotate
.unturned:
        ret

; ---------------------------------------------------------------------------
; POINT and PMAP
; ---------------------------------------------------------------------------
op_point:
        call    not_text
        sub     rbp, 16
        cvtsd2ss xmm0, qword [rbp]
        call    map_x
        mov     ecx, eax
        cvtsd2ss xmm0, qword [rbp + 8]
        call    map_y
        mov     edx, eax
        call    in_view
        mov     rax, -1
        jc      .have
        imul    edx, [PWidth]
        add     edx, ecx
        add     rdx, [ActMem]
        movzx   eax, byte [rdx]
.have:
        vpush   rax
        next

op_point_fn:
        call    not_text
        call    arg_long
        cmp     eax, 3
        ja      rt_e5
        movss   xmm0, [GX]
        cmp     eax, 2
        je      .have
        test    eax, eax
        jz      .x
        movss   xmm0, [GY]
        cmp     eax, 3
        je      .have
        cmp     dword [ClipScale], 2
        jne     .whole
        mulss   xmm0, [ScY]
        addss   xmm0, [SoY]
        jmp     .whole
.x:
        cmp     dword [ClipScale], 2
        jne     .whole
        mulss   xmm0, [ScX]
        addss   xmm0, [SoX]
.whole:
        cvtss2si eax, xmm0
        cvtsi2ss xmm0, eax
.have:
        movd    eax, xmm0
        vpush   rax
        next

op_pmap:
        call    not_text
        call    arg_long
        sub     rbp, 8
        cvtsd2ss xmm0, qword [rbp]
        cmp     eax, 3
        ja      rt_e5
        lea     rdx, [ScX]              ; RDX = the scale, the offset 8 after it
        test    eax, 1
        jz      .axis
        add     rdx, 4
.axis:
        test    eax, 2
        jnz     .back
        mulss   xmm0, [rdx]
        addss   xmm0, [rdx + 8]
        cvtss2si eax, xmm0
        cvtsi2ss xmm0, eax
        jmp     op_point_fn.have
.back:
        cvtss2si eax, xmm0
        cvtsi2sd xmm0, eax
        cvtss2sd xmm1, [rdx + 8]
        subsd   xmm0, xmm1
        cvtss2sd xmm1, [rdx]
        divsd   xmm0, xmm1
        cvtsd2ss xmm0, xmm0
        jmp     op_point_fn.have

; ---------------------------------------------------------------------------
; VIEW and WINDOW
; ---------------------------------------------------------------------------
view_fresh:
        mov     qword [DrawTa], 0
        mov     rax, [g_one]
        mov     [DrawScale], rax
        ret
op_view_off:
        call    view_fresh
        xor     eax, eax
        mov     [VX1], eax
        mov     [VY1], eax
        mov     [VOffX], eax
        mov     [VOffY], eax
        mov     eax, [PWidth]
        dec     eax
        mov     [VX2], eax
        mov     eax, [PHeight]
        dec     eax
        mov     [VY2], eax
        cmp     dword [ClipScale], 1
        jne     .done
        mov     dword [ClipScale], 0
.done:
        next

op_view:
        call    not_text
        call    view_fresh
        cell    r15                     ; R15 = 1 for VIEW SCREEN
        call    arg_color
        mov     edi, eax                ; EDI = the border, if [PHasBorder]
        setnc   [PHasBorder]
        call    arg_color
        mov     esi, eax                ; ESI = the color inside, if CStart isn't 0
        setnc   [CFlag]
        call    arg_long
        call    .row
        mov     r9d, eax
        call    arg_long
        call    .column
        mov     r8d, eax
        call    arg_long
        call    .row
        mov     edx, eax
        call    arg_long
        call    .column
        mov     ecx, eax
        cmp     ecx, r8d
        jle     .x
        xchg    ecx, r8d
.x:
        cmp     edx, r9d
        jle     .y
        xchg    edx, r9d
.y:
        mov     [VX1], ecx
        mov     [VY1], edx
        mov     [VX2], r8d
        mov     [VY2], r9d
        test    r15d, r15d
        jz      .relative
        xor     ecx, ecx
        xor     edx, edx
.relative:
        mov     [VOffX], ecx
        mov     [VOffY], edx
        cmp     dword [ClipScale], 0
        jne     .fill
        mov     dword [ClipScale], 1
.fill:
        cmp     byte [CFlag], 0
        je      .border
        mov     eax, esi
        call    window_fill
.border:
        cmp     byte [PHasBorder], 0
        je      .done
        mov     eax, edi
        and     eax, [ColorMask]
        mov     r8d, [VX1]              ; the lines around it, where there's room
        dec     r8d
        mov     edx, [VY1]
        dec     edx
        mov     r9d, [VX2]
        inc     r9d
        call    .across
        mov     edx, [VY2]
        inc     edx
        call    .across
        mov     r8d, [VY1]
        dec     r8d
        mov     r9d, [VY2]
        inc     r9d
        mov     ecx, [VX1]
        dec     ecx
        call    .down
        mov     ecx, [VX2]
        inc     ecx
        call    .down
.done:
        next
.across:                                ; row EDX, from R8D to R9D
        mov     ecx, r8d
.across_next:
        call    .dot
        inc     ecx
        cmp     ecx, r9d
        jle     .across_next
        ret
.down:                                  ; column ECX, from R8D to R9D
        mov     edx, r8d
.down_next:
        call    .dot
        inc     edx
        cmp     edx, r9d
        jle     .down_next
        ret
.dot:
        cmp     ecx, [PWidth]
        jae     .dot_out
        cmp     edx, [PHeight]
        jae     .dot_out
        mov     r10d, edx
        imul    r10d, [PWidth]
        add     r10d, ecx
        add     r10, [ActMem]
        mov     [r10], al
.dot_out:
        ret
.row:
        cmp     eax, [PHeight]
        jae     rt_e5
        ret
.column:
        cmp     eax, [PWidth]
        jae     rt_e5
        ret

; window_old: the last point as a pixel, before the WINDOW changes: XMM4, XMM5
window_old:
        movss   xmm4, [GX]
        movss   xmm5, [GY]
        cmp     dword [ClipScale], 2
        jne     .out
        mulss   xmm4, [ScX]
        addss   xmm4, [SoX]
        mulss   xmm5, [ScY]
        addss   xmm5, [SoY]
.out:
        ret
op_window_off:
        call    not_text
        call    window_old
window_plain:
        mov     dword [ClipScale], 1
        call    window_default
        call    gfx_view_set
        jc      .put
        mov     eax, [VOffX]
        or      eax, [VOffY]
        jnz     .put
        mov     dword [ClipScale], 0
.put:
        movss   [GX], xmm4
        movss   [GY], xmm5
        next

op_window:
        call    not_text
        cell    r15                     ; R15 = 1 for WINDOW SCREEN
        sub     rbp, 32
        cvtsd2ss xmm0, qword [rbp]
        cvtsd2ss xmm1, qword [rbp + 8]
        cvtsd2ss xmm2, qword [rbp + 16]
        cvtsd2ss xmm3, qword [rbp + 24]
        comiss  xmm0, xmm2
        je      rt_e5
        jb      .x
        movaps  xmm4, xmm0
        movaps  xmm0, xmm2
        movaps  xmm2, xmm4
.x:
        comiss  xmm1, xmm3
        je      rt_e5
        jb      .y
        movaps  xmm4, xmm1
        movaps  xmm1, xmm3
        movaps  xmm3, xmm4
.y:
        test    r15d, r15d              ; (without SCREEN, up is positive)
        jnz     .down
        movaps  xmm4, xmm1
        movaps  xmm1, xmm3
        movaps  xmm3, xmm4
.down:
        call    window_old
        mov     dword [ClipScale], 2
        movss   [WX1], xmm0
        movss   [WY1], xmm1
        movss   [WX2], xmm2
        movss   [WY2], xmm3
        subss   xmm2, xmm0
        subss   xmm3, xmm1
        ; R8, R9 = the area's size less one, ECX, EDX = where it starts
        mov     ecx, [VX1]
        mov     edx, [VY1]
        mov     r8d, [VX2]
        sub     r8d, ecx
        mov     r9d, [VY2]
        sub     r9d, edx
        test    r15d, r15d
        jnz     .area
        cmp     ecx, [VOffX]
        jne     .whole
        cmp     edx, [VOffY]
        je      .area
.whole:                                 ; after VIEW SCREEN it's the whole screen
        xor     ecx, ecx
        xor     edx, edx
        mov     r8d, [PWidth]
        dec     r8d
        mov     r9d, [PHeight]
        dec     r9d
        jmp     .scale
.area:
        sub     ecx, [VOffX]
        sub     edx, [VOffY]
.scale:
        cvtsi2ss xmm6, r8d
        divss   xmm6, xmm2
        movss   [ScX], xmm6
        cvtsi2ss xmm7, r9d
        divss   xmm7, xmm3
        movss   [ScY], xmm7
        mulss   xmm0, xmm6
        mulss   xmm1, xmm7
        cvtsi2ss xmm2, ecx
        subss   xmm2, xmm0
        movss   [SoX], xmm2
        cvtsi2ss xmm3, edx
        subss   xmm3, xmm1
        movss   [SoY], xmm3
        ; The same as the pixels? Then it's no window at all.
        xorps   xmm0, xmm0
        comiss  xmm2, xmm0
        jne     .last
        comiss  xmm3, xmm0
        jne     .last
        comiss  xmm6, [g_one_s]
        jne     .last
        comiss  xmm7, [g_one_s]
        jne     .last
        comiss  xmm0, [WX1]
        jne     .last
        comiss  xmm0, [WY1]
        jne     .last
        cvtss2si eax, [WX2]
        inc     eax
        cmp     eax, [PWidth]
        jne     .last
        cvtss2si eax, [WY2]
        inc     eax
        cmp     eax, [PHeight]
        je      window_plain
.last:
        subss   xmm4, [SoX]
        divss   xmm4, [ScX]
        movss   [GX], xmm4
        subss   xmm5, [SoY]
        divss   xmm5, [ScY]
        movss   [GY], xmm5
        next

; ---------------------------------------------------------------------------
; GET and PUT: pictures in arrays. First its width in bits and its height, 16
; bits each, and then the rows. In the modes with 16 colors a row has four
; parts, with one bit of each pixel's color in each.
;
; picture_place: RDI = the array's element, EAX = how many bytes there are from
; there on.
; ---------------------------------------------------------------------------
picture_place:
        vpop    rdi
        vpop    rcx
        mov     rcx, [rcx]
        mov     rax, [rcx + A.Count]
        mov     edx, [rcx + A.Elem]
        imul    rax, rdx
        add     rax, [rcx + A.Data]
        sub     rax, rdi
        mov     edx, 0x7FFFFFFF
        cmp     rax, rdx
        jbe     .out
        mov     eax, edx
.out:
        ret
; picture_bits: ECX = how many bits a pixel has in each part, EDX = how many
; parts.
picture_bits:
        mov     edx, 1
        mov     ecx, 1
        mov     eax, [ColorMask]
        cmp     eax, 1
        je      .out
        inc     ecx
        cmp     eax, 3
        je      .out
        mov     ecx, 8
        cmp     eax, 255
        je      .out
        mov     ecx, 1
        mov     edx, 4
.out:
        ret

op_gfx_get:
        call    not_text
        cell    r15
        call    picture_place
        mov     [PicSize], eax
        sub     rbp, 16
        mov     ecx, r15d
        call    take_point
        call    last_point
        mov     [LX1], ecx
        mov     [LY1], edx
        add     rbp, 32
        mov     ecx, r15d
        shr     ecx, 1
        call    take_point
        sub     rbp, 16
        call    last_point
        mov     r8d, [LX1]
        mov     r9d, [LY1]
        cmp     ecx, r8d
        jge     .x
        xchg    ecx, r8d
.x:
        cmp     edx, r9d
        jge     .y
        xchg    edx, r9d
.y:                                     ; R8, R9 to ECX, EDX
        mov     eax, r8d
        or      eax, r9d
        js      rt_e5
        cmp     ecx, [PWidth]
        jge     rt_e5
        cmp     edx, [PHeight]
        jge     rt_e5
        sub     ecx, r8d
        inc     ecx
        mov     [PicW], ecx
        sub     edx, r9d
        inc     edx
        mov     [PicH], edx
        imul    r9d, [PWidth]
        add     r9d, r8d
        add     r9, [ActMem]            ; R9 = its first pixel
        call    picture_bits
        mov     [PicBits], ecx
        mov     [PicParts], edx
        mov     eax, [PicW]
        imul    eax, ecx
        mov     [rdi], ax               ; (there's room: its size is checked next)
        add     eax, 7
        shr     eax, 3
        imul    eax, [PicH]
        imul    eax, edx
        add     eax, 4
        cmp     eax, [PicSize]
        ja      rt_e5
        mov     eax, [PicH]
        mov     [rdi + 2], ax
        add     rdi, 4
        mov     r15d, eax               ; R15 = rows still to do
.row:
        xor     r10d, r10d              ; R10 = the part
.part:
        mov     rsi, r9
        mov     edx, [PicW]
        xor     r11d, r11d              ; R11 = the byte being made, with a 1 on top
        inc     r11d
.pixel:
        movzx   eax, byte [rsi]
        inc     rsi
        cmp     dword [PicParts], 1
        je      .whole
        mov     ecx, r10d
        shr     eax, cl
        and     eax, 1
.whole:
        mov     ecx, [PicBits]
        shl     r11d, cl
        or      r11d, eax
        test    r11d, 0x100
        jz      .pixel_next
        mov     [rdi], r11b
        inc     rdi
        mov     r11d, 1
.pixel_next:
        dec     edx
        jnz     .pixel
        cmp     r11d, 1
        je      .part_next
.pad:
        shl     r11d, 1
        test    r11d, 0x100
        jz      .pad
        mov     [rdi], r11b
        inc     rdi
.part_next:
        inc     r10d
        cmp     r10d, [PicParts]
        jb      .part
        mov     eax, [PWidth]
        add     r9, rax
        dec     r15d
        jnz     .row
        next

op_gfx_put:
        call    not_text
        cell    r15                     ; R15 = 1 for STEP
        cell    rax                     ; 0 XOR, 1 PSET, 2 PRESET, 3 AND, 4 OR
        mov     [PicAction], eax
        call    picture_place
        mov     [PicSize], eax
        test    r15d, r15d
        jz      .absolute
        mov     ecx, 1
        call    take_point
        call    last_point
        jmp     .place
.absolute:
        sub     rbp, 16
        cvtsd2ss xmm0, qword [rbp]
        call    map_x
        mov     ecx, eax
        cvtsd2ss xmm0, qword [rbp + 8]
        call    map_y
        mov     edx, eax
.place:
        mov     r8d, ecx
        mov     r9d, edx
        cmp     dword [PicSize], 4
        jb      rt_e5
        call    picture_bits
        mov     [PicBits], ecx
        mov     [PicParts], edx
        mov     r10d, edx
        movzx   eax, word [rdi + 2]
        mov     [PicH], eax
        movzx   eax, word [rdi]
        mov     r11d, eax
        xor     edx, edx
        div     ecx
        test    edx, edx
        jnz     rt_e5
        mov     [PicW], eax
        mov     ecx, r8d
        or      ecx, r9d
        js      rt_e5
        add     eax, r8d
        cmp     eax, [PWidth]
        jg      rt_e5
        mov     eax, [PicH]
        add     eax, r9d
        cmp     eax, [PHeight]
        jg      rt_e5
        lea     eax, [r11d + 7]
        shr     eax, 3
        mov     [PicStride], eax
        imul    eax, [PicH]
        imul    eax, r10d
        add     eax, 4
        cmp     eax, [PicSize]
        ja      rt_e5
        cmp     dword [PicW], 0
        je      .done
        imul    r9d, [PWidth]
        add     r9d, r8d
        add     r9, [ActMem]            ; R9 = where its first pixel goes
        add     rdi, 4
        mov     rsi, rdi
        mov     r15d, [PicH]
.row:
        test    r15d, r15d
        jz      .done
        ; The row's pixels, into LineBuf
        lea     rdi, [LineBuf]
        mov     ecx, 640 / 8
        xor     eax, eax
        rep     stosq
        xor     r10d, r10d              ; R10 = the part
.part:
        lea     rdi, [LineBuf]
        mov     edx, [PicW]
        xor     r8d, r8d                ; R8 = bits left in this byte
        push    rsi
.pixel:
        test    r8d, r8d
        jnz     .bits
        movzx   r11d, byte [rsi]
        inc     rsi
        mov     r8d, 8
.bits:
        mov     ecx, [PicBits]
        shl     r11d, cl
        sub     r8d, ecx
        mov     eax, r11d
        shr     eax, 8
        movzx   r11d, r11b
        mov     ecx, r10d
        shl     eax, cl
        or      [rdi], al
        inc     rdi
        dec     edx
        jnz     .pixel
        pop     rsi
        mov     eax, [PicStride]
        add     rsi, rax
        inc     r10d
        cmp     r10d, [PicParts]
        jb      .part
        ; and onto the screen
        push    rsi
        lea     rsi, [LineBuf]
        mov     rdi, r9
        mov     ecx, [PicW]
        mov     edx, [PicAction]
.put:
        lodsb
        cmp     edx, 1
        je      .store
        ja      .other
        xor     al, [rdi]
        jmp     .store
.other:
        cmp     edx, 3
        je      .and
        ja      .or
        not     al
        and     al, byte [ColorMask]
        jmp     .store
.and:
        and     al, [rdi]
        jmp     .store
.or:
        or      al, [rdi]
.store:
        stosb
        dec     ecx
        jnz     .put
        pop     rsi
        mov     eax, [PWidth]
        add     r9, rax
        dec     r15d
        jmp     .row
.done:
        next

; ---------------------------------------------------------------------------
; OUT, INP and WAIT. These are the ports of the VGA's colors (3C7h to 3C9h)
; and its signal that the picture has been drawn (3DAh), imitated: the real
; ones aren't touched. Other ports do nothing.
; ---------------------------------------------------------------------------
op_out:
        call    arg_byte
        mov     edx, eax
        call    arg_long
        cmp     eax, 0x3C8
        je      .write
        cmp     eax, 0x3C7
        je      .read
        cmp     eax, 0x3C9
        jne     .done
        mov     ecx, [DacPart]          ; red, green and blue, from 0 to 63
        shl     ecx, 3
        and     edx, 63
        shl     edx, cl
        or      [DacColor], edx
        inc     dword [DacPart]
        cmp     dword [DacPart], 3
        jb      .done
        mov     eax, [DacColor]
        call    vga_color
        movzx   ecx, byte [DacWrite]
        lea     rdx, [Palette]
        mov     [rdx + rcx * 4], eax
        inc     byte [DacWrite]
        mov     byte [Dirty], 1
        jmp     .fresh
.write:
        mov     [DacWrite], dl
        jmp     .fresh
.read:
        mov     [DacRead], dl
.fresh:
        mov     dword [DacPart], 0
        mov     dword [DacColor], 0
.done:
        next

op_inp:
        call    arg_long
        call    port_in
        vpush   rax
        next
; port_in: EAX = a port -> EAX
port_in:
        cmp     eax, 0x3DA
        je      .retrace
        cmp     eax, 0x3C9
        je      .color
        xor     eax, eax
        ret
.color:
        movzx   eax, byte [DacRead]
        lea     rdx, [Palette]
        mov     eax, [rdx + rax * 4]
        mov     ecx, 2
        sub     ecx, [DacPart]
        shl     ecx, 3
        shr     eax, cl
        movzx   eax, al
        shr     eax, 2
        inc     dword [DacPart]
        cmp     dword [DacPart], 3
        jb      .out
        mov     dword [DacPart], 0
        inc     byte [DacRead]
.out:
        ret
.retrace:                               ; seventy times a second
        call    clock_ms
        imul    rax, 70
        xor     edx, edx
        mov     ecx, 1000
        div     rcx
        xor     eax, eax
        cmp     edx, 100
        jae     .out
        call    screen_show_soon
        mov     eax, 8
        ret

op_wait:
        xor     r15d, r15d
        call    arg_optional
        jc      .mask
        mov     r15d, eax               ; R15 = the bits to turn round
.mask:
        call    arg_long
        mov     esi, eax                ; ESI = the bits to look at
        call    arg_long
        mov     edi, eax                ; EDI = the port
        mov     dword [WaitLeft], 200   ; (a port that isn't there never changes)
.again:
        mov     eax, edi
        call    port_in
        xor     eax, r15d
        test    eax, esi
        jnz     .done
        sys     DOS_WAIT, 500
        call    machine_tick
        dec     dword [WaitLeft]
        jnz     .again
.done:
        next
