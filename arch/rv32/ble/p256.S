/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Constant-Time NIST P-256 (secp256r1) ECDH for BLE LE Secure Connections
 *
 * Port of C:\projects\meshcore_rust\firmware\ble\src\p256.rs + crypto.rs
 *
 * Field arithmetic: 8x32-bit CIOS Montgomery form (p = 2^256 - 2^224 + 2^192 + 2^96 - 1,
 *   -p^-1 mod 2^32 == 1) using RV32M mul / mulhu.
 * Point arithmetic: Renes-Costello-Batina (2015) Algorithm 4 complete projective
 *   addition for a = -3.
 * Scalar multiplication: constant-time 256-bit Montgomery ladder with cswap.
 *
 * Exports:
 *   u32 mc_p256_pubkey(const u8 *priv32_be, u8 *pub64_be)        -> 1=ok, 0=err
 *   u32 mc_p256_ecdh(const u8 *priv32_be, const u8 *peer_pub64_be,
 *                    u8 *dhkey32_be)                             -> 1=ok, 0=err
 *
 * Security checks enforced in mc_p256_ecdh:
 *   - Rejects d == 0 and d >= N
 *   - Rejects Bluetooth DEBUG_PUBLIC_KEY (Vol 3 Part H 2.3.5.6.1)
 *   - Rejects coordinates >= P and point at infinity (0, 0)
 *   - Rejects points off curve (y^2 != x^3 - 3x + b mod p)
 *   - Rejects peer == own public key [d]G
 * ============================================================================ */

    .section .rodata.p256, "a", @progbits
    .balign 4

/* Prime modulus p = 2^256 - 2^224 + 2^192 + 2^96 - 1 (LE words) */
p256_P:
    .word 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0x00000000
    .word 0x00000000, 0x00000000, 0x00000001, 0xFFFFFFFF

/* Group order n (LE words) */
p256_N:
    .word 0xFC632551, 0xF3B9CAC2, 0xA7179E84, 0xBCE6FAAD
    .word 0xFFFFFFFF, 0xFFFFFFFF, 0x00000000, 0xFFFFFFFF

/* Montgomery 1 = 2^256 mod p */
p256_ONE_M:
    .word 0x00000001, 0x00000000, 0x00000000, 0xFFFFFFFF
    .word 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFE, 0x00000000

/* Montgomery R^2 = 2^512 mod p */
p256_R2:
    .word 0x00000003, 0x00000000, 0xFFFFFFFF, 0xFFFFFFFB
    .word 0xFFFFFFFE, 0xFFFFFFFF, 0xFFFFFFFD, 0x00000004

/* Curve parameter b in Montgomery form (b * R mod p) */
p256_B_M:
    .word 0x29C4BDDF, 0xD89CDF62, 0x78843090, 0xACF005CD
    .word 0xF7212ED6, 0xE5A220AB, 0x04874834, 0xDC30061D

/* Base point G coordinates (standard form, LE words) */
p256_GX:
    .word 0xD898C296, 0xF4A13945, 0x2DEB33A0, 0x77037D81
    .word 0x63A440F2, 0xF8BCE6E5, 0xE12C4247, 0x6B17D1F2
p256_GY:
    .word 0x37BF51F5, 0xCBB64068, 0x6B315ECE, 0x2BCE3357
    .word 0x7C0F9E16, 0x8EE7EB4A, 0xFE1A7F9B, 0x4FE342E2

/* Standard 1 for from_mont */
p256_ONE_STD:
    .word 0x00000001, 0x00000000, 0x00000000, 0x00000000
    .word 0x00000000, 0x00000000, 0x00000000, 0x00000000

/* Exponent p - 2 for Fermat inversion */
p256_P_MINUS_2:
    .word 0xFFFFFFFD, 0xFFFFFFFF, 0xFFFFFFFF, 0x00000000
    .word 0x00000000, 0x00000000, 0x00000001, 0xFFFFFFFF

/* Bluetooth Core Spec Vol 3 Part H 2.3.5.6.1 Debug Public Key (big-endian X||Y) */
p256_DEBUG_PUBKEY:
    .byte 0x20,0xb0,0x03,0xd2,0xf2,0x97,0xbe,0x2c,0x5e,0x2c,0x83,0xa7,0xe9,0xf9,0xa5,0xb9
    .byte 0xef,0xf4,0x91,0x11,0xac,0xf4,0xfd,0xdb,0xcc,0x03,0x01,0x48,0x0e,0x35,0x9d,0xe6
    .byte 0xdc,0x80,0x9c,0x49,0x65,0x2a,0xeb,0x6d,0x63,0x32,0x9a,0xbf,0x5a,0x52,0x15,0x5c
    .byte 0x76,0x63,0x45,0xc2,0x8f,0xed,0x30,0x24,0x74,0x1c,0x8e,0xd0,0x15,0x89,0xd2,0x8b

/* Renes-Costello-Batina (2015) Algorithm 4 complete projective addition bytecode
 * Format: (op << 12) | (dst << 8) | (s1 << 4) | s2
 *   ops:   0 = mont_mul, 1 = fe_add, 2 = fe_sub
 *   slots: 0=t0, 1=t1, 2=t2, 3=t3, 4=t4, 5=x3, 6=y3, 7=z3,
 *          8=x1, 9=y1, 10=z1, 11=x2, 12=y2, 13=z2, 14=B_M
 */
.macro P256_OP op, dst, s1, s2
    .half ((\op) << 12) | ((\dst) << 8) | ((\s1) << 4) | (\s2)
.endm

    .balign 2
