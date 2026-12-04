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
    .equ VT_CAPACITY,       0
    .equ VT_ERASE,          4
    .equ VT_WRITE,          8
    .equ VT_READ,           12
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
    .equ OTA_ERR_NOT_OWNER, 15
    .equ OTA_ERR_NO_ROOT,   16
    .equ OTA_ERR_INSTALLED, 17
    .set OTA_ERR_NO_ROLLBACK_SPACE, 18
    .equ OTA_FLAG_STAGED_OK, (1 << 16)
    .equ OTA_DEFAULT_SCRATCH_SZ, 65536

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
    .word (MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_LED | MCRS_CAP_TIMESYNC | MCRS_CAP_PEER_DATA | MCRS_CAP_ACL_PAGES)
    .byte 11
    .ascii "v1.18.0-asm"
    .byte 0
    .balign 4
    .size mc_mcrs_meta, .-mc_mcrs_meta

    .section .rodata.ota, "a", @progbits
    .balign 4
ota_default_fw_ver:
    .asciz "v1.18.0-asm"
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
    ret
    .size mc_ota_init, .-mc_ota_init

/* ============================================================================
 * mc_ota_handle_req(OtaSession *s, u8 req_type, const u8 *in, u32 in_len,
 *                   u8 *out, u32 out_cap) -> u32 out_len
 *   a0 = s, a1 = req_type, a2 = in, a3 = in_len, a4 = out, a5 = out_cap
 *
 * Note: `in` is the request body AFTER `req_type`.
 * ============================================================================ */
    .section .text.mc_ota_handle_req, "ax", @progbits
    .balign 4
    .globl mc_ota_handle_req
    .type mc_ota_handle_req, @function
mc_ota_handle_req:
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
    sw   s9, 40(sp)
    sw   s10, 44(sp)
    sw   s11, 48(sp)

    mv   s0, a0                 /* s */
    andi s1, a1, 0xFF           /* req_type */
    mv   s2, a2                 /* in */
    mv   s3, a3                 /* in_len */
    mv   s4, a4                 /* out */
    mv   s5, a5                 /* out_cap */

    /* Increment requests counter */
    lw   t0, OTA_REQUESTS(s0)
    addi t0, t0, 1
    sw   t0, OTA_REQUESTS(s0)

    /* If committed, lock out MANIFEST / BEGIN / COMMIT / DATA until reboot */
    lw   t0, OTA_COMMITTED(s0)
    beqz t0, .Lreq_dispatch

    li   t1, REQ_TYPE_OTA_MANIFEST
    beq  s1, t1, .Lreq_installed_3
    li   t1, REQ_TYPE_OTA_BEGIN
    beq  s1, t1, .Lreq_installed_3
    li   t1, REQ_TYPE_OTA_COMMIT
    beq  s1, t1, .Lreq_installed_1
    li   t1, REQ_TYPE_OTA_DATA
    beq  s1, t1, .Lreq_ret_zero
    j    .Lreq_dispatch

.Lreq_installed_3:
    li   a0, OTA_ERR_INSTALLED
    li   a1, 0
    jal  ra, .Lout_status_u16
    j    .Lreq_ret

.Lreq_installed_1:
    li   a0, OTA_ERR_INSTALLED
    jal  ra, .Lout_status_1
    j    .Lreq_ret

.Lreq_dispatch:
    li   t0, REQ_TYPE_OTA_BEGIN
    beq  s1, t0, .Lhandle_begin
    li   t0, REQ_TYPE_OTA_DATA
    beq  s1, t0, .Lhandle_data
    li   t0, REQ_TYPE_OTA_STATUS
    beq  s1, t0, .Lhandle_status
    li   t0, REQ_TYPE_OTA_COMMIT
    beq  s1, t0, .Lhandle_commit
    li   t0, REQ_TYPE_OTA_ABORT
    beq  s1, t0, .Lhandle_abort
    li   t0, REQ_TYPE_OTA_INFO
    beq  s1, t0, .Lhandle_info
    li   t0, REQ_TYPE_OTA_MANIFEST
    beq  s1, t0, .Lhandle_manifest
    j    .Lreq_ret_zero

/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_ABORT (0xF4) -> [0]
 * ---------------------------------------------------------------------------- */
.Lhandle_abort:
    sw   zero, OTA_ACTIVE(s0)
    lw   t0, OTA_SESSION_GEN(s0)
    addi t0, t0, 1
    sw   t0, OTA_SESSION_GEN(s0)
    sw   zero, OTA_ENV_LEN(s0)
    sw   zero, OTA_HAS_RELEASE(s0)
    la   t0, g_ui_ota_state;    sw zero, 0(t0)
    la   t0, g_ui_ota_decision; sw zero, 0(t0)
    la   t0, g_ui_ota_done;     sw zero, 0(t0)
    la   t0, g_ui_ota_total;    sw zero, 0(t0)
    la   t0, g_ui_ota_err;      sw zero, 0(t0)
    li   a0, OTA_ERR_OK
    jal  ra, .Lout_status_1
    j    .Lreq_ret

/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_MANIFEST (0xF6)
 *   in:  [offset u16][total u16][len u8][piece]
 *   out: [status][received u16]
 * ---------------------------------------------------------------------------- */
.Lhandle_manifest:
    li   t0, 5
    bltu s3, t0, .Lman_bad_params

    /* offset (u16 LE at +0), total (u16 LE at +2), len (u8 at +4) */
    lbu  t0, 0(s2)
    lbu  t1, 1(s2)
    slli t1, t1, 8
    or   s6, t0, t1             /* s6 = offset */

    lbu  t0, 2(s2)
    lbu  t1, 3(s2)
    slli t1, t1, 8
    or   s7, t0, t1             /* s7 = total */

    lbu  s8, 4(s2)              /* s8 = piece_len */

    /* If offset == 0, reset envelope accumulator and accepted release */
    bnez s6, 1f
    sw   zero, OTA_ENV_LEN(s0)
    sw   zero, OTA_HAS_RELEASE(s0)
