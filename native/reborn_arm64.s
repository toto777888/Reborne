// Reborne Power Monitor — Pure AArch64 Assembly Native Core (arm64-v8a)
// Zero libc dependencies, direct Linux syscalls (svc #0), hardware FP SIMD, 16KB page aligned.
// Exports:
//   Java_com_reborn_power_NativeCore_nativeGetArchId
//   Java_com_reborn_power_NativeCore_nativeReadSysfsLong
//   Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct
//   Java_com_reborn_power_NativeCore_nativePackHistory24
//   Java_com_reborn_power_NativeCore_nativeComputeFlowPts
//   Java_com_reborn_power_NativeCore_nativeComputeTelemetry

.text
.align 4

// ============================================================================
// Internal helper: read_sysfs_path(x0=const char* path) -> x0=signed long (MIN_VALUE on err)
// Direct Linux syscalls: openat(56), read(63), close(57). Zero heap allocation.
// ============================================================================
.type .Lread_path_long, %function
.Lread_path_long:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    sub     sp, sp, #80                 // [sp+0..63]: read buffer

    // fd = openat(AT_FDCWD=-100, path, O_RDONLY=0, 0)
    mov     x1, x0
    mov     x0, #-100
    mov     x2, #0
    mov     x3, #0
    mov     x8, #56
    svc     #0
    cmp     x0, #0
    blt     .Lrpl_fail
    mov     x19, x0                     // fd

    // n = read(fd, sp, 63)
    mov     x0, x19
    mov     x1, sp
    mov     x2, #63
    mov     x8, #63
    svc     #0
    mov     x20, x0                     // bytes read

    // close(fd)
    mov     x0, x19
    mov     x8, #57
    svc     #0

    cmp     x20, #0
    ble     .Lrpl_fail

    mov     x1, sp
    add     x2, x1, x20
.Lrpl_ws:
    cmp     x1, x2
    bge     .Lrpl_fail
    ldrb    w3, [x1]
    cmp     w3, #' '
    beq     .Lrpl_wsn
    cmp     w3, #'\t'
    beq     .Lrpl_wsn
    cmp     w3, #'\n'
    beq     .Lrpl_wsn
    cmp     w3, #'\r'
    bne     .Lrpl_sign
.Lrpl_wsn:
    add     x1, x1, #1
    b       .Lrpl_ws

.Lrpl_sign:
    mov     x4, #0
    cmp     w3, #'-'
    bne     .Lrpl_plus
    mov     x4, #1
    add     x1, x1, #1
    b       .Lrpl_dig
.Lrpl_plus:
    cmp     w3, #'+'
    bne     .Lrpl_dig
    add     x1, x1, #1

.Lrpl_dig:
    mov     x0, #0
    mov     x5, #0
    mov     x6, #10
.Lrpl_loop:
    cmp     x1, x2
    bge     .Lrpl_done
    ldrb    w3, [x1], #1
    sub     w3, w3, #'0'
    cmp     w3, #9
    bhi     .Lrpl_done
    mul     x0, x0, x6
    add     x0, x0, w3, uxtw
    add     x5, x5, #1
    b       .Lrpl_loop

.Lrpl_done:
    cbz     x5, .Lrpl_fail
    cbz     x4, .Lrpl_ok
    neg     x0, x0
.Lrpl_ok:
    add     sp, sp, #80
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

.Lrpl_fail:
    mov     x0, #1
    lsl     x0, x0, #63
    add     sp, sp, #80
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

// ============================================================================
// 1. int nativeGetArchId() -> 1 (ARM64-ASM)
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeGetArchId
.type Java_com_reborn_power_NativeCore_nativeGetArchId, %function
Java_com_reborn_power_NativeCore_nativeGetArchId:
    mov     w0, #1
    ret
.size Java_com_reborn_power_NativeCore_nativeGetArchId, .-Java_com_reborn_power_NativeCore_nativeGetArchId

