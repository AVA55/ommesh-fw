/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * Lightweight WPA2-PSK Crypto Primitives (~1.5 KB):
 *   - FIPS 180-4 SHA-1 (streaming + one-shot)
 *   - RFC 2104 HMAC-SHA1
 *   - RFC 2898 PBKDF2-HMAC-SHA1 (WPA2-PSK PMK derivation)
 *   - IEEE 802.11i PRF-384/512 (WPA2 PTK derivation)
 *   - RFC 3394 AES-128 Key Wrap & Unwrap (reuses mc_aes128_*)
 *   - IEEE 802.11i AES-128-CCMP Encrypt & Decrypt (reuses mc_aes128_*)
 *
 * Compatible with BOTH qemu-xtensa-static (-cpu dc232b) AND ESP32-S3 silicon.
 * ZERO muluh/mulsh/quou/remu instructions!
 * ============================================================================ */

    .section .rodata.wpa2_crypto, "a", @progbits
    .align 4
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
 *   a2 = state, a3 = block
 * ============================================================================ */
    .section .text._sha1_transform, "ax", @progbits
    .align 4
    .literal_position
    .type _sha1_transform, @function
_sha1_transform:
    entry   sp, 112                         /* sp+0..63=W[16], sp+64=state */
    s32i    a2, sp, 64

    /* Load 16 big-endian words into W[0..15] */
    movi    a4, 0
.Ls1_loadw:
    slli    a5, a4, 2
    add     a6, a3, a5
    l8ui    a7, a6, 0
    l8ui    a8, a6, 1
    l8ui    a9, a6, 2
    l8ui    a10, a6, 3
    slli    a7, a7, 24
    slli    a8, a8, 16
    slli    a9, a9, 8
    or      a7, a7, a8
    or      a7, a7, a9
    or      a7, a7, a10
    add     a6, sp, a5
    s32i    a7, a6, 0
    addi    a4, a4, 1
    bltui   a4, 16, .Ls1_loadw

    /* Working vars: a4=A, a5=B, a6=C, a7=D, a8=E, a9=t, a10=k_tbl */
    l32i    a4, a2, 0
    l32i    a5, a2, 4
    l32i    a6, a2, 8
    l32i    a7, a2, 12
    l32i    a8, a2, 16
    movi    a10, .Lwpa2_sha1_k
    movi    a9, 0

.Ls1_round:
    extui   a11, a9, 0, 4                   /* idx = t & 15 */
    bltui   a9, 16, .Ls1_have_w
    addi    a12, a9, -3
    extui   a12, a12, 0, 4
    slli    a12, a12, 2
    add     a12, sp, a12
    l32i    a13, a12, 0

    addi    a12, a9, -8
    extui   a12, a12, 0, 4
    slli    a12, a12, 2
    add     a12, sp, a12
    l32i    a14, a12, 0
    xor     a13, a13, a14

    addi    a12, a9, -14
    extui   a12, a12, 0, 4
    slli    a12, a12, 2
    add     a12, sp, a12
    l32i    a14, a12, 0
    xor     a13, a13, a14

    slli    a12, a11, 2
    add     a12, sp, a12
    l32i    a14, a12, 0
    xor     a13, a13, a14

    slli    a14, a13, 1
    srli    a15, a13, 31
    or      a11, a14, a15                   /* a11 = W[t] */
    s32i    a11, a12, 0
    j       .Ls1_f
.Ls1_have_w:
    slli    a12, a11, 2
    add     a12, sp, a12
    l32i    a11, a12, 0

.Ls1_f:
    movi    a12, 20
    bltu    a9, a12, .Ls1_f0
    movi    a12, 40
    bltu    a9, a12, .Ls1_f1
    movi    a12, 60
    bltu    a9, a12, .Ls1_f2
    xor     a12, a5, a6
    xor     a12, a12, a7
    l32i    a13, a10, 12
    j       .Ls1_step
.Ls1_f0:
    xor     a12, a6, a7
    and     a12, a12, a5
    xor     a12, a12, a7
    l32i    a13, a10, 0
    j       .Ls1_step
.Ls1_f1:
    xor     a12, a5, a6
    xor     a12, a12, a7
    l32i    a13, a10, 4
    j       .Ls1_step
.Ls1_f2:
    and     a14, a5, a6
    or      a15, a5, a6
    and     a15, a15, a7
    or      a12, a14, a15
    l32i    a13, a10, 8

