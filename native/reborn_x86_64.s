// Reborn Power Monitor — Pure x86_64 Assembly Native Core (x86_64)
// Zero libc dependencies, direct Linux syscalls (syscall), 16KB page aligned.

.intel_syntax noprefix
.text
.align 16

// int Java_com_reborn_power_NativeCore_nativeGetArchId(JNIEnv*, jclass) -> 3 (x86_64-ASM)
.global Java_com_reborn_power_NativeCore_nativeGetArchId
.type Java_com_reborn_power_NativeCore_nativeGetArchId, @function
Java_com_reborn_power_NativeCore_nativeGetArchId:
    mov     eax, 3
    ret
.size Java_com_reborn_power_NativeCore_nativeGetArchId, .-Java_com_reborn_power_NativeCore_nativeGetArchId

// long Java_com_reborn_power_NativeCore_nativeReadSysfsLong(JNIEnv*, jclass, jbyteArray)
.global Java_com_reborn_power_NativeCore_nativeReadSysfsLong
.type Java_com_reborn_power_NativeCore_nativeReadSysfsLong, @function
Java_com_reborn_power_NativeCore_nativeReadSysfsLong:
    push    rbp
    mov     rbp, rsp
    push    rbx
    push    r12
    push    r13
    push    r14
    sub     rsp, 336                    // [rsp+0..255]: path, [rsp+256..319]: read buf

    test    rdx, rdx
    jz      .Lx_read_fail
    mov     rbx, rdi                    // env
    mov     r12, rdx                    // path array

    // GetArrayLength (offset 1368)
    mov     rax, [rbx]
    mov     rdi, rbx
    mov     rsi, r12
    call    qword ptr [rax + 1368]
    cmp     eax, 0
    jle     .Lx_read_fail
    cmp     eax, 255
    jg      .Lx_read_fail
    movsxd  r13, eax

    // GetByteArrayRegion (offset 1600)
    mov     rax, [rbx]
    mov     rdi, rbx
    mov     rsi, r12
    xor     edx, edx
    mov     ecx, r13d
    mov     r8, rsp
    call    qword ptr [rax + 1600]

    mov     byte ptr [rsp + r13], 0

    // openat(AT_FDCWD=-100, path, O_RDONLY=0, 0) -> syscall 257
    mov     rax, 257
    mov     rdi, -100
    mov     rsi, rsp
    xor     edx, edx
    xor     r10d, r10d
    syscall
    cmp     rax, 0
    jl      .Lx_read_fail
    mov     r14, rax                    // fd

    // read(fd, rsp+256, 63) -> syscall 0
    xor     eax, eax
    mov     rdi, r14
    lea     rsi, [rsp + 256]
    mov     edx, 63
    syscall
    mov     r13, rax                    // n

    // close(fd) -> syscall 3
    mov     rax, 3
    mov     rdi, r14
    syscall

    cmp     r13, 0
    jle     .Lx_read_fail

    lea     rsi, [rsp + 256]
    lea     rdx, [rsi + r13]
.Lx_skip_ws:
    cmp     rsi, rdx
    jge     .Lx_read_fail
    movzx   ecx, byte ptr [rsi]
    cmp     cl, ' '
    je      .Lx_ws_next
    cmp     cl, 9
    je      .Lx_ws_next
    cmp     cl, 10
    je      .Lx_ws_next
    cmp     cl, 13
    jne     .Lx_sign
.Lx_ws_next:
    inc     rsi
    jmp     .Lx_skip_ws

.Lx_sign:
    xor     r8d, r8d                    // neg
    cmp     cl, '-'
    jne     .Lx_plus
    mov     r8d, 1
    inc     rsi
    jmp     .Lx_digits
.Lx_plus:
    cmp     cl, '+'
    jne     .Lx_digits
    inc     rsi

.Lx_digits:
    xor     eax, eax
    xor     r9d, r9d                    // count
.Lx_dloop:
    cmp     rsi, rdx
    jge     .Lx_pdone
    movzx   ecx, byte ptr [rsi]
    inc     rsi
    sub     ecx, '0'
    cmp     ecx, 9
    ja      .Lx_pdone
    imul    rax, rax, 10
    add     rax, rcx
    inc     r9d
    jmp     .Lx_dloop

