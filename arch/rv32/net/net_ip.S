/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Minimal IPv4 / ARP / ICMP / UDP / DHCP (Client + AP Server) / DNS / SNTP
 *
 * Exports:
 *   mc_ip_checksum(buf, len) -> u32 (u16 host order)
 *   mc_ip_l4_checksum(src_ip_nbo, dst_ip_nbo, proto, seg, seg_len) -> u32
 *   mc_net_init(net, mac6, is_ap)
 *   mc_net_arp_update(net, ip_nbo, mac6)
 *   mc_net_arp_lookup(net, ip_nbo) -> const u8* (or NULL)
 *   mc_net_build_udp(net, dst_mac, dst_ip, sport, dport, pay, plen, eth_out) -> u32
 *   mc_net_build_dhcp(net, msg_type, eth_out) -> u32
 *   mc_net_build_dns(net, host, host_len, eth_out) -> u32
 *   mc_net_build_sntp(net, server_ip_nbo, eth_out) -> u32
 *   mc_net_rx_eth(net, eth, len, now_ms, tx_out, tx_len, app_out, app_len, app_sock) -> i32
 * ============================================================================ */
#include "wifi_consts.inc"

    .weak mc_tcp_rx_ip

    .section .rodata.net_ip, "a", @progbits
    .balign 4
.Lnip_bcast:
    .byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
.Lnip_dhcp_magic:
    .byte 0x63, 0x82, 0x53, 0x63

/* Internal helpers */
    .section .text._nip_util, "ax", @progbits
    .type _nip_memcpy, @function
_nip_memcpy:
    beqz    a2, .Lnmc_d
    lbu     t0, 0(a1)
    sb      t0, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       _nip_memcpy
.Lnmc_d:
    ret

    .type _nip_memzero, @function
_nip_memzero:
    beqz    a1, .Lnmz_d
    sb      zero, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       _nip_memzero
.Lnmz_d:
    ret

    /* Read u32 from potentially unaligned byte ptr (preserves t0..t6!) */
    .type _nip_rd32, @function
_nip_rd32:
    lbu     a1, 0(a0)
    lbu     a2, 1(a0)
    lbu     a3, 2(a0)
    lbu     a4, 3(a0)
    slli    a2, a2, 8
    slli    a3, a3, 16
    slli    a4, a4, 24
    or      a0, a1, a2
    or      a0, a0, a3
    or      a0, a0, a4
    ret

    /* Write raw 4 bytes (NBO stored in LE u32) to unaligned byte ptr */
    .type _nip_wr32, @function
_nip_wr32:
    sb      a1, 0(a0)
    srli    t0, a1, 8;  sb t0, 1(a0)
    srli    t0, a1, 16; sb t0, 2(a0)
    srli    t0, a1, 24; sb t0, 3(a0)
    ret

    /* Read u16 big-endian */
    .type _nip_rd16be, @function
_nip_rd16be:
    lbu     t0, 0(a0)
    lbu     t1, 1(a0)
    slli    t0, t0, 8
    or      a0, t0, t1
    ret

    /* Write u16 big-endian */
    .type _nip_wr16be, @function
_nip_wr16be:
    srli    t0, a1, 8
    sb      t0, 0(a0)
    sb      a1, 1(a0)
    ret

/* ============================================================================
 * u32 mc_ip_checksum(const u8 *buf, u32 len)
 *   RFC 1071 ones'-complement 16-bit checksum (returns u16 in host order).
 * ============================================================================ */
    .section .text.mc_ip_checksum, "ax", @progbits
    .globl mc_ip_checksum
    .type mc_ip_checksum, @function
mc_ip_checksum:
    li      t0, 0                           /* sum */
.Lcs_loop:
    li      t1, 2
    bltu    a1, t1, .Lcs_odd
    lbu     t2, 0(a0)
    lbu     t3, 1(a0)
    slli    t2, t2, 8
    or      t2, t2, t3
    add     t0, t0, t2
    addi    a0, a0, 2
    addi    a1, a1, -2
    j       .Lcs_loop
.Lcs_odd:
    beqz    a1, .Lcs_fold
    lbu     t2, 0(a0)
    slli    t2, t2, 8
    add     t0, t0, t2
.Lcs_fold:
    srli    t1, t0, 16
    beqz    t1, .Lcs_done
    li      t2, 0xFFFF
    and     t0, t0, t2
    add     t0, t0, t1
    j       .Lcs_fold
.Lcs_done:
    not     t0, t0
    li      t2, 0xFFFF
    and     a0, t0, t2
    ret
    .size mc_ip_checksum, .-mc_ip_checksum

/* ============================================================================
 * u32 mc_ip_l4_checksum(u32 src_ip_nbo, u32 dst_ip_nbo, u32 proto,
 *                       const u8 *seg, u32 seg_len)
 *   IPv4 pseudo-header + TCP/UDP checksum (returns u16 host order).
 * ============================================================================ */
    .section .text.mc_ip_l4_checksum, "ax", @progbits
    .globl mc_ip_l4_checksum
    .type mc_ip_l4_checksum, @function
mc_ip_l4_checksum:
    /* Sum pseudo-header: src_ip (2 big-endian halfwords), dst_ip, proto, seg_len */
    /* Note: src_ip_nbo is in raw memory order: byte0=bits0..7, byte1=bits8..15 -> hw0 = (b0<<8)|b1 */
    andi    t1, a0, 0xFF
    srli    t2, a0, 8;  andi t2, t2, 0xFF
    slli    t1, t1, 8;  or t0, t1, t2
    srli    t1, a0, 16; andi t1, t1, 0xFF
    srli    t2, a0, 24
    slli    t1, t1, 8;  or t1, t1, t2
    add     t0, t0, t1

    andi    t1, a1, 0xFF
    srli    t2, a1, 8;  andi t2, t2, 0xFF
    slli    t1, t1, 8;  or t1, t1, t2
    add     t0, t0, t1
    srli    t1, a1, 16; andi t1, t1, 0xFF
    srli    t2, a1, 24
    slli    t1, t1, 8;  or t1, t1, t2
    add     t0, t0, t1

    add     t0, t0, a2                      /* proto */
    add     t0, t0, a4                      /* seg_len */