1:
    /* Append piece if valid and contiguous */
    beqz s7, .Lman_bad_params
    li   t0, OTA_MAX_ENVELOPE
    bgtu s7, t0, .Lman_bad_params

    addi t1, s8, 5
    bgtu t1, s3, .Lman_check    /* short frame: ignore piece */
    lw   t2, OTA_ENV_LEN(s0)
    bne  s6, t2, .Lman_check    /* non-contiguous or duplicate: ignore */
    add  t3, s6, s8
    bgtu t3, s7, .Lman_check    /* exceeds total: ignore */

    /* Copy piece to s->env_buf + offset */
    beqz s8, .Lman_check
    addi t0, s0, OTA_ENV_BUF
    add  t0, t0, s6             /* dst */
    addi t1, s2, 5              /* src */
    mv   t4, s8
2:
    lbu  t5, 0(t1)
    sb   t5, 0(t0)
    addi t1, t1, 1
    addi t0, t0, 1
    addi t4, t4, -1
    bnez t4, 2b
    sw   t3, OTA_ENV_LEN(s0)

.Lman_check:
    lw   s9, OTA_ENV_LEN(s0)
    bltu s9, s7, .Lman_ok       /* still receiving pieces */

    /* Whole envelope received: verify! */
    lw   t0, OTA_POL_NROOTS(s0)
    beqz t0, .Lman_unsigned_parse

    /* Roots pinned: full Ed25519 + policy verification */
    addi a0, s0, OTA_ENV_BUF
    mv   a1, s9
    addi a2, s0, OTA_POLICY
    addi a3, s0, OTA_RELEASE
    call mc_release_verify_envelope
    bnez a0, .Lman_err_ui
    li   t0, 1
    sw   t0, OTA_HAS_RELEASE(s0)
    j    .Lman_ver_ui

.Lman_unsigned_parse:
    /* No roots pinned: still verify envelope framing is structurally valid */
    addi a0, s0, OTA_ENV_BUF
    mv   a1, s9
    addi a2, s0, OTA_RELEASE
    call mc_release_parse_manifest
    beqz a0, .Lman_bad_env
    lw   t0, OTA_REL_WIRELEN(s0)
    bgeu t0, s9, .Lman_bad_env
    addi t1, s0, OTA_ENV_BUF
    add  t1, t1, t0
    lbu  t2, 0(t1)              /* n_sigs */
    li   t3, MCFW_MAX_SIGNATURES
    bgtu t2, t3, .Lman_bad_env
    li   t3, 96
    mul  t2, t2, t3
    addi t2, t2, 1
    add  t2, t2, t0
    bne  t2, s9, .Lman_bad_env

.Lman_ver_ui:
    /* Copy release.version (s0 + 156 + 48) -> g_ui_ota_ver[0..31], set PROMPT if enabled */
    addi t0, s0, (OTA_RELEASE + 48)
    la   t1, g_ui_ota_ver
    li   t2, 0
    li   t3, 31
1:  bgeu t2, t3, 2f
    add  t4, t0, t2; lbu t4, 0(t4)
    add  t5, t1, t2; sb  t4, 0(t5)
    addi t2, t2, 1
    bnez t4, 1b
2:  sb   zero, 31(t1)
    lw   t0, (OTA_RELEASE + 8)(s0)
    la   t1, g_ui_ota_total; sw t0, 0(t1)
    la   t1, g_ui_ota_done;  sw zero, 0(t1)
    la   t1, g_ui_ota_prompt_en; lw t0, 0(t1)
    beqz t0, .Lman_ok
    la   t1, g_ui_ota_decision; sw zero, 0(t1)
    la   t1, g_ui_ota_state; li t0, OTA_UI_PROMPT; sw t0, 0(t1)
    j    .Lman_ok

.Lman_bad_env:
    li   a0, OTA_ERR_BAD_MANIFEST
.Lman_err_ui:
    la   t0, g_ui_ota_err;   sw a0, 0(t0)
    la   t0, g_ui_ota_state; li t1, OTA_UI_ERROR; sw t1, 0(t0)
    j    .Lman_reply

.Lman_bad_params:
    li   a0, OTA_ERR_BAD_PARAMS
    lw   a1, OTA_ENV_LEN(s0)
    jal  ra, .Lout_status_u16
    j    .Lreq_ret

.Lman_ok:
    li   a0, OTA_ERR_OK
.Lman_reply:
    lw   a1, OTA_ENV_LEN(s0)
    jal  ra, .Lout_status_u16
    j    .Lreq_ret

/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_BEGIN (0xF0)
 *   in:  [size u32][sha256 32][chunk_size u16]
 *        (+ [flags u8][raw_size u32] + [base_len u32][base_sha256 32])
 *   out: [status][total_chunks u16]
 * ---------------------------------------------------------------------------- */
