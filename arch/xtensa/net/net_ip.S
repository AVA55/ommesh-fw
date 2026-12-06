/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * Minimal IPv4 / ARP / ICMP / UDP / DHCP (Client + AP Server) / DNS / SNTP
 * Compatible with BOTH qemu-xtensa-static (-cpu dc232b) AND ESP32-S3 silicon.
 * ============================================================================ */
#include "wifi_consts.inc"

    .weak mc_tcp_rx_ip

    .section .rodata.net_ip, "a", @progbits
    .align 4
.Lnip_bcast:
    .byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
.Lnip_dhcp_magic:
    .byte 0x63, 0x82, 0x53, 0x63

    .section .text._nip_util, "ax", @progbits
    .align 4
    .type _nip_memcpy, @function
_nip_memcpy:
    entry   sp, 16
.Lnmc_l:
    beqz    a4, .Lnmc_d
    l8ui    a5, a3, 0; s8i a5, a2, 0
    addi    a2, a2, 1; addi a3, a3, 1; addi a4, a4, -1
    j       .Lnmc_l
.Lnmc_d:
    retw.n

    .align 4
    .type _nip_memzero, @function
_nip_memzero:
    entry   sp, 16
    movi    a4, 0
.Lnmz_l:
    beqz    a3, .Lnmz_d
    s8i     a4, a2, 0; addi a2, a2, 1; addi a3, a3, -1
    j       .Lnmz_l
.Lnmz_d:
    retw.n

    .align 4
    .type _nip_rd32, @function
_nip_rd32:
    entry   sp, 16
    l8ui    a3, a2, 0
    l8ui    a4, a2, 1; slli a4, a4, 8;  or a3, a3, a4
    l8ui    a4, a2, 2; slli a4, a4, 16; or a3, a3, a4
    l8ui    a4, a2, 3; slli a4, a4, 24; or a2, a3, a4
    retw.n

    .align 4
    .type _nip_wr32, @function
_nip_wr32:
    entry   sp, 16
    s8i     a3, a2, 0
    srli    a4, a3, 8;  s8i a4, a2, 1
    srli    a4, a3, 16; s8i a4, a2, 2
    srli    a4, a3, 24; s8i a4, a2, 3
    retw.n

    .align 4
    .type _nip_rd16be, @function
_nip_rd16be:
    entry   sp, 16
    l8ui    a3, a2, 0; slli a3, a3, 8
    l8ui    a4, a2, 1; or a2, a3, a4
    retw.n

/* ============================================================================
 * u32 mc_ip_checksum(const u8 *buf, u32 len)
 * ============================================================================ */
    .section .text.mc_ip_checksum, "ax", @progbits
    .align 4
    .globl mc_ip_checksum
    .type mc_ip_checksum, @function
mc_ip_checksum:
    entry   sp, 16
    movi    a4, 0
.Lcs_l:
    bltui   a3, 2, .Lcs_odd
    l8ui    a5, a2, 0; slli a5, a5, 8
    l8ui    a6, a2, 1; or a5, a5, a6
    add     a4, a4, a5
    addi    a2, a2, 2; addi a3, a3, -2
    j       .Lcs_l
.Lcs_odd:
    beqz    a3, .Lcs_f
    l8ui    a5, a2, 0; slli a5, a5, 8; add a4, a4, a5
.Lcs_f:
    srli    a5, a4, 16
    beqz    a5, .Lcs_d
    extui   a4, a4, 0, 16
    add     a4, a4, a5
    j       .Lcs_f
.Lcs_d:
    movi    a5, 0xFFFF
    xor     a2, a4, a5
    retw.n
    .size mc_ip_checksum, .-mc_ip_checksum

/* ============================================================================
 * u32 mc_ip_l4_checksum(src_ip_nbo, dst_ip_nbo, proto, seg, seg_len)
 * ============================================================================ */
    .section .text.mc_ip_l4_checksum, "ax", @progbits
    .align 4
    .globl mc_ip_l4_checksum
    .type mc_ip_l4_checksum, @function
mc_ip_l4_checksum:
    entry   sp, 16
    extui   a7, a2, 0, 8;  slli a7, a7, 8
    extui   a8, a2, 8, 8;  or a7, a7, a8
    extui   a8, a2, 16, 8; slli a8, a8, 8; add a7, a7, a8
    extui   a8, a2, 24, 8; add a7, a7, a8

    extui   a8, a3, 0, 8;  slli a8, a8, 8; add a7, a7, a8
    extui   a8, a3, 8, 8;  add a7, a7, a8
    extui   a8, a3, 16, 8; slli a8, a8, 8; add a7, a7, a8
    extui   a8, a3, 24, 8; add a7, a7, a8

    add     a7, a7, a4                      /* proto */
    add     a7, a7, a6                      /* seg_len */
.Ll4_l:
    bltui   a6, 2, .Ll4_odd
    l8ui    a8, a5, 0; slli a8, a8, 8
    l8ui    a9, a5, 1; or a8, a8, a9
    add     a7, a7, a8
    addi    a5, a5, 2; addi a6, a6, -2
    j       .Ll4_l