.Lx_pdone:
    test    r9d, r9d
    jz      .Lx_read_fail
    test    r8d, r8d
    jz      .Lx_rok
    neg     rax
.Lx_rok:
    add     rsp, 336
    pop     r14
    pop     r13
    pop     r12
    pop     rbx
    pop     rbp
    ret

.Lx_read_fail:
    mov     rax, 1
    shl     rax, 63
    add     rsp, 336
    pop     r14
    pop     r13
    pop     r12
    pop     rbx
    pop     rbp
    ret
.size Java_com_reborn_power_NativeCore_nativeReadSysfsLong, .-Java_com_reborn_power_NativeCore_nativeReadSysfsLong

// Helper: mul_div_1e9(rdi, rsi) -> rax
.Lx_mul_div_1e9:
    mov     rax, rdi
    imul    rax, rsi
    mov     rcx, 1000000000
    mov     r8, 500000000
    test    rax, rax
    js      .Lx_md_neg
    add     rax, r8
    cqo
    idiv    rcx
    ret
.Lx_md_neg:
    sub     rax, r8
    cqo
    idiv    rcx
    ret

// int Java_com_reborn_power_NativeCore_nativeComputeTelemetry(JNIEnv*, jclass, long[] in, long[] out)
.global Java_com_reborn_power_NativeCore_nativeComputeTelemetry
.type Java_com_reborn_power_NativeCore_nativeComputeTelemetry, @function
Java_com_reborn_power_NativeCore_nativeComputeTelemetry:
    push    rbp
    mov     rbp, rsp
    push    rbx
    push    r12
    push    r13
    push    r14
    push    r15
    sub     rsp, 264                    // [rsp+0..127]: in[16], [rsp+128..223]: out[12]

    test    rdx, rdx
    jz      .Lx_cerr
    test    rcx, rcx
    jz      .Lx_cerr
    mov     rbx, rdi                    // env
    mov     r12, rdx                    // inArr
    mov     r13, rcx                    // outArr

    // GetLongArrayRegion (offset 1632)
    mov     rax, [rbx]
    mov     rdi, rbx
    mov     rsi, r12
    xor     edx, edx
    mov     ecx, 16
    mov     r8, rsp
    call    qword ptr [rax + 1632]

    // 1. pInMw
    mov     rdi, [rsp + 0]
    mov     rsi, [rsp + 8]
    call    .Lx_mul_div_1e9
    test    rax, rax
    jns     .Lx_pin_ok
    xor     eax, eax
.Lx_pin_ok:
    mov     r14, rax                    // r14 = pInMw
    mov     [rsp + 128], r14

    // 2. pChgMw
    mov     rdi, [rsp + 24]
    mov     rsi, [rsp + 32]
    call    .Lx_mul_div_1e9
    test    rax, rax
    jns     .Lx_pchg_ok
    xor     eax, eax
.Lx_pchg_ok:
    mov     r15, rax                    // r15 = pChgMw
    mov     [rsp + 136], r15

    // 3. pBatMw (signed)
    mov     rdi, [rsp + 40]
    mov     rsi, [rsp + 48]
    call    .Lx_mul_div_1e9
    mov     [rsp + 144], rax            // out[2] = pBatMw
    mov     r12, rax                    // r12 = pBatMw

    // 4. pBatOutMw
    xor     edx, edx
    mov     rcx, r12
    neg     rcx
    test    r12, r12
    cmovs   rdx, rcx
    mov     [rsp + 160], rdx            // out[4] = pBatOutMw

    // 5. pSysMw, pLossMw, effPmic, effGlobal
    mov     r8, rdx                     // pSysMw default = pBatOutMw
    mov     r9, -1                      // pLossMw
    mov     r10, -1                     // effPmic
    mov     r11, -1                     // effGlobal
    mov     rax, [rsp + 120]            // flags
    test    rax, 1
    jz      .Lx_store_pm

    cmp     r14, 100
    jle     .Lx_psys_chk

    // effGlobal
    xor     rax, rax
    test    r12, r12
    cmovg   rax, r12
    imul    rax, rax, 1000
    mov     rcx, r14
    shr     rcx, 1
    add     rax, rcx
    cqo
    idiv    r14
    cmp     rax, 1000
    jle     .Lx_eg_ok
    mov     rax, 1000
