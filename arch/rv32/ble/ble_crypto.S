/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Bluetooth LE Security Manager Cryptographic Toolbox (Core Spec v5.3 Vol 3 H 2.2)
 *
 * Port of C:\projects\meshcore_rust\firmware\ble\src\crypto.rs
 *
 * Reuses mc_aes128_expand_key + mc_aes128_encrypt_block from arch/rv32/crypto/aes128.S
 * (ZERO duplicate AES S-box per meshcore-rs 0.9.0-dev.28).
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

    .section .rodata.ble_crypto, "a", @progbits
    .balign 4

/* f5 fixed salt (Vol 3 Part H 2.2.7) */
ble_f5_salt:
    .byte 0x6c,0x88,0x83,0x91,0xaa,0xf5,0xa5,0x38
    .byte 0x60,0x37,0x0b,0xdb,0x5a,0x60,0x83,0xbe

/* ============================================================================
 * Internal helpers
 * ============================================================================ */
    .section .text.ble_crypto_helpers, "ax", @progbits

/* ble_memcpy(u8 *dst, const u8 *src, u32 len) -> returns dst+len in a0 */
    .balign 4
    .type ble_memcpy, @function
ble_memcpy:
    beqz a2, .Lbm_done
.Lbm_loop:
    lbu  t0, 0(a1)
    sb   t0, 0(a0)
    addi a0, a0, 1
    addi a1, a1, 1
    addi a2, a2, -1
    bnez a2, .Lbm_loop
.Lbm_done:
    ret
    .size ble_memcpy, .-ble_memcpy

/* ble_gf128_double(u8 *v16): constant-time multiply by x in GF(2^128) (poly 0x87) */
    .balign 4
    .type ble_gf128_double, @function
ble_gf128_double:
    lbu  t0, 0(a0)
    srli t0, t0, 7              /* carry = v[0] >> 7 */
    neg  t0, t0
    andi t0, t0, 0x87           /* mask = carry ? 0x87 : 0 */

    mv   t1, a0
    addi t2, a0, 15
.Lgd_loop:
    lbu  t3, 0(t1)
    lbu  t4, 1(t1)
    slli t3, t3, 1
    srli t4, t4, 7
    or   t3, t3, t4
    sb   t3, 0(t1)
    addi t1, t1, 1
    bltu t1, t2, .Lgd_loop

    lbu  t3, 15(a0)
    slli t3, t3, 1
    xor  t3, t3, t0
    sb   t3, 15(a0)
    ret
    .size ble_gf128_double, .-ble_gf128_double

/* ============================================================================
 * void mc_ble_cmac(const u8 *key16, const u8 *msg, u32 msg_len, u8 *mac16)
 * RFC 4493 AES-CMAC using shared mc_aes128_expand_key / mc_aes128_encrypt_block.
 * ============================================================================ */
    .section .text.mc_ble_cmac, "ax", @progbits
    .globl mc_ble_cmac
    .balign 4
    .type mc_ble_cmac, @function
mc_ble_cmac:
    /* Stack layout (256 bytes, 16B aligned):
     *   0..175   : rk[176]
     *   176..191 : last_key[16] (L -> K1 -> K2)
     *   192..207 : state[16]
     *   208..223 : block[16]
     *   224..255 : saved ra, s0..s4
     */
    addi sp, sp, -256
    sw   ra, 252(sp)
    sw   s0, 248(sp)
    sw   s1, 244(sp)
    sw   s2, 240(sp)
    sw   s3, 236(sp)
    sw   s4, 232(sp)

    mv   s0, a1                 /* msg */
    mv   s1, a2                 /* rem = msg_len */
    mv   s2, a3                 /* mac16 */

    /* Expand AES-128 key -> sp+0 */
    mv   a1, sp
    call mc_aes128_expand_key

    /* Zero last_key (sp+176), state (sp+192), block (sp+208) */
    addi t0, sp, 176
    addi t1, sp, 224
.Lcmac_zero:
    sw   zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, .Lcmac_zero

    /* L = AES(key, 0^128) -> sp+176; K1 = double(L) */
    mv   a0, sp
    addi a1, sp, 176
    call mc_aes128_encrypt_block
    addi a0, sp, 176
    call ble_gf128_double

    /* Process all complete blocks EXCEPT the last block (while rem > 16) */
    li   s3, 16
