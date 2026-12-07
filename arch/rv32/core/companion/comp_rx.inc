/* ============================================================================
 * u32 mc_companion_rx_packet(NodeState *node, const Packet *pkt,
 *                            u8 *out_push_frame, Packet *out_ack_pkt)
 * ============================================================================ */
.section .text.mc_companion_rx_packet, "ax", @progbits
.balign 4
.globl mc_companion_rx_packet
.type mc_companion_rx_packet, @function
mc_companion_rx_packet:
    /* Stack 688B (16B aligned):
     *   0..31     secret32 / sha_out
     *   32..63    peer_pub32
     *   64..247   plain_buf[184]
     *   248..431  msg_body[184]
     *   432       out_push_frame
     *   436       out_ack_pkt
     *   440..471  peer_name32[32]
     *   472       peer_contact_slot
     *   476       sender_ts
     *   480       txt_type
     *   484       ext_attempt
     *   488..595  sha256_ctx[108]
     *   636..687  saved ra, s0..s11
     */
    addi    sp, sp, -688
    sw      ra,  684(sp)
    sw      s0,  680(sp)
    sw      s1,  676(sp)
    sw      s2,  672(sp)
    sw      s3,  668(sp)
    sw      s4,  664(sp)
    sw      s5,  660(sp)
    sw      s6,  656(sp)
    sw      s7,  652(sp)
    sw      s8,  648(sp)
    sw      s9,  644(sp)
    sw      s10, 640(sp)
    sw      s11, 636(sp)

    mv      s0, a0                      /* node */
    mv      s1, a1                      /* pkt */
    sw      a2, 432(sp)
    sw      a3, 436(sp)
    beqz    a3, 1f; sh zero, PKT_OFF_PAYLOAD_LEN(a3)
1:  call    mc_companion_init_channels

    lbu     s2, PKT_OFF_HEADER(s1)
    srli    s2, s2, MC_PH_TYPE_SHIFT
    andi    s2, s2, MC_PH_TYPE_MASK

    la      t0, mc_timesync_rx_packet
    beqz    t0, .Lrx_disp
    mv      a0, s0; mv a1, s1; jalr ra, t0, 0
    beqz    a0, .Lrx_disp
    li      t0, 2; bne a0, t0, 2f
    la      t0, g_comp_ts_dirty; li t1, 1; sb t1, 0(t0)
2:  li      t0, MC_PT_RESPONSE; beq s2, t0, .Lrx_none
    li      t0, MC_PT_PATH;     beq s2, t0, .Lrx_none

.Lrx_disp:
    li      t0, MC_PT_GRP_TXT;    beq s2, t0, .Lrx_grp_txt
    li      t0, MC_PT_GRP_DATA;   beq s2, t0, .Lrx_grp_data
    li      t0, MC_PT_TXT_MSG;    beq s2, t0, .Lrx_txt_msg
    li      t0, MC_PT_ADVERT;     beq s2, t0, .Lrx_advert
    li      t0, MC_PT_ACK;        beq s2, t0, .Lrx_ack
    li      t0, MC_PT_PATH;       beq s2, t0, .Lrx_path
    li      t0, MC_PT_REQ;        beq s2, t0, .Lrx_req
    li      t0, MC_PT_RESPONSE;   beq s2, t0, .Lrx_response
    li      t0, MC_PT_TRACE;      beq s2, t0, .Lrx_trace
    li      t0, MC_PT_CONTROL;    beq s2, t0, .Lrx_control
    li      t0, MC_PT_RAW_CUSTOM; beq s2, t0, .Lrx_raw_custom
    j       .Lrx_none

/* --- GRP_DATA (0x06) -> RESP_CODE_CHANNEL_DATA_RECV (27) --- */
.Lrx_grp_data:
    lhu     s3, PKT_OFF_PAYLOAD_LEN(s1); li t0, 19; bltu s3, t0, .Lrx_none
    lbu     s4, PKT_OFF_PAYLOAD(s1)
    la      s5, g_comp_channels; li s6, 0
.Lrx_gd_lp:
    li      t0, COMP_MAX_CHANNELS; bgeu s6, t0, .Lrx_none
    lbu     t0, 0(s5); beqz t0, .Lrx_gd_nx
    lbu     t0, 1(s5); bne t0, s4, .Lrx_gd_nx
    addi    a0, s5, 36; addi a1, sp, 64; addi a2, s1, (PKT_OFF_PAYLOAD + 1); addi a3, s3, -1
    call    mc_mac_then_decrypt
    li      t0, 3; blt a0, t0, .Lrx_gd_nx
    addi    t1, sp, 64; lbu t2, 2(t1); addi a0, a0, -3
    bgtu    t2, a0, .Lrx_gd_nx
    li      t0, MAX_CHANNEL_DATA_LENGTH; bgtu t2, t0, .Lrx_gd_nx
    addi    s7, sp, 248
    li      t0, RESP_CODE_CHANNEL_DATA_RECV; sb t0, 0(s7)
    lbu     t0, PKT_OFF_SNR(s1);             sb t0, 1(s7)
    sb      zero, 2(s7); sb zero, 3(s7)
    sb      s6, 4(s7)
    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK
    li      t3, 1; li t4, 0xFF; bgtu t0, t3, 1f; lbu t4, PKT_OFF_PATH_LEN(s1)
1:  sb      t4, 5(s7)
    addi    t3, t2, 3; li t0, 0
2:  bgeu    t0, t3, 3f
    add     t4, t1, t0; lbu t4, 0(t4); addi t5, s7, 6; add t5, t5, t0; sb t4, 0(t5); addi t0, t0, 1; j 2b
3:  mv      a0, s7; addi a1, t3, 6; call mc_companion_push_msg
    j       .Lrx_emit_msg_waiting
.Lrx_gd_nx:
    addi    s5, s5, COMP_CHAN_STRIDE; addi s6, s6, 1; j .Lrx_gd_lp

/* --- GRP_TXT (0x05) --- */
.Lrx_grp_txt:
    lhu     s3, PKT_OFF_PAYLOAD_LEN(s1); li t0, 19; bltu s3, t0, .Lrx_none
    lbu     s4, PKT_OFF_PAYLOAD(s1)
    la      s5, g_comp_channels; li s6, 0
.Lrx_gt_lp:
    li      t0, COMP_MAX_CHANNELS; bgeu s6, t0, .Lrx_none
    lbu     t0, 0(s5); beqz t0, .Lrx_gt_nx
    lbu     t0, 1(s5); bne t0, s4, .Lrx_gt_nx
    addi    a0, s5, 36; addi a1, sp, 64; addi a2, s1, (PKT_OFF_PAYLOAD + 1); addi a3, s3, -1
    call    mc_mac_then_decrypt
    li      t0, 5; blt a0, t0, .Lrx_gt_nx
    addi    t1, sp, 64; lbu t2, 4(t1); srli t2, t2, 2; bnez t2, .Lrx_gt_nx
    mv      s8, a0
    addi    s7, sp, 248
    la      t0, g_comp_app_ver; lw t0, 0(t0); li t2, 3; bltu t0, t2, 1f
    li      t0, RESP_CODE_CHANNEL_MSG_V3; sb t0, 0(s7)
    lbu     t0, PKT_OFF_SNR(s1);          sb t0, 1(s7)
    sb      zero, 2(s7); sb zero, 3(s7); li s9, 4; j 2f
