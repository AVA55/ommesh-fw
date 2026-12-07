/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * Lightweight 802.11 MAC + WPA2-PSK (STA & AP) + ESP-NOW (~3.2 KB)
 * Compatible with BOTH qemu-xtensa-static (-cpu dc232b) AND ESP32-S3 silicon.
 * ============================================================================ */
#include "wifi_consts.inc"

    .section .rodata.wifi_mac, "a", @progbits
    .align 4
.Lwifi_rsn_ie:
    .byte 0x30, 0x14
    .byte 0x01, 0x00
    .byte 0x00, 0x0F, 0xAC, 0x04
    .byte 0x01, 0x00, 0x00, 0x0F, 0xAC, 0x04
    .byte 0x01, 0x00, 0x00, 0x0F, 0xAC, 0x02
    .byte 0x00, 0x00

.Lwifi_rates_ie:
    .byte 0x01, 0x04
    .byte 0x82, 0x84, 0x8B, 0x96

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
    .align 4
    .type _wmac_memcpy, @function
_wmac_memcpy:
    entry   sp, 16
.Lwmc_l:
    beqz    a4, .Lwmc_d
    l8ui    a5, a3, 0
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lwmc_l
.Lwmc_d:
    retw.n

    .align 4
    .type _wmac_memzero, @function
_wmac_memzero:
    entry   sp, 16
    movi    a4, 0
.Lwmz_l:
    beqz    a3, .Lwmz_d
    s8i     a4, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, -1
    j       .Lwmz_l
.Lwmz_d:
    retw.n

    .align 4
    .type _wmac_memcmp, @function
_wmac_memcmp:
    entry   sp, 16
.Lwmp_l:
    beqz    a4, .Lwmp_eq
    l8ui    a5, a2, 0
    l8ui    a6, a3, 0
    sub     a5, a5, a6
    bnez    a5, .Lwmp_ne
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lwmp_l
.Lwmp_ne:
    mov     a2, a5
    retw.n
.Lwmp_eq:
    movi    a2, 0
    retw.n

    .align 4
    .type _wmac_next_seq, @function
_wmac_next_seq:
    entry   sp, 16
    l16ui   a4, a2, WIFI_OFF_SEQ
    slli    a5, a4, 4
    s8i     a5, a3, 22
    srli    a5, a5, 8
    s8i     a5, a3, 23
    addi    a4, a4, 1
    extui   a4, a4, 0, 12
    s16i    a4, a2, WIFI_OFF_SEQ
    retw.n

/* ============================================================================
 * void mc_wifi_init(st, mac6, mode, ssid, ssid_len, pwd, pwd_len)
 *   a2=st, a3=mac6, a4=mode, a5=ssid, a6=ssid_len, a7=pwd, 48(sp)=pwd_len
 * ============================================================================ */
    .section .text.mc_wifi_init, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_init
    .type mc_wifi_init, @function
mc_wifi_init:
    entry   sp, 48                          /* +0=pwd_len_saved */
    l32i    a8, sp, 48                      /* 7th arg: pwd_len */
    s32i    a8, sp, 0

    mov     a10, a2
    movi    a11, WIFI_STATE_SIZE
    call8   _wmac_memzero

    s8i     a4, a2, WIFI_OFF_MODE
    addi    a10, a2, WIFI_OFF_MAC
    mov     a11, a3
    movi    a12, 6
    call8   _wmac_memcpy

    movi    a8, 32
    bgeu    a8, a6, .Lwi_sl
    mov     a6, a8
.Lwi_sl:
    s8i     a6, a2, WIFI_OFF_SSID_LEN
    beqz    a6, .Lwi_pwd
    addi    a10, a2, WIFI_OFF_SSID
    mov     a11, a5
    mov     a12, a6
    call8   _wmac_memcpy

.Lwi_pwd:
    l32i    a8, sp, 0                       /* pwd_len */
    movi    a9, 63
    bgeu    a9, a8, .Lwi_pl
    mov     a8, a9
.Lwi_pl:
    s32i    a8, sp, 0
    s8i     a8, a2, WIFI_OFF_PWD_LEN
    beqz    a8, .Lwi_seed0
    addi    a10, a2, WIFI_OFF_PWD
    mov     a11, a7
    mov     a12, a8
    call8   _wmac_memcpy

    l32i    a8, sp, 0
    bltui   a8, 8, .Lwi_seed0
    movi    a9, WIFI_FLG_WPA2
    s8i     a9, a2, WIFI_OFF_FLAGS
    addi    a10, a2, WIFI_OFF_PWD
    mov     a11, a8
    addi    a12, a2, WIFI_OFF_SSID
    mov     a13, a6
    movi    a14, 4096
    addi    a15, a2, WIFI_OFF_PMK
    call8   mc_pbkdf2_sha1

.Lwi_seed0:
    l8ui    a8, a2, (WIFI_OFF_MAC + 5)
    movi    a9, 0
.Lwi_seed:
    addi    a10, a9, 0x37
    xor     a10, a10, a8
    movi    a11, WIFI_OFF_ANONCE
    add     a11, a2, a11
    add     a11, a11, a9
    s8i     a10, a11, 0
    movi    a12, 0x5A
    xor     a10, a10, a12
    s8i     a10, a11, 32
    bgeui   a9, 16, .Lwi_sn
    movi    a12, 0xA3
    xor     a10, a10, a12
    movi    a11, WIFI_OFF_GTK
    add     a11, a2, a11
    add     a11, a11, a9
    s8i     a10, a11, 0
.Lwi_sn:
    addi    a9, a9, 1
    bltui   a9, 32, .Lwi_seed

    movi    a8, 1
    movi    a9, WIFI_OFF_GTK_IDX
    add     a9, a2, a9
    s8i     a8, a9, 0

    beqi    a4, WIFI_MODE_STA, .Lwi_sta
    beqi    a4, WIFI_MODE_AP, .Lwi_ap
    movi    a8, 1
    s8i     a8, a2, WIFI_OFF_CHANNEL
    retw.n

.Lwi_sta:
    movi    a8, WIFI_ST_SCAN
    s8i     a8, a2, WIFI_OFF_STATE
    movi    a8, 1
    s8i     a8, a2, WIFI_OFF_CHANNEL
    movi    a9, WIFI_OFF_SCAN_CH
    add     a9, a2, a9
    s8i     a8, a9, 0
    retw.n

.Lwi_ap:
    movi    a8, WIFI_ST_AP_READY
    s8i     a8, a2, WIFI_OFF_STATE
    movi    a8, 6
    s8i     a8, a2, WIFI_OFF_CHANNEL
    addi    a10, a2, WIFI_OFF_BSSID
    addi    a11, a2, WIFI_OFF_MAC
    movi    a12, 6
    call8   _wmac_memcpy
    retw.n
    .size mc_wifi_init, .-mc_wifi_init

