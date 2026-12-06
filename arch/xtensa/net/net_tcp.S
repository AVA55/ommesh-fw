/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * Minimal 4-Socket TCP Client/Server Engine (~1.6 KB)
 * Compatible with BOTH qemu-xtensa-static (-cpu dc232b) AND ESP32-S3 silicon.
 * ============================================================================ */
#include "wifi_consts.inc"

    .section .text._tcp_util, "ax", @progbits
    .align 4
    .type _tcp_rd32be, @function
_tcp_rd32be:
    entry   sp, 16
    l8ui    a3, a2, 0; slli a3, a3, 24
    l8ui    a4, a2, 1; slli a4, a4, 16; or a3, a3, a4
    l8ui    a4, a2, 2; slli a4, a4, 8;  or a3, a3, a4
    l8ui    a4, a2, 3; or a2, a3, a4
    retw.n

    .align 4
    .type _tcp_wr32be, @function
_tcp_wr32be:
    entry   sp, 16
    srli    a4, a3, 24; s8i a4, a2, 0
    srli    a4, a3, 16; s8i a4, a2, 1
    srli    a4, a3, 8;  s8i a4, a2, 2
    s8i     a3, a2, 3
    retw.n

/* ============================================================================
 * Internal: _tcp_build_seg(net, sk, flags, data, data_len, eth_out)
 * ============================================================================ */
    .section .text._tcp_build_seg, "ax", @progbits
    .align 4
    .type _tcp_build_seg, @function
_tcp_build_seg:
    entry   sp, 32
    mov     a10, a2; movi a11, 0; l32i a12, a3, TCP_OFF_RIP
    movi    a13, IP_PROTO_TCP; addi a14, a6, TCP_HDR_LEN; mov a15, a7
    call8   _nip_fill_eth_ip

    l16ui   a8, a3, TCP_OFF_LPORT; srli a9, a8, 8; s8i a9, a7, 34; s8i a8, a7, 35
    l16ui   a8, a3, TCP_OFF_RPORT; srli a9, a8, 8; s8i a9, a7, 36; s8i a8, a7, 37
    addi    a10, a7, 38; l32i a11, a3, TCP_OFF_SND_NXT; call8 _tcp_wr32be
    addi    a10, a7, 42; l32i a11, a3, TCP_OFF_RCV_NXT; call8 _tcp_wr32be

    movi    a8, 0x50; s8i a8, a7, 46
    s8i     a4, a7, 47
    movi    a8, 0x10; s8i a8, a7, 48
    movi    a8, 0; s8i a8, a7, 49; s8i a8, a7, 50; s8i a8, a7, 51
    s8i     a8, a7, 52; s8i a8, a7, 53

    beqz    a6, .Ltb_cs
    movi    a8, 0
    addi    a9, a7, 54
.Ltb_cp:
    bgeu    a8, a6, .Ltb_cs
    add     a10, a5, a8; l8ui a11, a10, 0
    add     a10, a9, a8; s8i a11, a10, 0
    addi    a8, a8, 1; j .Ltb_cp

.Ltb_cs:
    l32i    a10, a2, NET_OFF_IP
    l32i    a11, a3, TCP_OFF_RIP
    movi    a12, IP_PROTO_TCP
    addi    a13, a7, 34
    addi    a14, a6, TCP_HDR_LEN
    call8   mc_ip_l4_checksum
    srli    a8, a10, 8; s8i a8, a7, 50; s8i a10, a7, 51

    l32i    a8, a3, TCP_OFF_SND_NXT
    add     a8, a8, a6
    movi    a9, (TCP_FLG_SYN | TCP_FLG_FIN)
    and     a9, a4, a9
    beqz    a9, .Ltb_sq
    addi    a8, a8, 1
.Ltb_sq:
    s32i    a8, a3, TCP_OFF_SND_NXT
    addi    a2, a6, 54
    retw.n
    .size _tcp_build_seg, .-_tcp_build_seg

/* ============================================================================
 * i32 mc_tcp_listen(net, local_port, role)
 * ============================================================================ */
    .section .text.mc_tcp_listen, "ax", @progbits
    .align 4
    .globl mc_tcp_listen
    .type mc_tcp_listen, @function
