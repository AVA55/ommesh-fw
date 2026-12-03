/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (QEMU Linux-Xtensa) BLE Host Test Suite
 *
 * Links REAL:
 *   arch/xtensa/crypto/aes128.S
 *   arch/xtensa/ble/p256.S
 *   arch/xtensa/ble/ble_crypto.S
 *   arch/xtensa/ble/att_smp.S
 *
 * Syscalls (Xtensa Linux ABI):
 *   __NR_write = 13  (a2=13, a6=fd, a3=buf, a4=len)
 *   __NR_exit  = 118 (a2=118, a6=code)
 *
 * Tests:
 *   1. P-256 Bluetooth Core Spec v5.3 Vol 2 Part G §7.1.2 Set 1 & Set 2 + DEBUG reject
 *   2. P-256 edge/security: (n-1)G == -G, d==0, d>=N, infinity, off-curve, >=P, own pubkey
 *   3. RFC 4493 AES-CMAC (0B, 16B, 40B) sharing aes128.S S-box
 *   4. BLE Appendix D toolbox: f4, f5 (MacKey + LTK), f6, g2 (mod 1,000,000), ah, rpa_resolves
 *   5. ATT/GATT Nordic UART Service discovery, MTU exchange, auth gating
 *   6. Full 20-round SMP LESC Passkey handshake + authenticated NUS RX/TX/CCCD/Notify
 *   7. 4-bond table + IRK RPA matching + FIFO eviction
 *   8. SMP rejections + 3-failure exponential lockout backoff (60s -> 120s -> ... -> 3600s)
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

/* BleHost offsets matching arch/xtensa/ble/att_smp.S */
.equ BLE_OFF_AUTH,              14
.equ BLE_OFF_MTU,               16
.equ BLE_OFF_CCCD,              18
.equ BLE_OFF_BOND_COUNT,        30
.equ BLE_OFF_FAIL_COUNT,        32
.equ BLE_OFF_LOCKOUT_UNTIL,     36
.equ BLE_OFF_LTK,               220
.equ BLE_OFF_RX_LEN,            252
.equ BLE_OFF_RX_BUF,            256
.equ BLE_HOST_SIZE,             640

    .section .rodata
    .align 4

/* --- Test status messages --- */
str_p1: .ascii "PASS p256_bt_spec_set1_set2_and_debug_reject\n"
    .equ len_p1, . - str_p1
str_p2: .ascii "PASS p256_order_and_security_rejects\n"
    .equ len_p2, . - str_p2
str_p3: .ascii "PASS ble_cmac_rfc4493\n"
    .equ len_p3, . - str_p3
str_p4: .ascii "PASS ble_toolbox_f4_f5_f6_g2_ah_rpa\n"
    .equ len_p4, . - str_p4
str_p5: .ascii "PASS att_nus_discovery_and_auth_gate\n"
    .equ len_p5, . - str_p5
str_p6: .ascii "PASS smp_lesc_20round_passkey_and_nus_io\n"
    .equ len_p6, . - str_p6
str_p7: .ascii "PASS ble_4bond_irk_rpa_and_eviction\n"
    .equ len_p7, . - str_p7
str_p8: .ascii "PASS smp_lockout_backoff_60s_to_3600s\n"
    .equ len_p8, . - str_p8
str_all: .ascii "ALL XTENSA BLE TESTS PASSED\n"
    .equ len_all, . - str_all
str_fail: .ascii "FAIL ble test!\n"
    .equ len_fail, . - str_fail

/* --- Golden Vectors from tools/vectors_phase2.json --- */
    .align 4
/* P-256 Set 1 (A is Bluetooth DEBUG_PUBLIC_KEY) */
vec_p256_sk_a:
    .byte 0x3f,0x49,0xf6,0xd4,0xa3,0xc5,0x5f,0x38,0x74,0xc9,0xb3,0xe3,0xd2,0x10,0x3f,0x50
    .byte 0x4a,0xff,0x60,0x7b,0xeb,0x40,0xb7,0x99,0x58,0x99,0xb8,0xa6,0xcd,0x3c,0x1a,0xbd
vec_p256_pk_a:
    .byte 0x20,0xb0,0x03,0xd2,0xf2,0x97,0xbe,0x2c,0x5e,0x2c,0x83,0xa7,0xe9,0xf9,0xa5,0xb9
    .byte 0xef,0xf4,0x91,0x11,0xac,0xf4,0xfd,0xdb,0xcc,0x03,0x01,0x48,0x0e,0x35,0x9d,0xe6
    .byte 0xdc,0x80,0x9c,0x49,0x65,0x2a,0xeb,0x6d,0x63,0x32,0x9a,0xbf,0x5a,0x52,0x15,0x5c
    .byte 0x76,0x63,0x45,0xc2,0x8f,0xed,0x30,0x24,0x74,0x1c,0x8e,0xd0,0x15,0x89,0xd2,0x8b
vec_p256_sk_b:
    .byte 0x55,0x18,0x8b,0x3d,0x32,0xf6,0xbb,0x9a,0x90,0x0a,0xfc,0xfb,0xee,0xd4,0xe7,0x2a
    .byte 0x59,0xcb,0x9a,0xc2,0xf1,0x9d,0x7c,0xfb,0x6b,0x4f,0xdd,0x49,0xf4,0x7f,0xc5,0xfd
vec_p256_pk_b:
    .byte 0x1e,0xa1,0xf0,0xf0,0x1f,0xaf,0x1d,0x96,0x09,0x59,0x22,0x84,0xf1,0x9e,0x4c,0x00
    .byte 0x47,0xb5,0x8a,0xfd,0x86,0x15,0xa6,0x9f,0x55,0x90,0x77,0xb2,0x2f,0xaa,0xa1,0x90
    .byte 0x4c,0x55,0xf3,0x3e,0x42,0x9d,0xad,0x37,0x73,0x56,0x70,0x3a,0x9a,0xb8,0x51,0x60
    .byte 0x47,0x2d,0x11,0x30,0xe2,0x8e,0x36,0x76,0x5f,0x89,0xaf,0xf9,0x15,0xb1,0x21,0x4a
vec_p256_dhkey:
    .byte 0xec,0x02,0x34,0xa3,0x57,0xc8,0xad,0x05,0x34,0x10,0x10,0xa6,0x0a,0x39,0x7d,0x9b
    .byte 0x99,0x79,0x6b,0x13,0xb4,0xf8,0x66,0xf1,0x86,0x8d,0x34,0xf3,0x73,0xbf,0xa6,0x98

/* P-256 Set 2 */
vec_set2_sk_a:
    .byte 0x06,0xa5,0x16,0x69,0x3c,0x9a,0xa3,0x1a,0x60,0x84,0x54,0x5d,0x0c,0x5d,0xb6,0x41
    .byte 0xb4,0x85,0x72,0xb9,0x72,0x03,0xdd,0xff,0xb7,0xac,0x73,0xf7,0xd0,0x45,0x76,0x63
vec_set2_pk_a:
    .byte 0x2c,0x31,0xa4,0x7b,0x57,0x79,0x80,0x9e,0xf4,0x4c,0xb5,0xea,0xaf,0x5c,0x3e,0x43
    .byte 0xd5,0xf8,0xfa,0xad,0x4a,0x87,0x94,0xcb,0x98,0x7e,0x9b,0x03,0x74,0x5c,0x78,0xdd
    .byte 0x91,0x95,0x12,0x18,0x38,0x98,0xdf,0xbe,0xcd,0x52,0xe2,0x40,0x8e,0x43,0x87,0x1f
    .byte 0xd0,0x21,0x10,0x91,0x17,0xbd,0x3e,0xd4,0xea,0xf8,0x43,0x77,0x43,0x71,0x5d,0x4f
