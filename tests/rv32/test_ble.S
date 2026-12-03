/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Standalone Linux-RV32 QEMU BLE Host Stack Test Suite
 *
 * Links REAL arch/rv32/crypto/aes128.S + arch/rv32/ble/{p256,ble_crypto,att_smp}.S.
 * Verifies:
 *   - NIST P-256 keygen & ECDH (Bluetooth Core Spec v5.3 Vol 2 G 7.1.2 Set 1 & Set 2)
 *   - P-256 rejections: d==0, d>=N, infinity, coords>=P, off-curve, own pubkey, DEBUG_PUBLIC_KEY
 *   - BLE SM Toolbox (Core Spec v5.3 Vol 3 H Appendix D): CMAC, f4, f5, f6, g2, ah, RPA
 *   - ATT/GATT Nordic UART Service discovery, MTU, read/blob, auth checks, RX write, TX notify
 *   - SMP LESC 20-round Passkey Entry pairing (full two-sided crypto simulation)
 *   - 4-slot LRU bond table + IRK RPA resolution
 *   - Exponential pairing lockout backoff after 3 failures (60s..3600s cap)
 *   - RV32 ILP32 callee-saved register ABI integrity
 * ============================================================================ */

    .include "meshcore_consts.inc"

/* Mirror BleHost offsets used for inspecting state in tests */
.equ BLE_OFF_PEER_TYPE,         7
.equ BLE_OFF_PEER_ADDR,         8
.equ BLE_OFF_MTU,               14
.equ BLE_OFF_CCCD,              16
.equ BLE_OFF_AUTH,              18
.equ BLE_OFF_KEYED,             19
.equ BLE_OFF_FAIL_COUNT,        52
.equ BLE_OFF_LOCKOUT_UNTIL,     56
.equ BLE_OFF_SESSION_LTK,       288
.equ BLE_OFF_RX_LEN,            336
.equ BLE_OFF_RX_BUF,            340
.equ BLE_OFF_BOND_COUNT,        520
.equ BLE_HOST_SIZE,             720

    .section .rodata.test_ble, "a", @progbits

str_pass:       .ascii "[PASS] "
str_fail:       .ascii "[FAIL] "
str_nl:         .ascii "\n"
str_ok_all:     .ascii "ALL RV32 BLE HOST TESTS PASSED\n"
str_bad_all:    .ascii "RV32 BLE HOST TESTS FAILED\n"

/* --- Test labels --- */
lbl_p256_s1_pka:    .asciz "p256_spec_set1_pk_a"
lbl_p256_s1_pkb:    .asciz "p256_spec_set1_pk_b"
lbl_p256_s1_dh:     .asciz "p256_spec_set1_ecdh_ab"
lbl_p256_rej_dbg:   .asciz "p256_reject_debug_pubkey"
lbl_p256_s2_pka:    .asciz "p256_spec_set2_pk_a"
lbl_p256_s2_pkb:    .asciz "p256_spec_set2_pk_b"
lbl_p256_s2_dhab:   .asciz "p256_spec_set2_ecdh_ab"
lbl_p256_s2_dhba:   .asciz "p256_spec_set2_ecdh_ba_symmetry"
lbl_p256_nm1:       .asciz "p256_order_n_minus_1"
lbl_p256_rej_d0:    .asciz "p256_reject_d_zero"
lbl_p256_rej_dgen:  .asciz "p256_reject_d_ge_n"
lbl_p256_rej_inf:   .asciz "p256_reject_infinity"
lbl_p256_rej_gep:   .asciz "p256_reject_coord_ge_p"
lbl_p256_rej_offc:  .asciz "p256_reject_off_curve"
lbl_p256_rej_own:   .asciz "p256_reject_own_pubkey"
lbl_cmac_0:         .asciz "ble_cmac_rfc4493_len0"
lbl_cmac_16:        .asciz "ble_cmac_rfc4493_len16"
lbl_cmac_40:        .asciz "ble_cmac_rfc4493_len40"
lbl_cmac_64:        .asciz "ble_cmac_rfc4493_len64"
lbl_f4:             .asciz "ble_f4_spec_appendix_d2"
lbl_f5:             .asciz "ble_f5_spec_appendix_d3"
lbl_f6:             .asciz "ble_f6_spec_appendix_d4"
lbl_g2:             .asciz "ble_g2_spec_appendix_d5"
lbl_ah:             .asciz "ble_ah_spec_appendix_d7"
lbl_rpa:            .asciz "ble_rpa_resolves_valid_and_rejects"
lbl_att_mtu:        .asciz "att_exchange_mtu"
lbl_att_rbg:        .asciz "att_read_by_group_nus_discovery"
lbl_att_fbtv:       .asciz "att_find_by_type_value_nus"
lbl_att_rbt:        .asciz "att_read_by_type_chars"
lbl_att_fi:         .asciz "att_find_info_cccd_and_128bit"
lbl_att_read:       .asciz "att_read_name_and_blob"
lbl_att_unauth:     .asciz "att_unauth_and_keyed_refusals"
lbl_att_rw_ntf:     .asciz "att_auth_nus_rx_write_and_tx_notify"
lbl_att_edges:      .asciz "att_oversized_rx_bad_cccd_and_tx_char"
lbl_smp_refuse:     .asciz "smp_refuse_legacy_oob_shortkey_badio"
lbl_smp_lesc:       .asciz "smp_lesc_20round_passkey_pairing_and_bond"
lbl_smp_bonds:      .asciz "smp_4bond_lru_and_irk_rpa_matching"
lbl_smp_dbg_wrong:  .asciz "smp_reject_debug_key_and_wrong_passkey"
lbl_smp_bad_dhc:    .asciz "smp_reject_tampered_dhkey_check"
lbl_smp_lockout:    .asciz "smp_exponential_lockout_60s_to_3600s_and_reset"
lbl_abi_sregs:      .asciz "rv32_abi_callee_saved_regs"

/* ============================================================================
 * Golden Test Vectors (byte-exact from tools/vectors_phase2.json)
 * ============================================================================ */
    .balign 4

/* --- P-256 Set 1 (A is Bluetooth DEBUG key pair) --- */
vec_p256_s1_ska:
    .byte 0x3f,0x49,0xf6,0xd4,0xa3,0xc5,0x5f,0x38,0x74,0xc9,0xb3,0xe3,0xd2,0x10,0x3f,0x50
    .byte 0x4a,0xff,0x60,0x7b,0xeb,0x40,0xb7,0x99,0x58,0x99,0xb8,0xa6,0xcd,0x3c,0x1a,0xbd
exp_p256_s1_pka:
    .byte 0x20,0xb0,0x03,0xd2,0xf2,0x97,0xbe,0x2c,0x5e,0x2c,0x83,0xa7,0xe9,0xf9,0xa5,0xb9
    .byte 0xef,0xf4,0x91,0x11,0xac,0xf4,0xfd,0xdb,0xcc,0x03,0x01,0x48,0x0e,0x35,0x9d,0xe6
    .byte 0xdc,0x80,0x9c,0x49,0x65,0x2a,0xeb,0x6d,0x63,0x32,0x9a,0xbf,0x5a,0x52,0x15,0x5c
    .byte 0x76,0x63,0x45,0xc2,0x8f,0xed,0x30,0x24,0x74,0x1c,0x8e,0xd0,0x15,0x89,0xd2,0x8b
vec_p256_s1_skb:
    .byte 0x55,0x18,0x8b,0x3d,0x32,0xf6,0xbb,0x9a,0x90,0x0a,0xfc,0xfb,0xee,0xd4,0xe7,0x2a
    .byte 0x59,0xcb,0x9a,0xc2,0xf1,0x9d,0x7c,0xfb,0x6b,0x4f,0xdd,0x49,0xf4,0x7f,0xc5,0xfd
exp_p256_s1_pkb:
    .byte 0x1e,0xa1,0xf0,0xf0,0x1f,0xaf,0x1d,0x96,0x09,0x59,0x22,0x84,0xf1,0x9e,0x4c,0x00
    .byte 0x47,0xb5,0x8a,0xfd,0x86,0x15,0xa6,0x9f,0x55,0x90,0x77,0xb2,0x2f,0xaa,0xa1,0x90
    .byte 0x4c,0x55,0xf3,0x3e,0x42,0x9d,0xad,0x37,0x73,0x56,0x70,0x3a,0x9a,0xb8,0x51,0x60
    .byte 0x47,0x2d,0x11,0x30,0xe2,0x8e,0x36,0x76,0x5f,0x89,0xaf,0xf9,0x15,0xb1,0x21,0x4a
exp_p256_s1_dh:
    .byte 0xec,0x02,0x34,0xa3,0x57,0xc8,0xad,0x05,0x34,0x10,0x10,0xa6,0x0a,0x39,0x7d,0x9b
    .byte 0x99,0x79,0x6b,0x13,0xb4,0xf8,0x66,0xf1,0x86,0x8d,0x34,0xf3,0x73,0xbf,0xa6,0x98

/* --- P-256 Set 2 --- */
vec_p256_s2_ska:
    .byte 0x06,0xa5,0x16,0x69,0x3c,0x9a,0xa3,0x1a,0x60,0x84,0x54,0x5d,0x0c,0x5d,0xb6,0x41
    .byte 0xb4,0x85,0x72,0xb9,0x72,0x03,0xdd,0xff,0xb7,0xac,0x73,0xf7,0xd0,0x45,0x76,0x63
exp_p256_s2_pka:
    .byte 0x2c,0x31,0xa4,0x7b,0x57,0x79,0x80,0x9e,0xf4,0x4c,0xb5,0xea,0xaf,0x5c,0x3e,0x43
    .byte 0xd5,0xf8,0xfa,0xad,0x4a,0x87,0x94,0xcb,0x98,0x7e,0x9b,0x03,0x74,0x5c,0x78,0xdd
    .byte 0x91,0x95,0x12,0x18,0x38,0x98,0xdf,0xbe,0xcd,0x52,0xe2,0x40,0x8e,0x43,0x87,0x1f
    .byte 0xd0,0x21,0x10,0x91,0x17,0xbd,0x3e,0xd4,0xea,0xf8,0x43,0x77,0x43,0x71,0x5d,0x4f
vec_p256_s2_skb:
    .byte 0x52,0x9a,0xa0,0x67,0x0d,0x72,0xcd,0x64,0x97,0x50,0x2e,0xd4,0x73,0x50,0x2b,0x03
    .byte 0x7e,0x88,0x03,0xb5,0xc6,0x08,0x29,0xa5,0xa3,0xca,0xa2,0x19,0x50,0x55,0x30,0xba
exp_p256_s2_pkb:
    .byte 0xf4,0x65,0xe4,0x3f,0xf2,0x3d,0x3f,0x1b,0x9d,0xc7,0xdf,0xc0,0x4d,0xa8,0x75,0x81
    .byte 0x84,0xdb,0xc9,0x66,0x20,0x47,0x96,0xec,0xcf,0x0d,0x6c,0xf5,0xe1,0x65,0x00,0xcc
    .byte 0x02,0x01,0xd0,0x48,0xbc,0xbb,0xd8,0x99,0xee,0xef,0xc4,0x24,0x16,0x4e,0x33,0xc2
    .byte 0x01,0xc2,0xb0,0x10,0xca,0x6b,0x4d,0x43,0xa8,0xa1,0x55,0xca,0xd8,0xec,0xb2,0x79
