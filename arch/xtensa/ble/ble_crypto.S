/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * BLE Security Manager Cryptographic Toolbox (Core Spec v5.3 Vol 3 Part H §2.2)
 *
 * Reuses `mc_aes128_expand_key` and `mc_aes128_encrypt_block` from
 * `arch/xtensa/crypto/aes128.S` (ZERO duplicate AES S-box per dev.28!).
 * Compatible with BOTH qemu-xtensa-static (-cpu dc232b) AND ESP32-S3 silicon.
 * ZERO muluh/mulsh/quou/remu instructions!
 *
 * Public API:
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

    .section .rodata
    .align 4

/* Bluetooth Core Spec Vol 3 Part H §2.2.7 f5 SALT */
.Lble_f5_salt:
    .byte 0x6c, 0x88, 0x83, 0x91, 0xaa, 0xf5, 0xa5, 0x38
    .byte 0x60, 0x37, 0x0b, 0xdb, 0x5a, 0x60, 0x83, 0xbe

    .text

.macro LEA_SP_BC reg, off
    .if (\off) == 0
        mov     \reg, sp
    .elseif (\off) >= -128 && (\off) <= 127
        addi    \reg, sp, (\off)
    .else
        movi    \reg, (\off)
        add     \reg, sp, \reg
    .endif
.endm

/* Internal helper: void .Lbc_copy(u8 *dst=a2, const u8 *src=a3, u32 len=a4) */
    .align 4
.Lbc_copy:
    entry   sp, 32
.Lbc_cp_loop:
    beqz    a4, .Lbc_cp_done
    l8ui    a5, a3, 0
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lbc_cp_loop
.Lbc_cp_done:
    retw.n

/* Internal helper: void .Lbc_dbl128(u8 *v16=a2)
 * Constant-time multiply by x in GF(2^128) with Rb = 0x87. */
    .align 4
.Lbc_dbl128:
    entry   sp, 32
    l8ui    a3, a2, 0
    extui   a4, a3, 7, 1
    neg     a4, a4
    movi    a5, 0x87
    and     a4, a4, a5              /* 0 or 0x87 */
    movi    a7, 15
.Lbc_dbl_loop:
    l8ui    a5, a2, 0
    l8ui    a6, a2, 1
    slli    a5, a5, 1
    srli    a6, a6, 7
    or      a5, a5, a6
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a7, a7, -1
    bnez    a7, .Lbc_dbl_loop
    l8ui    a5, a2, 0
    slli    a5, a5, 1
    xor     a5, a5, a4
    s8i     a5, a2, 0
    retw.n

/* ----------------------------------------------------------------------------
 * void mc_ble_cmac(const u8 *key16, const u8 *msg, u32 msg_len, u8 *mac16)
 *   a2 = key16, a3 = msg, a4 = msg_len, a5 = mac16
 * Locals (224B):
 *   rk[176]   at sp+0
 *   k1[16]    at sp+176
 *   state[16] at sp+192
 *   block[16] at sp+208
 * Frame: 224 + 32 = 256.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_cmac
    .align 4
    .type mc_ble_cmac, @function
mc_ble_cmac:
    entry   sp, 256

    /* Expand AES-128 key into rk[176] */
    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_expand_key

    /* Zero k1 (sp+176) and state (sp+192) */
    movi    a8, 0
    LEA_SP_BC a9, 176
    s32i    a8, a9, 0
    s32i    a8, a9, 4
    s32i    a8, a9, 8
    s32i    a8, a9, 12
    s32i    a8, a9, 16
    s32i    a8, a9, 20
    s32i    a8, a9, 24
    s32i    a8, a9, 28

    /* L = AES(key, 0^16); K1 = dbl(L) */
    mov     a10, sp
    LEA_SP_BC a11, 176
    call8   mc_aes128_encrypt_block

    LEA_SP_BC a10, 176
    call8   .Lbc_dbl128

    /* Handle empty message (msg_len == 0) */
    beqz    a4, .Lcmac_empty

    /* Process all full blocks BEFORE the final block (while rem > 16) */
.Lcmac_blk_loop:
    movi    a8, 16
    bgeu    a8, a4, .Lcmac_last     /* if rem <= 16, handle final block */

    /* state ^= msg[0..15] */
    LEA_SP_BC a8, 192
    movi    a9, 16
.Lcmac_xor_blk:
    l8ui    a10, a8, 0
    l8ui    a11, a3, 0
    xor     a10, a10, a11
    s8i     a10, a8, 0
    addi    a8, a8, 1
    addi    a3, a3, 1
    addi    a9, a9, -1
    bnez    a9, .Lcmac_xor_blk

    addi    a4, a4, -16

    /* state = AES(rk, state) */
    mov     a10, sp
    LEA_SP_BC a11, 192
    call8   mc_aes128_encrypt_block
    j       .Lcmac_blk_loop

