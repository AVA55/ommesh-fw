/* ============================================================================
 * MeshCore Pure Assembly — Standalone ARM Thumb-2 BLE Stack Test Runner (QEMU)
 * Linux EABI syscalls (r7=4 sys_write, r7=1 sys_exit, svc #0).
 * Links REAL arch/arm/crypto/aes128.S + arch/arm/ble/{p256,ble_crypto,att_smp}.S.
 *
 * Tests:
 *   - NIST P-256 Set 1 & Set 2 keygen + DHKey + DEBUG_PUBLIC_KEY rejection
 *   - P-256 (n-1)*G == -G, scalar 0 / >=N rejection, infinity / >=P / off-curve / own-key rejection
 *   - RFC 4493 AES-CMAC (0B, 16B, 40B) sharing aes128.S
 *   - Bluetooth Core Spec v5.3 Appendix D: f4, f5 (MacKey + LTK), f6, g2, ah, rpa_resolves
 *   - ATT/GATT Nordic UART Service discovery (MTU, Group, Type, FindInfo, Read, Auth guard, RX, CCCD, Notify)
 *   - Full 20-round SMP LESC Passkey handshake + bond store + IRK RPA match + 3-fail exponential lockout (60s..3600s)
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

/* BleHost offsets (matching arch/arm/ble/att_smp.S) */
.equ BLE_OFF_LOCAL_ADDR,        0
.equ BLE_OFF_LOCAL_ADDR_TYPE,   6
.equ BLE_OFF_PEER_ADDR_TYPE,    7
.equ BLE_OFF_PEER_ADDR,         8
.equ BLE_OFF_MTU,               14
.equ BLE_OFF_CCCD,              16
.equ BLE_OFF_AUTHENTICATED,     18
.equ BLE_OFF_KEYED,             19
.equ BLE_OFF_PASSKEY,           20
.equ BLE_OFF_RX_LEN,            64
.equ BLE_OFF_SMP_FAIL_COUNT,    69
.equ BLE_OFF_BOND_COUNT,        71
.equ BLE_OFF_LOCKOUT_UNTIL_MS,  72
.equ BLE_OFF_SMP_LTK,           300
.equ BLE_OFF_RX_BUF,            532
.equ BLE_HOST_SIZE,             768

    .section .rodata, "a", %progbits
    .balign 4

/* --- Messages --- */
msg_pass_pfx: .ascii "[PASS] "
msg_fail_pfx: .ascii "[FAIL] "
msg_nl:       .ascii "\n"
msg_all_ok:   .ascii "=== ALL ARM BLE TESTS PASSED ===\n"
.equ msg_all_ok_len, . - msg_all_ok

/* --- Test Names --- */
t_p256_s1_kg:     .asciz "p256_set1_keygen_a_b"
t_p256_s1_dh:     .asciz "p256_set1_dhkey_and_reject_debug_key"
t_p256_s2_kg:     .asciz "p256_set2_keygen_a_b"
t_p256_s2_dh:     .asciz "p256_set2_dhkey_symmetric"
t_p256_nm1:       .asciz "p256_order_n_minus_1_eq_neg_G"
t_p256_bad_sc:    .asciz "p256_reject_scalar_0_and_ge_N"
t_p256_bad_pt:    .asciz "p256_reject_inf_geP_offcurve_ownkey"
t_cmac_0:         .asciz "cmac_rfc4493_0B"
t_cmac_16:        .asciz "cmac_rfc4493_16B"
t_cmac_40:        .asciz "cmac_rfc4493_40B"
t_f4:             .asciz "ble_f4_spec_d2"
t_f5:             .asciz "ble_f5_spec_d3_mackey_ltk"
t_f6:             .asciz "ble_f6_spec_d4"
t_g2:             .asciz "ble_g2_spec_d5"
t_ah_rpa:         .asciz "ble_ah_spec_d7_and_rpa_resolves"
t_att_disc:       .asciz "att_nus_mtu_group_type_findinfo_read"
t_att_rw_ntf:     .asciz "att_nus_auth_rx_write_cccd_notify"
t_smp_refuse:     .asciz "smp_reject_legacy_shortkey_oob_nokb"
t_smp_lesc:       .asciz "smp_full_20round_lesc_passkey_handshake"
t_smp_bond_rpa:   .asciz "smp_bond_store_and_irk_rpa_match"
t_smp_lockout:    .asciz "smp_3fail_exponential_lockout_60s_to_3600s"

    .balign 4
/* ============================================================================
 * Golden Test Vectors (byte-exact from tools/vectors_phase2.json)
 * ============================================================================ */

/* --- P-256 Set 1 (A is Bluetooth DEBUG_PUBLIC_KEY!) --- */
v_s1_sk_a:
    .byte 0x3f,0x49,0xf6,0xd4,0xa3,0xc5,0x5f,0x38,0x74,0xc9,0xb3,0xe3,0xd2,0x10,0x3f,0x50
    .byte 0x4a,0xff,0x60,0x7b,0xeb,0x40,0xb7,0x99,0x58,0x99,0xb8,0xa6,0xcd,0x3c,0x1a,0xbd
v_s1_pk_a:
    .byte 0x20,0xb0,0x03,0xd2,0xf2,0x97,0xbe,0x2c,0x5e,0x2c,0x83,0xa7,0xe9,0xf9,0xa5,0xb9
    .byte 0xef,0xf4,0x91,0x11,0xac,0xf4,0xfd,0xdb,0xcc,0x03,0x01,0x48,0x0e,0x35,0x9d,0xe6
    .byte 0xdc,0x80,0x9c,0x49,0x65,0x2a,0xeb,0x6d,0x63,0x32,0x9a,0xbf,0x5a,0x52,0x15,0x5c
    .byte 0x76,0x63,0x45,0xc2,0x8f,0xed,0x30,0x24,0x74,0x1c,0x8e,0xd0,0x15,0x89,0xd2,0x8b
v_s1_sk_b:
    .byte 0x55,0x18,0x8b,0x3d,0x32,0xf6,0xbb,0x9a,0x90,0x0a,0xfc,0xfb,0xee,0xd4,0xe7,0x2a
    .byte 0x59,0xcb,0x9a,0xc2,0xf1,0x9d,0x7c,0xfb,0x6b,0x4f,0xdd,0x49,0xf4,0x7f,0xc5,0xfd
v_s1_pk_b:
    .byte 0x1e,0xa1,0xf0,0xf0,0x1f,0xaf,0x1d,0x96,0x09,0x59,0x22,0x84,0xf1,0x9e,0x4c,0x00
    .byte 0x47,0xb5,0x8a,0xfd,0x86,0x15,0xa6,0x9f,0x55,0x90,0x77,0xb2,0x2f,0xaa,0xa1,0x90
    .byte 0x4c,0x55,0xf3,0x3e,0x42,0x9d,0xad,0x37,0x73,0x56,0x70,0x3a,0x9a,0xb8,0x51,0x60
    .byte 0x47,0x2d,0x11,0x30,0xe2,0x8e,0x36,0x76,0x5f,0x89,0xaf,0xf9,0x15,0xb1,0x21,0x4a
v_s1_dh:
    .byte 0xec,0x02,0x34,0xa3,0x57,0xc8,0xad,0x05,0x34,0x10,0x10,0xa6,0x0a,0x39,0x7d,0x9b
    .byte 0x99,0x79,0x6b,0x13,0xb4,0xf8,0x66,0xf1,0x86,0x8d,0x34,0xf3,0x73,0xbf,0xa6,0x98

/* --- P-256 Set 2 --- */
v_s2_sk_a:
    .byte 0x06,0xa5,0x16,0x69,0x3c,0x9a,0xa3,0x1a,0x60,0x84,0x54,0x5d,0x0c,0x5d,0xb6,0x41
    .byte 0xb4,0x85,0x72,0xb9,0x72,0x03,0xdd,0xff,0xb7,0xac,0x73,0xf7,0xd0,0x45,0x76,0x63
v_s2_pk_a:
    .byte 0x2c,0x31,0xa4,0x7b,0x57,0x79,0x80,0x9e,0xf4,0x4c,0xb5,0xea,0xaf,0x5c,0x3e,0x43
    .byte 0xd5,0xf8,0xfa,0xad,0x4a,0x87,0x94,0xcb,0x98,0x7e,0x9b,0x03,0x74,0x5c,0x78,0xdd
    .byte 0x91,0x95,0x12,0x18,0x38,0x98,0xdf,0xbe,0xcd,0x52,0xe2,0x40,0x8e,0x43,0x87,0x1f
    .byte 0xd0,0x21,0x10,0x91,0x17,0xbd,0x3e,0xd4,0xea,0xf8,0x43,0x77,0x43,0x71,0x5d,0x4f
