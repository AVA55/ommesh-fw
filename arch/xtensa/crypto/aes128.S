/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * FIPS-197 AES-128 + MeshCore Encrypt-Then-MAC / MAC-Then-Decrypt
 *
 * Compatible with BOTH qemu-xtensa-static (-cpu dc232b) AND ESP32-S3 silicon.
 * Uses only core Xtensa ISA + Windowed ABI (entry/call8/retw.n).
 * ============================================================================ */

    .section .rodata
    .align 4

.Laes_sbox:
    .byte 0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76
    .byte 0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0
    .byte 0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15
    .byte 0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75
    .byte 0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84
    .byte 0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf
    .byte 0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8
    .byte 0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2
    .byte 0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73
    .byte 0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb
    .byte 0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79
    .byte 0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08
    .byte 0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a
    .byte 0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e
    .byte 0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf
    .byte 0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16

.Laes_inv_sbox:
    .byte 0x52, 0x09, 0x6a, 0xd5, 0x30, 0x36, 0xa5, 0x38, 0xbf, 0x40, 0xa3, 0x9e, 0x81, 0xf3, 0xd7, 0xfb
    .byte 0x7c, 0xe3, 0x39, 0x82, 0x9b, 0x2f, 0xff, 0x87, 0x34, 0x8e, 0x43, 0x44, 0xc4, 0xde, 0xe9, 0xcb
    .byte 0x54, 0x7b, 0x94, 0x32, 0xa6, 0xc2, 0x23, 0x3d, 0xee, 0x4c, 0x95, 0x0b, 0x42, 0xfa, 0xc3, 0x4e
    .byte 0x08, 0x2e, 0xa1, 0x66, 0x28, 0xd9, 0x24, 0xb2, 0x76, 0x5b, 0xa2, 0x49, 0x6d, 0x8b, 0xd1, 0x25
    .byte 0x72, 0xf8, 0xf6, 0x64, 0x86, 0x68, 0x98, 0x16, 0xd4, 0xa4, 0x5c, 0xcc, 0x5d, 0x65, 0xb6, 0x92
    .byte 0x6c, 0x70, 0x48, 0x50, 0xfd, 0xed, 0xb9, 0xda, 0x5e, 0x15, 0x46, 0x57, 0xa7, 0x8d, 0x9d, 0x84
    .byte 0x90, 0xd8, 0xab, 0x00, 0x8c, 0xbc, 0xd3, 0x0a, 0xf7, 0xe4, 0x58, 0x05, 0xb8, 0xb3, 0x45, 0x06
    .byte 0xd0, 0x2c, 0x1e, 0x8f, 0xca, 0x3f, 0x0f, 0x02, 0xc1, 0xaf, 0xbd, 0x03, 0x01, 0x13, 0x8a, 0x6b
    .byte 0x3a, 0x91, 0x11, 0x41, 0x4f, 0x67, 0xdc, 0xea, 0x97, 0xf2, 0xcf, 0xce, 0xf0, 0xb4, 0xe6, 0x73
    .byte 0x96, 0xac, 0x74, 0x22, 0xe7, 0xad, 0x35, 0x85, 0xe2, 0xf9, 0x37, 0xe8, 0x1c, 0x75, 0xdf, 0x6e
    .byte 0x47, 0xf1, 0x1a, 0x71, 0x1d, 0x29, 0xc5, 0x89, 0x6f, 0xb7, 0x62, 0x0e, 0xaa, 0x18, 0xbe, 0x1b
    .byte 0xfc, 0x56, 0x3e, 0x4b, 0xc6, 0xd2, 0x79, 0x20, 0x9a, 0xdb, 0xc0, 0xfe, 0x78, 0xcd, 0x5a, 0xf4
    .byte 0x1f, 0xdd, 0xa8, 0x33, 0x88, 0x07, 0xc7, 0x31, 0xb1, 0x12, 0x10, 0x59, 0x27, 0x80, 0xec, 0x5f
    .byte 0x60, 0x51, 0x7f, 0xa9, 0x19, 0xb5, 0x4a, 0x0d, 0x2d, 0xe5, 0x7a, 0x9f, 0x93, 0xc9, 0x9c, 0xef
    .byte 0xa0, 0xe0, 0x3b, 0x4d, 0xae, 0x2a, 0xf5, 0xb0, 0xc8, 0xeb, 0xbb, 0x3c, 0x83, 0x53, 0x99, 0x61
    .byte 0x17, 0x2b, 0x04, 0x7e, 0xba, 0x77, 0xd6, 0x26, 0xe1, 0x69, 0x14, 0x63, 0x55, 0x21, 0x0c, 0x7d

    .text