1:  li      t0, RESP_CODE_CHANNEL_MSG_RX; sb t0, 0(s7); li s9, 1
2:  add     t0, s7, s9; sb s6, 0(t0); addi s9, s9, 1
    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK
    li      t2, 1; li t3, 0xFF; bgtu t0, t2, 3f; lbu t3, PKT_OFF_PATH_LEN(s1)
3:  add     t0, s7, s9; sb t3, 0(t0); sb zero, 1(t0); addi s9, s9, 2
    li      t2, 0
4:  add     t3, t1, t2; lbu t3, 0(t3); add t0, s7, s9; sb t3, 0(t0); addi s9, s9, 1; addi t2, t2, 1; li t4, 4; bltu t2, t4, 4b
    li      t2, 5
5:  bgeu    t2, s8, 6f; li t4, COMP_MAX_FRAME_SIZE; bgeu s9, t4, 6f
    add     t3, t1, t2; lbu t3, 0(t3); beqz t3, 6f
    add     t0, s7, s9; sb t3, 0(t0); addi s9, s9, 1; addi t2, t2, 1; j 5b
6:  addi    a3, t2, -5
    lw      a0, NODE_OFF_RTC_SEC(s0); bnez a0, 7f
    addi    a0, sp, 64; call .Lcomp_get32_le
7:  addi    a1, s5, 4; addi a2, sp, (64 + 5); call mc_companion_record_ui_msg
    mv      a0, s7; mv a1, s9; call mc_companion_push_msg
    j       .Lrx_emit_msg_waiting
.Lrx_gt_nx:
    addi    s5, s5, COMP_CHAN_STRIDE; addi s6, s6, 1; j .Lrx_gt_lp

/* --- TXT_MSG (0x02) --- */
.Lrx_txt_msg:
    mv      a0, sp; li a1, 5; call _rx_decrypt_peer_dg
    li      t0, 5; blt a0, t0, .Lrx_none
    mv      s8, a0
    addi    a0, sp, 64; call .Lcomp_get32_le; sw a0, 476(sp)
    lbu     t0, (64 + 4)(sp); srli t0, t0, 2; sw t0, 480(sp)
    li      t1, MC_TXT_TYPE_PEER_DATA;    beq t0, t1, .Lrx_dm_pd
    li      t1, MC_TXT_TYPE_SIGNED_PLAIN; beq t0, t1, .Lrx_dm_sig
    li      t1, MC_TXT_TYPE_PLAIN;        beq t0, t1, .Lrx_dm_txt
    li      t1, MC_TXT_TYPE_CLI_DATA;     beq t0, t1, .Lrx_dm_txt
    li      t1, MC_TXT_TYPE_CLI_COMMAND;  beq t0, t1, .Lrx_dm_txt
    j       .Lrx_none

.Lrx_dm_pd:
    li      t0, 8; blt s8, t0, .Lrx_none
    lbu     t0, (64 + 5)(sp); lbu t1, (64 + 6)(sp); slli t1, t1, 8; or s9, t0, t1
    beqz    s9, .Lrx_none
    lbu     s10, (64 + 7)(sp); li t0, MCRS_MAX_PEER_DATA_LEN; bgtu s10, t0, .Lrx_none
    addi    t0, s10, 8; bgtu t0, s8, .Lrx_none
    li      t1, 0; bgeu t0, s8, 1f; addi t2, sp, 64; add t2, t2, t0; lbu t1, 0(t2)
1:  sw      t1, 484(sp)
    lw      t2, 472(sp); beqz t2, 2f; lw t3, NODE_OFF_RTC_SEC(s0); sw t3, 136(t2)
2:  la      t0, mc_flood_guard_peer_dup
    beqz    t0, .Lrx_pd_not_dup
    la      a0, g_comp_fg_state
    addi    a1, sp, 32
    lw      a2, 476(sp)
    mv      a3, s9
    addi    a4, sp, (64 + 8)
    mv      a5, s10
    jalr    ra, t0, 0
    beqz    a0, .Lrx_pd_not_dup
    li      s9, 1
    j       .Lrx_pd_ack
.Lrx_pd_not_dup:
    li      s9, 0
.Lrx_pd_q:
    addi    s7, sp, 248
    li      t0, MCRS_OPCODE;             sb t0, 0(s7)
    li      t0, MCRS_SUB_SYNC_PEER_DATA; sb t0, 1(s7)
    lbu     t0, PKT_OFF_SNR(s1);         sb t0, 2(s7)
    li      t0, 0; li t1, 6
3:  addi    t2, sp, 32; add t2, t2, t0; lbu t2, 0(t2); addi t3, s7, 3; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 3b
    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK
    li      t1, 1; li t2, 0xFF; bgtu t0, t1, 4f; lbu t2, PKT_OFF_PATH_LEN(s1)
4:  sb      t2, 9(s7)
    li      t0, 0; li t1, 4
5:  addi    t2, sp, 64; add t2, t2, t0; lbu t2, 0(t2); addi t3, s7, 10; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 5b
    addi    t1, s10, 3; li t0, 0
6:  bgeu    t0, t1, 7f
    addi    t2, sp, (64 + 5); add t2, t2, t0; lbu t2, 0(t2); addi t3, s7, 14; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; j 6b
7:  la      t0, mc_mcrs_push_peer_data; beqz t0, .Lrx_pd_ack
    mv      a0, s7; addi a1, s10, 17; jalr ra, t0, 0
.Lrx_pd_ack:
    .weak hal_rng_fill
    addi    a0, sp, 488; call mc_sha256_init
    addi    a0, sp, 488; addi a1, sp, 64; addi a2, s10, 8; call mc_sha256_update
    addi    a0, sp, 488; addi a1, sp, 484; li a2, 1; call mc_sha256_update
    addi    a0, sp, 488; addi a1, sp, 32; li a2, 32; call mc_sha256_update
    addi    a0, sp, 488; addi a1, sp, 248; call mc_sha256_final
    /* Build 6-byte auto-ACK: [ack4, ext_attempt, rand1] */
    lbu     t0, 484(sp)
    sb      t0, 252(sp)
    la      t0, hal_rng_fill
    beqz    t0, 1f
    addi    a0, sp, 253
    li      a1, 1
    jalr    ra, t0, 0
    j       2f
1:  lw      t0, NODE_OFF_UPTIME_MS(s0)
    lbu     t1, 253(sp)
    xor     t0, t0, t1
    sb      t0, 253(sp)
2:  mv      a0, sp; li a1, MC_PT_ACK; addi a2, sp, 248; li a3, 6; call _rx_build_return_pkt
    /* Skip PUSH_MCRS on FloodGuard duplicate (still sent auto-ACK!) */
    bnez    s9, .Lrx_none
    lw      t0, 432(sp); beqz t0, .Lrx_none
    li      t1, COMP_FRAME_OUT;            sb t1, 0(t0)
    li      t1, 2;                         sb t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, MCRS_PUSH_OPCODE;          sb t1, 3(t0)
    li      t1, MCRS_SUB_PEER_DATA_WAITING; sb t1, 4(t0)
    li      a0, 5; j .Lrx_ret

.Lrx_dm_sig:
    li      t0, 9; blt s8, t0, .Lrx_none; li s10, 9; j .Lrx_dm_fmt