.Ll4_odd:
    beqz    a6, .Ll4_f
    l8ui    a8, a5, 0; slli a8, a8, 8; add a7, a7, a8
.Ll4_f:
    srli    a8, a7, 16
    beqz    a8, .Ll4_d
    extui   a7, a7, 0, 16
    add     a7, a7, a8
    j       .Ll4_f
.Ll4_d:
    movi    a8, 0xFFFF
    xor     a2, a7, a8
    retw.n
    .size mc_ip_l4_checksum, .-mc_ip_l4_checksum

/* ============================================================================
 * void mc_net_init(net, mac6, is_ap)
 * ============================================================================ */
    .section .text.mc_net_init, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_net_init
    .type mc_net_init, @function
mc_net_init:
    entry   sp, 32
    mov     a10, a2; movi a11, NET_STATE_SIZE; call8 _nip_memzero
    mov     a10, a2; mov a11, a3; movi a12, 6; call8 _nip_memcpy
    s8i     a4, a2, NET_OFF_IS_AP

    addi    a10, a3, 2; call8 _nip_rd32
    movi    a5, 0x4D430001
    xor     a10, a10, a5
    s32i    a10, a2, NET_OFF_DHCP_XID

    beqz    a4, .Lni_sta
    movi    a5, 0x0104A8C0
    s32i    a5, a2, NET_OFF_IP
    s32i    a5, a2, NET_OFF_GW
    s32i    a5, a2, NET_OFF_DNS
    movi    a5, 0x00FFFFFF
    s32i    a5, a2, NET_OFF_MASK
    movi    a5, 2; s8i a5, a2, NET_OFF_AP_NEXT_HOST
    movi    a5, DHCP_ST_BOUND; s8i a5, a2, NET_OFF_DHCP_STATE
    retw.n
.Lni_sta:
    movi    a5, DHCP_ST_DISCOVER; s8i a5, a2, NET_OFF_DHCP_STATE
    retw.n
    .size mc_net_init, .-mc_net_init

/* ============================================================================
 * ARP cache update / lookup
 * ============================================================================ */
    .section .text.mc_net_arp, "ax", @progbits
    .align 4
    .globl mc_net_arp_update
    .type mc_net_arp_update, @function
mc_net_arp_update:
    entry   sp, 32
    /* Always pin default gateway (NET_OFF_GW) in slot 0 so LAN broadcasts never evict it */
    l32i    a8, a2, NET_OFF_GW
    beqz    a8, .Lau_scan_init
    bne     a3, a8, .Lau_scan_init
    addi    a5, a2, NET_OFF_ARP_TBL
    j       .Lau_hit
.Lau_scan_init:
    addi    a5, a2, NET_OFF_ARP_TBL
    movi    a6, 0
    movi    a7, -1
.Lau_s:
    bgeui   a6, ARP_TBL_MAX, .Lau_ins
    l8ui    a8, a5, ARP_ENT_VALID
    beqz    a8, .Lau_fr
    l32i    a8, a5, ARP_ENT_IP
    beq     a8, a3, .Lau_hit
    j       .Lau_nx
.Lau_fr:
    bgez    a7, .Lau_nx
    mov     a7, a6
.Lau_nx:
    addi    a5, a5, ARP_ENT_SIZE
    addi    a6, a6, 1
    j       .Lau_s
.Lau_ins:
    bgez    a7, .Lau_use
    /* Never evict slot 0 if it holds the default gateway (NET_OFF_GW)! */
    l32i    a8, a2, NET_OFF_GW
    addi    a5, a2, NET_OFF_ARP_TBL
    l32i    a9, a5, ARP_ENT_IP
    movi    a7, 0
    bne     a8, a9, .Lau_use
    movi    a7, 3
.Lau_use:
    /* offset = a7 * 12 = (a7 * 3) << 2 */
    addx2   a8, a7, a7
    slli    a8, a8, 2
    addi    a5, a2, NET_OFF_ARP_TBL
    add     a5, a5, a8
.Lau_hit:
    s32i    a3, a5, ARP_ENT_IP
    movi    a8, 1; s8i a8, a5, ARP_ENT_VALID
    addi    a10, a5, ARP_ENT_MAC; mov a11, a4; movi a12, 6; call8 _nip_memcpy
    retw.n
    .size mc_net_arp_update, .-mc_net_arp_update

    .align 4
    .globl mc_net_arp_lookup
    .type mc_net_arp_lookup, @function
mc_net_arp_lookup:
    entry   sp, 16
    addi    a4, a2, NET_OFF_ARP_TBL
    movi    a5, 0
.Lal_s:
    bgeui   a5, ARP_TBL_MAX, .Lal_m
    l8ui    a6, a4, ARP_ENT_VALID
    beqz    a6, .Lal_nx
    l32i    a6, a4, ARP_ENT_IP
    bne     a6, a3, .Lal_nx
    addi    a2, a4, ARP_ENT_MAC
    retw.n