exp_p256_s2_dh:
    .byte 0xab,0x85,0x84,0x3a,0x2f,0x6d,0x88,0x3f,0x62,0xe5,0x68,0x4b,0x38,0xe3,0x07,0x33
    .byte 0x5f,0xe6,0xe1,0x94,0x5e,0xcd,0x19,0x60,0x41,0x05,0xc6,0xf2,0x32,0x21,0xeb,0x69

/* P-256 N, N-1, P (big-endian) and -G = (Gx, p - Gy) */
vec_p256_N_be:
    .byte 0xff,0xff,0xff,0xff,0x00,0x00,0x00,0x00,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff
    .byte 0xbc,0xe6,0xfa,0xad,0xa7,0x17,0x9e,0x84,0xf3,0xb9,0xca,0xc2,0xfc,0x63,0x25,0x51
vec_p256_Nm1_be:
    .byte 0xff,0xff,0xff,0xff,0x00,0x00,0x00,0x00,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff
    .byte 0xbc,0xe6,0xfa,0xad,0xa7,0x17,0x9e,0x84,0xf3,0xb9,0xca,0xc2,0xfc,0x63,0x25,0x50
exp_p256_negG:
    /* Gx */
    .byte 0x6b,0x17,0xd1,0xf2,0xe1,0x2c,0x42,0x47,0xf8,0xbc,0xe6,0xe5,0x63,0xa4,0x40,0xf2
    .byte 0x77,0x03,0x7d,0x81,0x2d,0xeb,0x33,0xa0,0xf4,0xa1,0x39,0x45,0xd8,0x98,0xc2,0x96
    /* p - Gy = 0xb01cbd1c 01e58065 711814b5 83f061e9 d431cca9 94cea131 3449bf97 c840ae0a */
    .byte 0xb0,0x1c,0xbd,0x1c,0x01,0xe5,0x80,0x65,0x71,0x18,0x14,0xb5,0x83,0xf0,0x61,0xe9
    .byte 0xd4,0x31,0xcc,0xa9,0x94,0xce,0xa1,0x31,0x34,0x49,0xbf,0x97,0xc8,0x40,0xae,0x0a
vec_p256_P_be:
    .byte 0xff,0xff,0xff,0xff,0x00,0x00,0x00,0x01,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff
vec_zero64:
    .fill 64, 1, 0x00
vec_ff32:
    .fill 32, 1, 0xff

/* --- BLE CMAC / f4 / f5 / f6 / g2 / ah / RPA Vectors --- */
vec_cmac_k:
    .byte 0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c
vec_cmac_m64:
    .byte 0x6b,0xc1,0xbe,0xe2,0x2e,0x40,0x9f,0x96,0xe9,0x3d,0x7e,0x11,0x73,0x93,0x17,0x2a
    .byte 0xae,0x2d,0x8a,0x57,0x1e,0x03,0xac,0x9c,0x9e,0xb7,0x6f,0xac,0x45,0xaf,0x8e,0x51
    .byte 0x30,0xc8,0x1c,0x46,0xa3,0x5c,0xe4,0x11,0xe5,0xfb,0xc1,0x19,0x1a,0x0a,0x52,0xef
    .byte 0xf6,0x9f,0x24,0x45,0xdf,0x4f,0x9b,0x17,0xad,0x2b,0x41,0x7b,0xe6,0x6c,0x37,0x10
exp_cmac_0:
    .byte 0xbb,0x1d,0x69,0x29,0xe9,0x59,0x37,0x28,0x7f,0xa3,0x7d,0x12,0x9b,0x75,0x67,0x46
exp_cmac_16:
    .byte 0x07,0x0a,0x16,0xb4,0x6b,0x4d,0x41,0x44,0xf7,0x9b,0xdd,0x9d,0xd0,0x4a,0x28,0x7c
exp_cmac_40:
    .byte 0xdf,0xa6,0x67,0x47,0xde,0x9a,0xe6,0x30,0x30,0xca,0x32,0x61,0x14,0x97,0xc8,0x27
exp_cmac_64:
    .byte 0x51,0xf0,0xbe,0xbf,0x7e,0x3b,0x9d,0x92,0xfc,0x49,0x74,0x17,0x79,0x36,0x3c,0xfe

vec_f4_u:
    .byte 0x20,0xb0,0x03,0xd2,0xf2,0x97,0xbe,0x2c,0x5e,0x2c,0x83,0xa7,0xe9,0xf9,0xa5,0xb9
    .byte 0xef,0xf4,0x91,0x11,0xac,0xf4,0xfd,0xdb,0xcc,0x03,0x01,0x48,0x0e,0x35,0x9d,0xe6
vec_f4_v:
    .byte 0x55,0x18,0x8b,0x3d,0x32,0xf6,0xbb,0x9a,0x90,0x0a,0xfc,0xfb,0xee,0xd4,0xe7,0x2a
    .byte 0x59,0xcb,0x9a,0xc2,0xf1,0x9d,0x7c,0xfb,0x6b,0x4f,0xdd,0x49,0xf4,0x7f,0xc5,0xfd
vec_n1:
    .byte 0xd5,0xcb,0x84,0x54,0xd1,0x77,0x73,0x3e,0xff,0xff,0xb2,0xec,0x71,0x2b,0xae,0xab
vec_n2:
    .byte 0xa6,0xe8,0xe7,0xcc,0x25,0xa7,0x5f,0x6e,0x21,0x65,0x83,0xf7,0xff,0x3d,0xc4,0xcf
vec_a1:
    .byte 0x00,0x56,0x12,0x37,0x37,0xbf,0xce
vec_a2:
    .byte 0x00,0xa7,0x13,0x70,0x2d,0xcf,0xc1
exp_f4_out:
    .byte 0xf2,0xc9,0x16,0xf1,0x07,0xa9,0xbd,0x1c,0xf1,0xed,0xa1,0xbe,0xa9,0x74,0x87,0x2d
exp_f5_mackey:
    .byte 0x29,0x65,0xf1,0x76,0xa1,0x08,0x4a,0x02,0xfd,0x3f,0x6a,0x20,0xce,0x63,0x6e,0x20
exp_f5_ltk:
    .byte 0x69,0x86,0x79,0x11,0x69,0xd7,0xcd,0x23,0x98,0x05,0x22,0xb5,0x94,0x75,0x0a,0x38
vec_f6_r:
    .byte 0x12,0xa3,0x34,0x3b,0xb4,0x53,0xbb,0x54,0x08,0xda,0x42,0xd2,0x0c,0x2d,0x0f,0xc8
vec_f6_iocap:
    .byte 0x01,0x01,0x02
exp_f6_out:
    .byte 0xe3,0xc4,0x73,0x98,0x9c,0xd0,0xe8,0xc5,0xd2,0x6c,0x0b,0x09,0xda,0x95,0x8f,0x61
vec_ah_k:
    .byte 0xec,0x02,0x34,0xa3,0x57,0xc8,0xad,0x05,0x34,0x10,0x10,0xa6,0x0a,0x39,0x7d,0x9b
vec_ah_k_air:
    .byte 0x9b,0x7d,0x39,0x0a,0xa6,0x10,0x10,0x34,0x05,0xad,0xc8,0x57,0xa3,0x34,0x02,0xec
vec_ah_r:
    .byte 0x70,0x81,0x94
exp_ah_out:
    .byte 0x0d,0xfb,0xaa
vec_rpa_ok1:
    .byte 0xaa,0xfb,0x0d,0x94,0x81,0x70
vec_rpa_bad1:
    .byte 0xab,0xfb,0x0d,0x94,0x81,0x70
vec_irk2_air:
    .byte 0x4d,0xf5,0x3c,0x0d,0xc9,0x7b,0xd2,0x7b,0x46,0x64,0xed,0x58,0xc1,0x58,0x39,0x8b
vec_rpa_ok2:
    .byte 0x92,0xf2,0x8f,0x84,0x72,0x4f
vec_rpa_static2:
    .byte 0x92,0xf2,0x8f,0x84,0x72,0xcf

/* --- ATT / SMP Test Data --- */
vec_dev_addr:
    .byte 0x11,0x22,0x33,0x44,0x55,0xC6
vec_peer_addr:
    .byte 0xAA,0xBB,0xCC,0xDD,0xEE,0x47
vec_nus_uuid:
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x01,0x00,0x40,0x6E
vec_nus_rx_uuid:
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x02,0x00,0x40,0x6E
vec_nus_tx_uuid:
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x03,0x00,0x40,0x6E

att_req_mtu_517:    .byte 0x02, 0x05, 0x02
att_req_mtu_5:      .byte 0x02, 0x05, 0x00
exp_att_mtu_rsp:    .byte 0x03, 0xFB, 0x00
att_req_rbg_1:      .byte 0x10, 0x01, 0x00, 0xFF, 0xFF, 0x00, 0x28
exp_att_rbg_1:      .byte 0x11, 0x06, 0x01, 0x00, 0x05, 0x00, 0x00, 0x18, 0x06, 0x00, 0x06, 0x00, 0x01, 0x18
att_req_rbg_7:      .byte 0x10, 0x07, 0x00, 0xFF, 0xFF, 0x00, 0x28
exp_att_rbg_7:      .byte 0x11, 0x14, 0x07, 0x00, 0xFF, 0xFF
                    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x01,0x00,0x40,0x6E
att_req_rbg_8:      .byte 0x10, 0x08, 0x00, 0xFF, 0xFF, 0x00, 0x28
exp_att_rbg_8:      .byte 0x01, 0x10, 0x08, 0x00, 0x0A
att_req_rbg_bad:    .byte 0x10, 0x01, 0x00, 0xFF, 0xFF, 0x01, 0x28
exp_att_rbg_bad:    .byte 0x01, 0x10, 0x01, 0x00, 0x10
att_req_fbtv_nus:   .byte 0x06, 0x01, 0x00, 0xFF, 0xFF, 0x00, 0x28
                    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x01,0x00,0x40,0x6E
exp_att_fbtv_nus:   .byte 0x07, 0x07, 0x00, 0xFF, 0xFF
att_req_rbt_gap:    .byte 0x08, 0x01, 0x00, 0x05, 0x00, 0x03, 0x28
exp_att_rbt_gap:    .byte 0x09, 0x07, 0x02, 0x00, 0x02, 0x03, 0x00, 0x00, 0x2A, 0x04, 0x00, 0x02, 0x05, 0x00, 0x01, 0x2A
att_req_rbt_rx:     .byte 0x08, 0x07, 0x00, 0xFF, 0xFF, 0x03, 0x28
exp_att_rbt_rx:     .byte 0x09, 0x15, 0x08, 0x00, 0x0C, 0x09, 0x00
                    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x02,0x00,0x40,0x6E
