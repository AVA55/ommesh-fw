/* ============================================================================
 * MeshCore Pure Assembly (ARMv7E-M Thumb-2, AAPCS)
 * Unified Wi-Fi Runtime Coordinator (Tri-ISA Parity with rv32/xtensa)
 * Connects optional .weak hal_wifi_* <-> wifi_mac <-> net_ip <-> net_tcp <-> wifi_apps
 *
 * Exports:
 *   mc_wifi_rt_start_sta(ssid, ssid_len, pwd, pwd_len) -> i32
 *   mc_wifi_rt_start_ap_ota(ssid, ssid_len, pwd, pwd_len, ota_code, now_ms) -> i32
 *   mc_wifi_rt_send_espnow(pkt_wire, pkt_len) -> i32
 *   mc_wifi_rt_poll(now_ms) -> i32
 *   mc_wifi_rt_get_ip(void) -> u32
 *   mc_wifi_rt_get_state(void) -> u32
 * ============================================================================ */
    .syntax unified
    .thumb
    .cpu cortex-m4

#include "wifi_consts.inc"

    .weak hal_wifi_read_mac
    .weak hal_wifi_init
    .weak hal_wifi_set_channel
    .weak hal_wifi_set_bssid
    .weak hal_wifi_poll_rx
    .weak hal_wifi_tx_raw
    .weak hal_wifi_deinit

    .section .bss.wifi_runtime, "aw", %nobits
    .balign 4
    .globl g_wifi_mac
g_wifi_mac:     .space WIFI_STATE_SIZE
    .globl g_wifi_net
g_wifi_net:     .space NET_STATE_SIZE
    .globl g_wifi_app
g_wifi_app:     .space WAPP_STATE_SIZE
g_wifi_rx802:   .space 1600
g_wifi_tx802:   .space 1600
g_wifi_eth_rx:  .space 1536
g_wifi_eth_tx:  .space 1536
g_wifi_app_rx:  .space 512
g_wifi_app_tx:  .space 512
g_wifi_active:  .space 4
    .globl g_wifi_rx_cnt
g_wifi_rx_cnt:  .space 4
    .globl g_wifi_tx_cnt
g_wifi_tx_cnt:  .space 4

/* ============================================================================
 * i32 mc_wifi_rt_start_sta(const u8 *ssid, u32 ssid_len, const u8 *pwd, u32 pwd_len)
 * ============================================================================ */
    .section .text.mc_wifi_rt_start_sta, "ax", %progbits
    .globl mc_wifi_rt_start_sta
    .thumb_func
    .type mc_wifi_rt_start_sta, %function
