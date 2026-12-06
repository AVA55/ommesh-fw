/* ============================================================================
 * MeshCore Pure Assembly (ARM Thumb-2 Cortex-M4, AAPCS)
 * Minimal IPv4 / ARP / ICMP / UDP / DHCP (Client + AP Server) / DNS / SNTP
 * ============================================================================ */
    .syntax unified
    .thumb
#include "wifi_consts.inc"

    .weak mc_tcp_rx_ip

    .section .rodata.net_ip, "a", %progbits
    .balign 4
.Lnip_bcast:
    .byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
.Lnip_dhcp_magic:
    .byte 0x63, 0x82, 0x53, 0x63

    .section .text._nip_util, "ax", %progbits
    .thumb_func
    .type _nip_memcpy, %function
_nip_memcpy:
    cbz     r2, .Lnmc_d
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    b       _nip_memcpy
.Lnmc_d:
    bx      lr

    .thumb_func
    .type _nip_memzero, %function
_nip_memzero:
    movs    r2, #0
.Lnmz_l:
    cbz     r1, .Lnmz_d
    strb    r2, [r0], #1
    subs    r1, r1, #1
    b       .Lnmz_l
.Lnmz_d:
    bx      lr

    .thumb_func
    .type _nip_rd32, %function
_nip_rd32:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    ldrb    r12, [r0, #3]
    orr     r0, r1, r2, lsl #8
    orr     r0, r0, r3, lsl #16
    orr     r0, r0, r12, lsl #24
    bx      lr

    .thumb_func
    .type _nip_wr32, %function
_nip_wr32:
    strb    r1, [r0, #0]
    lsrs    r2, r1, #8;  strb r2, [r0, #1]
    lsrs    r2, r1, #16; strb r2, [r0, #2]
    lsrs    r2, r1, #24; strb r2, [r0, #3]
    bx      lr

    .thumb_func
    .type _nip_rd16be, %function
_nip_rd16be:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    orr     r0, r2, r1, lsl #8
    bx      lr

/* ============================================================================
 * u32 mc_ip_checksum(const u8 *buf, u32 len)
 * ============================================================================ */
    .section .text.mc_ip_checksum, "ax", %progbits
    .global mc_ip_checksum
    .thumb_func
    .type mc_ip_checksum, %function
mc_ip_checksum:
    movs    r2, #0
.Lcs_l:
    cmp     r1, #2
    blo     .Lcs_odd
    ldrb    r3, [r0], #1
    ldrb    r12, [r0], #1
    add     r2, r2, r12
    add     r2, r2, r3, lsl #8
    subs    r1, r1, #2
    b       .Lcs_l
.Lcs_odd:
    cbz     r1, .Lcs_f
    ldrb    r3, [r0]
    add     r2, r2, r3, lsl #8
.Lcs_f:
    lsrs    r3, r2, #16
    cbz     r3, .Lcs_d
    uxth    r2, r2
    adds    r2, r2, r3
    b       .Lcs_f
.Lcs_d:
    mvn     r0, r2
    uxth    r0, r0
    bx      lr
    .size mc_ip_checksum, .-mc_ip_checksum

/* ============================================================================
 * u32 mc_ip_l4_checksum(src_ip_nbo, dst_ip_nbo, proto, seg, seg_len)
 * ============================================================================ */
    .section .text.mc_ip_l4_checksum, "ax", %progbits
    .global mc_ip_l4_checksum
    .thumb_func
    .type mc_ip_l4_checksum, %function
mc_ip_l4_checksum:
    push    {r4-r5, lr}                     /* 12B -> seg_len at sp+12 */
    ldr     r4, [sp, #12]                   /* seg_len */
    rev     r0, r0                          /* now big-endian u32 */
    rev     r1, r1
    lsrs    r5, r0, #16
    uxth    r0, r0
    adds    r5, r5, r0
    add     r5, r5, r1, lsr #16
    uxth    r1, r1
    adds    r5, r5, r1
    adds    r5, r5, r2                      /* proto */
    adds    r5, r5, r4                      /* seg_len */
.Ll4_l:
    cmp     r4, #2
    blo     .Ll4_odd
    ldrb    r0, [r3], #1
    ldrb    r1, [r3], #1
    add     r5, r5, r1
    add     r5, r5, r0, lsl #8
    subs    r4, r4, #2
    b       .Ll4_l
.Ll4_odd:
    cbz     r4, .Ll4_f
    ldrb    r0, [r3]
    add     r5, r5, r0, lsl #8
.Ll4_f:
    lsrs    r0, r5, #16
    cbz     r0, .Ll4_d
    uxth    r5, r5
    adds    r5, r5, r0
    b       .Ll4_f
.Ll4_d:
    mvn     r0, r5
    uxth    r0, r0
    pop     {r4-r5, pc}
    .size mc_ip_l4_checksum, .-mc_ip_l4_checksum

/* ============================================================================
 * void mc_net_init(NetState *net, const u8 *mac6, u32 is_ap)
 * ============================================================================ */
    .section .text.mc_net_init, "ax", %progbits
    .global mc_net_init
    .thumb_func
    .type mc_net_init, %function
mc_net_init:
    push    {r4-r6, lr}
    mov     r4, r0; mov r5, r1; mov r6, r2
    mov     r1, #NET_STATE_SIZE
    bl      _nip_memzero

    mov     r0, r4; mov r1, r5; movs r2, #6; bl _nip_memcpy
    strb    r6, [r4, #NET_OFF_IS_AP]

    add     r0, r5, #2; bl _nip_rd32
    ldr     r1, =0x4D430001
    eor     r0, r0, r1
    str     r0, [r4, #NET_OFF_DHCP_XID]

    cbz     r6, .Lni_sta
    ldr     r0, =0x0104A8C0
    str     r0, [r4, #NET_OFF_IP]
    str     r0, [r4, #NET_OFF_GW]
    str     r0, [r4, #NET_OFF_DNS]
    ldr     r0, =0x00FFFFFF
    str     r0, [r4, #NET_OFF_MASK]
    movs    r0, #2; strb r0, [r4, #NET_OFF_AP_NEXT_HOST]
    movs    r0, #DHCP_ST_BOUND; strb r0, [r4, #NET_OFF_DHCP_STATE]
    pop     {r4-r6, pc}
.Lni_sta:
    movs    r0, #DHCP_ST_DISCOVER; strb r0, [r4, #NET_OFF_DHCP_STATE]
    pop     {r4-r6, pc}
    .size mc_net_init, .-mc_net_init

/* ============================================================================
 * ARP cache update / lookup
 * ============================================================================ */
    .section .text.mc_net_arp, "ax", %progbits
    .global mc_net_arp_update
    .thumb_func
    .type mc_net_arp_update, %function
mc_net_arp_update:
    push    {r4-r7, lr}
    /* Always pin default gateway (NET_OFF_GW) in slot 0 so LAN broadcasts never evict it */
    ldr     r3, [r0, #NET_OFF_GW]
    cbz     r3, .Lau_scan_init
    cmp     r1, r3
    bne     .Lau_scan_init
    add     r4, r0, #NET_OFF_ARP_TBL
    b       .Lau_hit
.Lau_scan_init:
    add     r4, r0, #NET_OFF_ARP_TBL
    movs    r5, #0
    mov     r6, #-1
.Lau_s:
    cmp     r5, #ARP_TBL_MAX
    bhs     .Lau_ins
    ldrb    r3, [r4, #ARP_ENT_VALID]
    cbz     r3, .Lau_free
    ldr     r7, [r4, #ARP_ENT_IP]
    cmp     r7, r1
    beq     .Lau_hit
    b       .Lau_nx
.Lau_free:
    cmp     r6, #0
    bge     .Lau_nx
    mov     r6, r5
.Lau_nx:
    adds    r4, r4, #ARP_ENT_SIZE
    adds    r5, r5, #1
    b       .Lau_s
.Lau_ins:
    cmp     r6, #0
    bge     .Lau_use
    /* Never evict slot 0 if it holds the default gateway (NET_OFF_GW)! */
    ldr     r3, [r0, #NET_OFF_GW]
    add     r4, r0, #NET_OFF_ARP_TBL
    ldr     r7, [r4, #ARP_ENT_IP]
    movs    r6, #0
    cmp     r3, r7
    it      eq
    moveq   r6, #3
.Lau_use:
    movs    r3, #ARP_ENT_SIZE
    mul     r6, r6, r3
    add     r4, r0, #NET_OFF_ARP_TBL
    add     r4, r4, r6
.Lau_hit:
    str     r1, [r4, #ARP_ENT_IP]
    movs    r3, #1; strb r3, [r4, #ARP_ENT_VALID]
    add     r0, r4, #ARP_ENT_MAC
    mov     r1, r2
    movs    r2, #6
    bl      _nip_memcpy
    pop     {r4-r7, pc}
    .size mc_net_arp_update, .-mc_net_arp_update

    .global mc_net_arp_lookup
    .thumb_func
    .type mc_net_arp_lookup, %function
mc_net_arp_lookup:
    add     r2, r0, #NET_OFF_ARP_TBL
    movs    r3, #0
.Lal_s:
    cmp     r3, #ARP_TBL_MAX
    bhs     .Lal_m
    ldrb    r12, [r2, #ARP_ENT_VALID]
    cmp     r12, #0
    beq     .Lal_nx
    ldr     r12, [r2, #ARP_ENT_IP]
    cmp     r12, r1
    bne     .Lal_nx
    add     r0, r2, #ARP_ENT_MAC
    bx      lr
.Lal_nx:
    adds    r2, r2, #ARP_ENT_SIZE
    adds    r3, r3, #1
    b       .Lal_s
.Lal_m:
    movs    r0, #0
    bx      lr
    .size mc_net_arp_lookup, .-mc_net_arp_lookup

/* ============================================================================
 * u32 mc_net_build_arp_req(net, target_ip_nbo, eth_out) -> 42
 * ============================================================================ */
    .section .text.mc_net_build_arp_req, "ax", %progbits
    .global mc_net_build_arp_req
    .thumb_func
    .type mc_net_build_arp_req, %function
mc_net_build_arp_req:
    push    {r4-r6, lr}
    mov     r4, r0; mov r5, r1; mov r6, r2
    mov     r0, r6;     ldr r1, =.Lnip_bcast; movs r2, #6; bl _nip_memcpy
    add     r0, r6, #6; mov r1, r4;           movs r2, #6; bl _nip_memcpy
    movs    r0, #0x08; strb r0, [r6, #12]; movs r0, #0x06; strb r0, [r6, #13]
    movs    r0, #0;    strb r0, [r6, #14]; movs r0, #1;    strb r0, [r6, #15]
    movs    r0, #0x08; strb r0, [r6, #16]; movs r0, #0;    strb r0, [r6, #17]
    movs    r0, #6;    strb r0, [r6, #18]; movs r0, #4;    strb r0, [r6, #19]
    movs    r0, #0;    strb r0, [r6, #20]; movs r0, #ARP_OP_REQUEST; strb r0, [r6, #21]
    add     r0, r6, #22; mov r1, r4; movs r2, #6; bl _nip_memcpy
    add     r0, r6, #28; ldr r1, [r4, #NET_OFF_IP]; bl _nip_wr32
    add     r0, r6, #32; movs r1, #6; bl _nip_memzero
    add     r0, r6, #38; mov r1, r5; bl _nip_wr32
    movs    r0, #42
    pop     {r4-r6, pc}
    .size mc_net_build_arp_req, .-mc_net_build_arp_req

/* ============================================================================
 * _nip_fill_eth_ip(net, dst_mac, dst_ip, proto, l4_len, eth_out)
 * ============================================================================ */
    .section .text._nip_fill_eth_ip, "ax", %progbits
    .global _nip_fill_eth_ip
    .thumb_func
    .type _nip_fill_eth_ip, %function
_nip_fill_eth_ip:
    push    {r4-r9, lr}                     /* 28B -> l4_len=+28, eth_out=+32 */
    ldr     r8, [sp, #28]                   /* l4_len */
    ldr     r9, [sp, #32]                   /* eth_out */
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3

    cbnz    r5, .Lfe_dm
    cmp     r6, #-1
    beq     .Lfe_bc
    mov     r0, r4; mov r1, r6; bl mc_net_arp_lookup
    cbnz    r0, .Lfe_fd
    mov     r0, r4; ldr r1, [r4, #NET_OFF_GW]; bl mc_net_arp_lookup
    cbnz    r0, .Lfe_fd
.Lfe_bc:
    ldr     r5, =.Lnip_bcast
    b       .Lfe_dm
.Lfe_fd:
    mov     r5, r0
.Lfe_dm:
    mov     r0, r9;     mov r1, r5; movs r2, #6; bl _nip_memcpy
    add     r0, r9, #6; mov r1, r4; movs r2, #6; bl _nip_memcpy
    movs    r0, #0x08; strb r0, [r9, #12]
    movs    r0, #0;    strb r0, [r9, #13]

    add     r5, r9, #14                     /* ip hdr */
    movs    r0, #0x45; strb r0, [r5, #0]
    movs    r0, #0;    strb r0, [r5, #1]
    add     r0, r8, #IP_HDR_LEN
    lsrs    r1, r0, #8; strb r1, [r5, #2]; strb r0, [r5, #3]
    ldrh    r0, [r4, #NET_OFF_IP_ID]
    adds    r0, r0, #1
    strh    r0, [r4, #NET_OFF_IP_ID]
    lsrs    r1, r0, #8; strb r1, [r5, #4]; strb r0, [r5, #5]
    movs    r0, #0; strb r0, [r5, #6]; strb r0, [r5, #7]
    movs    r0, #64; strb r0, [r5, #8]
    strb    r7, [r5, #9]
    movs    r0, #0; strb r0, [r5, #10]; strb r0, [r5, #11]

    add     r0, r5, #12; ldr r1, [r4, #NET_OFF_IP]; bl _nip_wr32
    add     r0, r5, #16; mov r1, r6;                bl _nip_wr32

    mov     r0, r5; movs r1, #IP_HDR_LEN; bl mc_ip_checksum
    lsrs    r1, r0, #8; strb r1, [r5, #10]; strb r0, [r5, #11]
    pop     {r4-r9, pc}
    .size _nip_fill_eth_ip, .-_nip_fill_eth_ip

/* ============================================================================
 * u32 mc_net_build_udp(net, dst_mac, dst_ip, sport, dport, pay, plen, eth_out)
 * ============================================================================ */
    .section .text.mc_net_build_udp, "ax", %progbits
    .global mc_net_build_udp
    .thumb_func
    .type mc_net_build_udp, %function
mc_net_build_udp:
    push    {r4-r10, lr}                    /* 32B -> dport=+32, pay=+36, plen=+40, eth_out=+44 */
    ldr     r7, [sp, #32]                   /* dport */
    ldr     r8, [sp, #36]                   /* pay */
    ldr     r9, [sp, #40]                   /* plen */
    ldr     r10, [sp, #44]                  /* eth_out */
    sub     sp, sp, #8
    mov     r4, r0; mov r5, r2; mov r6, r3

    add     r0, r9, #UDP_HDR_LEN
    str     r0, [sp, #0]
    str     r10, [sp, #4]
    mov     r0, r4
    /* r1 = dst_mac */
    mov     r2, r5
    movs    r3, #IP_PROTO_UDP
    bl      _nip_fill_eth_ip

    add     r2, r10, #34
    lsrs    r0, r6, #8; strb r0, [r2, #0]; strb r6, [r2, #1]
    lsrs    r0, r7, #8; strb r0, [r2, #2]; strb r7, [r2, #3]
    add     r1, r9, #UDP_HDR_LEN
    lsrs    r0, r1, #8; strb r0, [r2, #4]; strb r1, [r2, #5]
    movs    r0, #0; strb r0, [r2, #6]; strb r0, [r2, #7]

    add     r0, r10, #42; mov r1, r8; mov r2, r9; bl _nip_memcpy
    /* Compute real IPv4 UDP checksum via mc_ip_l4_checksum (0 -> 0xFFFF per RFC 768) */
    add     r0, r9, #UDP_HDR_LEN
    str     r0, [sp, #0]
    ldr     r0, [r4, #NET_OFF_IP]
    mov     r1, r5
    movs    r2, #IP_PROTO_UDP
    add     r3, r10, #34
    bl      mc_ip_l4_checksum
    cmp     r0, #0
    it      eq
    movweq  r0, #0xFFFF
    lsrs    r1, r0, #8
    strb    r1, [r10, #40]
    strb    r0, [r10, #41]
    add     r0, r9, #42
    add     sp, sp, #8
    pop     {r4-r10, pc}
    .size mc_net_build_udp, .-mc_net_build_udp

/* ============================================================================
 * u32 mc_net_build_dhcp(net, msg_type, eth_out)
 * ============================================================================ */
    .section .text.mc_net_build_dhcp, "ax", %progbits
    .global mc_net_build_dhcp
    .thumb_func
    .type mc_net_build_dhcp, %function
mc_net_build_dhcp:
    push    {r4-r6, lr}
    /* sp+0..15=args, +16..315=dhcp(300B RFC 1542 min) */
    sub     sp, sp, #320
    mov     r4, r0; mov r5, r1; mov r6, r2

    add     r0, sp, #16; mov r1, #300; bl _nip_memzero
    movs    r0, #1; strb r0, [sp, #16]; strb r0, [sp, #17]
    movs    r0, #6; strb r0, [sp, #18]
    add     r0, sp, #20; ldr r1, [r4, #NET_OFF_DHCP_XID]; bl _nip_wr32
    movs    r0, #0x80; strb r0, [sp, #26]
    add     r0, sp, #44; mov r1, r4; movs r2, #6; bl _nip_memcpy

    add     r0, sp, #252; ldr r1, =.Lnip_dhcp_magic; movs r2, #4; bl _nip_memcpy
    movs    r0, #53; strb r0, [sp, #256]
    movs    r0, #1;  strb r0, [sp, #257]
    strb    r5, [sp, #258]
    add     r3, sp, #259

    cmp     r5, #DHCP_MSG_REQUEST
    bne     .Lbd_prl
    movs    r0, #50; strb r0, [r3, #0]; movs r0, #4; strb r0, [r3, #1]
    push    {r3}
    add     r0, r3, #2; ldr r1, [r4, #NET_OFF_DHCP_OFFER]; bl _nip_wr32
    pop     {r3}
    adds    r3, r3, #6
    movs    r0, #54; strb r0, [r3, #0]; movs r0, #4; strb r0, [r3, #1]
    push    {r3}
    add     r0, r3, #2; ldr r1, [r4, #NET_OFF_DHCP_SRV]; bl _nip_wr32
    pop     {r3}
    adds    r3, r3, #6

.Lbd_prl:
    movs    r0, #55;  strb r0, [r3, #0]
    movs    r0, #3;   strb r0, [r3, #1]
    movs    r0, #1;   strb r0, [r3, #2]
    movs    r0, #3;   strb r0, [r3, #3]
    movs    r0, #6;   strb r0, [r3, #4]
    movs    r0, #255; strb r0, [r3, #5]

    movs    r0, #UDP_PORT_DHCP_SRV; str r0, [sp, #0]
    add     r0, sp, #16;            str r0, [sp, #4]
    mov     r0, #300;               str r0, [sp, #8]
    str     r6, [sp, #12]
    mov     r0, r4
    ldr     r1, =.Lnip_bcast
    mov     r2, #-1
    movs    r3, #UDP_PORT_DHCP_CLI
    bl      mc_net_build_udp

    add     sp, sp, #320
    pop     {r4-r6, pc}
    .size mc_net_build_dhcp, .-mc_net_build_dhcp

/* ============================================================================
 * u32 mc_net_build_dns(net, host, host_len, eth_out)
 * ============================================================================ */
    .section .text.mc_net_build_dns, "ax", %progbits
    .global mc_net_build_dns
    .thumb_func
    .type mc_net_build_dns, %function
mc_net_build_dns:
    push    {r4-r7, lr}
    /* sp+0..15=args, +16..143=dns(128) */
    sub     sp, sp, #148
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3

    add     r0, sp, #16; movs r1, #128; bl _nip_memzero
    ldrh    r0, [r4, #NET_OFF_DNS_XID]; adds r0, r0, #1; strh r0, [r4, #NET_OFF_DNS_XID]
    lsrs    r1, r0, #8; strb r1, [sp, #16]; strb r0, [sp, #17]
    movs    r0, #1; strb r0, [sp, #18]; strb r0, [sp, #21]

    add     r0, sp, #28                     /* len ptr */
    add     r1, sp, #29                     /* wr ptr */
    movs    r2, #0                          /* label len */
    movs    r3, #0                          /* idx */
.Ldn_e:
    cmp     r3, r6
    bhs     .Ldn_end
    ldrb    r12, [r5, r3]
    cmp     r12, #'.'
    beq     .Ldn_dot
    strb    r12, [r1], #1
    adds    r2, r2, #1
    adds    r3, r3, #1
    b       .Ldn_e
.Ldn_dot:
    strb    r2, [r0]
    mov     r0, r1
    adds    r1, r1, #1
    movs    r2, #0
    adds    r3, r3, #1
    b       .Ldn_e
.Ldn_end:
    strb    r2, [r0]
    movs    r2, #0; strb r2, [r1, #0]
    strb    r2, [r1, #1]; movs r3, #1; strb r3, [r1, #2]
    strb    r2, [r1, #3]; strb r3, [r1, #4]
    adds    r1, r1, #5
    add     r0, sp, #16
    subs    r2, r1, r0                      /* dns_len */

    movs    r0, #1; strb r0, [r4, #NET_OFF_DNS_STATUS]
    movs    r0, #UDP_PORT_DNS; str r0, [sp, #0]
    add     r0, sp, #16;       str r0, [sp, #4]
    str     r2, [sp, #8]
    str     r7, [sp, #12]
    mov     r0, r4
    movs    r1, #0
    ldr     r2, [r4, #NET_OFF_DNS]
    ldr     r3, =53001
    bl      mc_net_build_udp

    add     sp, sp, #148
    pop     {r4-r7, pc}
    .size mc_net_build_dns, .-mc_net_build_dns

/* ============================================================================
 * u32 mc_net_build_sntp(net, server_ip_nbo, eth_out)
 * ============================================================================ */
    .section .text.mc_net_build_sntp, "ax", %progbits
    .global mc_net_build_sntp
    .thumb_func
    .type mc_net_build_sntp, %function
mc_net_build_sntp:
    push    {r4-r6, lr}
    sub     sp, sp, #64                     /* +0..15=args, +16..63=ntp(48) */
    mov     r4, r0; mov r5, r1; mov r6, r2

    add     r0, sp, #16; movs r1, #48; bl _nip_memzero
    movs    r0, #0x23; strb r0, [sp, #16]

    movs    r0, #UDP_PORT_SNTP; str r0, [sp, #0]
    add     r0, sp, #16;        str r0, [sp, #4]
    movs    r0, #48;            str r0, [sp, #8]
    str     r6, [sp, #12]
    mov     r0, r4
    movs    r1, #0
    mov     r2, r5
    ldr     r3, =12301
    bl      mc_net_build_udp

    add     sp, sp, #64
    pop     {r4-r6, pc}
    .size mc_net_build_sntp, .-mc_net_build_sntp

/* ============================================================================
 * i32 mc_net_rx_eth(net, eth, len, now_ms, tx_out, tx_len,
 *                   app_out, app_len, app_sock)
 * ============================================================================ */
    .section .text.mc_net_rx_eth, "ax", %progbits
    .global mc_net_rx_eth
    .thumb_func
    .type mc_net_rx_eth, %function
mc_net_rx_eth:
    /* 36B pushed -> tx_out=+36, tx_len=+40, app_out=+44, app_len=+48, app_sock=+52 */
    push    {r4-r11, lr}
    ldr     r8, [sp, #36]                   /* tx_out */
    ldr     r9, [sp, #40]                   /* tx_len */
    ldr     r10, [sp, #44]                  /* app_out */
    ldr     r11, [sp, #48]                  /* app_len */
    ldr     r12, [sp, #52]                  /* app_sock */
    /* sp+0..23=call args, +24=app_sock, +28..307=dhcp_rsp(280) */
    sub     sp, sp, #316
    str     r12, [sp, #24]
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3

    movs    r0, #0
    str     r0, [r9]
    str     r0, [r11]

    cmp     r6, #ETH_HDR_LEN
    blo     .Lnr_none

    add     r0, r5, #12; bl _nip_rd16be
    ldr     r1, =ETHERTYPE_ARP;  cmp r0, r1; beq .Lnr_arp
    ldr     r1, =ETHERTYPE_IPV4; cmp r0, r1; beq .Lnr_ipv4
    b       .Lnr_none

.Lnr_arp:
    cmp     r6, #(ETH_HDR_LEN + ARP_PKT_LEN)
    blo     .Lnr_none
    add     r0, r5, #28; bl _nip_rd32
    mov     r1, r0; mov r0, r4; add r2, r5, #22; bl mc_net_arp_update

    add     r0, r5, #20; bl _nip_rd16be
    cmp     r0, #ARP_OP_REQUEST
    bne     .Lnr_none
    add     r0, r5, #38; bl _nip_rd32
    ldr     r1, [r4, #NET_OFF_IP]
    cmp     r1, #0; beq .Lnr_none
    cmp     r0, r1; bne .Lnr_none

    mov     r0, r8;      add r1, r5, #6;  movs r2, #6; bl _nip_memcpy
    add     r0, r8, #6;  mov r1, r4;      movs r2, #6; bl _nip_memcpy
    movs    r0, #0x08; strb r0, [r8, #12]; movs r0, #0x06; strb r0, [r8, #13]
    add     r0, r8, #14; add r1, r5, #14; movs r2, #6; bl _nip_memcpy
    movs    r0, #0; strb r0, [r8, #20]; movs r0, #ARP_OP_REPLY; strb r0, [r8, #21]
    add     r0, r8, #22; mov r1, r4;      movs r2, #6; bl _nip_memcpy
    add     r0, r8, #28; ldr r1, [r4, #NET_OFF_IP]; bl _nip_wr32
    add     r0, r8, #32; add r1, r5, #22; movs r2, #6; bl _nip_memcpy
    add     r0, r8, #38; add r1, r5, #28; movs r2, #4; bl _nip_memcpy
    movs    r0, #42; str r0, [r9]
    b       .Lnr_none

.Lnr_ipv4:
    cmp     r6, #(ETH_HDR_LEN + IP_HDR_LEN)
    blo     .Lnr_none
    /* Only learn ARP from gateway, DNS, or unicast-to-us (don't let LAN broadcasts evict GW!) */
    add     r0, r5, #26; bl _nip_rd32
    cbz     r0, .Lnr_pr
    mov     r3, r0
    ldr     r1, [r4, #NET_OFF_GW];  cmp r3, r1; beq .Lnr_lrn
    ldr     r1, [r4, #NET_OFF_DNS]; cmp r3, r1; beq .Lnr_lrn
    push    {r3}
    add     r0, r5, #30; bl _nip_rd32
    pop     {r3}
    ldr     r1, [r4, #NET_OFF_IP];  cbz r1, .Lnr_pr
    cmp     r0, r1; bne .Lnr_pr
.Lnr_lrn:
    mov     r0, r4; mov r1, r3; add r2, r5, #6; bl mc_net_arp_update
.Lnr_pr:
    ldrb    r0, [r5, #23]
    cmp     r0, #IP_PROTO_ICMP; beq .Lnr_icmp
    cmp     r0, #IP_PROTO_UDP;  beq .Lnr_udp
    cmp     r0, #IP_PROTO_TCP;  beq .Lnr_tcp
    b       .Lnr_none

.Lnr_icmp:
    cmp     r6, #42; blo .Lnr_none
    ldrb    r0, [r5, #34]; cmp r0, #ICMP_ECHO_REQUEST; bne .Lnr_none
    add     r0, r5, #30; bl _nip_rd32
    ldr     r1, [r4, #NET_OFF_IP]; cmp r0, r1; bne .Lnr_none

    mov     r0, r8;      mov r1, r5;      mov r2, r6;  bl _nip_memcpy
    mov     r0, r8;      add r1, r5, #6;  movs r2, #6; bl _nip_memcpy
    add     r0, r8, #6;  mov r1, r4;      movs r2, #6; bl _nip_memcpy
    add     r0, r8, #26; add r1, r5, #30; movs r2, #4; bl _nip_memcpy
    add     r0, r8, #30; add r1, r5, #26; movs r2, #4; bl _nip_memcpy
    movs    r0, #0; strb r0, [r8, #24]; strb r0, [r8, #25]
    add     r0, r8, #14; movs r1, #20; bl mc_ip_checksum
    lsrs    r1, r0, #8; strb r1, [r8, #24]; strb r0, [r8, #25]
    movs    r0, #0; strb r0, [r8, #34]; strb r0, [r8, #36]; strb r0, [r8, #37]
    add     r0, r8, #34; subs r1, r6, #34; bl mc_ip_checksum
    lsrs    r1, r0, #8; strb r1, [r8, #36]; strb r0, [r8, #37]
    str     r6, [r9]
    b       .Lnr_none

.Lnr_udp:
    cmp     r6, #42; blo .Lnr_none
    add     r0, r5, #34; bl _nip_rd16be; mov r7, r0         /* sport (reuse r7) */
    add     r0, r5, #36; bl _nip_rd16be                     /* dport */
    cmp     r0, #UDP_PORT_DHCP_CLI; beq .Lnr_dhcp_cli
    cmp     r0, #UDP_PORT_DHCP_SRV; beq .Lnr_dhcp_srv
    cmp     r7, #UDP_PORT_DNS;      beq .Lnr_dns_rx
    cmp     r7, #UDP_PORT_SNTP;     beq .Lnr_sntp_rx
    b       .Lnr_none

.Lnr_dhcp_cli:
    cmp     r6, #(42 + 244); blo .Lnr_none
    add     r0, r5, #46; bl _nip_rd32
    ldr     r1, [r4, #NET_OFF_DHCP_XID]; cmp r0, r1; bne .Lnr_none

    add     r7, r5, #282
    add     r10, r5, r6
    movs    r11, #0                         /* msg_type */
.Ldc_o:
    cmp     r7, r10; bhs .Ldc_d
    ldrb    r0, [r7, #0]
    cmp     r0, #255; beq .Ldc_d
    cmp     r0, #0;   beq .Ldc_pad
    ldrb    r1, [r7, #1]
    cmp     r0, #53; bne .Ldc_1; ldrb r11, [r7, #2]; b .Ldc_nx
.Ldc_1:
    cmp     r0, #1;  bne .Ldc_3
    push    {r1}; add r0, r7, #2; bl _nip_rd32; str r0, [r4, #NET_OFF_MASK]; pop {r1}; b .Ldc_nx
.Ldc_3:
    cmp     r0, #3;  bne .Ldc_6
    push    {r1}; add r0, r7, #2; bl _nip_rd32; str r0, [r4, #NET_OFF_GW]; pop {r1}; b .Ldc_nx
.Ldc_6:
    cmp     r0, #6;  bne .Ldc_54
    push    {r1}; add r0, r7, #2; bl _nip_rd32; str r0, [r4, #NET_OFF_DNS]; pop {r1}; b .Ldc_nx
.Ldc_54:
    cmp     r0, #54; bne .Ldc_nx
    push    {r1}; add r0, r7, #2; bl _nip_rd32; str r0, [r4, #NET_OFF_DHCP_SRV]; pop {r1}
.Ldc_nx:
    adds    r7, r7, #2; add r7, r7, r1; b .Ldc_o
.Ldc_pad:
    adds    r7, r7, #1; b .Ldc_o
.Ldc_d:
    cmp     r11, #DHCP_MSG_OFFER; beq .Ldc_off
    cmp     r11, #DHCP_MSG_ACK;   bne .Lnr_none
    add     r0, r5, #58; bl _nip_rd32; str r0, [r4, #NET_OFF_IP]
    movs    r0, #DHCP_ST_BOUND; strb r0, [r4, #NET_OFF_DHCP_STATE]
    movs    r0, #3; b .Lnr_ret
.Ldc_off:
    add     r0, r5, #58; bl _nip_rd32; str r0, [r4, #NET_OFF_DHCP_OFFER]
    movs    r0, #DHCP_ST_REQUEST; strb r0, [r4, #NET_OFF_DHCP_STATE]
    mov     r0, r4; movs r1, #DHCP_MSG_REQUEST; mov r2, r8; bl mc_net_build_dhcp
    str     r0, [r9]; movs r0, #3; b .Lnr_ret

.Lnr_dhcp_srv:
    ldrb    r0, [r4, #NET_OFF_IS_AP]; cmp r0, #0; beq .Lnr_none
    cmp     r6, #(42 + 244); blo .Lnr_none
    add     r7, r5, #282
    add     r10, r5, r6
    movs    r11, #0
.Lds_o:
    cmp     r7, r10; bhs .Lds_c
    ldrb    r0, [r7, #0]
    cmp     r0, #255; beq .Lds_c
    cmp     r0, #0;   beq .Lds_p
    ldrb    r1, [r7, #1]
    cmp     r0, #53; bne .Lds_nx
    ldrb    r11, [r7, #2]; b .Lds_c
.Lds_nx:
    adds    r7, r7, #2; add r7, r7, r1; b .Lds_o
.Lds_p:
    adds    r7, r7, #1; b .Lds_o
.Lds_c:
    cmp     r11, #DHCP_MSG_DISCOVER; beq .Lds_ro
    cmp     r11, #DHCP_MSG_REQUEST;  bne .Lnr_none
    movs    r11, #DHCP_MSG_ACK; b .Lds_b
.Lds_ro:
    movs    r11, #DHCP_MSG_OFFER
.Lds_b:
    add     r7, sp, #28                     /* dhcp_rsp */
    mov     r0, r7; mov r1, #276; bl _nip_memzero
    movs    r0, #2; strb r0, [r7, #0]
    movs    r0, #1; strb r0, [r7, #1]
    movs    r0, #6; strb r0, [r7, #2]
    add     r0, r7, #4;  add r1, r5, #46; movs r2, #4; bl _nip_memcpy
    add     r0, r7, #28; add r1, r5, #70; movs r2, #6; bl _nip_memcpy
    ldrb    r0, [r4, #NET_OFF_AP_NEXT_HOST]
    ldr     r1, =0x0004A8C0
    orr     r1, r1, r0, lsl #24
    add     r0, r7, #16; bl _nip_wr32
    add     r0, r7, #20; ldr r1, [r4, #NET_OFF_IP]; bl _nip_wr32
    add     r0, r7, #236; ldr r1, =.Lnip_dhcp_magic; movs r2, #4; bl _nip_memcpy
    movs    r0, #53; strb r0, [r7, #240]; movs r0, #1; strb r0, [r7, #241]; strb r11, [r7, #242]
    movs    r0, #54; strb r0, [r7, #243]; movs r0, #4; strb r0, [r7, #244]
    add     r0, r7, #245; ldr r1, [r4, #NET_OFF_IP]; bl _nip_wr32
    movs    r0, #51; strb r0, [r7, #249]; movs r0, #4; strb r0, [r7, #250]
    movs    r0, #0x0E; strb r0, [r7, #253]; movs r0, #0x10; strb r0, [r7, #254]
    movs    r0, #1; strb r0, [r7, #255]; movs r0, #4; strb r0, [r7, #256]
    add     r0, r7, #257; ldr r1, [r4, #NET_OFF_MASK]; bl _nip_wr32
    movs    r0, #3; strb r0, [r7, #261]; movs r0, #4; strb r0, [r7, #262]
    add     r0, r7, #263; ldr r1, [r4, #NET_OFF_IP]; bl _nip_wr32
    movs    r0, #6; strb r0, [r7, #267]; movs r0, #4; strb r0, [r7, #268]
    add     r0, r7, #269; ldr r1, [r4, #NET_OFF_IP]; bl _nip_wr32
    movs    r0, #255; strb r0, [r7, #273]

    movs    r0, #UDP_PORT_DHCP_CLI; str r0, [sp, #0]
    str     r7, [sp, #4]
    mov     r0, #276;               str r0, [sp, #8]
    str     r8, [sp, #12]
    mov     r0, r4; ldr r1, =.Lnip_bcast; mov r2, #-1; movs r3, #UDP_PORT_DHCP_SRV
    bl      mc_net_build_udp
    str     r0, [r9]; movs r0, #3; b .Lnr_ret

.Lnr_dns_rx:
    cmp     r6, #(42 + 28); blo .Lnr_none
    add     r0, r5, #42; bl _nip_rd16be
    ldrh    r1, [r4, #NET_OFF_DNS_XID]; cmp r0, r1; bne .Lnr_none
    add     r0, r5, #48; bl _nip_rd16be; cmp r0, #0; beq .Lnr_none
    add     r7, r5, #54
    add     r10, r5, r6
.Ldnr_q:
    cmp     r7, r10; bhs .Lnr_none
    ldrb    r0, [r7]
    cmp     r0, #0; beq .Ldnr_a
    adds    r7, r7, #1; add r7, r7, r0; b .Ldnr_q
.Ldnr_a:
    adds    r7, r7, #5
.Ldnr_rr:
    adds    r0, r7, #12; cmp r0, r10; bhi .Lnr_none
    ldrb    r0, [r7]
    and     r0, r0, #0xC0; cmp r0, #0xC0; bne .Lnr_none
    adds    r7, r7, #2
    adds    r0, r7, #10; cmp r0, r10; bhi .Lnr_none
    ldrb    r0, [r7, #0]; ldrb r1, [r7, #1]; orr r2, r1, r0, lsl #8
    ldrb    r0, [r7, #8]; ldrb r1, [r7, #9]; orr r3, r1, r0, lsl #8
    cmp     r2, #1; bne .Ldnr_sk
    cmp     r3, #4; bne .Ldnr_sk
    add     r0, r7, #10; bl _nip_rd32
    str     r0, [r4, #NET_OFF_DNS_RESULT]
    movs    r0, #2; strb r0, [r4, #NET_OFF_DNS_STATUS]
    movs    r0, #3; b .Lnr_ret
.Ldnr_sk:
    adds    r7, r7, #10; add r7, r7, r3; b .Ldnr_rr

.Lnr_sntp_rx:
    cmp     r6, #(42 + 48); blo .Lnr_none
    add     r0, r5, #82; bl _nip_rd32
    rev     r0, r0
    ldr     r1, =SNTP_EPOCH_OFFSET
    subs    r0, r0, r1
    str     r0, [r4, #NET_OFF_SNTP_EPOCH]
    movs    r0, #1; strb r0, [r4, #NET_OFF_SNTP_STATUS]
    movs    r0, #3; b .Lnr_ret

.Lnr_tcp:
    ldr     r0, =mc_tcp_rx_ip
    cmp     r0, #0; beq .Lnr_none
    str     r8, [sp, #0]
    str     r9, [sp, #4]
    str     r10, [sp, #8]
    str     r11, [sp, #12]
    ldr     r1, [sp, #24]; str r1, [sp, #16]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_tcp_rx_ip
    b       .Lnr_ret

.Lnr_none:
    movs    r0, #0
.Lnr_ret:
    add     sp, sp, #316
    pop     {r4-r11, pc}
    .size mc_net_rx_eth, .-mc_net_rx_eth