vec_set2_sk_b:
    .byte 0x52,0x9a,0xa0,0x67,0x0d,0x72,0xcd,0x64,0x97,0x50,0x2e,0xd4,0x73,0x50,0x2b,0x03
    .byte 0x7e,0x88,0x03,0xb5,0xc6,0x08,0x29,0xa5,0xa3,0xca,0xa2,0x19,0x50,0x55,0x30,0xba
vec_set2_pk_b:
    .byte 0xf4,0x65,0xe4,0x3f,0xf2,0x3d,0x3f,0x1b,0x9d,0xc7,0xdf,0xc0,0x4d,0xa8,0x75,0x81
    .byte 0x84,0xdb,0xc9,0x66,0x20,0x47,0x96,0xec,0xcf,0x0d,0x6c,0xf5,0xe1,0x65,0x00,0xcc
    .byte 0x02,0x01,0xd0,0x48,0xbc,0xbb,0xd8,0x99,0xee,0xef,0xc4,0x24,0x16,0x4e,0x33,0xc2
    .byte 0x01,0xc2,0xb0,0x10,0xca,0x6b,0x4d,0x43,0xa8,0xa1,0x55,0xca,0xd8,0xec,0xb2,0x79
vec_set2_dhkey:
    .byte 0xab,0x85,0x84,0x3a,0x2f,0x6d,0x88,0x3f,0x62,0xe5,0x68,0x4b,0x38,0xe3,0x07,0x33
    .byte 0x5f,0xe6,0xe1,0x94,0x5e,0xcd,0x19,0x60,0x41,0x05,0xc6,0xf2,0x32,0x21,0xeb,0x69

/* n - 1, n, p, -G (BE) */
vec_n_minus_1:
    .byte 0xff,0xff,0xff,0xff,0x00,0x00,0x00,0x00,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff
    .byte 0xbc,0xe6,0xfa,0xad,0xa7,0x17,0x9e,0x84,0xf3,0xb9,0xca,0xc2,0xfc,0x63,0x25,0x50
vec_n_be:
    .byte 0xff,0xff,0xff,0xff,0x00,0x00,0x00,0x00,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff
    .byte 0xbc,0xe6,0xfa,0xad,0xa7,0x17,0x9e,0x84,0xf3,0xb9,0xca,0xc2,0xfc,0x63,0x25,0x51
vec_neg_g_be:
    /* Gx */
    .byte 0x6b,0x17,0xd1,0xf2,0xe1,0x2c,0x42,0x47,0xf8,0xbc,0xe6,0xe5,0x63,0xa4,0x40,0xf2
    .byte 0x77,0x03,0x7d,0x81,0x2d,0xeb,0x33,0xa0,0xf4,0xa1,0x39,0x45,0xd8,0x98,0xc2,0x96
    /* p - Gy = FFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF - 4FE342E2...37BF51F5 */
    .byte 0xb0,0x1c,0xbd,0x1c,0x01,0xe5,0x80,0x65,0x71,0x18,0x14,0xb5,0x83,0xf0,0x61,0xe9
    .byte 0xd4,0x31,0xcc,0xa9,0x94,0xce,0xa1,0x31,0x34,0x49,0xbf,0x97,0xc8,0x40,0xae,0x0a
vec_p_be:
    .byte 0xff,0xff,0xff,0xff,0x00,0x00,0x00,0x01,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff
vec_zero64:
    .fill 64, 1, 0
vec_ff32:
    .fill 32, 1, 0xff

/* CMAC RFC 4493 */
vec_cmac_k:
    .byte 0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c
vec_cmac_m40:
    .byte 0x6b,0xc1,0xbe,0xe2,0x2e,0x40,0x9f,0x96,0xe9,0x3d,0x7e,0x11,0x73,0x93,0x17,0x2a
    .byte 0xae,0x2d,0x8a,0x57,0x1e,0x03,0xac,0x9c,0x9e,0xb7,0x6f,0xac,0x45,0xaf,0x8e,0x51
    .byte 0x30,0xc8,0x1c,0x46,0xa3,0x5c,0xe4,0x11
vec_cmac_m0_exp:
    .byte 0xbb,0x1d,0x69,0x29,0xe9,0x59,0x37,0x28,0x7f,0xa3,0x7d,0x12,0x9b,0x75,0x67,0x46
vec_cmac_m16_exp:
    .byte 0x07,0x0a,0x16,0xb4,0x6b,0x4d,0x41,0x44,0xf7,0x9b,0xdd,0x9d,0xd0,0x4a,0x28,0x7c
vec_cmac_m40_exp:
    .byte 0xdf,0xa6,0x67,0x47,0xde,0x9a,0xe6,0x30,0x30,0xca,0x32,0x61,0x14,0x97,0xc8,0x27

/* BLE Appendix D.2 - D.7 */
vec_f4_u:
    .byte 0x20,0xb0,0x03,0xd2,0xf2,0x97,0xbe,0x2c,0x5e,0x2c,0x83,0xa7,0xe9,0xf9,0xa5,0xb9
    .byte 0xef,0xf4,0x91,0x11,0xac,0xf4,0xfd,0xdb,0xcc,0x03,0x01,0x48,0x0e,0x35,0x9d,0xe6
vec_f4_v:
    .byte 0x55,0x18,0x8b,0x3d,0x32,0xf6,0xbb,0x9a,0x90,0x0a,0xfc,0xfb,0xee,0xd4,0xe7,0x2a
    .byte 0x59,0xcb,0x9a,0xc2,0xf1,0x9d,0x7c,0xfb,0x6b,0x4f,0xdd,0x49,0xf4,0x7f,0xc5,0xfd
vec_f4_x:
    .byte 0xd5,0xcb,0x84,0x54,0xd1,0x77,0x73,0x3e,0xff,0xff,0xb2,0xec,0x71,0x2b,0xae,0xab
vec_f4_exp:
    .byte 0xf2,0xc9,0x16,0xf1,0x07,0xa9,0xbd,0x1c,0xf1,0xed,0xa1,0xbe,0xa9,0x74,0x87,0x2d

vec_f5_n2:
    .byte 0xa6,0xe8,0xe7,0xcc,0x25,0xa7,0x5f,0x6e,0x21,0x65,0x83,0xf7,0xff,0x3d,0xc4,0xcf
vec_f5_a1:
    .byte 0x00,0x56,0x12,0x37,0x37,0xbf,0xce
vec_f5_a2:
    .byte 0x00,0xa7,0x13,0x70,0x2d,0xcf,0xc1
vec_f5_mk_exp:
    .byte 0x29,0x65,0xf1,0x76,0xa1,0x08,0x4a,0x02,0xfd,0x3f,0x6a,0x20,0xce,0x63,0x6e,0x20
vec_f5_ltk_exp:
    .byte 0x69,0x86,0x79,0x11,0x69,0xd7,0xcd,0x23,0x98,0x05,0x22,0xb5,0x94,0x75,0x0a,0x38

vec_f6_r:
    .byte 0x12,0xa3,0x34,0x3b,0xb4,0x53,0xbb,0x54,0x08,0xda,0x42,0xd2,0x0c,0x2d,0x0f,0xc8
vec_f6_iocap:
    .byte 0x01,0x01,0x02
vec_f6_exp:
    .byte 0xe3,0xc4,0x73,0x98,0x9c,0xd0,0xe8,0xc5,0xd2,0x6c,0x0b,0x09,0xda,0x95,0x8f,0x61

vec_ah_k:
    .byte 0xec,0x02,0x34,0xa3,0x57,0xc8,0xad,0x05,0x34,0x10,0x10,0xa6,0x0a,0x39,0x7d,0x9b
