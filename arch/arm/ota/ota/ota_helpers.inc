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

    .thumb_func
    .type ota_wbuf_append, %function
ota_wbuf_append:
    /* r0 = frame_sp, r1 = src, r2 = len -> r0 = 1 (ok) or 0 (flash err) */
    push    {r4-r8, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    ldr     r7, [r4, #68]           /* wbuf_fill */
    ldr     r8, [r4, #72]           /* flash_off */
.Lowba_lp:
    cbz     r6, .Lowba_ok
    rsb     r0, r7, #256            /* space = 256 - fill */
    cmp     r6, r0
    it      lo
    movlo   r0, r6                  /* chunk */
    add     r1, r4, #168
    add     r1, r1, r7              /* dst */
    mov     r2, r0
1:  ldrb    r3, [r5], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     1b
    subs    r6, r6, r0
    adds    r7, r7, r0
    cmp     r7, #256
    blo     .Lowba_lp
    ldr     r0, [r4, #8]            /* ctx */
    mov     r1, r8                  /* flash_off */
    add     r2, r4, #168            /* wbuf */
    movw    r3, #256
    ldr     r12, [r4, #4]           /* vt */
    ldr     r12, [r12, #VT_WRITE]
    blx     r12
    cbz     r0, .Lowba_err
    add     r8, r8, #256
    movs    r7, #0
    b       .Lowba_lp
.Lowba_ok:
    str     r7, [r4, #68]
    str     r8, [r4, #72]
    movs    r0, #1
    pop     {r4-r8, pc}
.Lowba_err:
    movs    r0, #0
    pop     {r4-r8, pc}
    .size ota_wbuf_append, . - ota_wbuf_append

    .thumb_func
    .type ota_bsdiff_stream_slot0, %function
ota_bsdiff_stream_slot0:
    /* r0 = OtaSession *s, r1 = patch, r2 = patch_len -> r0 = OTA_ERR_* */
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #428            /* 36 + 428 = 464 (8B aligned) */
    str     r0, [sp, #0]            /* s */
    ldr     r3, [r0, #OS_VT]
    cmp     r3, #0
    beq     .Lobds_fl_err
    ldr     r12, [r3, #VT_READ_RUNNING]
    cmp     r12, #0
    beq     .Lobds_fl_err
    str     r3, [sp, #4]            /* vt */
    ldr     r3, [r0, #OS_CTX]
    str     r3, [sp, #8]            /* ctx */
    ldr     r3, [r0, #OS_BASE_LEN]
    str     r3, [sp, #12]           /* old_len */
    ldr     r3, [r0, #OS_RAW_SIZE]
    str     r3, [sp, #16]           /* raw_size */

    mov     r4, r1                  /* patch */
    mov     r5, r2                  /* patch_len */
    cmp     r5, #32
    blo     .Lobds_raw_hdr
    ldr     r0, =.Lota_bs40_magic
    movs    r1, #0
1:  ldrb    r2, [r4, r1]
    ldrb    r3, [r0, r1]
    cmp     r2, r3
    bne     .Lobds_raw_hdr
    adds    r1, r1, #1
    cmp     r1, #8
    blo     1b

    /* BSDIFF40 32B header */
    movs    r0, #1
    str     r0, [sp, #20]           /* is_bs40 = 1 */
    adds    r0, r4, #8
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Lobds_bad_img
    mov     r6, r0                  /* ctrl_len */

    adds    r0, r4, #16
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Lobds_bad_img
    mov     r7, r0                  /* diff_len */

    adds    r0, r4, #24
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Lobds_bad_img
    ldr     r3, [sp, #16]           /* raw_size */
    cmp     r0, r3
    bne     .Lobds_bad_img

    subs    r0, r5, #32
    cmp     r6, r0
    bhi     .Lobds_bad_img
    subs    r0, r0, r6
    cmp     r7, r0
    bhi     .Lobds_bad_img

    adds    r0, r4, #32
    str     r0, [sp, #24]           /* ctrl_start */
    adds    r1, r0, r6
    str     r1, [sp, #28]           /* ctrl_end */
    str     r1, [sp, #32]           /* diff_start */
    adds    r2, r1, r7
    str     r2, [sp, #36]           /* diff_end */
    str     r2, [sp, #40]           /* extra_start */
    adds    r3, r4, r5
    str     r3, [sp, #44]           /* extra_end */
    b       .Lobds_pass0

.Lobds_raw_hdr:
    movs    r0, #0
    str     r0, [sp, #20]           /* is_bs40 = 0 */
    str     r4, [sp, #24]           /* ctrl_start = patch */
    adds    r0, r4, r5
    str     r0, [sp, #28]           /* ctrl_end = patch_end */
    str     r0, [sp, #32]
    str     r0, [sp, #36]
    str     r0, [sp, #40]
    str     r0, [sp, #44]

.Lobds_pass0:
    /* Dry-run validation pass before erasing staging flash */
    ldr     r4, [sp, #24]           /* c = ctrl_start */
    ldr     r5, [sp, #32]           /* d = diff_start */
    ldr     r6, [sp, #40]           /* e = extra_start */
    movs    r7, #0                  /* op = 0 */
    movs    r8, #0                  /* np = 0 */
.Lobds_p0_lp:
    ldr     r0, [sp, #20]
    cbz     r0, 1f
    ldr     r1, [sp, #16]
    cmp     r8, r1
    beq     .Lobds_p0_done
    b       2f
1:  ldr     r1, [sp, #28]
    cmp     r4, r1
    beq     .Lobds_p0_done
2:  ldr     r1, [sp, #28]
    subs    r1, r1, r4
    cmp     r1, #24
    blo     .Lobds_bad_img

    mov     r0, r4
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Lobds_bad_img
    mov     r9, r0                  /* mix */

    adds    r0, r4, #8
    bl      ota_bsdiff_offtin
    orrs    r1, r1, r2
    bne     .Lobds_bad_img
    mov     r10, r0                 /* copy */

    adds    r0, r4, #16
    bl      ota_bsdiff_offtin
    cmp     r1, #0
    bne     .Lobds_bad_img
    mov     r11, r0                 /* seek_mag */
    str     r2, [sp, #88]           /* seek_neg */
    adds    r4, r4, #24

    ldr     r0, [sp, #16]           /* raw_size */
    subs    r0, r0, r8
    cmp     r9, r0
    bhi     .Lobds_bad_img
    subs    r0, r0, r9
    cmp     r10, r0
    bhi     .Lobds_bad_img

    ldr     r0, [sp, #12]           /* old_len */
    subs    r0, r0, r7
    cmp     r9, r0
    bhi     .Lobds_bad_img

    ldr     r0, [sp, #20]
    cbz     r0, .Lobds_p0_raw
    ldr     r0, [sp, #36]           /* diff_end */
    subs    r0, r0, r5
    cmp     r9, r0
    bhi     .Lobds_bad_img
    add     r5, r5, r9
    ldr     r0, [sp, #44]           /* extra_end */
    subs    r0, r0, r6
    cmp     r10, r0
    bhi     .Lobds_bad_img
    add     r6, r6, r10
    b       .Lobds_p0_adv
.Lobds_p0_raw:
    ldr     r0, [sp, #28]
    subs    r0, r0, r4
    cmp     r9, r0
    bhi     .Lobds_bad_img
    subs    r0, r0, r9
    cmp     r10, r0
    bhi     .Lobds_bad_img
    add     r4, r4, r9
    add     r4, r4, r10

.Lobds_p0_adv:
    add     r7, r7, r9
    add     r8, r8, r9
    add     r8, r8, r10

    ldr     r0, [sp, #20]
    cbz     r0, 3f
    ldr     r1, [sp, #16]
    cmp     r8, r1
    beq     .Lobds_p0_done
    b       4f
3:  ldr     r1, [sp, #28]
    cmp     r4, r1
    beq     .Lobds_p0_done
4:  ldr     r2, [sp, #88]           /* seek_neg */
    cbnz    r2, 5f
    ldr     r0, [sp, #12]
    subs    r0, r0, r7
    cmp     r11, r0
    bhi     .Lobds_bad_img
    add     r7, r7, r11
    b       .Lobds_p0_lp
5:  cmp     r11, r7
    bhi     .Lobds_bad_img
    sub     r7, r7, r11
    b       .Lobds_p0_lp

.Lobds_p0_done:
    ldr     r0, [sp, #16]
    cmp     r8, r0
    bne     .Lobds_bad_img

    /* Erase staging flash [0, align4096(raw_size)) */
    movw    r1, #4095
    adds    r2, r0, r1
    bic     r2, r2, r1
    ldr     r0, [sp, #8]            /* ctx */
    movs    r1, #0
    ldr     r12, [sp, #4]           /* vt */
    ldr     r12, [r12, #VT_ERASE]
    blx     r12
    cmp     r0, #0
    beq     .Lobds_fl_err

    /* Pass 1: stream reconstruction into wbuf[256] -> VT_WRITE */
    ldr     r0, [sp, #24]; str r0, [sp, #48] /* ctrl_cur */
    ldr     r0, [sp, #32]; str r0, [sp, #52] /* diff_cur */
    ldr     r0, [sp, #40]; str r0, [sp, #56] /* extra_cur */
    movs    r0, #0
    str     r0, [sp, #60]           /* old_pos */
    str     r0, [sp, #64]           /* new_pos */
    str     r0, [sp, #68]           /* wbuf_fill */
    str     r0, [sp, #72]           /* flash_off */

.Lobds_p1_lp:
    ldr     r0, [sp, #20]
    cbz     r0, 1f
    ldr     r1, [sp, #64]
    ldr     r2, [sp, #16]
    cmp     r1, r2
    beq     .Lobds_p1_flush
    b       2f
1:  ldr     r1, [sp, #48]
    ldr     r2, [sp, #28]
    cmp     r1, r2
    beq     .Lobds_p1_flush
2:  ldr     r4, [sp, #48]           /* ctrl_cur */
    mov     r0, r4; bl ota_read_u32; str r0, [sp, #76] /* mix */
    adds    r0, r4, #8; bl ota_read_u32; str r0, [sp, #80] /* copy */
    adds    r0, r4, #16; bl ota_bsdiff_offtin
    str     r0, [sp, #84]           /* seek_lo */
    str     r2, [sp, #88]           /* seek_neg */
    adds    r4, r4, #24

    ldr     r0, [sp, #20]
    cbz     r0, 3f
    str     r4, [sp, #48]
    ldr     r5, [sp, #52]; str r5, [sp, #92] /* diff_src */
    ldr     r0, [sp, #76]; add r5, r5, r0; str r5, [sp, #52]
    ldr     r6, [sp, #56]; str r6, [sp, #96] /* extra_src */
    ldr     r0, [sp, #80]; add r6, r6, r0; str r6, [sp, #56]
    b       4f
3:  str     r4, [sp, #92]           /* diff_src */
    ldr     r0, [sp, #76]; add r4, r4, r0
    str     r4, [sp, #96]           /* extra_src */
    ldr     r0, [sp, #80]; add r4, r4, r0
    str     r4, [sp, #48]
4:
    /* Mix loop in 64B chunks */
    ldr     r7, [sp, #76]           /* rem = mix */
.Lobds_mix_lp:
    cbz     r7, .Lobds_copy
    movs    r8, #64
    cmp     r7, r8
    it      lo
    movlo   r8, r7                  /* n = min(rem, 64) */

    ldr     r0, [sp, #8]            /* ctx */
    ldr     r1, [sp, #60]           /* old_pos */
    add     r2, sp, #104            /* rbuf */
    mov     r3, r8
    ldr     r12, [sp, #4]
    ldr     r12, [r12, #VT_READ_RUNNING]
    blx     r12
    cmp     r0, #0
    beq     .Lobds_fl_err

    add     r0, sp, #104
    ldr     r1, [sp, #92]           /* diff_src */
    mov     r2, r8
5:  ldrb    r3, [r0]
    ldrb    r12, [r1], #1
    adds    r3, r3, r12
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     5b
    str     r1, [sp, #92]

    mov     r0, sp
    add     r1, sp, #104
    mov     r2, r8
    bl      ota_wbuf_append
    cmp     r0, #0
    beq     .Lobds_fl_err

    ldr     r0, [sp, #60]; add r0, r0, r8; str r0, [sp, #60]
    ldr     r0, [sp, #64]; add r0, r0, r8; str r0, [sp, #64]
    subs    r7, r7, r8
    b       .Lobds_mix_lp

.Lobds_copy:
    ldr     r2, [sp, #80]           /* copy */
    cbz     r2, .Lobds_seek
    mov     r0, sp
    ldr     r1, [sp, #96]           /* extra_src */
    bl      ota_wbuf_append
    cmp     r0, #0
    beq     .Lobds_fl_err
    ldr     r0, [sp, #64]
    ldr     r1, [sp, #80]
    add     r0, r0, r1
    str     r0, [sp, #64]

.Lobds_seek:
    ldr     r0, [sp, #20]
    cbz     r0, 6f
    ldr     r1, [sp, #64]
    ldr     r2, [sp, #16]
    cmp     r1, r2
    beq     .Lobds_p1_flush
    b       7f
6:  ldr     r1, [sp, #48]
    ldr     r2, [sp, #28]
    cmp     r1, r2
    beq     .Lobds_p1_flush
7:  ldr     r0, [sp, #60]           /* old_pos */
    ldr     r1, [sp, #84]           /* seek_lo */
    ldr     r2, [sp, #88]           /* seek_neg */
    cbnz    r2, 8f
    add     r0, r0, r1
    str     r0, [sp, #60]
    b       .Lobds_p1_lp
8:  sub     r0, r0, r1
    str     r0, [sp, #60]
    b       .Lobds_p1_lp

.Lobds_p1_flush:
    ldr     r7, [sp, #68]           /* wbuf_fill */
    cbz     r7, .Lobds_ok
    adds    r8, r7, #3
    bic     r8, r8, #3              /* align4(fill) */
    movs    r0, #0xFF
    add     r1, sp, #168
9:  cmp     r7, r8
    bhs     10f
    strb    r0, [r1, r7]
    adds    r7, r7, #1
    b       9b
10: ldr     r0, [sp, #8]            /* ctx */
    ldr     r1, [sp, #72]           /* flash_off */
    add     r2, sp, #168
    mov     r3, r8
    ldr     r12, [sp, #4]
    ldr     r12, [r12, #VT_WRITE]
    blx     r12
    cbz     r0, .Lobds_fl_err

.Lobds_ok:
    movs    r0, #OTA_ERR_OK
    add     sp, sp, #428
    pop     {r4-r11, pc}
.Lobds_bad_img:
    movs    r0, #OTA_ERR_BAD_IMAGE
    add     sp, sp, #428
    pop     {r4-r11, pc}
.Lobds_fl_err:
    movs    r0, #OTA_ERR_FLASH_ERROR
    add     sp, sp, #428
    pop     {r4-r11, pc}
    .size ota_bsdiff_stream_slot0, . - ota_bsdiff_stream_slot0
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