.Lal_nx:
    addi    a4, a4, ARP_ENT_SIZE; addi a5, a5, 1; j .Lal_s
.Lal_m:
    movi    a2, 0
    retw.n
    .size mc_net_arp_lookup, .-mc_net_arp_lookup

/* ============================================================================
 * u32 mc_net_build_arp_req(net, target_ip_nbo, eth_out) -> 42
 * ============================================================================ */
    .section .text.mc_net_build_arp_req, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_net_build_arp_req
    .type mc_net_build_arp_req, @function
mc_net_build_arp_req:
    entry   sp, 32
    mov     a10, a4; movi a11, .Lnip_bcast; movi a12, 6; call8 _nip_memcpy
    addi    a10, a4, 6;  mov a11, a2; movi a12, 6; call8 _nip_memcpy
    movi    a8, 0x08; s8i a8, a4, 12; movi a8, 0x06; s8i a8, a4, 13
    movi    a8, 0;    s8i a8, a4, 14; movi a8, 1;    s8i a8, a4, 15
    movi    a8, 0x08; s8i a8, a4, 16; movi a8, 0;    s8i a8, a4, 17
    movi    a8, 6;    s8i a8, a4, 18; movi a8, 4;    s8i a8, a4, 19
    movi    a8, 0;    s8i a8, a4, 20; movi a8, ARP_OP_REQUEST; s8i a8, a4, 21
    addi    a10, a4, 22; mov a11, a2; movi a12, 6; call8 _nip_memcpy
    addi    a10, a4, 28; l32i a11, a2, NET_OFF_IP; call8 _nip_wr32
    addi    a10, a4, 32; movi a11, 6; call8 _nip_memzero
    addi    a10, a4, 38; mov a11, a3; call8 _nip_wr32
    movi    a2, 42
    retw.n
    .size mc_net_build_arp_req, .-mc_net_build_arp_req

/* ============================================================================
 * _nip_fill_eth_ip(net, dst_mac, dst_ip, proto, l4_len, eth_out)
 * ============================================================================ */
    .section .text._nip_fill_eth_ip, "ax", @progbits
    .align 4
    .literal_position
    .globl _nip_fill_eth_ip
    .type _nip_fill_eth_ip, @function
_nip_fill_eth_ip:
    entry   sp, 32
    bnez    a3, .Lfe_dm
    movi    a8, -1; beq a4, a8, .Lfe_bc
    mov     a10, a2; mov a11, a4; call8 mc_net_arp_lookup
    bnez    a10, .Lfe_fd
    mov     a10, a2; l32i a11, a2, NET_OFF_GW; call8 mc_net_arp_lookup
    bnez    a10, .Lfe_fd
.Lfe_bc:
    movi    a3, .Lnip_bcast
    j       .Lfe_dm
.Lfe_fd:
    mov     a3, a10
.Lfe_dm:
    mov     a10, a7;    mov a11, a3; movi a12, 6; call8 _nip_memcpy
    addi    a10, a7, 6; mov a11, a2; movi a12, 6; call8 _nip_memcpy
    movi    a8, 0x08; s8i a8, a7, 12
    movi    a8, 0;    s8i a8, a7, 13

    addi    a3, a7, 14                      /* a3 = ip hdr (callee-saved!) */
    movi    a8, 0x45; s8i a8, a3, 0
    movi    a8, 0;    s8i a8, a3, 1
    addi    a8, a6, IP_HDR_LEN
    srli    a9, a8, 8; s8i a9, a3, 2; s8i a8, a3, 3
    l16ui   a8, a2, NET_OFF_IP_ID; addi a8, a8, 1; s16i a8, a2, NET_OFF_IP_ID
    srli    a9, a8, 8; s8i a9, a3, 4; s8i a8, a3, 5
    movi    a8, 0; s8i a8, a3, 6; s8i a8, a3, 7
    movi    a8, 64; s8i a8, a3, 8
    s8i     a5, a3, 9
    movi    a8, 0; s8i a8, a3, 10; s8i a8, a3, 11

    addi    a10, a3, 12; l32i a11, a2, NET_OFF_IP; call8 _nip_wr32
    addi    a10, a3, 16; mov  a11, a4;             call8 _nip_wr32

    mov     a10, a3; movi a11, IP_HDR_LEN; call8 mc_ip_checksum
    srli    a9, a10, 8; s8i a9, a3, 10; s8i a10, a3, 11
    retw.n
    .size _nip_fill_eth_ip, .-_nip_fill_eth_ip

/* ============================================================================
 * u32 mc_net_build_udp(net, dst_mac, dst_ip, sport, dport, pay, plen, eth_out)
 *   a2..a7 = first 6, 48(sp)=plen, 52(sp)=eth_out
 * ============================================================================ */
    .section .text.mc_net_build_udp, "ax", @progbits
    .align 4
    .globl mc_net_build_udp
    .type mc_net_build_udp, @function
