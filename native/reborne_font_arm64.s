// Reborne Pure-ASM HD Anti-Aliased 2D SDF Rasterizer & Roboto Alpha-Atlas Engine (AArch64)
// Zero libc, zero Skia, zero EGL/GL — direct NEON/SDF RGBA_8888 framebuffer rendering at 1080p HD.
// All colors are little-endian ABGR8888 (0xAABBGGRR) matching WINDOW_FORMAT_RGBA_8888.
//
// Framebuffer context struct (passed in x19 throughout UI renderer):
//   [x19 + 0]  = uint32_t* bits
//   [x19 + 8]  = int32_t   width  (logical 1080)
//   [x19 + 12] = int32_t   height
//   [x19 + 16] = int32_t   stride (pixels per row)
//   [x19 + 20] = int32_t   clipTop (inclusive)
//   [x19 + 24] = int32_t   clipBot (exclusive)
//   [x19 + 28] = int32_t   hitCount (0..64)
//   [x19 + 32] = HitBox*   hitTable (each 20 bytes: x, y, w, h, actionId)
//
// Font styles (uploaded once at startup from system Roboto / Roboto Mono into .bss):
//   0 = Sans Bold   58px (REBORNE title, big KPI values)
//   1 = Sans Bold   44px (Protocol title, PMIC %, flow KPI, modal title)
//   2 = Sans Bold   34px (Section headers, tabs, component names, chip names)
//   3 = Sans Reg    31px (Metric labels, pill buttons, settings, descriptions)
//   4 = Sans Reg    26px (Footnotes, subtitles, chart axis)
//   5 = Sans Bold   24px (Micro uppercase labels)
//   6 = Mono Reg    27px (Telemetry badge, chip bus/driver, ring-buffer footer)

.text
.align 4

