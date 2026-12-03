/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) BLE Security Manager Crypto
 * Bluetooth Core Spec v5.3 [Vol 3] Part H §2.2 + RFC 4493 AES-CMAC
 *
 * Reuses mc_aes128_expand_key and mc_aes128_encrypt_block from
 * arch/arm/crypto/aes128.S (ZERO duplicate AES S-box!).
 *
 * Exports:
 *   void mc_ble_cmac(const u8 *key16, const u8 *msg, u32 msg_len, u8 *mac16)
 *   void mc_ble_f4(const u8 *u32, const u8 *v32, const u8 *x16, u8 z, u8 *out16)
 *   void mc_ble_f5(const u8 *w32, const u8 *n1_16, const u8 *n2_16,
 *                  const u8 *a1_7, const u8 *a2_7, u8 *mackey16, u8 *ltk16)
 *   void mc_ble_f6(const u8 *w16, const u8 *n1_16, const u8 *n2_16,
 *                  const u8 *r16, const u8 *iocap3, const u8 *a1_7,
 *                  const u8 *a2_7, u8 *out16)
 *   u32  mc_ble_g2(const u8 *u32, const u8 *v32, const u8 *x16, const u8 *y16)
 *   void mc_ble_ah(const u8 *irk16, const u8 *prand3, u8 *hash3)
 *   u32  mc_ble_rpa_resolves(const u8 *irk16_air, const u8 *addr6_air)
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb

    .section .rodata.ble_crypto_consts, "a", %progbits
    .balign 4
/* f5 salt: 0x6C888391AAF5A53860370BDB5A6083BE */
.Lble_f5_salt:
    .byte 0x6C,0x88,0x83,0x91,0xAA,0xF5,0xA5,0x38
    .byte 0x60,0x37,0x0B,0xDB,0x5A,0x60,0x83,0xBE

/* ============================================================================
 * Local Helpers
 * ============================================================================ */
    .section .text.ble_crypto_internal, "ax", %progbits

/* ble_memcpy(u8 *dst, const u8 *src, u32 len) -> returns r0 = dst + len */
    .thumb_func
    .type ble_memcpy, %function
ble_memcpy:
    cbz     r2, .Lbmcp_done
.Lbmcp_loop:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lbmcp_loop
.Lbmcp_done:
    bx      lr
    .size ble_memcpy, .-ble_memcpy

/* ble_cmac_double(u8 *v16) — GF(2^128) left-shift by 1, conditional XOR 0x87 */
    .thumb_func
    .type ble_cmac_double, %function