vec_ah_k_air:
    .byte 0x9b,0x7d,0x39,0x0a,0xa6,0x10,0x10,0x34,0x05,0xad,0xc8,0x57,0xa3,0x34,0x02,0xec
vec_ah_r:
    .byte 0x70,0x81,0x94
vec_ah_exp:
    .byte 0x0d,0xfb,0xaa
vec_rpa_ok:
    .byte 0xaa,0xfb,0x0d,0x94,0x81,0x70
vec_rpa_bad:
    .byte 0xab,0xfb,0x0d,0x94,0x81,0x70
vec_rpa_static:
    .byte 0xaa,0xfb,0x0d,0x94,0x81,0xf0

/* ATT test PDUs & expected replies */
att_req_rbg1:    .byte 0x10, 0x01, 0x00, 0xFF, 0xFF, 0x00, 0x28
att_exp_rbg1:    .byte 0x11, 0x06, 0x01, 0x00, 0x05, 0x00, 0x00, 0x18, 0x06, 0x00, 0x06, 0x00, 0x01, 0x18
att_req_rbg7:    .byte 0x10, 0x07, 0x00, 0xFF, 0xFF, 0x00, 0x28
att_exp_rbg7:
    .byte 0x11, 0x14, 0x07, 0x00, 0xFF, 0xFF
    .byte 0x9E, 0xCA, 0xDC, 0x24, 0x0E, 0xE5, 0xA9, 0xE0
    .byte 0x93, 0xF3, 0xA3, 0xB5, 0x01, 0x00, 0x40, 0x6E
att_req_mtu:     .byte 0x02, 0x05, 0x02
att_exp_mtu:     .byte 0x03, 0xFB, 0x00
att_req_rbt_nus: .byte 0x08, 0x07, 0x00, 0xFF, 0xFF, 0x03, 0x28
att_req_fi_cccd: .byte 0x04, 0x0C, 0x00, 0xFF, 0xFF
att_exp_fi_cccd: .byte 0x05, 0x01, 0x0C, 0x00, 0x02, 0x29
att_req_rd_name: .byte 0x0A, 0x03, 0x00
att_exp_rd_name: .byte 0x0B, 'M','e','s','h','C','o','r','e','-','A','S','M'
att_req_wr_cccd: .byte 0x12, 0x0C, 0x00, 0x01, 0x00
att_exp_err_auth_cccd: .byte 0x01, 0x12, 0x0C, 0x00, 0x05
att_req_wr_rx:   .byte 0x12, 0x09, 0x00, 0xDE, 0xAD, 0xBE, 0xEF
att_req_wcmd_rx: .byte 0x52, 0x09, 0x00, 0x11, 0x22
att_exp_rx_wr:   .byte 0xDE, 0xAD, 0xBE, 0xEF
att_exp_rx_cmd:  .byte 0x11, 0x22
att_ntf_payload: .byte 'H','I','!'
att_exp_ntf:     .byte 0x1B, 0x0B, 0x00, 'H','I','!'

/* SMP test PDUs & peer/local addresses */
local_addr:      .byte 0x11, 0x22, 0x33, 0x44, 0x55, 0xC6
peer_addr_air:   .byte 0x66, 0x55, 0x44, 0x33, 0x22, 0x5A
peer_id_addr:    .byte 0x01, 0x02, 0x03, 0x04, 0x05, 0x06
peer_irk_air:    .byte 0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6, 0x07, 0x18
                 .byte 0x29, 0x3A, 0x4B, 0x5C, 0x6D, 0x7E, 0x8F, 0x90
smp_req_valid:   .byte 0x01, 0x04, 0x00, 0x0D, 0x10, 0x02, 0x02
smp_rsp_exp:     .byte 0x02, 0x00, 0x00, 0x0D, 0x10, 0x02, 0x02
smp_req_legacy:  .byte 0x01, 0x04, 0x00, 0x05, 0x10, 0x02, 0x02
smp_iocap_req:   .byte 0x0D, 0x00, 0x04
smp_iocap_rsp:   .byte 0x0D, 0x00, 0x00

/* --- Scratch Buffers in .bss --- */
    .section .bss
    .align 4
ble_host:       .space BLE_HOST_SIZE
buf_pub:        .space 64
buf_pub2:       .space 64
buf_dh1:        .space 32
buf_dh2:        .space 32
buf_out16:      .space 16
buf_out16_b:    .space 16
buf_pdu_in:     .space 128
buf_pdu_out:    .space 256
/* Simulated Central state for SMP test */
cent_dev_pub:   .space 64
cent_dhkey:     .space 32
cent_na:        .space 16
cent_nb:        .space 16
cent_confirm:   .space 16
cent_mackey:    .space 16
cent_ltk:       .space 16
cent_ltk_le:    .space 16
cent_r:         .space 16
cent_ea:        .space 16
cent_eb:        .space 16
cent_a1:        .space 8
cent_a2:        .space 8
buf_rpa:        .space 8
buf_tmp_addr:   .space 8
buf_tmp_ltk:    .space 16
buf_tmp_irk:    .space 16

    .text

/* Weak fallback so aes128.S links cleanly when sha256.S is omitted; overridden if sha256.S is linked */
    .weak mc_hmac_sha256
    .align 4
    .type mc_hmac_sha256, @function
mc_hmac_sha256:
    entry   sp, 16
    retw.n
    .size mc_hmac_sha256, .-mc_hmac_sha256

/* ----------------------------------------------------------------------------
 * _start: Linux-Xtensa entry point
 * ---------------------------------------------------------------------------- */
    .global _start
    .align 4
    .type _start, @function
_start:
    movi    a0, 0
    addi    sp, sp, -64
    call4   test_main
    movi    a2, 118                 /* __NR_exit */
    syscall
    .size _start, .-_start

/* void print_str(const u8 *buf=a2, u32 len=a3) */
    .align 4
print_str:
    entry   sp, 32
    mov     a4, a3
    mov     a3, a2
    movi    a6, 1
    movi    a2, 13                  /* __NR_write */
    syscall
    retw.n

/* u32 mem_eq(const u8 *a=a2, const u8 *b=a3, u32 len=a4) -> 1 eq, 0 neq */
    .align 4
mem_eq:
    entry   sp, 32
    movi    a5, 0
.Ltmeq_loop:
    beqz    a4, .Ltmeq_done
    l8ui    a6, a2, 0
    l8ui    a7, a3, 0
    xor     a6, a6, a7
    or      a5, a5, a6
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Ltmeq_loop
.Ltmeq_done:
    movi    a2, 0
    bnez    a5, .Ltmeq_ret
    movi    a2, 1
.Ltmeq_ret:
    retw.n

/* void mem_cpy(u8 *dst=a2, const u8 *src=a3, u32 len=a4) */
    .align 4
mem_cpy:
    entry   sp, 32
.Ltmcp_loop:
    beqz    a4, .Ltmcp_done
    l8ui    a5, a3, 0
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Ltmcp_loop
.Ltmcp_done:
    retw.n

/* void rev_cpy(u8 *dst=a2, const u8 *src=a3, u32 len=a4) */
    .align 4
rev_cpy:
    entry   sp, 32
    beqz    a4, .Ltrc_done
    add     a3, a3, a4
    addi    a3, a3, -1
.Ltrc_loop:
    l8ui    a5, a3, 0
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, -1
    addi    a4, a4, -1
    bnez    a4, .Ltrc_loop
.Ltrc_done:
    retw.n

/* ============================================================================
 * test_main -> returns 0 on PASS, nonzero step code on FAIL
 * Frame: 64 bytes (sp+0..15 reserved for outgoing 7th/8th stack args to f5/f6!)
 * ============================================================================ */
    .align 4
