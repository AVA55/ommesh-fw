/* ============================================================================
 * MeshCore Pure Assembly (ARM Thumb-2 Cortex-M4, AAPCS)
 * Lightweight 802.11 MAC + WPA2-PSK (STA & AP) + ESP-NOW (~2.8 KB)
 * ============================================================================ */
    .syntax unified
    .thumb
#include "wifi_consts.inc"

    .section .rodata.wifi_mac, "a", %progbits
    .balign 4
.Lwifi_rsn_ie:
    .byte 0x30, 0x14
    .byte 0x01, 0x00
    .byte 0x00, 0x0F, 0xAC, 0x04
    .byte 0x01, 0x00, 0x00, 0x0F, 0xAC, 0x04
    .byte 0x01, 0x00, 0x00, 0x0F, 0xAC, 0x02
    .byte 0x00, 0x00

.Lwifi_rates_ie:
    .byte 0x01, 0x08
    .byte 0x82, 0x84, 0x8B, 0x96, 0x0C, 0x12, 0x18, 0x24

.Lwifi_llc_hdr:
    .byte 0xAA, 0xAA, 0x03, 0x00, 0x00, 0x00

.Lwifi_bcast:
    .byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF

.Lwifi_gtk_kde_hdr:
    .byte 0xDD, 0x16, 0x00, 0x0F, 0xAC, 0x01, 0x01, 0x00

    .section .text._wmac_util, "ax", %progbits
    .thumb_func
    .type _wmac_memcpy, %function
_wmac_memcpy:
    cbz     r2, .Lwmc_d
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    b       _wmac_memcpy
.Lwmc_d:
    bx      lr

    .thumb_func
    .type _wmac_memzero, %function
_wmac_memzero:
    movs    r2, #0
.Lwmz_l:
    cbz     r1, .Lwmz_d
    strb    r2, [r0], #1
    subs    r1, r1, #1
    b       .Lwmz_l
.Lwmz_d:
    bx      lr

    .thumb_func
    .type _wmac_memcmp, %function
_wmac_memcmp:
    cbz     r2, .Lwmp_eq
    ldrb    r3, [r0], #1
    ldrb    r12, [r1], #1
    subs    r3, r3, r12
    bne     .Lwmp_ne
    subs    r2, r2, #1
    b       _wmac_memcmp
.Lwmp_ne:
    mov     r0, r3
    bx      lr
.Lwmp_eq:
    movs    r0, #0
    bx      lr

    .thumb_func
    .type _wmac_next_seq, %function