.Ls1_step:
    slli    a14, a4, 5
    srli    a15, a4, 27
    or      a14, a14, a15                   /* rotl5(A) */
    add     a14, a14, a12
    add     a14, a14, a8
    add     a14, a14, a13
    add     a14, a14, a11                   /* temp */

    mov     a8, a7                          /* E = D */
    mov     a7, a6                          /* D = C */
    slli    a12, a5, 30
    srli    a13, a5, 2
    or      a6, a12, a13                    /* C = rotl30(B) */
    mov     a5, a4                          /* B = A */
    mov     a4, a14                         /* A = temp */

    addi    a9, a9, 1
    movi    a12, 80
    bltu    a9, a12, .Ls1_round

    l32i    a2, sp, 64
    l32i    a3, a2, 0;  add a3, a3, a4; s32i a3, a2, 0
    l32i    a3, a2, 4;  add a3, a3, a5; s32i a3, a2, 4
    l32i    a3, a2, 8;  add a3, a3, a6; s32i a3, a2, 8
    l32i    a3, a2, 12; add a3, a3, a7; s32i a3, a2, 12
    l32i    a3, a2, 16; add a3, a3, a8; s32i a3, a2, 16

    retw.n
    .size _sha1_transform, .-_sha1_transform

/* ============================================================================
 * Internal SHA-1 Streaming Context (96 bytes)
 * ============================================================================ */
    .section .text._sha1_stream, "ax", @progbits
    .align 4
    .literal_position
    .type _sha1_init, @function
_sha1_init:
    entry   sp, 16
    movi    a3, .Lwpa2_sha1_iv
    l32i    a4, a3, 0;  s32i a4, a2, 0
    l32i    a4, a3, 4;  s32i a4, a2, 4
    l32i    a4, a3, 8;  s32i a4, a2, 8
    l32i    a4, a3, 12; s32i a4, a2, 12
    l32i    a4, a3, 16; s32i a4, a2, 16
    movi    a4, 0
    s32i    a4, a2, 20
    s32i    a4, a2, 24
    retw.n

    .align 4
    .type _sha1_update, @function
_sha1_update:
    entry   sp, 32
    /* a2=ctx, a3=data, a4=len */
    l32i    a5, a2, 20
    add     a5, a5, a4
    s32i    a5, a2, 20

.Ls1u_loop:
    beqz    a4, .Ls1u_done
    l32i    a5, a2, 24                      /* buf_len */
    addi    a6, a2, 28
    add     a6, a6, a5
    l8ui    a7, a3, 0
    s8i     a7, a6, 0
    addi    a3, a3, 1
    addi    a4, a4, -1
    addi    a5, a5, 1
    s32i    a5, a2, 24
    bnei    a5, 64, .Ls1u_loop
    mov     a10, a2
    addi    a11, a2, 28
    call8   _sha1_transform
    movi    a5, 0
    s32i    a5, a2, 24
    j       .Ls1u_loop
.Ls1u_done:
    retw.n

    .align 4
    .type _sha1_final, @function
_sha1_final:
    entry   sp, 32
    /* a2=ctx, a3=out20 */
    l32i    a4, a2, 24                      /* buf_len */
    addi    a5, a2, 28
    add     a6, a5, a4
    movi    a7, 0x80
    s8i     a7, a6, 0
    addi    a4, a4, 1

    movi    a7, 56
    bgeu    a7, a4, .Ls1f_padzero
.Ls1f_z64:
    bgeui   a4, 64, .Ls1f_x1
    add     a6, a5, a4
    movi    a7, 0
    s8i     a7, a6, 0
    addi    a4, a4, 1
    j       .Ls1f_z64
.Ls1f_x1:
    mov     a10, a2
    addi    a11, a2, 28
    call8   _sha1_transform
    movi    a4, 0
    addi    a5, a2, 28

.Ls1f_padzero:
    movi    a7, 56
    bgeu    a4, a7, .Ls1f_len
    add     a6, a5, a4
    movi    a7, 0
    s8i     a7, a6, 0
    addi    a4, a4, 1
    j       .Ls1f_padzero

.Ls1f_len:
    l32i    a4, a2, 20
    srli    a6, a4, 29                      /* hi */
    slli    a7, a4, 3                       /* lo */
    srli    a8, a6, 24; s8i a8, a5, 56
    srli    a8, a6, 16; s8i a8, a5, 57
    srli    a8, a6, 8;  s8i a8, a5, 58
    s8i     a6, a5, 59
    srli    a8, a7, 24; s8i a8, a5, 60
    srli    a8, a7, 16; s8i a8, a5, 61
    srli    a8, a7, 8;  s8i a8, a5, 62
    s8i     a7, a5, 63

    mov     a10, a2
    addi    a11, a2, 28
    call8   _sha1_transform

    movi    a4, 0
.Ls1f_out:
    slli    a5, a4, 2
    add     a6, a2, a5
    l32i    a7, a6, 0
    add     a6, a3, a5
    srli    a8, a7, 24; s8i a8, a6, 0
    srli    a8, a7, 16; s8i a8, a6, 1
    srli    a8, a7, 8;  s8i a8, a6, 2
    s8i     a7, a6, 3
    addi    a4, a4, 1
    bltui   a4, 5, .Ls1f_out
    retw.n

/* ============================================================================
 * void mc_sha1(const u8 *data, u32 len, u8 *out20)
 * ============================================================================ */
    .section .text.mc_sha1, "ax", @progbits
    .align 4
    .globl mc_sha1
    .type mc_sha1, @function
