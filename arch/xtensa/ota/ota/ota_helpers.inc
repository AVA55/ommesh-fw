.macro OTA_LEA_SP reg, off
    .if (\off) == 0
        mov     \reg, sp
    .elseif (\off) >= -128 && (\off) <= 127
        addi    \reg, sp, (\off)
    .else
        movi    \reg, (\off)
        add     \reg, sp, \reg
    .endif
.endm

/* ============================================================================
 * Internal: (u32 quot, u32 rem) .Lota_udiv32(u32 num, u32 den)
 *   Local shift-subtract divider — ZERO quou/remu, NO duplicate xt_udiv32!
 * ============================================================================ */
    .align 4
    .type .Lota_udiv32, @function
.Lota_udiv32:
    entry   sp, 16
    beqz    a3, .Lod_zero
    movi    a4, 0                   /* quot */
    movi    a5, 0                   /* rem */
    movi    a6, 32
.Lod_loop:
    extui   a8, a5, 31, 1
    extui   a7, a2, 31, 1
    slli    a2, a2, 1
    slli    a5, a5, 1
    or      a5, a5, a7
    slli    a4, a4, 1
    bnez    a8, .Lod_sub
    bltu    a5, a3, .Lod_next
.Lod_sub:
    sub     a5, a5, a3
    addi    a4, a4, 1
.Lod_next:
    addi    a6, a6, -1
    bnez    a6, .Lod_loop
    mov     a2, a4
    mov     a3, a5
    retw.n
.Lod_zero:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size .Lota_udiv32, .-.Lota_udiv32

/* Internal: read unaligned LE u32 at a2 -> a2 */
    .align 4
    .type .Lota_u32_le, @function
.Lota_u32_le:
    entry   sp, 16
    l8ui    a3, a2, 0
    l8ui    a4, a2, 1
    l8ui    a5, a2, 2
    l8ui    a6, a2, 3
    slli    a4, a4, 8
    slli    a5, a5, 16
    slli    a6, a6, 24
    or      a2, a3, a4
    or      a2, a2, a5
    or      a2, a2, a6
    retw.n
    .size .Lota_u32_le, .-.Lota_u32_le

/* Internal: write unaligned LE u32 val=a3 to ptr=a2 */
    .align 4
    .type .Lota_put_u32_le, @function
.Lota_put_u32_le:
    entry   sp, 16
    s8i     a3, a2, 0
    srli    a4, a3, 8
    s8i     a4, a2, 1
    extui   a4, a3, 16, 8
    s8i     a4, a2, 2
    extui   a4, a3, 24, 8
    s8i     a4, a2, 3
    retw.n
    .size .Lota_put_u32_le, .-.Lota_put_u32_le

/* Internal: constant-time compare a2 vs a3 of length a4 -> 1 equal, 0 diff */
    .align 4
    .type .Lota_memeq, @function
.Lota_memeq:
    entry   sp, 16
    movi    a5, 0
.Lomeq_loop:
    beqz    a4, .Lomeq_done
    l8ui    a6, a2, 0
    l8ui    a7, a3, 0
    xor     a6, a6, a7
    or      a5, a5, a6
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lomeq_loop
.Lomeq_done:
    movi    a2, 0
    bnez    a5, .Lomeq_ret
    movi    a2, 1
.Lomeq_ret:
    retw.n
    .size .Lota_memeq, .-.Lota_memeq

/* Internal: u32 .Lota_hash_running(vt=a2, ctx=a3, len=a4, out32=a5) -> 1 ok, 0 flash_err */
    .align 4
    .type .Lota_hash_running, @function
.Lota_hash_running:
    entry   sp, 416
    /* sp+0..107: sha256 ctx (108B), sp+112..367: read buf (256B),
     * sp+368: vt, sp+372: ctx, sp+376: len, sp+380: out32, sp+384: off */
    s32i    a2, sp, 368
    s32i    a3, sp, 372
    s32i    a4, sp, 376
    s32i    a5, sp, 380
    movi    a8, 0
    s32i    a8, sp, 384

    l32i    a8, a2, VT_OFF_READ_RUN
    beqz    a8, .Lhr_err

    mov     a10, sp
    call8   mc_sha256_init

.Lhr_loop:
    l32i    a4, sp, 384             /* off */
    l32i    a5, sp, 376             /* len */
    bgeu    a4, a5, .Lhr_fin

    sub     a6, a5, a4              /* rem */
    movi    a8, 256
    bltu    a6, a8, .Lhr_n_ok
    mov     a6, a8
.Lhr_n_ok:
    l32i    a10, sp, 372            /* ctx */
    mov     a11, a4                 /* off */
    addi    a12, sp, 112            /* buf */
    mov     a13, a6                 /* n */
    l32i    a8, sp, 368             /* vt */
    l32i    a8, a8, VT_OFF_READ_RUN
    callx8  a8
    beqz    a10, .Lhr_err

    mov     a10, sp                 /* sha ctx */
    addi    a11, sp, 112            /* buf */
    mov     a12, a6                 /* n */
    call8   mc_sha256_update

    add     a4, a4, a6
    s32i    a4, sp, 384
    j       .Lhr_loop