.Lcmac_full:
    bleu s1, s3, .Lcmac_last
    addi t0, sp, 192            /* state */
    li   t1, 16
.Lcmac_xor_full:
    lbu  t2, 0(t0)
    lbu  t3, 0(s0)
    xor  t2, t2, t3
    sb   t2, 0(t0)
    addi t0, t0, 1
    addi s0, s0, 1
    addi t1, t1, -1
    bnez t1, .Lcmac_xor_full

    mv   a0, sp
    addi a1, sp, 192
    call mc_aes128_encrypt_block

    addi s1, s1, -16
    j    .Lcmac_full

.Lcmac_last:
    /* Copy remaining rem bytes (0..16) into block (sp+208) */
    addi a0, sp, 208
    mv   a1, s0
    mv   a2, s1
    call ble_memcpy

    /* If rem < 16: pad with 0x80 at block[rem] (rest already zero) and double -> K2 */
    beq  s1, s3, .Lcmac_final_xor
    addi t0, sp, 208
    add  t0, t0, s1
    li   t1, 0x80
    sb   t1, 0(t0)
    addi a0, sp, 176
    call ble_gf128_double

.Lcmac_final_xor:
    /* state ^= block ^ last_key */
    addi t0, sp, 192            /* state */
    addi t1, sp, 208            /* block */
    addi t2, sp, 176            /* last_key */
    li   t3, 16
.Lcmac_fx_loop:
    lbu  t4, 0(t0)
    lbu  t5, 0(t1)
    lbu  t6, 0(t2)
    xor  t4, t4, t5
    xor  t4, t4, t6
    sb   t4, 0(t0)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, 1
    addi t3, t3, -1
    bnez t3, .Lcmac_fx_loop

    /* Final AES encrypt */
    mv   a0, sp
    addi a1, sp, 192
    call mc_aes128_encrypt_block

    /* Copy state -> mac16 */
    mv   a0, s2
    addi a1, sp, 192
    li   a2, 16
    call ble_memcpy

    lw   s4, 232(sp)
    lw   s3, 236(sp)
    lw   s2, 240(sp)
    lw   s1, 244(sp)
    lw   s0, 248(sp)
    lw   ra, 252(sp)
    addi sp, sp, 256
    ret
    .size mc_ble_cmac, .-mc_ble_cmac

/* ============================================================================
 * void mc_ble_f4(const u8 *u32, const u8 *v32, const u8 *x16, u8 z, u8 *out16)
 * f4(U, V, X, Z) = AES-CMAC_X(U || V || Z)
 * ============================================================================ */
    .section .text.mc_ble_f4, "ax", @progbits
    .globl mc_ble_f4
    .balign 4
    .type mc_ble_f4, @function
mc_ble_f4:
    /* Stack layout (96 bytes):
     *   0..64  : msg[65] (U[32] || V[32] || Z[1])
     *   68..95 : saved ra, s0..s3
     */
    addi sp, sp, -96
    sw   ra, 92(sp)
    sw   s0, 88(sp)
    sw   s1, 84(sp)
    sw   s2, 80(sp)
    sw   s3, 76(sp)

    mv   s0, a1                 /* v32 */
    mv   s1, a2                 /* x16 */
    mv   s2, a3                 /* z */
    mv   s3, a4                 /* out16 */

    /* U -> sp+0 */
    mv   a1, a0
    mv   a0, sp
    li   a2, 32
    call ble_memcpy
    /* V -> sp+32 */
    mv   a1, s0
    li   a2, 32
    call ble_memcpy
    /* Z -> sp+64 */
    sb   s2, 64(sp)

    mv   a0, s1
    mv   a1, sp
    li   a2, 65
    mv   a3, s3
    call mc_ble_cmac

    lw   s3, 76(sp)
    lw   s2, 80(sp)
    lw   s1, 84(sp)
    lw   s0, 88(sp)
    lw   ra, 92(sp)
    addi sp, sp, 96
    ret
    .size mc_ble_f4, .-mc_ble_f4