p256_add_ops:
    P256_OP 0, 0,  8, 11        /*  1. t0 = x1 * x2 */
    P256_OP 0, 1,  9, 12        /*  2. t1 = y1 * y2 */
    P256_OP 0, 2, 10, 13        /*  3. t2 = z1 * z2 */
    P256_OP 1, 3,  8,  9        /*  4. t3 = x1 + y1 */
    P256_OP 1, 4, 11, 12        /*  5. t4 = x2 + y2 */
    P256_OP 0, 3,  3,  4        /*  6. t3 = t3 * t4 */
    P256_OP 1, 4,  0,  1        /*  7. t4 = t0 + t1 */
    P256_OP 2, 3,  3,  4        /*  8. t3 = t3 - t4 */
    P256_OP 1, 4,  9, 10        /*  9. t4 = y1 + z1 */
    P256_OP 1, 5, 12, 13        /* 10. x3 = y2 + z2 */
    P256_OP 0, 4,  4,  5        /* 11. t4 = t4 * x3 */
    P256_OP 1, 5,  1,  2        /* 12. x3 = t1 + t2 */
    P256_OP 2, 4,  4,  5        /* 13. t4 = t4 - x3 */
    P256_OP 1, 5,  8, 10        /* 14. x3 = x1 + z1 */
    P256_OP 1, 6, 11, 13        /* 15. y3 = x2 + z2 */
    P256_OP 0, 5,  5,  6        /* 16. x3 = x3 * y3 */
    P256_OP 1, 6,  0,  2        /* 17. y3 = t0 + t2 */
    P256_OP 2, 6,  5,  6        /* 18. y3 = x3 - y3 */
    P256_OP 0, 7, 14,  2        /* 19. z3 = B_M * t2 */
    P256_OP 2, 5,  6,  7        /* 20. x3 = y3 - z3 */
    P256_OP 1, 7,  5,  5        /* 21. z3 = x3 + x3 */
    P256_OP 1, 5,  5,  7        /* 22. x3 = x3 + z3 */
    P256_OP 2, 7,  1,  5        /* 23. z3 = t1 - x3 */
    P256_OP 1, 5,  1,  5        /* 24. x3 = t1 + x3 */
    P256_OP 0, 6, 14,  6        /* 25. y3 = B_M * y3 */
    P256_OP 1, 1,  2,  2        /* 26. t1 = t2 + t2 */
    P256_OP 1, 2,  1,  2        /* 27. t2 = t1 + t2 */
    P256_OP 2, 6,  6,  2        /* 28. y3 = y3 - t2 */
    P256_OP 2, 6,  6,  0        /* 29. y3 = y3 - t0 */
    P256_OP 1, 1,  6,  6        /* 30. t1 = y3 + y3 */
    P256_OP 1, 6,  1,  6        /* 31. y3 = t1 + y3 */
    P256_OP 1, 1,  0,  0        /* 32. t1 = t0 + t0 */
    P256_OP 1, 0,  1,  0        /* 33. t0 = t1 + t0 */
    P256_OP 2, 0,  0,  2        /* 34. t0 = t0 - t2 */
    P256_OP 0, 1,  4,  6        /* 35. t1 = t4 * y3 */
    P256_OP 0, 2,  0,  6        /* 36. t2 = t0 * y3 */
    P256_OP 0, 6,  5,  7        /* 37. y3 = x3 * z3 */
    P256_OP 1, 6,  6,  2        /* 38. y3 = y3 + t2 */
    P256_OP 0, 5,  3,  5        /* 39. x3 = t3 * x3 */
    P256_OP 2, 5,  5,  1        /* 40. x3 = x3 - t1 */
    P256_OP 0, 7,  4,  7        /* 41. z3 = t4 * z3 */
    P256_OP 0, 1,  3,  0        /* 42. t1 = t3 * t0 */
    P256_OP 1, 7,  7,  1        /* 43. z3 = z3 + t1 */
p256_add_ops_end:

/* ============================================================================
 * Internal Field & Utility Helpers
 * ============================================================================ */
    .section .text.p256_internal, "ax", @progbits

/* p256_from_be(const u8 *be32, u32 *fe8) */
    .balign 4
    .type p256_from_be, @function
p256_from_be:
    addi t0, a0, 28             /* read from last 4 bytes -> fe[0] */
    mv   t1, a1
    li   t2, 8
.Lp256_fbe_loop:
    lbu  t3, 0(t0)
    lbu  t4, 1(t0)
    lbu  t5, 2(t0)
    lbu  t6, 3(t0)
    slli t3, t3, 24
    slli t4, t4, 16
    slli t5, t5, 8
    or   t3, t3, t4
    or   t5, t5, t6
    or   t3, t3, t5
    sw   t3, 0(t1)
    addi t0, t0, -4
    addi t1, t1, 4
    addi t2, t2, -1
    bnez t2, .Lp256_fbe_loop
    ret
    .size p256_from_be, .-p256_from_be

/* p256_to_be(const u32 *fe8, u8 *be32) */
    .balign 4
    .type p256_to_be, @function
p256_to_be:
    addi t0, a0, 28             /* read from fe[7] -> be32[0..3] */
    mv   t1, a1
    li   t2, 8
.Lp256_tbe_loop:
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
    addi t2, t2, -1
    bnez t2, .Lp256_tbe_loop
    ret
    .size p256_to_be, .-p256_to_be

/* p256_is_zero(const u32 *fe8) -> u32 (1 if all zero, else 0) */
    .balign 4
    .type p256_is_zero, @function
