/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Lightweight 802.11 MAC + WPA2-PSK (STA & AP) + ESP-NOW (~3.5 KB)
 *
 * Exports:
 *   mc_wifi_init(st, mac6, mode, ssid, ssid_len, pwd, pwd_len)
 *   mc_wifi_derive_ptk(st)
 *   mc_wifi_wrap_espnow(dst6, src6, payload, len, out80211) -> u32
 *   mc_wifi_unwrap_espnow(frame80211, len, out_src6, out_pay, cap) -> i32
 *   mc_wifi_wrap_data(st, eth, eth_len, out80211, cap) -> u32
 *   mc_wifi_unwrap_data(st, frame80211, len, out_eth, cap) -> i32
 *   mc_wifi_build_mgmt(st, subtype, out80211) -> u32
 *   mc_wifi_build_eapol(st, msg_num, out80211) -> u32
 *   mc_wifi_handle_rx(st, frame, len, tx_out, tx_len, eth_out, eth_len) -> i32
 * ============================================================================ */
#include "wifi_consts.inc"

    .section .rodata.wifi_mac, "a", @progbits
    .balign 4
/* Standard 22-byte WPA2-PSK AES-CCMP RSN Information Element */
.Lwifi_rsn_ie:
    .byte 0x30, 0x14
    .byte 0x01, 0x00                        /* RSN Version 1 */
    .byte 0x00, 0x0F, 0xAC, 0x04            /* Group Cipher: CCMP */
    .byte 0x01, 0x00, 0x00, 0x0F, 0xAC, 0x04/* Pairwise Cipher: CCMP */
    .byte 0x01, 0x00, 0x00, 0x0F, 0xAC, 0x02/* AKM: PSK */
    .byte 0x00, 0x00                        /* RSN Capabilities */

.Lwifi_rates_ie:
    .byte 0x01, 0x08
    .byte 0x82, 0x84, 0x8B, 0x96, 0x0C, 0x12, 0x18, 0x24

.Lwifi_llc_hdr:
    .byte 0xAA, 0xAA, 0x03, 0x00, 0x00, 0x00

.Lwifi_bcast:
    .byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF

.Lwifi_gtk_kde_hdr:
    .byte 0xDD, 0x16, 0x00, 0x0F, 0xAC, 0x01, 0x01, 0x00

/* ============================================================================
 * Internal tiny memory helpers
 * ============================================================================ */
    .section .text._wmac_util, "ax", @progbits
    .type _wmac_memcpy, @function
_wmac_memcpy:
    beqz    a2, .Lwmc_d
    lbu     t0, 0(a1)
    sb      t0, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       _wmac_memcpy
.Lwmc_d:
    ret

    .type _wmac_memzero, @function
_wmac_memzero:
    beqz    a1, .Lwmz_d
    sb      zero, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       _wmac_memzero
.Lwmz_d:
    ret

    .type _wmac_memcmp, @function
_wmac_memcmp:
    beqz    a2, .Lwmp_eq
    lbu     t0, 0(a0)
    lbu     t1, 0(a1)
    sub     t2, t0, t1
    bnez    t2, .Lwmp_ne
    addi    a0, a0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       _wmac_memcmp
.Lwmp_ne:
    mv      a0, t2
    ret
.Lwmp_eq:
    li      a0, 0
    ret

    /* Helper: write 802.11 seq ctrl (st->seq++ << 4) to hdr+22 */
    .type _wmac_next_seq, @function
_wmac_next_seq:
    /* a0 = st, a1 = hdr */
    lhu     t0, WIFI_OFF_SEQ(a0)
    slli    t1, t0, 4
    sb      t1, 22(a1)
    srli    t1, t1, 8
    sb      t1, 23(a1)
    addi    t0, t0, 1
    li      t1, 0x0FFF
    and     t0, t0, t1
    sh      t0, WIFI_OFF_SEQ(a0)
    ret

/* ============================================================================
 * void mc_wifi_init(WifiMacState *st, const u8 *mac6, u32 mode,
 *                   const u8 *ssid, u32 ssid_len, const u8 *pwd, u32 pwd_len)
 * ============================================================================ */
    .section .text.mc_wifi_init, "ax", @progbits
    .globl mc_wifi_init
    .type mc_wifi_init, @function
mc_wifi_init:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    mv      s4, a4
    mv      s5, a5
    mv      s6, a6

    mv      a0, s0
    li      a1, WIFI_STATE_SIZE
    call    _wmac_memzero

    sb      s2, WIFI_OFF_MODE(s0)
    addi    a0, s0, WIFI_OFF_MAC
    mv      a1, s1
    li      a2, 6
    call    _wmac_memcpy

    li      t0, 32
    bleu    s4, t0, .Lwi_sl
    mv      s4, t0
.Lwi_sl:
    sb      s4, WIFI_OFF_SSID_LEN(s0)
    beqz    s4, .Lwi_pwd
    addi    a0, s0, WIFI_OFF_SSID
    mv      a1, s3
    mv      a2, s4
    call    _wmac_memcpy

.Lwi_pwd:
    li      t0, 63
    bleu    s6, t0, .Lwi_pl
    mv      s6, t0
.Lwi_pl:
    sb      s6, WIFI_OFF_PWD_LEN(s0)
    beqz    s6, .Lwi_seed0
    addi    a0, s0, WIFI_OFF_PWD
    mv      a1, s5
    mv      a2, s6
    call    _wmac_memcpy

    li      t0, 8
    bltu    s6, t0, .Lwi_seed0
    li      t0, WIFI_FLG_WPA2
    sb      t0, WIFI_OFF_FLAGS(s0)
    addi    a0, s0, WIFI_OFF_PWD
    mv      a1, s6
    addi    a2, s0, WIFI_OFF_SSID
    mv      a3, s4
    li      a4, 4096
    addi    a5, s0, WIFI_OFF_PMK
    call    mc_pbkdf2_sha1

.Lwi_seed0:
    /* Seed nonces & GTK from MAC bytes (hardware HAL may overwrite with TRNG) */
    li      t0, 0
.Lwi_seed:
    lbu     t1, WIFI_OFF_MAC+5(s0)
    addi    t2, t0, 0x37
    xor     t2, t2, t1
    addi    t3, s0, WIFI_OFF_ANONCE
    add     t3, t3, t0
    sb      t2, 0(t3)
    xori    t2, t2, 0x5A
    sb      t2, 32(t3)
    li      t4, 16
    bgeu    t0, t4, .Lwi_sn
    xori    t2, t2, 0xA3
    addi    t3, s0, WIFI_OFF_GTK
    add     t3, t3, t0
    sb      t2, 0(t3)
.Lwi_sn:
    addi    t0, t0, 1
    li      t4, 32
    bltu    t0, t4, .Lwi_seed

    li      t0, 1
    sb      t0, WIFI_OFF_GTK_IDX(s0)

    li      t0, WIFI_MODE_STA
    beq     s2, t0, .Lwi_sta
    li      t0, WIFI_MODE_AP
    beq     s2, t0, .Lwi_ap
    li      t0, 1
    sb      t0, WIFI_OFF_CHANNEL(s0)
    j       .Lwi_done

.Lwi_sta:
    li      t0, WIFI_ST_SCAN
    sb      t0, WIFI_OFF_STATE(s0)
    li      t0, 1
    sb      t0, WIFI_OFF_CHANNEL(s0)
    sb      t0, WIFI_OFF_SCAN_CH(s0)
    j       .Lwi_done

.Lwi_ap:
    li      t0, WIFI_ST_AP_READY
    sb      t0, WIFI_OFF_STATE(s0)
    li      t0, 6
    sb      t0, WIFI_OFF_CHANNEL(s0)
    addi    a0, s0, WIFI_OFF_BSSID
    addi    a1, s0, WIFI_OFF_MAC
    li      a2, 6
    call    _wmac_memcpy

.Lwi_done:
    lw      s6, 16(sp)
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
    .size mc_wifi_init, .-mc_wifi_init

