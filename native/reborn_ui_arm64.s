// Reborne Pure-ASM Native UI Engine — Core, Lifecycle, Touch, Header & Tab 0 (AArch64)
// Direct ANativeWindow RGBA_8888 rendering, zero Java Views, zero Skia, zero EGL/GL!
//
// Exports:
//   Java_com_reborn_power_NativeCore_nativeUiSetSurface
//   Java_com_reborn_power_NativeCore_nativeUiSetPrefs
//   Java_com_reborn_power_NativeCore_nativeUiUpdateTelemetry
//   Java_com_reborn_power_NativeCore_nativeUiUpdateHistory
//   Java_com_reborn_power_NativeCore_nativeUiUpdateConso
//   Java_com_reborn_power_NativeCore_nativeUiRender
//   Java_com_reborn_power_NativeCore_nativeUiTouch

.text
.align 4

// Color constants (ABGR8888 little-endian)
.equ C_BG_DARK,    0xFF130B07
.equ C_BG_AMOLED,  0xFF000000
.equ C_CARD_DARK,  0xFF261710
.equ C_CARD_AMOL,  0xFF000000
.equ C_IN_DARK,    0xFF1E110B
.equ C_IN_AMOL,    0xFF0B0705
.equ C_BRD_DARK,   0xFF442D1E
.equ C_BRD_AMOL,   0xFF36241A
.equ C_TRACK,      0xFF3B291E
.equ C_ZERO,       0xFF554133
.equ C_TXT,        0xFFF9F5F1
.equ C_SUB,        0xFFB8A394
.equ C_DIM,        0xFF8B7464
.equ C_CYAN,       0xFFFFE500
.equ C_EMR,        0xFF81B910
.equ C_AMB,        0xFF0B9EF5
.equ C_COR,        0xFF5E3FF4
.equ C_VIO,        0xFFF65C8B
.equ C_LIME,       0xFF16CC84
.equ C_BLUE,       0xFFF6823B
.equ C_PINK,       0xFF9948EC

// ============================================================================
// Helper: ui_pill(x19=ctx, w0=x, w1=y, w2=w, w3=h, x4=str, w5=accent, w6=actionId)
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
    ldr     w9, =0x28000000
    orr     w5, w5, w9                  // fill alpha 40 (preserves RGB!)
    ldr     w9, =0x88000000
    orr     w6, w6, w9                  // stroke alpha 136 (preserves RGB!)
    lsr     w4, w23, #1                 // radius = h / 2
    bl      ui_rrect

    // Centered bold text (scale=2, height=14px)
    add     w0, w20, w22, lsr #1
    sub     w9, w23, #14
    add     w1, w21, w9, lsr #1
    mov     x2, x24
    mov     w3, w25
    mov     w4, #0x12                   // scale=2 + bold
    mov     w5, #1                      // center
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
// Draws themed card (Dark Obsidian or Pure AMOLED).
// ============================================================================
.global ui_card
.type ui_card, %function
ui_card:
    adrp    x9, g_prefs_flags
    ldr     w9, [x9, :lo12:g_prefs_flags]
    tst     w9, #1                      // amoled bit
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
    mov     w4, #18                     // corner radius 18px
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
    mov     w4, #12
    b       ui_rrect
.size ui_inner_box, .-ui_inner_box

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
// Formats >=10W as "14.2 W", <10W as "4.85 W"
// ============================================================================
.global fmt_watts
.type fmt_watts, %function
fmt_watts:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    mov     w3, w2                      // forcePlus
    cmp     x1, #0
    cneg    x9, x1, lt                  // abs(mw)
    mov     x10, #10000
    cmp     x9, x10
    bge     .Lfw_1d
    // 2 decimals: (mw +/- 5) / 10
    mov     x11, #5
    cmp     x1, #0
    csneg   x11, x11, x11, ge
    add     x1, x1, x11
    mov     x10, #10
    sdiv    x1, x1, x10
    mov     w2, #2
    bl      fmt_dec
    b       .Lfw_sfx
.Lfw_1d:
    mov     x11, #50
    cmp     x1, #0
    csneg   x11, x11, x11, ge
    add     x1, x1, x11
    mov     x10, #100
    sdiv    x1, x1, x10
    mov     w2, #1
    bl      fmt_dec
.Lfw_sfx:
    adr     x1, .Ls_sp_w
    bl      fmt_str
    ldp     x29, x30, [sp], #16
    ret
.size fmt_watts, .-fmt_watts

// ============================================================================
// Helper: fmt_curr(x0=dst, x1=ua_signed, w2=forcePlus) -> x0=endPtr
// Formats >=1A as "1.85 A", <1A as "650 mA"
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
// flags: bit0=active, bit1=reverse, bit2=bezier
// Draws wire + glowing animated particles at g_phase_milli!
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

    mov     w20, w0                     // x1
    mov     w21, w1                     // y1
    mov     w22, w2                     // x2
    mov     w23, w3                     // y2
    mov     w24, w4                     // color
    mov     w25, w5                     // flags

    and     w10, w24, #0x00FFFFFF
    mov     w11, w10
    ldr     w9, =0x66000000
    orr     w10, w10, w9
    ldr     w9, =0x24000000
    orr     w11, w11, w9
    tst     w25, #1
    csel    w26, w10, w11, ne           // wire color

    tst     w25, #4                     // bezier?
    bne     .Lfw_bez_wire
    // Straight wire
    mov     w0, w20
    mov     w1, w21
    mov     w2, w22
    mov     w3, w23
    mov     w4, w26
    mov     w5, #3
    bl      ui_line
    b       .Lfw_particles

.Lfw_bez_wire:
    // Draw cubic Bezier wire in 16 linear segments
    add     w9, w20, w22
    asr     w9, w9, #1                  // mx
    scvtf   s20, w20                    // fx1
    scvtf   s21, w21                    // fy1
    scvtf   s22, w22                    // fx2
    scvtf   s23, w23                    // fy2
    scvtf   s24, w9                     // fmx
    mov     w27, #0                     // step 0..15
    mov     w9, w20                     // prevX
    mov     w10, w21                    // prevY
    fmov    s25, w9
    fmov    s26, w10
.Lfw_bseg:
    add     w27, w27, #1
    cmp     w27, #16
    bgt     .Lfw_particles
    scvtf   s0, w27
    fmov    s1, #16.0
    fdiv    s0, s0, s1                  // t
    fmov    s1, #1.0
    fsub    s2, s1, s0                  // u
    fmul    s3, s2, s2                  // u^2
    fmul    s4, s0, s0                  // t^2
    fmul    s5, s3, s2                  // u^3
    fmul    s6, s4, s0                  // t^3
    fmov    s7, #3.0
    fmul    s8, s7, s3
    fmul    s8, s8, s0                  // 3u^2t
    fmul    s9, s7, s2
    fmul    s9, s9, s4                  // 3ut^2
    fadd    s10, s8, s9
    fmul    s11, s5, s20
    fmadd   s11, s10, s24, s11
    fmadd   s11, s6, s22, s11
    fcvtns  w2, s11                     // nx
    fadd    s10, s5, s8
    fadd    s11, s9, s6
    fmul    s10, s10, s21
    fmadd   s10, s11, s23, s10
    fcvtns  w3, s10                     // ny

    fmov    w0, s25
    fmov    w1, s26
    fmov    s25, w2
    fmov    s26, w3
    mov     w4, w26
    mov     w5, #3
    bl      ui_line
    b       .Lfw_bseg

.Lfw_particles:
    tst     w25, #1                     // active?
    beq     .Lfw_done
    // Compute wire length -> particle count 1..4
    sub     w9, w22, w20
    sub     w10, w23, w21
    mul     w9, w9, w9
    madd    w9, w10, w10, w9
    ucvtf   s0, w9
    fsqrt   s0, s0
    fcvtns  w9, s0                      // length px
    cmp     w9, #12
    blt     .Lfw_done
    mov     w10, #48
    udiv    w26, w9, w10
    cmp     w26, #1
    mov     w10, #1
    csel    w26, w10, w26, lt
    cmp     w26, #4
    mov     w10, #4
    csel    w26, w10, w26, gt           // count 1..4

    adrp    x9, g_phase_milli
    ldr     w9, [x9, :lo12:g_phase_milli]
    scvtf   s27, w9
    ldr     s0, .Lf_001
    fmul    s27, s27, s0                // phase 0..1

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
    fadd    s0, s0, s27                 // t
    fmov    s1, #1.0
    fcmp    s0, s1
    blt     .Lfw_tok
    fsub    s0, s0, s1
.Lfw_tok:
    tst     w25, #2                     // reverse?
    beq     .Lfw_no_rev
    fsub    s0, s1, s0
.Lfw_no_rev:
    tst     w25, #4                     // bezier?
    bne     .Lfw_pbez
    fsub    s2, s22, s20
    fmadd   s11, s2, s0, s20
    fsub    s2, s23, s21
    fmadd   s10, s2, s0, s21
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
    fadd    s10, s5, s8
    fadd    s12, s9, s6
    fmul    s10, s10, s21
    fmadd   s10, s12, s23, s10
.Lfw_pdraw:
    fcvtns  w0, s11
    fcvtns  w1, s10
    fmov    s25, w0
    fmov    s26, w1
    // Glow circle r=7 alpha=0x48
    and     w3, w24, #0x00FFFFFF
    ldr     w9, =0x48000000
    orr     w3, w3, w9
    mov     w2, #7
    bl      ui_circle
    // Core dot r=4 opaque
    fmov    w0, s25
    fmov    w1, s26
    mov     w2, #4
    mov     w3, w24
    bl      ui_circle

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
// JNI 1: void nativeUiSetSurface(Surface, int screenW, int screenH, int topPx, int botPx)
// Args: x0=env, x1=cls, x2=surface, w3=screenW, w4=screenH, w5=topPx, w6=botPx
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeUiSetSurface
.type Java_com_reborn_power_NativeCore_nativeUiSetSurface, %function
Java_com_reborn_power_NativeCore_nativeUiSetSurface:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]

    mov     x19, x0                     // env
    mov     x20, x2                     // surface
    mov     w21, w3                     // screenW
    mov     w22, w4                     // screenH
    mov     w23, w5                     // topPx
    mov     w24, w6                     // botPx

    // Release existing ANativeWindow if any
    adrp    x9, g_win
    ldr     x0, [x9, :lo12:g_win]
    cbz     x0, .Lss_new
    str     xzr, [x9, :lo12:g_win]
    bl      ANativeWindow_release

.Lss_new:
    cbz     x20, .Lss_ret
    mov     x0, x19
    mov     x1, x20
    bl      ANativeWindow_fromSurface
    cbz     x0, .Lss_ret
    adrp    x9, g_win
    str     x0, [x9, :lo12:g_win]

    // Compute logical 640 x H matching screen aspect ratio
    cmp     w21, #100
    mov     w10, #1080
    csel    w21, w10, w21, lt
    cmp     w22, #100
    mov     w10, #2340
    csel    w22, w10, w22, lt

    mov     w1, #640                    // bufW = 640
    mul     w2, w22, w1
    udiv    w2, w2, w21                 // bufH = screenH * 640 / screenW
    cmp     w2, #800
    mov     w10, #800
    csel    w2, w10, w2, lt
    cmp     w2, #1600
    mov     w10, #1600
    csel    w2, w10, w2, gt

    adrp    x9, g_w
    str     w1, [x9, :lo12:g_w]
    adrp    x9, g_h
    str     w2, [x9, :lo12:g_h]
    adrp    x9, g_scr_w
    str     w21, [x9, :lo12:g_scr_w]
    adrp    x9, g_scr_h
    str     w22, [x9, :lo12:g_scr_h]

    mul     w10, w23, w1
    udiv    w10, w10, w21
    cmp     w10, #12
    mov     w11, #12
    csel    w10, w11, w10, lt
    adrp    x9, g_top_in
    str     w10, [x9, :lo12:g_top_in]

    mul     w10, w24, w1
    udiv    w10, w10, w21
    cmp     w10, #16
    mov     w11, #16
    csel    w10, w11, w10, lt
    adrp    x9, g_bot_in
    str     w10, [x9, :lo12:g_bot_in]

    // ANativeWindow_setBuffersGeometry(win, 640, bufH, WINDOW_FORMAT_RGBA_8888=1)
    mov     w3, #1
    bl      ANativeWindow_setBuffersGeometry

.Lss_ret:
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret
.size Java_com_reborn_power_NativeCore_nativeUiSetSurface, .-Java_com_reborn_power_NativeCore_nativeUiSetSurface

// ============================================================================
// JNI 2: void nativeUiSetPrefs(int flags, int overlayAlpha, int pollMs)
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeUiSetPrefs
.type Java_com_reborn_power_NativeCore_nativeUiSetPrefs, %function
Java_com_reborn_power_NativeCore_nativeUiSetPrefs:
    adrp    x9, g_prefs_flags
    str     w2, [x9, :lo12:g_prefs_flags]
    adrp    x9, g_ov_alpha
    str     w3, [x9, :lo12:g_ov_alpha]
    adrp    x9, g_poll_ms
    str     w4, [x9, :lo12:g_poll_ms]
    ret
