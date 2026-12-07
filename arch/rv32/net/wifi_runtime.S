/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Unified Wi-Fi Runtime Coordinator (~0.9 KB)
 * Connects hal_wifi_* <-> wifi_mac.S <-> net_ip.S <-> net_tcp.S <-> wifi_apps.S
 *
 * Exports:
 *   mc_wifi_rt_start_sta(ssid, ssid_len, pwd, pwd_len) -> i32
 *   mc_wifi_rt_start_ap_ota(ssid, ssid_len, pwd, pwd_len, ota_code, now_ms) -> i32
 *   mc_wifi_rt_start_espnow(channel) -> i32
 *   mc_wifi_rt_send_espnow(pkt_wire, pkt_len) -> i32
 *   mc_wifi_rt_poll(now_ms) -> i32 (event mask)
 *   mc_wifi_rt_get_ip(void) -> u32 (NBO IPv4)
 *   mc_wifi_rt_get_state(void) -> u32 (WIFI_ST_*)
 * ============================================================================ */
#include "meshcore_consts.inc"
#include "wifi_consts.inc"

    .weak hal_wifi_read_mac
    .weak hal_wifi_init
    .weak hal_wifi_set_channel
    .weak hal_wifi_set_bssid
    .weak hal_wifi_poll_rx
    .weak hal_wifi_tx_raw
    .weak hal_wifi_deinit
    .weak hal_wifi_diag
    .weak mc_ota_dispatch_active
    .weak mc_mcrs_handle_cmd
    .weak mc_timesync_note_set
    .weak g_rptr_mqtt_iata
    .weak g_rptr_mqtt_brokers

    .section .bss.wifi_runtime, "aw", @nobits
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

    .section .text.mc_wifi_rt_start_sta, "ax", @progbits
    .globl mc_wifi_rt_start_sta
    .type mc_wifi_rt_start_sta, @function
mc_wifi_rt_start_sta:
    /* a0=ssid, a1=ssid_len, a2=pwd, a3=pwd_len */
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3

    /* Read factory MAC into sp+0..5 */
    la      t0, hal_wifi_read_mac
    beqz    t0, .Lwrs_err
    mv      a0, sp
    call    hal_wifi_read_mac

    mv      a0, sp
    call    hal_wifi_init
    bnez    a0, .Lwrs_err

    la      a0, g_wifi_mac
    mv      a1, sp
    li      a2, WIFI_MODE_STA
    mv      a3, s0; mv a4, s1; mv a5, s2; mv a6, s3
    call    mc_wifi_init

    la      a0, g_wifi_net
    mv      a1, sp
    li      a2, 0
    call    mc_net_init

    la      a0, g_wifi_app
    call    mc_wapp_init

    /* Start TCP Companion listener on port 5000 */
    la      a0, g_wifi_net
    li      a1, TCP_PORT_COMPANION
    li      a2, TCP_ROLE_COMPANION
    call    mc_tcp_listen
    la      t0, g_wifi_app
    sb      a0, WAPP_OFF_COMP_LISTEN_SOCK(t0)

    /* Send initial Probe Request on ch 1 */
    la      a0, g_wifi_mac
    li      a1, WLAN_SUB_PROBE_REQ
    la      a2, g_wifi_tx802
    call    mc_wifi_build_mgmt
    mv      a1, a0
    la      a0, g_wifi_tx802
    call    hal_wifi_tx_raw

    la      t0, g_wifi_sntp_applied; sw zero, 0(t0)
    la      t0, g_wifi_mqtt_st;      sw zero, 0(t0)
    la      t0, g_wifi_mqtt_ms;      sw zero, 0(t0)
    la      t0, g_wifi_mqtt_backoff; sw zero, 0(t0)
    la      t0, g_wifi_mqtt_st_due;  sw zero, 0(t0)
    la      t0, g_wifi_mqtt_pub_cnt; sw zero, 0(t0)
    la      t0, g_wifi_mqtt_rtx_len; sw zero, 0(t0)
    la      t0, g_mqtt_q_head;       sw zero, 0(t0)
    la      t0, g_mqtt_q_tail;       sw zero, 0(t0)
    la      t0, g_wifi_mqtt_nf; li t1, -115; sw t1, 0(t0)
    la      t0, g_wifi_active
    li      t1, 1
    sw      t1, 0(t0)
    li      a0, 0
    j       .Lwrs_ret
.Lwrs_err:
    li      a0, -1
.Lwrs_ret:
    lw      s3, 28(sp); lw s2, 32(sp); lw s1, 36(sp); lw s0, 40(sp); lw ra, 44(sp)
    addi    sp, sp, 48
    ret
    .size mc_wifi_rt_start_sta, .-mc_wifi_rt_start_sta

    .section .text.mc_wifi_rt_start_ap_ota, "ax", @progbits
    .globl mc_wifi_rt_start_ap_ota
    .type mc_wifi_rt_start_ap_ota, @function
mc_wifi_rt_start_ap_ota:
    /* a0=ssid, a1=ssid_len, a2=pwd, a3=pwd_len, a4=ota_code, a5=now_ms */
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5

    la      t0, hal_wifi_read_mac
    beqz    t0, .Lwra_err
    mv      a0, sp
    call    hal_wifi_read_mac
    mv      a0, sp
    call    hal_wifi_init
    bnez    a0, .Lwra_err

    li      a0, 6
    call    hal_wifi_set_channel

    la      a0, g_wifi_mac
    mv      a1, sp
    li      a2, WIFI_MODE_AP
    mv      a3, s0; mv a4, s1; mv a5, s2; mv a6, s3
    call    mc_wifi_init

    la      a0, g_wifi_net
    mv      a1, sp
    li      a2, 1                           /* AP 192.168.4.1 + DHCP server */
    call    mc_net_init

    la      a0, g_wifi_app
    call    mc_wapp_init

    la      a0, g_wifi_net
    li      a1, TCP_PORT_HTTP
    li      a2, TCP_ROLE_HTTP_OTA
    call    mc_tcp_listen
    la      t0, g_wifi_app
    sb      a0, WAPP_OFF_OTA_SOCK(t0)

    la      a0, g_wifi_app
    mv      a1, s4
    mv      a2, s5
    call    mc_wapp_ota_start

    la      t0, g_wifi_sntp_applied; sw zero, 0(t0)
    la      t0, g_wifi_mqtt_st;      sw zero, 0(t0)
    la      t0, g_wifi_mqtt_ms;      sw zero, 0(t0)
    la      t0, g_wifi_mqtt_backoff; sw zero, 0(t0)
    la      t0, g_wifi_mqtt_st_due;  sw zero, 0(t0)
    la      t0, g_wifi_mqtt_pub_cnt; sw zero, 0(t0)
    la      t0, g_wifi_mqtt_rtx_len; sw zero, 0(t0)
    la      t0, g_mqtt_q_head;       sw zero, 0(t0)
    la      t0, g_mqtt_q_tail;       sw zero, 0(t0)
    la      t0, g_wifi_mqtt_nf; li t1, -115; sw t1, 0(t0)
    la      t0, g_wifi_active
    li      t1, 1
    sw      t1, 0(t0)
    li      a0, 0
    j       .Lwra_ret
.Lwra_err:
    li      a0, -1
.Lwra_ret:
    lw      s5, 20(sp); lw s4, 24(sp); lw s3, 28(sp)
    lw      s2, 32(sp); lw s1, 36(sp); lw s0, 40(sp); lw ra, 44(sp)
    addi    sp, sp, 48
    ret
    .size mc_wifi_rt_start_ap_ota, .-mc_wifi_rt_start_ap_ota

    .section .text.mc_wifi_rt_send_espnow, "ax", @progbits
    .globl mc_wifi_rt_send_espnow
    .type mc_wifi_rt_send_espnow, @function
mc_wifi_rt_send_espnow:
    /* a0=pkt_wire, a1=pkt_len -> i32 */
    addi    sp, sp, -16
    sw      ra, 12(sp)
    la      t0, g_wifi_active
    lw      t0, 0(t0)
    beqz    t0, .Lwre_err
    mv      a2, a1
    mv      a1, a0
    la      a0, g_wifi_mac
    addi    a0, a0, WIFI_OFF_MAC
    la      a3, g_wifi_tx802
    call    mc_wapp_espnow_tx_bridge
    mv      a1, a0
    la      a0, g_wifi_tx802
    call    hal_wifi_tx_raw
    la      t0, g_wifi_app
    lw      t1, WAPP_OFF_ESPNOW_TX(t0)
    addi    t1, t1, 1
    sw      t1, WAPP_OFF_ESPNOW_TX(t0)
    j       .Lwre_ret
.Lwre_err:
    li      a0, -1
.Lwre_ret:
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
    .size mc_wifi_rt_send_espnow, .-mc_wifi_rt_send_espnow

    .section .text.mc_wifi_rt_poll, "ax", @progbits
    .globl mc_wifi_rt_poll
    .type mc_wifi_rt_poll, @function
mc_wifi_rt_poll:
    /* a0 = now_ms -> returns event code */
    /* sp+0=tx_len, +4=eth_len, +8=net_tx_len, +12=app_len, +16=app_sock, +20=rsp_len, +24=chunk_len */
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    sw      s2, 48(sp)
    mv      s0, a0                          /* now_ms */

    la      t0, g_wifi_active
    lw      t0, 0(t0)
    beqz    t0, .Lwrp_z

    /* 1. AP periodic 100ms Beacon */
    la      s1, g_wifi_mac
    lbu     t0, WIFI_OFF_MODE(s1)
    li      t1, WIFI_MODE_AP
    bne     t0, t1, .Lwrp_chk_dhcp
    lw      t0, WIFI_OFF_BEACON_MS(s1)
    sub     t1, s0, t0
    li      t2, 100
    bltu    t1, t2, .Lwrp_rx
    sw      s0, WIFI_OFF_BEACON_MS(s1)
    mv      a0, s1
    li      a1, WLAN_SUB_BEACON
    la      a2, g_wifi_tx802
    call    mc_wifi_build_mgmt
    mv      a1, a0
    la      a0, g_wifi_tx802
    call    hal_wifi_tx_raw
    j       .Lwrp_rx

.Lwrp_chk_dhcp:
    /* STA: while scanning (WIFI_ST_SCAN), hop channels 1..13 every 250ms */
    lbu     t0, WIFI_OFF_STATE(s1)
    li      t1, WIFI_ST_SCAN
    bne     t0, t1, .Lwrp_chk_conn
    lw      t0, WIFI_OFF_BEACON_MS(s1)
    sub     t1, s0, t0
    li      t2, 350
    bltu    t1, t2, .Lwrp_rx
    sw      s0, WIFI_OFF_BEACON_MS(s1)
    lbu     t0, WIFI_OFF_CHANNEL(s1)
    addi    t0, t0, 1
    li      t1, 14
    bltu    t0, t1, 1f
    li      t0, 1
