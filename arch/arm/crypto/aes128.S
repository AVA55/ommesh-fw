/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) AES-128 & Encrypt-then-MAC
 * FIPS-197 AES-128-ECB + MeshCore 2-byte HMAC-SHA256 encrypt-then-MAC
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb

.macro XTIME reg
    lsl     \reg, \reg, #1
    tst     \reg, #0x100
    it      ne
    eorne   \reg, \reg, #0x1b
    uxtb    \reg, \reg
.endm

    .section .rodata.aes_sbox, "a", %progbits
    .balign 4
.Laes_sbox:
    .byte 0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76
    .byte 0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0
    .byte 0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15
    .byte 0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75
    .byte 0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84
    .byte 0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf
    .byte 0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8
    .byte 0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2
    .byte 0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73
    .byte 0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb
    .byte 0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79
    .byte 0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08
    .byte 0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a
    .byte 0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e
    .byte 0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf
    .byte 0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16

    .section .rodata.aes_inv_sbox, "a", %progbits
    .balign 4
.Laes_inv_sbox:
    .byte 0x52,0x09,0x6a,0xd5,0x30,0x36,0xa5,0x38,0xbf,0x40,0xa3,0x9e,0x81,0xf3,0xd7,0xfb
    .byte 0x7c,0xe3,0x39,0x82,0x9b,0x2f,0xff,0x87,0x34,0x8e,0x43,0x44,0xc4,0xde,0xe9,0xcb
    .byte 0x54,0x7b,0x94,0x32,0xa6,0xc2,0x23,0x3d,0xee,0x4c,0x95,0x0b,0x42,0xfa,0xc3,0x4e
    .byte 0x08,0x2e,0xa1,0x66,0x28,0xd9,0x24,0xb2,0x76,0x5b,0xa2,0x49,0x6d,0x8b,0xd1,0x25
    .byte 0x72,0xf8,0xf6,0x64,0x86,0x68,0x98,0x16,0xd4,0xa4,0x5c,0xcc,0x5d,0x65,0xb6,0x92
    .byte 0x6c,0x70,0x48,0x50,0xfd,0xed,0xb9,0xda,0x5e,0x15,0x46,0x57,0xa7,0x8d,0x9d,0x84
    .byte 0x90,0xd8,0xab,0x00,0x8c,0xbc,0xd3,0x0a,0xf7,0xe4,0x58,0x05,0xb8,0xb3,0x45,0x06
    .byte 0xd0,0x2c,0x1e,0x8f,0xca,0x3f,0x0f,0x02,0xc1,0xaf,0xbd,0x03,0x01,0x13,0x8a,0x6b
    .byte 0x3a,0x91,0x11,0x41,0x4f,0x67,0xdc,0xea,0x97,0xf2,0xcf,0xce,0xf0,0xb4,0xe6,0x73
    .byte 0x96,0xac,0x74,0x22,0xe7,0xad,0x35,0x85,0xe2,0xf9,0x37,0xe8,0x1c,0x75,0xdf,0x6e
    .byte 0x47,0xf1,0x1a,0x71,0x1d,0x29,0xc5,0x89,0x6f,0xb7,0x62,0x0e,0xaa,0x18,0xbe,0x1b
    .byte 0xfc,0x56,0x3e,0x4b,0xc6,0xd2,0x79,0x20,0x9a,0xdb,0xc0,0xfe,0x78,0xcd,0x5a,0xf4
    .byte 0x1f,0xdd,0xa8,0x33,0x88,0x07,0xc7,0x31,0xb1,0x12,0x10,0x59,0x27,0x80,0xec,0x5f
    .byte 0x60,0x51,0x7f,0xa9,0x19,0xb5,0x4a,0x0d,0x2d,0xe5,0x7a,0x9f,0x93,0xc9,0x9c,0xef
    .byte 0xa0,0xe0,0x3b,0x4d,0xae,0x2a,0xf5,0xb0,0xc8,0xeb,0xbb,0x3c,0x83,0x53,0x99,0x61
    .byte 0x17,0x2b,0x04,0x7e,0xba,0x77,0xd6,0x26,0xe1,0x69,0x14,0x63,0x55,0x21,0x0c,0x7d

/* ----------------------------------------------------------------------------
 * void mc_aes128_expand_key(const u8 *key16, u8 *rk176)
 *   r0 = key16, r1 = rk176
 * ---------------------------------------------------------------------------- */
    .section .text.mc_aes128_expand_key, "ax", %progbits
    .global mc_aes128_expand_key
    .thumb_func
    .type mc_aes128_expand_key, %function