/* ============================================================================
 * void mc_wifi_derive_ptk(WifiMacState *st)
 * ============================================================================ */
    .section .text.mc_wifi_derive_ptk, "ax", @progbits
    .globl mc_wifi_derive_ptk
    .type mc_wifi_derive_ptk, @function
mc_wifi_derive_ptk:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)
    sw      s2, 96(sp)
    mv      s0, a0

    addi    s1, s0, WIFI_OFF_BSSID
    lbu     t0, WIFI_OFF_MODE(s0)
    li      t1, WIFI_MODE_AP
    beq     t0, t1, .Ldp_ap
    addi    s2, s0, WIFI_OFF_MAC
    j       .Ldp_cmpmac
.Ldp_ap:
    addi    s2, s0, WIFI_OFF_PEER_MAC

.Ldp_cmpmac:
    mv      a0, s1
    mv      a1, s2
    li      a2, 6
    call    _wmac_memcmp
    blez    a0, .Ldp_mok
    mv      t0, s1; mv s1, s2; mv s2, t0
.Ldp_mok:
    mv      a0, sp;      mv a1, s1; li a2, 6; call _wmac_memcpy
    addi    a0, sp, 6;   mv a1, s2; li a2, 6; call _wmac_memcpy

    addi    s1, s0, WIFI_OFF_ANONCE
    addi    s2, s0, WIFI_OFF_SNONCE
    mv      a0, s1
    mv      a1, s2
    li      a2, 32
    call    _wmac_memcmp
    blez    a0, .Ldp_nok
    mv      t0, s1; mv s1, s2; mv s2, t0
.Ldp_nok:
    addi    a0, sp, 12;  mv a1, s1; li a2, 32; call _wmac_memcpy
    addi    a0, sp, 44;  mv a1, s2; li a2, 32; call _wmac_memcpy

    addi    a0, s0, WIFI_OFF_PMK
    mv      a1, sp
    li      a2, 76
    addi    a3, s0, WIFI_OFF_PTK
    li      a4, 48
    call    mc_wpa2_prf512

    lw      s2, 96(sp)
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret
    .size mc_wifi_derive_ptk, .-mc_wifi_derive_ptk

/* ============================================================================
 * u32 mc_wifi_wrap_espnow(const u8 *dst6, const u8 *src6, const u8 *payload,
 *                         u32 len, u8 *out80211)
 * ============================================================================ */
    .section .text.mc_wifi_wrap_espnow, "ax", @progbits
    .globl mc_wifi_wrap_espnow
    .type mc_wifi_wrap_espnow, @function
mc_wifi_wrap_espnow:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    sw      s4, 8(sp)

    mv      s0, a0                          /* dst6 */
    mv      s1, a1                          /* src6 */
    mv      s2, a2                          /* payload */
    mv      s3, a3                          /* len */
    mv      s4, a4                          /* out80211 */

    li      t0, WLAN_ESPNOW_MAX_PAYLOAD
    bleu    s3, t0, .Lwe_cl
    mv      s3, t0
.Lwe_cl:
    li      t0, WLAN_SUB_ACTION
    sb      t0, 0(s4)
    sb      zero, 1(s4)
    sb      zero, 2(s4)
    sb      zero, 3(s4)

    addi    a0, s4, 4;  mv a1, s0; li a2, 6; call _wmac_memcpy
    addi    a0, s4, 10; mv a1, s1; li a2, 6; call _wmac_memcpy
    addi    a0, s4, 16; la a1, .Lwifi_bcast; li a2, 6; call _wmac_memcpy
    sb      zero, 22(s4)
    sb      zero, 23(s4)

    /* Vendor-specific Action Body (15 bytes before payload) */
    li      t0, WLAN_ESPNOW_CAT;  sb t0, 24(s4)
    li      t0, WLAN_ESPNOW_OUI0; sb t0, 25(s4)
    li      t0, WLAN_ESPNOW_OUI1; sb t0, 26(s4)
    li      t0, WLAN_ESPNOW_OUI2; sb t0, 27(s4)
    li      t0, 0x4D; sb t0, 28(s4)         /* random 4B */
    li      t0, 0x43; sb t0, 29(s4)
    sb      s3, 30(s4)
    li      t0, 0x01; sb t0, 31(s4)
    li      t0, 0xDD; sb t0, 32(s4)         /* Vendor Specific Element */
    addi    t0, s3, 5; sb t0, 33(s4)        /* length = 5 + payload_len */
    li      t0, WLAN_ESPNOW_OUI0; sb t0, 34(s4)
    li      t0, WLAN_ESPNOW_OUI1; sb t0, 35(s4)
    li      t0, WLAN_ESPNOW_OUI2; sb t0, 36(s4)
    li      t0, WLAN_ESPNOW_TYPE; sb t0, 37(s4)
    li      t0, 0x01; sb t0, 38(s4)         /* ESP-NOW version 1 */

    addi    a0, s4, 39
    mv      a1, s2
    mv      a2, s3
    call    _wmac_memcpy

    addi    a0, s3, 39

    lw      s4, 8(sp)
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_wifi_wrap_espnow, .-mc_wifi_wrap_espnow

/* ============================================================================
 * i32 mc_wifi_unwrap_espnow(const u8 *frame80211, u32 len, u8 *out_src6,
 *                           u8 *out_pay, u32 cap)
 * ============================================================================ */
    .section .text.mc_wifi_unwrap_espnow, "ax", @progbits
    .globl mc_wifi_unwrap_espnow
    .type mc_wifi_unwrap_espnow, @function
mc_wifi_unwrap_espnow:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)

    li      t0, 39
    bltu    a1, t0, .Lue_fail
    lbu     t0, 0(a0)
    li      t1, WLAN_SUB_ACTION
    bne     t0, t1, .Lue_fail
    lbu     t0, 24(a0)
    li      t1, WLAN_ESPNOW_CAT
    bne     t0, t1, .Lue_fail
    lbu     t0, 25(a0); li t1, WLAN_ESPNOW_OUI0; bne t0, t1, .Lue_fail
    lbu     t0, 26(a0); li t1, WLAN_ESPNOW_OUI1; bne t0, t1, .Lue_fail
    lbu     t0, 27(a0); li t1, WLAN_ESPNOW_OUI2; bne t0, t1, .Lue_fail
    lbu     t0, 32(a0); li t1, 0xDD; bne t0, t1, .Lue_fail
    lbu     t0, 34(a0); li t1, WLAN_ESPNOW_OUI0; bne t0, t1, .Lue_fail
    lbu     t0, 35(a0); li t1, WLAN_ESPNOW_OUI1; bne t0, t1, .Lue_fail
    lbu     t0, 36(a0); li t1, WLAN_ESPNOW_OUI2; bne t0, t1, .Lue_fail
    lbu     t0, 37(a0); li t1, WLAN_ESPNOW_TYPE; bne t0, t1, .Lue_fail

    lbu     t0, 33(a0)                      /* elem_len = 5 + plen */
    li      t1, 5
    bltu    t0, t1, .Lue_fail
    addi    s3, t0, -5                      /* plen */
    addi    t2, s3, 39
    bltu    a1, t2, .Lue_fail
    bltu    a4, s3, .Lue_fail

    mv      s0, a0
    mv      s1, a2                          /* out_src6 */
    mv      s2, a3                          /* out_pay */

    beqz    s1, .Lue_cp
    mv      a0, s1
    addi    a1, s0, 10
    li      a2, 6
    call    _wmac_memcpy
.Lue_cp:
    mv      a0, s2
    addi    a1, s0, 39
    mv      a2, s3
    call    _wmac_memcpy
    mv      a0, s3
    j       .Lue_ret
.Lue_fail:
    li      a0, -1
.Lue_ret:
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_wifi_unwrap_espnow, .-mc_wifi_unwrap_espnow

/* ============================================================================
 * u32 mc_wifi_wrap_data(WifiMacState *st, const u8 *eth, u32 eth_len,
 *                       u8 *out80211, u32 cap)
 * ============================================================================ */
    .section .text.mc_wifi_wrap_data, "ax", @progbits
    .globl mc_wifi_wrap_data
    .type mc_wifi_wrap_data, @function