.Lx_eg_ok:
    mov     r11, rax

    // effPmic if pChgMw > 0
    cmp     r15, 0
    jle     .Lx_psys_chk
    mov     rax, r15
    imul    rax, rax, 1000
    mov     rcx, r14
    shr     rcx, 1
    add     rax, rcx
    cqo
    idiv    r14
    cmp     rax, 1000
    jle     .Lx_ep_ok
    mov     rax, 1000
.Lx_ep_ok:
    mov     r10, rax
    mov     r9, r14
    sub     r9, r15
    test    r9, r9
    jns     .Lx_psys_chk
    xor     r9d, r9d

.Lx_psys_chk:
    cmp     r15, 0
    jle     .Lx_psys_nobuck
    mov     r8, r15
    sub     r8, r12
    test    r8, r8
    jns     .Lx_store_pm
    xor     r8d, r8d
    jmp     .Lx_store_pm

.Lx_psys_nobuck:
    cmp     r14, 0
    jle     .Lx_store_pm
    mov     rax, r14
    imul    rax, rax, 88
    mov     rcx, 100
    cqo
    idiv    rcx
    mov     r8, rax
    sub     r8, r12
    test    r8, r8
    jns     .Lx_nb_loss
    xor     r8d, r8d
.Lx_nb_loss:
    mov     r9, r14
    sub     r9, rax

.Lx_store_pm:
    mov     [rsp + 152], r8             // out[3] = pSysMw
    mov     [rsp + 168], r9             // out[5] = pLossMw
    mov     [rsp + 176], r10            // out[6] = effPmic
    mov     [rsp + 184], r11            // out[7] = effGlobal

    // 6. Input Internal Resistance
    mov     r8, -1
    xor     r9d, r9d
    mov     rax, [rsp + 120]
    test    rax, 2
    jz      .Lx_store_rin

    mov     rdi, [rsp + 0]              // vInUv
    mov     rsi, [rsp + 8]              // iInUa
    mov     rcx, [rsp + 72]             // prevVInUv
    mov     rdx, [rsp + 80]             // prevIInUa
    mov     r10, [rsp + 88]             // prevRInMohm
    cmp     rcx, 0
    jle     .Lx_rin_prev
    cmp     rdx, 0
    jle     .Lx_rin_prev
    mov     rax, rsi
    sub     rax, rdx
    test    rax, rax
    jns     .Lx_rin_di_pos
    neg     rax
.Lx_rin_di_pos:
    cmp     rax, 40000
    jl      .Lx_rin_prev
    mov     r11, rax                    // dI
    mov     rax, rdi
    sub     rax, rcx
    test    rax, rax
    jns     .Lx_rin_dv_pos
    neg     rax
.Lx_rin_dv_pos:
    test    rax, rax
    jz      .Lx_rin_prev
    imul    rax, rax, 1000
    cqo
    idiv    r11
    cmp     rax, 10
    jl      .Lx_rin_prev
    cmp     rax, 5000
    jg      .Lx_rin_prev
    cmp     r10, 0
    jle     .Lx_rin_dfresh
    lea     rcx, [r10 + r10*2]
    add     rax, rcx
    shr     rax, 2
.Lx_rin_dfresh:
    mov     r8, rax
    mov     r9d, 1
    jmp     .Lx_store_rin

.Lx_rin_prev:
    cmp     r10, 0
    jle     .Lx_rin_drop
    mov     r8, r10
    mov     r9d, 1
    jmp     .Lx_store_rin

.Lx_rin_drop:
    cmp     rsi, 100000
    jl      .Lx_store_rin
    mov     rax, [rsp + 16]             // vInMaxUv
    sub     rax, rdi
    cmp     rax, 10000
    jl      .Lx_store_rin
    imul    rax, rax, 1000
    cqo
    idiv    rsi
    cmp     rax, 5
    jl      .Lx_store_rin
    cmp     rax, 5000
    jg      .Lx_store_rin
    mov     r8, rax
    mov     r9d, 2