v_s2_sk_b:
    .byte 0x52,0x9a,0xa0,0x67,0x0d,0x72,0xcd,0x64,0x97,0x50,0x2e,0xd4,0x73,0x50,0x2b,0x03
    .byte 0x7e,0x88,0x03,0xb5,0xc6,0x08,0x29,0xa5,0xa3,0xca,0xa2,0x19,0x50,0x55,0x30,0xba
v_s2_pk_b:
    .byte 0xf4,0x65,0xe4,0x3f,0xf2,0x3d,0x3f,0x1b,0x9d,0xc7,0xdf,0xc0,0x4d,0xa8,0x75,0x81
    .byte 0x84,0xdb,0xc9,0x66,0x20,0x47,0x96,0xec,0xcf,0x0d,0x6c,0xf5,0xe1,0x65,0x00,0xcc
    .byte 0x02,0x01,0xd0,0x48,0xbc,0xbb,0xd8,0x99,0xee,0xef,0xc4,0x24,0x16,0x4e,0x33,0xc2
    .byte 0x01,0xc2,0xb0,0x10,0xca,0x6b,0x4d,0x43,0xa8,0xa1,0x55,0xca,0xd8,0xec,0xb2,0x79
v_s2_dh:
    .byte 0xab,0x85,0x84,0x3a,0x2f,0x6d,0x88,0x3f,0x62,0xe5,0x68,0x4b,0x38,0xe3,0x07,0x33
    .byte 0x5f,0xe6,0xe1,0x94,0x5e,0xcd,0x19,0x60,0x41,0x05,0xc6,0xf2,0x32,0x21,0xeb,0x69

/* N - 1, N, P, -G = (Gx, P - Gy) in big-endian */
v_n_minus_1:
    .byte 0xff,0xff,0xff,0xff,0x00,0x00,0x00,0x00,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff
    .byte 0xbc,0xe6,0xfa,0xad,0xa7,0x17,0x9e,0x84,0xf3,0xb9,0xca,0xc2,0xfc,0x63,0x25,0x50
v_n_be:
    .byte 0xff,0xff,0xff,0xff,0x00,0x00,0x00,0x00,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff
    .byte 0xbc,0xe6,0xfa,0xad,0xa7,0x17,0x9e,0x84,0xf3,0xb9,0xca,0xc2,0xfc,0x63,0x25,0x51
v_p_be:
    .byte 0xff,0xff,0xff,0xff,0x00,0x00,0x00,0x01,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff
v_neg_g_be:
    /* Gx */
    .byte 0x6b,0x17,0xd1,0xf2,0xe1,0x2c,0x42,0x47,0xf8,0xbc,0xe6,0xe5,0x63,0xa4,0x40,0xf2
    .byte 0x77,0x03,0x7d,0x81,0x2d,0xeb,0x33,0xa0,0xf4,0xa1,0x39,0x45,0xd8,0x98,0xc2,0x96
    /* P - Gy */
    .byte 0xb0,0x1c,0xbd,0x1c,0x01,0xe5,0x80,0x65,0x71,0x18,0x14,0xb5,0x83,0xf0,0x61,0xe9
    .byte 0xd4,0x31,0xcc,0xa9,0x94,0xce,0xa1,0x31,0x34,0x49,0xbf,0x97,0xc8,0x40,0xae,0x0a
v_zero64:
    .fill 64, 1, 0x00
v_ff32:
    .fill 32, 1, 0xFF

/* --- RFC 4493 AES-CMAC --- */
v_cmac_k:
    .byte 0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c
v_cmac_m40:
    .byte 0x6b,0xc1,0xbe,0xe2,0x2e,0x40,0x9f,0x96,0xe9,0x3d,0x7e,0x11,0x73,0x93,0x17,0x2a
    .byte 0xae,0x2d,0x8a,0x57,0x1e,0x03,0xac,0x9c,0x9e,0xb7,0x6f,0xac,0x45,0xaf,0x8e,0x51
    .byte 0x30,0xc8,0x1c,0x46,0xa3,0x5c,0xe4,0x11
v_cmac_out0:
    .byte 0xbb,0x1d,0x69,0x29,0xe9,0x59,0x37,0x28,0x7f,0xa3,0x7d,0x12,0x9b,0x75,0x67,0x46
v_cmac_out16:
    .byte 0x07,0x0a,0x16,0xb4,0x6b,0x4d,0x41,0x44,0xf7,0x9b,0xdd,0x9d,0xd0,0x4a,0x28,0x7c
v_cmac_out40:
    .byte 0xdf,0xa6,0x67,0x47,0xde,0x9a,0xe6,0x30,0x30,0xca,0x32,0x61,0x14,0x97,0xc8,0x27

/* --- Bluetooth Spec v5.3 Appendix D (f4, f5, f6, g2, ah, rpa) --- */
v_f4_u:
    .byte 0x20,0xb0,0x03,0xd2,0xf2,0x97,0xbe,0x2c,0x5e,0x2c,0x83,0xa7,0xe9,0xf9,0xa5,0xb9
    .byte 0xef,0xf4,0x91,0x11,0xac,0xf4,0xfd,0xdb,0xcc,0x03,0x01,0x48,0x0e,0x35,0x9d,0xe6
v_f4_v:
    .byte 0x55,0x18,0x8b,0x3d,0x32,0xf6,0xbb,0x9a,0x90,0x0a,0xfc,0xfb,0xee,0xd4,0xe7,0x2a
    .byte 0x59,0xcb,0x9a,0xc2,0xf1,0x9d,0x7c,0xfb,0x6b,0x4f,0xdd,0x49,0xf4,0x7f,0xc5,0xfd
v_f4_x:
    .byte 0xd5,0xcb,0x84,0x54,0xd1,0x77,0x73,0x3e,0xff,0xff,0xb2,0xec,0x71,0x2b,0xae,0xab
v_f4_out:
    .byte 0xf2,0xc9,0x16,0xf1,0x07,0xa9,0xbd,0x1c,0xf1,0xed,0xa1,0xbe,0xa9,0x74,0x87,0x2d

v_f5_n2:
    .byte 0xa6,0xe8,0xe7,0xcc,0x25,0xa7,0x5f,0x6e,0x21,0x65,0x83,0xf7,0xff,0x3d,0xc4,0xcf
v_f5_a1:
    .byte 0x00,0x56,0x12,0x37,0x37,0xbf,0xce
v_f5_a2:
    .byte 0x00,0xa7,0x13,0x70,0x2d,0xcf,0xc1
v_f5_mackey:
    .byte 0x29,0x65,0xf1,0x76,0xa1,0x08,0x4a,0x02,0xfd,0x3f,0x6a,0x20,0xce,0x63,0x6e,0x20
v_f5_ltk:
    .byte 0x69,0x86,0x79,0x11,0x69,0xd7,0xcd,0x23,0x98,0x05,0x22,0xb5,0x94,0x75,0x0a,0x38

v_f6_r:
    .byte 0x12,0xa3,0x34,0x3b,0xb4,0x53,0xbb,0x54,0x08,0xda,0x42,0xd2,0x0c,0x2d,0x0f,0xc8
v_f6_iocap:
    .byte 0x01,0x01,0x02
v_f6_out:
    .byte 0xe3,0xc4,0x73,0x98,0x9c,0xd0,0xe8,0xc5,0xd2,0x6c,0x0b,0x09,0xda,0x95,0x8f,0x61

v_ah_k:
    .byte 0xec,0x02,0x34,0xa3,0x57,0xc8,0xad,0x05,0x34,0x10,0x10,0xa6,0x0a,0x39,0x7d,0x9b
v_ah_k_air:
    .byte 0x9b,0x7d,0x39,0x0a,0xa6,0x10,0x10,0x34,0x05,0xad,0xc8,0x57,0xa3,0x34,0x02,0xec
v_ah_r:
    .byte 0x70,0x81,0x94
v_ah_out:
    .byte 0x0d,0xfb,0xaa
v_rpa_ok:
    .byte 0xaa,0xfb,0x0d,0x94,0x81,0x70