mc_net_build_udp:
    entry   sp, 48
    l32i    a8, sp, 48                      /* plen */
    l32i    a9, sp, 52                      /* eth_out */
    s32i    a8, sp, 0
    s32i    a9, sp, 4

    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, IP_PROTO_UDP
    addi    a14, a8, UDP_HDR_LEN; mov a15, a9
    call8   _nip_fill_eth_ip

    l32i    a8, sp, 0                       /* plen */
    l32i    a9, sp, 4                       /* eth_out */
    addi    a3, a9, 34
    srli    a10, a5, 8; s8i a10, a3, 0; s8i a5, a3, 1
    srli    a10, a6, 8; s8i a10, a3, 2; s8i a6, a3, 3
    addi    a11, a8, UDP_HDR_LEN
    srli    a10, a11, 8; s8i a10, a3, 4; s8i a11, a3, 5
    movi    a10, 0; s8i a10, a3, 6; s8i a10, a3, 7

    addi    a10, a9, 42; mov a11, a7; mov a12, a8; call8 _nip_memcpy
    /* Compute real IPv4 UDP checksum via mc_ip_l4_checksum (0 -> 0xFFFF per RFC 768) */
    l32i    a8, sp, 0                       /* plen */
    l32i    a9, sp, 4                       /* eth_out */
    l32i    a10, a2, NET_OFF_IP             /* src_ip_nbo */
    mov     a11, a4                         /* dst_ip_nbo */
    movi    a12, IP_PROTO_UDP
    addi    a13, a9, 34                     /* UDP hdr + pay */
    addi    a14, a8, UDP_HDR_LEN            /* udp_len */
    call8   mc_ip_l4_checksum
    bnez    a10, 1f
    movi    a10, 0xFFFF
1:  l32i    a9, sp, 4
    srli    a11, a10, 8; s8i a11, a9, 40; s8i a10, a9, 41
    l32i    a8, sp, 0
    addi    a2, a8, 42
    retw.n
    .size mc_net_build_udp, .-mc_net_build_udp

/* ============================================================================
 * u32 mc_net_build_dhcp(net, msg_type, eth_out)
 * ============================================================================ */
    .section .text.mc_net_build_dhcp, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_net_build_dhcp
    .type mc_net_build_dhcp, @function
mc_net_build_dhcp:
    /* sp+0..7=args, +16..315=dhcp(300B RFC1542 min) (+36 save) */
    entry   sp, 352
    addi    a5, sp, 16                      /* dhcp buf */
    mov     a10, a5; movi a11, 300; call8 _nip_memzero
    movi    a6, 1; s8i a6, a5, 0; s8i a6, a5, 1
    movi    a6, 6; s8i a6, a5, 2
    addi    a10, a5, 4; l32i a11, a2, NET_OFF_DHCP_XID; call8 _nip_wr32
    movi    a6, 0x80; s8i a6, a5, 10        /* BROADCAST flag (0x8000) */
    addi    a10, a5, 28; mov a11, a2; movi a12, 6; call8 _nip_memcpy

    movi    a6, 236; add a6, a5, a6
    mov     a10, a6; movi a11, .Lnip_dhcp_magic; movi a12, 4; call8 _nip_memcpy
    movi    a7, 53; s8i a7, a6, 4
    movi    a7, 1;  s8i a7, a6, 5
    s8i     a3, a6, 6
    addi    a6, a6, 7                       /* opt cursor (callee-saved a6!) */

    bnei    a3, DHCP_MSG_REQUEST, .Lbd_prl
    movi    a7, 50; s8i a7, a6, 0; movi a7, 4; s8i a7, a6, 1
    addi    a10, a6, 2; l32i a11, a2, NET_OFF_DHCP_OFFER; call8 _nip_wr32
    addi    a6, a6, 6
    movi    a7, 54; s8i a7, a6, 0; movi a7, 4; s8i a7, a6, 1
    addi    a10, a6, 2; l32i a11, a2, NET_OFF_DHCP_SRV; call8 _nip_wr32
    addi    a6, a6, 6

.Lbd_prl:
    movi    a7, 55;  s8i a7, a6, 0
    movi    a7, 3;   s8i a7, a6, 1
    movi    a7, 1;   s8i a7, a6, 2
    movi    a7, 3;   s8i a7, a6, 3
    movi    a7, 6;   s8i a7, a6, 4
    movi    a7, 255; s8i a7, a6, 5

    movi    a7, 300; s32i a7, sp, 0
    s32i    a4, sp, 4
    mov     a10, a2; movi a11, .Lnip_bcast; movi a12, -1
    movi    a13, UDP_PORT_DHCP_CLI; movi a14, UDP_PORT_DHCP_SRV; mov a15, a5
    call8   mc_net_build_udp
    mov     a2, a10
    retw.n
    .size mc_net_build_dhcp, .-mc_net_build_dhcp

/* ============================================================================
 * u32 mc_net_build_dns(net, host, host_len, eth_out)
 * ============================================================================ */
    .section .text.mc_net_build_dns, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_net_build_dns
    .type mc_net_build_dns, @function