1:  sb      t0, WIFI_OFF_CHANNEL(s1)
    la      t1, hal_wifi_set_channel
    beqz    t1, .Lwrp_rx
    mv      a0, t0
    call    hal_wifi_set_channel
    mv      a0, s1
    li      a1, WLAN_SUB_PROBE_REQ
    la      a2, g_wifi_tx802
    call    mc_wifi_build_mgmt
    mv      a1, a0
    la      a0, g_wifi_tx802
    call    hal_wifi_tx_raw
    j       .Lwrp_rx

.Lwrp_chk_conn:
    li      t1, WIFI_ST_CONNECTED
    bne     t0, t1, .Lwrp_not_conn
    la      t1, g_wifi_hs_tries
    sw      zero, 0(t1)
    j       .Lwrp_conn_ok
.Lwrp_not_conn:
    /* Drop any stale MQTT session while Wi-Fi is not CONNECTED */
    la      t1, g_wifi_mqtt_st
    lw      t2, 0(t1)
    beqz    t2, 1f
    mv      a0, s0
    li      a1, 0
    call    _wrt_mqtt_drop
    lbu     t0, WIFI_OFF_STATE(s1)
1:  /* Retransmit AUTH (st=2) or ASSOC_REQ (st=3) every 600ms; recover stuck EAPOL M1/M3 (st=4/5) after 4s */
    li      t1, WIFI_ST_AUTH
    beq     t0, t1, .Lwrp_retry_auth
    li      t1, WIFI_ST_ASSOC
    beq     t0, t1, .Lwrp_retry_assoc
    li      t1, WIFI_ST_EAPOL_M1
    beq     t0, t1, .Lwrp_eapol_to
    li      t1, WIFI_ST_EAPOL_M3
    bne     t0, t1, .Lwrp_rx
.Lwrp_eapol_to:
    lw      t0, WIFI_OFF_BEACON_MS(s1)
    sub     t1, s0, t0
    li      t2, 4000
    bltu    t1, t2, .Lwrp_rx
    sw      s0, WIFI_OFF_BEACON_MS(s1)
    lbu     t0, WIFI_OFF_FLAGS(s1)
    andi    t0, t0, ~WIFI_FLG_PTK_VALID
    sb      t0, WIFI_OFF_FLAGS(s1)
    li      t0, WIFI_ST_AUTH
    sb      t0, WIFI_OFF_STATE(s1)
    li      a1, WLAN_SUB_AUTH
    j       .Lwrp_retry_tx
.Lwrp_retry_auth:
    li      a1, WLAN_SUB_AUTH
    j       .Lwrp_retry_mgmt
.Lwrp_retry_assoc:
    li      a1, WLAN_SUB_ASSOC_REQ
.Lwrp_retry_mgmt:
    lw      t0, WIFI_OFF_BEACON_MS(s1)
    sub     t1, s0, t0
    li      t2, 600
    bltu    t1, t2, .Lwrp_rx
    sw      s0, WIFI_OFF_BEACON_MS(s1)
.Lwrp_retry_tx:
    la      t0, g_wifi_hs_tries
    lw      t1, 0(t0)
    addi    t1, t1, 1
    sw      t1, 0(t0)
    li      t2, 20
    bltu    t1, t2, 2f
    sw      zero, 0(t0)
    li      t1, WIFI_ST_SCAN
    sb      t1, WIFI_OFF_STATE(s1)
    j       .Lwrp_rx
2:  mv      a0, s1
    la      a2, g_wifi_tx802
    call    mc_wifi_build_mgmt
    mv      a1, a0
    la      a0, g_wifi_tx802
    call    hal_wifi_tx_raw
    j       .Lwrp_rx
.Lwrp_conn_ok:
    /* STA: if CONNECTED and DHCP_ST_DISCOVER/REQUEST every 2s -> send DHCP */
    la      t2, g_wifi_net
    lbu     t0, NET_OFF_DHCP_STATE(t2)
    li      t1, DHCP_ST_DISCOVER
    beq     t0, t1, .Lwrp_dhcp_d
    li      t1, DHCP_ST_REQUEST
    beq     t0, t1, .Lwrp_dhcp_r
    li      t1, DHCP_ST_BOUND
    bne     t0, t1, .Lwrp_rx
    /* DHCP bound -> sync SNTP RTC once, resolve GW ARP + DNS + SNTP, poll TimeFetch & MQTT */
    la      t3, g_wifi_node_ptr
    lw      t3, 0(t3)
    beqz    t3, .Lwrp_chk_gw
    lw      t0, NET_OFF_SNTP_EPOCH(t2)
    beqz    t0, .Lwrp_chk_gw
    la      t4, g_wifi_sntp_applied
    lw      t5, 0(t4)
    beq     t0, t5, .Lwrp_chk_gw
    sw      t0, 0(t4)
    sw      t0, NODE_OFF_RTC_SEC(t3)
    la      t4, g_wifi_sntp_ms
    sw      s0, 0(t4)
    la      t4, mc_timesync_note_set
    beqz    t4, .Lwrp_chk_gw
    mv      a0, t3
    li      a1, TIME_CLOCK_TRUSTED
    jalr    ra, t4, 0
    la      t2, g_wifi_net
.Lwrp_chk_gw:
    lw      a1, NET_OFF_GW(t2)
    beqz    a1, .Lwrp_chk_dns
    mv      a0, t2
    call    mc_net_arp_lookup
    beqz    a0, .Lwrp_need_gwarp
.Lwrp_chk_dns:
    la      t2, g_wifi_net
    lw      t0, NET_OFF_DNS_RESULT(t2)
    beqz    t0, .Lwrp_need_dnssntp
    mv      a0, s0
    call    _wrt_tf_poll
    bnez    a0, .Lwrp_rx
    la      t3, g_wifi_node_ptr
    lw      t3, 0(t3)
    beqz    t3, .Lwrp_rx
    la      t2, g_wifi_net
    lw      t0, NET_OFF_SNTP_EPOCH(t2)
    bnez    t0, .Lwrp_mq_poll
.Lwrp_need_dnssntp:
    la      t3, g_wifi_dns_ms; lw t0, 0(t3); sub t0, s0, t0
    li      t1, 2000; bltu t0, t1, .Lwrp_rx
    sw      s0, 0(t3)
    la      a0, g_wifi_net
    lw      t0, NET_OFF_DNS_RESULT(a0)
    beqz    t0, .Lwrp_need_dns
    li      a1, 0x0023EFD8
    la      a2, g_wifi_eth_tx
    call    mc_net_build_sntp
    j       .Lwrp_tx_eth
.Lwrp_mq_poll:
    /* Periodic 6-hour SNTP refresh to prevent long-term crystal drift */
    la      t0, g_wifi_sntp_ms
    lw      t1, 0(t0)
    sub     t1, s0, t1
    li      t2, 21600000
    bltu    t1, t2, 1f
    sw      s0, 0(t0)
    la      a0, g_wifi_net
    li      a1, 0x0023EFD8
    la      a2, g_wifi_eth_tx
    call    mc_net_build_sntp
    j       .Lwrp_tx_eth
1:  mv      a0, t3
    mv      a1, s0
    call    _wrt_mqtt_poll
    j       .Lwrp_rx
.Lwrp_need_gwarp:
    la      t3, g_wifi_dns_ms; lw t0, 0(t3); sub t0, s0, t0
    li      t1, 2000; bltu t0, t1, .Lwrp_rx
    sw      s0, 0(t3)
    la      a0, g_wifi_net; lw a1, NET_OFF_GW(a0); la a2, g_wifi_eth_tx
    call    mc_net_build_arp_req
    j       .Lwrp_tx_eth
.Lwrp_need_dns:
    la      a0, g_wifi_net; la a1, .Lwrt_om_host; li a2, 12; la a3, g_wifi_eth_tx
    call    mc_net_build_dns
.Lwrp_tx_eth:
    beqz    a0, .Lwrp_rx
    mv      a2, a0; mv a0, s1; la a1, g_wifi_eth_tx; la a3, g_wifi_tx802; li a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, .Lwrp_rx
    mv      a1, a0; la a0, g_wifi_tx802; call hal_wifi_tx_raw
    j       .Lwrp_rx
.Lwrp_dhcp_r:
    li      a1, DHCP_MSG_REQUEST
    j       .Lwrp_dhcp_tx
.Lwrp_dhcp_d:
    li      a1, DHCP_MSG_DISCOVER
.Lwrp_dhcp_tx:
    lw      t0, NET_OFF_DHCP_MS(t2)
    sub     t1, s0, t0
    li      t3, 2000
    bltu    t1, t3, .Lwrp_rx
    sw      s0, NET_OFF_DHCP_MS(t2)
    mv      a0, t2
    la      a2, g_wifi_eth_tx
    call    mc_net_build_dhcp
    mv      a2, a0
    mv      a0, s1
    la      a1, g_wifi_eth_tx
    la      a3, g_wifi_tx802
    li      a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, .Lwrp_rx
    mv      a1, a0
    la      a0, g_wifi_tx802
    call    hal_wifi_tx_raw

.Lwrp_rx:
    /* 2. Poll raw 802.11 RX frame */
    la      a0, g_wifi_rx802
    li      a1, 1600
    call    hal_wifi_poll_rx
    beqz    a0, .Lwrp_z
    la      t0, g_wifi_rx_cnt
    lw      t1, 0(t0)
    addi    t1, t1, 1
    sw      t1, 0(t0)

    /* Handle 802.11 frame via mc_wifi_handle_rx */
    mv      a2, a0
    mv      a0, s1
    la      a1, g_wifi_rx802
    la      a3, g_wifi_tx802
    addi    a4, sp, 0                       /* &tx_len */
    la      a5, g_wifi_eth_rx
    addi    a6, sp, 4                       /* &eth_len */
    call    mc_wifi_handle_rx
    mv      s2, a0                          /* callee-saved ev */
    li      t0, 3
    bne     s2, t0, 1f
    sw      s0, WIFI_OFF_BEACON_MS(s1)      /* reset handshake timer on mgmt/EAPOL progress */
1:

    /* If Beacon DS-IE moved us out of SCAN, tune to AP's true channel BEFORE TX! */
    lbu     t0, WIFI_OFF_STATE(s1)
    li      t1, WIFI_ST_SCAN
    beq     t0, t1, .Lwrp_ch_ok
    lbu     t0, WIFI_OFF_CHANNEL(s1)
    beqz    t0, .Lwrp_ch_ok
    la      t1, hal_wifi_set_channel
    beqz    t1, .Lwrp_ch_ok
    /* Only retune if state just changed (s2 == 3) */
    li      t2, 3
    bne     s2, t2, .Lwrp_ch_ok
    mv      a0, t0
    call    hal_wifi_set_channel
.Lwrp_ch_ok:
    /* Transmit any 802.11 management/EAPOL reply */
    lw      a1, 0(sp)
    beqz    a1, .Lwrp_ev
    la      a0, g_wifi_tx802
    call    hal_wifi_tx_raw
    /* If we just entered WIFI_ST_CONNECTED (M4 sent), wait 300ms before first DHCP Discover */
    lbu     t0, WIFI_OFF_STATE(s1)
    li      t1, WIFI_ST_CONNECTED
    bne     t0, t1, .Lwrp_ev
    la      t2, g_wifi_net
    lw      t0, NET_OFF_DHCP_MS(t2)
    bnez    t0, .Lwrp_ev
    addi    t0, s0, -1700
    bnez    t0, 1f
    li      t0, 1