.Lx_store_rin:
    mov     [rsp + 192], r8             // out[8]
    mov     [rsp + 200], r9             // out[9]

    // 7. Battery Internal Resistance
    mov     r8, -1
    xor     r9d, r9d
    mov     rax, [rsp + 64]             // rBatFgUohm
    cmp     rax, 1000
    jl      .Lx_rbat_ocv
    add     rax, 500
    mov     rcx, 1000
    cqo
    idiv    rcx
    mov     r8, rax
    mov     r9d, 1
    jmp     .Lx_store_rbat

.Lx_rbat_ocv:
    mov     rdi, [rsp + 40]             // vBatUv
    mov     rsi, [rsp + 48]             // iBatUa
    mov     rcx, [rsp + 56]             // vOcvUv
    cmp     rcx, 0
    jle     .Lx_rbat_dyn
    mov     r11, rsi
    test    r11, r11
    jns     .Lx_rbat_ib_pos
    neg     r11
.Lx_rbat_ib_pos:
    cmp     r11, 80000
    jl      .Lx_rbat_dyn
    mov     rax, rdi
    sub     rax, rcx
    test    rax, rax
    jns     .Lx_rbat_dv_pos
    neg     rax
.Lx_rbat_dv_pos:
    imul    rax, rax, 1000
    cqo
    idiv    r11
    cmp     rax, 5
    jl      .Lx_rbat_dyn
    cmp     rax, 5000
    jg      .Lx_rbat_dyn
    mov     r8, rax
    mov     r9d, 2
    jmp     .Lx_store_rbat

.Lx_rbat_dyn:
    mov     rdi, [rsp + 40]
    mov     rsi, [rsp + 48]
    mov     rcx, [rsp + 96]             // prevVBatUv
    mov     rdx, [rsp + 104]            // prevIBatUa
    mov     r10, [rsp + 112]            // prevRBatMohm
    cmp     rcx, 0
    jle     .Lx_rbat_keep
    mov     r11, rsi
    sub     r11, rdx
    test    r11, r11
    jns     .Lx_rbat_di_pos
    neg     r11
.Lx_rbat_di_pos:
    cmp     r11, 80000
    jl      .Lx_rbat_keep
    mov     rax, rdi
    sub     rax, rcx
    test    rax, rax
    jns     .Lx_rbat_dv2_pos
    neg     rax
.Lx_rbat_dv2_pos:
    test    rax, rax
    jz      .Lx_rbat_keep
    imul    rax, rax, 1000
    cqo
    idiv    r11
    cmp     rax, 10
    jl      .Lx_rbat_keep
    cmp     rax, 3000
    jg      .Lx_rbat_keep
    cmp     r10, 0
    jle     .Lx_rbat_dfresh
    lea     rcx, [r10 + r10*2]
    add     rax, rcx
    shr     rax, 2
.Lx_rbat_dfresh:
    mov     r8, rax
    mov     r9d, 3
    jmp     .Lx_store_rbat

.Lx_rbat_keep:
    cmp     r10, 0
    jle     .Lx_store_rbat
    mov     r8, r10
    mov     r9d, 3

.Lx_store_rbat:
    mov     [rsp + 208], r8             // out[10]
    mov     [rsp + 216], r9             // out[11]

    // SetLongArrayRegion (offset 1696)
    mov     rax, [rbx]
    mov     rdi, rbx
    mov     rsi, r13
    xor     edx, edx
    mov     ecx, 12
    lea     r8, [rsp + 128]
    call    qword ptr [rax + 1696]

    xor     eax, eax
    add     rsp, 264
    pop     r15
    pop     r14
    pop     r13
    pop     r12
    pop     rbx
    pop     rbp
    ret

.Lx_cerr:
    mov     eax, -1
    add     rsp, 264
    pop     r15
    pop     r14
    pop     r13
    pop     r12
    pop     rbx
    pop     rbp
    ret
.size Java_com_reborn_power_NativeCore_nativeComputeTelemetry, .-Java_com_reborn_power_NativeCore_nativeComputeTelemetry

.section .note.GNU-stack,"",@progbits
// ---- Additional pure x86_64 ASM functions ----
.text
.align 16

