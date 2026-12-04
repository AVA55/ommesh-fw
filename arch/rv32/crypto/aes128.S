/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * FIPS-197 AES-128 + MeshCore Encrypt-Then-MAC / MAC-Then-Decrypt
 *
 * Exports:
 *   mc_aes128_expand_key(const u8 *key16, u8 *rk176)
 *   mc_aes128_encrypt_block(const u8 *rk176, u8 *block16)
 *   mc_aes128_decrypt_block(const u8 *rk176, u8 *block16)
 *   mc_encrypt_then_mac(const u8 *secret32, u8 *dest, const u8 *src, u32 src_len) -> u32
 *   mc_mac_then_decrypt(const u8 *secret32, u8 *dest, const u8 *src, u32 src_len) -> i32
 * ============================================================================ */

    .section .rodata.aes128, "a", @progbits
    .balign 4
    .type aes_sbox, @object
aes_sbox:
#include "rodata/aes_sbox.inc"
    .size aes_sbox, .-aes_sbox

/* Macro: xtime(dst, src, tmp) => dst = ((src << 1) ^ ((-(src >> 7)) & 0x1b)) & 0xff */
.macro XTIME dst, src, tmp
    srli \tmp, \src, 7
    neg  \tmp, \tmp
    andi \tmp, \tmp, 0x1b
    slli \dst, \src, 1
    xor  \dst, \dst, \tmp
    andi \dst, \dst, 0xff
.endm

/* ----------------------------------------------------------------------------
 * Internal helper: aes_mix_columns(u8 *s)
 *   a0 = s (16 bytes)
 *   Clobbers: t0..t6, a1..a7
 * ---------------------------------------------------------------------------- */
    .section .text.aes_helpers, "ax", @progbits
    .balign 4
    .type aes_mix_columns, @function
aes_mix_columns:
    mv   t0, a0
    addi t1, a0, 16
.Lmc_col_loop:
    lbu  a1, 0(t0)              /* a0 */
    lbu  a2, 1(t0)              /* a1 */
    lbu  a3, 2(t0)              /* a2 */
    lbu  a4, 3(t0)              /* a3 */
    xor  t2, a1, a2
    xor  t3, a3, a4
    xor  t2, t2, t3             /* x = a0 ^ a1 ^ a2 ^ a3 */

    xor  t3, a1, a2
    XTIME t4, t3, t5
    xor  t4, t4, t2
    xor  t4, t4, a1
    sb   t4, 0(t0)

    xor  t3, a2, a3
    XTIME t4, t3, t5
    xor  t4, t4, t2
    xor  t4, t4, a2
    sb   t4, 1(t0)

    xor  t3, a3, a4
    XTIME t4, t3, t5
    xor  t4, t4, t2
    xor  t4, t4, a3
    sb   t4, 2(t0)

    xor  t3, a4, a1
    XTIME t4, t3, t5
    xor  t4, t4, t2
    xor  t4, t4, a4
    sb   t4, 3(t0)

    addi t0, t0, 4
    bltu t0, t1, .Lmc_col_loop
    ret
    .size aes_mix_columns, .-aes_mix_columns

/* ----------------------------------------------------------------------------
 * Internal helper: aes_add_round_key(u8 *s, const u8 *rk)
 *   a0 = s, a1 = rk
 *   Clobbers: t0..t3
 * ---------------------------------------------------------------------------- */
    .balign 4
    .type aes_add_round_key, @function
aes_add_round_key:
    mv   t0, a0
    mv   t1, a1
    addi t2, a0, 16
.Lark_loop:
    lbu  t3, 0(t0)
    lbu  t4, 0(t1)
    xor  t3, t3, t4
    sb   t3, 0(t0)
    addi t0, t0, 1
    addi t1, t1, 1
    bltu t0, t2, .Lark_loop
    ret
    .size aes_add_round_key, .-aes_add_round_key

/* ----------------------------------------------------------------------------
 * void mc_aes128_expand_key(const u8 *key16, u8 *rk176)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_aes128_expand_key, "ax", @progbits
    .globl mc_aes128_expand_key
    .balign 4
    .type mc_aes128_expand_key, @function
mc_aes128_expand_key:
    addi sp, sp, -16
    sw   s0, 12(sp)
    sw   s1,  8(sp)
    sw   s2,  4(sp)
    sw   s3,  0(sp)

    /* Copy key16 -> rk[0..15] */
    mv   t0, a0
    mv   t1, a1
    addi t2, a1, 16