mc_net_build_dns:
    /* sp+0..7=args, +16..143=dns(128) (+48 save) */
    entry   sp, 192
    addi    a6, sp, 16
    mov     a10, a6; movi a11, 128; call8 _nip_memzero
    l16ui   a7, a2, NET_OFF_DNS_XID; addi a7, a7, 1; s16i a7, a2, NET_OFF_DNS_XID
    srli    a8, a7, 8; s8i a8, a6, 0; s8i a7, a6, 1
    movi    a7, 1; s8i a7, a6, 2; s8i a7, a6, 5

    addi    a7, a6, 12                      /* len ptr */
    addi    a8, a6, 13                      /* wr ptr */
    movi    a9, 0                           /* label len */
    movi    a10, 0                          /* idx */
.Ldn_e:
    bgeu    a10, a4, .Ldn_end
    add     a11, a3, a10
    l8ui    a12, a11, 0
    movi    a13, '.'
    beq     a12, a13, .Ldn_dot
    s8i     a12, a8, 0; addi a8, a8, 1; addi a9, a9, 1; addi a10, a10, 1; j .Ldn_e
.Ldn_dot:
    s8i     a9, a7, 0; mov a7, a8; addi a8, a8, 1; movi a9, 0; addi a10, a10, 1; j .Ldn_e
.Ldn_end:
    s8i     a9, a7, 0
    movi    a9, 0; s8i a9, a8, 0
    s8i     a9, a8, 1; movi a10, 1; s8i a10, a8, 2
    s8i     a9, a8, 3; s8i a10, a8, 4
    addi    a8, a8, 5
    sub     a7, a8, a6                      /* dns_len */

    movi    a8, 1; s8i a8, a2, NET_OFF_DNS_STATUS
    s32i    a7, sp, 0
    s32i    a5, sp, 4
    mov     a10, a2; movi a11, 0; l32i a12, a2, NET_OFF_DNS
    movi    a13, 53001; movi a14, UDP_PORT_DNS; mov a15, a6
    call8   mc_net_build_udp
    mov     a2, a10
    retw.n
    .size mc_net_build_dns, .-mc_net_build_dns

/* ============================================================================
 * u32 mc_net_build_sntp(net, server_ip_nbo, eth_out)
 * ============================================================================ */
    .section .text.mc_net_build_sntp, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_net_build_sntp
    .type mc_net_build_sntp, @function
mc_net_build_sntp:
    /* sp+0..7=args, +16..63=ntp(48) (+48 save) */
    entry   sp, 112
    addi    a5, sp, 16
    mov     a10, a5; movi a11, 48; call8 _nip_memzero
    movi    a6, 0x23; s8i a6, a5, 0

    movi    a6, 48; s32i a6, sp, 0
    s32i    a4, sp, 4
    mov     a10, a2; movi a11, 0; mov a12, a3
    movi    a13, 12301; movi a14, UDP_PORT_SNTP; mov a15, a5
    call8   mc_net_build_udp
    mov     a2, a10
    retw.n
    .size mc_net_build_sntp, .-mc_net_build_sntp

/* ============================================================================
 * i32 mc_net_rx_eth(net, eth, len, now_ms, tx_out, tx_len,
 *                   app_out, app_len, app_sock)
 *   a2..a7 = first 6, 368(sp)=app_out, 372(sp)=app_len, 376(sp)=app_sock
 * ============================================================================ */
    .section .text.mc_net_rx_eth, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_net_rx_eth
    .type mc_net_rx_eth, @function
mc_net_rx_eth:
    /* sp+0..15=call args, +16=app_out, +20=app_len, +24=app_sock, +32..311=dhcp_rsp(280) (+56 save) */
    entry   sp, 368
    l32i    a8, sp, 368; s32i a8, sp, 16
    l32i    a9, sp, 372; s32i a9, sp, 20
    l32i    a8, sp, 376; s32i a8, sp, 24

    movi    a8, 0
    s32i    a8, a7, 0                       /* *tx_len = 0 */
    s32i    a8, a9, 0                       /* *app_len = 0 */

    movi    a8, ETH_HDR_LEN
    bltu    a4, a8, .Lnr_none

    addi    a10, a3, 12; call8 _nip_rd16be
    movi    a8, ETHERTYPE_ARP;  beq a10, a8, .Lnr_arp
    movi    a8, ETHERTYPE_IPV4; beq a10, a8, .Lnr_ipv4
    j       .Lnr_none

