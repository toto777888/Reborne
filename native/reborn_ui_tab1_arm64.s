// Reborne Pure-ASM Native UI Engine — Tab 1 (Conso & Historique) & Settings Modal (AArch64)
// Renders:
//   - Live 8-component Subsystem Donut Chart + grid
//   - 24B Ring-Buffer History Chart (1H/6H/24H/7J, Signed Power / Stacked Subsystems / Bat % & °C)
//     with real wall-clock X-axis timestamps & gap breaks!
//   - Cumulative BatteryStats / UsageStats Subsystems & Top Apps progress bars
//   - Full interactive Settings Modal (AMOLED, Overlay, Opacity Slider, Notif, Rate, ADB, Clear, Widgets)

.text
.align 4

.equ C_BG_DARK,    0xFF130B07
.equ C_CARD_DARK,  0xFF261710
.equ C_CARD_AMOL,  0xFF000000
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

// Helper: fmt_hhmm(x0=dst, w1=unixTsSec) -> x0=endPtr ("HH:mm" UTC+1/local offset? Uses wall-clock sec mod 86400)
// Note: Java passes local-offset-adjusted timestamps (tsSec + tzOffsetSec) for g_h_start/end/flat so HH:mm is exact local time!
.type fmt_hhmm, %function
fmt_hhmm:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp
    ldr     w9, =86400
    sdiv    w10, w1, w9
    msub    w11, w10, w9, w1
    cmp     w11, #0
    bge     .Lfhm_pos
    add     w11, w11, w9
.Lfhm_pos:
    mov     w9, #3600
    udiv    w12, w11, w9                // hours 0..23
    msub    w13, w12, w9, w11
    mov     w9, #60
    udiv    w13, w13, w9                // mins 0..59
    mov     w9, #10
    udiv    w14, w12, w9
    msub    w15, w14, w9, w12
    add     w14, w14, #'0'
    add     w15, w15, #'0'
    strb    w14, [x0], #1
    strb    w15, [x0], #1
    mov     w14, #':'
    strb    w14, [x0], #1
    udiv    w14, w13, w9
    msub    w15, w14, w9, w13
    add     w14, w14, #'0'
    add     w15, w15, #'0'
    strb    w14, [x0], #1
    strb    w15, [x0], #1
    strb    wzr, [x0]
    ldp     x29, x30, [sp], #16
    ret