v_rpa_tamper:
    .byte 0xab,0xfb,0x0d,0x94,0x81,0x70
v_rpa_irk2_air:
    .byte 0x4d,0xf5,0x3c,0x0d,0xc9,0x7b,0xd2,0x7b,0x46,0x64,0xed,0x58,0xc1,0x58,0x39,0x8b
v_rpa_ok2:
    .byte 0x92,0xf2,0x8f,0x84,0x72,0x4f
v_rpa_static:
    .byte 0x92,0xf2,0x8f,0x84,0x72,0xcf

/* --- ATT Test Vectors --- */
v_dev_addr:
    .byte 0x11,0x22,0x33,0x44,0x55,0xC6
v_peer_addr:
    .byte 0xA1,0xB2,0xC3,0xD4,0xE5,0x47
v_peer_id_addr:
    .byte 0x07,0x02,0x03,0x04,0x05,0x06
v_peer_irk_air:
    .byte 0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xAA,0xBB,0xCC,0xDD,0xEE,0xFF,0x07

v_att_mtu_517:    .byte 0x02, 0x05, 0x02
v_att_mtu_rsp:    .byte 0x03, 0xFB, 0x00
v_att_grp1_req:   .byte 0x10, 0x01, 0x00, 0xFF, 0xFF, 0x00, 0x28
v_att_grp1_exp:   .byte 0x11, 0x06, 0x01, 0x00, 0x05, 0x00, 0x00, 0x18, 0x06, 0x00, 0x06, 0x00, 0x01, 0x18
v_att_grp7_req:   .byte 0x10, 0x07, 0x00, 0xFF, 0xFF, 0x00, 0x28
v_att_grp7_exp:   .byte 0x11, 0x14, 0x07, 0x00, 0xFF, 0xFF
                  .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x01,0x00,0x40,0x6E
v_att_grp8_req:   .byte 0x10, 0x08, 0x00, 0xFF, 0xFF, 0x00, 0x28
v_att_grp8_exp:   .byte 0x01, 0x10, 0x08, 0x00, 0x0A
v_att_rbt_nus:    .byte 0x08, 0x07, 0x00, 0xFF, 0xFF, 0x03, 0x28
v_att_fi_12_req:  .byte 0x04, 0x0C, 0x00, 0xFF, 0xFF
v_att_fi_12_exp:  .byte 0x05, 0x01, 0x0C, 0x00, 0x02, 0x29
v_att_read_name:  .byte 0x0A, 0x03, 0x00
v_att_name_exp:   .byte 0x0B
                  .ascii "MeshCore-ASM"
v_att_w_cccd_1:   .byte 0x12, 0x0C, 0x00, 0x01, 0x00
v_att_w_cccd_err: .byte 0x01, 0x12, 0x0C, 0x00, 0x05
v_att_w_rx_req:   .byte 0x12, 0x09, 0x00
                  .ascii "HelloNUS"
v_att_w_rx_cmd:   .byte 0x52, 0x09, 0x00
                  .ascii "Cmd"
v_att_ntf_msg:    .ascii "TxMsg"
v_att_ntf_exp:    .byte 0x1B, 0x0B, 0x00
                  .ascii "TxMsg"

/* --- SMP Request PDUs --- */
v_smp_req_valid:  .byte 0x01, 0x04, 0x00, 0x0D, 16, 0x02, 0x02
v_smp_rsp_exp:    .byte 0x02, 0x00, 0x00, 0x0D, 16, 0x02, 0x02
v_smp_req_legacy: .byte 0x01, 0x04, 0x00, 0x05, 16, 0x02, 0x02
v_smp_req_shortk: .byte 0x01, 0x04, 0x00, 0x0D,  7, 0x02, 0x02
v_smp_req_oob:    .byte 0x01, 0x04, 0x01, 0x0D, 16, 0x02, 0x02
v_smp_req_nokb:   .byte 0x01, 0x03, 0x00, 0x0D, 16, 0x02, 0x02

/* ============================================================================
 * BSS Scratch Buffers
 * ============================================================================ */
    .section .bss, "aw", %nobits
    .balign 8
buf_host:      .space BLE_HOST_SIZE
buf_out:       .space 128
buf_out2:      .space 128
buf_pub_a:     .space 64
buf_pub_b:     .space 64
buf_dh1:       .space 32
buf_dh2:       .space 32
buf_bad_pt:    .space 64
buf_mackey:    .space 16
buf_ltk:       .space 16
buf_pdu_tx:    .space 128
buf_pdu_rx:    .space 128
/* Peer-side SMP simulator state */
sim_host_pub:  .space 64
sim_dhkey:     .space 32
sim_na:        .space 16
sim_nb:        .space 16
sim_confirm:   .space 16
sim_mackey:    .space 16
sim_ltk:       .space 16
sim_ltk_air:   .space 16
sim_ea:        .space 16
sim_eb:        .space 16
sim_a1:        .space 8
sim_a2:        .space 8
sim_r16:       .space 16
sim_iocap:     .space 4
sim_rpa:       .space 8

/* ============================================================================
 * Test Runner Helpers (Linux ARM EABI)
 * ============================================================================ */
    .section .text, "ax", %progbits

    .thumb_func
    .type sys_write, %function
sys_write:
    push    {r7, lr}
    mov     r2, r1
    mov     r1, r0
    movs    r0, #1
    movs    r7, #4                  /* __NR_write */
    svc     #0
    pop     {r7, pc}
    .size sys_write, .-sys_write

    .thumb_func
    .type sys_exit, %function
sys_exit:
    movs    r7, #1                  /* __NR_exit */
    svc     #0
    b       .
    .size sys_exit, .-sys_exit

    .thumb_func
    .type print_cstr, %function
print_cstr:
    push    {r4, lr}
    mov     r4, r0
    movs    r1, #0
.Lstrlen:
    ldrb    r2, [r4, r1]
    cbz     r2, .Lstrlen_done
    adds    r1, r1, #1
    b       .Lstrlen
.Lstrlen_done:
    mov     r0, r4
    bl      sys_write
    pop     {r4, pc}
    .size print_cstr, .-print_cstr

    .thumb_func
    .type print_result, %function
print_result:
    push    {r4-r5, lr}
    sub     sp, sp, #4
    mov     r4, r0
    mov     r5, r1
    cbz     r5, .Lpr_fail
    ldr     r0, =msg_pass_pfx
    movs    r1, #7
    bl      sys_write
    mov     r0, r4
    bl      print_cstr
    ldr     r0, =msg_nl
    movs    r1, #1
    bl      sys_write
    add     sp, sp, #4
    pop     {r4-r5, pc}
.Lpr_fail:
    ldr     r0, =msg_fail_pfx
    movs    r1, #7
    bl      sys_write
    mov     r0, r4
    bl      print_cstr
    ldr     r0, =msg_nl
    movs    r1, #1
    bl      sys_write
    movs    r0, #1
    bl      sys_exit
    .size print_result, .-print_result

    .thumb_func
    .type memeq, %function
memeq:
    push    {r4, lr}
    movs    r3, #0
.Lmeq:
    cbz     r2, .Lmeq_done
    ldrb    r4, [r0], #1
    ldrb    r12, [r1], #1
    eor     r4, r4, r12
    orr     r3, r3, r4
    subs    r2, r2, #1
    b       .Lmeq
.Lmeq_done:
    clz     r0, r3
    lsrs    r0, r0, #5
    pop     {r4, pc}
    .size memeq, .-memeq

    .thumb_func
    .type memcpy_t, %function
memcpy_t:
    cbz     r2, .Lmcpt_done
.Lmcpt:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lmcpt
.Lmcpt_done:
    bx      lr
    .size memcpy_t, .-memcpy_t

    .thumb_func
    .type flip_copy_t, %function
flip_copy_t:
    cbz     r2, .Lfct_done
    adds    r1, r1, r2
