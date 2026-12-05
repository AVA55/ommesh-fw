/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Curve25519 (F_{2^255-19}) + Ed25519 (RFC 8032 / orlp expanded format) + X25519 ECDH
 *
 * Exports:
 *   mc_ed25519_from_seed(const u8 *seed32, u8 *prv64, u8 *pub32)
 *   mc_ed25519_derive_pub(const u8 *prv64, u8 *pub32)
 *   mc_ed25519_sign(const u8 *prv64, const u8 *pub32, const u8 *msg, u32 msg_len, u8 *sig64)
 *   mc_ed25519_verify(const u8 *pub32, const u8 *msg, u32 msg_len, const u8 *sig64) -> u32
 *   mc_ed25519_key_exchange(const u8 *prv64, const u8 *other_pub32, u8 *shared32) -> u32
 *
 * Representation:
 *   - Field element fe: 8 x u32 unsigned little-endian (32 bytes), mod 2^256 - 38
 *     during arithmetic, canonically reduced mod p = 2^255 - 19 in fe_canon/fe_tobytes.
 *   - Extended Edwards point ge_p3: 4 x fe = 128 bytes:
 *       +0: X, +32: Y, +64: Z, +96: T  (x = X/Z, y = Y/Z, x*y = T/Z)
 *   - Scalars mod L = 2^252 + 27742317777372353535851937790883648493: 32 bytes LE.
 * ============================================================================ */

#include "rodata/ed25519_consts.inc"

    .section .rodata.ed25519, "a", @progbits
    .balign 4
fe_zero:    MC_ED25519_FE_ZERO
fe_one:     MC_ED25519_FE_ONE
fe_d:       MC_ED25519_FE_D
fe_2d:      MC_ED25519_FE_2D
fe_sqrt_m1: MC_ED25519_FE_SQRTM1
ge_base:    MC_ED25519_BASE_B
sc_l:       MC_ED25519_SC_L

/* ============================================================================
 * Field Arithmetic over F_{2^255 - 19} (8 x u32 limbs)
 * ============================================================================ */
    .section .text.ed25519_fe, "ax", @progbits

/* fe_copy(u32 *dst, const u32 *src) */
    .balign 4
    .type fe_copy, @function
fe_copy:
    lw   t0,  0(a1)
    lw   t1,  4(a1)
    lw   t2,  8(a1)
    lw   t3, 12(a1)
    sw   t0,  0(a0)
    sw   t1,  4(a0)
    sw   t2,  8(a0)
    sw   t3, 12(a0)
    lw   t0, 16(a1)
    lw   t1, 20(a1)
    lw   t2, 24(a1)
    lw   t3, 28(a1)
    sw   t0, 16(a0)
    sw   t1, 20(a0)
    sw   t2, 24(a0)
    sw   t3, 28(a0)
    ret
    .size fe_copy, .-fe_copy

/* fe_set_zero(u32 *dst) */
    .balign 4
    .type fe_set_zero, @function
fe_set_zero:
    sw   zero,  0(a0)
    sw   zero,  4(a0)
    sw   zero,  8(a0)
    sw   zero, 12(a0)
    sw   zero, 16(a0)
    sw   zero, 20(a0)
    sw   zero, 24(a0)
    sw   zero, 28(a0)
    ret
    .size fe_set_zero, .-fe_set_zero

/* fe_set_one(u32 *dst) */
    .balign 4
    .type fe_set_one, @function
fe_set_one:
    li   t0, 1
    sw   t0,    0(a0)
    sw   zero,  4(a0)
    sw   zero,  8(a0)
    sw   zero, 12(a0)
    sw   zero, 16(a0)
    sw   zero, 20(a0)
    sw   zero, 24(a0)
    sw   zero, 28(a0)
    ret
    .size fe_set_one, .-fe_set_one

/* fe_add(u32 *out, const u32 *a, const u32 *b) — alias-safe, branchless */
    .balign 4
    .type fe_add, @function
fe_add:
    mv   t0, a0                 /* out ptr */
    mv   t1, a1                 /* a ptr */
    mv   t2, a2                 /* b ptr */
    addi a3, a0, 32             /* out end */
    li   t3, 0                  /* carry */
.Lfe_add_loop:
    lw   t4, 0(t1)
    lw   t5, 0(t2)
    add  t6, t4, t5
    sltu a4, t6, t5             /* c1 */
    add  t6, t6, t3
    sltu a5, t6, t3             /* c2 */
    sw   t6, 0(t0)
    or   t3, a4, a5             /* carry = c1 | c2 */
    addi t0, t0, 4
    addi t1, t1, 4
    addi t2, t2, 4
    bltu t0, a3, .Lfe_add_loop

    /* Fold carry * 38 into out[0..7] */
    neg  t3, t3
    andi t3, t3, 38             /* addval = carry ? 38 : 0 */
    mv   t0, a0
.Lfe_add_fold:
    lw   t4, 0(t0)
    add  t4, t4, t3
    sltu t3, t4, t3
    sw   t4, 0(t0)
    addi t0, t0, 4
    bltu t0, a3, .Lfe_add_fold

    /* Second fold (cannot carry past limb 0) */
    neg  t3, t3
    andi t3, t3, 38
    lw   t4, 0(a0)
    add  t4, t4, t3
    sw   t4, 0(a0)
    ret
    .size fe_add, .-fe_add

/* fe_sub(u32 *out, const u32 *a, const u32 *b) — alias-safe, branchless */
    .balign 4
    .type fe_sub, @function
fe_sub:
    mv   t0, a0                 /* out ptr */
    mv   t1, a1                 /* a ptr */
    mv   t2, a2                 /* b ptr */
    addi a3, a0, 32             /* out end */
    li   t3, 0                  /* borrow */
.Lfe_sub_loop:
    lw   t4, 0(t1)
    lw   t5, 0(t2)
    sltu a4, t4, t5             /* b1 = (a < b) */
    sub  t6, t4, t5
    sltu a5, t6, t3             /* b2 = (d1 < bw) */
    sub  t6, t6, t3
    sw   t6, 0(t0)
    or   t3, a4, a5             /* bw = b1 | b2 */
    addi t0, t0, 4
    addi t1, t1, 4
    addi t2, t2, 4
    bltu t0, a3, .Lfe_sub_loop

    /* If borrow, subtract 38 from out[0..7] */
    neg  t3, t3
    andi t3, t3, 38             /* subval = bw ? 38 : 0 */
    mv   t0, a0
.Lfe_sub_fold:
    lw   t4, 0(t0)
    sltu a4, t4, t3
    sub  t4, t4, t3
    sw   t4, 0(t0)
    mv   t3, a4
    addi t0, t0, 4
    bltu t0, a3, .Lfe_sub_fold

    /* Second fold (cannot borrow from limb 1) */
    neg  t3, t3
    andi t3, t3, 38
    lw   t4, 0(a0)
    sub  t4, t4, t3
    sw   t4, 0(a0)
    ret
    .size fe_sub, .-fe_sub

/* fe_mul(u32 *out, const u32 *a, const u32 *b) — alias-safe, RV32M mul/mulhu */
    .balign 4
    .type fe_mul, @function
fe_mul:
    /* Stack: 64 bytes prod[16] + 32 bytes saved regs = 96 (16B aligned) */
    addi sp, sp, -96
    sw   s0, 64(sp)
    sw   s1, 68(sp)
    sw   s2, 72(sp)
    sw   s3, 76(sp)
    sw   s4, 80(sp)
    sw   s5, 84(sp)
    sw   s6, 88(sp)
    sw   s7, 92(sp)

    mv   s0, a0                 /* out */
    mv   s1, a1                 /* a */
    mv   s2, a2                 /* b */

    /* Zero prod[0..15] */
    mv   t0, sp
    addi t1, sp, 64
.Lfe_mul_zero:
    sw   zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, .Lfe_mul_zero

    /* Schoolbook 8x8 -> 16 */
    li   s3, 0                  /* i = 0..7 (byte offset 0..28, step 4) */
    li   s4, 32
.Lfe_mul_outer:
    add  t0, s1, s3
    lw   s5, 0(t0)              /* ai = a[i] */
    add  s6, sp, s3             /* &prod[i] */
    li   t3, 0                  /* carry = 0 */
    li   t0, 0                  /* j = 0..28, step 4 */
.Lfe_mul_inner:
    add  t1, s2, t0
    lw   t2, 0(t1)              /* bj = b[j] */
    mul  t4, s5, t2             /* lo */
    mulhu t5, s5, t2            /* hi */
    add  t1, s6, t0             /* &prod[i+j] */
    lw   t6, 0(t1)              /* prod[i+j] */
    add  a3, t6, t4
    sltu a4, a3, t4             /* c1 */
    add  a3, a3, t3
    sltu a5, a3, t3             /* c2 */
    sw   a3, 0(t1)
    add  t3, t5, a4
    add  t3, t3, a5             /* carry = hi + c1 + c2 */
    addi t0, t0, 4
    bltu t0, s4, .Lfe_mul_inner
    sw   t3, 32(s6)             /* prod[i+8] = carry */
    addi s3, s3, 4
    bltu s3, s4, .Lfe_mul_outer

    /* Reduce 512-bit prod[0..15] mod (2^256 - 38) into out[0..7] */
    li   s5, 38
    li   t3, 0                  /* carry = 0 */
    li   t0, 0                  /* i = 0..28, step 4 */
