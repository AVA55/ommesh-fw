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
#include "ota_consts.inc"

.set OTA_ERR_NO_ROLLBACK_SPACE, 18
.equ OTA_MAX_CHUNKS_BMP,        4096
.equ OTA_MAX_SECTORS_BMP,       512
.equ OTA_DEFAULT_SCRATCH_SZ,    32768

    .section .rodata
    .align 4

.Lota_default_ver:
    .asciz "v1.19.0-asm"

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
    .global g_ota_active_sess
g_ui_ota_state:      .word 0
g_ui_ota_decision:   .word 0
g_ui_ota_done:       .word 0
g_ui_ota_total:      .word 0
g_ui_ota_err:        .word 0
g_ui_ota_prompt_en:  .word 0
g_ui_ota_ver:        .space 32
g_ui_ota_src:        .space 24
    .align 4
g_ota_active_sess:   .word 0

    .text