p256_is_zero:
    li   t0, 0
    li   t1, 8
.Lp256_iz_loop:
    lw   t2, 0(a0)
    or   t0, t0, t2
    addi a0, a0, 4
    addi t1, t1, -1
    bnez t1, .Lp256_iz_loop
    seqz a0, t0
    ret
    .size p256_is_zero, .-p256_is_zero

/* p256_lt(const u32 *a, const u32 *b) -> u32 (1 if a < b, else 0) */
    .balign 4
    .type p256_lt, @function
p256_lt:
    li   t0, 0                  /* borrow */
    li   t1, 8
.Lp256_lt_loop:
    lw   t2, 0(a0)
    lw   t3, 0(a1)
    sltu t4, t2, t3             /* b1 = (a < b) */
    sub  t5, t2, t3             /* d1 = a - b */
    sltu t6, t5, t0             /* b2 = (d1 < borrow) */
    or   t0, t4, t6
    addi a0, a0, 4
    addi a1, a1, 4
    addi t1, t1, -1
    bnez t1, .Lp256_lt_loop
    mv   a0, t0
    ret
    .size p256_lt, .-p256_lt

/* p256_fe_eq(const u32 *a, const u32 *b) -> u32 (1 if equal, else 0) */
    .balign 4
    .type p256_fe_eq, @function
p256_fe_eq:
    li   t0, 0
    li   t1, 8
.Lp256_eq_loop:
    lw   t2, 0(a0)
    lw   t3, 0(a1)
    xor  t2, t2, t3
    or   t0, t0, t2
    addi a0, a0, 4
    addi a1, a1, 4
    addi t1, t1, -1
    bnez t1, .Lp256_eq_loop
    seqz a0, t0
    ret
    .size p256_fe_eq, .-p256_fe_eq

/* p256_copy_words(u32 *dst, const u32 *src, u32 nwords) */
    .balign 4
    .type p256_copy_words, @function
p256_copy_words:
    beqz a2, .Lp256_cw_done
.Lp256_cw_loop:
    lw   t0, 0(a1)
    sw   t0, 0(a0)
    addi a0, a0, 4
    addi a1, a1, 4
    addi a2, a2, -1
    bnez a2, .Lp256_cw_loop
.Lp256_cw_done:
    ret
    .size p256_copy_words, .-p256_copy_words

/* p256_zero_words(u32 *dst, u32 nwords) */
    .balign 4
    .type p256_zero_words, @function
p256_zero_words:
    beqz a1, .Lp256_zw_done
.Lp256_zw_loop:
    sw   zero, 0(a0)
    addi a0, a0, 4
    addi a1, a1, -1
    bnez a1, .Lp256_zw_loop
.Lp256_zw_done:
    ret
    .size p256_zero_words, .-p256_zero_words

/* p256_reduce_p(u32 *dst, const u32 *a, u32 carry)
 * Constant-time conditional subtraction of p:
 *   sub = a - p; keep sub iff (carry != 0 || borrow == 0).
 * Safe when dst == a.
 */
    .balign 4
    .type p256_reduce_p, @function
p256_reduce_p:
    addi sp, sp, -48            /* 0..31: sub[8] */
    la   t0, p256_P
    mv   t1, a1                 /* a_ptr */
    mv   t2, sp                 /* sub_ptr */
    li   a3, 0                  /* borrow */
    li   a4, 8
.Lp256_rp_sub:
    lw   t3, 0(t1)              /* ai */
    lw   t4, 0(t0)              /* pi */
    sltu t5, t3, t4             /* b1 = (ai < pi) */
    sub  t3, t3, t4             /* d1 = ai - pi */
    sltu t6, t3, a3             /* b2 = (d1 < borrow) */
    sub  t3, t3, a3             /* d2 = d1 - borrow */
    or   a3, t5, t6
    sw   t3, 0(t2)
    addi t0, t0, 4
    addi t1, t1, 4
    addi t2, t2, 4
    addi a4, a4, -1
    bnez a4, .Lp256_rp_sub

    /* mask = -((carry != 0) | (borrow == 0)) */
    xori a3, a3, 1              /* 1 if borrow == 0 */
    or   a3, a3, a2             /* nonzero if carry != 0 || borrow == 0 */
    snez a3, a3
    neg  a3, a3                 /* mask = 0xFFFFFFFF or 0x00000000 */

    mv   t0, a0                 /* dst */
    mv   t1, a1                 /* a */
    mv   t2, sp                 /* sub */
    li   a4, 8
.Lp256_rp_sel:
    lw   t3, 0(t1)              /* a[i] */
    lw   t4, 0(t2)              /* sub[i] */
    xor  t4, t4, t3
    and  t4, t4, a3
    xor  t3, t3, t4
    sw   t3, 0(t0)
    addi t0, t0, 4
    addi t1, t1, 4
    addi t2, t2, 4
    addi a4, a4, -1
    bnez a4, .Lp256_rp_sel

    addi sp, sp, 48
    ret
    .size p256_reduce_p, .-p256_reduce_p

/* p256_fe_add(u32 *dst, const u32 *a, const u32 *b)
 * dst = (a + b) mod p. Safe when dst aliases a or b.
 */
    .balign 4
    .type p256_fe_add, @function
p256_fe_add:
    addi sp, sp, -48
    sw   ra, 44(sp)
    sw   s0, 40(sp)
    mv   s0, a0                 /* save dst */

    mv   t0, sp                 /* sum[8] */
    li   a3, 0                  /* carry */
    li   a4, 8
