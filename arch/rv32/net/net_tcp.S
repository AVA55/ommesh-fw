/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Minimal 4-Socket TCP Client/Server Engine (~1.6 KB)
 *
 * Exports:
 *   mc_tcp_listen(net, local_port, role) -> i32 sock_idx
 *   mc_tcp_connect(net, dst_ip_nbo, dst_port, role, tx_out, tx_len) -> i32 sock_idx
 *   mc_tcp_send(net, sock_idx, data, len, tx_out) -> u32 eth_len
 *   mc_tcp_close(net, sock_idx, tx_out) -> u32 eth_len
 *   mc_tcp_rx_ip(net, eth, eth_len, now_ms, tx_out, tx_len,
 *                app_out, app_len, app_sock) -> i32 (0=ctl, 1=data, 2=closed, 3=estab)
 * ============================================================================ */
#include "wifi_consts.inc"

    .section .text._tcp_util, "ax", @progbits
    .type _tcp_rd32be, @function
_tcp_rd32be:
    lbu     t0, 0(a0); slli t0, t0, 24
    lbu     t1, 1(a0); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 2(a0); slli t1, t1, 8;  or t0, t0, t1
    lbu     t1, 3(a0); or a0, t0, t1
    ret

    .type _tcp_wr32be, @function
_tcp_wr32be:
    srli    t0, a1, 24; sb t0, 0(a0)
    srli    t0, a1, 16; sb t0, 1(a0)
    srli    t0, a1, 8;  sb t0, 2(a0)
    sb      a1, 3(a0)
    ret

/* ============================================================================
 * Internal: _tcp_build_seg(net, sock_ptr, flags, data, data_len, eth_out) -> eth_len
 * ============================================================================ */
    .section .text._tcp_build_seg, "ax", @progbits
    .type _tcp_build_seg, @function
_tcp_build_seg:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)

    mv      s0, a0                          /* net */
    mv      s1, a1                          /* sk */
    mv      s2, a2                          /* flags */
    mv      s3, a3                          /* data */
    mv      s4, a4                          /* data_len */
    mv      s5, a5                          /* eth_out */

    mv      a0, s0
    li      a1, 0
    lw      a2, TCP_OFF_RIP(s1)
    li      a3, IP_PROTO_TCP
    addi    a4, s4, TCP_HDR_LEN
    mv      a5, s5
    call    _nip_fill_eth_ip

    /* TCP Header at eth_out + 34 */
    addi    t4, s5, 34
    lhu     t0, TCP_OFF_LPORT(s1)
    srli    t1, t0, 8; sb t1, 0(t4); sb t0, 1(t4)
    lhu     t0, TCP_OFF_RPORT(s1)
    srli    t1, t0, 8; sb t1, 2(t4); sb t0, 3(t4)

    addi    a0, t4, 4; lw a1, TCP_OFF_SND_NXT(s1); call _tcp_wr32be
    addi    a0, t4, 8; lw a1, TCP_OFF_RCV_NXT(s1); call _tcp_wr32be

    li      t0, 0x50; sb t0, 12(t4)
    sb      s2, 13(t4)
    li      t0, 0x10; sb t0, 14(t4)
    sb      zero, 15(t4)
    sb      zero, 16(t4); sb zero, 17(t4)
    sb      zero, 18(t4); sb zero, 19(t4)

    beqz    s4, .Ltb_csum
    li      t0, 0
    addi    t5, s5, 54
.Ltb_cp:
    bgeu    t0, s4, .Ltb_csum
    add     t1, s3, t0
    lbu     t2, 0(t1)
    add     t3, t5, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    j       .Ltb_cp

.Ltb_csum:
    lw      a0, NET_OFF_IP(s0)
    lw      a1, TCP_OFF_RIP(s1)
    li      a2, IP_PROTO_TCP
    addi    a3, s5, 34
    addi    a4, s4, TCP_HDR_LEN
    call    mc_ip_l4_checksum
    addi    t4, s5, 34
    srli    t1, a0, 8; sb t1, 16(t4); sb a0, 17(t4)

    lw      t0, TCP_OFF_SND_NXT(s1)
    add     t0, t0, s4
    andi    t1, s2, (TCP_FLG_SYN | TCP_FLG_FIN)
    beqz    t1, .Ltb_seq
    addi    t0, t0, 1
.Ltb_seq:
    sw      t0, TCP_OFF_SND_NXT(s1)

    addi    a0, s4, 54
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
    .size _tcp_build_seg, .-_tcp_build_seg