mc_wifi_wrap_data:
    /* Uses stack buffer sp+0..1535 for plaintext LLC+payload when CCMP encrypting */
    addi    sp, sp, -1600
    sw      ra, 1596(sp)
    sw      s0, 1592(sp)
    sw      s1, 1588(sp)
    sw      s2, 1584(sp)
    sw      s3, 1580(sp)
    sw      s4, 1576(sp)
    sw      s5, 1572(sp)

    mv      s0, a0                          /* st */
    mv      s1, a1                          /* eth */
    mv      s2, a2                          /* eth_len */
    mv      s3, a3                          /* out80211 */
    mv      s4, a4                          /* cap */

    li      t0, ETH_HDR_LEN
    bltu    s2, t0, .Lwd_zero
    addi    s5, s2, -ETH_HDR_LEN            /* pay_len */
    li      t0, 1520
    bgtu    s5, t0, .Lwd_zero

    /* 802.11 Data Header */
    li      t0, WLAN_FC_TYPE_DATA
    sb      t0, 0(s3)
    sb      zero, 2(s3)
    sb      zero, 3(s3)

    lbu     t0, WIFI_OFF_MODE(s0)
    li      t1, WIFI_MODE_AP
    beq     t0, t1, .Lwd_ap_hdr
    /* STA -> AP (ToDS=1): A1=BSSID, A2=MAC, A3=eth.dst */
    li      t0, WLAN_FC1_TODS
    sb      t0, 1(s3)
    addi    a0, s3, 4;  addi a1, s0, WIFI_OFF_BSSID; li a2, 6; call _wmac_memcpy
    addi    a0, s3, 10; addi a1, s0, WIFI_OFF_MAC;   li a2, 6; call _wmac_memcpy
    addi    a0, s3, 16; mv   a1, s1;                 li a2, 6; call _wmac_memcpy
    j       .Lwd_seq
.Lwd_ap_hdr:
    /* AP -> STA (FromDS=1): A1=eth.dst, A2=MAC(BSSID), A3=eth.src */
    li      t0, WLAN_FC1_FROMDS
    sb      t0, 1(s3)
    addi    a0, s3, 4;  mv   a1, s1;                 li a2, 6; call _wmac_memcpy
    addi    a0, s3, 10; addi a1, s0, WIFI_OFF_MAC;   li a2, 6; call _wmac_memcpy
    addi    a0, s3, 16; addi a1, s1, 6;              li a2, 6; call _wmac_memcpy

.Lwd_seq:
    mv      a0, s0
    mv      a1, s3
    call    _wmac_next_seq

    /* Check if CCMP encryption applies: PTK_VALID && ethertype != 0x888E */
    lbu     t0, WIFI_OFF_FLAGS(s0)
    andi    t0, t0, WIFI_FLG_PTK_VALID
    beqz    t0, .Lwd_plain
    lbu     t1, 12(s1)
    lbu     t2, 13(s1)
    slli    t1, t1, 8
    or      t1, t1, t2
    li      t2, ETHERTYPE_EAPOL
    beq     t1, t2, .Lwd_plain

    /* CCMP Encrypted path: need 24 + 8 + pay_len + 16 = 48 + pay_len */
    addi    t0, s5, 48
    bltu    s4, t0, .Lwd_zero

    lbu     t0, 1(s3)
    ori     t0, t0, WLAN_FC1_PROTECTED
    sb      t0, 1(s3)

    /* Build LLC + payload in sp[0..] */
    mv      a0, sp
    la      a1, .Lwifi_llc_hdr
    li      a2, 6
    call    _wmac_memcpy
    lbu     t0, 12(s1); sb t0, 6(sp)
    lbu     t0, 13(s1); sb t0, 7(sp)
    addi    a0, sp, 8
    addi    a1, s1, ETH_HDR_LEN
    mv      a2, s5
    call    _wmac_memcpy

    /* Increment 48-bit tx_pn */
    lw      t0, WIFI_OFF_TX_PN(s0)
    addi    t0, t0, 1
    sw      t0, WIFI_OFF_TX_PN(s0)
    bnez    t0, .Lwd_pn_ok
    lw      t1, WIFI_OFF_TX_PN+4(s0)
    addi    t1, t1, 1
    sw      t1, WIFI_OFF_TX_PN+4(s0)
.Lwd_pn_ok:
    /* Select TK (PTK+32) */
    addi    a0, s0, WIFI_OFF_PTK + 32
    mv      a1, s3                          /* hdr24 */
    addi    a2, s0, WIFI_OFF_TX_PN          /* pn6 */
    mv      a3, sp                          /* pt */
    addi    a4, s5, 8                       /* pt_len = 8 + pay_len */
    addi    a5, s3, 24                      /* out */
    call    mc_ccmp_encrypt
    addi    a0, a0, 24
    j       .Lwd_ret

.Lwd_plain:
    addi    t0, s5, 32
    bltu    s4, t0, .Lwd_zero
    addi    a0, s3, 24
    la      a1, .Lwifi_llc_hdr
    li      a2, 6
    call    _wmac_memcpy
    lbu     t0, 12(s1); sb t0, 30(s3)
    lbu     t0, 13(s1); sb t0, 31(s3)
    addi    a0, s3, 32
    addi    a1, s1, ETH_HDR_LEN
    mv      a2, s5
    call    _wmac_memcpy
    addi    a0, s5, 32
    j       .Lwd_ret

.Lwd_zero:
    li      a0, 0
.Lwd_ret:
    lw      s5, 1572(sp)
    lw      s4, 1576(sp)
    lw      s3, 1580(sp)
    lw      s2, 1584(sp)
    lw      s1, 1588(sp)
    lw      s0, 1592(sp)
    lw      ra, 1596(sp)
    addi    sp, sp, 1600
    ret
    .size mc_wifi_wrap_data, .-mc_wifi_wrap_data

/* ============================================================================
 * i32 mc_wifi_unwrap_data(WifiMacState *st, const u8 *frame80211, u32 len,
 *                         u8 *out_eth, u32 cap)
 * ============================================================================ */
    .section .text.mc_wifi_unwrap_data, "ax", @progbits
    .globl mc_wifi_unwrap_data
    .type mc_wifi_unwrap_data, @function
mc_wifi_unwrap_data:
    addi    sp, sp, -1600
    sw      ra, 1596(sp)
    sw      s0, 1592(sp)
    sw      s1, 1588(sp)
    sw      s2, 1584(sp)
    sw      s3, 1580(sp)
    sw      s4, 1576(sp)
    sw      s5, 1572(sp)
    sw      s6, 1568(sp)

    mv      s0, a0                          /* st */
    mv      s1, a1                          /* frame */
    mv      s2, a2                          /* len */
    mv      s3, a3                          /* out_eth */
    mv      s4, a4                          /* cap */

    li      t0, 32
    bltu    s2, t0, .Lud_fail
    lbu     t0, 0(s1)
    andi    t1, t0, 0x0C
    li      t2, WLAN_FC_TYPE_DATA
    bne     t1, t2, .Lud_fail

    /* Header length: 26 if QoS (bit 7 of FC0), else 24 */
    li      s5, 24
    andi    t1, t0, 0x80
    beqz    t1, .Lud_hdr_ok
    li      s5, 26
.Lud_hdr_ok:
    bltu    s2, s5, .Lud_fail
    sub     s6, s2, s5                      /* body_len */

    /* Extract dst/src addresses into out_eth[0..11] */
    lbu     t0, 1(s1)
    andi    t1, t0, WLAN_FC1_FROMDS
    bnez    t1, .Lud_fromds
    /* ToDS (STA->AP): dst=A3(16), src=A2(10) */
    mv      a0, s3;      addi a1, s1, 16; li a2, 6; call _wmac_memcpy
    addi    a0, s3, 6;   addi a1, s1, 10; li a2, 6; call _wmac_memcpy
    j       .Lud_prot
.Lud_fromds:
    /* FromDS (AP->STA): dst=A1(4), src=A3(16) */
    mv      a0, s3;      addi a1, s1, 4;  li a2, 6; call _wmac_memcpy
    addi    a0, s3, 6;   addi a1, s1, 16; li a2, 6; call _wmac_memcpy