/* ============================================================================
 * void mc_ble_f5(const u8 *w32, const u8 *n1_16, const u8 *n2_16,
 *                const u8 *a1_7, const u8 *a2_7, u8 *mackey16, u8 *ltk16)
 * ============================================================================ */
    .section .text.mc_ble_f5, "ax", @progbits
    .globl mc_ble_f5
    .balign 4
    .type mc_ble_f5, @function
mc_ble_f5:
    /* Stack layout (112 bytes):
     *   0..52  : msg[53] (ctr || "btle" || n1 || n2 || a1 || a2 || 0x01,0x00)
     *   56..71 : T[16]
     *   72..111: saved ra, s0..s6
     */
    addi sp, sp, -112
    sw   ra, 108(sp)
    sw   s0, 104(sp)
    sw   s1, 100(sp)
    sw   s2,  96(sp)
    sw   s3,  92(sp)
    sw   s4,  88(sp)
    sw   s5,  84(sp)
    sw   s6,  80(sp)

    mv   s0, a0                 /* w32 */
    mv   s1, a1                 /* n1_16 */
    mv   s2, a2                 /* n2_16 */
    mv   s3, a3                 /* a1_7 */
    mv   s4, a4                 /* a2_7 */
    mv   s5, a5                 /* mackey16 */
    mv   s6, a6                 /* ltk16 */

    /* T = AES-CMAC_SALT(w32) -> sp+56 */
    la   a0, ble_f5_salt
    mv   a1, s0
    li   a2, 32
    addi a3, sp, 56
    call mc_ble_cmac

    /* Build msg[53] at sp+0:
     *   [0]     = counter
     *   [1..4]  = "btle" (0x62, 0x74, 0x6c, 0x65)
     *   [5..20] = n1_16
     *   [21..36]= n2_16
     *   [37..43]= a1_7
     *   [44..50]= a2_7
     *   [51..52]= 0x01, 0x00
     */
    sb   zero, 0(sp)
    li   t0, 0x62               /* 'b' */
    sb   t0, 1(sp)
    li   t0, 0x74               /* 't' */
    sb   t0, 2(sp)
    li   t0, 0x6c               /* 'l' */
    sb   t0, 3(sp)
    li   t0, 0x65               /* 'e' */
    sb   t0, 4(sp)

    addi a0, sp, 5
    mv   a1, s1
    li   a2, 16
    call ble_memcpy
    mv   a1, s2
    li   a2, 16
    call ble_memcpy
    mv   a1, s3
    li   a2, 7
    call ble_memcpy
    mv   a1, s4
    li   a2, 7
    call ble_memcpy

    li   t0, 0x01
    sb   t0, 51(sp)
    sb   zero, 52(sp)

    /* MacKey = AES-CMAC_T(msg with counter=0) */
    addi a0, sp, 56
    mv   a1, sp
    li   a2, 53
    mv   a3, s5
    call mc_ble_cmac

    /* LTK = AES-CMAC_T(msg with counter=1) */
    li   t0, 1
    sb   t0, 0(sp)
    addi a0, sp, 56
    mv   a1, sp
    li   a2, 53
    mv   a3, s6
    call mc_ble_cmac

    lw   s6,  80(sp)
    lw   s5,  84(sp)
    lw   s4,  88(sp)
    lw   s3,  92(sp)
    lw   s2,  96(sp)
    lw   s1, 100(sp)
    lw   s0, 104(sp)
    lw   ra, 108(sp)
    addi sp, sp, 112
    ret
    .size mc_ble_f5, .-mc_ble_f5

/* ============================================================================
 * void mc_ble_f6(const u8 *w16, const u8 *n1_16, const u8 *n2_16,
 *                const u8 *r16, const u8 *iocap3, const u8 *a1_7,
 *                const u8 *a2_7, u8 *out16)
 * f6(W, N1, N2, R, IOcap, A1, A2) = AES-CMAC_W(N1||N2||R||IOcap||A1||A2)
 * ============================================================================ */
    .section .text.mc_ble_f6, "ax", @progbits
    .globl mc_ble_f6
    .balign 4
    .type mc_ble_f6, @function