/* Branchless GF(2^8) xtime: dst = ((src << 1) ^ ((src >> 7) ? 0x1b : 0)) & 0xff
 * Clobbers tmp; expects r1b == 0x1b. dst may alias src. */
.macro XTIME dst, src, tmp, r1b
    extui   \tmp, \src, 7, 1
    neg     \tmp, \tmp
    and     \tmp, \tmp, \r1b
    slli    \dst, \src, 1
    xor     \dst, \dst, \tmp
    extui   \dst, \dst, 0, 8
.endm

/* ----------------------------------------------------------------------------
 * void mc_aes128_expand_key(const u8 *key16, u8 *rk176)
 *   a2 = key16, a3 = rk176
 * ---------------------------------------------------------------------------- */
    .global mc_aes128_expand_key
    .align 4
    .type mc_aes128_expand_key, @function
mc_aes128_expand_key:
    entry   sp, 32

    /* Copy key16[0..15] to rk[0..15] */
    mov     a4, a2
    mov     a5, a3
    movi    a6, 16
.Laes_ek_copy:
    l8ui    a7, a4, 0
    s8i     a7, a5, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    addi    a6, a6, -1
    bnez    a6, .Laes_ek_copy

    movi    a4, 1                   /* rcon */
    movi    a5, .Laes_sbox
    mov     a6, a3                  /* prev = &rk[r-1] */
    addi    a7, a3, 16              /* cur  = &rk[r] */
    movi    a8, 10                  /* rounds 1..10 */
    movi    a15, 0x1b

.Laes_ek_round:
    /* RotWord + SubWord + Rcon on prev[12..15] -> t0..t3 in a9..a12 */
    l8ui    a9, a6, 13
    add     a9, a5, a9
    l8ui    a9, a9, 0
    xor     a9, a9, a4              /* t0 = SBOX[prev[13]] ^ rcon */

    l8ui    a10, a6, 14
    add     a10, a5, a10
    l8ui    a10, a10, 0             /* t1 = SBOX[prev[14]] */

    l8ui    a11, a6, 15
    add     a11, a5, a11
    l8ui    a11, a11, 0             /* t2 = SBOX[prev[15]] */

    l8ui    a12, a6, 12
    add     a12, a5, a12
    l8ui    a12, a12, 0             /* t3 = SBOX[prev[12]] */

    XTIME   a4, a4, a13, a15        /* rcon = xtime(rcon) */

    /* 4 columns: cur[c*4 + j] = t[j] ^= prev[c*4 + j] */
    movi    a14, 4
.Laes_ek_col:
    l8ui    a13, a6, 0
    xor     a9, a9, a13
    s8i     a9, a7, 0

    l8ui    a13, a6, 1
    xor     a10, a10, a13
    s8i     a10, a7, 1

    l8ui    a13, a6, 2
    xor     a11, a11, a13
    s8i     a11, a7, 2

    l8ui    a13, a6, 3
    xor     a12, a12, a13
    s8i     a12, a7, 3

    addi    a6, a6, 4
    addi    a7, a7, 4
    addi    a14, a14, -1
    bnez    a14, .Laes_ek_col

    addi    a8, a8, -1
    bnez    a8, .Laes_ek_round

    retw.n
    .size mc_aes128_expand_key, .-mc_aes128_expand_key