.Lhr_fin:
    mov     a10, sp
    l32i    a11, sp, 380            /* out32 */
    call8   mc_sha256_final
    movi    a2, 1
    retw.n

.Lhr_err:
    movi    a2, 0
    retw.n
    .size .Lota_hash_running, .-.Lota_hash_running

/* Internal: u32 .Lota_write_fresh_buf(vt=a2, ctx=a3, data=a4, len=a5) -> 1 ok, 0 err
 * Erases sector_align(len) at offset 0 and writes data (padding final word with 0xFF). */
    .align 4
    .type .Lota_write_fresh_buf, @function
.Lota_write_fresh_buf:
    entry   sp, 64
    /* sp+0..3: 4B pad word, sp+4: vt, sp+8: ctx, sp+12: data, sp+16: len */
    s32i    a2, sp, 4
    s32i    a3, sp, 8
    s32i    a4, sp, 12
    s32i    a5, sp, 16

    beqz    a5, .Lwfb_ok

    /* Erase sector_align(len) at offset 0 */
    addi    a6, a5, -1
    srli    a6, a6, 12
    addi    a6, a6, 1
    slli    a6, a6, 12              /* aligned erase len */

    mov     a10, a3                 /* ctx */
    movi    a11, 0                  /* offset = 0 */
    mov     a12, a6                 /* erase len */
    l32i    a8, a2, VT_OFF_ERASE
    beqz    a8, .Lwfb_err
    callx8  a8
    beqz    a10, .Lwfb_err

    /* Write aligned prefix (len & ~3) */
    l32i    a5, sp, 16
    movi    a8, -4
    and     a6, a5, a8              /* aligned_len */
    beqz    a6, .Lwfb_tail

    l32i    a10, sp, 8              /* ctx */
    movi    a11, 0
    l32i    a12, sp, 12             /* data */
    mov     a13, a6
    l32i    a8, sp, 4               /* vt */
    l32i    a8, a8, VT_OFF_WRITE
    beqz    a8, .Lwfb_err
    callx8  a8
    beqz    a10, .Lwfb_err

.Lwfb_tail:
    l32i    a5, sp, 16
    extui   a7, a5, 0, 2            /* rem = len & 3 */
    beqz    a7, .Lwfb_ok

    movi    a8, -1
    s32i    a8, sp, 0               /* pad word = 0xFFFFFFFF */
    movi    a8, -4
    and     a6, a5, a8              /* aligned_len */
    l32i    a9, sp, 12              /* data */
    add     a9, a9, a6              /* data + aligned_len */
    mov     a10, sp
    mov     a11, a7
.Lwfb_cp:
    l8ui    a12, a9, 0
    s8i     a12, a10, 0
    addi    a9, a9, 1
    addi    a10, a10, 1
    addi    a11, a11, -1
    bnez    a11, .Lwfb_cp

    l32i    a10, sp, 8              /* ctx */
    mov     a11, a6                 /* offset = aligned_len */
    mov     a12, sp                 /* &pad_word */
    movi    a13, 4
    l32i    a8, sp, 4               /* vt */
    l32i    a8, a8, VT_OFF_WRITE
    callx8  a8
    beqz    a10, .Lwfb_err

.Lwfb_ok:
    movi    a2, 1
    retw.n
.Lwfb_err:
    movi    a2, 0
    retw.n
    .size .Lota_write_fresh_buf, .-.Lota_write_fresh_buf

/* Internal: u32 .Lota_verify_image(OtaSession *s=a2, u32 img_size=a3) -> OTA_ERR_*
 * Verifies ESP32 (0xE9 + chip_id + appended SHA-256) OR nRF52 (MCRS-NRF trailer)
 * AND expected_sha256 if s->has_sha is set. */
    .align 4
    .type .Lota_verify_image, @function
.Lota_verify_image:
    entry   sp, 672
    /* Stack layout:
     * sp+0..107  : ctx_whole (108B)
     * sp+112..219: ctx_body  (108B)
     * sp+224..479: chunk_buf (256B)
     * sp+480..543: hdr/trailer (64B)
     * sp+544..575: tail32 / digest (32B)
     * sp+576..607: digest2 (32B)
     * sp+608: s
     * sp+612: img_size
     * sp+616: vt
     * sp+620: ctx
     * sp+624: body_len / app_len
     * sp+628: offset
     * sp+632: n
     */
    s32i    a2, sp, 608
    s32i    a3, sp, 612
    l32i    a4, a2, OS_OFF_VT
    l32i    a5, a2, OS_OFF_CTX
    s32i    a4, sp, 616
    s32i    a5, sp, 620

    l32i    a6, a4, VT_OFF_FORMAT
    bnez    a6, .Lvi_nrf