/* ============================================================================
 * void mc_wifi_derive_ptk(WifiMacState *st)
 * ============================================================================ */
    .section .text.mc_wifi_derive_ptk, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_derive_ptk
    .type mc_wifi_derive_ptk, @function
mc_wifi_derive_ptk:
    entry   sp, 128                         /* sp+0..75=data76 (+52 save) */
    addi    a4, a2, WIFI_OFF_BSSID
    l8ui    a6, a2, WIFI_OFF_MODE
    beqi    a6, WIFI_MODE_AP, .Ldp_ap
    addi    a5, a2, WIFI_OFF_MAC
    j       .Ldp_cmpmac
.Ldp_ap:
    addi    a5, a2, WIFI_OFF_PEER_MAC
.Ldp_cmpmac:
    mov     a10, a4; mov a11, a5; movi a12, 6; call8 _wmac_memcmp
    bgei    a10, 1, .Ldp_msw
    j       .Ldp_mok
.Ldp_msw:
    mov     a6, a4; mov a4, a5; mov a5, a6
.Ldp_mok:
    mov     a10, sp;      mov a11, a4; movi a12, 6; call8 _wmac_memcpy
    addi    a10, sp, 6;   mov a11, a5; movi a12, 6; call8 _wmac_memcpy

    movi    a4, WIFI_OFF_ANONCE; add a4, a2, a4
    movi    a5, WIFI_OFF_SNONCE; add a5, a2, a5
    mov     a10, a4; mov a11, a5; movi a12, 32; call8 _wmac_memcmp
    bgei    a10, 1, .Ldp_nsw
    j       .Ldp_nok
.Ldp_nsw:
    mov     a6, a4; mov a4, a5; mov a5, a6
.Ldp_nok:
    addi    a10, sp, 12;  mov a11, a4; movi a12, 32; call8 _wmac_memcpy
    addi    a10, sp, 44;  mov a11, a5; movi a12, 32; call8 _wmac_memcpy

    addi    a10, a2, WIFI_OFF_PMK
    mov     a11, sp
    movi    a12, 76
    movi    a13, WIFI_OFF_PTK; add a13, a2, a13
    movi    a14, 48
    call8   mc_wpa2_prf512
    retw.n
    .size mc_wifi_derive_ptk, .-mc_wifi_derive_ptk

/* ============================================================================
 * u32 mc_wifi_wrap_espnow(dst6, src6, payload, len, out80211)
 * ============================================================================ */
    .section .text.mc_wifi_wrap_espnow, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_wrap_espnow
    .type mc_wifi_wrap_espnow, @function
mc_wifi_wrap_espnow:
    entry   sp, 32
    movi    a7, WLAN_ESPNOW_MAX_PAYLOAD
    bgeu    a7, a5, .Lwe_cl
    mov     a5, a7
.Lwe_cl:
    movi    a7, WLAN_SUB_ACTION; s8i a7, a6, 0
    movi    a7, 0
    s8i     a7, a6, 1; s8i a7, a6, 2; s8i a7, a6, 3
    addi    a10, a6, 4;  mov a11, a2; movi a12, 6; call8 _wmac_memcpy
    addi    a10, a6, 10; mov a11, a3; movi a12, 6; call8 _wmac_memcpy
    addi    a10, a6, 16; movi a11, .Lwifi_bcast; movi a12, 6; call8 _wmac_memcpy
    movi    a7, 0; s8i a7, a6, 22; s8i a7, a6, 23

    movi    a7, WLAN_ESPNOW_CAT;  s8i a7, a6, 24
    movi    a7, WLAN_ESPNOW_OUI0; s8i a7, a6, 25
    movi    a7, WLAN_ESPNOW_OUI1; s8i a7, a6, 26
    movi    a7, WLAN_ESPNOW_OUI2; s8i a7, a6, 27
    movi    a7, 0x4D; s8i a7, a6, 28
    movi    a7, 0x43; s8i a7, a6, 29
    s8i     a5, a6, 30
    movi    a7, 0x01; s8i a7, a6, 31
    movi    a7, 0xDD; s8i a7, a6, 32
    addi    a7, a5, 5; s8i a7, a6, 33
    movi    a7, WLAN_ESPNOW_OUI0; s8i a7, a6, 34
    movi    a7, WLAN_ESPNOW_OUI1; s8i a7, a6, 35
    movi    a7, WLAN_ESPNOW_OUI2; s8i a7, a6, 36
    movi    a7, WLAN_ESPNOW_TYPE; s8i a7, a6, 37
    movi    a7, 0x01; s8i a7, a6, 38

    addi    a10, a6, 39; mov a11, a4; mov a12, a5; call8 _wmac_memcpy
    addi    a2, a5, 39
    retw.n
    .size mc_wifi_wrap_espnow, .-mc_wifi_wrap_espnow

/* ============================================================================
 * i32 mc_wifi_unwrap_espnow(frame80211, len, out_src6, out_pay, cap)
 * ============================================================================ */
    .section .text.mc_wifi_unwrap_espnow, "ax", @progbits
    .align 4
    .globl mc_wifi_unwrap_espnow
    .type mc_wifi_unwrap_espnow, @function
mc_wifi_unwrap_espnow:
    entry   sp, 32
    movi    a7, 39
    bltu    a3, a7, .Lue_fail
    l8ui    a7, a2, 0;  movi a8, WLAN_SUB_ACTION;  bne a7, a8, .Lue_fail
    l8ui    a7, a2, 24; movi a8, WLAN_ESPNOW_CAT;  bne a7, a8, .Lue_fail
    l8ui    a7, a2, 25; movi a8, WLAN_ESPNOW_OUI0; bne a7, a8, .Lue_fail
    l8ui    a7, a2, 26; movi a8, WLAN_ESPNOW_OUI1; bne a7, a8, .Lue_fail
    l8ui    a7, a2, 27; movi a8, WLAN_ESPNOW_OUI2; bne a7, a8, .Lue_fail
    l8ui    a7, a2, 32; movi a8, 0xDD;             bne a7, a8, .Lue_fail
    l8ui    a7, a2, 34; movi a8, WLAN_ESPNOW_OUI0; bne a7, a8, .Lue_fail
    l8ui    a7, a2, 35; movi a8, WLAN_ESPNOW_OUI1; bne a7, a8, .Lue_fail
    l8ui    a7, a2, 36; movi a8, WLAN_ESPNOW_OUI2; bne a7, a8, .Lue_fail
    l8ui    a7, a2, 37; movi a8, WLAN_ESPNOW_TYPE; bne a7, a8, .Lue_fail

    l8ui    a7, a2, 33
    bltui   a7, 5, .Lue_fail
    addi    a7, a7, -5                      /* plen */
    addi    a8, a7, 39
    bltu    a3, a8, .Lue_fail
    bltu    a6, a7, .Lue_fail

    beqz    a4, .Lue_cp
    mov     a10, a4; addi a11, a2, 10; movi a12, 6; call8 _wmac_memcpy
