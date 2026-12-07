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
    .weak mc_ota_dispatch_active
    .weak g_board_cfg
    .weak g_rptr_mqtt_iata
    .weak g_rptr_mqtt_brokers
    .weak mc_mcrs_handle_cmd
    .weak mc_timesync_note_set
    .weak g_ps_state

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
g_wifi_app_rx:  .space 1536
g_wifi_app_tx:  .space 1280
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
g_wifi_sntp_applied: .space 4
g_wifi_sntp_ms: .space 4
g_wifi_hs_tries:.space 4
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
g_wifi_mqtt_syn_fails:.space 4
g_wifi_mqtt_rtx:     .space 1280
g_wifi_mqtt_topic:   .space 96
g_wifi_mqtt_json:    .space 1152
g_mqtt_q_head:       .space 4
g_mqtt_q_tail:       .space 4
g_mqtt_q:            .space (8 * 264)       /* 8 slots: +0 u16 len, +4 u32 meta, +8 raw[256] */
g_wifi_cid_buf: .space 24
g_wifi_usr_buf: .space 72
g_wifi_ps_en:   .space 4
g_wifi_ps_asleep:.space 4
g_wifi_ps_ms:   .space 4
g_wifi_ps_cnt:  .space 4
g_wifi_tf_rx:   .space 512
g_wifi_tf_host: .space 64
g_wifi_comp_rx: .space 512
g_wifi_comp_rx_len:   .space 4
g_wifi_tcp_ota_until: .space 4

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
    movi    a8, hal_delay_ms; beqz a8, 11f; movi a10, 4; callx8 a8
11: mov     a8, a2
    beqz    a3, 2f
    addi    a8, a2, -200                    /* 50ms quick listen (dwell=250ms) if no data arrives */
2:  movi    a9, g_wifi_ps_ms
    s32i    a8, a9, 0
    retw.n
.Lwps_was_up:
    bnez    a3, 3f
    movi    a9, g_wifi_ps_ms
    s32i    a2, a9, 0
3:  retw.n
    .size _wrt_ps_wake, .-_wrt_ps_wake

    .weak g_s3_ble_running

    .section .text.mc_wifi_rt_wake_now, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_rt_wake_now
    .type mc_wifi_rt_wake_now, @function
mc_wifi_rt_wake_now:
    entry   sp, 32
    movi    a4, g_wifi_ps_asleep
    l32i    a5, a4, 0
    beqz    a5, 1f
    movi    a10, 0
    movi    a11, 0
    call8   _wrt_ps_wake
1:  retw.n
    .size mc_wifi_rt_wake_now, .-mc_wifi_rt_wake_now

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
    movi    a8, g_wifi_sntp_applied; s32i a9, a8, 0
    movi    a8, g_wifi_sntp_ms;      s32i a9, a8, 0
    movi    a8, g_wifi_hs_tries;     s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_st; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_ms; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_backoff; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_st_due;  s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_pub_cnt; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_rtx_len; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_syn_fails; s32i a9, a8, 0
    movi    a8, g_mqtt_q_head;       s32i a9, a8, 0
    movi    a8, g_mqtt_q_tail;       s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_nf; movi a10, -115; s32i a10, a8, 0
    movi    a8, g_wifi_ps_en;   movi a9, 1; s32i a9, a8, 0
    movi    a8, g_wifi_ps_asleep; movi a9, 0; s32i a9, a8, 0
    movi    a8, g_wifi_ps_ms;   s32i a9, a8, 0
    movi    a8, g_wifi_ps_cnt;  s32i a9, a8, 0
    movi    a8, g_wifi_comp_rx_len;   s32i a9, a8, 0
    movi    a8, g_wifi_tcp_ota_until; s32i a9, a8, 0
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

    /* Modem-Sleep gate: while RF asleep, wake for TimeFetch, pending MQTT TX/status/ping, or 1.5s listen */
    movi    a8, g_wifi_ps_asleep; l32i a8, a8, 0
    beqz    a8, .Lwrp_active_poll
    movi    a9, g_wifi_app; l8ui a8, a9, WAPP_OFF_TF_STATE
    beqz    a8, .Lwrp_slp_mq
    movi    a10, 4; bgeu a8, a10, .Lwrp_slp_mq
    mov     a10, a2; movi a11, 0; call8 _wrt_ps_wake
    j       .Lwrp_active_poll
.Lwrp_slp_mq:
    /* Wake immediately if MQTT queue non-empty or status due or 300s status or 22s ping */
    movi    a9, g_mqtt_q_head; l32i a8, a9, 0
    movi    a9, g_mqtt_q_tail; l32i a10, a9, 0
    bne     a8, a10, .Lwrp_slp_wake_full
    movi    a9, g_wifi_mqtt_st_due; l32i a8, a9, 0
    bnez    a8, .Lwrp_slp_wake_full
    movi    a9, g_wifi_mqtt_st_ms; l32i a8, a9, 0; sub a8, a2, a8
    movi    a10, 300000; bgeu a8, a10, .Lwrp_slp_wake_full
    movi    a9, g_wifi_mqtt_ms; l32i a8, a9, 0; sub a8, a2, a8
    movi    a10, 22000; bltu a8, a10, .Lwrp_slp_chk
.Lwrp_slp_wake_full:
    mov     a10, a2; movi a11, 0; call8 _wrt_ps_wake
    j       .Lwrp_active_poll
.Lwrp_slp_chk:
    movi    a9, g_wifi_ps_ms; l32i a8, a9, 0; sub a8, a2, a8
    movi    a10, 400; bltu a8, a10, .Lwrp_z_raw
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
    /* Connected -> reset handshake retry counter and run DHCP/SNTP/TimeFetch/MQTT */
    bnei    a8, WIFI_ST_CONNECTED, .Lwrp_not_conn
    movi    a9, g_wifi_hs_tries; movi a10, 0; s32i a10, a9, 0
    j       .Lwrp_conn_ok
.Lwrp_not_conn:
    /* Drop any stale MQTT session while Wi-Fi is not CONNECTED (accurate wifi:off status & clean reconnect) */
    movi    a9, g_wifi_mqtt_st; l32i a10, a9, 0
    beqz    a10, 1f
    mov     a10, a2; movi a11, 0; call8 _wrt_mqtt_drop
    l8ui    a8, a3, WIFI_OFF_STATE
1:  /* Retransmit AUTH (st=2) or ASSOC_REQ (st=3) every 600ms; recover stuck EAPOL M1/M3 (st=4/5) after 4s! */
    beqi    a8, WIFI_ST_AUTH,  .Lwrp_retry_auth
    beqi    a8, WIFI_ST_ASSOC, .Lwrp_retry_assoc
    beqi    a8, WIFI_ST_EAPOL_M1, .Lwrp_eapol_to
    bnei    a8, WIFI_ST_EAPOL_M3, .Lwrp_rx
.Lwrp_eapol_to:
    movi    a4, g_wifi_scan_ms; l32i a8, a4, 0
    sub     a8, a2, a8
    movi    a9, 4000; bltu a8, a9, .Lwrp_rx
    s32i    a2, a4, 0
    l8ui    a9, a3, WIFI_OFF_FLAGS
    movi    a10, ~WIFI_FLG_PTK_VALID; and a9, a9, a10
    s8i     a9, a3, WIFI_OFF_FLAGS
    movi    a9, WIFI_ST_AUTH; s8i a9, a3, WIFI_OFF_STATE
    movi    a11, WLAN_SUB_AUTH
    j       .Lwrp_retry_tx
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
.Lwrp_retry_tx:
    /* After 20 failed handshake retries (~12s), drop back to WIFI_ST_SCAN to re-discover AP channel */
    movi    a8, g_wifi_hs_tries; l32i a9, a8, 0; addi a9, a9, 1; s32i a9, a8, 0
    movi    a10, 20; bltu a9, a10, 2f
    movi    a9, 0; s32i a9, a8, 0
    movi    a9, WIFI_ST_SCAN; s8i a9, a3, WIFI_OFF_STATE
    j       .Lwrp_rx
2:  mov     a10, a3; movi a12, g_wifi_tx802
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
    /* DHCP bound -> resolve GW ARP + DNS (nw.ommesh.ru) + TimeFetch + SNTP UTC, then MQTT TCP:1883 */
    bnei    a8, DHCP_ST_BOUND, .Lwrp_rx
    movi    a5, g_wifi_node_ptr; l32i a5, a5, 0
    beqz    a5, .Lwrp_chk_gw
    /* Apply fresh SNTP epoch to NODE_OFF_RTC_SEC once per sync and notify TimeSync trusted */
    l32i    a9, a4, NET_OFF_SNTP_EPOCH
    beqz    a9, .Lwrp_chk_gw
    movi    a8, g_wifi_sntp_applied
    l32i    a10, a8, 0
    beq     a9, a10, .Lwrp_chk_gw
    s32i    a9, a8, 0
    s32i    a9, a5, NODE_OFF_RTC_SEC
    movi    a8, g_wifi_sntp_ms
    s32i    a2, a8, 0
    movi    a8, mc_timesync_note_set
    beqz    a8, .Lwrp_chk_gw
    mov     a10, a5
    movi    a11, TIME_CLOCK_TRUSTED
    callx8  a8