.Ll4_loop:
    li      t1, 2
    bltu    a4, t1, .Ll4_odd
    lbu     t2, 0(a3)
    lbu     t3, 1(a3)
    slli    t2, t2, 8
    or      t2, t2, t3
    add     t0, t0, t2
    addi    a3, a3, 2
    addi    a4, a4, -2
    j       .Ll4_loop
.Ll4_odd:
    beqz    a4, .Ll4_fold
    lbu     t2, 0(a3)
    slli    t2, t2, 8
    add     t0, t0, t2
.Ll4_fold:
    srli    t1, t0, 16
    beqz    t1, .Ll4_done
    li      t2, 0xFFFF
    and     t0, t0, t2
    add     t0, t0, t1
    j       .Ll4_fold
.Ll4_done:
    not     t0, t0
    li      t2, 0xFFFF
    and     a0, t0, t2
    ret
    .size mc_ip_l4_checksum, .-mc_ip_l4_checksum

/* ============================================================================
 * void mc_net_init(NetState *net, const u8 *mac6, u32 is_ap)
 * ============================================================================ */
    .section .text.mc_net_init, "ax", @progbits
    .globl mc_net_init
    .type mc_net_init, @function
mc_net_init:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2

    mv      a0, s0
    li      a1, NET_STATE_SIZE
    call    _nip_memzero

    mv      a0, s0
    mv      a1, s1
    li      a2, 6
    call    _nip_memcpy
    sb      s2, NET_OFF_IS_AP(s0)

    /* Seed DHCP XID from MAC bytes + magic */
    lbu     t0, 2(s1)
    lbu     t1, 3(s1); slli t1, t1, 8;  or t0, t0, t1
    lbu     t1, 4(s1); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 5(s1); slli t1, t1, 24; or t0, t0, t1
    li      t1, 0x4D430001
    xor     t0, t0, t1
    sw      t0, NET_OFF_DHCP_XID(s0)

    beqz    s2, .Lni_sta
    /* AP mode: IP=192.168.4.1 (0x0104A8C0), Mask=255.255.255.0 (0x00FFFFFF), GW=192.168.4.1 */
    li      t0, 0x0104A8C0
    sw      t0, NET_OFF_IP(s0)
    sw      t0, NET_OFF_GW(s0)
    sw      t0, NET_OFF_DNS(s0)
    li      t0, 0x00FFFFFF
    sw      t0, NET_OFF_MASK(s0)
    li      t0, 2
    sb      t0, NET_OFF_AP_NEXT_HOST(s0)
    li      t0, DHCP_ST_BOUND
    sb      t0, NET_OFF_DHCP_STATE(s0)
    j       .Lni_done

.Lni_sta:
    li      t0, DHCP_ST_DISCOVER
    sb      t0, NET_OFF_DHCP_STATE(s0)

.Lni_done:
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_net_init, .-mc_net_init

/* ============================================================================
 * void mc_net_arp_update(NetState *net, u32 ip_nbo, const u8 *mac6)
 * const u8 *mc_net_arp_lookup(NetState *net, u32 ip_nbo)
 * ============================================================================ */
    .section .text.mc_net_arp, "ax", @progbits
    .globl mc_net_arp_update
    .type mc_net_arp_update, @function
mc_net_arp_update:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    /* Always pin default gateway (NET_OFF_GW) in slot 0 so LAN broadcasts never evict it */
    lw      t3, NET_OFF_GW(a0)
    beqz    t3, .Lau_scan_init
    bne     a1, t3, .Lau_scan_init
    addi    t0, a0, NET_OFF_ARP_TBL
    j       .Lau_hit
.Lau_scan_init:
    addi    t0, a0, NET_OFF_ARP_TBL
    li      t1, 0
    li      t5, -1                          /* free slot */
.Lau_scan:
    li      t2, ARP_TBL_MAX
    bgeu    t1, t2, .Lau_ins
    lbu     t3, ARP_ENT_VALID(t0)
    beqz    t3, .Lau_free
    lw      t4, ARP_ENT_IP(t0)
    beq     t4, a1, .Lau_hit
    j       .Lau_nx
.Lau_free:
    bgez    t5, .Lau_nx
    mv      t5, t1
.Lau_nx:
    addi    t0, t0, ARP_ENT_SIZE
    addi    t1, t1, 1
    j       .Lau_scan
.Lau_ins:
    bgez    t5, .Lau_use
    /* Never evict slot 0 if it holds the default gateway (NET_OFF_GW)! */
    lw      t3, NET_OFF_GW(a0)
    addi    t0, a0, NET_OFF_ARP_TBL
    lw      t4, ARP_ENT_IP(t0)
    li      t5, 0
    bne     t3, t4, .Lau_use
    li      t5, 3
.Lau_use:
    li      t2, ARP_ENT_SIZE
    mul     t2, t5, t2
    addi    t0, a0, NET_OFF_ARP_TBL
    add     t0, t0, t2
.Lau_hit:
    sw      a1, ARP_ENT_IP(t0)
    li      t3, 1
    sb      t3, ARP_ENT_VALID(t0)
    addi    a0, t0, ARP_ENT_MAC
    mv      a1, a2
    li      a2, 6
    call    _nip_memcpy
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
    .size mc_net_arp_update, .-mc_net_arp_update

    .globl mc_net_arp_lookup
    .type mc_net_arp_lookup, @function
mc_net_arp_lookup:
    addi    t0, a0, NET_OFF_ARP_TBL
    li      t1, 0
.Lal_scan:
    li      t2, ARP_TBL_MAX
    bgeu    t1, t2, .Lal_miss
    lbu     t3, ARP_ENT_VALID(t0)
    beqz    t3, .Lal_nx
    lw      t4, ARP_ENT_IP(t0)
    bne     t4, a1, .Lal_nx
    addi    a0, t0, ARP_ENT_MAC
    ret
