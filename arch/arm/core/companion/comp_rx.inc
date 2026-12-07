/* ============================================================================
 * Over-The-Air RX Decryption, Offline Queueing & Auto-ACK
 * u32 mc_companion_rx_packet(NodeState *node, const Packet *pkt,
 *                            u8 *out_push_frame, Packet *out_ack_pkt)
 * Returns push_frame byte length (0 if none). Sets out_ack_pkt->payload_len > 0 if ACK needed.
 * ============================================================================ */
    .section .text.mc_companion_rx_packet, "ax", %progbits
    .global mc_companion_rx_packet
    .type mc_companion_rx_packet, %function
    .thumb_func
mc_companion_rx_packet:
    push    {r4-r11, lr}            /* 36 bytes */
    /* Stack layout (500 bytes -> 36+500=536, 8B aligned):
     *   sp+0..31    secret32 / sha_out32
     *   sp+32..63   peer_pub32
     *   sp+64..247  plain_buf[184]
     *   sp+248..431 msg_body[184]
     *   sp+432      out_push_frame
     *   sp+436      out_ack_pkt
     *   sp+440..471 peer_name32[32]
     *   sp+472      peer_contact_slot (NULL if neighbor)
     *   sp+476      scratch0 / sender_ts
     *   sp+480      scratch1 / txt_type
     *   sp+484      scratch2 / ext_attempt
     */
    sub     sp, sp, #500
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    str     r2, [sp, #432]          /* out_push_frame */
    str     r3, [sp, #436]          /* out_ack_pkt */
    cmp     r3, #0
    beq     1f
    movs    r0, #0
    strh    r0, [r3, #PKT_OFF_PAYLOAD_LEN]
1:
    bl      mc_companion_init_channels

    ldrb    r6, [r5, #PKT_OFF_HEADER]
    lsrs    r6, r6, #MC_PH_TYPE_SHIFT
    ands    r6, r6, #MC_PH_TYPE_MASK

    /* Offer packet to Network Time Sync engine first (#time GRP_DATA beacons,
     * ADVERT FEAT1_TIME_SERVER, and pending ANON_REQ 0x1E RESPONSE / PATH+RESPONSE). */
    mov     r0, r4
    mov     r1, r5
    bl      mc_timesync_rx_packet
    cmp     r0, #0
    beq     .Lrx_dispatch
    cmp     r0, #2
    bne     1f
    ldr     r1, =g_comp_ts_dirty
    movs    r2, #1
    strb    r2, [r1]
1:  cmp     r6, #MC_PT_RESPONSE
    beq     .Lrx_none
    cmp     r6, #MC_PT_PATH
    beq     .Lrx_none

.Lrx_dispatch:
    cmp     r6, #MC_PT_GRP_TXT;    beq .Lrx_grp_txt
    cmp     r6, #MC_PT_GRP_DATA;   beq .Lrx_grp_data
    cmp     r6, #MC_PT_TXT_MSG;    beq .Lrx_txt_msg
    cmp     r6, #MC_PT_ADVERT;     beq .Lrx_advert
    cmp     r6, #MC_PT_ACK;        beq .Lrx_ack
    cmp     r6, #MC_PT_PATH;       beq .Lrx_path
    cmp     r6, #MC_PT_REQ;        beq .Lrx_req
    cmp     r6, #MC_PT_RESPONSE;   beq .Lrx_response
    cmp     r6, #MC_PT_TRACE;      beq .Lrx_trace
    cmp     r6, #MC_PT_CONTROL;    beq .Lrx_control
    cmp     r6, #MC_PT_RAW_CUSTOM; beq .Lrx_raw_custom
    b       .Lrx_none

/* --- 1b. Group Channel Binary Data (MC_PT_GRP_DATA = 0x06) --- */
.Lrx_grp_data:
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #19
    blo     .Lrx_none
    ldrb    r8, [r5, #PKT_OFF_PAYLOAD]
    ldr     r9, =g_comp_channels
    movs    r10, #0
.Lrx_gd_loop:
    cmp     r10, #COMP_MAX_CHANNELS
    bhs     .Lrx_none
    ldrb    r0, [r9, #0]
    cmp     r0, #0
    beq     .Lrx_gd_next
    ldrb    r0, [r9, #1]
    cmp     r0, r8
    bne     .Lrx_gd_next
    adds    r0, r9, #36
    add     r1, sp, #64
    add     r2, r5, #(PKT_OFF_PAYLOAD + 1)
    subs    r3, r7, #1
    bl      mc_mac_then_decrypt
    cmp     r0, #3
    blt     .Lrx_gd_next
    add     r1, sp, #64
    ldrb    r2, [r1, #2]            /* data_len */
    subs    r0, r0, #3
    cmp     r2, r0
    bhi     .Lrx_gd_next
    cmp     r2, #MAX_CHANNEL_DATA_LENGTH
    bhi     .Lrx_gd_next
    add     r6, sp, #248
    movs    r0, #RESP_CODE_CHANNEL_DATA_RECV; strb r0, [r6, #0]
    ldrb    r0, [r5, #PKT_OFF_SNR];           strb r0, [r6, #1]
    movs    r0, #0;                           strb r0, [r6, #2]
                                              strb r0, [r6, #3]
    strb    r10, [r6, #4]
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    ite     ls
    ldrbls  r0, [r5, #PKT_OFF_PATH_LEN]
    movhi   r0, #0xFF
    strb    r0, [r6, #5]
    adds    r3, r2, #3              /* dt(2) + len(1) + payload(data_len) */
    movs    r12, #0
1:  cmp     r12, r3
    bhs     2f
    ldrb    r0, [r1, r12]
    adds    r7, r12, #6
    strb    r0, [r6, r7]
    adds    r12, r12, #1
    b       1b
2:  adds    r1, r3, #6
    mov     r0, r6
    bl      mc_companion_push_msg
    b       .Lrx_emit_msg_waiting
.Lrx_gd_next:
    add     r9, r9, #COMP_CHAN_STRIDE
    adds    r10, r10, #1
    b       .Lrx_gd_loop

/* --- 1. Group Channel Text Message (MC_PT_GRP_TXT = 0x05) --- */
.Lrx_grp_txt:
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #19
    blo     .Lrx_none
    ldrb    r8, [r5, #PKT_OFF_PAYLOAD]
    ldr     r9, =g_comp_channels
    movs    r10, #0
.Lrx_gt_loop:
    cmp     r10, #COMP_MAX_CHANNELS
    bhs     .Lrx_none
    ldrb    r0, [r9, #0]
    cmp     r0, #0
    beq     .Lrx_gt_next
    ldrb    r0, [r9, #1]
    cmp     r0, r8
    bne     .Lrx_gt_next

    adds    r0, r9, #36
    add     r1, sp, #64
    add     r2, r5, #(PKT_OFF_PAYLOAD + 1)
    subs    r3, r7, #1
    bl      mc_mac_then_decrypt
    cmp     r0, #5
    blt     .Lrx_gt_next

    add     r1, sp, #64
    ldrb    r2, [r1, #4]
    lsrs    r2, r2, #2
    cmp     r2, #0
    bne     .Lrx_gt_next

    mov     r11, r0                 /* dec_len */
    add     r6, sp, #248
    movs    r7, #0

    ldr     r0, =g_comp_app_ver
    ldr     r0, [r0]
    cmp     r0, #3
    blo     .Lrx_gt_v1
    movs    r0, #RESP_CODE_CHANNEL_MSG_V3; strb r0, [r6, #0]
    ldrb    r0, [r5, #PKT_OFF_SNR];        strb r0, [r6, #1]
    movs    r0, #0;                        strb r0, [r6, #2]
                                           strb r0, [r6, #3]
    movs    r7, #4
    b       .Lrx_gt_common
.Lrx_gt_v1:
    movs    r0, #RESP_CODE_CHANNEL_MSG_RX; strb r0, [r6, #0]
    movs    r7, #1

.Lrx_gt_common:
    strb    r10, [r6, r7]; adds r7, r7, #1
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    ite     ls
    ldrbls  r0, [r5, #PKT_OFF_PATH_LEN]
    movhi   r0, #0xFF
    strb    r0, [r6, r7]; adds r7, r7, #1
    movs    r0, #0
    strb    r0, [r6, r7]; adds r7, r7, #1

    add     r1, sp, #64
    movs    r2, #0
1:  ldrb    r0, [r1, r2]; strb r0, [r6, r7]; adds r7, r7, #1; adds r2, r2, #1; cmp r2, #4; blo 1b

    movs    r2, #5
2:  cmp     r2, r11
    bhs     3f
    cmp     r7, #COMP_MAX_FRAME_SIZE
    bhs     3f
    ldrb    r0, [r1, r2]
    cmp     r0, #0
    beq     3f
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    adds    r2, r2, #1
    b       2b
3:  subs    r3, r2, #5              /* text_len */
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, #0
    bne     4f
    add     r0, sp, #64
    push    {r3}
    bl      _cmp_get_u32
    pop     {r3}
4:  adds    r1, r9, #4              /* chan->name */
    add     r2, sp, #(64 + 5)       /* text_ptr */
    bl      mc_companion_record_ui_msg

    mov     r0, r6
    mov     r1, r7
    bl      mc_companion_push_msg
    b       .Lrx_emit_msg_waiting

.Lrx_gt_next:
    add     r9, r9, #COMP_CHAN_STRIDE
    adds    r10, r10, #1
    b       .Lrx_gt_loop
    .ltorg

/* --- 2. Direct Text / CLI / Reaction / Signed / PeerData (MC_PT_TXT_MSG = 0x02) --- */
.Lrx_txt_msg:
    mov     r0, sp
    movs    r1, #5
    bl      _rx_decrypt_peer_dg
    cmp     r0, #5
    blt     .Lrx_none
    mov     r8, r0                  /* dec_len */
    add     r0, sp, #64
    bl      _cmp_get_u32
    str     r0, [sp, #476]          /* sender_ts */
    add     r1, sp, #64
    ldrb    r2, [r1, #4]
    lsrs    r2, r2, #2              /* txt_type */
    str     r2, [sp, #480]

    cmp     r2, #MC_TXT_TYPE_PEER_DATA
    beq     .Lrx_dm_peer_data
    cmp     r2, #MC_TXT_TYPE_SIGNED_PLAIN
    beq     .Lrx_dm_signed
    cmp     r2, #MC_TXT_TYPE_PLAIN
    beq     .Lrx_dm_text
    cmp     r2, #MC_TXT_TYPE_CLI_DATA
    beq     .Lrx_dm_text
    cmp     r2, #MC_TXT_TYPE_CLI_COMMAND
    beq     .Lrx_dm_text
    b       .Lrx_none

/* --- 2a. MCRS PEER_DATA (txt_type == 0x38, wire flags == 0xE0 | (attempt & 3)) --- */
.Lrx_dm_peer_data:
    cmp     r8, #8
    blt     .Lrx_none
    add     r1, sp, #64
    ldrb    r0, [r1, #5]
    ldrb    r2, [r1, #6]
    orr     r0, r0, r2, lsl #8      /* app_id */
    cmp     r0, #0
    beq     .Lrx_none
    ldrb    r9, [r1, #7]            /* pay_len */
    cmp     r9, #MCRS_MAX_PEER_DATA_LEN
    bhi     .Lrx_none
    adds    r2, r9, #8
    cmp     r2, r8
    bhi     .Lrx_none

    /* ext_attempt = (8 + pay_len < dec_len) ? plain_buf[8 + pay_len] : 0 */
    movs    r3, #0
    cmp     r2, r8
    it      lo
    ldrblo  r3, [r1, r2]
    str     r3, [sp, #484]

    /* Update contact lastmod if known */
    ldr     r3, [sp, #472]
    cmp     r3, #0
    beq     1f
    ldr     r2, [r4, #NODE_OFF_RTC_SEC]
    str     r2, [r3, #136]
1:
    /* MCRS v2 PEER_DATA dedup always runs (prevents duplicate PUSH_MCRS on retries) */
    movs    r10, #0                 /* r10 = is_dup */
    sub     sp, sp, #16
    add     r2, sp, #(16 + 64 + 8)
    str     r2, [sp, #0]
    str     r9, [sp, #4]
    mov     r3, r0                  /* app_id */
    ldr     r0, =g_comp_fg_state
    add     r1, sp, #(16 + 32)      /* peer_pub[0..6] */
    ldr     r2, [sp, #(16 + 476)]   /* sender_ts */
    bl      mc_flood_guard_peer_data
    add     sp, sp, #16
    cmp     r0, #0
    beq     .Lrx_pd_queue
    movs    r10, #1                 /* duplicate -> still ACK, skip re-queueing & PUSH_MCRS! */
    b       .Lrx_pd_ack

.Lrx_pd_queue:
    /* Build 17 + pay_len SUB_SYNC_PEER_DATA frame in sp+248 */
    add     r6, sp, #248
    movs    r0, #MCRS_OPCODE;             strb r0, [r6, #0]
    movs    r0, #MCRS_SUB_SYNC_PEER_DATA; strb r0, [r6, #1]
    ldrb    r0, [r5, #PKT_OFF_SNR];       strb r0, [r6, #2]
    add     r1, sp, #32
    movs    r2, #0
2:  ldrb    r0, [r1, r2]; adds r3, r2, #3; strb r0, [r6, r3]; adds r2, r2, #1; cmp r2, #6; blo 2b
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    ite     ls
    ldrbls  r0, [r5, #PKT_OFF_PATH_LEN]
    movhi   r0, #0xFF
    strb    r0, [r6, #9]
    add     r1, sp, #64
    movs    r2, #0
3:  ldrb    r0, [r1, r2]; adds r3, r2, #10; strb r0, [r6, r3]; adds r2, r2, #1; cmp r2, #4; blo 3b
    adds    r2, r9, #3              /* app_id(2) + len(1) + pay(pay_len) */
    movs    r3, #0
4:  cmp     r3, r2
    bhs     5f
    adds    r0, r3, #5
    ldrb    r0, [r1, r0]
    adds    r12, r3, #14
    strb    r0, [r6, r12]
    adds    r3, r3, #1
    b       4b
5:  mov     r0, r6
    adds    r1, r9, #17
    bl      mc_mcrs_push_peer_data

.Lrx_pd_ack:
    /* Build auto-ACK = SHA256(plain_buf[0..8+pay_len] || [ext_attempt] || peer_pub32)[0..4] */
    sub     sp, sp, #112
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #(112 + 64)
    adds    r2, r9, #8
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 484)    /* &ext_attempt (low byte) */
    movs    r2, #1
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 32)     /* peer_pub32 */
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 476)    /* store 32B hash? No! Use sp+80 inside sha_ctx? Use msg_body sp+(112+248)! */
    add     r1, sp, #(112 + 248)
    bl      mc_sha256_final
    add     sp, sp, #112

    /* Build 6-byte auto-ACK: [ack4, ext_attempt, rand1] */
    ldrb    r0, [sp, #484]
    strb    r0, [sp, #252]
    ldrb    r0, [sp, #254]
    ldr     r1, [r4, #NODE_OFF_UPTIME_MS]
    eors    r0, r0, r1
    ldr     r1, [r4, #NODE_OFF_RX_COUNT]
    eors    r0, r0, r1
    strb    r0, [sp, #253]

    mov     r0, sp
    movs    r1, #MC_PT_ACK
    add     r2, sp, #248
    movs    r3, #6
    bl      _rx_build_return_pkt

    /* Do NOT emit PUSH_MCRS [0xE0, 0x03] on FloodGuard duplicate */
    cmp     r10, #0
    bne     .Lrx_none
    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    movs    r1, #COMP_FRAME_OUT;            strb r1, [r0, #0]
    movs    r1, #2;                         strb r1, [r0, #1]
    movs    r1, #0;                         strb r1, [r0, #2]
    movs    r1, #MCRS_PUSH_OPCODE;          strb r1, [r0, #3]
    movs    r1, #MCRS_SUB_PEER_DATA_WAITING; strb r1, [r0, #4]
    movs    r0, #5
    b       .Lrx_ret

/* --- 2b. Signed Plain Text (txt_type == 2) --- */
.Lrx_dm_signed:
    cmp     r8, #9
    blt     .Lrx_none
    movs    r10, #9                 /* text_start = 9 (extra4 at 5..9) */
    b       .Lrx_dm_format

/* --- 2c. Plain (0), CLI_DATA / Reaction (1), CLI_COMMAND (3) --- */
.Lrx_dm_text:
    movs    r10, #5                 /* text_start = 5 */

.Lrx_dm_format:
    add     r6, sp, #248
    movs    r7, #0
    ldr     r0, =g_comp_app_ver
    ldr     r0, [r0]
    cmp     r0, #3
    blo     1f
    movs    r0, #RESP_CODE_CONTACT_MSG_V3; strb r0, [r6, #0]
    ldrb    r0, [r5, #PKT_OFF_SNR];        strb r0, [r6, #1]
    movs    r0, #0;                        strb r0, [r6, #2]
                                           strb r0, [r6, #3]
    movs    r7, #4
    b       2f
1:  movs    r0, #RESP_CODE_CONTACT_MSG_RX; strb r0, [r6, #0]
    movs    r7, #1
2:
    add     r1, sp, #32
    movs    r3, #0
3:  ldrb    r0, [r1, r3]; strb r0, [r6, r7]; adds r7, r7, #1; adds r3, r3, #1; cmp r3, #6; blo 3b

    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    ite     ls
    ldrbls  r0, [r5, #PKT_OFF_PATH_LEN]
    movhi   r0, #0xFF
    strb    r0, [r6, r7]; adds r7, r7, #1
    ldr     r2, [sp, #480]          /* txt_type */
    strb    r2, [r6, r7]; adds r7, r7, #1

    add     r1, sp, #64
    movs    r3, #0
4:  ldrb    r0, [r1, r3]; strb r0, [r6, r7]; adds r7, r7, #1; adds r3, r3, #1; cmp r3, #4; blo 4b

    /* Optional 4B signature prefix for SIGNED_PLAIN (r10 == 9) */
    cmp     r10, #9
    bne     5f
    movs    r3, #5
44: ldrb    r0, [r1, r3]; strb r0, [r6, r7]; adds r7, r7, #1; adds r3, r3, #1; cmp r3, #9; blo 44b
5:
    mov     r11, r10
6:  cmp     r11, r8
    bhs     7f
    cmp     r7, #COMP_MAX_FRAME_SIZE
    bhs     7f
    ldrb    r0, [r1, r11]
    cmp     r0, #0
    beq     7f
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    adds    r11, r11, #1
    b       6b
7:
    mov     r0, r6
    mov     r1, r7
    bl      mc_companion_push_msg

    /* Update UI message history & auto-ACK ONLY for human chat (txt_type == 0 or 2)! */
    ldr     r2, [sp, #480]
    cmp     r2, #MC_TXT_TYPE_PLAIN
    beq     .Lrx_dm_chat_ui
    cmp     r2, #MC_TXT_TYPE_SIGNED_PLAIN
    beq     .Lrx_dm_chat_ui
    b       .Lrx_emit_msg_waiting

.Lrx_dm_chat_ui:
    ldr     r3, [sp, #472]
    cmp     r3, #0
    beq     1f
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [r3, #136]
1:  ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, #0
    it      eq
    ldreq   r0, [sp, #476]
    add     r1, sp, #440            /* peer_name32 */
    add     r2, sp, #64
    add     r2, r2, r10             /* text start */
    subs    r3, r11, r10            /* text_len */
    bl      mc_companion_record_ui_msg

    /* Compute ACK = SHA256(plain_buf[0..r11] || (signed ? self_pub32 : peer_pub32))[0..4] */
    sub     sp, sp, #112
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #(112 + 64)
    mov     r2, r11
    bl      mc_sha256_update
    ldr     r2, [sp, #(112 + 480)]
    cmp     r2, #MC_TXT_TYPE_SIGNED_PLAIN
    ite     eq
    addeq   r1, r4, #NODE_OFF_PUB_KEY
    addne   r1, sp, #(112 + 32)
    mov     r0, sp
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 248)
    bl      mc_sha256_final
    add     sp, sp, #112

    mov     r0, sp
    movs    r1, #MC_PT_ACK
    add     r2, sp, #248
    movs    r3, #4
    bl      _rx_build_return_pkt
    b       .Lrx_emit_msg_waiting
    .ltorg

/* --- 3. Advert Received (MC_PT_ADVERT = 0x04) --- */
.Lrx_advert:
    ldrh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #101
    blo     .Lrx_none

    /* Record inbound AdvertPath (pfx7, path_len, recv_ts, path) in g_comp_adv_paths */
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    bl      _cmp_path_bytes
    cmp     r1, #0
    beq     .Lrx_adv_blob
    mov     r8, r0                  /* path_bytes */
    add     r7, r5, #PKT_OFF_PAYLOAD
    ldr     r1, =g_comp_adv_path_cnt
    ldr     r2, [r1]
    ldr     r3, =g_comp_adv_paths
    movs    r6, #0
.Lrx_ap_scan:
    cmp     r6, r2
    bhs     .Lrx_ap_new
    movs    r0, #0
1:  ldrb    r12, [r7, r0]; ldrb r9, [r3, r0]; cmp r12, r9; bne 2f
    adds    r0, r0, #1; cmp r0, #7; blo 1b
    b       .Lrx_ap_fill
2:  add     r3, r3, #COMP_ADV_PATH_STRIDE
    adds    r6, r6, #1
    b       .Lrx_ap_scan
.Lrx_ap_new:
    cmp     r2, #COMP_MAX_ADV_PATHS
    bhs     .Lrx_ap_ovw
    adds    r6, r2, #1
    str     r6, [r1]
    b       .Lrx_ap_fill
.Lrx_ap_ovw:
    ldr     r3, =g_comp_adv_paths
.Lrx_ap_fill:
    movs    r0, #0
3:  ldrb    r12, [r7, r0]; strb r12, [r3, r0]; adds r0, r0, #1; cmp r0, #7; blo 3b
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]; strb r0, [r3, #7]
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]; str  r0, [r3, #8]
    movs    r0, #0
4:  cmp     r0, r8; bhs .Lrx_adv_blob
    add     r1, r5, #PKT_OFF_PATH; ldrb r12, [r1, r0]
    adds    r1, r3, #12; strb r12, [r1, r0]
    adds    r0, r0, #1; b 4b

.Lrx_adv_blob:
    /* Store canonical flood raw advert in g_comp_blobs for CMD_SHARE/EXPORT_CONTACT */
    sub     sp, sp, #272
    movs    r0, #0
1:  ldr     r1, [r5, r0]; str r1, [sp, r0]; adds r0, r0, #4; cmp r0, #PKT_STRUCT_SIZE; blo 1b
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [sp, #PKT_OFF_HEADER]
    movs    r0, #0
    strh    r0, [sp, #PKT_OFF_TC0]
    strh    r0, [sp, #PKT_OFF_TC1]
    mov     r0, sp
    add     r1, sp, #(4 + 248)      /* reuse msg_body above! sp_orig+248 = sp+272+248 = sp+520 */
    add     r1, sp, #(272 + 248)
    bl      mc_packet_encode
    add     sp, sp, #272
    cmp     r0, #0
    ble     2f
    mov     r2, r0
    add     r0, r5, #PKT_OFF_PAYLOAD
    add     r1, sp, #248
    bl      _cmp_blob_put
2:
    /* Check manual_add_contacts: if manual & not already in contacts -> emit PUSH_CODE_NEW_ADVERT (0x8A) */
    ldr     r0, =g_comp_manual_add
    ldrb    r0, [r0]
    ands    r0, r0, #1
    beq     .Lrx_adv_auto
    /* Check if already in g_comp_contacts */
    movs    r0, #0; str r0, [sp, #0]; add r0, sp, #472; str r0, [sp, #4]
    mov     r0, r4; add r1, r5, #PKT_OFF_PAYLOAD; movs r2, #32; add r3, sp, #32
    bl      _comp_lookup_peer_slot
    cmp     r0, #1
    beq     .Lrx_adv_auto
    /* Check autoadd_cfg bit for adv_type */
    add     r7, r5, #PKT_OFF_PAYLOAD
    ldrb    r1, [r7, #100]
    and     r1, r1, #0x0F
    ldr     r2, =g_comp_autoadd_cfg; ldrb r2, [r2]
    cmp     r1, #1; bne 31f; tst r2, #2; bne .Lrx_adv_auto; b .Lrx_adv_new_push
31: cmp     r1, #2; bne 32f; tst r2, #4; bne .Lrx_adv_auto; b .Lrx_adv_new_push
32: cmp     r1, #3; bne 33f; tst r2, #8; bne .Lrx_adv_auto; b .Lrx_adv_new_push
33: cmp     r1, #4; bne .Lrx_adv_new_push; tst r2, #16; bne .Lrx_adv_auto

.Lrx_adv_new_push:
    /* Emit PUSH_CODE_NEW_ADVERT (0x8A) contact frame (148B body -> 151B wrapped) */
    ldr     r6, [sp, #432]
    cmp     r6, #0
    beq     .Lrx_none
    movs    r0, #0
1:  str     r0, [r6, r0]; adds r0, r0, #4; cmp r0, #156; blo 1b
    movs    r0, #COMP_FRAME_OUT;       strb r0, [r6, #0]
    movs    r0, #148;                  strb r0, [r6, #1]
    movs    r0, #0;                    strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_NEW_ADVERT; strb r0, [r6, #3]
    add     r7, r5, #PKT_OFF_PAYLOAD
    movs    r0, #0
2:  ldrb    r1, [r7, r0]; adds r2, r6, #4; strb r1, [r2, r0]; adds r0, r0, #1; cmp r0, #32; blo 2b
    ldrb    r8, [r7, #100]
    and     r0, r8, #0x0F; strb r0, [r6, #36]   /* adv_type */
    movs    r0, #0xFF;     strb r0, [r6, #38]   /* out_path_len */
    adds    r0, r7, #32; bl _cmp_get_u32
    adds    r1, r6, #135
    strb    r0, [r1, #0]; lsrs r2, r0, #8; strb r2, [r1, #1]
    lsrs    r2, r0, #16; strb r2, [r1, #2]; lsrs r2, r0, #24; strb r2, [r1, #3]
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    adds    r1, r6, #147
    strb    r0, [r1, #0]; lsrs r2, r0, #8; strb r2, [r1, #1]
    lsrs    r2, r0, #16; strb r2, [r1, #2]; lsrs r2, r0, #24; strb r2, [r1, #3]
    /* Parse optional lat/lon & name into r6+139..146 and r6+103..134 */
    ldrh    r9, [r5, #PKT_OFF_PAYLOAD_LEN]
    movs    r3, #101
    tst     r8, #MC_ADV_LATLON_MASK
    beq     3f
    adds    r0, r3, #8; cmp r0, r9; bhi 5f
    movs    r0, #0
22: adds    r1, r7, r3; ldrb r1, [r1, r0]; adds r2, r6, #139; strb r1, [r2, r0]; adds r0, r0, #1; cmp r0, #8; blo 22b
    adds    r3, r3, #8
3:  tst     r8, #MC_ADV_FEAT1_MASK; it ne; addne r3, r3, #2
    tst     r8, #MC_ADV_FEAT2_MASK; it ne; addne r3, r3, #2
    tst     r8, #MC_ADV_NAME_MASK;  beq 5f
    movs    r1, #0
4:  cmp     r3, r9; bhs 5f; cmp r1, #31; bhs 5f
    ldrb    r0, [r7, r3]; cmp r0, #0; beq 5f
    adds    r2, r6, #103; strb r0, [r2, r1]
    adds    r1, r1, #1; adds r3, r3, #1; b 4b
5:  movs    r0, #151
    b       .Lrx_ret

.Lrx_adv_auto:
    mov     r0, r4
    mov     r1, r5
    bl      mc_companion_upsert_advert
    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    movs    r1, #COMP_FRAME_OUT;   strb r1, [r0, #0]
    movs    r1, #33;               strb r1, [r0, #1]
    movs    r1, #0;                strb r1, [r0, #2]
    movs    r1, #PUSH_CODE_ADVERT; strb r1, [r0, #3]
    add     r1, r5, #PKT_OFF_PAYLOAD
    movs    r2, #0
1:  ldrb    r3, [r1, r2]; adds r6, r0, #4; strb r3, [r6, r2]; adds r2, r2, #1; cmp r2, #32; blo 1b
    movs    r0, #36
    b       .Lrx_ret
    .ltorg

/* --- 4. Delivery ACK Received (MC_PT_ACK = 0x03) --- */
.Lrx_ack:
    ldrh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #4
    blo     .Lrx_none
    add     r0, r5, #PKT_OFF_PAYLOAD
    bl      _cmp_get_u32
    mov     r6, r0
.Lrx_ack_match:
    movs    r0, #0
    mov     r1, r6
    mov     r2, sp
    bl      mc_ack_table_match
    cmp     r0, #1
    bne     .Lrx_none

    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    ldr     r2, [r4, #NODE_OFF_UPTIME_MS]
    ldr     r3, [sp, #0]
    subs    r2, r2, r3

    movs    r1, #COMP_FRAME_OUT;           strb r1, [r0, #0]
    movs    r1, #9;                        strb r1, [r0, #1]
    movs    r1, #0;                        strb r1, [r0, #2]
    movs    r1, #PUSH_CODE_SEND_CONFIRMED; strb r1, [r0, #3]
    strb    r6, [r0, #4]
    lsrs    r1, r6, #8;  strb r1, [r0, #5]
    lsrs    r1, r6, #16; strb r1, [r0, #6]
    lsrs    r1, r6, #24; strb r1, [r0, #7]
    strb    r2, [r0, #8]
    lsrs    r1, r2, #8;  strb r1, [r0, #9]
    lsrs    r1, r2, #16; strb r1, [r0, #10]
    lsrs    r1, r2, #24; strb r1, [r0, #11]
    movs    r0, #12
    b       .Lrx_ret

/* --- 5. Encrypted Request (MC_PT_REQ = 0x00): Telemetry (0x03) & MCRS SUB_INFO (0x70,0x00) --- */
.Lrx_req:
    mov     r0, sp
    movs    r1, #5
    bl      _rx_decrypt_peer_dg
    cmp     r0, #5
    blt     .Lrx_none
    mov     r8, r0                  /* dec_len */
    add     r7, sp, #64
    ldrb    r0, [r7, #4]            /* req_type */
    cmp     r0, #REQ_TYPE_GET_TELEMETRY
    beq     .Lrx_req_telem
    cmp     r0, #MCRS_OPCODE
    beq     .Lrx_req_mcrs
    b       .Lrx_none

.Lrx_req_telem:
    .weak hal_sensors_poll_lpp
    /* Check base telemetry mode in g_comp_telem_modes (bits 0..1: 0=deny, 1=flags, 2=allow_all) */
    ldr     r0, =g_comp_telem_modes; ldrb r0, [r0]
    ands    r0, r0, #3
    beq     .Lrx_none
    cmp     r0, #2
    beq     1f
    ldr     r1, [sp, #472]
    cmp     r1, #0; beq .Lrx_none
    ldrb    r1, [r1, #65]           /* contact flags */
    tst     r1, #2
    beq     .Lrx_none
1:  /* Check requester inverse mask: if (data[5] & 1) != 0, base perm masked out */
    cmp     r8, #6
    blo     2f
    ldrb    r0, [r7, #5]
    tst     r0, #1
    bne     .Lrx_none
2:  /* Build reply in msg_body (sp+248): [sender_ts(4), LPP_ch1(1), LPP_VOLT(116), hi, lo] */
    add     r6, sp, #248
    ldr     r0, [r7, #0]; str r0, [r6, #0]
    movs    r0, #1;       strb r0, [r6, #4]
    movs    r0, #116;     strb r0, [r6, #5]
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]
    adds    r0, r0, #5; movs r1, #10; udiv r0, r0, r1
    lsrs    r1, r0, #8;   strb r1, [r6, #6]
    strb    r0, [r6, #7]
    movs    r3, #8
    ldrb    r0, [r4, #NODE_OFF_TEMP_VALID]
    cmp     r0, #0
    beq     3f
    movs    r0, #1;               strb r0, [r6, #8]
    movs    r0, #LPP_TEMPERATURE; strb r0, [r6, #9]
    ldrh    r0, [r4, #NODE_OFF_TEMP_DC]
    lsrs    r1, r0, #8;           strb r1, [r6, #10]
    strb    r0, [r6, #11]
    movs    r3, #12
3:  ldr     r12, =hal_sensors_poll_lpp
    cmp     r12, #0
    beq     4f
    adds    r0, r6, #4
    movs    r1, #140
    subs    r2, r3, #4
    blx     r12
    adds    r3, r0, #4
4:  mov     r0, sp
    movs    r1, #MC_PT_RESPONSE
    mov     r2, r6
    bl      _rx_build_return_pkt
    b       .Lrx_none

.Lrx_req_mcrs:
    cmp     r8, #6
    blo     .Lrx_none
    ldrb    r0, [r7, #5]
    cmp     r0, #MCRS_SUB_INFO
    bne     .Lrx_none
    add     r6, sp, #248
    ldr     r0, [r7, #0]; str r0, [r6, #0]
    sub     sp, sp, #8
    movs    r0, #64; str r0, [sp, #0]
    mov     r0, r4
    add     r1, sp, #(8 + 64 + 4)   /* [0x70, 0x00] */
    movs    r2, #2
    adds    r3, r6, #4
    bl      mc_mcrs_handle_cmd
    add     sp, sp, #8
    cmp     r0, #2
    blo     .Lrx_none
    ldrb    r1, [r6, #4]
    cmp     r1, #MCRS_OPCODE
    bne     .Lrx_none
    /* Strip leading 0x70: LoRa reply plaintext is [sender_ts(4), subcmd, ...body] */
    subs    r1, r0, #1
    movs    r2, #0
1:  cmp     r2, r1
    bhs     2f
    adds    r3, r2, #5
    ldrb    r3, [r6, r3]
    adds    r12, r2, #4
    strb    r3, [r6, r12]
    adds    r2, r2, #1
    b       1b
2:  adds    r3, r1, #4
    mov     r0, sp
    movs    r1, #MC_PT_RESPONSE
    mov     r2, r6
    bl      _rx_build_return_pkt
    b       .Lrx_none
    .ltorg

/* --- 6. Encrypted Response (MC_PT_RESPONSE = 0x01) --- */
.Lrx_response:
    mov     r0, r4
    mov     r1, r5
    bl      mc_companion_ota_check_rx
    cmp     r0, #0
    bne     .Lrx_none
    mov     r0, sp
    movs    r1, #4
    bl      _rx_decrypt_peer_dg
    cmp     r0, #4
    blt     .Lrx_none
    add     r1, sp, #64             /* data */
    mov     r2, r0                  /* data_len */
    b       .Lrx_handle_resp_data

/* Shared handler: r1 = decrypted response data, r2 = len, peer_pub32 at sp+32 */
.Lrx_handle_resp_data:
    mov     r7, r1
    mov     r8, r2
    mov     r0, r7
    bl      _cmp_get_u32
    mov     r9, r0                  /* tag4 */
    add     r0, sp, #32
    bl      _cmp_get_u32
    mov     r10, r0                 /* prefix4 */

    ldr     r6, [sp, #432]          /* out_push_frame */
    cmp     r6, #0
    beq     .Lrx_none

    /* 1. Pending login match (prefix4 == g_comp_pending_login) */
    ldr     r1, =g_comp_pending_login
    ldr     r0, [r1]
    cmp     r0, #0
    beq     .Lrx_rsp_chk_status
    cmp     r0, r10
    bne     .Lrx_rsp_chk_status
    movs    r0, #0; str r0, [r1]

    cmp     r8, #6
    blo     .Lrx_rsp_chk_srv_login
    ldrb    r0, [r7, #4]; cmp r0, #'O'; bne .Lrx_rsp_chk_srv_login
    ldrb    r0, [r7, #5]; cmp r0, #'K'; bne .Lrx_rsp_chk_srv_login
    /* Legacy repeater "OK" login */
    mov     r0, sp; bl _rx_record_conn
    movs    r0, #COMP_FRAME_OUT;          strb r0, [r6, #0]
    movs    r0, #8;                       strb r0, [r6, #1]
    movs    r0, #0;                       strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_LOGIN_SUCCESS; strb r0, [r6, #3]
    movs    r0, #0;                       strb r0, [r6, #4]
    add     r1, sp, #32; movs r2, #0
1:  ldrb    r0, [r1, r2]; adds r3, r2, #5; strb r0, [r6, r3]; adds r2, r2, #1; cmp r2, #6; blo 1b
    movs    r0, #11
    b       .Lrx_ret

.Lrx_rsp_chk_srv_login:
    cmp     r8, #5
    blo     .Lrx_rsp_login_fail
    ldrb    r0, [r7, #4]
    cmp     r0, #0                  /* RESP_SERVER_LOGIN_OK == 0 */
    bne     .Lrx_rsp_login_fail
    mov     r0, sp; bl _rx_record_conn
    movs    r0, #COMP_FRAME_OUT;          strb r0, [r6, #0]
    movs    r0, #14;                      strb r0, [r6, #1]
    movs    r0, #0;                       strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_LOGIN_SUCCESS; strb r0, [r6, #3]
    movs    r0, #0; cmp r8, #7; it hs; ldrbhs r0, [r7, #6]
    strb    r0, [r6, #4]
    add     r1, sp, #32; movs r2, #0
1:  ldrb    r0, [r1, r2]; adds r3, r2, #5; strb r0, [r6, r3]; adds r2, r2, #1; cmp r2, #6; blo 1b
    strb    r9, [r6, #11]; lsrs r0, r9, #8; strb r0, [r6, #12]
    lsrs    r0, r9, #16; strb r0, [r6, #13]; lsrs r0, r9, #24; strb r0, [r6, #14]
    movs    r0, #0; cmp r8, #8;  it hs; ldrbhs r0, [r7, #7];  strb r0, [r6, #15]
    movs    r0, #0; cmp r8, #13; it hs; ldrbhs r0, [r7, #12]; strb r0, [r6, #16]
    movs    r0, #17
    b       .Lrx_ret

.Lrx_rsp_login_fail:
    movs    r0, #COMP_FRAME_OUT;       strb r0, [r6, #0]
    movs    r0, #8;                    strb r0, [r6, #1]
    movs    r0, #0;                    strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_LOGIN_FAIL; strb r0, [r6, #3]
    movs    r0, #0;                    strb r0, [r6, #4]
    add     r1, sp, #32; movs r2, #0
1:  ldrb    r0, [r1, r2]; adds r3, r2, #5; strb r0, [r6, r3]; adds r2, r2, #1; cmp r2, #6; blo 1b
    movs    r0, #11
    b       .Lrx_ret

.Lrx_rsp_chk_status:
    cmp     r8, #5
    blo     .Lrx_rsp_bin_raw
    ldr     r1, =g_comp_pending_status
    ldr     r0, [r1]
    cmp     r0, #0;   beq .Lrx_rsp_chk_telem
    cmp     r0, r10;  bne .Lrx_rsp_chk_telem
    movs    r0, #0;   str r0, [r1]
    movs    r12, #PUSH_CODE_STATUS_RESPONSE
    b       .Lrx_rsp_pfx6_tail

.Lrx_rsp_chk_telem:
    ldr     r1, =g_comp_pending_telem
    ldr     r0, [r1]
    cmp     r0, #0;   beq .Lrx_rsp_chk_req
    cmp     r0, r9;   bne .Lrx_rsp_chk_req
    movs    r0, #0;   str r0, [r1]
    movs    r12, #PUSH_CODE_TELEM_RESP

.Lrx_rsp_pfx6_tail:
    subs    r2, r8, #4
    cmp     r2, #168; it hi; movhi r2, #168
    adds    r1, r2, #8
    movs    r0, #COMP_FRAME_OUT; strb r0, [r6, #0]
    strb    r1, [r6, #1]
    movs    r0, #0;              strb r0, [r6, #2]
    strb    r12, [r6, #3]
    strb    r0, [r6, #4]
    add     r1, sp, #32; movs r3, #0
1:  ldrb    r0, [r1, r3]; adds r12, r3, #5; strb r0, [r6, r12]; adds r3, r3, #1; cmp r3, #6; blo 1b
    movs    r3, #0
2:  cmp     r3, r2; bhs 3f
    adds    r0, r3, #4; ldrb r0, [r7, r0]
    adds    r12, r3, #11; strb r0, [r6, r12]
    adds    r3, r3, #1; b 2b
3:  adds    r0, r2, #11
    b       .Lrx_ret

.Lrx_rsp_chk_req:
    ldr     r1, =g_comp_pending_req
    ldr     r0, [r1]
    cmp     r0, r9
    it      eq
    moveq   r0, #0
    it      eq
    streq   r0, [r1]

.Lrx_rsp_bin_raw:
    /* [PUSH_CODE_BINARY_RESPONSE (0x8C), 0, data[0..r8]] */
    cmp     r8, #174; it hi; movhi r8, #174
    adds    r1, r8, #2
    movs    r0, #COMP_FRAME_OUT;            strb r0, [r6, #0]
    strb    r1, [r6, #1]
    movs    r0, #0;                         strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_BINARY_RESPONSE; strb r0, [r6, #3]
    movs    r0, #0;                         strb r0, [r6, #4]
    movs    r3, #0
1:  cmp     r3, r8; bhs 2f
    ldrb    r0, [r7, r3]; adds r12, r3, #5; strb r0, [r6, r12]
    adds    r3, r3, #1; b 1b
2:  adds    r0, r8, #5
    b       .Lrx_ret
    .ltorg

/* --- 7. Return Path + Embedded ACK / Response / Discovery (MC_PT_PATH = 0x08) --- */
.Lrx_path:
    mov     r0, sp
    movs    r1, #2
    bl      _rx_decrypt_peer_dg
    cmp     r0, #2
    blt     .Lrx_none
    mov     r8, r0                  /* dec_len */
    add     r7, sp, #64
    ldrb    r1, [r7, #0]            /* out_path_len */
    mov     r0, r1
    push    {r1}
    bl      _cmp_path_bytes
    pop     {r1}
    cmp     r1, #0xFF
    beq     .Lrx_none
    /* Note: _cmp_path_bytes returned r0=out_bytes, r1_clobbered -> recheck valid */
    ldrb    r1, [r7, #0]
    lsrs    r2, r1, #6
    cmp     r2, #3
    beq     .Lrx_none
    mov     r2, r0                  /* out_bytes */
    adds    r3, r2, #1              /* k = 1 + out_bytes */
    cmp     r3, r8
    bhs     .Lrx_none

    ldrb    r12, [r7, r3]           /* extra_type */
    and     r12, r12, #0x0F

    /* Check pending path discovery FIRST (companion.rs:1918): does NOT overwrite contact out_path! */
    cmp     r12, #MC_PT_RESPONSE
    bne     .Lrx_path_store
    adds    r0, r3, #5
    cmp     r0, r8
    bhi     .Lrx_path_store
    ldr     r0, =g_comp_pending_disc
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Lrx_path_store
    push    {r1, r2, r3}
    adds    r0, r7, r3
    adds    r0, r0, #1
    bl      _cmp_get_u32
    mov     r9, r0
    pop     {r1, r2, r3}
    ldr     r0, =g_comp_pending_disc
    ldr     r10, [r0]
    cmp     r9, r10
    bne     .Lrx_path_store
    movs    r9, #0
    str     r9, [r0]
    /* Emit [0x8D, 0, pfx6, out_path_len, out_path..., in_path_len, in_path...] */
    ldr     r6, [sp, #432]
    cmp     r6, #0
    beq     .Lrx_none
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    push    {r1, r2}
    bl      _cmp_path_bytes
    mov     r9, r0                  /* in_bytes */
    mov     r10, r1                 /* valid */
    pop     {r1, r2}
    cmp     r10, #0
    beq     .Lrx_none
    movs    r0, #COMP_FRAME_OUT;                strb r0, [r6, #0]
    adds    r0, r2, r9
    adds    r0, r0, #10
    strb    r0, [r6, #1]
    movs    r0, #0;                             strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_PATH_DISCOVERY_RESP; strb r0, [r6, #3]
    movs    r0, #0;                             strb r0, [r6, #4]
    add     r10, sp, #32; movs r3, #0
1:  ldrb    r0, [r10, r3]; adds r11, r3, #5; strb r0, [r6, r11]; adds r3, r3, #1; cmp r3, #6; blo 1b
    strb    r1, [r6, #11]
    movs    r3, #0
2:  cmp     r3, r2; bhs 3f
    adds    r0, r3, #1; ldrb r0, [r7, r0]
    adds    r11, r3, #12; strb r0, [r6, r11]
    adds    r3, r3, #1; b 2b
3:  adds    r11, r2, #12
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    strb    r0, [r6, r11]; adds r11, r11, #1
    movs    r3, #0
4:  cmp     r3, r9; bhs 5f
    add     r0, r5, #PKT_OFF_PATH; ldrb r0, [r0, r3]
    strb    r0, [r6, r11]; adds r11, r11, #1
    adds    r3, r3, #1; b 4b
5:  mov     r0, r11
    b       .Lrx_ret

.Lrx_path_store:
    ldr     r6, [sp, #472]          /* contact slot */
    cmp     r6, #0
    beq     .Lrx_path_chk_extra
    strb    r1, [r6, #66]
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [r6, #136]
    movs    r0, #0
1:  cmp     r0, r2; bhs .Lrx_path_chk_extra
    adds    r10, r0, #1; ldrb r10, [r7, r10]
    adds    r11, r6, #68; strb r10, [r11, r0]
    adds    r0, r0, #1; b 1b

.Lrx_path_chk_extra:
    ldrb    r0, [r7, r3]
    and     r0, r0, #0x0F
    cmp     r0, #MC_PT_ACK
    beq     .Lrx_path_emb_ack
    cmp     r0, #MC_PT_RESPONSE
    beq     .Lrx_path_emb_resp
    b       .Lrx_path_upd_only

.Lrx_path_emb_ack:
    adds    r3, r3, #1
    adds    r0, r3, #4
    cmp     r0, r8
    bhi     .Lrx_path_upd_only
    add     r0, r7, r3
    bl      _cmp_get_u32
    mov     r6, r0
    b       .Lrx_ack_match

.Lrx_path_emb_resp:
    adds    r3, r3, #1
    cmp     r3, r8
    bhs     .Lrx_path_upd_only
    add     r1, r7, r3
    subs    r2, r8, r3
    b       .Lrx_handle_resp_data

.Lrx_path_upd_only:
    ldr     r6, [sp, #472]
    cmp     r6, #0
    beq     .Lrx_none
    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    movs    r1, #COMP_FRAME_OUT;         strb r1, [r0, #0]
    movs    r1, #33;                     strb r1, [r0, #1]
    movs    r1, #0;                      strb r1, [r0, #2]
    movs    r1, #PUSH_CODE_PATH_UPDATED; strb r1, [r0, #3]
    movs    r2, #0
4:  ldrb    r3, [r6, r2]; adds r12, r0, #4; strb r3, [r12, r2]; adds r2, r2, #1; cmp r2, #32; blo 4b
    movs    r0, #36
    b       .Lrx_ret
    .ltorg

/* --- 8. Trace Completed Locally (MC_PT_TRACE = 0x09) -> PUSH_CODE_TRACE_DATA (0x89) --- */
.Lrx_trace:
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #9
    blo     .Lrx_none
    ldr     r6, [sp, #432]
    cmp     r6, #0
    beq     .Lrx_none
    subs    r8, r7, #9              /* hash_bytes */
    add     r9, r5, #PKT_OFF_PAYLOAD
    ldrb    r10, [r9, #8]           /* flags */
    and     r0, r10, #3
    lsrs    r11, r8, r0             /* n_hops = hash_bytes >> path_sz */
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    cmp     r11, r0
    it      hi
    movhi   r11, r0                 /* n_snrs */
    adds    r0, r8, r11
    adds    r0, r0, #13             /* body_len = 12 + hash_bytes + n_snrs + 1 */
    cmp     r0, #COMP_MAX_FRAME_SIZE
    bhi     .Lrx_none

    movs    r1, #COMP_FRAME_OUT;       strb r1, [r6, #0]
    strb    r0, [r6, #1]
    movs    r1, #0;                    strb r1, [r6, #2]
    movs    r1, #PUSH_CODE_TRACE_DATA; strb r1, [r6, #3]
    movs    r1, #0;                    strb r1, [r6, #4]
    strb    r8, [r6, #5]
    strb    r10, [r6, #6]
    movs    r1, #0
1:  ldrb    r2, [r9, r1]; adds r3, r1, #7; strb r2, [r6, r3]; adds r1, r1, #1; cmp r1, #8; blo 1b
    movs    r1, #0
2:  cmp     r1, r8; bhs 3f
    adds    r2, r1, #9; ldrb r2, [r9, r2]
    adds    r3, r1, #15; strb r2, [r6, r3]
    adds    r1, r1, #1; b 2b
3:  adds    r3, r8, #15
    movs    r1, #0
4:  cmp     r1, r11; bhs 5f
    add     r2, r5, #PKT_OFF_PATH; ldrb r2, [r2, r1]
    strb    r2, [r6, r3]; adds r3, r3, #1
    adds    r1, r1, #1; b 4b
5:  ldrb    r2, [r5, #PKT_OFF_SNR]
    strb    r2, [r6, r3]
    adds    r0, r3, #1
    b       .Lrx_ret

/* --- 9. Control Data (MC_PT_CONTROL = 0x0B) & Raw Custom (MC_PT_RAW_CUSTOM = 0x0F) --- */
.Lrx_control:
    movs    r8, #PUSH_CODE_CONTROL_DATA
    ldrb    r9, [r5, #PKT_OFF_PATH_LEN]
    b       .Lrx_ctl_raw_common

.Lrx_raw_custom:
    movs    r8, #PUSH_CODE_RAW_DATA
    movs    r9, #0xFF

.Lrx_ctl_raw_common:
    ldr     r6, [sp, #432]
    cmp     r6, #0
    beq     .Lrx_none
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    adds    r0, r7, #4
    cmp     r0, #COMP_MAX_FRAME_SIZE
    bhi     .Lrx_none
    movs    r1, #COMP_FRAME_OUT; strb r1, [r6, #0]
    strb    r0, [r6, #1]
    movs    r1, #0;              strb r1, [r6, #2]
    strb    r8, [r6, #3]
    ldrb    r1, [r5, #PKT_OFF_SNR];  strb r1, [r6, #4]
    ldrb    r1, [r5, #PKT_OFF_RSSI]; rsbs r1, r1, #0; strb r1, [r6, #5]
    strb    r9, [r6, #6]
    movs    r1, #0
1:  cmp     r1, r7; bhs 2f
    add     r2, r5, #PKT_OFF_PAYLOAD; ldrb r2, [r2, r1]
    adds    r3, r1, #7; strb r2, [r6, r3]
    adds    r1, r1, #1; b 1b
2:  adds    r0, r7, #7
    b       .Lrx_ret

.Lrx_emit_msg_waiting:
    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    movs    r1, #COMP_FRAME_OUT;        strb r1, [r0, #0]
    movs    r1, #1;                     strb r1, [r0, #1]
    movs    r1, #0;                     strb r1, [r0, #2]
    movs    r1, #PUSH_CODE_MSG_WAITING; strb r1, [r0, #3]
    movs    r0, #4
    b       .Lrx_ret

.Lrx_none:
    movs    r0, #0
.Lrx_ret:
    add     sp, sp, #500
    pop     {r4-r11, pc}
    .size mc_companion_rx_packet, . - mc_companion_rx_packet
    .ltorg

/* ---- Internal RX Helper: Decrypt peer datagram (r4=node, r5=pkt, r0=frame_sp, r1=min_dec_len)
 * Populates secret32@+0, peer_pub32@+32, plain_buf@+64, peer_name32@+440, slot_ptr@+472.
 * Returns dec_len (>= min_dec_len) or 0 on no match. ---- */
    .type _rx_decrypt_peer_dg, %function
    .thumb_func
_rx_decrypt_peer_dg:
    push    {r6-r11, lr}
    mov     r6, r0                  /* frame_sp */
    mov     r11, r1                 /* min_dec_len */
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #20
    blo     .Lrdpd_miss
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Lrdpd_miss

    ldrb    r8, [r5, #(PKT_OFF_PAYLOAD + 1)] /* src_hash */
    ldr     r9, =g_comp_contact_cnt
    ldr     r9, [r9]
    ldr     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r0, #NEIGHBOR_MAX; it hi; movhi r0, #NEIGHBOR_MAX
    add     r12, r9, r0
    movs    r10, #0

.Lrdpd_loop:
    cmp     r10, r12
    bhs     .Lrdpd_miss
    push    {r12}
    cmp     r10, r9
    bhs     .Lrdpd_nbr
    ldr     r0, =g_comp_contacts
    movs    r1, #COMP_CONT_STRIDE
    mla     r3, r10, r1, r0
    ldrb    r0, [r3, #0]
    cmp     r0, r8
    bne     .Lrdpd_next
    str     r3, [r6, #472]          /* contact slot ptr */
    mov     r1, r3
    b       .Lrdpd_try
.Lrdpd_nbr:
    movs    r0, #0
    str     r0, [r6, #472]
    sub     r0, r10, r9
    movs    r1, #NEIGHBOR_STRIDE
    add     r3, r4, #NODE_OFF_NEIGHBORS
    mla     r3, r0, r1, r3
    ldrb    r0, [r3, #0]
    cmp     r0, r8
    bne     .Lrdpd_next
    mov     r1, r3
.Lrdpd_try:
    movs    r2, #0
    movs    r12, #0
1:  ldrb    r0, [r1, r2]
    orr     r12, r12, r0
    add     r3, r6, #32
    strb    r0, [r3, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     1b
    /* v1.19 (#3639): skip empty/all-zero pub_key slot (prevent null-key ECDH sink) */
    cmp     r12, #0
    beq     .Lrdpd_next
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r6, #32
    mov     r2, r6
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lrdpd_next
    mov     r0, r6
    add     r1, r6, #64
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r7, #2
    bl      mc_mac_then_decrypt
    cmp     r0, r11
    blt     .Lrdpd_next

    pop     {r12}
    mov     r7, r0                  /* save dec_len */
    ldr     r3, [r6, #472]
    cmp     r3, #0
    beq     .Lrdpd_hex_name
    ldrb    r0, [r3, #32]
    cmp     r0, #0
    beq     .Lrdpd_hex_name
    movs    r2, #0
2:  adds    r0, r3, #32; ldrb r0, [r0, r2]; add r1, r6, #440; strb r0, [r1, r2]
    adds    r2, r2, #1; cmp r2, #32; blo 2b
    mov     r0, r7
    pop     {r6-r11, pc}
.Lrdpd_hex_name:
    add     r0, r6, #32
    add     r1, r6, #440
    bl      _cmp_fmt_short_hex
    mov     r0, r7
    pop     {r6-r11, pc}

.Lrdpd_next:
    pop     {r12}
    adds    r10, r10, #1
    b       .Lrdpd_loop
.Lrdpd_miss:
    movs    r0, #0
    pop     {r6-r11, pc}

/* ---- Internal RX Helper: Record server connection in g_comp_conns (r0=frame_sp) ---- */
    .type _rx_record_conn, %function
    .thumb_func
_rx_record_conn:
    push    {r4-r7, lr}
    add     r4, r0, #32             /* peer_pub32 */
    ldr     r5, =g_comp_conn_cnt
    ldr     r6, [r5]
    ldr     r7, =g_comp_conns
    movs    r1, #0
1:  cmp     r1, r6; bhs 3f
    movs    r2, #0
2:  ldrb    r3, [r4, r2]; ldrb r12, [r7, r2]; cmp r3, r12; bne 22f
    adds    r2, r2, #1; cmp r2, #32; blo 2b
    b       5f
22: add     r7, r7, #COMP_CONN_STRIDE
    adds    r1, r1, #1; b 1b
3:  cmp     r6, #COMP_MAX_CONNS; bhs 4f
    adds    r0, r6, #1; str r0, [r5]; b 5f
4:  ldr     r7, =g_comp_conns
5:  movs    r2, #0
6:  ldrb    r3, [r4, r2]; strb r3, [r7, r2]; adds r2, r2, #1; cmp r2, #32; blo 6b
    movs    r0, #1; str r0, [r7, #32]
    pop     {r4-r7, pc}

/* ---- Internal RX Helper: Build auto-return Packet (ACK / RESPONSE / PATH+extra)
 * r0=frame_sp, r1=extra_type (MC_PT_ACK or MC_PT_RESPONSE), r2=extra_ptr, r3=extra_len
 * Uses r4=node, r5=rx_pkt. ---- */
    .type _rx_build_return_pkt, %function
    .thumb_func
_rx_build_return_pkt:
    push    {r6-r11, lr}
    sub     sp, sp, #196
    mov     r6, r0                  /* frame_sp */
    mov     r7, r1                  /* extra_type */
    mov     r8, r2                  /* extra_ptr */
    mov     r9, r3                  /* extra_len */
    ldr     r10, [r6, #436]         /* out_ack_pkt */
    cmp     r10, #0
    beq     .Lrbr_done

    movs    r0, #0
    str     r0, [r10, #0]; str r0, [r10, #4]; str r0, [r10, #8]

    /* Check if rx_pkt was flood AND sender is in g_comp_contacts */
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    bhi     .Lrbr_non_path
    ldr     r0, [r6, #472]          /* contact slot */
    cmp     r0, #0
    beq     .Lrbr_non_path
    /* For MC_PT_ACK, require hops > 0 (Guard 2: 0-hop flood ACK uses 4B MC_PT_ACK) */
    cmp     r7, #MC_PT_ACK
    bne     1f
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    ands    r0, r0, #MC_PATH_HASH_COUNT_MASK
    beq     .Lrbr_non_path
1:  ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    bl      _cmp_path_bytes
    cmp     r1, #0
    beq     .Lrbr_non_path
    mov     r11, r0                 /* path_bytes */
    adds    r0, r11, r9
    adds    r0, r0, #2
    cmp     r0, #160
    bhi     .Lrbr_non_path

    /* Build MC_PT_PATH return packet: [dest_hash, self_hash, EtM(secret32, [plen, path..., extra_type, extra...])] */
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    strb    r0, [sp, #0]
    movs    r1, #0
2:  cmp     r1, r11; bhs 3f
    add     r2, r5, #PKT_OFF_PATH; ldrb r0, [r2, r1]
    adds    r2, sp, #1; strb r0, [r2, r1]
    adds    r1, r1, #1; b 2b
3:  adds    r2, r11, #1
    strb    r7, [sp, r2]
    adds    r2, r2, #1
    movs    r1, #0
4:  cmp     r1, r9; bhs 5f
    ldrb    r0, [r8, r1]
    adds    r3, r2, r1; strb r0, [sp, r3]
    adds    r1, r1, #1; b 4b
5:  adds    r3, r2, r9
    movs    r0, #((MC_PT_PATH << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r10, #PKT_OFF_HEADER]
    ldrb    r0, [r6, #32];             strb r0, [r10, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]; strb r0, [r10, #(PKT_OFF_PAYLOAD + 1)]
    mov     r0, r6                  /* secret32 */
    add     r1, r10, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, sp
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r10, #PKT_OFF_PAYLOAD_LEN]
    mov     r0, r10
    bl      _cmp_apply_flood_scope
    b       .Lrbr_mark

.Lrbr_non_path:
    cmp     r7, #MC_PT_ACK
    bne     .Lrbr_resp_dg
    movs    r0, #(MC_PT_ACK << 2)
    strb    r0, [r10, #PKT_OFF_HEADER]
    strh    r9, [r10, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #0
1:  cmp     r0, r9
    bhs     .Lrbr_route_slot
    ldrb    r1, [r8, r0]
    add     r2, r10, #PKT_OFF_PAYLOAD
    strb    r1, [r2, r0]
    adds    r0, r0, #1
    b       1b

.Lrbr_resp_dg:
    movs    r0, #(MC_PT_RESPONSE << 2)
    strb    r0, [r10, #PKT_OFF_HEADER]
    ldrb    r0, [r6, #32];               strb r0, [r10, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]; strb r0, [r10, #(PKT_OFF_PAYLOAD + 1)]
    mov     r0, r6
    add     r1, r10, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r8
    mov     r3, r9
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r10, #PKT_OFF_PAYLOAD_LEN]

.Lrbr_route_slot:
    ldr     r11, [r6, #472]         /* contact slot */
    cmp     r11, #0
    beq     .Lrbr_flood
    ldrb    r0, [r11, #66]
    cmp     r0, #OUT_PATH_UNKNOWN
    beq     .Lrbr_flood
    bl      _cmp_path_bytes
    cmp     r1, #0
    beq     .Lrbr_flood
    ldrb    r1, [r10, #PKT_OFF_HEADER]
    orr     r1, r1, #MC_ROUTE_DIRECT
    strb    r1, [r10, #PKT_OFF_HEADER]
    ldrb    r1, [r11, #66]
    strb    r1, [r10, #PKT_OFF_PATH_LEN]
    movs    r1, #0
1:  cmp     r1, r0; bhs .Lrbr_mark
    adds    r2, r11, #68; ldrb r2, [r2, r1]
    add     r3, r10, #PKT_OFF_PATH; strb r2, [r3, r1]
    adds    r1, r1, #1; b 1b

.Lrbr_flood:
    ldrb    r1, [r10, #PKT_OFF_HEADER]
    orr     r1, r1, #MC_ROUTE_FLOOD
    strb    r1, [r10, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r10, #PKT_OFF_PATH_LEN]
    mov     r0, r10
    bl      _cmp_apply_flood_scope

.Lrbr_mark:
    mov     r0, r4
    mov     r1, r10
    bl      _cmp_mark_own_pkt

.Lrbr_done:
    add     sp, sp, #196
    pop     {r6-r11, pc}
    .ltorg


/* Upsert contact from verified MC_PT_ADVERT packet */
    .section .text.mc_companion_upsert_advert, "ax", %progbits
    .global mc_companion_upsert_advert
    .type mc_companion_upsert_advert, %function
    .thumb_func
mc_companion_upsert_advert:
    push    {r4-r9, lr}
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    ldrh    r6, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r6, #101
    blo     .Luadv_done

    add     r7, r5, #PKT_OFF_PAYLOAD /* pubkey32 */
    ldr     r8, =g_comp_contact_cnt
    ldr     r2, [r8]
    ldr     r9, =g_comp_contacts
    movs    r3, #0
.Luadv_scan:
    cmp     r3, r2
    bhs     .Luadv_new
    movs    r0, #0
1:
    ldrb    r1, [r7, r0]
    ldrb    r12, [r9, r0]
    cmp     r1, r12
    bne     .Luadv_next
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    b       .Luadv_fill
.Luadv_next:
    add     r9, r9, #COMP_CONT_STRIDE
    adds    r3, r3, #1
    b       .Luadv_scan

.Luadv_new:
    cmp     r2, #COMP_MAX_CONTACTS
    bhs     .Luadv_done
    adds    r2, r2, #1
    str     r2, [r8]
    movs    r0, #0
    movs    r1, #0
2:  str     r0, [r9, r1]; adds r1, r1, #4; cmp r1, #COMP_CONT_STRIDE; blo 2b
    movs    r0, #0xFF
    strb    r0, [r9, #66]           /* out_path_len = OUT_PATH_UNKNOWN */
    movs    r0, #0
3:  ldrb    r1, [r7, r0]; strb r1, [r9, r0]; adds r0, r0, #1; cmp r0, #32; blo 3b

.Luadv_fill:
    /* Teach TimeSync any contact pubkey matching a heard #time beacon prefix */
    mov     r0, r7
    bl      mc_timesync_learn_pub
    /* Parse app_data starting at payload[100] */
    adds    r0, r7, #32
    bl      _cmp_get_u32
    str     r0, [r9, #132]          /* last_adv_ts */
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [r9, #136]          /* lastmod */

    ldrb    r8, [r7, #100]          /* app_data flags */
    and     r0, r8, #0x0F
    strb    r0, [r9, #64]           /* adv_type */

    movs    r3, #101                /* offset into payload */
    tst     r8, #MC_ADV_LATLON_MASK
    beq     1f
    adds    r0, r3, #8
    cmp     r0, r6
    bhi     .Luadv_done
    adds    r0, r7, r3
    bl      _cmp_get_u32
    str     r0, [r9, #140]          /* lat */
    adds    r0, r7, r3
    adds    r0, r0, #4
    bl      _cmp_get_u32
    str     r0, [r9, #144]          /* lon */
    adds    r3, r3, #8
1:
    tst     r8, #MC_ADV_FEAT1_MASK
    it      ne
    addne   r3, r3, #2
    tst     r8, #MC_ADV_FEAT2_MASK
    it      ne
    addne   r3, r3, #2
    tst     r8, #MC_ADV_NAME_MASK
    beq     .Luadv_done
    cmp     r3, r6
    bhs     .Luadv_done

    /* Copy advert name up to 31 bytes */
    movs    r1, #0
2:
    cmp     r3, r6
    bhs     3f
    cmp     r1, #31
    bhs     3f
    ldrb    r0, [r7, r3]
    cbz     r0, 3f
    adds    r2, r9, #32
    strb    r0, [r2, r1]
    adds    r1, r1, #1
    adds    r3, r3, #1
    b       2b
3:
    adds    r2, r9, #32
    movs    r0, #0
    strb    r0, [r2, r1]

.Luadv_done:
    pop     {r4-r9, pc}
    .size mc_companion_upsert_advert, . - mc_companion_upsert_advert
