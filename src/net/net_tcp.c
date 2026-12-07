/* ============================================================================
 * MeshCore Shared Freestanding C — Minimal 4-Socket TCP Client/Server Engine
 * Portable across ARM Thumb-2, RISC-V RV32IMAC, and Xtensa LX7.
 * ============================================================================ */
#include "mc_net.h"

static u32 tcp_build_seg(NetState *net, TcpSock *sk, u8 flags,
                         const u8 *data, u32 data_len, u8 *eth_out) {
    _nip_fill_eth_ip(net, 0, sk->rip, (u32)IP_PROTO_TCP, data_len + (u32)TCP_HDR_LEN, eth_out);
    u8 *th = eth_out + 34u;
    mc_wr_be16(th + 0u, sk->lport);
    mc_wr_be16(th + 2u, sk->rport);
    mc_wr_be32(th + 4u, sk->snd_nxt);
    mc_wr_be32(th + 8u, sk->rcv_nxt);
    th[12] = 0x50u;
    th[13] = flags;
    th[14] = 0x10u; th[15] = 0u; /* window = 4096 */
    th[16] = 0u;    th[17] = 0u;
    th[18] = 0u;    th[19] = 0u;
    if (data_len != 0u) memcpy(eth_out + 54u, data, data_len);

    u32 cs = mc_ip_l4_checksum(net->ip, sk->rip, (u32)IP_PROTO_TCP, th, data_len + (u32)TCP_HDR_LEN);
    mc_wr_be16(th + 16u, (u16)cs);

    sk->snd_nxt += data_len + ((flags & (TCP_FLG_SYN | TCP_FLG_FIN)) ? 1u : 0u);
    return data_len + 54u;
}

i32 mc_tcp_listen(NetState *net, u32 local_port, u32 role) {
    for (u32 i = 0; i < (u32)TCPSOCK_MAX; i++) {
        if (net->socks[i].state == (u8)TCP_ST_CLOSED) {
            memset(&net->socks[i], 0, sizeof(TcpSock));
            net->socks[i].state = (u8)TCP_ST_LISTEN;
            net->socks[i].role  = (u8)role;
            net->socks[i].lport = (u16)local_port;
            return (i32)i;
        }
    }
    return -1;
}

i32 mc_tcp_connect(NetState *net, u32 dst_ip_nbo, u32 dst_port, u32 role,
                   u8 *tx_out, u32 *tx_len_out) {
    *tx_len_out = 0u;
    for (u32 i = 0; i < (u32)TCPSOCK_MAX; i++) {
        if (net->socks[i].state == (u8)TCP_ST_CLOSED) {
            TcpSock *sk = &net->socks[i];
            memset(sk, 0, sizeof(*sk));
            sk->state = (u8)TCP_ST_SYN_SENT;
            sk->role  = (u8)role;
            sk->lport = (u16)((((u32)net->ip_id + net->sntp_epoch + i) & 0x3FFFu) | 0xC000u);
            sk->rport = (u16)dst_port;
            sk->rip   = dst_ip_nbo;
            u32 isn   = 0x10001000u + net->sntp_epoch + ((u32)net->ip_id << 12) + i;
            sk->snd_nxt = isn;
            sk->snd_una = isn;
            *tx_len_out = tcp_build_seg(net, sk, (u8)TCP_FLG_SYN, 0, 0u, tx_out);
            return (i32)i;
        }
    }
    return -1;
}

u32 mc_tcp_send(NetState *net, u32 sock_idx, const u8 *data, u32 len, u8 *tx_out) {
    if (sock_idx >= (u32)TCPSOCK_MAX) return 0u;
    TcpSock *sk = &net->socks[sock_idx];
    if (sk->state != (u8)TCP_ST_ESTABLISHED) return 0u;
    return tcp_build_seg(net, sk, (u8)(TCP_FLG_PSH | TCP_FLG_ACK), data, len, tx_out);
}

u32 mc_tcp_close(NetState *net, u32 sock_idx, u8 *tx_out) {
    if (sock_idx >= (u32)TCPSOCK_MAX) return 0u;
    TcpSock *sk = &net->socks[sock_idx];
    if (sk->state == (u8)TCP_ST_CLOSED) return 0u;
    sk->state = (u8)TCP_ST_FIN_WAIT1;
    return tcp_build_seg(net, sk, (u8)(TCP_FLG_FIN | TCP_FLG_ACK), 0, 0u, tx_out);
}

