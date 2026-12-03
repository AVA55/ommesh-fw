/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * FIPS 180-4 SHA-512
 *
 * Exports:
 *   mc_sha512_init(u8 *ctx216)
 *   mc_sha512_update(u8 *ctx216, const u8 *data, u32 len)
 *   mc_sha512_final(u8 *ctx216, u8 *out64)
 *   mc_sha512(const u8 *data, u32 len, u8 *out64)
 *
 * Context layout (216 bytes, 4-byte aligned):
 *   +0..+63   : u64 h[8] (native little-endian: lo at +0, hi at +4)
 *   +64..+79  : u128 bit_len (4x u32 LE: w0 at +64 .. w3 at +76)
 *   +80..+207 : u8 buf[128]
 *   +208..+211: u32 buf_len (0..127)
 *   +212..+215: u32 pad
 * ============================================================================ */

    .section .rodata.sha512, "a", @progbits
    .balign 4
    .type sha512_iv, @object
sha512_iv:
    .word 0xf3bcc908, 0x6a09e667
    .word 0x84caa73b, 0xbb67ae85
    .word 0xfe94f82b, 0x3c6ef372
    .word 0x5f1d36f1, 0xa54ff53a
    .word 0xade682d1, 0x510e527f
    .word 0x2b3e6c1f, 0x9b05688c
    .word 0xfb41bd6b, 0x1f83d9ab
    .word 0x137e2179, 0x5be0cd19
    .size sha512_iv, .-sha512_iv

    .balign 4
    .type sha512_k, @object
sha512_k:
    .word 0xd728ae22, 0x428a2f98
    .word 0x23ef65cd, 0x71374491
    .word 0xec4d3b2f, 0xb5c0fbcf
    .word 0x8189dbbc, 0xe9b5dba5
    .word 0xf348b538, 0x3956c25b
    .word 0xb605d019, 0x59f111f1
    .word 0xaf194f9b, 0x923f82a4
    .word 0xda6d8118, 0xab1c5ed5
    .word 0xa3030242, 0xd807aa98
    .word 0x45706fbe, 0x12835b01
    .word 0x4ee4b28c, 0x243185be
    .word 0xd5ffb4e2, 0x550c7dc3
    .word 0xf27b896f, 0x72be5d74
    .word 0x3b1696b1, 0x80deb1fe
    .word 0x25c71235, 0x9bdc06a7
    .word 0xcf692694, 0xc19bf174
    .word 0x9ef14ad2, 0xe49b69c1
    .word 0x384f25e3, 0xefbe4786
    .word 0x8b8cd5b5, 0x0fc19dc6
    .word 0x77ac9c65, 0x240ca1cc
    .word 0x592b0275, 0x2de92c6f
    .word 0x6ea6e483, 0x4a7484aa
    .word 0xbd41fbd4, 0x5cb0a9dc
    .word 0x831153b5, 0x76f988da
    .word 0xee66dfab, 0x983e5152
    .word 0x2db43210, 0xa831c66d
    .word 0x98fb213f, 0xb00327c8
    .word 0xbeef0ee4, 0xbf597fc7
    .word 0x3da88fc2, 0xc6e00bf3
    .word 0x930aa725, 0xd5a79147
    .word 0xe003826f, 0x06ca6351
    .word 0x0a0e6e70, 0x14292967
    .word 0x46d22ffc, 0x27b70a85
    .word 0x5c26c926, 0x2e1b2138
    .word 0x5ac42aed, 0x4d2c6dfc
    .word 0x9d95b3df, 0x53380d13
    .word 0x8baf63de, 0x650a7354
    .word 0x3c77b2a8, 0x766a0abb
    .word 0x47edaee6, 0x81c2c92e
    .word 0x1482353b, 0x92722c85
    .word 0x4cf10364, 0xa2bfe8a1
    .word 0xbc423001, 0xa81a664b
    .word 0xd0f89791, 0xc24b8b70
    .word 0x0654be30, 0xc76c51a3
    .word 0xd6ef5218, 0xd192e819
    .word 0x5565a910, 0xd6990624
    .word 0x5771202a, 0xf40e3585
    .word 0x32bbd1b8, 0x106aa070
    .word 0xb8d2d0c8, 0x19a4c116
    .word 0x5141ab53, 0x1e376c08
    .word 0xdf8eeb99, 0x2748774c
    .word 0xe19b48a8, 0x34b0bcb5
    .word 0xc5c95a63, 0x391c0cb3
    .word 0xe3418acb, 0x4ed8aa4a
    .word 0x7763e373, 0x5b9cca4f
    .word 0xd6b2b8a3, 0x682e6ff3
    .word 0x5defb2fc, 0x748f82ee
    .word 0x43172f60, 0x78a5636f
    .word 0xa1f0ab72, 0x84c87814
    .word 0x1a6439ec, 0x8cc70208
    .word 0x23631e28, 0x90befffa
    .word 0xde82bde9, 0xa4506ceb
    .word 0xb2c67915, 0xbef9a3f7
    .word 0xe372532b, 0xc67178f2
    .word 0xea26619c, 0xca273ece
    .word 0x21c0c207, 0xd186b8c7
    .word 0xcde0eb1e, 0xeada7dd6
    .word 0xee6ed178, 0xf57d4f7f
    .word 0x72176fba, 0x06f067aa
    .word 0xa2c898a6, 0x0a637dc5
    .word 0xbef90dae, 0x113f9804
    .word 0x131c471b, 0x1b710b35
    .word 0x23047d84, 0x28db77f5
    .word 0x40c72493, 0x32caab7b
    .word 0x15c9bebc, 0x3c9ebe0a
    .word 0x9c100d4c, 0x431d67c4
    .word 0xcb3e42b6, 0x4cc5d4be
    .word 0xfc657e2a, 0x597f299c
    .word 0x3ad6faec, 0x5fcb6fab
    .word 0x4a475817, 0x6c44198c
    .size sha512_k, .-sha512_k

