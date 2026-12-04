/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Signed Firmware Releases (MCFW v1 Manifest & Ed25519 Envelope Verification)
 *
 * Port of C:\projects\meshcore_rust\crates\meshcore\src\release.rs.
 *
 * Exports:
 *   mc_release_parse_manifest(const u8 *buf, u32 len, ReleaseManifest *out)
 *       -> u32 (1=ok, 0=err)
 *   mc_release_verify_envelope(const u8 *env, u32 env_len,
 *                              const ReleasePolicy *pol, ReleaseManifest *out_m)
 *       -> u32 ota_err (OTA_ERR_OK=0, OTA_ERR_BAD_MANIFEST=14,
 *                       OTA_ERR_UNTRUSTED=11, OTA_ERR_WRONG_TARGET=12,
 *                       OTA_ERR_DOWNGRADE=13)
 *
 * Struct ReleaseManifest (84 bytes, 4-byte aligned):
 *   +0   u8     board
 *   +1   u8     role
 *   +2   u8     flags
 *   +3   u8     version_len (0..31)
 *   +4   u32    counter
 *   +8   u32    image_len
 *   +12  u32    issued
 *   +16  u8[32] image_sha256
 *   +48  u8[32] version (NUL-terminated UTF-8)
 *   +80  u32    manifest_wire_len (53 + version_len)
 *
 * Struct ReleasePolicy (24 bytes, 4-byte aligned):
 *   +0   const u8 *roots      (num_roots * 32B SHA-256 fingerprints)
 *   +4   u32       num_roots  (0..4)
 *   +8   const u8 *owners     (num_owners * 32B SHA-256 fingerprints)
 *   +12  u32       num_owners (0..4)
 *   +16  u8        board
 *   +17  u8        role
 *   +18  u16       _pad
 *   +20  u32       min_counter
 * ============================================================================ */

    .include "meshcore_consts.inc"

    .equ RM_OFF_BOARD,      0
    .equ RM_OFF_ROLE,       1
    .equ RM_OFF_FLAGS,      2
    .equ RM_OFF_VER_LEN,    3
    .equ RM_OFF_COUNTER,    4
    .equ RM_OFF_IMAGE_LEN,  8
    .equ RM_OFF_ISSUED,     12
    .equ RM_OFF_SHA256,     16
    .equ RM_OFF_VERSION,    48
    .equ RM_OFF_WIRE_LEN,   80

    .equ RP_OFF_ROOTS,      0
    .equ RP_OFF_NUM_ROOTS,  4
    .equ RP_OFF_OWNERS,     8
    .equ RP_OFF_NUM_OWNERS, 12
    .equ RP_OFF_BOARD,      16
    .equ RP_OFF_ROLE,       17
    .equ RP_OFF_MIN_CTR,    20
    .equ OTA_ERR_NOT_OWNER, 15

    .section .rodata.release, "a", @progbits
    .balign 4
mcfw_magic:
    .ascii "MCFW"
mcfw_sig_prefix:
    .ascii "MCFW-SIG"

/* ============================================================================
 * mc_release_parse_manifest(const u8 *buf, u32 len, ReleaseManifest *out) -> u32
 *   Wire layout:
 *     0..4  : "MCFW"
 *     4     : format = 1 (MCFW_FORMAT)
 *     5     : board
 *     6     : role
 *     7     : flags
 *     8..12 : counter (u32 LE)
 *     12..16: image_len (u32 LE)
 *     16..48: image_sha256 (32B)
 *     48..52: issued (u32 LE)
 *     52    : version_len (u8, <= 31)
 *     53..  : version (UTF-8)
 * ============================================================================ */
    .section .text.mc_release_parse_manifest, "ax", @progbits
    .balign 4
    .globl mc_release_parse_manifest
    .type mc_release_parse_manifest, @function