att_req_rbt_tx:     .byte 0x08, 0x09, 0x00, 0xFF, 0xFF, 0x03, 0x28
exp_att_rbt_tx:     .byte 0x09, 0x15, 0x0A, 0x00, 0x12, 0x0B, 0x00
                    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x03,0x00,0x40,0x6E
att_req_wr_cccd_1b: .byte 0x12, 0x0C, 0x00, 0x01
att_req_rd_rx_wo:   .byte 0x0A, 0x09, 0x00
att_req_wr_name_ro: .byte 0x12, 0x03, 0x00, 0x41
att_req_fi_12:      .byte 0x04, 0x0C, 0x00, 0xFF, 0xFF
exp_att_fi_12:      .byte 0x05, 0x01, 0x0C, 0x00, 0x02, 0x29
att_req_fi_9:       .byte 0x04, 0x09, 0x00, 0xFF, 0xFF
exp_att_fi_9:       .byte 0x05, 0x02, 0x09, 0x00
                    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x02,0x00,0x40,0x6E
att_req_rd_name:    .byte 0x0A, 0x03, 0x00
exp_att_rd_name:    .byte 0x0B
                    .ascii "MeshCore-ASM"
att_req_blob_name:  .byte 0x0C, 0x03, 0x00, 0x09, 0x00
exp_att_blob_name:  .byte 0x0D, 'A', 'S', 'M'
att_req_blob_bad:   .byte 0x0C, 0x03, 0x00, 0x0E, 0x00
exp_att_blob_bad:   .byte 0x01, 0x0C, 0x03, 0x00, 0x07
att_req_wr_cccd_on: .byte 0x12, 0x0C, 0x00, 0x01, 0x00
att_req_wr_rx:      .byte 0x12, 0x09, 0x00, 0xDE, 0xAD, 0xBE, 0xEF
att_cmd_wr_rx:      .byte 0x52, 0x09, 0x00, 0xCA, 0xFE
att_req_rd_tx:      .byte 0x0A, 0x0B, 0x00
vec_ntf_payload:    .ascii "Hi!"
exp_ntf_pdu:        .byte 0x1B, 0x0B, 0x00, 'H', 'i', '!'

smp_req_valid:      .byte 0x01, 0x04, 0x00, 0x0D, 0x10, 0x02, 0x02
exp_smp_rsp_valid:  .byte 0x02, 0x00, 0x00, 0x0D, 0x10, 0x02, 0x02
smp_req_legacy:     .byte 0x01, 0x04, 0x00, 0x05, 0x10, 0x02, 0x02
smp_req_nokbd:      .byte 0x01, 0x03, 0x00, 0x0D, 0x10, 0x02, 0x02
smp_req_shortk:     .byte 0x01, 0x04, 0x00, 0x0D, 0x07, 0x02, 0x02
smp_req_oob:        .byte 0x01, 0x04, 0x01, 0x0D, 0x10, 0x02, 0x02
smp_req_unk:        .byte 0x0F, 0x00

vec_peer_irk1:
    .byte 0x11,0x21,0x31,0x41,0x51,0x61,0x71,0x81,0x91,0xa1,0xb1,0xc1,0xd1,0xe1,0xf1,0x01
vec_peer_id1:
    .byte 0x00, 0x01,0x02,0x03,0x04,0x05,0x06

/* --- BSS Buffers --- */
    .section .bss.test_ble, "aw", @nobits
    .balign 16
ble_host:       .space BLE_HOST_SIZE
buf_a:          .space 256
buf_b:          .space 256
buf_c:          .space 256
buf_rsp:        .space 256
buf_req:        .space 256
sim_resp_pk:    .space 64
sim_dh:         .space 32
sim_na:         .space 16
sim_nb:         .space 16
sim_mk:         .space 16
sim_ltk:        .space 16
sim_ltk_air:    .space 16
sim_r:          .space 16
sim_a_peer:     .space 8
sim_a_local:    .space 8
sim_iocap:      .space 4
sim_tmp16:      .space 16
sim_tmp16_2:    .space 16

/* ============================================================================
 * Test Syscall & Helper Functions
 * ============================================================================ */
    .section .text.test_ble_helpers, "ax", @progbits

    .balign 4
sys_write:
    mv   a2, a1
    mv   a1, a0
    li   a0, 1
    li   a7, 64
    ecall
    ret

    .balign 4
print_cstr:
    addi sp, sp, -16
    sw   ra, 12(sp)
    mv   t0, a0
    li   a1, 0
.Lpc_l:
    lbu  t1, 0(t0)
    beqz t1, .Lpc_w
    addi t0, t0, 1
    addi a1, a1, 1
    j    .Lpc_l
.Lpc_w:
    call sys_write
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret

    .balign 4
mem_eq:
    li   t0, 0
.Lme_l:
    beqz a2, .Lme_d
    lbu  t1, 0(a0)
    lbu  t2, 0(a1)
    xor  t1, t1, t2
    or   t0, t0, t1
    addi a0, a0, 1
    addi a1, a1, 1
    addi a2, a2, -1
    j    .Lme_l
.Lme_d:
    seqz a0, t0
    ret

    .balign 4
t_copy:
    beqz a2, .Ltc_d
.Ltc_l:
    lbu  t0, 0(a1)
    sb   t0, 0(a0)
    addi a0, a0, 1
    addi a1, a1, 1
    addi a2, a2, -1
    bnez a2, .Ltc_l
.Ltc_d:
    ret

    .balign 4
t_rev_copy:
    beqz a2, .Ltrc_d
    add  a1, a1, a2
.Ltrc_l:
    addi a1, a1, -1
    lbu  t0, 0(a1)
    sb   t0, 0(a0)
    addi a0, a0, 1
    addi a2, a2, -1
    bnez a2, .Ltrc_l
.Ltrc_d:
    ret

/* report(const char *label, u32 pass) -- increments s11 on failure */
    .balign 4
report:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0,  8(sp)
    mv   s0, a0
    beqz a1, .Lrep_f
    la   a0, str_pass
    li   a1, 7
    call sys_write
    j    .Lrep_l
.Lrep_f:
    addi s11, s11, 1
    la   a0, str_fail
    li   a1, 7
    call sys_write
.Lrep_l:
    mv   a0, s0
    call print_cstr
    la   a0, str_nl
    li   a1, 1
    call sys_write
    lw   s0,  8(sp)
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret

/* Helper: trigger_one_smp_fail(BleHost *h, u32 now_ms) -> u32 (1 if failed with 0x0B/0x04, 0 else)
 * Sends PAIRING_REQ + off-curve PUBLIC_KEY (triggers DhKeyCheckFailed 0x0B -> counts failure!).
 */
    .balign 4
trigger_one_smp_fail:
    addi sp, sp, -32
    sw   ra, 28(sp)
    sw   s0, 24(sp)
    sw   s1, 20(sp)
    mv   s0, a0                 /* h */
    mv   s1, a1                 /* now_ms */

    /* 1. PAIRING_REQ */
    mv   a0, s0
    mv   a1, s1
    la   a2, smp_req_valid
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 7
    bne  a0, t0, .Ltf_bad

    /* 2. Send invalid PUBLIC_KEY (65 bytes: 0x0C + 64 bytes of 0x0C) -> must return [0x05, 0x0B] */
    la   t0, buf_req
    li   t1, 0x0C
    li   t2, 65
.Ltf_fill:
    sb   t1, 0(t0)
    addi t0, t0, 1
    addi t2, t2, -1
    bnez t2, .Ltf_fill

    mv   a0, s0
    mv   a1, s1
    la   a2, buf_req
    li   a3, 65
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 2
    bne  a0, t0, .Ltf_bad
    la   t0, buf_rsp
    lbu  t1, 0(t0)
    lbu  t2, 1(t0)
    li   t3, 0x05
    bne  t1, t3, .Ltf_bad
    li   t3, 0x0B
    bne  t2, t3, .Ltf_bad
    li   a0, 1
    j    .Ltf_ret
.Ltf_bad:
    li   a0, 0
.Ltf_ret:
    lw   s1, 20(sp)
    lw   s0, 24(sp)
    lw   ra, 28(sp)
    addi sp, sp, 32
    ret

/* Helper: make_rpa(const u8 *irk_air, u8 tag, u8 *rpa6_out)
 * Generates valid RPA [hash[2], hash[1], hash[0], prand[2], prand[1], prand[0]]
 */
    .balign 4
make_rpa:
    addi sp, sp, -48
    sw   ra, 44(sp)
    sw   s0, 40(sp)
    sw   s1, 36(sp)
    mv   s0, a1                 /* tag */
    mv   s1, a2                 /* rpa6_out */

    /* irk_spec -> sp+0 */
    mv   a2, a0
    mv   a0, sp
    mv   a1, a2
    li   a2, 16
    call t_rev_copy

    /* prand[3] at sp+16 = [0x40 | (tag & 0x3F), tag, 0x5A] */
    andi t0, s0, 0x3F
    ori  t0, t0, 0x40
    sb   t0, 16(sp)
    sb   s0, 17(sp)
    li   t1, 0x5A
    sb   t1, 18(sp)

    mv   a0, sp
    addi a1, sp, 16
    addi a2, sp, 20
    call mc_ble_ah

    /* rpa6_out = [hash[2], hash[1], hash[0], prand[2], prand[1], prand[0]] */
    lbu  t0, 22(sp)
    sb   t0, 0(s1)
    lbu  t0, 21(sp)
    sb   t0, 1(s1)
    lbu  t0, 20(sp)
    sb   t0, 2(s1)
    lbu  t0, 18(sp)
    sb   t0, 3(s1)
    lbu  t0, 17(sp)
    sb   t0, 4(s1)
    lbu  t0, 16(sp)
    sb   t0, 5(s1)

    lw   s1, 36(sp)
    lw   s0, 40(sp)
    lw   ra, 44(sp)
    addi sp, sp, 48
    ret

/* ============================================================================
 * Main Test Suite Entry Point (_start)
 * ============================================================================ */
    .section .text._start, "ax", @progbits
    .globl _start
    .balign 4
    .type _start, @function
_start:
    andi sp, sp, -16
    li   s11, 0                 /* fail_count */

    /* Load ABI callee-saved register sentinels s0..s10 */
    li   s0,  0x11223344
    li   s1,  0x22334455
    li   s2,  0x33445566
    li   s3,  0x44556677
    li   s4,  0x55667788
    li   s5,  0x66778899
    li   s6,  0x778899aa
    li   s7,  0x8899aabb
    li   s8,  0x99aabbcc
    li   s9,  0xaabbccdd
    li   s10, 0xbbccddee

    /* ========================================================================
     * GROUP A: NIST P-256 Keygen, ECDH & Security Rejections
     * ======================================================================== */

    /* 1. p256_spec_set1_pk_a */
    la   a0, vec_p256_s1_ska
    la   a1, buf_a
    call mc_p256_pubkey
    beqz a0, .Lt1_f
    la   a0, buf_a
    la   a1, exp_p256_s1_pka
    li   a2, 64
    call mem_eq
    j    .Lt1_r
