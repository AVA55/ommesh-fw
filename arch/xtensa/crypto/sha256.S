/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * FIPS 180-4 SHA-256 + RFC 2104 HMAC-SHA256
 *
 * Compatible with BOTH qemu-xtensa-static (-cpu dc232b) AND ESP32-S3 silicon.
 * Uses only core Xtensa ISA + Windowed ABI (entry/call8/retw.n).
 *
 * Streaming context layout (108 bytes, 4-byte aligned):
 *   +0   u32 state[8]     (32 bytes)
 *   +32  u32 bit_len_lo   (4 bytes)
 *   +36  u32 bit_len_hi   (4 bytes)
 *   +40  u8  block[64]    (64 bytes)
 *   +104 u32 buf_len      (4 bytes)
 * ============================================================================ */

    .section .rodata
    .align 4

.Lsha256_iv:
    .word 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    .word 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

.Lsha256_k:
    .word 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5
    .word 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    .word 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3
    .word 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    .word 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc
    .word 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    .word 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7
    .word 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    .word 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13
    .word 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    .word 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3
    .word 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    .word 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5
    .word 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    .word 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208
    .word 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2

    .text

/* ----------------------------------------------------------------------------
 * Internal: sha256_compress(u32 *state, const u8 *block64)
 *   a2 = state (32 bytes, 4-byte aligned)
 *   a3 = block64 (64 bytes, any alignment)
 * Locals: W[64] at sp+0..sp+255, saved state ptr at sp+256 (272 bytes locals)
 * Frame: 272 + 32 = 304 bytes
 * ---------------------------------------------------------------------------- */
    .align 4
    .type .Lsha256_compress, @function
.Lsha256_compress:
    entry   sp, 304

    s32i    a2, sp, 256             /* save state pointer */

    /* Load 16 big-endian words from block64 into W[0..15] */
    mov     a4, sp                  /* W write pointer */
    movi    a5, 16
.Lsha256_load_w:
    l8ui    a6, a3, 0
    l8ui    a7, a3, 1
    l8ui    a8, a3, 2
    l8ui    a9, a3, 3
    slli    a6, a6, 24
    slli    a7, a7, 16
    slli    a8, a8, 8
    or      a6, a6, a7
    or      a6, a6, a8
    or      a6, a6, a9
    s32i    a6, a4, 0
    addi    a3, a3, 4
    addi    a4, a4, 4
    addi    a5, a5, -1
    bnez    a5, .Lsha256_load_w

    /* Expand W[16..63]: a3 walks &W[i-16] for i=16..63 (48 iterations) */
    mov     a3, sp
    movi    a4, 48
.Lsha256_expand_w:
    l32i    a5, a3, 4               /* w15 = W[i-15] */
    ssai    7
    src     a6, a5, a5
    ssai    18
    src     a7, a5, a5
    xor     a6, a6, a7
    srli    a7, a5, 3
    xor     a6, a6, a7              /* a6 = s0 */

    l32i    a5, a3, 56              /* w2 = W[i-2] */
    ssai    17
    src     a7, a5, a5
    ssai    19
    src     a8, a5, a5
    xor     a7, a7, a8
    srli    a8, a5, 10
    xor     a7, a7, a8              /* a7 = s1 */

    l32i    a8, a3, 0               /* W[i-16] */
    l32i    a9, a3, 36              /* W[i-7] */
    add     a8, a8, a6
    add     a8, a8, a9
    add     a8, a8, a7
    s32i    a8, a3, 64              /* W[i] */
    addi    a3, a3, 4
    addi    a4, a4, -1
    bnez    a4, .Lsha256_expand_w

    /* Load working state a..h into a5..a12 */
    l32i    a2, sp, 256
    l32i    a5, a2, 0               /* a */
    l32i    a6, a2, 4               /* b */
    l32i    a7, a2, 8               /* c */
    l32i    a8, a2, 12              /* d */
    l32i    a9, a2, 16              /* e */
    l32i    a10, a2, 20             /* f */
    l32i    a11, a2, 24             /* g */
    l32i    a12, a2, 28             /* h */

    movi    a2, 64                  /* round counter */
    mov     a3, sp                  /* W pointer */
    movi    a4, .Lsha256_k          /* K pointer */