.macro ADD64 dlo, dhi, slo, shi, tmp
    add  \dlo, \dlo, \slo
    sltu \tmp, \dlo, \slo
    add  \dhi, \dhi, \shi
    add  \dhi, \dhi, \tmp
.endm

.macro ROTR64_LT32 dlo, dhi, slo, shi, n, m, tmp
    srli \dlo, \slo, \n
    slli \tmp, \shi, \m
    or   \dlo, \dlo, \tmp
    srli \dhi, \shi, \n
    slli \tmp, \slo, \m
    or   \dhi, \dhi, \tmp
.endm

.macro ROTR64_GT32 dlo, dhi, slo, shi, k, m, tmp
    srli \dlo, \shi, \k
    slli \tmp, \slo, \m
    or   \dlo, \dlo, \tmp
    srli \dhi, \slo, \k
    slli \tmp, \shi, \m
    or   \dhi, \dhi, \tmp
.endm

.macro SHR64_LT32 dlo, dhi, slo, shi, n, m, tmp
    srli \dlo, \slo, \n
    slli \tmp, \shi, \m
    or   \dlo, \dlo, \tmp
    srli \dhi, \shi, \n
.endm

/* ----------------------------------------------------------------------------
 * Internal: sha512_compress(u64 *state, const u8 *block128)
 *   a0 = state (8x u64 LE)
 *   a1 = block128 (arbitrary alignment, big-endian bytes)
 * ---------------------------------------------------------------------------- */
    .section .text.sha512_compress, "ax", @progbits
    .balign 4
    .type sha512_compress, @function
sha512_compress:
    /* Stack layout (240 bytes, 16B aligned):
     *   0..127   : rolling W[16] (16 x 8B)
     *   128..191 : working state v[8] (a..h, 8 x 8B)
     *   192..239 : saved s0..s11 (48B)
     */
    addi sp, sp, -240
    sw   s0,  192(sp)
    sw   s1,  196(sp)
    sw   s2,  200(sp)
    sw   s3,  204(sp)
    sw   s4,  208(sp)
    sw   s5,  212(sp)
    sw   s6,  216(sp)
    sw   s7,  220(sp)
    sw   s8,  224(sp)
    sw   s9,  228(sp)
    sw   s10, 232(sp)
    sw   s11, 236(sp)

    mv   s0, a0                 /* state ptr */

    /* Load W[0..15] from big-endian block128 */
    mv   t0, sp                 /* dst = &W[0] */
    addi t1, sp, 128            /* end = &W[16] */
    mv   t2, a1                 /* src = block128 */
