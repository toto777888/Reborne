// Reborne Pure-ASM HD Native UI Engine — Tab 1 (Usage & History) & Settings Modal (AArch64)
// 1080p HD direct ANativeWindow rendering with 8-bit anti-aliased Roboto & SDF shapes.

.text
.align 4

// Exact Original Reborne Color Palette (ABGR8888 little-endian)
.equ C_BG_DARK,    0xFF130906
.equ C_BG_AMOLED,  0xFF000000
.equ C_CARD_DARK,  0xFF21130D
.equ C_CARD_AMOL,  0xFF000000
.equ C_IN_DARK,    0xFF1A0F0A
.equ C_IN_AMOL,    0xFF0C0705
.equ C_BRD_DARK,   0xFF3B291E
.equ C_BRD_AMOL,   0xFF32231A
.equ C_TRACK,      0xFF332319
.equ C_GRID,       0xFF2A1D15
.equ C_ZERO,       0xFF554133
.equ C_TXT,        0xFFFCFAF8
.equ C_SUB,        0xFFB8A394
.equ C_DIM,        0xFF8B7464
.equ C_CYAN,       0xFFEED322
.equ C_EMR,        0xFF81B910
.equ C_AMB,        0xFF0B9EF5
.equ C_COR,        0xFF5E3FF4
.equ C_VIO,        0xFFF755A8
.equ C_LIME,       0xFF16CC84
.equ C_BLUE,       0xFFF6823B
.equ C_INDIGO,     0xFFF16663
.equ C_PINK,       0xFF9948EC

// Helper: fmt_hhmm(x0=dst, w1=localEpochSec) -> x0=endPtr
.type fmt_hhmm, %function
fmt_hhmm:
    ldr     w9, =86400
    udiv    w10, w1, w9
    msub    w1, w10, w9, w1
    mov     w9, #3600
    udiv    w10, w1, w9                 // hh
    msub    w1, w10, w9, w1
    mov     w9, #60
    udiv    w11, w1, w9                 // mm
    mov     w9, #10
    udiv    w12, w10, w9
    msub    w13, w12, w9, w10
    add     w12, w12, #'0'
    add     w13, w13, #'0'
    strb    w12, [x0], #1
    strb    w13, [x0], #1
    mov     w12, #':'
    strb    w12, [x0], #1
    udiv    w12, w11, w9
    msub    w13, w12, w9, w11
    add     w12, w12, #'0'
    add     w13, w13, #'0'
    strb    w12, [x0], #1
    strb    w13, [x0], #1
    strb    wzr, [x0]
    ret
.size fmt_hhmm, .-fmt_hhmm

// Helper: draw_toggle_switch(x19=ctx, w0=x, w1=y, w2=isOn, w3=accentCol, w4=actionId)
// Modern iOS/Material AA rounded toggle switch (w=108, h=56, r=28) with crisp white knob!
.type draw_toggle_switch, %function
draw_toggle_switch:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]

    mov     w20, w0                     // x
    mov     w21, w1                     // y
    mov     w22, w2                     // isOn
    mov     w23, w3                     // accentCol
    mov     w24, w4                     // actionId

    cbnz    w22, .Lsw_on
    ldr     w5, =C_TRACK
    ldr     w6, =C_BRD_DARK
    b       .Lsw_track
.Lsw_on:
    and     w9, w23, #0x00FFFFFF
    ldr     w10, =0x55000000
    orr     w5, w9, w10
    mov     w6, w23
.Lsw_track:
    mov     w0, w20
    mov     w1, w21
    mov     w2, #108
    mov     w3, #56
    mov     w4, #28
    bl      ui_rrect

    // Crisp AA circle thumb (r=20)
    cbnz    w22, .Lsw_knob_r
    add     w0, w20, #28
    ldr     w3, =C_SUB
    b       .Lsw_knob_dr
.Lsw_knob_r:
    add     w0, w20, #80
    ldr     w3, =C_TXT
.Lsw_knob_dr:
    add     w1, w21, #28
    mov     w2, #20
    bl      ui_circle

    // Generous touch hit-box
    sub     w0, w20, #16
    sub     w1, w21, #12
    mov     w2, #140
    mov     w3, #80
    mov     w4, w24
    bl      ui_hit_add

    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret
.size draw_toggle_switch, .-draw_toggle_switch