/* --- ESP32 image verification (0xE9, chip_id at +12..13, hash_appended at +23) --- */
    bltui   a3, 64, .Lvi_bad_img
    addi    a6, a3, -32
    s32i    a6, sp, 624             /* body_len = img_size - 32 */

    mov     a10, sp                 /* ctx_whole */
    call8   mc_sha256_init
    addi    a10, sp, 112            /* ctx_body */
    call8   mc_sha256_init

    movi    a8, 0
    s32i    a8, sp, 628             /* offset = 0 */

.Lvi_esp_loop:
    l32i    a4, sp, 628             /* offset */
    l32i    a5, sp, 612             /* img_size */
    bgeu    a4, a5, .Lvi_esp_check

    sub     a6, a5, a4              /* rem */
    movi    a8, 256
    bltu    a6, a8, .Lvi_esp_nok
    mov     a6, a8
.Lvi_esp_nok:
    s32i    a6, sp, 632             /* n */

    l32i    a10, sp, 620            /* ctx */
    mov     a11, a4                 /* offset */
    addi    a12, sp, 224            /* chunk_buf */
    mov     a13, a6                 /* n */
    l32i    a8, sp, 616             /* vt */
    l32i    a8, a8, VT_OFF_READ
    callx8  a8
    beqz    a10, .Lvi_flash_err

    /* If offset == 0, save 24-byte ESP header at sp+480 */
    bnez    a4, .Lvi_esp_nohdr
    addi    a8, sp, 224
    addi    a9, sp, 480
    movi    a10, 24
.Lvi_esp_cph:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lvi_esp_cph

.Lvi_esp_nohdr:
    /* Update ctx_whole */
    mov     a10, sp
    addi    a11, sp, 224
    mov     a12, a6
    call8   mc_sha256_update

    /* Update ctx_body for bytes < body_len */
    l32i    a7, sp, 624             /* body_len */
    bgeu    a4, a7, .Lvi_esp_tail
    add     a8, a4, a6              /* end */
    bltu    a8, a7, .Lvi_esp_b_all
    sub     a12, a7, a4             /* body_len - offset */
    j       .Lvi_esp_b_upd
.Lvi_esp_b_all:
    mov     a12, a6
.Lvi_esp_b_upd:
    addi    a10, sp, 112
    addi    a11, sp, 224
    call8   mc_sha256_update

.Lvi_esp_tail:
    /* Copy any overlap with [body_len, img_size) into tail32 at sp+544 */
    l32i    a7, sp, 624             /* body_len */
    add     a8, a4, a6              /* end */
    bgeu    a7, a8, .Lvi_esp_next   /* end <= body_len -> no overlap */

    /* from = max(body_len, offset) */
    mov     a9, a4
    bgeu    a9, a7, .Lvi_esp_from_ok
    mov     a9, a7
.Lvi_esp_from_ok:
    sub     a10, a8, a9             /* copy_len = end - from */
    sub     a11, a9, a4             /* src_off = from - offset */
    addi    a12, sp, 224
    add     a12, a12, a11           /* src */
    sub     a11, a9, a7             /* dst_off = from - body_len */
    addi    a13, sp, 544
    add     a13, a13, a11           /* dst */
.Lvi_esp_cpt:
    l8ui    a14, a12, 0
    s8i     a14, a13, 0
    addi    a12, a12, 1
    addi    a13, a13, 1
    addi    a10, a10, -1
    bnez    a10, .Lvi_esp_cpt

.Lvi_esp_next:
    add     a4, a4, a6
    s32i    a4, sp, 628
    j       .Lvi_esp_loop

.Lvi_esp_check:
    /* Check magic == 0xE9 and chip_id at hdr[12..13] == vt->chip_id */
    addi    a8, sp, 480
    l8ui    a9, a8, 0
    movi    a10, OTA_ESP_IMAGE_MAGIC
    bne     a9, a10, .Lvi_bad_img

    l8ui    a9, a8, 12
    l8ui    a10, a8, 13
    slli    a10, a10, 8
    or      a9, a9, a10             /* hdr chip_id */
    l32i    a10, sp, 616            /* vt */
    l32i    a10, a10, VT_OFF_CHIP_ID
    bne     a9, a10, .Lvi_bad_img

    /* Check appended SHA-256 if hdr[23] == 1 */
    l8ui    a4, a8, 23              /* a4 = hash_appended flag */
    bnei    a4, 1, .Lvi_esp_chk_exp

    addi    a10, sp, 112            /* ctx_body */
    addi    a11, sp, 576            /* digest2 */
    call8   mc_sha256_final

    addi    a10, sp, 576
    addi    a11, sp, 544            /* tail32 */
    movi    a12, 32
    call8   .Lota_memeq
    beqz    a10, .Lvi_hash_err