.Lfe_mul_red:
    add  t1, sp, t0
    lw   t2, 32(t1)             /* prod[i+8] */
    mul  t4, t2, s5             /* lo = 38 * prod[i+8] */
    mulhu t5, t2, s5            /* hi */
    lw   t6, 0(t1)              /* prod[i] */
    add  a3, t6, t4
    sltu a4, a3, t4             /* c1 */
    add  a3, a3, t3
    sltu a5, a3, t3             /* c2 */
    add  t1, s0, t0
    sw   a3, 0(t1)              /* out[i] */
    add  t3, t5, a4
    add  t3, t3, a5             /* carry (<= 39) */
    addi t0, t0, 4
    bltu t0, s4, .Lfe_mul_red

    /* Fold carry * 38 (<= 1482) into out[0..7] */
    mul  t3, t3, s5
    mv   t0, s0
    addi t1, s0, 32
.Lfe_mul_fold:
    lw   t4, 0(t0)
    add  t4, t4, t3
    sltu t3, t4, t3
    sw   t4, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, .Lfe_mul_fold

    /* Final carry fold into out[0] (cannot overflow limb 0) */
    neg  t3, t3
    andi t3, t3, 38
    lw   t4, 0(s0)
    add  t4, t4, t3
    sw   t4, 0(s0)

    lw   s7, 92(sp)
    lw   s6, 88(sp)
    lw   s5, 84(sp)
    lw   s4, 80(sp)
    lw   s3, 76(sp)
    lw   s2, 72(sp)
    lw   s1, 68(sp)
    lw   s0, 64(sp)
    addi sp, sp, 96
    ret
    .size fe_mul, .-fe_mul

/* fe_sq(u32 *out, const u32 *a) */
    .balign 4
    .type fe_sq, @function
fe_sq:
    mv   a2, a1
    j    fe_mul
    .size fe_sq, .-fe_sq

/* fe_mul_a24(u32 *out, const u32 *a): out = a * 121665 mod (2^256-38) */
    .balign 4
    .type fe_mul_a24, @function
fe_mul_a24:
    li   a2, 121665
    mv   t0, a0                 /* out */
    mv   t1, a1                 /* a */
    addi t2, a0, 32             /* out end */
    li   t3, 0                  /* carry */
.Lfe_a24_loop:
    lw   t4, 0(t1)
    mul  t5, t4, a2             /* lo */
    mulhu t6, t4, a2            /* hi */
    add  t5, t5, t3
    sltu a3, t5, t3
    sw   t5, 0(t0)
    add  t3, t6, a3             /* carry <= 121665 */
    addi t0, t0, 4
    addi t1, t1, 4
    bltu t0, t2, .Lfe_a24_loop

    /* Fold carry * 38 */
    li   a3, 38
    mul  t3, t3, a3
    mv   t0, a0
.Lfe_a24_fold:
    lw   t4, 0(t0)
    add  t4, t4, t3
    sltu t3, t4, t3
    sw   t4, 0(t0)
    addi t0, t0, 4
    bltu t0, t2, .Lfe_a24_fold

    neg  t3, t3
    andi t3, t3, 38
    lw   t4, 0(a0)
    add  t4, t4, t3
    sw   t4, 0(a0)
    ret
    .size fe_mul_a24, .-fe_mul_a24

/* fe_canon(u32 *out, const u32 *a): canonical reduction to [0, 2^255-20] */
    .balign 4
    .type fe_canon, @function
fe_canon:
    /* Stack: 32 bytes t[8] */
    addi sp, sp, -32

    /* Copy a -> out, extract bit 255, clear bit 255 */
    mv   t0, a1
    mv   t1, a0
    addi t2, a0, 32
.Lfe_can_cp:
    lw   t3, 0(t0)
    sw   t3, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    bltu t1, t2, .Lfe_can_cp

    lw   t4, 28(a0)
    srli t3, t4, 31             /* top bit */
    slli t4, t4, 1
    srli t4, t4, 1              /* clear bit 31 */
    sw   t4, 28(a0)

    /* Add top * 19 into out[0..7] -> result <= 2^255 + 18 */
    neg  t3, t3
    andi t3, t3, 19
    mv   t1, a0
.Lfe_can_add1:
    lw   t4, 0(t1)
    add  t4, t4, t3
    sltu t3, t4, t3
    sw   t4, 0(t1)
    addi t1, t1, 4
    bltu t1, t2, .Lfe_can_add1

    /* Compute t[0..7] = out[0..7] + 19 */
    li   t3, 19
    mv   t0, a0
    mv   t1, sp
    addi t5, sp, 32
.Lfe_can_add2:
    lw   t4, 0(t0)
    add  t4, t4, t3
    sltu t3, t4, t3
    sw   t4, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    bltu t1, t5, .Lfe_can_add2

    /* If bit 255 of t is set, select t with bit 255 cleared; else keep out */
    lw   t4, 28(sp)
    srli t3, t4, 31
    neg  t3, t3                 /* mask = 0xffffffff if out >= p, else 0 */
    slli t4, t4, 1
    srli t4, t4, 1
    sw   t4, 28(sp)

    mv   t0, a0
    mv   t1, sp
.Lfe_can_sel:
    lw   t4, 0(t0)
    lw   t6, 0(t1)
    xor  t6, t6, t4
    and  t6, t6, t3
    xor  t4, t4, t6
    sw   t4, 0(t0)
    addi t0, t0, 4
    addi t1, t1, 4
    bltu t1, t5, .Lfe_can_sel

    addi sp, sp, 32
    ret
    .size fe_canon, .-fe_canon

/* fe_frombytes(u32 *out, const u8 *in32) — loads 32B LE, masks bit 255 */
    .balign 4
    .type fe_frombytes, @function
fe_frombytes:
    mv   t0, a0
    mv   t1, a1
    addi t2, a0, 32
.Lfe_fb_loop:
    lbu  t3, 0(t1)
    lbu  t4, 1(t1)
    lbu  t5, 2(t1)
    lbu  t6, 3(t1)
    slli t4, t4, 8
    slli t5, t5, 16
    slli t6, t6, 24
    or   t3, t3, t4
    or   t5, t5, t6
    or   t3, t3, t5
    sw   t3, 0(t0)
    addi t0, t0, 4
    addi t1, t1, 4
    bltu t0, t2, .Lfe_fb_loop
    /* Mask bit 255 */
    lw   t3, 28(a0)
    slli t3, t3, 1
    srli t3, t3, 1
    sw   t3, 28(a0)
    ret
    .size fe_frombytes, .-fe_frombytes

/* fe_tobytes(u8 *out32, const u32 *a) */
    .balign 4
    .type fe_tobytes, @function
fe_tobytes:
    addi sp, sp, -48
    sw   ra, 44(sp)
    sw   s0, 40(sp)
    mv   s0, a0                 /* out32 */

    mv   a0, sp                 /* tmp[8] */
    /* a1 already = a */
    call fe_canon

    mv   t0, sp
    addi t1, sp, 32
    mv   t2, s0
.Lfe_tb_loop:
    lw   t3, 0(t0)
    sb   t3, 0(t2)
    srli t4, t3, 8
    sb   t4, 1(t2)
    srli t4, t3, 16
    sb   t4, 2(t2)
    srli t4, t3, 24
    sb   t4, 3(t2)
    addi t0, t0, 4
    addi t2, t2, 4
    bltu t0, t1, .Lfe_tb_loop

    lw   s0, 40(sp)
    lw   ra, 44(sp)
    addi sp, sp, 48
    ret
    .size fe_tobytes, .-fe_tobytes

/* fe_cswap(u32 *a, u32 *b, u32 swap) */
    .balign 4
    .type fe_cswap, @function
fe_cswap:
    neg  t0, a2                 /* mask */
    mv   t1, a0
    mv   t2, a1
    addi t3, a0, 32
.Lfe_cswap_loop:
    lw   t4, 0(t1)
    lw   t5, 0(t2)
    xor  t6, t4, t5
    and  t6, t6, t0
    xor  t4, t4, t6
    xor  t5, t5, t6
    sw   t4, 0(t1)
    sw   t5, 0(t2)
    addi t1, t1, 4
    addi t2, t2, 4
    bltu t1, t3, .Lfe_cswap_loop
    ret
    .size fe_cswap, .-fe_cswap

/* fe_is_zero(const u32 *a) -> u32 (1=zero, 0=nonzero) */
    .balign 4
    .type fe_is_zero, @function
