/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) OTA Engine, Trial Rollback,
 * Adaptive Pull Backoff & .mcrs ELF Metadata Section
 * Port of C:\projects\meshcore_rust\crates\meshcore\src\{ota.rs, fwstate.rs, fwshare.rs, mcrs.rs}
 * + firmware\fw-core\src\esp_ota_trial.rs
 *
 * Struct OtaTargetVtable (40 bytes, 4-byte aligned):
 *   +0   u32 (*capacity)(void *ctx)
 *   +4   u32 (*erase)(void *ctx, u32 offset, u32 len)                    -> 1=ok, 0=err
 *   +8   u32 (*write)(void *ctx, u32 offset, const u8 *data, u32 len)    -> 1=ok, 0=err
 *   +12  u32 (*read)(void *ctx, u32 offset, u8 *buf, u32 len)            -> 1=ok, 0=err
 *   +16  u32 (*activate_with)(void *ctx, u32 size, u32 allow_no_rollback)-> OTA_ERR_*
 *   +20  u32 (*running_capacity)(void *ctx)                              -> 0 if unreadable
 *   +24  u32 (*read_running)(void *ctx, u32 offset, u8 *buf, u32 len)    -> 1=ok, 0=err
 *   +28  u32 (*get_format)(void *ctx)                                    -> 0=NRF, else ESP chip_id
 *   +32  u32 nrf_load_addr                                               (e.g. 0x26000)
 *   +36  u32 nrf_chip_id                                                 (e.g. 0x52840)
 *
 * Struct OtaSession (4096 bytes, 4-byte aligned):
 *   +0    const OtaTargetVtable *vt
 *   +4    void *ctx
 *   +8    const ReleasePolicy *policy       (NULL = unsigned allowed)
 *   +12   u32   state                       (0=idle, 1=active, 2=committed)
 *   +16   u32   session_gen                 (monotonic session generation, #47)
 *   +20   u32   owner_id                    (active owner gen, #47)
 *   +24   u32   requests
 *   +28   u32   size                        (transferred bytes)
 *   +32   u32   raw_size                    (final image bytes)
 *   +36   u32   chunk_size
 *   +40   u32   total_chunks
 *   +44   u32   received_count
 *   +48   u32   base_offset
 *   +52   u32   base_len
 *   +56   u8    flags                       (bit0=ZLIB, bit1=DELTA, bit2=CRC32)
 *   +57   u8    has_release
 *   +58   u8    board
 *   +59   u8    role
 *   +60   u32   counter
 *   +64   u8[32] expected_sha256
 *   +96   u8[32] base_sha256
 *   +128  ReleaseManifest accepted_manifest (96B)
 *   +224  u16   env_len
 *   +226  u16   env_total
 *   +228  u32   scratch_cap                 (optional external scratch; 0 -> static 16KB .bss)
 *   +232  u8   *scratch_buf
 *   +240  u8[1024] env_buf
 *   +1264 u8[2048] rx_bitmap                (up to 16,384 chunks)
 *   +3312 u8[128]  erased_bitmap            (up to 1,024 sectors)
 *
 * Struct FwState (16 bytes, 4-byte aligned):
 *   +0   u8  trial_active                   (0=normal, 1=trial, 2=rollback_triggered)
 *   +1   u8  slot
 *   +2   u8  prev_slot
 *   +3   u8  boots                          (0..3 unconfirmed trial boots)
 *   +4   u32 skip_counter
 *   +8   u32 flags
 *   +12  u32 reserved
 *
 * Exported functions:
 *   void mc_ota_init(OtaSession *s, const OtaTargetVtable *vt, void *ctx)
 *   u32  mc_ota_claim_owner(OtaSession *s)
 *   u32  mc_ota_owns_session(const OtaSession *s, u32 expected_gen)
 *   u32  mc_ota_handle_req(OtaSession *s, u8 req_type, const u8 *in, u32 in_len,
 *                          u8 *out, u32 out_cap)
 *   u32  mc_fwstate_boot_trial(FwState *st)
 *   void mc_fwstate_confirm(FwState *st)
 *   u32  mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms)
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

    /* OtaTargetVtable offsets */
#include "ota_consts.inc"
    .equ VT_ACTIVATE_WITH,      16
    .equ VT_RUNNING_CAP,        20
    .equ VT_READ_RUNNING,       24
    .equ VT_GET_FORMAT,         28
    .equ VT_NRF_LOAD,           32
    .equ VT_NRF_CHIP,           36

    /* OtaSession offsets */
    .equ OS_VT,                 0
    .equ OS_CTX,                4
    .equ OS_POLICY,             8
    .equ OS_STATE,              12
    .equ OS_SESSION_GEN,        16
    .equ OS_OWNER_ID,           20
    .equ OS_REQUESTS,           24
    .equ OS_SIZE,               28
    .equ OS_RAW_SIZE,           32
    .equ OS_CHUNK_SIZE,         36
    .equ OS_TOTAL_CHUNKS,       40
    .equ OS_RECEIVED_CNT,       44
    .equ OS_BASE_OFFSET,        48
    .equ OS_BASE_LEN,           52
    .equ OS_FLAGS,              56
    .equ OS_HAS_RELEASE,        57
    .equ OS_BOARD,              58
    .equ OS_ROLE,               59
    .equ OS_COUNTER,            60
    .equ OS_EXP_SHA256,         64
    .equ OS_BASE_SHA256,        96
    .equ OS_MANIFEST,           128
    .equ OS_ENV_LEN,            224
    .equ OS_ENV_TOTAL,          226
    .equ OS_SCRATCH_CAP,        228
    .equ OS_SCRATCH_BUF,        232
    .equ OS_ENV_BUF,            240
    .equ OS_RX_BITMAP,          1264
    .equ OS_ERASED_BITMAP,      3312
    .equ OS_STRUCT_SIZE,        4096

    .equ OTA_MAX_CHUNKS,        16384
    .set OTA_ERR_NO_ROLLBACK_SPACE, 18

    /* ReleaseManifest offsets (must match release.S) */

    /* ReleasePolicy offsets (must match release.S) */
    .equ RP_OFF_ROOTS_CNT,      4
    .equ RP_OFF_OWNERS_CNT,     12

    /* FwState offsets */
    .equ FW_TRIAL_ACTIVE,       0
    .equ FW_SLOT,               1
    .equ FW_PREV_SLOT,          2
    .equ FW_BOOTS,              3
    .equ FW_SKIP_COUNTER,       4
    .equ FW_FLAGS,              8

/* ============================================================================
 * .section .mcrs — ELF Metadata Record (exported in every firmware image!)
 * Non-allocatable ELF section so it survives --gc-sections and never conflicts
 * with board linker PHDRS, plus a runtime-readable copy in .rodata.mcrs_meta.
 * ============================================================================ */
#if defined(TARGET_BOARD_PROMICRO)
  #define MCRS_META_BOARD   MCRS_BOARD_PROMICRO
  #define MCRS_META_HW_CAPS (MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_ADC_MULT | MCRS_CAP_SENSORS)
#elif defined(TARGET_BOARD_T_ECHO)
  #define MCRS_META_BOARD   MCRS_BOARD_T_ECHO
  #define MCRS_META_HW_CAPS (MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_GPS | MCRS_CAP_ADC_MULT | MCRS_CAP_SENSORS)
#elif defined(TARGET_BOARD_T114)
  #define MCRS_META_BOARD   MCRS_BOARD_HELTEC_T114
  #define MCRS_META_HW_CAPS (MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_GPS | MCRS_CAP_ADC_MULT | MCRS_CAP_SENSORS)
#elif defined(TARGET_BOARD_T096)
  #define MCRS_META_BOARD   MCRS_BOARD_HELTEC_T096
  #define MCRS_META_HW_CAPS (MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_FEM_LNA | MCRS_CAP_ADC_MULT | MCRS_CAP_SENSORS)
#elif defined(TARGET_BOARD_MESH_POCKET)
  #define MCRS_META_BOARD   MCRS_BOARD_HELTEC_MESH_POCKET
  #define MCRS_META_HW_CAPS (MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_ADC_MULT | MCRS_CAP_SENSORS)
#else
  #define MCRS_META_BOARD   MCRS_BOARD_PROMICRO
  #define MCRS_META_HW_CAPS (MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_ADC_MULT | MCRS_CAP_SENSORS)
#endif

#if defined(ROLE_COMPANION)
  #define MCRS_META_ROLE      MCRS_ROLE_COMPANION
  #define MCRS_META_ROLE_CAPS (MCRS_CAP_TIMESYNC | MCRS_CAP_PEER_DATA | MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_POWERSAVING)
#elif defined(ROLE_REPEATER)
  #define MCRS_META_ROLE      MCRS_ROLE_REPEATER
  #define MCRS_META_ROLE_CAPS (MCRS_CAP_TIMESYNC | MCRS_CAP_ACL_PAGES | MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_POWERSAVING | MCRS_CAP_BLE_OTA)
#else
  #define MCRS_META_ROLE      MCRS_ROLE_REPEATER
  #define MCRS_META_ROLE_CAPS (MCRS_CAP_TIMESYNC | MCRS_CAP_ACL_PAGES | MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_POWERSAVING | MCRS_CAP_BLE_OTA)
#endif

    .section .mcrs, "a", %progbits
    .balign 4
    .global mc_mcrs_elf_meta
mc_mcrs_elf_meta:
    .ascii "MCRS"
    .byte MCRS_VERSION
    .byte MCRS_META_BOARD
    .byte MCRS_META_ROLE
    .byte 0
    .word 0                         /* release counter */
    .word (MCRS_META_HW_CAPS | MCRS_META_ROLE_CAPS)
    .byte 11
    .ascii "ommesh-fw 1"
    .byte 0

    .section .rodata.ota_consts, "a", %progbits
    .balign 4
    .global mc_mcrs_meta
mc_mcrs_meta:
    .ascii "MCRS"
    .byte MCRS_VERSION
    .byte MCRS_META_BOARD
    .byte MCRS_META_ROLE
    .byte 0
    .word 0
    .word (MCRS_META_HW_CAPS | MCRS_META_ROLE_CAPS)
    .byte 11
.Lota_ver_str:
    .asciz "ommesh-fw 1"
    .equ OTA_VER_STR_LEN, 12                    /* "ommesh-fw 1\0" */

    .balign 4
.Lnrf_trailer_magic:
    .ascii "MCRS-NRF"
.Lota_bs40_magic:
    .ascii "BSDIFF40"

/* Shared 32 KiB sliding ring buffer for streaming zlib / zlib+bsdiff OTA */
    .section .bss.ota_work, "aw", %nobits
    .weak g_nrf_sim_flash_ptr
    .balign 4
    .equ OTA_WORK_CAP, 32768
.Lota_work_buf:
    .space OTA_WORK_CAP

/* Shared OLED/E-Ink OTA UI Prompt & Live Progress Globals */
    .section .bss.ota_ui, "aw", %nobits
    .balign 4
    .global g_ui_ota_state
g_ui_ota_state:     .word 0
    .global g_ui_ota_decision
g_ui_ota_decision:  .word 0
    .global g_ui_ota_done
g_ui_ota_done:      .word 0
    .global g_ui_ota_total
g_ui_ota_total:     .word 0
    .global g_ui_ota_err
g_ui_ota_err:       .word 0
    .global g_ui_ota_prompt_en
g_ui_ota_prompt_en: .word 0
    .global g_ui_ota_ver
g_ui_ota_ver:       .space 32
    .global g_ui_ota_src
g_ui_ota_src:       .space 24
    .balign 4
    .global g_ota_active_sess
g_ota_active_sess:  .word 0