.Lud_prot:
    lbu     t0, 1(s1)
    andi    t0, t0, WLAN_FC1_PROTECTED
    beqz    t0, .Lud_plain

    /* CCMP Decrypt: use GTK if multicast A1[0]&1 and GTK_VALID, else TK */
    lbu     t0, 4(s1)
    andi    t0, t0, 1
    beqz    t0, .Lud_tk
    lbu     t1, WIFI_OFF_FLAGS(s0)
    andi    t1, t1, WIFI_FLG_GTK_VALID
    beqz    t1, .Lud_fail
    addi    a0, s0, WIFI_OFF_GTK
    j       .Lud_dec
.Lud_tk:
    lbu     t1, WIFI_OFF_FLAGS(s0)
    andi    t1, t1, WIFI_FLG_PTK_VALID
    beqz    t1, .Lud_fail
    addi    a0, s0, WIFI_OFF_PTK + 32
.Lud_dec:
    li      t0, 1540
    bgtu    s6, t0, .Lud_fail
    mv      a1, s1                          /* hdr24 */
    add     a2, s1, s5                      /* ccmp body */
    mv      a3, s6
    mv      a4, sp                          /* decrypted LLC+payload */
    call    mc_ccmp_decrypt
    bltz    a0, .Lud_fail
    mv      s6, a0                          /* dec_len */
    mv      s5, sp                          /* ptr to LLC */
    j       .Lud_llc

.Lud_plain:
    add     s5, s1, s5                      /* ptr to LLC directly in frame */

.Lud_llc:
    li      t0, 8
    bltu    s6, t0, .Lud_fail
    mv      a0, s5
    la      a1, .Lwifi_llc_hdr
    li      a2, 6
    call    _wmac_memcmp
    bnez    a0, .Lud_fail

    addi    s6, s6, -8                      /* pay_len */
    addi    t0, s6, ETH_HDR_LEN
    bltu    s4, t0, .Lud_fail

    lbu     t0, 6(s5); sb t0, 12(s3)
    lbu     t0, 7(s5); sb t0, 13(s3)
    addi    a0, s3, ETH_HDR_LEN
    addi    a1, s5, 8
    mv      a2, s6
    call    _wmac_memcpy

    addi    a0, s6, ETH_HDR_LEN
    j       .Lud_ret

.Lud_fail:
    li      a0, -1
.Lud_ret:
    lw      s6, 1568(sp)
    lw      s5, 1572(sp)
    lw      s4, 1576(sp)
    lw      s3, 1580(sp)
    lw      s2, 1584(sp)
    lw      s1, 1588(sp)
    lw      s0, 1592(sp)
    lw      ra, 1596(sp)
    addi    sp, sp, 1600
    ret
    .size mc_wifi_unwrap_data, .-mc_wifi_unwrap_data

/* ============================================================================
 * u32 mc_wifi_build_mgmt(WifiMacState *st, u32 subtype, u8 *out80211)
 *   Builds ProbeReq, Auth, AssocReq, Beacon, ProbeResp, AssocResp.
 * ============================================================================ */
    .section .text.mc_wifi_build_mgmt, "ax", @progbits
    .globl mc_wifi_build_mgmt
    .type mc_wifi_build_mgmt, @function
mc_wifi_build_mgmt:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)

    mv      s0, a0                          /* st */
    mv      s1, a1                          /* subtype */
    mv      s2, a2                          /* out */

    sb      s1, 0(s2)
    sb      zero, 1(s2)
    sb      zero, 2(s2)
    sb      zero, 3(s2)

    /* A2 = own MAC */
    addi    a0, s2, 10; addi a1, s0, WIFI_OFF_MAC; li a2, 6; call _wmac_memcpy

    /* Determine A1 & A3 */
    li      t0, WLAN_SUB_PROBE_REQ
    beq     s1, t0, .Lbm_bcast
    li      t0, WLAN_SUB_BEACON
    beq     s1, t0, .Lbm_beacon_addr
    lbu     t0, WIFI_OFF_MODE(s0)
    li      t1, WIFI_MODE_AP
    beq     t0, t1, .Lbm_ap_addr
    /* STA -> AP: A1=BSSID, A3=BSSID */
    addi    a0, s2, 4;  addi a1, s0, WIFI_OFF_BSSID; li a2, 6; call _wmac_memcpy
    addi    a0, s2, 16; addi a1, s0, WIFI_OFF_BSSID; li a2, 6; call _wmac_memcpy
    j       .Lbm_seq
.Lbm_ap_addr:
    /* AP -> STA: A1=peer_mac, A3=own_mac */
    addi    a0, s2, 4;  addi a1, s0, WIFI_OFF_PEER_MAC; li a2, 6; call _wmac_memcpy
    addi    a0, s2, 16; addi a1, s0, WIFI_OFF_MAC;      li a2, 6; call _wmac_memcpy
    j       .Lbm_seq
.Lbm_beacon_addr:
    addi    a0, s2, 4;  la a1, .Lwifi_bcast;        li a2, 6; call _wmac_memcpy
    addi    a0, s2, 16; addi a1, s0, WIFI_OFF_MAC;  li a2, 6; call _wmac_memcpy
    j       .Lbm_seq
.Lbm_bcast:
    addi    a0, s2, 4;  la a1, .Lwifi_bcast; li a2, 6; call _wmac_memcpy
    addi    a0, s2, 16; la a1, .Lwifi_bcast; li a2, 6; call _wmac_memcpy

.Lbm_seq:
    mv      a0, s0
    mv      a1, s2
    call    _wmac_next_seq
    addi    s3, s2, 24                      /* body cursor */

    li      t0, WLAN_SUB_AUTH
    beq     s1, t0, .Lbm_auth
    li      t0, WLAN_SUB_ASSOC_REQ
    beq     s1, t0, .Lbm_assoc_req
    li      t0, WLAN_SUB_ASSOC_RESP
    beq     s1, t0, .Lbm_assoc_resp
    li      t0, WLAN_SUB_PROBE_REQ
    beq     s1, t0, .Lbm_ies_only

    /* BEACON / PROBE_RESP fixed 12 bytes: Timestamp(8), Interval(2)=100, CapInfo(2) */
    mv      a0, s3; li a1, 8; call _wmac_memzero
    li      t0, 100; sb t0, 8(s3); sb zero, 9(s3)
    li      t0, 0x01                        /* ESS */
    lbu     t1, WIFI_OFF_FLAGS(s0)
    andi    t1, t1, WIFI_FLG_WPA2
    beqz    t1, .Lbm_bcap
    ori     t0, t0, 0x10                    /* Privacy */
.Lbm_bcap:
    sb      t0, 10(s3)
    sb      zero, 11(s3)
    addi    s3, s3, 12
    j       .Lbm_ies_full

.Lbm_auth:
    /* Open System Auth: Alg=0(2B), Seq=1(STA)/2(AP)(2B), Status=0(2B) */
    sb      zero, 0(s3); sb zero, 1(s3)
    li      t0, 1
    lbu     t1, WIFI_OFF_MODE(s0)
    li      t2, WIFI_MODE_AP
    bne     t1, t2, .Lbm_aseq
    li      t0, 2
.Lbm_aseq:
    sb      t0, 2(s3); sb zero, 3(s3)
    sb      zero, 4(s3); sb zero, 5(s3)
    addi    s3, s3, 6
    j       .Lbm_done

.Lbm_assoc_req:
    /* CapInfo(2)=0x0411 if WPA2 else 0x0401, ListenInt(2)=10 */
    li      t0, 0x01
    lbu     t1, WIFI_OFF_FLAGS(s0)
    andi    t1, t1, WIFI_FLG_WPA2
    beqz    t1, .Lbm_ac
    ori     t0, t0, 0x10
.Lbm_ac:
    sb      t0, 0(s3); li t0, 0x04; sb t0, 1(s3)
    li      t0, 10; sb t0, 2(s3); sb zero, 3(s3)
    addi    s3, s3, 4
    j       .Lbm_ies_full

