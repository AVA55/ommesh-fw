/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) Signed Release Verification
 * Port of C:\projects\meshcore_rust\crates\meshcore\src\release.rs
 *
 * Uses REAL arch/arm/crypto/ed25519.S (mc_ed25519_verify) and
 * arch/arm/crypto/sha256.S (mc_sha256).
 *
 * Struct ReleaseManifest (96 bytes, 4-byte aligned):
 *   +0   u8     board
 *   +1   u8     role
 *   +2   u8     flags
 *   +3   u8     version_len         (0..=31)
 *   +4   u32    counter
 *   +8   u32    image_len
 *   +12  u32    issued
 *   +16  u8[32] image_sha256
 *   +48  u8[32] version             (NUL-padded)
 *   +80  u32    manifest_wire_len   (53 + version_len)
 *   +84  u8[12] _reserved
 *
 * Struct ReleasePolicy (24 bytes, 4-byte aligned):
 *   +0   const u8 *roots            (roots_count * 32B SHA-256 fingerprints)
 *   +4   u32       roots_count      (0..=4)
 *   +8   const u8 *owners           (owners_count * 32B SHA-256 fingerprints)
 *   +12  u32       owners_count     (0..=4)
 *   +16  u8        board
 *   +17  u8        role
 *   +18  u16       _pad
 *   +20  u32       min_counter
 *
 * Exported functions:
 *   u32 mc_release_parse_manifest(const u8 *buf, u32 len, ReleaseManifest *out)
 *   u32 mc_release_verify_envelope(const u8 *env, u32 env_len,
 *                                  const ReleasePolicy *pol, ReleaseManifest *out_m)
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

    .equ RM_OFF_BOARD,          0
    .equ RM_OFF_ROLE,           1
    .equ RM_OFF_FLAGS,          2
    .equ RM_OFF_VER_LEN,        3
    .equ RM_OFF_COUNTER,        4
    .equ RM_OFF_IMAGE_LEN,      8
    .equ RM_OFF_ISSUED,         12
    .equ RM_OFF_SHA256,         16
    .equ RM_OFF_VERSION,        48
    .equ RM_OFF_WIRE_LEN,       80
    .equ RM_STRUCT_SIZE,        96

    .equ RP_OFF_ROOTS,          0
    .equ RP_OFF_ROOTS_CNT,      4
    .equ RP_OFF_OWNERS,         8
    .equ RP_OFF_OWNERS_CNT,     12
    .equ RP_OFF_BOARD,          16
    .equ RP_OFF_ROLE,           17
    .equ RP_OFF_MIN_COUNTER,    20

    .equ MCFW_SIG_ENTRY_SIZE,   96      /* 32B pub + 64B sig */
    .equ OTA_ERR_NOT_OWNER,     15

    .section .rodata.release_consts, "a", %progbits
    .balign 4
.Lmcfw_magic:
    .ascii "MCFW"
.Lmcfw_sig_prefix:
    .ascii "MCFW-SIG"

/* ============================================================================
 * Internal: u32 read_le32_unaligned(const u8 *p)
 * ============================================================================ */
    .section .text.rel_helpers, "ax", %progbits
    .thumb_func
    .type rel_read_u32, %function