.Lt1_f:
    li   a0, 0
.Lt1_r:
    mv   a1, a0
    la   a0, lbl_p256_s1_pka
    call report

    /* 2. p256_spec_set1_pk_b */
    la   a0, vec_p256_s1_skb
    la   a1, buf_b
    call mc_p256_pubkey
    beqz a0, .Lt2_f
    la   a0, buf_b
    la   a1, exp_p256_s1_pkb
    li   a2, 64
    call mem_eq
    j    .Lt2_r
.Lt2_f:
    li   a0, 0
.Lt2_r:
    mv   a1, a0
    la   a0, lbl_p256_s1_pkb
    call report

    /* 3. p256_spec_set1_ecdh_ab (sk_a with pk_b -> OK) */
    la   a0, vec_p256_s1_ska
    la   a1, exp_p256_s1_pkb
    la   a2, buf_c
    call mc_p256_ecdh
    beqz a0, .Lt3_f
    la   a0, buf_c
    la   a1, exp_p256_s1_dh
    li   a2, 32
    call mem_eq
    j    .Lt3_r
.Lt3_f:
    li   a0, 0
.Lt3_r:
    mv   a1, a0
    la   a0, lbl_p256_s1_dh
    call report

    /* 4. p256_reject_debug_pubkey (sk_b with pk_a=DEBUG_PUBLIC_KEY -> MUST reject!) */
    la   a0, vec_p256_s1_skb
    la   a1, exp_p256_s1_pka
    la   a2, buf_c
    call mc_p256_ecdh
    seqz a1, a0
    la   a0, lbl_p256_rej_dbg
    call report

    /* 5. p256_spec_set2_pk_a */
    la   a0, vec_p256_s2_ska
    la   a1, buf_a
    call mc_p256_pubkey
    beqz a0, .Lt5_f
    la   a0, buf_a
    la   a1, exp_p256_s2_pka
    li   a2, 64
    call mem_eq
    j    .Lt5_r
.Lt5_f:
    li   a0, 0
.Lt5_r:
    mv   a1, a0
    la   a0, lbl_p256_s2_pka
    call report

    /* 6. p256_spec_set2_pk_b */
    la   a0, vec_p256_s2_skb
    la   a1, buf_b
    call mc_p256_pubkey
    beqz a0, .Lt6_f
    la   a0, buf_b
    la   a1, exp_p256_s2_pkb
    li   a2, 64
    call mem_eq
    j    .Lt6_r
.Lt6_f:
    li   a0, 0
.Lt6_r:
    mv   a1, a0
    la   a0, lbl_p256_s2_pkb
    call report

    /* 7. p256_spec_set2_ecdh_ab */
    la   a0, vec_p256_s2_ska
    la   a1, exp_p256_s2_pkb
    la   a2, buf_c
    call mc_p256_ecdh
    beqz a0, .Lt7_f
    la   a0, buf_c
    la   a1, exp_p256_s2_dh
    li   a2, 32
    call mem_eq
    j    .Lt7_r
.Lt7_f:
    li   a0, 0
.Lt7_r:
    mv   a1, a0
    la   a0, lbl_p256_s2_dhab
    call report

    /* 8. p256_spec_set2_ecdh_ba (symmetry) */
    la   a0, vec_p256_s2_skb
    la   a1, exp_p256_s2_pka
    la   a2, buf_c
    call mc_p256_ecdh
    beqz a0, .Lt8_f
    la   a0, buf_c
    la   a1, exp_p256_s2_dh
    li   a2, 32
    call mem_eq
    j    .Lt8_r
.Lt8_f:
    li   a0, 0
.Lt8_r:
    mv   a1, a0
    la   a0, lbl_p256_s2_dhba
    call report

    /* 9. (n - 1) * G == -G = (Gx, p - Gy) */
    la   a0, vec_p256_Nm1_be
    la   a1, buf_a
    call mc_p256_pubkey
    beqz a0, .Lt9_f
    la   a0, buf_a
    la   a1, exp_p256_negG
    li   a2, 64
    call mem_eq
    j    .Lt9_r
.Lt9_f:
    li   a0, 0
.Lt9_r:
    mv   a1, a0
    la   a0, lbl_p256_nm1
    call report

    /* 10. Reject d == 0 */
    la   a0, vec_zero64
    la   a1, buf_a
    call mc_p256_pubkey
    bnez a0, .Lt10_f
    la   a0, vec_zero64
    la   a1, exp_p256_s2_pkb
    la   a2, buf_c
    call mc_p256_ecdh
    seqz a1, a0
    j    .Lt10_r
.Lt10_f:
    li   a1, 0
.Lt10_r:
    la   a0, lbl_p256_rej_d0
    call report

    /* 11. Reject d >= N (exact N and 0xFF..FF) */
    la   a0, vec_p256_N_be
    la   a1, buf_a
    call mc_p256_pubkey
    bnez a0, .Lt11_f
    la   a0, vec_ff32
    la   a1, buf_a
    call mc_p256_pubkey
    bnez a0, .Lt11_f
    la   a0, vec_p256_N_be
    la   a1, exp_p256_s2_pkb
    la   a2, buf_c
    call mc_p256_ecdh
    seqz a1, a0
    j    .Lt11_r
.Lt11_f:
    li   a1, 0
.Lt11_r:
    la   a0, lbl_p256_rej_dgen
    call report

    /* 12. Reject infinity (0, 0) */
    la   a0, vec_p256_s2_ska
    la   a1, vec_zero64
    la   a2, buf_c
    call mc_p256_ecdh
    seqz a1, a0
    la   a0, lbl_p256_rej_inf
    call report

    /* 13. Reject coords >= P (both x >= P and y >= P) */
    la   a0, buf_a
    la   a1, exp_p256_s2_pkb
    li   a2, 64
    call t_copy
    la   a0, buf_a
    la   a1, vec_p256_P_be
    li   a2, 32
    call t_copy                 /* x = P */
    la   a0, vec_p256_s2_ska
    la   a1, buf_a
    la   a2, buf_c
    call mc_p256_ecdh
    bnez a0, .Lt13_f
    la   a0, buf_a
    la   a1, exp_p256_s2_pkb
    li   a2, 64
    call t_copy
    la   a0, buf_a + 32
    la   a1, vec_p256_P_be
    li   a2, 32
    call t_copy                 /* y = P */
    la   a0, vec_p256_s2_ska
    la   a1, buf_a
    la   a2, buf_c
    call mc_p256_ecdh
    seqz a1, a0
    j    .Lt13_r
.Lt13_f:
    li   a1, 0
.Lt13_r:
    la   a0, lbl_p256_rej_gep
    call report

    /* 14. Reject off-curve point (pk_b with y LSB flipped) */
    la   a0, buf_a
    la   a1, exp_p256_s2_pkb
    li   a2, 64
    call t_copy
    la   t0, buf_a
    lbu  t1, 63(t0)
    xori t1, t1, 1
    sb   t1, 63(t0)
    la   a0, vec_p256_s2_ska
    la   a1, buf_a
    la   a2, buf_c
    call mc_p256_ecdh
    seqz a1, a0
    la   a0, lbl_p256_rej_offc
    call report

    /* 15. Reject own public key */
    la   a0, vec_p256_s2_ska
    la   a1, exp_p256_s2_pka
    la   a2, buf_c
    call mc_p256_ecdh
    seqz a1, a0
    la   a0, lbl_p256_rej_own
    call report

    /* ========================================================================
     * GROUP B: BLE SM Cryptographic Toolbox (Appendix D Vectors)
     * ======================================================================== */

    /* 16. AES-CMAC len=0 */
    la   a0, vec_cmac_k
    la   a1, vec_cmac_m64
    li   a2, 0
    la   a3, buf_a
    call mc_ble_cmac
    la   a0, buf_a
    la   a1, exp_cmac_0
    li   a2, 16
    call mem_eq
    mv   a1, a0
    la   a0, lbl_cmac_0
    call report

    /* 17. AES-CMAC len=16 */
    la   a0, vec_cmac_k
    la   a1, vec_cmac_m64
    li   a2, 16
    la   a3, buf_a
    call mc_ble_cmac
    la   a0, buf_a
    la   a1, exp_cmac_16
    li   a2, 16
    call mem_eq
    mv   a1, a0
    la   a0, lbl_cmac_16
    call report

    /* 18. AES-CMAC len=40 */
    la   a0, vec_cmac_k
    la   a1, vec_cmac_m64
    li   a2, 40
    la   a3, buf_a
    call mc_ble_cmac
    la   a0, buf_a
    la   a1, exp_cmac_40
    li   a2, 16
    call mem_eq
    mv   a1, a0
    la   a0, lbl_cmac_40
    call report

    /* 19. AES-CMAC len=64 */
    la   a0, vec_cmac_k
    la   a1, vec_cmac_m64
    li   a2, 64
    la   a3, buf_a
    call mc_ble_cmac
    la   a0, buf_a
    la   a1, exp_cmac_64
    li   a2, 16
    call mem_eq
    mv   a1, a0
    la   a0, lbl_cmac_64
    call report

    /* 20. f4 (Appendix D.2) */
    la   a0, vec_f4_u
    la   a1, vec_f4_v
    la   a2, vec_n1
    li   a3, 0
    la   a4, buf_a
    call mc_ble_f4
    la   a0, buf_a
    la   a1, exp_f4_out
    li   a2, 16
    call mem_eq
    mv   a1, a0
    la   a0, lbl_f4
    call report

    /* 21. f5 (Appendix D.3) */
    la   a0, exp_p256_s1_dh
    la   a1, vec_n1
    la   a2, vec_n2
    la   a3, vec_a1
    la   a4, vec_a2
    la   a5, buf_a
    la   a6, buf_b
    call mc_ble_f5
    la   a0, buf_a
    la   a1, exp_f5_mackey
    li   a2, 16
    call mem_eq
    beqz a0, .Lt21_f
    la   a0, buf_b
    la   a1, exp_f5_ltk
    li   a2, 16
    call mem_eq
    j    .Lt21_r
.Lt21_f:
    li   a0, 0
