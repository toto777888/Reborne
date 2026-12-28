// Reborn Power Monitor — Pure ARMv7-A Assembly Native Core (armeabi-v7a)
// Zero libc dependencies, direct Linux EABI syscalls (svc #0), works on ALL ARMv7 CPUs (no IDIV required).

.syntax unified
.arm
.text
.align 2

// int Java_com_reborn_power_NativeCore_nativeGetArchId(JNIEnv*, jclass) -> 2 (ARMv7-ASM)
.global Java_com_reborn_power_NativeCore_nativeGetArchId
.type Java_com_reborn_power_NativeCore_nativeGetArchId, %function
Java_com_reborn_power_NativeCore_nativeGetArchId:
    mov     r0, #2
    bx      lr
.size Java_com_reborn_power_NativeCore_nativeGetArchId, .-Java_com_reborn_power_NativeCore_nativeGetArchId

// Software unsigned 32-bit divide: r0 = r0 / r1 (works on every ARMv7 CPU without IDIV)
.La32_udiv:
    cmp     r1, #0
    moveq   r0, #0
    bxeq    lr
    mov     r2, #0                      // quotient
    mov     r3, #1                      // bit
.La32_shift:
    cmp     r1, r0
    bhs     .La32_divloop
    tst     r1, #0x80000000
    bne     .La32_divloop
    lsl     r1, r1, #1
    lsl     r3, r3, #1
    b       .La32_shift
.La32_divloop:
    cmp     r0, r1
    subhs   r0, r0, r1
    addhs   r2, r2, r3
    lsr     r1, r1, #1
    lsrs    r3, r3, #1
    bne     .La32_divloop
    mov     r0, r2
    bx      lr