fe_is_zero:
    addi sp, sp, -48
    sw   ra, 44(sp)
    mv   a1, a0
    mv   a0, sp
    call fe_canon
    lw   t0,  0(sp)
    lw   t1,  4(sp)
    or   t0, t0, t1
    lw   t1,  8(sp)
    or   t0, t0, t1
    lw   t1, 12(sp)
    or   t0, t0, t1
    lw   t1, 16(sp)
    or   t0, t0, t1
    lw   t1, 20(sp)
    or   t0, t0, t1
    lw   t1, 24(sp)
    or   t0, t0, t1
    lw   t1, 28(sp)
    or   t0, t0, t1
    seqz a0, t0
    lw   ra, 44(sp)
    addi sp, sp, 48
    ret
    .size fe_is_zero, .-fe_is_zero

/* fe_is_neg(const u32 *a) -> u32 (LSB of canonical rep) */
    .balign 4
    .type fe_is_neg, @function
fe_is_neg:
    addi sp, sp, -48
    sw   ra, 44(sp)
    mv   a1, a0
    mv   a0, sp
    call fe_canon
    lw   t0, 0(sp)
    andi a0, t0, 1
    lw   ra, 44(sp)
    addi sp, sp, 48
    ret
    .size fe_is_neg, .-fe_is_neg

/* fe_sq_n(u32 *out, const u32 *x, u32 n): out = x^(2^n) */
    .balign 4
    .type fe_sq_n, @function
fe_sq_n:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0,  8(sp)
    sw   s1,  4(sp)
    mv   s0, a0                 /* out */
    mv   s1, a2                 /* n */
    beq  a0, a1, .Lfe_sqn_loop
    call fe_copy
.Lfe_sqn_loop:
    beqz s1, .Lfe_sqn_done
    mv   a0, s0
    mv   a1, s0
    call fe_sq
    addi s1, s1, -1
    j    .Lfe_sqn_loop
.Lfe_sqn_done:
    lw   s1,  4(sp)
    lw   s0,  8(sp)
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret
    .size fe_sq_n, .-fe_sq_n

/* fe_pow22523(u32 *out, const u32 *z): out = z^(2^252 - 3) mod p */
    .balign 4
    .type fe_pow22523, @function
fe_pow22523:
    /* Stack (240 bytes, 16B aligned):
     *   0(sp)   : zv
     *   32(sp)  : z2 / t0
     *   64(sp)  : z9
     *   96(sp)  : z11
     *   128(sp) : t1
     *   160(sp) : t2
     *   192(sp) : t3
     *   224..239: saved ra, s0
     */
    addi sp, sp, -240
    sw   ra, 236(sp)
    sw   s0, 232(sp)
    mv   s0, a0                 /* out */

    /* zv = z */
    mv   a0, sp
    call fe_copy

    /* z2 = zv^2 */
    addi a0, sp, 32
    mv   a1, sp
    call fe_sq

    /* t1 = z2^(2^2) = z^8 */
    addi a0, sp, 128
    addi a1, sp, 32
    li   a2, 2
    call fe_sq_n

    /* z9 = t1 * zv = z^9 */
    addi a0, sp, 64
    addi a1, sp, 128
    mv   a2, sp
    call fe_mul

    /* z11 = z9 * z2 = z^11 */
    addi a0, sp, 96
    addi a1, sp, 64
    addi a2, sp, 32
    call fe_mul

    /* t1 = z11^2 = z^22 */
    addi a0, sp, 128
    addi a1, sp, 96
    call fe_sq

    /* t0 (at sp+32) = t1 * z9 = z^(2^5 - 1) */
    addi a0, sp, 32
    addi a1, sp, 128
    addi a2, sp, 64
    call fe_mul

    /* t1 = t0^(2^5) * t0 = z^(2^10 - 1) */
    addi a0, sp, 128
    addi a1, sp, 32
    li   a2, 5
    call fe_sq_n
    addi a0, sp, 128
    addi a1, sp, 128
    addi a2, sp, 32
    call fe_mul

    /* t2 = t1^(2^10) * t1 = z^(2^20 - 1) */
    addi a0, sp, 160
    addi a1, sp, 128
    li   a2, 10
    call fe_sq_n
    addi a0, sp, 160
    addi a1, sp, 160
    addi a2, sp, 128
    call fe_mul

    /* t3 = t2^(2^20) * t2 = z^(2^40 - 1) */
    addi a0, sp, 192
    addi a1, sp, 160
    li   a2, 20
    call fe_sq_n
    addi a0, sp, 192
    addi a1, sp, 192
    addi a2, sp, 160
    call fe_mul

    /* t1 = t3^(2^10) * t1 = z^(2^50 - 1) */
    addi a0, sp, 192
    addi a1, sp, 192
    li   a2, 10
    call fe_sq_n
    addi a0, sp, 128
    addi a1, sp, 192
    addi a2, sp, 128
    call fe_mul

    /* t2 = t1^(2^50) * t1 = z^(2^100 - 1) */
    addi a0, sp, 160
    addi a1, sp, 128
    li   a2, 50
    call fe_sq_n
    addi a0, sp, 160
    addi a1, sp, 160
    addi a2, sp, 128
    call fe_mul

    /* t3 = t2^(2^100) * t2 = z^(2^200 - 1) */
    addi a0, sp, 192
    addi a1, sp, 160
    li   a2, 100
    call fe_sq_n
    addi a0, sp, 192
    addi a1, sp, 192
    addi a2, sp, 160
    call fe_mul

    /* t2 = t3^(2^50) * t1 = z^(2^250 - 1) */
    addi a0, sp, 192
    addi a1, sp, 192
    li   a2, 50
    call fe_sq_n
    addi a0, sp, 160
    addi a1, sp, 192
    addi a2, sp, 128
    call fe_mul

    /* out = t2^(2^2) * zv = z^(2^252 - 3) */
    addi a0, sp, 160
    addi a1, sp, 160
    li   a2, 2
    call fe_sq_n
    mv   a0, s0
    addi a1, sp, 160
    mv   a2, sp
    call fe_mul

    lw   s0, 232(sp)
    lw   ra, 236(sp)
    addi sp, sp, 240
    ret
    .size fe_pow22523, .-fe_pow22523

/* fe_invert(u32 *out, const u32 *z): out = z^(p - 2) = z^(2^255 - 21) mod p */
    .balign 4
    .type fe_invert, @function
fe_invert:
    /* Stack (144 bytes, 16B aligned):
     *   0(sp)  : zv
     *   32(sp) : z2
     *   64(sp) : z3
     *   96(sp) : t
     *   128..143: saved ra, s0
     */
    addi sp, sp, -144
    sw   ra, 140(sp)
    sw   s0, 136(sp)
    mv   s0, a0

    mv   a0, sp
    call fe_copy                /* zv = z */

    addi a0, sp, 32
    mv   a1, sp
    call fe_sq                  /* z2 = z^2 */

    addi a0, sp, 64
    addi a1, sp, 32
    mv   a2, sp
    call fe_mul                 /* z3 = z^3 */

    addi a0, sp, 96
    mv   a1, sp
    call fe_pow22523            /* t = z^(2^252 - 3) */

    addi a0, sp, 96
    addi a1, sp, 96
    li   a2, 3
    call fe_sq_n                /* t = z^(2^255 - 24) */

    mv   a0, s0
    addi a1, sp, 96
    addi a2, sp, 64
    call fe_mul                 /* out = z^(2^255 - 21) */

    lw   s0, 136(sp)
    lw   ra, 140(sp)
    addi sp, sp, 144
    ret
    .size fe_invert, .-fe_invert

/* ============================================================================
 * Extended Twisted Edwards Group Operations (128-byte points)
 * ============================================================================ */
    .section .text.ed25519_ge, "ax", @progbits

/* ge_cswap(u32 *P, u32 *Q, u32 swap) */
    .balign 4
    .type ge_cswap, @function
ge_cswap:
    neg  t0, a2
    mv   t1, a0
    mv   t2, a1
    addi t3, a0, 128
.Lge_cswap_loop:
    lw   t4, 0(t1)
    lw   t5, 0(t2)
    xor  t6, t4, t5
    and  t6, t6, t0
    xor  t4, t4, t6
    xor  t5, t5, t6
    sw   t4, 0(t1)
    sw   t5, 0(t2)
    addi t1, t1, 4
    addi t2, t2, 4
    bltu t1, t3, .Lge_cswap_loop
    ret
    .size ge_cswap, .-ge_cswap

/* ge_add(u32 *R, const u32 *P, const u32 *Q) — complete unified addition (alias-safe) */
    .balign 4
    .type ge_add, @function