.Lek_copy:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    bltu t1, t2, .Lek_copy

    la   s0, aes_sbox
    mv   s1, a1                 /* prev = &rk[0] */
    addi s2, a1, 16             /* cur  = &rk[16] */
    addi s3, a1, 176            /* end  = &rk[176] */
    li   a7, 1                  /* rcon = 1 */

.Lek_round:
    /* t = [SBOX[prev[13]] ^ rcon, SBOX[prev[14]], SBOX[prev[15]], SBOX[prev[12]]] */
    lbu  t0, 13(s1)
    add  t0, s0, t0
    lbu  a2, 0(t0)
    xor  a2, a2, a7             /* t[0] */

    lbu  t0, 14(s1)
    add  t0, s0, t0
    lbu  a3, 0(t0)              /* t[1] */

    lbu  t0, 15(s1)
    add  t0, s0, t0
    lbu  a4, 0(t0)              /* t[2] */

    lbu  t0, 12(s1)
    add  t0, s0, t0
    lbu  a5, 0(t0)              /* t[3] */

    XTIME a7, a7, t0            /* rcon = xtime(rcon) */

    /* 4 columns */
    li   t1, 0                  /* offset 0, 4, 8, 12 */
    li   t2, 16
.Lek_col:
    add  t3, s1, t1
    add  t4, s2, t1
    lbu  t5, 0(t3)
    xor  a2, a2, t5
    sb   a2, 0(t4)
    lbu  t5, 1(t3)
    xor  a3, a3, t5
    sb   a3, 1(t4)
    lbu  t5, 2(t3)
    xor  a4, a4, t5
    sb   a4, 2(t4)
    lbu  t5, 3(t3)
    xor  a5, a5, t5
    sb   a5, 3(t4)
    addi t1, t1, 4
    bltu t1, t2, .Lek_col

    addi s1, s1, 16
    addi s2, s2, 16
    bltu s2, s3, .Lek_round

    lw   s3,  0(sp)
    lw   s2,  4(sp)
    lw   s1,  8(sp)
    lw   s0, 12(sp)
    addi sp, sp, 16
    ret
    .size mc_aes128_expand_key, .-mc_aes128_expand_key

/* ----------------------------------------------------------------------------
 * void mc_aes128_encrypt_block(const u8 *rk176, u8 *block16)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_aes128_encrypt_block, "ax", @progbits
    .globl mc_aes128_encrypt_block
    .balign 4
    .type mc_aes128_encrypt_block, @function
mc_aes128_encrypt_block:
    addi sp, sp, -32
    sw   ra, 28(sp)
    sw   s0, 24(sp)
    sw   s1, 20(sp)
    sw   s2, 16(sp)
    sw   s3, 12(sp)

    mv   s0, a0                 /* rk */
    mv   s1, a1                 /* block16 (s) */
    la   s2, aes_sbox
    li   s3, 1                  /* r = 1 */

    /* Initial AddRoundKey(s, rk[0]) */
    mv   a0, s1
    mv   a1, s0
    call aes_add_round_key

.Lenc_round:
    /* SubBytes */
    mv   t0, s1
    addi t1, s1, 16
.Lenc_sub:
    lbu  t2, 0(t0)
    add  t2, s2, t2
    lbu  t2, 0(t2)
    sb   t2, 0(t0)
    addi t0, t0, 1
    bltu t0, t1, .Lenc_sub

    /* ShiftRows (in-place) */
    /* Row 1: s[1]=s[5], s[5]=s[9], s[9]=s[13], s[13]=old s[1] */
    lbu  t0,  1(s1)
    lbu  t1,  5(s1)
    lbu  t2,  9(s1)
    lbu  t3, 13(s1)
    sb   t1,  1(s1)
    sb   t2,  5(s1)
    sb   t3,  9(s1)
    sb   t0, 13(s1)

    /* Row 2: swap(2,10), swap(6,14) */
    lbu  t0,  2(s1)
    lbu  t1, 10(s1)
    sb   t1,  2(s1)
    sb   t0, 10(s1)
    lbu  t0,  6(s1)
    lbu  t1, 14(s1)
    sb   t1,  6(s1)
    sb   t0, 14(s1)

    /* Row 3: s[3]=s[15], s[15]=s[11], s[11]=s[7], s[7]=old s[3] */
    lbu  t0,  3(s1)
    lbu  t1,  7(s1)
    lbu  t2, 11(s1)
    lbu  t3, 15(s1)
    sb   t3,  3(s1)
    sb   t0,  7(s1)
    sb   t1, 11(s1)
    sb   t2, 15(s1)

    /* MixColumns if r < 10 */
    li   t0, 10
    beq  s3, t0, .Lenc_ark
    mv   a0, s1
    call aes_mix_columns