.Lwrp_chk_gw:
    /* 1) Ensure default gateway MAC is in ARP table before routing off-LAN! */
    l32i    a11, a4, NET_OFF_GW
    beqz    a11, .Lwrp_chk_dns
    mov     a10, a4; call8 mc_net_arp_lookup
    beqz    a10, .Lwrp_need_gwarp
.Lwrp_chk_dns:
    l32i    a8, a4, NET_OFF_DNS_RESULT
    beqz    a8, .Lwrp_need_dnssntp
    /* Run HTTP TimeFetch FSM whenever DNS is resolved (independent of MQTT / node_ptr) */
    mov     a10, a2
    call8   _wrt_tf_poll
    bnez    a10, .Lwrp_rx
    beqz    a5, .Lwrp_rx
    l32i    a8, a4, NET_OFF_DNS_RESULT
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
    /* Periodic 6-hour SNTP refresh to prevent long-term crystal drift */
    movi    a8, g_wifi_sntp_ms; l32i a9, a8, 0
    sub     a9, a2, a9
    movi    a10, 21600000
    bltu    a9, a10, 1f
    s32i    a2, a8, 0
    mov     a10, a4; movi a11, 0x0023EFD8; movi a12, g_wifi_eth_tx
    call8   mc_net_build_sntp
    j       .Lwrp_tx_udp_eth
1:  call8   _wrt_mqtt_enabled
    beqz    a10, .Lwrp_rx
    l32i    a8, a4, NET_OFF_DNS_RESULT
    movi    a6, g_wifi_mqtt_st; l32i a7, a6, 0
    bnez    a7, .Lwrp_mq_chk_est
    /* State 0 -> honor backoff, then TCP connect to nw.ommesh.ru:1883 */
    movi    a9, g_wifi_mqtt_backoff; l32i a10, a9, 0
    beqz    a10, .Lwrp_mq_dial
    movi    a9, g_wifi_mqtt_ms; l32i a11, a9, 0; sub a11, a2, a11
    bltu    a11, a10, .Lwrp_rx
.Lwrp_mq_dial:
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
    beqz    a10, .Lwrp_mq_est_drop
    movi    a11, g_wifi_mqtt_ms; l32i a12, a11, 0; sub a12, a2, a12
    movi    a13, 5000; bltu a12, a13, .Lwrp_rx
.Lwrp_mq_est_drop:
    mov     a10, a2; movi a11, 5000; call8 _wrt_mqtt_drop
    /* If 3 consecutive TCP SYN timeouts occur, AP likely dropped STA -> force Wi-Fi re-auth */
    movi    a8, g_wifi_mqtt_syn_fails
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
    bltui   a9, 3, .Lwrp_rx
    movi    a9, 0; s32i a9, a8, 0
    l8ui    a9, a3, WIFI_OFF_FLAGS
    movi    a10, ~WIFI_FLG_PTK_VALID; and a9, a9, a10
    s8i     a9, a3, WIFI_OFF_FLAGS
    movi    a9, WIFI_ST_AUTH; s8i a9, a3, WIFI_OFF_STATE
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
    mov     a10, a8; movi a11, g_wifi_app_tx; movi a12, 1280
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
    mov     a10, a2; movi a11, 10000; call8 _wrt_mqtt_drop
    j       .Lwrp_rx
.Lwrp_mq_ping3:
    bnei    a7, 3, .Lwrp_rx
    /* State 3: verify TCP socket health, publish status/packets, or send keepalive PINGREQ */
    mov     a10, a5
    mov     a11, a2
    call8   _wrt_mqtt_up_poll
    j       .Lwrp_rx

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
    bnei    a4, 3, 1f
    movi    a8, g_wifi_scan_ms; s32i a2, a8, 0  /* reset handshake timer on mgmt/EAPOL progress */
1:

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
    /* For TCP :5000 app data, let _wrt_comp_rx piggyback ACK on its PSH+ACK reply (1 TX instead of 2!) */
    bnei    a4, 1, .Lwrp_tx_eth
    movi    a5, g_wifi_app
    l8ui    a8, a5, WAPP_OFF_COMP_LISTEN_SOCK
    l32i    a9, sp, 32
    bne     a8, a9, .Lwrp_tx_eth
    mov     a10, a9
    movi    a11, g_wifi_app_rx
    l32i    a12, sp, 28
    call8   _wrt_comp_rx
    bnez    a10, .Lwrp_ret                  /* reply already carried updated TCP ACK */
    l32i    a12, sp, 24
    beqz    a12, .Lwrp_ret
    mov     a10, a3; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Lwrp_ret
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8
    j       .Lwrp_ret
.Lwrp_tx_eth:
    beqz    a12, .Lwrp_app
    mov     a10, a3; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Lwrp_app
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; callx8 a8

.Lwrp_app:
    bnei    a4, 3, .Lwrp_app_cl
    /* New TCP ESTABLISHED on :5000 -> clear stream accumulator */
    movi    a5, g_wifi_app
    l8ui    a8, a5, WAPP_OFF_COMP_LISTEN_SOCK
    l32i    a9, sp, 32
    bne     a8, a9, .Lwrp_ret
    movi    a8, g_wifi_comp_rx_len; movi a9, 0; s32i a9, a8, 0
    j       .Lwrp_ret
.Lwrp_app_cl:
    bnei    a4, 2, .Lwrp_app_d
    /* TCP close/RST: reset MQTT session if broker dropped us, or re-open port 5000 listener */
    movi    a8, g_wifi_mqtt_st; l32i a9, a8, 0
    beqz    a9, .Lwrp_cl_comp
    movi    a9, g_wifi_mqtt_sk; l32i a9, a9, 0
    l32i    a10, sp, 32
    bne     a9, a10, .Lwrp_cl_comp
    mov     a10, a2; movi a11, 10000; call8 _wrt_mqtt_drop
    j       .Lwrp_ret
.Lwrp_cl_comp:
    movi    a5, g_wifi_app
    l8ui    a8, a5, WAPP_OFF_COMP_LISTEN_SOCK
    l32i    a9, sp, 32
    bne     a8, a9, .Lwrp_ret
    movi    a8, g_wifi_comp_rx_len; movi a9, 0; s32i a9, a8, 0
    movi    a10, g_wifi_net; movi a11, TCP_PORT_COMPANION; movi a12, TCP_ROLE_COMPANION
    call8   mc_tcp_listen
    s8i     a10, a5, WAPP_OFF_COMP_LISTEN_SOCK
    j       .Lwrp_ret
.Lwrp_app_d:
    bnei    a4, 1, .Lwrp_ret
    /* Check MQTT broker RX on g_wifi_mqtt_sk (CONNACK in st=2, PUBACK/PINGRESP in st=3) */
    movi    a8, g_wifi_mqtt_st; l32i a9, a8, 0
    beqz    a9, .Lwrp_app_ota
    movi    a10, g_wifi_mqtt_sk; l32i a10, a10, 0
    l32i    a11, sp, 32
    bne     a10, a11, .Lwrp_app_ota
    beqi    a9, 3, .Lwrp_mq_rx_up
    bnei    a9, 2, .Lwrp_ret
    movi    a10, g_wifi_app_rx; l32i a11, sp, 28
    call8   mc_wapp_mqtt_check_connack
    beqz    a10, .Lwrp_mq_refused
    movi    a8, g_wifi_mqtt_st;      movi a9, 3; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_rx_ms;   s32i a2, a8, 0
    movi    a8, g_wifi_mqtt_conn_ms; s32i a2, a8, 0
    movi    a8, g_wifi_mqtt_st_ms;   s32i a2, a8, 0
    movi    a8, g_wifi_mqtt_ms;      s32i a2, a8, 0
    movi    a8, g_wifi_mqtt_tx_ms;   movi a9, 0; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_backoff; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_syn_fails; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_st_due;  movi a9, 1; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_pkt_id;  s32i a9, a8, 0
    j       .Lwrp_ret
.Lwrp_mq_refused:
    mov     a10, a2; movi a11, 10000; call8 _wrt_mqtt_drop
    j       .Lwrp_ret
.Lwrp_mq_rx_up:
    movi    a8, g_wifi_mqtt_rx_ms; s32i a2, a8, 0
    j       .Lwrp_ret
.Lwrp_app_ota:
    movi    a5, g_wifi_app
    l8ui    a8, a5, WAPP_OFF_TF_STATE
    bnei    a8, 3, .Lwrp_app_comp
    l8ui    a8, a5, WAPP_OFF_TF_SOCK
    l32i    a9, sp, 32
    bne     a8, a9, .Lwrp_app_comp
    movi    a10, g_wifi_app_rx
    l32i    a11, sp, 28
    call8   _wrt_tf_rx
    j       .Lwrp_ret