mc_tcp_listen:
    entry   sp, 16
    movi    a5, 0
    addi    a6, a2, NET_OFF_SOCKS
.Ltl_s:
    bgeui   a5, TCPSOCK_MAX, .Ltl_f
    l8ui    a7, a6, TCP_OFF_STATE
    beqz    a7, .Ltl_ok
    addi    a6, a6, TCPSOCK_SIZE; addi a5, a5, 1; j .Ltl_s
.Ltl_ok:
    movi    a7, 0; movi a8, 0
.Ltl_z:
    add     a9, a6, a7; s32i a8, a9, 0
    addi    a7, a7, 4; bltui a7, TCPSOCK_SIZE, .Ltl_z
    movi    a7, TCP_ST_LISTEN; s8i a7, a6, TCP_OFF_STATE
    s8i     a4, a6, TCP_OFF_ROLE
    s16i    a3, a6, TCP_OFF_LPORT
    mov     a2, a5
    retw.n
.Ltl_f:
    movi    a2, -1
    retw.n
    .size mc_tcp_listen, .-mc_tcp_listen

/* ============================================================================
 * i32 mc_tcp_connect(net, dst_ip_nbo, dst_port, role, tx_out, tx_len)
 * ============================================================================ */
    .section .text.mc_tcp_connect, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_tcp_connect
    .type mc_tcp_connect, @function
mc_tcp_connect:
    entry   sp, 32
    movi    a8, 0; s32i a8, a7, 0
    movi    a8, 0
    addi    a9, a2, NET_OFF_SOCKS
.Ltc_s:
    bgeui   a8, TCPSOCK_MAX, .Ltc_f
    l8ui    a10, a9, TCP_OFF_STATE
    beqz    a10, .Ltc_ok
    addi    a9, a9, TCPSOCK_SIZE; addi a8, a8, 1; j .Ltc_s
.Ltc_ok:
    movi    a10, 0; movi a11, 0
.Ltc_z:
    add     a12, a9, a10; s32i a11, a12, 0
    addi    a10, a10, 4; bltui a10, TCPSOCK_SIZE, .Ltc_z

    movi    a10, TCP_ST_SYN_SENT; s8i a10, a9, TCP_OFF_STATE
    s8i     a5, a9, TCP_OFF_ROLE
    /* RFC 6056 ephemeral port & fresh ISN from IP_ID + SNTP_EPOCH + sock_idx */
    l16ui   a11, a2, NET_OFF_IP_ID
    l32i    a12, a2, NET_OFF_SNTP_EPOCH
    add     a10, a11, a12
    add     a10, a10, a8
    extui   a10, a10, 0, 14
    movi    a13, 49152
    or      a10, a10, a13
    s16i    a10, a9, TCP_OFF_LPORT
    s16i    a4, a9, TCP_OFF_RPORT
    s32i    a3, a9, TCP_OFF_RIP
    movi    a10, 0x10001000
    slli    a11, a11, 12
    add     a10, a10, a11
    add     a10, a10, a12
    add     a10, a10, a8
    s32i    a10, a9, TCP_OFF_SND_NXT
    s32i    a10, a9, TCP_OFF_SND_UNA

    mov     a3, a8                          /* save sock_idx in callee-saved a3 */
    mov     a10, a2; mov a11, a9; movi a12, TCP_FLG_SYN
    movi    a13, 0;  movi a14, 0; mov a15, a6
    call8   _tcp_build_seg
    s32i    a10, a7, 0
    mov     a2, a3
    retw.n
.Ltc_f:
    movi    a2, -1
    retw.n
    .size mc_tcp_connect, .-mc_tcp_connect

/* ============================================================================
 * u32 mc_tcp_send(net, sock_idx, data, len, tx_out)
 * ============================================================================ */
    .section .text.mc_tcp_send, "ax", @progbits
    .align 4
    .globl mc_tcp_send
    .type mc_tcp_send, @function