.Lhandle_begin:
    /* Close any existing session and bump session_gen (#47) */
    sw   zero, OTA_ACTIVE(s0)
    lw   t0, OTA_SESSION_GEN(s0)
    addi t0, t0, 1
    sw   t0, OTA_SESSION_GEN(s0)

    li   t0, 38
    bltu s3, t0, .Lbeg_bad_params

    /* size (u32 LE at +0) */
    mv   a0, s2
    jal  ra, .Lota_load_u32
    mv   s6, a0                 /* s6 = size */

    /* Interactive UI confirmation check (when g_ui_ota_prompt_en != 0 or decision == REJECT) */
    la   t0, g_ui_ota_decision; lw t1, 0(t0)
    li   t2, OTA_DECISION_REJECT
    bne  t1, t2, .Lbeg_chk_prompt
    sw   zero, 0(t0)
    la   t0, g_ui_ota_state; sw zero, 0(t0)
    li   a0, OTA_ERR_NO_SESSION
    j    .Lbeg_err_no_ui
.Lbeg_chk_prompt:
    li   t2, OTA_DECISION_ACCEPT
    beq  t1, t2, .Lbeg_proceed
    la   t0, g_ui_ota_prompt_en; lw t0, 0(t0)
    beqz t0, .Lbeg_proceed
    la   t0, g_ui_ota_total; sw s6, 0(t0)
    la   t0, g_ui_ota_done;  sw zero, 0(t0)
    la   t0, g_ui_ota_state; li t2, OTA_UI_PROMPT; sw t2, 0(t0)
    li   a0, OTA_ERR_NO_SESSION
    j    .Lbeg_err_no_ui
.Lbeg_proceed:

    /* chunk_size (u16 LE at +36) */
    lbu  t0, 36(s2)
    lbu  t1, 37(s2)
    slli t1, t1, 8
    or   s7, t0, t1             /* s7 = chunk_size */

    /* Optional flags (+38), raw_size (+39..+42), base_len (+43..+46) */
    li   s8, 0                  /* flags */
    mv   s9, s6                 /* raw_size = size by default */
    li   s10, 0                 /* base_len */

    li   t0, 39
    bltu s3, t0, 1f
    lbu  s8, 38(s2)             /* flags */
1:
    andi t0, s8, OTA_FLAG_ZLIB
    beqz t0, 2f
    li   t1, 43
    bltu s3, t1, .Lbeg_bad_params
    addi a0, s2, 39
    jal  ra, .Lota_load_u32
    mv   s9, a0                 /* raw_size */
2:
    andi t0, s8, (OTA_FLAG_ZLIB | OTA_FLAG_DELTA)
    li   t1, (OTA_FLAG_ZLIB | OTA_FLAG_DELTA)
    bne  t0, t1, 3f
    li   t1, 79
    bltu s3, t1, .Lbeg_bad_params
    addi a0, s2, 43
    jal  ra, .Lota_load_u32
    mv   s10, a0                /* base_len */
3:
    /* Check signed release policy if roots pinned */
    lw   t0, OTA_POL_NROOTS(s0)
    beqz t0, .Lbeg_rel_ok
    lw   t1, OTA_HAS_RELEASE(s0)
    beqz t1, .Lbeg_unsigned
    lw   t1, OTA_REL_IMGLEN(s0)
    bne  t1, s9, .Lbeg_hash_mm
    addi a0, s0, OTA_REL_SHA
    addi a1, s2, 4              /* sha256 in BEGIN */
    li   a2, 32
    jal  ra, .Lota_memeq
    beqz a0, .Lbeg_hash_mm
.Lbeg_rel_ok:

    /* Check target vtable */
    lw   t0, OTA_VT(s0)
    beqz t0, .Lbeg_no_target

    /* Validate size, raw_size, chunk_size */
    beqz s6, .Lbeg_bad_params
    li   t0, 64
    bleu s9, t0, .Lbeg_bad_params /* image_len must be > 64 */
    beqz s7, .Lbeg_bad_params
    andi t0, s7, 3
    bnez t0, .Lbeg_bad_params   /* chunk_size must be multiple of 4 */

    /* total_chunks = ceil(size / chunk_size) */
    addi t0, s6, -1
    divu t0, t0, s7
    addi s11, t0, 1             /* s11 = total_chunks */
    li   t0, OTA_MAX_CHUNKS
    bgtu s11, t0, .Lbeg_bad_params

    /* Query target capacity */
    lw   t0, OTA_VT(s0)
    lw   t1, VT_CAPACITY(t0)
    lw   a0, OTA_CTX(s0)
    jalr ra, t1, 0
    mv   t6, a0                 /* t6 = cap (save on stack 52(sp)) */
    sw   t6, 52(sp)

    /* Determine mode & base_offset */
    andi t0, s8, OTA_FLAG_ZLIB
    beqz t0, .Lbeg_raw_mode

    /* ZLIB or DELTA: if DELTA, verify running base_len & base_sha256 */
    andi t0, s8, OTA_FLAG_DELTA
    beqz t0, .Lbeg_zlib_space

    beqz s10, .Lbeg_base_mm
    lw   t0, OTA_VT(s0)
    lw   t1, VT_RUN_CAP(t0)
    beqz t1, .Lbeg_base_mm
    lw   a0, OTA_CTX(s0)
    jalr ra, t1, 0              /* running_capacity */
    bgtu s10, a0, .Lbeg_base_mm

    /* Hash running[0..base_len] and compare to in[47..79] */
    mv   a0, s0
    mv   a1, s10
    addi a2, s2, 47             /* expected base_sha256 */
    call ota_check_running_sha256
    beqz a0, .Lbeg_base_mm

.Lbeg_zlib_space:
    /* sector_align(size) + sector_align(raw_size) <= cap */
    li   t5, 4095
    li   t2, -4096
    add  t0, s6, t5
    and  t0, t0, t2             /* sa_size */
    add  t1, s9, t5
    and  t1, t1, t2             /* sa_raw */
    lw   t3, 52(sp)             /* cap */
    bgtu t0, t3, .Lbeg_too_large
    sub  t4, t3, t0
    bgtu t1, t4, .Lbeg_too_large
    /* base_offset = (cap & ~4095) - sa_size */
    and  t3, t3, t2
    sub  t3, t3, t0
    sw   t3, OTA_BASE_OFF(s0)
    j    .Lbeg_commit_state