.Lrx_dm_txt:
    li      s10, 5
.Lrx_dm_fmt:
    addi    s7, sp, 248
    la      t0, g_comp_app_ver; lw t0, 0(t0); li t1, 3; bltu t0, t1, 1f
    li      t0, RESP_CODE_CONTACT_MSG_V3; sb t0, 0(s7)
    lbu     t0, PKT_OFF_SNR(s1);          sb t0, 1(s7)
    sb      zero, 2(s7); sb zero, 3(s7); li s9, 4; j 2f
1:  li      t0, RESP_CODE_CONTACT_MSG_RX; sb t0, 0(s7); li s9, 1
2:  li      t0, 0; li t1, 6
3:  addi    t2, sp, 32; add t2, t2, t0; lbu t2, 0(t2); add t3, s7, s9; sb t2, 0(t3); addi s9, s9, 1; addi t0, t0, 1; bltu t0, t1, 3b
    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK
    li      t1, 1; li t2, 0xFF; bgtu t0, t1, 4f; lbu t2, PKT_OFF_PATH_LEN(s1)
4:  add     t3, s7, s9; sb t2, 0(t3); lw t2, 480(sp); sb t2, 1(t3); addi s9, s9, 2
    li      t0, 0; li t1, 4
5:  addi    t2, sp, 64; add t2, t2, t0; lbu t2, 0(t2); add t3, s7, s9; sb t2, 0(t3); addi s9, s9, 1; addi t0, t0, 1; bltu t0, t1, 5b
    li      t0, 9; bne s10, t0, 6f
    li      t0, 5
55: addi    t2, sp, 64; add t2, t2, t0; lbu t2, 0(t2); add t3, s7, s9; sb t2, 0(t3); addi s9, s9, 1; addi t0, t0, 1; li t1, 9; bltu t0, t1, 55b
6:  mv      s11, s10
7:  bgeu    s11, s8, 8f; li t0, COMP_MAX_FRAME_SIZE; bgeu s9, t0, 8f
    addi    t2, sp, 64; add t2, t2, s11; lbu t2, 0(t2); beqz t2, 8f
    add     t3, s7, s9; sb t2, 0(t3); addi s9, s9, 1; addi s11, s11, 1; j 7b
8:  mv      a0, s7; mv a1, s9; call mc_companion_push_msg

    lw      t0, 480(sp)
    beqz    t0, .Lrx_dm_ui
    li      t1, MC_TXT_TYPE_SIGNED_PLAIN; beq t0, t1, .Lrx_dm_ui
    j       .Lrx_emit_msg_waiting
.Lrx_dm_ui:
    lw      t0, 472(sp); beqz t0, 1f; lw t1, NODE_OFF_RTC_SEC(s0); sw t1, 136(t0)
1:  lw      a0, NODE_OFF_RTC_SEC(s0); bnez a0, 2f; lw a0, 476(sp)
2:  addi    a1, sp, 440; addi a2, sp, 64; add a2, a2, s10; sub a3, s11, s10
    call    mc_companion_record_ui_msg

    addi    a0, sp, 488; call mc_sha256_init
    addi    a0, sp, 488; addi a1, sp, 64; mv a2, s11; call mc_sha256_update
    lw      t0, 480(sp); li t1, MC_TXT_TYPE_SIGNED_PLAIN
    addi    a1, sp, 32; bne t0, t1, 3f; addi a1, s0, NODE_OFF_PUB_KEY
3:  addi    a0, sp, 488; li a2, 32; call mc_sha256_update
    addi    a0, sp, 488; addi a1, sp, 248; call mc_sha256_final
    mv      a0, sp; li a1, MC_PT_ACK; addi a2, sp, 248; li a3, 4; call _rx_build_return_pkt
    j       .Lrx_emit_msg_waiting

/* --- ADVERT (0x04) --- */
.Lrx_advert:
    lhu     t0, PKT_OFF_PAYLOAD_LEN(s1); li t1, 101; bltu t0, t1, .Lrx_none
    lbu     a0, PKT_OFF_PATH_LEN(s1); call _cmp_path_bytes
    beqz    a1, .Lrx_adv_blob
    mv      s8, a0
    addi    s7, s1, PKT_OFF_PAYLOAD
    la      t0, g_comp_adv_path_cnt; lw t1, 0(t0); la t2, g_comp_adv_paths; li t3, 0
1:  bgeu    t3, t1, 3f
    li      t4, 0; li t5, 7
2:  add     t6, s7, t4; lbu t6, 0(t6); add a4, t2, t4; lbu a4, 0(a4); bne t6, a4, 22f
    addi    t4, t4, 1; bltu t4, t5, 2b; j 4f
22: addi    t2, t2, COMP_ADV_PATH_STRIDE; addi t3, t3, 1; j 1b
3:  li      t4, COMP_MAX_ADV_PATHS; bgeu t1, t4, 33f; addi t3, t1, 1; sw t3, 0(t0); j 4f
33: la      t2, g_comp_adv_paths
4:  li      t4, 0; li t5, 7
41: add     t6, s7, t4; lbu t6, 0(t6); add a4, t2, t4; sb t6, 0(a4); addi t4, t4, 1; bltu t4, t5, 41b
    lbu     t4, PKT_OFF_PATH_LEN(s1); sb t4, 7(t2)
    lw      t4, NODE_OFF_RTC_SEC(s0); sw t4, 8(t2)
    li      t4, 0
42: bgeu    t4, s8, .Lrx_adv_blob
    addi    t5, s1, PKT_OFF_PATH; add t5, t5, t4; lbu t5, 0(t5)
    addi    t6, t2, 12; add t6, t6, t4; sb t5, 0(t6); addi t4, t4, 1; j 42b

.Lrx_adv_blob:
    addi    sp, sp, -272
    li      t0, 0; li t1, PKT_STRUCT_SIZE
1:  add     t2, s1, t0; lw t2, 0(t2); add t3, sp, t0; sw t2, 0(t3); addi t0, t0, 4; bltu t0, t1, 1b
    li      t0, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(sp)
    sh      zero, PKT_OFF_TC0(sp); sh zero, PKT_OFF_TC1(sp)
    mv      a0, sp; addi a1, sp, (272 + 248); call mc_packet_encode
    addi    sp, sp, 272
    blez    a0, 2f
    mv      a2, a0; addi a0, s1, PKT_OFF_PAYLOAD; addi a1, sp, 248; call _cmp_blob_put
2:
    la      t0, g_comp_manual_add; lbu t0, 0(t0); andi t0, t0, 1; beqz t0, .Lrx_adv_auto
    mv      a0, s0; addi a1, s1, PKT_OFF_PAYLOAD; li a2, 32; addi a3, sp, 32; li a4, 0; addi a5, sp, 472
    call    _comp_lookup_peer_slot
    li      t0, 1; beq a0, t0, .Lrx_adv_auto
    lbu     t0, (PKT_OFF_PAYLOAD + 100)(s1); andi t0, t0, 15
    la      t1, g_comp_autoadd_cfg; lbu t1, 0(t1)
    li      t2, 1; sll t2, t2, t0; and t1, t1, t2; bnez t1, .Lrx_adv_auto
    lw      s7, 432(sp); beqz s7, .Lrx_none
    li      t0, 0; li t1, 156