.size Java_com_reborn_power_NativeCore_nativeUiSetPrefs, .-Java_com_reborn_power_NativeCore_nativeUiSetPrefs

// ============================================================================
// JNI 3: void nativeUiUpdateTelemetry(long[] tel48, byte[] strPack)
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeUiUpdateTelemetry
.type Java_com_reborn_power_NativeCore_nativeUiUpdateTelemetry, %function
Java_com_reborn_power_NativeCore_nativeUiUpdateTelemetry:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]

    mov     x19, x0
    mov     x20, x2                     // tel48
    mov     x21, x3                     // strPack

    cbz     x20, .Lut_str
    adrp    x4, g_tel
    add     x4, x4, :lo12:g_tel
    ldr     x9, [x19]
    ldr     x9, [x9, #1632]             // GetLongArrayRegion
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w3, #48
    blr     x9

    adrp    x9, g_has_tel
    mov     w10, #1
    str     w10, [x9, :lo12:g_has_tel]

    // Append (pInMw, pBatMw, pSysMw) to 90-sample live chart ring buffer!
    adrp    x10, g_tel
    add     x10, x10, :lo12:g_tel
    ldr     x11, [x10, #24]             // tel[3] = pInMw
    ldr     x12, [x10, #96]             // tel[12] = pBatMw (signed)
    ldr     x13, [x10, #128]            // tel[16] = pSysMw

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
    ldr     x9, [x9, #1368]             // GetArrayLength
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
    ldr     x9, [x9, #1600]             // GetByteArrayRegion
    mov     x0, x19
    mov     x1, x21
    mov     w2, #0
    mov     w3, w22
    blr     x9

    adrp    x4, g_str
    add     x4, x4, :lo12:g_str
    strb    wzr, [x4, x22]
    strb    wzr, [x4, #2047]

    // Index 16 null-terminated string offsets into g_str_off[16]
    adrp    x5, g_str_off
    add     x5, x5, :lo12:g_str_off
    mov     w6, #0                      // str index 0..15
    mov     w7, #0                      // byte pos
.Lut_idx:
    cmp     w6, #16
    bge     .Lut_ret
    str     w7, [x5, x6, lsl #2]
    add     w6, w6, #1
.Lut_scan:
    cmp     w7, w22
    bge     .Lut_scan_end
    ldrb    w9, [x4, x7]
    add     w7, w7, #1
    cbnz    w9, .Lut_scan
    b       .Lut_idx
.Lut_scan_end:
    mov     w7, #2047                   // empty string offset
    b       .Lut_idx

.Lut_ret:
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size Java_com_reborn_power_NativeCore_nativeUiUpdateTelemetry, .-Java_com_reborn_power_NativeCore_nativeUiUpdateTelemetry

// ============================================================================
// JNI 4: void nativeUiUpdateHistory(int winStart, int winEnd, int count, int bytes, int rangeIdx, int mode, int[] flat)
// Args: x0=env, x1=cls, w2=winStart, w3=winEnd, w4=count, w5=bytes, w6=rangeIdx, w7=mode, [sp]=flat
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeUiUpdateHistory
.type Java_com_reborn_power_NativeCore_nativeUiUpdateHistory, %function
Java_com_reborn_power_NativeCore_nativeUiUpdateHistory:
    ldr     x8, [sp, #0]                // 9th arg (7th Java arg): flat int[]
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]

    adrp    x9, g_h_start
    str     w2, [x9, :lo12:g_h_start]
    adrp    x9, g_h_end
    str     w3, [x9, :lo12:g_h_end]
    cmp     w4, #0
    csel    w4, wzr, w4, lt
    cmp     w4, #121
    mov     w10, #121
    csel    w4, w10, w4, gt
    adrp    x9, g_h_cnt
    str     w4, [x9, :lo12:g_h_cnt]
    adrp    x9, g_h_bytes
    str     w5, [x9, :lo12:g_h_bytes]
    adrp    x9, g_h_ridx
    str     w6, [x9, :lo12:g_h_ridx]
    adrp    x9, g_h_mode
    str     w7, [x9, :lo12:g_h_mode]

    cbz     w4, .Luh_ret
    cbz     x8, .Luh_ret
    mov     x19, x0
    mov     w10, #12
    mul     w3, w4, w10
    adrp    x4, g_h_flat
    add     x4, x4, :lo12:g_h_flat
    ldr     x9, [x19]
    ldr     x9, [x9, #1624]             // GetIntArrayRegion
    mov     x0, x19
    mov     x1, x8
    mov     w2, #0
    blr     x9

.Luh_ret:
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret
.size Java_com_reborn_power_NativeCore_nativeUiUpdateHistory, .-Java_com_reborn_power_NativeCore_nativeUiUpdateHistory

// ============================================================================
// JNI 5: void nativeUiUpdateConso(int flags, int totalDeciMah, int subCnt, int appCnt, int[] vals, byte[] labels)
// Args: x0=env, x1=cls, w2=flags, w3=totalDeciMah, w4=subCnt, w5=appCnt, x6=vals, x7=labels
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeUiUpdateConso
.type Java_com_reborn_power_NativeCore_nativeUiUpdateConso, %function
Java_com_reborn_power_NativeCore_nativeUiUpdateConso:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]

    mov     x19, x0
    mov     x20, x6                     // vals
    mov     x21, x7                     // labels

    adrp    x9, g_c_flags
    str     w2, [x9, :lo12:g_c_flags]
    adrp    x9, g_c_total
    str     w3, [x9, :lo12:g_c_total]
    cmp     w4, #8
    mov     w10, #8
    csel    w4, w10, w4, gt
    cmp     w5, #8
    csel    w5, w10, w5, gt
    adrp    x9, g_c_scnt
    str     w4, [x9, :lo12:g_c_scnt]
    adrp    x9, g_c_acnt
    str     w5, [x9, :lo12:g_c_acnt]

    add     w22, w4, w5
    lsl     w22, w22, #1                // 2 ints per item (max 32 ints)
    cbz     w22, .Luc_lbl
    cbz     x20, .Luc_lbl
    adrp    x4, g_c_vals
    add     x4, x4, :lo12:g_c_vals
    ldr     x9, [x19]
    ldr     x9, [x9, #1624]             // GetIntArrayRegion
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w3, w22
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
    mov     w10, #1022
    cmp     w0, w10
    csel    w22, w10, w0, gt

    adrp    x4, g_c_str
    add     x4, x4, :lo12:g_c_str
    ldr     x9, [x19]
    ldr     x9, [x9, #1600]
    mov     x0, x19
    mov     x1, x21
    mov     w2, #0
    mov     w3, w22
    blr     x9
    adrp    x4, g_c_str
    add     x4, x4, :lo12:g_c_str
    strb    wzr, [x4, x22]
    strb    wzr, [x4, #1023]

    // Index up to 17 strings (0=source, 1..subCnt=subs, next..=apps)
    adrp    x5, g_c_off
    add     x5, x5, :lo12:g_c_off
    mov     w6, #0
    mov     w7, #0
.Luc_idx:
    cmp     w6, #17
    bge     .Luc_ret
    str     w7, [x5, x6, lsl #2]
    add     w6, w6, #1
.Luc_sc:
    cmp     w7, w22
    bge     .Luc_sc_end
    ldrb    w9, [x4, x7]
    add     w7, w7, #1
    cbnz    w9, .Luc_sc
    b       .Luc_idx
.Luc_sc_end:
    mov     w7, #1023
    b       .Luc_idx

.Luc_ret:
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size Java_com_reborn_power_NativeCore_nativeUiUpdateConso, .-Java_com_reborn_power_NativeCore_nativeUiUpdateConso

// ============================================================================
// JNI 6: int nativeUiTouch(int action, int rawX, int rawY)
// action: 0=DOWN, 1=MOVE, 2=UP, 3=CANCEL. Returns actionId (0=none, 26=redraw, 1020..1100=slider)
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeUiTouch
.type Java_com_reborn_power_NativeCore_nativeUiTouch, %function
Java_com_reborn_power_NativeCore_nativeUiTouch:
    // Map rawX/rawY to logical 640 x g_h
    adrp    x9, g_scr_w
    ldr     w9, [x9, :lo12:g_scr_w]
    cmp     w9, #1
    blt     .Ltc_none
    adrp    x10, g_w
    ldr     w10, [x10, :lo12:g_w]
    mul     w3, w3, w10
    sdiv    w3, w3, w9                  // lx

    adrp    x9, g_scr_h
    ldr     w9, [x9, :lo12:g_scr_h]
    cmp     w9, #1
    blt     .Ltc_none
    adrp    x10, g_h
    ldr     w10, [x10, :lo12:g_h]
    mul     w4, w4, w10
    sdiv    w4, w4, w9                  // ly

    cmp     w2, #0                      // ACTION_DOWN
    beq     .Ltc_down
    cmp     w2, #1                      // ACTION_MOVE
    beq     .Ltc_move
    cmp     w2, #2                      // ACTION_UP
    beq     .Ltc_up
    b       .Ltc_none

.Ltc_down:
    adrp    x9, g_tx0
    str     w3, [x9, :lo12:g_tx0]
    adrp    x9, g_ty0
    str     w4, [x9, :lo12:g_ty0]
    adrp    x9, g_ty_prev
    str     w4, [x9, :lo12:g_ty_prev]
    adrp    x9, g_t_moved
    str     wzr, [x9, :lo12:g_t_moved]
    adrp    x9, g_t_slider
    str     wzr, [x9, :lo12:g_t_slider]

    // Check if settings modal open and touch is on opacity slider (actionId == 99)
    adrp    x9, g_prefs_flags
    ldr     w9, [x9, :lo12:g_prefs_flags]
    tst     w9, #128                    // showSettings
    beq     .Ltc_none
    adrp    x10, g_hit_cnt
    ldr     w11, [x10, :lo12:g_hit_cnt]
    adrp    x12, g_hits
    add     x12, x12, :lo12:g_hits
.Ltc_chk_sl:
    subs    w11, w11, #1
    blt     .Ltc_none
    mov     w13, #20
    umull   x14, w11, w13
    add     x14, x12, x14
    ldr     w15, [x14, #16]
    cmp     w15, #99                    // slider hit-box
    bne     .Ltc_chk_sl
    ldr     w0, [x14, #0]               // sx
    ldr     w1, [x14, #4]               // sy
    ldr     w5, [x14, #8]               // sw
    ldr     w6, [x14, #12]              // sh
    cmp     w3, w0
    blt     .Ltc_none
    add     w7, w0, w5
    cmp     w3, w7
    bgt     .Ltc_none
    cmp     w4, w1
    blt     .Ltc_none
    add     w7, w1, w6
    cmp     w4, w7
    bgt     .Ltc_none
    adrp    x9, g_t_slider
    mov     w10, #1
    str     w10, [x9, :lo12:g_t_slider]
    adrp    x9, g_sl_x
    str     w0, [x9, :lo12:g_sl_x]
    adrp    x9, g_sl_w
    str     w5, [x9, :lo12:g_sl_w]
    b       .Ltc_slider_calc

.Ltc_move:
    adrp    x9, g_t_slider
    ldr     w9, [x9, :lo12:g_t_slider]
    cbnz    w9, .Ltc_slider_calc

    // Do not scroll when settings modal is open
    adrp    x9, g_prefs_flags
    ldr     w9, [x9, :lo12:g_prefs_flags]
    tst     w9, #128
    bne     .Ltc_none

    adrp    x9, g_ty_prev
    ldr     w10, [x9, :lo12:g_ty_prev]
    sub     w11, w10, w4                // delta = prevY - curY
    str     w4, [x9, :lo12:g_ty_prev]

    adrp    x9, g_ty0
    ldr     w12, [x9, :lo12:g_ty0]
    sub     w12, w4, w12
    cmp     w12, #0
    cneg    w12, w12, lt
    cmp     w12, #10
    blt     .Ltc_none
    adrp    x9, g_t_moved
    mov     w13, #1
    str     w13, [x9, :lo12:g_t_moved]

    // Update scrollY = clamp(scrollY + delta, 0, g_max_scroll)
    adrp    x9, g_scroll_y
    ldr     w12, [x9, :lo12:g_scroll_y]
    add     w12, w12, w11
    cmp     w12, #0
    csel    w12, wzr, w12, lt
    adrp    x10, g_max_scroll
    ldr     w13, [x10, :lo12:g_max_scroll]
    cmp     w12, w13
    csel    w12, w13, w12, gt
    str     w12, [x9, :lo12:g_scroll_y]
    mov     w0, #26                     // ACT_REDRAW_ONLY
    ret

.Ltc_slider_calc:
    adrp    x9, g_sl_x
    ldr     w0, [x9, :lo12:g_sl_x]
    adrp    x9, g_sl_w
    ldr     w1, [x9, :lo12:g_sl_w]
    cmp     w1, #1
    blt     .Ltc_none
    sub     w5, w3, w0
    cmp     w5, #0
    csel    w5, wzr, w5, lt
    cmp     w5, w1
    csel    w5, w1, w5, gt
    mov     w6, #80
    mul     w5, w5, w6
    udiv    w5, w5, w1
    add     w5, w5, #20                 // 20..100
    adrp    x9, g_ov_alpha
    str     w5, [x9, :lo12:g_ov_alpha]
    add     w0, w5, #1000
    ret

.Ltc_up:
    adrp    x9, g_t_slider
    ldr     w10, [x9, :lo12:g_t_slider]
    str     wzr, [x9, :lo12:g_t_slider]
    cbnz    w10, .Ltc_none

    adrp    x9, g_t_moved
    ldr     w10, [x9, :lo12:g_t_moved]
    cbnz    w10, .Ltc_none

    // Hit-test g_hits from last (top-most) down to 0
    adrp    x10, g_hit_cnt
    ldr     w11, [x10, :lo12:g_hit_cnt]
    adrp    x12, g_hits
    add     x12, x12, :lo12:g_hits
.Ltc_hit_loop:
    subs    w11, w11, #1
    blt     .Ltc_none
    mov     w13, #20
    umull   x14, w11, w13
    add     x14, x12, x14
    ldr     w0, [x14, #0]
    ldr     w1, [x14, #4]
    ldr     w5, [x14, #8]
    ldr     w6, [x14, #12]
    cmp     w3, w0
    blt     .Ltc_hit_loop
    add     w7, w0, w5
    cmp     w3, w7
    bgt     .Ltc_hit_loop
    cmp     w4, w1
    blt     .Ltc_hit_loop
    add     w7, w1, w6
    cmp     w4, w7
    bgt     .Ltc_hit_loop

    ldr     w0, [x14, #16]              // actionId
    // Handle pure-UI modal/tab transitions right here!
    cmp     w0, #98                     // OPEN/CLOSE SETTINGS
    beq     .Ltc_tog_set
    cmp     w0, #5                      // TAB 0
    beq     .Ltc_tab0
    cmp     w0, #6                      // TAB 1
    beq     .Ltc_tab1
    ret

.Ltc_tog_set:
    adrp    x9, g_prefs_flags
    ldr     w10, [x9, :lo12:g_prefs_flags]
    eor     w10, w10, #128
    str     w10, [x9, :lo12:g_prefs_flags]
    mov     w0, #27
    ret
.Ltc_tab0:
    adrp    x9, g_prefs_flags
    ldr     w10, [x9, :lo12:g_prefs_flags]
    bic     w10, w10, #256
    str     w10, [x9, :lo12:g_prefs_flags]
    adrp    x9, g_scroll_y
    str     wzr, [x9, :lo12:g_scroll_y]
    mov     w0, #5
    ret
.Ltc_tab1:
    adrp    x9, g_prefs_flags
    ldr     w10, [x9, :lo12:g_prefs_flags]
    orr     w10, w10, #256
    str     w10, [x9, :lo12:g_prefs_flags]
    adrp    x9, g_scroll_y
    str     wzr, [x9, :lo12:g_scroll_y]
    mov     w0, #6
    ret

.Ltc_none:
    mov     w0, #0
    ret
.size Java_com_reborn_power_NativeCore_nativeUiTouch, .-Java_com_reborn_power_NativeCore_nativeUiTouch

// ============================================================================
// JNI 7: void nativeUiRender(int phaseMilli)
// Locks ANativeWindow, renders full screen in pure AArch64 ASM, unlocks & posts!
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeUiRender
.type Java_com_reborn_power_NativeCore_nativeUiRender, %function
Java_com_reborn_power_NativeCore_nativeUiRender:
    stp     x29, x30, [sp, #-160]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]
    stp     x27, x28, [sp, #80]
    stp     d8, d9, [sp, #96]
    stp     d10, d11, [sp, #112]
    stp     d12, d13, [sp, #128]
    stp     d14, d15, [sp, #144]
    sub     sp, sp, #112                // [0..47] ANativeWindow_Buffer, [48..95] UiCtx

    adrp    x9, g_phase_milli
    str     w2, [x9, :lo12:g_phase_milli]

    adrp    x9, g_win
    ldr     x20, [x9, :lo12:g_win]      // ANativeWindow*
    cbz     x20, .Lr_exit

    // ANativeWindow_lock(win, &buf, NULL)
    mov     x0, x20
    mov     x1, sp
    mov     x2, #0
    bl      ANativeWindow_lock
    cbnz    w0, .Lr_exit

    // Populate UiCtx at [sp+48] in x19
    add     x19, sp, #48
    ldr     x9, [sp, #16]               // buf.bits
    cbz     x9, .Lr_unlock
    str     x9, [x19, #0]
    ldr     w10, [sp, #0]               // buf.width
    str     w10, [x19, #8]
    ldr     w11, [sp, #4]               // buf.height
    str     w11, [x19, #12]
    ldr     w12, [sp, #8]               // buf.stride
    str     w12, [x19, #16]
    str     wzr, [x19, #20]             // clipTop = 0
    str     w11, [x19, #24]             // clipBot = height
    str     wzr, [x19, #28]             // hitCount = 0
    adrp    x13, g_hits
    add     x13, x13, :lo12:g_hits
    str     x13, [x19, #32]

    // 1. NEON clear background (AMOLED #000000 or Obsidian #070B13)
    adrp    x9, g_prefs_flags
    ldr     w21, [x9, :lo12:g_prefs_flags]
    tst     w21, #1
    ldr     w0, =C_BG_DARK
    ldr     w1, =C_BG_AMOLED
    csel    w0, w1, w0, ne
    bl      ui_clear

    // Compute sticky header height: hdrBot = g_top_in + 126
    adrp    x9, g_top_in
    ldr     w22, [x9, :lo12:g_top_in]
    add     w23, w22, #126              // contentStartY

    // Set clip region for scrollable body: [hdrBot .. height]
    str     w23, [x19, #20]
    ldr     w11, [x19, #12]
    str     w11, [x19, #24]

    // Starting Y = hdrBot - g_scroll_y
    adrp    x9, g_scroll_y
    ldr     w10, [x9, :lo12:g_scroll_y]
    sub     w0, w23, w10                // curY

    // Draw Tab 0 or Tab 1 -> returns final contentEndY in w0
    tst     w21, #256                   // activeTab == 1?
    bne     .Lr_tab1
    bl      ui_draw_tab0
    b       .Lr_scroll_clamp
.Lr_tab1:
    bl      ui_draw_tab1

.Lr_scroll_clamp:
    // totalContentH = (endY + scrollY - hdrBot) + g_bot_in + 20
    adrp    x9, g_scroll_y
    ldr     w10, [x9, :lo12:g_scroll_y]
    add     w0, w0, w10
    sub     w0, w0, w23
    adrp    x9, g_bot_in
    ldr     w11, [x9, :lo12:g_bot_in]
    add     w0, w0, w11
    add     w0, w0, #20
    ldr     w12, [x19, #12]             // height
    sub     w12, w12, w23               // viewportH
    subs    w0, w0, w12                 // maxScroll
    csel    w0, wzr, w0, lt
    adrp    x9, g_max_scroll
    str     w0, [x9, :lo12:g_max_scroll]

    // 2. Draw Sticky Header & Tab Bar on top (clipTop = 0)
    str     wzr, [x19, #20]
    mov     w0, w22                     // topInset
    bl      ui_draw_header

    // 3. If Settings Modal open (bit 7), clear background hits and draw Settings modal on top!
    adrp    x9, g_prefs_flags
    ldr     w21, [x9, :lo12:g_prefs_flags]
    tst     w21, #128
    beq     .Lr_save_hits
    str     wzr, [x19, #28]             // modal captures ALL taps
    bl      ui_draw_settings

.Lr_save_hits:
    ldr     w9, [x19, #28]
    adrp    x10, g_hit_cnt
    str     w9, [x10, :lo12:g_hit_cnt]

.Lr_unlock:
    mov     x0, x20
    bl      ANativeWindow_unlockAndPost

.Lr_exit:
    add     sp, sp, #112
    ldp     d14, d15, [sp, #144]
    ldp     d12, d13, [sp, #128]
    ldp     d10, d11, [sp, #112]
    ldp     d8, d9, [sp, #96]
    ldp     x27, x28, [sp, #80]
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #160
    ret
.size Java_com_reborn_power_NativeCore_nativeUiRender, .-Java_com_reborn_power_NativeCore_nativeUiRender

// ============================================================================
// ui_draw_header(x19=ctx, w0=topInset)
// Draws solid sticky top bar: dot + REBORNE + ASM subtitle + [MODE] [NOTIF] [⚙] + Tab Bar.
// ============================================================================
.type ui_draw_header, %function
ui_draw_header:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]

    mov     w20, w0                     // topInset
    adrp    x9, g_prefs_flags
    ldr     w21, [x9, :lo12:g_prefs_flags]

    // Solid sticky header backdrop
    mov     w0, #0
    mov     w1, #0
    mov     w2, #640
    add     w3, w20, #124
    tst     w21, #1
    ldr     w4, =C_BG_DARK
    ldr     w10, =C_BG_AMOLED
    csel    w4, w10, w4, ne
    bl      ui_fill_rect

    // Cyan status dot
    mov     w0, #28
    add     w1, w20, #22
    mov     w2, #8
    ldr     w3, =C_CYAN
    bl      ui_circle

    // "REBORNE" title
    mov     w0, #46
    add     w1, w20, #6
    adr     x2, .Ls_reborne
    ldr     w3, =C_TXT
    mov     w4, #0x13                   // scale=3 bold
    mov     w5, #0
    bl      ui_text

    // "ARM64-ASM • Power Telemetry" subtitle
    mov     w0, #46
    add     w1, w20, #32
    mov     w0, #15
    bl      get_str
    mov     x2, x0
    mov     w0, #46
    add     w1, w20, #34
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    // Right-aligned pills: [MODE] [NOTIF] [⚙]
    // Mode badge color based on g_tel[31] (privMode)
    adrp    x9, g_tel
    add     x9, x9, :lo12:g_tel
    ldr     x10, [x9, #248]             // tel[31] = privMode
    ldr     w22, =C_AMB
    cmp     w10, #3
    blt     .Lhd_mchk
    ldr     w22, =C_EMR                 // ADB / ROOT
    b       .Lhd_mpill
.Lhd_mchk:
    cmp     w10, #2
    bne     .Lhd_mpill
    ldr     w22, =C_CYAN                // SHIZUKU
.Lhd_mpill:
    mov     w0, #0
    bl      get_str
    mov     x4, x0
    mov     w0, #368
    add     w1, w20, #10
    mov     w2, #104
    mov     w3, #34
    mov     w5, w22
    mov     w6, #1                      // ACT_MODE_BADGE
    bl      ui_pill

    // NOTIF pill
    tst     w21, #4                     // notifOn
    adr     x4, .Ls_notif_on
    adr     x9, .Ls_notif
    csel    x4, x4, x9, ne
    ldr     w5, =C_EMR
    ldr     w9, =C_SUB
    csel    w5, w5, w9, ne
    mov     w0, #478
    add     w1, w20, #10
    mov     w2, #96
    mov     w3, #34
    mov     w6, #2                      // ACT_NOTIF
    bl      ui_pill

    // Settings gear pill
    mov     w0, #580
    add     w1, w20, #10
    mov     w2, #44
    mov     w3, #34
    adr     x4, .Ls_gear
    ldr     w5, =C_CYAN
    mov     w6, #98                     // TOGGLE SETTINGS
    bl      ui_pill

    // Tab bar container
    mov     w0, #16
    add     w1, w20, #62
    mov     w2, #608
    mov     w3, #52
    mov     w4, #0
    bl      ui_card

    // Active tab highlight + labels
    add     w22, w20, #68               // tab inner y
    tst     w21, #256                   // Tab 1 active?
    bne     .Lhd_t1_act
    // Tab 0 active
    mov     w0, #22
    mov     w1, w22
    mov     w2, #296
    mov     w3, #40
    adr     x4, .Ls_tab0
    ldr     w5, =C_CYAN
    mov     w6, #5
    bl      ui_pill

    mov     w0, #470
    add     w1, w22, #13
    adr     x2, .Ls_tab1
    ldr     w3, =C_SUB
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text
    mov     w0, #322
    mov     w1, w22
    mov     w2, #296
    mov     w3, #40
    mov     w4, #6
    bl      ui_hit_add
    b       .Lhd_done

.Lhd_t1_act:
    mov     w0, #170
    add     w1, w22, #13
    adr     x2, .Ls_tab0
    ldr     w3, =C_SUB
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text
    mov     w0, #22
    mov     w1, w22
    mov     w2, #296
    mov     w3, #40
    mov     w4, #5
    bl      ui_hit_add

    mov     w0, #322
    mov     w1, w22
    mov     w2, #296
    mov     w3, #40
    adr     x4, .Ls_tab1
    ldr     w5, =C_CYAN
    mov     w6, #6
    bl      ui_pill

.Lhd_done:
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size ui_draw_header, .-ui_draw_header

// ============================================================================
// ui_draw_tab0(x19=ctx, w0=startY) -> w0=endY
// Renders entire Tab 0 ("Charge & Flux") in pure AArch64 ASM!
// ============================================================================
.type ui_draw_tab0, %function
ui_draw_tab0:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    sub     sp, sp, #160                // [sp+0..159] scratch text format buffer

    mov     w20, w0                     // curY
    adrp    x21, g_tel
    add     x21, x21, :lo12:g_tel       // tel[] base
    ldr     x22, [x21, #0]              // telFlags
    adrp    x9, g_prefs_flags
    ldr     w23, [x9, :lo12:g_prefs_flags]

    // Optional Shizuku banner (bit 5 of g_prefs_flags)
    tst     w23, #32
    beq     .Lt0_flow_card
    mov     w0, #16
    mov     w1, w20
    mov     w2, #608
    mov     w3, #72
    mov     w4, #14
    ldr     w5, =0xFF321D10
    ldr     w6, =0xFFD84E1D
    bl      ui_rrect
    mov     w0, #32
    add     w1, w20, #14
    adr     x2, .Ls_shiz_t
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text
    mov     w0, #32
    add     w1, w20, #38
    adr     x2, .Ls_shiz_d
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text
    mov     w0, #484
    add     w1, w20, #18
    mov     w2, #124
    mov     w3, #36
    adr     x4, .Ls_shiz_btn
    ldr     w5, =C_CYAN
    mov     w6, #3                      // ACT_SHIZUKU
    bl      ui_pill
    add     w20, w20, #84

    // ------------------------------------------------------------------------
    // CARD 1: FLUX D'ENERGIE & ROUTAGE (Compact or Detailed + Throttle Banner)
    // ------------------------------------------------------------------------
.Lt0_flow_card:
    tst     w23, #2                     // flowDetailed?
    mov     w24, #270
    mov     w9, #450
    csel    w24, w9, w24, ne            // base flow card height
    tst     x22, #256                   // isThrottled?
    beq     .Lt0_fc_h_ok
    add     w24, w24, #76               // room for throttle warning banner
.Lt0_fc_h_ok:
    mov     w0, #16
    mov     w1, w20
    mov     w2, #608
    mov     w3, w24
    mov     w4, #0
    bl      ui_card

    // Header + [+ DETAIL] pill
    mov     w0, #32
    add     w1, w20, #16
    adr     x2, .Ls_hdr_flow
    ldr     w3, =C_CYAN
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    tst     w23, #2
    adr     x4, .Ls_det_on
    adr     x9, .Ls_det_off
    csel    x4, x4, x9, ne
    ldr     w5, =C_EMR
    ldr     w9, =C_CYAN
    csel    w5, w5, w9, ne
    mov     w0, #476
    add     w1, w20, #10
    mov     w2, #132
    mov     w3, #30
    mov     w6, #4                      // ACT_TOGGLE_DETAIL
    bl      ui_pill

    // Draw Flow Schematic (Detailed or Compact)
    add     w0, w20, #46
    tst     w23, #2
    bne     .Lt0_flow_det
    bl      ui_draw_flow_compact
    add     w25, w20, #258
    b       .Lt0_chk_throt
.Lt0_flow_det:
    bl      ui_draw_flow_detailed
    add     w25, w20, #438

.Lt0_chk_throt:
    tst     x22, #256                   // isThrottled?
    beq     .Lt0_flow_done
    mov     w0, #28
    mov     w1, w25
    mov     w2, #584
    mov     w3, #64
    mov     w4, #12
    ldr     w5, =0x300B9EF5             // translucent amber
    ldr     w6, =0xAA0B9EF5
    bl      ui_rrect

    // Format "⚠ CHARGE BRIDEE (-XX%)"
    mov     x0, sp
    adr     x1, .Ls_throt_pfx
    bl      fmt_str
    ldr     x1, [x21, #192]             // tel[24] = throttlePercent
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_end
    bl      fmt_str
    mov     w0, #42
    add     w1, w25, #10
    mov     x2, sp
    ldr     w3, =C_AMB
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    mov     w0, #2                      // throttleReason
    bl      get_str
    mov     x2, x0
    mov     w0, #42
    add     w1, w25, #34
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

.Lt0_flow_done:
    add     w20, w20, w24
    add     w20, w20, #14

    // ------------------------------------------------------------------------
    // CARD 2: DUAL 2-COLUMN INPUT (BORNE) | OUTPUT (BATTERIE)
    // ------------------------------------------------------------------------
    mov     w24, #326                   // height of dual cards
    // Left card: ENTREE (BORNE)
    mov     w0, #16
    mov     w1, w20
    mov     w2, #298
    mov     w3, w24
    ldr     w4, =0xFF4A3516
    bl      ui_card
    mov     w0, #32
    add     w1, w20, #16
    adr     x2, .Ls_in_hdr
    ldr     w3, =C_CYAN
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    // Right card: SORTIE (BATTERIE)
    mov     w0, #326
    mov     w1, w20
    mov     w2, #298
    mov     w3, w24
    ldr     w4, =0xFF333A14
    bl      ui_card
    mov     w0, #342
    add     w1, w20, #16
    adr     x2, .Ls_out_hdr
    ldr     w3, =C_EMR
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    // -- INPUT METRICS (x=32) --
    // 1. Tension
    mov     w0, #32
    add     w1, w20, #46
    adr     x2, .Ls_lbl_v
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    tst     x22, #1                     // plugged
    beq     .Lt0_inv_0
    ldr     x1, [x21, #8]               // vInUv
    cmp     x1, #1
    blt     .Lt0_inv_na
    add     x1, x1, #500
    mov     x10, #1000
    sdiv    x1, x1, x10                 // mV
    mov     w2, #3
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_sp_v
    bl      fmt_str
    b       .Lt0_inv_dr
.Lt0_inv_0:
    adr     x1, .Ls_0000v
    bl      fmt_str
    b       .Lt0_inv_dr
.Lt0_inv_na:
    adr     x1, .Ls_dash_v
    bl      fmt_str
.Lt0_inv_dr:
    mov     w0, #32
    add     w1, w20, #64
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13                   // bold scale 3
    mov     w5, #0
    bl      ui_text

    // VBUS sub
    mov     x0, sp
    tst     x22, #1
    beq     .Lt0_invs_u
    tst     x22, #4                     // hasLiveVbus
    beq     .Lt0_invs_nom
    ldr     x1, [x21, #32]              // vInMaxUv
    cmp     x1, #1
    blt     .Lt0_invs_real
    adr     x1, .Ls_max_sp
    bl      fmt_str
    ldr     x1, [x21, #32]
    ldr     x10, =50000
    add     x1, x1, x10
    ldr     x10, =100000
    sdiv    x1, x1, x10
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_real
    bl      fmt_str
    b       .Lt0_invs_dr
.Lt0_invs_real:
    adr     x1, .Ls_vbus_real
    bl      fmt_str
    b       .Lt0_invs_dr
.Lt0_invs_nom:
    adr     x1, .Ls_vbus_nom
    bl      fmt_str
    b       .Lt0_invs_dr
.Lt0_invs_u:
    adr     x1, .Ls_unplug
    bl      fmt_str
.Lt0_invs_dr:
    mov     w0, #32
    add     w1, w20, #90
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    // 2. Courant Input
    mov     w0, #32
    add     w1, w20, #114
    adr     x2, .Ls_lbl_i
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    tst     x22, #1
    beq     .Lt0_ini_0
    tst     x22, #16                    // pInEstimated -> ~
    beq     .Lt0_ini_val
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_ini_val:
    ldr     x1, [x21, #16]              // iInUa
    mov     w2, #0
    bl      fmt_curr
    b       .Lt0_ini_dr
.Lt0_ini_0:
    adr     x1, .Ls_0ma
    bl      fmt_str
.Lt0_ini_dr:
    mov     w0, #32
    add     w1, w20, #132
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    // 3. Puissance Input
    mov     w0, #32
    add     w1, w20, #182
    adr     x2, .Ls_lbl_p
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    tst     x22, #1
    beq     .Lt0_inp_0
    tst     x22, #16
    beq     .Lt0_inp_val
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_inp_val:
    ldr     x1, [x21, #24]              // pInMw
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_inp_dr
.Lt0_inp_0:
    adr     x1, .Ls_000w
    bl      fmt_str
.Lt0_inp_dr:
    mov     w0, #32
    add     w1, w20, #200
    mov     x2, sp
    ldr     w3, =C_CYAN
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    // 4. Resistance Input
    mov     w0, #32
    add     w1, w20, #250
    adr     x2, .Ls_lbl_r
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #56]              // tel[7] = rInMohm
    cmp     x1, #1
    blt     .Lt0_inr_na
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_sp_mohm
    bl      fmt_str
    b       .Lt0_inr_dr
.Lt0_inr_na:
    adr     x1, .Ls_dash_mo
    bl      fmt_str
.Lt0_inr_dr:
    mov     w0, #32
    add     w1, w20, #268
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    // -- OUTPUT (BATTERY) METRICS (x=342) --
    // 1. Tension Bat
    mov     w0, #342
    add     w1, w20, #46
    adr     x2, .Ls_lbl_v
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #72]              // tel[9] = vBatUv
    add     x1, x1, #500
    mov     x10, #1000
    sdiv    x1, x1, x10
    mov     w2, #3
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_sp_v
    bl      fmt_str
    mov     w0, #342
    add     w1, w20, #64
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    // Sub: SOC% • Temp°C
    mov     x0, sp
    ldr     x1, [x21, #176]             // tel[22] = socPercent
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_dot
    bl      fmt_str
    ldr     x1, [x21, #184]             // tel[23] = tempDeciC
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc
    bl      fmt_str
    mov     w0, #342
    add     w1, w20, #90
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    // 2. Courant Bat
    mov     w0, #342
    add     w1, w20, #114
    adr     x2, .Ls_lbl_i
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #80]              // tel[10] = iBatUa (signed)
    mov     x25, x1
    mov     w2, #1                      // force +
    bl      fmt_curr
    mov     w0, #342
    add     w1, w20, #132
    mov     x2, sp
    cmp     x25, #0
    ldr     w3, =C_EMR
    ldr     w9, =C_COR
    csel    w3, w3, w9, ge
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    // Status sub under current
    mov     w0, #3                      // statusStr
    bl      get_str
    mov     x2, x0
    mov     w0, #342
    add     w1, w20, #158
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    // 3. Puissance Bat
    mov     w0, #342
    add     w1, w20, #182
    adr     x2, .Ls_lbl_p
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #96]              // tel[12] = pBatMw (signed)
    mov     x25, x1
    mov     w2, #1
    bl      fmt_watts
    mov     w0, #342
    add     w1, w20, #200
    mov     x2, sp
    cmp     x25, #0
    ldr     w3, =C_EMR
    ldr     w9, =C_COR
    csel    w3, w3, w9, ge
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    // Rate %/h + ETA sub
    ldr     x1, [x21, #200]             // tel[25] = chargeRateDeciPctHr
    cmp     x1, #5
    bge     .Lt0_has_rate
    cmp     x1, #-5
    bgt     .Lt0_no_rate
.Lt0_has_rate:
    mov     x0, sp
    mov     w2, #1
    mov     w3, #1
    bl      fmt_dec
    adr     x1, .Ls_pct_h
    bl      fmt_str
    ldr     x1, [x21, #208]             // tel[26] = etaMinutes
    cmp     x1, #1
    blt     .Lt0_rate_dr
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x21, #208]
    cmp     x1, #60
    blt     .Lt0_eta_m
    mov     x10, #60
    udiv    x9, x1, x10                 // hours
    msub    x25, x9, x10, x1            // mins
    mov     x1, x9
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'h'
    strb    w9, [x0], #1
    cmp     x25, #10
    bge     .Lt0_eta_m2
    mov     w9, #'0'
    strb    w9, [x0], #1
.Lt0_eta_m2:
    mov     x1, x25
    mov     w2, #0
    bl      fmt_int
    b       .Lt0_rate_dr
.Lt0_eta_m:
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'m'
    strb    w9, [x0], #1
    strb    wzr, [x0]
.Lt0_rate_dr:
    mov     w0, #342
    add     w1, w20, #226
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text
.Lt0_no_rate:

    // 4. Resistance Bat
    mov     w0, #342
    add     w1, w20, #250
    adr     x2, .Ls_lbl_r
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #112]             // tel[14] = rBatMohm
    cmp     x1, #1
    blt     .Lt0_rbat_na
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_sp_mohm
    bl      fmt_str
    b       .Lt0_rbat_dr
.Lt0_rbat_na:
    adr     x1, .Ls_dash_mo
    bl      fmt_str
.Lt0_rbat_dr:
    mov     w0, #342
    add     w1, w20, #268
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    add     w20, w20, w24
    add     w20, w20, #14

    // ------------------------------------------------------------------------
    // CARD 3: CONSO SYSTEME & RENDEMENT DE CONVERSION + BREAKDOWN BAR
    // ------------------------------------------------------------------------
    mov     w0, #16
    mov     w1, w20
    mov     w2, #608
    mov     w3, #242
    mov     w4, #0
    bl      ui_card

    mov     w0, #32
    add     w1, w20, #16
    adr     x2, .Ls_sys_hdr
    ldr     w3, =C_AMB
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    // Left subbox: PUISSANCE UTILISEE (TEL)
    mov     w0, #30
    add     w1, w20, #42
    mov     w2, #284
    mov     w3, #84
    ldr     w4, =0x550B9EF5
    bl      ui_inner_box
    mov     w0, #44
    add     w1, w20, #52
    adr     x2, .Ls_sys_lbl
    ldr     w3, =C_AMB
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    tst     x22, #32                    // pSysEstimated
    beq     .Lt0_sys_v
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_sys_v:
    ldr     x1, [x21, #128]             // pSysMw
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #44
    add     w1, w20, #76
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    // Right subbox: SORTIE BATTERIE
    mov     w0, #326
    add     w1, w20, #42
    mov     w2, #284
    mov     w3, #84
    ldr     w4, =0x555E3FF4
    bl      ui_inner_box
    mov     w0, #340
    add     w1, w20, #52
    adr     x2, .Ls_bo_lbl
    ldr     w3, =C_COR
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #136]             // pBatOutMw
    mov     x25, x1
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #340
    add     w1, w20, #76
    mov     x2, sp
    cmp     x25, #50
    ldr     w3, =C_COR
    ldr     w9, =C_TXT
    csel    w3, w3, w9, gt
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    // 3 Efficiency stats row: PMIC | GLOBAL | PERTES
    mov     w0, #118
    add     w1, w20, #138
    adr     x2, .Ls_ef_pmic
    ldr     w3, =C_DIM
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #160]             // effPmicPermille
    cmp     x1, #0
    blt     .Lt0_ep_na
    tst     x22, #512                   // effPmicEst
    beq     .Lt0_ep_v
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_ep_v:
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    b       .Lt0_ep_dr
.Lt0_ep_na:
    adr     x1, .Ls_dash
    bl      fmt_str
.Lt0_ep_dr:
    mov     w0, #118
    add     w1, w20, #158
    mov     x2, sp
    ldr     w3, =C_EMR
    mov     w4, #0x13
    mov     w5, #1
    bl      ui_text

    // Global eff
    mov     w0, #320
    add     w1, w20, #138
    adr     x2, .Ls_ef_glob
    ldr     w3, =C_DIM
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #168]             // effGlobalPermille
    cmp     x1, #0
    blt     .Lt0_eg_na
    tst     x22, #16
    beq     .Lt0_eg_v
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lt0_eg_v:
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    b       .Lt0_eg_dr
.Lt0_eg_na:
    adr     x1, .Ls_dash
    bl      fmt_str
.Lt0_eg_dr:
    mov     w0, #320
    add     w1, w20, #158
    mov     x2, sp
    ldr     w3, =C_CYAN
    mov     w4, #0x13
    mov     w5, #1
    bl      ui_text

    // Losses
    mov     w0, #522
    add     w1, w20, #138
    adr     x2, .Ls_ef_loss
    ldr     w3, =C_DIM
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #152]             // pLossMw
    cmp     x1, #0
    blt     .Lt0_ls_na
    mov     w2, #0
    bl      fmt_watts
    b       .Lt0_ls_dr
.Lt0_ls_na:
    adr     x1, .Ls_dash
    bl      fmt_str
.Lt0_ls_dr:
    mov     w0, #522
    add     w1, w20, #158
    mov     x2, sp
    ldr     w3, =C_VIO
    mov     w4, #0x13
    mov     w5, #1
    bl      ui_text

    // 3-segment proportional Power Breakdown Bar (x=30..610, y=curY+196, h=14)
    mov     w0, #30
    add     w1, w20, #196
    mov     w2, #580
    mov     w3, #14
    mov     w4, #7
    ldr     w5, =C_TRACK
    mov     w6, #0
    bl      ui_rrect

    ldr     x25, [x21, #96]             // pBatMw
    cmp     x25, #0
    csel    x25, x25, xzr, gt           // batPos
    ldr     x26, [x21, #128]            // pSysMw
    cmp     x26, #0
    csel    x26, x26, xzr, gt
    ldr     x27, [x21, #152]            // pLossMw
    cmp     x27, #0
    csel    x27, x27, xzr, gt
    add     x9, x25, x26
    add     x9, x9, x27                 // total
    cmp     x9, #1
    blt     .Lt0_bar_done
    mov     x10, #580
    mul     x11, x25, x10
    udiv    w11, w11, w9                // wBat
    mul     x12, x26, x10
    udiv    w12, w12, w9                // wSys
    sub     w13, w10, w11
    sub     w13, w13, w12               // wLoss
    fmov    s20, w11
    fmov    s21, w12
    fmov    s22, w13

    // Bat bar (Emerald)
    cbz     w11, .Lt0_bar_sys
    mov     w0, #30
    add     w1, w20, #196
    mov     w2, w11
    mov     w3, #14
    ldr     w4, =C_EMR
    bl      ui_fill_rect
.Lt0_bar_sys:
    fmov    w11, s20
    fmov    w12, s21
    cbz     w12, .Lt0_bar_loss
    add     w0, w11, #30
    add     w1, w20, #196
    mov     w2, w12
    mov     w3, #14
    ldr     w4, =C_AMB
    bl      ui_fill_rect
.Lt0_bar_loss:
    fmov    w11, s20
    fmov    w12, s21
    fmov    w13, s22
    cmp     w13, #1
    blt     .Lt0_bar_done
    add     w0, w11, w12
    add     w0, w0, #30
    add     w1, w20, #196
    mov     w2, w13
    mov     w3, #14
    ldr     w4, =C_VIO
    bl      ui_fill_rect
.Lt0_bar_done:

    mov     w0, #30
    add     w1, w20, #218
    adr     x2, .Ls_bar_leg
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    add     w20, w20, #256

    // ------------------------------------------------------------------------
    // CARD 4: LIVE SIGNED POWER CHART (90s)
    // ------------------------------------------------------------------------
    mov     w0, #16
    mov     w1, w20
    mov     w2, #608
    mov     w3, #240
    mov     w4, #0
    bl      ui_card
    mov     w0, #32
    add     w1, w20, #14
    adr     x2, .Ls_ch90_hdr
    ldr     w3, =C_CYAN
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    add     w0, w20, #40
    bl      ui_draw_live_chart90
    add     w20, w20, #254

    // ------------------------------------------------------------------------
    // CARD 5: PROTOCOLES NEGOCIES
    // ------------------------------------------------------------------------
    mov     w0, #16
    mov     w1, w20
    mov     w2, #608
    mov     w3, #132
    mov     w4, #0
    bl      ui_card
    mov     w0, #32
    add     w1, w20, #16
    adr     x2, .Ls_proto_hdr
    ldr     w3, =C_VIO
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    mov     w0, #1                      // activeProtocol
    bl      get_str
    mov     x2, x0
    mov     w0, #32
    add     w1, w20, #42
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    mov     w0, #5                      // protoBadgesStr
    bl      get_str
    mov     x2, x0
    mov     w0, #32
    add     w1, w20, #76
    ldr     w3, =C_CYAN
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     w0, #6                      // pdProfilesStr
    bl      get_str
    mov     x2, x0
    mov     w0, #32
    add     w1, w20, #102
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text
    add     w20, w20, #146

    // ------------------------------------------------------------------------
    // CARD 6: PUCES MATERIELLES & BATTERIE
    // ------------------------------------------------------------------------
    // Count chip lines in str[13] to size card dynamically
    mov     w0, #13
    bl      get_str
    mov     x24, x0                     // chipsListStr
    mov     w25, #0                     // lineCount
    ldrb    w9, [x24]
    cbz     w9, .Lt0_ch_cnt_done
    mov     w25, #1
    mov     x10, x24
.Lt0_ch_cnt:
    ldrb    w9, [x10], #1
    cbz     w9, .Lt0_ch_cnt_done
    cmp     w9, #'\n'
    bne     .Lt0_ch_cnt
    ldrb    w11, [x10]
    cbz     w11, .Lt0_ch_cnt_done
    add     w25, w25, #1
    cmp     w25, #8
    blt     .Lt0_ch_cnt
.Lt0_ch_cnt_done:
    mov     w9, #74
    mul     w26, w25, w9
    add     w26, w26, #112              // card height

    mov     w0, #16
    mov     w1, w20
    mov     w2, #608
    mov     w3, w26
    mov     w4, #0
    bl      ui_card

    mov     w0, #32
    add     w1, w20, #16
    adr     x2, .Ls_hw_hdr
    ldr     w3, =C_EMR
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    add     w27, w20, #44               // rowY
    mov     x25, x24                    // cursor in chipsListStr
.Lt0_chip_row:
    ldrb    w9, [x25]
    cbz     w9, .Lt0_bat_spec
    // Parse "ROLE|MODEL|TEMP\n" into stack buffers: [sp+0..47]=role, [sp+48..111]=model, [sp+112..143]=temp
    mov     x0, sp
    mov     w10, #46
.Lt0_cp_role:
    ldrb    w9, [x25]
    cbz     w9, .Lt0_cp_r_end
    cmp     w9, #'\n'
    beq     .Lt0_cp_r_end
    add     x25, x25, #1
    cmp     w9, #'|'
    beq     .Lt0_cp_r_end
    cbz     w10, .Lt0_cp_role
    strb    w9, [x0], #1
    sub     w10, w10, #1
    b       .Lt0_cp_role
.Lt0_cp_r_end:
    strb    wzr, [x0]

    add     x0, sp, #48
    mov     w10, #60
.Lt0_cp_mod:
    ldrb    w9, [x25]
    cbz     w9, .Lt0_cp_m_end
    cmp     w9, #'\n'
    beq     .Lt0_cp_m_end
    add     x25, x25, #1
    cmp     w9, #'|'
    beq     .Lt0_cp_m_end
    cbz     w10, .Lt0_cp_mod
    strb    w9, [x0], #1
    sub     w10, w10, #1
    b       .Lt0_cp_mod
.Lt0_cp_m_end:
    strb    wzr, [x0]

    add     x0, sp, #112
    mov     w10, #30
.Lt0_cp_tmp:
    ldrb    w9, [x25]
    cbz     w9, .Lt0_cp_t_end
    add     x25, x25, #1
    cmp     w9, #'\n'
    beq     .Lt0_cp_t_end
    cbz     w10, .Lt0_cp_tmp
    strb    w9, [x0], #1
    sub     w10, w10, #1
    b       .Lt0_cp_tmp
.Lt0_cp_t_end:
    strb    wzr, [x0]

    // Draw chip inner box
    mov     w0, #30
    mov     w1, w27
    mov     w2, #580
    mov     w3, #66
    ldr     w4, =0xFF39261A
    bl      ui_inner_box

    mov     w0, #44
    add     w1, w27, #10
    mov     x2, sp
    ldr     w3, =C_CYAN
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    // Optional right temp badge
    ldrb    w9, [sp, #112]
    cbz     w9, .Lt0_chip_mod_dr
    mov     w0, #596
    add     w1, w27, #10
    add     x2, sp, #112
    ldr     w3, =C_AMB
    mov     w4, #0x12
    mov     w5, #2                      // right align
    bl      ui_text

.Lt0_chip_mod_dr:
    mov     w0, #44
    add     w1, w27, #36
    add     x2, sp, #48
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    add     w27, w27, #74
    b       .Lt0_chip_row

.Lt0_bat_spec:
    // Battery spec footer: "Li-ion • Bonne • 32.1°C" + "Cap: 4650 / 5003 mAh • Cyc: 120"
    mov     w0, #4
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    bl      fmt_str
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x21, #184]             // tempDeciC
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc
    bl      fmt_str
    mov     w0, #32
    add     w1, w27, #6
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    // Line 2: Capacity / Health / Cycles
    mov     x0, sp
    ldr     x1, [x21, #224]             // chargeFullMah
    ldr     x9, [x21, #232]             // chargeDesignMah
    cmp     x1, #100
    blt     .Lt0_bs_cyc
    adr     x1, .Ls_cap_pfx
    bl      fmt_str
    ldr     x1, [x21, #224]
    mov     w2, #0
    bl      fmt_int
    ldr     x9, [x21, #232]
    cmp     x9, #100
    blt     .Lt0_bs_mah
    adr     x1, .Ls_slash
    bl      fmt_str
    ldr     x1, [x21, #232]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_mah_op
    bl      fmt_str
    ldr     x1, [x21, #224]
    mov     x10, #100
    mul     x1, x1, x10
    ldr     x9, [x21, #232]
    udiv    x1, x1, x9
    cmp     x1, #100
    csel    x1, x10, x1, gt
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_cl
    bl      fmt_str
    b       .Lt0_bs_cyc
.Lt0_bs_mah:
    adr     x1, .Ls_sp_mah
    bl      fmt_str
.Lt0_bs_cyc:
    ldr     x1, [x21, #240]             // cycleCount
    cmp     x1, #0
    blt     .Lt0_bs_dr
    adr     x1, .Ls_cyc_pfx
    bl      fmt_str
    ldr     x1, [x21, #240]
    mov     w2, #0
    bl      fmt_int
.Lt0_bs_dr:
    mov     w0, #32
    add     w1, w27, #32
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    add     w20, w20, w26
    add     w20, w20, #16
    mov     w0, w20

    add     sp, sp, #160
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size ui_draw_tab0, .-ui_draw_tab0

// ============================================================================
// ui_draw_flow_compact(x19=ctx, w0=topY)
// Pure-ASM Compact Energy Flow: [ENTREE/SANS-FIL] -> (PMIC RING) -> [BATTERIE] & [SYSTEME]
// ============================================================================
.type ui_draw_flow_compact, %function
ui_draw_flow_compact:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    sub     sp, sp, #64

    mov     w20, w0                     // topY
    adrp    x21, g_tel
    add     x21, x21, :lo12:g_tel
    ldr     x22, [x21, #0]              // telFlags
    add     w23, w20, #106              // cy

    tst     x22, #1                     // plugged?
    beq     .Lfc_disch

    // --- CHARGING COMPACT FLOW ---
    tst     x22, #2                     // wireless?
    ldr     w24, =C_VIO
    ldr     w9, =C_CYAN
    csel    w24, w24, w9, ne            // input accent

    // Wire 1: Input(198, cy) -> Ring(262, cy)
    ldr     x9, [x21, #24]              // pInMw
    cmp     x9, #50
    cset    w5, gt
    mov     w0, #198
    mov     w1, w23
    mov     w2, #258
    mov     w3, w23
    mov     w4, w24
    bl      ui_flow_wire

    // Wire 2 (Bezier): Ring(372, cy-12) -> Bat(442, topY+54)
    ldr     x9, [x21, #96]              // pBatMw (signed)
    cmp     x9, #0
    ldr     w25, =C_EMR
    ldr     w10, =C_COR
    csel    w25, w25, w10, ge
    cneg    x10, x9, lt
    mov     w5, #4                      // bezier
    cmp     x10, #20
    ble     .Lfc_w2_go
    orr     w5, w5, #1                  // active
    cmp     x9, #0
    bge     .Lfc_w2_go
    orr     w5, w5, #2                  // reverse!
.Lfc_w2_go:
    mov     w0, #372
    sub     w1, w23, #12
    mov     w2, #442
    add     w3, w20, #54
    mov     w4, w25
    bl      ui_flow_wire

    // Wire 3 (Bezier): Ring(372, cy+12) -> Sys(442, topY+158)
    ldr     x9, [x21, #128]             // pSysMw
    mov     w5, #4
    cmp     x9, #20
    ble     .Lfc_w3_go
    orr     w5, w5, #1
.Lfc_w3_go:
    mov     w0, #372
    add     w1, w23, #12
    mov     w2, #442
    add     w3, w20, #158
    ldr     w4, =C_AMB
    bl      ui_flow_wire

    // Box 1: ENTREE / SANS-FIL (x=30, y=cy-54, w=168, h=108)
    mov     w0, #30
    sub     w1, w23, #54
    mov     w2, #168
    mov     w3, #108
    mov     w4, w24
    bl      ui_inner_box
    mov     w0, #114
    sub     w1, w23, #40
    tst     x22, #2
    adr     x2, .Ls_wlc_box
    adr     x9, .Ls_in_box
    csel    x2, x2, x9, ne
    mov     w3, w24
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    tst     x22, #16
    beq     .Lfc_inw
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lfc_inw:
    ldr     x1, [x21, #24]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #114
    sub     w1, w23, #10
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #8]               // vInUv
    mov     x10, #5000
    add     x1, x1, x10
    mov     x10, #10000
    sdiv    x1, x1, x10
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'V'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #114
    add     w1, w23, #24
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    // Center: PMIC EFFICIENCY RING (cx=315, cy=cy, r=54)
    mov     w0, #315
    mov     w1, w23
    mov     w2, #54
    mov     w3, #5
    mov     w4, #-90
    mov     w5, #360
    ldr     w6, =C_TRACK
    bl      ui_ring_arc

    ldr     x24, [x21, #160]            // effPmicPermille
    cmp     x24, #0
    bge     .Lfc_eff_ok
    ldr     x24, [x21, #168]            // effGlobalPermille
.Lfc_eff_ok:
    cmp     x24, #1
    blt     .Lfc_ring_txt
    mov     w9, #360
    mul     w5, w24, w9
    mov     w10, #1000
    udiv    w5, w5, w10
    cmp     w5, #360
    csel    w5, w9, w5, gt
    ldr     w6, =C_EMR
    cmp     x24, #850
    bge     .Lfc_rc_ok
    ldr     w6, =C_CYAN
    cmp     x24, #700
    bge     .Lfc_rc_ok
    ldr     w6, =C_AMB
.Lfc_rc_ok:
    mov     w0, #315
    mov     w1, w23
    mov     w2, #54
    mov     w3, #5
    mov     w4, #-90
    bl      ui_ring_arc

.Lfc_ring_txt:
    mov     w0, #315
    sub     w1, w23, #30
    adr     x2, .Ls_pmic_eta
    ldr     w3, =C_SUB
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    cmp     x24, #0
    blt     .Lfc_eff_na
    tst     x22, #512
    beq     .Lfc_eff_v
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lfc_eff_v:
    mov     x1, x24
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    b       .Lfc_eff_dr
.Lfc_eff_na:
    adr     x1, .Ls_dash
    bl      fmt_str
.Lfc_eff_dr:
    mov     w0, #315
    sub     w1, w23, #6
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    // Loss below eff
    ldr     x1, [x21, #152]             // pLossMw
    cmp     x1, #0
    blt     .Lfc_boxes_r
    mov     x0, sp
    mov     w9, #'-'
    strb    w9, [x0], #1
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #315
    add     w1, w23, #18
    mov     x2, sp
    ldr     w3, =C_EMR
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

.Lfc_boxes_r:
    // Box 2 (Top Right): BATTERIE (x=442, y=topY+8, w=168, h=92)
    mov     w0, #442
    add     w1, w20, #8
    mov     w2, #168
    mov     w3, #92
    mov     w4, w25
    bl      ui_inner_box
    mov     w0, #526
    add     w1, w20, #18
    adr     x2, .Ls_bat_box
    mov     w3, w25
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #96]
    mov     w2, #1
    bl      fmt_watts
    mov     w0, #526
    add     w1, w20, #42
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #176]             // soc
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_pct_dot
    bl      fmt_str
    ldr     x1, [x21, #72]              // vBatUv
    mov     x10, #5000
    add     x1, x1, x10
    mov     x10, #10000
    sdiv    x1, x1, x10
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'V'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #526
    add     w1, w20, #74
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    // Box 3 (Bot Right): SYSTEME (x=442, y=topY+112, w=168, h=92)
    mov     w0, #442
    add     w1, w20, #112
    mov     w2, #168
    mov     w3, #92
    ldr     w4, =C_AMB
    bl      ui_inner_box
    mov     w0, #526
    add     w1, w20, #122
    adr     x2, .Ls_sys_box
    ldr     w3, =C_AMB
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    tst     x22, #32
    beq     .Lfc_sysw
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lfc_sysw:
    ldr     x1, [x21, #128]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #526
    add     w1, w20, #146
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #1
    bl      ui_text

    mov     w0, #526
    add     w1, w20, #178
    tst     x22, #32
    adr     x2, .Ls_est
    adr     x9, .Ls_conso_tel
    csel    x2, x2, x9, ne
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text
    b       .Lfc_done

    // --- DISCHARGING COMPACT FLOW ---
.Lfc_disch:
    ldr     x9, [x21, #136]             // pBatOutMw
    cmp     x9, #10
    cset    w5, gt
    mov     w0, #214
    mov     w1, w23
    mov     w2, #426
    mov     w3, w23
    ldr     w4, =C_COR
    bl      ui_flow_wire

    mov     w0, #320
    sub     w1, w23, #28
    adr     x2, .Ls_bo_lbl
    ldr     w3, =C_COR
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #80]              // iBatUa
    cmp     x1, #0
    cneg    x1, x1, lt
    mov     x10, #1000
    udiv    x1, x1, x10
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls_sp_ma
    bl      fmt_str
    mov     w0, #320
    add     w1, w23, #14
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    // Left: BATTERIE (x=30, y=cy-58, w=184, h=116)
    mov     w0, #30
    sub     w1, w23, #58
    mov     w2, #184
    mov     w3, #116
    ldr     w4, =C_COR
    bl      ui_inner_box
    mov     w0, #122
    sub     w1, w23, #42
    adr     x2, .Ls_bat_box
    ldr     w3, =C_COR
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #176]
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #122
    sub     w1, w23, #12
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #72]
    mov     x10, #5000
    add     x1, x1, x10
    mov     x10, #10000
    sdiv    x1, x1, x10
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    ldr     x1, [x21, #184]
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc
    bl      fmt_str
    mov     w0, #122
    add     w1, w23, #28
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    // Right: SYSTEME (x=426, y=cy-58, w=184, h=116)
    mov     w0, #426
    sub     w1, w23, #58
    mov     w2, #184
    mov     w3, #116
    ldr     w4, =C_AMB
    bl      ui_inner_box
    mov     w0, #518
    sub     w1, w23, #42
    adr     x2, .Ls_sys_box
    ldr     w3, =C_AMB
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #128]
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #518
    sub     w1, w23, #12
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x13
    mov     w5, #1
    bl      ui_text

    mov     w0, #518
    add     w1, w23, #28
    adr     x2, .Ls_conso_act
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

.Lfc_done:
    add     sp, sp, #64
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret
.size ui_draw_flow_compact, .-ui_draw_flow_compact

// ============================================================================
// ui_draw_flow_detailed(x19=ctx, w0=topY)
// Pure-ASM Detailed Electrical Routing Schematic (TCPC/Qi -> Buck + 2:1 Pump -> BATT-FET -> V_SYS + Fuel Gauge)!
// ============================================================================
.type ui_draw_flow_detailed, %function
ui_draw_flow_detailed:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    sub     sp, sp, #96

    mov     w20, w0                     // topY (height budget ~390px)
    adrp    x21, g_tel
    add     x21, x21, :lo12:g_tel
    ldr     x22, [x21, #0]              // telFlags

    // Source color: DIM if unplugged, VIOLET if wireless, CYAN if USB
    ldr     w24, =C_DIM
    tst     x22, #1
    beq     .Lfd_wires
    tst     x22, #2
    ldr     w24, =C_VIO
    ldr     w9, =C_CYAN
    csel    w24, w24, w9, ne

.Lfd_wires:
    // Bus Y = topY + 90; Conv boxes at topY + 114 (h=88); BATT-FET at topY + 234; Load boxes at topY + 266 (h=96)
    tst     x22, #1
    cset    w25, ne                     // srcActive (1 if plugged)
    // Trunk Source(320, topY+72) -> Bus(320, topY+90)
    mov     w0, #320
    add     w1, w20, #72
    mov     w2, #320
    add     w3, w20, #90
    mov     w4, w24
    mov     w5, w25
    bl      ui_flow_wire
    // Bus -> Buck left (170)
    mov     w0, #320
    add     w1, w20, #90
    mov     w2, #170
    add     w3, w20, #90
    mov     w4, w24
    mov     w5, w25
    bl      ui_flow_wire
    mov     w0, #170
    add     w1, w20, #90
    mov     w2, #170
    add     w3, w20, #114
    mov     w4, w24
    mov     w5, w25
    bl      ui_flow_wire

    // Bus -> Pump right (470)
    tst     x22, #2048                  // directPps
    cset    w9, ne
    and     w9, w9, w25
    mov     w0, #320
    add     w1, w20, #90
    mov     w2, #470
    add     w3, w20, #90
    ldr     w4, =C_CYAN
    mov     w5, w9
    bl      ui_flow_wire
    mov     w0, #470
    add     w1, w20, #90
    mov     w2, #470
    add     w3, w20, #114
    ldr     w4, =C_CYAN
    mov     w5, w9
    bl      ui_flow_wire

    // Buck(170, topY+202) -> V_SYS(170, topY+266)
    mov     w0, #170
    add     w1, w20, #202
    mov     w2, #170
    add     w3, w20, #266
    ldr     w4, =C_AMB
    mov     w5, w25
    bl      ui_flow_wire

    // Pump(470, topY+202) -> Bat(470, topY+266)
    tst     x22, #2048
    cset    w9, ne
    and     w9, w9, w25
    mov     w0, #470
    add     w1, w20, #202
    mov     w2, #470
    add     w3, w20, #266
    ldr     w4, =C_EMR
    mov     w5, w9
    bl      ui_flow_wire

    // BATT-FET horizontal bridge at y = topY + 234 (between x=170 and x=470)
    ldr     x9, [x21, #96]              // pBatMw
    cmp     x9, #100
    bge     .Lfd_fet_chg
    cmp     x9, #-30
    ble     .Lfd_fet_dis
    // Isolated / Bypass
    mov     w0, #170
    add     w1, w20, #234
    mov     w2, #470
    add     w3, w20, #234
    ldr     w4, =C_AMB
    mov     w5, #0
    bl      ui_flow_wire
    adr     x4, .Ls_fet_iso
    ldr     w5, =C_AMB
    b       .Lfd_fet_pill
.Lfd_fet_chg:
    mov     w0, #170
    add     w1, w20, #234
    mov     w2, #470
    add     w3, w20, #234
    ldr     w4, =C_EMR
    mov     w5, #1
    bl      ui_flow_wire
    adr     x4, .Ls_fet_cls
    ldr     w5, =C_EMR
    b       .Lfd_fet_pill
.Lfd_fet_dis:
    mov     w0, #170
    add     w1, w20, #234
    mov     w2, #470
    add     w3, w20, #234
    ldr     w4, =C_COR
    mov     w5, #3                      // active + reverse (Bat -> V_SYS)
    bl      ui_flow_wire
    adr     x4, .Ls_fet_pas
    ldr     w5, =C_COR
.Lfd_fet_pill:
    // Opaque dark pill backdrop so horizontal wire never overlaps BATT-FET text!
    stp     x4, x5, [sp, #64]
    mov     w0, #226
    add     w1, w20, #219
    mov     w2, #188
    mov     w3, #30
    mov     w4, #0
    bl      ui_inner_box
    ldp     x4, x5, [sp, #64]
    mov     w0, #226
    add     w1, w20, #219
    mov     w2, #188
    mov     w3, #30
    mov     w6, #0
    bl      ui_pill

    // ROW 1: SOURCE BOX (x=60, y=topY+4, w=520, h=68)
    mov     w0, #60
    add     w1, w20, #4
    mov     w2, #520
    mov     w3, #68
    mov     w4, w24
    bl      ui_inner_box

    mov     x0, sp
    tst     x22, #2
    beq     .Lfd_src_usb
    adr     x1, .Ls_qi_pfx
    bl      fmt_str
    mov     w0, #12                     // chipWlc
    bl      get_str
    mov     x1, x0
    mov     x0, sp
    adr     x9, .Ls_qi_pfx
    // append chipWlc after prefix
    mov     x0, sp
    mov     x1, x9
    bl      fmt_str
    mov     x23, x0
    mov     w0, #12
    bl      get_str
    mov     x1, x0
    mov     x0, x23
    bl      fmt_str
    b       .Lfd_src_t_dr
.Lfd_src_usb:
    adr     x1, .Ls_usb_pfx
    bl      fmt_str
    mov     x23, x0
    mov     w0, #7                      // chipTcpc
    bl      get_str
    mov     x1, x0
    mov     x0, x23
    bl      fmt_str
.Lfd_src_t_dr:
    mov     w0, #320
    add     w1, w20, #12
    mov     x2, sp
    mov     w3, w24
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    // Source live values: "9.02V • 1.85A • 16.7 W"
    mov     x0, sp
    tst     x22, #1
    beq     .Lfd_src_off
    ldr     x1, [x21, #8]
    mov     x10, #5000
    add     x1, x1, x10
    mov     x10, #10000
    sdiv    x1, x1, x10
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_v_dot
    bl      fmt_str
    ldr     x1, [x21, #16]
    mov     w2, #0
    bl      fmt_curr
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x21, #24]
    mov     w2, #0
    bl      fmt_watts
    b       .Lfd_src_v_dr
.Lfd_src_off:
    adr     x1, .Ls_unplug_0w
    bl      fmt_str
.Lfd_src_v_dr:
    mov     w0, #320
    add     w1, w20, #38
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    // ROW 2 LEFT: PMIC BUCK (x=28, y=topY+114, w=284, h=88)
    mov     w0, #28
    add     w1, w20, #114
    mov     w2, #284
    mov     w3, #88
    ldr     w4, =C_EMR
    bl      ui_inner_box
    mov     w0, #170
    add     w1, w20, #122
    adr     x2, .Ls_buck_t
    ldr     w3, =C_EMR
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text
    mov     w0, #8                      // chipBuck
    bl      get_str
    mov     x2, x0
    mov     w0, #170
    add     w1, w20, #144
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text
    // PMIC temp + eff
    mov     x0, sp
    ldr     x1, [x21, #352]             // tel[44] = tempPmicDeciC
    cmp     x1, #-500
    blt     .Lfd_bk_notmp
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc_dot
    bl      fmt_str
.Lfd_bk_notmp:
    adr     x1, .Ls_eta_sp
    bl      fmt_str
    ldr     x1, [x21, #160]
    cmp     x1, #0
    blt     .Lfd_bk_dr
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
.Lfd_bk_dr:
    mov     w0, #170
    add     w1, w20, #170
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    // ROW 2 RIGHT: POMPE 2:1 (x=328, y=topY+114, w=284, h=88)
    mov     w0, #328
    add     w1, w20, #114
    mov     w2, #284
    mov     w3, #88
    tst     x22, #2048
    ldr     w4, =C_CYAN
    ldr     w9, =C_DIM
    csel    w4, w4, w9, ne
    bl      ui_inner_box
    mov     w0, #470
    add     w1, w20, #122
    adr     x2, .Ls_pump_t
    tst     x22, #2048
    ldr     w3, =C_CYAN
    ldr     w9, =C_SUB
    csel    w3, w3, w9, ne
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text
    mov     w0, #9                      // chipPump
    bl      get_str
    mov     x2, x0
    mov     w0, #470
    add     w1, w20, #144
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text
    mov     x0, sp
    ldr     x1, [x21, #360]             // tel[45] = tempPumpDeciC
    cmp     x1, #-500
    blt     .Lfd_pmp_st
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls_degc_dot
    bl      fmt_str
.Lfd_pmp_st:
    tst     x22, #2048
    adr     x1, .Ls_act_96
    adr     x9, .Ls_veille
    csel    x1, x1, x9, ne
    bl      fmt_str
    mov     w0, #470
    add     w1, w20, #170
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    // ROW 3 LEFT: RAIL SYSTEME V_SYS (x=28, y=topY+266, w=284, h=96)
    mov     w0, #28
    add     w1, w20, #266
    mov     w2, #284
    mov     w3, #96
    ldr     w4, =C_AMB
    bl      ui_inner_box
    mov     w0, #170
    add     w1, w20, #274
    adr     x2, .Ls_vsys_t
    ldr     w3, =C_AMB
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     w0, #11                     // chipSoc
    bl      get_str
    mov     x2, x0
    mov     w0, #170
    add     w1, w20, #296
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #128]             // pSysMw
    mov     w2, #0
    bl      fmt_watts
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    tst     x22, #1024                  // vSysMeasured
    bne     .Lfd_vsys_v
    mov     w9, #'~'
    strb    w9, [x0], #1
.Lfd_vsys_v:
    ldr     x1, [x21, #216]             // tel[27] = vSysUv
    mov     x10, #5000
    add     x1, x1, x10
    mov     x10, #10000
    sdiv    x1, x1, x10
    mov     w2, #2
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'V'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #170
    add     w1, w20, #326
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    // ROW 3 RIGHT: FUEL GAUGE • BATTERIE (x=328, y=topY+266, w=284, h=96)
    mov     w0, #328
    add     w1, w20, #266
    mov     w2, #284
    mov     w3, #96
    ldr     x9, [x21, #96]
    cmp     x9, #0
    ldr     w4, =C_EMR
    ldr     w10, =C_COR
    csel    w4, w4, w10, ge
    bl      ui_inner_box
    mov     w0, #470
    add     w1, w20, #274
    adr     x2, .Ls_fg_t
    ldr     w3, =C_EMR
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    mov     w0, #10                     // chipFg
    bl      get_str
    mov     x2, x0
    mov     w0, #470
    add     w1, w20, #296
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    ldr     x1, [x21, #96]
    mov     w2, #1
    bl      fmt_watts
    adr     x1, .Ls_dot_sp
    bl      fmt_str
    ldr     x1, [x21, #176]             // soc
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #470
    add     w1, w20, #326
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text

    // Footer routing summary line
    mov     w0, #320
    add     w1, w20, #372
    tst     x22, #1
    beq     .Lfd_rt_bat
    tst     x22, #2
    bne     .Lfd_rt_qi
    tst     x22, #2048
    bne     .Lfd_rt_pps
    adr     x2, .Ls_rt_usb
    b       .Lfd_rt_dr
.Lfd_rt_qi:
    adr     x2, .Ls_rt_qi
    b       .Lfd_rt_dr
.Lfd_rt_pps:
    adr     x2, .Ls_rt_pps
    b       .Lfd_rt_dr
.Lfd_rt_bat:
    adr     x2, .Ls_rt_bat
.Lfd_rt_dr:
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    add     sp, sp, #96
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret
.size ui_draw_flow_detailed, .-ui_draw_flow_detailed

// ============================================================================
// ui_draw_live_chart90(x19=ctx, w0=topY)
// Pure-ASM Signed 90-sample Live Power Chart (In Cyan, Bat+ Emerald / Bat- Coral, Sys Amber)
// ============================================================================
.type ui_draw_live_chart90, %function
ui_draw_live_chart90:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    sub     sp, sp, #48

    mov     w20, w0                     // topY (plot area: x=76..608 [w=532], y=topY+24..topY+184 [h=160])

    // Legend row
    mov     w0, #82
    add     w1, w20, #7
    mov     w2, #5
    ldr     w3, =C_CYAN
    bl      ui_circle
    mov     w0, #94
    mov     w1, w20
    adr     x2, .Ls_lg_in
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     w0, #220
    add     w1, w20, #7
    mov     w2, #5
    ldr     w3, =C_EMR
    bl      ui_circle
    mov     w0, #232
    mov     w1, w20
    adr     x2, .Ls_lg_bat
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     w0, #390
    add     w1, w20, #7
    mov     w2, #5
    ldr     w3, =C_AMB
    bl      ui_circle
    mov     w0, #402
    mov     w1, w20
    adr     x2, .Ls_lg_sys
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    // Scan min/max mW across g_ch_cnt samples
    adrp    x9, g_ch_cnt
    ldr     w21, [x9, :lo12:g_ch_cnt]   // count
    adrp    x9, g_ch_head
    ldr     w22, [x9, :lo12:g_ch_head]  // head

    mov     w23, #2000                  // maxPosMw (>= 2W)
    mov     w24, #0                     // maxNegMw (>= 0)
    adrp    x10, g_ch_in
    add     x10, x10, :lo12:g_ch_in
    adrp    x11, g_ch_bat
    add     x11, x11, :lo12:g_ch_bat
    adrp    x12, g_ch_sys
    add     x12, x12, :lo12:g_ch_sys

    mov     w13, #0
.Lc90_mm:
    cmp     w13, w21
    bge     .Lc90_mm_ok
    sub     w14, w22, w21
    add     w14, w14, w13
    add     w14, w14, #90
    mov     w15, #90
    udiv    w16, w14, w15
    msub    w14, w16, w15, w14          // idx = (head - cnt + i + 90) % 90
    ldr     w0, [x10, x14, lsl #2]
    ldr     w1, [x11, x14, lsl #2]
    ldr     w2, [x12, x14, lsl #2]
    cmp     w0, w23
    csel    w23, w0, w23, gt
    cmp     w1, w23
    csel    w23, w1, w23, gt
    cmp     w2, w23
    csel    w23, w2, w23, gt
    neg     w3, w1
    cmp     w3, w24
    csel    w24, w3, w24, gt
    add     w13, w13, #1
    b       .Lc90_mm

.Lc90_mm_ok:
    // Snap posTop to even 2000mW step, negBot to 1000mW step if > 100mW
    add     w23, w23, w23, lsr #3       // *1.125
    mov     w9, #2000
    add     w23, w23, #1999
    udiv    w23, w23, w9
    mul     w23, w23, w9                // posTopMw
    cmp     w24, #100
    blt     .Lc90_no_neg
    add     w24, w24, w24, lsr #3
    mov     w9, #1000
    add     w24, w24, #999
    udiv    w24, w24, w9
    mul     w24, w24, w9                // negBotMw
    b       .Lc90_grid
.Lc90_no_neg:
    mov     w24, #0

.Lc90_grid:
    // plotTop = topY + 26, plotH = 156, plotBot = topY + 182
    // yZero = plotTop + (156 * posTopMw) / (posTopMw + negBotMw)
    add     w25, w23, w24               // totalRangeMw
    mov     w9, #156
    mul     w10, w23, w9
    udiv    w26, w10, w25
    add     w26, w26, w20
    add     w26, w26, #26               // w26 = yZero!

    // Top grid line + label
    mov     w0, #76
    add     w1, w20, #26
    mov     w2, #532
    mov     w3, #1
    ldr     w4, =C_TRACK
    bl      ui_fill_rect
    mov     x0, sp
    mov     w10, #1000
    udiv    w1, w23, w10
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #70
    add     w1, w20, #19
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    // 0W baseline
    mov     w0, #76
    mov     w1, w26
    mov     w2, #532
    mov     w3, #1
    ldr     w4, =C_ZERO
    bl      ui_fill_rect
    mov     w0, #70
    sub     w1, w26, #7
    adr     x2, .Ls_0w
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    // Bottom -negBot label if negBot > 0
    cbz     w24, .Lc90_curves
    mov     w0, #76
    add     w1, w20, #182
    mov     w2, #532
    mov     w3, #1
    ldr     w4, =C_TRACK
    bl      ui_fill_rect
    mov     x0, sp
    mov     w9, #'-'
    strb    w9, [x0], #1
    mov     w10, #1000
    udiv    w1, w24, w10
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #70
    add     w1, w20, #175
    mov     x2, sp
    ldr     w3, =C_COR
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

.Lc90_curves:
    cmp     w21, #2
    blt     .Lc90_done

    // Draw 3 curves (w27 = series 0:In Cyan, 1:Bat signed Emr/Cor, 2:Sys Amber)
    mov     w27, #0
.Lc90_sloop:
    cmp     w27, #3
    bge     .Lc90_done
    adrp    x9, g_ch_in
    add     x9, x9, :lo12:g_ch_in
    cmp     w27, #1
    bne     .Lc90_s_chk2
    adrp    x9, g_ch_bat
    add     x9, x9, :lo12:g_ch_bat
    b       .Lc90_s_ptr_ok
.Lc90_s_chk2:
    cmp     w27, #2
    bne     .Lc90_s_ptr_ok
    adrp    x9, g_ch_sys
    add     x9, x9, :lo12:g_ch_sys
.Lc90_s_ptr_ok:
    fmov    d24, x9                     // arr ptr

    mov     w13, #0                     // i = 0..count-1
    fmov    s25, w13
.Lc90_pt:
    fmov    w13, s25
    cmp     w13, w21
    bge     .Lc90_snext
    sub     w14, w22, w21
    add     w14, w14, w13
    add     w14, w14, #90
    mov     w15, #90
    udiv    w16, w14, w15
    msub    w14, w16, w15, w14

    fmov    x9, d24
    ldr     w10, [x9, x14, lsl #2]      // valMw (signed)
    // x = 76 + (90 - count + i) * 532 / 89
    mov     w11, #90
    sub     w11, w11, w21
    add     w11, w11, w13
    mov     w12, #532
    mul     w11, w11, w12
    mov     w12, #89
    udiv    w2, w11, w12
    add     w2, w2, #76                 // curX

    // y = yZero - (valMw * 156) / totalRangeMw
    mov     w12, #156
    smull   x11, w10, w12
    sxtw    x12, w25
    sdiv    x11, x11, x12
    sub     w3, w26, w11                // curY

    cbz     w13, .Lc90_save_prev
    fmov    w0, s26                     // prevX
    fmov    w1, s27                     // prevY
    fmov    s26, w2
    fmov    s27, w3

    // Pick color: series 0=Cyan, 1=(val<0 ? Coral : Emerald), 2=Amber
    ldr     w4, =C_CYAN
    cmp     w27, #2
    bne     .Lc90_c1
    ldr     w4, =C_AMB
    b       .Lc90_dr_seg
.Lc90_c1:
    cmp     w27, #1
    bne     .Lc90_dr_seg
    cmp     w10, #0
    ldr     w4, =C_EMR
    ldr     w15, =C_COR
    csel    w4, w4, w15, ge
    // Also draw soft downward Coral fill column when discharging (val < 0)!
    bge     .Lc90_dr_seg
    fmov    s20, w0
    fmov    s21, w1
    fmov    s22, w2
    fmov    s23, w3
    // fill rect [prevX..curX, yZero..curY] alpha 0x28 Coral
    sub     w2, w2, w0
    cmp     w2, #1
    mov     w9, #1
    csel    w2, w9, w2, lt
    sub     w3, w3, w26
    mov     w1, w26
    ldr     w4, =0x285E3FF4
    bl      ui_fill_rect
    fmov    w0, s20
    fmov    w1, s21
    fmov    w2, s22
    fmov    w3, s23
    ldr     w4, =C_COR
.Lc90_dr_seg:
    mov     w5, #3
    bl      ui_line
    b       .Lc90_pt_next

.Lc90_save_prev:
    fmov    s26, w2
    fmov    s27, w3
.Lc90_pt_next:
    fmov    w13, s25
    add     w13, w13, #1
    fmov    s25, w13
    b       .Lc90_pt

.Lc90_snext:
    add     w27, w27, #1
    b       .Lc90_sloop

.Lc90_done:
    add     sp, sp, #48
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size ui_draw_live_chart90, .-ui_draw_live_chart90

// ============================================================================
// READ-ONLY STRINGS & CONSTANTS
// ============================================================================
.section .rodata
.align 4
.Lf_001:      .float 0.001
.Ls_reborne:  .asciz "REBORNE"
.Ls_notif:    .asciz "NOTIF"
.Ls_notif_on: .asciz "NOTIF ON"
.Ls_gear:     .asciz "⚙"
.Ls_tab0:     .asciz "⚡ Charge & Flux"
.Ls_tab1:     .asciz "Conso & Hist."
.Ls_shiz_t:   .asciz "Mode capteur complet (Shizuku)"
.Ls_shiz_d:   .asciz "Modèle calibré (~) • 1 tap pour VBUS"
.Ls_shiz_btn: .asciz "ACTIVER"
.Ls_hdr_flow: .asciz "FLUX D'ÉNERGIE & ROUTAGE"
.Ls_det_on:   .asciz "DÉTAIL ON"
.Ls_det_off:  .asciz "+ DÉTAIL"
.Ls_throt_pfx:.asciz "⚠ CHARGE BRIDÉE (-"
.Ls_pct_end:  .asciz "%)"
.Ls_in_hdr:   .asciz "ENTRÉE (BORNE)"
.Ls_out_hdr:  .asciz "SORTIE (BATTERIE)"
.Ls_lbl_v:    .asciz "Tension"
.Ls_lbl_i:    .asciz "Courant"
.Ls_lbl_p:    .asciz "Puissance"
.Ls_lbl_r:    .asciz "Résistance int."
.Ls_sp_w:     .asciz " W"
.Ls_sp_v:     .asciz " V"
.Ls_sp_a:     .asciz " A"
.Ls_sp_ma:    .asciz " mA"
.Ls_sp_mohm:  .asciz " mΩ"
.Ls_0000v:    .asciz "0.000 V"
.Ls_dash_v:   .asciz "— V"
.Ls_0ma:      .asciz "0 mA"
.Ls_000w:     .asciz "0.00 W"
.Ls_dash_mo:  .asciz "— mΩ"
.Ls_dash:     .asciz "—"
.Ls_max_sp:   .asciz "Max "
.Ls_v_real:   .asciz "V (réel)"
.Ls_vbus_real:.asciz "VBUS réel"
.Ls_vbus_nom: .asciz "Nominal (OEM)"
.Ls_unplug:   .asciz "Débranché"
.Ls_unplug_0w:.asciz "DÉBRANCHÉ • 0.00 W"
.Ls_pct_dot:  .asciz "% • "
.Ls_v_dot:    .asciz "V • "
.Ls_degc:     .asciz "°C"
.Ls_degc_dot: .asciz "°C • "
.Ls_pct_h:    .asciz "%/h"
.Ls_dot_sp:   .asciz " • "
.Ls_sys_hdr:  .asciz "CONSO SYSTÈME & RENDEMENT"
.Ls_sys_lbl:  .asciz "PUISSANCE TEL"
.Ls_bo_lbl:   .asciz "SORTIE BATTERIE"
.Ls_ef_pmic:  .asciz "REND. PMIC"
.Ls_ef_glob:  .asciz "REND. GLOBAL"
.Ls_ef_loss:  .asciz "PERTES"
.Ls_bar_leg:  .asciz "Vert: Bat  •  Ambre: Sys  •  Violet: Pertes"
.Ls_ch90_hdr: .asciz "HISTORIQUE PUISSANCE LIVE (90s)"
.Ls_lg_in:    .asciz "Entrée"
.Ls_lg_bat:   .asciz "Bat +/-"
.Ls_lg_sys:   .asciz "Système"
.Ls_0w:       .asciz "0W"
.Ls_proto_hdr:.asciz "PROTOCOLES NÉGOCIÉS"
.Ls_hw_hdr:   .asciz "PUCES MATÉRIELLES & BATTERIE"
.Ls_cap_pfx:  .asciz "Cap: "
.Ls_slash:    .asciz " / "
.Ls_mah_op:   .asciz " mAh ("
.Ls_pct_cl:   .asciz "%)"
.Ls_sp_mah:   .asciz " mAh"
.Ls_cyc_pfx:  .asciz " • Cyc: "
.Ls_in_box:   .asciz "ENTRÉE"
.Ls_wlc_box:  .asciz "SANS-FIL"
.Ls_bat_box:  .asciz "BATTERIE"
.Ls_sys_box:  .asciz "SYSTÈME"
.Ls_pmic_eta: .asciz "PMIC η"
.Ls_est:      .asciz "estimé"
.Ls_conso_tel:.asciz "conso tel"
.Ls_conso_act:.asciz "conso active"
.Ls_fet_iso:  .asciz "BATT-FET ISOLÉ"
.Ls_fet_cls:  .asciz "BATT-FET FERMÉ"
.Ls_fet_pas:  .asciz "BATT-FET PASSANT"
.Ls_qi_pfx:   .asciz "SANS-FIL • "
.Ls_usb_pfx:  .asciz "USB-C • "
.Ls_buck_t:   .asciz "PMIC BUCK DC-DC"
.Ls_pump_t:   .asciz "POMPE CHARGE 2:1"
.Ls_vsys_t:   .asciz "RAIL V_SYS"
.Ls_fg_t:     .asciz "FUEL GAUGE • BAT"
.Ls_eta_sp:   .asciz "η "
.Ls_act_96:   .asciz "ACTIF ~96%"
.Ls_veille:   .asciz "EN VEILLE"
.Ls_rt_usb:   .asciz "USB-C → Buck → V_SYS + BATT-FET → Bat"
.Ls_rt_qi:    .asciz "Bobine Qi → Buck → V_SYS + BATT-FET → Bat"
.Ls_rt_pps:   .asciz "PPS → Pompe 2:1 → Bat | Buck → V_SYS"
.Ls_rt_bat:   .asciz "Cellule → Fuel Gauge → BATT-FET → V_SYS"

// ============================================================================
// SHARED GLOBAL STATE (.bss — zero APK disk size!)
// ============================================================================
.bss
.align 4
.global g_win, g_w, g_h, g_scr_w, g_scr_h, g_top_in, g_bot_in
.global g_prefs_flags, g_ov_alpha, g_poll_ms, g_phase_milli
.global g_scroll_y, g_max_scroll, g_hit_cnt, g_hits
.global g_has_tel, g_tel, g_str_off, g_str
.global g_h_start, g_h_end, g_h_cnt, g_h_bytes, g_h_ridx, g_h_mode, g_h_flat
.global g_c_flags, g_c_total, g_c_scnt, g_c_acnt, g_c_vals, g_c_off, g_c_str
.hidden g_win, g_w, g_h, g_scr_w, g_scr_h, g_top_in, g_bot_in
.hidden g_prefs_flags, g_ov_alpha, g_poll_ms, g_phase_milli
.hidden g_scroll_y, g_max_scroll, g_hit_cnt, g_hits
.hidden g_has_tel, g_tel, g_str_off, g_str
.hidden g_h_start, g_h_end, g_h_cnt, g_h_bytes, g_h_ridx, g_h_mode, g_h_flat
.hidden g_c_flags, g_c_total, g_c_scnt, g_c_acnt, g_c_vals, g_c_off, g_c_str

g_win:          .skip 8
g_w:            .skip 4
g_h:            .skip 4
g_scr_w:        .skip 4
g_scr_h:        .skip 4
g_top_in:       .skip 4
g_bot_in:       .skip 4
g_prefs_flags:  .skip 4
g_ov_alpha:     .skip 4
g_poll_ms:      .skip 4
g_phase_milli:  .skip 4
g_scroll_y:     .skip 4
g_max_scroll:   .skip 4
g_tx0:          .skip 4
g_ty0:          .skip 4
g_ty_prev:      .skip 4
g_t_moved:      .skip 4
g_t_slider:     .skip 4
g_sl_x:         .skip 4
g_sl_w:         .skip 4
g_hit_cnt:      .skip 4
g_hits:         .skip 800               // 40 * 20 bytes

g_has_tel:      .skip 4
.align 3
g_tel:          .skip 384               // 48 longs
g_str_off:      .skip 64                // 16 ints
g_str:          .skip 2048

g_ch_head:      .skip 4
g_ch_cnt:       .skip 4
g_ch_in:        .skip 360               // 90 ints
g_ch_bat:       .skip 360
g_ch_sys:       .skip 360

g_h_start:      .skip 4
g_h_end:        .skip 4
g_h_cnt:        .skip 4
g_h_bytes:      .skip 4
g_h_ridx:       .skip 4
g_h_mode:       .skip 4
g_h_flat:       .skip 5808              // 121 * 12 * 4 bytes

g_c_flags:      .skip 4
g_c_total:      .skip 4
g_c_scnt:       .skip 4
g_c_acnt:       .skip 4
g_c_vals:       .skip 128               // 32 ints
g_c_off:        .skip 68                // 17 ints
g_c_str:        .skip 1024

.section .note.GNU-stack,"",%progbits