.Lt21_r:
    mv   a1, a0
    la   a0, lbl_f5
    call report

    /* 22. f6 (Appendix D.4) */
    la   a0, exp_f5_mackey
    la   a1, vec_n1
    la   a2, vec_n2
    la   a3, vec_f6_r
    la   a4, vec_f6_iocap
    la   a5, vec_a1
    la   a6, vec_a2
    la   a7, buf_a
    call mc_ble_f6
    la   a0, buf_a
    la   a1, exp_f6_out
    li   a2, 16
    call mem_eq
    mv   a1, a0
    la   a0, lbl_f6
    call report

    /* 23. g2 (Appendix D.5 -> 938554) */
    la   a0, vec_f4_u
    la   a1, vec_f4_v
    la   a2, vec_n1
    la   a3, vec_n2
    call mc_ble_g2
    li   t0, 938554
    sub  a1, a0, t0
    seqz a1, a1
    la   a0, lbl_g2
    call report

    /* 24. ah (Appendix D.7 -> 0dfbaa) */
    la   a0, vec_ah_k
    la   a1, vec_ah_r
    la   a2, buf_a
    call mc_ble_ah
    la   a0, buf_a
    la   a1, exp_ah_out
    li   a2, 3
    call mem_eq
    mv   a1, a0
    la   a0, lbl_ah
    call report

    /* 25. mc_ble_rpa_resolves (valid, tampered, second peer, static addr rejected) */
    la   a0, vec_ah_k_air
    la   a1, vec_rpa_ok1
    call mc_ble_rpa_resolves
    beqz a0, .Lt25_f
    la   a0, vec_ah_k_air
    la   a1, vec_rpa_bad1
    call mc_ble_rpa_resolves
    bnez a0, .Lt25_f
    la   a0, vec_irk2_air
    la   a1, vec_rpa_ok2
    call mc_ble_rpa_resolves
    beqz a0, .Lt25_f
    la   a0, vec_irk2_air
    la   a1, vec_rpa_static2
    call mc_ble_rpa_resolves
    seqz a1, a0
    j    .Lt25_r
.Lt25_f:
    li   a1, 0
.Lt25_r:
    la   a0, lbl_rpa
    call report

    /* ========================================================================
     * GROUP C: ATT / GATT Nordic UART Service
     * ======================================================================== */
    la   a0, ble_host
    la   a1, vec_dev_addr
    li   a2, 123456
    call mc_ble_init

    /* 26. ATT Exchange MTU (517 -> clamp 251; 5 -> clamp 23) */
    la   a0, ble_host
    la   a1, att_req_mtu_517
    li   a2, 3
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 3
    bne  a0, t0, .Lt26_f
    la   a0, buf_rsp
    la   a1, exp_att_mtu_rsp
    li   a2, 3
    call mem_eq
    beqz a0, .Lt26_f
    la   t0, ble_host
    lhu  t1, BLE_OFF_MTU(t0)
    li   t2, 251
    bne  t1, t2, .Lt26_f
    la   a0, ble_host
    la   a1, att_req_mtu_5
    li   a2, 3
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    la   t0, ble_host
    lhu  t1, BLE_OFF_MTU(t0)
    li   t2, 23
    sub  a1, t1, t2
    seqz a1, a1
    j    .Lt26_r
.Lt26_f:
    li   a1, 0
.Lt26_r:
    la   a0, lbl_att_mtu
    call report

    /* 27. ATT Read By Group Type (GAP+GATT, then NUS 128-bit, then NotFound, then Unsupp) */
    la   a0, ble_host
    la   a1, att_req_rbg_1
    li   a2, 7
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 14
    bne  a0, t0, .Lt27_f
    la   a0, buf_rsp
    la   a1, exp_att_rbg_1
    li   a2, 14
    call mem_eq
    beqz a0, .Lt27_f

    la   a0, ble_host
    la   a1, att_req_rbg_7
    li   a2, 7
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 22
    bne  a0, t0, .Lt27_f
    la   a0, buf_rsp
    la   a1, exp_att_rbg_7
    li   a2, 22
    call mem_eq
    beqz a0, .Lt27_f

    la   a0, ble_host
    la   a1, att_req_rbg_8
    li   a2, 7
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 5
    bne  a0, t0, .Lt27_f
    la   a0, buf_rsp
    la   a1, exp_att_rbg_8
    li   a2, 5
    call mem_eq
    beqz a0, .Lt27_f

    la   a0, ble_host
    la   a1, att_req_rbg_bad
    li   a2, 7
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 5
    bne  a0, t0, .Lt27_f
    la   a0, buf_rsp
    la   a1, exp_att_rbg_bad
    li   a2, 5
    call mem_eq
    mv   a1, a0
    j    .Lt27_r
.Lt27_f:
    li   a1, 0
.Lt27_r:
    la   a0, lbl_att_rbg
    call report

    /* 28. ATT Find By Type Value (NUS service by UUID) */
    la   a0, ble_host
    la   a1, att_req_fbtv_nus
    li   a2, 23
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 5
    bne  a0, t0, .Lt28_f
    la   a0, buf_rsp
    la   a1, exp_att_fbtv_nus
    li   a2, 5
    call mem_eq
    mv   a1, a0
    j    .Lt28_r
.Lt28_f:
    li   a1, 0
.Lt28_r:
    la   a0, lbl_att_fbtv
    call report

    /* 29. ATT Read By Type (GAP chars + NUS RX char) */
    la   a0, ble_host
    la   a1, att_req_rbt_gap
    li   a2, 7
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 16
    bne  a0, t0, .Lt29_f
    la   a0, buf_rsp
    la   a1, exp_att_rbt_gap
    li   a2, 16
    call mem_eq
    beqz a0, .Lt29_f

    la   a0, ble_host
    la   a1, att_req_rbt_rx
    li   a2, 7
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 23
    bne  a0, t0, .Lt29_f
    la   a0, buf_rsp
    la   a1, exp_att_rbt_rx
    li   a2, 23
    call mem_eq
    mv   a1, a0
    j    .Lt29_r
.Lt29_f:
    li   a1, 0
.Lt29_r:
    la   a0, lbl_att_rbt
    call report

    /* 30. ATT Find Info (CCCD 16-bit & NUS RX 128-bit) */
    la   a0, ble_host
    la   a1, att_req_fi_12
    li   a2, 5
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 6
    bne  a0, t0, .Lt30_f
    la   a0, buf_rsp
    la   a1, exp_att_fi_12
    li   a2, 6
    call mem_eq
    beqz a0, .Lt30_f

    la   a0, ble_host
    la   a1, att_req_fi_9
    li   a2, 5
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 20
    bne  a0, t0, .Lt30_f
    la   a0, buf_rsp
    la   a1, exp_att_fi_9
    li   a2, 20
    call mem_eq
    mv   a1, a0
    j    .Lt30_r
.Lt30_f:
    li   a1, 0
.Lt30_r:
    la   a0, lbl_att_fi
    call report

    /* 31. ATT Read Device Name + Read Blob + Invalid Offset */
    la   a0, ble_host
    la   a1, att_req_rd_name
    li   a2, 3
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 13
    bne  a0, t0, .Lt31_f
    la   a0, buf_rsp
    la   a1, exp_att_rd_name
    li   a2, 13
    call mem_eq
    beqz a0, .Lt31_f

    la   a0, ble_host
    la   a1, att_req_blob_name
    li   a2, 5
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 4
    bne  a0, t0, .Lt31_f
    la   a0, buf_rsp
    la   a1, exp_att_blob_name
    li   a2, 4
    call mem_eq
    beqz a0, .Lt31_f

    la   a0, ble_host
    la   a1, att_req_blob_bad
    li   a2, 5
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 5
    bne  a0, t0, .Lt31_f
    la   a0, buf_rsp
    la   a1, exp_att_blob_bad
    li   a2, 5
    call mem_eq
    mv   a1, a0
    j    .Lt31_r
.Lt31_f:
    li   a1, 0
.Lt31_r:
    la   a0, lbl_att_read
    call report

    /* 32. ATT Unauthenticated (0x05) & Keyed-Unencrypted (0x0F) refusals */
    la   a0, ble_host
    la   a1, att_req_wr_cccd_on
    li   a2, 5
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 5
    bne  a0, t0, .Lt32_f
    la   t0, buf_rsp
    lbu  t1, 4(t0)
    li   t2, 0x05               /* INSUFFICIENT_AUTHENTICATION */
    bne  t1, t2, .Lt32_f

    /* Write Command unauth -> 0 bytes returned and rx_len stays 0 */
    la   a0, ble_host
    la   a1, att_cmd_wr_rx
    li   a2, 5
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    bnez a0, .Lt32_f
    la   t0, ble_host
    lw   t1, BLE_OFF_RX_LEN(t0)
    bnez t1, .Lt32_f

    /* Set keyed=1 -> read TX must return 0x0F (INSUFFICIENT_ENCRYPTION) */
    li   t1, 1
    sb   t1, BLE_OFF_KEYED(t0)
    la   a0, ble_host
    la   a1, att_req_rd_tx
    li   a2, 3
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 5
    bne  a0, t0, .Lt32_f
    la   t0, buf_rsp
    lbu  t1, 4(t0)
    li   t2, 0x0F
    sub  a1, t1, t2
    seqz a1, a1
    j    .Lt32_r
.Lt32_f:
    li   a1, 0
.Lt32_r:
    la   a0, lbl_att_unauth
    call report

    /* 33. ATT Authenticated NUS RX WriteReq/WriteCmd + CCCD + TX Notify */
    la   t0, ble_host
    li   t1, 1
    sb   t1, BLE_OFF_AUTH(t0)
    sb   zero, BLE_OFF_KEYED(t0)

    /* Enable CCCD */
    la   a0, ble_host
    la   a1, att_req_wr_cccd_on
    li   a2, 5
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 1
    bne  a0, t0, .Lt33_f
    la   t0, buf_rsp
    lbu  t1, 0(t0)
    li   t2, 0x13               /* WRITE_RSP */
    bne  t1, t2, .Lt33_f

    /* Build TX Notify */
    la   a0, ble_host
    la   a1, vec_ntf_payload
    li   a2, 3
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_build_notify
    li   t0, 6
    bne  a0, t0, .Lt33_f
    la   a0, buf_rsp
    la   a1, exp_ntf_pdu
    li   a2, 6
    call mem_eq
    beqz a0, .Lt33_f

    /* WRITE_REQ to RX (handle 9) -> WRITE_RSP + rx_buf = DE AD BE EF */
    la   a0, ble_host
    la   a1, att_req_wr_rx
    li   a2, 7
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 1
    bne  a0, t0, .Lt33_f
    la   t0, ble_host
    lw   t1, BLE_OFF_RX_LEN(t0)
    li   t2, 4
    bne  t1, t2, .Lt33_f
    addi a0, t0, BLE_OFF_RX_BUF
    la   a1, att_req_wr_rx + 3
    li   a2, 4
    call mem_eq
    beqz a0, .Lt33_f

    /* WRITE_CMD to RX (handle 9) -> 0 bytes rsp + rx_buf = CA FE */
    la   a0, ble_host
    la   a1, att_cmd_wr_rx
    li   a2, 5
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    bnez a0, .Lt33_f
    la   t0, ble_host
    lw   t1, BLE_OFF_RX_LEN(t0)
    li   t2, 2
    bne  t1, t2, .Lt33_f
    addi a0, t0, BLE_OFF_RX_BUF
    la   a1, att_cmd_wr_rx + 3
    li   a2, 2
    call mem_eq
    mv   a1, a0
    j    .Lt33_r
.Lt33_f:
    li   a1, 0
