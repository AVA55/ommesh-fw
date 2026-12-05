/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * Unified Wi-Fi Runtime Coordinator (~0.9 KB)
 * Connects hal_wifi_* <-> wifi_mac.S <-> net_ip.S <-> net_tcp.S <-> wifi_apps.S
 * ============================================================================ */
#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"
#include "wifi_consts.inc"

    .weak hal_wifi_read_mac
    .weak hal_wifi_init
    .weak hal_wifi_set_channel
    .weak hal_wifi_set_bssid
    .weak hal_wifi_poll_rx
    .weak hal_wifi_tx_raw
    .weak hal_wifi_deinit
    .weak hal_wifi_rf_sleep
    .weak hal_wifi_rf_wake
    .weak hal_wifi_diag
    .weak hal_delay_ms
    .weak hal_dbg_ch
    .weak g_esp_booted_slot
    .weak hal_esp_ota_select_slot

    .section .bss.wifi_runtime, "aw", @nobits
    .align 4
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
g_wifi_eth_cnt: .space 4
g_wifi_scan_ms: .space 4
g_wifi_scan_ch: .space 4
g_wifi_node_ptr:.space 4
g_wifi_dns_ms:  .space 4
g_wifi_mqtt_ms: .space 4
g_wifi_mqtt_st: .space 4
g_wifi_mqtt_sk: .space 4
g_wifi_cid_buf: .space 24
g_wifi_usr_buf: .space 72
g_wifi_ps_en:   .space 4
g_wifi_ps_asleep:.space 4
g_wifi_ps_ms:   .space 4
g_wifi_ps_cnt:  .space 4

/* ============================================================================
 * Internal Modem-Sleep helpers: 802.11 Null-Data (PM=1/PM=0) & RF wake
 * ============================================================================ */
    .section .text._wrt_send_null, "ax", @progbits
    .align 4
    .literal_position
    .type _wrt_send_null, @function
_wrt_send_null:
    /* a2 = pm_bit (0=awake, 1=power-save) */
    entry   sp, 32
    movi    a4, g_wifi_tx802
    movi    a5, g_wifi_mac
    movi    a8, 0x48                        /* Type=Data(2), Subtype=Null(4) */
    s8i     a8, a4, 0
    movi    a8, 0x01                        /* ToDS=1, PM=0 */
    beqz    a2, 1f
    movi    a8, 0x11                        /* ToDS=1, PM=1 */
1:  s8i     a8, a4, 1
    movi    a8, 0x3A; s8i a8, a4, 2
    movi    a8, 0x01; s8i a8, a4, 3         /* Dur = 314 us */
    /* Addr1 = BSSID, Addr2 = STA MAC, Addr3 = BSSID */
    movi    a6, 0
2:  addi    a7, a5, WIFI_OFF_BSSID; add a7, a7, a6; l8ui a8, a7, 0
    add     a9, a4, a6; s8i a8, a9, 4; s8i a8, a9, 16
    addi    a7, a5, WIFI_OFF_MAC;   add a7, a7, a6; l8ui a8, a7, 0
    s8i     a8, a9, 10
    addi    a6, a6, 1
    bltui   a6, 6, 2b
    /* Seq = (seq++ << 4) */
    l16ui   a8, a5, WIFI_OFF_SEQ
    addi    a9, a8, 1
    s16i    a9, a5, WIFI_OFF_SEQ
    slli    a8, a8, 4
    s8i     a8, a4, 22
    extui   a8, a8, 8, 8
    s8i     a8, a4, 23
    movi    a8, hal_wifi_tx_raw
    beqz    a8, 3f
    mov     a10, a4
    movi    a11, 24
    callx8  a8
3:  retw.n
    .size _wrt_send_null, .-_wrt_send_null

    .section .text._wrt_ps_wake, "ax", @progbits
    .align 4
    .literal_position
    .type _wrt_ps_wake, @function
_wrt_ps_wake:
    /* a2 = now_ms, a3 = listen_only (0=full 150ms window, 1=short 50ms listen) */
    entry   sp, 32
    movi    a4, g_wifi_ps_asleep
    l32i    a5, a4, 0
    beqz    a5, .Lwps_was_up
    movi    a5, 0
    s32i    a5, a4, 0
    movi    a8, hal_wifi_rf_wake
    beqz    a8, 1f
    movi    a9, g_wifi_scan_ch
    l32i    a10, a9, 0
    callx8  a8
1:  movi    a10, 0                          /* Null-Data PM=0 -> flush AP buffer */
    call8   _wrt_send_null
    mov     a8, a2
    beqz    a3, 2f
    addi    a8, a2, -100                    /* 50ms quick listen if no data arrives */
2:  movi    a9, g_wifi_ps_ms
    s32i    a8, a9, 0
    retw.n
.Lwps_was_up:
    bnez    a3, 3f
    movi    a9, g_wifi_ps_ms
    s32i    a2, a9, 0
3:  retw.n
    .size _wrt_ps_wake, .-_wrt_ps_wake

    .section .text.mc_wifi_rt_start_sta, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_rt_start_sta
    .type mc_wifi_rt_start_sta, @function
mc_wifi_rt_start_sta:
    /* a2=ssid, a3=ssid_len, a4=pwd, a5=pwd_len; sp+0..3=7th arg, +16..23=mac6 (+40 save) */
    entry   sp, 64
    movi    a8, hal_wifi_read_mac
    beqz    a8, .Lwrs_err
    addi    a10, sp, 16; callx8 a8
    movi    a8, hal_wifi_init
    addi    a10, sp, 16; callx8 a8
    bnez    a10, .Lwrs_err

    s32i    a5, sp, 0                       /* 7th arg: pwd_len */
    movi    a10, g_wifi_mac; addi a11, sp, 16; movi a12, WIFI_MODE_STA
    mov     a13, a2; mov a14, a3; mov a15, a4
    call8   mc_wifi_init

    movi    a10, g_wifi_net; addi a11, sp, 16; movi a12, 0
    call8   mc_net_init

    movi    a10, g_wifi_app; call8 mc_wapp_init

    movi    a10, g_wifi_net; movi a11, TCP_PORT_COMPANION; movi a12, TCP_ROLE_COMPANION
    call8   mc_tcp_listen
    movi    a8, g_wifi_app; s8i a10, a8, WAPP_OFF_COMP_LISTEN_SOCK

    movi    a10, g_wifi_mac; movi a11, WLAN_SUB_PROBE_REQ; movi a12, g_wifi_tx802
    call8   mc_wifi_build_mgmt
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8

    movi    a8, g_wifi_scan_ch; movi a9, 1; s32i a9, a8, 0
    movi    a8, g_wifi_scan_ms; movi a9, 0; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_st; movi a9, 0; s32i a9, a8, 0
    movi    a8, g_wifi_ps_en;   movi a9, 1; s32i a9, a8, 0
    movi    a8, g_wifi_ps_asleep; movi a9, 0; s32i a9, a8, 0
    movi    a8, g_wifi_ps_ms;   s32i a9, a8, 0
    movi    a8, g_wifi_ps_cnt;  s32i a9, a8, 0
    movi    a8, g_wifi_active; movi a9, 1; s32i a9, a8, 0
    movi    a2, 0; retw.n