.Lbm_assoc_resp:
    /* CapInfo(2)=0x0411, Status(2)=0, AID(2)=0xC001, Rates IE */
    li      t0, 0x11; sb t0, 0(s3); li t0, 0x04; sb t0, 1(s3)
    sb      zero, 2(s3); sb zero, 3(s3)
    li      t0, 0x01; sb t0, 4(s3); li t0, 0xC0; sb t0, 5(s3)
    addi    s3, s3, 6
    mv      a0, s3; la a1, .Lwifi_rates_ie; li a2, 10; call _wmac_memcpy
    addi    s3, s3, 10
    j       .Lbm_done

.Lbm_ies_only:
    /* SSID IE + Rates IE */
    lbu     t0, WIFI_OFF_SSID_LEN(s0)
    sb      zero, 0(s3)                     /* ID = 0 (SSID) */
    sb      t0, 1(s3)
    addi    a0, s3, 2; addi a1, s0, WIFI_OFF_SSID; mv a2, t0; call _wmac_memcpy
    lbu     t0, WIFI_OFF_SSID_LEN(s0)
    addi    s3, s3, 2
    add     s3, s3, t0
    mv      a0, s3; la a1, .Lwifi_rates_ie; li a2, 10; call _wmac_memcpy
    addi    s3, s3, 10
    j       .Lbm_done

.Lbm_ies_full:
    /* SSID IE */
    lbu     t0, WIFI_OFF_SSID_LEN(s0)
    sb      zero, 0(s3)
    sb      t0, 1(s3)
    addi    a0, s3, 2; addi a1, s0, WIFI_OFF_SSID; mv a2, t0; call _wmac_memcpy
    lbu     t0, WIFI_OFF_SSID_LEN(s0)
    addi    s3, s3, 2
    add     s3, s3, t0
    /* Supported Rates IE */
    mv      a0, s3; la a1, .Lwifi_rates_ie; li a2, 10; call _wmac_memcpy
    addi    s3, s3, 10
    /* DS Parameter Set IE (Channel) for Beacon/ProbeResp */
    li      t0, WLAN_SUB_BEACON
    beq     s1, t0, .Lbm_ds
    li      t0, WLAN_SUB_PROBE_RESP
    bne     s1, t0, .Lbm_rsn
.Lbm_ds:
    li      t0, 3; sb t0, 0(s3)
    li      t0, 1; sb t0, 1(s3)
    lbu     t0, WIFI_OFF_CHANNEL(s0); sb t0, 2(s3)
    addi    s3, s3, 3
.Lbm_rsn:
    lbu     t0, WIFI_OFF_FLAGS(s0)
    andi    t0, t0, WIFI_FLG_WPA2
    beqz    t0, .Lbm_done
    mv      a0, s3; la a1, .Lwifi_rsn_ie; li a2, 22; call _wmac_memcpy
    addi    s3, s3, 22

.Lbm_done:
    sub     a0, s3, s2
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_wifi_build_mgmt, .-mc_wifi_build_mgmt

/* ============================================================================
 * u32 mc_wifi_build_eapol(WifiMacState *st, u32 msg_num, u8 *out80211)
 *   Builds WPA2-PSK 4-Way Handshake Msg 1, 2, 3, or 4 wrapped in 802.11 Data!
 * ============================================================================ */
    .section .text.mc_wifi_build_eapol, "ax", @progbits
    .globl mc_wifi_build_eapol
    .type mc_wifi_build_eapol, @function
mc_wifi_build_eapol:
    /* Stack: sp+0..199: eth_frame (14B eth + <=160B eapol)
     *        sp+200..255: kd_plain (48B)
     *        sp+256..275: mic_tmp (20B) */
    addi    sp, sp, -320
    sw      ra, 316(sp)
    sw      s0, 312(sp)
    sw      s1, 308(sp)
    sw      s2, 304(sp)
    sw      s3, 300(sp)
    sw      s4, 296(sp)

    mv      s0, a0                          /* st */
    mv      s1, a1                          /* msg_num (1..4) */
    mv      s2, a2                          /* out80211 */

    mv      a0, sp
    li      a1, 200
    call    _wmac_memzero

    /* Ethernet header at sp+0: dst, src, EtherType 0x888E */
    lbu     t0, WIFI_OFF_MODE(s0)
    li      t1, WIFI_MODE_AP
    beq     t0, t1, .Lbe_ap_eth
    mv      a0, sp;      addi a1, s0, WIFI_OFF_BSSID;    li a2, 6; call _wmac_memcpy
    j       .Lbe_src
.Lbe_ap_eth:
    mv      a0, sp;      addi a1, s0, WIFI_OFF_PEER_MAC; li a2, 6; call _wmac_memcpy
.Lbe_src:
    addi    a0, sp, 6;   addi a1, s0, WIFI_OFF_MAC;      li a2, 6; call _wmac_memcpy
    li      t0, 0x88; sb t0, 12(sp)
    li      t0, 0x8E; sb t0, 13(sp)

    addi    s3, sp, 14                      /* s3 = eapol start */
    li      t0, EAPOL_VER_2;      sb t0, 0(s3)
    li      t0, EAPOL_TYPE_KEY;   sb t0, 1(s3)
    li      t0, EAPOL_KEY_DESC_RSN; sb t0, 4(s3)
    /* IEEE 802.11i: Key Length = 16 for M1/M3 (AP->STA), 0 for M2/M4/GM2 (STA->AP) */
    li      t0, 0
    li      t1, 2; beq s1, t1, 1f
    li      t1, 4; beq s1, t1, 1f
    li      t1, 5; beq s1, t1, 1f
    li      t0, 16
1:  sb      t0, 8(s3)

    /* Replay counter (8B) */
    addi    a0, s3, 9
    addi    a1, s0, WIFI_OFF_REPLAY_CNT
    li      a2, 8
    call    _wmac_memcpy

    li      s4, 0                           /* key_data_len */
    li      t0, 1; beq s1, t0, .Lbe_m1
    li      t0, 2; beq s1, t0, .Lbe_m2
    li      t0, 3; beq s1, t0, .Lbe_m3
    li      t0, 5; beq s1, t0, .Lbe_gm2
    /* Msg 4 */
    li      t0, (WPA2_M4_INFO >> 8); sb t0, 5(s3)
    li      t0, (WPA2_M4_INFO & 0xFF); sb t0, 6(s3)
    j       .Lbe_finalize
.Lbe_gm2:
    li      t0, (WPA2_GM2_INFO >> 8); sb t0, 5(s3)
    li      t0, (WPA2_GM2_INFO & 0xFF); sb t0, 6(s3)
    j       .Lbe_finalize

.Lbe_m1:
    li      t0, (WPA2_M1_INFO >> 8); sb t0, 5(s3)
    li      t0, (WPA2_M1_INFO & 0xFF); sb t0, 6(s3)
    addi    a0, s3, 17; addi a1, s0, WIFI_OFF_ANONCE; li a2, 32; call _wmac_memcpy
    j       .Lbe_finalize

.Lbe_m2:
    li      t0, (WPA2_M2_INFO >> 8); sb t0, 5(s3)
    li      t0, (WPA2_M2_INFO & 0xFF); sb t0, 6(s3)
    addi    a0, s3, 17; addi a1, s0, WIFI_OFF_SNONCE; li a2, 32; call _wmac_memcpy
    addi    a0, s3, 99; la a1, .Lwifi_rsn_ie; li a2, 22; call _wmac_memcpy
    li      s4, 22
    j       .Lbe_finalize

