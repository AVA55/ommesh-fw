/* ============================================================================
 * MeshCore Pure Assembly (ARM Thumb-2 Cortex-M4, AAPCS)
 * Minimal 4-Socket TCP Client/Server Engine (~1.3 KB)
 * ============================================================================ */
    .syntax unified
    .thumb
#include "wifi_consts.inc"

    .section .text._tcp_util, "ax", %progbits
    .thumb_func
    .type _tcp_rd32be, %function
_tcp_rd32be:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    ldrb    r12, [r0, #3]
    lsls    r1, r1, #24
    orr     r1, r1, r2, lsl #16
    orr     r1, r1, r3, lsl #8
    orr     r0, r1, r12
    bx      lr

    .thumb_func
    .type _tcp_wr32be, %function
_tcp_wr32be:
    lsrs    r2, r1, #24; strb r2, [r0, #0]
    lsrs    r2, r1, #16; strb r2, [r0, #1]
    lsrs    r2, r1, #8;  strb r2, [r0, #2]
    strb    r1, [r0, #3]
    bx      lr

/* ============================================================================
 * Internal: _tcp_build_seg(net, sk, flags, data, data_len, eth_out)
 * ============================================================================ */
    .section .text._tcp_build_seg, "ax", %progbits
    .thumb_func
    .type _tcp_build_seg, %function
_tcp_build_seg:
    push    {r4-r9, lr}                     /* 28B -> data_len=+28, eth_out=+32 */
    ldr     r8, [sp, #28]                   /* data_len */
    ldr     r9, [sp, #32]                   /* eth_out */
    sub     sp, sp, #8
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3

    add     r0, r8, #TCP_HDR_LEN
    str     r0, [sp, #0]
    str     r9, [sp, #4]
    mov     r0, r4; movs r1, #0; ldr r2, [r5, #TCP_OFF_RIP]; movs r3, #IP_PROTO_TCP
    bl      _nip_fill_eth_ip

    add     r3, r9, #34
    ldrh    r0, [r5, #TCP_OFF_LPORT]; lsrs r1, r0, #8; strb r1, [r3, #0]; strb r0, [r3, #1]
    ldrh    r0, [r5, #TCP_OFF_RPORT]; lsrs r1, r0, #8; strb r1, [r3, #2]; strb r0, [r3, #3]
    add     r0, r3, #4; ldr r1, [r5, #TCP_OFF_SND_NXT]; bl _tcp_wr32be
    add     r0, r9, #42; ldr r1, [r5, #TCP_OFF_RCV_NXT]; bl _tcp_wr32be

    add     r3, r9, #34
    movs    r0, #0x50; strb r0, [r3, #12]
    strb    r6, [r3, #13]
    movs    r0, #0x10; strb r0, [r3, #14]
    movs    r0, #0; strb r0, [r3, #15]; strb r0, [r3, #16]; strb r0, [r3, #17]
    strb    r0, [r3, #18]; strb r0, [r3, #19]

    cmp     r8, #0; beq .Ltb_cs
    movs    r0, #0; add r1, r9, #54
.Ltb_cp:
    cmp     r0, r8; bhs .Ltb_cs
    ldrb    r2, [r7, r0]; strb r2, [r1, r0]
    adds    r0, r0, #1; b .Ltb_cp

.Ltb_cs:
    add     r0, r8, #TCP_HDR_LEN; str r0, [sp, #0]
    ldr     r0, [r4, #NET_OFF_IP]
    ldr     r1, [r5, #TCP_OFF_RIP]
    movs    r2, #IP_PROTO_TCP
    add     r3, r9, #34
    bl      mc_ip_l4_checksum
    lsrs    r1, r0, #8; strb r1, [r9, #50]; strb r0, [r9, #51]

    ldr     r0, [r5, #TCP_OFF_SND_NXT]
    add     r0, r0, r8
    tst     r6, #(TCP_FLG_SYN | TCP_FLG_FIN)
    it      ne
    addne   r0, r0, #1
    str     r0, [r5, #TCP_OFF_SND_NXT]

    add     r0, r8, #54
    add     sp, sp, #8
    pop     {r4-r9, pc}
    .size _tcp_build_seg, .-_tcp_build_seg

/* ============================================================================
 * i32 mc_tcp_listen(net, local_port, role)
 * ============================================================================ */
    .section .text.mc_tcp_listen, "ax", %progbits
    .global mc_tcp_listen
    .thumb_func
    .type mc_tcp_listen, %function
mc_tcp_listen:
    movs    r3, #0
    add     r12, r0, #NET_OFF_SOCKS
.Ltl_s:
    cmp     r3, #TCPSOCK_MAX; bhs .Ltl_f
    ldrb    r0, [r12, #TCP_OFF_STATE]
    cbz     r0, .Ltl_ok
    add     r12, r12, #TCPSOCK_SIZE
    adds    r3, r3, #1; b .Ltl_s
.Ltl_ok:
    movs    r0, #0
    push    {r4}
    movs    r4, #0
.Ltl_z:
    str     r0, [r12, r4]; adds r4, r4, #4; cmp r4, #TCPSOCK_SIZE; blo .Ltl_z
    pop     {r4}
    movs    r0, #TCP_ST_LISTEN; strb r0, [r12, #TCP_OFF_STATE]
    strb    r2, [r12, #TCP_OFF_ROLE]
    strh    r1, [r12, #TCP_OFF_LPORT]
    mov     r0, r3
    bx      lr
.Ltl_f:
    mov     r0, #-1
    bx      lr
    .size mc_tcp_listen, .-mc_tcp_listen

/* ============================================================================
 * i32 mc_tcp_connect(net, dst_ip_nbo, dst_port, role, tx_out, tx_len)
 * ============================================================================ */
    .section .text.mc_tcp_connect, "ax", %progbits
    .global mc_tcp_connect
    .thumb_func
    .type mc_tcp_connect, %function
mc_tcp_connect:
    push    {r4-r8, lr}                     /* 24B -> tx_out=+24, tx_len=+28 */
    ldr     r7, [sp, #24]                   /* tx_out */
    ldr     r8, [sp, #28]                   /* tx_len */
    sub     sp, sp, #8
    movs    r4, #0; str r4, [r8]

    movs    r6, #0
    add     r5, r0, #NET_OFF_SOCKS
.Ltc_s:
    cmp     r6, #TCPSOCK_MAX; bhs .Ltc_f
    ldrb    r4, [r5, #TCP_OFF_STATE]
    cbz     r4, .Ltc_ok
    adds    r5, r5, #TCPSOCK_SIZE
    adds    r6, r6, #1; b .Ltc_s
.Ltc_ok:
    mov     r4, r0                          /* net */
    movs    r0, #0
    movs    r12, #0
.Ltc_z:
    str     r0, [r5, r12]; add r12, r12, #4; cmp r12, #TCPSOCK_SIZE; blo .Ltc_z

    movs    r0, #TCP_ST_SYN_SENT; strb r0, [r5, #TCP_OFF_STATE]
    strb    r3, [r5, #TCP_OFF_ROLE]
    /* RFC 6056 ephemeral port & fresh ISN from IP_ID + SNTP_EPOCH + sock_idx */
    ldrh    r12, [r4, #NET_OFF_IP_ID]
    ldr     r0, [r4, #NET_OFF_SNTP_EPOCH]
    add     r12, r12, r0
    add     r12, r12, r6
    bic     r12, r12, #0xC000
    orr     r12, r12, #0xC000
    strh    r12, [r5, #TCP_OFF_LPORT]
    strh    r2, [r5, #TCP_OFF_RPORT]
    str     r1, [r5, #TCP_OFF_RIP]
    ldr     r12, =0x10001000
    add     r0, r0, r12
    ldrh    r12, [r4, #NET_OFF_IP_ID]
    add     r0, r0, r12, lsl #12
    adds    r0, r0, r6
    str     r0, [r5, #TCP_OFF_SND_NXT]
    str     r0, [r5, #TCP_OFF_SND_UNA]

    movs    r0, #0; str r0, [sp, #0]
    str     r7, [sp, #4]
    mov     r0, r4; mov r1, r5; movs r2, #TCP_FLG_SYN; movs r3, #0
    bl      _tcp_build_seg
    str     r0, [r8]
    mov     r0, r6
    b       .Ltc_r
.Ltc_f:
    mov     r0, #-1
.Ltc_r:
    add     sp, sp, #8
    pop     {r4-r8, pc}
    .size mc_tcp_connect, .-mc_tcp_connect

/* ============================================================================
 * u32 mc_tcp_send(net, sock_idx, data, len, tx_out)
 * ============================================================================ */
    .section .text.mc_tcp_send, "ax", %progbits
    .global mc_tcp_send
    .thumb_func
    .type mc_tcp_send, %function
mc_tcp_send:
    push    {r4, lr}                        /* 8B -> tx_out=+8 */
    ldr     r4, [sp, #8]
    sub     sp, sp, #8
    cmp     r1, #TCPSOCK_MAX; bhs .Lts_z
    add     r1, r0, r1, lsl #6
    adds    r1, r1, #NET_OFF_SOCKS
    ldrb    r12, [r1, #TCP_OFF_STATE]
    cmp     r12, #TCP_ST_ESTABLISHED; bne .Lts_z
    str     r3, [sp, #0]
    str     r4, [sp, #4]
    mov     r3, r2
    movs    r2, #(TCP_FLG_PSH | TCP_FLG_ACK)
    bl      _tcp_build_seg
    add     sp, sp, #8
    pop     {r4, pc}
.Lts_z:
    movs    r0, #0
    add     sp, sp, #8
    pop     {r4, pc}
    .size mc_tcp_send, .-mc_tcp_send

/* ============================================================================
 * u32 mc_tcp_close(net, sock_idx, tx_out)
 * ============================================================================ */
    .section .text.mc_tcp_close, "ax", %progbits
    .global mc_tcp_close
    .thumb_func
    .type mc_tcp_close, %function
mc_tcp_close:
    push    {lr}
    sub     sp, sp, #12
    cmp     r1, #TCPSOCK_MAX; bhs .Ltx_z
    add     r1, r0, r1, lsl #6
    adds    r1, r1, #NET_OFF_SOCKS
    ldrb    r3, [r1, #TCP_OFF_STATE]
    cbz     r3, .Ltx_z
    movs    r3, #TCP_ST_FIN_WAIT1; strb r3, [r1, #TCP_OFF_STATE]
    movs    r3, #0; str r3, [sp, #0]
    str     r2, [sp, #4]
    movs    r2, #(TCP_FLG_FIN | TCP_FLG_ACK)
    bl      _tcp_build_seg
    add     sp, sp, #12
    pop     {pc}
.Ltx_z:
    movs    r0, #0
    add     sp, sp, #12
    pop     {pc}
    .size mc_tcp_close, .-mc_tcp_close

/* ============================================================================
 * i32 mc_tcp_rx_ip(net, eth, eth_len, now_ms, tx_out, tx_len,
 *                  app_out, app_len, app_sock)
 * ============================================================================ */
    .section .text.mc_tcp_rx_ip, "ax", %progbits
    .global mc_tcp_rx_ip
    .thumb_func
    .type mc_tcp_rx_ip, %function
mc_tcp_rx_ip:
    /* 36B pushed -> tx_out=+36, tx_len=+40, app_out=+44, app_len=+48, app_sock=+52 */
    push    {r4-r11, lr}
    ldr     r8, [sp, #36]                   /* tx_out */
    ldr     r9, [sp, #40]                   /* tx_len */
    ldr     r10, [sp, #44]                  /* app_out */
    ldr     r11, [sp, #48]                  /* app_len */
    ldr     r12, [sp, #52]                  /* app_sock */
    /* sp+0..7=args, +8=app_sock, +12=src_ip, +16=sport, +20=rx_seq, +24=rx_ack, +28=rx_flags */
    sub     sp, sp, #36
    str     r12, [sp, #8]
    mov     r4, r0; mov r5, r1; mov r6, r2

    cmp     r6, #54; blo .Ltr_none

    /* src_ip (26..29), sport (34..35), dport (36..37) */
    ldrb    r0, [r5, #26]; ldrb r1, [r5, #27]; ldrb r2, [r5, #28]; ldrb r3, [r5, #29]
    orr     r0, r0, r1, lsl #8; orr r0, r0, r2, lsl #16; orr r0, r0, r3, lsl #24
    str     r0, [sp, #12]                   /* src_ip */
    ldrb    r1, [r5, #34]; ldrb r2, [r5, #35]; orr r1, r2, r1, lsl #8
    str     r1, [sp, #16]                   /* sport */
    ldrb    r2, [r5, #36]; ldrb r3, [r5, #37]; orr r2, r3, r2, lsl #8 /* r2 = dport */

    /* Match socket */
    movs    r3, #0
    mov     r7, #-1
    add     r12, r4, #NET_OFF_SOCKS
.Ltr_m:
    cmp     r3, #TCPSOCK_MAX; bhs .Ltr_ul
    ldrb    r1, [r12, #TCP_OFF_STATE]; cmp r1, #0; beq .Ltr_mnx
    ldrh    r0, [r12, #TCP_OFF_LPORT]; cmp r0, r2; bne .Ltr_mnx
    cmp     r1, #TCP_ST_LISTEN; bne .Ltr_me
    mov     r7, r3; b .Ltr_mnx
.Ltr_me:
    ldrh    r0, [r12, #TCP_OFF_RPORT]; ldr r1, [sp, #16]; cmp r0, r1; bne .Ltr_reclaim
    ldr     r0, [r12, #TCP_OFF_RIP];   ldr r1, [sp, #12]; cmp r0, r1; bne .Ltr_reclaim
    mov     r7, r3; b .Ltr_fd
.Ltr_reclaim:
    ldrb    r0, [r12, #TCP_OFF_ROLE]
    cmp     r0, #TCP_ROLE_COMPANION; bne .Ltr_mnx
    ldrb    r0, [r5, #47]
    and     r0, r0, #(TCP_FLG_SYN | TCP_FLG_ACK)
    cmp     r0, #TCP_FLG_SYN; bne .Ltr_mnx
    movs    r0, #TCP_ST_LISTEN; strb r0, [r12, #TCP_OFF_STATE]
    mov     r7, r3; b .Ltr_fd
.Ltr_mnx:
    add     r12, r12, #TCPSOCK_SIZE; adds r3, r3, #1; b .Ltr_m
.Ltr_ul:
    cmp     r7, #0; blt .Ltr_none
.Ltr_fd:
    ldr     r0, [sp, #8]; cmp r0, #0; it ne; strne r7, [r0]
    add     r7, r4, r7, lsl #6
    adds    r7, r7, #NET_OFF_SOCKS          /* r7 = sk */

    add     r0, r5, #38; bl _tcp_rd32be; str r0, [sp, #20] /* rx_seq */
    add     r0, r5, #42; bl _tcp_rd32be; str r0, [sp, #24] /* rx_ack */
    ldrb    r0, [r5, #47]; str r0, [sp, #28]               /* rx_flags */
    ldrb    r0, [r5, #46]; lsrs r0, r0, #4; lsls r0, r0, #2 /* tcp_hdr_len */
    ldrb    r1, [r5, #16]; ldrb r2, [r5, #17]; orr r1, r2, r1, lsl #8
    subs    r1, r1, #20
    subs    r6, r1, r0                      /* r6 = pay_len */
    it      lt
    movlt   r6, #0
    adds    r0, r0, #34
    add     r5, r5, r0                      /* r5 = payload ptr */

    ldr     r0, [sp, #28]
    tst     r0, #TCP_FLG_RST; beq .Ltr_fsm
    movs    r0, #0; strb r0, [r7, #TCP_OFF_STATE]
    movs    r0, #2; b .Ltr_ret

.Ltr_fsm:
    ldrb    r1, [r7, #TCP_OFF_STATE]
    cmp     r1, #TCP_ST_LISTEN;      beq .Ltr_lis
    cmp     r1, #TCP_ST_SYN_SENT;    beq .Ltr_ss
    cmp     r1, #TCP_ST_SYN_RCVD;    beq .Ltr_sr
    cmp     r1, #TCP_ST_ESTABLISHED; beq .Ltr_est
    cmp     r1, #TCP_ST_FIN_WAIT1;   beq .Ltr_fw
    b       .Ltr_none

.Ltr_lis:
    tst     r0, #TCP_FLG_SYN; beq .Ltr_none
    ldr     r1, [sp, #16]; strh r1, [r7, #TCP_OFF_RPORT]
    ldr     r1, [sp, #12]; str  r1, [r7, #TCP_OFF_RIP]
    ldr     r1, [sp, #20]; adds r1, r1, #1; str r1, [r7, #TCP_OFF_RCV_NXT]
    ldr     r1, =0x20002000; str r1, [r7, #TCP_OFF_SND_NXT]; str r1, [r7, #TCP_OFF_SND_UNA]
    movs    r1, #TCP_ST_SYN_RCVD; strb r1, [r7, #TCP_OFF_STATE]
    movs    r0, #0; str r0, [sp, #0]; str r8, [sp, #4]
    mov     r0, r4; mov r1, r7; movs r2, #(TCP_FLG_SYN | TCP_FLG_ACK); movs r3, #0
    bl      _tcp_build_seg; str r0, [r9]; movs r0, #0; b .Ltr_ret

.Ltr_ss:
    and     r1, r0, #(TCP_FLG_SYN | TCP_FLG_ACK)
    cmp     r1, #(TCP_FLG_SYN | TCP_FLG_ACK); bne .Ltr_none
    ldr     r1, [sp, #24]; str r1, [r7, #TCP_OFF_SND_UNA]
    ldr     r1, [sp, #20]; adds r1, r1, #1; str r1, [r7, #TCP_OFF_RCV_NXT]
    movs    r1, #TCP_ST_ESTABLISHED; strb r1, [r7, #TCP_OFF_STATE]
    movs    r0, #0; str r0, [sp, #0]; str r8, [sp, #4]
    mov     r0, r4; mov r1, r7; movs r2, #TCP_FLG_ACK; movs r3, #0
    bl      _tcp_build_seg; str r0, [r9]; movs r0, #3; b .Ltr_ret

.Ltr_sr:
    tst     r0, #TCP_FLG_ACK; beq .Ltr_none
    ldr     r1, [sp, #24]; str r1, [r7, #TCP_OFF_SND_UNA]
    movs    r1, #TCP_ST_ESTABLISHED; strb r1, [r7, #TCP_OFF_STATE]
    cmp     r6, #0; bne .Ltr_ed
    movs    r0, #3; b .Ltr_ret

.Ltr_est:
    ldr     r1, [sp, #24]; str r1, [r7, #TCP_OFF_SND_UNA]
    cmp     r6, #0; bne .Ltr_ed
    tst     r0, #TCP_FLG_FIN; beq .Ltr_none
    ldr     r1, [r7, #TCP_OFF_RCV_NXT]; adds r1, r1, #1; str r1, [r7, #TCP_OFF_RCV_NXT]
    movs    r0, #0; str r0, [sp, #0]; str r8, [sp, #4]
    mov     r0, r4; mov r1, r7; movs r2, #(TCP_FLG_FIN | TCP_FLG_ACK); movs r3, #0
    bl      _tcp_build_seg; str r0, [r9]
    movs    r0, #0; strb r0, [r7, #TCP_OFF_STATE]
    movs    r0, #2; b .Ltr_ret

.Ltr_ed:
    /* Reject duplicate/retransmitted or out-of-order TCP data: re-ACK current RCV_NXT! */
    ldr     r1, [sp, #20]                   /* rx_seq */
    ldr     r2, [r7, #TCP_OFF_RCV_NXT]
    cmp     r1, r2
    beq     .Ltr_ed_ok
    movs    r0, #0; str r0, [sp, #0]; str r8, [sp, #4]
    mov     r0, r4; mov r1, r7; movs r2, #TCP_FLG_ACK; movs r3, #0
    bl      _tcp_build_seg; str r0, [r9]; movs r0, #0; b .Ltr_ret
.Ltr_ed_ok:
    movs    r1, #0
.Ltr_cp:
    cmp     r1, r6; bhs .Ltr_ak
    ldrb    r2, [r5, r1]; strb r2, [r10, r1]; adds r1, r1, #1; b .Ltr_cp
.Ltr_ak:
    str     r6, [r11]
    ldr     r1, [r7, #TCP_OFF_RCV_NXT]; add r1, r1, r6
    ldr     r0, [sp, #28]; tst r0, #TCP_FLG_FIN; beq .Ltr_nf
    adds    r1, r1, #1; movs r2, #0; strb r2, [r7, #TCP_OFF_STATE]
.Ltr_nf:
    str     r1, [r7, #TCP_OFF_RCV_NXT]
    movs    r0, #0; str r0, [sp, #0]; str r8, [sp, #4]
    mov     r0, r4; mov r1, r7; movs r2, #TCP_FLG_ACK; movs r3, #0
    bl      _tcp_build_seg; str r0, [r9]; movs r0, #1; b .Ltr_ret

.Ltr_fw:
    tst     r0, #TCP_FLG_FIN; beq .Ltr_none
    ldr     r1, [r7, #TCP_OFF_RCV_NXT]; adds r1, r1, #1; str r1, [r7, #TCP_OFF_RCV_NXT]
    movs    r0, #0; str r0, [sp, #0]; str r8, [sp, #4]
    mov     r0, r4; mov r1, r7; movs r2, #TCP_FLG_ACK; movs r3, #0
    bl      _tcp_build_seg; str r0, [r9]
    movs    r0, #0; strb r0, [r7, #TCP_OFF_STATE]
    movs    r0, #2; b .Ltr_ret

.Ltr_none:
    movs    r0, #0
.Ltr_ret:
    add     sp, sp, #36
    pop     {r4-r11, pc}
    .size mc_tcp_rx_ip, .-mc_tcp_rx_ip