.Lwrp_app_comp:
    l8ui    a8, a5, WAPP_OFF_COMP_LISTEN_SOCK
    l32i    a9, sp, 32
    bne     a8, a9, .Lwrp_app_ota2
    mov     a10, a9
    movi    a11, g_wifi_app_rx
    l32i    a12, sp, 28
    call8   _wrt_comp_rx
    j       .Lwrp_ret
.Lwrp_app_ota2:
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
    /* Idle RX: enter Modem-Sleep after 60ms inactivity when STA + DHCP + MQTT connected and no TimeFetch/TCP OTA */
    movi    a8, g_wifi_app; l8ui a8, a8, WAPP_OFF_TF_STATE
    beqz    a8, .Lwrp_z_tcp
    movi    a9, 4; bltu a8, a9, .Lwrp_z_raw
.Lwrp_z_tcp:
    /* Keep Wi-Fi awake while fw tcp window is active or TCP :5000 client is connected */
    movi    a8, g_wifi_tcp_ota_until; l32i a9, a8, 0
    beqz    a9, .Lwrp_z_cs
    sub     a10, a2, a9
    bltz    a10, .Lwrp_z_raw                /* now_ms < until -> stay awake */
    movi    a9, 0; s32i a9, a8, 0           /* expired */
.Lwrp_z_cs:
    movi    a8, g_wifi_app; l8ui a8, a8, WAPP_OFF_COMP_LISTEN_SOCK
    bgeui   a8, TCPSOCK_MAX, .Lwrp_z_ps
    slli    a8, a8, 6; addi a8, a8, NET_OFF_SOCKS; movi a9, g_wifi_net; add a8, a9, a8
    l8ui    a9, a8, TCP_OFF_STATE
    bgeui   a9, TCP_ST_SYN_SENT, .Lwrp_z_raw
.Lwrp_z_ps:
    /* Keep RF awake while native BLE coex shares the 2.4 GHz front-end */
    movi    a8, g_s3_ble_running; beqz a8, 1f; l32i a8, a8, 0; bnez a8, .Lwrp_z_raw
1:  movi    a8, g_wifi_ps_en; l32i a8, a8, 0; beqz a8, .Lwrp_z_raw
    movi    a8, hal_wifi_rf_sleep; beqz a8, .Lwrp_z_raw
    movi    a8, g_wifi_ps_asleep; l32i a8, a8, 0; bnez a8, .Lwrp_z_raw
    l8ui    a8, a3, WIFI_OFF_MODE; bnei a8, WIFI_MODE_STA, .Lwrp_z_raw
    l8ui    a8, a3, WIFI_OFF_STATE; bnei a8, WIFI_ST_CONNECTED, .Lwrp_z_raw
    movi    a8, g_wifi_net; l8ui a8, a8, NET_OFF_DHCP_STATE; bnei a8, DHCP_ST_BOUND, .Lwrp_z_raw
    movi    a8, g_wifi_mqtt_st; l32i a8, a8, 0; bnei a8, 3, .Lwrp_z_raw
    /* Do not sleep while MQTT packets or status are pending TX */
    movi    a8, g_mqtt_q_head; l32i a8, a8, 0
    movi    a9, g_mqtt_q_tail; l32i a9, a9, 0
    bne     a8, a9, .Lwrp_z_raw
    movi    a8, g_wifi_mqtt_st_due; l32i a8, a8, 0; bnez a8, .Lwrp_z_raw
    movi    a8, g_wifi_mqtt_rtx_len; l32i a8, a8, 0; bnez a8, .Lwrp_z_raw
    movi    a9, g_wifi_ps_ms; l32i a8, a9, 0
    bnez    a8, 1f
    s32i    a2, a9, 0; j .Lwrp_z_raw
1:  sub     a8, a2, a8
    movi    a10, 250; bltu a8, a10, .Lwrp_z_raw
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

/* ============================================================================
 * HTTP TimeFetch Client Transport (used by proto/timeserve.S)
 *   TF_STATE: 0=idle, 1=start, 2=connecting, 3=wait_rsp, 4=done_ok, 5=done_err
 * ============================================================================ */
    .section .text.mc_wifi_rt_timefetch, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_rt_timefetch_online
    .type mc_wifi_rt_timefetch_online, @function
mc_wifi_rt_timefetch_online:
    entry   sp, 16
    movi    a8, g_wifi_active; l32i a8, a8, 0; beqz a8, .Ltfon_0
    movi    a8, g_wifi_mac; l8ui a8, a8, WIFI_OFF_STATE; bnei a8, WIFI_ST_CONNECTED, .Ltfon_0
    movi    a8, g_wifi_net; l8ui a9, a8, NET_OFF_DHCP_STATE; bnei a9, DHCP_ST_BOUND, .Ltfon_0
    l32i    a9, a8, NET_OFF_DNS_RESULT; beqz a9, .Ltfon_0
    movi    a2, 1; retw.n
.Ltfon_0:
    movi    a2, 0; retw.n
    .size mc_wifi_rt_timefetch_online, .-mc_wifi_rt_timefetch_online

    .align 4
    .literal_position
    .globl mc_wifi_rt_timefetch_start
    .type mc_wifi_rt_timefetch_start, @function
mc_wifi_rt_timefetch_start:
    /* a2=nonce8, a3=server_cstr -> 1 started, 0 busy/offline */
    entry   sp, 32
    call8   mc_wifi_rt_timefetch_online
    beqz    a10, .Ltfs_no
    movi    a4, g_wifi_app
    l8ui    a8, a4, WAPP_OFF_TF_STATE
    bnez    a8, .Ltfs_no
    /* Copy nonce[8] */
    movi    a8, 0
1:  add     a9, a2, a8; l8ui a9, a9, 0
    addi    a10, a8, WAPP_OFF_TF_NONCE; add a10, a4, a10; s8i a9, a10, 0
    addi    a8, a8, 1; bltui a8, 8, 1b
    /* Copy host up to ':' or NUL into g_wifi_tf_host; parse optional :port */
    movi    a5, g_wifi_tf_host
    movi    a6, TCP_PORT_HTTP
    movi    a8, 0
    beqz    a3, .Ltfs_def_h
2:  movi    a11, 63; bgeu a8, a11, .Ltfs_h_end
    add     a9, a3, a8; l8ui a10, a9, 0
    beqz    a10, .Ltfs_h_end
    movi    a11, ':'; beq a10, a11, .Ltfs_port
    add     a11, a5, a8; s8i a10, a11, 0
    addi    a8, a8, 1; j 2b
.Ltfs_port:
    add     a11, a5, a8; movi a10, 0; s8i a10, a11, 0
    addi    a9, a9, 1
    movi    a12, 0
    movi    a13, 10
3:  l8ui    a10, a9, 0
    addi    a10, a10, -'0'
    bgeu    a10, a13, 4f
    mull    a12, a12, a13
    add     a12, a12, a10
    addi    a9, a9, 1; j 3b
4:  beqz    a12, .Ltfs_chk_h
    movi    a13, 65535; bltu a13, a12, .Ltfs_chk_h
    mov     a6, a12
    j       .Ltfs_chk_h
.Ltfs_h_end:
    add     a11, a5, a8; movi a10, 0; s8i a10, a11, 0
.Ltfs_chk_h:
    bnez    a8, .Ltfs_go
.Ltfs_def_h:
    movi    a10, g_wifi_tf_host; movi a11, .Lwcli_om_host; movi a12, 12; call8 _wcli_cp
    movi    a8, 0; s8i a8, a10, 0
.Ltfs_go:
    movi    a8, g_wifi_net; l32i a8, a8, NET_OFF_DNS_RESULT
    s32i    a8, a4, WAPP_OFF_TF_IP
    s32i    a6, a4, WAPP_OFF_TF_PORT
    movi    a8, 0xFF; s8i a8, a4, WAPP_OFF_TF_SOCK
    movi    a8, 0; s16i a8, a4, WAPP_OFF_TF_RX_LEN; s32i a8, a4, WAPP_OFF_TF_START_MS
    movi    a8, 1; s8i a8, a4, WAPP_OFF_TF_STATE
    movi    a2, 1; retw.n
.Ltfs_no:
    movi    a2, 0; retw.n
    .size mc_wifi_rt_timefetch_start, .-mc_wifi_rt_timefetch_start

    .align 4
    .literal_position
    .globl mc_wifi_rt_timefetch_take
    .type mc_wifi_rt_timefetch_take, @function
mc_wifi_rt_timefetch_take:
    /* a2=out_nonce8, a3=out_tok85 -> 0 none, 1 ok, -1 err */
    entry   sp, 16
    movi    a4, g_wifi_app
    l8ui    a5, a4, WAPP_OFF_TF_STATE
    beqi    a5, 4, .Ltft_ok
    beqi    a5, 5, .Ltft_err
    movi    a2, 0; retw.n