mc_release_parse_manifest:
    /* Need at least MCFW_FIXED_LEN (53) bytes */
    li   t0, MCFW_FIXED_LEN
    bltu a1, t0, .Lrpm_err

    /* Check magic "MCFW" and format == 1 */
    lbu  t0, 0(a0)
    li   t1, 'M'
    bne  t0, t1, .Lrpm_err
    lbu  t0, 1(a0)
    li   t1, 'C'
    bne  t0, t1, .Lrpm_err
    lbu  t0, 2(a0)
    li   t1, 'F'
    bne  t0, t1, .Lrpm_err
    lbu  t0, 3(a0)
    li   t1, 'W'
    bne  t0, t1, .Lrpm_err
    lbu  t0, 4(a0)
    li   t1, MCFW_FORMAT
    bne  t0, t1, .Lrpm_err

    /* Check version_len <= 31 and len >= 53 + version_len */
    lbu  t2, 52(a0)             /* vlen */
    li   t1, MCFW_VERSION_MAX
    bgtu t2, t1, .Lrpm_err
    addi t3, t2, MCFW_FIXED_LEN /* total manifest wire len */
    bltu a1, t3, .Lrpm_err

    /* Validate UTF-8 of version string at buf + 53, len = vlen */
    addi t0, a0, MCFW_FIXED_LEN
    add  t1, t0, t2             /* ver_end */
.Lrpm_utf8:
    bgeu t0, t1, .Lrpm_utf8_ok
    lbu  t4, 0(t0)
    li   t5, 0x80
    bltu t4, t5, .Lrpm_u1       /* ASCII 0x00..0x7F */
    li   t5, 0xC2
    bltu t4, t5, .Lrpm_err      /* continuation or overlong 0xC0..0xC1 */
    li   t5, 0xE0
    bltu t4, t5, .Lrpm_u2       /* 2-byte 0xC2..0xDF */
    li   t5, 0xF0
    bltu t4, t5, .Lrpm_u3       /* 3-byte 0xE0..0xEF */
    li   t5, 0xF5
    bltu t4, t5, .Lrpm_u4       /* 4-byte 0xF0..0xF4 */
    j    .Lrpm_err

.Lrpm_u1:
    addi t0, t0, 1
    j    .Lrpm_utf8

.Lrpm_u2:
    addi t5, t0, 2
    bgtu t5, t1, .Lrpm_err
    lbu  t5, 1(t0)
    andi t5, t5, 0xC0
    li   t6, 0x80
    bne  t5, t6, .Lrpm_err
    addi t0, t0, 2
    j    .Lrpm_utf8

.Lrpm_u3:
    addi t5, t0, 3
    bgtu t5, t1, .Lrpm_err
    lbu  t5, 1(t0)
    lbu  t6, 2(t0)
    andi a3, t5, 0xC0
    li   a4, 0x80
    bne  a3, a4, .Lrpm_err
    andi a3, t6, 0xC0
    bne  a3, a4, .Lrpm_err
    /* Reject overlong E0 80..9F and UTF-16 surrogates ED A0..BF */
    li   a3, 0xE0
    bne  t4, a3, 1f
    li   a4, 0xA0
    bltu t5, a4, .Lrpm_err
1:
    li   a3, 0xED
    bne  t4, a3, 2f
    li   a4, 0xA0
    bgeu t5, a4, .Lrpm_err
2:
    addi t0, t0, 3
    j    .Lrpm_utf8

.Lrpm_u4:
    addi t5, t0, 4
    bgtu t5, t1, .Lrpm_err
    lbu  t5, 1(t0)
    lbu  t6, 2(t0)
    lbu  a3, 3(t0)
    li   a4, 0x80
    andi a5, t5, 0xC0
    bne  a5, a4, .Lrpm_err
    andi a5, t6, 0xC0
    bne  a5, a4, .Lrpm_err
    andi a5, a3, 0xC0
    bne  a5, a4, .Lrpm_err
    li   a3, 0xF0
    bne  t4, a3, 3f
    li   a4, 0x90
    bltu t5, a4, .Lrpm_err
3:
    li   a3, 0xF4
    bne  t4, a3, 4f
    li   a4, 0x90
    bgeu t5, a4, .Lrpm_err