.Lvi_esp_chk_exp:
    l32i    a5, sp, 608             /* s */
    l8ui    a6, a5, OS_OFF_HAS_SHA
    beqz    a6, .Lvi_esp_no_exp

    mov     a10, sp                 /* ctx_whole */
    addi    a11, sp, 576            /* digest2 */
    call8   mc_sha256_final

    addi    a10, sp, 576
    addi    a11, a5, OS_OFF_SHA256
    movi    a12, 32
    call8   .Lota_memeq
    beqz    a10, .Lvi_hash_err
    j       .Lvi_ok

.Lvi_esp_no_exp:
    bnei    a4, 1, .Lvi_bad_img     /* no expected sha AND no appended sha */
    j       .Lvi_ok

/* --- nRF52 MCRS-NRF trailer verification --- */
.Lvi_nrf:
    /* If running_capacity != 0, check img_size <= running_capacity */
    l32i    a8, a4, VT_OFF_RUN_CAP
    beqz    a8, .Lvi_nrf_sz
    mov     a10, a5                 /* ctx */
    callx8  a8
    beqz    a10, .Lvi_nrf_sz
    l32i    a3, sp, 612             /* img_size */
    bltu    a10, a3, .Lvi_too_large

.Lvi_nrf_sz:
    l32i    a3, sp, 612             /* img_size */
    bltui   a3, OTA_NRF_TRAILER_LEN, .Lvi_bad_img
    addi    a4, a3, -OTA_NRF_TRAILER_LEN
    s32i    a4, sp, 624             /* app_len */

    /* Read 64-byte trailer at app_len into sp+480 */
    l32i    a10, sp, 620            /* ctx */
    mov     a11, a4                 /* app_len */
    addi    a12, sp, 480            /* trailer */
    movi    a13, OTA_NRF_TRAILER_LEN
    l32i    a8, sp, 616             /* vt */
    l32i    a8, a8, VT_OFF_READ
    callx8  a8
    beqz    a10, .Lvi_flash_err

    /* Check "MCRS-NRF" magic */
    addi    a10, sp, 480
    movi    a11, .Lota_nrf_magic
    movi    a12, 8
    call8   .Lota_memeq
    beqz    a10, .Lvi_bad_img

    /* Check trailer.app_len (+8), load_addr (+12), chip (+16) */
    addi    a10, sp, 488
    call8   .Lota_u32_le
    l32i    a8, sp, 624
    bne     a10, a8, .Lvi_bad_img

    addi    a10, sp, 492
    call8   .Lota_u32_le
    l32i    a8, sp, 616
    l32i    a8, a8, VT_OFF_LOAD_ADDR
    bne     a10, a8, .Lvi_bad_img

    addi    a10, sp, 496
    call8   .Lota_u32_le
    l32i    a8, sp, 616
    l32i    a8, a8, VT_OFF_CHIP_ID
    bne     a10, a8, .Lvi_bad_img

    /* Stream SHA-256 for whole (0..img_size) and app (0..app_len) */
    mov     a10, sp
    call8   mc_sha256_init
    addi    a10, sp, 112
    call8   mc_sha256_init

    movi    a8, 0
    s32i    a8, sp, 628             /* offset = 0 */

.Lvi_nrf_loop:
    l32i    a4, sp, 628             /* offset */
    l32i    a5, sp, 612             /* img_size */
    bgeu    a4, a5, .Lvi_nrf_fin

    sub     a6, a5, a4
    movi    a8, 256
    bltu    a6, a8, .Lvi_nrf_nok
    mov     a6, a8
.Lvi_nrf_nok:
    l32i    a10, sp, 620            /* ctx */
    mov     a11, a4
    addi    a12, sp, 224
    mov     a13, a6
    l32i    a8, sp, 616
    l32i    a8, a8, VT_OFF_READ
    callx8  a8
    beqz    a10, .Lvi_flash_err

    mov     a10, sp
    addi    a11, sp, 224
    mov     a12, a6
    call8   mc_sha256_update

    l32i    a7, sp, 624             /* app_len */
    bgeu    a4, a7, .Lvi_nrf_next
    add     a8, a4, a6
    bltu    a8, a7, .Lvi_nrf_a_all
    sub     a12, a7, a4
    j       .Lvi_nrf_a_upd
.Lvi_nrf_a_all:
    mov     a12, a6
.Lvi_nrf_a_upd:
    addi    a10, sp, 112
    addi    a11, sp, 224
    call8   mc_sha256_update

.Lvi_nrf_next:
    add     a4, a4, a6
    s32i    a4, sp, 628
    j       .Lvi_nrf_loop

