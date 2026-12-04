/* ============================================================================
 * mc_ota_handle_req(OtaSession *s, u8 req_type, const u8 *in, u32 in_len,
 *                   u8 *out, u32 out_cap) -> u32 out_len
 * Register map: s0=s, s1=req_type, s2=in, s3=in_len, s4=out, s5=out_cap.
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