1:  sw      t0, NET_OFF_DHCP_MS(t2)

.Lwrp_ev:
    li      t0, 1
    bne     s2, t0, .Lwrp_chk_en
    /* Ethernet frame ready -> dispatch into mc_net_rx_eth */
    la      a0, g_wifi_net
    la      a1, g_wifi_eth_rx
    lw      a2, 4(sp)
    mv      a3, s0
    la      a4, g_wifi_eth_tx
    addi    a5, sp, 8                       /* &net_tx_len */
    la      a6, g_wifi_app_rx
    addi    a7, sp, 12                      /* &app_len */
    addi    t0, sp, 16                      /* &app_sock */
    addi    sp, sp, -16
    sw      t0, 0(sp)
    call    mc_net_rx_eth
    addi    sp, sp, 16
    mv      s2, a0
    /* For TCP :5000 app data, let _wrt_comp_rx piggyback ACK on its PSH+ACK reply */
    li      t0, 1
    bne     s2, t0, .Lwrp_tx_eth2
    la      t0, g_wifi_app
    lbu     t1, WAPP_OFF_COMP_LISTEN_SOCK(t0)
    lw      t2, 16(sp)
    bne     t1, t2, .Lwrp_tx_eth2
    mv      a0, t2
    la      a1, g_wifi_app_rx
    lw      a2, 12(sp)
    call    _wrt_comp_rx
    bnez    a0, .Lwrp_ret_ev
    lw      a2, 8(sp)
    beqz    a2, .Lwrp_ret_ev
    mv      a0, s1; la a1, g_wifi_eth_tx; la a3, g_wifi_tx802; li a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, .Lwrp_ret_ev
    mv      a1, a0; la a0, g_wifi_tx802; call hal_wifi_tx_raw
    j       .Lwrp_ret_ev
.Lwrp_tx_eth2:
    /* Wrap & send any Ethernet TX reply (ARP/ICMP/DHCP/TCP ACK) */
    lw      a2, 8(sp)
    beqz    a2, .Lwrp_app
    mv      a0, s1
    la      a1, g_wifi_eth_tx
    la      a3, g_wifi_tx802
    li      a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, .Lwrp_app
    mv      a1, a0
    la      a0, g_wifi_tx802
    call    hal_wifi_tx_raw

.Lwrp_app:
    /* If TCP close/RST -> reset MQTT session or re-open port 5000 listener */
    li      t0, 2
    bne     s2, t0, .Lwrp_app_d
    la      t0, g_wifi_mqtt_st; lw t1, 0(t0)
    beqz    t1, .Lwrp_cl_comp
    la      t0, g_wifi_mqtt_sk; lw t1, 0(t0)
    lw      t2, 16(sp)
    bne     t1, t2, .Lwrp_cl_comp
    mv      a0, s0; li a1, 10000; call _wrt_mqtt_drop
    j       .Lwrp_ret_ev
.Lwrp_cl_comp:
    la      t0, g_wifi_app
    lbu     t1, WAPP_OFF_COMP_LISTEN_SOCK(t0)
    lw      t2, 16(sp)
    bne     t1, t2, .Lwrp_ret_ev
    la      t1, g_wifi_comp_rx_len; sw zero, 0(t1)
    la      a0, g_wifi_net; li a1, TCP_PORT_COMPANION; li a2, TCP_ROLE_COMPANION
    call    mc_tcp_listen
    la      t0, g_wifi_app; sb a0, WAPP_OFF_COMP_LISTEN_SOCK(t0)
    j       .Lwrp_ret_ev
.Lwrp_app_d:
    /* If TCP app data arrived -> dispatch MQTT, TimeFetch, TCP :5000 OTA, or HTTP OTA */
    li      t0, 1
    bne     s2, t0, .Lwrp_ret_ev
    la      t0, g_wifi_mqtt_st; lw t1, 0(t0)
    beqz    t1, .Lwrp_app_tf
    la      t2, g_wifi_mqtt_sk; lw t2, 0(t2)
    lw      t3, 16(sp)
    bne     t2, t3, .Lwrp_app_tf
    li      t4, 3
    beq     t1, t4, .Lwrp_mq_rx_up
    li      t4, 2
    bne     t1, t4, .Lwrp_ret_ev
    la      a0, g_wifi_app_rx; lw a1, 12(sp); call mc_wapp_mqtt_check_connack
    beqz    a0, .Lwrp_mq_refused
    la      t0, g_wifi_mqtt_st;      li t1, 3; sw t1, 0(t0)
    la      t0, g_wifi_mqtt_rx_ms;   sw s0, 0(t0)
    la      t0, g_wifi_mqtt_conn_ms; sw s0, 0(t0)
    la      t0, g_wifi_mqtt_st_ms;   sw s0, 0(t0)
    la      t0, g_wifi_mqtt_ms;      sw s0, 0(t0)
    la      t0, g_wifi_mqtt_tx_ms;   sw zero, 0(t0)
    la      t0, g_wifi_mqtt_backoff; sw zero, 0(t0)
    la      t0, g_wifi_mqtt_st_due;  li t1, 1; sw t1, 0(t0)
    la      t0, g_wifi_mqtt_pkt_id;  sw t1, 0(t0)
    j       .Lwrp_ret_ev
.Lwrp_mq_refused:
    mv      a0, s0; li a1, 10000; call _wrt_mqtt_drop
    j       .Lwrp_ret_ev
.Lwrp_mq_rx_up:
    la      t0, g_wifi_mqtt_rx_ms; sw s0, 0(t0)
    j       .Lwrp_ret_ev
.Lwrp_app_tf:
    la      t0, g_wifi_app
    lbu     t1, WAPP_OFF_TF_STATE(t0)
    li      t2, 3
    bne     t1, t2, .Lwrp_app_comp
    lbu     t1, WAPP_OFF_TF_SOCK(t0)
    lw      t2, 16(sp)
    bne     t1, t2, .Lwrp_app_comp
    la      a0, g_wifi_app_rx
    lw      a1, 12(sp)
    call    _wrt_tf_rx
    j       .Lwrp_ret_ev
.Lwrp_app_comp:
    lbu     t1, WAPP_OFF_COMP_LISTEN_SOCK(t0)
    lw      t2, 16(sp)
    bne     t1, t2, .Lwrp_app_ota
    mv      a0, t2
    la      a1, g_wifi_app_rx
    lw      a2, 12(sp)
    call    _wrt_comp_rx
    j       .Lwrp_ret_ev
.Lwrp_app_ota:
    lbu     t1, WAPP_OFF_OTA_SOCK(t0)
    lw      t2, 16(sp)
    bne     t1, t2, .Lwrp_ret_ev
    mv      a0, t0
    la      a1, g_wifi_app_rx
    lw      a2, 12(sp)
    mv      a3, s0
    la      a4, g_wifi_app_tx
    addi    a5, sp, 20                      /* &rsp_len */
    la      a6, g_wifi_eth_rx               /* scratch chunk */
    addi    a7, sp, 24                      /* &chunk_len */
    call    mc_wapp_ota_handle_http
    lw      a3, 20(sp)
    beqz    a3, .Lwrp_ret_ev
    la      a0, g_wifi_net
    lw      a1, 16(sp)
    la      a2, g_wifi_app_tx
    la      a4, g_wifi_eth_tx
    call    mc_tcp_send
    beqz    a0, .Lwrp_ret_ev
    mv      a2, a0
    mv      a0, s1
    la      a1, g_wifi_eth_tx
    la      a3, g_wifi_tx802
    li      a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, .Lwrp_ret_ev
    mv      a1, a0; la a0, g_wifi_tx802; call hal_wifi_tx_raw
    j       .Lwrp_ret_ev

.Lwrp_chk_en:
    li      t0, 2
    bne     s2, t0, .Lwrp_ret_ev
    la      t0, g_wifi_app
    lw      t1, WAPP_OFF_ESPNOW_RX(t0)
    addi    t1, t1, 1
    sw      t1, WAPP_OFF_ESPNOW_RX(t0)

.Lwrp_ret_ev:
    mv      a0, s2
    j       .Lwrp_done
.Lwrp_z:
    li      a0, 0
.Lwrp_done:
    lw      s2, 48(sp); lw s1, 52(sp); lw s0, 56(sp); lw ra, 60(sp)
    addi    sp, sp, 64
    ret
    .size mc_wifi_rt_poll, .-mc_wifi_rt_poll

    .section .text.mc_wifi_rt_getters, "ax", @progbits
    .globl mc_wifi_rt_get_ip
    .type mc_wifi_rt_get_ip, @function
mc_wifi_rt_get_ip:
    la      t0, g_wifi_net
    lw      a0, NET_OFF_IP(t0)
    ret
    .globl mc_wifi_rt_get_state
    .type mc_wifi_rt_get_state, @function
mc_wifi_rt_get_state:
    la      t0, g_wifi_mac
    lbu     a0, WIFI_OFF_STATE(t0)
    ret
    .globl mc_wifi_rt_set_node
    .type mc_wifi_rt_set_node, @function
mc_wifi_rt_set_node:
    la      t0, g_wifi_node_ptr
    sw      a0, 0(t0)
    ret
    .size mc_wifi_rt_set_node, .-mc_wifi_rt_set_node

/* ============================================================================
 * MQTT Observer Publisher Queue & Session FSM (nw.ommesh.ru, Tri-ISA Parity)
 * ============================================================================ */
    .section .text.mc_wifi_rt_mqtt, "ax", @progbits
    .globl mc_wifi_rt_mqtt_push
    .type mc_wifi_rt_mqtt_push, @function
mc_wifi_rt_mqtt_push:
    /* a0=raw, a1=raw_len, a2=rx_meta -> 1 queued, 0 dropped */
    la      t0, g_wifi_active; lw t0, 0(t0); beqz t0, .Lmqp_no
    beqz    a0, .Lmqp_no
    beqz    a1, .Lmqp_no
    li      t0, 255; bltu t0, a1, .Lmqp_no
    la      t1, g_mqtt_q_tail; lw t2, 0(t1)
    addi    t3, t2, 1; andi t3, t3, 7
    la      t4, g_mqtt_q_head; lw t4, 0(t4)
    beq     t3, t4, .Lmqp_no
    slli    t4, t2, 8; slli t5, t2, 3; add t4, t4, t5
    la      t5, g_mqtt_q; add t4, t5, t4
    sh      a1, 0(t4)
    sw      a2, 4(t4)
    addi    t5, t4, 8
    li      t0, 0
1:  bgeu    t0, a1, 2f
    add     t6, a0, t0; lbu t6, 0(t6)
    add     t2, t5, t0; sb t6, 0(t2)
    addi    t0, t0, 1; j 1b
2:  sw      t3, 0(t1)
    li      a0, 1; ret