.Lvi_nrf_fin:
    /* Check app SHA-256 == trailer[32..63] */
    addi    a10, sp, 112
    addi    a11, sp, 576
    call8   mc_sha256_final

    addi    a10, sp, 576
    addi    a11, sp, 512            /* sp+480+32 = trailer[32..63] */
    movi    a12, 32
    call8   .Lota_memeq
    beqz    a10, .Lvi_hash_err

    /* Check whole SHA-256 == expected_sha256 if present */
    l32i    a5, sp, 608
    l8ui    a6, a5, OS_OFF_HAS_SHA
    beqz    a6, .Lvi_ok

    mov     a10, sp
    addi    a11, sp, 576
    call8   mc_sha256_final

    addi    a10, sp, 576
    addi    a11, a5, OS_OFF_SHA256
    movi    a12, 32
    call8   .Lota_memeq
    beqz    a10, .Lvi_hash_err

.Lvi_ok:
    movi    a2, OTA_ERR_OK
    retw.n
.Lvi_too_large:
    movi    a2, OTA_ERR_TOO_LARGE
    retw.n
.Lvi_flash_err:
    movi    a2, OTA_ERR_FLASH_ERROR
    retw.n
.Lvi_hash_err:
    movi    a2, OTA_ERR_HASH_MISMATCH
    retw.n
.Lvi_bad_img:
    movi    a2, OTA_ERR_BAD_IMAGE
    retw.n
    .size .Lota_verify_image, .-.Lota_verify_image


/* ============================================================================
 * Internal: u32 .Lota_bsdiff_stream_run(OtaSession *s=a2, const u8 *patch=a3,
 *                                       u32 patch_len=a4) -> OTA_ERR_*
 *   Validates bsdiff40 / raw bsdiff in RAM, erases staging flash [0..raw_size),
 *   and streams reconstruction directly via VT_OFF_READ_RUN + VT_OFF_WRITE!
 * ============================================================================ */
    .section .rodata
    .align 4
.Lota_bs40_magic:
    .ascii "BSDIFF40"
    .text

    .align 4
    .type .Lota_wbuf_append, @function
.Lota_wbuf_append:
    /* a2 = frame_sp, a3 = src, a4 = len -> a2 = 1 (ok) / 0 (err) */
    entry   sp, 32
    l32i    a5, a2, 16              /* wbuf_fill */
    l32i    a6, a2, 56              /* flash_off */
.Lxwba_lp:
    beqz    a4, .Lxwba_ok
    movi    a7, 256
    sub     a7, a7, a5              /* space */
    bgeu    a4, a7, 1f; mov a7, a4
1:  movi    a8, 176
    add     a8, a2, a8
    add     a8, a8, a5              /* dst */
    mov     a9, a7
2:  l8ui    a10, a3, 0; s8i a10, a8, 0
    addi    a3, a3, 1; addi a8, a8, 1; addi a9, a9, -1; bnez a9, 2b
    sub     a4, a4, a7
    add     a5, a5, a7
    movi    a7, 256
    bltu    a5, a7, .Lxwba_lp

    l32i    a10, a2, 4              /* ctx */
    mov     a11, a6                 /* flash_off */
    movi    a12, 176
    add     a12, a2, a12            /* wbuf */
    movi    a13, 256
    l32i    a8, a2, 0               /* vt */
    l32i    a8, a8, VT_OFF_WRITE
    beqz    a8, .Lxwba_err
    callx8  a8
    beqz    a10, .Lxwba_err
    addi    a6, a6, 256
    movi    a5, 0
    j       .Lxwba_lp
.Lxwba_ok:
    s32i    a5, a2, 16
    s32i    a6, a2, 56
    movi    a2, 1
    retw.n
.Lxwba_err:
    movi    a2, 0
    retw.n
    .size .Lota_wbuf_append, .-.Lota_wbuf_append

    .align 4
    .type .Lota_bsdiff_stream_run, @function
.Lota_bsdiff_stream_run:
    /* sp+0..111 locals, sp+112..175 rbuf[64], sp+176..431 wbuf[256] */
    entry   sp, 480
    l32i    a8, a2, OS_OFF_VT
    beqz    a8, .Lbss_fl_err
    l32i    a9, a8, VT_OFF_READ_RUN
    beqz    a9, .Lbss_fl_err
    l32i    a9, a8, VT_OFF_ERASE
    beqz    a9, .Lbss_fl_err
    l32i    a9, a8, VT_OFF_WRITE
    beqz    a9, .Lbss_fl_err
    s32i    a8, sp, 0               /* vt */
    l32i    a9, a2, OS_OFF_CTX
    s32i    a9, sp, 4               /* ctx */
    l32i    a9, a2, OS_OFF_BASE_LEN
    s32i    a9, sp, 8               /* old_len */
    l32i    a9, a2, OS_OFF_RAW_SIZE
    s32i    a9, sp, 12              /* raw_size */

    bltui   a4, 32, .Lbss_mode_raw
    movi    a8, .Lota_bs40_magic
    movi    a9, 0
