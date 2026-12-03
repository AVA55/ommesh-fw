/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) Constant-Time NIST P-256
 * (secp256r1) ECDH & Key Generation for BLE LE Secure Connections
 *
 * - 8x32-bit CIOS Montgomery arithmetic using Thumb-2 UMAAL (-p^-1 mod 2^32 == 1)
 * - Renes-Costello-Batina (2015) Algorithm 4 complete projective addition (a = -3)
 * - Constant-time 256-bit Montgomery ladder
 * - Validates scalar 1 <= d < N, peer coords < P, on-curve y^2 = x^3 - 3x + b,
 *   rejects infinity, own public key, and Bluetooth Core Spec DEBUG_PUBLIC_KEY.
 *
 * Exports:
 *   u32 mc_p256_pubkey(const u8 *priv32_be, u8 *pub64_be)           -> 1=ok, 0=err
 *   u32 mc_p256_ecdh(const u8 *priv32_be, const u8 *peer_pub64_be,
 *                    u8 *dhkey32_be)                               -> 1=ok, 0=err
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb

/* ============================================================================
 * Read-Only Curve Constants (little-endian 8x u32 words unless noted)
 * ============================================================================ */
    .section .rodata.p256_consts, "a", %progbits
    .balign 4

/* Prime p = 2^256 - 2^224 + 2^192 + 2^96 - 1 */
.Lp256_P:
    .word 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0x00000000
    .word 0x00000000, 0x00000000, 0x00000001, 0xFFFFFFFF

/* Group order n */
.Lp256_N:
    .word 0xFC632551, 0xF3B9CAC2, 0xA7179E84, 0xBCE6FAAD
    .word 0xFFFFFFFF, 0xFFFFFFFF, 0x00000000, 0xFFFFFFFF

/* p - 2 (Fermat inversion exponent) */
.Lp256_P_MINUS_2:
    .word 0xFFFFFFFD, 0xFFFFFFFF, 0xFFFFFFFF, 0x00000000
    .word 0x00000000, 0x00000000, 0x00000001, 0xFFFFFFFF

/* Montgomery 1 = 2^256 mod p */
.Lp256_ONE_M:
    .word 0x00000001, 0x00000000, 0x00000000, 0xFFFFFFFF
    .word 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFE, 0x00000000

/* Montgomery R^2 = 2^512 mod p */
.Lp256_R2:
    .word 0x00000003, 0x00000000, 0xFFFFFFFF, 0xFFFFFFFB
    .word 0xFFFFFFFE, 0xFFFFFFFF, 0xFFFFFFFD, 0x00000004

/* Curve parameter b in Montgomery form (b * R mod p) */
.Lp256_B_M:
    .word 0x29C4BDDF, 0xD89CDF62, 0x78843090, 0xACF005CD
    .word 0xF7212ED6, 0xE5A220AB, 0x04874834, 0xDC30061D

/* Base point Gx, Gy (standard form) */
.Lp256_GX:
    .word 0xD898C296, 0xF4A13945, 0x2DEB33A0, 0x77037D81
    .word 0x63A440F2, 0xF8BCE6E5, 0xE12C4247, 0x6B17D1F2

.Lp256_GY:
    .word 0x37BF51F5, 0xCBB64068, 0x6B315ECE, 0x2BCE3357
    .word 0x7C0F9E16, 0x8EE7EB4A, 0xFE1A7F9B, 0x4FE342E2

/* Standard integer 1 (for from_mont = mont_mul(a, 1)) */
.Lp256_FE_ONE:
    .word 0x00000001, 0x00000000, 0x00000000, 0x00000000
    .word 0x00000000, 0x00000000, 0x00000000, 0x00000000

/* Bluetooth Core Spec [Vol 3] Part H §2.3.5.6.1 DEBUG_PUBLIC_KEY (64B BE) */
.Lp256_DEBUG_PUB:
    .byte 0x20,0xb0,0x03,0xd2,0xf2,0x97,0xbe,0x2c,0x5e,0x2c,0x83,0xa7,0xe9,0xf9,0xa5,0xb9
    .byte 0xef,0xf4,0x91,0x11,0xac,0xf4,0xfd,0xdb,0xcc,0x03,0x01,0x48,0x0e,0x35,0x9d,0xe6
    .byte 0xdc,0x80,0x9c,0x49,0x65,0x2a,0xeb,0x6d,0x63,0x32,0x9a,0xbf,0x5a,0x52,0x15,0x5c
    .byte 0x76,0x63,0x45,0xc2,0x8f,0xed,0x30,0x24,0x74,0x1c,0x8e,0xd0,0x15,0x89,0xd2,0x8b

/* ============================================================================
 * Local Field & Utility Helpers
 * ============================================================================ */
    .section .text.p256_internal, "ax", %progbits

/* p256_copy_fe(u32 *dst, const u32 *src) */
    .thumb_func
    .type p256_copy_fe, %function