.Lbe_m3:
    li      t0, (WPA2_M3_INFO >> 8); sb t0, 5(s3)
    li      t0, (WPA2_M3_INFO & 0xFF); sb t0, 6(s3)
    addi    a0, s3, 17; addi a1, s0, WIFI_OFF_ANONCE; li a2, 32; call _wmac_memcpy
    /* Plain Key Data (48B = 6 blocks): RSN IE(22) + GTK KDE(24) + 0xDD, 0x00 */
    addi    a0, sp, 200; la a1, .Lwifi_rsn_ie;     li a2, 22; call _wmac_memcpy
    addi    a0, sp, 222; la a1, .Lwifi_gtk_kde_hdr; li a2, 8;  call _wmac_memcpy
    addi    a0, sp, 230; addi a1, s0, WIFI_OFF_GTK; li a2, 16; call _wmac_memcpy
    li      t0, 0xDD; sb t0, 246(sp)
    sb      zero, 247(sp)
    /* Wrap with KEK (PTK+16) -> 56 bytes at s3+99 */
    addi    a0, s0, WIFI_OFF_PTK + 16
    addi    a1, sp, 200
    li      a2, 6
    addi    a3, s3, 99
    call    mc_aes_key_wrap
    mv      s4, a0                          /* 56 */

.Lbe_finalize:
    /* Body len = 95 + key_data_len; key_data_len at s3+97..98 */
    addi    t0, s4, 95
    srli    t1, t0, 8; sb t1, 2(s3)
    sb      t0, 3(s3)
    srli    t1, s4, 8; sb t1, 97(s3)
    sb      s4, 98(s3)

    /* Compute HMAC-SHA1 MIC with KCK (PTK+0) for Msg 2, 3, 4 */
    li      t0, 1
    beq     s1, t0, .Lbe_wrap
    addi    a0, s0, WIFI_OFF_PTK            /* KCK (16B) */
    li      a1, 16
    mv      a2, s3                          /* EAPOL frame */
    addi    a3, s4, 99                      /* total EAPOL len */
    addi    a4, sp, 256                     /* mic_tmp(20B) */
    call    mc_hmac_sha1
    addi    a0, s3, 81
    addi    a1, sp, 256
    li      a2, 16
    call    _wmac_memcpy

.Lbe_wrap:
    mv      a0, s0
    mv      a1, sp
    addi    a2, s4, 99 + 14
    mv      a3, s2
    li      a4, 256
    call    mc_wifi_wrap_data

    lw      s4, 296(sp)
    lw      s3, 300(sp)
    lw      s2, 304(sp)
    lw      s1, 308(sp)
    lw      s0, 312(sp)
    lw      ra, 316(sp)
    addi    sp, sp, 320
    ret
    .size mc_wifi_build_eapol, .-mc_wifi_build_eapol

/* ============================================================================
 * i32 mc_wifi_handle_rx(WifiMacState *st, const u8 *frame, u32 len,
 *                       u8 *tx_out, u32 *tx_len_out,
 *                       u8 *eth_out, u32 *eth_len_out)
 *   Returns: 0=none, 1=eth_rx, 2=espnow_rx ([src6, pay]), 3=state_changed
 * ============================================================================ */
    .section .text.mc_wifi_handle_rx, "ax", @progbits
    .globl mc_wifi_handle_rx
    .type mc_wifi_handle_rx, @function
mc_wifi_handle_rx:
    /* sp+0..19: mic_calc(20), sp+20..35: mic_saved(16), sp+36..163: gtk_kd(128) */
    addi    sp, sp, -224
    sw      ra, 220(sp)
    sw      s0, 216(sp)
    sw      s1, 212(sp)
    sw      s2, 208(sp)
    sw      s3, 204(sp)
    sw      s4, 200(sp)
    sw      s5, 196(sp)
    sw      s6, 192(sp)
    sw      s7, 188(sp)

    mv      s0, a0                          /* st */
    mv      s1, a1                          /* frame */
    mv      s2, a2                          /* len */
    mv      s3, a3                          /* tx_out */
    mv      s4, a4                          /* tx_len_out */
    mv      s5, a5                          /* eth_out */
    mv      s6, a6                          /* eth_len_out */

    sw      zero, 0(s4)
    sw      zero, 0(s6)

    li      t0, 24
    bltu    s2, t0, .Lhr_none
    lw      t0, WIFI_OFF_RX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, WIFI_OFF_RX_COUNT(s0)

    lbu     t0, 0(s1)
    /* 1. ESP-NOW Action frame (0xD0) */
    li      t1, WLAN_SUB_ACTION
    bne     t0, t1, .Lhr_chk_data
    mv      a0, s1
    mv      a1, s2
    mv      a2, s5                          /* src6 at eth_out+0 */
    addi    a3, s5, 6                       /* pay at eth_out+6 */
    li      a4, WLAN_ESPNOW_MAX_PAYLOAD
    call    mc_wifi_unwrap_espnow
    bltz    a0, .Lhr_none
    addi    t0, a0, 6
    sw      t0, 0(s6)
    li      a0, 2
    j       .Lhr_ret

.Lhr_chk_data:
    andi    t1, t0, 0x0C
    li      t2, WLAN_FC_TYPE_DATA
    beq     t1, t2, .Lhr_data
    li      t2, WLAN_FC_TYPE_MGMT
    bne     t1, t2, .Lhr_none

    /* ---- Management frames ---- */
    lbu     t2, WIFI_OFF_MODE(s0)
    li      t3, WIFI_MODE_AP
    beq     t2, t3, .Lhr_ap_mgmt

    /* STA Management FSM */
    lbu     t3, WIFI_OFF_STATE(s0)
    li      t4, WIFI_ST_SCAN
    beq     t3, t4, .Lhr_sta_scan
    /* Handle AP DEAUTH (0xC0) or DISASSOC (0xA0) in ANY post-scan state (incl. EAPOL_M1/M3!) */
    li      t4, 0xC0
    beq     t0, t4, .Lhr_deauth
    li      t4, 0xA0
    beq     t0, t4, .Lhr_deauth
    li      t4, WIFI_ST_AUTH
    beq     t3, t4, .Lhr_sta_auth
    li      t4, WIFI_ST_ASSOC
    beq     t3, t4, .Lhr_sta_assoc
    j       .Lhr_none

.Lhr_sta_conn_mgmt:
    /* Handle AP DEAUTH (0xC0) or DISASSOC (0xA0) addressed to our STA MAC -> auto re-auth! */
    li      t1, 0xC0
    beq     t0, t1, .Lhr_deauth
    li      t1, 0xA0
    bne     t0, t1, .Lhr_none
.Lhr_deauth:
    li      t1, 26
    bltu    s2, t1, .Lhr_none
    addi    a0, s1, 4
    addi    a1, s0, WIFI_OFF_MAC
    li      a2, 6
    call    _wmac_memcmp
    bnez    a0, .Lhr_none
    addi    a0, s1, 16
    addi    a1, s0, WIFI_OFF_BSSID
    li      a2, 6
    call    _wmac_memcmp
    bnez    a0, .Lhr_none
    lbu     t0, WIFI_OFF_FLAGS(s0)
    andi    t0, t0, ~WIFI_FLG_PTK_VALID
    sb      t0, WIFI_OFF_FLAGS(s0)
    li      t0, WIFI_ST_AUTH
    sb      t0, WIFI_OFF_STATE(s0)
    mv      a0, s0
    li      a1, WLAN_SUB_AUTH
    mv      a2, s3
    call    mc_wifi_build_mgmt
    sw      a0, 0(s4)
    li      a0, 3
    j       .Lhr_ret

.Lhr_sta_scan:
    li      t1, WLAN_SUB_BEACON
    beq     t0, t1, .Lhr_scan_ie
    li      t1, WLAN_SUB_PROBE_RESP
    bne     t0, t1, .Lhr_none
.Lhr_scan_ie:
    /* Fixed 12B after hdr24 -> SSID IE starts at frame+36 (ID=0, len, bytes) */
    li      t1, 38
    bltu    s2, t1, .Lhr_none
    lbu     t1, 36(s1)
    bnez    t1, .Lhr_none
    lbu     t1, 37(s1)                      /* ie_ssid_len */
    lbu     t2, WIFI_OFF_SSID_LEN(s0)
    bne     t1, t2, .Lhr_none
    addi    t3, t1, 38
    bltu    s2, t3, .Lhr_none
    addi    a0, s1, 38
    addi    a1, s0, WIFI_OFF_SSID
    mv      a2, t1
    call    _wmac_memcmp
    bnez    a0, .Lhr_none
    /* Found target AP! Save BSSID (A3 = frame+16), parse DS IE (tag=3,len=1) channel, send Auth Req */
    addi    a0, s0, WIFI_OFF_BSSID
    addi    a1, s1, 16
    li      a2, 6
    call    _wmac_memcpy
    /* Scan IEs from frame+36 for DS Parameter Set (id=3, len=1) -> WIFI_OFF_CHANNEL */
    li      t0, 36