.Lbss_chk_mag:
    add     a10, a3, a9
    add     a11, a8, a9
    l8ui    a10, a10, 0
    l8ui    a11, a11, 0
    bne     a10, a11, .Lbss_mode_raw
    addi    a9, a9, 1
    bltui   a9, 8, .Lbss_chk_mag

    /* BSDIFF40 32-byte header */
    addi    a10, a3, 12; call8 .Lota_u32_le; bnez a10, .Lbss_bad_img
    addi    a10, a3, 8;  call8 .Lota_u32_le; mov  a2, a10       /* ctrl_len */
    addi    a10, a3, 20; call8 .Lota_u32_le; bnez a10, .Lbss_bad_img
    addi    a10, a3, 16; call8 .Lota_u32_le; mov  a5, a10       /* diff_len */
    addi    a10, a3, 28; call8 .Lota_u32_le; bnez a10, .Lbss_bad_img
    addi    a10, a3, 24; call8 .Lota_u32_le; mov  a7, a10       /* target_new_size */

    l32i    a8, sp, 12              /* raw_size */
    bne     a7, a8, .Lbss_bad_img
    addi    a8, a4, -32
    bltu    a8, a2, .Lbss_bad_img
    sub     a8, a8, a2
    bltu    a8, a5, .Lbss_bad_img

    addi    a9, a3, 32
    s32i    a9, sp, 72              /* ctrl_start */
    add     a9, a9, a2
    s32i    a9, sp, 32              /* ctrl_end */
    s32i    a9, sp, 76              /* diff_start */
    add     a9, a9, a5
    s32i    a9, sp, 40              /* diff_end */
    s32i    a9, sp, 80              /* extra_start */
    add     a9, a3, a4
    s32i    a9, sp, 48              /* extra_end */
    movi    a8, 1
    s32i    a8, sp, 52              /* is_bsdiff40 = 1 */
    j       .Lbss_pass0

.Lbss_mode_raw:
    s32i    a3, sp, 72              /* ctrl_start = patch */
    add     a8, a3, a4
    s32i    a8, sp, 32              /* ctrl_end */
    s32i    a8, sp, 76
    s32i    a8, sp, 40
    s32i    a8, sp, 80
    s32i    a8, sp, 48
    movi    a8, 0
    s32i    a8, sp, 52              /* is_bsdiff40 = 0 */

.Lbss_pass0:
    /* Dry-run validation pass before erasing staging flash */
    l32i    a4, sp, 72              /* ctrl_cur */
    l32i    a5, sp, 76              /* diff_cur */
    l32i    a6, sp, 80              /* extra_cur */
    movi    a7, 0                   /* old_pos */
    movi    a2, 0                   /* new_pos */
.Lbss_p0_lp:
    l32i    a8, sp, 52
    beqz    a8, 1f
    l32i    a9, sp, 12
    beq     a2, a9, .Lbss_p0_done
    j       2f
1:  l32i    a9, sp, 32
    beq     a4, a9, .Lbss_p0_done
2:  l32i    a9, sp, 32
    sub     a9, a9, a4
    movi    a8, 24
    bltu    a9, a8, .Lbss_bad_img

    addi    a10, a4, 4;  call8 .Lota_u32_le; bnez a10, .Lbss_bad_img
    mov     a10, a4;     call8 .Lota_u32_le; s32i a10, sp, 84   /* mix */
    addi    a10, a4, 12; call8 .Lota_u32_le; bnez a10, .Lbss_bad_img
    addi    a10, a4, 8;  call8 .Lota_u32_le; s32i a10, sp, 88   /* copy */
    addi    a10, a4, 20; call8 .Lota_u32_le; s32i a10, sp, 92   /* seek_hi */
    addi    a10, a4, 16; call8 .Lota_u32_le; s32i a10, sp, 96   /* seek_lo */
    addi    a4, a4, 24

    l32i    a8, sp, 84              /* mix */
    l32i    a9, sp, 88              /* copy */
    l32i    a10, sp, 12             /* raw_size */
    sub     a10, a10, a2
    bltu    a10, a8, .Lbss_bad_img
    sub     a10, a10, a8
    bltu    a10, a9, .Lbss_bad_img

    l32i    a10, sp, 8              /* old_len */
    sub     a10, a10, a7
    bltu    a10, a8, .Lbss_bad_img

    l32i    a10, sp, 52
    beqz    a10, 3f
    l32i    a10, sp, 40; sub a10, a10, a5; bltu a10, a8, .Lbss_bad_img; add a5, a5, a8
    l32i    a10, sp, 48; sub a10, a10, a6; bltu a10, a9, .Lbss_bad_img; add a6, a6, a9
    j       4f
3:  l32i    a10, sp, 32; sub a10, a10, a4; bltu a10, a8, .Lbss_bad_img
    sub     a10, a10, a8; bltu a10, a9, .Lbss_bad_img
    add     a4, a4, a8; add a4, a4, a9