.Lue_cp:
    mov     a10, a5; addi a11, a2, 39; mov a12, a7; call8 _wmac_memcpy
    mov     a2, a7
    retw.n
.Lue_fail:
    movi    a2, -1
    retw.n
    .size mc_wifi_unwrap_espnow, .-mc_wifi_unwrap_espnow

/* ============================================================================
 * u32 mc_wifi_wrap_data(st, eth, eth_len, out80211, cap)
 * ============================================================================ */
    .section .text.mc_wifi_wrap_data, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_wrap_data
    .type mc_wifi_wrap_data, @function
mc_wifi_wrap_data:
    /* sp+0..1535=llc_pt (+64 save area) */
    entry   sp, 1600
    movi    a7, ETH_HDR_LEN
    bltu    a4, a7, .Lwd_zero
    addi    a7, a4, -ETH_HDR_LEN            /* a7 = pay_len */
    movi    a8, 1520
    bltu    a8, a7, .Lwd_zero

    movi    a8, WLAN_FC_TYPE_DATA; s8i a8, a5, 0
    movi    a8, 0; s8i a8, a5, 2; s8i a8, a5, 3

    l8ui    a8, a2, WIFI_OFF_MODE
    beqi    a8, WIFI_MODE_AP, .Lwd_ap
    movi    a8, WLAN_FC1_TODS; s8i a8, a5, 1
    addi    a10, a5, 4;  addi a11, a2, WIFI_OFF_BSSID; movi a12, 6; call8 _wmac_memcpy
    addi    a10, a5, 10; addi a11, a2, WIFI_OFF_MAC;   movi a12, 6; call8 _wmac_memcpy
    addi    a10, a5, 16; mov  a11, a3;                 movi a12, 6; call8 _wmac_memcpy
    j       .Lwd_seq
.Lwd_ap:
    movi    a8, WLAN_FC1_FROMDS; s8i a8, a5, 1
    addi    a10, a5, 4;  mov  a11, a3;                 movi a12, 6; call8 _wmac_memcpy
    addi    a10, a5, 10; addi a11, a2, WIFI_OFF_MAC;   movi a12, 6; call8 _wmac_memcpy
    addi    a10, a5, 16; addi a11, a3, 6;              movi a12, 6; call8 _wmac_memcpy

.Lwd_seq:
    mov     a10, a2; mov a11, a5; call8 _wmac_next_seq

    l8ui    a8, a2, WIFI_OFF_FLAGS
    bbci    a8, 1, .Lwd_plain               /* bit1 = WIFI_FLG_PTK_VALID */
    l8ui    a8, a3, 12
    l8ui    a9, a3, 13
    slli    a8, a8, 8
    or      a8, a8, a9
    movi    a9, ETHERTYPE_EAPOL
    beq     a8, a9, .Lwd_plain

    addi    a8, a7, 48
    bltu    a6, a8, .Lwd_zero

    l8ui    a8, a5, 1
    movi    a9, WLAN_FC1_PROTECTED
    or      a8, a8, a9
    s8i     a8, a5, 1

    mov     a10, sp; movi a11, .Lwifi_llc_hdr; movi a12, 6; call8 _wmac_memcpy
    l8ui    a8, a3, 12; s8i a8, sp, 6
    l8ui    a8, a3, 13; s8i a8, sp, 7
    addi    a10, sp, 8; addi a11, a3, ETH_HDR_LEN; mov a12, a7; call8 _wmac_memcpy

    movi    a8, WIFI_OFF_TX_PN; add a8, a2, a8
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
    bnez    a9, .Lwd_pn_ok
    l32i    a9, a8, 4
    addi    a9, a9, 1
    s32i    a9, a8, 4
.Lwd_pn_ok:
    movi    a10, WIFI_OFF_PTK + 32; add a10, a2, a10
    mov     a11, a5
    mov     a12, a8                         /* tx_pn */
    mov     a13, sp
    addi    a14, a7, 8
    addi    a15, a5, 24
    call8   mc_ccmp_encrypt
    addi    a2, a10, 24
    retw.n

.Lwd_plain:
    addi    a8, a7, 32
    bltu    a6, a8, .Lwd_zero
    addi    a10, a5, 24; movi a11, .Lwifi_llc_hdr; movi a12, 6; call8 _wmac_memcpy
    l8ui    a8, a3, 12; s8i a8, a5, 30
    l8ui    a8, a3, 13; s8i a8, a5, 31
    addi    a10, a5, 32; addi a11, a3, ETH_HDR_LEN; mov a12, a7; call8 _wmac_memcpy
    addi    a2, a7, 32
    retw.n

.Lwd_zero:
    movi    a2, 0
    retw.n
    .size mc_wifi_wrap_data, .-mc_wifi_wrap_data

/* ============================================================================
 * i32 mc_wifi_unwrap_data(st, frame80211, len, out_eth, cap)
 * ============================================================================ */
    .section .text.mc_wifi_unwrap_data, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_unwrap_data
    .type mc_wifi_unwrap_data, @function
mc_wifi_unwrap_data:
    /* sp+0..1535=dec_buf (+64 save area) */
    entry   sp, 1600
    bltui   a4, 32, .Lud_fail
    l8ui    a7, a3, 0
    extui   a8, a7, 0, 4
    movi    a9, 0x0C
    and     a8, a8, a9
    bnei    a8, WLAN_FC_TYPE_DATA, .Lud_fail

    movi    a8, 24
    bbci    a7, 7, .Lud_hdr_ok
    movi    a8, 26
.Lud_hdr_ok:
    bltu    a4, a8, .Lud_fail
    sub     a7, a4, a8                      /* a7 = body_len */

    /* Extract dst/src into out_eth[0..11] */
    l8ui    a9, a3, 1
    bbsi    a9, 1, .Lud_fromds              /* bit1 = WLAN_FC1_FROMDS */
    mov     a10, a5;    addi a11, a3, 16; movi a12, 6; call8 _wmac_memcpy
    addi    a10, a5, 6; addi a11, a3, 10; movi a12, 6; call8 _wmac_memcpy
    j       .Lud_prot
.Lud_fromds:
    mov     a10, a5;    addi a11, a3, 4;  movi a12, 6; call8 _wmac_memcpy
    addi    a10, a5, 6; addi a11, a3, 16; movi a12, 6; call8 _wmac_memcpy

.Lud_prot:
    /* Recompute hdr_len (24 or 26) into a8 since call8 clobbered a8 */
    movi    a8, 24
    l8ui    a9, a3, 0
    bbci    a9, 7, .Lud_hl2
    movi    a8, 26
