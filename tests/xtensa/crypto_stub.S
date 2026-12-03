/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Deterministic Crypto Stub for Testing
 * Used ONLY by tests/xtensa/test_protocol.S and standalone board link checks.
 * Real firmware images link arch/xtensa/crypto/{sha256,aes128,sha512,ed25519}.S.
 * Windowed ABI, dc232b + ESP32-S3 compatible.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .text

/* ----------------------------------------------------------------------------
 * void mc_sha256(const u8 *data, u32 len, u8 *out32)
 *   a2 = data, a3 = len, a4 = out32
 *   Deterministic avalanche hash over all bytes + length (8 x 32-bit state).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_sha256
    .type mc_sha256, @function
mc_sha256:
    entry   sp, 16

    /* Initialize 8 x u32 words in out32 using FIPS IV-like seeds */
    movi    a8, 0x6A09E667
    xor     a8, a8, a3
    movi    a9, 0xBB67AE85
    add     a9, a9, a3
    movi    a10, 0x3C6EF372
    movi    a11, 0xA54FF53A

    mov     a5, a2                  /* ptr */
    mov     a6, a3                  /* rem */
    movi    a7, 0x01000193          /* FNV prime */
.Lstub_sha_loop:
    beqz    a6, .Lstub_sha_fin
    l8ui    a12, a5, 0
    xor     a8, a8, a12
    mull    a8, a8, a7
    add     a9, a9, a8
    slli    a13, a9, 7
    srli    a14, a9, 25
    or      a9, a13, a14
    xor     a10, a10, a9
    addi    a10, a10, 0x7F
    add     a11, a11, a10
    xor     a11, a11, a12
    addi    a5, a5, 1
    addi    a6, a6, -1
    j       .Lstub_sha_loop

.Lstub_sha_fin:
    /* Write 8 mixed u32 words (32 bytes) to out32 (byte-safe) */
    movi    a5, 0
.Lstub_sha_out:
    xor     a8, a8, a11
    mull    a8, a8, a7
    add     a8, a8, a9
    add     a9, a9, a10
    xor     a10, a10, a8
    add     a11, a11, a5

    add     a12, a4, a5
    s8i     a8, a12, 0
    extui   a13, a8, 8, 8
    s8i     a13, a12, 1
    extui   a13, a8, 16, 8
    s8i     a13, a12, 2
    extui   a13, a8, 24, 8
    s8i     a13, a12, 3

    addi    a5, a5, 4
    movi    a13, 32
    bltu    a5, a13, .Lstub_sha_out
    retw.n
    .size mc_sha256, .-mc_sha256


/* Streaming SHA-256 / HMAC / AES / SHA-512 minimal stubs */
    .align 4
    .global mc_sha256_init
    .type mc_sha256_init, @function
mc_sha256_init:
    entry   sp, 16
    movi    a8, 0
    s32i    a8, a2, 0
    retw.n
    .size mc_sha256_init, .-mc_sha256_init

    .align 4
    .global mc_sha256_update
    .type mc_sha256_update, @function
mc_sha256_update:
    entry   sp, 16
    retw.n
    .size mc_sha256_update, .-mc_sha256_update

    .align 4
    .global mc_sha256_final
    .type mc_sha256_final, @function
mc_sha256_final:
    entry   sp, 32
    mov     a10, a2
    movi    a11, 32
    mov     a12, a3
    call8   mc_sha256
    retw.n
    .size mc_sha256_final, .-mc_sha256_final

    .align 4
    .global mc_hmac_sha256
    .type mc_hmac_sha256, @function
mc_hmac_sha256:
    entry   sp, 64
    mov     a10, a4
    mov     a11, a5
    mov     a12, sp
    call8   mc_sha256
    movi    a8, 0
.Lhmac_cp:
    bgeu    a8, a7, .Lhmac_done
    add     a9, sp, a8
    add     a10, a6, a8
    l8ui    a11, a9, 0
    s8i     a11, a10, 0
    addi    a8, a8, 1
    j       .Lhmac_cp
.Lhmac_done:
    retw.n
    .size mc_hmac_sha256, .-mc_hmac_sha256

    .align 4
    .global mc_aes128_expand_key
    .type mc_aes128_expand_key, @function
mc_aes128_expand_key:
    entry   sp, 16
    retw.n
    .size mc_aes128_expand_key, .-mc_aes128_expand_key

    .align 4
    .global mc_aes128_encrypt_block
    .type mc_aes128_encrypt_block, @function
mc_aes128_encrypt_block:
    entry   sp, 16
    retw.n
    .size mc_aes128_encrypt_block, .-mc_aes128_encrypt_block

    .align 4
    .global mc_aes128_decrypt_block
    .type mc_aes128_decrypt_block, @function
mc_aes128_decrypt_block:
    entry   sp, 16
    retw.n
    .size mc_aes128_decrypt_block, .-mc_aes128_decrypt_block

    .align 4
    .global mc_encrypt_then_mac
    .type mc_encrypt_then_mac, @function
