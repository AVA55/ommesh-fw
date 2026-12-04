/* ============================================================================
 * Internal: ota_probe_running_rv32(OtaSession *s, u8 *out_sha8) -> u32 run_len
 * ============================================================================ */
    .section .text.ota_helpers, "ax", @progbits
    .balign 4
    .type ota_probe_running_rv32, @function
ota_probe_running_rv32:
    addi sp, sp, -464
    sw   ra,  0(sp)
    sw   s0,  4(sp)
    sw   s1,  8(sp)
    sw   s2, 12(sp)
    sw   s3, 16(sp)
    sw   s4, 20(sp)
    sw   s5, 24(sp)
    sw   s6, 28(sp)
    /* sp+40..147: sha256_ctx (108B), sp+148..179: digest[32], sp+180..435: buf[256] */
    mv   s0, a0                 /* s */
    mv   s1, a1                 /* out_sha8 */

    lw   s2, OTA_VT(s0)
    beqz s2, .Lprr_none
    lw   t0, VT_RUN_CAP(s2)
    beqz t0, .Lprr_none
    lw   t1, VT_READ_RUN(s2)
    beqz t1, .Lprr_none

    lw   a0, OTA_CTX(s0)
    jalr ra, t0, 0
    mv   s3, a0                 /* run_cap */
    li   t0, 64
    bltu s3, t0, .Lprr_none

    lw   t0, VT_FORMAT(s2)
    bnez t0, .Lprr_nrf

    /* ESP (0xE9): parse header + segment lengths */
    lw   t0, VT_READ_RUN(s2)
    lw   a0, OTA_CTX(s0)
    li   a1, 0
    addi a2, sp, 180
    li   a3, 24
    jalr ra, t0, 0
    beqz a0, .Lprr_none

    lbu  t0, 180(sp)
    li   t1, OTA_ESP_IMAGE_MAGIC
    bne  t0, t1, .Lprr_none

    lbu  s4, 181(sp)            /* seg_count */
    lbu  s5, 203(sp)            /* hdr[23] hash_appended */
    li   s6, 24                 /* off */
.Lprr_seg:
    beqz s4, .Lprr_seg_done
    addi t0, s6, 8
    bgtu t0, s3, .Lprr_none
    lw   t0, VT_READ_RUN(s2)
    lw   a0, OTA_CTX(s0)
    mv   a1, s6
    addi a2, sp, 180
    li   a3, 8
    jalr ra, t0, 0
    beqz a0, .Lprr_none
    lbu  t0, 184(sp)
    lbu  t1, 185(sp)
    lbu  t2, 186(sp)
    lbu  t3, 187(sp)
    slli t1, t1, 8
    slli t2, t2, 16
    slli t3, t3, 24
    or   t0, t0, t1
    or   t2, t2, t3
    or   t0, t0, t2             /* seg_len */
    addi s6, s6, 8
    sub  t1, s3, s6
    bgtu t0, t1, .Lprr_none
    add  s6, s6, t0
    addi s4, s4, -1
    j    .Lprr_seg

.Lprr_seg_done:
    srli s6, s6, 4
    addi s6, s6, 1
    slli s6, s6, 4
    li   t0, 1
    bne  s5, t0, 1f
    addi s6, s6, 32
1:  bgtu s6, s3, .Lprr_none
    j    .Lprr_hash

.Lprr_nrf:
    addi s4, s3, -64            /* max_off */
    li   s5, 0                  /* off */
.Lprr_nrf_lp:
    bgtu s5, s4, .Lprr_none
    lw   t0, VT_READ_RUN(s2)
    lw   a0, OTA_CTX(s0)
    mv   a1, s5
    addi a2, sp, 180
    li   a3, 64
    jalr ra, t0, 0
    beqz a0, .Lprr_none
    lw   t0, 180(sp)
    li   t1, 0x5352434D         /* "MCRS" */
    bne  t0, t1, .Lprr_nrf_nx
    lw   t0, 184(sp)
    li   t1, 0x46524E2D         /* "-NRF" */
    bne  t0, t1, .Lprr_nrf_nx
    lw   t0, 188(sp)
    bne  t0, s5, .Lprr_nrf_nx
    lw   t0, 192(sp)
    lw   t1, VT_LOAD_ADDR(s2)
    bne  t0, t1, .Lprr_nrf_nx
    lw   t0, 196(sp)
    lw   t1, VT_CHIP_ID(s2)
    bne  t0, t1, .Lprr_nrf_nx
    addi s6, s5, 64
    j    .Lprr_hash
.Lprr_nrf_nx:
    addi s5, s5, 4
    j    .Lprr_nrf_lp

.Lprr_hash:
    addi a0, sp, 40
    call mc_sha256_init
    li   s4, 0
.Lprr_hlp:
    bgeu s4, s6, .Lprr_hfin
    sub  s5, s6, s4
    li   t0, 256
    bleu s5, t0, 2f
    mv   s5, t0
2:  lw   t0, VT_READ_RUN(s2)
    lw   a0, OTA_CTX(s0)
    mv   a1, s4
    addi a2, sp, 180
    mv   a3, s5
    jalr ra, t0, 0
    beqz a0, .Lprr_none
    addi a0, sp, 40
    addi a1, sp, 180
    mv   a2, s5
    call mc_sha256_update
    add  s4, s4, s5
    j    .Lprr_hlp
