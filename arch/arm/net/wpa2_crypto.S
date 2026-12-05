/* ============================================================================
 * MeshCore Pure Assembly (ARM Thumb-2 Cortex-M4, AAPCS)
 * Lightweight WPA2-PSK Crypto Primitives (~1.2 KB):
 *   - FIPS 180-4 SHA-1 (streaming + one-shot)
 *   - RFC 2104 HMAC-SHA1
 *   - RFC 2898 PBKDF2-HMAC-SHA1 (WPA2-PSK PMK derivation)
 *   - IEEE 802.11i PRF-384/512 (WPA2 PTK derivation)
 *   - RFC 3394 AES-128 Key Wrap & Unwrap (reuses mc_aes128_*)
 *   - IEEE 802.11i AES-128-CCMP Encrypt & Decrypt (reuses mc_aes128_*)
 * ============================================================================ */
    .syntax unified
    .thumb

    .section .rodata.wpa2_crypto, "a", %progbits
    .balign 4
.Lwpa2_sha1_iv:
    .word 0x67452301
    .word 0xEFCDAB89
    .word 0x98BADCFE
    .word 0x10325476
    .word 0xC3D2E1F0

.Lwpa2_sha1_k:
    .word 0x5A827999
    .word 0x6ED9EBA1
    .word 0x8F1BBCDC
    .word 0xCA62C1D6

.Lwpa2_prf_label:
    .asciz "Pairwise key expansion"       /* 23 bytes incl. NUL */

/* ============================================================================
 * Internal: _sha1_transform(u32 state[5], const u8 block[64])
 *   r0 = state, r1 = block
 * ============================================================================ */
    .section .text._sha1_transform, "ax", %progbits
    .thumb_func
    .type _sha1_transform, %function