.Lwrs_err:
    movi    a2, -1; retw.n
    .size mc_wifi_rt_start_sta, .-mc_wifi_rt_start_sta

    .section .text.mc_wifi_rt_start_ap_ota, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_rt_start_ap_ota
    .type mc_wifi_rt_start_ap_ota, @function
mc_wifi_rt_start_ap_ota:
    /* a2=ssid, a3=ssid_len, a4=pwd, a5=pwd_len, a6=ota_code, a7=now_ms */
    entry   sp, 64
    movi    a8, hal_wifi_read_mac; beqz a8, .Lwra_err
    addi    a10, sp, 16; callx8 a8
    movi    a8, hal_wifi_init; addi a10, sp, 16; callx8 a8
    bnez    a10, .Lwra_err

    movi    a8, hal_wifi_set_channel; movi a10, 6; callx8 a8

    s32i    a5, sp, 0
    movi    a10, g_wifi_mac; addi a11, sp, 16; movi a12, WIFI_MODE_AP
    mov     a13, a2; mov a14, a3; mov a15, a4
    call8   mc_wifi_init

    movi    a10, g_wifi_net; addi a11, sp, 16; movi a12, 1
    call8   mc_net_init

    movi    a10, g_wifi_app; call8 mc_wapp_init

    movi    a10, g_wifi_net; movi a11, TCP_PORT_HTTP; movi a12, TCP_ROLE_HTTP_OTA
    call8   mc_tcp_listen
    movi    a8, g_wifi_app; s8i a10, a8, WAPP_OFF_OTA_SOCK

    movi    a10, g_wifi_app; mov a11, a6; mov a12, a7; call8 mc_wapp_ota_start

    movi    a8, g_wifi_scan_ch; movi a9, 1; s32i a9, a8, 0
    movi    a8, g_wifi_scan_ms; movi a9, 0; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_st; movi a9, 0; s32i a9, a8, 0
    movi    a8, g_wifi_ps_en;   movi a9, 0; s32i a9, a8, 0
    movi    a8, g_wifi_ps_asleep; s32i a9, a8, 0
    movi    a8, g_wifi_active; movi a9, 1; s32i a9, a8, 0
    movi    a2, 0; retw.n
.Lwra_err:
    movi    a2, -1; retw.n
    .size mc_wifi_rt_start_ap_ota, .-mc_wifi_rt_start_ap_ota

    .section .text.mc_wifi_rt_send_espnow, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_rt_send_espnow
    .type mc_wifi_rt_send_espnow, @function
mc_wifi_rt_send_espnow:
    entry   sp, 32
    movi    a8, g_wifi_active; l32i a8, a8, 0; beqz a8, .Lwre_err
    movi    a10, 0; movi a11, 0; call8 _wrt_ps_wake
    movi    a10, g_wifi_mac; addi a10, a10, WIFI_OFF_MAC
    mov     a11, a2; mov a12, a3; movi a13, g_wifi_tx802
    call8   mc_wapp_espnow_tx_bridge
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8
    movi    a8, g_wifi_app; movi a9, WAPP_OFF_ESPNOW_TX; add a8, a8, a9
    l32i    a9, a8, 0; addi a9, a9, 1; s32i a9, a8, 0
    mov     a2, a10; retw.n
.Lwre_err:
    movi    a2, -1; retw.n
    .size mc_wifi_rt_send_espnow, .-mc_wifi_rt_send_espnow

    .section .text.mc_wifi_rt_poll, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_rt_poll
    .type mc_wifi_rt_poll, @function
mc_wifi_rt_poll:
    /* sp+0..15=call args, +16=tx_len, +20=eth_len, +24=net_tx_len, +28=app_len,
     * +32=app_sock, +36=rsp_len, +40=chunk_len, +48..91=MqttConnectOpts(44B) (+52 save) */
    entry   sp, 144
    movi    a8, g_wifi_active; l32i a8, a8, 0; beqz a8, .Lwrp_z_raw

    movi    a3, g_wifi_mac                  /* callee-saved a3 = g_wifi_mac */

    /* Modem-Sleep gate: while RF asleep, skip RX polling until 450ms wake or 25s MQTT ping */
    movi    a8, g_wifi_ps_asleep; l32i a8, a8, 0
    beqz    a8, .Lwrp_active_poll
    movi    a9, g_wifi_mqtt_ms; l32i a8, a9, 0; sub a8, a2, a8
    movi    a10, 25000; bltu a8, a10, .Lwrp_slp_chk
    mov     a10, a2; movi a11, 0; call8 _wrt_ps_wake
    j       .Lwrp_active_poll
.Lwrp_slp_chk:
    movi    a9, g_wifi_ps_ms; l32i a8, a9, 0; sub a8, a2, a8
    movi    a10, 1500; bltu a8, a10, .Lwrp_z_raw
    mov     a10, a2; movi a11, 1; call8 _wrt_ps_wake
    j       .Lwrp_rx

.Lwrp_active_poll:
    l8ui    a8, a3, WIFI_OFF_MODE
    bnei    a8, WIFI_MODE_AP, .Lwrp_chk_dhcp
    movi    a9, WIFI_OFF_BEACON_MS; add a9, a3, a9
    l32i    a8, a9, 0; sub a8, a2, a8
    movi    a10, 100; bltu a8, a10, .Lwrp_rx
    s32i    a2, a9, 0
    mov     a10, a3; movi a11, WLAN_SUB_BEACON; movi a12, g_wifi_tx802
    call8   mc_wifi_build_mgmt
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8
    j       .Lwrp_rx