.Lsha512_load_w:
    /* High 32 bits from bytes 0..3 */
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
    sw   t3, 4(t0)

    /* Low 32 bits from bytes 4..7 */
    lbu  t3, 4(t2)
    lbu  t4, 5(t2)
    lbu  t5, 6(t2)
    lbu  t6, 7(t2)
    slli t3, t3, 24
    slli t4, t4, 16
    slli t5, t5, 8
    or   t3, t3, t4
    or   t5, t5, t6
    or   t3, t3, t5
    sw   t3, 0(t0)

    addi t2, t2, 8
    addi t0, t0, 8
    bltu t0, t1, .Lsha512_load_w

    /* Copy state[0..7] -> v[0..7] at sp+128 */
    mv   t0, s0
    addi t1, sp, 128
    addi t2, sp, 192
.Lsha512_copy_v:
    lw   t3, 0(t0)
    lw   t4, 4(t0)
    sw   t3, 0(t1)
    sw   t4, 4(t1)
    addi t0, t0, 8
    addi t1, t1, 8
    bltu t1, t2, .Lsha512_copy_v

    la   s1, sha512_k           /* K ptr */
    li   s2, 0                  /* i = 0 */

.Lsha512_round:
    andi t0, s2, 15
    slli t0, t0, 3
    add  s5, sp, t0             /* s5 = &W[i & 15] */

    li   t0, 16
    bltu s2, t0, .Lsha512_have_w

    /* Expand rolling W[i & 15] = W[i&15] + s0(W[(i+1)&15]) + W[(i+9)&15] + s1(W[(i+14)&15]) */
    addi t0, s2, 1
    andi t0, t0, 15
    slli t0, t0, 3
    add  t0, sp, t0
    lw   a0, 0(t0)              /* w15_lo */
    lw   a1, 4(t0)              /* w15_hi */

    ROTR64_LT32 t0, t1, a0, a1, 1, 31, t6
    ROTR64_LT32 t2, t3, a0, a1, 8, 24, t6
    SHR64_LT32  t4, t5, a0, a1, 7, 25, t6
    xor  s6, t0, t2
    xor  s6, s6, t4             /* s0_lo */
    xor  s7, t1, t3
    xor  s7, s7, t5             /* s0_hi */

    addi t0, s2, 14
    andi t0, t0, 15
    slli t0, t0, 3
    add  t0, sp, t0
    lw   a0, 0(t0)              /* w2_lo */
    lw   a1, 4(t0)              /* w2_hi */

    ROTR64_LT32 t0, t1, a0, a1, 19, 13, t6
    ROTR64_GT32 t2, t3, a0, a1, 29, 3, t6
    SHR64_LT32  t4, t5, a0, a1, 6, 26, t6
    xor  s8, t0, t2
    xor  s8, s8, t4             /* s1_lo */
    xor  s9, t1, t3
    xor  s9, s9, t5             /* s1_hi */

    lw   a0, 0(s5)              /* w16_lo */
    lw   a1, 4(s5)              /* w16_hi */
    ADD64 a0, a1, s6, s7, t6
    ADD64 a0, a1, s8, s9, t6

    addi t0, s2, 9
    andi t0, t0, 15
    slli t0, t0, 3
    add  t0, sp, t0
    lw   t2, 0(t0)              /* w7_lo */
    lw   t3, 4(t0)              /* w7_hi */
    ADD64 a0, a1, t2, t3, t6

    sw   a0, 0(s5)
    sw   a1, 4(s5)

