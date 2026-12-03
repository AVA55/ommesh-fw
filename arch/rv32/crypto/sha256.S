/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * FIPS 180-4 SHA-256 + RFC 2104 HMAC-SHA256
 *
 * Exports:
 *   mc_sha256_init(u8 *ctx108)
 *   mc_sha256_update(u8 *ctx108, const u8 *data, u32 len)
 *   mc_sha256_final(u8 *ctx108, u8 *out32)
 *   mc_sha256(const u8 *data, u32 len, u8 *out32)
 *   mc_hmac_sha256(const u8 *key, u32 key_len, const u8 *data, u32 data_len,
 *                  u8 *out, u32 out_len)
 *
 * Context layout (108 bytes, 4-byte aligned):
 *   +0..+31   : u32 h[8]
 *   +32..+39  : u64 bit_len (lo at +32, hi at +36)
 *   +40..+103 : u8  buf[64]
 *   +104..+107: u32 buf_len
 * ============================================================================ */

    .section .rodata.sha256, "a", @progbits
    .balign 4
    .type sha256_iv, @object
sha256_iv:
    .word 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    .word 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    .size sha256_iv, .-sha256_iv

    .balign 4
    .type sha256_k, @object
sha256_k:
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
    .size sha256_k, .-sha256_k

/* ----------------------------------------------------------------------------
 * Internal: sha256_compress(u32 *state, const u8 *block64)
 *   a0 = state (8x u32)
 *   a1 = block64 (arbitrary alignment, big-endian bytes)
 * ---------------------------------------------------------------------------- */
    .section .text.sha256_compress, "ax", @progbits
    .balign 4
    .type sha256_compress, @function
sha256_compress:
    /* Stack frame: 256 bytes for W[64] + 48 bytes for s0..s11 = 304 (16B aligned) */
    addi sp, sp, -304
    sw   s0,  256(sp)
    sw   s1,  260(sp)
    sw   s2,  264(sp)
    sw   s3,  268(sp)
    sw   s4,  272(sp)
    sw   s5,  276(sp)
    sw   s6,  280(sp)
    sw   s7,  284(sp)
    sw   s8,  288(sp)
    sw   s9,  292(sp)
    sw   s10, 296(sp)
    sw   s11, 300(sp)

    mv   s11, a0                /* s11 = state ptr */

    /* Load W[0..15] from big-endian block64 */
    mv   t0, sp                 /* dst = &W[0] */
    addi t1, sp, 64             /* end = &W[16] */
    mv   t2, a1                 /* src = block64 */
.Lsha256_load_w:
    lbu  t3, 0(t2)
    lbu  t4, 1(t2)
    lbu  t5, 2(t2)
    lbu  t6, 3(t2)
    slli t3, t3, 24
    slli t4, t4, 16
    slli t5, t5, 8
    or   t3, t3, t4
    or   t5, t5, t6
    or   t3, t3, t5
    sw   t3, 0(t0)
    addi t2, t2, 4
    addi t0, t0, 4
    bltu t0, t1, .Lsha256_load_w

    /* Expand W[16..63] */
    addi t1, sp, 256            /* end = &W[64] */
.Lsha256_exp_w:
    lw   a2, -60(t0)            /* w15 = W[i-15] */
    lw   a3, -8(t0)             /* w2  = W[i-2]  */

    /* s0 = rotr(w15, 7) ^ rotr(w15, 18) ^ (w15 >> 3) */
    srli t3, a2, 7
    slli t4, a2, 25
    or   t3, t3, t4
    srli t4, a2, 18
    slli t5, a2, 14
    or   t4, t4, t5
    srli t5, a2, 3
    xor  t3, t3, t4
    xor  t3, t3, t5             /* t3 = s0 */

    /* s1 = rotr(w2, 17) ^ rotr(w2, 19) ^ (w2 >> 10) */
    srli t4, a3, 17
    slli t5, a3, 15
    or   t4, t4, t5
    srli t5, a3, 19
    slli t6, a3, 13
    or   t5, t5, t6
    srli t6, a3, 10
    xor  t4, t4, t5
    xor  t4, t4, t6             /* t4 = s1 */

    lw   a4, -64(t0)            /* W[i-16] */
    lw   a5, -28(t0)            /* W[i-7] */
    add  a4, a4, t3
    add  a5, a5, t4
    add  a4, a4, a5
    sw   a4, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, .Lsha256_exp_w

    /* Load working variables a..h into s0..s7 */
    lw   s0,  0(s11)            /* a */
    lw   s1,  4(s11)            /* b */
    lw   s2,  8(s11)            /* c */
    lw   s3, 12(s11)            /* d */
    lw   s4, 16(s11)            /* e */
    lw   s5, 20(s11)            /* f */
    lw   s6, 24(s11)            /* g */
    lw   s7, 28(s11)            /* h */

    la   s8, sha256_k           /* K ptr */
    mv   s9, sp                 /* W ptr */
    addi s10, sp, 256           /* W end */