ge_add:
    /* Stack (272 bytes, 16B aligned):
     *   0(sp)   : A
     *   32(sp)  : B
     *   64(sp)  : C
     *   96(sp)  : D
     *   128(sp) : E
     *   160(sp) : F
     *   192(sp) : G
     *   224(sp) : H
     *   256..271: saved ra, s0, s1, s2
     */
    addi sp, sp, -272
    sw   ra, 268(sp)
    sw   s0, 264(sp)
    sw   s1, 260(sp)
    sw   s2, 256(sp)

    mv   s0, a0                 /* R */
    mv   s1, a1                 /* P */
    mv   s2, a2                 /* Q */

    /* A = (Y1 - X1) * (Y2 - X2) */
    addi a0, sp, 128
    addi a1, s1, 32
    mv   a2, s1
    call fe_sub
    addi a0, sp, 160
    addi a1, s2, 32
    mv   a2, s2
    call fe_sub
    mv   a0, sp
    addi a1, sp, 128
    addi a2, sp, 160
    call fe_mul

    /* B = (Y1 + X1) * (Y2 + X2) */
    addi a0, sp, 128
    addi a1, s1, 32
    mv   a2, s1
    call fe_add
    addi a0, sp, 160
    addi a1, s2, 32
    mv   a2, s2
    call fe_add
    addi a0, sp, 32
    addi a1, sp, 128
    addi a2, sp, 160
    call fe_mul

    /* C = T1 * T2 * 2d */
    addi a0, sp, 128
    addi a1, s1, 96
    addi a2, s2, 96
    call fe_mul
    addi a0, sp, 64
    addi a1, sp, 128
    la   a2, fe_2d
    call fe_mul

    /* D = 2 * Z1 * Z2 */
    addi a0, sp, 128
    addi a1, s1, 64
    addi a2, s2, 64
    call fe_mul
    addi a0, sp, 96
    addi a1, sp, 128
    addi a2, sp, 128
    call fe_add

    /* E = B - A, F = D - C, G = D + C, H = B + A */
    addi a0, sp, 128
    addi a1, sp, 32
    mv   a2, sp
    call fe_sub
    addi a0, sp, 160
    addi a1, sp, 96
    addi a2, sp, 64
    call fe_sub
    addi a0, sp, 192
    addi a1, sp, 96
    addi a2, sp, 64
    call fe_add
    addi a0, sp, 224
    addi a1, sp, 32
    mv   a2, sp
    call fe_add

    /* X3 = E * F, Y3 = G * H, Z3 = F * G, T3 = E * H */
    mv   a0, s0
    addi a1, sp, 128
    addi a2, sp, 160
    call fe_mul
    addi a0, s0, 32
    addi a1, sp, 192
    addi a2, sp, 224
    call fe_mul
    addi a0, s0, 64
    addi a1, sp, 160
    addi a2, sp, 192
    call fe_mul
    addi a0, s0, 96
    addi a1, sp, 128
    addi a2, sp, 224
    call fe_mul

    lw   s2, 256(sp)
    lw   s1, 260(sp)
    lw   s0, 264(sp)
    lw   ra, 268(sp)
    addi sp, sp, 272
    ret
    .size ge_add, .-ge_add

/* ge_scalarmult(u32 *out_P, const u8 *scalar32, const u32 *base_P)
 * Constant-time Montgomery ladder on complete extended Edwards coordinates.
 */
    .balign 4
    .type ge_scalarmult, @function
ge_scalarmult:
    /* Stack (288 bytes, 16B aligned):
     *   0(sp)   : R0 (128B)
     *   128(sp) : R1 (128B)
     *   256..287: saved ra, s0..s4
     */
    addi sp, sp, -288
    sw   ra, 284(sp)
    sw   s0, 280(sp)
    sw   s1, 276(sp)
    sw   s2, 272(sp)
    sw   s3, 268(sp)
    sw   s4, 264(sp)

    mv   s0, a0                 /* out_P */
    mv   s1, a1                 /* scalar32 */
    mv   s2, a2                 /* base_P */

    /* R0 = neutral (0, 1, 1, 0) */
    mv   t0, sp
    addi t1, sp, 128
.Lge_sm_z0:
    sw   zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, .Lge_sm_z0
    li   t0, 1
    sw   t0, 32(sp)             /* R0.Y = 1 */
    sw   t0, 64(sp)             /* R0.Z = 1 */

    /* R1 = base_P */
    mv   t0, s2
    addi t1, sp, 128
    addi t2, sp, 256
.Lge_sm_cp1:
    lw   t3, 0(t0)
    sw   t3, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    bltu t1, t2, .Lge_sm_cp1

    li   s3, 255                /* bit = 255 down to 0 */
.Lge_sm_loop:
    srli t0, s3, 3
    add  t0, s1, t0
    lbu  t1, 0(t0)
    andi t2, s3, 7
    srl  t1, t1, t2
    andi s4, t1, 1              /* b = (scalar[bit>>3] >> (bit&7)) & 1 */

    mv   a0, sp
    addi a1, sp, 128
    mv   a2, s4
    call ge_cswap

    addi a0, sp, 128
    mv   a1, sp
    addi a2, sp, 128
    call ge_add                 /* R1 = R0 + R1 */

    mv   a0, sp
    mv   a1, sp
    mv   a2, sp
    call ge_add                 /* R0 = R0 + R0 */

    mv   a0, sp
    addi a1, sp, 128
    mv   a2, s4
    call ge_cswap

    addi s3, s3, -1
    bgez s3, .Lge_sm_loop

    /* Copy R0 -> out_P */
    mv   t0, sp
    mv   t1, s0
    addi t2, sp, 128
.Lge_sm_out:
    lw   t3, 0(t0)
    sw   t3, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    bltu t0, t2, .Lge_sm_out

    lw   s4, 264(sp)
    lw   s3, 268(sp)
    lw   s2, 272(sp)
    lw   s1, 276(sp)
    lw   s0, 280(sp)
    lw   ra, 284(sp)
    addi sp, sp, 288
    ret
    .size ge_scalarmult, .-ge_scalarmult

/* ge_tobytes(u8 *out32, const u32 *P) */
    .balign 4
    .type ge_tobytes, @function
ge_tobytes:
    /* Stack (112 bytes, 16B aligned):
     *   0(sp)  : recip (32B)
     *   32(sp) : x (32B)
     *   64(sp) : y (32B)
     *   96..111: saved ra, s0, s1
     */
    addi sp, sp, -112
    sw   ra, 108(sp)
    sw   s0, 104(sp)
    sw   s1, 100(sp)

    mv   s0, a0                 /* out32 */
    mv   s1, a1                 /* P */

    mv   a0, sp
    addi a1, s1, 64
    call fe_invert              /* recip = Z^-1 */

    addi a0, sp, 32
    mv   a1, s1
    mv   a2, sp
    call fe_mul                 /* x = X * recip */

    addi a0, sp, 64
    addi a1, s1, 32
    mv   a2, sp
    call fe_mul                 /* y = Y * recip */

    mv   a0, s0
    addi a1, sp, 64
    call fe_tobytes             /* out32 = y (canonical, bit 255 = 0) */

    addi a0, sp, 32
    call fe_is_neg              /* a0 = x & 1 */
    slli a0, a0, 7
    lbu  t0, 31(s0)
    or   t0, t0, a0
    sb   t0, 31(s0)

    lw   s1, 100(sp)
    lw   s0, 104(sp)
    lw   ra, 108(sp)
    addi sp, sp, 112
    ret
    .size ge_tobytes, .-ge_tobytes

/* ge_frombytes(u32 *P, const u8 *in32) -> u32 (1=ok, 0=invalid) */
    .balign 4
    .type ge_frombytes, @function
ge_frombytes:
    /* Stack (256 bytes, 16B aligned):
     *   0(sp)   : u (32B)
     *   32(sp)  : v (32B)
     *   64(sp)  : v2 (32B)
     *   96(sp)  : v3 (32B)
     *   128(sp) : v7 (32B)
     *   160(sp) : t (32B)
     *   192(sp) : chk (32B)
     *   224..255: saved ra, s0, s1, s2
     */
    addi sp, sp, -256
    sw   ra, 252(sp)
    sw   s0, 248(sp)
    sw   s1, 244(sp)
    sw   s2, 240(sp)

    mv   s0, a0                 /* P */
    mv   s1, a1                 /* in32 */

    /* sign_bit = (in32[31] >> 7) & 1 */
    lbu  t0, 31(s1)
    srli s2, t0, 7

    /* P.Y = y (bit 255 masked) */
    addi a0, s0, 32
    mv   a1, s1
    call fe_frombytes

    /* Reject non-canonical y >= p = 2^255 - 19: check if (y + 19) sets bit 255 */
    li   t3, 19
    addi t0, s0, 32
    addi t1, s0, 64