test_main:
    entry   sp, 64

    /* ========================================================================
     * TEST 1: P-256 Bluetooth Core Spec Set 1 & Set 2 + DEBUG_PUBLIC_KEY reject
     * ======================================================================== */
    /* Set 1: pubkey(sk_a) == pk_a */
    movi    a10, vec_p256_sk_a
    movi    a11, buf_pub
    call8   mc_p256_pubkey
    movi    a2, 10
    bnei    a10, 1, .Lfail

    movi    a10, buf_pub
    movi    a11, vec_p256_pk_a
    movi    a12, 64
    call8   mem_eq
    movi    a2, 11
    beqz    a10, .Lfail

    /* Set 1: pubkey(sk_b) == pk_b */
    movi    a10, vec_p256_sk_b
    movi    a11, buf_pub2
    call8   mc_p256_pubkey
    movi    a2, 12
    bnei    a10, 1, .Lfail

    movi    a10, buf_pub2
    movi    a11, vec_p256_pk_b
    movi    a12, 64
    call8   mem_eq
    movi    a2, 13
    beqz    a10, .Lfail

    /* Set 1: ecdh(sk_a, pk_b) == p256_dhkey */
    movi    a10, vec_p256_sk_a
    movi    a11, vec_p256_pk_b
    movi    a12, buf_dh1
    call8   mc_p256_ecdh
    movi    a2, 14
    bnei    a10, 1, .Lfail

    movi    a10, buf_dh1
    movi    a11, vec_p256_dhkey
    movi    a12, 32
    call8   mem_eq
    movi    a2, 15
    beqz    a10, .Lfail

    /* Set 1: ecdh(sk_b, pk_a=DEBUG_PUBLIC_KEY) MUST BE REJECTED (returns 0)! */
    movi    a10, vec_p256_sk_b
    movi    a11, vec_p256_pk_a
    movi    a12, buf_dh2
    call8   mc_p256_ecdh
    movi    a2, 16
    bnez    a10, .Lfail

    /* Set 2: pubkey(a), pubkey(b), symmetric ecdh */
    movi    a10, vec_set2_sk_a
    movi    a11, buf_pub
    call8   mc_p256_pubkey
    movi    a2, 17
    bnei    a10, 1, .Lfail
    movi    a10, buf_pub
    movi    a11, vec_set2_pk_a
    movi    a12, 64
    call8   mem_eq
    movi    a2, 18
    beqz    a10, .Lfail

    movi    a10, vec_set2_sk_b
    movi    a11, buf_pub2
    call8   mc_p256_pubkey
    movi    a2, 19
    bnei    a10, 1, .Lfail
    movi    a10, buf_pub2
    movi    a11, vec_set2_pk_b
    movi    a12, 64
    call8   mem_eq
    movi    a2, 20
    beqz    a10, .Lfail

    movi    a10, vec_set2_sk_a
    movi    a11, vec_set2_pk_b
    movi    a12, buf_dh1
    call8   mc_p256_ecdh
    movi    a2, 21
    bnei    a10, 1, .Lfail
    movi    a10, buf_dh1
    movi    a11, vec_set2_dhkey
    movi    a12, 32
    call8   mem_eq
    movi    a2, 22
    beqz    a10, .Lfail

    movi    a10, vec_set2_sk_b
    movi    a11, vec_set2_pk_a
    movi    a12, buf_dh2
    call8   mc_p256_ecdh
    movi    a2, 23
    bnei    a10, 1, .Lfail
    movi    a10, buf_dh2
    movi    a11, vec_set2_dhkey
    movi    a12, 32
    call8   mem_eq
    movi    a2, 24
    beqz    a10, .Lfail

    movi    a10, str_p1
    movi    a11, len_p1
    call8   print_str

    /* ========================================================================
     * TEST 2: P-256 (n-1)*G == -G & invalid scalar / point security rejections
     * ======================================================================== */
    movi    a10, vec_n_minus_1
    movi    a11, buf_pub
    call8   mc_p256_pubkey
    movi    a2, 25
    bnei    a10, 1, .Lfail
    movi    a10, buf_pub
    movi    a11, vec_neg_g_be
    movi    a12, 64
    call8   mem_eq
    movi    a2, 26
    beqz    a10, .Lfail

    /* Reject d == 0, d == N, d == 0xFF..FF */
    movi    a10, vec_zero64
    movi    a11, buf_pub
    call8   mc_p256_pubkey
    movi    a2, 27
    bnez    a10, .Lfail

    movi    a10, vec_n_be
    movi    a11, buf_pub
    call8   mc_p256_pubkey
    movi    a2, 28
    bnez    a10, .Lfail

    movi    a10, vec_ff32
    movi    a11, buf_pub
    call8   mc_p256_pubkey
    movi    a2, 29
    bnez    a10, .Lfail

    /* Reject infinity (0,0) */
    movi    a10, vec_set2_sk_a
    movi    a11, vec_zero64
    movi    a12, buf_dh1
    call8   mc_p256_ecdh
    movi    a2, 30
    bnez    a10, .Lfail

    /* Reject off-curve point (flip LSB of Y) */
    movi    a10, buf_pub
    movi    a11, vec_set2_pk_b
    movi    a12, 64
    call8   mem_cpy
    movi    a8, buf_pub
    l8ui    a9, a8, 63
    movi    a10, 1
    xor     a9, a9, a10
    s8i     a9, a8, 63
    movi    a10, vec_set2_sk_a
    movi    a11, buf_pub
    movi    a12, buf_dh1
    call8   mc_p256_ecdh
    movi    a2, 31
    bnez    a10, .Lfail

    /* Reject coordinate >= P (X = P) */
    movi    a10, buf_pub
    movi    a11, vec_p_be
    movi    a12, 32
    call8   mem_cpy
    movi    a10, vec_set2_sk_a
    movi    a11, buf_pub
    movi    a12, buf_dh1
    call8   mc_p256_ecdh
    movi    a2, 32
    bnez    a10, .Lfail

    /* Reject own public key */
    movi    a10, vec_set2_sk_a
    movi    a11, vec_set2_pk_a
    movi    a12, buf_dh1
    call8   mc_p256_ecdh
    movi    a2, 33
    bnez    a10, .Lfail

    movi    a10, str_p2
    movi    a11, len_p2
    call8   print_str

    /* ========================================================================
     * TEST 3: RFC 4493 AES-CMAC (0B, 16B, 40B)
     * ======================================================================== */
    movi    a10, vec_cmac_k
    movi    a11, vec_cmac_m40
    movi    a12, 0
    movi    a13, buf_out16
    call8   mc_ble_cmac
    movi    a10, buf_out16
    movi    a11, vec_cmac_m0_exp
    movi    a12, 16
    call8   mem_eq
    movi    a2, 40
    beqz    a10, .Lfail

    movi    a10, vec_cmac_k
    movi    a11, vec_cmac_m40
    movi    a12, 16
    movi    a13, buf_out16
    call8   mc_ble_cmac
    movi    a10, buf_out16
    movi    a11, vec_cmac_m16_exp
    movi    a12, 16
    call8   mem_eq
    movi    a2, 41
    beqz    a10, .Lfail

    movi    a10, vec_cmac_k
    movi    a11, vec_cmac_m40
    movi    a12, 40
    movi    a13, buf_out16
    call8   mc_ble_cmac
    movi    a10, buf_out16
    movi    a11, vec_cmac_m40_exp
    movi    a12, 16
    call8   mem_eq
    movi    a2, 42
    beqz    a10, .Lfail

    movi    a10, str_p3
    movi    a11, len_p3
    call8   print_str

    /* ========================================================================
     * TEST 4: BLE Appendix D Toolbox (f4, f5, f6, g2, ah, rpa_resolves)
     * ======================================================================== */
    /* f4 */
    movi    a10, vec_f4_u
    movi    a11, vec_f4_v
    movi    a12, vec_f4_x
    movi    a13, 0
    movi    a14, buf_out16
    call8   mc_ble_f4
    movi    a10, buf_out16
    movi    a11, vec_f4_exp
    movi    a12, 16
    call8   mem_eq
    movi    a2, 43
    beqz    a10, .Lfail

    /* f5 (7 args: arg 7 = ltk16 at [sp+0]) */
    movi    a8, buf_out16_b
    s32i    a8, sp, 0
    movi    a10, vec_p256_dhkey
    movi    a11, vec_f4_x           /* N1 */
    movi    a12, vec_f5_n2          /* N2 */
    movi    a13, vec_f5_a1
    movi    a14, vec_f5_a2
    movi    a15, buf_out16          /* MacKey */
    call8   mc_ble_f5

    movi    a10, buf_out16
    movi    a11, vec_f5_mk_exp
    movi    a12, 16
    call8   mem_eq
    movi    a2, 44
    beqz    a10, .Lfail

    movi    a10, buf_out16_b
    movi    a11, vec_f5_ltk_exp
    movi    a12, 16
    call8   mem_eq
    movi    a2, 45
    beqz    a10, .Lfail

    /* f6 (8 args: arg 7 = a2 at [sp+0], arg 8 = out16 at [sp+4]) */
    movi    a8, vec_f5_a2
    s32i    a8, sp, 0
    movi    a8, buf_out16
    s32i    a8, sp, 4
    movi    a10, vec_f5_mk_exp
    movi    a11, vec_f4_x           /* N1 */
    movi    a12, vec_f5_n2          /* N2 */
    movi    a13, vec_f6_r
    movi    a14, vec_f6_iocap
    movi    a15, vec_f5_a1
    call8   mc_ble_f6

    movi    a10, buf_out16
    movi    a11, vec_f6_exp
    movi    a12, 16
    call8   mem_eq
    movi    a2, 46
    beqz    a10, .Lfail

    /* g2 (Appendix D.5: 0x2f9ed5ba mod 1,000,000 == 938554) */
    movi    a10, vec_f4_u
    movi    a11, vec_f4_v
    movi    a12, vec_f4_x
    movi    a13, vec_f5_n2
    call8   mc_ble_g2
    movi    a8, 938554
    movi    a2, 47
    bne     a10, a8, .Lfail

    /* ah (Appendix D.7) */
    movi    a10, vec_ah_k
    movi    a11, vec_ah_r
    movi    a12, buf_out16
    call8   mc_ble_ah
    movi    a10, buf_out16
    movi    a11, vec_ah_exp
    movi    a12, 3
    call8   mem_eq
    movi    a2, 48
    beqz    a10, .Lfail

    /* rpa_resolves (valid, tampered, static random) */
    movi    a10, vec_ah_k_air
    movi    a11, vec_rpa_ok
    call8   mc_ble_rpa_resolves
    movi    a2, 49
    bnei    a10, 1, .Lfail

    movi    a10, vec_ah_k_air
    movi    a11, vec_rpa_bad
    call8   mc_ble_rpa_resolves
    movi    a2, 50
    bnez    a10, .Lfail

    movi    a10, vec_ah_k_air
    movi    a11, vec_rpa_static
    call8   mc_ble_rpa_resolves
    movi    a2, 51
    bnez    a10, .Lfail

    movi    a10, str_p4
    movi    a11, len_p4
    call8   print_str

    /* ========================================================================
     * TEST 5: ATT / GATT Nordic UART Service discovery & authentication gate
     * ======================================================================== */
    movi    a10, ble_host
    movi    a11, local_addr
    movi    a12, 123456
    call8   mc_ble_init

    /* READ_BY_GROUP_TYPE (1..0xFFFF) -> GAP + GATT (14B) */
    movi    a10, ble_host
    movi    a11, att_req_rbg1
    movi    a12, 7
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a8, 14
    movi    a2, 60
    bne     a10, a8, .Lfail
    movi    a10, buf_pdu_out
    movi    a11, att_exp_rbg1
    movi    a12, 14
    call8   mem_eq
    movi    a2, 61
    beqz    a10, .Lfail

    /* READ_BY_GROUP_TYPE (7..0xFFFF) -> Nordic UART Service (22B) */
    movi    a10, ble_host
    movi    a11, att_req_rbg7
    movi    a12, 7
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a8, 22
    movi    a2, 62
    bne     a10, a8, .Lfail
    movi    a10, buf_pdu_out
    movi    a11, att_exp_rbg7
    movi    a12, 22
    call8   mem_eq
    movi    a2, 63
    beqz    a10, .Lfail

    /* EXCHANGE_MTU -> [0x03, 251, 0], mtu updated to 251 */
    movi    a10, ble_host
    movi    a11, att_req_mtu
    movi    a12, 3
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a2, 64
    bnei    a10, 3, .Lfail
    movi    a10, buf_pdu_out
    movi    a11, att_exp_mtu
    movi    a12, 3
    call8   mem_eq
    movi    a2, 65
    beqz    a10, .Lfail

    /* READ_BY_TYPE (0x2803) on NUS (7..0xFFFF) -> both RX & TX chars (2 + 21*2 = 44B) */
    movi    a10, ble_host
    movi    a11, att_req_rbt_nus
    movi    a12, 7
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a8, 44
    movi    a2, 66
    bne     a10, a8, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 0
    movi    a2, 67
    movi    a10, 0x09
    bne     a9, a10, .Lfail
    l8ui    a9, a8, 1
    movi    a10, 21
    bne     a9, a10, .Lfail
    l8ui    a9, a8, 2               /* RX decl handle 8 */
    bnei    a9, 8, .Lfail
    l8ui    a9, a8, 23              /* TX decl handle 10 */
    bnei    a9, 10, .Lfail

    /* FIND_INFO on handle 12 -> CCCD (0x2902) */
    movi    a10, ble_host
    movi    a11, att_req_fi_cccd
    movi    a12, 5
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a2, 68
    bnei    a10, 6, .Lfail
    movi    a10, buf_pdu_out
    movi    a11, att_exp_fi_cccd
    movi    a12, 6
    call8   mem_eq
    movi    a2, 69
    beqz    a10, .Lfail

    /* READ Device Name (handle 3) -> [0x0B, "MeshCore-ASM"] */
    movi    a10, ble_host
    movi    a11, att_req_rd_name
    movi    a12, 3
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a8, 13
    movi    a2, 70
    bne     a10, a8, .Lfail
    movi    a10, buf_pdu_out
    movi    a11, att_exp_rd_name
    movi    a12, 13
    call8   mem_eq
    movi    a2, 71
    beqz    a10, .Lfail

    /* Unauthenticated WRITE_REQ to CCCD -> INSUFFICIENT_AUTHENTICATION (0x05) */
    movi    a10, ble_host
    movi    a11, att_req_wr_cccd
    movi    a12, 5
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a2, 72
    bnei    a10, 5, .Lfail
    movi    a10, buf_pdu_out
    movi    a11, att_exp_err_auth_cccd
    movi    a12, 5
    call8   mem_eq
    movi    a2, 73
    beqz    a10, .Lfail

    /* Notify blocked before authentication */
    movi    a10, ble_host
    movi    a11, att_ntf_payload
    movi    a12, 3
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_build_notify
    movi    a2, 74
    bnez    a10, .Lfail

    movi    a10, str_p5
    movi    a11, len_p5
    call8   print_str

    /* ========================================================================
     * TEST 6: Full 20-Round SMP LESC Passkey Handshake + Authenticated NUS I/O
     * ======================================================================== */
    movi    a10, ble_host
    movi    a11, 1                  /* random peer address */
    movi    a12, peer_addr_air
    call8   mc_ble_set_peer_addr

    /* 6.1 PAIRING_REQ -> PAIRING_RSP */
    movi    a10, ble_host
    movi    a11, 1000               /* now_ms */
    movi    a12, smp_req_valid
    movi    a13, 7
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 80
    bnei    a10, 7, .Lfail
    movi    a10, buf_pdu_out
    movi    a11, smp_rsp_exp
    movi    a12, 7
    call8   mem_eq
    movi    a2, 81
    beqz    a10, .Lfail

    /* 6.2 PUBLIC_KEY: Central sends set2_pk_a (LE air order) */
    movi    a8, buf_pdu_in
    movi    a9, SMP_OP_PUBLIC_KEY
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, vec_set2_pk_a
    movi    a12, 32
    call8   rev_cpy
    movi    a8, buf_pdu_in
    addi    a10, a8, 33
    movi    a11, vec_set2_pk_a
    addi    a11, a11, 32
    movi    a12, 32
    call8   rev_cpy

    movi    a10, ble_host
    movi    a11, 1100
    movi    a12, buf_pdu_in
    movi    a13, 65
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a8, 65
    movi    a2, 82
    bne     a10, a8, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 0
    movi    a2, 83
    bnei    a9, SMP_OP_PUBLIC_KEY, .Lfail

    /* Parse Peripheral's public key (BE) -> cent_dev_pub and compute Central DHKey */
    movi    a10, cent_dev_pub
    movi    a11, buf_pdu_out
    addi    a11, a11, 1
    movi    a12, 32
    call8   rev_cpy
    movi    a10, cent_dev_pub
    addi    a10, a10, 32
    movi    a11, buf_pdu_out
    addi    a11, a11, 33
    movi    a12, 32
    call8   rev_cpy

    movi    a10, vec_set2_sk_a
    movi    a11, cent_dev_pub
    movi    a12, cent_dhkey
    call8   mc_p256_ecdh
    movi    a2, 84
    bnei    a10, 1, .Lfail

    /* 6.3 All 20 Passkey Rounds (passkey = 123456) */
    movi    a4, 0                   /* round = 0..19 (in a4, preserved across call8!) */