4:
    addi t0, t0, 4
    j    .Lrpm_utf8

.Lrpm_utf8_ok:
    /* Populate ReleaseManifest out (a2) */
    lbu  t0, 5(a0)
    sb   t0, RM_OFF_BOARD(a2)
    lbu  t0, 6(a0)
    sb   t0, RM_OFF_ROLE(a2)
    lbu  t0, 7(a0)
    sb   t0, RM_OFF_FLAGS(a2)
    sb   t2, RM_OFF_VER_LEN(a2)

    /* Unaligned-safe LE u32 reads for counter (+8), image_len (+12), issued (+48) */
    lbu  t0,  8(a0)
    lbu  t1,  9(a0)
    lbu  t4, 10(a0)
    lbu  t5, 11(a0)
    slli t1, t1, 8
    slli t4, t4, 16
    slli t5, t5, 24
    or   t0, t0, t1
    or   t4, t4, t5
    or   t0, t0, t4
    sw   t0, RM_OFF_COUNTER(a2)

    lbu  t0, 12(a0)
    lbu  t1, 13(a0)
    lbu  t4, 14(a0)
    lbu  t5, 15(a0)
    slli t1, t1, 8
    slli t4, t4, 16
    slli t5, t5, 24
    or   t0, t0, t1
    or   t4, t4, t5
    or   t0, t0, t4
    sw   t0, RM_OFF_IMAGE_LEN(a2)

    lbu  t0, 48(a0)
    lbu  t1, 49(a0)
    lbu  t4, 50(a0)
    lbu  t5, 51(a0)
    slli t1, t1, 8
    slli t4, t4, 16
    slli t5, t5, 24
    or   t0, t0, t1
    or   t4, t4, t5
    or   t0, t0, t4
    sw   t0, RM_OFF_ISSUED(a2)

    /* Copy 32-byte image_sha256 from buf+16 to out+16 */
    addi t0, a0, 16
    addi t1, a2, RM_OFF_SHA256
    li   t4, 32
.Lrpm_sha:
    lbu  t5, 0(t0)
    sb   t5, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t4, t4, -1
    bnez t4, .Lrpm_sha

    /* Copy version string (vlen bytes) + zero-pad rest of 32-byte buffer */
    addi t0, a0, MCFW_FIXED_LEN
    addi t1, a2, RM_OFF_VERSION
    mv   t4, t2
    beqz t4, .Lrpm_vpad
.Lrpm_vcpy:
    lbu  t5, 0(t0)
    sb   t5, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t4, t4, -1
    bnez t4, .Lrpm_vcpy
.Lrpm_vpad:
    li   t4, 32
    sub  t4, t4, t2
.Lrpm_vpad_loop:
    sb   zero, 0(t1)
    addi t1, t1, 1
    addi t4, t4, -1
    bnez t4, .Lrpm_vpad_loop

    sw   t3, RM_OFF_WIRE_LEN(a2)
    li   a0, 1
    ret

.Lrpm_err:
    li   a0, 0
    ret
    .size mc_release_parse_manifest, .-mc_release_parse_manifest

/* ============================================================================
 * mc_release_verify_envelope(const u8 *env, u32 env_len,
 *                            const ReleasePolicy *pol, ReleaseManifest *out_m)
 *                            -> u32 ota_err
 *   a0 = env
 *   a1 = env_len
 *   a2 = pol
 *   a3 = out_m
 *
 * Stack frame (192 bytes, 16-byte aligned):
 *   +0..+95   : signed_msg[96] ("MCFW-SIG" || manifest, max 8 + 84 = 92 bytes)
 *   +96..+127 : fp_buf[32] (SHA-256 fingerprint of signer pubkey)
 *   +128..+191: saved ra, s0..s11 (13 words = 52B + 12B pad)
 * ============================================================================ */
    .equ RVE_MSG_OFF,   0
    .equ RVE_FP_OFF,    96
    .equ RVE_SAVED,     128
    .equ RVE_FRAME,     192

    .section .text.mc_release_verify_envelope, "ax", @progbits
    .balign 4
    .globl mc_release_verify_envelope
    .type mc_release_verify_envelope, @function
