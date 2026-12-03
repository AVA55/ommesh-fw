/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) SHA-512
 * FIPS 180-4 SHA-512 (streaming + one-shot)
 *
 * Context layout (216 bytes, ctx216):
 *   +0..+63    u64 state[8]   (each u64 stored little-endian: lo at +0, hi at +4)
 *   +64..+79   u128 bit_len   (little-endian 128-bit total bit count: w0..w3)
 *   +80..+207  u8  block[128]
 *   +208..+211 u32 buf_len    (0..127)
 *   +212..+215 u32 pad
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb

/* acc = ROR64(in, k) for 1 <= k <= 31 (in must not alias acc) */
.macro ROR64_LO_SET acc_lo, acc_hi, in_lo, in_hi, k
    lsr     \acc_lo, \in_lo, #\k
    orr     \acc_lo, \acc_lo, \in_hi, lsl #(32 - \k)
    lsr     \acc_hi, \in_hi, #\k
    orr     \acc_hi, \acc_hi, \in_lo, lsl #(32 - \k)
.endm

/* acc ^= ROR64(in, k) for 1 <= k <= 31 */
.macro ROR64_LO_XOR acc_lo, acc_hi, in_lo, in_hi, k
    eor     \acc_lo, \acc_lo, \in_lo, lsr #\k
    eor     \acc_lo, \acc_lo, \in_hi, lsl #(32 - \k)
    eor     \acc_hi, \acc_hi, \in_hi, lsr #\k
    eor     \acc_hi, \acc_hi, \in_lo, lsl #(32 - \k)
.endm

/* acc ^= ROR64(in, k) for 33 <= k <= 63 */
.macro ROR64_HI_XOR acc_lo, acc_hi, in_lo, in_hi, k
    eor     \acc_lo, \acc_lo, \in_hi, lsr #(\k - 32)
    eor     \acc_lo, \acc_lo, \in_lo, lsl #(64 - \k)
    eor     \acc_hi, \acc_hi, \in_lo, lsr #(\k - 32)
    eor     \acc_hi, \acc_hi, \in_hi, lsl #(64 - \k)
.endm

/* acc ^= SHR64(in, k) for 1 <= k <= 31 */
.macro SHR64_LO_XOR acc_lo, acc_hi, in_lo, in_hi, k
    eor     \acc_lo, \acc_lo, \in_lo, lsr #\k
    eor     \acc_lo, \acc_lo, \in_hi, lsl #(32 - \k)
    eor     \acc_hi, \acc_hi, \in_hi, lsr #\k
.endm

    .section .rodata.sha512_consts, "a", %progbits
    .balign 8
.Lsha512_iv:
    .quad 0x6a09e667f3bcc908
    .quad 0xbb67ae8584caa73b
    .quad 0x3c6ef372fe94f82b
    .quad 0xa54ff53a5f1d36f1
    .quad 0x510e527fade682d1
    .quad 0x9b05688c2b3e6c1f
    .quad 0x1f83d9abfb41bd6b
    .quad 0x5be0cd19137e2179

    .balign 8