mc_sha1:
    entry   sp, 144                         /* sp+0..95=ctx (+48 save area) */
    mov     a10, sp
    call8   _sha1_init
    mov     a10, sp
    mov     a11, a2
    mov     a12, a3
    call8   _sha1_update
    mov     a10, sp
    mov     a11, a4
    call8   _sha1_final
    retw.n
    .size mc_sha1, .-mc_sha1

/* ============================================================================
 * void mc_hmac_sha1(const u8 *key, u32 key_len, const u8 *msg, u32 msg_len, u8 *out20)
 * ============================================================================ */
    .section .text.mc_hmac_sha1, "ax", @progbits
    .align 4
    .globl mc_hmac_sha1
    .type mc_hmac_sha1, @function
mc_hmac_sha1:
    /* sp+0..95=ctx, sp+96..159=kpad, sp+160..179=inner (+44 save area) */
    entry   sp, 224
    /* Zero kpad[64] */
    addi    a7, sp, 96
    movi    a8, 64
    movi    a9, 0
.Lhm_zk:
    s8i     a9, a7, 0
    addi    a7, a7, 1
    addi    a8, a8, -1
    bnez    a8, .Lhm_zk

    movi    a7, 64
    bgeu    a7, a3, .Lhm_cpk
    mov     a10, a2
    mov     a11, a3
    addi    a12, sp, 96
    call8   mc_sha1
    j       .Lhm_ipad
.Lhm_cpk:
    movi    a7, 0
.Lhm_cpkl:
    bgeu    a7, a3, .Lhm_ipad
    add     a8, a2, a7
    l8ui    a9, a8, 0
    addi    a8, sp, 96
    add     a8, a8, a7
    s8i     a9, a8, 0
    addi    a7, a7, 1
    j       .Lhm_cpkl

.Lhm_ipad:
    addi    a7, sp, 96
    movi    a8, 64
    movi    a9, 0x36
.Lhm_x36:
    l8ui    a10, a7, 0
    xor     a10, a10, a9
    s8i     a10, a7, 0
    addi    a7, a7, 1
    addi    a8, a8, -1
    bnez    a8, .Lhm_x36

    mov     a10, sp
    call8   _sha1_init
    mov     a10, sp
    addi    a11, sp, 96
    movi    a12, 64
    call8   _sha1_update
    mov     a10, sp
    mov     a11, a4
    mov     a12, a5
    call8   _sha1_update
    mov     a10, sp
    addi    a11, sp, 160
    call8   _sha1_final

    addi    a7, sp, 96
    movi    a8, 64
    movi    a9, 0x6A
.Lhm_x6a:
    l8ui    a10, a7, 0
    xor     a10, a10, a9
    s8i     a10, a7, 0
    addi    a7, a7, 1
    addi    a8, a8, -1
    bnez    a8, .Lhm_x6a

    mov     a10, sp
    call8   _sha1_init
    mov     a10, sp
    addi    a11, sp, 96
    movi    a12, 64
    call8   _sha1_update
    mov     a10, sp
    addi    a11, sp, 160
    movi    a12, 20
    call8   _sha1_update
    mov     a10, sp
    mov     a11, a6
    call8   _sha1_final

    retw.n
    .size mc_hmac_sha1, .-mc_hmac_sha1

/* ============================================================================
 * void mc_pbkdf2_sha1(const u8 *pass, u32 pass_len, const u8 *salt,
 *                     u32 salt_len, u32 iter, u8 *out32)
 *   a2=pass, a3=pass_len, a4=salt, a5=salt_len, a6=iter, a7=out32
 * ============================================================================ */
    .section .text.mc_pbkdf2_sha1, "ax", @progbits
    .align 4
    .globl mc_pbkdf2_sha1
    .type mc_pbkdf2_sha1, @function
mc_pbkdf2_sha1:
    /* sp+0..63=salt_blk, +64..83=U, +84..103=T, +104=blk, +108=c (+48 save area) */
    entry   sp, 160
    movi    a8, 60
    bgeu    a8, a5, .Lpb_sc
    mov     a5, a8
.Lpb_sc:
    movi    a8, 0
.Lpb_cps:
    bgeu    a8, a5, .Lpb_b1
    add     a9, a4, a8
    l8ui    a10, a9, 0
    add     a9, sp, a8
    s8i     a10, a9, 0
    addi    a8, a8, 1
    j       .Lpb_cps

.Lpb_b1:
    movi    a8, 1
    s32i    a8, sp, 104                     /* blk = 1 */
.Lpb_blk:
    l32i    a8, sp, 104
    add     a9, sp, a5
    movi    a10, 0
    s8i     a10, a9, 0
    s8i     a10, a9, 1
    s8i     a10, a9, 2
    s8i     a8, a9, 3

    mov     a10, a2
    mov     a11, a3
    mov     a12, sp
    addi    a13, a5, 4
    addi    a14, sp, 64
    call8   mc_hmac_sha1

    /* T = U */
    movi    a8, 0