.Lprr_hfin:
    addi a0, sp, 40
    addi a1, sp, 148
    call mc_sha256_final
    lw   t0, 148(sp)
    sw   t0, 0(s1)
    lw   t0, 152(sp)
    sw   t0, 4(s1)
    mv   a0, s6
    j    .Lprr_ret

.Lprr_none:
    li   a0, 0
.Lprr_ret:
    lw   ra,  0(sp)
    lw   s0,  4(sp)
    lw   s1,  8(sp)
    lw   s2, 12(sp)
    lw   s3, 16(sp)
    lw   s4, 20(sp)
    lw   s5, 24(sp)
    lw   s6, 28(sp)
    addi sp, sp, 464
    ret
    .size ota_probe_running_rv32, .-ota_probe_running_rv32

/* ============================================================================
 * Internal: ota_check_running_sha256(OtaSession *s, u32 len, const u8 *exp32)
 *           -> u32 (1=match, 0=mismatch/err)
 * Stack: 448 bytes (16B aligned):
 *   +0..+39   : saved ra, s0..s7
 *   +40..+147 : sha256_ctx (108B)
 *   +148..+179: digest[32]
 *   +180..+435: read_buf[256]
 * ============================================================================ */
    .section .text.ota_helpers, "ax", @progbits
    .balign 4
    .type ota_check_running_sha256, @function
ota_check_running_sha256:
    addi sp, sp, -448
    sw   ra,  0(sp)
    sw   s0,  4(sp)
    sw   s1,  8(sp)
    sw   s2, 12(sp)
    sw   s3, 16(sp)
    sw   s4, 20(sp)
    sw   s5, 24(sp)

    mv   s0, a0                 /* s */
    mv   s1, a1                 /* len */
    mv   s2, a2                 /* exp32 */

    addi a0, sp, 40
    call mc_sha256_init

    li   s3, 0                  /* offset */
.Lcrs_loop:
    bgeu s3, s1, .Lcrs_fin
    sub  s4, s1, s3
    li   t0, 256
    bleu s4, t0, 1f
    mv   s4, t0                 /* n */
1:
    lw   t0, OTA_VT(s0)
    lw   t0, VT_READ_RUN(t0)
    beqz t0, .Lcrs_fail
    lw   a0, OTA_CTX(s0)
    mv   a1, s3
    addi a2, sp, 180
    mv   a3, s4
    jalr ra, t0, 0
    beqz a0, .Lcrs_fail

    addi a0, sp, 40
    addi a1, sp, 180
    mv   a2, s4
    call mc_sha256_update

    add  s3, s3, s4
    j    .Lcrs_loop

.Lcrs_fin:
    addi a0, sp, 40
    addi a1, sp, 148
    call mc_sha256_final

    /* Constant-time compare digest (sp+148) vs exp32 (s2) */
    li   t0, 0
    li   t1, 0
    li   t2, 32
2:
    addi t3, sp, 148
    add  t3, t3, t0
    lbu  t3, 0(t3)
    add  t4, s2, t0
    lbu  t4, 0(t4)
    xor  t3, t3, t4
    or   t1, t1, t3
    addi t0, t0, 1
    bltu t0, t2, 2b
    seqz a0, t1
    j    .Lcrs_ret

.Lcrs_fail:
    li   a0, 0
.Lcrs_ret:
    lw   ra,  0(sp)
    lw   s0,  4(sp)
    lw   s1,  8(sp)
    lw   s2, 12(sp)
    lw   s3, 16(sp)
    lw   s4, 20(sp)
    lw   s5, 24(sp)
    addi sp, sp, 448
    ret
    .size ota_check_running_sha256, .-ota_check_running_sha256

/* ============================================================================
 * Internal: ota_write_slot0(OtaSession *s, const u8 *img, u32 img_len) -> u32 ota_err
 *   Erases sectors covering [0..img_len) and writes img (4B padded with 0xFF).
 * ============================================================================ */
    .balign 4
    .type ota_write_slot0, @function
ota_write_slot0:
    addi sp, sp, -48
    sw   ra,  0(sp)
    sw   s0,  4(sp)
    sw   s1,  8(sp)
    sw   s2, 12(sp)
    sw   s3, 16(sp)
    sw   s4, 20(sp)

    mv   s0, a0                 /* s */
    mv   s1, a1                 /* img */
    mv   s2, a2                 /* img_len */

    /* Erase sector_align(img_len) bytes at offset 0 */
    li   t0, 4095
    add  t0, s2, t0
    li   t1, -4096
    and  a2, t0, t1             /* erase_len */
    lw   t0, OTA_VT(s0)
    lw   t0, VT_ERASE(t0)
    lw   a0, OTA_CTX(s0)
    li   a1, 0
    jalr ra, t0, 0
    beqz a0, .Lws_flash_err

    /* Write aligned prefix */
    andi s3, s2, -4
    beqz s3, .Lws_tail
    lw   t0, OTA_VT(s0)
    lw   t0, VT_WRITE(t0)
    lw   a0, OTA_CTX(s0)
    li   a1, 0
    mv   a2, s1
    mv   a3, s3
    jalr ra, t0, 0
    beqz a0, .Lws_flash_err