mc_release_verify_envelope:
    addi sp, sp, -RVE_FRAME
    sw   ra,  (RVE_SAVED +  0)(sp)
    sw   s0,  (RVE_SAVED +  4)(sp)
    sw   s1,  (RVE_SAVED +  8)(sp)
    sw   s2,  (RVE_SAVED + 12)(sp)
    sw   s3,  (RVE_SAVED + 16)(sp)
    sw   s4,  (RVE_SAVED + 20)(sp)
    sw   s5,  (RVE_SAVED + 24)(sp)
    sw   s6,  (RVE_SAVED + 28)(sp)
    sw   s7,  (RVE_SAVED + 32)(sp)
    sw   s8,  (RVE_SAVED + 36)(sp)
    sw   s9,  (RVE_SAVED + 40)(sp)
    sw   s10, (RVE_SAVED + 44)(sp)
    sw   s11, (RVE_SAVED + 48)(sp)

    mv   s0, a0                 /* env */
    mv   s1, a1                 /* env_len */
    mv   s2, a2                 /* pol */
    mv   s3, a3                 /* out_m */

    /* 1. Parse manifest */
    mv   a0, s0
    mv   a1, s1
    mv   a2, s3
    call mc_release_parse_manifest
    beqz a0, .Lrve_bad_manifest

    /* 2. Check signature count and exact envelope length */
    lw   s4, RM_OFF_WIRE_LEN(s3) /* mlen (53..84) */
    bgeu s4, s1, .Lrve_bad_manifest
    add  t0, s0, s4
    lbu  s5, 0(t0)              /* n_sigs */
    li   t1, MCFW_MAX_SIGNATURES
    bgtu s5, t1, .Lrve_bad_manifest

    /* expected_len = mlen + 1 + n_sigs * 96 */
    li   t1, 96
    mul  t2, s5, t1
    addi t2, t2, 1
    add  t2, t2, s4
    bne  t2, s1, .Lrve_bad_manifest

    /* 3. Build signed_msg = "MCFW-SIG" || env[0..mlen] on stack */
    la   t0, mcfw_sig_prefix
    addi t1, sp, RVE_MSG_OFF
    li   t2, 8
1:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, 1b

    mv   t0, s0
    mv   t2, s4
2:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, 2b

    addi s6, s4, 8              /* signed_msg_len = 8 + mlen */

    /* 4. Verify each signature entry via mc_ed25519_verify + check fingerprints */
    li   s7, 0                  /* root_ok = 0 */
    lw   t0, RP_OFF_NUM_OWNERS(s2)
    seqz s8, t0                 /* owner_ok = (num_owners == 0) ? 1 : 0 */
    li   s9, 0                  /* i = 0 */
    add  s10, s0, s4
    addi s10, s10, 1            /* entry_ptr = env + mlen + 1 */

.Lrve_sig_loop:
    bgeu s9, s5, .Lrve_sig_done

    /* mc_ed25519_verify(pub32, signed_msg, signed_msg_len, sig64) */
    mv   a0, s10                /* pub32 */
    addi a1, sp, RVE_MSG_OFF    /* signed_msg */
    mv   a2, s6                 /* signed_msg_len */
    addi a3, s10, 32            /* sig64 */
    call mc_ed25519_verify
    beqz a0, .Lrve_sig_next     /* invalid signature -> ignore */

    /* Valid Ed25519 signature! Compute fp = SHA-256(pub32) */
    mv   a0, s10
    li   a1, 32
    addi a2, sp, RVE_FP_OFF
    call mc_sha256

    /* Check fp against pinned roots */
    bnez s7, .Lrve_chk_owners
    lw   a0, RP_OFF_ROOTS(s2)
    lw   a1, RP_OFF_NUM_ROOTS(s2)
    addi a2, sp, RVE_FP_OFF
    jal  ra, .Lfp_in_list
    or   s7, s7, a0