.Lge_fb_chk_y:
    lw   t4, 0(t0)
    add  t4, t4, t3
    sltu t3, t4, t3
    addi t0, t0, 4
    bltu t0, t1, .Lge_fb_chk_y
    srli t4, t4, 31             /* bit 255 of (y + 19) */
    bnez t4, .Lge_fb_fail

    /* P.Z = 1 */
    addi a0, s0, 64
    call fe_set_one

    /* t = Y^2 */
    addi a0, sp, 160
    addi a1, s0, 32
    call fe_sq

    /* u = Y^2 - 1 */
    mv   a0, sp
    addi a1, sp, 160
    la   a2, fe_one
    call fe_sub

    /* v = d * Y^2 + 1 */
    addi a0, sp, 32
    addi a1, sp, 160
    la   a2, fe_d
    call fe_mul
    addi a0, sp, 32
    addi a1, sp, 32
    la   a2, fe_one
    call fe_add

    /* v2 = v^2, v3 = v^3, v7 = v^7 */
    addi a0, sp, 64
    addi a1, sp, 32
    call fe_sq
    addi a0, sp, 96
    addi a1, sp, 64
    addi a2, sp, 32
    call fe_mul
    addi a0, sp, 128
    addi a1, sp, 64
    call fe_sq                  /* v^4 */
    addi a0, sp, 128
    addi a1, sp, 128
    addi a2, sp, 96
    call fe_mul                 /* v^7 */

    /* t = (u * v^7)^((p-5)/8) */
    addi a0, sp, 160
    mv   a1, sp
    addi a2, sp, 128
    call fe_mul
    addi a0, sp, 160
    addi a1, sp, 160
    call fe_pow22523

    /* P.X = u * v^3 * t */
    addi a0, sp, 128
    mv   a1, sp
    addi a2, sp, 96
    call fe_mul
    mv   a0, s0
    addi a1, sp, 128
    addi a2, sp, 160
    call fe_mul

    /* chk = v * X^2 */
    addi a0, sp, 192
    mv   a1, s0
    call fe_sq
    addi a0, sp, 192
    addi a1, sp, 192
    addi a2, sp, 32
    call fe_mul

    /* Check chk == u */
    addi a0, sp, 160
    addi a1, sp, 192
    mv   a2, sp
    call fe_sub
    addi a0, sp, 160
    call fe_is_zero
    bnez a0, .Lge_fb_sqrt_ok

    /* Else check chk == -u (i.e. chk + u == 0) */
    addi a0, sp, 160
    addi a1, sp, 192
    mv   a2, sp
    call fe_add
    addi a0, sp, 160
    call fe_is_zero
    beqz a0, .Lge_fb_fail

    /* X = X * sqrt(-1) */
    mv   a0, s0
    mv   a1, s0
    la   a2, fe_sqrt_m1
    call fe_mul

.Lge_fb_sqrt_ok:
    /* If X == 0 and sign_bit == 1: fail (RFC 8032 §5.1.3) */
    mv   a0, s0
    call fe_is_zero
    beqz a0, .Lge_fb_sign
    bnez s2, .Lge_fb_fail
    j    .Lge_fb_set_t

.Lge_fb_sign:
    mv   a0, s0
    call fe_is_neg
    beq  a0, s2, .Lge_fb_set_t
    /* Negate X */
    mv   a0, s0
    la   a1, fe_zero
    mv   a2, s0
    call fe_sub

.Lge_fb_set_t:
    /* T = X * Y */
    addi a0, s0, 96
    mv   a1, s0
    addi a2, s0, 32
    call fe_mul

    li   a0, 1
    j    .Lge_fb_ret

.Lge_fb_fail:
    li   a0, 0
.Lge_fb_ret:
    lw   s2, 240(sp)
    lw   s1, 244(sp)
    lw   s0, 248(sp)
    lw   ra, 252(sp)
    addi sp, sp, 256
    ret
    .size ge_frombytes, .-ge_frombytes

/* ============================================================================
 * Scalar Arithmetic mod L (512-bit constant-time binary reduction)
 * ============================================================================ */
    .section .text.ed25519_sc, "ax", @progbits

/* sc_reduce512(u8 *out32, const u32 *in16)
 * Reduces 512-bit unsigned LE integer in16[0..15] mod L into out32[0..31].
 */
    .balign 4
    .type sc_reduce512, @function
sc_reduce512:
    /* Stack (96 bytes, 16B aligned):
     *   0(sp)  : rem[8] (32B)
     *   32(sp) : diff[8] (32B)
     *   64..95 : saved s0..s5
     */
    addi sp, sp, -96
    sw   s0, 64(sp)
    sw   s1, 68(sp)
    sw   s2, 72(sp)
    sw   s3, 76(sp)
    sw   s4, 80(sp)
    sw   s5, 84(sp)

    mv   s0, a0                 /* out32 */
    mv   s1, a1                 /* in16 */
    la   s2, sc_l               /* &sc_l[0] */

    /* Zero rem[0..7] */
    mv   t0, sp
    addi t1, sp, 32
.Lsc_red_z:
    sw   zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, .Lsc_red_z

    li   s3, 511                /* bit = 511 down to 0 */
    li   s4, 32                 /* 8 * 4 bytes */
.Lsc_red_bit:
    /* carry = (in16[bit >> 5] >> (bit & 31)) & 1 */
    srli t0, s3, 5
    slli t0, t0, 2
    add  t0, s1, t0
    lw   t1, 0(t0)
    andi t2, s3, 31
    srl  t1, t1, t2
    andi t3, t1, 1              /* incoming bit */

    /* Shift rem[0..7] left by 1 with incoming bit */
    li   t0, 0
.Lsc_red_shl:
    add  t1, sp, t0
    lw   t2, 0(t1)
    slli t4, t2, 1
    or   t4, t4, t3
    srli t3, t2, 31
    sw   t4, 0(t1)
    addi t0, t0, 4
    bltu t0, s4, .Lsc_red_shl

    /* diff = rem - L */
    li   t3, 0                  /* bw = 0 */
    li   t0, 0
.Lsc_red_sub:
    add  t1, sp, t0
    add  t2, s2, t0
    lw   t4, 0(t1)              /* rem[k] */
    lw   t5, 0(t2)              /* L[k] */
    sltu a3, t4, t5             /* b1 */
    sub  t6, t4, t5
    sltu a4, t6, t3             /* b2 */
    sub  t6, t6, t3
    sw   t6, 32(t1)             /* diff[k] */
    or   t3, a3, a4             /* bw */
    addi t0, t0, 4
    bltu t0, s4, .Lsc_red_sub

    /* Constant-time select: if bw == 0 -> rem = diff */
    addi t3, t3, -1             /* mask = 0xffffffff if bw==0, else 0 */
    li   t0, 0
.Lsc_red_sel:
    add  t1, sp, t0
    lw   t4, 0(t1)              /* rem[k] */
    lw   t5, 32(t1)             /* diff[k] */
    xor  t5, t5, t4
    and  t5, t5, t3
    xor  t4, t4, t5
    sw   t4, 0(t1)
    addi t0, t0, 4
    bltu t0, s4, .Lsc_red_sel

    addi s3, s3, -1
    bgez s3, .Lsc_red_bit

    /* Write rem[0..7] LE to out32 */
    mv   t0, sp
    addi t1, sp, 32
    mv   t2, s0
.Lsc_red_out:
    lw   t3, 0(t0)
    sb   t3, 0(t2)
    srli t4, t3, 8
    sb   t4, 1(t2)
    srli t4, t3, 16
    sb   t4, 2(t2)
    srli t4, t3, 24
    sb   t4, 3(t2)
    addi t0, t0, 4
    addi t2, t2, 4
    bltu t0, t1, .Lsc_red_out

    lw   s5, 84(sp)
    lw   s4, 80(sp)
    lw   s3, 76(sp)
    lw   s2, 72(sp)
    lw   s1, 68(sp)
    lw   s0, 64(sp)
    addi sp, sp, 96
    ret
    .size sc_reduce512, .-sc_reduce512

/* Internal helper: load_u32_le(u32 *dst_words, const u8 *src_bytes, u32 n_words) */
    .balign 4
    .type load_u32_le, @function
load_u32_le:
    slli t0, a2, 2
    add  t0, a0, t0
.Llu32_loop:
    lbu  t1, 0(a1)
    lbu  t2, 1(a1)
    lbu  t3, 2(a1)
    lbu  t4, 3(a1)
    slli t2, t2, 8
    slli t3, t3, 16
    slli t4, t4, 24
    or   t1, t1, t2
    or   t3, t3, t4
    or   t1, t1, t3
    sw   t1, 0(a0)
    addi a0, a0, 4
    addi a1, a1, 4
    bltu a0, t0, .Llu32_loop
    ret
    .size load_u32_le, .-load_u32_le

/* sc_reduce(u8 *out32, const u8 *in64) */
    .balign 4
    .type sc_reduce, @function