.Ltft_ok:
    movi    a8, 0
1:  addi    a9, a8, WAPP_OFF_TF_NONCE; add a9, a4, a9; l8ui a9, a9, 0
    add     a10, a2, a8; s8i a9, a10, 0
    addi    a8, a8, 1; bltui a8, 8, 1b
    movi    a8, 0; movi a11, 85
2:  addi    a9, a8, WAPP_OFF_TF_TOKEN; add a9, a4, a9; l8ui a9, a9, 0
    add     a10, a3, a8; s8i a9, a10, 0
    addi    a8, a8, 1; bltu a8, a11, 2b
    movi    a8, 0; s8i a8, a4, WAPP_OFF_TF_STATE
    movi    a2, 1; retw.n
.Ltft_err:
    movi    a8, 0
3:  addi    a9, a8, WAPP_OFF_TF_NONCE; add a9, a4, a9; l8ui a9, a9, 0
    add     a10, a2, a8; s8i a9, a10, 0
    addi    a8, a8, 1; bltui a8, 8, 3b
    movi    a8, 0; s8i a8, a4, WAPP_OFF_TF_STATE
    movi    a2, -1; retw.n
    .size mc_wifi_rt_timefetch_take, .-mc_wifi_rt_timefetch_take

    .align 4
    .literal_position
    .type _wrt_tf_poll, @function
_wrt_tf_poll:
    /* a2 = now_ms -> returns 1 if TX sent, 0 otherwise */
    entry   sp, 48
    movi    a4, g_wifi_app
    l8ui    a5, a4, WAPP_OFF_TF_STATE
    beqi    a5, 1, .Ltfp_start
    beqi    a5, 2, .Ltfp_conn
    beqi    a5, 3, .Ltfp_wait
    movi    a2, 0; retw.n

.Ltfp_start:
    movi    a10, g_wifi_net
    l32i    a11, a4, WAPP_OFF_TF_IP
    l32i    a12, a4, WAPP_OFF_TF_PORT
    movi    a13, TCP_ROLE_TIMEFETCH
    movi    a14, g_wifi_eth_tx
    mov     a15, sp                         /* &eth_len */
    call8   mc_tcp_connect
    bltz    a10, .Ltfp_fail
    s8i     a10, a4, WAPP_OFF_TF_SOCK
    s32i    a2, a4, WAPP_OFF_TF_START_MS
    movi    a8, 0; s16i a8, a4, WAPP_OFF_TF_RX_LEN
    movi    a8, 2; s8i a8, a4, WAPP_OFF_TF_STATE
    l32i    a12, sp, 0; beqz a12, .Ltfp_ret0
    movi    a10, g_wifi_mac; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Ltfp_ret0
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; beqz a8, .Ltfp_ret0; callx8 a8
    movi    a2, 1; retw.n

.Ltfp_conn:
    l32i    a8, a4, WAPP_OFF_TF_START_MS; sub a8, a2, a8
    movi    a9, 8000; bgeu a8, a9, .Ltfp_to
    l8ui    a6, a4, WAPP_OFF_TF_SOCK
    slli    a7, a6, 6; addi a7, a7, NET_OFF_SOCKS; movi a8, g_wifi_net; add a7, a8, a7
    l8ui    a8, a7, TCP_OFF_STATE
    beqz    a8, .Ltfp_fail
    bnei    a8, TCP_ST_ESTABLISHED, .Ltfp_ret0
    /* Established! Build and send GET /time/<16hex> HTTP/1.0 */
    movi    a8, g_wifi_tf_host; movi a9, 0
1:  add     a10, a8, a9; l8ui a10, a10, 0; beqz a10, 2f; addi a9, a9, 1; j 1b
2:  addi    a10, a4, WAPP_OFF_TF_NONCE
    mov     a11, a8
    mov     a12, a9
    movi    a13, g_wifi_app_tx
    call8   mc_wapp_timefetch_build_req
    mov     a13, a10
    movi    a10, g_wifi_net; mov a11, a6; movi a12, g_wifi_app_tx; movi a14, g_wifi_eth_tx
    call8   mc_tcp_send
    movi    a8, 3; s8i a8, a4, WAPP_OFF_TF_STATE
    beqz    a10, .Ltfp_ret0
    mov     a12, a10; movi a10, g_wifi_mac; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Ltfp_ret0
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; beqz a8, .Ltfp_ret0; callx8 a8
    movi    a2, 1; retw.n

.Ltfp_wait:
    l32i    a8, a4, WAPP_OFF_TF_START_MS; sub a8, a2, a8
    movi    a9, 8000; bgeu a8, a9, .Ltfp_to
    l8ui    a6, a4, WAPP_OFF_TF_SOCK
    slli    a7, a6, 6; addi a7, a7, NET_OFF_SOCKS; movi a8, g_wifi_net; add a7, a8, a7
    l8ui    a8, a7, TCP_OFF_STATE
    bnez    a8, .Ltfp_ret0
    /* Socket closed by server -> finalize parse */
    movi    a10, g_wifi_tf_rx
    l16ui   a11, a4, WAPP_OFF_TF_RX_LEN
    addi    a12, a4, WAPP_OFF_TF_TOKEN
    call8   mc_wapp_timefetch_parse_rsp
    movi    a8, 85; bne a10, a8, .Ltfp_fail
    movi    a8, 4; s8i a8, a4, WAPP_OFF_TF_STATE
    movi    a2, 0; retw.n

.Ltfp_to:
    l8ui    a6, a4, WAPP_OFF_TF_SOCK
    bgeui   a6, TCPSOCK_MAX, .Ltfp_fail
    slli    a7, a6, 6; addi a7, a7, NET_OFF_SOCKS; movi a8, g_wifi_net; add a7, a8, a7
    movi    a8, 0; s8i a8, a7, TCP_OFF_STATE
.Ltfp_fail:
    movi    a8, 5; s8i a8, a4, WAPP_OFF_TF_STATE
.Ltfp_ret0:
    movi    a2, 0; retw.n
    .size _wrt_tf_poll, .-_wrt_tf_poll

    .align 4
    .literal_position
    .type _wrt_tf_rx, @function
_wrt_tf_rx:
    /* a2=data, a3=len */
    entry   sp, 32
    movi    a4, g_wifi_app
    l16ui   a5, a4, WAPP_OFF_TF_RX_LEN
    movi    a6, 512
    movi    a7, g_wifi_tf_rx
    movi    a8, 0
1:  bgeu    a8, a3, 2f
    bgeu    a5, a6, 2f
    add     a9, a2, a8; l8ui a9, a9, 0
    add     a10, a7, a5; s8i a9, a10, 0
    addi    a5, a5, 1; addi a8, a8, 1; j 1b
2:  s16i    a5, a4, WAPP_OFF_TF_RX_LEN
    mov     a10, a7
    mov     a11, a5
    addi    a12, a4, WAPP_OFF_TF_TOKEN
    call8   mc_wapp_timefetch_parse_rsp
    movi    a8, 85
    bne     a10, a8, 3f
    /* Full 85-byte token parsed! Send FIN if still open, then free socket immediately */
    l8ui    a6, a4, WAPP_OFF_TF_SOCK
    bgeui   a6, TCPSOCK_MAX, 4f
    slli    a7, a6, 6; addi a7, a7, NET_OFF_SOCKS; movi a8, g_wifi_net; add a7, a8, a7
    l8ui    a8, a7, TCP_OFF_STATE
    bnei    a8, TCP_ST_ESTABLISHED, 5f
    movi    a10, g_wifi_net; mov a11, a6; movi a12, g_wifi_eth_tx
    call8   mc_tcp_close
    beqz    a10, 5f
    mov     a12, a10; movi a10, g_wifi_mac; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, 5f
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; beqz a8, 5f; callx8 a8
5:  movi    a8, 0; s8i a8, a7, TCP_OFF_STATE
4:  movi    a8, 4; s8i a8, a4, WAPP_OFF_TF_STATE
3:  retw.n
    .size _wrt_tf_rx, .-_wrt_tf_rx

/* ============================================================================
 * TCP :5000 Companion / OTA Stream Framing (< len ... -> > len ...)
 * ============================================================================ */
    .section .text._wrt_comp_rx, "ax", @progbits
    .align 4
    .literal_position
    .type _wrt_tcp_tx, @function
_wrt_tcp_tx:
    /* a2=sock, a3=buf, a4=len */
    entry   sp, 32
    movi    a10, g_wifi_net
    mov     a11, a2
    mov     a12, a3
    mov     a13, a4
    movi    a14, g_wifi_eth_tx
    call8   mc_tcp_send
    beqz    a10, 1f
    mov     a12, a10
    movi    a10, g_wifi_mac
    movi    a11, g_wifi_eth_tx
    movi    a13, g_wifi_tx802
    movi    a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, 1f
    mov     a11, a10
    movi    a10, g_wifi_tx802
    movi    a8, hal_wifi_tx_raw
    beqz    a8, 1f
    callx8  a8
