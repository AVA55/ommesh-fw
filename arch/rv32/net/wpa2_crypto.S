/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Lightweight WPA2-PSK Crypto Primitives (~1.5 KB):
 *   - FIPS 180-4 SHA-1 (streaming + one-shot)
 *   - RFC 2104 HMAC-SHA1
 *   - RFC 2898 PBKDF2-HMAC-SHA1 (WPA2-PSK PMK derivation)
 *   - IEEE 802.11i PRF-384/512 (WPA2 PTK derivation)
 *   - RFC 3394 AES-128 Key Wrap & Unwrap (reuses mc_aes128_*)
 *   - IEEE 802.11i AES-128-CCMP Encrypt & Decrypt (reuses mc_aes128_*)
 * ============================================================================ */

    .section .rodata.wpa2_crypto, "a", @progbits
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
 *   a0 = state, a1 = block
 *   Uses rolling 16-word W buffer on stack (64B) for minimal code & stack.
 * ============================================================================ */
    .section .text._sha1_transform, "ax", @progbits
    .type _sha1_transform, @function
_sha1_transform:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)
    sw      s2, 96(sp)
    sw      s3, 92(sp)
    sw      s4, 88(sp)
    sw      s5, 84(sp)
    sw      s6, 80(sp)
    sw      s7, 76(sp)
    sw      s8, 72(sp)
    sw      s9, 68(sp)
    sw      s10, 64(sp)

    mv      s10, a0                         /* s10 = state ptr */

    /* Load 16 big-endian words into W[0..15] at sp[0..63] */
    li      t0, 0
.Ls1_loadw:
    slli    t1, t0, 2
    add     t2, a1, t1
    lbu     t3, 0(t2)
    lbu     t4, 1(t2)
    lbu     t5, 2(t2)
    lbu     t6, 3(t2)
    slli    t3, t3, 24
    slli    t4, t4, 16
    slli    t5, t5, 8
    or      t3, t3, t4
    or      t3, t3, t5
    or      t3, t3, t6
    add     t2, sp, t1
    sw      t3, 0(t2)
    addi    t0, t0, 1
    li      t4, 16
    bltu    t0, t4, .Ls1_loadw

    /* Working vars: s0=a, s1=b, s2=c, s3=d, s4=e */
    lw      s0, 0(s10)
    lw      s1, 4(s10)
    lw      s2, 8(s10)
    lw      s3, 12(s10)
    lw      s4, 16(s10)
    la      s9, .Lwpa2_sha1_k

    li      s5, 0                           /* s5 = t (0..79) */
.Ls1_round:
    andi    t0, s5, 15                      /* idx = t & 15 */
    li      t1, 16
    bltu    s5, t1, .Ls1_have_w
    /* W[idx] = rotl1(W[(t-3)&15] ^ W[(t-8)&15] ^ W[(t-14)&15] ^ W[idx]) */
    addi    t2, s5, -3
    andi    t2, t2, 15
    slli    t2, t2, 2
    add     t2, sp, t2
    lw      t3, 0(t2)

    addi    t2, s5, -8
    andi    t2, t2, 15
    slli    t2, t2, 2
    add     t2, sp, t2
    lw      t4, 0(t2)
    xor     t3, t3, t4

    addi    t2, s5, -14
    andi    t2, t2, 15
    slli    t2, t2, 2
    add     t2, sp, t2
    lw      t4, 0(t2)
    xor     t3, t3, t4

    slli    t2, t0, 2
    add     t2, sp, t2
    lw      t4, 0(t2)
    xor     t3, t3, t4

    slli    t4, t3, 1
    srli    t5, t3, 31
    or      t6, t4, t5                      /* t6 = W[t] */
    sw      t6, 0(t2)
    j       .Ls1_f
.Ls1_have_w:
    slli    t2, t0, 2
    add     t2, sp, t2
    lw      t6, 0(t2)                       /* t6 = W[t] */

.Ls1_f:
    li      t1, 20
    bltu    s5, t1, .Ls1_f0
    li      t1, 40
    bltu    s5, t1, .Ls1_f1
    li      t1, 60
    bltu    s5, t1, .Ls1_f2
    /* Round 60..79 */
    xor     t2, s1, s2
    xor     t2, t2, s3
    lw      t3, 12(s9)
    j       .Ls1_step
.Ls1_f0:
    /* d ^ (b & (c ^ d)) */
    xor     t2, s2, s3
    and     t2, t2, s1
    xor     t2, t2, s3
    lw      t3, 0(s9)
    j       .Ls1_step
.Ls1_f1:
    xor     t2, s1, s2
    xor     t2, t2, s3
    lw      t3, 4(s9)
    j       .Ls1_step
.Ls1_f2:
    /* (b & c) | (d & (b | c)) */
    and     t4, s1, s2
    or      t5, s1, s2
    and     t5, t5, s3
    or      t2, t4, t5
    lw      t3, 8(s9)

.Ls1_step:
    /* temp = rotl5(a) + f + e + k + W[t] */
    slli    t4, s0, 5
    srli    t5, s0, 27
    or      t4, t4, t5
    add     t4, t4, t2
    add     t4, t4, s4
    add     t4, t4, t3
    add     t4, t4, t6

    mv      s4, s3                          /* e = d */
    mv      s3, s2                          /* d = c */
    slli    t5, s1, 30                      /* c = rotl30(b) */
    srli    t2, s1, 2
    or      s2, t5, t2
    mv      s1, s0                          /* b = a */
    mv      s0, t4                          /* a = temp */

    addi    s5, s5, 1
    li      t1, 80
    bltu    s5, t1, .Ls1_round

    /* Add working vars back to state */
    lw      t0, 0(s10);  add t0, t0, s0; sw t0, 0(s10)
    lw      t0, 4(s10);  add t0, t0, s1; sw t0, 4(s10)
    lw      t0, 8(s10);  add t0, t0, s2; sw t0, 8(s10)
    lw      t0, 12(s10); add t0, t0, s3; sw t0, 12(s10)
    lw      t0, 16(s10); add t0, t0, s4; sw t0, 16(s10)

    lw      s10, 64(sp)
    lw      s9, 68(sp)
    lw      s8, 72(sp)
    lw      s7, 76(sp)
    lw      s6, 80(sp)
    lw      s5, 84(sp)
    lw      s4, 88(sp)
    lw      s3, 92(sp)
    lw      s2, 96(sp)
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret
    .size _sha1_transform, .-_sha1_transform