.Lud_hl2:
    l8ui    a9, a3, 1
    bbci    a9, 6, .Lud_plain               /* bit6 = WLAN_FC1_PROTECTED */

    l8ui    a9, a3, 4
    bbci    a9, 0, .Lud_tk
    l8ui    a9, a2, WIFI_OFF_FLAGS
    bbci    a9, 2, .Lud_fail                /* bit2 = GTK_VALID */
    movi    a10, WIFI_OFF_GTK; add a10, a2, a10
    j       .Lud_dec
.Lud_tk:
    l8ui    a9, a2, WIFI_OFF_FLAGS
    bbci    a9, 1, .Lud_fail                /* bit1 = PTK_VALID */
    movi    a10, WIFI_OFF_PTK + 32; add a10, a2, a10
.Lud_dec:
    movi    a9, 1540
    bltu    a9, a7, .Lud_fail
    mov     a11, a3
    add     a12, a3, a8
    mov     a13, a7
    mov     a14, sp
    call8   mc_ccmp_decrypt
    bltz    a10, .Lud_fail
    mov     a7, a10                         /* dec_len */
    mov     a3, sp                          /* a3 = ptr to LLC (callee-saved!) */
    j       .Lud_llc

.Lud_plain:
    add     a3, a3, a8                      /* a3 = ptr to LLC (callee-saved!) */

.Lud_llc:
    bltui   a7, 8, .Lud_fail
    mov     a10, a3; movi a11, .Lwifi_llc_hdr; movi a12, 6; call8 _wmac_memcmp
    bnez    a10, .Lud_fail

    addi    a7, a7, -8                      /* pay_len */
    addi    a9, a7, ETH_HDR_LEN
    bltu    a6, a9, .Lud_fail

    l8ui    a9, a3, 6; s8i a9, a5, 12
    l8ui    a9, a3, 7; s8i a9, a5, 13
    addi    a10, a5, ETH_HDR_LEN; addi a11, a3, 8; mov a12, a7; call8 _wmac_memcpy
    addi    a2, a7, ETH_HDR_LEN
    retw.n

.Lud_fail:
    movi    a2, -1
    retw.n
    .size mc_wifi_unwrap_data, .-mc_wifi_unwrap_data

/* ============================================================================
 * u32 mc_wifi_build_mgmt(st, subtype, out80211)
 * ============================================================================ */
    .section .text.mc_wifi_build_mgmt, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_build_mgmt
    .type mc_wifi_build_mgmt, @function
mc_wifi_build_mgmt:
    entry   sp, 32
    s8i     a3, a4, 0
    movi    a6, 0
    s8i     a6, a4, 1; s8i a6, a4, 2; s8i a6, a4, 3
    addi    a10, a4, 10; addi a11, a2, WIFI_OFF_MAC; movi a12, 6; call8 _wmac_memcpy

    movi    a6, WLAN_SUB_PROBE_REQ; beq a3, a6, .Lbm_bcast
    movi    a6, WLAN_SUB_BEACON;    beq a3, a6, .Lbm_beac_a
    l8ui    a6, a2, WIFI_OFF_MODE
    beqi    a6, WIFI_MODE_AP, .Lbm_ap_a
    addi    a10, a4, 4;  addi a11, a2, WIFI_OFF_BSSID; movi a12, 6; call8 _wmac_memcpy
    addi    a10, a4, 16; addi a11, a2, WIFI_OFF_BSSID; movi a12, 6; call8 _wmac_memcpy
    j       .Lbm_seq
.Lbm_ap_a:
    addi    a10, a4, 4;  addi a11, a2, WIFI_OFF_PEER_MAC; movi a12, 6; call8 _wmac_memcpy
    addi    a10, a4, 16; addi a11, a2, WIFI_OFF_MAC;      movi a12, 6; call8 _wmac_memcpy
    j       .Lbm_seq
.Lbm_beac_a:
    addi    a10, a4, 4;  movi a11, .Lwifi_bcast;     movi a12, 6; call8 _wmac_memcpy
    addi    a10, a4, 16; addi a11, a2, WIFI_OFF_MAC; movi a12, 6; call8 _wmac_memcpy
    j       .Lbm_seq
.Lbm_bcast:
    addi    a10, a4, 4;  movi a11, .Lwifi_bcast; movi a12, 6; call8 _wmac_memcpy
    addi    a10, a4, 16; movi a11, .Lwifi_bcast; movi a12, 6; call8 _wmac_memcpy

.Lbm_seq:
    mov     a10, a2; mov a11, a4; call8 _wmac_next_seq
    addi    a5, a4, 24                      /* body cursor */

    movi    a6, WLAN_SUB_AUTH;       beq a3, a6, .Lbm_auth
    movi    a6, WLAN_SUB_ASSOC_REQ;  beq a3, a6, .Lbm_areq
    movi    a6, WLAN_SUB_ASSOC_RESP; beq a3, a6, .Lbm_arsp
    movi    a6, WLAN_SUB_PROBE_REQ;  beq a3, a6, .Lbm_ies_only

    /* BEACON / PROBE_RESP */
    mov     a10, a5; movi a11, 8; call8 _wmac_memzero
    movi    a6, 100; s8i a6, a5, 8
    movi    a6, 0;   s8i a6, a5, 9
    movi    a6, 0x01
    l8ui    a7, a2, WIFI_OFF_FLAGS
    bbci    a7, 0, .Lbm_bcap
    movi    a7, 0x10; or a6, a6, a7
.Lbm_bcap:
    s8i     a6, a5, 10
    movi    a6, 0; s8i a6, a5, 11
    addi    a5, a5, 12
    j       .Lbm_ies_full

.Lbm_auth:
    movi    a6, 0; s8i a6, a5, 0; s8i a6, a5, 1
    movi    a7, 1
    l8ui    a8, a2, WIFI_OFF_MODE
    bnei    a8, WIFI_MODE_AP, .Lbm_as
    movi    a7, 2
.Lbm_as:
    s8i     a7, a5, 2; s8i a6, a5, 3; s8i a6, a5, 4; s8i a6, a5, 5
    addi    a5, a5, 6
    j       .Lbm_done

.Lbm_areq:
    movi    a6, 0x01
    l8ui    a7, a2, WIFI_OFF_FLAGS
    bbci    a7, 0, .Lbm_ac
    movi    a7, 0x10; or a6, a6, a7
.Lbm_ac:
    s8i     a6, a5, 0
    movi    a6, 0x04; s8i a6, a5, 1
    movi    a6, 10;   s8i a6, a5, 2
    movi    a6, 0;    s8i a6, a5, 3
    addi    a5, a5, 4
    j       .Lbm_ies_full

.Lbm_arsp:
    movi    a6, 0x11; s8i a6, a5, 0
    movi    a6, 0x04; s8i a6, a5, 1
    movi    a6, 0;    s8i a6, a5, 2; s8i a6, a5, 3
    movi    a6, 0x01; s8i a6, a5, 4
    movi    a6, 0xC0; s8i a6, a5, 5
    addi    a5, a5, 6
    mov     a10, a5; movi a11, .Lwifi_rates_ie; movi a12, 6; call8 _wmac_memcpy
    addi    a5, a5, 6
    j       .Lbm_done