.Lpb_ti:
    addi    a9, sp, 64
    add     a9, a9, a8
    l8ui    a10, a9, 0
    s8i     a10, a9, 20                     /* sp+84+a8 */
    addi    a8, a8, 1
    movi    a11, 20
    bltu    a8, a11, .Lpb_ti

    movi    a8, 1
    s32i    a8, sp, 108                     /* c = 1 */
.Lpb_iter:
    l32i    a8, sp, 108
    bgeu    a8, a6, .Lpb_store
    mov     a10, a2
    mov     a11, a3
    addi    a12, sp, 64
    movi    a13, 20
    addi    a14, sp, 64
    call8   mc_hmac_sha1

    movi    a8, 0
.Lpb_xor:
    addi    a9, sp, 64
    add     a9, a9, a8
    l8ui    a10, a9, 0
    l8ui    a11, a9, 20
    xor     a11, a11, a10
    s8i     a11, a9, 20
    addi    a8, a8, 1
    movi    a12, 20
    bltu    a8, a12, .Lpb_xor

    l32i    a8, sp, 108
    addi    a8, a8, 1
    s32i    a8, sp, 108
    j       .Lpb_iter

.Lpb_store:
    l32i    a8, sp, 104
    bnei    a8, 1, .Lpb_st2
    movi    a8, 0
.Lpb_st1l:
    addi    a9, sp, 84
    add     a9, a9, a8
    l8ui    a10, a9, 0
    add     a9, a7, a8
    s8i     a10, a9, 0
    addi    a8, a8, 1
    movi    a11, 20
    bltu    a8, a11, .Lpb_st1l
    movi    a8, 2
    s32i    a8, sp, 104
    j       .Lpb_blk
.Lpb_st2:
    movi    a8, 0
.Lpb_st2l:
    addi    a9, sp, 84
    add     a9, a9, a8
    l8ui    a10, a9, 0
    addi    a9, a7, 20
    add     a9, a9, a8
    s8i     a10, a9, 0
    addi    a8, a8, 1
    bltui   a8, 12, .Lpb_st2l
    retw.n
    .size mc_pbkdf2_sha1, .-mc_pbkdf2_sha1

/* ============================================================================
 * void mc_wpa2_prf512(const u8 *pmk32, const u8 *data, u32 data_len,
 *                     u8 *out, u32 out_len)
 * ============================================================================ */
    .section .text.mc_wpa2_prf512, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wpa2_prf512
    .type mc_wpa2_prf512, @function
mc_wpa2_prf512:
    /* sp+0..127=msg, +128..147=dig (+44 save area) */
    entry   sp, 192
    movi    a7, 96
    bgeu    a7, a4, .Lprf_cl
    mov     a4, a7
.Lprf_cl:
    movi    a7, .Lwpa2_prf_label
    movi    a8, 0
.Lprf_lbl:
    add     a9, a7, a8
    l8ui    a10, a9, 0
    add     a9, sp, a8
    s8i     a10, a9, 0
    addi    a8, a8, 1
    movi    a11, 23
    bltu    a8, a11, .Lprf_lbl

    movi    a8, 0
.Lprf_dat:
    bgeu    a8, a4, .Lprf_go
    add     a9, a3, a8
    l8ui    a10, a9, 0
    addi    a9, sp, 23
    add     a9, a9, a8
    s8i     a10, a9, 0
    addi    a8, a8, 1
    j       .Lprf_dat

.Lprf_go:
    movi    a7, 0                           /* written (callee-saved) */
    movi    a8, 0                           /* i stored at sp+148 across call8! */
    s32i    a8, sp, 148
.Lprf_loop:
    bgeu    a7, a6, .Lprf_done
    l32i    a8, sp, 148
    addi    a9, a4, 23
    add     a9, sp, a9
    s8i     a8, a9, 0

    mov     a10, a2
    movi    a11, 32
    mov     a12, sp
    addi    a13, a4, 24
    addi    a14, sp, 128
    call8   mc_hmac_sha1

    movi    a9, 0
.Lprf_cp:
    movi    a12, 20
    bgeu    a9, a12, .Lprf_nx
    bgeu    a7, a6, .Lprf_done
    addi    a10, sp, 128
    add     a10, a10, a9
    l8ui    a11, a10, 0
    add     a10, a5, a7
    s8i     a11, a10, 0
    addi    a9, a9, 1
    addi    a7, a7, 1
    j       .Lprf_cp
.Lprf_nx:
    l32i    a8, sp, 148
    addi    a8, a8, 1
    s32i    a8, sp, 148
    j       .Lprf_loop
.Lprf_done:
    retw.n
    .size mc_wpa2_prf512, .-mc_wpa2_prf512