3:  add     t2, s7, t0; sw zero, 0(t2); addi t0, t0, 4; bltu t0, t1, 3b
    li      t0, COMP_FRAME_OUT;       sb t0, 0(s7)
    li      t0, 148;                  sb t0, 1(s7)
    sb      zero, 2(s7)
    li      t0, PUSH_CODE_NEW_ADVERT; sb t0, 3(s7)
    addi    t2, s1, PKT_OFF_PAYLOAD; li t0, 0; li t1, 32
4:  add     t3, t2, t0; lbu t3, 0(t3); addi t4, s7, 4; add t4, t4, t0; sb t3, 0(t4); addi t0, t0, 1; bltu t0, t1, 4b
    lbu     s8, 100(t2); andi t0, s8, 15; sb t0, 36(s7); li t0, 0xFF; sb t0, 38(s7)
    li      a0, 151; j .Lrx_ret

.Lrx_adv_auto:
    mv      a0, s0; mv a1, s1; call mc_companion_upsert_advert
    lw      t0, 432(sp); beqz t0, .Lrx_none
    li      t1, COMP_FRAME_OUT;   sb t1, 0(t0)
    li      t1, 33;               sb t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, PUSH_CODE_ADVERT; sb t1, 3(t0)
    addi    t2, s1, PKT_OFF_PAYLOAD; li t3, 0; li t4, 32
1:  add     t5, t2, t3; lbu t5, 0(t5); addi t6, t0, 4; add t6, t6, t3; sb t5, 0(t6); addi t3, t3, 1; bltu t3, t4, 1b
    li      a0, 36; j .Lrx_ret

/* --- ACK (0x03) --- */
.Lrx_ack:
    lhu     t0, PKT_OFF_PAYLOAD_LEN(s1); li t1, 4; bltu t0, t1, .Lrx_none
    addi    a0, s1, PKT_OFF_PAYLOAD; call .Lcomp_get32_le; mv s6, a0
.Lrx_ack_match:
    la      t0, mc_ack_table_match; beqz t0, .Lrx_none
    li      a0, 0; mv a1, s6; mv a2, sp; li a3, 0; jalr ra, t0, 0
    li      t0, 1; bne a0, t0, .Lrx_none
    lw      t0, 432(sp); beqz t0, .Lrx_none
    lw      t1, NODE_OFF_UPTIME_MS(s0); lw t2, 0(sp); sub t1, t1, t2
    li      t2, COMP_FRAME_OUT;           sb t2, 0(t0)
    li      t2, 9;                        sb t2, 1(t0)
    sb      zero, 2(t0)
    li      t2, PUSH_CODE_SEND_CONFIRMED; sb t2, 3(t0)
    sb      s6, 4(t0); srli t2, s6, 8; sb t2, 5(t0); srli t2, s6, 16; sb t2, 6(t0); srli t2, s6, 24; sb t2, 7(t0)
    sb      t1, 8(t0); srli t2, t1, 8; sb t2, 9(t0); srli t2, t1, 16; sb t2, 10(t0); srli t2, t1, 24; sb t2, 11(t0)
    li      a0, 12; j .Lrx_ret

/* --- REQ (0x00) --- */
.Lrx_req:
    mv      a0, sp; li a1, 5; call _rx_decrypt_peer_dg
    li      t0, 5; blt a0, t0, .Lrx_none
    mv      s8, a0; addi s7, sp, 64
    lbu     t0, 4(s7)
    li      t1, REQ_TYPE_GET_TELEMETRY; beq t0, t1, .Lrx_rq_tl
    li      t1, MCRS_OPCODE;            beq t0, t1, .Lrx_rq_mcrs
    j       .Lrx_none
.Lrx_rq_tl:
    .weak hal_sensors_poll_lpp
    la      t0, g_comp_telem_modes; lbu t0, 0(t0); andi t0, t0, 3; beqz t0, .Lrx_none
    li      t1, 6; bltu s8, t1, 1f; lbu t0, 5(s7); andi t0, t0, 1; bnez t0, .Lrx_none
1:  addi    s6, sp, 248
    lw      t0, 0(s7); sw t0, 0(s6)
    li      t0, 1; sb t0, 4(s6); li t0, 116; sb t0, 5(s6)
    lhu     t0, NODE_OFF_BATT_MV(s0); addi t0, t0, 5; li t1, 10; divu t0, t0, t1
    srli    t1, t0, 8; sb t1, 6(s6); sb t0, 7(s6)
    li      a3, 8
    lbu     t0, NODE_OFF_TEMP_VALID(s0)
    beqz    t0, 2f
    li      t0, 1;               sb t0, 8(s6)
    li      t0, LPP_TEMPERATURE; sb t0, 9(s6)
    lhu     t0, NODE_OFF_TEMP_DC(s0)
    srli    t1, t0, 8;           sb t1, 10(s6)
    sb      t0, 11(s6)
    li      a3, 12
2:  la      t0, hal_sensors_poll_lpp
    beqz    t0, 3f
    addi    a0, s6, 4
    li      a1, 140
    addi    a2, a3, -4
    jalr    ra, t0, 0
    addi    a3, a0, 4
3:  mv      a0, sp; li a1, MC_PT_RESPONSE; mv a2, s6; call _rx_build_return_pkt
    j       .Lrx_none
.Lrx_rq_mcrs:
    li      t0, 6
    bltu    s8, t0, .Lrx_none
    lbu     t0, 5(s7)
    li      t1, MCRS_SUB_INFO
    bne     t0, t1, .Lrx_none
    la      t0, mc_mcrs_handle_cmd
    beqz    t0, .Lrx_none
    addi    s6, sp, 248
    lw      t1, 0(s7)
    sw      t1, 0(s6)
    mv      a0, s0
    addi    a1, s7, 4
    li      a2, 2
    addi    a3, s6, 4
    li      a4, 64
    jalr    ra, t0, 0
    li      t0, 2
    bltu    a0, t0, .Lrx_none
    lbu     t0, 4(s6)
    li      t1, MCRS_OPCODE
    bne     t0, t1, .Lrx_none
    /* Strip leading 0x70 opcode byte: reply = [sender_ts(4 LE), subcmd, ...body] */
    addi    t2, a0, -1
    li      t3, 0
1:  bgeu    t3, t2, 2f
    addi    t4, s6, 5
    add     t4, t4, t3
    lbu     t5, 0(t4)
    addi    t4, s6, 4
    add     t4, t4, t3
    sb      t5, 0(t4)
    addi    t3, t3, 1
    j       1b
2:  addi    a3, t2, 4
    mv      a0, sp
    li      a1, MC_PT_RESPONSE
    mv      a2, s6
    call    _rx_build_return_pkt
    j       .Lrx_none

/* --- RESPONSE (0x01) --- */
.Lrx_response:
    mv      a0, s0; mv a1, s1; call mc_companion_ota_check_rx
    bnez    a0, .Lrx_none
    mv      a0, sp; li a1, 4; call _rx_decrypt_peer_dg
    li      t0, 4; blt a0, t0, .Lrx_none
    addi    a1, sp, 64; mv a2, a0