mc_tcp_send:
    entry   sp, 32
    bgeui   a3, TCPSOCK_MAX, .Lts_z
    slli    a7, a3, 6; addi a7, a7, NET_OFF_SOCKS; add a7, a2, a7
    l8ui    a8, a7, TCP_OFF_STATE
    bnei    a8, TCP_ST_ESTABLISHED, .Lts_z
    mov     a10, a2; mov a11, a7; movi a12, (TCP_FLG_PSH | TCP_FLG_ACK)
    mov     a13, a4; mov a14, a5; mov a15, a6
    call8   _tcp_build_seg
    mov     a2, a10
    retw.n
.Lts_z:
    movi    a2, 0
    retw.n
    .size mc_tcp_send, .-mc_tcp_send

/* ============================================================================
 * u32 mc_tcp_close(net, sock_idx, tx_out)
 * ============================================================================ */
    .section .text.mc_tcp_close, "ax", @progbits
    .align 4
    .globl mc_tcp_close
    .type mc_tcp_close, @function
mc_tcp_close:
    entry   sp, 32
    bgeui   a3, TCPSOCK_MAX, .Ltx_z
    slli    a5, a3, 6; addi a5, a5, NET_OFF_SOCKS; add a5, a2, a5
    l8ui    a6, a5, TCP_OFF_STATE; beqz a6, .Ltx_z
    movi    a6, TCP_ST_FIN_WAIT1; s8i a6, a5, TCP_OFF_STATE
    mov     a10, a2; mov a11, a5; movi a12, (TCP_FLG_FIN | TCP_FLG_ACK)
    movi    a13, 0;  movi a14, 0; mov a15, a4
    call8   _tcp_build_seg
    mov     a2, a10
    retw.n
.Ltx_z:
    movi    a2, 0
    retw.n
    .size mc_tcp_close, .-mc_tcp_close

/* ============================================================================
 * i32 mc_tcp_rx_ip(net, eth, eth_len, now_ms, tx_out, tx_len,
 *                  app_out, app_len, app_sock)
 *   a2..a7 = first 6, 96(sp)=app_out, 100(sp)=app_len, 104(sp)=app_sock
 * ============================================================================ */
    .section .text.mc_tcp_rx_ip, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_tcp_rx_ip
    .type mc_tcp_rx_ip, @function
mc_tcp_rx_ip:
    /* sp+0=app_out, +4=app_len, +8=app_sock, +12=src_ip, +16=sport, +20=rx_seq,
     * +24=rx_ack, +28=rx_flags, +32=pay_len, +36=pay_ptr (+56 save) */
    entry   sp, 96
    l32i    a8, sp, 96;  s32i a8, sp, 0
    l32i    a8, sp, 100; s32i a8, sp, 4
    l32i    a8, sp, 104; s32i a8, sp, 8

    movi    a8, 54; bltu a4, a8, .Ltr_none

    l8ui    a8, a3, 26
    l8ui    a9, a3, 27; slli a9, a9, 8;  or a8, a8, a9
    l8ui    a9, a3, 28; slli a9, a9, 16; or a8, a8, a9
    l8ui    a9, a3, 29; slli a9, a9, 24; or a8, a8, a9
    s32i    a8, sp, 12                      /* src_ip */

    l8ui    a9, a3, 34; slli a9, a9, 8; l8ui a10, a3, 35; or a9, a9, a10
    s32i    a9, sp, 16                      /* sport */
    l8ui    a10, a3, 36; slli a10, a10, 8; l8ui a11, a3, 37; or a10, a10, a11 /* dport */

    /* Match socket */
    movi    a11, 0
    movi    a5, -1                          /* a5 = matched_idx (callee-saved!) */
    addi    a12, a2, NET_OFF_SOCKS
.Ltr_m:
    bgeui   a11, TCPSOCK_MAX, .Ltr_ul
    l8ui    a13, a12, TCP_OFF_STATE; beqz a13, .Ltr_mnx
    l16ui   a14, a12, TCP_OFF_LPORT; bne a14, a10, .Ltr_mnx
    bnei    a13, TCP_ST_LISTEN, .Ltr_me
    mov     a5, a11; j .Ltr_mnx
.Ltr_me:
    l16ui   a14, a12, TCP_OFF_RPORT; bne a14, a9, .Ltr_reclaim
    l32i    a14, a12, TCP_OFF_RIP;   bne a14, a8, .Ltr_reclaim
    mov     a5, a11; j .Ltr_fd