.Lcmac_empty:
    /* block = [0x80, 0..0], K2 = dbl(K1) */
    LEA_SP_BC a8, 208
    movi    a9, 0
    s32i    a9, a8, 0
    s32i    a9, a8, 4
    s32i    a9, a8, 8
    s32i    a9, a8, 12
    movi    a9, 0x80
    s8i     a9, a8, 0

    LEA_SP_BC a10, 176
    call8   .Lbc_dbl128
    j       .Lcmac_final

.Lcmac_last:
    /* Zero block (sp+208) and copy remaining a4 bytes (1..16) */
    LEA_SP_BC a8, 208
    movi    a9, 0
    s32i    a9, a8, 0
    s32i    a9, a8, 4
    s32i    a9, a8, 8
    s32i    a9, a8, 12

    LEA_SP_BC a10, 208
    mov     a11, a3
    mov     a12, a4
    call8   .Lbc_copy

    /* Full 16-byte final block -> use K1; partial (<16) -> pad 0x80 and use K2 */
    beqi    a4, 16, .Lcmac_final

    LEA_SP_BC a8, 208
    add     a8, a8, a4
    movi    a9, 0x80
    s8i     a9, a8, 0

    LEA_SP_BC a10, 176
    call8   .Lbc_dbl128

.Lcmac_final:
    /* state[i] ^= block[i] ^ k_last[i] */
    LEA_SP_BC a8, 192               /* state */
    LEA_SP_BC a9, 208               /* block */
    LEA_SP_BC a10, 176              /* K1 or K2 */
    movi    a11, 16
.Lcmac_xor_fin:
    l8ui    a12, a8, 0
    l8ui    a13, a9, 0
    l8ui    a14, a10, 0
    xor     a12, a12, a13
    xor     a12, a12, a14
    s8i     a12, a8, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, 1
    addi    a11, a11, -1
    bnez    a11, .Lcmac_xor_fin

    /* state = AES(rk, state) */
    mov     a10, sp
    LEA_SP_BC a11, 192
    call8   mc_aes128_encrypt_block

    /* Copy state -> mac16 */
    mov     a10, a5
    LEA_SP_BC a11, 192
    movi    a12, 16
    call8   .Lbc_copy
    retw.n
    .size mc_ble_cmac, .-mc_ble_cmac

/* ----------------------------------------------------------------------------
 * void mc_ble_f4(const u8 *u32, const u8 *v32, const u8 *x16, u8 z, u8 *out16)
 *   a2 = u32, a3 = v32, a4 = x16, a5 = z, a6 = out16
 *   f4(U, V, X, Z) = AES-CMAC_X(U || V || Z) (65 bytes)
 * Locals: buf[80] at sp+0 -> frame 112.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_f4
    .align 4
    .type mc_ble_f4, @function
mc_ble_f4:
    entry   sp, 112

    LEA_SP_BC a10, 0
    mov     a11, a2
    movi    a12, 32
    call8   .Lbc_copy

    LEA_SP_BC a10, 32
    mov     a11, a3
    movi    a12, 32
    call8   .Lbc_copy

    s8i     a5, sp, 64

    mov     a10, a4
    mov     a11, sp
    movi    a12, 65
    mov     a13, a6
    call8   mc_ble_cmac
    retw.n
    .size mc_ble_f4, .-mc_ble_f4

/* ----------------------------------------------------------------------------
 * void mc_ble_f5(const u8 *w32, const u8 *n1_16, const u8 *n2_16,
 *                const u8 *a1_7, const u8 *a2_7, u8 *mackey16, u8 *ltk16)
 *   a2=w32, a3=n1, a4=n2, a5=a1, a6=a2, a7=mackey16, [sp+112]=ltk16
 * Locals (80B): t[16] at sp+0, buf[64] at sp+16 -> frame 112.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_f5
    .align 4
    .type mc_ble_f5, @function
mc_ble_f5:
    entry   sp, 112

    /* T = AES-CMAC_SALT(W) */
    movi    a10, .Lble_f5_salt
    mov     a11, a2
    movi    a12, 32
    LEA_SP_BC a13, 0
    call8   mc_ble_cmac

    /* Build 53-byte message at sp+16:
     *   [0]=counter(0), [1..4]="btle", [5..20]=n1, [21..36]=n2,
     *   [37..43]=a1, [44..50]=a2, [51..52]=0x01,0x00 */
    movi    a8, 0
    s8i     a8, sp, 16
    movi    a8, 0x62                /* 'b' */
    s8i     a8, sp, 17
    movi    a8, 0x74                /* 't' */
    s8i     a8, sp, 18
    movi    a8, 0x6c                /* 'l' */
    s8i     a8, sp, 19
    movi    a8, 0x65                /* 'e' */
    s8i     a8, sp, 20

    LEA_SP_BC a10, 21
    mov     a11, a3
    movi    a12, 16
    call8   .Lbc_copy

    LEA_SP_BC a10, 37
    mov     a11, a4
    movi    a12, 16
    call8   .Lbc_copy

    LEA_SP_BC a10, 53
    mov     a11, a5
    movi    a12, 7
    call8   .Lbc_copy

    LEA_SP_BC a10, 60
    mov     a11, a6
    movi    a12, 7
    call8   .Lbc_copy

    movi    a8, 1
    s8i     a8, sp, 67
    movi    a8, 0
    s8i     a8, sp, 68

    /* MacKey = AES-CMAC_T(counter=0 || ...) */
    LEA_SP_BC a10, 0
    LEA_SP_BC a11, 16
    movi    a12, 53
    mov     a13, a7
    call8   mc_ble_cmac

    /* LTK = AES-CMAC_T(counter=1 || ...) */
    movi    a8, 1
    s8i     a8, sp, 16

    LEA_SP_BC a10, 0
    LEA_SP_BC a11, 16
    movi    a12, 53
    l32i    a13, sp, 112            /* arg 7: ltk16 */
    call8   mc_ble_cmac
    retw.n
    .size mc_ble_f5, .-mc_ble_f5