.Lmqp_no:
    li      a0, 0; ret
    .size mc_wifi_rt_mqtt_push, .-mc_wifi_rt_mqtt_push

    .globl mc_wifi_rt_mqtt_request_status
    .type mc_wifi_rt_mqtt_request_status, @function
mc_wifi_rt_mqtt_request_status:
    la      t0, g_wifi_mqtt_st_due; li t1, 1; sw t1, 0(t0); ret
    .size mc_wifi_rt_mqtt_request_status, .-mc_wifi_rt_mqtt_request_status

    .globl mc_wifi_rt_set_noise_floor
    .type mc_wifi_rt_set_noise_floor, @function
mc_wifi_rt_set_noise_floor:
    la      t0, g_wifi_mqtt_nf; sw a0, 0(t0); ret
    .size mc_wifi_rt_set_noise_floor, .-mc_wifi_rt_set_noise_floor

    .type _wrt_mqtt_enabled, @function
_wrt_mqtt_enabled:
    la      t0, g_rptr_mqtt_brokers
    beqz    t0, .Lme_iata
    lw      t1, 0(t0)
    andi    t1, t1, 0x08
    beqz    t1, .Lme_off
.Lme_iata:
    la      t0, g_rptr_mqtt_iata
    beqz    t0, .Lme_on
    lbu     t1, 0(t0); li t2, 'U'; bne t1, t2, .Lme_on
    lbu     t1, 1(t0); li t2, 'N'; bne t1, t2, .Lme_on
    lbu     t1, 2(t0); li t2, 'S'; bne t1, t2, .Lme_on
    lbu     t1, 3(t0); li t2, 'E'; bne t1, t2, .Lme_on
    lbu     t1, 4(t0); li t2, 'T'; bne t1, t2, .Lme_on
    lbu     t1, 5(t0); beqz t1, .Lme_off
.Lme_on:
    li      a0, 1; ret
.Lme_off:
    li      a0, 0; ret
    .size _wrt_mqtt_enabled, .-_wrt_mqtt_enabled

    .type _wrt_mqtt_drop, @function
_wrt_mqtt_drop:
    /* a0=now_ms, a1=backoff_ms */
    la      t0, g_wifi_mqtt_sk; lw t1, 0(t0)
    li      t2, TCPSOCK_MAX; bgeu t1, t2, 1f
    slli    t1, t1, 6; addi t1, t1, NET_OFF_SOCKS; la t2, g_wifi_net; add t1, t2, t1
    sb      zero, TCP_OFF_STATE(t1)
1:  la      t0, g_wifi_mqtt_st;      sw zero, 0(t0)
    la      t0, g_wifi_mqtt_rtx_len; sw zero, 0(t0)
    la      t0, g_wifi_mqtt_ms;      sw a0, 0(t0)
    la      t0, g_wifi_mqtt_backoff; sw a1, 0(t0)
    ret
    .size _wrt_mqtt_drop, .-_wrt_mqtt_drop

    .type _wrt_mqtt_publish, @function
_wrt_mqtt_publish:
    /* a0=node, a1=leaf_cstr, a2=json, a3=json_len, a4=retain(0/1), a5=now_ms -> 1/0 */
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp)
    beqz    a3, .Lmp_fail
    mv      s0, a2; mv s1, a3; mv s2, a4; mv s3, a5
    mv      a2, a1
    addi    a1, a0, NODE_OFF_PUB_KEY
    la      a0, g_rptr_mqtt_iata
    la      a3, g_wifi_mqtt_topic
    li      a4, 96
    call    mc_mqtt_format_topic
    beqz    a0, .Lmp_fail
    mv      a1, a0                          /* topic_len */
    la      t0, g_wifi_mqtt_pkt_id; lw t1, 0(t0)
    addi    t1, t1, 1; li t2, 0xFFFF; and t1, t1, t2
    bnez    t1, 1f; li t1, 1
1:  sw      t1, 0(t0)
    /* RV32 flags_id = (retain<<0) | (qos=1<<1) | (pkt_id<<16) */
    slli    t1, t1, 16
    ori     t1, t1, 2                       /* qos=1 */
    or      a4, t1, s2                      /* retain */
    la      a0, g_wifi_mqtt_topic
    mv      a2, s0
    mv      a3, s1
    la      a5, g_wifi_mqtt_rtx
    li      a6, 1280
    call    mc_mqtt_encode_publish
    beqz    a0, .Lmp_fail
    mv      a2, a0
    la      t0, g_wifi_mqtt_sk; lw a0, 0(t0)
    slli    t1, a0, 6; addi t1, t1, NET_OFF_SOCKS; la t2, g_wifi_net; add t1, t2, t1
    lw      t2, TCP_OFF_SND_NXT(t1)
    la      t3, g_wifi_mqtt_rtx_seq; sw t2, 0(t3)
    la      t3, g_wifi_mqtt_rtx_len; sw a2, 0(t3)
    la      t3, g_wifi_mqtt_rtx_try; sw zero, 0(t3)
    la      a1, g_wifi_mqtt_rtx
    call    _wrt_tcp_tx
    la      t0, g_wifi_mqtt_pub_cnt; lw t1, 0(t0); addi t1, t1, 1; sw t1, 0(t0)
    la      t0, g_wifi_mqtt_ms;    sw s3, 0(t0)
    la      t0, g_wifi_mqtt_tx_ms; sw s3, 0(t0)
    li      a0, 1; j .Lmp_ret
.Lmp_fail:
    li      a0, 0
.Lmp_ret:
    lw      s3, 12(sp); lw s2, 16(sp); lw s1, 20(sp); lw s0, 24(sp); lw ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size _wrt_mqtt_publish, .-_wrt_mqtt_publish

    .type _wrt_mqtt_poll, @function
_wrt_mqtt_poll:
    /* a0=node, a1=now_ms */
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    mv      s0, a0                          /* node */
    mv      s1, a1                          /* now_ms */
    call    _wrt_mqtt_enabled
    beqz    a0, .Lmpo_ret
    la      t0, g_wifi_mqtt_st; lw s2, 0(t0)
    bnez    s2, .Lmpo_st1

    /* State 0 -> backoff, then TCP connect to nw.ommesh.ru:1883 */
    la      t0, g_wifi_mqtt_backoff; lw t1, 0(t0)
    beqz    t1, .Lmpo_dial
    la      t0, g_wifi_mqtt_ms; lw t2, 0(t0); sub t2, s1, t2
    bltu    t2, t1, .Lmpo_ret
.Lmpo_dial:
    la      a0, g_wifi_net; lw a1, NET_OFF_DNS_RESULT(a0)
    li      a2, TCP_PORT_MQTT; li a3, TCP_ROLE_MQTT1
    la      a4, g_wifi_eth_tx; addi a5, sp, 4
    call    mc_tcp_connect
    bltz    a0, .Lmpo_ret
    la      t0, g_wifi_mqtt_sk; sw a0, 0(t0)
    la      t0, g_wifi_mqtt_st; li t1, 1; sw t1, 0(t0)
    la      t0, g_wifi_mqtt_ms; sw s1, 0(t0)
    lw      a2, 4(sp); beqz a2, .Lmpo_ret
    la      a0, g_wifi_mac; la a1, g_wifi_eth_tx; la a3, g_wifi_tx802; li a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, .Lmpo_ret
    mv      a1, a0; la a0, g_wifi_tx802; call hal_wifi_tx_raw
    j       .Lmpo_ret

.Lmpo_st1:
    li      t0, 1; bne s2, t0, .Lmpo_st2
    la      t0, g_wifi_mqtt_sk; lw s3, 0(t0)
    slli    t1, s3, 6; addi t1, t1, NET_OFF_SOCKS; la t2, g_wifi_net; add t1, t2, t1
    lbu     t0, TCP_OFF_STATE(t1)
    li      t2, TCP_ST_ESTABLISHED; beq t0, t2, .Lmpo_conn
    beqz    t0, .Lmpo_drop10
    la      t0, g_wifi_mqtt_ms; lw t2, 0(t0); sub t2, s1, t2
    li      t3, 5000; bltu t2, t3, .Lmpo_ret
.Lmpo_drop10:
    mv      a0, s1; li a1, 10000; call _wrt_mqtt_drop
    j       .Lmpo_ret

.Lmpo_conn:
    /* Build cid="mqtt_ommesh-<6hex>" (18B) & user="v1_<64hex>" (67B) */
    la      a0, g_wifi_cid_buf; la a1, .Lwcli_om_cid; li a2, 12; call _wcli_cp
    li      t0, 0; la t4, .Lwcli_hex
1:  addi    t1, s0, NODE_OFF_PUB_KEY; add t1, t1, t0; lbu t1, 0(t1)
    srli    t2, t1, 4; add t2, t4, t2; lbu t2, 0(t2); sb t2, 0(a0)
    andi    t2, t1, 0xF; add t2, t4, t2; lbu t2, 0(t2); sb t2, 1(a0)
    addi    a0, a0, 2; addi t0, t0, 1; li t3, 3; bltu t0, t3, 1b
    sb      zero, 0(a0)
    la      a0, g_wifi_usr_buf; la a1, .Lwcli_om_usr; li a2, 3; call _wcli_cp
    li      t0, 0; la t4, .Lwcli_hex
2:  addi    t1, s0, NODE_OFF_PUB_KEY; add t1, t1, t0; lbu t1, 0(t1)
    srli    t2, t1, 4; add t2, t4, t2; lbu t2, 0(t2); sb t2, 0(a0)
    andi    t2, t1, 0xF; add t2, t4, t2; lbu t2, 0(t2); sb t2, 1(a0)
    addi    a0, a0, 2; addi t0, t0, 1; li t3, 32; bltu t0, t3, 2b
    sb      zero, 0(a0)
    /* Build Ed25519 JWT (aud="nw.ommesh.ru", len=12) into g_wifi_app_rx */
    addi    a0, s0, NODE_OFF_PRV_KEY
    addi    a1, s0, NODE_OFF_PUB_KEY
    la      a2, .Lwrt_om_host
    li      a3, 12
    lw      a4, NODE_OFF_RTC_SEC(s0)
    la      a5, g_wifi_app_rx
    li      a6, 444
    call    mc_jwt_build_ed25519
    beqz    a0, .Lmpo_ret
    /* RV32 mc_mqtt_encode_connect(cid,18, usr,67, jwt,jwt_len, 30, out, 1280) */
    li      t0, 1280; sw t0, 0(sp)
    mv      a5, a0
    la      a0, g_wifi_cid_buf; li a1, 18
    la      a2, g_wifi_usr_buf; li a3, 67
    la      a4, g_wifi_app_rx
    li      a6, 30
    la      a7, g_wifi_app_tx
    call    mc_mqtt_encode_connect
    beqz    a0, .Lmpo_ret
    mv      a2, a0; mv a0, s3; la a1, g_wifi_app_tx; call _wrt_tcp_tx
    la      t0, g_wifi_mqtt_st; li t1, 2; sw t1, 0(t0)
    la      t0, g_wifi_mqtt_ms; sw s1, 0(t0)
    j       .Lmpo_ret