.Lp256_add_loop:
    lw   t1, 0(a1)              /* ai */
    lw   t2, 0(a2)              /* bi */
    add  t3, t1, t2
    sltu t4, t3, t1             /* c1 */
    add  t5, t3, a3
    sltu t6, t5, a3             /* c2 */
    or   a3, t4, t6
    sw   t5, 0(t0)
    addi a1, a1, 4
    addi a2, a2, 4
    addi t0, t0, 4
    addi a4, a4, -1
    bnez a4, .Lp256_add_loop

    mv   a0, s0
    mv   a1, sp
    mv   a2, a3
    call p256_reduce_p

    lw   s0, 40(sp)
    lw   ra, 44(sp)
    addi sp, sp, 48
    ret
    .size p256_fe_add, .-p256_fe_add

/* p256_fe_sub(u32 *dst, const u32 *a, const u32 *b)
 * dst = (a - b) mod p. Safe when dst aliases a or b.
 */
    .balign 4
    .type p256_fe_sub, @function
p256_fe_sub:
    addi sp, sp, -48            /* 0..31: out[8] */
    mv   t0, sp
    li   a3, 0                  /* borrow */
    li   a4, 8
.Lp256_sub_loop:
    lw   t1, 0(a1)
    lw   t2, 0(a2)
    sltu t3, t1, t2             /* b1 */
    sub  t1, t1, t2
    sltu t4, t1, a3             /* b2 */
    sub  t1, t1, a3
    or   a3, t3, t4
    sw   t1, 0(t0)
    addi a1, a1, 4
    addi a2, a2, 4
    addi t0, t0, 4
    addi a4, a4, -1
    bnez a4, .Lp256_sub_loop

    /* mask = -borrow; dst = out + (P & mask) */
    neg  a5, a3
    la   t0, p256_P
    mv   t1, sp
    li   a3, 0                  /* carry */
    li   a4, 8
.Lp256_sub_fix:
    lw   t2, 0(t1)              /* out[i] */
    lw   t3, 0(t0)              /* P[i] */
    and  t3, t3, a5             /* P[i] & mask */
    add  t4, t2, t3
    sltu t5, t4, t2             /* c1 */
    add  t6, t4, a3
    sltu t2, t6, a3             /* c2 */
    or   a3, t5, t2
    sw   t6, 0(a0)
    addi t0, t0, 4
    addi t1, t1, 4
    addi a0, a0, 4
    addi a4, a4, -1
    bnez a4, .Lp256_sub_fix

    addi sp, sp, 48
    ret
    .size p256_fe_sub, .-p256_fe_sub

/* p256_mont_mul(u32 *dst, const u32 *a, const u32 *b)
 * CIOS Montgomery multiplication: dst = a * b * R^-1 mod p.
 * Since P[0] = 0xFFFFFFFF, -P^-1 mod 2^32 == 1, so m = t[0] and
 * (t[0] + m * P[0]) >> 32 == m with low word 0.
 * Safe when dst aliases a or b.
 */
    .balign 4
    .type p256_mont_mul, @function
p256_mont_mul:
    /* Stack layout (80 bytes):
     *   0..35  : t[9] (9 words)
     *   36..79 : saved ra, s0..s7
     */
    addi sp, sp, -80
    sw   ra, 76(sp)
    sw   s0, 72(sp)
    sw   s1, 68(sp)
    sw   s2, 64(sp)
    sw   s3, 60(sp)
    sw   s4, 56(sp)
    sw   s5, 52(sp)
    sw   s6, 48(sp)
    sw   s7, 44(sp)

    mv   s0, a0                 /* dst */
    mv   s1, a1                 /* a */
    mv   s2, a2                 /* b */
    la   s3, p256_P             /* &P[0] */

    /* Zero t[0..8] */
    sw   zero,  0(sp)
    sw   zero,  4(sp)
    sw   zero,  8(sp)
    sw   zero, 12(sp)
    sw   zero, 16(sp)
    sw   zero, 20(sp)
    sw   zero, 24(sp)
    sw   zero, 28(sp)
    sw   zero, 32(sp)

    li   s4, 8                  /* outer loop count i = 0..7 */
.Lp256_mm_outer:
    lw   s5, 0(s1)              /* ai = a[i] */
    addi s1, s1, 4

    /* Step 1: t += ai * b */
    mv   t0, sp                 /* &t[j] */
    mv   t1, s2                 /* &b[j] */
    li   s6, 0                  /* carry c = 0 */
    li   a7, 8                  /* j = 0..7 */
.Lp256_mm_mul:
    lw   t2, 0(t1)              /* b[j] */
    lw   t3, 0(t0)              /* t[j] */
    mul  t4, s5, t2             /* lo */
    mulhu t5, s5, t2            /* hi */
    add  t4, t4, t3
    sltu t6, t4, t3
    add  t5, t5, t6
    add  t4, t4, s6
    sltu t6, t4, s6
    add  s6, t5, t6             /* new carry */
    sw   t4, 0(t0)
    addi t0, t0, 4
    addi t1, t1, 4
    addi a7, a7, -1
    bnez a7, .Lp256_mm_mul

    /* t[8] += c; s7 = t9 (carry out of t[8]) */
    lw   t3, 32(sp)
    add  t3, t3, s6
    sltu s7, t3, s6             /* t9 */
    sw   t3, 32(sp)

    /* Step 2: Montgomery reduction (m = t[0], c = (m + m*P[0]) >> 32 = m) */
    lw   s5, 0(sp)              /* m = t[0] */
    mv   s6, s5                 /* c = m */
    addi t0, sp, 4              /* &t[j], j = 1..7 */
    addi t1, s3, 4              /* &P[j], j = 1..7 */
    li   a7, 7