.Lenc_ark:
    addi s0, s0, 16
    mv   a0, s1
    mv   a1, s0
    call aes_add_round_key

    addi s3, s3, 1
    li   t0, 11
    bltu s3, t0, .Lenc_round

    lw   s3, 12(sp)
    lw   s2, 16(sp)
    lw   s1, 20(sp)
    lw   s0, 24(sp)
    lw   ra, 28(sp)
    addi sp, sp, 32
    ret
    .size mc_aes128_encrypt_block, .-mc_aes128_encrypt_block

/* ----------------------------------------------------------------------------
 * void mc_aes128_decrypt_block(const u8 *rk176, u8 *block16)
 * ---------------------------------------------------------------------------- */
    .section .text.mc_aes128_decrypt_block, "ax", @progbits
    .globl mc_aes128_decrypt_block
    .balign 4
    .type mc_aes128_decrypt_block, @function
mc_aes128_decrypt_block:
    addi sp, sp, -32
    sw   ra, 28(sp)
    sw   s0, 24(sp)
    sw   s1, 20(sp)
    sw   s2, 16(sp)
    sw   s3, 12(sp)

    addi s0, a0, 160            /* &rk[10] */
    mv   s1, a1                 /* block16 (s) */
    la   s2, aes_sbox
    li   s3, 9                  /* r = 9 down to 0 */

    /* Initial AddRoundKey(s, rk[10]) */
    mv   a0, s1
    mv   a1, s0
    call aes_add_round_key

.Ldec_round:
    /* InvShiftRows (in-place) */
    /* Row 1: s[1]=s[13], s[13]=s[9], s[9]=s[5], s[5]=old s[1] */
    lbu  t0,  1(s1)
    lbu  t1,  5(s1)
    lbu  t2,  9(s1)
    lbu  t3, 13(s1)
    sb   t3,  1(s1)
    sb   t0,  5(s1)
    sb   t1,  9(s1)
    sb   t2, 13(s1)

    /* Row 2: swap(2,10), swap(6,14) */
    lbu  t0,  2(s1)
    lbu  t1, 10(s1)
    sb   t1,  2(s1)
    sb   t0, 10(s1)
    lbu  t0,  6(s1)
    lbu  t1, 14(s1)
    sb   t1,  6(s1)
    sb   t0, 14(s1)

    /* Row 3: s[3]=s[7], s[7]=s[11], s[11]=s[15], s[15]=old s[3] */
    lbu  t0,  3(s1)
    lbu  t1,  7(s1)
    lbu  t2, 11(s1)
    lbu  t3, 15(s1)
    sb   t1,  3(s1)
    sb   t2,  7(s1)
    sb   t3, 11(s1)
    sb   t0, 15(s1)

    /* InvSubBytes (constant-time scan over aes_sbox) */
    mv   t0, s1
    addi t1, s1, 16
.Ldec_invsub_byte:
    lbu  a2, 0(t0)              /* target byte y */
    mv   t2, s2                 /* sbox ptr */
    li   t3, 0                  /* out = 0 */
    li   t4, 0                  /* i = 0 */
    li   t5, 256
.Ldec_invsub_scan:
    lbu  t6, 0(t2)
    xor  t6, t6, a2
    seqz t6, t6
    neg  t6, t6
    and  t6, t6, t4
    or   t3, t3, t6
    addi t2, t2, 1
    addi t4, t4, 1
    bltu t4, t5, .Ldec_invsub_scan
    sb   t3, 0(t0)
    addi t0, t0, 1
    bltu t0, t1, .Ldec_invsub_byte

    /* AddRoundKey(s, rk[r]) */
    addi s0, s0, -16
    mv   a0, s1
    mv   a1, s0
    call aes_add_round_key

    /* InvMixColumns if r > 0:
     * Pre-process with (4*x^2 + 5) per column, then forward MixColumns.
     */
    beqz s3, .Ldec_done
    mv   t0, s1
    addi t1, s1, 16