// int nativeReadCpuLoadPct(int coreCount, long[] maxFreqs) -> -1 fallback or ASM
.global Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct
.type Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct, @function
Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct:
    mov     eax, -1
    ret
.size Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct, .-Java_com_reborn_power_NativeCore_nativeReadCpuLoadPct

// void nativePackHistory24(long[] f13, byte[] out24)
.global Java_com_reborn_power_NativeCore_nativePackHistory24
.type Java_com_reborn_power_NativeCore_nativePackHistory24, @function
Java_com_reborn_power_NativeCore_nativePackHistory24:
    push    rbp
    mov     rbp, rsp
    push    rbx
    push    r12
    push    r13
    sub     rsp, 152                    // [rsp+0..103]: f[13], [rsp+112..135]: out[24]
    test    rdx, rdx
    jz      .Lxp_ret
    test    rcx, rcx
    jz      .Lxp_ret
    mov     rbx, rdi
    mov     r12, rdx
    mov     r13, rcx

    mov     rax, [rbx]
    mov     rdi, rbx
    mov     rsi, r12
    xor     edx, edx
    mov     ecx, 13
    mov     r8, rsp
    call    qword ptr [rax + 1632]

    mov     eax, [rsp + 0]
    mov     [rsp + 112], eax
    mov     ax, [rsp + 8]
    mov     [rsp + 116], ax
    mov     ax, [rsp + 16]
    mov     [rsp + 118], ax
    mov     ax, [rsp + 24]
    mov     [rsp + 120], ax
    mov     ax, [rsp + 32]
    mov     [rsp + 122], ax
    mov     ax, [rsp + 40]
    mov     [rsp + 124], ax
    mov     ax, [rsp + 48]
    mov     [rsp + 126], ax
    mov     ax, [rsp + 56]
    mov     [rsp + 128], ax
    mov     ax, [rsp + 64]
    mov     [rsp + 130], ax
    mov     al, [rsp + 72]
    mov     [rsp + 132], al
    mov     al, [rsp + 80]
    mov     [rsp + 133], al
    mov     al, [rsp + 88]
    mov     [rsp + 134], al
    mov     al, [rsp + 96]
    mov     [rsp + 135], al

    mov     rax, [rbx]
    mov     rdi, rbx
    mov     rsi, r13
    xor     edx, edx
    mov     ecx, 24
    lea     r8, [rsp + 112]
    call    qword ptr [rax + 1664]

.Lxp_ret:
    add     rsp, 152
    pop     r13
    pop     r12
    pop     rbx
    pop     rbp
    ret
.size Java_com_reborn_power_NativeCore_nativePackHistory24, .-Java_com_reborn_power_NativeCore_nativePackHistory24

// void nativeComputeFlowPts(float x1, float y1, float x2, float y2, float phase, int rev, int count, float[] outPts)
// SysV x86_64: rdi=env, rsi=cls, xmm0=x1, xmm1=y1, xmm2=x2, xmm3=y2, xmm4=phase, edx=rev, ecx=count, r8=outPts
.global Java_com_reborn_power_NativeCore_nativeComputeFlowPts
.type Java_com_reborn_power_NativeCore_nativeComputeFlowPts, @function
Java_com_reborn_power_NativeCore_nativeComputeFlowPts:
    push    rbp
    mov     rbp, rsp
    push    rbx
    push    r12
    push    r13
    sub     rsp, 56
    test    r8, r8
    jz      .Lxf_ret
    cmp     ecx, 1
    jl      .Lxf_ret
    cmp     ecx, 6
    jle     .Lxf_cnt_ok
    mov     ecx, 6
.Lxf_cnt_ok:
    mov     rbx, rdi
    mov     r12, r8
    mov     r13d, ecx                   // count (1..6)

    movss   xmm5, xmm0
    addss   xmm5, xmm2
    mulss   xmm5, dword ptr [rip + .Lxf_half]

    // invCount = 1.0 / count stored at [rsp+48]
    movss   xmm6, dword ptr [rip + .Lxf_one]
    cvtsi2ss xmm7, r13d
    divss   xmm6, xmm7
    movss   dword ptr [rsp + 48], xmm6

    xor     r9d, r9d                    // i = 0..count-1