.Lp256_mm_red:
    lw   t2, 0(t1)              /* P[j] */
    lw   t3, 0(t0)              /* t[j] */
    mul  t4, s5, t2             /* lo */
    mulhu t5, s5, t2            /* hi */
    add  t4, t4, t3
    sltu t6, t4, t3
    add  t5, t5, t6
    add  t4, t4, s6
    sltu t6, t4, s6
    add  s6, t5, t6             /* new carry */
    sw   t4, -4(t0)             /* t[j-1] = lo */
    addi t0, t0, 4
    addi t1, t1, 4
    addi a7, a7, -1
    bnez a7, .Lp256_mm_red

    /* v = t[8] + c; t[7] = v_lo; t[8] = t9 + v_hi */
    lw   t3, 32(sp)
    add  t4, t3, s6
    sltu t5, t4, s6
    sw   t4, 28(sp)             /* t[7] */
    add  t5, t5, s7             /* t9 + carry */
    sw   t5, 32(sp)             /* t[8] */

    addi s4, s4, -1
    bnez s4, .Lp256_mm_outer

    /* reduce_p(dst, t[0..7], t[8]) */
    mv   a0, s0
    mv   a1, sp
    lw   a2, 32(sp)
    call p256_reduce_p

    lw   s7, 44(sp)
    lw   s6, 48(sp)
    lw   s5, 52(sp)
    lw   s4, 56(sp)
    lw   s3, 60(sp)
    lw   s2, 64(sp)
    lw   s1, 68(sp)
    lw   s0, 72(sp)
    lw   ra, 76(sp)
    addi sp, sp, 80
    ret
    .size p256_mont_mul, .-p256_mont_mul

/* p256_fe_inv(u32 *dst, const u32 *a)
 * Fermat inversion in Montgomery form: dst = a^(p-2) mod p.
 */
    .balign 4
    .type p256_fe_inv, @function
p256_fe_inv:
    /* Stack layout (96 bytes):
     *   0..31  : res[8]
     *   32..63 : base[8]
     *   64..95 : saved ra, s0..s4
     */
    addi sp, sp, -96
    sw   ra, 92(sp)
    sw   s0, 88(sp)
    sw   s1, 84(sp)
    sw   s2, 80(sp)
    sw   s3, 76(sp)
    sw   s4, 72(sp)

    mv   s0, a0                 /* dst */
    mv   s1, a1                 /* a */

    /* res = ONE_M */
    mv   a0, sp
    la   a1, p256_ONE_M
    li   a2, 8
    call p256_copy_words

    /* base = a */
    addi a0, sp, 32
    mv   a1, s1
    li   a2, 8
    call p256_copy_words

    la   s1, p256_P_MINUS_2
    li   s2, 8                  /* 8 words */
.Lp256_inv_word:
    lw   s3, 0(s1)              /* exp word */
    addi s1, s1, 4
    li   s4, 32                 /* 32 bits */
.Lp256_inv_bit:
    andi t0, s3, 1
    beqz t0, .Lp256_inv_sq
    mv   a0, sp                 /* res = mont_mul(res, base) */
    mv   a1, sp
    addi a2, sp, 32
    call p256_mont_mul
.Lp256_inv_sq:
    addi a0, sp, 32             /* base = mont_mul(base, base) */
    addi a1, sp, 32
    addi a2, sp, 32
    call p256_mont_mul
    srli s3, s3, 1
    addi s4, s4, -1
    bnez s4, .Lp256_inv_bit

    addi s2, s2, -1
    bnez s2, .Lp256_inv_word

    mv   a0, s0
    mv   a1, sp
    li   a2, 8
    call p256_copy_words

    lw   s4, 72(sp)
    lw   s3, 76(sp)
    lw   s2, 80(sp)
    lw   s1, 84(sp)
    lw   s0, 88(sp)
    lw   ra, 92(sp)
    addi sp, sp, 96
    ret
    .size p256_fe_inv, .-p256_fe_inv

/* p256_slot_ptr(idx in a0, sp_base in s5, p1 in s1, p2 in s2) -> ptr in a0
 * Helper used only by p256_point_add.
 */
    .balign 4
p256_slot_ptr:
    li   t0, 8
    bltu a0, t0, .Lp256_sp_tmp
    li   t0, 11
    bltu a0, t0, .Lp256_sp_p1
    li   t0, 14
    bltu a0, t0, .Lp256_sp_p2
    la   a0, p256_B_M
    ret
.Lp256_sp_tmp:
    slli a0, a0, 5
    add  a0, s5, a0
    ret
.Lp256_sp_p1:
    addi a0, a0, -8
    slli a0, a0, 5
    add  a0, s1, a0
    ret
.Lp256_sp_p2:
    addi a0, a0, -11
    slli a0, a0, 5
    add  a0, s2, a0
    ret

/* p256_point_add(Point *out, const Point *p1, const Point *p2)
 * Complete projective addition (RCB Alg 4). Safe when out aliases p1 or p2.
 */
    .balign 4
    .type p256_point_add, @function