1:  retw.n
    .size _wrt_tcp_tx, .-_wrt_tcp_tx

    .align 4
    .literal_position
    .type _wrt_comp_rx, @function
_wrt_comp_rx:
    /* a2=sock, a3=data, a4=rem; a5=g_wifi_comp_rx, a6=cur, a7=need; sp+0=replied -> returns 0/1 */
    entry   sp, 48
    movi    a8, 0
    s32i    a8, sp, 0
    movi    a5, g_wifi_comp_rx
.Lwcr_outer:
    beqz    a4, .Lwcr_done
    movi    a8, g_wifi_comp_rx_len
    l32i    a6, a8, 0
    movi    a9, 512
    sub     a10, a9, a6
    bnez    a10, 1f
    movi    a6, 0
    movi    a10, 512
1:  /* take = min(a4, a10) */
    bltu    a4, a10, 2f
    mov     a11, a10
    j       3f
2:  mov     a11, a4
3:  movi    a12, 0
4:  bgeu    a12, a11, 5f
    add     a13, a3, a12
    l8ui    a13, a13, 0
    add     a14, a5, a6
    s8i     a13, a14, 0
    addi    a6, a6, 1
    addi    a12, a12, 1
    j       4b
5:  add     a3, a3, a11
    sub     a4, a4, a11

.Lwcr_parse:
    bltui   a6, 3, .Lwcr_save
    l8ui    a8, a5, 0
    movi    a9, COMP_FRAME_IN
    bne     a8, a9, .Lwcr_sh1
    l8ui    a8, a5, 1
    l8ui    a9, a5, 2
    slli    a9, a9, 8
    or      a8, a8, a9                      /* flen */
    beqz    a8, .Lwcr_sh1
    movi    a9, 300
    bltu    a9, a8, .Lwcr_sh1
    addi    a7, a8, 3                       /* need = flen + 3 */
    bltu    a6, a7, .Lwcr_save

    /* Complete frame at a5+3, len=a8 */
    l8ui    a9, a5, 3
    movi    a10, CMD_DEVICE_QUERY
    bne     a9, a10, .Lwcr_chk_mcrs

    /* Build 82-byte RESP_CODE_DEVICE_INFO at g_wifi_app_tx+3 */
    movi    a10, g_wifi_app_tx + 3
    movi    a11, 0
    movi    a12, 82
6:  add     a13, a10, a11
    movi    a14, 0
    s8i     a14, a13, 0
    addi    a11, a11, 1
    bltu    a11, a12, 6b
    movi    a11, RESP_CODE_DEVICE_INFO; s8i a11, a10, 0
    movi    a11, 14;  s8i a11, a10, 1
    movi    a11, 100; s8i a11, a10, 2
    movi    a11, 8;   s8i a11, a10, 3
    movi    a11, .Lwcli_fw_brand
    addi    a12, a10, 8
    movi    a13, 9
7:  l8ui    a14, a11, 0; s8i a14, a12, 0; addi a11, a11, 1; addi a12, a12, 1; addi a13, a13, -1; bnez a13, 7b
    movi    a11, g_board_cfg
    beqz    a11, 8f
    l32i    a11, a11, 28                    /* BCFG_OFF_NAME_PTR */
    bnez    a11, 9f
8:  movi    a11, .Lwcli_fw_brand
9:  addi    a12, a10, 20
    movi    a13, 39
10: beqz    a13, 11f
    l8ui    a14, a11, 0; beqz a14, 11f
    s8i     a14, a12, 0; addi a11, a11, 1; addi a12, a12, 1; addi a13, a13, -1; j 10b
11: movi    a11, .Lwcli_fw_ver
    addi    a12, a10, 60
    movi    a13, 14
12: l8ui    a14, a11, 0; s8i a14, a12, 0; addi a11, a11, 1; addi a12, a12, 1; addi a13, a13, -1; bnez a13, 12b
    movi    a11, g_wifi_app_tx
    movi    a12, COMP_FRAME_OUT; s8i a12, a11, 0
    movi    a12, 82; s8i a12, a11, 1
    movi    a12, 0;  s8i a12, a11, 2
    mov     a10, a2; movi a12, 85
    call8   _wrt_tcp_tx
    movi    a8, 1; s32i a8, sp, 0
    j       .Lwcr_shift

.Lwcr_chk_mcrs:
    movi    a10, MCRS_OPCODE
    bne     a9, a10, .Lwcr_chk_ota
    movi    a10, 2
    bltu    a8, a10, .Lwcr_shift
    l8ui    a10, a5, 4
    bnez    a10, .Lwcr_shift
    movi    a9, mc_mcrs_handle_cmd
    beqz    a9, .Lwcr_shift
    movi    a10, g_wifi_node_ptr
    l32i    a10, a10, 0
    addi    a11, a5, 3
    mov     a12, a8
    movi    a13, g_wifi_app_tx + 3
    movi    a14, 255
    callx8  a9
    beqz    a10, .Lwcr_shift
    movi    a11, g_wifi_app_tx
    movi    a12, COMP_FRAME_OUT
    s8i     a12, a11, 0
    s8i     a10, a11, 1
    srli    a12, a10, 8
    s8i     a12, a11, 2
    addi    a12, a10, 3
    mov     a10, a2
    call8   _wrt_tcp_tx
    movi    a8, 1
    s32i    a8, sp, 0
    j       .Lwcr_shift

.Lwcr_chk_ota:
    movi    a10, REQ_TYPE_OTA_BEGIN
    bltu    a9, a10, .Lwcr_shift
    movi    a10, REQ_TYPE_OTA_MANIFEST
    bltu    a10, a9, .Lwcr_shift
    mov     a10, a9
    movi    a9, mc_ota_dispatch_active
    beqz    a9, .Lwcr_shift
    addi    a11, a5, 4
    addi    a12, a8, -1
    movi    a13, g_wifi_app_tx + 4
    movi    a14, 255
    callx8  a9
    beqz    a10, .Lwcr_shift
    l8ui    a9, a5, 3
    movi    a11, g_wifi_app_tx
    movi    a12, COMP_FRAME_OUT; s8i a12, a11, 0
    addi    a12, a10, 1
    s8i     a12, a11, 1
    srli    a13, a12, 8; s8i a13, a11, 2
    s8i     a9, a11, 3
    addi    a12, a10, 4
    mov     a10, a2
    call8   _wrt_tcp_tx
    movi    a8, 1; s32i a8, sp, 0
    j       .Lwcr_shift

.Lwcr_sh1:
    movi    a7, 1
.Lwcr_shift:
    sub     a8, a6, a7
    movi    a9, 0
13: bgeu    a9, a8, 14f
    add     a10, a5, a7; add a10, a10, a9; l8ui a10, a10, 0
    add     a11, a5, a9; s8i a10, a11, 0
    addi    a9, a9, 1
    j       13b
14: mov     a6, a8
    j       .Lwcr_parse

.Lwcr_save:
    movi    a8, g_wifi_comp_rx_len
    s32i    a6, a8, 0
    j       .Lwcr_outer

.Lwcr_done:
    /* If peer closed via PSH+FIN, re-open port 5000 listener immediately */
    bgeui   a2, TCPSOCK_MAX, 15f
    slli    a8, a2, 6; addi a8, a8, NET_OFF_SOCKS; movi a9, g_wifi_net; add a8, a9, a8
    l8ui    a8, a8, TCP_OFF_STATE
    bnez    a8, 15f
    movi    a8, g_wifi_comp_rx_len; movi a9, 0; s32i a9, a8, 0
    movi    a10, g_wifi_net; movi a11, TCP_PORT_COMPANION; movi a12, TCP_ROLE_COMPANION
    call8   mc_tcp_listen
    movi    a8, g_wifi_app; s8i a10, a8, WAPP_OFF_COMP_LISTEN_SOCK
15: l32i    a2, sp, 0
    retw.n
    .size _wrt_comp_rx, .-_wrt_comp_rx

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

/* ============================================================================
 * MQTT Observer Publisher Queue, State Helpers & Periodic Status (nw.ommesh.ru)
 * ============================================================================ */
    .section .text.mc_wifi_rt_mqtt, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wifi_rt_mqtt_push
    .type mc_wifi_rt_mqtt_push, @function
mc_wifi_rt_mqtt_push:
    /* a2=raw, a3=raw_len, a4=rx_meta -> 1 queued, 0 dropped */
    entry   sp, 16
    movi    a8, g_wifi_active
    l32i    a8, a8, 0
    beqz    a8, .Lmqp_no
    beqz    a2, .Lmqp_no
    beqz    a3, .Lmqp_no
    movi    a8, 255
    bltu    a8, a3, .Lmqp_no
    movi    a5, g_mqtt_q_tail
    l32i    a6, a5, 0
    addi    a7, a6, 1
    extui   a7, a7, 0, 3                    /* next = (tail + 1) & 7 */
    movi    a8, g_mqtt_q_head
    l32i    a8, a8, 0
    beq     a7, a8, .Lmqp_no                /* queue full */
    /* slot = g_mqtt_q + tail * 264 = (tail << 8) + (tail << 3) */
    slli    a8, a6, 8
    slli    a9, a6, 3
    add     a8, a8, a9
    movi    a9, g_mqtt_q
    add     a8, a9, a8
    s16i    a3, a8, 0
    s32i    a4, a8, 4
    addi    a9, a8, 8
    movi    a10, 0