mc_ble_f6:
    /* Stack layout (112 bytes):
     *   0..64   : msg[65]
     *   68..111 : saved ra, s0..s6
     */
    addi sp, sp, -112
    sw   ra, 108(sp)
    sw   s0, 104(sp)
    sw   s1, 100(sp)
    sw   s2,  96(sp)
    sw   s3,  92(sp)
    sw   s4,  88(sp)
    sw   s5,  84(sp)
    sw   s6,  80(sp)

    mv   s0, a0                 /* w16 */
    mv   s1, a2                 /* n2_16 */
    mv   s2, a3                 /* r16 */
    mv   s3, a4                 /* iocap3 */
    mv   s4, a5                 /* a1_7 */
    mv   s5, a6                 /* a2_7 */
    mv   s6, a7                 /* out16 */

    /* n1_16 -> sp+0 */
    mv   a0, sp
    /* a1 already = n1_16 */
    li   a2, 16
    call ble_memcpy
    mv   a1, s1
    li   a2, 16
    call ble_memcpy
    mv   a1, s2
    li   a2, 16
    call ble_memcpy
    mv   a1, s3
    li   a2, 3
    call ble_memcpy
    mv   a1, s4
    li   a2, 7
    call ble_memcpy
    mv   a1, s5
    li   a2, 7
    call ble_memcpy

    mv   a0, s0
    mv   a1, sp
    li   a2, 65
    mv   a3, s6
    call mc_ble_cmac

    lw   s6,  80(sp)
    lw   s5,  84(sp)
    lw   s4,  88(sp)
    lw   s3,  92(sp)
    lw   s2,  96(sp)
    lw   s1, 100(sp)
    lw   s0, 104(sp)
    lw   ra, 108(sp)
    addi sp, sp, 112
    ret
    .size mc_ble_f6, .-mc_ble_f6

/* ============================================================================
 * u32 mc_ble_g2(const u8 *u32, const u8 *v32, const u8 *x16, const u8 *y16)
 * Returns (AES-CMAC_X(U || V || Y) mod 2^32) % 1_000_000 in a0.
 * ============================================================================ */
    .section .text.mc_ble_g2, "ax", @progbits
    .globl mc_ble_g2
    .balign 4
    .type mc_ble_g2, @function
mc_ble_g2:
    /* Stack layout (112 bytes):
     *   0..79  : msg[80] (U[32] || V[32] || Y[16])
     *   80..95 : mac[16]
     *   96..111: saved ra, s0..s2
     */
    addi sp, sp, -112
    sw   ra, 108(sp)
    sw   s0, 104(sp)
    sw   s1, 100(sp)
    sw   s2,  96(sp)

    mv   s0, a1                 /* v32 */
    mv   s1, a2                 /* x16 */
    mv   s2, a3                 /* y16 */

    mv   a1, a0                 /* u32 */
    mv   a0, sp
    li   a2, 32
    call ble_memcpy
    mv   a1, s0
    li   a2, 32
    call ble_memcpy
    mv   a1, s2
    li   a2, 16
    call ble_memcpy

    mv   a0, s1
    mv   a1, sp
    li   a2, 80
    addi a3, sp, 80
    call mc_ble_cmac

    /* Big-endian u32 from mac[12..15] (sp+92..95) */
    lbu  t0, 92(sp)
    lbu  t1, 93(sp)
    lbu  t2, 94(sp)
    lbu  t3, 95(sp)
    slli t0, t0, 24
    slli t1, t1, 16
    slli t2, t2, 8
    or   t0, t0, t1
    or   t2, t2, t3
    or   a0, t0, t2

    /* mod 1,000,000 */
    li   t0, 1000000
    remu a0, a0, t0

    lw   s2,  96(sp)
    lw   s1, 100(sp)
    lw   s0, 104(sp)
    lw   ra, 108(sp)
    addi sp, sp, 112
    ret
    .size mc_ble_g2, .-mc_ble_g2

/* ============================================================================
 * void mc_ble_ah(const u8 *irk16, const u8 *prand3, u8 *hash3)
 * Core Spec v5.3 Vol 3 Part H 2.2.2: ah(k, r) = e(k, 0^104 || r)[13..16]
 * ============================================================================ */
    .section .text.mc_ble_ah, "ax", @progbits
    .globl mc_ble_ah
    .balign 4
    .type mc_ble_ah, @function