/* ============================================================================
 * u32 mc_aes_key_wrap(const u8 *kek16, const u8 *plain, u32 n_blocks, u8 *out)
 * ============================================================================ */
    .section .text.mc_aes_key_wrap, "ax", @progbits
    .align 4
    .globl mc_aes_key_wrap
    .type mc_aes_key_wrap, @function
mc_aes_key_wrap:
    /* sp+0..175=rk, +176..191=B, +192=j, +196=i, +200=t (+36 save area) */
    entry   sp, 240
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_expand_key

    movi    a6, 0
    movi    a7, 0xA6
.Lkw_iv:
    add     a8, a5, a6
    s8i     a7, a8, 0
    addi    a6, a6, 1
    bltui   a6, 8, .Lkw_iv

    slli    a7, a4, 3
    movi    a6, 0
.Lkw_cp:
    bgeu    a6, a7, .Lkw_go
    add     a8, a3, a6
    l8ui    a9, a8, 0
    addi    a8, a5, 8
    add     a8, a8, a6
    s8i     a9, a8, 0
    addi    a6, a6, 1
    j       .Lkw_cp

.Lkw_go:
    movi    a6, 0
    s32i    a6, sp, 192                     /* j = 0 */
    s32i    a6, sp, 200                     /* t = 0 */
.Lkw_j:
    movi    a6, 1
    s32i    a6, sp, 196                     /* i = 1 */
.Lkw_i:
    l32i    a6, sp, 200
    addi    a6, a6, 1
    s32i    a6, sp, 200                     /* ++t */
    l32i    a6, sp, 196
    slli    a6, a6, 3
    add     a6, a5, a6                      /* &R[i] */

    movi    a7, 0
.Lkw_lb:
    add     a8, a5, a7
    l8ui    a9, a8, 0
    addi    a8, sp, 176
    add     a8, a8, a7
    s8i     a9, a8, 0
    add     a9, a6, a7
    l8ui    a9, a9, 0
    s8i     a9, a8, 8
    addi    a7, a7, 1
    bltui   a7, 8, .Lkw_lb

    mov     a10, sp
    addi    a11, sp, 176
    call8   mc_aes128_encrypt_block

    l32i    a7, sp, 200
    l8ui    a8, sp, 183
    extui   a9, a7, 0, 8
    xor     a8, a8, a9
    s8i     a8, sp, 183
    l8ui    a8, sp, 182
    extui   a9, a7, 8, 8
    xor     a8, a8, a9
    s8i     a8, sp, 182

    movi    a7, 0
.Lkw_sb:
    addi    a8, sp, 176
    add     a8, a8, a7
    l8ui    a9, a8, 0
    add     a10, a5, a7
    s8i     a9, a10, 0
    l8ui    a9, a8, 8
    add     a10, a6, a7
    s8i     a9, a10, 0
    addi    a7, a7, 1
    bltui   a7, 8, .Lkw_sb

    l32i    a6, sp, 196
    addi    a6, a6, 1
    s32i    a6, sp, 196
    bgeu    a4, a6, .Lkw_i
    l32i    a6, sp, 192
    addi    a6, a6, 1
    s32i    a6, sp, 192
    bltui   a6, 6, .Lkw_j

    addi    a2, a4, 1
    slli    a2, a2, 3
    retw.n
    .size mc_aes_key_wrap, .-mc_aes_key_wrap

/* ============================================================================
 * u32 mc_aes_key_unwrap(const u8 *kek16, const u8 *cipher, u32 n_blocks, u8 *out)
 * ============================================================================ */
    .section .text.mc_aes_key_unwrap, "ax", @progbits
    .align 4
    .globl mc_aes_key_unwrap
    .type mc_aes_key_unwrap, @function
mc_aes_key_unwrap:
    /* sp+0..175=rk, +176..191=B, +192..199=A, +200=j, +204=i, +208=t (+44 save area) */
    entry   sp, 256
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_expand_key

    movi    a6, 0
.Lku_la:
    add     a7, a3, a6
    l8ui    a8, a7, 0
    addi    a7, sp, 192
    add     a7, a7, a6
    s8i     a8, a7, 0
    addi    a6, a6, 1
    bltui   a6, 8, .Lku_la

    slli    a7, a4, 3
    movi    a6, 0
.Lku_cp:
    bgeu    a6, a7, .Lku_go
    addi    a8, a3, 8
    add     a8, a8, a6
    l8ui    a9, a8, 0
    add     a8, a5, a6
    s8i     a9, a8, 0
    addi    a6, a6, 1
    j       .Lku_cp

.Lku_go:
    /* t = 6 * n_blocks */
    addx2   a6, a4, a4                      /* 3 * n */
    slli    a6, a6, 1                       /* 6 * n */
    s32i    a6, sp, 208
    movi    a6, 6
    s32i    a6, sp, 200
.Lku_j:
    s32i    a4, sp, 204                     /* i = n_blocks */