.Lrx_handle_resp:
    mv      s7, a1; mv s8, a2
    mv      a0, s7; call .Lcomp_get32_le; mv s9, a0
    addi    a0, sp, 32; call .Lcomp_get32_le; mv s10, a0
    lw      s6, 432(sp); beqz s6, .Lrx_none

    la      t0, g_comp_pending_login; lw t1, 0(t0)
    beqz    t1, .Lrx_rsp_st; bne t1, s10, .Lrx_rsp_st
    sw      zero, 0(t0)
    li      t0, 6; bltu s8, t0, 1f
    lbu     t0, 4(s7); li t1, 'O'; bne t0, t1, 1f
    lbu     t0, 5(s7); li t1, 'K'; bne t0, t1, 1f
    mv      a0, sp; call _rx_record_conn
    li      t0, COMP_FRAME_OUT;          sb t0, 0(s6)
    li      t0, 8;                       sb t0, 1(s6)
    sb      zero, 2(s6)
    li      t0, PUSH_CODE_LOGIN_SUCCESS; sb t0, 3(s6)
    sb      zero, 4(s6)
    li      t0, 0; li t1, 6
0:  addi    t2, sp, 32; add t2, t2, t0; lbu t2, 0(t2); addi t3, s6, 5; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 0b
    li      a0, 11; j .Lrx_ret
1:  li      t0, 5; bltu s8, t0, .Lrx_rsp_lfail
    lbu     t0, 4(s7); bnez t0, .Lrx_rsp_lfail
    mv      a0, sp; call _rx_record_conn
    li      t0, COMP_FRAME_OUT;          sb t0, 0(s6)
    li      t0, 14;                      sb t0, 1(s6)
    sb      zero, 2(s6)
    li      t0, PUSH_CODE_LOGIN_SUCCESS; sb t0, 3(s6)
    li      t0, 0; li t1, 7; bltu s8, t1, 11f; lbu t0, 6(s7)
11: sb      t0, 4(s6)
    li      t0, 0; li t1, 6
12: addi    t2, sp, 32; add t2, t2, t0; lbu t2, 0(t2); addi t3, s6, 5; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 12b
    sb      s9, 11(s6); srli t0, s9, 8; sb t0, 12(s6); srli t0, s9, 16; sb t0, 13(s6); srli t0, s9, 24; sb t0, 14(s6)
    li      t0, 0; li t1, 8;  bltu s8, t1, 13f; lbu t0, 7(s7)
13: sb      t0, 15(s6)
    li      t0, 0; li t1, 13; bltu s8, t1, 14f; lbu t0, 12(s7)
14: sb      t0, 16(s6)
    li      a0, 17; j .Lrx_ret
.Lrx_rsp_lfail:
    li      t0, COMP_FRAME_OUT;       sb t0, 0(s6)
    li      t0, 8;                    sb t0, 1(s6)
    sb      zero, 2(s6)
    li      t0, PUSH_CODE_LOGIN_FAIL; sb t0, 3(s6)
    sb      zero, 4(s6)
    li      t0, 0; li t1, 6
15: addi    t2, sp, 32; add t2, t2, t0; lbu t2, 0(t2); addi t3, s6, 5; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 15b
    li      a0, 11; j .Lrx_ret

.Lrx_rsp_st:
    li      t0, 5; bltu s8, t0, .Lrx_rsp_bin
    la      t0, g_comp_pending_status; lw t1, 0(t0)
    beqz    t1, .Lrx_rsp_tl; bne t1, s10, .Lrx_rsp_tl
    sw      zero, 0(t0); li t4, PUSH_CODE_STATUS_RESPONSE; j .Lrx_rsp_pfx6
.Lrx_rsp_tl:
    la      t0, g_comp_pending_telem; lw t1, 0(t0)
    beqz    t1, .Lrx_rsp_rq; bne t1, s9, .Lrx_rsp_rq
    sw      zero, 0(t0); li t4, PUSH_CODE_TELEMETRY_RESPONSE
.Lrx_rsp_pfx6:
    addi    t2, s8, -4; li t0, 168; bleu t2, t0, 1f; mv t2, t0
1:  addi    t0, t2, 8
    li      t1, COMP_FRAME_OUT; sb t1, 0(s6)
    sb      t0, 1(s6); sb zero, 2(s6); sb t4, 3(s6); sb zero, 4(s6)
    li      t0, 0; li t1, 6
2:  addi    t3, sp, 32; add t3, t3, t0; lbu t3, 0(t3); addi t5, s6, 5; add t5, t5, t0; sb t3, 0(t5); addi t0, t0, 1; bltu t0, t1, 2b
    li      t0, 0
3:  bgeu    t0, t2, 4f
    addi    t3, s7, 4; add t3, t3, t0; lbu t3, 0(t3); addi t5, s6, 11; add t5, t5, t0; sb t3, 0(t5); addi t0, t0, 1; j 3b
4:  addi    a0, t2, 11; j .Lrx_ret
.Lrx_rsp_rq:
    la      t0, g_comp_pending_req; lw t1, 0(t0); bne t1, s9, .Lrx_rsp_bin; sw zero, 0(t0)
.Lrx_rsp_bin:
    li      t0, 174; bleu s8, t0, 1f; mv s8, t0
1:  addi    t0, s8, 2
    li      t1, COMP_FRAME_OUT;            sb t1, 0(s6)
    sb      t0, 1(s6); sb zero, 2(s6)
    li      t1, PUSH_CODE_BINARY_RESPONSE; sb t1, 3(s6)
    sb      zero, 4(s6)
    li      t0, 0
2:  bgeu    t0, s8, 3f
    add     t3, s7, t0; lbu t3, 0(t3); addi t5, s6, 5; add t5, t5, t0; sb t3, 0(t5); addi t0, t0, 1; j 2b
3:  addi    a0, s8, 5; j .Lrx_ret

/* --- PATH (0x08) --- */
.Lrx_path:
    mv      a0, sp; li a1, 2; call _rx_decrypt_peer_dg
    li      t0, 2; blt a0, t0, .Lrx_none
    mv      s8, a0; addi s7, sp, 64
    lbu     s9, 0(s7); mv a0, s9; call _cmp_path_bytes
    beqz    a1, .Lrx_none
    mv      s10, a0                     /* out_bytes */
    addi    s11, s10, 1                 /* k */
    bgeu    s11, s8, .Lrx_none

    add     t0, s7, s11; lbu t0, 0(t0); andi t0, t0, 15
    li      t1, MC_PT_RESPONSE; bne t0, t1, .Lrx_path_store
    addi    t0, s11, 5; bgtu t0, s8, .Lrx_path_store
    la      t0, g_comp_pending_disc; lw t1, 0(t0); beqz t1, .Lrx_path_store
    add     a0, s7, s11; addi a0, a0, 1; call .Lcomp_get32_le
    la      t0, g_comp_pending_disc; lw t1, 0(t0); bne a0, t1, .Lrx_path_store
    sw      zero, 0(t0)
    lw      s6, 432(sp); beqz s6, .Lrx_none
    lbu     a0, PKT_OFF_PATH_LEN(s1); call _cmp_path_bytes
    beqz    a1, .Lrx_none
    mv      t2, a0                      /* in_bytes */
    li      t0, COMP_FRAME_OUT;             sb t0, 0(s6)
    add     t0, s10, t2; addi t0, t0, 10;   sb t0, 1(s6)
    sb      zero, 2(s6)
    li      t0, PUSH_CODE_PATH_DISCOVERY_RESP; sb t0, 3(s6)
    sb      zero, 4(s6)
    li      t0, 0; li t1, 6