.Lws_tail:
    sub  t0, s2, s3
    beqz t0, .Lws_ok
    li   t1, -1
    sw   t1, 32(sp)
    add  t1, s1, s3
    addi t2, sp, 32
1:
    lbu  t3, 0(t1)
    sb   t3, 0(t2)
    addi t1, t1, 1
    addi t2, t2, 1
    addi t0, t0, -1
    bnez t0, 1b

    lw   t0, OTA_VT(s0)
    lw   t0, VT_WRITE(t0)
    lw   a0, OTA_CTX(s0)
    mv   a1, s3
    addi a2, sp, 32
    li   a3, 4
    jalr ra, t0, 0
    beqz a0, .Lws_flash_err

.Lws_ok:
    li   a0, OTA_ERR_OK
    j    .Lws_ret
.Lws_flash_err:
    li   a0, OTA_ERR_FLASH_ERROR
.Lws_ret:
    lw   ra,  0(sp)
    lw   s0,  4(sp)
    lw   s1,  8(sp)
    lw   s2, 12(sp)
    lw   s3, 16(sp)
    lw   s4, 20(sp)
    addi sp, sp, 48
    ret
    .size ota_write_slot0, .-ota_write_slot0

/* ============================================================================
 * Internal: ota_stage_compressed_or_delta(OtaSession *s) -> u32 ota_err
 *   Uses s->scratch_buf (s->scratch_cap) to inflate zlib (and apply bsdiff40
 *   against running firmware if OTA_FLAG_DELTA), then writes to slot offset 0.
 * ============================================================================ */
    .balign 4
    .type ota_stage_compressed_or_delta, @function
ota_stage_compressed_or_delta:
    addi sp, sp, -64
    sw   ra,  0(sp)
    sw   s0,  4(sp)
    sw   s1,  8(sp)
    sw   s2, 12(sp)
    sw   s3, 16(sp)
    sw   s4, 20(sp)
    sw   s5, 24(sp)
    sw   s6, 28(sp)
    sw   s7, 32(sp)
    sw   s8, 36(sp)

    mv   s0, a0                 /* s */
    lw   s1, OTA_SCRATCH_BUF(s0)
    lw   s2, OTA_SCRATCH_CAP(s0)
    beqz s1, .Lscd_too_large

    lw   s3, OTA_SIZE(s0)       /* comp_size */
    lw   s4, OTA_RAW_SIZE(s0)   /* raw_size */
    lw   s5, OTA_FLAGS(s0)

    /* Round comp_size up to 4 */
    addi t0, s3, 3
    andi s6, t0, -4             /* comp_aligned */
    bgtu s6, s2, .Lscd_too_large

    /* Read compressed bytes from slot base_offset into scratch[0..comp_size] */
    lw   t0, OTA_VT(s0)
    lw   t0, VT_READ(t0)
    lw   a0, OTA_CTX(s0)
    lw   a1, OTA_BASE_OFF(s0)
    mv   a2, s1                 /* comp_buf */
    mv   a3, s3
    jalr ra, t0, 0
    beqz a0, .Lscd_flash_err

    andi t0, s5, OTA_FLAG_DELTA
    bnez t0, .Lscd_delta

    /* --- ZLIB-only path: inflate into scratch[comp_aligned..] --- */
    sub  t0, s2, s6             /* rem_cap */
    bgtu s4, t0, .Lscd_too_large
    mv   a0, s1                 /* in = comp_buf */
    mv   a1, s3                 /* in_len */
    add  s7, s1, s6             /* out = raw_buf */
    mv   a2, s7
    mv   a3, s4                 /* out_cap = raw_size */
    call mc_zlib_decompress
    bne  a0, s4, .Lscd_bad_img

    mv   a0, s0
    mv   a1, s7
    mv   a2, s4
    call ota_write_slot0
    j    .Lscd_ret

    /* --- DELTA path (ZLIB + streaming bsdiff40 / raw bsdiff) --- */
.Lscd_delta:
    /* Inflate zlib patch stream into scratch[comp_aligned..scratch_cap) */
    bgeu s6, s2, .Lscd_too_large
    add  s8, s1, s6             /* patch_buf */
    sub  a3, s2, s6             /* patch_cap */
    mv   a0, s1                 /* comp_buf */
    mv   a1, s3                 /* comp_size */
    mv   a2, s8                 /* patch_buf */
    call mc_zlib_decompress
    bltz a0, .Lscd_bad_img

    mv   a2, a0                 /* patch_len */
    mv   a1, s8                 /* patch_buf */
    mv   a0, s0                 /* OtaSession *s */
    call ota_bsdiff_stream_slot0
    j    .Lscd_ret

.Lscd_too_large:
    li   a0, OTA_ERR_TOO_LARGE
    j    .Lscd_ret
.Lscd_flash_err:
    li   a0, OTA_ERR_FLASH_ERROR
    j    .Lscd_ret
.Lscd_bad_img:
    li   a0, OTA_ERR_BAD_IMAGE