.Ldec_invmc_pre:
    lbu  a1, 0(t0)
    lbu  a2, 1(t0)
    lbu  a3, 2(t0)
    lbu  a4, 3(t0)
    xor  t2, a1, a3             /* a0 ^ a2 */
    XTIME t2, t2, t5
    XTIME t2, t2, t5            /* u = xtime(xtime(a0 ^ a2)) */
    xor  t3, a2, a4             /* a1 ^ a3 */
    XTIME t3, t3, t5
    XTIME t3, t3, t5            /* v = xtime(xtime(a1 ^ a3)) */
    xor  a1, a1, t2
    xor  a2, a2, t3
    xor  a3, a3, t2
    xor  a4, a4, t3
    sb   a1, 0(t0)
    sb   a2, 1(t0)
    sb   a3, 2(t0)
    sb   a4, 3(t0)
    addi t0, t0, 4
    bltu t0, t1, .Ldec_invmc_pre

    mv   a0, s1
    call aes_mix_columns

    addi s3, s3, -1
    j    .Ldec_round

.Ldec_done:
    lw   s3, 12(sp)
    lw   s2, 16(sp)
    lw   s1, 20(sp)
    lw   s0, 24(sp)
    lw   ra, 28(sp)
    addi sp, sp, 32
    ret
    .size mc_aes128_decrypt_block, .-mc_aes128_decrypt_block

/* ----------------------------------------------------------------------------
 * u32 mc_encrypt_then_mac(const u8 *secret32, u8 *dest, const u8 *src, u32 src_len)
 *   Returns 2 + enc_len in a0.
 * ---------------------------------------------------------------------------- */
    .section .text.mc_encrypt_then_mac, "ax", @progbits
    .globl mc_encrypt_then_mac
    .balign 4
    .type mc_encrypt_then_mac, @function
mc_encrypt_then_mac:
    /* Stack layout (224 bytes, 16B aligned):
     *   0..175   : rk[176]
     *   176..191 : block[16]
     *   192..223 : saved ra, s0..s6
     */
    addi sp, sp, -224
    sw   ra, 220(sp)
    sw   s0, 216(sp)
    sw   s1, 212(sp)
    sw   s2, 208(sp)
    sw   s3, 204(sp)
    sw   s4, 200(sp)
    sw   s5, 196(sp)
    sw   s6, 192(sp)

    mv   s0, a0                 /* secret32 */
    mv   s1, a1                 /* dest */
    mv   s2, a2                 /* src */
    mv   s3, a3                 /* src_len */
    li   s4, 0                  /* enc_len = 0 */
    addi s5, s1, 2              /* dst_ct = dest + 2 */

    /* Expand AES-128 key from secret32[0..16] */
    mv   a0, s0
    mv   a1, sp
    call mc_aes128_expand_key

.Letm_loop:
    beqz s3, .Letm_mac

    /* Zero 16-byte block at sp+176 */
    sw   zero, 176(sp)
    sw   zero, 180(sp)
    sw   zero, 184(sp)
    sw   zero, 188(sp)

    /* chunk = min(src_len, 16) */
    li   t0, 16
    mv   s6, s3
    bleu s6, t0, .Letm_copy_in
    mv   s6, t0
.Letm_copy_in:
    addi t1, sp, 176
    mv   t2, s6
.Letm_copy_in_loop:
    lbu  t3, 0(s2)
    sb   t3, 0(t1)
    addi s2, s2, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, .Letm_copy_in_loop

    sub  s3, s3, s6

    /* Encrypt block */
    mv   a0, sp
    addi a1, sp, 176
    call mc_aes128_encrypt_block

    /* Copy encrypted block to dst_ct */
    addi t0, sp, 176
    li   t1, 16
.Letm_copy_out:
    lbu  t2, 0(t0)
    sb   t2, 0(s5)
    addi t0, t0, 1
    addi s5, s5, 1
    addi t1, t1, -1
    bnez t1, .Letm_copy_out

    addi s4, s4, 16
    j    .Letm_loop