/* ============================================================================
 * i32 mc_tcp_listen(NetState *net, u32 local_port, u32 role)
 * ============================================================================ */
    .section .text.mc_tcp_listen, "ax", @progbits
    .globl mc_tcp_listen
    .type mc_tcp_listen, @function
mc_tcp_listen:
    li      t0, 0
    addi    t1, a0, NET_OFF_SOCKS
.Ltl_scan:
    li      t2, TCPSOCK_MAX
    bgeu    t0, t2, .Ltl_full
    lbu     t3, TCP_OFF_STATE(t1)
    beqz    t3, .Ltl_found
    addi    t1, t1, TCPSOCK_SIZE
    addi    t0, t0, 1
    j       .Ltl_scan
.Ltl_found:
    li      t4, 0
.Ltl_z:
    add     t5, t1, t4
    sw      zero, 0(t5)
    addi    t4, t4, 4
    li      t6, TCPSOCK_SIZE
    bltu    t4, t6, .Ltl_z

    li      t3, TCP_ST_LISTEN
    sb      t3, TCP_OFF_STATE(t1)
    sb      a2, TCP_OFF_ROLE(t1)
    sh      a1, TCP_OFF_LPORT(t1)
    mv      a0, t0
    ret
.Ltl_full:
    li      a0, -1
    ret
    .size mc_tcp_listen, .-mc_tcp_listen

/* ============================================================================
 * i32 mc_tcp_connect(net, dst_ip_nbo, dst_port, role, tx_out, tx_len)
 * ============================================================================ */
    .section .text.mc_tcp_connect, "ax", @progbits
    .globl mc_tcp_connect
    .type mc_tcp_connect, @function
mc_tcp_connect:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)

    sw      zero, 0(a5)
    li      t0, 0
    addi    t1, a0, NET_OFF_SOCKS
.Ltc_scan:
    li      t2, TCPSOCK_MAX
    bgeu    t0, t2, .Ltc_full
    lbu     t3, TCP_OFF_STATE(t1)
    beqz    t3, .Ltc_found
    addi    t1, t1, TCPSOCK_SIZE
    addi    t0, t0, 1
    j       .Ltc_scan
.Ltc_found:
    mv      s0, a0                          /* net */
    mv      s1, t1                          /* sk */
    mv      s2, t0                          /* idx */
    mv      s3, a5                          /* tx_len */
    mv      s4, a4                          /* tx_out */

    li      t4, 0
.Ltc_z:
    add     t5, s1, t4
    sw      zero, 0(t5)
    addi    t4, t4, 4
    li      t6, TCPSOCK_SIZE
    bltu    t4, t6, .Ltc_z

    li      t3, TCP_ST_SYN_SENT
    sb      t3, TCP_OFF_STATE(s1)
    sb      a3, TCP_OFF_ROLE(s1)
    /* RFC 6056 ephemeral port & fresh ISN from IP_ID + SNTP_EPOCH + sock_idx */
    lhu     t4, NET_OFF_IP_ID(s0)
    lw      t5, NET_OFF_SNTP_EPOCH(s0)
    add     t3, t4, t5
    add     t3, t3, s2
    li      t6, 0x3FFF
    and     t3, t3, t6
    li      t6, 0xC000
    or      t3, t3, t6
    sh      t3, TCP_OFF_LPORT(s1)
    sh      a2, TCP_OFF_RPORT(s1)
    sw      a1, TCP_OFF_RIP(s1)
    li      t3, 0x10001000
    slli    t4, t4, 12
    add     t3, t3, t4
    add     t3, t3, t5
    add     t3, t3, s2
    sw      t3, TCP_OFF_SND_NXT(s1)
    sw      t3, TCP_OFF_SND_UNA(s1)

    mv      a0, s0
    mv      a1, s1
    li      a2, TCP_FLG_SYN
    li      a3, 0
    li      a4, 0
    mv      a5, s4
    call    _tcp_build_seg
    sw      a0, 0(s3)
    mv      a0, s2
    j       .Ltc_ret
.Ltc_full:
    li      a0, -1
.Ltc_ret:
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
    .size mc_tcp_connect, .-mc_tcp_connect

/* ============================================================================
 * u32 mc_tcp_send(NetState *net, u32 sock_idx, const u8 *data, u32 len, u8 *tx_out)
 * ============================================================================ */
    .section .text.mc_tcp_send, "ax", @progbits
    .globl mc_tcp_send
    .type mc_tcp_send, @function