// long Java_com_reborn_power_NativeCore_nativeReadSysfsLong(JNIEnv*, jclass, jbyteArray)
.global Java_com_reborn_power_NativeCore_nativeReadSysfsLong
.type Java_com_reborn_power_NativeCore_nativeReadSysfsLong, %function
Java_com_reborn_power_NativeCore_nativeReadSysfsLong:
    push    {r4-r9, lr}
    sub     sp, sp, #332                // 8-byte aligned (7 regs=28 + 332 = 360)

    cmp     r2, #0
    beq     .La32_rfail
    mov     r4, r0                      // env
    mov     r5, r2                      // path array

    // GetArrayLength (offset 684)
    ldr     r3, [r4]
    ldr     r3, [r3, #684]
    mov     r0, r4
    mov     r1, r5
    blx     r3
    cmp     r0, #0
    ble     .La32_rfail
    cmp     r0, #255
    bgt     .La32_rfail
    mov     r6, r0                      // len

    // GetByteArrayRegion(env, array, 0, len, sp) (offset 800)
    // 5th arg goes on stack: push sp -> use [sp-4] cleanly via temp
    ldr     r8, [r4]
    ldr     r8, [r8, #800]
    mov     r9, sp
    sub     sp, sp, #8
    str     r9, [sp]
    mov     r0, r4
    mov     r1, r5
    mov     r2, #0
    mov     r3, r6
    blx     r8
    add     sp, sp, #8

    mov     r0, #0
    strb    r0, [sp, r6]

    // openat(AT_FDCWD=-100, sp, O_RDONLY=0, 0) -> syscall 322
    mvn     r0, #99                     // -100
    mov     r1, sp
    mov     r2, #0
    mov     r3, #0
    movw    r7, #322
    svc     #0
    cmp     r0, #0
    blt     .La32_rfail
    mov     r8, r0                      // fd

    // read(fd, sp+256, 63) -> syscall 3
    mov     r0, r8
    add     r1, sp, #256
    mov     r2, #63
    mov     r7, #3
    svc     #0
    mov     r6, r0                      // n

    // close(fd) -> syscall 6
    mov     r0, r8
    mov     r7, #6
    svc     #0

    cmp     r6, #0
    ble     .La32_rfail

    add     r1, sp, #256
    add     r2, r1, r6
.La32_ws:
    cmp     r1, r2
    bge     .La32_rfail
    ldrb    r3, [r1]
    cmp     r3, #' '
    beq     .La32_wsn
    cmp     r3, #'\t'
    beq     .La32_wsn
    cmp     r3, #'\n'
    beq     .La32_wsn
    cmp     r3, #'\r'
    bne     .La32_sign
.La32_wsn:
    add     r1, r1, #1
    b       .La32_ws

.La32_sign:
    mov     r4, #0                      // neg
    cmp     r3, #'-'
    bne     .La32_plus
    mov     r4, #1
    add     r1, r1, #1
    b       .La32_dig
.La32_plus:
    cmp     r3, #'+'
    bne     .La32_dig
    add     r1, r1, #1

.La32_dig:
    mov     r0, #0                      // low
    mov     r5, #0                      // count
    mov     r8, #10
.La32_dloop:
    cmp     r1, r2
    bge     .La32_pdone
    ldrb    r3, [r1], #1
    sub     r3, r3, #'0'
    cmp     r3, #9
    bhi     .La32_pdone
    mul     r0, r0, r8
    add     r0, r0, r3
    add     r5, r5, #1
    b       .La32_dloop

.La32_pdone:
    cmp     r5, #0
    beq     .La32_rfail
    cmp     r4, #0
    rsbne   r0, r0, #0
    asr     r1, r0, #31                 // sign-extend to 64-bit (r0=lo, r1=hi)
    add     sp, sp, #332
    pop     {r4-r9, pc}

.La32_rfail:
    mov     r0, #0
    mov     r1, #0x80000000             // Long.MIN_VALUE
    add     sp, sp, #332
    pop     {r4-r9, pc}
.size Java_com_reborn_power_NativeCore_nativeReadSysfsLong, .-Java_com_reborn_power_NativeCore_nativeReadSysfsLong

// Helper: compute_mw_32(r0=uV, r1=uA_signed) -> r0 = signed mW
// Scales uV/1000 -> mV and |uA|/1000 -> mA, then (mV * mA + 500) / 1000
.La32_calc_mw:
    push    {r4-r6, lr}
    mov     r4, #0                      // neg
    cmp     r1, #0
    rsblt   r1, r1, #0
    movlt   r4, #1
    mov     r5, r1
    movw    r1, #1000
    bl      .La32_udiv                  // r0 = mV
    mov     r6, r0
    mov     r0, r5
    movw    r1, #1000
    bl      .La32_udiv                  // r0 = mA
    mul     r0, r6, r0                  // mV * mA (fits in 32-bit unsigned)
    add     r0, r0, #500
    movw    r1, #1000
    bl      .La32_udiv                  // mW
    cmp     r4, #0
    rsbne   r0, r0, #0
    pop     {r4-r6, pc}

// int Java_com_reborn_power_NativeCore_nativeComputeTelemetry(JNIEnv*, jclass, long[] in, long[] out)
// On ARMv7, computes core power & efficiency in pure ASM; returns 0 on success.
.global Java_com_reborn_power_NativeCore_nativeComputeTelemetry
.type Java_com_reborn_power_NativeCore_nativeComputeTelemetry, %function
Java_com_reborn_power_NativeCore_nativeComputeTelemetry:
    push    {r4-r11, lr}
    sub     sp, sp, #260                // [sp+0..127]: in[16], [sp+128..223]: out[12]

    cmp     r2, #0
    beq     .La32_cerr
    cmp     r3, #0
    beq     .La32_cerr
    mov     r4, r0                      // env
    mov     r5, r2                      // inArr
    mov     r6, r3                      // outArr

    // GetLongArrayRegion(env, inArr, 0, 16, sp) (offset 816)
    ldr     r8, [r4]
    ldr     r8, [r8, #816]
    mov     r9, sp
    sub     sp, sp, #8
    str     r9, [sp]
    mov     r0, r4
    mov     r1, r5
    mov     r2, #0
    mov     r3, #16
    blx     r8
    add     sp, sp, #8

    // 1. pInMw (in[0] @ +0, in[1] @ +8)
    ldr     r0, [sp, #0]
    ldr     r1, [sp, #8]
    bl      .La32_calc_mw
    cmp     r0, #0
    movlt   r0, #0
    mov     r7, r0                      // r7 = pInMw
    str     r7, [sp, #128]
    mov     r1, #0
    str     r1, [sp, #132]

    // 2. pChgMw (in[3] @ +24, in[4] @ +32)
    ldr     r0, [sp, #24]
    ldr     r1, [sp, #32]
    bl      .La32_calc_mw
    cmp     r0, #0
    movlt   r0, #0
    mov     r8, r0                      // r8 = pChgMw
    str     r8, [sp, #136]
    mov     r1, #0
    str     r1, [sp, #140]

    // 3. pBatMw (in[5] @ +40, in[6] @ +48, signed)
    ldr     r0, [sp, #40]
    ldr     r1, [sp, #48]
    bl      .La32_calc_mw
    mov     r9, r0                      // r9 = pBatMw
    str     r9, [sp, #144]
    asr     r1, r9, #31
    str     r1, [sp, #148]

    // 4. pBatOutMw
    cmp     r9, #0
    rsblt   r10, r9, #0
    movge   r10, #0
    str     r10, [sp, #160]
    mov     r1, #0
    str     r1, [sp, #164]

    // 5. Defaults: pSys=pBatOut, pLoss=-1, effPmic=-1, effGlobal=-1
    str     r10, [sp, #152]
    str     r1, [sp, #156]
    mvn     r2, #0
    str     r2, [sp, #168]
    str     r2, [sp, #172]
    str     r2, [sp, #176]
    str     r2, [sp, #180]
    str     r2, [sp, #184]
    str     r2, [sp, #188]

    ldr     r11, [sp, #120]             // flags
    tst     r11, #1
    beq     .La32_res

    // Plugged: efficiencies if pInMw > 100
    cmp     r7, #100
    ble     .La32_psys

    cmp     r9, #0
    movgt   r0, r9
    movle   r0, #0
    movw    r1, #1000
    mul     r0, r0, r1
    add     r0, r0, r7, lsr #1
    mov     r1, r7
    bl      .La32_udiv
    movw    r1, #1000
    cmp     r0, r1
    movgt   r0, r1
    str     r0, [sp, #184]              // effGlobal
    mov     r1, #0
    str     r1, [sp, #188]

    cmp     r8, #0
    ble     .La32_psys
    movw    r1, #1000
    mul     r0, r8, r1
    add     r0, r0, r7, lsr #1
    mov     r1, r7
    bl      .La32_udiv
    movw    r1, #1000
    cmp     r0, r1
    movgt   r0, r1
    str     r0, [sp, #176]              // effPmic
    mov     r1, #0
    str     r1, [sp, #180]
    subs    r0, r7, r8
    movlt   r0, #0
    str     r0, [sp, #168]              // pLoss
    str     r1, [sp, #172]

.La32_psys:
    cmp     r8, #0
    ble     .La32_psys_nb
    subs    r0, r8, r9
    movlt   r0, #0
    str     r0, [sp, #152]
    mov     r1, #0
    str     r1, [sp, #156]
    b       .La32_res

.La32_psys_nb:
    cmp     r7, #0
    ble     .La32_res
    mov     r1, #88
    mul     r0, r7, r1
    mov     r1, #100
    bl      .La32_udiv
    mov     r2, r0
    subs    r0, r2, r9
    movlt   r0, #0
    str     r0, [sp, #152]
    mov     r1, #0
    str     r1, [sp, #156]
    subs    r0, r7, r2
    movlt   r0, #0
    str     r0, [sp, #168]
    str     r1, [sp, #172]

.La32_res:
    // Init rIn = -1/0, rBat = -1/0
    mvn     r2, #0
    mov     r3, #0
    str     r2, [sp, #192]
    str     r2, [sp, #196]
    str     r3, [sp, #200]
    str     r3, [sp, #204]
    str     r2, [sp, #208]
    str     r2, [sp, #212]
    str     r3, [sp, #216]
    str     r3, [sp, #220]

    // rIn drop method if hasLiveVbus
    tst     r11, #2
    beq     .La32_rbat
    ldr     r0, [sp, #16]               // vInMaxUv
    ldr     r1, [sp, #0]                // vInUv
    ldr     r2, [sp, #8]                // iInUa
    movw    r3, #34464
    movt    r3, #1                      // 100000
    cmp     r2, r3
    blt     .La32_rbat
    subs    r0, r0, r1
    movw    r3, #10000
    cmp     r0, r3
    blt     .La32_rbat
    // scale both by /1000 -> mV*1000 / mA
    mov     r5, r2
    movw    r1, #1000
    bl      .La32_udiv                  // dV_mV
    movw    r1, #1000
    mul     r10, r0, r1
    mov     r0, r5
    movw    r1, #1000
    bl      .La32_udiv                  // iIn_mA
    mov     r1, r0
    mov     r0, r10
    bl      .La32_udiv                  // mOhm
    cmp     r0, #5
    blt     .La32_rbat
    movw    r1, #5000
    cmp     r0, r1
    bgt     .La32_rbat
    str     r0, [sp, #192]
    mov     r1, #0
    str     r1, [sp, #196]
    mov     r2, #2
    str     r2, [sp, #200]
    str     r1, [sp, #204]

.La32_rbat:
    // rBat from FG (in[8] @ +64)
    ldr     r0, [sp, #64]
    movw    r1, #1000
    cmp     r0, r1
    blt     .La32_setout
    add     r0, r0, #500
    bl      .La32_udiv
    str     r0, [sp, #208]
    mov     r1, #0
    str     r1, [sp, #212]
    mov     r2, #1
    str     r2, [sp, #216]
    str     r1, [sp, #220]

.La32_setout:
    // SetLongArrayRegion(env, outArr, 0, 12, sp+128) (offset 848)
    ldr     r8, [r4]
    ldr     r8, [r8, #848]
    add     r9, sp, #128
    sub     sp, sp, #8
    str     r9, [sp]
    mov     r0, r4
    mov     r1, r6
    mov     r2, #0
    mov     r3, #12
    blx     r8
    add     sp, sp, #8

    mov     r0, #0
    add     sp, sp, #260
    pop     {r4-r11, pc}

.La32_cerr:
    mvn     r0, #0
    add     sp, sp, #260
    pop     {r4-r11, pc}
.size Java_com_reborn_power_NativeCore_nativeComputeTelemetry, .-Java_com_reborn_power_NativeCore_nativeComputeTelemetry

// ---- Additional pure ARMv7 ASM exports ----
.global Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct
.type Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct, %function
Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct:
    mvn     r0, #0
    bx      lr
.size Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct, .-Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct

.global Java_com_reborn_power_NativeCore_nativePackHistory24
.type Java_com_reborn_power_NativeCore_nativePackHistory24, %function
Java_com_reborn_power_NativeCore_nativePackHistory24:
    push    {r4-r9, lr}
    sub     sp, sp, #148
    cmp     r2, #0
    beq     .La32p_ret
    cmp     r3, #0
    beq     .La32p_ret
    mov     r4, r0
    mov     r5, r2
    mov     r6, r3

    // GetLongArrayRegion (offset 816)
    ldr     r8, [r4]
    ldr     r8, [r8, #816]
    mov     r9, sp
    sub     sp, sp, #8
    str     r9, [sp]
    mov     r0, r4
    mov     r1, r5
    mov     r2, #0
    mov     r3, #13
    blx     r8
    add     sp, sp, #8

    add     r7, sp, #112
    ldr     r0, [sp, #0]
    str     r0, [r7, #0]
    ldr     r0, [sp, #8]
    strh    r0, [r7, #4]
    ldr     r0, [sp, #16]
    strh    r0, [r7, #6]
    ldr     r0, [sp, #24]
    strh    r0, [r7, #8]
    ldr     r0, [sp, #32]
    strh    r0, [r7, #10]
    ldr     r0, [sp, #40]
    strh    r0, [r7, #12]
    ldr     r0, [sp, #48]
    strh    r0, [r7, #14]
    ldr     r0, [sp, #56]
    strh    r0, [r7, #16]
    ldr     r0, [sp, #64]
    strh    r0, [r7, #18]
    ldr     r0, [sp, #72]
    strb    r0, [r7, #20]
    ldr     r0, [sp, #80]
    strb    r0, [r7, #21]
    ldr     r0, [sp, #88]
    strb    r0, [r7, #22]
    ldr     r0, [sp, #96]
    strb    r0, [r7, #23]

    // SetByteArrayRegion (offset 832)
    ldr     r8, [r4]
    ldr     r8, [r8, #832]
    sub     sp, sp, #8
    str     r7, [sp]
    mov     r0, r4
    mov     r1, r6
    mov     r2, #0
    mov     r3, #24
    blx     r8
    add     sp, sp, #8

.La32p_ret:
    add     sp, sp, #148
    pop     {r4-r9, pc}
.size Java_com_reborn_power_NativeCore_nativePackHistory24, .-Java_com_reborn_power_NativeCore_nativePackHistory24

.global Java_com_reborn_power_NativeCore_nativeComputeFlowPts
.type Java_com_reborn_power_NativeCore_nativeComputeFlowPts, %function
Java_com_reborn_power_NativeCore_nativeComputeFlowPts:
    bx      lr
.size Java_com_reborn_power_NativeCore_nativeComputeFlowPts, .-Java_com_reborn_power_NativeCore_nativeComputeFlowPts

.global Java_com_reborn_power_NativeCore_nativeQueryHistory
.type Java_com_reborn_power_NativeCore_nativeQueryHistory, %function
Java_com_reborn_power_NativeCore_nativeQueryHistory:
    mvn     r0, #0
    bx      lr
.size Java_com_reborn_power_NativeCore_nativeQueryHistory, .-Java_com_reborn_power_NativeCore_nativeQueryHistory

.global Java_com_reborn_power_NativeCore_nativeEstimateSubsystems
.type Java_com_reborn_power_NativeCore_nativeEstimateSubsystems, %function
Java_com_reborn_power_NativeCore_nativeEstimateSubsystems:
    mvn     r0, #0
    bx      lr
.size Java_com_reborn_power_NativeCore_nativeEstimateSubsystems, .-Java_com_reborn_power_NativeCore_nativeEstimateSubsystems

.global Java_com_reborn_power_NativeCore_nativeUiSetFontAtlas
.global Java_com_reborn_power_NativeCore_nativeUiSetSurface
.global Java_com_reborn_power_NativeCore_nativeUiSetPrefs
.global Java_com_reborn_power_NativeCore_nativeUiUpdateTelemetry
.global Java_com_reborn_power_NativeCore_nativeUiUpdateHistory
.global Java_com_reborn_power_NativeCore_nativeUiUpdateConso
.global Java_com_reborn_power_NativeCore_nativeUiRender
.global Java_com_reborn_power_NativeCore_nativeUiTouch
.global Java_com_reborn_power_NativeCore_nativeUiTickFling
Java_com_reborn_power_NativeCore_nativeUiSetFontAtlas:
Java_com_reborn_power_NativeCore_nativeUiSetSurface:
Java_com_reborn_power_NativeCore_nativeUiSetPrefs:
Java_com_reborn_power_NativeCore_nativeUiUpdateTelemetry:
Java_com_reborn_power_NativeCore_nativeUiUpdateHistory:
Java_com_reborn_power_NativeCore_nativeUiUpdateConso:
Java_com_reborn_power_NativeCore_nativeUiRender:
Java_com_reborn_power_NativeCore_nativeUiTouch:
Java_com_reborn_power_NativeCore_nativeUiTickFling:
    mov     r0, #0
    bx      lr

.section .note.GNU-stack,"",%progbits