.Lsha256_round:
    /* S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25) */
    srli t0, s4, 6
    slli t1, s4, 26
    or   t0, t0, t1
    srli t1, s4, 11
    slli t2, s4, 21
    or   t1, t1, t2
    srli t2, s4, 25
    slli t3, s4, 7
    or   t2, t2, t3
    xor  t0, t0, t1
    xor  t0, t0, t2             /* t0 = S1 */

    /* ch = g ^ (e & (f ^ g)) */
    xor  t1, s5, s6
    and  t1, t1, s4
    xor  t1, t1, s6             /* t1 = ch */

    /* temp1 = h + S1 + ch + K[i] + W[i] */
    lw   t2, 0(s8)
    lw   t3, 0(s9)
    add  t0, t0, s7
    add  t0, t0, t1
    add  t2, t2, t3
    add  t0, t0, t2             /* t0 = temp1 */

    /* S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22) */
    srli t1, s0, 2
    slli t2, s0, 30
    or   t1, t1, t2
    srli t2, s0, 13
    slli t3, s0, 19
    or   t2, t2, t3
    srli t3, s0, 22
    slli t4, s0, 10
    or   t3, t3, t4
    xor  t1, t1, t2
    xor  t1, t1, t3             /* t1 = S0 */

    /* maj = (a & b) | (c & (a | b)) */
    or   t2, s0, s1
    and  t2, t2, s2
    and  t3, s0, s1
    or   t2, t2, t3             /* t2 = maj */

    add  t1, t1, t2             /* t1 = temp2 */

    /* Rotate state */
    mv   s7, s6                 /* h = g */
    mv   s6, s5                 /* g = f */
    mv   s5, s4                 /* f = e */
    add  s4, s3, t0             /* e = d + temp1 */
    mv   s3, s2                 /* d = c */
    mv   s2, s1                 /* c = b */
    mv   s1, s0                 /* b = a */
    add  s0, t0, t1             /* a = temp1 + temp2 */

    addi s8, s8, 4
    addi s9, s9, 4
    bltu s9, s10, .Lsha256_round

    /* Accumulate back into state[0..7] */
    lw   t0,  0(s11)
    lw   t1,  4(s11)
    lw   t2,  8(s11)
    lw   t3, 12(s11)
    add  t0, t0, s0
    add  t1, t1, s1
    add  t2, t2, s2
    add  t3, t3, s3
    sw   t0,  0(s11)
    sw   t1,  4(s11)
    sw   t2,  8(s11)
    sw   t3, 12(s11)

    lw   t0, 16(s11)
    lw   t1, 20(s11)
    lw   t2, 24(s11)
    lw   t3, 28(s11)
    add  t0, t0, s4
    add  t1, t1, s5
    add  t2, t2, s6
    add  t3, t3, s7
    sw   t0, 16(s11)
    sw   t1, 20(s11)
    sw   t2, 24(s11)
    sw   t3, 28(s11)

    lw   s0,  256(sp)
    lw   s1,  260(sp)
    lw   s2,  264(sp)
    lw   s3,  268(sp)
    lw   s4,  272(sp)
    lw   s5,  276(sp)
    lw   s6,  280(sp)
    lw   s7,  284(sp)
    lw   s8,  288(sp)
    lw   s9,  292(sp)
    lw   s10, 296(sp)
    lw   s11, 300(sp)
    addi sp, sp, 304
    ret
    .size sha256_compress, .-sha256_compress