1:  addi    t3, sp, 32; add t3, t3, t0; lbu t3, 0(t3); addi t4, s6, 5; add t4, t4, t0; sb t3, 0(t4); addi t0, t0, 1; bltu t0, t1, 1b
    sb      s9, 11(s6)
    li      t0, 0
2:  bgeu    t0, s10, 3f
    addi    t3, s7, 1; add t3, t3, t0; lbu t3, 0(t3); addi t4, s6, 12; add t4, t4, t0; sb t3, 0(t4); addi t0, t0, 1; j 2b
3:  addi    t4, s6, 12; add t4, t4, s10
    lbu     t0, PKT_OFF_PATH_LEN(s1); sb t0, 0(t4); addi t4, t4, 1
    li      t0, 0
4:  bgeu    t0, t2, 5f
    addi    t3, s1, PKT_OFF_PATH; add t3, t3, t0; lbu t3, 0(t3); sb t3, 0(t4); addi t4, t4, 1; addi t0, t0, 1; j 4b
5:  sub     a0, t4, s6; j .Lrx_ret

.Lrx_path_store:
    lw      t0, 472(sp); beqz t0, .Lrx_path_extra
    sb      s9, 66(t0)
    lw      t1, NODE_OFF_RTC_SEC(s0); sw t1, 136(t0)
    li      t1, 0
1:  bgeu    t1, s10, .Lrx_path_extra
    addi    t2, s7, 1; add t2, t2, t1; lbu t2, 0(t2); addi t3, t0, 68; add t3, t3, t1; sb t2, 0(t3); addi t1, t1, 1; j 1b
.Lrx_path_extra:
    add     t0, s7, s11; lbu t0, 0(t0); andi t0, t0, 15
    li      t1, MC_PT_ACK;      beq t0, t1, .Lrx_path_ack
    li      t1, MC_PT_RESPONSE; beq t0, t1, .Lrx_path_rsp
    j       .Lrx_path_upd
.Lrx_path_ack:
    addi    s11, s11, 1; addi t0, s11, 4; bgtu t0, s8, .Lrx_path_upd
    add     a0, s7, s11; call .Lcomp_get32_le; mv s6, a0; j .Lrx_ack_match
.Lrx_path_rsp:
    addi    s11, s11, 1; bgeu s11, s8, .Lrx_path_upd
    add     a1, s7, s11; sub a2, s8, s11; j .Lrx_handle_resp
.Lrx_path_upd:
    lw      t2, 472(sp); beqz t2, .Lrx_none
    lw      t0, 432(sp); beqz t0, .Lrx_none
    li      t1, COMP_FRAME_OUT;         sb t1, 0(t0)
    li      t1, 33;                     sb t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, PUSH_CODE_PATH_UPDATED; sb t1, 3(t0)
    li      t3, 0; li t4, 32
1:  add     t5, t2, t3; lbu t5, 0(t5); addi t6, t0, 4; add t6, t6, t3; sb t5, 0(t6); addi t3, t3, 1; bltu t3, t4, 1b
    li      a0, 36; j .Lrx_ret

/* --- TRACE (0x09), CONTROL (0x0B), RAW_CUSTOM (0x0F) --- */
.Lrx_trace:
    lhu     t0, PKT_OFF_PAYLOAD_LEN(s1); li t1, 9; bltu t0, t1, .Lrx_none
    lw      s6, 432(sp); beqz s6, .Lrx_none
    addi    t2, t0, -9                  /* hash_bytes */
    addi    t3, s1, PKT_OFF_PAYLOAD
    lbu     t4, 8(t3); andi t5, t4, 3; srl t5, t2, t5
    lbu     t6, PKT_OFF_PATH_LEN(s1); bleu t5, t6, 1f; mv t5, t6
1:  add     t0, t2, t5; addi t0, t0, 13
    li      t1, COMP_MAX_FRAME_SIZE; bgtu t0, t1, .Lrx_none
    li      t1, COMP_FRAME_OUT;       sb t1, 0(s6)
    sb      t0, 1(s6); sb zero, 2(s6)
    li      t1, PUSH_CODE_TRACE_DATA; sb t1, 3(s6)
    sb      zero, 4(s6); sb t2, 5(s6); sb t4, 6(s6)
    li      t1, 0; li a4, 8
2:  add     a5, t3, t1; lbu a5, 0(a5); addi a6, s6, 7; add a6, a6, t1; sb a5, 0(a6); addi t1, t1, 1; bltu t1, a4, 2b
    li      t1, 0
3:  bgeu    t1, t2, 4f
    addi    a5, t3, 9; add a5, a5, t1; lbu a5, 0(a5); addi a6, s6, 15; add a6, a6, t1; sb a5, 0(a6); addi t1, t1, 1; j 3b
4:  addi    a6, s6, 15; add a6, a6, t2; li t1, 0
5:  bgeu    t1, t5, 6f
    addi    a5, s1, PKT_OFF_PATH; add a5, a5, t1; lbu a5, 0(a5); sb a5, 0(a6); addi a6, a6, 1; addi t1, t1, 1; j 5b
6:  lbu     a5, PKT_OFF_SNR(s1); sb a5, 0(a6); addi a6, a6, 1
    sub     a0, a6, s6; j .Lrx_ret

.Lrx_control:
    li      t4, PUSH_CODE_CONTROL_DATA; lbu t5, PKT_OFF_PATH_LEN(s1); j .Lrx_cr_com
.Lrx_raw_custom:
    li      t4, PUSH_CODE_RAW_DATA; li t5, 0xFF
.Lrx_cr_com:
    lw      s6, 432(sp); beqz s6, .Lrx_none
    lhu     t2, PKT_OFF_PAYLOAD_LEN(s1); addi t0, t2, 4
    li      t1, COMP_MAX_FRAME_SIZE; bgtu t0, t1, .Lrx_none
    li      t1, COMP_FRAME_OUT; sb t1, 0(s6)
    sb      t0, 1(s6); sb zero, 2(s6); sb t4, 3(s6)
    lbu     t1, PKT_OFF_SNR(s1);  sb t1, 4(s6)
    lbu     t1, PKT_OFF_RSSI(s1); neg t1, t1; sb t1, 5(s6)
    sb      t5, 6(s6)
    li      t0, 0
1:  bgeu    t0, t2, 2f
    addi    t3, s1, PKT_OFF_PAYLOAD; add t3, t3, t0; lbu t3, 0(t3); addi t6, s6, 7; add t6, t6, t0; sb t3, 0(t6); addi t0, t0, 1; j 1b
2:  addi    a0, t2, 7; j .Lrx_ret

.Lrx_emit_msg_waiting:
    lw      t0, 432(sp); beqz t0, .Lrx_none
    li      t1, COMP_FRAME_OUT;        sb t1, 0(t0)
    li      t1, 1;                     sb t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, PUSH_CODE_MSG_WAITING; sb t1, 3(t0)
    li      a0, 4; j .Lrx_ret

.Lrx_none:
    li      a0, 0
.Lrx_ret:
    lw      s11, 636(sp); lw s10, 640(sp); lw s9, 644(sp); lw s8, 648(sp)
    lw      s7,  652(sp); lw s6,  656(sp); lw s5, 660(sp); lw s4, 664(sp)
    lw      s3,  668(sp); lw s2,  672(sp); lw s1, 676(sp); lw s0, 680(sp); lw ra, 684(sp)
    addi    sp, sp, 688
    ret