.Lscd_ret:
    lw   ra,  0(sp)
    lw   s0,  4(sp)
    lw   s1,  8(sp)
    lw   s2, 12(sp)
    lw   s3, 16(sp)
    lw   s4, 20(sp)
    lw   s5, 24(sp)
    lw   s6, 28(sp)
    lw   s7, 32(sp)
    lw   s8, 36(sp)
    addi sp, sp, 64
    ret
    .size ota_stage_compressed_or_delta, .-ota_stage_compressed_or_delta

    .section .rodata.ota_bs40, "a", @progbits
.Lrv_ota_bs40_magic:
    .ascii "BSDIFF40"
    .text

    .balign 4
    .type ota_rv_offtin, @function
ota_rv_offtin:
    /* a0 = ptr -> a0 = lo32, a1 = mag_hi32, a2 = neg_flag (0/1) */
    lbu  t0, 0(a0); lbu t1, 1(a0); lbu t2, 2(a0); lbu t3, 3(a0)
    slli t1, t1, 8; slli t2, t2, 16; slli t3, t3, 24
    or   t0, t0, t1; or t2, t2, t3; or t4, t0, t2
    lbu  t0, 4(a0); lbu t1, 5(a0); lbu t2, 6(a0); lbu t3, 7(a0)
    srli a2, t3, 7
    andi t3, t3, 0x7F
    slli t1, t1, 8; slli t2, t2, 16; slli t3, t3, 24
    or   t0, t0, t1; or t2, t2, t3; or a1, t0, t2
    mv   a0, t4
    ret
    .size ota_rv_offtin, .-ota_rv_offtin

    .balign 4
    .type ota_rv_wbuf_append, @function
ota_rv_wbuf_append:
    /* a0 = frame_sp, a1 = src, a2 = len -> a0 = 1 (ok) / 0 (err) */
    addi sp, sp, -32
    sw   ra,  0(sp)
    sw   s0,  4(sp)
    sw   s1,  8(sp)
    sw   s2, 12(sp)
    sw   s3, 16(sp)
    sw   s4, 20(sp)
    mv   s0, a0
    mv   s1, a1
    mv   s2, a2
    lw   s3, 120(s0)            /* wbuf_fill */
    lw   s4, 124(s0)            /* flash_off */
.Lrwba_lp:
    beqz s2, .Lrwba_ok
    li   t0, 256
    sub  t0, t0, s3             /* space */
    bleu t0, s2, 1f; mv t0, s2
1:  addi t1, s0, 224
    add  t1, t1, s3             /* dst */
    mv   t2, t0
2:  lbu  t3, 0(s1); sb t3, 0(t1)
    addi s1, s1, 1; addi t1, t1, 1; addi t2, t2, -1; bnez t2, 2b
    sub  s2, s2, t0
    add  s3, s3, t0
    li   t0, 256
    bltu s3, t0, .Lrwba_lp
    lw   t0, 56(s0)             /* vt */
    lw   t0, VT_WRITE(t0)
    lw   a0, 60(s0)             /* ctx */
    mv   a1, s4
    addi a2, s0, 224
    li   a3, 256
    jalr ra, t0, 0
    beqz a0, .Lrwba_err
    addi s4, s4, 256
    li   s3, 0
    j    .Lrwba_lp
.Lrwba_ok:
    sw   s3, 120(s0)
    sw   s4, 124(s0)
    li   a0, 1
    j    .Lrwba_ret
.Lrwba_err:
    li   a0, 0
.Lrwba_ret:
    lw   ra,  0(sp); lw s0, 4(sp); lw s1, 8(sp); lw s2, 12(sp); lw s3, 16(sp); lw s4, 20(sp)
    addi sp, sp, 32
    ret
    .size ota_rv_wbuf_append, .-ota_rv_wbuf_append

    .balign 4
    .type ota_bsdiff_stream_slot0, @function
ota_bsdiff_stream_slot0:
    /* a0 = OtaSession *s, a1 = patch, a2 = patch_len -> a0 = OTA_ERR_* */
    addi sp, sp, -480
    sw   ra,  0(sp); sw s0,  4(sp); sw s1,  8(sp); sw s2, 12(sp)
    sw   s3, 16(sp); sw s4, 20(sp); sw s5, 24(sp); sw s6, 28(sp)
    sw   s7, 32(sp); sw s8, 36(sp); sw s9, 40(sp); sw s10, 44(sp); sw s11, 48(sp)

    lw   t0, OTA_VT(a0)
    beqz t0, .Lrbds_fl_err
    lw   t1, VT_READ_RUN(t0)
    beqz t1, .Lrbds_fl_err
    sw   t0, 56(sp)             /* vt */
    lw   t1, OTA_CTX(a0);      sw t1, 60(sp) /* ctx */
    lw   t1, OTA_BASE_LEN(a0); sw t1, 64(sp) /* old_len */
    lw   t1, OTA_RAW_SIZE(a0); sw t1, 68(sp) /* raw_size */

    mv   s0, a1                 /* patch */
    mv   s1, a2                 /* patch_len */
    li   t0, 32
    bltu s1, t0, .Lrbds_raw_hdr
    la   t1, .Lrv_ota_bs40_magic
    li   t2, 0; li t3, 8