rel_read_u32:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    ldrb    r12, [r0, #3]
    orr     r1, r1, r2, lsl #8
    orr     r1, r1, r3, lsl #16
    orr     r0, r1, r12, lsl #24
    bx      lr
    .size rel_read_u32, . - rel_read_u32

/* Internal: u32 fp_in_list(const u8 *fp32, const u8 *list, u32 count) -> 1 or 0 */
    .thumb_func
    .type rel_fp_in_list, %function
rel_fp_in_list:
    push    {r4-r7, lr}
    cbz     r1, .Lfp_no
    cbz     r2, .Lfp_no
.Lfp_next:
    movs    r3, #0                  /* diff acc */
    movs    r4, #0                  /* byte idx */
.Lfp_cmp:
    ldrb    r5, [r0, r4]
    ldrb    r6, [r1, r4]
    eor     r5, r5, r6
    orr     r3, r3, r5
    adds    r4, r4, #1
    cmp     r4, #32
    blo     .Lfp_cmp
    cbz     r3, .Lfp_yes
    adds    r1, r1, #32
    subs    r2, r2, #1
    bne     .Lfp_next
.Lfp_no:
    movs    r0, #0
    pop     {r4-r7, pc}
.Lfp_yes:
    movs    r0, #1
    pop     {r4-r7, pc}
    .size rel_fp_in_list, . - rel_fp_in_list

/* ============================================================================
 * u32 mc_release_parse_manifest(const u8 *buf, u32 len, ReleaseManifest *out)
 *   Wire layout (LE):
 *     +0..3   "MCFW"
 *     +4      format (== 1)
 *     +5      board
 *     +6      role
 *     +7      flags
 *     +8..11  counter (u32 LE)
 *     +12..15 image_len (u32 LE)
 *     +16..47 image_sha256 (32B)
 *     +48..51 issued (u32 LE)
 *     +52     ver_len (<= 31)
 *     +53..   version (ver_len bytes)
 *   Returns 1 on success, 0 on error.
 * ============================================================================ */
    .section .text.mc_release_parse_manifest, "ax", %progbits
    .global mc_release_parse_manifest
    .thumb_func
    .type mc_release_parse_manifest, %function
mc_release_parse_manifest:
    push    {r4-r7, lr}
    mov     r4, r0                  /* buf */
    mov     r5, r1                  /* len */
    mov     r6, r2                  /* out */

    cmp     r4, #0
    beq     .Lpm_err
    cmp     r6, #0
    beq     .Lpm_err
    cmp     r5, #MCFW_FIXED_LEN     /* >= 53 */
    blo     .Lpm_err

    /* Check "MCFW" magic */
    ldrb    r0, [r4, #0]
    cmp     r0, #'M'
    bne     .Lpm_err
    ldrb    r0, [r4, #1]
    cmp     r0, #'C'
    bne     .Lpm_err
    ldrb    r0, [r4, #2]
    cmp     r0, #'F'
    bne     .Lpm_err
    ldrb    r0, [r4, #3]
    cmp     r0, #'W'
    bne     .Lpm_err

    /* Check format == 1 */
    ldrb    r0, [r4, #4]
    cmp     r0, #MCFW_FORMAT
    bne     .Lpm_err

    /* Check version_len <= 31 and 53 + ver_len <= len */
    ldrb    r7, [r4, #52]           /* ver_len */
    cmp     r7, #MCFW_VERSION_MAX
    bhi     .Lpm_err
    adds    r0, r7, #MCFW_FIXED_LEN
    cmp     r0, r5
    bhi     .Lpm_err

    /* Zero out struct (96 bytes = 24 words) */
    movs    r1, #0
    movs    r2, #0
.Lpm_zero:
    str     r1, [r6, r2]
    adds    r2, r2, #4
    cmp     r2, #RM_STRUCT_SIZE
    blo     .Lpm_zero

    /* Store wire len */
    str     r0, [r6, #RM_OFF_WIRE_LEN]

    /* Copy board, role, flags, ver_len */
    ldrb    r0, [r4, #5]
    strb    r0, [r6, #RM_OFF_BOARD]
    ldrb    r0, [r4, #6]
    strb    r0, [r6, #RM_OFF_ROLE]
    ldrb    r0, [r4, #7]
    strb    r0, [r6, #RM_OFF_FLAGS]
    strb    r7, [r6, #RM_OFF_VER_LEN]

    /* Parse counter (+8), image_len (+12), issued (+48) */
    adds    r0, r4, #8
    bl      rel_read_u32
    str     r0, [r6, #RM_OFF_COUNTER]

    adds    r0, r4, #12
    bl      rel_read_u32
    str     r0, [r6, #RM_OFF_IMAGE_LEN]

    adds    r0, r4, #48
    bl      rel_read_u32
    str     r0, [r6, #RM_OFF_ISSUED]

    /* Copy image_sha256 (32 bytes from buf+16 to out+16) */
    movs    r1, #0
.Lpm_sha:
    adds    r2, r1, #16
    ldrb    r0, [r4, r2]
    strb    r0, [r6, r2]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     .Lpm_sha

    /* Copy version string (ver_len bytes from buf+53 to out+48), already NUL-padded */
    movs    r1, #0
.Lpm_ver:
    cmp     r1, r7
    bhs     .Lpm_ok
    adds    r2, r1, #MCFW_FIXED_LEN
    ldrb    r0, [r4, r2]
    adds    r3, r1, #RM_OFF_VERSION
    strb    r0, [r6, r3]
    adds    r1, r1, #1
    b       .Lpm_ver

.Lpm_ok:
    movs    r0, #1
    pop     {r4-r7, pc}
.Lpm_err:
    movs    r0, #0
    pop     {r4-r7, pc}
    .size mc_release_parse_manifest, . - mc_release_parse_manifest

/* ============================================================================
 * u32 mc_release_verify_envelope(const u8 *env, u32 env_len,
 *                                const ReleasePolicy *pol, ReleaseManifest *out_m)
 *   Returns OTA_ERR_* (0 = OTA_ERR_OK).
 *
 *   Stack frame (140 bytes + 36 saved = 176, 8-byte aligned):
 *     [sp + 0..95]    signed_msg ("MCFW-SIG" || manifest, max 8 + 84 = 92B)
 *     [sp + 96..127]  fp[32] (SHA-256 of signer public key)
 *     [sp + 128]      root_ok (u32)
 *     [sp + 132]      owner_ok (u32)
 *     [sp + 136]      signed_msg_len (u32)
 * ============================================================================ */
    .section .text.mc_release_verify_envelope, "ax", %progbits
    .global mc_release_verify_envelope
    .thumb_func
    .type mc_release_verify_envelope, %function
mc_release_verify_envelope:
    push    {r4-r11, lr}
    sub     sp, sp, #140            /* 36 + 140 = 176 (8B aligned) */

    mov     r4, r0                  /* env */
    mov     r5, r1                  /* env_len */
    mov     r6, r2                  /* pol */
    mov     r7, r3                  /* out_m */

    cmp     r4, #0
    beq     .Lve_bad_manifest
    cmp     r6, #0
    beq     .Lve_bad_manifest
    cmp     r7, #0
    beq     .Lve_bad_manifest

    /* 1. Parse manifest */
    mov     r0, r4
    mov     r1, r5
    mov     r2, r7
    bl      mc_release_parse_manifest
    cmp     r0, #0
    beq     .Lve_bad_manifest

    ldr     r8, [r7, #RM_OFF_WIRE_LEN] /* mlen */
    cmp     r8, r5
    bhs     .Lve_bad_manifest

    /* 2. Parse signature count n */
    ldrb    r9, [r4, r8]            /* n */
    cmp     r9, #MCFW_MAX_SIGNATURES
    bhi     .Lve_bad_manifest

    /* Check mlen + 1 + n * 96 <= env_len */
    movs    r0, #MCFW_SIG_ENTRY_SIZE
    mul     r0, r9, r0
    adds    r0, r0, #1
    adds    r0, r0, r8
    cmp     r0, r5
    bhi     .Lve_bad_manifest

    /* 3. Assemble signed_msg = "MCFW-SIG" || env[0..mlen] on stack */
    ldr     r0, =.Lmcfw_sig_prefix
    mov     r1, sp
    movs    r2, #0
.Lve_pfx:
    ldrb    r3, [r0, r2]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r2, #8
    blo     .Lve_pfx

    adds    r1, sp, #8
    movs    r2, #0
.Lve_mcopy:
    cmp     r2, r8
    bhs     .Lve_mcopy_done
    ldrb    r3, [r4, r2]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    b       .Lve_mcopy
.Lve_mcopy_done:
    adds    r0, r8, #8
    str     r0, [sp, #136]          /* signed_msg_len = 8 + mlen */

    /* 4. Verify each (pub32, sig64) entry via real mc_ed25519_verify */
    movs    r0, #0
    str     r0, [sp, #128]          /* root_ok = 0 */
    ldr     r1, [r6, #RP_OFF_OWNERS_CNT]
    cmp     r1, #0
    ite     eq
    moveq   r0, #1                  /* no owners pinned -> owner_ok = 1 */
    movne   r0, #0                  /* owners pinned -> require match */
    str     r0, [sp, #132]          /* owner_ok */

    adds    r10, r4, r8
    adds    r10, r10, #1            /* entry_ptr = env + mlen + 1 */
    movs    r11, #0                 /* i = 0 */

.Lve_sig_loop:
    cmp     r11, r9
    bhs     .Lve_sig_done

    /* mc_ed25519_verify(pub32, signed_msg, signed_msg_len, sig64) */
    mov     r0, r10                 /* pub32 */
    mov     r1, sp                  /* signed_msg */
    ldr     r2, [sp, #136]          /* signed_msg_len */
    adds    r3, r10, #32            /* sig64 */
    bl      mc_ed25519_verify
    cbz     r0, .Lve_sig_next

    /* Valid signature! Compute fingerprint = mc_sha256(pub32, 32) */
    mov     r0, r10
    movs    r1, #32
    add     r2, sp, #96             /* fp[32] */
    bl      mc_sha256

    /* Check against pinned roots */
    add     r0, sp, #96
    ldr     r1, [r6, #RP_OFF_ROOTS]
    ldr     r2, [r6, #RP_OFF_ROOTS_CNT]
    bl      rel_fp_in_list
    cbz     r0, .Lve_chk_owner
    movs    r0, #1
    str     r0, [sp, #128]          /* root_ok = 1 */

.Lve_chk_owner:
    ldr     r2, [r6, #RP_OFF_OWNERS_CNT]
    cbz     r2, .Lve_sig_next
    add     r0, sp, #96
    ldr     r1, [r6, #RP_OFF_OWNERS]
    bl      rel_fp_in_list
    cbz     r0, .Lve_sig_next
    movs    r0, #1
    str     r0, [sp, #132]          /* owner_ok = 1 */

.Lve_sig_next:
    adds    r10, r10, #MCFW_SIG_ENTRY_SIZE
    adds    r11, r11, #1
    b       .Lve_sig_loop

.Lve_sig_done:
    /* 5. Policy checks (exact order from crates/meshcore/src/release.rs) */
    ldr     r0, [sp, #128]          /* root_ok */
    cbz     r0, .Lve_untrusted
    ldr     r0, [sp, #132]          /* owner_ok */
    cbz     r0, .Lve_not_owner

    ldrb    r0, [r7, #RM_OFF_BOARD]
    ldrb    r1, [r6, #RP_OFF_BOARD]
    cmp     r0, r1
    bne     .Lve_wrong_target

    ldrb    r0, [r7, #RM_OFF_ROLE]
    ldrb    r1, [r6, #RP_OFF_ROLE]
    cmp     r0, r1
    bne     .Lve_wrong_target

    ldr     r0, [r7, #RM_OFF_COUNTER]
    ldr     r1, [r6, #RP_OFF_MIN_COUNTER]
    cmp     r0, r1
    blo     .Lve_downgrade

    movs    r0, #OTA_ERR_OK
    b       .Lve_ret

.Lve_bad_manifest:
    movs    r0, #OTA_ERR_BAD_MANIFEST
    b       .Lve_ret
.Lve_untrusted:
    movs    r0, #OTA_ERR_UNTRUSTED
    b       .Lve_ret
.Lve_not_owner:
    movs    r0, #OTA_ERR_NOT_OWNER
    b       .Lve_ret
.Lve_wrong_target:
    movs    r0, #OTA_ERR_WRONG_TARGET
    b       .Lve_ret
.Lve_downgrade:
    movs    r0, #OTA_ERR_DOWNGRADE
.Lve_ret:
    add     sp, sp, #140
    pop     {r4-r11, pc}
    .size mc_release_verify_envelope, . - mc_release_verify_envelope