/* ----------------------------------------------------------------------------
 * void mc_aes128_encrypt_block(const u8 *rk176, u8 *block16)
 *   a2 = rk176, a3 = block16 (in-place)
 * ---------------------------------------------------------------------------- */
    .global mc_aes128_encrypt_block
    .align 4
    .type mc_aes128_encrypt_block, @function
mc_aes128_encrypt_block:
    entry   sp, 32

    /* Initial AddRoundKey with rk[0] */
    mov     a4, a2
    mov     a5, a3
    movi    a6, 16
.Laes_enc_ark0:
    l8ui    a7, a5, 0
    l8ui    a8, a4, 0
    xor     a7, a7, a8
    s8i     a7, a5, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    addi    a6, a6, -1
    bnez    a6, .Laes_enc_ark0

    movi    a4, 10                  /* remaining rounds (10 down to 1; r==1 is final) */
    movi    a5, .Laes_sbox
    movi    a15, 0x1b

.Laes_enc_round:
    addi    a2, a2, 16              /* advance to next round key */

    /* SubBytes */
    mov     a6, a3
    movi    a7, 16
.Laes_enc_sub:
    l8ui    a8, a6, 0
    add     a8, a5, a8
    l8ui    a8, a8, 0
    s8i     a8, a6, 0
    addi    a6, a6, 1
    addi    a7, a7, -1
    bnez    a7, .Laes_enc_sub

    /* ShiftRows (in-place) */
    /* Row 1: left by 1 (1 <- 5 <- 9 <- 13 <- 1) */
    l8ui    a6, a3, 1
    l8ui    a7, a3, 5
    s8i     a7, a3, 1
    l8ui    a7, a3, 9
    s8i     a7, a3, 5
    l8ui    a7, a3, 13
    s8i     a7, a3, 9
    s8i     a6, a3, 13

    /* Row 2: left by 2 (swap 2<->10, 6<->14) */
    l8ui    a6, a3, 2
    l8ui    a7, a3, 10
    s8i     a7, a3, 2
    s8i     a6, a3, 10
    l8ui    a6, a3, 6
    l8ui    a7, a3, 14
    s8i     a7, a3, 6
    s8i     a6, a3, 14

    /* Row 3: left by 3 = right by 1 (15 <- 11 <- 7 <- 3 <- 15) */
    l8ui    a6, a3, 15
    l8ui    a7, a3, 11
    s8i     a7, a3, 15
    l8ui    a7, a3, 7
    s8i     a7, a3, 11
    l8ui    a7, a3, 3
    s8i     a7, a3, 7
    s8i     a6, a3, 3

    /* Skip MixColumns on final round (a4 == 1) */
    beqi    a4, 1, .Laes_enc_ark

    /* MixColumns */
    mov     a6, a3
    movi    a7, 4
.Laes_enc_mc:
    l8ui    a8, a6, 0               /* a0 */
    l8ui    a9, a6, 1               /* a1 */
    l8ui    a10, a6, 2              /* a2 */
    l8ui    a11, a6, 3              /* a3 */

    xor     a12, a8, a9
    xor     a12, a12, a10
    xor     a12, a12, a11           /* x = a0^a1^a2^a3 */

    /* p[0] = a0 ^ x ^ xtime(a0 ^ a1) */
    xor     a13, a8, a9
    XTIME   a13, a13, a14, a15
    xor     a13, a13, a12
    xor     a13, a13, a8
    s8i     a13, a6, 0

    /* p[1] = a1 ^ x ^ xtime(a1 ^ a2) */
    xor     a13, a9, a10
    XTIME   a13, a13, a14, a15
    xor     a13, a13, a12
    xor     a13, a13, a9
    s8i     a13, a6, 1

    /* p[2] = a2 ^ x ^ xtime(a2 ^ a3) */
    xor     a13, a10, a11
    XTIME   a13, a13, a14, a15
    xor     a13, a13, a12
    xor     a13, a13, a10
    s8i     a13, a6, 2

    /* p[3] = a3 ^ x ^ xtime(a3 ^ a0) */
    xor     a13, a11, a8
    XTIME   a13, a13, a14, a15
    xor     a13, a13, a12
    xor     a13, a13, a11
    s8i     a13, a6, 3

    addi    a6, a6, 4
    addi    a7, a7, -1
    bnez    a7, .Laes_enc_mc

