/* ============================================================================
 * u32 mc_ota_handle_req(OtaSession *s, u8 req_type, const u8 *in, u32 in_len,
 *                       u8 *out, u32 out_cap) -> u32 out_len
 *   r0=s, r1=req_type (0xF0..0xF6), r2=in, r3=in_len, [sp,#0]=out, [sp,#4]=out_cap
 * ============================================================================ */
    .section .text.mc_ota_handle_req, "ax", %progbits
    .global mc_ota_handle_req
    .thumb_func
    .type mc_ota_handle_req, %function
mc_ota_handle_req:
    push    {r4-r11, lr}
    /* Saved 9 regs = 36B: out=[sp,#36], out_cap=[sp,#40] */
    ldr     r8, [sp, #36]           /* out */
    ldr     r9, [sp, #40]           /* out_cap */
    /* Local frame: 204 bytes (36 + 204 = 240, 8B aligned):
     *   [sp + 0..7]     outgoing stack args
     *   [sp + 8..39]    sha_tmp[32]
     *   [sp + 40..199]  pad_chunk[160] (for word-aligned last chunk padding)
     *   [sp + 200]      req_type
     */
    sub     sp, sp, #204

    mov     r4, r0                  /* s */
    str     r1, [sp, #200]          /* req_type */
    mov     r5, r2                  /* in */
    mov     r6, r3                  /* in_len */

    /* Increment request counter */
    ldr     r0, [r4, #OS_REQUESTS]
    adds    r0, r0, #1
    str     r0, [r4, #OS_REQUESTS]

    /* Dispatch by req_type */
    cmp     r1, #REQ_TYPE_OTA_BEGIN
    beq     .Lreq_begin
    cmp     r1, #REQ_TYPE_OTA_DATA
    beq     .Lreq_data
    cmp     r1, #REQ_TYPE_OTA_STATUS
    beq     .Lreq_status
    cmp     r1, #REQ_TYPE_OTA_COMMIT
    beq     .Lreq_commit
    cmp     r1, #REQ_TYPE_OTA_ABORT
    beq     .Lreq_abort
    cmp     r1, #REQ_TYPE_OTA_INFO
    beq     .Lreq_info
    cmp     r1, #REQ_TYPE_OTA_MANIFEST
    beq     .Lreq_manifest
    movs    r0, #0
    b       .Lreq_ret

/* ============================================================================
 * REQ_TYPE_OTA_INFO (0xF5)
 *   -> [has_target 1][cap 4][ver... 0][run_len 4][run_sha8 8][board 1][role 1]
 *      [counter 4][roots_cnt 1][owners_cnt 1]
 * ============================================================================ */
.Lreq_info:
    cmp     r9, #37
    blo     .Lreq_ret_zero
    mov     r7, r8                  /* write cursor */

    ldr     r10, [r4, #OS_VT]
    cmp     r10, #0
    ite     ne
    movne   r0, #1
    moveq   r0, #0
    strb    r0, [r7], #1            /* has_target */

    /* capacity */
    movs    r1, #0
    cmp     r10, #0
    beq     .Linfo_cap_w
    ldr     r12, [r10, #VT_CAPACITY]
    cmp     r12, #0
    beq     .Linfo_cap_w
    ldr     r0, [r4, #OS_CTX]
    blx     r12
    mov     r1, r0
.Linfo_cap_w:
    mov     r0, r7
    bl      ota_write_u32
    adds    r7, r7, #4

    /* version string "v1.18.0-asm\0" */
    ldr     r0, =.Lota_ver_str
    movs    r1, #OTA_VER_STR_LEN
.Linfo_ver_cp:
    ldrb    r2, [r0], #1
    strb    r2, [r7], #1
    subs    r1, r1, #1
    bne     .Linfo_ver_cp

    /* running_len + running_sha256[0..8] */
    movs    r11, #0                 /* running_len */
    movs    r0, #0
    str     r0, [sp, #8]
    str     r0, [sp, #12]
    cmp     r10, #0
    beq     .Linfo_run_w
    ldr     r12, [r10, #VT_RUNNING_CAP]
    cmp     r12, #0
    beq     .Linfo_run_w
    ldr     r0, [r4, #OS_CTX]
    blx     r12
    mov     r11, r0
    cmp     r11, #0
    beq     .Linfo_run_w
    mov     r0, r10
    ldr     r1, [r4, #OS_CTX]
    mov     r2, r11
    add     r3, sp, #8
    bl      ota_probe_running
    mov     r11, r0
    cmp     r11, #0
    bne     .Linfo_run_w
    str     r11, [sp, #8]
    str     r11, [sp, #12]
.Linfo_run_w:
    mov     r0, r7
    mov     r1, r11
    bl      ota_write_u32
    adds    r7, r7, #4

    add     r0, sp, #8
    movs    r1, #8
.Linfo_sha8_cp:
    ldrb    r2, [r0], #1
    strb    r2, [r7], #1
    subs    r1, r1, #1
    bne     .Linfo_sha8_cp

    /* board, role, counter */
    ldrb    r0, [r4, #OS_BOARD]
    strb    r0, [r7], #1
    ldrb    r0, [r4, #OS_ROLE]
    strb    r0, [r7], #1
    mov     r0, r7
    ldr     r1, [r4, #OS_COUNTER]
    bl      ota_write_u32
    adds    r7, r7, #4

    /* pinned roots_count, owners_count */
    movs    r0, #0
    movs    r1, #0
    ldr     r2, [r4, #OS_POLICY]
    cbz     r2, .Linfo_pol_w
    ldr     r0, [r2, #RP_OFF_ROOTS_CNT]
    ldr     r1, [r2, #RP_OFF_OWNERS_CNT]
.Linfo_pol_w:
    strb    r0, [r7], #1
    strb    r1, [r7], #1

    subs    r0, r7, r8              /* out_len = 37 */
    b       .Lreq_ret

/* ============================================================================
 * REQ_TYPE_OTA_MANIFEST (0xF6)
 *   in: [offset u16][total u16][len u8][piece...] -> [status u8][received u16]
 * ============================================================================ */
.Lreq_manifest:
    cmp     r9, #3
    blo     .Lreq_ret_zero

    /* Already committed? */
    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #2
    bne     .Lman_open
    movs    r0, #OTA_ERR_INSTALLED
    strb    r0, [r8, #0]
    movs    r0, #0
    strb    r0, [r8, #1]
    strb    r0, [r8, #2]
    movs    r0, #3
    b       .Lreq_ret

.Lman_open:
    cmp     r6, #5
    blo     .Lman_bad_params
    mov     r0, r5
    bl      ota_read_u16
    mov     r7, r0                  /* offset */
    adds    r0, r5, #2
    bl      ota_read_u16
    mov     r10, r0                 /* total */
    ldrb    r11, [r5, #4]           /* piece len */

    cbnz    r7, .Lman_cont
    /* offset == 0: reset envelope buffer & accepted release */
    movs    r0, #0
    strh    r0, [r4, #OS_ENV_LEN]
    strh    r10, [r4, #OS_ENV_TOTAL]
    strb    r0, [r4, #OS_HAS_RELEASE]

.Lman_cont:
    /* Validate total in 1..=OTA_MAX_ENVELOPE (1024) */
    cmp     r10, #0
    beq     .Lman_bad_params
    cmp     r10, #OTA_MAX_ENVELOPE
    bhi     .Lman_bad_params

    /* Append piece if in-order and fits */
    ldrh    r0, [r4, #OS_ENV_LEN]
    cmp     r7, r0
    bne     .Lman_chk_done
    adds    r1, r7, r11
    cmp     r1, r10
    bhi     .Lman_chk_done
    adds    r2, r11, #5
    cmp     r2, r6
    bhi     .Lman_chk_done

    adds    r1, r4, #OS_ENV_BUF
    adds    r1, r1, r0
    adds    r2, r5, #5
    mov     r3, r11
.Lman_cp:
    cbz     r3, .Lman_cp_done
    ldrb    r12, [r2], #1
    strb    r12, [r1], #1
    subs    r3, r3, #1
    b       .Lman_cp
.Lman_cp_done:
    adds    r0, r0, r11
    strh    r0, [r4, #OS_ENV_LEN]

.Lman_chk_done:
    ldrh    r7, [r4, #OS_ENV_LEN]
    cmp     r7, r10
    blo     .Lman_reply_ok

    /* Full envelope received: verify structure + exact length + signatures */
    adds    r0, r4, #OS_ENV_BUF
    mov     r1, r10
    adds    r2, r4, #OS_MANIFEST
    bl      mc_release_parse_manifest
    cmp     r0, #0
    beq     .Lman_bad_man

    /* Check exact wire length: mlen + 1 + n * 96 == total */
    ldr     r0, [r4, #(OS_MANIFEST + RM_OFF_WIRE_LEN)]
    cmp     r0, r10
    bhs     .Lman_bad_man
    adds    r1, r4, #OS_ENV_BUF
    ldrb    r2, [r1, r0]            /* n */
    cmp     r2, #MCFW_MAX_SIGNATURES
    bhi     .Lman_bad_man
    movs    r3, #96
    mul     r2, r2, r3
    adds    r2, r2, #1
    adds    r2, r2, r0
    cmp     r2, r10
    bne     .Lman_bad_man

    /* If policy with pinned roots exists, run full Ed25519 envelope verify */
    ldr     r2, [r4, #OS_POLICY]
    cbz     r2, .Lman_accept
    ldr     r3, [r2, #RP_OFF_ROOTS_CNT]
    cbz     r3, .Lman_accept

    adds    r0, r4, #OS_ENV_BUF
    mov     r1, r10
    /* r2 = policy */
    adds    r3, r4, #OS_MANIFEST
    bl      mc_release_verify_envelope
    cbz     r0, .Lman_accept
    ldr     r1, =g_ui_ota_err;   str r0, [r1]
    movs    r1, #OTA_UI_ERROR
    ldr     r2, =g_ui_ota_state; str r1, [r2]
    b       .Lman_reply_code

.Lman_accept:
    movs    r0, #1
    strb    r0, [r4, #OS_HAS_RELEASE]
    /* Copy signed manifest version[32] to g_ui_ota_ver */
    adds    r1, r4, #(OS_MANIFEST + RM_OFF_VERSION)
    ldr     r2, =g_ui_ota_ver
    movs    r3, #0
1:  ldrb    r12, [r1, r3]
    strb    r12, [r2, r3]
    adds    r3, r3, #1
    cmp     r3, #31
    blo     1b
    movs    r12, #0
    strb    r12, [r2, #31]
    ldr     r1, [r4, #(OS_MANIFEST + RM_OFF_IMAGE_LEN)]
    ldr     r2, =g_ui_ota_total; str r1, [r2]
    ldr     r2, =g_ui_ota_done;  str r12, [r2]
    ldr     r2, =g_ui_ota_err;   str r12, [r2]
    ldr     r1, =g_ui_ota_prompt_en
    ldr     r1, [r1]
    cbz     r1, .Lman_reply_ok
    ldr     r1, =g_ui_ota_decision
    ldr     r1, [r1]
    cbnz    r1, .Lman_reply_ok
    movs    r1, #OTA_UI_PROMPT
    ldr     r2, =g_ui_ota_state; str r1, [r2]
.Lman_reply_ok:
    movs    r0, #OTA_ERR_OK
.Lman_reply_code:
    strb    r0, [r8, #0]
    adds    r0, r8, #1
    ldrh    r1, [r4, #OS_ENV_LEN]
    bl      ota_write_u16
    movs    r0, #3
    b       .Lreq_ret
.Lman_bad_man:
    movs    r0, #OTA_ERR_BAD_MANIFEST
    ldr     r1, =g_ui_ota_err;   str r0, [r1]
    movs    r1, #OTA_UI_ERROR
    ldr     r2, =g_ui_ota_state; str r1, [r2]
    b       .Lman_reply_code
.Lman_bad_params:
    movs    r0, #OTA_ERR_BAD_PARAMS
    b       .Lman_reply_code

/* ============================================================================
 * REQ_TYPE_OTA_BEGIN (0xF0)
 *   in: [size u32][sha256 32][chunk u16]([flags u8][raw_size u32][base_len u32][base_sha256 32])
 *   out: [status u8][total_chunks u16]
 * ============================================================================ */
.Lreq_begin:
    cmp     r9, #3
    blo     .Lreq_ret_zero

    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #2
    bne     .Lbeg_reset
    movs    r0, #OTA_ERR_INSTALLED
    b       .Lbeg_reply_err

.Lbeg_reset:
    /* Clear any prior session and bump session_gen (#47) */
    movs    r0, #0
    str     r0, [r4, #OS_STATE]
    str     r0, [r4, #OS_OWNER_ID]
    ldr     r0, [r4, #OS_SESSION_GEN]
    adds    r0, r0, #1
    str     r0, [r4, #OS_SESSION_GEN]

    /* Target present? */
    ldr     r10, [r4, #OS_VT]
    cmp     r10, #0
    beq     .Lbeg_no_target

    /* Minimum 38 bytes: size(4) + sha256(32) + chunk_size(2) */
    cmp     r6, #38
    blo     .Lbeg_bad_params

    mov     r0, r5
    bl      ota_read_u32
    mov     r7, r0                  /* size */

    /* Interactive UI confirmation check (when g_ui_ota_prompt_en != 0 or decision == REJECT) */
    ldr     r1, =g_ui_ota_decision
    ldr     r0, [r1]
    cmp     r0, #OTA_DECISION_REJECT
    bne     .Lbeg_chk_prompt
    movs    r0, #0
    str     r0, [r1]
    ldr     r1, =g_ui_ota_state; str r0, [r1]
    movs    r0, #OTA_ERR_NO_SESSION
    b       .Lbeg_reply_err_no_ui
.Lbeg_chk_prompt:
    cmp     r0, #OTA_DECISION_ACCEPT
    beq     .Lbeg_prompt_passed
    ldr     r1, =g_ui_ota_prompt_en
    ldr     r1, [r1]
    cbz     r1, .Lbeg_prompt_passed
    ldr     r1, =g_ui_ota_total; str r7, [r1]
    movs    r0, #0
    ldr     r1, =g_ui_ota_done;  str r0, [r1]
    movs    r0, #OTA_UI_PROMPT
    ldr     r1, =g_ui_ota_state; str r0, [r1]
    movs    r0, #OTA_ERR_NO_SESSION
    b       .Lbeg_reply_err_no_ui
.Lbeg_prompt_passed:

    adds    r0, r5, #36
    bl      ota_read_u16
    mov     r11, r0                 /* chunk_size */
    cmp     r11, #0
    beq     .Lbeg_bad_params
    tst     r11, #3
    bne     .Lbeg_bad_params

    /* Optional flags (+38), raw_size (+39..42) */
    movs    r0, #0
    cmp     r6, #39
    it      hs
    ldrbhs  r0, [r5, #38]
    strb    r0, [r4, #OS_FLAGS]

    mov     r1, r7                  /* image_len = size (raw default) */
    tst     r0, #OTA_FLAG_ZLIB
    beq     .Lbeg_imglen_ok
    cmp     r6, #43
    blo     .Lbeg_bad_params
    adds    r0, r5, #39
    bl      ota_read_u32
    mov     r1, r0                  /* image_len = raw_size */
.Lbeg_imglen_ok:
    str     r1, [r4, #OS_RAW_SIZE]

    /* Signed release policy check (if policy has pinned roots) */
    ldr     r2, [r4, #OS_POLICY]
    cbz     r2, .Lbeg_policy_ok
    ldr     r3, [r2, #RP_OFF_ROOTS_CNT]
    cbz     r3, .Lbeg_policy_ok

    ldrb    r0, [r4, #OS_HAS_RELEASE]
    cmp     r0, #0
    beq     .Lbeg_unsigned
    ldr     r0, [r4, #(OS_MANIFEST + RM_OFF_IMAGE_LEN)]
    ldr     r1, [r4, #OS_RAW_SIZE]
    cmp     r0, r1
    bne     .Lbeg_hash_mismatch
    adds    r0, r4, #(OS_MANIFEST + RM_OFF_SHA256)
    adds    r1, r5, #4              /* begin sha256 */
    movs    r2, #32
    bl      ota_memeq
    cmp     r0, #0
    beq     .Lbeg_hash_mismatch

.Lbeg_policy_ok:
    /* Query target capacity */
    ldr     r0, [r4, #OS_CTX]
    ldr     r12, [r10, #VT_CAPACITY]
    blx     r12
    str     r0, [sp, #0]            /* cap */

    ldrb    r2, [r4, #OS_FLAGS]
    tst     r2, #OTA_FLAG_ZLIB
    bne     .Lbeg_zlib_mode

    /* Raw mode: size > 64 && size <= cap */
    cmp     r7, #64
    bls     .Lbeg_bad_params
    cmp     r7, r0
    bhi     .Lbeg_too_large
    movs    r1, #0
    str     r1, [r4, #OS_BASE_OFFSET]
    str     r1, [r4, #OS_BASE_LEN]
    b       .Lbeg_alloc_chunks

.Lbeg_zlib_mode:
    /* Zlib (and optional Delta): size > 0, raw_size > 64 */
    cmp     r7, #0
    beq     .Lbeg_bad_params
    ldr     r1, [r4, #OS_RAW_SIZE]
    cmp     r1, #64
    bls     .Lbeg_bad_params

    /* If DELTA: check base_len + base_sha256 against running image */
    movs    r3, #0
    str     r3, [r4, #OS_BASE_LEN]
    tst     r2, #OTA_FLAG_DELTA
    beq     .Lbeg_zlib_fit
    cmp     r6, #79
    blo     .Lbeg_bad_params
    adds    r0, r5, #43
    bl      ota_read_u32
    str     r0, [r4, #OS_BASE_LEN]
    cmp     r0, #0
    beq     .Lbeg_base_mismatch
    ldr     r12, [r10, #VT_RUNNING_CAP]
    cmp     r12, #0
    beq     .Lbeg_base_mismatch
    push    {r0, r12}
    ldr     r0, [r4, #OS_CTX]
    blx     r12
    pop     {r1, r12}               /* base_len */
    cmp     r1, r0
    bhi     .Lbeg_base_mismatch

    /* Hash running[0..base_len) and compare to in[47..79] */
    mov     r0, r10
    mov     r2, r1                  /* base_len */
    ldr     r1, [r4, #OS_CTX]
    add     r3, sp, #8              /* sha_tmp */
    bl      ota_hash_running
    cmp     r0, #0
    beq     .Lbeg_base_mismatch
    add     r0, sp, #8
    adds    r1, r5, #47
    movs    r2, #32
    bl      ota_memeq
    cmp     r0, #0
    beq     .Lbeg_base_mismatch

    /* Save base_sha256 */
    adds    r0, r5, #47
    adds    r1, r4, #OS_BASE_SHA256
    movs    r2, #32
1:  ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     1b

.Lbeg_zlib_fit:
    /* aligned(size) + aligned(raw_size) <= cap; base_offset = (cap & ~4095) - aligned(size) */
    ldr     r0, [sp, #0]            /* cap */
    movw    r3, #4095
    adds    r1, r7, r3
    bic     r1, r1, r3              /* aligned_size */
    ldr     r2, [r4, #OS_RAW_SIZE]
    adds    r2, r2, r3
    bic     r2, r2, r3              /* aligned_raw */
    adds    r12, r1, r2
    cmp     r12, r0
    bhi     .Lbeg_too_large
    bic     r0, r0, r3
    subs    r0, r0, r1
    str     r0, [r4, #OS_BASE_OFFSET]

.Lbeg_alloc_chunks:
    /* total_chunks = (size + chunk_size - 1) / chunk_size */
    adds    r0, r7, r11
    subs    r0, r0, #1
    udiv    r0, r0, r11             /* total_chunks */
    cmp     r0, #0
    beq     .Lbeg_bad_params
    cmp     r0, #OTA_MAX_CHUNKS
    bhi     .Lbeg_bad_params

    str     r7, [r4, #OS_SIZE]
    str     r11, [r4, #OS_CHUNK_SIZE]
    str     r0, [r4, #OS_TOTAL_CHUNKS]
    movs    r1, #0
    str     r1, [r4, #OS_RECEIVED_CNT]

    /* Copy expected_sha256 from in[4..36] */
    adds    r1, r5, #4
    adds    r2, r4, #OS_EXP_SHA256
    movs    r3, #32
.Lbeg_sha_cp:
    ldrb    r12, [r1], #1
    strb    r12, [r2], #1
    subs    r3, r3, #1
    bne     .Lbeg_sha_cp

    /* Zero rx_bitmap (2048B) and erased_bitmap (128B) */
    movs    r1, #0
    add     r2, r4, #OS_RX_BITMAP
    movw    r3, #(2048 + 128)
.Lbeg_zero_bm:
    str     r1, [r2], #4
    subs    r3, r3, #4
    bne     .Lbeg_zero_bm

    /* Activate session & set owner_id = session_gen */
    movs    r1, #1
    str     r1, [r4, #OS_STATE]
    ldr     r1, [r4, #OS_SESSION_GEN]
    str     r1, [r4, #OS_OWNER_ID]

    /* Update live UI progress globals: state = RECEIVING, total = size, done = 0, err = 0 */
    ldr     r1, =g_ui_ota_total; str r7, [r1]
    movs    r1, #0
    ldr     r2, =g_ui_ota_done;  str r1, [r2]
    ldr     r2, =g_ui_ota_err;   str r1, [r2]
    movs    r1, #OTA_UI_RECEIVING
    ldr     r2, =g_ui_ota_state; str r1, [r2]
    ldr     r2, =g_ui_ota_ver
    ldrb    r1, [r2, #0]
    cbnz    r1, 1f
    movs    r1, #'r'; strb r1, [r2, #0]
    movs    r1, #'a'; strb r1, [r2, #1]
    movs    r1, #'w'; strb r1, [r2, #2]
    movs    r1, #0;   strb r1, [r2, #3]
1:

    /* Reply [OTA_ERR_OK, total_chunks u16 LE] */
    movs    r1, #OTA_ERR_OK
    strb    r1, [r8, #0]
    mov     r1, r0                  /* total_chunks */
    adds    r0, r8, #1
    bl      ota_write_u16
    movs    r0, #3
    b       .Lreq_ret

.Lbeg_no_target:
    movs    r0, #OTA_ERR_NO_TARGET
    b       .Lbeg_reply_err
.Lbeg_too_large:
    movs    r0, #OTA_ERR_TOO_LARGE
    b       .Lbeg_reply_err
.Lbeg_unsigned:
    movs    r0, #OTA_ERR_UNSIGNED
    b       .Lbeg_reply_err
.Lbeg_hash_mismatch:
    movs    r0, #OTA_ERR_HASH_MISMATCH
    b       .Lbeg_reply_err
.Lbeg_base_mismatch:
    movs    r0, #OTA_ERR_BASE_MISMATCH
    b       .Lbeg_reply_err
.Lbeg_bad_params:
    movs    r0, #OTA_ERR_BAD_PARAMS
.Lbeg_reply_err:
    ldr     r1, =g_ui_ota_err;   str r0, [r1]
    movs    r1, #OTA_UI_ERROR
    ldr     r2, =g_ui_ota_state; str r1, [r2]
.Lbeg_reply_err_no_ui:
    strb    r0, [r8, #0]
    movs    r0, #0
    strb    r0, [r8, #1]
    strb    r0, [r8, #2]
    movs    r0, #3
    b       .Lreq_ret

/* ============================================================================
 * REQ_TYPE_OTA_DATA (0xF1) — fire-and-forget (returns 0 bytes)
 *   in: [index u16][data...]([crc32 u32] if OTA_FLAG_CRC32)
 * ============================================================================ */
.Lreq_data:
    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #1
    bne     .Lreq_ret_zero
    /* Check if user rejected OTA mid-transfer */
    ldr     r1, =g_ui_ota_decision
    ldr     r0, [r1]
    cmp     r0, #OTA_DECISION_REJECT
    bne     1f
    movs    r0, #0
    str     r0, [r1]
    str     r0, [r4, #OS_STATE]
    str     r0, [r4, #OS_OWNER_ID]
    ldr     r1, =g_ui_ota_state; str r0, [r1]
    b       .Lreq_ret_zero
1:
    ldr     r10, [r4, #OS_VT]
    cmp     r10, #0
    beq     .Lreq_ret_zero
    cmp     r6, #2
    blo     .Lreq_ret_zero

    mov     r0, r5
    bl      ota_read_u16
    mov     r7, r0                  /* index */
    ldr     r1, [r4, #OS_TOTAL_CHUNKS]
    cmp     r7, r1
    bhs     .Lreq_ret_zero

    /* offset = index * chunk_size; expected = min(chunk_size, size - offset) */
    ldr     r2, [r4, #OS_CHUNK_SIZE]
    mul     r8, r7, r2              /* offset */
    ldr     r3, [r4, #OS_SIZE]
    subs    r11, r3, r8
    cmp     r11, r2
    it      hi
    movhi   r11, r2                 /* expected_len */

    adds    r0, r11, #2
    cmp     r6, r0
    blo     .Lreq_ret_zero

    /* Optional CRC-32 check over in[0 .. 2 + expected_len] */
    ldrb    r1, [r4, #OS_FLAGS]
    tst     r1, #OTA_FLAG_CRC32
    beq     .Ldat_crc_ok
    adds    r0, r11, #6
    cmp     r6, r0
    blo     .Lreq_ret_zero
    movs    r0, #0
    mov     r1, r5
    adds    r2, r11, #2
    bl      mc_crc32
    mov     r9, r0                  /* computed crc32 */
    adds    r0, r5, #2
    adds    r0, r0, r11
    bl      ota_read_u32
    cmp     r0, r9
    bne     .Lreq_ret_zero          /* CRC mismatch -> drop chunk! */

.Ldat_crc_ok:
    /* Duplicate check in rx_bitmap */
    lsrs    r0, r7, #3
    and     r1, r7, #7
    movs    r2, #1
    lsl     r2, r2, r1
    add     r3, r4, #OS_RX_BITMAP
    ldrb    r12, [r3, r0]
    tst     r12, r2
    bne     .Lreq_ret_zero          /* already received */

    /* Lazy sector erase for [first_sec .. last_sec] */
    lsrs    r9, r8, #12             /* first_sec = offset >> 12 */
    adds    r0, r8, r11
    subs    r0, r0, #1
    lsrs    r6, r0, #12             /* last_sec */
.Ldat_erase_loop:
    cmp     r9, r6
    bhi     .Ldat_write
    lsrs    r0, r9, #3
    and     r1, r9, #7
    movs    r2, #1
    lsl     r2, r2, r1
    add     r3, r4, #OS_ERASED_BITMAP
    ldrb    r12, [r3, r0]
    tst     r12, r2
    bne     .Ldat_erase_next
    /* Erase sector at base_offset + (sec << 12) */
    push    {r0-r3}
    ldr     r0, [r4, #OS_CTX]
    ldr     r1, [r4, #OS_BASE_OFFSET]
    add     r1, r1, r9, lsl #12
    mov     r2, #OTA_SECTOR_SIZE
    ldr     r12, [r10, #VT_ERASE]
    blx     r12
    mov     r12, r0
    pop     {r0-r3}
    cmp     r12, #0
    beq     .Lreq_ret_zero
    ldrb    r12, [r3, r0]
    orr     r12, r12, r2
    strb    r12, [r3, r0]
.Ldat_erase_next:
    adds    r9, r9, #1
    b       .Ldat_erase_loop

.Ldat_write:
    /* Write chunk (word-padded with 0xFF if last chunk not 4B-aligned) */
    adds    r2, r5, #2              /* data ptr */
    mov     r3, r11                 /* write_len */
    tst     r3, #3
    beq     .Ldat_do_write
    cmp     r3, #156
    bhi     .Lreq_ret_zero
    add     r0, sp, #40             /* pad_chunk[160] */
    movs    r1, #0
.Ldat_pad_cp:
    cmp     r1, r11
    bhs     .Ldat_pad_ff
    ldrb    r12, [r2, r1]
    strb    r12, [r0, r1]
    adds    r1, r1, #1
    b       .Ldat_pad_cp
.Ldat_pad_ff:
    adds    r3, r11, #3
    bic     r3, r3, #3
    movs    r12, #0xFF
.Ldat_pad_fill:
    cmp     r1, r3
    bhs     .Ldat_pad_ready
    strb    r12, [r0, r1]
    adds    r1, r1, #1
    b       .Ldat_pad_fill
.Ldat_pad_ready:
    add     r2, sp, #40

.Ldat_do_write:
    ldr     r0, [r4, #OS_CTX]
    ldr     r1, [r4, #OS_BASE_OFFSET]
    adds    r1, r1, r8              /* base_offset + offset */
    ldr     r12, [r10, #VT_WRITE]
    blx     r12
    cmp     r0, #0
    beq     .Lreq_ret_zero

    /* Mark chunk received in rx_bitmap and increment received_count */
    lsrs    r0, r7, #3
    and     r1, r7, #7
    movs    r2, #1
    lsl     r2, r2, r1
    add     r3, r4, #OS_RX_BITMAP
    ldrb    r12, [r3, r0]
    orr     r12, r12, r2
    strb    r12, [r3, r0]
    ldr     r0, [r4, #OS_RECEIVED_CNT]
    adds    r0, r0, #1
    str     r0, [r4, #OS_RECEIVED_CNT]
    ldr     r1, [r4, #OS_CHUNK_SIZE]
    mul     r0, r0, r1
    ldr     r1, [r4, #OS_SIZE]
    cmp     r0, r1
    it      hi
    movhi   r0, r1
    ldr     r1, =g_ui_ota_done;  str r0, [r1]
    movs    r0, #OTA_UI_RECEIVING
    ldr     r1, =g_ui_ota_state; str r0, [r1]
    b       .Lreq_ret_zero

/* ============================================================================
 * REQ_TYPE_OTA_STATUS (0xF2)
 *   in: [from u16] -> [status 1][received u16][total u16][n 1][missing u16 x n]
 * ============================================================================ */
.Lreq_status:
    cmp     r9, #0
    beq     .Lreq_ret_zero
    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #1
    beq     .Lst_active
    movs    r0, #OTA_ERR_NO_SESSION
    strb    r0, [r8, #0]
    movs    r0, #1
    b       .Lreq_ret

.Lst_active:
    cmp     r9, #6
    blo     .Lreq_ret_zero
    movs    r7, #0                  /* from */
    cmp     r6, #2
    blo     .Lst_hdr
    mov     r0, r5
    bl      ota_read_u16
    mov     r7, r0
.Lst_hdr:
    movs    r0, #OTA_ERR_OK
    strb    r0, [r8, #0]
    adds    r0, r8, #1
    ldr     r1, [r4, #OS_RECEIVED_CNT]
    bl      ota_write_u16
    adds    r0, r8, #3
    ldr     r1, [r4, #OS_TOTAL_CHUNKS]
    bl      ota_write_u16

    movs    r10, #0                 /* n = 0 */
    ldr     r11, [r4, #OS_TOTAL_CHUNKS]
    adds    r5, r8, #6              /* missing write ptr */
    add     r6, r4, #OS_RX_BITMAP

.Lst_scan:
    cmp     r7, r11
    bhs     .Lst_done
    cmp     r10, #OTA_MAX_MISSING
    bhs     .Lst_done
    /* Check out_cap room for 2 more bytes */
    adds    r0, r5, #2
    subs    r0, r0, r8
    cmp     r0, r9
    bhi     .Lst_done

    lsrs    r0, r7, #3
    and     r1, r7, #7
    ldrb    r2, [r6, r0]
    lsr     r2, r2, r1
    tst     r2, #1
    bne     .Lst_next
    mov     r0, r5
    mov     r1, r7
    bl      ota_write_u16
    adds    r5, r5, #2
    adds    r10, r10, #1
.Lst_next:
    adds    r7, r7, #1
    b       .Lst_scan

.Lst_done:
    strb    r10, [r8, #5]           /* n */
    subs    r0, r5, r8              /* 6 + 2 * n */
    b       .Lreq_ret

/* ============================================================================
 * REQ_TYPE_OTA_COMMIT (0xF3)
 *   in: [flags u8 (optional; bit0 = OTA_COMMIT_ALLOW_NO_ROLLBACK)]
 *   out: [status u8]
 * ============================================================================ */
.Lreq_commit:
    cmp     r9, #0
    beq     .Lreq_ret_zero
    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #2
    bne     .Lcm_chk_act
    movs    r0, #OTA_ERR_INSTALLED
    b       .Lcm_reply
.Lcm_chk_act:
    cmp     r0, #1
    bne     .Lcm_no_sess
    ldr     r10, [r4, #OS_VT]
    cmp     r10, #0
    beq     .Lcm_no_target

    /* All chunks received? */
    ldr     r0, [r4, #OS_RECEIVED_CNT]
    ldr     r1, [r4, #OS_TOTAL_CHUNKS]
    cmp     r0, r1
    bne     .Lcm_incomplete

    /* Transition UI to OTA_UI_VERIFYING */
    ldr     r0, [r4, #OS_SIZE]
    ldr     r1, =g_ui_ota_done;  str r0, [r1]
    movs    r0, #OTA_UI_VERIFYING
    ldr     r1, =g_ui_ota_state; str r0, [r1]

    /* Parse optional allow_no_rollback flag (#25) */
    movs    r7, #0
    cbz     r6, .Lcm_chk_zlib
    ldrb    r0, [r5, #0]
    and     r7, r0, #OTA_COMMIT_ALLOW_NO_ROLLBACK

.Lcm_chk_zlib:
    ldrb    r0, [r4, #OS_FLAGS]
    tst     r0, #OTA_FLAG_ZLIB
    beq     .Lcm_verify

    /* Locate scratch buffer (external if provided, else static 16KB .bss) */
    ldr     r5, [r4, #OS_SCRATCH_BUF]
    ldr     r6, [r4, #OS_SCRATCH_CAP]
    cbnz    r5, .Lcm_buf_ok
    ldr     r5, =.Lota_work_buf
    movw    r6, #OTA_WORK_CAP
.Lcm_buf_ok:

    /* Read compressed bytes from slot base_offset into scratch[0..size] */
    ldr     r11, [r4, #OS_SIZE]
    adds    r1, r11, #3
    bic     r1, r1, #3              /* aligned comp_size */
    cmp     r1, r6
    bhi     .Lcm_too_large

    push    {r1, r12}
    ldr     r0, [r4, #OS_CTX]
    ldr     r1, [r4, #OS_BASE_OFFSET]
    mov     r2, r5
    mov     r3, r11
    ldr     r12, [r10, #VT_READ]
    blx     r12
    pop     {r1, r12}
    cmp     r0, #0
    beq     .Lcm_flash_err

    ldrb    r0, [r4, #OS_FLAGS]
    tst     r0, #OTA_FLAG_DELTA
    bne     .Lcm_zlib_delta

    /* --- ZLIB-only decompress into scratch + aligned(size) --- */
    ldr     r3, [r4, #OS_RAW_SIZE]
    adds    r2, r1, r3
    cmp     r2, r6
    bhi     .Lcm_too_large

    adds    r2, r5, r1              /* decomp_out */
    push    {r2, r12}
    mov     r0, r5                  /* comp_in */
    mov     r1, r11                 /* comp_len */
    /* r2 = decomp_out, r3 = raw_size */
    bl      mc_zlib_decompress
    pop     {r2, r12}
    ldr     r3, [r4, #OS_RAW_SIZE]
    cmp     r0, r3
    bne     .Lcm_bad_image
    mov     r5, r2                  /* final image ptr */
    b       .Lcm_write_final

.Lcm_zlib_delta:
    /* --- ZLIB + bsdiff delta (zero-extra-RAM streaming reconstruction) ---
     * Step 1: inflate comp_buf (r5[0..r11], aligned r1) into r5 + r1 (cap = r6 - r1)
     * Step 2: stream bsdiff40 / raw bsdiff directly into staging flash [0..raw_size) */
    cmp     r1, r6
    bhs     .Lcm_too_large
    subs    r3, r6, r1              /* inflate_cap */
    adds    r2, r5, r1              /* patch_buf */
    push    {r2, r12}
    mov     r0, r5
    mov     r1, r11
    bl      mc_zlib_decompress
    pop     {r2, r12}
    cmp     r0, #0
    blt     .Lcm_bad_image

    mov     r1, r2                  /* patch_buf */
    mov     r2, r0                  /* patch_len */
    mov     r0, r4                  /* OtaSession *s */
    bl      ota_bsdiff_stream_slot0
    cmp     r0, #OTA_ERR_OK
    bne     .Lcm_reply
    b       .Lcm_verify

.Lcm_write_final:
    /* Erase sectors [0, align4096(raw_size)) and write image to slot offset 0 */
    ldr     r3, [r4, #OS_RAW_SIZE]
    movw    r1, #4095
    adds    r2, r3, r1
    bic     r2, r2, r1              /* erase_len */
    ldr     r0, [r4, #OS_CTX]
    movs    r1, #0
    ldr     r12, [r10, #VT_ERASE]
    blx     r12
    cmp     r0, #0
    beq     .Lcm_flash_err

    /* Pad tail to 4-byte multiple if needed and write in whole words */
    ldr     r3, [r4, #OS_RAW_SIZE]
    bic     r11, r3, #3             /* aligned prefix */
    cmp     r11, #0
    beq     .Lcm_wr_tail
    ldr     r0, [r4, #OS_CTX]
    movs    r1, #0
    mov     r2, r5
    mov     r3, r11
    ldr     r12, [r10, #VT_WRITE]
    blx     r12
    cmp     r0, #0
    beq     .Lcm_flash_err
.Lcm_wr_tail:
    ldr     r3, [r4, #OS_RAW_SIZE]
    subs    r2, r3, r11             /* rem = 0..3 */
    cbz     r2, .Lcm_verify
    mvn     r0, #0
    str     r0, [sp, #40]           /* 0xFFFFFFFF */
    movs    r1, #0
1:  adds    r12, r11, r1
    ldrb    r0, [r5, r12]
    add     r12, sp, #40
    strb    r0, [r12, r1]
    adds    r1, r1, #1
    cmp     r1, r2
    blo     1b
    ldr     r0, [r4, #OS_CTX]
    mov     r1, r11
    add     r2, sp, #40
    movs    r3, #4
    ldr     r12, [r10, #VT_WRITE]
    blx     r12
    cmp     r0, #0
    beq     .Lcm_flash_err

.Lcm_verify:
    /* Verify image in slot [0..raw_size) */
    mov     r0, r4
    ldr     r1, [r4, #OS_RAW_SIZE]
    bl      ota_verify_image
    cmp     r0, #0
    bne     .Lcm_reply

    /* Call vt->activate_with(ctx, raw_size, allow_no_rollback) */
    ldr     r0, [r4, #OS_CTX]
    ldr     r1, [r4, #OS_RAW_SIZE]
    mov     r2, r7                  /* allow_no_rollback */
    ldr     r12, [r10, #VT_ACTIVATE_WITH]
    blx     r12
    cmp     r0, #OTA_ERR_OK
    bne     .Lcm_reply              /* Keep session alive on NoRollbackSpace (#25/#47)! */

    /* Committed successfully! Transition to committed state, bump gen, clear owner */
    movs    r1, #2
    str     r1, [r4, #OS_STATE]
    movs    r1, #0
    str     r1, [r4, #OS_OWNER_ID]
    strb    r1, [r4, #OS_HAS_RELEASE]
    ldr     r2, =g_ui_ota_err;      str r1, [r2]
    ldr     r2, =g_ui_ota_decision; str r1, [r2]
    movs    r1, #OTA_UI_READY
    ldr     r2, =g_ui_ota_state;    str r1, [r2]
    ldr     r1, [r4, #OS_SESSION_GEN]
    adds    r1, r1, #1
    str     r1, [r4, #OS_SESSION_GEN]
    b       .Lcm_reply_ok

.Lcm_no_sess:
    movs    r0, #OTA_ERR_NO_SESSION
    b       .Lcm_reply
.Lcm_no_target:
    movs    r0, #OTA_ERR_NO_TARGET
    b       .Lcm_reply
.Lcm_incomplete:
    movs    r0, #OTA_ERR_INCOMPLETE
    b       .Lcm_reply
.Lcm_too_large:
    movs    r0, #OTA_ERR_TOO_LARGE
    b       .Lcm_reply
.Lcm_flash_err:
    movs    r0, #OTA_ERR_FLASH_ERROR
    b       .Lcm_reply
.Lcm_bad_image:
    movs    r0, #OTA_ERR_BAD_IMAGE
.Lcm_reply:
    ldr     r1, =g_ui_ota_err;   str r0, [r1]
    movs    r1, #OTA_UI_ERROR
    ldr     r2, =g_ui_ota_state; str r1, [r2]
.Lcm_reply_ok:
    strb    r0, [r8, #0]
    movs    r0, #1
    b       .Lreq_ret

/* ============================================================================
 * REQ_TYPE_OTA_ABORT (0xF4) -> [0]
 * ============================================================================ */
.Lreq_abort:
    cmp     r9, #0
    beq     .Lreq_ret_zero
    ldr     r0, [r4, #OS_STATE]
    cmp     r0, #2                  /* do not undo committed slot awaiting reboot */
    beq     .Lab_ok
    movs    r0, #0
    str     r0, [r4, #OS_STATE]
    str     r0, [r4, #OS_OWNER_ID]
    strh    r0, [r4, #OS_ENV_LEN]
    strb    r0, [r4, #OS_HAS_RELEASE]
    ldr     r1, =g_ui_ota_state;    str r0, [r1]
    ldr     r1, =g_ui_ota_done;     str r0, [r1]
    ldr     r1, =g_ui_ota_total;    str r0, [r1]
    ldr     r1, =g_ui_ota_err;      str r0, [r1]
    ldr     r1, =g_ui_ota_decision; str r0, [r1]
    ldr     r0, [r4, #OS_SESSION_GEN]
    adds    r0, r0, #1
    str     r0, [r4, #OS_SESSION_GEN]
.Lab_ok:
    movs    r0, #OTA_ERR_OK
    strb    r0, [r8, #0]
    movs    r0, #1
    b       .Lreq_ret

.Lreq_ret_zero:
    movs    r0, #0
.Lreq_ret:
    add     sp, sp, #204
    pop     {r4-r11, pc}
    .ltorg
    .size mc_ota_handle_req, . - mc_ota_handle_req