.Lmpo_st2:
    li      t0, 2; bne s2, t0, .Lmpo_st3
    la      t0, g_wifi_mqtt_ms; lw t1, 0(t0); sub t1, s1, t1
    li      t2, 8000; bltu t1, t2, .Lmpo_ret
    j       .Lmpo_drop10

.Lmpo_st3:
    li      t0, 3; bne s2, t0, .Lmpo_ret
    la      t0, g_wifi_mqtt_sk; lw s3, 0(t0)
    li      t1, TCPSOCK_MAX; bgeu s3, t1, .Lmpo_drop10
    slli    t1, s3, 6; addi t1, t1, NET_OFF_SOCKS; la t2, g_wifi_net; add t1, t2, t1
    lbu     t0, TCP_OFF_STATE(t1)
    li      t2, TCP_ST_ESTABLISHED; bne t0, t2, .Lmpo_drop10
    /* Stop-and-Wait TCP ARQ */
    la      t3, g_wifi_mqtt_rtx_len; lw t4, 0(t3)
    beqz    t4, .Lmpo_arq_ok
    lw      t5, TCP_OFF_SND_UNA(t1)
    lw      t6, TCP_OFF_SND_NXT(t1)
    bne     t5, t6, .Lmpo_arq_wait
    sw      zero, 0(t3)
    la      t3, g_wifi_mqtt_rx_ms; sw s1, 0(t3)
    j       .Lmpo_arq_ok
.Lmpo_arq_wait:
    la      t3, g_wifi_mqtt_tx_ms; lw t5, 0(t3); sub t5, s1, t5
    li      t6, 600; bltu t5, t6, .Lmpo_ret
    la      t3, g_wifi_mqtt_rtx_try; lw t5, 0(t3); addi t5, t5, 1; sw t5, 0(t3)
    li      t6, 6; bgeu t5, t6, .Lmpo_cl_drop
    la      t3, g_wifi_mqtt_rtx_seq; lw t5, 0(t3); sw t5, TCP_OFF_SND_NXT(t1)
    mv      a0, s3; la a1, g_wifi_mqtt_rtx; mv a2, t4; call _wrt_tcp_tx
    la      t3, g_wifi_mqtt_tx_ms; sw s1, 0(t3)
    j       .Lmpo_ret
.Lmpo_arq_ok:
    /* 65s silent timeout */
    la      t0, g_wifi_mqtt_rx_ms; lw t1, 0(t0); sub t1, s1, t1
    li      t2, 65000; bgeu t1, t2, .Lmpo_cl_drop
    /* 50m JWT refresh */
    la      t0, g_wifi_mqtt_conn_ms; lw t1, 0(t0); sub t1, s1, t1
    li      t2, 3000000; bgeu t1, t2, .Lmpo_refresh
    /* Status publish */
    la      t0, g_wifi_mqtt_st_due; lw t1, 0(t0)
    bnez    t1, .Lmpo_do_st
    la      t0, g_wifi_mqtt_st_ms; lw t1, 0(t0); sub t1, s1, t1
    li      t2, 300000; bltu t1, t2, .Lmpo_chk_q
.Lmpo_do_st:
    la      t0, g_wifi_mqtt_st_due; sw zero, 0(t0)
    la      t0, g_wifi_mqtt_st_ms;  sw s1, 0(t0)
    mv      a0, s0
    la      a1, .Lwcli_model
    la      t0, g_wifi_mqtt_nf; lw a2, 0(t0)
    li      a3, 1
    la      a4, g_wifi_mqtt_json
    li      a5, 1152
    call    mc_mqtt_format_status_json
    mv      a3, a0; mv a0, s0; la a1, .Lwcli_om_st; la a2, g_wifi_mqtt_json; li a4, 1; mv a5, s1
    call    _wrt_mqtt_publish
    j       .Lmpo_ret
.Lmpo_chk_q:
    la      t0, g_mqtt_q_head; lw t1, 0(t0)
    la      t2, g_mqtt_q_tail; lw t3, 0(t2)
    beq     t1, t3, .Lmpo_chk_ping
    la      t2, g_wifi_mqtt_tx_ms; lw t3, 0(t2)
    beqz    t3, .Lmpo_pop
    sub     t3, s1, t3; li t4, 40; bltu t3, t4, .Lmpo_ret
.Lmpo_pop:
    slli    t2, t1, 8; slli t3, t1, 3; add t2, t2, t3
    la      t3, g_mqtt_q; add t2, t3, t2
    addi    t1, t1, 1; andi t1, t1, 7; sw t1, 0(t0)
    mv      a0, s0
    addi    a1, t2, 8
    lhu     a2, 0(t2)
    lw      a3, 4(t2)
    la      a4, g_wifi_mqtt_json
    li      a5, 1152
    call    mc_mqtt_format_packet_json
    mv      a3, a0; mv a0, s0; la a1, .Lwcli_om_pkt; la a2, g_wifi_mqtt_json; li a4, 0; mv a5, s1
    call    _wrt_mqtt_publish
    j       .Lmpo_ret
.Lmpo_chk_ping:
    la      t0, g_wifi_mqtt_ms; lw t1, 0(t0); sub t1, s1, t1
    li      t2, 22000; bltu t1, t2, .Lmpo_ret
    sw      s1, 0(t0)
    la      a0, g_wifi_mqtt_rtx; call mc_wapp_mqtt_build_pingreq
    mv      a2, a0
    slli    t1, s3, 6; addi t1, t1, NET_OFF_SOCKS; la t2, g_wifi_net; add t1, t2, t1
    lw      t2, TCP_OFF_SND_NXT(t1)
    la      t3, g_wifi_mqtt_rtx_seq; sw t2, 0(t3)
    la      t3, g_wifi_mqtt_rtx_len; sw a2, 0(t3)
    la      t3, g_wifi_mqtt_rtx_try; sw zero, 0(t3)
    mv      a0, s3; la a1, g_wifi_mqtt_rtx; call _wrt_tcp_tx
    la      t3, g_wifi_mqtt_tx_ms; sw s1, 0(t3)
    j       .Lmpo_ret
.Lmpo_refresh:
    la      a0, g_wifi_net; mv a1, s3; la a2, g_wifi_eth_tx; call mc_tcp_close
    beqz    a0, 3f
    mv      a2, a0; la a0, g_wifi_mac; la a1, g_wifi_eth_tx; la a3, g_wifi_tx802; li a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, 3f
    mv      a1, a0; la a0, g_wifi_tx802; call hal_wifi_tx_raw
3:  mv      a0, s1; li a1, 0; call _wrt_mqtt_drop
    j       .Lmpo_ret
.Lmpo_cl_drop:
    la      a0, g_wifi_net; mv a1, s3; la a2, g_wifi_eth_tx; call mc_tcp_close
    beqz    a0, .Lmpo_drop10
    mv      a2, a0; la a0, g_wifi_mac; la a1, g_wifi_eth_tx; la a3, g_wifi_tx802; li a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, .Lmpo_drop10
    mv      a1, a0; la a0, g_wifi_tx802; call hal_wifi_tx_raw
    j       .Lmpo_drop10
.Lmpo_ret:
    lw      s3, 28(sp); lw s2, 32(sp); lw s1, 36(sp); lw s0, 40(sp); lw ra, 44(sp)
    addi    sp, sp, 48
    ret
    .size _wrt_mqtt_poll, .-_wrt_mqtt_poll

/* ============================================================================
 * HTTP TimeFetch Client Transport (Tri-ISA Parity with ARM & Xtensa)
 * ============================================================================ */
    .section .rodata.wifi_tf, "a", @progbits
.Lwrt_om_host:
    .asciz "nw.ommesh.ru"

    .section .text.mc_wifi_rt_timefetch, "ax", @progbits
    .globl mc_wifi_rt_timefetch_online
    .type mc_wifi_rt_timefetch_online, @function
mc_wifi_rt_timefetch_online:
    la      t0, g_wifi_active; lw t0, 0(t0); beqz t0, .Ltfon_0
    la      t0, g_wifi_mac; lbu t0, WIFI_OFF_STATE(t0)
    li      t1, WIFI_ST_CONNECTED; bne t0, t1, .Ltfon_0
    la      t0, g_wifi_net; lbu t1, NET_OFF_DHCP_STATE(t0)
    li      t2, DHCP_ST_BOUND; bne t1, t2, .Ltfon_0
    lw      t1, NET_OFF_DNS_RESULT(t0); beqz t1, .Ltfon_0
    li      a0, 1; ret
.Ltfon_0:
    li      a0, 0; ret
    .size mc_wifi_rt_timefetch_online, .-mc_wifi_rt_timefetch_online

    .globl mc_wifi_rt_timefetch_start
    .type mc_wifi_rt_timefetch_start, @function
mc_wifi_rt_timefetch_start:
    /* a0=nonce8, a1=server_cstr -> 1 ok, 0 busy/offline */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    mv      s0, a0
    mv      s1, a1
    call    mc_wifi_rt_timefetch_online
    beqz    a0, .Ltfs_no
    la      t0, g_wifi_app
    lbu     t1, WAPP_OFF_TF_STATE(t0)
    bnez    t1, .Ltfs_no
    li      t1, 0
    li      t2, 8
1:  add     t3, s0, t1; lbu t3, 0(t3)
    addi    t4, t1, WAPP_OFF_TF_NONCE; add t4, t0, t4; sb t3, 0(t4)
    addi    t1, t1, 1; bltu t1, t2, 1b

    la      t5, g_wifi_tf_host
    li      t6, TCP_PORT_HTTP
    li      t1, 0
    beqz    s1, .Ltfs_def_h
2:  li      t2, 63; bgeu t1, t2, .Ltfs_h_end
    add     t3, s1, t1; lbu t4, 0(t3)
    beqz    t4, .Ltfs_h_end
    li      t2, ':'; beq t4, t2, .Ltfs_port
    add     t2, t5, t1; sb t4, 0(t2)
    addi    t1, t1, 1; j 2b
.Ltfs_port:
    add     t2, t5, t1; sb zero, 0(t2)
    addi    t3, t3, 1
    li      a2, 0
    li      a3, 10
3:  lbu     t4, 0(t3)
    addi    t4, t4, -'0'
    bgeu    t4, a3, 4f
    mul     a2, a2, a3
    add     a2, a2, t4
    addi    t3, t3, 1; j 3b
4:  beqz    a2, .Ltfs_chk_h
    li      a3, 65535; bgtu a2, a3, .Ltfs_chk_h
    mv      t6, a2
    j       .Ltfs_chk_h
.Ltfs_h_end:
    add     t2, t5, t1; sb zero, 0(t2)
.Ltfs_chk_h:
    bnez    t1, .Ltfs_go
.Ltfs_def_h:
    la      t2, .Lwrt_om_host