1:  add  t4, s0, t2; lbu t4, 0(t4)
    add  t5, t1, t2; lbu t5, 0(t5)
    bne  t4, t5, .Lrbds_raw_hdr
    addi t2, t2, 1; bltu t2, t3, 1b

    li   t0, 1; sw t0, 72(sp)   /* is_bs40 = 1 */
    addi a0, s0, 8;  call ota_rv_offtin; or t0, a1, a2; bnez t0, .Lrbds_bad_img; mv s2, a0 /* ctrl_len */
    addi a0, s0, 16; call ota_rv_offtin; or t0, a1, a2; bnez t0, .Lrbds_bad_img; mv s3, a0 /* diff_len */
    addi a0, s0, 24; call ota_rv_offtin; or t0, a1, a2; bnez t0, .Lrbds_bad_img
    lw   t1, 68(sp); bne a0, t1, .Lrbds_bad_img
    addi t0, s1, -32
    bgtu s2, t0, .Lrbds_bad_img
    sub  t0, t0, s2
    bgtu s3, t0, .Lrbds_bad_img

    addi t0, s0, 32; sw t0, 76(sp) /* ctrl_start */
    add  t1, t0, s2; sw t1, 80(sp) /* ctrl_end */
    sw   t1, 84(sp)                /* diff_start */
    add  t2, t1, s3; sw t2, 88(sp) /* diff_end */
    sw   t2, 92(sp)                /* extra_start */
    add  t3, s0, s1; sw t3, 96(sp) /* extra_end */
    j    .Lrbds_pass0

.Lrbds_raw_hdr:
    sw   zero, 72(sp)           /* is_bs40 = 0 */
    sw   s0, 76(sp)
    add  t0, s0, s1
    sw   t0, 80(sp); sw t0, 84(sp); sw t0, 88(sp); sw t0, 92(sp); sw t0, 96(sp)

.Lrbds_pass0:
    lw   s0, 76(sp)             /* c */
    lw   s1, 84(sp)             /* d */
    lw   s2, 92(sp)             /* e */
    li   s3, 0                  /* op */
    li   s4, 0                  /* np */
.Lrbds_p0_lp:
    lw   t0, 72(sp)
    beqz t0, 1f
    lw   t1, 68(sp); beq s4, t1, .Lrbds_p0_done; j 2f
1:  lw   t1, 80(sp); beq s0, t1, .Lrbds_p0_done
2:  lw   t1, 80(sp); sub t1, t1, s0; li t2, 24; bltu t1, t2, .Lrbds_bad_img
    mv   a0, s0;     call ota_rv_offtin; or t0, a1, a2; bnez t0, .Lrbds_bad_img; mv s5, a0 /* mix */
    addi a0, s0, 8;  call ota_rv_offtin; or t0, a1, a2; bnez t0, .Lrbds_bad_img; mv s6, a0 /* copy */
    addi a0, s0, 16; call ota_rv_offtin; bnez a1, .Lrbds_bad_img; mv s7, a0; mv s8, a2
    addi s0, s0, 24

    lw   t0, 68(sp); sub t0, t0, s4
    bgtu s5, t0, .Lrbds_bad_img
    sub  t0, t0, s5
    bgtu s6, t0, .Lrbds_bad_img
    lw   t0, 64(sp); sub t0, t0, s3
    bgtu s5, t0, .Lrbds_bad_img

    lw   t0, 72(sp); beqz t0, 3f
    lw   t0, 88(sp); sub t0, t0, s1; bgtu s5, t0, .Lrbds_bad_img; add s1, s1, s5
    lw   t0, 96(sp); sub t0, t0, s2; bgtu s6, t0, .Lrbds_bad_img; add s2, s2, s6
    j    4f
3:  lw   t0, 80(sp); sub t0, t0, s0; bgtu s5, t0, .Lrbds_bad_img
    sub  t0, t0, s5; bgtu s6, t0, .Lrbds_bad_img
    add  s0, s0, s5; add s0, s0, s6
4:  add  s3, s3, s5; add s4, s4, s5; add s4, s4, s6
    lw   t0, 72(sp); beqz t0, 5f
    lw   t1, 68(sp); beq s4, t1, .Lrbds_p0_done; j 6f
5:  lw   t1, 80(sp); beq s0, t1, .Lrbds_p0_done
6:  bnez s8, 7f
    lw   t0, 64(sp); sub t0, t0, s3; bgtu s7, t0, .Lrbds_bad_img; add s3, s3, s7; j .Lrbds_p0_lp
7:  bgtu s7, s3, .Lrbds_bad_img; sub s3, s3, s7; j .Lrbds_p0_lp

.Lrbds_p0_done:
    lw   t0, 68(sp); bne s4, t0, .Lrbds_bad_img
    /* Erase staging flash [0, align4096(raw_size)) */
    li   t1, 4095; add t0, t0, t1; li t1, -4096; and a2, t0, t1
    lw   t0, 56(sp); lw t0, VT_ERASE(t0)
    lw   a0, 60(sp); li a1, 0
    jalr ra, t0, 0
    beqz a0, .Lrbds_fl_err

    /* Pass 1: stream reconstruction */
    lw   s0, 76(sp)             /* ctrl_cur */
    lw   s1, 84(sp)             /* diff_cur */
    lw   s2, 92(sp)             /* extra_cur */
    li   s3, 0                  /* old_pos */
    li   s4, 0                  /* new_pos */
    sw   zero, 120(sp)          /* wbuf_fill */
    sw   zero, 124(sp)          /* flash_off */

