// Reborne Pure-ASM 2D Rasterizer, Font & Number Formatter (AArch64 / arm64-v8a)
// Zero libc, zero Skia, zero EGL/GL — direct NEON/integer RGBA_8888 framebuffer rendering.
// All colors are little-endian ABGR8888 (0xAABBGGRR) matching WINDOW_FORMAT_RGBA_8888.
//
// Framebuffer context struct (passed in x19 throughout UI renderer):
//   [x19 + 0]  = uint32_t* bits
//   [x19 + 8]  = int32_t   width  (logical 640)
//   [x19 + 12] = int32_t   height
//   [x19 + 16] = int32_t   stride (pixels per row)
//   [x19 + 20] = int32_t   clipTop (inclusive)
//   [x19 + 24] = int32_t   clipBot (exclusive)
//   [x19 + 28] = int32_t   hitCount (0..40)
//   [x19 + 32] = HitBox*   hitTable (each 20 bytes: x, y, w, h, actionId)

.text
.align 4

// ============================================================================
// ui_clear(x19=ctx, w0=abgr_color)
// Full-screen NEON clear (32 bytes / iteration via stp q0, q0).
// ============================================================================
.global ui_clear
.type ui_clear, %function
ui_clear:
    ldr     x1, [x19, #0]               // bits
    cbz     x1, .Lclr_ret
    ldr     w2, [x19, #12]              // height
    ldr     w3, [x19, #16]              // stride
    umull   x4, w2, w3                  // total pixels
    dup     v0.4s, w0
    lsr     x5, x4, #3                  // chunks of 8 pixels (32 bytes)
    cbz     x5, .Lclr_tail
.Lclr_loop8:
    stp     q0, q0, [x1], #32
    subs    x5, x5, #1
    bne     .Lclr_loop8
.Lclr_tail:
    and     x5, x4, #7
    cbz     x5, .Lclr_ret
.Lclr_loop1:
    str     w0, [x1], #4
    subs    x5, x5, #1
    bne     .Lclr_loop1
.Lclr_ret:
    ret
.size ui_clear, .-ui_clear

// ============================================================================
// ui_put_px(x19=ctx, w0=x, w1=y, w2=abgr_color)
// Clipped single pixel with alpha blending when alpha < 255. Preserves x19..x28.
// ============================================================================
.global ui_put_px
.type ui_put_px, %function
ui_put_px:
    cmp     w0, #0
    blt     .Lpx_ret
    ldr     w9, [x19, #8]               // width
    cmp     w0, w9
    bge     .Lpx_ret
    ldr     w9, [x19, #20]              // clipTop
    cmp     w1, w9
    blt     .Lpx_ret
    ldr     w9, [x19, #24]              // clipBot
    cmp     w1, w9
    bge     .Lpx_ret
    ldr     w9, [x19, #16]              // stride
    ldr     x10, [x19, #0]              // bits
    umull   x11, w1, w9
    add     x11, x11, w0, uxtw
    add     x10, x10, x11, lsl #2

    lsr     w12, w2, #24                // alpha 0..255
    cbz     w12, .Lpx_ret
    cmp     w12, #255
    beq     .Lpx_opaque

    // Fast alpha blend: out = (src*a + dst*(255-a)) >> 8
    ldr     w13, [x10]
    mov     w14, #255
    sub     w14, w14, w12               // invA

    and     w15, w2, #0xFF              // srcR
    and     w16, w13, #0xFF             // dstR
    mul     w15, w15, w12
    madd    w15, w16, w14, w15
    lsr     w15, w15, #8

    ubfx    w16, w2, #8, #8             // srcG
    ubfx    w17, w13, #8, #8            // dstG
    mul     w16, w16, w12
    madd    w16, w17, w14, w16
    lsr     w16, w16, #8

    ubfx    w17, w2, #16, #8            // srcB
    ubfx    w9, w13, #16, #8            // dstB
    mul     w17, w17, w12
    madd    w17, w9, w14, w17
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
// ui_fill_rect(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=color)
// Fast clipped rectangle fill (opaque fast path + alpha-blend path).
// ============================================================================
.global ui_fill_rect
.type ui_fill_rect, %function
ui_fill_rect:
    cmp     w2, #0
    ble     .Lfr_ret
    cmp     w3, #0
    ble     .Lfr_ret
    lsr     w12, w4, #24
    cbz     w12, .Lfr_ret

    add     w5, w0, w2                  // x1
    add     w6, w1, w3                  // y1
    ldr     w9, [x19, #8]               // width
    ldr     w10, [x19, #20]             // clipTop
    ldr     w11, [x19, #24]             // clipBot

    cmp     w0, #0
    csel    w0, wzr, w0, lt
    cmp     w5, w9
    csel    w5, w9, w5, gt
    cmp     w1, w10
    csel    w1, w10, w1, lt
    cmp     w6, w11
    csel    w6, w11, w6, gt

    subs    w2, w5, w0                  // clipped w
    ble     .Lfr_ret
    subs    w3, w6, w1                  // clipped h
    ble     .Lfr_ret

    ldr     x7, [x19, #0]               // bits
    ldr     w8, [x19, #16]              // stride (pixels)
    umull   x9, w1, w8
    add     x9, x9, w0, uxtw
    add     x7, x7, x9, lsl #2          // row start ptr
    lsl     x8, x8, #2                  // stride bytes

    cmp     w12, #255
    bne     .Lfr_alpha

    // Opaque fast row loop (4px unrolled)
    dup     v0.4s, w4
.Lfr_row:
    mov     x9, x7
    lsr     w10, w2, #2
    cbz     w10, .Lfr_rtail
.Lfr_col4:
    str     q0, [x9], #16
    subs    w10, w10, #1
    bne     .Lfr_col4
.Lfr_rtail:
    and     w10, w2, #3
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
    // Pre-multiply src channels once: srcR*a, srcG*a, srcB*a
    mov     w14, #255
    sub     w14, w14, w12               // invA
    and     w15, w4, #0xFF
    mul     w15, w15, w12               // sRa
    ubfx    w16, w4, #8, #8
    mul     w16, w16, w12               // sGa
    ubfx    w17, w4, #16, #8
    mul     w17, w17, w12               // sBa
.Lfra_row:
    mov     x9, x7
    mov     w10, w2
.Lfra_col:
    ldr     w13, [x9]
    and     w5, w13, #0xFF
    madd    w5, w5, w14, w15
    lsr     w5, w5, #8
    ubfx    w6, w13, #8, #8
    madd    w6, w6, w14, w16
    lsr     w6, w6, #8
    ubfx    w11, w13, #16, #8
    madd    w11, w11, w14, w17
    lsr     w11, w11, #8
    orr     w5, w5, w6, lsl #8
    orr     w5, w5, w11, lsl #16
    orr     w5, w5, #0xFF000000
    str     w5, [x9], #4
    subs    w10, w10, #1
    bne     .Lfra_col
    add     x7, x7, x8
    subs    w3, w3, #1
    bne     .Lfra_row
.Lfr_ret:
    ret
.size ui_fill_rect, .-ui_fill_rect

// ============================================================================
// ui_rrect(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=radius, w5=fillCol, w6=strokeCol)
// Crisp rounded rectangle with optional 1-2px rounded border!
// ============================================================================
.global ui_rrect
.type ui_rrect, %function
ui_rrect:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]

    cmp     w2, #2
    blt     .Lrr_done
    cmp     w3, #2
    blt     .Lrr_done

    mov     w20, w0                     // x
    mov     w21, w1                     // y
    mov     w22, w2                     // w
    mov     w23, w3                     // h
    lsr     w9, w2, #1
    lsr     w10, w3, #1
    cmp     w9, w10
    csel    w9, w9, w10, lt
    cmp     w4, w9
    csel    w24, w9, w4, gt             // clamped r
    mov     w25, w5                     // fillCol
    mov     w26, w6                     // strokeCol

    // Quick reject if completely outside clipY
    ldr     w9, [x19, #20]              // clipTop
    ldr     w10, [x19, #24]             // clipBot
    add     w11, w21, w23
    cmp     w11, w9
    ble     .Lrr_done
    cmp     w21, w10
    bge     .Lrr_done

    // Draw row by row (w27 = dy from 0..h-1)
    mov     w27, #0
.Lrr_row:
    cmp     w27, w23
    bge     .Lrr_done
    add     w1, w21, w27                // py
    ldr     w9, [x19, #20]
    cmp     w1, w9
    blt     .Lrr_next
    ldr     w9, [x19, #24]
    cmp     w1, w9
    bge     .Lrr_done

    // Compute horizontal inset for rounded corners:
    // distY = min(dy, h-1-dy); if distY < r: dx = r - isqrt(r*r - (r-distY)^2)
    sub     w9, w23, #1
    sub     w9, w9, w27
    cmp     w27, w9
    csel    w10, w27, w9, lt            // distY
    mov     w11, #0                     // inset = 0
    cmp     w10, w24
    bge     .Lrr_inset_ok
    sub     w12, w24, w10               // ry = r - distY
    mul     w13, w24, w24               // r^2
    msub    w13, w12, w12, w13          // r^2 - ry^2
    cmp     w13, #0
    csel    w13, wzr, w13, lt
    ucvtf   s0, w13
    fsqrt   s0, s0
    fcvtnu  w13, s0                     // floor/round sqrt
    sub     w11, w24, w13               // inset >= 0
.Lrr_inset_ok:
    // Fill span: [x + inset .. x + w - inset]
    add     w0, w20, w11                // rx
    sub     w2, w22, w11, lsl #1        // rw
    cmp     w2, #1
    blt     .Lrr_next

    // Top/bottom border rows (dy == 0 || dy == h-1) -> full span in strokeCol (if strokeCol != 0)
    cbz     w26, .Lrr_fill_only
    cbz     w27, .Lrr_border_span
    sub     w9, w23, #1
    cmp     w27, w9
    beq     .Lrr_border_span

    // Interior row: draw fillCol on [rx+1 .. rx+rw-2] and 2px border on left/right edges!
    // Save rx, rw in stack? No, w14/w15? ui_fill_rect clobbers w0..w17 -> save in s16/s17!
    fmov    s16, w0                     // rx
    fmov    s17, w2                     // rw
    fmov    s18, w1                     // py
    fmov    s19, w10                    // distY
    fmov    s20, w11                    // inset

    add     w0, w0, #1
    sub     w2, w2, #2
    mov     w3, #1
    mov     w4, w25
    bl      ui_fill_rect

    // Left/right border pixels (thicker on curved corner rows so diagonal border is continuous!)
    fmov    w0, s16                     // rx
    fmov    w2, s17                     // rw
    fmov    w1, s18                     // py
    fmov    w10, s19                    // distY
    cmp     w10, w24
    bge     .Lrr_side_1px
    // On corner rows, draw 2px edge for crisp continuous curve
    mov     w3, #1
    mov     w4, w26
    mov     w12, #2
    cmp     w2, #4
    csel    w2, w12, w2, gt
    bl      ui_fill_rect
    fmov    w0, s16
    fmov    w2, s17
    fmov    w1, s18
    add     w0, w0, w2
    sub     w0, w0, #2
    mov     w2, #2
    mov     w3, #1
    mov     w4, w26
    bl      ui_fill_rect
    b       .Lrr_next

.Lrr_side_1px:
    mov     w2, w26
    bl      ui_put_px
    fmov    w0, s16
    fmov    w2, s17
    fmov    w1, s18
    add     w0, w0, w2
    sub     w0, w0, #1
    mov     w2, w26
    bl      ui_put_px
    b       .Lrr_next

.Lrr_border_span:
    mov     w3, #1
    mov     w4, w26
    bl      ui_fill_rect
    b       .Lrr_next

.Lrr_fill_only:
    mov     w3, #1
    mov     w4, w25
    bl      ui_fill_rect

.Lrr_next:
    add     w27, w27, #1
    b       .Lrr_row

.Lrr_done:
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size ui_rrect, .-ui_rrect

// ============================================================================
// ui_circle(x19=ctx, w0=cx, w1=cy, w2=r, w3=color)
// Filled circle with horizontal scanline fills (super fast + supports alpha!).
// ============================================================================
.global ui_circle
.type ui_circle, %function
ui_circle:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]

    cmp     w2, #1
    blt     .Lcir_done
    mov     w20, w0                     // cx
    mov     w21, w1                     // cy
    mov     w22, w2                     // r
    mov     w23, w3                     // color

    neg     w0, w22
    fmov    s15, w0                     // dy = -r..+r
.Lcir_loop:
    fmov    w9, s15
    cmp     w9, w22
    bgt     .Lcir_done
    mul     w10, w22, w22
    msub    w10, w9, w9, w10            // r^2 - dy^2
    cmp     w10, #0
    blt     .Lcir_next
    ucvtf   s0, w10
    fsqrt   s0, s0
    fcvtnu  w11, s0                     // halfW
    sub     w0, w20, w11                // x0
    add     w1, w21, w9                 // y
    lsl     w2, w11, #1
    add     w2, w2, #1                  // width
    mov     w3, #1
    mov     w4, w23
    bl      ui_fill_rect
.Lcir_next:
    fmov    w9, s15
    add     w9, w9, #1
    fmov    s15, w9
    b       .Lcir_loop

.Lcir_done:
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size ui_circle, .-ui_circle

// ============================================================================
// ui_line(x19=ctx, w0=x0, w1=y0, w2=x1, w3=y1, w4=color, w5=thick)
// Bresenham thick line (thick=1..4).
// ============================================================================
.global ui_line
.type ui_line, %function
ui_line:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]

    mov     w20, w0                     // x0
    mov     w21, w1                     // y0
    mov     w22, w2                     // x1
    mov     w23, w3                     // y1
    mov     w24, w4                     // color
    cmp     w5, #1
    mov     w9, #1
    csel    w25, w9, w5, lt             // thick >= 1

    // Fast path for horizontal/vertical lines!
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
    bne     .Lln_bres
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

.Lln_bres:
    sub     w26, w22, w20               // dx
    mov     w9, #1
    mov     w10, #-1
    cmp     w26, #0
    csel    w9, w9, w10, ge             // sx
    cneg    w26, w26, lt                // |dx|
    fmov    s16, w9                     // sx

    sub     w27, w23, w21               // dy
    mov     w9, #1
    cmp     w27, #0
    csel    w9, w9, w10, ge             // sy
    cneg    w27, w27, lt                // |dy|
    fmov    s17, w9                     // sy

    sub     w9, w26, w27                // err = dx - dy
    fmov    s18, w9
    mov     w10, #1600                  // safety cap
    fmov    s19, w10

.Lln_loop:
    cmp     w25, #1
    bgt     .Lln_thick_dot
    mov     w0, w20
    mov     w1, w21
    mov     w2, w24
    bl      ui_put_px
    b       .Lln_step
.Lln_thick_dot:
    sub     w0, w20, w25, lsr #1
    sub     w1, w21, w25, lsr #1
    mov     w2, w25
    mov     w3, w25
    mov     w4, w24
    bl      ui_fill_rect

.Lln_step:
    cmp     w20, w22
    bne     .Lln_cont
    cmp     w21, w23
    beq     .Lln_done
.Lln_cont:
    fmov    w10, s19
    subs    w10, w10, #1
    ble     .Lln_done
    fmov    s19, w10

    fmov    w9, s18                     // err
    lsl     w10, w9, #1                 // e2 = 2*err
    neg     w11, w27                    // -dy
    cmp     w10, w11
    ble     .Lln_chk_y
    sub     w9, w9, w27
    fmov    w12, s16
    add     w20, w20, w12
.Lln_chk_y:
    cmp     w10, w26
    bge     .Lln_save_err
    add     w9, w9, w26
    fmov    w12, s17
    add     w21, w21, w12
.Lln_save_err:
    fmov    s18, w9
    b       .Lln_loop

.Lln_done:
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size ui_line, .-ui_line

// ============================================================================
// ui_sin1024(w0=deg) -> w0 = sin(deg) * 1024 (signed -1024..1024)
// Fast quarter-sine table lookup (zero libm!).
// ============================================================================
.global ui_sin1024
.type ui_sin1024, %function
ui_sin1024:
    // Normalize deg to 0..359
    mov     w1, #360
    sdiv    w2, w0, w1
    msub    w0, w2, w1, w0
    cmp     w0, #0
    bge     .Lsin_pos
    add     w0, w0, #360
.Lsin_pos:
    mov     w3, #0                      // sign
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
// ui_ring_arc(x19=ctx, w0=cx, w1=cy, w2=rMid, w3=halfThick, w4=startDeg, w5=sweepDeg, w6=color)
// Smooth thick circular arc (0 deg = right, -90 deg = top). Used for PMIC Ring & Donut!
// ============================================================================
.global ui_ring_arc
.type ui_ring_arc, %function
ui_ring_arc:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]

    cmp     w5, #1
    blt     .Larc_done
    mov     w20, w0                     // cx
    mov     w21, w1                     // cy
    mov     w22, w2                     // rMid
    mov     w23, w3                     // halfThick (radius of brush circle)
    mov     w24, w4                     // curDeg
    add     w25, w4, w5                 // endDeg
    mov     w26, w6                     // color
    // Step by 2 deg for speed & smoothness (180 dots for full ring, ~0.03 ms!)
    mov     w27, #2
    cmp     w5, #12
    mov     w9, #1
    csel    w27, w9, w27, lt

.Larc_loop:
    cmp     w24, w25
    bgt     .Larc_done
    add     w0, w24, #90                // cos(d) = sin(d+90)
    bl      ui_sin1024
    mul     w0, w0, w22
    asr     w0, w0, #10
    add     w0, w20, w0                 // px
    fmov    s16, w0

    mov     w0, w24
    bl      ui_sin1024
    mul     w0, w0, w22
    asr     w1, w0, #10
    add     w1, w21, w1                 // py

    fmov    w0, s16
    mov     w2, w23
    mov     w3, w26
    bl      ui_circle

    add     w24, w24, w27
    b       .Larc_loop

.Larc_done:
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size ui_ring_arc, .-ui_ring_arc

// ============================================================================
// ui_hit_add(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=actionId)
// Registers an interactive hit-box during render.
// ============================================================================
.global ui_hit_add
.type ui_hit_add, %function
ui_hit_add:
    ldr     w9, [x19, #28]              // hitCount
    cmp     w9, #40
    bge     .Lha_ret
    ldr     x10, [x19, #32]             // hitTable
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
// Internal UTF-8 decoder: decode_utf8(x0=ptr) -> w0=glyphIdx(0..111), x1=nextPtr
// Maps ASCII 0x20..0x7E -> 0..94, French/UI symbols -> 95..111.
// ============================================================================
.type .Lutf8_next, %function
.Lutf8_next:
    ldrb    w2, [x0], #1
    cbz     w2, .Lu8_end
    cmp     w2, #0x80
    blo     .Lu8_ascii

    // 2-byte UTF-8 (0xC0..0xDF)
    cmp     w2, #0xE0
    blo     .Lu8_2b
    // 3-byte UTF-8 (0xE0..0xEF)
    cmp     w2, #0xF0
    blo     .Lu8_3b
    // 4-byte emoji -> skip 3 bytes, return space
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
    // codepoint = ((w2 & 0x1F) << 6) | (w3 & 0x3F)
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
    // Compact table scan (uses x9..x11 only so caller w5/align is preserved!)
    adrp    x9, .Lutf8_tbl
    add     x9, x9, :lo12:.Lutf8_tbl
.Lu8_tbl_loop:
    ldrh    w10, [x9], #2
    cbz     w10, .Lu8_sp
    ldrh    w11, [x9], #2
    cmp     w4, w10
    bne     .Lu8_tbl_loop
    cmp     w11, #255                   // special: ignore variation selector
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
// ui_text(x19=ctx, w0=x, w1=y, x2=utf8_str, w3=color, w4=scale, w5=align)
// align: 0=left, 1=center, 2=right. scale=2..4 (bit 4 of scale = bold +1px).
// ============================================================================
.global ui_text
.type ui_text, %function
ui_text:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]
    stp     x22, x23, [sp, #32]
    stp     x24, x25, [sp, #48]
    stp     x26, x27, [sp, #64]

    cbz     x2, .Ltxt_done
    mov     w20, w0                     // x
    mov     w21, w1                     // y
    mov     x22, x2                     // str
    mov     w23, w3                     // color
    and     w24, w4, #7                 // scale (1..4)
    cmp     w24, #1
    mov     w9, #2
    csel    w24, w9, w24, lt
    ubfx    w25, w4, #4, #1             // bold flag (bit 4 = 0x10)
    mov     w9, #6
    mul     w26, w24, w9                // char advance = 6 * scale
    cbz     w25, .Ltxt_adv_ok
    // Keep compact advance even for bold (still 6*scale, stroke is scale+1 on 5px cell!)
.Ltxt_adv_ok:
    // Quick vertical clip check (y + 8*scale <= clipTop || y >= clipBot)
    ldr     w9, [x19, #20]
    add     w10, w21, w24, lsl #3
    cmp     w10, w9
    ble     .Ltxt_done
    ldr     w9, [x19, #24]
    cmp     w21, w9
    bge     .Ltxt_done

    // If center or right align, count UTF-8 glyphs first
    cbz     w5, .Ltxt_draw
    mov     x0, x22
    mov     w27, #0
.Ltxt_cnt:
    bl      .Lutf8_next
    cmp     w0, #0
    blt     .Ltxt_cnt_done
    add     w27, w27, #1
    mov     x0, x1
    b       .Ltxt_cnt
.Ltxt_cnt_done:
    mul     w9, w27, w26
    cmp     w5, #1
    beq     .Ltxt_ctr
    sub     w20, w20, w9                // right align
    b       .Ltxt_draw
.Ltxt_ctr:
    sub     w20, w20, w9, lsr #1        // center align

.Ltxt_draw:
    adrp    x27, .Lfont_5x7
    add     x27, x27, :lo12:.Lfont_5x7

.Ltxt_ch:
    mov     x0, x22
    bl      .Lutf8_next
    cmp     w0, #0
    blt     .Ltxt_done
    mov     x22, x1
    cbz     w0, .Ltxt_next_ch           // space

    // Glyph pointer = font + idx * 8
    add     x9, x27, x0, lsl #3
    fmov    d16, x9                     // save glyph ptr across ui_fill_rect
    mov     w10, #0                     // row 0..7
    fmov    s17, w10
.Ltxt_row:
    fmov    w10, s17
    cmp     w10, #8
    bge     .Ltxt_next_ch
    fmov    x9, d16
    ldrb    w11, [x9, x10]              // row bits (bit5..bit1)
    cbz     w11, .Ltxt_row_next
    fmov    s18, w11
    mov     w12, #0                     // col 0..4
    fmov    s19, w12
.Ltxt_col:
    fmov    w12, s19
    cmp     w12, #5
    bge     .Ltxt_row_next
    fmov    w11, s18
    mov     w13, #5
    sub     w13, w13, w12               // bitpos = 5 - col
    lsr     w14, w11, w13
    tst     w14, #1
    beq     .Ltxt_col_next

    // Draw scaled pixel block at (x + col*scale, y + row*scale, scale+bold, scale)
    fmov    w10, s17
    mul     w0, w12, w24
    add     w0, w20, w0
    mul     w1, w10, w24
    add     w1, w21, w1
    add     w2, w24, w25                // w = scale + bold
    mov     w3, w24                     // h = scale
    mov     w4, w23
    bl      ui_fill_rect

.Ltxt_col_next:
    fmov    w12, s19
    add     w12, w12, #1
    fmov    s19, w12
    b       .Ltxt_col

.Ltxt_row_next:
    fmov    w10, s17
    add     w10, w10, #1
    fmov    s17, w10
    b       .Ltxt_row

.Ltxt_next_ch:
    add     w20, w20, w26
    ldr     w9, [x19, #8]
    cmp     w20, w9
    bge     .Ltxt_done
    b       .Ltxt_ch

.Ltxt_done:
    ldp     x26, x27, [sp, #64]
    ldp     x24, x25, [sp, #48]
    ldp     x22, x23, [sp, #32]
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size ui_text, .-ui_text

// ============================================================================
// Pure-ASM String & Fixed-Point Formatters (zero libc!)
//   fmt_str(x0=dst, x1=src) -> x0=endPtr (null-terminated)
//   fmt_int(x0=dst, x1=signedVal, w2=forcePlus) -> x0=endPtr
//   fmt_dec(x0=dst, x1=scaledVal, w2=fracDigits(1..3), w3=forcePlus) -> x0=endPtr
// ============================================================================
.global fmt_str
.type fmt_str, %function
fmt_str:
    cbz     x1, .Lfs_end
.Lfs_loop:
    ldrb    w9, [x1], #1
    cbz     w9, .Lfs_end
    strb    w9, [x0], #1
    b       .Lfs_loop
.Lfs_end:
    strb    wzr, [x0]
    ret
.size fmt_str, .-fmt_str

.global fmt_int
.type fmt_int, %function
fmt_int:
    cmp     x1, #0
    bge     .Lfi_pos
    mov     w9, #'-'
    strb    w9, [x0], #1
    neg     x1, x1
    b       .Lfi_conv
.Lfi_pos:
    cbz     w2, .Lfi_conv
    mov     w9, #'+'
    strb    w9, [x0], #1
.Lfi_conv:
    sub     sp, sp, #32
    add     x10, sp, #31
    mov     x11, #10
    mov     w12, #0
.Lfi_dig:
    udiv    x13, x1, x11
    msub    x14, x13, x11, x1
    add     w14, w14, #'0'
    strb    w14, [x10, #-1]!
    add     w12, w12, #1
    mov     x1, x13
    cbnz    x1, .Lfi_dig
.Lfi_copy:
    ldrb    w9, [x10], #1
    strb    w9, [x0], #1
    subs    w12, w12, #1
    bne     .Lfi_copy
    strb    wzr, [x0]
    add     sp, sp, #32
    ret
.size fmt_int, .-fmt_int

.global fmt_dec
.type fmt_dec, %function
fmt_dec:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]

    cmp     x1, #0
    bge     .Lfd_pos
    mov     w9, #'-'
    strb    w9, [x0], #1
    neg     x1, x1
    b       .Lfd_div
.Lfd_pos:
    cbz     w3, .Lfd_div
    mov     w9, #'+'
    strb    w9, [x0], #1
.Lfd_div:
    mov     x20, #10
    cmp     w2, #2
    bne     .Lfd_chk3
    mov     x20, #100
    b       .Lfd_go
.Lfd_chk3:
    cmp     w2, #3
    bne     .Lfd_go
    mov     x20, #1000
.Lfd_go:
    udiv    x9, x1, x20                 // int part
    msub    x21, x9, x20, x1            // frac part
    fmov    s16, w2                     // fracDigits
    mov     x1, x9
    mov     w2, #0
    bl      fmt_int
    mov     w9, #'.'
    strb    w9, [x0], #1
    fmov    w2, s16
    cmp     w2, #3
    bne     .Lfd_f2
    cmp     x21, #100
    bge     .Lfd_f2
    mov     w9, #'0'
    strb    w9, [x0], #1
.Lfd_f2:
    cmp     w2, #2
    blt     .Lfd_f1
    cmp     x21, #10
    bge     .Lfd_f1
    mov     w9, #'0'
    strb    w9, [x0], #1
.Lfd_f1:
    mov     x1, x21
    mov     w2, #0
    bl      fmt_int

    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret
.size fmt_dec, .-fmt_dec

// ============================================================================
// READ-ONLY DATA: Quarter-Sine Table (0..90 deg * 1024) + Crisp 5x7 Font
// ============================================================================
.section .rodata
.align 2
.Lutf8_tbl:
    .hword 0x00E9, 95,  0x00C9, 112, 0x00E8, 96,  0x00C8, 113
    .hword 0x00EA, 97,  0x00E0, 98,  0x00E2, 98,  0x00E7, 99
    .hword 0x00B0, 100, 0x03A9, 101, 0x03B7, 102, 0x2022, 103
    .hword 0x26A0, 104, 0x26A1, 105, 0x2192, 106, 0x00D7, 107
    .hword 0x2699, 108, 0x21BB, 109, 0x2026, 110, 0x0394, 111
    .hword 0x2014, 13,  0x2212, 13,  0x00EE, 73,  0x00F4, 79
    .hword 0x00FB, 85,  0x00AB, 28,  0x00BB, 30,  0xFE0F, 255
    .hword 0, 0

.Lsin_tbl:
    .hword    0,  18,  36,  54,  71,  89, 107, 125, 143, 160
    .hword  178, 195, 213, 230, 248, 265, 282, 299, 316, 333
    .hword  350, 367, 384, 400, 416, 433, 449, 465, 481, 496
    .hword  512, 527, 543, 558, 573, 587, 602, 616, 630, 644
    .hword  658, 672, 685, 698, 711, 724, 737, 749, 761, 773
    .hword  784, 796, 807, 818, 828, 839, 849, 859, 868, 878
    .hword  887, 896, 904, 912, 920, 928, 935, 943, 949, 956
    .hword  962, 968, 974, 979, 984, 989, 994, 998,1002,1005
    .hword 1008,1011,1014,1016,1018,1020,1022,1023,1023,1024,1024

// Crisp 5x7 Bitmap Font (bits 5..1 = cols 0..4, 8 bytes/glyph, 112 glyphs = 896 bytes!)
.align 3
.Lfont_5x7:
    // 0x20 ' ' .. 0x2F '/'
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // ' '
    .byte 0x08,0x08,0x08,0x08,0x08,0x00,0x08,0x00 // '!'
    .byte 0x14,0x14,0x14,0x00,0x00,0x00,0x00,0x00 // '"'
    .byte 0x14,0x14,0x3E,0x14,0x3E,0x14,0x14,0x00 // '#'
    .byte 0x08,0x1E,0x28,0x1C,0x0A,0x3C,0x08,0x00 // '$'
    .byte 0x32,0x34,0x08,0x08,0x10,0x26,0x26,0x00 // '%'
    .byte 0x18,0x24,0x18,0x14,0x2A,0x24,0x1A,0x00 // '&'
    .byte 0x08,0x08,0x10,0x00,0x00,0x00,0x00,0x00 // '''
    .byte 0x04,0x08,0x10,0x10,0x10,0x08,0x04,0x00 // '('
    .byte 0x10,0x08,0x04,0x04,0x04,0x08,0x10,0x00 // ')'
    .byte 0x00,0x08,0x2A,0x1C,0x2A,0x08,0x00,0x00 // '*'
    .byte 0x00,0x08,0x08,0x3E,0x08,0x08,0x00,0x00 // '+'
    .byte 0x00,0x00,0x00,0x00,0x00,0x08,0x08,0x10 // ','
    .byte 0x00,0x00,0x00,0x3E,0x00,0x00,0x00,0x00 // '-'
    .byte 0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00 // '.'
    .byte 0x02,0x04,0x04,0x08,0x10,0x10,0x20,0x00 // '/'
    // 0x30 '0' .. 0x3F '?'
    .byte 0x1C,0x22,0x26,0x2A,0x32,0x22,0x1C,0x00 // '0'
    .byte 0x08,0x18,0x08,0x08,0x08,0x08,0x1C,0x00 // '1'
    .byte 0x1C,0x22,0x02,0x0C,0x10,0x20,0x3E,0x00 // '2'
    .byte 0x1C,0x22,0x02,0x0C,0x02,0x22,0x1C,0x00 // '3'
    .byte 0x04,0x0C,0x14,0x24,0x3E,0x04,0x04,0x00 // '4'
    .byte 0x3E,0x20,0x3C,0x02,0x02,0x22,0x1C,0x00 // '5'
    .byte 0x0E,0x10,0x20,0x3C,0x22,0x22,0x1C,0x00 // '6'
    .byte 0x3E,0x02,0x04,0x08,0x10,0x10,0x10,0x00 // '7'
    .byte 0x1C,0x22,0x22,0x1C,0x22,0x22,0x1C,0x00 // '8'
    .byte 0x1C,0x22,0x22,0x1E,0x02,0x04,0x18,0x00 // '9'
    .byte 0x00,0x08,0x08,0x00,0x08,0x08,0x00,0x00 // ':'
    .byte 0x00,0x08,0x08,0x00,0x08,0x08,0x10,0x00 // ';'
    .byte 0x04,0x08,0x10,0x20,0x10,0x08,0x04,0x00 // '<'
    .byte 0x00,0x00,0x3E,0x00,0x3E,0x00,0x00,0x00 // '='
    .byte 0x10,0x08,0x04,0x02,0x04,0x08,0x10,0x00 // '>'
    .byte 0x1C,0x22,0x02,0x0C,0x08,0x00,0x08,0x00 // '?'
    // 0x40 '@' .. 0x4F 'O'
    .byte 0x1C,0x22,0x2E,0x2A,0x2E,0x20,0x1C,0x00 // '@'
    .byte 0x1C,0x22,0x22,0x3E,0x22,0x22,0x22,0x00 // 'A'
    .byte 0x3C,0x22,0x22,0x3C,0x22,0x22,0x3C,0x00 // 'B'
    .byte 0x1C,0x22,0x20,0x20,0x20,0x22,0x1C,0x00 // 'C'
    .byte 0x38,0x24,0x22,0x22,0x22,0x24,0x38,0x00 // 'D'
    .byte 0x3E,0x20,0x20,0x3C,0x20,0x20,0x3E,0x00 // 'E'
    .byte 0x3E,0x20,0x20,0x3C,0x20,0x20,0x20,0x00 // 'F'
    .byte 0x1C,0x22,0x20,0x2E,0x22,0x22,0x1E,0x00 // 'G'
    .byte 0x22,0x22,0x22,0x3E,0x22,0x22,0x22,0x00 // 'H'
    .byte 0x1C,0x08,0x08,0x08,0x08,0x08,0x1C,0x00 // 'I'
    .byte 0x0E,0x04,0x04,0x04,0x24,0x24,0x18,0x00 // 'J'
    .byte 0x22,0x24,0x28,0x30,0x28,0x24,0x22,0x00 // 'K'
    .byte 0x20,0x20,0x20,0x20,0x20,0x20,0x3E,0x00 // 'L'
    .byte 0x22,0x36,0x2A,0x2A,0x22,0x22,0x22,0x00 // 'M'
    .byte 0x22,0x32,0x2A,0x26,0x22,0x22,0x22,0x00 // 'N'
    .byte 0x1C,0x22,0x22,0x22,0x22,0x22,0x1C,0x00 // 'O'
    // 0x50 'P' .. 0x5F '_'
    .byte 0x3C,0x22,0x22,0x3C,0x20,0x20,0x20,0x00 // 'P'
    .byte 0x1C,0x22,0x22,0x22,0x2A,0x24,0x1A,0x00 // 'Q'
    .byte 0x3C,0x22,0x22,0x3C,0x28,0x24,0x22,0x00 // 'R'
    .byte 0x1E,0x20,0x20,0x1C,0x02,0x02,0x3C,0x00 // 'S'
    .byte 0x3E,0x08,0x08,0x08,0x08,0x08,0x08,0x00 // 'T'
    .byte 0x22,0x22,0x22,0x22,0x22,0x22,0x1C,0x00 // 'U'
    .byte 0x22,0x22,0x22,0x22,0x14,0x14,0x08,0x00 // 'V'
    .byte 0x22,0x22,0x22,0x2A,0x2A,0x36,0x22,0x00 // 'W'
    .byte 0x22,0x22,0x14,0x08,0x14,0x22,0x22,0x00 // 'X'
    .byte 0x22,0x22,0x14,0x08,0x08,0x08,0x08,0x00 // 'Y'
    .byte 0x3E,0x02,0x04,0x08,0x10,0x20,0x3E,0x00 // 'Z'
    .byte 0x1C,0x10,0x10,0x10,0x10,0x10,0x1C,0x00 // '['
    .byte 0x20,0x10,0x10,0x08,0x04,0x04,0x02,0x00 // '\'
    .byte 0x1C,0x04,0x04,0x04,0x04,0x04,0x1C,0x00 // ']'
    .byte 0x08,0x14,0x22,0x00,0x00,0x00,0x00,0x00 // '^'
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x3E,0x00 // '_'
    // 0x60 '`' .. 0x6F 'o'
    .byte 0x10,0x08,0x04,0x00,0x00,0x00,0x00,0x00 // '`'
    .byte 0x00,0x00,0x1C,0x02,0x1E,0x22,0x1E,0x00 // 'a'
    .byte 0x20,0x20,0x3C,0x22,0x22,0x22,0x3C,0x00 // 'b'
    .byte 0x00,0x00,0x1C,0x22,0x20,0x22,0x1C,0x00 // 'c'
    .byte 0x02,0x02,0x1E,0x22,0x22,0x22,0x1E,0x00 // 'd'
    .byte 0x00,0x00,0x1C,0x22,0x3E,0x20,0x1C,0x00 // 'e'
    .byte 0x0C,0x10,0x38,0x10,0x10,0x10,0x10,0x00 // 'f'
    .byte 0x00,0x00,0x1E,0x22,0x22,0x1E,0x02,0x1C // 'g'
    .byte 0x20,0x20,0x3C,0x22,0x22,0x22,0x22,0x00 // 'h'
    .byte 0x08,0x00,0x18,0x08,0x08,0x08,0x1C,0x00 // 'i'
    .byte 0x04,0x00,0x0C,0x04,0x04,0x04,0x24,0x18 // 'j'
    .byte 0x20,0x20,0x24,0x28,0x30,0x28,0x24,0x00 // 'k'
    .byte 0x18,0x08,0x08,0x08,0x08,0x08,0x1C,0x00 // 'l'
    .byte 0x00,0x00,0x36,0x2A,0x2A,0x2A,0x22,0x00 // 'm'
    .byte 0x00,0x00,0x3C,0x22,0x22,0x22,0x22,0x00 // 'n'
    .byte 0x00,0x00,0x1C,0x22,0x22,0x22,0x1C,0x00 // 'o'
    // 0x70 'p' .. 0x7E '~'
    .byte 0x00,0x00,0x3C,0x22,0x22,0x3C,0x20,0x20 // 'p'
    .byte 0x00,0x00,0x1E,0x22,0x22,0x1E,0x02,0x02 // 'q'
    .byte 0x00,0x00,0x2C,0x32,0x20,0x20,0x20,0x00 // 'r'
    .byte 0x00,0x00,0x1E,0x20,0x1C,0x02,0x3C,0x00 // 's'
    .byte 0x10,0x10,0x38,0x10,0x10,0x12,0x0C,0x00 // 't'
    .byte 0x00,0x00,0x22,0x22,0x22,0x26,0x1A,0x00 // 'u'
    .byte 0x00,0x00,0x22,0x22,0x22,0x14,0x08,0x00 // 'v'
    .byte 0x00,0x00,0x22,0x22,0x2A,0x2A,0x14,0x00 // 'w'
    .byte 0x00,0x00,0x22,0x14,0x08,0x14,0x22,0x00 // 'x'
    .byte 0x00,0x00,0x22,0x22,0x1E,0x02,0x04,0x18 // 'y'
    .byte 0x00,0x00,0x3E,0x04,0x08,0x10,0x3E,0x00 // 'z'
    .byte 0x06,0x08,0x08,0x10,0x08,0x08,0x06,0x00 // '{'
    .byte 0x08,0x08,0x08,0x08,0x08,0x08,0x08,0x00 // '|'
    .byte 0x18,0x04,0x04,0x02,0x04,0x04,0x18,0x00 // '}'
    .byte 0x00,0x00,0x12,0x2A,0x24,0x00,0x00,0x00 // '~'
    // Custom glyphs 95..111 (French accents + telemetry symbols!)
    .byte 0x04,0x08,0x1C,0x22,0x3E,0x20,0x1C,0x00 // 95: é
    .byte 0x10,0x08,0x1C,0x22,0x3E,0x20,0x1C,0x00 // 96: è
    .byte 0x08,0x14,0x1C,0x22,0x3E,0x20,0x1C,0x00 // 97: ê
    .byte 0x10,0x08,0x1C,0x02,0x1E,0x22,0x1E,0x00 // 98: à
    .byte 0x00,0x1C,0x20,0x20,0x1C,0x08,0x18,0x00 // 99: ç
    .byte 0x18,0x24,0x24,0x18,0x00,0x00,0x00,0x00 // 100: °
    .byte 0x1C,0x22,0x22,0x22,0x14,0x14,0x36,0x00 // 101: Ω
    .byte 0x00,0x2C,0x32,0x22,0x22,0x22,0x02,0x02 // 102: η
    .byte 0x00,0x00,0x0C,0x1E,0x1E,0x0C,0x00,0x00 // 103: •
    .byte 0x08,0x14,0x14,0x2A,0x2A,0x22,0x3E,0x00 // 104: ⚠
    .byte 0x06,0x0C,0x18,0x3E,0x0C,0x18,0x30,0x00 // 105: ⚡
    .byte 0x00,0x04,0x02,0x3E,0x02,0x04,0x00,0x00 // 106: →
    .byte 0x00,0x22,0x14,0x08,0x14,0x22,0x00,0x00 // 107: ×
    .byte 0x08,0x2A,0x1C,0x36,0x1C,0x2A,0x08,0x00 // 108: ⚙
    .byte 0x0E,0x12,0x20,0x20,0x22,0x14,0x0C,0x00 // 109: ↻
    .byte 0x00,0x00,0x00,0x00,0x00,0x2A,0x00,0x00 // 110: …
    .byte 0x08,0x08,0x14,0x14,0x22,0x22,0x3E,0x00 // 111: Δ
    .byte 0x04,0x08,0x3E,0x20,0x3C,0x20,0x3E,0x00 // 112: É
    .byte 0x10,0x08,0x3E,0x20,0x3C,0x20,0x3E,0x00 // 113: È

.section .note.GNU-stack,"",%progbits