.Lfct:
    ldrb    r3, [r1, #-1]!
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lfct
.Lfct_done:
    bx      lr
    .size flip_copy_t, .-flip_copy_t

/* Helper: trigger one wrong-passkey SMP failure on buf_host at now_ms (r0).
 * Returns r0 = 1 if host answered PAIRING_FAILED(0x04), else 0. */
    .thumb_func
    .type trigger_wrong_passkey_fail, %function
trigger_wrong_passkey_fail:
    push    {r4-r6, lr}
    sub     sp, sp, #16             /* outgoing stack args */
    mov     r4, r0                  /* now_ms */

    /* 1. PAIRING_REQ */
    ldr     r0, =buf_pdu_rx
    str     r0, [sp, #0]
    movs    r0, #128
    str     r0, [sp, #4]
    ldr     r0, =buf_host
    mov     r1, r4
    ldr     r2, =v_smp_req_valid
    movs    r3, #7
    bl      mc_ble_handle_smp
    cmp     r0, #7
    bne     .Lwpf_fail
    ldr     r0, =buf_pdu_rx
    ldrb    r0, [r0, #0]
    cmp     r0, #SMP_OP_PAIRING_RSP
    bne     .Lwpf_fail

    /* 2. PUBLIC_KEY (using v_s2_pk_a flipped to LE) */
    ldr     r5, =buf_pdu_tx
    movs    r0, #SMP_OP_PUBLIC_KEY
    strb    r0, [r5, #0]
    adds    r0, r5, #1
    ldr     r1, =v_s2_pk_a
    movs    r2, #32
    bl      flip_copy_t
    adds    r0, r5, #33
    ldr     r1, =v_s2_pk_a
    adds    r1, r1, #32
    movs    r2, #32
    bl      flip_copy_t

    ldr     r0, =buf_pdu_rx
    str     r0, [sp, #0]
    movs    r0, #128
    str     r0, [sp, #4]
    ldr     r0, =buf_host
    mov     r1, r4
    mov     r2, r5
    movs    r3, #65
    bl      mc_ble_handle_smp
    cmp     r0, #65
    bne     .Lwpf_fail

    /* 3. PAIRING_CONFIRM (bogus zeros) */
    movs    r0, #SMP_OP_PAIRING_CONFIRM
    strb    r0, [r5, #0]
    movs    r0, #0
    str     r0, [r5, #1]
    str     r0, [r5, #5]
    str     r0, [r5, #9]
    str     r0, [r5, #13]

    ldr     r0, =buf_pdu_rx
    str     r0, [sp, #0]
    movs    r0, #128
    str     r0, [sp, #4]
    ldr     r0, =buf_host
    mov     r1, r4
    mov     r2, r5
    movs    r3, #17
    bl      mc_ble_handle_smp
    cmp     r0, #17
    bne     .Lwpf_fail

    /* 4. PAIRING_RANDOM (does not match bogus confirm -> PAIRING_FAILED 0x04) */
    movs    r0, #SMP_OP_PAIRING_RANDOM
    strb    r0, [r5, #0]
    ldr     r0, =buf_pdu_rx
    str     r0, [sp, #0]
    movs    r0, #128
    str     r0, [sp, #4]
    ldr     r0, =buf_host
    mov     r1, r4
    mov     r2, r5
    movs    r3, #17
    bl      mc_ble_handle_smp
    cmp     r0, #2
    bne     .Lwpf_fail
    ldr     r0, =buf_pdu_rx
    ldrb    r1, [r0, #0]
    cmp     r1, #SMP_OP_PAIRING_FAILED
    bne     .Lwpf_fail
    ldrb    r1, [r0, #1]
    cmp     r1, #0x04               /* ConfirmValueFailed */
    bne     .Lwpf_fail

    movs    r0, #1
    add     sp, sp, #16
    pop     {r4-r6, pc}
.Lwpf_fail:
    movs    r0, #0
    add     sp, sp, #16
    pop     {r4-r6, pc}
    .size trigger_wrong_passkey_fail, .-trigger_wrong_passkey_fail

/* ============================================================================
 * Entry Point: _start
 * ============================================================================ */
    .global _start
    .thumb_func
    .type _start, %function
_start:
    mov     r0, sp
    bic     r0, r0, #7
    mov     sp, r0
    sub     sp, sp, #32             /* outgoing stack arguments */

    /* ========================================================================
     * 1. P-256 Set 1 Keygen A & B
     * ======================================================================== */
    ldr     r0, =v_s1_sk_a
    ldr     r1, =buf_pub_a
    bl      mc_p256_pubkey
    mov     r4, r0
    ldr     r0, =buf_pub_a
    ldr     r1, =v_s1_pk_a
    movs    r2, #64
    bl      memeq
    and     r4, r4, r0

    ldr     r0, =v_s1_sk_b
    ldr     r1, =buf_pub_b
    bl      mc_p256_pubkey
    and     r4, r4, r0
    ldr     r0, =buf_pub_b
    ldr     r1, =v_s1_pk_b
    movs    r2, #64
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_p256_s1_kg
    bl      print_result

    /* ========================================================================
     * 2. P-256 Set 1 ECDH(sk_a, pk_b) == dhkey AND ECDH(sk_b, pk_a=DEBUG) == 0
     * ======================================================================== */
    ldr     r0, =v_s1_sk_a
    ldr     r1, =buf_pub_b
    ldr     r2, =buf_dh1
    bl      mc_p256_ecdh
    mov     r4, r0
    ldr     r0, =buf_dh1
    ldr     r1, =v_s1_dh
    movs    r2, #32
    bl      memeq
    and     r4, r4, r0

    /* Reject DEBUG_PUBLIC_KEY (Set 1 pub_a) */
    ldr     r0, =v_s1_sk_b
    ldr     r1, =buf_pub_a
    ldr     r2, =buf_dh2
    bl      mc_p256_ecdh
    eor     r0, r0, #1              /* MUST return 0 */
    and     r1, r4, r0
    ldr     r0, =t_p256_s1_dh
    bl      print_result

    /* ========================================================================
     * 3. P-256 Set 2 Keygen A & B
     * ======================================================================== */
    ldr     r0, =v_s2_sk_a
    ldr     r1, =buf_pub_a
    bl      mc_p256_pubkey
    mov     r4, r0
    ldr     r0, =buf_pub_a
    ldr     r1, =v_s2_pk_a
    movs    r2, #64
    bl      memeq
    and     r4, r4, r0

    ldr     r0, =v_s2_sk_b
    ldr     r1, =buf_pub_b
    bl      mc_p256_pubkey
    and     r4, r4, r0
    ldr     r0, =buf_pub_b
    ldr     r1, =v_s2_pk_b
    movs    r2, #64
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_p256_s2_kg
    bl      print_result

    /* ========================================================================
     * 4. P-256 Set 2 ECDH symmetric (both directions match v_s2_dh)
     * ======================================================================== */
    ldr     r0, =v_s2_sk_a
    ldr     r1, =buf_pub_b
    ldr     r2, =buf_dh1
    bl      mc_p256_ecdh
    mov     r4, r0
    ldr     r0, =buf_dh1
    ldr     r1, =v_s2_dh
    movs    r2, #32
    bl      memeq
    and     r4, r4, r0

    ldr     r0, =v_s2_sk_b
    ldr     r1, =buf_pub_a
    ldr     r2, =buf_dh2
    bl      mc_p256_ecdh
    and     r4, r4, r0
    ldr     r0, =buf_dh2
    ldr     r1, =v_s2_dh
    movs    r2, #32
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_p256_s2_dh
    bl      print_result

    /* ========================================================================
     * 5. P-256 (n - 1) * G == -G = (Gx, p - Gy)
     * ======================================================================== */
    ldr     r0, =v_n_minus_1
    ldr     r1, =buf_out
    bl      mc_p256_pubkey
    mov     r4, r0
    ldr     r0, =buf_out
    ldr     r1, =v_neg_g_be
    movs    r2, #64
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_p256_nm1
    bl      print_result

    /* ========================================================================
     * 6. P-256 Reject scalar 0, scalar N, scalar 0xFF..FF
     * ======================================================================== */
    ldr     r0, =v_zero64
    ldr     r1, =buf_out
    bl      mc_p256_pubkey
    eor     r4, r0, #1

    ldr     r0, =v_n_be
    ldr     r1, =buf_out
    bl      mc_p256_pubkey
    eor     r0, r0, #1
    and     r4, r4, r0

    ldr     r0, =v_ff32
    ldr     r1, =buf_out
    bl      mc_p256_pubkey
    eor     r0, r0, #1
    and     r4, r4, r0

    ldr     r0, =v_zero64
    ldr     r1, =buf_pub_b
    ldr     r2, =buf_dh1
    bl      mc_p256_ecdh
    eor     r0, r0, #1
    and     r4, r4, r0

    ldr     r0, =v_n_be
    ldr     r1, =buf_pub_b
    ldr     r2, =buf_dh1
    bl      mc_p256_ecdh
    eor     r0, r0, #1
    and     r1, r4, r0
    ldr     r0, =t_p256_bad_sc
    bl      print_result

    /* ========================================================================
     * 7. P-256 Reject infinity, x >= P, y >= P, off-curve, own public key
     * ======================================================================== */
    /* Infinity (0,0) */
    ldr     r0, =v_s2_sk_a
    ldr     r1, =v_zero64
    ldr     r2, =buf_dh1
    bl      mc_p256_ecdh
    eor     r4, r0, #1

    /* x == P */
    ldr     r0, =buf_bad_pt
    ldr     r1, =v_p_be
    movs    r2, #32
    bl      memcpy_t
    ldr     r0, =buf_bad_pt
    adds    r0, r0, #32
    ldr     r1, =buf_pub_b
    adds    r1, r1, #32
    movs    r2, #32
    bl      memcpy_t
    ldr     r0, =v_s2_sk_a
    ldr     r1, =buf_bad_pt
    ldr     r2, =buf_dh1
    bl      mc_p256_ecdh
    eor     r0, r0, #1
    and     r4, r4, r0

    /* y == P */
    ldr     r0, =buf_bad_pt
    ldr     r1, =buf_pub_b
    movs    r2, #32
    bl      memcpy_t
    ldr     r0, =buf_bad_pt
    adds    r0, r0, #32
    ldr     r1, =v_p_be
    movs    r2, #32
    bl      memcpy_t
    ldr     r0, =v_s2_sk_a
    ldr     r1, =buf_bad_pt
    ldr     r2, =buf_dh1
    bl      mc_p256_ecdh
    eor     r0, r0, #1
    and     r4, r4, r0

    /* Off-curve (flip bit 0 of y) */
    ldr     r0, =buf_bad_pt
    ldr     r1, =buf_pub_b
    movs    r2, #64
    bl      memcpy_t
    ldr     r1, =buf_bad_pt
    ldrb    r0, [r1, #63]
    eor     r0, r0, #1
    strb    r0, [r1, #63]
    ldr     r0, =v_s2_sk_a
    ldr     r2, =buf_dh1
    bl      mc_p256_ecdh
    eor     r0, r0, #1
    and     r4, r4, r0

    /* Own public key reflected back */
    ldr     r0, =v_s2_sk_a
    ldr     r1, =buf_pub_a
    ldr     r2, =buf_dh1
    bl      mc_p256_ecdh
    eor     r0, r0, #1
    and     r1, r4, r0
    ldr     r0, =t_p256_bad_pt
    bl      print_result

    /* ========================================================================
     * 8. RFC 4493 AES-CMAC (0B, 16B, 40B)
     * ======================================================================== */
    ldr     r0, =v_cmac_k
    ldr     r1, =v_cmac_m40
    movs    r2, #0
    ldr     r3, =buf_out
    bl      mc_ble_cmac
    ldr     r0, =buf_out
    ldr     r1, =v_cmac_out0
    movs    r2, #16
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_cmac_0
    bl      print_result

    ldr     r0, =v_cmac_k
    ldr     r1, =v_cmac_m40
    movs    r2, #16
    ldr     r3, =buf_out
    bl      mc_ble_cmac
    ldr     r0, =buf_out
    ldr     r1, =v_cmac_out16
    movs    r2, #16
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_cmac_16
    bl      print_result

    ldr     r0, =v_cmac_k
    ldr     r1, =v_cmac_m40
    movs    r2, #40
    ldr     r3, =buf_out
    bl      mc_ble_cmac
    ldr     r0, =buf_out
    ldr     r1, =v_cmac_out40
    movs    r2, #16
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_cmac_40
    bl      print_result

    /* ========================================================================
     * 9. Bluetooth Spec v5.3 Appendix D: f4, f5, f6, g2, ah & rpa_resolves
     * ======================================================================== */
    /* f4 */
    ldr     r0, =buf_out
    str     r0, [sp, #0]
    ldr     r0, =v_f4_u
    ldr     r1, =v_f4_v
    ldr     r2, =v_f4_x
    movs    r3, #0
    bl      mc_ble_f4
    ldr     r0, =buf_out
    ldr     r1, =v_f4_out
    movs    r2, #16
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_f4
    bl      print_result

    /* f5 (mackey + ltk) */
    ldr     r0, =v_f5_a2
    str     r0, [sp, #0]
    ldr     r0, =buf_mackey
    str     r0, [sp, #4]
    ldr     r0, =buf_ltk
    str     r0, [sp, #8]
    ldr     r0, =v_s1_dh
    ldr     r1, =v_f4_x             /* f5_n1 == f4_x */
    ldr     r2, =v_f5_n2
    ldr     r3, =v_f5_a1
    bl      mc_ble_f5
    ldr     r0, =buf_mackey
    ldr     r1, =v_f5_mackey
    movs    r2, #16
    bl      memeq
    mov     r4, r0
    ldr     r0, =buf_ltk
    ldr     r1, =v_f5_ltk
    movs    r2, #16
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_f5
    bl      print_result

    /* f6 */
    ldr     r0, =v_f6_iocap
    str     r0, [sp, #0]
    ldr     r0, =v_f5_a1
    str     r0, [sp, #4]
    ldr     r0, =v_f5_a2
    str     r0, [sp, #8]
    ldr     r0, =buf_out
    str     r0, [sp, #12]
    ldr     r0, =v_f5_mackey
    ldr     r1, =v_f4_x
    ldr     r2, =v_f5_n2
    ldr     r3, =v_f6_r
    bl      mc_ble_f6
    ldr     r0, =buf_out
    ldr     r1, =v_f6_out
    movs    r2, #16
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_f6
    bl      print_result

    /* g2 -> 938554 (0x2f9ed5ba mod 1,000,000) */
    ldr     r0, =v_f4_u
    ldr     r1, =v_f4_v
    ldr     r2, =v_f4_x
    ldr     r3, =v_f5_n2
    bl      mc_ble_g2
    ldr     r1, =938554
    cmp     r0, r1
    ite     eq
    moveq   r1, #1
    movne   r1, #0
    ldr     r0, =t_g2
    bl      print_result

    /* ah + rpa_resolves (valid, tampered, second valid, static addr) */
    ldr     r0, =v_ah_k
    ldr     r1, =v_ah_r
    ldr     r2, =buf_out
    bl      mc_ble_ah
    ldr     r0, =buf_out
    ldr     r1, =v_ah_out
    movs    r2, #3
    bl      memeq
    mov     r4, r0

    ldr     r0, =v_ah_k_air
    ldr     r1, =v_rpa_ok
    bl      mc_ble_rpa_resolves
    and     r4, r4, r0

    ldr     r0, =v_ah_k_air
    ldr     r1, =v_rpa_tamper
    bl      mc_ble_rpa_resolves
    eor     r0, r0, #1
    and     r4, r4, r0

    ldr     r0, =v_rpa_irk2_air
    ldr     r1, =v_rpa_ok2
    bl      mc_ble_rpa_resolves
    and     r4, r4, r0

    ldr     r0, =v_rpa_irk2_air
    ldr     r1, =v_rpa_static
    bl      mc_ble_rpa_resolves
    eor     r0, r0, #1
    and     r1, r4, r0
    ldr     r0, =t_ah_rpa
    bl      print_result

    /* ========================================================================
     * 10. ATT / GATT Nordic UART Service Discovery
     * ======================================================================== */
    ldr     r0, =buf_host
    ldr     r1, =v_dev_addr
    ldr     r2, =123456
    bl      mc_ble_init

    /* Read By Group Type at default MTU=23 (handles 1..0xFFFF -> GAP + GATT) */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_grp1_req
    movs    r2, #7
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #14
    ite     eq
    moveq   r4, #1
    movne   r4, #0
    ldr     r0, =buf_pdu_rx
    ldr     r1, =v_att_grp1_exp
    movs    r2, #14
    bl      memeq
    and     r4, r4, r0

    /* Read By Group Type (handles 7..0xFFFF -> Nordic UART 128-bit UUID) */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_grp7_req
    movs    r2, #7
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #22
    it      ne
    movne   r4, #0
    ldr     r0, =buf_pdu_rx
    ldr     r1, =v_att_grp7_exp
    movs    r2, #22
    bl      memeq
    and     r4, r4, r0

    /* Read By Group Type (handles 8..0xFFFF -> ATTRIBUTE_NOT_FOUND) */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_grp8_req
    movs    r2, #7
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #5
    it      ne
    movne   r4, #0
    ldr     r0, =buf_pdu_rx
    ldr     r1, =v_att_grp8_exp
    movs    r2, #5
    bl      memeq
    and     r4, r4, r0

    /* Exchange MTU (517 -> clamped 251) */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_mtu_517
    movs    r2, #3
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #3
    it      ne
    movne   r4, #0
    ldr     r0, =buf_pdu_rx
    ldr     r1, =v_att_mtu_rsp
    movs    r2, #3
    bl      memeq
    and     r4, r4, r0
    ldr     r0, =buf_host
    ldrh    r0, [r0, #BLE_OFF_MTU]
    cmp     r0, #251
    it      ne
    movne   r4, #0

    /* Read By Type (7..0xFFFF, 0x2803) at MTU=251 -> both RX(8) and TX(10) = 44B */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_rbt_nus
    movs    r2, #7
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #44
    it      ne
    movne   r4, #0
    ldr     r0, =buf_pdu_rx
    ldrb    r1, [r0, #0]            /* 0x09 */
    cmp     r1, #0x09
    it      ne
    movne   r4, #0
    ldrb    r1, [r0, #1]            /* pair len = 21 */
    cmp     r1, #21
    it      ne
    movne   r4, #0
    ldrb    r1, [r0, #23]           /* second handle = 10 */
    cmp     r1, #10
    it      ne
    movne   r4, #0

    /* Find Info (12..0xFFFF -> CCCD 0x2902) */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_fi_12_req
    movs    r2, #5
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #6
    it      ne
    movne   r4, #0
    ldr     r0, =buf_pdu_rx
    ldr     r1, =v_att_fi_12_exp
    movs    r2, #6
    bl      memeq
    and     r4, r4, r0

    /* Read Device Name (handle 3 -> "MeshCore-ASM") */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_read_name
    movs    r2, #3
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #13
    it      ne
    movne   r4, #0
    ldr     r0, =buf_pdu_rx
    ldr     r1, =v_att_name_exp
    movs    r2, #13
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_att_disc
    bl      print_result

    /* ========================================================================
     * 11. ATT Auth Guard, NUS RX Write (Req + Cmd), CCCD Enable & TX Notify
     * ======================================================================== */
    /* Unauthenticated CCCD write -> INSUFFICIENT_AUTHENTICATION (0x05) */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_w_cccd_1
    movs    r2, #5
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #5
    ite     eq
    moveq   r4, #1
    movne   r4, #0
    ldr     r0, =buf_pdu_rx
    ldr     r1, =v_att_w_cccd_err
    movs    r2, #5
    bl      memeq
    and     r4, r4, r0

    /* Unauthenticated notify -> 0 */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_ntf_msg
    movs    r2, #5
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_build_notify
    cmp     r0, #0
    it      ne
    movne   r4, #0

    /* Authenticate link, enable CCCD, write RX (Req & Cmd), build Notify */
    ldr     r0, =buf_host
    movs    r1, #1
    strb    r1, [r0, #BLE_OFF_AUTHENTICATED]

    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_w_cccd_1
    movs    r2, #5
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #1
    it      ne
    movne   r4, #0
    ldr     r0, =buf_pdu_rx
    ldrb    r0, [r0, #0]
    cmp     r0, #ATT_OP_WRITE_RSP
    it      ne
    movne   r4, #0

    /* WRITE_REQ to RX handle 9 ("HelloNUS") */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_w_rx_req
    movs    r2, #11
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #1
    it      ne
    movne   r4, #0
    ldr     r0, =buf_host
    ldrh    r1, [r0, #BLE_OFF_RX_LEN]
    cmp     r1, #8
    it      ne
    movne   r4, #0
    add     r0, r0, #BLE_OFF_RX_BUF
    ldr     r1, =v_att_w_rx_req
    adds    r1, r1, #3
    movs    r2, #8
    bl      memeq
    and     r4, r4, r0

    /* WRITE_CMD to RX handle 9 ("Cmd") -> silent (returns 0), updates rx_buf */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_w_rx_cmd
    movs    r2, #6
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_handle_att
    cmp     r0, #0
    it      ne
    movne   r4, #0
    ldr     r0, =buf_host
    ldrh    r1, [r0, #BLE_OFF_RX_LEN]
    cmp     r1, #3
    it      ne
    movne   r4, #0

    /* Build TX notification ("TxMsg") -> [0x1B, 11, 0, "TxMsg"] */
    movs    r0, #128
    str     r0, [sp, #0]
    ldr     r0, =buf_host
    ldr     r1, =v_att_ntf_msg
    movs    r2, #5
    ldr     r3, =buf_pdu_rx
    bl      mc_ble_build_notify
    cmp     r0, #8
    it      ne
    movne   r4, #0
    ldr     r0, =buf_pdu_rx
    ldr     r1, =v_att_ntf_exp
    movs    r2, #8
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_att_rw_ntf
    bl      print_result

    /* ========================================================================
     * 12. SMP Refusals (legacy, short key, OOB, no keyboard)
     * ======================================================================== */
    ldr     r0, =buf_host
    ldr     r1, =v_dev_addr
    ldr     r2, =654321
    bl      mc_ble_init
    /* Set peer address on host */
    ldr     r0, =buf_host
    adds    r0, r0, #BLE_OFF_PEER_ADDR
    ldr     r1, =v_peer_addr
    movs    r2, #6
    bl      memcpy_t

    movs    r4, #1
    /* Legacy -> 0x03 */
    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movs r1, #100; ldr r2, =v_smp_req_legacy; movs r3, #7
    bl      mc_ble_handle_smp
    cmp     r0, #2; it ne; movne r4, #0
    ldr     r0, =buf_pdu_rx; ldrb r1, [r0, #1]; cmp r1, #0x03; it ne; movne r4, #0

    /* Short key -> 0x06 */
    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movs r1, #100; ldr r2, =v_smp_req_shortk; movs r3, #7
    bl      mc_ble_handle_smp
    cmp     r0, #2; it ne; movne r4, #0
    ldr     r0, =buf_pdu_rx; ldrb r1, [r0, #1]; cmp r1, #0x06; it ne; movne r4, #0

    /* OOB -> 0x02 */
    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movs r1, #100; ldr r2, =v_smp_req_oob; movs r3, #7
    bl      mc_ble_handle_smp
    cmp     r0, #2; it ne; movne r4, #0
    ldr     r0, =buf_pdu_rx; ldrb r1, [r0, #1]; cmp r1, #0x02; it ne; movne r4, #0

    /* No keyboard -> 0x03 */
    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movs r1, #100; ldr r2, =v_smp_req_nokb; movs r3, #7
    bl      mc_ble_handle_smp
    cmp     r0, #2; it ne; movne r4, #0
    ldr     r0, =buf_pdu_rx; ldrb r1, [r0, #1]; cmp r1, #0x03; it ne; movne r4, #0

    mov     r1, r4
    ldr     r0, =t_smp_refuse
    bl      print_result

    /* ========================================================================
     * 13. Full 20-Round SMP LESC Passkey Handshake (passkey = 654321)
     * ======================================================================== */
    movs    r4, #1

    /* Step A: PAIRING_REQ -> PAIRING_RSP */
    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movw r1, #500; ldr r2, =v_smp_req_valid; movs r3, #7
    bl      mc_ble_handle_smp
    cmp     r0, #7; it ne; movne r4, #0
    ldr     r0, =buf_pdu_rx
    ldr     r1, =v_smp_rsp_exp
    movs    r2, #7
    bl      memeq
    and     r4, r4, r0

    /* Step B: Peer sends PUBLIC_KEY (v_s2_sk_a / v_s2_pk_a), gets host pubkey */
    ldr     r5, =buf_pdu_tx
    movs    r0, #SMP_OP_PUBLIC_KEY
    strb    r0, [r5, #0]
    adds    r0, r5, #1
    ldr     r1, =v_s2_pk_a
    movs    r2, #32
    bl      flip_copy_t
    adds    r0, r5, #33
    ldr     r1, =v_s2_pk_a
    adds    r1, r1, #32
    movs    r2, #32
    bl      flip_copy_t

    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movw r1, #510; mov r2, r5; movs r3, #65
    bl      mc_ble_handle_smp
    cmp     r0, #65; it ne; movne r4, #0
    ldr     r6, =buf_pdu_rx
    ldrb    r0, [r6, #0]
    cmp     r0, #SMP_OP_PUBLIC_KEY
    it      ne
    movne   r4, #0

    /* Un-flip host public key into sim_host_pub (BE) and compute peer DHKey */
    ldr     r0, =sim_host_pub
    adds    r1, r6, #1
    movs    r2, #32
    bl      flip_copy_t
    ldr     r0, =sim_host_pub
    adds    r0, r0, #32
    adds    r1, r6, #33
    movs    r2, #32
    bl      flip_copy_t

    ldr     r0, =v_s2_sk_a
    ldr     r1, =sim_host_pub
    ldr     r2, =sim_dhkey
    bl      mc_p256_ecdh
    and     r4, r4, r0

    /* Step C: 20 rounds of CONFIRM / RANDOM (r7 = round 0..19) */
    movs    r7, #0
.Llesc_round:
    /* Build distinct peer nonce sim_na[0..15] for this round */
    ldr     r0, =sim_na
    movs    r1, #0
.Lfill_na:
    adds    r2, r1, r7
    eor     r2, r2, #0xA5
    strb    r2, [r0, r1]
    adds    r1, r1, #1
    cmp     r1, #16
    bne     .Lfill_na

    /* z = 0x80 | ((654321 >> round) & 1) */
    ldr     r8, =654321
    lsr     r8, r8, r7
    and     r8, r8, #1
    orr     r8, r8, #0x80

    /* Ca = f4(peer_pk_x, host_pk_x, sim_na, z) -> sim_confirm */
    ldr     r0, =sim_confirm
    str     r0, [sp, #0]
    ldr     r0, =v_s2_pk_a
    ldr     r1, =sim_host_pub
    ldr     r2, =sim_na
    mov     r3, r8
    bl      mc_ble_f4

    /* Send PAIRING_CONFIRM(flip(Ca)) */
    ldr     r5, =buf_pdu_tx
    movs    r0, #SMP_OP_PAIRING_CONFIRM
    strb    r0, [r5, #0]
    adds    r0, r5, #1
    ldr     r1, =sim_confirm
    movs    r2, #16
    bl      flip_copy_t

    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movw r1, #600; mov r2, r5; movs r3, #17
    bl      mc_ble_handle_smp
    cmp     r0, #17; it ne; movne r4, #0
    ldr     r6, =buf_pdu_rx
    ldrb    r0, [r6, #0]
    cmp     r0, #SMP_OP_PAIRING_CONFIRM
    it      ne
    movne   r4, #0

    /* Save host's confirm (BE) in buf_out2 */
    ldr     r0, =buf_out2
    adds    r1, r6, #1
    movs    r2, #16
    bl      flip_copy_t

    /* Send PAIRING_RANDOM(flip(sim_na)) */
    movs    r0, #SMP_OP_PAIRING_RANDOM
    strb    r0, [r5, #0]
    adds    r0, r5, #1
    ldr     r1, =sim_na
    movs    r2, #16
    bl      flip_copy_t

    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movw r1, #610; mov r2, r5; movs r3, #17
    bl      mc_ble_handle_smp
    cmp     r0, #17; it ne; movne r4, #0
    ldrb    r0, [r6, #0]
    cmp     r0, #SMP_OP_PAIRING_RANDOM
    it      ne
    movne   r4, #0

    /* Un-flip host's nonce Nb -> sim_nb and verify host's Cb == f4(host_x, peer_x, Nb, z) */
    ldr     r0, =sim_nb
    adds    r1, r6, #1
    movs    r2, #16
    bl      flip_copy_t

    ldr     r0, =buf_out
    str     r0, [sp, #0]
    ldr     r0, =sim_host_pub
    ldr     r1, =v_s2_pk_a
    ldr     r2, =sim_nb
    mov     r3, r8
    bl      mc_ble_f4

    ldr     r0, =buf_out
    ldr     r1, =buf_out2
    movs    r2, #16
    bl      memeq
    and     r4, r4, r0

    adds    r7, r7, #1
    cmp     r7, #20
    bne     .Llesc_round

    /* Step D: Compute peer f5(dhkey, Na, Nb, peer_a1, local_a2) -> MacKey, LTK */
    ldr     r0, =sim_a1
    movs    r1, #1
    strb    r1, [r0, #0]
    adds    r0, r0, #1
    ldr     r1, =v_peer_addr
    movs    r2, #6
    bl      flip_copy_t

    ldr     r0, =sim_a2
    movs    r1, #1
    strb    r1, [r0, #0]
    adds    r0, r0, #1
    ldr     r1, =v_dev_addr
    movs    r2, #6
    bl      flip_copy_t

    ldr     r0, =sim_a2;     str r0, [sp, #0]
    ldr     r0, =sim_mackey; str r0, [sp, #4]
    ldr     r0, =sim_ltk;    str r0, [sp, #8]
    ldr     r0, =sim_dhkey
    ldr     r1, =sim_na
    ldr     r2, =sim_nb
    ldr     r3, =sim_a1
    bl      mc_ble_f5

    /* Build r16 = [0*12, passkey_be32] */
    ldr     r0, =sim_r16
    movs    r1, #0
    str     r1, [r0, #0]
    str     r1, [r0, #4]
    str     r1, [r0, #8]
    ldr     r1, =654321
    rev     r1, r1
    str     r1, [r0, #12]

    /* Compute Ea = f6(MacKey, Na, Nb, r16, [0x0D, 0, 0x04], a1, a2) */
    ldr     r0, =sim_iocap
    movs    r1, #0x0D; strb r1, [r0, #0]
    movs    r1, #0x00; strb r1, [r0, #1]
    movs    r1, #0x04; strb r1, [r0, #2]

    ldr     r0, =sim_iocap; str r0, [sp, #0]
    ldr     r0, =sim_a1;    str r0, [sp, #4]
    ldr     r0, =sim_a2;    str r0, [sp, #8]
    ldr     r0, =sim_ea;    str r0, [sp, #12]
    ldr     r0, =sim_mackey
    ldr     r1, =sim_na
    ldr     r2, =sim_nb
    ldr     r3, =sim_r16
    bl      mc_ble_f6

    /* Send DHKEY_CHECK(flip(Ea)) */
    ldr     r5, =buf_pdu_tx
    movs    r0, #SMP_OP_DHKEY_CHECK
    strb    r0, [r5, #0]
    adds    r0, r5, #1
    ldr     r1, =sim_ea
    movs    r2, #16
    bl      flip_copy_t

    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movw r1, #700; mov r2, r5; movs r3, #17
    bl      mc_ble_handle_smp
    cmp     r0, #17; it ne; movne r4, #0
    ldr     r6, =buf_pdu_rx
    ldrb    r0, [r6, #0]
    cmp     r0, #SMP_OP_DHKEY_CHECK
    it      ne
    movne   r4, #0

    /* Verify host Eb == f6(MacKey, Nb, Na, r16, [0x0D, 0, 0x00], a2, a1) */
    ldr     r0, =sim_iocap
    movs    r1, #0x0D; strb r1, [r0, #0]
    movs    r1, #0x00; strb r1, [r0, #1]
    movs    r1, #0x00; strb r1, [r0, #2]

    ldr     r0, =sim_iocap; str r0, [sp, #0]
    ldr     r0, =sim_a2;    str r0, [sp, #4]
    ldr     r0, =sim_a1;    str r0, [sp, #8]
    ldr     r0, =sim_eb;    str r0, [sp, #12]
    ldr     r0, =sim_mackey
    ldr     r1, =sim_nb
    ldr     r2, =sim_na
    ldr     r3, =sim_r16
    bl      mc_ble_f6

    ldr     r0, =buf_out
    adds    r1, r6, #1
    movs    r2, #16
    bl      flip_copy_t
    ldr     r0, =buf_out
    ldr     r1, =sim_eb
    movs    r2, #16
    bl      memeq
    and     r4, r4, r0

    /* Verify host derived identical LTK (air order) & set authenticated=1 */
    ldr     r0, =sim_ltk_air
    ldr     r1, =sim_ltk
    movs    r2, #16
    bl      flip_copy_t
    ldr     r0, =buf_host
    ldrb    r1, [r0, #BLE_OFF_AUTHENTICATED]
    cmp     r1, #1
    it      ne
    movne   r4, #0
    add     r0, r0, #BLE_OFF_SMP_LTK
    ldr     r1, =sim_ltk_air
    movs    r2, #16
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_smp_lesc
    bl      print_result

    /* ========================================================================
     * 14. Bond Store (IDENTITY_INFO + IDENTITY_ADDR_INFO) + IRK RPA Match
     * ======================================================================== */
    movs    r4, #1

    /* Send IDENTITY_INFORMATION (0x08 || peer_irk_air) */
    ldr     r5, =buf_pdu_tx
    movs    r0, #0x08
    strb    r0, [r5, #0]
    adds    r0, r5, #1
    ldr     r1, =v_peer_irk_air
    movs    r2, #16
    bl      memcpy_t

    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movw r1, #750; mov r2, r5; movs r3, #17
    bl      mc_ble_handle_smp
    cmp     r0, #0; it ne; movne r4, #0

    /* Send IDENTITY_ADDRESS_INFORMATION (0x09 || 0 || peer_id_addr) */
    movs    r0, #0x09
    strb    r0, [r5, #0]
    movs    r0, #0                  /* public identity address */
    strb    r0, [r5, #1]
    adds    r0, r5, #2
    ldr     r1, =v_peer_id_addr
    movs    r2, #6
    bl      memcpy_t

    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; movw r1, #760; mov r2, r5; movs r3, #8
    bl      mc_ble_handle_smp
    cmp     r0, #0; it ne; movne r4, #0

    /* Verify bond_count == 1 */
    ldr     r0, =buf_host
    ldrb    r0, [r0, #BLE_OFF_BOND_COUNT]
    cmp     r0, #1
    it      ne
    movne   r4, #0

    /* Construct fresh RPA from v_peer_irk_air with prand = [0x5A, 0x33, 0x99] */
    ldr     r0, =buf_out            /* irk_be */
    ldr     r1, =v_peer_irk_air
    movs    r2, #16
    bl      flip_copy_t

    ldr     r1, =buf_out2           /* prand */
    movs    r0, #0x5A; strb r0, [r1, #0]
    movs    r0, #0x33; strb r0, [r1, #1]
    movs    r0, #0x99; strb r0, [r1, #2]

    ldr     r0, =buf_out
    ldr     r2, =sim_rpa            /* hash3 temp */
    bl      mc_ble_ah

    /* Assemble air RPA = [hash[2], hash[1], hash[0], prand[2], prand[1], prand[0]] */
    ldr     r0, =sim_rpa
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    strb    r3, [r0, #0]
    strb    r2, [r0, #1]
    strb    r1, [r0, #2]
    movs    r1, #0x99; strb r1, [r0, #3]
    movs    r1, #0x33; strb r1, [r0, #4]
    movs    r1, #0x5A; strb r1, [r0, #5]

    /* mc_ble_match_rpa MUST return slot 0 */
    ldr     r0, =buf_host
    ldr     r1, =sim_rpa
    bl      mc_ble_match_rpa
    cmp     r0, #0
    it      ne
    movne   r4, #0

    /* Tampered RPA MUST return -1 */
    ldr     r1, =sim_rpa
    ldrb    r0, [r1, #0]
    eor     r0, r0, #1
    strb    r0, [r1, #0]
    ldr     r0, =buf_host
    bl      mc_ble_match_rpa
    cmn     r0, #1
    it      ne
    movne   r4, #0

    /* mc_ble_find_bond by public identity address MUST return slot 0 */
    ldr     r0, =buf_host
    movs    r1, #0
    ldr     r2, =v_peer_id_addr
    bl      mc_ble_find_bond
    cmp     r0, #0
    it      ne
    movne   r4, #0

    mov     r1, r4
    ldr     r0, =t_smp_bond_rpa
    bl      print_result

    /* ========================================================================
     * 15. 3-Failure Exponential Lockout Backoff (60s -> 120s -> ... -> 3600s)
     * ======================================================================== */
    movs    r4, #1

    /* Failure #1 at t = 1000 ms (no lockout yet) */
    ldr     r0, =1000
    bl      trigger_wrong_passkey_fail
    and     r4, r4, r0

    /* Failure #2 at t = 2000 ms (no lockout yet) */
    ldr     r0, =2000
    bl      trigger_wrong_passkey_fail
    and     r4, r4, r0

    /* Failure #3 at t = 3000 ms -> locked for 60,000 ms (until t = 63,000 ms) */
    ldr     r0, =3000
    bl      trigger_wrong_passkey_fail
    and     r4, r4, r0

    /* Probe at t = 62,999 ms -> MUST be rejected with Repeated Attempts (0x09)! */
    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; ldr r1, =62999; ldr r2, =v_smp_req_valid; movs r3, #7
    bl      mc_ble_handle_smp
    cmp     r0, #2; it ne; movne r4, #0
    ldr     r0, =buf_pdu_rx
    ldrb    r1, [r0, #0]; cmp r1, #SMP_OP_PAIRING_FAILED; it ne; movne r4, #0
    ldrb    r1, [r0, #1]; cmp r1, #0x09; it ne; movne r4, #0

    /* Failure #4 at t = 63,000 ms (lockout expired!) -> next lockout = 120,000 ms (until 183,000 ms) */
    ldr     r0, =63000
    bl      trigger_wrong_passkey_fail
    and     r4, r4, r0

    /* Probe at t = 182,999 ms -> MUST be locked (0x09) */
    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; ldr r1, =182999; ldr r2, =v_smp_req_valid; movs r3, #7
    bl      mc_ble_handle_smp
    cmp     r0, #2; it ne; movne r4, #0
    ldr     r0, =buf_pdu_rx
    ldrb    r1, [r0, #1]; cmp r1, #0x09; it ne; movne r4, #0

    /* Failure #5 at t = 183,000 ms -> 240,000 ms (until 423,000) */
    ldr     r0, =183000
    bl      trigger_wrong_passkey_fail
    and     r4, r4, r0

    /* Failure #6 at t = 423,000 ms -> 480,000 ms (until 903,000) */
    ldr     r0, =423000
    bl      trigger_wrong_passkey_fail
    and     r4, r4, r0

    /* Failure #7 at t = 903,000 ms -> 960,000 ms (until 1,863,000) */
    ldr     r0, =903000
    bl      trigger_wrong_passkey_fail
    and     r4, r4, r0

    /* Failure #8 at t = 1,863,000 ms -> 1,920,000 ms (until 3,783,000) */
    ldr     r0, =1863000
    bl      trigger_wrong_passkey_fail
    and     r4, r4, r0

    /* Failure #9 at t = 3,783,000 ms -> CAPPED at 3,600,000 ms (until 7,383,000)! */
    ldr     r0, =3783000
    bl      trigger_wrong_passkey_fail
    and     r4, r4, r0

    /* Verify lockout_until_ms == 7,383,000 */
    ldr     r0, =buf_host
    ldr     r0, [r0, #BLE_OFF_LOCKOUT_UNTIL_MS]
    ldr     r1, =7383000
    cmp     r0, r1
    it      ne
    movne   r4, #0

    /* Probe at t = 7,382,999 ms -> locked (0x09) */
    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; ldr r1, =7382999; ldr r2, =v_smp_req_valid; movs r3, #7
    bl      mc_ble_handle_smp
    cmp     r0, #2; it ne; movne r4, #0
    ldr     r0, =buf_pdu_rx
    ldrb    r1, [r0, #1]; cmp r1, #0x09; it ne; movne r4, #0

    /* Probe at t = 7,383,000 ms -> unlocked (PAIRING_RSP 0x02)! */
    ldr     r0, =buf_pdu_rx; str r0, [sp, #0]
    movs    r0, #128;        str r0, [sp, #4]
    ldr     r0, =buf_host; ldr r1, =7383000; ldr r2, =v_smp_req_valid; movs r3, #7
    bl      mc_ble_handle_smp
    cmp     r0, #7; it ne; movne r4, #0
    ldr     r0, =buf_pdu_rx
    ldrb    r1, [r0, #0]; cmp r1, #SMP_OP_PAIRING_RSP; it ne; movne r4, #0

    mov     r1, r4
    ldr     r0, =t_smp_lockout
    bl      print_result

    /* All passed! */
    ldr     r0, =msg_all_ok
    ldr     r1, =msg_all_ok_len
    bl      sys_write
    movs    r0, #0
    bl      sys_exit
    .size _start, .-_start