4:  add     a7, a7, a8
    add     a2, a2, a8
    add     a2, a2, a9

    l32i    a10, sp, 52
    beqz    a10, 5f
    l32i    a11, sp, 12; beq a2, a11, .Lbss_p0_done; j 6f
5:  l32i    a11, sp, 32; beq a4, a11, .Lbss_p0_done
6:  l32i    a10, sp, 92             /* seek_hi */
    l32i    a11, sp, 96             /* seek_lo */
    extui   a12, a10, 31, 1
    slli    a10, a10, 1
    bnez    a10, .Lbss_bad_img
    bnez    a12, 7f
    l32i    a13, sp, 8; sub a13, a13, a7; bltu a13, a11, .Lbss_bad_img
    add     a7, a7, a11; j .Lbss_p0_lp
7:  bltu    a7, a11, .Lbss_bad_img
    sub     a7, a7, a11; j .Lbss_p0_lp

.Lbss_p0_done:
    l32i    a8, sp, 12
    bne     a2, a8, .Lbss_bad_img

    /* Erase staging flash [0, align4096(raw_size)) */
    addi    a9, a8, -1
    srli    a9, a9, 12
    addi    a9, a9, 1
    slli    a12, a9, 12
    l32i    a10, sp, 4              /* ctx */
    movi    a11, 0
    l32i    a8, sp, 0
    l32i    a8, a8, VT_OFF_ERASE
    callx8  a8
    beqz    a10, .Lbss_fl_err

    /* Pass 1: stream reconstruction into wbuf[256] -> VT_OFF_WRITE */
    l32i    a8, sp, 72; s32i a8, sp, 28 /* ctrl_ptr */
    l32i    a8, sp, 76; s32i a8, sp, 36 /* diff_ptr */
    l32i    a8, sp, 80; s32i a8, sp, 44 /* extra_ptr */
    movi    a8, 0
    s32i    a8, sp, 16              /* wbuf_fill = 0 */
    s32i    a8, sp, 20              /* old_pos = 0 */
    s32i    a8, sp, 24              /* new_pos = 0 */
    s32i    a8, sp, 56              /* flash_off = 0 */

.Lbss_loop:
    l32i    a4, sp, 28              /* ctrl_ptr */
    l32i    a5, sp, 32              /* ctrl_end */
    l32i    a8, sp, 52
    beqz    a8, 1f
    l32i    a9, sp, 24
    l32i    a10, sp, 12
    beq     a9, a10, .Lbss_flush
    j       2f
1:  beq     a4, a5, .Lbss_flush
2:  mov     a10, a4;     call8 .Lota_u32_le; mov a2, a10        /* a2 = mix */
    addi    a10, a4, 8;  call8 .Lota_u32_le; mov a3, a10        /* a3 = copy */
    addi    a10, a4, 20; call8 .Lota_u32_le; mov a6, a10        /* a6 = seek_hi */
    addi    a10, a4, 16; call8 .Lota_u32_le; mov a7, a10        /* a7 = seek_lo */
    addi    a4, a4, 24

    l32i    a8, sp, 52
    beqz    a8, 3f
    s32i    a4, sp, 28
    l32i    a10, sp, 36; s32i a10, sp, 60; add a10, a10, a2; s32i a10, sp, 36
    l32i    a11, sp, 44; s32i a11, sp, 64; add a11, a11, a3; s32i a11, sp, 44
    j       4f
3:  s32i    a4, sp, 60              /* diff_src */
    add     a11, a4, a2; s32i a11, sp, 64 /* extra_src */
    add     a12, a11, a3; s32i a12, sp, 28
4:  s32i    a3, sp, 88              /* copy */
    s32i    a6, sp, 92              /* seek_hi */
    s32i    a7, sp, 96              /* seek_lo */

.Lbss_mix_outer:
    beqz    a2, .Lbss_do_copy
    movi    a5, 64
    bgeu    a2, a5, 5f; mov a5, a2
5:  l32i    a10, sp, 4              /* ctx */
    l32i    a11, sp, 20             /* old_pos */
    addi    a12, sp, 112            /* rbuf[64] */
    mov     a13, a5
    l32i    a8, sp, 0
    l32i    a8, a8, VT_OFF_READ_RUN
    callx8  a8
    beqz    a10, .Lbss_fl_err

    addi    a8, sp, 112
    l32i    a9, sp, 60              /* diff_src */
    mov     a10, a5
6:  l8ui    a11, a8, 0; l8ui a12, a9, 0; add a11, a11, a12; s8i a11, a8, 0
    addi    a8, a8, 1; addi a9, a9, 1; addi a10, a10, -1; bnez a10, 6b
    s32i    a9, sp, 60

    mov     a10, sp
    addi    a11, sp, 112
    mov     a12, a5
    call8   .Lota_wbuf_append
    beqz    a10, .Lbss_fl_err

    l32i    a8, sp, 20; add a8, a8, a5; s32i a8, sp, 20
    l32i    a8, sp, 24; add a8, a8, a5; s32i a8, sp, 24
    sub     a2, a2, a5
    j       .Lbss_mix_outer