mc_ble_ah:
    /* Stack layout (208 bytes):
     *   0..175   : rk[176]
     *   176..191 : block[16]
     *   192..207 : saved ra, s0..s1
     */
    addi sp, sp, -208
    sw   ra, 204(sp)
    sw   s0, 200(sp)
    sw   s1, 196(sp)

    mv   s0, a1                 /* prand3 */
    mv   s1, a2                 /* hash3 */

    /* Expand IRK -> rk[176] */
    mv   a1, sp
    call mc_aes128_expand_key

    /* block = 0^13 || prand3[0..2] */
    sw   zero, 176(sp)
    sw   zero, 180(sp)
    sw   zero, 184(sp)
    sw   zero, 188(sp)
    lbu  t0, 0(s0)
    lbu  t1, 1(s0)
    lbu  t2, 2(s0)
    sb   t0, 189(sp)
    sb   t1, 190(sp)
    sb   t2, 191(sp)

    mv   a0, sp
    addi a1, sp, 176
    call mc_aes128_encrypt_block

    lbu  t0, 189(sp)
    lbu  t1, 190(sp)
    lbu  t2, 191(sp)
    sb   t0, 0(s1)
    sb   t1, 1(s1)
    sb   t2, 2(s1)

    lw   s1, 196(sp)
    lw   s0, 200(sp)
    lw   ra, 204(sp)
    addi sp, sp, 208
    ret
    .size mc_ble_ah, .-mc_ble_ah

/* ============================================================================
 * u32 mc_ble_rpa_resolves(const u8 *irk16_air, const u8 *addr6_air)
 * Returns 1 if addr6_air is a valid RPA generated by irk16_air, else 0.
 * Matches firmware/ble/src/crypto.rs::resolves (both inputs on-the-air LSB-first).
 * ============================================================================ */
    .section .text.mc_ble_rpa_resolves, "ax", @progbits
    .globl mc_ble_rpa_resolves
    .balign 4
    .type mc_ble_rpa_resolves, @function
mc_ble_rpa_resolves:
    /* Check top 2 bits of prand[0] = addr[5] == 0b01 (0x40) */
    lbu  t0, 5(a1)
    andi t1, t0, 0xC0
    li   t2, 0x40
    bne  t1, t2, .Lrpa_no

    /* Stack layout (48 bytes):
     *   0..15  : irk_spec[16] (reversed irk16_air)
     *   16..18 : prand[3]
     *   20..22 : hash[3]
     *   24..47 : saved ra, s0
     */
    addi sp, sp, -48
    sw   ra, 44(sp)
    sw   s0, 40(sp)
    mv   s0, a1                 /* addr6_air */

    /* prand = [addr[5], addr[4], addr[3]] */
    sb   t0, 16(sp)
    lbu  t1, 4(s0)
    sb   t1, 17(sp)
    lbu  t2, 3(s0)
    sb   t2, 18(sp)

    /* Reverse irk16_air -> irk_spec[16] */
    addi t0, a0, 15
    mv   t1, sp
    li   t2, 16
.Lrpa_rev:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, -1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, .Lrpa_rev

    mv   a0, sp
    addi a1, sp, 16
    addi a2, sp, 20
    call mc_ble_ah

    /* Constant-time compare hash[0..2] == [addr[2], addr[1], addr[0]] */
    lbu  t0, 20(sp)
    lbu  t1, 2(s0)
    xor  t0, t0, t1
    lbu  t2, 21(sp)
    lbu  t3, 1(s0)
    xor  t2, t2, t3
    or   t0, t0, t2
    lbu  t2, 22(sp)
    lbu  t3, 0(s0)
    xor  t2, t2, t3
    or   t0, t0, t2
    seqz a0, t0

    lw   s0, 40(sp)
    lw   ra, 44(sp)
    addi sp, sp, 48
    ret

.Lrpa_no:
    li   a0, 0
    ret
    .size mc_ble_rpa_resolves, .-mc_ble_rpa_resolves