.Lsmp_round_loop:
    /* Build deterministic Central nonce cent_na[i] = (round * 17 + i) */
    movi    a8, cent_na
    movi    a9, 0
.Lgen_na:
    slli    a10, a4, 4
    add     a10, a10, a4
    add     a10, a10, a9
    addi    a10, a10, 0x31
    s8i     a10, a8, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    bnei    a9, 16, .Lgen_na

    /* z = 0x80 | ((123456 >> round) & 1) -> saved in a5 across call8 */
    movi    a8, 123456
    ssr     a4
    srl     a8, a8
    extui   a8, a8, 0, 1
    movi    a9, 0x80
    or      a5, a8, a9

    /* Central confirm: Ca = f4(PKax, PKbx, Na, z) */
    movi    a10, vec_set2_pk_a
    movi    a11, cent_dev_pub
    movi    a12, cent_na
    mov     a13, a5
    movi    a14, cent_confirm
    call8   mc_ble_f4

    /* Send PAIRING_CONFIRM (0x03, flip(Ca)) */
    movi    a8, buf_pdu_in
    movi    a9, SMP_OP_PAIRING_CONFIRM
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, cent_confirm
    movi    a12, 16
    call8   rev_cpy

    movi    a10, ble_host
    movi    a11, 1200
    movi    a12, buf_pdu_in
    movi    a13, 17
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a8, 17
    movi    a2, 85
    bne     a10, a8, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 0
    movi    a2, 86
    bnei    a9, SMP_OP_PAIRING_CONFIRM, .Lfail

    /* Save Peripheral's confirm Cb (BE) in cent_confirm */
    movi    a10, cent_confirm
    movi    a11, buf_pdu_out
    addi    a11, a11, 1
    movi    a12, 16
    call8   rev_cpy

    /* Send PAIRING_RANDOM (0x04, flip(Na)) */
    movi    a8, buf_pdu_in
    movi    a9, SMP_OP_PAIRING_RANDOM
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, cent_na
    movi    a12, 16
    call8   rev_cpy

    movi    a10, ble_host
    movi    a11, 1250
    movi    a12, buf_pdu_in
    movi    a13, 17
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a8, 17
    movi    a2, 87
    bne     a10, a8, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 0
    movi    a2, 88
    bnei    a9, SMP_OP_PAIRING_RANDOM, .Lfail

    /* Extract Peripheral's Nb (BE) and verify f4(PKbx, PKax, Nb, z) == Cb */
    movi    a10, cent_nb
    movi    a11, buf_pdu_out
    addi    a11, a11, 1
    movi    a12, 16
    call8   rev_cpy

    movi    a10, cent_dev_pub
    movi    a11, vec_set2_pk_a
    movi    a12, cent_nb
    mov     a13, a5
    movi    a14, buf_out16
    call8   mc_ble_f4

    movi    a10, buf_out16
    movi    a11, cent_confirm
    movi    a12, 16
    call8   mem_eq
    movi    a2, 89
    beqz    a10, .Lfail

    addi    a4, a4, 1
    movi    a8, 20
    bltu    a4, a8, .Lsmp_round_loop

    /* 6.4 DHKEY_CHECK: Central computes f5 + f6(Ea) + f6(Eb) */
    movi    a8, cent_a1
    movi    a9, 1
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, peer_addr_air
    movi    a12, 6
    call8   rev_cpy

    movi    a8, cent_a2
    movi    a9, 1
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, local_addr
    movi    a12, 6
    call8   rev_cpy

    movi    a8, cent_ltk
    s32i    a8, sp, 0
    movi    a10, cent_dhkey
    movi    a11, cent_na
    movi    a12, cent_nb
    movi    a13, cent_a1
    movi    a14, cent_a2
    movi    a15, cent_mackey
    call8   mc_ble_f5

    /* r = [0*12, BE32(123456)] = [0*12, 0x00, 0x01, 0xE2, 0x40] */
    movi    a8, cent_r
    movi    a9, 0
    s32i    a9, a8, 0
    s32i    a9, a8, 4
    s32i    a9, a8, 8
    movi    a9, 0x00
    s8i     a9, a8, 12
    movi    a9, 0x01
    s8i     a9, a8, 13
    movi    a9, 0xE2
    s8i     a9, a8, 14
    movi    a9, 0x40
    s8i     a9, a8, 15

    /* Ea = f6(mackey, Na, Nb, r, iocap_req, a1, a2) */
    movi    a8, cent_a2
    s32i    a8, sp, 0
    movi    a8, cent_ea
    s32i    a8, sp, 4
    movi    a10, cent_mackey
    movi    a11, cent_na
    movi    a12, cent_nb
    movi    a13, cent_r
    movi    a14, smp_iocap_req
    movi    a15, cent_a1
    call8   mc_ble_f6

    /* Send DHKEY_CHECK (0x0D, flip(Ea)) */
    movi    a8, buf_pdu_in
    movi    a9, SMP_OP_DHKEY_CHECK
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, cent_ea
    movi    a12, 16
    call8   rev_cpy

    movi    a10, ble_host
    movi    a11, 2000
    movi    a12, buf_pdu_in
    movi    a13, 17
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a8, 17
    movi    a2, 90
    bne     a10, a8, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 0
    movi    a10, SMP_OP_DHKEY_CHECK
    movi    a2, 91
    bne     a9, a10, .Lfail

    /* Independently compute expected Eb and verify Peripheral's reply */
    movi    a8, cent_a1
    s32i    a8, sp, 0
    movi    a8, cent_eb
    s32i    a8, sp, 4
    movi    a10, cent_mackey
    movi    a11, cent_nb
    movi    a12, cent_na
    movi    a13, cent_r
    movi    a14, smp_iocap_rsp
    movi    a15, cent_a2
    call8   mc_ble_f6

    movi    a10, buf_out16
    movi    a11, buf_pdu_out
    addi    a11, a11, 1
    movi    a12, 16
    call8   rev_cpy

    movi    a10, buf_out16
    movi    a11, cent_eb
    movi    a12, 16
    call8   mem_eq
    movi    a2, 92
    beqz    a10, .Lfail

    /* Verify h->authenticated == 1 and h->ltk == flip(cent_ltk) */
    movi    a8, ble_host
    l8ui    a9, a8, BLE_OFF_AUTH
    movi    a2, 93
    bnei    a9, 1, .Lfail

    movi    a10, cent_ltk_le
    movi    a11, cent_ltk
    movi    a12, 16
    call8   rev_cpy

    movi    a10, ble_host + BLE_OFF_LTK
    movi    a11, cent_ltk_le
    movi    a12, 16
    call8   mem_eq
    movi    a2, 94
    beqz    a10, .Lfail

    /* 6.5 Send IDENTITY_INFORMATION (0x08) + IDENTITY_ADDRESS_INFORMATION (0x09) */
    movi    a8, buf_pdu_in
    movi    a9, 0x08
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, peer_irk_air
    movi    a12, 16
    call8   mem_cpy

    movi    a10, ble_host
    movi    a11, 2100
    movi    a12, buf_pdu_in
    movi    a13, 17
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 95
    bnez    a10, .Lfail

    movi    a8, buf_pdu_in
    movi    a9, 0x09
    s8i     a9, a8, 0
    movi    a9, 0                   /* public identity addr */
    s8i     a9, a8, 1
    addi    a10, a8, 2
    movi    a11, peer_id_addr
    movi    a12, 6
    call8   mem_cpy

    movi    a10, ble_host
    movi    a11, 2150
    movi    a12, buf_pdu_in
    movi    a13, 8
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 96
    bnez    a10, .Lfail

    /* 6.6 Authenticated ATT: enable CCCD, write RX (REQ + CMD), build Notify */
    movi    a10, ble_host
    movi    a11, att_req_wr_cccd
    movi    a12, 5
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a2, 97
    bnei    a10, 1, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 0
    movi    a10, 0x13
    bne     a9, a10, .Lfail

    movi    a10, ble_host
    movi    a11, att_req_wr_rx
    movi    a12, 7
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a2, 98
    bnei    a10, 1, .Lfail
    movi    a8, ble_host
    l32i    a9, a8, BLE_OFF_RX_LEN
    bnei    a9, 4, .Lfail
    movi    a10, ble_host + BLE_OFF_RX_BUF
    movi    a11, att_exp_rx_wr
    movi    a12, 4
    call8   mem_eq
    movi    a2, 99
    beqz    a10, .Lfail

    /* WRITE_CMD (silent) */
    movi    a10, ble_host
    movi    a11, att_req_wcmd_rx
    movi    a12, 5
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a2, 100
    bnez    a10, .Lfail
    movi    a8, ble_host
    l32i    a9, a8, BLE_OFF_RX_LEN
    bnei    a9, 2, .Lfail
    movi    a10, ble_host + BLE_OFF_RX_BUF
    movi    a11, att_exp_rx_cmd
    movi    a12, 2
    call8   mem_eq
    movi    a2, 101
    beqz    a10, .Lfail

    /* Build TX Handle Value Notification */
    movi    a10, ble_host
    movi    a11, att_ntf_payload
    movi    a12, 3
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_build_notify
    movi    a2, 102
    bnei    a10, 6, .Lfail
    movi    a10, buf_pdu_out
    movi    a11, att_exp_ntf
    movi    a12, 6
    call8   mem_eq
    movi    a2, 103
    beqz    a10, .Lfail

    movi    a10, str_p6
    movi    a11, len_p6
    call8   print_str

    /* ========================================================================
     * TEST 7: 4-Bond Table + IRK RPA Resolution + FIFO Eviction
     * ======================================================================== */
    /* Verify bond_count == 1 (updated in place by ID_INFO+ID_ADDR!) */
    movi    a8, ble_host
    l8ui    a9, a8, BLE_OFF_BOND_COUNT
    movi    a2, 110
    bnei    a9, 1, .Lfail

    /* Synthesize a brand-new RPA from peer_irk_air: prand=[0x47, 0x12, 0x34] */
    movi    a10, buf_tmp_irk
    movi    a11, peer_irk_air
    movi    a12, 16
    call8   rev_cpy                 /* IRK BE */
    movi    a8, buf_tmp_addr
    movi    a9, 0x47
    s8i     a9, a8, 0
    movi    a9, 0x12
    s8i     a9, a8, 1
    movi    a9, 0x34
    s8i     a9, a8, 2
    movi    a10, buf_tmp_irk
    movi    a11, buf_tmp_addr
    movi    a12, buf_out16
    call8   mc_ble_ah               /* hash3 in buf_out16[0..2] */

    /* Air RPA = [hash[2], hash[1], hash[0], prand[2], prand[1], prand[0]] */
    movi    a8, buf_rpa
    movi    a9, buf_out16
    l8ui    a10, a9, 2
    s8i     a10, a8, 0
    l8ui    a10, a9, 1
    s8i     a10, a8, 1
    l8ui    a10, a9, 0
    s8i     a10, a8, 2
    movi    a10, 0x34
    s8i     a10, a8, 3
    movi    a10, 0x12
    s8i     a10, a8, 4
    movi    a10, 0x47
    s8i     a10, a8, 5

    /* mc_ble_match_rpa MUST find bond slot 0! */
    movi    a10, ble_host
    movi    a11, buf_rpa
    call8   mc_ble_match_rpa
    movi    a2, 111
    bnez    a10, .Lfail

    /* Bonded peer reconnecting unencrypted -> ATT refuses with INSUFFICIENT_ENCRYPTION (0x0F)! */
    movi    a8, ble_host
    movi    a9, 0
    s8i     a9, a8, BLE_OFF_AUTH
    movi    a10, ble_host
    movi    a11, 1
    movi    a12, buf_rpa
    call8   mc_ble_set_peer_addr

    movi    a10, ble_host
    movi    a11, att_req_wr_cccd
    movi    a12, 5
    movi    a13, buf_pdu_out
    movi    a14, 256
    call8   mc_ble_handle_att
    movi    a2, 116
    bnei    a10, 5, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 4
    movi    a10, 0x0F
    movi    a2, 117
    bne     a9, a10, .Lfail

    /* Unknown RPA MUST return -1 */
    movi    a10, ble_host
    movi    a11, vec_rpa_bad
    call8   mc_ble_match_rpa
    movi    a2, 112
    bnei    a10, -1, .Lfail

    /* Add 4 more distinct bonds -> FIFO evicts slot 0 (peer_irk_air), keeps 4 newest */
    movi    a4, 1                   /* k = 1..4 */