p256_point_add:
    /* Stack layout (288 bytes):
     *   0..255 : slots 0..7 (t0, t1, t2, t3, t4, x3, y3, z3; 8 x 32B)
     *   256..287 : saved ra, s0..s6
     */
    addi sp, sp, -288
    sw   ra, 284(sp)
    sw   s0, 280(sp)
    sw   s1, 276(sp)
    sw   s2, 272(sp)
    sw   s3, 268(sp)
    sw   s4, 264(sp)
    sw   s5, 260(sp)
    sw   s6, 256(sp)

    mv   s0, a0                 /* out */
    mv   s1, a1                 /* p1 */
    mv   s2, a2                 /* p2 */
    mv   s5, sp                 /* slots base */
    la   s3, p256_add_ops
    la   s4, p256_add_ops_end

.Lp256_pa_loop:
    lhu  s6, 0(s3)              /* (op<<12)|(dst<<8)|(s1<<4)|s2 */
    addi s3, s3, 2

    srli a0, s6, 8
    andi a0, a0, 0xF
    call p256_slot_ptr
    mv   a3, a0                 /* dst ptr */

    srli a0, s6, 4
    andi a0, a0, 0xF
    call p256_slot_ptr
    mv   a4, a0                 /* src1 ptr */

    andi a0, s6, 0xF
    call p256_slot_ptr
    mv   a2, a0                 /* src2 ptr */
    mv   a1, a4                 /* src1 ptr */
    mv   a0, a3                 /* dst ptr */

    srli t0, s6, 12
    beqz t0, .Lp256_pa_mul
    li   t1, 1
    beq  t0, t1, .Lp256_pa_add
    call p256_fe_sub
    j    .Lp256_pa_next
.Lp256_pa_mul:
    call p256_mont_mul
    j    .Lp256_pa_next
.Lp256_pa_add:
    call p256_fe_add
.Lp256_pa_next:
    bltu s3, s4, .Lp256_pa_loop

    /* Copy slots 5..7 (x3, y3, z3 = 24 words at sp+160) -> out */
    mv   a0, s0
    addi a1, sp, 160
    li   a2, 24
    call p256_copy_words

    lw   s6, 256(sp)
    lw   s5, 260(sp)
    lw   s4, 264(sp)
    lw   s3, 268(sp)
    lw   s2, 272(sp)
    lw   s1, 276(sp)
    lw   s0, 280(sp)
    lw   ra, 284(sp)
    addi sp, sp, 288
    ret
    .size p256_point_add, .-p256_point_add

/* p256_cswap(Point *a, Point *b, u32 swap_bit)
 * Constant-time conditional swap of two 96-byte projective points (24 words).
 */
    .balign 4
    .type p256_cswap, @function
p256_cswap:
    neg  t0, a2                 /* mask = -swap_bit */
    li   t1, 24
.Lp256_cs_loop:
    lw   t2, 0(a0)
    lw   t3, 0(a1)
    xor  t4, t2, t3
    and  t4, t4, t0
    xor  t2, t2, t4
    xor  t3, t3, t4
    sw   t2, 0(a0)
    sw   t3, 0(a1)
    addi a0, a0, 4
    addi a1, a1, 4
    addi t1, t1, -1
    bnez t1, .Lp256_cs_loop
    ret
    .size p256_cswap, .-p256_cswap

/* p256_scalar_mul(const u8 *k_be32, const Point *p_mont, u32 *out_x, u32 *out_y) -> u32 (1=finite, 0=inf)
 * Constant-time 256-bit Montgomery ladder. Outputs standard-form Fe coordinates.
 */
    .balign 4
    .type p256_scalar_mul, @function
p256_scalar_mul:
    /* Stack layout (272 bytes):
     *   0..95    : r0 (X, Y, Z)
     *   96..191  : r1 (X, Y, Z)
     *   192..223 : zi / tmp (32B)
     *   224..271 : saved ra, s0..s6
     */
    addi sp, sp, -272
    sw   ra, 268(sp)
    sw   s0, 264(sp)
    sw   s1, 260(sp)
    sw   s2, 256(sp)
    sw   s3, 252(sp)
    sw   s4, 248(sp)
    sw   s5, 244(sp)
    sw   s6, 240(sp)

    mv   s0, a0                 /* k_be32 */
    mv   s1, a2                 /* out_x */
    mv   s2, a3                 /* out_y */
    mv   s3, a1                 /* p_mont */

    /* r0 = (0, ONE_M, 0) */
    mv   a0, sp
    li   a1, 24
    call p256_zero_words
    addi a0, sp, 32
    la   a1, p256_ONE_M
    li   a2, 8
    call p256_copy_words

    /* r1 = *p_mont */
    addi a0, sp, 96
    mv   a1, s3
    li   a2, 24
    call p256_copy_words

    /* 32 bytes MSB-first, 8 bits MSB-first */
    li   s3, 32                 /* byte counter */
.Lp256_sm_byte:
    lbu  s4, 0(s0)
    addi s0, s0, 1
    li   s5, 7                  /* bit index 7..0 */