.Lku_i:
    l32i    a6, sp, 204
    addi    a6, a6, -1
    slli    a6, a6, 3
    add     a6, a5, a6                      /* &R[i-1] */

    movi    a7, 0
.Lku_lb:
    addi    a8, sp, 192
    add     a8, a8, a7
    l8ui    a9, a8, 0
    addi    a8, sp, 176
    add     a8, a8, a7
    s8i     a9, a8, 0
    add     a9, a6, a7
    l8ui    a9, a9, 0
    s8i     a9, a8, 8
    addi    a7, a7, 1
    bltui   a7, 8, .Lku_lb

    l32i    a7, sp, 208
    l8ui    a8, sp, 183
    extui   a9, a7, 0, 8
    xor     a8, a8, a9
    s8i     a8, sp, 183
    l8ui    a8, sp, 182
    extui   a9, a7, 8, 8
    xor     a8, a8, a9
    s8i     a8, sp, 182
    addi    a7, a7, -1
    s32i    a7, sp, 208

    mov     a10, sp
    addi    a11, sp, 176
    call8   mc_aes128_decrypt_block

    movi    a7, 0
.Lku_sb:
    addi    a8, sp, 176
    add     a8, a8, a7
    l8ui    a9, a8, 0
    addi    a10, sp, 192
    add     a10, a10, a7
    s8i     a9, a10, 0
    l8ui    a9, a8, 8
    add     a10, a6, a7
    s8i     a9, a10, 0
    addi    a7, a7, 1
    bltui   a7, 8, .Lku_sb

    l32i    a6, sp, 204
    addi    a6, a6, -1
    s32i    a6, sp, 204
    bnez    a6, .Lku_i
    l32i    a6, sp, 200
    addi    a6, a6, -1
    s32i    a6, sp, 200
    bnez    a6, .Lku_j

    movi    a6, 0
    movi    a7, 0
    movi    a8, 0xA6
.Lku_chk:
    addi    a9, sp, 192
    add     a9, a9, a6
    l8ui    a10, a9, 0
    xor     a10, a10, a8
    or      a7, a7, a10
    addi    a6, a6, 1
    bltui   a6, 8, .Lku_chk

    movi    a2, 0
    bnez    a7, .Lku_ret
    movi    a2, 1
.Lku_ret:
    retw.n
    .size mc_aes_key_unwrap, .-mc_aes_key_unwrap

/* ============================================================================
 * CCMP Helpers & Public Encrypt/Decrypt
 * ============================================================================ */
    .section .text._ccmp_helpers, "ax", @progbits
    .align 4
    .type _ccmp_build_blk, @function
_ccmp_build_blk:
    /* a2=hdr24/26, a3=pn6, a4=b16, a5=flags, a6=val */
    entry   sp, 16
    s8i     a5, a4, 0
    movi    a7, 0
    l8ui    a8, a2, 0
    bbci    a8, 7, 1f                       /* QoS Data (FC0 bit7=1)? */
    l8ui    a7, a2, 24
    extui   a7, a7, 0, 4                    /* Nonce priority = QoS TID (bits 3:0) */
1:  s8i     a7, a4, 1
    l8ui    a7, a2, 10; s8i a7, a4, 2
    l8ui    a7, a2, 11; s8i a7, a4, 3
    l8ui    a7, a2, 12; s8i a7, a4, 4
    l8ui    a7, a2, 13; s8i a7, a4, 5
    l8ui    a7, a2, 14; s8i a7, a4, 6
    l8ui    a7, a2, 15; s8i a7, a4, 7
    l8ui    a7, a3, 5;  s8i a7, a4, 8
    l8ui    a7, a3, 4;  s8i a7, a4, 9
    l8ui    a7, a3, 3;  s8i a7, a4, 10
    l8ui    a7, a3, 2;  s8i a7, a4, 11
    l8ui    a7, a3, 1;  s8i a7, a4, 12
    l8ui    a7, a3, 0;  s8i a7, a4, 13
    srli    a7, a6, 8
    s8i     a7, a4, 14
    s8i     a6, a4, 15
    retw.n

    .align 4
    .type _ccmp_cbc_mac, @function
_ccmp_cbc_mac:
    /* a2=rk, a3=hdr24, a4=pn6, a5=pt, a6=pt_len, a7=out_t8 */
    entry   sp, 64                          /* sp+0..15=X, +16..31=tmp (+32 save) */
    mov     a10, a3
    mov     a11, a4
    mov     a12, sp
    movi    a13, 0x59
    mov     a14, a6
    call8   _ccmp_build_blk

    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_encrypt_block

    /* AAD block 1 (len=22 for non-QoS, 24 for QoS Data FC0 bit7=1) */
    movi    a8, 0
    s8i     a8, sp, 16
    movi    a8, 22
    l8ui    a9, a3, 0
    bbci    a9, 7, 1f
    movi    a8, 24