.Lbeg_raw_mode:
    lw   t3, 52(sp)             /* cap */
    bgtu s6, t3, .Lbeg_too_large
    sw   zero, OTA_BASE_OFF(s0)

.Lbeg_commit_state:
    /* Store session parameters */
    sw   s6, OTA_SIZE(s0)
    sw   s9, OTA_RAW_SIZE(s0)
    sw   s7, OTA_CHUNK_SIZE(s0)
    sw   s11, OTA_TOTAL_CHUNKS(s0)
    sw   zero, OTA_RECV_COUNT(s0)
    sw   s10, OTA_BASE_LEN(s0)
    sw   s8, OTA_FLAGS(s0)
    li   t0, 1
    sw   t0, OTA_HAS_SHA(s0)

    /* Copy expected_sha256 (in+4) -> s+64 */
    addi t0, s2, 4
    addi t1, s0, OTA_EXP_SHA
    li   t2, 32
1:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, 1b

    /* If delta, copy base_sha256 (in+47) -> s+96 */
    andi t0, s8, OTA_FLAG_DELTA
    beqz t0, 2f
    addi t0, s2, 47
    addi t1, s0, OTA_BASE_SHA
    li   t2, 32
3:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, 3b
2:
    /* Zero received_bmp (512B) and erased_bmp (64B) = 576 bytes */
    addi t0, s0, OTA_RECV_BMP
    addi t1, t0, 576
4:
    sw   zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, 4b

    /* Mark session active & record session ownership gen (#47) */
    li   t0, 1
    sw   t0, OTA_ACTIVE(s0)
    lw   t0, OTA_SESSION_GEN(s0)
    addi t0, t0, 1
    sw   t0, OTA_SESSION_GEN(s0)
    sw   t0, OTA_OWNER_GEN(s0)

    la   t0, g_ui_ota_done;  sw zero, 0(t0)
    la   t0, g_ui_ota_total; sw s6, 0(t0)
    la   t0, g_ui_ota_err;   sw zero, 0(t0)
    la   t0, g_ui_ota_state; li t1, OTA_UI_RECEIVING; sw t1, 0(t0)

    li   a0, OTA_ERR_OK
    mv   a1, s11                /* total_chunks */
    jal  ra, .Lout_status_u16
    j    .Lreq_ret

.Lbeg_no_target:
    li   a0, OTA_ERR_NO_TARGET
    j    .Lbeg_err
.Lbeg_too_large:
    li   a0, OTA_ERR_TOO_LARGE
    j    .Lbeg_err
.Lbeg_bad_params:
    li   a0, OTA_ERR_BAD_PARAMS
    j    .Lbeg_err
.Lbeg_hash_mm:
    li   a0, OTA_ERR_HASH_MISMATCH
    j    .Lbeg_err
.Lbeg_base_mm:
    li   a0, OTA_ERR_BASE_MISMATCH
    j    .Lbeg_err
.Lbeg_unsigned:
    li   a0, OTA_ERR_UNSIGNED
.Lbeg_err:
    la   t0, g_ui_ota_err;   sw a0, 0(t0)
    la   t0, g_ui_ota_state; li t1, OTA_UI_ERROR; sw t1, 0(t0)
.Lbeg_err_no_ui:
    li   a1, 0
    jal  ra, .Lout_status_u16
    j    .Lreq_ret

/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_DATA (0xF1)
 *   in:  [index u16][data] (+ [crc32 u32] if OTA_FLAG_CRC32)
 *   out: none (returns 0)
 * ---------------------------------------------------------------------------- */
.Lhandle_data:
    lw   t0, OTA_ACTIVE(s0)
    beqz t0, .Lreq_ret_zero
    lw   t0, OTA_VT(s0)
    beqz t0, .Lreq_ret_zero
    li   t0, 2
    bltu s3, t0, .Lreq_ret_zero

    /* index (u16 LE at in+0) */
    lbu  t0, 0(s2)
    lbu  t1, 1(s2)
    slli t1, t1, 8
    or   s6, t0, t1             /* s6 = index */

    lw   t0, OTA_TOTAL_CHUNKS(s0)
    bgeu s6, t0, .Lreq_ret_zero

    /* offset = index * chunk_size; len = min(chunk_size, size - offset) */
    lw   t0, OTA_CHUNK_SIZE(s0)
    mul  s7, s6, t0             /* s7 = offset */
    lw   t1, OTA_SIZE(s0)
    sub  s8, t1, s7
    bleu s8, t0, 1f
    mv   s8, t0                 /* s8 = len */
1:
    /* Check in_len >= 2 + len (+ 4 if CRC32) */
    lw   t0, OTA_FLAGS(s0)
    andi t0, t0, OTA_FLAG_CRC32
    addi t1, s8, 2
    beqz t0, 2f
    addi t1, t1, 4
2:
    bltu s3, t1, .Lreq_ret_zero

    /* Verify CRC-32 over [index(2) || data(len)] if OTA_FLAG_CRC32 */
    beqz t0, .Ldata_crc_ok
    li   a0, 0
    mv   a1, s2                 /* in[0..2+len] */
    addi a2, s8, 2
    call mc_crc32
    mv   s9, a0                 /* computed crc */
    add  a0, s2, s8
    addi a0, a0, 2              /* expected crc ptr */
    jal  ra, .Lota_load_u32
    bne  a0, s9, .Lreq_ret_zero /* corrupt chunk -> drop silently */