mc_tcp_send:
    li      t0, TCPSOCK_MAX
    bgeu    a1, t0, .Lts_z
    slli    t0, a1, 6
    addi    t1, a0, NET_OFF_SOCKS
    add     t1, t1, t0
    lbu     t2, TCP_OFF_STATE(t1)
    li      t3, TCP_ST_ESTABLISHED
    bne     t2, t3, .Lts_z

    mv      a5, a4                          /* tx_out */
    mv      a4, a3                          /* len */
    mv      a3, a2                          /* data */
    li      a2, (TCP_FLG_PSH | TCP_FLG_ACK)
    mv      a1, t1                          /* sk */
    tail    _tcp_build_seg
.Lts_z:
    li      a0, 0
    ret
    .size mc_tcp_send, .-mc_tcp_send

/* ============================================================================
 * u32 mc_tcp_close(NetState *net, u32 sock_idx, u8 *tx_out)
 * ============================================================================ */
    .section .text.mc_tcp_close, "ax", @progbits
    .globl mc_tcp_close
    .type mc_tcp_close, @function
mc_tcp_close:
    li      t0, TCPSOCK_MAX
    bgeu    a1, t0, .Ltx_z
    slli    t0, a1, 6
    addi    t1, a0, NET_OFF_SOCKS
    add     t1, t1, t0
    lbu     t2, TCP_OFF_STATE(t1)
    beqz    t2, .Ltx_z
    li      t3, TCP_ST_FIN_WAIT1
    sb      t3, TCP_OFF_STATE(t1)
    mv      a5, a2                          /* tx_out */
    li      a4, 0
    li      a3, 0
    li      a2, (TCP_FLG_FIN | TCP_FLG_ACK)
    mv      a1, t1
    tail    _tcp_build_seg
.Ltx_z:
    li      a0, 0
    ret
    .size mc_tcp_close, .-mc_tcp_close

/* ============================================================================
 * i32 mc_tcp_rx_ip(net, eth, eth_len, now_ms, tx_out, tx_len,
 *                  app_out, app_len, app_sock)
 *   Returns: 0=ctl, 1=app_data, 2=closed, 3=established
 * ============================================================================ */
    .section .text.mc_tcp_rx_ip, "ax", @progbits
    .globl mc_tcp_rx_ip
    .type mc_tcp_rx_ip, @function
mc_tcp_rx_ip:
    /* 9th arg (app_sock) at 0(sp) on entry */
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    sw      s2, 48(sp)
    sw      s3, 44(sp)
    sw      s4, 40(sp)
    sw      s5, 36(sp)
    sw      s6, 32(sp)
    sw      s7, 28(sp)
    sw      s8, 24(sp)
    sw      s9, 20(sp)
    sw      s10, 16(sp)

    lw      s9, 64(sp)                      /* app_sock_out */
    mv      s0, a0                          /* net */
    mv      s1, a1                          /* eth */
    mv      s2, a2                          /* eth_len */
    mv      s3, a4                          /* tx_out */
    mv      s4, a5                          /* tx_len */
    mv      s5, a6                          /* app_out */
    mv      s6, a7                          /* app_len */

    li      t0, 54
    bltu    s2, t0, .Ltr_none

    /* Parse src_ip (eth+26..29), sport (34..35), dport (36..37) */
    lbu     t0, 26(s1)
    lbu     t1, 27(s1); slli t1, t1, 8;  or t0, t0, t1
    lbu     t1, 28(s1); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 29(s1); slli t1, t1, 24; or s10, t0, t1 /* s10 = src_ip_nbo */

    lbu     t0, 34(s1); slli t0, t0, 8; lbu t1, 35(s1); or s7, t0, t1 /* s7 = sport */
    lbu     t0, 36(s1); slli t0, t0, 8; lbu t1, 37(s1); or s8, t0, t1 /* s8 = dport */

    /* Match socket: exact (lport, rport, rip) first, else LISTEN on lport */
    li      t0, 0
    li      t5, -1                          /* listen_idx */
    addi    t1, s0, NET_OFF_SOCKS
.Ltr_match:
    li      t2, TCPSOCK_MAX
    bgeu    t0, t2, .Ltr_use_l
    lbu     t3, TCP_OFF_STATE(t1)
    beqz    t3, .Ltr_mnx
    lhu     t4, TCP_OFF_LPORT(t1)
    bne     t4, s8, .Ltr_mnx
    li      t6, TCP_ST_LISTEN
    bne     t3, t6, .Ltr_m_est
    mv      t5, t0
    j       .Ltr_mnx
.Ltr_m_est:
    lhu     t4, TCP_OFF_RPORT(t1)
    bne     t4, s7, .Ltr_reclaim
    lw      t4, TCP_OFF_RIP(t1)
    bne     t4, s10, .Ltr_reclaim
    mv      t5, t0
    j       .Ltr_found