.Lbm_ies_only:
    movi    a6, 0; s8i a6, a5, 0
    l8ui    a6, a2, WIFI_OFF_SSID_LEN; s8i a6, a5, 1
    addi    a10, a5, 2; addi a11, a2, WIFI_OFF_SSID; mov a12, a6; call8 _wmac_memcpy
    l8ui    a6, a2, WIFI_OFF_SSID_LEN
    addi    a5, a5, 2; add a5, a5, a6
    mov     a10, a5; movi a11, .Lwifi_rates_ie; movi a12, 6; call8 _wmac_memcpy
    addi    a5, a5, 6
    j       .Lbm_done

.Lbm_ies_full:
    movi    a6, 0; s8i a6, a5, 0
    l8ui    a6, a2, WIFI_OFF_SSID_LEN; s8i a6, a5, 1
    addi    a10, a5, 2; addi a11, a2, WIFI_OFF_SSID; mov a12, a6; call8 _wmac_memcpy
    l8ui    a6, a2, WIFI_OFF_SSID_LEN
    addi    a5, a5, 2; add a5, a5, a6
    mov     a10, a5; movi a11, .Lwifi_rates_ie; movi a12, 6; call8 _wmac_memcpy
    addi    a5, a5, 6
    movi    a6, WLAN_SUB_BEACON;     beq a3, a6, .Lbm_ds
    movi    a6, WLAN_SUB_PROBE_RESP; bne a3, a6, .Lbm_rsn
.Lbm_ds:
    movi    a6, 3; s8i a6, a5, 0
    movi    a6, 1; s8i a6, a5, 1
    l8ui    a6, a2, WIFI_OFF_CHANNEL; s8i a6, a5, 2
    addi    a5, a5, 3
.Lbm_rsn:
    l8ui    a6, a2, WIFI_OFF_FLAGS
    bbci    a6, 0, .Lbm_done
    mov     a10, a5; movi a11, .Lwifi_rsn_ie; movi a12, 22; call8 _wmac_memcpy
    addi    a5, a5, 22

.Lbm_done:
    sub     a2, a5, a4
    retw.n
    .size mc_wifi_build_mgmt, .-mc_wifi_build_mgmt

/* ============================================================================
 * u32 mc_wifi_build_eapol(st, msg_num, out80211)
 * ============================================================================ */
    .section .text.mc_wifi_build_eapol, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_build_eapol
    .type mc_wifi_build_eapol, @function
mc_wifi_build_eapol:
    /* sp+0..199=eth_frame, +200..255=kd_plain, +256..275=mic_tmp (+44 save) */
    entry   sp, 320
    mov     a10, sp; movi a11, 200; call8 _wmac_memzero

    l8ui    a6, a2, WIFI_OFF_MODE
    beqi    a6, WIFI_MODE_AP, .Lbe_ap
    addi    a11, a2, WIFI_OFF_BSSID
    j       .Lbe_eth
.Lbe_ap:
    addi    a11, a2, WIFI_OFF_PEER_MAC
.Lbe_eth:
    mov     a10, sp; movi a12, 6; call8 _wmac_memcpy
    addi    a10, sp, 6; addi a11, a2, WIFI_OFF_MAC; movi a12, 6; call8 _wmac_memcpy
    movi    a6, 0x88; s8i a6, sp, 12
    movi    a6, 0x8E; s8i a6, sp, 13

    addi    a5, sp, 14                      /* eapol start */
    movi    a6, EAPOL_VER_2;      s8i a6, a5, 0
    movi    a6, EAPOL_TYPE_KEY;   s8i a6, a5, 1
    movi    a6, EAPOL_KEY_DESC_RSN; s8i a6, a5, 4
    /* IEEE 802.11i: Key Length = 16 for M1/M3 (AP->STA), 0 for M2/M4/GM2 (STA->AP) */
    movi    a6, 0
    beqi    a3, 2, 1f
    beqi    a3, 4, 1f
    beqi    a3, 5, 1f
    movi    a6, 16
1:  s8i     a6, a5, 8
    addi    a10, a5, 9
    movi    a11, WIFI_OFF_REPLAY_CNT; add a11, a2, a11
    movi    a12, 8; call8 _wmac_memcpy

    movi    a6, 0                           /* kd_len */
    beqi    a3, 1, .Lbe_m1
    beqi    a3, 2, .Lbe_m2
    beqi    a3, 3, .Lbe_m3
    beqi    a3, 5, .Lbe_gm2
    movi    a7, (WPA2_M4_INFO >> 8);   s8i a7, a5, 5
    movi    a7, (WPA2_M4_INFO & 0xFF); s8i a7, a5, 6
    j       .Lbe_fin
.Lbe_gm2:
    movi    a7, (WPA2_GM2_INFO >> 8);   s8i a7, a5, 5
    movi    a7, (WPA2_GM2_INFO & 0xFF); s8i a7, a5, 6
    j       .Lbe_fin

.Lbe_m1:
    movi    a7, (WPA2_M1_INFO >> 8);   s8i a7, a5, 5
    movi    a7, (WPA2_M1_INFO & 0xFF); s8i a7, a5, 6
    addi    a10, a5, 17; movi a11, WIFI_OFF_ANONCE; add a11, a2, a11; movi a12, 32; call8 _wmac_memcpy
    j       .Lbe_fin

.Lbe_m2:
    movi    a7, (WPA2_M2_INFO >> 8);   s8i a7, a5, 5
    movi    a7, (WPA2_M2_INFO & 0xFF); s8i a7, a5, 6
    addi    a10, a5, 17; movi a11, WIFI_OFF_SNONCE; add a11, a2, a11; movi a12, 32; call8 _wmac_memcpy
    addi    a10, a5, 99; movi a11, .Lwifi_rsn_ie; movi a12, 22; call8 _wmac_memcpy
    movi    a6, 22
    j       .Lbe_fin

.Lbe_m3:
    movi    a7, (WPA2_M3_INFO >> 8);   s8i a7, a5, 5
    movi    a7, (WPA2_M3_INFO & 0xFF); s8i a7, a5, 6
    addi    a10, a5, 17; movi a11, WIFI_OFF_ANONCE; add a11, a2, a11; movi a12, 32; call8 _wmac_memcpy
    movi    a7, 200; add a7, sp, a7         /* kd_plain */
    mov     a10, a7;      movi a11, .Lwifi_rsn_ie;     movi a12, 22; call8 _wmac_memcpy
    addi    a10, a7, 22;  movi a11, .Lwifi_gtk_kde_hdr; movi a12, 8; call8 _wmac_memcpy
    addi    a10, a7, 30;  movi a11, WIFI_OFF_GTK; add a11, a2, a11; movi a12, 16; call8 _wmac_memcpy
    movi    a8, 0xDD; s8i a8, a7, 46
    movi    a8, 0;    s8i a8, a7, 47
    movi    a10, WIFI_OFF_PTK + 16; add a10, a2, a10
    mov     a11, a7
    movi    a12, 6
    addi    a13, a5, 99
    call8   mc_aes_key_wrap
    mov     a6, a10