/* ============================================================================
 * Internal SHA-1 Streaming Context (96 bytes):
 *   +0:  u32 state[5]
 *   +20: u32 total_len
 *   +24: u32 buf_len
 *   +28: u8  buf[64]
 * ============================================================================ */
    .section .text._sha1_stream, "ax", @progbits
    .type _sha1_init, @function
_sha1_init:
    la      t0, .Lwpa2_sha1_iv
    lw      t1, 0(t0);  sw t1, 0(a0)
    lw      t1, 4(t0);  sw t1, 4(a0)
    lw      t1, 8(t0);  sw t1, 8(a0)
    lw      t1, 12(t0); sw t1, 12(a0)
    lw      t1, 16(t0); sw t1, 16(a0)
    sw      zero, 20(a0)
    sw      zero, 24(a0)
    ret

    .type _sha1_update, @function
_sha1_update:
    /* a0 = ctx, a1 = data, a2 = len */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2

    lw      t0, 20(s0)
    add     t0, t0, s2
    sw      t0, 20(s0)

.Ls1u_loop:
    beqz    s2, .Ls1u_done
    lw      t0, 24(s0)                      /* buf_len */
    addi    t1, s0, 28
    add     t1, t1, t0
    lbu     t2, 0(s1)
    sb      t2, 0(t1)
    addi    s1, s1, 1
    addi    s2, s2, -1
    addi    t0, t0, 1
    sw      t0, 24(s0)
    li      t3, 64
    bne     t0, t3, .Ls1u_loop
    mv      a0, s0
    addi    a1, s0, 28
    call    _sha1_transform
    sw      zero, 24(s0)
    j       .Ls1u_loop

.Ls1u_done:
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

    .type _sha1_final, @function
_sha1_final:
    /* a0 = ctx, a1 = out20 */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    mv      s0, a0
    mv      s1, a1

    lw      t0, 24(s0)                      /* buf_len */
    addi    t1, s0, 28
    add     t2, t1, t0
    li      t3, 0x80
    sb      t3, 0(t2)
    addi    t0, t0, 1

    li      t3, 56
    ble     t0, t3, .Ls1f_padzero
    /* Zero to 64 and transform */
.Ls1f_z64:
    li      t4, 64
    bge     t0, t4, .Ls1f_xform1
    add     t2, t1, t0
    sb      zero, 0(t2)
    addi    t0, t0, 1
    j       .Ls1f_z64
.Ls1f_xform1:
    mv      a0, s0
    addi    a1, s0, 28
    call    _sha1_transform
    li      t0, 0
    addi    t1, s0, 28

.Ls1f_padzero:
    li      t3, 56
    bge     t0, t3, .Ls1f_len
    add     t2, t1, t0
    sb      zero, 0(t2)
    addi    t0, t0, 1
    j       .Ls1f_padzero

.Ls1f_len:
    lw      t4, 20(s0)                      /* total_len bytes */
    srli    t5, t4, 29                      /* bit_len hi */
    slli    t6, t4, 3                       /* bit_len lo */
    srli    t2, t5, 24; sb t2, 56(t1)
    srli    t2, t5, 16; sb t2, 57(t1)
    srli    t2, t5, 8;  sb t2, 58(t1)
    sb      t5, 59(t1)
    srli    t2, t6, 24; sb t2, 60(t1)
    srli    t2, t6, 16; sb t2, 61(t1)
    srli    t2, t6, 8;  sb t2, 62(t1)
    sb      t6, 63(t1)

    mv      a0, s0
    addi    a1, s0, 28
    call    _sha1_transform

    /* Write 5 big-endian words to out20 */
    li      t0, 0
.Ls1f_out:
    slli    t1, t0, 2
    add     t2, s0, t1
    lw      t3, 0(t2)
    add     t4, s1, t1
    srli    t5, t3, 24; sb t5, 0(t4)
    srli    t5, t3, 16; sb t5, 1(t4)
    srli    t5, t3, 8;  sb t5, 2(t4)
    sb      t3, 3(t4)
    addi    t0, t0, 1
    li      t5, 5
    bltu    t0, t5, .Ls1f_out

    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* ============================================================================
 * void mc_sha1(const u8 *data, u32 len, u8 *out20)
 * ============================================================================ */
    .section .text.mc_sha1, "ax", @progbits
    .globl mc_sha1
    .type mc_sha1, @function