.Lt33_r:
    la   a0, lbl_att_rw_ntf
    call report

    /* 33b. ATT edge cases: oversized RX (177B -> 0x0D), 1B CCCD (-> 0x0D),
     *      read WO handle 9 (-> 0x02), write RO handle 3 (-> 0x03), NUS TX char discovery.
     */
    la   a0, ble_host
    la   a1, att_req_rbt_tx
    li   a2, 7
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 23
    bne  a0, t0, .Lt33b_f
    la   a0, buf_rsp
    la   a1, exp_att_rbt_tx
    li   a2, 23
    call mem_eq
    beqz a0, .Lt33b_f

    /* Oversized RX write: 3 + 177 = 180 bytes -> INVALID_LEN (0x0D) */
    la   t0, buf_req
    li   t1, 0x12
    sb   t1, 0(t0)
    li   t1, 9
    sb   t1, 1(t0)
    sb   zero, 2(t0)
    la   a0, ble_host
    la   a1, buf_req
    li   a2, 180
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    li   t0, 5
    bne  a0, t0, .Lt33b_f
    la   t0, buf_rsp
    lbu  t1, 4(t0)
    li   t2, 0x0D
    bne  t1, t2, .Lt33b_f

    /* 1-byte CCCD write -> INVALID_LEN (0x0D) */
    la   a0, ble_host
    la   a1, att_req_wr_cccd_1b
    li   a2, 4
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    la   t0, buf_rsp
    lbu  t1, 4(t0)
    li   t2, 0x0D
    bne  t1, t2, .Lt33b_f

    /* Read write-only RX handle 9 -> READ_NOT_PERM (0x02) */
    la   a0, ble_host
    la   a1, att_req_rd_rx_wo
    li   a2, 3
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    la   t0, buf_rsp
    lbu  t1, 4(t0)
    li   t2, 0x02
    bne  t1, t2, .Lt33b_f

    /* Write read-only Device Name handle 3 -> WRITE_NOT_PERM (0x03) */
    la   a0, ble_host
    la   a1, att_req_wr_name_ro
    li   a2, 4
    la   a3, buf_rsp
    li   a4, 256
    call mc_ble_handle_att
    la   t0, buf_rsp
    lbu  t1, 4(t0)
    li   t2, 0x03
    sub  a1, t1, t2
    seqz a1, a1
    j    .Lt33b_r
.Lt33b_f:
    li   a1, 0
.Lt33b_r:
    la   a0, lbl_att_edges
    call report

    /* ========================================================================
     * GROUP D: SMP LESC Passkey Pairing, Bonds, RPA & Exponential Lockout
     * ======================================================================== */

    /* Re-init fresh BleHost with passkey 123456 and peer address */
    la   a0, ble_host
    la   a1, vec_dev_addr
    li   a2, 123456
    call mc_ble_init
    la   t0, ble_host
    li   t1, 1
    sb   t1, BLE_OFF_PEER_TYPE(t0)
    addi a0, t0, BLE_OFF_PEER_ADDR
    la   a1, vec_peer_addr
    li   a2, 6
    call t_copy

    /* 34. SMP invalid PAIRING_REQ refusals */
    la   a0, ble_host
    li   a1, 1000
    la   a2, smp_req_legacy
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_rsp
    lbu  t1, 1(t0)
    li   t2, 0x03
    bne  t1, t2, .Lt34_f

    la   a0, ble_host
    li   a1, 1000
    la   a2, smp_req_nokbd
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_rsp
    lbu  t1, 1(t0)
    li   t2, 0x03
    bne  t1, t2, .Lt34_f

    la   a0, ble_host
    li   a1, 1000
    la   a2, smp_req_shortk
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_rsp
    lbu  t1, 1(t0)
    li   t2, 0x06
    bne  t1, t2, .Lt34_f

    la   a0, ble_host
    li   a1, 1000
    la   a2, smp_req_oob
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_rsp
    lbu  t1, 1(t0)
    li   t2, 0x02
    bne  t1, t2, .Lt34_f

    la   a0, ble_host
    li   a1, 1000
    la   a2, smp_req_unk
    li   a3, 2
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_rsp
    lbu  t1, 1(t0)
    li   t2, 0x07
    sub  a1, t1, t2
    seqz a1, a1
    j    .Lt34_r
.Lt34_f:
    li   a1, 0
.Lt34_r:
    la   a0, lbl_smp_refuse
    call report

    /* 35. Full 20-round LESC Passkey Pairing simulation + Identity/Bond storage! */
    /* Step 35a: PAIRING_REQ -> PAIRING_RSP */
    la   a0, ble_host
    li   a1, 2000
    la   a2, smp_req_valid
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 7
    bne  a0, t0, .Lt35_f
    la   a0, buf_rsp
    la   a1, exp_smp_rsp_valid
    li   a2, 7
    call mem_eq
    beqz a0, .Lt35_f

    /* Step 35b: Peer sends PUBLIC_KEY (Set 2 key A, reversed on wire) -> gets responder's PUBLIC_KEY */
    la   t0, buf_req
    li   t1, 0x0C
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, exp_p256_s2_pka
    li   a2, 32
    call t_rev_copy
    la   a0, buf_req + 33
    la   a1, exp_p256_s2_pka + 32
    li   a2, 32
    call t_rev_copy

    la   a0, ble_host
    li   a1, 2100
    la   a2, buf_req
    li   a3, 65
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 65
    bne  a0, t0, .Lt35_f
    la   t0, buf_rsp
    lbu  t1, 0(t0)
    li   t2, 0x0C
    bne  t1, t2, .Lt35_f

    /* Un-reverse responder's public key -> sim_resp_pk (BE), compute peer DHKey -> sim_dh */
    la   a0, sim_resp_pk
    la   a1, buf_rsp + 1
    li   a2, 32
    call t_rev_copy
    la   a0, sim_resp_pk + 32
    la   a1, buf_rsp + 33
    li   a2, 32
    call t_rev_copy

    la   a0, vec_p256_s2_ska
    la   a1, sim_resp_pk
    la   a2, sim_dh
    call mc_p256_ecdh
    beqz a0, .Lt35_f

    /* Step 35c: Run all 20 rounds of CONFIRM (0x03) + RANDOM (0x04) with passkey = 123456 */
    /* Use stack slot for loop counter (preserve s0..s10 ABI sentinels!) */
    addi sp, sp, -16
    sw   zero, 0(sp)            /* round = 0 */
.Lt35_round:
    lw   t0, 0(sp)
    li   t1, 20
    bgeu t0, t1, .Lt35_rounds_done

    /* Fill deterministic peer nonce sim_na[i] = (round * 17 + i * 3 + 0x5A) */
    la   t1, sim_na
    li   t2, 0
    li   t3, 16
.Lt35_na:
    slli t4, t0, 4
    add  t4, t4, t0
    add  t4, t4, t2
    addi t4, t4, 0x5A
    sb   t4, 0(t1)
    addi t1, t1, 1
    addi t2, t2, 1
    bltu t2, t3, .Lt35_na

    /* z = 0x80 | ((123456 >> round) & 1) */
    li   t1, 123456
    srl  t1, t1, t0
    andi t1, t1, 1
    ori  t1, t1, 0x80
    sw   t1, 4(sp)              /* save z */

    /* Ca = f4(PKa_x, PKb_x, Na, z) -> sim_tmp16 */
    la   a0, exp_p256_s2_pka
    la   a1, sim_resp_pk
    la   a2, sim_na
    mv   a3, t1
    la   a4, sim_tmp16
    call mc_ble_f4

    /* Send PAIRING_CONFIRM [0x03, rev(Ca)] */
    la   t0, buf_req
    li   t1, 0x03
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, sim_tmp16
    li   a2, 16
    call t_rev_copy

    la   a0, ble_host
    li   a1, 2200
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 17
    bne  a0, t0, .Lt35_f_pop
    la   t0, buf_rsp
    lbu  t1, 0(t0)
    li   t2, 0x03
    bne  t1, t2, .Lt35_f_pop
    /* Save responder confirm Cb (BE) -> sim_tmp16_2 */
    la   a0, sim_tmp16_2
    la   a1, buf_rsp + 1
    li   a2, 16
    call t_rev_copy

    /* Send PAIRING_RANDOM [0x04, rev(Na)] */
    la   t0, buf_req
    li   t1, 0x04
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, sim_na
    li   a2, 16
    call t_rev_copy

    la   a0, ble_host
    li   a1, 2300
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 17
    bne  a0, t0, .Lt35_f_pop
    la   t0, buf_rsp
    lbu  t1, 0(t0)
    li   t2, 0x04
    bne  t1, t2, .Lt35_f_pop

    /* Un-reverse responder nonce Nb -> sim_nb and verify Cb == f4(PKb_x, PKa_x, Nb, z) */
    la   a0, sim_nb
    la   a1, buf_rsp + 1
    li   a2, 16
    call t_rev_copy

    la   a0, sim_resp_pk
    la   a1, exp_p256_s2_pka
    la   a2, sim_nb
    lw   a3, 4(sp)
    la   a4, sim_tmp16
    call mc_ble_f4

    la   a0, sim_tmp16
    la   a1, sim_tmp16_2
    li   a2, 16
    call mem_eq
    beqz a0, .Lt35_f_pop

    lw   t0, 0(sp)
    addi t0, t0, 1
    sw   t0, 0(sp)
    j    .Lt35_round

.Lt35_f_pop:
    addi sp, sp, 16
    j    .Lt35_f