.Ltr_reclaim:
    /* Single-client companion/OTA listener (:5000): fresh SYN reclaims stale socket */
    l8ui    a14, a12, TCP_OFF_ROLE
    bnei    a14, TCP_ROLE_COMPANION, .Ltr_mnx
    l8ui    a14, a3, 47
    movi    a15, (TCP_FLG_SYN | TCP_FLG_ACK)
    and     a14, a14, a15
    bnei    a14, TCP_FLG_SYN, .Ltr_mnx
    movi    a14, TCP_ST_LISTEN; s8i a14, a12, TCP_OFF_STATE
    mov     a5, a11; j .Ltr_fd
.Ltr_mnx:
    addi    a12, a12, TCPSOCK_SIZE; addi a11, a11, 1; j .Ltr_m
.Ltr_ul:
    bltz    a5, .Ltr_none
.Ltr_fd:
    l32i    a8, sp, 8; beqz a8, .Ltr_sp; s32i a5, a8, 0
.Ltr_sp:
    slli    a5, a5, 6; addi a5, a5, NET_OFF_SOCKS; add a5, a2, a5 /* a5 = sk */

    addi    a10, a3, 38; call8 _tcp_rd32be; s32i a10, sp, 20 /* rx_seq */
    addi    a10, a3, 42; call8 _tcp_rd32be; s32i a10, sp, 24 /* rx_ack */
    l8ui    a8, a3, 47; s32i a8, sp, 28                      /* rx_flags */
    l8ui    a9, a3, 46; srli a9, a9, 4; slli a9, a9, 2       /* tcp_hdr_len */
    l8ui    a10, a3, 16; slli a10, a10, 8; l8ui a11, a3, 17; or a10, a10, a11
    addi    a10, a10, -20
    sub     a10, a10, a9
    bgez    a10, .Ltr_plok
    movi    a10, 0
.Ltr_plok:
    s32i    a10, sp, 32                     /* pay_len */
    addi    a9, a9, 34; add a9, a3, a9; s32i a9, sp, 36 /* pay_ptr */

    bbsi    a8, 2, .Ltr_rst                 /* bit2 = TCP_FLG_RST */
    l8ui    a9, a5, TCP_OFF_STATE
    beqi    a9, TCP_ST_LISTEN,      .Ltr_lis
    beqi    a9, TCP_ST_SYN_SENT,    .Ltr_ss
    beqi    a9, TCP_ST_SYN_RCVD,    .Ltr_sr
    beqi    a9, TCP_ST_ESTABLISHED, .Ltr_est
    beqi    a9, TCP_ST_FIN_WAIT1,   .Ltr_fw
    j       .Ltr_none

.Ltr_rst:
    movi    a8, 0; s8i a8, a5, TCP_OFF_STATE; movi a2, 2; retw.n

.Ltr_lis:
    bbci    a8, 1, .Ltr_none                /* bit1 = SYN */
    l32i    a9, sp, 16; s16i a9, a5, TCP_OFF_RPORT
    l32i    a9, sp, 12; s32i a9, a5, TCP_OFF_RIP
    l32i    a9, sp, 20; addi a9, a9, 1; s32i a9, a5, TCP_OFF_RCV_NXT
    movi    a9, 0x20002000; s32i a9, a5, TCP_OFF_SND_NXT; s32i a9, a5, TCP_OFF_SND_UNA
    movi    a9, TCP_ST_SYN_RCVD; s8i a9, a5, TCP_OFF_STATE
    mov     a10, a2; mov a11, a5; movi a12, (TCP_FLG_SYN | TCP_FLG_ACK)
    movi    a13, 0;  movi a14, 0; mov a15, a6
    call8   _tcp_build_seg; s32i a10, a7, 0; movi a2, 0; retw.n