.Lbss_do_copy:
    l32i    a3, sp, 88
    beqz    a3, .Lbss_do_seek
    mov     a10, sp
    l32i    a11, sp, 64
    mov     a12, a3
    call8   .Lota_wbuf_append
    beqz    a10, .Lbss_fl_err
    l32i    a8, sp, 24; add a8, a8, a3; s32i a8, sp, 24

.Lbss_do_seek:
    l32i    a8, sp, 52
    beqz    a8, 7f
    l32i    a9, sp, 24; l32i a10, sp, 12; beq a9, a10, .Lbss_flush; j 8f
7:  l32i    a9, sp, 28; l32i a10, sp, 32; beq a9, a10, .Lbss_flush
8:  l32i    a6, sp, 92
    l32i    a7, sp, 96
    l32i    a13, sp, 20
    extui   a14, a6, 31, 1
    bnez    a14, 9f
    add     a13, a13, a7; s32i a13, sp, 20; j .Lbss_loop
9:  sub     a13, a13, a7; s32i a13, sp, 20; j .Lbss_loop

.Lbss_flush:
    l32i    a5, sp, 16              /* wbuf_fill */
    beqz    a5, .Lbss_ok
    addi    a6, a5, 3
    movi    a8, -4
    and     a6, a6, a8              /* align4(fill) */
    movi    a7, 0xFF
    movi    a8, 176
    add     a8, sp, a8
10: bgeu    a5, a6, 11f
    add     a9, a8, a5; s8i a7, a9, 0; addi a5, a5, 1; j 10b
11: l32i    a10, sp, 4              /* ctx */
    l32i    a11, sp, 56             /* flash_off */
    mov     a12, a8
    mov     a13, a6
    l32i    a9, sp, 0
    l32i    a9, a9, VT_OFF_WRITE
    callx8  a9
    beqz    a10, .Lbss_fl_err

.Lbss_ok:
    movi    a2, OTA_ERR_OK
    retw.n
.Lbss_bad_img:
    movi    a2, OTA_ERR_BAD_IMAGE
    retw.n
.Lbss_fl_err:
    movi    a2, OTA_ERR_FLASH_ERROR
    retw.n
    .size .Lota_bsdiff_stream_run, .-.Lota_bsdiff_stream_run


/* ============================================================================
 * void mc_ota_init(OtaSession *s, const OtaTargetVtable *vt, void *ctx)
 *   a2 = s, a3 = vt, a4 = ctx
 * ============================================================================ */
    .align 4
    .global mc_ota_init
    .type mc_ota_init, @function
mc_ota_init:
    entry   sp, 16

    mov     a5, a2
    movi    a6, 0
    movi    a7, OS_STRUCT_SIZE
.Loi_zero:
    s32i    a6, a5, 0
    addi    a5, a5, 4
    addi    a7, a7, -4
    bnez    a7, .Loi_zero

    s32i    a3, a2, OS_OFF_VT
    s32i    a4, a2, OS_OFF_CTX
    movi    a6, MCRS_META_BOARD
    s8i     a6, a2, OS_OFF_POL_BOARD
    movi    a6, MCRS_META_ROLE
    s8i     a6, a2, OS_OFF_POL_ROLE

    movi    a6, 0
    movi    a7, g_ui_ota_state;    s32i a6, a7, 0
    movi    a7, g_ui_ota_decision; s32i a6, a7, 0
    movi    a7, g_ui_ota_done;     s32i a6, a7, 0
    movi    a7, g_ui_ota_total;    s32i a6, a7, 0
    movi    a7, g_ui_ota_err;      s32i a6, a7, 0
    movi    a7, g_ui_ota_ver;      s8i  a6, a7, 0
    movi    a7, g_ota_active_sess; s32i a2, a7, 0

    retw.n
    .size mc_ota_init, .-mc_ota_init

/* u32 mc_ota_dispatch_active(u8 req_type, const u8 *in, u32 in_len, u8 *out, u32 out_cap) */
    .align 4
    .literal_position
    .global mc_ota_dispatch_active
    .type mc_ota_dispatch_active, @function
mc_ota_dispatch_active:
    entry   sp, 32
    movi    a8, g_ota_active_sess
    l32i    a10, a8, 0
    beqz    a10, 1f
    mov     a11, a2
    mov     a12, a3
    mov     a13, a4
    mov     a14, a5
    mov     a15, a6
    call8   mc_ota_handle_req
    mov     a2, a10
    retw.n
1:  movi    a2, 0
    retw.n
    .size mc_ota_dispatch_active, .-mc_ota_dispatch_active
