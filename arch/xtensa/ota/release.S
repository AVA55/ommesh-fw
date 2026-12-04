/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Signed Firmware Release Manifests
 * Port of C:\projects\meshcore_rust\crates\meshcore\src\release.rs
 *
 * Windowed ABI (entry/call8/retw.n), dc232b + ESP32-S3 compatible.
 * ZERO muluh / mulsh / quou / remu instructions!
 * Links against real arch/xtensa/crypto/{sha256.S, ed25519.S}.
 *
 * Struct ReleaseManifest (96 bytes, 4-byte aligned):
 *   +0   u8      board
 *   +1   u8      role
 *   +2   u8      flags         (MCFW_FLAG_DEV = 0x01)
 *   +3   u8      version_len   (0..31)
 *   +4   u32     counter
 *   +8   u32     image_len
 *   +12  u32     issued
 *   +16  u8[32]  image_sha256
 *   +48  u8[32]  version       (NUL-terminated)
 *   +80  u32     manifest_len  (53 + version_len)
 *   +84  u8[12]  _reserved
 *
 * Struct ReleasePolicy (24 bytes, 4-byte aligned):
 *   +0   const u8 *roots       (root_count * 32B SHA-256 pubkey fingerprints)
 *   +4   u32       root_count
 *   +8   const u8 *owners      (owner_count * 32B SHA-256 pubkey fingerprints)
 *   +12  u32       owner_count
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

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

.equ RMAN_OFF_BOARD,            0
.equ RMAN_OFF_ROLE,             1
.equ RMAN_OFF_FLAGS,            2
.equ RMAN_OFF_VER_LEN,          3
.equ RMAN_OFF_COUNTER,          4
.equ RMAN_OFF_IMAGE_LEN,        8
.equ RMAN_OFF_ISSUED,           12
.equ RMAN_OFF_SHA256,           16
.equ RMAN_OFF_VERSION,          48
.equ RMAN_OFF_MLEN,             80
.equ RMAN_STRUCT_SIZE,          96

.equ RPOL_OFF_ROOTS,            0
.equ RPOL_OFF_ROOT_COUNT,       4
.equ RPOL_OFF_OWNERS,           8
.equ RPOL_OFF_OWNER_COUNT,      12
.equ RPOL_OFF_BOARD,            16
.equ RPOL_OFF_ROLE,             17
.equ RPOL_OFF_MIN_COUNTER,      20
.equ OTA_ERR_NOT_OWNER,         15

    .section .rodata
    .align 4

.Lmcfw_sig_prefix:
    .ascii "MCFW-SIG"

    .text

/* Internal: read LE u32 at unaligned ptr a2 -> a2 */
    .align 4
    .type .Lrel_u32_le, @function
.Lrel_u32_le:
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
    .size .Lrel_u32_le, .-.Lrel_u32_le

/* Internal: constant-time 32-byte compare(a2, a3) -> 1 if equal, 0 if not */
    .align 4
    .type .Lrel_eq32, @function
.Lrel_eq32:
    entry   sp, 16
    movi    a4, 0
    movi    a5, 32
.Lreq32_loop:
    l8ui    a6, a2, 0
    l8ui    a7, a3, 0
    xor     a6, a6, a7
    or      a4, a4, a6
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a5, a5, -1
    bnez    a5, .Lreq32_loop
    movi    a2, 0
    bnez    a4, .Lreq32_done
    movi    a2, 1
.Lreq32_done:
    retw.n
    .size .Lrel_eq32, .-.Lrel_eq32

/* Internal: check if fp32 (a2) is in list (a3 = base, a4 = count) -> 1/0 */
    .align 4
    .type .Lrel_fp_in_list, @function
.Lrel_fp_in_list:
    entry   sp, 32
    beqz    a3, .Lrfp_no
    beqz    a4, .Lrfp_no
    mov     a5, a2                  /* fp32 */
    mov     a6, a3                  /* ptr */
    mov     a7, a4                  /* remaining count */