.Ladd_bonds:
    movi    a8, buf_tmp_addr
    s8i     a4, a8, 0
    movi    a9, 0x20
    s8i     a9, a8, 1
    s8i     a9, a8, 2
    s8i     a9, a8, 3
    s8i     a9, a8, 4
    s8i     a9, a8, 5

    movi    a8, buf_tmp_ltk
    movi    a9, 16
.Lfill_b:
    s8i     a4, a8, 0
    addi    a8, a8, 1
    addi    a9, a9, -1
    bnez    a9, .Lfill_b

    movi    a10, ble_host
    movi    a11, 0
    movi    a12, buf_tmp_addr
    movi    a13, buf_tmp_ltk
    movi    a14, vec_zero64         /* zero IRK */
    call8   mc_ble_bond_store

    addi    a4, a4, 1
    bnei    a4, 5, .Ladd_bonds

    /* bond_count must be 4; original peer RPA evicted (-1); newest bond (k=4) found at slot 3 */
    movi    a8, ble_host
    l8ui    a9, a8, BLE_OFF_BOND_COUNT
    movi    a2, 113
    bnei    a9, 4, .Lfail

    movi    a10, ble_host
    movi    a11, buf_rpa
    call8   mc_ble_match_rpa
    movi    a2, 114
    bnei    a10, -1, .Lfail

    movi    a10, ble_host
    movi    a11, buf_tmp_addr       /* still holds k=4 addr */
    call8   mc_ble_match_rpa
    movi    a2, 115
    bnei    a10, 3, .Lfail

    movi    a10, str_p7
    movi    a11, len_p7
    call8   print_str

    /* ========================================================================
     * TEST 8: SMP Rejections & 3-Failure Exponential Lockout Backoff (60s..3600s)
     * ======================================================================== */
    movi    a10, ble_host
    movi    a11, local_addr
    movi    a12, 654321
    call8   mc_ble_init

    /* Failure 1 (t=1000): legacy pairing (no SC bit) -> reason 0x03, no lockout */
    movi    a10, ble_host
    movi    a11, 1000
    movi    a12, smp_req_legacy
    movi    a13, 7
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 120
    bnei    a10, 2, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 0
    bnei    a9, 0x05, .Lfail
    l8ui    a9, a8, 1
    bnei    a9, 0x03, .Lfail
    movi    a8, ble_host
    l32i    a9, a8, BLE_OFF_LOCKOUT_UNTIL
    movi    a2, 121
    bnez    a9, .Lfail

    /* Failure 2 (t=2000): valid PAIRING_REQ + DEBUG_PUBLIC_KEY -> reason 0x0B, no lockout */
    movi    a10, ble_host
    movi    a11, 2000
    movi    a12, smp_req_valid
    movi    a13, 7
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 122
    bnei    a10, 7, .Lfail

    movi    a8, buf_pdu_in
    movi    a9, SMP_OP_PUBLIC_KEY
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, vec_p256_pk_a      /* DEBUG_PUBLIC_KEY */
    movi    a12, 32
    call8   rev_cpy
    movi    a8, buf_pdu_in
    addi    a10, a8, 33
    movi    a11, vec_p256_pk_a
    addi    a11, a11, 32
    movi    a12, 32
    call8   rev_cpy

    movi    a10, ble_host
    movi    a11, 2100
    movi    a12, buf_pdu_in
    movi    a13, 65
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 123
    bnei    a10, 2, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 1
    movi    a10, 0x0B
    bne     a9, a10, .Lfail
    movi    a8, ble_host
    l32i    a9, a8, BLE_OFF_LOCKOUT_UNTIL
    movi    a2, 124
    bnez    a9, .Lfail

    /* Failure 3 (t=10000): wrong passkey in round 0 -> ConfirmValueFailed (0x04) + 60,000ms lockout! */
    movi    a10, ble_host
    movi    a11, 9000
    movi    a12, smp_req_valid
    movi    a13, 7
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 125
    bnei    a10, 7, .Lfail

    /* Send valid PUBLIC_KEY (set2_pk_a) */
    movi    a8, buf_pdu_in
    movi    a9, SMP_OP_PUBLIC_KEY
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, vec_set2_pk_a
    movi    a12, 32
    call8   rev_cpy
    movi    a8, buf_pdu_in
    addi    a10, a8, 33
    movi    a11, vec_set2_pk_a
    addi    a11, a11, 32
    movi    a12, 32
    call8   rev_cpy

    movi    a10, ble_host
    movi    a11, 9500
    movi    a12, buf_pdu_in
    movi    a13, 65
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a8, 65
    movi    a2, 131
    bne     a10, a8, .Lfail

    /* Extract device pub_x -> cent_dev_pub[0..32] */
    movi    a10, cent_dev_pub
    movi    a11, buf_pdu_out
    addi    a11, a11, 1
    movi    a12, 32
    call8   rev_cpy

    /* Commit with WRONG passkey bit (passkey=654321 has bit0=1, send z=0x80 instead of 0x81!) */
    movi    a10, vec_set2_pk_a
    movi    a11, cent_dev_pub
    movi    a12, cent_na
    movi    a13, 0x80
    movi    a14, cent_confirm
    call8   mc_ble_f4

    movi    a8, buf_pdu_in
    movi    a9, SMP_OP_PAIRING_CONFIRM
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, cent_confirm
    movi    a12, 16
    call8   rev_cpy
    movi    a10, ble_host
    movi    a11, 9800
    movi    a12, buf_pdu_in
    movi    a13, 17
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a8, 17
    movi    a2, 132
    bne     a10, a8, .Lfail

    /* Reveal nonce at t=10000 -> MUST fail with ConfirmValueFailed (0x04) & lock until 70000! */
    movi    a8, buf_pdu_in
    movi    a9, SMP_OP_PAIRING_RANDOM
    s8i     a9, a8, 0
    addi    a10, a8, 1
    movi    a11, cent_na
    movi    a12, 16
    call8   rev_cpy
    movi    a10, ble_host
    movi    a11, 10000
    movi    a12, buf_pdu_in
    movi    a13, 17
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 133
    bnei    a10, 2, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 1
    movi    a2, 134
    bnei    a9, 0x04, .Lfail
    movi    a8, ble_host
    l32i    a9, a8, BLE_OFF_LOCKOUT_UNTIL
    movi    a10, 70000
    movi    a2, 126
    bne     a9, a10, .Lfail

    /* At t=69999: valid PAIRING_REQ MUST be refused with Repeated Attempts (0x09)! */
    movi    a10, ble_host
    movi    a11, 69999
    movi    a12, smp_req_valid
    movi    a13, 7
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 127
    bnei    a10, 2, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 1
    movi    a10, 0x09
    bne     a9, a10, .Lfail

    /* Failures 4..10 after each lockout expires: verify 120s, 240s, 480s, 960s, 1920s, 3600s, 3600s!
     * Keep current_t in a4, expected_wait in a5, step_idx in a6 (0..6). */
    movi    a4, 70000
    movi    a5, 120000
    movi    a6, 0