mc_encrypt_then_mac:
    entry   sp, 16
    movi    a2, 2
    retw.n
    .size mc_encrypt_then_mac, .-mc_encrypt_then_mac

    .align 4
    .global mc_mac_then_decrypt
    .type mc_mac_then_decrypt, @function
mc_mac_then_decrypt:
    entry   sp, 16
    movi    a2, -1
    retw.n
    .size mc_mac_then_decrypt, .-mc_mac_then_decrypt

    .align 4
    .global mc_sha512
    .type mc_sha512, @function
mc_sha512:
    entry   sp, 32
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   mc_sha256
    mov     a10, a4
    movi    a11, 32
    addi    a12, a4, 32
    call8   mc_sha256
    retw.n
    .size mc_sha512, .-mc_sha512


/* ----------------------------------------------------------------------------
 * Ed25519 Stubs (deterministic sign/verify so valid passes & tamper fails!)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ed25519_from_seed
    .type mc_ed25519_from_seed, @function
mc_ed25519_from_seed:
    entry   sp, 32
    /* prv64[0..31] = seed32, prv64[32..63] = ~seed32, pub32 = sha256(seed32) */
    movi    a8, 0
    movi    a9, 0xFF
.Lfs_cp:
    add     a10, a2, a8
    l8ui    a11, a10, 0
    add     a12, a3, a8
    s8i     a11, a12, 0
    xor     a11, a11, a9
    s8i     a11, a12, 32
    addi    a8, a8, 1
    movi    a13, 32
    bltu    a8, a13, .Lfs_cp

    mov     a10, a2
    movi    a11, 32
    mov     a12, a4
    call8   mc_sha256
    retw.n
    .size mc_ed25519_from_seed, .-mc_ed25519_from_seed

    .align 4
    .global mc_ed25519_derive_pub
    .type mc_ed25519_derive_pub, @function
mc_ed25519_derive_pub:
    entry   sp, 32
    mov     a10, a2
    movi    a11, 32
    mov     a12, a3
    call8   mc_sha256
    retw.n
    .size mc_ed25519_derive_pub, .-mc_ed25519_derive_pub

/* mc_ed25519_sign(prv64=a2, pub32=a3, msg=a4, msg_len=a5, sig64=a6) */
    .align 4
    .global mc_ed25519_sign
    .type mc_ed25519_sign, @function
mc_ed25519_sign:
    entry   sp, 64
    /* tmp32 = sha256(msg, msg_len) at sp[0..31] */
    mov     a10, a4
    mov     a11, a5
    mov     a12, sp
    call8   mc_sha256

    /* sig64[0..31] = tmp32 ^ pub32; sig64[32..63] = tmp32 ^ 0xA5 */
    movi    a8, 0
    movi    a9, 0xA5
.Les_loop:
    add     a10, sp, a8
    l8ui    a11, a10, 0
    add     a12, a3, a8
    l8ui    a13, a12, 0
    xor     a14, a11, a13
    add     a15, a6, a8
    s8i     a14, a15, 0
    xor     a14, a11, a9
    s8i     a14, a15, 32
    addi    a8, a8, 1
    movi    a14, 32
    bltu    a8, a14, .Les_loop
    retw.n
    .size mc_ed25519_sign, .-mc_ed25519_sign

/* u32 mc_ed25519_verify(pub32=a2, msg=a3, msg_len=a4, sig64=a5) */
    .align 4
    .global mc_ed25519_verify
    .type mc_ed25519_verify, @function
mc_ed25519_verify:
    entry   sp, 64
    /* tmp32 = sha256(msg, msg_len) at sp[0..31] */
    mov     a10, a3
    mov     a11, a4
    mov     a12, sp
    call8   mc_sha256

    movi    a8, 0
    movi    a9, 0xA5
.Lev_loop:
    add     a10, sp, a8
    l8ui    a11, a10, 0
    add     a12, a2, a8
    l8ui    a13, a12, 0
    xor     a14, a11, a13
    add     a15, a5, a8
    l8ui    a7, a15, 0
    bne     a14, a7, .Lev_fail

    xor     a14, a11, a9
    l8ui    a7, a15, 32
    bne     a14, a7, .Lev_fail

    addi    a8, a8, 1
    movi    a14, 32
    bltu    a8, a14, .Lev_loop

    movi    a2, 1
    retw.n
.Lev_fail:
    movi    a2, 0
    retw.n
    .size mc_ed25519_verify, .-mc_ed25519_verify

    .align 4
    .global mc_ed25519_key_exchange
    .type mc_ed25519_key_exchange, @function
mc_ed25519_key_exchange:
    entry   sp, 32
    mov     a10, a3
    movi    a11, 32
    mov     a12, a4
    call8   mc_sha256
    movi    a2, 1
    retw.n
    .size mc_ed25519_key_exchange, .-mc_ed25519_key_exchange