.Lsha512_have_w:
    lw   s6, 0(s5)              /* W_lo */
    lw   s7, 4(s5)              /* W_hi */

    /* S1 = rotr(e, 14) ^ rotr(e, 18) ^ rotr(e, 41) */
    lw   a0, 160(sp)            /* e_lo */
    lw   a1, 164(sp)            /* e_hi */
    ROTR64_LT32 t0, t1, a0, a1, 14, 18, t6
    ROTR64_LT32 t2, t3, a0, a1, 18, 14, t6
    ROTR64_GT32 t4, t5, a0, a1, 9, 23, t6
    xor  s3, t0, t2
    xor  s3, s3, t4             /* t1_lo = S1_lo */
    xor  s4, t1, t3
    xor  s4, s4, t5             /* t1_hi = S1_hi */

    /* ch = g ^ (e & (f ^ g)) */
    lw   t0, 168(sp)            /* f_lo */
    lw   t1, 172(sp)            /* f_hi */
    lw   t2, 176(sp)            /* g_lo */
    lw   t3, 180(sp)            /* g_hi */
    xor  t0, t0, t2
    and  t0, t0, a0
    xor  t0, t0, t2             /* ch_lo */
    xor  t1, t1, t3
    and  t1, t1, a1
    xor  t1, t1, t3             /* ch_hi */

    /* t1 = S1 + ch + h + K[i] + W[i] */
    ADD64 s3, s4, t0, t1, t6
    lw   t0, 184(sp)            /* h_lo */
    lw   t1, 188(sp)            /* h_hi */
    ADD64 s3, s4, t0, t1, t6
    lw   t0, 0(s1)              /* K_lo */
    lw   t1, 4(s1)              /* K_hi */
    ADD64 s3, s4, t0, t1, t6
    ADD64 s3, s4, s6, s7, t6

    /* S0 = rotr(a, 28) ^ rotr(a, 34) ^ rotr(a, 39) */
    lw   a0, 128(sp)            /* a_lo */
    lw   a1, 132(sp)            /* a_hi */
    ROTR64_LT32 t0, t1, a0, a1, 28, 4, t6
    ROTR64_GT32 t2, t3, a0, a1, 2, 30, t6
    ROTR64_GT32 t4, t5, a0, a1, 7, 25, t6
    xor  s8, t0, t2
    xor  s8, s8, t4             /* t2_lo = S0_lo */
    xor  s9, t1, t3
    xor  s9, s9, t5             /* t2_hi = S0_hi */

    /* maj = (a & b) | (c & (a | b)) */
    lw   t0, 136(sp)            /* b_lo */
    lw   t1, 140(sp)            /* b_hi */
    lw   t2, 144(sp)            /* c_lo */
    lw   t3, 148(sp)            /* c_hi */
    or   t4, a0, t0
    and  t4, t4, t2
    and  t5, a0, t0
    or   t4, t4, t5             /* maj_lo */
    or   t5, a1, t1
    and  t5, t5, t3
    and  t6, a1, t1
    or   t5, t5, t6             /* maj_hi */

    /* t2 = S0 + maj */
    ADD64 s8, s9, t4, t5, t6

    /* Rotate v[0..7] */
    /* h = g */
    lw   t4, 176(sp)
    lw   t5, 180(sp)
    sw   t4, 184(sp)
    sw   t5, 188(sp)
    /* g = f */
    lw   t4, 168(sp)
    lw   t5, 172(sp)
    sw   t4, 176(sp)
    sw   t5, 180(sp)
    /* f = e */
    lw   t4, 160(sp)
    lw   t5, 164(sp)
    sw   t4, 168(sp)
    sw   t5, 172(sp)
    /* e = d + t1 */
    lw   t4, 152(sp)
    lw   t5, 156(sp)
    ADD64 t4, t5, s3, s4, t6
    sw   t4, 160(sp)
    sw   t5, 164(sp)
    /* d = c */
    sw   t2, 152(sp)
    sw   t3, 156(sp)
    /* c = b */
    sw   t0, 144(sp)
    sw   t1, 148(sp)
    /* b = a */
    sw   a0, 136(sp)
    sw   a1, 140(sp)
    /* a = t1 + t2 */
    ADD64 s3, s4, s8, s9, t6
    sw   s3, 128(sp)
    sw   s4, 132(sp)

    addi s1, s1, 8
    addi s2, s2, 1
    li   t0, 80
    bltu s2, t0, .Lsha512_round

    /* Accumulate v[0..7] into state[0..7] */
    mv   t0, s0
    addi t1, sp, 128
    addi t2, sp, 192
.Lsha512_acc:
    lw   t3, 0(t0)
    lw   t4, 4(t0)
    lw   a0, 0(t1)
    lw   a1, 4(t1)
    ADD64 t3, t4, a0, a1, t6
    sw   t3, 0(t0)
    sw   t4, 4(t0)
    addi t0, t0, 8
    addi t1, t1, 8
    bltu t1, t2, .Lsha512_acc

    lw   s0,  192(sp)
    lw   s1,  196(sp)
    lw   s2,  200(sp)
    lw   s3,  204(sp)
    lw   s4,  208(sp)
    lw   s5,  212(sp)
    lw   s6,  216(sp)
    lw   s7,  220(sp)
    lw   s8,  224(sp)
    lw   s9,  228(sp)
    lw   s10, 232(sp)
    lw   s11, 236(sp)
    addi sp, sp, 240
    ret
    .size sha512_compress, .-sha512_compress