1:  bgeu    a10, a3, 2f
    add     a11, a2, a10
    l8ui    a11, a11, 0
    add     a12, a9, a10
    s8i     a11, a12, 0
    addi    a10, a10, 1
    j       1b
2:  s32i    a7, a5, 0
    movi    a2, 1
    retw.n
.Lmqp_no:
    movi    a2, 0
    retw.n
    .size mc_wifi_rt_mqtt_push, .-mc_wifi_rt_mqtt_push

    .align 4
    .literal_position
    .globl mc_wifi_rt_mqtt_request_status
    .type mc_wifi_rt_mqtt_request_status, @function
mc_wifi_rt_mqtt_request_status:
    entry   sp, 16
    movi    a3, g_wifi_mqtt_st_due
    movi    a4, 1
    s32i    a4, a3, 0
    retw.n
    .size mc_wifi_rt_mqtt_request_status, .-mc_wifi_rt_mqtt_request_status

    .align 4
    .literal_position
    .globl mc_wifi_rt_set_noise_floor
    .type mc_wifi_rt_set_noise_floor, @function
mc_wifi_rt_set_noise_floor:
    entry   sp, 16
    movi    a3, g_wifi_mqtt_nf
    s32i    a2, a3, 0
    retw.n
    .size mc_wifi_rt_set_noise_floor, .-mc_wifi_rt_set_noise_floor

    .align 4
    .literal_position
    .type _wrt_mqtt_enabled, @function
_wrt_mqtt_enabled:
    /* returns 1 if ommesh MQTT is enabled and IATA != "UNSET", else 0 */
    entry   sp, 16
    movi    a8, g_rptr_mqtt_brokers
    beqz    a8, .Lme_chk_iata
    l32i    a9, a8, 0
    extui   a9, a9, 3, 1                    /* bit 3 (0x08) = ommesh */
    beqz    a9, .Lme_off
.Lme_chk_iata:
    movi    a8, g_rptr_mqtt_iata
    beqz    a8, .Lme_on
    l8ui    a9, a8, 0
    movi    a10, 'U'; bne a9, a10, .Lme_on
    l8ui    a9, a8, 1
    movi    a10, 'N'; bne a9, a10, .Lme_on
    l8ui    a9, a8, 2
    movi    a10, 'S'; bne a9, a10, .Lme_on
    l8ui    a9, a8, 3
    movi    a10, 'E'; bne a9, a10, .Lme_on
    l8ui    a9, a8, 4
    movi    a10, 'T'; bne a9, a10, .Lme_on
    l8ui    a9, a8, 5
    beqz    a9, .Lme_off
.Lme_on:
    movi    a2, 1
    retw.n
.Lme_off:
    movi    a2, 0
    retw.n
    .size _wrt_mqtt_enabled, .-_wrt_mqtt_enabled

    .align 4
    .literal_position
    .type _wrt_mqtt_drop, @function
_wrt_mqtt_drop:
    /* a2=now_ms, a3=backoff_ms */
    entry   sp, 16
    movi    a8, g_wifi_mqtt_sk
    l32i    a8, a8, 0
    bgeui   a8, TCPSOCK_MAX, 1f
    slli    a9, a8, 6
    addi    a9, a9, NET_OFF_SOCKS
    movi    a10, g_wifi_net
    add     a9, a10, a9
    movi    a10, 0
    s8i     a10, a9, TCP_OFF_STATE
1:  movi    a8, g_wifi_mqtt_st
    movi    a9, 0
    s32i    a9, a8, 0
    movi    a8, g_wifi_mqtt_rtx_len
    s32i    a9, a8, 0
    movi    a8, g_wifi_mqtt_ms
    s32i    a2, a8, 0
    movi    a8, g_wifi_mqtt_backoff
    s32i    a3, a8, 0
    retw.n
    .size _wrt_mqtt_drop, .-_wrt_mqtt_drop

    .align 4
    .literal_position
    .type _wrt_mqtt_publish, @function
_wrt_mqtt_publish:
    /* a2=node, a3=leaf_cstr, a4=json, a5=json_len, a6=retain(0/1), a7=now_ms -> 1/0 */
    entry   sp, 32
    beqz    a5, .Lmp_fail
    movi    a10, g_rptr_mqtt_iata
    addi    a11, a2, NODE_OFF_PUB_KEY
    mov     a12, a3
    movi    a13, g_wifi_mqtt_topic
    movi    a14, 96
    call8   mc_mqtt_format_topic
    beqz    a10, .Lmp_fail
    mov     a11, a10                        /* topic_len */
    /* Next non-zero packet_id (1..65535) */
    movi    a8, g_wifi_mqtt_pkt_id
    l32i    a9, a8, 0
    addi    a9, a9, 1
    extui   a9, a9, 0, 16
    bnez    a9, 1f
    movi    a9, 1
1:  s32i    a9, a8, 0
    /* Xtensa flags_and_id = (retain<<18) | (qos=1<<16) | pkt_id */
    slli    a14, a6, 18
    movi    a8, (1 << 16)
    or      a14, a14, a8
    or      a14, a14, a9
    movi    a10, g_wifi_mqtt_topic
    mov     a12, a4
    mov     a13, a5
    movi    a15, g_wifi_mqtt_rtx
    call8   mc_mqtt_encode_publish
    beqz    a10, .Lmp_fail
    mov     a12, a10
    /* Record SEQ & length for stop-and-wait TCP ARQ */
    movi    a8, g_wifi_mqtt_sk
    l32i    a10, a8, 0
    slli    a8, a10, 6
    addi    a8, a8, NET_OFF_SOCKS
    movi    a9, g_wifi_net
    add     a8, a9, a8
    l32i    a9, a8, TCP_OFF_SND_NXT
    movi    a8, g_wifi_mqtt_rtx_seq; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_rtx_len; s32i a12, a8, 0
    movi    a8, g_wifi_mqtt_rtx_try; movi a9, 0; s32i a9, a8, 0
    movi    a11, g_wifi_mqtt_rtx
    call8   _wrt_tcp_tx
    movi    a8, g_wifi_mqtt_pub_cnt
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
    movi    a8, g_wifi_mqtt_ms; s32i a7, a8, 0
    movi    a8, g_wifi_mqtt_tx_ms; s32i a7, a8, 0
    movi    a8, g_wifi_ps_ms; s32i a7, a8, 0
    movi    a2, 1
    retw.n
.Lmp_fail:
    movi    a2, 0
    retw.n
    .size _wrt_mqtt_publish, .-_wrt_mqtt_publish

    .align 4
    .literal_position
    .type _wrt_mqtt_up_poll, @function
_wrt_mqtt_up_poll:
    /* a2=node, a3=now_ms */
    entry   sp, 32
    /* 1. Verify TCP socket still ESTABLISHED */
    movi    a8, g_wifi_mqtt_sk
    l32i    a4, a8, 0
    bgeui   a4, TCPSOCK_MAX, .Lmup_drop
    slli    a5, a4, 6
    addi    a5, a5, NET_OFF_SOCKS
    movi    a10, g_wifi_net
    add     a5, a10, a5                     /* a5 = sock ptr (callee-saved!) */
    l8ui    a8, a5, TCP_OFF_STATE
    bnei    a8, TCP_ST_ESTABLISHED, .Lmup_drop

    /* 1b. Stop-and-Wait TCP ARQ: wait for TCP ACK (SND_UNA == SND_NXT), retransmit every 600ms */
    movi    a6, g_wifi_mqtt_rtx_len
    l32i    a7, a6, 0
    beqz    a7, .Lmup_arq_ok
    l32i    a8, a5, TCP_OFF_SND_UNA
    l32i    a9, a5, TCP_OFF_SND_NXT
    bne     a8, a9, .Lmup_arq_wait
    /* Confirmed by TCP ACK! */
    movi    a8, 0
    s32i    a8, a6, 0
    movi    a8, g_wifi_mqtt_rx_ms
    s32i    a3, a8, 0
    j       .Lmup_arq_ok