.Lsha512_k:
    .quad 0x428a2f98d728ae22, 0x7137449123ef65cd, 0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc
    .quad 0x3956c25bf348b538, 0x59f111f1b605d019, 0x923f82a4af194f9b, 0xab1c5ed5da6d8118
    .quad 0xd807aa98a3030242, 0x12835b0145706fbe, 0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2
    .quad 0x72be5d74f27b896f, 0x80deb1fe3b1696b1, 0x9bdc06a725c71235, 0xc19bf174cf692694
    .quad 0xe49b69c19ef14ad2, 0xefbe4786384f25e3, 0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65
    .quad 0x2de92c6f592b0275, 0x4a7484aa6ea6e483, 0x5cb0a9dcbd41fbd4, 0x76f988da831153b5
    .quad 0x983e5152ee66dfab, 0xa831c66d2db43210, 0xb00327c898fb213f, 0xbf597fc7beef0ee4
    .quad 0xc6e00bf33da88fc2, 0xd5a79147930aa725, 0x06ca6351e003826f, 0x142929670a0e6e70
    .quad 0x27b70a8546d22ffc, 0x2e1b21385c26c926, 0x4d2c6dfc5ac42aed, 0x53380d139d95b3df
    .quad 0x650a73548baf63de, 0x766a0abb3c77b2a8, 0x81c2c92e47edaee6, 0x92722c851482353b
    .quad 0xa2bfe8a14cf10364, 0xa81a664bbc423001, 0xc24b8b70d0f89791, 0xc76c51a30654be30
    .quad 0xd192e819d6ef5218, 0xd69906245565a910, 0xf40e35855771202a, 0x106aa07032bbd1b8
    .quad 0x19a4c116b8d2d0c8, 0x1e376c085141ab53, 0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8
    .quad 0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb, 0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3
    .quad 0x748f82ee5defb2fc, 0x78a5636f43172f60, 0x84c87814a1f0ab72, 0x8cc702081a6439ec
    .quad 0x90befffa23631e28, 0xa4506cebde82bde9, 0xbef9a3f7b2c67915, 0xc67178f2e372532b
    .quad 0xca273eceea26619c, 0xd186b8c721c0c207, 0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178
    .quad 0x06f067aa72176fba, 0x0a637dc5a2c898a6, 0x113f9804bef90dae, 0x1b710b35131c471b
    .quad 0x28db77f523047d84, 0x32caab7b40c72493, 0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c
    .quad 0x4cc5d4becb3e42b6, 0x597f299cfc657e2a, 0x5fcb6fab3ad6faec, 0x6c44198c4a475817

/* ----------------------------------------------------------------------------
 * Internal: sha512_compress(u8 *ctx, const u8 *block128)
 *   r0 = ctx, r1 = block128 (arbitrary byte alignment)
 * ---------------------------------------------------------------------------- */
    .section .text.sha512_compress, "ax", %progbits
    .thumb_func
    .type sha512_compress, %function