.size mc_companion_rx_packet, .-mc_companion_rx_packet

/* Internal RX helper: _rx_decrypt_peer_dg(frame_sp=a0, min_dec_len=a1) -> dec_len */
_rx_decrypt_peer_dg:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s2, 40(sp); sw s3, 36(sp); sw s4, 32(sp); sw s5, 28(sp); sw s6, 24(sp); sw s7, 20(sp)
    mv      s2, a0; mv s3, a1
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1); li t0, 20; bltu s4, t0, .Lrdpd_miss
    lbu     t0, (PKT_OFF_PAYLOAD + 0)(s1); lbu t1, NODE_OFF_PUB_KEY(s0); bne t0, t1, .Lrdpd_miss
    lbu     s5, (PKT_OFF_PAYLOAD + 1)(s1)
    la      t0, g_comp_contact_cnt; lw s6, 0(t0)
    lw      t1, NODE_OFF_NEIGHBOR_COUNT(s0); li t2, NEIGHBOR_MAX; bleu t1, t2, 1f; mv t1, t2
1:  add     s7, s6, t1; li t0, 0
.Lrdpd_lp:
    bgeu    t0, s7, .Lrdpd_miss
    sw      t0, 12(sp)
    bgeu    t0, s6, .Lrdpd_nbr
    li      t1, COMP_CONT_STRIDE; mul t1, t0, t1; la t2, g_comp_contacts; add t2, t2, t1
    lbu     t3, 0(t2); bne t3, s5, .Lrdpd_nx
    sw      t2, 472(s2); j .Lrdpd_try
.Lrdpd_nbr:
    sw      zero, 472(s2)
    sub     t1, t0, s6; li t2, NEIGHBOR_STRIDE; mul t1, t1, t2; addi t2, s0, NODE_OFF_NEIGHBORS; add t2, t2, t1
    lbu     t3, 0(t2); bne t3, s5, .Lrdpd_nx
.Lrdpd_try:
    li      t1, 0
    li      t3, 32
    li      t6, 0
2:  add     t4, t2, t1
    lbu     t4, 0(t4)
    or      t6, t6, t4
    addi    t5, s2, 32
    add     t5, t5, t1
    sb      t4, 0(t5)
    addi    t1, t1, 1
    bltu    t1, t3, 2b
    /* v1.19 (#3639): skip empty/all-zero pub_key slot (prevent null-key ECDH sink) */
    beqz    t6, .Lrdpd_nx
    addi    a0, s0, NODE_OFF_PRV_KEY; addi a1, s2, 32; mv a2, s2; call mc_ed25519_key_exchange
    beqz    a0, .Lrdpd_nx
    mv      a0, s2; addi a1, s2, 64; addi a2, s1, (PKT_OFF_PAYLOAD + 2); addi a3, s4, -2; call mc_mac_then_decrypt
    blt     a0, s3, .Lrdpd_nx
    mv      s4, a0
    lw      t2, 472(s2); beqz t2, .Lrdpd_hex
    lbu     t0, 32(t2); beqz t0, .Lrdpd_hex
    li      t0, 0; li t1, 32
3:  addi    t3, t2, 32; add t3, t3, t0; lbu t3, 0(t3); addi t4, s2, 440; add t4, t4, t0; sb t3, 0(t4); addi t0, t0, 1; bltu t0, t1, 3b
    mv      a0, s4; j .Lrdpd_out
.Lrdpd_hex:
    addi    a0, s2, 32; addi a1, s2, 440; call _cmp_fmt_short_hex; mv a0, s4; j .Lrdpd_out
.Lrdpd_nx:
    lw      t0, 12(sp); addi t0, t0, 1; j .Lrdpd_lp
.Lrdpd_miss:
    li      a0, 0
.Lrdpd_out:
    lw      s7, 20(sp); lw s6, 24(sp); lw s5, 28(sp); lw s4, 32(sp); lw s3, 36(sp); lw s2, 40(sp); lw ra, 44(sp)
    addi    sp, sp, 48
    ret

_rx_record_conn:
    addi    a4, a0, 32
    la      t0, g_comp_conn_cnt; lw t1, 0(t0); la t2, g_comp_conns; li t3, 0
1:  bgeu    t3, t1, 3f
    li      t4, 0; li t5, 32
2:  add     t6, a4, t4; lbu t6, 0(t6); add a5, t2, t4; lbu a5, 0(a5); bne t6, a5, 22f
    addi    t4, t4, 1; bltu t4, t5, 2b; j 5f
22: addi    t2, t2, COMP_CONN_STRIDE; addi t3, t3, 1; j 1b
3:  li      t4, COMP_MAX_CONNS; bgeu t1, t4, 4f; addi t3, t1, 1; sw t3, 0(t0); j 5f
4:  la      t2, g_comp_conns
5:  li      t4, 0; li t5, 32
6:  add     t6, a4, t4; lbu t6, 0(t6); add a5, t2, t4; sb t6, 0(a5); addi t4, t4, 1; bltu t4, t5, 6b
    li      t4, 1; sw t4, 32(t2)
    ret

/* _rx_build_return_pkt(frame_sp=a0, extra_type=a1, extra_ptr=a2, extra_len=a3) */
_rx_build_return_pkt:
    addi    sp, sp, -224
    sw      ra, 220(sp); sw s2, 216(sp); sw s3, 212(sp); sw s4, 208(sp); sw s5, 204(sp); sw s6, 200(sp)
    mv      s2, a0; mv s3, a1; mv s4, a2; mv s5, a3
    lw      s6, 436(s2); beqz s6, .Lrbr_out
    sw      zero, 0(s6); sw zero, 4(s6); sw zero, 8(s6)

    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK; li t1, 1; bgtu t0, t1, .Lrbr_non_path
    lw      t0, 472(s2); beqz t0, .Lrbr_non_path
    li      t0, MC_PT_ACK; bne s3, t0, 1f
    lbu     t0, PKT_OFF_PATH_LEN(s1); andi t0, t0, MC_PATH_HASH_COUNT_MASK; beqz t0, .Lrbr_non_path
1:  lbu     a0, PKT_OFF_PATH_LEN(s1); call _cmp_path_bytes
    beqz    a1, .Lrbr_non_path
    add     t0, a0, s5; addi t0, t0, 2; li t1, 160; bgtu t0, t1, .Lrbr_non_path
    lbu     t0, PKT_OFF_PATH_LEN(s1); sb t0, 0(sp)
    li      t0, 0
2:  bgeu    t0, a0, 3f
    addi    t1, s1, PKT_OFF_PATH; add t1, t1, t0; lbu t1, 0(t1); addi t2, sp, 1; add t2, t2, t0; sb t1, 0(t2); addi t0, t0, 1; j 2b
3:  addi    t2, sp, 1; add t2, t2, a0; sb s3, 0(t2); addi t2, t2, 1; li t0, 0
4:  bgeu    t0, s5, 5f
    add     t1, s4, t0; lbu t1, 0(t1); add t3, t2, t0; sb t1, 0(t3); addi t0, t0, 1; j 4b