.Lwrp_chk_dhcp:
    /* STA: while WIFI_ST_SCAN, hop channels 1..13 every 250ms and send Probe Request */
    l8ui    a8, a3, WIFI_OFF_STATE
    bnei    a8, WIFI_ST_SCAN, .Lwrp_chk_conn
    movi    a4, g_wifi_scan_ms; l32i a8, a4, 0
    sub     a8, a2, a8
    movi    a9, 250; bltu a8, a9, .Lwrp_rx
    s32i    a2, a4, 0
    movi    a4, g_wifi_scan_ch; l32i a8, a4, 0
    addi    a8, a8, 1
    movi    a9, 14; bltu a8, a9, 1f; movi a8, 1
1:  s32i    a8, a4, 0
    mov     a10, a8
    movi    a8, hal_wifi_set_channel; beqz a8, 2f; callx8 a8
2:  mov     a10, a3; movi a11, WLAN_SUB_PROBE_REQ; movi a12, g_wifi_tx802
    call8   mc_wifi_build_mgmt
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; beqz a8, .Lwrp_rx; callx8 a8
    j       .Lwrp_rx

.Lwrp_chk_conn:
    /* Retransmit AUTH (st=2) or ASSOC_REQ (st=3) every 600ms until AP replies */
    beqi    a8, WIFI_ST_AUTH,  .Lwrp_retry_auth
    beqi    a8, WIFI_ST_ASSOC, .Lwrp_retry_assoc
    bnei    a8, WIFI_ST_CONNECTED, .Lwrp_rx
    j       .Lwrp_conn_ok
.Lwrp_retry_auth:
    movi    a11, WLAN_SUB_AUTH
    j       .Lwrp_retry_mgmt
.Lwrp_retry_assoc:
    movi    a11, WLAN_SUB_ASSOC_REQ
.Lwrp_retry_mgmt:
    movi    a4, g_wifi_scan_ms; l32i a8, a4, 0
    sub     a8, a2, a8
    movi    a9, 600; bltu a8, a9, .Lwrp_rx
    s32i    a2, a4, 0
    mov     a10, a3; movi a12, g_wifi_tx802
    call8   mc_wifi_build_mgmt
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; beqz a8, .Lwrp_rx; callx8 a8
    j       .Lwrp_rx
.Lwrp_conn_ok:
    movi    a4, g_wifi_net
    l8ui    a8, a4, NET_OFF_DHCP_STATE
    beqi    a8, DHCP_ST_DISCOVER, .Lwrp_dhcp_d
    bnei    a8, DHCP_ST_REQUEST,  .Lwrp_chk_mqtt
    movi    a11, DHCP_MSG_REQUEST
    j       .Lwrp_dhcp_tx
.Lwrp_dhcp_d:
    movi    a11, DHCP_MSG_DISCOVER
.Lwrp_dhcp_tx:
    l32i    a8, a4, NET_OFF_DHCP_MS; sub a8, a2, a8
    movi    a9, 2000; bltu a8, a9, .Lwrp_rx
    s32i    a2, a4, NET_OFF_DHCP_MS
    mov     a10, a4; movi a12, g_wifi_eth_tx
    call8   mc_net_build_dhcp
    mov     a12, a10; mov a10, a3; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Lwrp_rx
    movi    a8, g_wifi_tx_cnt; l32i a9, a8, 0; addi a9, a9, 1; s32i a9, a8, 0
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8
    j       .Lwrp_rx

.Lwrp_chk_mqtt:
    /* DHCP bound -> resolve GW ARP + DNS (nw.ommesh.ru) + SNTP UTC, then MQTT TCP:1883 */
    bnei    a8, DHCP_ST_BOUND, .Lwrp_rx
    movi    a5, g_wifi_node_ptr; l32i a5, a5, 0; beqz a5, .Lwrp_rx
    /* Always sync NODE_OFF_RTC_SEC from SNTP so Ed25519 JWT iat/exp is exact UTC! */
    l32i    a9, a4, NET_OFF_SNTP_EPOCH
    beqz    a9, .Lwrp_chk_gw
    s32i    a9, a5, NODE_OFF_RTC_SEC
.Lwrp_chk_gw:
    /* 1) Ensure default gateway MAC is in ARP table before routing off-LAN! */
    l32i    a11, a4, NET_OFF_GW
    beqz    a11, .Lwrp_chk_dns
    mov     a10, a4; call8 mc_net_arp_lookup
    beqz    a10, .Lwrp_need_gwarp
.Lwrp_chk_dns:
    l32i    a8, a4, NET_OFF_DNS_RESULT
    beqz    a8, .Lwrp_need_dnssntp
    l32i    a9, a4, NET_OFF_SNTP_EPOCH
    bnez    a9, .Lwrp_mq_fsm
.Lwrp_need_dnssntp:
    /* Retry DNS A-record query for nw.ommesh.ru and/or SNTP every 2s */
    movi    a6, g_wifi_dns_ms; l32i a9, a6, 0; sub a9, a2, a9
    movi    a10, 2000; bltu a9, a10, .Lwrp_rx
    s32i    a2, a6, 0
    beqz    a8, .Lwrp_tx_dns
    /* DNS resolved; fetch UTC epoch via SNTP from 216.239.35.0 (routed via GW!) */
    mov     a10, a4; movi a11, 0x0023EFD8; movi a12, g_wifi_eth_tx
    call8   mc_net_build_sntp
    j       .Lwrp_tx_udp_eth
.Lwrp_need_gwarp:
    movi    a6, g_wifi_dns_ms; l32i a9, a6, 0; sub a9, a2, a9
    movi    a10, 2000; bltu a9, a10, .Lwrp_rx
    s32i    a2, a6, 0
    mov     a10, a4; l32i a11, a4, NET_OFF_GW; movi a12, g_wifi_eth_tx
    call8   mc_net_build_arp_req
    j       .Lwrp_tx_udp_eth
.Lwrp_tx_dns:
    mov     a10, a4; movi a11, .Lwcli_om_host; movi a12, 12; movi a13, g_wifi_eth_tx
    call8   mc_net_build_dns