1:  s8i     a8, sp, 17
    l8ui    a8, a3, 0
    movi    a9, 0x8F
    and     a8, a8, a9
    s8i     a8, sp, 18
    l8ui    a8, a3, 1
    movi    a9, 0xC7
    and     a8, a8, a9
    movi    a9, 0x40
    or      a8, a8, a9
    s8i     a8, sp, 19
    movi    a8, 0
.Lcm_a12:
    addi    a9, a3, 4
    add     a9, a9, a8
    l8ui    a10, a9, 0
    addi    a9, sp, 20
    add     a9, a9, a8
    s8i     a10, a9, 0
    addi    a8, a8, 1
    bltui   a8, 12, .Lcm_a12

    movi    a8, 0
.Lcm_x1:
    add     a9, sp, a8
    l8ui    a10, a9, 0
    l8ui    a11, a9, 16
    xor     a10, a10, a11
    s8i     a10, a9, 0
    addi    a8, a8, 1
    bltui   a8, 16, .Lcm_x1
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_encrypt_block

    /* AAD block 2 */
    movi    a8, 0
.Lcm_a3:
    addi    a9, a3, 16
    add     a9, a9, a8
    l8ui    a10, a9, 0
    addi    a9, sp, 16
    add     a9, a9, a8
    s8i     a10, a9, 0
    addi    a8, a8, 1
    bltui   a8, 6, .Lcm_a3
    l8ui    a8, a3, 22
    extui   a8, a8, 0, 4
    s8i     a8, sp, 22
    movi    a8, 7
    movi    a10, 0
.Lcm_az:
    addi    a9, sp, 16
    add     a9, a9, a8
    s8i     a10, a9, 0
    addi    a8, a8, 1
    bltui   a8, 16, .Lcm_az
    /* If QoS Data (FC0 bit7=1), include masked QoS Control (TID = hdr[24] & 0x0F) at AAD[22] (sp+24) */
    l8ui    a8, a3, 0
    bbci    a8, 7, 2f
    l8ui    a8, a3, 24
    extui   a8, a8, 0, 4
    s8i     a8, sp, 24
2:

    movi    a8, 0
.Lcm_x2:
    add     a9, sp, a8
    l8ui    a10, a9, 0
    l8ui    a11, a9, 16
    xor     a10, a10, a11
    s8i     a10, a9, 0
    addi    a8, a8, 1
    bltui   a8, 16, .Lcm_x2
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_encrypt_block

.Lcm_pt:
    beqz    a6, .Lcm_done
    movi    a8, 0
.Lcm_px:
    bgeui   a8, 16, .Lcm_pe
    beqz    a6, .Lcm_pe
    l8ui    a9, a5, 0
    add     a10, sp, a8
    l8ui    a11, a10, 0
    xor     a11, a11, a9
    s8i     a11, a10, 0
    addi    a5, a5, 1
    addi    a6, a6, -1
    addi    a8, a8, 1
    j       .Lcm_px
.Lcm_pe:
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_encrypt_block
    j       .Lcm_pt

.Lcm_done:
    movi    a8, 0
.Lcm_out:
    add     a9, sp, a8
    l8ui    a10, a9, 0
    add     a9, a7, a8
    s8i     a10, a9, 0
    addi    a8, a8, 1
    bltui   a8, 8, .Lcm_out
    retw.n

    .align 4
    .type _ccmp_ctr_only, @function
_ccmp_ctr_only:
    /* a2=rk, a3=hdr24, a4=pn6, a5=src, a6=dst, a7=len (counters 1..) */
    entry   sp, 64                          /* sp+0..15=blk, +16=ctr (+44 save) */
    movi    a8, 1
    s32i    a8, sp, 16
.Lct_loop:
    beqz    a7, .Lct_done
    mov     a10, a3
    mov     a11, a4
    mov     a12, sp
    movi    a13, 0x01
    l32i    a14, sp, 16
    call8   _ccmp_build_blk
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_encrypt_block

    movi    a8, 0
.Lct_xor:
    bgeui   a8, 16, .Lct_nx
    beqz    a7, .Lct_done
    l8ui    a9, a5, 0
    add     a10, sp, a8
    l8ui    a11, a10, 0
    xor     a9, a9, a11
    s8i     a9, a6, 0
    addi    a5, a5, 1
    addi    a6, a6, 1
    addi    a7, a7, -1
    addi    a8, a8, 1
    j       .Lct_xor
.Lct_nx:
    l32i    a8, sp, 16
    addi    a8, a8, 1
    s32i    a8, sp, 16
    j       .Lct_loop
.Lct_done:
    retw.n

/* ============================================================================
 * u32 mc_ccmp_encrypt(const u8 *tk16, const u8 *hdr24, const u8 *pn6,
 *                     const u8 *pt, u32 pt_len, u8 *out)
 * ============================================================================ */
    .section .text.mc_ccmp_encrypt, "ax", @progbits
    .align 4
    .globl mc_ccmp_encrypt
    .type mc_ccmp_encrypt, @function
