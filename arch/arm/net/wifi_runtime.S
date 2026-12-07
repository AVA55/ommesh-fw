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

#include "meshcore_consts.inc"
#include "wifi_consts.inc"

    .weak hal_wifi_read_mac
    .weak hal_wifi_init
    .weak hal_wifi_set_channel
    .weak hal_wifi_set_bssid
    .weak hal_wifi_poll_rx
    .weak hal_wifi_tx_raw
    .weak hal_wifi_deinit
    .weak mc_ota_dispatch_active
    .weak mc_mcrs_handle_cmd
    .weak mc_timesync_note_set
    .weak g_node_state
    .weak g_rptr_mqtt_iata
    .weak g_rptr_mqtt_brokers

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
g_wifi_app_rx:  .space 1536
g_wifi_app_tx:  .space 1280
g_wifi_active:  .space 4
    .globl g_wifi_rx_cnt
g_wifi_rx_cnt:  .space 4
    .globl g_wifi_tx_cnt
g_wifi_tx_cnt:  .space 4
g_wifi_node_ptr:.space 4
g_wifi_sntp_applied: .space 4
g_wifi_mqtt_ms: .space 4
g_wifi_mqtt_st: .space 4
g_wifi_mqtt_sk: .space 4
g_wifi_mqtt_rx_ms:   .space 4
g_wifi_mqtt_conn_ms: .space 4
g_wifi_mqtt_st_ms:   .space 4
g_wifi_mqtt_tx_ms:   .space 4
g_wifi_mqtt_backoff: .space 4
g_wifi_mqtt_pkt_id:  .space 4
g_wifi_mqtt_st_due:  .space 4
    .globl g_wifi_mqtt_pub_cnt