/* ----------------------------------------------------------------------------
 * void mc_ble_f6(const u8 *w16, const u8 *n1_16, const u8 *n2_16,
 *                const u8 *r16, const u8 *iocap3, const u8 *a1_7,
 *                const u8 *a2_7, u8 *out16)
 *   a2=w16, a3=n1, a4=n2, a5=r16, a6=iocap3, a7=a1_7,
 *   [sp+112]=a2_7, [sp+116]=out16
 * Locals: buf[80] at sp+0 (65B msg) -> frame 112.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_f6
    .align 4
    .type mc_ble_f6, @function
mc_ble_f6:
    entry   sp, 112

    /* buf[0..15] = n1 */
    LEA_SP_BC a10, 0
    mov     a11, a3
    movi    a12, 16
    call8   .Lbc_copy

    /* buf[16..31] = n2 */
    LEA_SP_BC a10, 16
    mov     a11, a4
    movi    a12, 16
    call8   .Lbc_copy

    /* buf[32..47] = r16 */
    LEA_SP_BC a10, 32
    mov     a11, a5
    movi    a12, 16
    call8   .Lbc_copy

    /* buf[48..50] = iocap3 */
    LEA_SP_BC a10, 48
    mov     a11, a6
    movi    a12, 3
    call8   .Lbc_copy

    /* buf[51..57] = a1_7 */
    LEA_SP_BC a10, 51
    mov     a11, a7
    movi    a12, 7
    call8   .Lbc_copy

    /* buf[58..64] = a2_7 */
    LEA_SP_BC a10, 58
    l32i    a11, sp, 112            /* arg 7: a2_7 */
    movi    a12, 7
    call8   .Lbc_copy

    /* out16 = AES-CMAC_W(buf, 65) */
    mov     a10, a2
    mov     a11, sp
    movi    a12, 65
    l32i    a13, sp, 116            /* arg 8: out16 */
    call8   mc_ble_cmac
    retw.n
    .size mc_ble_f6, .-mc_ble_f6

/* ----------------------------------------------------------------------------
 * u32 mc_ble_g2(const u8 *u32, const u8 *v32, const u8 *x16, const u8 *y16)
 *   a2 = u32, a3 = v32, a4 = x16, a5 = y16
 *   Returns (AES-CMAC_X(U || V || Y) mod 2^32) mod 1,000,000 in a2.
 *   Uses pure shift-subtract mod 1,000,000 (ZERO remu/quou!).
 * Locals (96B): buf[80] at sp+0, mac[16] at sp+80 -> frame 128.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_g2
    .align 4
    .type mc_ble_g2, @function
mc_ble_g2:
    entry   sp, 128

    LEA_SP_BC a10, 0
    mov     a11, a2
    movi    a12, 32
    call8   .Lbc_copy

    LEA_SP_BC a10, 32
    mov     a11, a3
    movi    a12, 32
    call8   .Lbc_copy

    LEA_SP_BC a10, 64
    mov     a11, a5
    movi    a12, 16
    call8   .Lbc_copy

    mov     a10, a4
    mov     a11, sp
    movi    a12, 80
    LEA_SP_BC a13, 80
    call8   mc_ble_cmac

    /* Big-endian u32 from mac[12..15] (sp+92..95) */
    l8ui    a2, sp, 92
    slli    a2, a2, 8
    l8ui    a8, sp, 93
    or      a2, a2, a8
    slli    a2, a2, 8
    l8ui    a8, sp, 94
    or      a2, a2, a8
    slli    a2, a2, 8
    l8ui    a8, sp, 95
    or      a2, a2, a8

    /* Shift-subtract mod 1,000,000:
     * 1,000,000 << 12 = 4,096,000,000 = 0xF4240000 (< 2^32).
     * 13 iterations reduce any u32 to [0, 999,999]. */
    movi    a8, 0xF4240000
    movi    a9, 13