/* ----------------------------------------------------------------------------
 * void mc_sha256_init(u8 *ctx108)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha256_init, "ax", @progbits
    .globl mc_sha256_init
    .balign 4
    .type mc_sha256_init, @function
mc_sha256_init:
    la   t0, sha256_iv
    lw   t1,  0(t0)
    lw   t2,  4(t0)
    lw   t3,  8(t0)
    lw   t4, 12(t0)
    sw   t1,  0(a0)
    sw   t2,  4(a0)
    sw   t3,  8(a0)
    sw   t4, 12(a0)
    lw   t1, 16(t0)
    lw   t2, 20(t0)
    lw   t3, 24(t0)
    lw   t4, 28(t0)
    sw   t1, 16(a0)
    sw   t2, 20(a0)
    sw   t3, 24(a0)
    sw   t4, 28(a0)
    sw   zero, 32(a0)           /* bit_len lo */
    sw   zero, 36(a0)           /* bit_len hi */
    sw   zero, 104(a0)          /* buf_len = 0 */
    ret
    .size mc_sha256_init, .-mc_sha256_init

/* ----------------------------------------------------------------------------
 * void mc_sha256_update(u8 *ctx108, const u8 *data, u32 len)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha256_update, "ax", @progbits
    .globl mc_sha256_update
    .balign 4
    .type mc_sha256_update, @function
mc_sha256_update:
    beqz a2, .Lsha256_upd_ret_fast

    addi sp, sp, -32
    sw   ra, 28(sp)
    sw   s0, 24(sp)
    sw   s1, 20(sp)
    sw   s2, 16(sp)
    sw   s3, 12(sp)

    mv   s0, a0                 /* ctx */
    mv   s1, a1                 /* data */
    mv   s2, a2                 /* len */

    /* bit_len += len * 8 */
    slli t0, s2, 3
    srli t1, s2, 29
    lw   t2, 32(s0)
    lw   t3, 36(s0)
    add  t4, t2, t0
    sltu t5, t4, t2
    add  t3, t3, t1
    add  t3, t3, t5
    sw   t4, 32(s0)
    sw   t3, 36(s0)

    lw   s3, 104(s0)            /* s3 = buf_len */

    /* If partial buffer exists, fill it first */
    beqz s3, .Lsha256_upd_direct
    addi t0, s0, 40
    add  t0, t0, s3             /* dst = ctx->buf + buf_len */
    li   t1, 64
.Lsha256_upd_fill:
    lbu  t2, 0(s1)
    sb   t2, 0(t0)
    addi s1, s1, 1
    addi t0, t0, 1
    addi s3, s3, 1
    addi s2, s2, -1
    beq  s3, t1, .Lsha256_upd_flush
    bnez s2, .Lsha256_upd_fill
    j    .Lsha256_upd_done

.Lsha256_upd_flush:
    mv   a0, s0
    addi a1, s0, 40
    call sha256_compress
    li   s3, 0

.Lsha256_upd_direct:
    li   t0, 64
    bltu s2, t0, .Lsha256_upd_tail
.Lsha256_upd_blk_loop:
    mv   a0, s0
    mv   a1, s1
    call sha256_compress
    addi s1, s1, 64
    addi s2, s2, -64
    li   t0, 64
    bgeu s2, t0, .Lsha256_upd_blk_loop

.Lsha256_upd_tail:
    beqz s2, .Lsha256_upd_done
    addi t0, s0, 40
.Lsha256_upd_tail_loop:
    lbu  t1, 0(s1)
    sb   t1, 0(t0)
    addi s1, s1, 1
    addi t0, t0, 1
    addi s3, s3, 1
    addi s2, s2, -1
    bnez s2, .Lsha256_upd_tail_loop

.Lsha256_upd_done:
    sw   s3, 104(s0)
    lw   s3, 12(sp)
    lw   s2, 16(sp)
    lw   s1, 20(sp)
    lw   s0, 24(sp)
    lw   ra, 28(sp)
    addi sp, sp, 32
.Lsha256_upd_ret_fast:
    ret
    .size mc_sha256_update, .-mc_sha256_update

/* ----------------------------------------------------------------------------
 * void mc_sha256_final(u8 *ctx108, u8 *out32)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha256_final, "ax", @progbits
    .globl mc_sha256_final
    .balign 4
    .type mc_sha256_final, @function
mc_sha256_final:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0,  8(sp)
    sw   s1,  4(sp)

    mv   s0, a0                 /* ctx */
    mv   s1, a1                 /* out32 */

    lw   t0, 104(s0)            /* buf_len (0..63) */
    addi t1, s0, 40             /* buf base */
    add  t2, t1, t0             /* &buf[buf_len] */
    li   t3, 0x80
    sb   t3, 0(t2)
    addi t0, t0, 1
    addi t2, t2, 1

    li   t4, 56
    bleu t0, t4, .Lsha256_fin_pad56

    /* buf_len > 56: zero through byte 64, compress, reset buf_len = 0 */
    addi t5, s0, 104            /* &buf[64] */