// Helper: get_conso_str(w0=idx) -> x0
.type get_cstr, %function
get_cstr:
    adrp    x9, g_c_off
    add     x9, x9, :lo12:g_c_off
    ldr     w10, [x9, x0, lsl #2]
    adrp    x0, g_c_str
    add     x0, x0, :lo12:g_c_str
    add     x0, x0, w10, uxtw
    ret

// ============================================================================
// ui_draw_tab1(x19=ctx, w0=startY) -> w0=endY
// ============================================================================
.global ui_draw_tab1
.type ui_draw_tab1, %function
ui_draw_tab1:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    sub     sp, sp, #128

    mov     w20, w0                     // curY
    adrp    x21, g_tel
    add     x21, x21, :lo12:g_tel
    ldr     x22, [x21, #0]              // telFlags

    // ------------------------------------------------------------------------
    // CARD 1: CONSO TEMPS REEL PAR COMPOSANT (Donut + 8 Components)
    // ------------------------------------------------------------------------
    mov     w0, #16
    mov     w1, w20
    mov     w2, #608
    mov     w3, #358
    mov     w4, #0
    bl      ui_card

    mov     w0, #32
    add     w1, w20, #16
    adr     x2, .Ls1_sub_hdr
    ldr     w3, =C_CYAN
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    // Calibrated pill
    tst     x22, #4096                  // subCalib
    adr     x4, .Ls1_cal_on
    adr     x9, .Ls1_cal_off
    csel    x4, x4, x9, ne
    ldr     w5, =C_EMR
    ldr     w9, =C_AMB
    csel    w5, w5, w9, ne
    mov     w0, #440
    add     w1, w20, #10
    mov     w2, #168
    mov     w3, #28
    mov     w6, #0
    bl      ui_pill

    // Donut chart at (cx=128, cy=curY+136, r=74, halfThick=12)
    mov     w0, #128
    add     w1, w20, #136
    mov     w2, #74
    mov     w3, #12
    mov     w4, #-90
    mov     w5, #360
    ldr     w6, =C_TRACK
    bl      ui_ring_arc

    // Sum total subsystem mW (tel[32..39] at offsets 256..312)
    mov     x23, #0
    mov     w9, #0
.Lt1_sum:
    cmp     w9, #8
    bge     .Lt1_sum_ok
    add     w10, w9, #32
    ldr     x11, [x21, x10, lsl #3]
    cmp     x11, #0
    csel    x11, x11, xzr, gt
    add     x23, x23, x11
    add     w9, w9, #1
    b       .Lt1_sum
.Lt1_sum_ok:
    cmp     x23, #1
    blt     .Lt1_donut_txt

    // Draw 8 donut arcs
    mov     w24, #-90                   // curStartDeg
    mov     w25, #0                     // idx 0..7
    adrp    x26, .Lsub_cols
    add     x26, x26, :lo12:.Lsub_cols
.Lt1_arc:
    cmp     w25, #8
    bge     .Lt1_donut_txt
    add     w10, w25, #32
    ldr     x11, [x21, x10, lsl #3]
    cmp     x11, #1
    blt     .Lt1_arc_n
    mov     x12, #360
    mul     x11, x11, x12
    udiv    w27, w11, w23               // sweepDeg
    cmp     w27, #3
    blt     .Lt1_arc_n
    mov     w0, #128
    add     w1, w20, #136
    mov     w2, #74
    mov     w3, #12
    mov     w4, w24
    sub     w5, w27, #2                 // 2 deg gap between slices
    ldr     w6, [x26, x25, lsl #2]
    bl      ui_ring_arc
    add     w24, w24, w27
.Lt1_arc_n:
    add     w25, w25, #1
    b       .Lt1_arc

.Lt1_donut_txt:
    // Center Watts inside donut
    mov     x0, sp
    mov     x1, x23
    mov     w2, #0
    bl      fmt_watts
    mov     w0, #128
    add     w1, w20, #122
    mov     x2, sp
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #1
    bl      ui_text
    mov     w0, #128
    add     w1, w20, #144
    adr     x2, .Ls1_sys_sm
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    // Right 4 rows next to Donut (indices 0..3: Ecran, CPU, Modem, Wi-Fi)
    adrp    x26, .Lsub_cols
    add     x26, x26, :lo12:.Lsub_cols
    adrp    x27, .Lsub_names_off
    add     x27, x27, :lo12:.Lsub_names_off
    mov     w25, #0
.Lt1_r4:
    cmp     w25, #4
    bge     .Lt1_bot4
    mov     w9, #42
    mul     w24, w25, w9
    add     w24, w24, w20
    add     w24, w24, #56               // rowY

    // Color dot
    mov     w0, #242
    add     w1, w24, #9
    mov     w2, #6
    ldr     w3, [x26, x25, lsl #2]
    bl      ui_circle

    // Name
    ldr     w9, [x27, x25, lsl #2]
    adrp    x2, .Lsub_names
    add     x2, x2, :lo12:.Lsub_names
    add     x2, x2, w9, uxtw
    mov     w0, #258
    mov     w1, w24
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    // Right mW + %
    add     w10, w25, #32
    ldr     x11, [x21, x10, lsl #3]
    mov     x0, sp
    mov     x1, x11
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls1_mw_dot
    bl      fmt_str
    cmp     x23, #1
    mov     x12, #1
    csel    x12, x12, x23, lt
    mov     x10, #100
    add     w9, w25, #32
    ldr     x1, [x21, x9, lsl #3]
    mul     x1, x1, x10
    udiv    x1, x1, x12
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]

    mov     w0, #608
    mov     w1, w24
    mov     x2, sp
    ldr     w3, [x26, x25, lsl #2]
    mov     w4, #0x12
    mov     w5, #2
    bl      ui_text

    add     w25, w25, #1
    b       .Lt1_r4

    // Bottom 2x2 grid (indices 4..7: Bluetooth, NFC, GPS, GPU/SoC)
.Lt1_bot4:
    mov     w25, #4
.Lt1_b4_loop:
    cmp     w25, #8
    bge     .Lt1_sub_done
    sub     w9, w25, #4
    lsr     w10, w9, #1                 // row 0..1
    and     w11, w9, #1                 // col 0..1
    mov     w12, #294
    mul     w0, w11, w12
    add     w0, w0, #30                 // bx
    mov     w12, #56
    mul     w1, w10, w12
    add     w1, w1, w20
    add     w1, w1, #232                // by
    fmov    s24, w0
    fmov    s25, w1
    mov     w2, #286
    mov     w3, #48
    ldr     w4, =0x30442D1E
    bl      ui_inner_box

    fmov    w0, s24
    add     w0, w0, #14
    fmov    w1, s25
    add     w1, w1, #24
    mov     w2, #5
    ldr     w3, [x26, x25, lsl #2]
    bl      ui_circle

    ldr     w9, [x27, x25, lsl #2]
    adrp    x2, .Lsub_names
    add     x2, x2, :lo12:.Lsub_names
    add     x2, x2, w9, uxtw
    fmov    w0, s24
    add     w0, w0, #28
    fmov    w1, s25
    add     w1, w1, #16
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    add     w10, w25, #32
    ldr     x1, [x21, x10, lsl #3]
    mov     x0, sp
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls1_mw
    bl      fmt_str
    fmov    w0, s24
    add     w0, w0, #274
    fmov    w1, s25
    add     w1, w1, #16
    mov     x2, sp
    ldr     w3, [x26, x25, lsl #2]
    mov     w4, #0x12
    mov     w5, #2
    bl      ui_text

    add     w25, w25, #1
    b       .Lt1_b4_loop

.Lt1_sub_done:
    add     w20, w20, #372

    // ------------------------------------------------------------------------
    // CARD 2: HISTORIQUE RING-BUFFER 24 B/MIN (ASM mmap + Signed Power / Subs / Bat)
    // ------------------------------------------------------------------------
    mov     w0, #16
    mov     w1, w20
    mov     w2, #608
    mov     w3, #428
    mov     w4, #0
    bl      ui_card

    mov     w0, #32
    add     w1, w20, #16
    adr     x2, .Ls1_h_hdr
    ldr     w3, =C_AMB
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    // Timeframe pills: [1H] [6H] [24H] [7J] -> actionIds 7..10
    adrp    x9, g_h_ridx
    ldr     w24, [x9, :lo12:g_h_ridx]
    mov     w25, #0
    adrp    x26, .Lr_lbl_off
    add     x26, x26, :lo12:.Lr_lbl_off
.Lt1_rpills:
    cmp     w25, #4
    bge     .Lt1_mpills_start
    mov     w9, #84
    mul     w0, w25, w9
    add     w0, w0, #32
    add     w1, w20, #44
    mov     w2, #76
    mov     w3, #30
    ldr     w9, [x26, x25, lsl #2]
    adrp    x4, .Lr_lbls
    add     x4, x4, :lo12:.Lr_lbls
    add     x4, x4, w9, uxtw
    cmp     w25, w24
    ldr     w5, =C_CYAN
    ldr     w10, =C_SUB
    csel    w5, w5, w10, eq
    add     w6, w25, #7                 // ACT_RANGE_1H..7D
    bl      ui_pill
    add     w25, w25, #1
    b       .Lt1_rpills

    // Mode pills: [Puissance (W)] [Composants] [Bat %/°C] -> actionIds 11..13
.Lt1_mpills_start:
    adrp    x9, g_h_mode
    ldr     w24, [x9, :lo12:g_h_mode]
    mov     w0, #32
    add     w1, w20, #82
    mov     w2, #190
    mov     w3, #30
    adr     x4, .Ls1_m0
    cmp     w24, #0
    ldr     w5, =C_EMR
    ldr     w10, =C_SUB
    csel    w5, w5, w10, eq
    mov     w6, #11
    bl      ui_pill

    mov     w0, #230
    add     w1, w20, #82
    mov     w2, #174
    mov     w3, #30
    adr     x4, .Ls1_m1
    cmp     w24, #1
    ldr     w5, =C_EMR
    ldr     w10, =C_SUB
    csel    w5, w5, w10, eq
    mov     w6, #12
    bl      ui_pill

    mov     w0, #412
    add     w1, w20, #82
    mov     w2, #196
    mov     w3, #30
    adr     x4, .Ls1_m2
    cmp     w24, #2
    ldr     w5, =C_EMR
    ldr     w10, =C_SUB
    csel    w5, w5, w10, eq
    mov     w6, #13
    bl      ui_pill

    // Draw History Chart plot at topY = curY + 124 (height ~264)
    add     w0, w20, #124
    bl      ui_draw_hist_chart

    // Binary storage stats footer
    mov     x0, sp
    adr     x1, .Ls1_hst_pfx
    bl      fmt_str
    adrp    x9, g_h_cnt
    ldr     w1, [x9, :lo12:g_h_cnt]
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls1_hst_mid
    bl      fmt_str
    adrp    x9, g_h_bytes
    ldr     w1, [x9, :lo12:g_h_bytes]
    mov     w10, #10
    mul     w1, w1, w10
    lsr     w1, w1, #10                 // deci-KB
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls1_hst_sfx
    bl      fmt_str
    mov     w0, #32
    add     w1, w20, #398
    mov     x2, sp
    ldr     w3, =C_DIM
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    add     w20, w20, #442

    // ------------------------------------------------------------------------
    // CARD 3: APPLICATIONS & BILAN CUMULE
    // ------------------------------------------------------------------------
    adrp    x9, g_c_scnt
    ldr     w24, [x9, :lo12:g_c_scnt]   // subCount
    adrp    x9, g_c_acnt
    ldr     w25, [x9, :lo12:g_c_acnt]   // appCount
    add     w9, w24, w25
    mov     w10, #46
    mul     w26, w9, w10
    add     w26, w26, #140              // dynamic height

    mov     w0, #16
    mov     w1, w20
    mov     w2, #608
    mov     w3, w26
    mov     w4, #0
    bl      ui_card

    mov     w0, #32
    add     w1, w20, #16
    adr     x2, .Ls1_c_hdr
    ldr     w3, =C_VIO
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    // Refresh pill [↻]
    mov     w0, #564
    add     w1, w20, #10
    mov     w2, #44
    mov     w3, #30
    adr     x4, .Ls1_ref
    ldr     w5, =C_CYAN
    mov     w6, #14                     // ACT_REFRESH_CONSO
    bl      ui_pill

    // Source line
    mov     w0, #0
    bl      get_cstr
    mov     x2, x0
    mov     w0, #32
    add     w1, w20, #46
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    add     w27, w20, #76               // rowY

    // Optional UsageStats permission button (bit 1 of g_c_flags)
    adrp    x9, g_c_flags
    ldr     w9, [x9, :lo12:g_c_flags]
    tst     w9, #2
    beq     .Lt1_c_subs
    mov     w0, #32
    mov     w1, w27
    mov     w2, #250
    mov     w3, #34
    adr     x4, .Ls1_u_perm
    ldr     w5, =C_CYAN
    mov     w6, #15                     // ACT_USAGE_PERM
    bl      ui_pill
    add     w27, w27, #46

    // Cumulative subsystems bars
.Lt1_c_subs:
    cbz     w24, .Lt1_c_apps
    mov     w0, #32
    mov     w1, w27
    adr     x2, .Ls1_cs_hdr
    ldr     w3, =C_CYAN
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text
    add     w27, w27, #24

    adrp    x9, g_c_vals
    add     x9, x9, :lo12:g_c_vals
    ldr     w22, [x9, #0]               // maxDeciMah (sorted desc!)
    cmp     w22, #1
    mov     w10, #1
    csel    w22, w10, w22, lt

    mov     w23, #0
.Lt1_cs_loop:
    cmp     w23, w24
    bge     .Lt1_c_apps
    add     w0, w23, #1                 // str idx
    bl      get_cstr
    mov     x2, x0
    mov     w0, #32
    mov     w1, w27
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    adrp    x9, g_c_vals
    add     x9, x9, :lo12:g_c_vals
    lsl     w10, w23, #1
    ldr     w11, [x9, x10, lsl #2]      // deciMah
    add     w10, w10, #1
    ldr     w12, [x9, x10, lsl #2]      // ARGB color -> swap R & B to ABGR!
    and     w13, w12, #0xFF00FF00
    ubfx    w14, w12, #16, #8
    and     w15, w12, #0xFF
    orr     w12, w13, w14
    orr     w12, w12, w15, lsl #16      // ABGR
    fmov    s24, w11
    fmov    s25, w12

    mov     x0, sp
    sxtw    x1, w11
    mov     w2, #1
    mov     w3, #0
    bl      fmt_dec
    adr     x1, .Ls1_sp_mah
    bl      fmt_str
    mov     w0, #608
    mov     w1, w27
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    // Bar track + filled bar
    mov     w0, #32
    add     w1, w27, #22
    mov     w2, #576
    mov     w3, #10
    mov     w4, #5
    ldr     w5, =C_TRACK
    mov     w6, #0
    bl      ui_rrect

    fmov    w11, s24
    mov     w10, #576
    mul     w2, w11, w10
    udiv    w2, w2, w22
    cmp     w2, #14
    mov     w10, #14
    csel    w2, w10, w2, lt
    cmp     w2, #576
    mov     w10, #576
    csel    w2, w10, w2, gt
    mov     w0, #32
    add     w1, w27, #22
    mov     w3, #10
    mov     w4, #5
    fmov    w5, s25
    mov     w6, #0
    bl      ui_rrect

    add     w27, w27, #44
    add     w23, w23, #1
    b       .Lt1_cs_loop

    // Top Apps bars
.Lt1_c_apps:
    cbz     w25, .Lt1_end
    add     w27, w27, #6
    mov     w0, #32
    mov     w1, w27
    adr     x2, .Ls1_ca_hdr
    ldr     w3, =C_VIO
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text
    add     w27, w27, #24

    adrp    x9, g_c_vals
    add     x9, x9, :lo12:g_c_vals
    lsl     w10, w24, #1
    ldr     w22, [x9, x10, lsl #2]      // max app deciMah
    cmp     w22, #1
    mov     w11, #1
    csel    w22, w11, w22, lt

    mov     w23, #0
.Lt1_ca_loop:
    cmp     w23, w25
    bge     .Lt1_end
    add     w0, w24, w23
    add     w0, w0, #1
    bl      get_cstr
    mov     x2, x0
    mov     w0, #32
    mov     w1, w27
    ldr     w3, =C_TXT
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    adrp    x9, g_c_vals
    add     x9, x9, :lo12:g_c_vals
    add     w10, w24, w23
    lsl     w10, w10, #1
    ldr     w11, [x9, x10, lsl #2]      // deciMah
    add     w10, w10, #1
    ldr     w12, [x9, x10, lsl #2]      // pct
    fmov    s24, w11

    mov     x0, sp
    mov     w10, #10
    udiv    w1, w11, w10                // mAh int
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls1_mah_op
    bl      fmt_str
    sxtw    x1, w12
    mov     w2, #0
    bl      fmt_int
    adr     x1, .Ls1_pct_cl
    bl      fmt_str
    mov     w0, #608
    mov     w1, w27
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    mov     w0, #32
    add     w1, w27, #22
    mov     w2, #576
    mov     w3, #10
    mov     w4, #5
    ldr     w5, =C_TRACK
    mov     w6, #0
    bl      ui_rrect

    fmov    w11, s24
    mov     w10, #576
    mul     w2, w11, w10
    udiv    w2, w2, w22
    cmp     w2, #14
    mov     w10, #14
    csel    w2, w10, w2, lt
    cmp     w2, #576
    mov     w10, #576
    csel    w2, w10, w2, gt
    mov     w0, #32
    add     w1, w27, #22
    mov     w3, #10
    mov     w4, #5
    ldr     w5, =C_VIO
    mov     w6, #0
    bl      ui_rrect

    add     w27, w27, #44
    add     w23, w23, #1
    b       .Lt1_ca_loop

.Lt1_end:
    add     w0, w20, w26
    add     w0, w0, #16
    add     sp, sp, #128
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size ui_draw_tab1, .-ui_draw_tab1

// ============================================================================
// ui_draw_hist_chart(x19=ctx, w0=topY)
// Pure-ASM History Chart with REAL wall-clock X-axis, gap breaks, and Signed Battery Power!
// Modes: 0=Power (Signed!), 1=Subsystems (Stacked), 2=Battery (SOC% + Temp°C)
// ============================================================================
.type ui_draw_hist_chart, %function
ui_draw_hist_chart:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    sub     sp, sp, #64

    mov     w20, w0                     // topY (plot: x=82..600 [w=518], y=topY+28..topY+226 [h=198])
    adrp    x9, g_h_cnt
    ldr     w21, [x9, :lo12:g_h_cnt]    // count
    adrp    x9, g_h_mode
    ldr     w22, [x9, :lo12:g_h_mode]   // mode 0/1/2
    adrp    x9, g_h_start
    ldr     w23, [x9, :lo12:g_h_start]  // winStart
    adrp    x9, g_h_end
    ldr     w24, [x9, :lo12:g_h_end]    // winEnd
    sub     w25, w24, w23               // spanSec
    cmp     w25, #60
    mov     w9, #60
    csel    w25, w9, w25, lt

    // Draw Legend row at y = topY
    cmp     w22, #1
    beq     .Lhc_leg1
    cmp     w22, #2
    beq     .Lhc_leg2
    // Mode 0 legend (with generous spacing!)
    mov     w0, #82
    mov     w1, w20
    adr     x2, .Ls1_hl0
    ldr     w3, =C_CYAN
    mov     w4, #2
    mov     w5, #0
    bl      ui_text
    mov     w0, #232
    mov     w1, w20
    adr     x2, .Ls1_hl0b
    ldr     w3, =C_EMR
    mov     w4, #2
    mov     w5, #0
    bl      ui_text
    mov     w0, #464
    mov     w1, w20
    adr     x2, .Ls1_hl0c
    ldr     w3, =C_AMB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text
    b       .Lhc_chk_data
.Lhc_leg1:
    mov     w0, #82
    mov     w1, w20
    adr     x2, .Ls1_hl1
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text
    b       .Lhc_chk_data
.Lhc_leg2:
    mov     w0, #82
    mov     w1, w20
    adr     x2, .Ls1_hl2a
    ldr     w3, =C_EMR
    mov     w4, #2
    mov     w5, #0
    bl      ui_text
    mov     w0, #320
    mov     w1, w20
    adr     x2, .Ls1_hl2b
    ldr     w3, =C_COR
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

.Lhc_chk_data:
    // Always draw real wall-clock X-axis labels (start, mid, end) at y = topY + 238!
    mov     x0, sp
    mov     w1, w23
    bl      fmt_hhmm
    mov     w0, #82
    add     w1, w20, #238
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     x0, sp
    add     w1, w23, w25, lsr #1
    bl      fmt_hhmm
    mov     w0, #341
    add     w1, w20, #238
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text

    mov     x0, sp
    mov     w1, w24
    bl      fmt_hhmm
    mov     w0, #600
    add     w1, w20, #238
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    cbnz    w21, .Lhc_has_pts
    mov     w0, #341
    add     w1, w20, #120
    adr     x2, .Ls1_nodata
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #1
    bl      ui_text
    b       .Lhc_done

.Lhc_has_pts:
    // gapThresh = max(300, span / 24) stored in s20
    mov     w9, #24
    udiv    w10, w25, w9
    cmp     w10, #300
    mov     w9, #300
    csel    w10, w9, w10, lt
    fmov    s20, w10

    cmp     w22, #1
    beq     .Lhc_mode1
    cmp     w22, #2
    beq     .Lhc_mode2

    // ---- MODE 0: SIGNED POWER (In Cyan, Bat+ Emerald / Bat- Coral, Sys Amber) ----
    adrp    x26, g_h_flat
    add     x26, x26, :lo12:g_h_flat
    mov     w27, #2000                  // maxPosMw
    mov     w14, #0                     // maxNegMw
    mov     w9, #0
.Lhc0_mm:
    cmp     w9, w21
    bge     .Lhc0_mm_ok
    mov     w10, #48
    umull   x11, w9, w10
    add     x11, x26, x11
    ldr     w0, [x11, #4]               // pInCenti * 10 = mW
    mov     w12, #10
    mul     w0, w0, w12
    ldr     w1, [x11, #8]               // pBatCenti (signed!) * 10 = mW
    mul     w1, w1, w12
    ldr     w2, [x11, #12]              // pSysMw
    cmp     w0, w27
    csel    w27, w0, w27, gt
    cmp     w1, w27
    csel    w27, w1, w27, gt
    cmp     w2, w27
    csel    w27, w2, w27, gt
    neg     w3, w1
    cmp     w3, w14
    csel    w14, w3, w14, gt
    add     w9, w9, #1
    b       .Lhc0_mm
.Lhc0_mm_ok:
    add     w27, w27, w27, lsr #3
    mov     w9, #2000
    add     w27, w27, #1999
    udiv    w27, w27, w9
    mul     w27, w27, w9                // posTopMw
    cmp     w14, #100
    blt     .Lhc0_noneg
    add     w14, w14, w14, lsr #3
    mov     w9, #1000
    add     w14, w14, #999
    udiv    w14, w14, w9
    mul     w14, w14, w9
    b       .Lhc0_grid
.Lhc0_noneg:
    mov     w14, #0
.Lhc0_grid:
    fmov    s21, w14                    // negBotMw
    add     w15, w27, w14               // totalRangeMw
    fmov    s22, w15
    mov     w9, #198
    mul     w10, w27, w9
    udiv    w10, w10, w15
    add     w10, w10, w20
    add     w10, w10, #28
    fmov    s23, w10                    // yZero!

    // Grid lines: top (+posTopW), 0W, bottom (-negBotW)
    mov     w0, #82
    add     w1, w20, #28
    mov     w2, #518
    mov     w3, #1
    ldr     w4, =C_TRACK
    bl      ui_fill_rect
    mov     x0, sp
    mov     w10, #1000
    udiv    w1, w27, w10
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #76
    add     w1, w20, #21
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    fmov    w1, s23                     // yZero
    mov     w0, #82
    mov     w2, #518
    mov     w3, #1
    ldr     w4, =C_ZERO
    bl      ui_fill_rect
    mov     w0, #76
    fmov    w1, s23
    sub     w1, w1, #7
    adr     x2, .Ls1_0w
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    fmov    w14, s21
    cbz     w14, .Lhc0_draw
    mov     w0, #82
    add     w1, w20, #226
    mov     w2, #518
    mov     w3, #1
    ldr     w4, =C_TRACK
    bl      ui_fill_rect
    mov     x0, sp
    mov     w9, #'-'
    strb    w9, [x0], #1
    fmov    w14, s21
    mov     w10, #1000
    udiv    w1, w14, w10
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #76
    add     w1, w20, #219
    mov     x2, sp
    ldr     w3, =C_COR
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

.Lhc0_draw:
    // Plot 3 timed series (0=In Cyan, 1=Bat signed Emr/Cor, 2=Sys Amber)
    mov     w27, #0
.Lhc0_sloop:
    cmp     w27, #3
    bge     .Lhc_done
    mov     w9, #0
    fmov    s24, w9                     // i
.Lhc0_pt:
    fmov    w9, s24
    cmp     w9, w21
    bge     .Lhc0_snext
    mov     w10, #48
    umull   x11, w9, w10
    add     x11, x26, x11
    ldr     w12, [x11, #0]              // tsSec

    // X = 82 + clamp(ts - winStart, 0, span) * 518 / span
    sub     w13, w12, w23
    cmp     w13, #0
    csel    w13, wzr, w13, lt
    cmp     w13, w25
    csel    w13, w25, w13, gt
    mov     w14, #518
    umull   x13, w13, w14
    udiv    w2, w13, w25
    add     w2, w2, #82                 // curX

    // Value mW
    cmp     w27, #0
    bne     .Lhc0_v1
    ldr     w10, [x11, #4]
    mov     w14, #10
    mul     w10, w10, w14
    b       .Lhc0_vy
.Lhc0_v1:
    cmp     w27, #1
    bne     .Lhc0_v2
    ldr     w10, [x11, #8]
    mov     w14, #10
    mul     w10, w10, w14
    b       .Lhc0_vy
.Lhc0_v2:
    ldr     w10, [x11, #12]
.Lhc0_vy:
    // Y = yZero - (valMw * 198) / totalRangeMw
    mov     w14, #198
    smull   x13, w10, w14
    fmov    w15, s22
    sxtw    x15, w15
    sdiv    x13, x13, x15
    fmov    w14, s23                    // yZero
    sub     w3, w14, w13                // curY

    cbz     w9, .Lhc0_save
    // Check gap: ts - prevTs > gapThresh?
    fmov    w15, s25                    // prevTs
    sub     w15, w12, w15
    fmov    w16, s20                    // gapThresh
    cmp     w15, w16
    bgt     .Lhc0_save

    fmov    w0, s26                     // prevX
    fmov    w1, s27                     // prevY
    fmov    s25, w12
    fmov    s26, w2
    fmov    s27, w3

    ldr     w4, =C_CYAN
    cmp     w27, #2
    bne     .Lhc0_c1
    ldr     w4, =C_AMB
    b       .Lhc0_seg
.Lhc0_c1:
    cmp     w27, #1
    bne     .Lhc0_seg
    cmp     w10, #0
    ldr     w4, =C_EMR
    ldr     w15, =C_COR
    csel    w4, w4, w15, ge
    bge     .Lhc0_seg
    // Soft Coral fill downward from yZero to curY!
    stp     x0, x1, [sp, #16]
    stp     x2, x3, [sp, #32]
    sub     w2, w2, w0
    cmp     w2, #1
    mov     w15, #1
    csel    w2, w15, w2, lt
    fmov    w1, s23                     // yZero
    sub     w3, w3, w1
    ldr     w4, =0x2E5E3FF4
    bl      ui_fill_rect
    ldp     x0, x1, [sp, #16]
    ldp     x2, x3, [sp, #32]
    ldr     w4, =C_COR
.Lhc0_seg:
    mov     w5, #3
    bl      ui_line
    b       .Lhc0_next

.Lhc0_save:
    fmov    s25, w12
    fmov    s26, w2
    fmov    s27, w3
    // Draw dot if isolated point
    cmp     w21, #1
    bne     .Lhc0_next
    mov     w0, w2
    mov     w1, w3
    mov     w2, #4
    ldr     w3, =C_CYAN
    bl      ui_circle
.Lhc0_next:
    fmov    w9, s24
    add     w9, w9, #1
    fmov    s24, w9
    b       .Lhc0_pt
.Lhc0_snext:
    add     w27, w27, #1
    b       .Lhc0_sloop

    // ---- MODE 1: STACKED SUBSYSTEMS (5 vertical bars per timestamp bin!) ----
.Lhc_mode1:
    adrp    x26, g_h_flat
    add     x26, x26, :lo12:g_h_flat
    mov     w27, #1000                  // maxTotalMw (>= 1W)
    mov     w9, #0
.Lhc1_mm:
    cmp     w9, w21
    bge     .Lhc1_mm_ok
    mov     w10, #48
    umull   x11, w9, w10
    add     x11, x26, x11
    ldr     w0, [x11, #16]              // scr
    ldr     w1, [x11, #20]              // cpu
    ldr     w2, [x11, #24]              // mod
    ldr     w3, [x11, #28]              // wbt
    ldr     w4, [x11, #32]              // oth
    add     w0, w0, w1
    add     w0, w0, w2
    add     w0, w0, w3
    add     w0, w0, w4
    cmp     w0, w27
    csel    w27, w0, w27, gt
    add     w9, w9, #1
    b       .Lhc1_mm
.Lhc1_mm_ok:
    add     w27, w27, w27, lsr #3
    mov     w9, #1000
    add     w27, w27, #999
    udiv    w27, w27, w9
    mul     w27, w27, w9                // snapped maxW (mW)

    // Grid top & 0W
    mov     w0, #82
    add     w1, w20, #28
    mov     w2, #518
    mov     w3, #1
    ldr     w4, =C_TRACK
    bl      ui_fill_rect
    mov     w0, #82
    add     w1, w20, #226
    mov     w2, #518
    mov     w3, #1
    ldr     w4, =C_ZERO
    bl      ui_fill_rect

    mov     x0, sp
    mov     w10, #1000
    udiv    w1, w27, w10
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'W'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #76
    add     w1, w20, #21
    mov     x2, sp
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #2
    bl      ui_text

    // Draw stacked bar columns at exact real-time X for each point (clean, zero gap artifacts!)
    mov     w9, #0
    fmov    s24, w9
.Lhc1_bar:
    fmov    w9, s24
    cmp     w9, w21
    bge     .Lhc_done
    mov     w10, #48
    umull   x11, w9, w10
    add     x11, x26, x11
    ldr     w12, [x11, #0]              // tsSec
    sub     w13, w12, w23
    cmp     w13, #0
    csel    w13, wzr, w13, lt
    cmp     w13, w25
    csel    w13, w25, w13, gt
    mov     w14, #518
    umull   x13, w13, w14
    udiv    w13, w13, w25
    add     w13, w13, #82               // barX
    fmov    s25, w13
    add     w14, w20, #226              // curBotY
    fmov    s26, w14

    // 5 stacked slices (offsets 16, 20, 24, 28, 32 -> Cyan, Amber, Coral, Lime, Violet)
    fmov    d22, x11
    mov     w15, #0
    fmov    s27, w15
.Lhc1_sl:
    fmov    w15, s27
    cmp     w15, #5
    bge     .Lhc1_bn
    fmov    x11, d22
    add     w10, w15, #4
    ldr     w12, [x11, x10, lsl #2]     // mW
    mov     w14, #198
    mul     w3, w12, w14
    udiv    w3, w3, w27                 // sliceH
    cmp     w3, #1
    blt     .Lhc1_sln
    fmov    w1, s26
    sub     w1, w1, w3                  // topY
    fmov    s26, w1
    fmov    w0, s25
    sub     w0, w0, #2
    mov     w2, #5
    adrp    x10, .Lhsub_cols
    add     x10, x10, :lo12:.Lhsub_cols
    ldr     w4, [x10, x15, lsl #2]
    bl      ui_fill_rect
.Lhc1_sln:
    fmov    w15, s27
    add     w15, w15, #1
    fmov    s27, w15
    b       .Lhc1_sl
.Lhc1_bn:
    fmov    w9, s24
    add     w9, w9, #1
    fmov    s24, w9
    b       .Lhc1_bar

    // ---- MODE 2: BATTERY SOC% (left Emerald) & TEMP°C (right Coral) ----
.Lhc_mode2:
    mov     w0, #82
    add     w1, w20, #28
    mov     w2, #518
    mov     w3, #1
    ldr     w4, =C_TRACK
    bl      ui_fill_rect
    mov     w0, #82
    add     w1, w20, #127
    mov     w2, #518
    mov     w3, #1
    ldr     w4, =C_TRACK
    bl      ui_fill_rect
    mov     w0, #82
    add     w1, w20, #226
    mov     w2, #518
    mov     w3, #1
    ldr     w4, =C_ZERO
    bl      ui_fill_rect

    mov     w0, #76
    add     w1, w20, #21
    adr     x2, .Ls1_100p
    ldr     w3, =C_EMR
    mov     w4, #2
    mov     w5, #2
    bl      ui_text
    mov     w0, #76
    add     w1, w20, #219
    adr     x2, .Ls1_0p
    ldr     w3, =C_EMR
    mov     w4, #2
    mov     w5, #2
    bl      ui_text
    mov     w0, #606
    add     w1, w20, #21
    adr     x2, .Ls1_60d
    ldr     w3, =C_COR
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    adrp    x26, g_h_flat
    add     x26, x26, :lo12:g_h_flat
    // 2 series: w27=0 SOC (0..100, Emerald), w27=1 TempDeciC (0..600, Coral)
    mov     w27, #0
.Lhc2_sl:
    cmp     w27, #2
    bge     .Lhc_done
    mov     w9, #0
    fmov    s24, w9
.Lhc2_pt:
    fmov    w9, s24
    cmp     w9, w21
    bge     .Lhc2_sn
    mov     w10, #48
    umull   x11, w9, w10
    add     x11, x26, x11
    ldr     w12, [x11, #0]              // tsSec
    sub     w13, w12, w23
    cmp     w13, #0
    csel    w13, wzr, w13, lt
    cmp     w13, w25
    csel    w13, w25, w13, gt
    mov     w14, #518
    umull   x13, w13, w14
    udiv    w2, w13, w25
    add     w2, w2, #82

    cbnz    w27, .Lhc2_tmp
    ldr     w10, [x11, #36]             // soc 0..100
    mov     w14, #198
    mul     w10, w10, w14
    mov     w14, #100
    udiv    w10, w10, w14
    b       .Lhc2_y
.Lhc2_tmp:
    ldr     w10, [x11, #40]             // tempDeciC 0..600
    cmp     w10, #0
    csel    w10, wzr, w10, lt
    mov     w14, #600
    cmp     w10, w14
    csel    w10, w14, w10, gt
    mov     w15, #198
    mul     w10, w10, w15
    udiv    w10, w10, w14
.Lhc2_y:
    add     w3, w20, #226
    sub     w3, w3, w10
    cbz     w9, .Lhc2_sv
    fmov    w15, s25
    sub     w15, w12, w15
    fmov    w16, s20
    cmp     w15, w16
    bgt     .Lhc2_sv
    fmov    w0, s26
    fmov    w1, s27
    fmov    s25, w12
    fmov    s26, w2
    fmov    s27, w3
    cbz     w27, .Lhc2_ce
    ldr     w4, =C_COR
    b       .Lhc2_ln
.Lhc2_ce:
    ldr     w4, =C_EMR
.Lhc2_ln:
    mov     w5, #3
    bl      ui_line
    b       .Lhc2_nx
.Lhc2_sv:
    fmov    s25, w12
    fmov    s26, w2
    fmov    s27, w3
.Lhc2_nx:
    fmov    w9, s24
    add     w9, w9, #1
    fmov    s24, w9
    b       .Lhc2_pt
.Lhc2_sn:
    add     w27, w27, #1
    b       .Lhc2_sl

.Lhc_done:
    add     sp, sp, #64
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size ui_draw_hist_chart, .-ui_draw_hist_chart

// ============================================================================
// ui_draw_settings(x19=ctx)
// Pure-ASM Floating Settings Modal (AMOLED, Overlay + Opacity Slider, Notif, Rate, ADB, Clear, Widgets)
// ============================================================================
.global ui_draw_settings
.type ui_draw_settings, %function
ui_draw_settings:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    sub     sp, sp, #64

    // Dimmed scrim over entire screen
    mov     w0, #0
    mov     w1, #0
    ldr     w2, [x19, #8]
    ldr     w3, [x19, #12]
    ldr     w4, =0xB8000000
    bl      ui_fill_rect

    // Modal card centered vertically (w=568, h=640, x=36)
    ldr     w9, [x19, #12]
    sub     w20, w9, #640
    asr     w20, w20, #1
    cmp     w20, #40
    mov     w9, #40
    csel    w20, w9, w20, lt            // modalY

    adrp    x9, g_prefs_flags
    ldr     w21, [x9, :lo12:g_prefs_flags]
    mov     w0, #36
    mov     w1, w20
    mov     w2, #568
    mov     w3, #640
    mov     w4, #22
    tst     w21, #1
    ldr     w5, =C_CARD_DARK
    ldr     w9, =C_CARD_AMOL
    csel    w5, w9, w5, ne
    ldr     w6, =C_CYAN
    bl      ui_rrect

    // Title
    mov     w0, #62
    add     w1, w20, #24
    adr     x2, .Lset_title
    ldr     w3, =C_CYAN
    mov     w4, #0x13
    mov     w5, #0
    bl      ui_text

    // Row 1: AMOLED (y + 74)
    mov     w0, #62
    add     w1, w20, #78
    adr     x2, .Lset_amol
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text
    tst     w21, #1
    adr     x4, .Lset_on
    adr     x9, .Lset_off
    csel    x4, x4, x9, ne
    ldr     w5, =C_EMR
    ldr     w9, =C_SUB
    csel    w5, w5, w9, ne
    mov     w0, #488
    add     w1, w20, #70
    mov     w2, #90
    mov     w3, #34
    mov     w6, #16                     // ACT_SET_AMOLED
    bl      ui_pill

    // Row 2: Overlay (y + 126)
    mov     w0, #62
    add     w1, w20, #130
    adr     x2, .Lset_ov
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text
    tst     w21, #8
    adr     x4, .Lset_on
    adr     x9, .Lset_off
    csel    x4, x4, x9, ne
    ldr     w5, =C_EMR
    ldr     w9, =C_SUB
    csel    w5, w5, w9, ne
    mov     w0, #488
    add     w1, w20, #122
    mov     w2, #90
    mov     w3, #34
    mov     w6, #17                     // ACT_SET_OVERLAY
    bl      ui_pill

    // Row 3: Opacity Slider (y + 176)
    mov     w0, #62
    add     w1, w20, #178
    adr     x2, .Lset_opac
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    adrp    x9, g_ov_alpha
    ldr     w22, [x9, :lo12:g_ov_alpha] // 20..100
    mov     x0, sp
    sxtw    x1, w22
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'%'
    strb    w9, [x0], #1
    strb    wzr, [x0]
    mov     w0, #578
    add     w1, w20, #178
    mov     x2, sp
    ldr     w3, =C_CYAN
    mov     w4, #0x12
    mov     w5, #2
    bl      ui_text

    // Slider track x=62..578 (w=516), y=modalY+212
    mov     w0, #62
    add     w1, w20, #212
    mov     w2, #516
    mov     w3, #10
    mov     w4, #5
    ldr     w5, =C_TRACK
    mov     w6, #0
    bl      ui_rrect

    sub     w9, w22, #20
    mov     w10, #516
    mul     w9, w9, w10
    mov     w10, #80
    udiv    w23, w9, w10                // fillW 0..516
    mov     w0, #62
    add     w1, w20, #212
    mov     w2, w23
    mov     w3, #10
    mov     w4, #5
    ldr     w5, =C_CYAN
    mov     w6, #0
    bl      ui_rrect

    add     w0, w23, #62
    add     w1, w20, #217
    mov     w2, #12
    ldr     w3, =C_TXT
    bl      ui_circle

    // Slider interactive hit-box (actionId = 99)
    mov     w0, #62
    add     w1, w20, #196
    mov     w2, #516
    mov     w3, #44
    mov     w4, #99
    bl      ui_hit_add

    // Row 4: Notification persistante (y + 258)
    mov     w0, #62
    add     w1, w20, #262
    adr     x2, .Lset_notif
    ldr     w3, =C_TXT
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text
    tst     w21, #4
    adr     x4, .Lset_on
    adr     x9, .Lset_off
    csel    x4, x4, x9, ne
    ldr     w5, =C_EMR
    ldr     w9, =C_SUB
    csel    w5, w5, w9, ne
    mov     w0, #488
    add     w1, w20, #254
    mov     w2, #90
    mov     w3, #34
    mov     w6, #18                     // ACT_SET_NOTIF
    bl      ui_pill

    // Row 5: Refresh rate pills (y + 314)
    mov     w0, #62
    add     w1, w20, #312
    adr     x2, .Lset_rate
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text
    adrp    x9, g_poll_ms
    ldr     w22, [x9, :lo12:g_poll_ms]

    mov     w0, #62
    add     w1, w20, #340
    mov     w2, #100
    mov     w3, #34
    adr     x4, .Lset_r5
    cmp     w22, #500
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #19
    bl      ui_pill

    mov     w0, #174
    add     w1, w20, #340
    mov     w2, #100
    mov     w3, #34
    adr     x4, .Lset_r1
    cmp     w22, #1000
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #20
    bl      ui_pill

    mov     w0, #286
    add     w1, w20, #340
    mov     w2, #100
    mov     w3, #34
    adr     x4, .Lset_r2
    cmp     w22, #2000
    ldr     w5, =C_CYAN
    ldr     w9, =C_SUB
    csel    w5, w5, w9, eq
    mov     w6, #21
    bl      ui_pill

    // Row 6: ADB + Clear Cache (y + 402)
    mov     w0, #62
    add     w1, w20, #398
    tst     w21, #16                    // adbReady
    adr     x2, .Lset_adb_on
    adr     x9, .Lset_adb_off
    csel    x2, x2, x9, ne
    ldr     w3, =C_EMR
    ldr     w9, =C_SUB
    csel    w3, w3, w9, ne
    mov     w4, #0x12
    mov     w5, #0
    bl      ui_text

    mov     w0, #62
    add     w1, w20, #426
    mov     w2, #252
    mov     w3, #36
    adr     x4, .Lset_cp_adb
    ldr     w5, =C_CYAN
    mov     w6, #22                     // ACT_SET_COPY_ADB
    bl      ui_pill

    mov     w0, #326
    add     w1, w20, #426
    mov     w2, #252
    mov     w3, #36
    adr     x4, .Lset_clr
    ldr     w5, =C_COR
    mov     w6, #23                     // ACT_SET_CLEAR_HIST
    bl      ui_pill

    // Row 7: Home Screen Widgets (y + 486)
    mov     w0, #62
    add     w1, w20, #484
    adr     x2, .Lset_wid
    ldr     w3, =C_SUB
    mov     w4, #2
    mov     w5, #0
    bl      ui_text

    mov     w0, #62
    add     w1, w20, #512
    mov     w2, #240
    mov     w3, #36
    adr     x4, .Lset_wmini
    ldr     w5, =C_EMR
    mov     w6, #24                     // ACT_SET_PIN_MINI
    bl      ui_pill

    mov     w0, #314
    add     w1, w20, #512
    mov     w2, #264
    mov     w3, #36
    adr     x4, .Lset_wfull
    ldr     w5, =C_VIO
    mov     w6, #25                     // ACT_SET_PIN_FULL
    bl      ui_pill

    // Close button
    mov     w0, #418
    add     w1, w20, #576
    mov     w2, #160
    mov     w3, #42
    adr     x4, .Lset_close
    ldr     w5, =C_CYAN
    mov     w6, #98                     // TOGGLE SETTINGS OFF
    bl      ui_pill

    add     sp, sp, #64
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret
.size ui_draw_settings, .-ui_draw_settings

// ============================================================================
// READ-ONLY TABLES & STRINGS (TAB 1 & SETTINGS)
// ============================================================================
.section .rodata
.align 2
.Lsub_cols:
    .word C_CYAN, C_AMB, C_COR, C_LIME, C_BLUE, C_PINK, C_EMR, C_VIO
.Lhsub_cols:
    .word C_CYAN, C_AMB, C_COR, C_LIME, C_VIO

.Lsub_names_off:
    .word .Lsn0-.Lsub_names, .Lsn1-.Lsub_names, .Lsn2-.Lsub_names, .Lsn3-.Lsub_names
    .word .Lsn4-.Lsub_names, .Lsn5-.Lsub_names, .Lsn6-.Lsub_names, .Lsn7-.Lsub_names
.Lsub_names:
.Lsn0: .asciz "Écran"
.Lsn1: .asciz "CPU ASM"
.Lsn2: .asciz "Modem"
.Lsn3: .asciz "Wi-Fi"
.Lsn4: .asciz "Bluetooth"
.Lsn5: .asciz "NFC"
.Lsn6: .asciz "GPS"
.Lsn7: .asciz "GPU/SoC"

.align 2
.Lr_lbl_off:
    .word .Lrl0-.Lr_lbls, .Lrl1-.Lr_lbls, .Lrl2-.Lr_lbls, .Lrl3-.Lr_lbls
.Lr_lbls:
.Lrl0: .asciz "1H"
.Lrl1: .asciz "6H"
.Lrl2: .asciz "24H"
.Lrl3: .asciz "7J"

.Ls1_sub_hdr: .asciz "CONSO TEMPS RÉEL PAR COMPOSANT"
.Ls1_cal_on:  .asciz "AUTO-CALIBRÉ"
.Ls1_cal_off: .asciz "POWER PROFILE"
.Ls1_sys_sm:  .asciz "SYSTÈME"
.Ls1_mw_dot:  .asciz "mW • "
.Ls1_mw:      .asciz "mW"
.Ls1_h_hdr:   .asciz "HISTORIQUE RING-BUFFER (24 B/MIN)"
.Ls1_m0:      .asciz "Puissance (W)"
.Ls1_m1:      .asciz "Composants"
.Ls1_m2:      .asciz "Bat % / °C"
.Ls1_hl0:     .asciz "In (Cyan)"
.Ls1_hl0b:    .asciz "Bat + / - (Cor.)"
.Ls1_hl0c:    .asciz "Sys (Ambre)"
.Ls1_hl1:     .asciz "Écran • CPU • Modem • WiFi • Autre"
.Ls1_hl2a:    .asciz "Batterie % (Vert)"
.Ls1_hl2b:    .asciz "Temp °C (Corail)"
.Ls1_nodata:  .asciz "Collecte de l'historique en cours…"
.Ls1_0w:      .asciz "0W"
.Ls1_100p:    .asciz "100%"
.Ls1_0p:      .asciz "0%"
.Ls1_60d:     .asciz "60°"
.Ls1_hst_pfx: .asciz "ASM mmap 24 B/min • "
.Ls1_hst_mid: .asciz " pts • "
.Ls1_hst_sfx: .asciz " Ko / 240 Ko"
.Ls1_c_hdr:   .asciz "APPLICATIONS & BILAN CUMULÉ"
.Ls1_ref:     .asciz "↻"
.Ls1_u_perm:  .asciz "AUTORISER USAGE"
.Ls1_cs_hdr:  .asciz "SOUS-SYSTÈMES CUMULÉS (mAh)"
.Ls1_ca_hdr:  .asciz "TOP APPLICATIONS"
.Ls1_sp_mah:  .asciz " mAh"
.Ls1_mah_op:  .asciz " mAh ("
.Ls1_pct_cl:  .asciz "%)"
.Lset_title:  .asciz "PARAMÈTRES REBORNE (ASM UI)"
.Lset_amol:   .asciz "Thème AMOLED pur (#000000)"
.Lset_ov:     .asciz "Overlay flottant en direct"
.Lset_opac:   .asciz "Opacité overlay (glisser)"
.Lset_notif:  .asciz "Notification persistante"
.Lset_rate:   .asciz "Fréquence de rafraîchissement"
.Lset_on:     .asciz "ON"
.Lset_off:    .asciz "OFF"
.Lset_r5:     .asciz "0.5s"
.Lset_r1:     .asciz "1.0s"
.Lset_r2:     .asciz "2.0s"
.Lset_adb_on: .asciz "Mode ADB autonome — ACTIF"
.Lset_adb_off:.asciz "Mode ADB autonome (PC)"
.Lset_cp_adb: .asciz "Copier cmd ADB"
.Lset_clr:    .asciz "Vider hist."
.Lset_wid:    .asciz "Widgets écran d'accueil"
.Lset_wmini:  .asciz "+ Mini (2×1)"
.Lset_wfull:  .asciz "+ Dash (4×1)"
.Lset_close:  .asciz "FERMER"

.section .note.GNU-stack,"",%progbits