.Laes_enc_ark:
    mov     a6, a2
    mov     a7, a3
    movi    a8, 16
.Laes_enc_ark_loop:
    l8ui    a9, a7, 0
    l8ui    a10, a6, 0
    xor     a9, a9, a10
    s8i     a9, a7, 0
    addi    a6, a6, 1
    addi    a7, a7, 1
    addi    a8, a8, -1
    bnez    a8, .Laes_enc_ark_loop

    addi    a4, a4, -1
    bnez    a4, .Laes_enc_round

    retw.n
    .size mc_aes128_encrypt_block, .-mc_aes128_encrypt_block

/* ----------------------------------------------------------------------------
 * void mc_aes128_decrypt_block(const u8 *rk176, u8 *block16)
 *   a2 = rk176, a3 = block16 (in-place)
 * ---------------------------------------------------------------------------- */
    .global mc_aes128_decrypt_block
    .align 4
    .type mc_aes128_decrypt_block, @function
mc_aes128_decrypt_block:
    entry   sp, 32

    /* Point a2 to rk[10] = rk176 + 160 */
    movi    a4, 160
    add     a2, a2, a4

    /* Initial AddRoundKey with rk[10] */
    mov     a4, a2
    mov     a5, a3
    movi    a6, 16
.Laes_dec_ark10:
    l8ui    a7, a5, 0
    l8ui    a8, a4, 0
    xor     a7, a7, a8
    s8i     a7, a5, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    addi    a6, a6, -1
    bnez    a6, .Laes_dec_ark10

    movi    a4, 10                  /* rounds 9 down to 0 (a4 = 10..1; a4==1 skips InvMix) */
    movi    a5, .Laes_inv_sbox
    movi    a15, 0x1b

.Laes_dec_round:
    addi    a2, a2, -16

    /* InvShiftRows (in-place) */
    /* Row 1: right by 1 (13 <- 9 <- 5 <- 1 <- 13) */
    l8ui    a6, a3, 13
    l8ui    a7, a3, 9
    s8i     a7, a3, 13
    l8ui    a7, a3, 5
    s8i     a7, a3, 9
    l8ui    a7, a3, 1
    s8i     a7, a3, 5
    s8i     a6, a3, 1

    /* Row 2: right by 2 (swap 2<->10, 6<->14) */
    l8ui    a6, a3, 2
    l8ui    a7, a3, 10
    s8i     a7, a3, 2
    s8i     a6, a3, 10
    l8ui    a6, a3, 6
    l8ui    a7, a3, 14
    s8i     a7, a3, 6
    s8i     a6, a3, 14

    /* Row 3: right by 3 = left by 1 (3 <- 7 <- 11 <- 15 <- 3) */
    l8ui    a6, a3, 3
    l8ui    a7, a3, 7
    s8i     a7, a3, 3
    l8ui    a7, a3, 11
    s8i     a7, a3, 7
    l8ui    a7, a3, 15
    s8i     a7, a3, 11
    s8i     a6, a3, 15

    /* InvSubBytes */
    mov     a6, a3
    movi    a7, 16
.Laes_dec_sub:
    l8ui    a8, a6, 0
    add     a8, a5, a8
    l8ui    a8, a8, 0
    s8i     a8, a6, 0
    addi    a6, a6, 1
    addi    a7, a7, -1
    bnez    a7, .Laes_dec_sub

    /* AddRoundKey with rk[r] */
    mov     a6, a2
    mov     a7, a3
    movi    a8, 16
.Laes_dec_ark_loop:
    l8ui    a9, a7, 0
    l8ui    a10, a6, 0
    xor     a9, a9, a10
    s8i     a9, a7, 0
    addi    a6, a6, 1
    addi    a7, a7, 1
    addi    a8, a8, -1
    bnez    a8, .Laes_dec_ark_loop

    /* Skip InvMixColumns on final round (a4 == 1) */
    beqi    a4, 1, .Laes_dec_next

    /* InvMixColumns: preprocessing u = xtime^2(a0^a2), v = xtime^2(a1^a3), then MixColumns */
    mov     a6, a3
    movi    a7, 4