// ============================================================================
// render_tab1(x19=ctx, w0=startY) — Exact Original Design Tab 1
// ============================================================================
.global render_tab1
.type render_tab1, %function
render_tab1:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    stp     x28, xzr, [sp, #80]
    sub     sp, sp, #256

    mov     w20, w0                     // y cursor
    mov     w21, w0                     // startY
    adrp    x22, g_tel
    add     x22, x22, :lo12:g_tel
    ldr     x23, [x22, #0]              // tel[0] flags

    // ========================================================================
    // CARD 1: CONSO TEMPS RÉEL PAR COMPOSANT / REAL-TIME POWER BY COMPONENT
    // Interactive: tapping any of the 8 components expands its per-app drawer!
    // ========================================================================
    adrp    x9, g_c_flags
    ldr     w9, [x9, :lo12:g_c_flags]
    lsr     w10, w9, #8
    and     w10, w10, #15               // selComp (0=none, 1..8=comp 0..7)
    lsr     w11, w9, #12
    and     w11, w11, #15               // compCnt (0..5)
    cmp     w11, #5
    mov     w12, #5
    csel    w11, w12, w11, gt
    str     w10, [sp, #232]             // [sp+232] = selComp
    str     w11, [sp, #236]             // [sp+236] = compCnt
    mov     w13, #802                   // base Card 1 height
    cbz     w10, .Lt1_c1h_st
    cmp     w11, #1
    mov     w12, #1
    csel    w12, w12, w11, lt           // rows = max(1, compCnt)
    mov     w14, #74
    mul     w12, w12, w14
    add     w12, w12, #92               // drawerH = 92 + rows*74
    str     w12, [sp, #244]             // [sp+244] = drawerH
    add     w13, w13, w12
    add     w13, w13, #24               // card1H = 802 + drawerH + 24
.Lt1_c1h_st:
    str     w13, [sp, #240]             // [sp+240] = card1H

    mov     w0, #36
    mov     w1, w20
    mov     w2, #1008
    mov     w3, w13
    mov     w4, #0
    bl      ui_card

    mov     w0, #72
    add     w1, w20, #34
    adr     x2, .Ls1_sub_hdr
    ldr     w3, =C_CYAN
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    // Calibration badge pill (AUTO-CALIBRÉ / AUTO-CALIBRATED / POWER PROFILE) — crisp Style 5 (24px Bold)
    tst     x23, #4096
    ldr     w5, =C_AMB
    ldr     w9, =C_EMR
    csel    w25, w9, w5, ne
    mov     w0, #740
    add     w1, w20, #22
    mov     w2, #270
    mov     w3, #52
    mov     w4, #26
    mov     w5, w25
    bl      ui_tint_box
    mov     w0, #875
    add     w1, w20, #35
    tst     x23, #4096
    adr     x2, .Ls1_pp
    adr     x9, .Ls1_cal
    csel    x2, x9, x2, ne
    mov     w3, w25
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    // Sum 8 live subsystems (tel[32..39]) -> x24
    mov     x24, #0
    mov     w9, #0
.Lt1_sum:
    add     w10, w9, #32
    ldr     x11, [x22, w10, uxtw #3]
    cmp     x11, #0
    csel    x11, xzr, x11, lt
    add     x24, x24, x11
    add     w9, w9, #1
    cmp     w9, #8
    blt     .Lt1_sum

    // Silky AA SDF Donut (cx=232, cy=y+296, rMid=140, halfThick=21)
    mov     w0, #232
    add     w1, w20, #296
    mov     w2, #140
    mov     w3, #21
    mov     w4, #0
    mov     w5, #360
    ldr     w6, =C_TRACK
    bl      ui_ring_arc

    // 100% Closed 360° Donut: track cumulative mW so sum of sweeps ALWAYS equals 360° exact!
    cbz     x24, .Lt1_donut_txt
    mov     w25, #-90                   // curDeg (-90 .. +270)
    mov     w26, #0                     // idx 0..7
    mov     x28, #0                     // cumMw
    adrp    x27, .Lsub_colors
    add     x27, x27, :lo12:.Lsub_colors
.Lt1_dseg:
    cmp     w26, #8
    bge     .Lt1_donut_txt
    add     w9, w26, #32
    ldr     x10, [x22, w9, uxtw #3]
    cmp     x10, #1
    blt     .Lt1_dnext
    add     x28, x28, x10               // cumMw += mw
    // endDeg = -90 + (cumMw * 360 + total/2) / total (clamped to 270)
    mov     x11, #360
    mul     x12, x28, x11
    add     x12, x12, x24, lsr #1
    udiv    x12, x12, x24
    sub     w12, w12, #90
    cmp     w12, #270
    mov     w13, #270
    csel    w12, w13, w12, gt           // endDeg <= 270
    subs    w10, w12, w25               // sweepDeg = endDeg - curDeg
    ble     .Lt1_dnext
    mov     w0, #232
    add     w1, w20, #296
    mov     w2, #140
    mov     w3, #21
    mov     w4, w25
    mov     w5, w10
    ldr     w6, [x27, w26, uxtw #2]
    fmov    s20, w12                    // save endDeg
    bl      ui_ring_arc
    fmov    w25, s20                    // curDeg = endDeg
.Lt1_dnext:
    add     w26, w26, #1
    b       .Lt1_dseg

.Lt1_donut_txt:
    mov     x0, sp
    ldr     x1, [x22, #128]             // pSysMw
    cmp     x1, #1
    csel    x1, x24, x1, lt
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #232
    add     w1, w20, #260
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #1
    bl      ui_text

    mov     w0, #232
    add     w1, w20, #318
    adr     x2, .Ls1_sys
    ldr     w3, =C_SUB
    mov     w4, #5
    mov     w5, #1
    bl      ui_text_tr

    // Top 4 Detailed Component Rows (x=434..1006, y+116 + i*92)
    adrp    x27, .Lsub_colors
    add     x27, x27, :lo12:.Lsub_colors
    mov     w26, #0
.Lt1_top4:
    cmp     w26, #4
    bge     .Lt1_bot4
    mov     w9, #92
    mul     w25, w26, w9
    add     w25, w25, w20
    add     w25, w25, #116              // rowY
    ldr     w28, [x27, w26, uxtw #2]    // color

    // Highlight selected top-4 component row & register click hit-target (40..43)
    ldr     w9, [sp, #232]
    add     w10, w26, #1
    cmp     w9, w10
    bne     .Lt1_t4_nohl
    mov     w0, #426
    sub     w1, w25, #8
    mov     w2, #592
    mov     w3, #86
    mov     w4, #20
    mov     w5, w28
    bl      ui_tint_box
.Lt1_t4_nohl:
    mov     w0, #426
    sub     w1, w25, #8
    mov     w2, #592
    mov     w3, #86
    add     w4, w26, #40
    bl      ui_hit_add

    // AA colored dot
    mov     w0, #444
    add     w1, w25, #28
    mov     w2, #10
    mov     w3, w28
    bl      ui_circle

    // Component bold name
    adrp    x9, .Lsub_names_off
    add     x9, x9, :lo12:.Lsub_names_off
    ldr     w10, [x9, w26, uxtw #2]
    adrp    x2, .Lsub_names_base
    add     x2, x2, :lo12:.Lsub_names_base
    add     x2, x2, w10, uxtw
    mov     w0, #472
    mov     w1, w25
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    // Right-aligned mW value
    add     w9, w26, #32
    ldr     x1, [x22, w9, uxtw #3]
    mov     x0, sp
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls1_mw
    bl      fmt_str
    mov     w0, #1006
    add     w1, w25, #12
    mov     x2, sp
    mov     w3, w28
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    // Detail subtitle + percentage (Lum. 6% • 31% / Charge fréq. 17% • 16% / etc.)
    mov     x0, sp
    cbz     w26, .Lt1_s0_det
    cmp     w26, #1
    beq     .Lt1_s1_det
    cmp     w26, #2
    beq     .Lt1_s2_det
    // Wi-Fi (idx 3)
    tst     x23, #8192
    adr     x1, .Ls1_desact
    adr     x9, .Ls1_actif
    csel    x1, x9, x1, ne
    bl      fmt_str_tr
    b       .Lt1_t4_pct
.Lt1_s0_det:
    adr     x1, .Ls1_lum
    bl      fmt_str_tr
    ldr     x1, [x22, #328]             // tel[41] = screenBrightnessPct
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    b       .Lt1_t4_pct
.Lt1_s1_det:
    adr     x1, .Ls1_cpu_frq
    bl      fmt_str_tr
    ldr     x1, [x22, #320]             // tel[40] = cpuLoadPct
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    b       .Lt1_t4_pct
.Lt1_s2_det:
    tst     x23, #16384
    adr     x1, .Ls1_veille
    adr     x9, .Ls1_data
    csel    x1, x9, x1, ne
    bl      fmt_str_tr

.Lt1_t4_pct:
    adr     x1, .Ls1_dot
    bl      fmt_str
    add     w9, w26, #32
    ldr     x10, [x22, w9, uxtw #3]
    mov     x1, #0
    cbz     x24, .Lt1_t4_p0
    mov     x11, #100
    mul     x10, x10, x11
    udiv    x1, x10, x24
.Lt1_t4_p0:
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]

    mov     w0, #472
    add     w1, w25, #44
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    add     w26, w26, #1
    b       .Lt1_top4

    // Bottom 2x2 Rounded Mini-Cards (idx 4..7: BT, NFC, GPS, GPU/SoC)
.Lt1_bot4:
    mov     w26, #4
.Lt1_b4_lp:
    cmp     w26, #8
    bge     .Lt1_after_c1
    sub     w9, w26, #4
    and     w10, w9, #1                 // col 0 or 1
    lsr     w11, w9, #1                 // row 0 or 1
    mov     w12, #480
    mul     w12, w10, w12
    add     w25, w12, #72               // boxX = 72 or 552
    mov     w12, #142
    mul     w12, w11, w12
    add     w12, w12, w20
    add     w12, w12, #500              // boxY = y+500 or y+642
    fmov    s21, w12
    ldr     w28, [x27, w26, uxtw #2]

    mov     w0, w25
    mov     w1, w12
    mov     w2, #456
    mov     w3, #124
    adrp    x9, g_prefs_flags
    ldr     w9, [x9, :lo12:g_prefs_flags]
    tst     w9, #1
    ldr     w4, =C_BRD_DARK
    ldr     w10, =C_BRD_AMOL
    csel    w4, w10, w4, ne
    ldr     w9, [sp, #232]
    add     w10, w26, #1
    cmp     w9, w10
    csel    w4, w28, w4, eq             // accent border when selected!
    bl      ui_inner_box

    mov     w0, w25
    fmov    w1, s21
    mov     w2, #456
    mov     w3, #124
    add     w4, w26, #40                // hit-target 44..47
    bl      ui_hit_add

    // Colored dot
    add     w0, w25, #28
    fmov    w1, s21
    add     w1, w1, #46
    mov     w2, #10
    mov     w3, w28
    bl      ui_circle

    // Label
    adrp    x9, .Lsub_names_off
    add     x9, x9, :lo12:.Lsub_names_off
    ldr     w10, [x9, w26, uxtw #2]
    adrp    x2, .Lsub_names_base
    add     x2, x2, :lo12:.Lsub_names_base
    add     x2, x2, w10, uxtw
    add     w0, w25, #54
    fmov    w1, s21
    add     w1, w1, #22
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    // Right-aligned mW
    add     w9, w26, #32
    ldr     x1, [x22, w9, uxtw #3]
    mov     x0, sp
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls1_mw
    bl      fmt_str
    add     w0, w25, #432
    fmov    w1, s21
    add     w1, w1, #22
    mov     x2, sp
    mov     w3, w28
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    // Subtitle + %
    mov     x0, sp
    cmp     w26, #4
    beq     .Lt1_b4_bt
    cmp     w26, #5
    beq     .Lt1_b4_nfc
    cmp     w26, #6
    beq     .Lt1_b4_gps
    adr     x1, .Ls1_gpu_sub
    bl      fmt_str
    b       .Lt1_b4_pct
.Lt1_b4_bt:
    tst     x23, #32768
    adr     x1, .Ls1_desact
    adr     x9, .Ls1_actif
    csel    x1, x9, x1, ne
    bl      fmt_str_tr
    b       .Lt1_b4_pct
.Lt1_b4_nfc:
    tst     x23, #65536
    adr     x1, .Ls1_desact
    adr     x9, .Ls1_actif
    csel    x1, x9, x1, ne
    bl      fmt_str_tr
    b       .Lt1_b4_pct
.Lt1_b4_gps:
    tst     x23, #131072
    adr     x1, .Ls1_veille
    adr     x9, .Ls1_gps_act
    csel    x1, x9, x1, ne
    bl      fmt_str_tr

.Lt1_b4_pct:
    adr     x1, .Ls1_dot
    bl      fmt_str
    add     w9, w26, #32
    ldr     x10, [x22, w9, uxtw #3]
    mov     x1, #0
    cbz     x24, .Lt1_b4_p0
    mov     x11, #100
    mul     x10, x10, x11
    udiv    x1, x10, x24
.Lt1_b4_p0:
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    add     w0, w25, #54
    fmov    w1, s21
    add     w1, w1, #68
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    add     w26, w26, #1
    b       .Lt1_b4_lp

    // ---- EXPANDABLE PER-COMPONENT APP DETAIL DRAWER (when selComp 1..8) ----
.Lt1_after_c1:
    ldr     w25, [sp, #232]             // selComp (1..8)
    cbz     w25, .Lt1_c1_done
    sub     w25, w25, #1                // compIdx (0..7)
    adrp    x27, .Lsub_colors
    add     x27, x27, :lo12:.Lsub_colors
    ldr     w28, [x27, w25, uxtw #2]    // comp accent color
    add     w26, w20, #788              // drawerY = y + 788

    mov     w0, #72
    mov     w1, w26
    mov     w2, #936
    ldr     w3, [sp, #244]              // drawerH
    mov     w4, w28
    bl      ui_inner_box

    // Drawer header: "Détail : <Component Name>"
    mov     x0, sp
    adr     x1, .Ls1_det_pfx
    bl      fmt_str_tr
    adrp    x9, .Lsub_names_off
    add     x9, x9, :lo12:.Lsub_names_off
    ldr     w10, [x9, w25, uxtw #2]
    adrp    x1, .Lsub_names_base
    add     x1, x1, :lo12:.Lsub_names_base
    add     x1, x1, w10, uxtw
    bl      fmt_str_tr
    mov     w0, #100
    add     w1, w26, #24
    mov     x2, sp
    mov     w3, w28
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    // Close drawer button "×" (actionId 48)
    mov     w0, #932
    add     w1, w26, #14
    mov     w2, #56
    mov     w3, #48
    adr     x4, .Lsm_x
    ldr     w5, =C_SUB
    mov     w6, #48
    bl      ui_pill

    ldr     w27, [sp, #236]             // compCnt (0..5)
    cbnz    w27, .Lt1_cd_list
    mov     w0, #540
    add     w1, w26, #96
    adr     x2, .Ls1_comp_empty
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #1
    bl      ui_text_tr
    b       .Lt1_c1_done

.Lt1_cd_list:
    // baseIdx = g_c_scnt + g_c_acnt
    adrp    x9, g_c_scnt
    ldr     w9, [x9, :lo12:g_c_scnt]
    adrp    x10, g_c_acnt
    ldr     w10, [x10, :lo12:g_c_acnt]
    add     w9, w9, w10
    str     w9, [sp, #248]              // [sp+248] = baseIdx
    mov     w25, #0                     // k = 0..compCnt-1
.Lt1_cd_lp:
    cmp     w25, w27
    bge     .Lt1_c1_done
    mov     w9, #74
    mul     w10, w25, w9
    add     w10, w10, w26
    add     w10, w10, #82               // itemY
    fmov    s20, w10

    // Label index = 1 + baseIdx + k
    ldr     w11, [sp, #248]
    add     w11, w11, w25
    add     w12, w11, #1
    adrp    x13, g_c_loff
    add     x13, x13, :lo12:g_c_loff
    ldr     w14, [x13, w12, uxtw #2]
    adrp    x2, g_c_lbl
    add     x2, x2, :lo12:g_c_lbl
    add     x2, x2, w14, uxtw
    mov     w0, #100
    fmov    w1, s20
    ldr     w3, =C_TXT
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    // Value right-aligned: "<0.01 mAh • XX%" / "0.04 mAh • XX%" / "14.7 mAh • XX%" (from centi-mAh)
    ldr     w11, [sp, #248]
    add     w11, w11, w25
    lsl     w12, w11, #1
    adrp    x13, g_c_vals
    add     x13, x13, :lo12:g_c_vals
    ldr     w14, [x13, w12, uxtw #2]    // centiMah
    add     w12, w12, #1
    ldr     w15, [x13, w12, uxtw #2]    // pct
    fmov    s21, w15
    mov     x0, sp
    cbnz    w14, .Lt1_cd_v_nz
    adr     x1, .Ls1_lt_001
    bl      fmt_str
    b       .Lt1_cd_v_pct
.Lt1_cd_v_nz:
    cmp     w14, #100
    bge     .Lt1_cd_v_d1
    sxtw    x1, w14
    mov     w2, #2                      // 2 decimals: "0.04"
    mov     w3, #0
    bl      fmt_dec
    b       .Lt1_cd_v_pct
.Lt1_cd_v_d1:
    add     w14, w14, #5
    mov     w9, #10
    sdiv    w14, w14, w9                // deciMah
    sxtw    x1, w14
    mov     w2, #1                      // 1 decimal: "14.7"
    mov     w3, #0
    bl      fmt_dec
.Lt1_cd_v_pct:
    adr     x1, .Ls1_mah_dot
    bl      fmt_str
    fmov    w1, s21
    sxtw    x1, w1
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #980
    fmov    w1, s20
    mov     x2, sp
    mov     w3, w28
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

    // Progress bar (x=100, y=itemY+42, w=880, h=12, r=6)
    mov     w0, #100
    fmov    w1, s20
    add     w1, w1, #42
    mov     w2, #880
    mov     w3, #12
    mov     w4, #6
    ldr     w5, =C_TRACK
    mov     w6, #0
    bl      ui_rrect

    fmov    w15, s21
    mov     w9, #880
    mul     w9, w9, w15
    mov     w10, #100
    udiv    w9, w9, w10
    cmp     w9, #12
    mov     w10, #12
    csel    w9, w10, w9, lt
    cmp     w9, #880
    mov     w10, #880
    csel    w9, w10, w9, gt
    mov     w0, #100
    fmov    w1, s20
    add     w1, w1, #42
    mov     w2, w9
    mov     w3, #12
    mov     w4, #6
    mov     w5, w28
    mov     w6, #0
    bl      ui_rrect

    add     w25, w25, #1
    b       .Lt1_cd_lp

.Lt1_c1_done:
    ldr     w9, [sp, #240]              // card1H
    add     w9, w9, #28
    add     w20, w20, w9
    str     w20, [x29, #88]             // save leftMidY (below Card 1 Donut + optional drawer)
    // In wide 2-column mode, place Card 2 (History Graph) in Right Column starting at startY!
    adrp    x9, g_wide_mode
    ldr     w9, [x9, :lo12:g_wide_mode]
    cbz     w9, .Lt1_c2_start
    mov     w0, #1044
    bl      ui_set_col
    mov     w20, w21
.Lt1_c2_start:

    // ========================================================================
    // CARD 2: HISTORIQUE ULTRA-OPTIMISÉ (RING-BUFFER 24 B/MIN)
    // ========================================================================
    mov     w0, #36
    mov     w1, w20
    mov     w2, #1008
    mov     w3, #792
    mov     w4, #0
    bl      ui_card

    mov     w0, #72
    add     w1, w20, #32
    adr     x2, .Ls1_hist_hdr
    ldr     w3, =C_AMB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    // Range pills: 1H | 6H | 24H | 7J (y+88, h=58)
    adrp    x9, g_h_range
    ldr     w24, [x9, :lo12:g_h_range]

    mov     w0, #72
    add     w1, w20, #88
    mov     w2, #104
    mov     w3, #58
    adr     x4, .Ls1_1h
    cmp     w24, #0
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #7
    bl      ui_pill

    mov     w0, #192
    add     w1, w20, #88
    mov     w2, #104
    mov     w3, #58
    adr     x4, .Ls1_6h
    cmp     w24, #1
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #8
    bl      ui_pill

    mov     w0, #312
    add     w1, w20, #88
    mov     w2, #120
    mov     w3, #58
    adr     x4, .Ls1_24h
    cmp     w24, #2
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #9
    bl      ui_pill

    mov     w0, #448
    add     w1, w20, #88
    mov     w2, #104
    mov     w3, #58
    adr     x4, .Ls1_7j
    cmp     w24, #3
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #10
    bl      ui_pill_tr

    // Mode pills: Puissance (W) | Composants | Batterie %/°C (y+164, h=58)
    adrp    x9, g_h_mode
    ldr     w25, [x9, :lo12:g_h_mode]

    mov     w0, #72
    add     w1, w20, #164
    mov     w2, #268
    mov     w3, #58
    adr     x4, .Ls1_mpow
    cmp     w25, #0
    ldr     w5, =C_EMR
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #11
    bl      ui_pill_tr

    mov     w0, #356
    add     w1, w20, #164
    mov     w2, #252
    mov     w3, #58
    adr     x4, .Ls1_mcmp
    cmp     w25, #1
    ldr     w5, =C_EMR
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #12
    bl      ui_pill_tr

    mov     w0, #624
    add     w1, w20, #164
    mov     w2, #274
    mov     w3, #58
    adr     x4, .Ls1_mbat
    cmp     w25, #2
    ldr     w5, =C_EMR
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #13
    bl      ui_pill_tr

    // Legend row WITH LIVE INSTANTANEOUS VALUES (y+244)
    adrp    x9, g_h_cnt
    ldr     w26, [x9, :lo12:g_h_cnt]
    adrp    x27, g_h_flat
    add     x27, x27, :lo12:g_h_flat

    cbnz    w25, .Lt1_leg_12
    // Mode 0: "In 3.7W   Bat +2.3W   Sys 1.0W" (from last history point or live telemetry)
    cmp     w26, #1
    blt     .Lt1_l0_tel
    sub     w9, w26, #1
    mov     w10, #48
    mul     w9, w9, w10
    add     x11, x27, w9, uxtw
    ldr     w12, [x11, #4]              // last pInMw
    ldr     w13, [x11, #8]              // last pBatMw (signed)
    ldr     w14, [x11, #12]             // last pSysMw
    b       .Lt1_l0_dr
.Lt1_l0_tel:
    ldr     x12, [x22, #24]
    ldr     x13, [x22, #96]
    ldr     x14, [x22, #128]
.Lt1_l0_dr:
    fmov    s20, w12
    fmov    s21, w13
    fmov    s22, w14

    mov     w0, #160
    add     w1, w20, #258
    mov     w2, #9
    ldr     w3, =C_CYAN
    bl      ui_circle
    mov     x0, sp
    adr     x1, .Ls1_in_sp
    bl      fmt_str
    fmov    w9, s20
    sxtw    x1, w9
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #178
    add     w1, w20, #242
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    fmov    w9, s21
    cmp     w9, #-50
    ldr     w3, =C_EMR
    ldr     w10, =C_COR
    csel    w3, w10, w3, lt
    mov     w0, #432
    add     w1, w20, #258
    mov     w2, #9
    bl      ui_circle
    mov     x0, sp
    adr     x1, .Ls1_bat_sp
    bl      fmt_str
    fmov    w9, s21
    sxtw    x1, w9
    mov     w2, #1
    bl      fmt_watts
    mov     w0, #450
    add     w1, w20, #242
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    mov     w0, #740
    add     w1, w20, #258
    mov     w2, #9
    ldr     w3, =C_AMB
    bl      ui_circle
    mov     x0, sp
    adr     x1, .Ls1_sys_sp
    bl      fmt_str
    fmov    w9, s22
    sxtw    x1, w9
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #758
    add     w1, w20, #242
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text
    b       .Lt1_hplot

.Lt1_leg_12:
    cmp     w25, #1
    bne     .Lt1_leg_2
    // Mode 1: 5 colored dots (Écran, CPU, Modem, WiFi Lime, Autre)
    mov     w0, #160
    add     w1, w20, #258
    mov     w2, #8
    ldr     w3, =C_CYAN
    bl      ui_circle
    mov     w0, #176
    add     w1, w20, #242
    adr     x2, .Ln0
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr

    mov     w0, #326
    add     w1, w20, #258
    mov     w2, #8
    ldr     w3, =C_AMB
    bl      ui_circle
    mov     w0, #342
    add     w1, w20, #242
    adr     x2, .Ls1_cpu_s
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    mov     w0, #470
    add     w1, w20, #258
    mov     w2, #8
    ldr     w3, =C_COR
    bl      ui_circle
    mov     w0, #486
    add     w1, w20, #242
    adr     x2, .Ls1_mod_s
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    mov     w0, #658
    add     w1, w20, #258
    mov     w2, #8
    ldr     w3, =C_LIME
    bl      ui_circle
    mov     w0, #674
    add     w1, w20, #242
    adr     x2, .Ln3
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr

    mov     w0, #818
    add     w1, w20, #258
    mov     w2, #8
    ldr     w3, =C_VIO
    bl      ui_circle
    mov     w0, #834
    add     w1, w20, #242
    adr     x2, .Ls1_aut_s
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr
    b       .Lt1_hplot

.Lt1_leg_2:
    // Mode 2: Live "Bat 84%   Temp 24.7°C"
    cmp     w26, #1
    blt     .Lt1_l2_tel
    sub     w9, w26, #1
    mov     w10, #48
    mul     w9, w9, w10
    add     x11, x27, w9, uxtw
    ldr     w12, [x11, #36]             // soc
    ldr     w13, [x11, #40]             // tempDeciC
    b       .Lt1_l2_dr
.Lt1_l2_tel:
    ldr     x12, [x22, #176]
    ldr     x13, [x22, #184]
.Lt1_l2_dr:
    fmov    s20, w12
    fmov    s21, w13

    mov     w0, #166
    add     w1, w20, #258
    mov     w2, #9
    ldr     w3, =C_EMR
    bl      ui_circle
    mov     x0, sp
    adr     x1, .Ls1_bat_sp
    bl      fmt_str
    fmov    w9, s20
    sxtw    x1, w9
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #186
    add     w1, w20, #242
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    mov     w0, #464
    add     w1, w20, #258
    mov     w2, #9
    ldr     w3, =C_COR
    bl      ui_circle
    mov     x0, sp
    adr     x1, .Ls1_tmp_sp
    bl      fmt_str
    fmov    w9, s21
    sxtw    x1, w9
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls1_degc
    bl      fmt_str
    mov     w0, #484
    add     w1, w20, #242
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    // ---- HISTORY CHART AREA: x=152..1000 (w=848), y+298..y+646 (h=348) ----
.Lt1_hplot:
    adrp    x9, g_h_cnt
    ldr     w26, [x9, :lo12:g_h_cnt]
    cmp     w26, #1
    bge     .Lt1_h_has_pts
    mov     w0, #540
    add     w1, w20, #454
    adr     x2, .Ls1_collect
    ldr     w3, =C_DIM
    mov     w4, #3
    mov     w5, #1
    bl      ui_text_tr
    b       .Lt1_h_footer

.Lt1_h_has_pts:
    adrp    x9, g_h_start
    ldr     w9, [x9, :lo12:g_h_start]
    adrp    x10, g_h_end
    ldr     w10, [x10, :lo12:g_h_end]
    sub     w11, w10, w9
    cmp     w11, #60
    mov     w12, #60
    csel    w11, w12, w11, lt           // timeSpanSec >= 60
    fmov    s20, w9                     // winStart
    fmov    s21, w11                    // timeSpan

    adrp    x27, g_h_flat
    add     x27, x27, :lo12:g_h_flat

    cmp     w25, #1
    beq     .Lt1_hm_sub
    cmp     w25, #2
    beq     .Lt1_hm_bat

    // ---- MODE 0: SIGNED POWER WITH GRADIENT FILL ----
    mov     w24, #6000                  // maxMw
    mov     w28, #0                     // minMw
    mov     w9, #0
.Lt1_m0_mm:
    cmp     w9, w26
    bge     .Lt1_m0_axis
    mov     w10, #48
    mul     w10, w9, w10
    add     x11, x27, w10, uxtw
    ldr     w12, [x11, #4]              // pIn
    cmp     w12, w24
    csel    w24, w12, w24, gt
    ldr     w12, [x11, #8]              // pBat signed
    cmp     w12, w24
    csel    w24, w12, w24, gt
    cmp     w12, w28
    csel    w28, w12, w28, lt
    ldr     w12, [x11, #12]             // pSys
    cmp     w12, w24
    csel    w24, w12, w24, gt
    add     w9, w9, #1
    b       .Lt1_m0_mm

.Lt1_m0_axis:
    add     w24, w24, #1999
    mov     w9, #2000
    sdiv    w24, w24, w9
    mul     w24, w24, w9
    cmp     w28, #0
    bge     .Lt1_m0_grid
    sub     w28, w28, #999
    mov     w9, #1000
    sdiv    w28, w28, w9
    mul     w28, w28, w9

.Lt1_m0_grid:
    sub     w9, w24, w28
    fmov    s22, w9                     // spanMw

    // Top, Mid, Bottom gridlines
    mov     w0, #152
    add     w1, w20, #298
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     x0, sp
    mov     w9, #1000
    sdiv    x1, x24, x9
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #140
    add     w1, w20, #284
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

    // Compute zeroY in s27 first so mid-axis label never overlaps 0W!
    fmov    w10, s22
    mov     w11, #348
    mul     w9, w24, w11
    sdiv    w9, w9, w10
    add     w9, w9, w20
    add     w9, w9, #298
    fmov    s27, w9                     // zeroY

    mov     w0, #152
    add     w1, w20, #472
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    cmp     w28, #0
    bge     .Lt1_m0_mid_lbl
    fmov    w9, s27
    add     w10, w20, #472
    sub     w9, w9, w10
    cmp     w9, #0
    cneg    w9, w9, lt
    cmp     w9, #36
    blt     .Lt1_m0_bot_grid            // skip mid text when 0W baseline is right next to midY!
.Lt1_m0_mid_lbl:
    mov     x0, sp
    add     w9, w24, w28
    asr     w9, w9, #1
    mov     w10, #100
    sdiv    w1, w9, w10                 // deciW for exact 2.5W / 3.0W labels
    sxtw    x1, w1
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #140
    add     w1, w20, #458
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

.Lt1_m0_bot_grid:
    mov     w0, #152
    add     w1, w20, #646
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     x0, sp
    mov     w9, #1000
    sdiv    w1, w28, w9
    sxtw    x1, w1
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #140
    add     w1, w20, #632
    mov     x2, sp
    cmp     w28, #0
    ldr     w3, =C_DIM
    ldr     w9, =C_COR
    csel    w3, w9, w3, lt
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

    // Draw 0W baseline if minMw < 0
    cmp     w28, #0
    bge     .Lt1_m0_plot
    mov     w0, #152
    fmov    w1, s27
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_ZERO
    bl      ui_fill_rect
    mov     w0, #140
    fmov    w1, s27
    sub     w1, w1, #14
    adr     x2, .Ls1_0w
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

.Lt1_m0_plot:
    // If single point -> draw 3 crisp AA dots
    cmp     w26, #1
    bne     .Lt1_m0_segs
    ldr     w9, [x27, #0]
    fmov    w10, s20
    fmov    w11, s21
    sub     w9, w9, w10
    mov     w12, #848
    mul     w9, w9, w12
    sdiv    w9, w9, w11
    add     w9, w9, #152
    fmov    s23, w9
    // Input dot
    ldr     w13, [x27, #4]
    sub     w13, w24, w13
    mov     w12, #348
    mul     w13, w13, w12
    fmov    w14, s22
    sdiv    w13, w13, w14
    add     w1, w20, #298
    add     w1, w1, w13
    fmov    w0, s23
    mov     w2, #11
    ldr     w3, =C_CYAN
    bl      ui_circle
    // Bat dot
    ldr     w13, [x27, #8]
    cmp     w13, #0
    ldr     w3, =C_EMR
    ldr     w15, =C_COR
    csel    w3, w15, w3, lt
    sub     w13, w24, w13
    mov     w12, #348
    mul     w13, w13, w12
    fmov    w14, s22
    sdiv    w13, w13, w14
    add     w1, w20, #298
    add     w1, w1, w13
    fmov    w0, s23
    mov     w2, #11
    bl      ui_circle
    // Sys dot
    ldr     w13, [x27, #12]
    sub     w13, w24, w13
    mov     w12, #348
    mul     w13, w13, w12
    fmov    w14, s22
    sdiv    w13, w13, w14
    add     w1, w20, #298
    add     w1, w1, w13
    fmov    w0, s23
    mov     w2, #11
    ldr     w3, =C_AMB
    bl      ui_circle
    b       .Lt1_h_time

.Lt1_m0_segs:
    mov     w9, #1
    fmov    s23, w9                     // idx = 1..cnt-1
.Lt1_m0_lp:
    fmov    w9, s23
    cmp     w9, w26
    bge     .Lt1_h_time

    mov     w10, #48
    sub     w11, w9, #1
    mul     w11, w11, w10
    add     x12, x27, w11, uxtw         // p0
    mul     w11, w9, w10
    add     x13, x27, w11, uxtw         // p1

    ldr     w14, [x12, #0]
    ldr     w15, [x13, #0]
    sub     w16, w15, w14
    fmov    w17, s21
    mov     w10, #6
    udiv    w10, w17, w10               // max(25 min, timeSpan/6) bridges 15-min background JobScheduler seamlessly!
    mov     w11, #1500
    cmp     w10, w11
    csel    w10, w11, w10, lt
    cmp     w16, w10
    bgt     .Lt1_m0_next

    fmov    w10, s20
    sub     w14, w14, w10
    mov     w11, #848
    mul     w14, w14, w11
    sdiv    w14, w14, w17
    add     w14, w14, #152              // x0
    sub     w15, w15, w10
    mul     w15, w15, w11
    sdiv    w15, w15, w17
    add     w15, w15, #152              // x1
    fmov    s24, w14
    fmov    s25, w15

    // Subtle vertical gradient fill at x1 for Input & Sys (gives exact original glossy chart look!)
    ldr     w10, [x13, #4]              // pIn1
    cmp     w10, #50
    ble     .Lt1_m0_c1
    sub     w10, w24, w10
    mov     w11, #348
    mul     w10, w10, w11
    fmov    w16, s22
    sdiv    w10, w10, w16
    add     w1, w20, #298
    add     w1, w1, w10
    fmov    w0, s25
    fmov    w2, s27
    ldr     w3, =C_CYAN
    mov     w4, #28
    bl      ui_area_col

.Lt1_m0_c1:
    // Recompute p0/p1 pointers after bl
    fmov    w9, s23
    mov     w10, #48
    sub     w11, w9, #1
    mul     w11, w11, w10
    add     x12, x27, w11, uxtw
    mul     w11, w9, w10
    add     x13, x27, w11, uxtw

    // 1) Input (Cyan)
    ldr     w14, [x12, #4]
    ldr     w15, [x13, #4]
    fmov    w16, s22
    mov     w11, #348
    sub     w14, w24, w14
    mul     w14, w14, w11
    sdiv    w14, w14, w16
    add     w1, w20, #298
    add     w1, w1, w14
    sub     w15, w24, w15
    mul     w15, w15, w11
    sdiv    w15, w15, w16
    add     w3, w20, #298
    add     w3, w3, w15
    fmov    w0, s24
    fmov    w2, s25
    ldr     w4, =C_CYAN
    mov     w5, #4
    bl      ui_line

    // 2) System (Amber)
    fmov    w9, s23
    mov     w10, #48
    sub     w11, w9, #1
    mul     w11, w11, w10
    add     x12, x27, w11, uxtw
    mul     w11, w9, w10
    add     x13, x27, w11, uxtw
    ldr     w14, [x12, #12]
    ldr     w15, [x13, #12]
    fmov    w16, s22
    mov     w11, #348
    sub     w14, w24, w14
    mul     w14, w14, w11
    sdiv    w14, w14, w16
    add     w1, w20, #298
    add     w1, w1, w14
    sub     w15, w24, w15
    mul     w15, w15, w11
    sdiv    w15, w15, w16
    add     w3, w20, #298
    add     w3, w3, w15
    fmov    w0, s24
    fmov    w2, s25
    ldr     w4, =C_AMB
    mov     w5, #4
    bl      ui_line

    // 3) Battery signed (Emerald >= 0, Coral < 0 + downward Coral gradient fill below 0W!)
    fmov    w9, s23
    mov     w10, #48
    sub     w11, w9, #1
    mul     w11, w11, w10
    add     x12, x27, w11, uxtw
    mul     w11, w9, w10
    add     x13, x27, w11, uxtw
    ldr     w14, [x12, #8]
    ldr     w15, [x13, #8]
    cmp     w15, #0
    ldr     w4, =C_EMR
    ldr     w17, =C_COR
    csel    w4, w17, w4, lt
    fmov    w16, s22
    mov     w11, #348
    sub     w14, w24, w14
    mul     w14, w14, w11
    sdiv    w14, w14, w16
    add     w1, w20, #298
    add     w1, w1, w14
    sub     w15, w24, w15
    mul     w15, w15, w11
    sdiv    w15, w15, w16
    add     w3, w20, #298
    add     w3, w3, w15
    fmov    s26, w3                     // save yBat1
    fmov    w0, s24
    fmov    w2, s25
    mov     w5, #4
    bl      ui_line
    // Downward Coral fill below 0W when discharging!
    fmov    w1, s27                     // zeroY
    fmov    w2, s26                     // yBat1
    cmp     w2, w1
    ble     .Lt1_m0_next
    fmov    w0, s25
    ldr     w3, =C_COR
    mov     w4, #42
    bl      ui_area_col

.Lt1_m0_next:
    fmov    w9, s23
    add     w9, w9, #1
    fmov    s23, w9
    b       .Lt1_m0_lp

    // ---- MODE 1: SMOOTH CONTINUOUS STACKED AREA BANDS (NO BLOCKY OVERLAPPING BARS!) ----
.Lt1_hm_sub:
    mov     w24, #2000
    mov     w9, #0
.Lt1_m1_mm:
    cmp     w9, w26
    bge     .Lt1_m1_ax
    mov     w10, #48
    mul     w10, w9, w10
    add     x11, x27, w10, uxtw
    ldr     w12, [x11, #16]
    ldr     w13, [x11, #20]
    add     w12, w12, w13
    ldr     w13, [x11, #24]
    add     w12, w12, w13
    ldr     w13, [x11, #28]
    add     w12, w12, w13
    ldr     w13, [x11, #32]
    add     w12, w12, w13
    cmp     w12, w24
    csel    w24, w12, w24, gt
    add     w9, w9, #1
    b       .Lt1_m1_mm
.Lt1_m1_ax:
    add     w24, w24, #999
    mov     w9, #1000
    sdiv    w24, w24, w9
    mul     w24, w24, w9

    // 3 horizontal gridlines: maxW, midW, 0W
    mov     w0, #152
    add     w1, w20, #298
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     x0, sp
    mov     w9, #1000
    sdiv    w1, w24, w9
    sxtw    x1, w1
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #140
    add     w1, w20, #284
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

    mov     w0, #152
    add     w1, w20, #472
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     x0, sp
    lsr     w9, w24, #1
    mov     w10, #100
    sdiv    w1, w9, w10                 // deciW for clean 0.5W/1.5W labels!
    sxtw    x1, w1
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #140
    add     w1, w20, #458
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

    mov     w0, #152
    add     w1, w20, #646
    mov     w2, #848
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     w0, #140
    add     w1, w20, #632
    adr     x2, .Ls1_0w
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

    // Handle single point cleanly (narrow 8px stacked column)
    cmp     w26, #2
    bge     .Lt1_m1_bands
    ldr     w12, [x27, #0]
    fmov    w13, s20
    fmov    w14, s21
    sub     w12, w12, w13
    mov     w15, #848
    mul     w12, w12, w15
    sdiv    w12, w12, w14
    add     w12, w12, #148
    fmov    s24, w12
    add     w13, w20, #646
    fmov    s25, w13
    mov     w14, #0
    fmov    s26, w14
.Lt1_m1_single:
    fmov    w14, s26
    cmp     w14, #5
    bge     .Lt1_h_time
    add     w15, w14, #4
    ldr     w16, [x27, w15, uxtw #2]
    cmp     w16, #5
    blt     .Lt1_m1_sn
    mov     w10, #348
    mul     w16, w16, w10
    sdiv    w16, w16, w24
    cbz     w16, .Lt1_m1_sn
    fmov    w1, s25
    sub     w1, w1, w16
    fmov    s25, w1
    fmov    w0, s24
    mov     w2, #8
    mov     w3, w16
    adrp    x10, .Lsub_st_col
    add     x10, x10, :lo12:.Lsub_st_col
    ldr     w4, [x10, w14, uxtw #2]
    bl      ui_fill_rect
.Lt1_m1_sn:
    fmov    w14, s26
    add     w14, w14, #1
    fmov    s26, w14
    b       .Lt1_m1_single

.Lt1_m1_bands:
    // Smooth continuous stacked trapezoids + AA top lines for every segment i = 1..cnt-1!
    // Stack workspace: [sp+128..151] = cumY0[6] (yBot..top5), [sp+152..175] = cumY1[6]
    mov     w9, #1
    fmov    s23, w9                     // seg idx i = 1..cnt-1
.Lt1_m1_seg:
    fmov    w9, s23
    cmp     w9, w26
    bge     .Lt1_h_time

    mov     w10, #48
    sub     w11, w9, #1
    mul     w11, w11, w10
    add     x12, x27, w11, uxtw         // p0
    mul     w11, w9, w10
    add     x13, x27, w11, uxtw         // p1

    // Gap break check
    ldr     w14, [x12, #0]
    ldr     w15, [x13, #0]
    sub     w16, w15, w14
    fmov    w17, s21
    mov     w10, #6
    udiv    w10, w17, w10
    mov     w11, #1500
    cmp     w10, w11
    csel    w10, w11, w10, lt
    cmp     w16, w10
    bgt     .Lt1_m1_segn

    // Map ts0 -> x0, ts1 -> x1 in [152..1000]
    fmov    w10, s20
    sub     w14, w14, w10
    mov     w11, #848
    mul     w14, w14, w11
    sdiv    w14, w14, w17
    add     w14, w14, #152              // x0
    sub     w15, w15, w10
    mul     w15, w15, w11
    sdiv    w15, w15, w17
    add     w15, w15, #152              // x1
    cmp     w15, w14
    blt     .Lt1_m1_segn
    fmov    s24, w14                    // x0
    fmov    s25, w15                    // x1

    // Build cumulative Y arrays cumY0[0..5] and cumY1[0..5] on stack [sp+128..175]
    add     w16, w20, #646              // yBot
    str     w16, [sp, #128]             // cumY0[0] = yBot
    str     w16, [sp, #152]             // cumY1[0] = yBot
    mov     w10, #0                     // sum0
    mov     w11, #0                     // sum1
    mov     w14, #0                     // k = 0..4
.Lt1_m1_cum:
    add     w15, w14, #4
    ldr     w17, [x12, w15, uxtw #2]
    cmp     w17, #0
    csel    w17, wzr, w17, lt
    add     w10, w10, w17
    ldr     w17, [x13, w15, uxtw #2]
    cmp     w17, #0
    csel    w17, wzr, w17, lt
    add     w11, w11, w17

    mov     w15, #348
    mul     w17, w10, w15
    sdiv    w17, w17, w24
    cmp     w17, #348
    csel    w17, w15, w17, gt
    sub     w17, w16, w17               // y0[k+1]
    add     x9, sp, #132
    str     w17, [x9, w14, uxtw #2]

    mul     w17, w11, w15
    sdiv    w17, w17, w24
    cmp     w17, #348
    csel    w17, w15, w17, gt
    sub     w17, w16, w17               // y1[k+1]
    add     x9, sp, #156
    str     w17, [x9, w14, uxtw #2]

    add     w14, w14, #1
    cmp     w14, #5
    blt     .Lt1_m1_cum

    // Render all 5 smooth stacked area ribbons between x0 and x1!
    mov     w28, #0                     // layer k = 0..4
.Lt1_m1_lay:
    cmp     w28, #5
    bge     .Lt1_m1_segn

    add     x9, sp, #128
    ldr     w10, [x9, w28, uxtw #2]     // yLo0 = cumY0[k]
    add     w14, w28, #1
    ldr     w11, [x9, w14, uxtw #2]     // yHi0 = cumY0[k+1]
    add     x9, sp, #152
    ldr     w12, [x9, w28, uxtw #2]     // yLo1 = cumY1[k]
    ldr     w13, [x9, w14, uxtw #2]     // yHi1 = cumY1[k+1]

    // Skip empty ribbon
    cmp     w10, w11
    bne     .Lt1_m1_nonemp
    cmp     w12, w13
    beq     .Lt1_m1_layn

.Lt1_m1_nonemp:
    // Save yLo0, yHi0, yLo1, yHi1 in stack [sp+176..191]
    str     w10, [sp, #176]
    str     w11, [sp, #180]
    str     w12, [sp, #184]
    str     w13, [sp, #188]

    // Soft translucent band fill color (alpha 0xA8)
    adrp    x9, .Lsub_st_col
    add     x9, x9, :lo12:.Lsub_st_col
    ldr     w14, [x9, w28, uxtw #2]
    str     w14, [sp, #192]             // opaque line color
    and     w14, w14, #0x00FFFFFF
    ldr     w15, =0xA8000000
    orr     w14, w14, w15
    str     w14, [sp, #196]             // translucent fill color

    // Interpolate 1px vertical strips across px = x0 .. x1 (step 1px -> zero gaps, zero overlap!)
    fmov    w15, s24                    // x0
    fmov    w16, s25                    // x1
    sub     w17, w16, w15               // dx >= 0
    cmp     w17, #1
    mov     w9, #1
    csel    w17, w9, w17, lt            // denom >= 1
    str     w17, [sp, #200]
    str     w15, [sp, #204]             // px cursor = x0

.Lt1_m1_col:
    ldr     w0, [sp, #204]              // px
    fmov    w16, s25                    // x1
    cmp     w0, w16
    bgt     .Lt1_m1_topedge

    fmov    w15, s24                    // x0
    sub     w9, w0, w15                 // t = px - x0
    ldr     w17, [sp, #200]             // denom

    ldr     w10, [sp, #176]             // yLo0
    ldr     w12, [sp, #184]             // yLo1
    sub     w12, w12, w10
    mul     w12, w12, w9
    sdiv    w12, w12, w17
    add     w12, w10, w12               // yLo(px)

    ldr     w11, [sp, #180]             // yHi0
    ldr     w13, [sp, #188]             // yHi1
    sub     w13, w13, w11
    mul     w13, w13, w9
    sdiv    w13, w13, w17
    add     w1, w11, w13                // yHi(px)

    subs    w3, w12, w1                 // h = yLo - yHi
    ble     .Lt1_m1_coln
    mov     w2, #1
    ldr     w4, [sp, #196]              // translucent fill
    bl      ui_fill_rect

.Lt1_m1_coln:
    ldr     w0, [sp, #204]
    add     w0, w0, #1
    str     w0, [sp, #204]
    b       .Lt1_m1_col

.Lt1_m1_topedge:
    // Crisp 2px anti-aliased top border along the ribbon!
    fmov    w0, s24
    ldr     w1, [sp, #180]
    fmov    w2, s25
    ldr     w3, [sp, #188]
    ldr     w4, [sp, #192]
    mov     w5, #2
    bl      ui_line

.Lt1_m1_layn:
    add     w28, w28, #1
    b       .Lt1_m1_lay

.Lt1_m1_segn:
    fmov    w9, s23
    add     w9, w9, #1
    fmov    s23, w9
    b       .Lt1_m1_seg

    // ---- MODE 2: BATTERY % (LEFT) & TEMP °C (RIGHT 0..60°C) ----
.Lt1_hm_bat:
    mov     w0, #152
    add     w1, w20, #298
    mov     w2, #780
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     w0, #140
    add     w1, w20, #284
    adr     x2, .Ls1_100p
    ldr     w3, =C_EMR
    mov     w4, #4
    mov     w5, #2
    bl      ui_text
    mov     w0, #944
    add     w1, w20, #284
    adr     x2, .Ls1_60d
    ldr     w3, =C_COR
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    mov     w0, #152
    add     w1, w20, #472
    mov     w2, #780
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     w0, #140
    add     w1, w20, #458
    adr     x2, .Ls1_50p
    ldr     w3, =C_EMR
    mov     w4, #4
    mov     w5, #2
    bl      ui_text
    mov     w0, #944
    add     w1, w20, #458
    adr     x2, .Ls1_30d
    ldr     w3, =C_COR
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    mov     w0, #152
    add     w1, w20, #646
    mov     w2, #780
    mov     w3, #2
    ldr     w4, =C_GRID
    bl      ui_fill_rect
    mov     w0, #140
    add     w1, w20, #632
    adr     x2, .Ls1_0p
    ldr     w3, =C_EMR
    mov     w4, #4
    mov     w5, #2
    bl      ui_text
    mov     w0, #944
    add     w1, w20, #632
    adr     x2, .Ls1_0d
    ldr     w3, =C_COR
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    cmp     w26, #2
    blt     .Lt1_h_time
    mov     w9, #1
    fmov    s23, w9
.Lt1_m2_lp:
    fmov    w9, s23
    cmp     w9, w26
    bge     .Lt1_h_time
    mov     w10, #48
    sub     w11, w9, #1
    mul     w11, w11, w10
    add     x12, x27, w11, uxtw
    mul     w11, w9, w10
    add     x13, x27, w11, uxtw

    ldr     w14, [x12, #0]
    ldr     w15, [x13, #0]
    sub     w16, w15, w14
    fmov    w17, s21
    mov     w10, #6
    udiv    w10, w17, w10
    mov     w11, #1500
    cmp     w10, w11
    csel    w10, w11, w10, lt
    cmp     w16, w10
    bgt     .Lt1_m2_next

    fmov    w10, s20
    sub     w14, w14, w10
    mov     w11, #780
    mul     w14, w14, w11
    sdiv    w14, w14, w17
    add     w14, w14, #152
    sub     w15, w15, w10
    mul     w15, w15, w11
    sdiv    w15, w15, w17
    add     w15, w15, #152
    fmov    s24, w14
    fmov    s25, w15

    // SOC (Emerald, 0..100%, offset +36)
    ldr     w16, [x12, #36]
    ldr     w17, [x13, #36]
    mov     w10, #100
    sub     w16, w10, w16
    mov     w11, #348
    mul     w16, w16, w11
    sdiv    w16, w16, w10
    add     w1, w20, #298
    add     w1, w1, w16
    sub     w17, w10, w17
    mul     w17, w17, w11
    sdiv    w17, w17, w10
    add     w3, w20, #298
    add     w3, w3, w17
    fmov    w0, s24
    fmov    w2, s25
    ldr     w4, =C_EMR
    mov     w5, #4
    bl      ui_line

    // Temp (Coral, 0..60°C = 0..600 deci°C matching right axis!, offset +40)
    fmov    w9, s23
    mov     w10, #48
    sub     w11, w9, #1
    mul     w11, w11, w10
    add     x12, x27, w11, uxtw
    mul     w11, w9, w10
    add     x13, x27, w11, uxtw
    ldr     w16, [x12, #40]
    ldr     w17, [x13, #40]
    mov     w10, #600
    sub     w16, w10, w16
    mov     w11, #348
    mul     w16, w16, w11
    sdiv    w16, w16, w10
    cmp     w16, #0
    csel    w16, wzr, w16, lt
    cmp     w16, #348
    csel    w16, w11, w16, gt
    add     w1, w20, #298
    add     w1, w1, w16
    sub     w17, w10, w17
    mul     w17, w17, w11
    sdiv    w17, w17, w10
    cmp     w17, #0
    csel    w17, wzr, w17, lt
    cmp     w17, #348
    csel    w17, w11, w17, gt
    add     w3, w20, #298
    add     w3, w3, w17
    fmov    w0, s24
    fmov    w2, s25
    ldr     w4, =C_COR
    mov     w5, #4
    bl      ui_line

.Lt1_m2_next:
    fmov    w9, s23
    add     w9, w9, #1
    fmov    s23, w9
    b       .Lt1_m2_lp

    // Exact Local Wall-Clock Timestamps (HH:mm)
.Lt1_h_time:
    mov     x0, sp
    fmov    w1, s20
    bl      fmt_hhmm
    mov     w0, #152
    add     w1, w20, #662
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    fmov    w1, s20
    fmov    w9, s21
    add     w1, w1, w9, lsr #1
    bl      fmt_hhmm
    mov     w0, #576
    add     w1, w20, #662
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    fmov    w1, s20
    fmov    w9, s21
    add     w1, w1, w9
    bl      fmt_hhmm
    mov     w0, #1000
    add     w1, w20, #662
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #2
    bl      ui_text

    // Mono Ring-Buffer Footer
.Lt1_h_footer:
    mov     x0, sp
    adr     x1, .Ls1_rb_pfx
    bl      fmt_str_tr
    adrp    x9, g_h_cnt
    ldr     w1, [x9, :lo12:g_h_cnt]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls1_pts
    bl      fmt_str
    adrp    x9, g_h_bytes
    ldr     w10, [x9, :lo12:g_h_bytes]
    mov     w11, #10
    mul     w10, w10, w11
    lsr     w1, w10, #10
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls1_ko_max
    bl      fmt_str_tr
    mov     w0, #72
    add     w1, w20, #720
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #6
    mov     w5, #0
    bl      ui_text

    add     w20, w20, #820
    str     w20, [x29, #92]             // save rightEndY (below Card 2 History)
    // In wide 2-column mode, switch back to Left Column for Card 3 (Apps & Cumulative) below Card 1!
    adrp    x9, g_wide_mode
    ldr     w9, [x9, :lo12:g_wide_mode]
    cbz     w9, .Lt1_c3_start
    mov     w0, #0
    bl      ui_set_col
    ldr     w20, [x29, #88]             // resume below Card 1 in Left Column
.Lt1_c3_start:

    // ========================================================================
    // CARD 3: APPLICATIONS & BILAN CUMULÉ / APPS & CUMULATIVE DRAIN
    // ========================================================================
    adrp    x9, g_c_scnt
    ldr     w24, [x9, :lo12:g_c_scnt]
    adrp    x9, g_c_acnt
    ldr     w25, [x9, :lo12:g_c_acnt]
    add     w26, w24, w25
    mov     w9, #96
    mul     w27, w26, w9
    add     w27, w27, #310

    mov     w0, #36
    mov     w1, w20
    mov     w2, #1008
    mov     w3, w27
    mov     w4, #0
    bl      ui_card

    mov     w0, #72
    add     w1, w20, #34
    adr     x2, .Ls1_apps_hdr
    ldr     w3, =C_VIO
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    // Sleek compact circular Refresh Button (48x48, r=24) with generous 84x80 hit-box!
    mov     w0, #958
    add     w1, w20, #24
    mov     w2, #48
    mov     w3, #48
    mov     w4, #24
    ldr     w5, =0x1AEED322
    ldr     w6, =0x90EED322
    bl      ui_rrect
    mov     w0, #982
    add     w1, w20, #48
    mov     w2, #11
    ldr     w3, =C_CYAN
    bl      ui_icon_refresh
    mov     w0, #936
    add     w1, w20, #8
    mov     w2, #84
    mov     w3, #80
    mov     w4, #14
    bl      ui_hit_add

    // Source subtitle (label 0)
    adrp    x2, g_c_lbl
    add     x2, x2, :lo12:g_c_lbl
    ldrb    w9, [x2]
    cbnz    w9, .Lt1_src_ok
    adr     x0, .Ls1_loading
    bl      tr_str
    mov     x2, x0
.Lt1_src_ok:
    mov     w0, #72
    add     w1, w20, #98
    ldr     w3, =C_SUB
    mov     w4, #4
    mov     w5, #0
    bl      ui_text

    add     w28, w20, #148

    // Usage permission button if flagged
    adrp    x9, g_c_flags
    ldr     w9, [x9, :lo12:g_c_flags]
    tst     w9, #2
    beq     .Lt1_c_subs
    mov     w0, #72
    mov     w1, w28
    mov     w2, #460
    mov     w3, #60
    adr     x4, .Ls1_perm_btn
    ldr     w5, =C_CYAN
    mov     w6, #15
    bl      ui_pill_tr
    add     w28, w28, #82

.Lt1_c_subs:
    cbz     w24, .Lt1_c_apps
    mov     w0, #72
    mov     w1, w28
    adr     x2, .Ls1_sub_cum
    ldr     w3, =C_CYAN
    mov     w4, #5
    mov     w5, #0
    bl      ui_text_tr
    add     w28, w28, #44

    // Compute denominator for subsystem %: max(g_c_total, sum of displayed subsystems) so % never exceeds 100%!
    adrp    x9, g_c_vals
    add     x9, x9, :lo12:g_c_vals
    ldr     w10, [x9, #0]               // maxDeciMah (item 0)
    cmp     w10, #1
    mov     w11, #1
    csel    w10, w11, w10, lt
    fmov    s20, w10

    mov     w12, #0                     // sumSubDeciMah
    mov     w13, #0
.Lt1_cs_sum:
    cmp     w13, w24
    bge     .Lt1_cs_sum_d
    lsl     w14, w13, #1
    ldr     w15, [x9, w14, uxtw #2]
    cmp     w15, #0
    csel    w15, wzr, w15, lt
    add     w12, w12, w15
    add     w13, w13, #1
    b       .Lt1_cs_sum
.Lt1_cs_sum_d:
    adrp    x10, g_c_total
    ldr     w11, [x10, :lo12:g_c_total]
    cmp     w12, w11
    csel    w12, w12, w11, gt
    str     w12, [sp, #220]             // denomDeciMah for subsystem %

    mov     w9, #0
    fmov    s21, w9
.Lt1_cs_lp:
    fmov    w9, s21
    cmp     w9, w24
    bge     .Lt1_c_apps

    add     w10, w9, #1
    adrp    x11, g_c_loff
    add     x11, x11, :lo12:g_c_loff
    ldr     w12, [x11, w10, uxtw #2]
    adrp    x2, g_c_lbl
    add     x2, x2, :lo12:g_c_lbl
    add     x2, x2, w12, uxtw
    mov     w0, #72
    mov     w1, w28
    ldr     w3, =C_TXT
    mov     w4, #3
    mov     w5, #0
    bl      ui_text

    fmov    w9, s21
    adrp    x11, g_c_vals
    add     x11, x11, :lo12:g_c_vals
    lsl     w12, w9, #1
    ldr     w13, [x11, w12, uxtw #2]    // deciMah
    add     w12, w12, #1
    ldr     w14, [x11, w12, uxtw #2]    // argb color -> convert to abgr!
    and     w15, w14, #0xFF             // B
    ubfx    w16, w14, #8, #8            // G
    ubfx    w17, w14, #16, #8           // R
    orr     w17, w17, w16, lsl #8
    orr     w17, w17, w15, lsl #16
    orr     w17, w17, #0xFF000000
    fmov    s22, w13
    fmov    s23, w17

    // Format right-aligned "614.0 mAh • 39%"
    mov     x0, sp
    sxtw    x1, w13
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    ldr     w10, [sp, #220]             // denomDeciMah
    cmp     w10, #1
    blt     .Lt1_cs_nopct
    adr     x1, .Ls1_mah_dot
    bl      fmt_str
    fmov    w13, s22
    ldr     w10, [sp, #220]
    mov     w11, #100
    mul     w12, w13, w11
    add     w12, w12, w10, lsr #1
    udiv    w12, w12, w10
    cmp     w12, #100
    csel    w12, w11, w12, gt
    sxtw    x1, w12
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    b       .Lt1_cs_val_dr
.Lt1_cs_nopct:
    adr     x1, .Ls1_sp_mah
    bl      fmt_str
.Lt1_cs_val_dr:
    mov     w0, #1008
    add     w1, w28, #4
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #6
    mov     w5, #2
    bl      ui_text

    // Full-width rounded progress bar (x=72, y+46, w=936, h=14, r=7)
    mov     w0, #72
    add     w1, w28, #46
    mov     w2, #936
    mov     w3, #14
    mov     w4, #7
    ldr     w5, =C_TRACK
    mov     w6, #0
    bl      ui_rrect

    fmov    w13, s22
    fmov    w14, s20
    mov     w15, #936
    mul     w2, w13, w15
    udiv    w2, w2, w14
    cmp     w2, #14
    mov     w15, #14
    csel    w2, w15, w2, lt
    cmp     w2, #936
    mov     w15, #936
    csel    w2, w15, w2, gt
    mov     w0, #72
    add     w1, w28, #46
    mov     w3, #14
    mov     w4, #7
    fmov    w5, s23
    mov     w6, #0
    bl      ui_rrect

    add     w28, w28, #92
    fmov    w9, s21
    add     w9, w9, #1
    fmov    s21, w9
    b       .Lt1_cs_lp

.Lt1_c_apps:
    cbz     w25, .Lt1_after_c3
    add     w28, w28, #12
    mov     w0, #72
    mov     w1, w28
    adr     x2, .Ls1_top_apps
    ldr     w3, =C_VIO
    mov     w4, #5
    mov     w5, #0
    bl      ui_text_tr
    add     w28, w28, #44

    adrp    x9, g_c_vals
    add     x9, x9, :lo12:g_c_vals
    lsl     w10, w24, #1
    ldr     w10, [x9, w10, uxtw #2]
    cmp     w10, #1
    mov     w11, #1
    csel    w10, w11, w10, lt
    fmov    s20, w10

    mov     w9, #0
    fmov    s21, w9
.Lt1_ca_lp:
    fmov    w9, s21
    cmp     w9, w25
    bge     .Lt1_after_c3

    add     w10, w24, w9
    add     w10, w10, #1
    adrp    x11, g_c_loff
    add     x11, x11, :lo12:g_c_loff
    ldr     w12, [x11, w10, uxtw #2]
    adrp    x2, g_c_lbl
    add     x2, x2, :lo12:g_c_lbl
    add     x2, x2, w12, uxtw
    mov     w0, #72
    mov     w1, w28
    ldr     w3, =C_TXT
    mov     w4, #3
    mov     w5, #0
    bl      ui_text

    fmov    w9, s21
    add     w10, w24, w9
    lsl     w10, w10, #1
    adrp    x11, g_c_vals
    add     x11, x11, :lo12:g_c_vals
    ldr     w13, [x11, w10, uxtw #2]
    add     w10, w10, #1
    ldr     w14, [x11, w10, uxtw #2]
    fmov    s22, w13
    fmov    s23, w14                    // preserve app pct across fmt_dec/fmt_str!

    mov     x0, sp
    sxtw    x1, w13
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls1_mah_dot
    bl      fmt_str
    fmov    w14, s23
    sxtw    x1, w14
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #1008
    add     w1, w28, #4
    mov     x2, sp
    ldr     w3, =C_VIO
    mov     w4, #6
    mov     w5, #2
    bl      ui_text

    mov     w0, #72
    add     w1, w28, #46
    mov     w2, #936
    mov     w3, #14
    mov     w4, #7
    ldr     w5, =C_TRACK
    mov     w6, #0
    bl      ui_rrect

    fmov    w13, s22
    fmov    w14, s20
    mov     w15, #936
    mul     w2, w13, w15
    udiv    w2, w2, w14
    cmp     w2, #14
    mov     w15, #14
    csel    w2, w15, w2, lt
    cmp     w2, #936
    mov     w15, #936
    csel    w2, w15, w2, gt
    mov     w0, #72
    add     w1, w28, #46
    mov     w3, #14
    mov     w4, #7
    ldr     w5, =C_VIO
    mov     w6, #0
    bl      ui_rrect

    add     w28, w28, #92
    fmov    w9, s21
    add     w9, w9, #1
    fmov    s21, w9
    b       .Lt1_ca_lp

.Lt1_after_c3:
    add     w20, w20, w27
    add     w20, w20, #72

    // Update maxScroll for Tab 1 (take max of Left and Right columns in wide mode!)
    adrp    x12, g_wide_mode
    ldr     w12, [x12, :lo12:g_wide_mode]
    cbz     w12, .Lt1_mscr_calc
    ldr     w9, [x29, #92]
    add     w9, w9, #44
    cmp     w9, w20
    csel    w20, w9, w20, gt
.Lt1_mscr_calc:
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
    adrp    x10, g_max_scr_t1
    str     w9, [x10, :lo12:g_max_scr_t1]

    add     sp, sp, #256
    ldp     x28, xzr, [sp, #80]
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret
.size render_tab1, .-render_tab1

// ============================================================================
// render_settings_modal(x19=ctx) — Sleek HD Native Settings Modal with Switches
// ============================================================================
.global render_settings_modal
.type render_settings_modal, %function
render_settings_modal:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    sub     sp, sp, #128

    // Dimmed full-screen backdrop (full buf width: 1080 or 2124)
    mov     w0, #0
    bl      ui_set_col
    mov     w0, #0
    mov     w1, #0
    ldr     w2, [x19, #8]
    ldr     w3, [x19, #12]
    ldr     w4, =0xCC000000
    bl      ui_fill_rect

    // Clear underlying hitboxes so modal captures all taps cleanly
    str     wzr, [x19, #28]

    adrp    x9, g_prefs_flags
    ldr     w21, [x9, :lo12:g_prefs_flags]
    adrp    x9, g_wide_mode
    ldr     w27, [x9, :lo12:g_wide_mode]
    cbnz    w27, .Lsm_hdr_wide

    // Portrait modal card (x=54, w=972, h=1504, r=42)
    adrp    x9, g_top_in
    ldr     w20, [x9, :lo12:g_top_in]
    add     w20, w20, #48
    mov     w0, #54
    mov     w1, w20
    mov     w2, #972
    mov     w3, #1504
    mov     w4, #42
    tst     w21, #1
    ldr     w5, =C_CARD_DARK
    ldr     w9, =0xFF0A0A0A
    csel    w5, w9, w5, ne
    ldr     w6, =C_BRD_DARK
    bl      ui_rrect

    mov     w0, #96
    add     w1, w20, #38
    adr     x2, .Lsm_title
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #0
    bl      ui_text_tr

    mov     w0, #21
    bl      get_str
    mov     x2, x0
    ldrb    w9, [x2]
    cbnz    w9, .Lsm_pv_ok
    adr     x2, .Lsm_ver
.Lsm_pv_ok:
    mov     w0, #892
    add     w1, w20, #50
    ldr     w3, =C_DIM
    mov     w4, #6
    mov     w5, #2
    bl      ui_text

    mov     w0, #912
    add     w1, w20, #32
    mov     w2, #72
    mov     w3, #62
    adr     x4, .Lsm_x
    ldr     w5, =C_SUB
    mov     w6, #27
    bl      ui_pill

    mov     w0, #96
    add     w1, w20, #112
    mov     w2, #888
    mov     w3, #2
    ldr     w4, =C_BRD_DARK
    bl      ui_fill_rect
    b       .Lsm_rows_start

.Lsm_hdr_wide:
    // Wide 2-column landscape modal card (x=64, w=1996, h=866, centered vertically!)
    ldr     w20, [x19, #12]
    sub     w20, w20, #866
    asr     w20, w20, #1
    cmp     w20, #20
    mov     w9, #20
    csel    w20, w9, w20, lt
    mov     w0, #64
    mov     w1, w20
    mov     w2, #1996
    mov     w3, #866
    mov     w4, #42
    tst     w21, #1
    ldr     w5, =C_CARD_DARK
    ldr     w9, =0xFF0A0A0A
    csel    w5, w9, w5, ne
    ldr     w6, =C_BRD_DARK
    bl      ui_rrect

    mov     w0, #112
    add     w1, w20, #36
    adr     x2, .Lsm_title
    ldr     w3, =C_TXT
    mov     w4, #1
    mov     w5, #0
    bl      ui_text_tr

    mov     w0, #21
    bl      get_str
    mov     x2, x0
    ldrb    w9, [x2]
    cbnz    w9, .Lsm_wv_ok
    adr     x2, .Lsm_ver
.Lsm_wv_ok:
    mov     w0, #1924
    add     w1, w20, #48
    ldr     w3, =C_DIM
    mov     w4, #6
    mov     w5, #2
    bl      ui_text

    mov     w0, #1944
    add     w1, w20, #30
    mov     w2, #72
    mov     w3, #62
    adr     x4, .Lsm_x
    ldr     w5, =C_SUB
    mov     w6, #27
    bl      ui_pill

    mov     w0, #112
    add     w1, w20, #110
    mov     w2, #1900
    mov     w3, #2
    ldr     w4, =C_BRD_DARK
    bl      ui_fill_rect

    // Center vertical divider between Left (Rows 1..5b) and Right (Rows 6..9)
    mov     w0, #1061
    add     w1, w20, #132
    mov     w2, #2
    mov     w3, #704
    ldr     w4, =C_BRD_DARK
    bl      ui_fill_rect

    mov     w0, #16                     // shift Left Column rows cleanly to x=112..1000
    bl      ui_set_col

.Lsm_rows_start:

    // Row 1: Thème AMOLED pur (#000000)
    mov     w0, #96
    add     w1, w20, #142
    adr     x2, .Lsm_amoled
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #96
    add     w1, w20, #186
    adr     x2, .Lsm_amoled_s
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #876
    add     w1, w20, #150
    tst     w21, #1
    cset    w2, ne
    ldr     w3, =C_CYAN
    mov     w4, #16
    bl      draw_toggle_switch

    // Row 2: Schéma matériel complet (toutes les puces du PCB, y compris en veille)
    mov     w0, #96
    add     w1, w20, #256
    adr     x2, .Lsm_fullhw
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #96
    add     w1, w20, #300
    adr     x2, .Lsm_fullhw_s
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #876
    add     w1, w20, #264
    tst     w21, #512
    cset    w2, ne
    ldr     w3, =C_EMR
    mov     w4, #29
    bl      draw_toggle_switch

    // Row 3: Overlay flottant
    mov     w0, #96
    add     w1, w20, #370
    adr     x2, .Lsm_overlay
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #96
    add     w1, w20, #414
    adr     x2, .Lsm_overlay_s
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #876
    add     w1, w20, #378
    tst     w21, #8
    cset    w2, ne
    ldr     w3, =C_CYAN
    mov     w4, #17
    bl      draw_toggle_switch

    // Row 4: Opacité de l'overlay (Slider 20..100%)
    mov     w0, #96
    add     w1, w20, #488
    adr     x2, .Lsm_opacity
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    adrp    x9, g_ov_alpha
    ldr     w22, [x9, :lo12:g_ov_alpha]
    mov     x0, sp
    sxtw    x1, w22
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #984
    add     w1, w20, #488
    mov     x2, sp
    ldr     w3, =C_CYAN
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    // Slider track (x=96, y+552, w=888, h=14, r=7)
    mov     w0, #96
    add     w1, w20, #552
    mov     w2, #888
    mov     w3, #14
    mov     w4, #7
    ldr     w5, =C_TRACK
    mov     w6, #0
    bl      ui_rrect

    sub     w9, w22, #20
    cmp     w9, #0
    csel    w9, wzr, w9, lt
    cmp     w9, #80
    mov     w10, #80
    csel    w9, w10, w9, gt
    mov     w10, #888
    mul     w23, w9, w10
    mov     w10, #80
    udiv    w23, w23, w10               // fillW

    cmp     w23, #14
    blt     .Lsm_knob
    mov     w0, #96
    add     w1, w20, #552
    mov     w2, w23
    mov     w3, #14
    mov     w4, #7
    ldr     w5, =C_CYAN
    mov     w6, #0
    bl      ui_rrect
.Lsm_knob:
    add     w0, w23, #96
    add     w1, w20, #559
    mov     w2, #22
    ldr     w3, =C_CYAN
    bl      ui_glow_ball

    // Slider hit-box (action 100)
    mov     w0, #96
    add     w1, w20, #520
    mov     w2, #888
    mov     w3, #80
    mov     w4, #100
    bl      ui_hit_add

    // Row 5: Notification permanente
    mov     w0, #96
    add     w1, w20, #620
    adr     x2, .Lsm_notif
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #96
    add     w1, w20, #664
    adr     x2, .Lsm_notif_s
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #876
    add     w1, w20, #628
    tst     w21, #4
    cset    w2, ne
    ldr     w3, =C_EMR
    mov     w4, #18
    bl      draw_toggle_switch

    // Row 5b: Notifications d'alerte (charge bridée / surchauffe)
    mov     w0, #96
    add     w1, w20, #732
    adr     x2, .Lsm_alert
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #96
    add     w1, w20, #776
    adr     x2, .Lsm_alert_s
    ldr     w3, =C_DIM
    mov     w4, #4
    mov     w5, #0
    bl      ui_text_tr
    mov     w0, #876
    add     w1, w20, #740
    tst     w21, #0x2000
    cset    w2, ne
    ldr     w3, =C_AMB
    mov     w4, #33
    bl      draw_toggle_switch

    // Row 6: Fréquence de rafraîchissement
    // In wide 2-column modal, switch to Right Column (xShift=+1016) & align Row 6 to top (y -= 710)!
    cbz     w27, .Lsm_r6_start
    mov     w0, #1016
    bl      ui_set_col
    sub     w20, w20, #710
.Lsm_r6_start:
    mov     w0, #96
    add     w1, w20, #852
    adr     x2, .Lsm_rate
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    adrp    x9, g_poll_ms
    ldr     w22, [x9, :lo12:g_poll_ms]

    mov     w0, #96
    add     w1, w20, #904
    mov     w2, #280
    mov     w3, #62
    adr     x4, .Lsm_05s
    cmp     w22, #600
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, lt
    mov     w6, #19
    bl      ui_pill

    mov     w0, #400
    add     w1, w20, #904
    mov     w2, #280
    mov     w3, #62
    adr     x4, .Lsm_10s
    cmp     w22, #600
    blt     .Lsm_10_off
    cmp     w22, #1500
    bgt     .Lsm_10_off
    ldr     w5, =C_CYAN
    b       .Lsm_10_dr
.Lsm_10_off:
    ldr     w5, =C_SUB
.Lsm_10_dr:
    mov     w6, #20
    bl      ui_pill

    mov     w0, #704
    add     w1, w20, #904
    mov     w2, #280
    mov     w3, #62
    adr     x4, .Lsm_20s
    cmp     w22, #1500
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, gt
    mov     w6, #21
    bl      ui_pill

    // Row 7: Mode ADB sans Shizuku
    mov     w0, #96
    add     w1, w20, #1006
    adr     x2, .Lsm_adb_hdr
    ldr     w3, =C_EMR
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    mov     w0, #96
    add     w1, w20, #1056
    mov     w2, #888
    mov     w3, #66
    adr     x4, .Lsm_adb_btn
    ldr     w5, =C_EMR
    mov     w6, #22
    bl      ui_pill_tr

    // Row 8: Widgets & Historique
    mov     w0, #96
    add     w1, w20, #1162
    adr     x2, .Lsm_wid_hdr
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    mov     w0, #96
    add     w1, w20, #1214
    mov     w2, #280
    mov     w3, #66
    adr     x4, .Lsm_w21
    ldr     w5, =C_CYAN
    mov     w6, #24
    bl      ui_pill

    mov     w0, #400
    add     w1, w20, #1214
    mov     w2, #280
    mov     w3, #66
    adr     x4, .Lsm_w41
    ldr     w5, =C_CYAN
    mov     w6, #25
    bl      ui_pill

    mov     w0, #704
    add     w1, w20, #1214
    mov     w2, #280
    mov     w3, #66
    adr     x4, .Lsm_clr
    ldr     w5, =C_COR
    mov     w6, #23
    bl      ui_pill_tr

    // Row 9: Langue / Language (Auto | Français | English)
    mov     w0, #96
    add     w1, w20, #1316
    adr     x2, .Lsm_lang
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text_tr

    lsr     w22, w21, #11
    and     w22, w22, #3                // langMode: 0=Auto, 1=FR, 2=EN

    mov     w0, #96
    add     w1, w20, #1366
    mov     w2, #280
    mov     w3, #62
    adr     x4, .Lsm_lauto
    cmp     w22, #0
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #30
    bl      ui_pill

    mov     w0, #400
    add     w1, w20, #1366
    mov     w2, #280
    mov     w3, #62
    adr     x4, .Lsm_lfr
    cmp     w22, #1
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #31
    bl      ui_pill

    mov     w0, #704
    add     w1, w20, #1366
    mov     w2, #280
    mov     w3, #62
    adr     x4, .Lsm_len
    cmp     w22, #2
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #32
    bl      ui_pill

    cbz     w27, .Lsm_exit
    mov     w0, #0
    bl      ui_set_col
.Lsm_exit:
    add     sp, sp, #128
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size render_settings_modal, .-render_settings_modal

// ============================================================================
// Read-Only Tables & Strings
// ============================================================================
.section .rodata
.align 2
.Lsub_colors:
    .word C_CYAN, C_AMB, C_COR, C_LIME, C_BLUE, C_PINK, C_EMR, C_VIO
.Lsub_st_col:
    .word C_CYAN, C_AMB, C_COR, C_LIME, C_VIO

.Lsub_names_off:
    .word .Ln0-.Lsub_names_base, .Ln1-.Lsub_names_base, .Ln2-.Lsub_names_base, .Ln3-.Lsub_names_base
    .word .Ln4-.Lsub_names_base, .Ln5-.Lsub_names_base, .Ln6-.Lsub_names_base, .Ln7-.Lsub_names_base

.Lsub_names_base:
.Ln0: .asciz "Écran", "Screen"
.Ln1: .asciz "CPU (ASM freq)", "CPU (ASM)"
.Ln2: .asciz "Modem 4G/5G", "4G/5G Modem"
.Ln3: .asciz "Wi-Fi", "Wi-Fi"
.Ln4: .asciz "Bluetooth", "Bluetooth"
.Ln5: .asciz "NFC", "NFC"
.Ln6: .asciz "GPS / Capteurs", "GPS / Sensors"
.Ln7: .asciz "GPU / SoC", "GPU / SoC"

.Ls1_sub_hdr:   .asciz "CONSO TEMPS RÉEL PAR COMPOSANT", "REAL-TIME POWER BY COMPONENT"
.Ls1_pp:        .asciz "POWER PROFILE", "POWER PROFILE"
.Ls1_cal:       .asciz "AUTO-CALIBRÉ", "AUTO-CALIBRATED"
.Ls1_sys:       .asciz "SYSTÈME", "SYSTEM"
.Ls1_mw:        .asciz "mW"
.Ls1_dot:       .asciz " • "
.Ls1_lum:       .asciz "Lum. ", "Bri. "
.Ls1_cpu_frq:   .asciz "Charge fréq. ", "CPU load "
.Ls1_data:      .asciz "Actif (Data)", "Active (Data)"
.Ls1_actif:     .asciz "Actif", "Active"
.Ls1_desact:    .asciz "Désactivé", "Disabled"
.Ls1_veille:    .asciz "Veille", "Standby"
.Ls1_gps_act:   .asciz "GPS actif", "GPS active"
.Ls1_gpu_sub:   .asciz "GPU • RAM • Audio"
.Ls1_hist_hdr:  .asciz "HISTORIQUE ULTRA-OPTIMISÉ (RING-BUFFER 24 B/MIN)", "ULTRA-OPTIMIZED HISTORY (24 B/MIN RING BUFFER)"
.Ls1_1h:        .asciz "1H"
.Ls1_6h:        .asciz "6H"
.Ls1_24h:       .asciz "24H"
.Ls1_7j:        .asciz "7J", "7D"
.Ls1_mpow:      .asciz "Puissance (W)", "Power (W)"
.Ls1_mcmp:      .asciz "Composants", "Components"
.Ls1_mbat:      .asciz "Batterie %/°C", "Battery %/°C"
.Ls1_in_sp:     .asciz "In "
.Ls1_bat_sp:    .asciz "Bat "
.Ls1_sys_sp:    .asciz "Sys "
.Ls1_tmp_sp:    .asciz "Temp "
.Ls1_degc:      .asciz "°C"
.Ls1_cpu_s:     .asciz "CPU"
.Ls1_mod_s:     .asciz "Modem"
.Ls1_aut_s:     .asciz "Autre", "Other"
.Ls1_60d:       .asciz "60°"
.Ls1_30d:       .asciz "30°"
.Ls1_0d:        .asciz "0°"
.Ls1_collect:   .asciz "Collecte de l'historique en cours…", "Collecting history data…"
.Ls1_0w:        .asciz "0W"
.Ls1_100p:      .asciz "100%"
.Ls1_50p:       .asciz "50%"
.Ls1_0p:        .asciz "0%"
.Ls1_rb_pfx:    .asciz "Ring-Buffer binaire 24 B/min • ", "Binary Ring-Buffer 24 B/min • "
.Ls1_pts:       .asciz " pts • "
.Ls1_ko_max:    .asciz " Ko / 240 Ko max", " KB / 240 KB max"
.Ls1_apps_hdr:  .asciz "APPLICATIONS & BILAN CUMULÉ", "APPS & CUMULATIVE DRAIN"
.Ls1_loading:   .asciz "Chargement du bilan matériel…", "Loading hardware report…"
.Ls1_perm_btn:  .asciz "Autoriser Accès Utilisation", "Grant Usage Access"
.Ls1_sub_cum:   .asciz "SOUS-SYSTÈMES CUMULÉS (mAh)", "CUMULATIVE SUBSYSTEMS (mAh)"
.Ls1_top_apps:  .asciz "TOP APPLICATIONS", "TOP APPS"
.Ls1_sp_mah:    .asciz " mAh"
.Ls1_mah_dot:   .asciz " mAh • "
.Ls1_lt_001:    .asciz "<0.01"
.Ls1_det_pfx:   .asciz "Applis : ", "Apps: "
.Ls1_comp_empty:.asciz "Aucune appli enregistrée sur ce composant", "No app usage recorded for this component"

.Lsm_title:     .asciz "Paramètres Reborne", "Reborne Settings"
.Lsm_ver:       .asciz "v1.0.0"
.Lsm_x:         .asciz "×"
.Lsm_amoled:    .asciz "Thème AMOLED pur (#000000)", "Pure AMOLED Theme (#000000)"
.Lsm_amoled_s:  .asciz "Fond noir pur économie OLED", "True black background for OLED power saving"
.Lsm_fullhw:    .asciz "Schéma matériel complet", "Full Hardware Schematic"
.Lsm_fullhw_s:  .asciz "Affiche toutes les puces du PCB (y compris en veille)", "Show all detected PCB chips (including standby)"
.Lsm_overlay:   .asciz "Overlay flottant temps réel", "Live Floating Overlay"
.Lsm_overlay_s: .asciz "Pilule puissance par-dessus vos applis", "Floating power pill over your apps"
.Lsm_opacity:   .asciz "Opacité de l'overlay", "Overlay opacity"
.Lsm_notif:     .asciz "Notification permanente", "Persistent Notification"
.Lsm_notif_s:   .asciz "Télémétrie continue en barre d'état", "Continuous telemetry in status bar"
.Lsm_alert:     .asciz "Notifications d'alerte", "Alert Notifications"
.Lsm_alert_s:   .asciz "Alerte charge bridée, tension basse ou surchauffe", "Alert on throttled charge, low voltage or overheat"
.Lsm_rate:      .asciz "Fréquence de rafraîchissement", "Refresh rate"
.Lsm_05s:       .asciz "0.5s"
.Lsm_10s:       .asciz "1.0s"
.Lsm_20s:       .asciz "2.0s"
.Lsm_adb_hdr:   .asciz "Mode ADB matériel (sans Shizuku)", "Hardware ADB Mode (no Shizuku)"
.Lsm_adb_btn:   .asciz "Copier la commande ADB", "Copy ADB Command"
.Lsm_wid_hdr:   .asciz "Widgets écran d'accueil & Historique", "Home Screen Widgets & History"
.Lsm_w21:       .asciz "Widget 2×1"
.Lsm_w41:       .asciz "Widget 4×1"
.Lsm_clr:       .asciz "Vider hist.", "Clear hist."
.Lsm_lang:      .asciz "Langue", "Language"
.Lsm_lauto:     .asciz "Auto"
.Lsm_lfr:       .asciz "Français"
.Lsm_len:       .asciz "English"

.section .note.GNU-stack,"",%progbits