mc_wifi_rt_start_sta:
    push    {r4-r7, lr}
    sub     sp, sp, #28
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3

    ldr     r0, =hal_wifi_read_mac
    cmp     r0, #0
    beq     .Lwrs_err
    add     r0, sp, #16
    bl      hal_wifi_read_mac

    add     r0, sp, #16
    bl      hal_wifi_init
    cmp     r0, #0
    bne     .Lwrs_err

    /* mc_wifi_init(g_wifi_mac, mac, STA, ssid, ssid_len, pwd, pwd_len) */
    str     r5, [sp, #0]
    str     r6, [sp, #4]
    str     r7, [sp, #8]
    ldr     r0, =g_wifi_mac
    add     r1, sp, #16
    movs    r2, #WIFI_MODE_STA
    mov     r3, r4
    bl      mc_wifi_init

    ldr     r0, =g_wifi_net
    add     r1, sp, #16
    movs    r2, #0
    bl      mc_net_init

    ldr     r0, =g_wifi_app
    bl      mc_wapp_init

    ldr     r0, =g_wifi_net
    ldr     r1, =TCP_PORT_COMPANION
    movs    r2, #TCP_ROLE_COMPANION
    bl      mc_tcp_listen
    ldr     r1, =g_wifi_app
    strb    r0, [r1, #WAPP_OFF_COMP_LISTEN_SOCK]

    ldr     r0, =g_wifi_mac
    movs    r1, #WLAN_SUB_PROBE_REQ
    ldr     r2, =g_wifi_tx802
    bl      mc_wifi_build_mgmt
    mov     r1, r0
    ldr     r0, =g_wifi_tx802
    bl      hal_wifi_tx_raw

    ldr     r0, =g_wifi_active
    movs    r1, #1
    str     r1, [r0]
    movs    r0, #0
    b       .Lwrs_ret
.Lwrs_err:
    mvn     r0, #0
.Lwrs_ret:
    add     sp, sp, #28
    pop     {r4-r7, pc}
    .size mc_wifi_rt_start_sta, .-mc_wifi_rt_start_sta

/* ============================================================================
 * i32 mc_wifi_rt_start_ap_ota(ssid, ssid_len, pwd, pwd_len, ota_code, now_ms)
 * ============================================================================ */
    .section .text.mc_wifi_rt_start_ap_ota, "ax", %progbits
    .globl mc_wifi_rt_start_ap_ota
    .thumb_func
    .type mc_wifi_rt_start_ap_ota, %function
mc_wifi_rt_start_ap_ota:
    push    {r4-r9, lr}
    sub     sp, sp, #28
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldr     r8, [sp, #56]                   /* ota_code */
    ldr     r9, [sp, #60]                   /* now_ms */

    ldr     r0, =hal_wifi_read_mac
    cmp     r0, #0
    beq     .Lwra_err
    add     r0, sp, #16
    bl      hal_wifi_read_mac
    add     r0, sp, #16
    bl      hal_wifi_init
    cmp     r0, #0
    bne     .Lwra_err

    movs    r0, #6
    bl      hal_wifi_set_channel

    str     r5, [sp, #0]
    str     r6, [sp, #4]
    str     r7, [sp, #8]
    ldr     r0, =g_wifi_mac
    add     r1, sp, #16
    movs    r2, #WIFI_MODE_AP
    mov     r3, r4
    bl      mc_wifi_init

    ldr     r0, =g_wifi_net
    add     r1, sp, #16
    movs    r2, #1
    bl      mc_net_init

    ldr     r0, =g_wifi_app
    bl      mc_wapp_init

    ldr     r0, =g_wifi_net
    movs    r1, #TCP_PORT_HTTP
    movs    r2, #TCP_ROLE_HTTP_OTA
    bl      mc_tcp_listen
    ldr     r1, =g_wifi_app
    strb    r0, [r1, #WAPP_OFF_OTA_SOCK]

    ldr     r0, =g_wifi_app
    mov     r1, r8
    mov     r2, r9
    bl      mc_wapp_ota_start

    ldr     r0, =g_wifi_active
    movs    r1, #1
    str     r1, [r0]
    movs    r0, #0
    b       .Lwra_ret
.Lwra_err:
    mvn     r0, #0
.Lwra_ret:
    add     sp, sp, #28
    pop     {r4-r9, pc}
    .size mc_wifi_rt_start_ap_ota, .-mc_wifi_rt_start_ap_ota

/* ============================================================================
 * i32 mc_wifi_rt_send_espnow(const u8 *pkt_wire, u32 pkt_len)
 * ============================================================================ */
    .section .text.mc_wifi_rt_send_espnow, "ax", %progbits
    .globl mc_wifi_rt_send_espnow
    .thumb_func
    .type mc_wifi_rt_send_espnow, %function
mc_wifi_rt_send_espnow:
    push    {r4, lr}
    ldr     r2, =g_wifi_active
    ldr     r2, [r2]
    cmp     r2, #0
    beq     .Lwre_err
    mov     r2, r1
    mov     r1, r0
    ldr     r0, =g_wifi_mac
    add     r0, r0, #WIFI_OFF_MAC
    ldr     r3, =g_wifi_tx802
    bl      mc_wapp_espnow_tx_bridge
    mov     r1, r0
    ldr     r0, =g_wifi_tx802
    bl      hal_wifi_tx_raw
    ldr     r1, =g_wifi_app
    ldr     r2, [r1, #WAPP_OFF_ESPNOW_TX]
    adds    r2, r2, #1
    str     r2, [r1, #WAPP_OFF_ESPNOW_TX]
    pop     {r4, pc}
.Lwre_err:
    mvn     r0, #0
    pop     {r4, pc}
    .size mc_wifi_rt_send_espnow, .-mc_wifi_rt_send_espnow

/* ============================================================================
 * i32 mc_wifi_rt_poll(u32 now_ms)
 * ============================================================================ */
    .section .text.mc_wifi_rt_poll, "ax", %progbits
    .globl mc_wifi_rt_poll
    .thumb_func
    .type mc_wifi_rt_poll, %function
mc_wifi_rt_poll:
    push    {r4-r7, lr}
    sub     sp, sp, #52
    /* locals: sp+24=tx_len, +28=eth_len, +32=net_tx_len, +36=app_len,
     *         +40=app_sock, +44=rsp_len, +48=chunk_len */
    mov     r4, r0                          /* now_ms */
    ldr     r0, =g_wifi_active
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Lwrp_z

    ldr     r5, =g_wifi_mac
    ldrb    r0, [r5, #WIFI_OFF_MODE]
    cmp     r0, #WIFI_MODE_AP
    bne     .Lwrp_chk_dhcp
    ldr     r0, [r5, #WIFI_OFF_BEACON_MS]
    subs    r1, r4, r0
    cmp     r1, #100
    blo     .Lwrp_rx
    str     r4, [r5, #WIFI_OFF_BEACON_MS]
    mov     r0, r5
    movs    r1, #WLAN_SUB_BEACON
    ldr     r2, =g_wifi_tx802
    bl      mc_wifi_build_mgmt
    mov     r1, r0
    ldr     r0, =g_wifi_tx802
    bl      hal_wifi_tx_raw
    b       .Lwrp_rx

.Lwrp_chk_dhcp:
    ldrb    r0, [r5, #WIFI_OFF_STATE]
    cmp     r0, #WIFI_ST_CONNECTED
    bne     .Lwrp_rx
    ldr     r6, =g_wifi_net
    ldrb    r0, [r6, #NET_OFF_DHCP_STATE]
    cmp     r0, #DHCP_ST_DISCOVER
    bne     .Lwrp_rx
    ldr     r0, [r6, #NET_OFF_DHCP_MS]
    subs    r1, r4, r0
    ldr     r2, =2000
    cmp     r1, r2
    blo     .Lwrp_rx
    str     r4, [r6, #NET_OFF_DHCP_MS]
    mov     r0, r6
    movs    r1, #DHCP_MSG_DISCOVER
    ldr     r2, =g_wifi_eth_tx
    bl      mc_net_build_dhcp
    mov     r2, r0
    ldr     r3, =1600
    str     r3, [sp, #0]
    mov     r0, r5
    ldr     r1, =g_wifi_eth_tx
    ldr     r3, =g_wifi_tx802
    bl      mc_wifi_wrap_data
    cmp     r0, #0
    beq     .Lwrp_rx
    mov     r1, r0
    ldr     r0, =g_wifi_tx802
    bl      hal_wifi_tx_raw

.Lwrp_rx:
    ldr     r0, =g_wifi_rx802
    ldr     r1, =1600
    bl      hal_wifi_poll_rx
    cmp     r0, #0
    beq     .Lwrp_z

    mov     r2, r0
    add     r0, sp, #24
    str     r0, [sp, #0]                    /* &tx_len */
    ldr     r0, =g_wifi_eth_rx
    str     r0, [sp, #4]
    add     r0, sp, #28
    str     r0, [sp, #8]                    /* &eth_len */
    mov     r0, r5
    ldr     r1, =g_wifi_rx802
    ldr     r3, =g_wifi_tx802
    bl      mc_wifi_handle_rx
    mov     r7, r0                          /* ev */

    ldr     r1, [sp, #24]
    cmp     r1, #0
    beq     .Lwrp_ev
    ldr     r0, =g_wifi_tx802
    bl      hal_wifi_tx_raw

.Lwrp_ev:
    cmp     r7, #1
    bne     .Lwrp_chk_en
    ldr     r0, =g_wifi_eth_tx
    str     r0, [sp, #0]
    add     r0, sp, #32
    str     r0, [sp, #4]                    /* &net_tx_len */
    ldr     r0, =g_wifi_app_rx
    str     r0, [sp, #8]
    add     r0, sp, #36
    str     r0, [sp, #12]                   /* &app_len */
    add     r0, sp, #40
    str     r0, [sp, #16]                   /* &app_sock */
    ldr     r0, =g_wifi_net
    ldr     r1, =g_wifi_eth_rx
    ldr     r2, [sp, #28]
    mov     r3, r4
    bl      mc_net_rx_eth
    mov     r7, r0

    ldr     r2, [sp, #32]
    cmp     r2, #0
    beq     .Lwrp_app
    ldr     r3, =1600
    str     r3, [sp, #0]
    mov     r0, r5
    ldr     r1, =g_wifi_eth_tx
    ldr     r3, =g_wifi_tx802
    bl      mc_wifi_wrap_data
    cmp     r0, #0
    beq     .Lwrp_app
    mov     r1, r0
    ldr     r0, =g_wifi_tx802
    bl      hal_wifi_tx_raw

.Lwrp_app:
    cmp     r7, #1
    bne     .Lwrp_ret
    ldr     r6, =g_wifi_app
    ldrb    r0, [r6, #WAPP_OFF_OTA_SOCK]
    ldr     r1, [sp, #40]
    cmp     r0, r1
    bne     .Lwrp_ret
    ldr     r0, =g_wifi_app_tx
    str     r0, [sp, #0]
    add     r0, sp, #44
    str     r0, [sp, #4]                    /* &rsp_len */
    ldr     r0, =g_wifi_eth_rx
    str     r0, [sp, #8]
    add     r0, sp, #48
    str     r0, [sp, #12]                   /* &chunk_len */
    mov     r0, r6
    ldr     r1, =g_wifi_app_rx
    ldr     r2, [sp, #36]
    mov     r3, r4
    bl      mc_wapp_ota_handle_http

    ldr     r3, [sp, #44]
    cmp     r3, #0
    beq     .Lwrp_ret
    ldr     r0, =g_wifi_eth_tx
    str     r0, [sp, #0]
    ldr     r0, =g_wifi_net
    ldr     r1, [sp, #40]
    ldr     r2, =g_wifi_app_tx
    bl      mc_tcp_send
    cmp     r0, #0
    beq     .Lwrp_ret
    mov     r2, r0
    ldr     r3, =1600
    str     r3, [sp, #0]
    mov     r0, r5
    ldr     r1, =g_wifi_eth_tx
    ldr     r3, =g_wifi_tx802
    bl      mc_wifi_wrap_data
    cmp     r0, #0
    beq     .Lwrp_ret
    mov     r1, r0
    ldr     r0, =g_wifi_tx802
    bl      hal_wifi_tx_raw
    b       .Lwrp_ret

.Lwrp_chk_en:
    cmp     r7, #2
    bne     .Lwrp_ret
    ldr     r0, =g_wifi_app
    ldr     r1, [r0, #WAPP_OFF_ESPNOW_RX]
    adds    r1, r1, #1
    str     r1, [r0, #WAPP_OFF_ESPNOW_RX]
.Lwrp_ret:
    mov     r0, r7
    b       .Lwrp_done
.Lwrp_z:
    movs    r0, #0
.Lwrp_done:
    add     sp, sp, #52
    pop     {r4-r7, pc}
    .size mc_wifi_rt_poll, .-mc_wifi_rt_poll

    .section .text.mc_wifi_rt_getters, "ax", %progbits
    .globl mc_wifi_rt_get_ip
    .thumb_func
    .type mc_wifi_rt_get_ip, %function
mc_wifi_rt_get_ip:
    ldr     r0, =g_wifi_net
    ldr     r0, [r0, #NET_OFF_IP]
    bx      lr
    .size mc_wifi_rt_get_ip, .-mc_wifi_rt_get_ip

    .globl mc_wifi_rt_get_state
    .thumb_func
    .type mc_wifi_rt_get_state, %function
mc_wifi_rt_get_state:
    ldr     r0, =g_wifi_mac
    ldrb    r0, [r0, #WIFI_OFF_STATE]
    bx      lr
    .size mc_wifi_rt_get_state, .-mc_wifi_rt_get_state

    .globl mc_wifi_rt_set_node
    .thumb_func
    .type mc_wifi_rt_set_node, %function
mc_wifi_rt_set_node:
    bx      lr
    .size mc_wifi_rt_set_node, .-mc_wifi_rt_set_node

    .section .text.mc_wifi_rt_cli, "ax", %progbits
    .globl mc_wifi_rt_cli
    .thumb_func
    .type mc_wifi_rt_cli, %function
mc_wifi_rt_cli:
    /* Stub on non-Wi-Fi nRF52840 ARM targets (returns 0 = unhandled) */
    movs    r0, #0
    bx      lr
    .size mc_wifi_rt_cli, .-mc_wifi_rt_cli