.Lmup_arq_wait:
    movi    a8, g_wifi_mqtt_tx_ms
    l32i    a9, a8, 0
    sub     a9, a3, a9
    movi    a10, 600
    bltu    a9, a10, .Lmup_done
    movi    a8, g_wifi_mqtt_rtx_try
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
    movi    a10, 6
    bgeu    a9, a10, .Lmup_close_drop
    /* Retransmit exact same TCP SEQ from g_wifi_mqtt_rtx */
    movi    a8, g_wifi_mqtt_rtx_seq
    l32i    a9, a8, 0
    s32i    a9, a5, TCP_OFF_SND_NXT
    mov     a10, a4
    movi    a11, g_wifi_mqtt_rtx
    mov     a12, a7
    call8   _wrt_tcp_tx
    movi    a8, g_wifi_mqtt_tx_ms; s32i a3, a8, 0
    movi    a8, g_wifi_ps_ms;      s32i a3, a8, 0
    retw.n
.Lmup_arq_ok:

    /* 2. Check silent timeout (65s without CONNACK/ACK/PUBACK/PINGRESP) */
    movi    a8, g_wifi_mqtt_rx_ms
    l32i    a9, a8, 0
    sub     a9, a3, a9
    movi    a10, 65000
    bgeu    a9, a10, .Lmup_close_drop

    /* 3. Refresh Ed25519 JWT before 1h expiry (50 min = 3,000,000 ms) */
    movi    a8, g_wifi_mqtt_conn_ms
    l32i    a9, a8, 0
    sub     a9, a3, a9
    movi    a10, 3000000
    bgeu    a9, a10, .Lmup_refresh

    /* 4. Status publish (immediately on connect, on CLI request, or every 300s) */
    movi    a8, g_wifi_mqtt_st_due
    l32i    a9, a8, 0
    bnez    a9, .Lmup_do_status
    movi    a8, g_wifi_mqtt_st_ms
    l32i    a9, a8, 0
    sub     a9, a3, a9
    movi    a10, 300000
    bltu    a9, a10, .Lmup_chk_q
.Lmup_do_status:
    movi    a8, g_wifi_mqtt_st_due; movi a9, 0; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_st_ms;  s32i a3, a8, 0
    /* Model name from g_board_cfg + 28 if available */
    movi    a11, 0
    movi    a8, g_board_cfg
    beqz    a8, 1f
    l32i    a11, a8, 28
1:  mov     a10, a2
    movi    a8, g_wifi_mqtt_nf; l32i a12, a8, 0
    movi    a13, 1                          /* online = 1 */
    movi    a14, g_wifi_mqtt_json
    movi    a15, 1152
    call8   mc_mqtt_format_status_json
    mov     a13, a10
    mov     a10, a2
    movi    a11, .Lwcli_om_st
    movi    a12, g_wifi_mqtt_json
    movi    a14, 1                          /* retain = 1 */
    mov     a15, a3
    call8   _wrt_mqtt_publish
    retw.n

.Lmup_chk_q:
    /* 5. Drain 1 queued LoRa packet per poll (pace >= 40ms between TCP segments) */
    movi    a8, g_mqtt_q_head
    l32i    a6, a8, 0
    movi    a9, g_mqtt_q_tail
    l32i    a10, a9, 0
    beq     a6, a10, .Lmup_chk_ping
    movi    a9, g_wifi_mqtt_tx_ms
    l32i    a10, a9, 0
    beqz    a10, .Lmup_pop
    sub     a10, a3, a10
    movi    a11, 40
    bltu    a10, a11, .Lmup_done
.Lmup_pop:
    slli    a7, a6, 8
    slli    a9, a6, 3
    add     a7, a7, a9
    movi    a9, g_mqtt_q
    add     a7, a9, a7                      /* a7 = slot ptr */
    addi    a6, a6, 1
    extui   a6, a6, 0, 3
    s32i    a6, a8, 0
    mov     a10, a2
    addi    a11, a7, 8                      /* raw */
    l16ui   a12, a7, 0                      /* raw_len */
    l32i    a13, a7, 4                      /* rx_meta */
    movi    a14, g_wifi_mqtt_json
    movi    a15, 1152
    call8   mc_mqtt_format_packet_json
    mov     a13, a10
    mov     a10, a2
    movi    a11, .Lwcli_om_pkt
    movi    a12, g_wifi_mqtt_json
    movi    a14, 0                          /* retain = 0 */
    mov     a15, a3
    call8   _wrt_mqtt_publish
    retw.n

.Lmup_chk_ping:
    /* 6. Keepalive PINGREQ every 22s (keepalive=30s, tracked by TCP ARQ!) */
    movi    a8, g_wifi_mqtt_ms
    l32i    a9, a8, 0
    sub     a9, a3, a9
    movi    a10, 22000
    bltu    a9, a10, .Lmup_done
    s32i    a3, a8, 0
    movi    a10, g_wifi_mqtt_rtx
    call8   mc_wapp_mqtt_build_pingreq
    mov     a12, a10
    l32i    a9, a5, TCP_OFF_SND_NXT
    movi    a8, g_wifi_mqtt_rtx_seq; s32i a9, a8, 0
    movi    a8, g_wifi_mqtt_rtx_len; s32i a12, a8, 0
    movi    a8, g_wifi_mqtt_rtx_try; movi a9, 0; s32i a9, a8, 0
    mov     a10, a4
    movi    a11, g_wifi_mqtt_rtx
    call8   _wrt_tcp_tx
    movi    a8, g_wifi_mqtt_tx_ms; s32i a3, a8, 0
    movi    a8, g_wifi_ps_ms;      s32i a3, a8, 0
.Lmup_done:
    retw.n

.Lmup_refresh:
    movi    a10, g_wifi_net; mov a11, a4; movi a12, g_wifi_eth_tx
    call8   mc_tcp_close
    beqz    a10, 2f
    mov     a12, a10; movi a10, g_wifi_mac; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, 2f
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; beqz a8, 2f; callx8 a8
2:  mov     a10, a3; movi a11, 0; call8 _wrt_mqtt_drop
    retw.n
.Lmup_close_drop:
    movi    a10, g_wifi_net; mov a11, a4; movi a12, g_wifi_eth_tx
    call8   mc_tcp_close
    beqz    a10, .Lmup_drop
    mov     a12, a10; movi a10, g_wifi_mac; movi a11, g_wifi_eth_tx; movi a13, g_wifi_tx802; movi a14, 1600
    call8   mc_wifi_wrap_data
    beqz    a10, .Lmup_drop
    mov     a11, a10; movi a10, g_wifi_tx802; movi a8, hal_wifi_tx_raw; beqz a8, .Lmup_drop; callx8 a8
.Lmup_drop:
    mov     a10, a3; movi a11, 10000; call8 _wrt_mqtt_drop
    retw.n
    .size _wrt_mqtt_up_poll, .-_wrt_mqtt_up_poll

    .section .rodata.wifi_cli, "a", @progbits
.Lwcli_hex:     .ascii "0123456789ABCDEF"
.Lwcli_s_ota:   .ascii "start ota"
.Lwcli_s_wsta:  .ascii "wifi sta "
.Lwcli_s_wen:   .ascii "wifi espnow"
.Lwcli_s_wst:   .ascii "wifi status"
.Lwcli_s_wstop: .ascii "wifi stop"
.Lwcli_s_wps:   .ascii "wifi ps "
.Lwcli_s_fwrb:  .ascii "fw rollback"
.Lwcli_s_fwtcp: .ascii "fw tcp"
.Lwcli_s_wdiag: .ascii "wifi diag"
.Lwcli_s_wip:   .ascii "wifi ip"
.Lwcli_r_rb:    .ascii "OK rollback"
.Lwcli_r_tcp:   .ascii "OK TCP OTA :5000 15m"
.Lwcli_fw_brand: .asciz "ommesh-fw"
.Lwcli_fw_ver:   .ascii "ommesh-fw 1-rs"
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
.Lwcli_p_pub:   .ascii " pub="
.Lwcli_p_slp:   .ascii " slp="
.Lwcli_om_host: .asciz "nw.ommesh.ru"
.Lwcli_om_cid:  .ascii "mqtt_ommesh-"
.Lwcli_om_usr:  .ascii "v1_"
.Lwcli_om_pkt:  .asciz "packets"
.Lwcli_om_st:   .asciz "status"
.Lwcli_s_mqst:  .ascii "get mqtt.status"
.Lwcli_s_mqi:   .ascii "get mqtt.iata"
.Lwcli_s_smqi:  .ascii "set mqtt.iata "
.Lwcli_s_mqo:   .ascii "get mqtt.ommesh"
.Lwcli_s_smqo:  .ascii "set mqtt.ommesh "
.Lwcli_s_mqnow: .ascii "mqtt.status"
.Lwcli_r_mqnow: .ascii "OK mqtt status queued"
.Lwcli_r_gt:    .ascii "> "
.Lwcli_r_mqon:  .ascii "> on"
.Lwcli_r_mqoff: .ascii "> off"
.Lwcli_r_ok:    .ascii "OK"
.Lwcli_r_oms:   .ascii "OMS"
.Lwcli_m_wifi:  .ascii "wifi:"
.Lwcli_m_ntp:   .ascii " ntp:"
.Lwcli_m_iata:  .ascii " iata:"
.Lwcli_m_om:    .ascii " ommesh:"
.Lwcli_m_pub:   .ascii " pub="
.Lwcli_m_up:    .ascii "up"
.Lwcli_m_ok:    .ascii "ok"
.Lwcli_m_no:    .ascii "no"
.Lwcli_m_dn:    .ascii "off"
.Lwcli_m_wt:    .ascii "wait"
.Lwcli_m_cn:    .ascii "conn"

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
    movi    a8, g_ps_state
    beqz    a8, 1f
    movi    a9, 1
    s8i     a9, a8, PS_OFF_BRIDGE_ACTIVE