.Laes_dec_mc:
    l8ui    a8, a6, 0               /* a0 */
    l8ui    a9, a6, 1               /* a1 */
    l8ui    a10, a6, 2              /* a2 */
    l8ui    a11, a6, 3              /* a3 */

    xor     a12, a8, a10
    XTIME   a12, a12, a14, a15
    XTIME   a12, a12, a14, a15      /* u */

    xor     a13, a9, a11
    XTIME   a13, a13, a14, a15
    XTIME   a13, a13, a14, a15      /* v */

    xor     a8, a8, a12
    xor     a9, a9, a13
    xor     a10, a10, a12
    xor     a11, a11, a13

    xor     a12, a8, a9
    xor     a12, a12, a10
    xor     a12, a12, a11           /* x = a0^a1^a2^a3 */

    xor     a13, a8, a9
    XTIME   a13, a13, a14, a15
    xor     a13, a13, a12
    xor     a13, a13, a8
    s8i     a13, a6, 0

    xor     a13, a9, a10
    XTIME   a13, a13, a14, a15
    xor     a13, a13, a12
    xor     a13, a13, a9
    s8i     a13, a6, 1

    xor     a13, a10, a11
    XTIME   a13, a13, a14, a15
    xor     a13, a13, a12
    xor     a13, a13, a10
    s8i     a13, a6, 2

    xor     a13, a11, a8
    XTIME   a13, a13, a14, a15
    xor     a13, a13, a12
    xor     a13, a13, a11
    s8i     a13, a6, 3

    addi    a6, a6, 4
    addi    a7, a7, -1
    bnez    a7, .Laes_dec_mc

.Laes_dec_next:
    addi    a4, a4, -1
    bnez    a4, .Laes_dec_round

    retw.n
    .size mc_aes128_decrypt_block, .-mc_aes128_decrypt_block

/* ----------------------------------------------------------------------------
 * u32 mc_encrypt_then_mac(const u8 *secret32, u8 *dest, const u8 *src, u32 src_len)
 *   a2 = secret32, a3 = dest, a4 = src, a5 = src_len
 *   Returns: 2 + enc_len in a2
 * Locals (192 bytes):
 *   sp+0   : rk[176]
 *   sp+176 : block[16]
 * Frame: 192 + 32 = 224 bytes
 * ---------------------------------------------------------------------------- */
    .global mc_encrypt_then_mac
    .align 4
    .type mc_encrypt_then_mac, @function
mc_encrypt_then_mac:
    entry   sp, 224

    /* Expand AES-128 key from secret32[0..15] */
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_expand_key

    movi    a6, 0                   /* enc_len = 0 */
    addi    a7, a3, 2               /* dst_cur = dest + 2 */

.Letm_loop:
    beqz    a5, .Letm_mac

    /* Zero stack block[16] at sp+176 */
    movi    a8, 176
    add     a8, sp, a8
    movi    a9, 0
    s32i    a9, a8, 0
    s32i    a9, a8, 4
    s32i    a9, a8, 8
    s32i    a9, a8, 12

    /* Copy chunk = min(src_len, 16) bytes from src to block */
    movi    a9, 16
    bgeu    a5, a9, .Letm_chunk_ok
    mov     a9, a5
.Letm_chunk_ok:
    sub     a5, a5, a9              /* src_len -= chunk */
.Letm_copy_in:
    l8ui    a10, a4, 0
    s8i     a10, a8, 0
    addi    a4, a4, 1
    addi    a8, a8, 1
    addi    a9, a9, -1
    bnez    a9, .Letm_copy_in

    /* Encrypt block in-place */
    mov     a10, sp
    movi    a11, 176
    add     a11, sp, a11
    call8   mc_aes128_encrypt_block

    /* Copy 16 encrypted bytes to dst_cur */
    movi    a8, 176
    add     a8, sp, a8
    movi    a9, 16