.Lbe_fin:
    addi    a7, a6, 95
    srli    a8, a7, 8; s8i a8, a5, 2; s8i a7, a5, 3
    srli    a8, a6, 8; s8i a8, a5, 97; s8i a6, a5, 98

    beqi    a3, 1, .Lbe_wrap
    movi    a10, WIFI_OFF_PTK; add a10, a2, a10
    movi    a11, 16
    mov     a12, a5
    addi    a13, a6, 99
    movi    a14, 256; add a14, sp, a14
    call8   mc_hmac_sha1
    addi    a10, a5, 81
    movi    a11, 256; add a11, sp, a11
    movi    a12, 16
    call8   _wmac_memcpy

.Lbe_wrap:
    mov     a10, a2
    mov     a11, sp
    addi    a12, a6, (99 + 14)
    mov     a13, a4
    movi    a14, 256
    call8   mc_wifi_wrap_data
    mov     a2, a10
    retw.n
    .size mc_wifi_build_eapol, .-mc_wifi_build_eapol

/* ============================================================================
 * i32 mc_wifi_handle_rx(st, frame, len, tx_out, tx_len, eth_out, eth_len)
 *   a2=st, a3=frame, a4=len, a5=tx_out, a6=tx_len, a7=eth_out, 160(sp)=eth_len
 * ============================================================================ */
    .section .text.mc_wifi_handle_rx, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_handle_rx
    .type mc_wifi_handle_rx, @function
mc_wifi_handle_rx:
    /* sp+0..19=mic_calc, +20..35=mic_saved, +36..163=gtk_kd(128B), +164=eth_len_ptr (+56 save) */
    entry   sp, 224
    l32i    a8, sp, 224                     /* 7th arg: eth_len_out */
    s32i    a8, sp, 164

    movi    a9, 0
    s32i    a9, a6, 0
    s32i    a9, a8, 0

    movi    a9, 24
    bltu    a4, a9, .Lhr_none
    movi    a9, WIFI_OFF_RX_COUNT; add a9, a2, a9
    l32i    a8, a9, 0; addi a8, a8, 1; s32i a8, a9, 0

    l8ui    a8, a3, 0
    movi    a9, WLAN_SUB_ACTION
    bne     a8, a9, .Lhr_chk_data
    mov     a10, a3
    mov     a11, a4
    mov     a12, a7
    addi    a13, a7, 6
    movi    a14, WLAN_ESPNOW_MAX_PAYLOAD
    call8   mc_wifi_unwrap_espnow
    bltz    a10, .Lhr_none
    addi    a10, a10, 6
    l32i    a8, sp, 164
    s32i    a10, a8, 0
    movi    a2, 2
    retw.n

.Lhr_chk_data:
    movi    a9, 0x0C
    and     a9, a8, a9
    beqi    a9, WLAN_FC_TYPE_DATA, .Lhr_data
    bnei    a9, WLAN_FC_TYPE_MGMT, .Lhr_none

    l8ui    a9, a2, WIFI_OFF_MODE
    beqi    a9, WIFI_MODE_AP, .Lhr_ap_mgmt

    l8ui    a9, a2, WIFI_OFF_STATE
    beqi    a9, WIFI_ST_SCAN,      .Lhr_sta_scan
    /* Handle AP DEAUTH (0xC0) or DISASSOC (0xA0) in ANY post-scan state (incl. EAPOL_M1/M3!) */
    movi    a10, 0xC0; beq a8, a10, .Lhr_deauth
    movi    a10, 0xA0; beq a8, a10, .Lhr_deauth
    beqi    a9, WIFI_ST_AUTH,      .Lhr_sta_auth
    beqi    a9, WIFI_ST_ASSOC,     .Lhr_sta_assoc
    j       .Lhr_none

.Lhr_sta_conn_mgmt:
    /* Handle AP DEAUTH (0xC0) or DISASSOC (0xA0) addressed to our STA MAC -> auto re-auth! */
    movi    a9, 0xC0; beq a8, a9, .Lhr_deauth
    movi    a9, 0xA0; bne a8, a9, .Lhr_none
.Lhr_deauth:
    movi    a9, 26; bltu a4, a9, .Lhr_none
    addi    a10, a3, 4;  addi a11, a2, WIFI_OFF_MAC;   movi a12, 6; call8 _wmac_memcmp
    bnez    a10, .Lhr_none
    addi    a10, a3, 16; addi a11, a2, WIFI_OFF_BSSID; movi a12, 6; call8 _wmac_memcmp
    bnez    a10, .Lhr_none
    l8ui    a8, a2, WIFI_OFF_FLAGS
    movi    a9, ~WIFI_FLG_PTK_VALID; and a8, a8, a9
    s8i     a8, a2, WIFI_OFF_FLAGS
    movi    a8, WIFI_ST_AUTH; s8i a8, a2, WIFI_OFF_STATE
    mov     a10, a2; movi a11, WLAN_SUB_AUTH; mov a12, a5; call8 mc_wifi_build_mgmt
    s32i    a10, a6, 0
    movi    a2, 3
    retw.n

.Lhr_sta_scan:
    movi    a9, WLAN_SUB_BEACON;     beq a8, a9, .Lhr_sc_ie
    movi    a9, WLAN_SUB_PROBE_RESP; bne a8, a9, .Lhr_none
.Lhr_sc_ie:
    movi    a9, 38; bltu a4, a9, .Lhr_none
    l8ui    a9, a3, 36; bnez a9, .Lhr_none
    l8ui    a8, a3, 37
    l8ui    a9, a2, WIFI_OFF_SSID_LEN
    bne     a8, a9, .Lhr_none
    addi    a9, a8, 38; bltu a4, a9, .Lhr_none
    addi    a10, a3, 38; addi a11, a2, WIFI_OFF_SSID; mov a12, a8; call8 _wmac_memcmp
    bnez    a10, .Lhr_none
    /* Walk Beacon/ProbeResp IEs (starting at +36) to extract DS Parameter Set (tag=3, len=1 -> AP channel) */
    movi    a9, 36
.Lhr_ie_ch:
    addi    a10, a9, 2
    bltu    a4, a10, .Lhr_ie_done
    add     a10, a3, a9
    l8ui    a11, a10, 0                     /* IE tag */
    l8ui    a12, a10, 1                     /* IE len */
    addi    a13, a9, 2
    add     a13, a13, a12
    bltu    a4, a13, .Lhr_ie_done
    bnei    a11, 3, .Lhr_ie_nx
    bnei    a12, 1, .Lhr_ie_nx
    l8ui    a11, a10, 2
    beqz    a11, .Lhr_ie_nx
    movi    a12, 14
    bgeu    a11, a12, .Lhr_ie_nx
    s8i     a11, a2, WIFI_OFF_CHANNEL
    j       .Lhr_ie_done