// ============================================================================
// 2. long nativeReadSysfsLong(byte[] path)
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeReadSysfsLong
.type Java_com_reborn_power_NativeCore_nativeReadSysfsLong, %function
Java_com_reborn_power_NativeCore_nativeReadSysfsLong:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    sub     sp, sp, #272                // [sp+0..255]: path buf

    cbz     x2, .Lrsl_fail
    mov     x19, x0                     // env
    mov     x20, x2                     // byte[]

    ldr     x9, [x19]
    ldr     x9, [x9, #1368]             // GetArrayLength
    mov     x0, x19
    mov     x1, x20
    blr     x9
    cmp     w0, #0
    ble     .Lrsl_fail
    cmp     w0, #255
    bgt     .Lrsl_fail
    mov     w10, w0
    str     w10, [sp, #260]

    ldr     x9, [x19]
    ldr     x9, [x9, #1600]             // GetByteArrayRegion
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w3, w10
    mov     x4, sp
    blr     x9

    ldr     w10, [sp, #260]
    strb    wzr, [sp, x10]
    mov     x0, sp
    bl      .Lread_path_long
    add     sp, sp, #272
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret

.Lrsl_fail:
    mov     x0, #1
    lsl     x0, x0, #63
    add     sp, sp, #272
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret
.size Java_com_reborn_power_NativeCore_nativeReadSysfsLong, .-Java_com_reborn_power_NativeCore_nativeReadSysfsLong

// ============================================================================
// 3. int nativeReadCpuLoadPct(int coreCount, long[] maxFreqs)
// Reads ALL CPU cores' scaling_cur_freq in ONE zero-alloc ASM loop via svc #0.
// Returns dynamic frequency load (0..100), or -1 if unreadable.
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct
.type Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct, %function
Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]
    sub     sp, sp, #208                // [sp+0..127]: maxFreqs[16], [sp+128..195]: path buf

    cbz     x3, .Lcpu_fail
    cmp     w2, #1
    blt     .Lcpu_fail
    cmp     w2, #16
    mov     w10, #16
    csel    w21, w10, w2, gt            // w21 = clamped coreCount (1..16)
    mov     x19, x0                     // env
    mov     x20, x3                     // maxFreqs[]

    // Copy maxFreqs onto stack
    ldr     x9, [x19]
    ldr     x9, [x9, #1632]             // GetLongArrayRegion
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w3, w21
    mov     x4, sp
    blr     x9

    // Copy template "/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq\0" to [sp+128]
    adr     x0, .Lcpu_path_prefix
    add     x1, sp, #128
.Lcopy_pfx:
    ldrb    w2, [x0], #1
    strb    w2, [x1], #1
    cbnz    w2, .Lcopy_pfx

    mov     x22, #0                     // core idx (0..9 fast path, 10..15 supported)
    mov     x23, #0                     // sum of (ratio_0_100)^2
    mov     x24, #0                     // valid cores count

.Lcpu_loop:
    cmp     w22, w21
    bge     .Lcpu_done

    // Build path at [sp+128]: prefix is "/sys/devices/system/cpu/cpu" (27 bytes)
    add     x1, sp, #(128 + 27)
    cmp     w22, #10
    blt     .Lcpu_1dig
    mov     w2, #'1'
    strb    w2, [x1], #1
    sub     w2, w22, #10
    add     w2, w2, #'0'
    strb    w2, [x1], #1
    b       .Lcpu_sfx
.Lcpu_1dig:
    add     w2, w22, #'0'
    strb    w2, [x1], #1
.Lcpu_sfx:
    adr     x0, .Lcpu_path_suffix
.Lcopy_sfx:
    ldrb    w2, [x0], #1
    strb    w2, [x1], #1
    cbnz    w2, .Lcopy_sfx

    add     x0, sp, #128
    bl      .Lread_path_long
    cmp     x0, #0
    ble     .Lcpu_next

    ldr     x1, [sp, x22, lsl #3]       // maxFreqKhz
    cmp     x1, #1000
    blt     .Lcpu_next
    mov     x2, #100
    mul     x0, x0, x2
    sdiv    x0, x0, x1                  // pct 0..100
    cmp     x0, #100
    csel    x0, x2, x0, gt
    mul     x0, x0, x0                  // dynamic power ~ f^2 (0..10000)
    add     x23, x23, x0
    add     x24, x24, #1

.Lcpu_next:
    add     x22, x22, #1
    b       .Lcpu_loop

.Lcpu_done:
    cbz     x24, .Lcpu_fail
    sdiv    x0, x23, x24                // avg(pct^2) in 0..10000
    // Integer sqrt via hardware fsqrt (exact & 1 cycle!)
    ucvtf   d0, x0
    fsqrt   d0, d0
    fcvtnu  w0, d0
    cmp     w0, #100
    mov     w1, #100
    csel    w0, w1, w0, gt
    b       .Lcpu_exit

.Lcpu_fail:
    mov     w0, #-1
.Lcpu_exit:
    add     sp, sp, #208
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret

.Lcpu_path_prefix:
    .asciz "/sys/devices/system/cpu/cpu"
.Lcpu_path_suffix:
    .asciz "/cpufreq/scaling_cur_freq"
.align 4
.size Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct, .-Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct

// ============================================================================
// 4. void nativePackHistory24(long[] f13, byte[] out24)
// Packs 13 primitive fields into exact 24-byte little-endian ring-buffer record.
// f[0]=tsSec, f[1]=pInCenti, f[2]=pBatCenti, f[3]=pSysCenti, f[4]=pScr, f[5]=pCpu,
// f[6]=pMod, f[7]=pWbt, f[8]=pOth, f[9]=soc, f[10]=tempHalf, f[11]=eff, f[12]=flags
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativePackHistory24
.type Java_com_reborn_power_NativeCore_nativePackHistory24, %function
Java_com_reborn_power_NativeCore_nativePackHistory24:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    sub     sp, sp, #144                // [sp+0..103]: f[13], [sp+112..135]: out[24]

    cbz     x2, .Lpack_ret
    cbz     x3, .Lpack_ret
    mov     x19, x0
    mov     x20, x2
    mov     x21, x3

    ldr     x9, [x19]
    ldr     x9, [x9, #1632]             // GetLongArrayRegion
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w3, #13
    mov     x4, sp
    blr     x9

    add     x4, sp, #112
    ldr     w0, [sp, #0]                // tsSec
    str     w0, [x4, #0]
    ldr     w0, [sp, #8]                // pInCenti
    strh    w0, [x4, #4]
    ldr     w0, [sp, #16]               // pBatCenti
    strh    w0, [x4, #6]
    ldr     w0, [sp, #24]               // pSysCenti
    strh    w0, [x4, #8]
    ldr     w0, [sp, #32]               // pScr
    strh    w0, [x4, #10]
    ldr     w0, [sp, #40]               // pCpu
    strh    w0, [x4, #12]
    ldr     w0, [sp, #48]               // pMod
    strh    w0, [x4, #14]
    ldr     w0, [sp, #56]               // pWbt
    strh    w0, [x4, #16]
    ldr     w0, [sp, #64]               // pOth
    strh    w0, [x4, #18]
    ldr     w0, [sp, #72]               // soc
    strb    w0, [x4, #20]
    ldr     w0, [sp, #80]               // tempHalf
    strb    w0, [x4, #21]
    ldr     w0, [sp, #88]               // eff
    strb    w0, [x4, #22]
    ldr     w0, [sp, #96]               // flags
    strb    w0, [x4, #23]

    // (*env)->SetByteArrayRegion(env, out24, 0, 24, x4) -> vtable idx 208 -> offset 1664!
    // Wait: verify idx! GetByteArrayRegion=200 (1600), SetByteArrayRegion=208 (1664)!
    ldr     x9, [x19]
    ldr     x9, [x9, #1664]
    mov     x0, x19
    mov     x1, x21
    mov     w2, #0
    mov     w3, #24
    add     x4, sp, #112
    blr     x9

.Lpack_ret:
    add     sp, sp, #144
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size Java_com_reborn_power_NativeCore_nativePackHistory24, .-Java_com_reborn_power_NativeCore_nativePackHistory24

// ============================================================================
// 5. void nativeComputeFlowPts(float x1, float y1, float x2, float y2, float phase, int rev, int count, float[] outPts)
// Hardware FP AArch64 Cubic Bezier particle coordinates scaled to dynamic count (1..6).
// Args: x0=env, x1=cls, s0=x1, s1=y1, s2=x2, s3=y2, s4=phase, w2=rev, w3=count, x4=outPts
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeComputeFlowPts
.type Java_com_reborn_power_NativeCore_nativeComputeFlowPts, %function
Java_com_reborn_power_NativeCore_nativeComputeFlowPts:
    stp     x29, x30, [sp, #-112]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     d8, d9, [sp, #48]
    stp     d10, d11, [sp, #64]
    stp     d12, d13, [sp, #80]
    stp     d14, d15, [sp, #96]
    sub     sp, sp, #64                 // [sp+0..47]: float out[12]

    cbz     x4, .Lflow_ret
    cmp     w3, #1
    blt     .Lflow_ret
    cmp     w3, #6
    mov     w10, #6
    csel    w21, w10, w3, gt            // w21 = clamped count (1..6)
    mov     x19, x0
    mov     x20, x4

    fmov    s16, #0.5
    fadd    s5, s0, s2
    fmul    s5, s5, s16                 // s5 = mx
    fmov    s17, #1.0
    fmov    s18, #3.0
    scvtf   s19, w21
    fdiv    s19, s17, s19               // s19 = 1.0f / count

    mov     w4, #0                      // i = 0..count-1
    mov     x5, sp
.Lflow_loop:
    cmp     w4, w21
    bge     .Lflow_write
    scvtf   s6, w4
    fmadd   s6, s6, s19, s4             // t = phase + i/count
    fcmp    s6, s17
    blt     .Lflow_t_ok
    fsub    s6, s6, s17
.Lflow_t_ok:
    cbz     w2, .Lflow_no_rev
    tst     w2, #1
    beq     .Lflow_no_rev
    fsub    s6, s17, s6                 // t = 1 - t
.Lflow_no_rev:
    tst     w2, #2
    beq     .Lflow_bezier
    // Linear segment mode: px = x1 + (x2 - x1)*t, py = y1 + (y2 - y1)*t
    fsub    s7, s2, s0
    fmadd   s15, s7, s6, s0
    str     s15, [x5], #4
    fsub    s7, s3, s1
    fmadd   s14, s7, s6, s1
    str     s14, [x5], #4
    add     w4, w4, #1
    b       .Lflow_loop
.Lflow_bezier:
    fsub    s7, s17, s6                 // u = 1 - t
    fmul    s8, s7, s7                  // u^2
    fmul    s9, s6, s6                  // t^2
    fmul    s10, s8, s7                 // u^3
    fmul    s11, s9, s6                 // t^3
    fmul    s12, s18, s8
    fmul    s12, s12, s6                // 3*u^2*t
    fmul    s13, s18, s7
    fmul    s13, s13, s9                // 3*u*t^2

    fadd    s14, s12, s13
    fmul    s15, s10, s0
    fmadd   s15, s14, s5, s15
    fmadd   s15, s11, s2, s15
    str     s15, [x5], #4

    fadd    s14, s10, s12
    fadd    s15, s13, s11
    fmul    s14, s14, s1
    fmadd   s14, s15, s3, s14
    str     s14, [x5], #4

    add     w4, w4, #1
    b       .Lflow_loop

.Lflow_write:
    // SetFloatArrayRegion (offset 1704)
    ldr     x9, [x19]
    ldr     x9, [x9, #1704]
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    lsl     w3, w21, #1                 // count * 2 floats
    mov     x4, sp
    blr     x9

.Lflow_ret:
    add     sp, sp, #64
    ldp     d14, d15, [sp, #96]
    ldp     d12, d13, [sp, #80]
    ldp     d10, d11, [sp, #64]
    ldp     d8, d9, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #112
    ret
.size Java_com_reborn_power_NativeCore_nativeComputeFlowPts, .-Java_com_reborn_power_NativeCore_nativeComputeFlowPts

// ============================================================================
// Helper: mul_div_1e9(x0=uV, x1=uA) -> x0 = rounded mW (signed)
// ============================================================================
.type .Lmul_div_1e9, %function
.Lmul_div_1e9:
    mul     x9, x0, x1
    ldr     x10, =1000000000
    ldr     x11, =500000000
    cmp     x9, #0
    blt     .Lmd_neg
    add     x9, x9, x11
    sdiv    x0, x9, x10
    ret
.Lmd_neg:
    sub     x9, x9, x11
    sdiv    x0, x9, x10
    ret

// ============================================================================
// 6. int nativeComputeTelemetry(long[] in16, long[] out12)
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeComputeTelemetry
.type Java_com_reborn_power_NativeCore_nativeComputeTelemetry, %function
Java_com_reborn_power_NativeCore_nativeComputeTelemetry:
    stp     x29, x30, [sp, #-80]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]
    sub     sp, sp, #256

    cbz     x2, .Lcomp_err
    cbz     x3, .Lcomp_err
    mov     x19, x0
    mov     x20, x2
    mov     x21, x3

    ldr     x9, [x19]
    ldr     x9, [x9, #1632]             // GetLongArrayRegion
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w3, #16
    mov     x4, sp
    blr     x9

    // 1. pInMw
    ldr     x0, [sp, #0]
    ldr     x1, [sp, #8]
    bl      .Lmul_div_1e9
    cmp     x0, #0
    csel    x22, x0, xzr, gt
    str     x22, [sp, #128]

    // 2. pChgMw
    ldr     x0, [sp, #24]
    ldr     x1, [sp, #32]
    bl      .Lmul_div_1e9
    cmp     x0, #0
    csel    x23, x0, xzr, gt
    str     x23, [sp, #136]

    // 3. pBatMw
    ldr     x0, [sp, #40]
    ldr     x1, [sp, #48]
    bl      .Lmul_div_1e9
    mov     x24, x0
    str     x24, [sp, #144]

    // 4. pBatOutMw
    neg     x9, x24
    cmp     x24, #0
    csel    x25, x9, xzr, lt
    str     x25, [sp, #160]

    // 5. pSysMw, pLossMw, effPmic, effGlobal
    ldr     x26, [sp, #120]
    mov     x12, #-1
    mov     x13, #-1
    mov     x14, #-1
    mov     x15, x25

    tst     x26, #1
    beq     .Lstore_power_metrics

    cmp     x22, #100
    ble     .Lcheck_psys_plugged

    cmp     x24, #0
    csel    x9, x24, xzr, gt
    mov     x10, #1000
    mul     x9, x9, x10
    lsr     x11, x22, #1
    add     x9, x9, x11
    sdiv    x14, x9, x22
    cmp     x14, #1000
    csel    x14, x10, x14, gt

    cmp     x23, #0
    ble     .Lcheck_psys_plugged
    mul     x9, x23, x10
    add     x9, x9, x11
    sdiv    x13, x9, x22
    cmp     x13, #1000
    csel    x13, x10, x13, gt
    sub     x12, x22, x23
    cmp     x12, #0
    csel    x12, x12, xzr, gt

.Lcheck_psys_plugged:
    cmp     x23, #0
    ble     .Lpsys_no_buck
    sub     x15, x23, x24
    cmp     x15, #0
    csel    x15, x15, xzr, gt
    b       .Lstore_power_metrics

.Lpsys_no_buck:
    cmp     x22, #0
    ble     .Lstore_power_metrics
    mov     x9, #88
    mul     x9, x22, x9
    mov     x10, #100
    sdiv    x9, x9, x10
    sub     x15, x9, x24
    cmp     x15, #0
    csel    x15, x15, xzr, gt
    sub     x12, x22, x9

.Lstore_power_metrics:
    str     x15, [sp, #152]
    str     x12, [sp, #168]
    str     x13, [sp, #176]
    str     x14, [sp, #184]

    // 6. rInMohm
    mov     x12, #-1
    mov     x13, #0
    tst     x26, #2
    beq     .Lstore_rin

    ldr     x0, [sp, #0]
    ldr     x1, [sp, #8]
    ldr     x2, [sp, #16]
    ldr     x3, [sp, #72]
    ldr     x4, [sp, #80]
    ldr     x5, [sp, #88]

    cmp     x3, #0
    ble     .Lrin_try_prev_or_drop
    cmp     x4, #0
    ble     .Lrin_try_prev_or_drop
    sub     x6, x1, x4
    cmp     x6, #0
    cneg    x6, x6, lt
    ldr     x9, =40000
    cmp     x6, x9
    blt     .Lrin_try_prev_or_drop
    sub     x7, x0, x3
    cmp     x7, #0
    cneg    x7, x7, lt
    cbz     x7, .Lrin_try_prev_or_drop
    mov     x10, #1000
    mul     x7, x7, x10
    sdiv    x8, x7, x6
    cmp     x8, #10
    blt     .Lrin_try_prev_or_drop
    mov     x11, #5000
    cmp     x8, x11
    bgt     .Lrin_try_prev_or_drop
    cmp     x5, #0
    ble     .Lrin_dyn_fresh
    add     x9, x5, x5, lsl #1
    add     x8, x9, x8
    lsr     x8, x8, #2
.Lrin_dyn_fresh:
    mov     x12, x8
    mov     x13, #1
    b       .Lstore_rin

.Lrin_try_prev_or_drop:
    cmp     x5, #0
    ble     .Lrin_drop
    mov     x12, x5
    mov     x13, #1
    b       .Lstore_rin

.Lrin_drop:
    ldr     x9, =100000
    cmp     x1, x9
    blt     .Lstore_rin
    sub     x7, x2, x0
    mov     x9, #10000
    cmp     x7, x9
    blt     .Lstore_rin
    mov     x10, #1000
    mul     x7, x7, x10
    sdiv    x8, x7, x1
    cmp     x8, #5
    blt     .Lstore_rin
    mov     x11, #5000
    cmp     x8, x11
    bgt     .Lstore_rin
    mov     x12, x8
    mov     x13, #2

.Lstore_rin:
    str     x12, [sp, #192]
    str     x13, [sp, #200]

    // 7. rBatMohm
    mov     x12, #-1
    mov     x13, #0
    ldr     x0, [sp, #64]
    cmp     x0, #1000
    blt     .Lrbat_try_ocv
    add     x0, x0, #500
    mov     x10, #1000
    sdiv    x12, x0, x10
    mov     x13, #1
    b       .Lstore_rbat

.Lrbat_try_ocv:
    ldr     x0, [sp, #40]
    ldr     x1, [sp, #48]
    ldr     x2, [sp, #56]
    cmp     x2, #0
    ble     .Lrbat_try_dyn
    cmp     x1, #0
    cneg    x6, x1, lt
    ldr     x9, =80000
    cmp     x6, x9
    blt     .Lrbat_try_dyn
    sub     x7, x0, x2
    cmp     x7, #0
    cneg    x7, x7, lt
    mov     x10, #1000
    mul     x7, x7, x10
    sdiv    x8, x7, x6
    cmp     x8, #5
    blt     .Lrbat_try_dyn
    mov     x11, #5000
    cmp     x8, x11
    bgt     .Lrbat_try_dyn
    mov     x12, x8
    mov     x13, #2
    b       .Lstore_rbat

.Lrbat_try_dyn:
    ldr     x0, [sp, #40]
    ldr     x1, [sp, #48]
    ldr     x3, [sp, #96]
    ldr     x4, [sp, #104]
    ldr     x5, [sp, #112]
    cmp     x3, #0
    ble     .Lrbat_keep_prev
    sub     x6, x1, x4
    cmp     x6, #0
    cneg    x6, x6, lt
    ldr     x9, =80000
    cmp     x6, x9
    blt     .Lrbat_keep_prev
    sub     x7, x0, x3
    cmp     x7, #0
    cneg    x7, x7, lt
    cbz     x7, .Lrbat_keep_prev
    mov     x10, #1000
    mul     x7, x7, x10
    sdiv    x8, x7, x6
    cmp     x8, #10
    blt     .Lrbat_keep_prev
    mov     x11, #3000
    cmp     x8, x11
    bgt     .Lrbat_keep_prev
    cmp     x5, #0
    ble     .Lrbat_dyn_fresh
    add     x9, x5, x5, lsl #1
    add     x8, x9, x8
    lsr     x8, x8, #2
.Lrbat_dyn_fresh:
    mov     x12, x8
    mov     x13, #3
    b       .Lstore_rbat

.Lrbat_keep_prev:
    cmp     x5, #0
    ble     .Lstore_rbat
    mov     x12, x5
    mov     x13, #3

.Lstore_rbat:
    str     x12, [sp, #208]
    str     x13, [sp, #216]

    ldr     x9, [x19]
    ldr     x9, [x9, #1696]             // SetLongArrayRegion
    mov     x0, x19
    mov     x1, x21
    mov     w2, #0
    mov     w3, #12
    add     x4, sp, #128
    blr     x9

    mov     w0, #0
    add     sp, sp, #256
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret

.Lcomp_err:
    mov     w0, #-1
    add     sp, sp, #256
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #80
    ret
.size Java_com_reborn_power_NativeCore_nativeComputeTelemetry, .-Java_com_reborn_power_NativeCore_nativeComputeTelemetry

// ============================================================================
// 7. int nativeQueryHistory(byte[] path, int winStart, int winEnd, int maxBins, int[] outFlat)
// Zero-copy mmap(PROT_READ) ring-buffer scan + time-bucketed bin-averaging in pure AArch64 ASM.
// Args: x0=env, x1=cls, x2=path, w3=winStart, w4=winEnd, w5=maxBins, x6=outFlat
// Returns binCount (0..120), or -1 on error.
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeQueryHistory
.type Java_com_reborn_power_NativeCore_nativeQueryHistory, %function
Java_com_reborn_power_NativeCore_nativeQueryHistory:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]
    stp     x27, x28, [sp, #80]
    mov     x9, #6144
    sub     sp, sp, x9                  // [0..255] path, [256..351] acc[11], [352..383] locals, [384..6143] outBuf

    cbz     x2, .Lqh_err
    cbz     x6, .Lqh_err
    mov     x19, x0                     // env
    mov     x20, x6                     // outFlat
    mov     w21, w3                     // winStartSec
    mov     w22, w4                     // winEndSec
    cmp     w5, #1
    blt     .Lqh_err
    cmp     w5, #120
    mov     w10, #120
    csel    w23, w10, w5, gt            // maxBins clamped 1..120
    mov     x25, x2                     // temp hold path array

    // GetArrayLength(env, path)
    ldr     x9, [x19]
    ldr     x9, [x9, #1368]
    mov     x0, x19
    mov     x1, x25
    blr     x9
    cmp     w0, #1
    blt     .Lqh_err
    cmp     w0, #255
    bgt     .Lqh_err
    mov     w26, w0

    // GetByteArrayRegion(env, path, 0, len, sp)
    ldr     x9, [x19]
    ldr     x9, [x9, #1600]
    mov     x0, x19
    mov     x1, x25
    mov     w2, #0
    mov     w3, w26
    mov     x4, sp
    blr     x9
    strb    wzr, [sp, x26]

    // openat(AT_FDCWD=-100, path, O_RDONLY=0, 0)
    mov     x0, #-100
    mov     x1, sp
    mov     x2, #0
    mov     x3, #0
    mov     x8, #56
    svc     #0
    cmp     x0, #0
    blt     .Lqh_zero
    str     w0, [sp, #368]              // fd

    // lseek(fd, 0, SEEK_END=2) -> fileSize
    mov     x1, #0
    mov     x2, #2
    mov     x8, #62
    svc     #0
    cmp     x0, #40
    blt     .Lqh_close_zero
    mov     x9, #262144
    cmp     x0, x9
    bgt     .Lqh_close_zero
    str     x0, [sp, #352]              // fileSize

    // mmap(0, fileSize, PROT_READ=1, MAP_PRIVATE=2, fd, 0)
    mov     x1, x0
    mov     x0, #0
    mov     x2, #1
    mov     x3, #2
    ldr     w4, [sp, #368]
    mov     x5, #0
    mov     x8, #222
    svc     #0
    cmn     x0, #4095
    bhs     .Lqh_close_err
    mov     x28, x0                     // mapPtr

    // Verify MAGIC ("RBN1" = 0x52424E31)
    ldr     w9, [x28, #0]
    movz    w10, #0x4E31
    movk    w10, #0x5242, lsl #16
    cmp     w9, w10
    bne     .Lqh_unmap_zero

    ldr     w10, [x28, #4]              // head
    ldr     w27, [x28, #8]              // total
    cmp     w27, #1
    blt     .Lqh_unmap_zero
    mov     w11, #10080
    cmp     w27, w11
    bgt     .Lqh_unmap_zero
    cmp     w10, #0
    blt     .Lqh_unmap_zero
    cmp     w10, w11
    bge     .Lqh_unmap_zero

    // startIdx = (total < 10080) ? 0 : head
    cmp     w27, w11
    csel    w26, wzr, w10, lt

    // bucketSec = max(60, (max(1, winEnd - winStart) + maxBins - 1) / maxBins)
    sub     w9, w22, w21
    cmp     w9, #1
    mov     w10, #1
    csel    w9, w10, w9, lt
    add     w9, w9, w23
    sub     w9, w9, #1
    udiv    w24, w9, w23
    cmp     w24, #60
    mov     w10, #60
    csel    w24, w10, w24, lt

    // Zero accumulators [sp+256..343] and state
    add     x9, sp, #256
    stp     xzr, xzr, [x9, #0]
    stp     xzr, xzr, [x9, #16]
    stp     xzr, xzr, [x9, #32]
    stp     xzr, xzr, [x9, #48]
    stp     xzr, xzr, [x9, #64]
    str     xzr, [x9, #80]
    mov     w25, #0                     // outIdx
    str     wzr, [sp, #380]             // cnt = 0
    mov     w9, #-1
    str     w9, [sp, #376]              // curBin = -1
    str     wzr, [sp, #372]             // lastTs = 0

    mov     w15, #0                     // loop idx = 0..total-1
    add     w16, w22, #120              // maxTs = winEnd + 120
    ldr     x17, [sp, #352]             // fileSize

.Lqh_loop:
    cmp     w15, w27
    bge     .Lqh_loop_done

    add     w9, w26, w15
    mov     w10, #10080
    cmp     w9, w10
    blt     .Lqh_slot_ok
    sub     w9, w9, w10
.Lqh_slot_ok:
    // recOff = 16 + slot * 24
    mov     x10, #24
    umull   x11, w9, w10
    add     x11, x11, #16
    add     x12, x11, #24
    cmp     x12, x17
    bgt     .Lqh_next
    add     x12, x28, x11               // rec ptr

    ldr     w13, [x12, #0]              // tsSec
    cmp     w13, w21
    blt     .Lqh_next
    cmp     w13, w16
    bgt     .Lqh_next

    sub     w14, w13, w21
    udiv    w14, w14, w24               // bin

    ldr     w9, [sp, #380]              // cnt
    cbz     w9, .Lqh_accum
    ldr     w10, [sp, #376]             // curBin
    cmp     w14, w10
    beq     .Lqh_accum

    // Flush current bin into outBuf[outIdx*12]
    bl      .Lqh_flush_bin
    cmp     w25, w23
    bge     .Lqh_loop_done

.Lqh_accum:
    str     w14, [sp, #376]             // curBin
    str     w13, [sp, #372]             // lastTs
    ldr     w9, [sp, #380]
    add     w9, w9, #1
    str     w9, [sp, #380]

    add     x10, sp, #256               // acc[]
    ldrsh   x0, [x12, #4]               // pInCenti * 10 = mW (clamp >= 0)
    cmp     x0, #0
    csel    x0, x0, xzr, gt
    mov     x2, #10
    mul     x0, x0, x2
    ldr     x1, [x10, #0]
    add     x1, x1, x0
    str     x1, [x10, #0]

    ldrsh   x0, [x12, #6]               // pBatCenti * 10 = signed mW!
    mul     x0, x0, x2
    ldr     x1, [x10, #8]
    add     x1, x1, x0
    str     x1, [x10, #8]

    ldrh    w0, [x12, #8]               // pSysCenti * 10 = mW
    mul     x0, x0, x2
    ldr     x1, [x10, #16]
    add     x1, x1, x0
    str     x1, [x10, #16]

    ldrh    w0, [x12, #10]              // pScr
    ldr     x1, [x10, #24]
    add     x1, x1, x0
    str     x1, [x10, #24]

    ldrh    w0, [x12, #12]              // pCpu
    ldr     x1, [x10, #32]
    add     x1, x1, x0
    str     x1, [x10, #32]

    ldrh    w0, [x12, #14]              // pMod
    ldr     x1, [x10, #40]
    add     x1, x1, x0
    str     x1, [x10, #40]

    ldrh    w0, [x12, #16]              // pWbt
    ldr     x1, [x10, #48]
    add     x1, x1, x0
    str     x1, [x10, #48]

    ldrh    w0, [x12, #18]              // pOth
    ldr     x1, [x10, #56]
    add     x1, x1, x0
    str     x1, [x10, #56]

    ldrb    w0, [x12, #20]              // soc
    ldr     x1, [x10, #64]
    add     x1, x1, x0
    str     x1, [x10, #64]

    ldrsb   x0, [x12, #21]              // tempHalf * 5 = deci-°C
    mov     x2, #5
    mul     x0, x0, x2
    ldr     x1, [x10, #72]
    add     x1, x1, x0
    str     x1, [x10, #72]

    ldrb    w0, [x12, #22]              // eff
    ldr     x1, [x10, #80]
    add     x1, x1, x0
    str     x1, [x10, #80]

.Lqh_next:
    add     w15, w15, #1
    b       .Lqh_loop

.Lqh_loop_done:
    ldr     w9, [sp, #380]
    cbz     w9, .Lqh_unmap
    cmp     w25, w23
    bge     .Lqh_unmap
    bl      .Lqh_flush_bin

.Lqh_unmap:
    // munmap(mapPtr, fileSize)
    mov     x0, x28
    ldr     x1, [sp, #352]
    mov     x8, #215
    svc     #0
    // close(fd)
    ldr     w0, [sp, #368]
    mov     x8, #57
    svc     #0

    cbz     w25, .Lqh_ret_ok
    // SetIntArrayRegion(env, outFlat, 0, outIdx*12, sp+384) -> offset 1688
    ldr     x9, [x19]
    ldr     x9, [x9, #1688]
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w10, #12
    mul     w3, w25, w10
    add     x4, sp, #384
    blr     x9

.Lqh_ret_ok:
    mov     w0, w25
    b       .Lqh_exit

.Lqh_unmap_zero:
    mov     x0, x28
    ldr     x1, [sp, #352]
    mov     x8, #215
    svc     #0
.Lqh_close_zero:
    ldr     w0, [sp, #368]
    mov     x8, #57
    svc     #0
.Lqh_zero:
    mov     w0, #0
    b       .Lqh_exit

.Lqh_close_err:
    ldr     w0, [sp, #368]
    mov     x8, #57
    svc     #0
.Lqh_err:
    mov     w0, #-1
.Lqh_exit:
    mov     x9, #6144
    add     sp, sp, x9
    ldp     x27, x28, [sp, #80]
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret

// Leaf-like local helper: averages acc[0..10] / cnt into outBuf[outIdx*12..], resets acc & cnt.
// Preserves x12, w13, w14, w15, w16, x17, x19..x28. Clobbers x0..x4, x9..x11.
.Lqh_flush_bin:
    ldr     w3, [sp, #380]              // cnt (>0)
    sxtw    x3, w3
    mov     w9, #48                     // 12 * 4 bytes per bin
    umull   x9, w25, w9
    add     x4, sp, #384
    add     x4, x4, x9                  // dst = &outBuf[outIdx*12]
    ldr     w0, [sp, #372]              // lastTs
    str     w0, [x4], #4
    add     x1, sp, #256                // src = &acc[0]
    mov     w2, #11
.Lqh_fb_loop:
    ldr     x0, [x1]
    str     xzr, [x1], #8
    sdiv    x0, x0, x3
    str     w0, [x4], #4
    subs    w2, w2, #1
    bne     .Lqh_fb_loop
    str     wzr, [sp, #380]             // cnt = 0
    add     w25, w25, #1
    ret
.size Java_com_reborn_power_NativeCore_nativeQueryHistory, .-Java_com_reborn_power_NativeCore_nativeQueryHistory

// ============================================================================
// 8. int nativeEstimateSubsystems(int[] in18, int[] out11)
// Hardware FP AArch64 8-component live power model + OLED gamma (fsqrt) + self-calibration EMA.
// ============================================================================
.global Java_com_reborn_power_NativeCore_nativeEstimateSubsystems
.type Java_com_reborn_power_NativeCore_nativeEstimateSubsystems, %function
Java_com_reborn_power_NativeCore_nativeEstimateSubsystems:
    stp     x29, x30, [sp, #-112]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     d8, d9, [sp, #48]
    stp     d10, d11, [sp, #64]
    stp     d12, d13, [sp, #80]
    stp     d14, d15, [sp, #96]
    sub     sp, sp, #144                // [0..71] in[18], [80..123] out[11]

    cbz     x2, .Les_err
    cbz     x3, .Les_err
    mov     x19, x0
    mov     x20, x2
    mov     x21, x3

    // GetIntArrayRegion(env, in18, 0, 18, sp) -> offset 1624
    ldr     x9, [x19]
    ldr     x9, [x9, #1624]
    mov     x0, x19
    mov     x1, x20
    mov     w2, #0
    mov     w3, #18
    mov     x4, sp
    blr     x9

    ldr     w22, [sp, #8]               // flags
    ldr     w0, [sp, #0]                // vBatMv
    scvtf   s0, w0
    ldr     s16, .Les_c001
    fmul    s0, s0, s16                 // s0 = vBat (V)

    // brFactor = brNorm * sqrt(brNorm) (OLED gamma ~1.5 in 1 cycle!)
    ldr     w0, [sp, #12]               // br255
    scvtf   s1, w0
    ldr     s16, .Les_inv255
    fmul    s1, s1, s16
    fsqrt   s2, s1
    fmul    s2, s2, s1                  // s2 = brFactor

    // cpuFactor = (cpuLoadPct / 100)^2
    ldr     w0, [sp, #16]
    scvtf   s3, w0
    ldr     s16, .Les_c01
    fmul    s3, s3, s16
    fmul    s3, s3, s3                  // s3 = cpuFactor

    // 1. estScreen (s8)
    fmov    s8, wzr
    tst     w22, #1
    beq     .Les_cpu
    ldr     w0, [sp, #20]               // ppScreenOnMa
    ldr     w1, [sp, #24]               // ppScreenFullMa
    scvtf   s4, w0
    scvtf   s5, w1
    fmadd   s8, s5, s2, s4
    fmul    s8, s8, s0
    ldr     w0, [sp, #68]               // calCount
    cmp     w0, #5
    blt     .Les_cpu
    ldr     w1, [sp, #64]               // calScreenMw
    scvtf   s4, w1
    ldr     s5, .Les_c08
    ldr     s6, .Les_c02
    fmadd   s5, s5, s2, s6              // 0.20 + 0.80 * brFactor
    fmul    s4, s4, s5
    ldr     s5, .Les_c04
    ldr     s6, .Les_c06
    fmul    s8, s8, s5
    fmadd   s8, s4, s6, s8              // estScreen * 0.4 + calScr * 0.6

.Les_cpu:
    // 2. estCpu (s9) = (60 + ppCpuActiveMa * (0.25 + 1.35 * cpuFactor)) * vBat * 0.65
    ldr     w0, [sp, #28]
    scvtf   s4, w0
    ldr     s5, .Les_c135
    ldr     s6, .Les_c025
    fmadd   s5, s5, s3, s6
    ldr     s6, .Les_c60
    fmadd   s9, s4, s5, s6
    fmul    s9, s9, s0
    ldr     s5, .Les_c065
    fmul    s9, s9, s5

    // 3. estModem (s10)
    ldr     w0, [sp, #40]               // ppModemIdleMa
    scvtf   s4, w0
    tst     w22, #8                     // cellNet
    beq     .Les_mod_idle
    ldr     w1, [sp, #44]               // ppModemActiveMa
    scvtf   s5, w1
    ldr     s6, .Les_c055
    fmadd   s10, s5, s6, s4
    b       .Les_mod_v
.Les_mod_idle:
    ldr     s5, .Les_c07
    fmul    s10, s4, s5
.Les_mod_v:
    fmul    s10, s10, s0

    // 4. estWifi (s11)
    fmov    s11, wzr
    ldr     w0, [sp, #32]               // ppWifiOnMa
    scvtf   s4, w0
    tst     w22, #4                     // wifiNet
    beq     .Les_wif_chk
    ldr     w1, [sp, #36]               // ppWifiActiveMa
    scvtf   s5, w1
    ldr     s6, .Les_c045
    fmadd   s11, s5, s6, s4
    fmul    s11, s11, s0
    b       .Les_bt
.Les_wif_chk:
    tst     w22, #2                     // wifiOn
    beq     .Les_bt
    fmul    s11, s4, s0

.Les_bt:
    // 5. estBt (s12)
    fmov    s12, wzr
    tst     w22, #16
    beq     .Les_nfc
    ldr     w0, [sp, #48]
    scvtf   s12, w0
    fmul    s12, s12, s0

.Les_nfc:
    // 6. estNfc (s13)
    fmov    s13, wzr
    tst     w22, #32
    beq     .Les_gps
    ldr     s13, .Les_c18
    fmul    s13, s13, s0

.Les_gps:
    // 7. estGps (s14)
    tst     w22, #64
    beq     .Les_gps_off
    ldr     w0, [sp, #52]
    scvtf   s4, w0
    ldr     s5, .Les_c025
    fmul    s4, s4, s5
    ldr     s6, .Les_c25
    fmadd   s14, s4, s0, s6
    b       .Les_oth
.Les_gps_off:
    ldr     s14, .Les_c22

.Les_oth:
    // 8. estOther (s15)
    fmov    s15, wzr
    tst     w22, #128                   // audioActive
    beq     .Les_oth_base
    ldr     w0, [sp, #56]
    scvtf   s15, w0
    fmul    s15, s15, s0
.Les_oth_base:
    tst     w22, #1
    ldr     s4, .Les_c180
    ldr     s5, .Les_c55
    fcsel   s4, s4, s5, ne
    fadd    s15, s15, s4

    // nonScreen = s9+s10+s11+s12+s13+s14+s15; rawTotal = nonScreen + s8
    fadd    s17, s9, s10
    fadd    s17, s17, s11
    fadd    s17, s17, s12
    fadd    s17, s17, s13
    fadd    s17, s17, s14
    fadd    s17, s17, s15               // s17 = nonScreen
    fadd    s18, s17, s8                // s18 = rawTotal

    // Load calibration state: s19=calBase, s20=calScreen, w10=calCount
    ldr     w0, [sp, #60]
    scvtf   s19, w0
    ldr     w0, [sp, #64]
    scvtf   s20, w0
    ldr     w10, [sp, #68]

    // Self-calibration when unplugged & 150 <= measured <= 15000
    ldr     w11, [sp, #4]               // measuredTotalMw
    tst     w22, #256
    beq     .Les_target
    cmp     w11, #150
    blt     .Les_target
    mov     w12, #15000
    cmp     w11, w12
    bgt     .Les_target

    scvtf   s4, w11                     // measured
    fsub    s5, s4, s8                  // obsBase = clamp(measured - estScreen, 150, 4000)
    ldr     s6, .Les_c150
    ldr     s7, .Les_c4000
    fmax    s5, s5, s6
    fmin    s5, s5, s7
    cbz     w10, .Les_cal_b_init
    ldr     s6, .Les_c09
    ldr     s7, .Les_c01p
    fmul    s19, s19, s6
    fmadd   s19, s5, s7, s19
    b       .Les_cal_scr
.Les_cal_b_init:
    fmov    s19, s5

.Les_cal_scr:
    tst     w22, #1
    beq     .Les_cal_inc
    ldr     s6, .Les_c025
    fcmp    s2, s6
    ble     .Les_cal_inc
    fsub    s5, s4, s17                 // measured - nonScreen
    ldr     s6, .Les_c08
    ldr     s7, .Les_c02
    fmadd   s6, s6, s2, s7
    fdiv    s5, s5, s6
    ldr     s6, .Les_c200
    ldr     s7, .Les_c4500
    fmax    s5, s5, s6
    fmin    s5, s5, s7
    cmp     w10, #3
    blt     .Les_cal_s_init
    ldr     s6, .Les_c092
    ldr     s7, .Les_c008
    fmul    s20, s20, s6
    fmadd   s20, s5, s7, s20
    b       .Les_cal_inc
.Les_cal_s_init:
    fmov    s20, s5

.Les_cal_inc:
    cmp     w10, #1000
    bge     .Les_target
    add     w10, w10, #1

.Les_target:
    // Compute targetTotal (s21)
    cmp     w11, #0
    ble     .Les_tgt_est
    scvtf   s21, w11
    b       .Les_scale
.Les_tgt_est:
    fmov    s21, s18
    cmp     w10, #3
    blt     .Les_tgt_clamp
    ldr     s4, .Les_c045
    fmadd   s5, s9, s4, s8
    fadd    s5, s5, s19                 // calTotal = calBase + estScreen + estCpu*0.45
    ldr     s6, .Les_c055
    fmul    s21, s18, s4
    fmadd   s21, s5, s6, s21
.Les_tgt_clamp:
    ldr     s4, .Les_c250
    ldr     s5, .Les_c12000
    fmax    s21, s21, s4
    fmin    s21, s21, s5

.Les_scale:
    fmov    s4, #1.0
    fcmp    s18, s4
    ble     .Les_sc_one
    fdiv    s4, s21, s18
.Les_sc_one:
    // Scale & round s8..s14 -> out[0..6], accumulate sum in w12
    add     x4, sp, #80
    mov     w12, #0
    fmul    s8, s8, s4
    fcvtns  w0, s8
    str     w0, [x4, #0]
    add     w12, w12, w0

    fmul    s9, s9, s4
    fcvtns  w0, s9
    str     w0, [x4, #4]
    add     w12, w12, w0

    fmul    s10, s10, s4
    fcvtns  w0, s10
    str     w0, [x4, #8]
    add     w12, w12, w0

    fmul    s11, s11, s4
    fcvtns  w0, s11
    str     w0, [x4, #12]
    add     w12, w12, w0

    fmul    s12, s12, s4
    fcvtns  w0, s12
    str     w0, [x4, #16]
    add     w12, w12, w0

    fmul    s13, s13, s4
    fcvtns  w0, s13
    str     w0, [x4, #20]
    add     w12, w12, w0

    fmul    s14, s14, s4
    fcvtns  w0, s14
    str     w0, [x4, #24]
    add     w12, w12, w0

    fcvtns  w0, s21                     // round(targetTotal)
    sub     w0, w0, w12
    cmp     w0, #0
    csel    w0, w0, wzr, gt
    str     w0, [x4, #28]               // out[7] = otherMw

    fcvtns  w0, s19
    str     w0, [x4, #32]               // out[8] = newCalBaseMw
    fcvtns  w0, s20
    str     w0, [x4, #36]               // out[9] = newCalScreenMw
    str     w10, [x4, #40]              // out[10] = newCalCount

    // SetIntArrayRegion(env, out11, 0, 11, sp+80) -> offset 1688
    ldr     x9, [x19]
    ldr     x9, [x9, #1688]
    mov     x0, x19
    mov     x1, x21
    mov     w2, #0
    mov     w3, #11
    add     x4, sp, #80
    blr     x9

    mov     w0, #0
    b       .Les_exit

.Les_err:
    mov     w0, #-1
.Les_exit:
    add     sp, sp, #144
    ldp     d14, d15, [sp, #96]
    ldp     d12, d13, [sp, #80]
    ldp     d10, d11, [sp, #64]
    ldp     d8, d9, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #112
    ret

.align 4
.Les_c001:   .float 0.001
.Les_inv255: .float 0.0039215686
.Les_c01:    .float 0.01
.Les_c008:   .float 0.08
.Les_c01p:   .float 0.10
.Les_c02:    .float 0.20
.Les_c025:   .float 0.25
.Les_c04:    .float 0.40
.Les_c045:   .float 0.45
.Les_c055:   .float 0.55
.Les_c06:    .float 0.60
.Les_c065:   .float 0.65
.Les_c07:    .float 0.70
.Les_c08:    .float 0.80
.Les_c09:    .float 0.90
.Les_c092:   .float 0.92
.Les_c135:   .float 1.35
.Les_c18:    .float 18.0
.Les_c22:    .float 22.0
.Les_c25:    .float 25.0
.Les_c55:    .float 55.0
.Les_c60:    .float 60.0
.Les_c150:   .float 150.0
.Les_c180:   .float 180.0
.Les_c200:   .float 200.0
.Les_c250:   .float 250.0
.Les_c4000:  .float 4000.0
.Les_c4500:  .float 4500.0
.Les_c12000: .float 12000.0
.size Java_com_reborn_power_NativeCore_nativeEstimateSubsystems, .-Java_com_reborn_power_NativeCore_nativeEstimateSubsystems

.section .note.GNU-stack,"",%progbits