.Lal_nx:
    addi    t0, t0, ARP_ENT_SIZE
    addi    t1, t1, 1
    j       .Lal_scan
.Lal_miss:
    li      a0, 0
    ret
    .size mc_net_arp_lookup, .-mc_net_arp_lookup

/* ============================================================================
 * u32 mc_net_build_arp_req(NetState *net, u32 target_ip_nbo, u8 *eth_out) -> 42
 * ============================================================================ */
    .section .text.mc_net_build_arp_req, "ax", @progbits
    .globl mc_net_build_arp_req
    .type mc_net_build_arp_req, @function
mc_net_build_arp_req:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      a0, s2;      la a1, .Lnip_bcast; li a2, 6; call _nip_memcpy
    addi    a0, s2, 6;   mv a1, s0;          li a2, 6; call _nip_memcpy
    li      t0, 0x08; sb t0, 12(s2); li t0, 0x06; sb t0, 13(s2)
    sb      zero, 14(s2); li t0, 1; sb t0, 15(s2)
    li      t0, 0x08; sb t0, 16(s2); sb zero, 17(s2)
    li      t0, 6; sb t0, 18(s2); li t0, 4; sb t0, 19(s2)
    sb      zero, 20(s2); li t0, ARP_OP_REQUEST; sb t0, 21(s2)
    addi    a0, s2, 22;  mv a1, s0;          li a2, 6; call _nip_memcpy
    addi    a0, s2, 28;  lw a1, NET_OFF_IP(s0); call _nip_wr32
    addi    a0, s2, 32;  li a1, 6; call _nip_memzero
    addi    a0, s2, 38;  mv a1, s1; call _nip_wr32
    li      a0, 42
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_net_build_arp_req, .-mc_net_build_arp_req

/* ============================================================================
 * Internal: _nip_fill_eth_ip(net, dst_mac, dst_ip, proto, l4_len, eth_out)
 *   Fills 14B Ethernet + 20B IPv4 header with valid checksum.
 * ============================================================================ */
    .section .text._nip_fill_eth_ip, "ax", @progbits
    .globl _nip_fill_eth_ip
    .type _nip_fill_eth_ip, @function
_nip_fill_eth_ip:
    /* a0=net, a1=dst_mac_or_null, a2=dst_ip, a3=proto, a4=l4_len, a5=eth_out */
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)

    mv      s0, a0                          /* net */
    mv      s1, a1                          /* dst_mac */
    mv      s2, a2                          /* dst_ip */
    mv      s3, a3                          /* proto */
    mv      s4, a4                          /* l4_len */
    mv      s5, a5                          /* eth_out */

    bnez    s1, .Lfe_dmac
    /* Resolve dst_mac: broadcast if 0xFFFFFFFF, else ARP lookup (or GW) */
    li      t0, -1
    beq     s2, t0, .Lfe_bcast
    mv      a0, s0
    mv      a1, s2
    call    mc_net_arp_lookup
    bnez    a0, .Lfe_found
    lw      a1, NET_OFF_GW(s0)
    mv      a0, s0
    call    mc_net_arp_lookup
    bnez    a0, .Lfe_found
.Lfe_bcast:
    la      s1, .Lnip_bcast
    j       .Lfe_dmac
.Lfe_found:
    mv      s1, a0

.Lfe_dmac:
    mv      a0, s5;      mv a1, s1; li a2, 6; call _nip_memcpy
    addi    a0, s5, 6;   mv a1, s0; li a2, 6; call _nip_memcpy
    li      t0, 0x08; sb t0, 12(s5)
    sb      zero, 13(s5)

    /* IPv4 Header at eth_out + 14 */
    addi    t4, s5, 14
    li      t0, 0x45; sb t0, 0(t4)
    sb      zero, 1(t4)
    addi    t0, s4, IP_HDR_LEN
    srli    t1, t0, 8; sb t1, 2(t4); sb t0, 3(t4)
    lhu     t0, NET_OFF_IP_ID(s0)
    addi    t0, t0, 1
    sh      t0, NET_OFF_IP_ID(s0)
    srli    t1, t0, 8; sb t1, 4(t4); sb t0, 5(t4)
    sb      zero, 6(t4); sb zero, 7(t4)
    li      t0, 64; sb t0, 8(t4)
    sb      s3, 9(t4)
    sb      zero, 10(t4); sb zero, 11(t4)

    addi    a0, t4, 12
    lw      a1, NET_OFF_IP(s0)
    call    _nip_wr32
    addi    a0, t4, 16
    mv      a1, s2
    call    _nip_wr32

    /* IPv4 Header Checksum */
    addi    a0, s5, 14
    li      a1, IP_HDR_LEN
    call    mc_ip_checksum
    addi    t4, s5, 14
    srli    t1, a0, 8; sb t1, 10(t4); sb a0, 11(t4)

    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
    .size _nip_fill_eth_ip, .-_nip_fill_eth_ip

/* ============================================================================
 * u32 mc_net_build_udp(net, dst_mac, dst_ip, sport, dport, pay, plen, eth_out)
 * ============================================================================ */
    .section .text.mc_net_build_udp, "ax", @progbits
    .globl mc_net_build_udp
    .type mc_net_build_udp, @function