5:  lbu     t3, 0(t2); sb t3, 0(t5); addi t2, t2, 1; addi t5, t5, 1; bnez t3, 5b
.Ltfs_go:
    la      t1, g_wifi_net; lw t1, NET_OFF_DNS_RESULT(t1)
    sw      t1, WAPP_OFF_TF_IP(t0)
    sw      t6, WAPP_OFF_TF_PORT(t0)
    li      t1, 0xFF; sb t1, WAPP_OFF_TF_SOCK(t0)
    sh      zero, WAPP_OFF_TF_RX_LEN(t0)
    sw      zero, WAPP_OFF_TF_START_MS(t0)
    li      t1, 1; sb t1, WAPP_OFF_TF_STATE(t0)
    li      a0, 1
    j       .Ltfs_ret
.Ltfs_no:
    li      a0, 0
.Ltfs_ret:
    lw      s1, 20(sp); lw s0, 24(sp); lw ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_wifi_rt_timefetch_start, .-mc_wifi_rt_timefetch_start

    .globl mc_wifi_rt_timefetch_take
    .type mc_wifi_rt_timefetch_take, @function
mc_wifi_rt_timefetch_take:
    la      t0, g_wifi_app
    lbu     t1, WAPP_OFF_TF_STATE(t0)
    li      t2, 4; beq t1, t2, .Ltft_ok
    li      t2, 5; beq t1, t2, .Ltft_err
    li      a0, 0; ret
.Ltft_ok:
    li      t1, 0; li t2, 8
1:  addi    t3, t1, WAPP_OFF_TF_NONCE; add t3, t0, t3; lbu t3, 0(t3)
    add     t4, a0, t1; sb t3, 0(t4)
    addi    t1, t1, 1; bltu t1, t2, 1b
    li      t1, 0; li t2, 85
2:  addi    t3, t1, WAPP_OFF_TF_TOKEN; add t3, t0, t3; lbu t3, 0(t3)
    add     t4, a1, t1; sb t3, 0(t4)
    addi    t1, t1, 1; bltu t1, t2, 2b
    sb      zero, WAPP_OFF_TF_STATE(t0)
    li      a0, 1; ret
.Ltft_err:
    li      t1, 0; li t2, 8
3:  addi    t3, t1, WAPP_OFF_TF_NONCE; add t3, t0, t3; lbu t3, 0(t3)
    add     t4, a0, t1; sb t3, 0(t4)
    addi    t1, t1, 1; bltu t1, t2, 3b
    sb      zero, WAPP_OFF_TF_STATE(t0)
    li      a0, -1; ret
    .size mc_wifi_rt_timefetch_take, .-mc_wifi_rt_timefetch_take

    .type _wrt_tf_poll, @function
_wrt_tf_poll:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0                          /* now_ms */
    la      s1, g_wifi_app
    lbu     t0, WAPP_OFF_TF_STATE(s1)
    li      t1, 1; beq t0, t1, .Ltfp_start
    li      t1, 2; beq t0, t1, .Ltfp_conn
    li      t1, 3; beq t0, t1, .Ltfp_wait
    j       .Ltfp_ret0

.Ltfp_start:
    la      a0, g_wifi_net
    lw      a1, WAPP_OFF_TF_IP(s1)
    lw      a2, WAPP_OFF_TF_PORT(s1)
    li      a3, TCP_ROLE_TIMEFETCH
    la      a4, g_wifi_eth_tx
    mv      a5, sp
    call    mc_tcp_connect
    bltz    a0, .Ltfp_fail
    sb      a0, WAPP_OFF_TF_SOCK(s1)
    sw      s0, WAPP_OFF_TF_START_MS(s1)
    sh      zero, WAPP_OFF_TF_RX_LEN(s1)
    li      t0, 2; sb t0, WAPP_OFF_TF_STATE(s1)
    lw      a2, 0(sp); beqz a2, .Ltfp_ret0
    la      a0, g_wifi_mac; la a1, g_wifi_eth_tx; la a3, g_wifi_tx802; li a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, .Ltfp_ret0
    mv      a1, a0; la a0, g_wifi_tx802; call hal_wifi_tx_raw
    li      a0, 1; j .Ltfp_exit

.Ltfp_conn:
    lw      t0, WAPP_OFF_TF_START_MS(s1); sub t0, s0, t0
    li      t1, 8000; bgeu t0, t1, .Ltfp_to
    lbu     s2, WAPP_OFF_TF_SOCK(s1)
    slli    t0, s2, 6; addi t0, t0, NET_OFF_SOCKS; la t1, g_wifi_net; add t0, t1, t0
    lbu     t1, TCP_OFF_STATE(t0)
    beqz    t1, .Ltfp_fail
    li      t2, TCP_ST_ESTABLISHED; bne t1, t2, .Ltfp_ret0
    la      a1, g_wifi_tf_host; li a2, 0
1:  add     t0, a1, a2; lbu t0, 0(t0); beqz t0, 2f; addi a2, a2, 1; j 1b
2:  addi    a0, s1, WAPP_OFF_TF_NONCE
    la      a3, g_wifi_app_tx
    call    mc_wapp_timefetch_build_req
    mv      a3, a0
    la      a0, g_wifi_net; mv a1, s2; la a2, g_wifi_app_tx; la a4, g_wifi_eth_tx
    call    mc_tcp_send
    li      t0, 3; sb t0, WAPP_OFF_TF_STATE(s1)
    beqz    a0, .Ltfp_ret0
    mv      a2, a0; la a0, g_wifi_mac; la a1, g_wifi_eth_tx; la a3, g_wifi_tx802; li a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, .Ltfp_ret0
    mv      a1, a0; la a0, g_wifi_tx802; call hal_wifi_tx_raw
    li      a0, 1; j .Ltfp_exit

.Ltfp_wait:
    lw      t0, WAPP_OFF_TF_START_MS(s1); sub t0, s0, t0
    li      t1, 8000; bgeu t0, t1, .Ltfp_to
    lbu     s2, WAPP_OFF_TF_SOCK(s1)
    slli    t0, s2, 6; addi t0, t0, NET_OFF_SOCKS; la t1, g_wifi_net; add t0, t1, t0
    lbu     t1, TCP_OFF_STATE(t0)
    bnez    t1, .Ltfp_ret0
    la      a0, g_wifi_tf_rx
    lhu     a1, WAPP_OFF_TF_RX_LEN(s1)
    addi    a2, s1, WAPP_OFF_TF_TOKEN
    call    mc_wapp_timefetch_parse_rsp
    li      t0, 85; bne a0, t0, .Ltfp_fail
    li      t0, 4; sb t0, WAPP_OFF_TF_STATE(s1)
    j       .Ltfp_ret0

.Ltfp_to:
    lbu     s2, WAPP_OFF_TF_SOCK(s1)
    li      t0, TCPSOCK_MAX; bgeu s2, t0, .Ltfp_fail
    slli    t0, s2, 6; addi t0, t0, NET_OFF_SOCKS; la t1, g_wifi_net; add t0, t1, t0
    sb      zero, TCP_OFF_STATE(t0)
.Ltfp_fail:
    li      t0, 5; sb t0, WAPP_OFF_TF_STATE(s1)
.Ltfp_ret0:
    li      a0, 0
.Ltfp_exit:
    lw      s2, 16(sp); lw s1, 20(sp); lw s0, 24(sp); lw ra, 28(sp)
    addi    sp, sp, 32
    ret

    .type _wrt_tf_rx, @function
_wrt_tf_rx:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    la      s0, g_wifi_app
    lhu     t0, WAPP_OFF_TF_RX_LEN(s0)
    li      t1, 512
    la      t2, g_wifi_tf_rx
    li      t3, 0
1:  bgeu    t3, a1, 2f
    bgeu    t0, t1, 2f
    add     t4, a0, t3; lbu t4, 0(t4)
    add     t5, t2, t0; sb t4, 0(t5)
    addi    t0, t0, 1; addi t3, t3, 1; j 1b
2:  sh      t0, WAPP_OFF_TF_RX_LEN(s0)
    mv      a0, t2; mv a1, t0; addi a2, s0, WAPP_OFF_TF_TOKEN
    call    mc_wapp_timefetch_parse_rsp
    li      t0, 85; bne a0, t0, 3f
    lbu     s1, WAPP_OFF_TF_SOCK(s0)
    li      t0, TCPSOCK_MAX; bgeu s1, t0, 4f
    slli    t0, s1, 6; addi t0, t0, NET_OFF_SOCKS; la t1, g_wifi_net; add t0, t1, t0
    lbu     t1, TCP_OFF_STATE(t0)
    li      t2, TCP_ST_ESTABLISHED; bne t1, t2, 5f
    la      a0, g_wifi_net; mv a1, s1; la a2, g_wifi_eth_tx
    call    mc_tcp_close
    beqz    a0, 5f
    mv      a2, a0; la a0, g_wifi_mac; la a1, g_wifi_eth_tx; la a3, g_wifi_tx802; li a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, 5f
    mv      a1, a0; la a0, g_wifi_tx802; call hal_wifi_tx_raw
5:  slli    t0, s1, 6; addi t0, t0, NET_OFF_SOCKS; la t1, g_wifi_net; add t0, t1, t0
    sb      zero, TCP_OFF_STATE(t0)
4:  li      t0, 4; sb t0, WAPP_OFF_TF_STATE(s0)
3:  lw      s1, 20(sp); lw s0, 24(sp); lw ra, 28(sp)
    addi    sp, sp, 32
    ret

/* ============================================================================
 * TCP :5000 Companion / OTA Stream Framing (< len ... -> > len ...)
 * ============================================================================ */
    .section .rodata.wifi_comp, "a", @progbits
.Lwcr_brand:    .asciz "ommesh-fw"
.Lwcr_ver:      .ascii "ommesh-fw 1-rs"

    .section .text._wrt_comp_rx, "ax", @progbits
    .type _wrt_tcp_tx, @function
_wrt_tcp_tx:
    /* a0=sock, a1=buf, a2=len */
    addi    sp, sp, -16
    sw      ra, 12(sp)
    mv      a3, a2
    mv      a2, a1
    mv      a1, a0
    la      a0, g_wifi_net
    la      a4, g_wifi_eth_tx
    call    mc_tcp_send
    beqz    a0, 1f
    mv      a2, a0
    la      a0, g_wifi_mac
    la      a1, g_wifi_eth_tx
    la      a3, g_wifi_tx802
    li      a4, 1600
    call    mc_wifi_wrap_data
    beqz    a0, 1f
    mv      a1, a0
    la      a0, g_wifi_tx802
    la      t0, hal_wifi_tx_raw
    beqz    t0, 1f
    jalr    ra, t0, 0
1:  lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
    .size _wrt_tcp_tx, .-_wrt_tcp_tx

    .type _wrt_comp_rx, @function
