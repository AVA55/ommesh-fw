/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) Ed25519 & X25519
 * Curve25519 (F_{2^255-19}) + Extended Twisted Edwards + Montgomery Ladder
 * Exact compatibility with RFC 8032, RFC 7748, orlp/ed25519, and meshcore_rust.
 *
 * Internal field element representation:
 *   8 x u32 little-endian limbs (32 bytes, 4-byte aligned), value in [0, 2^256-1]
 *   reduced modulo p = 2^255 - 19 using 2^256 == 38 (mod p).
 *
 * Internal extended Twisted Edwards point (128 bytes, 4-byte aligned):
 *   +0   X (32B)
 *   +32  Y (32B)
 *   +64  Z (32B)
 *   +96  T (32B)    where x = X/Z, y = Y/Z, x*y = T/Z
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb

/* ============================================================================
 * Read-Only Curve & Scalar Constants
 * ============================================================================ */
#include "rodata/ed25519_consts.inc"

    .section .rodata.ed25519_consts, "a", %progbits
    .balign 4
.Lfe_zero:   MC_ED25519_FE_ZERO
.Lfe_one:    MC_ED25519_FE_ONE
.Lfe_d:      MC_ED25519_FE_D
.Lfe_2d:     MC_ED25519_FE_2D
.Lfe_sqrtm1: MC_ED25519_FE_SQRTM1
.Lfe_a24:    MC_ED25519_FE_A24
.Led_base_B: MC_ED25519_BASE_B
.Lsc_L:      MC_ED25519_SC_L

/* ============================================================================
 * Field Arithmetic over F_{2^255 - 19}
 * ============================================================================ */

/* fe_copy(u32 *dst, const u32 *src) */
    .section .text.ed25519_fe, "ax", %progbits
    .thumb_func
    .type fe_copy, %function
fe_copy:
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
    .size fe_copy, .-fe_copy

/* fe_from_bytes(u32 *dst8, const u8 *src32) — byte-safe LE load */
    .thumb_func
    .type fe_from_bytes, %function
fe_from_bytes:
    push    {r4-r7, lr}
    movs    r2, #8
.Lfe_fb_loop:
    ldrb    r3, [r1], #1
    ldrb    r4, [r1], #1
    ldrb    r5, [r1], #1
    ldrb    r6, [r1], #1
    orr     r3, r3, r4, lsl #8
    orr     r3, r3, r5, lsl #16
    orr     r3, r3, r6, lsl #24
    str     r3, [r0], #4
    subs    r2, r2, #1
    bne     .Lfe_fb_loop
    pop     {r4-r7, pc}
    .size fe_from_bytes, .-fe_from_bytes

/* fe_to_bytes(u8 *dst32, const u32 *src8) — byte-safe LE store */
    .thumb_func
    .type fe_to_bytes, %function
fe_to_bytes:
    movs    r2, #8
.Lfe_tb_loop:
    ldr     r3, [r1], #4
    strb    r3, [r0], #1
    lsrs    r3, r3, #8
    strb    r3, [r0], #1
    lsrs    r3, r3, #8
    strb    r3, [r0], #1
    lsrs    r3, r3, #8
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lfe_tb_loop
    bx      lr
    .size fe_to_bytes, .-fe_to_bytes

/* fe_add(u32 *out, const u32 *a, const u32 *b) — mod p, result in [0, 2^256-1] */
    .thumb_func
    .type fe_add, %function