// ============================================================================
// JNI: void nativeUiSetFontAtlas(byte[] pixels, int pixelLen, int[] metrics, int[] ascents)
// Copies 8-bit Roboto alpha atlas into .bss once at startup.
// ============================================================================
.global Java_com_reborne_power_NativeCore_nativeUiSetFontAtlas
.type Java_com_reborne_power_NativeCore_nativeUiSetFontAtlas, %function
Java_com_reborne_power_NativeCore_nativeUiSetFontAtlas:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]

    mov     x19, x0                     // env
    mov     x20, x2                     // byte[] pixels
    mov     w21, w3                     // pixelLen
    mov     x22, x4                     // int[] metrics (7*128*4 = 3584)
    mov     x23, x5                     // int[] ascents (7)

    cbz     x20, .Lfa_ret
    cbz     x22, .Lfa_ret
    cbz     x23, .Lfa_ret
    cmp     w21, #1
    blt     .Lfa_ret
    mov     w9, #0x100000               // 1 MB cap
    cmp     w21, w9
    csel    w21, w9, w21, gt

    // Copy pixels via GetByteArrayRegion (offset 1600)
    ldr     x9, [x19]
    ldr     x9, [x9, #1600]
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w3, w21
    adrp    x4, g_font_pixels
    add     x4, x4, :lo12:g_font_pixels
    blr     x9

    // Copy metrics (3584 ints) via GetIntArrayRegion (offset 1624)
    ldr     x9, [x19]
    ldr     x9, [x9, #1624]
    mov     x0, x19
    mov     x1, x22
    mov     w2, #0
    mov     w3, #3584
    adrp    x4, g_font_metrics
    add     x4, x4, :lo12:g_font_metrics
    blr     x9

    // Copy ascents (7 ints) via GetIntArrayRegion (offset 1624)
    ldr     x9, [x19]
    ldr     x9, [x9, #1624]
    mov     x0, x19
    mov     x1, x23
    mov     w2, #0
    mov     w3, #7
    adrp    x4, g_font_ascents
    add     x4, x4, :lo12:g_font_ascents
    blr     x9

    adrp    x9, g_font_ready
    mov     w10, #1
    str     w10, [x9, :lo12:g_font_ready]

.Lfa_ret:
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret
.size Java_com_reborne_power_NativeCore_nativeUiSetFontAtlas, .-Java_com_reborne_power_NativeCore_nativeUiSetFontAtlas

// ============================================================================
// ui_clear(x19=ctx, w0=abgr_color)
// ui_clear_from(x19=ctx, w0=abgr_color, w1=yStart)
// High-throughput NEON clear (64 B / 16 px per iter) skipping occluded top band!
// ============================================================================
.global ui_clear
.global ui_clear_from
.type ui_clear, %function
ui_clear:
    mov     w1, #0
.type ui_clear_from, %function
ui_clear_from:
    ldr     x2, [x19, #0]
    cbz     x2, .Lclr_ret
    ldr     w3, [x19, #12]              // height
    ldr     w4, [x19, #16]              // stride
    cmp     w1, #0
    csel    w1, wzr, w1, lt
    cmp     w1, w3
    bge     .Lclr_ret
    sub     w3, w3, w1                  // remRows = height - yStart
    umull   x5, w1, w4                  // startOffsetPx = yStart * stride
    add     x1, x2, x5, lsl #2          // x1 = dstPtr
    umull   x4, w3, w4                  // totalPx = remRows * stride
    dup     v0.4s, w0
    lsr     x5, x4, #4                  // 16 px (64B) / iter
    cbz     x5, .Lclr_tail16
.Lclr_loop16:
    stp     q0, q0, [x1], #32
    stp     q0, q0, [x1], #32
    subs    x5, x5, #1
    bne     .Lclr_loop16
.Lclr_tail16:
    and     x5, x4, #15
    lsr     x6, x5, #3
    cbz     x6, .Lclr_tail8
    stp     q0, q0, [x1], #32
.Lclr_tail8:
    and     x5, x5, #7
    cbz     x5, .Lclr_ret
.Lclr_loop1:
    str     w0, [x1], #4
    subs    x5, x5, #1
    bne     .Lclr_loop1
.Lclr_ret:
    ret
.size ui_clear_from, .-ui_clear_from
.size ui_clear, .-ui_clear

// ============================================================================
// ui_put_px(x19=ctx, w0=x, w1=y, w2=abgr_color)
// Clipped single pixel with 8-bit alpha blending. Preserves x19..x28, v0..v31.
// ============================================================================
.global ui_put_px
.type ui_put_px, %function
ui_put_px:
    cmp     w0, #0
    blt     .Lpx_ret
    ldr     w9, [x19, #8]
    cmp     w0, w9
    bge     .Lpx_ret
    ldr     w9, [x19, #20]
    cmp     w1, w9
    blt     .Lpx_ret
    ldr     w9, [x19, #24]
    cmp     w1, w9
    bge     .Lpx_ret
    ldr     w9, [x19, #16]
    ldr     x10, [x19, #0]
    umull   x11, w1, w9
    add     x11, x11, w0, uxtw
    add     x10, x10, x11, lsl #2

    lsr     w12, w2, #24
    cbz     w12, .Lpx_ret
    cmp     w12, #255
    beq     .Lpx_opaque

    ldr     w13, [x10]
    mov     w14, #255
    sub     w14, w14, w12

    and     w15, w2, #0xFF
    and     w16, w13, #0xFF
    mul     w15, w15, w12
    madd    w15, w16, w14, w15
    add     w15, w15, #128
    lsr     w15, w15, #8

    ubfx    w16, w2, #8, #8
    ubfx    w17, w13, #8, #8
    mul     w16, w16, w12
    madd    w16, w17, w14, w16
    add     w16, w16, #128
    lsr     w16, w16, #8

    ubfx    w17, w2, #16, #8
    ubfx    w9, w13, #16, #8
    mul     w17, w17, w12
    madd    w17, w9, w14, w17
    add     w17, w17, #128
    lsr     w17, w17, #8

    orr     w15, w15, w16, lsl #8
    orr     w15, w15, w17, lsl #16
    orr     w15, w15, #0xFF000000
    str     w15, [x10]
    ret
.Lpx_opaque:
    str     w2, [x10]
.Lpx_ret:
    ret
.size ui_put_px, .-ui_put_px

// ============================================================================
// ui_put_px_cov(x19=ctx, w0=x, w1=y, w2=abgr_color, w3=cov_0_255)
// Blends pixel with coverage multiplier — ZERO hardware udiv (exact /255 shift)!
// Preserves v0..v31.
// ============================================================================
.global ui_put_px_cov
.type ui_put_px_cov, %function
ui_put_px_cov:
    cbz     w3, .Lpxc_ret
    lsr     w9, w2, #24
    cbz     w9, .Lpxc_ret
    mul     w9, w9, w3
    add     w9, w9, #128
    add     w9, w9, w9, lsr #8
    lsr     w9, w9, #8                  // exact (a * cov + 127) / 255 in 3 cycles!
    cbz     w9, .Lpxc_ret
    and     w2, w2, #0x00FFFFFF
    orr     w2, w2, w9, lsl #24
    b       ui_put_px
.Lpxc_ret:
    ret
.size ui_put_px_cov, .-ui_put_px_cov

// ============================================================================
// ui_fill_rect(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=color)
// Fast clipped rectangle fill: NEON 64B/iter opaque + NEON 4px/iter alpha blend!
// ============================================================================
.global ui_fill_rect
.type ui_fill_rect, %function
ui_fill_rect:
    adrp    x9, g_gpu_active
    ldr     w9, [x9, :lo12:g_gpu_active]
    cbnz    w9, gpu_fill_rect
    cmp     w2, #0
    ble     .Lfr_ret
    cmp     w3, #0
    ble     .Lfr_ret
    lsr     w12, w4, #24
    cbz     w12, .Lfr_ret

    add     w5, w0, w2
    add     w6, w1, w3
    ldr     w9, [x19, #8]
    ldr     w10, [x19, #20]
    ldr     w11, [x19, #24]

    cmp     w0, #0
    csel    w0, wzr, w0, lt
    cmp     w5, w9
    csel    w5, w9, w5, gt
    cmp     w1, w10
    csel    w1, w10, w1, lt
    cmp     w6, w11
    csel    w6, w11, w6, gt

    subs    w2, w5, w0
    ble     .Lfr_ret
    subs    w3, w6, w1
    ble     .Lfr_ret

    ldr     x7, [x19, #0]
    ldr     w8, [x19, #16]
    umull   x9, w1, w8
    add     x9, x9, w0, uxtw
    add     x7, x7, x9, lsl #2
    lsl     x8, x8, #2

    cmp     w12, #255
    bne     .Lfr_alpha

    dup     v0.4s, w4
.Lfr_row:
    mov     x9, x7
    lsr     w10, w2, #4
    cbz     w10, .Lfr_rtail16
.Lfr_col16:
    stp     q0, q0, [x9], #32
    stp     q0, q0, [x9], #32
    subs    w10, w10, #1
    bne     .Lfr_col16
.Lfr_rtail16:
    and     w10, w2, #15
    lsr     w11, w10, #2
    cbz     w11, .Lfr_rtail4
.Lfr_col4:
    str     q0, [x9], #16
    subs    w11, w11, #1
    bne     .Lfr_col4
.Lfr_rtail4:
    and     w10, w10, #3
    cbz     w10, .Lfr_rnext
.Lfr_col1:
    str     w4, [x9], #4
    subs    w10, w10, #1
    bne     .Lfr_col1
.Lfr_rnext:
    add     x7, x7, x8
    subs    w3, w3, #1
    bne     .Lfr_row
    ret

.Lfr_alpha:
    // Precompute scalar premul channels + NEON 4-pixel vectors:
    // v0.8h = [R*a+128, G*a+128, B*a+128, 0,  R*a+128, G*a+128, B*a+128, 0]
    // v6.8h = dup(255 - a)
    // v7.4s = dup(0xFF000000)
    mov     w14, #255
    sub     w14, w14, w12               // invA
    and     w15, w4, #0xFF
    mul     w15, w15, w12
    ubfx    w16, w4, #8, #8
    mul     w16, w16, w12
    ubfx    w17, w4, #16, #8
    mul     w17, w17, w12

    // Only build NEON setup if width >= 4
    cmp     w2, #4
    blt     .Lfra_row_scalar
    add     w5, w15, #128
    add     w6, w16, #128
    add     w11, w17, #128
    orr     w5, w5, w6, lsl #16         // [R*a+128, G*a+128] packed
    dup     v0.4s, w5                   // [R, G, R, G, R, G, R, G]
    ins     v0.h[2], w11
    ins     v0.h[3], wzr
    ins     v0.h[6], w11
    ins     v0.h[7], wzr
    dup     v6.8h, w14
    ldr     w5, =0xFF000000
    dup     v7.4s, w5

.Lfra_row:
    mov     x9, x7
    lsr     w10, w2, #3                 // 8 pixels per unrolled NEON iteration!
    cbz     w10, .Lfra_tail8
.Lfra_col8:
    ldp     q1, q29, [x9]               // issue both loads back-to-back (uses only v0..v7, v29..v31!)
    uxtl    v2.8h, v1.8b
    uxtl2   v3.8h, v1.16b
    uxtl    v30.8h, v29.8b
    uxtl2   v31.8h, v29.16b
    mov     v4.16b, v0.16b
    mov     v5.16b, v0.16b
    mla     v4.8h, v2.8h, v6.8h
    mla     v5.8h, v3.8h, v6.8h
    shrn    v2.8b, v4.8h, #8
    shrn2   v2.16b, v5.8h, #8
    mov     v4.16b, v0.16b
    mov     v5.16b, v0.16b
    mla     v4.8h, v30.8h, v6.8h
    mla     v5.8h, v31.8h, v6.8h
    shrn    v30.8b, v4.8h, #8
    shrn2   v30.16b, v5.8h, #8
    orr     v2.16b, v2.16b, v7.16b
    orr     v30.16b, v30.16b, v7.16b
    stp     q2, q30, [x9], #32
    subs    w10, w10, #1
    bne     .Lfra_col8
.Lfra_tail8:
    and     w10, w2, #7
    lsr     w11, w10, #2
    cbz     w11, .Lfra_tail4
.Lfra_col4:
    ldr     q1, [x9]
    uxtl    v2.8h, v1.8b
    uxtl2   v3.8h, v1.16b
    mov     v4.16b, v0.16b
    mov     v5.16b, v0.16b
    mla     v4.8h, v2.8h, v6.8h
    mla     v5.8h, v3.8h, v6.8h
    shrn    v2.8b, v4.8h, #8
    shrn2   v2.16b, v5.8h, #8
    orr     v2.16b, v2.16b, v7.16b
    str     q2, [x9], #16
.Lfra_tail4:
    and     w10, w10, #3
    cbz     w10, .Lfra_rnext
.Lfra_col_t:
    ldr     w13, [x9]
    and     w5, w13, #0xFF
    madd    w5, w5, w14, w15
    add     w5, w5, #128
    lsr     w5, w5, #8
    ubfx    w6, w13, #8, #8
    madd    w6, w6, w14, w16
    add     w6, w6, #128
    lsr     w6, w6, #8
    ubfx    w11, w13, #16, #8
    madd    w11, w11, w14, w17
    add     w11, w11, #128
    lsr     w11, w11, #8
    orr     w5, w5, w6, lsl #8
    orr     w5, w5, w11, lsl #16
    orr     w5, w5, #0xFF000000
    str     w5, [x9], #4
    subs    w10, w10, #1
    bne     .Lfra_col_t
.Lfra_rnext:
    add     x7, x7, x8
    subs    w3, w3, #1
    bne     .Lfra_row
    ret

.Lfra_row_scalar:
    mov     x9, x7
    mov     w10, w2
.Lfra_col_s:
    ldr     w13, [x9]
    and     w5, w13, #0xFF
    madd    w5, w5, w14, w15
    add     w5, w5, #128
    lsr     w5, w5, #8
    ubfx    w6, w13, #8, #8
    madd    w6, w6, w14, w16
    add     w6, w6, #128
    lsr     w6, w6, #8
    ubfx    w11, w13, #16, #8
    madd    w11, w11, w14, w17
    add     w11, w11, #128
    lsr     w11, w11, #8
    orr     w5, w5, w6, lsl #8
    orr     w5, w5, w11, lsl #16
    orr     w5, w5, #0xFF000000
    str     w5, [x9], #4
    subs    w10, w10, #1
    bne     .Lfra_col_s
    add     x7, x7, x8
    subs    w3, w3, #1
    bne     .Lfra_row_scalar
.Lfr_ret:
    ret
.size ui_fill_rect, .-ui_fill_rect

// ============================================================================
// ui_rrect(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=radius, w5=fillCol, w6=strokeCol)
// True 8-bit Anti-Aliased SDF Rounded Rectangle with smooth 2px border!
// Fast NEON fill for interior spans; exact Euclidean AA only on corner pixels.
// ============================================================================
.global ui_rrect
.type ui_rrect, %function
ui_rrect:
    adrp    x9, g_gpu_active
    ldr     w9, [x9, :lo12:g_gpu_active]
    cbnz    w9, gpu_rrect
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    stp     x28, xzr, [sp, #80]

    cmp     w2, #2
    blt     .Lrr_done
    cmp     w3, #2
    blt     .Lrr_done

    // Quick clipY reject
    ldr     w9, [x19, #20]
    ldr     w10, [x19, #24]
    add     w11, w1, w3
    cmp     w11, w9
    ble     .Lrr_done
    cmp     w1, w10
    bge     .Lrr_done

    mov     w20, w0                     // x
    mov     w21, w1                     // y
    mov     w22, w2                     // w
    mov     w23, w3                     // h
    lsr     w9, w2, #1
    lsr     w10, w3, #1
    cmp     w9, w10
    csel    w9, w9, w10, lt
    cmp     w4, w9
    csel    w24, w9, w4, gt             // clamped r >= 0
    cmp     w24, #2
    mov     w9, #2
    csel    w24, w9, w24, lt
    mov     w25, w5                     // fillCol
    mov     w26, w6                     // strokeCol

    // 1) Fast middle straight band [y+r .. y+h-r] (if h > 2*r)
    sub     w9, w23, w24, lsl #1        // midH = h - 2*r
    cmp     w9, #1
    blt     .Lrr_corners
    mov     w27, w9                     // midH
    add     w28, w21, w24               // midY = y + r

    cbz     w26, .Lrr_mid_fill_only
    // Interior fill inset by 2px on left & right
    add     w0, w20, #2
    mov     w1, w28
    sub     w2, w22, #4
    mov     w3, w27
    mov     w4, w25
    bl      ui_fill_rect
    // Left 2px vertical border
    mov     w0, w20
    mov     w1, w28
    mov     w2, #2
    mov     w3, w27
    mov     w4, w26
    bl      ui_fill_rect
    // Right 2px vertical border
    add     w0, w20, w22
    sub     w0, w0, #2
    mov     w1, w28
    mov     w2, #2
    mov     w3, w27
    mov     w4, w26
    bl      ui_fill_rect
    b       .Lrr_corners

.Lrr_mid_fill_only:
    mov     w0, w20
    mov     w1, w28
    mov     w2, w22
    mov     w3, w27
    mov     w4, w25
    bl      ui_fill_rect

.Lrr_corners:
    // 2) Top band [0 .. r-1] and Bottom band [h-r .. h-1] with exact AA corners!
    // Center straight span [x+r .. x+w-r] uses fast ui_fill_rect!
    sub     w9, w22, w24, lsl #1        // centerW = w - 2*r
    cmp     w9, #1
    blt     .Lrr_cap_rows
    mov     w27, w9                     // centerW
    add     w28, w20, w24               // centerX = x + r

    cbz     w26, .Lrr_cap_nofill_st
    // Top 2px horizontal border
    mov     w0, w28
    mov     w1, w21
    mov     w2, w27
    mov     w3, #2
    mov     w4, w26
    bl      ui_fill_rect
    // Top center interior [y+2 .. y+r]
    sub     w3, w24, #2
    cmp     w3, #1
    blt     .Lrr_bot_center
    mov     w0, w28
    add     w1, w21, #2
    mov     w2, w27
    mov     w4, w25
    bl      ui_fill_rect
.Lrr_bot_center:
    // Bottom center interior [y+h-r .. y+h-2]
    sub     w3, w24, #2
    cmp     w3, #1
    blt     .Lrr_bot_bdr
    mov     w0, w28
    add     w1, w21, w23
    sub     w1, w1, w24
    mov     w2, w27
    mov     w4, w25
    bl      ui_fill_rect
.Lrr_bot_bdr:
    // Bottom 2px horizontal border
    mov     w0, w28
    add     w1, w21, w23
    sub     w1, w1, #2
    mov     w2, w27
    mov     w3, #2
    mov     w4, w26
    bl      ui_fill_rect
    b       .Lrr_cap_rows

.Lrr_cap_nofill_st:
    mov     w0, w28
    mov     w1, w21
    mov     w2, w27
    mov     w3, w24
    mov     w4, w25
    bl      ui_fill_rect
    mov     w0, w28
    add     w1, w21, w23
    sub     w1, w1, w24
    mov     w2, w27
    mov     w3, w24
    mov     w4, w25
    bl      ui_fill_rect

.Lrr_cap_rows:
    // 3) 4 AA corners: for cy = 0..r-1, cx = 0..r-1
    // Integer early-out: skip d2 > (r+1)^2; burst-fill remaining [cx..r-1] when d2 < (r-3)^2!
    sub     sp, sp, #16
    add     w9, w24, #1
    mul     w9, w9, w9
    str     w9, [sp, #0]                // rOutSq = (r+1)^2
    subs    w9, w24, #3
    csel    w9, wzr, w9, lt
    mul     w9, w9, w9
    str     w9, [sp, #4]                // rInSq = max(0, r-3)^2

    mov     w27, #0                     // cy = 0..r-1
.Lrr_cy_loop:
    cmp     w27, w24
    bge     .Lrr_pop_done

    // Check if BOTH top (y+cy) and bottom (y+h-1-cy) are outside clipY
    add     w9, w21, w27                // topY
    add     w10, w21, w23
    sub     w10, w10, #1
    sub     w10, w10, w27               // botY
    ldr     w11, [x19, #20]
    ldr     w12, [x19, #24]
    cmp     w9, w12
    bge     .Lrr_cy_next
    cmp     w10, w11
    blt     .Lrr_cy_next

    sub     w13, w24, w27               // idy = r - cy
    mul     w13, w13, w13
    str     w13, [sp, #8]               // idy^2

    mov     w28, #0                     // cx = 0..r-1
.Lrr_cx_loop:
    cmp     w28, w24
    bge     .Lrr_cy_next

    // Integer squared-distance test (rejects >85% of fsqrt calls!)
    sub     w9, w24, w28                // idx = r - cx
    ldr     w10, [sp, #8]               // idy^2
    madd    w11, w9, w9, w10            // d2 ~= idx^2 + idy^2
    ldr     w12, [sp, #0]               // rOutSq
    cmp     w11, w12
    bgt     .Lrr_cx_next                // strictly outside!
    ldr     w12, [sp, #4]               // rInSq
    cmp     w11, w12
    bge     .Lrr_cx_sdf

    // Strictly inside all 4 corners for remaining span [cx .. r-1] -> 4 fast NEON spans!
    sub     w14, w24, w28               // spanW = r - cx
    cbz     w14, .Lrr_cy_next
    lsr     w9, w25, #24
    cbz     w9, .Lrr_cy_next            // transparent fill -> done with this row!
    str     w14, [sp, #12]
    // TL span: (x + cx, y + cy, spanW, 1)
    add     w0, w20, w28
    add     w1, w21, w27
    mov     w2, w14
    mov     w3, #1
    mov     w4, w25
    bl      ui_fill_rect
    // TR span: (x + w - r, y + cy, spanW, 1)
    add     w0, w20, w22
    sub     w0, w0, w24
    add     w1, w21, w27
    ldr     w2, [sp, #12]
    mov     w3, #1
    mov     w4, w25
    bl      ui_fill_rect
    // BL span: (x + cx, y + h - 1 - cy, spanW, 1)
    add     w0, w20, w28
    add     w1, w21, w23
    sub     w1, w1, #1
    sub     w1, w1, w27
    ldr     w2, [sp, #12]
    mov     w3, #1
    mov     w4, w25
    bl      ui_fill_rect
    // BR span: (x + w - r, y + h - 1 - cy, spanW, 1)
    add     w0, w20, w22
    sub     w0, w0, w24
    add     w1, w21, w23
    sub     w1, w1, #1
    sub     w1, w1, w27
    ldr     w2, [sp, #12]
    mov     w3, #1
    mov     w4, w25
    bl      ui_fill_rect
    b       .Lrr_cy_next

.Lrr_cx_sdf:
    // Compute exact AA SDF only on the 3-4px corner rim!
    scvtf   s0, w24                     // r
    fmov    s1, #0.5
    fsub    s2, s0, s1                  // r - 0.5
    scvtf   s3, w28                     // cx
    scvtf   s4, w27                     // cy
    fsub    s3, s2, s3                  // dx
    fsub    s4, s2, s4                  // dy
    fmul    s3, s3, s3
    fmadd   s3, s4, s4, s3
    fsqrt   s5, s3                      // dist

    // outerCov = clamp((r - dist) * 255, 0..255)
    fsub    s6, s0, s5
    ldr     s7, .Lf_255
    fmul    s6, s6, s7
    fcvtns  w14, s6
    cmp     w14, #0
    ble     .Lrr_cx_next                // outside corner!
    cmp     w14, #255
    mov     w9, #255
    csel    w14, w9, w14, gt            // outerCov in [1..255]

    // Determine fillCov (w15) and strokeCov (w16)
    cbz     w26, .Lrr_c_nofill_st
    fmov    s1, #2.0
    fsub    s6, s0, s1                  // r - 2.0
    fsub    s6, s6, s5                  // (r - 2.0) - dist
    fmul    s6, s6, s7
    fcvtns  w15, s6
    cmp     w15, #0
    csel    w15, wzr, w15, lt
    cmp     w15, #255
    mov     w9, #255
    csel    w15, w9, w15, gt            // innerCov
    sub     w16, w14, w15               // strokeCov = outer - inner
    cmp     w16, #0
    csel    w16, wzr, w16, lt
    b       .Lrr_c_plot
.Lrr_c_nofill_st:
    mov     w15, w14
    mov     w16, #0

.Lrr_c_plot:
    // Save w15 (fillCov) and w16 (strokeCov) across ui_put_px_cov calls (ui_put_px_cov preserves s6/s7!)
    fmov    s6, w15
    fmov    s7, w16

    // 4 symmetric corner coordinates:
    //   TL: (x + cx,       y + cy)
    //   TR: (x + w - 1 - cx, y + cy)
    //   BL: (x + cx,       y + h - 1 - cy)
    //   BR: (x + w - 1 - cx, y + h - 1 - cy)
    // Plot fill (if fillCov > 0) then stroke (if strokeCov > 0) on all 4 corners!
    // Wait: avoid double-plotting when h == 2*r and odd, or topY == botY (handled by check).
    cbz     w15, .Lrr_c_plot_st
    // TL fill
    add     w0, w20, w28
    add     w1, w21, w27
    mov     w2, w25
    fmov    w3, s6
    bl      ui_put_px_cov
    // TR fill
    add     w0, w20, w22
    sub     w0, w0, #1
    sub     w0, w0, w28
    add     w1, w21, w27
    mov     w2, w25
    fmov    w3, s6
    bl      ui_put_px_cov
    // BL fill
    add     w0, w20, w28
    add     w1, w21, w23
    sub     w1, w1, #1
    sub     w1, w1, w27
    mov     w2, w25
    fmov    w3, s6
    bl      ui_put_px_cov
    // BR fill
    add     w0, w20, w22
    sub     w0, w0, #1
    sub     w0, w0, w28
    add     w1, w21, w23
    sub     w1, w1, #1
    sub     w1, w1, w27
    mov     w2, w25
    fmov    w3, s6
    bl      ui_put_px_cov

.Lrr_c_plot_st:
    fmov    w16, s7
    cbz     w16, .Lrr_cx_next
    // TL stroke
    add     w0, w20, w28
    add     w1, w21, w27
    mov     w2, w26
    fmov    w3, s7
    bl      ui_put_px_cov
    // TR stroke
    add     w0, w20, w22
    sub     w0, w0, #1
    sub     w0, w0, w28
    add     w1, w21, w27
    mov     w2, w26
    fmov    w3, s7
    bl      ui_put_px_cov
    // BL stroke
    add     w0, w20, w28
    add     w1, w21, w23
    sub     w1, w1, #1
    sub     w1, w1, w27
    mov     w2, w26
    fmov    w3, s7
    bl      ui_put_px_cov
    // BR stroke
    add     w0, w20, w22
    sub     w0, w0, #1
    sub     w0, w0, w28
    add     w1, w21, w23
    sub     w1, w1, #1
    sub     w1, w1, w27
    mov     w2, w26
    fmov    w3, s7
    bl      ui_put_px_cov

.Lrr_cx_next:
    add     w28, w28, #1
    b       .Lrr_cx_loop

.Lrr_cy_next:
    add     w27, w27, #1
    b       .Lrr_cy_loop

.Lrr_pop_done:
    add     sp, sp, #16
.Lrr_done:
    ldp     x28, xzr, [sp, #80]
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret
.size ui_rrect, .-ui_rrect

// ============================================================================
// ui_circle(x19=ctx, w0=cx, w1=cy, w2=r, w3=color)
// True 8-bit Anti-Aliased SDF Circle: pre-clipped direct row pointer, zero bl,
// zero umull per pixel, integer early-out (skips ~90% fsqrt!).
// ============================================================================
.global ui_circle
.type ui_circle, %function
ui_circle:
    adrp    x9, g_gpu_active
    ldr     w9, [x9, :lo12:g_gpu_active]
    cbnz    w9, gpu_circle
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    stp     x28, xzr, [sp, #80]

    cmp     w2, #1
    blt     .Lcir_done
    lsr     w24, w3, #24                // colA
    cbz     w24, .Lcir_done
    mov     w23, w3                     // color

    add     w9, w2, #1                  // bound = r + 1
    // Pre-clip Y: [yMin, yMax]
    sub     w10, w1, w9                 // cy - bound
    ldr     w11, [x19, #20]             // clipTop
    cmp     w10, w11
    csel    w10, w11, w10, lt           // yMin
    add     w12, w1, w9                 // cy + bound
    ldr     w11, [x19, #24]             // clipBot
    sub     w11, w11, #1
    cmp     w12, w11
    csel    w12, w11, w12, gt           // yMax
    cmp     w10, w12
    bgt     .Lcir_done

    // Pre-clip X: [xMin, xMax]
    sub     w13, w0, w9                 // cx - bound
    cmp     w13, #0
    csel    w13, wzr, w13, lt           // xMin
    add     w14, w0, w9                 // cx + bound
    ldr     w11, [x19, #8]              // fbW
    sub     w11, w11, #1
    cmp     w14, w11
    csel    w14, w11, w14, gt           // xMax
    cmp     w13, w14
    bgt     .Lcir_done

    // Precompute row ptr + stride bytes
    ldr     w5, [x19, #16]              // stride (px)
    ldr     x6, [x19, #0]               // fbBits
    umull   x7, w10, w5
    add     x7, x7, w13, uxtw
    add     x6, x6, x7, lsl #2          // x6 = dstRowPtr
    lsl     x5, x5, #2                  // x5 = dstStrideBytes

    // Loop bounds in relative coords
    sub     w25, w10, w1                // dy = yMin - cy
    sub     w26, w12, w1                // dyEnd = yMax - cy
    sub     w7, w13, w0                 // dxStart = xMin - cx
    sub     w8, w14, w0                 // dxEnd = xMax - cx
    sub     w8, w8, w7
    add     w8, w8, #1                  // visW = xMax - xMin + 1

    // Squared distance thresholds
    mul     w27, w9, w9                 // rOutSq = (r+1)^2
    subs    w28, w2, #1
    csel    w28, wzr, w28, lt
    mul     w28, w28, w28               // rInSq = max(0, r-1)^2

    // Pre-extract RGB channels once
    and     w20, w23, #0xFF             // srcR
    ubfx    w21, w23, #8, #8            // srcG
    ubfx    w22, w23, #16, #8           // srcB

    // Precompute FP constants outside loop
    scvtf   s4, w2
    fmov    s5, #0.5
    fadd    s4, s4, s5                  // s4 = r + 0.5
    ldr     s5, .Lf_255                 // s5 = 255.0

    // Precompute opaque/translucent interior mask
.Lcir_y:
    cmp     w25, w26
    bgt     .Lcir_done
    mul     w0, w25, w25                // dy^2
    mov     x1, x6                      // dstPx = dstRowPtr
    mov     w2, w7                      // dx = dxStart
    mov     w3, w8                      // rem = visW
.Lcir_x:
    madd    w9, w2, w2, w0              // d2 = dx^2 + dy^2
    cmp     w9, w27
    bgt     .Lcir_xn                    // strictly outside!
    cmp     w9, w28
    blt     .Lcir_full                  // strictly inside: skip fsqrt!

    ucvtf   s0, w9
    fsqrt   s0, s0                      // dist
    fsub    s1, s4, s0                  // (r + 0.5) - dist
    fmul    s1, s1, s5
    fcvtns  w10, s1
    cmp     w10, #0
    ble     .Lcir_xn
    cmp     w10, #255
    mov     w11, #255
    csel    w10, w11, w10, gt           // cov 1..255
    cmp     w24, #255
    beq     .Lcir_cov_ok
    mul     w10, w10, w24
    add     w10, w10, #128
    add     w10, w10, w10, lsr #8
    lsr     w10, w10, #8                // exact (colA * cov + 127) / 255
    cbz     w10, .Lcir_xn
.Lcir_cov_ok:
    cmp     w10, #255
    beq     .Lcir_st_op
    b       .Lcir_blend

.Lcir_full:
    cmp     w24, #255
    beq     .Lcir_st_op
    mov     w10, w24
.Lcir_blend:
    ldr     w11, [x1]
    mov     w12, #255
    sub     w12, w12, w10               // invA
    and     w13, w11, #0xFF
    mul     w13, w13, w12
    madd    w13, w20, w10, w13
    add     w13, w13, #128
    lsr     w13, w13, #8
    ubfx    w14, w11, #8, #8
    mul     w14, w14, w12
    madd    w14, w21, w10, w14
    add     w14, w14, #128
    lsr     w14, w14, #8
    ubfx    w15, w11, #16, #8
    mul     w15, w15, w12
    madd    w15, w22, w10, w15
    add     w15, w15, #128
    lsr     w15, w15, #8
    orr     w13, w13, w14, lsl #8
    orr     w13, w13, w15, lsl #16
    orr     w13, w13, #0xFF000000
    str     w13, [x1]
    b       .Lcir_xn
.Lcir_st_op:
    str     w23, [x1]
.Lcir_xn:
    add     x1, x1, #4
    add     w2, w2, #1
    subs    w3, w3, #1
    bne     .Lcir_x
    add     x6, x6, x5
    add     w25, w25, #1
    b       .Lcir_y

.Lcir_done:
    ldp     x28, xzr, [sp, #80]
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret
.size ui_circle, .-ui_circle

// ============================================================================
// ui_glow_ball(x19=ctx, w0=cx, w1=cy, w2=r, w3=color)
// ui_glow_ball_alpha(x19=ctx, w0=cx, w1=cy, w2=r, w3=color, w4=alpha_0_255)
// Glowing energy orb — ZERO fsqrt, ZERO fdiv, ZERO udiv, ZERO bl in halo loop!
// Uses smooth quartic radial falloff (1 - d^2/R^2)^4 * 115 + direct row ptr.
// ============================================================================
.global ui_glow_ball
.type ui_glow_ball, %function
ui_glow_ball:
    mov     w4, #255
.global ui_glow_ball_alpha
.type ui_glow_ball_alpha, %function
ui_glow_ball_alpha:
    adrp    x9, g_gpu_active
    ldr     w9, [x9, :lo12:g_gpu_active]
    cbnz    w9, gpu_glow_ball_alpha
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    stp     x28, xzr, [sp, #80]

    cmp     w4, #4
    blt     .Lgb_done
    mov     w20, w0                     // cx
    mov     w21, w1                     // cy
    mov     w22, w2                     // r
    and     w23, w3, #0x00FFFFFF
    orr     w23, w23, w4, lsl #24       // color with alpha = w4
    mov     w27, w4                     // alpha 0..255

    lsl     w24, w22, #1
    add     w24, w24, #4                // haloR = 2*r + 4
    mul     w28, w24, w24               // haloR^2

    // Pre-clip Y: [yMin, yMax]
    sub     w10, w21, w24
    ldr     w11, [x19, #20]             // clipTop
    cmp     w10, w11
    csel    w10, w11, w10, lt
    add     w12, w21, w24
    ldr     w11, [x19, #24]             // clipBot
    sub     w11, w11, #1
    cmp     w12, w11
    csel    w12, w11, w12, gt
    cmp     w10, w12
    bgt     .Lgb_core

    // Pre-clip X: [xMin, xMax]
    sub     w13, w20, w24
    cmp     w13, #0
    csel    w13, wzr, w13, lt
    add     w14, w20, w24
    ldr     w11, [x19, #8]              // fbW
    sub     w11, w11, #1
    cmp     w14, w11
    csel    w14, w11, w14, gt
    cmp     w13, w14
    bgt     .Lgb_core

    // Direct row ptr + stride bytes
    ldr     w5, [x19, #16]              // stride (px)
    ldr     x6, [x19, #0]               // fbBits
    umull   x7, w10, w5
    add     x7, x7, w13, uxtw
    add     x6, x6, x7, lsl #2          // x6 = dstRowPtr
    lsl     x5, x5, #2                  // x5 = dstStrideBytes

    // Relative loop bounds
    sub     w25, w10, w21               // dy = yMin - cy
    sub     w26, w12, w21               // dyEnd = yMax - cy
    sub     w7, w13, w20                // dxStart = xMin - cx
    sub     w8, w14, w20                // visW = xMax - xMin + 1
    sub     w8, w8, w7
    add     w8, w8, #1

    // Precompute invHaloR2 = 1.0 / haloR^2 & f115 once (ZERO fsqrt, ZERO fdiv in loop!)
    fmov    s4, #1.0
    ucvtf   s1, w28
    fdiv    s4, s4, s1                  // s4 = 1.0 / haloR^2
    ldr     s5, .Lf_115                 // s5 = 115.0
    fmov    s6, #1.0                    // s6 = 1.0

    // Pre-extract RGB channels (save cx/cy/r in s16..s18? No, keep w20..w22 in s16..s18!)
    fmov    s16, w20
    fmov    s17, w21
    fmov    s18, w22
    and     w20, w23, #0xFF             // srcR
    ubfx    w21, w23, #8, #8            // srcG
    ubfx    w22, w23, #16, #8           // srcB

.Lgb_y:
    cmp     w25, w26
    bgt     .Lgb_restore_core
    mul     w0, w25, w25                // dy^2
    mov     x1, x6                      // dstPx = dstRowPtr
    mov     w2, w7                      // dx = dxStart
    mov     w3, w8                      // rem = visW
.Lgb_x:
    madd    w9, w2, w2, w0              // d2 = dx^2 + dy^2
    cmp     w9, w28
    bge     .Lgb_xn                     // integer early reject!
    ucvtf   s0, w9
    fnmsub  s2, s0, s4, s6              // u = 1.0 - d2 * invHaloR2
    fmul    s2, s2, s2                  // u^2
    fmul    s2, s2, s2                  // u^4
    fmul    s2, s2, s5                  // cov = u^4 * 115.0
    fcvtns  w10, s2
    cbz     w10, .Lgb_xn
    // effA = (alpha * cov + 127) / 255
    mul     w10, w10, w27
    add     w10, w10, #128
    add     w10, w10, w10, lsr #8
    lsr     w10, w10, #8
    cbz     w10, .Lgb_xn
    ldr     w11, [x1]
    mov     w12, #255
    sub     w12, w12, w10
    and     w13, w11, #0xFF
    mul     w13, w13, w12
    madd    w13, w20, w10, w13
    add     w13, w13, #128
    lsr     w13, w13, #8
    ubfx    w14, w11, #8, #8
    mul     w14, w14, w12
    madd    w14, w21, w10, w14
    add     w14, w14, #128
    lsr     w14, w14, #8
    ubfx    w15, w11, #16, #8
    mul     w15, w15, w12
    madd    w15, w22, w10, w15
    add     w15, w15, #128
    lsr     w15, w15, #8
    orr     w13, w13, w14, lsl #8
    orr     w13, w13, w15, lsl #16
    orr     w13, w13, #0xFF000000
    str     w13, [x1]
.Lgb_xn:
    add     x1, x1, #4
    add     w2, w2, #1
    subs    w3, w3, #1
    bne     .Lgb_x
    add     x6, x6, x5
    add     w25, w25, #1
    b       .Lgb_y

.Lgb_restore_core:
    fmov    w20, s16
    fmov    w21, s17
    fmov    w22, s18

.Lgb_core:
    mov     w0, w20
    mov     w1, w21
    mov     w2, w22
    mov     w3, w23
    bl      ui_circle

    // Bright white-tinted inner highlight modulated by w27
    mov     w9, #204
    mul     w9, w9, w27
    lsr     w9, w9, #8
    cbz     w9, .Lgb_done
    mov     w0, w20
    mov     w1, w21
    lsr     w2, w22, #1
    cmp     w2, #2
    mov     w10, #2
    csel    w2, w10, w2, lt
    ldr     w3, =0x00FFFFFF
    orr     w3, w3, w9, lsl #24
    bl      ui_circle

.Lgb_done:
    ldp     x28, xzr, [sp, #80]
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret
.size ui_glow_ball_alpha, .-ui_glow_ball_alpha
.size ui_glow_ball, .-ui_glow_ball

// ============================================================================
// ui_line(x19=ctx, w0=x0, w1=y0, w2=x1, w3=y1, w4=color, w5=width)
// True 8-bit Anti-Aliased Capsule Line! Fast path for H/V, O(len) AA for diagonal.
// ============================================================================
.global ui_line
.type ui_line, %function
ui_line:
    adrp    x9, g_gpu_active
    ldr     w9, [x9, :lo12:g_gpu_active]
    cbnz    w9, gpu_line
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    stp     x28, xzr, [sp, #80]

    mov     w20, w0                     // x0
    mov     w21, w1                     // y0
    mov     w22, w2                     // x1
    mov     w23, w3                     // y1
    mov     w24, w4                     // color
    cmp     w5, #1
    mov     w9, #1
    csel    w25, w9, w5, lt             // width >= 1

    // Fast path: horizontal
    cmp     w21, w23
    bne     .Lln_chk_v
    cmp     w20, w22
    csel    w0, w20, w22, lt
    csel    w2, w22, w20, lt
    sub     w2, w2, w0
    add     w2, w2, #1
    sub     w1, w21, w25, lsr #1
    mov     w3, w25
    mov     w4, w24
    bl      ui_fill_rect
    b       .Lln_done

.Lln_chk_v:
    cmp     w20, w22
    bne     .Lln_diag
    cmp     w21, w23
    csel    w1, w21, w23, lt
    csel    w3, w23, w21, lt
    sub     w3, w3, w1
    add     w3, w3, #1
    sub     w0, w20, w25, lsr #1
    mov     w2, w25
    mov     w4, w24
    bl      ui_fill_rect
    b       .Lln_done

.Lln_diag:
    // Compute dx = x1-x0, dy = y1-y0, len = sqrt(dx^2 + dy^2)
    // Step along major axis with perpendicular AA slice (width/2 + 1.2px)!
    sub     w9, w22, w20                // dx
    sub     w10, w23, w21               // dy
    cmp     w9, #0
    cneg    w11, w9, lt                 // |dx|
    cmp     w10, #0
    cneg    w12, w10, lt                // |dy|

    // halfW = width * 0.5, pad = ceil(halfW) + 1
    add     w26, w25, #3
    lsr     w26, w26, #1                // halfSpan (int)

    cmp     w11, w12
    blt     .Lln_steep

    // X-major: ensure x0 <= x1
    cmp     w20, w22
    ble     .Lln_xm_ok
    mov     w9, w20
    mov     w20, w22
    mov     w22, w9
    mov     w9, w21
    mov     w21, w23
    mov     w23, w9
.Lln_xm_ok:
    sub     w9, w22, w20                // dx > 0
    sub     w10, w23, w21               // dy
    scvtf   s0, w9
    scvtf   s1, w10
    fmul    s2, s0, s0
    fmadd   s2, s1, s1, s2
    fsqrt   s2, s2                      // len
    // slope = dy / dx, perpScale = dx / len (= cos(theta))
    fdiv    s4, s1, s0                  // s4 = slope (saved on stack? No, ui_put_px_cov preserves s4..s7!)
    fdiv    s5, s0, s2                  // s5 = cosTheta (dy_err * cosTheta = perp dist!)
    scvtf   s6, w25
    fmov    s7, #0.5
    fmul    s6, s6, s7                  // s6 = halfW

    mov     w27, w20                    // px = x0..x1
.Lln_xm_loop:
    cmp     w27, w22
    bgt     .Lln_done
    sub     w9, w27, w20
    scvtf   s0, w9
    scvtf   s1, w21
    fmadd   s3, s0, s4, s1              // exactY = y0 + (px - x0) * slope
    fcvtns  w14, s3                     // centerY
    sub     w28, w14, w26               // py = centerY - halfSpan
    add     w15, w14, w26               // pyEnd
    fmov    s7, w15                     // keep pyEnd in s7
.Lln_xm_y:
    fmov    w15, s7
    cmp     w28, w15
    bgt     .Lln_xm_next
    scvtf   s0, w28
    fsub    s0, s0, s3
    fabs    s0, s0
    fmul    s0, s0, s5                  // perpDist = |py - exactY| * cosTheta
    // cov = clamp((halfW + 0.5 - perpDist) * 255, 0..255)
    fmov    s1, #0.5
    fadd    s1, s6, s1
    fsub    s1, s1, s0
    ldr     s2, .Lf_255
    fmul    s1, s1, s2
    fcvtns  w3, s1
    cmp     w3, #0
    ble     .Lln_xm_yn
    cmp     w3, #255
    mov     w9, #255
    csel    w3, w9, w3, gt
    mov     w0, w27
    mov     w1, w28
    mov     w2, w24
    bl      ui_put_px_cov
.Lln_xm_yn:
    add     w28, w28, #1
    b       .Lln_xm_y
.Lln_xm_next:
    add     w27, w27, #1
    b       .Lln_xm_loop

.Lln_steep:
    // Y-major: ensure y0 <= y1
    cmp     w21, w23
    ble     .Lln_ym_ok
    mov     w9, w20
    mov     w20, w22
    mov     w22, w9
    mov     w9, w21
    mov     w21, w23
    mov     w23, w9
.Lln_ym_ok:
    sub     w9, w22, w20                // dx
    sub     w10, w23, w21               // dy > 0
    scvtf   s0, w9
    scvtf   s1, w10
    fmul    s2, s0, s0
    fmadd   s2, s1, s1, s2
    fsqrt   s2, s2                      // len
    fdiv    s4, s0, s1                  // s4 = dx / dy
    fdiv    s5, s1, s2                  // s5 = sinTheta = dy / len
    scvtf   s6, w25
    fmov    s7, #0.5
    fmul    s6, s6, s7                  // s6 = halfW

    mov     w27, w21                    // py = y0..y1
.Lln_ym_loop:
    cmp     w27, w23
    bgt     .Lln_done
    sub     w9, w27, w21
    scvtf   s0, w9
    scvtf   s1, w20
    fmadd   s3, s0, s4, s1              // exactX = x0 + (py - y0) * (dx/dy)
    fcvtns  w14, s3
    sub     w28, w14, w26
    add     w15, w14, w26
    fmov    s7, w15
.Lln_ym_x:
    fmov    w15, s7
    cmp     w28, w15
    bgt     .Lln_ym_next
    scvtf   s0, w28
    fsub    s0, s0, s3
    fabs    s0, s0
    fmul    s0, s0, s5                  // perpDist
    fmov    s1, #0.5
    fadd    s1, s6, s1
    fsub    s1, s1, s0
    ldr     s2, .Lf_255
    fmul    s1, s1, s2
    fcvtns  w3, s1
    cmp     w3, #0
    ble     .Lln_ym_xn
    cmp     w3, #255
    mov     w9, #255
    csel    w3, w9, w3, gt
    mov     w0, w28
    mov     w1, w27
    mov     w2, w24
    bl      ui_put_px_cov
.Lln_ym_xn:
    add     w28, w28, #1
    b       .Lln_ym_x
.Lln_ym_next:
    add     w27, w27, #1
    b       .Lln_ym_loop

.Lln_done:
    ldp     x28, xzr, [sp, #80]
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret
.size ui_line, .-ui_line

// ============================================================================
// ui_dashed_line(x19=ctx, w0=x0, w1=y0, w2=x1, w3=y1, w4=color, w5=width, w6=dashLen)
// Dashed H/V line for detailed electrical schematic routing.
// ============================================================================
.global ui_dashed_line
.type ui_dashed_line, %function
ui_dashed_line:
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
    mov     w26, w6
    cmp     w26, #4
    mov     w9, #10
    csel    w26, w9, w26, lt

    cmp     w21, w23
    bne     .Ldl_vert
    // Horizontal dashed
    cmp     w20, w22
    ble     .Ldl_h_go
    mov     w9, w20
    mov     w20, w22
    mov     w22, w9
.Ldl_h_go:
    mov     w27, w20
.Ldl_h_lp:
    cmp     w27, w22
    bge     .Ldl_done
    add     w2, w27, w26
    cmp     w2, w22
    csel    w2, w22, w2, gt
    sub     w2, w2, w27
    mov     w0, w27
    sub     w1, w21, w25, lsr #1
    mov     w3, w25
    mov     w4, w24
    bl      ui_fill_rect
    add     w27, w27, w26, lsl #1
    b       .Ldl_h_lp

.Ldl_vert:
    cmp     w21, w23
    ble     .Ldl_v_go
    mov     w9, w21
    mov     w21, w23
    mov     w23, w9
.Ldl_v_go:
    mov     w27, w21
.Ldl_v_lp:
    cmp     w27, w23
    bge     .Ldl_done
    add     w3, w27, w26
    cmp     w3, w23
    csel    w3, w23, w3, gt
    sub     w3, w3, w27
    sub     w0, w20, w25, lsr #1
    mov     w1, w27
    mov     w2, w25
    mov     w4, w24
    bl      ui_fill_rect
    add     w27, w27, w26, lsl #1
    b       .Ldl_v_lp

.Ldl_done:
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size ui_dashed_line, .-ui_dashed_line

// ============================================================================
// ui_area_col(x19=ctx, w0=x, w1=yTop, w2=yBot, w3=abgr_rgb, w4=topAlpha)
// Vertical translucent gradient strip from yTop (topAlpha) down to yBot (0).
// ============================================================================
.global ui_area_col
.type ui_area_col, %function
ui_area_col:
    adrp    x9, g_gpu_active
    ldr     w9, [x9, :lo12:g_gpu_active]
    cbnz    w9, gpu_area_col
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]

    cmp     w1, w2
    bge     .Lac_done
    mov     w20, w0                     // x
    mov     w21, w1                     // yTop
    mov     w22, w2                     // yBot
    and     w23, w3, #0x00FFFFFF        // rgb
    orr     w23, w23, #0xFF000000
    mov     w24, w4                     // topAlpha
    sub     w25, w22, w21               // span > 0

    mov     w9, w21                     // py
    ldr     w10, [x19, #20]
    cmp     w9, w10
    csel    w9, w10, w9, lt
    ldr     w10, [x19, #24]
    cmp     w22, w10
    csel    w22, w10, w22, gt
    cmp     w9, w22
    bge     .Lac_done

    fmov    s7, w9                      // py cursor
.Lac_loop:
    fmov    w1, s7
    cmp     w1, w22
    bge     .Lac_done
    sub     w9, w22, w1                 // rem
    mul     w9, w9, w24
    udiv    w3, w9, w25                 // alpha
    cbz     w3, .Lac_next
    mov     w0, w20
    mov     w2, w23
    bl      ui_put_px_cov
.Lac_next:
    fmov    w1, s7
    add     w1, w1, #1
    fmov    s7, w1
    b       .Lac_loop

.Lac_done:
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret
.size ui_area_col, .-ui_area_col

// ============================================================================
// ui_sin1024(w0=deg) -> w0 = sin(deg) * 1024 (-1024..1024)
// ============================================================================
.global ui_sin1024
.type ui_sin1024, %function
ui_sin1024:
    mov     w1, #360
    sdiv    w2, w0, w1
    msub    w0, w2, w1, w0
    cmp     w0, #0
    bge     .Lsin_pos
    add     w0, w0, #360
.Lsin_pos:
    mov     w3, #0
    cmp     w0, #180
    blt     .Lsin_q01
    sub     w0, w0, #180
    mov     w3, #1
.Lsin_q01:
    cmp     w0, #90
    ble     .Lsin_lk
    mov     w1, #180
    sub     w0, w1, w0
.Lsin_lk:
    adrp    x1, .Lsin_tbl
    add     x1, x1, :lo12:.Lsin_tbl
    ldrh    w0, [x1, x0, lsl #1]
    cbz     w3, .Lsin_ret
    neg     w0, w0
.Lsin_ret:
    ret
.size ui_sin1024, .-ui_sin1024

// ============================================================================
// Internal fast atan2_deg(s0=dy, s1=dx) -> s0 = angle in [0.0 .. 360.0) degrees
// Accurate to <0.15 deg using rational approximation: atan(z) ~= z*(45 + (1-z)*(15.67 + 4.0*z))
// ============================================================================
.type .Latan2_deg, %function
.Latan2_deg:
    fabs    s2, s0                      // |dy|
    fabs    s3, s1                      // |dx|
    fadd    s4, s2, s3
    fcmp    s4, #0.0
    bne     .Lat2_nz
    fmov    s0, wzr
    ret
.Lat2_nz:
    // z = min(|dy|,|dx|) / max(|dy|,|dx|) in [0..1]
    fcmp    s2, s3
    ble     .Lat2_xdom
    fdiv    s4, s3, s2                  // z = |dx| / |dy|
    mov     w9, #1                      // swapped
    b       .Lat2_poly
.Lat2_xdom:
    fdiv    s4, s2, s3                  // z = |dy| / |dx|
    mov     w9, #0
.Lat2_poly:
    // deg = z * (45.0 + (1.0 - z) * (15.67 + 4.0 * z))
    fmov    s5, #1.0
    fsub    s5, s5, s4                  // 1 - z
    fmov    s6, #4.0
    ldr     s7, .Lf_1567
    fmadd   s6, s6, s4, s7              // 15.67 + 4z
    ldr     s7, .Lf_45
    fmadd   s5, s5, s6, s7              // 45 + (1-z)*(...)
    fmul    s4, s4, s5                  // angle in [0..45]
    cbz     w9, .Lat2_quad
    ldr     s5, .Lf_90
    fsub    s4, s5, s4                  // 90 - angle
.Lat2_quad:
    // Map to 0..360 using signs of dx (s1) and dy (s0)
    fcmp    s1, #0.0
    bge     .Lat2_q14
    ldr     s5, .Lf_180
    fcmp    s0, #0.0
    blt     .Lat2_q3
    fsub    s0, s5, s4                  // Q2: 180 - a
    ret
.Lat2_q3:
    fadd    s0, s5, s4                  // Q3: 180 + a
    ret
.Lat2_q14:
    fcmp    s0, #0.0
    bge     .Lat2_q1
    ldr     s5, .Lf_360
    fsub    s0, s5, s4                  // Q4: 360 - a
    ret
.Lat2_q1:
    fmov    s0, s4                      // Q1: a
    ret

// ============================================================================
// ui_ring_arc(x19=ctx, w0=cx, w1=cy, w2=rMid, w3=halfThick, w4=startDeg, w5=sweepDeg, w6=color)
// True 8-bit Anti-Aliased SDF Annular Arc! Razor-sharp PMIC Ring & Subsystem Donut!
// ============================================================================
.global ui_ring_arc
.type ui_ring_arc, %function
ui_ring_arc:
    adrp    x9, g_gpu_active
    ldr     w9, [x9, :lo12:g_gpu_active]
    cbnz    w9, gpu_ring_arc
    stp     x29, x30, [sp, #-144]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    stp     x28, xzr, [sp, #80]
    stp     d8, d9, [sp, #96]
    stp     d10, d11, [sp, #112]
    stp     d12, d13, [sp, #128]

    cmp     w5, #1
    blt     .Larc_done
    lsr     w28, w6, #24                // colA
    cbz     w28, .Larc_done
    mov     w26, w6                     // color
    mov     w25, w5                     // sweepDeg (1..360)

    mov     w9, #360
    sdiv    w10, w4, w9
    msub    w24, w10, w9, w4
    cmp     w24, #0
    bge     .Larc_snorm
    add     w24, w24, #360
.Larc_snorm:

    add     w9, w2, w3
    add     w9, w9, #2                  // bound = rMid + halfThick + 2

    // Pre-clip Y: [yMin, yMax]
    sub     w10, w1, w9
    ldr     w11, [x19, #20]             // clipTop
    cmp     w10, w11
    csel    w10, w11, w10, lt
    add     w12, w1, w9
    ldr     w11, [x19, #24]             // clipBot
    sub     w11, w11, #1
    cmp     w12, w11
    csel    w12, w11, w12, gt
    cmp     w10, w12
    bgt     .Larc_done

    // Pre-clip X: [xMin, xMax]
    sub     w13, w0, w9
    cmp     w13, #0
    csel    w13, wzr, w13, lt
    add     w14, w0, w9
    ldr     w11, [x19, #8]              // fbW
    sub     w11, w11, #1
    cmp     w14, w11
    csel    w14, w11, w14, gt
    cmp     w13, w14
    bgt     .Larc_done

    // Precompute direct framebuffer row ptr + stride bytes
    ldr     w5, [x19, #16]              // stride (px)
    ldr     x6, [x19, #0]               // fbBits
    umull   x7, w10, w5
    add     x7, x7, w13, uxtw
    add     x6, x6, x7, lsl #2          // x6 = dstRowPtr
    lsl     x5, x5, #2                  // x5 = dstStrideBytes

    // Relative loop bounds
    sub     w27, w10, w1                // dy = yMin - cy
    sub     w10, w12, w1                // dyEnd = yMax - cy
    sub     w11, w13, w0                // dxStart = xMin - cx
    sub     w12, w14, w0
    sub     w12, w12, w11
    add     w12, w12, #1                // visW = xMax - xMin + 1

    // Store integer squared-distance bounds on stack (skip >75% outside + >85% fsqrt inside!)
    sub     sp, sp, #48
    str     w10, [sp, #0]               // dyEnd
    str     w11, [sp, #4]               // dxStart
    str     w12, [sp, #8]               // visW
    mul     w10, w9, w9
    str     w10, [sp, #12]              // rOutSq = bound^2
    sub     w10, w2, w3
    subs    w10, w10, #2
    csel    w10, wzr, w10, lt
    mul     w10, w10, w10
    str     w10, [sp, #16]              // rInSq = max(0, rMid - halfThick - 2)^2
    // Interior solid band (skips fsqrt!): [rMid - halfThick + 1, rMid + halfThick - 1]
    sub     w10, w2, w3
    add     w10, w10, #1
    cmp     w10, #0
    csel    w10, wzr, w10, lt
    mul     w10, w10, w10
    str     w10, [sp, #20]              // rFullInSq
    add     w10, w2, w3
    subs    w10, w10, #1
    csel    w10, wzr, w10, lt
    mul     w10, w10, w10
    str     w10, [sp, #24]              // rFullOutSq
    str     w25, [sp, #28]              // sweepDeg

    // Hoist FP constants into callee-saved s8..s13 (preserved across .Latan2_deg!)
    scvtf   s8, w2                      // rMid
    scvtf   s9, w3
    fmov    s0, #0.5
    fadd    s9, s9, s0                  // halfThick + 0.5
    ldr     s10, .Lf_255                // 255.0
    scvtf   s11, w24                    // startDeg
    scvtf   s12, w25                    // sweepDeg
    fmov    s0, #1.0
    fadd    s13, s12, s0                // sweepDeg + 1.0

    // Pre-extract RGB channels into w20..w22
    and     w20, w26, #0xFF             // srcR
    ubfx    w21, w26, #8, #8            // srcG
    ubfx    w22, w26, #16, #8           // srcB
    mov     w23, w28                    // colA

.Larc_y:
    ldr     w10, [sp, #0]               // dyEnd
    cmp     w27, w10
    bgt     .Larc_pop_done
    mul     w10, w27, w27
    str     w10, [sp, #32]              // dy^2
    mov     x24, x6                     // dstPx = dstRowPtr
    ldr     w28, [sp, #4]               // dx = dxStart
    ldr     w25, [sp, #8]               // rem = visW

.Larc_x:
    ldr     w10, [sp, #32]              // dy^2
    madd    w10, w28, w28, w10          // r2 = dx^2 + dy^2
    ldr     w11, [sp, #12]              // rOutSq
    cmp     w10, w11
    bgt     .Larc_xn
    ldr     w11, [sp, #16]              // rInSq
    cmp     w10, w11
    blt     .Larc_xn

    // Interior solid check -> skip fsqrt!
    ldr     w11, [sp, #20]              // rFullInSq
    cmp     w10, w11
    blt     .Larc_sdf
    ldr     w11, [sp, #24]              // rFullOutSq
    cmp     w10, w11
    bgt     .Larc_sdf
    mov     w14, #255
    b       .Larc_ang_chk

.Larc_sdf:
    ucvtf   s0, w10
    fsqrt   s0, s0
    fsub    s2, s0, s8
    fabs    s2, s2
    fsub    s3, s9, s2
    fcmp    s3, #0.0
    ble     .Larc_xn
    fmul    s3, s3, s10
    fcvtns  w14, s3
    cmp     w14, #255
    mov     w10, #255
    csel    w14, w10, w14, gt

.Larc_ang_chk:
    ldr     w10, [sp, #28]              // sweepDeg
    cmp     w10, #360
    bge     .Larc_plot

    scvtf   s0, w27                     // dy
    scvtf   s1, w28                     // dx
    str     w14, [sp, #36]
    str     x5, [sp, #40]               // .Latan2_deg uses x9..x11, safe to keep x5
    bl      .Latan2_deg                 // s0 = angle in [0..360)
    ldr     w14, [sp, #36]
    ldr     x5, [sp, #40]
    fsub    s0, s0, s11                 // rel = angle - startDeg
    fcmp    s0, #0.0
    bge     .Larc_rel_ok
    ldr     s2, .Lf_360
    fadd    s0, s0, s2
.Larc_rel_ok:
    fcmp    s0, s13                     // rel >= sweepDeg + 1.0?
    bge     .Larc_xn
    fcmp    s0, s12                     // rel <= sweepDeg?
    ble     .Larc_plot
    fsub    s4, s13, s0                 // feather 0..1
    scvtf   s5, w14
    fmul    s5, s5, s4
    fcvtns  w14, s5
    cbz     w14, .Larc_xn

.Larc_plot:
    cmp     w23, #255
    beq     .Larc_cov_ok
    mul     w14, w14, w23
    add     w14, w14, #128
    add     w14, w14, w14, lsr #8
    lsr     w14, w14, #8
    cbz     w14, .Larc_xn
.Larc_cov_ok:
    cmp     w14, #255
    beq     .Larc_st_op
    ldr     w11, [x24]
    mov     w12, #255
    sub     w12, w12, w14
    and     w13, w11, #0xFF
    mul     w13, w13, w12
    madd    w13, w20, w14, w13
    add     w13, w13, #128
    lsr     w13, w13, #8
    ubfx    w15, w11, #8, #8
    mul     w15, w15, w12
    madd    w15, w21, w14, w15
    add     w15, w15, #128
    lsr     w15, w15, #8
    ubfx    w16, w11, #16, #8
    mul     w16, w16, w12
    madd    w16, w22, w14, w16
    add     w16, w16, #128
    lsr     w16, w16, #8
    orr     w13, w13, w15, lsl #8
    orr     w13, w13, w16, lsl #16
    orr     w13, w13, #0xFF000000
    str     w13, [x24]
    b       .Larc_xn
.Larc_st_op:
    str     w26, [x24]

.Larc_xn:
    add     x24, x24, #4
    add     w28, w28, #1
    subs    w25, w25, #1
    bne     .Larc_x
    add     x6, x6, x5
    add     w27, w27, #1
    b       .Larc_y

.Larc_pop_done:
    add     sp, sp, #48
.Larc_done:
    ldp     d12, d13, [sp, #128]
    ldp     d10, d11, [sp, #112]
    ldp     d8, d9, [sp, #96]
    ldp     x28, xzr, [sp, #80]
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #144
    ret
.size ui_ring_arc, .-ui_ring_arc

// ============================================================================
// Crisp Anti-Aliased Vector Icons: Gear, Refresh, Warning, Bolt, Chart
// ============================================================================

// ui_icon_gear(x19=ctx, w0=cx, w1=cy, w2=r, w3=col)
.global ui_icon_gear
.type ui_icon_gear, %function
ui_icon_gear:
    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]

    mov     w20, w0                     // cx
    mov     w21, w1                     // cy
    mov     w22, w2                     // r (e.g. 16)
    mov     w23, w3                     // col

    // Outer gear ring (r*0.62, thick 3)
    mov     w9, #62
    mul     w2, w22, w9
    mov     w10, #100
    udiv    w2, w2, w10
    mov     w3, #2
    mov     w4, #0
    mov     w5, #360
    mov     w6, w23
    bl      ui_ring_arc

    // 8 crisp gear teeth at 0, 45, 90, ... 315 deg
    mov     w24, #0
.Lgr_lp:
    cmp     w24, #360
    bge     .Lgr_done
    add     w0, w24, #90
    bl      ui_sin1024
    mov     w25, w0                     // cos*1024
    mov     w0, w24
    bl      ui_sin1024
    // inner = r*0.72, outer = r*1.02
    mov     w9, #72
    mul     w9, w22, w9
    mov     w10, #100
    udiv    w9, w9, w10                 // rIn
    mul     w11, w25, w9
    asr     w11, w11, #10
    add     w11, w20, w11               // x0
    mul     w12, w0, w9
    asr     w12, w12, #10
    add     w12, w21, w12               // y0

    mul     w13, w25, w22
    asr     w13, w13, #10
    add     w2, w20, w13                // x1
    mul     w14, w0, w22
    asr     w14, w14, #10
    add     w3, w21, w14                // y1

    mov     w0, w11
    mov     w1, w12
    mov     w4, w23
    mov     w5, #4
    bl      ui_line

    add     w24, w24, #45
    b       .Lgr_lp

.Lgr_done:
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #64
    ret
.size ui_icon_gear, .-ui_icon_gear

// ui_icon_refresh(x19=ctx, w0=cx, w1=cy, w2=r, w3=col)
.global ui_icon_refresh
.type ui_icon_refresh, %function
ui_icon_refresh:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    mov     w20, w0
    mov     w21, w1
    mov     w22, w2
    mov     w23, w3
    // 280-deg AA ring
    mov     w3, #2
    mov     w4, #35
    mov     w5, #285
    mov     w6, w23
    bl      ui_ring_arc
    // Arrowhead at top-right (-40 deg: x = cx + 0.76*r, y = cy - 0.64*r)
    mov     w9, #75
    mul     w9, w22, w9
    mov     w10, #100
    udiv    w9, w9, w10
    add     w0, w20, w9
    sub     w1, w21, w9
    sub     w2, w0, #10
    add     w3, w1, #2
    mov     w4, w23
    mov     w5, #3
    bl      ui_line
    mov     w9, #75
    mul     w9, w22, w9
    mov     w10, #100
    udiv    w9, w9, w10
    add     w0, w20, w9
    sub     w1, w21, w9
    sub     w2, w0, #2
    sub     w3, w1, #10
    mov     w4, w23
    mov     w5, #3
    bl      ui_line
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size ui_icon_refresh, .-ui_icon_refresh

// ui_icon_warn(x19=ctx, w0=cx, w1=cy, w2=r, w3=col)
.global ui_icon_warn
.type ui_icon_warn, %function
ui_icon_warn:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    mov     w20, w0                     // cx
    mov     w21, w1                     // cy
    mov     w22, w2                     // r (e.g. 22)
    mov     w23, w3                     // col
    // Top=(cx, cy-r), BL=(cx-r, cy+r*0.8), BR=(cx+r, cy+r*0.8)
    sub     w1, w21, w22
    sub     w2, w20, w22
    add     w3, w21, w22
    sub     w3, w3, #4
    mov     w4, w23
    mov     w5, #3
    bl      ui_line
    mov     w0, w20
    sub     w1, w21, w22
    add     w2, w20, w22
    add     w3, w21, w22
    sub     w3, w3, #4
    mov     w4, w23
    mov     w5, #3
    bl      ui_line
    sub     w0, w20, w22
    add     w1, w21, w22
    sub     w1, w1, #4
    add     w2, w20, w22
    mov     w3, w1
    mov     w4, w23
    mov     w5, #3
    bl      ui_line
    // Exclamation stem & dot
    mov     w0, w20
    sub     w1, w21, #8
    mov     w2, w20
    add     w3, w21, #4
    mov     w4, w23
    mov     w5, #3
    bl      ui_line
    mov     w0, w20
    add     w1, w21, #11
    mov     w2, #2
    mov     w3, w23
    bl      ui_circle
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size ui_icon_warn, .-ui_icon_warn

// ui_icon_bolt(x19=ctx, w0=cx, w1=cy, w2=col)
.global ui_icon_bolt
.type ui_icon_bolt, %function
ui_icon_bolt:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    mov     w20, w0
    mov     w21, w1
    mov     w22, w2
    // Crisp gold lightning bolt (3 connected AA strokes)
    add     w0, w20, #3
    sub     w1, w21, #14
    sub     w2, w20, #7
    add     w3, w21, #1
    mov     w4, w22
    mov     w5, #4
    bl      ui_line
    sub     w0, w20, #7
    add     w1, w21, #1
    add     w2, w20, #6
    add     w3, w21, #1
    mov     w4, w22
    mov     w5, #4
    bl      ui_line
    add     w0, w20, #6
    add     w1, w21, #1
    sub     w2, w20, #4
    add     w3, w21, #15
    mov     w4, w22
    mov     w5, #4
    bl      ui_line
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size ui_icon_bolt, .-ui_icon_bolt

// ui_icon_chart(x19=ctx, w0=cx, w1=cy)
.global ui_icon_chart
.type ui_icon_chart, %function
ui_icon_chart:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    mov     w20, w0
    mov     w21, w1
    // Crisp rounded white badge with 3 colored bars (green, coral, cyan)
    sub     w0, w20, #14
    sub     w1, w21, #14
    mov     w2, #28
    mov     w3, #28
    mov     w4, #5
    ldr     w5, =0xFFE8EEF5
    mov     w6, #0
    bl      ui_rrect
    sub     w0, w20, #10
    sub     w1, w21, #2
    mov     w2, #5
    mov     w3, #12
    ldr     w4, =0xFF81B910             // emerald
    bl      ui_fill_rect
    sub     w0, w20, #2
    sub     w1, w21, #9
    mov     w2, #5
    mov     w3, #19
    ldr     w4, =0xFF5E3FF4             // coral
    bl      ui_fill_rect
    add     w0, w20, #6
    sub     w1, w21, #5
    mov     w2, #5
    mov     w3, #15
    ldr     w4, =0xFFF6823B             // blue
    bl      ui_fill_rect
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret
.size ui_icon_chart, .-ui_icon_chart

// ============================================================================
// ui_hit_add(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=actionId)
// ============================================================================
.global ui_hit_add
.type ui_hit_add, %function
ui_hit_add:
    ldr     w9, [x19, #28]
    cmp     w9, #64
    bge     .Lha_ret
    ldr     w11, [x19, #40]             // ctx->xShift (0 in col 0, +1044 in col 1)
    add     w0, w0, w11
    ldr     x10, [x19, #32]
    mov     w11, #20
    umull   x11, w9, w11
    add     x10, x10, x11
    str     w0, [x10, #0]
    str     w1, [x10, #4]
    str     w2, [x10, #8]
    str     w3, [x10, #12]
    str     w4, [x10, #16]
    add     w9, w9, #1
    str     w9, [x19, #28]
.Lha_ret:
    ret
.size ui_hit_add, .-ui_hit_add

// ============================================================================
// Internal UTF-8 decoder: .Lutf8_next(x0=ptr) -> w0=glyphIdx(0..127 or -1), x1=nextPtr
// Preserves w5 and callee-saved registers!
// ============================================================================
.type .Lutf8_next, %function
.Lutf8_next:
    ldrb    w2, [x0], #1
    cbz     w2, .Lu8_end
    cmp     w2, #0x80
    blo     .Lu8_ascii
    cmp     w2, #0xE0
    blo     .Lu8_2b
    cmp     w2, #0xF0
    blo     .Lu8_3b
    // 4-byte -> skip 3 bytes
    ldrb    w3, [x0]
    cbz     w3, .Lu8_sp
    add     x0, x0, #1
    ldrb    w3, [x0]
    cbz     w3, .Lu8_sp
    add     x0, x0, #1
    ldrb    w3, [x0]
    cbz     w3, .Lu8_sp
    add     x0, x0, #1
    b       .Lu8_sp

.Lu8_2b:
    ldrb    w3, [x0]
    cbz     w3, .Lu8_sp
    add     x0, x0, #1
    and     w2, w2, #0x1F
    and     w3, w3, #0x3F
    orr     w4, w3, w2, lsl #6
    b       .Lu8_map_cp

.Lu8_3b:
    ldrb    w3, [x0]
    cbz     w3, .Lu8_sp
    add     x0, x0, #1
    ldrb    w9, [x0]
    cbz     w9, .Lu8_sp
    add     x0, x0, #1
    and     w2, w2, #0x0F
    and     w3, w3, #0x3F
    and     w9, w9, #0x3F
    lsl     w4, w2, #12
    orr     w4, w4, w3, lsl #6
    orr     w4, w4, w9

.Lu8_map_cp:
    adrp    x9, .Lutf8_tbl
    add     x9, x9, :lo12:.Lutf8_tbl
.Lu8_tbl_loop:
    ldrh    w10, [x9], #2
    cbz     w10, .Lu8_sp
    ldrh    w11, [x9], #2
    cmp     w4, w10
    bne     .Lu8_tbl_loop
    cmp     w11, #255
    beq     .Lutf8_next
    mov     x1, x0
    mov     w0, w11
    ret

.Lu8_ascii:
    cmp     w2, #0x20
    blt     .Lu8_sp
    cmp     w2, #0x7E
    bgt     .Lu8_sp
    sub     w2, w2, #0x20
    mov     x1, x0
    mov     w0, w2
    ret
.Lu8_end:
    mov     x1, x0
    mov     w0, #-1
    ret
.Lu8_sp:
    mov     x1, x0
    mov     w0, #0
    ret

// ============================================================================
// ui_measure_text(x0=utf8_str, w1=styleId) -> w0 = exact pixel width
// ============================================================================
.global ui_measure_text
.type ui_measure_text, %function
ui_measure_text:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]

    cbz     x0, .Lmt_zero
    adrp    x9, g_font_ready
    ldr     w9, [x9, :lo12:g_font_ready]
    cbz     w9, .Lmt_zero

    mov     x20, x0                     // str ptr
    cmp     w1, #6
    mov     w9, #6
    csel    w1, w9, w1, hi
    // metrics base for style: g_font_metrics + style * 128 * 16 (style << 11)
    adrp    x21, g_font_metrics
    add     x21, x21, :lo12:g_font_metrics
    uxtw    x9, w1
    add     x21, x21, x9, lsl #11
    mov     w22, #0                     // totalW

.Lmt_lp:
    ldrb    w0, [x20]
    cbz     w0, .Lmt_done
    tst     w0, #0x80
    bne     .Lmt_utf8
    add     x20, x20, #1
    sub     w0, w0, #0x20
    cmp     w0, #0x5E
    csel    w0, wzr, w0, hi
    b       .Lmt_adv
.Lmt_utf8:
    mov     x0, x20
    bl      .Lutf8_next
    cmp     w0, #0
    blt     .Lmt_done
    mov     x20, x1
.Lmt_adv:
    add     x9, x21, w0, uxtw #4
    ldrsh   w10, [x9, #12]              // adv
    add     w22, w22, w10
    b       .Lmt_lp

.Lmt_done:
    mov     w0, w22
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.Lmt_zero:
    mov     w0, #0
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size ui_measure_text, .-ui_measure_text

// ============================================================================
// ui_text(x19=ctx, w0=x, w1=y, x2=utf8_str, w3=abgr_color, w4=styleId(0..6), w5=align)
// Blits crisp 8-bit anti-aliased Roboto glyphs directly into framebuffer!
// align: 0=left, 1=center, 2=right.
// ============================================================================
.global ui_text
.type ui_text, %function
ui_text:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    stp     x28, xzr, [sp, #80]

    cbz     x2, .Ltxt_done
    adrp    x9, g_font_ready
    ldr     w9, [x9, :lo12:g_font_ready]
    cbz     w9, .Ltxt_done

    mov     w20, w0                     // penX
    mov     w21, w1                     // topY
    mov     x22, x2                     // str
    mov     w23, w3                     // color
    cmp     w4, #6
    mov     w9, #6
    csel    w24, w9, w4, hi             // styleId 0..6

    // Quick vertical clip check (y + 80 <= clipTop || y - 10 >= clipBot)
    ldr     w9, [x19, #20]
    add     w10, w21, #84
    cmp     w10, w9
    ble     .Ltxt_done
    ldr     w9, [x19, #24]
    sub     w10, w21, #10
    cmp     w10, w9
    bge     .Ltxt_done

    // Alignment adjustment
    cbz     w5, .Ltxt_al_ok
    fmov    s7, w5
    mov     x0, x22
    mov     w1, w24
    bl      ui_measure_text
    fmov    w5, s7
    cmp     w5, #1
    bne     .Ltxt_al_r
    sub     w20, w20, w0, lsr #1
    b       .Ltxt_al_ok
.Ltxt_al_r:
    sub     w20, w20, w0

.Ltxt_al_ok:
    // baselineY = topY + g_font_ascents[styleId]
    adrp    x9, g_font_ascents
    add     x9, x9, :lo12:g_font_ascents
    ldr     w9, [x9, w24, uxtw #2]
    add     w21, w21, w9                // w21 = baselineY

    // x25 = style metrics base, x26 = g_font_pixels
    adrp    x25, g_font_metrics
    add     x25, x25, :lo12:g_font_metrics
    uxtw    x9, w24
    add     x25, x25, x9, lsl #11
    adrp    x26, g_font_pixels
    add     x26, x26, :lo12:g_font_pixels

    // Pre-extract color RGB + alpha once per string (no per-pixel ubfx/fmov!)
    lsr     w27, w23, #24               // colA
    cbz     w27, .Ltxt_done
    and     w9, w23, #0xFF              // srcR
    ubfx    w10, w23, #8, #8            // srcG
    ubfx    w11, w23, #16, #8           // srcB
    fmov    s16, w9
    fmov    s17, w10
    fmov    s18, w11

.Ltxt_ch_lp:
    // Inline ASCII fast path (skips bl .Lutf8_next for ~95% of characters!)
    ldrb    w0, [x22]
    cbz     w0, .Ltxt_done
    tst     w0, #0x80
    bne     .Ltxt_utf8
    add     x22, x22, #1
    sub     w0, w0, #0x20
    cmp     w0, #0x5E
    csel    w0, wzr, w0, hi
    b       .Ltxt_got_cp
.Ltxt_utf8:
    mov     x0, x22
    bl      .Lutf8_next
    cmp     w0, #0
    blt     .Ltxt_done
    mov     x22, x1
.Ltxt_got_cp:

    // Load glyph metric [off, w, h, bx, by, adv]
    add     x9, x25, w0, uxtw #4
    ldr     w10, [x9, #0]               // offset
    ldrh    w11, [x9, #4]               // gw
    ldrh    w12, [x9, #6]               // gh
    ldrsh   w13, [x9, #8]               // bx
    ldrsh   w14, [x9, #10]              // by
    ldrsh   w28, [x9, #12]              // adv

    cbz     w11, .Ltxt_adv
    cbz     w12, .Ltxt_adv

    add     w13, w20, w13               // dstX
    add     w14, w21, w14               // dstY

    // Hardware-accelerated batched GL_ALPHA glyph path!
    adrp    x9, g_gpu_active
    ldr     w9, [x9, :lo12:g_gpu_active]
    cbz     w9, .Ltxt_cpu_glyph
    add     w4, w0, w24, lsl #7         // global glyph idx = styleId*128 + glyphIdx
    mov     w0, w13                     // dstX
    mov     w1, w14                     // dstY
    mov     w2, w11                     // gw
    mov     w3, w12                     // gh
    mov     w5, w23                     // color
    bl      gpu_text_glyph
    b       .Ltxt_adv

.Ltxt_cpu_glyph:
    add     x15, x26, w10, uxtw         // src glyph ptr

    // Pre-clip glyph X & Y span ONCE per glyph (zero per-pixel bounds branches!)
    ldr     w6, [x19, #8]               // fbW
    ldr     w7, [x19, #20]              // clipTop
    ldr     w8, [x19, #24]              // clipBot

    // Y clip: [gyStart, gyEnd)
    mov     w0, #0                      // gyStart
    subs    w1, w7, w14                 // clipTop - dstY
    csel    w0, w1, w0, gt
    cmp     w0, w12
    bge     .Ltxt_adv
    sub     w1, w8, w14                 // clipBot - dstY
    cmp     w1, w12
    csel    w1, w12, w1, gt             // gyEnd
    cmp     w0, w1
    bge     .Ltxt_adv

    // X clip: [gxStart, gxEnd)
    mov     w2, #0                      // gxStart
    subs    w3, wzr, w13                // -dstX
    csel    w2, w3, w2, gt
    cmp     w2, w11
    bge     .Ltxt_adv
    sub     w3, w6, w13                 // fbW - dstX
    cmp     w3, w11
    csel    w3, w11, w3, gt             // gxEnd
    cmp     w2, w3
    bge     .Ltxt_adv

    // Advance src ptr to (gxStart, gyStart) and compute row advance
    umull   x9, w0, w11
    add     x15, x15, x9
    add     x15, x15, w2, uxtw          // src start pixel
    sub     w4, w3, w2                  // visW = gxEnd - gxStart
    sub     w5, w11, w4                 // srcRowSkip = gw - visW
    fmov    s19, w5

    // Compute framebuffer start ptr & byte stride (eliminates umull per row!)
    ldr     w5, [x19, #16]              // stride (pixels)
    ldr     x6, [x19, #0]               // fbBits
    add     w7, w14, w0                 // startY = dstY + gyStart
    umull   x7, w7, w5
    add     w8, w13, w2                 // startX = dstX + gxStart
    add     x7, x7, w8, uxtw
    add     x6, x6, x7, lsl #2          // dstRowPtr
    lsl     x5, x5, #2                  // dstStrideBytes
    sub     w1, w1, w0                  // visH = gyEnd - gyStart

    // Pre-extract RGB to integer regs (fast path when colA == 255!)
    fmov    w2, s16                     // srcR
    fmov    w3, s17                     // srcG
    fmov    w8, s18                     // srcB
    fmov    w0, s19                     // srcRowSkip
    cmp     w27, #255
    bne     .Ltxt_gy_a

.Ltxt_gy_op:
    mov     x7, x6                      // dstPx = dstRowPtr
    mov     w9, w4                      // rem = visW
.Ltxt_gx_op:
    ldrb    w16, [x15], #1
    cbz     w16, .Ltxt_gxo_n
    cmp     w16, #255
    beq     .Ltxt_gxo_st
    ldr     w10, [x7]
    mov     w11, #255
    sub     w11, w11, w16               // invA
    and     w12, w10, #0xFF
    mul     w12, w12, w11
    madd    w12, w2, w16, w12
    add     w12, w12, #128
    lsr     w12, w12, #8                // outR
    ubfx    w13, w10, #8, #8
    mul     w13, w13, w11
    madd    w13, w3, w16, w13
    add     w13, w13, #128
    lsr     w13, w13, #8                // outG
    ubfx    w14, w10, #16, #8
    mul     w14, w14, w11
    madd    w14, w8, w16, w14
    add     w14, w14, #128
    lsr     w14, w14, #8                // outB
    orr     w12, w12, w13, lsl #8
    orr     w12, w12, w14, lsl #16
    orr     w12, w12, #0xFF000000
    str     w12, [x7]
    b       .Ltxt_gxo_n
.Ltxt_gxo_st:
    str     w23, [x7]
.Ltxt_gxo_n:
    add     x7, x7, #4
    subs    w9, w9, #1
    bne     .Ltxt_gx_op
    add     x15, x15, w0, uxtw
    add     x6, x6, x5
    subs    w1, w1, #1
    bne     .Ltxt_gy_op
    b       .Ltxt_adv

.Ltxt_gy_a:
    mov     x7, x6
    mov     w9, w4
.Ltxt_gx_a:
    ldrb    w16, [x15], #1
    cbz     w16, .Ltxt_gxa_n
    mul     w16, w16, w27
    add     w16, w16, #128
    add     w16, w16, w16, lsr #8
    lsr     w16, w16, #8
    cbz     w16, .Ltxt_gxa_n
    ldr     w10, [x7]
    mov     w11, #255
    sub     w11, w11, w16
    and     w12, w10, #0xFF
    mul     w12, w12, w11
    madd    w12, w2, w16, w12
    add     w12, w12, #128
    lsr     w12, w12, #8
    ubfx    w13, w10, #8, #8
    mul     w13, w13, w11
    madd    w13, w3, w16, w13
    add     w13, w13, #128
    lsr     w13, w13, #8
    ubfx    w14, w10, #16, #8
    mul     w14, w14, w11
    madd    w14, w8, w16, w14
    add     w14, w14, #128
    lsr     w14, w14, #8
    orr     w12, w12, w13, lsl #8
    orr     w12, w12, w14, lsl #16
    orr     w12, w12, #0xFF000000
    str     w12, [x7]
.Ltxt_gxa_n:
    add     x7, x7, #4
    subs    w9, w9, #1
    bne     .Ltxt_gx_a
    add     x15, x15, w0, uxtw
    add     x6, x6, x5
    subs    w1, w1, #1
    bne     .Ltxt_gy_a

.Ltxt_adv:
    add     w20, w20, w28
    b       .Ltxt_ch_lp

.Ltxt_done:
    ldp     x28, xzr, [sp, #80]
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret
.size ui_text, .-ui_text

// ============================================================================
// ui_text_wrap(x19=ctx, w0=x, w1=y, x2=utf8_str, w3=color, w4=styleId, w5=maxW, w6=lineH)
// Word-wraps up to 3 lines cleanly at word boundaries. Returns lines drawn in w0.
// ============================================================================
.global ui_text_wrap
.type ui_text_wrap, %function
ui_text_wrap:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]
    stp     x28, xzr, [sp, #80]
    sub     sp, sp, #256                // local line buffer

    cbz     x2, .Ltw_zero
    ldrb    w9, [x2]
    cbz     w9, .Ltw_zero

    mov     w20, w0                     // x
    mov     w21, w1                     // curY
    mov     x22, x2                     // src cursor
    mov     w23, w3                     // color
    mov     w24, w4                     // styleId
    mov     w25, w5                     // maxW
    mov     w26, w6                     // lineH
    mov     w27, #0                     // linesDrawn

    // Metrics base for quick advance measurement
    cmp     w24, #6
    mov     w9, #6
    csel    w24, w9, w24, hi
    adrp    x28, g_font_metrics
    add     x28, x28, :lo12:g_font_metrics
    uxtw    x9, w24
    add     x28, x28, x9, lsl #11

.Ltw_line:
    cmp     w27, #3
    bge     .Ltw_done
    ldrb    w9, [x22]
    cbz     w9, .Ltw_done
    // Skip leading spaces on wrapped lines
.Ltw_skip_sp:
    ldrb    w9, [x22]
    cmp     w9, #' '
    bne     .Ltw_scan
    add     x22, x22, #1
    b       .Ltw_skip_sp

.Ltw_scan:
    ldrb    w9, [x22]
    cbz     w9, .Ltw_done
    mov     x13, x22                    // lineStart
    mov     x14, x22                    // curPtr
    mov     x15, #0                     // lastSpacePtr
    mov     w16, #0                     // curW

.Ltw_ch:
    mov     x0, x14
    bl      .Lutf8_next
    cmp     w0, #0
    blt     .Ltw_eof
    // Save nextPtr in x17
    mov     x17, x1
    add     x9, x28, w0, uxtw #4
    ldrsh   w10, [x9, #12]              // adv
    add     w11, w16, w10
    cmp     w11, w25
    bgt     .Ltw_break
    mov     w16, w11
    cbnz    w0, .Ltw_notsp
    mov     x15, x14                    // remember space position
.Ltw_notsp:
    mov     x14, x17
    b       .Ltw_ch

.Ltw_eof:
    // Whole remainder fits!
    mov     x0, x14
    b       .Ltw_emit

.Ltw_break:
    // Break at last space if we saw one, else hard break at curPtr (advance at least 1 char)
    cbnz    x15, .Ltw_use_sp
    cmp     x14, x13
    bne     .Ltw_use_cur
    mov     x14, x17                    // at least 1 glyph
.Ltw_use_cur:
    mov     x0, x14
    b       .Ltw_emit
.Ltw_use_sp:
    mov     x0, x15

.Ltw_emit:
    // Copy [x13 .. x0) into sp buffer (max 250 bytes)
    sub     x9, x0, x13
    cmp     x9, #250
    mov     x10, #250
    csel    x9, x10, x9, gt
    mov     x10, sp
    mov     x11, #0
.Ltw_cpy:
    cmp     x11, x9
    bge     .Ltw_cpy_done
    ldrb    w12, [x13, x11]
    strb    w12, [x10, x11]
    add     x11, x11, #1
    b       .Ltw_cpy
.Ltw_cpy_done:
    strb    wzr, [x10, x9]
    mov     x22, x0                     // advance cursor

    mov     w0, w20
    mov     w1, w21
    mov     x2, sp
    mov     w3, w23
    mov     w4, w24
    mov     w5, #0
    bl      ui_text

    add     w21, w21, w26
    add     w27, w27, #1
    b       .Ltw_line

.Ltw_done:
    mov     w0, w27
    add     sp, sp, #256
    ldp     x28, xzr, [sp, #80]
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret
.Ltw_zero:
    mov     w0, #0
    b       .Ltw_done
.size ui_text_wrap, .-ui_text_wrap

// ============================================================================
// Pure-ASM String & Number Formatters (zero libc / snprintf!)
// ============================================================================
.global fmt_str
.type fmt_str, %function
fmt_str:
    cbz     x1, .Lfs_end
.Lfs_lp:
    ldrb    w9, [x1], #1
    strb    w9, [x0], #1
    cbnz    w9, .Lfs_lp
    sub     x0, x0, #1
    ret
.Lfs_end:
    strb    wzr, [x0]
    ret
.size fmt_str, .-fmt_str

.global fmt_int
.type fmt_int, %function
fmt_int:
    mov     x9, x1
    cmp     x9, #0
    bge     .Lfi_pos
    mov     w10, #'-'
    strb    w10, [x0], #1
    neg     x9, x9
    b       .Lfi_dig
.Lfi_pos:
    cbz     w2, .Lfi_dig
    cbz     x9, .Lfi_dig
    mov     w10, #'+'
    strb    w10, [x0], #1
.Lfi_dig:
    sub     sp, sp, #32
    mov     x11, sp
    mov     w12, #0
    mov     x13, #10
.Lfi_dloop:
    udiv    x14, x9, x13
    msub    x15, x14, x13, x9
    add     w15, w15, #'0'
    strb    w15, [x11, w12, uxtw]
    add     w12, w12, #1
    mov     x9, x14
    cbnz    x9, .Lfi_dloop
.Lfi_rev:
    subs    w12, w12, #1
    blt     .Lfi_done
    ldrb    w15, [x11, w12, uxtw]
    strb    w15, [x0], #1
    b       .Lfi_rev
.Lfi_done:
    strb    wzr, [x0]
    add     sp, sp, #32
    ret
.size fmt_int, .-fmt_int

.global fmt_dec
.type fmt_dec, %function
fmt_dec:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]

    mov     x20, x1
    mov     w21, w2
    cmp     x20, #0
    bge     .Lfd_pos
    mov     w9, #'-'
    strb    w9, [x0], #1
    neg     x20, x20
    b       .Lfd_pow
.Lfd_pos:
    cbz     w3, .Lfd_pow
    cbz     x20, .Lfd_pow
    mov     w9, #'+'
    strb    w9, [x0], #1
.Lfd_pow:
    mov     x22, #10
    cmp     w21, #2
    mov     x9, #100
    csel    x22, x9, x22, eq
    cmp     w21, #3
    mov     x9, #1000
    csel    x22, x9, x22, eq

    udiv    x1, x20, x22
    msub    x23, x1, x22, x20
    mov     w2, #0
    bl      fmt_int

    mov     w9, #'.'
    strb    w9, [x0], #1

    cmp     w21, #1
    beq     .Lfd_d1
    cmp     w21, #2
    beq     .Lfd_d2
    mov     x9, #100
    udiv    x10, x23, x9
    msub    x23, x10, x9, x23
    add     w10, w10, #'0'
    strb    w10, [x0], #1
.Lfd_d2:
    mov     x9, #10
    udiv    x10, x23, x9
    msub    x23, x10, x9, x23
    add     w10, w10, #'0'
    strb    w10, [x0], #1
.Lfd_d1:
    add     w10, w23, #'0'
    strb    w10, [x0], #1
    strb    wzr, [x0]

    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size fmt_dec, .-fmt_dec

// ============================================================================
// Read-Only Tables: Float constants, Quarter-Sine, UTF-8 Codepoint -> GlyphIdx
// ============================================================================
.section .rodata
.align 4
.Lf_1567: .float 15.67
.Lf_45:   .float 45.0
.Lf_90:   .float 90.0
.Lf_180:  .float 180.0
.Lf_360:  .float 360.0
.Lf_255:  .float 255.0
.Lf_115:  .float 115.0

.align 2
.Lsin_tbl:
    .hword    0,   18,   36,   54,   71,   89,  107,  125,  143,  160
    .hword  178,  195,  213,  230,  248,  265,  282,  299,  316,  333
    .hword  350,  367,  384,  400,  416,  433,  449,  465,  481,  496
    .hword  512,  527,  543,  558,  573,  587,  602,  616,  630,  644
    .hword  658,  672,  685,  698,  711,  724,  737,  749,  761,  773
    .hword  784,  796,  807,  818,  828,  839,  849,  859,  868,  878
    .hword  887,  896,  904,  912,  920,  928,  935,  943,  949,  956
    .hword  962,  968,  974,  979,  984,  989,  994,  998, 1002, 1005
    .hword 1008, 1011, 1014, 1016, 1018, 1020, 1021, 1022, 1023, 1024
    .hword 1024

// Must match EXTRA_CHARS[] in FontAtlas.java (indices 95..127)
.align 2
.Lutf8_tbl:
    .hword 0x00E9,  95      // é
    .hword 0x00E8,  96      // è
    .hword 0x00EA,  97      // ê
    .hword 0x00EB,  98      // ë
    .hword 0x00E0,  99      // à
    .hword 0x00E2, 100      // â
    .hword 0x00E7, 101      // ç
    .hword 0x00F9, 102      // ù
    .hword 0x00FB, 103      // û
    .hword 0x00F4, 104      // ô
    .hword 0x00EE, 105      // î
    .hword 0x00EF, 106      // ï
    .hword 0x00C9, 107      // É
    .hword 0x00C8, 108      // È
    .hword 0x00CA, 109      // Ê
    .hword 0x00C0, 110      // À
    .hword 0x00C7, 111      // Ç
    .hword 0x00B0, 112      // °
    .hword 0x03A9, 113      // Ω
    .hword 0x03B7, 114      // η
    .hword 0x2022, 115      // •
    .hword 0x2192, 116      // →
    .hword 0x00D7, 117      // ×
    .hword 0x0394, 118      // Δ
    .hword 0x2212, 119      // −
    .hword 0x00B1, 120      // ±
    .hword 0x2026, 121      // …
    .hword 0x26A0, 122      // ⚠
    .hword 0x26A1, 123      // ⚡
    .hword 0x2699, 124      // ⚙
    .hword 0x21BB, 125      // ↻
    .hword 0x2713, 126      // ✓
    .hword 0xFE0F, 255      // variation selector (skip)
    .hword 0, 0

// ============================================================================
// .bss — Font Atlas Storage (0 bytes in APK / .so file!)
// ============================================================================
.bss
.align 4
.global g_font_ready, g_font_metrics, g_font_pixels
.hidden g_font_ready, g_font_metrics, g_font_pixels
g_font_ready:   .skip 4
g_font_ascents: .skip 32                // 7 ints
g_font_metrics: .skip 14336             // 7 * 128 * 16 bytes
g_font_pixels:  .skip 1048576           // 1 MB alpha atlas

.section .note.GNU-stack,"",%progbits