i32 mc_tcp_rx_ip(NetState *net, const u8 *eth, u32 eth_len, u32 now_ms,
                 u8 *tx_out, u32 *tx_len_out, u8 *app_out, u32 *app_len_out, u32 *app_sock_out) {
    (void)now_ms;
    if (eth_len < 54u) return 0;

    u32 src_ip = mc_rd_le32(eth + 26u);
    u16 sport  = mc_rd_be16(eth + 34u);
    u16 dport  = mc_rd_be16(eth + 36u);
    u8  rflags = eth[47];

    i32 match = -1;
    for (u32 i = 0; i < (u32)TCPSOCK_MAX; i++) {
        TcpSock *sk = &net->socks[i];
        if (sk->state == (u8)TCP_ST_CLOSED || sk->lport != dport) continue;
        if (sk->state == (u8)TCP_ST_LISTEN) {
            match = (i32)i;
            continue;
        }
        if (sk->rport == sport && sk->rip == src_ip) {
            match = (i32)i;
            break;
        }
        if (sk->role == (u8)TCP_ROLE_COMPANION &&
            (rflags & (TCP_FLG_SYN | TCP_FLG_ACK)) == (u8)TCP_FLG_SYN) {
            sk->state = (u8)TCP_ST_LISTEN;
            match = (i32)i;
            break;
        }
    }
    if (match < 0) return 0;
    if (app_sock_out) *app_sock_out = (u32)match;

    TcpSock *sk = &net->socks[match];
    u32 rx_seq  = mc_rd_be32(eth + 38u);
    u32 rx_ack  = mc_rd_be32(eth + 42u);
    u32 th_len  = ((u32)(eth[46] >> 4)) << 2;
    i32 pay_len = (i32)mc_rd_be16(eth + 16u) - 20 - (i32)th_len;
    if (pay_len < 0) pay_len = 0;
    const u8 *pay = eth + 34u + th_len;

    if (rflags & (u8)TCP_FLG_RST) {
        sk->state = (u8)TCP_ST_CLOSED;
        return 2;
    }

    if (sk->state == (u8)TCP_ST_LISTEN) {
        if (!(rflags & (u8)TCP_FLG_SYN)) return 0;
        sk->rport   = sport;
        sk->rip     = src_ip;
        sk->rcv_nxt = rx_seq + 1u;
        sk->snd_nxt = 0x20002000u;
        sk->snd_una = 0x20002000u;
        sk->state   = (u8)TCP_ST_SYN_RCVD;
        *tx_len_out = tcp_build_seg(net, sk, (u8)(TCP_FLG_SYN | TCP_FLG_ACK), 0, 0u, tx_out);
        return 0;
    }

    if (sk->state == (u8)TCP_ST_SYN_SENT) {
        if ((rflags & (TCP_FLG_SYN | TCP_FLG_ACK)) != (u8)(TCP_FLG_SYN | TCP_FLG_ACK)) return 0;
        sk->snd_una = rx_ack;
        sk->rcv_nxt = rx_seq + 1u;
        sk->state   = (u8)TCP_ST_ESTABLISHED;
        *tx_len_out = tcp_build_seg(net, sk, (u8)TCP_FLG_ACK, 0, 0u, tx_out);
        return 3;
    }

    if (sk->state == (u8)TCP_ST_SYN_RCVD) {
        if (!(rflags & (u8)TCP_FLG_ACK)) return 0;
        sk->snd_una = rx_ack;
        sk->state   = (u8)TCP_ST_ESTABLISHED;
        if (pay_len == 0) return 3;
        goto deliver_data;
    }

    if (sk->state == (u8)TCP_ST_ESTABLISHED) {
        sk->snd_una = rx_ack;
        if (pay_len != 0) goto deliver_data;
        if (rflags & (u8)TCP_FLG_FIN) {
            sk->rcv_nxt++;
            *tx_len_out = tcp_build_seg(net, sk, (u8)(TCP_FLG_FIN | TCP_FLG_ACK), 0, 0u, tx_out);
            sk->state = (u8)TCP_ST_CLOSED;
            return 2;
        }
        return 0;
    }

    if (sk->state == (u8)TCP_ST_FIN_WAIT1) {
        if (!(rflags & (u8)TCP_FLG_FIN)) return 0;
        sk->rcv_nxt++;
        *tx_len_out = tcp_build_seg(net, sk, (u8)TCP_FLG_ACK, 0, 0u, tx_out);
        sk->state = (u8)TCP_ST_CLOSED;
        return 2;
    }
    return 0;

deliver_data:
    if (rx_seq != sk->rcv_nxt) {
        *tx_len_out = tcp_build_seg(net, sk, (u8)TCP_FLG_ACK, 0, 0u, tx_out);
        return 0;
    }
    memcpy(app_out, pay, (u32)pay_len);
    *app_len_out = (u32)pay_len;
    sk->rcv_nxt += (u32)pay_len;
    if (rflags & (u8)TCP_FLG_FIN) {
        sk->rcv_nxt++;
        sk->state = (u8)TCP_ST_CLOSED;
    }
    *tx_len_out = tcp_build_seg(net, sk, (u8)TCP_FLG_ACK, 0, 0u, tx_out);
    return 1;
}