.Lt35_rounds_done:
    addi sp, sp, 16

    /* Step 35d: DHKey Check (f5 + f6) */
    /* Build sim_a_peer = [1, rev(vec_peer_addr)], sim_a_local = [1, rev(vec_dev_addr)] */
    la   t0, sim_a_peer
    li   t1, 1
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, vec_peer_addr
    li   a2, 6
    call t_rev_copy

    la   t0, sim_a_local
    li   t1, 1
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, vec_dev_addr
    li   a2, 6
    call t_rev_copy

    /* (sim_mk, sim_ltk) = f5(sim_dh, sim_na, sim_nb, sim_a_peer, sim_a_local) */
    la   a0, sim_dh
    la   a1, sim_na
    la   a2, sim_nb
    la   a3, sim_a_peer
    la   a4, sim_a_local
    la   a5, sim_mk
    la   a6, sim_ltk
    call mc_ble_f5

    /* sim_r = 0^12 || be32(123456) */
    la   t0, sim_r
    sw   zero, 0(t0)
    sw   zero, 4(t0)
    sw   zero, 8(t0)
    li   t1, 123456
    srli t2, t1, 24
    sb   t2, 12(t0)
    srli t2, t1, 16
    sb   t2, 13(t0)
    srli t2, t1, 8
    sb   t2, 14(t0)
    sb   t1, 15(t0)

    /* sim_iocap = [0x0D, 0x00, 0x04] (peer AuthReq, OOB, IOcap) */
    la   t0, sim_iocap
    li   t1, 0x0D
    sb   t1, 0(t0)
    sb   zero, 1(t0)
    li   t1, 0x04
    sb   t1, 2(t0)

    /* Ea = f6(sim_mk, sim_na, sim_nb, sim_r, sim_iocap, sim_a_peer, sim_a_local) */
    la   a0, sim_mk
    la   a1, sim_na
    la   a2, sim_nb
    la   a3, sim_r
    la   a4, sim_iocap
    la   a5, sim_a_peer
    la   a6, sim_a_local
    la   a7, sim_tmp16
    call mc_ble_f6

    /* Send DHKEY_CHECK [0x0D, rev(Ea)] */
    la   t0, buf_req
    li   t1, 0x0D
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, sim_tmp16
    li   a2, 16
    call t_rev_copy

    la   a0, ble_host
    li   a1, 2400
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 17
    bne  a0, t0, .Lt35_f
    la   t0, buf_rsp
    lbu  t1, 0(t0)
    li   t2, 0x0D
    bne  t1, t2, .Lt35_f

    /* Verify responder's Eb == f6(sim_mk, sim_nb, sim_na, sim_r, [0x0D,0,0], sim_a_local, sim_a_peer) */
    la   t0, sim_iocap
    li   t1, 0x0D
    sb   t1, 0(t0)
    sb   zero, 1(t0)
    sb   zero, 2(t0)

    la   a0, sim_mk
    la   a1, sim_nb
    la   a2, sim_na
    la   a3, sim_r
    la   a4, sim_iocap
    la   a5, sim_a_local
    la   a6, sim_a_peer
    la   a7, sim_tmp16
    call mc_ble_f6

    la   a0, sim_tmp16_2
    la   a1, buf_rsp + 1
    li   a2, 16
    call t_rev_copy
    la   a0, sim_tmp16
    la   a1, sim_tmp16_2
    li   a2, 16
    call mem_eq
    beqz a0, .Lt35_f

    /* Verify h->authenticated == 1 and h->session_ltk == rev(sim_ltk) */
    la   t0, ble_host
    lbu  t1, BLE_OFF_AUTH(t0)
    beqz t1, .Lt35_f
    la   a0, sim_ltk_air
    la   a1, sim_ltk
    li   a2, 16
    call t_rev_copy
    la   a0, ble_host + BLE_OFF_SESSION_LTK
    la   a1, sim_ltk_air
    li   a2, 16
    call mem_eq
    beqz a0, .Lt35_f

    /* Step 35e: Send IDENTITY_INFORMATION (0x08) + IDENTITY_ADDRESS_INFORMATION (0x09) */
    la   t0, buf_req
    li   t1, 0x08
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, vec_peer_irk1
    li   a2, 16
    call t_copy
    la   a0, ble_host
    li   a1, 2500
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    bnez a0, .Lt35_f

    la   t0, buf_req
    li   t1, 0x09
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, vec_peer_id1
    li   a2, 7
    call t_copy
    la   a0, ble_host
    li   a1, 2600
    la   a2, buf_req
    li   a3, 8
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    bnez a0, .Lt35_f

    /* Verify bond_count == 1 */
    la   t0, ble_host
    lw   t1, BLE_OFF_BOND_COUNT(t0)
    li   t2, 1
    sub  a1, t1, t2
    seqz a1, a1
    j    .Lt35_r
.Lt35_f:
    li   a1, 0
.Lt35_r:
    la   a0, lbl_smp_lesc
    call report

    /* 36. 4-bond LRU table + IRK RPA lookup */
    /* Check RPA resolution for bond 0 (paired above with vec_peer_irk1) */
    la   a0, vec_peer_irk1
    li   a1, 0x17
    la   a2, buf_a
    call make_rpa
    la   a0, ble_host
    li   a1, 1
    la   a2, buf_a
    call mc_ble_match_rpa
    bnez a0, .Lt36_f            /* must match slot 0 */

    /* Unknown RPA -> -1 */
    la   a0, vec_irk2_air
    li   a1, 0x22
    la   a2, buf_b
    call make_rpa
    la   a0, ble_host
    li   a1, 1
    la   a2, buf_b
    call mc_ble_match_rpa
    li   t0, -1
    bne  a0, t0, .Lt36_f

    /* Add 4 more bonds (peers #2, #3, #4, #5) -> peer #1 (slot 0) must be evicted, bond_count==4 */
    addi sp, sp, -16
    li   t0, 2
    sw   t0, 0(sp)
.Lt36_add_loop:
    lw   t0, 0(sp)
    li   t1, 6
    bgeu t0, t1, .Lt36_add_done
    /* Build distinct addr6 at buf_a, ltk at buf_b, irk at buf_c */
    la   t1, buf_a
    la   t2, buf_b
    la   t3, buf_c
    li   t4, 0
    li   t5, 16
.Lt36_fill:
    add  t6, t0, t4
    sb   t6, 0(t2)
    xori t6, t6, 0xA5
    sb   t6, 0(t3)
    li   a7, 6
    bgeu t4, a7, .Lt36_fnext
    sb   t0, 0(t1)
    addi t1, t1, 1
.Lt36_fnext:
    addi t2, t2, 1
    addi t3, t3, 1
    addi t4, t4, 1
    bltu t4, t5, .Lt36_fill

    la   a0, ble_host
    li   a1, 0                  /* public identity */
    la   a2, buf_a
    la   a3, buf_b
    la   a4, buf_c
    call mc_ble_add_bond

    lw   t0, 0(sp)
    addi t0, t0, 1
    sw   t0, 0(sp)
    j    .Lt36_add_loop
.Lt36_add_done:
    addi sp, sp, 16

    /* Verify bond_count == 4 */
    la   t0, ble_host
    lw   t1, BLE_OFF_BOND_COUNT(t0)
    li   t2, 4
    bne  t1, t2, .Lt36_f

    /* Verify peer #1 (vec_peer_irk1) was evicted -> -1 */
    la   a0, vec_peer_irk1
    li   a1, 0x17
    la   a2, buf_a
    call make_rpa
    la   a0, ble_host
    li   a1, 1
    la   a2, buf_a
    call mc_ble_match_rpa
    li   t0, -1
    bne  a0, t0, .Lt36_f

    /* Verify peer #5's RPA (still in buf_c!) resolves to slot 3 */
    la   a0, buf_c
    li   a1, 0x33
    la   a2, buf_a
    call make_rpa
    la   a0, ble_host
    li   a1, 1
    la   a2, buf_a
    call mc_ble_match_rpa
    li   t0, 3
    sub  a1, a0, t0
    seqz a1, a1
    j    .Lt36_r
.Lt36_f:
    li   a1, 0
.Lt36_r:
    la   a0, lbl_smp_bonds
    call report

    /* 37. SMP rejects DEBUG_PUBLIC_KEY (0x0B) & wrong passkey (0x04 ConfirmValueFailed) */
    la   a0, ble_host
    la   a1, vec_dev_addr
    li   a2, 123456
    call mc_ble_init

    /* 37a: Send PAIRING_REQ + DEBUG_PUBLIC_KEY -> must fail with [0x05, 0x0B] */
    la   a0, ble_host
    li   a1, 1000
    la   a2, smp_req_valid
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_req
    li   t1, 0x0C
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, exp_p256_s1_pka    /* DEBUG_PUBLIC_KEY */
    li   a2, 32
    call t_rev_copy
    la   a0, buf_req + 33
    la   a1, exp_p256_s1_pka + 32
    li   a2, 32
    call t_rev_copy
    la   a0, ble_host
    li   a1, 1010
    la   a2, buf_req
    li   a3, 65
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 2
    bne  a0, t0, .Lt37_f
    la   t0, buf_rsp
    lbu  t1, 0(t0)
    lbu  t2, 1(t0)
    li   t3, 0x05
    bne  t1, t3, .Lt37_f
    li   t3, 0x0B
    bne  t2, t3, .Lt37_f

    /* 37b: Wrong passkey bit on round 0 -> ConfirmValueFailed (0x04) */
    la   a0, ble_host
    li   a1, 1020
    la   a2, smp_req_valid
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_req
    li   t1, 0x0C
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, exp_p256_s2_pka
    li   a2, 32
    call t_rev_copy
    la   a0, buf_req + 33
    la   a1, exp_p256_s2_pka + 32
    li   a2, 32
    call t_rev_copy
    la   a0, ble_host
    li   a1, 1030
    la   a2, buf_req
    li   a3, 65
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   a0, sim_resp_pk
    la   a1, buf_rsp + 1
    li   a2, 32
    call t_rev_copy

    /* Compute confirm with WRONG bit (123456 bit0 is 0 -> send z=0x81) */
    la   a0, exp_p256_s2_pka
    la   a1, sim_resp_pk
    la   a2, vec_n1
    li   a3, 0x81
    la   a4, sim_tmp16
    call mc_ble_f4
    la   t0, buf_req
    li   t1, 0x03
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, sim_tmp16
    li   a2, 16
    call t_rev_copy
    la   a0, ble_host
    li   a1, 1040
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 17
    bne  a0, t0, .Lt37_f

    la   t0, buf_req
    li   t1, 0x04
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, vec_n1
    li   a2, 16
    call t_rev_copy
    la   a0, ble_host
    li   a1, 1050
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 2
    bne  a0, t0, .Lt37_f
    la   t0, buf_rsp
    lbu  t1, 0(t0)
    lbu  t2, 1(t0)
    li   t3, 0x05
    bne  t1, t3, .Lt37_f
    li   t3, 0x04               /* ConfirmValueFailed */
    sub  a1, t2, t3
    seqz a1, a1
    j    .Lt37_r
.Lt37_f:
    li   a1, 0
.Lt37_r:
    la   a0, lbl_smp_dbg_wrong
    call report

    /* 37c. SMP rejects tampered DHKey Check (0x0B) after 20 valid rounds */
    la   a0, ble_host
    la   a1, vec_dev_addr
    li   a2, 123456
    call mc_ble_init
    la   a0, ble_host
    li   a1, 3000
    la   a2, smp_req_valid
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_req
    li   t1, 0x0C
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, exp_p256_s2_pka
    li   a2, 32
    call t_rev_copy
    la   a0, buf_req + 33
    la   a1, exp_p256_s2_pka + 32
    li   a2, 32
    call t_rev_copy
    la   a0, ble_host
    li   a1, 3010
    la   a2, buf_req
    li   a3, 65
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   a0, sim_resp_pk
    la   a1, buf_rsp + 1
    li   a2, 32
    call t_rev_copy

    addi sp, sp, -16
    sw   zero, 0(sp)
.Lt37c_r:
    lw   t0, 0(sp)
    li   t1, 20
    bgeu t0, t1, .Lt37c_dhc
    li   t1, 123456
    srl  t1, t1, t0
    andi t1, t1, 1
    ori  a3, t1, 0x80
    la   a0, exp_p256_s2_pka
    la   a1, sim_resp_pk
    la   a2, vec_n1
    la   a4, sim_tmp16
    call mc_ble_f4
    la   t0, buf_req
    li   t1, 0x03
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, sim_tmp16
    li   a2, 16
    call t_rev_copy
    la   a0, ble_host
    li   a1, 3020
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_req
    li   t1, 0x04
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, vec_n1
    li   a2, 16
    call t_rev_copy
    la   a0, ble_host
    li   a1, 3030
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    lw   t0, 0(sp)
    addi t0, t0, 1
    sw   t0, 0(sp)
    j    .Lt37c_r