.Lrfp_loop:
    mov     a10, a5
    mov     a11, a6
    call8   .Lrel_eq32
    bnez    a10, .Lrfp_yes
    addi    a6, a6, 32
    addi    a7, a7, -1
    bnez    a7, .Lrfp_loop
.Lrfp_no:
    movi    a2, 0
    retw.n
.Lrfp_yes:
    movi    a2, 1
    retw.n
    .size .Lrel_fp_in_list, .-.Lrel_fp_in_list


/* ============================================================================
 * u32 mc_release_parse_manifest(const u8 *buf, u32 len, ReleaseManifest *out)
 *   a2 = buf, a3 = len, a4 = out (96B)
 *   Returns 1 on valid MCFW v1 manifest, 0 on error.
 * ============================================================================ */
    .align 4
    .global mc_release_parse_manifest
    .type mc_release_parse_manifest, @function
mc_release_parse_manifest:
    entry   sp, 32

    /* Zero out ReleaseManifest (96 bytes = 24 words) */
    mov     a8, a4
    movi    a9, 0
    movi    a10, RMAN_STRUCT_SIZE
.Lpm_zero:
    s32i    a9, a8, 0
    addi    a8, a8, 4
    addi    a10, a10, -4
    bnez    a10, .Lpm_zero

    /* Minimum fixed manifest length = 53 bytes */
    movi    a8, MCFW_FIXED_LEN
    bltu    a3, a8, .Lpm_err

    /* Check magic "MCFW" */
    l8ui    a8, a2, 0
    movi    a9, 0x4D                /* 'M' */
    bne     a8, a9, .Lpm_err
    l8ui    a8, a2, 1
    movi    a9, 0x43                /* 'C' */
    bne     a8, a9, .Lpm_err
    l8ui    a8, a2, 2
    movi    a9, 0x46                /* 'F' */
    bne     a8, a9, .Lpm_err
    l8ui    a8, a2, 3
    movi    a9, 0x57                /* 'W' */
    bne     a8, a9, .Lpm_err

    /* Check format == 1 */
    l8ui    a8, a2, 4
    bnei    a8, MCFW_FORMAT, .Lpm_err

    /* Check ver_len <= MCFW_VERSION_MAX (31) and 53 + ver_len <= len */
    l8ui    a5, a2, 52              /* a5 = ver_len */
    movi    a8, MCFW_VERSION_MAX
    bltu    a8, a5, .Lpm_err
    addi    a6, a5, MCFW_FIXED_LEN  /* a6 = manifest_len */
    bltu    a3, a6, .Lpm_err

    /* Store header scalar fields */
    l8ui    a8, a2, 5
    s8i     a8, a4, RMAN_OFF_BOARD
    l8ui    a8, a2, 6
    s8i     a8, a4, RMAN_OFF_ROLE
    l8ui    a8, a2, 7
    s8i     a8, a4, RMAN_OFF_FLAGS
    s8i     a5, a4, RMAN_OFF_VER_LEN
    s32i    a6, a4, RMAN_OFF_MLEN

    /* Read u32 LE fields: counter (+8), image_len (+12), issued (+48) */
    addi    a10, a2, 8
    call8   .Lrel_u32_le
    s32i    a10, a4, RMAN_OFF_COUNTER

    addi    a10, a2, 12
    call8   .Lrel_u32_le
    s32i    a10, a4, RMAN_OFF_IMAGE_LEN

    addi    a10, a2, 48
    call8   .Lrel_u32_le
    s32i    a10, a4, RMAN_OFF_ISSUED

    /* Copy 32-byte image_sha256 from buf+16 to out+16 */
    addi    a8, a2, 16
    addi    a9, a4, RMAN_OFF_SHA256
    movi    a10, 32
.Lpm_cp_sha:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lpm_cp_sha

    /* Copy version bytes from buf+53 to out+48 (already NUL-terminated by zeroing) */
    beqz    a5, .Lpm_ok
    addi    a8, a2, MCFW_FIXED_LEN
    addi    a9, a4, RMAN_OFF_VERSION
    mov     a10, a5