/* ----------------------------------------------------------------------------
 * void mc_sha512_init(u8 *ctx216)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha512_init, "ax", @progbits
    .globl mc_sha512_init
    .balign 4
    .type mc_sha512_init, @function
mc_sha512_init:
    la   t0, sha512_iv
    mv   t1, a0
    addi t2, a0, 64
.Lsha512_init_loop:
    lw   t3, 0(t0)
    lw   t4, 4(t0)
    sw   t3, 0(t1)
    sw   t4, 4(t1)
    addi t0, t0, 8
    addi t1, t1, 8
    bltu t1, t2, .Lsha512_init_loop

    sw   zero, 64(a0)           /* bit_len w0..w3 */
    sw   zero, 68(a0)
    sw   zero, 72(a0)
    sw   zero, 76(a0)
    sw   zero, 208(a0)          /* buf_len = 0 */
    sw   zero, 212(a0)          /* pad = 0 */
    ret
    .size mc_sha512_init, .-mc_sha512_init

/* ----------------------------------------------------------------------------
 * void mc_sha512_update(u8 *ctx216, const u8 *data, u32 len)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha512_update, "ax", @progbits
    .globl mc_sha512_update
    .balign 4
    .type mc_sha512_update, @function
mc_sha512_update:
    beqz a2, .Lsha512_upd_ret_fast

    addi sp, sp, -32
    sw   ra, 28(sp)
    sw   s0, 24(sp)
    sw   s1, 20(sp)
    sw   s2, 16(sp)
    sw   s3, 12(sp)

    mv   s0, a0                 /* ctx */
    mv   s1, a1                 /* data */
    mv   s2, a2                 /* len */

    /* Add len * 8 into 128-bit bit_len at ctx+64..79 */
    slli t0, s2, 3              /* add0 */
    srli t1, s2, 29             /* add1 */
    lw   t2, 64(s0)
    add  t2, t2, t0
    sltu t3, t2, t0             /* c0 */
    sw   t2, 64(s0)

    lw   t2, 68(s0)
    add  t4, t2, t1
    sltu t5, t4, t1             /* c1a */
    add  t2, t4, t3
    sltu t6, t2, t3             /* c1b */
    or   t3, t5, t6             /* c1 */
    sw   t2, 68(s0)

    lw   t2, 72(s0)
    add  t2, t2, t3
    sltu t3, t2, t3             /* c2 */
    sw   t2, 72(s0)

    lw   t2, 76(s0)
    add  t2, t2, t3
    sw   t2, 76(s0)

    lw   s3, 208(s0)            /* buf_len */

    /* Fill partial block if buf_len > 0 */
    beqz s3, .Lsha512_upd_direct
    addi t0, s0, 80
    add  t0, t0, s3
    li   t1, 128
.Lsha512_upd_fill:
    lbu  t2, 0(s1)
    sb   t2, 0(t0)
    addi s1, s1, 1
    addi t0, t0, 1
    addi s3, s3, 1
    addi s2, s2, -1
    beq  s3, t1, .Lsha512_upd_flush
    bnez s2, .Lsha512_upd_fill
    j    .Lsha512_upd_done

.Lsha512_upd_flush:
    mv   a0, s0
    addi a1, s0, 80
    call sha512_compress
    li   s3, 0

.Lsha512_upd_direct:
    li   t0, 128
    bltu s2, t0, .Lsha512_upd_tail
.Lsha512_upd_blk:
    mv   a0, s0
    mv   a1, s1
    call sha512_compress
    addi s1, s1, 128
    addi s2, s2, -128
    li   t0, 128
    bgeu s2, t0, .Lsha512_upd_blk

.Lsha512_upd_tail:
    beqz s2, .Lsha512_upd_done
    addi t0, s0, 80
.Lsha512_upd_tail_loop:
    lbu  t1, 0(s1)
    sb   t1, 0(t0)
    addi s1, s1, 1
    addi t0, t0, 1
    addi s3, s3, 1
    addi s2, s2, -1
    bnez s2, .Lsha512_upd_tail_loop

.Lsha512_upd_done:
    sw   s3, 208(s0)
    lw   s3, 12(sp)
    lw   s2, 16(sp)
    lw   s1, 20(sp)
    lw   s0, 24(sp)
    lw   ra, 28(sp)
    addi sp, sp, 32
.Lsha512_upd_ret_fast:
    ret
    .size mc_sha512_update, .-mc_sha512_update