.Lnr_arp:
    movi    a8, (ETH_HDR_LEN + ARP_PKT_LEN)
    bltu    a4, a8, .Lnr_none
    addi    a10, a3, 28; call8 _nip_rd32
    mov     a11, a10; mov a10, a2; addi a12, a3, 22; call8 mc_net_arp_update

    addi    a10, a3, 20; call8 _nip_rd16be
    bnei    a10, ARP_OP_REQUEST, .Lnr_none
    addi    a10, a3, 38; call8 _nip_rd32
    l32i    a8, a2, NET_OFF_IP
    beqz    a8, .Lnr_none
    bne     a10, a8, .Lnr_none

    mov     a10, a6;     addi a11, a3, 6;  movi a12, 6; call8 _nip_memcpy
    addi    a10, a6, 6;  mov  a11, a2;     movi a12, 6; call8 _nip_memcpy
    movi    a8, 0x08; s8i a8, a6, 12; movi a8, 0x06; s8i a8, a6, 13
    addi    a10, a6, 14; addi a11, a3, 14; movi a12, 6; call8 _nip_memcpy
    movi    a8, 0; s8i a8, a6, 20; movi a8, ARP_OP_REPLY; s8i a8, a6, 21
    addi    a10, a6, 22; mov  a11, a2;     movi a12, 6; call8 _nip_memcpy
    addi    a10, a6, 28; l32i a11, a2, NET_OFF_IP; call8 _nip_wr32
    addi    a10, a6, 32; addi a11, a3, 22; movi a12, 6; call8 _nip_memcpy
    addi    a10, a6, 38; addi a11, a3, 28; movi a12, 4; call8 _nip_memcpy
    movi    a8, 42; s32i a8, a7, 0
    j       .Lnr_none

.Lnr_ipv4:
    movi    a8, (ETH_HDR_LEN + IP_HDR_LEN)
    bltu    a4, a8, .Lnr_none
    /* Only learn ARP from unicast-to-us, gateway, or DNS packets (don't let LAN broadcasts evict GW!) */
    addi    a10, a3, 26; call8 _nip_rd32
    beqz    a10, .Lnr_pr
    mov     a11, a10
    l32i    a8, a2, NET_OFF_GW;  beq a11, a8, .Lnr_lrn
    l32i    a8, a2, NET_OFF_DNS; beq a11, a8, .Lnr_lrn
    addi    a10, a3, 30; call8 _nip_rd32
    l32i    a8, a2, NET_OFF_IP;  beqz a8, .Lnr_pr
    bne     a10, a8, .Lnr_pr
.Lnr_lrn:
    mov     a10, a2; addi a12, a3, 6; call8 mc_net_arp_update
.Lnr_pr:
    l8ui    a8, a3, 23
    beqi    a8, IP_PROTO_ICMP, .Lnr_icmp
    movi    a9, IP_PROTO_UDP;  beq a8, a9, .Lnr_udp
    beqi    a8, IP_PROTO_TCP,  .Lnr_tcp
    j       .Lnr_none

.Lnr_icmp:
    movi    a8, 42; bltu a4, a8, .Lnr_none
    l8ui    a8, a3, 34; bnei a8, ICMP_ECHO_REQUEST, .Lnr_none
    addi    a10, a3, 30; call8 _nip_rd32
    l32i    a8, a2, NET_OFF_IP; bne a10, a8, .Lnr_none

    mov     a10, a6;     mov  a11, a3;     mov  a12, a4; call8 _nip_memcpy
    mov     a10, a6;     addi a11, a3, 6;  movi a12, 6;  call8 _nip_memcpy
    addi    a10, a6, 6;  mov  a11, a2;     movi a12, 6;  call8 _nip_memcpy
    addi    a10, a6, 26; addi a11, a3, 30; movi a12, 4;  call8 _nip_memcpy
    addi    a10, a6, 30; addi a11, a3, 26; movi a12, 4;  call8 _nip_memcpy
    movi    a8, 0; s8i a8, a6, 24; s8i a8, a6, 25
    addi    a10, a6, 14; movi a11, 20; call8 mc_ip_checksum
    srli    a8, a10, 8; s8i a8, a6, 24; s8i a10, a6, 25
    movi    a8, 0; s8i a8, a6, 34; s8i a8, a6, 36; s8i a8, a6, 37
    addi    a10, a6, 34; addi a11, a4, -34; call8 mc_ip_checksum
    srli    a8, a10, 8; s8i a8, a6, 36; s8i a10, a6, 37
    s32i    a4, a7, 0
    j       .Lnr_none

.Lnr_udp:
    movi    a8, 42; bltu a4, a8, .Lnr_none
    addi    a10, a3, 34; call8 _nip_rd16be; mov a5, a10     /* a5 = sport */
    addi    a10, a3, 36; call8 _nip_rd16be                  /* a10 = dport */
    movi    a8, UDP_PORT_DHCP_CLI; beq a10, a8, .Lnr_dhcp_cli
    movi    a8, UDP_PORT_DHCP_SRV; beq a10, a8, .Lnr_dhcp_srv
    movi    a8, UDP_PORT_DNS;      beq a5, a8,  .Lnr_dns_rx
    movi    a8, UDP_PORT_SNTP;     beq a5, a8,  .Lnr_sntp_rx
    j       .Lnr_none

.Lnr_dhcp_cli:
    movi    a8, (42 + 244); bltu a4, a8, .Lnr_none
    addi    a10, a3, 46; call8 _nip_rd32
    l32i    a8, a2, NET_OFF_DHCP_XID; bne a10, a8, .Lnr_none

    /* Reuse a5=opt_ptr, sp+28=end_ptr, sp+28+... wait: store end at sp+8, msg_type at sp+12! */
    movi    a5, 282; add a5, a3, a5         /* opt_ptr (callee-saved!) */
    add     a8, a3, a4; s32i a8, sp, 8      /* end_ptr */
    movi    a8, 0;      s32i a8, sp, 12     /* msg_type */
