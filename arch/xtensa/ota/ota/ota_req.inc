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
