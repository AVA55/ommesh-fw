/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — OTA Session Engine, Trial-Boot Rollback
 * FSM (#29), Adaptive Backoff (#40), and .mcrs ELF Metadata Record
 * Port of C:\projects\meshcore_rust\crates\meshcore\src\{ota.rs, fwstate.rs,
 * fwshare.rs, mcrs.rs} + firmware/fw-core/src/esp_ota_trial.rs
 *
 * Windowed ABI (entry/call8/retw.n), dc232b + ESP32-S3 compatible.
 * ZERO muluh / mulsh / quou / remu instructions!
 * Uses local .Lota_udiv32 (no duplicate xt_udiv32 symbol!).
 *
 * Struct OtaTargetVtable (44 bytes, 4-byte aligned):
 *   +0   u32 (*capacity)(void *ctx)
 *   +4   u32 (*erase)(void *ctx, u32 offset, u32 len)               -> 1/0
 *   +8   u32 (*write)(void *ctx, u32 offset, const u8 *buf, u32 len)-> 1/0
 *   +12  u32 (*read)(void *ctx, u32 offset, u8 *buf, u32 len)       -> 1/0
 *   +16  u32 (*activate_with)(void *ctx, u32 size, u32 allow_no_rb) -> OTA_ERR_*
 *   +20  u32 (*running_capacity)(void *ctx)                         (or NULL)
 *   +24  u32 (*read_running)(void *ctx, u32 off, u8 *buf, u32 len)  (or NULL)
 *   +28  u32 format_type      (0 = ESP32, 1 = nRF52)
 *   +32  u32 chip_id          (0x0009 ESP32-S3, 0x000D ESP32-C6, 0x52840 nRF52840)
 *   +36  u32 load_addr        (0x26000 nRF52840, 0 ESP32)
 *   +40  const char *fw_ver   (NUL-terminated or NULL)
 *
 * Struct OtaSession (1824 bytes, 4-byte aligned):
 *   +0    const OtaTargetVtable *vt
 *   +4    void *ctx
 *   +8    ReleasePolicy policy (24B: +8 roots, +12 root_cnt, +16 owners,
 *                               +20 owner_cnt, +24 board, +25 role, +28 min_counter)
 *   +32   u8  active
 *   +33   u8  committed
 *   +34   u8  flags          (bit0=ZLIB, bit1=DELTA, bit2=CRC32)
 *   +35   u8  has_release
 *   +36   u8  has_sha
 *   +40   u32 session_gen    (monotonic session ownership ID, #47)
 *   +44   u32 requests
 *   +48   u32 size           (transferred byte count)
 *   +52   u32 raw_size       (final image byte count)
 *   +56   u32 chunk_size
 *   +60   u32 total_chunks
 *   +64   u32 received_count
 *   +68   u32 base           (write offset in target slot)
 *   +72   u32 base_len       (delta running base length)
 *   +76   u8[32] expected_sha256
 *   +108  u32 env_len
 *   +112  u8 *work_buf       (optional caller scratch buffer, NULL -> 32K .bss)
 *   +116  u32 work_cap
 *   +120  ReleaseManifest release (96B)
 *   +216  u8[64]   erased_bitmap   (up to 512 4KB sectors = 2 MiB)
 *   +280  u8[512]  received_bitmap (up to 4096 chunks)
 *   +792  u8[1024] envelope        (OTA_MAX_ENVELOPE)
 *
 * Struct FwState (16 bytes, 4-byte aligned):
 *   +0   u8  trial_slot      (0xFF = NO_TRIAL, 0/1 = ota_0/ota_1)
 *   +1   u8  prev_slot
 *   +2   u8  boots           (0..3, 0xFF = ROLLBACK_PENDING, 0xFE = ROLLBACK_SELECTED)
 *   +3   u8  booted_slot
 *   +4   u32 skip_counter
 *   +8   u32 flags           (bit0=confirmed, bit1=rolled_back, bit2=rollback_rejected)
 *   +12  u32 _reserved
 *
 * Exported functions:
 *   void mc_ota_init(OtaSession *s, const OtaTargetVtable *vt, void *ctx)
 *   u32  mc_ota_handle_req(OtaSession *s, u8 req_type, const u8 *in, u32 in_len,
 *                          u8 *out, u32 out_cap)
 *   u32  mc_fwstate_boot_trial(FwState *st)
 *   void mc_fwstate_confirm(FwState *st)
 *   u32  mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms)
 * ============================================================================ */

#if defined(TARGET_BOARD_HELTEC_V4)
.equ MCRS_META_BOARD,           1
#elif defined(TARGET_BOARD_HELTEC_V3)
.equ MCRS_META_BOARD,           2
#elif defined(TARGET_BOARD_HELTEC_PAPER)
.equ MCRS_META_BOARD,           6
#elif defined(TARGET_BOARD_T3S3)
.equ MCRS_META_BOARD,           8
#else
.equ MCRS_META_BOARD,           1
#endif

#if defined(ROLE_COMPANION)
.equ MCRS_META_ROLE,            2
#else
.equ MCRS_META_ROLE,            1
#endif

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

/* Vtable offsets */
.equ VT_OFF_CAPACITY,           0
.equ VT_OFF_ERASE,              4
.equ VT_OFF_WRITE,              8
.equ VT_OFF_READ,               12
.equ VT_OFF_ACTIVATE,           16
.equ VT_OFF_RUN_CAP,            20
.equ VT_OFF_READ_RUN,           24
.equ VT_OFF_FORMAT,             28
.equ VT_OFF_CHIP_ID,            32
.equ VT_OFF_LOAD_ADDR,          36
.equ VT_OFF_FW_VER,             40

/* OtaSession offsets */
.equ OS_OFF_VT,                 0
.equ OS_OFF_CTX,                4
.equ OS_OFF_POLICY,             8
.equ OS_OFF_POL_ROOTS,          8
.equ OS_OFF_POL_ROOT_CNT,       12
.equ OS_OFF_POL_OWNERS,         16
.equ OS_OFF_POL_OWNER_CNT,      20
.equ OS_OFF_POL_BOARD,          24
.equ OS_OFF_POL_ROLE,           25
.equ OS_OFF_POL_MIN_CTR,        28
.equ OS_OFF_ACTIVE,             32
.equ OS_OFF_COMMITTED,          33
.equ OS_OFF_FLAGS,              34
.equ OS_OFF_HAS_REL,            35
.equ OS_OFF_HAS_SHA,            36
.equ OS_OFF_SESSION_GEN,        40
.equ OS_OFF_REQUESTS,           44
.equ OS_OFF_SIZE,               48
.equ OS_OFF_RAW_SIZE,           52
.equ OS_OFF_CHUNK_SIZE,         56
.equ OS_OFF_TOTAL_CHUNKS,       60
.equ OS_OFF_RECV_COUNT,         64
.equ OS_OFF_BASE,               68
.equ OS_OFF_BASE_LEN,           72
.equ OS_OFF_SHA256,             76
.equ OS_OFF_ENV_LEN,            108
.equ OS_OFF_WORK_BUF,           112
.equ OS_OFF_WORK_CAP,           116
.equ OS_OFF_RELEASE,            120
.equ OS_OFF_ERASED_BMP,         216
.equ OS_OFF_RECV_BMP,           280
.equ OS_OFF_ENVELOPE,           792
.equ OS_STRUCT_SIZE,            1824

/* ReleaseManifest offsets (matching release.S) */
.equ REL_OFF_IMG_LEN,           8
.equ REL_OFF_IMG_SHA256,        16
.equ REL_OFF_VERSION,           48
.equ REL_OFF_MLEN,              80

/* FwState offsets */
.equ FW_OFF_TRIAL_SLOT,         0
.equ FW_OFF_PREV_SLOT,          1
.equ FW_OFF_BOOTS,              2
.equ FW_OFF_BOOTED_SLOT,        3
.equ FW_OFF_SKIP_CTR,           4
.equ FW_OFF_FLAGS,              8

.equ FW_NO_TRIAL,               0xFF
.equ FW_ROLLBACK_PENDING,       0xFF
.equ FW_ROLLBACK_SELECTED,      0xFE
.equ FW_MAX_TRIAL_BOOTS,        3

.equ OTA_ERR_NOT_OWNER,         15
.equ OTA_ERR_NO_ROOT,           16
.equ OTA_ERR_INSTALLED,         17
.set OTA_ERR_NO_ROLLBACK_SPACE, 18
.equ OTA_MAX_CHUNKS_BMP,        4096
.equ OTA_MAX_SECTORS_BMP,       512
.equ OTA_DEFAULT_SCRATCH_SZ,    32768

    .section .rodata
    .align 4

.Lota_default_ver:
    .asciz "v1.18.0-asm"

.Lota_nrf_magic:
    .ascii "MCRS-NRF"

    .section .bss
    .align 4
.Lg_ota_scratch:
    .space OTA_DEFAULT_SCRATCH_SZ

    /* Shared UI OTA prompt & live progress contract */
    .global g_ui_ota_state
    .global g_ui_ota_decision
    .global g_ui_ota_done
    .global g_ui_ota_total
    .global g_ui_ota_err
    .global g_ui_ota_prompt_en
    .global g_ui_ota_ver
    .global g_ui_ota_src
g_ui_ota_state:      .word 0
g_ui_ota_decision:   .word 0
g_ui_ota_done:       .word 0
g_ui_ota_total:      .word 0
g_ui_ota_err:        .word 0
g_ui_ota_prompt_en:  .word 0
g_ui_ota_ver:        .space 32
g_ui_ota_src:        .space 24
    .align 4

    .text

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

    retw.n
    .size mc_ota_init, .-mc_ota_init


/* ============================================================================
 * u32 mc_ota_handle_req(OtaSession *s, u8 req_type, const u8 *in, u32 in_len,
 *                       u8 *out, u32 out_cap)
 *   a2 = s, a3 = req_type (0xF0..0xF6), a4 = in, a5 = in_len,
 *   a6 = out, a7 = out_cap
 *   Returns number of reply bytes written to out (0 for REQ_TYPE_OTA_DATA).
 * ============================================================================ */
    .align 4
    .global mc_ota_handle_req
    .type mc_ota_handle_req, @function
mc_ota_handle_req:
    entry   sp, 128
    /* Locals:
     * sp+0..31  : sha32 / scratch / 4B pad word
     * sp+32     : s
     * sp+36     : req_type
     * sp+40     : in
     * sp+44     : in_len
     * sp+48     : out
     * sp+52     : out_cap
     * sp+56..95 : command-specific temporaries
     */
    s32i    a2, sp, 32
    s32i    a3, sp, 36
    s32i    a4, sp, 40
    s32i    a5, sp, 44
    s32i    a6, sp, 48
    s32i    a7, sp, 52

    /* Increment request counter */
    l32i    a8, a2, OS_OFF_REQUESTS
    addi    a8, a8, 1
    s32i    a8, a2, OS_OFF_REQUESTS

    /* Dispatch req_type */
    movi    a8, REQ_TYPE_OTA_BEGIN
    beq     a3, a8, .Lreq_begin
    movi    a8, REQ_TYPE_OTA_DATA
    beq     a3, a8, .Lreq_data
    movi    a8, REQ_TYPE_OTA_STATUS
    beq     a3, a8, .Lreq_status
    movi    a8, REQ_TYPE_OTA_COMMIT
    beq     a3, a8, .Lreq_commit
    movi    a8, REQ_TYPE_OTA_ABORT
    beq     a3, a8, .Lreq_abort
    movi    a8, REQ_TYPE_OTA_INFO
    beq     a3, a8, .Lreq_info
    movi    a8, REQ_TYPE_OTA_MANIFEST
    beq     a3, a8, .Lreq_manifest

    movi    a2, 0
    retw.n

/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_MANIFEST (0xF6):
 *   in: [offset u16][total u16][len u8][piece...]
 *   out: [status u8][received u16 LE] (3 bytes)
 * ---------------------------------------------------------------------------- */
.Lreq_manifest:
    l8ui    a8, a2, OS_OFF_COMMITTED
    beqz    a8, .Lman_not_comm
    movi    a4, OTA_ERR_INSTALLED
    movi    a5, 0
    j       .Lman_reply

.Lman_not_comm:
    bltui   a5, 5, .Lman_bad_params

    l8ui    a8, a4, 0
    l8ui    a9, a4, 1
    slli    a9, a9, 8
    or      a6, a8, a9              /* a6 = offset */

    l8ui    a8, a4, 2
    l8ui    a9, a4, 3
    slli    a9, a9, 8
    or      a7, a8, a9              /* a7 = total */

    l8ui    a3, a4, 4               /* a3 = piece_len */

    /* If offset == 0, reset envelope buffer & accepted release */
    bnez    a6, .Lman_append
    movi    a8, 0
    s32i    a8, a2, OS_OFF_ENV_LEN
    s8i     a8, a2, OS_OFF_HAS_REL

.Lman_append:
    /* Accept piece if offset == env_len && offset+len <= total && total <= 1024 && 5+len <= in_len */
    l32i    a8, a2, OS_OFF_ENV_LEN
    bne     a6, a8, .Lman_check
    add     a9, a6, a3
    bltu    a7, a9, .Lman_check
    movi    a10, OTA_MAX_ENVELOPE
    bltu    a10, a7, .Lman_check
    addi    a10, a3, 5
    bltu    a5, a10, .Lman_check

    /* Copy piece_len bytes into s->envelope + offset */
    beqz    a3, .Lman_check
    movi    a10, OS_OFF_ENVELOPE
    add     a10, a2, a10
    add     a10, a10, a6            /* dst */
    addi    a11, a4, 5              /* src */
    mov     a12, a3
.Lman_cp:
    l8ui    a13, a11, 0
    s8i     a13, a10, 0
    addi    a11, a11, 1
    addi    a10, a10, 1
    addi    a12, a12, -1
    bnez    a12, .Lman_cp
    s32i    a9, a2, OS_OFF_ENV_LEN

.Lman_check:
    beqz    a7, .Lman_bad_params
    movi    a8, OTA_MAX_ENVELOPE
    bltu    a8, a7, .Lman_bad_params

    l32i    a5, a2, OS_OFF_ENV_LEN
    bltu    a5, a7, .Lman_need_more

    /* Whole envelope received! If roots pinned, verify full envelope; else parse only */
    l32i    a8, a2, OS_OFF_POL_ROOT_CNT
    bnez    a8, .Lman_verify_signed

    /* Unsigned policy: validate manifest + exact envelope length */
    movi    a10, OS_OFF_ENVELOPE
    add     a10, a2, a10
    mov     a11, a5
    addi    a12, a2, OS_OFF_RELEASE
    call8   mc_release_parse_manifest
    beqz    a10, .Lman_bad_env

    l32i    a6, a2, OS_OFF_RELEASE + REL_OFF_MLEN
    l32i    a5, a2, OS_OFF_ENV_LEN
    bgeu    a6, a5, .Lman_bad_env
    movi    a8, OS_OFF_ENVELOPE
    add     a8, a2, a8
    add     a8, a8, a6
    l8ui    a7, a8, 0               /* n sigs */
    movi    a9, MCFW_MAX_SIGNATURES
    bltu    a9, a7, .Lman_bad_env
    slli    a9, a7, 6
    slli    a10, a7, 5
    add     a9, a9, a10
    add     a9, a9, a6
    addi    a9, a9, 1
    bne     a9, a5, .Lman_bad_env
    movi    a4, OTA_ERR_OK
    j       .Lman_ui_ok

.Lman_verify_signed:
    movi    a10, OS_OFF_ENVELOPE
    add     a10, a2, a10            /* env */
    mov     a11, a5                 /* env_len */
    addi    a12, a2, OS_OFF_POLICY  /* pol */
    addi    a13, a2, OS_OFF_RELEASE /* out_m */
    call8   mc_release_verify_envelope
    mov     a4, a10                 /* ota_err */
    l32i    a5, a2, OS_OFF_ENV_LEN
    beqz    a4, 1f
    movi    a8, g_ui_ota_err;   s32i a4, a8, 0
    movi    a8, g_ui_ota_state; movi a9, OTA_UI_ERROR; s32i a9, a8, 0
    j       .Lman_reply
1:  movi    a8, 1
    s8i     a8, a2, OS_OFF_HAS_REL
.Lman_ui_ok:
    /* Populate g_ui_ota_ver[0..31] and g_ui_ota_total */
    addi    a8, a2, (OS_OFF_RELEASE + REL_OFF_VERSION)
    movi    a9, g_ui_ota_ver
    movi    a10, 0
2:  add     a11, a8, a10; l8ui a11, a11, 0
    add     a12, a9, a10; s8i  a11, a12, 0
    addi    a10, a10, 1; movi a11, 31; bltu a10, a11, 2b
    s8i     a4, a9, 31
    l32i    a8, a2, (OS_OFF_RELEASE + REL_OFF_IMG_LEN)
    movi    a9, g_ui_ota_total; s32i a8, a9, 0
    movi    a9, g_ui_ota_done;  s32i a4, a9, 0
    movi    a9, g_ui_ota_err;   s32i a4, a9, 0
    movi    a9, g_ui_ota_decision; l32i a9, a9, 0
    movi    a10, OTA_DECISION_ACCEPT
    beq     a9, a10, .Lman_reply
    movi    a9, g_ui_ota_prompt_en; l32i a9, a9, 0
    beqz    a9, .Lman_reply
    movi    a9, g_ui_ota_state; movi a10, OTA_UI_PROMPT; s32i a10, a9, 0
    j       .Lman_reply

.Lman_need_more:
    movi    a4, OTA_ERR_OK
    j       .Lman_reply

.Lman_bad_env:
    movi    a4, OTA_ERR_BAD_MANIFEST
    l32i    a5, a2, OS_OFF_ENV_LEN
    movi    a8, g_ui_ota_err;   s32i a4, a8, 0
    movi    a8, g_ui_ota_state; movi a9, OTA_UI_ERROR; s32i a9, a8, 0
    j       .Lman_reply

.Lman_bad_params:
    movi    a4, OTA_ERR_BAD_PARAMS
    l32i    a5, a2, OS_OFF_ENV_LEN

.Lman_reply:
    /* Reply [status(a4), env_len_lo, env_len_hi] (3 bytes) */
    l32i    a6, sp, 48              /* out */
    l32i    a7, sp, 52              /* out_cap */
    bltui   a7, 3, .Lret_zero
    s8i     a4, a6, 0
    s8i     a5, a6, 1
    srli    a8, a5, 8
    s8i     a8, a6, 2
    movi    a2, 3
    retw.n


/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_BEGIN (0xF0):
 *   in: [size u32][sha256 32][chunk_size u16] (+ [flags u8][raw_size u32]
 *       + [base_len u32][base_sha256 32])
 *   out: [status u8][total_chunks u16 LE] (3 bytes)
 * ---------------------------------------------------------------------------- */
.Lreq_begin:
    l8ui    a8, a2, OS_OFF_COMMITTED
    beqz    a8, .Lbeg_not_comm
    movi    a4, OTA_ERR_INSTALLED
    movi    a5, 0
    j       .Lbeg_reply

.Lbeg_not_comm:
    /* Clear previous active session & advance monotonic session_gen (#47) */
    movi    a8, 0
    s8i     a8, a2, OS_OFF_ACTIVE
    l32i    a8, a2, OS_OFF_SESSION_GEN
    addi    a8, a8, 1
    s32i    a8, a2, OS_OFF_SESSION_GEN

    movi    a8, 38
    bltu    a5, a8, .Lbeg_bad_params

    /* Read size (+0), chunk_size (+36), optional flags (+38), raw_size (+39) */
    mov     a10, a4
    call8   .Lota_u32_le
    s32i    a10, sp, 56             /* size */

    /* Interactive UI confirmation check (when g_ui_ota_prompt_en != 0 or decision == REJECT) */
    movi    a8, g_ui_ota_decision
    l32i    a9, a8, 0
    movi    a11, OTA_DECISION_REJECT
    bne     a9, a11, .Lbeg_chk_prompt
    movi    a9, 0
    s32i    a9, a8, 0
    movi    a8, g_ui_ota_state; s32i a9, a8, 0
    movi    a4, OTA_ERR_NO_SESSION
    movi    a5, 0
    j       .Lbeg_reply_no_ui
.Lbeg_chk_prompt:
    movi    a11, OTA_DECISION_ACCEPT
    beq     a9, a11, .Lbeg_prompt_passed
    movi    a8, g_ui_ota_prompt_en
    l32i    a8, a8, 0
    beqz    a8, .Lbeg_prompt_passed
    movi    a8, g_ui_ota_total; s32i a10, a8, 0
    movi    a9, 0
    movi    a8, g_ui_ota_done;  s32i a9, a8, 0
    movi    a8, g_ui_ota_state; movi a11, OTA_UI_PROMPT; s32i a11, a8, 0
    movi    a4, OTA_ERR_NO_SESSION
    movi    a5, 0
    j       .Lbeg_reply_no_ui
.Lbeg_prompt_passed:

    l32i    a4, sp, 40
    l8ui    a8, a4, 36
    l8ui    a9, a4, 37
    slli    a9, a9, 8
    or      a8, a8, a9
    s32i    a8, sp, 60              /* chunk_size */

    movi    a8, 0
    l32i    a5, sp, 44              /* in_len */
    movi    a9, 39
    bltu    a5, a9, .Lbeg_flg_ok
    l8ui    a8, a4, 38
.Lbeg_flg_ok:
    s32i    a8, sp, 64              /* flags */

    /* image_len = (flags & ZLIB) ? raw_size : size */
    extui   a9, a8, 0, 1
    beqz    a9, .Lbeg_raw_is_sz
    movi    a9, 43
    bltu    a5, a9, .Lbeg_bad_params
    addi    a10, a4, 39
    call8   .Lota_u32_le
    s32i    a10, sp, 68             /* raw_size = image_len */
    j       .Lbeg_chk_rel
.Lbeg_raw_is_sz:
    l32i    a10, sp, 56
    s32i    a10, sp, 68             /* raw_size = size */

.Lbeg_chk_rel:
    /* If root_count > 0, require accepted release matching image_len & sha256 */
    l32i    a2, sp, 32
    l32i    a8, a2, OS_OFF_POL_ROOT_CNT
    beqz    a8, .Lbeg_chk_vt

    l8ui    a8, a2, OS_OFF_HAS_REL
    beqz    a8, .Lbeg_unsigned

    l32i    a8, a2, OS_OFF_RELEASE + REL_OFF_IMG_LEN
    l32i    a9, sp, 68              /* image_len */
    bne     a8, a9, .Lbeg_hash_mm

    addi    a10, a2, OS_OFF_RELEASE + REL_OFF_IMG_SHA256
    l32i    a11, sp, 40
    addi    a11, a11, 4             /* in[4..35] = sha256 */
    movi    a12, 32
    call8   .Lota_memeq
    beqz    a10, .Lbeg_hash_mm

.Lbeg_chk_vt:
    l32i    a2, sp, 32
    l32i    a3, a2, OS_OFF_VT
    beqz    a3, .Lbeg_no_target

    /* Validate chunk_size != 0 && (chunk_size & 3) == 0 */
    l32i    a4, sp, 60              /* chunk_size */
    beqz    a4, .Lbeg_bad_params
    extui   a8, a4, 0, 2
    bnez    a8, .Lbeg_bad_params

    /* Validate flags: disallow DELTA without ZLIB (flags & 3 == 2) */
    l32i    a5, sp, 64              /* flags */
    extui   a6, a5, 0, 2            /* mode = flags & 3 */
    beqi    a6, 2, .Lbeg_bad_params

    /* Query target capacity */
    l32i    a10, a2, OS_OFF_CTX
    l32i    a8, a3, VT_OFF_CAPACITY
    callx8  a8
    s32i    a10, sp, 72             /* target capacity */

    l32i    a4, sp, 56              /* size */
    l32i    a7, sp, 68              /* raw_size */
    l32i    a5, sp, 64              /* flags */
    extui   a6, a5, 0, 2            /* mode */
    bnez    a6, .Lbeg_mode_comp

    /* Mode 0 (Raw): size > 64 && size <= cap, base = 0 */
    movi    a8, 64
    bgeu    a8, a4, .Lbeg_bad_params
    bltu    a10, a4, .Lbeg_too_large
    movi    a8, 0
    s32i    a8, sp, 76              /* base = 0 */
    s32i    a8, sp, 80              /* base_len = 0 */
    j       .Lbeg_calc_chunks

.Lbeg_mode_comp:
    /* Mode 1 (ZLIB) or Mode 3 (ZLIB + DELTA): size > 0 && raw_size > 64 */
    beqz    a4, .Lbeg_bad_params
    movi    a8, 64
    bgeu    a8, a7, .Lbeg_bad_params

    beqi    a6, 1, .Lbeg_comp_space

    /* Mode 3 (DELTA): need in_len >= 79, verify running base_len & base_sha256 */
    l32i    a8, sp, 44              /* in_len */
    movi    a9, 79
    bltu    a8, a9, .Lbeg_bad_params

    l32i    a10, sp, 40             /* in */
    addi    a10, a10, 43            /* base_len at +43 */
    call8   .Lota_u32_le
    mov     a6, a10                 /* a6 = base_len */
    s32i    a6, sp, 80
    beqz    a6, .Lbeg_base_mm

    l32i    a2, sp, 32
    l32i    a3, a2, OS_OFF_VT
    l32i    a8, a3, VT_OFF_RUN_CAP
    beqz    a8, .Lbeg_base_mm
    l32i    a10, a2, OS_OFF_CTX
    callx8  a8
    bltu    a10, a6, .Lbeg_base_mm  /* base_len > running_capacity */

    /* Hash running slot [0..base_len) into sp+0..31 and compare with in[47..78] */
    l32i    a2, sp, 32
    l32i    a10, a2, OS_OFF_VT
    l32i    a11, a2, OS_OFF_CTX
    mov     a12, a6                 /* base_len */
    mov     a13, sp                 /* out32 */
    call8   .Lota_hash_running
    beqz    a10, .Lbeg_flash_err

    mov     a10, sp
    l32i    a11, sp, 40
    addi    a11, a11, 47            /* base_sha256 */
    movi    a12, 32
    call8   .Lota_memeq
    beqz    a10, .Lbeg_base_mm

.Lbeg_comp_space:
    /* sector_align(size) + sector_align(raw_size) <= cap; base = (cap & ~4095) - sa(size) */
    l32i    a4, sp, 56              /* size */
    addi    a8, a4, -1
    srli    a8, a8, 12
    addi    a8, a8, 1
    slli    a8, a8, 12              /* sa_size */

    l32i    a7, sp, 68              /* raw_size */
    addi    a9, a7, -1
    srli    a9, a9, 12
    addi    a9, a9, 1
    slli    a9, a9, 12              /* sa_raw */

    l32i    a10, sp, 72             /* cap */
    bltu    a10, a8, .Lbeg_too_large
    sub     a11, a10, a8
    bltu    a11, a9, .Lbeg_too_large

    movi    a12, -4096
    and     a10, a10, a12
    sub     a10, a10, a8            /* base */
    s32i    a10, sp, 76

.Lbeg_calc_chunks:
    /* total_chunks = ceil(size / chunk_size) via .Lota_udiv32 */
    l32i    a10, sp, 56             /* size */
    l32i    a11, sp, 60             /* chunk_size */
    addi    a10, a10, -1
    call8   .Lota_udiv32
    addi    a5, a10, 1              /* total_chunks */

    movi    a8, OTA_MAX_CHUNKS_BMP
    bltu    a8, a5, .Lbeg_bad_params

    /* Verify sector count <= OTA_MAX_SECTORS_BMP */
    l32i    a4, sp, 56
    addi    a8, a4, -1
    srli    a8, a8, 12
    addi    a8, a8, 1
    movi    a9, OTA_MAX_SECTORS_BMP
    bltu    a9, a8, .Lbeg_too_large

    /* Populate OtaSession and clear bitmaps */
    l32i    a2, sp, 32
    l32i    a8, sp, 56
    s32i    a8, a2, OS_OFF_SIZE
    l32i    a8, sp, 68
    s32i    a8, a2, OS_OFF_RAW_SIZE
    l32i    a8, sp, 60
    s32i    a8, a2, OS_OFF_CHUNK_SIZE
    s32i    a5, a2, OS_OFF_TOTAL_CHUNKS
    movi    a8, 0
    s32i    a8, a2, OS_OFF_RECV_COUNT
    l32i    a8, sp, 76
    s32i    a8, a2, OS_OFF_BASE
    l32i    a8, sp, 80
    s32i    a8, a2, OS_OFF_BASE_LEN
    l32i    a8, sp, 64
    s8i     a8, a2, OS_OFF_FLAGS

    /* Copy expected_sha256 from in[4..35] and check if all-zero -> has_sha=0/1
     * Wait: in BEGIN wire format sha256 is always present (32B); treat non-zero or always set has_sha=1! */
    l32i    a8, sp, 40
    addi    a8, a8, 4
    addi    a9, a2, OS_OFF_SHA256
    movi    a10, 32
    movi    a12, 0
.Lbeg_cpsha:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    or      a12, a12, a11
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lbeg_cpsha
    /* Always enable expected_sha256 check when supplied via BEGIN (even all-zero rejects bad hash, matching ota.rs test!) */
    movi    a8, 1
    s8i     a8, a2, OS_OFF_HAS_SHA

    /* Zero erased_bitmap (64B) + received_bitmap (512B) = 576 bytes at OS_OFF_ERASED_BMP */
    addi    a8, a2, OS_OFF_ERASED_BMP
    movi    a9, 0
    movi    a10, 576
.Lbeg_zbmp:
    s32i    a9, a8, 0
    addi    a8, a8, 4
    addi    a10, a10, -4
    bnez    a10, .Lbeg_zbmp

    /* Mark session active & increment session_gen */
    movi    a8, 1
    s8i     a8, a2, OS_OFF_ACTIVE
    l32i    a8, a2, OS_OFF_SESSION_GEN
    addi    a8, a8, 1
    s32i    a8, a2, OS_OFF_SESSION_GEN

    movi    a8, 0
    movi    a9, g_ui_ota_done;  s32i a8, a9, 0
    movi    a9, g_ui_ota_err;   s32i a8, a9, 0
    l32i    a8, sp, 56
    movi    a9, g_ui_ota_total; s32i a8, a9, 0
    movi    a8, OTA_UI_RECEIVING
    movi    a9, g_ui_ota_state; s32i a8, a9, 0

    movi    a4, OTA_ERR_OK
    j       .Lbeg_reply_no_ui

.Lbeg_no_target:
    movi    a4, OTA_ERR_NO_TARGET
    movi    a5, 0
    j       .Lbeg_reply
.Lbeg_too_large:
    movi    a4, OTA_ERR_TOO_LARGE
    movi    a5, 0
    j       .Lbeg_reply
.Lbeg_bad_params:
    movi    a4, OTA_ERR_BAD_PARAMS
    movi    a5, 0
    j       .Lbeg_reply
.Lbeg_flash_err:
    movi    a4, OTA_ERR_FLASH_ERROR
    movi    a5, 0
    j       .Lbeg_reply
.Lbeg_hash_mm:
    movi    a4, OTA_ERR_HASH_MISMATCH
    movi    a5, 0
    j       .Lbeg_reply
.Lbeg_base_mm:
    movi    a4, OTA_ERR_BASE_MISMATCH
    movi    a5, 0
    j       .Lbeg_reply
.Lbeg_unsigned:
    movi    a4, OTA_ERR_UNSIGNED
    movi    a5, 0

.Lbeg_reply:
    movi    a8, g_ui_ota_err;   s32i a4, a8, 0
    movi    a8, g_ui_ota_state; movi a9, OTA_UI_ERROR; s32i a9, a8, 0
.Lbeg_reply_no_ui:
    l32i    a6, sp, 48
    l32i    a7, sp, 52
    bltui   a7, 3, .Lret_zero
    s8i     a4, a6, 0
    s8i     a5, a6, 1
    srli    a8, a5, 8
    s8i     a8, a6, 2
    movi    a2, 3
    retw.n


/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_DATA (0xF1):
 *   in: [index u16 LE][data...](+ [crc32 u32 LE] if OTA_FLAG_CRC32)
 *   Fire-and-forget: always returns 0 bytes.
 * ---------------------------------------------------------------------------- */
.Lreq_data:
    l8ui    a8, a2, OS_OFF_COMMITTED
    bnez    a8, .Lret_zero
    l8ui    a8, a2, OS_OFF_ACTIVE
    beqz    a8, .Lret_zero
    l32i    a3, a2, OS_OFF_VT
    beqz    a3, .Lret_zero
    bltui   a5, 2, .Lret_zero

    /* index = u16_le(in) */
    l8ui    a8, a4, 0
    l8ui    a9, a4, 1
    slli    a9, a9, 8
    or      a6, a8, a9              /* a6 = index */

    l32i    a8, a2, OS_OFF_TOTAL_CHUNKS
    bgeu    a6, a8, .Lret_zero

    /* offset = index * chunk_size, expected = min(chunk_size, size - offset) */
    l32i    a7, a2, OS_OFF_CHUNK_SIZE
    mull    a8, a6, a7              /* offset */
    s32i    a8, sp, 56              /* offset */
    l32i    a9, a2, OS_OFF_SIZE
    sub     a9, a9, a8              /* size - offset */
    bltu    a9, a7, .Ldat_len_ok
    mov     a9, a7
.Ldat_len_ok:
    mov     a7, a9                  /* a7 = expected chunk data len */
    s32i    a7, sp, 60
    s32i    a6, sp, 64              /* index */

    /* Check in_len >= 2 + expected (+ 4 if CRC32) */
    addi    a8, a7, 2
    l8ui    a9, a2, OS_OFF_FLAGS
    extui   a9, a9, 2, 1            /* OTA_FLAG_CRC32 = bit 2 */
    beqz    a9, .Ldat_no_crc

    addi    a10, a8, 4
    bltu    a5, a10, .Lret_zero

    /* Compute mc_crc32(0, in, 2 + expected) and compare with u32_le(in + 2 + expected) */
    movi    a10, 0
    mov     a11, a4                 /* in (starts with index u16!) */
    mov     a12, a8                 /* 2 + expected */
    call8   mc_crc32
    mov     a3, a10                 /* computed crc */

    l32i    a4, sp, 40
    l32i    a7, sp, 60
    addi    a10, a7, 2
    add     a10, a4, a10
    call8   .Lota_u32_le
    bne     a3, a10, .Lret_zero     /* corrupted chunk dropped! */
    j       .Ldat_chk_dup

.Ldat_no_crc:
    bltu    a5, a8, .Lret_zero

.Ldat_chk_dup:
    /* Check received_bitmap bit(index) */
    l32i    a2, sp, 32
    l32i    a6, sp, 64              /* index */
    srli    a8, a6, 3               /* byte idx */
    extui   a9, a6, 0, 3            /* bit idx */
    movi    a10, 1
    ssl     a9
    sll     a10, a10                /* mask */
    movi    a11, OS_OFF_RECV_BMP
    add     a11, a2, a11
    add     a11, a11, a8
    l8ui    a12, a11, 0
    and     a12, a12, a10
    bnez    a12, .Lret_zero         /* duplicate chunk: silently ignore */

    /* Lazily erase every 4KB sector touched by [offset, offset + expected - 1] */
    l32i    a4, sp, 56              /* offset */
    l32i    a7, sp, 60              /* expected */
    srli    a5, a4, 12              /* first_sec */
    add     a6, a4, a7
    addi    a6, a6, -1
    srli    a6, a6, 12              /* last_sec */

.Ldat_erase_loop:
    bltu    a6, a5, .Ldat_write

    /* Check erased_bitmap bit(sec = a5) */
    l32i    a2, sp, 32
    srli    a8, a5, 3
    extui   a9, a5, 0, 3
    movi    a10, 1
    ssl     a9
    sll     a10, a10                /* mask */
    addi    a11, a2, OS_OFF_ERASED_BMP
    add     a11, a11, a8
    l8ui    a12, a11, 0
    and     a13, a12, a10
    bnez    a13, .Ldat_erase_next

    /* Erase sector base + sec * 4096 */
    l32i    a10, a2, OS_OFF_CTX
    l32i    a11, a2, OS_OFF_BASE
    slli    a13, a5, 12
    add     a11, a11, a13
    movi    a12, OTA_SECTOR_SIZE
    l32i    a8, a2, OS_OFF_VT
    l32i    a8, a8, VT_OFF_ERASE
    callx8  a8
    beqz    a10, .Lret_zero         /* flash error: do not mark received */

    /* Mark sector erased */
    l32i    a2, sp, 32
    srli    a8, a5, 3
    extui   a9, a5, 0, 3
    movi    a10, 1
    ssl     a9
    sll     a10, a10
    addi    a11, a2, OS_OFF_ERASED_BMP
    add     a11, a11, a8
    l8ui    a12, a11, 0
    or      a12, a12, a10
    s8i     a12, a11, 0

.Ldat_erase_next:
    addi    a5, a5, 1
    j       .Ldat_erase_loop

.Ldat_write:
    /* Write aligned prefix (expected & ~3) directly to base + offset */
    l32i    a2, sp, 32
    l32i    a4, sp, 56              /* offset */
    l32i    a7, sp, 60              /* expected */
    movi    a8, -4
    and     a5, a7, a8              /* aligned_len */
    beqz    a5, .Ldat_write_tail

    l32i    a10, a2, OS_OFF_CTX
    l32i    a11, a2, OS_OFF_BASE
    add     a11, a11, a4
    l32i    a12, sp, 40             /* in */
    addi    a12, a12, 2             /* data */
    mov     a13, a5
    l32i    a8, a2, OS_OFF_VT
    l32i    a8, a8, VT_OFF_WRITE
    callx8  a8
    beqz    a10, .Lret_zero

.Ldat_write_tail:
    /* Pad final 1..3 bytes with 0xFF into 4-byte word at sp+0 */
    l32i    a7, sp, 60
    extui   a6, a7, 0, 2            /* rem */
    beqz    a6, .Ldat_mark_recv

    movi    a8, -1
    s32i    a8, sp, 0
    movi    a8, -4
    and     a5, a7, a8              /* aligned_len */
    l32i    a9, sp, 40
    addi    a9, a9, 2
    add     a9, a9, a5              /* in + 2 + aligned_len */
    mov     a10, sp
    mov     a11, a6
.Ldat_pad_cp:
    l8ui    a12, a9, 0
    s8i     a12, a10, 0
    addi    a9, a9, 1
    addi    a10, a10, 1
    addi    a11, a11, -1
    bnez    a11, .Ldat_pad_cp

    l32i    a2, sp, 32
    l32i    a10, a2, OS_OFF_CTX
    l32i    a11, a2, OS_OFF_BASE
    l32i    a4, sp, 56
    add     a11, a11, a4
    add     a11, a11, a5
    mov     a12, sp
    movi    a13, 4
    l32i    a8, a2, OS_OFF_VT
    l32i    a8, a8, VT_OFF_WRITE
    callx8  a8
    beqz    a10, .Lret_zero

.Ldat_mark_recv:
    l32i    a2, sp, 32
    l32i    a6, sp, 64              /* index */
    srli    a8, a6, 3
    extui   a9, a6, 0, 3
    movi    a10, 1
    ssl     a9
    sll     a10, a10
    movi    a11, OS_OFF_RECV_BMP
    add     a11, a2, a11
    add     a11, a11, a8
    l8ui    a12, a11, 0
    or      a12, a12, a10
    s8i     a12, a11, 0

    l32i    a8, a2, OS_OFF_RECV_COUNT
    addi    a8, a8, 1
    s32i    a8, a2, OS_OFF_RECV_COUNT
    l32i    a9, a2, OS_OFF_CHUNK_SIZE
    mull    a8, a8, a9
    l32i    a9, a2, OS_OFF_SIZE
    bltu    a8, a9, 1f
    mov     a8, a9
1:  movi    a10, g_ui_ota_done;  s32i a8, a10, 0
    movi    a10, g_ui_ota_total; s32i a9, a10, 0
    movi    a10, g_ui_ota_state; movi a11, OTA_UI_RECEIVING; s32i a11, a10, 0
    j       .Lret_zero


/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_STATUS (0xF2):
 *   in: [from u16 LE] (optional, default 0)
 *   out: [0][received u16][total u16][n u8][missing u16 x n] (up to 60 missing)
 *        or [OTA_ERR_NO_SESSION] (1 byte)
 * ---------------------------------------------------------------------------- */
.Lreq_status:
    l8ui    a8, a2, OS_OFF_ACTIVE
    bnez    a8, .Lsta_active
    beqz    a7, .Lret_zero
    movi    a8, OTA_ERR_NO_SESSION
    s8i     a8, a6, 0
    movi    a2, 1
    retw.n

.Lsta_active:
    bltui   a7, 6, .Lret_zero

    /* Read optional from u16 */
    movi    a3, 0                   /* from = 0 */
    bltui   a5, 2, .Lsta_from_ok
    l8ui    a8, a4, 0
    l8ui    a9, a4, 1
    slli    a9, a9, 8
    or      a3, a8, a9
.Lsta_from_ok:
    /* Write header [0][received u16][total u16] */
    movi    a8, OTA_ERR_OK
    s8i     a8, a6, 0
    l32i    a8, a2, OS_OFF_RECV_COUNT
    s8i     a8, a6, 1
    srli    a9, a8, 8
    s8i     a9, a6, 2
    l32i    a4, a2, OS_OFF_TOTAL_CHUNKS
    s8i     a4, a6, 3
    srli    a9, a4, 8
    s8i     a9, a6, 4

    /* Scan for missing chunks starting at a3 (from) up to a4 (total_chunks), max 60 */
    movi    a5, 0                   /* count = 0 */
    addi    a14, a6, 6              /* write ptr */
    addi    a15, a7, -6             /* remaining out_cap bytes */
    movi    a13, OS_OFF_RECV_BMP
    add     a13, a2, a13            /* bitmap base */

.Lsta_loop:
    bgeu    a3, a4, .Lsta_done
    movi    a8, OTA_MAX_MISSING
    bgeu    a5, a8, .Lsta_done
    bltui   a15, 2, .Lsta_done

    srli    a8, a3, 3
    extui   a9, a3, 0, 3
    add     a10, a13, a8
    l8ui    a10, a10, 0
    ssr     a9
    srl     a10, a10
    extui   a10, a10, 0, 1
    bnez    a10, .Lsta_next         /* bit set -> received */

    /* Missing! Append u16 LE */
    s8i     a3, a14, 0
    srli    a8, a3, 8
    s8i     a8, a14, 1
    addi    a14, a14, 2
    addi    a15, a15, -2
    addi    a5, a5, 1

.Lsta_next:
    addi    a3, a3, 1
    j       .Lsta_loop

.Lsta_done:
    s8i     a5, a6, 5               /* n missing */
    slli    a2, a5, 1
    addi    a2, a2, 6
    retw.n


/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_COMMIT (0xF3):
 *   in: [flags u8] (optional: bit0 = OTA_COMMIT_ALLOW_NO_ROLLBACK, #25)
 *   out: [status u8] (1 byte)
 *   Keeps session alive on OTA_ERR_NO_ROLLBACK_SPACE (#25) and until
 *   activation succeeds (#47)!
 * ---------------------------------------------------------------------------- */
.Lreq_commit:
    l8ui    a8, a2, OS_OFF_COMMITTED
    beqz    a8, .Lcom_not_comm
    movi    a4, OTA_ERR_INSTALLED
    j       .Lcom_reply

.Lcom_not_comm:
    l8ui    a8, a2, OS_OFF_ACTIVE
    bnez    a8, .Lcom_has_sess
    movi    a4, OTA_ERR_NO_SESSION
    j       .Lcom_reply

.Lcom_has_sess:
    l32i    a3, a2, OS_OFF_VT
    bnez    a3, .Lcom_has_vt
    movi    a4, OTA_ERR_NO_TARGET
    j       .Lcom_reply

.Lcom_has_vt:
    /* Parse allow_no_rollback (#25) */
    movi    a8, 0
    beqz    a5, .Lcom_anr_ok
    l8ui    a8, a4, 0
    extui   a8, a8, 0, 1
.Lcom_anr_ok:
    s32i    a8, sp, 56              /* allow_no_rollback */

    /* Verify all chunks received */
    l32i    a8, a2, OS_OFF_RECV_COUNT
    l32i    a9, a2, OS_OFF_TOTAL_CHUNKS
    beq     a8, a9, .Lcom_complete
    movi    a4, OTA_ERR_INCOMPLETE
    j       .Lcom_reply

.Lcom_complete:
    movi    a8, OTA_UI_VERIFYING
    movi    a9, g_ui_ota_state; s32i a8, a9, 0
    /* If ZLIB (or ZLIB+DELTA), reconstruct raw image into slot offset 0 */
    l8ui    a8, a2, OS_OFF_FLAGS
    extui   a9, a8, 0, 1
    beqz    a9, .Lcom_verify

    /* Locate scratch buffer (caller work_buf or 32KB .bss fallback) */
    l32i    a4, a2, OS_OFF_WORK_BUF
    l32i    a5, a2, OS_OFF_WORK_CAP
    bnez    a4, .Lcom_scr_ok
    movi    a4, .Lg_ota_scratch
    movi    a5, OTA_DEFAULT_SCRATCH_SZ
.Lcom_scr_ok:
    s32i    a4, sp, 60              /* scratch_buf */
    s32i    a5, sp, 64              /* scratch_cap */

    /* comp_sz = align4(s->size) */
    l32i    a6, a2, OS_OFF_SIZE
    addi    a7, a6, 3
    movi    a8, -4
    and     a7, a7, a8              /* comp_sz */
    bltu    a5, a7, .Lcom_too_large
    s32i    a7, sp, 68              /* comp_sz */

    /* Read compressed payload from target at s->base into scratch_buf */
    l32i    a10, a2, OS_OFF_CTX
    l32i    a11, a2, OS_OFF_BASE
    mov     a12, a4
    mov     a13, a6
    l32i    a8, a3, VT_OFF_READ
    callx8  a8
    beqz    a10, .Lcom_flash_err

    l32i    a2, sp, 32
    l8ui    a8, a2, OS_OFF_FLAGS
    extui   a8, a8, 1, 1            /* OTA_FLAG_DELTA */
    bnez    a8, .Lcom_delta

    /* ZLIB only: decompress comp_buf -> raw_buf */
    l32i    a4, sp, 60              /* comp_buf */
    l32i    a5, sp, 64              /* scratch_cap */
    l32i    a7, sp, 68              /* comp_sz */
    l32i    a6, a2, OS_OFF_RAW_SIZE
    sub     a8, a5, a7
    bltu    a8, a6, .Lcom_too_large

    add     a3, a4, a7              /* raw_buf = comp_buf + comp_sz */
    mov     a10, a4                 /* in = comp_buf */
    l32i    a11, a2, OS_OFF_SIZE    /* in_len */
    mov     a12, a3                 /* out = raw_buf */
    mov     a13, a6                 /* out_cap = raw_size */
    call8   mc_zlib_decompress
    bne     a10, a6, .Lcom_bad_img

    /* Write decompressed image to target offset 0 */
    l32i    a10, a2, OS_OFF_VT
    l32i    a11, a2, OS_OFF_CTX
    mov     a12, a3
    mov     a13, a6
    call8   .Lota_write_fresh_buf
    beqz    a10, .Lcom_flash_err
    j       .Lcom_verify

.Lcom_delta:
    /* ZLIB + DELTA (zero-extra-RAM streaming reconstruction):
     *   1) Inflate comp_buf into comp_buf + comp_sz (using all remaining scratch).
     *   2) Stream bsdiff40 / raw bsdiff directly into staging flash [0..raw_size)! */
    l32i    a4, sp, 60              /* scratch_buf / comp_buf */
    l32i    a5, sp, 64              /* scratch_cap */
    l32i    a7, sp, 68              /* comp_sz */
    bgeu    a7, a5, .Lcom_too_large

    add     a12, a4, a7             /* patch_buf = scratch_buf + comp_sz */
    sub     a13, a5, a7             /* patch_cap = scratch_cap - comp_sz */
    s32i    a12, sp, 80

    mov     a10, a4                 /* comp_buf */
    l32i    a11, a2, OS_OFF_SIZE
    call8   mc_zlib_decompress
    bltz    a10, .Lcom_bad_img

    l32i    a2, sp, 32
    mov     a12, a10                /* patch_len */
    l32i    a11, sp, 80             /* patch_buf */
    mov     a10, a2                 /* s */
    call8   .Lota_bsdiff_stream_run
    mov     a4, a10
    bnez    a4, .Lcom_reply

.Lcom_verify:
    /* Verify image header + embedded SHA-256 + expected SHA-256 */
    l32i    a2, sp, 32
    mov     a10, a2
    l32i    a11, a2, OS_OFF_RAW_SIZE
    call8   .Lota_verify_image
    mov     a4, a10
    bnez    a4, .Lcom_reply

    /* Activate image: vt->activate_with(ctx, raw_size, allow_no_rollback) */
    l32i    a2, sp, 32
    l32i    a3, a2, OS_OFF_VT
    l32i    a10, a2, OS_OFF_CTX
    l32i    a11, a2, OS_OFF_RAW_SIZE
    l32i    a12, sp, 56             /* allow_no_rollback */
    l32i    a8, a3, VT_OFF_ACTIVATE
    beqz    a8, .Lcom_flash_err
    callx8  a8
    mov     a4, a10
    /* If activate fails (e.g. OTA_ERR_NO_ROLLBACK_SPACE #25), keep session alive (#47)! */
    bnez    a4, .Lcom_reply

    /* Activation succeeded! NOW release session ownership (#47) and lock slot as committed */
    l32i    a2, sp, 32
    movi    a8, 0
    s8i     a8, a2, OS_OFF_ACTIVE
    s8i     a8, a2, OS_OFF_HAS_REL
    movi    a8, 1
    s8i     a8, a2, OS_OFF_COMMITTED
    l32i    a8, a2, OS_OFF_SESSION_GEN
    addi    a8, a8, 1
    s32i    a8, a2, OS_OFF_SESSION_GEN
    movi    a8, 0
    movi    a9, g_ui_ota_decision; s32i a8, a9, 0
    movi    a9, g_ui_ota_err;      s32i a8, a9, 0
    movi    a8, OTA_UI_READY
    movi    a9, g_ui_ota_state;    s32i a8, a9, 0
    j       .Lcom_reply_out

.Lcom_too_large:
    movi    a4, OTA_ERR_TOO_LARGE
    j       .Lcom_reply
.Lcom_flash_err:
    movi    a4, OTA_ERR_FLASH_ERROR
    j       .Lcom_reply
.Lcom_bad_img:
    movi    a4, OTA_ERR_BAD_IMAGE

.Lcom_reply:
    beqz    a4, .Lcom_reply_out
    movi    a8, g_ui_ota_err;   s32i a4, a8, 0
    movi    a8, g_ui_ota_state; movi a9, OTA_UI_ERROR; s32i a9, a8, 0
.Lcom_reply_out:
    l32i    a6, sp, 48
    l32i    a7, sp, 52
    beqz    a7, .Lret_zero
    s8i     a4, a6, 0
    movi    a2, 1
    retw.n


/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_ABORT (0xF4):
 *   Clears active session, envelope, release -> reply [0] (1 byte)
 * ---------------------------------------------------------------------------- */
.Lreq_abort:
    movi    a8, 0
    s8i     a8, a2, OS_OFF_ACTIVE
    s8i     a8, a2, OS_OFF_HAS_REL
    s32i    a8, a2, OS_OFF_ENV_LEN
    l32i    a8, a2, OS_OFF_SESSION_GEN
    addi    a8, a8, 1
    s32i    a8, a2, OS_OFF_SESSION_GEN
    movi    a8, 0
    movi    a9, g_ui_ota_state;    s32i a8, a9, 0
    movi    a9, g_ui_ota_decision; s32i a8, a9, 0
    movi    a9, g_ui_ota_done;     s32i a8, a9, 0
    movi    a9, g_ui_ota_err;      s32i a8, a9, 0

    beqz    a7, .Lret_zero
    movi    a8, OTA_ERR_OK
    s8i     a8, a6, 0
    movi    a2, 1
    retw.n


/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_INFO (0xF5):
 *   out: [has_target u8][capacity u32 LE][fw_ver...][0][run_len u32 LE]
 *        [run_sha8 8B][board u8][role u8][min_counter u32 LE][roots u8][owners u8]
 * ---------------------------------------------------------------------------- */
.Lreq_info:
    /* Need at least 32 bytes for minimal INFO response */
    movi    a8, 32
    bltu    a7, a8, .Lret_zero

    mov     a4, a6                  /* a4 = cursor */
    l32i    a3, a2, OS_OFF_VT
    beqz    a3, .Linf_no_tgt

    movi    a8, 1
    s8i     a8, a4, 0               /* has_target = 1 */
    l32i    a10, a2, OS_OFF_CTX
    l32i    a8, a3, VT_OFF_CAPACITY
    callx8  a8
    addi    a11, a10, 0
    addi    a10, a4, 1
    call8   .Lota_put_u32_le
    l32i    a5, a3, VT_OFF_FW_VER
    bnez    a5, .Linf_ver
    movi    a5, .Lota_default_ver
    j       .Linf_ver

.Linf_no_tgt:
    movi    a8, 0
    s8i     a8, a4, 0
    addi    a10, a4, 1
    movi    a11, 0
    call8   .Lota_put_u32_le
    movi    a5, .Lota_default_ver

.Linf_ver:
    addi    a4, a4, 5
    /* Copy NUL-terminated fw_ver string (including NUL, leaving >= 20B tail room) */
    l32i    a6, sp, 48              /* out start */
    l32i    a7, sp, 52              /* out_cap */
    add     a6, a6, a7
    addi    a6, a6, -21             /* max string end before NUL + 20B tail */
.Linf_vcp:
    l8ui    a8, a5, 0
    beqz    a8, .Linf_vdone
    bgeu    a4, a6, .Linf_vdone
    s8i     a8, a4, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       .Linf_vcp
.Linf_vdone:
    movi    a8, 0
    s8i     a8, a4, 0               /* NUL terminator */
    addi    a4, a4, 1

    /* Write running_len (0) + running_sha8 (zeros) — or compute if ESP running image readable */
    movi    a5, 0                   /* run_len = 0 */
    movi    a8, 0
    s32i    a8, sp, 0
    s32i    a8, sp, 4               /* sha8 = 0 */

    l32i    a2, sp, 32
    l32i    a3, a2, OS_OFF_VT
    beqz    a3, .Linf_run_wr
    l32i    a8, a3, VT_OFF_RUN_CAP
    beqz    a8, .Linf_run_wr
    l32i    a9, a3, VT_OFF_READ_RUN
    beqz    a9, .Linf_run_wr

    l32i    a10, a2, OS_OFF_CTX
    callx8  a8
    mov     a6, a10                 /* run_cap */
    movi    a8, 24
    bltu    a6, a8, .Linf_run_wr

    l32i    a8, a3, VT_OFF_FORMAT
    bnez    a8, .Linf_run_wr        /* ESP segment length probe */

    /* Read 24-byte ESP header at offset 0 into sp+0..23 */
    l32i    a10, a2, OS_OFF_CTX
    movi    a11, 0
    mov     a12, sp
    movi    a13, 24
    l32i    a8, a3, VT_OFF_READ_RUN
    callx8  a8
    beqz    a10, .Linf_run_wr
    l8ui    a8, sp, 0
    movi    a9, OTA_ESP_IMAGE_MAGIC
    bne     a8, a9, .Linf_run_wr

    l8ui    a7, sp, 1               /* seg_count */
    l8ui    a8, sp, 23
    s32i    a8, sp, 88              /* hash_appended */
    movi    a5, 24                  /* off = 24 */
.Linf_esp_seg:
    beqz    a7, .Linf_esp_end
    addi    a8, a5, 8
    bltu    a6, a8, .Linf_run_zero
    l32i    a10, a2, OS_OFF_CTX
    mov     a11, a5
    addi    a12, sp, 0              /* reuse sp+0..7 for 8B seg header */
    movi    a13, 8
    l32i    a8, a3, VT_OFF_READ_RUN
    callx8  a8
    beqz    a10, .Linf_run_zero
    addi    a10, sp, 4              /* seg_len */
    call8   .Lota_u32_le
    addi    a5, a5, 8
    sub     a8, a6, a5
    bltu    a8, a10, .Linf_run_zero
    add     a5, a5, a10
    addi    a7, a7, -1
    j       .Linf_esp_seg

.Linf_esp_end:
    /* len = (off/16 + 1)*16 + (hash_appended == 1 ? 32 : 0) */
    srli    a5, a5, 4
    addi    a5, a5, 1
    slli    a5, a5, 4
    l32i    a8, sp, 88
    bnei    a8, 1, .Linf_esp_chk
    addi    a5, a5, 32
.Linf_esp_chk:
    bltu    a6, a5, .Linf_run_zero
    /* Compute SHA-256 of running image [0..a5) into sp+0..31 */
    mov     a10, a3
    l32i    a11, a2, OS_OFF_CTX
    mov     a12, a5
    mov     a13, sp
    call8   .Lota_hash_running
    bnez    a10, .Linf_run_wr
.Linf_run_zero:
    movi    a5, 0
    movi    a8, 0
    s32i    a8, sp, 0
    s32i    a8, sp, 4

.Linf_run_wr:
    /* Write run_len (4B) + sha8 (8B) */
    mov     a10, a4
    mov     a11, a5
    call8   .Lota_put_u32_le
    addi    a4, a4, 4

    mov     a8, sp
    movi    a9, 8
.Linf_sha8:
    l8ui    a10, a8, 0
    s8i     a10, a4, 0
    addi    a8, a8, 1
    addi    a4, a4, 1
    addi    a9, a9, -1
    bnez    a9, .Linf_sha8

    /* Write [board u8][role u8][min_counter u32 LE][roots u8][owners u8] */
    l32i    a2, sp, 32
    l8ui    a8, a2, OS_OFF_POL_BOARD
    s8i     a8, a4, 0
    l8ui    a8, a2, OS_OFF_POL_ROLE
    s8i     a8, a4, 1
    addi    a10, a4, 2
    l32i    a11, a2, OS_OFF_POL_MIN_CTR
    call8   .Lota_put_u32_le
    l32i    a8, a2, OS_OFF_POL_ROOT_CNT
    s8i     a8, a4, 6
    l32i    a8, a2, OS_OFF_POL_OWNER_CNT
    s8i     a8, a4, 7
    addi    a4, a4, 8

    l32i    a6, sp, 48              /* out start */
    sub     a2, a4, a6              /* total written */
    retw.n

.Lret_zero:
    movi    a2, 0
    retw.n
    .size mc_ota_handle_req, .-mc_ota_handle_req


/* ============================================================================
 * u32 mc_fwstate_boot_trial(FwState *st)
 *   a2 = st (16B FwState)
 *   ESP32 3-boot rollback FSM (fixes #29 — prevents bootloop when bootloader
 *   rejects rollback selection!).
 *   Returns:
 *     0 = normal (no active trial, or already fell back / rollback rejected)
 *     1 = trial_ok (incremented boots to 1..3; firmware should run & confirm)
 *     2 = rollback_triggered (3 unconfirmed boots exhausted -> switch back!)
 * ============================================================================ */
    .align 4
    .global mc_fwstate_boot_trial
    .type mc_fwstate_boot_trial, @function
mc_fwstate_boot_trial:
    entry   sp, 16

    l8ui    a3, a2, FW_OFF_TRIAL_SLOT
    movi    a8, FW_NO_TRIAL
    beq     a3, a8, .Lfbt_normal    /* no trial active */

    l8ui    a4, a2, FW_OFF_BOOTED_SLOT
    l8ui    a5, a2, FW_OFF_PREV_SLOT
    l8ui    a6, a2, FW_OFF_BOOTS

    bne     a3, a4, .Lfbt_other_slot

    /* Booted the trial slot itself */
    movi    a8, FW_ROLLBACK_SELECTED
    bne     a6, a8, .Lfbt_not_rej
    /* Fix #29: bootloader rejected rollback and returned here; stop looping! */
    l32i    a9, a2, FW_OFF_FLAGS
    movi    a8, 4
    or      a9, a9, a8              /* flag bit2: rollback_rejected */
    s32i    a9, a2, FW_OFF_FLAGS
    movi    a2, 0
    retw.n

.Lfbt_not_rej:
    /* If boots >= 3 (including ROLLBACK_PENDING 0xFF) -> trigger rollback! */
    bltui   a6, FW_MAX_TRIAL_BOOTS, .Lfbt_inc
    movi    a8, FW_ROLLBACK_PENDING
    s8i     a8, a2, FW_OFF_BOOTS
    movi    a2, 2                   /* rollback_triggered */
    retw.n

.Lfbt_inc:
    addi    a6, a6, 1
    s8i     a6, a2, FW_OFF_BOOTS
    movi    a2, 1                   /* trial_ok */
    retw.n

.Lfbt_other_slot:
    /* Booted another slot (prev_slot after rollback, or fallback) */
    bne     a4, a5, .Lfbt_clear
    movi    a8, FW_ROLLBACK_PENDING
    beq     a6, a8, .Lfbt_mark_rb
    movi    a8, FW_ROLLBACK_SELECTED
    bne     a6, a8, .Lfbt_clear
.Lfbt_mark_rb:
    l32i    a9, a2, FW_OFF_FLAGS
    movi    a8, 2
    or      a9, a9, a8              /* flag bit1: rolled_back */
    s32i    a9, a2, FW_OFF_FLAGS
.Lfbt_clear:
    movi    a8, FW_NO_TRIAL
    s8i     a8, a2, FW_OFF_TRIAL_SLOT
    movi    a8, 0
    s8i     a8, a2, FW_OFF_BOOTS
.Lfbt_normal:
    movi    a2, 0
    retw.n
    .size mc_fwstate_boot_trial, .-mc_fwstate_boot_trial


/* ============================================================================
 * void mc_fwstate_confirm(FwState *st)
 *   a2 = st (16B FwState)
 *   Confirms running trial firmware as good, ending trial mode.
 * ============================================================================ */
    .align 4
    .global mc_fwstate_confirm
    .type mc_fwstate_confirm, @function
mc_fwstate_confirm:
    entry   sp, 16
    movi    a3, FW_NO_TRIAL
    s8i     a3, a2, FW_OFF_TRIAL_SLOT
    movi    a3, 0
    s8i     a3, a2, FW_OFF_BOOTS
    l32i    a4, a2, FW_OFF_FLAGS
    movi    a3, 1
    or      a4, a4, a3              /* flag bit0: confirmed */
    s32i    a4, a2, FW_OFF_FLAGS
    retw.n
    .size mc_fwstate_confirm, .-mc_fwstate_confirm


/* ============================================================================
 * u32 mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms)
 *   a2 = retry_idx (0, 1, 2, ...), a3 = rtt_ms
 *   Matches crates/meshcore/src/fwshare.rs (issue #40):
 *     base = clamp(rtt_ms + 4000, 8000, 30000)
 *     wait = base; repeat retry_idx times: wait = min(wait * 3 / 2, 60000)
 *   Fast link (rtt <= 4000): 8000 -> 12000 -> 18000 -> 27000 -> 40500 -> 60000 ms
 * ============================================================================ */
    .align 4
    .global mc_fwpull_next_backoff_ms
    .type mc_fwpull_next_backoff_ms, @function
mc_fwpull_next_backoff_ms:
    entry   sp, 16

    movi    a4, 8000                /* ANSWER_WAIT_MS */
    movi    a5, 30000               /* MAX_BASE_WAIT_MS */
    movi    a6, 60000               /* MAX_RETRY_WAIT_MS */
    movi    a7, 26000               /* 30000 - 4000 (overflow-safe cap!) */

    bgeu    a3, a7, .Lbo_base_max
    movi    a8, 4000
    add     a8, a3, a8              /* target = rtt_ms + 4000 */
    bltu    a8, a4, .Lbo_base_min
    mov     a4, a8
    j       .Lbo_loop
.Lbo_base_max:
    mov     a4, a5                  /* base = 30000 */
.Lbo_base_min:
    /* a4 holds clamped base wait (8000..30000) */

.Lbo_loop:
    beqz    a2, .Lbo_done
    bgeu    a4, a6, .Lbo_cap
    addx2   a8, a4, a4              /* 3 * wait */
    srli    a4, a8, 1               /* (3 * wait) / 2 */
    bltu    a4, a6, .Lbo_next
.Lbo_cap:
    mov     a4, a6
    j       .Lbo_done
.Lbo_next:
    addi    a2, a2, -1
    j       .Lbo_loop

.Lbo_done:
    mov     a2, a4
    retw.n
    .size mc_fwpull_next_backoff_ms, .-mc_fwpull_next_backoff_ms


/* ============================================================================
 * .mcrs ELF Metadata Section — exported in every firmware ELF image
 * Non-alloc metadata record (never disturbs ESP32-S3 memory map / esptool).
 * ============================================================================ */
    .section .mcrs, "a", @progbits
    .align 4
    .global mc_mcrs_elf_meta
mc_mcrs_elf_meta:
    .ascii "MCRS"
    .byte MCRS_VERSION              /* 3 */
    .byte MCRS_META_BOARD
    .byte MCRS_META_ROLE
    .byte 0
    .word 0                         /* release counter (0 = local) */
    .word (MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_TIMESYNC | MCRS_CAP_SENSORS | MCRS_CAP_ROOM | MCRS_CAP_PEER_DATA | MCRS_CAP_ACL_PAGES)
    .byte 11                        /* version length */
    .ascii "v1.18.0-asm"
    .byte 0