p256_copy_fe:
    ldr     r2, [r1, #0]
    ldr     r3, [r1, #4]
    str     r2, [r0, #0]
    str     r3, [r0, #4]
    ldr     r2, [r1, #8]
    ldr     r3, [r1, #12]
    str     r2, [r0, #8]
    str     r3, [r0, #12]
    ldr     r2, [r1, #16]
    ldr     r3, [r1, #20]
    str     r2, [r0, #16]
    str     r3, [r0, #20]
    ldr     r2, [r1, #24]
    ldr     r3, [r1, #28]
    str     r2, [r0, #24]
    str     r3, [r0, #28]
    bx      lr
    .size p256_copy_fe, .-p256_copy_fe

/* p256_from_be(u32 *dst_fe, const u8 *src32_be) — byte-safe BE -> 8x u32 LE */
    .thumb_func
    .type p256_from_be, %function
p256_from_be:
    push    {r4-r6, lr}
    add     r2, r0, #28             /* write w[7] down to w[0] */
.Lp256_fb_loop:
    ldrb    r3, [r1], #1
    ldrb    r4, [r1], #1
    ldrb    r5, [r1], #1
    ldrb    r6, [r1], #1
    orr     r3, r4, r3, lsl #8
    orr     r3, r5, r3, lsl #8
    orr     r3, r6, r3, lsl #8
    str     r3, [r2]
    subs    r2, r2, #4
    cmp     r2, r0
    bhs     .Lp256_fb_loop
    pop     {r4-r6, pc}
    .size p256_from_be, .-p256_from_be

/* p256_to_be(u8 *dst32_be, const u32 *src_fe) — 8x u32 LE -> byte-safe BE */
    .thumb_func
    .type p256_to_be, %function
p256_to_be:
    add     r2, r1, #28             /* read w[7] down to w[0] */
.Lp256_tb_loop:
    ldr     r3, [r2]
    lsr     r12, r3, #24
    strb    r12, [r0], #1
    lsr     r12, r3, #16
    strb    r12, [r0], #1
    lsr     r12, r3, #8
    strb    r12, [r0], #1
    strb    r3, [r0], #1
    subs    r2, r2, #4
    cmp     r2, r1
    bhs     .Lp256_tb_loop
    bx      lr
    .size p256_to_be, .-p256_to_be

/* p256_is_zero(const u32 *a) -> r0 (1 if zero, 0 otherwise) */
    .thumb_func
    .type p256_is_zero, %function
p256_is_zero:
    ldr     r2, [r0, #0]
    ldr     r3, [r0, #4]
    orr     r2, r2, r3
    ldr     r3, [r0, #8]
    orr     r2, r2, r3
    ldr     r3, [r0, #12]
    orr     r2, r2, r3
    ldr     r3, [r0, #16]
    orr     r2, r2, r3
    ldr     r3, [r0, #20]
    orr     r2, r2, r3
    ldr     r3, [r0, #24]
    orr     r2, r2, r3
    ldr     r3, [r0, #28]
    orr     r2, r2, r3
    clz     r0, r2
    lsrs    r0, r0, #5
    bx      lr
    .size p256_is_zero, .-p256_is_zero

/* p256_ct_memeq(const u8 *a, const u8 *b, u32 len) -> r0 (1 if eq, 0 if diff) */
    .thumb_func
    .type p256_ct_memeq, %function
p256_ct_memeq:
    push    {r4, lr}
    movs    r3, #0
.Lp256_meq_loop:
    cbz     r2, .Lp256_meq_done
    ldrb    r4, [r0], #1
    ldrb    r12, [r1], #1
    eor     r4, r4, r12
    orr     r3, r3, r4
    subs    r2, r2, #1
    b       .Lp256_meq_loop
.Lp256_meq_done:
    clz     r0, r3
    lsrs    r0, r0, #5
    pop     {r4, pc}
    .size p256_ct_memeq, .-p256_ct_memeq

/* p256_lt(const u32 *a, const u32 *b) -> r0 (constant-time 1 if a < b, 0 if a >= b) */
    .thumb_func
    .type p256_lt, %function
p256_lt:
    ldr     r2, [r0, #0];   ldr     r3, [r1, #0];   subs    r2, r2, r3
    ldr     r2, [r0, #4];   ldr     r3, [r1, #4];   sbcs    r2, r2, r3
    ldr     r2, [r0, #8];   ldr     r3, [r1, #8];   sbcs    r2, r2, r3
    ldr     r2, [r0, #12];  ldr     r3, [r1, #12];  sbcs    r2, r2, r3
    ldr     r2, [r0, #16];  ldr     r3, [r1, #16];  sbcs    r2, r2, r3
    ldr     r2, [r0, #20];  ldr     r3, [r1, #20];  sbcs    r2, r2, r3
    ldr     r2, [r0, #24];  ldr     r3, [r1, #24];  sbcs    r2, r2, r3
    ldr     r2, [r0, #28];  ldr     r3, [r1, #28];  sbcs    r2, r2, r3
    /* C=0 => borrow (a < b); C=1 => no borrow (a >= b) */
    mov     r0, #0
    adc     r0, r0, #0
    eor     r0, r0, #1
    bx      lr
    .size p256_lt, .-p256_lt

/* p256_reduce_p(u32 *dst, const u32 *a, u32 carry)
 * Constant-time conditional subtraction of P. Safe when dst == a. */
    .thumb_func
    .type p256_reduce_p, %function
p256_reduce_p:
    push    {r4-r7, lr}             /* 20 bytes */
    sub     sp, sp, #36             /* 32B sub[8] + 4B pad -> 56B (8B aligned) */

    mvn     r4, #0                  /* 0xFFFFFFFF */
    mov     r5, #0
    mov     r6, #1

    ldr     r3, [r1, #0];   subs    r7, r3, r4;     str     r7, [sp, #0]
    ldr     r3, [r1, #4];   sbcs    r7, r3, r4;     str     r7, [sp, #4]
    ldr     r3, [r1, #8];   sbcs    r7, r3, r4;     str     r7, [sp, #8]
    ldr     r3, [r1, #12];  sbcs    r7, r3, r5;     str     r7, [sp, #12]
    ldr     r3, [r1, #16];  sbcs    r7, r3, r5;     str     r7, [sp, #16]
    ldr     r3, [r1, #20];  sbcs    r7, r3, r5;     str     r7, [sp, #20]
    ldr     r3, [r1, #24];  sbcs    r7, r3, r6;     str     r7, [sp, #24]
    ldr     r3, [r1, #28];  sbcs    r7, r3, r4;     str     r7, [sp, #28]

    /* use_sub = (C == 1) || (carry != 0) -> mask = -use_sub */
    mov     r3, #0
    adc     r3, r3, #0              /* r3 = C (1 if a >= P) */
    orr     r3, r3, r2              /* r3 != 0 iff carry != 0 || a >= P */
    rsbs    r3, r3, #0              /* C=1 if r3==0, C=0 if r3!=0 */
    sbc     r3, r3, r3              /* mask = 0xFFFFFFFF if use_sub else 0 */

    mov     r2, sp
    movs    r6, #0
.Lp256_rp_blend:
    ldr     r4, [r1, r6]            /* a[i] */
    ldr     r5, [r2, r6]            /* sub[i] */
    eor     r5, r5, r4
    and     r5, r5, r3
    eor     r4, r4, r5              /* mask ? sub[i] : a[i] */
    str     r4, [r0, r6]
    adds    r6, r6, #4
    cmp     r6, #32
    bne     .Lp256_rp_blend

    add     sp, sp, #36
    pop     {r4-r7, pc}
    .size p256_reduce_p, .-p256_reduce_p

/* p256_fe_add(u32 *dst, const u32 *a, const u32 *b) — alias-safe */
    .thumb_func
    .type p256_fe_add, %function
p256_fe_add:
    ldr     r3, [r1, #0];   ldr     r12, [r2, #0];  adds    r3, r3, r12; str r3, [r0, #0]
    ldr     r3, [r1, #4];   ldr     r12, [r2, #4];  adcs    r3, r3, r12; str r3, [r0, #4]
    ldr     r3, [r1, #8];   ldr     r12, [r2, #8];  adcs    r3, r3, r12; str r3, [r0, #8]
    ldr     r3, [r1, #12];  ldr     r12, [r2, #12]; adcs    r3, r3, r12; str r3, [r0, #12]
    ldr     r3, [r1, #16];  ldr     r12, [r2, #16]; adcs    r3, r3, r12; str r3, [r0, #16]
    ldr     r3, [r1, #20];  ldr     r12, [r2, #20]; adcs    r3, r3, r12; str r3, [r0, #20]
    ldr     r3, [r1, #24];  ldr     r12, [r2, #24]; adcs    r3, r3, r12; str r3, [r0, #24]
    ldr     r3, [r1, #28];  ldr     r12, [r2, #28]; adcs    r3, r3, r12; str r3, [r0, #28]
    mov     r2, #0
    adc     r2, r2, #0              /* carry */
    mov     r1, r0
    b       p256_reduce_p
    .size p256_fe_add, .-p256_fe_add

/* p256_fe_sub(u32 *dst, const u32 *a, const u32 *b) — alias-safe */
    .thumb_func
    .type p256_fe_sub, %function
p256_fe_sub:
    ldr     r3, [r1, #0];   ldr     r12, [r2, #0];  subs    r3, r3, r12; str r3, [r0, #0]
    ldr     r3, [r1, #4];   ldr     r12, [r2, #4];  sbcs    r3, r3, r12; str r3, [r0, #4]
    ldr     r3, [r1, #8];   ldr     r12, [r2, #8];  sbcs    r3, r3, r12; str r3, [r0, #8]
    ldr     r3, [r1, #12];  ldr     r12, [r2, #12]; sbcs    r3, r3, r12; str r3, [r0, #12]
    ldr     r3, [r1, #16];  ldr     r12, [r2, #16]; sbcs    r3, r3, r12; str r3, [r0, #16]
    ldr     r3, [r1, #20];  ldr     r12, [r2, #20]; sbcs    r3, r3, r12; str r3, [r0, #20]
    ldr     r3, [r1, #24];  ldr     r12, [r2, #24]; sbcs    r3, r3, r12; str r3, [r0, #24]
    ldr     r3, [r1, #28];  ldr     r12, [r2, #28]; sbcs    r3, r3, r12; str r3, [r0, #28]
    /* C=0 => borrow => mask = 0xFFFFFFFF; C=1 => mask = 0 */
    sbc     r3, r3, r3
    mov     r1, #0                  /* P[3..5] & mask == 0 */
    and     r2, r3, #1              /* P[6] & mask == mask & 1 */
    ldr     r12, [r0, #0];  adds    r12, r12, r3;   str     r12, [r0, #0]
    ldr     r12, [r0, #4];  adcs    r12, r12, r3;   str     r12, [r0, #4]
    ldr     r12, [r0, #8];  adcs    r12, r12, r3;   str     r12, [r0, #8]
    ldr     r12, [r0, #12]; adcs    r12, r12, r1;   str     r12, [r0, #12]
    ldr     r12, [r0, #16]; adcs    r12, r12, r1;   str     r12, [r0, #16]
    ldr     r12, [r0, #20]; adcs    r12, r12, r1;   str     r12, [r0, #20]
    ldr     r12, [r0, #24]; adcs    r12, r12, r2;   str     r12, [r0, #24]
    ldr     r12, [r0, #28]; adcs    r12, r12, r3;   str     r12, [r0, #28]
    bx      lr
    .size p256_fe_sub, .-p256_fe_sub

/* p256_mont_mul(u32 *dst, const u32 *a, const u32 *b)
 * CIOS Montgomery multiplication: dst = a * b * R^-1 mod p using UMAAL.
 * Alias-safe (dst may equal a and/or b). */
    .thumb_func
    .type p256_mont_mul, %function
p256_mont_mul:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #44             /* t[9] at [sp+0..35], saved dst at [sp+36], pad [sp+40] -> 80B */

    str     r0, [sp, #36]           /* save dst */
    mov     r0, r1                  /* a */
    mov     r1, r2                  /* b */

    /* Zero t[0..8] */
    movs    r4, #0
    str     r4, [sp, #0]
    str     r4, [sp, #4]
    str     r4, [sp, #8]
    str     r4, [sp, #12]
    str     r4, [sp, #16]
    str     r4, [sp, #20]
    str     r4, [sp, #24]
    str     r4, [sp, #28]
    str     r4, [sp, #32]

    mov     r3, sp                  /* r3 = &t[0] */
    ldr     r10, =.Lp256_P          /* r10 = &P[0] */
    mov     r12, #0                 /* i_off = 0..28 */

.Lp256_mm_outer:
    ldr     r4, [r0, r12]           /* ai = a[i] */
    movs    r5, #0                  /* c = 0 */
    movs    r6, #0                  /* j_off = 0..28 */
.Lp256_mm_mul:
    ldr     r7, [r3, r6]            /* t[j] */
    ldr     r8, [r1, r6]            /* b[j] */
    umaal   r7, r5, r4, r8          /* r7:r5 = ai * b[j] + t[j] + c */
    str     r7, [r3, r6]
    adds    r6, r6, #4
    cmp     r6, #32
    bne     .Lp256_mm_mul

    /* t[8] += c, t9 = carry */
    ldr     r7, [r3, #32]
    mov     r11, #0
    adds    r7, r7, r5
    str     r7, [r3, #32]
    adc     r11, r11, #0

    /* Reduction step: m = t[0], c = (m + m*P[0]) >> 32 == m */
    ldr     r4, [r3, #0]
    mov     r5, r4
    movs    r6, #4                  /* j_off = 4..28 (j = 1..7) */
.Lp256_mm_red:
    ldr     r7, [r3, r6]            /* t[j] */
    ldr     r8, [r10, r6]           /* P[j] */
    umaal   r7, r5, r4, r8          /* r7:r5 = m * P[j] + t[j] + c */
    subs    r9, r6, #4
    str     r7, [r3, r9]            /* t[j-1] = r7 */
    adds    r6, r6, #4
    cmp     r6, #32
    bne     .Lp256_mm_red

    /* Final word: v = t[8] + c -> t[7] = lo, t[8] = t9 + hi */
    ldr     r7, [r3, #32]
    adds    r7, r7, r5
    str     r7, [r3, #28]
    adc     r11, r11, #0
    str     r11, [r3, #32]

    add     r12, r12, #4
    cmp     r12, #32
    bne     .Lp256_mm_outer

    ldr     r0, [sp, #36]           /* dst */
    mov     r1, sp                  /* t[0..7] */
    ldr     r2, [sp, #32]           /* carry = t[8] */
    bl      p256_reduce_p

    add     sp, sp, #44
    pop     {r4-r11, pc}
    .size p256_mont_mul, .-p256_mont_mul

/* p256_fe_inv(u32 *dst, const u32 *a) — a^(p-2) mod p in Montgomery form */
    .thumb_func
    .type p256_fe_inv, %function
p256_fe_inv:
    push    {r4-r8, lr}             /* 24 bytes */
    sub     sp, sp, #64             /* res[32] at sp+0, base[32] at sp+32 -> 88B */
    mov     r4, r0                  /* dst */
    mov     r5, r1                  /* a */

    /* res = ONE_M, base = a */
    mov     r0, sp
    ldr     r1, =.Lp256_ONE_M
    bl      p256_copy_fe
    add     r0, sp, #32
    mov     r1, r5
    bl      p256_copy_fe

    ldr     r5, =.Lp256_P_MINUS_2
    movs    r6, #0                  /* word offset 0..28 */
.Lp256_inv_word:
    ldr     r7, [r5, r6]
    movs    r8, #32                 /* 32 bits per word */
.Lp256_inv_bit:
    tst     r7, #1
    beq     .Lp256_inv_sq
    mov     r0, sp
    mov     r1, sp
    add     r2, sp, #32
    bl      p256_mont_mul
.Lp256_inv_sq:
    add     r0, sp, #32
    add     r1, sp, #32
    add     r2, sp, #32
    bl      p256_mont_mul
    lsrs    r7, r7, #1
    subs    r8, r8, #1
    bne     .Lp256_inv_bit

    adds    r6, r6, #4
    cmp     r6, #32
    bne     .Lp256_inv_word

    mov     r0, r4
    mov     r1, sp
    bl      p256_copy_fe

    add     sp, sp, #64
    pop     {r4-r8, pc}
    .size p256_fe_inv, .-p256_fe_inv

/* p256_point_add(Point *out, const Point *p1, const Point *p2)
 * Renes-Costello-Batina (2015) Algorithm 4 complete projective addition (a = -3).
 * Point = (X: +0, Y: +32, Z: +64) = 96 bytes. Alias-safe (out may equal p1 or p2). */
    .thumb_func
    .type p256_point_add, %function
p256_point_add:
    push    {r4-r8, lr}             /* 24 bytes */
    /* Stack locals (256 bytes, 24+256=280, 8B aligned):
     *   t0=+0, t1=+32, t2=+64, t3=+96, t4=+128, x3=+160, y3=+192, z3=+224 */
    sub     sp, sp, #256
    mov     r4, r0                  /* out */
    mov     r5, r1                  /* p1 */
    mov     r6, r2                  /* p2 */
    mov     r7, sp
    ldr     r8, =.Lp256_B_M

    /* 1. t0 = x1 * x2 */
    add     r0, r7, #0;   add r1, r5, #0;   add r2, r6, #0;   bl p256_mont_mul
    /* 2. t1 = y1 * y2 */
    add     r0, r7, #32;  add r1, r5, #32;  add r2, r6, #32;  bl p256_mont_mul
    /* 3. t2 = z1 * z2 */
    add     r0, r7, #64;  add r1, r5, #64;  add r2, r6, #64;  bl p256_mont_mul
    /* 4. t3 = x1 + y1 */
    add     r0, r7, #96;  add r1, r5, #0;   add r2, r5, #32;  bl p256_fe_add
    /* 5. t4 = x2 + y2 */
    add     r0, r7, #128; add r1, r6, #0;   add r2, r6, #32;  bl p256_fe_add
    /* 6. t3 = t3 * t4 */
    add     r0, r7, #96;  add r1, r7, #96;  add r2, r7, #128; bl p256_mont_mul
    /* 7. t4 = t0 + t1 */
    add     r0, r7, #128; add r1, r7, #0;   add r2, r7, #32;  bl p256_fe_add
    /* 8. t3 = t3 - t4 */
    add     r0, r7, #96;  add r1, r7, #96;  add r2, r7, #128; bl p256_fe_sub
    /* 9. t4 = y1 + z1 */
    add     r0, r7, #128; add r1, r5, #32;  add r2, r5, #64;  bl p256_fe_add
    /* 10. x3 = y2 + z2 */
    add     r0, r7, #160; add r1, r6, #32;  add r2, r6, #64;  bl p256_fe_add
    /* 11. t4 = t4 * x3 */
    add     r0, r7, #128; add r1, r7, #128; add r2, r7, #160; bl p256_mont_mul
    /* 12. x3 = t1 + t2 */
    add     r0, r7, #160; add r1, r7, #32;  add r2, r7, #64;  bl p256_fe_add
    /* 13. t4 = t4 - x3 */
    add     r0, r7, #128; add r1, r7, #128; add r2, r7, #160; bl p256_fe_sub
    /* 14. x3 = x1 + z1 */
    add     r0, r7, #160; add r1, r5, #0;   add r2, r5, #64;  bl p256_fe_add
    /* 15. y3 = x2 + z2 */
    add     r0, r7, #192; add r1, r6, #0;   add r2, r6, #64;  bl p256_fe_add
    /* 16. x3 = x3 * y3 */
    add     r0, r7, #160; add r1, r7, #160; add r2, r7, #192; bl p256_mont_mul
    /* 17. y3 = t0 + t2 */
    add     r0, r7, #192; add r1, r7, #0;   add r2, r7, #64;  bl p256_fe_add
    /* 18. y3 = x3 - y3 */
    add     r0, r7, #192; add r1, r7, #160; add r2, r7, #192; bl p256_fe_sub
    /* 19. z3 = B_M * t2 */
    add     r0, r7, #224; mov r1, r8;       add r2, r7, #64;  bl p256_mont_mul
    /* 20. x3 = y3 - z3 */
    add     r0, r7, #160; add r1, r7, #192; add r2, r7, #224; bl p256_fe_sub
    /* 21. z3 = x3 + x3 */
    add     r0, r7, #224; add r1, r7, #160; add r2, r7, #160; bl p256_fe_add
    /* 22. x3 = x3 + z3 */
    add     r0, r7, #160; add r1, r7, #160; add r2, r7, #224; bl p256_fe_add
    /* 23. z3 = t1 - x3 */
    add     r0, r7, #224; add r1, r7, #32;  add r2, r7, #160; bl p256_fe_sub
    /* 24. x3 = t1 + x3 */
    add     r0, r7, #160; add r1, r7, #32;  add r2, r7, #160; bl p256_fe_add
    /* 25. y3 = B_M * y3 */
    add     r0, r7, #192; mov r1, r8;       add r2, r7, #192; bl p256_mont_mul
    /* 26. t1 = t2 + t2 */
    add     r0, r7, #32;  add r1, r7, #64;  add r2, r7, #64;  bl p256_fe_add
    /* 27. t2 = t1 + t2 */
    add     r0, r7, #64;  add r1, r7, #32;  add r2, r7, #64;  bl p256_fe_add
    /* 28. y3 = y3 - t2 */
    add     r0, r7, #192; add r1, r7, #192; add r2, r7, #64;  bl p256_fe_sub
    /* 29. y3 = y3 - t0 */
    add     r0, r7, #192; add r1, r7, #192; add r2, r7, #0;   bl p256_fe_sub
    /* 30. t1 = y3 + y3 */
    add     r0, r7, #32;  add r1, r7, #192; add r2, r7, #192; bl p256_fe_add
    /* 31. y3 = t1 + y3 */
    add     r0, r7, #192; add r1, r7, #32;  add r2, r7, #192; bl p256_fe_add
    /* 32. t1 = t0 + t0 */
    add     r0, r7, #32;  add r1, r7, #0;   add r2, r7, #0;   bl p256_fe_add
    /* 33. t0 = t1 + t0 */
    add     r0, r7, #0;   add r1, r7, #32;  add r2, r7, #0;   bl p256_fe_add
    /* 34. t0 = t0 - t2 */
    add     r0, r7, #0;   add r1, r7, #0;   add r2, r7, #64;  bl p256_fe_sub
    /* 35. t1 = t4 * y3 */
    add     r0, r7, #32;  add r1, r7, #128; add r2, r7, #192; bl p256_mont_mul
    /* 36. t2 = t0 * y3 */
    add     r0, r7, #64;  add r1, r7, #0;   add r2, r7, #192; bl p256_mont_mul
    /* 37. y3 = x3 * z3 */
    add     r0, r7, #192; add r1, r7, #160; add r2, r7, #224; bl p256_mont_mul
    /* 38. y3 = y3 + t2 */
    add     r0, r7, #192; add r1, r7, #192; add r2, r7, #64;  bl p256_fe_add
    /* 39. x3 = t3 * x3 */
    add     r0, r7, #160; add r1, r7, #96;  add r2, r7, #160; bl p256_mont_mul
    /* 40. x3 = x3 - t1 */
    add     r0, r7, #160; add r1, r7, #160; add r2, r7, #32;  bl p256_fe_sub
    /* 41. z3 = t4 * z3 */
    add     r0, r7, #224; add r1, r7, #128; add r2, r7, #224; bl p256_mont_mul
    /* 42. t1 = t3 * t0 */
    add     r0, r7, #32;  add r1, r7, #96;  add r2, r7, #0;   bl p256_mont_mul
    /* 43. z3 = z3 + t1 */
    add     r0, r7, #224; add r1, r7, #224; add r2, r7, #32;  bl p256_fe_add

    /* Write (x3, y3, z3) to out */
    add     r0, r4, #0;   add r1, r7, #160; bl p256_copy_fe
    add     r0, r4, #32;  add r1, r7, #192; bl p256_copy_fe
    add     r0, r4, #64;  add r1, r7, #224; bl p256_copy_fe

    add     sp, sp, #256
    pop     {r4-r8, pc}
    .size p256_point_add, .-p256_point_add

/* p256_cswap(Point *a, Point *b, u32 swap_bit) — constant-time 96-byte swap */
    .thumb_func
    .type p256_cswap, %function
p256_cswap:
    push    {r4-r5, lr}
    rsb     r2, r2, #0              /* mask = 0xFFFFFFFF if swap==1 else 0 */
    movs    r3, #24                 /* 24 words = 96 bytes */
.Lp256_cswap_loop:
    ldr     r4, [r0]
    ldr     r5, [r1]
    eor     r12, r4, r5
    and     r12, r12, r2
    eor     r4, r4, r12
    eor     r5, r5, r12
    str     r4, [r0], #4
    str     r5, [r1], #4
    subs    r3, r3, #1
    bne     .Lp256_cswap_loop
    pop     {r4-r5, pc}
    .size p256_cswap, .-p256_cswap

/* p256_scalar_mul(u32 *out_x_std, u32 *out_y_std, const u8 *k_be32, const Point *pt_mont)
 * Returns r0 = 1 if Z != 0 (valid affine point), 0 if infinity.
 * Constant-time 256-bit Montgomery ladder. */
    .thumb_func
    .type p256_scalar_mul, %function
p256_scalar_mul:
    push    {r4-r10, lr}            /* 32 bytes */
    /* Stack layout (224 bytes -> 32+224=256, 8B aligned):
     *   [sp+0..95]    r0 (Point = 96B)
     *   [sp+96..191]  r1 (Point = 96B)
     *   [sp+192..223] zi / tmp (32B) */
    sub     sp, sp, #224
    mov     r4, r0                  /* out_x_std */
    mov     r5, r1                  /* out_y_std */
    mov     r6, r2                  /* k_be32 */
    mov     r7, r3                  /* pt_mont */

    /* Initialize r0 = (0, ONE_M, 0) (point at infinity) */
    movs    r0, #0
    mov     r1, sp
    movs    r2, #24
.Lp256_sm_zero:
    str     r0, [r1], #4
    subs    r2, r2, #1
    bne     .Lp256_sm_zero
    add     r0, sp, #32
    ldr     r1, =.Lp256_ONE_M
    bl      p256_copy_fe

    /* Initialize r1 = pt_mont */
    add     r0, sp, #96
    add     r1, r7, #0
    bl      p256_copy_fe
    add     r0, sp, #128
    add     r1, r7, #32
    bl      p256_copy_fe
    add     r0, sp, #160
    add     r1, r7, #64
    bl      p256_copy_fe

    /* Loop 32 bytes MSB first, 8 bits MSB first */
    movs    r7, #0                  /* byte_idx = 0..31 */
.Lp256_sm_byte:
    ldrb    r8, [r6, r7]
    movs    r9, #7                  /* bit = 7 down to 0 */
.Lp256_sm_bit:
    lsr     r10, r8, r9
    and     r10, r10, #1

    mov     r0, sp
    add     r1, sp, #96
    mov     r2, r10
    bl      p256_cswap

    add     r0, sp, #96             /* r1 = r0 + r1 */
    mov     r1, sp
    add     r2, sp, #96
    bl      p256_point_add

    mov     r0, sp                  /* r0 = r0 + r0 */
    mov     r1, sp
    mov     r2, sp
    bl      p256_point_add

    mov     r0, sp
    add     r1, sp, #96
    mov     r2, r10
    bl      p256_cswap

    subs    r9, r9, #1
    bpl     .Lp256_sm_bit

    adds    r7, r7, #1
    cmp     r7, #32
    bne     .Lp256_sm_byte

    /* Check r0.Z != 0 */
    add     r0, sp, #64
    bl      p256_is_zero
    eor     r7, r0, #1              /* r7 = 1 if Z != 0, 0 if Z == 0 */

    /* zi = fe_inv(r0.Z) */
    add     r0, sp, #192
    add     r1, sp, #64
    bl      p256_fe_inv

    /* out_x_std = from_mont(mont_mul(r0.X, zi)) */
    mov     r0, r4
    mov     r1, sp
    add     r2, sp, #192
    bl      p256_mont_mul
    mov     r0, r4
    mov     r1, r4
    ldr     r2, =.Lp256_FE_ONE
    bl      p256_mont_mul

    /* out_y_std = from_mont(mont_mul(r0.Y, zi)) */
    mov     r0, r5
    add     r1, sp, #32
    add     r2, sp, #192
    bl      p256_mont_mul
    mov     r0, r5
    mov     r1, r5
    ldr     r2, =.Lp256_FE_ONE
    bl      p256_mont_mul

    /* Zeroize stack workspace */
    movs    r0, #0
    mov     r1, sp
    movs    r2, #56                 /* 224 / 4 words */
.Lp256_sm_scrub:
    str     r0, [r1], #4
    subs    r2, r2, #1
    bne     .Lp256_sm_scrub

    mov     r0, r7
    add     sp, sp, #224
    pop     {r4-r10, pc}
    .size p256_scalar_mul, .-p256_scalar_mul

/* p256_validate_scalar(const u8 *priv32_be) -> r0 (1 if 1 <= d < N, else 0) */
    .thumb_func
    .type p256_validate_scalar, %function
p256_validate_scalar:
    push    {r4, lr}                /* 8 bytes */
    sub     sp, sp, #32             /* 32B scalar words */
    mov     r1, r0
    mov     r0, sp
    bl      p256_from_be

    mov     r0, sp
    bl      p256_is_zero
    mov     r4, r0                  /* r4 = 1 if zero */

    mov     r0, sp
    ldr     r1, =.Lp256_N
    bl      p256_lt                 /* r0 = 1 if d < N */

    /* Scrub stack copy of scalar */
    movs    r1, #0
    str     r1, [sp, #0]
    str     r1, [sp, #4]
    str     r1, [sp, #8]
    str     r1, [sp, #12]
    str     r1, [sp, #16]
    str     r1, [sp, #20]
    str     r1, [sp, #24]
    str     r1, [sp, #28]

    /* Valid iff !is_zero && (d < N) */
    eor     r4, r4, #1
    and     r0, r0, r4
    add     sp, sp, #32
    pop     {r4, pc}
    .size p256_validate_scalar, .-p256_validate_scalar

/* p256_load_G_mont(Point *out_G_mont) — writes (to_mont(GX), to_mont(GY), ONE_M) */
    .thumb_func
    .type p256_load_G_mont, %function
p256_load_G_mont:
    push    {r4-r5, lr}
    sub     sp, sp, #4              /* 16B aligned */
    mov     r4, r0
    ldr     r5, =.Lp256_R2

    add     r0, r4, #0
    ldr     r1, =.Lp256_GX
    mov     r2, r5
    bl      p256_mont_mul

    add     r0, r4, #32
    ldr     r1, =.Lp256_GY
    mov     r2, r5
    bl      p256_mont_mul

    add     r0, r4, #64
    ldr     r1, =.Lp256_ONE_M
    bl      p256_copy_fe

    add     sp, sp, #4
    pop     {r4-r5, pc}
    .size p256_load_G_mont, .-p256_load_G_mont

/* ============================================================================
 * Public API:
 * u32 mc_p256_pubkey(const u8 *priv32_be, u8 *pub64_be) -> 1=ok, 0=err
 * ============================================================================ */
    .section .text.mc_p256_pubkey, "ax", %progbits
    .global mc_p256_pubkey
    .thumb_func
    .type mc_p256_pubkey, %function
mc_p256_pubkey:
    push    {r4-r5, lr}             /* 12 bytes */
    /* Stack (164 bytes -> 12+164=176, 8B aligned):
     *   [sp+0..95]    G_mont (96B)
     *   [sp+96..127]  out_x (32B)
     *   [sp+128..159] out_y (32B)
     *   [sp+160..163] pad */
    sub     sp, sp, #164
    mov     r4, r0                  /* priv32_be */
    mov     r5, r1                  /* pub64_be */

    mov     r0, r4
    bl      p256_validate_scalar
    cbz     r0, .Lp256_pk_fail

    mov     r0, sp
    bl      p256_load_G_mont

    add     r0, sp, #96             /* out_x */
    add     r1, sp, #128            /* out_y */
    mov     r2, r4                  /* priv32_be */
    mov     r3, sp                  /* G_mont */
    bl      p256_scalar_mul
    cbz     r0, .Lp256_pk_fail

    mov     r0, r5                  /* pub64_be[0..31] */
    add     r1, sp, #96
    bl      p256_to_be

    add     r0, r5, #32             /* pub64_be[32..63] */
    add     r1, sp, #128
    bl      p256_to_be

    movs    r0, #1
    add     sp, sp, #164
    pop     {r4-r5, pc}

.Lp256_pk_fail:
    movs    r0, #0
    add     sp, sp, #164
    pop     {r4-r5, pc}
    .size mc_p256_pubkey, .-mc_p256_pubkey

/* ============================================================================
 * Public API:
 * u32 mc_p256_ecdh(const u8 *priv32_be, const u8 *peer_pub64_be,
 *                  u8 *dhkey32_be) -> 1=ok, 0=err
 *
 * Validates:
 *   1. 1 <= priv < N
 *   2. peer_pub64_be != DEBUG_PUBLIC_KEY
 *   3. peer_x < P and peer_y < P (and rejects infinity / (0,0))
 *   4. peer_y^2 == peer_x^3 - 3*peer_x + b (mod p)
 *   5. peer_pub64_be != [priv]G (rejects own public key reflected back)
 * ============================================================================ */
    .section .text.mc_p256_ecdh, "ax", %progbits
    .global mc_p256_ecdh
    .thumb_func
    .type mc_p256_ecdh, %function
mc_p256_ecdh:
    push    {r4-r6, lr}             /* 16 bytes */
    /* Stack (288 bytes -> 16+288=304, 8B aligned):
     *   [sp+0..95]    peer_mont (Point: xm=+0, ym=+32, ONE_M=+64)
     *   [sp+96..127]  tmp0 / sx / lhs (32B)
     *   [sp+128..159] tmp1 / sy / rhs (32B)
     *   [sp+160..191] tmp2 / own_x (32B)
     *   [sp+192..287] G_mont / own_pub64 (96B) */
    sub     sp, sp, #288
    mov     r4, r0                  /* priv32_be */
    mov     r5, r1                  /* peer_pub64_be */
    mov     r6, r2                  /* dhkey32_be */

    /* 1. Validate secret scalar 1 <= d < N */
    mov     r0, r4
    bl      p256_validate_scalar
    cmp     r0, #0
    beq     .Lp256_ecdh_fail

    /* 2. Reject Bluetooth Core Spec DEBUG_PUBLIC_KEY */
    mov     r0, r5
    ldr     r1, =.Lp256_DEBUG_PUB
    movs    r2, #64
    bl      p256_ct_memeq
    cmp     r0, #0
    bne     .Lp256_ecdh_fail

    /* 3. Parse peer (x, y) and validate x < P && y < P */
    add     r0, sp, #96             /* x */
    mov     r1, r5
    bl      p256_from_be
    add     r0, sp, #128            /* y */
    add     r1, r5, #32
    bl      p256_from_be

    add     r0, sp, #96
    ldr     r1, =.Lp256_P
    bl      p256_lt
    cmp     r0, #0
    beq     .Lp256_ecdh_fail

    add     r0, sp, #128
    ldr     r1, =.Lp256_P
    bl      p256_lt
    cmp     r0, #0
    beq     .Lp256_ecdh_fail

    /* Convert peer (x, y) into Montgomery form in [sp+0..95] */
    add     r0, sp, #0              /* xm */
    add     r1, sp, #96
    ldr     r2, =.Lp256_R2
    bl      p256_mont_mul

    add     r0, sp, #32             /* ym */
    add     r1, sp, #128
    ldr     r2, =.Lp256_R2
    bl      p256_mont_mul

    add     r0, sp, #64             /* zm = ONE_M */
    ldr     r1, =.Lp256_ONE_M
    bl      p256_copy_fe

    /* 4. Check on-curve: ym^2 == xm^3 - 3*xm + B_M (mod p)
     *    Note: (0,0) fails because 0 != B_M. */
    add     r0, sp, #96             /* lhs = ym^2 */
    add     r1, sp, #32
    add     r2, sp, #32
    bl      p256_mont_mul

    add     r0, sp, #128            /* x2 = xm^2 */
    add     r1, sp, #0
    add     r2, sp, #0
    bl      p256_mont_mul

    add     r0, sp, #128            /* x3 = x2 * xm */
    add     r1, sp, #128
    add     r2, sp, #0
    bl      p256_mont_mul

    add     r0, sp, #160            /* 2*xm */
    add     r1, sp, #0
    add     r2, sp, #0
    bl      p256_fe_add

    add     r0, sp, #160            /* 3*xm */
    add     r1, sp, #160
    add     r2, sp, #0
    bl      p256_fe_add

    add     r0, sp, #128            /* x3 - 3*xm */
    add     r1, sp, #128
    add     r2, sp, #160
    bl      p256_fe_sub

    add     r0, sp, #128            /* rhs = x3 - 3*xm + B_M */
    add     r1, sp, #128
    ldr     r2, =.Lp256_B_M
    bl      p256_fe_add

    add     r0, sp, #96             /* lhs */
    add     r1, sp, #128            /* rhs */
    movs    r2, #32
    bl      p256_ct_memeq
    cbz     r0, .Lp256_ecdh_fail

    /* 5. Reject own public key reflected back: peer != [priv]G */
    add     r0, sp, #192
    bl      p256_load_G_mont

    add     r0, sp, #96             /* own_x */
    add     r1, sp, #128            /* own_y */
    mov     r2, r4
    add     r3, sp, #192            /* G_mont */
    bl      p256_scalar_mul
    cbz     r0, .Lp256_ecdh_fail

    add     r0, sp, #192            /* own_pub64_be[0..31] */
    add     r1, sp, #96
    bl      p256_to_be
    add     r0, sp, #224            /* own_pub64_be[32..63] */
    add     r1, sp, #128
    bl      p256_to_be

    mov     r0, r5
    add     r1, sp, #192
    movs    r2, #64
    bl      p256_ct_memeq
    cbnz    r0, .Lp256_ecdh_fail

    /* 6. Compute shared point [priv] * peer */
    add     r0, sp, #96             /* sx */
    add     r1, sp, #128            /* sy */
    mov     r2, r4                  /* priv32_be */
    mov     r3, sp                  /* peer_mont */
    bl      p256_scalar_mul
    cbz     r0, .Lp256_ecdh_fail

    /* Write shared X coordinate big-endian */
    mov     r0, r6
    add     r1, sp, #96
    bl      p256_to_be

    movs    r4, #1
    b       .Lp256_ecdh_exit

.Lp256_ecdh_fail:
    movs    r4, #0

.Lp256_ecdh_exit:
    /* Scrub sensitive stack memory */
    movs    r0, #0
    mov     r1, sp
    movs    r2, #72                 /* 288 / 4 words */
.Lp256_ecdh_scrub:
    str     r0, [r1], #4
    subs    r2, r2, #1
    bne     .Lp256_ecdh_scrub

    mov     r0, r4
    add     sp, sp, #288
    pop     {r4-r6, pc}
    .size mc_p256_ecdh, .-mc_p256_ecdh