_wmac_next_seq:
    ldrh    r2, [r0, #WIFI_OFF_SEQ]
    lsls    r3, r2, #4
    strb    r3, [r1, #22]
    lsrs    r3, r3, #8
    strb    r3, [r1, #23]
    adds    r2, r2, #1
    bfc     r2, #12, #20
    strh    r2, [r0, #WIFI_OFF_SEQ]
    bx      lr

/* ============================================================================
 * void mc_wifi_init(st, mac6, mode, ssid, ssid_len, pwd, pwd_len)
 *   r0..r3, [sp+0]=ssid_len, [sp+4]=pwd, [sp+8]=pwd_len
 * ============================================================================ */
    .section .text.mc_wifi_init, "ax", %progbits
    .global mc_wifi_init
    .thumb_func
    .type mc_wifi_init, %function
mc_wifi_init:
    push    {r4-r10, lr}                    /* 32B -> ssid_len=+32, pwd=+36, pwd_len=+40 */
    ldr     r8, [sp, #32]                   /* ssid_len */
    ldr     r9, [sp, #36]                   /* pwd */
    ldr     r10, [sp, #40]                  /* pwd_len */
    sub     sp, sp, #16                     /* 8B-aligned arg scratch */
    mov     r4, r0                          /* st */
    mov     r5, r1                          /* mac6 */
    mov     r6, r2                          /* mode */
    mov     r7, r3                          /* ssid */

    mov     r0, r4
    mov     r1, #WIFI_STATE_SIZE
    bl      _wmac_memzero

    strb    r6, [r4, #WIFI_OFF_MODE]
    add     r0, r4, #WIFI_OFF_MAC
    mov     r1, r5
    movs    r2, #6
    bl      _wmac_memcpy

    cmp     r8, #32
    it      hi
    movhi   r8, #32
    strb    r8, [r4, #WIFI_OFF_SSID_LEN]
    cmp     r8, #0
    beq     .Lwi_pwd
    add     r0, r4, #WIFI_OFF_SSID
    mov     r1, r7
    mov     r2, r8
    bl      _wmac_memcpy

.Lwi_pwd:
    cmp     r10, #63
    it      hi
    movhi   r10, #63
    strb    r10, [r4, #WIFI_OFF_PWD_LEN]
    cmp     r10, #0
    beq     .Lwi_seed0
    add     r0, r4, #WIFI_OFF_PWD
    mov     r1, r9
    mov     r2, r10
    bl      _wmac_memcpy

    cmp     r10, #8
    blo     .Lwi_seed0
    movs    r0, #WIFI_FLG_WPA2
    strb    r0, [r4, #WIFI_OFF_FLAGS]
    mov     r0, #4096
    str     r0, [sp, #0]
    add     r0, r4, #WIFI_OFF_PMK
    str     r0, [sp, #4]
    add     r0, r4, #WIFI_OFF_PWD
    mov     r1, r10
    add     r2, r4, #WIFI_OFF_SSID
    mov     r3, r8
    bl      mc_pbkdf2_sha1

.Lwi_seed0:
    movs    r0, #0
    ldrb    r1, [r4, #(WIFI_OFF_MAC + 5)]
    add     r2, r4, #WIFI_OFF_ANONCE
    add     r3, r4, #WIFI_OFF_GTK
.Lwi_seed:
    add     r5, r0, #0x37
    eor     r5, r5, r1
    strb    r5, [r2, r0]
    eor     r5, r5, #0x5A
    add     r7, r2, #32
    strb    r5, [r7, r0]
    cmp     r0, #16
    bhs     .Lwi_sn
    eor     r5, r5, #0xA3
    strb    r5, [r3, r0]
.Lwi_sn:
    adds    r0, r0, #1
    cmp     r0, #32
    blo     .Lwi_seed

    movs    r0, #1
    strb    r0, [r4, #WIFI_OFF_GTK_IDX]

    cmp     r6, #WIFI_MODE_STA
    beq     .Lwi_sta
    cmp     r6, #WIFI_MODE_AP
    beq     .Lwi_ap
    movs    r0, #1
    strb    r0, [r4, #WIFI_OFF_CHANNEL]
    b       .Lwi_done

.Lwi_sta:
    movs    r0, #WIFI_ST_SCAN
    strb    r0, [r4, #WIFI_OFF_STATE]
    movs    r0, #1
    strb    r0, [r4, #WIFI_OFF_CHANNEL]
    strb    r0, [r4, #WIFI_OFF_SCAN_CH]
    b       .Lwi_done

.Lwi_ap:
    movs    r0, #WIFI_ST_AP_READY
    strb    r0, [r4, #WIFI_OFF_STATE]
    movs    r0, #6
    strb    r0, [r4, #WIFI_OFF_CHANNEL]
    add     r0, r4, #WIFI_OFF_BSSID
    add     r1, r4, #WIFI_OFF_MAC
    movs    r2, #6
    bl      _wmac_memcpy

.Lwi_done:
    add     sp, sp, #16
    pop     {r4-r10, pc}
    .size mc_wifi_init, .-mc_wifi_init

/* ============================================================================
 * void mc_wifi_derive_ptk(WifiMacState *st)
 * ============================================================================ */
    .section .text.mc_wifi_derive_ptk, "ax", %progbits
    .global mc_wifi_derive_ptk
    .thumb_func
    .type mc_wifi_derive_ptk, %function
mc_wifi_derive_ptk:
    push    {r4-r6, lr}
    sub     sp, sp, #88                     /* sp+0..7=arg, sp+8..83=data76 */
    mov     r4, r0

    add     r5, r4, #WIFI_OFF_BSSID
    ldrb    r0, [r4, #WIFI_OFF_MODE]
    cmp     r0, #WIFI_MODE_AP
    ite     eq
    addeq   r6, r4, #WIFI_OFF_PEER_MAC
    addne   r6, r4, #WIFI_OFF_MAC

    mov     r0, r5
    mov     r1, r6
    movs    r2, #6
    bl      _wmac_memcmp
    cmp     r0, #0
    ble     .Ldp_mok
    mov     r0, r5; mov r5, r6; mov r6, r0
.Ldp_mok:
    add     r0, sp, #8;  mov r1, r5; movs r2, #6; bl _wmac_memcpy
    add     r0, sp, #14; mov r1, r6; movs r2, #6; bl _wmac_memcpy

    add     r5, r4, #WIFI_OFF_ANONCE
    add     r6, r4, #WIFI_OFF_SNONCE
    mov     r0, r5
    mov     r1, r6
    movs    r2, #32
    bl      _wmac_memcmp
    cmp     r0, #0
    ble     .Ldp_nok
    mov     r0, r5; mov r5, r6; mov r6, r0
.Ldp_nok:
    add     r0, sp, #20; mov r1, r5; movs r2, #32; bl _wmac_memcpy
    add     r0, sp, #52; mov r1, r6; movs r2, #32; bl _wmac_memcpy

    movs    r0, #48
    str     r0, [sp, #0]
    add     r0, r4, #WIFI_OFF_PMK
    add     r1, sp, #8
    movs    r2, #76
    add     r3, r4, #WIFI_OFF_PTK
    bl      mc_wpa2_prf512

    add     sp, sp, #88
    pop     {r4-r6, pc}
    .size mc_wifi_derive_ptk, .-mc_wifi_derive_ptk

/* ============================================================================
 * u32 mc_wifi_wrap_espnow(dst6, src6, payload, len, out80211)
 * ============================================================================ */
    .section .text.mc_wifi_wrap_espnow, "ax", %progbits
    .global mc_wifi_wrap_espnow
    .thumb_func
    .type mc_wifi_wrap_espnow, %function
mc_wifi_wrap_espnow:
    push    {r4-r8, lr}                     /* 24B -> out80211 at sp+24 */
    ldr     r8, [sp, #24]
    mov     r4, r0                          /* dst6 */
    mov     r5, r1                          /* src6 */
    mov     r6, r2                          /* payload */
    mov     r7, r3                          /* len */

    cmp     r7, #WLAN_ESPNOW_MAX_PAYLOAD
    it      hi
    movhi   r7, #WLAN_ESPNOW_MAX_PAYLOAD

    movs    r0, #WLAN_SUB_ACTION; strb r0, [r8, #0]
    movs    r0, #0
    strb    r0, [r8, #1]; strb r0, [r8, #2]; strb r0, [r8, #3]
    add     r0, r8, #4;  mov r1, r4; movs r2, #6; bl _wmac_memcpy
    add     r0, r8, #10; mov r1, r5; movs r2, #6; bl _wmac_memcpy
    add     r0, r8, #16; ldr r1, =.Lwifi_bcast; movs r2, #6; bl _wmac_memcpy
    movs    r0, #0; strb r0, [r8, #22]; strb r0, [r8, #23]

    movs    r0, #WLAN_ESPNOW_CAT;  strb r0, [r8, #24]
    movs    r0, #WLAN_ESPNOW_OUI0; strb r0, [r8, #25]
    movs    r0, #WLAN_ESPNOW_OUI1; strb r0, [r8, #26]
    movs    r0, #WLAN_ESPNOW_OUI2; strb r0, [r8, #27]
    movs    r0, #0x4D; strb r0, [r8, #28]
    movs    r0, #0x43; strb r0, [r8, #29]
    strb    r7, [r8, #30]
    movs    r0, #0x01; strb r0, [r8, #31]
    movs    r0, #0xDD; strb r0, [r8, #32]
    adds    r0, r7, #5; strb r0, [r8, #33]
    movs    r0, #WLAN_ESPNOW_OUI0; strb r0, [r8, #34]
    movs    r0, #WLAN_ESPNOW_OUI1; strb r0, [r8, #35]
    movs    r0, #WLAN_ESPNOW_OUI2; strb r0, [r8, #36]
    movs    r0, #WLAN_ESPNOW_TYPE; strb r0, [r8, #37]
    movs    r0, #0x01; strb r0, [r8, #38]

    add     r0, r8, #39
    mov     r1, r6
    mov     r2, r7
    bl      _wmac_memcpy

    adds    r0, r7, #39
    pop     {r4-r8, pc}
    .size mc_wifi_wrap_espnow, .-mc_wifi_wrap_espnow

/* ============================================================================
 * i32 mc_wifi_unwrap_espnow(frame80211, len, out_src6, out_pay, cap)
 * ============================================================================ */
    .section .text.mc_wifi_unwrap_espnow, "ax", %progbits
    .global mc_wifi_unwrap_espnow
    .thumb_func
    .type mc_wifi_unwrap_espnow, %function
mc_wifi_unwrap_espnow:
    push    {r4-r8, lr}                     /* 24B -> cap at sp+24 */
    ldr     r8, [sp, #24]
    cmp     r1, #39
    blo     .Lue_fail
    ldrb    r4, [r0, #0];  cmp r4, #WLAN_SUB_ACTION;  bne .Lue_fail
    ldrb    r4, [r0, #24]; cmp r4, #WLAN_ESPNOW_CAT;  bne .Lue_fail
    ldrb    r4, [r0, #25]; cmp r4, #WLAN_ESPNOW_OUI0; bne .Lue_fail
    ldrb    r4, [r0, #26]; cmp r4, #WLAN_ESPNOW_OUI1; bne .Lue_fail
    ldrb    r4, [r0, #27]; cmp r4, #WLAN_ESPNOW_OUI2; bne .Lue_fail
    ldrb    r4, [r0, #32]; cmp r4, #0xDD;             bne .Lue_fail
    ldrb    r4, [r0, #34]; cmp r4, #WLAN_ESPNOW_OUI0; bne .Lue_fail
    ldrb    r4, [r0, #35]; cmp r4, #WLAN_ESPNOW_OUI1; bne .Lue_fail
    ldrb    r4, [r0, #36]; cmp r4, #WLAN_ESPNOW_OUI2; bne .Lue_fail
    ldrb    r4, [r0, #37]; cmp r4, #WLAN_ESPNOW_TYPE; bne .Lue_fail

    ldrb    r4, [r0, #33]
    cmp     r4, #5
    blo     .Lue_fail
    subs    r7, r4, #5                      /* plen */
    adds    r4, r7, #39
    cmp     r1, r4
    blo     .Lue_fail
    cmp     r8, r7
    blo     .Lue_fail

    mov     r4, r0
    mov     r5, r2
    mov     r6, r3
    cbz     r5, .Lue_cp
    mov     r0, r5; add r1, r4, #10; movs r2, #6; bl _wmac_memcpy
.Lue_cp:
    mov     r0, r6; add r1, r4, #39; mov r2, r7; bl _wmac_memcpy
    mov     r0, r7
    pop     {r4-r8, pc}
.Lue_fail:
    mov     r0, #-1
    pop     {r4-r8, pc}
    .size mc_wifi_unwrap_espnow, .-mc_wifi_unwrap_espnow

/* ============================================================================
 * u32 mc_wifi_wrap_data(st, eth, eth_len, out80211, cap)
 * ============================================================================ */
    .section .text.mc_wifi_wrap_data, "ax", %progbits
    .global mc_wifi_wrap_data
    .thumb_func
    .type mc_wifi_wrap_data, %function
mc_wifi_wrap_data:
    push    {r4-r9, lr}                     /* 28B -> cap at sp+28 */
    ldr     r8, [sp, #28]                   /* cap */
    sub     sp, sp, #1552                   /* +0..15=args, +16..1551=llc_pt */
    mov     r4, r0                          /* st */
    mov     r5, r1                          /* eth */
    mov     r6, r2                          /* eth_len */
    mov     r7, r3                          /* out80211 */

    cmp     r6, #ETH_HDR_LEN
    blo     .Lwd_zero
    subs    r9, r6, #ETH_HDR_LEN            /* pay_len */
    cmp     r9, #1520
    bhi     .Lwd_zero

    movs    r0, #WLAN_FC_TYPE_DATA; strb r0, [r7, #0]
    movs    r0, #0; strb r0, [r7, #2]; strb r0, [r7, #3]

    ldrb    r0, [r4, #WIFI_OFF_MODE]
    cmp     r0, #WIFI_MODE_AP
    beq     .Lwd_ap
    movs    r0, #WLAN_FC1_TODS; strb r0, [r7, #1]
    add     r0, r7, #4;  add r1, r4, #WIFI_OFF_BSSID; movs r2, #6; bl _wmac_memcpy
    add     r0, r7, #10; add r1, r4, #WIFI_OFF_MAC;   movs r2, #6; bl _wmac_memcpy
    add     r0, r7, #16; mov r1, r5;                  movs r2, #6; bl _wmac_memcpy
    b       .Lwd_seq
.Lwd_ap:
    movs    r0, #WLAN_FC1_FROMDS; strb r0, [r7, #1]
    add     r0, r7, #4;  mov r1, r5;                  movs r2, #6; bl _wmac_memcpy
    add     r0, r7, #10; add r1, r4, #WIFI_OFF_MAC;   movs r2, #6; bl _wmac_memcpy
    add     r0, r7, #16; add r1, r5, #6;              movs r2, #6; bl _wmac_memcpy

.Lwd_seq:
    mov     r0, r4; mov r1, r7; bl _wmac_next_seq

    ldrb    r0, [r4, #WIFI_OFF_FLAGS]
    tst     r0, #WIFI_FLG_PTK_VALID
    beq     .Lwd_plain
    ldrb    r0, [r5, #12]
    ldrb    r1, [r5, #13]
    orr     r0, r1, r0, lsl #8
    ldr     r1, =ETHERTYPE_EAPOL
    cmp     r0, r1
    beq     .Lwd_plain

    add     r0, r9, #48
    cmp     r8, r0
    blo     .Lwd_zero

    ldrb    r0, [r7, #1]
    orr     r0, r0, #WLAN_FC1_PROTECTED
    strb    r0, [r7, #1]

    add     r0, sp, #16; ldr r1, =.Lwifi_llc_hdr; movs r2, #6; bl _wmac_memcpy
    ldrb    r0, [r5, #12]; strb r0, [sp, #22]
    ldrb    r0, [r5, #13]; strb r0, [sp, #23]
    add     r0, sp, #24; add r1, r5, #ETH_HDR_LEN; mov r2, r9; bl _wmac_memcpy

    ldr     r0, [r4, #WIFI_OFF_TX_PN]
    adds    r0, r0, #1
    str     r0, [r4, #WIFI_OFF_TX_PN]
    bne     .Lwd_pn_ok
    ldr     r1, [r4, #(WIFI_OFF_TX_PN + 4)]
    adds    r1, r1, #1
    str     r1, [r4, #(WIFI_OFF_TX_PN + 4)]
.Lwd_pn_ok:
    add     r0, r9, #8
    str     r0, [sp, #0]
    add     r0, r7, #24
    str     r0, [sp, #4]
    add     r0, r4, #(WIFI_OFF_PTK + 32)
    mov     r1, r7
    add     r2, r4, #WIFI_OFF_TX_PN
    add     r3, sp, #16
    bl      mc_ccmp_encrypt
    adds    r0, r0, #24
    b       .Lwd_ret

.Lwd_plain:
    add     r0, r9, #32
    cmp     r8, r0
    blo     .Lwd_zero
    add     r0, r7, #24; ldr r1, =.Lwifi_llc_hdr; movs r2, #6; bl _wmac_memcpy
    ldrb    r0, [r5, #12]; strb r0, [r7, #30]
    ldrb    r0, [r5, #13]; strb r0, [r7, #31]
    add     r0, r7, #32; add r1, r5, #ETH_HDR_LEN; mov r2, r9; bl _wmac_memcpy
    add     r0, r9, #32
    b       .Lwd_ret

.Lwd_zero:
    movs    r0, #0
.Lwd_ret:
    add     sp, sp, #1552
    pop     {r4-r9, pc}
    .size mc_wifi_wrap_data, .-mc_wifi_wrap_data

/* ============================================================================
 * i32 mc_wifi_unwrap_data(st, frame80211, len, out_eth, cap)
 * ============================================================================ */
    .section .text.mc_wifi_unwrap_data, "ax", %progbits
    .global mc_wifi_unwrap_data
    .thumb_func
    .type mc_wifi_unwrap_data, %function
mc_wifi_unwrap_data:
    push    {r4-r10, lr}                    /* 32B -> cap at sp+32 */
    ldr     r8, [sp, #32]                   /* cap */
    sub     sp, sp, #1552                   /* +0..7=arg, +8..1547=dec_buf */
    mov     r4, r0                          /* st */
    mov     r5, r1                          /* frame */
    mov     r6, r2                          /* len */
    mov     r7, r3                          /* out_eth */

    cmp     r6, #32
    blo     .Lud_fail
    ldrb    r0, [r5, #0]
    and     r1, r0, #0x0C
    cmp     r1, #WLAN_FC_TYPE_DATA
    bne     .Lud_fail

    movs    r9, #24
    tst     r0, #0x80
    it      ne
    movne   r9, #26
    cmp     r6, r9
    blo     .Lud_fail
    sub     r10, r6, r9                     /* body_len */

    ldrb    r0, [r5, #1]
    tst     r0, #WLAN_FC1_FROMDS
    bne     .Lud_fromds
    mov     r0, r7;      add r1, r5, #16; movs r2, #6; bl _wmac_memcpy
    add     r0, r7, #6;  add r1, r5, #10; movs r2, #6; bl _wmac_memcpy
    b       .Lud_prot
.Lud_fromds:
    mov     r0, r7;      add r1, r5, #4;  movs r2, #6; bl _wmac_memcpy
    add     r0, r7, #6;  add r1, r5, #16; movs r2, #6; bl _wmac_memcpy

.Lud_prot:
    ldrb    r0, [r5, #1]
    tst     r0, #WLAN_FC1_PROTECTED
    beq     .Lud_plain

    ldrb    r0, [r5, #4]
    tst     r0, #1
    beq     .Lud_tk
    ldrb    r1, [r4, #WIFI_OFF_FLAGS]
    tst     r1, #WIFI_FLG_GTK_VALID
    beq     .Lud_fail
    add     r0, r4, #WIFI_OFF_GTK
    b       .Lud_dec
.Lud_tk:
    ldrb    r1, [r4, #WIFI_OFF_FLAGS]
    tst     r1, #WIFI_FLG_PTK_VALID
    beq     .Lud_fail
    add     r0, r4, #(WIFI_OFF_PTK + 32)
.Lud_dec:
    ldr     r1, =1540
    cmp     r10, r1
    bhi     .Lud_fail
    add     r1, sp, #8
    str     r1, [sp, #0]
    mov     r1, r5
    add     r2, r5, r9
    mov     r3, r10
    bl      mc_ccmp_decrypt
    cmp     r0, #0
    blt     .Lud_fail
    mov     r10, r0
    add     r9, sp, #8
    b       .Lud_llc

.Lud_plain:
    add     r9, r5, r9

.Lud_llc:
    cmp     r10, #8
    blo     .Lud_fail
    mov     r0, r9
    ldr     r1, =.Lwifi_llc_hdr
    movs    r2, #6
    bl      _wmac_memcmp
    cbnz    r0, .Lud_fail

    sub     r10, r10, #8
    add     r0, r10, #ETH_HDR_LEN
    cmp     r8, r0
    blo     .Lud_fail

    ldrb    r0, [r9, #6]; strb r0, [r7, #12]
    ldrb    r0, [r9, #7]; strb r0, [r7, #13]
    add     r0, r7, #ETH_HDR_LEN
    add     r1, r9, #8
    mov     r2, r10
    bl      _wmac_memcpy

    add     r0, r10, #ETH_HDR_LEN
    b       .Lud_ret
.Lud_fail:
    mov     r0, #-1
.Lud_ret:
    add     sp, sp, #1552
    pop     {r4-r10, pc}
    .size mc_wifi_unwrap_data, .-mc_wifi_unwrap_data

/* ============================================================================
 * u32 mc_wifi_build_mgmt(st, subtype, out80211)
 * ============================================================================ */
    .section .text.mc_wifi_build_mgmt, "ax", %progbits
    .global mc_wifi_build_mgmt
    .thumb_func
    .type mc_wifi_build_mgmt, %function
mc_wifi_build_mgmt:
    push    {r4-r7, lr}
    mov     r4, r0                          /* st */
    mov     r5, r1                          /* subtype */
    mov     r6, r2                          /* out */

    strb    r5, [r6, #0]
    movs    r0, #0
    strb    r0, [r6, #1]; strb r0, [r6, #2]; strb r0, [r6, #3]
    add     r0, r6, #10; add r1, r4, #WIFI_OFF_MAC; movs r2, #6; bl _wmac_memcpy

    cmp     r5, #WLAN_SUB_PROBE_REQ
    beq     .Lbm_bcast
    cmp     r5, #WLAN_SUB_BEACON
    beq     .Lbm_beac_a
    ldrb    r0, [r4, #WIFI_OFF_MODE]
    cmp     r0, #WIFI_MODE_AP
    beq     .Lbm_ap_a
    add     r0, r6, #4;  add r1, r4, #WIFI_OFF_BSSID; movs r2, #6; bl _wmac_memcpy
    add     r0, r6, #16; add r1, r4, #WIFI_OFF_BSSID; movs r2, #6; bl _wmac_memcpy
    b       .Lbm_seq
.Lbm_ap_a:
    add     r0, r6, #4;  add r1, r4, #WIFI_OFF_PEER_MAC; movs r2, #6; bl _wmac_memcpy
    add     r0, r6, #16; add r1, r4, #WIFI_OFF_MAC;      movs r2, #6; bl _wmac_memcpy
    b       .Lbm_seq
.Lbm_beac_a:
    add     r0, r6, #4;  ldr r1, =.Lwifi_bcast;     movs r2, #6; bl _wmac_memcpy
    add     r0, r6, #16; add r1, r4, #WIFI_OFF_MAC; movs r2, #6; bl _wmac_memcpy
    b       .Lbm_seq
.Lbm_bcast:
    add     r0, r6, #4;  ldr r1, =.Lwifi_bcast; movs r2, #6; bl _wmac_memcpy
    add     r0, r6, #16; ldr r1, =.Lwifi_bcast; movs r2, #6; bl _wmac_memcpy

.Lbm_seq:
    mov     r0, r4; mov r1, r6; bl _wmac_next_seq
    add     r7, r6, #24

    cmp     r5, #WLAN_SUB_AUTH
    beq     .Lbm_auth
    cmp     r5, #WLAN_SUB_ASSOC_REQ
    beq     .Lbm_areq
    cmp     r5, #WLAN_SUB_ASSOC_RESP
    beq     .Lbm_arsp
    cmp     r5, #WLAN_SUB_PROBE_REQ
    beq     .Lbm_ies_only

    /* BEACON / PROBE_RESP */
    mov     r0, r7; movs r1, #8; bl _wmac_memzero
    movs    r0, #100; strb r0, [r7, #8]
    movs    r0, #0;   strb r0, [r7, #9]
    movs    r0, #0x01
    ldrb    r1, [r4, #WIFI_OFF_FLAGS]
    tst     r1, #WIFI_FLG_WPA2
    it      ne
    orrne   r0, r0, #0x10
    strb    r0, [r7, #10]
    movs    r0, #0; strb r0, [r7, #11]
    adds    r7, r7, #12
    b       .Lbm_ies_full

.Lbm_auth:
    movs    r0, #0; strb r0, [r7, #0]; strb r0, [r7, #1]
    movs    r1, #1
    ldrb    r2, [r4, #WIFI_OFF_MODE]
    cmp     r2, #WIFI_MODE_AP
    it      eq
    moveq   r1, #2
    strb    r1, [r7, #2]; strb r0, [r7, #3]
    strb    r0, [r7, #4]; strb r0, [r7, #5]
    adds    r7, r7, #6
    b       .Lbm_done

.Lbm_areq:
    movs    r0, #0x01
    ldrb    r1, [r4, #WIFI_OFF_FLAGS]
    tst     r1, #WIFI_FLG_WPA2
    it      ne
    orrne   r0, r0, #0x10
    strb    r0, [r7, #0]
    movs    r0, #0x04; strb r0, [r7, #1]
    movs    r0, #10;   strb r0, [r7, #2]
    movs    r0, #0;    strb r0, [r7, #3]
    adds    r7, r7, #4
    b       .Lbm_ies_full

.Lbm_arsp:
    movs    r0, #0x11; strb r0, [r7, #0]
    movs    r0, #0x04; strb r0, [r7, #1]
    movs    r0, #0;    strb r0, [r7, #2]; strb r0, [r7, #3]
    movs    r0, #0x01; strb r0, [r7, #4]
    movs    r0, #0xC0; strb r0, [r7, #5]
    adds    r7, r7, #6
    mov     r0, r7; ldr r1, =.Lwifi_rates_ie; movs r2, #10; bl _wmac_memcpy
    adds    r7, r7, #10
    b       .Lbm_done

.Lbm_ies_only:
    movs    r0, #0; strb r0, [r7, #0]
    ldrb    r2, [r4, #WIFI_OFF_SSID_LEN]; strb r2, [r7, #1]
    add     r0, r7, #2; add r1, r4, #WIFI_OFF_SSID; bl _wmac_memcpy
    ldrb    r2, [r4, #WIFI_OFF_SSID_LEN]
    add     r7, r7, #2; add r7, r7, r2
    mov     r0, r7; ldr r1, =.Lwifi_rates_ie; movs r2, #10; bl _wmac_memcpy
    adds    r7, r7, #10
    b       .Lbm_done

.Lbm_ies_full:
    movs    r0, #0; strb r0, [r7, #0]
    ldrb    r2, [r4, #WIFI_OFF_SSID_LEN]; strb r2, [r7, #1]
    add     r0, r7, #2; add r1, r4, #WIFI_OFF_SSID; bl _wmac_memcpy
    ldrb    r2, [r4, #WIFI_OFF_SSID_LEN]
    add     r7, r7, #2; add r7, r7, r2
    mov     r0, r7; ldr r1, =.Lwifi_rates_ie; movs r2, #10; bl _wmac_memcpy
    adds    r7, r7, #10
    cmp     r5, #WLAN_SUB_BEACON
    beq     .Lbm_ds
    cmp     r5, #WLAN_SUB_PROBE_RESP
    bne     .Lbm_rsn
.Lbm_ds:
    movs    r0, #3; strb r0, [r7, #0]
    movs    r0, #1; strb r0, [r7, #1]
    ldrb    r0, [r4, #WIFI_OFF_CHANNEL]; strb r0, [r7, #2]
    adds    r7, r7, #3
.Lbm_rsn:
    ldrb    r0, [r4, #WIFI_OFF_FLAGS]
    tst     r0, #WIFI_FLG_WPA2
    beq     .Lbm_done
    mov     r0, r7; ldr r1, =.Lwifi_rsn_ie; movs r2, #22; bl _wmac_memcpy
    adds    r7, r7, #22

.Lbm_done:
    subs    r0, r7, r6
    pop     {r4-r7, pc}
    .size mc_wifi_build_mgmt, .-mc_wifi_build_mgmt

/* ============================================================================
 * u32 mc_wifi_build_eapol(st, msg_num, out80211)
 * ============================================================================ */
    .section .text.mc_wifi_build_eapol, "ax", %progbits
    .global mc_wifi_build_eapol
    .thumb_func
    .type mc_wifi_build_eapol, %function
mc_wifi_build_eapol:
    push    {r4-r8, lr}
    /* sp+0..7=arg, +8..207=eth_frame, +208..263=kd_plain, +264..283=mic_tmp */
    sub     sp, sp, #288
    mov     r4, r0                          /* st */
    mov     r5, r1                          /* msg_num */
    mov     r6, r2                          /* out80211 */

    add     r0, sp, #8; movs r1, #200; bl _wmac_memzero

    ldrb    r0, [r4, #WIFI_OFF_MODE]
    cmp     r0, #WIFI_MODE_AP
    ite     eq
    addeq   r1, r4, #WIFI_OFF_PEER_MAC
    addne   r1, r4, #WIFI_OFF_BSSID
    add     r0, sp, #8;  movs r2, #6; bl _wmac_memcpy
    add     r0, sp, #14; add r1, r4, #WIFI_OFF_MAC; movs r2, #6; bl _wmac_memcpy
    movs    r0, #0x88; strb r0, [sp, #20]
    movs    r0, #0x8E; strb r0, [sp, #21]

    add     r7, sp, #22                     /* eapol start */
    movs    r0, #EAPOL_VER_2;      strb r0, [r7, #0]
    movs    r0, #EAPOL_TYPE_KEY;   strb r0, [r7, #1]
    movs    r0, #EAPOL_KEY_DESC_RSN; strb r0, [r7, #4]
    /* IEEE 802.11i: Key Length = 16 for M1/M3 (AP->STA), 0 for M2/M4/GM2 (STA->AP) */
    movs    r0, #0
    cmp     r5, #2; beq 1f
    cmp     r5, #4; beq 1f
    cmp     r5, #5; beq 1f
    movs    r0, #16
1:  strb    r0, [r7, #8]
    add     r0, r7, #9; add r1, r4, #WIFI_OFF_REPLAY_CNT; movs r2, #8; bl _wmac_memcpy

    movs    r8, #0                          /* kd_len */
    cmp     r5, #1; beq .Lbe_m1
    cmp     r5, #2; beq .Lbe_m2
    cmp     r5, #3; beq .Lbe_m3
    cmp     r5, #5; beq .Lbe_gm2
    movs    r0, #(WPA2_M4_INFO >> 8); strb r0, [r7, #5]
    movs    r0, #(WPA2_M4_INFO & 0xFF); strb r0, [r7, #6]
    b       .Lbe_fin
.Lbe_gm2:
    movs    r0, #(WPA2_GM2_INFO >> 8); strb r0, [r7, #5]
    movs    r0, #(WPA2_GM2_INFO & 0xFF); strb r0, [r7, #6]
    b       .Lbe_fin

.Lbe_m1:
    movs    r0, #(WPA2_M1_INFO >> 8); strb r0, [r7, #5]
    movs    r0, #(WPA2_M1_INFO & 0xFF); strb r0, [r7, #6]
    add     r0, r7, #17; add r1, r4, #WIFI_OFF_ANONCE; movs r2, #32; bl _wmac_memcpy
    b       .Lbe_fin

.Lbe_m2:
    movs    r0, #(WPA2_M2_INFO >> 8); strb r0, [r7, #5]
    movs    r0, #(WPA2_M2_INFO & 0xFF); strb r0, [r7, #6]
    add     r0, r7, #17; add r1, r4, #WIFI_OFF_SNONCE; movs r2, #32; bl _wmac_memcpy
    add     r0, r7, #99; ldr r1, =.Lwifi_rsn_ie; movs r2, #22; bl _wmac_memcpy
    movs    r8, #22
    b       .Lbe_fin

.Lbe_m3:
    movs    r0, #(WPA2_M3_INFO >> 8); strb r0, [r7, #5]
    movs    r0, #(WPA2_M3_INFO & 0xFF); strb r0, [r7, #6]
    add     r0, r7, #17; add r1, r4, #WIFI_OFF_ANONCE; movs r2, #32; bl _wmac_memcpy
    add     r0, sp, #208; ldr r1, =.Lwifi_rsn_ie;     movs r2, #22; bl _wmac_memcpy
    add     r0, sp, #230; ldr r1, =.Lwifi_gtk_kde_hdr; movs r2, #8; bl _wmac_memcpy
    add     r0, sp, #238; add r1, r4, #WIFI_OFF_GTK;  movs r2, #16; bl _wmac_memcpy
    movs    r0, #0xDD; strb r0, [sp, #254]
    movs    r0, #0;    strb r0, [sp, #255]
    add     r0, r4, #(WIFI_OFF_PTK + 16)
    add     r1, sp, #208
    movs    r2, #6
    add     r3, r7, #99
    bl      mc_aes_key_wrap
    mov     r8, r0

.Lbe_fin:
    add     r0, r8, #95
    lsrs    r1, r0, #8; strb r1, [r7, #2]; strb r0, [r7, #3]
    lsr     r1, r8, #8; strb r1, [r7, #97]; strb r8, [r7, #98]

    cmp     r5, #1
    beq     .Lbe_wrap
    add     r0, sp, #264
    str     r0, [sp, #0]
    add     r0, r4, #WIFI_OFF_PTK
    movs    r1, #16
    mov     r2, r7
    add     r3, r8, #99
    bl      mc_hmac_sha1
    add     r0, r7, #81; add r1, sp, #264; movs r2, #16; bl _wmac_memcpy

.Lbe_wrap:
    mov     r0, #256
    str     r0, [sp, #0]
    mov     r0, r4
    add     r1, sp, #8
    add     r2, r8, #(99 + 14)
    mov     r3, r6
    bl      mc_wifi_wrap_data

    add     sp, sp, #288
    pop     {r4-r8, pc}
    .size mc_wifi_build_eapol, .-mc_wifi_build_eapol

/* ============================================================================
 * i32 mc_wifi_handle_rx(st, frame, len, tx_out, tx_len, eth_out, eth_len)
 *   r0..r3, [sp+0]=tx_len, [sp+4]=eth_out, [sp+8]=eth_len
 * ============================================================================ */
    .section .text.mc_wifi_handle_rx, "ax", %progbits
    .global mc_wifi_handle_rx
    .thumb_func
    .type mc_wifi_handle_rx, %function
mc_wifi_handle_rx:
    push    {r4-r11, lr}                    /* 36B -> tx_len=+36, eth_out=+40, eth_len=+44 */
    ldr     r8, [sp, #36]                   /* tx_len */
    ldr     r9, [sp, #40]                   /* eth_out */
    ldr     r10, [sp, #44]                  /* eth_len */
    /* sp+0..7=args, +8..27=mic_calc(20), +28..43=mic_saved(16), +44..171=gtk_kd(128) */
    sub     sp, sp, #180
    mov     r4, r0                          /* st */
    mov     r5, r1                          /* frame */
    mov     r6, r2                          /* len */
    mov     r7, r3                          /* tx_out */

    movs    r0, #0
    str     r0, [r8]
    str     r0, [r10]

    cmp     r6, #24
    blo     .Lhr_none
    ldr     r0, [r4, #WIFI_OFF_RX_COUNT]
    adds    r0, r0, #1
    str     r0, [r4, #WIFI_OFF_RX_COUNT]

    ldrb    r11, [r5, #0]
    cmp     r11, #WLAN_SUB_ACTION
    bne     .Lhr_chk_data
    mov     r0, #WLAN_ESPNOW_MAX_PAYLOAD
    str     r0, [sp, #0]
    mov     r0, r5
    mov     r1, r6
    mov     r2, r9
    add     r3, r9, #6
    bl      mc_wifi_unwrap_espnow
    cmp     r0, #0
    blt     .Lhr_none
    adds    r0, r0, #6
    str     r0, [r10]
    movs    r0, #2
    b       .Lhr_ret

.Lhr_chk_data:
    and     r0, r11, #0x0C
    cmp     r0, #WLAN_FC_TYPE_DATA
    beq     .Lhr_data
    cmp     r0, #WLAN_FC_TYPE_MGMT
    bne     .Lhr_none

    ldrb    r0, [r4, #WIFI_OFF_MODE]
    cmp     r0, #WIFI_MODE_AP
    beq     .Lhr_ap_mgmt

    ldrb    r0, [r4, #WIFI_OFF_STATE]
    cmp     r0, #WIFI_ST_SCAN;      beq .Lhr_sta_scan
    /* Handle AP DEAUTH (0xC0) or DISASSOC (0xA0) in ANY post-scan state (incl. EAPOL_M1/M3!) */
    cmp     r11, #0xC0;             beq .Lhr_deauth
    cmp     r11, #0xA0;             beq .Lhr_deauth
    cmp     r0, #WIFI_ST_AUTH;      beq .Lhr_sta_auth
    cmp     r0, #WIFI_ST_ASSOC;     beq .Lhr_sta_assoc
    b       .Lhr_none

.Lhr_sta_conn_mgmt:
    /* Handle AP DEAUTH (0xC0) or DISASSOC (0xA0) addressed to our STA MAC -> auto re-auth! */
    cmp     r11, #0xC0
    beq     .Lhr_deauth
    cmp     r11, #0xA0
    bne     .Lhr_none
.Lhr_deauth:
    cmp     r6, #26
    blo     .Lhr_none
    add     r0, r5, #4
    add     r1, r4, #WIFI_OFF_MAC
    movs    r2, #6
    bl      _wmac_memcmp
    cmp     r0, #0
    bne     .Lhr_none
    add     r0, r5, #16
    add     r1, r4, #WIFI_OFF_BSSID
    movs    r2, #6
    bl      _wmac_memcmp
    cmp     r0, #0
    bne     .Lhr_none
    ldrb    r0, [r4, #WIFI_OFF_FLAGS]
    bic     r0, r0, #WIFI_FLG_PTK_VALID
    strb    r0, [r4, #WIFI_OFF_FLAGS]
    movs    r0, #WIFI_ST_AUTH
    strb    r0, [r4, #WIFI_OFF_STATE]
    mov     r0, r4
    movs    r1, #WLAN_SUB_AUTH
    mov     r2, r7
    bl      mc_wifi_build_mgmt
    str     r0, [r8]
    movs    r0, #3
    b       .Lhr_ret

.Lhr_sta_scan:
    cmp     r11, #WLAN_SUB_BEACON;     beq .Lhr_sc_ie
    cmp     r11, #WLAN_SUB_PROBE_RESP; bne .Lhr_none
.Lhr_sc_ie:
    cmp     r6, #38
    blo     .Lhr_none
    ldrb    r0, [r5, #36]; cmp r0, #0; bne .Lhr_none
    ldrb    r0, [r5, #37]
    ldrb    r1, [r4, #WIFI_OFF_SSID_LEN]
    cmp     r0, r1
    bne     .Lhr_none
    adds    r2, r0, #38
    cmp     r6, r2
    blo     .Lhr_none
    add     r0, r5, #38
    add     r1, r4, #WIFI_OFF_SSID
    ldrb    r2, [r4, #WIFI_OFF_SSID_LEN]
    bl      _wmac_memcmp
    cmp     r0, #0
    bne     .Lhr_none
    add     r0, r4, #WIFI_OFF_BSSID; add r1, r5, #16; movs r2, #6; bl _wmac_memcpy
    /* Scan IEs from frame+36 for DS Parameter Set (id=3, len=1) -> WIFI_OFF_CHANNEL */
    movs    r0, #36
.Lhr_ds_sc:
    adds    r1, r0, #2
    cmp     r1, r6; bhi .Lhr_ds_dn
    add     r2, r5, r0
    ldrb    r3, [r2, #0]                    /* id */
    ldrb    r12, [r2, #1]                   /* len */
    add     r1, r1, r12
    cmp     r1, r6; bhi .Lhr_ds_dn
    cmp     r3, #3;  bne .Lhr_ds_nx
    cmp     r12, #1; bne .Lhr_ds_nx
    ldrb    r3, [r2, #2]
    cbz     r3, .Lhr_ds_dn
    cmp     r3, #13; bhi .Lhr_ds_dn
    strb    r3, [r4, #WIFI_OFF_CHANNEL]
    b       .Lhr_ds_dn
.Lhr_ds_nx:
    mov     r0, r1
    b       .Lhr_ds_sc
.Lhr_ds_dn:
    movs    r0, #WIFI_ST_AUTH; strb r0, [r4, #WIFI_OFF_STATE]
    mov     r0, r4; movs r1, #WLAN_SUB_AUTH; mov r2, r7; bl mc_wifi_build_mgmt
    str     r0, [r8]
    movs    r0, #3
    b       .Lhr_ret

.Lhr_sta_auth:
    cmp     r11, #WLAN_SUB_AUTH; bne .Lhr_none
    cmp     r6, #30; blo .Lhr_none
    add     r0, r5, #4; add r1, r4, #WIFI_OFF_MAC; movs r2, #6; bl _wmac_memcmp
    cmp     r0, #0; bne .Lhr_none
    ldrh    r0, [r5, #28]; cmp r0, #0; bne .Lhr_none
    movs    r0, #WIFI_ST_ASSOC; strb r0, [r4, #WIFI_OFF_STATE]
    mov     r0, r4; movs r1, #WLAN_SUB_ASSOC_REQ; mov r2, r7; bl mc_wifi_build_mgmt
    str     r0, [r8]
    movs    r0, #3
    b       .Lhr_ret

.Lhr_sta_assoc:
    cmp     r11, #WLAN_SUB_ASSOC_RESP; bne .Lhr_none
    cmp     r6, #30; blo .Lhr_none
    add     r0, r5, #4; add r1, r4, #WIFI_OFF_MAC; movs r2, #6; bl _wmac_memcmp
    cmp     r0, #0; bne .Lhr_none
    ldrh    r0, [r5, #26]; cmp r0, #0; bne .Lhr_none
    ldrh    r0, [r5, #28]; bfc r0, #14, #18; strh r0, [r4, #WIFI_OFF_AID]
    ldrb    r0, [r4, #WIFI_OFF_FLAGS]
    tst     r0, #WIFI_FLG_WPA2
    ite     ne
    movne   r0, #WIFI_ST_EAPOL_M1
    moveq   r0, #WIFI_ST_CONNECTED
    strb    r0, [r4, #WIFI_OFF_STATE]
    movs    r0, #3
    b       .Lhr_ret

.Lhr_ap_mgmt:
    cmp     r11, #WLAN_SUB_PROBE_REQ; beq .Lhr_ap_prb
    cmp     r11, #WLAN_SUB_AUTH;      beq .Lhr_ap_auth
    cmp     r11, #WLAN_SUB_ASSOC_REQ; beq .Lhr_ap_asc
    b       .Lhr_none

.Lhr_ap_prb:
    add     r0, r4, #WIFI_OFF_PEER_MAC; add r1, r5, #10; movs r2, #6; bl _wmac_memcpy
    mov     r0, r4; movs r1, #WLAN_SUB_PROBE_RESP; mov r2, r7; bl mc_wifi_build_mgmt
    str     r0, [r8]; movs r0, #3; b .Lhr_ret

.Lhr_ap_auth:
    add     r0, r4, #WIFI_OFF_PEER_MAC; add r1, r5, #10; movs r2, #6; bl _wmac_memcpy
    mov     r0, r4; movs r1, #WLAN_SUB_AUTH; mov r2, r7; bl mc_wifi_build_mgmt
    str     r0, [r8]; movs r0, #3; b .Lhr_ret

.Lhr_ap_asc:
    add     r0, r4, #WIFI_OFF_PEER_MAC; add r1, r5, #10; movs r2, #6; bl _wmac_memcpy
    ldrb    r0, [r4, #WIFI_OFF_FLAGS]
    orr     r0, r0, #WIFI_FLG_AP_CLI_ASSOC
    bic     r0, r0, #(WIFI_FLG_PTK_VALID | WIFI_FLG_AP_CLI_AUTH)
    strb    r0, [r4, #WIFI_OFF_FLAGS]
    add     r0, r4, #WIFI_OFF_REPLAY_CNT; movs r1, #8; bl _wmac_memzero
    movs    r0, #1; strb r0, [r4, #(WIFI_OFF_REPLAY_CNT + 7)]
    mov     r0, r4; movs r1, #WLAN_SUB_ASSOC_RESP; mov r2, r7; bl mc_wifi_build_mgmt
    str     r0, [r8]; movs r0, #3; b .Lhr_ret

.Lhr_data:
    mov     r0, #1520
    str     r0, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r9
    bl      mc_wifi_unwrap_data
    cmp     r0, #0
    blt     .Lhr_none
    mov     r11, r0                         /* eth_len */

    ldrb    r0, [r9, #12]
    ldrb    r1, [r9, #13]
    orr     r0, r1, r0, lsl #8
    ldr     r1, =ETHERTYPE_EAPOL
    cmp     r0, r1
    beq     .Lhr_eapol

    str     r11, [r10]
    movs    r0, #1
    b       .Lhr_ret

.Lhr_eapol:
    cmp     r11, #(14 + 99)
    blo     .Lhr_none
    /* Ignore EAPOL frames addressed to other STAs on the same AP! */
    mov     r0, r9; add r1, r4, #WIFI_OFF_MAC; movs r2, #6; bl _wmac_memcmp
    cmp     r0, #0; bne .Lhr_none
    add     r5, r9, #14                     /* eapol ptr */
    sub     r6, r11, #14                    /* eapol len */
    ldrb    r0, [r5, #5]
    ldrb    r1, [r5, #6]
    orr     r11, r1, r0, lsl #8             /* key_info */

    ldrb    r0, [r4, #WIFI_OFF_MODE]
    cmp     r0, #WIFI_MODE_AP
    beq     .Lhr_ap_eapol

    tst     r11, #WPA2_KEY_INFO_MIC
    bne     .Lhr_sta_m3

    /* STA M1: if already connected (PTK_VALID set -> AP PTK rekey), cleanly re-auth */
    ldrb    r0, [r4, #WIFI_OFF_FLAGS]
    tst     r0, #WIFI_FLG_PTK_VALID
    beq     1f
    bic     r0, r0, #WIFI_FLG_PTK_VALID
    strb    r0, [r4, #WIFI_OFF_FLAGS]
    movs    r0, #WIFI_ST_AUTH; strb r0, [r4, #WIFI_OFF_STATE]
    mov     r0, r4; movs r1, #WLAN_SUB_AUTH; mov r2, r7; bl mc_wifi_build_mgmt
    str     r0, [r8]; movs r0, #3; b .Lhr_ret
1:  add     r0, r4, #WIFI_OFF_REPLAY_CNT; add r1, r5, #9;  movs r2, #8;  bl _wmac_memcpy
    add     r0, r4, #WIFI_OFF_ANONCE;     add r1, r5, #17; movs r2, #32; bl _wmac_memcpy
    mov     r0, r4; bl mc_wifi_derive_ptk
    movs    r0, #WIFI_ST_EAPOL_M3; strb r0, [r4, #WIFI_OFF_STATE]
    mov     r0, r4; movs r1, #2; mov r2, r7; bl mc_wifi_build_eapol
    str     r0, [r8]; movs r0, #3; b .Lhr_ret

.Lhr_sta_m3:
    add     r0, sp, #28; add r1, r5, #81; movs r2, #16; bl _wmac_memcpy
    add     r0, r5, #81; movs r1, #16; bl _wmac_memzero
    add     r0, sp, #8; str r0, [sp, #0]
    add     r0, r4, #WIFI_OFF_PTK; movs r1, #16; mov r2, r5; mov r3, r6; bl mc_hmac_sha1
    add     r0, sp, #8; add r1, sp, #28; movs r2, #16; bl _wmac_memcmp
    cmp     r0, #0
    bne     .Lhr_none

    add     r0, r4, #WIFI_OFF_REPLAY_CNT; add r1, r5, #9; movs r2, #8; bl _wmac_memcpy

    ldrb    r0, [r5, #97]
    ldrb    r1, [r5, #98]
    orr     r0, r1, r0, lsl #8
    cmp     r0, #16; blo .Lhr_m3_tx4
    cmp     r0, #136; bhi .Lhr_m3_tx4
    subs    r2, r0, #8
    lsrs    r2, r2, #3
    add     r0, r4, #(WIFI_OFF_PTK + 16)
    add     r1, r5, #99
    add     r3, sp, #44
    bl      mc_aes_key_unwrap
    cbz     r0, .Lhr_m3_tx4

    movs    r5, #0
.Lhr_gtk_sc:
    cmp     r5, #112; bhs .Lhr_m3_tx4
    add     r6, sp, #44
    add     r6, r6, r5
    ldrb    r0, [r6, #0]
    ldrb    r1, [r6, #1]
    cmp     r0, #0xDD; bne .Lhr_gtk_nx
    cmp     r1, #22;   blo .Lhr_gtk_nx
    ldrb    r2, [r6, #2]; cbnz r2, .Lhr_gtk_nx
    ldrb    r2, [r6, #3]; cmp r2, #0x0F; bne .Lhr_gtk_nx
    ldrb    r2, [r6, #4]; cmp r2, #0xAC; bne .Lhr_gtk_nx
    ldrb    r2, [r6, #5]; cmp r2, #0x01; bne .Lhr_gtk_nx
    add     r0, r4, #WIFI_OFF_GTK; add r1, r6, #8; movs r2, #16; bl _wmac_memcpy
    ldrb    r0, [r4, #WIFI_OFF_FLAGS]
    orr     r0, r0, #WIFI_FLG_GTK_VALID
    strb    r0, [r4, #WIFI_OFF_FLAGS]
    b       .Lhr_m3_tx4
.Lhr_gtk_nx:
    adds    r5, r5, #2
    add     r5, r5, r1
    b       .Lhr_gtk_sc

.Lhr_m3_tx4:
    /* Pairwise=1 -> 4-way M4 (msg 4); Pairwise=0 -> Group Key M2 (msg 5, GTK rekey!) */
    movs    r1, #4
    tst     r11, #WPA2_KEY_INFO_PAIRWISE
    it      eq
    moveq   r1, #5
    mov     r0, r4; mov r2, r7; bl mc_wifi_build_eapol
    str     r0, [r8]
    ldrb    r0, [r4, #WIFI_OFF_FLAGS]
    orr     r0, r0, #WIFI_FLG_PTK_VALID
    strb    r0, [r4, #WIFI_OFF_FLAGS]
    movs    r0, #WIFI_ST_CONNECTED; strb r0, [r4, #WIFI_OFF_STATE]
    movs    r0, #3; b .Lhr_ret

.Lhr_ap_eapol:
    tst     r11, #WPA2_KEY_INFO_SECURE
    bne     .Lhr_ap_m4

    /* AP M2 */
    add     r0, r4, #WIFI_OFF_SNONCE; add r1, r5, #17; movs r2, #32; bl _wmac_memcpy
    mov     r0, r4; bl mc_wifi_derive_ptk
    add     r0, sp, #28; add r1, r5, #81; movs r2, #16; bl _wmac_memcpy
    add     r0, r5, #81; movs r1, #16; bl _wmac_memzero
    add     r0, sp, #8; str r0, [sp, #0]
    add     r0, r4, #WIFI_OFF_PTK; movs r1, #16; mov r2, r5; mov r3, r6; bl mc_hmac_sha1
    add     r0, sp, #8; add r1, sp, #28; movs r2, #16; bl _wmac_memcmp
    cbnz    r0, .Lhr_none

    ldrb    r0, [r4, #(WIFI_OFF_REPLAY_CNT + 7)]
    adds    r0, r0, #1
    strb    r0, [r4, #(WIFI_OFF_REPLAY_CNT + 7)]
    mov     r0, r4; movs r1, #3; mov r2, r7; bl mc_wifi_build_eapol
    str     r0, [r8]; movs r0, #3; b .Lhr_ret

.Lhr_ap_m4:
    add     r0, sp, #28; add r1, r5, #81; movs r2, #16; bl _wmac_memcpy
    add     r0, r5, #81; movs r1, #16; bl _wmac_memzero
    add     r0, sp, #8; str r0, [sp, #0]
    add     r0, r4, #WIFI_OFF_PTK; movs r1, #16; mov r2, r5; mov r3, r6; bl mc_hmac_sha1
    add     r0, sp, #8; add r1, sp, #28; movs r2, #16; bl _wmac_memcmp
    cbnz    r0, .Lhr_none
    ldrb    r0, [r4, #WIFI_OFF_FLAGS]
    orr     r0, r0, #(WIFI_FLG_PTK_VALID | WIFI_FLG_GTK_VALID | WIFI_FLG_AP_CLI_AUTH)
    strb    r0, [r4, #WIFI_OFF_FLAGS]
    movs    r0, #3; b .Lhr_ret

.Lhr_none:
    movs    r0, #0
.Lhr_ret:
    add     sp, sp, #180
    pop     {r4-r11, pc}
    .size mc_wifi_handle_rx, .-mc_wifi_handle_rx