.Lp256_sm_bit:
    srl  s6, s4, s5
    andi s6, s6, 1              /* b = (byte >> bit) & 1 */

    mv   a0, sp
    addi a1, sp, 96
    mv   a2, s6
    call p256_cswap

    addi a0, sp, 96             /* r1 = point_add(r0, r1) */
    mv   a1, sp
    addi a2, sp, 96
    call p256_point_add

    mv   a0, sp                 /* r0 = point_add(r0, r0) */
    mv   a1, sp
    mv   a2, sp
    call p256_point_add

    mv   a0, sp
    addi a1, sp, 96
    mv   a2, s6
    call p256_cswap

    addi s5, s5, -1
    bgez s5, .Lp256_sm_bit

    addi s3, s3, -1
    bnez s3, .Lp256_sm_byte

    /* Check r0.z != 0 */
    addi a0, sp, 64
    call p256_is_zero
    xori s6, a0, 1              /* s6 = 1 if finite, 0 if infinity */

    /* zi = fe_inv(r0.z) */
    addi a0, sp, 192
    addi a1, sp, 64
    call p256_fe_inv

    /* out_x = from_mont(mont_mul(r0.x, zi)) */
    mv   a0, s1
    mv   a1, sp
    addi a2, sp, 192
    call p256_mont_mul
    mv   a0, s1
    mv   a1, s1
    la   a2, p256_ONE_STD
    call p256_mont_mul

    /* out_y = from_mont(mont_mul(r0.y, zi)) */
    mv   a0, s2
    addi a1, sp, 32
    addi a2, sp, 192
    call p256_mont_mul
    mv   a0, s2
    mv   a1, s2
    la   a2, p256_ONE_STD
    call p256_mont_mul

    /* Zeroize ladder state on stack */
    mv   a0, sp
    li   a1, 56
    call p256_zero_words

    mv   a0, s6                 /* return 1 if finite, 0 if inf */

    lw   s6, 240(sp)
    lw   s5, 244(sp)
    lw   s4, 248(sp)
    lw   s3, 252(sp)
    lw   s2, 256(sp)
    lw   s1, 260(sp)
    lw   s0, 264(sp)
    lw   ra, 268(sp)
    addi sp, sp, 272
    ret
    .size p256_scalar_mul, .-p256_scalar_mul

/* p256_build_g_mont(Point *g_mont) */
    .balign 4
    .type p256_build_g_mont, @function
p256_build_g_mont:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0,  8(sp)
    mv   s0, a0

    mv   a0, s0
    la   a1, p256_GX
    la   a2, p256_R2
    call p256_mont_mul

    addi a0, s0, 32
    la   a1, p256_GY
    la   a2, p256_R2
    call p256_mont_mul

    addi a0, s0, 64
    la   a1, p256_ONE_M
    li   a2, 8
    call p256_copy_words

    lw   s0,  8(sp)
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret
    .size p256_build_g_mont, .-p256_build_g_mont

/* ============================================================================
 * Public API: u32 mc_p256_pubkey(const u8 *priv32_be, u8 *pub64_be)
 * Returns 1 on success, 0 if priv == 0 or priv >= N.
 * ============================================================================ */
    .section .text.mc_p256_pubkey, "ax", @progbits
    .globl mc_p256_pubkey
    .balign 4
    .type mc_p256_pubkey, @function
mc_p256_pubkey:
    /* Stack layout (224 bytes):
     *   0..31    : d_fe (32B)
     *   32..127  : g_mont (96B)
     *   128..159 : out_x (32B)
     *   160..191 : out_y (32B)
     *   192..223 : saved ra, s0..s2
     */
    addi sp, sp, -224
    sw   ra, 220(sp)
    sw   s0, 216(sp)
    sw   s1, 212(sp)
    sw   s2, 208(sp)

    mv   s0, a0                 /* priv32_be */
    mv   s1, a1                 /* pub64_be */

    /* Validate 1 <= d < N */
    mv   a0, s0
    mv   a1, sp
    call p256_from_be

    mv   a0, sp
    call p256_is_zero
    bnez a0, .Lpk_fail

    mv   a0, sp
    la   a1, p256_N
    call p256_lt
    beqz a0, .Lpk_fail

    /* Build G in Montgomery form */
    addi a0, sp, 32
    call p256_build_g_mont

    /* [d]G -> (out_x, out_y) */
    mv   a0, s0
    addi a1, sp, 32
    addi a2, sp, 128
    addi a3, sp, 160
    call p256_scalar_mul
    beqz a0, .Lpk_fail

    /* Serialize X || Y big-endian */
    addi a0, sp, 128
    mv   a1, s1
    call p256_to_be
    addi a0, sp, 160
    addi a1, s1, 32
    call p256_to_be

    li   s2, 1
    j    .Lpk_done

.Lpk_fail:
    li   s2, 0

.Lpk_done:
    mv   a0, sp
    li   a1, 48
    call p256_zero_words

    mv   a0, s2
    lw   s2, 208(sp)
    lw   s1, 212(sp)
    lw   s0, 216(sp)
    lw   ra, 220(sp)
    addi sp, sp, 224
    ret
    .size mc_p256_pubkey, .-mc_p256_pubkey

/* ============================================================================
 * Public API:
 *   u32 mc_p256_ecdh(const u8 *priv32_be, const u8 *peer_pub64_be, u8 *dhkey32_be)
 * Returns 1 on success, 0 on any validation failure.
 * ============================================================================ */
    .section .text.mc_p256_ecdh, "ax", @progbits
    .globl mc_p256_ecdh
    .balign 4
    .type mc_p256_ecdh, @function
mc_p256_ecdh:
    /* Stack layout (384 bytes):
     *   0..31    : d_fe / tmp1 (32B)
     *   32..63   : px_fe (32B)
     *   64..95   : py_fe (32B)
     *   96..191  : pt_mont (96B: xm, ym, ONE_M)
     *   192..223 : tmp2 / lhs / own_x (32B)
     *   224..255 : tmp3 / rhs / own_y (32B)
     *   256..287 : tmp4 / x2 / sx (32B)
     *   288..319 : tmp5 / x3 / sy (32B)
     *   320..383 : saved ra, s0..s3
     */
    addi sp, sp, -384
    sw   ra, 380(sp)
    sw   s0, 376(sp)
    sw   s1, 372(sp)
    sw   s2, 368(sp)
    sw   s3, 364(sp)

    mv   s0, a0                 /* priv32_be */
    mv   s1, a1                 /* peer_pub64_be */
    mv   s2, a2                 /* dhkey32_be */

    /* 1. Validate private scalar: 1 <= d < N */
    mv   a0, s0
    mv   a1, sp
    call p256_from_be

    mv   a0, sp
    call p256_is_zero
    bnez a0, .Lecdh_fail

    mv   a0, sp
    la   a1, p256_N
    call p256_lt
    beqz a0, .Lecdh_fail

    /* 2. Reject Bluetooth DEBUG_PUBLIC_KEY (constant-time 64-byte compare) */
    mv   t0, s1
    la   t1, p256_DEBUG_PUBKEY
    li   t2, 64
    li   t3, 0