.Lwrp_tx_udp_eth:
    beqz    a10, .Lwrp_rx
    mov     a12, a10; mov a10, a3; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Lwrp_rx
    movi    a8, g_wifi_tx_cnt; l32i a9, a8, 0; addi a9, a9, 1; s32i a9, a8, 0
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8
    j       .Lwrp_rx

.Lwrp_mq_fsm:
    movi    a6, g_wifi_mqtt_st; l32i a7, a6, 0
    bnez    a7, .Lwrp_mq_chk_est
    /* State 0 -> TCP connect to nw.ommesh.ru:1883 */
    mov     a10, a4; mov a11, a8; movi a12, TCP_PORT_MQTT; movi a13, TCP_ROLE_MQTT1
    movi    a14, g_wifi_eth_tx; addi a15, sp, 24
    call8   mc_tcp_connect
    bltz    a10, .Lwrp_rx
    movi    a9, g_wifi_mqtt_sk; s32i a10, a9, 0
    movi    a9, 1; s32i a9, a6, 0
    movi    a9, g_wifi_mqtt_ms; s32i a2, a9, 0
    l32i    a12, sp, 24; beqz a12, .Lwrp_rx
    mov     a10, a3; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Lwrp_rx
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8
    j       .Lwrp_rx

.Lwrp_mq_chk_est:
    bnei    a7, 1, .Lwrp_mq_ping
    /* Wait until MQTT TCP socket is ESTABLISHED (retry SYN after 5s if still SYN_SENT) */
    movi    a9, g_wifi_mqtt_sk; l32i a8, a9, 0
    slli    a9, a8, 6; addi a9, a9, NET_OFF_SOCKS; add a9, a4, a9
    l8ui    a10, a9, TCP_OFF_STATE
    beqi    a10, TCP_ST_ESTABLISHED, .Lwrp_mq_send_conn
    movi    a11, g_wifi_mqtt_ms; l32i a12, a11, 0; sub a12, a2, a12
    movi    a13, 5000; bltu a12, a13, .Lwrp_rx
    movi    a12, 0; s8i a12, a9, TCP_OFF_STATE
    s32i    a12, a6, 0
    j       .Lwrp_rx
.Lwrp_mq_send_conn:
    /* Build client_id="mqtt_ommesh-<6hex>" (18B) & user="v1_<64hex>" (67B) */
    movi    a10, g_wifi_cid_buf; movi a11, .Lwcli_om_cid; movi a12, 12; call8 _wcli_cp
    movi    a9, 0; movi a13, .Lwcli_hex
1:  movi    a14, NODE_OFF_PUB_KEY; add a14, a5, a14; add a14, a14, a9; l8ui a14, a14, 0
    srli    a15, a14, 4; add a15, a13, a15; l8ui a15, a15, 0; s8i a15, a10, 0
    extui   a15, a14, 0, 4; add a15, a13, a15; l8ui a15, a15, 0; s8i a15, a10, 1
    addi    a10, a10, 2; addi a9, a9, 1; bltui a9, 3, 1b
    movi    a14, 0; s8i a14, a10, 0

    movi    a10, g_wifi_usr_buf; movi a11, .Lwcli_om_usr; movi a12, 3; call8 _wcli_cp
    movi    a9, 0; movi a13, .Lwcli_hex
2:  movi    a14, NODE_OFF_PUB_KEY; add a14, a5, a14; add a14, a14, a9; l8ui a14, a14, 0
    srli    a15, a14, 4; add a15, a13, a15; l8ui a15, a15, 0; s8i a15, a10, 0
    extui   a15, a14, 0, 4; add a15, a13, a15; l8ui a15, a15, 0; s8i a15, a10, 1
    addi    a10, a10, 2; addi a9, a9, 1; movi a15, 32; bltu a9, a15, 2b
    movi    a14, 0; s8i a14, a10, 0

    /* Build Ed25519 JWT (aud="nw.ommesh.ru") into g_wifi_app_rx (444B cap) */
    movi    a10, NODE_OFF_PRV_KEY; add a10, a5, a10
    movi    a11, NODE_OFF_PUB_KEY; add a11, a5, a11
    movi    a12, .Lwcli_om_host
    l32i    a13, a5, NODE_OFF_RTC_SEC
    movi    a14, g_wifi_app_rx
    movi    a15, 444
    call8   mc_jwt_build_ed25519
    beqz    a10, .Lwrp_rx
    /* Build 44B MqttConnectOpts at sp+48: cid="mqtt_ommesh-<6hex>"(18), user="v1_<64hex>"(67), pass=jwt */
    addi    a8, sp, 48
    movi    a9, g_wifi_cid_buf; s32i a9, a8, 0
    movi    a9, 18;             s32i a9, a8, 4
    movi    a9, g_wifi_usr_buf; s32i a9, a8, 8
    movi    a9, 67;             s32i a9, a8, 12
    movi    a9, g_wifi_app_rx;  s32i a9, a8, 16
    s32i    a10, a8, 20                     /* pass_len = jwt_len */
    movi    a9, 0
    s32i    a9, a8, 24; s32i a9, a8, 28; s32i a9, a8, 32; s32i a9, a8, 36
    movi    a9, 30; s32i a9, a8, 40         /* keepalive = 30s */
    mov     a10, a8; movi a11, g_wifi_app_tx; movi a12, 512
    call8   mc_mqtt_encode_connect
    beqz    a10, .Lwrp_rx
    mov     a13, a10
    movi    a9, g_wifi_mqtt_sk; l32i a11, a9, 0
    mov     a10, a4; movi a12, g_wifi_app_tx; movi a14, g_wifi_eth_tx
    call8   mc_tcp_send
    beqz    a10, .Lwrp_rx
    mov     a12, a10; mov a10, a3; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Lwrp_rx
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8
    movi    a9, 2; s32i a9, a6, 0           /* 2 = CONNECT sent, awaiting CONNACK */
    movi    a9, g_wifi_mqtt_ms; s32i a2, a9, 0
    j       .Lwrp_rx

.Lwrp_mq_ping:
    bnei    a7, 2, .Lwrp_mq_ping3
    /* State 2: retry MQTT connect if no CONNACK within 8s */
    movi    a9, g_wifi_mqtt_ms; l32i a8, a9, 0; sub a8, a2, a8
    movi    a10, 8000; bltu a8, a10, .Lwrp_rx
    movi    a9, g_wifi_mqtt_sk; l32i a8, a9, 0
    slli    a9, a8, 6; addi a9, a9, NET_OFF_SOCKS; add a9, a4, a9
    movi    a10, 0; s8i a10, a9, TCP_OFF_STATE
    s32i    a10, a6, 0
    j       .Lwrp_rx