/* ----------------------------------------------------------------------------
 * void mc_sha512_final(u8 *ctx216, u8 *out64)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha512_final, "ax", @progbits
    .globl mc_sha512_final
    .balign 4
    .type mc_sha512_final, @function
mc_sha512_final:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0,  8(sp)
    sw   s1,  4(sp)

    mv   s0, a0                 /* ctx */
    mv   s1, a1                 /* out64 */

    lw   t0, 208(s0)            /* buf_len (0..127) */
    addi t1, s0, 80             /* buf base */
    add  t2, t1, t0
    li   t3, 0x80
    sb   t3, 0(t2)
    addi t0, t0, 1
    addi t2, t2, 1

    li   t4, 112
    bleu t0, t4, .Lsha512_fin_pad112

    /* buf_len > 112: zero through byte 128, compress, reset to buf[0] */
    addi t5, s0, 208
.Lsha512_fin_zero128:
    bgeu t2, t5, .Lsha512_fin_comp1
    sb   zero, 0(t2)
    addi t2, t2, 1
    j    .Lsha512_fin_zero128

.Lsha512_fin_comp1:
    mv   a0, s0
    addi a1, s0, 80
    call sha512_compress
    addi t2, s0, 80

.Lsha512_fin_pad112:
    addi t5, s0, 192            /* &buf[112] */
.Lsha512_fin_zero112:
    bgeu t2, t5, .Lsha512_fin_len
    sb   zero, 0(t2)
    addi t2, t2, 1
    j    .Lsha512_fin_zero112

.Lsha512_fin_len:
    /* Write 128-bit bit_len big-endian to buf[112..127] (ctx+192..207) */
    /* w3 -> +192, w2 -> +196, w1 -> +200, w0 -> +204 */
    addi t0, s0, 76             /* src: w3 down to w0 */
    addi t1, s0, 192            /* dst: +192 up to +208 */
    addi t2, s0, 208
.Lsha512_fin_len_loop:
    lw   t3, 0(t0)
    srli t4, t3, 24
    sb   t4, 0(t1)
    srli t4, t3, 16
    sb   t4, 1(t1)
    srli t4, t3, 8
    sb   t4, 2(t1)
    sb   t3, 3(t1)
    addi t0, t0, -4
    addi t1, t1, 4
    bltu t1, t2, .Lsha512_fin_len_loop

    mv   a0, s0
    addi a1, s0, 80
    call sha512_compress

    /* Store h[0..7] big-endian to out64 */
    mv   t0, s0
    addi t1, s0, 64
    mv   t2, s1
.Lsha512_fin_out:
    lw   t3, 4(t0)              /* hi word */
    srli t4, t3, 24
    sb   t4, 0(t2)
    srli t4, t3, 16
    sb   t4, 1(t2)
    srli t4, t3, 8
    sb   t4, 2(t2)
    sb   t3, 3(t2)
    lw   t3, 0(t0)              /* lo word */
    srli t4, t3, 24
    sb   t4, 4(t2)
    srli t4, t3, 16
    sb   t4, 5(t2)
    srli t4, t3, 8
    sb   t4, 6(t2)
    sb   t3, 7(t2)
    addi t0, t0, 8
    addi t2, t2, 8
    bltu t0, t1, .Lsha512_fin_out

    lw   s1,  4(sp)
    lw   s0,  8(sp)
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret
    .size mc_sha512_final, .-mc_sha512_final

/* ----------------------------------------------------------------------------
 * void mc_sha512(const u8 *data, u32 len, u8 *out64)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha512, "ax", @progbits
    .globl mc_sha512
    .balign 4
    .type mc_sha512, @function
mc_sha512:
    /* Stack: 224 bytes ctx (216B padded to 16B) + 16 bytes saved = 240 */
    addi sp, sp, -240
    sw   ra, 236(sp)
    sw   s0, 232(sp)
    sw   s1, 228(sp)
    sw   s2, 224(sp)

    mv   s0, a0                 /* data */
    mv   s1, a1                 /* len */
    mv   s2, a2                 /* out64 */

    mv   a0, sp
    call mc_sha512_init

    mv   a0, sp
    mv   a1, s0
    mv   a2, s1
    call mc_sha512_update

    mv   a0, sp
    mv   a1, s2
    call mc_sha512_final

    lw   s2, 224(sp)
    lw   s1, 228(sp)
    lw   s0, 232(sp)
    lw   ra, 236(sp)
    addi sp, sp, 240
    ret
    .size mc_sha512, .-mc_sha512