.Lsha256_round:
    /* S1(e) = ROR(e,6) ^ ROR(e,11) ^ ROR(e,25) -> a13 */
    ssai    6
    src     a13, a9, a9
    ssai    11
    src     a14, a9, a9
    xor     a13, a13, a14
    ssai    25
    src     a14, a9, a9
    xor     a13, a13, a14

    /* Ch(e,f,g) = ((f ^ g) & e) ^ g -> a14 */
    xor     a14, a10, a11
    and     a14, a14, a9
    xor     a14, a14, a11

    /* temp1 = h + S1 + Ch + K[i] + W[i] -> a13 */
    add     a13, a13, a14
    add     a13, a13, a12           /* h (a12) is now free as scratch! */
    l32i    a14, a4, 0
    addi    a4, a4, 4
    add     a13, a13, a14
    l32i    a14, a3, 0
    addi    a3, a3, 4
    add     a13, a13, a14

    /* S0(a) = ROR(a,2) ^ ROR(a,13) ^ ROR(a,22) -> a14 */
    ssai    2
    src     a14, a5, a5
    ssai    13
    src     a15, a5, a5
    xor     a14, a14, a15
    ssai    22
    src     a15, a5, a5
    xor     a14, a14, a15

    /* Maj(a,b,c) = (a & b) | (c & (a | b)) -> a15 */
    or      a15, a5, a6
    and     a15, a15, a7
    and     a12, a5, a6
    or      a15, a15, a12

    /* temp2 = S0 + Maj -> a14 */
    add     a14, a14, a15

    /* Rotate state variables */
    mov     a12, a11                /* h = g */
    mov     a11, a10                /* g = f */
    mov     a10, a9                 /* f = e */
    add     a9, a8, a13             /* e = d + temp1 */
    mov     a8, a7                  /* d = c */
    mov     a7, a6                  /* c = b */
    mov     a6, a5                  /* b = a */
    add     a5, a13, a14            /* a = temp1 + temp2 */

    addi    a2, a2, -1
    bnez    a2, .Lsha256_round

    /* Add working state back into state[0..7] */
    l32i    a2, sp, 256
    l32i    a13, a2, 0
    add     a13, a13, a5
    s32i    a13, a2, 0
    l32i    a13, a2, 4
    add     a13, a13, a6
    s32i    a13, a2, 4
    l32i    a13, a2, 8
    add     a13, a13, a7
    s32i    a13, a2, 8
    l32i    a13, a2, 12
    add     a13, a13, a8
    s32i    a13, a2, 12
    l32i    a13, a2, 16
    add     a13, a13, a9
    s32i    a13, a2, 16
    l32i    a13, a2, 20
    add     a13, a13, a10
    s32i    a13, a2, 20
    l32i    a13, a2, 24
    add     a13, a13, a11
    s32i    a13, a2, 24
    l32i    a13, a2, 28
    add     a13, a13, a12
    s32i    a13, a2, 28

    retw.n
    .size .Lsha256_compress, .-.Lsha256_compress

/* ----------------------------------------------------------------------------
 * void mc_sha256_init(u8 *ctx108)
 *   a2 = ctx
 * ---------------------------------------------------------------------------- */
    .global mc_sha256_init
    .align 4
    .type mc_sha256_init, @function
mc_sha256_init:
    entry   sp, 32

    movi    a3, .Lsha256_iv
    movi    a4, 8
    mov     a5, a2
.Lsha256_init_loop:
    l32i    a6, a3, 0
    s32i    a6, a5, 0
    addi    a3, a3, 4
    addi    a5, a5, 4
    addi    a4, a4, -1
    bnez    a4, .Lsha256_init_loop

    movi    a6, 0
    s32i    a6, a2, 32              /* bit_len_lo = 0 */
    s32i    a6, a2, 36              /* bit_len_hi = 0 */
    s32i    a6, a2, 104             /* buf_len = 0 */

    retw.n
    .size mc_sha256_init, .-mc_sha256_init

/* ----------------------------------------------------------------------------
 * void mc_sha256_update(u8 *ctx108, const u8 *data, u32 len)
 *   a2 = ctx, a3 = data, a4 = len
 * ---------------------------------------------------------------------------- */
    .global mc_sha256_update
    .align 4
    .type mc_sha256_update, @function
mc_sha256_update:
    entry   sp, 32

    beqz    a4, .Lsha256_upd_done

    /* Update 64-bit bit_len += len * 8 */
    l32i    a5, a2, 32              /* old_lo */
    l32i    a6, a2, 36              /* old_hi */
    slli    a7, a4, 3               /* add_lo = len << 3 */
    extui   a8, a4, 29, 3           /* add_hi = len >> 29 */
    add     a9, a5, a7              /* new_lo */
    add     a6, a6, a8
    bgeu    a9, a5, .Lsha256_no_carry
    addi    a6, a6, 1