.Ltr_ss:
    movi    a9, (TCP_FLG_SYN | TCP_FLG_ACK)
    and     a10, a8, a9; bne a10, a9, .Ltr_none
    l32i    a9, sp, 24; s32i a9, a5, TCP_OFF_SND_UNA
    l32i    a9, sp, 20; addi a9, a9, 1; s32i a9, a5, TCP_OFF_RCV_NXT
    movi    a9, TCP_ST_ESTABLISHED; s8i a9, a5, TCP_OFF_STATE
    mov     a10, a2; mov a11, a5; movi a12, TCP_FLG_ACK
    movi    a13, 0;  movi a14, 0; mov a15, a6
    call8   _tcp_build_seg; s32i a10, a7, 0; movi a2, 3; retw.n

.Ltr_sr:
    bbci    a8, 4, .Ltr_none                /* bit4 = ACK */
    l32i    a9, sp, 24; s32i a9, a5, TCP_OFF_SND_UNA
    movi    a9, TCP_ST_ESTABLISHED; s8i a9, a5, TCP_OFF_STATE
    l32i    a9, sp, 32; bnez a9, .Ltr_ed
    movi    a2, 3; retw.n

.Ltr_est:
    l32i    a9, sp, 24; s32i a9, a5, TCP_OFF_SND_UNA
    l32i    a9, sp, 32; bnez a9, .Ltr_ed
    bbci    a8, 0, .Ltr_none                /* bit0 = FIN */
    l32i    a9, a5, TCP_OFF_RCV_NXT; addi a9, a9, 1; s32i a9, a5, TCP_OFF_RCV_NXT
    mov     a10, a2; mov a11, a5; movi a12, (TCP_FLG_FIN | TCP_FLG_ACK)
    movi    a13, 0;  movi a14, 0; mov a15, a6
    call8   _tcp_build_seg; s32i a10, a7, 0
    movi    a8, 0; s8i a8, a5, TCP_OFF_STATE; movi a2, 2; retw.n

.Ltr_ed:
    /* Reject duplicate/retransmitted or out-of-order TCP data: re-ACK current RCV_NXT! */
    l32i    a9, sp, 20                      /* rx_seq */
    l32i    a10, a5, TCP_OFF_RCV_NXT
    beq     a9, a10, .Ltr_ed_ok
    mov     a10, a2; mov a11, a5; movi a12, TCP_FLG_ACK
    movi    a13, 0;  movi a14, 0; mov a15, a6
    call8   _tcp_build_seg; s32i a10, a7, 0; movi a2, 0; retw.n
.Ltr_ed_ok:
    l32i    a9, sp, 32                      /* pay_len */
    l32i    a10, sp, 36                     /* pay_ptr */
    l32i    a11, sp, 0                      /* app_out */
    movi    a12, 0
.Ltr_cp:
    bgeu    a12, a9, .Ltr_ak
    add     a13, a10, a12; l8ui a14, a13, 0
    add     a13, a11, a12; s8i a14, a13, 0
    addi    a12, a12, 1; j .Ltr_cp
.Ltr_ak:
    l32i    a10, sp, 4; s32i a9, a10, 0     /* *app_len = pay_len */
    l32i    a10, a5, TCP_OFF_RCV_NXT; add a10, a10, a9
    l32i    a8, sp, 28
    bbci    a8, 0, .Ltr_nf
    addi    a10, a10, 1; movi a11, 0; s8i a11, a5, TCP_OFF_STATE
.Ltr_nf:
    s32i    a10, a5, TCP_OFF_RCV_NXT
    mov     a10, a2; mov a11, a5; movi a12, TCP_FLG_ACK
    movi    a13, 0;  movi a14, 0; mov a15, a6
    call8   _tcp_build_seg; s32i a10, a7, 0; movi a2, 1; retw.n

.Ltr_fw:
    bbci    a8, 0, .Ltr_none
    l32i    a9, a5, TCP_OFF_RCV_NXT; addi a9, a9, 1; s32i a9, a5, TCP_OFF_RCV_NXT
    mov     a10, a2; mov a11, a5; movi a12, TCP_FLG_ACK
    movi    a13, 0;  movi a14, 0; mov a15, a6
    call8   _tcp_build_seg; s32i a10, a7, 0
    movi    a8, 0; s8i a8, a5, TCP_OFF_STATE; movi a2, 2; retw.n

.Ltr_none:
    movi    a2, 0
    retw.n
    .size mc_tcp_rx_ip, .-mc_tcp_rx_ip