.Letm_mac:
    /* dest[0..2] = HMAC-SHA256(secret32[0..32], dest[2..2+enc_len])[0..2] */
    mv   a0, s0
    li   a1, 32
    addi a2, s1, 2
    mv   a3, s4
    mv   a4, s1
    li   a5, 2
    call mc_hmac_sha256

    addi a0, s4, 2              /* return 2 + enc_len */

    lw   s6, 192(sp)
    lw   s5, 196(sp)
    lw   s4, 200(sp)
    lw   s3, 204(sp)
    lw   s2, 208(sp)
    lw   s1, 212(sp)
    lw   s0, 216(sp)
    lw   ra, 220(sp)
    addi sp, sp, 224
    ret
    .size mc_encrypt_then_mac, .-mc_encrypt_then_mac

/* ----------------------------------------------------------------------------
 * i32 mc_mac_then_decrypt(const u8 *secret32, u8 *dest, const u8 *src, u32 src_len)
 *   Returns dec_len (>= 0) on success, or -1 on error / bad MAC.
 * ---------------------------------------------------------------------------- */
    .section .text.mc_mac_then_decrypt, "ax", @progbits
    .globl mc_mac_then_decrypt
    .balign 4
    .type mc_mac_then_decrypt, @function
mc_mac_then_decrypt:
    /* Validate src_len > 2 and (src_len - 2) % 16 == 0 */
    li   t0, 2
    bleu a3, t0, .Lmtd_fail_fast
    addi t1, a3, -2
    andi t2, t1, 15
    bnez t2, .Lmtd_fail_fast

    /* Stack layout (240 bytes, 16B aligned):
     *   0..175   : rk[176]
     *   176..191 : block[16]
     *   192..195 : mac_buf[2] (+pad)
     *   196..239 : saved ra, s0..s6
     */
    addi sp, sp, -240
    sw   ra, 236(sp)
    sw   s0, 232(sp)
    sw   s1, 228(sp)
    sw   s2, 224(sp)
    sw   s3, 220(sp)
    sw   s4, 216(sp)
    sw   s5, 212(sp)
    sw   s6, 208(sp)

    mv   s0, a0                 /* secret32 */
    mv   s1, a1                 /* dest */
    mv   s2, a2                 /* src */
    addi s3, a3, -2             /* ct_len */

    /* Compute expected 2-byte HMAC over src[2..src_len] */
    mv   a0, s0
    li   a1, 32
    addi a2, s2, 2
    mv   a3, s3
    addi a4, sp, 192
    li   a5, 2
    call mc_hmac_sha256

    /* Constant-time MAC check */
    lbu  t0, 192(sp)
    lbu  t1, 0(s2)
    xor  t0, t0, t1
    lbu  t2, 193(sp)
    lbu  t3, 1(s2)
    xor  t2, t2, t3
    or   t0, t0, t2
    bnez t0, .Lmtd_fail

    /* Expand AES-128 key */
    mv   a0, s0
    mv   a1, sp
    call mc_aes128_expand_key

    addi s4, s2, 2              /* ct_ptr */
    mv   s5, s1                 /* out_ptr */
    mv   s6, s3                 /* rem = ct_len */

.Lmtd_loop:
    beqz s6, .Lmtd_ok

    /* Copy 16 bytes ct_ptr -> block */
    addi t0, sp, 176
    li   t1, 16
.Lmtd_copy_in:
    lbu  t2, 0(s4)
    sb   t2, 0(t0)
    addi s4, s4, 1
    addi t0, t0, 1
    addi t1, t1, -1
    bnez t1, .Lmtd_copy_in

    mv   a0, sp
    addi a1, sp, 176
    call mc_aes128_decrypt_block

    /* Copy 16 bytes block -> out_ptr */
    addi t0, sp, 176
    li   t1, 16
.Lmtd_copy_out:
    lbu  t2, 0(t0)
    sb   t2, 0(s5)
    addi t0, t0, 1
    addi s5, s5, 1
    addi t1, t1, -1
    bnez t1, .Lmtd_copy_out

    addi s6, s6, -16
    j    .Lmtd_loop

.Lmtd_ok:
    mv   a0, s3
    j    .Lmtd_ret

.Lmtd_fail:
    li   a0, -1

.Lmtd_ret:
    lw   s6, 208(sp)
    lw   s5, 212(sp)
    lw   s4, 216(sp)
    lw   s3, 220(sp)
    lw   s2, 224(sp)
    lw   s1, 228(sp)
    lw   s0, 232(sp)
    lw   ra, 236(sp)
    addi sp, sp, 240
    ret

.Lmtd_fail_fast:
    li   a0, -1
    ret
    .size mc_mac_then_decrypt, .-mc_mac_then_decrypt
