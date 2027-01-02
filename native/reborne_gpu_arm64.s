// Reborne Pure-ASM Hardware-Accelerated OpenGL ES 2.0 / EGL Backend (AArch64)
// Zero Java Views, zero Skia, zero external deps — links only system libEGL + libGLESv2.
// Single unified SDF + GL_ALPHA font-atlas shader => ~1-2 GPU draw calls per frame!
// Graceful automatic fallback to the NEON/SDF CPU rasterizer if EGL init ever fails.

.text
.align 4

// EGL constants (verified against NDK API 26 EGL/egl.h)
.equ EGL_DEFAULT_DISPLAY,        0
.equ EGL_NO_DISPLAY,             0
.equ EGL_NO_CONTEXT,             0
.equ EGL_NO_SURFACE,             0
.equ EGL_ALPHA_SIZE,             0x3021
.equ EGL_BLUE_SIZE,              0x3022
.equ EGL_GREEN_SIZE,             0x3023
.equ EGL_RED_SIZE,               0x3024
.equ EGL_SURFACE_TYPE,           0x3033
.equ EGL_WINDOW_BIT,             0x0004
.equ EGL_RENDERABLE_TYPE,        0x3040
.equ EGL_OPENGL_ES2_BIT,         0x0004
.equ EGL_CONTEXT_CLIENT_VERSION, 0x3098
.equ EGL_NONE,                   0x3038

// GLES 2.0 constants (verified against NDK API 26 GLES2/gl2.h)
.equ GL_COLOR_BUFFER_BIT,        0x4000
.equ GL_FALSE,                   0
.equ GL_TRIANGLES,               0x0004
.equ GL_SRC_ALPHA,               0x0302
.equ GL_ONE_MINUS_SRC_ALPHA,     0x0303
.equ GL_TEXTURE_2D,              0x0DE1
.equ GL_BLEND,                   0x0BE2
.equ GL_SCISSOR_TEST,            0x0C11
.equ GL_UNPACK_ALIGNMENT,        0x0CF5
.equ GL_UNSIGNED_BYTE,           0x1401
.equ GL_UNSIGNED_SHORT,          0x1403
.equ GL_FLOAT,                   0x1406
.equ GL_ALPHA,                   0x1906
.equ GL_FRAGMENT_SHADER,         0x8B30
.equ GL_VERTEX_SHADER,           0x8B31
.equ GL_COMPILE_STATUS,          0x8B81
.equ GL_LINK_STATUS,             0x8B82
.equ GL_NEAREST,                 0x2600
.equ GL_TEXTURE_MAG_FILTER,      0x2800
.equ GL_TEXTURE_MIN_FILTER,      0x2801
.equ GL_TEXTURE_WRAP_S,          0x2802
.equ GL_TEXTURE_WRAP_T,          0x2803
.equ GL_TEXTURE0,                0x84C0
.equ GL_CLAMP_TO_EDGE,           0x812F
.equ GL_ARRAY_BUFFER,            0x8892
.equ GL_ELEMENT_ARRAY_BUFFER,    0x8893
.equ GL_STREAM_DRAW,             0x88E0
.equ GL_STATIC_DRAW,             0x88E4

// Batch limits
.equ MAX_QUADS,                  4096
.equ VERT_SIZE,                  44      // aPos(8)+aLocal(8)+aCol(4)+aCol2(4)+aParam(16)+aMode(4)
.equ QUAD_BYTES,                 176     // 4 * VERT_SIZE
.equ ATLAS_DIM,                  1024