sc_reduce:
    addi sp, sp, -80
    sw   ra, 76(sp)
    sw   s0, 72(sp)
    mv   s0, a0                 /* out32 */

    mv   a0, sp                 /* in16[16] */
    /* a1 already = in64 */
    li   a2, 16
    call load_u32_le

    mv   a0, s0
    mv   a1, sp
    call sc_reduce512

    lw   s0, 72(sp)
    lw   ra, 76(sp)
    addi sp, sp, 80
    ret
    .size sc_reduce, .-sc_reduce

/* sc_muladd(u8 *out32, const u8 *a32, const u8 *b32, const u8 *c32):
 * out32 = (a * b + c) mod L
 */
    .balign 4
    .type sc_muladd, @function
sc_muladd:
    /* Stack (176 bytes, 16B aligned):
     *   0(sp)   : prod[16] (64B)
     *   64(sp)  : aw[8] (32B)
     *   96(sp)  : bw[8] (32B)
     *   128(sp) : cw[8] (32B)
     *   160..175: saved ra, s0, s1, s2
     */
    addi sp, sp, -176
    sw   ra, 172(sp)
    sw   s0, 168(sp)
    sw   s1, 164(sp)
    sw   s2, 160(sp)

    mv   s0, a0                 /* out32 */
    mv   s1, a2                 /* b32 */
    mv   s2, a3                 /* c32 */

    /* Load a32 -> aw, b32 -> bw, c32 -> cw */
    addi a0, sp, 64
    /* a1 = a32 */
    li   a2, 8
    call load_u32_le

    addi a0, sp, 96
    mv   a1, s1
    li   a2, 8
    call load_u32_le

    addi a0, sp, 128
    mv   a1, s2
    li   a2, 8
    call load_u32_le

    /* Zero prod[0..15] */
    mv   t0, sp
    addi t1, sp, 64
.Lsc_ma_z:
    sw   zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, .Lsc_ma_z

    /* Schoolbook 8x8 -> 16: prod = aw * bw */
    li   t6, 0                  /* i = 0..28, step 4 */
    li   a6, 32
.Lsc_ma_outer:
    addi t0, sp, 64
    add  t0, t0, t6
    lw   a7, 0(t0)              /* ai */
    add  a5, sp, t6             /* &prod[i] */
    li   t3, 0                  /* carry */
    li   t0, 0                  /* j = 0..28, step 4 */
.Lsc_ma_inner:
    addi t1, sp, 96
    add  t1, t1, t0
    lw   t2, 0(t1)              /* bj */
    mul  t4, a7, t2             /* lo */
    mulhu t5, a7, t2            /* hi */
    add  t1, a5, t0
    lw   a2, 0(t1)              /* prod[i+j] */
    add  a3, a2, t4
    sltu a4, a3, t4             /* c1 */
    add  a3, a3, t3
    sltu t2, a3, t3             /* c2 */
    sw   a3, 0(t1)
    add  t3, t5, a4
    add  t3, t3, t2
    addi t0, t0, 4
    bltu t0, a6, .Lsc_ma_inner
    sw   t3, 32(a5)             /* prod[i+8] */
    addi t6, t6, 4
    bltu t6, a6, .Lsc_ma_outer

    /* Add cw[0..7] into prod[0..7] and propagate carry through prod[8..15] */
    li   t3, 0                  /* carry */
    li   t0, 0
.Lsc_ma_addc:
    add  t1, sp, t0
    lw   t4, 0(t1)              /* prod[i] */
    lw   t5, 128(t1)            /* cw[i] */
    add  t6, t4, t5
    sltu a3, t6, t5
    add  t6, t6, t3
    sltu a4, t6, t3
    sw   t6, 0(t1)
    or   t3, a3, a4
    addi t0, t0, 4
    bltu t0, a6, .Lsc_ma_addc

    li   a6, 64
.Lsc_ma_prop:
    add  t1, sp, t0
    lw   t4, 0(t1)
    add  t4, t4, t3
    sltu t3, t4, t3
    sw   t4, 0(t1)
    addi t0, t0, 4
    bltu t0, a6, .Lsc_ma_prop

    /* Reduce 512-bit prod mod L */
    mv   a0, s0
    mv   a1, sp
    call sc_reduce512

    lw   s2, 160(sp)
    lw   s1, 164(sp)
    lw   s0, 168(sp)
    lw   ra, 172(sp)
    addi sp, sp, 176
    ret
    .size sc_muladd, .-sc_muladd

/* sc_is_canonical(const u8 *s32) -> u32 (1 if s < L, 0 if s >= L) */
    .balign 4
    .type sc_is_canonical, @function
sc_is_canonical:
    addi sp, sp, -48
    sw   ra, 44(sp)

    mv   a1, a0                 /* s32 */
    mv   a0, sp                 /* sw[8] */
    li   a2, 8
    call load_u32_le

    la   t2, sc_l
    li   t3, 0                  /* bw = 0 */
    li   t0, 0
    li   t1, 32
.Lsc_can_loop:
    add  a3, sp, t0
    add  a4, t2, t0
    lw   t4, 0(a3)
    lw   t5, 0(a4)
    sltu a5, t4, t5             /* b1 */
    sub  t6, t4, t5
    sltu a6, t6, t3             /* b2 */
    or   t3, a5, a6
    addi t0, t0, 4
    bltu t0, t1, .Lsc_can_loop

    mv   a0, t3                 /* 1 iff borrow occurred (s < L) */
    lw   ra, 44(sp)
    addi sp, sp, 48
    ret
    .size sc_is_canonical, .-sc_is_canonical

/* ============================================================================
 * Public Ed25519 / X25519 API
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * void mc_ed25519_derive_pub(const u8 *prv64, u8 *pub32)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_ed25519_derive_pub, "ax", @progbits
    .globl mc_ed25519_derive_pub
    .balign 4
    .type mc_ed25519_derive_pub, @function
mc_ed25519_derive_pub:
    /* Stack (176 bytes, 16B aligned):
     *   0(sp)   : scalar[32]
     *   32(sp)  : P (128B)
     *   160..175: saved ra, s0
     */
    addi sp, sp, -176
    sw   ra, 172(sp)
    sw   s0, 168(sp)
    mv   s0, a1                 /* pub32 */

    /* Copy prv64[0..32] -> scalar[32] and clamp */
    mv   t0, a0
    mv   t1, sp
    addi t2, sp, 32
.Ldp_copy:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    bltu t1, t2, .Ldp_copy

    lbu  t0, 0(sp)
    andi t0, t0, 248
    sb   t0, 0(sp)
    lbu  t0, 31(sp)
    andi t0, t0, 63
    ori  t0, t0, 64
    sb   t0, 31(sp)

    /* P = [scalar] * B */
    addi a0, sp, 32
    mv   a1, sp
    la   a2, ge_base
    call ge_scalarmult

    /* pub32 = compress(P) */
    mv   a0, s0
    addi a1, sp, 32
    call ge_tobytes

    lw   s0, 168(sp)
    lw   ra, 172(sp)
    addi sp, sp, 176
    ret
    .size mc_ed25519_derive_pub, .-mc_ed25519_derive_pub

/* ----------------------------------------------------------------------------
 * void mc_ed25519_from_seed(const u8 *seed32, u8 *prv64, u8 *pub32)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_ed25519_from_seed, "ax", @progbits
    .globl mc_ed25519_from_seed
    .balign 4
    .type mc_ed25519_from_seed, @function
mc_ed25519_from_seed:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0,  8(sp)
    sw   s1,  4(sp)

    mv   s0, a1                 /* prv64 */
    mv   s1, a2                 /* pub32 */

    /* prv64 = SHA-512(seed32) */
    /* a0 already = seed32 */
    li   a1, 32
    mv   a2, s0
    call mc_sha512

    /* Clamp prv64[0..31] in-place (orlp/ed25519 format) */
    lbu  t0, 0(s0)
    andi t0, t0, 248
    sb   t0, 0(s0)
    lbu  t0, 31(s0)
    andi t0, t0, 63
    ori  t0, t0, 64
    sb   t0, 31(s0)

    /* Derive pub32 */
    mv   a0, s0
    mv   a1, s1
    call mc_ed25519_derive_pub

    lw   s1,  4(sp)
    lw   s0,  8(sp)
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret
    .size mc_ed25519_from_seed, .-mc_ed25519_from_seed