mc_net_build_udp:
    /* a0..a7 = all 8 args in registers on RV32! */
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    mv      s0, a0                          /* net */
    mv      s1, a2                          /* dst_ip */
    mv      s2, a3                          /* sport */
    mv      s3, a4                          /* dport */
    mv      s4, a5                          /* pay */
    mv      s5, a6                          /* plen */
    mv      s6, a7                          /* eth_out */

    /* Fill Eth + IP */
    mv      a0, s0
    /* a1 already dst_mac */
    mv      a2, s1
    li      a3, IP_PROTO_UDP
    addi    a4, s5, UDP_HDR_LEN
    mv      a5, s6
    call    _nip_fill_eth_ip

    /* UDP header at eth_out + 34 */
    addi    t4, s6, 34
    srli    t0, s2, 8; sb t0, 0(t4); sb s2, 1(t4)
    srli    t0, s3, 8; sb t0, 2(t4); sb s3, 3(t4)
    addi    t1, s5, UDP_HDR_LEN
    srli    t0, t1, 8; sb t0, 4(t4); sb t1, 5(t4)
    sb      zero, 6(t4); sb zero, 7(t4)     /* checksum = 0 (optional in IPv4 UDP) */

    addi    a0, s6, 42
    mv      a1, s4
    mv      a2, s5
    call    _nip_memcpy

    /* Compute real IPv4 UDP checksum via mc_ip_l4_checksum (0 -> 0xFFFF per RFC 768) */
    lw      a0, NET_OFF_IP(s0)
    mv      a1, s1
    li      a2, IP_PROTO_UDP
    addi    a3, s6, 34
    addi    a4, s5, UDP_HDR_LEN
    call    mc_ip_l4_checksum
    bnez    a0, 1f
    li      a0, 0xFFFF
1:  srli    t0, a0, 8
    sb      t0, 40(s6)
    sb      a0, 41(s6)

    addi    a0, s5, 42
    lw      s6, 16(sp)
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
    .size mc_net_build_udp, .-mc_net_build_udp

/* ============================================================================
 * u32 mc_net_build_dhcp(NetState *net, u32 msg_type, u8 *eth_out)
 *   Builds DHCPv4 DISCOVER (1) or REQUEST (3) client packet.
 * ============================================================================ */
    .section .text.mc_net_build_dhcp, "ax", @progbits
    .globl mc_net_build_dhcp
    .type mc_net_build_dhcp, @function
mc_net_build_dhcp:
    /* sp+0..299: dhcp payload (300B RFC 1542 min) */
    addi    sp, sp, -320
    sw      ra, 316(sp)
    sw      s0, 312(sp)
    sw      s1, 308(sp)
    sw      s2, 304(sp)
    mv      s0, a0                          /* net */
    mv      s1, a1                          /* msg_type */
    mv      s2, a2                          /* eth_out */

    mv      a0, sp
    li      a1, 300
    call    _nip_memzero

    li      t0, 1; sb t0, 0(sp)             /* BOOTREQUEST */
    sb      t0, 1(sp)                       /* HTYPE = Ethernet */
    li      t0, 6; sb t0, 2(sp)             /* HLEN = 6 */
    addi    a0, sp, 4; lw a1, NET_OFF_DHCP_XID(s0); call _nip_wr32
    li      t0, 0x80; sb t0, 10(sp)         /* flags = broadcast */
    addi    a0, sp, 28; mv a1, s0; li a2, 6; call _nip_memcpy

    /* Magic cookie at +236 */
    addi    a0, sp, 236; la a1, .Lnip_dhcp_magic; li a2, 4; call _nip_memcpy
    /* Opt 53: DHCP Message Type */
    li      t0, 53; sb t0, 240(sp)
    li      t0, 1;  sb t0, 241(sp)
    sb      s1, 242(sp)
    addi    t4, sp, 243

    li      t0, DHCP_MSG_REQUEST
    bne     s1, t0, .Lbd_prl
    /* Opt 50: Requested IP */
    li      t0, 50; sb t0, 0(t4)
    li      t0, 4;  sb t0, 1(t4)
    addi    a0, t4, 2; lw a1, NET_OFF_DHCP_OFFER(s0); call _nip_wr32
    addi    t4, t4, 6
    /* Opt 54: Server Identifier */
    li      t0, 54; sb t0, 0(t4)
    li      t0, 4;  sb t0, 1(t4)
    addi    a0, t4, 2; lw a1, NET_OFF_DHCP_SRV(s0); call _nip_wr32
    addi    t4, t4, 6

.Lbd_prl:
    /* Opt 55: Parameter Request List (1=Mask, 3=Router, 6=DNS) + Opt 255 End */
    li      t0, 55;  sb t0, 0(t4)
    li      t0, 3;   sb t0, 1(t4)
    li      t0, 1;   sb t0, 2(t4)
    li      t0, 3;   sb t0, 3(t4)
    li      t0, 6;   sb t0, 4(t4)
    li      t0, 255; sb t0, 5(t4)

    mv      a0, s0
    la      a1, .Lnip_bcast
    li      a2, -1                          /* 255.255.255.255 */
    li      a3, UDP_PORT_DHCP_CLI
    li      a4, UDP_PORT_DHCP_SRV
    mv      a5, sp
    li      a6, 300
    mv      a7, s2
    call    mc_net_build_udp

    lw      s2, 304(sp)
    lw      s1, 308(sp)
    lw      s0, 312(sp)
    lw      ra, 316(sp)
    addi    sp, sp, 320
    ret
    .size mc_net_build_dhcp, .-mc_net_build_dhcp

/* ============================================================================
 * u32 mc_net_build_dns(NetState *net, const u8 *host, u32 host_len, u8 *eth_out)
 * ============================================================================ */
    .section .text.mc_net_build_dns, "ax", @progbits
    .globl mc_net_build_dns
    .type mc_net_build_dns, @function
mc_net_build_dns:
    addi    sp, sp, -160
    sw      ra, 156(sp)
    sw      s0, 152(sp)
    sw      s1, 148(sp)
    sw      s2, 144(sp)
    sw      s3, 140(sp)
    mv      s0, a0                          /* net */
    mv      s1, a1                          /* host */
    mv      s2, a2                          /* host_len */
    mv      s3, a3                          /* eth_out */

    mv      a0, sp; li a1, 128; call _nip_memzero
    lhu     t0, NET_OFF_DNS_XID(s0)
    addi    t0, t0, 1
    sh      t0, NET_OFF_DNS_XID(s0)
    srli    t1, t0, 8; sb t1, 0(sp); sb t0, 1(sp)
    li      t0, 0x01; sb t0, 2(sp)          /* RD=1 */
    sb      t0, 5(sp)                       /* QDCOUNT=1 */

    /* Encode QNAME labels at sp+12 */
    addi    t0, sp, 12                      /* len_byte ptr */
    addi    t1, sp, 13                      /* write ptr */
    li      t2, 0                           /* label len */
    li      t3, 0                           /* idx */