// ============================================================================
// Internal helper: compile_shader(w0=type, x1=srcPtr) -> w0=shaderId (0 fail)
// ============================================================================
.type compile_shader, %function
compile_shader:
    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    str     x1, [sp, #32]               // const char* ptr array of length 1

    bl      glCreateShader
    cbz     w0, .Lcs_ret
    mov     w19, w0

    mov     w0, w19
    mov     w1, #1
    add     x2, sp, #32
    mov     x3, #0
    bl      glShaderSource

    mov     w0, w19
    bl      glCompileShader

    str     wzr, [sp, #40]
    mov     w0, w19
    mov     w1, #GL_COMPILE_STATUS
    add     x2, sp, #40
    bl      glGetShaderiv

    ldr     w9, [sp, #40]
    cbnz    w9, .Lcs_ok
    mov     w0, w19
    bl      glDeleteShader
    mov     w0, #0
    b       .Lcs_ret
.Lcs_ok:
    mov     w0, w19
.Lcs_ret:
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #48
    ret
.size compile_shader, .-compile_shader

// ============================================================================
// Internal helper: gpu_build_ibo() — fills g_gpu_ibo with quad triangle indices
// [b+0, b+1, b+2, b+2, b+1, b+3] for b = 0, 4, 8, ...
// ============================================================================
.type gpu_build_ibo, %function
gpu_build_ibo:
    adrp    x0, g_gpu_ibo
    add     x0, x0, :lo12:g_gpu_ibo
    mov     w1, #0                      // quad idx
    mov     w2, #MAX_QUADS
.Libo_lp:
    lsl     w3, w1, #2                  // base vertex = i * 4
    strh    w3, [x0], #2
    add     w4, w3, #1
    strh    w4, [x0], #2
    add     w5, w3, #2
    strh    w5, [x0], #2
    strh    w5, [x0], #2
    strh    w4, [x0], #2
    add     w6, w3, #3
    strh    w6, [x0], #2
    add     w1, w1, #1
    cmp     w1, w2
    blt     .Libo_lp
    ret
.size gpu_build_ibo, .-gpu_build_ibo

// ============================================================================
// Internal helper: gpu_upload_atlas()
// Shelf-packs 7x128 glyphs from g_font_pixels into 1024x1024 GL_ALPHA texture
// and records (tx, ty) in g_gpu_glyph_uv[7*128].
// ============================================================================
.global gpu_upload_atlas
.hidden gpu_upload_atlas
.type gpu_upload_atlas, %function
gpu_upload_atlas:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    stp     x25, x26, [sp, #64]
    stp     x27, x28, [sp, #80]

    adrp    x9, g_font_ready
    ldr     w9, [x9, :lo12:g_font_ready]
    cbz     w9, .Lua_ret

    // Clear 1 MB scratch staging texture g_gpu_atlas_tmp with NEON
    adrp    x19, g_gpu_atlas_tmp
    add     x19, x19, :lo12:g_gpu_atlas_tmp
    movi    v0.16b, #0
    mov     x0, x19
    mov     w1, #(ATLAS_DIM * ATLAS_DIM / 64)
.Lua_clr:
    stp     q0, q0, [x0], #32
    stp     q0, q0, [x0], #32
    subs    w1, w1, #1
    bne     .Lua_clr

    // Initialize g_gpu_glyph_uv to 0xFFFFFFFF (invalid marker)
    adrp    x20, g_gpu_glyph_uv
    add     x20, x20, :lo12:g_gpu_glyph_uv
    mov     w9, #-1
    mov     x0, x20
    mov     w1, #(7 * 128)
.Lua_uv_clr:
    str     w9, [x0], #4
    subs    w1, w1, #1
    bne     .Lua_uv_clr

    adrp    x21, g_font_metrics
    add     x21, x21, :lo12:g_font_metrics
    adrp    x22, g_font_pixels
    add     x22, x22, :lo12:g_font_pixels

    mov     w23, #1                     // curX (1px pad)
    mov     w24, #1                     // curY (1px pad)
    mov     w25, #0                     // shelfH
    mov     w26, #0                     // glyph index 0 .. 895
    mov     w27, #(7 * 128)

.Lua_glp:
    cmp     w26, w27
    bge     .Lua_upload
    add     x9, x21, w26, uxtw #4
    ldr     w10, [x9, #0]               // src offset
    ldrh    w11, [x9, #4]               // gw
    ldrh    w12, [x9, #6]               // gh
    cbz     w11, .Lua_gnext
    cbz     w12, .Lua_gnext

    // Wrap shelf if curX + gw + 1 > 1024
    add     w13, w23, w11
    add     w13, w13, #1
    cmp     w13, #ATLAS_DIM
    ble     .Lua_fit_x
    mov     w23, #1
    add     w24, w24, w25
    add     w24, w24, #1
    mov     w25, #0
.Lua_fit_x:
    add     w13, w24, w12
    add     w13, w13, #1
    cmp     w13, #ATLAS_DIM
    bgt     .Lua_gnext                  // atlas full (won't happen)

    // Store (curX, curY) into g_gpu_glyph_uv[g]
    add     x14, x20, w26, uxtw #2
    strh    w23, [x14, #0]
    strh    w24, [x14, #2]

    // Copy gw x gh bytes from g_font_pixels + off to g_gpu_atlas_tmp[curY..][curX..]
    add     x14, x22, w10, uxtw         // src
    lsl     w15, w24, #10               // curY * 1024
    add     w15, w15, w23               // + curX
    add     x15, x19, w15, uxtw         // dst
    mov     w16, w12                    // rows left
.Lua_ry:
    mov     x17, x15
    mov     w28, w11                    // cols left
.Lua_rx:
    ldrb    w0, [x14], #1
    strb    w0, [x17], #1
    subs    w28, w28, #1
    bne     .Lua_rx
    add     x15, x15, #ATLAS_DIM
    subs    w16, w16, #1
    bne     .Lua_ry

    add     w23, w23, w11
    add     w23, w23, #1
    cmp     w12, w25
    csel    w25, w12, w25, gt

.Lua_gnext:
    add     w26, w26, #1
    b       .Lua_glp

.Lua_upload:
    adrp    x9, g_gpu_tex
    add     x9, x9, :lo12:g_gpu_tex
    ldr     w0, [x9]
    cbnz    w0, .Lua_bind
    mov     w0, #1
    mov     x1, x9
    bl      glGenTextures
    adrp    x9, g_gpu_tex
    ldr     w0, [x9, :lo12:g_gpu_tex]
.Lua_bind:
    mov     w1, w0
    mov     w0, #GL_TEXTURE_2D
    bl      glBindTexture

    mov     w0, #GL_UNPACK_ALIGNMENT
    mov     w1, #1
    bl      glPixelStorei

    mov     w0, #GL_TEXTURE_2D
    mov     w1, #GL_TEXTURE_MIN_FILTER
    mov     w2, #GL_NEAREST
    bl      glTexParameteri
    mov     w0, #GL_TEXTURE_2D
    mov     w1, #GL_TEXTURE_MAG_FILTER
    mov     w2, #GL_NEAREST
    bl      glTexParameteri
    mov     w0, #GL_TEXTURE_2D
    mov     w1, #GL_TEXTURE_WRAP_S
    mov     w2, #GL_CLAMP_TO_EDGE
    bl      glTexParameteri
    mov     w0, #GL_TEXTURE_2D
    mov     w1, #GL_TEXTURE_WRAP_T
    mov     w2, #GL_CLAMP_TO_EDGE
    bl      glTexParameteri

    mov     w0, #GL_TEXTURE_2D
    mov     w1, #0
    mov     w2, #GL_ALPHA
    mov     w3, #ATLAS_DIM
    mov     w4, #ATLAS_DIM
    mov     w5, #0
    mov     w6, #GL_ALPHA
    mov     w7, #GL_UNSIGNED_BYTE
    sub     sp, sp, #16
    str     x19, [sp, #0]
    bl      glTexImage2D
    add     sp, sp, #16

    adrp    x9, g_gpu_atlas_ok
    mov     w10, #1
    str     w10, [x9, :lo12:g_gpu_atlas_ok]

.Lua_ret:
    ldp     x27, x28, [sp, #80]
    ldp     x25, x26, [sp, #64]
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret
.size gpu_upload_atlas, .-gpu_upload_atlas

// ============================================================================
// gpu_init(x0=ANativeWindow*, w1=bufW, w2=bufH) -> w0 = 1 ok, 0 fallback CPU
// Initializes (or re-binds) EGL display/context/window surface & GLES2 program.
// ============================================================================
.global gpu_init
.hidden gpu_init
.type gpu_init, %function
gpu_init:
    stp     x29, x30, [sp, #-96]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     x21, x22, [sp, #32]
    stp     x23, x24, [sp, #48]
    sub     sp, sp, #32

    mov     x19, x0                     // ANativeWindow*
    mov     w20, w1                     // bufW
    mov     w21, w2                     // bufH

    // Clear active flag until everything succeeds
    adrp    x9, g_gpu_active
    str     wzr, [x9, :lo12:g_gpu_active]

    cbz     x19, .Lgi_fail

    // Destroy old EGLSurface if any
    bl      gpu_destroy_surface

    // 1) Display + Context (created once and reused across resizes/resumes)
    adrp    x9, g_egl_display
    ldr     x22, [x9, :lo12:g_egl_display]
    cbnz    x22, .Lgi_have_ctx

    mov     x0, #EGL_DEFAULT_DISPLAY
    bl      eglGetDisplay
    cbz     x0, .Lgi_fail
    mov     x22, x0

    mov     x0, x22
    mov     x1, #0
    mov     x2, #0
    bl      eglInitialize
    cbz     w0, .Lgi_fail

    // Choose RGBA8888 GLES2 window config
    adrp    x1, .Legl_cfg_attr
    add     x1, x1, :lo12:.Legl_cfg_attr
    adrp    x2, g_egl_config
    add     x2, x2, :lo12:g_egl_config
    mov     w3, #1
    add     x4, sp, #0                  // numConfigs
    mov     x0, x22
    bl      eglChooseConfig
    cbz     w0, .Lgi_fail
    ldr     w9, [sp, #0]
    cmp     w9, #1
    blt     .Lgi_fail

    adrp    x9, g_egl_config
    ldr     x1, [x9, :lo12:g_egl_config]
    mov     x0, x22
    mov     x2, #EGL_NO_CONTEXT
    adrp    x3, .Legl_ctx_attr
    add     x3, x3, :lo12:.Legl_ctx_attr
    bl      eglCreateContext
    cbz     x0, .Lgi_fail
    mov     x23, x0

    adrp    x9, g_egl_display
    str     x22, [x9, :lo12:g_egl_display]
    adrp    x9, g_egl_context
    str     x23, [x9, :lo12:g_egl_context]
    b       .Lgi_surf

.Lgi_have_ctx:
    adrp    x9, g_egl_context
    ldr     x23, [x9, :lo12:g_egl_context]
    cbz     x23, .Lgi_fail

.Lgi_surf:
    adrp    x9, g_egl_config
    ldr     x1, [x9, :lo12:g_egl_config]
    mov     x0, x22
    mov     x2, x19
    mov     x3, #0
    bl      eglCreateWindowSurface
    cbz     x0, .Lgi_fail
    mov     x24, x0
    adrp    x9, g_egl_surface
    str     x24, [x9, :lo12:g_egl_surface]

    mov     x0, x22
    mov     x1, x24
    mov     x2, x24
    mov     x3, x23
    bl      eglMakeCurrent
    cbz     w0, .Lgi_fail

    // Sync swap interval (clean VSync on scroll, zero tearing)
    mov     x0, x22
    mov     w1, #1
    bl      eglSwapInterval

    // Build shader program + IBO once
    adrp    x9, g_gpu_prog
    ldr     w9, [x9, :lo12:g_gpu_prog]
    cbnz    w9, .Lgi_have_prog

    mov     w0, #GL_VERTEX_SHADER
    adrp    x1, .Lvert_src
    add     x1, x1, :lo12:.Lvert_src
    bl      compile_shader
    cbz     w0, .Lgi_fail
    mov     w19, w0                     // vs

    mov     w0, #GL_FRAGMENT_SHADER
    adrp    x1, .Lfrag_src
    add     x1, x1, :lo12:.Lfrag_src
    bl      compile_shader
    cbz     w0, .Lgi_fail
    str     w0, [sp, #4]                // fs

    bl      glCreateProgram
    cbz     w0, .Lgi_fail
    mov     w24, w0                     // prog

    mov     w0, w24
    mov     w1, w19
    bl      glAttachShader
    mov     w0, w24
    ldr     w1, [sp, #4]
    bl      glAttachShader

    // Bind exact attribute indices 0..5 before linking!
    mov     w0, w24
    mov     w1, #0
    adrp    x2, .La_pos
    add     x2, x2, :lo12:.La_pos
    bl      glBindAttribLocation
    mov     w0, w24
    mov     w1, #1
    adrp    x2, .La_local
    add     x2, x2, :lo12:.La_local
    bl      glBindAttribLocation
    mov     w0, w24
    mov     w1, #2
    adrp    x2, .La_col
    add     x2, x2, :lo12:.La_col
    bl      glBindAttribLocation
    mov     w0, w24
    mov     w1, #3
    adrp    x2, .La_col2
    add     x2, x2, :lo12:.La_col2
    bl      glBindAttribLocation
    mov     w0, w24
    mov     w1, #4
    adrp    x2, .La_param
    add     x2, x2, :lo12:.La_param
    bl      glBindAttribLocation
    mov     w0, w24
    mov     w1, #5
    adrp    x2, .La_mode
    add     x2, x2, :lo12:.La_mode
    bl      glBindAttribLocation

    mov     w0, w24
    bl      glLinkProgram

    str     wzr, [sp, #8]
    mov     w0, w24
    mov     w1, #GL_LINK_STATUS
    add     x2, sp, #8
    bl      glGetProgramiv
    ldr     w9, [sp, #8]
    cbz     w9, .Lgi_fail

    // Clean up shader objects
    mov     w0, w19
    bl      glDeleteShader
    ldr     w0, [sp, #4]
    bl      glDeleteShader

    adrp    x9, g_gpu_prog
    str     w24, [x9, :lo12:g_gpu_prog]

    mov     w0, w24
    adrp    x1, .Lu_inv_scr
    add     x1, x1, :lo12:.Lu_inv_scr
    bl      glGetUniformLocation
    adrp    x9, g_gpu_u_invscr
    str     w0, [x9, :lo12:g_gpu_u_invscr]

    mov     w0, w24
    adrp    x1, .Lu_atlas
    add     x1, x1, :lo12:.Lu_atlas
    bl      glGetUniformLocation
    adrp    x9, g_gpu_u_atlas
    str     w0, [x9, :lo12:g_gpu_u_atlas]

    bl      gpu_build_ibo

    // Create static GPU IBO (GL_ELEMENT_ARRAY_BUFFER) + streaming VBO (GL_ARRAY_BUFFER)
    // Eliminates per-frame CPU driver index/vertex validation & copies on Mali/Adreno!
    adrp    x1, g_gpu_ibo_id
    add     x1, x1, :lo12:g_gpu_ibo_id
    mov     w0, #1
    bl      glGenBuffers
    adrp    x9, g_gpu_ibo_id
    ldr     w1, [x9, :lo12:g_gpu_ibo_id]
    mov     w0, #GL_ELEMENT_ARRAY_BUFFER
    bl      glBindBuffer
    mov     w0, #GL_ELEMENT_ARRAY_BUFFER
    mov     x1, #(MAX_QUADS * 6 * 2)
    adrp    x2, g_gpu_ibo
    add     x2, x2, :lo12:g_gpu_ibo
    mov     w3, #GL_STATIC_DRAW
    bl      glBufferData

    adrp    x1, g_gpu_vbo_id
    add     x1, x1, :lo12:g_gpu_vbo_id
    mov     w0, #1
    bl      glGenBuffers
    adrp    x9, g_gpu_vbo_id
    ldr     w1, [x9, :lo12:g_gpu_vbo_id]
    mov     w0, #GL_ARRAY_BUFFER
    bl      glBindBuffer
    mov     w0, #GL_ARRAY_BUFFER
    mov     x1, #(MAX_QUADS * QUAD_BYTES)
    mov     x2, #0
    mov     w3, #GL_STREAM_DRAW
    bl      glBufferData

.Lgi_have_prog:
    // Upload atlas now if already ready
    adrp    x9, g_gpu_atlas_ok
    ldr     w9, [x9, :lo12:g_gpu_atlas_ok]
    cbnz    w9, .Lgi_done_atlas
    bl      gpu_upload_atlas
.Lgi_done_atlas:

    // Save viewport size & configure static GL state
    adrp    x9, g_gpu_w
    str     w20, [x9, :lo12:g_gpu_w]
    adrp    x9, g_gpu_h
    str     w21, [x9, :lo12:g_gpu_h]

    mov     w0, #0
    mov     w1, #0
    mov     w2, w20
    mov     w3, w21
    bl      glViewport

    mov     w0, #GL_BLEND
    bl      glEnable
    mov     w0, #GL_SRC_ALPHA
    mov     w1, #GL_ONE_MINUS_SRC_ALPHA
    bl      glBlendFunc
    mov     w0, #GL_SCISSOR_TEST
    bl      glEnable

    adrp    x9, g_gpu_active
    mov     w10, #1
    str     w10, [x9, :lo12:g_gpu_active]

    mov     w0, #1
    b       .Lgi_ret

.Lgi_fail:
    adrp    x9, g_gpu_active
    str     wzr, [x9, :lo12:g_gpu_active]
    mov     w0, #0
.Lgi_ret:
    add     sp, sp, #32
    ldp     x23, x24, [sp, #48]
    ldp     x21, x22, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #96
    ret
.size gpu_init, .-gpu_init

// ============================================================================
// gpu_destroy_surface() — releases EGLSurface (keeps EGLContext alive)
// ============================================================================
.global gpu_destroy_surface
.hidden gpu_destroy_surface
.type gpu_destroy_surface, %function
gpu_destroy_surface:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]

    adrp    x9, g_gpu_active
    str     wzr, [x9, :lo12:g_gpu_active]

    adrp    x9, g_egl_display
    ldr     x19, [x9, :lo12:g_egl_display]
    cbz     x19, .Lgds_ret

    adrp    x9, g_egl_surface
    ldr     x20, [x9, :lo12:g_egl_surface]
    cbz     x20, .Lgds_ret
    str     xzr, [x9, :lo12:g_egl_surface]

    mov     x0, x19
    mov     x1, #EGL_NO_SURFACE
    mov     x2, #EGL_NO_SURFACE
    mov     x3, #EGL_NO_CONTEXT
    bl      eglMakeCurrent

    mov     x0, x19
    mov     x1, x20
    bl      eglDestroySurface

.Lgds_ret:
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret
.size gpu_destroy_surface, .-gpu_destroy_surface

// ============================================================================
// gpu_begin_frame(x19=ctx, w0=bufW, w1=bufH) -> w0=1 ready, 0 inactive
// ============================================================================
.global gpu_begin_frame
.hidden gpu_begin_frame
.type gpu_begin_frame, %function
gpu_begin_frame:
    stp     x29, x30, [sp, #-32]!
    mov     x29, sp
    stp     x20, x21, [sp, #16]

    adrp    x9, g_gpu_active
    ldr     w9, [x9, :lo12:g_gpu_active]
    cbz     w9, .Lgbf_no

    mov     w20, w0                     // bufW
    mov     w21, w1                     // bufH

    // Lazy upload font atlas if fonts arrived after gpu_init
    adrp    x9, g_gpu_atlas_ok
    ldr     w9, [x9, :lo12:g_gpu_atlas_ok]
    cbnz    w9, .Lgbf_atlas_ok
    bl      gpu_upload_atlas
.Lgbf_atlas_ok:

    // Bind program & static uniforms once per frame
    adrp    x9, g_gpu_prog
    ldr     w0, [x9, :lo12:g_gpu_prog]
    bl      glUseProgram

    adrp    x9, g_gpu_u_invscr
    ldr     w0, [x9, :lo12:g_gpu_u_invscr]
    fmov    s0, #2.0
    scvtf   s2, w20
    fdiv    s0, s0, s2                  // +2.0 / W
    fmov    s1, #-2.0
    scvtf   s2, w21
    fdiv    s1, s1, s2                  // -2.0 / H
    bl      glUniform2f

    mov     w0, #GL_TEXTURE0
    bl      glActiveTexture
    mov     w0, #GL_TEXTURE_2D
    adrp    x9, g_gpu_tex
    ldr     w1, [x9, :lo12:g_gpu_tex]
    bl      glBindTexture
    adrp    x9, g_gpu_u_atlas
    ldr     w0, [x9, :lo12:g_gpu_u_atlas]
    mov     w1, #0
    bl      glUniform1i

    // Update viewport & reset scissor to full surface
    adrp    x9, g_gpu_w
    str     w20, [x9, :lo12:g_gpu_w]
    adrp    x9, g_gpu_h
    str     w21, [x9, :lo12:g_gpu_h]
    mov     w0, #0
    mov     w1, #0
    mov     w2, w20
    mov     w3, w21
    bl      glViewport
    mov     w0, #0
    mov     w1, #0
    mov     w2, w20
    mov     w3, w21
    bl      glScissor

    adrp    x9, g_gpu_clip_top
    str     wzr, [x9, :lo12:g_gpu_clip_top]
    adrp    x9, g_gpu_clip_bot
    str     w21, [x9, :lo12:g_gpu_clip_bot]
    adrp    x9, g_gpu_quad_cnt
    str     wzr, [x9, :lo12:g_gpu_quad_cnt]

    // Bind VBO + IBO and enable vertex attrib arrays ONCE per frame (zero per-flush overhead!)
    adrp    x9, g_gpu_vbo_id
    ldr     w1, [x9, :lo12:g_gpu_vbo_id]
    mov     w0, #GL_ARRAY_BUFFER
    bl      glBindBuffer
    adrp    x9, g_gpu_ibo_id
    ldr     w1, [x9, :lo12:g_gpu_ibo_id]
    mov     w0, #GL_ELEMENT_ARRAY_BUFFER
    bl      glBindBuffer

    mov     w0, #0
    bl      glEnableVertexAttribArray
    mov     w0, #1
    bl      glEnableVertexAttribArray
    mov     w0, #2
    bl      glEnableVertexAttribArray
    mov     w0, #3
    bl      glEnableVertexAttribArray
    mov     w0, #4
    bl      glEnableVertexAttribArray
    mov     w0, #5
    bl      glEnableVertexAttribArray

    mov     w0, #0                      // aPos: 2 float @ +0
    mov     w1, #2
    mov     w2, #GL_FLOAT
    mov     w3, #GL_FALSE
    mov     w4, #VERT_SIZE
    mov     x5, #0
    bl      glVertexAttribPointer
    mov     w0, #1                      // aLocal: 2 float @ +8
    mov     w1, #2
    mov     w2, #GL_FLOAT
    mov     w3, #GL_FALSE
    mov     w4, #VERT_SIZE
    mov     x5, #8
    bl      glVertexAttribPointer
    mov     w0, #2                      // aCol: 4 ubyte norm @ +16
    mov     w1, #4
    mov     w2, #GL_UNSIGNED_BYTE
    mov     w3, #1
    mov     w4, #VERT_SIZE
    mov     x5, #16
    bl      glVertexAttribPointer
    mov     w0, #3                      // aCol2: 4 ubyte norm @ +20
    mov     w1, #4
    mov     w2, #GL_UNSIGNED_BYTE
    mov     w3, #1
    mov     w4, #VERT_SIZE
    mov     x5, #20
    bl      glVertexAttribPointer
    mov     w0, #4                      // aParam: 4 float @ +24
    mov     w1, #4
    mov     w2, #GL_FLOAT
    mov     w3, #GL_FALSE
    mov     w4, #VERT_SIZE
    mov     x5, #24
    bl      glVertexAttribPointer
    mov     w0, #5                      // aMode: 1 float @ +40
    mov     w1, #1
    mov     w2, #GL_FLOAT
    mov     w3, #GL_FALSE
    mov     w4, #VERT_SIZE
    mov     x5, #40
    bl      glVertexAttribPointer

    mov     w0, #1
    b       .Lgbf_ret
.Lgbf_no:
    mov     w0, #0
.Lgbf_ret:
    ldp     x20, x21, [sp, #16]
    ldp     x29, x30, [sp], #32
    ret
.size gpu_begin_frame, .-gpu_begin_frame

// ============================================================================
// gpu_clear(w0=abgr_color)
// ============================================================================
.global gpu_clear
.hidden gpu_clear
.type gpu_clear, %function
gpu_clear:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp

    and     w9, w0, #0xFF
    ucvtf   s0, w9
    ldr     s4, .Lgf_inv255
    fmul    s0, s0, s4
    ubfx    w9, w0, #8, #8
    ucvtf   s1, w9
    fmul    s1, s1, s4
    ubfx    w9, w0, #16, #8
    ucvtf   s2, w9
    fmul    s2, s2, s4
    fmov    s3, #1.0
    bl      glClearColor

    mov     w0, #GL_COLOR_BUFFER_BIT
    bl      glClear

    ldp     x29, x30, [sp], #16
    ret
.size gpu_clear, .-gpu_clear

// ============================================================================
// gpu_flush() — submits all queued quads in a single glDrawElements call!
// ============================================================================
.global gpu_flush
.hidden gpu_flush
.type gpu_flush, %function
gpu_flush:
    stp     x29, x30, [sp, #-144]!
    mov     x29, sp
    stp     x19, x20, [sp, #16]
    stp     d16, d17, [sp, #32]
    stp     d18, d19, [sp, #48]
    stp     d20, d21, [sp, #64]
    stp     d22, d23, [sp, #80]
    stp     d24, d25, [sp, #96]
    stp     d26, d27, [sp, #112]
    str     d28, [sp, #128]

    adrp    x9, g_gpu_quad_cnt
    ldr     w19, [x9, :lo12:g_gpu_quad_cnt]
    cbz     w19, .Lgf_ret
    str     wzr, [x9, :lo12:g_gpu_quad_cnt]

    // Stream only the exact used bytes via VBO orphaning (zero CPU/GPU stall!)
    mov     w0, #GL_ARRAY_BUFFER
    mov     w9, #QUAD_BYTES
    umull   x1, w19, w9
    adrp    x2, g_gpu_verts
    add     x2, x2, :lo12:g_gpu_verts
    mov     w3, #GL_STREAM_DRAW
    bl      glBufferData

    mov     w0, #GL_TRIANGLES
    mov     w1, w19
    lsl     w1, w1, #1                  // *2
    add     w1, w1, w19, lsl #2         // +*4 = *6 indices
    mov     w2, #GL_UNSIGNED_SHORT
    mov     x3, #0                      // offset 0 in bound GL_ELEMENT_ARRAY_BUFFER
    bl      glDrawElements

.Lgf_ret:
    ldr     d28, [sp, #128]
    ldp     d26, d27, [sp, #112]
    ldp     d24, d25, [sp, #96]
    ldp     d22, d23, [sp, #80]
    ldp     d20, d21, [sp, #64]
    ldp     d18, d19, [sp, #48]
    ldp     d16, d17, [sp, #32]
    ldp     x19, x20, [sp, #16]
    ldp     x29, x30, [sp], #144
    ret
.size gpu_flush, .-gpu_flush

// ============================================================================
// gpu_end_frame() — flushes final batch & swaps EGL buffer!
// ============================================================================
.global gpu_end_frame
.hidden gpu_end_frame
.type gpu_end_frame, %function
gpu_end_frame:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp

    bl      gpu_flush

    adrp    x9, g_egl_display
    ldr     x0, [x9, :lo12:g_egl_display]
    adrp    x9, g_egl_surface
    ldr     x1, [x9, :lo12:g_egl_surface]
    cbz     x0, .Lgef_ret
    cbz     x1, .Lgef_ret
    bl      eglSwapBuffers

.Lgef_ret:
    ldp     x29, x30, [sp], #16
    ret
.size gpu_end_frame, .-gpu_end_frame

// ============================================================================
// Internal helper: gpu_alloc_quad(x19=ctx) -> x0 = ptr to 4 verts (176 bytes)
// Auto-syncs glScissor if ctx->clipTop/clipBot changed & auto-flushes if full.
// Preserves x19..x28, d8..d15.
// ============================================================================
.type gpu_alloc_quad, %function
gpu_alloc_quad:
    stp     x29, x30, [sp, #-16]!
    mov     x29, sp

    ldr     w9, [x19, #20]              // clipTop
    ldr     w10, [x19, #24]             // clipBot
    adrp    x11, g_gpu_clip_top
    ldr     w12, [x11, :lo12:g_gpu_clip_top]
    adrp    x13, g_gpu_clip_bot
    ldr     w14, [x13, :lo12:g_gpu_clip_bot]
    cmp     w9, w12
    ccmp    w10, w14, #0, eq
    beq     .Lgaq_chk_full

    // Clip changed: flush pending batch, then update glScissor!
    bl      gpu_flush
    ldr     w9, [x19, #20]
    ldr     w10, [x19, #24]
    adrp    x11, g_gpu_clip_top
    str     w9, [x11, :lo12:g_gpu_clip_top]
    adrp    x13, g_gpu_clip_bot
    str     w10, [x13, :lo12:g_gpu_clip_bot]

    adrp    x11, g_gpu_w
    ldr     w2, [x11, :lo12:g_gpu_w]
    adrp    x11, g_gpu_h
    ldr     w12, [x11, :lo12:g_gpu_h]
    sub     w1, w12, w10                // glY = bufH - clipBot
    sub     w3, w10, w9                 // glH = clipBot - clipTop
    cmp     w3, #0
    csel    w3, wzr, w3, lt
    mov     w0, #0
    bl      glScissor

.Lgaq_chk_full:
    adrp    x9, g_gpu_quad_cnt
    ldr     w10, [x9, :lo12:g_gpu_quad_cnt]
    cmp     w10, #MAX_QUADS
    blt     .Lgaq_ok
    bl      gpu_flush
    adrp    x9, g_gpu_quad_cnt
    mov     w10, #0
.Lgaq_ok:
    add     w11, w10, #1
    str     w11, [x9, :lo12:g_gpu_quad_cnt]
    adrp    x0, g_gpu_verts
    add     x0, x0, :lo12:g_gpu_verts
    mov     w12, #QUAD_BYTES
    umaddl  x0, w10, w12, x0

    ldp     x29, x30, [sp], #16
    ret
.size gpu_alloc_quad, .-gpu_alloc_quad

// ============================================================================
// Internal helper: emit_quad_common
// x0=quadPtr, s0=x0, s1=y0, s2=x1, s3=y1, s4=u0, s5=v0, s6=u1, s7=v1
// w1=col1, w2=col2, s16..s19=p0..p3, s20=mode (all caller-saved FP!)
// Wait: adds ctx->xShift ([x19, #40]) to x0/x1 automatically!
// ============================================================================
.type write_quad_verts, %function
write_quad_verts:
    ldr     w9, [x19, #40]              // xShift
    scvtf   s15, w9
    fadd    s0, s0, s15
    fadd    s2, s2, s15

    // Vertex 0: (x0, y0) (u0, v0)
    stp     s0, s1, [x0, #0]
    stp     s4, s5, [x0, #8]
    stp     w1, w2, [x0, #16]
    stp     s16, s17, [x0, #24]
    stp     s18, s19, [x0, #32]
    str     s20, [x0, #40]
    // Vertex 1: (x1, y0) (u1, v0)
    add     x9, x0, #44
    stp     s2, s1, [x9, #0]
    stp     s6, s5, [x9, #8]
    stp     w1, w2, [x9, #16]
    stp     s16, s17, [x9, #24]
    stp     s18, s19, [x9, #32]
    str     s20, [x9, #40]
    // Vertex 2: (x0, y1) (u0, v1)
    add     x9, x0, #88
    stp     s0, s3, [x9, #0]
    stp     s4, s7, [x9, #8]
    stp     w1, w2, [x9, #16]
    stp     s16, s17, [x9, #24]
    stp     s18, s19, [x9, #32]
    str     s20, [x9, #40]
    // Vertex 3: (x1, y1) (u1, v1)
    add     x9, x0, #132
    stp     s2, s3, [x9, #0]
    stp     s6, s7, [x9, #8]
    stp     w1, w2, [x9, #16]
    stp     s16, s17, [x9, #24]
    stp     s18, s19, [x9, #32]
    str     s20, [x9, #40]
    adrp    x17, g_gpu_fpsave
    add     x17, x17, :lo12:g_gpu_fpsave
    ldp     d16, d17, [x17, #0]
    ldp     d18, d19, [x17, #16]
    ldr     d20, [x17, #32]
    ret
.size write_quad_verts, .-write_quad_verts

// ============================================================================
// GPU Primitive 1: gpu_fill_rect(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=color)
// ============================================================================
.global gpu_fill_rect
.hidden gpu_fill_rect
.type gpu_fill_rect, %function
gpu_fill_rect:
    cmp     w2, #0
    ble     .Lgfr_ret
    cmp     w3, #0
    ble     .Lgfr_ret
    lsr     w9, w4, #24
    cbz     w9, .Lgfr_ret
    // Cull off-screen rects before touching vertex buffer or GPU!
    ldr     w9, [x19, #20]              // clipTop
    add     w10, w1, w3
    cmp     w10, w9
    ble     .Lgfr_ret
    ldr     w9, [x19, #24]              // clipBot
    cmp     w1, w9
    bge     .Lgfr_ret

    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     w0, w1, [sp, #16]
    stp     w2, w3, [sp, #24]
    str     w4, [sp, #32]
    str     d15, [sp, #40]

    bl      gpu_alloc_quad
    adrp    x17, g_gpu_fpsave
    add     x17, x17, :lo12:g_gpu_fpsave
    stp     d16, d17, [x17, #0]
    stp     d18, d19, [x17, #16]
    str     d20, [x17, #32]

    ldp     w9, w10, [sp, #16]          // x, y
    ldp     w11, w12, [sp, #24]         // w, h
    add     w11, w9, w11                // x1
    add     w12, w10, w12               // y1
    ldr     w1, [sp, #32]               // col1
    mov     w2, #0
    scvtf   s0, w9
    scvtf   s1, w10
    scvtf   s2, w11
    scvtf   s3, w12
    fmov    s4, wzr
    fmov    s5, wzr
    fmov    s6, wzr
    fmov    s7, wzr
    fmov    s16, wzr
    fmov    s17, wzr
    fmov    s18, wzr
    fmov    s19, wzr
    fmov    s20, wzr                    // mode 0 = solid
    bl      write_quad_verts

    ldr     d15, [sp, #40]
    ldp     x29, x30, [sp], #48
.Lgfr_ret:
    ret
.size gpu_fill_rect, .-gpu_fill_rect

// ============================================================================
// GPU Primitive 2: gpu_rrect(x19=ctx, w0=x, w1=y, w2=w, w3=h, w4=r, w5=fillCol, w6=strokeCol)
// Single quad, exact Euclidean AA SDF + 2px inner stroke on GPU!
// ============================================================================
.global gpu_rrect
.hidden gpu_rrect
.type gpu_rrect, %function
gpu_rrect:
    cmp     w2, #2
    blt     .Lgrr_ret
    cmp     w3, #2
    blt     .Lgrr_ret
    // Cull off-screen rounded rects before touching vertex buffer or GPU!
    ldr     w9, [x19, #20]
    add     w10, w1, w3
    cmp     w10, w9
    ble     .Lgrr_ret
    ldr     w9, [x19, #24]
    cmp     w1, w9
    bge     .Lgrr_ret

    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     w0, w1, [sp, #16]
    stp     w2, w3, [sp, #24]
    stp     w4, w5, [sp, #32]
    str     w6, [sp, #40]
    str     d15, [sp, #48]

    bl      gpu_alloc_quad
    adrp    x17, g_gpu_fpsave
    add     x17, x17, :lo12:g_gpu_fpsave
    stp     d16, d17, [x17, #0]
    stp     d18, d19, [x17, #16]
    str     d20, [x17, #32]

    ldp     w9, w10, [sp, #16]          // x, y
    ldp     w11, w12, [sp, #24]         // w, h
    ldp     w13, w1, [sp, #32]          // r, fillCol
    ldr     w2, [sp, #40]               // strokeCol

    // Clamp r to min(w/2, h/2), min 2
    lsr     w14, w11, #1
    lsr     w15, w12, #1
    cmp     w14, w15
    csel    w14, w14, w15, lt
    cmp     w13, w14
    csel    w13, w14, w13, gt
    cmp     w13, #2
    mov     w14, #2
    csel    w13, w14, w13, lt

    // Pad quad by 1px so AA outer edge is never clipped
    scvtf   s16, w11
    fmov    s14, #0.5
    fmul    s16, s16, s14               // halfW
    scvtf   s17, w12
    fmul    s17, s17, s14               // halfH
    scvtf   s18, w13                    // radius
    fmov    s19, #2.0                   // strokeW = 2.0

    scvtf   s0, w9
    fmov    s14, #1.0
    fsub    s0, s0, s14                 // x - 1
    scvtf   s1, w10
    fsub    s1, s1, s14                 // y - 1
    add     w11, w9, w11
    scvtf   s2, w11
    fadd    s2, s2, s14                 // x + w + 1
    add     w12, w10, w12
    scvtf   s3, w12
    fadd    s3, s3, s14                 // y + h + 1

    fadd    s6, s16, s14                // u1 = +(halfW + 1)
    fneg    s4, s6                      // u0 = -(halfW + 1)
    fadd    s7, s17, s14                // v1 = +(halfH + 1)
    fneg    s5, s7                      // v0 = -(halfH + 1)
    fmov    s20, #2.0                   // mode 2 = SDF rrect
    bl      write_quad_verts

    ldr     d15, [sp, #48]
    ldp     x29, x30, [sp], #64
.Lgrr_ret:
    ret
.size gpu_rrect, .-gpu_rrect

// ============================================================================
// GPU Primitive 3: gpu_circle(x19=ctx, w0=cx, w1=cy, w2=r, w3=color)
// ============================================================================
.global gpu_circle
.hidden gpu_circle
.type gpu_circle, %function
gpu_circle:
    cmp     w2, #1
    blt     .Lgcir_ret
    lsr     w9, w3, #24
    cbz     w9, .Lgcir_ret
    // Cull off-screen circles
    ldr     w9, [x19, #20]
    add     w10, w1, w2
    add     w10, w10, #1
    cmp     w10, w9
    blt     .Lgcir_ret
    ldr     w9, [x19, #24]
    sub     w10, w1, w2
    sub     w10, w10, #1
    cmp     w10, w9
    bge     .Lgcir_ret

    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     w0, w1, [sp, #16]
    stp     w2, w3, [sp, #24]
    str     d15, [sp, #32]

    bl      gpu_alloc_quad
    adrp    x17, g_gpu_fpsave
    add     x17, x17, :lo12:g_gpu_fpsave
    stp     d16, d17, [x17, #0]
    stp     d18, d19, [x17, #16]
    str     d20, [x17, #32]

    ldp     w9, w10, [sp, #16]          // cx, cy
    ldp     w11, w1, [sp, #24]          // r, color
    mov     w2, #0
    add     w12, w11, #1                // bound = r + 1
    sub     w13, w9, w12
    sub     w14, w10, w12
    add     w15, w9, w12
    add     w16, w10, w12
    scvtf   s0, w13
    scvtf   s1, w14
    scvtf   s2, w15
    scvtf   s3, w16
    scvtf   s6, w12
    fneg    s4, s6
    fmov    s5, s4
    fmov    s7, s6
    scvtf   s16, w11                    // radius
    fmov    s17, wzr
    fmov    s18, wzr
    fmov    s19, wzr
    fmov    s20, #3.0                   // mode 3 = SDF circle
    bl      write_quad_verts

    ldr     d15, [sp, #32]
    ldp     x29, x30, [sp], #48
.Lgcir_ret:
    ret
.size gpu_circle, .-gpu_circle

// ============================================================================
// GPU Primitive 4: gpu_glow_ball_alpha(x19=ctx, w0=cx, w1=cy, w2=r, w3=color, w4=alpha)
// Renders halo + solid core + white highlight ALL in 1 single GPU quad!
// ============================================================================
.global gpu_glow_ball_alpha
.hidden gpu_glow_ball_alpha
.type gpu_glow_ball_alpha, %function
gpu_glow_ball_alpha:
    cmp     w4, #4
    blt     .Lggb_ret

    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    and     w3, w3, #0x00FFFFFF
    orr     w3, w3, w4, lsl #24
    stp     w0, w1, [sp, #16]
    stp     w2, w3, [sp, #24]
    str     d15, [sp, #32]

    bl      gpu_alloc_quad
    adrp    x17, g_gpu_fpsave
    add     x17, x17, :lo12:g_gpu_fpsave
    stp     d16, d17, [x17, #0]
    stp     d18, d19, [x17, #16]
    str     d20, [x17, #32]

    ldp     w9, w10, [sp, #16]          // cx, cy
    ldp     w11, w1, [sp, #24]          // r, colorWithAlpha
    mov     w2, #0
    lsl     w12, w11, #1
    add     w12, w12, #4                // haloR = 2*r + 4
    sub     w13, w9, w12
    sub     w14, w10, w12
    add     w15, w9, w12
    add     w16, w10, w12
    scvtf   s0, w13
    scvtf   s1, w14
    scvtf   s2, w15
    scvtf   s3, w16
    scvtf   s6, w12
    fneg    s4, s6
    fmov    s5, s4
    fmov    s7, s6
    scvtf   s16, w11                    // r
    scvtf   s17, w12                    // haloR
    fmul    s18, s17, s17               // haloR^2
    fmov    s14, #1.0
    fdiv    s18, s14, s18               // invHaloR2 (ZERO per-pixel GPU fdiv!)
    fmov    s19, wzr
    fmov    s20, #4.0                   // mode 4 = glow orb
    bl      write_quad_verts

    ldr     d15, [sp, #32]
    ldp     x29, x30, [sp], #48
.Lggb_ret:
    ret
.size gpu_glow_ball_alpha, .-gpu_glow_ball_alpha

// ============================================================================
// GPU Primitive 5: gpu_line(x19=ctx, w0=x0, w1=y0, w2=x1, w3=y1, w4=color, w5=width)
// Exact Euclidean SDF capsule line in 1 GPU quad!
// ============================================================================
.global gpu_line
.hidden gpu_line
.type gpu_line, %function
gpu_line:
    lsr     w9, w4, #24
    cbz     w9, .Lgln_ret
    cmp     w5, #1
    mov     w9, #1
    csel    w5, w9, w5, lt

    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     w0, w1, [sp, #16]
    stp     w2, w3, [sp, #24]
    stp     w4, w5, [sp, #32]
    str     d15, [sp, #48]

    bl      gpu_alloc_quad
    adrp    x17, g_gpu_fpsave
    add     x17, x17, :lo12:g_gpu_fpsave
    stp     d16, d17, [x17, #0]
    stp     d18, d19, [x17, #16]
    str     d20, [x17, #32]

    ldp     w9, w10, [sp, #16]          // x0, y0
    ldp     w11, w12, [sp, #24]         // x1, y1
    ldp     w1, w13, [sp, #32]          // color, width
    mov     w2, #0

    // Bounding box padded by ceil(width/2) + 1
    add     w14, w13, #3
    lsr     w14, w14, #1                // pad
    cmp     w9, w11
    csel    w15, w9, w11, lt
    csel    w16, w11, w9, lt
    sub     w15, w15, w14               // minX
    add     w16, w16, w14               // maxX
    cmp     w10, w12
    csel    w17, w10, w12, lt
    csel    w3, w12, w10, lt
    sub     w17, w17, w14               // minY
    add     w3, w3, w14                 // maxY

    scvtf   s0, w15
    scvtf   s1, w17
    scvtf   s2, w16
    scvtf   s3, w3

    // vLocal = (px - x0, py - y0)
    sub     w4, w15, w9
    sub     w5, w17, w10
    sub     w6, w16, w9
    sub     w7, w3, w10
    scvtf   s4, w4
    scvtf   s5, w5
    scvtf   s6, w6
    scvtf   s7, w7

    // p = (dx, dy, halfW, invLen2) -> ZERO per-pixel GPU fdiv!
    sub     w4, w11, w9
    sub     w5, w12, w10
    scvtf   s16, w4
    scvtf   s17, w5
    scvtf   s18, w13
    fmov    s14, #0.5
    fmul    s18, s18, s14
    fmul    s19, s16, s16
    fmadd   s19, s17, s17, s19          // len^2
    fmov    s14, #1.0
    fcmp    s19, s14
    fcsel   s19, s14, s19, lt           // max(len^2, 1.0)
    fdiv    s19, s14, s19               // invLen2
    fmov    s20, #6.0                   // mode 6 = SDF capsule line
    bl      write_quad_verts

    ldr     d15, [sp, #48]
    ldp     x29, x30, [sp], #64
.Lgln_ret:
    ret
.size gpu_line, .-gpu_line

// ============================================================================
// GPU Primitive 6: gpu_ring_arc(x19=ctx, w0=cx, w1=cy, w2=rMid, w3=halfThick, w4=startDeg, w5=sweepDeg, w6=color)
// ============================================================================
.global gpu_ring_arc
.hidden gpu_ring_arc
.type gpu_ring_arc, %function
gpu_ring_arc:
    cmp     w5, #1
    blt     .Lgarc_ret
    lsr     w9, w6, #24
    cbz     w9, .Lgarc_ret

    stp     x29, x30, [sp, #-64]!
    mov     x29, sp
    stp     w0, w1, [sp, #16]
    stp     w2, w3, [sp, #24]
    stp     w4, w5, [sp, #32]
    str     w6, [sp, #40]
    str     d15, [sp, #48]

    bl      gpu_alloc_quad
    adrp    x17, g_gpu_fpsave
    add     x17, x17, :lo12:g_gpu_fpsave
    stp     d16, d17, [x17, #0]
    stp     d18, d19, [x17, #16]
    str     d20, [x17, #32]

    ldp     w9, w10, [sp, #16]          // cx, cy
    ldp     w11, w12, [sp, #24]         // rMid, halfThick
    ldp     w13, w14, [sp, #32]         // startDeg, sweepDeg
    ldr     w1, [sp, #40]               // color
    mov     w2, #0

    // Normalize startDeg to [0..359]
    mov     w15, #360
    sdiv    w16, w13, w15
    msub    w13, w16, w15, w13
    cmp     w13, #0
    bge     .Lgarc_sn
    add     w13, w13, #360
.Lgarc_sn:

    add     w15, w11, w12
    add     w15, w15, #2                // bound = rMid + halfThick + 2
    sub     w16, w9, w15
    sub     w17, w10, w15
    add     w3, w9, w15
    add     w4, w10, w15
    scvtf   s0, w16
    scvtf   s1, w17
    scvtf   s2, w3
    scvtf   s3, w4
    scvtf   s6, w15
    fneg    s4, s6
    fmov    s5, s4
    fmov    s7, s6
    scvtf   s16, w11                    // rMid
    scvtf   s17, w12                    // halfThick
    scvtf   s18, w13                    // startDeg
    scvtf   s19, w14                    // sweepDeg
    fmov    s20, #5.0                   // mode 5 = SDF ring arc
    bl      write_quad_verts

    ldr     d15, [sp, #48]
    ldp     x29, x30, [sp], #64
.Lgarc_ret:
    ret
.size gpu_ring_arc, .-gpu_ring_arc

// ============================================================================
// GPU Primitive 7: gpu_area_col(x19=ctx, w0=x, w1=yTop, w2=yBot, w3=abgr_rgb, w4=topAlpha)
// Vertical gradient quad (topAlpha -> 0) for history chart area fill!
// ============================================================================
.global gpu_area_col
.hidden gpu_area_col
.type gpu_area_col, %function
gpu_area_col:
    cmp     w1, w2
    bge     .Lgac_ret
    cbz     w4, .Lgac_ret

    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     w0, w1, [sp, #16]
    stp     w2, w3, [sp, #24]
    str     w4, [sp, #32]
    str     d15, [sp, #40]

    bl      gpu_alloc_quad
    adrp    x17, g_gpu_fpsave
    add     x17, x17, :lo12:g_gpu_fpsave
    stp     d16, d17, [x17, #0]
    stp     d18, d19, [x17, #16]
    str     d20, [x17, #32]

    ldp     w9, w10, [sp, #16]          // x, yTop
    ldp     w11, w12, [sp, #24]         // yBot, rgb
    ldr     w13, [sp, #32]              // topAlpha
    and     w12, w12, #0x00FFFFFF
    orr     w1, w12, w13, lsl #24       // topColor
    mov     w2, w12                     // botColor (alpha=0)

    ldr     w14, [x19, #40]             // xShift
    add     w9, w9, w14
    add     w15, w9, #1                 // x+1
    scvtf   s0, w9
    scvtf   s1, w10
    scvtf   s2, w15
    scvtf   s3, w11
    fmov    s4, wzr
    fmov    s5, wzr
    fmov    s6, wzr
    fmov    s7, wzr
    fmov    s16, wzr
    fmov    s17, wzr
    fmov    s18, wzr
    fmov    s19, wzr
    fmov    s20, wzr                    // mode 0 = interpolated solid/gradient

    // Vertex 0 (top-left)
    stp     s0, s1, [x0, #0]
    stp     s4, s5, [x0, #8]
    stp     w1, wzr, [x0, #16]
    stp     s16, s17, [x0, #24]
    stp     s18, s19, [x0, #32]
    str     s20, [x0, #40]
    // Vertex 1 (top-right)
    add     x9, x0, #44
    stp     s2, s1, [x9, #0]
    stp     s6, s5, [x9, #8]
    stp     w1, wzr, [x9, #16]
    stp     s16, s17, [x9, #24]
    stp     s18, s19, [x9, #32]
    str     s20, [x9, #40]
    // Vertex 2 (bot-left)
    add     x9, x0, #88
    stp     s0, s3, [x9, #0]
    stp     s4, s7, [x9, #8]
    stp     w2, wzr, [x9, #16]
    stp     s16, s17, [x9, #24]
    stp     s18, s19, [x9, #32]
    str     s20, [x9, #40]
    // Vertex 3 (bot-right)
    add     x9, x0, #132
    stp     s2, s3, [x9, #0]
    stp     s6, s7, [x9, #8]
    stp     w2, wzr, [x9, #16]
    stp     s16, s17, [x9, #24]
    stp     s18, s19, [x9, #32]
    str     s20, [x9, #40]
    adrp    x17, g_gpu_fpsave
    add     x17, x17, :lo12:g_gpu_fpsave
    ldp     d16, d17, [x17, #0]
    ldp     d18, d19, [x17, #16]
    ldr     d20, [x17, #32]

    ldr     d15, [sp, #40]
    ldp     x29, x30, [sp], #48
.Lgac_ret:
    ret
.size gpu_area_col, .-gpu_area_col

// ============================================================================
// GPU Primitive 8: gpu_text_glyph(x19=ctx, w0=dstX, w1=dstY, w2=gw, w3=gh, w4=glyphGlobalIdx, w5=color)
// Looks up (tx, ty) in g_gpu_glyph_uv and queues 1 batched GL_ALPHA quad!
// ============================================================================
.global gpu_text_glyph
.hidden gpu_text_glyph
.type gpu_text_glyph, %function
gpu_text_glyph:
    // Fast inline GL_ALPHA glyph quad emitter (ZERO g_gpu_fpsave, ZERO write_quad_verts, ZERO s16..s20!)
    ldr     w9, [x19, #20]              // clipTop
    add     w10, w1, w3
    cmp     w10, w9
    ble     .Lgtg_ret
    ldr     w9, [x19, #24]              // clipBot
    cmp     w1, w9
    bge     .Lgtg_ret
    adrp    x9, g_gpu_glyph_uv
    add     x9, x9, :lo12:g_gpu_glyph_uv
    add     x9, x9, w4, uxtw #2
    ldrh    w10, [x9, #0]               // tx
    ldrh    w11, [x9, #2]               // ty
    mov     w12, #0xFFFF
    cmp     w10, w12
    beq     .Lgtg_ret

    stp     x29, x30, [sp, #-48]!
    mov     x29, sp
    stp     w0, w1, [sp, #16]
    stp     w2, w3, [sp, #24]
    stp     w10, w11, [sp, #32]
    str     w5, [sp, #40]

    bl      gpu_alloc_quad

    ldp     w9, w10, [sp, #16]          // dstX, dstY
    ldp     w11, w12, [sp, #24]         // gw, gh
    ldp     w13, w14, [sp, #32]         // tx, ty
    ldr     w1, [sp, #40]               // color
    ldr     w15, [x19, #40]             // xShift
    add     w9, w9, w15
    add     w15, w9, w11
    add     w16, w10, w12
    scvtf   s0, w9
    scvtf   s1, w10
    scvtf   s2, w15
    scvtf   s3, w16

    movz    w17, #0x3F80, lsl #16       // 1.0f (mode 1 = glyph)
    ldr     s14, .Lgf_inv1024
    scvtf   s4, w13
    scvtf   s5, w14
    add     w13, w13, w11
    add     w14, w14, w12
    scvtf   s6, w13
    scvtf   s7, w14
    fmul    s4, s4, s14
    fmul    s5, s5, s14
    fmul    s6, s6, s14
    fmul    s7, s7, s14

    // Write 4 vertices inline (zero param regs, zero fp save/restore!)
    stp     s0, s1, [x0, #0]
    stp     s4, s5, [x0, #8]
    stp     w1, wzr, [x0, #16]
    stp     wzr, wzr, [x0, #24]
    stp     wzr, wzr, [x0, #32]
    str     w17, [x0, #40]

    add     x9, x0, #44
    stp     s2, s1, [x9, #0]
    stp     s6, s5, [x9, #8]
    stp     w1, wzr, [x9, #16]
    stp     wzr, wzr, [x9, #24]
    stp     wzr, wzr, [x9, #32]
    str     w17, [x9, #40]

    add     x9, x0, #88
    stp     s0, s3, [x9, #0]
    stp     s4, s7, [x9, #8]
    stp     w1, wzr, [x9, #16]
    stp     wzr, wzr, [x9, #24]
    stp     wzr, wzr, [x9, #32]
    str     w17, [x9, #40]

    add     x9, x0, #132
    stp     s2, s3, [x9, #0]
    stp     s6, s7, [x9, #8]
    stp     w1, wzr, [x9, #16]
    stp     wzr, wzr, [x9, #24]
    stp     wzr, wzr, [x9, #32]
    str     w17, [x9, #40]

    ldp     x29, x30, [sp], #48
.Lgtg_ret:
    ret
.size gpu_text_glyph, .-gpu_text_glyph

// ============================================================================
// Constants & GLSL Shaders (.rodata)
// ============================================================================
.section .rodata
.align 4
.Lgf_inv255:    .float 0.00392156862745098
.Lgf_inv1024:   .float 0.0009765625

.align 4
.Legl_cfg_attr:
    .word EGL_SURFACE_TYPE, EGL_WINDOW_BIT
    .word EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT
    .word EGL_RED_SIZE, 8
    .word EGL_GREEN_SIZE, 8
    .word EGL_BLUE_SIZE, 8
    .word EGL_ALPHA_SIZE, 8
    .word EGL_NONE

.Legl_ctx_attr:
    .word EGL_CONTEXT_CLIENT_VERSION, 2
    .word EGL_NONE

.La_pos:    .asciz "aPos"
.La_local:  .asciz "aLocal"
.La_col:    .asciz "aCol"
.La_col2:   .asciz "aCol2"
.La_param:  .asciz "aParam"
.La_mode:   .asciz "aMode"
.Lu_inv_scr:.asciz "uInvScreen"
.Lu_atlas:  .asciz "uAtlas"

.Lvert_src:
    .asciz "attribute vec2 aPos;attribute vec2 aLocal;attribute vec4 aCol;attribute vec4 aCol2;attribute vec4 aParam;attribute float aMode;uniform vec2 uInvScreen;varying vec2 vLocal;varying vec4 vCol;varying vec4 vCol2;varying vec4 vParam;varying float vMode;void main(){gl_Position=vec4(aPos.x*uInvScreen.x-1.0,aPos.y*uInvScreen.y+1.0,0.0,1.0);vLocal=aLocal;vCol=aCol;vCol2=aCol2;vParam=aParam;vMode=aMode;}"

.Lfrag_src:
    .asciz "precision mediump float;uniform sampler2D uAtlas;varying vec2 vLocal;varying vec4 vCol;varying vec4 vCol2;varying vec4 vParam;varying float vMode;void main(){if(vMode<0.5){gl_FragColor=vCol;}else if(vMode<1.5){float a=texture2D(uAtlas,vLocal).a*vCol.a;gl_FragColor=vec4(vCol.rgb,a);}else if(vMode<2.5){vec2 q=abs(vLocal)-(vParam.xy-vParam.z);float d=length(max(q,0.0))+min(max(q.x,q.y),0.0)-vParam.z;float o=clamp(0.5-d,0.0,1.0);float i=(vCol2.a>0.001)?clamp(-1.5-d,0.0,1.0):o;float sa=max(0.0,o-i)*vCol2.a;float fa=i*vCol.a;float oa=sa+fa*(1.0-sa);vec3 c=(oa>0.0001)?(vCol2.rgb*sa+vCol.rgb*fa*(1.0-sa))/oa:vec3(0.0);gl_FragColor=vec4(c,oa);}else if(vMode<3.5){float a=clamp(vParam.x+0.5-length(vLocal),0.0,1.0)*vCol.a;gl_FragColor=vec4(vCol.rgb,a);}else if(vMode<4.5){float d=length(vLocal);float u=clamp(1.0-dot(vLocal,vLocal)*vParam.z,0.0,1.0);float h=u*u*u*u*0.45*vCol.a;float c=clamp(vParam.x+0.5-d,0.0,1.0)*vCol.a;float sr=max(2.0,vParam.x*0.5);float s=clamp(sr+0.5-d,0.0,1.0)*0.8*vCol.a;float oa=max(max(h,c),s);gl_FragColor=vec4(mix(vCol.rgb,vec3(1.0),s),oa);}else if(vMode<5.5){float d=length(vLocal);float ra=clamp(vParam.y+0.5-abs(d-vParam.x),0.0,1.0);float aa=1.0;if(vParam.w<359.5){float ag=degrees(atan(vLocal.y,vLocal.x));if(ag<0.0)ag+=360.0;float rl=mod(ag-vParam.z+360.0,360.0);aa=(rl>vParam.w+1.0)?0.0:(1.0-clamp(rl-vParam.w,0.0,1.0));}gl_FragColor=vec4(vCol.rgb,ra*aa*vCol.a);}else{vec2 ba=vParam.xy;float t=clamp(dot(vLocal,ba)*vParam.w,0.0,1.0);float d=length(vLocal-ba*t);float a=clamp(vParam.z+0.5-d,0.0,1.0)*vCol.a;gl_FragColor=vec4(vCol.rgb,a);}}"

// ============================================================================
// Mutable GPU State (.bss — 0 bytes on disk!)
// ============================================================================
.bss
.align 4
.global g_gpu_active
.hidden g_gpu_active
g_gpu_active:       .space 4
g_gpu_atlas_ok:     .space 4
g_gpu_prog:         .space 4
g_gpu_tex:          .space 4
g_gpu_u_invscr:     .space 4
g_gpu_u_atlas:      .space 4
g_gpu_vbo_id:       .space 4
g_gpu_ibo_id:       .space 4
g_gpu_w:            .space 4
g_gpu_h:            .space 4
g_gpu_clip_top:     .space 4
g_gpu_clip_bot:     .space 4
g_gpu_quad_cnt:     .space 4
.align 3
g_egl_display:      .space 8
g_egl_config:       .space 8
g_egl_context:      .space 8
g_egl_surface:      .space 8
.align 4
g_gpu_fpsave:       .space 48
g_gpu_glyph_uv:     .space (7 * 128 * 4)
g_gpu_ibo:          .space (MAX_QUADS * 6 * 2)
g_gpu_verts:        .space (MAX_QUADS * QUAD_BYTES)
g_gpu_atlas_tmp:    .space (ATLAS_DIM * ATLAS_DIM)

.section .note.GNU-stack,"",%progbits