ble_cmac_double:
    push    {r4, lr}
    ldrb    r1, [r0, #0]
    lsrs    r1, r1, #7              /* carry = MSB of v[0] */
    rsb     r1, r1, #0              /* mask = 0xFFFFFFFF if carry else 0 */
    and     r1, r1, #0x87           /* rb = carry ? 0x87 : 0 */

    movs    r2, #0
.Lbcd_loop:
    ldrb    r3, [r0, r2]
    adds    r12, r2, #1
    ldrb    r4, [r0, r12]
    lsls    r3, r3, #1
    orr     r3, r3, r4, lsr #7
    strb    r3, [r0, r2]
    mov     r2, r12
    cmp     r2, #15
    bne     .Lbcd_loop

    ldrb    r3, [r0, #15]
    lsls    r3, r3, #1
    eor     r3, r3, r1
    strb    r3, [r0, #15]
    pop     {r4, pc}
    .size ble_cmac_double, .-ble_cmac_double

/* ============================================================================
 * void mc_ble_cmac(const u8 *key16, const u8 *msg, u32 msg_len, u8 *mac16)
 *   r0 = key16, r1 = msg, r2 = msg_len, r3 = mac16
 * ============================================================================ */
    .section .text.mc_ble_cmac, "ax", %progbits
    .global mc_ble_cmac
    .thumb_func
    .type mc_ble_cmac, %function
mc_ble_cmac:
    push    {r4-r8, lr}             /* 24 bytes */
    /* Stack layout (224 bytes -> 24+224=248, 8B aligned):
     *   [sp+0..15]    state[16]
     *   [sp+16..31]   block[16]
     *   [sp+32..47]   last_key[16]
     *   [sp+48..223]  rk[176] */
    sub     sp, sp, #224
    mov     r4, r1                  /* msg ptr */
    mov     r5, r2                  /* remaining msg_len */
    mov     r6, r3                  /* mac16 out */

    /* Expand AES-128 key into rk[176] */
    add     r1, sp, #48
    bl      mc_aes128_expand_key

    /* Zero state[16], block[16], last_key[16] (48 bytes = 12 words) */
    movs    r0, #0
    mov     r1, sp
    movs    r2, #12
.Lcmac_zero:
    str     r0, [r1], #4
    subs    r2, r2, #1
    bne     .Lcmac_zero

    /* K1 = double(AES_K(0^128)) */
    add     r0, sp, #48             /* rk */
    add     r1, sp, #32             /* last_key */
    bl      mc_aes128_encrypt_block
    add     r0, sp, #32
    bl      ble_cmac_double

    /* Handle empty message (msg_len == 0) */
    cbz     r5, .Lcmac_pad_empty

    /* Process all complete non-final blocks while rem > 16 */
.Lcmac_full_loop:
    cmp     r5, #16
    bls     .Lcmac_last_block

    movs    r0, #0
.Lcmac_xor_full:
    ldrb    r1, [sp, r0]
    ldrb    r2, [r4, r0]
    eor     r1, r1, r2
    strb    r1, [sp, r0]
    adds    r0, r0, #1
    cmp     r0, #16
    bne     .Lcmac_xor_full

    add     r0, sp, #48
    mov     r1, sp
    bl      mc_aes128_encrypt_block

    adds    r4, r4, #16
    subs    r5, r5, #16
    b       .Lcmac_full_loop

.Lcmac_last_block:
    /* Copy remaining 1..16 bytes into block[16] (already zeroed) */
    add     r0, sp, #16
    mov     r1, r4
    mov     r2, r5
    bl      ble_memcpy

    cmp     r5, #16
    beq     .Lcmac_finalize

    /* Partial last block: append 0x80 and derive K2 = double(K1) */
    add     r0, sp, #16
    movs    r1, #0x80
    strb    r1, [r0, r5]
    add     r0, sp, #32
    bl      ble_cmac_double
    b       .Lcmac_finalize

.Lcmac_pad_empty:
    movs    r1, #0x80
    strb    r1, [sp, #16]
    add     r0, sp, #32
    bl      ble_cmac_double

.Lcmac_finalize:
    /* state ^= block ^ last_key */
    mov     r7, sp                  /* state */
    add     r8, sp, #16             /* block */
    add     r3, sp, #32             /* last_key */
    movs    r0, #0
.Lcmac_xor_fin:
    ldrb    r1, [r7, r0]
    ldrb    r2, [r8, r0]
    eor     r1, r1, r2
    ldrb    r2, [r3, r0]
    eor     r1, r1, r2
    strb    r1, [r7, r0]
    adds    r0, r0, #1
    cmp     r0, #16
    bne     .Lcmac_xor_fin

    /* Encrypt final block */
    add     r0, sp, #48
    mov     r1, sp
    bl      mc_aes128_encrypt_block

    /* Copy state to mac16 */
    mov     r0, r6
    mov     r1, sp
    movs    r2, #16
    bl      ble_memcpy

    add     sp, sp, #224
    pop     {r4-r8, pc}
    .size mc_ble_cmac, .-mc_ble_cmac

/* ============================================================================
 * void mc_ble_f4(const u8 *u32, const u8 *v32, const u8 *x16, u8 z, u8 *out16)
 *   r0 = u32, r1 = v32, r2 = x16, r3 = z, [sp+0] = out16
 * ============================================================================ */
    .section .text.mc_ble_f4, "ax", %progbits
    .global mc_ble_f4
    .thumb_func
    .type mc_ble_f4, %function
mc_ble_f4:
    push    {r4-r6, lr}             /* 16 bytes -> out16 at [sp+16] */
    sub     sp, sp, #72             /* 65B msg + 7B pad -> 88B (8B aligned), out16 at [sp+88] */
    mov     r4, r1                  /* v32 */
    mov     r5, r2                  /* x16 */
    mov     r6, r3                  /* z */

    mov     r1, r0                  /* src = u32 */
    mov     r0, sp                  /* dst = buf */
    movs    r2, #32
    bl      ble_memcpy              /* r0 = sp+32 */

    mov     r1, r4                  /* src = v32 */
    movs    r2, #32
    bl      ble_memcpy              /* r0 = sp+64 */

    strb    r6, [r0]                /* buf[64] = z */

    mov     r0, r5                  /* key = x16 */
    mov     r1, sp                  /* msg */
    movs    r2, #65                 /* len = 65 */
    ldr     r3, [sp, #88]           /* out16 */
    bl      mc_ble_cmac

    add     sp, sp, #72
    pop     {r4-r6, pc}
    .size mc_ble_f4, .-mc_ble_f4

/* ============================================================================
 * void mc_ble_f5(const u8 *w32, const u8 *n1_16, const u8 *n2_16,
 *                const u8 *a1_7, const u8 *a2_7, u8 *mackey16, u8 *ltk16)
 *   r0=w32, r1=n1_16, r2=n2_16, r3=a1_7,
 *   [sp+0]=a2_7, [sp+4]=mackey16, [sp+8]=ltk16
 * ============================================================================ */
    .section .text.mc_ble_f5, "ax", %progbits
    .global mc_ble_f5
    .thumb_func
    .type mc_ble_f5, %function
mc_ble_f5:
    push    {r4-r7, lr}             /* 20 bytes -> stack args at sp+20,24,28 */
    /* Local stack (76 bytes -> 20+76=96, 8B aligned):
     *   [sp+0..15]   T[16]
     *   [sp+16..68]  M[53]
     *   [sp+69..75]  pad
     *   [sp+96]      a2_7
     *   [sp+100]     mackey16
     *   [sp+104]     ltk16 */
    sub     sp, sp, #76
    mov     r4, r1                  /* n1_16 */
    mov     r5, r2                  /* n2_16 */
    mov     r6, r3                  /* a1_7 */

    /* T = CMAC(SALT, w32, 32) */
    mov     r1, r0                  /* msg = w32 */
    ldr     r0, =.Lble_f5_salt
    movs    r2, #32
    mov     r3, sp                  /* T */
    bl      mc_ble_cmac

    /* Build M[0..52] at sp+16 */
    add     r0, sp, #16
    movs    r1, #0
    strb    r1, [r0], #1            /* counter = 0 */
    movs    r1, #'b'
    strb    r1, [r0], #1
    movs    r1, #'t'
    strb    r1, [r0], #1
    movs    r1, #'l'
    strb    r1, [r0], #1
    movs    r1, #'e'
    strb    r1, [r0], #1

    mov     r1, r4                  /* n1 (16B) */
    movs    r2, #16
    bl      ble_memcpy

    mov     r1, r5                  /* n2 (16B) */
    movs    r2, #16
    bl      ble_memcpy

    mov     r1, r6                  /* a1 (7B) */
    movs    r2, #7
    bl      ble_memcpy

    ldr     r1, [sp, #96]           /* a2 (7B) */
    movs    r2, #7
    bl      ble_memcpy

    movs    r1, #0x01
    strb    r1, [r0], #1            /* len hi = 0x01 (256 bits) */
    movs    r1, #0x00
    strb    r1, [r0]                /* len lo = 0x00 */

    /* MacKey = CMAC(T, M with counter=0, 53) */
    mov     r0, sp                  /* T */
    add     r1, sp, #16             /* M */
    movs    r2, #53
    ldr     r3, [sp, #100]          /* mackey16 */
    bl      mc_ble_cmac

    /* LTK = CMAC(T, M with counter=1, 53) */
    movs    r1, #1
    strb    r1, [sp, #16]
    mov     r0, sp                  /* T */
    add     r1, sp, #16             /* M */
    movs    r2, #53
    ldr     r3, [sp, #104]          /* ltk16 */
    bl      mc_ble_cmac

    add     sp, sp, #76
    pop     {r4-r7, pc}
    .size mc_ble_f5, .-mc_ble_f5

/* ============================================================================
 * void mc_ble_f6(const u8 *w16, const u8 *n1_16, const u8 *n2_16,
 *                const u8 *r16, const u8 *iocap3, const u8 *a1_7,
 *                const u8 *a2_7, u8 *out16)
 *   r0=w16, r1=n1_16, r2=n2_16, r3=r16,
 *   [sp+0]=iocap3, [sp+4]=a1_7, [sp+8]=a2_7, [sp+12]=out16
 * ============================================================================ */
    .section .text.mc_ble_f6, "ax", %progbits
    .global mc_ble_f6
    .thumb_func
    .type mc_ble_f6, %function
mc_ble_f6:
    push    {r4-r7, lr}             /* 20 bytes */
    /* Local stack (68 bytes -> 20+68=88, 8B aligned):
     *   [sp+0..64]   M[65]
     *   [sp+88]      iocap3
     *   [sp+92]      a1_7
     *   [sp+96]      a2_7
     *   [sp+100]     out16 */
    sub     sp, sp, #68
    mov     r4, r0                  /* w16 */
    mov     r5, r2                  /* n2_16 */
    mov     r6, r3                  /* r16 */

    mov     r0, sp                  /* dst */
    /* r1 already n1_16 */
    movs    r2, #16
    bl      ble_memcpy

    mov     r1, r5                  /* n2 (16B) */
    movs    r2, #16
    bl      ble_memcpy

    mov     r1, r6                  /* r16 (16B) */
    movs    r2, #16
    bl      ble_memcpy

    ldr     r1, [sp, #88]           /* iocap (3B) */
    movs    r2, #3
    bl      ble_memcpy

    ldr     r1, [sp, #92]           /* a1 (7B) */
    movs    r2, #7
    bl      ble_memcpy

    ldr     r1, [sp, #96]           /* a2 (7B) */
    movs    r2, #7
    bl      ble_memcpy

    mov     r0, r4                  /* key = w16 */
    mov     r1, sp                  /* msg = M */
    movs    r2, #65
    ldr     r3, [sp, #100]          /* out16 */
    bl      mc_ble_cmac

    add     sp, sp, #68
    pop     {r4-r7, pc}
    .size mc_ble_f6, .-mc_ble_f6

/* ============================================================================
 * u32 mc_ble_g2(const u8 *u32, const u8 *v32, const u8 *x16, const u8 *y16)
 *   Returns (AES-CMAC_X(U || V || Y) mod 2^32) mod 1,000,000
 * ============================================================================ */
    .section .text.mc_ble_g2, "ax", %progbits
    .global mc_ble_g2
    .thumb_func
    .type mc_ble_g2, %function
mc_ble_g2:
    push    {r4-r6, lr}             /* 16 bytes */
    /* Local stack (96 bytes -> 16+96=112, 8B aligned):
     *   [sp+0..79]   M[80] = U || V || Y
     *   [sp+80..95]  mac[16] */
    sub     sp, sp, #96
    mov     r4, r1                  /* v32 */
    mov     r5, r2                  /* x16 */
    mov     r6, r3                  /* y16 */

    mov     r1, r0                  /* u32 */
    mov     r0, sp
    movs    r2, #32
    bl      ble_memcpy

    mov     r1, r4                  /* v32 */
    movs    r2, #32
    bl      ble_memcpy

    mov     r1, r6                  /* y16 */
    movs    r2, #16
    bl      ble_memcpy

    mov     r0, r5                  /* key = x16 */
    mov     r1, sp                  /* msg = M */
    movs    r2, #80
    add     r3, sp, #80             /* mac[16] */
    bl      mc_ble_cmac

    /* Read last 4 bytes of mac as big-endian u32 */
    ldrb    r0, [sp, #92]
    ldrb    r1, [sp, #93]
    ldrb    r2, [sp, #94]
    ldrb    r3, [sp, #95]
    orr     r0, r1, r0, lsl #8
    orr     r0, r2, r0, lsl #8
    orr     r0, r3, r0, lsl #8

    /* Modulo 1,000,000 */
    ldr     r1, =1000000
    udiv    r2, r0, r1
    mls     r0, r2, r1, r0

    add     sp, sp, #96
    pop     {r4-r6, pc}
    .size mc_ble_g2, .-mc_ble_g2

/* ============================================================================
 * void mc_ble_ah(const u8 *irk16, const u8 *prand3, u8 *hash3)
 *   r0 = irk16 (spec BE order), r1 = prand3 (BE), r2 = hash3 (BE)
 * ============================================================================ */
    .section .text.mc_ble_ah, "ax", %progbits
    .global mc_ble_ah
    .thumb_func
    .type mc_ble_ah, %function
mc_ble_ah:
    push    {r4-r5, lr}             /* 12 bytes */
    /* Stack (196 bytes -> 12+196=208, 8B aligned):
     *   [sp+0..15]    block[16]
     *   [sp+16..191]  rk[176]
     *   [sp+192..195] pad */
    sub     sp, sp, #196
    mov     r4, r1                  /* prand3 */
    mov     r5, r2                  /* hash3 */

    add     r1, sp, #16             /* rk[176] */
    bl      mc_aes128_expand_key

    /* block = [0*13 || prand3[0..2]] */
    movs    r0, #0
    str     r0, [sp, #0]
    str     r0, [sp, #4]
    str     r0, [sp, #8]
    str     r0, [sp, #12]
    ldrb    r1, [r4, #0]
    ldrb    r2, [r4, #1]
    ldrb    r3, [r4, #2]
    strb    r1, [sp, #13]
    strb    r2, [sp, #14]
    strb    r3, [sp, #15]

    add     r0, sp, #16             /* rk */
    mov     r1, sp                  /* block */
    bl      mc_aes128_encrypt_block

    ldrb    r1, [sp, #13]
    ldrb    r2, [sp, #14]
    ldrb    r3, [sp, #15]
    strb    r1, [r5, #0]
    strb    r2, [r5, #1]
    strb    r3, [r5, #2]

    add     sp, sp, #196
    pop     {r4-r5, pc}
    .size mc_ble_ah, .-mc_ble_ah

/* ============================================================================
 * u32 mc_ble_rpa_resolves(const u8 *irk16_air, const u8 *addr6_air) -> 1/0
 *   r0 = irk16 (on-air LE), r1 = addr6 (on-air LE)
 * ============================================================================ */
    .section .text.mc_ble_rpa_resolves, "ax", %progbits
    .global mc_ble_rpa_resolves
    .thumb_func
    .type mc_ble_rpa_resolves, %function
mc_ble_rpa_resolves:
    /* Quick check: RPA top 2 bits of MSB (addr[5]) MUST be 0b01 (0x40) */
    ldrb    r2, [r1, #5]
    and     r3, r2, #0xC0
    cmp     r3, #0x40
    bne     .Lrpa_no

    push    {r4, lr}                /* 8 bytes */
    /* Stack (24 bytes -> 8+24=32, 8B aligned):
     *   [sp+0..15]  irk_be[16]
     *   [sp+16..18] prand[3]
     *   [sp+20..22] hash[3] */
    sub     sp, sp, #24
    mov     r4, r1                  /* addr6_air */

    /* prand = [addr[5], addr[4], addr[3]] */
    strb    r2, [sp, #16]
    ldrb    r2, [r4, #4]
    strb    r2, [sp, #17]
    ldrb    r2, [r4, #3]
    strb    r2, [sp, #18]

    /* irk_be = reverse(irk16_air) */
    movs    r2, #0
    movs    r3, #15
.Lrpa_flip:
    ldrb    r12, [r0, r3]
    strb    r12, [sp, r2]
    adds    r2, r2, #1
    subs    r3, r3, #1
    bpl     .Lrpa_flip

    /* hash = ah(irk_be, prand) */
    mov     r0, sp
    add     r1, sp, #16
    add     r2, sp, #20
    bl      mc_ble_ah

    /* Constant-time compare hash[0..2] == [addr[2], addr[1], addr[0]] */
    ldrb    r0, [sp, #20]
    ldrb    r1, [r4, #2]
    eor     r2, r0, r1
    ldrb    r0, [sp, #21]
    ldrb    r1, [r4, #1]
    eor     r0, r0, r1
    orr     r2, r2, r0
    ldrb    r0, [sp, #22]
    ldrb    r1, [r4, #0]
    eor     r0, r0, r1
    orr     r2, r2, r0

    clz     r0, r2
    lsrs    r0, r0, #5

    add     sp, sp, #24
    pop     {r4, pc}

.Lrpa_no:
    movs    r0, #0
    bx      lr
    .size mc_ble_rpa_resolves, .-mc_ble_rpa_resolves