.Ldn_enc:
    bgeu    t3, s2, .Ldn_end
    add     t4, s1, t3
    lbu     t5, 0(t4)
    li      t6, '.'
    beq     t5, t6, .Ldn_dot
    sb      t5, 0(t1)
    addi    t1, t1, 1
    addi    t2, t2, 1
    addi    t3, t3, 1
    j       .Ldn_enc
.Ldn_dot:
    sb      t2, 0(t0)
    mv      t0, t1
    addi    t1, t1, 1
    li      t2, 0
    addi    t3, t3, 1
    j       .Ldn_enc
.Ldn_end:
    sb      t2, 0(t0)
    sb      zero, 0(t1)                     /* root NUL */
    sb      zero, 1(t1); li t0, 1; sb t0, 2(t1) /* QTYPE=A */
    sb      zero, 3(t1); sb t0, 4(t1)       /* QCLASS=IN */
    addi    t1, t1, 5
    sub     a6, t1, sp                      /* dns_len */

    li      t0, 1
    sb      t0, NET_OFF_DNS_STATUS(s0)

    mv      a0, s0
    li      a1, 0                           /* ARP resolve */
    lw      a2, NET_OFF_DNS(s0)
    li      a3, 53001
    li      a4, UDP_PORT_DNS
    mv      a5, sp
    mv      a7, s3
    call    mc_net_build_udp

    lw      s3, 140(sp)
    lw      s2, 144(sp)
    lw      s1, 148(sp)
    lw      s0, 152(sp)
    lw      ra, 156(sp)
    addi    sp, sp, 160
    ret
    .size mc_net_build_dns, .-mc_net_build_dns

/* ============================================================================
 * u32 mc_net_build_sntp(NetState *net, u32 server_ip_nbo, u8 *eth_out)
 * ============================================================================ */
    .section .text.mc_net_build_sntp, "ax", @progbits
    .globl mc_net_build_sntp
    .type mc_net_build_sntp, @function