g_wifi_mqtt_pub_cnt: .space 4
g_wifi_mqtt_nf:      .space 4
g_wifi_mqtt_rtx_len: .space 4
g_wifi_mqtt_rtx_seq: .space 4
g_wifi_mqtt_rtx_try: .space 4
g_wifi_mqtt_rtx:     .space 1280
g_wifi_mqtt_topic:   .space 96
g_wifi_mqtt_json:    .space 1152
g_mqtt_q_head:       .space 4
g_mqtt_q_tail:       .space 4
g_mqtt_q:            .space (8 * 264)
g_wifi_cid_buf: .space 24
g_wifi_usr_buf: .space 72
g_wifi_tf_rx:   .space 512
g_wifi_tf_host: .space 64
g_wifi_comp_rx: .space 512
g_wifi_comp_rx_len: .space 4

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

    movs    r1, #0
    ldr     r0, =g_wifi_sntp_applied; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_st;      str r1, [r0]
    ldr     r0, =g_wifi_mqtt_ms;      str r1, [r0]
    ldr     r0, =g_wifi_mqtt_backoff; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_st_due;  str r1, [r0]
    ldr     r0, =g_wifi_mqtt_pub_cnt; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_rtx_len; str r1, [r0]
    ldr     r0, =g_mqtt_q_head;       str r1, [r0]
    ldr     r0, =g_mqtt_q_tail;       str r1, [r0]
    ldr     r0, =g_wifi_mqtt_nf; ldr r1, =-115; str r1, [r0]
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

    movs    r1, #0
    ldr     r0, =g_wifi_sntp_applied; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_st;      str r1, [r0]
    ldr     r0, =g_wifi_mqtt_ms;      str r1, [r0]
    ldr     r0, =g_wifi_mqtt_backoff; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_st_due;  str r1, [r0]
    ldr     r0, =g_wifi_mqtt_pub_cnt; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_rtx_len; str r1, [r0]
    ldr     r0, =g_mqtt_q_head;       str r1, [r0]
    ldr     r0, =g_mqtt_q_tail;       str r1, [r0]
    ldr     r0, =g_wifi_mqtt_nf; ldr r1, =-115; str r1, [r0]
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
    cmp     r0, #DHCP_ST_BOUND
    bne     1f
    ldr     r0, =g_wifi_node_ptr; ldr r7, [r0]
    cbz     r7, .Lwrp_arm_dns
    ldr     r0, [r6, #NET_OFF_SNTP_EPOCH]
    cbz     r0, .Lwrp_arm_dns
    ldr     r1, =g_wifi_sntp_applied; ldr r2, [r1]
    cmp     r0, r2
    beq     .Lwrp_arm_dns
    str     r0, [r1]
    str     r0, [r7, #NODE_OFF_RTC_SEC]
    ldr     r2, =mc_timesync_note_set
    cbz     r2, .Lwrp_arm_dns
    mov     r0, r7
    movs    r1, #TIME_CLOCK_TRUSTED
    blx     r2
.Lwrp_arm_dns:
    ldr     r0, [r6, #NET_OFF_DNS_RESULT]
    cmp     r0, #0
    beq     .Lwrp_rx
    mov     r0, r4
    bl      _wrt_tf_poll
    cbnz    r0, .Lwrp_rx
    cbz     r7, .Lwrp_rx
    ldr     r0, [r6, #NET_OFF_SNTP_EPOCH]
    cbz     r0, .Lwrp_rx
    mov     r0, r7
    mov     r1, r4
    bl      _wrt_mqtt_poll
    b       .Lwrp_rx
1:  cmp     r0, #DHCP_ST_DISCOVER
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
    /* For TCP :5000 app data, let _wrt_comp_rx piggyback ACK on its PSH+ACK reply */
    cmp     r7, #1
    bne     .Lwrp_tx_eth
    ldr     r6, =g_wifi_app
    ldrb    r0, [r6, #WAPP_OFF_COMP_LISTEN_SOCK]
    ldr     r1, [sp, #40]
    cmp     r0, r1
    bne     .Lwrp_tx_eth
    mov     r0, r1
    ldr     r1, =g_wifi_app_rx
    ldr     r2, [sp, #36]
    bl      _wrt_comp_rx
    cmp     r0, #0
    bne     .Lwrp_ret
    ldr     r2, [sp, #32]
    cmp     r2, #0
    beq     .Lwrp_ret
    ldr     r3, =1600; str r3, [sp, #0]
    mov     r0, r5; ldr r1, =g_wifi_eth_tx; ldr r3, =g_wifi_tx802
    bl      mc_wifi_wrap_data
    cmp     r0, #0; beq .Lwrp_ret
    mov     r1, r0; ldr r0, =g_wifi_tx802; bl hal_wifi_tx_raw
    b       .Lwrp_ret
.Lwrp_tx_eth:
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
    cmp     r7, #2
    bne     .Lwrp_app_d
    ldr     r0, =g_wifi_mqtt_st; ldr r1, [r0]
    cbz     r1, .Lwrp_cl_comp
    ldr     r0, =g_wifi_mqtt_sk; ldr r1, [r0]
    ldr     r2, [sp, #40]
    cmp     r1, r2
    bne     .Lwrp_cl_comp
    mov     r0, r4; ldr r1, =10000; bl _wrt_mqtt_drop
    b       .Lwrp_ret
.Lwrp_cl_comp:
    ldr     r6, =g_wifi_app
    ldrb    r0, [r6, #WAPP_OFF_COMP_LISTEN_SOCK]
    ldr     r1, [sp, #40]
    cmp     r0, r1
    bne     .Lwrp_ret
    ldr     r0, =g_wifi_comp_rx_len
    movs    r1, #0
    str     r1, [r0]
    ldr     r0, =g_wifi_net
    movw    r1, #TCP_PORT_COMPANION
    movs    r2, #TCP_ROLE_COMPANION
    bl      mc_tcp_listen
    strb    r0, [r6, #WAPP_OFF_COMP_LISTEN_SOCK]
    b       .Lwrp_ret
.Lwrp_app_d:
    cmp     r7, #1
    bne     .Lwrp_ret
    ldr     r0, =g_wifi_mqtt_st; ldr r1, [r0]
    cbz     r1, .Lwrp_app_tf
    ldr     r0, =g_wifi_mqtt_sk; ldr r2, [r0]
    ldr     r3, [sp, #40]
    cmp     r2, r3
    bne     .Lwrp_app_tf
    cmp     r1, #3
    beq     .Lwrp_mq_rx_up
    cmp     r1, #2
    bne     .Lwrp_ret
    ldr     r0, =g_wifi_app_rx; ldr r1, [sp, #36]; bl mc_wapp_mqtt_check_connack
    cbz     r0, .Lwrp_mq_refused
    movs    r1, #3; ldr r0, =g_wifi_mqtt_st; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_rx_ms;   str r4, [r0]
    ldr     r0, =g_wifi_mqtt_conn_ms; str r4, [r0]
    ldr     r0, =g_wifi_mqtt_st_ms;   str r4, [r0]
    ldr     r0, =g_wifi_mqtt_ms;      str r4, [r0]
    movs    r1, #0
    ldr     r0, =g_wifi_mqtt_tx_ms;   str r1, [r0]
    ldr     r0, =g_wifi_mqtt_backoff; str r1, [r0]
    movs    r1, #1
    ldr     r0, =g_wifi_mqtt_st_due;  str r1, [r0]
    ldr     r0, =g_wifi_mqtt_pkt_id;  str r1, [r0]
    b       .Lwrp_ret
.Lwrp_mq_refused:
    mov     r0, r4; ldr r1, =10000; bl _wrt_mqtt_drop
    b       .Lwrp_ret
.Lwrp_mq_rx_up:
    ldr     r0, =g_wifi_mqtt_rx_ms; str r4, [r0]
    b       .Lwrp_ret
.Lwrp_app_tf:
    ldr     r6, =g_wifi_app
    ldrb    r0, [r6, #WAPP_OFF_TF_STATE]
    cmp     r0, #3
    bne     .Lwrp_app_comp
    ldrb    r0, [r6, #WAPP_OFF_TF_SOCK]
    ldr     r1, [sp, #40]
    cmp     r0, r1
    bne     .Lwrp_app_comp
    ldr     r0, =g_wifi_app_rx
    ldr     r1, [sp, #36]
    bl      _wrt_tf_rx
    b       .Lwrp_ret
.Lwrp_app_comp:
    ldrb    r0, [r6, #WAPP_OFF_COMP_LISTEN_SOCK]
    ldr     r1, [sp, #40]
    cmp     r0, r1
    bne     .Lwrp_app_ota
    mov     r0, r1
    ldr     r1, =g_wifi_app_rx
    ldr     r2, [sp, #36]
    bl      _wrt_comp_rx
    b       .Lwrp_ret
.Lwrp_app_ota:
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
    ldr     r1, =g_wifi_node_ptr
    str     r0, [r1]
    bx      lr
    .size mc_wifi_rt_set_node, .-mc_wifi_rt_set_node

/* ============================================================================
 * MQTT Observer Publisher Queue & Session FSM (nw.ommesh.ru, Tri-ISA Parity)
 * ============================================================================ */
    .section .rodata.wifi_mqtt, "a", %progbits
.Larm_hex:      .ascii "0123456789ABCDEF"
.Larm_om_cid:   .ascii "mqtt_ommesh-"
.Larm_om_usr:   .ascii "v1_"
.Larm_om_pkt:   .asciz "packets"
.Larm_om_st:    .asciz "status"

    .section .text.mc_wifi_rt_mqtt, "ax", %progbits
    .globl mc_wifi_rt_mqtt_push
    .thumb_func
    .type mc_wifi_rt_mqtt_push, %function
mc_wifi_rt_mqtt_push:
    /* r0=raw, r1=raw_len, r2=rx_meta -> 1 queued, 0 dropped */
    push    {r4-r7, lr}
    ldr     r3, =g_wifi_active; ldr r3, [r3]; cbz r3, .Lmqp_no
    cbz     r0, .Lmqp_no
    cbz     r1, .Lmqp_no
    cmp     r1, #255; bhi .Lmqp_no
    ldr     r3, =g_mqtt_q_tail; ldr r4, [r3]
    adds    r5, r4, #1; and r5, r5, #7
    ldr     r6, =g_mqtt_q_head; ldr r6, [r6]
    cmp     r5, r6; beq .Lmqp_no
    lsls    r6, r4, #8; add r6, r6, r4, lsl #3
    ldr     r7, =g_mqtt_q; add r6, r7, r6
    strh    r1, [r6, #0]
    str     r2, [r6, #4]
    adds    r7, r6, #8
    movs    r4, #0
1:  cmp     r4, r1; bhs 2f
    ldrb    r2, [r0, r4]; strb r2, [r7, r4]
    adds    r4, r4, #1; b 1b
2:  str     r5, [r3]
    movs    r0, #1; pop {r4-r7, pc}
.Lmqp_no:
    movs    r0, #0; pop {r4-r7, pc}
    .size mc_wifi_rt_mqtt_push, .-mc_wifi_rt_mqtt_push

    .globl mc_wifi_rt_mqtt_request_status
    .thumb_func
    .type mc_wifi_rt_mqtt_request_status, %function
mc_wifi_rt_mqtt_request_status:
    ldr     r0, =g_wifi_mqtt_st_due; movs r1, #1; str r1, [r0]; bx lr
    .size mc_wifi_rt_mqtt_request_status, .-mc_wifi_rt_mqtt_request_status

    .globl mc_wifi_rt_set_noise_floor
    .thumb_func
    .type mc_wifi_rt_set_noise_floor, %function
mc_wifi_rt_set_noise_floor:
    ldr     r1, =g_wifi_mqtt_nf; str r0, [r1]; bx lr
    .size mc_wifi_rt_set_noise_floor, .-mc_wifi_rt_set_noise_floor

    .thumb_func
    .type _wrt_mqtt_enabled, %function
_wrt_mqtt_enabled:
    ldr     r0, =g_rptr_mqtt_brokers
    cmp     r0, #0; beq .Lme_iata
    ldr     r1, [r0]; tst r1, #0x08; beq .Lme_off
.Lme_iata:
    ldr     r0, =g_rptr_mqtt_iata
    cmp     r0, #0; beq .Lme_on
    ldrb    r1, [r0, #0]; cmp r1, #'U'; bne .Lme_on
    ldrb    r1, [r0, #1]; cmp r1, #'N'; bne .Lme_on
    ldrb    r1, [r0, #2]; cmp r1, #'S'; bne .Lme_on
    ldrb    r1, [r0, #3]; cmp r1, #'E'; bne .Lme_on
    ldrb    r1, [r0, #4]; cmp r1, #'T'; bne .Lme_on
    ldrb    r1, [r0, #5]; cbz r1, .Lme_off
.Lme_on:
    movs    r0, #1; bx lr
.Lme_off:
    movs    r0, #0; bx lr
    .size _wrt_mqtt_enabled, .-_wrt_mqtt_enabled

    .thumb_func
    .type _wrt_mqtt_drop, %function
_wrt_mqtt_drop:
    /* r0=now_ms, r1=backoff_ms */
    ldr     r2, =g_wifi_mqtt_sk; ldr r2, [r2]
    cmp     r2, #TCPSOCK_MAX; bhs 1f
    lsls    r2, r2, #6; add r2, r2, #NET_OFF_SOCKS; ldr r3, =g_wifi_net; add r2, r3, r2
    movs    r3, #0; strb r3, [r2, #TCP_OFF_STATE]
1:  movs    r3, #0
    ldr     r2, =g_wifi_mqtt_st;      str r3, [r2]
    ldr     r2, =g_wifi_mqtt_rtx_len; str r3, [r2]
    ldr     r2, =g_wifi_mqtt_ms;      str r0, [r2]
    ldr     r2, =g_wifi_mqtt_backoff; str r1, [r2]
    bx      lr
    .size _wrt_mqtt_drop, .-_wrt_mqtt_drop

    .thumb_func
    .type _wrt_mqtt_publish, %function
_wrt_mqtt_publish:
    /* r0=node, r1=leaf_cstr, r2=json, r3=json_len, [sp,#0]=retain, [sp,#4]=now_ms -> 1/0 */
    push    {r4-r7, lr}
    ldr     r6, [sp, #20]                   /* retain */
    ldr     r7, [sp, #24]                   /* now_ms */
    sub     sp, sp, #12
    cmp     r3, #0
    beq     .Lmp_fail
    mov     r4, r2; mov r5, r3
    movs    r2, #96; str r2, [sp, #0]
    mov     r2, r1
    add     r1, r0, #NODE_OFF_PUB_KEY
    ldr     r0, =g_rptr_mqtt_iata
    ldr     r3, =g_wifi_mqtt_topic
    bl      mc_mqtt_format_topic
    cmp     r0, #0
    beq     .Lmp_fail
    ldr     r0, =g_wifi_mqtt_pkt_id; ldr r1, [r0]
    adds    r1, r1, #1; uxth r1, r1; cmp r1, #0; it eq; moveq r1, #1
    str     r1, [r0]
    /* ARM flags_id = (pkt_id<<16) | (retain<<2) | (qos=1<<0) */
    lsls    r3, r1, #16
    orr     r3, r3, #1
    orr     r3, r3, r6, lsl #2
    ldr     r0, =g_wifi_mqtt_rtx; str r0, [sp, #0]
    ldr     r0, =1280;            str r0, [sp, #4]
    ldr     r0, =g_wifi_mqtt_topic
    mov     r1, r4
    mov     r2, r5
    bl      mc_mqtt_encode_publish
    cbz     r0, .Lmp_fail
    mov     r2, r0
    ldr     r0, =g_wifi_mqtt_sk; ldr r0, [r0]
    lsls    r1, r0, #6; add r1, r1, #NET_OFF_SOCKS; ldr r3, =g_wifi_net; add r1, r3, r1
    ldr     r3, [r1, #TCP_OFF_SND_NXT]
    ldr     r1, =g_wifi_mqtt_rtx_seq; str r3, [r1]
    ldr     r1, =g_wifi_mqtt_rtx_len; str r2, [r1]
    movs    r3, #0; ldr r1, =g_wifi_mqtt_rtx_try; str r3, [r1]
    ldr     r1, =g_wifi_mqtt_rtx
    bl      _wrt_tcp_tx
    ldr     r0, =g_wifi_mqtt_pub_cnt; ldr r1, [r0]; adds r1, r1, #1; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_ms;    str r7, [r0]
    ldr     r0, =g_wifi_mqtt_tx_ms; str r7, [r0]
    movs    r0, #1; b .Lmp_ret
.Lmp_fail:
    movs    r0, #0
.Lmp_ret:
    add     sp, sp, #12
    pop     {r4-r7, pc}
    .size _wrt_mqtt_publish, .-_wrt_mqtt_publish

    .thumb_func
    .type _wrt_mqtt_poll, %function
_wrt_mqtt_poll:
    /* r0=node, r1=now_ms */
    push    {r4-r8, lr}
    sub     sp, sp, #16
    mov     r4, r0                          /* node */
    mov     r5, r1                          /* now_ms */
    bl      _wrt_mqtt_enabled
    cmp     r0, #0
    beq     .Lmpo_ret
    ldr     r0, =g_wifi_mqtt_st; ldr r6, [r0]
    cbnz    r6, .Lmpo_st1

    /* State 0 -> backoff, then TCP connect to nw.ommesh.ru:1883 */
    ldr     r0, =g_wifi_mqtt_backoff; ldr r1, [r0]
    cbz     r1, .Lmpo_dial
    ldr     r0, =g_wifi_mqtt_ms; ldr r2, [r0]; subs r2, r5, r2
    cmp     r2, r1; blo .Lmpo_ret
.Lmpo_dial:
    ldr     r0, =g_wifi_eth_tx; str r0, [sp, #0]
    add     r0, sp, #8;         str r0, [sp, #4]
    ldr     r0, =g_wifi_net; ldr r1, [r0, #NET_OFF_DNS_RESULT]
    ldr     r2, =TCP_PORT_MQTT; movs r3, #TCP_ROLE_MQTT1
    bl      mc_tcp_connect
    cmp     r0, #0; blt .Lmpo_ret
    ldr     r1, =g_wifi_mqtt_sk; str r0, [r1]
    movs    r1, #1; ldr r2, =g_wifi_mqtt_st; str r1, [r2]
    ldr     r2, =g_wifi_mqtt_ms; str r5, [r2]
    ldr     r2, [sp, #8]; cmp r2, #0; beq .Lmpo_ret
    ldr     r0, =1600; str r0, [sp, #0]
    ldr     r0, =g_wifi_mac; ldr r1, =g_wifi_eth_tx; ldr r3, =g_wifi_tx802
    bl      mc_wifi_wrap_data
    cmp     r0, #0; beq .Lmpo_ret
    mov     r1, r0; ldr r0, =g_wifi_tx802; bl hal_wifi_tx_raw
    b       .Lmpo_ret

.Lmpo_st1:
    cmp     r6, #1; bne .Lmpo_st2
    ldr     r0, =g_wifi_mqtt_sk; ldr r7, [r0]
    lsls    r1, r7, #6; add r1, r1, #NET_OFF_SOCKS; ldr r2, =g_wifi_net; add r1, r2, r1
    ldrb    r0, [r1, #TCP_OFF_STATE]
    cmp     r0, #TCP_ST_ESTABLISHED; beq .Lmpo_conn
    cbz     r0, .Lmpo_drop10
    ldr     r0, =g_wifi_mqtt_ms; ldr r1, [r0]; subs r1, r5, r1
    ldr     r2, =5000; cmp r1, r2; blo .Lmpo_ret
.Lmpo_drop10:
    mov     r0, r5; ldr r1, =10000; bl _wrt_mqtt_drop
    b       .Lmpo_ret

.Lmpo_conn:
    /* cid="mqtt_ommesh-<6hex>" + NUL, usr="v1_<64hex>" + NUL */
    ldr     r0, =g_wifi_cid_buf; ldr r1, =.Larm_om_cid; movs r2, #0
1:  cmp     r2, #12; bhs 2f
    ldrb    r3, [r1, r2]; strb r3, [r0, r2]; adds r2, r2, #1; b 1b
2:  adds    r0, r0, #12; add r1, r4, #NODE_OFF_PUB_KEY; ldr r8, =.Larm_hex; movs r2, #0
3:  cmp     r2, #3; bhs 4f
    ldrb    r3, [r1, r2]
    lsrs    r6, r3, #4; ldrb r6, [r8, r6]; strb r6, [r0], #1
    and     r6, r3, #0xF; ldrb r6, [r8, r6]; strb r6, [r0], #1
    adds    r2, r2, #1; b 3b
4:  movs    r3, #0; strb r3, [r0]
    ldr     r0, =g_wifi_usr_buf; ldr r1, =.Larm_om_usr
    ldrb    r3, [r1, #0]; strb r3, [r0, #0]
    ldrb    r3, [r1, #1]; strb r3, [r0, #1]
    ldrb    r3, [r1, #2]; strb r3, [r0, #2]
    adds    r0, r0, #3; add r1, r4, #NODE_OFF_PUB_KEY; movs r2, #0
5:  cmp     r2, #32; bhs 6f
    ldrb    r3, [r1, r2]
    lsrs    r6, r3, #4; ldrb r6, [r8, r6]; strb r6, [r0], #1
    and     r6, r3, #0xF; ldrb r6, [r8, r6]; strb r6, [r0], #1
    adds    r2, r2, #1; b 5b
6:  movs    r3, #0; strb r3, [r0]
    /* JWT -> g_wifi_app_rx + NUL */
    ldr     r0, =g_wifi_app_rx; str r0, [sp, #0]
    ldr     r0, =444;           str r0, [sp, #4]
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r4, #NODE_OFF_PUB_KEY
    ldr     r2, =.Lwrt_om_host
    ldr     r3, [r4, #NODE_OFF_RTC_SEC]
    bl      mc_jwt_build_ed25519
    cmp     r0, #0; beq .Lmpo_ret
    ldr     r1, =g_wifi_app_rx; movs r2, #0; strb r2, [r1, r0]
    /* ARM mc_mqtt_encode_connect(cid_cstr, user_cstr, pass_cstr, keepalive, out, cap) */
    ldr     r0, =g_wifi_app_tx; str r0, [sp, #0]
    ldr     r0, =1280;          str r0, [sp, #4]
    ldr     r0, =g_wifi_cid_buf
    ldr     r1, =g_wifi_usr_buf
    ldr     r2, =g_wifi_app_rx
    movs    r3, #30
    bl      mc_mqtt_encode_connect
    cmp     r0, #0; beq .Lmpo_ret
    mov     r2, r0; mov r0, r7; ldr r1, =g_wifi_app_tx; bl _wrt_tcp_tx
    movs    r0, #2; ldr r1, =g_wifi_mqtt_st; str r0, [r1]
    ldr     r1, =g_wifi_mqtt_ms; str r5, [r1]
    b       .Lmpo_ret

.Lmpo_st2:
    cmp     r6, #2; bne .Lmpo_st3
    ldr     r0, =g_wifi_mqtt_ms; ldr r1, [r0]; subs r1, r5, r1
    ldr     r2, =8000; cmp r1, r2; blo .Lmpo_ret
    b       .Lmpo_drop10

.Lmpo_st3:
    cmp     r6, #3; bne .Lmpo_ret
    ldr     r0, =g_wifi_mqtt_sk; ldr r7, [r0]
    cmp     r7, #TCPSOCK_MAX; bhs .Lmpo_drop10
    lsls    r1, r7, #6; add r1, r1, #NET_OFF_SOCKS; ldr r2, =g_wifi_net; add r8, r2, r1
    ldrb    r0, [r8, #TCP_OFF_STATE]
    cmp     r0, #TCP_ST_ESTABLISHED; bne .Lmpo_drop10
    /* Stop-and-Wait TCP ARQ */
    ldr     r0, =g_wifi_mqtt_rtx_len; ldr r2, [r0]
    cbz     r2, .Lmpo_arq_ok
    ldr     r1, [r8, #TCP_OFF_SND_UNA]
    ldr     r3, [r8, #TCP_OFF_SND_NXT]
    cmp     r1, r3; bne .Lmpo_arq_wait
    movs    r1, #0; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_rx_ms; str r5, [r0]
    b       .Lmpo_arq_ok
.Lmpo_arq_wait:
    ldr     r0, =g_wifi_mqtt_tx_ms; ldr r1, [r0]; subs r1, r5, r1
    ldr     r3, =600; cmp r1, r3; blo .Lmpo_ret
    ldr     r0, =g_wifi_mqtt_rtx_try; ldr r1, [r0]; adds r1, r1, #1; str r1, [r0]
    cmp     r1, #6; bhs .Lmpo_cl_drop
    ldr     r0, =g_wifi_mqtt_rtx_seq; ldr r1, [r0]; str r1, [r8, #TCP_OFF_SND_NXT]
    mov     r0, r7; ldr r1, =g_wifi_mqtt_rtx; bl _wrt_tcp_tx
    ldr     r0, =g_wifi_mqtt_tx_ms; str r5, [r0]
    b       .Lmpo_ret
.Lmpo_arq_ok:
    ldr     r0, =g_wifi_mqtt_rx_ms; ldr r1, [r0]; subs r1, r5, r1
    ldr     r2, =65000; cmp r1, r2; bhs .Lmpo_cl_drop
    ldr     r0, =g_wifi_mqtt_conn_ms; ldr r1, [r0]; subs r1, r5, r1
    ldr     r2, =3000000; cmp r1, r2; bhs .Lmpo_refresh
    ldr     r0, =g_wifi_mqtt_st_due; ldr r1, [r0]
    cbnz    r1, .Lmpo_do_st
    ldr     r0, =g_wifi_mqtt_st_ms; ldr r1, [r0]; subs r1, r5, r1
    ldr     r2, =300000; cmp r1, r2; blo .Lmpo_chk_q
.Lmpo_do_st:
    movs    r1, #0; ldr r0, =g_wifi_mqtt_st_due; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_st_ms; str r5, [r0]
    ldr     r0, =g_wifi_mqtt_json; str r0, [sp, #0]
    ldr     r0, =1152;             str r0, [sp, #4]
    mov     r0, r4; movs r1, #0
    ldr     r2, =g_wifi_mqtt_nf; ldr r2, [r2]
    movs    r3, #1
    bl      mc_mqtt_format_status_json
    mov     r3, r0
    movs    r0, #1; str r0, [sp, #0]
    str     r5, [sp, #4]
    mov     r0, r4; ldr r1, =.Larm_om_st; ldr r2, =g_wifi_mqtt_json
    bl      _wrt_mqtt_publish
    b       .Lmpo_ret
.Lmpo_chk_q:
    ldr     r0, =g_mqtt_q_head; ldr r1, [r0]
    ldr     r2, =g_mqtt_q_tail; ldr r3, [r2]
    cmp     r1, r3; beq .Lmpo_chk_ping
    ldr     r2, =g_wifi_mqtt_tx_ms; ldr r3, [r2]
    cbz     r3, .Lmpo_pop
    subs    r3, r5, r3; cmp r3, #40; blo .Lmpo_ret
.Lmpo_pop:
    lsls    r2, r1, #8; add r2, r2, r1, lsl #3
    ldr     r3, =g_mqtt_q; add r6, r3, r2
    adds    r1, r1, #1; and r1, r1, #7; str r1, [r0]
    ldr     r0, =g_wifi_mqtt_json; str r0, [sp, #0]
    ldr     r0, =1152;             str r0, [sp, #4]
    mov     r0, r4
    adds    r1, r6, #8
    ldrh    r2, [r6, #0]
    ldr     r3, [r6, #4]
    bl      mc_mqtt_format_packet_json
    mov     r3, r0
    movs    r0, #0; str r0, [sp, #0]
    str     r5, [sp, #4]
    mov     r0, r4; ldr r1, =.Larm_om_pkt; ldr r2, =g_wifi_mqtt_json
    bl      _wrt_mqtt_publish
    b       .Lmpo_ret
.Lmpo_chk_ping:
    ldr     r0, =g_wifi_mqtt_ms; ldr r1, [r0]; subs r1, r5, r1
    ldr     r2, =22000; cmp r1, r2; blo .Lmpo_ret
    str     r5, [r0]
    ldr     r0, =g_wifi_mqtt_rtx; bl mc_wapp_mqtt_build_pingreq
    mov     r2, r0
    ldr     r3, [r8, #TCP_OFF_SND_NXT]
    ldr     r0, =g_wifi_mqtt_rtx_seq; str r3, [r0]
    ldr     r0, =g_wifi_mqtt_rtx_len; str r2, [r0]
    movs    r3, #0; ldr r0, =g_wifi_mqtt_rtx_try; str r3, [r0]
    mov     r0, r7; ldr r1, =g_wifi_mqtt_rtx; bl _wrt_tcp_tx
    ldr     r0, =g_wifi_mqtt_tx_ms; str r5, [r0]
    b       .Lmpo_ret
.Lmpo_refresh:
    ldr     r0, =g_wifi_net; mov r1, r7; ldr r2, =g_wifi_eth_tx; bl mc_tcp_close
    cbz     r0, 7f
    mov     r2, r0; ldr r0, =1600; str r0, [sp, #0]
    ldr     r0, =g_wifi_mac; ldr r1, =g_wifi_eth_tx; ldr r3, =g_wifi_tx802; bl mc_wifi_wrap_data
    cbz     r0, 7f
    mov     r1, r0; ldr r0, =g_wifi_tx802; bl hal_wifi_tx_raw
7:  mov     r0, r5; movs r1, #0; bl _wrt_mqtt_drop
    b       .Lmpo_ret
.Lmpo_cl_drop:
    ldr     r0, =g_wifi_net; mov r1, r7; ldr r2, =g_wifi_eth_tx; bl mc_tcp_close
    cmp     r0, #0; beq .Lmpo_drop10
    mov     r2, r0; ldr r0, =1600; str r0, [sp, #0]
    ldr     r0, =g_wifi_mac; ldr r1, =g_wifi_eth_tx; ldr r3, =g_wifi_tx802; bl mc_wifi_wrap_data
    cmp     r0, #0; beq .Lmpo_drop10
    mov     r1, r0; ldr r0, =g_wifi_tx802; bl hal_wifi_tx_raw
    b       .Lmpo_drop10
.Lmpo_ret:
    add     sp, sp, #16
    pop     {r4-r8, pc}
    .size _wrt_mqtt_poll, .-_wrt_mqtt_poll

    .section .text.mc_wifi_rt_cli, "ax", %progbits
    .globl mc_wifi_rt_cli
    .thumb_func
    .type mc_wifi_rt_cli, %function
mc_wifi_rt_cli:
    /* Stub on non-Wi-Fi nRF52840 ARM targets (returns 0 = unhandled) */
    movs    r0, #0
    bx      lr
    .size mc_wifi_rt_cli, .-mc_wifi_rt_cli

/* ============================================================================
 * HTTP TimeFetch Client Transport (Tri-ISA Parity with RV32 & Xtensa)
 * ============================================================================ */
    .section .rodata.wifi_tf, "a", %progbits
.Lwrt_om_host:
    .asciz "nw.ommesh.ru"

    .section .text.mc_wifi_rt_timefetch, "ax", %progbits
    .globl mc_wifi_rt_timefetch_online
    .thumb_func
    .type mc_wifi_rt_timefetch_online, %function
mc_wifi_rt_timefetch_online:
    ldr     r0, =g_wifi_active; ldr r0, [r0]; cbz r0, .Ltfon_0
    ldr     r0, =g_wifi_mac; ldrb r0, [r0, #WIFI_OFF_STATE]; cmp r0, #WIFI_ST_CONNECTED; bne .Ltfon_0
    ldr     r0, =g_wifi_net; ldrb r1, [r0, #NET_OFF_DHCP_STATE]; cmp r1, #DHCP_ST_BOUND; bne .Ltfon_0
    ldr     r1, [r0, #NET_OFF_DNS_RESULT]; cbz r1, .Ltfon_0
    movs    r0, #1; bx lr
.Ltfon_0:
    movs    r0, #0; bx lr
    .size mc_wifi_rt_timefetch_online, .-mc_wifi_rt_timefetch_online

    .globl mc_wifi_rt_timefetch_start
    .thumb_func
    .type mc_wifi_rt_timefetch_start, %function
mc_wifi_rt_timefetch_start:
    /* r0=nonce8, r1=server_cstr -> 1 ok, 0 busy/offline */
    push    {r4-r7, lr}
    mov     r4, r0
    mov     r5, r1
    bl      mc_wifi_rt_timefetch_online
    cmp     r0, #0
    beq     .Ltfs_no
    ldr     r6, =g_wifi_app
    ldrb    r0, [r6, #WAPP_OFF_TF_STATE]
    cmp     r0, #0
    bne     .Ltfs_no
    movs    r0, #0
1:  ldrb    r1, [r4, r0]
    adds    r2, r0, #WAPP_OFF_TF_NONCE
    strb    r1, [r6, r2]
    adds    r0, r0, #1
    cmp     r0, #8
    blo     1b

    ldr     r7, =g_wifi_tf_host
    movs    r3, #TCP_PORT_HTTP
    movs    r0, #0
    cbz     r5, .Ltfs_def_h
2:  cmp     r0, #63
    bhs     .Ltfs_h_end
    ldrb    r1, [r5, r0]
    cbz     r1, .Ltfs_h_end
    cmp     r1, #':'
    beq     .Ltfs_port
    strb    r1, [r7, r0]
    adds    r0, r0, #1
    b       2b
.Ltfs_port:
    movs    r1, #0
    strb    r1, [r7, r0]
    adds    r2, r5, r0
    adds    r2, r2, #1
    movs    r1, #0
3:  ldrb    r12, [r2], #1
    subs    r12, r12, #'0'
    cmp     r12, #9
    bhi     4f
    add     r1, r1, r1, lsl #2
    lsls    r1, r1, #1
    adds    r1, r1, r12
    b       3b
4:  cbz     r1, .Ltfs_chk_h
    movw    r12, #65535
    cmp     r1, r12
    bhi     .Ltfs_chk_h
    mov     r3, r1
    b       .Ltfs_chk_h
.Ltfs_h_end:
    movs    r1, #0
    strb    r1, [r7, r0]
.Ltfs_chk_h:
    cbnz    r0, .Ltfs_go
.Ltfs_def_h:
    ldr     r1, =.Lwrt_om_host
5:  ldrb    r2, [r1], #1
    strb    r2, [r7], #1
    cmp     r2, #0
    bne     5b
.Ltfs_go:
    ldr     r0, =g_wifi_net; ldr r0, [r0, #NET_OFF_DNS_RESULT]
    str     r0, [r6, #WAPP_OFF_TF_IP]
    str     r3, [r6, #WAPP_OFF_TF_PORT]
    movs    r0, #0xFF; strb r0, [r6, #WAPP_OFF_TF_SOCK]
    movs    r0, #0; strh r0, [r6, #WAPP_OFF_TF_RX_LEN]; str r0, [r6, #WAPP_OFF_TF_START_MS]
    movs    r0, #1; strb r0, [r6, #WAPP_OFF_TF_STATE]
    movs    r0, #1
    pop     {r4-r7, pc}
.Ltfs_no:
    movs    r0, #0
    pop     {r4-r7, pc}
    .size mc_wifi_rt_timefetch_start, .-mc_wifi_rt_timefetch_start

    .globl mc_wifi_rt_timefetch_take
    .thumb_func
    .type mc_wifi_rt_timefetch_take, %function
mc_wifi_rt_timefetch_take:
    push    {r4, lr}
    ldr     r4, =g_wifi_app
    ldrb    r2, [r4, #WAPP_OFF_TF_STATE]
    cmp     r2, #4; beq .Ltft_ok
    cmp     r2, #5; beq .Ltft_err
    movs    r0, #0; pop {r4, pc}
.Ltft_ok:
    movs    r2, #0
1:  adds    r3, r2, #WAPP_OFF_TF_NONCE; ldrb r3, [r4, r3]
    strb    r3, [r0, r2]; adds r2, r2, #1; cmp r2, #8; blo 1b
    movs    r2, #0
2:  adds    r3, r2, #WAPP_OFF_TF_TOKEN; ldrb r3, [r4, r3]
    strb    r3, [r1, r2]; adds r2, r2, #1; cmp r2, #85; blo 2b
    movs    r2, #0; strb r2, [r4, #WAPP_OFF_TF_STATE]
    movs    r0, #1; pop {r4, pc}
.Ltft_err:
    movs    r2, #0
3:  adds    r3, r2, #WAPP_OFF_TF_NONCE; ldrb r3, [r4, r3]
    strb    r3, [r0, r2]; adds r2, r2, #1; cmp r2, #8; blo 3b
    movs    r2, #0; strb r2, [r4, #WAPP_OFF_TF_STATE]
    mvn     r0, #0; pop {r4, pc}
    .size mc_wifi_rt_timefetch_take, .-mc_wifi_rt_timefetch_take

    .thumb_func
    .type _wrt_tf_poll, %function
_wrt_tf_poll:
    push    {r4-r7, lr}
    sub     sp, sp, #20                     /* 20+20=40 (8B): sp+0..7 args, sp+12=eth_len */
    mov     r4, r0
    ldr     r5, =g_wifi_app
    ldrb    r0, [r5, #WAPP_OFF_TF_STATE]
    cmp     r0, #1; beq .Ltfp_start
    cmp     r0, #2; beq .Ltfp_conn
    cmp     r0, #3; beq .Ltfp_wait
    b       .Ltfp_ret0

.Ltfp_start:
    ldr     r0, =g_wifi_eth_tx; str r0, [sp, #0]
    add     r0, sp, #12;        str r0, [sp, #4]
    ldr     r0, =g_wifi_net
    ldr     r1, [r5, #WAPP_OFF_TF_IP]
    ldr     r2, [r5, #WAPP_OFF_TF_PORT]
    movs    r3, #TCP_ROLE_TIMEFETCH
    bl      mc_tcp_connect
    cmp     r0, #0
    blt     .Ltfp_fail
    strb    r0, [r5, #WAPP_OFF_TF_SOCK]
    str     r4, [r5, #WAPP_OFF_TF_START_MS]
    movs    r0, #0; strh r0, [r5, #WAPP_OFF_TF_RX_LEN]
    movs    r0, #2; strb r0, [r5, #WAPP_OFF_TF_STATE]
    ldr     r2, [sp, #12]; cmp r2, #0; beq .Ltfp_ret0
    ldr     r3, =1600; str r3, [sp, #0]
    ldr     r0, =g_wifi_mac; ldr r1, =g_wifi_eth_tx; ldr r3, =g_wifi_tx802
    bl      mc_wifi_wrap_data
    cmp     r0, #0; beq .Ltfp_ret0
    mov     r1, r0; ldr r0, =g_wifi_tx802; bl hal_wifi_tx_raw
    movs    r0, #1; b .Ltfp_exit

.Ltfp_conn:
    ldr     r0, [r5, #WAPP_OFF_TF_START_MS]; subs r0, r4, r0
    ldr     r1, =8000; cmp r0, r1; bhs .Ltfp_to
    ldrb    r6, [r5, #WAPP_OFF_TF_SOCK]
    ldr     r7, =g_wifi_net
    adds    r7, r7, #NET_OFF_SOCKS
    add     r7, r7, r6, lsl #6
    ldrb    r0, [r7, #TCP_OFF_STATE]
    cmp     r0, #0; beq .Ltfp_fail
    cmp     r0, #TCP_ST_ESTABLISHED; bne .Ltfp_ret0
    ldr     r1, =g_wifi_tf_host; movs r2, #0
1:  ldrb    r0, [r1, r2]; cbz r0, 2f; adds r2, r2, #1; b 1b
2:  adds    r0, r5, #WAPP_OFF_TF_NONCE
    ldr     r3, =g_wifi_app_tx
    bl      mc_wapp_timefetch_build_req
    mov     r3, r0
    ldr     r0, =g_wifi_eth_tx; str r0, [sp, #0]
    ldr     r0, =g_wifi_net; mov r1, r6; ldr r2, =g_wifi_app_tx
    bl      mc_tcp_send
    movs    r1, #3; strb r1, [r5, #WAPP_OFF_TF_STATE]
    cmp     r0, #0; beq .Ltfp_ret0
    mov     r2, r0
    ldr     r3, =1600; str r3, [sp, #0]
    ldr     r0, =g_wifi_mac; ldr r1, =g_wifi_eth_tx; ldr r3, =g_wifi_tx802
    bl      mc_wifi_wrap_data
    cmp     r0, #0; beq .Ltfp_ret0
    mov     r1, r0; ldr r0, =g_wifi_tx802; bl hal_wifi_tx_raw
    movs    r0, #1; b .Ltfp_exit

.Ltfp_wait:
    ldr     r0, [r5, #WAPP_OFF_TF_START_MS]; subs r0, r4, r0
    ldr     r1, =8000; cmp r0, r1; bhs .Ltfp_to
    ldrb    r6, [r5, #WAPP_OFF_TF_SOCK]
    ldr     r7, =g_wifi_net; adds r7, r7, #NET_OFF_SOCKS; add r7, r7, r6, lsl #6
    ldrb    r0, [r7, #TCP_OFF_STATE]; cbnz r0, .Ltfp_ret0
    ldr     r0, =g_wifi_tf_rx
    ldrh    r1, [r5, #WAPP_OFF_TF_RX_LEN]
    adds    r2, r5, #WAPP_OFF_TF_TOKEN
    bl      mc_wapp_timefetch_parse_rsp
    cmp     r0, #85; bne .Ltfp_fail
    movs    r0, #4; strb r0, [r5, #WAPP_OFF_TF_STATE]
    b       .Ltfp_ret0

.Ltfp_to:
    ldrb    r6, [r5, #WAPP_OFF_TF_SOCK]
    cmp     r6, #TCPSOCK_MAX; bhs .Ltfp_fail
    ldr     r7, =g_wifi_net; adds r7, r7, #NET_OFF_SOCKS; add r7, r7, r6, lsl #6
    movs    r0, #0; strb r0, [r7, #TCP_OFF_STATE]
.Ltfp_fail:
    movs    r0, #5; strb r0, [r5, #WAPP_OFF_TF_STATE]
.Ltfp_ret0:
    movs    r0, #0
.Ltfp_exit:
    add     sp, sp, #20
    pop     {r4-r7, pc}

    .thumb_func
    .type _wrt_tf_rx, %function
_wrt_tf_rx:
    push    {r4-r7, lr}
    sub     sp, sp, #12
    ldr     r4, =g_wifi_app
    ldrh    r5, [r4, #WAPP_OFF_TF_RX_LEN]
    ldr     r6, =g_wifi_tf_rx
    movs    r2, #0
1:  cmp     r2, r1; bhs 2f
    cmp     r5, #512; bhs 2f
    ldrb    r3, [r0, r2]; strb r3, [r6, r5]
    adds    r5, r5, #1; adds r2, r2, #1; b 1b
2:  strh    r5, [r4, #WAPP_OFF_TF_RX_LEN]
    mov     r0, r6; mov r1, r5; adds r2, r4, #WAPP_OFF_TF_TOKEN
    bl      mc_wapp_timefetch_parse_rsp
    cmp     r0, #85; bne 3f
    ldrb    r6, [r4, #WAPP_OFF_TF_SOCK]
    cmp     r6, #TCPSOCK_MAX; bhs 4f
    ldr     r7, =g_wifi_net; adds r7, r7, #NET_OFF_SOCKS; add r7, r7, r6, lsl #6
    ldrb    r0, [r7, #TCP_OFF_STATE]
    cmp     r0, #TCP_ST_ESTABLISHED; bne 5f
    ldr     r0, =g_wifi_net; mov r1, r6; ldr r2, =g_wifi_eth_tx
    bl      mc_tcp_close
    cbz     r0, 5f
    mov     r2, r0; ldr r3, =1600; str r3, [sp, #0]
    ldr     r0, =g_wifi_mac; ldr r1, =g_wifi_eth_tx; ldr r3, =g_wifi_tx802
    bl      mc_wifi_wrap_data
    cbz     r0, 5f
    mov     r1, r0; ldr r0, =g_wifi_tx802; bl hal_wifi_tx_raw
5:  movs    r0, #0; strb r0, [r7, #TCP_OFF_STATE]
4:  movs    r0, #4; strb r0, [r4, #WAPP_OFF_TF_STATE]
3:  add     sp, sp, #12
    pop     {r4-r7, pc}

/* ============================================================================
 * TCP :5000 Companion / OTA Stream Framing (< len ... -> > len ...)
 * ============================================================================ */
    .section .rodata.wifi_comp, "a", %progbits
.Lwcr_brand:    .asciz "ommesh-fw"
.Lwcr_ver:      .ascii "ommesh-fw 1-rs"

    .section .text._wrt_comp_rx, "ax", %progbits
    .thumb_func
    .type _wrt_tcp_tx, %function
_wrt_tcp_tx:
    /* r0=sock, r1=buf, r2=len */
    push    {r4, lr}
    sub     sp, sp, #8
    ldr     r3, =g_wifi_eth_tx
    str     r3, [sp, #0]
    mov     r3, r2
    mov     r2, r1
    mov     r1, r0
    ldr     r0, =g_wifi_net
    bl      mc_tcp_send
    cmp     r0, #0
    beq     1f
    mov     r2, r0
    ldr     r3, =1600
    str     r3, [sp, #0]
    ldr     r0, =g_wifi_mac
    ldr     r1, =g_wifi_eth_tx
    ldr     r3, =g_wifi_tx802
    bl      mc_wifi_wrap_data
    cmp     r0, #0
    beq     1f
    mov     r1, r0
    ldr     r0, =g_wifi_tx802
    ldr     r12, =hal_wifi_tx_raw
    cmp     r12, #0
    beq     1f
    blx     r12
1:  add     sp, sp, #8
    pop     {r4, pc}
    .size _wrt_tcp_tx, .-_wrt_tcp_tx

    .thumb_func
    .type _wrt_comp_rx, %function
_wrt_comp_rx:
    /* r0=sock, r1=data, r2=rem; r4=sock, r5=data, r6=rem, r7=buf, r8=cur, r9=need; sp+4=replied */
    push    {r4-r10, lr}
    sub     sp, sp, #8
    movs    r3, #0
    str     r3, [sp, #4]
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    ldr     r7, =g_wifi_comp_rx
.Lwcr_outer:
    cmp     r6, #0
    beq     .Lwcr_done
    ldr     r0, =g_wifi_comp_rx_len
    ldr     r8, [r0]
    movw    r1, #512
    subs    r1, r1, r8
    bne     1f
    movs    r8, #0
    movw    r1, #512
1:  cmp     r6, r1
    ite     lo
    movlo   r2, r6
    movhs   r2, r1
    movs    r3, #0
2:  cmp     r3, r2
    bhs     3f
    ldrb    r0, [r5, r3]
    strb    r0, [r7, r8]
    adds    r8, r8, #1
    adds    r3, r3, #1
    b       2b
3:  add     r5, r5, r2
    subs    r6, r6, r2

.Lwcr_parse:
    cmp     r8, #3
    blo     .Lwcr_save
    ldrb    r0, [r7, #0]
    cmp     r0, #COMP_FRAME_IN
    bne     .Lwcr_sh1
    ldrb    r0, [r7, #1]
    ldrb    r1, [r7, #2]
    orr     r10, r0, r1, lsl #8             /* flen */
    cmp     r10, #0
    beq     .Lwcr_sh1
    cmp     r10, #300
    bhi     .Lwcr_sh1
    adds    r9, r10, #3                     /* need */
    cmp     r8, r9
    blo     .Lwcr_save

    ldrb    r0, [r7, #3]
    cmp     r0, #CMD_DEVICE_QUERY
    bne     .Lwcr_chk_ota

    ldr     r1, =g_wifi_app_tx
    adds    r1, r1, #3
    movs    r2, #0
    movs    r3, #0
4:  strb    r3, [r1, r2]; adds r2, r2, #1; cmp r2, #82; blo 4b
    movs    r2, #RESP_CODE_DEVICE_INFO; strb r2, [r1, #0]
    movs    r2, #14;  strb r2, [r1, #1]
    movs    r2, #100; strb r2, [r1, #2]
    movs    r2, #8;   strb r2, [r1, #3]
    ldr     r0, =.Lwcr_brand
    movs    r2, #0
5:  ldrb    r3, [r0, r2]; adds r12, r2, #8; strb r3, [r1, r12]; adds r12, r2, #20; strb r3, [r1, r12]
    adds    r2, r2, #1; cmp r2, #9; blo 5b
    ldr     r0, =.Lwcr_ver
    movs    r2, #0
6:  ldrb    r3, [r0, r2]; adds r12, r2, #60; strb r3, [r1, r12]
    adds    r2, r2, #1; cmp r2, #14; blo 6b
    ldr     r1, =g_wifi_app_tx
    movs    r2, #COMP_FRAME_OUT; strb r2, [r1, #0]
    movs    r2, #82; strb r2, [r1, #1]
    movs    r2, #0;  strb r2, [r1, #2]
    mov     r0, r4
    movs    r2, #85
    bl      _wrt_tcp_tx
    movs    r0, #1
    str     r0, [sp, #4]
    b       .Lwcr_shift

.Lwcr_chk_ota:
    cmp     r0, #MCRS_OPCODE
    bne     .Lwcr_chk_ota_range
    cmp     r10, #2
    blo     .Lwcr_shift
    ldrb    r1, [r7, #4]
    cmp     r1, #MCRS_SUB_INFO
    bne     .Lwcr_shift
    ldr     r12, =mc_mcrs_handle_cmd
    cmp     r12, #0
    beq     .Lwcr_shift
    movs    r1, #255
    str     r1, [sp, #0]
    ldr     r0, =g_node_state
    adds    r1, r7, #3
    mov     r2, r10
    ldr     r3, =g_wifi_app_tx
    adds    r3, r3, #3
    blx     r12
    cmp     r0, #0
    beq     .Lwcr_shift
    ldr     r1, =g_wifi_app_tx
    movs    r2, #COMP_FRAME_OUT; strb r2, [r1, #0]
    strb    r0, [r1, #1]
    lsrs    r3, r0, #8; strb r3, [r1, #2]
    adds    r2, r0, #3
    mov     r0, r4
    bl      _wrt_tcp_tx
    movs    r0, #1
    str     r0, [sp, #4]
    b       .Lwcr_shift

.Lwcr_chk_ota_range:
    cmp     r0, #REQ_TYPE_OTA_BEGIN
    blo     .Lwcr_shift
    cmp     r0, #REQ_TYPE_OTA_MANIFEST
    bhi     .Lwcr_shift
    ldr     r12, =mc_ota_dispatch_active
    cmp     r12, #0
    beq     .Lwcr_shift
    movs    r1, #255
    str     r1, [sp, #0]
    adds    r1, r7, #4
    subs    r2, r10, #1
    ldr     r3, =g_wifi_app_tx
    adds    r3, r3, #4
    blx     r12
    cmp     r0, #0
    beq     .Lwcr_shift
    ldr     r1, =g_wifi_app_tx
    movs    r2, #COMP_FRAME_OUT; strb r2, [r1, #0]
    adds    r2, r0, #1
    strb    r2, [r1, #1]
    lsrs    r3, r2, #8; strb r3, [r1, #2]
    ldrb    r3, [r7, #3]; strb r3, [r1, #3]
    adds    r2, r0, #4
    mov     r0, r4
    bl      _wrt_tcp_tx
    movs    r0, #1
    str     r0, [sp, #4]
    b       .Lwcr_shift

.Lwcr_sh1:
    movs    r9, #1
.Lwcr_shift:
    subs    r2, r8, r9
    movs    r3, #0
7:  cmp     r3, r2
    bhs     8f
    add     r0, r9, r3
    ldrb    r0, [r7, r0]
    strb    r0, [r7, r3]
    adds    r3, r3, #1
    b       7b
8:  mov     r8, r2
    b       .Lwcr_parse

.Lwcr_save:
    ldr     r0, =g_wifi_comp_rx_len
    str     r8, [r0]
    b       .Lwcr_outer

.Lwcr_done:
    cmp     r4, #TCPSOCK_MAX
    bhs     9f
    ldr     r0, =g_wifi_net
    adds    r0, r0, #NET_OFF_SOCKS
    add     r0, r0, r4, lsl #6
    ldrb    r1, [r0, #TCP_OFF_STATE]
    cmp     r1, #0
    bne     9f
    ldr     r0, =g_wifi_comp_rx_len
    movs    r1, #0
    str     r1, [r0]
    ldr     r0, =g_wifi_net
    movw    r1, #TCP_PORT_COMPANION
    movs    r2, #TCP_ROLE_COMPANION
    bl      mc_tcp_listen
    ldr     r1, =g_wifi_app
    strb    r0, [r1, #WAPP_OFF_COMP_LISTEN_SOCK]
9:  ldr     r0, [sp, #4]
    add     sp, sp, #8
    pop     {r4-r10, pc}
    .size _wrt_comp_rx, .-_wrt_comp_rx