.Lsha256_fin_zero64:
    bgeu t2, t5, .Lsha256_fin_comp1
    sb   zero, 0(t2)
    addi t2, t2, 1
    j    .Lsha256_fin_zero64

.Lsha256_fin_comp1:
    mv   a0, s0
    addi a1, s0, 40
    call sha256_compress
    addi t2, s0, 40             /* start zeroing from buf[0] */

.Lsha256_fin_pad56:
    addi t5, s0, 96             /* &buf[56] */
.Lsha256_fin_zero56:
    bgeu t2, t5, .Lsha256_fin_len
    sb   zero, 0(t2)
    addi t2, t2, 1
    j    .Lsha256_fin_zero56

.Lsha256_fin_len:
    /* Write 64-bit bit_len big-endian at buf[56..63] (ctx+96..103) */
    lw   t0, 36(s0)             /* hi */
    lw   t1, 32(s0)             /* lo */
    srli t2, t0, 24
    sb   t2, 96(s0)
    srli t2, t0, 16
    sb   t2, 97(s0)
    srli t2, t0, 8
    sb   t2, 98(s0)
    sb   t0, 99(s0)
    srli t2, t1, 24
    sb   t2, 100(s0)
    srli t2, t1, 16
    sb   t2, 101(s0)
    srli t2, t1, 8
    sb   t2, 102(s0)
    sb   t1, 103(s0)

    mv   a0, s0
    addi a1, s0, 40
    call sha256_compress

    /* Store h[0..7] big-endian to out32 */
    mv   t0, s0                 /* &h[0] */
    addi t1, s0, 32             /* &h[8] */
    mv   t2, s1                 /* out */
.Lsha256_fin_out:
    lw   t3, 0(t0)
    srli t4, t3, 24
    sb   t4, 0(t2)
    srli t4, t3, 16
    sb   t4, 1(t2)
    srli t4, t3, 8
    sb   t4, 2(t2)
    sb   t3, 3(t2)
    addi t0, t0, 4
    addi t2, t2, 4
    bltu t0, t1, .Lsha256_fin_out

    lw   s1,  4(sp)
    lw   s0,  8(sp)
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret
    .size mc_sha256_final, .-mc_sha256_final

/* ----------------------------------------------------------------------------
 * void mc_sha256(const u8 *data, u32 len, u8 *out32)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha256, "ax", @progbits
    .globl mc_sha256
    .balign 4
    .type mc_sha256, @function
mc_sha256:
    /* Stack: 112 bytes ctx + 16 bytes saved regs = 128 (16B aligned) */
    addi sp, sp, -128
    sw   ra, 124(sp)
    sw   s0, 120(sp)
    sw   s1, 116(sp)
    sw   s2, 112(sp)

    mv   s0, a0                 /* data */
    mv   s1, a1                 /* len */
    mv   s2, a2                 /* out32 */

    mv   a0, sp
    call mc_sha256_init

    mv   a0, sp
    mv   a1, s0
    mv   a2, s1
    call mc_sha256_update

    mv   a0, sp
    mv   a1, s2
    call mc_sha256_final

    lw   s2, 112(sp)
    lw   s1, 116(sp)
    lw   s0, 120(sp)
    lw   ra, 124(sp)
    addi sp, sp, 128
    ret
    .size mc_sha256, .-mc_sha256

/* ----------------------------------------------------------------------------
 * void mc_hmac_sha256(const u8 *key, u32 key_len, const u8 *data, u32 data_len,
 *                     u8 *out, u32 out_len)
 *   a0=key, a1=key_len, a2=data, a3=data_len, a4=out, a5=out_len
 * ---------------------------------------------------------------------------- */
    .section .text.mc_hmac_sha256, "ax", @progbits
    .globl mc_hmac_sha256
    .balign 4
    .type mc_hmac_sha256, @function