.Lhr_ds_sc:
    addi    t1, t0, 2
    bgtu    t1, s2, .Lhr_ds_dn
    add     t2, s1, t0
    lbu     t3, 0(t2)                       /* id */
    lbu     t4, 1(t2)                       /* len */
    addi    t1, t1, 0
    add     t5, t1, t4
    bgtu    t5, s2, .Lhr_ds_dn
    li      t6, 3; bne t3, t6, .Lhr_ds_nx
    li      t6, 1; bne t4, t6, .Lhr_ds_nx
    lbu     t3, 2(t2)
    beqz    t3, .Lhr_ds_dn
    li      t6, 14; bgeu t3, t6, .Lhr_ds_dn
    sb      t3, WIFI_OFF_CHANNEL(s0)
    j       .Lhr_ds_dn
.Lhr_ds_nx:
    mv      t0, t5
    j       .Lhr_ds_sc
.Lhr_ds_dn:
    li      t0, WIFI_ST_AUTH
    sb      t0, WIFI_OFF_STATE(s0)
    mv      a0, s0
    li      a1, WLAN_SUB_AUTH
    mv      a2, s3
    call    mc_wifi_build_mgmt
    sw      a0, 0(s4)
    li      a0, 3
    j       .Lhr_ret

.Lhr_sta_auth:
    li      t1, WLAN_SUB_AUTH
    bne     t0, t1, .Lhr_none
    li      t1, 30
    bltu    s2, t1, .Lhr_none
    addi    a0, s1, 4; addi a1, s0, WIFI_OFF_MAC; li a2, 6; call _wmac_memcmp
    bnez    a0, .Lhr_none
    lhu     t1, 28(s1)                      /* status == 0 */
    bnez    t1, .Lhr_none
    li      t0, WIFI_ST_ASSOC
    sb      t0, WIFI_OFF_STATE(s0)
    mv      a0, s0
    li      a1, WLAN_SUB_ASSOC_REQ
    mv      a2, s3
    call    mc_wifi_build_mgmt
    sw      a0, 0(s4)
    li      a0, 3
    j       .Lhr_ret

.Lhr_sta_assoc:
    li      t1, WLAN_SUB_ASSOC_RESP
    bne     t0, t1, .Lhr_none
    li      t1, 30
    bltu    s2, t1, .Lhr_none
    addi    a0, s1, 4; addi a1, s0, WIFI_OFF_MAC; li a2, 6; call _wmac_memcmp
    bnez    a0, .Lhr_none
    lhu     t1, 26(s1)                      /* status == 0 */
    bnez    t1, .Lhr_none
    lhu     t1, 28(s1)
    li      t2, 0x3FFF
    and     t1, t1, t2
    sh      t1, WIFI_OFF_AID(s0)
    lbu     t1, WIFI_OFF_FLAGS(s0)
    andi    t1, t1, WIFI_FLG_WPA2
    bnez    t1, .Lhr_wait_m1
    li      t0, WIFI_ST_CONNECTED
    sb      t0, WIFI_OFF_STATE(s0)
    li      a0, 3
    j       .Lhr_ret
.Lhr_wait_m1:
    li      t0, WIFI_ST_EAPOL_M1
    sb      t0, WIFI_OFF_STATE(s0)
    li      a0, 3
    j       .Lhr_ret

    /* ---- AP Management FSM ---- */
.Lhr_ap_mgmt:
    li      t1, WLAN_SUB_PROBE_REQ
    beq     t0, t1, .Lhr_ap_probe
    li      t1, WLAN_SUB_AUTH
    beq     t0, t1, .Lhr_ap_auth
    li      t1, WLAN_SUB_ASSOC_REQ
    beq     t0, t1, .Lhr_ap_assoc
    j       .Lhr_none

.Lhr_ap_probe:
    addi    a0, s0, WIFI_OFF_PEER_MAC
    addi    a1, s1, 10
    li      a2, 6
    call    _wmac_memcpy
    mv      a0, s0
    li      a1, WLAN_SUB_PROBE_RESP
    mv      a2, s3
    call    mc_wifi_build_mgmt
    sw      a0, 0(s4)
    li      a0, 3
    j       .Lhr_ret

.Lhr_ap_auth:
    addi    a0, s0, WIFI_OFF_PEER_MAC
    addi    a1, s1, 10
    li      a2, 6
    call    _wmac_memcpy
    mv      a0, s0
    li      a1, WLAN_SUB_AUTH
    mv      a2, s3
    call    mc_wifi_build_mgmt
    sw      a0, 0(s4)
    li      a0, 3
    j       .Lhr_ret

.Lhr_ap_assoc:
    addi    a0, s0, WIFI_OFF_PEER_MAC
    addi    a1, s1, 10
    li      a2, 6
    call    _wmac_memcpy
    lbu     t0, WIFI_OFF_FLAGS(s0)
    ori     t0, t0, WIFI_FLG_AP_CLI_ASSOC
    andi    t0, t0, ~(WIFI_FLG_PTK_VALID | WIFI_FLG_AP_CLI_AUTH)
    sb      t0, WIFI_OFF_FLAGS(s0)
    /* Reset replay counter to 1 */
    addi    a0, s0, WIFI_OFF_REPLAY_CNT
    li      a1, 8
    call    _wmac_memzero
    li      t0, 1
    sb      t0, WIFI_OFF_REPLAY_CNT+7(s0)
    mv      a0, s0
    li      a1, WLAN_SUB_ASSOC_RESP
    mv      a2, s3
    call    mc_wifi_build_mgmt
    sw      a0, 0(s4)
    li      a0, 3
    j       .Lhr_ret

    /* ---- Data & EAPOL-Key Frames ---- */
.Lhr_data:
    mv      a0, s0
    mv      a1, s1
    mv      a2, s2
    mv      a3, s5
    li      a4, 1520
    call    mc_wifi_unwrap_data
    bltz    a0, .Lhr_none
    mv      s7, a0                          /* eth_len */

    /* Check EtherType == 0x888E (EAPOL) */
    lbu     t0, 12(s5)
    lbu     t1, 13(s5)
    slli    t0, t0, 8
    or      t0, t0, t1
    li      t1, ETHERTYPE_EAPOL
    beq     t0, t1, .Lhr_eapol

    /* Normal Ethernet frame */
    sw      s7, 0(s6)
    li      a0, 1
    j       .Lhr_ret

.Lhr_eapol:
    /* s5+14 = EAPOL start, length = s7 - 14 */
    li      t0, 14 + 99
    bltu    s7, t0, .Lhr_none
    /* Ignore EAPOL frames addressed to other STAs on the same AP! */
    mv      a0, s5; addi a1, s0, WIFI_OFF_MAC; li a2, 6; call _wmac_memcmp
    bnez    a0, .Lhr_none
    addi    s1, s5, 14                      /* reuse s1 = eapol ptr */
    addi    s2, s7, -14                     /* reuse s2 = eapol len */
    lbu     t0, 5(s1)
    lbu     t1, 6(s1)
    slli    t0, t0, 8
    or      s7, t0, t1                      /* s7 = key_info */

    lbu     t0, WIFI_OFF_MODE(s0)
    li      t1, WIFI_MODE_AP
    beq     t0, t1, .Lhr_ap_eapol

    /* --- STA EAPOL Msg 1 or Msg 3 --- */
    andi    t0, s7, WPA2_KEY_INFO_MIC
    bnez    t0, .Lhr_sta_m3

    /* STA Msg 1: if already connected (PTK_VALID set -> AP PTK rekey), cleanly re-auth */
    lbu     t0, WIFI_OFF_FLAGS(s0)
    andi    t1, t0, WIFI_FLG_PTK_VALID
    beqz    t1, 1f
    andi    t0, t0, ~WIFI_FLG_PTK_VALID
    sb      t0, WIFI_OFF_FLAGS(s0)
    li      t0, WIFI_ST_AUTH
    sb      t0, WIFI_OFF_STATE(s0)
    mv      a0, s0
    li      a1, WLAN_SUB_AUTH
    mv      a2, s3
    call    mc_wifi_build_mgmt
    sw      a0, 0(s4)
    li      a0, 3
    j       .Lhr_ret