.Lg2_mod_loop:
    bltu    a2, a8, .Lg2_mod_skip
    sub     a2, a2, a8
.Lg2_mod_skip:
    srli    a8, a8, 1
    addi    a9, a9, -1
    bnez    a9, .Lg2_mod_loop
    retw.n
    .size mc_ble_g2, .-mc_ble_g2

/* ----------------------------------------------------------------------------
 * void mc_ble_ah(const u8 *irk16, const u8 *prand3, u8 *hash3)
 *   a2 = irk16 (spec BE order), a3 = prand3 (3B BE), a4 = hash3 (3B BE)
 * Locals (192B): rk[176] at sp+0, block[16] at sp+176 -> frame 224.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_ah
    .align 4
    .type mc_ble_ah, @function
mc_ble_ah:
    entry   sp, 224

    mov     a10, a2
    mov     a11, sp
    call8   mc_aes128_expand_key

    LEA_SP_BC a8, 176
    movi    a9, 0
    s32i    a9, a8, 0
    s32i    a9, a8, 4
    s32i    a9, a8, 8
    s32i    a9, a8, 12

    l8ui    a9, a3, 0
    s8i     a9, a8, 13
    l8ui    a9, a3, 1
    s8i     a9, a8, 14
    l8ui    a9, a3, 2
    s8i     a9, a8, 15

    mov     a10, sp
    LEA_SP_BC a11, 176
    call8   mc_aes128_encrypt_block

    LEA_SP_BC a8, 176
    l8ui    a9, a8, 13
    s8i     a9, a4, 0
    l8ui    a9, a8, 14
    s8i     a9, a4, 1
    l8ui    a9, a8, 15
    s8i     a9, a4, 2
    retw.n
    .size mc_ble_ah, .-mc_ble_ah

/* ----------------------------------------------------------------------------
 * u32 mc_ble_rpa_resolves(const u8 *irk16_air, const u8 *addr6_air)
 *   a2 = irk16 (on-the-air LE order), a3 = addr6 (on-the-air LE order)
 *   Returns 1 if addr6 is a valid RPA resolving with irk16, 0 otherwise.
 * Locals (32B): irk_be[16] at sp+0, prand[4] at sp+16, hash[4] at sp+20
 * Frame: 32 + 32 = 64.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_rpa_resolves
    .align 4
    .type mc_ble_rpa_resolves, @function
mc_ble_rpa_resolves:
    entry   sp, 64

    /* prand = [addr6[5], addr6[4], addr6[3]]; require (prand[0] & 0xC0) == 0x40 */
    l8ui    a8, a3, 5
    extui   a9, a8, 6, 2
    bnei    a9, 1, .Lrpa_fail

    s8i     a8, sp, 16
    l8ui    a8, a3, 4
    s8i     a8, sp, 17
    l8ui    a8, a3, 3
    s8i     a8, sp, 18

    /* Reverse irk16_air -> irk_be at sp+0..15 */
    mov     a8, sp
    addi    a9, a2, 15
    movi    a10, 16
.Lrpa_rev:
    l8ui    a11, a9, 0
    s8i     a11, a8, 0
    addi    a8, a8, 1
    addi    a9, a9, -1
    addi    a10, a10, -1
    bnez    a10, .Lrpa_rev

    /* hash3 = ah(irk_be, prand) */
    mov     a10, sp
    LEA_SP_BC a11, 16
    LEA_SP_BC a12, 20
    call8   mc_ble_ah

    /* Constant-time check hash == [addr6[2], addr6[1], addr6[0]] */
    l8ui    a8, sp, 20
    l8ui    a9, a3, 2
    xor     a4, a8, a9
    l8ui    a8, sp, 21
    l8ui    a9, a3, 1
    xor     a8, a8, a9
    or      a4, a4, a8
    l8ui    a8, sp, 22
    l8ui    a9, a3, 0
    xor     a8, a8, a9
    or      a4, a4, a8

    bnez    a4, .Lrpa_fail
    movi    a2, 1
    retw.n

.Lrpa_fail:
    movi    a2, 0
    retw.n
    .size mc_ble_rpa_resolves, .-mc_ble_rpa_resolves