fe_add:
    push    {r4-r11, lr}
    ldr     r4,  [r1, #0]
    ldr     r12, [r2, #0]
    adds    r4, r4, r12
    ldr     r5,  [r1, #4]
    ldr     r12, [r2, #4]
    adcs    r5, r5, r12
    ldr     r6,  [r1, #8]
    ldr     r12, [r2, #8]
    adcs    r6, r6, r12
    ldr     r7,  [r1, #12]
    ldr     r12, [r2, #12]
    adcs    r7, r7, r12
    ldr     r8,  [r1, #16]
    ldr     r12, [r2, #16]
    adcs    r8, r8, r12
    ldr     r9,  [r1, #20]
    ldr     r12, [r2, #20]
    adcs    r9, r9, r12
    ldr     r10, [r1, #24]
    ldr     r12, [r2, #24]
    adcs    r10, r10, r12
    ldr     r11, [r1, #28]
    ldr     r12, [r2, #28]
    adcs    r11, r11, r12

    /* Fold carry: C=1 -> add 38, C=0 -> add 0 */
    movs    r3, #38
    sbc     r12, r12, r12           /* C=1 -> 0, C=0 -> -1 */
    bic     r12, r3, r12            /* C=1 -> 38, C=0 -> 0 */
    adds    r4, r4, r12
    adcs    r5, r5, #0
    adcs    r6, r6, #0
    adcs    r7, r7, #0
    adcs    r8, r8, #0
    adcs    r9, r9, #0
    adcs    r10, r10, #0
    adcs    r11, r11, #0

    /* Second carry fold (guaranteed no carry out of r4) */
    sbc     r12, r12, r12
    bic     r12, r3, r12
    add     r4, r4, r12

    str     r4,  [r0, #0]
    str     r5,  [r0, #4]
    str     r6,  [r0, #8]
    str     r7,  [r0, #12]
    str     r8,  [r0, #16]
    str     r9,  [r0, #20]
    str     r10, [r0, #24]
    str     r11, [r0, #28]
    pop     {r4-r11, pc}
    .size fe_add, .-fe_add

/* fe_sub(u32 *out, const u32 *a, const u32 *b) — mod p, result in [0, 2^256-1] */
    .thumb_func
    .type fe_sub, %function
fe_sub:
    push    {r4-r11, lr}
    ldr     r4,  [r1, #0]
    ldr     r12, [r2, #0]
    subs    r4, r4, r12
    ldr     r5,  [r1, #4]
    ldr     r12, [r2, #4]
    sbcs    r5, r5, r12
    ldr     r6,  [r1, #8]
    ldr     r12, [r2, #8]
    sbcs    r6, r6, r12
    ldr     r7,  [r1, #12]
    ldr     r12, [r2, #12]
    sbcs    r7, r7, r12
    ldr     r8,  [r1, #16]
    ldr     r12, [r2, #16]
    sbcs    r8, r8, r12
    ldr     r9,  [r1, #20]
    ldr     r12, [r2, #20]
    sbcs    r9, r9, r12
    ldr     r10, [r1, #24]
    ldr     r12, [r2, #24]
    sbcs    r10, r10, r12
    ldr     r11, [r1, #28]
    ldr     r12, [r2, #28]
    sbcs    r11, r11, r12

    /* Fold borrow: C=0 -> sub 38, C=1 -> sub 0 */
    sbc     r12, r12, r12           /* C=1 -> 0, C=0 -> -1 */
    and     r12, r12, #38           /* C=1 -> 0, C=0 -> 38 */
    subs    r4, r4, r12
    sbcs    r5, r5, #0
    sbcs    r6, r6, #0
    sbcs    r7, r7, #0
    sbcs    r8, r8, #0
    sbcs    r9, r9, #0
    sbcs    r10, r10, #0
    sbcs    r11, r11, #0

    /* Second borrow fold (guaranteed no borrow out of r4) */
    sbc     r12, r12, r12
    and     r12, r12, #38
    sub     r4, r4, r12

    str     r4,  [r0, #0]
    str     r5,  [r0, #4]
    str     r6,  [r0, #8]
    str     r7,  [r0, #12]
    str     r8,  [r0, #16]
    str     r9,  [r0, #20]
    str     r10, [r0, #24]
    str     r11, [r0, #28]
    pop     {r4-r11, pc}
    .size fe_sub, .-fe_sub

/* fe_neg(u32 *out, const u32 *a) */
    .thumb_func
    .type fe_neg, %function
fe_neg:
    mov     r2, r1
    ldr     r1, =.Lfe_zero
    b       fe_sub
    .size fe_neg, .-fe_neg

/* fe_mul(u32 *out, const u32 *a, const u32 *b) — 8x8 UMAAL + 2^256 == 38 reduction */
    .thumb_func
    .type fe_mul, %function
fe_mul:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #76             /* [sp+0..63]=t[16], [sp+64]=out (36+76=112, 8B aligned) */
    str     r0, [sp, #64]

    /* Zero t[0..7] */
    movs    r0, #0
    str     r0, [sp, #0]
    str     r0, [sp, #4]
    str     r0, [sp, #8]
    str     r0, [sp, #12]
    str     r0, [sp, #16]
    str     r0, [sp, #20]
    str     r0, [sp, #24]
    str     r0, [sp, #28]

    /* Load b[0..7] into r4..r11 */
    ldr     r4,  [r2, #0]
    ldr     r5,  [r2, #4]
    ldr     r6,  [r2, #8]
    ldr     r7,  [r2, #12]
    ldr     r8,  [r2, #16]
    ldr     r9,  [r2, #20]
    ldr     r10, [r2, #24]
    ldr     r11, [r2, #28]

    mov     r0, sp                  /* &t[i] */
    movs    r12, #8                 /* i = 8..1 */

.Lfe_mul_outer:
    ldr     r2, [r1], #4            /* ai = a[i] */
    movs    r3, #0                  /* carry = 0 */

    ldr     lr, [r0, #0]
    umaal   lr, r3, r2, r4
    str     lr, [r0, #0]

    ldr     lr, [r0, #4]
    umaal   lr, r3, r2, r5
    str     lr, [r0, #4]

    ldr     lr, [r0, #8]
    umaal   lr, r3, r2, r6
    str     lr, [r0, #8]

    ldr     lr, [r0, #12]
    umaal   lr, r3, r2, r7
    str     lr, [r0, #12]

    ldr     lr, [r0, #16]
    umaal   lr, r3, r2, r8
    str     lr, [r0, #16]

    ldr     lr, [r0, #20]
    umaal   lr, r3, r2, r9
    str     lr, [r0, #20]

    ldr     lr, [r0, #24]
    umaal   lr, r3, r2, r10
    str     lr, [r0, #24]

    ldr     lr, [r0, #28]
    umaal   lr, r3, r2, r11
    str     lr, [r0, #28]

    str     r3, [r0, #32]           /* t[i+8] = carry */
    adds    r0, r0, #4
    subs    r12, r12, #1
    bne     .Lfe_mul_outer

    /* Reduce 512-bit t[0..15] -> u[0..7] = t[0..7] + 38 * t[8..15] */
    movs    r2, #38
    movs    r3, #0                  /* carry */
    ldr     r4,  [sp, #0]
    ldr     r0,  [sp, #32]
    umaal   r4,  r3, r0, r2
    ldr     r5,  [sp, #4]
    ldr     r0,  [sp, #36]
    umaal   r5,  r3, r0, r2
    ldr     r6,  [sp, #8]
    ldr     r0,  [sp, #40]
    umaal   r6,  r3, r0, r2
    ldr     r7,  [sp, #12]
    ldr     r0,  [sp, #44]
    umaal   r7,  r3, r0, r2
    ldr     r8,  [sp, #16]
    ldr     r0,  [sp, #48]
    umaal   r8,  r3, r0, r2
    ldr     r9,  [sp, #20]
    ldr     r0,  [sp, #52]
    umaal   r9,  r3, r0, r2
    ldr     r10, [sp, #24]
    ldr     r0,  [sp, #56]
    umaal   r10, r3, r0, r2
    ldr     r11, [sp, #28]
    ldr     r0,  [sp, #60]
    umaal   r11, r3, r0, r2

    /* Fold remaining carry r3 (<= 38): add r3 * 38 (<= 1444) */
    mul     r3, r3, r2
    adds    r4, r4, r3
    adcs    r5, r5, #0
    adcs    r6, r6, #0
    adcs    r7, r7, #0
    adcs    r8, r8, #0
    adcs    r9, r9, #0
    adcs    r10, r10, #0
    adcs    r11, r11, #0

    /* Final single-bit carry fold (guaranteed no carry out of r4) */
    sbc     r12, r12, r12
    bic     r12, r2, r12
    add     r4, r4, r12

    ldr     r0, [sp, #64]
    str     r4,  [r0, #0]
    str     r5,  [r0, #4]
    str     r6,  [r0, #8]
    str     r7,  [r0, #12]
    str     r8,  [r0, #16]
    str     r9,  [r0, #20]
    str     r10, [r0, #24]
    str     r11, [r0, #28]

    add     sp, sp, #76
    pop     {r4-r11, pc}
    .size fe_mul, .-fe_mul

/* fe_sq(u32 *out, const u32 *a) */
    .thumb_func
    .type fe_sq, %function
fe_sq:
    mov     r2, r1
    b       fe_mul
    .size fe_sq, .-fe_sq

/* fe_sq_n(u32 *out, const u32 *a, u32 n) — out = a^(2^n) mod p (n >= 1) */
    .thumb_func
    .type fe_sq_n, %function
fe_sq_n:
    push    {r4-r5, lr}
    sub     sp, sp, #4              /* 16 bytes -> 8B aligned */
    mov     r4, r0                  /* out */
    mov     r5, r2                  /* n */
    bl      fe_sq                   /* out = a^2 */
    subs    r5, r5, #1
    beq     .Lfe_sqn_done
.Lfe_sqn_loop:
    mov     r0, r4
    mov     r1, r4
    bl      fe_sq
    subs    r5, r5, #1
    bne     .Lfe_sqn_loop
.Lfe_sqn_done:
    add     sp, sp, #4
    pop     {r4-r5, pc}
    .size fe_sq_n, .-fe_sq_n

/* fe_reduce_canon(u32 *out, const u32 *a) — canonical reduction into [0, p-1] */
    .thumb_func
    .type fe_reduce_canon, %function
fe_reduce_canon:
    push    {r4-r11, lr}
    ldr     r4,  [r1, #0]
    ldr     r5,  [r1, #4]
    ldr     r6,  [r1, #8]
    ldr     r7,  [r1, #12]
    ldr     r8,  [r1, #16]
    ldr     r9,  [r1, #20]
    ldr     r10, [r1, #24]
    ldr     r11, [r1, #28]

    /* Step 1: fold bit 255 -> top*19; result guaranteed <= p + 37 < 2p */
    lsrs    r2, r11, #31            /* 0 or 1 */
    bic     r11, r11, #0x80000000
    movs    r3, #19
    mul     r2, r2, r3
    adds    r4, r4, r2
    adcs    r5, r5, #0
    adcs    r6, r6, #0
    adcs    r7, r7, #0
    adcs    r8, r8, #0
    adcs    r9, r9, #0
    adcs    r10, r10, #0
    adc     r11, r11, #0

    /* Step 2: compute t = a + 19; if bit 255 of t is 1, then a >= p and t - 2^255 = a - p */
    sub     sp, sp, #36             /* [sp+0..31]=t[8] (36+36=72, 8B aligned) */
    adds    r2, r4, #19
    str     r2, [sp, #0]
    adcs    r2, r5, #0
    str     r2, [sp, #4]
    adcs    r2, r6, #0
    str     r2, [sp, #8]
    adcs    r2, r7, #0
    str     r2, [sp, #12]
    adcs    r2, r8, #0
    str     r2, [sp, #16]
    adcs    r2, r9, #0
    str     r2, [sp, #20]
    adcs    r2, r10, #0
    str     r2, [sp, #24]
    adc     r2, r11, #0
    asr     r12, r2, #31            /* mask = -1 if a >= p, 0 if a < p */
    bic     r2, r2, #0x80000000     /* t7 - 2^255 */
    str     r2, [sp, #28]

    /* Constant-time select: out[i] = (t[i] & mask) | (a[i] & ~mask) */
    ldr     r3, [sp, #0]
    eor     r3, r3, r4
    and     r3, r3, r12
    eor     r4, r4, r3
    str     r4, [r0, #0]

    ldr     r3, [sp, #4]
    eor     r3, r3, r5
    and     r3, r3, r12
    eor     r5, r5, r3
    str     r5, [r0, #4]

    ldr     r3, [sp, #8]
    eor     r3, r3, r6
    and     r3, r3, r12
    eor     r6, r6, r3
    str     r6, [r0, #8]

    ldr     r3, [sp, #12]
    eor     r3, r3, r7
    and     r3, r3, r12
    eor     r7, r7, r3
    str     r7, [r0, #12]

    ldr     r3, [sp, #16]
    eor     r3, r3, r8
    and     r3, r3, r12
    eor     r8, r8, r3
    str     r8, [r0, #16]

    ldr     r3, [sp, #20]
    eor     r3, r3, r9
    and     r3, r3, r12
    eor     r9, r9, r3
    str     r9, [r0, #20]

    ldr     r3, [sp, #24]
    eor     r3, r3, r10
    and     r3, r3, r12
    eor     r10, r10, r3
    str     r10, [r0, #24]

    ldr     r3, [sp, #28]
    eor     r3, r3, r11
    and     r3, r3, r12
    eor     r11, r11, r3
    str     r11, [r0, #28]

    add     sp, sp, #36
    pop     {r4-r11, pc}
    .size fe_reduce_canon, .-fe_reduce_canon

/* fe_is_zero(const u32 *a) -> r0 (1 if a == 0 mod p, else 0) */
    .thumb_func
    .type fe_is_zero, %function
fe_is_zero:
    push    {lr}
    sub     sp, sp, #36             /* [sp+0..31]=tmp (4+36=40, 8B aligned) */
    mov     r1, r0
    mov     r0, sp
    bl      fe_reduce_canon
    ldr     r0, [sp, #0]
    ldr     r1, [sp, #4]
    orr     r0, r0, r1
    ldr     r1, [sp, #8]
    orr     r0, r0, r1
    ldr     r1, [sp, #12]
    orr     r0, r0, r1
    ldr     r1, [sp, #16]
    orr     r0, r0, r1
    ldr     r1, [sp, #20]
    orr     r0, r0, r1
    ldr     r1, [sp, #24]
    orr     r0, r0, r1
    ldr     r1, [sp, #28]
    orr     r0, r0, r1
    /* r0 == 0 -> 1, else 0 */
    clz     r0, r0
    lsrs    r0, r0, #5
    add     sp, sp, #36
    pop     {pc}
    .size fe_is_zero, .-fe_is_zero

/* fe_cswap(u32 *a, u32 *b, u32 swap) — swap in {0, 1} */
    .thumb_func
    .type fe_cswap, %function
fe_cswap:
    push    {r4-r6, lr}
    rsb     r2, r2, #0              /* mask = 0 or 0xFFFFFFFF */
    movs    r3, #0
.Lfe_cswap_loop:
    ldr     r4, [r0, r3]
    ldr     r5, [r1, r3]
    eor     r6, r4, r5
    and     r6, r6, r2
    eor     r4, r4, r6
    eor     r5, r5, r6
    str     r4, [r0, r3]
    str     r5, [r1, r3]
    adds    r3, r3, #4
    cmp     r3, #32
    bne     .Lfe_cswap_loop
    pop     {r4-r6, pc}
    .size fe_cswap, .-fe_cswap

/* Internal shared addition chain for fe_inv (r2=0: z^(p-2)) & fe_pow22523 (r2=1: z^((p-5)/8))
 *   r0 = out, r1 = z, r2 = mode (0=inv, 1=pow22523) */
    .thumb_func
    .type fe_pow_chain, %function
fe_pow_chain:
    push    {r4-r7, lr}             /* 20 bytes */
    /* Stack slots (6 x 32 = 192 bytes + 4 pad -> 20+196=216, 8B aligned):
     *   [sp+0]   z_copy (32B)
     *   [sp+32]  t0     (32B)
     *   [sp+64]  t1     (32B)
     *   [sp+96]  t2     (32B)
     *   [sp+128] t3     (32B)
     *   [sp+160] x11    (32B)
     */
    sub     sp, sp, #196
    mov     r4, r0                  /* out */
    mov     r5, r2                  /* mode */

    /* Copy z to [sp+0] so out == z is safe */
    mov     r0, sp
    bl      fe_copy

    /* t0 = z^2 */
    add     r0, sp, #32
    mov     r1, sp
    bl      fe_sq

    /* t1 = z^8 */
    add     r0, sp, #64
    add     r1, sp, #32
    movs    r2, #2
    bl      fe_sq_n

    /* t1 = z^9 */
    add     r0, sp, #64
    add     r1, sp, #64
    mov     r2, sp
    bl      fe_mul

    /* x11 = z^11 = t1 * t0 */
    add     r0, sp, #160
    add     r1, sp, #64
    add     r2, sp, #32
    bl      fe_mul

    /* t2 = z^22 = x11^2 */
    add     r0, sp, #96
    add     r1, sp, #160
    bl      fe_sq

    /* t1 = z^(2^5 - 1) = z^31 = t2 * t1 (z^22 * z^9) */
    add     r0, sp, #64
    add     r1, sp, #96
    add     r2, sp, #64
    bl      fe_mul

    /* t2 = z^(2^10 - 1) = t1^(2^5) * t1 */
    add     r0, sp, #96
    add     r1, sp, #64
    movs    r2, #5
    bl      fe_sq_n
    add     r0, sp, #96
    add     r1, sp, #96
    add     r2, sp, #64
    bl      fe_mul

    /* t3 = z^(2^20 - 1) = t2^(2^10) * t2 */
    add     r0, sp, #128
    add     r1, sp, #96
    movs    r2, #10
    bl      fe_sq_n
    add     r0, sp, #128
    add     r1, sp, #128
    add     r2, sp, #96
    bl      fe_mul

    /* t0 = z^(2^40 - 1) = t3^(2^20) * t3 */
    add     r0, sp, #32
    add     r1, sp, #128
    movs    r2, #20
    bl      fe_sq_n
    add     r0, sp, #32
    add     r1, sp, #32
    add     r2, sp, #128
    bl      fe_mul

    /* t1 = z^(2^50 - 1) = t0^(2^10) * t2 */
    add     r0, sp, #64
    add     r1, sp, #32
    movs    r2, #10
    bl      fe_sq_n
    add     r0, sp, #64
    add     r1, sp, #64
    add     r2, sp, #96
    bl      fe_mul

    /* t2 = z^(2^100 - 1) = t1^(2^50) * t1 */
    add     r0, sp, #96
    add     r1, sp, #64
    movs    r2, #50
    bl      fe_sq_n
    add     r0, sp, #96
    add     r1, sp, #96
    add     r2, sp, #64
    bl      fe_mul

    /* t3 = z^(2^200 - 1) = t2^(2^100) * t2 */
    add     r0, sp, #128
    add     r1, sp, #96
    movs    r2, #100
    bl      fe_sq_n
    add     r0, sp, #128
    add     r1, sp, #128
    add     r2, sp, #96
    bl      fe_mul

    /* t0 = z^(2^250 - 1) = t3^(2^50) * t1 */
    add     r0, sp, #32
    add     r1, sp, #128
    movs    r2, #50
    bl      fe_sq_n
    add     r0, sp, #32
    add     r1, sp, #32
    add     r2, sp, #64
    bl      fe_mul

    cbnz    r5, .Lfe_pow_22523

    /* mode == 0: fe_inv -> out = t0^(2^5) * x11 = z^(2^255 - 21) */
    add     r0, sp, #32
    add     r1, sp, #32
    movs    r2, #5
    bl      fe_sq_n
    mov     r0, r4
    add     r1, sp, #32
    add     r2, sp, #160
    bl      fe_mul
    b       .Lfe_pow_done

.Lfe_pow_22523:
    /* mode == 1: fe_pow22523 -> out = t0^(2^2) * z = z^(2^252 - 3) */
    add     r0, sp, #32
    add     r1, sp, #32
    movs    r2, #2
    bl      fe_sq_n
    mov     r0, r4
    add     r1, sp, #32
    mov     r2, sp
    bl      fe_mul

.Lfe_pow_done:
    add     sp, sp, #196
    pop     {r4-r7, pc}
    .size fe_pow_chain, .-fe_pow_chain

/* fe_inv(u32 *out, const u32 *z) */
    .thumb_func
    .type fe_inv, %function
fe_inv:
    movs    r2, #0
    b       fe_pow_chain
    .size fe_inv, .-fe_inv

/* fe_pow22523(u32 *out, const u32 *z) */
    .thumb_func
    .type fe_pow22523, %function
fe_pow22523:
    movs    r2, #1
    b       fe_pow_chain
    .size fe_pow22523, .-fe_pow22523

/* ============================================================================
 * Scalar Arithmetic mod L = 2^252 + 27742317777372353535851937790883648493
 * ============================================================================ */

    .section .text.ed25519_sc, "ax", %progbits

/* sc_is_canonical(const u8 *s32) -> r0 (1 if s32 < L, 0 if s32 >= L) */
    .thumb_func
    .type sc_is_canonical, %function
sc_is_canonical:
    push    {r4-r11, lr}
    sub     sp, sp, #36             /* [sp+0..31]=s[8] (36+36=72, 8B aligned) */
    mov     r1, r0
    mov     r0, sp
    bl      fe_from_bytes

    ldr     r4,  [sp, #0]
    ldr     r5,  [sp, #4]
    ldr     r6,  [sp, #8]
    ldr     r7,  [sp, #12]
    ldr     r8,  [sp, #16]
    ldr     r9,  [sp, #20]
    ldr     r10, [sp, #24]
    ldr     r11, [sp, #28]

    ldr     r2, =.Lsc_L
    ldr     r3, [r2, #0]
    subs    r3, r4, r3
    ldr     r3, [r2, #4]
    sbcs    r3, r5, r3
    ldr     r3, [r2, #8]
    sbcs    r3, r6, r3
    ldr     r3, [r2, #12]
    sbcs    r3, r7, r3
    sbcs    r3, r8, #0
    sbcs    r3, r9, #0
    sbcs    r3, r10, #0
    sbcs    r3, r11, #0x10000000

    /* C=0 (borrow) => s < L => return 1; C=1 => s >= L => return 0 */
    sbc     r0, r0, r0
    and     r0, r0, #1

    add     sp, sp, #36
    pop     {r4-r11, pc}
    .size sc_is_canonical, .-sc_is_canonical

/* sc_reduce(u8 *out32, const u8 *in64) — constant-time 512-bit mod L */
    .thumb_func
    .type sc_reduce, %function
sc_reduce:
    push    {r4-r11, lr}            /* 36 bytes */
    /* Stack layout (44 bytes -> 36+44=80, 8B aligned):
     *   [sp+0..31]  t[8] = rem - L
     *   [sp+32]     out32
     *   [sp+36]     in64
     *   [sp+40]     byte_idx (63..0)
     */
    sub     sp, sp, #44
    str     r0, [sp, #32]
    str     r1, [sp, #36]

    /* rem = 0 in r4..r11 */
    movs    r4, #0
    movs    r5, #0
    movs    r6, #0
    movs    r7, #0
    movs    r8, #0
    movs    r9, #0
    movs    r10, #0
    movs    r11, #0

    ldr     r2, =.Lsc_L
    movs    r0, #63
    str     r0, [sp, #40]

.Lsc_red_byte:
    ldr     r0, [sp, #40]
    ldr     r1, [sp, #36]
    ldrb    r1, [r1, r0]
    lsls    r1, r1, #24             /* MSB of byte in bit 31 */
    movs    r0, #8                  /* 8 bits per byte */

.Lsc_red_bit:
    lsls    r1, r1, #1              /* next bit -> C flag */
    adcs    r4, r4, r4
    adcs    r5, r5, r5
    adcs    r6, r6, r6
    adcs    r7, r7, r7
    adcs    r8, r8, r8
    adcs    r9, r9, r9
    adcs    r10, r10, r10
    adc     r11, r11, r11

    /* t = rem - L */
    ldr     r3, [r2, #0]
    subs    r3, r4, r3
    str     r3, [sp, #0]
    ldr     r3, [r2, #4]
    sbcs    r3, r5, r3
    str     r3, [sp, #4]
    ldr     r3, [r2, #8]
    sbcs    r3, r6, r3
    str     r3, [sp, #8]
    ldr     r3, [r2, #12]
    sbcs    r3, r7, r3
    str     r3, [sp, #12]
    sbcs    r3, r8, #0
    str     r3, [sp, #16]
    sbcs    r3, r9, #0
    str     r3, [sp, #20]
    sbcs    r3, r10, #0
    str     r3, [sp, #24]
    sbcs    r3, r11, #0x10000000
    str     r3, [sp, #28]

    /* Constant-time select: C=1 (rem >= L) -> r12=0 (select t); C=0 -> r12=-1 (keep rem) */
    sbc     r12, r12, r12

    ldr     r3, [sp, #0]
    eor     r3, r3, r4
    bic     r3, r3, r12
    eor     r4, r4, r3

    ldr     r3, [sp, #4]
    eor     r3, r3, r5
    bic     r3, r3, r12
    eor     r5, r5, r3

    ldr     r3, [sp, #8]
    eor     r3, r3, r6
    bic     r3, r3, r12
    eor     r6, r6, r3

    ldr     r3, [sp, #12]
    eor     r3, r3, r7
    bic     r3, r3, r12
    eor     r7, r7, r3

    ldr     r3, [sp, #16]
    eor     r3, r3, r8
    bic     r3, r3, r12
    eor     r8, r8, r3

    ldr     r3, [sp, #20]
    eor     r3, r3, r9
    bic     r3, r3, r12
    eor     r9, r9, r3

    ldr     r3, [sp, #24]
    eor     r3, r3, r10
    bic     r3, r3, r12
    eor     r10, r10, r3

    ldr     r3, [sp, #28]
    eor     r3, r3, r11
    bic     r3, r3, r12
    eor     r11, r11, r3

    subs    r0, r0, #1
    bne     .Lsc_red_bit

    ldr     r0, [sp, #40]
    subs    r0, r0, #1
    str     r0, [sp, #40]
    bpl     .Lsc_red_byte

    /* Write rem (r4..r11) little-endian into out32 */
    str     r4,  [sp, #0]
    str     r5,  [sp, #4]
    str     r6,  [sp, #8]
    str     r7,  [sp, #12]
    str     r8,  [sp, #16]
    str     r9,  [sp, #20]
    str     r10, [sp, #24]
    str     r11, [sp, #28]
    ldr     r0, [sp, #32]
    mov     r1, sp
    bl      fe_to_bytes

    add     sp, sp, #44
    pop     {r4-r11, pc}
    .size sc_reduce, .-sc_reduce

/* sc_muladd(u8 *out32, const u8 *a32, const u8 *b32, const u8 *c32)
 * Computes (a * b + c) mod L */
    .thumb_func
    .type sc_muladd, %function
sc_muladd:
    push    {r4-r11, lr}            /* 36 bytes */
    /* Stack layout (172 bytes -> 36+172=208, 8B aligned):
     *   [sp+0..63]    prod[16] (64B)
     *   [sp+64..95]   a_w[8]   (32B)
     *   [sp+96..127]  b_w[8]   (32B)
     *   [sp+128..159] c_w[8]   (32B)
     *   [sp+160]      out32
     *   [sp+164..171] pad
     */
    sub     sp, sp, #172
    str     r0, [sp, #160]
    mov     r4, r1                  /* a32 */
    mov     r5, r2                  /* b32 */
    mov     r6, r3                  /* c32 */

    add     r0, sp, #64
    mov     r1, r4
    bl      fe_from_bytes
    add     r0, sp, #96
    mov     r1, r5
    bl      fe_from_bytes
    add     r0, sp, #128
    mov     r1, r6
    bl      fe_from_bytes

    /* Initialize prod[0..7] = c_w[0..7] directly! (So prod = a*b + c in one pass!) */
    mov     r0, sp
    add     r1, sp, #128
    bl      fe_copy

    /* Load b_w[0..7] into r4..r11 */
    ldr     r4,  [sp, #96]
    ldr     r5,  [sp, #100]
    ldr     r6,  [sp, #104]
    ldr     r7,  [sp, #108]
    ldr     r8,  [sp, #112]
    ldr     r9,  [sp, #116]
    ldr     r10, [sp, #120]
    ldr     r11, [sp, #124]

    mov     r0, sp                  /* &prod[i] */
    add     r1, sp, #64             /* &a_w[i] */
    movs    r12, #8

.Lsc_ma_outer:
    ldr     r2, [r1], #4            /* ai */
    movs    r3, #0                  /* carry */

    ldr     lr, [r0, #0]
    umaal   lr, r3, r2, r4
    str     lr, [r0, #0]

    ldr     lr, [r0, #4]
    umaal   lr, r3, r2, r5
    str     lr, [r0, #4]

    ldr     lr, [r0, #8]
    umaal   lr, r3, r2, r6
    str     lr, [r0, #8]

    ldr     lr, [r0, #12]
    umaal   lr, r3, r2, r7
    str     lr, [r0, #12]

    ldr     lr, [r0, #16]
    umaal   lr, r3, r2, r8
    str     lr, [r0, #16]

    ldr     lr, [r0, #20]
    umaal   lr, r3, r2, r9
    str     lr, [r0, #20]

    ldr     lr, [r0, #24]
    umaal   lr, r3, r2, r10
    str     lr, [r0, #24]

    ldr     lr, [r0, #28]
    umaal   lr, r3, r2, r11
    str     lr, [r0, #28]

    str     r3, [r0, #32]
    adds    r0, r0, #4
    subs    r12, r12, #1
    bne     .Lsc_ma_outer

    /* On little-endian ARM, u32 prod[16] IS already 64 little-endian bytes! */
    ldr     r0, [sp, #160]
    mov     r1, sp
    bl      sc_reduce

    add     sp, sp, #172
    pop     {r4-r11, pc}
    .size sc_muladd, .-sc_muladd

/* ============================================================================
 * Extended Twisted Edwards Curve Arithmetic
 * ============================================================================ */

    .section .text.ed25519_ed, "ax", %progbits

/* ed_add(Point *R, const Point *P, const Point *Q)
 * Complete unified addition (RFC 8032 §5.1.4). Safe if R aliases P or Q. */
    .thumb_func
    .type ed_add, %function
ed_add:
    push    {r4-r7, lr}             /* 20 bytes */
    /* Stack layout (260 bytes -> 20+260=280, 8B aligned):
     *   [sp+0]   A (32B)
     *   [sp+32]  B (32B)
     *   [sp+64]  C (32B)
     *   [sp+96]  D (32B)
     *   [sp+128] E (32B)
     *   [sp+160] F (32B)
     *   [sp+192] G (32B)
     *   [sp+224] H (32B)
     */
    sub     sp, sp, #260
    mov     r4, r0                  /* R */
    mov     r5, r1                  /* P */
    mov     r6, r2                  /* Q */

    /* A = (Y1 - X1) * (Y2 - X2) */
    add     r0, sp, #128            /* E = Y1 - X1 */
    add     r1, r5, #32
    mov     r2, r5
    bl      fe_sub
    add     r0, sp, #160            /* F = Y2 - X2 */
    add     r1, r6, #32
    mov     r2, r6
    bl      fe_sub
    mov     r0, sp                  /* A = E * F */
    add     r1, sp, #128
    add     r2, sp, #160
    bl      fe_mul

    /* B = (Y1 + X1) * (Y2 + X2) */
    add     r0, sp, #128            /* E = Y1 + X1 */
    add     r1, r5, #32
    mov     r2, r5
    bl      fe_add
    add     r0, sp, #160            /* F = Y2 + X2 */
    add     r1, r6, #32
    mov     r2, r6
    bl      fe_add
    add     r0, sp, #32             /* B = E * F */
    add     r1, sp, #128
    add     r2, sp, #160
    bl      fe_mul

    /* C = T1 * (2d) * T2 */
    add     r0, sp, #64             /* C = T1 * 2d */
    add     r1, r5, #96
    ldr     r2, =.Lfe_2d
    bl      fe_mul
    add     r0, sp, #64             /* C = C * T2 */
    add     r1, sp, #64
    add     r2, r6, #96
    bl      fe_mul

    /* D = 2 * Z1 * Z2 */
    add     r0, sp, #96             /* D = Z1 * Z2 */
    add     r1, r5, #64
    add     r2, r6, #64
    bl      fe_mul
    add     r0, sp, #96             /* D = D + D */
    add     r1, sp, #96
    add     r2, sp, #96
    bl      fe_add

    /* E = B - A, F = D - C, G = D + C, H = B + A */
    add     r0, sp, #128
    add     r1, sp, #32
    mov     r2, sp
    bl      fe_sub

    add     r0, sp, #160
    add     r1, sp, #96
    add     r2, sp, #64
    bl      fe_sub

    add     r0, sp, #192
    add     r1, sp, #96
    add     r2, sp, #64
    bl      fe_add

    add     r0, sp, #224
    add     r1, sp, #32
    mov     r2, sp
    bl      fe_add

    /* X3 = E * F, Y3 = G * H, Z3 = F * G, T3 = E * H */
    mov     r0, r4
    add     r1, sp, #128
    add     r2, sp, #160
    bl      fe_mul

    add     r0, r4, #32
    add     r1, sp, #192
    add     r2, sp, #224
    bl      fe_mul

    add     r0, r4, #64
    add     r1, sp, #160
    add     r2, sp, #192
    bl      fe_mul

    add     r0, r4, #96
    add     r1, sp, #128
    add     r2, sp, #224
    bl      fe_mul

    add     sp, sp, #260
    pop     {r4-r7, pc}
    .size ed_add, .-ed_add

/* ed_cmov(Point *dst, const Point *src, u32 cond) — constant-time 128B conditional move */
    .thumb_func
    .type ed_cmov, %function
ed_cmov:
    push    {r4-r6, lr}
    rsb     r2, r2, #0              /* mask = 0 or -1 */
    movs    r3, #0
.Led_cmov_loop:
    ldr     r4, [r0, r3]
    ldr     r5, [r1, r3]
    eor     r6, r4, r5
    and     r6, r6, r2
    eor     r4, r4, r6
    str     r4, [r0, r3]
    adds    r3, r3, #4
    cmp     r3, #128
    bne     .Led_cmov_loop
    pop     {r4-r6, pc}
    .size ed_cmov, .-ed_cmov

/* ed_scalarmult(Point *R, const u8 *scalar32, const Point *P)
 * Constant-time MSB-to-LSB 256-bit scalar multiplication. Safe if R == P. */
    .thumb_func
    .type ed_scalarmult, %function
ed_scalarmult:
    push    {r4-r7, lr}             /* 20 bytes */
    /* Stack layout (260 bytes -> 20+260=280, 8B aligned):
     *   [sp+0..127]   P_copy (128B)
     *   [sp+128..255] tmp    (128B)
     *   [sp+256]      pad
     */
    sub     sp, sp, #260
    mov     r4, r0                  /* R */
    mov     r5, r1                  /* scalar32 */

    /* Copy P to [sp+0..127] */
    mov     r0, sp
    mov     r1, r2
    movs    r3, #32
.Led_sm_cpP:
    ldr     r6, [r1], #4
    str     r6, [r0], #4
    subs    r3, r3, #1
    bne     .Led_sm_cpP

    /* Set R = identity O = (0, 1, 1, 0) */
    mov     r0, r4
    ldr     r1, =.Lfe_zero
    bl      fe_copy
    add     r0, r4, #32
    ldr     r1, =.Lfe_one
    bl      fe_copy
    add     r0, r4, #64
    ldr     r1, =.Lfe_one
    bl      fe_copy
    add     r0, r4, #96
    ldr     r1, =.Lfe_zero
    bl      fe_copy

    movs    r6, #255                /* bit index 255 down to 0 */
.Led_sm_loop:
    /* R = 2 * R */
    mov     r0, r4
    mov     r1, r4
    mov     r2, r4
    bl      ed_add

    /* tmp = R + P_copy */
    add     r0, sp, #128
    mov     r1, r4
    mov     r2, sp
    bl      ed_add

    /* bit = (scalar32[i >> 3] >> (i & 7)) & 1 */
    lsrs    r0, r6, #3
    ldrb    r2, [r5, r0]
    and     r1, r6, #7
    lsrs    r2, r2, r1
    and     r2, r2, #1

    /* if bit == 1: R = tmp */
    mov     r0, r4
    add     r1, sp, #128
    bl      ed_cmov

    subs    r6, r6, #1
    bpl     .Led_sm_loop

    add     sp, sp, #260
    pop     {r4-r7, pc}
    .size ed_scalarmult, .-ed_scalarmult

/* ed_scalarmult_base(Point *R, const u8 *scalar32) */
    .thumb_func
    .type ed_scalarmult_base, %function
ed_scalarmult_base:
    ldr     r2, =.Led_base_B
    b       ed_scalarmult
    .size ed_scalarmult_base, .-ed_scalarmult_base

/* ed_compress(u8 *out32, const Point *P) */
    .thumb_func
    .type ed_compress, %function
ed_compress:
    push    {r4-r5, lr}             /* 12 bytes */
    /* Stack (100 bytes -> 12+100=112, 8B aligned):
     *   [sp+0]  z_inv (32B)
     *   [sp+32] x     (32B)
     *   [sp+64] y     (32B)
     *   [sp+96] pad
     */
    sub     sp, sp, #100
    mov     r4, r0                  /* out32 */
    mov     r5, r1                  /* P */

    mov     r0, sp
    add     r1, r5, #64
    bl      fe_inv

    add     r0, sp, #32
    mov     r1, r5
    mov     r2, sp
    bl      fe_mul                  /* x = X * z_inv */

    add     r0, sp, #64
    add     r1, r5, #32
    mov     r2, sp
    bl      fe_mul                  /* y = Y * z_inv */

    add     r0, sp, #32
    add     r1, sp, #32
    bl      fe_reduce_canon

    add     r0, sp, #64
    add     r1, sp, #64
    bl      fe_reduce_canon

    mov     r0, r4
    add     r1, sp, #64
    bl      fe_to_bytes

    /* Set sign bit (bit 7 of out32[31]) = x[0] & 1 */
    ldr     r0, [sp, #32]
    and     r0, r0, #1
    ldrb    r1, [r4, #31]
    orr     r1, r1, r0, lsl #7
    strb    r1, [r4, #31]

    add     sp, sp, #100
    pop     {r4-r5, pc}
    .size ed_compress, .-ed_compress

/* ed_decompress(Point *P, const u8 *in32) -> r0 (1=valid, 0=invalid) */
    .thumb_func
    .type ed_decompress, %function
ed_decompress:
    push    {r4-r6, lr}             /* 16 bytes */
    /* Stack (256 bytes -> 16+256=272, 8B aligned):
     *   [sp+0]   y    (32B)
     *   [sp+32]  y2   (32B)
     *   [sp+64]  u    (32B)
     *   [sp+96]  v    (32B)
     *   [sp+128] v3   (32B)
     *   [sp+160] x    (32B)
     *   [sp+192] tmp1 (32B)
     *   [sp+224] tmp2 (32B)
     */
    sub     sp, sp, #256
    mov     r4, r0                  /* P */
    mov     r5, r1                  /* in32 */

    /* Extract sign bit */
    ldrb    r6, [r5, #31]
    lsrs    r6, r6, #7              /* sign in {0, 1} */

    /* Load y and clear bit 255 */
    mov     r0, sp
    mov     r1, r5
    bl      fe_from_bytes
    ldr     r0, [sp, #28]
    bic     r0, r0, #0x80000000
    str     r0, [sp, #28]

    /* Strictly check y < p = 2^255 - 19 (i.e. bit 255 of y + 19 must be 0) */
    ldr     r0, [sp, #0]
    adds    r0, r0, #19
    ldr     r0, [sp, #4]
    adcs    r0, r0, #0
    ldr     r0, [sp, #8]
    adcs    r0, r0, #0
    ldr     r0, [sp, #12]
    adcs    r0, r0, #0
    ldr     r0, [sp, #16]
    adcs    r0, r0, #0
    ldr     r0, [sp, #20]
    adcs    r0, r0, #0
    ldr     r0, [sp, #24]
    adcs    r0, r0, #0
    ldr     r0, [sp, #28]
    adc     r0, r0, #0
    tst     r0, #0x80000000
    bne     .Led_dec_fail

    /* y2 = y^2 */
    add     r0, sp, #32
    mov     r1, sp
    bl      fe_sq

    /* u = y2 - 1 */
    add     r0, sp, #64
    add     r1, sp, #32
    ldr     r2, =.Lfe_one
    bl      fe_sub

    /* v = d * y2 + 1 */
    add     r0, sp, #96
    add     r1, sp, #32
    ldr     r2, =.Lfe_d
    bl      fe_mul
    add     r0, sp, #96
    add     r1, sp, #96
    ldr     r2, =.Lfe_one
    bl      fe_add

    /* v3 = v^2 * v */
    add     r0, sp, #128
    add     r1, sp, #96
    bl      fe_sq
    add     r0, sp, #128
    add     r1, sp, #128
    add     r2, sp, #96
    bl      fe_mul

    /* tmp1 = v7 = v3^2 * v */
    add     r0, sp, #192
    add     r1, sp, #128
    bl      fe_sq
    add     r0, sp, #192
    add     r1, sp, #192
    add     r2, sp, #96
    bl      fe_mul

    /* tmp1 = (u * v7)^((p-5)/8) */
    add     r0, sp, #192
    add     r1, sp, #64
    add     r2, sp, #192
    bl      fe_mul
    add     r0, sp, #192
    add     r1, sp, #192
    bl      fe_pow22523

    /* x = (u * v3) * tmp1 */
    add     r0, sp, #224
    add     r1, sp, #64
    add     r2, sp, #128
    bl      fe_mul
    add     r0, sp, #160
    add     r1, sp, #224
    add     r2, sp, #192
    bl      fe_mul

    /* Check vx2 = v * x^2 */
    add     r0, sp, #192
    add     r1, sp, #160
    bl      fe_sq
    add     r0, sp, #192
    add     r1, sp, #192
    add     r2, sp, #96
    bl      fe_mul                  /* tmp1 = v * x^2 */

    /* Test vx2 - u == 0 */
    add     r0, sp, #224
    add     r1, sp, #192
    add     r2, sp, #64
    bl      fe_sub
    add     r0, sp, #224
    bl      fe_is_zero
    cbnz    r0, .Led_dec_root_ok

    /* Test vx2 + u == 0 -> if so, x = x * sqrt(-1) */
    add     r0, sp, #224
    add     r1, sp, #192
    add     r2, sp, #64
    bl      fe_add
    add     r0, sp, #224
    bl      fe_is_zero
    cbz     r0, .Led_dec_fail

    add     r0, sp, #160
    add     r1, sp, #160
    ldr     r2, =.Lfe_sqrtm1
    bl      fe_mul

.Led_dec_root_ok:
    /* Canonicalize x */
    add     r0, sp, #160
    add     r1, sp, #160
    bl      fe_reduce_canon

    /* If x == 0 and sign == 1 -> decoding fails (RFC 8032 §5.1.3) */
    add     r0, sp, #160
    bl      fe_is_zero
    cbz     r0, .Led_dec_sign
    cbnz    r6, .Led_dec_fail

.Led_dec_sign:
    ldr     r0, [sp, #160]
    and     r0, r0, #1
    cmp     r0, r6
    beq     .Led_dec_build
    add     r0, sp, #160
    add     r1, sp, #160
    bl      fe_neg

.Led_dec_build:
    /* P = (x, y, 1, x * y) */
    mov     r0, r4
    add     r1, sp, #160
    bl      fe_copy
    add     r0, r4, #32
    mov     r1, sp
    bl      fe_copy
    add     r0, r4, #64
    ldr     r1, =.Lfe_one
    bl      fe_copy
    add     r0, r4, #96
    add     r1, sp, #160
    mov     r2, sp
    bl      fe_mul

    movs    r0, #1
    add     sp, sp, #256
    pop     {r4-r6, pc}

.Led_dec_fail:
    movs    r0, #0
    add     sp, sp, #256
    pop     {r4-r6, pc}
    .size ed_decompress, .-ed_decompress

/* ============================================================================
 * Public API Functions (docs/ABI_SPEC.md §2.1 #10..#14)
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * void mc_ed25519_derive_pub(const u8 *prv64, u8 *pub32)
 *   r0 = prv64, r1 = pub32
 * ---------------------------------------------------------------------------- */
    .section .text.mc_ed25519_derive_pub, "ax", %progbits
    .global mc_ed25519_derive_pub
    .thumb_func
    .type mc_ed25519_derive_pub, %function
mc_ed25519_derive_pub:
    push    {r4-r5, lr}             /* 12 bytes */
    /* Stack (164 bytes -> 12+164=176, 8B aligned):
     *   [sp+0..31]   clamped_scalar (32B)
     *   [sp+32..159] P (128B)
     *   [sp+160..163] pad
     */
    sub     sp, sp, #164
    mov     r4, r1                  /* pub32 */

    /* Copy prv64[0..31] and clamp */
    mov     r2, sp
    movs    r3, #32
.Ldp_cp:
    ldrb    r5, [r0], #1
    strb    r5, [r2], #1
    subs    r3, r3, #1
    bne     .Ldp_cp

    ldrb    r0, [sp, #0]
    and     r0, r0, #248
    strb    r0, [sp, #0]
    ldrb    r0, [sp, #31]
    and     r0, r0, #63
    orr     r0, r0, #64
    strb    r0, [sp, #31]

    add     r0, sp, #32
    mov     r1, sp
    bl      ed_scalarmult_base

    mov     r0, r4
    add     r1, sp, #32
    bl      ed_compress

    add     sp, sp, #164
    pop     {r4-r5, pc}
    .size mc_ed25519_derive_pub, .-mc_ed25519_derive_pub

/* ----------------------------------------------------------------------------
 * void mc_ed25519_from_seed(const u8 *seed32, u8 *prv64, u8 *pub32)
 *   r0 = seed32, r1 = prv64, r2 = pub32
 * ---------------------------------------------------------------------------- */
    .section .text.mc_ed25519_from_seed, "ax", %progbits
    .global mc_ed25519_from_seed
    .thumb_func
    .type mc_ed25519_from_seed, %function
mc_ed25519_from_seed:
    push    {r4-r5, lr}             /* 12 bytes */
    sub     sp, sp, #4              /* 16 bytes -> 8B aligned */
    mov     r4, r1                  /* prv64 */
    mov     r5, r2                  /* pub32 */

    /* prv64 = SHA-512(seed32) */
    mov     r2, r4
    movs    r1, #32
    bl      mc_sha512

    /* Clamp prv64[0..31] in-place (orlp/ed25519 format) */
    ldrb    r0, [r4, #0]
    and     r0, r0, #248
    strb    r0, [r4, #0]
    ldrb    r0, [r4, #31]
    and     r0, r0, #63
    orr     r0, r0, #64
    strb    r0, [r4, #31]

    /* pub32 = [prv64[0..32]] * B */
    mov     r0, r4
    mov     r1, r5
    bl      mc_ed25519_derive_pub

    add     sp, sp, #4
    pop     {r4-r5, pc}
    .size mc_ed25519_from_seed, .-mc_ed25519_from_seed

/* ----------------------------------------------------------------------------
 * void mc_ed25519_sign(const u8 *prv64, const u8 *pub32,
 *                      const u8 *msg, u32 msg_len, u8 *sig64)
 *   r0=prv64, r1=pub32, r2=msg, r3=msg_len, [sp+0]=sig64
 * ---------------------------------------------------------------------------- */
    .section .text.mc_ed25519_sign, "ax", %progbits
    .global mc_ed25519_sign
    .thumb_func
    .type mc_ed25519_sign, %function
mc_ed25519_sign:
    push    {r4-r8, lr}             /* 24 bytes -> 8B aligned */
    ldr     r8, [sp, #24]           /* sig64 (5th arg) */
    /* Stack layout (568 bytes -> 24+568=592, 8B aligned):
     *   [sp+0..215]   sha512_ctx (216B)
     *   [sp+216..279] hash64     (64B)
     *   [sp+280..311] r_sc       (32B)
     *   [sp+312..343] k_sc       (32B)
     *   [sp+344..375] R_bytes    (32B)
     *   [sp+376..407] a_clamped  (32B)
     *   [sp+408..439] S_bytes    (32B)
     *   [sp+440..567] R_pt       (128B)
     */
    sub     sp, sp, #568
    mov     r4, r0                  /* prv64 */
    mov     r5, r1                  /* pub32 */
    mov     r6, r2                  /* msg */
    mov     r7, r3                  /* msg_len */

    /* 1. r_hash = SHA-512(prv64[32..64] || msg) */
    mov     r0, sp
    bl      mc_sha512_init
    mov     r0, sp
    add     r1, r4, #32
    movs    r2, #32
    bl      mc_sha512_update
    mov     r0, sp
    mov     r1, r6
    mov     r2, r7
    bl      mc_sha512_update
    mov     r0, sp
    add     r1, sp, #216
    bl      mc_sha512_final

    /* 2. r = sc_reduce(r_hash) */
    add     r0, sp, #280
    add     r1, sp, #216
    bl      sc_reduce

    /* 3. R = [r] * B; R_bytes = compress(R) */
    add     r0, sp, #440
    add     r1, sp, #280
    bl      ed_scalarmult_base
    add     r0, sp, #344
    add     r1, sp, #440
    bl      ed_compress

    /* 4. k_hash = SHA-512(R_bytes || pub32 || msg) */
    mov     r0, sp
    bl      mc_sha512_init
    mov     r0, sp
    add     r1, sp, #344
    movs    r2, #32
    bl      mc_sha512_update
    mov     r0, sp
    mov     r1, r5
    movs    r2, #32
    bl      mc_sha512_update
    mov     r0, sp
    mov     r1, r6
    mov     r2, r7
    bl      mc_sha512_update
    mov     r0, sp
    add     r1, sp, #216
    bl      mc_sha512_final

    /* 5. k = sc_reduce(k_hash) */
    add     r0, sp, #312
    add     r1, sp, #216
    bl      sc_reduce

    /* 6. Clamp copy of prv64[0..32] -> a_clamped */
    mov     r0, r4
    add     r1, sp, #376
    movs    r2, #32
.Lsign_cp_a:
    ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     .Lsign_cp_a
    ldrb    r0, [sp, #376]
    and     r0, r0, #248
    strb    r0, [sp, #376]
    ldrb    r0, [sp, #407]
    and     r0, r0, #63
    orr     r0, r0, #64
    strb    r0, [sp, #407]

    /* 7. S = (k * a_clamped + r) mod L */
    add     r0, sp, #408
    add     r1, sp, #312
    add     r2, sp, #376
    add     r3, sp, #280
    bl      sc_muladd

    /* 8. Write R_bytes || S_bytes to sig64 (byte-safe) */
    add     r0, sp, #344
    mov     r1, r8
    movs    r2, #32
.Lsign_out_R:
    ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     .Lsign_out_R

    add     r0, sp, #408
    movs    r2, #32
.Lsign_out_S:
    ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     .Lsign_out_S

    add     sp, sp, #568
    pop     {r4-r8, pc}
    .size mc_ed25519_sign, .-mc_ed25519_sign

/* ----------------------------------------------------------------------------
 * u32 mc_ed25519_verify(const u8 *pub32, const u8 *msg,
 *                       u32 msg_len, const u8 *sig64)
 *   r0=pub32, r1=msg, r2=msg_len, r3=sig64 -> returns 1 (valid) or 0 (invalid)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_ed25519_verify, "ax", %progbits
    .global mc_ed25519_verify
    .thumb_func
    .type mc_ed25519_verify, %function
mc_ed25519_verify:
    push    {r4-r7, lr}             /* 20 bytes */
    /* Stack layout (764 bytes -> 20+764=784, 8B aligned):
     *   [sp+0..215]   sha512_ctx (216B)
     *   [sp+216..279] hash64     (64B)
     *   [sp+280..311] k_sc       (32B)
     *   [sp+312..343] S_sc       (32B)
     *   [sp+344..375] R_check    (32B)
     *   [sp+376..503] A_pt       (128B)
     *   [sp+504..631] SB_pt      (128B)
     *   [sp+632..759] kA_pt      (128B)
     *   [sp+760..763] pad
     */
    sub     sp, sp, #764
    mov     r4, r0                  /* pub32 */
    mov     r5, r1                  /* msg */
    mov     r6, r2                  /* msg_len */
    mov     r7, r3                  /* sig64 */

    /* 1. Reject S >= L */
    add     r0, r7, #32
    bl      sc_is_canonical
    cmp     r0, #0
    beq     .Lver_fail

    /* 2. Decompress pub32 -> A_pt */
    add     r0, sp, #376
    mov     r1, r4
    bl      ed_decompress
    cmp     r0, #0
    beq     .Lver_fail

    /* Negate A_pt: -(X, Y, Z, T) = (-X, Y, Z, -T) */
    add     r0, sp, #376
    add     r1, sp, #376
    bl      fe_neg
    add     r0, sp, #472            /* A_pt.T = sp + 376 + 96 */
    add     r1, sp, #472
    bl      fe_neg

    /* 3. k = SHA-512(sig64[0..32] || pub32 || msg) mod L */
    mov     r0, sp
    bl      mc_sha512_init
    mov     r0, sp
    mov     r1, r7
    movs    r2, #32
    bl      mc_sha512_update
    mov     r0, sp
    mov     r1, r4
    movs    r2, #32
    bl      mc_sha512_update
    mov     r0, sp
    mov     r1, r5
    mov     r2, r6
    bl      mc_sha512_update
    mov     r0, sp
    add     r1, sp, #216
    bl      mc_sha512_final

    add     r0, sp, #280
    add     r1, sp, #216
    bl      sc_reduce

    /* Copy sig64[32..64] to S_sc */
    add     r0, r7, #32
    add     r1, sp, #312
    movs    r2, #32
.Lver_cp_S:
    ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     .Lver_cp_S

    /* 4. SB_pt = [S] * B; kA_pt = [k] * (-A); SB_pt = SB_pt + kA_pt */
    add     r0, sp, #504
    add     r1, sp, #312
    bl      ed_scalarmult_base

    add     r0, sp, #632
    add     r1, sp, #280
    add     r2, sp, #376
    bl      ed_scalarmult

    add     r0, sp, #504
    add     r1, sp, #504
    add     r2, sp, #632
    bl      ed_add

    /* 5. Compress R_check and constant-time compare against sig64[0..31] */
    add     r0, sp, #344
    add     r1, sp, #504
    bl      ed_compress

    add     r0, sp, #344
    mov     r1, r7
    movs    r2, #32
    movs    r3, #0
.Lver_cmp:
    ldrb    r4, [r0], #1
    ldrb    r5, [r1], #1
    eor     r4, r4, r5
    orr     r3, r3, r4
    subs    r2, r2, #1
    bne     .Lver_cmp

    /* r3 == 0 -> return 1, else return 0 */
    clz     r0, r3
    lsrs    r0, r0, #5
    add     sp, sp, #764
    pop     {r4-r7, pc}

.Lver_fail:
    movs    r0, #0
    add     sp, sp, #764
    pop     {r4-r7, pc}
    .size mc_ed25519_verify, .-mc_ed25519_verify

/* ----------------------------------------------------------------------------
 * u32 mc_ed25519_key_exchange(const u8 *prv64, const u8 *other_pub32,
 *                             u8 *shared32)
 *   r0=prv64, r1=other_pub32, r2=shared32 -> returns 1 (ok) or 0 (fail)
 * ---------------------------------------------------------------------------- */
    .section .bss.mc_ed25519_kex_cache, "aw", %nobits
    .balign 4
g_kex_cache:
    .space 800                      /* 8 slots x 100B: valid(4) + prv(32) + pub(32) + shared(32) */
g_kex_cache_next:
    .space 4

    .section .text.mc_ed25519_key_exchange, "ax", %progbits
    .global mc_ed25519_key_exchange
    .thumb_func
    .type mc_ed25519_key_exchange, %function
mc_ed25519_key_exchange:
    push    {r4-r9, lr}             /* 28 bytes */
    /* Stack layout (516 bytes -> 28+516=544, 8B aligned):
     *   [sp+0..31]    k_clamped (32B)
     *   [sp+32..159]  P_ed      (128B) -> after conversion, reused for ladder temps!
     *   Let's keep non-overlapping clear slots:
     *   [sp+0]    k_clamped (32B)
     *   [sp+32]   x_1       (32B)
     *   [sp+64]   x_2       (32B)
     *   [sp+96]   z_2       (32B)
     *   [sp+128]  x_3       (32B)
     *   [sp+160]  z_3       (32B)
     *   [sp+192]  A         (32B)
     *   [sp+224]  AA        (32B)
     *   [sp+256]  B         (32B)
     *   [sp+288]  BB        (32B)
     *   [sp+320]  E         (32B)
     *   [sp+352]  C         (32B)
     *   [sp+384]  D         (32B)
     *   [sp+416]  DA        (32B)
     *   [sp+448]  CB        (32B)
     *   [sp+480]  tmp       (32B)
     *   Note: [sp+192..319] is 128B, used first as P_ed for ed_decompress!
     */
    sub     sp, sp, #516
    mov     r4, r0                  /* prv64 */
    mov     r5, r1                  /* other_pub32 */
    mov     r6, r2                  /* shared32 */
    mov     r8, r0                  /* preserved prv64 */
    mov     r9, r1                  /* preserved other_pub32 */

    /* 0. Fast 8-slot shared-secret cache lookup on (prv64[0..31], other_pub32[0..31]) */
    ldr     r0, =g_kex_cache
    movs    r7, #8
.Lkex_cscan:
    ldr     r1, [r0, #0]
    cmp     r1, #0
    beq     .Lkex_cnext
    movs    r2, #0
.Lkex_cprv:
    adds    r3, r0, #4
    ldrb    r1, [r3, r2]
    ldrb    r3, [r8, r2]
    cmp     r1, r3
    bne     .Lkex_cnext
    adds    r2, r2, #1
    cmp     r2, #32
    blo     .Lkex_cprv
    movs    r2, #0
.Lkex_cpub:
    adds    r3, r0, #36
    ldrb    r1, [r3, r2]
    ldrb    r3, [r9, r2]
    cmp     r1, r3
    bne     .Lkex_cnext
    adds    r2, r2, #1
    cmp     r2, #32
    blo     .Lkex_cpub
    /* Cache hit: copy shared32 and return 1 */
    adds    r0, r0, #68
    movs    r2, #0
.Lkex_chit:
    ldrb    r1, [r0, r2]
    strb    r1, [r6, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     .Lkex_chit
    movs    r0, #1
    add     sp, sp, #516
    pop     {r4-r9, pc}
.Lkex_cnext:
    adds    r0, r0, #100
    subs    r7, r7, #1
    bne     .Lkex_cscan

    /* 1. Validate other_pub32 lies on the twisted Edwards curve */
    add     r0, sp, #192            /* P_ed (128B at [sp+192..319]) */
    mov     r1, r5
    bl      ed_decompress
    cmp     r0, #0
    beq     .Lkex_fail

    /* 2. Convert Edwards y (at P_ed.Y = sp + 224) to Montgomery u = (1 + y) / (1 - y) */
    add     r0, sp, #352            /* num = 1 + y */
    ldr     r1, =.Lfe_one
    add     r2, sp, #224
    bl      fe_add

    add     r0, sp, #384            /* den = 1 - y */
    ldr     r1, =.Lfe_one
    add     r2, sp, #224
    bl      fe_sub

    add     r0, sp, #384            /* den_inv = inv(1 - y) */
    add     r1, sp, #384
    bl      fe_inv

    add     r0, sp, #32             /* x_1 = num * den_inv */
    add     r1, sp, #352
    add     r2, sp, #384
    bl      fe_mul

    /* 3. Copy & clamp prv64[0..32] -> k_clamped ([sp+0..31]) */
    mov     r0, r4
    mov     r1, sp
    movs    r2, #32
.Lkex_cp_k:
    ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     .Lkex_cp_k
    ldrb    r0, [sp, #0]
    and     r0, r0, #248
    strb    r0, [sp, #0]
    ldrb    r0, [sp, #31]
    and     r0, r0, #63
    orr     r0, r0, #64
    strb    r0, [sp, #31]

    /* 4. RFC 7748 Montgomery ladder: x_2=1, z_2=0, x_3=x_1, z_3=1, swap=0 */
    add     r0, sp, #64
    ldr     r1, =.Lfe_one
    bl      fe_copy
    add     r0, sp, #96
    ldr     r1, =.Lfe_zero
    bl      fe_copy
    add     r0, sp, #128
    add     r1, sp, #32
    bl      fe_copy
    add     r0, sp, #160
    ldr     r1, =.Lfe_one
    bl      fe_copy

    movs    r5, #0                  /* swap */
    movs    r7, #254                /* t = 254 down to 0 */

.Lkex_ladder:
    /* k_t = (k_clamped[t >> 3] >> (t & 7)) & 1 */
    lsrs    r0, r7, #3
    ldrb    r4, [sp, r0]
    and     r1, r7, #7
    lsrs    r4, r4, r1
    and     r4, r4, #1              /* k_t */

    eor     r5, r5, r4              /* swap ^= k_t */
    add     r0, sp, #64
    add     r1, sp, #128
    mov     r2, r5
    bl      fe_cswap
    add     r0, sp, #96
    add     r1, sp, #160
    mov     r2, r5
    bl      fe_cswap
    mov     r5, r4                  /* swap = k_t */

    /* A = x_2 + z_2; AA = A^2 */
    add     r0, sp, #192
    add     r1, sp, #64
    add     r2, sp, #96
    bl      fe_add
    add     r0, sp, #224
    add     r1, sp, #192
    bl      fe_sq

    /* B = x_2 - z_2; BB = B^2 */
    add     r0, sp, #256
    add     r1, sp, #64
    add     r2, sp, #96
    bl      fe_sub
    add     r0, sp, #288
    add     r1, sp, #256
    bl      fe_sq

    /* E = AA - BB */
    add     r0, sp, #320
    add     r1, sp, #224
    add     r2, sp, #288
    bl      fe_sub

    /* C = x_3 + z_3; D = x_3 - z_3 */
    add     r0, sp, #352
    add     r1, sp, #128
    add     r2, sp, #160
    bl      fe_add
    add     r0, sp, #384
    add     r1, sp, #128
    add     r2, sp, #160
    bl      fe_sub

    /* DA = D * A; CB = C * B */
    add     r0, sp, #416
    add     r1, sp, #384
    add     r2, sp, #192
    bl      fe_mul
    add     r0, sp, #448
    add     r1, sp, #352
    add     r2, sp, #256
    bl      fe_mul

    /* x_3 = (DA + CB)^2 */
    add     r0, sp, #480
    add     r1, sp, #416
    add     r2, sp, #448
    bl      fe_add
    add     r0, sp, #128
    add     r1, sp, #480
    bl      fe_sq

    /* z_3 = x_1 * (DA - CB)^2 */
    add     r0, sp, #480
    add     r1, sp, #416
    add     r2, sp, #448
    bl      fe_sub
    add     r0, sp, #480
    add     r1, sp, #480
    bl      fe_sq
    add     r0, sp, #160
    add     r1, sp, #32
    add     r2, sp, #480
    bl      fe_mul

    /* x_2 = AA * BB */
    add     r0, sp, #64
    add     r1, sp, #224
    add     r2, sp, #288
    bl      fe_mul

    /* z_2 = E * (AA + a24 * E) */
    add     r0, sp, #480
    add     r1, sp, #320
    ldr     r2, =.Lfe_a24
    bl      fe_mul
    add     r0, sp, #480
    add     r1, sp, #224
    add     r2, sp, #480
    bl      fe_add
    add     r0, sp, #96
    add     r1, sp, #320
    add     r2, sp, #480
    bl      fe_mul

    subs    r7, r7, #1
    bpl     .Lkex_ladder

    /* Final conditional swap */
    add     r0, sp, #64
    add     r1, sp, #128
    mov     r2, r5
    bl      fe_cswap
    add     r0, sp, #96
    add     r1, sp, #160
    mov     r2, r5
    bl      fe_cswap

    /* res = x_2 * inv(z_2), canonicalize */
    add     r0, sp, #96
    add     r1, sp, #96
    bl      fe_inv
    add     r0, sp, #64
    add     r1, sp, #64
    add     r2, sp, #96
    bl      fe_mul
    add     r0, sp, #64
    add     r1, sp, #64
    bl      fe_reduce_canon

    /* Reject all-zero output (small-order / neutral point) */
    add     r0, sp, #64
    bl      fe_is_zero
    cbnz    r0, .Lkex_fail

    /* Output 32-byte shared secret */
    mov     r0, r6
    add     r1, sp, #64
    bl      fe_to_bytes

    /* Store (prv64[0..31], other_pub32[0..31], shared32) into 8-slot cache */
    ldr     r1, =g_kex_cache_next
    ldr     r2, [r1]
    and     r3, r2, #7
    adds    r2, r3, #1
    and     r2, r2, #7
    str     r2, [r1]
    movs    r1, #100
    ldr     r0, =g_kex_cache
    mla     r0, r3, r1, r0
    movs    r1, #1
    str     r1, [r0, #0]
    movs    r2, #0
.Lkex_cstore:
    ldrb    r1, [r8, r2]
    adds    r3, r0, #4
    strb    r1, [r3, r2]
    ldrb    r1, [r9, r2]
    adds    r3, r0, #36
    strb    r1, [r3, r2]
    ldrb    r1, [r6, r2]
    adds    r3, r0, #68
    strb    r1, [r3, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     .Lkex_cstore

    movs    r0, #1
    add     sp, sp, #516
    pop     {r4-r9, pc}

.Lkex_fail:
    movs    r0, #0
    add     sp, sp, #516
    pop     {r4-r9, pc}
    .size mc_ed25519_key_exchange, .-mc_ed25519_key_exchange