1:  addi    a0, s0, WIFI_OFF_REPLAY_CNT; addi a1, s1, 9;  li a2, 8;  call _wmac_memcpy
    addi    a0, s0, WIFI_OFF_ANONCE;     addi a1, s1, 17; li a2, 32; call _wmac_memcpy
    mv      a0, s0
    call    mc_wifi_derive_ptk
    li      t0, WIFI_ST_EAPOL_M3
    sb      t0, WIFI_OFF_STATE(s0)
    mv      a0, s0
    li      a1, 2
    mv      a2, s3
    call    mc_wifi_build_eapol
    sw      a0, 0(s4)
    li      a0, 3
    j       .Lhr_ret

.Lhr_sta_m3:
    /* Verify MIC with KCK (PTK+0) */
    addi    a0, sp, 20; addi a1, s1, 81; li a2, 16; call _wmac_memcpy
    addi    a0, s1, 81; li a1, 16; call _wmac_memzero
    addi    a0, s0, WIFI_OFF_PTK
    li      a1, 16
    mv      a2, s1
    mv      a3, s2
    mv      a4, sp
    call    mc_hmac_sha1
    mv      a0, sp
    addi    a1, sp, 20
    li      a2, 16
    call    _wmac_memcmp
    bnez    a0, .Lhr_none

    /* Save replay_cnt */
    addi    a0, s0, WIFI_OFF_REPLAY_CNT; addi a1, s1, 9; li a2, 8; call _wmac_memcpy

    /* Unwrap encrypted Key Data (GTK) if key_data_len >= 16 and multiple of 8 */
    lbu     t0, 97(s1)
    lbu     t1, 98(s1)
    slli    t0, t0, 8
    or      t0, t0, t1                      /* kd_len */
    li      t1, 16
    bltu    t0, t1, .Lhr_m3_tx4
    li      t1, 136
    bgtu    t0, t1, .Lhr_m3_tx4
    addi    t2, t0, -8
    srli    t2, t2, 3                       /* n_blocks */
    addi    a0, s0, WIFI_OFF_PTK + 16       /* KEK */
    addi    a1, s1, 99
    mv      a2, t2
    addi    a3, sp, 36                      /* unwrapped kd */
    call    mc_aes_key_unwrap
    beqz    a0, .Lhr_m3_tx4
    /* Scan unwrapped KDEs for GTK (0xDD, len>=22, 00 0F AC 01) */
    li      t0, 0
.Lhr_gtk_scan:
    li      t1, 112
    bgeu    t0, t1, .Lhr_m3_tx4
    addi    t2, sp, 36
    add     t2, t2, t0
    lbu     t3, 0(t2)                       /* tag */
    lbu     t4, 1(t2)                       /* tlen */
    li      t5, 0xDD
    bne     t3, t5, .Lhr_gtk_next
    li      t5, 22
    bltu    t4, t5, .Lhr_gtk_next
    lbu     t5, 2(t2); bnez t5, .Lhr_gtk_next
    lbu     t5, 3(t2); li t6, 0x0F; bne t5, t6, .Lhr_gtk_next
    lbu     t5, 4(t2); li t6, 0xAC; bne t5, t6, .Lhr_gtk_next
    lbu     t5, 5(t2); li t6, 0x01; bne t5, t6, .Lhr_gtk_next
    /* Found GTK at t2+8! */
    addi    a0, s0, WIFI_OFF_GTK
    addi    a1, t2, 8
    li      a2, 16
    call    _wmac_memcpy
    lbu     t3, WIFI_OFF_FLAGS(s0)
    ori     t3, t3, WIFI_FLG_GTK_VALID
    sb      t3, WIFI_OFF_FLAGS(s0)
    j       .Lhr_m3_tx4
.Lhr_gtk_next:
    addi    t0, t0, 2
    add     t0, t0, t4
    j       .Lhr_gtk_scan

.Lhr_m3_tx4:
    /* Pairwise=1 -> 4-way M4 (msg 4); Pairwise=0 -> Group Key M2 (msg 5, GTK rekey!) */
    mv      a0, s0
    li      a1, 4
    andi    t0, s7, WPA2_KEY_INFO_PAIRWISE
    bnez    t0, 1f
    li      a1, 5
1:  mv      a2, s3
    call    mc_wifi_build_eapol
    sw      a0, 0(s4)
    lbu     t0, WIFI_OFF_FLAGS(s0)
    ori     t0, t0, WIFI_FLG_PTK_VALID
    sb      t0, WIFI_OFF_FLAGS(s0)
    li      t0, WIFI_ST_CONNECTED
    sb      t0, WIFI_OFF_STATE(s0)
    li      a0, 3
    j       .Lhr_ret

    /* --- AP EAPOL Msg 2 or Msg 4 --- */
.Lhr_ap_eapol:
    andi    t0, s7, WPA2_KEY_INFO_SECURE
    bnez    t0, .Lhr_ap_m4

    /* AP Msg 2: save SNonce, derive PTK, verify MIC, inc replay_cnt, send Msg 3 */
    addi    a0, s0, WIFI_OFF_SNONCE; addi a1, s1, 17; li a2, 32; call _wmac_memcpy
    mv      a0, s0
    call    mc_wifi_derive_ptk

    addi    a0, sp, 20; addi a1, s1, 81; li a2, 16; call _wmac_memcpy
    addi    a0, s1, 81; li a1, 16; call _wmac_memzero
    addi    a0, s0, WIFI_OFF_PTK
    li      a1, 16
    mv      a2, s1
    mv      a3, s2
    mv      a4, sp
    call    mc_hmac_sha1
    mv      a0, sp
    addi    a1, sp, 20
    li      a2, 16
    call    _wmac_memcmp
    bnez    a0, .Lhr_none

    /* Increment replay_cnt[7] and send Msg 3 */
    lbu     t0, WIFI_OFF_REPLAY_CNT+7(s0)
    addi    t0, t0, 1
    sb      t0, WIFI_OFF_REPLAY_CNT+7(s0)
    mv      a0, s0
    li      a1, 3
    mv      a2, s3
    call    mc_wifi_build_eapol
    sw      a0, 0(s4)
    li      a0, 3
    j       .Lhr_ret

.Lhr_ap_m4:
    /* AP Msg 4: verify MIC, mark PTK_VALID + GTK_VALID + AP_CLI_AUTH */
    addi    a0, sp, 20; addi a1, s1, 81; li a2, 16; call _wmac_memcpy
    addi    a0, s1, 81; li a1, 16; call _wmac_memzero
    addi    a0, s0, WIFI_OFF_PTK
    li      a1, 16
    mv      a2, s1
    mv      a3, s2
    mv      a4, sp
    call    mc_hmac_sha1
    mv      a0, sp
    addi    a1, sp, 20
    li      a2, 16
    call    _wmac_memcmp
    bnez    a0, .Lhr_none

    lbu     t0, WIFI_OFF_FLAGS(s0)
    ori     t0, t0, (WIFI_FLG_PTK_VALID | WIFI_FLG_GTK_VALID | WIFI_FLG_AP_CLI_AUTH)
    sb      t0, WIFI_OFF_FLAGS(s0)
    li      a0, 3
    j       .Lhr_ret

.Lhr_none:
    li      a0, 0
.Lhr_ret:
    lw      s7, 188(sp)
    lw      s6, 192(sp)
    lw      s5, 196(sp)
    lw      s4, 200(sp)
    lw      s3, 204(sp)
    lw      s2, 208(sp)
    lw      s1, 212(sp)
    lw      s0, 216(sp)
    lw      ra, 220(sp)
    addi    sp, sp, 224
    ret
    .size mc_wifi_handle_rx, .-mc_wifi_handle_rx