.Lxf_loop:
    cmp     r9d, r13d
    jge     .Lxf_write
    cvtsi2ss xmm6, r9d
    mulss   xmm6, dword ptr [rsp + 48]
    addss   xmm6, xmm4
    comiss  xmm6, dword ptr [rip + .Lxf_one]
    jb      .Lxf_tok
    subss   xmm6, dword ptr [rip + .Lxf_one]
.Lxf_tok:
    test    edx, 1
    jz      .Lxf_norev
    movss   xmm7, dword ptr [rip + .Lxf_one]
    subss   xmm7, xmm6
    movss   xmm6, xmm7
.Lxf_norev:
    test    edx, 2
    jz      .Lxf_bezier
    movss   xmm7, xmm2
    subss   xmm7, xmm0
    mulss   xmm7, xmm6
    addss   xmm7, xmm0
    movss   dword ptr [rsp + r9*8], xmm7
    movss   xmm7, xmm3
    subss   xmm7, xmm1
    mulss   xmm7, xmm6
    addss   xmm7, xmm1
    movss   dword ptr [rsp + r9*8 + 4], xmm7
    inc     r9d
    jmp     .Lxf_loop
.Lxf_bezier:
    movss   xmm7, dword ptr [rip + .Lxf_one]
    subss   xmm7, xmm6
    movss   xmm8, xmm7
    mulss   xmm8, xmm7
    movss   xmm9, xmm6
    mulss   xmm9, xmm6
    movss   xmm10, xmm8
    mulss   xmm10, xmm7
    movss   xmm11, xmm9
    mulss   xmm11, xmm6
    movss   xmm12, dword ptr [rip + .Lxf_three]
    mulss   xmm12, xmm8
    mulss   xmm12, xmm6
    movss   xmm13, dword ptr [rip + .Lxf_three]
    mulss   xmm13, xmm7
    mulss   xmm13, xmm9

    movss   xmm14, xmm10
    mulss   xmm14, xmm0
    movss   xmm15, xmm12
    addss   xmm15, xmm13
    mulss   xmm15, xmm5
    addss   xmm14, xmm15
    movss   xmm15, xmm11
    mulss   xmm15, xmm2
    addss   xmm14, xmm15
    movss   dword ptr [rsp + r9*8], xmm14

    movss   xmm14, xmm10
    addss   xmm14, xmm12
    mulss   xmm14, xmm1
    movss   xmm15, xmm13
    addss   xmm15, xmm11
    mulss   xmm15, xmm3
    addss   xmm14, xmm15
    movss   dword ptr [rsp + r9*8 + 4], xmm14

    inc     r9d
    jmp     .Lxf_loop

.Lxf_write:
    mov     rax, [rbx]
    mov     rdi, rbx
    mov     rsi, r12
    xor     edx, edx
    lea     ecx, [r13d * 2]
    mov     r8, rsp
    call    qword ptr [rax + 1704]

.Lxf_ret:
    add     rsp, 56
    pop     r13
    pop     r12
    pop     rbx
    pop     rbp
    ret

.align 4
.Lxf_half:  .float 0.5
.Lxf_one:   .float 1.0
.Lxf_three: .float 3.0
.size Java_com_reborn_power_NativeCore_nativeComputeFlowPts, .-Java_com_reborn_power_NativeCore_nativeComputeFlowPts

.global Java_com_reborn_power_NativeCore_nativeQueryHistory
.type Java_com_reborn_power_NativeCore_nativeQueryHistory, @function
Java_com_reborn_power_NativeCore_nativeQueryHistory:
    mov     eax, -1
    ret
.size Java_com_reborn_power_NativeCore_nativeQueryHistory, .-Java_com_reborn_power_NativeCore_nativeQueryHistory

.global Java_com_reborn_power_NativeCore_nativeEstimateSubsystems
.type Java_com_reborn_power_NativeCore_nativeEstimateSubsystems, @function
Java_com_reborn_power_NativeCore_nativeEstimateSubsystems:
    mov     eax, -1
    ret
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
    xor     eax, eax
    ret