mc_aes128_expand_key:
    push    {r4-r11, lr}
    /* Copy initial 16-byte key to rk[0..15] */
    mov     r2, r0
    mov     r3, r1
    movs    r4, #16
.Laes_ek_cp0:
    ldrb    r5, [r2], #1
    strb    r5, [r3], #1
    subs    r4, r4, #1
    bne     .Laes_ek_cp0

    ldr     r11, =.Laes_sbox
    mov     r2, r1                  /* prev = rk + (r-1)*16 */
    add     r3, r1, #16             /* dst  = rk + r*16 */
    movs    r4, #1                  /* rcon */
    movs    r5, #10                 /* rounds */

.Laes_ek_round:
    /* t = [SBOX[prev[13]] ^ rcon, SBOX[prev[14]], SBOX[prev[15]], SBOX[prev[12]]] */
    ldrb    r6, [r2, #13]
    ldrb    r6, [r11, r6]
    eor     r6, r6, r4
    ldrb    r7, [r2, #14]
    ldrb    r7, [r11, r7]
    ldrb    r8, [r2, #15]
    ldrb    r8, [r11, r8]
    ldrb    r9, [r2, #12]
    ldrb    r9, [r11, r9]

    XTIME   r4                      /* rcon = xtime(rcon) */

    movs    r10, #4                 /* 4 columns */
.Laes_ek_col:
    ldrb    r12, [r2], #1
    eor     r6, r6, r12
    strb    r6, [r3], #1
    ldrb    r12, [r2], #1
    eor     r7, r7, r12
    strb    r7, [r3], #1
    ldrb    r12, [r2], #1
    eor     r8, r8, r12
    strb    r8, [r3], #1
    ldrb    r12, [r2], #1
    eor     r9, r9, r12
    strb    r9, [r3], #1
    subs    r10, r10, #1
    bne     .Laes_ek_col
    /* Note: r2 advanced by 16 -> now points to just-written round key! */

    subs    r5, r5, #1
    bne     .Laes_ek_round

    pop     {r4-r11, pc}
    .size mc_aes128_expand_key, .-mc_aes128_expand_key

/* ----------------------------------------------------------------------------
 * void mc_aes128_encrypt_block(const u8 *rk176, u8 *block16)
 *   r0 = rk176, r1 = block16 (in-place)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_aes128_encrypt_block, "ax", %progbits
    .global mc_aes128_encrypt_block
    .thumb_func
    .type mc_aes128_encrypt_block, %function
mc_aes128_encrypt_block:
    push    {r4-r11, lr}
    /* Initial AddRoundKey with rk[0] */
    movs    r2, #0
.Laes_enc_ark0:
    ldrb    r3, [r1, r2]
    ldrb    r4, [r0, r2]
    eor     r3, r3, r4
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r2, #16
    bne     .Laes_enc_ark0

    add     r0, r0, #16             /* rk ptr -> rk[1] */
    movs    r2, #1                  /* round = 1..10 */
    ldr     lr, =.Laes_sbox

.Laes_enc_round:
    /* SubBytes */
    movs    r3, #0
.Laes_enc_sub:
    ldrb    r4, [r1, r3]
    ldrb    r4, [lr, r4]
    strb    r4, [r1, r3]
    adds    r3, r3, #1
    cmp     r3, #16
    bne     .Laes_enc_sub

    /* ShiftRows in-place on block16 (r1) */
    /* Row 1: (1,5,9,13) <- (5,9,13,1) */
    ldrb    r4, [r1, #1]
    ldrb    r5, [r1, #5]
    ldrb    r6, [r1, #9]
    ldrb    r7, [r1, #13]
    strb    r5, [r1, #1]
    strb    r6, [r1, #5]
    strb    r7, [r1, #9]
    strb    r4, [r1, #13]
    /* Row 2: swap (2,10), (6,14) */
    ldrb    r4, [r1, #2]
    ldrb    r5, [r1, #10]
    strb    r5, [r1, #2]
    strb    r4, [r1, #10]
    ldrb    r4, [r1, #6]
    ldrb    r5, [r1, #14]
    strb    r5, [r1, #6]
    strb    r4, [r1, #14]
    /* Row 3: (3,7,11,15) <- (15,3,7,11) */
    ldrb    r4, [r1, #3]
    ldrb    r5, [r1, #7]
    ldrb    r6, [r1, #11]
    ldrb    r7, [r1, #15]
    strb    r7, [r1, #3]
    strb    r4, [r1, #7]
    strb    r5, [r1, #11]
    strb    r6, [r1, #15]

    cmp     r2, #10
    beq     .Laes_enc_ark

    /* MixColumns for 4 columns */
    mov     r3, r1
    movs    r12, #4
.Laes_enc_mc:
    ldrb    r4, [r3, #0]            /* a0 */
    ldrb    r5, [r3, #1]            /* a1 */
    ldrb    r6, [r3, #2]            /* a2 */
    ldrb    r7, [r3, #3]            /* a3 */

    eor     r8, r4, r5
    eor     r8, r8, r6
    eor     r8, r8, r7              /* x = a0^a1^a2^a3 */

    eor     r9, r4, r5
    XTIME   r9
    eor     r9, r9, r8
    eor     r9, r9, r4              /* a0 ^ x ^ xtime(a0^a1) */

    eor     r10, r5, r6
    XTIME   r10
    eor     r10, r10, r8
    eor     r10, r10, r5            /* a1 ^ x ^ xtime(a1^a2) */

    eor     r11, r6, r7
    XTIME   r11
    eor     r11, r11, r8
    eor     r11, r11, r6            /* a2 ^ x ^ xtime(a2^a3) */

    eor     r7, r7, r4
    XTIME   r7
    eor     r7, r7, r8
    ldrb    r4, [r3, #3]
    eor     r7, r7, r4              /* a3 ^ x ^ xtime(a3^a0) */

    strb    r9,  [r3, #0]
    strb    r10, [r3, #1]
    strb    r11, [r3, #2]
    strb    r7,  [r3, #3]
    adds    r3, r3, #4
    subs    r12, r12, #1
    bne     .Laes_enc_mc

.Laes_enc_ark:
    /* AddRoundKey with current round key [r0] */
    movs    r3, #0
.Laes_enc_ark_loop:
    ldrb    r4, [r1, r3]
    ldrb    r5, [r0, r3]
    eor     r4, r4, r5
    strb    r4, [r1, r3]
    adds    r3, r3, #1
    cmp     r3, #16
    bne     .Laes_enc_ark_loop

    adds    r0, r0, #16
    adds    r2, r2, #1
    cmp     r2, #11
    bne     .Laes_enc_round

    pop     {r4-r11, pc}
    .size mc_aes128_encrypt_block, .-mc_aes128_encrypt_block

/* ----------------------------------------------------------------------------
 * void mc_aes128_decrypt_block(const u8 *rk176, u8 *block16)
 *   r0 = rk176, r1 = block16 (in-place)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_aes128_decrypt_block, "ax", %progbits
    .global mc_aes128_decrypt_block
    .thumb_func
    .type mc_aes128_decrypt_block, %function
mc_aes128_decrypt_block:
    push    {r4-r11, lr}
    add     r0, r0, #160            /* rk ptr -> rk[10] */

    /* Initial AddRoundKey with rk[10] */
    movs    r2, #0
.Laes_dec_ark10:
    ldrb    r3, [r1, r2]
    ldrb    r4, [r0, r2]
    eor     r3, r3, r4
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r2, #16
    bne     .Laes_dec_ark10

    subs    r0, r0, #16             /* rk ptr -> rk[9] */
    movs    r2, #9                  /* round = 9 down to 0 */
    ldr     lr, =.Laes_inv_sbox

.Laes_dec_round:
    /* InvShiftRows in-place on block16 (r1) */
    /* Row 1: (1,5,9,13) <- (13,1,5,9) */
    ldrb    r4, [r1, #1]
    ldrb    r5, [r1, #5]
    ldrb    r6, [r1, #9]
    ldrb    r7, [r1, #13]
    strb    r7, [r1, #1]
    strb    r4, [r1, #5]
    strb    r5, [r1, #9]
    strb    r6, [r1, #13]
    /* Row 2: swap (2,10), (6,14) */
    ldrb    r4, [r1, #2]
    ldrb    r5, [r1, #10]
    strb    r5, [r1, #2]
    strb    r4, [r1, #10]
    ldrb    r4, [r1, #6]
    ldrb    r5, [r1, #14]
    strb    r5, [r1, #6]
    strb    r4, [r1, #14]
    /* Row 3: (3,7,11,15) <- (7,11,15,3) */
    ldrb    r4, [r1, #3]
    ldrb    r5, [r1, #7]
    ldrb    r6, [r1, #11]
    ldrb    r7, [r1, #15]
    strb    r5, [r1, #3]
    strb    r6, [r1, #7]
    strb    r7, [r1, #11]
    strb    r4, [r1, #15]

    /* InvSubBytes */
    movs    r3, #0
.Laes_dec_sub:
    ldrb    r4, [r1, r3]
    ldrb    r4, [lr, r4]
    strb    r4, [r1, r3]
    adds    r3, r3, #1
    cmp     r3, #16
    bne     .Laes_dec_sub

    /* AddRoundKey with rk[r] */
    movs    r3, #0
.Laes_dec_ark_loop:
    ldrb    r4, [r1, r3]
    ldrb    r5, [r0, r3]
    eor     r4, r4, r5
    strb    r4, [r1, r3]
    adds    r3, r3, #1
    cmp     r3, #16
    bne     .Laes_dec_ark_loop

    cmp     r2, #0
    beq     .Laes_dec_done

    /* InvMixColumns via pre-transform u=xtime^2(a0^a2), v=xtime^2(a1^a3) + MixColumns */
    mov     r3, r1
    movs    r12, #4
.Laes_dec_imc:
    ldrb    r4, [r3, #0]            /* a0 */
    ldrb    r5, [r3, #1]            /* a1 */
    ldrb    r6, [r3, #2]            /* a2 */
    ldrb    r7, [r3, #3]            /* a3 */

    eor     r8, r4, r6
    XTIME   r8
    XTIME   r8                      /* u */
    eor     r9, r5, r7
    XTIME   r9
    XTIME   r9                      /* v */
    eor     r4, r4, r8
    eor     r5, r5, r9
    eor     r6, r6, r8
    eor     r7, r7, r9

    /* Now standard MixColumns on (r4,r5,r6,r7) */
    eor     r8, r4, r5
    eor     r8, r8, r6
    eor     r8, r8, r7              /* x */

    eor     r9, r4, r5
    XTIME   r9
    eor     r9, r9, r8
    eor     r9, r9, r4

    eor     r10, r5, r6
    XTIME   r10
    eor     r10, r10, r8
    eor     r10, r10, r5

    eor     r11, r6, r7
    XTIME   r11
    eor     r11, r11, r8
    eor     r11, r11, r6

    eor     r4, r7, r4
    XTIME   r4
    eor     r4, r4, r8
    eor     r4, r4, r7

    strb    r9,  [r3, #0]
    strb    r10, [r3, #1]
    strb    r11, [r3, #2]
    strb    r4,  [r3, #3]
    adds    r3, r3, #4
    subs    r12, r12, #1
    bne     .Laes_dec_imc

    subs    r0, r0, #16
    subs    r2, r2, #1
    b       .Laes_dec_round

.Laes_dec_done:
    pop     {r4-r11, pc}
    .size mc_aes128_decrypt_block, .-mc_aes128_decrypt_block

/* ----------------------------------------------------------------------------
 * u32 mc_encrypt_then_mac(const u8 *secret32, u8 *dest,
 *                         const u8 *src, u32 src_len)
 *   r0=secret32, r1=dest, r2=src, r3=src_len -> returns 2 + enc_len
 * ---------------------------------------------------------------------------- */
    .section .text.mc_encrypt_then_mac, "ax", %progbits
    .global mc_encrypt_then_mac
    .thumb_func
    .type mc_encrypt_then_mac, %function
mc_encrypt_then_mac:
    push    {r4-r9, lr}             /* 28 bytes */
    /* Stack layout (204 bytes -> 28+204=232, 8B aligned):
     *   [sp+0..7]     outgoing stack args for mc_hmac_sha256 (out, out_len)
     *   [sp+8..23]    block[16]
     *   [sp+24..199]  rk[176]
     *   [sp+200..203] pad
     */
    sub     sp, sp, #204
    mov     r4, r0                  /* secret32 */
    mov     r5, r1                  /* dest */
    mov     r6, r2                  /* src */
    mov     r7, r3                  /* src_len remaining */
    movs    r8, #0                  /* enc_len */

    /* Expand AES-128 key from secret32[0..15] */
    mov     r0, r4
    add     r1, sp, #24
    bl      mc_aes128_expand_key

    add     r9, r5, #2              /* ct_out ptr = dest + 2 */

.Letm_loop:
    cbz     r7, .Letm_mac

    /* Zero 16-byte block on stack */
    movs    r0, #0
    str     r0, [sp, #8]
    str     r0, [sp, #12]
    str     r0, [sp, #16]
    str     r0, [sp, #20]

    /* chunk = min(src_len, 16) */
    movs    r0, #16
    cmp     r7, #16
    it      lo
    movlo   r0, r7
    subs    r7, r7, r0

    add     r1, sp, #8
.Letm_cp_in:
    ldrb    r2, [r6], #1
    strb    r2, [r1], #1
    subs    r0, r0, #1
    bne     .Letm_cp_in

    /* Encrypt block in-place */
    add     r0, sp, #24
    add     r1, sp, #8
    bl      mc_aes128_encrypt_block

    /* Copy 16 encrypted bytes to dest + 2 + enc_len */
    add     r0, sp, #8
    movs    r1, #16
.Letm_cp_out:
    ldrb    r2, [r0], #1
    strb    r2, [r9], #1
    subs    r1, r1, #1
    bne     .Letm_cp_out

    adds    r8, r8, #16
    b       .Letm_loop

.Letm_mac:
    /* mc_hmac_sha256(secret32, 32, dest + 2, enc_len, dest, 2) */
    str     r5, [sp, #0]            /* out = dest */
    movs    r0, #2
    str     r0, [sp, #4]            /* out_len = 2 */
    mov     r0, r4                  /* key = secret32 */
    movs    r1, #32                 /* key_len = 32 */
    add     r2, r5, #2              /* data = dest + 2 */
    mov     r3, r8                  /* data_len = enc_len */
    bl      mc_hmac_sha256

    adds    r0, r8, #2              /* return 2 + enc_len */
    add     sp, sp, #204
    pop     {r4-r9, pc}
    .size mc_encrypt_then_mac, .-mc_encrypt_then_mac

/* ----------------------------------------------------------------------------
 * i32 mc_mac_then_decrypt(const u8 *secret32, u8 *dest,
 *                         const u8 *src, u32 src_len)
 *   r0=secret32, r1=dest, r2=src, r3=src_len -> returns ct_len or -1
 * ---------------------------------------------------------------------------- */
    .section .text.mc_mac_then_decrypt, "ax", %progbits
    .global mc_mac_then_decrypt
    .thumb_func
    .type mc_mac_then_decrypt, %function
mc_mac_then_decrypt:
    cmp     r3, #2
    bls     .Lmtd_fail_fast
    subs    r12, r3, #2             /* ct_len = src_len - 2 */
    tst     r12, #15
    bne     .Lmtd_fail_fast

    push    {r4-r9, lr}             /* 28 bytes */
    /* Stack layout (212 bytes -> 28+212=240, 8B aligned):
     *   [sp+0..7]     outgoing stack args for mc_hmac_sha256
     *   [sp+8..11]    mac[2] + pad
     *   [sp+12..27]   block[16]
     *   [sp+28..203]  rk[176]
     *   [sp+204..211] pad
     */
    sub     sp, sp, #212
    mov     r4, r0                  /* secret32 */
    mov     r5, r1                  /* dest */
    mov     r6, r2                  /* src */
    mov     r7, r12                 /* ct_len */

    /* Compute 2-byte HMAC over src + 2 .. src + 2 + ct_len */
    add     r0, sp, #8              /* mac_buf */
    str     r0, [sp, #0]
    movs    r0, #2
    str     r0, [sp, #4]
    mov     r0, r4
    movs    r1, #32
    add     r2, r6, #2
    mov     r3, r7
    bl      mc_hmac_sha256

    /* Constant-time MAC check */
    ldrb    r0, [sp, #8]
    ldrb    r1, [r6, #0]
    eor     r0, r0, r1
    ldrb    r2, [sp, #9]
    ldrb    r3, [r6, #1]
    eor     r2, r2, r3
    orr     r0, r0, r2
    cbnz    r0, .Lmtd_fail

    /* Expand AES-128 key */
    mov     r0, r4
    add     r1, sp, #28
    bl      mc_aes128_expand_key

    /* Decrypt all 16-byte blocks */
    add     r8, r6, #2              /* ct ptr */
    mov     r9, r5                  /* dest ptr */
    mov     r4, r7                  /* remaining bytes */
.Lmtd_loop:
    cbz     r4, .Lmtd_ok
    add     r0, sp, #12
    movs    r1, #16
.Lmtd_cp_in:
    ldrb    r2, [r8], #1
    strb    r2, [r0], #1
    subs    r1, r1, #1
    bne     .Lmtd_cp_in

    add     r0, sp, #28
    add     r1, sp, #12
    bl      mc_aes128_decrypt_block

    add     r0, sp, #12
    movs    r1, #16
.Lmtd_cp_out:
    ldrb    r2, [r0], #1
    strb    r2, [r9], #1
    subs    r1, r1, #1
    bne     .Lmtd_cp_out

    subs    r4, r4, #16
    b       .Lmtd_loop

.Lmtd_ok:
    mov     r0, r7
    add     sp, sp, #212
    pop     {r4-r9, pc}

.Lmtd_fail:
    mov     r0, #-1
    add     sp, sp, #212
    pop     {r4-r9, pc}

.Lmtd_fail_fast:
    mov     r0, #-1
    bx      lr
    .size mc_mac_then_decrypt, .-mc_mac_then_decrypt