sha512_compress:
    push    {r4-r11, lr}            /* 36 bytes */
    /* Stack layout (212 bytes -> 36+212=248, 8B aligned):
     *   [sp+0..127]   W[0..15] (16 x u64)
     *   [sp+128..191] S[0..7] = a,b,c,d,e,f,g,h (8 x u64)
     *   [sp+192]      ctx
     *   [sp+196]      t (0..79)
     *   [sp+200]      K_ptr
     *   [sp+204..211] pad
     */
    sub     sp, sp, #212
    str     r0, [sp, #192]

    /* Load 16 big-endian 64-bit words from block128 into W[0..15] */
    mov     r2, sp
    movs    r3, #16
.Lsha512_load_w:
    /* High 32 bits */
    ldrb    r4, [r1], #1
    ldrb    r5, [r1], #1
    ldrb    r6, [r1], #1
    ldrb    r7, [r1], #1
    lsls    r4, r4, #24
    orr     r4, r4, r5, lsl #16
    orr     r4, r4, r6, lsl #8
    orr     r4, r4, r7              /* hi */
    /* Low 32 bits */
    ldrb    r5, [r1], #1
    ldrb    r6, [r1], #1
    ldrb    r7, [r1], #1
    ldrb    r8, [r1], #1
    lsls    r5, r5, #24
    orr     r5, r5, r6, lsl #16
    orr     r5, r5, r7, lsl #8
    orr     r5, r5, r8              /* lo */
    str     r5, [r2, #0]            /* lo */
    str     r4, [r2, #4]            /* hi */
    adds    r2, r2, #8
    subs    r3, r3, #1
    bne     .Lsha512_load_w

    /* Copy ctx->state[0..7] (64 bytes) to S[0..7] at [sp+128..191] */
    ldr     r0, [sp, #192]
    add     r1, sp, #128
    movs    r2, #16
.Lsha512_cp_s:
    ldr     r3, [r0], #4
    str     r3, [r1], #4
    subs    r2, r2, #1
    bne     .Lsha512_cp_s

    movs    r0, #0
    str     r0, [sp, #196]          /* t = 0 */
    ldr     r0, =.Lsha512_k
    str     r0, [sp, #200]          /* K_ptr */

.Lsha512_round:
    ldr     r12, [sp, #196]         /* t */
    cmp     r12, #16
    bhs     .Lsha512_exp_w

    /* t < 16: load W[t] into (r4=lo, r5=hi) */
    add     r0, sp, r12, lsl #3
    ldr     r4, [r0, #0]
    ldr     r5, [r0, #4]
    b       .Lsha512_have_w

.Lsha512_exp_w:
    /* Rolling schedule:
     * W[t&15] = W[t&15] + s0(W[(t-15)&15]) + W[(t-7)&15] + s1(W[(t-2)&15]) */
    /* s0(W[(t-15)&15]): ROR(1) ^ ROR(8) ^ SHR(7) */
    sub     r0, r12, #15
    and     r0, r0, #15
    add     r0, sp, r0, lsl #3
    ldr     r2, [r0, #0]            /* x_lo */
    ldr     r3, [r0, #4]            /* x_hi */
    ROR64_LO_SET r4, r5, r2, r3, 1
    ROR64_LO_XOR r4, r5, r2, r3, 8
    SHR64_LO_XOR r4, r5, r2, r3, 7  /* (r4,r5) = s0 */

    /* s1(W[(t-2)&15]): ROR(19) ^ ROR(61) ^ SHR(6) */
    sub     r0, r12, #2
    and     r0, r0, #15
    add     r0, sp, r0, lsl #3
    ldr     r2, [r0, #0]
    ldr     r3, [r0, #4]
    ROR64_LO_SET r6, r7, r2, r3, 19
    ROR64_HI_XOR r6, r7, r2, r3, 61
    SHR64_LO_XOR r6, r7, r2, r3, 6  /* (r6,r7) = s1 */

    adds    r4, r4, r6
    adc     r5, r5, r7              /* s0 + s1 */

    /* + W[(t-7)&15] */
    sub     r0, r12, #7
    and     r0, r0, #15
    add     r0, sp, r0, lsl #3
    ldr     r2, [r0, #0]
    ldr     r3, [r0, #4]
    adds    r4, r4, r2
    adc     r5, r5, r3

    /* + W[t&15], store back */
    and     r0, r12, #15
    add     r0, sp, r0, lsl #3
    ldr     r2, [r0, #0]
    ldr     r3, [r0, #4]
    adds    r4, r4, r2
    adc     r5, r5, r3
    str     r4, [r0, #0]
    str     r5, [r0, #4]

.Lsha512_have_w:
    /* (r4, r5) = W[t] */
    /* T1 = W[t] + K[t] + h + Sigma1(e) + Ch(e,f,g) -> (r10, r11) */
    ldr     r0, [sp, #200]          /* K_ptr */
    ldr     r2, [r0, #0]            /* K[t].lo */
    ldr     r3, [r0, #4]            /* K[t].hi */
    adds    r0, r0, #8
    str     r0, [sp, #200]

    adds    r10, r4, r2
    adc     r11, r5, r3             /* W[t] + K[t] */

    /* + h ([sp+184..191]) */
    ldr     r2, [sp, #184]
    ldr     r3, [sp, #188]
    adds    r10, r10, r2
    adc     r11, r11, r3

    /* Load e ([sp+160..167]) into (r2, r3), compute Sigma1(e) = ROR14 ^ ROR18 ^ ROR41 */
    ldr     r2, [sp, #160]
    ldr     r3, [sp, #164]
    ROR64_LO_SET r4, r5, r2, r3, 14
    ROR64_LO_XOR r4, r5, r2, r3, 18
    ROR64_HI_XOR r4, r5, r2, r3, 41
    adds    r10, r10, r4
    adc     r11, r11, r5

    /* Ch(e,f,g) = (e & f) ^ (~e & g); f=[sp+168], g=[sp+176] */
    ldr     r4, [sp, #168]          /* f_lo */
    ldr     r5, [sp, #172]          /* f_hi */
    ldr     r6, [sp, #176]          /* g_lo */
    ldr     r7, [sp, #180]          /* g_hi */
    and     r4, r2, r4
    bic     r6, r6, r2
    eor     r4, r4, r6              /* ch_lo */
    and     r5, r3, r5
    bic     r7, r7, r3
    eor     r5, r5, r7              /* ch_hi */
    adds    r10, r10, r4
    adc     r11, r11, r5            /* (r10, r11) = T1 */

    /* T2 = Sigma0(a) + Maj(a,b,c) -> (r6, r7) */
    ldr     r2, [sp, #128]          /* a_lo */
    ldr     r3, [sp, #132]          /* a_hi */
    ROR64_LO_SET r6, r7, r2, r3, 28
    ROR64_HI_XOR r6, r7, r2, r3, 34
    ROR64_HI_XOR r6, r7, r2, r3, 39 /* (r6, r7) = Sigma0(a) */

    /* Maj(a,b,c) = (a & b) | ((a | b) & c); b=[sp+136], c=[sp+144] */
    ldr     r4, [sp, #136]          /* b_lo */
    ldr     r5, [sp, #140]          /* b_hi */
    ldr     r8, [sp, #144]          /* c_lo */
    ldr     r9, [sp, #148]          /* c_hi */
    and     r0, r2, r4
    orr     r1, r2, r4
    and     r1, r1, r8
    orr     r0, r0, r1              /* maj_lo */
    and     r1, r3, r5
    orr     r8, r3, r5
    and     r8, r8, r9
    orr     r1, r1, r8              /* maj_hi */
    adds    r6, r6, r0
    adc     r7, r7, r1              /* (r6, r7) = T2 */

    /* new_e = d + T1 -> (r8, r9); new_a = T1 + T2 -> (r10, r11) */
    ldr     r0, [sp, #152]          /* d_lo */
    ldr     r1, [sp, #156]          /* d_hi */
    adds    r8, r0, r10
    adc     r9, r1, r11             /* new_e */
    adds    r10, r10, r6
    adc     r11, r11, r7            /* new_a */

    /* Rotate state on stack: h=g, g=f, f=e, e=new_e, d=c, c=b, b=a, a=new_a */
    ldr     r0, [sp, #176]
    ldr     r1, [sp, #180]
    str     r0, [sp, #184]          /* h = g */
    str     r1, [sp, #188]
    ldr     r0, [sp, #168]
    ldr     r1, [sp, #172]
    str     r0, [sp, #176]          /* g = f */
    str     r1, [sp, #180]
    ldr     r0, [sp, #160]
    ldr     r1, [sp, #164]
    str     r0, [sp, #168]          /* f = e */
    str     r1, [sp, #172]
    str     r8, [sp, #160]          /* e = new_e */
    str     r9, [sp, #164]

    ldr     r0, [sp, #144]
    ldr     r1, [sp, #148]
    str     r0, [sp, #152]          /* d = c */
    str     r1, [sp, #156]
    str     r4, [sp, #144]          /* c = b (still in r4,r5!) */
    str     r5, [sp, #148]
    str     r2, [sp, #136]          /* b = a (still in r2,r3!) */
    str     r3, [sp, #140]
    str     r10, [sp, #128]         /* a = new_a */
    str     r11, [sp, #132]

    ldr     r0, [sp, #196]
    adds    r0, r0, #1
    str     r0, [sp, #196]
    cmp     r0, #80
    bne     .Lsha512_round

    /* Add S[0..7] back into ctx->state[0..7] */
    ldr     r0, [sp, #192]
    add     r1, sp, #128
    movs    r2, #8
.Lsha512_add_state:
    ldr     r4, [r0, #0]
    ldr     r5, [r0, #4]
    ldr     r6, [r1, #0]
    ldr     r7, [r1, #4]
    adds    r4, r4, r6
    adc     r5, r5, r7
    str     r4, [r0, #0]
    str     r5, [r0, #4]
    adds    r0, r0, #8
    adds    r1, r1, #8
    subs    r2, r2, #1
    bne     .Lsha512_add_state

    add     sp, sp, #212
    pop     {r4-r11, pc}
    .size sha512_compress, .-sha512_compress

/* ----------------------------------------------------------------------------
 * void mc_sha512_init(u8 *ctx216)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha512_init, "ax", %progbits
    .global mc_sha512_init
    .thumb_func
    .type mc_sha512_init, %function
mc_sha512_init:
    ldr     r1, =.Lsha512_iv
    mov     r2, r0
    movs    r3, #16                 /* 64 bytes = 16 words */
.Lsha512_init_cp:
    ldr     r12, [r1], #4
    str     r12, [r2], #4
    subs    r3, r3, #1
    bne     .Lsha512_init_cp

    movs    r3, #0
    str     r3, [r0, #64]           /* bit_len w0 */
    str     r3, [r0, #68]           /* bit_len w1 */
    str     r3, [r0, #72]           /* bit_len w2 */
    str     r3, [r0, #76]           /* bit_len w3 */
    str     r3, [r0, #208]          /* buf_len */
    str     r3, [r0, #212]          /* pad */
    bx      lr
    .size mc_sha512_init, .-mc_sha512_init

/* ----------------------------------------------------------------------------
 * void mc_sha512_update(u8 *ctx216, const u8 *data, u32 len)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha512_update, "ax", %progbits
    .global mc_sha512_update
    .thumb_func
    .type mc_sha512_update, %function
mc_sha512_update:
    cmp     r2, #0
    beq     .Lsha512_upd_ret
    push    {r4-r7, lr}
    sub     sp, sp, #4              /* 24 bytes -> 8B aligned */
    mov     r4, r0                  /* ctx */
    mov     r5, r1                  /* data */
    mov     r6, r2                  /* len */

    /* 128-bit bit_len += (u128)len * 8 */
    ldr     r0, [r4, #64]
    ldr     r1, [r4, #68]
    ldr     r2, [r4, #72]
    ldr     r3, [r4, #76]
    lsls    r7, r6, #3
    lsrs    r12, r6, #29
    adds    r0, r0, r7
    adcs    r1, r1, r12
    adcs    r2, r2, #0
    adc     r3, r3, #0
    str     r0, [r4, #64]
    str     r1, [r4, #68]
    str     r2, [r4, #72]
    str     r3, [r4, #76]

    ldr     r7, [r4, #208]          /* buf_len */

.Lsha512_upd_loop:
    cbz     r6, .Lsha512_upd_done
    cbnz    r7, .Lsha512_upd_buf
    cmp     r6, #128
    blo     .Lsha512_upd_buf

    /* Fast path: full 128-byte block directly from input */
    mov     r0, r4
    mov     r1, r5
    bl      sha512_compress
    adds    r5, r5, #128
    subs    r6, r6, #128
    b       .Lsha512_upd_loop

.Lsha512_upd_buf:
    rsb     r0, r7, #128            /* space = 128 - buf_len */
    cmp     r6, r0
    it      lo
    movlo   r0, r6
    add     r1, r4, #80
    add     r1, r1, r7
    adds    r7, r7, r0
    subs    r6, r6, r0
.Lsha512_upd_cp:
    ldrb    r2, [r5], #1
    strb    r2, [r1], #1
    subs    r0, r0, #1
    bne     .Lsha512_upd_cp

    cmp     r7, #128
    bne     .Lsha512_upd_loop
    mov     r0, r4
    add     r1, r4, #80
    bl      sha512_compress
    movs    r7, #0
    b       .Lsha512_upd_loop

.Lsha512_upd_done:
    str     r7, [r4, #208]
    add     sp, sp, #4
    pop     {r4-r7, pc}

.Lsha512_upd_ret:
    bx      lr
    .size mc_sha512_update, .-mc_sha512_update

/* ----------------------------------------------------------------------------
 * void mc_sha512_final(u8 *ctx216, u8 *out64)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha512_final, "ax", %progbits
    .global mc_sha512_final
    .thumb_func
    .type mc_sha512_final, %function
mc_sha512_final:
    push    {r4-r6, lr}             /* 16 bytes */
    mov     r4, r0                  /* ctx */
    mov     r5, r1                  /* out64 */

    ldr     r6, [r4, #208]          /* buf_len (0..127) */
    add     r0, r4, #80             /* ctx->block */
    movs    r1, #0x80
    strb    r1, [r0, r6]
    adds    r6, r6, #1

    cmp     r6, #112
    bls     .Lsha512_pad_zero

    movs    r1, #0
.Lsha512_z128:
    cmp     r6, #128
    bhs     .Lsha512_comp_pad
    strb    r1, [r0, r6]
    adds    r6, r6, #1
    b       .Lsha512_z128

.Lsha512_comp_pad:
    mov     r0, r4
    add     r1, r4, #80
    bl      sha512_compress
    movs    r6, #0
    add     r0, r4, #80

.Lsha512_pad_zero:
    movs    r1, #0
.Lsha512_z112:
    cmp     r6, #112
    bhs     .Lsha512_write_len
    strb    r1, [r0, r6]
    adds    r6, r6, #1
    b       .Lsha512_z112

.Lsha512_write_len:
    /* Write 128-bit bit_len big-endian at block[112..127] (w3, w2, w1, w0) */
    add     r1, r0, #112
    ldr     r2, [r4, #76]           /* w3 */
    lsrs    r3, r2, #24
    strb    r3, [r1], #1
    lsrs    r3, r2, #16
    strb    r3, [r1], #1
    lsrs    r3, r2, #8
    strb    r3, [r1], #1
    strb    r2, [r1], #1

    ldr     r2, [r4, #72]           /* w2 */
    lsrs    r3, r2, #24
    strb    r3, [r1], #1
    lsrs    r3, r2, #16
    strb    r3, [r1], #1
    lsrs    r3, r2, #8
    strb    r3, [r1], #1
    strb    r2, [r1], #1

    ldr     r2, [r4, #68]           /* w1 */
    lsrs    r3, r2, #24
    strb    r3, [r1], #1
    lsrs    r3, r2, #16
    strb    r3, [r1], #1
    lsrs    r3, r2, #8
    strb    r3, [r1], #1
    strb    r2, [r1], #1

    ldr     r2, [r4, #64]           /* w0 */
    lsrs    r3, r2, #24
    strb    r3, [r1], #1
    lsrs    r3, r2, #16
    strb    r3, [r1], #1
    lsrs    r3, r2, #8
    strb    r3, [r1], #1
    strb    r2, [r1], #1

    mov     r0, r4
    add     r1, r4, #80
    bl      sha512_compress

    /* Emit 64-byte digest big-endian: for each u64, emit hi then lo */
    movs    r2, #0
.Lsha512_emit:
    ldr     r1, [r4, r2]            /* lo */
    adds    r0, r2, #4
    ldr     r0, [r4, r0]            /* hi */
    lsrs    r3, r0, #24
    strb    r3, [r5], #1
    lsrs    r3, r0, #16
    strb    r3, [r5], #1
    lsrs    r3, r0, #8
    strb    r3, [r5], #1
    strb    r0, [r5], #1
    lsrs    r3, r1, #24
    strb    r3, [r5], #1
    lsrs    r3, r1, #16
    strb    r3, [r5], #1
    lsrs    r3, r1, #8
    strb    r3, [r5], #1
    strb    r1, [r5], #1
    adds    r2, r2, #8
    cmp     r2, #64
    bne     .Lsha512_emit

    pop     {r4-r6, pc}
    .size mc_sha512_final, .-mc_sha512_final

/* ----------------------------------------------------------------------------
 * void mc_sha512(const u8 *data, u32 len, u8 *out64)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha512, "ax", %progbits
    .global mc_sha512
    .thumb_func
    .type mc_sha512, %function
mc_sha512:
    push    {r4-r6, lr}             /* 16 bytes */
    sub     sp, sp, #216            /* 216B ctx (multiple of 8!) */
    mov     r4, r0                  /* data */
    mov     r5, r1                  /* len */
    mov     r6, r2                  /* out64 */

    mov     r0, sp
    bl      mc_sha512_init

    mov     r0, sp
    mov     r1, r4
    mov     r2, r5
    bl      mc_sha512_update

    mov     r0, sp
    mov     r1, r6
    bl      mc_sha512_final

    add     sp, sp, #216
    pop     {r4-r6, pc}
    .size mc_sha512, .-mc_sha512
