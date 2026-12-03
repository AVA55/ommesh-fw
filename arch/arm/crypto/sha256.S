/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) SHA-256 & HMAC-SHA256
 * FIPS 180-4 SHA-256 + RFC 2104 HMAC-SHA256
 *
 * Context layout (108 bytes, ctx108):
 *   +0..+31   u32 state[8]     (H0..H7)
 *   +32..+39  u64 bit_len      (little-endian 64-bit total bit count)
 *   +40..+103 u8  block[64]    (pending message block)
 *   +104..+107 u32 buf_len     (bytes currently buffered, 0..63)
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb

    .section .rodata.sha256_consts, "a", %progbits
    .balign 4
.Lsha256_iv:
    .word 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    .word 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

    .balign 4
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

/* ----------------------------------------------------------------------------
 * Internal: sha256_compress(u8 *ctx, const u8 *block64)
 *   r0 = ctx (state at +0..+31)
 *   r1 = block64 (arbitrary byte alignment)
 * ---------------------------------------------------------------------------- */
    .section .text.sha256_compress, "ax", %progbits
    .thumb_func
    .type sha256_compress, %function
sha256_compress:
    push    {r4-r11, lr}
    sub     sp, sp, #268            /* [sp..sp+255]=W[64], [sp+256]=ctx (8B aligned: 36+268=304) */
    str     r0, [sp, #256]

    /* Load 16 big-endian words from block64 (byte-safe) into W[0..15] */
    mov     r2, sp
    movs    r3, #16
.Lsha256_load_w:
    ldrb    r4, [r1], #1
    ldrb    r5, [r1], #1
    ldrb    r6, [r1], #1
    ldrb    r7, [r1], #1
    lsls    r4, r4, #24
    orr     r4, r4, r5, lsl #16
    orr     r4, r4, r6, lsl #8
    orr     r4, r4, r7
    str     r4, [r2], #4
    subs    r3, r3, #1
    bne     .Lsha256_load_w

    /* Expand W[16..63]: W[t] = W[t-16] + s0(W[t-15]) + W[t-7] + s1(W[t-2]) */
    movs    r3, #48
.Lsha256_exp_w:
    ldr     r4, [r2, #-60]          /* W[t-15] */
    ror     r5, r4, #7
    eor     r5, r5, r4, ror #18
    eor     r5, r5, r4, lsr #3      /* s0 */

    ldr     r6, [r2, #-8]           /* W[t-2] */
    ror     r7, r6, #17
    eor     r7, r7, r6, ror #19
    eor     r7, r7, r6, lsr #10     /* s1 */

    ldr     r4, [r2, #-64]          /* W[t-16] */
    ldr     r6, [r2, #-28]          /* W[t-7] */
    add     r4, r4, r5
    add     r4, r4, r6
    add     r4, r4, r7
    str     r4, [r2], #4
    subs    r3, r3, #1
    bne     .Lsha256_exp_w

    /* Load working variables a..h into r4..r11 */
    ldr     r0, [sp, #256]
    ldr     r4,  [r0, #0]           /* a */
    ldr     r5,  [r0, #4]           /* b */
    ldr     r6,  [r0, #8]           /* c */
    ldr     r7,  [r0, #12]          /* d */
    ldr     r8,  [r0, #16]          /* e */
    ldr     r9,  [r0, #20]          /* f */
    ldr     r10, [r0, #24]          /* g */
    ldr     r11, [r0, #28]          /* h */

    mov     r12, sp                 /* W pointer */
    ldr     lr, =.Lsha256_k         /* K pointer */

.Lsha256_round:
    ldr     r0, [r12], #4           /* W[t] */
    ldr     r1, [lr], #4            /* K[t] */
    add     r0, r0, r1
    add     r0, r0, r11             /* h + W[t] + K[t] */

    /* S1(e) = ROR(e,6) ^ ROR(e,11) ^ ROR(e,25) */
    ror     r1, r8, #6
    eor     r1, r1, r8, ror #11
    eor     r1, r1, r8, ror #25
    add     r0, r0, r1

    /* Ch(e,f,g) = (e & f) ^ (~e & g) */
    and     r1, r8, r9
    bic     r2, r10, r8
    eor     r1, r1, r2
    add     r0, r0, r1              /* r0 = T1 */

    /* S0(a) = ROR(a,2) ^ ROR(a,13) ^ ROR(a,22) */
    ror     r1, r4, #2
    eor     r1, r1, r4, ror #13
    eor     r1, r1, r4, ror #22

    /* Maj(a,b,c) = (a & b) | ((a | b) & c) */
    and     r2, r4, r5
    orr     r3, r4, r5
    and     r3, r3, r6
    orr     r2, r2, r3
    add     r1, r1, r2              /* r1 = T2 */

    /* Update state */
    mov     r11, r10                /* h = g */
    mov     r10, r9                 /* g = f */
    mov     r9,  r8                 /* f = e */
    add     r8,  r7, r0             /* e = d + T1 */
    mov     r7,  r6                 /* d = c */
    mov     r6,  r5                 /* c = b */
    mov     r5,  r4                 /* b = a */
    add     r4,  r0, r1             /* a = T1 + T2 */

    mov     r0, sp
    sub     r0, r12, r0
    cmp     r0, #256
    bne     .Lsha256_round

    /* Add working vars back to ctx->state[0..7] */
    ldr     r0, [sp, #256]
    ldr     r1, [r0, #0]
    add     r1, r1, r4
    str     r1, [r0, #0]
    ldr     r1, [r0, #4]
    add     r1, r1, r5
    str     r1, [r0, #4]
    ldr     r1, [r0, #8]
    add     r1, r1, r6
    str     r1, [r0, #8]
    ldr     r1, [r0, #12]
    add     r1, r1, r7
    str     r1, [r0, #12]
    ldr     r1, [r0, #16]
    add     r1, r1, r8
    str     r1, [r0, #16]
    ldr     r1, [r0, #20]
    add     r1, r1, r9
    str     r1, [r0, #20]
    ldr     r1, [r0, #24]
    add     r1, r1, r10
    str     r1, [r0, #24]
    ldr     r1, [r0, #28]
    add     r1, r1, r11
    str     r1, [r0, #28]

    add     sp, sp, #268
    pop     {r4-r11, pc}
    .size sha256_compress, .-sha256_compress

/* ----------------------------------------------------------------------------
 * void mc_sha256_init(u8 *ctx108)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha256_init, "ax", %progbits
    .global mc_sha256_init
    .thumb_func
    .type mc_sha256_init, %function
mc_sha256_init:
    ldr     r1, =.Lsha256_iv
    movs    r2, #8
    mov     r3, r0
.Lsha256_init_cp:
    ldr     r12, [r1], #4
    str     r12, [r3], #4
    subs    r2, r2, #1
    bne     .Lsha256_init_cp

    movs    r2, #0
    str     r2, [r0, #32]           /* bit_len lo */
    str     r2, [r0, #36]           /* bit_len hi */
    str     r2, [r0, #104]          /* buf_len */
    bx      lr
    .size mc_sha256_init, .-mc_sha256_init

/* ----------------------------------------------------------------------------
 * void mc_sha256_update(u8 *ctx108, const u8 *data, u32 len)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha256_update, "ax", %progbits
    .global mc_sha256_update
    .thumb_func
    .type mc_sha256_update, %function
mc_sha256_update:
    cbz     r2, .Lsha256_upd_ret
    push    {r4-r7, lr}
    sub     sp, sp, #4              /* 8-byte stack alignment (20+4=24) */
    mov     r4, r0                  /* ctx */
    mov     r5, r1                  /* data */
    mov     r6, r2                  /* len */

    /* ctx->bit_len += (u64)len * 8 */
    ldr     r0, [r4, #32]
    ldr     r1, [r4, #36]
    lsls    r3, r6, #3
    lsrs    r12, r6, #29
    adds    r0, r0, r3
    adc     r1, r1, r12
    str     r0, [r4, #32]
    str     r1, [r4, #36]

    ldr     r7, [r4, #104]          /* buf_len */

.Lsha256_upd_loop:
    cbz     r6, .Lsha256_upd_done
    cbnz    r7, .Lsha256_upd_buf
    cmp     r6, #64
    blo     .Lsha256_upd_buf

    /* Fast path: compress full block directly from input */
    mov     r0, r4
    mov     r1, r5
    bl      sha256_compress
    adds    r5, r5, #64
    subs    r6, r6, #64
    b       .Lsha256_upd_loop

.Lsha256_upd_buf:
    rsb     r0, r7, #64             /* space = 64 - buf_len */
    cmp     r6, r0
    it      lo
    movlo   r0, r6                  /* n = min(len, space) */
    add     r1, r4, #40
    add     r1, r1, r7              /* dst = ctx->block + buf_len */
    adds    r7, r7, r0
    subs    r6, r6, r0
.Lsha256_upd_cp:
    ldrb    r2, [r5], #1
    strb    r2, [r1], #1
    subs    r0, r0, #1
    bne     .Lsha256_upd_cp

    cmp     r7, #64
    bne     .Lsha256_upd_loop
    mov     r0, r4
    add     r1, r4, #40
    bl      sha256_compress
    movs    r7, #0
    b       .Lsha256_upd_loop

.Lsha256_upd_done:
    str     r7, [r4, #104]
    add     sp, sp, #4
    pop     {r4-r7, pc}

.Lsha256_upd_ret:
    bx      lr
    .size mc_sha256_update, .-mc_sha256_update

/* ----------------------------------------------------------------------------
 * void mc_sha256_final(u8 *ctx108, u8 *out32)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha256_final, "ax", %progbits
    .global mc_sha256_final
    .thumb_func
    .type mc_sha256_final, %function
mc_sha256_final:
    push    {r4-r6, lr}             /* 16 bytes -> 8-byte aligned */
    mov     r4, r0                  /* ctx */
    mov     r5, r1                  /* out32 */

    ldr     r6, [r4, #104]          /* buf_len (0..63) */
    add     r0, r4, #40             /* ctx->block */
    movs    r1, #0x80
    strb    r1, [r0, r6]
    adds    r6, r6, #1

    cmp     r6, #56
    bls     .Lsha256_pad_zero

    /* Zero remainder to 64 and compress */
    movs    r1, #0
.Lsha256_z64:
    cmp     r6, #64
    bhs     .Lsha256_comp_pad
    strb    r1, [r0, r6]
    adds    r6, r6, #1
    b       .Lsha256_z64

.Lsha256_comp_pad:
    mov     r0, r4
    add     r1, r4, #40
    bl      sha256_compress
    movs    r6, #0
    add     r0, r4, #40

.Lsha256_pad_zero:
    movs    r1, #0
.Lsha256_z56:
    cmp     r6, #56
    bhs     .Lsha256_write_len
    strb    r1, [r0, r6]
    adds    r6, r6, #1
    b       .Lsha256_z56

.Lsha256_write_len:
    /* Write 64-bit bit_len big-endian at block[56..63] (ctx+96..103) */
    ldr     r2, [r4, #36]           /* hi */
    lsrs    r3, r2, #24
    strb    r3, [r0, #56]
    lsrs    r3, r2, #16
    strb    r3, [r0, #57]
    lsrs    r3, r2, #8
    strb    r3, [r0, #58]
    strb    r2, [r0, #59]

    ldr     r2, [r4, #32]           /* lo */
    lsrs    r3, r2, #24
    strb    r3, [r0, #60]
    lsrs    r3, r2, #16
    strb    r3, [r0, #61]
    lsrs    r3, r2, #8
    strb    r3, [r0, #62]
    strb    r2, [r0, #63]

    mov     r0, r4
    add     r1, r4, #40
    bl      sha256_compress

    /* Emit 32-byte digest big-endian (byte-safe) */
    movs    r2, #0
.Lsha256_emit:
    ldr     r1, [r4, r2]
    lsrs    r3, r1, #24
    strb    r3, [r5], #1
    lsrs    r3, r1, #16
    strb    r3, [r5], #1
    lsrs    r3, r1, #8
    strb    r3, [r5], #1
    strb    r1, [r5], #1
    adds    r2, r2, #4
    cmp     r2, #32
    bne     .Lsha256_emit

    pop     {r4-r6, pc}
    .size mc_sha256_final, .-mc_sha256_final

/* ----------------------------------------------------------------------------
 * void mc_sha256(const u8 *data, u32 len, u8 *out32)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_sha256, "ax", %progbits
    .global mc_sha256
    .thumb_func
    .type mc_sha256, %function
mc_sha256:
    push    {r4-r6, lr}             /* 16 bytes */
    sub     sp, sp, #112            /* 108B ctx + 4B pad -> 8B aligned */
    mov     r4, r0                  /* data */
    mov     r5, r1                  /* len */
    mov     r6, r2                  /* out32 */

    mov     r0, sp
    bl      mc_sha256_init

    mov     r0, sp
    mov     r1, r4
    mov     r2, r5
    bl      mc_sha256_update

    mov     r0, sp
    mov     r1, r6
    bl      mc_sha256_final

    add     sp, sp, #112
    pop     {r4-r6, pc}
    .size mc_sha256, .-mc_sha256

/* ----------------------------------------------------------------------------
 * void mc_hmac_sha256(const u8 *key, u32 key_len,
 *                     const u8 *data, u32 data_len,
 *                     u8 *out, u32 out_len)
 *   r0=key, r1=key_len, r2=data, r3=data_len, [sp+0]=out, [sp+4]=out_len
 * ---------------------------------------------------------------------------- */
    .section .text.mc_hmac_sha256, "ax", %progbits
    .global mc_hmac_sha256
    .thumb_func
    .type mc_hmac_sha256, %function
mc_hmac_sha256:
    push    {r4-r10, lr}            /* 32 bytes -> 8B aligned */
    ldr     r8, [sp, #32]           /* out */
    ldr     r9, [sp, #36]           /* out_len */
    /* Stack layout (272 bytes, 8B aligned):
     *   [sp+0..111]   ctx (108B + 4B pad)
     *   [sp+112..175] k_block (64B)
     *   [sp+176..239] pad (64B)
     *   [sp+240..271] digest (32B)
     */
    sub     sp, sp, #272
    mov     r4, r0                  /* key */
    mov     r5, r1                  /* key_len */
    mov     r6, r2                  /* data */
    mov     r7, r3                  /* data_len */

    /* Zero k_block[64] */
    add     r0, sp, #112
    movs    r1, #0
    movs    r2, #16
.Lhmac_zk:
    str     r1, [r0], #4
    subs    r2, r2, #1
    bne     .Lhmac_zk

    /* If key_len > 64: k_block[0..31] = sha256(key), else copy key */
    cmp     r5, #64
    bls     .Lhmac_cp_key
    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #112
    bl      mc_sha256
    b       .Lhmac_ipad

.Lhmac_cp_key:
    cbz     r5, .Lhmac_ipad
    add     r0, sp, #112
    mov     r1, r4
    mov     r2, r5
.Lhmac_cp_kloop:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lhmac_cp_kloop

.Lhmac_ipad:
    /* pad[i] = k_block[i] ^ 0x36 */
    add     r0, sp, #112
    add     r1, sp, #176
    movs    r2, #64
.Lhmac_mk_ipad:
    ldrb    r3, [r0], #1
    eor     r3, r3, #0x36
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     .Lhmac_mk_ipad

    /* inner = sha256(ipad || data) */
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #176
    movs    r2, #64
    bl      mc_sha256_update
    mov     r0, sp
    mov     r1, r6
    mov     r2, r7
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #240
    bl      mc_sha256_final

    /* pad[i] = k_block[i] ^ 0x5c */
    add     r0, sp, #112
    add     r1, sp, #176
    movs    r2, #64
.Lhmac_mk_opad:
    ldrb    r3, [r0], #1
    eor     r3, r3, #0x5c
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     .Lhmac_mk_opad

    /* outer = sha256(opad || inner) */
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #176
    movs    r2, #64
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #240
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #240
    bl      mc_sha256_final

    /* Copy min(out_len, 32) bytes to out */
    cmp     r9, #32
    it      hi
    movhi   r9, #32
    cmp     r9, #0
    beq     .Lhmac_done
    add     r0, sp, #240
    mov     r1, r8
.Lhmac_cp_out:
    ldrb    r2, [r0], #1
    strb    r2, [r1], #1
    subs    r9, r9, #1
    bne     .Lhmac_cp_out

.Lhmac_done:
    add     sp, sp, #272
    pop     {r4-r10, pc}
    .size mc_hmac_sha256, .-mc_hmac_sha256