_wrt_comp_rx:
    /* a0=sock, a1=data, a2=rem; s0=sock, s1=data, s2=rem, s3=buf, s4=cur, s5=need, s6=flen; 12(sp)=replied */
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)
    sw      zero, 12(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    la      s3, g_wifi_comp_rx
.Lwcr_outer:
    beqz    s2, .Lwcr_done
    la      t0, g_wifi_comp_rx_len
    lw      s4, 0(t0)
    li      t1, 512
    sub     t1, t1, s4
    bnez    t1, 1f
    li      s4, 0
    li      t1, 512
1:  bltu    s2, t1, 2f
    mv      t2, t1
    j       3f
2:  mv      t2, s2
3:  li      t3, 0
4:  bgeu    t3, t2, 5f
    add     t4, s1, t3; lbu t4, 0(t4)
    add     t5, s3, s4; sb  t4, 0(t5)
    addi    s4, s4, 1; addi t3, t3, 1; j 4b
5:  add     s1, s1, t2
    sub     s2, s2, t2

.Lwcr_parse:
    li      t0, 3
    bltu    s4, t0, .Lwcr_save
    lbu     t0, 0(s3)
    li      t1, COMP_FRAME_IN
    bne     t0, t1, .Lwcr_sh1
    lbu     t0, 1(s3)
    lbu     t1, 2(s3)
    slli    t1, t1, 8
    or      s6, t0, t1                      /* flen */
    beqz    s6, .Lwcr_sh1
    li      t0, 300
    bgtu    s6, t0, .Lwcr_sh1
    addi    s5, s6, 3                       /* need */
    bltu    s4, s5, .Lwcr_save

    lbu     t0, 3(s3)
    li      t1, CMD_DEVICE_QUERY
    bne     t0, t1, .Lwcr_chk_mcrs

    la      t1, g_wifi_app_tx
    addi    t1, t1, 3
    li      t2, 0
    li      t3, 82
6:  add     t4, t1, t2; sb zero, 0(t4); addi t2, t2, 1; bltu t2, t3, 6b
    li      t2, RESP_CODE_DEVICE_INFO; sb t2, 0(t1)
    li      t2, 14;  sb t2, 1(t1)
    li      t2, 100; sb t2, 2(t1)
    li      t2, 8;   sb t2, 3(t1)
    la      t0, .Lwcr_brand
    li      t2, 0
    li      t3, 9
7:  add     t4, t0, t2; lbu t4, 0(t4)
    add     t5, t1, t2; sb  t4, 8(t5); sb t4, 20(t5)
    addi    t2, t2, 1; bltu t2, t3, 7b
    la      t0, .Lwcr_ver
    li      t2, 0
    li      t3, 14
8:  add     t4, t0, t2; lbu t4, 0(t4)
    add     t5, t1, t2; sb  t4, 60(t5)
    addi    t2, t2, 1; bltu t2, t3, 8b
    la      a1, g_wifi_app_tx
    li      t2, COMP_FRAME_OUT; sb t2, 0(a1)
    li      t2, 82; sb t2, 1(a1)
    sb      zero, 2(a1)
    mv      a0, s0
    li      a2, 85
    call    _wrt_tcp_tx
    li      t0, 1; sw t0, 12(sp)
    j       .Lwcr_shift

.Lwcr_chk_mcrs:
    li      t1, MCRS_OPCODE
    bne     t0, t1, .Lwcr_chk_ota
    la      t1, mc_mcrs_handle_cmd
    beqz    t1, .Lwcr_shift
    la      t2, g_wifi_node_ptr
    lw      a0, 0(t2)
    beqz    a0, .Lwcr_shift
    addi    a1, s3, 3
    mv      a2, s6
    la      a3, g_wifi_app_tx
    addi    a3, a3, 3
    li      a4, 255
    jalr    ra, t1, 0
    beqz    a0, .Lwcr_shift
    la      a1, g_wifi_app_tx
    li      t1, COMP_FRAME_OUT
    sb      t1, 0(a1)
    sb      a0, 1(a1)
    srli    t2, a0, 8
    sb      t2, 2(a1)
    addi    a2, a0, 3
    mv      a0, s0
    call    _wrt_tcp_tx
    li      t0, 1
    sw      t0, 12(sp)
    j       .Lwcr_shift

.Lwcr_chk_ota:
    li      t1, REQ_TYPE_OTA_BEGIN
    bltu    t0, t1, .Lwcr_shift
    li      t1, REQ_TYPE_OTA_MANIFEST
    bgtu    t0, t1, .Lwcr_shift
    la      t1, mc_ota_dispatch_active
    beqz    t1, .Lwcr_shift
    mv      a0, t0
    addi    a1, s3, 4
    addi    a2, s6, -1
    la      a3, g_wifi_app_tx
    addi    a3, a3, 4
    li      a4, 255
    jalr    ra, t1, 0
    beqz    a0, .Lwcr_shift
    la      a1, g_wifi_app_tx
    li      t1, COMP_FRAME_OUT; sb t1, 0(a1)
    addi    t1, a0, 1; sb t1, 1(a1)
    srli    t2, t1, 8; sb t2, 2(a1)
    lbu     t2, 3(s3); sb t2, 3(a1)
    addi    a2, a0, 4
    mv      a0, s0
    call    _wrt_tcp_tx
    li      t0, 1; sw t0, 12(sp)
    j       .Lwcr_shift

.Lwcr_sh1:
    li      s5, 1
.Lwcr_shift:
    sub     t0, s4, s5
    li      t1, 0
9:  bgeu    t1, t0, 10f
    add     t2, s3, s5; add t2, t2, t1; lbu t2, 0(t2)
    add     t3, s3, t1; sb  t2, 0(t3)
    addi    t1, t1, 1; j 9b
10: mv      s4, t0
    j       .Lwcr_parse

.Lwcr_save:
    la      t0, g_wifi_comp_rx_len
    sw      s4, 0(t0)
    j       .Lwcr_outer

.Lwcr_done:
    li      t0, TCPSOCK_MAX
    bgeu    s0, t0, 11f
    slli    t0, s0, 6; addi t0, t0, NET_OFF_SOCKS; la t1, g_wifi_net; add t0, t1, t0
    lbu     t1, TCP_OFF_STATE(t0)
    bnez    t1, 11f
    la      t0, g_wifi_comp_rx_len; sw zero, 0(t0)
    la      a0, g_wifi_net; li a1, TCP_PORT_COMPANION; li a2, TCP_ROLE_COMPANION
    call    mc_tcp_listen
    la      t0, g_wifi_app; sb a0, WAPP_OFF_COMP_LISTEN_SOCK(t0)
11: lw      a0, 12(sp)
    lw      s6, 16(sp); lw s5, 20(sp); lw s4, 24(sp); lw s3, 28(sp)
    lw      s2, 32(sp); lw s1, 36(sp); lw s0, 40(sp); lw ra, 44(sp)
    addi    sp, sp, 48
    ret
    .size _wrt_comp_rx, .-_wrt_comp_rx

/* --- Small formatting helpers for mc_wifi_rt_cli --- */
    .section .rodata.wifi_cli, "a", @progbits
.Lwcli_hex:     .ascii "0123456789ABCDEF"
.Lwcli_s_ota:   .ascii "start ota"
.Lwcli_s_wsta:  .ascii "wifi sta "
.Lwcli_s_wen:   .ascii "wifi espnow"
.Lwcli_s_wst:   .ascii "wifi status"
.Lwcli_s_wstop: .ascii "wifi stop"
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
.Lwcli_r_err:   .ascii "ERR wifi"
.Lwcli_r_err_e:
.Lwcli_p_mac:   .ascii "WIFI MAC="
.Lwcli_p_st:    .ascii " st="
.Lwcli_p_ip:    .ascii " ip="
.Lwcli_p_rx:    .ascii " rx="
.Lwcli_p_ch:    .ascii " ch="
.Lwcli_p_mq:    .ascii " mq="
.Lwcli_p_pub:   .ascii " pub="
.Lwcli_s_wdiag: .ascii "wifi diag"
.Lwcli_model:   .asciz "XIAO C6"
.Lwcli_om_cid:  .ascii "mqtt_ommesh-"
.Lwcli_om_usr:  .ascii "v1_"
.Lwcli_om_pkt:  .asciz "packets"
.Lwcli_om_st:   .asciz "status"
.Lwcli_s_mqnow: .ascii "mqtt.status"
.Lwcli_r_mqnow: .ascii "OK mqtt status queued"
.Lwcli_s_mqst:  .ascii "get mqtt.status"
.Lwcli_m_wifi:  .ascii "wifi:"
.Lwcli_m_ntp:   .ascii " ntp:"
.Lwcli_m_om:    .ascii " ommesh:"
.Lwcli_m_pub:   .ascii " pub="
.Lwcli_m_up:    .ascii "up"
.Lwcli_m_ok:    .ascii "ok"
.Lwcli_m_no:    .ascii "no"
.Lwcli_m_dn:    .ascii "off"
.Lwcli_m_wt:    .ascii "wait"
.Lwcli_m_cn:    .ascii "conn"

    .section .text.mc_wifi_rt_cli, "ax", @progbits
    /* helper: _wcli_pfx(buf=a0, len=a1, pfx=a2, plen=a3) -> 1/0 */
_wcli_pfx:
    bltu    a1, a3, 2f
    li      t0, 0
1:  bgeu    t0, a3, 3f
    add     t1, a0, t0
    lbu     t2, 0(t1)
    add     t1, a2, t0
    lbu     t3, 0(t1)
    bne     t2, t3, 2f
    addi    t0, t0, 1
    j       1b
2:  li      a0, 0
    ret
3:  li      a0, 1
    ret

    /* helper: _wcli_cp(dst=a0, src=a1, len=a2) -> dst+len */
_wcli_cp:
    li      t0, 0
1:  bgeu    t0, a2, 2f
    add     t1, a1, t0
    lbu     t2, 0(t1)
    add     t1, a0, t0
    sb      t2, 0(t1)
    addi    t0, t0, 1
    j       1b
2:  add     a0, a0, a2
    ret

    /* helper: _wcli_u32(dst=a0, val=a1) -> dst_after */
_wcli_u32:
    addi    sp, sp, -16
    li      t0, 0
    bnez    a1, 1f
    li      t1, '0'
    sb      t1, 0(a0)
    addi    a0, a0, 1
    addi    sp, sp, 16
    ret
1:  beqz    a1, 2f
    li      t2, 10
    remu    t3, a1, t2
    divu    a1, a1, t2
    addi    t3, t3, '0'
    add     t4, sp, t0
    sb      t3, 0(t4)
    addi    t0, t0, 1
    j       1b
2:  beqz    t0, 3f
    addi    t0, t0, -1
    add     t4, sp, t0
    lbu     t3, 0(t4)
    sb      t3, 0(a0)
    addi    a0, a0, 1
    j       2b
3:  addi    sp, sp, 16
    ret

    .globl mc_wifi_rt_cli
    .type mc_wifi_rt_cli, @function
mc_wifi_rt_cli:
    /* a0=cmd, a1=cmd_len, a2=now_ms, a3=out, a4=out_cap -> u32 resp_len (0=unhandled) */
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    sw      s2, 48(sp)
    sw      s3, 44(sp)
    sw      s4, 40(sp)
    mv      s0, a0                          /* cmd */
    mv      s1, a1                          /* cmd_len */
    mv      s2, a2                          /* now_ms */
    mv      s3, a3                          /* out */
    mv      s4, a4                          /* out_cap */

    /* 1. "start ota" */
    mv      a0, s0
    mv      a1, s1
    la      a2, .Lwcli_s_ota
    li      a3, 9
    call    _wcli_pfx
    beqz    a0, .Lwcli_chk_sta
    la      a0, .Lwcli_ap_ssid
    li      a1, 12
    la      a2, .Lwcli_ap_pwd
    li      a3, 9
    la      a4, .Lwcli_ap_code
    mv      a5, s2
    call    mc_wifi_rt_start_ap_ota
    bnez    a0, .Lwcli_err
    mv      a0, s3
    la      a1, .Lwcli_r_ota
    li      a2, (.Lwcli_r_ota_e - .Lwcli_r_ota)
    call    _wcli_cp
    sub     a0, a0, s3
    j       .Lwcli_ret

.Lwcli_chk_sta:
    /* 2. "wifi sta <ssid> <pwd>" */
    mv      a0, s0
    mv      a1, s1
    la      a2, .Lwcli_s_wsta
    li      a3, 9
    call    _wcli_pfx
    beqz    a0, .Lwcli_chk_en
    addi    t0, s0, 9                       /* ssid start */
    addi    t1, s1, -9                      /* rem len */
    li      t2, 0
.Lwcli_sp:
    bgeu    t2, t1, .Lwcli_sta_nopwd
    add     t3, t0, t2
    lbu     t4, 0(t3)
    li      t5, ' '
    beq     t4, t5, .Lwcli_sta_pwd
    addi    t2, t2, 1
    j       .Lwcli_sp
.Lwcli_sta_pwd:
    mv      a0, t0
    mv      a1, t2
    add     a2, t0, t2
    addi    a2, a2, 1
    sub     a3, t1, t2
    addi    a3, a3, -1
    j       .Lwcli_sta_go
.Lwcli_sta_nopwd:
    mv      a0, t0
    mv      a1, t1
    mv      a2, t0
    li      a3, 0
.Lwcli_sta_go:
    call    mc_wifi_rt_start_sta
    bnez    a0, .Lwcli_err
    mv      a0, s3
    la      a1, .Lwcli_r_sta
    li      a2, (.Lwcli_r_sta_e - .Lwcli_r_sta)
    call    _wcli_cp
    sub     a0, a0, s3
    j       .Lwcli_ret

.Lwcli_chk_en:
    /* 3. "wifi espnow" */
    mv      a0, s0
    mv      a1, s1
    la      a2, .Lwcli_s_wen
    li      a3, 11
    call    _wcli_pfx
    beqz    a0, .Lwcli_chk_stop
    la      a0, .Lwcli_ap_ssid
    li      a1, 0
    la      a2, .Lwcli_ap_pwd
    li      a3, 0
    call    mc_wifi_rt_start_sta
    bnez    a0, .Lwcli_err
    mv      a0, s3
    la      a1, .Lwcli_r_en
    li      a2, (.Lwcli_r_en_e - .Lwcli_r_en)
    call    _wcli_cp
    sub     a0, a0, s3
    j       .Lwcli_ret

.Lwcli_chk_stop:
    /* 4. "wifi stop" */
    mv      a0, s0
    mv      a1, s1
    la      a2, .Lwcli_s_wstop
    li      a3, 9
    call    _wcli_pfx
    beqz    a0, .Lwcli_chk_st
    la      t0, g_wifi_active
    sw      zero, 0(t0)
    la      t0, hal_wifi_deinit
    beqz    t0, 1f
    call    hal_wifi_deinit
1:  mv      a0, s3
    la      a1, .Lwcli_r_off
    li      a2, (.Lwcli_r_off_e - .Lwcli_r_off)
    call    _wcli_cp
    sub     a0, a0, s3
    j       .Lwcli_ret

.Lwcli_chk_st:
    /* 4b. "wifi diag" */
    mv      a0, s0
    mv      a1, s1
    la      a2, .Lwcli_s_wdiag
    li      a3, 9
    call    _wcli_pfx
    beqz    a0, .Lwcli_chk_st2
    la      t0, hal_wifi_diag
    beqz    t0, .Lwcli_err
    mv      a0, sp
    call    hal_wifi_diag
    mv      a0, s3
    li      t0, 0
    la      t5, .Lwcli_hex
.Lwcli_dg_w:
    slli    t1, t0, 2
    add     t1, sp, t1
    lw      t2, 0(t1)
    li      t3, 28
.Lwcli_dg_n:
    srl     t4, t2, t3
    andi    t4, t4, 0xF
    add     t4, t5, t4
    lbu     t4, 0(t4)
    sb      t4, 0(a0)
    addi    a0, a0, 1
    addi    t3, t3, -4
    bgez    t3, .Lwcli_dg_n
    li      t4, ' '
    sb      t4, 0(a0)
    addi    a0, a0, 1
    addi    t0, t0, 1
    li      t1, 6
    bltu    t0, t1, .Lwcli_dg_w
    sub     a0, a0, s3
    j       .Lwcli_ret

.Lwcli_chk_st2:
    /* 5. "wifi status" */
    mv      a0, s0
    mv      a1, s1
    la      a2, .Lwcli_s_wst
    li      a3, 11
    call    _wcli_pfx
    beqz    a0, .Lwcli_chk_mqtt

    /* Read MAC into sp+0..5 */
    sw      zero, 0(sp)
    sw      zero, 4(sp)
    la      t0, hal_wifi_read_mac
    beqz    t0, 1f
    mv      a0, sp
    call    hal_wifi_read_mac
1:  mv      a0, s3
    la      a1, .Lwcli_p_mac
    li      a2, 9
    call    _wcli_cp
    /* Format 6 MAC bytes as XX:XX:... */
    li      t0, 0
    la      t5, .Lwcli_hex
.Lwcli_mac_lp:
    add     t1, sp, t0
    lbu     t2, 0(t1)
    srli    t3, t2, 4
    add     t4, t5, t3
    lbu     t4, 0(t4)
    sb      t4, 0(a0)
    andi    t3, t2, 0xF
    add     t4, t5, t3
    lbu     t4, 0(t4)
    sb      t4, 1(a0)
    addi    a0, a0, 2
    addi    t0, t0, 1
    li      t1, 6
    bgeu    t0, t1, .Lwcli_mac_done
    li      t4, ':'
    sb      t4, 0(a0)
    addi    a0, a0, 1
    j       .Lwcli_mac_lp
.Lwcli_mac_done:
    la      a1, .Lwcli_p_st
    li      a2, 4
    call    _wcli_cp
    la      t0, g_wifi_mac
    lbu     a1, WIFI_OFF_STATE(t0)
    call    _wcli_u32
    la      a1, .Lwcli_p_ip
    li      a2, 4
    call    _wcli_cp
    la      t0, g_wifi_net
    lbu     a1, (NET_OFF_IP + 0)(t0)
    call    _wcli_u32
    li      t1, '.'; sb t1, 0(a0); addi a0, a0, 1
    la      t0, g_wifi_net
    lbu     a1, (NET_OFF_IP + 1)(t0)
    call    _wcli_u32
    li      t1, '.'; sb t1, 0(a0); addi a0, a0, 1
    la      t0, g_wifi_net
    lbu     a1, (NET_OFF_IP + 2)(t0)
    call    _wcli_u32
    li      t1, '.'; sb t1, 0(a0); addi a0, a0, 1
    la      t0, g_wifi_net
    lbu     a1, (NET_OFF_IP + 3)(t0)
    call    _wcli_u32
    la      a1, .Lwcli_p_rx
    li      a2, 4
    call    _wcli_cp
    la      t0, g_wifi_rx_cnt
    lw      a1, 0(t0)
    call    _wcli_u32
    la      a1, .Lwcli_p_ch
    li      a2, 4
    call    _wcli_cp
    la      t0, g_wifi_mac
    lbu     a1, WIFI_OFF_CHANNEL(t0)
    call    _wcli_u32
    la      a1, .Lwcli_p_mq
    li      a2, 4
    call    _wcli_cp
    la      t0, g_wifi_mqtt_st
    lw      a1, 0(t0)
    call    _wcli_u32
    la      a1, .Lwcli_p_pub
    li      a2, 5
    call    _wcli_cp
    la      t0, g_wifi_mqtt_pub_cnt
    lw      a1, 0(t0)
    call    _wcli_u32
    sub     a0, a0, s3
    j       .Lwcli_ret

.Lwcli_chk_mqtt:
    mv      a0, s0; mv a1, s1; la a2, .Lwcli_s_mqnow; li a3, 11; call _wcli_pfx
    beqz    a0, .Lwcli_chk_mqst
    call    mc_wifi_rt_mqtt_request_status
    mv      a0, s3; la a1, .Lwcli_r_mqnow; li a2, 21; call _wcli_cp
    sub     a0, a0, s3
    j       .Lwcli_ret
.Lwcli_chk_mqst:
    mv      a0, s0; mv a1, s1; la a2, .Lwcli_s_mqst; li a3, 15; call _wcli_pfx
    beqz    a0, .Lwcli_none
    mv      a0, s3; la a1, .Lwcli_m_wifi; li a2, 5; call _wcli_cp
    la      t0, g_wifi_mac; lbu t0, WIFI_OFF_STATE(t0)
    la      a1, .Lwcli_m_dn; li a2, 3
    li      t1, WIFI_ST_CONNECTED; bne t0, t1, 1f
    la      a1, .Lwcli_m_up; li a2, 2
1:  call    _wcli_cp
    la      a1, .Lwcli_m_ntp; li a2, 5; call _wcli_cp
    la      t0, g_wifi_net; lw t0, NET_OFF_SNTP_EPOCH(t0)
    la      a1, .Lwcli_m_no; li a2, 2
    beqz    t0, 2f; la a1, .Lwcli_m_ok; li a2, 2
2:  call    _wcli_cp
    la      a1, .Lwcli_m_om; li a2, 8; call _wcli_cp
    la      t0, g_wifi_mqtt_st; lw t0, 0(t0)
    li      t1, 3; beq t0, t1, 3f
    beqz    t0, 4f
    la      a1, .Lwcli_m_cn; li a2, 4; j 5f
3:  la      a1, .Lwcli_m_up; li a2, 2; j 5f
4:  la      a1, .Lwcli_m_wt; li a2, 4
5:  call    _wcli_cp
    la      a1, .Lwcli_m_pub; li a2, 5; call _wcli_cp
    la      t0, g_wifi_mqtt_pub_cnt; lw a1, 0(t0); call _wcli_u32
    sub     a0, a0, s3
    j       .Lwcli_ret

.Lwcli_err:
    mv      a0, s3
    la      a1, .Lwcli_r_err
    li      a2, (.Lwcli_r_err_e - .Lwcli_r_err)
    call    _wcli_cp
    sub     a0, a0, s3
    j       .Lwcli_ret
.Lwcli_none:
    li      a0, 0
.Lwcli_ret:
    lw      s4, 40(sp)
    lw      s3, 44(sp)
    lw      s2, 48(sp)
    lw      s1, 52(sp)
    lw      s0, 56(sp)
    lw      ra, 60(sp)
    addi    sp, sp, 64
    ret
    .size mc_wifi_rt_cli, .-mc_wifi_rt_cli