.Ldata_crc_ok:

    /* Check duplicate bit in received_bmp */
    srli t0, s6, 3
    andi t1, s6, 7
    li   t2, 1
    sll  t2, t2, t1
    addi t3, s0, OTA_RECV_BMP
    add  t3, t3, t0
    lbu  t4, 0(t3)
    and  t4, t4, t2
    bnez t4, .Lreq_ret_zero     /* already received */

    /* Lazily erase sectors covering [offset, offset + len - 1] */
    srli s9, s7, 12             /* first_sec */
    add  t0, s7, s8
    addi t0, t0, -1
    srli s10, t0, 12            /* last_sec */

.Ldata_erase_loop:
    bgtu s9, s10, .Ldata_write
    li   t0, OTA_MAX_SECTORS
    bgeu s9, t0, .Lreq_ret_zero
    srli t0, s9, 3
    andi t1, s9, 7
    li   t2, 1
    sll  t2, t2, t1
    addi t3, s0, OTA_ERASED_BMP
    add  t3, t3, t0
    lbu  t4, 0(t3)
    and  t5, t4, t2
    bnez t5, .Ldata_erase_next

    /* vt->erase(ctx, base_offset + sec * 4096, 4096) */
    lw   t5, OTA_VT(s0)
    lw   t5, VT_ERASE(t5)
    lw   a0, OTA_CTX(s0)
    lw   a1, OTA_BASE_OFF(s0)
    slli t6, s9, 12
    add  a1, a1, t6
    li   a2, OTA_SECTOR_SIZE
    jalr ra, t5, 0
    beqz a0, .Lreq_ret_zero

    /* Mark sector erased */
    srli t0, s9, 3
    andi t1, s9, 7
    li   t2, 1
    sll  t2, t2, t1
    addi t3, s0, OTA_ERASED_BMP
    add  t3, t3, t0
    lbu  t4, 0(t3)
    or   t4, t4, t2
    sb   t4, 0(t3)

.Ldata_erase_next:
    addi s9, s9, 1
    j    .Ldata_erase_loop

.Ldata_write:
    /* Write aligned prefix (len & ~3) directly, then optional 4B padded tail */
    andi s9, s8, -4             /* aligned_len */
    lw   s10, OTA_BASE_OFF(s0)
    add  s10, s10, s7           /* write_off = base_offset + offset */

    beqz s9, .Ldata_write_tail
    lw   t0, OTA_VT(s0)
    lw   t0, VT_WRITE(t0)
    lw   a0, OTA_CTX(s0)
    mv   a1, s10
    addi a2, s2, 2              /* in + 2 */
    mv   a3, s9
    jalr ra, t0, 0
    beqz a0, .Lreq_ret_zero

.Ldata_write_tail:
    sub  t0, s8, s9             /* rem = 0..3 */
    beqz t0, .Ldata_mark_rx
    li   t1, -1                 /* 0xFFFFFFFF pad word on stack 56(sp) */
    sw   t1, 56(sp)
    addi t1, s2, 2
    add  t1, t1, s9             /* src = in + 2 + aligned_len */
    addi t2, sp, 56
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
    add  a1, s10, s9            /* write_off + aligned_len */
    addi a2, sp, 56
    li   a3, 4
    jalr ra, t0, 0
    beqz a0, .Lreq_ret_zero

.Ldata_mark_rx:
    srli t0, s6, 3
    andi t1, s6, 7
    li   t2, 1
    sll  t2, t2, t1
    addi t3, s0, OTA_RECV_BMP
    add  t3, t3, t0
    lbu  t4, 0(t3)
    or   t4, t4, t2
    sb   t4, 0(t3)
    lw   t0, OTA_RECV_COUNT(s0)
    addi t0, t0, 1
    sw   t0, OTA_RECV_COUNT(s0)

    /* Update g_ui_ota_done = min(recv_count * chunk_size, size) */
    lw   t1, OTA_CHUNK_SIZE(s0)
    mul  t0, t0, t1
    lw   t1, OTA_SIZE(s0)
    bleu t0, t1, 1f
    mv   t0, t1
1:  la   t2, g_ui_ota_done;  sw t0, 0(t2)
    la   t2, g_ui_ota_total; sw t1, 0(t2)
    la   t2, g_ui_ota_state; li t0, OTA_UI_RECEIVING; sw t0, 0(t2)
    j    .Lreq_ret_zero

/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_STATUS (0xF2)
 *   in:  [from u16] (optional, default 0)
 *   out: [status][received u16][total u16][n u8][missing u16 x n] (n <= 60)
 * ---------------------------------------------------------------------------- */
.Lhandle_status:
    lw   t0, OTA_ACTIVE(s0)
    beqz t0, .Lstat_no_sess

    li   t0, 6
    bltu s5, t0, .Lreq_ret_zero

    li   s6, 0                  /* from = 0 */
    li   t0, 2
    bltu s3, t0, 1f
    lbu  t0, 0(s2)
    lbu  t1, 1(s2)
    slli t1, t1, 8
    or   s6, t0, t1
1:
    sb   zero, 0(s4)            /* status = OTA_ERR_OK */
    lw   t0, OTA_RECV_COUNT(s0)
    sb   t0, 1(s4)
    srli t1, t0, 8
    sb   t1, 2(s4)
    lw   s7, OTA_TOTAL_CHUNKS(s0)
    sb   s7, 3(s4)
    srli t1, s7, 8
    sb   t1, 4(s4)

    li   s8, 0                  /* n = 0 */
    li   s9, 6                  /* out_pos = 6 */
    li   s10, OTA_MAX_MISSING   /* max = 60 */