mc_ccmp_encrypt:
    /* sp+0..175=rk, +176..183=T, +192..207=S0 (+32 save area) */
    entry   sp, 240
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_expand_key

    l8ui    a8, a4, 0; s8i a8, a7, 0
    l8ui    a8, a4, 1; s8i a8, a7, 1
    movi    a8, 0;     s8i a8, a7, 2
    movi    a8, 0x20;  s8i a8, a7, 3
    l8ui    a8, a4, 2; s8i a8, a7, 4
    l8ui    a8, a4, 3; s8i a8, a7, 5
    l8ui    a8, a4, 4; s8i a8, a7, 6
    l8ui    a8, a4, 5; s8i a8, a7, 7

    /* CBC-MAC -> T at sp+176 */
    mov     a10, sp
    mov     a11, a3
    mov     a12, a4
    mov     a13, a5
    mov     a14, a6
    addi    a15, sp, 176
    call8   _ccmp_cbc_mac

    /* S0 at sp+192 */
    mov     a10, a3
    mov     a11, a4
    addi    a12, sp, 192
    movi    a13, 0x01
    movi    a14, 0
    call8   _ccmp_build_blk
    mov     a10, sp
    addi    a11, sp, 192
    call8   mc_aes128_encrypt_block

    /* CTR encrypt pt -> out+8 */
    mov     a10, sp
    mov     a11, a3
    mov     a12, a4
    mov     a13, a5
    addi    a14, a7, 8
    mov     a15, a6
    call8   _ccmp_ctr_only

    /* MIC = T ^ S0 -> out + 8 + pt_len */
    addi    a8, a7, 8
    add     a8, a8, a6
    movi    a9, 0
.Lce_mic:
    addi    a10, sp, 176
    add     a10, a10, a9
    l8ui    a11, a10, 0
    l8ui    a12, a10, 16                    /* sp+192+a9 */
    xor     a11, a11, a12
    add     a10, a8, a9
    s8i     a11, a10, 0
    addi    a9, a9, 1
    bltui   a9, 8, .Lce_mic

    addi    a2, a6, 16
    retw.n
    .size mc_ccmp_encrypt, .-mc_ccmp_encrypt

/* ============================================================================
 * i32 mc_ccmp_decrypt(const u8 *tk16, const u8 *hdr24, const u8 *in,
 *                     u32 in_len, u8 *out_pt)
 * ============================================================================ */
    .section .text.mc_ccmp_decrypt, "ax", @progbits
    .align 4
    .globl mc_ccmp_decrypt
    .type mc_ccmp_decrypt, @function
mc_ccmp_decrypt:
    /* sp+0..175=rk, +176..183=T, +192..207=S0, +208..213=pn6 (+40 save area) */
    entry   sp, 256
    bltui   a5, 16, .Lcd_fail

    addi    a5, a5, -16                     /* pt_len */
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_expand_key

    l8ui    a8, a4, 0; s8i a8, sp, 208
    l8ui    a8, a4, 1; s8i a8, sp, 209
    l8ui    a8, a4, 4; s8i a8, sp, 210
    l8ui    a8, a4, 5; s8i a8, sp, 211
    l8ui    a8, a4, 6; s8i a8, sp, 212
    l8ui    a8, a4, 7; s8i a8, sp, 213

    /* S0 at sp+192 */
    mov     a10, a3
    addi    a11, sp, 208
    addi    a12, sp, 192
    movi    a13, 0x01
    movi    a14, 0
    call8   _ccmp_build_blk
    mov     a10, sp
    addi    a11, sp, 192
    call8   mc_aes128_encrypt_block

    /* CTR decrypt in+8 -> out_pt */
    mov     a10, sp
    mov     a11, a3
    addi    a12, sp, 208
    addi    a13, a4, 8
    mov     a14, a6
    mov     a15, a5
    call8   _ccmp_ctr_only

    /* CBC-MAC on out_pt -> T at sp+176 */
    mov     a10, sp
    mov     a11, a3
    addi    a12, sp, 208
    mov     a13, a6
    mov     a14, a5
    addi    a15, sp, 176
    call8   _ccmp_cbc_mac

    /* Compare (T ^ S0) vs in[8 + pt_len .. +7] */
    addi    a8, a4, 8
    add     a8, a8, a5
    movi    a9, 0
    movi    a13, 0
.Lcd_chk:
    addi    a10, sp, 176
    add     a10, a10, a9
    l8ui    a11, a10, 0
    l8ui    a12, a10, 16
    xor     a11, a11, a12
    add     a10, a8, a9
    l8ui    a12, a10, 0
    xor     a11, a11, a12
    or      a13, a13, a11
    addi    a9, a9, 1
    bltui   a9, 8, .Lcd_chk

    bnez    a13, .Lcd_fail
    mov     a2, a5
    retw.n
.Lcd_fail:
    movi    a2, -1
    retw.n
    .size mc_ccmp_decrypt, .-mc_ccmp_decrypt