.Lt37c_dhc:
    addi sp, sp, 16
    /* Send garbage DHKEY_CHECK -> must fail with [0x05, 0x0B] and fail_count==1 */
    la   t0, buf_req
    li   t1, 0x0D
    sb   t1, 0(t0)
    sw   zero, 4(t0)
    sb   zero, 1(t0)
    la   a0, ble_host
    li   a1, 3040
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 2
    bne  a0, t0, .Lt37c_f
    la   t0, buf_rsp
    lbu  t1, 0(t0)
    lbu  t2, 1(t0)
    li   t3, 0x05
    bne  t1, t3, .Lt37c_f
    li   t3, 0x0B
    bne  t2, t3, .Lt37c_f
    la   t0, ble_host
    lw   t1, BLE_OFF_FAIL_COUNT(t0)
    li   t2, 1
    sub  a1, t1, t2
    seqz a1, a1
    j    .Lt37c_rep
.Lt37c_f:
    li   a1, 0
.Lt37c_rep:
    la   a0, lbl_smp_bad_dhc
    call report

    /* 38. Exponential Lockout Backoff after 3 failures (60s, 120s, 240s..3600s cap) */
    la   a0, ble_host
    la   a1, vec_dev_addr
    li   a2, 123456
    call mc_ble_init

    /* Fails 1, 2, 3 at t = 1000 ms (first 2 no lockout; 3rd -> 60000 ms lockout until 61000) */
    la   a0, ble_host
    li   a1, 1000
    call trigger_one_smp_fail
    beqz a0, .Lt38_f
    la   a0, ble_host
    li   a1, 1000
    call trigger_one_smp_fail
    beqz a0, .Lt38_f
    la   a0, ble_host
    li   a1, 1000
    call trigger_one_smp_fail
    beqz a0, .Lt38_f

    /* Verify lockout_until == 61000 and PAIRING_REQ at 60999 refused with [0x05, 0x09] */
    la   t0, ble_host
    lw   t1, BLE_OFF_LOCKOUT_UNTIL(t0)
    li   t2, 61000
    bne  t1, t2, .Lt38_f

    la   a0, ble_host
    li   a1, 60999
    la   a2, smp_req_valid
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 2
    bne  a0, t0, .Lt38_f
    la   t0, buf_rsp
    lbu  t1, 1(t0)
    li   t2, 0x09               /* Repeated Attempts */
    bne  t1, t2, .Lt38_f

    /* Fail 4 at t = 61000 -> wait = 120000 -> lockout_until = 181000 */
    la   a0, ble_host
    li   a1, 61000
    call trigger_one_smp_fail
    beqz a0, .Lt38_f
    la   t0, ble_host
    lw   t1, BLE_OFF_LOCKOUT_UNTIL(t0)
    li   t2, 181000
    bne  t1, t2, .Lt38_f

    /* Locked at 180999 */
    la   a0, ble_host
    li   a1, 180999
    la   a2, smp_req_valid
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_rsp
    lbu  t1, 1(t0)
    li   t2, 0x09
    bne  t1, t2, .Lt38_f

    /* Drive failures 5..10, checking exponential doubling and 3600000ms cap! */
    /* Fail 5 at 181000 -> +240000 = 421000 */
    la   a0, ble_host
    li   a1, 181000
    call trigger_one_smp_fail
    beqz a0, .Lt38_f
    /* Fail 6 at 421000 -> +480000 = 901000 */
    la   a0, ble_host
    li   a1, 421000
    call trigger_one_smp_fail
    beqz a0, .Lt38_f
    /* Fail 7 at 901000 -> +960000 = 1861000 */
    la   a0, ble_host
    li   a1, 901000
    call trigger_one_smp_fail
    beqz a0, .Lt38_f
    /* Fail 8 at 1861000 -> +1920000 = 3781000 */
    la   a0, ble_host
    li   a1, 1861000
    call trigger_one_smp_fail
    beqz a0, .Lt38_f
    la   t0, ble_host
    lw   t1, BLE_OFF_LOCKOUT_UNTIL(t0)
    li   t2, 3781000
    bne  t1, t2, .Lt38_f

    /* Fail 9 at 3781000 -> capped at +3600000 = 7381000 */
    la   a0, ble_host
    li   a1, 3781000
    call trigger_one_smp_fail
    beqz a0, .Lt38_f
    la   t0, ble_host
    lw   t1, BLE_OFF_LOCKOUT_UNTIL(t0)
    li   t2, 7381000
    bne  t1, t2, .Lt38_f

    /* Locked at 7380999 */
    la   a0, ble_host
    li   a1, 7380999
    la   a2, smp_req_valid
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_rsp
    lbu  t1, 1(t0)
    li   t2, 0x09
    bne  t1, t2, .Lt38_f

    /* Fail 10 at 7381000 -> still capped at +3600000 = 10981000 */
    la   a0, ble_host
    li   a1, 7381000
    call trigger_one_smp_fail
    beqz a0, .Lt38_f
    la   t0, ble_host
    lw   t1, BLE_OFF_LOCKOUT_UNTIL(t0)
    li   t2, 10981000
    bne  t1, t2, .Lt38_f

    /* Wait until 10981000 and complete a valid pairing -> must reset fail_count=0 & lockout=0 */
    la   t0, ble_host
    li   t1, 1
    sb   t1, BLE_OFF_PEER_TYPE(t0)
    addi a0, t0, BLE_OFF_PEER_ADDR
    la   a1, vec_peer_addr
    li   a2, 6
    call t_copy

    la   a0, ble_host
    li   a1, 10981000
    la   a2, smp_req_valid
    li   a3, 7
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 7
    bne  a0, t0, .Lt38_f

    la   t0, buf_req
    li   t1, 0x0C
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, exp_p256_s2_pka
    li   a2, 32
    call t_rev_copy
    la   a0, buf_req + 33
    la   a1, exp_p256_s2_pka + 32
    li   a2, 32
    call t_rev_copy
    la   a0, ble_host
    li   a1, 10981100
    la   a2, buf_req
    li   a3, 65
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 65
    bne  a0, t0, .Lt38_f

    la   a0, sim_resp_pk
    la   a1, buf_rsp + 1
    li   a2, 32
    call t_rev_copy
    la   a0, sim_resp_pk + 32
    la   a1, buf_rsp + 33
    li   a2, 32
    call t_rev_copy
    la   a0, vec_p256_s2_ska
    la   a1, sim_resp_pk
    la   a2, sim_dh
    call mc_p256_ecdh
    beqz a0, .Lt38_f

    addi sp, sp, -16
    sw   zero, 0(sp)
.Lt38_rnd:
    lw   t0, 0(sp)
    li   t1, 20
    bgeu t0, t1, .Lt38_dhc
    li   t1, 123456
    srl  t1, t1, t0
    andi t1, t1, 1
    ori  a3, t1, 0x80
    la   a0, exp_p256_s2_pka
    la   a1, sim_resp_pk
    la   a2, vec_n1
    la   a4, sim_tmp16
    call mc_ble_f4
    la   t0, buf_req
    li   t1, 0x03
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, sim_tmp16
    li   a2, 16
    call t_rev_copy
    la   a0, ble_host
    li   a1, 10981200
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   t0, buf_req
    li   t1, 0x04
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, vec_n1
    li   a2, 16
    call t_rev_copy
    la   a0, ble_host
    li   a1, 10981300
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    la   a0, sim_nb
    la   a1, buf_rsp + 1
    li   a2, 16
    call t_rev_copy
    lw   t0, 0(sp)
    addi t0, t0, 1
    sw   t0, 0(sp)
    j    .Lt38_rnd
.Lt38_dhc:
    addi sp, sp, 16
    la   a0, sim_dh
    la   a1, vec_n1
    la   a2, sim_nb
    la   a3, sim_a_peer
    la   a4, sim_a_local
    la   a5, sim_mk
    la   a6, sim_ltk
    call mc_ble_f5
    la   t0, sim_iocap
    li   t1, 0x0D
    sb   t1, 0(t0)
    sb   zero, 1(t0)
    li   t1, 0x04
    sb   t1, 2(t0)
    la   a0, sim_mk
    la   a1, vec_n1
    la   a2, sim_nb
    la   a3, sim_r
    la   a4, sim_iocap
    la   a5, sim_a_peer
    la   a6, sim_a_local
    la   a7, sim_tmp16
    call mc_ble_f6
    la   t0, buf_req
    li   t1, 0x0D
    sb   t1, 0(t0)
    addi a0, t0, 1
    la   a1, sim_tmp16
    li   a2, 16
    call t_rev_copy
    la   a0, ble_host
    li   a1, 10981400
    la   a2, buf_req
    li   a3, 17
    la   a4, buf_rsp
    li   a5, 256
    call mc_ble_handle_smp
    li   t0, 17
    bne  a0, t0, .Lt38_f

    la   t0, ble_host
    lw   t1, BLE_OFF_FAIL_COUNT(t0)
    lw   t2, BLE_OFF_LOCKOUT_UNTIL(t0)
    or   t1, t1, t2
    seqz a1, t1
    j    .Lt38_r
.Lt38_f:
    li   a1, 0
.Lt38_r:
    la   a0, lbl_smp_lockout
    call report

    /* 39. Verify RV32 ABI callee-saved registers s0..s10 untouched */
    li   t0, 0
    li   t1, 0x11223344
    xor  t1, t1, s0
    or   t0, t0, t1
    li   t1, 0x22334455
    xor  t1, t1, s1
    or   t0, t0, t1
    li   t1, 0x33445566
    xor  t1, t1, s2
    or   t0, t0, t1
    li   t1, 0x44556677
    xor  t1, t1, s3
    or   t0, t0, t1
    li   t1, 0x55667788
    xor  t1, t1, s4
    or   t0, t0, t1
    li   t1, 0x66778899
    xor  t1, t1, s5
    or   t0, t0, t1
    li   t1, 0x778899aa
    xor  t1, t1, s6
    or   t0, t0, t1
    li   t1, 0x8899aabb
    xor  t1, t1, s7
    or   t0, t0, t1
    li   t1, 0x99aabbcc
    xor  t1, t1, s8
    or   t0, t0, t1
    li   t1, 0xaabbccdd
    xor  t1, t1, s9
    or   t0, t0, t1
    li   t1, 0xbbccddee
    xor  t1, t1, s10
    or   t0, t0, t1
    seqz a1, t0
    la   a0, lbl_abi_sregs
    call report

    /* Print summary & exit */
    bnez s11, .Lexit_fail
    la   a0, str_ok_all
    li   a1, 31
    call sys_write
    li   a0, 0
    li   a7, 93                 /* SYS_exit */
    ecall

.Lexit_fail:
    la   a0, str_bad_all
    li   a1, 27
    call sys_write
    mv   a0, s11
    li   a7, 93
    ecall
    .size _start, .-_start