.Lstat_loop:
    bgeu s6, s7, .Lstat_done
    bgeu s8, s10, .Lstat_done
    addi t0, s9, 2
    bgtu t0, s5, .Lstat_done    /* respect out_cap */

    srli t0, s6, 3
    andi t1, s6, 7
    li   t2, 1
    sll  t2, t2, t1
    addi t3, s0, OTA_RECV_BMP
    add  t3, t3, t0
    lbu  t4, 0(t3)
    and  t4, t4, t2
    bnez t4, .Lstat_next        /* chunk present */

    add  t0, s4, s9
    sb   s6, 0(t0)
    srli t1, s6, 8
    sb   t1, 1(t0)
    addi s9, s9, 2
    addi s8, s8, 1

.Lstat_next:
    addi s6, s6, 1
    j    .Lstat_loop

.Lstat_done:
    sb   s8, 5(s4)              /* n */
    mv   a0, s9
    j    .Lreq_ret

.Lstat_no_sess:
    li   a0, OTA_ERR_NO_SESSION
    jal  ra, .Lout_status_1
    j    .Lreq_ret

/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_COMMIT (0xF3)
 *   in:  [flags u8] (optional: bit0 = OTA_COMMIT_ALLOW_NO_ROLLBACK #25)
 *   out: [status]
 * ---------------------------------------------------------------------------- */
.Lhandle_commit:
    lw   t0, OTA_ACTIVE(s0)
    beqz t0, .Lcom_no_sess
    lw   t0, OTA_VT(s0)
    beqz t0, .Lcom_no_target

    /* Check completeness */
    lw   t0, OTA_RECV_COUNT(s0)
    lw   t1, OTA_TOTAL_CHUNKS(s0)
    bne  t0, t1, .Lcom_incomplete

    /* Verify session ownership (#47) */
    lw   t0, OTA_OWNER_GEN(s0)
    lw   t1, OTA_SESSION_GEN(s0)
    bne  t0, t1, .Lcom_no_sess

    la   t0, g_ui_ota_state; li t1, OTA_UI_VERIFYING; sw t1, 0(t0)

    /* Read optional allow_no_rollback flag (#25) */
    li   s6, 0
    beqz s3, 1f
    lbu  t0, 0(s2)
    andi s6, t0, OTA_COMMIT_ALLOW_NO_ROLLBACK
    snez s6, s6
1:
    /* Reconstruct image into slot offset 0 if ZLIB/DELTA and not yet staged */
    lw   t0, OTA_FLAGS(s0)
    li   t1, OTA_FLAG_STAGED_OK
    and  t1, t0, t1
    bnez t1, .Lcom_verify

    andi t1, t0, OTA_FLAG_ZLIB
    beqz t1, .Lcom_verify

    /* Call helper to decompress (and apply bsdiff40 if DELTA) to slot offset 0 */
    mv   a0, s0
    call ota_stage_compressed_or_delta
    bnez a0, .Lcom_reply

    /* Mark staged_ok so retry after NoRollbackSpace skips re-decompression! */
    lw   t0, OTA_FLAGS(s0)
    li   t1, OTA_FLAG_STAGED_OK
    or   t0, t0, t1
    sw   t0, OTA_FLAGS(s0)

.Lcom_verify:
    /* Verify image header/trailer & SHA-256 at slot offset 0..raw_size */
    mv   a0, s0
    call ota_verify_staged_image
    bnez a0, .Lcom_reply

    /* Activate target: err = vt->activate(ctx, raw_size, allow_no_rollback) */
    lw   t0, OTA_VT(s0)
    lw   t0, VT_ACTIVATE(t0)
    lw   a0, OTA_CTX(s0)
    lw   a1, OTA_RAW_SIZE(s0)
    mv   a2, s6
    jalr ra, t0, 0
    bnez a0, .Lcom_reply        /* On NoRollbackSpace (#25) or err, KEEP session alive (#47)! */

    /* Success! Clear session, bump gen, clear release, set committed */
    sw   zero, OTA_ACTIVE(s0)
    lw   t0, OTA_SESSION_GEN(s0)
    addi t0, t0, 1
    sw   t0, OTA_SESSION_GEN(s0)
    sw   zero, OTA_HAS_RELEASE(s0)
    li   t0, 1
    sw   t0, OTA_COMMITTED(s0)
    lw   t0, OTA_SIZE(s0)
    la   t1, g_ui_ota_done;  sw t0, 0(t1)
    la   t1, g_ui_ota_err;   sw zero, 0(t1)
    la   t1, g_ui_ota_state; li t0, OTA_UI_READY; sw t0, 0(t1)
    li   a0, OTA_ERR_OK
    j    .Lcom_out

.Lcom_no_sess:
    li   a0, OTA_ERR_NO_SESSION
    j    .Lcom_reply
.Lcom_no_target:
    li   a0, OTA_ERR_NO_TARGET
    j    .Lcom_reply
.Lcom_incomplete:
    li   a0, OTA_ERR_INCOMPLETE
.Lcom_reply:
    la   t0, g_ui_ota_err;   sw a0, 0(t0)
    la   t0, g_ui_ota_state; li t1, OTA_UI_ERROR; sw t1, 0(t0)
.Lcom_out:
    jal  ra, .Lout_status_1
    j    .Lreq_ret

/* ----------------------------------------------------------------------------
 * REQ_TYPE_OTA_INFO (0xF5)
 *   out: [has_target][cap u32][fw_ver\0][run_len u32][run_sha8][board][role]
 *        [min_counter u32][num_roots][num_owners]
 * ---------------------------------------------------------------------------- */
.Lhandle_info:
    li   s6, 0                  /* out_pos */
    lw   t0, OTA_VT(s0)
    snez t1, t0                 /* has_target */
    bgeu s6, s5, .Linfo_done
    sb   t1, 0(s4)
    addi s6, s6, 1

    /* capacity u32 LE */
    li   a0, 0
    beqz t0, 1f
    lw   t1, VT_CAPACITY(t0)
    lw   a0, OTA_CTX(s0)
    jalr ra, t1, 0
1:
    mv   a1, a0
    jal  ra, .Linfo_put_u32

    /* fw_version string + NUL */
    lw   s7, OTA_FW_VERSION(s0)
2:
    lbu  t0, 0(s7)
    bgeu s6, s5, .Linfo_done
    add  t1, s4, s6
    sb   t0, 0(t1)
    addi s6, s6, 1
    addi s7, s7, 1
    bnez t0, 2b

    /* running_len (u32) + running_sha8 (8B): probe ESP 0xE9 / NRF trailer via read_running */
    addi sp, sp, -48
    sw   zero, 0(sp)
    sw   zero, 4(sp)
    mv   a0, s0
    mv   a1, sp
    call ota_probe_running_rv32
    mv   s7, a0
    mv   a1, s7
    jal  ra, .Linfo_put_u32
    lw   a1, 0(sp)
    jal  ra, .Linfo_put_u32
    lw   a1, 4(sp)
    jal  ra, .Linfo_put_u32
    addi sp, sp, 48

    /* board (u8), role (u8), min_counter (u32 LE), num_roots (u8), num_owners (u8) */
    bgeu s6, s5, .Linfo_done
    lbu  t0, OTA_POL_BOARD(s0)
    add  t1, s4, s6
    sb   t0, 0(t1)
    addi s6, s6, 1

    bgeu s6, s5, .Linfo_done
    lbu  t0, OTA_POL_ROLE(s0)
    add  t1, s4, s6
    sb   t0, 0(t1)
    addi s6, s6, 1

    lw   a1, OTA_POL_MINCTR(s0)
    jal  ra, .Linfo_put_u32

    bgeu s6, s5, .Linfo_done
    lw   t0, OTA_POL_NROOTS(s0)
    add  t1, s4, s6
    sb   t0, 0(t1)
    addi s6, s6, 1

    bgeu s6, s5, .Linfo_done
    lw   t0, OTA_POL_NOWNERS(s0)
    add  t1, s4, s6
    sb   t0, 0(t1)
    addi s6, s6, 1

.Linfo_done:
    mv   a0, s6
    j    .Lreq_ret

.Linfo_put_u32:
    addi t0, s6, 4
    bgtu t0, s5, 1f
    add  t1, s4, s6
    sb   a1, 0(t1)
    srli t2, a1, 8
    sb   t2, 1(t1)
    srli t2, a1, 16
    sb   t2, 2(t1)
    srli t2, a1, 24
    sb   t2, 3(t1)
    addi s6, s6, 4
1:
    ret

/* --- Small shared helpers inside mc_ota_handle_req --- */
.Lout_status_1:
    beqz s5, .Los1_zero
    sb   a0, 0(s4)
    li   a0, 1
    ret
.Los1_zero:
    li   a0, 0
    ret

.Lout_status_u16:
    li   t0, 3
    bltu s5, t0, .Los1_zero
    sb   a0, 0(s4)
    sb   a1, 1(s4)
    srli t0, a1, 8
    sb   t0, 2(s4)
    li   a0, 3
    ret

.Lota_load_u32:
    lbu  t0, 0(a0)
    lbu  t1, 1(a0)
    lbu  t2, 2(a0)
    lbu  t3, 3(a0)
    slli t1, t1, 8
    slli t2, t2, 16
    slli t3, t3, 24
    or   t0, t0, t1
    or   t2, t2, t3
    or   a0, t0, t2
    ret

.Lota_memeq:
    li   t0, 0
    li   t1, 0
1:
    bgeu t0, a2, 2f
    add  t2, a0, t0
    lbu  t2, 0(t2)
    add  t3, a1, t0
    lbu  t3, 0(t3)
    xor  t2, t2, t3
    or   t1, t1, t2
    addi t0, t0, 1
    j    1b
2:
    seqz a0, t1
    ret

.Lreq_ret_zero:
    li   a0, 0

.Lreq_ret:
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
    addi sp, sp, 64
    ret
    .size mc_ota_handle_req, .-mc_ota_handle_req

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

/* ============================================================================
 * mc_fwstate_boot_trial(FwState *st) -> u32 action
 *   ESP32 3-boot rollback FSM (port of firmware/fw-core/src/esp_ota_trial.rs #29).
 *   Returns:
 *     0 = normal / settled (no trial active, rolled back, fallback, or rollback rejected)
 *     1 = trial_ok (trial boot 1..3 in progress)
 *     2 = rollback_triggered (boots >= 3 or ROLLBACK_PENDING: switch slot & lock writes!)
 * ============================================================================ */
    .section .text.mc_fwstate_boot_trial, "ax", @progbits
    .balign 4
    .globl mc_fwstate_boot_trial
    .type mc_fwstate_boot_trial, @function
mc_fwstate_boot_trial:
    lbu  t0, FWS_TRIAL_SLOT(a0)
    li   t1, FWS_NO_TRIAL
    beq  t0, t1, .Lfbt_normal

    lbu  t2, FWS_BOOTED_SLOT(a0)
    lbu  t3, FWS_BOOTS(a0)
    bne  t0, t2, .Lfbt_other_slot

    /* Booted into trial_slot: check ROLLBACK_SELECTED (#29 no reset loop!) */
    li   t1, FWS_ROLLBACK_SELECTED
    beq  t3, t1, .Lfbt_rb_rejected

    /* Check boots >= MAX_TRIAL_BOOTS (3) or ROLLBACK_PENDING (0xFF) */
    li   t1, FWS_MAX_TRIAL_BOOTS
    bgeu t3, t1, .Lfbt_rollback

    /* Trial boot 1..3 */
    addi t3, t3, 1
    sb   t3, FWS_BOOTS(a0)
    li   t1, 1
    sw   t1, FWS_LAST_OUTCOME(a0) /* Trial */
    li   a0, 1                  /* trial_ok */
    ret

.Lfbt_rollback:
    li   t1, FWS_ROLLBACK_PENDING
    sb   t1, FWS_BOOTS(a0)
    li   t1, 1
    sw   t1, FWS_WRITE_LOCKED(a0)
    li   t1, 2
    sw   t1, FWS_LAST_OUTCOME(a0) /* Rollback */
    li   a0, 2                  /* rollback_triggered */
    ret

.Lfbt_rb_rejected:
    li   t1, 1
    sw   t1, FWS_WRITE_LOCKED(a0)
    li   t1, 5
    sw   t1, FWS_LAST_OUTCOME(a0) /* RollbackRejected */
    li   a0, 0
    ret

.Lfbt_other_slot:
    /* Booted into non-trial slot: RolledBack if booted==prev && rollback_pending/selected */
    lbu  t4, FWS_PREV_SLOT(a0)
    li   t5, 3                  /* Fallback */
    bne  t2, t4, 1f
    li   t1, FWS_ROLLBACK_SELECTED
    bltu t3, t1, 1f             /* 0xFE or 0xFF => rollback_pending() */
    li   t5, 4                  /* RolledBack */
1:
    li   t1, FWS_NO_TRIAL
    sb   t1, FWS_TRIAL_SLOT(a0)
    sb   zero, FWS_BOOTS(a0)
    sw   zero, FWS_WRITE_LOCKED(a0)
    sw   t5, FWS_LAST_OUTCOME(a0)
    li   a0, 0
    ret

.Lfbt_normal:
    sw   zero, FWS_LAST_OUTCOME(a0)
    li   a0, 0
    ret
    .size mc_fwstate_boot_trial, .-mc_fwstate_boot_trial

/* ============================================================================
 * mc_fwstate_confirm(FwState *st)
 *   Confirms a healthy trial firmware. Refuses to clear a pending/selected
 *   rollback (#29).
 * ============================================================================ */
    .section .text.mc_fwstate_confirm, "ax", @progbits
    .balign 4
    .globl mc_fwstate_confirm
    .type mc_fwstate_confirm, @function
mc_fwstate_confirm:
    lbu  t0, FWS_TRIAL_SLOT(a0)
    li   t1, FWS_NO_TRIAL
    beq  t0, t1, .Lfcf_done
    lbu  t2, FWS_BOOTS(a0)
    li   t1, FWS_ROLLBACK_SELECTED
    bgeu t2, t1, .Lfcf_done     /* do NOT confirm while rollback pending/selected (#29) */
    li   t1, FWS_NO_TRIAL
    sb   t1, FWS_TRIAL_SLOT(a0)
    sb   zero, FWS_BOOTS(a0)
    sw   zero, FWS_LAST_OUTCOME(a0)
.Lfcf_done:
    ret
    .size mc_fwstate_confirm, .-mc_fwstate_confirm

/* ============================================================================
 * mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms) -> u32 ms
 *   Adaptive RTT base + x1.5 exponential backoff up to 60s (#40).
 *   Port of crates/meshcore/src/fwshare.rs (adapt_wait_ms + retry_wait_ms):
 *     base = clamp(rtt_ms + 4000, 8000, 30000)
 *     wait = base; repeat retry_idx times: wait = min((wait * 3) / 2, 60000)
 *   For rtt_ms <= 4000: retry 0..5 -> 8000, 12000, 18000, 27000, 40500, 60000
 *   For rtt_ms = 11000: retry 0..4 -> 15000, 22500, 33750, 50625, 60000
 * ============================================================================ */
    .section .text.mc_fwpull_next_backoff_ms, "ax", @progbits
    .balign 4
    .globl mc_fwpull_next_backoff_ms
    .type mc_fwpull_next_backoff_ms, @function
mc_fwpull_next_backoff_ms:
    /* base = clamp(rtt_ms + 4000, 8000, 30000) (overflow-safe) */
    li   t0, 26000
    bgeu a1, t0, .Lfp_base_max
    li   t0, 4000
    add  t1, a1, t0
    li   t2, 8000
    bgeu t1, t2, .Lfp_base_ok
    mv   t1, t2
    j    .Lfp_base_ok
.Lfp_base_max:
    li   t1, 30000

.Lfp_base_ok:
    li   t2, 60000              /* MAX_RETRY_WAIT_MS */
    beqz a0, .Lfp_done
    li   t3, 16
    bleu a0, t3, 1f
    mv   a0, t3                 /* cap iterations; saturates well before 16 */
1:
    /* wait = min((wait * 3) >> 1, 60000) */
    slli t4, t1, 1
    add  t1, t1, t4             /* wait * 3 */
    srli t1, t1, 1              /* / 2 */
    bleu t1, t2, 2f
    mv   t1, t2
2:
    addi a0, a0, -1
    bnez a0, 1b

.Lfp_done:
    mv   a0, t1
    ret
    .size mc_fwpull_next_backoff_ms, .-mc_fwpull_next_backoff_ms