.Lpm_cp_ver:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lpm_cp_ver

.Lpm_ok:
    movi    a2, 1
    retw.n

.Lpm_err:
    movi    a2, 0
    retw.n
    .size mc_release_parse_manifest, .-mc_release_parse_manifest


/* ============================================================================
 * u32 mc_release_verify_envelope(const u8 *env, u32 env_len,
 *                                const ReleasePolicy *pol, ReleaseManifest *out_m)
 *   a2 = env, a3 = env_len, a4 = pol, a5 = out_m
 *
 * Verifies:
 *   1. MCFW v1 manifest & exact envelope length (OTA_ERR_BAD_MANIFEST)
 *   2. Real Ed25519 signatures over "MCFW-SIG" || manifest_bytes
 *   3. Pinned root SHA-256 fingerprint match (and owner if owner_count > 0)
 *      (OTA_ERR_UNTRUSTED)
 *   4. Board & role match (OTA_ERR_WRONG_TARGET)
 *   5. Anti-downgrade counter >= min_counter (OTA_ERR_DOWNGRADE)
 *
 * Returns OTA_ERR_OK (0) on success, or OTA_ERR_* error code.
 *
 * Stack frame (192 bytes):
 *   sp+0..31   : fp32 (SHA-256 of signer pubkey)
 *   sp+32..127 : signed_msg = "MCFW-SIG" || manifest (max 8 + 84 = 92 bytes)
 *   sp+128     : root_ok
 *   sp+132     : owner_ok
 *   sp+136     : signed_msg_len (8 + mlen)
 *   sp+140     : sig_count (n)
 *   sp+144     : entry_ptr (current (pub32, sig64) entry)
 *   sp+148     : saved env
 *   sp+152     : saved pol
 *   sp+156     : saved out_m
 * ============================================================================ */
    .align 4
    .global mc_release_verify_envelope
    .type mc_release_verify_envelope, @function
mc_release_verify_envelope:
    entry   sp, 192

    s32i    a2, sp, 148             /* env */
    s32i    a4, sp, 152             /* pol */
    s32i    a5, sp, 156             /* out_m */

    /* 1. Parse manifest */
    mov     a10, a2
    mov     a11, a3
    mov     a12, a5
    call8   mc_release_parse_manifest
    beqz    a10, .Lve_bad_manifest

    /* 2. Check signature count & exact envelope length */
    l32i    a6, a5, RMAN_OFF_MLEN   /* a6 = mlen */
    bgeu    a6, a3, .Lve_bad_manifest

    add     a8, a2, a6
    l8ui    a7, a8, 0               /* a7 = n (number of signatures) */
    movi    a9, MCFW_MAX_SIGNATURES
    bltu    a9, a7, .Lve_bad_manifest

    /* expected_len = mlen + 1 + n * 96  (n * 96 = (n << 6) + (n << 5)) */
    slli    a9, a7, 6
    slli    a10, a7, 5
    add     a9, a9, a10
    add     a9, a9, a6
    addi    a9, a9, 1
    bne     a9, a3, .Lve_bad_manifest

    s32i    a7, sp, 140             /* sig_count */
    addi    a8, a8, 1
    s32i    a8, sp, 144             /* entry_ptr = env + mlen + 1 */

    /* 3. Assemble signed_msg = "MCFW-SIG" || env[0..mlen] at sp+32 */
    movi    a8, .Lmcfw_sig_prefix
    addi    a9, sp, 32
    movi    a10, 8
.Lve_cp_pfx:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lve_cp_pfx

    mov     a8, a2                  /* env */
    mov     a10, a6                 /* mlen */
.Lve_cp_man:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lve_cp_man

    addi    a8, a6, 8
    s32i    a8, sp, 136             /* signed_msg_len = 8 + mlen */

    /* 4. Initialize root_ok = 0, owner_ok = (owner_count == 0) ? 1 : 0 */
    movi    a8, 0
    s32i    a8, sp, 128             /* root_ok = 0 */
    l32i    a9, a4, RPOL_OFF_OWNER_COUNT
    bnez    a9, .Lve_owner_req
    movi    a8, 1