.Lwrp_mq_ping3:
    bnei    a7, 3, .Lwrp_rx
    movi    a9, g_wifi_mqtt_ms; l32i a8, a9, 0; sub a8, a2, a8
    movi    a10, 25000; bltu a8, a10, .Lwrp_rx
    s32i    a2, a9, 0
    movi    a10, g_wifi_app_tx; call8 mc_wapp_mqtt_build_pingreq
    mov     a13, a10
    movi    a9, g_wifi_mqtt_sk; l32i a11, a9, 0
    mov     a10, a4; movi a12, g_wifi_app_tx; movi a14, g_wifi_eth_tx
    call8   mc_tcp_send
    beqz    a10, .Lwrp_rx
    mov     a12, a10; mov a10, a3; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Lwrp_rx
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8
    movi    a9, g_wifi_ps_ms; s32i a2, a9, 0

.Lwrp_rx:
    movi    a8, hal_wifi_poll_rx; beqz a8, .Lwrp_z
    movi    a10, g_wifi_rx802; movi a11, 1600; callx8 a8
    beqz    a10, .Lwrp_z
    movi    a8, g_wifi_rx_cnt; l32i a9, a8, 0; addi a9, a9, 1; s32i a9, a8, 0
    mov     a12, a10

    addi    a8, sp, 20; s32i a8, sp, 0      /* 7th arg: &eth_len */
    mov     a10, a3; movi a11, g_wifi_rx802
    movi    a13, g_wifi_tx802; addi a14, sp, 16; movi a15, g_wifi_eth_rx
    call8   mc_wifi_handle_rx
    mov     a4, a10                         /* a4 = ev (callee-saved) */

    /* Once Beacon DS-IE transitions out of SCAN, tune to AP's true channel BEFORE TX! */
    l8ui    a8, a3, WIFI_OFF_STATE
    beqi    a8, WIFI_ST_SCAN, .Lwrp_ch_ok
    l8ui    a8, a3, WIFI_OFF_CHANNEL
    beqz    a8, .Lwrp_ch_ok
    movi    a9, g_wifi_scan_ch; l32i a10, a9, 0
    beq     a8, a10, .Lwrp_ch_ok
    s32i    a8, a9, 0
    mov     a10, a8
    movi    a9, hal_wifi_set_channel; beqz a9, .Lwrp_ch_ok; callx8 a9
.Lwrp_ch_ok:
    l32i    a11, sp, 16; beqz a11, .Lwrp_ev
    movi    a8, g_wifi_tx_cnt; l32i a9, a8, 0; addi a9, a9, 1; s32i a9, a8, 0
    movi    a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8
    /* If we just entered WIFI_ST_CONNECTED (M4 sent), wait 300ms before first DHCP Discover */
    l8ui    a8, a3, WIFI_OFF_STATE
    bnei    a8, WIFI_ST_CONNECTED, .Lwrp_ev
    movi    a9, g_wifi_net; l32i a10, a9, NET_OFF_DHCP_MS
    bnez    a10, .Lwrp_ev
    movi    a10, 1700; sub a10, a2, a10; bnez a10, 1f; movi a10, 1
1:  s32i    a10, a9, NET_OFF_DHCP_MS

.Lwrp_ev:
    bnei    a4, 1, .Lwrp_chk_en
    movi    a8, g_wifi_eth_cnt; l32i a9, a8, 0; addi a9, a9, 1; s32i a9, a8, 0
    movi    a8, g_wifi_app_rx; s32i a8, sp, 0
    addi    a8, sp, 28;        s32i a8, sp, 4
    addi    a8, sp, 32;        s32i a8, sp, 8
    movi    a10, g_wifi_net; movi a11, g_wifi_eth_rx; l32i a12, sp, 20
    mov     a13, a2; movi a14, g_wifi_eth_tx; addi a15, sp, 24
    call8   mc_net_rx_eth
    mov     a4, a10

    /* Reset PS idle dwell ONLY on our own reply or app payload (ignore LAN broadcasts!) */
    l32i    a12, sp, 24
    bnez    a4, 1f
    beqz    a12, .Lwrp_app
1:  movi    a8, g_wifi_ps_ms; s32i a2, a8, 0
    beqz    a12, .Lwrp_app
    mov     a10, a3; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Lwrp_app
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8

.Lwrp_app:
    bnei    a4, 1, .Lwrp_ret
    /* Check MQTT broker CONNACK on g_wifi_mqtt_sk */
    movi    a8, g_wifi_mqtt_st; l32i a9, a8, 0
    bnei    a9, 2, .Lwrp_app_ota
    movi    a9, g_wifi_mqtt_sk; l32i a9, a9, 0
    l32i    a10, sp, 32
    bne     a9, a10, .Lwrp_app_ota
    movi    a10, g_wifi_app_rx; l32i a11, sp, 28
    call8   mc_wapp_mqtt_check_connack
    beqz    a10, .Lwrp_ret
    movi    a8, g_wifi_mqtt_st; movi a9, 3; s32i a9, a8, 0
    j       .Lwrp_ret
.Lwrp_app_ota:
    movi    a5, g_wifi_app
    l8ui    a8, a5, WAPP_OFF_OTA_SOCK; l32i a9, sp, 32; bne a8, a9, .Lwrp_ret
    movi    a8, g_wifi_eth_rx; s32i a8, sp, 0
    addi    a8, sp, 40;        s32i a8, sp, 4
    mov     a10, a5; movi a11, g_wifi_app_rx; l32i a12, sp, 28
    mov     a13, a2; movi a14, g_wifi_app_tx; addi a15, sp, 36
    call8   mc_wapp_ota_handle_http
    l32i    a13, sp, 36; beqz a13, .Lwrp_ret
    movi    a10, g_wifi_net; l32i a11, sp, 32; movi a12, g_wifi_app_tx; movi a14, g_wifi_eth_tx
    call8   mc_tcp_send
    beqz    a10, .Lwrp_ret
    mov     a12, a10; mov a10, a3; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Lwrp_ret
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8
    j       .Lwrp_ret