.Lrbds_p1_lp:
    lw   t0, 72(sp); beqz t0, 1f
    lw   t1, 68(sp); beq s4, t1, .Lrbds_p1_flush; j 2f
1:  lw   t1, 80(sp); beq s0, t1, .Lrbds_p1_flush
2:  mv   a0, s0;     call ota_rv_offtin; mv s5, a0              /* mix */
    addi a0, s0, 8;  call ota_rv_offtin; mv s6, a0              /* copy */
    addi a0, s0, 16; call ota_rv_offtin; mv s7, a0; mv s8, a2   /* seek_lo, seek_neg */
    addi s0, s0, 24
    lw   t0, 72(sp); beqz t0, 3f
    mv   s9, s1; add s1, s1, s5     /* diff_src */
    mv   s10, s2; add s2, s2, s6    /* extra_src */
    j    4f
3:  mv   s9, s0; add s10, s0, s5; add s0, s10, s6
4:
.Lrbds_mix_lp:
    beqz s5, .Lrbds_copy
    li   s11, 64
    bleu s11, s5, 5f; mv s11, s5
5:  lw   t0, 56(sp); lw t0, VT_READ_RUN(t0)
    lw   a0, 60(sp); mv a1, s3; addi a2, sp, 160; mv a3, s11
    jalr ra, t0, 0
    beqz a0, .Lrbds_fl_err

    addi t0, sp, 160
    mv   t1, s11
6:  lbu  t2, 0(t0); lbu t3, 0(s9); add t2, t2, t3; sb t2, 0(t0)
    addi t0, t0, 1; addi s9, s9, 1; addi t1, t1, -1; bnez t1, 6b

    mv   a0, sp; addi a1, sp, 160; mv a2, s11
    call ota_rv_wbuf_append
    beqz a0, .Lrbds_fl_err
    add  s3, s3, s11; add s4, s4, s11; sub s5, s5, s11
    j    .Lrbds_mix_lp

.Lrbds_copy:
    beqz s6, .Lrbds_seek
    mv   a0, sp; mv a1, s10; mv a2, s6
    call ota_rv_wbuf_append
    beqz a0, .Lrbds_fl_err
    add  s4, s4, s6

.Lrbds_seek:
    lw   t0, 72(sp); beqz t0, 7f
    lw   t1, 68(sp); beq s4, t1, .Lrbds_p1_flush; j 8f
7:  lw   t1, 80(sp); beq s0, t1, .Lrbds_p1_flush
8:  bnez s8, 9f
    add  s3, s3, s7; j .Lrbds_p1_lp
9:  sub  s3, s3, s7; j .Lrbds_p1_lp

.Lrbds_p1_flush:
    lw   s5, 120(sp)
    beqz s5, .Lrbds_ok
    addi s6, s5, 3; andi s6, s6, -4
    li   t0, 0xFF
    addi t1, sp, 224
10: bgeu s5, s6, 11f
    add  t2, t1, s5; sb t0, 0(t2); addi s5, s5, 1; j 10b
11: lw   t0, 56(sp); lw t0, VT_WRITE(t0)
    lw   a0, 60(sp); lw a1, 124(sp); addi a2, sp, 224; mv a3, s6
    jalr ra, t0, 0
    beqz a0, .Lrbds_fl_err

.Lrbds_ok:
    li   a0, OTA_ERR_OK; j .Lrbds_ret
.Lrbds_bad_img:
    li   a0, OTA_ERR_BAD_IMAGE; j .Lrbds_ret
.Lrbds_fl_err:
    li   a0, OTA_ERR_FLASH_ERROR
.Lrbds_ret:
    lw   ra,  0(sp); lw s0,  4(sp); lw s1,  8(sp); lw s2, 12(sp)
    lw   s3, 16(sp); lw s4, 20(sp); lw s5, 24(sp); lw s6, 28(sp)
    lw   s7, 32(sp); lw s8, 36(sp); lw s9, 40(sp); lw s10, 44(sp); lw s11, 48(sp)
    addi sp, sp, 480
    ret
    .size ota_bsdiff_stream_slot0, .-ota_bsdiff_stream_slot0

/* ============================================================================
 * Internal: ota_verify_staged_image(OtaSession *s) -> u32 ota_err
 *   Supports BOTH:
 *     - ESP image format (vt->format_type == 0): 0xE9 magic, chip_id at +12
 *       (ESP32-C6 = 0x000D, ESP32-S3 = 0x0009), appended SHA-256 if hdr[23]==1,
 *       plus expected_sha256 check!
 *     - nRF52 image format (vt->format_type == 1): 64-byte "MCRS-NRF" trailer
 *       at size-64 (app_len, load_addr, chip_id, app_sha256), plus expected_sha256!
 *
 * Stack frame (688 bytes, 16B aligned):
 *   +0..+55    : saved ra, s0..s11
 *   +56..+163  : whole_sha ctx (108B)
 *   +164..+271 : body_sha ctx  (108B)
 *   +272..+303 : digest_whole[32]
 *   +304..+335 : digest_body[32]
 *   +336..+399 : hdr_or_trailer[64]
 *   +400..+655 : read_buf[256]
 * ============================================================================ */
    .equ VS_WHOLE_CTX,  56
    .equ VS_BODY_CTX,   164
    .equ VS_DIG_WHOLE,  272
    .equ VS_DIG_BODY,   304
    .equ VS_HDR_BUF,    336
    .equ VS_READ_BUF,   400
    .equ VS_FRAME,      688

    .balign 4
    .type ota_verify_staged_image, @function