.Letm_copy_out:
    l8ui    a10, a8, 0
    s8i     a10, a7, 0
    addi    a8, a8, 1
    addi    a7, a7, 1
    addi    a9, a9, -1
    bnez    a9, .Letm_copy_out

    addi    a6, a6, 16
    j       .Letm_loop

.Letm_mac:
    /* 2-byte HMAC-SHA256(secret32, 32, dest+2, enc_len) -> dest[0..1] */
    mov     a10, a2
    movi    a11, 32
    addi    a12, a3, 2
    mov     a13, a6
    mov     a14, a3
    movi    a15, 2
    call8   mc_hmac_sha256

    addi    a2, a6, 2
    retw.n
    .size mc_encrypt_then_mac, .-mc_encrypt_then_mac

/* ----------------------------------------------------------------------------
 * i32 mc_mac_then_decrypt(const u8 *secret32, u8 *dest, const u8 *src, u32 src_len)
 *   a2 = secret32, a3 = dest, a4 = src, a5 = src_len
 *   Returns: ct_len on success, -1 on error
 * Locals (208 bytes):
 *   sp+0   : rk[176]
 *   sp+176 : block[16]
 *   sp+192 : mac[16]
 * Frame: 208 + 32 = 240 bytes
 * ---------------------------------------------------------------------------- */
    .global mc_mac_then_decrypt
    .align 4
    .type mc_mac_then_decrypt, @function
mc_mac_then_decrypt:
    entry   sp, 240

    /* Reject src_len <= 2 */
    movi    a8, 2
    bgeu    a8, a5, .Lmtd_fail

    addi    a6, a5, -2              /* ct_len = src_len - 2 */
    extui   a8, a6, 0, 4
    bnez    a8, .Lmtd_fail          /* reject if ct_len % 16 != 0 */

    /* Compute 2-byte HMAC over src+2..src+src_len into sp+192 */
    mov     a10, a2
    movi    a11, 32
    addi    a12, a4, 2
    mov     a13, a6
    movi    a14, 192
    add     a14, sp, a14
    movi    a15, 2
    call8   mc_hmac_sha256

    /* Constant-time MAC check */
    movi    a8, 192
    add     a8, sp, a8
    l8ui    a9, a8, 0
    l8ui    a10, a4, 0
    xor     a9, a9, a10
    l8ui    a11, a8, 1
    l8ui    a12, a4, 1
    xor     a11, a11, a12
    or      a9, a9, a11
    bnez    a9, .Lmtd_fail

    /* Expand AES-128 key */
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_expand_key

    addi    a4, a4, 2               /* src_cur = src + 2 */
    mov     a5, a6                  /* rem = ct_len */
    mov     a7, a3                  /* dst_cur = dest */

.Lmtd_loop:
    beqz    a5, .Lmtd_ok

    /* Copy 16 bytes into stack block at sp+176 */
    movi    a8, 176
    add     a8, sp, a8
    movi    a9, 16
.Lmtd_copy_in:
    l8ui    a10, a4, 0
    s8i     a10, a8, 0
    addi    a4, a4, 1
    addi    a8, a8, 1
    addi    a9, a9, -1
    bnez    a9, .Lmtd_copy_in

    /* Decrypt block in-place */
    mov     a10, sp
    movi    a11, 176
    add     a11, sp, a11
    call8   mc_aes128_decrypt_block

    /* Copy 16 decrypted bytes to dst_cur */
    movi    a8, 176
    add     a8, sp, a8
    movi    a9, 16
.Lmtd_copy_out:
    l8ui    a10, a8, 0
    s8i     a10, a7, 0
    addi    a8, a8, 1
    addi    a7, a7, 1
    addi    a9, a9, -1
    bnez    a9, .Lmtd_copy_out

    addi    a5, a5, -16
    j       .Lmtd_loop

.Lmtd_ok:
    mov     a2, a6
    retw.n

.Lmtd_fail:
    movi    a2, -1
    retw.n
    .size mc_mac_then_decrypt, .-mc_mac_then_decrypt
