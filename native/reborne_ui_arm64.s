// Reborne Pure-ASM HD Native UI Engine — Core, Lifecycle, Touch, Header & Tab 0 (AArch64)
// 1080p HD direct ANativeWindow RGBA_8888 rendering with 8-bit anti-aliased Roboto & SDF shapes.
// Zero Java Views, zero Skia, zero EGL/GL.

.text
.align 4

// Exact Original Reborne Color Palette (ABGR8888 little-endian)
.equ C_BG_DARK,    0xFF130906       // #060913
.equ C_BG_AMOLED,  0xFF000000       // #000000
.equ C_CARD_DARK,  0xFF21130D       // #0D1321
.equ C_CARD_AMOL,  0xFF000000       // #000000
.equ C_IN_DARK,    0xFF1A0F0A       // #0A0F1A
.equ C_IN_AMOL,    0xFF0C0705       // #05070C
.equ C_BRD_DARK,   0xFF3B291E       // #1E293B
.equ C_BRD_AMOL,   0xFF32231A       // #1A2332
.equ C_TRACK,      0xFF332319       // #192333
.equ C_GRID,       0xFF2A1D15       // #151D2A
.equ C_ZERO,       0xFF554133       // #334155
.equ C_TXT,        0xFFFCFAF8       // #F8FAFC
.equ C_SUB,        0xFFB8A394       // #94A3B8
.equ C_DIM,        0xFF8B7464       // #64748B
.equ C_CYAN,       0xFFEED322       // #22D3EE
.equ C_EMR,        0xFF81B910       // #10B981
.equ C_AMB,        0xFF0B9EF5       // #F59E0B
.equ C_COR,        0xFF5E3FF4       // #F43F5E
.equ C_VIO,        0xFFF755A8       // #A855F7
.equ C_BLUE,       0xFFF6823B       // #3B82F6
.equ C_INDIGO,     0xFFF16663       // #6366F1
.equ C_PINK,       0xFF9948EC       // #EC4899
.equ C_GOLD,       0xFF24BFFB       // #FBBF24