ota_verify_staged_image:
    addi sp, sp, -VS_FRAME
    sw   ra,  0(sp)
    sw   s0,  4(sp)
    sw   s1,  8(sp)
    sw   s2, 12(sp)
    sw   s3, 16(sp)
    sw   s4, 20(sp)
    sw   s5, 24(sp)
    sw   s6, 28(sp)
    sw   s7, 32(sp)
    sw   s8, 36(sp)
    sw   s9, 40(sp)
    sw   s10, 44(sp)
    sw   s11, 48(sp)

    mv   s0, a0                 /* s */
    lw   s1, OTA_RAW_SIZE(s0)   /* image size */
    lw   s2, OTA_VT(s0)
    lw   s3, VT_FORMAT(s2)      /* 0=ESP, 1=NRF */

    /* Init whole_sha and body_sha */
    addi a0, sp, VS_WHOLE_CTX
    call mc_sha256_init
    addi a0, sp, VS_BODY_CTX
    call mc_sha256_init

    bnez s3, .Lvs_nrf

/* --- ESP image verification (ESP32-C6 chip_id=0x000D, ESP32-S3=0x0009) --- */
    li   t0, 64
    bleu s1, t0, .Lvs_bad_img
    addi s4, s1, -32            /* body_len = size - 32 */

    /* Read 24-byte ESP header at offset 0 into sp + VS_HDR_BUF */
    lw   t0, VT_READ(s2)
    lw   a0, OTA_CTX(s0)
    li   a1, 0
    addi a2, sp, VS_HDR_BUF
    li   a3, 24
    jalr ra, t0, 0
    beqz a0, .Lvs_flash_err

    /* Check magic == 0xE9 and chip_id (u16 LE at +12) == vt->chip_id */
    lbu  t0, (VS_HDR_BUF + 0)(sp)
    li   t1, OTA_ESP_IMAGE_MAGIC
    bne  t0, t1, .Lvs_bad_img

    lbu  t0, (VS_HDR_BUF + 12)(sp)
    lbu  t1, (VS_HDR_BUF + 13)(sp)
    slli t1, t1, 8
    or   t0, t0, t1
    lw   t1, VT_CHIP_ID(s2)
    bne  t0, t1, .Lvs_bad_img

    /* Save hash_appended = hdr[23] in s5 */
    lbu  s5, (VS_HDR_BUF + 23)(sp)

    /* Read 32-byte appended SHA-256 tail at body_len into sp + VS_HDR_BUF + 32 */
    lw   t0, VT_READ(s2)
    lw   a0, OTA_CTX(s0)
    mv   a1, s4                 /* body_len */
    addi a2, sp, (VS_HDR_BUF + 32)
    li   a3, 32
    jalr ra, t0, 0
    beqz a0, .Lvs_flash_err

    /* Stream-hash whole [0..size) and body [0..body_len) */
    li   s6, 0                  /* offset */
.Lvs_esp_loop:
    bgeu s6, s1, .Lvs_esp_fin
    sub  s7, s1, s6
    li   t0, 256
    bleu s7, t0, 1f
    mv   s7, t0                 /* n */
1:
    lw   t0, VT_READ(s2)
    lw   a0, OTA_CTX(s0)
    mv   a1, s6
    addi a2, sp, VS_READ_BUF
    mv   a3, s7
    jalr ra, t0, 0
    beqz a0, .Lvs_flash_err

    addi a0, sp, VS_WHOLE_CTX
    addi a1, sp, VS_READ_BUF
    mv   a2, s7
    call mc_sha256_update

    /* Update body_sha for bytes < body_len */
    bgeu s6, s4, 2f
    sub  t0, s4, s6
    mv   a2, s7
    bleu a2, t0, 3f
    mv   a2, t0
3:
    addi a0, sp, VS_BODY_CTX
    addi a1, sp, VS_READ_BUF
    call mc_sha256_update
2:
    add  s6, s6, s7
    j    .Lvs_esp_loop

.Lvs_esp_fin:
    addi a0, sp, VS_WHOLE_CTX
    addi a1, sp, VS_DIG_WHOLE
    call mc_sha256_final
    addi a0, sp, VS_BODY_CTX
    addi a1, sp, VS_DIG_BODY
    call mc_sha256_final

    /* If hash_appended == 1, verify body_sha == tail (sp + VS_HDR_BUF + 32) */
    li   t0, 1
    bne  s5, t0, .Lvs_esp_no_appended
    addi a0, sp, VS_DIG_BODY
    addi a1, sp, (VS_HDR_BUF + 32)
    jal  ra, .Lvs_eq32
    beqz a0, .Lvs_hash_mm
    j    .Lvs_chk_expected

.Lvs_esp_no_appended:
    lw   t0, OTA_HAS_SHA(s0)
    beqz t0, .Lvs_bad_img       /* neither appended nor expected SHA-256 */
    j    .Lvs_chk_expected