.Lve_owner_req:
    s32i    a8, sp, 132             /* owner_ok */

    /* 5. Verify each (pub32, sig64) entry via real mc_ed25519_verify */
    l32i    a6, sp, 140             /* remaining entries */
    l32i    a7, sp, 144             /* entry_ptr */

.Lve_sig_loop:
    beqz    a6, .Lve_sig_done

    mov     a10, a7                 /* pub32 */
    addi    a11, sp, 32             /* signed_msg */
    l32i    a12, sp, 136            /* signed_msg_len */
    addi    a13, a7, 32             /* sig64 */
    call8   mc_ed25519_verify
    beqz    a10, .Lve_sig_next      /* invalid signature */

    /* Valid signature! Compute fingerprint = SHA-256(pub32) into sp+0 */
    mov     a10, a7                 /* pub32 */
    movi    a11, 32
    mov     a12, sp                 /* fp32 */
    call8   mc_sha256

    /* Check against pinned roots */
    l32i    a4, sp, 152             /* pol */
    mov     a10, sp                 /* fp32 */
    l32i    a11, a4, RPOL_OFF_ROOTS
    l32i    a12, a4, RPOL_OFF_ROOT_COUNT
    call8   .Lrel_fp_in_list
    beqz    a10, .Lve_chk_owner
    movi    a8, 1
    s32i    a8, sp, 128             /* root_ok = 1 */

.Lve_chk_owner:
    l32i    a4, sp, 152             /* pol */
    l32i    a12, a4, RPOL_OFF_OWNER_COUNT
    beqz    a12, .Lve_sig_next
    mov     a10, sp                 /* fp32 */
    l32i    a11, a4, RPOL_OFF_OWNERS
    call8   .Lrel_fp_in_list
    beqz    a10, .Lve_sig_next
    movi    a8, 1
    s32i    a8, sp, 132             /* owner_ok = 1 */

.Lve_sig_next:
    addi    a7, a7, 96              /* next (pub32, sig64) entry */
    addi    a6, a6, -1
    j       .Lve_sig_loop

.Lve_sig_done:
    /* 6. Require valid pinned root AND (if configured) pinned owner */
    l32i    a8, sp, 128             /* root_ok */
    beqz    a8, .Lve_untrusted
    l32i    a8, sp, 132             /* owner_ok */
    beqz    a8, .Lve_not_owner

    /* 7. Check board & role match */
    l32i    a4, sp, 152             /* pol */
    l32i    a5, sp, 156             /* out_m */
    l8ui    a8, a5, RMAN_OFF_BOARD
    l8ui    a9, a4, RPOL_OFF_BOARD
    bne     a8, a9, .Lve_wrong_target
    l8ui    a8, a5, RMAN_OFF_ROLE
    l8ui    a9, a4, RPOL_OFF_ROLE
    bne     a8, a9, .Lve_wrong_target

    /* 8. Anti-downgrade check: manifest.counter >= pol.min_counter */
    l32i    a8, a5, RMAN_OFF_COUNTER
    l32i    a9, a4, RPOL_OFF_MIN_COUNTER
    bltu    a8, a9, .Lve_downgrade

    movi    a2, OTA_ERR_OK
    retw.n

.Lve_bad_manifest:
    movi    a2, OTA_ERR_BAD_MANIFEST
    retw.n

.Lve_untrusted:
    movi    a2, OTA_ERR_UNTRUSTED
    retw.n

.Lve_not_owner:
    movi    a2, OTA_ERR_NOT_OWNER
    retw.n

.Lve_wrong_target:
    movi    a2, OTA_ERR_WRONG_TARGET
    retw.n

.Lve_downgrade:
    movi    a2, OTA_ERR_DOWNGRADE
    retw.n
    .size mc_release_verify_envelope, .-mc_release_verify_envelope