.Ldc_o:
    l32i    a8, sp, 8; bgeu a5, a8, .Ldc_d
    l8ui    a8, a5, 0
    movi    a9, 255; beq a8, a9, .Ldc_d
    beqz    a8, .Ldc_p
    l8ui    a9, a5, 1
    movi    a10, 53; bne a8, a10, .Ldc_1
    l8ui    a10, a5, 2; s32i a10, sp, 12; j .Ldc_nx
.Ldc_1:
    bnei    a8, 1, .Ldc_3
    addi    a10, a5, 2; call8 _nip_rd32; s32i a10, a2, NET_OFF_MASK; j .Ldc_nx
.Ldc_3:
    bnei    a8, 3, .Ldc_6
    addi    a10, a5, 2; call8 _nip_rd32; s32i a10, a2, NET_OFF_GW; j .Ldc_nx
.Ldc_6:
    bnei    a8, 6, .Ldc_54
    addi    a10, a5, 2; call8 _nip_rd32; s32i a10, a2, NET_OFF_DNS; j .Ldc_nx
.Ldc_54:
    movi    a10, 54; bne a8, a10, .Ldc_nx
    addi    a10, a5, 2; call8 _nip_rd32; s32i a10, a2, NET_OFF_DHCP_SRV
.Ldc_nx:
    l8ui    a9, a5, 1
    addi    a5, a5, 2; add a5, a5, a9; j .Ldc_o
.Ldc_p:
    addi    a5, a5, 1; j .Ldc_o
.Ldc_d:
    l32i    a8, sp, 12
    beqi    a8, DHCP_MSG_OFFER, .Ldc_off
    bnei    a8, DHCP_MSG_ACK, .Lnr_none
    addi    a10, a3, 58; call8 _nip_rd32; s32i a10, a2, NET_OFF_IP
    movi    a8, DHCP_ST_BOUND; s8i a8, a2, NET_OFF_DHCP_STATE
    movi    a2, 3; retw.n
.Ldc_off:
    addi    a10, a3, 58; call8 _nip_rd32; s32i a10, a2, NET_OFF_DHCP_OFFER
    movi    a8, DHCP_ST_REQUEST; s8i a8, a2, NET_OFF_DHCP_STATE
    mov     a10, a2; movi a11, DHCP_MSG_REQUEST; mov a12, a6; call8 mc_net_build_dhcp
    s32i    a10, a7, 0; movi a2, 3; retw.n

.Lnr_dhcp_srv:
    l8ui    a8, a2, NET_OFF_IS_AP; beqz a8, .Lnr_none
    movi    a8, (42 + 244); bltu a4, a8, .Lnr_none
    movi    a5, 282; add a5, a3, a5
    add     a8, a3, a4
    movi    a9, 0
.Lds_o:
    bgeu    a5, a8, .Lds_c
    l8ui    a10, a5, 0
    movi    a11, 255; beq a10, a11, .Lds_c
    beqz    a10, .Lds_p
    l8ui    a11, a5, 1
    movi    a12, 53; bne a10, a12, .Lds_nx
    l8ui    a9, a5, 2; j .Lds_c
.Lds_nx:
    addi    a5, a5, 2; add a5, a5, a11; j .Lds_o
.Lds_p:
    addi    a5, a5, 1; j .Lds_o
.Lds_c:
    beqi    a9, DHCP_MSG_DISCOVER, .Lds_ro
    bnei    a9, DHCP_MSG_REQUEST, .Lnr_none
    movi    a9, DHCP_MSG_ACK; j .Lds_b
.Lds_ro:
    movi    a9, DHCP_MSG_OFFER