/* --- nRF52 MCRS-NRF trailer verification --- */
.Lvs_nrf:
    /* Check running_capacity if non-zero */
    lw   t0, VT_RUN_CAP(s2)
    beqz t0, 1f
    lw   a0, OTA_CTX(s0)
    jalr ra, t0, 0
    beqz a0, 1f
    bgtu s1, a0, .Lvs_too_large
1:
    li   t0, OTA_NRF_TRAILER_LEN
    bltu s1, t0, .Lvs_bad_img
    sub  s4, s1, t0             /* app_len = size - 64 */

    /* Read 64-byte trailer at app_len into sp + VS_HDR_BUF */
    lw   t0, VT_READ(s2)
    lw   a0, OTA_CTX(s0)
    mv   a1, s4
    addi a2, sp, VS_HDR_BUF
    li   a3, OTA_NRF_TRAILER_LEN
    jalr ra, t0, 0
    beqz a0, .Lvs_flash_err

    /* Check magic "MCRS-NRF" (8 bytes) */
    la   t0, nrf_trailer_magic
    addi t1, sp, VS_HDR_BUF
    li   t2, 8
2:
    lbu  t3, 0(t0)
    lbu  t4, 0(t1)
    bne  t3, t4, .Lvs_bad_img
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, 2b

    /* Check app_len (+8), load_addr (+12), chip_id (+16) */
    lw   t0, (VS_HDR_BUF + 8)(sp)
    bne  t0, s4, .Lvs_bad_img
    lw   t0, (VS_HDR_BUF + 12)(sp)
    lw   t1, VT_LOAD_ADDR(s2)
    bne  t0, t1, .Lvs_bad_img
    lw   t0, (VS_HDR_BUF + 16)(sp)
    lw   t1, VT_CHIP_ID(s2)
    bne  t0, t1, .Lvs_bad_img

    /* Stream-hash whole [0..size) and app [0..app_len) */
    li   s6, 0
.Lvs_nrf_loop:
    bgeu s6, s1, .Lvs_nrf_fin
    sub  s7, s1, s6
    li   t0, 256
    bleu s7, t0, 3f
    mv   s7, t0
3:
    lw   t0, VT_READ(s2)
    lw   a0, OTA_CTX(s0)
    mv   a1, s6
    addi a2, sp, VS_READ_BUF
    mv   a3, s7
    jalr ra, t0, 0
    beqz a0, .Lvs_flash_err

    addi a0, sp, VS_WHOLE_CTX
    addi a1, sp, VS_READ_BUF
    mv   a2, s7
    call mc_sha256_update

    bgeu s6, s4, 4f
    sub  t0, s4, s6
    mv   a2, s7
    bleu a2, t0, 5f
    mv   a2, t0
5:
    addi a0, sp, VS_BODY_CTX
    addi a1, sp, VS_READ_BUF
    call mc_sha256_update
4:
    add  s6, s6, s7
    j    .Lvs_nrf_loop

.Lvs_nrf_fin:
    addi a0, sp, VS_WHOLE_CTX
    addi a1, sp, VS_DIG_WHOLE
    call mc_sha256_final
    addi a0, sp, VS_BODY_CTX
    addi a1, sp, VS_DIG_BODY
    call mc_sha256_final

    /* Verify app_sha == trailer[32..64] */
    addi a0, sp, VS_DIG_BODY
    addi a1, sp, (VS_HDR_BUF + 32)
    jal  ra, .Lvs_eq32
    beqz a0, .Lvs_hash_mm

.Lvs_chk_expected:
    lw   t0, OTA_HAS_SHA(s0)
    beqz t0, .Lvs_ok
    addi a0, sp, VS_DIG_WHOLE
    addi a1, s0, OTA_EXP_SHA
    jal  ra, .Lvs_eq32
    beqz a0, .Lvs_hash_mm

.Lvs_ok:
    li   a0, OTA_ERR_OK
    j    .Lvs_ret

.Lvs_too_large:
    li   a0, OTA_ERR_TOO_LARGE
    j    .Lvs_ret
.Lvs_flash_err:
    li   a0, OTA_ERR_FLASH_ERROR
    j    .Lvs_ret
.Lvs_bad_img:
    li   a0, OTA_ERR_BAD_IMAGE
    j    .Lvs_ret
.Lvs_hash_mm:
    li   a0, OTA_ERR_HASH_MISMATCH

.Lvs_ret:
    lw   ra,  0(sp)
    lw   s0,  4(sp)
    lw   s1,  8(sp)
    lw   s2, 12(sp)
    lw   s3, 16(sp)
    lw   s4, 20(sp)
    lw   s5, 24(sp)
    lw   s6, 28(sp)
    lw   s7, 32(sp)
    lw   s8, 36(sp)
    lw   s9, 40(sp)
    lw   s10, 44(sp)
    lw   s11, 48(sp)
    addi sp, sp, VS_FRAME
    ret

.Lvs_eq32:
    li   t0, 0
    li   t1, 0
    li   t2, 32
1:
    add  t3, a0, t0
    lbu  t3, 0(t3)
    add  t4, a1, t0
    lbu  t4, 0(t4)
    xor  t3, t3, t4
    or   t1, t1, t3
    addi t0, t0, 1
    bltu t0, t2, 1b
    seqz a0, t1
    ret
    .size ota_verify_staged_image, .-ota_verify_staged_image