5:  add     a3, a0, s5; addi a3, a3, 2
    li      t0, ((MC_PT_PATH << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(s6)
    lbu     t0, 32(s2); sb t0, (PKT_OFF_PAYLOAD + 0)(s6)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s6)
    mv      a0, s2; addi a1, s6, (PKT_OFF_PAYLOAD + 2); mv a2, sp; call mc_encrypt_then_mac
    addi    a0, a0, 2; sh a0, PKT_OFF_PAYLOAD_LEN(s6)
    mv      a0, s6; call _cmp_apply_flood_scope; j .Lrbr_mark

.Lrbr_non_path:
    li      t0, MC_PT_ACK; bne s3, t0, .Lrbr_rsp
    li      t0, (MC_PT_ACK << 2); sb t0, PKT_OFF_HEADER(s6)
    sh      s5, PKT_OFF_PAYLOAD_LEN(s6)
    li      t0, 0
1:  bgeu    t0, s5, .Lrbr_route
    add     t1, s4, t0
    lbu     t1, 0(t1)
    addi    t2, s6, PKT_OFF_PAYLOAD
    add     t2, t2, t0
    sb      t1, 0(t2)
    addi    t0, t0, 1
    j       1b
.Lrbr_rsp:
    li      t0, (MC_PT_RESPONSE << 2); sb t0, PKT_OFF_HEADER(s6)
    lbu     t0, 32(s2); sb t0, (PKT_OFF_PAYLOAD + 0)(s6)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s6)
    mv      a0, s2; addi a1, s6, (PKT_OFF_PAYLOAD + 2); mv a2, s4; mv a3, s5; call mc_encrypt_then_mac
    addi    a0, a0, 2; sh a0, PKT_OFF_PAYLOAD_LEN(s6)
.Lrbr_route:
    lw      t2, 472(s2); beqz t2, .Lrbr_flood
    lbu     a0, 66(t2); li t0, OUT_PATH_UNKNOWN; beq a0, t0, .Lrbr_flood
    call    _cmp_path_bytes; beqz a1, .Lrbr_flood
    lw      t2, 472(s2)
    lbu     t0, PKT_OFF_HEADER(s6); ori t0, t0, MC_ROUTE_DIRECT; sb t0, PKT_OFF_HEADER(s6)
    lbu     t0, 66(t2); sb t0, PKT_OFF_PATH_LEN(s6)
    li      t0, 0
1:  bgeu    t0, a0, .Lrbr_mark
    addi    t1, t2, 68; add t1, t1, t0; lbu t1, 0(t1)
    addi    t3, s6, PKT_OFF_PATH; add t3, t3, t0; sb t1, 0(t3); addi t0, t0, 1; j 1b
.Lrbr_flood:
    lbu     t0, PKT_OFF_HEADER(s6); ori t0, t0, MC_ROUTE_FLOOD; sb t0, PKT_OFF_HEADER(s6)
    sb      zero, PKT_OFF_PATH_LEN(s6)
    mv      a0, s6; call _cmp_apply_flood_scope
.Lrbr_mark:
    mv      a0, s0; mv a1, s6; call _cmp_mark_own_pkt
.Lrbr_out:
    lw      s6, 200(sp); lw s5, 204(sp); lw s4, 208(sp); lw s3, 212(sp); lw s2, 216(sp); lw ra, 220(sp)
    addi    sp, sp, 224
    ret

/* Upsert contact from verified MC_PT_ADVERT packet (a0=node, a1=pkt) */
.section .text.mc_companion_upsert_advert, "ax", @progbits
.balign 4
.globl mc_companion_upsert_advert
.type mc_companion_upsert_advert, @function
mc_companion_upsert_advert:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp)
    mv      s0, a0; mv s1, a1
    lhu     s2, PKT_OFF_PAYLOAD_LEN(s1); li t0, 101; bltu s2, t0, .Luadv_out
    addi    t5, s1, PKT_OFF_PAYLOAD
    la      t0, g_comp_contact_cnt; lw t1, 0(t0); la s3, g_comp_contacts; li t2, 0
1:  bgeu    t2, t1, .Luadv_new
    li      t3, 0; li t4, 32
2:  add     t6, t5, t3; lbu t6, 0(t6); add a4, s3, t3; lbu a4, 0(a4); bne t6, a4, 3f
    addi    t3, t3, 1; bltu t3, t4, 2b; j .Luadv_fill
3:  addi    s3, s3, COMP_CONT_STRIDE; addi t2, t2, 1; j 1b
.Luadv_new:
    li      t3, COMP_MAX_CONTACTS; bgeu t1, t3, .Luadv_out
    addi    t1, t1, 1; sw t1, 0(t0)
    li      t3, 0; li t4, COMP_CONT_STRIDE
4:  add     a4, s3, t3; sw zero, 0(a4); addi t3, t3, 4; bltu t3, t4, 4b
    li      t3, 0xFF; sb t3, 66(s3)
    li      t3, 0; li t4, 32
5:  add     t6, t5, t3; lbu t6, 0(t6); add a4, s3, t3; sb t6, 0(a4); addi t3, t3, 1; bltu t3, t4, 5b
.Luadv_fill:
    la      t0, mc_timesync_learn_pub; beqz t0, 6f; addi a0, s1, PKT_OFF_PAYLOAD; jalr ra, t0, 0
6:  addi    a0, s1, (PKT_OFF_PAYLOAD + 32); call .Lcomp_get32_le; sw a0, 132(s3)
    lw      t0, NODE_OFF_RTC_SEC(s0); sw t0, 136(s3)
    addi    t5, s1, PKT_OFF_PAYLOAD
    lbu     t6, 100(t5); andi t0, t6, 15; sb t0, 64(s3)
    li      t3, 101
    andi    t0, t6, MC_ADV_LATLON_MASK; beqz t0, 7f
    addi    t0, t3, 8; bgtu t0, s2, .Luadv_out
    add     a0, t5, t3; call .Lcomp_get32_le; sw a0, 140(s3)
    addi    t5, s1, PKT_OFF_PAYLOAD; add a0, t5, t3; addi a0, a0, 4; call .Lcomp_get32_le; sw a0, 144(s3)
    addi    t5, s1, PKT_OFF_PAYLOAD; lbu t6, 100(t5); li t3, 109
7:  andi    t0, t6, MC_ADV_FEAT1_MASK; beqz t0, 8f; addi t3, t3, 2
8:  andi    t0, t6, MC_ADV_FEAT2_MASK; beqz t0, 9f; addi t3, t3, 2
9:  andi    t0, t6, MC_ADV_NAME_MASK; beqz t0, .Luadv_out
    bgeu    t3, s2, .Luadv_out
    li      t0, 0; li t1, 31
10: bgeu    t3, s2, 11f; bgeu t0, t1, 11f
    add     t2, t5, t3; lbu t2, 0(t2); beqz t2, 11f
    addi    t4, s3, 32; add t4, t4, t0; sb t2, 0(t4); addi t0, t0, 1; addi t3, t3, 1; j 10b
11: addi    t4, s3, 32; add t4, t4, t0; sb zero, 0(t4)
.Luadv_out:
    lw      s3, 12(sp); lw s2, 16(sp); lw s1, 20(sp); lw s0, 24(sp); lw ra, 28(sp)
    addi    sp, sp, 32
    ret
.size mc_companion_upsert_advert, .-mc_companion_upsert_advert
