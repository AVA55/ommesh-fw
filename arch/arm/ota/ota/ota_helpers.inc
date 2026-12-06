/* ============================================================================
 * Internal byte-safe helpers
 * ============================================================================ */
    .section .text.ota_helpers, "ax", %progbits
    .thumb_func
    .type ota_read_u16, %function
ota_read_u16:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    orr     r0, r1, r2, lsl #8
    bx      lr
    .size ota_read_u16, . - ota_read_u16

    .thumb_func
    .type ota_read_u32, %function
ota_read_u32:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    ldrb    r12, [r0, #3]
    orr     r1, r1, r2, lsl #8
    orr     r1, r1, r3, lsl #16
    orr     r0, r1, r12, lsl #24
    bx      lr
    .size ota_read_u32, . - ota_read_u32

    .thumb_func
    .type ota_bsdiff_offtin, %function
ota_bsdiff_offtin:
    /* r0 = ptr -> r0 = lo32, r1 = mag_hi32, r2 = neg_flag (0/1) */
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    ldrb    r12, [r0, #3]
    orr     r1, r1, r2, lsl #8
    orr     r1, r1, r3, lsl #16
    orr     r1, r1, r12, lsl #24
    push    {r1}
    ldrb    r1, [r0, #4]
    ldrb    r2, [r0, #5]
    ldrb    r3, [r0, #6]
    ldrb    r12, [r0, #7]
    orr     r1, r1, r2, lsl #8
    orr     r1, r1, r3, lsl #16
    lsrs    r2, r12, #7
    bic     r12, r12, #0x80
    orr     r1, r1, r12, lsl #24
    pop     {r0}
    bx      lr
    .size ota_bsdiff_offtin, . - ota_bsdiff_offtin

    .equ OSC_S,         0
    .equ OSC_VT,        4
    .equ OSC_VCTX,      8
    .equ OSC_SRC_OFF,   12
    .equ OSC_SRC_REM,   16
    .equ OSC_DST_OFF,   20
    .equ OSC_RAW_SIZE,  24
    .equ OSC_BASE_LEN,  28
    .equ OSC_BASE_POS,  32
    .equ OSC_PSTATE,    36
    .equ OSC_CTRL_HAV,  40
    .equ OSC_MIX_REM,   44
    .equ OSC_COPY_REM,  48
    .equ OSC_SEEK_LO,   52
    .equ OSC_SEEK_NEG,  56
    .equ OSC_WBUF_FIL,  60
    .equ OSC_ERR,       64
    .equ OSC_CTRL_BUF,  68
    .equ OSC_OLD_BUF,   96
    .equ OSC_WBUF,      160
    .equ OSC_IN_BUF,    416
    .equ OSC_SIZE,      672

/* i32 ota_st_read(OtaStreamCtx *c, u8 *buf, u32 max_len) */
    .thumb_func
    .type ota_st_read, %function
ota_st_read:
    push    {r4-r6, lr}
    mov     r4, r0
    ldr     r5, [r4, #OSC_SRC_REM]
    cbz     r5, .Losr_eof
    cmp     r2, r5
    it      hi
    movhi   r2, r5
    mov     r6, r2                  /* n */
    ldr     r0, [r4, #OSC_VCTX]
    mov     r3, r6
    mov     r2, r1                  /* buf */
    ldr     r1, [r4, #OSC_SRC_OFF]
    ldr     r12, [r4, #OSC_VT]
    ldr     r12, [r12, #VT_READ]
    blx     r12
    cbz     r0, .Losr_err
    ldr     r0, [r4, #OSC_SRC_OFF]
    adds    r0, r0, r6
    str     r0, [r4, #OSC_SRC_OFF]
    subs    r5, r5, r6
    str     r5, [r4, #OSC_SRC_REM]
    mov     r0, r6
    pop     {r4-r6, pc}
.Losr_eof:
    movs    r0, #0
    pop     {r4-r6, pc}
.Losr_err:
    movs    r0, #OTA_ERR_FLASH_ERROR
    str     r0, [r4, #OSC_ERR]
    mvn     r0, #0
    pop     {r4-r6, pc}
    .size ota_st_read, . - ota_st_read

/* i32 ota_st_write_raw(OtaStreamCtx *c, const u8 *buf, u32 len)
 *   Called at 4096B sector boundaries (plus optional final partial tail). */
    .thumb_func
    .type ota_st_write_raw, %function
ota_st_write_raw:
    push    {r4-r8, lr}
    sub     sp, sp, #8              /* [sp,#0]=tail4 (8B aligned: 24+8=32) */
    mov     r4, r0                  /* c */
    mov     r5, r1                  /* buf */
    mov     r6, r2                  /* len */
    ldr     r7, [r4, #OSC_DST_OFF]
    ldr     r0, [r4, #OSC_RAW_SIZE]
    subs    r0, r0, r7
    cmp     r6, r0
    bhi     .Loswr_bad
    /* Erase 4 KiB sector at dst_off (always 4096-aligned) */
    ldr     r0, [r4, #OSC_VCTX]
    mov     r1, r7
    movw    r2, #4096
    ldr     r12, [r4, #OSC_VT]
    ldr     r12, [r12, #VT_ERASE]
    blx     r12
    cbz     r0, .Loswr_fl
    /* Write 4-byte aligned prefix */
    bic     r8, r6, #3
    cmp     r8, #0
    beq     .Loswr_tail
    ldr     r0, [r4, #OSC_VCTX]
    mov     r1, r7
    mov     r2, r5
    mov     r3, r8
    ldr     r12, [r4, #OSC_VT]
    ldr     r12, [r12, #VT_WRITE]
    blx     r12
    cbz     r0, .Loswr_fl
.Loswr_tail:
    subs    r2, r6, r8              /* rem = 0..3 */
    cbz     r2, .Loswr_ok
    mvn     r0, #0
    str     r0, [sp, #0]            /* 0xFFFFFFFF */
    movs    r1, #0
1:  adds    r3, r8, r1
    ldrb    r0, [r5, r3]
    strb    r0, [sp, r1]
    adds    r1, r1, #1
    cmp     r1, r2
    blo     1b
    ldr     r0, [r4, #OSC_VCTX]
    add     r1, r7, r8
    mov     r2, sp
    movs    r3, #4
    ldr     r12, [r4, #OSC_VT]
    ldr     r12, [r12, #VT_WRITE]
    blx     r12
    cbz     r0, .Loswr_fl
.Loswr_ok:
    adds    r7, r7, r6
    str     r7, [r4, #OSC_DST_OFF]
    movs    r0, #0
    add     sp, sp, #8
    pop     {r4-r8, pc}
.Loswr_bad:
    movs    r0, #OTA_ERR_BAD_IMAGE
    str     r0, [r4, #OSC_ERR]
    b       .Loswr_ret_err
.Loswr_fl:
    movs    r0, #OTA_ERR_FLASH_ERROR
    str     r0, [r4, #OSC_ERR]
.Loswr_ret_err:
    mvn     r0, #0
    add     sp, sp, #8
    pop     {r4-r8, pc}
    .size ota_st_write_raw, . - ota_st_write_raw

/* i32 ota_st_wbuf_append(OtaStreamCtx *c, const u8 *src, u32 len) -> 0 ok / -1 err */
    .thumb_func
    .type ota_st_wbuf_append, %function
ota_st_wbuf_append:
    push    {r4-r8, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    ldr     r7, [r4, #OSC_WBUF_FIL]
    ldr     r8, [r4, #OSC_DST_OFF]
.Lowba_lp:
    cbz     r6, .Lowba_ok
    rsb     r0, r7, #256
    cmp     r6, r0
    it      lo
    movlo   r0, r6
    add     r1, r4, #OSC_WBUF
    add     r1, r1, r7
    mov     r2, r0
1:  ldrb    r3, [r5], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     1b
    subs    r6, r6, r0
    adds    r7, r7, r0
    cmp     r7, #256
    blo     .Lowba_lp
    /* Erase sector when dst_off is 4096-aligned */
    lsls    r0, r8, #20
    bne     2f
    ldr     r0, [r4, #OSC_VCTX]
    mov     r1, r8
    movw    r2, #4096
    ldr     r12, [r4, #OSC_VT]
    ldr     r12, [r12, #VT_ERASE]
    blx     r12
    cbz     r0, .Lowba_err
2:  ldr     r0, [r4, #OSC_VCTX]
    mov     r1, r8
    add     r2, r4, #OSC_WBUF
    movw    r3, #256
    ldr     r12, [r4, #OSC_VT]
    ldr     r12, [r12, #VT_WRITE]
    blx     r12
    cbz     r0, .Lowba_err
    add     r8, r8, #256
    movs    r7, #0
    b       .Lowba_lp
.Lowba_ok:
    str     r7, [r4, #OSC_WBUF_FIL]
    str     r8, [r4, #OSC_DST_OFF]
    movs    r0, #0
    pop     {r4-r8, pc}
.Lowba_err:
    movs    r0, #OTA_ERR_FLASH_ERROR
    str     r0, [r4, #OSC_ERR]
    mvn     r0, #0
    pop     {r4-r8, pc}
    .size ota_st_wbuf_append, . - ota_st_wbuf_append

/* i32 ota_st_write_delta(OtaStreamCtx *c, const u8 *data, u32 len) -> 0 ok / -1 err
 *   Streaming interleaved bsdiff Patcher (exact parity with meshcore::ota::Patcher). */
    .thumb_func
    .type ota_st_write_delta, %function
ota_st_write_delta:
    push    {r4-r10, lr}
    mov     r4, r0                  /* c */
    mov     r5, r1                  /* data */
    mov     r6, r2                  /* len */
.Loswd_lp:
    cmp     r6, #0
    beq     .Loswd_ok
    ldr     r0, [r4, #OSC_PSTATE]
    cmp     r0, #0
    beq     .Loswd_ctrl
    cmp     r0, #1
    beq     .Loswd_mix
    b       .Loswd_copy

.Loswd_ctrl:
    ldr     r7, [r4, #OSC_CTRL_HAV]
    rsb     r0, r7, #24
    cmp     r6, r0
    it      lo
    movlo   r0, r6                  /* n */
    add     r1, r4, #OSC_CTRL_BUF
    add     r1, r1, r7
    mov     r2, r0
1:  ldrb    r3, [r5], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     1b
    subs    r6, r6, r0
    adds    r7, r7, r0
    str     r7, [r4, #OSC_CTRL_HAV]
    cmp     r7, #24
    blo     .Loswd_lp

    /* Parse 24-byte control record: mix(u64), copy(u64), seek(i64 sign-mag) */
    add     r0, r4, #OSC_CTRL_BUF
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Loswd_bad
    mov     r8, r0                  /* mix */

    add     r0, r4, #(OSC_CTRL_BUF + 8)
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Loswd_bad
    mov     r9, r0                  /* copy */

    add     r0, r4, #(OSC_CTRL_BUF + 16)
    bl      ota_bsdiff_offtin
    cmp     r1, #0
    bne     .Loswd_bad
    str     r0, [r4, #OSC_SEEK_LO]
    str     r2, [r4, #OSC_SEEK_NEG]

    /* Bounds check: mix + copy <= raw_size - (dst_off + wbuf_fill), base_pos + mix <= base_len */
    ldr     r0, [r4, #OSC_DST_OFF]
    ldr     r1, [r4, #OSC_WBUF_FIL]
    adds    r0, r0, r1
    ldr     r1, [r4, #OSC_RAW_SIZE]
    subs    r1, r1, r0              /* room */
    cmp     r8, r1
    bhi     .Loswd_bad
    subs    r1, r1, r8
    cmp     r9, r1
    bhi     .Loswd_bad

    ldr     r0, [r4, #OSC_BASE_POS]
    ldr     r1, [r4, #OSC_BASE_LEN]
    subs    r1, r1, r0
    cmp     r8, r1
    bhi     .Loswd_bad

    str     r8, [r4, #OSC_MIX_REM]
    str     r9, [r4, #OSC_COPY_REM]
    movs    r0, #1
    str     r0, [r4, #OSC_PSTATE]
    b       .Loswd_lp

.Loswd_mix:
    ldr     r7, [r4, #OSC_MIX_REM]
    cbnz    r7, 2f
    movs    r0, #2
    str     r0, [r4, #OSC_PSTATE]
    b       .Loswd_lp
2:  movs    r8, #64
    cmp     r7, r8
    it      lo
    movlo   r8, r7
    cmp     r6, r8
    it      lo
    movlo   r8, r6                  /* n = min(len, min(64, mix_rem)) */

    ldr     r0, [r4, #OSC_VCTX]
    ldr     r1, [r4, #OSC_BASE_POS]
    add     r2, r4, #OSC_OLD_BUF
    mov     r3, r8
    ldr     r12, [r4, #OSC_VT]
    ldr     r12, [r12, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Loswd_fl

    add     r0, r4, #OSC_OLD_BUF
    mov     r1, r8
3:  ldrb    r2, [r0]
    ldrb    r3, [r5], #1
    adds    r2, r2, r3
    strb    r2, [r0], #1
    subs    r1, r1, #1
    bne     3b

    mov     r0, r4
    add     r1, r4, #OSC_OLD_BUF
    mov     r2, r8
    bl      ota_st_wbuf_append
    cmp     r0, #0
    blt     .Loswd_ret_err

    ldr     r0, [r4, #OSC_BASE_POS]
    add     r0, r0, r8
    str     r0, [r4, #OSC_BASE_POS]
    subs    r7, r7, r8
    str     r7, [r4, #OSC_MIX_REM]
    subs    r6, r6, r8
    cmp     r7, #0
    bne     .Loswd_lp
    movs    r0, #2
    str     r0, [r4, #OSC_PSTATE]
    b       .Loswd_lp

.Loswd_copy:
    ldr     r7, [r4, #OSC_COPY_REM]
    cbnz    r7, 4f
    /* Apply seek and return to CTRL state */
    ldr     r0, [r4, #OSC_BASE_POS]
    ldr     r1, [r4, #OSC_SEEK_LO]
    ldr     r2, [r4, #OSC_SEEK_NEG]
    cbnz    r2, 5f
    ldr     r3, [r4, #OSC_BASE_LEN]
    subs    r3, r3, r0
    cmp     r1, r3
    bhi     .Loswd_bad
    adds    r0, r0, r1
    b       6f
5:  cmp     r1, r0
    bhi     .Loswd_bad
    subs    r0, r0, r1
6:  str     r0, [r4, #OSC_BASE_POS]
    movs    r0, #0
    str     r0, [r4, #OSC_PSTATE]
    str     r0, [r4, #OSC_CTRL_HAV]
    b       .Loswd_lp

4:  mov     r8, r7
    cmp     r6, r8
    it      lo
    movlo   r8, r6                  /* n = min(len, copy_rem) */
    mov     r0, r4
    mov     r1, r5
    mov     r2, r8
    bl      ota_st_wbuf_append
    cmp     r0, #0
    blt     .Loswd_ret_err
    add     r5, r5, r8
    subs    r6, r6, r8
    subs    r7, r7, r8
    str     r7, [r4, #OSC_COPY_REM]
    b       .Loswd_lp

.Loswd_ok:
    movs    r0, #0
    pop     {r4-r10, pc}
.Loswd_bad:
    movs    r0, #OTA_ERR_BAD_IMAGE
    str     r0, [r4, #OSC_ERR]
    b       .Loswd_ret_err
.Loswd_fl:
    movs    r0, #OTA_ERR_FLASH_ERROR
    str     r0, [r4, #OSC_ERR]
.Loswd_ret_err:
    mvn     r0, #0
    pop     {r4-r10, pc}
    .size ota_st_write_delta, . - ota_st_write_delta

/* u32 ota_stage_zlib_stream(OtaSession *s, u8 *ring32k) -> OTA_ERR_*
 *   Streams zlib (whole image OR bsdiff delta) directly from s->base in flash
 *   to slot offset [0..raw_size) using ONLY the 32 KiB ring buffer! */
    .thumb_func
    .type ota_stage_zlib_stream, %function
ota_stage_zlib_stream:
    push    {r4-r7, lr}             /* 20 bytes */
    sub     sp, sp, #716            /* 20 + 716 = 736 (8B aligned); [0..31]=McZlibStream, [32..703]=OtaStreamCtx */
    mov     r4, r0                  /* s */
    mov     r5, r1                  /* ring32k */
    add     r6, sp, #32             /* c = &OtaStreamCtx */

    /* Zero OtaStreamCtx scalar header (0..95) */
    movs    r0, #0
    movs    r1, #0
1:  str     r0, [r6, r1]
    adds    r1, r1, #4
    cmp     r1, #96
    blo     1b

    ldr     r7, [r4, #OS_VT]
    cmp     r7, #0
    beq     .Loszs_fl
    str     r4, [r6, #OSC_S]
    str     r7, [r6, #OSC_VT]
    ldr     r0, [r4, #OS_CTX]
    str     r0, [r6, #OSC_VCTX]
    ldr     r0, [r4, #OS_BASE_OFFSET]
    str     r0, [r6, #OSC_SRC_OFF]
    ldr     r0, [r4, #OS_SIZE]
    str     r0, [r6, #OSC_SRC_REM]
    ldr     r0, [r4, #OS_RAW_SIZE]
    str     r0, [r6, #OSC_RAW_SIZE]
    ldr     r0, [r4, #OS_BASE_LEN]
    str     r0, [r6, #OSC_BASE_LEN]

    ldrb    r0, [r4, #OS_FLAGS]
    tst     r0, #OTA_FLAG_DELTA
    bne     .Loszs_prep_delta

    /* Whole-image ZLIB */
    ldr     r0, =ota_st_write_raw
    ldr     r1, [r4, #OS_RAW_SIZE]  /* max_out = raw_size */
    b       .Loszs_run

.Loszs_prep_delta:
    ldr     r0, [r7, #VT_READ_RUNNING]
    cmp     r0, #0
    beq     .Loszs_fl
    ldr     r0, =ota_st_write_delta
    movs    r1, #0                  /* max_out = unlimited (Patcher enforces raw_size) */

.Loszs_run:
    ldr     r2, =ota_st_read
    str     r2, [sp, #0]            /* st.read_fn */
    str     r6, [sp, #4]            /* st.read_ctx = c */
    str     r0, [sp, #8]            /* st.write_fn */
    str     r6, [sp, #12]           /* st.write_ctx = c */
    str     r5, [sp, #16]           /* st.ring = ring32k */
    add     r2, r6, #OSC_IN_BUF
    str     r2, [sp, #20]           /* st.in_buf */
    movw    r2, #256
    str     r2, [sp, #24]           /* st.in_buf_cap */
    str     r1, [sp, #28]           /* st.max_out */

    mov     r0, sp
    bl      mc_zlib_inflate_stream
    cmp     r0, #0
    blt     .Loszs_err

    ldrb    r1, [r4, #OS_FLAGS]
    tst     r1, #OTA_FLAG_DELTA
    bne     .Loszs_fin_delta

    /* Whole-image ZLIB: verify exact raw_size produced */
    ldr     r1, [r4, #OS_RAW_SIZE]
    cmp     r0, r1
    bne     .Loszs_bad
    ldr     r2, [r6, #OSC_DST_OFF]
    cmp     r2, r1
    bne     .Loszs_bad
    b       .Loszs_ok

.Loszs_fin_delta:
    /* Check Patcher ended in clean state */
    ldr     r0, [r6, #OSC_PSTATE]
    cbz     r0, 2f
    cmp     r0, #1
    beq     3f
    /* pstate == 2: copy_rem must be 0 */
    ldr     r1, [r6, #OSC_COPY_REM]
    cbnz    r1, .Loszs_bad
    b       4f
2:  /* pstate == 0: ctrl_have must be 0 */
    ldr     r1, [r6, #OSC_CTRL_HAV]
    cbnz    r1, .Loszs_bad
    b       4f
3:  /* pstate == 1: mix_rem == 0 && copy_rem == 0 */
    ldr     r1, [r6, #OSC_MIX_REM]
    ldr     r2, [r6, #OSC_COPY_REM]
    orrs    r1, r1, r2
    bne     .Loszs_bad
4:  /* Flush remaining wbuf */
    ldr     r5, [r6, #OSC_WBUF_FIL]
    cbz     r5, 7f
    ldr     r7, [r6, #OSC_DST_OFF]
    lsls    r0, r7, #20
    bne     5f
    ldr     r0, [r6, #OSC_VCTX]
    mov     r1, r7
    movw    r2, #4096
    ldr     r12, [r6, #OSC_VT]
    ldr     r12, [r12, #VT_ERASE]
    blx     r12
    cbz     r0, .Loszs_fl
5:  adds    r3, r5, #3
    bic     r3, r3, #3              /* align4(fill) */
    movs    r0, #0xFF
    add     r1, r6, #OSC_WBUF
    mov     r2, r5
6:  cmp     r2, r3
    bhs     8f
    strb    r0, [r1, r2]
    adds    r2, r2, #1
    b       6b
8:  ldr     r0, [r6, #OSC_VCTX]
    mov     r1, r7
    add     r2, r6, #OSC_WBUF
    /* r3 = align4(fill) */
    ldr     r12, [r6, #OSC_VT]
    ldr     r12, [r12, #VT_WRITE]
    blx     r12
    cbz     r0, .Loszs_fl
    adds    r7, r7, r5
    str     r7, [r6, #OSC_DST_OFF]
7:  ldr     r0, [r6, #OSC_DST_OFF]
    ldr     r1, [r4, #OS_RAW_SIZE]
    cmp     r0, r1
    bne     .Loszs_bad

.Loszs_ok:
    movs    r0, #OTA_ERR_OK
    b       .Loszs_ret
.Loszs_err:
    ldr     r0, [r6, #OSC_ERR]
    cbnz    r0, .Loszs_ret
.Loszs_bad:
    movs    r0, #OTA_ERR_BAD_IMAGE
    b       .Loszs_ret
.Loszs_fl:
    movs    r0, #OTA_ERR_FLASH_ERROR
.Loszs_ret:
    add     sp, sp, #716
    pop     {r4-r7, pc}
    .size ota_stage_zlib_stream, . - ota_stage_zlib_stream
    .ltorg

    .thumb_func
    .type ota_write_u16, %function
ota_write_u16:
    strb    r1, [r0, #0]
    lsrs    r2, r1, #8
    strb    r2, [r0, #1]
    bx      lr
    .size ota_write_u16, . - ota_write_u16

    .thumb_func
    .type ota_write_u32, %function
ota_write_u32:
    strb    r1, [r0, #0]
    lsrs    r2, r1, #8
    strb    r2, [r0, #1]
    lsrs    r2, r1, #16
    strb    r2, [r0, #2]
    lsrs    r2, r1, #24
    strb    r2, [r0, #3]
    bx      lr
    .size ota_write_u32, . - ota_write_u32

    .thumb_func
    .type ota_memeq, %function
ota_memeq:
    push    {r4, lr}
    movs    r3, #0
1:
    cbz     r2, 2f
    ldrb    r4, [r0], #1
    ldrb    r12, [r1], #1
    eor     r4, r4, r12
    orr     r3, r3, r4
    subs    r2, r2, #1
    b       1b
2:
    clz     r0, r3
    lsrs    r0, r0, #5
    pop     {r4, pc}
    .size ota_memeq, . - ota_memeq

/* Hash [0..len) of running firmware via vt->read_running -> out32. Returns 1=ok, 0=err */
    .thumb_func
    .type ota_hash_running, %function
ota_hash_running:
    push    {r4-r8, lr}
    /* r0=vt, r1=ctx, r2=len, r3=out32 */
    /* Stack: [sp..sp+107] sha256_ctx (108B), [sp+108..sp+363] buf (256B) -> 368B (24+368=392, 8B) */
    sub     sp, sp, #368
    mov     r4, r0                  /* vt */
    mov     r5, r1                  /* ctx */
    mov     r6, r2                  /* len */
    mov     r7, r3                  /* out32 */

    ldr     r0, [r4, #VT_READ_RUNNING]
    cbz     r0, .Lhr_err

    mov     r0, sp
    bl      mc_sha256_init

    movs    r8, #0                  /* off */
.Lhr_loop:
    cmp     r8, r6
    bhs     .Lhr_fin
    subs    r3, r6, r8
    cmp     r3, #256
    it      hi
    movhi   r3, #256                /* chunk */
    mov     r0, r5                  /* ctx */
    mov     r1, r8                  /* off */
    add     r2, sp, #108            /* buf */
    push    {r3, r12}
    ldr     r12, [r4, #VT_READ_RUNNING]
    blx     r12
    pop     {r3, r12}
    cbz     r0, .Lhr_err

    mov     r0, sp
    add     r1, sp, #108
    mov     r2, r3
    push    {r3, r12}
    bl      mc_sha256_update
    pop     {r3, r12}
    adds    r8, r8, r3
    b       .Lhr_loop

.Lhr_fin:
    mov     r0, sp
    mov     r1, r7
    bl      mc_sha256_final
    movs    r0, #1
    b       .Lhr_ret
.Lhr_err:
    movs    r0, #0
.Lhr_ret:
    add     sp, sp, #368
    pop     {r4-r8, pc}
    .size ota_hash_running, . - ota_hash_running

/* Discover running image length & hash [0..len) -> out32.
 * u32 ota_probe_running(const OtaTargetVtable *vt, void *ctx, u32 run_cap, u8 *out32) -> len (0 if none)
 *   - format == 0 (NRF): scans [0..run_cap-64] at 4B steps for "MCRS-NRF" trailer matching
 *     app_len == off, load == vt->nrf_load, chip == vt->nrf_chip; hashes [0..off+64).
 *   - format != 0 (ESP): parses 0xE9 header + segment lengths -> hashes [0..img_len). */
    .thumb_func
    .type ota_probe_running, %function
ota_probe_running:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #68             /* sp+0..63: 64B trailer/hdr buf; 36+68=104 (8B aligned) */
    mov     r4, r0                  /* vt */
    mov     r5, r1                  /* ctx */
    mov     r6, r2                  /* run_cap */
    mov     r7, r3                  /* out32 */

    ldr     r0, [r4, #VT_READ_RUNNING]
    cmp     r0, #0
    beq     .Lpr_none
    cmp     r6, #64
    blo     .Lpr_none

    movs    r8, #0                  /* fmt = 0 (NRF default) */
    ldr     r12, [r4, #VT_GET_FORMAT]
    cmp     r12, #0
    beq     1f
    mov     r0, r5
    blx     r12
    mov     r8, r0
1:
    cmp     r8, #0
    bne     .Lpr_esp

    /* NRF: scan at 4-byte steps for "MCRS-NRF" trailer */
    subs    r9, r6, #64             /* max_off */
    movs    r10, #0                 /* off */
.Lpr_nrf_scan:
    cmp     r10, r9
    bhi     .Lpr_none
    mov     r0, r5
    mov     r1, r10
    mov     r2, sp
    movs    r3, #8
    ldr     r12, [r4, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Lpr_none

    ldr     r0, [sp, #0]
    ldr     r1, =0x5352434D         /* "MCRS" LE */
    cmp     r0, r1
    bne     .Lpr_nrf_next
    ldr     r0, [sp, #4]
    ldr     r1, =0x46524E2D         /* "-NRF" LE */
    cmp     r0, r1
    bne     .Lpr_nrf_next

    /* Matched magic! Read full 64B trailer at off */
    mov     r0, r5
    mov     r1, r10
    mov     r2, sp
    movs    r3, #64
    ldr     r12, [r4, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Lpr_none

    ldr     r0, [sp, #8]            /* app_len */
    cmp     r0, r10
    bne     .Lpr_nrf_next
    ldr     r0, [sp, #12]           /* load_addr */
    ldr     r1, [r4, #VT_NRF_LOAD]
    cmp     r0, r1
    bne     .Lpr_nrf_next
    ldr     r0, [sp, #16]           /* chip_id */
    ldr     r1, [r4, #VT_NRF_CHIP]
    cmp     r0, r1
    bne     .Lpr_nrf_next

    adds    r11, r10, #64           /* total running image len */
    b       .Lpr_do_hash

.Lpr_nrf_next:
    adds    r10, r10, #4
    b       .Lpr_nrf_scan

.Lpr_esp:
    mov     r0, r5
    movs    r1, #0
    mov     r2, sp
    movs    r3, #24
    ldr     r12, [r4, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Lpr_none
    ldrb    r0, [sp, #0]
    cmp     r0, #OTA_ESP_IMAGE_MAGIC
    bne     .Lpr_none
    ldrb    r9, [sp, #1]            /* seg_count */
    ldrb    r10, [sp, #23]          /* hash_appended */
    movs    r11, #24                /* off */
.Lpr_esp_seg:
    cmp     r9, #0
    beq     .Lpr_esp_done
    adds    r0, r11, #8
    cmp     r0, r6
    bhi     .Lpr_none
    mov     r0, r5
    mov     r1, r11
    mov     r2, sp
    movs    r3, #8
    ldr     r12, [r4, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Lpr_none
    ldr     r0, [sp, #4]            /* seg_len */
    adds    r11, r11, #8
    subs    r1, r6, r11
    cmp     r0, r1
    bhi     .Lpr_none
    add     r11, r11, r0
    subs    r9, r9, #1
    b       .Lpr_esp_seg
.Lpr_esp_done:
    lsrs    r11, r11, #4
    adds    r11, r11, #1
    lsls    r11, r11, #4
    cmp     r10, #1
    it      eq
    addeq   r11, r11, #32
    cmp     r11, r6
    bhi     .Lpr_none

.Lpr_do_hash:
    mov     r0, r4
    mov     r1, r5
    mov     r2, r11
    mov     r3, r7
    bl      ota_hash_running
    cbz     r0, .Lpr_none
    mov     r0, r11
    add     sp, sp, #68
    pop     {r4-r11, pc}

.Lpr_none:
    movs    r0, #0
    add     sp, sp, #68
    pop     {r4-r11, pc}
    .ltorg
    .size ota_probe_running, . - ota_probe_running

/* ============================================================================
 * void mc_ota_init(OtaSession *s, const OtaTargetVtable *vt, void *ctx)
 * ============================================================================ */
    .section .text.mc_ota_init, "ax", %progbits
    .global mc_ota_init
    .thumb_func
    .type mc_ota_init, %function
mc_ota_init:
    push    {r4, lr}
    movs    r3, #0
    movs    r4, #0
.Loi_zero:
    str     r3, [r0, r4]
    adds    r4, r4, #4
    cmp     r4, #OS_STRUCT_SIZE
    blo     .Loi_zero
    str     r1, [r0, #OS_VT]
    str     r2, [r0, #OS_CTX]
    movs    r3, #MCRS_META_BOARD
    strb    r3, [r0, #OS_BOARD]
    movs    r3, #MCRS_META_ROLE
    strb    r3, [r0, #OS_ROLE]
    movs    r3, #0
    ldr     r4, =g_ui_ota_state;    str  r3, [r4]
    ldr     r4, =g_ui_ota_decision; str  r3, [r4]
    ldr     r4, =g_ui_ota_done;     str  r3, [r4]
    ldr     r4, =g_ui_ota_total;    str  r3, [r4]
    ldr     r4, =g_ui_ota_err;      str  r3, [r4]
    ldr     r4, =g_ui_ota_ver;      strb r3, [r4]
    ldr     r4, =g_ota_active_sess; str  r0, [r4]
    pop     {r4, pc}
    .size mc_ota_init, . - mc_ota_init

/* u32 mc_ota_dispatch_active(u8 req_type, const u8 *in, u32 in_len, u8 *out, u32 out_cap) */
    .section .text.mc_ota_dispatch_active, "ax", %progbits
    .global mc_ota_dispatch_active
    .thumb_func
    .type mc_ota_dispatch_active, %function
mc_ota_dispatch_active:
    push    {r4, lr}
    ldr     r4, =g_ota_active_sess
    ldr     r4, [r4]
    cmp     r4, #0
    beq     .Loda_zero
    ldr     r12, [sp, #8]           /* arg4: out_cap (was [sp+0] before push {r4,lr}) */
    sub     sp, sp, #8
    str     r3, [sp, #0]            /* out */
    str     r12, [sp, #4]           /* out_cap */
    mov     r3, r2                  /* in_len */
    mov     r2, r1                  /* in */
    mov     r1, r0                  /* req_type */
    mov     r0, r4                  /* s */
    bl      mc_ota_handle_req
    add     sp, sp, #8
    pop     {r4, pc}
.Loda_zero:
    movs    r0, #0
    pop     {r4, pc}
    .size mc_ota_dispatch_active, . - mc_ota_dispatch_active

/* ============================================================================
 * Session ownership helpers (#47: retain pull session ownership through commit)
 *   u32 mc_ota_claim_owner(OtaSession *s) -> session_gen (or 0 if inactive)
 *   u32 mc_ota_owns_session(const OtaSession *s, u32 expected_gen) -> 1 or 0
 * ============================================================================ */
    .section .text.mc_ota_owner, "ax", %progbits
    .global mc_ota_claim_owner
    .thumb_func
    .type mc_ota_claim_owner, %function
mc_ota_claim_owner:
    ldr     r1, [r0, #OS_STATE]
    cmp     r1, #1
    bne     1f
    ldr     r1, [r0, #OS_SESSION_GEN]
    str     r1, [r0, #OS_OWNER_ID]
    mov     r0, r1
    bx      lr
1:
    movs    r0, #0
    bx      lr
    .size mc_ota_claim_owner, . - mc_ota_claim_owner

    .global mc_ota_owns_session
    .thumb_func
    .type mc_ota_owns_session, %function
mc_ota_owns_session:
    cbz     r1, 1f
    ldr     r2, [r0, #OS_STATE]
    cmp     r2, #1
    bne     1f
    ldr     r2, [r0, #OS_SESSION_GEN]
    cmp     r2, r1
    bne     1f
    ldr     r2, [r0, #OS_OWNER_ID]
    cmp     r2, r1
    bne     1f
    movs    r0, #1
    bx      lr
1:
    movs    r0, #0
    bx      lr
    .size mc_ota_owns_session, . - mc_ota_owns_session

/* ============================================================================
 * Internal: u32 ota_verify_image(OtaSession *s, u32 image_len) -> OTA_ERR_*
 *   Verifies slot [0..image_len) against MCRS-NRF trailer (format==0) or
 *   ESP32 header 0xE9 + chip_id (format!=0) + SHA-256 against expected_sha256.
 *
 *   Stack layout (600 bytes + 36 saved = 636 -> use 604 so 604+36=640, 8B):
 *     [sp + 0..107]    whole_sha_ctx (108B)
 *     [sp + 108..215]  inner_sha_ctx (108B: app for NRF, body for ESP)
 *     [sp + 216..471]  chunk_buf (256B)
 *     [sp + 472..535]  trailer_or_hdr (64B)
 *     [sp + 536..567]  hash_a (32B)
 *     [sp + 568..599]  hash_b (32B)
 * ============================================================================ */
    .equ VI_WHOLE_CTX,      0
    .equ VI_INNER_CTX,      108
    .equ VI_BUF,            216
    .equ VI_META,           472
    .equ VI_HASH_A,         536
    .equ VI_HASH_B,         568
    .equ VI_FRAME_SIZE,     604

    .section .text.ota_verify_image, "ax", %progbits
    .thumb_func
    .type ota_verify_image, %function
ota_verify_image:
    push    {r4-r11, lr}
    sub     sp, sp, #VI_FRAME_SIZE

    mov     r4, r0                  /* s */
    mov     r5, r1                  /* image_len */
    ldr     r6, [r4, #OS_VT]        /* vt */
    ldr     r7, [r4, #OS_CTX]       /* ctx */

    cmp     r5, #64
    blo     .Lvi_bad_image

    /* Query target image format: 0 = NRF, else ESP chip_id */
    movs    r8, #0
    ldr     r12, [r6, #VT_GET_FORMAT]
    cmp     r12, #0
    beq     .Lvi_chk_nrf
    mov     r0, r7
    blx     r12
    mov     r8, r0
    cmp     r8, #0
    bne     .Lvi_chk_esp

/* ---- nRF52840 MCRS-NRF 64-byte trailer verification ---- */
.Lvi_chk_nrf:
    subs    r9, r5, #OTA_NRF_TRAILER_LEN /* app_len */
    /* Read 64-byte trailer from slot offset app_len */
    mov     r0, r7
    mov     r1, r9
    add     r2, sp, #VI_META
    movs    r3, #OTA_NRF_TRAILER_LEN
    ldr     r12, [r6, #VT_READ]
    blx     r12
    cmp     r0, #0
    beq     .Lvi_flash_err

    /* Check magic "MCRS-NRF" */
    add     r0, sp, #VI_META
    ldr     r1, =.Lnrf_trailer_magic
    movs    r2, #8
    bl      ota_memeq
    cmp     r0, #0
    beq     .Lvi_bad_image

    /* Check trailer.app_len == app_len, load == vt->nrf_load, chip == vt->nrf_chip */
    add     r0, sp, #(VI_META + 8)
    bl      ota_read_u32
    cmp     r0, r9
    bne     .Lvi_bad_image

    add     r0, sp, #(VI_META + 12)
    bl      ota_read_u32
    ldr     r1, [r6, #VT_NRF_LOAD]
    cmp     r0, r1
    bne     .Lvi_bad_image

    add     r0, sp, #(VI_META + 16)
    bl      ota_read_u32
    ldr     r1, [r6, #VT_NRF_CHIP]
    cmp     r0, r1
    bne     .Lvi_bad_image

    /* Hash whole[0..image_len) and app[0..app_len) */
    add     r0, sp, #VI_WHOLE_CTX
    bl      mc_sha256_init
    add     r0, sp, #VI_INNER_CTX
    bl      mc_sha256_init

    movs    r10, #0                 /* off */
.Lvi_nrf_loop:
    cmp     r10, r5
    bhs     .Lvi_nrf_fin
    subs    r11, r5, r10
    cmp     r11, #256
    it      hi
    movhi   r11, #256

    mov     r0, r7
    mov     r1, r10
    add     r2, sp, #VI_BUF
    mov     r3, r11
    ldr     r12, [r6, #VT_READ]
    blx     r12
    cmp     r0, #0
    beq     .Lvi_flash_err

    add     r0, sp, #VI_WHOLE_CTX
    add     r1, sp, #VI_BUF
    mov     r2, r11
    bl      mc_sha256_update

    /* Update app hash for portion below app_len (r9) */
    cmp     r10, r9
    bhs     .Lvi_nrf_next
    subs    r2, r9, r10
    cmp     r2, r11
    it      hi
    movhi   r2, r11
    add     r0, sp, #VI_INNER_CTX
    add     r1, sp, #VI_BUF
    bl      mc_sha256_update

.Lvi_nrf_next:
    adds    r10, r10, r11
    b       .Lvi_nrf_loop

.Lvi_nrf_fin:
    add     r0, sp, #VI_INNER_CTX
    add     r1, sp, #VI_HASH_A
    bl      mc_sha256_final

    /* Verify app_sha == trailer[32..64] */
    add     r0, sp, #VI_HASH_A
    add     r1, sp, #(VI_META + 32)
    movs    r2, #32
    bl      ota_memeq
    cmp     r0, #0
    beq     .Lvi_hash_err

    add     r0, sp, #VI_WHOLE_CTX
    add     r1, sp, #VI_HASH_B
    bl      mc_sha256_final

    /* Verify whole_sha == s->expected_sha256 */
    add     r0, sp, #VI_HASH_B
    adds    r1, r4, #OS_EXP_SHA256
    movs    r2, #32
    bl      ota_memeq
    cmp     r0, #0
    beq     .Lvi_hash_err
    movs    r0, #OTA_ERR_OK
    b       .Lvi_ret

/* ---- ESP32-S3 / ESP32-C6 Image Verification (0xE9 + chip_id + SHA-256) ---- */
.Lvi_chk_esp:
    /* Read 24-byte ESP header at offset 0 */
    mov     r0, r7
    movs    r1, #0
    add     r2, sp, #VI_META
    movs    r3, #24
    ldr     r12, [r6, #VT_READ]
    blx     r12
    cmp     r0, #0
    beq     .Lvi_flash_err

    /* Check magic 0xE9 and chip_id at +12..13 */
    add     r0, sp, #VI_META
    ldrb    r1, [r0, #0]
    cmp     r1, #OTA_ESP_IMAGE_MAGIC
    bne     .Lvi_bad_image
    adds    r0, r0, #12
    bl      ota_read_u16
    cmp     r0, r8
    bne     .Lvi_bad_image

    /* Read last 32 bytes into VI_META+32 (appended hash) */
    subs    r9, r5, #32             /* body_len */
    mov     r0, r7
    mov     r1, r9
    add     r2, sp, #(VI_META + 32)
    movs    r3, #32
    ldr     r12, [r6, #VT_READ]
    blx     r12
    cmp     r0, #0
    beq     .Lvi_flash_err

    /* Stream whole[0..image_len) and body[0..body_len) */
    add     r0, sp, #VI_WHOLE_CTX
    bl      mc_sha256_init
    add     r0, sp, #VI_INNER_CTX
    bl      mc_sha256_init

    movs    r10, #0
.Lvi_esp_loop:
    cmp     r10, r5
    bhs     .Lvi_esp_fin
    subs    r11, r5, r10
    cmp     r11, #256
    it      hi
    movhi   r11, #256

    mov     r0, r7
    mov     r1, r10
    add     r2, sp, #VI_BUF
    mov     r3, r11
    ldr     r12, [r6, #VT_READ]
    blx     r12
    cmp     r0, #0
    beq     .Lvi_flash_err

    add     r0, sp, #VI_WHOLE_CTX
    add     r1, sp, #VI_BUF
    mov     r2, r11
    bl      mc_sha256_update

    cmp     r10, r9
    bhs     .Lvi_esp_next
    subs    r2, r9, r10
    cmp     r2, r11
    it      hi
    movhi   r2, r11
    add     r0, sp, #VI_INNER_CTX
    add     r1, sp, #VI_BUF
    bl      mc_sha256_update
.Lvi_esp_next:
    adds    r10, r10, r11
    b       .Lvi_esp_loop

.Lvi_esp_fin:
    add     r0, sp, #VI_INNER_CTX
    add     r1, sp, #VI_HASH_A
    bl      mc_sha256_final

    /* If header[23] == 1 (hash_appended), verify body_sha == last32 */
    add     r0, sp, #VI_META
    ldrb    r1, [r0, #23]
    cmp     r1, #1
    bne     .Lvi_esp_whole
    add     r0, sp, #VI_HASH_A
    add     r1, sp, #(VI_META + 32)
    movs    r2, #32
    bl      ota_memeq
    cbz     r0, .Lvi_hash_err

.Lvi_esp_whole:
    add     r0, sp, #VI_WHOLE_CTX
    add     r1, sp, #VI_HASH_B
    bl      mc_sha256_final

    add     r0, sp, #VI_HASH_B
    adds    r1, r4, #OS_EXP_SHA256
    movs    r2, #32
    bl      ota_memeq
    cbz     r0, .Lvi_hash_err
    movs    r0, #OTA_ERR_OK
    b       .Lvi_ret

.Lvi_flash_err:
    movs    r0, #OTA_ERR_FLASH_ERROR
    b       .Lvi_ret
.Lvi_hash_err:
    movs    r0, #OTA_ERR_HASH_MISMATCH
    b       .Lvi_ret
.Lvi_bad_image:
    movs    r0, #OTA_ERR_BAD_IMAGE
.Lvi_ret:
    add     sp, sp, #VI_FRAME_SIZE
    pop     {r4-r11, pc}
    .size ota_verify_image, . - ota_verify_image