_sha1_transform:
    push    {r4-r11, lr}
    sub     sp, sp, #68                     /* sp[0..63]=W[16], sp[64]=state */
    str     r0, [sp, #64]

    /* Load 16 big-endian words into W[0..15] */
    movs    r2, #0
.Ls1_loadw:
    lsls    r3, r2, #2
    ldrb    r4, [r1, r3]
    add     r5, r1, r3
    ldrb    r6, [r5, #1]
    ldrb    r7, [r5, #2]
    ldrb    r8, [r5, #3]
    lsls    r4, r4, #24
    orr     r4, r4, r6, lsl #16
    orr     r4, r4, r7, lsl #8
    orr     r4, r4, r8
    str     r4, [sp, r3]
    adds    r2, r2, #1
    cmp     r2, #16
    blo     .Ls1_loadw

    /* Working vars: r4=a, r5=b, r6=c, r7=d, r8=e */
    ldr     r4, [r0, #0]
    ldr     r5, [r0, #4]
    ldr     r6, [r0, #8]
    ldr     r7, [r0, #12]
    ldr     r8, [r0, #16]
    ldr     r11, =.Lwpa2_sha1_k

    movs    r9, #0                          /* t = 0..79 */
.Ls1_round:
    and     r0, r9, #15                     /* idx = t & 15 */
    cmp     r9, #16
    blo     .Ls1_have_w
    sub     r1, r9, #3
    and     r1, r1, #15
    ldr     r2, [sp, r1, lsl #2]
    sub     r1, r9, #8
    and     r1, r1, #15
    ldr     r3, [sp, r1, lsl #2]
    eor     r2, r2, r3
    sub     r1, r9, #14
    and     r1, r1, #15
    ldr     r3, [sp, r1, lsl #2]
    eor     r2, r2, r3
    ldr     r3, [sp, r0, lsl #2]
    eor     r2, r2, r3
    ror     r10, r2, #31                    /* W[t] = rotl1 */
    str     r10, [sp, r0, lsl #2]
    b       .Ls1_f
.Ls1_have_w:
    ldr     r10, [sp, r0, lsl #2]

.Ls1_f:
    cmp     r9, #20
    blo     .Ls1_f0
    cmp     r9, #40
    blo     .Ls1_f1
    cmp     r9, #60
    blo     .Ls1_f2
    eor     r2, r5, r6
    eor     r2, r2, r7
    ldr     r3, [r11, #12]
    b       .Ls1_step
.Ls1_f0:
    eor     r2, r6, r7
    and     r2, r2, r5
    eor     r2, r2, r7
    ldr     r3, [r11, #0]
    b       .Ls1_step
.Ls1_f1:
    eor     r2, r5, r6
    eor     r2, r2, r7
    ldr     r3, [r11, #4]
    b       .Ls1_step
.Ls1_f2:
    and     r0, r5, r6
    orr     r1, r5, r6
    and     r1, r1, r7
    orr     r2, r0, r1
    ldr     r3, [r11, #8]

.Ls1_step:
    ror     r0, r4, #27                     /* rotl5(a) */
    add     r0, r0, r2
    add     r0, r0, r8
    add     r0, r0, r3
    add     r0, r0, r10

    mov     r8, r7                          /* e = d */
    mov     r7, r6                          /* d = c */
    ror     r6, r5, #2                      /* c = rotl30(b) */
    mov     r5, r4                          /* b = a */
    mov     r4, r0                          /* a = temp */

    add     r9, r9, #1
    cmp     r9, #80
    blo     .Ls1_round

    ldr     r0, [sp, #64]
    ldr     r1, [r0, #0];  add r1, r1, r4; str r1, [r0, #0]
    ldr     r1, [r0, #4];  add r1, r1, r5; str r1, [r0, #4]
    ldr     r1, [r0, #8];  add r1, r1, r6; str r1, [r0, #8]
    ldr     r1, [r0, #12]; add r1, r1, r7; str r1, [r0, #12]
    ldr     r1, [r0, #16]; add r1, r1, r8; str r1, [r0, #16]

    add     sp, sp, #68
    pop     {r4-r11, pc}
    .size _sha1_transform, .-_sha1_transform

/* ============================================================================
 * Internal SHA-1 Streaming Context (96 bytes):
 *   +0: state[5], +20: total_len, +24: buf_len, +28: buf[64]
 * ============================================================================ */
    .section .text._sha1_stream, "ax", %progbits
    .thumb_func
    .type _sha1_init, %function
_sha1_init:
    ldr     r1, =.Lwpa2_sha1_iv
    ldr     r2, [r1, #0];  str r2, [r0, #0]
    ldr     r2, [r1, #4];  str r2, [r0, #4]
    ldr     r2, [r1, #8];  str r2, [r0, #8]
    ldr     r2, [r1, #12]; str r2, [r0, #12]
    ldr     r2, [r1, #16]; str r2, [r0, #16]
    movs    r2, #0
    str     r2, [r0, #20]
    str     r2, [r0, #24]
    bx      lr

    .thumb_func
    .type _sha1_update, %function
_sha1_update:
    push    {r4-r6, lr}
    mov     r4, r0                          /* ctx */
    mov     r5, r1                          /* data */
    mov     r6, r2                          /* len */

    ldr     r3, [r4, #20]
    add     r3, r3, r6
    str     r3, [r4, #20]

.Ls1u_loop:
    cbz     r6, .Ls1u_done
    ldr     r3, [r4, #24]
    add     r2, r4, #28
    ldrb    r1, [r5], #1
    strb    r1, [r2, r3]
    subs    r6, r6, #1
    adds    r3, r3, #1
    str     r3, [r4, #24]
    cmp     r3, #64
    bne     .Ls1u_loop
    mov     r0, r4
    add     r1, r4, #28
    bl      _sha1_transform
    movs    r3, #0
    str     r3, [r4, #24]
    b       .Ls1u_loop

.Ls1u_done:
    pop     {r4-r6, pc}

    .thumb_func
    .type _sha1_final, %function
_sha1_final:
    push    {r4-r6, lr}
    mov     r4, r0                          /* ctx */
    mov     r5, r1                          /* out20 */

    ldr     r6, [r4, #24]                   /* buf_len */
    add     r2, r4, #28
    movs    r3, #0x80
    strb    r3, [r2, r6]
    adds    r6, r6, #1

    cmp     r6, #56
    bls     .Ls1f_padzero
.Ls1f_z64:
    cmp     r6, #64
    bhs     .Ls1f_x1
    movs    r3, #0
    strb    r3, [r2, r6]
    adds    r6, r6, #1
    b       .Ls1f_z64
.Ls1f_x1:
    mov     r0, r4
    add     r1, r4, #28
    bl      _sha1_transform
    movs    r6, #0
    add     r2, r4, #28

.Ls1f_padzero:
    cmp     r6, #56
    bhs     .Ls1f_len
    movs    r3, #0
    strb    r3, [r2, r6]
    adds    r6, r6, #1
    b       .Ls1f_padzero

.Ls1f_len:
    ldr     r3, [r4, #20]
    lsrs    r0, r3, #29                     /* bit_len hi */
    lsls    r1, r3, #3                      /* bit_len lo */
    rev     r0, r0
    rev     r1, r1
    str     r0, [r2, #56]
    str     r1, [r2, #60]

    mov     r0, r4
    add     r1, r4, #28
    bl      _sha1_transform

    movs    r6, #0
.Ls1f_out:
    ldr     r0, [r4, r6, lsl #2]
    add     r1, r5, r6, lsl #2
    lsrs    r2, r0, #24; strb r2, [r1, #0]
    lsrs    r2, r0, #16; strb r2, [r1, #1]
    lsrs    r2, r0, #8;  strb r2, [r1, #2]
    strb    r0, [r1, #3]
    adds    r6, r6, #1
    cmp     r6, #5
    blo     .Ls1f_out

    pop     {r4-r6, pc}

/* ============================================================================
 * void mc_sha1(const u8 *data, u32 len, u8 *out20)
 * ============================================================================ */
    .section .text.mc_sha1, "ax", %progbits
    .global mc_sha1
    .thumb_func
    .type mc_sha1, %function
mc_sha1:
    push    {r4-r6, lr}
    sub     sp, sp, #96
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r0, sp
    bl      _sha1_init
    mov     r0, sp
    mov     r1, r4
    mov     r2, r5
    bl      _sha1_update
    mov     r0, sp
    mov     r1, r6
    bl      _sha1_final
    add     sp, sp, #96
    pop     {r4-r6, pc}
    .size mc_sha1, .-mc_sha1

/* ============================================================================
 * void mc_hmac_sha1(const u8 *key, u32 key_len, const u8 *msg, u32 msg_len, u8 *out20)
 * ============================================================================ */
    .section .text.mc_hmac_sha1, "ax", %progbits
    .global mc_hmac_sha1
    .thumb_func
    .type mc_hmac_sha1, %function
mc_hmac_sha1:
    push    {r4-r8, lr}                     /* 24 bytes pushed -> 5th arg at sp+24 */
    ldr     r8, [sp, #24]                   /* r8 = out20 */
    sub     sp, sp, #184                    /* sp+0..95=ctx, +96..159=kpad, +160..179=inner */
    mov     r4, r0                          /* key */
    mov     r5, r1                          /* key_len */
    mov     r6, r2                          /* msg */
    mov     r7, r3                          /* msg_len */

    /* Zero kpad[64] */
    add     r0, sp, #96
    movs    r1, #64
    movs    r2, #0
.Lhm_zk:
    strb    r2, [r0], #1
    subs    r1, r1, #1
    bne     .Lhm_zk

    cmp     r5, #64
    bls     .Lhm_cpk
    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #96
    bl      mc_sha1
    b       .Lhm_ipad
.Lhm_cpk:
    movs    r0, #0
    add     r1, sp, #96
.Lhm_cpkl:
    cmp     r0, r5
    bhs     .Lhm_ipad
    ldrb    r2, [r4, r0]
    strb    r2, [r1, r0]
    adds    r0, r0, #1
    b       .Lhm_cpkl

.Lhm_ipad:
    add     r0, sp, #96
    movs    r1, #64
.Lhm_x36:
    ldrb    r2, [r0]
    eor     r2, r2, #0x36
    strb    r2, [r0], #1
    subs    r1, r1, #1
    bne     .Lhm_x36

    mov     r0, sp
    bl      _sha1_init
    mov     r0, sp
    add     r1, sp, #96
    movs    r2, #64
    bl      _sha1_update
    mov     r0, sp
    mov     r1, r6
    mov     r2, r7
    bl      _sha1_update
    mov     r0, sp
    add     r1, sp, #160
    bl      _sha1_final

    add     r0, sp, #96
    movs    r1, #64
.Lhm_x6a:
    ldrb    r2, [r0]
    eor     r2, r2, #0x6A
    strb    r2, [r0], #1
    subs    r1, r1, #1
    bne     .Lhm_x6a

    mov     r0, sp
    bl      _sha1_init
    mov     r0, sp
    add     r1, sp, #96
    movs    r2, #64
    bl      _sha1_update
    mov     r0, sp
    add     r1, sp, #160
    movs    r2, #20
    bl      _sha1_update
    mov     r0, sp
    mov     r1, r8
    bl      _sha1_final

    add     sp, sp, #184
    pop     {r4-r8, pc}
    .size mc_hmac_sha1, .-mc_hmac_sha1

/* ============================================================================
 * void mc_pbkdf2_sha1(const u8 *pass, u32 pass_len, const u8 *salt,
 *                     u32 salt_len, u32 iter, u8 *out32)
 * ============================================================================ */
    .section .text.mc_pbkdf2_sha1, "ax", %progbits
    .global mc_pbkdf2_sha1
    .thumb_func
    .type mc_pbkdf2_sha1, %function
mc_pbkdf2_sha1:
    push    {r4-r11, lr}                    /* 36 bytes -> iter at sp+36, out32 at sp+40 */
    ldr     r8, [sp, #36]                   /* iter */
    ldr     r9, [sp, #40]                   /* out32 */
    sub     sp, sp, #116                    /* sp+0..7=out_arg, +8..71=salt_blk, +72..91=U, +92..111=T */
    mov     r4, r0                          /* pass */
    mov     r5, r1                          /* pass_len */
    mov     r6, r2                          /* salt */
    mov     r7, r3                          /* salt_len */

    cmp     r7, #60
    bls     .Lpb_sc
    movs    r7, #60
.Lpb_sc:
    movs    r0, #0
    add     r1, sp, #8
.Lpb_cps:
    cmp     r0, r7
    bhs     .Lpb_b1
    ldrb    r2, [r6, r0]
    strb    r2, [r1, r0]
    adds    r0, r0, #1
    b       .Lpb_cps

.Lpb_b1:
    movs    r10, #1                         /* blk = 1, 2 */
.Lpb_blk:
    add     r0, sp, #8
    add     r0, r0, r7
    movs    r1, #0
    strb    r1, [r0, #0]
    strb    r1, [r0, #1]
    strb    r1, [r0, #2]
    strb    r10, [r0, #3]

    /* U_1 = HMAC-SHA1(pass, salt || BE32(blk)) */
    add     r0, sp, #72
    str     r0, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #8
    add     r3, r7, #4
    bl      mc_hmac_sha1

    /* T = U_1 */
    movs    r0, #0
    add     r1, sp, #72
    add     r2, sp, #92
.Lpb_ti:
    ldrb    r3, [r1, r0]
    strb    r3, [r2, r0]
    adds    r0, r0, #1
    cmp     r0, #20
    blo     .Lpb_ti

    movs    r11, #1                         /* c = 1..iter-1 */
.Lpb_iter:
    cmp     r11, r8
    bhs     .Lpb_store
    add     r0, sp, #72
    str     r0, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #72
    movs    r3, #20
    bl      mc_hmac_sha1

    movs    r0, #0
    add     r1, sp, #72
    add     r2, sp, #92
.Lpb_xor:
    ldrb    r3, [r1, r0]
    ldrb    r6, [r2, r0]
    eor     r6, r6, r3
    strb    r6, [r2, r0]
    adds    r0, r0, #1
    cmp     r0, #20
    blo     .Lpb_xor

    add     r11, r11, #1
    b       .Lpb_iter

.Lpb_store:
    cmp     r10, #1
    bne     .Lpb_st2
    movs    r0, #0
    add     r1, sp, #92
.Lpb_st1l:
    ldrb    r2, [r1, r0]
    strb    r2, [r9, r0]
    adds    r0, r0, #1
    cmp     r0, #20
    blo     .Lpb_st1l
    movs    r10, #2
    b       .Lpb_blk
.Lpb_st2:
    movs    r0, #0
    add     r1, sp, #92
    add     r2, r9, #20
.Lpb_st2l:
    ldrb    r3, [r1, r0]
    strb    r3, [r2, r0]
    adds    r0, r0, #1
    cmp     r0, #12
    blo     .Lpb_st2l

    add     sp, sp, #116
    pop     {r4-r11, pc}
    .size mc_pbkdf2_sha1, .-mc_pbkdf2_sha1

/* ============================================================================
 * void mc_wpa2_prf512(const u8 *pmk32, const u8 *data, u32 data_len,
 *                     u8 *out, u32 out_len)
 * ============================================================================ */
    .section .text.mc_wpa2_prf512, "ax", %progbits
    .global mc_wpa2_prf512
    .thumb_func
    .type mc_wpa2_prf512, %function
mc_wpa2_prf512:
    push    {r4-r10, lr}                    /* 32 bytes -> out_len at sp+32 */
    ldr     r8, [sp, #32]                   /* out_len */
    sub     sp, sp, #160                    /* sp+0..7=out_arg, +8..135=msg, +136..155=dig */
    mov     r4, r0                          /* pmk32 */
    mov     r5, r1                          /* data */
    mov     r6, r2                          /* data_len */
    mov     r7, r3                          /* out */

    cmp     r6, #96
    bls     .Lprf_cl
    movs    r6, #96
.Lprf_cl:
    ldr     r0, =.Lwpa2_prf_label
    add     r1, sp, #8
    movs    r2, #0
.Lprf_lbl:
    ldrb    r3, [r0, r2]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r2, #23
    blo     .Lprf_lbl

    add     r1, sp, #31                     /* 8 + 23 */
    movs    r2, #0
.Lprf_dat:
    cmp     r2, r6
    bhs     .Lprf_go
    ldrb    r3, [r5, r2]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    b       .Lprf_dat

.Lprf_go:
    movs    r9, #0                          /* written */
    movs    r10, #0                         /* i */
.Lprf_loop:
    cmp     r9, r8
    bhs     .Lprf_done
    add     r0, sp, #31
    strb    r10, [r0, r6]

    add     r0, sp, #136
    str     r0, [sp, #0]
    mov     r0, r4
    movs    r1, #32
    add     r2, sp, #8
    add     r3, r6, #24
    bl      mc_hmac_sha1

    movs    r0, #0
    add     r1, sp, #136
.Lprf_cp:
    cmp     r0, #20
    bhs     .Lprf_nx
    cmp     r9, r8
    bhs     .Lprf_done
    ldrb    r2, [r1, r0]
    strb    r2, [r7, r9]
    adds    r0, r0, #1
    add     r9, r9, #1
    b       .Lprf_cp
.Lprf_nx:
    add     r10, r10, #1
    b       .Lprf_loop

.Lprf_done:
    add     sp, sp, #160
    pop     {r4-r10, pc}
    .size mc_wpa2_prf512, .-mc_wpa2_prf512

/* ============================================================================
 * u32 mc_aes_key_wrap(const u8 *kek16, const u8 *plain, u32 n_blocks, u8 *out)
 * ============================================================================ */
    .section .text.mc_aes_key_wrap, "ax", %progbits
    .global mc_aes_key_wrap
    .thumb_func
    .type mc_aes_key_wrap, %function
mc_aes_key_wrap:
    push    {r4-r10, lr}
    sub     sp, sp, #192                    /* sp+0..175=rk, +176..191=B */
    mov     r4, r1                          /* plain */
    mov     r5, r2                          /* n_blocks */
    mov     r6, r3                          /* out */

    mov     r1, sp
    bl      mc_aes128_expand_key

    movs    r0, #0
    movs    r1, #0xA6
.Lkw_iv:
    strb    r1, [r6, r0]
    adds    r0, r0, #1
    cmp     r0, #8
    blo     .Lkw_iv

    lsls    r1, r5, #3
    movs    r0, #0
    add     r2, r6, #8
.Lkw_cp:
    cmp     r0, r1
    bhs     .Lkw_go
    ldrb    r3, [r4, r0]
    strb    r3, [r2, r0]
    adds    r0, r0, #1
    b       .Lkw_cp

.Lkw_go:
    movs    r7, #0                          /* j = 0..5 */
    movs    r10, #0                         /* running t = n*j + i */
.Lkw_j:
    movs    r8, #1                          /* i = 1..n_blocks */
.Lkw_i:
    add     r10, r10, #1
    add     r9, r6, r8, lsl #3              /* &R[i] */
    add     r0, sp, #176
    movs    r1, #0
.Lkw_lb:
    ldrb    r2, [r6, r1]
    strb    r2, [r0, r1]
    ldrb    r2, [r9, r1]
    add     r3, r0, #8
    strb    r2, [r3, r1]
    adds    r1, r1, #1
    cmp     r1, #8
    blo     .Lkw_lb

    mov     r0, sp
    add     r1, sp, #176
    bl      mc_aes128_encrypt_block

    ldrb    r0, [sp, #183]
    and     r1, r10, #0xFF
    eor     r0, r0, r1
    strb    r0, [sp, #183]
    ldrb    r0, [sp, #182]
    lsr     r1, r10, #8
    and     r1, r1, #0xFF
    eor     r0, r0, r1
    strb    r0, [sp, #182]

    add     r0, sp, #176
    movs    r1, #0
.Lkw_sb:
    ldrb    r2, [r0, r1]
    strb    r2, [r6, r1]
    add     r3, r0, #8
    ldrb    r2, [r3, r1]
    strb    r2, [r9, r1]
    adds    r1, r1, #1
    cmp     r1, #8
    blo     .Lkw_sb

    add     r8, r8, #1
    cmp     r8, r5
    bls     .Lkw_i
    adds    r7, r7, #1
    cmp     r7, #6
    blo     .Lkw_j

    adds    r0, r5, #1
    lsls    r0, r0, #3
    add     sp, sp, #192
    pop     {r4-r10, pc}
    .size mc_aes_key_wrap, .-mc_aes_key_wrap

/* ============================================================================
 * u32 mc_aes_key_unwrap(const u8 *kek16, const u8 *cipher, u32 n_blocks, u8 *out)
 * ============================================================================ */
    .section .text.mc_aes_key_unwrap, "ax", %progbits
    .global mc_aes_key_unwrap
    .thumb_func
    .type mc_aes_key_unwrap, %function
mc_aes_key_unwrap:
    push    {r4-r10, lr}
    sub     sp, sp, #200                    /* +0..175=rk, +176..191=B, +192..199=A */
    mov     r4, r1                          /* cipher */
    mov     r5, r2                          /* n_blocks */
    mov     r6, r3                          /* out */

    mov     r1, sp
    bl      mc_aes128_expand_key

    add     r0, sp, #192
    movs    r1, #0
.Lku_la:
    ldrb    r2, [r4, r1]
    strb    r2, [r0, r1]
    adds    r1, r1, #1
    cmp     r1, #8
    blo     .Lku_la

    lsls    r1, r5, #3
    movs    r0, #0
    add     r2, r4, #8
.Lku_cp:
    cmp     r0, r1
    bhs     .Lku_go
    ldrb    r3, [r2, r0]
    strb    r3, [r6, r0]
    adds    r0, r0, #1
    b       .Lku_cp

.Lku_go:
    /* t starts at 6 * n_blocks and counts down to 1 */
    add     r10, r5, r5, lsl #1             /* 3 * n */
    lsl     r10, r10, #1                    /* 6 * n */
    movs    r7, #6                          /* 6 outer rounds */
.Lku_j:
    mov     r8, r5                          /* i = n_blocks..1 */
.Lku_i:
    sub     r0, r8, #1
    add     r9, r6, r0, lsl #3              /* &R[i-1] */
    add     r0, sp, #176
    add     r1, sp, #192
    movs    r2, #0
.Lku_lb:
    ldrb    r3, [r1, r2]
    strb    r3, [r0, r2]
    ldrb    r3, [r9, r2]
    add     r4, r0, #8
    strb    r3, [r4, r2]
    adds    r2, r2, #1
    cmp     r2, #8
    blo     .Lku_lb

    ldrb    r0, [sp, #183]
    and     r1, r10, #0xFF
    eor     r0, r0, r1
    strb    r0, [sp, #183]
    ldrb    r0, [sp, #182]
    lsr     r1, r10, #8
    and     r1, r1, #0xFF
    eor     r0, r0, r1
    strb    r0, [sp, #182]
    sub     r10, r10, #1

    mov     r0, sp
    add     r1, sp, #176
    bl      mc_aes128_decrypt_block

    add     r0, sp, #176
    add     r1, sp, #192
    movs    r2, #0
.Lku_sb:
    ldrb    r3, [r0, r2]
    strb    r3, [r1, r2]
    add     r4, r0, #8
    ldrb    r3, [r4, r2]
    strb    r3, [r9, r2]
    adds    r2, r2, #1
    cmp     r2, #8
    blo     .Lku_sb

    subs    r8, r8, #1
    bne     .Lku_i
    subs    r7, r7, #1
    bne     .Lku_j

    add     r0, sp, #192
    movs    r1, #0
    movs    r2, #0
.Lku_chk:
    ldrb    r3, [r0, r1]
    eor     r3, r3, #0xA6
    orr     r2, r2, r3
    adds    r1, r1, #1
    cmp     r1, #8
    blo     .Lku_chk

    movs    r0, #0
    cmp     r2, #0
    it      eq
    moveq   r0, #1

    add     sp, sp, #200
    pop     {r4-r10, pc}
    .size mc_aes_key_unwrap, .-mc_aes_key_unwrap

/* ============================================================================
 * CCMP Helpers & Public Encrypt/Decrypt
 * ============================================================================ */
    .section .text._ccmp_helpers, "ax", %progbits
    .thumb_func
    .type _ccmp_build_blk, %function
_ccmp_build_blk:
    /* r0=hdr24 (or hdr26 if QoS FC0&0x80), r1=pn6, r2=b16, r3=flags | (val << 8) */
    strb    r3, [r2, #0]
    /* IEEE 802.11i Nonce Flags: priority = QoS TID (hdr[24] & 0x0F) if FC0 & 0x80 else 0 */
    ldrb    r12, [r0, #0]
    tst     r12, #0x80
    ite     eq
    moveq   r12, #0
    ldrbne  r12, [r0, #24]
    and     r12, r12, #0x0F
    strb    r12, [r2, #1]
    ldrb    r12, [r0, #10]; strb r12, [r2, #2]
    ldrb    r12, [r0, #11]; strb r12, [r2, #3]
    ldrb    r12, [r0, #12]; strb r12, [r2, #4]
    ldrb    r12, [r0, #13]; strb r12, [r2, #5]
    ldrb    r12, [r0, #14]; strb r12, [r2, #6]
    ldrb    r12, [r0, #15]; strb r12, [r2, #7]
    ldrb    r12, [r1, #5];  strb r12, [r2, #8]
    ldrb    r12, [r1, #4];  strb r12, [r2, #9]
    ldrb    r12, [r1, #3];  strb r12, [r2, #10]
    ldrb    r12, [r1, #2];  strb r12, [r2, #11]
    ldrb    r12, [r1, #1];  strb r12, [r2, #12]
    ldrb    r12, [r1, #0];  strb r12, [r2, #13]
    lsrs    r12, r3, #16
    strb    r12, [r2, #14]
    lsrs    r12, r3, #8
    strb    r12, [r2, #15]
    bx      lr

    .thumb_func
    .type _ccmp_cbc_mac, %function
_ccmp_cbc_mac:
    /* r0=rk, r1=hdr24, r2=pn6, r3=pt, [sp+0]=pt_len, [sp+4]=out_t8 */
    push    {r4-r9, lr}                     /* 28 bytes -> pt_len at sp+28, out_t8 at sp+32 */
    ldr     r8, [sp, #28]                   /* pt_len */
    ldr     r9, [sp, #32]                   /* out_t8 */
    sub     sp, sp, #36                     /* sp+0..15=X, +16..31=tmp */
    mov     r4, r0                          /* rk */
    mov     r5, r1                          /* hdr24 */
    mov     r6, r2                          /* pn6 */
    mov     r7, r3                          /* pt */

    mov     r0, r5
    mov     r1, r6
    mov     r2, sp
    lsl     r3, r8, #8
    orr     r3, r3, #0x59
    bl      _ccmp_build_blk

    mov     r0, r4
    mov     r1, sp
    bl      mc_aes128_encrypt_block

    /* AAD block 1 (22B non-QoS or 24B QoS) */
    movs    r0, #0
    strb    r0, [sp, #16]
    ldrb    r1, [r5, #0]
    tst     r1, #0x80
    ite     eq
    moveq   r0, #22
    movne   r0, #24
    strb    r0, [sp, #17]
    ldrb    r0, [r5, #0]
    and     r0, r0, #0x8F
    strb    r0, [sp, #18]
    ldrb    r0, [r5, #1]
    and     r0, r0, #0xC7
    orr     r0, r0, #0x40
    strb    r0, [sp, #19]
    movs    r0, #0
    add     r1, r5, #4
    add     r2, sp, #20
.Lcm_a12:
    ldrb    r3, [r1, r0]
    strb    r3, [r2, r0]
    adds    r0, r0, #1
    cmp     r0, #12
    blo     .Lcm_a12

    movs    r0, #0
.Lcm_x1:
    ldrb    r1, [sp, r0]
    add     r2, sp, #16
    ldrb    r3, [r2, r0]
    eor     r1, r1, r3
    strb    r1, [sp, r0]
    adds    r0, r0, #1
    cmp     r0, #16
    blo     .Lcm_x1
    mov     r0, r4
    mov     r1, sp
    bl      mc_aes128_encrypt_block

    /* AAD block 2 */
    movs    r0, #0
    add     r1, r5, #16
    add     r2, sp, #16
.Lcm_a3:
    ldrb    r3, [r1, r0]
    strb    r3, [r2, r0]
    adds    r0, r0, #1
    cmp     r0, #6
    blo     .Lcm_a3
    ldrb    r0, [r5, #22]
    and     r0, r0, #0x0F
    strb    r0, [sp, #22]
    movs    r0, #7
    movs    r3, #0
.Lcm_az:
    strb    r3, [r2, r0]
    adds    r0, r0, #1
    cmp     r0, #16
    blo     .Lcm_az
    /* If QoS Data (FC0 & 0x80), AAD[22] (sp+24) = QoS Control[0] & 0x0F */
    ldrb    r0, [r5, #0]
    tst     r0, #0x80
    beq     1f
    ldrb    r0, [r5, #24]
    and     r0, r0, #0x0F
    strb    r0, [sp, #24]
1:

    movs    r0, #0
.Lcm_x2:
    ldrb    r1, [sp, r0]
    add     r2, sp, #16
    ldrb    r3, [r2, r0]
    eor     r1, r1, r3
    strb    r1, [sp, r0]
    adds    r0, r0, #1
    cmp     r0, #16
    blo     .Lcm_x2
    mov     r0, r4
    mov     r1, sp
    bl      mc_aes128_encrypt_block

.Lcm_pt:
    cmp     r8, #0
    beq     .Lcm_done
    movs    r0, #0
.Lcm_px:
    cmp     r0, #16
    bhs     .Lcm_pe
    cmp     r8, #0
    beq     .Lcm_pe
    ldrb    r1, [r7], #1
    ldrb    r2, [sp, r0]
    eor     r2, r2, r1
    strb    r2, [sp, r0]
    sub     r8, r8, #1
    adds    r0, r0, #1
    b       .Lcm_px
.Lcm_pe:
    mov     r0, r4
    mov     r1, sp
    bl      mc_aes128_encrypt_block
    b       .Lcm_pt

.Lcm_done:
    movs    r0, #0
.Lcm_out:
    ldrb    r1, [sp, r0]
    strb    r1, [r9, r0]
    adds    r0, r0, #1
    cmp     r0, #8
    blo     .Lcm_out

    add     sp, sp, #36
    pop     {r4-r9, pc}

    .thumb_func
    .type _ccmp_ctr, %function
_ccmp_ctr:
    /* r0=rk, r1=hdr24, r2=pn6, r3=src, [sp+0]=dst, [sp+4]=len, [sp+8]=s0_out8 */
    push    {r4-r11, lr}                    /* 36B -> dst=+36, len=+40, s0=+44 */
    ldr     r8, [sp, #36]                   /* dst */
    ldr     r9, [sp, #40]                   /* len */
    ldr     r10, [sp, #44]                  /* s0_out8 */
    sub     sp, sp, #20                     /* sp+0..15=blk */
    mov     r4, r0                          /* rk */
    mov     r5, r1                          /* hdr24 */
    mov     r6, r2                          /* pn6 */
    mov     r7, r3                          /* src */

    mov     r0, r5
    mov     r1, r6
    mov     r2, sp
    movs    r3, #0x01
    bl      _ccmp_build_blk
    mov     r0, r4
    mov     r1, sp
    bl      mc_aes128_encrypt_block
    movs    r0, #0
.Lct_s0:
    ldrb    r1, [sp, r0]
    strb    r1, [r10, r0]
    adds    r0, r0, #1
    cmp     r0, #8
    blo     .Lct_s0

    movs    r11, #1
.Lct_loop:
    cmp     r9, #0
    beq     .Lct_done
    mov     r0, r5
    mov     r1, r6
    mov     r2, sp
    lsl     r3, r11, #8
    orr     r3, r3, #0x01
    bl      _ccmp_build_blk
    mov     r0, r4
    mov     r1, sp
    bl      mc_aes128_encrypt_block

    movs    r0, #0
.Lct_xor:
    cmp     r0, #16
    bhs     .Lct_nx
    cmp     r9, #0
    beq     .Lct_done
    ldrb    r1, [r7], #1
    ldrb    r2, [sp, r0]
    eor     r1, r1, r2
    strb    r1, [r8], #1
    sub     r9, r9, #1
    adds    r0, r0, #1
    b       .Lct_xor
.Lct_nx:
    add     r11, r11, #1
    b       .Lct_loop

.Lct_done:
    add     sp, sp, #20
    pop     {r4-r11, pc}

/* ============================================================================
 * u32 mc_ccmp_encrypt(const u8 *tk16, const u8 *hdr24, const u8 *pn6,
 *                     const u8 *pt, u32 pt_len, u8 *out)
 * ============================================================================ */
    .section .text.mc_ccmp_encrypt, "ax", %progbits
    .global mc_ccmp_encrypt
    .thumb_func
    .type mc_ccmp_encrypt, %function
mc_ccmp_encrypt:
    push    {r4-r8, lr}                     /* 24B -> pt_len=+24, out=+28 */
    ldr     r7, [sp, #24]                   /* pt_len */
    ldr     r8, [sp, #28]                   /* out */
    sub     sp, sp, #208                    /* +0..15=args, +16..191=rk, +192..199=T, +200..207=S0 */
    mov     r4, r1                          /* hdr24 */
    mov     r5, r2                          /* pn6 */
    mov     r6, r3                          /* pt */

    add     r1, sp, #16
    bl      mc_aes128_expand_key

    ldrb    r0, [r5, #0]; strb r0, [r8, #0]
    ldrb    r0, [r5, #1]; strb r0, [r8, #1]
    movs    r0, #0;       strb r0, [r8, #2]
    movs    r0, #0x20;    strb r0, [r8, #3]
    ldrb    r0, [r5, #2]; strb r0, [r8, #4]
    ldrb    r0, [r5, #3]; strb r0, [r8, #5]
    ldrb    r0, [r5, #4]; strb r0, [r8, #6]
    ldrb    r0, [r5, #5]; strb r0, [r8, #7]

    str     r7, [sp, #0]
    add     r0, sp, #192
    str     r0, [sp, #4]
    add     r0, sp, #16
    mov     r1, r4
    mov     r2, r5
    mov     r3, r6
    bl      _ccmp_cbc_mac

    add     r0, r8, #8
    str     r0, [sp, #0]
    str     r7, [sp, #4]
    add     r0, sp, #200
    str     r0, [sp, #8]
    add     r0, sp, #16
    mov     r1, r4
    mov     r2, r5
    mov     r3, r6
    bl      _ccmp_ctr

    add     r0, r8, #8
    add     r0, r0, r7
    add     r1, sp, #192
    add     r2, sp, #200
    movs    r3, #0
.Lce_mic:
    ldrb    r4, [r1, r3]
    ldrb    r5, [r2, r3]
    eor     r4, r4, r5
    strb    r4, [r0, r3]
    adds    r3, r3, #1
    cmp     r3, #8
    blo     .Lce_mic

    add     r0, r7, #16
    add     sp, sp, #208
    pop     {r4-r8, pc}
    .size mc_ccmp_encrypt, .-mc_ccmp_encrypt

/* ============================================================================
 * i32 mc_ccmp_decrypt(const u8 *tk16, const u8 *hdr24, const u8 *in,
 *                     u32 in_len, u8 *out_pt)
 * ============================================================================ */
    .section .text.mc_ccmp_decrypt, "ax", %progbits
    .global mc_ccmp_decrypt
    .thumb_func
    .type mc_ccmp_decrypt, %function
mc_ccmp_decrypt:
    push    {r4-r8, lr}                     /* 24B -> out_pt=+24 */
    ldr     r7, [sp, #24]                   /* out_pt */
    sub     sp, sp, #216                    /* +0..15=args, +16..191=rk, +192..199=T, +200..207=S0, +208..213=pn6 */
    cmp     r3, #16
    blo     .Lcd_fail

    mov     r4, r1                          /* hdr24 */
    mov     r5, r2                          /* in */
    subs    r6, r3, #16                     /* pt_len */

    add     r1, sp, #16
    bl      mc_aes128_expand_key

    ldrb    r0, [r5, #0]; strb r0, [sp, #208]
    ldrb    r0, [r5, #1]; strb r0, [sp, #209]
    ldrb    r0, [r5, #4]; strb r0, [sp, #210]
    ldrb    r0, [r5, #5]; strb r0, [sp, #211]
    ldrb    r0, [r5, #6]; strb r0, [sp, #212]
    ldrb    r0, [r5, #7]; strb r0, [sp, #213]

    str     r7, [sp, #0]
    str     r6, [sp, #4]
    add     r0, sp, #200
    str     r0, [sp, #8]
    add     r0, sp, #16
    mov     r1, r4
    add     r2, sp, #208
    add     r3, r5, #8
    bl      _ccmp_ctr

    str     r6, [sp, #0]
    add     r0, sp, #192
    str     r0, [sp, #4]
    add     r0, sp, #16
    mov     r1, r4
    add     r2, sp, #208
    mov     r3, r7
    bl      _ccmp_cbc_mac

    add     r0, r5, #8
    add     r0, r0, r6
    add     r1, sp, #192
    add     r2, sp, #200
    movs    r3, #0
    movs    r8, #0
.Lcd_chk:
    ldrb    r4, [r1, r3]
    ldrb    r5, [r2, r3]
    eor     r4, r4, r5
    ldrb    r5, [r0, r3]
    eor     r4, r4, r5
    orr     r8, r8, r4
    adds    r3, r3, #1
    cmp     r3, #8
    blo     .Lcd_chk

    cmp     r8, #0
    bne     .Lcd_fail
    mov     r0, r6
    b       .Lcd_ret
.Lcd_fail:
    mov     r0, #-1
.Lcd_ret:
    add     sp, sp, #216
    pop     {r4-r8, pc}
    .size mc_ccmp_decrypt, .-mc_ccmp_decrypt