.Lwrp_chk_en:
    bnei    a4, 2, .Lwrp_ret
    movi    a8, g_wifi_app; movi a9, WAPP_OFF_ESPNOW_RX; add a8, a8, a9
    l32i    a9, a8, 0; addi a9, a9, 1; s32i a9, a8, 0
.Lwrp_ret:
    mov     a2, a4; retw.n
.Lwrp_z:
    /* Idle RX: enter Modem-Sleep after 150ms inactivity when STA + DHCP + MQTT connected */
    movi    a8, g_wifi_ps_en; l32i a8, a8, 0; beqz a8, .Lwrp_z_raw
    movi    a8, hal_wifi_rf_sleep; beqz a8, .Lwrp_z_raw
    movi    a8, g_wifi_ps_asleep; l32i a8, a8, 0; bnez a8, .Lwrp_z_raw
    l8ui    a8, a3, WIFI_OFF_MODE; bnei a8, WIFI_MODE_STA, .Lwrp_z_raw
    l8ui    a8, a3, WIFI_OFF_STATE; bnei a8, WIFI_ST_CONNECTED, .Lwrp_z_raw
    movi    a8, g_wifi_net; l8ui a8, a8, NET_OFF_DHCP_STATE; bnei a8, DHCP_ST_BOUND, .Lwrp_z_raw
    movi    a8, g_wifi_mqtt_st; l32i a8, a8, 0; bnei a8, 3, .Lwrp_z_raw
    movi    a9, g_wifi_ps_ms; l32i a8, a9, 0
    bnez    a8, 1f
    s32i    a2, a9, 0; j .Lwrp_z_raw
1:  sub     a8, a2, a8
    movi    a10, 60; bltu a8, a10, .Lwrp_z_raw
    /* Notify AP (Null-Data PM=1), allow HW TX+ACK (6ms), then power down RF/PHY/WMAC */
    movi    a10, 1; call8 _wrt_send_null
    movi    a8, hal_delay_ms; beqz a8, 2f; movi a10, 6; callx8 a8
2:  movi    a8, hal_wifi_rf_sleep; callx8 a8
    movi    a8, g_wifi_ps_asleep; movi a9, 1; s32i a9, a8, 0
    movi    a8, g_wifi_ps_ms; s32i a2, a8, 0
    movi    a8, g_wifi_ps_cnt; l32i a9, a8, 0; addi a9, a9, 1; s32i a9, a8, 0
.Lwrp_z_raw:
    movi    a2, 0; retw.n
    .size mc_wifi_rt_poll, .-mc_wifi_rt_poll

    .section .text.mc_wifi_rt_getters, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_rt_get_ip
    .type mc_wifi_rt_get_ip, @function
mc_wifi_rt_get_ip:
    entry   sp, 16
    movi    a3, g_wifi_net; l32i a2, a3, NET_OFF_IP; retw.n

    .align 4
    .literal_position
    .globl mc_wifi_rt_get_state
    .type mc_wifi_rt_get_state, @function
mc_wifi_rt_get_state:
    entry   sp, 16
    movi    a3, g_wifi_mac; l8ui a2, a3, WIFI_OFF_STATE; retw.n

    .align 4
    .literal_position
    .globl mc_wifi_rt_is_awake
    .type mc_wifi_rt_is_awake, @function
mc_wifi_rt_is_awake:
    entry   sp, 16
    movi    a2, 0
    movi    a3, g_wifi_active; l32i a4, a3, 0; beqz a4, 1f
    movi    a3, g_wifi_ps_asleep; l32i a4, a3, 0; bnez a4, 1f
    movi    a2, 1
1:  retw.n
    .size mc_wifi_rt_is_awake, .-mc_wifi_rt_is_awake

    .align 4
    .literal_position
    .globl mc_wifi_rt_set_node
    .type mc_wifi_rt_set_node, @function
mc_wifi_rt_set_node:
    entry   sp, 16
    movi    a3, g_wifi_node_ptr
    s32i    a2, a3, 0
    retw.n
    .size mc_wifi_rt_set_node, .-mc_wifi_rt_set_node

    .section .rodata.wifi_cli, "a", @progbits
.Lwcli_hex:     .ascii "0123456789ABCDEF"
.Lwcli_s_ota:   .ascii "start ota"
.Lwcli_s_wsta:  .ascii "wifi sta "
.Lwcli_s_wen:   .ascii "wifi espnow"
.Lwcli_s_wst:   .ascii "wifi status"
.Lwcli_s_wstop: .ascii "wifi stop"
.Lwcli_s_wps:   .ascii "wifi ps "
.Lwcli_s_fwrb:  .ascii "fw rollback"
.Lwcli_s_wdiag: .ascii "wifi diag"
.Lwcli_s_wip:   .ascii "wifi ip"
.Lwcli_r_rb:    .ascii "OK rollback"
.Lwcli_ap_ssid: .ascii "MeshCore-OTA"
.Lwcli_ap_pwd:  .ascii "meshcore1"
.Lwcli_ap_code: .ascii "123456"
.Lwcli_r_ota:   .ascii "OK OTA AP MeshCore-OTA 192.168.4.1 code=123456"
.Lwcli_r_ota_e:
.Lwcli_r_sta:   .ascii "OK WIFI STA"
.Lwcli_r_sta_e:
.Lwcli_r_en:    .ascii "OK WIFI ESPNOW"
.Lwcli_r_en_e:
.Lwcli_r_off:   .ascii "OK WIFI OFF"
.Lwcli_r_off_e:
.Lwcli_r_pson:  .ascii "OK WIFI PS ON"
.Lwcli_r_psoff: .ascii "OK WIFI PS OFF"
.Lwcli_r_err:   .ascii "ERR wifi"
.Lwcli_r_err_e:
.Lwcli_p_mac:   .ascii "WIFI MAC="
.Lwcli_p_st:    .ascii " st="
.Lwcli_p_ip:    .ascii " ip="
.Lwcli_p_rx:    .ascii " rx="
.Lwcli_p_ch:    .ascii " ch="
.Lwcli_p_mq:    .ascii " mq="
.Lwcli_p_slp:   .ascii " slp="
.Lwcli_om_host: .asciz "nw.ommesh.ru"
.Lwcli_om_cid:  .ascii "mqtt_ommesh-"
.Lwcli_om_usr:  .ascii "v1_"

    .section .text.mc_wifi_rt_cli, "ax", @progbits
    .align 4