.Lrve_chk_owners:
    bnez s8, .Lrve_sig_next
    lw   a0, RP_OFF_OWNERS(s2)
    lw   a1, RP_OFF_NUM_OWNERS(s2)
    addi a2, sp, RVE_FP_OFF
    jal  ra, .Lfp_in_list
    or   s8, s8, a0

.Lrve_sig_next:
    addi s10, s10, 96
    addi s9, s9, 1
    j    .Lrve_sig_loop

.Lrve_sig_done:
    /* 5. Enforce trust policy, target board/role, and anti-downgrade */
    beqz s7, .Lrve_untrusted
    beqz s8, .Lrve_not_owner

    lbu  t0, RM_OFF_BOARD(s3)
    lbu  t1, RP_OFF_BOARD(s2)
    bne  t0, t1, .Lrve_wrong_target
    lbu  t0, RM_OFF_ROLE(s3)
    lbu  t1, RP_OFF_ROLE(s2)
    bne  t0, t1, .Lrve_wrong_target

    lw   t0, RM_OFF_COUNTER(s3)
    lw   t1, RP_OFF_MIN_CTR(s2)
    bltu t0, t1, .Lrve_downgrade

    li   a0, OTA_ERR_OK
    j    .Lrve_ret

.Lrve_bad_manifest:
    li   a0, OTA_ERR_BAD_MANIFEST
    j    .Lrve_ret

.Lrve_untrusted:
    li   a0, OTA_ERR_UNTRUSTED
    j    .Lrve_ret

.Lrve_not_owner:
    li   a0, OTA_ERR_NOT_OWNER
    j    .Lrve_ret

.Lrve_wrong_target:
    li   a0, OTA_ERR_WRONG_TARGET
    j    .Lrve_ret

.Lrve_downgrade:
    li   a0, OTA_ERR_DOWNGRADE

.Lrve_ret:
    lw   ra,  (RVE_SAVED +  0)(sp)
    lw   s0,  (RVE_SAVED +  4)(sp)
    lw   s1,  (RVE_SAVED +  8)(sp)
    lw   s2,  (RVE_SAVED + 12)(sp)
    lw   s3,  (RVE_SAVED + 16)(sp)
    lw   s4,  (RVE_SAVED + 20)(sp)
    lw   s5,  (RVE_SAVED + 24)(sp)
    lw   s6,  (RVE_SAVED + 28)(sp)
    lw   s7,  (RVE_SAVED + 32)(sp)
    lw   s8,  (RVE_SAVED + 36)(sp)
    lw   s9,  (RVE_SAVED + 40)(sp)
    lw   s10, (RVE_SAVED + 44)(sp)
    lw   s11, (RVE_SAVED + 48)(sp)
    addi sp, sp, RVE_FRAME
    ret

/* Leaf helper: .Lfp_in_list(a0=list, a1=count, a2=fp32) -> a0 (1=found, 0=no) */
.Lfp_in_list:
    beqz a1, .Lfp_no
    beqz a0, .Lfp_no
    li   t0, 0                  /* idx = 0 */
.Lfp_outer:
    li   t1, 0                  /* byte = 0 */
    li   t2, 0                  /* diff = 0 (constant-time compare) */
    li   t3, 32
.Lfp_cmp:
    add  t4, a0, t1
    lbu  t4, 0(t4)
    add  t5, a2, t1
    lbu  t5, 0(t5)
    xor  t4, t4, t5
    or   t2, t2, t4
    addi t1, t1, 1
    bltu t1, t3, .Lfp_cmp
    beqz t2, .Lfp_yes
    addi a0, a0, 32
    addi t0, t0, 1
    bltu t0, a1, .Lfp_outer
.Lfp_no:
    li   a0, 0
    ret
.Lfp_yes:
    li   a0, 1
    ret
    .size mc_release_verify_envelope, .-mc_release_verify_envelope