.Lsha256_no_carry:
    s32i    a9, a2, 32
    s32i    a6, a2, 36

    /* Load buf_len into a5 (preserved across call8!) */
    l32i    a5, a2, 104
    addi    a6, a2, 40              /* a6 = &ctx->block[0] */

.Lsha256_upd_loop:
    l8ui    a8, a3, 0
    add     a9, a6, a5
    s8i     a8, a9, 0
    addi    a3, a3, 1
    addi    a5, a5, 1
    addi    a4, a4, -1

    bnei    a5, 64, .Lsha256_upd_next
    /* Block full: compress */
    mov     a10, a2
    mov     a11, a6
    call8   .Lsha256_compress
    movi    a5, 0
.Lsha256_upd_next:
    bnez    a4, .Lsha256_upd_loop

    s32i    a5, a2, 104

.Lsha256_upd_done:
    retw.n
    .size mc_sha256_update, .-mc_sha256_update

/* ----------------------------------------------------------------------------
 * void mc_sha256_final(u8 *ctx108, u8 *out32)
 *   a2 = ctx, a3 = out32
 * ---------------------------------------------------------------------------- */
    .global mc_sha256_final
    .align 4
    .type mc_sha256_final, @function
mc_sha256_final:
    entry   sp, 32

    l32i    a4, a2, 104             /* a4 = buf_len */
    addi    a5, a2, 40              /* a5 = &ctx->block[0] */

    /* Append 0x80 */
    movi    a6, 0x80
    add     a7, a5, a4
    s8i     a6, a7, 0
    addi    a4, a4, 1

    movi    a6, 56
    bgeu    a6, a4, .Lsha256_pad_zero   /* if 56 >= buf_len, fits in current block */

    /* Zero rest of block[buf_len..63] and compress */
    movi    a8, 0
.Lsha256_pad_hi:
    bgeui   a4, 64, .Lsha256_pad_hi_done
    add     a7, a5, a4
    s8i     a8, a7, 0
    addi    a4, a4, 1
    j       .Lsha256_pad_hi
.Lsha256_pad_hi_done:
    mov     a10, a2
    mov     a11, a5
    call8   .Lsha256_compress
    movi    a4, 0

.Lsha256_pad_zero:
    movi    a6, 56
    movi    a8, 0
.Lsha256_pad_zloop:
    bgeu    a4, a6, .Lsha256_pad_len
    add     a7, a5, a4
    s8i     a8, a7, 0
    addi    a4, a4, 1
    j       .Lsha256_pad_zloop

.Lsha256_pad_len:
    /* Write 64-bit bit_len big-endian at block[56..63] */
    l32i    a6, a2, 36              /* bit_len_hi */
    extui   a7, a6, 24, 8
    s8i     a7, a5, 56
    extui   a7, a6, 16, 8
    s8i     a7, a5, 57
    extui   a7, a6, 8, 8
    s8i     a7, a5, 58
    s8i     a6, a5, 59

    l32i    a6, a2, 32              /* bit_len_lo */
    extui   a7, a6, 24, 8
    s8i     a7, a5, 60
    extui   a7, a6, 16, 8
    s8i     a7, a5, 61
    extui   a7, a6, 8, 8
    s8i     a7, a5, 62
    s8i     a6, a5, 63

    mov     a10, a2
    mov     a11, a5
    call8   .Lsha256_compress

    /* Emit 8 big-endian words to out32 (supports unaligned out32) */
    mov     a4, a2
    mov     a5, a3
    movi    a6, 8
.Lsha256_out_loop:
    l32i    a7, a4, 0
    extui   a8, a7, 24, 8
    s8i     a8, a5, 0
    extui   a8, a7, 16, 8
    s8i     a8, a5, 1
    extui   a8, a7, 8, 8
    s8i     a8, a5, 2
    s8i     a7, a5, 3
    addi    a4, a4, 4
    addi    a5, a5, 4
    addi    a6, a6, -1
    bnez    a6, .Lsha256_out_loop

    retw.n
    .size mc_sha256_final, .-mc_sha256_final

/* ----------------------------------------------------------------------------
 * void mc_sha256(const u8 *data, u32 len, u8 *out32)
 *   a2 = data, a3 = len, a4 = out32
 * Locals: ctx108 at sp+0..sp+107 (112 bytes) -> frame 112 + 32 = 144
 * ---------------------------------------------------------------------------- */
    .global mc_sha256
    .align 4
    .type mc_sha256, @function