_wcli_pfx:
    entry   sp, 16
    bltu    a3, a5, 2f
    movi    a6, 0
1:  bgeu    a6, a5, 3f
    add     a7, a2, a6
    l8ui    a8, a7, 0
    add     a7, a4, a6
    l8ui    a9, a7, 0
    bne     a8, a9, 2f
    addi    a6, a6, 1
    j       1b
2:  movi    a2, 0
    retw.n
3:  movi    a2, 1
    retw.n

    .align 4
_wcli_cp:
    entry   sp, 16
    movi    a5, 0
1:  bgeu    a5, a4, 2f
    add     a6, a3, a5
    l8ui    a7, a6, 0
    add     a6, a2, a5
    s8i     a7, a6, 0
    addi    a5, a5, 1
    j       1b
2:  add     a2, a2, a4
    retw.n

    .align 4
    .literal_position
_wcli_u32:
    /* a2=dst, a3=val -> dst_after (uses xt_udiv32, zero quou/remu!) */
    entry   sp, 64
    mov     a4, a2
    mov     a5, a3
    movi    a6, 0
    bnez    a5, 1f
    movi    a8, '0'
    s8i     a8, a4, 0
    addi    a2, a4, 1
    retw.n
1:  beqz    a5, 2f
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    /* a10 = q, rem = a5 - q*10 */
    movi    a8, 10
    mull    a8, a10, a8
    sub     a8, a5, a8
    addi    a8, a8, '0'
    add     a9, sp, a6
    s8i     a8, a9, 0
    addi    a6, a6, 1
    mov     a5, a10
    j       1b
2:  beqz    a6, 3f
    addi    a6, a6, -1
    add     a9, sp, a6
    l8ui    a8, a9, 0
    s8i     a8, a4, 0
    addi    a4, a4, 1
    j       2b
3:  mov     a2, a4
    retw.n

    .align 4
    .literal_position
    .globl mc_wifi_rt_cli
    .type mc_wifi_rt_cli, @function
mc_wifi_rt_cli:
    /* a2=cmd, a3=cmd_len, a4=now_ms, a5=out, a6=out_cap -> u32 resp_len */
    /* sp+0..7 = mac6 (64B frame: locals sp+0..15, save sp+32..63) */
    entry   sp, 64

    /* 1. "start ota" */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_ota; movi a13, 9
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_sta
    movi    a10, .Lwcli_ap_ssid; movi a11, 12
    movi    a12, .Lwcli_ap_pwd;  movi a13, 9
    movi    a14, .Lwcli_ap_code; mov  a15, a4
    call8   mc_wifi_rt_start_ap_ota
    bnez    a10, .Lwcli_err
    mov     a10, a5; movi a11, .Lwcli_r_ota; movi a12, 46
    call8   _wcli_cp
    sub     a2, a10, a5
    retw.n

.Lwcli_chk_sta:
    /* 2. "wifi sta <ssid> <pwd>" */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_wsta; movi a13, 9
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_en
    addi    a8, a2, 9
    addi    a9, a3, -9
    movi    a7, 0
.Lwcli_sp:
    bgeu    a7, a9, .Lwcli_sta_nopwd
    add     a10, a8, a7
    l8ui    a11, a10, 0
    movi    a12, ' '
    beq     a11, a12, .Lwcli_sta_pwd
    addi    a7, a7, 1
    j       .Lwcli_sp
.Lwcli_sta_pwd:
    mov     a10, a8
    mov     a11, a7
    add     a12, a8, a7
    addi    a12, a12, 1
    sub     a13, a9, a7
    addi    a13, a13, -1
    j       .Lwcli_sta_go
.Lwcli_sta_nopwd:
    mov     a10, a8
    mov     a11, a9
    mov     a12, a8
    movi    a13, 0
.Lwcli_sta_go:
    call8   mc_wifi_rt_start_sta
    bnez    a10, .Lwcli_err
    mov     a10, a5; movi a11, .Lwcli_r_sta; movi a12, 11
    call8   _wcli_cp
    sub     a2, a10, a5
    retw.n

.Lwcli_chk_en:
    /* 3. "wifi espnow" */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_wen; movi a13, 11
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_stop
    movi    a10, .Lwcli_ap_ssid; movi a11, 0
    movi    a12, .Lwcli_ap_pwd;  movi a13, 0
    call8   mc_wifi_rt_start_sta
    bnez    a10, .Lwcli_err
    mov     a10, a5; movi a11, .Lwcli_r_en; movi a12, 14
    call8   _wcli_cp
    sub     a2, a10, a5
    retw.n

.Lwcli_chk_stop:
    /* 4. "wifi stop" */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_wstop; movi a13, 9
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_ps
    movi    a8, g_wifi_ps_asleep; movi a9, 0; s32i a9, a8, 0
    movi    a8, g_wifi_active; movi a9, 0; s32i a9, a8, 0
    movi    a8, hal_wifi_deinit; beqz a8, 1f
    callx8  a8
1:  mov     a10, a5; movi a11, .Lwcli_r_off; movi a12, 11
    call8   _wcli_cp
    sub     a2, a10, a5
    retw.n

.Lwcli_chk_ps:
    /* 4a. "wifi ps 0|1" -> disable/enable Wi-Fi modem-sleep */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_wps; movi a13, 8
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_st
    movi    a8, 9
    bltu    a3, a8, .Lwcli_err
    l8ui    a8, a2, 8
    movi    a9, '0'
    beq     a8, a9, .Lwcli_ps_off
    movi    a8, g_wifi_ps_en; movi a9, 1; s32i a9, a8, 0
    movi    a8, g_wifi_ps_ms; s32i a4, a8, 0
    mov     a10, a5; movi a11, .Lwcli_r_pson; movi a12, 13
    call8   _wcli_cp
    sub     a2, a10, a5
    retw.n
.Lwcli_ps_off:
    movi    a8, g_wifi_ps_en; movi a9, 0; s32i a9, a8, 0
    mov     a10, a4; movi a11, 0; call8 _wrt_ps_wake
    mov     a10, a5; movi a11, .Lwcli_r_psoff; movi a12, 14
    call8   _wcli_cp
    sub     a2, a10, a5
    retw.n