.Lds_b:
    s32i    a9, sp, 12                      /* save reply msg_type */
    addi    a5, sp, 32                      /* a5 = dhcp_rsp (callee-saved!) */
    mov     a10, a5; movi a11, 276; call8 _nip_memzero
    movi    a8, 2; s8i a8, a5, 0
    movi    a8, 1; s8i a8, a5, 1
    movi    a8, 6; s8i a8, a5, 2
    addi    a10, a5, 4;  addi a11, a3, 46; movi a12, 4; call8 _nip_memcpy
    addi    a10, a5, 28; addi a11, a3, 70; movi a12, 6; call8 _nip_memcpy
    l8ui    a8, a2, NET_OFF_AP_NEXT_HOST; slli a8, a8, 24
    movi    a9, 0x0004A8C0; or a11, a8, a9
    addi    a10, a5, 16; call8 _nip_wr32
    addi    a10, a5, 20; l32i a11, a2, NET_OFF_IP; call8 _nip_wr32

    /* Options start at a5 + 236 -> use a4 = a5 + 236 (callee-saved!) */
    movi    a4, 236; add a4, a5, a4
    mov     a10, a4; movi a11, .Lnip_dhcp_magic; movi a12, 4; call8 _nip_memcpy
    l32i    a9, sp, 12
    movi    a8, 53; s8i a8, a4, 4; movi a8, 1; s8i a8, a4, 5; s8i a9, a4, 6
    movi    a8, 54; s8i a8, a4, 7; movi a8, 4; s8i a8, a4, 8
    addi    a10, a4, 9;  l32i a11, a2, NET_OFF_IP;   call8 _nip_wr32
    movi    a8, 51; s8i a8, a4, 13; movi a8, 4; s8i a8, a4, 14
    movi    a8, 0x0E; s8i a8, a4, 17; movi a8, 0x10; s8i a8, a4, 18
    movi    a8, 1;  s8i a8, a4, 19; movi a8, 4; s8i a8, a4, 20
    addi    a10, a4, 21; l32i a11, a2, NET_OFF_MASK; call8 _nip_wr32
    movi    a8, 3;  s8i a8, a4, 25; movi a8, 4; s8i a8, a4, 26
    addi    a10, a4, 27; l32i a11, a2, NET_OFF_IP;   call8 _nip_wr32
    movi    a8, 6;  s8i a8, a4, 31; movi a8, 4; s8i a8, a4, 32
    addi    a10, a4, 33; l32i a11, a2, NET_OFF_IP;   call8 _nip_wr32
    movi    a8, 255; s8i a8, a4, 37

    movi    a8, 276; s32i a8, sp, 0
    s32i    a6, sp, 4
    mov     a10, a2; movi a11, .Lnip_bcast; movi a12, -1
    movi    a13, UDP_PORT_DHCP_SRV; movi a14, UDP_PORT_DHCP_CLI; mov a15, a5
    call8   mc_net_build_udp
    s32i    a10, a7, 0; movi a2, 3; retw.n

.Lnr_dns_rx:
    movi    a8, (42 + 28); bltu a4, a8, .Lnr_none
    addi    a10, a3, 42; call8 _nip_rd16be
    l16ui   a8, a2, NET_OFF_DNS_XID; bne a10, a8, .Lnr_none
    addi    a10, a3, 48; call8 _nip_rd16be; beqz a10, .Lnr_none
    addi    a5, a3, 54                      /* cursor */
    add     a6, a3, a4                      /* end */
.Ldnr_q:
    bgeu    a5, a6, .Lnr_none
    l8ui    a8, a5, 0; beqz a8, .Ldnr_a
    addi    a5, a5, 1; add a5, a5, a8; j .Ldnr_q
.Ldnr_a:
    addi    a5, a5, 5
.Ldnr_rr:
    addi    a8, a5, 12; bltu a6, a8, .Lnr_none
    l8ui    a8, a5, 0; movi a9, 0xC0; and a8, a8, a9; bne a8, a9, .Lnr_none
    addi    a5, a5, 2
    addi    a8, a5, 10; bltu a6, a8, .Lnr_none
    l8ui    a8, a5, 0; slli a8, a8, 8; l8ui a9, a5, 1; or a8, a8, a9
    l8ui    a9, a5, 8; slli a9, a9, 8; l8ui a10, a5, 9; or a9, a9, a10
    bnei    a8, 1, .Ldnr_sk
    bnei    a9, 4, .Ldnr_sk
    addi    a10, a5, 10; call8 _nip_rd32
    s32i    a10, a2, NET_OFF_DNS_RESULT
    movi    a8, 2; s8i a8, a2, NET_OFF_DNS_STATUS
    movi    a2, 3; retw.n
.Ldnr_sk:
    addi    a5, a5, 10; add a5, a5, a9; j .Ldnr_rr

.Lnr_sntp_rx:
    movi    a8, (42 + 48); bltu a4, a8, .Lnr_none
    l8ui    a8, a3, 82; slli a8, a8, 24
    l8ui    a9, a3, 83; slli a9, a9, 16; or a8, a8, a9
    l8ui    a9, a3, 84; slli a9, a9, 8;  or a8, a8, a9
    l8ui    a9, a3, 85; or a8, a8, a9
    movi    a9, SNTP_EPOCH_OFFSET
    sub     a8, a8, a9
    s32i    a8, a2, NET_OFF_SNTP_EPOCH
    movi    a8, 1; s8i a8, a2, NET_OFF_SNTP_STATUS
    movi    a2, 3; retw.n

.Lnr_tcp:
    movi    a8, mc_tcp_rx_ip
    beqz    a8, .Lnr_none
    l32i    a9, sp, 16; s32i a9, sp, 0      /* 7th: app_out */
    l32i    a9, sp, 20; s32i a9, sp, 4      /* 8th: app_len */
    l32i    a9, sp, 24; s32i a9, sp, 8      /* 9th: app_sock */
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6; mov a15, a7
    callx8  a8
    mov     a2, a10
    retw.n

.Lnr_none:
    movi    a2, 0
    retw.n
    .size mc_net_rx_eth, .-mc_net_rx_eth