mc_sha256:
    entry   sp, 144

    mov     a10, sp
    call8   mc_sha256_init

    mov     a10, sp
    mov     a11, a2
    mov     a12, a3
    call8   mc_sha256_update

    mov     a10, sp
    mov     a11, a4
    call8   mc_sha256_final

    retw.n
    .size mc_sha256, .-mc_sha256

/* ----------------------------------------------------------------------------
 * void mc_hmac_sha256(const u8 *key, u32 key_len,
 *                     const u8 *data, u32 data_len,
 *                     u8 *out, u32 out_len)
 *   a2 = key, a3 = key_len, a4 = data, a5 = data_len, a6 = out, a7 = out_len
 * Locals (304 bytes):
 *   sp+0   : ctx[108] (112B)
 *   sp+112 : k_block[64]
 *   sp+176 : pad[64]
 *   sp+240 : inner_hash[32]
 *   sp+272 : tag[32]
 * Frame: 304 + 32 = 336 bytes
 * ---------------------------------------------------------------------------- */
    .global mc_hmac_sha256
    .align 4
    .type mc_hmac_sha256, @function
mc_hmac_sha256:
    entry   sp, 336

    /* Zero k_block[64] at sp+112 */
    addi    a8, sp, 112
    movi    a9, 16
    movi    a10, 0
.Lhmac_zero_k:
    s32i    a10, a8, 0
    addi    a8, a8, 4
    addi    a9, a9, -1
    bnez    a9, .Lhmac_zero_k

    /* If key_len > 64, k_block[0..31] = sha256(key, key_len) */
    movi    a8, 64
    bgeu    a8, a3, .Lhmac_copy_k
    mov     a10, a2
    mov     a11, a3
    addi    a12, sp, 112
    call8   mc_sha256
    j       .Lhmac_build_ipad

.Lhmac_copy_k:
    beqz    a3, .Lhmac_build_ipad
    mov     a8, a2
    addi    a9, sp, 112
    mov     a10, a3
.Lhmac_copy_k_loop:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lhmac_copy_k_loop

.Lhmac_build_ipad:
    /* pad[i] = k_block[i] ^ 0x36 */
    addi    a8, sp, 112             /* k_block */
    movi    a9, 176
    add     a9, sp, a9              /* pad */
    movi    a10, 64
    movi    a12, 0x36
.Lhmac_ipad_loop:
    l8ui    a11, a8, 0
    xor     a11, a11, a12
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lhmac_ipad_loop

    /* inner_hash = SHA256(ipad || data) */
    mov     a10, sp
    call8   mc_sha256_init

    mov     a10, sp
    movi    a11, 176
    add     a11, sp, a11
    movi    a12, 64
    call8   mc_sha256_update

    mov     a10, sp
    mov     a11, a4
    mov     a12, a5
    call8   mc_sha256_update

    mov     a10, sp
    movi    a11, 240
    add     a11, sp, a11
    call8   mc_sha256_final

    /* pad[i] = k_block[i] ^ 0x5c */
    addi    a8, sp, 112
    movi    a9, 176
    add     a9, sp, a9
    movi    a10, 64
    movi    a12, 0x5c
.Lhmac_opad_loop:
    l8ui    a11, a8, 0
    xor     a11, a11, a12
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lhmac_opad_loop

    /* tag = SHA256(opad || inner_hash) */
    mov     a10, sp
    call8   mc_sha256_init

    mov     a10, sp
    movi    a11, 176
    add     a11, sp, a11
    movi    a12, 64
    call8   mc_sha256_update

    mov     a10, sp
    movi    a11, 240
    add     a11, sp, a11
    movi    a12, 32
    call8   mc_sha256_update

    mov     a10, sp
    movi    a11, 272
    add     a11, sp, a11
    call8   mc_sha256_final

    /* Copy min(out_len, 32) bytes from tag to out */
    movi    a8, 32
    bgeu    a8, a7, .Lhmac_len_ok
    mov     a7, a8
.Lhmac_len_ok:
    beqz    a7, .Lhmac_done
    movi    a8, 272
    add     a8, sp, a8
    mov     a9, a6
.Lhmac_out_loop:
    l8ui    a10, a8, 0
    s8i     a10, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a7, a7, -1
    bnez    a7, .Lhmac_out_loop

.Lhmac_done:
    retw.n
    .size mc_hmac_sha256, .-mc_hmac_sha256