.Lwcli_chk_st:
    /* 4b. "fw rollback" -> flip ESP32 OTA slot to other slot & schedule reboot */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_fwrb; movi a13, 11
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_st2
    movi    a8, g_esp_booted_slot; beqz a8, .Lwcli_err
    l32i    a10, a8, 0
    movi    a9, 1; xor a10, a10, a9
    movi    a11, 2                          /* ESP_OTA_STATE_VALID */
    movi    a8, hal_esp_ota_select_slot; beqz a8, .Lwcli_err
    callx8  a8
    movi    a8, g_wifi_node_ptr; l32i a8, a8, 0; beqz a8, 1f
    l16ui   a9, a8, NODE_OFF_FLAGS
    movi    a10, 0x0200                     /* NODE_FLAG_REBOOT_PENDING */
    or      a9, a9, a10
    s16i    a9, a8, NODE_OFF_FLAGS
1:  mov     a10, a5; movi a11, .Lwcli_r_rb; movi a12, 11
    call8   _wcli_cp
    sub     a2, a10, a5
    retw.n

.Lwcli_chk_st2:
.Lwcli_chk_dg:
    /* 4c. "wifi diag" -> print 6 hex words: dns, gw, arp0, sk0_hdr, sk0_rip, sk0_rcvnxt */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_wdiag; movi a13, 9
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_st3
    movi    a9, g_wifi_net
    l32i    a10, a9, NET_OFF_DNS_RESULT;     s32i a10, sp, 0
    l32i    a10, a9, NET_OFF_SNTP_EPOCH;     s32i a10, sp, 4
    l32i    a10, a9, (NET_OFF_ARP_TBL + 12); s32i a10, sp, 8
    l32i    a10, a9, (NET_OFF_SOCKS + 64);   s32i a10, sp, 12
    l32i    a10, a9, (NET_OFF_SOCKS + 72);   s32i a10, sp, 16
    l32i    a10, a9, (NET_OFF_SOCKS + 84);   s32i a10, sp, 20
    mov     a7, a5                          /* out cur */
    movi    a8, 0                           /* word idx 0..5 */
    movi    a9, .Lwcli_hex
.Lwcli_dg_w:
    slli    a10, a8, 2; add a10, sp, a10; l32i a11, a10, 0
    movi    a12, 28
.Lwcli_dg_h:
    ssr     a12; srl a13, a11; extui a13, a13, 0, 4
    add     a13, a9, a13; l8ui a13, a13, 0
    s8i     a13, a7, 0; addi a7, a7, 1
    addi    a12, a12, -4; bgez a12, .Lwcli_dg_h
    movi    a13, ' '; s8i a13, a7, 0; addi a7, a7, 1
    addi    a8, a8, 1; bltui a8, 6, .Lwcli_dg_w
    sub     a2, a7, a5
    retw.n

.Lwcli_chk_st3:
    /* 5. "wifi status" */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_wst; movi a13, 11
    call8   _wcli_pfx
    beqz    a10, .Lwcli_none
    movi    a8, 0; s32i a8, sp, 0; s32i a8, sp, 4
    movi    a8, hal_wifi_read_mac; beqz a8, 1f
    mov     a10, sp; callx8 a8
1:  mov     a10, a5; movi a11, .Lwcli_p_mac; movi a12, 9
    call8   _wcli_cp
    mov     a7, a10                         /* cur ptr */
    movi    a8, 0
    movi    a9, .Lwcli_hex
.Lwcli_mac_lp:
    add     a10, sp, a8
    l8ui    a11, a10, 0
    srli    a12, a11, 4; add a12, a9, a12; l8ui a12, a12, 0; s8i a12, a7, 0
    extui   a12, a11, 0, 4; add a12, a9, a12; l8ui a12, a12, 0; s8i a12, a7, 1
    addi    a7, a7, 2
    addi    a8, a8, 1
    bgeui   a8, 6, .Lwcli_mac_done
    movi    a12, ':'; s8i a12, a7, 0; addi a7, a7, 1
    j       .Lwcli_mac_lp
.Lwcli_mac_done:
    mov     a10, a7; movi a11, .Lwcli_p_st; movi a12, 4; call8 _wcli_cp
    movi    a8, g_wifi_mac; l8ui a11, a8, WIFI_OFF_STATE; call8 _wcli_u32
    movi    a11, .Lwcli_p_ip; movi a12, 4; call8 _wcli_cp
    movi    a8, g_wifi_net; l8ui a11, a8, (NET_OFF_IP + 0); call8 _wcli_u32
    movi    a9, '.'; s8i a9, a10, 0; addi a10, a10, 1
    movi    a8, g_wifi_net; l8ui a11, a8, (NET_OFF_IP + 1); call8 _wcli_u32
    movi    a9, '.'; s8i a9, a10, 0; addi a10, a10, 1
    movi    a8, g_wifi_net; l8ui a11, a8, (NET_OFF_IP + 2); call8 _wcli_u32
    movi    a9, '.'; s8i a9, a10, 0; addi a10, a10, 1
    movi    a8, g_wifi_net; l8ui a11, a8, (NET_OFF_IP + 3); call8 _wcli_u32
    movi    a11, .Lwcli_p_rx; movi a12, 4; call8 _wcli_cp
    movi    a8, g_wifi_rx_cnt; l32i a11, a8, 0; call8 _wcli_u32
    movi    a11, .Lwcli_p_ch; movi a12, 4; call8 _wcli_cp
    movi    a8, g_wifi_scan_ch; l32i a11, a8, 0; call8 _wcli_u32
    movi    a11, .Lwcli_p_mq; movi a12, 4; call8 _wcli_cp
    movi    a8, g_wifi_mqtt_st; l32i a11, a8, 0; call8 _wcli_u32
    movi    a11, .Lwcli_p_slp; movi a12, 5; call8 _wcli_cp
    movi    a8, g_wifi_ps_cnt; l32i a11, a8, 0; call8 _wcli_u32
    sub     a2, a10, a5
    retw.n

.Lwcli_err:
    mov     a10, a5; movi a11, .Lwcli_r_err; movi a12, 8
    call8   _wcli_cp
    sub     a2, a10, a5
    retw.n
.Lwcli_none:
    movi    a2, 0
    retw.n
    .size mc_wifi_rt_cli, .-mc_wifi_rt_cli
