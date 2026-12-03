/* ============================================================================
 * MeshCore ARM Test Crypto Stub (ONLY for tests/arm/ and pre-integration builds)
 * Provides real SHA-256 + deterministic Ed25519/AES/SHA-512 stubs matching
 * docs/ABI_SPEC.md §2.1 so protocol/radio tests & UF2 test-links run standalone.
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .text

/* ----------------------------------------------------------------------------
 * Real FIPS 180-4 SHA-256 (compact Thumb-2 implementation)
 * ctx108 layout: +0 state[8*4=32], +32 len_lo(4), +36 len_hi(4), +40 buf(64), +104 buf_len(4)
 * ---------------------------------------------------------------------------- */
    .type _stub_sha256_block, %function
    .thumb_func
_stub_sha256_block:
    /* r0 = state[8], r1 = block64 */
    push    {r4-r11, lr}
    /* Allocate 64*4=256B for W[64] + 36B locals = 292B (9*4=36, 36+292=328 -> 8B aligned) */
    sub     sp, sp, #292
    str     r0, [sp, #256]          /* save state ptr */

    /* Load 16 big-endian words into W[0..15] */
    movs    r2, #0
.Ls256_loadw:
    ldrb    r3, [r1], #1
    ldrb    r4, [r1], #1
    ldrb    r5, [r1], #1
    ldrb    r6, [r1], #1
    orr     r3, r4, r3, lsl #8
    orr     r3, r5, r3, lsl #8
    orr     r3, r6, r3, lsl #8
    str     r3, [sp, r2, lsl #2]
    adds    r2, r2, #1
    cmp     r2, #16
    blo     .Ls256_loadw

    /* Expand W[16..63] */
.Ls256_expw:
    subs    r3, r2, #15
    ldr     r4, [sp, r3, lsl #2]    /* w[i-15] */
    ror     r5, r4, #7
    eor     r5, r5, r4, ror #18
    eor     r5, r5, r4, lsr #3      /* s0 */

    subs    r3, r2, #2
    ldr     r4, [sp, r3, lsl #2]    /* w[i-2] */
    ror     r6, r4, #17
    eor     r6, r6, r4, ror #19
    eor     r6, r6, r4, lsr #10     /* s1 */

    subs    r3, r2, #16
    ldr     r7, [sp, r3, lsl #2]    /* w[i-16] */
    subs    r3, r2, #7
    ldr     r8, [sp, r3, lsl #2]    /* w[i-7] */
    add     r7, r7, r5
    add     r7, r7, r8
    add     r7, r7, r6
    str     r7, [sp, r2, lsl #2]
    adds    r2, r2, #1
    cmp     r2, #64
    blo     .Ls256_expw

    /* Load working vars a..h into r4..r11 */
    ldr     r0, [sp, #256]
    ldmia   r0, {r4-r11}            /* r4=a, r5=b, r6=c, r7=d, r8=e, r9=f, r10=g, r11=h */

    movs    r0, #0                  /* round i */
    ldr     r1, =.Lsha256_k
    str     r1, [sp, #260]

.Ls256_round:
    str     r0, [sp, #264]
    /* S1 = rotr(e,6) ^ rotr(e,11) ^ rotr(e,25) */
    ror     r1, r8, #6
    eor     r1, r1, r8, ror #11
    eor     r1, r1, r8, ror #25
    /* ch = (e & f) ^ (~e & g) */
    and     r2, r8, r9
    bic     r3, r10, r8
    eor     r2, r2, r3
    /* temp1 = h + S1 + ch + K[i] + W[i] */
    add     r1, r1, r11
    add     r1, r1, r2
    ldr     r3, [sp, #260]
    ldr     r2, [r3, r0, lsl #2]    /* K[i] */
    add     r1, r1, r2
    ldr     r2, [sp, r0, lsl #2]    /* W[i] */
    add     r1, r1, r2              /* r1 = temp1 */

    /* S0 = rotr(a,2) ^ rotr(a,13) ^ rotr(a,22) */
    ror     r2, r4, #2
    eor     r2, r2, r4, ror #13
    eor     r2, r2, r4, ror #22
    /* maj = (a & b) ^ (a & c) ^ (b & c) */
    and     r3, r4, r5
    and     r12, r4, r6
    eor     r3, r3, r12
    and     r12, r5, r6
    eor     r3, r3, r12
    add     r2, r2, r3              /* r2 = temp2 */

    /* Shift state */
    mov     r11, r10
    mov     r10, r9
    mov     r9, r8
    add     r8, r7, r1              /* e = d + temp1 */
    mov     r7, r6
    mov     r6, r5
    mov     r5, r4
    add     r4, r1, r2              /* a = temp1 + temp2 */

    ldr     r0, [sp, #264]
    adds    r0, r0, #1
    cmp     r0, #64
    blo     .Ls256_round

    /* Add back into state[0..7] */
    ldr     r0, [sp, #256]
    ldr     r1, [r0, #0];  add r1, r1, r4;  str r1, [r0, #0]
    ldr     r1, [r0, #4];  add r1, r1, r5;  str r1, [r0, #4]
    ldr     r1, [r0, #8];  add r1, r1, r6;  str r1, [r0, #8]
    ldr     r1, [r0, #12]; add r1, r1, r7;  str r1, [r0, #12]
    ldr     r1, [r0, #16]; add r1, r1, r8;  str r1, [r0, #16]
    ldr     r1, [r0, #20]; add r1, r1, r9;  str r1, [r0, #20]
    ldr     r1, [r0, #24]; add r1, r1, r10; str r1, [r0, #24]
    ldr     r1, [r0, #28]; add r1, r1, r11; str r1, [r0, #28]

    add     sp, sp, #292
    pop     {r4-r11, pc}

    .global mc_sha256_init
    .type mc_sha256_init, %function
    .thumb_func
mc_sha256_init:
    push    {r4, lr}
    ldr     r1, =.Lsha256_iv
    movs    r2, #8
1:
    ldr     r3, [r1], #4
    str     r3, [r0], #4
    subs    r2, r2, #1
    bne     1b
    movs    r3, #0
    str     r3, [r0, #0]            /* len_lo */
    str     r3, [r0, #4]            /* len_hi */
    str     r3, [r0, #72]           /* buf_len at +104 (32+72) */
    pop     {r4, pc}

    .global mc_sha256_update
    .type mc_sha256_update, %function
    .thumb_func
mc_sha256_update:
    push    {r4-r7, lr}
    sub     sp, sp, #4
    mov     r4, r0                  /* ctx */
    mov     r5, r1                  /* data */
    mov     r6, r2                  /* len */

    /* Update 64-bit byte length */
    ldr     r0, [r4, #32]
    ldr     r1, [r4, #36]
    adds    r0, r0, r6
    adc     r1, r1, #0
    str     r0, [r4, #32]
    str     r1, [r4, #36]

    ldr     r7, [r4, #104]          /* buf_len */
1:
    cbz     r6, 2f
    ldrb    r0, [r5], #1
    subs    r6, r6, #1
    add     r1, r4, #40
    strb    r0, [r1, r7]
    adds    r7, r7, #1
    cmp     r7, #64
    blo     1b
    mov     r0, r4
    add     r1, r4, #40
    bl      _stub_sha256_block
    movs    r7, #0
    b       1b
2:
    str     r7, [r4, #104]
    add     sp, sp, #4
    pop     {r4-r7, pc}

    .global mc_sha256_final
    .type mc_sha256_final, %function
    .thumb_func
mc_sha256_final:
    push    {r4-r7, lr}
    sub     sp, sp, #4
    mov     r4, r0                  /* ctx */
    mov     r5, r1                  /* out32 */

    ldr     r6, [r4, #104]          /* buf_len */
    add     r7, r4, #40             /* buf */
    movs    r0, #0x80
    strb    r0, [r7, r6]
    adds    r6, r6, #1

    cmp     r6, #56
    bls     .Lsf_pad
    movs    r0, #0
1:
    cmp     r6, #64
    bhs     2f
    strb    r0, [r7, r6]
    adds    r6, r6, #1
    b       1b
2:
    mov     r0, r4
    mov     r1, r7
    bl      _stub_sha256_block
    movs    r6, #0

.Lsf_pad:
    movs    r0, #0
3:
    cmp     r6, #56
    bhs     4f
    strb    r0, [r7, r6]
    adds    r6, r6, #1
    b       3b
4:
    /* Bit length = byte_len * 8, big-endian 64-bit at buf[56..63] */
    ldr     r0, [r4, #32]           /* lo */
    ldr     r1, [r4, #36]           /* hi */
    lsls    r1, r1, #3
    orr     r1, r1, r0, lsr #29
    lsls    r0, r0, #3
    rev     r1, r1
    rev     r0, r0
    str     r1, [r7, #56]
    str     r0, [r7, #60]

    mov     r0, r4
    mov     r1, r7
    bl      _stub_sha256_block

    /* Write 8 big-endian words to out32 */
    movs    r2, #0
5:
    ldr     r0, [r4, r2, lsl #2]
    lsrs    r1, r0, #24; strb r1, [r5], #1
    lsrs    r1, r0, #16; strb r1, [r5], #1
    lsrs    r1, r0, #8;  strb r1, [r5], #1
    strb    r0, [r5], #1
    adds    r2, r2, #1
    cmp     r2, #8
    blo     5b

    add     sp, sp, #4
    pop     {r4-r7, pc}

    .global mc_sha256
    .type mc_sha256, %function
    .thumb_func
mc_sha256:
    push    {r4-r6, lr}
    sub     sp, sp, #112            /* 108B ctx + 4 pad (8B aligned) */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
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


/* ----------------------------------------------------------------------------
 * Deterministic Ed25519 Stubs (using real SHA-256 above so sign/verify roundtrip
 * and tamper-detection work accurately in protocol tests!)
 * ---------------------------------------------------------------------------- */

/* mc_ed25519_from_seed(seed32, prv64, pub32) */
    .global mc_ed25519_from_seed
    .type mc_ed25519_from_seed, %function
    .thumb_func
mc_ed25519_from_seed:
    push    {r4-r6, lr}
    mov     r4, r0                  /* seed32 */
    mov     r5, r1                  /* prv64 */
    mov     r6, r2                  /* pub32 */

    /* prv64[0..32] = SHA256(seed32), clamped */
    mov     r0, r4
    movs    r1, #32
    mov     r2, r5
    bl      mc_sha256
    ldrb    r0, [r5, #0]
    bic     r0, r0, #7
    strb    r0, [r5, #0]
    ldrb    r0, [r5, #31]
    and     r0, r0, #63
    orr     r0, r0, #64
    strb    r0, [r5, #31]

    /* prv64[32..64] = SHA256(prv64[0..32]) */
    mov     r0, r5
    movs    r1, #32
    adds    r2, r5, #32
    bl      mc_sha256

    /* pub32 = SHA256(prv64[0..64]) */
    mov     r0, r5
    movs    r1, #64
    mov     r2, r6
    bl      mc_sha256
    pop     {r4-r6, pc}

    .global mc_ed25519_derive_pub
    .type mc_ed25519_derive_pub, %function
    .thumb_func
mc_ed25519_derive_pub:
    mov     r2, r1
    movs    r1, #64
    b       mc_sha256

/* mc_ed25519_sign(prv64, pub32, msg, msg_len, sig64)
 * Stub: sig[0..32] = SHA256(pub32 || msg), sig[32..64] = SHA256(msg || pub32)
 */
    .global mc_ed25519_sign
    .type mc_ed25519_sign, %function
    .thumb_func
mc_ed25519_sign:
    push    {r4-r7, lr}             /* 20 bytes */
    ldr     r7, [sp, #20]           /* 5th arg: sig64 */
    sub     sp, sp, #116            /* 20+116=136 (8B aligned); ctx108 at sp */
    mov     r4, r1                  /* pub32 */
    mov     r5, r2                  /* msg */
    mov     r6, r3                  /* msg_len */

    /* sig[0..32] = SHA256(pub32 || msg) */
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    mov     r1, r4
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    mov     r1, r5
    mov     r2, r6
    bl      mc_sha256_update
    mov     r0, sp
    mov     r1, r7
    bl      mc_sha256_final

    /* sig[32..64] = SHA256(msg || pub32) */
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    mov     r1, r5
    mov     r2, r6
    bl      mc_sha256_update
    mov     r0, sp
    mov     r1, r4
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    adds    r1, r7, #32
    bl      mc_sha256_final

    add     sp, sp, #116
    pop     {r4-r7, pc}

/* mc_ed25519_verify(pub32, msg, msg_len, sig64) -> 1 valid, 0 invalid */
    .global mc_ed25519_verify
    .type mc_ed25519_verify, %function
    .thumb_func
mc_ed25519_verify:
    push    {r4-r7, lr}             /* 20 bytes */
    sub     sp, sp, #76             /* sp+0: arg5, sp+8..71: expected sig64 (20+76=96) */
    mov     r4, r0                  /* pub32 */
    mov     r5, r1                  /* msg */
    mov     r6, r2                  /* msg_len */
    mov     r7, r3                  /* sig64 */

    add     r0, sp, #8
    str     r0, [sp, #0]            /* out sig64 */
    movs    r0, #0                  /* prv unused by stub */
    mov     r1, r4
    mov     r2, r5
    mov     r3, r6
    bl      mc_ed25519_sign

    /* Compare 64 bytes */
    add     r1, sp, #8
    movs    r2, #0
1:
    ldrb    r0, [r1, r2]
    ldrb    r3, [r7, r2]
    cmp     r0, r3
    bne     2f
    adds    r2, r2, #1
    cmp     r2, #64
    blo     1b
    movs    r0, #1
    b       3f
2:
    movs    r0, #0
3:
    add     sp, sp, #76
    pop     {r4-r7, pc}

/* Additional ABI stub symbols for standalone linking */
    .global mc_ed25519_key_exchange
    .type mc_ed25519_key_exchange, %function
    .thumb_func
mc_ed25519_key_exchange:
    movs    r0, #1
    bx      lr

    .global mc_hmac_sha256
    .type mc_hmac_sha256, %function
    .thumb_func
mc_hmac_sha256:
    bx      lr

    .global mc_aes128_expand_key
    .type mc_aes128_expand_key, %function
    .thumb_func
mc_aes128_expand_key:
    bx      lr

    .global mc_aes128_encrypt_block
    .type mc_aes128_encrypt_block, %function
    .thumb_func
mc_aes128_encrypt_block:
    bx      lr

    .global mc_aes128_decrypt_block
    .type mc_aes128_decrypt_block, %function
    .thumb_func
mc_aes128_decrypt_block:
    bx      lr

    .global mc_encrypt_then_mac
    .type mc_encrypt_then_mac, %function
    .thumb_func
mc_encrypt_then_mac:
    movs    r0, #0
    bx      lr

    .global mc_mac_then_decrypt
    .type mc_mac_then_decrypt, %function
    .thumb_func
mc_mac_then_decrypt:
    mov     r0, #-1
    bx      lr

    .global mc_sha512
    .type mc_sha512, %function
    .thumb_func
mc_sha512:
    bx      lr

    .section .rodata
    .align 2
.Lsha256_iv:
    .word 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    .word 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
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