.Lecdh_dbg_cmp:
    lbu  t4, 0(t0)
    lbu  t5, 0(t1)
    xor  t4, t4, t5
    or   t3, t3, t4
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, .Lecdh_dbg_cmp
    beqz t3, .Lecdh_fail        /* peer == DEBUG_PUBLIC_KEY -> reject */

    /* 3. Parse peer coordinates and validate px < P, py < P, not (0, 0) */
    mv   a0, s1
    addi a1, sp, 32
    call p256_from_be

    addi a0, s1, 32
    addi a1, sp, 64
    call p256_from_be

    addi a0, sp, 32
    la   a1, p256_P
    call p256_lt
    beqz a0, .Lecdh_fail

    addi a0, sp, 64
    la   a1, p256_P
    call p256_lt
    beqz a0, .Lecdh_fail

    /* Explicit infinity (0, 0) check */
    addi a0, sp, 32
    call p256_is_zero
    mv   s3, a0
    addi a0, sp, 64
    call p256_is_zero
    and  a0, a0, s3
    bnez a0, .Lecdh_fail

    /* 4. Convert peer point to Montgomery form at sp+96 (xm, ym, ONE_M) */
    addi a0, sp, 96
    addi a1, sp, 32
    la   a2, p256_R2
    call p256_mont_mul

    addi a0, sp, 128
    addi a1, sp, 64
    la   a2, p256_R2
    call p256_mont_mul

    addi a0, sp, 160
    la   a1, p256_ONE_M
    li   a2, 8
    call p256_copy_words

    /* 5. On-curve check: y^2 == x^3 - 3x + b (mod p) in Montgomery form */
    /* lhs (sp+192) = ym * ym */
    addi a0, sp, 192
    addi a1, sp, 128
    addi a2, sp, 128
    call p256_mont_mul

    /* x2 (sp+256) = xm * xm */
    addi a0, sp, 256
    addi a1, sp, 96
    addi a2, sp, 96
    call p256_mont_mul

    /* x3 (sp+288) = x2 * xm */
    addi a0, sp, 288
    addi a1, sp, 256
    addi a2, sp, 96
    call p256_mont_mul

    /* tmp (sp+224) = 3*xm = (xm + xm) + xm */
    addi a0, sp, 224
    addi a1, sp, 96
    addi a2, sp, 96
    call p256_fe_add
    addi a0, sp, 224
    addi a1, sp, 224
    addi a2, sp, 96
    call p256_fe_add

    /* rhs (sp+224) = (x3 - 3*xm) + B_M */
    addi a0, sp, 224
    addi a1, sp, 288
    addi a2, sp, 224
    call p256_fe_sub
    addi a0, sp, 224
    addi a1, sp, 224
    la   a2, p256_B_M
    call p256_fe_add

    /* Compare lhs == rhs */
    addi a0, sp, 192
    addi a1, sp, 224
    call p256_fe_eq
    beqz a0, .Lecdh_fail

    /* 6. Reject own public key: compute [d]G and check (own_x, own_y) != (px, py).
     *    Reuse sp+192..287 temporarily for G_mont (96B) and sp+0 / sp+288 for own_x/own_y.
     */
    addi a0, sp, 192
    call p256_build_g_mont

    mv   a0, s0
    addi a1, sp, 192
    mv   a2, sp                 /* own_x -> sp+0 */
    addi a3, sp, 288            /* own_y -> sp+288 */
    call p256_scalar_mul
    beqz a0, .Lecdh_fail

    mv   a0, sp
    addi a1, sp, 32
    call p256_fe_eq
    mv   s3, a0
    addi a0, sp, 288
    addi a1, sp, 64
    call p256_fe_eq
    and  a0, a0, s3
    bnez a0, .Lecdh_fail        /* peer == own public key -> reject */

    /* 7. Compute shared point [d]Peer -> (sx at sp+256, sy at sp+288) */
    mv   a0, s0
    addi a1, sp, 96
    addi a2, sp, 256
    addi a3, sp, 288
    call p256_scalar_mul
    beqz a0, .Lecdh_fail

    /* 8. Output shared X coordinate big-endian */
    addi a0, sp, 256
    mv   a1, s2
    call p256_to_be

    li   s3, 1
    j    .Lecdh_done

.Lecdh_fail:
    li   s3, 0

.Lecdh_done:
    /* Zeroize all local key / point buffers (sp+0..319 = 80 words) */
    mv   a0, sp
    li   a1, 80
    call p256_zero_words

    mv   a0, s3
    lw   s3, 364(sp)
    lw   s2, 368(sp)
    lw   s1, 372(sp)
    lw   s0, 376(sp)
    lw   ra, 380(sp)
    addi sp, sp, 384
    ret
    .size mc_p256_ecdh, .-mc_p256_ecdh