// ============================================================================
// Helper: ui_set_col(x19=ctx, w0=xShift)
// Shifts logical origin X by xShift px for 2-column responsive wide layouts.
// xShift=0 restores full buf.width; xShift>0 clamps width to min(1080, bufW-xShift).
// ============================================================================
.global ui_set_col
.hidden ui_set_col
.type ui_set_col, %function
ui_set_col:
    ldr     w9, [x19, #48]              // full locked buf.width
    cmp     w0, w9
    csel    w0, wzr, w0, ge
    str     w0, [x19, #40]              // ctx->xShift
    ldr     x10, [x19, #64]             // base buf.bits
    add     x10, x10, w0, uxtw #2       // base + xShift * 4
    str     x10, [x19, #0]              // ctx->bits
    sub     w9, w9, w0
    cbz     w0, .Lsc_full
    mov     w10, #1080
    cmp     w9, w10
    csel    w9, w10, w9, gt
.Lsc_full:
    str     w9, [x19, #8]               // ctx->width
    ret
.size ui_set_col, .-ui_set_col

// ============================================================================
// Helper: ui_pill(x19=ctx, w0=x, w1=y, w2=w, w3=h, x4=str, w5=accent, w6=actionId)
// Smooth AA pill button (translucent tinted fill + crisp border + centered Roboto).
// ============================================================================
.global ui_pill
.type ui_pill, %function
ui_pill:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]

    mov     w20, w0                     // x
    mov     w21, w1                     // y
    mov     w22, w2                     // w
    mov     w23, w3                     // h
    mov     x24, x4                     // str
    mov     w25, w5                     // accent
    fmov    s24, w6                     // actionId

    and     w5, w25, #0x00FFFFFF
    mov     w6, w5
    ldr     w9, =0x22000000
    orr     w5, w5, w9
    ldr     w9, =0x90000000
    orr     w6, w6, w9
    lsr     w4, w23, #1                 // pill radius = h / 2
    bl      ui_rrect

    // Centered Roboto Style 3 (31px, cap height ~24px -> top = y + (h - 32)/2)
    add     w0, w20, w22, lsr #1
    sub     w9, w23, #34
    add     w1, w21, w9, lsr #1
    mov     x2, x24
    mov     w3, w25
    mov     w4, #3
    mov     w5, #1
    bl      ui_text

    fmov    w4, s24
    cbz     w4, .Lpill_ret
    mov     w0, w20
    mov     w1, w21
    mov     w2, w22
    mov     w3, w23
    bl      ui_hit_add

.Lpill_ret:
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret
.size ui_pill, .-ui_pill

// ============================================================================
// Helper: ui_card(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=customStroke)
// Draws themed card with exact 42px AA rounded corners (Dark Obsidian or AMOLED).
// ============================================================================
.global ui_card
.type ui_card, %function
ui_card:
    adrp    x9, g_prefs_flags
    ldr     w9, [x9, :lo12:g_prefs_flags]
    tst     w9, #1
    ldr     w5, =C_CARD_DARK
    ldr     w10, =C_CARD_AMOL
    csel    w5, w10, w5, ne
    cbnz    w4, .Lcrd_has_st
    ldr     w6, =C_BRD_DARK
    ldr     w10, =C_BRD_AMOL
    csel    w6, w10, w6, ne
    b       .Lcrd_go
.Lcrd_has_st:
    mov     w6, w4
.Lcrd_go:
    mov     w4, #42
    b       ui_rrect
.size ui_card, .-ui_card

// ============================================================================
// Helper: ui_inner_box(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=stroke)
// ============================================================================
.global ui_inner_box
.type ui_inner_box, %function
ui_inner_box:
    adrp    x9, g_prefs_flags
    ldr     w9, [x9, :lo12:g_prefs_flags]
    tst     w9, #1
    ldr     w5, =C_IN_DARK
    ldr     w10, =C_IN_AMOL
    csel    w5, w10, w5, ne
    mov     w6, w4
    mov     w4, #28
    b       ui_rrect
.size ui_inner_box, .-ui_inner_box

// ============================================================================
// Helper: ui_tint_box(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=radius, w5=accentRgb)
// Subtle tinted rounded box (fill alpha 14, border alpha 120) matching original flow/metric boxes.
// ============================================================================
.global ui_tint_box
.type ui_tint_box, %function
ui_tint_box:
    and     w9, w5, #0x00FFFFFF
    ldr     w10, =0x10000000
    orr     w5, w9, w10
    ldr     w10, =0x78000000
    orr     w6, w9, w10
    b       ui_rrect
.size ui_tint_box, .-ui_tint_box

// ============================================================================
// Helper: tr_str / ui_text_tr / ui_pill_tr / fmt_str_tr (Zero-overhead FR/EN)
// Paired .rodata strings: .asciz "FR", "EN". Bit 10 (1024) of g_prefs_flags = EN.
// ============================================================================
.global tr_str, ui_text_tr, ui_pill_tr, fmt_str_tr
.hidden tr_str, ui_text_tr, ui_pill_tr, fmt_str_tr
.type tr_str, %function
tr_str:
    adrp    x16, g_prefs_flags
    ldr     w16, [x16, :lo12:g_prefs_flags]
    tst     w16, #1024
    beq     .Ltr_ret
.Ltr_sc:
    ldrb    w17, [x0], #1
    cbnz    w17, .Ltr_sc
.Ltr_ret:
    ret
.size tr_str, .-tr_str

.type ui_text_tr, %function
ui_text_tr:
    adrp    x16, g_prefs_flags
    ldr     w16, [x16, :lo12:g_prefs_flags]
    tst     w16, #1024
    beq     ui_text
.Lutt_sc:
    ldrb    w17, [x2], #1
    cbnz    w17, .Lutt_sc
    b       ui_text
.size ui_text_tr, .-ui_text_tr

.type ui_pill_tr, %function
ui_pill_tr:
    adrp    x16, g_prefs_flags
    ldr     w16, [x16, :lo12:g_prefs_flags]
    tst     w16, #1024
    beq     ui_pill
.Lupt_sc:
    ldrb    w17, [x4], #1
    cbnz    w17, .Lupt_sc
    b       ui_pill
.size ui_pill_tr, .-ui_pill_tr

.type fmt_str_tr, %function
fmt_str_tr:
    adrp    x16, g_prefs_flags
    ldr     w16, [x16, :lo12:g_prefs_flags]
    tst     w16, #1024
    beq     fmt_str
.Lfst_sc:
    ldrb    w17, [x1], #1
    cbnz    w17, .Lfst_sc
    b       fmt_str
.size fmt_str_tr, .-fmt_str_tr

// ============================================================================
// Helper: get_str(w0=idx 0..15) -> x0 = const char* in g_str
// ============================================================================
.global get_str
.type get_str, %function
get_str:
    adrp    x9, g_str_off
    add     x9, x9, :lo12:g_str_off
    ldr     w10, [x9, x0, lsl #2]
    adrp    x0, g_str
    add     x0, x0, :lo12:g_str
    add     x0, x0, w10, uxtw
    ret
.size get_str, .-get_str

// ============================================================================
// Helper: fmt_watts(x0=dst, x1=mw_signed, w2=forcePlus) -> x0=endPtr
// ============================================================================
.global fmt_watts
.type fmt_watts, %function
fmt_watts:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    mov     w3, w2
    cmp     x1, #0
    cneg    x9, x1, lt
    mov     x10, #10000
    cmp     x9, x10
    bge     .Lfw_1dec
    mov     x11, #5
    cmp     x1, #0
    csneg   x11, x11, x11, ge
    add     x1, x1, x11
    mov     x10, #10
    sdiv    x1, x1, x10
    mov     w2, #2
    bl      fmt_dec
    b       .Lfw_unit
.Lfw_1dec:
    mov     x11, #50
    cmp     x1, #0
    csneg   x11, x11, x11, ge
    add     x1, x1, x11
    mov     x10, #100
    sdiv    x1, x1, x10
    mov     w2, #1
    bl      fmt_dec
.Lfw_unit:
    adr     x1, .Ls_sp_w
    bl      fmt_str
    ldp     x29, x30, [sp], #16
    ret
.size fmt_watts, .-fmt_watts

// ============================================================================
// Helper: fmt_curr(x0=dst, x1=ua_signed, w2=forcePlus) -> x0=endPtr
// ============================================================================
.global fmt_curr
.type fmt_curr, %function
fmt_curr:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    mov     w3, w2
    cmp     x1, #0
    cneg    x9, x1, lt
    ldr     x10, =1000000
    cmp     x9, x10
    bge     .Lfc_amp
    mov     x10, #1000
    sdiv    x1, x1, x10
    mov     w2, w3
    bl      fmt_int
    adr     x1, .Ls_sp_ma
    bl      fmt_str
    ldp     x29, x30, [sp], #16
    ret
.Lfc_amp:
    mov     x11, #5000
    cmp     x1, #0
    csneg   x11, x11, x11, ge
    add     x1, x1, x11
    mov     x10, #10000
    sdiv    x1, x1, x10
    mov     w2, #2
    bl      fmt_dec
    adr     x1, .Ls_sp_a
    bl      fmt_str
    ldp     x29, x30, [sp], #16
    ret
.size fmt_curr, .-fmt_curr

// ============================================================================
// Helper: ui_flow_wire(x19=ctx, w0=x1, w1=y1, w2=x2, w3=y2, w4=color, w5=flags)
// flags: bit0=active, bit1=reverse, bit2=bezier, bit3=dashed
// Draws smooth AA wire + glowing energy orbs (ui_glow_ball) at g_phase_milli!
// ============================================================================
.global ui_flow_wire
.type ui_flow_wire, %function
ui_flow_wire:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]

    mov     w20, w0
    mov     w21, w1
    mov     w22, w2
    mov     w23, w3
    mov     w24, w4
    mov     w25, w5

    and     w10, w24, #0x00FFFFFF
    mov     w11, w10
    ldr     w9, =0x72000000
    orr     w10, w10, w9
    ldr     w9, =0x30000000
    orr     w11, w11, w9
    tst     w25, #1
    csel    w26, w10, w11, ne

    tst     w25, #4                     // bezier?
    bne     .Lfw_bez_wire
    tst     w25, #8                     // dashed?
    bne     .Lfw_dash_wire

    mov     w0, w20
    mov     w1, w21
    mov     w2, w22
    mov     w3, w23
    mov     w4, w26
    mov     w5, #4
    bl      ui_line
    b       .Lfw_particles

.Lfw_dash_wire:
    mov     w0, w20
    mov     w1, w21
    mov     w2, w22
    mov     w3, w23
    mov     w4, w26
    mov     w5, #4
    mov     w6, #14
    bl      ui_dashed_line
    b       .Lfw_particles

.Lfw_bez_wire:
    // Smooth 20-segment AA cubic Bezier curve
    add     w9, w20, w22
    asr     w9, w9, #1
    scvtf   s20, w20
    scvtf   s21, w21
    scvtf   s22, w22
    scvtf   s23, w23
    scvtf   s24, w9
    mov     w27, #0
    fmov    s25, w20
    fmov    s26, w21
.Lfw_bseg:
    add     w27, w27, #1
    cmp     w27, #20
    bgt     .Lfw_particles
    scvtf   s0, w27
    fmov    s1, #20.0
    fdiv    s0, s0, s1
    fmov    s1, #1.0
    fsub    s2, s1, s0
    fmul    s3, s2, s2
    fmul    s4, s0, s0
    fmul    s5, s3, s2
    fmul    s6, s4, s0
    fmov    s7, #3.0
    fmul    s8, s7, s3
    fmul    s8, s8, s0
    fmul    s9, s7, s2
    fmul    s9, s9, s4
    fadd    s10, s8, s9
    fmul    s11, s5, s20
    fmadd   s11, s10, s24, s11
    fmadd   s11, s6, s22, s11
    fcvtns  w2, s11
    fadd    s10, s5, s8
    fadd    s11, s9, s6
    fmul    s10, s10, s21
    fmadd   s10, s11, s23, s10
    fcvtns  w3, s10

    fmov    w0, s25
    fmov    w1, s26
    fmov    s25, w2
    fmov    s26, w3
    mov     w4, w26
    mov     w5, #4
    bl      ui_line
    b       .Lfw_bseg

.Lfw_particles:
    tst     w25, #1
    beq     .Lfw_done
    sub     w9, w22, w20
    sub     w10, w23, w21
    mul     w9, w9, w9
    madd    w9, w10, w10, w9
    ucvtf   s0, w9
    fsqrt   s0, s0
    fcvtns  w9, s0
    cmp     w9, #18
    blt     .Lfw_done
    mov     w10, #72
    add     w9, w9, #36
    udiv    w26, w9, w10
    cmp     w26, #1
    mov     w10, #1
    csel    w26, w10, w26, lt
    cmp     w26, #5
    mov     w10, #5
    csel    w26, w10, w26, gt

    adrp    x9, g_phase_milli
    ldr     w9, [x9, :lo12:g_phase_milli]
    scvtf   s27, w9
    ldr     s0, .Lf_001
    fmul    s27, s27, s0

    add     w9, w20, w22
    asr     w9, w9, #1
    scvtf   s20, w20
    scvtf   s21, w21
    scvtf   s22, w22
    scvtf   s23, w23
    scvtf   s24, w9

    mov     w27, #0
.Lfw_ploop:
    cmp     w27, w26
    bge     .Lfw_done
    scvtf   s0, w27
    scvtf   s1, w26
    fdiv    s0, s0, s1
    fadd    s0, s0, s27
    fmov    s1, #1.0
    fcmp    s0, s1
    blt     .Lfw_twrap
    fsub    s0, s0, s1
.Lfw_twrap:
    tst     w25, #2
    beq     .Lfw_teval
    fsub    s0, s1, s0
.Lfw_teval:
    // Smooth edgeAlpha(t): ramp 0..255 on [0..0.16] and [0.84..1.0] so orbs never pop!
    fmov    s12, s0                     // edge = min(t, 1-t)
    fsub    s13, s1, s0
    fcmp    s13, s12
    fcsel   s12, s13, s12, lt
    ldr     s13, .Lf_016
    fcmp    s12, s13
    bge     .Lfw_ea_full
    fdiv    s12, s12, s13
    ldr     s13, .Lf_255_u
    fmul    s12, s12, s13
    fcvtns  w14, s12
    b       .Lfw_ea_ok
.Lfw_ea_full:
    mov     w14, #255
.Lfw_ea_ok:
    fmov    s28, w14                    // save edgeAlpha

    tst     w25, #4
    bne     .Lfw_pbez
    fsub    s2, s22, s20
    fmadd   s2, s2, s0, s20
    fcvtns  w0, s2
    fsub    s3, s23, s21
    fmadd   s3, s3, s0, s21
    fcvtns  w1, s3
    b       .Lfw_pdraw
.Lfw_pbez:
    fsub    s2, s1, s0
    fmul    s3, s2, s2
    fmul    s4, s0, s0
    fmul    s5, s3, s2
    fmul    s6, s4, s0
    fmov    s7, #3.0
    fmul    s8, s7, s3
    fmul    s8, s8, s0
    fmul    s9, s7, s2
    fmul    s9, s9, s4
    fadd    s10, s8, s9
    fmul    s11, s5, s20
    fmadd   s11, s10, s24, s11
    fmadd   s11, s6, s22, s11
    fcvtns  w0, s11
    fadd    s10, s5, s8
    fadd    s11, s9, s6
    fmul    s10, s10, s21
    fmadd   s10, s11, s23, s10
    fcvtns  w1, s10

.Lfw_pdraw:
    mov     w2, #7
    mov     w3, w24
    fmov    w4, s28
    bl      ui_glow_ball_alpha

    add     w27, w27, #1
    b       .Lfw_ploop

.Lfw_done:
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size ui_flow_wire, .-ui_flow_wire

// ============================================================================
// Helper: ui_flow_bus(x19=ctx, w0=x0, w1=y0, w2=midY, w3=x1, w4=y1, w5=color, w6=flags)
// Draws continuous 3-segment Z-routing wire (x0,y0)->(x0,midY)->(x1,midY)->(x1,y1)
// with orbs gliding continuously at constant pixel speed + smooth edgeAlpha fade!
// ============================================================================
.global ui_flow_bus
.type ui_flow_bus, %function
ui_flow_bus:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    stp     x28, xzr, [sp, #80]
    sub     sp, sp, #32

    mov     w20, w0                     // x0
    mov     w21, w1                     // y0
    mov     w22, w2                     // midY
    mov     w23, w3                     // x1
    mov     w24, w4                     // y1
    mov     w25, w5                     // color
    mov     w26, w6                     // flags (bit0=active, bit3=dashed)

    and     w10, w25, #0x00FFFFFF
    mov     w11, w10
    ldr     w9, =0x72000000
    orr     w10, w10, w9
    ldr     w9, =0x30000000
    orr     w11, w11, w9
    tst     w26, #1
    csel    w27, w10, w11, ne           // wire color

    // Draw the 3 wire segments (dashed if bit3 set, else solid)
    tst     w26, #8
    bne     .Lfb_dash
    mov     w0, w20
    mov     w1, w21
    mov     w2, w20
    mov     w3, w22
    mov     w4, w27
    mov     w5, #4
    bl      ui_line
    mov     w0, w20
    mov     w1, w22
    mov     w2, w23
    mov     w3, w22
    mov     w4, w27
    mov     w5, #4
    bl      ui_line
    mov     w0, w23
    mov     w1, w22
    mov     w2, w23
    mov     w3, w24
    mov     w4, w27
    mov     w5, #4
    bl      ui_line
    b       .Lfb_orbs

.Lfb_dash:
    mov     w0, w20
    mov     w1, w21
    mov     w2, w20
    mov     w3, w22
    mov     w4, w27
    mov     w5, #4
    mov     w6, #14
    bl      ui_dashed_line
    mov     w0, w20
    mov     w1, w22
    mov     w2, w23
    mov     w3, w22
    mov     w4, w27
    mov     w5, #4
    mov     w6, #14
    bl      ui_dashed_line
    mov     w0, w23
    mov     w1, w22
    mov     w2, w23
    mov     w3, w24
    mov     w4, w27
    mov     w5, #4
    mov     w6, #14
    bl      ui_dashed_line

.Lfb_orbs:
    tst     w26, #1
    beq     .Lfb_done

    // Segment lengths: L1=|midY-y0|, L2=|x1-x0|, L3=|y1-midY|, L=L1+L2+L3
    sub     w9, w22, w21
    cmp     w9, #0
    cneg    w9, w9, lt                  // L1
    sub     w10, w23, w20
    cmp     w10, #0
    cneg    w10, w10, lt                // L2
    sub     w11, w24, w22
    cmp     w11, #0
    cneg    w11, w11, lt                // L3
    add     w12, w9, w10
    add     w12, w12, w11               // L total
    cmp     w12, #20
    blt     .Lfb_done

    str     w9, [sp, #0]                // L1
    str     w10, [sp, #4]               // L2
    str     w11, [sp, #8]               // L3
    str     w12, [sp, #12]              // L

    mov     w13, #84
    add     w14, w12, #42
    udiv    w27, w14, w13               // count = round(L / 84)
    cmp     w27, #2
    mov     w13, #2
    csel    w27, w13, w27, lt
    cmp     w27, #5
    mov     w13, #5
    csel    w27, w13, w27, gt

    adrp    x9, g_phase_milli
    ldr     w9, [x9, :lo12:g_phase_milli]
    str     w9, [sp, #16]               // phaseMilli (0..999)

    mov     w28, #0                     // i = 0..count-1
.Lfb_lp:
    cmp     w28, w27
    bge     .Lfb_done

    // tm = (phaseMilli + i * 1000 / count) % 1000
    mov     w9, #1000
    mul     w10, w28, w9
    udiv    w10, w10, w27
    ldr     w11, [sp, #16]
    add     w10, w10, w11
    cmp     w10, #1000
    blt     .Lfb_tm_ok
    sub     w10, w10, #1000
.Lfb_tm_ok:
    // edgeAlpha on [0..140] and [860..1000]
    mov     w11, #1000
    sub     w11, w11, w10
    cmp     w10, w11
    csel    w11, w10, w11, lt           // min(tm, 1000-tm)
    cmp     w11, #140
    bge     .Lfb_ea_255
    mov     w12, #255
    mul     w11, w11, w12
    mov     w12, #140
    udiv    w4, w11, w12
    b       .Lfb_pos
.Lfb_ea_255:
    mov     w4, #255

.Lfb_pos:
    // d = tm * L / 1000
    ldr     w12, [sp, #12]
    mul     w13, w10, w12
    mov     w14, #1000
    udiv    w13, w13, w14               // d in [0..L]

    ldr     w9, [sp, #0]                // L1
    cmp     w13, w9
    bgt     .Lfb_s2
    // Segment 1: (x0, y0 -> midY)
    mov     w0, w20
    sub     w14, w22, w21
    mul     w14, w14, w13
    cmp     w9, #1
    mov     w15, #1
    csel    w9, w15, w9, lt
    sdiv    w14, w14, w9
    add     w1, w21, w14
    b       .Lfb_draw

.Lfb_s2:
    sub     w13, w13, w9                // d - L1
    ldr     w10, [sp, #4]               // L2
    cmp     w13, w10
    bgt     .Lfb_s3
    // Segment 2: (x0 -> x1, midY)
    sub     w14, w23, w20
    mul     w14, w14, w13
    cmp     w10, #1
    mov     w15, #1
    csel    w10, w15, w10, lt
    sdiv    w14, w14, w10
    add     w0, w20, w14
    mov     w1, w22
    b       .Lfb_draw

.Lfb_s3:
    sub     w13, w13, w10               // d - L1 - L2
    ldr     w11, [sp, #8]               // L3
    // Segment 3: (x1, midY -> y1)
    mov     w0, w23
    sub     w14, w24, w22
    mul     w14, w14, w13
    cmp     w11, #1
    mov     w15, #1
    csel    w11, w15, w11, lt
    sdiv    w14, w14, w11
    add     w1, w22, w14

.Lfb_draw:
    mov     w2, #7
    mov     w3, w25
    bl      ui_glow_ball_alpha

    add     w28, w28, #1
    b       .Lfb_lp

.Lfb_done:
    add     sp, sp, #32
    ldp     x28, xzr, [sp, #80]
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret
.size ui_flow_bus, .-ui_flow_bus

// ============================================================================
// JNI 1: void nativeUiSetSurface(Surface surface, int scrW, int scrH, int topPx, int botPx)
// Configures logical 1080 x H RGBA_8888 hardware-scaled buffer!
// ============================================================================
.global Java_com_reborne_power_NativeCore_nativeUiSetSurface
.type Java_com_reborne_power_NativeCore_nativeUiSetSurface, %function
Java_com_reborne_power_NativeCore_nativeUiSetSurface:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]

    mov     x19, x0
    mov     x20, x2                     // surface
    mov     w21, w3                     // scrW
    mov     w22, w4                     // scrH
    mov     w23, w5                     // topPx
    mov     w24, w6                     // botPx

    adrp    x9, g_win
    ldr     x0, [x9, :lo12:g_win]
    cbz     x0, .Lss_new
    str     xzr, [x9, :lo12:g_win]
    stp     x0, xzr, [sp, #-16]!
    bl      gpu_destroy_surface
    ldp     x0, xzr, [sp], #16
    bl      ANativeWindow_release

.Lss_new:
    cbz     x20, .Lss_ret
    cmp     w21, #100
    blt     .Lss_ret
    cmp     w22, #100
    blt     .Lss_ret

    mov     x0, x19
    mov     x1, x20
    bl      ANativeWindow_fromSurface
    cbz     x0, .Lss_ret
    adrp    x9, g_win
    str     x0, [x9, :lo12:g_win]

    adrp    x9, g_scr_w
    str     w21, [x9, :lo12:g_scr_w]
    adrp    x9, g_scr_h
    str     w22, [x9, :lo12:g_scr_h]

    // Adaptive responsive geometry with exact 1:1 square pixels (ZERO squashing, ZERO sidebars!):
    // - Wide / Landscape / Tablet / Foldable (scrW * 10 > scrH * 11):
    //     2-column dashboard canvas: bufW = 2124 (36 + 1008 + 36 + 1008 + 36), bufH = scrH * 2124 / scrW.
    // - Portrait (scrW * 10 <= scrH * 11):
    //     1-column canvas: bufW = 1080, bufH = scrH * 1080 / scrW.
    mov     w9, #10
    mul     w9, w21, w9
    mov     w10, #11
    mul     w10, w22, w10
    cmp     w9, w10
    cset    w11, gt                     // new wideMode (1 if scrW*10 > scrH*11 else 0)
    adrp    x10, g_wide_mode
    ldr     w9, [x10, :lo12:g_wide_mode]
    str     w11, [x10, :lo12:g_wide_mode]
    cmp     w9, w11
    beq     .Lss_mode_same
    adrp    x10, g_scroll_t0
    str     wzr, [x10, :lo12:g_scroll_t0]
    adrp    x10, g_scroll_t1
    str     wzr, [x10, :lo12:g_scroll_t1]
    adrp    x10, g_vel_y
    str     wzr, [x10, :lo12:g_vel_y]
.Lss_mode_same:
    cbz     w11, .Lss_port
    mov     w1, #2124
    mul     w2, w22, w1
    udiv    w2, w2, w21
    cmp     w2, #780
    mov     w9, #780
    csel    w2, w9, w2, lt
    cmp     w2, #2400
    mov     w9, #2400
    csel    w2, w9, w2, gt
    b       .Lss_store
.Lss_port:
    mov     w1, #1080
    mul     w2, w22, w1
    udiv    w2, w2, w21
    cmp     w2, #900
    mov     w9, #900
    csel    w2, w9, w2, lt
    cmp     w2, #3200
    mov     w9, #3200
    csel    w2, w9, w2, gt
.Lss_store:
    adrp    x9, g_buf_w
    str     w1, [x9, :lo12:g_buf_w]
    adrp    x9, g_buf_h
    str     w2, [x9, :lo12:g_buf_h]

    // Map top/bottom insets proportionally via bufH / scrH (exact in portrait AND landscape!)
    mul     w10, w23, w2
    udiv    w10, w10, w22
    cmp     w10, #20
    mov     w11, #20
    csel    w10, w11, w10, lt
    adrp    x9, g_top_in
    str     w10, [x9, :lo12:g_top_in]

    mul     w10, w24, w2
    udiv    w10, w10, w22
    cmp     w10, #24
    mov     w11, #24
    csel    w10, w11, w10, lt
    adrp    x9, g_bot_in
    str     w10, [x9, :lo12:g_bot_in]

    mov     w3, #1                      // WINDOW_FORMAT_RGBA_8888
    bl      ANativeWindow_setBuffersGeometry

    // Initialize pure-ASM OpenGL ES 2.0 / EGL hardware backend (auto-fallback CPU if fail)
    adrp    x9, g_win
    ldr     x0, [x9, :lo12:g_win]
    adrp    x9, g_buf_w
    ldr     w1, [x9, :lo12:g_buf_w]
    adrp    x9, g_buf_h
    ldr     w2, [x9, :lo12:g_buf_h]
    bl      gpu_init

.Lss_ret:
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret
.size Java_com_reborne_power_NativeCore_nativeUiSetSurface, .-Java_com_reborne_power_NativeCore_nativeUiSetSurface

// ============================================================================
// JNI 2: void nativeUiSetPrefs(int flags, int overlayAlpha, int pollMs)
// ============================================================================
.global Java_com_reborne_power_NativeCore_nativeUiSetPrefs
.type Java_com_reborne_power_NativeCore_nativeUiSetPrefs, %function
Java_com_reborne_power_NativeCore_nativeUiSetPrefs:
    adrp    x9, g_prefs_flags
    str     w2, [x9, :lo12:g_prefs_flags]
    adrp    x9, g_ov_alpha
    str     w3, [x9, :lo12:g_ov_alpha]
    adrp    x9, g_poll_ms
    str     w4, [x9, :lo12:g_poll_ms]
    ret
.size Java_com_reborne_power_NativeCore_nativeUiSetPrefs, .-Java_com_reborne_power_NativeCore_nativeUiSetPrefs

// ============================================================================
// JNI 3: void nativeUiUpdateTelemetry(long[] tel48, byte[] strPack)
// ============================================================================
.global Java_com_reborne_power_NativeCore_nativeUiUpdateTelemetry
.type Java_com_reborne_power_NativeCore_nativeUiUpdateTelemetry, %function
Java_com_reborne_power_NativeCore_nativeUiUpdateTelemetry:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]

    mov     x19, x0
    mov     x20, x2
    mov     x21, x3

    cbz     x20, .Lut_str
    adrp    x4, g_tel
    add     x4, x4, :lo12:g_tel
    ldr     x9, [x19]
    ldr     x9, [x9, #1632]             // GetLongArrayRegion
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w3, #58
    blr     x9

    adrp    x9, g_has_tel
    mov     w10, #1
    str     w10, [x9, :lo12:g_has_tel]

    // Append (pInMw, pBatMw, pSysMw) to 90-sample live chart ring buffer
    adrp    x10, g_tel
    add     x10, x10, :lo12:g_tel
    ldr     x11, [x10, #24]
    ldr     x12, [x10, #96]
    ldr     x13, [x10, #128]

    adrp    x14, g_ch_head
    ldr     w15, [x14, :lo12:g_ch_head]
    adrp    x16, g_ch_in
    add     x16, x16, :lo12:g_ch_in
    str     w11, [x16, x15, lsl #2]
    adrp    x16, g_ch_bat
    add     x16, x16, :lo12:g_ch_bat
    str     w12, [x16, x15, lsl #2]
    adrp    x16, g_ch_sys
    add     x16, x16, :lo12:g_ch_sys
    str     w13, [x16, x15, lsl #2]

    add     w15, w15, #1
    cmp     w15, #90
    csel    w15, wzr, w15, ge
    str     w15, [x14, :lo12:g_ch_head]

    adrp    x14, g_ch_cnt
    ldr     w15, [x14, :lo12:g_ch_cnt]
    cmp     w15, #90
    bge     .Lut_str
    add     w15, w15, #1
    str     w15, [x14, :lo12:g_ch_cnt]

.Lut_str:
    cbz     x21, .Lut_ret
    ldr     x9, [x19]
    ldr     x9, [x9, #1368]
    mov     x0, x19
    mov     x1, x21
    blr     x9
    cmp     w0, #1
    blt     .Lut_ret
    mov     w10, #2046
    cmp     w0, w10
    csel    w22, w10, w0, gt

    adrp    x4, g_str
    add     x4, x4, :lo12:g_str
    ldr     x9, [x19]
    ldr     x9, [x9, #1600]
    mov     x0, x19
    mov     x1, x21
    mov     w2, #0
    mov     w3, w22
    blr     x9

    adrp    x4, g_str
    add     x4, x4, :lo12:g_str
    strb    wzr, [x4, x22]
    strb    wzr, [x4, #2047]

    adrp    x5, g_str_off
    add     x5, x5, :lo12:g_str_off
    mov     w6, #0
    mov     w7, #0
    str     wzr, [x5, #0]
.Lut_idx_lp:
    cmp     w6, w22
    bge     .Lut_idx_fill
    ldrb    w9, [x4, w6, uxtw]
    add     w6, w6, #1
    cbnz    w9, .Lut_idx_lp
    add     w7, w7, #1
    cmp     w7, #24
    bge     .Lut_ret
    str     w6, [x5, w7, uxtw #2]
    b       .Lut_idx_lp
.Lut_idx_fill:
    add     w7, w7, #1
    cmp     w7, #24
    bge     .Lut_ret
    str     w22, [x5, w7, uxtw #2]
    b       .Lut_idx_fill

.Lut_ret:
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size Java_com_reborne_power_NativeCore_nativeUiUpdateTelemetry, .-Java_com_reborne_power_NativeCore_nativeUiUpdateTelemetry

// ============================================================================
// JNI 4: void nativeUiUpdateHistory(int winStart, int winEnd, int count, int bytes, int rangeIdx, int mode, int[] flat)
// ============================================================================
.global Java_com_reborne_power_NativeCore_nativeUiUpdateHistory
.type Java_com_reborne_power_NativeCore_nativeUiUpdateHistory, %function
Java_com_reborne_power_NativeCore_nativeUiUpdateHistory:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]

    ldr     x20, [x29, #32]
    adrp    x9, g_h_start
    str     w2, [x9, :lo12:g_h_start]
    adrp    x9, g_h_end
    str     w3, [x9, :lo12:g_h_end]
    cmp     w4, #240
    mov     w9, #240
    csel    w4, w9, w4, gt
    cmp     w4, #0
    csel    w4, wzr, w4, lt
    adrp    x9, g_h_cnt
    str     w4, [x9, :lo12:g_h_cnt]
    adrp    x9, g_h_bytes
    str     w5, [x9, :lo12:g_h_bytes]
    adrp    x9, g_h_range
    str     w6, [x9, :lo12:g_h_range]
    adrp    x9, g_h_mode
    str     w7, [x9, :lo12:g_h_mode]

    cbz     x20, .Luh_ret
    cbz     w4, .Luh_ret
    mov     w9, #12
    mul     w3, w4, w9
    adrp    x10, g_h_flat
    add     x10, x10, :lo12:g_h_flat
    ldr     x9, [x0]
    ldr     x9, [x9, #1624]
    mov     x1, x20
    mov     w2, #0
    mov     x4, x10
    blr     x9

.Luh_ret:
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret
.size Java_com_reborne_power_NativeCore_nativeUiUpdateHistory, .-Java_com_reborne_power_NativeCore_nativeUiUpdateHistory

// ============================================================================
// JNI 5: void nativeUiUpdateConso(int flags, int totalDeciMah, int subCnt, int appCnt, int[] vals, byte[] labels)
// ============================================================================
.global Java_com_reborne_power_NativeCore_nativeUiUpdateConso
.type Java_com_reborne_power_NativeCore_nativeUiUpdateConso, %function
Java_com_reborne_power_NativeCore_nativeUiUpdateConso:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]

    mov     x19, x0
    mov     x20, x6
    mov     x21, x7

    adrp    x9, g_c_flags
    str     w2, [x9, :lo12:g_c_flags]
    adrp    x9, g_c_total
    str     w3, [x9, :lo12:g_c_total]
    cmp     w4, #8
    mov     w9, #8
    csel    w4, w9, w4, gt
    cmp     w4, #0
    csel    w4, wzr, w4, lt
    adrp    x9, g_c_scnt
    str     w4, [x9, :lo12:g_c_scnt]
    cmp     w5, #8
    mov     w9, #8
    csel    w5, w9, w5, gt
    cmp     w5, #0
    csel    w5, wzr, w5, lt
    adrp    x9, g_c_acnt
    str     w5, [x9, :lo12:g_c_acnt]

    lsr     w9, w2, #12
    and     w9, w9, #15
    cmp     w9, #5
    mov     w10, #5
    csel    w9, w10, w9, gt
    add     w22, w4, w5
    add     w22, w22, w9
    lsl     w22, w22, #1
    cbz     x20, .Luc_lbl
    cbz     w22, .Luc_lbl
    ldr     x9, [x19]
    ldr     x9, [x9, #1624]
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w3, w22
    adrp    x4, g_c_vals
    add     x4, x4, :lo12:g_c_vals
    blr     x9

.Luc_lbl:
    cbz     x21, .Luc_ret
    ldr     x9, [x19]
    ldr     x9, [x9, #1368]
    mov     x0, x19
    mov     x1, x21
    blr     x9
    cmp     w0, #1
    blt     .Luc_ret
    mov     w10, #1534
    cmp     w0, w10
    csel    w22, w10, w0, gt

    adrp    x4, g_c_lbl
    add     x4, x4, :lo12:g_c_lbl
    ldr     x9, [x19]
    ldr     x9, [x9, #1600]
    mov     x0, x19
    mov     x1, x21
    mov     w2, #0
    mov     w3, w22
    blr     x9

    adrp    x4, g_c_lbl
    add     x4, x4, :lo12:g_c_lbl
    strb    wzr, [x4, x22]
    strb    wzr, [x4, #1535]

    adrp    x5, g_c_loff
    add     x5, x5, :lo12:g_c_loff
    mov     w6, #0
    mov     w7, #0
    str     wzr, [x5, #0]
.Luc_idx:
    cmp     w6, w22
    bge     .Luc_fill
    ldrb    w9, [x4, w6, uxtw]
    add     w6, w6, #1
    cbnz    w9, .Luc_idx
    add     w7, w7, #1
    cmp     w7, #28
    bge     .Luc_ret
    str     w6, [x5, w7, uxtw #2]
    b       .Luc_idx
.Luc_fill:
    add     w7, w7, #1
    cmp     w7, #28
    bge     .Luc_ret
    str     w22, [x5, w7, uxtw #2]
    b       .Luc_fill

.Luc_ret:
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size Java_com_reborne_power_NativeCore_nativeUiUpdateConso, .-Java_com_reborne_power_NativeCore_nativeUiUpdateConso

// ============================================================================
// JNI 6: int nativeUiTouch(int action, int rawX, int rawY)
// Pure ASM 1080p HD scroll, settings opacity slider drag & hit-box dispatch!
// ============================================================================
.global Java_com_reborne_power_NativeCore_nativeUiTouch
.type Java_com_reborne_power_NativeCore_nativeUiTouch, %function
Java_com_reborne_power_NativeCore_nativeUiTouch:
    adrp    x9, g_scr_w
    ldr     w9, [x9, :lo12:g_scr_w]
    cmp     w9, #10
    blt     .Ltc_zero
    adrp    x11, g_scr_h
    ldr     w11, [x11, :lo12:g_scr_h]
    cmp     w11, #10
    blt     .Ltc_zero
    adrp    x10, g_buf_w
    ldr     w10, [x10, :lo12:g_buf_w]
    mul     w3, w3, w10
    sdiv    w3, w3, w9                  // lx (0..bufW: 0..1080 or 0..2124)
    adrp    x10, g_buf_h
    ldr     w10, [x10, :lo12:g_buf_h]
    mul     w4, w4, w10
    sdiv    w4, w4, w11                 // ly (0..bufH)

    cbz     w2, .Ltc_down
    cmp     w2, #1
    beq     .Ltc_move
    cmp     w2, #2
    beq     .Ltc_up
    adrp    x9, g_t_down
    str     wzr, [x9, :lo12:g_t_down]
    adrp    x9, g_t_slider
    str     wzr, [x9, :lo12:g_t_slider]
.Ltc_zero:
    mov     w0, #0
    ret

.Ltc_down:
    adrp    x9, g_t_down
    mov     w10, #1
    str     w10, [x9, :lo12:g_t_down]
    adrp    x9, g_t_drag
    str     wzr, [x9, :lo12:g_t_drag]
    adrp    x9, g_vel_y
    str     wzr, [x9, :lo12:g_vel_y]
    adrp    x9, g_t_slider
    str     wzr, [x9, :lo12:g_t_slider]
    adrp    x9, g_t_sx
    str     w3, [x9, :lo12:g_t_sx]
    adrp    x9, g_t_sy
    str     w4, [x9, :lo12:g_t_sy]
    adrp    x9, g_t_ly
    str     w4, [x9, :lo12:g_t_ly]

    // Check if down inside slider hit-box (actionId == 100)
    adrp    x9, g_hit_cnt
    ldr     w10, [x9, :lo12:g_hit_cnt]
    adrp    x11, g_hits
    add     x11, x11, :lo12:g_hits
.Ltc_chk_sl:
    subs    w10, w10, #1
    blt     .Ltc_zero
    mov     w12, #20
    umull   x12, w10, w12
    add     x13, x11, x12
    ldr     w14, [x13, #16]
    cmp     w14, #100
    bne     .Ltc_chk_sl
    ldr     w14, [x13, #0]
    ldr     w15, [x13, #4]
    ldr     w16, [x13, #8]
    ldr     w17, [x13, #12]
    cmp     w3, w14
    blt     .Ltc_chk_sl
    add     w12, w14, w16
    cmp     w3, w12
    bgt     .Ltc_chk_sl
    cmp     w4, w15
    blt     .Ltc_chk_sl
    add     w12, w15, w17
    cmp     w4, w12
    bgt     .Ltc_chk_sl

    adrp    x9, g_t_slider
    mov     w12, #1
    str     w12, [x9, :lo12:g_t_slider]
    adrp    x9, g_sl_x
    str     w14, [x9, :lo12:g_sl_x]
    adrp    x9, g_sl_w
    str     w16, [x9, :lo12:g_sl_w]
    b       .Ltc_eval_sl

.Ltc_move:
    adrp    x9, g_t_down
    ldr     w9, [x9, :lo12:g_t_down]
    cbz     w9, .Ltc_zero

    adrp    x9, g_t_slider
    ldr     w9, [x9, :lo12:g_t_slider]
    cbnz    w9, .Ltc_eval_sl

    adrp    x9, g_prefs_flags
    ldr     w9, [x9, :lo12:g_prefs_flags]
    tst     w9, #128                    // settings modal open -> no bg scroll
    bne     .Ltc_zero

    adrp    x9, g_t_ly
    ldr     w10, [x9, :lo12:g_t_ly]
    sub     w11, w10, w4                // delta scroll
    str     w4, [x9, :lo12:g_t_ly]

    adrp    x9, g_t_sy
    ldr     w10, [x9, :lo12:g_t_sy]
    sub     w10, w4, w10
    cmp     w10, #0
    cneg    w10, w10, lt
    cmp     w10, #20                    // 20px HD drag threshold
    ble     .Ltc_do_scr
    adrp    x9, g_t_drag
    mov     w10, #1
    str     w10, [x9, :lo12:g_t_drag]

.Ltc_do_scr:
    // Exponentially smoothed scroll velocity for natural Android fling inertia!
    adrp    x9, g_vel_y
    ldr     w10, [x9, :lo12:g_vel_y]
    mov     w12, #3
    mul     w10, w10, w12
    mov     w12, #5
    madd    w10, w11, w12, w10
    asr     w10, w10, #3
    cmp     w10, #180
    mov     w12, #180
    csel    w10, w12, w10, gt
    cmp     w10, #-180
    mov     w12, #-180
    csel    w10, w12, w10, lt
    str     w10, [x9, :lo12:g_vel_y]

    adrp    x9, g_prefs_flags
    ldr     w9, [x9, :lo12:g_prefs_flags]
    tst     w9, #256
    adrp    x12, g_scroll_t0
    add     x12, x12, :lo12:g_scroll_t0
    adrp    x13, g_scroll_t1
    add     x13, x13, :lo12:g_scroll_t1
    csel    x12, x13, x12, ne

    adrp    x14, g_max_scr_t0
    add     x14, x14, :lo12:g_max_scr_t0
    adrp    x15, g_max_scr_t1
    add     x15, x15, :lo12:g_max_scr_t1
    csel    x14, x15, x14, ne

    ldr     w16, [x12]
    ldr     w17, [x14]
    add     w16, w16, w11
    cmp     w16, #0
    csel    w16, wzr, w16, lt
    cmp     w16, w17
    csel    w16, w17, w16, gt
    str     w16, [x12]
    mov     w0, #26
    ret

.Ltc_eval_sl:
    adrp    x9, g_sl_x
    ldr     w14, [x9, :lo12:g_sl_x]
    adrp    x9, g_sl_w
    ldr     w16, [x9, :lo12:g_sl_w]
    cmp     w16, #10
    blt     .Ltc_zero
    sub     w9, w3, w14
    cmp     w9, #0
    csel    w9, wzr, w9, lt
    cmp     w9, w16
    csel    w9, w16, w9, gt
    mov     w10, #80
    mul     w9, w9, w10
    udiv    w9, w9, w16
    add     w9, w9, #20
    adrp    x10, g_ov_alpha
    str     w9, [x10, :lo12:g_ov_alpha]
    add     w0, w9, #1000
    ret

.Ltc_up:
    adrp    x9, g_t_down
    str     wzr, [x9, :lo12:g_t_down]
    adrp    x9, g_t_slider
    ldr     w10, [x9, :lo12:g_t_slider]
    str     wzr, [x9, :lo12:g_t_slider]
    cbnz    w10, .Ltc_zero
    adrp    x9, g_t_drag
    ldr     w10, [x9, :lo12:g_t_drag]
    cbz     w10, .Ltc_hit_start
    // Was dragging -> kick off smooth VSync fling if |velY| >= 4!
    adrp    x9, g_vel_y
    ldr     w10, [x9, :lo12:g_vel_y]
    cmp     w10, #0
    cneg    w11, w10, lt
    cmp     w11, #4
    blt     .Ltc_fling_stop
    mov     w0, #28                     // action 28 = start smooth fling
    ret
.Ltc_fling_stop:
    str     wzr, [x9, :lo12:g_vel_y]
    mov     w0, #0
    ret

.Ltc_hit_start:
    adrp    x9, g_hit_cnt
    ldr     w10, [x9, :lo12:g_hit_cnt]
    adrp    x11, g_hits
    add     x11, x11, :lo12:g_hits
.Ltc_hit_lp:
    subs    w10, w10, #1
    blt     .Ltc_zero
    mov     w12, #20
    umull   x12, w10, w12
    add     x13, x11, x12
    ldr     w14, [x13, #0]
    ldr     w15, [x13, #4]
    ldr     w16, [x13, #8]
    ldr     w17, [x13, #12]
    cmp     w3, w14
    blt     .Ltc_hit_lp
    add     w12, w14, w16
    cmp     w3, w12
    bgt     .Ltc_hit_lp
    cmp     w4, w15
    blt     .Ltc_hit_lp
    add     w12, w15, w17
    cmp     w4, w12
    bgt     .Ltc_hit_lp
    ldr     w0, [x13, #16]
    cmp     w0, #100
    beq     .Ltc_hit_lp
    ret
.size Java_com_reborne_power_NativeCore_nativeUiTouch, .-Java_com_reborne_power_NativeCore_nativeUiTouch

// ============================================================================
// JNI 6b: int nativeUiTickFling()
// Advances smooth scroll inertia one VSync step with 0.92 exponential friction.
// Returns 1 while still flinging, 0 once settled (0 FPS idle!).
// ============================================================================
.global Java_com_reborne_power_NativeCore_nativeUiTickFling
.type Java_com_reborne_power_NativeCore_nativeUiTickFling, %function
Java_com_reborne_power_NativeCore_nativeUiTickFling:
    adrp    x9, g_vel_y
    ldr     w10, [x9, :lo12:g_vel_y]
    cbz     w10, .Ltf_stop

    adrp    x11, g_prefs_flags
    ldr     w11, [x11, :lo12:g_prefs_flags]
    tst     w11, #256
    adrp    x12, g_scroll_t0
    add     x12, x12, :lo12:g_scroll_t0
    adrp    x13, g_scroll_t1
    add     x13, x13, :lo12:g_scroll_t1
    csel    x12, x13, x12, ne

    adrp    x14, g_max_scr_t0
    add     x14, x14, :lo12:g_max_scr_t0
    adrp    x15, g_max_scr_t1
    add     x15, x15, :lo12:g_max_scr_t1
    csel    x14, x15, x14, ne

    ldr     w16, [x12]
    ldr     w17, [x14]
    add     w11, w16, w10
    cmp     w11, #0
    blt     .Ltf_clamp_min
    cmp     w11, w17
    bgt     .Ltf_clamp_max
    str     w11, [x12]

    // Friction: vel = vel * 92 / 100
    mov     w12, #92
    mul     w10, w10, w12
    mov     w12, #100
    sdiv    w10, w10, w12
    cmp     w10, #0
    cneg    w11, w10, lt
    cmp     w11, #2
    blt     .Ltf_stop
    str     w10, [x9, :lo12:g_vel_y]
    mov     w0, #1
    ret

.Ltf_clamp_min:
    str     wzr, [x12]
    b       .Ltf_stop
.Ltf_clamp_max:
    str     w17, [x12]
.Ltf_stop:
    str     wzr, [x9, :lo12:g_vel_y]
    mov     w0, #0
    ret
.size Java_com_reborne_power_NativeCore_nativeUiTickFling, .-Java_com_reborne_power_NativeCore_nativeUiTickFling

// ============================================================================
// JNI 7: void nativeUiRender(int phaseMilli)
// Full HD Pure-ASM Frame Render!
// ============================================================================
.global Java_com_reborne_power_NativeCore_nativeUiRender
.type Java_com_reborne_power_NativeCore_nativeUiRender, %function
Java_com_reborne_power_NativeCore_nativeUiRender:
    stp     x29, x30, [sp, #-144]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]
    stp     x27, x28, [sp, #80]
    stp     d8, d9, [sp, #96]
    stp     d10, d11, [sp, #112]
    stp     d12, d13, [sp, #128]
    sub     sp, sp, #112                // [sp+0..39] ctx, [sp+48..103] ANativeWindow_Buffer

    adrp    x9, g_phase_milli
    str     w2, [x9, :lo12:g_phase_milli]

    adrp    x9, g_win
    ldr     x20, [x9, :lo12:g_win]
    cbz     x20, .Lr_exit

    // Try pure-ASM OpenGL ES 2.0 hardware backend first!
    mov     x19, sp
    adrp    x9, g_buf_w
    ldr     w24, [x9, :lo12:g_buf_w]
    adrp    x9, g_buf_h
    ldr     w25, [x9, :lo12:g_buf_h]
    mov     w0, w24
    mov     w1, w25
    bl      gpu_begin_frame
    cbz     w0, .Lr_cpu_lock

    // GPU path: zero CPU framebuffer lock, zero 10 MB memory clears!
    mov     w27, #1                     // isGpu = 1
    str     xzr, [x19, #0]
    str     w24, [x19, #8]
    str     w25, [x19, #12]
    str     w24, [x19, #16]
    str     wzr, [x19, #20]
    str     w25, [x19, #24]
    str     wzr, [x19, #28]
    adrp    x9, g_hits
    add     x9, x9, :lo12:g_hits
    str     x9, [x19, #32]
    str     wzr, [x19, #40]             // ctx->xShift = 0
    str     w24, [x19, #48]             // ctx->fullW
    str     xzr, [x19, #64]             // base bits unused on GPU
    b       .Lr_ctx_ready

.Lr_cpu_lock:
    mov     w27, #0                     // isGpu = 0 (CPU fallback)
    mov     x0, x20
    add     x1, sp, #48
    mov     x2, #0
    bl      ANativeWindow_lock
    cbnz    w0, .Lr_exit

    ldr     x9, [sp, #64]               // buf.bits (ANativeWindow_Buffer offset +16 -> 48+16=64!)
    cbz     x9, .Lr_unlock
    str     x9, [x19, #0]
    ldr     w9, [sp, #48]               // width (1080)
    str     w9, [x19, #8]
    ldr     w10, [sp, #52]              // height
    str     w10, [x19, #12]
    ldr     w11, [sp, #56]              // stride
    str     w11, [x19, #16]
    str     wzr, [x19, #20]
    str     w10, [x19, #24]
    str     wzr, [x19, #28]
    adrp    x9, g_hits
    add     x9, x9, :lo12:g_hits
    str     x9, [x19, #32]
    str     wzr, [x19, #40]             // ctx->xShift = 0

.Lr_ctx_ready:
    // 1) Compute stickyEnd FIRST so ui_clear_from skips the occluded header!
    adrp    x9, g_prefs_flags
    ldr     w21, [x9, :lo12:g_prefs_flags]
    adrp    x9, g_top_in
    ldr     w22, [x9, :lo12:g_top_in]
    adrp    x9, g_wide_mode
    ldr     w26, [x9, :lo12:g_wide_mode]
    mov     w9, #274
    mov     w10, #132                   // compact single-row sticky header in wide 2-col mode!
    cmp     w26, #0
    csel    w9, w10, w9, ne
    add     w23, w22, w9                // stickyEnd

    // Background Clear (instant glClear on GPU tile RAM, or NEON clear below stickyEnd on CPU!)
    tst     w21, #1
    ldr     w0, =C_BG_DARK
    ldr     w10, =C_BG_AMOLED
    csel    w0, w10, w0, ne
    cbz     w27, .Lr_clr_cpu
    bl      gpu_clear
    b       .Lr_clr_done
.Lr_clr_cpu:
    mov     w1, w23
    bl      ui_clear_from
.Lr_clr_done:

    // 2) Scrollable Tab Content (clipped below sticky header+tabs)
    str     w23, [x19, #20]
    ldr     w10, [x19, #12]
    str     w10, [x19, #24]

    tst     w21, #256
    bne     .Lr_tab1

    adrp    x9, g_scroll_t0
    ldr     w9, [x9, :lo12:g_scroll_t0]
    sub     w0, w23, w9
    bl      render_tab0
    b       .Lr_header

.Lr_tab1:
    adrp    x9, g_scroll_t1
    ldr     w9, [x9, :lo12:g_scroll_t1]
    sub     w0, w23, w9
    bl      render_tab1

.Lr_header:
    // 3) Sticky Header + Tab Bar (full screen clip, col 0 full width)
    mov     w0, #0
    bl      ui_set_col
    str     wzr, [x19, #20]
    ldr     w10, [x19, #12]
    str     w10, [x19, #24]

    tst     w21, #1
    ldr     w4, =C_BG_DARK
    ldr     w10, =C_BG_AMOLED
    csel    w4, w10, w4, ne
    mov     w0, #0
    mov     w1, #0
    ldr     w2, [x19, #8]               // full buf width (1080 or 2124)
    mov     w3, w23
    bl      ui_fill_rect

    // Cyan status dot
    mov     w0, #54
    add     w1, w22, #52
    mov     w2, #13
    ldr     w3, =C_CYAN
    bl      ui_circle

    // "REBORNE" (Style 0 Bold 58px)
    mov     w0, #88
    add     w1, w22, #18
    adr     x2, .Ls_reborne
    ldr     w3, =C_TXT
    mov     w4, #0
    mov     w5, #0
    bl      ui_text

    // Subtitle "ARM64-ASM • Power Telemetry" (Style 6 Mono 27px)
    mov     w0, #15
    bl      get_str
    mov     x2, x0
    ldrb    w9, [x2]
    cbnz    w9, .Lr_sub_ok
    adr     x2, .Ls_sub_def
.Lr_sub_ok:
    mov     w0, #88
    add     w1, w22, #86
    ldr     w3, =C_SUB
    mov     w4, #6
    mov     w5, #0
    bl      ui_text

    // Right-side header controls (shifted +1044 in wide mode so they align with right edge x=2088!)
    cbz     w26, .Lr_hdr_btns
    mov     w0, #1044
    bl      ui_set_col
.Lr_hdr_btns:
    // Top-right Gear circle button (x=966, w=78, h=60)
    mov     w0, #966
    add     w1, w22, #30
    mov     w2, #78
    mov     w3, #60
    mov     w4, #30
    ldr     w5, =0x1AEED322
    ldr     w6, =0x99EED322
    bl      ui_rrect
    mov     w0, #1005
    add     w1, w22, #60
    mov     w2, #18
    ldr     w3, =C_CYAN
    bl      ui_icon_gear
    mov     w0, #962
    add     w1, w22, #22
    mov     w2, #86
    mov     w3, #76
    mov     w4, #27
    bl      ui_hit_add

    // NOTIF pill (x=820, w=130, h=60)
    mov     w0, #820
    add     w1, w22, #30
    mov     w2, #130
    mov     w3, #60
    adr     x4, .Ls_notif
    tst     w21, #4
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, ne
    mov     w6, #2
    bl      ui_pill

    // Mode pill (ADB / SHIZUKU / ROOT / STD API)
    mov     w0, #0
    bl      get_str
    mov     x4, x0
    ldrb    w9, [x4]
    cbnz    w9, .Lr_mod_ok
    adr     x4, .Ls_adb
.Lr_mod_ok:
    mov     x24, x4
    mov     x0, x4
    mov     w1, #3
    bl      ui_measure_text
    add     w2, w0, #48
    cmp     w2, #112
    mov     w9, #112
    csel    w2, w9, w2, lt
    mov     w9, #804
    sub     w0, w9, w2                  // x = 804 - w
    add     w1, w22, #30
    mov     w3, #60
    mov     x4, x24
    adrp    x9, g_tel
    add     x9, x9, :lo12:g_tel
    ldr     x10, [x9, #248]             // tel[31] = privilegeMode
    cmp     x10, #4                     // ADB
    beq     .Lr_mod_emr
    cmp     x10, #3                     // ROOT
    beq     .Lr_mod_emr
    cmp     x10, #2                     // SHIZUKU
    beq     .Lr_mod_cyn
    ldr     w5, =C_SUB
    b       .Lr_mod_draw
.Lr_mod_emr:
    ldr     w5, =C_EMR
    b       .Lr_mod_draw
.Lr_mod_cyn:
    ldr     w5, =C_CYAN
.Lr_mod_draw:
    mov     w6, #1
    bl      ui_pill

    // ---- Tab Bar: single-row inline center in wide mode, or full row below in portrait ----
    cbz     w26, .Lr_tabs_port
    mov     w0, #0
    bl      ui_set_col
    // Inline wide tab bar centered between brand and pills (x=610, y=top+18, w=960, h=94)
    mov     w0, #610
    add     w1, w22, #18
    mov     w2, #960
    mov     w3, #94
    mov     w4, #0
    bl      ui_card

    tst     w21, #256
    bne     .Lr_wt0_off
    mov     w0, #622
    add     w1, w22, #28
    mov     w2, #464
    mov     w3, #74
    mov     w4, #24
    ldr     w5, =0x1EEED322
    ldr     w6, =0x99EED322
    bl      ui_rrect
    ldr     w25, =C_CYAN
    b       .Lr_wt0_lbl
.Lr_wt0_off:
    ldr     w25, =C_TXT
.Lr_wt0_lbl:
    mov     w0, #738
    add     w1, w22, #65
    ldr     w2, =C_GOLD
    bl      ui_icon_bolt
    mov     w0, #766
    add     w1, w22, #47
    adr     x2, .Ls_tab0
    mov     w3, w25
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #618
    add     w1, w22, #16
    mov     w2, #472
    mov     w3, #98
    mov     w4, #5
    bl      ui_hit_add

    tst     w21, #256
    beq     .Lr_wt1_off
    mov     w0, #1094
    add     w1, w22, #28
    mov     w2, #464
    mov     w3, #74
    mov     w4, #24
    ldr     w5, =0x1EEED322
    ldr     w6, =0x99EED322
    bl      ui_rrect
    ldr     w25, =C_CYAN
    b       .Lr_wt1_lbl
.Lr_wt1_off:
    ldr     w25, =C_TXT
.Lr_wt1_lbl:
    mov     w0, #1162
    add     w1, w22, #65
    bl      ui_icon_chart
    mov     w0, #1190
    add     w1, w22, #47
    adr     x2, .Ls_tab1
    mov     w3, w25
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #1090
    add     w1, w22, #16
    mov     w2, #472
    mov     w3, #98
    mov     w4, #6
    bl      ui_hit_add
    b       .Lr_after_tabs

.Lr_tabs_port:
    // ---- Tab Bar Container (x=36, y=top+142, w=1008, h=110, r=36) ----
    mov     w0, #36
    add     w1, w22, #142
    mov     w2, #1008
    mov     w3, #110
    mov     w4, #0
    bl      ui_card

    // Tab 0 pill (x=50, y=top+156, w=484, h=82, r=28)
    tst     w21, #256
    bne     .Lr_t0_off
    mov     w0, #50
    add     w1, w22, #156
    mov     w2, #484
    mov     w3, #82
    mov     w4, #28
    ldr     w5, =0x1EEED322
    ldr     w6, =0x99EED322
    bl      ui_rrect
    ldr     w25, =C_CYAN
    b       .Lr_t0_lbl
.Lr_t0_off:
    ldr     w25, =C_TXT
.Lr_t0_lbl:
    // Crisp gold bolt + "Charge & Flux"
    mov     w0, #176
    add     w1, w22, #197
    ldr     w2, =C_GOLD
    bl      ui_icon_bolt
    mov     w0, #204
    add     w1, w22, #178
    adr     x2, .Ls_tab0
    mov     w3, w25
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #46
    add     w1, w22, #146
    mov     w2, #490
    mov     w3, #102
    mov     w4, #5
    bl      ui_hit_add

    // Tab 1 pill (x=546, y=top+156, w=484, h=82, r=28)
    tst     w21, #256
    beq     .Lr_t1_off
    mov     w0, #546
    add     w1, w22, #156
    mov     w2, #484
    mov     w3, #82
    mov     w4, #28
    ldr     w5, =0x1EEED322
    ldr     w6, =0x99EED322
    bl      ui_rrect
    ldr     w25, =C_CYAN
    b       .Lr_t1_lbl
.Lr_t1_off:
    ldr     w25, =C_TXT
.Lr_t1_lbl:
    // Crisp mini 3-bar chart icon + "Conso & Historique"
    mov     w0, #622
    add     w1, w22, #197
    bl      ui_icon_chart
    mov     w0, #650
    add     w1, w22, #178
    adr     x2, .Ls_tab1
    mov     w3, w25
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #544
    add     w1, w22, #146
    mov     w2, #492
    mov     w3, #102
    mov     w4, #6
    bl      ui_hit_add

.Lr_after_tabs:
    // 4) Settings Modal Overlay (if bit 7 set)
    tst     w21, #128
    beq     .Lr_commit_hits
    bl      render_settings_modal

.Lr_commit_hits:
    ldr     w9, [x19, #28]
    adrp    x10, g_hit_cnt
    str     w9, [x10, :lo12:g_hit_cnt]

.Lr_unlock:
    cbz     w27, .Lr_cpu_unlock
    bl      gpu_end_frame
    b       .Lr_exit
.Lr_cpu_unlock:
    mov     x0, x20
    bl      ANativeWindow_unlockAndPost

.Lr_exit:
    add     sp, sp, #112
    ldp     d12, d13, [sp, #128]
    ldp     d10, d11, [sp, #112]
    ldp     d8, d9, [sp, #96]
    ldp     x27, x28, [sp, #80]
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #144
    ret
.size Java_com_reborne_power_NativeCore_nativeUiRender, .-Java_com_reborne_power_NativeCore_nativeUiRender

// ============================================================================
// render_tab0(x19=ctx, w0=startY) — Exact Original Design Tab 0 (Charge & Flux)
// ============================================================================
.type render_tab0, %function
render_tab0:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    stp     x28, xzr, [sp, #80]
    sub     sp, sp, #256                // local text formatting buffer [sp..sp+255]

    mov     w20, w0                     // y cursor
    mov     w21, w0                     // startY (for maxScroll)
    adrp    x22, g_tel
    add     x22, x22, :lo12:g_tel
    ldr     x23, [x22, #0]              // tel[0] flags
    adrp    x9, g_prefs_flags
    ldr     w24, [x9, :lo12:g_prefs_flags]

    // ========================================================================
    // CARD 1: FLUX D'ÉNERGIE & RENDEMENT / ROUTAGE (Adaptive + Full-HW Option!)
    // ========================================================================
    tst     w24, #2                     // flowDetailed?
    beq     .Lt0_c1_h_cmp
    // Downstream converters extra height (+188px if HAS_CPU_BUCK (bit21) or HAS_DISP_BOOST (bit22))
    // PLUS dedicated SoC CPU/GPU final stage (+184px ALWAYS in Detailed Schematic!)
    mov     w10, #184                   // socExtra = 184
    tst     x23, #0x600000
    beq     .Lt0_c1_h_nc
    add     w10, w10, #188              // +188 for Buck CPU / Boost Display row
.Lt0_c1_h_nc:
    // Unplugged & !flowFullHw & !RTX -> compact 2-tier active battery schematic + SoC
    tst     x23, #1                     // plugged?
    bne     .Lt0_c1_h_pl
    tst     x23, #0x08000000            // RTX_ACTIVE (Reverse Qi TX)?
    bne     .Lt0_c1_h_pl
    tst     w24, #512                   // flowFullHw?
    beq     .Lt0_c1_h_unpl
.Lt0_c1_h_pl:
    // Dual-column charger row if (plugged && directPps) OR (flowFullHw && (HAS_PUMP || HAS_FAST_IC))
    mov     x12, #2049
    and     x13, x23, x12
    cmp     x13, x12
    beq     .Lt0_c1_h_dual
    tst     w24, #512                   // flowFullHw?
    beq     .Lt0_c1_h_sgl
    tst     x23, #0x40000               // HAS_PUMP?
    bne     .Lt0_c1_h_dual
    tst     x23, #0x100000              // HAS_FAST_IC?
    bne     .Lt0_c1_h_dual
.Lt0_c1_h_sgl:
    mov     w25, #882
    add     w25, w25, w10
    b       .Lt0_c1_h_thr
.Lt0_c1_h_dual:
    mov     w25, #858
    add     w25, w25, w10
    b       .Lt0_c1_h_thr
.Lt0_c1_h_unpl:
    mov     w25, #598
    add     w25, w25, w10
    b       .Lt0_c1_h_thr
.Lt0_c1_h_cmp:
    mov     w25, #490                   // compact height
.Lt0_c1_h_thr:
    tst     x23, #256                   // isThrottled?
    beq     .Lt0_c1_h_ok
    add     w25, w25, #176              // room for sleek throttle warning banner
.Lt0_c1_h_ok:
    mov     w0, #36
    mov     w1, w20
    mov     w2, #1008
    mov     w3, w25
    mov     w4, #0
    bl      ui_card

    // Card 1 Header
    mov     w0, #72
    add     w1, w20, #34
    tst     w24, #2
    adr     x2, .Ls_flux_compact
    adr     x9, .Ls_flux_detail
    csel    x2, x9, x2, ne
    ldr     w3, =C_CYAN
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    // Toggle DÉTAIL / DÉTAIL ON pill
    mov     w0, #810
    add     w1, w20, #22
    mov     w2, #200
    mov     w3, #58
    tst     w24, #2
    adr     x4, .Ls_det_off
    adr     x9, .Ls_det_on
    csel    x4, x9, x4, ne
    ldr     w5, =C_SUB
    ldr     w9, =C_EMR
    csel    w5, w9, w5, ne
    mov     w6, #4
    bl      ui_pill_tr

    tst     w24, #2
    bne     .Lt0_detailed

    // ---- COMPACT FLOW DIAGRAM (exact match to original PowerFlowView.java!) ----
    tst     x23, #1                     // plugged?
    bne     .Lt0_cmp_plugged

    // UNPLUGGED 2-BOX MODE: BATTERIE (Coral) ──SORTIE BATTERIE / mA──► SYSTÈME (Amber)
    mov     w0, #388
    add     w1, w20, #276
    mov     w2, #692
    add     w3, w20, #276
    ldr     w4, =C_COR
    ldr     x9, [x22, #136]             // pBatOutMw
    cmp     x9, #10
    cset    w5, gt
    bl      ui_flow_wire

    mov     w0, #540
    add     w1, w20, #224
    adr     x2, .Ls_sbat
    ldr     w3, =C_COR
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    mov     x0, sp
    ldr     x1, [x22, #80]              // iBatUa
    cmp     x1, #0
    cneg    x1, x1, lt
    mov     w2, #0
    bl      fmt_curr
    mov     w0, #540
    add     w1, w20, #300
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Left Coral Box: BATTERIE (x=76, y+184, w=312, h=184, r=30)
    mov     w0, #76
    add     w1, w20, #184
    mov     w2, #312
    mov     w3, #184
    mov     w4, #30
    ldr     w5, =C_COR
    bl      ui_tint_box
    mov     w0, #232
    add     w1, w20, #210
    adr     x2, .Ls_batterie
    ldr     w3, =C_COR
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr
    mov     x0, sp
    ldr     x1, [x22, #176]             // socPercent
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #232
    add     w1, w20, #248
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text
    mov     x0, sp
    ldr     x1, [x22, #72]              // vBatUv
    mov     x9, #10000
    sdiv    x1, x1, x9
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    bl      fmt_bat_temp
    mov     w0, #232
    add     w1, w20, #310
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Right Amber Box: SYSTÈME (x=692, y+184, w=312, h=184, r=30)
    mov     w0, #692
    add     w1, w20, #184
    mov     w2, #312
    mov     w3, #184
    mov     w4, #30
    ldr     w5, =C_AMB
    bl      ui_tint_box
    mov     w0, #848
    add     w1, w20, #210
    adr     x2, .Ls_systeme
    ldr     w3, =C_AMB
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr
    mov     x0, sp
    ldr     x1, [x22, #128]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #848
    add     w1, w20, #248
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text
    mov     w0, #848
    add     w1, w20, #310
    adr     x2, .Ls_conso_act
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text_tr

    add     w26, w20, #480
    b       .Lt0_throttle_chk

.Lt0_cmp_plugged:
    // PLUGGED 3-NODE FLOW + PMIC RING (Violet for Qi wireless, Cyan for USB)
    tst     x23, #2
    ldr     w27, =C_CYAN
    ldr     w9, =C_VIO
    csel    w27, w9, w27, ne            // inCol

    // 1) Entrée -> PMIC Ring: (350, y+276) -> (406, y+276)
    mov     w0, #350
    add     w1, w20, #276
    mov     w2, #406
    add     w3, w20, #276
    mov     w4, w27
    ldr     x9, [x22, #24]
    cmp     x9, #40
    cset    w5, gt
    bl      ui_flow_wire

    // 2) PMIC Ring -> Batterie (Bezier): (638, y+276) -> (712, y+184)
    mov     w0, #638
    add     w1, w20, #276
    mov     w2, #712
    add     w3, w20, #184
    ldr     x9, [x22, #96]              // pBatMw signed
    cmp     x9, #0
    ldr     w4, =C_EMR
    ldr     w10, =C_COR
    csel    w4, w10, w4, lt
    cneg    x10, x9, lt
    cmp     x10, #20
    cset    w5, gt
    orr     w5, w5, #4                  // bezier
    cmp     x9, #0
    bge     .Lt0_bw_fwd
    orr     w5, w5, #2                  // reverse
.Lt0_bw_fwd:
    bl      ui_flow_wire

    // 3) PMIC Ring -> Système (Bezier): (638, y+276) -> (712, y+374)
    mov     w0, #638
    add     w1, w20, #276
    mov     w2, #712
    add     w3, w20, #374
    ldr     w4, =C_AMB
    ldr     x9, [x22, #128]             // pSysMw
    cmp     x9, #20
    cset    w5, gt
    orr     w5, w5, #4
    bl      ui_flow_wire

    // Center PMIC Efficiency Ring (cx=522, cy=y+276, rMid=104, halfThick=10)
    mov     w0, #522
    add     w1, w20, #276
    mov     w2, #104
    mov     w3, #10
    mov     w4, #0
    mov     w5, #360
    ldr     w6, =C_TRACK
    bl      ui_ring_arc

    ldr     x9, [x22, #160]             // effPmicPermille
    cmp     x9, #0
    blt     .Lt0_ring_txt
    mov     x10, #360
    mul     x9, x9, x10
    mov     x10, #1000
    sdiv    x9, x9, x10
    cmp     x9, #8
    mov     x10, #8
    csel    x9, x10, x9, lt
    cmp     x9, #360
    mov     x10, #360
    csel    x9, x10, x9, gt
    mov     w0, #522
    add     w1, w20, #276
    mov     w2, #104
    mov     w3, #10
    mov     w4, #-90
    mov     w5, w9
    ldr     x11, [x22, #160]
    cmp     x11, #850
    ldr     w6, =C_EMR
    ldr     w12, =C_AMB
    csel    w6, w6, w12, ge
    bl      ui_ring_arc

.Lt0_ring_txt:
    mov     w0, #522
    add     w1, w20, #214
    adr     x2, .Ls_pmic_eta
    ldr     w3, =C_SUB
    mov     w4, #5
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x9, [x22, #160]
    cmp     x9, #0
    blt     .Lt0_eff_na
    tst     x23, #512
    beq     .Lt0_eff_nt
    mov     w10, #'~'
    strb    w10, [x0], #1
.Lt0_eff_nt:
    mov     x1, x9
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w10, #'%'
    strb    w10, [x0], #1
    strb    wzr, [x0]
    b       .Lt0_eff_dr
.Lt0_eff_na:
    adr     x1, .Ls_dash
    bl      fmt_str
.Lt0_eff_dr:
    mov     w0, #522
    add     w1, w20, #252
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text

    // Loss below % inside ring ("~-0.34 W" if estimated, "-0.34 W" if measured)
    ldr     x9, [x22, #152]             // pLossMw
    cmp     x9, #0
    ble     .Lt0_in_box
    mov     x0, sp
    tst     x23, #512                   // isEffPmicEstimated?
    beq     .Lt0_rloss_nt
    mov     w10, #'~'
    strb    w10, [x0], #1
.Lt0_rloss_nt:
    mov     w10, #'-'
    strb    w10, [x0], #1
    mov     x1, x9
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #522
    add     w1, w20, #310
    mov     x2, sp
    ldr     w3, =C_EMR
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

.Lt0_in_box:
    // Left Box: ENTRÉE / SANS-FIL (x=76, y+186, w=274, h=180, r=30)
    mov     w0, #76
    add     w1, w20, #186
    mov     w2, #274
    mov     w3, #180
    mov     w4, #30
    mov     w5, w27
    bl      ui_tint_box

    mov     w0, #213
    add     w1, w20, #212
    tst     x23, #2
    adr     x2, .Ls_entree
    adr     x9, .Ls_qi_in
    csel    x2, x9, x2, ne
    mov     w3, w27
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    mov     x0, sp
    tst     x23, #16
    beq     .Lt0_pin_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_pin_nt:
    ldr     x1, [x22, #24]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #213
    add     w1, w20, #252
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x22, #8]               // vInUv
    cmp     x1, #1000
    blt     .Lt0_vin_off
    tst     x23, #4                     // hasLiveVbus?
    bne     .Lt0_vin_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_vin_nt:
    mov     x9, #10000
    sdiv    x1, x1, x9
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'V'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    b       .Lt0_vin_dr
.Lt0_vin_off:
    adr     x1, .Ls_debr
    bl      fmt_str_tr
.Lt0_vin_dr:
    mov     w0, #213
    add     w1, w20, #312
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Right Top Box: BATTERIE (x=712, y+104, w=296, h=162, r=30)
    ldr     x9, [x22, #96]
    cmp     x9, #0
    ldr     w26, =C_EMR
    ldr     w10, =C_COR
    csel    w26, w10, w26, lt
    mov     w0, #712
    add     w1, w20, #104
    mov     w2, #296
    mov     w3, #162
    mov     w4, #30
    mov     w5, w26
    bl      ui_tint_box

    mov     w0, #860
    add     w1, w20, #126
    adr     x2, .Ls_batterie
    mov     w3, w26
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    mov     x0, sp
    ldr     x1, [x22, #96]
    mov     w2, #1
    bl      fmt_watts
    mov     w0, #860
    add     w1, w20, #162
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text

    // "41% • 3.98V • 33.0°C"
    mov     x0, sp
    ldr     x1, [x22, #176]             // socPercent
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_dot
    bl      fmt_str
    ldr     x1, [x22, #72]              // vBatUv
    mov     x9, #10000
    sdiv    x1, x1, x9
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    bl      fmt_bat_temp
    mov     w0, #860
    add     w1, w20, #220
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Right Bottom Box: SYSTÈME (x=712, y+294, w=296, h=162, r=30)
    mov     w0, #712
    add     w1, w20, #294
    mov     w2, #296
    mov     w3, #162
    mov     w4, #30
    ldr     w5, =C_AMB
    bl      ui_tint_box

    mov     w0, #860
    add     w1, w20, #316
    adr     x2, .Ls_systeme
    ldr     w3, =C_AMB
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    mov     x0, sp
    tst     x23, #32
    beq     .Lt0_ps_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_ps_nt:
    ldr     x1, [x22, #128]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #860
    add     w1, w20, #352
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text

    mov     w0, #860
    add     w1, w20, #410
    tst     x23, #32
    adr     x2, .Ls_mesure
    adr     x9, .Ls_estime
    csel    x2, x9, x2, ne
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text_tr

    add     w26, w20, #480              // banner anchor
    b       .Lt0_throttle_chk

    // ---- HARDWARE-ADAPTIVE & FULL-PCB DETAILED SCHEMATIC ----
.Lt0_detailed:
    // Stack slots [sp+224..248]:
    // [sp+248]=pumpActive, [sp+244]=buckActive, [sp+240]=batState (0=iso,1=chg,2=dis),
    // [sp+236]=fetClosed, [sp+232]=inCol, [sp+228]=botY, [sp+224]=dualCharger
    tst     x23, #1
    bne     .Lt0_det_main
    tst     x23, #0x08000000            // RTX_ACTIVE -> show Qi TX schematic even when unplugged!
    bne     .Lt0_det_main
    tst     w24, #512                   // flowFullHw?
    beq     .Lt0_det_unpl               // Active-only & unplugged -> sleek 2-tier battery schematic!

.Lt0_det_main:
    tst     x23, #1
    cset    w27, ne                     // pluggedFlag

    // inCol: Violet if wireless OR RTX_ACTIVE, Cyan if USB, Dim if unplugged & !RTX
    tst     x23, #2
    ldr     w26, =C_CYAN
    ldr     w9, =C_VIO
    csel    w26, w9, w26, ne
    cbnz    w27, .Lt0_d_incol_ok
    tst     x23, #0x08000000
    ldr     w26, =C_DIM
    csel    w26, w9, w26, ne
.Lt0_d_incol_ok:
    str     w26, [sp, #232]

    // pumpActive = plugged && directPps
    mov     x10, #2049
    and     x9, x23, x10
    cmp     x9, x10
    cset    w9, eq
    str     w9, [sp, #248]

    // dualCharger = pumpActive || (flowFullHw && (HAS_PUMP || HAS_FAST_IC))
    mov     w10, w9
    cbnz    w10, .Lt0_d_dual_st
    tst     w24, #512
    beq     .Lt0_d_dual_st
    tst     x23, #0x40000               // HAS_PUMP
    bne     .Lt0_d_dual_1
    tst     x23, #0x100000              // HAS_FAST_IC
    beq     .Lt0_d_dual_st
.Lt0_d_dual_1:
    mov     w10, #1
.Lt0_d_dual_st:
    str     w10, [sp, #224]

    // buckActive = plugged && (!directPps || pSysMw > 50)
    mov     w28, #0
    cbz     w27, .Lt0_d_bkact_st
    cbz     w9, .Lt0_d_bkact_1
    ldr     x10, [x22, #128]
    cmp     x10, #50
    cset    w28, gt
    b       .Lt0_d_bkact_st
.Lt0_d_bkact_1:
    mov     w28, #1
.Lt0_d_bkact_st:
    str     w28, [sp, #244]

    // batState: 1=charging (plugged && pBatMw>=100), 2=discharging (pBatMw<=-100 || (!plugged && (pBatMw<-20 || pSysMw>20))), 0=isolated
    ldr     x10, [x22, #96]
    mov     w11, #0
    cbz     w27, .Lt0_d_bs_unpl
    cmp     x10, #100
    blt     .Lt0_d_bs_chkneg
    mov     w11, #1
    b       .Lt0_d_bs_st
.Lt0_d_bs_chkneg:
    cmp     x10, #-100
    bgt     .Lt0_d_bs_st
    mov     w11, #2
    b       .Lt0_d_bs_st
.Lt0_d_bs_unpl:
    cmp     x10, #-20
    blt     .Lt0_d_bs_dis
    ldr     x12, [x22, #128]
    cmp     x12, #20
    ble     .Lt0_d_bs_st
.Lt0_d_bs_dis:
    mov     w11, #2
.Lt0_d_bs_st:
    str     w11, [sp, #240]

    // fetClosed = (!pumpActive && batState != 0) || (pumpActive && batState == 2)
    mov     w12, #0
    cbz     w9, .Lt0_d_fet_nopmp
    cmp     w11, #2
    cset    w12, eq
    b       .Lt0_d_fet_st
.Lt0_d_fet_nopmp:
    cmp     w11, #0
    cset    w12, ne
.Lt0_d_fet_st:
    str     w12, [sp, #236]

    // ---- ROW 1: TOP INPUT SOURCE(S) ----
    // If flowFullHw && HAS_WIRELESS -> dual top boxes (USB-C left cx=296 + Bobine Qi right cx=784)
    str     wzr, [sp, #220]             // dualTop = 0
    tst     w24, #512
    beq     .Lt0_d_top_single
    tst     x23, #0x800000              // HAS_WIRELESS (bit 23)?
    beq     .Lt0_d_top_single
    mov     w9, #1
    str     w9, [sp, #220]              // dualTop = 1

    // Dual Source Left: PORT USB-C (x=76, y+106, w=440, h=152)
    mov     w9, #0
    tst     x23, #1
    beq     .Lt0_du_usb_col
    tst     x23, #2
    cset    w9, eq                      // usbActive = plugged && !wireless
.Lt0_du_usb_col:
    mov     w0, #76
    add     w1, w20, #106
    mov     w2, #440
    mov     w3, #152
    mov     w4, #28
    cbnz    w9, .Lt0_du_uon
    ldr     w5, =C_DIM
    b       .Lt0_du_ubx
.Lt0_du_uon:
    ldr     w5, =C_CYAN
.Lt0_du_ubx:
    fmov    s20, w9
    bl      ui_tint_box

    mov     w0, #296
    add     w1, w20, #120
    adr     x2, .Ls_port_usbc_s
    fmov    w9, s20
    cmp     w9, #0
    ldr     w3, =C_CYAN
    ldr     w10, =C_DIM
    csel    w3, w3, w10, ne
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    mov     w0, #7
    bl      get_str
    mov     x2, x0
    mov     w0, #296
    add     w1, w20, #150
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    fmov    w9, s20
    cbz     w9, .Lt0_du_uoff_t
    tst     x23, #4
    bne     .Lt0_du_uv_nt
    mov     w10, #'~'
    strb    w10, [x0], #1
.Lt0_du_uv_nt:
    ldr     x1, [x22, #8]
    mov     x10, #10000
    sdiv    x1, x1, x10
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    tst     x23, #16                    // pInEstimated?
    beq     .Lt0_du_up_nt
    mov     w10, #'~'
    strb    w10, [x0], #1
.Lt0_du_up_nt:
    ldr     x1, [x22, #24]
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_du_uv_dr
.Lt0_du_uoff_t:
    adr     x1, .Ls_en_veille
    bl      fmt_str_tr
.Lt0_du_uv_dr:
    mov     w0, #296
    add     w1, w20, #190
    mov     x2, sp
    fmov    w9, s20
    cmp     w9, #0
    ldr     w3, =C_TXT
    ldr     w10, =C_SUB
    csel    w3, w3, w10, ne
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    // Dual Source Right: BOBINE QI SANS-FIL / QI INVERSÉ (TX) (x=564, y+106, w=440, h=152)
    mov     w9, #0
    tst     x23, #0x08000000            // RTX_ACTIVE?
    bne     .Lt0_du_qi_rtx_on
    tst     x23, #1
    beq     .Lt0_du_qi_col
    tst     x23, #2
    cset    w9, ne                      // qiActive = plugged && wireless
    b       .Lt0_du_qi_col
.Lt0_du_qi_rtx_on:
    mov     w9, #2                      // 2 = RTX Reverse Qi TX active!
.Lt0_du_qi_col:
    mov     w0, #564
    add     w1, w20, #106
    mov     w2, #440
    mov     w3, #152
    mov     w4, #28
    cbnz    w9, .Lt0_du_qon
    ldr     w5, =C_DIM
    b       .Lt0_du_qbx
.Lt0_du_qon:
    ldr     w5, =C_VIO
.Lt0_du_qbx:
    fmov    s20, w9
    bl      ui_tint_box

    mov     w0, #784
    add     w1, w20, #120
    fmov    w9, s20
    cmp     w9, #2
    adr     x2, .Ls_bob_qi_s
    adr     x10, .Ls_qi_rtx_s
    csel    x2, x10, x2, eq
    cmp     w9, #0
    ldr     w3, =C_VIO
    ldr     w10, =C_DIM
    csel    w3, w3, w10, ne
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    mov     w0, #12
    bl      get_str
    mov     x2, x0
    mov     w0, #784
    add     w1, w20, #150
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    fmov    w9, s20
    cbz     w9, .Lt0_du_qoff_t
    cmp     w9, #2
    beq     .Lt0_du_qrtx_t
    tst     x23, #4                     // hasLiveVbus?
    bne     .Lt0_du_qv_nt
    mov     w10, #'~'
    strb    w10, [x0], #1
.Lt0_du_qv_nt:
    ldr     x1, [x22, #8]
    mov     x10, #10000
    sdiv    x1, x1, x10
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    tst     x23, #16                    // pInEstimated?
    beq     .Lt0_du_qp_nt
    mov     w10, #'~'
    strb    w10, [x0], #1
.Lt0_du_qp_nt:
    ldr     x1, [x22, #24]
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_du_qv_dr
.Lt0_du_qrtx_t:
    tst     x23, #0x20000000            // RTX_TRANSFERRING?
    beq     .Lt0_du_qrtx_rdy
    ldr     x1, [x22, #456]             // vRtxUv (measured coil voltage if > 0)
    ldr     x10, =1000000
    cmp     x1, x10
    blt     .Lt0_du_qrtx_pw
    mov     x10, #10000
    sdiv    x1, x1, x10
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
.Lt0_du_qrtx_pw:
    tst     x23, #0x10000000            // RTX_MEASURED?
    bne     .Lt0_du_qrtx_nt
    mov     w10, #'~'
    strb    w10, [x0], #1
.Lt0_du_qrtx_nt:
    ldr     x1, [x22, #448]             // pRtxMw
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_du_qv_dr
.Lt0_du_qrtx_rdy:
    adr     x1, .Ls_rtx_pret
    bl      fmt_str_tr
    b       .Lt0_du_qv_dr
.Lt0_du_qoff_t:
    adr     x1, .Ls_en_veille
    bl      fmt_str_tr
.Lt0_du_qv_dr:
    mov     w0, #784
    add     w1, w20, #190
    mov     x2, sp
    fmov    w9, s20
    cmp     w9, #0
    ldr     w3, =C_TXT
    ldr     w10, =C_SUB
    csel    w3, w3, w10, ne
    mov     w4, #2
    mov     w5, #1
    bl      ui_text
    b       .Lt0_d_after_top

.Lt0_d_top_single:
    // Single centered Top Source Box: x=176, y+106, w=728, h=152, r=28
    mov     w0, #176
    add     w1, w20, #106
    mov     w2, #728
    mov     w3, #152
    mov     w4, #28
    ldr     w5, [sp, #232]
    bl      ui_tint_box

    // Line 1: "PORT USB-C • ...", "BOBINE QI SANS-FIL • ...", or "QI INVERSÉ (TX) • ..."
    mov     x0, sp
    tst     x23, #1
    bne     .Lt0_d_src1_pl
    tst     x23, #0x08000000            // unplugged && RTX_ACTIVE
    bne     .Lt0_d_rtx_hdr
.Lt0_d_src1_pl:
    tst     x23, #2
    bne     .Lt0_d_qi
    adr     x1, .Ls_port_usbc
    bl      fmt_str_tr
    mov     w0, #7
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    bl      .Ls_append_end
    b       .Lt0_d_src1
.Lt0_d_rtx_hdr:
    adr     x1, .Ls_qi_rtx_pfx
    bl      fmt_str_tr
    mov     w0, #12
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    bl      .Ls_append_end
    b       .Lt0_d_src1
.Lt0_d_qi:
    adr     x1, .Ls_bob_qi
    bl      fmt_str_tr
    mov     w0, #12
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    bl      .Ls_append_end
.Lt0_d_src1:
    mov     w0, #540
    add     w1, w20, #122
    mov     x2, sp
    ldr     w3, [sp, #232]
    mov     w4, #5
    mov     w5, #1
    bl      ui_text

    // Line 2: "4.63V • ~959 mA • ~4.45 W" or Reverse Qi TX power
    mov     x0, sp
    tst     x23, #1
    beq     .Lt0_d_src2_unpl
    tst     x23, #4
    bne     .Lt0_d_src2_vnt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_d_src2_vnt:
    ldr     x1, [x22, #8]
    mov     x9, #10000
    sdiv    x1, x1, x9
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    tst     x23, #8                     // hasLiveInputCurrent?
    beq     .Lt0_d_src2_it
    tst     x23, #16                    // pInEstimated?
    beq     .Lt0_d_src2_int
.Lt0_d_src2_it:
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_d_src2_int:
    ldr     x1, [x22, #16]
    mov     w2, #0
    bl      fmt_curr
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    tst     x23, #16
    beq     .Lt0_d_src2_pnt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_d_src2_pnt:
    ldr     x1, [x22, #24]
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_d_src2_dr
.Lt0_d_src2_unpl:
    tst     x23, #0x08000000
    bne     .Lt0_d_src2_rtx
    adr     x1, .Ls_debr
    bl      fmt_str_tr
    b       .Lt0_d_src2_dr
.Lt0_d_src2_rtx:
    tst     x23, #0x20000000
    beq     .Lt0_d_src2_rtx_rdy
    tst     x23, #0x10000000
    bne     .Lt0_d_src2_rtx_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_d_src2_rtx_nt:
    ldr     x1, [x22, #448]
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_d_src2_dr
.Lt0_d_src2_rtx_rdy:
    adr     x1, .Ls_rtx_pret
    bl      fmt_str_tr
.Lt0_d_src2_dr:
    mov     w0, #540
    add     w1, w20, #156
    mov     x2, sp
    ldr     w3, =C_TXT
    tst     x23, #1
    bne     .Lt0_d_src2_c_ok
    tst     x23, #0x08000000
    ldr     w9, =C_DIM
    csel    w3, w3, w9, ne
.Lt0_d_src2_c_ok:
    mov     w4, #1
    mov     w5, #1
    bl      ui_text

    // Line 3: "<activeProtocol> [• Ri 597mΩ]"
    mov     x0, sp
    mov     w0, #1
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    bl      fmt_str
    ldr     x9, [x22, #56]
    cmp     x9, #0
    ble     .Lt0_d_src3
    adr     x1, .Ls_ri_dot
    bl      fmt_str
    ldr     x1, [x22, #56]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_mohm
    bl      fmt_str
.Lt0_d_src3:
    mov     w0, #540
    add     w1, w20, #214
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

.Lt0_d_after_top:
    // Dispatch: Dual-Column Charger Row (PPS active OR Full-HW with real Pump/AFC) vs Single-Column NVDC Buck!
    ldr     w9, [sp, #224]              // dualCharger
    cbnz    w9, .Lt0_det_dual_chg

    // ========================================================================
    // TOPOLOGY A: SINGLE-PATH NVDC BUCK (Centered, active OR greyed if Full-HW unplugged)
    // ========================================================================
    ldr     w9, [sp, #220]              // dualTop (USB cx=296 + Qi cx=784)?
    cbnz    w9, .Lt0_s_inw_dual
    mov     w0, #540
    add     w1, w20, #258
    mov     w2, #540
    add     w3, w20, #328
    ldr     w4, [sp, #232]
    ldr     w5, [sp, #244]              // buckActive
    cbnz    w5, .Lt0_s_inw
    tst     x23, #0x08000000            // RTX_ACTIVE -> upward Violet beads from Buck to Qi TX!
    beq     .Lt0_s_inw_dash
    ldr     w4, =C_VIO
    mov     w5, #3                      // active + reverse (upward)
    b       .Lt0_s_inw
.Lt0_s_inw_dash:
    mov     w5, #8                      // dashed when unplugged in Full-HW
.Lt0_s_inw:
    bl      ui_flow_wire
    b       .Lt0_s_inw_done

.Lt0_s_inw_dual:
    // Dual top (USB cx=296, Qi cx=784) feeding centered Buck (cx=540)
    ldr     w9, [sp, #244]              // buckActive
    cbz     w9, .Lt0_s_inw_d_off
    tst     x23, #2                     // wireless?
    bne     .Lt0_s_inw_d_qi
    // USB active (left): if RTX_ACTIVE, animate upward Violet bus to Qi TX, else Qi dashed
    tst     x23, #0x08000000
    bne     .Lt0_s_inw_d_urtx
    mov     w0, #784
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #540
    add     w4, w20, #292
    ldr     w5, =C_DIM
    mov     w6, #8
    bl      ui_flow_bus
    b       .Lt0_s_inw_d_ub
.Lt0_s_inw_d_urtx:
    mov     w0, #540
    add     w1, w20, #292
    add     w2, w20, #292
    mov     w3, #784
    add     w4, w20, #258
    ldr     w5, =C_VIO
    mov     w6, #1
    bl      ui_flow_bus
.Lt0_s_inw_d_ub:
    mov     w0, #296
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #540
    add     w4, w20, #328
    ldr     w5, [sp, #232]
    mov     w6, #1
    bl      ui_flow_bus
    b       .Lt0_s_inw_done
.Lt0_s_inw_d_qi:
    // Qi active (right): draw USB standby dashed first, then Qi active L-bus ON TOP
    mov     w0, #296
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #540
    add     w4, w20, #292
    ldr     w5, =C_DIM
    mov     w6, #8
    bl      ui_flow_bus
    mov     w0, #784
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #540
    add     w4, w20, #328
    ldr     w5, [sp, #232]
    mov     w6, #1
    bl      ui_flow_bus
    b       .Lt0_s_inw_done
.Lt0_s_inw_d_off:
    // Unplugged: USB dashed; if RTX_ACTIVE animate Violet bus UPWARD from Buck (540,y+328) -> Qi TX (784,y+258)!
    mov     w0, #296
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #540
    add     w4, w20, #328
    ldr     w5, =C_DIM
    mov     w6, #8
    bl      ui_flow_bus
    tst     x23, #0x08000000
    bne     .Lt0_s_inw_d_rtx
    mov     w0, #784
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #540
    add     w4, w20, #292
    ldr     w5, =C_DIM
    mov     w6, #8
    bl      ui_flow_bus
    b       .Lt0_s_inw_done
.Lt0_s_inw_d_rtx:
    mov     w0, #540
    add     w1, w20, #328
    add     w2, w20, #292
    mov     w3, #784
    add     w4, w20, #258
    ldr     w5, =C_VIO
    mov     w6, #1
    bl      ui_flow_bus
.Lt0_s_inw_done:

    // Centered PMIC BUCK Box: x=176, y+328, w=728, h=174, r=28
    mov     w0, #176
    add     w1, w20, #328
    mov     w2, #728
    mov     w3, #174
    mov     w4, #28
    ldr     w9, [sp, #244]
    cbnz    w9, .Lt0_sbk_c_emr
    tst     x23, #0x08000000
    ldr     w5, =C_DIM
    ldr     w10, =C_VIO
    csel    w5, w10, w5, ne
    b       .Lt0_sbk_c_go
.Lt0_sbk_c_emr:
    ldr     w5, =C_EMR
.Lt0_sbk_c_go:
    fmov    s20, w5
    bl      ui_tint_box

    mov     w0, #540
    add     w1, w20, #344
    adr     x2, .Ls_pmic_buck
    fmov    w3, s20
    mov     w4, #5
    mov     w5, #1
    bl      ui_text

    mov     w0, #8
    bl      get_str
    mov     x2, x0
    mov     w0, #540
    add     w1, w20, #378
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     w9, [sp, #244]
    cbnz    w9, .Lt0_sbk_on
    tst     x23, #0x08000000
    adr     x1, .Ls_en_veille
    adr     x10, .Ls_rtx_boost
    csel    x1, x10, x1, ne
    bl      fmt_str_tr
    b       .Lt0_sbk_dr
.Lt0_sbk_on:
    ldr     x9, [x22, #160]
    cmp     x9, #0
    blt     .Lt0_sbk_act
    adr     x1, .Ls_eta_sp
    bl      fmt_str
    tst     x23, #512
    beq     .Lt0_sbk_ent
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_sbk_ent:
    ldr     x1, [x22, #160]
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    ldr     x9, [x22, #152]
    cmp     x9, #0
    blt     .Lt0_sbk_dr
    tst     x23, #512
    adr     x1, .Ls_dot_neg
    adr     x10, .Ls_dot_tneg
    csel    x1, x10, x1, ne
    bl      fmt_str
    ldr     x1, [x22, #152]
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_sbk_dr
.Lt0_sbk_act:
    adr     x1, .Ls_actif_caps
    bl      fmt_str_tr
.Lt0_sbk_dr:
    mov     w0, #540
    add     w1, w20, #414
    mov     x2, sp
    ldr     w9, [sp, #244]
    cmp     w9, #0
    ldr     w3, =C_TXT
    ldr     w10, =C_SUB
    csel    w3, w3, w10, ne
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x9, [x22, #352]
    mov     x10, #-9000
    cmp     x9, x10
    ble     .Lt0_sbk_notmp
    mov     x1, x9
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc_dot
    bl      fmt_str
    ldr     w9, [sp, #244]
    cbz     w9, .Lt0_sbk_vl
    ldr     w10, [sp, #240]
    cbz     w10, .Lt0_sbk_byp
    adr     x1, .Ls_buck_w
    b       .Lt0_sbk_subgo
.Lt0_sbk_vl:
    tst     x23, #0x08000000
    adr     x1, .Ls_veille_w
    adr     x10, .Ls_rtx_boost
    csel    x1, x10, x1, ne
    b       .Lt0_sbk_subgo
.Lt0_sbk_byp:
    adr     x1, .Ls_bypass_w
    b       .Lt0_sbk_subgo
.Lt0_sbk_notmp:
    ldr     w9, [sp, #244]
    cbz     w9, .Lt0_sbk_nt_vl
    ldr     w10, [sp, #240]
    cbz     w10, .Lt0_sbk_nt_byp
    adr     x1, .Ls_reg_buck
    b       .Lt0_sbk_subgo
.Lt0_sbk_nt_vl:
    adr     x1, .Ls_veille_dc
    b       .Lt0_sbk_subgo
.Lt0_sbk_nt_byp:
    adr     x1, .Ls_bypass_vsys
.Lt0_sbk_subgo:
    bl      fmt_str_tr
    mov     w0, #540
    add     w1, w20, #462
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Clean Y-Junction Distribution (y+502 .. y+636):
    // 1) Center stem: (540, y+502) -> (540, y+536)
    mov     w0, #540
    add     w1, w20, #502
    mov     w2, #540
    add     w3, w20, #536
    ldr     w9, [sp, #244]
    cbz     w9, .Lt0_sstem_off
    ldr     w10, [sp, #240]
    cmp     w10, #1
    ldr     w4, =C_EMR
    ldr     w11, =C_AMB
    csel    w4, w4, w11, eq
    mov     w5, #1
    b       .Lt0_sstem_go
.Lt0_sstem_off:
    tst     x23, #0x08000000
    beq     .Lt0_sstem_dim
    ldr     w4, =C_VIO
    mov     w5, #3                      // upward beads into PMIC Boost TX!
    b       .Lt0_sstem_go
.Lt0_sstem_dim:
    ldr     w4, =C_DIM
    mov     w5, #8
.Lt0_sstem_go:
    bl      ui_flow_wire

    // 2) Left L-bus: (540, y+536) -> (296, y+536) -> (296, y+636) into RAIL SYSTÈME
    ldr     x9, [x22, #128]
    mov     w0, #540
    add     w1, w20, #536
    add     w2, w20, #536
    mov     w3, #296
    add     w4, w20, #636
    cmp     x9, #20
    ble     .Lt0_sl_off
    tst     x23, #1
    ldr     w5, =C_AMB
    ldr     w10, =C_COR
    csel    w5, w5, w10, ne
    mov     w6, #1
    b       .Lt0_sl_go
.Lt0_sl_off:
    ldr     w5, =C_DIM
    mov     w6, #8
.Lt0_sl_go:
    bl      ui_flow_bus

    // 3) Right L-bus: (540, y+536) <-> (784, y+536) <-> (784, y+562) + BATT-FET pill + (784, y+608) <-> (784, y+636)
    ldr     w10, [sp, #240]
    cmp     w10, #1
    beq     .Lt0_sr_chg
    cmp     w10, #2
    beq     .Lt0_sr_dis
    mov     w0, #540
    add     w1, w20, #536
    add     w2, w20, #536
    mov     w3, #784
    add     w4, w20, #562
    ldr     w5, =C_AMB
    mov     w6, #8
    bl      ui_flow_bus
    mov     w0, #784
    add     w1, w20, #608
    mov     w2, #784
    add     w3, w20, #636
    ldr     w4, =C_DIM
    mov     w5, #8
    bl      ui_flow_wire
    ldr     w27, =C_AMB
    b       .Lt0_sr_jdot
.Lt0_sr_chg:
    mov     w0, #540
    add     w1, w20, #536
    add     w2, w20, #536
    mov     w3, #784
    add     w4, w20, #562
    ldr     w5, =C_EMR
    mov     w6, #1
    bl      ui_flow_bus
    mov     w0, #784
    add     w1, w20, #608
    mov     w2, #784
    add     w3, w20, #636
    ldr     w4, =C_EMR
    mov     w5, #1
    bl      ui_flow_wire
    ldr     w27, =C_EMR
    b       .Lt0_sr_jdot
.Lt0_sr_dis:
    mov     w0, #784
    add     w1, w20, #608
    mov     w2, #784
    add     w3, w20, #636
    ldr     w4, =C_COR
    mov     w5, #3
    bl      ui_flow_wire
    mov     w0, #784
    add     w1, w20, #562
    add     w2, w20, #536
    mov     w3, #540
    add     w4, w20, #536
    ldr     w5, =C_COR
    mov     w6, #1
    bl      ui_flow_bus
    ldr     w27, =C_COR

.Lt0_sr_jdot:
    mov     w0, #540
    add     w1, w20, #536
    mov     w2, #6
    tst     x23, #1
    beq     .Lt0_sj_cor
    ldr     w10, [sp, #240]
    cmp     w10, #1
    ldr     w3, =C_EMR
    ldr     w11, =C_AMB
    csel    w3, w3, w11, eq
    b       .Lt0_sj_dr
.Lt0_sj_cor:
    ldr     w3, =C_COR
.Lt0_sj_dr:
    bl      ui_circle

    tst     w24, #1
    ldr     w5, =C_CARD_DARK
    ldr     w9, =C_CARD_AMOL
    csel    w5, w9, w5, ne
    mov     w6, w27
    mov     w0, #634
    add     w1, w20, #562
    mov     w2, #300
    mov     w3, #46
    mov     w4, #23
    bl      ui_rrect

    mov     w0, #784
    add     w1, w20, #572
    ldr     w26, [sp, #236]
    cbnz    w26, .Lt0_sfet_cl
    adr     x2, .Ls_fet_iso
    b       .Lt0_sfet_dr
.Lt0_sfet_cl:
    adr     x2, .Ls_fet_ferme
.Lt0_sfet_dr:
    mov     w3, w27
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    add     w9, w20, #636
    str     w9, [sp, #228]              // botY = y + 636
    b       .Lt0_det_bot_row

    // ========================================================================
    // TOPOLOGY B: DUAL-COLUMN CHARGER ROW (PPS Active OR Full-HW with real Pump / AFC IC!)
    // Right box shows REAL detected chip: POMPE CHARGE 2:1 (if HAS_PUMP) OR CHARGE RAPIDE AFC (if HAS_FAST_IC)!
    // ========================================================================
.Lt0_det_dual_chg:
    // Determine rightActive: pumpActive (if HAS_PUMP) OR (plugged && vIn>=7.5V / vInMax>=8.5V if HAS_FAST_IC)
    ldr     w9, [sp, #248]              // pumpActive
    tst     x23, #0x40000               // HAS_PUMP?
    bne     .Lt0_dc_ra_ok
    // No 2:1 pump -> must be HAS_FAST_IC (e.g. Samsung AFC): active when plugged & HV fast charge!
    mov     w9, #0
    tst     x23, #1
    beq     .Lt0_dc_ra_ok
    ldr     x10, [x22, #8]              // vInUv
    ldr     x11, =7500000
    cmp     x10, x11
    bge     .Lt0_dc_ra_1
    ldr     x10, [x22, #32]             // vInMaxUv
    ldr     x11, =8500000
    cmp     x10, x11
    blt     .Lt0_dc_ra_ok
.Lt0_dc_ra_1:
    mov     w9, #1
.Lt0_dc_ra_ok:
    str     w9, [sp, #248]              // reuse [sp+248] as rightActive for dual row!

    // Top buses from Source(s) -> Buck (296, y+328) & Right IC (784, y+328)
    // Adapt cleanly when dualTop=1 (USB-C at x=296, Bobine Qi at x=784) vs single centered source (x=540)!
    ldr     w28, [sp, #244]             // buckActive
    ldr     w26, [sp, #232]             // inCol
    ldr     w10, [sp, #220]             // dualTop?
    cbnz    w10, .Lt0_dc_dualtop_bus

    // Single centered top source (x=540) -> Left (296) & Right (784)
    cbnz    w9, .Lt0_dc_bus_r_on
    // Right inactive (dashed)
    mov     w0, #540
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #784
    add     w4, w20, #328
    ldr     w5, =C_DIM
    mov     w6, #8
    bl      ui_flow_bus
    // Left Buck branch
    mov     w0, #540
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #296
    add     w4, w20, #328
    mov     w5, w26
    mov     w6, w28
    cbnz    w28, .Lt0_dc_bkl_go
    orr     w6, w6, #8
.Lt0_dc_bkl_go:
    bl      ui_flow_bus
    b       .Lt0_dc_boxes

.Lt0_dc_dualtop_bus:
    // Dual top boxes: PORT USB-C (cx=296) left + BOBINE QI (cx=784) right!
    tst     x23, #1                     // plugged?
    beq     .Lt0_dc_dt_unpl
    tst     x23, #2                     // wireless (Qi active)?
    bne     .Lt0_dc_dt_qi

    // --- USB-C active (cx=296): draw Qi standby dashed OR active upward Violet RTX bus! ---
    tst     x23, #0x08000000
    bne     .Lt0_dc_dt_urtx
    mov     w0, #784
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #296
    add     w4, w20, #292
    ldr     w5, =C_DIM
    mov     w6, #8
    bl      ui_flow_bus
    b       .Lt0_dc_dt_uafter_q
.Lt0_dc_dt_urtx:
    mov     w0, #296
    add     w1, w20, #292
    add     w2, w20, #292
    mov     w3, #784
    add     w4, w20, #258
    ldr     w5, =C_VIO
    mov     w6, #1
    bl      ui_flow_bus
.Lt0_dc_dt_uafter_q:
    ldr     w9, [sp, #248]              // rightActive (pump / AFC HV)?
    cbnz    w9, .Lt0_dc_dt_usb_ron
    // Right IC standby dashed drop (784, y+292) -> (784, y+328)
    mov     w0, #784
    add     w1, w20, #292
    mov     w2, #784
    add     w3, w20, #328
    ldr     w4, =C_DIM
    mov     w5, #8
    bl      ui_flow_wire
    // Active straight wire from PORT USB-C (296, y+258) -> PMIC BUCK (296, y+328)!
    mov     w0, #296
    add     w1, w20, #258
    mov     w2, #296
    add     w3, w20, #328
    ldr     w4, [sp, #232]
    ldr     w5, [sp, #244]
    cbnz    w5, .Lt0_dc_dt_ub_go
    mov     w5, #8
.Lt0_dc_dt_ub_go:
    bl      ui_flow_wire
    b       .Lt0_dc_boxes

.Lt0_dc_dt_usb_ron:
    // USB-C (296) feeding BOTH Right Pump/HV (784) and Left Buck (296)
    mov     w0, #296
    add     w1, w20, #258
    mov     w2, #296
    add     w3, w20, #328
    ldr     w9, [sp, #244]
    cbnz    w9, .Lt0_dc_dt_uamb
    ldr     w4, =C_DIM
    mov     w5, #8
    b       .Lt0_dc_dt_uamb2
.Lt0_dc_dt_uamb:
    ldr     w4, =C_AMB
    mov     w5, #1
.Lt0_dc_dt_uamb2:
    bl      ui_flow_wire
    // Active Violet Z-bus from PORT USB-C (296, y+258) -> y+292 -> Right IC (784, y+328)!
    mov     w0, #296
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #784
    add     w4, w20, #328
    ldr     w5, =C_VIO
    mov     w6, #1
    bl      ui_flow_bus
    b       .Lt0_dc_boxes

.Lt0_dc_dt_qi:
    // --- BOBINE QI active (cx=784) -> PMIC BUCK (cx=296); USB-C & Pump standby ---
    mov     w0, #296
    add     w1, w20, #258
    mov     w2, #296
    add     w3, w20, #292
    ldr     w4, =C_DIM
    mov     w5, #8
    bl      ui_flow_wire
    mov     w0, #784
    add     w1, w20, #292
    mov     w2, #784
    add     w3, w20, #328
    ldr     w4, =C_DIM
    mov     w5, #8
    bl      ui_flow_wire
    // Active Violet Z-bus from BOBINE QI (784, y+258) -> y+292 -> PMIC BUCK (296, y+328)!
    mov     w0, #784
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #296
    add     w4, w20, #328
    ldr     w5, =C_VIO
    mov     w6, #1
    bl      ui_flow_bus
    b       .Lt0_dc_boxes

.Lt0_dc_dt_unpl:
    // --- Unplugged in Full-HW (or Reverse Qi TX active!): USB & Pump dashed; if RTX_ACTIVE animate Violet bus UPWARD from Buck (296,y+328) -> Qi TX (784,y+258)! ---
    mov     w0, #296
    add     w1, w20, #258
    mov     w2, #296
    add     w3, w20, #328
    ldr     w4, =C_DIM
    mov     w5, #8
    bl      ui_flow_wire
    mov     w0, #784
    add     w1, w20, #292
    mov     w2, #784
    add     w3, w20, #328
    ldr     w4, =C_DIM
    mov     w5, #8
    bl      ui_flow_wire
    tst     x23, #0x08000000
    bne     .Lt0_dc_dt_unpl_rtx
    mov     w0, #784
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #296
    add     w4, w20, #292
    ldr     w5, =C_DIM
    mov     w6, #8
    bl      ui_flow_bus
    b       .Lt0_dc_boxes
.Lt0_dc_dt_unpl_rtx:
    mov     w0, #296
    add     w1, w20, #328
    add     w2, w20, #292
    mov     w3, #784
    add     w4, w20, #258
    ldr     w5, =C_VIO
    mov     w6, #1
    bl      ui_flow_bus
    b       .Lt0_dc_boxes

.Lt0_dc_bus_r_on:
    // Left Buck branch
    mov     w0, #540
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #296
    add     w4, w20, #328
    cbnz    w28, .Lt0_dc_bkl_amb
    ldr     w5, =C_DIM
    mov     w6, #8
    b       .Lt0_dc_bkl_a2
.Lt0_dc_bkl_amb:
    ldr     w5, =C_AMB
    mov     w6, #1
.Lt0_dc_bkl_a2:
    bl      ui_flow_bus
    // Right IC active (Violet)
    mov     w0, #540
    add     w1, w20, #258
    add     w2, w20, #292
    mov     w3, #784
    add     w4, w20, #328
    ldr     w5, =C_VIO
    mov     w6, #1
    bl      ui_flow_bus

.Lt0_dc_boxes:
    // Left Box: PMIC BUCK (DC-DC) (x=76, y+328, w=440, h=174)
    ldr     w28, [sp, #244]
    ldr     w9, [sp, #248]
    mov     w0, #76
    add     w1, w20, #328
    mov     w2, #440
    mov     w3, #174
    mov     w4, #28
    cbz     w28, .Lt0_dc_bkdim
    tst     x23, #2048                  // directPps -> Buck is Amber (V_SYS only), else Emerald
    ldr     w5, =C_EMR
    ldr     w10, =C_AMB
    csel    w5, w10, w5, ne
    b       .Lt0_dc_bkgo
.Lt0_dc_bkdim:
    tst     x23, #0x08000000
    ldr     w5, =C_DIM
    ldr     w10, =C_VIO
    csel    w5, w10, w5, ne
.Lt0_dc_bkgo:
    fmov    s20, w5
    bl      ui_tint_box

    mov     w0, #296
    add     w1, w20, #344
    adr     x2, .Ls_pmic_buck
    fmov    w3, s20
    mov     w4, #5
    mov     w5, #1
    bl      ui_text

    mov     w0, #8
    bl      get_str
    mov     x2, x0
    mov     w0, #296
    add     w1, w20, #378
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     w28, [sp, #244]
    cbnz    w28, .Lt0_dc_bkv_on
    tst     x23, #0x08000000
    adr     x1, .Ls_en_veille
    adr     x10, .Ls_rtx_boost
    csel    x1, x10, x1, ne
    bl      fmt_str_tr
    b       .Lt0_bk_m_dr
.Lt0_dc_bkv_on:
    // In Direct PPS mode (2:1 Charge Pump active), PMIC Buck ONLY supplies V_SYS -> show Buck-only η & loss!
    tst     x23, #2048
    bne     .Lt0_dc_bkv_pps
    ldr     x9, [x22, #160]
    cmp     x9, #0
    blt     .Lt0_bk_act
    adr     x1, .Ls_eta_sp
    bl      fmt_str
    tst     x23, #512
    beq     .Lt0_bk_ent
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_bk_ent:
    ldr     x1, [x22, #160]
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    ldr     x9, [x22, #152]
    cmp     x9, #0
    blt     .Lt0_bk_m_dr
    tst     x23, #512
    adr     x1, .Ls_dot_neg
    adr     x10, .Ls_dot_tneg
    csel    x1, x10, x1, ne
    bl      fmt_str
    ldr     x1, [x22, #152]
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_bk_m_dr
.Lt0_dc_bkv_pps:
    ldr     x9, [x22, #424]             // tel[53] = effBuckPermille (V_SYS Buck only!)
    cmp     x9, #0
    blt     .Lt0_bk_act
    adr     x1, .Ls_eta_sp
    bl      fmt_str
    mov     w9, #'~'
    strb    w9, [x0], #1
    ldr     x1, [x22, #424]
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    ldr     x9, [x22, #416]             // tel[52] = pLossBuckMw (V_SYS Buck loss only!)
    cmp     x9, #0
    blt     .Lt0_bk_m_dr
    adr     x1, .Ls_dot_tneg
    bl      fmt_str
    ldr     x1, [x22, #416]
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_bk_m_dr
.Lt0_bk_act:
    adr     x1, .Ls_actif_caps
    bl      fmt_str_tr
.Lt0_bk_m_dr:
    mov     w0, #296
    add     w1, w20, #414
    mov     x2, sp
    ldr     w28, [sp, #244]
    cmp     w28, #0
    ldr     w3, =C_TXT
    ldr     w10, =C_SUB
    csel    w3, w3, w10, ne
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x9, [x22, #352]
    mov     x10, #-9000
    cmp     x9, x10
    ble     .Lt0_bk_sub_notmp
    mov     x1, x9
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc_dot
    bl      fmt_str
.Lt0_bk_sub_notmp:
    ldr     w28, [sp, #244]
    cbz     w28, .Lt0_dc_bs_vl
    tst     x23, #2048
    bne     .Lt0_dc_bs_vs
    ldr     w10, [sp, #240]
    cbz     w10, .Lt0_dc_bs_bp
    adr     x1, .Ls_buck_w
    b       .Lt0_dc_bs_dr
.Lt0_dc_bs_vl:
    tst     x23, #0x08000000
    adr     x1, .Ls_veille_w
    adr     x10, .Ls_rtx_boost
    csel    x1, x10, x1, ne
    b       .Lt0_dc_bs_dr
.Lt0_dc_bs_vs:
    adr     x1, .Ls_rail_vsys_s
    b       .Lt0_dc_bs_dr
.Lt0_dc_bs_bp:
    adr     x1, .Ls_bypass_w
.Lt0_dc_bs_dr:
    bl      fmt_str_tr
    mov     w0, #296
    add     w1, w20, #462
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Right Box: POMPE CHARGE 2:1 (if HAS_PUMP) OR CHARGE RAPIDE (AFC/HV) (if !HAS_PUMP && HAS_FAST_IC)
    ldr     w9, [sp, #248]              // rightActive
    mov     w0, #564
    add     w1, w20, #328
    mov     w2, #440
    mov     w3, #174
    mov     w4, #28
    cmp     w9, #0
    ldr     w5, =C_VIO
    ldr     w10, =C_DIM
    csel    w5, w5, w10, ne
    fmov    s20, w5
    bl      ui_tint_box

    // Title
    mov     w0, #784
    add     w1, w20, #344
    tst     x23, #0x40000               // HAS_PUMP?
    adr     x2, .Ls_fast_ic_hdr
    adr     x10, .Ls_pompe_21
    csel    x2, x10, x2, ne
    fmov    w3, s20
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    // Model string: str[9] (pump) if HAS_PUMP else str[20] (fastIc)
    tst     x23, #0x40000
    mov     w0, #20
    mov     w10, #9
    csel    w0, w10, w0, ne
    bl      get_str
    mov     x2, x0
    mov     w0, #784
    add     w1, w20, #378
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Status: "η ~97.0% • ~-0.56 W" when 2:1 Pump active, else ACTIF (2:1) / ACTIF (HV) / EN VEILLE
    ldr     w9, [sp, #248]
    cbz     w9, .Lt0_dc_rv_off
    tst     x23, #0x40000
    beq     .Lt0_dc_rv_hv
    ldr     x10, [x22, #440]            // tel[55] = effPumpPermille
    cmp     x10, #0
    blt     .Lt0_dc_rv_p21
    mov     x0, sp
    adr     x1, .Ls_eta_sp
    bl      fmt_str
    mov     w9, #'~'
    strb    w9, [x0], #1
    ldr     x1, [x22, #440]
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    ldr     x9, [x22, #432]             // tel[54] = pLossPumpMw
    cmp     x9, #0
    blt     .Lt0_dc_rv_pmp_dr
    adr     x1, .Ls_dot_tneg
    bl      fmt_str
    ldr     x1, [x22, #432]
    mov     w2, #0
    bl      fmt_watts
.Lt0_dc_rv_pmp_dr:
    mov     x2, sp
    ldr     w3, =C_TXT
    b       .Lt0_dc_rv_dr
.Lt0_dc_rv_p21:
    adr     x0, .Ls_actif_21
    bl      tr_str
    mov     x2, x0
    ldr     w3, =C_VIO
    b       .Lt0_dc_rv_dr
.Lt0_dc_rv_hv:
    adr     x0, .Ls_actif_hv
    bl      tr_str
    mov     x2, x0
    ldr     w3, =C_VIO
    b       .Lt0_dc_rv_dr
.Lt0_dc_rv_off:
    adr     x0, .Ls_en_veille
    bl      tr_str
    mov     x2, x0
    ldr     w3, =C_SUB
.Lt0_dc_rv_dr:
    mov     w0, #784
    add     w1, w20, #414
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    // Bottom subtitle
    mov     x0, sp
    tst     x23, #0x40000
    beq     .Lt0_dc_rf_sub
    ldr     x9, [x22, #360]             // tempPumpC
    mov     x10, #-9000
    cmp     x9, x10
    ble     .Lt0_pmp_notmp
    mov     x1, x9
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc_dot
    bl      fmt_str
    adr     x1, .Ls_cond_short
    bl      fmt_str_tr
    b       .Lt0_pmp_sub_dr
.Lt0_pmp_notmp:
    adr     x1, .Ls_cond_21
    bl      fmt_str_tr
    b       .Lt0_pmp_sub_dr
.Lt0_dc_rf_sub:
    ldr     x9, [x22, #352]             // tempPmicC
    mov     x10, #-9000
    cmp     x9, x10
    ble     .Lt0_dc_rf_nt
    mov     x1, x9
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc_dot
    bl      fmt_str
.Lt0_dc_rf_nt:
    adr     x1, .Ls_neg_hv
    bl      fmt_str_tr
.Lt0_pmp_sub_dr:
    mov     w0, #784
    add     w1, w20, #462
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Split junction wiring at y+556 (100% coherent whether Pump/AFC is active OR standby!)
    // Upper-Left: Buck (296, y+502) -> L (296, y+556)
    ldr     w28, [sp, #244]
    ldr     w10, [sp, #240]
    mov     w0, #296
    add     w1, w20, #502
    mov     w2, #296
    add     w3, w20, #556
    cbz     w28, .Lt0_dc_ul_off
    tst     x23, #2048
    bne     .Lt0_dc_ul_amb
    cmp     w10, #1
    bne     .Lt0_dc_ul_amb
    ldr     w4, =C_EMR
    b       .Lt0_dc_ul_on
.Lt0_dc_ul_amb:
    ldr     w4, =C_AMB
.Lt0_dc_ul_on:
    mov     w5, #1
    b       .Lt0_dc_ul_go
.Lt0_dc_ul_off:
    tst     x23, #0x08000000
    beq     .Lt0_dc_ul_dim
    ldr     w4, =C_VIO
    mov     w5, #3                      // active upward flow from Battery/V_SYS into PMIC Boost TX!
    b       .Lt0_dc_ul_go
.Lt0_dc_ul_dim:
    ldr     w4, =C_DIM
    mov     w5, #8
.Lt0_dc_ul_go:
    bl      ui_flow_wire

    // Lower-Left: L (296, y+556) -> Rail V_SYS (296, y+612)
    ldr     x9, [x22, #128]
    mov     w0, #296
    add     w1, w20, #556
    mov     w2, #296
    add     w3, w20, #612
    cmp     x9, #20
    ble     .Lt0_dc_ll_off
    tst     x23, #1
    ldr     w4, =C_AMB
    ldr     w10, =C_COR
    csel    w4, w4, w10, ne
    mov     w5, #1
    b       .Lt0_dc_ll_go
.Lt0_dc_ll_off:
    ldr     w4, =C_DIM
    mov     w5, #8
.Lt0_dc_ll_go:
    bl      ui_flow_wire

    // Upper-Right: Pump/AFC (784, y+502) -> R (784, y+556)
    // Only Violet active if direct 2:1 pump is feeding Battery directly (or AFC HV active)!
    ldr     w9, [sp, #248]
    mov     w0, #784
    add     w1, w20, #502
    mov     w2, #784
    add     w3, w20, #556
    cbz     w9, .Lt0_dc_ur_off
    ldr     w4, =C_VIO
    mov     w5, #1
    b       .Lt0_dc_ur_go
.Lt0_dc_ur_off:
    ldr     w4, =C_DIM
    mov     w5, #8
.Lt0_dc_ur_go:
    bl      ui_flow_wire

    // Lower-Right: R (784, y+556) <-> Fuel Gauge / Batterie (784, y+612)
    ldr     w9, [sp, #248]
    ldr     w10, [sp, #240]
    mov     w0, #784
    add     w1, w20, #556
    mov     w2, #784
    add     w3, w20, #612
    cmp     w10, #2
    beq     .Lt0_dc_lr_dis
    cbnz    w9, .Lt0_dc_lr_vio
    cmp     w10, #1
    beq     .Lt0_dc_lr_chg
    ldr     w4, =C_DIM
    mov     w5, #8
    b       .Lt0_dc_lr_go
.Lt0_dc_lr_vio:
    ldr     w4, =C_VIO
    mov     w5, #1
    b       .Lt0_dc_lr_go
.Lt0_dc_lr_chg:
    ldr     w4, =C_EMR
    mov     w5, #1
    b       .Lt0_dc_lr_go
.Lt0_dc_lr_dis:
    ldr     w4, =C_COR
    mov     w5, #3
.Lt0_dc_lr_go:
    bl      ui_flow_wire

    // Horizontal BATT-FET Bus (296->378 & 702->784)
    ldr     w26, [sp, #236]
    ldr     w10, [sp, #240]
    cbz     w26, .Lt0_dc_fi
    cmp     w10, #2
    beq     .Lt0_dc_fd
    ldr     w27, =C_EMR
    mov     w28, #1
    b       .Lt0_dc_fw
.Lt0_dc_fd:
    ldr     w27, =C_COR
    mov     w28, #3
    b       .Lt0_dc_fw
.Lt0_dc_fi:
    ldr     w27, =C_AMB
    mov     w28, #8
.Lt0_dc_fw:
    mov     w0, #296
    add     w1, w20, #556
    mov     w2, #378
    add     w3, w20, #556
    mov     w4, w27
    mov     w5, w28
    bl      ui_flow_wire
    mov     w0, #702
    add     w1, w20, #556
    mov     w2, #784
    add     w3, w20, #556
    mov     w4, w27
    mov     w5, w28
    bl      ui_flow_wire

    // Crisp junction dots at L=(296,y+556) & R=(784,y+556)
    mov     w0, #296
    add     w1, w20, #556
    mov     w2, #6
    tst     x23, #1
    beq     .Lt0_dc_jl_c
    ldr     w10, [sp, #240]
    cmp     w10, #1
    ldr     w3, =C_EMR
    ldr     w11, =C_AMB
    csel    w3, w3, w11, eq
    b       .Lt0_dc_jl_d
.Lt0_dc_jl_c:
    ldr     w3, =C_COR
.Lt0_dc_jl_d:
    bl      ui_circle

    ldr     w9, [sp, #248]
    ldr     w10, [sp, #240]
    cbnz    w9, .Lt0_dc_jr_go
    cbz     w10, .Lt0_dc_fpill
.Lt0_dc_jr_go:
    cmp     w10, #2
    beq     .Lt0_dc_jr_c
    cbnz    w9, .Lt0_dc_jr_v
    ldr     w3, =C_EMR
    b       .Lt0_dc_jr_d
.Lt0_dc_jr_v:
    ldr     w3, =C_VIO
    b       .Lt0_dc_jr_d
.Lt0_dc_jr_c:
    ldr     w3, =C_COR
.Lt0_dc_jr_d:
    mov     w0, #784
    add     w1, w20, #556
    mov     w2, #6
    bl      ui_circle

.Lt0_dc_fpill:
    tst     w24, #1
    ldr     w5, =C_CARD_DARK
    ldr     w9, =C_CARD_AMOL
    csel    w5, w9, w5, ne
    mov     w6, w27
    mov     w0, #378
    add     w1, w20, #528
    mov     w2, #324
    mov     w3, #56
    mov     w4, #28
    bl      ui_rrect

    mov     w0, #540
    add     w1, w20, #541
    cbnz    w26, .Lt0_fet_lbl_cl
    adr     x2, .Ls_fet_iso
    b       .Lt0_fet_lbl_dr
.Lt0_fet_lbl_cl:
    adr     x2, .Ls_fet_ferme
.Lt0_fet_lbl_dr:
    mov     w3, w27
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    add     w9, w20, #612
    str     w9, [sp, #228]              // botY = y + 612

    // ========================================================================
    // SHARED BOTTOM ROW (at botY = [sp+228]): PMIC PRINCIPAL (V_SYS) & FUEL GAUGE
    // (SoC CPU/GPU sits AFTER Buck CPU, never before!)
    // ========================================================================
.Lt0_det_bot_row:
    ldr     w28, [sp, #228]             // botY
    mov     w0, #76
    mov     w1, w28
    mov     w2, #440
    mov     w3, #178
    mov     w4, #28
    ldr     w5, =C_AMB
    bl      ui_tint_box

    mov     w0, #17                     // pmicSys (e.g. "SC2730 PMIC")
    bl      get_str
    ldrb    w10, [x0]
    cbnz    w10, .Lt0_vs_pmic_t
    adr     x2, .Ls_rail_vsys
    b       .Lt0_vs_t_dr
.Lt0_vs_pmic_t:
    adr     x2, .Ls_pmic_vsys_hdr
.Lt0_vs_t_dr:
    mov     w0, #296
    add     w1, w28, #16
    ldr     w3, =C_AMB
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    // Line 2: Real PMIC chip name + PMIC temp ("SC2730 PMIC • 31.1°C") — NOT SoC!
    mov     w0, #17
    bl      get_str
    ldrb    w10, [x0]
    cbnz    w10, .Lt0_vs_sub_pm
    adr     x1, .Ls_dist_vsys
    mov     x0, sp
    bl      fmt_str_tr
    b       .Lt0_vs_sub_tmp
.Lt0_vs_sub_pm:
    mov     x1, x0
    mov     x0, sp
    bl      fmt_str
.Lt0_vs_sub_tmp:
    ldr     x9, [x22, #352]             // tempPmicC*10
    mov     x10, #-9000
    cmp     x9, x10
    ble     .Lt0_soc_dr
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x22, #352]
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc
    bl      fmt_str
.Lt0_soc_dr:
    mov     w0, #296
    add     w1, w28, #50
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    tst     x23, #32
    beq     .Lt0_d_ps_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_d_ps_nt:
    ldr     x1, [x22, #128]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #296
    add     w1, w28, #86
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text

    // V_SYS voltage + current with honest ~ on BOTH when estimated!
    mov     x0, sp
    tst     x23, #1024
    bne     .Lt0_d_vs_m
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_d_vs_m:
    ldr     x1, [x22, #216]
    mov     x9, #10000
    sdiv    x1, x1, x9
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    tst     x23, #32                    // pSysEstimated -> iSys is estimated too!
    beq     .Lt0_d_is_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_d_is_nt:
    ldr     x9, [x22, #128]
    ldr     x10, =1000000
    mul     x9, x9, x10
    ldr     x11, [x22, #216]
    cmp     x11, x10
    csel    x11, x10, x11, lt
    udiv    x1, x9, x11
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_ma
    bl      fmt_str
    bl      fmt_main_pmic_eta
    mov     w0, #296
    add     w1, w28, #140
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Bottom Right: FUEL GAUGE • BATTERIE (x=564, botY, w=440, h=178)
    ldr     w9, [sp, #248]
    ldr     w10, [sp, #240]
    cbz     w10, .Lt0_fg_iso_c
    cmp     w10, #2
    beq     .Lt0_fg_dis_c
    tst     x23, #2048
    bne     .Lt0_fg_vio_c
    ldr     w27, =C_EMR
    b       .Lt0_fg_col
.Lt0_fg_vio_c:
    ldr     w27, =C_VIO
    b       .Lt0_fg_col
.Lt0_fg_dis_c:
    ldr     w27, =C_COR
    b       .Lt0_fg_col
.Lt0_fg_iso_c:
    ldr     w27, =C_CYAN
.Lt0_fg_col:
    mov     w0, #564
    mov     w1, w28
    mov     w2, #440
    mov     w3, #178
    mov     w4, #28
    mov     w5, w27
    bl      ui_tint_box

    mov     w0, #784
    add     w1, w28, #16
    adr     x2, .Ls_fg_bat
    mov     w3, w27
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    mov     w0, #10
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    bl      fmt_str
    ldr     x9, [x22, #112]
    cmp     x9, #0
    ble     .Lt0_fg_sub
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x22, #112]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_mohm
    bl      fmt_str
.Lt0_fg_sub:
    mov     w0, #784
    add     w1, w28, #50
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     w10, [sp, #240]
    cbnz    w10, .Lt0_fg_pw
    adr     x1, .Ls_isolee_pfx
    bl      fmt_str_tr
    ldr     x1, [x22, #176]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_cp
    bl      fmt_str
    b       .Lt0_fg_dr
.Lt0_fg_pw:
    ldr     x1, [x22, #96]
    mov     w2, #1
    bl      fmt_watts
.Lt0_fg_dr:
    mov     w0, #784
    add     w1, w28, #86
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x22, #72]
    mov     x9, #10000
    sdiv    x1, x1, x9
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    ldr     x1, [x22, #80]
    mov     w2, #1
    bl      fmt_curr
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x22, #176]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_dot
    bl      fmt_str
    bl      fmt_bat_temp
    mov     w0, #784
    add     w1, w28, #140
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // ---- DOWNSTREAM CONVERTERS ROW (BUCK CPU DVFS [η] + BOOST ÉCRAN/LED) -> SoC CPU/GPU ----
    // Fed directly from PMIC PRINCIPAL (V_SYS) bottom (296, botY+178)
    tst     x23, #0x600000              // HAS_CPU_BUCK (bit21) || HAS_DISP_BOOST (bit22)?
    beq     .Lt0_det_soc_direct

    add     w27, w28, #224              // convY = botY + 178 + 46
    mov     w0, #296
    add     w1, w28, #178
    mov     w2, #296
    add     w3, w28, #200
    ldr     w4, =C_AMB
    mov     w5, #1
    bl      ui_flow_wire

    tst     x23, #0x200000              // HAS_CPU_BUCK?
    beq     .Lt0_conv_disp_only
    tst     x23, #0x400000              // ALSO HAS_DISP_BOOST?
    beq     .Lt0_conv_cpu_only

    // BOTH CPU Buck (Left x=76, w=440) AND Display Boost (Right x=564, w=440)!
    mov     w0, #296
    add     w1, w28, #200
    mov     w2, #296
    mov     w3, w27
    ldr     w4, =C_AMB
    mov     w5, #1
    bl      ui_flow_wire

    ldr     x9, [x22, #256]             // screenMw
    mov     w0, #296
    add     w1, w28, #200
    add     w2, w28, #200
    mov     w3, #784
    mov     w4, w27
    cmp     x9, #10
    ble     .Lt0_cb_d_off
    ldr     w5, =C_CYAN
    mov     w6, #1
    b       .Lt0_cb_d_go
.Lt0_cb_d_off:
    ldr     w5, =C_DIM
    mov     w6, #8
.Lt0_cb_d_go:
    bl      ui_flow_bus

    mov     w0, #296
    add     w1, w28, #200
    mov     w2, #5
    ldr     w3, =C_AMB
    bl      ui_circle

    // Left Box: BUCK CPU (DVFS) with modeled efficiency η ~90%!
    mov     w0, #76
    mov     w1, w27
    mov     w2, #440
    mov     w3, #142
    mov     w4, #26
    ldr     w5, =C_AMB
    bl      ui_tint_box
    mov     w0, #296
    add     w1, w27, #14
    adr     x2, .Ls_buck_cpu_hdr
    ldr     w3, =C_AMB
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr
    mov     w0, #18
    bl      get_str
    mov     x2, x0
    mov     w0, #296
    add     w1, w27, #48
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text
    // "~867 mW • η ~90%"
    mov     x0, sp
    mov     w9, #'~'
    strb    w9, [x0], #1
    ldr     x1, [x22, #264]             // cpuMw
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_mw_eta_t
    bl      fmt_str
    ldr     x1, [x22, #408]             // tel[51] = cpuBuckEffPct
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #296
    add     w1, w27, #88
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    // Right Box: BOOST ÉCRAN / LED with real hardware backlight brightness!
    ldr     x9, [x22, #256]
    cmp     x9, #10
    ldr     w5, =C_CYAN
    ldr     w10, =C_DIM
    csel    w5, w5, w10, gt
    fmov    s20, w5
    mov     w0, #564
    mov     w1, w27
    mov     w2, #440
    mov     w3, #142
    mov     w4, #26
    bl      ui_tint_box
    mov     w0, #784
    add     w1, w27, #14
    adr     x2, .Ls_boost_disp_hdr
    fmov    w3, s20
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr
    mov     w0, #19
    bl      get_str
    mov     x2, x0
    mov     w0, #784
    add     w1, w27, #48
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text
    mov     x0, sp
    ldr     x9, [x22, #256]
    cmp     x9, #10
    ble     .Lt0_cb_disp_slp
    mov     w10, #'~'
    strb    w10, [x0], #1
    mov     x1, x9
    mov     w2, #0
    bl      fmt_int
    tst     x23, #0x1000000             // brightnessMeasured (bit 24)?
    adr     x1, .Ls_mw_lum_t
    adr     x10, .Ls_mw_lum
    csel    x1, x10, x1, ne
    bl      fmt_str_tr
    ldr     x1, [x22, #328]
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    ldr     w3, =C_TXT
    b       .Lt0_cb_disp_dr
.Lt0_cb_disp_slp:
    adr     x1, .Ls_en_veille
    bl      fmt_str_tr
    ldr     w3, =C_SUB
.Lt0_cb_disp_dr:
    mov     w0, #784
    add     w1, w27, #88
    mov     x2, sp
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    add     w28, w28, #188
    // Feed SoC CPU/GPU directly from BUCK CPU (DVFS) bottom (296, convY+142)!
    mov     w0, #296
    add     w1, w27, #142
    add     w2, w27, #184
    bl      draw_soc_stage
    add     w28, w28, #184
    b       .Lt0_det_rt_line

.Lt0_conv_cpu_only:
    mov     w0, #296
    add     w1, w28, #200
    mov     w2, #296
    mov     w3, w27
    ldr     w4, =C_AMB
    mov     w5, #1
    bl      ui_flow_wire
    mov     w0, #76
    mov     w1, w27
    mov     w2, #440
    mov     w3, #142
    mov     w4, #26
    ldr     w5, =C_AMB
    bl      ui_tint_box
    mov     w0, #296
    add     w1, w27, #14
    adr     x2, .Ls_buck_cpu_hdr
    ldr     w3, =C_AMB
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr
    mov     w0, #18
    bl      get_str
    mov     x2, x0
    mov     w0, #296
    add     w1, w27, #48
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text
    mov     x0, sp
    mov     w9, #'~'
    strb    w9, [x0], #1
    ldr     x1, [x22, #264]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_mw_eta_t
    bl      fmt_str
    ldr     x1, [x22, #408]
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #296
    add     w1, w27, #88
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #1
    bl      ui_text
    add     w28, w28, #188
    mov     w0, #296
    add     w1, w27, #142
    add     w2, w27, #184
    bl      draw_soc_stage
    add     w28, w28, #184
    b       .Lt0_det_rt_line

.Lt0_conv_disp_only:
    mov     w0, #296
    add     w1, w28, #200
    mov     w2, #296
    mov     w3, w27
    ldr     w4, =C_CYAN
    mov     w5, #1
    bl      ui_flow_wire
    mov     w0, #76
    mov     w1, w27
    mov     w2, #440
    mov     w3, #142
    mov     w4, #26
    ldr     w5, =C_CYAN
    bl      ui_tint_box
    mov     w0, #296
    add     w1, w27, #14
    adr     x2, .Ls_boost_disp_hdr
    ldr     w3, =C_CYAN
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr
    mov     w0, #19
    bl      get_str
    mov     x2, x0
    mov     w0, #296
    add     w1, w27, #48
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text
    mov     x0, sp
    mov     w9, #'~'
    strb    w9, [x0], #1
    ldr     x1, [x22, #256]
    mov     w2, #0
    bl      fmt_int
    tst     x23, #0x1000000
    adr     x1, .Ls_mw_lum_t
    adr     x10, .Ls_mw_lum
    csel    x1, x10, x1, ne
    bl      fmt_str_tr
    ldr     x1, [x22, #328]
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #296
    add     w1, w27, #88
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #1
    bl      ui_text
    add     w28, w28, #188
    mov     w0, #296
    add     w1, w27, #142
    add     w2, w27, #184
    bl      draw_soc_stage
    add     w28, w28, #184
    b       .Lt0_det_rt_line

.Lt0_det_soc_direct:
    // No separate CPU Buck detected -> SoC CPU/GPU fed directly from PMIC V_SYS (296, botY+178)!
    mov     w0, #296
    add     w1, w28, #178
    add     w2, w28, #220
    bl      draw_soc_stage
    add     w28, w28, #184

.Lt0_det_rt_line:
    // Routing Summary Footnote (w28 + 198)
    mov     w0, #540
    add     w1, w28, #198
    tst     x23, #1
    beq     .Lt0_rt_bat_m
    tst     x23, #0x08000000
    bne     .Lt0_rt_usb_rtx
    tst     x23, #2048
    bne     .Lt0_rt_pps
    ldr     w10, [sp, #240]
    cbz     w10, .Lt0_rt_byp
    cmp     w10, #2
    beq     .Lt0_rt_def
    tst     x23, #2
    adr     x2, .Ls_rt_buck
    adr     x11, .Ls_rt_qi_buck
    csel    x2, x11, x2, ne
    b       .Lt0_rt_dr
.Lt0_rt_usb_rtx:
    adr     x2, .Ls_rt_usb_rtx
    b       .Lt0_rt_dr
.Lt0_rt_def:
    adr     x2, .Ls_rt_deficit
    b       .Lt0_rt_dr
.Lt0_rt_byp:
    tst     x23, #2
    adr     x2, .Ls_rt_bypass
    adr     x11, .Ls_rt_qi_byp
    csel    x2, x11, x2, ne
    b       .Lt0_rt_dr
.Lt0_rt_pps:
    adr     x2, .Ls_rt_pps
    b       .Lt0_rt_dr
.Lt0_rt_bat_m:
    tst     x23, #0x08000000
    adr     x2, .Ls_rt_bat
    adr     x11, .Ls_rt_rtx
    csel    x2, x11, x2, ne
.Lt0_rt_dr:
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text_tr

    add     w26, w28, #246              // banner anchor
    b       .Lt0_throttle_chk

    // ========================================================================
    // TOPOLOGY C: UNPLUGGED ACTIVE 2-TIER (+ DOWNSTREAM CONVERTERS IF PRESENT!)
    // ========================================================================
.Lt0_det_unpl:
    // Row 1 (Top centered): FUEL GAUGE • BATTERIE (x=176, y+106, w=728, h=162, Coral)
    mov     w0, #176
    add     w1, w20, #106
    mov     w2, #728
    mov     w3, #162
    mov     w4, #28
    ldr     w5, =C_COR
    bl      ui_tint_box

    mov     w0, #540
    add     w1, w20, #120
    adr     x2, .Ls_fg_bat
    ldr     w3, =C_COR
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    mov     w0, #10
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    bl      fmt_str
    ldr     x9, [x22, #112]
    cmp     x9, #0
    ble     .Lt0_du_fgsub
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x22, #112]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_mohm
    bl      fmt_str
.Lt0_du_fgsub:
    mov     w0, #540
    add     w1, w20, #152
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x22, #96]
    mov     w2, #1
    bl      fmt_watts
    mov     w0, #540
    add     w1, w20, #186
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x22, #72]
    mov     x9, #10000
    sdiv    x1, x1, x9
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    ldr     x1, [x22, #80]
    mov     w2, #1
    bl      fmt_curr
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x22, #176]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_dot
    bl      fmt_str
    bl      fmt_bat_temp
    mov     w0, #540
    add     w1, w20, #232
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Active Coral vertical path through BATT-FET • FERMÉ pill (y+268 .. y+378)
    mov     w0, #540
    add     w1, w20, #268
    mov     w2, #540
    add     w3, w20, #298
    ldr     w4, =C_COR
    mov     w5, #1
    bl      ui_flow_wire

    mov     w0, #540
    add     w1, w20, #348
    mov     w2, #540
    add     w3, w20, #378
    ldr     w4, =C_COR
    mov     w5, #1
    bl      ui_flow_wire

    tst     w24, #1
    ldr     w5, =C_CARD_DARK
    ldr     w9, =C_CARD_AMOL
    csel    w5, w9, w5, ne
    ldr     w6, =C_COR
    mov     w0, #378
    add     w1, w20, #298
    mov     w2, #324
    mov     w3, #50
    mov     w4, #25
    bl      ui_rrect

    mov     w0, #540
    add     w1, w20, #310
    adr     x2, .Ls_fet_ferme
    ldr     w3, =C_COR
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    // Row 2 (Bottom centered): PMIC PRINCIPAL (V_SYS) (x=176, y+378, w=728, h=168, Amber)
    mov     w0, #176
    add     w1, w20, #378
    mov     w2, #728
    mov     w3, #168
    mov     w4, #28
    ldr     w5, =C_AMB
    bl      ui_tint_box

    mov     w0, #17
    bl      get_str
    ldrb    w10, [x0]
    cbnz    w10, .Lt0_du_vst_pm
    adr     x2, .Ls_rail_vsys
    b       .Lt0_du_vst_dr
.Lt0_du_vst_pm:
    adr     x2, .Ls_pmic_vsys_hdr
.Lt0_du_vst_dr:
    mov     w0, #540
    add     w1, w20, #392
    ldr     w3, =C_AMB
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    mov     w0, #17
    bl      get_str
    ldrb    w10, [x0]
    cbnz    w10, .Lt0_du_sub_pm
    adr     x1, .Ls_dist_vsys
    mov     x0, sp
    bl      fmt_str_tr
    b       .Lt0_du_sub_tmp
.Lt0_du_sub_pm:
    mov     x1, x0
    mov     x0, sp
    bl      fmt_str
.Lt0_du_sub_tmp:
    ldr     x9, [x22, #352]
    mov     x10, #-9000
    cmp     x9, x10
    ble     .Lt0_du_soc_dr
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x22, #352]
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc
    bl      fmt_str
.Lt0_du_soc_dr:
    mov     w0, #540
    add     w1, w20, #424
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x22, #128]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #540
    add     w1, w20, #460
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x22, #216]
    mov     x9, #10000
    sdiv    x1, x1, x9
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    ldr     x9, [x22, #128]
    ldr     x10, =1000000
    mul     x9, x9, x10
    ldr     x11, [x22, #216]
    cmp     x11, x10
    csel    x11, x10, x11, lt
    udiv    x1, x9, x11
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_ma
    bl      fmt_str
    bl      fmt_main_pmic_eta
    mov     w0, #540
    add     w1, w20, #508
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    // Downstream Converters below centered PMIC V_SYS -> SoC CPU/GPU in unplugged mode!
    add     w28, w20, #560              // default footnote Y
    tst     x23, #0x600000
    beq     .Lt0_du_soc_direct

    add     w27, w20, #592              // convY = y + 546 + 46
    mov     w0, #540
    add     w1, w20, #546
    mov     w2, #540
    add     w3, w20, #568
    ldr     w4, =C_AMB
    mov     w5, #1
    bl      ui_flow_wire

    tst     x23, #0x200000
    beq     .Lt0_du_c_disp_s
    tst     x23, #0x400000
    beq     .Lt0_du_c_cpu_s

    // Both CPU Buck (Left) & Display Boost (Right) fed symmetrically from center (540, y+568)!
    mov     w0, #540
    add     w1, w20, #568
    add     w2, w20, #568
    mov     w3, #296
    mov     w4, w27
    ldr     w5, =C_AMB
    mov     w6, #1
    bl      ui_flow_bus

    ldr     x9, [x22, #256]
    mov     w0, #540
    add     w1, w20, #568
    add     w2, w20, #568
    mov     w3, #784
    mov     w4, w27
    cmp     x9, #10
    ldr     w5, =C_CYAN
    ldr     w10, =C_DIM
    csel    w5, w5, w10, gt
    cset    w6, gt
    cbnz    w6, .Lt0_du_cb_g
    mov     w6, #8
.Lt0_du_cb_g:
    bl      ui_flow_bus

    mov     w0, #540
    add     w1, w20, #568
    mov     w2, #5
    ldr     w3, =C_AMB
    bl      ui_circle

    // Left CPU Buck box with η ~90%
    mov     w0, #76
    mov     w1, w27
    mov     w2, #440
    mov     w3, #142
    mov     w4, #26
    ldr     w5, =C_AMB
    bl      ui_tint_box
    mov     w0, #296
    add     w1, w27, #14
    adr     x2, .Ls_buck_cpu_hdr
    ldr     w3, =C_AMB
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr
    mov     w0, #18
    bl      get_str
    mov     x2, x0
    mov     w0, #296
    add     w1, w27, #48
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text
    mov     x0, sp
    mov     w9, #'~'
    strb    w9, [x0], #1
    ldr     x1, [x22, #264]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_mw_eta_t
    bl      fmt_str
    ldr     x1, [x22, #408]
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #296
    add     w1, w27, #88
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    // Right Display Boost box
    ldr     x9, [x22, #256]
    cmp     x9, #10
    ldr     w5, =C_CYAN
    ldr     w10, =C_DIM
    csel    w5, w5, w10, gt
    fmov    s20, w5
    mov     w0, #564
    mov     w1, w27
    mov     w2, #440
    mov     w3, #142
    mov     w4, #26
    bl      ui_tint_box
    mov     w0, #784
    add     w1, w27, #14
    adr     x2, .Ls_boost_disp_hdr
    fmov    w3, s20
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr
    mov     w0, #19
    bl      get_str
    mov     x2, x0
    mov     w0, #784
    add     w1, w27, #48
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text
    mov     x0, sp
    mov     w9, #'~'
    strb    w9, [x0], #1
    ldr     x1, [x22, #256]
    mov     w2, #0
    bl      fmt_int
    tst     x23, #0x1000000
    adr     x1, .Ls_mw_lum_t
    adr     x10, .Ls_mw_lum
    csel    x1, x10, x1, ne
    bl      fmt_str_tr
    ldr     x1, [x22, #328]
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #784
    add     w1, w27, #88
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #1
    bl      ui_text
    add     w28, w28, #188
    mov     w0, #296
    add     w1, w27, #142
    add     w2, w27, #184
    bl      draw_soc_stage
    add     w28, w28, #184
    b       .Lt0_du_rt

.Lt0_du_c_cpu_s:
    mov     w0, #540
    add     w1, w20, #568
    mov     w2, #540
    mov     w3, w27
    ldr     w4, =C_AMB
    mov     w5, #1
    bl      ui_flow_wire
    mov     w0, #176
    mov     w1, w27
    mov     w2, #728
    mov     w3, #142
    mov     w4, #26
    ldr     w5, =C_AMB
    bl      ui_tint_box
    mov     w0, #540
    add     w1, w27, #14
    adr     x2, .Ls_buck_cpu_hdr
    ldr     w3, =C_AMB
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr
    mov     w0, #18
    bl      get_str
    mov     x2, x0
    mov     w0, #540
    add     w1, w27, #48
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text
    mov     x0, sp
    mov     w9, #'~'
    strb    w9, [x0], #1
    ldr     x1, [x22, #264]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_mw_eta_t
    bl      fmt_str
    ldr     x1, [x22, #408]
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #540
    add     w1, w27, #88
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #1
    bl      ui_text
    add     w28, w28, #188
    mov     w0, #540
    add     w1, w27, #142
    add     w2, w27, #184
    bl      draw_soc_stage
    add     w28, w28, #184
    b       .Lt0_du_rt

.Lt0_du_c_disp_s:
    mov     w0, #540
    add     w1, w20, #568
    mov     w2, #540
    mov     w3, w27
    ldr     w4, =C_CYAN
    mov     w5, #1
    bl      ui_flow_wire
    mov     w0, #176
    mov     w1, w27
    mov     w2, #728
    mov     w3, #142
    mov     w4, #26
    ldr     w5, =C_CYAN
    bl      ui_tint_box
    mov     w0, #540
    add     w1, w27, #14
    adr     x2, .Ls_boost_disp_hdr
    ldr     w3, =C_CYAN
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr
    mov     w0, #19
    bl      get_str
    mov     x2, x0
    mov     w0, #540
    add     w1, w27, #48
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text
    mov     x0, sp
    mov     w9, #'~'
    strb    w9, [x0], #1
    ldr     x1, [x22, #256]
    mov     w2, #0
    bl      fmt_int
    tst     x23, #0x1000000
    adr     x1, .Ls_mw_lum_t
    adr     x10, .Ls_mw_lum
    csel    x1, x10, x1, ne
    bl      fmt_str_tr
    ldr     x1, [x22, #328]
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #540
    add     w1, w27, #88
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #1
    bl      ui_text
    add     w28, w28, #188
    mov     w0, #540
    add     w1, w27, #142
    add     w2, w27, #184
    bl      draw_soc_stage
    add     w28, w28, #184
    b       .Lt0_du_rt

.Lt0_du_soc_direct:
    mov     w0, #540
    add     w1, w20, #546
    add     w2, w20, #588
    bl      draw_soc_stage
    add     w28, w28, #184

.Lt0_du_rt:
    mov     w0, #540
    mov     w1, w28
    adr     x2, .Ls_rt_bat
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text_tr

    add     w26, w28, #38

    // ---- THROTTLE WARNING BANNER (inside Card 1 bottom) ----
.Lt0_throttle_chk:
    tst     x23, #256
    beq     .Lt0_after_c1

    mov     w0, #72
    mov     w1, w26
    mov     w2, #936
    mov     w3, #146
    mov     w4, #26
    ldr     w5, =0x1E0B9EF5
    ldr     w6, =0x990B9EF5
    bl      ui_rrect

    // Crisp AA warning triangle icon
    mov     w0, #122
    add     w1, w26, #73
    mov     w2, #22
    ldr     w3, =C_AMB
    bl      ui_icon_warn

    // "CHARGE BRIDÉE PAR LE CHARGEUR (-41%)"
    mov     x0, sp
    adr     x1, .Ls_thr_hdr
    bl      fmt_str_tr
    ldr     x1, [x22, #192]             // throttlePercent
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_cp
    bl      fmt_str
    mov     w0, #168
    add     w1, w26, #22
    mov     x2, sp
    ldr     w3, =C_AMB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    // Wrapped reason string
    mov     w0, #2
    bl      get_str
    mov     x2, x0
    mov     w0, #168
    add     w1, w26, #64
    ldr     w3, =C_TXT
    mov     w4, #3
    mov     w5, #816
    mov     w6, #36
    bl      ui_text_wrap

.Lt0_after_c1:
    add     w20, w20, w25
    add     w20, w20, #28
    str     w20, [x29, #88]             // save leftEndY
    // In 2-column wide mode, place Cards 2..5 in Right Column (xShift = +1044) starting at startY!
    adrp    x9, g_wide_mode
    ldr     w9, [x9, :lo12:g_wide_mode]
    cbz     w9, .Lt0_c2_start
    mov     w0, #1044
    bl      ui_set_col
    mov     w20, w21                    // reset Y to top of Right Column!
.Lt0_c2_start:

    // ========================================================================
    // CARD 2: 2-COLUMN INPUT (BORNE) & OUTPUT (BATTERIE)
    // ========================================================================
    mov     w0, #36
    mov     w1, w20
    mov     w2, #490
    mov     w3, #684
    ldr     w4, =0x44EED322
    bl      ui_card

    mov     w0, #554
    mov     w1, w20
    mov     w2, #490
    mov     w3, #684
    ldr     w4, =0x4481B910
    bl      ui_card

    // Left Header: ENTRÉE (BORNE)
    mov     w0, #70
    add     w1, w20, #34
    adr     x2, .Ls_ent_hdr
    ldr     w3, =C_CYAN
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    // Left Row 1: Tension
    mov     w0, #70
    add     w1, w20, #96
    adr     x2, .Ls_tension
    ldr     w3, =C_SUB
    mov     w4, #3
    mov     w5, #0
    bl      ui_text_tr

    mov     x0, sp
    ldr     x1, [x22, #8]               // vInUv
    cmp     x1, #1000
    blt     .Lt0_l1_na
    tst     x23, #4                     // hasLiveVbus?
    bne     .Lt0_l1_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_l1_nt:
    mov     x9, #1000
    sdiv    x1, x1, x9
    mov     w2, #3
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_sp_v
    bl      fmt_str
    b       .Lt0_l1_dr
.Lt0_l1_na:
    adr     x1, .Ls_dash_v
    bl      fmt_str
.Lt0_l1_dr:
    mov     w0, #70
    add     w1, w20, #134
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0
    mov     w5, #0
    bl      ui_text

    // Footnote: "Max 5.0 V (VBUS réel)"
    mov     x0, sp
    adr     x1, .Ls_max_sp
    bl      fmt_str
    ldr     x1, [x22, #32]              // vInMaxUv
    ldr     x9, =100000
    cmp     x1, x9
    blt     .Lt0_l1_fb
    sdiv    x1, x1, x9
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    tst     x23, #4
    adr     x1, .Ls_v_est
    adr     x9, .Ls_v_reel
    csel    x1, x9, x1, ne
    bl      fmt_str_tr
    b       .Lt0_l1_s_dr
.Lt0_l1_fb:
    mov     x0, sp
    tst     x23, #1                     // plugged?
    beq     .Lt0_l1_fb_u
    tst     x23, #4                     // hasLiveVbus?
    adr     x1, .Ls_v_nom_est
    adr     x9, .Ls_v_live_only
    csel    x1, x9, x1, ne
    bl      fmt_str_tr
    b       .Lt0_l1_s_dr
.Lt0_l1_fb_u:
    adr     x1, .Ls_debr
    bl      fmt_str_tr
.Lt0_l1_s_dr:
    mov     w0, #70
    add     w1, w20, #204
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    // Left Row 2: Courant
    mov     w0, #70
    add     w1, w20, #252
    adr     x2, .Ls_courant
    ldr     w3, =C_SUB
    mov     w4, #3
    mov     w5, #0
    bl      ui_text_tr

    mov     x0, sp
    tst     x23, #1                     // plugged?
    beq     .Lt0_l2_nt
    tst     x23, #8                     // hasLiveInputCurrent?
    beq     .Lt0_l2_t
    tst     x23, #16                    // pInEstimated?
    beq     .Lt0_l2_nt
.Lt0_l2_t:
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_l2_nt:
    ldr     x1, [x22, #16]
    mov     w2, #0
    bl      fmt_curr
    mov     w0, #70
    add     w1, w20, #290
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0
    mov     w5, #0
    bl      ui_text

    // Footnote: AICL or Max current
    mov     x0, sp
    tst     x23, #128                   // aiclActive?
    beq     .Lt0_l2_max
    adr     x1, .Ls_aicl_pfx
    bl      fmt_str
    ldr     x1, [x22, #48]              // iInputLimitUa
    mov     x9, #1000
    sdiv    x1, x1, x9
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_ma_slash
    bl      fmt_str
    ldr     x1, [x22, #40]              // iInMaxUa
    mov     x9, #1000
    sdiv    x1, x1, x9
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_ma
    bl      fmt_str
    ldr     w3, =C_AMB
    b       .Lt0_l2_s_dr
.Lt0_l2_max:
    ldr     x1, [x22, #40]              // iInMaxUa
    mov     x9, #10000
    cmp     x1, x9
    blt     .Lt0_l2_nomax
    adr     x1, .Ls_max_sp
    bl      fmt_str
    ldr     x1, [x22, #40]
    mov     w2, #0
    bl      fmt_curr
    ldr     w3, =C_DIM
    b       .Lt0_l2_s_dr
.Lt0_l2_nomax:
    tst     x23, #1                     // plugged?
    beq     .Lt0_l2_unpl
    tst     x23, #16                    // pInEstimated?
    adr     x1, .Ls_i_mes_vbus
    adr     x9, .Ls_i_est_eta
    csel    x1, x9, x1, ne
    bl      fmt_str_tr
    ldr     w3, =C_DIM
    b       .Lt0_l2_s_dr
.Lt0_l2_unpl:
    adr     x1, .Ls_aucune_src
    bl      fmt_str_tr
    ldr     w3, =C_DIM
.Lt0_l2_s_dr:
    mov     w0, #70
    add     w1, w20, #360
    mov     x2, sp
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    // Left Row 3: Puissance
    mov     w0, #70
    add     w1, w20, #408
    adr     x2, .Ls_puissance
    ldr     w3, =C_SUB
    mov     w4, #3
    mov     w5, #0
    bl      ui_text_tr

    mov     x0, sp
    tst     x23, #1
    beq     .Lt0_l3_nt
    tst     x23, #16                    // pInEstimated?
    beq     .Lt0_l3_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_l3_nt:
    ldr     x1, [x22, #24]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #70
    add     w1, w20, #446
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0
    mov     w5, #0
    bl      ui_text

    mov     w0, #70
    add     w1, w20, #516
    tst     x23, #16                    // pInEstimated?
    beq     .Lt0_l3_real
    tst     x23, #4                     // hasLiveVbus?
    adr     x2, .Ls_p_est
    adr     x9, .Ls_p_est_i
    csel    x2, x9, x2, ne
    b       .Lt0_l3_sub_dr
.Lt0_l3_real:
    adr     x2, .Ls_p_borne
.Lt0_l3_sub_dr:
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr

    // Left Row 4: Résistance int.
    mov     w0, #70
    add     w1, w20, #558
    adr     x2, .Ls_rint
    ldr     w3, =C_SUB
    mov     w4, #3
    mov     w5, #0
    bl      ui_text_tr

    mov     x0, sp
    ldr     x1, [x22, #56]
    cmp     x1, #0
    blt     .Lt0_l4_na
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_sp_mohm
    bl      fmt_str
    b       .Lt0_l4_dr
.Lt0_l4_na:
    adr     x1, .Ls_dash_mo
    bl      fmt_str
.Lt0_l4_dr:
    mov     w0, #70
    add     w1, w20, #592
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #0
    bl      ui_text

    mov     w0, #70
    add     w1, w20, #642
    adr     x2, .Ls_cable_borne
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr

    // ---- Right Header: SORTIE (BATTERIE) ----
    mov     w0, #588
    add     w1, w20, #34
    adr     x2, .Ls_sor_hdr
    ldr     w3, =C_EMR
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    // Right Row 1: Tension
    mov     w0, #588
    add     w1, w20, #96
    adr     x2, .Ls_tension
    ldr     w3, =C_SUB
    mov     w4, #3
    mov     w5, #0
    bl      ui_text_tr

    mov     x0, sp
    ldr     x1, [x22, #72]
    mov     x9, #1000
    sdiv    x1, x1, x9
    mov     w2, #3
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_sp_v
    bl      fmt_str
    mov     w0, #588
    add     w1, w20, #134
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0
    mov     w5, #0
    bl      ui_text

    // Footnote: "OCV 4.126 V • 64%" or "64% • 24.6°C"
    mov     x0, sp
    ldr     x1, [x22, #104]             // vOcvUv
    ldr     x9, =1000000
    cmp     x1, x9
    blt     .Lt0_r1_soc
    adr     x1, .Ls_ocv_sp
    bl      fmt_str
    ldr     x1, [x22, #104]
    mov     x9, #1000
    sdiv    x1, x1, x9
    mov     w2, #3
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    ldr     x1, [x22, #176]
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    b       .Lt0_r1_s_dr
.Lt0_r1_soc:
    ldr     x1, [x22, #176]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_dot
    bl      fmt_str
    ldr     x1, [x22, #184]
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc
    bl      fmt_str
.Lt0_r1_s_dr:
    mov     w0, #588
    add     w1, w20, #204
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    // Right Row 2: Courant
    mov     w0, #588
    add     w1, w20, #252
    adr     x2, .Ls_courant
    ldr     w3, =C_SUB
    mov     w4, #3
    mov     w5, #0
    bl      ui_text_tr

    ldr     x9, [x22, #80]              // iBatUa
    cmp     x9, #0
    ldr     w26, =C_EMR
    ldr     w10, =C_COR
    csel    w26, w10, w26, lt
    mov     x0, sp
    mov     x1, x9
    mov     w2, #1
    bl      fmt_curr
    mov     w0, #588
    add     w1, w20, #290
    mov     x2, sp
    mov     w3, w26
    mov     w4, #0
    mov     w5, #0
    bl      ui_text

    // "Moy +805 mA"
    mov     x0, sp
    adr     x1, .Ls_moy_sp
    bl      fmt_str_tr
    ldr     x1, [x22, #88]              // iBatAvgUa
    mov     w2, #1
    bl      fmt_curr
    mov     w0, #588
    add     w1, w20, #360
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    // Right Row 3: Puissance
    mov     w0, #588
    add     w1, w20, #408
    adr     x2, .Ls_puissance
    ldr     w3, =C_SUB
    mov     w4, #3
    mov     w5, #0
    bl      ui_text_tr

    mov     x0, sp
    ldr     x1, [x22, #96]
    mov     w2, #1
    bl      fmt_watts
    mov     w0, #588
    add     w1, w20, #446
    mov     x2, sp
    mov     w3, w26
    mov     w4, #0
    mov     w5, #0
    bl      ui_text

    // "+22.2%/h • 2h39" or "24.6°C • En charge"
    mov     x0, sp
    ldr     x9, [x22, #200]             // rate*10
    cmp     x9, #0
    beq     .Lt0_r3_st
    mov     x1, x9
    mov     w2, #1
    mov     w3, #1
    bl      fmt_dec
    adr     x1, .Ls_pcth
    bl      fmt_str
    ldr     x9, [x22, #208]             // etaMinutes
    cmp     x9, #1
    blt     .Lt0_r3_dr
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x9, [x22, #208]
    mov     x10, #60
    sdiv    x1, x9, x10
    msub    x27, x1, x10, x9
    cbz     x1, .Lt0_r3_m
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'h'
    strb    w9, [x0], #1
    cmp     x27, #10
    bge     .Lt0_r3_m
    mov     w9, #'0'
    strb    w9, [x0], #1
.Lt0_r3_m:
    mov     x1, x27
    mov     w2, #0
    bl      fmt_int
    b       .Lt0_r3_dr
.Lt0_r3_st:
    ldr     x1, [x22, #184]
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc_dot
    bl      fmt_str
    mov     x27, x0
    mov     w0, #3
    bl      get_str
    mov     x1, x0
    mov     x0, x27
    bl      fmt_str
.Lt0_r3_dr:
    mov     w0, #588
    add     w1, w20, #516
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    // Right Row 4: Résistance int.
    mov     w0, #588
    add     w1, w20, #558
    adr     x2, .Ls_rint
    ldr     w3, =C_SUB
    mov     w4, #3
    mov     w5, #0
    bl      ui_text_tr

    mov     x0, sp
    ldr     x1, [x22, #112]
    cmp     x1, #0
    blt     .Lt0_r4_na
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_sp_mohm
    bl      fmt_str
    b       .Lt0_r4_dr
.Lt0_r4_na:
    adr     x1, .Ls_dash_mo
    bl      fmt_str
.Lt0_r4_dr:
    mov     w0, #588
    add     w1, w20, #592
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #0
    bl      ui_text

    mov     w0, #588
    add     w1, w20, #642
    adr     x2, .Ls_cell_fg
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr

    add     w20, w20, #712

    // ========================================================================
    // CARD 3: CONSO SYSTÈME & RENDEMENT DE CONVERSION
    // ========================================================================
    mov     w0, #36
    mov     w1, w20
    mov     w2, #1008
    mov     w3, #456
    mov     w4, #0
    bl      ui_card

    mov     w0, #72
    add     w1, w20, #32
    adr     x2, .Ls_conso_hdr
    ldr     w3, =C_AMB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    // Left inner box: PUISSANCE UTILISÉE (TEL)
    mov     w0, #72
    add     w1, w20, #88
    mov     w2, #456
    mov     w3, #158
    mov     w4, #28
    ldr     w5, =C_AMB
    bl      ui_tint_box

    mov     w0, #100
    add     w1, w20, #106
    adr     x2, .Ls_ptel
    ldr     w3, =C_AMB
    mov     w4, #5
    mov     w5, #0
    bl      ui_text_tr

    mov     x0, sp
    tst     x23, #32
    beq     .Lt0_c3_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_c3_nt:
    ldr     x1, [x22, #128]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #100
    add     w1, w20, #140
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0
    mov     w5, #0
    bl      ui_text

    mov     w0, #100
    add     w1, w20, #208
    tst     x23, #32
    adr     x2, .Ls_mes_mat
    adr     x9, .Ls_est_in_bat
    csel    x2, x9, x2, ne
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr

    // Right inner box: SORTIE BATTERIE
    mov     w0, #552
    add     w1, w20, #88
    mov     w2, #456
    mov     w3, #158
    mov     w4, #28
    ldr     w5, =C_COR
    bl      ui_tint_box

    mov     w0, #580
    add     w1, w20, #106
    adr     x2, .Ls_sbat
    ldr     w3, =C_COR
    mov     w4, #5
    mov     w5, #0
    bl      ui_text_tr

    mov     x0, sp
    ldr     x1, [x22, #136]             // pBatOutMw
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #580
    add     w1, w20, #140
    mov     x2, sp
    ldr     x9, [x22, #136]
    cmp     x9, #10
    ldr     w3, =C_COR
    ldr     w10, =C_TXT
    csel    w3, w3, w10, gt
    mov     w4, #0
    mov     w5, #0
    bl      ui_text

    mov     w0, #580
    add     w1, w20, #208
    ldr     x9, [x22, #136]
    cmp     x9, #10
    adr     x2, .Ls_0_sort
    adr     x10, .Ls_drain_bat
    csel    x2, x10, x2, gt
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr

    // 3 Efficiency Columns (y+270)
    mov     w0, #72
    add     w1, w20, #270
    adr     x2, .Ls_rpmic
    ldr     w3, =C_DIM
    mov     w4, #5
    mov     w5, #0
    bl      ui_text_tr
    mov     x0, sp
    ldr     x9, [x22, #160]
    cmp     x9, #0
    blt     .Lt0_ep_na
    tst     x23, #512
    beq     .Lt0_ep_nt
    mov     w10, #'~'
    strb    w10, [x0], #1
.Lt0_ep_nt:
    mov     x1, x9
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w10, #'%'
    strb    w10, [x0], #1
    strb    wzr, [x0]
    b       .Lt0_ep_dr
.Lt0_ep_na:
    adr     x1, .Ls_dash
    bl      fmt_str
.Lt0_ep_dr:
    mov     w0, #72
    add     w1, w20, #304
    mov     x2, sp
    ldr     w3, =C_EMR
    mov     w4, #1
    mov     w5, #0
    bl      ui_text

    mov     w0, #404
    add     w1, w20, #270
    adr     x2, .Ls_rglob
    ldr     w3, =C_DIM
    mov     w4, #5
    mov     w5, #0
    bl      ui_text_tr
    mov     x0, sp
    ldr     x9, [x22, #168]
    cmp     x9, #0
    blt     .Lt0_eg_na
    tst     x23, #16                    // pInEstimated -> global eff estimated!
    beq     .Lt0_eg_nt
    mov     w10, #'~'
    strb    w10, [x0], #1
.Lt0_eg_nt:
    mov     x1, x9
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w10, #'%'
    strb    w10, [x0], #1
    strb    wzr, [x0]
    b       .Lt0_eg_dr
.Lt0_eg_na:
    adr     x1, .Ls_dash
    bl      fmt_str
.Lt0_eg_dr:
    mov     w0, #404
    add     w1, w20, #304
    mov     x2, sp
    ldr     w3, =C_CYAN
    mov     w4, #1
    mov     w5, #0
    bl      ui_text

    mov     w0, #736
    add     w1, w20, #270
    adr     x2, .Ls_pertes
    ldr     w3, =C_DIM
    mov     w4, #5
    mov     w5, #0
    bl      ui_text_tr
    mov     x0, sp
    ldr     x9, [x22, #152]
    cmp     x9, #0
    blt     .Lt0_pl_na
    tst     x23, #512                   // isEffPmicEstimated -> losses estimated!
    beq     .Lt0_pl_nt
    mov     w10, #'~'
    strb    w10, [x0], #1
.Lt0_pl_nt:
    mov     x1, x9
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_pl_dr
.Lt0_pl_na:
    adr     x1, .Ls_dash
    bl      fmt_str
.Lt0_pl_dr:
    mov     w0, #736
    add     w1, w20, #304
    mov     x2, sp
    ldr     w3, =C_VIO
    mov     w4, #1
    mov     w5, #0
    bl      ui_text

    // Rounded Segmented Power Breakdown Bar (x=72, y+370, w=936, h=22, r=11)
    mov     w0, #72
    add     w1, w20, #370
    mov     w2, #936
    mov     w3, #22
    mov     w4, #11
    ldr     w5, =C_TRACK
    mov     w6, #0
    bl      ui_rrect

    ldr     x9, [x22, #96]
    cmp     x9, #0
    csel    x25, xzr, x9, lt            // batPos
    ldr     x26, [x22, #128]
    cmp     x26, #0
    csel    x26, xzr, x26, lt           // sys
    ldr     x27, [x22, #152]
    cmp     x27, #0
    csel    x27, xzr, x27, lt           // loss
    tst     x23, #1
    bne     .Lt0_bar_sum
    tst     x23, #0x08000000            // unplugged && RTX_ACTIVE -> Violet segment shows Qi TX power!
    beq     .Lt0_bar_sum
    ldr     x27, [x22, #448]            // pRtxMw
    cmp     x27, #0
    csel    x27, xzr, x27, lt
.Lt0_bar_sum:
    add     x28, x25, x26
    add     x28, x28, x27
    cbz     x28, .Lt0_bar_lbl

    mov     x9, #936
    mul     x10, x25, x9
    udiv    x10, x10, x28               // wBat
    mul     x11, x26, x9
    udiv    x11, x11, x28               // wSys
    sub     x12, x9, x10
    sub     x12, x12, x11               // wLoss
    fmov    s20, w10
    fmov    s21, w11
    fmov    s22, w12

    cbz     w10, .Lt0_bsys
    mov     w0, #72
    add     w1, w20, #370
    mov     w2, w10
    mov     w3, #22
    mov     w4, #11
    ldr     w5, =C_EMR
    mov     w6, #0
    bl      ui_rrect
.Lt0_bsys:
    fmov    w10, s20
    fmov    w11, s21
    cbz     w11, .Lt0_bloss
    add     w0, w10, #72
    add     w1, w20, #370
    mov     w2, w11
    mov     w3, #22
    ldr     w4, =C_AMB
    bl      ui_fill_rect
.Lt0_bloss:
    fmov    w10, s20
    fmov    w11, s21
    fmov    w12, s22
    cbz     w12, .Lt0_bar_lbl
    add     w0, w10, w11
    add     w0, w0, #72
    add     w1, w20, #370
    mov     w2, w12
    mov     w3, #22
    mov     w4, #11
    ldr     w5, =C_VIO
    mov     w6, #0
    bl      ui_rrect

.Lt0_bar_lbl:
    // Exact original dynamic breakdown legend: "Bat 2.33 W • Sys ~1.04 W • Pertes ~0.33 W"
    mov     x0, sp
    tst     x23, #1
    beq     .Lt0_bl_unpl
    adr     x1, .Ls_bat_sp
    bl      fmt_str
    ldr     x1, [x22, #96]
    cmp     x1, #0
    csel    x1, xzr, x1, lt
    mov     w2, #0
    bl      fmt_watts
    adr     x1, .Ls_sys_dot
    bl      fmt_str
    tst     x23, #32
    beq     .Lt0_bl_snt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_bl_snt:
    ldr     x1, [x22, #128]
    mov     w2, #0
    bl      fmt_watts
    adr     x1, .Ls_pert_dot
    bl      fmt_str_tr
    tst     x23, #512
    beq     .Lt0_bl_lnt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_bl_lnt:
    ldr     x1, [x22, #152]
    cmp     x1, #0
    csel    x1, xzr, x1, lt
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_bl_dr
.Lt0_bl_unpl:
    tst     x23, #0x08000000
    bne     .Lt0_bl_rtx
    adr     x1, .Ls_bat_to_sys
    bl      fmt_str_tr
    ldr     x1, [x22, #128]
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_bl_dr
.Lt0_bl_rtx:
    adr     x1, .Ls_sys_sp
    bl      fmt_str
    tst     x23, #32
    beq     .Lt0_bl_rtx_snt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_bl_rtx_snt:
    ldr     x1, [x22, #128]
    mov     w2, #0
    bl      fmt_watts
    adr     x1, .Ls_qitx_dot
    bl      fmt_str
    tst     x23, #0x20000000
    beq     .Lt0_bl_rtx_rdy
    tst     x23, #0x10000000
    bne     .Lt0_bl_rtx_pnt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_bl_rtx_pnt:
    ldr     x1, [x22, #448]
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_bl_dr
.Lt0_bl_rtx_rdy:
    adr     x1, .Ls_rtx_pret
    bl      fmt_str_tr
.Lt0_bl_dr:
    mov     w0, #72
    add     w1, w20, #406
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    add     w20, w20, #484

    // ========================================================================
    // CARD 4: HISTORIQUE PUISSANCE (90s) WITH LIVE INSTANTANEOUS VALUES
    // ========================================================================
    mov     w0, #36
    mov     w1, w20
    mov     w2, #1008
    mov     w3, #436
    mov     w4, #0
    bl      ui_card

    mov     w0, #72
    add     w1, w20, #32
    adr     x2, .Ls_live_ch
    ldr     w3, =C_CYAN
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    // Legend row WITH LIVE INSTANTANEOUS VALUES ("In 3.70 W   Bat +2.33 W   Sys 1.04 W")
    mov     w0, #160
    add     w1, w20, #96
    mov     w2, #9
    ldr     w3, =C_CYAN
    bl      ui_circle
    mov     x0, sp
    adr     x1, .Ls_in_sp
    bl      fmt_str
    tst     x23, #1
    beq     .Lt0_ch_in_nt
    tst     x23, #16
    beq     .Lt0_ch_in_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_ch_in_nt:
    ldr     x1, [x22, #24]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #178
    add     w1, w20, #80
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    ldr     x9, [x22, #96]
    cmp     x9, #-50
    ldr     w3, =C_EMR
    ldr     w10, =C_COR
    csel    w3, w10, w3, lt
    mov     w0, #432
    add     w1, w20, #96
    mov     w2, #9
    bl      ui_circle
    mov     x0, sp
    adr     x1, .Ls_bat_sp
    bl      fmt_str
    ldr     x1, [x22, #96]
    mov     w2, #1
    bl      fmt_watts
    mov     w0, #450
    add     w1, w20, #80
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    mov     w0, #744
    add     w1, w20, #96
    mov     w2, #9
    ldr     w3, =C_AMB
    bl      ui_circle
    mov     x0, sp
    adr     x1, .Ls_sys_sp
    bl      fmt_str
    tst     x23, #32
    beq     .Lt0_ch_sy_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_ch_sy_nt:
    ldr     x1, [x22, #128]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #762
    add     w1, w20, #80
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    // Live 90s Signed Power Chart (x=152..1000, y+138..y+390)
    adrp    x9, g_ch_cnt
    ldr     w25, [x9, :lo12:g_ch_cnt]
    mov     w26, #6000                  // maxMw >= 6000
    mov     w27, #0                     // minMw <= 0
    adrp    x10, g_ch_in
    add     x10, x10, :lo12:g_ch_in
    adrp    x11, g_ch_bat
    add     x11, x11, :lo12:g_ch_bat
    adrp    x12, g_ch_sys
    add     x12, x12, :lo12:g_ch_sys
    mov     w9, #0
.Lt0_ch_mm:
    cmp     w9, w25
    bge     .Lt0_ch_grid
    ldr     w13, [x10, w9, uxtw #2]
    cmp     w13, w26
    csel    w26, w13, w26, gt
    ldr     w13, [x11, w9, uxtw #2]
    cmp     w13, w26
    csel    w26, w13, w26, gt
    cmp     w13, w27
    csel    w27, w13, w27, lt
    ldr     w13, [x12, w9, uxtw #2]
    cmp     w13, w26
    csel    w26, w13, w26, gt
    add     w9, w9, #1
    b       .Lt0_ch_mm

.Lt0_ch_grid:
    add     w26, w26, #1999
    mov     w9, #2000
    sdiv    w26, w26, w9
    mul     w26, w26, w9
    cmp     w27, #0
    bge     .Lt0_ch_g2
    sub     w27, w27, #999
    mov     w9, #1000
    sdiv    w27, w27, w9
    mul     w27, w27, w9
.Lt0_ch_g2:
    sub     w28, w26, w27               // span > 0

    // Top, Mid, Bottom thin gridlines + Y labels
    mov     w0, #152
    add     w1, w20, #138
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     x0, sp
    mov     w9, #1000
    sdiv    x1, x26, x9
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #140
    add     w1, w20, #124
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

    mov     w0, #152
    add     w1, w20, #264
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     x0, sp
    add     w9, w26, w27
    asr     w9, w9, #1
    mov     w10, #1000
    sdiv    w1, w9, w10
    sxtw    x1, w1
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #140
    add     w1, w20, #250
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

    mov     w0, #152
    add     w1, w20, #390
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     x0, sp
    mov     w9, #1000
    sdiv    w1, w27, w9
    sxtw    x1, w1
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #140
    add     w1, w20, #376
    mov     x2, sp
    cmp     w27, #0
    ldr     w3, =C_DIM
    ldr     w9, =C_COR
    csel    w3, w9, w3, lt
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

    // Draw 0W baseline if minMw < 0
    cmp     w27, #0
    bge     .Lt0_ch_curves
    mov     w10, #252
    mul     w9, w26, w10
    sdiv    w9, w9, w28
    add     w1, w20, #138
    add     w1, w1, w9
    mov     w0, #152
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_ZERO
    bl      ui_fill_rect

.Lt0_ch_curves:
    cmp     w25, #2
    blt     .Lt0_after_c4

    // Compute zeroY in s22
    mov     w10, #252
    mul     w9, w26, w10
    sdiv    w9, w9, w28
    add     w9, w9, w20
    add     w9, w9, #138
    fmov    s22, w9

    adrp    x9, g_ch_head
    ldr     w9, [x9, :lo12:g_ch_head]
    sub     w9, w9, w25
    cmp     w9, #0
    bge     .Lt0_ch_st_ok
    add     w9, w9, #90
.Lt0_ch_st_ok:
    fmov    s20, w9                     // startIdx
    mov     w9, #1                      // i = 1..cnt-1
    fmov    s21, w9
.Lt0_ch_lp:
    fmov    w9, s21
    cmp     w9, w25
    bge     .Lt0_after_c4

    fmov    w10, s20
    add     w11, w10, w9
    sub     w11, w11, #1
    cmp     w11, #90
    blt     .Lt0_ci0
    sub     w11, w11, #90
.Lt0_ci0:
    add     w12, w10, w9
    cmp     w12, #90
    blt     .Lt0_ci1
    sub     w12, w12, #90
.Lt0_ci1:
    // X coords: 152 + (90 - cnt + i) * 848 / 89 (right-aligned live chart)
    mov     w13, #90
    sub     w13, w13, w25
    add     w13, w13, w9                // slot1
    sub     w14, w13, #1                // slot0
    mov     w15, #848
    mov     w16, #89
    mul     w14, w14, w15
    sdiv    w14, w14, w16
    add     w14, w14, #152              // x0
    mul     w13, w13, w15
    sdiv    w13, w13, w16
    add     w13, w13, #152              // x1
    fmov    s23, w14
    fmov    s24, w13
    fmov    s25, w11
    fmov    s26, w12

    // 1) Input (Cyan) + soft vertical gradient area fill
    adrp    x10, g_ch_in
    add     x10, x10, :lo12:g_ch_in
    fmov    w11, s25
    fmov    w12, s26
    ldr     w13, [x10, w11, uxtw #2]
    ldr     w14, [x10, w12, uxtw #2]
    mov     w15, #252
    sub     w13, w26, w13
    mul     w13, w13, w15
    sdiv    w13, w13, w28
    add     w1, w20, #138
    add     w1, w1, w13
    sub     w14, w26, w14
    mul     w14, w14, w15
    sdiv    w14, w14, w28
    add     w3, w20, #138
    add     w3, w3, w14
    fmov    s27, w3                     // save y1
    fmov    w0, s23
    fmov    w2, s24
    ldr     w4, =C_CYAN
    mov     w5, #4
    bl      ui_line
    // Soft translucent cyan gradient under Input curve
    fmov    w0, s24
    fmov    w1, s27
    fmov    w2, s22                     // zeroY
    ldr     w3, =C_CYAN
    mov     w4, #34
    bl      ui_area_col

    // 2) System (Amber)
    adrp    x10, g_ch_sys
    add     x10, x10, :lo12:g_ch_sys
    fmov    w11, s25
    fmov    w12, s26
    ldr     w13, [x10, w11, uxtw #2]
    ldr     w14, [x10, w12, uxtw #2]
    mov     w15, #252
    sub     w13, w26, w13
    mul     w13, w13, w15
    sdiv    w13, w13, w28
    add     w1, w20, #138
    add     w1, w1, w13
    sub     w14, w26, w14
    mul     w14, w14, w15
    sdiv    w14, w14, w28
    add     w3, w20, #138
    add     w3, w3, w14
    fmov    w0, s23
    fmov    w2, s24
    ldr     w4, =C_AMB
    mov     w5, #4
    bl      ui_line

    // 3) Battery signed (Emerald >= 0, Coral < 0)
    adrp    x10, g_ch_bat
    add     x10, x10, :lo12:g_ch_bat
    fmov    w11, s25
    fmov    w12, s26
    ldr     w13, [x10, w11, uxtw #2]
    ldr     w14, [x10, w12, uxtw #2]
    cmp     w14, #0
    ldr     w4, =C_EMR
    ldr     w15, =C_COR
    csel    w4, w15, w4, lt
    mov     w15, #252
    sub     w13, w26, w13
    mul     w13, w13, w15
    sdiv    w13, w13, w28
    add     w1, w20, #138
    add     w1, w1, w13
    sub     w14, w26, w14
    mul     w14, w14, w15
    sdiv    w14, w14, w28
    add     w3, w20, #138
    add     w3, w3, w14
    fmov    w0, s23
    fmov    w2, s24
    mov     w5, #4
    bl      ui_line

    fmov    w9, s21
    add     w9, w9, #1
    fmov    s21, w9
    b       .Lt0_ch_lp

.Lt0_after_c4:
    add     w20, w20, #464

    // ========================================================================
    // CARD 5: PROTOCOLES NÉGOCIÉS / NEGOTIATED PROTOCOLS
    // ========================================================================
    // Pre-measure wrapped pill rows from str[5] (pipe-separated) to size card cleanly
    mov     w0, #5
    bl      get_str
    mov     x25, x0                     // badges str
    mov     w26, #280                   // base card height (header + title + profile + 1 row)
    ldrb    w9, [x25]
    cbz     w9, .Lt0_c5_h_ok
    // Estimate rows (rough count of '|' -> up to 3 rows)
    mov     w26, #374
.Lt0_c5_h_ok:
    mov     w0, #36
    mov     w1, w20
    mov     w2, #1008
    mov     w3, w26
    mov     w4, #0
    bl      ui_card

    mov     w0, #72
    add     w1, w20, #32
    adr     x2, .Ls_proto_hdr
    ldr     w3, =C_VIO
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    mov     w0, #1                      // activeProtocol
    bl      get_str
    mov     x2, x0
    mov     w0, #72
    add     w1, w20, #80
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #0
    bl      ui_text

    // Profile subtitle: "Profil négocié : 5.0 V × 3.00 A = 15.0 W max"
    mov     x0, sp
    ldr     x9, [x22, #32]              // vInMaxUv
    ldr     x10, [x22, #40]             // iInMaxUa
    ldr     x11, =100000
    cmp     x9, x11
    blt     .Lt0_c5_sub_pdo
    adr     x1, .Ls_prof_neg
    bl      fmt_str_tr
    ldr     x1, [x22, #32]
    ldr     x9, =100000
    sdiv    x1, x1, x9
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_mul
    bl      fmt_str
    ldr     x1, [x22, #40]
    mov     x9, #10000
    sdiv    x1, x1, x9
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_a_eq
    bl      fmt_str
    ldr     x9, [x22, #32]
    ldr     x10, [x22, #40]
    mov     x11, #1000
    sdiv    x9, x9, x11                 // mV
    sdiv    x10, x10, x11               // mA
    mul     x1, x9, x10                 // uW
    ldr     x11, =100000
    sdiv    x1, x1, x11                 // deciW
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_w_max
    bl      fmt_str
    b       .Lt0_c5_sub_dr
.Lt0_c5_sub_pdo:
    mov     w0, #6
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    bl      fmt_str
.Lt0_c5_sub_dr:
    mov     w0, #72
    add     w1, w20, #138
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    // Wrapped colored protocol pill chips from str[5] (pipe-separated)
    mov     w27, #72                    // curX
    add     w28, w20, #186              // curY
    mov     w9, #0                      // chipIdx
    fmov    s20, w9
.Lt0_bchip_lp:
    ldrb    w9, [x25]
    cbz     w9, .Lt0_after_c5
    // Copy token up to '|' or '\0' into sp
    mov     x10, sp
    mov     w11, #0
.Lt0_bchip_cp:
    ldrb    w12, [x25]
    cbz     w12, .Lt0_bchip_got
    cmp     w12, #'|'
    beq     .Lt0_bchip_sep
    cmp     w11, #60
    bge     .Lt0_bchip_sk
    strb    w12, [x10, w11, uxtw]
    add     w11, w11, #1
.Lt0_bchip_sk:
    add     x25, x25, #1
    b       .Lt0_bchip_cp
.Lt0_bchip_sep:
    add     x25, x25, #1
.Lt0_bchip_got:
    strb    wzr, [x10, w11, uxtw]
    cbz     w11, .Lt0_bchip_lp

    mov     x0, sp
    mov     w1, #3
    bl      ui_measure_text
    add     w13, w0, #52                // pillW
    add     w14, w27, w13
    cmp     w14, #1008
    ble     .Lt0_bchip_fit
    mov     w27, #72
    add     w28, w28, #68
    add     w15, w20, w26
    sub     w15, w15, #60
    cmp     w28, w15
    bgt     .Lt0_after_c5               // stay inside card
.Lt0_bchip_fit:
    // Alternate chip accent colors: 0=Cyan, 1=Purple, 2=Emerald, 3=Purple...
    fmov    w9, s20
    and     w10, w9, #3
    ldr     w5, =C_VIO
    cbnz    w10, .Lt0_bc_c1
    ldr     w5, =C_CYAN
    b       .Lt0_bc_dr
.Lt0_bc_c1:
    cmp     w10, #2
    bne     .Lt0_bc_dr
    ldr     w5, =C_EMR
.Lt0_bc_dr:
    add     w9, w9, #1
    fmov    s20, w9
    fmov    s21, w13                    // save pillW
    mov     w0, w27
    mov     w1, w28
    mov     w2, w13
    mov     w3, #54
    mov     x4, sp
    mov     w6, #0
    bl      ui_pill
    fmov    w13, s21
    add     w27, w27, w13
    add     w27, w27, #18
    b       .Lt0_bchip_lp

.Lt0_after_c5:
    add     w20, w20, w26
    add     w20, w20, #28

    // ========================================================================
    // CARD 6: PUCES MATÉRIELLES & BATTERIE / HARDWARE CHIPS & BATTERY
    // ========================================================================
    mov     w0, #13
    bl      get_str
    mov     x25, x0                     // chipsSb
    mov     w26, #0                     // chipCount
    mov     x10, x25
.Lt0_cnt_ch:
    ldrb    w11, [x10], #1
    cbz     w11, .Lt0_cnt_ch_d
    cmp     w11, #'\n'
    bne     .Lt0_cnt_ch
    add     w26, w26, #1
    cmp     w26, #14
    blt     .Lt0_cnt_ch
.Lt0_cnt_ch_d:
    // Card height = 278 + chipCount * 168 (room for chassis thermal line + battery footer)
    mov     w9, #168
    mul     w27, w26, w9
    add     w27, w27, #278

    mov     w0, #36
    mov     w1, w20
    mov     w2, #1008
    mov     w3, w27
    mov     w4, #0
    bl      ui_card

    mov     w0, #72
    add     w1, w20, #32
    adr     x2, .Ls_chips_hdr
    ldr     w3, =C_EMR
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    add     w28, w20, #90               // curY for chip sub-cards
    mov     w9, #0                      // idx
    fmov    s20, w9
.Lt0_chp_lp:
    fmov    w9, s20
    cmp     w9, w26
    bge     .Lt0_bat_spec

    // Individual rounded sub-card (x=72, w=936, h=148, r=24)
    mov     w0, #72
    mov     w1, w28
    mov     w2, #936
    mov     w3, #148
    adrp    x9, g_prefs_flags
    ldr     w9, [x9, :lo12:g_prefs_flags]
    tst     w9, #1
    ldr     w4, =C_BRD_DARK
    ldr     w10, =C_BRD_AMOL
    csel    w4, w10, w4, ne
    bl      ui_inner_box

    // Field 0: role (micro cyan)
    mov     x10, sp
    mov     w11, #0
.Lt0_cp0:
    ldrb    w12, [x25]
    cbz     w12, .Lt0_cp0_d
    cmp     w12, #'|'
    beq     .Lt0_cp0_s
    cmp     w12, #'\n'
    beq     .Lt0_cp0_d
    cmp     w11, #70
    bge     .Lt0_cp0_n
    strb    w12, [x10, w11, uxtw]
    add     w11, w11, #1
.Lt0_cp0_n:
    add     x25, x25, #1
    b       .Lt0_cp0
.Lt0_cp0_s:
    add     x25, x25, #1
.Lt0_cp0_d:
    strb    wzr, [x10, w11, uxtw]
    mov     w0, #104
    add     w1, w28, #20
    mov     x2, sp
    ldr     w3, =C_CYAN
    mov     w4, #5
    mov     w5, #0
    bl      ui_text

    // Field 1: model (bold white)
    mov     x10, sp
    mov     w11, #0
.Lt0_cp1:
    ldrb    w12, [x25]
    cbz     w12, .Lt0_cp1_d
    cmp     w12, #'|'
    beq     .Lt0_cp1_s
    cmp     w12, #'\n'
    beq     .Lt0_cp1_d
    cmp     w11, #80
    bge     .Lt0_cp1_n
    strb    w12, [x10, w11, uxtw]
    add     w11, w11, #1
.Lt0_cp1_n:
    add     x25, x25, #1
    b       .Lt0_cp1
.Lt0_cp1_s:
    add     x25, x25, #1
.Lt0_cp1_d:
    strb    wzr, [x10, w11, uxtw]
    mov     w0, #104
    add     w1, w28, #54
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    // Field 2: details (mono sub) — up to '|' or '\n'
    mov     x10, sp
    mov     w11, #0
.Lt0_cp2:
    ldrb    w12, [x25]
    cbz     w12, .Lt0_cp2_d
    cmp     w12, #'|'
    beq     .Lt0_cp2_s
    cmp     w12, #'\n'
    beq     .Lt0_cp2_d
    cmp     w11, #96
    bge     .Lt0_cp2_n
    strb    w12, [x10, w11, uxtw]
    add     w11, w11, #1
.Lt0_cp2_n:
    add     x25, x25, #1
    b       .Lt0_cp2
.Lt0_cp2_s:
    add     x25, x25, #1
.Lt0_cp2_d:
    strb    wzr, [x10, w11, uxtw]
    cbz     w11, .Lt0_cp3_go
    mov     w0, #104
    add     w1, w28, #102
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #6
    mov     w5, #0
    bl      ui_text

.Lt0_cp3_go:
    // Field 3: thermal badge text (e.g. "26.0°C" or "CPU 37°C • GPU 35°C • TPU 34°C")
    mov     x10, sp
    mov     w11, #0
.Lt0_cp3:
    ldrb    w12, [x25]
    cbz     w12, .Lt0_cp3_d
    cmp     w12, #'|'
    beq     .Lt0_cp3_s
    cmp     w12, #'\n'
    beq     .Lt0_cp3_d
    cmp     w11, #64
    bge     .Lt0_cp3_n
    strb    w12, [x10, w11, uxtw]
    add     w11, w11, #1
.Lt0_cp3_n:
    add     x25, x25, #1
    b       .Lt0_cp3
.Lt0_cp3_s:
    add     x25, x25, #1
.Lt0_cp3_d:
    strb    wzr, [x10, w11, uxtw]
    fmov    s21, w11                    // save badge len

    // Field 4: signed tempDeciC integer up to '\n' (for Emerald/Amber/Coral badge color!)
    mov     w13, #0                     // acc
    mov     w14, #0                     // neg
    ldrb    w12, [x25]
    cmp     w12, #'-'
    bne     .Lt0_cp4
    mov     w14, #1
    add     x25, x25, #1
.Lt0_cp4:
    ldrb    w12, [x25]
    cbz     w12, .Lt0_cp4_d
    cmp     w12, #'\n'
    beq     .Lt0_cp4_s
    sub     w12, w12, #'0'
    cmp     w12, #9
    bhi     .Lt0_cp4_n
    mov     w15, #10
    madd    w13, w13, w15, w12
.Lt0_cp4_n:
    add     x25, x25, #1
    b       .Lt0_cp4
.Lt0_cp4_s:
    add     x25, x25, #1
.Lt0_cp4_d:
    cbz     w14, .Lt0_cp4_pos
    neg     w13, w13
.Lt0_cp4_pos:
    fmov    w11, s21
    cbz     w11, .Lt0_chp_next

    // Thermal badge color: >=440 Coral, >=380 Amber, else Emerald!
    ldr     w15, =C_EMR
    cmp     w13, #380
    blt     .Lt0_tb_col_ok
    ldr     w15, =C_AMB
    cmp     w13, #440
    blt     .Lt0_tb_col_ok
    ldr     w15, =C_COR
.Lt0_tb_col_ok:
    fmov    s22, w15
    mov     x0, sp
    mov     w1, #4
    bl      ui_measure_text
    add     w2, w0, #34                 // badgeW
    mov     w9, #984
    sub     w0, w9, w2                  // right-aligned at x=984 inside chip card!
    add     w1, w28, #14
    mov     w3, #42
    fmov    w15, s22
    and     w5, w15, #0x00FFFFFF
    mov     w6, w5
    ldr     w9, =0x22000000
    orr     w5, w5, w9
    ldr     w9, =0x88000000
    orr     w6, w6, w9
    mov     w4, #21
    fmov    s23, w0
    fmov    s24, w2
    bl      ui_rrect

    fmov    w0, s23
    fmov    w2, s24
    add     w0, w0, w2, lsr #1
    add     w1, w28, #20
    mov     x2, sp
    fmov    w3, s22
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

.Lt0_chp_next:
    add     w28, w28, #168
    fmov    w9, s20
    add     w9, w9, #1
    fmov    s20, w9
    b       .Lt0_chp_lp

.Lt0_bat_spec:
    // Chassis thermal probes line ("Sondes châssis : Skin 31.2°C • Écran 30.5°C")
    mov     w0, #16
    bl      get_str
    mov     x2, x0
    ldrb    w9, [x2]
    cbz     w9, .Lt0_bat_spec_l1
    mov     w0, #72
    add     w1, w28, #10
    ldr     w3, =C_SUB
    mov     w4, #6
    mov     w5, #0
    bl      ui_text
    add     w28, w28, #44

.Lt0_bat_spec_l1:
    // Battery Footer Line 1: "Li-ion • Santé: Bonne • 37.3°C"
    mov     w0, #4
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    bl      fmt_str
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x22, #184]             // tempDeciC
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc
    bl      fmt_str
    mov     w0, #72
    add     w1, w28, #18
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    // Battery Footer Line 2: "Capacité: 4232 / 5036 mAh (Santé 84%) • Cycles: 1010"
    mov     x0, sp
    ldr     x9, [x22, #224]             // fullMah
    cmp     x9, #100
    blt     .Lt0_bs_cyc
    adr     x1, .Ls_cap_sp
    bl      fmt_str_tr
    ldr     x1, [x22, #224]
    mov     w2, #0
    bl      fmt_int
    ldr     x10, [x22, #232]            // designMah
    cmp     x10, #100
    blt     .Lt0_bs_mah
    adr     x1, .Ls_slash_sp
    bl      fmt_str
    ldr     x1, [x22, #232]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_mah_sante
    bl      fmt_str_tr
    ldr     x9, [x22, #224]
    mov     x11, #100
    mul     x9, x9, x11
    ldr     x10, [x22, #232]
    udiv    x1, x9, x10
    cmp     x1, #100
    csel    x1, x11, x1, gt
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_cp
    bl      fmt_str
    b       .Lt0_bs_cyc
.Lt0_bs_mah:
    adr     x1, .Ls_sp_mah
    bl      fmt_str
.Lt0_bs_cyc:
    mov     x10, sp
    cmp     x0, x10
    beq     .Lt0_bs_cgo
    adr     x1, .Ls_dot_sp
    bl      fmt_str
.Lt0_bs_cgo:
    adr     x1, .Ls_cycles_sp
    bl      fmt_str_tr
    ldr     x9, [x22, #240]             // cycleCount
    cmp     x9, #0
    blt     .Lt0_bs_cnd
    mov     x1, x9
    mov     w2, #0
    bl      fmt_int
    b       .Lt0_bs_dr
.Lt0_bs_cnd:
    adr     x1, .Ls_nd
    bl      fmt_str_tr
.Lt0_bs_dr:
    mov     w0, #72
    add     w1, w28, #58
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    add     w20, w20, w27
    add     w20, w20, #72

    // Restore col 0 & take max(leftEndY, rightEndY) in wide 2-column mode
    adrp    x12, g_wide_mode
    ldr     w12, [x12, :lo12:g_wide_mode]
    cbz     w12, .Lt0_mscr_calc
    mov     w0, #0
    bl      ui_set_col
    ldr     w9, [x29, #88]              // leftEndY (+72 bottom padding)
    add     w9, w9, #44
    cmp     w9, w20
    csel    w20, w9, w20, gt
.Lt0_mscr_calc:
    // Update maxScroll for Tab 0
    sub     w9, w20, w21
    ldr     w10, [x19, #12]
    adrp    x11, g_top_in
    ldr     w11, [x11, :lo12:g_top_in]
    sub     w10, w10, w11
    mov     w11, #274
    mov     w13, #132
    cmp     w12, #0
    csel    w11, w13, w11, ne
    sub     w10, w10, w11
    adrp    x11, g_bot_in
    ldr     w11, [x11, :lo12:g_bot_in]
    sub     w10, w10, w11
    sub     w9, w9, w10
    cmp     w9, #0
    csel    w9, wzr, w9, lt
    adrp    x10, g_max_scr_t0
    str     w9, [x10, :lo12:g_max_scr_t0]

    add     sp, sp, #256
    ldp     x28, xzr, [sp, #80]
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret

// Helper: append x1 to end of null-terminated buffer x0
.Ls_append_end:
    ldrb    w9, [x0]
    cbz     w9, .Ls_app_go
    add     x0, x0, #1
    b       .Ls_append_end
.Ls_app_go:
    b       fmt_str
.size render_tab0, .-render_tab0

// ============================================================================
// Helper: draw_soc_stage(x19=ctx, w0=srcX, w1=srcY, w2=socY, x22=&g_tel, x23=flags)
// Draws the dedicated SoC CPU / GPU block DOWNSTREAM of Buck CPU (or PMIC V_SYS)
// with live CPU load %, CPU peak freq (GHz/MHz), GPU load %, GPU freq (MHz) & die temps!
// ============================================================================
.type draw_soc_stage, %function
draw_soc_stage:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x24, x25, [sp, #32]
    sub     sp, sp, #192

    mov     w20, w0                     // srcX
    mov     w21, w1                     // srcY
    mov     w24, w2                     // socY

    // Feed wire from Buck CPU (srcX, srcY) -> SoC CPU/GPU top center (540, socY)
    cmp     w20, #540
    beq     .Lsoc_wire_str
    mov     w0, w20
    mov     w1, w21
    add     w2, w21, #20
    mov     w3, #540
    mov     w4, w24
    ldr     w5, =C_AMB
    mov     w6, #1
    bl      ui_flow_bus
    b       .Lsoc_box
.Lsoc_wire_str:
    mov     w0, #540
    mov     w1, w21
    mov     w2, #540
    mov     w3, w24
    ldr     w4, =C_AMB
    mov     w5, #1
    bl      ui_flow_wire

.Lsoc_box:
    // Full-width sleek SoC CPU / GPU box (x=76, socY, w=928, h=142, r=26, Violet tint)
    mov     w0, #76
    mov     w1, w24
    mov     w2, #928
    mov     w3, #142
    mov     w4, #26
    ldr     w5, =C_VIO
    bl      ui_tint_box

    // Line 1: "SoC CPU / GPU • Tiger T618 (UMS512-AC)"
    mov     x0, sp
    adr     x1, .Ls_soc_hdr_pfx
    bl      fmt_str
    mov     w0, #11                     // soc model
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    bl      .Ls_append_end
    mov     w0, #540
    add     w1, w24, #14
    mov     x2, sp
    ldr     w3, =C_VIO
    mov     w4, #5
    mov     w5, #1
    bl      ui_text

    // Line 2: "CPU 12% • 961 MHz   |   GPU ~0% • 384 MHz"
    mov     x0, sp
    adr     x1, .Ls_cpu_sp
    bl      fmt_str
    tst     x23, #0x4000000             // cpuLoadMeasured (bit 26)?
    bne     .Lsoc_cpu_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lsoc_cpu_nt:
    ldr     x1, [x22, #320]             // tel[40] = cpuLoadPct
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    ldr     x9, [x22, #384]             // tel[48] = cpuCurMhz
    cmp     x9, #100
    blt     .Lsoc_l2_gpu
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x9, [x22, #384]
    cmp     x9, #1000
    blt     .Lsoc_cpu_mhz
    // Format GHz (2 decimals: (mhz + 5) / 10)
    add     x1, x9, #5
    mov     x10, #10
    sdiv    x1, x1, x10
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_sp_ghz
    bl      fmt_str
    b       .Lsoc_l2_gpu
.Lsoc_cpu_mhz:
    mov     x1, x9
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_sp_mhz
    bl      fmt_str

.Lsoc_l2_gpu:
    ldr     x9, [x22, #392]             // tel[49] = gpuCurMhz
    ldr     x10, [x22, #400]            // tel[50] = gpuLoadPct
    cmp     x9, #10
    bge     .Lsoc_gpu_show
    cmp     x10, #0
    blt     .Lsoc_l2_dr
.Lsoc_gpu_show:
    adr     x1, .Ls_pipe_gpu
    bl      fmt_str
    ldr     x10, [x22, #400]
    cmp     x10, #0
    blt     .Lsoc_gpu_frq
    tst     x23, #0x2000000             // gpuLoadEstimated (bit 25)?
    beq     .Lsoc_gpu_nt
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lsoc_gpu_nt:
    mov     x1, x10
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    ldr     x9, [x22, #392]
    cmp     x9, #10
    blt     .Lsoc_l2_dr
    adr     x1, .Ls_dot_sp
    bl      fmt_str
.Lsoc_gpu_frq:
    ldr     x9, [x22, #392]
    cmp     x9, #10
    blt     .Lsoc_l2_dr
    mov     x1, x9
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_sp_mhz
    bl      fmt_str
.Lsoc_l2_dr:
    mov     w0, #540
    add     w1, w24, #50
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    // Line 3: "CPU ~867 mW • GPU ~215 mW • CPU 46°C • GPU 41°C"
    mov     x0, sp
    adr     x1, .Ls_cpu_tsp
    bl      fmt_str
    // Delivered SoC CPU power = cpuMw * cpuBuckEffPct / 100
    ldr     x9, [x22, #264]             // cpuMw
    ldr     x10, [x22, #408]            // cpuBuckEffPct
    cmp     x10, #50
    mov     x11, #90
    csel    x10, x11, x10, lt
    mul     x9, x9, x10
    mov     x11, #100
    udiv    x1, x9, x11
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_sp_mw
    bl      fmt_str

    ldr     x9, [x22, #336]             // tempCpuC*10
    mov     x10, #-9000
    cmp     x9, x10
    ble     .Lsoc_l3_gtmp
    adr     x1, .Ls_dot_cpu
    bl      fmt_str
    ldr     x9, [x22, #336]
    add     x9, x9, #5
    mov     x10, #10
    sdiv    x1, x9, x10
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_degc
    bl      fmt_str
.Lsoc_l3_gtmp:
    ldr     x9, [x22, #344]             // tel[43] = tempGpuC*10
    mov     x10, #-9000
    cmp     x9, x10
    ble     .Lsoc_l3_dr
    adr     x1, .Ls_dot_gpu
    bl      fmt_str
    ldr     x9, [x22, #344]
    add     x9, x9, #5
    mov     x10, #10
    sdiv    x1, x9, x10
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_degc
    bl      fmt_str
.Lsoc_l3_dr:
    mov     w0, #540
    add     w1, w24, #96
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    add     sp, sp, #192
    ldp     x24, x25, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size draw_soc_stage, .-draw_soc_stage

// Helper: append battery temperature "XX.X°C"
.type fmt_bat_temp, %function
fmt_bat_temp:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    ldr     x1, [x22, #184]
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc
    ldp     x29, x30, [sp], #16
    b       fmt_str
.size fmt_bat_temp, .-fmt_bat_temp

// Helper: append " • η ~XX%" for Main PMIC (V_SYS -> internal SMPS/LDO rails)
.type fmt_main_pmic_eta, %function
fmt_main_pmic_eta:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    adr     x1, .Ls_mw_eta_t + 3        // " • η ~" (tail of " mW • η ~")
    bl      fmt_str
    ldr     x9, [x22, #128]             // pSysMw
    mov     w1, #83
    mov     w10, #86
    cmp     x9, #400
    csel    w1, w10, w1, ge
    mov     w10, #89
    cmp     x9, #900
    csel    w1, w10, w1, ge
    mov     w10, #90
    cmp     x9, #2500
    csel    w1, w10, w1, ge
    mov     w10, #87
    cmp     x9, #4096
    csel    w1, w10, w1, gt
    ldr     x9, [x22, #216]             // vSysUv
    cmp     x9, #1037, lsl #12          // ~4.25 V (4,247,552 uV)
    cset    w10, gt
    sub     w1, w1, w10
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strh    w9, [x0], #1
    ldp     x29, x30, [sp], #16
    ret
.size fmt_main_pmic_eta, .-fmt_main_pmic_eta

// ============================================================================
// Read-Only Strings & Float Constants
// ============================================================================
.section .rodata
.align 4
.Lf_001:        .float 0.001
.Lf_016:        .float 0.10
.Lf_255_u:      .float 255.0

.Ls_reborne:    .asciz "REBORNE"
.Ls_sub_def:    .asciz "ARM64-ASM • v1.0.0"
.Ls_notif:      .asciz "NOTIF"
.Ls_adb:        .asciz "ADB"
.Ls_tab0:       .asciz "Charge & Flux", "Charge & Flow"
.Ls_tab1:       .asciz "Conso & Historique", "Usage & History"
.Ls_flux_compact:.asciz "FLUX D'ÉNERGIE & RENDEMENT EN DIRECT", "LIVE POWER FLOW & EFFICIENCY"
.Ls_flux_detail:.asciz "FLUX D'ÉNERGIE & ROUTAGE", "POWER FLOW & ROUTING"
.Ls_det_off:    .asciz "DÉTAIL", "DETAIL"
.Ls_det_on:     .asciz "DÉTAIL ON", "DETAIL ON"
.Ls_pmic_eta:   .asciz "PMIC η"
.Ls_dash:       .asciz "--"
.Ls_dash_v:     .asciz "-- V"
.Ls_dash_mo:    .asciz "-- mΩ"
.Ls_entree:     .asciz "ENTRÉE", "INPUT"
.Ls_qi_in:      .asciz "SANS-FIL", "WIRELESS"
.Ls_conso_act:  .asciz "conso active", "active draw"
.Ls_dot_neg:    .asciz " • -"
.Ls_dot_tneg:   .asciz " • ~-"
.Ls_actif_caps: .asciz "ACTIF", "ACTIVE"
.Ls_buck_w:     .asciz "Buck", "Buck"
.Ls_bypass_w:   .asciz "Bypass", "Bypass"
.Ls_veille_w:   .asciz "Veille", "Standby"
.Ls_veille_dc:  .asciz "Convertisseur en veille", "Converter in standby"
.Ls_rail_vsys_s:.asciz "Rail V_SYS", "V_SYS Rail"
.Ls_cond_short: .asciz "Condens. 2:1", "Switched Cap 2:1"
.Ls_bat_sp:     .asciz "Bat "
.Ls_sys_dot:    .asciz " • Sys "
.Ls_pert_dot:   .asciz " • Pertes ", " • Loss "
.Ls_bat_to_sys: .asciz "Batterie → Système ", "Battery → System "
.Ls_in_sp:      .asciz "In "
.Ls_sys_sp:     .asciz "Sys "
.Ls_debr:       .asciz "Débranché", "Unplugged"
.Ls_batterie:   .asciz "BATTERIE", "BATTERY"
.Ls_systeme:    .asciz "SYSTÈME", "SYSTEM"
.Ls_estime:     .asciz "estimé", "estimated"
.Ls_mesure:     .asciz "mesuré", "measured"
.Ls_pct_dot:    .asciz "% • "
.Ls_port_usbc:  .asciz "PORT USB-C • ", "USB-C PORT • "
.Ls_port_usbc_s:.asciz "PORT USB-C", "USB-C PORT"
.Ls_bob_qi:     .asciz "BOBINE QI SANS-FIL • ", "WIRELESS QI COIL • "
.Ls_bob_qi_s:   .asciz "BOBINE QI SANS-FIL", "WIRELESS QI COIL"
.Ls_qi_rtx_s:   .asciz "QI INVERSÉ (TX)", "REVERSE QI (TX)"
.Ls_qi_rtx_pfx: .asciz "QI INVERSÉ (TX) • ", "REVERSE QI (TX) • "
.Ls_rtx_pret:   .asciz "PRÊT (TX)", "READY (TX)"
.Ls_rtx_boost:  .asciz "BOOST TX", "TX BOOST"
.Ls_qitx_dot:   .asciz " • Qi TX "
.Ls_v_dot:      .asciz "V • "
.Ls_dot_sp:     .asciz " • "
.Ls_ri_dot:     .asciz " • Ri "
.Ls_mohm:       .asciz "mΩ"
.Ls_sp_mohm:    .asciz " mΩ"
.Ls_pmic_buck:  .asciz "PMIC BUCK-BOOST"
.Ls_eta_sp:     .asciz "η "
.Ls_degc:       .asciz "°C"
.Ls_degc_dot:   .asciz "°C • "
.Ls_reg_buck:   .asciz "Régulation Buck", "Buck Regulation"
.Ls_bypass_vsys:.asciz "Mode Bypass V_SYS", "V_SYS Bypass Mode"
.Ls_pompe_21:   .asciz "POMPE CHARGE 2:1", "2:1 CHARGE PUMP"
.Ls_fast_ic_hdr:.asciz "CHARGE RAPIDE (HV)", "FAST CHARGE (HV)"
.Ls_en_veille:  .asciz "EN VEILLE", "STANDBY"
.Ls_actif_21:   .asciz "ACTIF (2:1)", "ACTIVE (2:1)"
.Ls_actif_hv:   .asciz "ACTIF (HV)", "ACTIVE (HV)"
.Ls_cond_21:    .asciz "Condensateurs 2:1", "2:1 Switched Cap"
.Ls_neg_hv:     .asciz "Négociation HV (AFC)", "HV Negotiation (AFC)"
.Ls_buck_cpu_hdr:.asciz "BUCK CPU (DVFS)", "CPU BUCK (DVFS)"
.Ls_boost_disp_hdr:.asciz "BOOST ÉCRAN / LED", "DISPLAY / LED BOOST"
.Ls_pmic_vsys_hdr:.asciz "PMIC PRINCIPAL (V_SYS)", "MAIN PMIC (V_SYS)"
.Ls_dist_vsys:  .asciz "Distribution V_SYS", "V_SYS Distribution"
.Ls_mw_eta_t:   .asciz " mW • η ~"
.Ls_mw_lum:     .asciz " mW • Lum. ", " mW • Bri. "
.Ls_mw_lum_t:   .asciz " mW • ~Lum. ", " mW • ~Bri. "
.Ls_soc_hdr_pfx:.asciz "SoC CPU / GPU • "
.Ls_cpu_sp:     .asciz "CPU "
.Ls_cpu_tsp:    .asciz "CPU ~"
.Ls_sp_mw:      .asciz " mW"
.Ls_sp_ghz:     .asciz " GHz"
.Ls_sp_mhz:     .asciz " MHz"
.Ls_pipe_gpu:   .asciz "  |  GPU "
.Ls_dot_cpu:    .asciz " • CPU "
.Ls_dot_gpu:    .asciz " • GPU "
.Ls_fet_ferme:  .asciz "BATT-FET • FERMÉ", "BATT-FET • CLOSED"
.Ls_fet_iso:    .asciz "BATT-FET • ISOLÉ", "BATT-FET • ISOLATED"
.Ls_rail_vsys:  .asciz "RAIL SYSTÈME (V_SYS)", "SYSTEM RAIL (V_SYS)"
.Ls_fg_bat:     .asciz "FUEL GAUGE • BATTERIE", "FUEL GAUGE • BATTERY"
.Ls_isolee_pfx: .asciz "ISOLÉE (", "ISOLATED ("
.Ls_rt_buck:    .asciz "Routage : USB → Buck → V_SYS + BATT-FET → Bat", "Routing: USB → Buck → V_SYS + BATT-FET → Bat"
.Ls_rt_qi_buck: .asciz "Routage : Bobine Qi → Buck → V_SYS + BATT-FET → Bat", "Routing: Qi Coil → Buck → V_SYS + BATT-FET → Bat"
.Ls_rt_bypass:  .asciz "Routage : USB → Buck → V_SYS  |  BATT-FET ouvert (bat. isolée)", "Routing: USB → Buck → V_SYS  |  BATT-FET open (bat. isolated)"
.Ls_rt_qi_byp:  .asciz "Routage : Bobine Qi → Buck → V_SYS  |  BATT-FET ouvert", "Routing: Qi Coil → Buck → V_SYS  |  BATT-FET open"
.Ls_rt_deficit: .asciz "Routage : USB → Buck + Appoint Batterie → Rail V_SYS", "Routing: USB → Buck + Battery Assist → V_SYS Rail"
.Ls_rt_pps:     .asciz "Routage : USB → Pompe 2:1 (Direct PPS) → Bat + Buck → V_SYS", "Routing: USB → 2:1 Pump (Direct PPS) → Bat + Buck → V_SYS"
.Ls_rt_bat:     .asciz "Routage : Batterie → BATT-FET → Rail V_SYS (sur batterie)", "Routing: Battery → BATT-FET → V_SYS Rail (on battery)"
.Ls_rt_rtx:     .asciz "Routage : Batterie → V_SYS + Boost → Bobine Qi (TX)", "Routing: Battery → V_SYS + Boost → Qi Coil (TX)"
.Ls_rt_usb_rtx: .asciz "Routage : USB → Buck → V_SYS + Bat + Qi TX (Inversé)", "Routing: USB → Buck → V_SYS + Bat + Qi TX (Reverse)"
.Ls_thr_hdr:    .asciz "CHARGE BRIDÉE PAR LE CHARGEUR (-", "CHARGING THROTTLED BY CHARGER (-"
.Ls_pct_cp:     .asciz "%)"
.Ls_ent_hdr:    .asciz "ENTRÉE (BORNE)", "INPUT (CHARGER)"
.Ls_sor_hdr:    .asciz "SORTIE (BATTERIE)", "OUTPUT (BATTERY)"
.Ls_tension:    .asciz "Tension", "Voltage"
.Ls_courant:    .asciz "Courant", "Current"
.Ls_puissance:  .asciz "Puissance", "Power"
.Ls_rint:       .asciz "Résistance int.", "Internal res."
.Ls_sp_v:       .asciz " V"
.Ls_sp_w:       .asciz " W"
.Ls_sp_ma:      .asciz " mA"
.Ls_sp_a:       .asciz " A"
.Ls_ma:         .asciz "mA"
.Ls_max_sp:     .asciz "Max "
.Ls_v_reel:     .asciz " V (VBUS réel)", " V (live VBUS)"
.Ls_v_est:      .asciz " V (estimé)", " V (estimated)"
.Ls_v_nom_est:  .asciz "Nominal (VBUS estimé)", "Nominal (VBUS est.)"
.Ls_v_live_only:.asciz "VBUS réel", "Live VBUS"
.Ls_i_mes_vbus: .asciz "Mesuré VBUS", "Measured VBUS"
.Ls_i_est_eta:  .asciz "Estimé (Bat+Sys / η)", "Estimated (Bat+Sys / η)"
.Ls_aucune_src: .asciz "Aucune source", "No source"
.Ls_aicl_pfx:   .asciz "⚠ AICL "
.Ls_ma_slash:   .asciz "mA / "
.Ls_p_borne:    .asciz "Puissance borne", "Charger input power"
.Ls_p_est:      .asciz "Estimée (sans VBUS)", "Estimated (no VBUS)"
.Ls_p_est_i:    .asciz "Estimée (sans I_VBUS)", "Estimated (no I_VBUS)"
.Ls_cable_borne:.asciz "Câble+borne (ΔV/ΔI)", "Cable+charger (ΔV/ΔI)"
.Ls_ocv_sp:     .asciz "OCV "
.Ls_moy_sp:     .asciz "Moy ", "Avg "
.Ls_pcth:       .asciz "%/h"
.Ls_cell_fg:    .asciz "Cellule (Fuel Gauge)", "Cell (Fuel Gauge)"
.Ls_conso_hdr:  .asciz "CONSO SYSTÈME & RENDEMENT DE CONVERSION", "SYSTEM DRAW & CONVERSION EFFICIENCY"
.Ls_ptel:       .asciz "PUISSANCE UTILISÉE (TEL)", "PHONE POWER DRAW"
.Ls_sbat:       .asciz "SORTIE BATTERIE", "BATTERY DRAIN"
.Ls_mes_mat:    .asciz "Mesuré matériel", "Hardware measured"
.Ls_est_in_bat: .asciz "Estimé (In·η − Bat)", "Estimated (In·η − Bat)"
.Ls_0_sort:     .asciz "0 sortant (en recharge)", "0 drain (charging)"
.Ls_drain_bat:  .asciz "Drain actif batterie", "Active battery drain"
.Ls_rpmic:      .asciz "RENDEMENT PMIC", "PMIC EFFICIENCY"
.Ls_rglob:      .asciz "RENDEMENT GLOBAL", "OVERALL EFFICIENCY"
.Ls_pertes:     .asciz "PERTES CONV.", "CONV. LOSSES"
.Ls_live_ch:    .asciz "HISTORIQUE PUISSANCE (90s)", "LIVE POWER HISTORY (90s)"
.Ls_proto_hdr:  .asciz "PROTOCOLES NÉGOCIÉS", "NEGOTIATED PROTOCOLS"
.Ls_prof_neg:   .asciz "Profil négocié : ", "Negotiated profile: "
.Ls_v_mul:      .asciz " V × "
.Ls_a_eq:       .asciz " A = "
.Ls_w_max:      .asciz " W max"
.Ls_chips_hdr:  .asciz "PUCES MATÉRIELLES & BATTERIE", "HARDWARE CHIPS & BATTERY"
.Ls_cap_sp:     .asciz "Capacité : ", "Capacity: "
.Ls_slash_sp:   .asciz " / "
.Ls_mah_sante:  .asciz " mAh (Santé ", " mAh (Health "
.Ls_sp_mah:     .asciz " mAh"
.Ls_cycles_sp:  .asciz "Cycles : ", "Cycles: "
.Ls_nd:         .asciz "N/D", "N/A"

// ============================================================================
// Shared .bss State (hidden for internal PC-relative access across .o files)
// ============================================================================
.bss
.align 4
.global g_win, g_scr_w, g_scr_h, g_buf_w, g_buf_h, g_wide_mode, g_top_in, g_bot_in
.global g_prefs_flags, g_ov_alpha, g_poll_ms, g_phase_milli
.global g_scroll_t0, g_scroll_t1, g_max_scr_t0, g_max_scr_t1
.global g_has_tel, g_tel, g_str, g_str_off
.global g_h_start, g_h_end, g_h_cnt, g_h_bytes, g_h_range, g_h_mode, g_h_flat
.global g_c_flags, g_c_total, g_c_scnt, g_c_acnt, g_c_vals, g_c_lbl, g_c_loff
.hidden g_win, g_scr_w, g_scr_h, g_buf_w, g_buf_h, g_wide_mode, g_top_in, g_bot_in
.hidden g_prefs_flags, g_ov_alpha, g_poll_ms, g_phase_milli
.hidden g_scroll_t0, g_scroll_t1, g_max_scr_t0, g_max_scr_t1
.hidden g_has_tel, g_tel, g_str, g_str_off
.hidden g_h_start, g_h_end, g_h_cnt, g_h_bytes, g_h_range, g_h_mode, g_h_flat
.hidden g_c_flags, g_c_total, g_c_scnt, g_c_acnt, g_c_vals, g_c_lbl, g_c_loff

g_win:          .skip 8
g_scr_w:        .skip 4
g_scr_h:        .skip 4
g_buf_w:        .skip 4
g_buf_h:        .skip 4
g_wide_mode:    .skip 4
g_top_in:       .skip 4
g_bot_in:       .skip 4
g_prefs_flags:  .skip 4
g_ov_alpha:     .skip 4
g_poll_ms:      .skip 4
g_phase_milli:  .skip 4

g_scroll_t0:    .skip 4
g_scroll_t1:    .skip 4
g_max_scr_t0:   .skip 4
g_max_scr_t1:   .skip 4

g_t_down:       .skip 4
g_t_drag:       .skip 4
g_t_slider:     .skip 4
g_t_sx:         .skip 4
g_t_sy:         .skip 4
g_t_ly:         .skip 4
g_vel_y:        .skip 4
g_sl_x:         .skip 4
g_sl_w:         .skip 4

g_hit_cnt:      .skip 4
g_hits:         .skip 1280              // 64 * 20 bytes

g_has_tel:      .skip 4
.align 3
g_tel:          .skip 464               // 58 * 8 bytes
g_str_off:      .skip 96                // 24 * 4 bytes
g_str:          .skip 2048

g_ch_head:      .skip 4
g_ch_cnt:       .skip 4
g_ch_in:        .skip 360
g_ch_bat:       .skip 360
g_ch_sys:       .skip 360

g_h_start:      .skip 4
g_h_end:        .skip 4
g_h_cnt:        .skip 4
g_h_bytes:      .skip 4
g_h_range:      .skip 4
g_h_mode:       .skip 4
g_h_flat:       .skip 11520             // 240 * 12 * 4 bytes

g_c_flags:      .skip 4
g_c_total:      .skip 4
g_c_scnt:       .skip 4
g_c_acnt:       .skip 4
g_c_vals:       .skip 192
g_c_loff:       .skip 112
g_c_lbl:        .skip 1536

.section .note.GNU-stack,"",%progbits