.Llock_loop:
    movi    a10, ble_host
    mov     a11, a4
    movi    a12, smp_req_legacy
    movi    a13, 7
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 128
    bnei    a10, 2, .Lfail

    add     a4, a4, a5              /* expected lockout_until = prev_t + wait */
    movi    a8, ble_host
    l32i    a9, a8, BLE_OFF_LOCKOUT_UNTIL
    movi    a2, 129
    bne     a9, a4, .Lfail

    /* Verify locked 1ms before expiry */
    movi    a10, ble_host
    addi    a11, a4, -1
    movi    a12, smp_req_valid
    movi    a13, 7
    movi    a14, buf_pdu_out
    movi    a15, 256
    call8   mc_ble_handle_smp
    movi    a2, 130
    bnei    a10, 2, .Lfail
    movi    a8, buf_pdu_out
    l8ui    a9, a8, 1
    movi    a10, 0x09
    bne     a9, a10, .Lfail

    /* Next wait = min(wait * 2, 3600000) */
    slli    a5, a5, 1
    movi    a8, 3600000
    bltu    a5, a8, .Llock_w_ok
    mov     a5, a8
.Llock_w_ok:
    addi    a6, a6, 1
    bnei    a6, 7, .Llock_loop

    movi    a10, str_p8
    movi    a11, len_p8
    call8   print_str

    movi    a10, str_all
    movi    a11, len_all
    call8   print_str

    movi    a2, 0
    retw.n

.Lfail:
    mov     a4, a2                  /* preserve failure code */
    movi    a10, str_fail
    movi    a11, len_fail
    call8   print_str
    mov     a2, a4
    retw.n