.Lhr_ie_nx:
    mov     a9, a13
    j       .Lhr_ie_ch
.Lhr_ie_done:
    addi    a10, a2, WIFI_OFF_BSSID; addi a11, a3, 16; movi a12, 6; call8 _wmac_memcpy
    movi    a8, WIFI_ST_AUTH; s8i a8, a2, WIFI_OFF_STATE
    mov     a10, a2; movi a11, WLAN_SUB_AUTH; mov a12, a5; call8 mc_wifi_build_mgmt
    s32i    a10, a6, 0
    movi    a2, 3
    retw.n

.Lhr_sta_auth:
    movi    a9, WLAN_SUB_AUTH; bne a8, a9, .Lhr_none
    movi    a9, 30; bltu a4, a9, .Lhr_none
    addi    a10, a3, 4; addi a11, a2, WIFI_OFF_MAC; movi a12, 6; call8 _wmac_memcmp
    bnez    a10, .Lhr_none
    l16ui   a9, a3, 28; bnez a9, .Lhr_none
    movi    a8, WIFI_ST_ASSOC; s8i a8, a2, WIFI_OFF_STATE
    mov     a10, a2; movi a11, WLAN_SUB_ASSOC_REQ; mov a12, a5; call8 mc_wifi_build_mgmt
    s32i    a10, a6, 0
    movi    a2, 3
    retw.n

.Lhr_sta_assoc:
    movi    a9, WLAN_SUB_ASSOC_RESP; bne a8, a9, .Lhr_none
    movi    a9, 30; bltu a4, a9, .Lhr_none
    addi    a10, a3, 4; addi a11, a2, WIFI_OFF_MAC; movi a12, 6; call8 _wmac_memcmp
    bnez    a10, .Lhr_none
    l16ui   a9, a3, 26; bnez a9, .Lhr_none
    l16ui   a9, a3, 28; extui a9, a9, 0, 14; s16i a9, a2, WIFI_OFF_AID
    l8ui    a9, a2, WIFI_OFF_FLAGS
    bbsi    a9, 0, .Lhr_wm1
    movi    a8, WIFI_ST_CONNECTED; s8i a8, a2, WIFI_OFF_STATE
    movi    a2, 3; retw.n
.Lhr_wm1:
    movi    a8, WIFI_ST_EAPOL_M1; s8i a8, a2, WIFI_OFF_STATE
    movi    a2, 3; retw.n

.Lhr_ap_mgmt:
    movi    a9, WLAN_SUB_PROBE_REQ; beq a8, a9, .Lhr_ap_prb
    movi    a9, WLAN_SUB_AUTH;      beq a8, a9, .Lhr_ap_auth
    movi    a9, WLAN_SUB_ASSOC_REQ; beq a8, a9, .Lhr_ap_asc
    j       .Lhr_none

.Lhr_ap_prb:
    addi    a10, a2, WIFI_OFF_PEER_MAC; addi a11, a3, 10; movi a12, 6; call8 _wmac_memcpy
    mov     a10, a2; movi a11, WLAN_SUB_PROBE_RESP; mov a12, a5; call8 mc_wifi_build_mgmt
    s32i    a10, a6, 0; movi a2, 3; retw.n

.Lhr_ap_auth:
    addi    a10, a2, WIFI_OFF_PEER_MAC; addi a11, a3, 10; movi a12, 6; call8 _wmac_memcpy
    mov     a10, a2; movi a11, WLAN_SUB_AUTH; mov a12, a5; call8 mc_wifi_build_mgmt
    s32i    a10, a6, 0; movi a2, 3; retw.n

.Lhr_ap_asc:
    addi    a10, a2, WIFI_OFF_PEER_MAC; addi a11, a3, 10; movi a12, 6; call8 _wmac_memcpy
    l8ui    a8, a2, WIFI_OFF_FLAGS
    movi    a9, WIFI_FLG_AP_CLI_ASSOC; or a8, a8, a9
    movi    a9, ~(WIFI_FLG_PTK_VALID | WIFI_FLG_AP_CLI_AUTH); and a8, a8, a9
    s8i     a8, a2, WIFI_OFF_FLAGS
    movi    a10, WIFI_OFF_REPLAY_CNT; add a10, a2, a10; movi a11, 8; call8 _wmac_memzero
    movi    a8, 1; movi a9, WIFI_OFF_REPLAY_CNT + 7; add a9, a2, a9; s8i a8, a9, 0
    mov     a10, a2; movi a11, WLAN_SUB_ASSOC_RESP; mov a12, a5; call8 mc_wifi_build_mgmt
    s32i    a10, a6, 0; movi a2, 3; retw.n

.Lhr_data:
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a7
    movi    a14, 1520
    call8   mc_wifi_unwrap_data
    bltz    a10, .Lhr_none
    mov     a4, a10                         /* a4 = eth_len */

    l8ui    a8, a7, 12
    l8ui    a9, a7, 13
    slli    a8, a8, 8
    or      a8, a8, a9
    movi    a9, ETHERTYPE_EAPOL
    beq     a8, a9, .Lhr_eapol

    l32i    a8, sp, 164
    s32i    a4, a8, 0
    movi    a2, 1
    retw.n

.Lhr_eapol:
    movi    a9, 113                         /* 14 + 99 */
    bltu    a4, a9, .Lhr_none
    /* Ignore EAPOL frames addressed to other STAs on the same AP! */
    mov     a10, a7; addi a11, a2, WIFI_OFF_MAC; movi a12, 6; call8 _wmac_memcmp
    bnez    a10, .Lhr_none
    addi    a3, a7, 14                      /* a3 = eapol ptr */
    addi    a4, a4, -14                     /* a4 = eapol len */
    l8ui    a8, a3, 5
    l8ui    a9, a3, 6
    slli    a8, a8, 8
    or      a8, a8, a9                      /* a8 = key_info */

    l8ui    a9, a2, WIFI_OFF_MODE
    beqi    a9, WIFI_MODE_AP, .Lhr_ap_eapol

    s32i    a8, sp, 168                     /* preserve key_info across calls */
    bbsi    a8, 8, .Lhr_sta_m3              /* bit8 = WPA2_KEY_INFO_MIC */

    /* STA M1: if already connected (PTK_VALID set -> AP PTK rekey), cleanly re-auth */
    l8ui    a9, a2, WIFI_OFF_FLAGS
    bbci    a9, 1, 1f
    movi    a10, ~WIFI_FLG_PTK_VALID; and a9, a9, a10
    s8i     a9, a2, WIFI_OFF_FLAGS
    movi    a8, WIFI_ST_AUTH; s8i a8, a2, WIFI_OFF_STATE
    mov     a10, a2; movi a11, WLAN_SUB_AUTH; mov a12, a5; call8 mc_wifi_build_mgmt
    s32i    a10, a6, 0; movi a2, 3; retw.n