mc_net_build_sntp:
    addi    sp, sp, -80
    sw      ra, 76(sp)
    sw      s0, 72(sp)
    sw      s1, 68(sp)
    sw      s2, 64(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2

    mv      a0, sp; li a1, 48; call _nip_memzero
    li      t0, 0x23; sb t0, 0(sp)          /* LI=0, VN=4, Mode=3 (Client) */

    mv      a0, s0
    li      a1, 0
    mv      a2, s1
    li      a3, 12301
    li      a4, UDP_PORT_SNTP
    mv      a5, sp
    li      a6, 48
    mv      a7, s2
    call    mc_net_build_udp

    lw      s2, 64(sp)
    lw      s1, 68(sp)
    lw      s0, 72(sp)
    lw      ra, 76(sp)
    addi    sp, sp, 80
    ret
    .size mc_net_build_sntp, .-mc_net_build_sntp

/* ============================================================================
 * i32 mc_net_rx_eth(net, eth, len, now_ms, tx_out, tx_len,
 *                   app_out, app_len, app_sock)
 *   Returns: 0=none/handled, 1=tcp_app_rx, 2=tcp_closed, 3=dhcp/dns/sntp_event
 * ============================================================================ */
    .section .text.mc_net_rx_eth, "ax", @progbits
    .globl mc_net_rx_eth
    .type mc_net_rx_eth, @function
mc_net_rx_eth:
    /* RV32 args: a0..a7 = first 8, 9th arg (app_sock) at 0(sp) on entry! */
    /* sp_local: +0..279=dhcp_rsp_buf, +280=app_sock_ptr */
    addi    sp, sp, -336
    sw      ra, 332(sp)
    sw      s0, 328(sp)
    sw      s1, 324(sp)
    sw      s2, 320(sp)
    sw      s3, 316(sp)
    sw      s4, 312(sp)
    sw      s5, 308(sp)
    sw      s6, 304(sp)
    sw      s7, 300(sp)

    lw      t0, 336(sp)                     /* 9th arg: app_sock_out */
    sw      t0, 280(sp)

    mv      s0, a0                          /* net */
    mv      s1, a1                          /* eth */
    mv      s2, a2                          /* len */
    mv      s3, a3                          /* now_ms */
    mv      s4, a4                          /* tx_out */
    mv      s5, a5                          /* tx_len_out */
    mv      s6, a6                          /* app_out */
    mv      s7, a7                          /* app_len_out */

    sw      zero, 0(s5)
    sw      zero, 0(s7)

    li      t0, ETH_HDR_LEN
    bltu    s2, t0, .Lnr_none

    addi    a0, s1, 12
    call    _nip_rd16be
    li      t0, ETHERTYPE_ARP
    beq     a0, t0, .Lnr_arp
    li      t0, ETHERTYPE_IPV4
    beq     a0, t0, .Lnr_ipv4
    j       .Lnr_none

    /* ---- ARP ---- */
.Lnr_arp:
    li      t0, ETH_HDR_LEN + ARP_PKT_LEN
    bltu    s2, t0, .Lnr_none
    /* Learn sender IP -> sender MAC (eth+28, eth+22) */
    addi    a0, s1, 28
    call    _nip_rd32
    mv      a1, a0
    mv      a0, s0
    addi    a2, s1, 22
    call    mc_net_arp_update

    /* If ARP Request (op==1) targeting our IP -> reply */
    addi    a0, s1, 20
    call    _nip_rd16be
    li      t0, ARP_OP_REQUEST
    bne     a0, t0, .Lnr_none
    addi    a0, s1, 38
    call    _nip_rd32
    lw      t0, NET_OFF_IP(s0)
    beqz    t0, .Lnr_none
    bne     a0, t0, .Lnr_none

    /* Build 42-byte ARP Reply into tx_out */
    mv      a0, s4;      addi a1, s1, 6; li a2, 6; call _nip_memcpy
    addi    a0, s4, 6;   mv   a1, s0;    li a2, 6; call _nip_memcpy
    li      t0, 0x08; sb t0, 12(s4); li t0, 0x06; sb t0, 13(s4)
    addi    a0, s4, 14;  addi a1, s1, 14; li a2, 6; call _nip_memcpy /* htype/ptype/lens */
    sb      zero, 20(s4); li t0, ARP_OP_REPLY; sb t0, 21(s4)
    addi    a0, s4, 22;  mv   a1, s0;    li a2, 6; call _nip_memcpy
    addi    a0, s4, 28;  lw   a1, NET_OFF_IP(s0); call _nip_wr32
    addi    a0, s4, 32;  addi a1, s1, 22; li a2, 6; call _nip_memcpy
    addi    a0, s4, 38;  addi a1, s1, 28; li a2, 4; call _nip_memcpy
    li      t0, 42
    sw      t0, 0(s5)
    j       .Lnr_none

    /* ---- IPv4 ---- */
.Lnr_ipv4:
    li      t0, ETH_HDR_LEN + IP_HDR_LEN
    bltu    s2, t0, .Lnr_none
    /* Only learn ARP from gateway, DNS, or unicast-to-us (don't let LAN broadcasts evict GW!) */
    addi    a0, s1, 26
    call    _nip_rd32
    beqz    a0, .Lnr_ip_proto
    mv      t5, a0
    lw      t0, NET_OFF_GW(s0);  beq t5, t0, .Lnr_lrn
    lw      t0, NET_OFF_DNS(s0); beq t5, t0, .Lnr_lrn
    lbu     t1, 30(s1)
    lbu     t2, 31(s1); slli t2, t2, 8;  or t1, t1, t2
    lbu     t2, 32(s1); slli t2, t2, 16; or t1, t1, t2
    lbu     t2, 33(s1); slli t2, t2, 24; or t1, t1, t2
    lw      t0, NET_OFF_IP(s0);  beqz t0, .Lnr_ip_proto
    bne     t1, t0, .Lnr_ip_proto
.Lnr_lrn:
    mv      a0, s0
    mv      a1, t5
    addi    a2, s1, 6
    call    mc_net_arp_update

.Lnr_ip_proto:
    lbu     t0, 23(s1)                      /* IP protocol */
    li      t1, IP_PROTO_ICMP
    beq     t0, t1, .Lnr_icmp
    li      t1, IP_PROTO_UDP
    beq     t0, t1, .Lnr_udp
    li      t1, IP_PROTO_TCP
    beq     t0, t1, .Lnr_tcp
    j       .Lnr_none

    /* ---- ICMP Echo Request -> Reply ---- */
.Lnr_icmp:
    li      t0, 42
    bltu    s2, t0, .Lnr_none
    lbu     t0, 34(s1)                      /* type */
    li      t1, ICMP_ECHO_REQUEST
    bne     t0, t1, .Lnr_none
    /* Check dst IP matches ours */
    addi    a0, s1, 30
    call    _nip_rd32
    lw      t0, NET_OFF_IP(s0)
    bne     a0, t0, .Lnr_none

    /* Copy whole frame, swap MACs/IPs, set type=0, recompute IP & ICMP checksums */
    mv      a0, s4; mv a1, s1; mv a2, s2; call _nip_memcpy
    mv      a0, s4;      addi a1, s1, 6; li a2, 6; call _nip_memcpy
    addi    a0, s4, 6;   mv   a1, s0;    li a2, 6; call _nip_memcpy
    addi    a0, s4, 26;  addi a1, s1, 30; li a2, 4; call _nip_memcpy
    addi    a0, s4, 30;  addi a1, s1, 26; li a2, 4; call _nip_memcpy
    sb      zero, 24(s4); sb zero, 25(s4)
    addi    a0, s4, 14; li a1, 20; call mc_ip_checksum
    srli    t0, a0, 8; sb t0, 24(s4); sb a0, 25(s4)
    sb      zero, 34(s4)                    /* ICMP_ECHO_REPLY */
    sb      zero, 36(s4); sb zero, 37(s4)
    addi    a0, s4, 34; addi a1, s2, -34; call mc_ip_checksum
    srli    t0, a0, 8; sb t0, 36(s4); sb a0, 37(s4)
    sw      s2, 0(s5)
    j       .Lnr_none

    /* ---- UDP Dispatch (DHCP Client / AP Server / DNS / SNTP) ---- */
.Lnr_udp:
    li      t0, 42
    bltu    s2, t0, .Lnr_none
    addi    a0, s1, 34; call _nip_rd16be; mv t4, a0 /* sport */
    addi    a0, s1, 36; call _nip_rd16be; mv t5, a0 /* dport */

    li      t0, UDP_PORT_DHCP_CLI
    beq     t5, t0, .Lnr_dhcp_cli
    li      t0, UDP_PORT_DHCP_SRV
    beq     t5, t0, .Lnr_dhcp_srv
    li      t0, UDP_PORT_DNS
    beq     t4, t0, .Lnr_dns_rx
    li      t0, UDP_PORT_SNTP
    beq     t4, t0, .Lnr_sntp_rx
    j       .Lnr_none

    /* --- STA DHCP Client RX (OFFER / ACK) --- */
.Lnr_dhcp_cli:
    li      t0, 42 + 244
    bltu    s2, t0, .Lnr_none
    addi    a0, s1, 42 + 4
    call    _nip_rd32
    lw      t0, NET_OFF_DHCP_XID(s0)
    bne     a0, t0, .Lnr_none

    /* Scan DHCP options starting at eth + 42 + 240 = eth + 282 */
    addi    t0, s1, 282
    add     t6, s1, s2                      /* end */
    li      t5, 0                           /* dhcp_msg_type */
.Ldc_opt:
    bgeu    t0, t6, .Ldc_done
    lbu     t1, 0(t0)                       /* opt code */
    li      t2, 255; beq t1, t2, .Ldc_done
    beqz    t1, .Ldc_pad
    addi    t2, t0, 2
    bgtu    t2, t6, .Ldc_done
    lbu     t3, 1(t0)                       /* opt len */
    li      t2, 53; bne t1, t2, .Ldc_o1
    lbu     t5, 2(t0); j .Ldc_nx
.Ldc_o1:
    li      t2, 1;  bne t1, t2, .Ldc_o3
    addi    a0, t0, 2; call _nip_rd32; sw a0, NET_OFF_MASK(s0); j .Ldc_nx
.Ldc_o3:
    li      t2, 3;  bne t1, t2, .Ldc_o6
    addi    a0, t0, 2; call _nip_rd32; sw a0, NET_OFF_GW(s0); j .Ldc_nx
.Ldc_o6:
    li      t2, 6;  bne t1, t2, .Ldc_o54
    addi    a0, t0, 2; call _nip_rd32; sw a0, NET_OFF_DNS(s0); j .Ldc_nx
.Ldc_o54:
    li      t2, 54; bne t1, t2, .Ldc_nx
    addi    a0, t0, 2; call _nip_rd32; sw a0, NET_OFF_DHCP_SRV(s0)
.Ldc_nx:
    addi    t0, t0, 2
    add     t0, t0, t3
    j       .Ldc_opt
.Ldc_pad:
    addi    t0, t0, 1
    j       .Ldc_opt

.Ldc_done:
    li      t0, DHCP_MSG_OFFER
    beq     t5, t0, .Ldc_offer
    li      t0, DHCP_MSG_ACK
    bne     t5, t0, .Lnr_none
    /* ACK: install yiaddr (eth + 42 + 16 = eth + 58) */
    addi    a0, s1, 58; call _nip_rd32
    sw      a0, NET_OFF_IP(s0)
    li      t0, DHCP_ST_BOUND
    sb      t0, NET_OFF_DHCP_STATE(s0)
    li      a0, 3
    j       .Lnr_ret

.Ldc_offer:
    addi    a0, s1, 58; call _nip_rd32
    sw      a0, NET_OFF_DHCP_OFFER(s0)
    li      t0, DHCP_ST_REQUEST
    sb      t0, NET_OFF_DHCP_STATE(s0)
    mv      a0, s0
    li      a1, DHCP_MSG_REQUEST
    mv      a2, s4
    call    mc_net_build_dhcp
    sw      a0, 0(s5)
    li      a0, 3
    j       .Lnr_ret

    /* --- AP DHCP Server RX (DISCOVER -> OFFER, REQUEST -> ACK) --- */
.Lnr_dhcp_srv:
    lbu     t0, NET_OFF_IS_AP(s0)
    beqz    t0, .Lnr_none
    li      t0, 42 + 244
    bltu    s2, t0, .Lnr_none
    /* Find opt 53 in eth+282.. */
    addi    t0, s1, 282
    add     t6, s1, s2
    li      t5, 0
.Lds_opt:
    bgeu    t0, t6, .Lds_chk
    lbu     t1, 0(t0)
    li      t2, 255; beq t1, t2, .Lds_chk
    beqz    t1, .Lds_pad
    lbu     t3, 1(t0)
    li      t2, 53; bne t1, t2, .Lds_nx
    lbu     t5, 2(t0); j .Lds_chk
.Lds_nx:
    addi    t0, t0, 2; add t0, t0, t3; j .Lds_opt
.Lds_pad:
    addi    t0, t0, 1; j .Lds_opt

.Lds_chk:
    li      t0, DHCP_MSG_DISCOVER
    beq     t5, t0, .Lds_reply_offer
    li      t0, DHCP_MSG_REQUEST
    bne     t5, t0, .Lnr_none
    li      t5, DHCP_MSG_ACK
    j       .Lds_build
.Lds_reply_offer:
    li      t5, DHCP_MSG_OFFER
.Lds_build:
    /* Build 276B DHCP OFFER/ACK at sp+0 */
    mv      a0, sp; li a1, 276; call _nip_memzero
    li      t0, 2; sb t0, 0(sp)             /* BOOTREPLY */
    li      t0, 1; sb t0, 1(sp)
    li      t0, 6; sb t0, 2(sp)
    /* Copy XID (4B @ 42+4=46) and CHADDR (6B @ 42+28=70) */
    addi    a0, sp, 4;  addi a1, s1, 46; li a2, 4; call _nip_memcpy
    addi    a0, sp, 28; addi a1, s1, 70; li a2, 6; call _nip_memcpy
    /* yiaddr = 192.168.4.<AP_NEXT_HOST> */
    lbu     t0, NET_OFF_AP_NEXT_HOST(s0)
    slli    t0, t0, 24
    li      t1, 0x0004A8C0
    or      a1, t0, t1                      /* 192.168.4.N */
    addi    a0, sp, 16; call _nip_wr32
    /* siaddr = 192.168.4.1 */
    addi    a0, sp, 20; lw a1, NET_OFF_IP(s0); call _nip_wr32
    /* Magic cookie */
    addi    a0, sp, 236; la a1, .Lnip_dhcp_magic; li a2, 4; call _nip_memcpy
    /* Opt 53: OFFER/ACK */
    li      t0, 53; sb t0, 240(sp); li t0, 1; sb t0, 241(sp); sb t5, 242(sp)
    /* Opt 54: Server ID = 192.168.4.1 */
    li      t0, 54; sb t0, 243(sp); li t0, 4; sb t0, 244(sp)
    addi    a0, sp, 245; lw a1, NET_OFF_IP(s0); call _nip_wr32
    /* Opt 51: Lease Time = 3600s (0x00000E10 BE) */
    li      t0, 51; sb t0, 249(sp); li t0, 4; sb t0, 250(sp)
    li      t0, 0x0E; sb t0, 253(sp); li t0, 0x10; sb t0, 254(sp)
    /* Opt 1: Subnet Mask = 255.255.255.0 */
    li      t0, 1; sb t0, 255(sp); li t0, 4; sb t0, 256(sp)
    addi    a0, sp, 257; lw a1, NET_OFF_MASK(s0); call _nip_wr32
    /* Opt 3: Router = 192.168.4.1 */
    li      t0, 3; sb t0, 261(sp); li t0, 4; sb t0, 262(sp)
    addi    a0, sp, 263; lw a1, NET_OFF_IP(s0); call _nip_wr32
    /* Opt 6: DNS = 192.168.4.1 */
    li      t0, 6; sb t0, 267(sp); li t0, 4; sb t0, 268(sp)
    addi    a0, sp, 269; lw a1, NET_OFF_IP(s0); call _nip_wr32
    li      t0, 255; sb t0, 273(sp)

    mv      a0, s0
    la      a1, .Lnip_bcast
    li      a2, -1
    li      a3, UDP_PORT_DHCP_SRV
    li      a4, UDP_PORT_DHCP_CLI
    mv      a5, sp
    li      a6, 276
    mv      a7, s4
    call    mc_net_build_udp
    sw      a0, 0(s5)
    li      a0, 3
    j       .Lnr_ret

    /* --- DNS Reply RX --- */
.Lnr_dns_rx:
    li      t0, 42 + 12 + 16
    bltu    s2, t0, .Lnr_none
    /* Check XID match */
    addi    a0, s1, 42; call _nip_rd16be
    lhu     t0, NET_OFF_DNS_XID(s0)
    bne     a0, t0, .Lnr_none
    /* Check ANCOUNT >= 1 at +48..49 */
    addi    a0, s1, 48; call _nip_rd16be
    beqz    a0, .Lnr_none
    /* Skip QNAME starting at eth+54 until 0x00, then +5 (NUL+QTYPE+QCLASS) */
    addi    t0, s1, 54
    add     t6, s1, s2
.Ldnr_q:
    bgeu    t0, t6, .Lnr_none
    lbu     t1, 0(t0)
    beqz    t1, .Ldnr_ans
    addi    t0, t0, 1
    add     t0, t0, t1
    j       .Ldnr_q
.Ldnr_ans:
    addi    t0, t0, 5                       /* start of Answer RR */
.Ldnr_rr:
    addi    t1, t0, 12
    bgtu    t1, t6, .Lnr_none
    /* Skip NAME (compression ptr 0xC0xx -> +2, else label chain) */
    lbu     t1, 0(t0)
    andi    t2, t1, 0xC0
    li      t3, 0xC0
    beq     t2, t3, .Ldnr_ptr
    j       .Lnr_none
.Ldnr_ptr:
    addi    t0, t0, 2                       /* TYPE(2), CLASS(2), TTL(4), RDLEN(2), RDATA */
    addi    t1, t0, 10
    bgtu    t1, t6, .Lnr_none
    lbu     t2, 0(t0); slli t2, t2, 8; lbu t3, 1(t0); or t2, t2, t3 /* TYPE */
    lbu     t4, 8(t0); slli t4, t4, 8; lbu t5, 9(t0); or t4, t4, t5 /* RDLEN */
    li      t1, 1
    bne     t2, t1, .Ldnr_skip
    li      t1, 4
    bne     t4, t1, .Ldnr_skip
    addi    a0, t0, 10; call _nip_rd32
    sw      a0, NET_OFF_DNS_RESULT(s0)
    li      t0, 2
    sb      t0, NET_OFF_DNS_STATUS(s0)
    li      a0, 3
    j       .Lnr_ret
.Ldnr_skip:
    addi    t0, t0, 10
    add     t0, t0, t4
    j       .Ldnr_rr

    /* --- SNTP Reply RX --- */
.Lnr_sntp_rx:
    li      t0, 42 + 48
    bltu    s2, t0, .Lnr_none
    /* Transmit Timestamp seconds BE at eth + 42 + 40 = eth + 82 */
    lbu     t0, 82(s1); slli t0, t0, 24
    lbu     t1, 83(s1); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 84(s1); slli t1, t1, 8;  or t0, t0, t1
    lbu     t1, 85(s1); or t0, t0, t1
    li      t1, SNTP_EPOCH_OFFSET
    sub     t0, t0, t1
    sw      t0, NET_OFF_SNTP_EPOCH(s0)
    li      t0, 1
    sb      t0, NET_OFF_SNTP_STATUS(s0)
    li      a0, 3
    j       .Lnr_ret

    /* ---- TCP Dispatch -> mc_tcp_rx_ip ---- */
.Lnr_tcp:
    la      t0, mc_tcp_rx_ip
    beqz    t0, .Lnr_none
    mv      a0, s0
    mv      a1, s1
    mv      a2, s2
    mv      a3, s3
    mv      a4, s4
    mv      a5, s5
    mv      a6, s6
    mv      a7, s7
    lw      t1, 280(sp)                     /* 9th arg: app_sock_out */
    addi    sp, sp, -16
    sw      t1, 0(sp)
    call    mc_tcp_rx_ip
    addi    sp, sp, 16
    j       .Lnr_ret

.Lnr_none:
    li      a0, 0
.Lnr_ret:
    lw      s7, 300(sp)
    lw      s6, 304(sp)
    lw      s5, 308(sp)
    lw      s4, 312(sp)
    lw      s3, 316(sp)
    lw      s2, 320(sp)
    lw      s1, 324(sp)
    lw      s0, 328(sp)
    lw      ra, 332(sp)
    addi    sp, sp, 336
    ret
    .size mc_net_rx_eth, .-mc_net_rx_eth