mc_hmac_sha256:
    /* Stack layout (304 bytes, 16B aligned):
     *   0..111   : sha256 ctx (108B)
     *   112..175 : k_block[64]
     *   176..239 : pad[64]
     *   240..271 : digest[32]
     *   272..303 : saved ra, s0..s6
     */
    addi sp, sp, -304
    sw   ra, 300(sp)
    sw   s0, 296(sp)
    sw   s1, 292(sp)
    sw   s2, 288(sp)
    sw   s3, 284(sp)
    sw   s4, 280(sp)
    sw   s5, 276(sp)
    sw   s6, 272(sp)

    mv   s0, a0                 /* key */
    mv   s1, a1                 /* key_len */
    mv   s2, a2                 /* data */
    mv   s3, a3                 /* data_len */
    mv   s4, a4                 /* out */
    mv   s5, a5                 /* out_len */

    /* Zero k_block[0..63] at sp+112 */
    addi t0, sp, 112
    addi t1, sp, 176
.Lhmac_zero_k:
    sw   zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, .Lhmac_zero_k

    /* If key_len > 64: k_block = SHA256(key), else copy key */
    li   t0, 64
    bleu s1, t0, .Lhmac_copy_k
    mv   a0, s0
    mv   a1, s1
    addi a2, sp, 112
    call mc_sha256
    j    .Lhmac_ipad

.Lhmac_copy_k:
    beqz s1, .Lhmac_ipad
    addi t0, sp, 112
    mv   t1, s0
    mv   t2, s1
.Lhmac_copy_k_loop:
    lbu  t3, 0(t1)
    sb   t3, 0(t0)
    addi t1, t1, 1
    addi t0, t0, 1
    addi t2, t2, -1
    bnez t2, .Lhmac_copy_k_loop

.Lhmac_ipad:
    /* pad[i] = k_block[i] ^ 0x36 (wordwise with 0x36363636) */
    li   t4, 0x36363636
    addi t0, sp, 112
    addi t1, sp, 176
    addi t2, sp, 176
.Lhmac_ipad_loop:
    lw   t3, 0(t0)
    xor  t3, t3, t4
    sw   t3, 0(t2)
    addi t0, t0, 4
    addi t2, t2, 4
    bltu t0, t1, .Lhmac_ipad_loop

    /* Inner hash: SHA256(ipad || data) -> digest (sp+240) */
    mv   a0, sp
    call mc_sha256_init
    mv   a0, sp
    addi a1, sp, 176
    li   a2, 64
    call mc_sha256_update
    mv   a0, sp
    mv   a1, s2
    mv   a2, s3
    call mc_sha256_update
    mv   a0, sp
    addi a1, sp, 240
    call mc_sha256_final

    /* pad[i] = k_block[i] ^ 0x5c (wordwise with 0x5c5c5c5c) */
    li   t4, 0x5c5c5c5c
    addi t0, sp, 112
    addi t1, sp, 176
    addi t2, sp, 176
.Lhmac_opad_loop:
    lw   t3, 0(t0)
    xor  t3, t3, t4
    sw   t3, 0(t2)
    addi t0, t0, 4
    addi t2, t2, 4
    bltu t0, t1, .Lhmac_opad_loop

    /* Outer hash: SHA256(opad || inner_digest) -> digest (sp+240) */
    mv   a0, sp
    call mc_sha256_init
    mv   a0, sp
    addi a1, sp, 176
    li   a2, 64
    call mc_sha256_update
    mv   a0, sp
    addi a1, sp, 240
    li   a2, 32
    call mc_sha256_update
    mv   a0, sp
    addi a1, sp, 240
    call mc_sha256_final

    /* Copy min(out_len, 32) bytes to out */
    li   t0, 32
    bleu s5, t0, .Lhmac_out_ok
    mv   s5, t0
.Lhmac_out_ok:
    beqz s5, .Lhmac_done
    addi t0, sp, 240
    mv   t1, s4
    mv   t2, s5
.Lhmac_out_loop:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, .Lhmac_out_loop

.Lhmac_done:
    lw   s6, 272(sp)
    lw   s5, 276(sp)
    lw   s4, 280(sp)
    lw   s3, 284(sp)
    lw   s2, 288(sp)
    lw   s1, 292(sp)
    lw   s0, 296(sp)
    lw   ra, 300(sp)
    addi sp, sp, 304
    ret
    .size mc_hmac_sha256, .-mc_hmac_sha256