1:  movi    a10, WIFI_OFF_REPLAY_CNT; add a10, a2, a10; addi a11, a3, 9;  movi a12, 8;  call8 _wmac_memcpy
    movi    a10, WIFI_OFF_ANONCE;     add a10, a2, a10; addi a11, a3, 17; movi a12, 32; call8 _wmac_memcpy
    mov     a10, a2; call8 mc_wifi_derive_ptk
    movi    a8, WIFI_ST_EAPOL_M3; s8i a8, a2, WIFI_OFF_STATE
    mov     a10, a2; movi a11, 2; mov a12, a5; call8 mc_wifi_build_eapol
    s32i    a10, a6, 0; movi a2, 3; retw.n

.Lhr_sta_m3:
    addi    a10, sp, 20; addi a11, a3, 81; movi a12, 16; call8 _wmac_memcpy
    addi    a10, a3, 81; movi a11, 16; call8 _wmac_memzero
    movi    a10, WIFI_OFF_PTK; add a10, a2, a10
    movi    a11, 16; mov a12, a3; mov a13, a4; mov a14, sp; call8 mc_hmac_sha1
    mov     a10, sp; addi a11, sp, 20; movi a12, 16; call8 _wmac_memcmp
    bnez    a10, .Lhr_none

    movi    a10, WIFI_OFF_REPLAY_CNT; add a10, a2, a10; addi a11, a3, 9; movi a12, 8; call8 _wmac_memcpy

    l8ui    a8, a3, 97
    l8ui    a9, a3, 98
    slli    a8, a8, 8
    or      a8, a8, a9
    bltui   a8, 16, .Lhr_m3_tx4
    movi    a9, 136; bltu a9, a8, .Lhr_m3_tx4
    addi    a12, a8, -8; srli a12, a12, 3
    movi    a10, WIFI_OFF_PTK + 16; add a10, a2, a10
    addi    a11, a3, 99
    addi    a13, sp, 36
    call8   mc_aes_key_unwrap
    beqz    a10, .Lhr_m3_tx4

    movi    a3, 0                           /* reuse a3 as scan offset */
.Lhr_gtk_sc:
    movi    a8, 112; bgeu a3, a8, .Lhr_m3_tx4
    addi    a4, sp, 36; add a4, a4, a3
    l8ui    a8, a4, 0
    l8ui    a9, a4, 1
    movi    a10, 0xDD; bne a8, a10, .Lhr_gtk_nx
    movi    a10, 22;   bltu a9, a10, .Lhr_gtk_nx
    l8ui    a10, a4, 2; bnez a10, .Lhr_gtk_nx
    l8ui    a10, a4, 3; movi a11, 0x0F; bne a10, a11, .Lhr_gtk_nx
    l8ui    a10, a4, 4; movi a11, 0xAC; bne a10, a11, .Lhr_gtk_nx
    l8ui    a10, a4, 5; bnei a10, 0x01, .Lhr_gtk_nx
    movi    a10, WIFI_OFF_GTK; add a10, a2, a10; addi a11, a4, 8; movi a12, 16; call8 _wmac_memcpy
    l8ui    a8, a2, WIFI_OFF_FLAGS; movi a9, WIFI_FLG_GTK_VALID; or a8, a8, a9; s8i a8, a2, WIFI_OFF_FLAGS
    j       .Lhr_m3_tx4
.Lhr_gtk_nx:
    addi    a3, a3, 2
    add     a3, a3, a9
    j       .Lhr_gtk_sc

.Lhr_m3_tx4:
    /* Pairwise=1 -> 4-way M4 (msg 4); Pairwise=0 -> Group Key M2 (msg 5, GTK rekey!) */
    l32i    a8, sp, 168
    movi    a11, 4
    bbsi    a8, 3, 1f
    movi    a11, 5
1:  mov     a10, a2; mov a12, a5; call8 mc_wifi_build_eapol
    s32i    a10, a6, 0
    l8ui    a8, a2, WIFI_OFF_FLAGS; movi a9, WIFI_FLG_PTK_VALID; or a8, a8, a9; s8i a8, a2, WIFI_OFF_FLAGS
    movi    a8, WIFI_ST_CONNECTED; s8i a8, a2, WIFI_OFF_STATE
    movi    a2, 3; retw.n

.Lhr_ap_eapol:
    bbsi    a8, 9, .Lhr_ap_m4               /* bit9 = WPA2_KEY_INFO_SECURE */

    /* AP M2 */
    movi    a10, WIFI_OFF_SNONCE; add a10, a2, a10; addi a11, a3, 17; movi a12, 32; call8 _wmac_memcpy
    mov     a10, a2; call8 mc_wifi_derive_ptk
    addi    a10, sp, 20; addi a11, a3, 81; movi a12, 16; call8 _wmac_memcpy
    addi    a10, a3, 81; movi a11, 16; call8 _wmac_memzero
    movi    a10, WIFI_OFF_PTK; add a10, a2, a10
    movi    a11, 16; mov a12, a3; mov a13, a4; mov a14, sp; call8 mc_hmac_sha1
    mov     a10, sp; addi a11, sp, 20; movi a12, 16; call8 _wmac_memcmp
    bnez    a10, .Lhr_none

    movi    a9, WIFI_OFF_REPLAY_CNT + 7; add a9, a2, a9
    l8ui    a8, a9, 0; addi a8, a8, 1; s8i a8, a9, 0
    mov     a10, a2; movi a11, 3; mov a12, a5; call8 mc_wifi_build_eapol
    s32i    a10, a6, 0; movi a2, 3; retw.n

.Lhr_ap_m4:
    addi    a10, sp, 20; addi a11, a3, 81; movi a12, 16; call8 _wmac_memcpy
    addi    a10, a3, 81; movi a11, 16; call8 _wmac_memzero
    movi    a10, WIFI_OFF_PTK; add a10, a2, a10
    movi    a11, 16; mov a12, a3; mov a13, a4; mov a14, sp; call8 mc_hmac_sha1
    mov     a10, sp; addi a11, sp, 20; movi a12, 16; call8 _wmac_memcmp
    bnez    a10, .Lhr_none
    l8ui    a8, a2, WIFI_OFF_FLAGS
    movi    a9, (WIFI_FLG_PTK_VALID | WIFI_FLG_GTK_VALID | WIFI_FLG_AP_CLI_AUTH)
    or      a8, a8, a9
    s8i     a8, a2, WIFI_OFF_FLAGS
    movi    a2, 3; retw.n

.Lhr_none:
    movi    a2, 0
    retw.n
    .size mc_wifi_handle_rx, .-mc_wifi_handle_rx