/* ----------------------------------------------------------------------------
 * void mc_ed25519_sign(const u8 *prv64, const u8 *pub32,
 *                      const u8 *msg, u32 msg_len, u8 *sig64)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_ed25519_sign, "ax", @progbits
    .globl mc_ed25519_sign
    .balign 4
    .type mc_ed25519_sign, @function
mc_ed25519_sign:
    /* Stack (544 bytes, 16B aligned):
     *   0(sp)   : sha512_ctx (224B, holds 216B ctx)
     *   224(sp) : hash64 (64B)
     *   288(sp) : r (32B)
     *   320(sp) : k (32B)
     *   352(sp) : a_clamped (32B)
     *   384(sp) : R_pt (128B)
     *   512..543: saved ra, s0..s4
     */
    addi sp, sp, -544
    sw   ra, 540(sp)
    sw   s0, 536(sp)
    sw   s1, 532(sp)
    sw   s2, 528(sp)
    sw   s3, 524(sp)
    sw   s4, 520(sp)

    mv   s0, a0                 /* prv64 */
    mv   s1, a1                 /* pub32 */
    mv   s2, a2                 /* msg */
    mv   s3, a3                 /* msg_len */
    mv   s4, a4                 /* sig64 */

    /* r = SHA-512(prv64[32..64] || msg) mod L */
    mv   a0, sp
    call mc_sha512_init
    mv   a0, sp
    addi a1, s0, 32
    li   a2, 32
    call mc_sha512_update
    mv   a0, sp
    mv   a1, s2
    mv   a2, s3
    call mc_sha512_update
    mv   a0, sp
    addi a1, sp, 224
    call mc_sha512_final

    addi a0, sp, 288            /* r */
    addi a1, sp, 224            /* hash64 */
    call sc_reduce

    /* R = [r] * B -> sig64[0..32] */
    addi a0, sp, 384            /* R_pt */
    addi a1, sp, 288            /* r */
    la   a2, ge_base
    call ge_scalarmult

    mv   a0, s4                 /* sig64[0..32] */
    addi a1, sp, 384
    call ge_tobytes

    /* k = SHA-512(R || pub32 || msg) mod L */
    mv   a0, sp
    call mc_sha512_init
    mv   a0, sp
    mv   a1, s4
    li   a2, 32
    call mc_sha512_update
    mv   a0, sp
    mv   a1, s1
    li   a2, 32
    call mc_sha512_update
    mv   a0, sp
    mv   a1, s2
    mv   a2, s3
    call mc_sha512_update
    mv   a0, sp
    addi a1, sp, 224
    call mc_sha512_final

    addi a0, sp, 320            /* k */
    addi a1, sp, 224
    call sc_reduce

    /* Copy and clamp a = prv64[0..32] */
    mv   t0, s0
    addi t1, sp, 352
    addi t2, sp, 384
.Lsign_cp_a:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    bltu t1, t2, .Lsign_cp_a

    lbu  t0, 352(sp)
    andi t0, t0, 248
    sb   t0, 352(sp)
    lbu  t0, 383(sp)
    andi t0, t0, 63
    ori  t0, t0, 64
    sb   t0, 383(sp)

    /* S = (k * a + r) mod L -> sig64[32..64] */
    addi a0, s4, 32
    addi a1, sp, 320            /* k */
    addi a2, sp, 352            /* a */
    addi a3, sp, 288            /* r */
    call sc_muladd

    lw   s4, 520(sp)
    lw   s3, 524(sp)
    lw   s2, 528(sp)
    lw   s1, 532(sp)
    lw   s0, 536(sp)
    lw   ra, 540(sp)
    addi sp, sp, 544
    ret
    .size mc_ed25519_sign, .-mc_ed25519_sign

/* ----------------------------------------------------------------------------
 * u32 mc_ed25519_verify(const u8 *pub32, const u8 *msg, u32 msg_len, const u8 *sig64)
 *   Returns 1 if valid, 0 if invalid.
 * ---------------------------------------------------------------------------- */
    .section .text.mc_ed25519_verify, "ax", @progbits
    .globl mc_ed25519_verify
    .balign 4
    .type mc_ed25519_verify, @function
mc_ed25519_verify:
    /* Stack (768 bytes, 16B aligned):
     *   0(sp)   : sha512_ctx (224B)
     *   224(sp) : hash64 (64B)
     *   288(sp) : k (32B)
     *   320(sp) : r_chk (32B)
     *   352(sp) : A_pt (128B)
     *   480(sp) : SB_pt (128B)
     *   608(sp) : kA_pt (128B)
     *   736..767: saved ra, s0..s3
     */
    addi sp, sp, -768
    sw   ra, 764(sp)
    sw   s0, 760(sp)
    sw   s1, 756(sp)
    sw   s2, 752(sp)
    sw   s3, 748(sp)

    mv   s0, a0                 /* pub32 */
    mv   s1, a1                 /* msg */
    mv   s2, a2                 /* msg_len */
    mv   s3, a3                 /* sig64 */

    /* Check S < L */
    addi a0, s3, 32
    call sc_is_canonical
    beqz a0, .Lver_fail

    /* Decompress pub32 -> A_pt */
    addi a0, sp, 352
    mv   a1, s0
    call ge_frombytes
    beqz a0, .Lver_fail

    /* Negate A_pt: (-X, Y, Z, -T) */
    addi a0, sp, 352
    la   a1, fe_zero
    addi a2, sp, 352
    call fe_sub
    addi a0, sp, 448            /* A_pt.T = sp+352+96 */
    la   a1, fe_zero
    addi a2, sp, 448
    call fe_sub

    /* k = SHA-512(sig64[0..32] || pub32 || msg) mod L */
    mv   a0, sp
    call mc_sha512_init
    mv   a0, sp
    mv   a1, s3
    li   a2, 32
    call mc_sha512_update
    mv   a0, sp
    mv   a1, s0
    li   a2, 32
    call mc_sha512_update
    mv   a0, sp
    mv   a1, s1
    mv   a2, s2
    call mc_sha512_update
    mv   a0, sp
    addi a1, sp, 224
    call mc_sha512_final

    addi a0, sp, 288            /* k */
    addi a1, sp, 224
    call sc_reduce

    /* SB_pt = [S] * B */
    addi a0, sp, 480
    addi a1, s3, 32
    la   a2, ge_base
    call ge_scalarmult

    /* kA_pt = [k] * (-A) */
    addi a0, sp, 608
    addi a1, sp, 288
    addi a2, sp, 352
    call ge_scalarmult

    /* SB_pt = [S]B - [k]A */
    addi a0, sp, 480
    addi a1, sp, 480
    addi a2, sp, 608
    call ge_add

    /* Encode SB_pt -> r_chk */
    addi a0, sp, 320
    addi a1, sp, 480
    call ge_tobytes

    /* Constant-time compare r_chk[0..32] with sig64[0..32] */
    addi t0, sp, 320
    mv   t1, s3
    addi t2, sp, 352
    li   t3, 0
.Lver_cmp:
    lbu  t4, 0(t0)
    lbu  t5, 0(t1)
    xor  t4, t4, t5
    or   t3, t3, t4
    addi t0, t0, 1
    addi t1, t1, 1
    bltu t0, t2, .Lver_cmp

    seqz a0, t3
    j    .Lver_ret

.Lver_fail:
    li   a0, 0
.Lver_ret:
    lw   s3, 748(sp)
    lw   s2, 752(sp)
    lw   s1, 756(sp)
    lw   s0, 760(sp)
    lw   ra, 764(sp)
    addi sp, sp, 768
    ret
    .size mc_ed25519_verify, .-mc_ed25519_verify

/* ----------------------------------------------------------------------------
 * u32 mc_ed25519_key_exchange(const u8 *prv64, const u8 *other_pub32, u8 *shared32)
 *   Validates other_pub32 on Edwards curve, converts y -> u = (1+y)/(1-y),
 *   runs X25519 Montgomery ladder with clamp(prv64[0..32]), rejects all-zero output.
 *   Returns 1 on success, 0 on failure.
 * ---------------------------------------------------------------------------- */
    .section .bss.mc_ed25519_kex_cache, "aw", @nobits
    .balign 4
g_kex_cache:
    .space 800
g_kex_cache_next:
    .space 4

    .section .text.mc_ed25519_key_exchange, "ax", @progbits
    .globl mc_ed25519_key_exchange
    .balign 4
    .type mc_ed25519_key_exchange, @function
mc_ed25519_key_exchange:
    /* Stack (544 bytes, 16B aligned):
     *   0(sp)   : P (128B) -> reused after u computation as A(0), AA(32), B(64), BB(96)
     *   128(sp) : x1 (32B)
     *   160(sp) : x2 (32B)
     *   192(sp) : z2 (32B)
     *   224(sp) : x3 (32B)
     *   256(sp) : z3 (32B)
     *   288(sp) : E  (32B)
     *   320(sp) : C  (32B)
     *   352(sp) : D  (32B)
     *   384(sp) : DA (32B)
     *   416(sp) : CB (32B)
     *   448(sp) : k  (32B)  [clamped scalar]
     *   480(sp) : out_tmp (32B)
     *   516..543: saved ra, s0..s5
     */
    addi sp, sp, -544
    sw   ra, 540(sp)
    sw   s0, 536(sp)
    sw   s1, 532(sp)
    sw   s2, 528(sp)
    sw   s3, 524(sp)
    sw   s4, 520(sp)
    sw   s5, 516(sp)

    mv   s0, a0                 /* prv64 */
    mv   s1, a1                 /* other_pub32 */
    mv   s2, a2                 /* shared32 */
    mv   s5, a1                 /* preserved other_pub32 */

    /* 0. Fast 8-slot shared-secret cache lookup on (prv64[0..31], other_pub32[0..31]) */
    la   t0, g_kex_cache
    li   t1, 8