.Ltr_reclaim:
    lbu     t4, TCP_OFF_ROLE(t1)
    li      t6, TCP_ROLE_COMPANION
    bne     t4, t6, .Ltr_mnx
    lbu     t4, 47(s1)
    andi    t4, t4, (TCP_FLG_SYN | TCP_FLG_ACK)
    li      t6, TCP_FLG_SYN
    bne     t4, t6, .Ltr_mnx
    li      t6, TCP_ST_LISTEN
    sb      t6, TCP_OFF_STATE(t1)
    mv      t5, t0
    j       .Ltr_found
.Ltr_mnx:
    addi    t1, t1, TCPSOCK_SIZE
    addi    t0, t0, 1
    j       .Ltr_match
.Ltr_use_l:
    bltz    t5, .Ltr_none
.Ltr_found:
    /* t5 = sock_idx -> store in *app_sock_out, s8 = sk ptr */
    beqz    s9, .Ltr_sp
    sw      t5, 0(s9)
.Ltr_sp:
    slli    t0, t5, 6
    addi    s8, s0, NET_OFF_SOCKS
    add     s8, s8, t0                      /* s8 = sk */

    /* Parse TCP seq (38..41), ack (42..45), data_off (46), flags (47) */
    addi    a0, s1, 38; call _tcp_rd32be; mv t4, a0     /* rx_seq */
    addi    a0, s1, 42; call _tcp_rd32be; mv t5, a0     /* rx_ack */
    lbu     t6, 47(s1)                                  /* rx_flags */
    lbu     t0, 46(s1); srli t0, t0, 4; slli t0, t0, 2  /* tcp_hdr_len */
    /* IPv4 total_len BE at eth+16..17 -> pay_len = ip_tot - 20 - tcp_hdr_len */
    lbu     t1, 16(s1); slli t1, t1, 8; lbu t2, 17(s1); or t1, t1, t2
    addi    t1, t1, -20
    sub     t3, t1, t0                      /* t3 = pay_len */
    bgez    t3, .Ltr_pl_ok
    li      t3, 0
.Ltr_pl_ok:
    addi    t0, t0, 34
    add     s1, s1, t0                      /* s1 now points to TCP payload! */
    mv      s2, t3                          /* s2 = pay_len */

    /* RST -> close immediately */
    andi    t0, t6, TCP_FLG_RST
    beqz    t0, .Ltr_fsm
    sb      zero, TCP_OFF_STATE(s8)
    li      a0, 2
    j       .Ltr_ret

.Ltr_fsm:
    lbu     t0, TCP_OFF_STATE(s8)
    li      t1, TCP_ST_LISTEN;      beq t0, t1, .Ltr_listen
    li      t1, TCP_ST_SYN_SENT;    beq t0, t1, .Ltr_syn_sent
    li      t1, TCP_ST_SYN_RCVD;    beq t0, t1, .Ltr_syn_rcvd
    li      t1, TCP_ST_ESTABLISHED; beq t0, t1, .Ltr_estab
    li      t1, TCP_ST_FIN_WAIT1;   beq t0, t1, .Ltr_finw
    j       .Ltr_none

.Ltr_listen:
    andi    t0, t6, TCP_FLG_SYN
    beqz    t0, .Ltr_none
    sh      s7, TCP_OFF_RPORT(s8)
    sw      s10, TCP_OFF_RIP(s8)
    addi    t4, t4, 1
    sw      t4, TCP_OFF_RCV_NXT(s8)
    li      t0, 0x20002000
    sw      t0, TCP_OFF_SND_NXT(s8)
    sw      t0, TCP_OFF_SND_UNA(s8)
    li      t0, TCP_ST_SYN_RCVD
    sb      t0, TCP_OFF_STATE(s8)
    mv      a0, s0; mv a1, s8; li a2, (TCP_FLG_SYN | TCP_FLG_ACK)
    li      a3, 0;  li a4, 0;  mv a5, s3
    call    _tcp_build_seg
    sw      a0, 0(s4)
    li      a0, 0
    j       .Ltr_ret