1:  movi    a8, g_wifi_node_ptr
    l32i    a8, a8, 0
    beqz    a8, 2f
    l16ui   a9, a8, NODE_OFF_FLAGS
    movi    a10, ~NODE_FLAG_POWERSAVING
    and     a9, a9, a10
    s16i    a9, a8, NODE_OFF_FLAGS
2:  mov     a10, a5; movi a11, .Lwcli_r_en; movi a12, 14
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
    /* 4b2. "fw tcp" -> hold Wi-Fi awake for 15 min for TCP :5000 OTA */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_fwtcp; movi a13, 6
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_dg
    movi    a8, 900000
    add     a8, a4, a8
    movi    a9, 1
    or      a8, a8, a9
    movi    a9, g_wifi_tcp_ota_until
    s32i    a8, a9, 0
    mov     a10, a4
    movi    a11, 0
    call8   _wrt_ps_wake
    mov     a10, a5; movi a11, .Lwcli_r_tcp; movi a12, 20
    call8   _wcli_cp
    sub     a2, a10, a5
    retw.n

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
    beqz    a10, .Lwcli_chk_mqtt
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
    movi    a11, .Lwcli_p_pub; movi a12, 5; call8 _wcli_cp
    movi    a8, g_wifi_mqtt_pub_cnt; l32i a11, a8, 0; call8 _wcli_u32
    movi    a11, .Lwcli_p_slp; movi a12, 5; call8 _wcli_cp
    movi    a8, g_wifi_ps_cnt; l32i a11, a8, 0; call8 _wcli_u32
    sub     a2, a10, a5
    retw.n

.Lwcli_chk_mqtt:
    /* 6. "mqtt.status" -> queue immediate MQTT status publish */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_mqnow; movi a13, 11
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_mqst
    call8   mc_wifi_rt_mqtt_request_status
    mov     a10, a5; movi a11, .Lwcli_r_mqnow; movi a12, 21; call8 _wcli_cp
    sub     a2, a10, a5
    retw.n

.Lwcli_chk_mqst:
    /* 7. "get mqtt.status" */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_mqst; movi a13, 15
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_mqi
    mov     a10, a5; movi a11, .Lwcli_m_wifi; movi a12, 5; call8 _wcli_cp
    movi    a8, g_wifi_mac; l8ui a8, a8, WIFI_OFF_STATE
    movi    a11, .Lwcli_m_dn; movi a12, 3
    bnei    a8, WIFI_ST_CONNECTED, 1f
    movi    a11, .Lwcli_m_up; movi a12, 2
1:  call8   _wcli_cp
    movi    a11, .Lwcli_m_ntp; movi a12, 5; call8 _wcli_cp
    movi    a8, g_wifi_net; l32i a8, a8, NET_OFF_SNTP_EPOCH
    movi    a11, .Lwcli_m_no; movi a12, 2
    beqz    a8, 2f
    movi    a11, .Lwcli_m_ok; movi a12, 2
2:  call8   _wcli_cp
    movi    a11, .Lwcli_m_iata; movi a12, 6; call8 _wcli_cp
    movi    a8, g_rptr_mqtt_iata
    beqz    a8, 3f
    l8ui    a9, a8, 0; beqz a9, 3f
    movi    a12, 0
4:  add     a9, a8, a12; l8ui a9, a9, 0; beqz a9, 5f; addi a12, a12, 1; bltui a12, 7, 4b
5:  mov     a11, a8; call8 _wcli_cp; j 6f
3:  movi    a11, .Lwcli_r_oms; movi a12, 3; call8 _wcli_cp
6:  movi    a11, .Lwcli_m_om; movi a12, 8; call8 _wcli_cp
    movi    a8, g_wifi_mqtt_st; l32i a8, a8, 0
    beqi    a8, 3, .Lms_up
    beqi    a8, 2, .Lms_cn
    beqi    a8, 1, .Lms_cn
    movi    a11, .Lwcli_m_wt; movi a12, 4
    j       .Lms_em
.Lms_cn:
    movi    a11, .Lwcli_m_cn; movi a12, 4; j .Lms_em
.Lms_up:
    movi    a11, .Lwcli_m_up; movi a12, 2
.Lms_em:
    call8   _wcli_cp
    movi    a11, .Lwcli_m_pub; movi a12, 5; call8 _wcli_cp
    movi    a8, g_wifi_mqtt_pub_cnt; l32i a11, a8, 0; call8 _wcli_u32
    sub     a2, a10, a5
    retw.n

.Lwcli_chk_mqi:
    /* 8. "get mqtt.iata" */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_mqi; movi a13, 13
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_smqi
    mov     a10, a5; movi a11, .Lwcli_r_gt; movi a12, 2; call8 _wcli_cp
    movi    a8, g_rptr_mqtt_iata
    beqz    a8, 1f
    l8ui    a9, a8, 0; beqz a9, 1f
    movi    a12, 0
2:  add     a9, a8, a12; l8ui a9, a9, 0; beqz a9, 3f; addi a12, a12, 1; bltui a12, 7, 2b
3:  mov     a11, a8; call8 _wcli_cp
    sub     a2, a10, a5; retw.n
1:  movi    a11, .Lwcli_r_oms; movi a12, 3; call8 _wcli_cp
    sub     a2, a10, a5; retw.n

.Lwcli_chk_smqi:
    /* 9. "set mqtt.iata <X>" */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_smqi; movi a13, 14
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_mqo
    movi    a8, g_rptr_mqtt_iata; beqz a8, .Lwcli_err
    addi    a9, a2, 14
    addi    a11, a3, -14
    movi    a12, 7
    bltu    a11, a12, 1f
    mov     a11, a12
1:  movi    a12, 0
2:  bgeu    a12, a11, 3f
    add     a13, a9, a12; l8ui a13, a13, 0
    movi    a14, 'a'; bltu a13, a14, 4f
    movi    a14, 'z'; bltu a14, a13, 4f
    addi    a13, a13, -32
4:  add     a14, a8, a12; s8i a13, a14, 0
    addi    a12, a12, 1; j 2b
3:  add     a14, a8, a12; movi a13, 0; s8i a13, a14, 0
    mov     a10, a5; movi a11, .Lwcli_r_ok; movi a12, 2; call8 _wcli_cp
    sub     a2, a10, a5; retw.n

.Lwcli_chk_mqo:
    /* 10. "get mqtt.ommesh" */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_mqo; movi a13, 15
    call8   _wcli_pfx
    beqz    a10, .Lwcli_chk_smqo
    call8   _wrt_mqtt_enabled
    movi    a11, .Lwcli_r_mqoff; movi a12, 5
    beqz    a10, 1f
    movi    a11, .Lwcli_r_mqon; movi a12, 4
1:  mov     a10, a5; call8 _wcli_cp
    sub     a2, a10, a5; retw.n

.Lwcli_chk_smqo:
    /* 11. "set mqtt.ommesh on|off" */
    mov     a10, a2; mov a11, a3; movi a12, .Lwcli_s_smqo; movi a13, 16
    call8   _wcli_pfx
    beqz    a10, .Lwcli_none
    movi    a8, g_rptr_mqtt_brokers; beqz a8, .Lwcli_err
    movi    a9, 17; bltu a3, a9, .Lwcli_err
    l8ui    a9, a2, 16
    l32i    a10, a8, 0
    movi    a11, '0'; beq a9, a11, 1f
    movi    a11, 'o'; bne a9, a11, 2f
    movi    a12, 18; bltu a3, a12, 2f
    l8ui    a11, a2, 17
    movi    a12, 'f'; beq a11, a12, 1f
2:  movi    a11, 0x08; or a10, a10, a11; s32i a10, a8, 0
    j       3f
1:  movi    a11, -9; and a10, a10, a11; s32i a10, a8, 0
    mov     a10, a4; movi a11, 0; call8 _wrt_mqtt_drop
3:  mov     a10, a5; movi a11, .Lwcli_r_ok; movi a12, 2; call8 _wcli_cp
    sub     a2, a10, a5; retw.n

.Lwcli_err:
    mov     a10, a5; movi a11, .Lwcli_r_err; movi a12, 8
    call8   _wcli_cp
    sub     a2, a10, a5
    retw.n
.Lwcli_none:
    movi    a2, 0
    retw.n
    .size mc_wifi_rt_cli, .-mc_wifi_rt_cli
