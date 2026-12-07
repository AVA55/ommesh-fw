/* ============================================================================
 * MeshCore Shared Freestanding C — BLE Security Manager Crypto Toolbox
 * Bluetooth Core Spec v5.3 [Vol 3] Part H §2.2 + RFC 4493 AES-CMAC
 * Calls arch/<isa>/crypto/aes128.S (mc_aes128_expand_key / encrypt_block).
 * ============================================================================ */
#include "mc_ble.h"

static const u8 k_f5_salt[16] = {
    0x6Cu, 0x88u, 0x83u, 0x91u, 0xAAu, 0xF5u, 0xA5u, 0x38u,
    0x60u, 0x37u, 0x0Bu, 0xDBu, 0x5Au, 0x60u, 0x83u, 0xBEu
};

static void cmac_double(u8 v[16]) {
    u8 rb = (u8)((-(v[0] >> 7)) & 0x87u);
    for (u32 i = 0; i < 15u; i++) {
        v[i] = (u8)((v[i] << 1) | (v[i + 1u] >> 7));
    }
    v[15] = (u8)((v[15] << 1) ^ rb);
}

void mc_ble_cmac(const u8 *key16, const u8 *msg, u32 msg_len, u8 *mac16) {
    u8 rk[176];
    u8 state[16], block[16], last_key[16];
    mc_aes128_expand_key(key16, rk);
    memset(state, 0, 16u);
    memset(block, 0, 16u);
    memset(last_key, 0, 16u);

    /* K1 = double(AES_K(0^128)) */
    mc_aes128_encrypt_block(rk, last_key);
    cmac_double(last_key);

    if (msg_len == 0u) {
        block[0] = 0x80u;
        cmac_double(last_key);
    } else {
        while (msg_len > 16u) {
            for (u32 i = 0; i < 16u; i++) state[i] ^= msg[i];
            mc_aes128_encrypt_block(rk, state);
            msg += 16u;
            msg_len -= 16u;
        }
        memcpy(block, msg, msg_len);
        if (msg_len < 16u) {
            block[msg_len] = 0x80u;
            cmac_double(last_key);
        }
    }

    for (u32 i = 0; i < 16u; i++) state[i] ^= (u8)(block[i] ^ last_key[i]);
    mc_aes128_encrypt_block(rk, state);
    memcpy(mac16, state, 16u);
}

void mc_ble_f4(const u8 *u32_p, const u8 *v32_p, const u8 *x16, u8 z, u8 *out16) {
    u8 m[65];
    memcpy(m, u32_p, 32u);
    memcpy(m + 32u, v32_p, 32u);
    m[64] = z;
    mc_ble_cmac(x16, m, 65u, out16);
}

void mc_ble_f5(const u8 *w32, const u8 *n1_16, const u8 *n2_16,
               const u8 *a1_7, const u8 *a2_7, u8 *mackey16, u8 *ltk16) {
    u8 t[16], m[53];
    mc_ble_cmac(k_f5_salt, w32, 32u, t);
    m[0] = 0u;
    m[1] = 'b'; m[2] = 't'; m[3] = 'l'; m[4] = 'e';
    memcpy(m + 5u,  n1_16, 16u);
    memcpy(m + 21u, n2_16, 16u);
    memcpy(m + 37u, a1_7,  7u);
    memcpy(m + 44u, a2_7,  7u);
    m[51] = 0x01u;
    m[52] = 0x00u;
    mc_ble_cmac(t, m, 53u, mackey16);
    m[0] = 1u;
    mc_ble_cmac(t, m, 53u, ltk16);
}

void mc_ble_f6(const u8 *w16, const u8 *n1_16, const u8 *n2_16,
               const u8 *r16, const u8 *iocap3, const u8 *a1_7,
               const u8 *a2_7, u8 *out16) {
    u8 m[65];
    memcpy(m + 0u,  n1_16,  16u);
    memcpy(m + 16u, n2_16,  16u);
    memcpy(m + 32u, r16,    16u);
    memcpy(m + 48u, iocap3, 3u);
    memcpy(m + 51u, a1_7,   7u);
    memcpy(m + 58u, a2_7,   7u);
    mc_ble_cmac(w16, m, 65u, out16);
}

u32 mc_ble_g2(const u8 *u32_p, const u8 *v32_p, const u8 *x16, const u8 *y16) {
    u8 m[80], mac[16];
    memcpy(m + 0u,  u32_p, 32u);
    memcpy(m + 32u, v32_p, 32u);
    memcpy(m + 64u, y16,   16u);
    mc_ble_cmac(x16, m, 80u, mac);
    return mc_umod32(mc_rd_be32(mac + 12u), 1000000u);
}

void mc_ble_ah(const u8 *irk16, const u8 *prand3, u8 *hash3) {
    u8 rk[176], block[16];
    mc_aes128_expand_key(irk16, rk);
    memset(block, 0, 13u);
    block[13] = prand3[0];
    block[14] = prand3[1];
    block[15] = prand3[2];
    mc_aes128_encrypt_block(rk, block);
    hash3[0] = block[13];
    hash3[1] = block[14];
    hash3[2] = block[15];
}

u32 mc_ble_rpa_resolves(const u8 *irk16_air, const u8 *addr6_air) {
    if ((addr6_air[5] & 0xC0u) != 0x40u) return 0u;
    u8 irk_be[16], prand[3], hash[3];
    for (u32 i = 0; i < 16u; i++) irk_be[i] = irk16_air[15u - i];
    prand[0] = addr6_air[5];
    prand[1] = addr6_air[4];
    prand[2] = addr6_air[3];
    mc_ble_ah(irk_be, prand, hash);
    u32 diff = (u32)(hash[0] ^ addr6_air[2])
             | (u32)(hash[1] ^ addr6_air[1])
             | (u32)(hash[2] ^ addr6_air[0]);
    return (diff == 0u) ? 1u : 0u;
}