.Ltr_syn_sent:
    andi    t0, t6, (TCP_FLG_SYN | TCP_FLG_ACK)
    li      t1, (TCP_FLG_SYN | TCP_FLG_ACK)
    bne     t0, t1, .Ltr_none
    sw      t5, TCP_OFF_SND_UNA(s8)
    addi    t4, t4, 1
    sw      t4, TCP_OFF_RCV_NXT(s8)
    li      t0, TCP_ST_ESTABLISHED
    sb      t0, TCP_OFF_STATE(s8)
    mv      a0, s0; mv a1, s8; li a2, TCP_FLG_ACK
    li      a3, 0;  li a4, 0;  mv a5, s3
    call    _tcp_build_seg
    sw      a0, 0(s4)
    li      a0, 3
    j       .Ltr_ret

.Ltr_syn_rcvd:
    andi    t0, t6, TCP_FLG_ACK
    beqz    t0, .Ltr_none
    sw      t5, TCP_OFF_SND_UNA(s8)
    li      t0, TCP_ST_ESTABLISHED
    sb      t0, TCP_OFF_STATE(s8)
    bnez    s2, .Ltr_estab_data             /* handle piggybacked data if any */
    li      a0, 3
    j       .Ltr_ret

.Ltr_estab:
    sw      t5, TCP_OFF_SND_UNA(s8)
    bnez    s2, .Ltr_estab_data
    andi    t0, t6, TCP_FLG_FIN
    beqz    t0, .Ltr_none
    /* Peer FIN: advance RCV_NXT by 1, send FIN|ACK, close */
    lw      t0, TCP_OFF_RCV_NXT(s8)
    addi    t0, t0, 1
    sw      t0, TCP_OFF_RCV_NXT(s8)
    mv      a0, s0; mv a1, s8; li a2, (TCP_FLG_FIN | TCP_FLG_ACK)
    li      a3, 0;  li a4, 0;  mv a5, s3
    call    _tcp_build_seg
    sw      a0, 0(s4)
    sb      zero, TCP_OFF_STATE(s8)
    li      a0, 2
    j       .Ltr_ret

.Ltr_estab_data:
    /* Reject duplicate/retransmitted or out-of-order TCP data: re-ACK current RCV_NXT! */
    lw      t0, TCP_OFF_RCV_NXT(s8)
    beq     t4, t0, .Ltr_ed_ok
    mv      a0, s0; mv a1, s8; li a2, TCP_FLG_ACK
    li      a3, 0;  li a4, 0;  mv a5, s3
    call    _tcp_build_seg
    sw      a0, 0(s4)
    li      a0, 0
    j       .Ltr_ret
.Ltr_ed_ok:
    /* Copy payload to app_out, advance RCV_NXT, ACK */
    li      t0, 0
.Ltr_cpd:
    bgeu    t0, s2, .Ltr_ackd
    add     t1, s1, t0
    lbu     t2, 0(t1)
    add     t3, s5, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    j       .Ltr_cpd
.Ltr_ackd:
    sw      s2, 0(s6)
    lw      t0, TCP_OFF_RCV_NXT(s8)
    add     t0, t0, s2
    andi    t1, t6, TCP_FLG_FIN
    beqz    t1, .Ltr_nofin
    addi    t0, t0, 1
    sb      zero, TCP_OFF_STATE(s8)
.Ltr_nofin:
    sw      t0, TCP_OFF_RCV_NXT(s8)
    mv      a0, s0; mv a1, s8; li a2, TCP_FLG_ACK
    li      a3, 0;  li a4, 0;  mv a5, s3
    call    _tcp_build_seg
    sw      a0, 0(s4)
    li      a0, 1
    j       .Ltr_ret

.Ltr_finw:
    andi    t0, t6, TCP_FLG_FIN
    beqz    t0, .Ltr_none
    lw      t0, TCP_OFF_RCV_NXT(s8)
    addi    t0, t0, 1
    sw      t0, TCP_OFF_RCV_NXT(s8)
    mv      a0, s0; mv a1, s8; li a2, TCP_FLG_ACK
    li      a3, 0;  li a4, 0;  mv a5, s3
    call    _tcp_build_seg
    sw      a0, 0(s4)
    sb      zero, TCP_OFF_STATE(s8)
    li      a0, 2
    j       .Ltr_ret

.Ltr_none:
    li      a0, 0
.Ltr_ret:
    lw      s10, 16(sp)
    lw      s9, 20(sp)
    lw      s8, 24(sp)
    lw      s7, 28(sp)
    lw      s6, 32(sp)
    lw      s5, 36(sp)
    lw      s4, 40(sp)
    lw      s3, 44(sp)
    lw      s2, 48(sp)
    lw      s1, 52(sp)
    lw      s0, 56(sp)
    lw      ra, 60(sp)
    addi    sp, sp, 64
    ret
    .size mc_tcp_rx_ip, .-mc_tcp_rx_ip