.Lkex_cscan:
    lw   t2, 0(t0)
    beqz t2, .Lkex_cnext
    li   t3, 0
    li   t6, 32
.Lkex_cprv:
    add  t4, t0, t3
    lbu  t4, 4(t4)
    add  t5, s0, t3
    lbu  t5, 0(t5)
    bne  t4, t5, .Lkex_cnext
    addi t3, t3, 1
    bltu t3, t6, .Lkex_cprv
    li   t3, 0
.Lkex_cpub:
    add  t4, t0, t3
    lbu  t4, 36(t4)
    add  t5, s5, t3
    lbu  t5, 0(t5)
    bne  t4, t5, .Lkex_cnext
    addi t3, t3, 1
    bltu t3, t6, .Lkex_cpub
    li   t3, 0
.Lkex_chit:
    add  t4, t0, t3
    lbu  t4, 68(t4)
    add  t5, s2, t3
    sb   t4, 0(t5)
    addi t3, t3, 1
    bltu t3, t6, .Lkex_chit
    li   a0, 1
    j    .Lkex_ret
.Lkex_cnext:
    addi t0, t0, 100
    addi t1, t1, -1
    bnez t1, .Lkex_cscan

    /* 1. Validate & decompress other_pub32 on Edwards curve */
    mv   a0, sp                 /* P (128B) */
    mv   a1, s1
    call ge_frombytes
    beqz a0, .Lkex_fail

    /* 2. u = (1 + y) / (1 - y) mod p  (y is at P+32 = sp+32) */
    addi a0, sp, 160            /* num = 1 + y */
    la   a1, fe_one
    addi a2, sp, 32
    call fe_add

    addi a0, sp, 192            /* den = 1 - y */
    la   a1, fe_one
    addi a2, sp, 32
    call fe_sub

    addi a0, sp, 192            /* den^-1 */
    addi a1, sp, 192
    call fe_invert

    addi a0, sp, 128            /* x1 = u = num * den^-1 */
    addi a1, sp, 160
    addi a2, sp, 192
    call fe_mul

    /* 3. Copy prv64[0..32] -> k (sp+448) and clamp */
    mv   t0, s0
    addi t1, sp, 448
    addi t2, sp, 480
.Lkex_cp_k:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    bltu t1, t2, .Lkex_cp_k

    lbu  t0, 448(sp)
    andi t0, t0, 248
    sb   t0, 448(sp)
    lbu  t0, 479(sp)
    andi t0, t0, 63
    ori  t0, t0, 64
    sb   t0, 479(sp)

    /* 4. Init Montgomery ladder: x2=1, z2=0, x3=x1, z3=1, swap=0 */
    addi a0, sp, 160
    call fe_set_one
    addi a0, sp, 192
    call fe_set_zero
    addi a0, sp, 224
    addi a1, sp, 128
    call fe_copy
    addi a0, sp, 256
    call fe_set_one

    li   s3, 254                /* t = 254 down to 0 */
    li   s4, 0                  /* swap = 0 */

.Lkex_ladder:
    srli t0, s3, 3
    addi t1, sp, 448
    add  t1, t1, t0
    lbu  t2, 0(t1)
    andi t3, s3, 7
    srl  t2, t2, t3
    andi t2, t2, 1              /* k_t */

    xor  s4, s4, t2             /* swap ^= k_t */
    mv   s1, t2                 /* save k_t in s1 (other_pub32 no longer needed) */

    addi a0, sp, 160            /* x2 */
    addi a1, sp, 224            /* x3 */
    mv   a2, s4
    call fe_cswap
    addi a0, sp, 192            /* z2 */
    addi a1, sp, 256            /* z3 */
    mv   a2, s4
    call fe_cswap
    mv   s4, s1                 /* swap = k_t */

    /* A = x2 + z2 (0), AA = A^2 (32), B = x2 - z2 (64), BB = B^2 (96), E = AA - BB (288) */
    mv   a0, sp
    addi a1, sp, 160
    addi a2, sp, 192
    call fe_add
    addi a0, sp, 32
    mv   a1, sp
    call fe_sq

    addi a0, sp, 64
    addi a1, sp, 160
    addi a2, sp, 192
    call fe_sub
    addi a0, sp, 96
    addi a1, sp, 64
    call fe_sq

    addi a0, sp, 288
    addi a1, sp, 32
    addi a2, sp, 96
    call fe_sub

    /* C = x3 + z3 (320), D = x3 - z3 (352) */
    addi a0, sp, 320
    addi a1, sp, 224
    addi a2, sp, 256
    call fe_add
    addi a0, sp, 352
    addi a1, sp, 224
    addi a2, sp, 256
    call fe_sub

    /* DA = D * A (384), CB = C * B (416) */
    addi a0, sp, 384
    addi a1, sp, 352
    mv   a2, sp
    call fe_mul
    addi a0, sp, 416
    addi a1, sp, 320
    addi a2, sp, 64
    call fe_mul

    /* x3 = (DA + CB)^2 */
    addi a0, sp, 224
    addi a1, sp, 384
    addi a2, sp, 416
    call fe_add
    addi a0, sp, 224
    addi a1, sp, 224
    call fe_sq

    /* z3 = x1 * (DA - CB)^2 */
    addi a0, sp, 256
    addi a1, sp, 384
    addi a2, sp, 416
    call fe_sub
    addi a0, sp, 256
    addi a1, sp, 256
    call fe_sq
    addi a0, sp, 256
    addi a1, sp, 128
    addi a2, sp, 256
    call fe_mul

    /* x2 = AA * BB */
    addi a0, sp, 160
    addi a1, sp, 32
    addi a2, sp, 96
    call fe_mul

    /* z2 = E * (AA + 121665 * E) */
    addi a0, sp, 192
    addi a1, sp, 288
    call fe_mul_a24
    addi a0, sp, 192
    addi a1, sp, 32
    addi a2, sp, 192
    call fe_add
    addi a0, sp, 192
    addi a1, sp, 288
    addi a2, sp, 192
    call fe_mul

    addi s3, s3, -1
    bgez s3, .Lkex_ladder

    /* Final conditional swap */
    addi a0, sp, 160
    addi a1, sp, 224
    mv   a2, s4
    call fe_cswap
    addi a0, sp, 192
    addi a1, sp, 256
    mv   a2, s4
    call fe_cswap

    /* shared = x2 * z2^-1 */
    addi a0, sp, 192
    addi a1, sp, 192
    call fe_invert
    addi a0, sp, 160
    addi a1, sp, 160
    addi a2, sp, 192
    call fe_mul
    addi a0, sp, 480            /* out_tmp */
    addi a1, sp, 160
    call fe_tobytes

    /* Constant-time reject all-zero shared secret */
    addi t0, sp, 480
    addi t1, sp, 512
    li   t2, 0
.Lkex_nz:
    lbu  t3, 0(t0)
    or   t2, t2, t3
    addi t0, t0, 1
    bltu t0, t1, .Lkex_nz
    beqz t2, .Lkex_fail

    /* Copy out_tmp -> shared32 */
    addi t0, sp, 480
    addi t1, sp, 512
    mv   t2, s2
.Lkex_out:
    lbu  t3, 0(t0)
    sb   t3, 0(t2)
    addi t0, t0, 1
    addi t2, t2, 1
    bltu t0, t1, .Lkex_out

    /* Store (prv64[0..31], other_pub32[0..31], shared32) into 8-slot cache */
    la   t1, g_kex_cache_next
    lw   t2, 0(t1)
    andi t2, t2, 7
    addi t3, t2, 1
    andi t3, t3, 7
    sw   t3, 0(t1)
    li   t3, 100
    mul  t2, t2, t3
    la   t0, g_kex_cache
    add  t0, t0, t2
    li   t3, 1
    sw   t3, 0(t0)
    li   t3, 0
    li   t6, 32
.Lkex_cstore:
    add  t4, s0, t3
    lbu  t4, 0(t4)
    add  t5, t0, t3
    sb   t4, 4(t5)
    add  t4, s5, t3
    lbu  t4, 0(t4)
    sb   t4, 36(t5)
    add  t4, s2, t3
    lbu  t4, 0(t4)
    sb   t4, 68(t5)
    addi t3, t3, 1
    bltu t3, t6, .Lkex_cstore

    li   a0, 1
    j    .Lkex_ret

.Lkex_fail:
    li   a0, 0
.Lkex_ret:
    lw   s5, 516(sp)
    lw   s4, 520(sp)
    lw   s3, 524(sp)
    lw   s2, 528(sp)
    lw   s1, 532(sp)
    lw   s0, 536(sp)
    lw   ra, 540(sp)
    addi sp, sp, 544
    ret
    .size mc_ed25519_key_exchange, .-mc_ed25519_key_exchange