mc_sha1:
    addi    sp, sp, -128
    sw      ra, 124(sp)
    sw      s0, 120(sp)
    sw      s1, 116(sp)
    sw      s2, 112(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      a0, sp
    call    _sha1_init
    mv      a0, sp
    mv      a1, s0
    mv      a2, s1
    call    _sha1_update
    mv      a0, sp
    mv      a1, s2
    call    _sha1_final
    lw      s2, 112(sp)
    lw      s1, 116(sp)
    lw      s0, 120(sp)
    lw      ra, 124(sp)
    addi    sp, sp, 128
    ret
    .size mc_sha1, .-mc_sha1

/* ============================================================================
 * void mc_hmac_sha1(const u8 *key, u32 key_len, const u8 *msg, u32 msg_len, u8 *out20)
 * ============================================================================ */
    .section .text.mc_hmac_sha1, "ax", @progbits
    .globl mc_hmac_sha1
    .type mc_hmac_sha1, @function
mc_hmac_sha1:
    /* Stack layout:
     *   sp+0..95:    sha1_ctx (96B)
     *   sp+96..159:  kpad (64B)
     *   sp+160..179: inner_hash (20B) */
    addi    sp, sp, -224
    sw      ra, 220(sp)
    sw      s0, 216(sp)
    sw      s1, 212(sp)
    sw      s2, 208(sp)
    sw      s3, 204(sp)
    sw      s4, 200(sp)
    mv      s0, a0                          /* key */
    mv      s1, a1                          /* key_len */
    mv      s2, a2                          /* msg */
    mv      s3, a3                          /* msg_len */
    mv      s4, a4                          /* out20 */

    /* Zero kpad[64] */
    addi    t0, sp, 96
    li      t1, 64
.Lhm_zk:
    sb      zero, 0(t0)
    addi    t0, t0, 1
    addi    t1, t1, -1
    bnez    t1, .Lhm_zk

    li      t0, 64
    bleu    s1, t0, .Lhm_cpk
    /* key_len > 64: hash key into kpad[0..19] */
    mv      a0, s0
    mv      a1, s1
    addi    a2, sp, 96
    call    mc_sha1
    j       .Lhm_ipad
.Lhm_cpk:
    li      t0, 0
.Lhm_cpk_l:
    bgeu    t0, s1, .Lhm_ipad
    add     t1, s0, t0
    lbu     t2, 0(t1)
    addi    t1, sp, 96
    add     t1, t1, t0
    sb      t2, 0(t1)
    addi    t0, t0, 1
    j       .Lhm_cpk_l

.Lhm_ipad:
    addi    t0, sp, 96
    li      t1, 64
.Lhm_x36:
    lbu     t2, 0(t0)
    xori    t2, t2, 0x36
    sb      t2, 0(t0)
    addi    t0, t0, 1
    addi    t1, t1, -1
    bnez    t1, .Lhm_x36

    mv      a0, sp
    call    _sha1_init
    mv      a0, sp
    addi    a1, sp, 96
    li      a2, 64
    call    _sha1_update
    mv      a0, sp
    mv      a1, s2
    mv      a2, s3
    call    _sha1_update
    mv      a0, sp
    addi    a1, sp, 160
    call    _sha1_final

    /* opad: XOR kpad with (0x36 ^ 0x5C) = 0x6A */
    addi    t0, sp, 96
    li      t1, 64
.Lhm_x6a:
    lbu     t2, 0(t0)
    xori    t2, t2, 0x6A
    sb      t2, 0(t0)
    addi    t0, t0, 1
    addi    t1, t1, -1
    bnez    t1, .Lhm_x6a

    mv      a0, sp
    call    _sha1_init
    mv      a0, sp
    addi    a1, sp, 96
    li      a2, 64
    call    _sha1_update
    mv      a0, sp
    addi    a1, sp, 160
    li      a2, 20
    call    _sha1_update
    mv      a0, sp
    mv      a1, s4
    call    _sha1_final

    lw      s4, 200(sp)
    lw      s3, 204(sp)
    lw      s2, 208(sp)
    lw      s1, 212(sp)
    lw      s0, 216(sp)
    lw      ra, 220(sp)
    addi    sp, sp, 224
    ret
    .size mc_hmac_sha1, .-mc_hmac_sha1

/* ============================================================================
 * void mc_pbkdf2_sha1(const u8 *pass, u32 pass_len, const u8 *salt,
 *                     u32 salt_len, u32 iter, u8 *out32)
 *   Computes 32-byte WPA2-PSK PMK (blocks 1 & 2, salt_len <= 60).
 * ============================================================================ */
    .section .text.mc_pbkdf2_sha1, "ax", @progbits
    .globl mc_pbkdf2_sha1
    .type mc_pbkdf2_sha1, @function
mc_pbkdf2_sha1:
    /* Stack:
     *   sp+0..63:   salt_blk (salt || BE32(blk))
     *   sp+64..83:  U (20B)
     *   sp+84..103: T (20B) */
    addi    sp, sp, -160
    sw      ra, 156(sp)
    sw      s0, 152(sp)
    sw      s1, 148(sp)
    sw      s2, 144(sp)
    sw      s3, 140(sp)
    sw      s4, 136(sp)
    sw      s5, 132(sp)
    sw      s6, 128(sp)
    sw      s7, 124(sp)

    mv      s0, a0                          /* pass */
    mv      s1, a1                          /* pass_len */
    mv      s2, a2                          /* salt */
    mv      s3, a3                          /* salt_len */
    mv      s4, a4                          /* iter */
    mv      s5, a5                          /* out32 */

    /* Clamp salt_len <= 60 */
    li      t0, 60
    bleu    s3, t0, .Lpb_sc
    mv      s3, t0
.Lpb_sc:
    /* Copy salt to sp+0 */
    li      t0, 0
.Lpb_cps:
    bgeu    t0, s3, .Lpb_blk_init
    add     t1, s2, t0
    lbu     t2, 0(t1)
    add     t1, sp, t0
    sb      t2, 0(t1)
    addi    t0, t0, 1
    j       .Lpb_cps

.Lpb_blk_init:
    li      s6, 1                           /* s6 = blk (1, 2) */
.Lpb_blk_loop:
    add     t0, sp, s3
    sb      zero, 0(t0)
    sb      zero, 1(t0)
    sb      zero, 2(t0)
    sb      s6, 3(t0)

    /* U_1 = HMAC-SHA1(pass, salt || BE32(blk)) */
    mv      a0, s0
    mv      a1, s1
    mv      a2, sp
    addi    a3, s3, 4
    addi    a4, sp, 64
    call    mc_hmac_sha1

    /* T = U_1 */
    li      t0, 0
.Lpb_tinit:
    addi    t1, sp, 64
    add     t1, t1, t0
    lbu     t2, 0(t1)
    addi    t1, sp, 84
    add     t1, t1, t0
    sb      t2, 0(t1)
    addi    t0, t0, 1
    li      t3, 20
    bltu    t0, t3, .Lpb_tinit

    li      s7, 1                           /* c = 1 .. iter-1 */
.Lpb_iter:
    bgeu    s7, s4, .Lpb_store
    mv      a0, s0
    mv      a1, s1
    addi    a2, sp, 64
    li      a3, 20
    addi    a4, sp, 64
    call    mc_hmac_sha1

    li      t0, 0
.Lpb_xor:
    addi    t1, sp, 64
    add     t1, t1, t0
    lbu     t2, 0(t1)
    addi    t3, sp, 84
    add     t3, t3, t0
    lbu     t4, 0(t3)
    xor     t4, t4, t2
    sb      t4, 0(t3)
    addi    t0, t0, 1
    li      t5, 20
    bltu    t0, t5, .Lpb_xor

    addi    s7, s7, 1
    j       .Lpb_iter

.Lpb_store:
    li      t0, 1
    beq     s6, t0, .Lpb_st1
    /* blk 2: copy 12 bytes to out32+20 */
    li      t0, 0
.Lpb_st2:
    addi    t1, sp, 84
    add     t1, t1, t0
    lbu     t2, 0(t1)
    addi    t3, s5, 20
    add     t3, t3, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    li      t4, 12
    bltu    t0, t4, .Lpb_st2
    j       .Lpb_done
.Lpb_st1:
    li      t0, 0
.Lpb_st1l:
    addi    t1, sp, 84
    add     t1, t1, t0
    lbu     t2, 0(t1)
    add     t3, s5, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    li      t4, 20
    bltu    t0, t4, .Lpb_st1l
    li      s6, 2
    j       .Lpb_blk_loop

.Lpb_done:
    lw      s7, 124(sp)
    lw      s6, 128(sp)
    lw      s5, 132(sp)
    lw      s4, 136(sp)
    lw      s3, 140(sp)
    lw      s2, 144(sp)
    lw      s1, 148(sp)
    lw      s0, 152(sp)
    lw      ra, 156(sp)
    addi    sp, sp, 160
    ret
    .size mc_pbkdf2_sha1, .-mc_pbkdf2_sha1

/* ============================================================================
 * void mc_wpa2_prf512(const u8 *pmk32, const u8 *data, u32 data_len,
 *                     u8 *out, u32 out_len)
 *   IEEE 802.11i PRF: HMAC-SHA1(pmk32, "Pairwise key expansion\0" || data || i)
 *   data_len <= 96 (for WPA2 PTK: 2*MAC(12) + 2*Nonce(64) = 76 bytes).
 * ============================================================================ */
    .section .text.mc_wpa2_prf512, "ax", @progbits
    .globl mc_wpa2_prf512
    .type mc_wpa2_prf512, @function
mc_wpa2_prf512:
    /* Stack:
     *   sp+0..127:  msg_buf ("Pairwise key expansion\0"(23) || data(<=96) || i(1))
     *   sp+128..147: digest(20) */
    addi    sp, sp, -192
    sw      ra, 188(sp)
    sw      s0, 184(sp)
    sw      s1, 180(sp)
    sw      s2, 176(sp)
    sw      s3, 172(sp)
    sw      s4, 168(sp)
    sw      s5, 164(sp)
    sw      s6, 160(sp)

    mv      s0, a0                          /* pmk32 */
    mv      s1, a1                          /* data */
    mv      s2, a2                          /* data_len */
    mv      s3, a3                          /* out */
    mv      s4, a4                          /* out_len */

    li      t0, 96
    bleu    s2, t0, .Lprf_lcp
    mv      s2, t0
.Lprf_lcp:
    /* Copy 23-byte label incl NUL */
    la      t0, .Lwpa2_prf_label
    li      t1, 0
.Lprf_lbl:
    add     t2, t0, t1
    lbu     t3, 0(t2)
    add     t2, sp, t1
    sb      t3, 0(t2)
    addi    t1, t1, 1
    li      t4, 23
    bltu    t1, t4, .Lprf_lbl

    /* Copy data to sp+23 */
    li      t1, 0
.Lprf_dat:
    bgeu    t1, s2, .Lprf_run
    add     t2, s1, t1
    lbu     t3, 0(t2)
    addi    t2, sp, 23
    add     t2, t2, t1
    sb      t3, 0(t2)
    addi    t1, t1, 1
    j       .Lprf_dat

.Lprf_run:
    li      s5, 0                           /* written */
    li      s6, 0                           /* counter i */
.Lprf_loop:
    bgeu    s5, s4, .Lprf_done
    addi    t0, s2, 23
    add     t1, sp, t0
    sb      s6, 0(t1)

    mv      a0, s0
    li      a1, 32
    mv      a2, sp
    addi    a3, s2, 24
    addi    a4, sp, 128
    call    mc_hmac_sha1

    li      t0, 0
.Lprf_cp:
    li      t1, 20
    bgeu    t0, t1, .Lprf_next
    bgeu    s5, s4, .Lprf_done
    addi    t2, sp, 128
    add     t2, t2, t0
    lbu     t3, 0(t2)
    add     t4, s3, s5
    sb      t3, 0(t4)
    addi    t0, t0, 1
    addi    s5, s5, 1
    j       .Lprf_cp
.Lprf_next:
    addi    s6, s6, 1
    j       .Lprf_loop

.Lprf_done:
    lw      s6, 160(sp)
    lw      s5, 164(sp)
    lw      s4, 168(sp)
    lw      s3, 172(sp)
    lw      s2, 176(sp)
    lw      s1, 180(sp)
    lw      s0, 184(sp)
    lw      ra, 188(sp)
    addi    sp, sp, 192
    ret
    .size mc_wpa2_prf512, .-mc_wpa2_prf512

/* ============================================================================
 * u32 mc_aes_key_wrap(const u8 *kek16, const u8 *plain, u32 n_blocks, u8 *out)
 *   RFC 3394 AES-128 Key Wrap. Returns (n_blocks + 1) * 8.
 * ============================================================================ */
    .section .text.mc_aes_key_wrap, "ax", @progbits
    .globl mc_aes_key_wrap
    .type mc_aes_key_wrap, @function
mc_aes_key_wrap:
    /* Stack:
     *   sp+0..175:   rk176
     *   sp+176..191: B[16] */
    addi    sp, sp, -240
    sw      ra, 236(sp)
    sw      s0, 232(sp)
    sw      s1, 228(sp)
    sw      s2, 224(sp)
    sw      s3, 220(sp)
    sw      s4, 216(sp)
    sw      s5, 212(sp)

    mv      s0, a1                          /* plain */
    mv      s1, a2                          /* n_blocks */
    mv      s2, a3                          /* out */

    mv      a1, sp
    call    mc_aes128_expand_key

    /* Init A (out[0..7]) = 0xA6..0xA6 */
    li      t0, 0
    li      t1, 0xA6
.Lkw_iv:
    add     t2, s2, t0
    sb      t1, 0(t2)
    addi    t0, t0, 1
    li      t3, 8
    bltu    t0, t3, .Lkw_iv

    /* Copy plain (n_blocks * 8) to out + 8 */
    slli    t3, s1, 3
    li      t0, 0
.Lkw_cp:
    bgeu    t0, t3, .Lkw_rounds
    add     t1, s0, t0
    lbu     t2, 0(t1)
    addi    t1, s2, 8
    add     t1, t1, t0
    sb      t2, 0(t1)
    addi    t0, t0, 1
    j       .Lkw_cp

.Lkw_rounds:
    li      s3, 0                           /* j = 0..5 */
.Lkw_j:
    li      s4, 1                           /* i = 1..n_blocks */
.Lkw_i:
    /* B[0..7] = out[0..7], B[8..15] = out[8*i .. 8*i+7] */
    slli    s5, s4, 3
    add     s5, s2, s5                      /* &R[i] */
    li      t0, 0
.Lkw_lb:
    add     t1, s2, t0
    lbu     t2, 0(t1)
    addi    t1, sp, 176
    add     t1, t1, t0
    sb      t2, 0(t1)
    add     t3, s5, t0
    lbu     t2, 0(t3)
    sb      t2, 8(t1)
    addi    t0, t0, 1
    li      t4, 8
    bltu    t0, t4, .Lkw_lb

    mv      a0, sp
    addi    a1, sp, 176
    call    mc_aes128_encrypt_block

    /* t = n_blocks * j + i -> XOR BE into B[4..7] */
    mul     t0, s1, s3
    add     t0, t0, s4
    lbu     t1, 183(sp)
    andi    t2, t0, 0xFF
    xor     t1, t1, t2
    sb      t1, 183(sp)
    lbu     t1, 182(sp)
    srli    t2, t0, 8
    andi    t2, t2, 0xFF
    xor     t1, t1, t2
    sb      t1, 182(sp)

    /* out[0..7] = B[0..7], R[i] = B[8..15] */
    li      t0, 0
.Lkw_sb:
    addi    t1, sp, 176
    add     t1, t1, t0
    lbu     t2, 0(t1)
    add     t3, s2, t0
    sb      t2, 0(t3)
    lbu     t2, 8(t1)
    add     t3, s5, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    li      t4, 8
    bltu    t0, t4, .Lkw_sb

    addi    s4, s4, 1
    bleu    s4, s1, .Lkw_i
    addi    s3, s3, 1
    li      t0, 6
    bltu    s3, t0, .Lkw_j

    addi    a0, s1, 1
    slli    a0, a0, 3

    lw      s5, 212(sp)
    lw      s4, 216(sp)
    lw      s3, 220(sp)
    lw      s2, 224(sp)
    lw      s1, 228(sp)
    lw      s0, 232(sp)
    lw      ra, 236(sp)
    addi    sp, sp, 240
    ret
    .size mc_aes_key_wrap, .-mc_aes_key_wrap

/* ============================================================================
 * u32 mc_aes_key_unwrap(const u8 *kek16, const u8 *cipher, u32 n_blocks, u8 *out)
 *   RFC 3394 AES-128 Key Unwrap. Returns 1 on valid IV, 0 on integrity failure.
 * ============================================================================ */
    .section .text.mc_aes_key_unwrap, "ax", @progbits
    .globl mc_aes_key_unwrap
    .type mc_aes_key_unwrap, @function
mc_aes_key_unwrap:
    /* Stack:
     *   sp+0..175:   rk176
     *   sp+176..191: B[16]
     *   sp+192..199: A[8] */
    addi    sp, sp, -256
    sw      ra, 252(sp)
    sw      s0, 248(sp)
    sw      s1, 244(sp)
    sw      s2, 240(sp)
    sw      s3, 236(sp)
    sw      s4, 232(sp)
    sw      s5, 228(sp)

    mv      s0, a1                          /* cipher */
    mv      s1, a2                          /* n_blocks */
    mv      s2, a3                          /* out */

    mv      a1, sp
    call    mc_aes128_expand_key

    /* A[0..7] = cipher[0..7] */
    li      t0, 0
.Lku_la:
    add     t1, s0, t0
    lbu     t2, 0(t1)
    addi    t1, sp, 192
    add     t1, t1, t0
    sb      t2, 0(t1)
    addi    t0, t0, 1
    li      t3, 8
    bltu    t0, t3, .Lku_la

    /* out[0..8*n-1] = cipher[8..8*n+7] */
    slli    t3, s1, 3
    li      t0, 0
.Lku_cp:
    bgeu    t0, t3, .Lku_rounds
    addi    t1, s0, 8
    add     t1, t1, t0
    lbu     t2, 0(t1)
    add     t1, s2, t0
    sb      t2, 0(t1)
    addi    t0, t0, 1
    j       .Lku_cp

.Lku_rounds:
    li      s3, 5                           /* j = 5..0 */
.Lku_j:
    mv      s4, s1                          /* i = n_blocks..1 */
.Lku_i:
    addi    t0, s4, -1
    slli    s5, t0, 3
    add     s5, s2, s5                      /* &R[i-1] */

    /* B[0..7] = A, B[8..15] = R[i-1] */
    li      t0, 0
.Lku_lb:
    addi    t1, sp, 192
    add     t1, t1, t0
    lbu     t2, 0(t1)
    addi    t3, sp, 176
    add     t3, t3, t0
    sb      t2, 0(t3)
    add     t4, s5, t0
    lbu     t2, 0(t4)
    sb      t2, 8(t3)
    addi    t0, t0, 1
    li      t5, 8
    bltu    t0, t5, .Lku_lb

    /* t = n_blocks * j + i */
    mul     t0, s1, s3
    add     t0, t0, s4
    lbu     t1, 183(sp)
    andi    t2, t0, 0xFF
    xor     t1, t1, t2
    sb      t1, 183(sp)
    lbu     t1, 182(sp)
    srli    t2, t0, 8
    andi    t2, t2, 0xFF
    xor     t1, t1, t2
    sb      t1, 182(sp)

    mv      a0, sp
    addi    a1, sp, 176
    call    mc_aes128_decrypt_block

    /* A = B[0..7], R[i-1] = B[8..15] */
    li      t0, 0
.Lku_sb:
    addi    t1, sp, 176
    add     t1, t1, t0
    lbu     t2, 0(t1)
    addi    t3, sp, 192
    add     t3, t3, t0
    sb      t2, 0(t3)
    lbu     t2, 8(t1)
    add     t3, s5, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    li      t4, 8
    bltu    t0, t4, .Lku_sb

    addi    s4, s4, -1
    bnez    s4, .Lku_i
    addi    s3, s3, -1
    bgez    s3, .Lku_j

    /* Constant-time check A[0..7] == 0xA6 */
    li      t0, 0
    li      t1, 0                           /* diff accumulator */
.Lku_chk:
    addi    t2, sp, 192
    add     t2, t2, t0
    lbu     t3, 0(t2)
    xori    t3, t3, 0xA6
    or      t1, t1, t3
    addi    t0, t0, 1
    li      t4, 8
    bltu    t0, t4, .Lku_chk

    seqz    a0, t1                          /* 1 if diff==0 else 0 */

    lw      s5, 228(sp)
    lw      s4, 232(sp)
    lw      s3, 236(sp)
    lw      s2, 240(sp)
    lw      s1, 244(sp)
    lw      s0, 248(sp)
    lw      ra, 252(sp)
    addi    sp, sp, 256
    ret
    .size mc_aes_key_unwrap, .-mc_aes_key_unwrap

/* ============================================================================
 * Internal: _ccmp_build_nonce(const u8 *hdr24, const u8 *pn6, u8 *b16, u8 flags, u16 val)
 *   Builds 16-byte B_0 or A_i block:
 *     [flags, 0x00, A2[0..5], PN5, PN4, PN3, PN2, PN1, PN0, val_hi, val_lo]
 * ============================================================================ */
    .section .text._ccmp_helpers, "ax", @progbits
    .type _ccmp_build_blk, @function
_ccmp_build_blk:
    /* a0=hdr24 (or hdr26 if QoS FC0&0x80), a1=pn6, a2=b16, a3=flags, a4=val */
    sb      a3, 0(a2)
    /* IEEE 802.11i Nonce Flags: priority = QoS TID (hdr[24] & 0x0F) if FC0 & 0x80 else 0 */
    lbu     t0, 0(a0)
    andi    t0, t0, 0x80
    beqz    t0, 1f
    lbu     t0, 24(a0)
    andi    t0, t0, 0x0F
1:  sb      t0, 1(a2)
    lbu     t0, 10(a0); sb t0, 2(a2)        /* A2[0..5] = hdr24[10..15] */
    lbu     t0, 11(a0); sb t0, 3(a2)
    lbu     t0, 12(a0); sb t0, 4(a2)
    lbu     t0, 13(a0); sb t0, 5(a2)
    lbu     t0, 14(a0); sb t0, 6(a2)
    lbu     t0, 15(a0); sb t0, 7(a2)
    lbu     t0, 5(a1);  sb t0, 8(a2)        /* PN5..PN0 */
    lbu     t0, 4(a1);  sb t0, 9(a2)
    lbu     t0, 3(a1);  sb t0, 10(a2)
    lbu     t0, 2(a1);  sb t0, 11(a2)
    lbu     t0, 1(a1);  sb t0, 12(a2)
    lbu     t0, 0(a1);  sb t0, 13(a2)
    srli    t0, a4, 8
    sb      t0, 14(a2)
    sb      a4, 15(a2)
    ret

/* Internal: _ccmp_cbc_mac(const u8 *rk176, const u8 *hdr24, const u8 *pn6,
 *                         const u8 *pt, u32 pt_len, u8 *out_t8) */
    .type _ccmp_cbc_mac, @function
_ccmp_cbc_mac:
    /* sp+0..15: X[16], sp+16..31: tmp[16] */
    addi    sp, sp, -80
    sw      ra, 76(sp)
    sw      s0, 72(sp)
    sw      s1, 68(sp)
    sw      s2, 64(sp)
    sw      s3, 60(sp)
    sw      s4, 56(sp)
    sw      s5, 52(sp)

    mv      s0, a0                          /* rk176 */
    mv      s1, a1                          /* hdr24 */
    mv      s2, a2                          /* pn6 */
    mv      s3, a3                          /* pt */
    mv      s4, a4                          /* pt_len */
    mv      s5, a5                          /* out_t8 */

    /* B_0: flags=0x59, val=pt_len */
    mv      a0, s1
    mv      a1, s2
    mv      a2, sp
    li      a3, 0x59
    mv      a4, s4
    call    _ccmp_build_blk

    mv      a0, s0
    mv      a1, sp
    call    mc_aes128_encrypt_block

    /* AAD block 1 (22B non-QoS or 24B QoS): [0x00, aad_len, FC0&0x8F, (FC1&0xC7)|0x40, A1(6), A2(6)] */
    sb      zero, 16(sp)
    li      t0, 22
    lbu     t1, 0(s1)
    andi    t1, t1, 0x80
    beqz    t1, 1f
    li      t0, 24
1:  sb      t0, 17(sp)
    lbu     t0, 0(s1)
    andi    t0, t0, 0x8F
    sb      t0, 18(sp)
    lbu     t0, 1(s1)
    andi    t0, t0, 0xC7
    ori     t0, t0, 0x40
    sb      t0, 19(sp)
    li      t0, 0
.Lcm_a12:
    addi    t1, s1, 4
    add     t1, t1, t0
    lbu     t2, 0(t1)
    addi    t3, sp, 20
    add     t3, t3, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    li      t4, 12
    bltu    t0, t4, .Lcm_a12

    /* X ^= tmp, AES(X) */
    li      t0, 0
.Lcm_x1:
    add     t1, sp, t0
    lbu     t2, 0(t1)
    lbu     t3, 16(t1)
    xor     t2, t2, t3
    sb      t2, 0(t1)
    addi    t0, t0, 1
    li      t4, 16
    bltu    t0, t4, .Lcm_x1
    mv      a0, s0
    mv      a1, sp
    call    mc_aes128_encrypt_block

    /* AAD block 2: [A3(6), SC0&0x0F, 0x00*9] */
    li      t0, 0
.Lcm_a3:
    addi    t1, s1, 16
    add     t1, t1, t0
    lbu     t2, 0(t1)
    addi    t3, sp, 16
    add     t3, t3, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    li      t4, 6
    bltu    t0, t4, .Lcm_a3
    lbu     t0, 22(s1)
    andi    t0, t0, 0x0F
    sb      t0, 22(sp)
    li      t0, 7
.Lcm_az:
    addi    t1, sp, 16
    add     t1, t1, t0
    sb      zero, 0(t1)
    addi    t0, t0, 1
    li      t4, 16
    bltu    t0, t4, .Lcm_az
    /* If QoS Data (FC0 & 0x80), AAD[22] (sp+24) = QoS Control[0] & 0x0F */
    lbu     t0, 0(s1)
    andi    t0, t0, 0x80
    beqz    t0, 1f
    lbu     t0, 24(s1)
    andi    t0, t0, 0x0F
    sb      t0, 24(sp)
1:

    li      t0, 0
.Lcm_x2:
    add     t1, sp, t0
    lbu     t2, 0(t1)
    lbu     t3, 16(t1)
    xor     t2, t2, t3
    sb      t2, 0(t1)
    addi    t0, t0, 1
    li      t4, 16
    bltu    t0, t4, .Lcm_x2
    mv      a0, s0
    mv      a1, sp
    call    mc_aes128_encrypt_block

    /* Plaintext blocks */
.Lcm_pt:
    beqz    s4, .Lcm_done
    li      t0, 0
.Lcm_px:
    li      t1, 16
    bgeu    t0, t1, .Lcm_penc
    beqz    s4, .Lcm_penc
    lbu     t2, 0(s3)
    add     t3, sp, t0
    lbu     t4, 0(t3)
    xor     t4, t4, t2
    sb      t4, 0(t3)
    addi    s3, s3, 1
    addi    s4, s4, -1
    addi    t0, t0, 1
    j       .Lcm_px
.Lcm_penc:
    mv      a0, s0
    mv      a1, sp
    call    mc_aes128_encrypt_block
    j       .Lcm_pt

.Lcm_done:
    li      t0, 0
.Lcm_out:
    add     t1, sp, t0
    lbu     t2, 0(t1)
    add     t3, s5, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    li      t4, 8
    bltu    t0, t4, .Lcm_out

    lw      s5, 52(sp)
    lw      s4, 56(sp)
    lw      s3, 60(sp)
    lw      s2, 64(sp)
    lw      s1, 68(sp)
    lw      s0, 72(sp)
    lw      ra, 76(sp)
    addi    sp, sp, 80
    ret

/* Internal: _ccmp_ctr(const u8 *rk176, const u8 *hdr24, const u8 *pn6,
 *                     const u8 *src, u8 *dst, u32 len, u8 *s0_out8) */
    .type _ccmp_ctr, @function
_ccmp_ctr:
    addi    sp, sp, -80
    sw      ra, 76(sp)
    sw      s0, 72(sp)
    sw      s1, 68(sp)
    sw      s2, 64(sp)
    sw      s3, 60(sp)
    sw      s4, 56(sp)
    sw      s5, 52(sp)
    sw      s6, 48(sp)
    sw      s7, 44(sp)

    mv      s0, a0                          /* rk176 */
    mv      s1, a1                          /* hdr24 */
    mv      s2, a2                          /* pn6 */
    mv      s3, a3                          /* src */
    mv      s4, a4                          /* dst */
    mv      s5, a5                          /* len */
    mv      s6, a6                          /* s0_out8 */

    /* S_0 for MIC masking (counter = 0) */
    mv      a0, s1
    mv      a1, s2
    mv      a2, sp
    li      a3, 0x01
    li      a4, 0
    call    _ccmp_build_blk
    mv      a0, s0
    mv      a1, sp
    call    mc_aes128_encrypt_block
    li      t0, 0
.Lct_s0:
    add     t1, sp, t0
    lbu     t2, 0(t1)
    add     t3, s6, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    li      t4, 8
    bltu    t0, t4, .Lct_s0

    li      s7, 1                           /* counter = 1.. */
.Lct_loop:
    beqz    s5, .Lct_done
    mv      a0, s1
    mv      a1, s2
    mv      a2, sp
    li      a3, 0x01
    mv      a4, s7
    call    _ccmp_build_blk
    mv      a0, s0
    mv      a1, sp
    call    mc_aes128_encrypt_block

    li      t0, 0
.Lct_xor:
    li      t1, 16
    bgeu    t0, t1, .Lct_next
    beqz    s5, .Lct_done
    lbu     t2, 0(s3)
    add     t3, sp, t0
    lbu     t4, 0(t3)
    xor     t2, t2, t4
    sb      t2, 0(s4)
    addi    s3, s3, 1
    addi    s4, s4, 1
    addi    s5, s5, -1
    addi    t0, t0, 1
    j       .Lct_xor
.Lct_next:
    addi    s7, s7, 1
    j       .Lct_loop

.Lct_done:
    lw      s7, 44(sp)
    lw      s6, 48(sp)
    lw      s5, 52(sp)
    lw      s4, 56(sp)
    lw      s3, 60(sp)
    lw      s2, 64(sp)
    lw      s1, 68(sp)
    lw      s0, 72(sp)
    lw      ra, 76(sp)
    addi    sp, sp, 80
    ret

/* ============================================================================
 * u32 mc_ccmp_encrypt(const u8 *tk16, const u8 *hdr24, const u8 *pn6,
 *                     const u8 *pt, u32 pt_len, u8 *out)
 *   Outputs: ccmp_hdr(8) || ciphertext(pt_len) || mic(8). Returns pt_len + 16.
 * ============================================================================ */
    .section .text.mc_ccmp_encrypt, "ax", @progbits
    .globl mc_ccmp_encrypt
    .type mc_ccmp_encrypt, @function
mc_ccmp_encrypt:
    /* sp+0..175: rk176, sp+176..183: T8, sp+184..191: S0 */
    addi    sp, sp, -240
    sw      ra, 236(sp)
    sw      s0, 232(sp)
    sw      s1, 228(sp)
    sw      s2, 224(sp)
    sw      s3, 220(sp)
    sw      s4, 216(sp)

    mv      s0, a1                          /* hdr24 */
    mv      s1, a2                          /* pn6 */
    mv      s2, a3                          /* pt */
    mv      s3, a4                          /* pt_len */
    mv      s4, a5                          /* out */

    mv      a1, sp
    call    mc_aes128_expand_key

    /* Write 8-byte CCMP header: [PN0, PN1, 0, 0x20, PN2, PN3, PN4, PN5] */
    lbu     t0, 0(s1); sb t0, 0(s4)
    lbu     t0, 1(s1); sb t0, 1(s4)
    sb      zero, 2(s4)
    li      t0, 0x20;  sb t0, 3(s4)
    lbu     t0, 2(s1); sb t0, 4(s4)
    lbu     t0, 3(s1); sb t0, 5(s4)
    lbu     t0, 4(s1); sb t0, 6(s4)
    lbu     t0, 5(s1); sb t0, 7(s4)

    /* CBC-MAC -> T8 at sp+176 */
    mv      a0, sp
    mv      a1, s0
    mv      a2, s1
    mv      a3, s2
    mv      a4, s3
    addi    a5, sp, 176
    call    _ccmp_cbc_mac

    /* CTR encrypt pt -> out+8, S0 -> sp+184 */
    mv      a0, sp
    mv      a1, s0
    mv      a2, s1
    mv      a3, s2
    addi    a4, s4, 8
    mv      a5, s3
    addi    a6, sp, 184
    call    _ccmp_ctr

    /* MIC = T8 ^ S0 -> out + 8 + pt_len */
    addi    t4, s4, 8
    add     t4, t4, s3
    li      t0, 0
.Lce_mic:
    addi    t1, sp, 176
    add     t1, t1, t0
    lbu     t2, 0(t1)
    lbu     t3, 8(t1)
    xor     t2, t2, t3
    add     t5, t4, t0
    sb      t2, 0(t5)
    addi    t0, t0, 1
    li      t1, 8
    bltu    t0, t1, .Lce_mic

    addi    a0, s3, 16

    lw      s4, 216(sp)
    lw      s3, 220(sp)
    lw      s2, 224(sp)
    lw      s1, 228(sp)
    lw      s0, 232(sp)
    lw      ra, 236(sp)
    addi    sp, sp, 240
    ret
    .size mc_ccmp_encrypt, .-mc_ccmp_encrypt

/* ============================================================================
 * i32 mc_ccmp_decrypt(const u8 *tk16, const u8 *hdr24, const u8 *in,
 *                     u32 in_len, u8 *out_pt)
 *   Returns decrypted length (in_len - 16) on valid MIC, or -1 on error.
 * ============================================================================ */
    .section .text.mc_ccmp_decrypt, "ax", @progbits
    .globl mc_ccmp_decrypt
    .type mc_ccmp_decrypt, @function
mc_ccmp_decrypt:
    /* sp+0..175: rk176, sp+176..183: T8, sp+184..191: S0, sp+192..197: pn6 */
    addi    sp, sp, -240
    sw      ra, 236(sp)
    sw      s0, 232(sp)
    sw      s1, 228(sp)
    sw      s2, 224(sp)
    sw      s3, 220(sp)
    sw      s4, 216(sp)

    li      t0, 16
    bltu    a3, t0, .Lcd_fail

    mv      s0, a1                          /* hdr24 */
    mv      s1, a2                          /* in */
    addi    s2, a3, -16                     /* pt_len */
    mv      s3, a4                          /* out_pt */

    mv      a1, sp
    call    mc_aes128_expand_key

    /* Extract pn6 from CCMP header in[0..7] */
    lbu     t0, 0(s1); sb t0, 192(sp)
    lbu     t0, 1(s1); sb t0, 193(sp)
    lbu     t0, 4(s1); sb t0, 194(sp)
    lbu     t0, 5(s1); sb t0, 195(sp)
    lbu     t0, 6(s1); sb t0, 196(sp)
    lbu     t0, 7(s1); sb t0, 197(sp)

    /* CTR decrypt in+8 -> out_pt, S0 -> sp+184 */
    mv      a0, sp
    mv      a1, s0
    addi    a2, sp, 192
    addi    a3, s1, 8
    mv      a4, s3
    mv      a5, s2
    addi    a6, sp, 184
    call    _ccmp_ctr

    /* CBC-MAC on decrypted plaintext -> T8 at sp+176 */
    mv      a0, sp
    mv      a1, s0
    addi    a2, sp, 192
    mv      a3, s3
    mv      a4, s2
    addi    a5, sp, 176
    call    _ccmp_cbc_mac

    /* Constant-time compare (T8 ^ S0) vs in[8 + pt_len .. +7] */
    addi    t4, s1, 8
    add     t4, t4, s2
    li      t0, 0
    li      t5, 0
.Lcd_chk:
    addi    t1, sp, 176
    add     t1, t1, t0
    lbu     t2, 0(t1)
    lbu     t3, 8(t1)
    xor     t2, t2, t3
    add     t6, t4, t0
    lbu     t6, 0(t6)
    xor     t2, t2, t6
    or      t5, t5, t2
    addi    t0, t0, 1
    li      t1, 8
    bltu    t0, t1, .Lcd_chk

    bnez    t5, .Lcd_fail
    mv      a0, s2
    j       .Lcd_ret

.Lcd_fail:
    li      a0, -1
.Lcd_ret:
    lw      s4, 216(sp)
    lw      s3, 220(sp)
    lw      s2, 224(sp)
    lw      s1, 228(sp)
    lw      s0, 232(sp)
    lw      ra, 236(sp)
    addi    sp, sp, 240
    ret
    .size mc_ccmp_decrypt, .-mc_ccmp_decrypt
