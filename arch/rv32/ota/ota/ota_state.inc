/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * OTA Session Engine, ESP32-C6 / nRF52 Image Verification, Trial-Boot Rollback
 * FSM (#29), Adaptive LoRa Pull Backoff (#40), and .mcrs Metadata Record
 *
 * Port of C:\projects\meshcore_rust\crates\meshcore\src\{ota.rs, fwstate.rs,
 * fwshare.rs, mcrs.rs} and firmware\fw-core\src\esp_ota_trial.rs.
 *
 * Exports:
 *   mc_ota_init(OtaSession *s, const OtaTargetVtable *vt, void *ctx)
 *   mc_ota_handle_req(OtaSession *s, u8 req_type, const u8 *in, u32 in_len,
 *                     u8 *out, u32 out_cap) -> u32 out_len
 *   mc_fwstate_boot_trial(FwState *st) -> u32 action
 *       (0=normal/settled, 1=trial_ok, 2=rollback_triggered)
 *   mc_fwstate_confirm(FwState *st)
 *   mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms) -> u32 ms
 *   mc_mcrs_meta (in .section .mcrs)
 *
 * Struct OtaTargetVtable (40 bytes):
 *   +0   u32 (*capacity)(void *ctx)
 *   +4   u32 (*erase)(void *ctx, u32 offset, u32 len)          (1=ok, 0=err)
 *   +8   u32 (*write)(void *ctx, u32 offset, const u8 *d, u32) (1=ok, 0=err)
 *   +12  u32 (*read)(void *ctx, u32 offset, u8 *buf, u32 len)  (1=ok, 0=err)
 *   +16  u32 (*activate)(void *ctx, u32 size, u32 allow_no_rb) -> ota_err
 *   +20  u32 (*running_capacity)(void *ctx)
 *   +24  u32 (*read_running)(void *ctx, u32 off, u8 *buf, u32) (1=ok, 0=err)
 *   +28  u32 format_type  (0=ESP, 1=NRF)
 *   +32  u32 chip_id      (0x000D=ESP32-C6, 0x0009=ESP32-S3, 0x52840=nRF52840)
 *   +36  u32 load_addr    (0x26000 for nRF52840)
 *
 * Struct OtaSession (1872 bytes, 16-byte aligned):
 *   +0    vt                 (ptr)
 *   +4    ctx                (ptr)
 *   +8    active             (u32)
 *   +12   committed          (u32)
 *   +16   session_gen        (u32, monotonic session ownership ID #47)
 *   +20   owner_gen          (u32, saved session owner ID #47)
 *   +24   requests           (u32)
 *   +28   size               (u32, transfer size)
 *   +32   raw_size           (u32, final image size)
 *   +36   chunk_size         (u32)
 *   +40   total_chunks       (u32)
 *   +44   received_count     (u32)
 *   +48   base_offset        (u32)
 *   +52   base_len           (u32)
 *   +56   flags              (u32: bit0=ZLIB, bit1=DELTA, bit2=CRC32, bit16=staged_ready)
 *   +60   has_sha256         (u32)
 *   +64   expected_sha256    (32B)
 *   +96   base_sha256        (32B)
 *   +128  policy             (ReleasePolicy, 24B)
 *   +152  has_release        (u32)
 *   +156  release            (ReleaseManifest, 84B)
 *   +240  env_len            (u32)
 *   +244  env_total          (u32)
 *   +248  env_buf            (1024B)
 *   +1272 received_bmp       (512B = 4096 chunks)
 *   +1784 erased_bmp         (64B  = 512 sectors)
 *   +1848 scratch_buf        (ptr)
 *   +1852 scratch_cap        (u32)
 *   +1856 fw_version         (ptr)
 *
 * Struct FwState (16 bytes):
 *   +0  u8  trial_slot       (0xFF=NO_TRIAL, 0/1=slot)
 *   +1  u8  prev_slot
 *   +2  u8  boots            (0..3, 0xFF=ROLLBACK_PENDING, 0xFE=ROLLBACK_SELECTED)
 *   +3  u8  booted_slot
 *   +4  u32 skip_counter
 *   +8  u32 write_locked
 *   +12 u32 last_outcome     (0=Normal,1=Trial,2=Rollback,3=Fallback,4=RolledBack,5=RollbackRejected)
 * ============================================================================ */

    .include "meshcore_consts.inc"

    /* Vtable offsets */
#include "ota_consts.inc"
    .equ VT_ACTIVATE,       16
    .equ VT_RUN_CAP,        20
    .equ VT_READ_RUN,       24
    .equ VT_FORMAT,         28
    .equ VT_CHIP_ID,        32
    .equ VT_LOAD_ADDR,      36

    /* OtaSession offsets */
    .equ OTA_VT,            0
    .equ OTA_CTX,           4
    .equ OTA_ACTIVE,        8
    .equ OTA_COMMITTED,     12
    .equ OTA_SESSION_GEN,   16
    .equ OTA_OWNER_GEN,     20
    .equ OTA_REQUESTS,      24
    .equ OTA_SIZE,          28
    .equ OTA_RAW_SIZE,      32
    .equ OTA_CHUNK_SIZE,    36
    .equ OTA_TOTAL_CHUNKS,  40
    .equ OTA_RECV_COUNT,    44
    .equ OTA_BASE_OFF,      48
    .equ OTA_BASE_LEN,      52
    .equ OTA_FLAGS,         56
    .equ OTA_HAS_SHA,       60
    .equ OTA_EXP_SHA,       64
    .equ OTA_BASE_SHA,      96
    .equ OTA_POLICY,        128
    .equ OTA_POL_ROOTS,     128
    .equ OTA_POL_NROOTS,    132
    .equ OTA_POL_OWNERS,    136
    .equ OTA_POL_NOWNERS,   140
    .equ OTA_POL_BOARD,     144
    .equ OTA_POL_ROLE,      145
    .equ OTA_POL_MINCTR,    148
    .equ OTA_HAS_RELEASE,   152
    .equ OTA_RELEASE,       156
    .equ OTA_REL_IMGLEN,    (156 + 8)
    .equ OTA_REL_SHA,       (156 + 16)
    .equ OTA_REL_WIRELEN,   (156 + 80)
    .equ OTA_ENV_LEN,       240
    .equ OTA_ENV_TOTAL,     244
    .equ OTA_ENV_BUF,       248
    .equ OTA_RECV_BMP,      1272
    .equ OTA_ERASED_BMP,    1784
    .equ OTA_SCRATCH_BUF,   1848
    .equ OTA_SCRATCH_CAP,   1852
    .equ OTA_FW_VERSION,    1856
    .equ OTA_STRUCT_SIZE,   1872

    .equ OTA_MAX_CHUNKS,    4096
    .equ OTA_MAX_SECTORS,   512
    .set OTA_ERR_NO_ROLLBACK_SPACE, 18
    .equ OTA_FLAG_STAGED_OK, (1 << 16)
    .equ OTA_DEFAULT_SCRATCH_SZ, 32768

    /* FwState offsets */
    .equ FWS_TRIAL_SLOT,    0
    .equ FWS_PREV_SLOT,     1
    .equ FWS_BOOTS,         2
    .equ FWS_BOOTED_SLOT,   3
    .equ FWS_SKIP_CTR,      4
    .equ FWS_WRITE_LOCKED,  8
    .equ FWS_LAST_OUTCOME,  12

    .equ FWS_NO_TRIAL,          0xFF
    .equ FWS_ROLLBACK_PENDING,  0xFF
    .equ FWS_ROLLBACK_SELECTED, 0xFE
    .equ FWS_MAX_TRIAL_BOOTS,   3

/* ============================================================================
 * .mcrs ELF Metadata Record (exported in every firmware image)
 * ============================================================================ */
    /* "R" = SHF_GNU_RETAIN: survives ld.lld --gc-sections in board images */
    .section .mcrs, "aR", @progbits
    .balign 4
    .globl mc_mcrs_meta
    .type mc_mcrs_meta, @object
mc_mcrs_meta:
    .ascii "MCRS"
    .byte MCRS_VERSION
    .byte MCRS_BOARD_XIAO_C6
#ifdef ROLE_COMPANION
    .byte MCRS_ROLE_COMPANION
#else
    .byte MCRS_ROLE_REPEATER
#endif
    .byte 0                     /* reserved */
    .word 0                     /* release counter (0 = local) */
#ifdef ROLE_COMPANION
    .word (MCRS_CAP_LED | MCRS_CAP_WIFI | MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_TIMESYNC | MCRS_CAP_SENSORS | MCRS_CAP_POWERSAVING | MCRS_CAP_PEER_DATA)
#else
    .word (MCRS_CAP_LED | MCRS_CAP_WIFI | MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_TIMESYNC | MCRS_CAP_SENSORS | MCRS_CAP_BLE_OTA | MCRS_CAP_WIFI_OTA | MCRS_CAP_POWERSAVING | MCRS_CAP_MQTT | MCRS_CAP_ACL_PAGES)
#endif
    .byte 11
    .ascii "ommesh-fw 1"
    .byte 0
    .balign 4
    .size mc_mcrs_meta, .-mc_mcrs_meta

    .section .rodata.ota, "a", @progbits
    .balign 4
ota_default_fw_ver:
    .asciz "ommesh-fw 1"
nrf_trailer_magic:
    .ascii "MCRS-NRF"

    .section .bss.ota_scratch, "aw", @nobits
    .balign 16
ota_default_scratch:
    .space OTA_DEFAULT_SCRATCH_SZ

    .balign 4
    .globl g_ui_ota_state
g_ui_ota_state:     .word 0
    .globl g_ui_ota_decision
g_ui_ota_decision:  .word 0
    .globl g_ui_ota_done
g_ui_ota_done:      .word 0
    .globl g_ui_ota_total
g_ui_ota_total:     .word 0
    .globl g_ui_ota_err
g_ui_ota_err:       .word 0
    .globl g_ui_ota_prompt_en
g_ui_ota_prompt_en: .word 0
    .globl g_ui_ota_ver
g_ui_ota_ver:       .space 32
    .globl g_ui_ota_src
g_ui_ota_src:       .space 24
    .balign 4
    .globl g_ota_active_sess
g_ota_active_sess:  .word 0

/* ============================================================================
 * mc_ota_init(OtaSession *s, const OtaTargetVtable *vt, void *ctx)
 * ============================================================================ */
    .section .text.mc_ota_init, "ax", @progbits
    .balign 4
    .globl mc_ota_init
    .type mc_ota_init, @function
mc_ota_init:
    mv   t0, a0
    li   t1, OTA_STRUCT_SIZE
    add  t1, a0, t1
.Loi_zero:
    sw   zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, .Loi_zero

    sw   a1, OTA_VT(a0)
    sw   a2, OTA_CTX(a0)

    li   t0, MCRS_BOARD_XIAO_C6
    sb   t0, OTA_POL_BOARD(a0)
#ifdef ROLE_COMPANION
    li   t0, MCRS_ROLE_COMPANION
#else
    li   t0, MCRS_ROLE_REPEATER
#endif
    sb   t0, OTA_POL_ROLE(a0)

    la   t0, ota_default_scratch
    sw   t0, OTA_SCRATCH_BUF(a0)
    li   t0, OTA_DEFAULT_SCRATCH_SZ
    sw   t0, OTA_SCRATCH_CAP(a0)

    la   t0, ota_default_fw_ver
    sw   t0, OTA_FW_VERSION(a0)

    la   t0, g_ui_ota_state;    sw zero, 0(t0)
    la   t0, g_ui_ota_decision; sw zero, 0(t0)
    la   t0, g_ui_ota_done;     sw zero, 0(t0)
    la   t0, g_ui_ota_total;    sw zero, 0(t0)
    la   t0, g_ui_ota_err;      sw zero, 0(t0)
    la   t0, g_ui_ota_ver;      sb zero, 0(t0)
    la   t0, g_ota_active_sess; sw a0, 0(t0)
    ret
    .size mc_ota_init, .-mc_ota_init

/* u32 mc_ota_dispatch_active(u8 req_type, const u8 *in, u32 in_len, u8 *out, u32 out_cap) */
    .section .text.mc_ota_dispatch_active, "ax", @progbits
    .balign 4
    .globl mc_ota_dispatch_active
    .type mc_ota_dispatch_active, @function
mc_ota_dispatch_active:
    la   t0, g_ota_active_sess
    lw   t0, 0(t0)
    beqz t0, 1f
    mv   a5, a4
    mv   a4, a3
    mv   a3, a2
    mv   a2, a1
    mv   a1, a0
    mv   a0, t0
    tail mc_ota_handle_req
1:  li   a0, 0
    ret
    .size mc_ota_dispatch_active, .-mc_ota_dispatch_active
