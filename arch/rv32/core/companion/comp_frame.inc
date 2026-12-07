/* ============================================================================
 * u32 mc_companion_handle_frame(NodeState *node, const u8 *in_frame, u32 in_len,
 *                               u8 *out_frame, u32 out_cap)
 * Register map: s0=node, s1=payload(in+3), s2=plen, s3=out_frame, s4=cursor(3+), s5=out_cap.
 * ============================================================================ */
.section .text.mc_companion_handle_frame, "ax", @progbits
.balign 4
.globl mc_companion_handle_frame
.type mc_companion_handle_frame, @function
mc_companion_handle_frame:
    beqz    a0, .Lcomp_zero_ret
    beqz    a1, .Lcomp_zero_ret
    beqz    a3, .Lcomp_zero_ret
    li      t0, 4
    bltu    a2, t0, .Lcomp_zero_ret
    bltu    a4, t0, .Lcomp_zero_ret

    lbu     t0, 0(a1)
    li      t1, COMP_FRAME_IN
    bne     t0, t1, .Lcomp_zero_ret

    lbu     t0, 1(a1)
    lbu     t1, 2(a1)
    slli    t1, t1, 8
    or      t0, t0, t1
    beqz    t0, .Lcomp_zero_ret
    li      t1, COMP_MAX_FRAME_SIZE
    bgtu    t0, t1, .Lcomp_zero_ret
    addi    t1, t0, 3
    bgtu    t1, a2, .Lcomp_zero_ret

    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)
    sw      s7, 12(sp)

    mv      s0, a0                      /* node */
    addi    s1, a1, 3                   /* payload ptr */
    mv      s2, t0                      /* plen */
    mv      s3, a3                      /* out_frame */
    li      s4, 3                       /* write cursor */
    mv      s5, a4                      /* out_cap */

    call    mc_companion_init_channels

    lbu     t0, 0(s1)
    li      t1, CMD_APP_START;              beq t0, t1, .Lcmd_app_start
    li      t1, CMD_SEND_TXT_MSG;           beq t0, t1, .Lcmd_send_txt
    li      t1, CMD_SEND_CHANNEL_TXT_MSG;   beq t0, t1, .Lcmd_send_chan_txt
    li      t1, CMD_SEND_CHANNEL_DATA;      beq t0, t1, .Lcmd_send_chan_data
    li      t1, CMD_GET_CONTACTS;           beq t0, t1, .Lcmd_get_contacts
    li      t1, CMD_GET_DEVICE_TIME;        beq t0, t1, .Lcmd_get_time
    li      t1, CMD_SET_DEVICE_TIME;        beq t0, t1, .Lcmd_set_time
    li      t1, CMD_SEND_SELF_ADVERT;       beq t0, t1, .Lcmd_send_advert
    li      t1, CMD_SET_ADVERT_NAME;        beq t0, t1, .Lcmd_set_name
    li      t1, CMD_ADD_UPDATE_CONTACT;     beq t0, t1, .Lcmd_add_contact
    li      t1, CMD_SYNC_NEXT_MESSAGE;      beq t0, t1, .Lcmd_sync_msg
    li      t1, CMD_SET_RADIO_PARAMS;       beq t0, t1, .Lcmd_set_radio
    li      t1, CMD_SET_RADIO_TX_POWER;     beq t0, t1, .Lcmd_set_tx_power
    li      t1, CMD_RESET_PATH;             beq t0, t1, .Lcmd_reset_path
    li      t1, CMD_SET_ADVERT_LATLON;      beq t0, t1, .Lcmd_set_latlon
    li      t1, CMD_REMOVE_CONTACT;         beq t0, t1, .Lcmd_rem_contact
    li      t1, CMD_SHARE_CONTACT;          beq t0, t1, .Lcmd_share_contact
    li      t1, CMD_EXPORT_CONTACT;         beq t0, t1, .Lcmd_export_contact
    li      t1, CMD_IMPORT_CONTACT;         beq t0, t1, .Lcmd_import_contact
    li      t1, CMD_REBOOT;                 beq t0, t1, .Lcmd_do_reboot
    li      t1, CMD_GET_BATT_AND_STORAGE;   beq t0, t1, .Lcmd_get_batt
    li      t1, CMD_SET_TUNING_PARAMS;      beq t0, t1, .Lcmd_set_tuning
    li      t1, CMD_DEVICE_QUERY;           beq t0, t1, .Lcmd_device_query
    li      t1, CMD_EXPORT_PRIVATE_KEY;     beq t0, t1, .Lcmd_export_prv
    li      t1, CMD_IMPORT_PRIVATE_KEY;     beq t0, t1, .Lcmd_import_prv
    li      t1, CMD_SEND_RAW_DATA;          beq t0, t1, .Lcmd_send_raw_data
    li      t1, CMD_SEND_LOGIN;             beq t0, t1, .Lcmd_send_login
    li      t1, CMD_SEND_STATUS_REQ;        beq t0, t1, .Lcmd_send_status_req
    li      t1, CMD_HAS_CONNECTION;         beq t0, t1, .Lcmd_has_conn
    li      t1, CMD_LOGOUT;                 beq t0, t1, .Lcmd_logout
    li      t1, CMD_GET_CONTACT_BY_KEY;     beq t0, t1, .Lcmd_get_contact_key
    li      t1, CMD_GET_CHANNEL;            beq t0, t1, .Lcmd_get_channel
    li      t1, CMD_SET_CHANNEL;            beq t0, t1, .Lcmd_set_channel
    li      t1, CMD_SIGN_START;             beq t0, t1, .Lcmd_sign_start
    li      t1, CMD_SIGN_DATA;              beq t0, t1, .Lcmd_sign_data
    li      t1, CMD_SIGN_FINISH;            beq t0, t1, .Lcmd_sign_finish
    li      t1, CMD_SEND_TRACE_PATH;        beq t0, t1, .Lcmd_send_trace
    li      t1, CMD_SET_DEVICE_PIN;         beq t0, t1, .Lcmd_set_pin
    li      t1, CMD_SET_OTHER_PARAMS;       beq t0, t1, .Lcmd_set_other_params
    li      t1, CMD_SEND_TELEMETRY_REQ;     beq t0, t1, .Lcmd_send_telem
    li      t1, CMD_GET_CUSTOM_VARS;        beq t0, t1, .Lcmd_get_custom_vars
    li      t1, CMD_SET_CUSTOM_VAR;         beq t0, t1, .Lcmd_set_custom_var
    li      t1, CMD_GET_ADVERT_PATH;        beq t0, t1, .Lcmd_get_adv_path
    li      t1, CMD_GET_TUNING_PARAMS;      beq t0, t1, .Lcmd_get_tuning
    li      t1, CMD_SEND_BINARY_REQ;        beq t0, t1, .Lcmd_send_bin_req
    li      t1, CMD_FACTORY_RESET;          beq t0, t1, .Lcmd_factory_reset
    li      t1, CMD_SEND_PATH_DISCOVERY_REQ; beq t0, t1, .Lcmd_send_path_disc
    li      t1, CMD_SET_FLOOD_SCOPE_KEY;    beq t0, t1, .Lcmd_set_scope_key
    li      t1, CMD_SEND_CONTROL_DATA;      beq t0, t1, .Lcmd_send_ctrl_data
    li      t1, CMD_GET_STATS;              beq t0, t1, .Lcmd_get_stats
    li      t1, CMD_SEND_ANON_REQ;          beq t0, t1, .Lcmd_send_anon_req
    li      t1, CMD_SET_AUTOADD_CONFIG;     beq t0, t1, .Lcmd_set_autoadd
    li      t1, CMD_GET_AUTOADD_CONFIG;     beq t0, t1, .Lcmd_get_autoadd
    li      t1, CMD_GET_ALLOWED_REPEAT_FREQ; beq t0, t1, .Lcmd_get_repeat_freq
    li      t1, CMD_SET_PATH_HASH_MODE;     beq t0, t1, .Lcmd_set_hash_mode
    li      t1, CMD_SET_DEFAULT_FLOOD_SCOPE; beq t0, t1, .Lcmd_set_flood_scope
    li      t1, CMD_GET_DEFAULT_FLOOD_SCOPE; beq t0, t1, .Lcmd_get_flood_scope
    li      t1, CMD_SEND_RAW_PACKET;        beq t0, t1, .Lcmd_send_raw_pkt
    li      t1, CMD_RUN_CLI_COMMAND;        beq t0, t1, .Lcmd_cli_cmd
    li      t1, MCRS_OPCODE;                beq t0, t1, .Lcmd_mcrs

.Lcomp_err_unsup:
    li      a0, RESP_CODE_ERR; call .Lcomp_put8
    li      a0, COMP_ERR_UNSUPPORTED; call .Lcomp_put8
    j       .Lcomp_finalize

/* --- CMD_APP_START (1) -> RESP_CODE_SELF_INFO (5) --- */
.Lcmd_app_start:
    la      t0, g_comp_contact_iter; sw zero, 0(t0)
    li      a0, RESP_CODE_SELF_INFO; call .Lcomp_put8
    lbu     a0, NODE_OFF_ROLE(s0)
    bnez    a0, 1f; li a0, MC_ADV_TYPE_CHAT
1:  call    .Lcomp_put8
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0); call .Lcomp_put8
    li      a0, 22; call .Lcomp_put8
    addi    a0, s0, NODE_OFF_PUB_KEY; li a1, MC_PUB_KEY_SIZE; call .Lcomp_put_bytes
    lw      a0, NODE_OFF_LAT(s0); call .Lcomp_put32_le
    lw      a0, NODE_OFF_LON(s0); call .Lcomp_put32_le
    la      t0, g_comp_multi_acks;  lbu a0, 0(t0); call .Lcomp_put8
    la      t0, g_comp_loc_policy;  lbu a0, 0(t0); call .Lcomp_put8
    la      t0, g_comp_telem_modes; lbu a0, 0(t0); call .Lcomp_put8
    la      t0, g_comp_manual_add;  lbu a0, 0(t0); call .Lcomp_put8
    lw      a0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 1000; divu a0, a0, t0; call .Lcomp_put32_le
    lw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0); call .Lcomp_put32_le
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0); call .Lcomp_put8
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0); call .Lcomp_put8
    addi    t0, s0, NODE_OFF_NAME
    li      t1, 0; li t2, 31
2:  bgeu    t1, t2, 3f
    add     t3, t0, t1; lbu t4, 0(t3); beqz t4, 3f
    addi    t1, t1, 1; j 2b
3:  mv      a0, t0; mv a1, t1; call .Lcomp_put_bytes
    j       .Lcomp_finalize

/* --- CMD_DEVICE_QUERY (22) -> RESP_CODE_DEVICE_INFO (13) --- */
.Lcmd_device_query:
    li      t0, 2; bltu s2, t0, 1f
    lbu     t0, 1(s1); la t1, g_comp_app_ver; sw t0, 0(t1)
1:  li      a0, RESP_CODE_DEVICE_INFO; call .Lcomp_put8
    li      a0, COMP_FW_VER_CODE;      call .Lcomp_put8
    li      a0, (COMP_MAX_CONTACTS / 2); call .Lcomp_put8
    li      a0, COMP_MAX_CHANNELS;     call .Lcomp_put8
    la      t0, g_comp_ble_pin; lw a0, 0(t0); call .Lcomp_put32_le
    la      a0, .Lcomp_build_date; li a1, 12; call .Lcomp_put_padded
    la      a0, .Lcomp_mfr;        li a1, 40; call .Lcomp_put_padded
    la      a0, .Lcomp_fw_ver;     li a1, 20; call .Lcomp_put_padded
    lhu     a0, NODE_OFF_FLAGS(s0); andi a0, a0, 1; call .Lcomp_put8
    la      t0, g_comp_hash_mode; lbu a0, 0(t0); call .Lcomp_put8
    j       .Lcomp_finalize

/* --- CMD_SEND_CHANNEL_TXT_MSG (3): [3, txt_type(0), chan_idx, ts4, text...] --- */
.Lcmd_send_chan_txt:
    li      t0, 7; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); bnez t0, .Lcomp_err_unsup
    lbu     t1, 2(s1); li t0, COMP_MAX_CHANNELS; bgeu t1, t0, .Lcomp_err_notfound
    li      t0, COMP_CHAN_STRIDE; mul t1, t1, t0; la s6, g_comp_channels; add s6, s6, t1
    lbu     t0, 0(s6); beqz t0, .Lcomp_err_notfound

    addi    sp, sp, -192
    addi    a0, s1, 3; call .Lcomp_get32_le
    bnez    a0, 1f; lw a0, NODE_OFF_RTC_SEC(s0)
1:  sb      a0, 0(sp); srli t0, a0, 8; sb t0, 1(sp)
    srli    t0, a0, 16; sb t0, 2(sp); srli t0, a0, 24; sb t0, 3(sp)
    sb      zero, 4(sp)

    li      t2, 5
    addi    t0, s0, NODE_OFF_NAME
2:  li      t3, 36; bgeu t2, t3, 3f
    lbu     t1, 0(t0); beqz t1, 3f
    add     t3, sp, t2; sb t1, 0(t3); addi t2, t2, 1; addi t0, t0, 1; j 2b
3:  add     t3, sp, t2; li t1, ':'; sb t1, 0(t3); li t1, ' '; sb t1, 1(t3); addi t2, t2, 2
    li      t0, 7
4:  bgeu    t0, s2, 5f
    li      t3, 165; bgeu t2, t3, 5f
    add     t1, s1, t0; lbu t1, 0(t1); beqz t1, 5f
    add     t3, sp, t2; sb t1, 0(t3); addi t2, t2, 1; addi t0, t0, 1; j 4b
5:  la      s7, g_comp_tx_pkt
    sw      zero, 0(s7); sw zero, 4(s7); sw zero, 8(s7)
    li      t0, ((MC_PT_GRP_TXT << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(s7)
    sb      zero, PKT_OFF_PATH_LEN(s7)
    lbu     t0, 1(s6); sb t0, PKT_OFF_PAYLOAD(s7)
    addi    a0, s6, 36
    addi    a1, s7, (PKT_OFF_PAYLOAD + 1)
    mv      a2, sp
    mv      a3, t2
    call    mc_encrypt_then_mac
    addi    a0, a0, 1
    sh      a0, PKT_OFF_PAYLOAD_LEN(s7)
    addi    sp, sp, 192

    mv      a0, s7; call _cmp_apply_flood_scope
    mv      a0, s0; mv a1, s7; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- CMD_SEND_CHANNEL_DATA (62): [62, idx, path_len, opt path..., dt_le16, payload...] --- */
.Lcmd_send_chan_data:
    li      t0, 5; bltu s2, t0, .Lcomp_err_arg
    lbu     s6, 1(s1)                   /* idx */
    lbu     s7, 2(s1)                   /* path_len */
    li      t2, 0                       /* path_bytes */
    li      t0, OUT_PATH_UNKNOWN
    beq     s7, t0, .Lscd_plen_ok
    mv      a0, s7; call _cmp_path_bytes
    beqz    a1, .Lcomp_err_arg
    mv      t2, a0
.Lscd_plen_ok:
    addi    t0, t2, 5
    bltu    s2, t0, .Lcomp_err_arg
    addi    t1, s1, 3; add t1, t1, t2   /* &dt_le16 */
    lbu     t3, 0(t1); lbu t4, 1(t1); slli t4, t4, 8; or t3, t3, t4
    beqz    t3, .Lcomp_err_arg
    sub     t4, s2, t0                  /* payload_len */
    li      t0, MAX_GROUP_DATA_LENGTH
    bgtu    t4, t0, .Lcomp_err_arg
    li      t0, COMP_MAX_CHANNELS
    bgeu    s6, t0, .Lcomp_err_notfound
    li      t0, COMP_CHAN_STRIDE; mul t0, s6, t0; la t5, g_comp_channels; add t5, t5, t0
    lbu     t0, 0(t5); beqz t0, .Lcomp_err_notfound

    /* Build [dt_lo, dt_hi, pay_len, payload...] on stack (192B) */
    addi    sp, sp, -192
    sw      t2, 176(sp)                 /* path_bytes */
    sw      t5, 180(sp)                 /* chan_slot */
    lbu     t0, 0(t1); sb t0, 0(sp)
    lbu     t0, 1(t1); sb t0, 1(sp)
    sb      t4, 2(sp)
    addi    t1, t1, 2                   /* payload src */
    li      t0, 0
1:  bgeu    t0, t4, 2f
    add     t6, t1, t0; lbu t6, 0(t6)
    addi    a4, sp, 3; add a4, a4, t0; sb t6, 0(a4)
    addi    t0, t0, 1; j 1b
2:  la      s6, g_comp_tx_pkt
    sw      zero, 0(s6); sw zero, 4(s6); sw zero, 8(s6)
    lw      t5, 180(sp)
    lbu     t0, 1(t5); sb t0, PKT_OFF_PAYLOAD(s6)
    addi    a0, t5, 36
    addi    a1, s6, (PKT_OFF_PAYLOAD + 1)
    mv      a2, sp
    addi    a3, t4, 3
    call    mc_encrypt_then_mac
    addi    a0, a0, 1
    sh      a0, PKT_OFF_PAYLOAD_LEN(s6)

    lw      t2, 176(sp)
    addi    sp, sp, 192

    li      t0, OUT_PATH_UNKNOWN
    beq     s7, t0, .Lscd_flood
    li      t0, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_DIRECT)
    sb      t0, PKT_OFF_HEADER(s6)
    sb      s7, PKT_OFF_PATH_LEN(s6)
    li      t0, 0
3:  bgeu    t0, t2, .Lscd_mark
    addi    t1, s1, 3; add t1, t1, t0; lbu t1, 0(t1)
    addi    t3, s6, PKT_OFF_PATH; add t3, t3, t0; sb t1, 0(t3)
    addi    t0, t0, 1; j 3b
.Lscd_flood:
    li      t0, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s6)
    sb      zero, PKT_OFF_PATH_LEN(s6)
    mv      a0, s6; call _cmp_apply_flood_scope
.Lscd_mark:
    mv      a0, s0; mv a1, s6; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- CMD_SEND_TXT_MSG (2): [2, txt_type(0/1/3), attempt, ts4, pfx6, text...] --- */
.Lcmd_send_txt:
    li      t0, 14; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1)
    beqz    t0, 1f
    li      t1, MC_TXT_TYPE_CLI_DATA;    beq t0, t1, 1f
    li      t1, MC_TXT_TYPE_CLI_COMMAND; beq t0, t1, 1f
    j       .Lcomp_err_unsup
1:
    /* Stack 416B: 0..31 peer_pub, 32..63 secret32, 64..95 sha_out, 96..263 temp[168],
     * 264..371 sha_ctx[108], 376 slot_ptr, 380 text_len, 384 temp_len, 388 exp_ack */
    addi    sp, sp, -416
    mv      a0, s0
    addi    a1, s1, 7
    li      a2, 6
    mv      a3, sp
    li      a4, 0
    addi    a5, sp, 376
    call    _comp_lookup_peer_slot
    beqz    a0, .Lsnd_txt_nf

    li      t0, 13; li t1, 0
2:  bgeu    t0, s2, 3f
    add     t2, s1, t0; lbu t2, 0(t2); beqz t2, 3f
    addi    t1, t1, 1; addi t0, t0, 1; j 2b
3:  li      t0, 160; bgtu t1, t0, .Lsnd_txt_full
    lbu     t0, 1(s1); bnez t0, 4f
    lbu     t2, 2(s1); li t3, 3; bleu t2, t3, 4f
    li      t0, 158; bgtu t1, t0, .Lsnd_txt_full
4:  sw      t1, 380(sp)

    addi    a0, s0, NODE_OFF_PRV_KEY
    mv      a1, sp
    addi    a2, sp, 32
    call    mc_ed25519_key_exchange
    beqz    a0, .Lsnd_txt_full

    lbu     t0, 1(s1)
    bnez    t0, .Lstx_uniq
    addi    a0, s1, 3; call .Lcomp_get32_le
    bnez    a0, .Lstx_ts
    lw      a0, NODE_OFF_RTC_SEC(s0); j .Lstx_ts
.Lstx_uniq:
    mv      a0, s0; call _cmp_unique_ts
.Lstx_ts:
    addi    t2, sp, 96
    sb      a0, 0(t2); srli t0, a0, 8; sb t0, 1(t2)
    srli    t0, a0, 16; sb t0, 2(t2); srli t0, a0, 24; sb t0, 3(t2)
    lbu     t0, 1(s1); slli t0, t0, 2
    lbu     t1, 2(s1); andi t1, t1, 3; or t0, t0, t1
    sb      t0, 4(t2)

    lw      t3, 380(sp)
    li      t0, 0
5:  bgeu    t0, t3, 6f
    addi    t1, s1, 13; add t1, t1, t0; lbu t1, 0(t1)
    addi    t4, t2, 5;  add t4, t4, t0; sb  t1, 0(t4)
    addi    t0, t0, 1; j 5b
6:  addi    t3, t3, 5
    sw      t3, 384(sp)

    lbu     t0, 1(s1)
    bnez    t0, .Lstx_noack
    addi    a0, sp, 264; call mc_sha256_init
    addi    a0, sp, 264; addi a1, sp, 96; lw a2, 384(sp); call mc_sha256_update
    addi    a0, sp, 264; addi a1, s0, NODE_OFF_PUB_KEY; li a2, 32; call mc_sha256_update
    addi    a0, sp, 264; addi a1, sp, 64; call mc_sha256_final

    lbu     t1, 2(s1); li t2, 3; bleu t1, t2, 7f
    lw      t3, 384(sp); addi t2, sp, 96; add t4, t2, t3
    sb      zero, 0(t4); sb t1, 1(t4); addi t3, t3, 2; sw t3, 384(sp)
7:  addi    a0, sp, 64; call .Lcomp_get32_le
    sw      a0, 388(sp)
    la      t0, mc_ack_table_add; beqz t0, .Lstx_enc
    mv      a1, a0; li a0, 0; lw a2, NODE_OFF_UPTIME_MS(s0); mv a3, sp; jalr ra, t0, 0
    j       .Lstx_enc
.Lstx_noack:
    sw      zero, 388(sp)
.Lstx_enc:
    la      s6, g_comp_tx_pkt
    sw      zero, 0(s6); sw zero, 4(s6); sw zero, 8(s6)
    li      t0, (MC_PT_TXT_MSG << 2); sb t0, PKT_OFF_HEADER(s6)
    lbu     t0, 0(sp); sb t0, (PKT_OFF_PAYLOAD + 0)(s6)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s6)
    addi    a0, sp, 32
    addi    a1, s6, (PKT_OFF_PAYLOAD + 2)
    addi    a2, sp, 96
    lw      a3, 384(sp)
    call    mc_encrypt_then_mac
    addi    a0, a0, 2; sh a0, PKT_OFF_PAYLOAD_LEN(s6)

    mv      a0, s0; mv a1, s6; lw a2, 376(sp); call _cmp_route_to_contact
    mv      s6, a0
    lw      s7, 388(sp)
    addi    sp, sp, 416
    li      a0, RESP_CODE_SENT; call .Lcomp_put8
    mv      a0, s6;             call .Lcomp_put8
    mv      a0, s7;             call .Lcomp_put32_le
    li      a0, 5000;           call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lsnd_txt_nf:
    addi    sp, sp, 416; j .Lcomp_err_notfound
.Lsnd_txt_full:
    addi    sp, sp, 416; j .Lcomp_err_full

/* --- CMD_GET_DEVICE_TIME (5) & CMD_SET_DEVICE_TIME (6) --- */
.Lcmd_get_time:
    li      a0, RESP_CODE_CURR_TIME; call .Lcomp_put8
    lw      a0, NODE_OFF_RTC_SEC(s0); call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_set_time:
    li      t0, 5; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le
    lw      t0, NODE_OFF_RTC_SEC(s0)
    bltu    a0, t0, .Lcomp_err_arg
    sw      a0, NODE_OFF_RTC_SEC(s0)
    la      t0, mc_timesync_note_set; beqz t0, 1f
    mv      a0, s0; li a1, TIME_CLOCK_APPROX; jalr ra, t0, 0
1:  la      t0, g_comp_ts_dirty; li t1, 1; sb t1, 0(t0)
    j       .Lcomp_ok

/* --- CMD_SET_ADVERT_LATLON (14) & CMD_SET_ADVERT_NAME (8) --- */
.Lcmd_set_latlon:
    li      t0, 9; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le; sw a0, NODE_OFF_LAT(s0)
    addi    a0, s1, 5; call .Lcomp_get32_le; sw a0, NODE_OFF_LON(s0)
    j       .Lcomp_ok

.Lcmd_set_name:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    addi    t0, s2, -1; li t1, 31; bleu t0, t1, 1f; mv t0, t1
1:  addi    t2, s1, 1; addi t3, s0, NODE_OFF_NAME
2:  beqz    t0, 3f
    lbu     t4, 0(t2); beqz t4, 3f
    sb      t4, 0(t3); addi t2, t2, 1; addi t3, t3, 1; addi t0, t0, -1; j 2b
3:  sb      zero, 0(t3)
    la      t0, g_comp_name_dirty; li t1, 1; sw t1, 0(t0)
    j       .Lcomp_ok

/* --- CMD_SET_RADIO_PARAMS (11) & CMD_SET_RADIO_TX_POWER (12) --- */
.Lcmd_set_radio:
    li      t0, 11; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le; mv s6, a0
    addi    a0, s1, 5; call .Lcomp_get32_le
    lbu     t2, 9(s1); lbu t3, 10(s1)
    li      t0, 150000;  bltu s6, t0, .Lcomp_err_arg
    li      t0, 2500000; bgtu s6, t0, .Lcomp_err_arg
    li      t0, 7000;    bltu a0, t0, .Lcomp_err_arg
    li      t0, 500000;  bgtu a0, t0, .Lcomp_err_arg
    li      t0, 5;       bltu t2, t0, .Lcomp_err_arg
    li      t0, 12;      bgtu t2, t0, .Lcomp_err_arg
    li      t0, 5;       bltu t3, t0, .Lcomp_err_arg
    li      t0, 8;       bgtu t3, t0, .Lcomp_err_arg
    li      t0, 1000; mul t1, s6, t0
    sw      t1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    sb      t2, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    sb      t3, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    li      t0, 8; li t1, 32; bleu t2, t0, 1f; li t1, 16
1:  sh      t1, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(s0)
    lhu     t0, NODE_OFF_FLAGS(s0); ori t0, t0, NODE_FLAG_RADIO_DIRTY; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

.Lcmd_set_tx_power:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lb      t0, 1(s1)
    li      t1, -9; blt t0, t1, .Lcomp_err_arg
    li      t1, 22; bgt t0, t1, .Lcomp_err_arg
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    lhu     t1, NODE_OFF_FLAGS(s0); ori t1, t1, NODE_FLAG_RADIO_DIRTY; sh t1, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- CMD_SEND_SELF_ADVERT (7): build into g_comp_tx_pkt + set flags --- */
.Lcmd_send_advert:
    li      s6, 0
    li      t0, 2; bltu s2, t0, 1f
    lbu     t0, 1(s1); li t1, 1; bne t0, t1, 1f; li s6, 1
1:  mv      a0, s0; la a1, g_comp_tx_pkt; call mc_advert_build_packet
    la      s7, g_comp_tx_pkt
    beqz    s6, .Lsadv_0hop
    li      t0, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(s7)
    sb      zero, PKT_OFF_PATH_LEN(s7)
    mv      a0, s7; call _cmp_apply_flood_scope
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, (NODE_FLAG_TX_PENDING | NODE_FLAG_ADVERT_PENDING | NODE_FLAG_ADVERT_FLOOD)
    or      t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lsadv_done
.Lsadv_0hop:
    li      t0, ((MC_PT_ADVERT << 2) | MC_ROUTE_DIRECT); sb t0, PKT_OFF_HEADER(s7)
    sb      zero, PKT_OFF_PATH_LEN(s7)
    sh      zero, PKT_OFF_TC0(s7); sh zero, PKT_OFF_TC1(s7)
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, ~NODE_FLAG_ADVERT_FLOOD; and t0, t0, t1
    li      t1, (NODE_FLAG_TX_PENDING | NODE_FLAG_ADVERT_PENDING)
    or      t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
.Lsadv_done:
    mv      a0, s0; mv a1, s7; call _cmp_mark_own_pkt
    j       .Lcomp_ok

/* --- Contacts: GET (4), ADD/UPDATE (9), REMOVE (15), GET_BY_KEY (30), RESET_PATH (13) --- */
.Lcmd_get_contacts:
    li      a0, 0
    li      t0, 5; bltu s2, t0, 1f
    addi    a0, s1, 1; call .Lcomp_get32_le
1:  la      t0, g_comp_contact_since;  sw a0, 0(t0)
    la      t0, g_comp_contact_max_ts; sw zero, 0(t0)
    la      t0, g_comp_contact_iter;   li t1, 1; sw t1, 0(t0)
    li      a0, RESP_CODE_CONTACTS_START; call .Lcomp_put8
    la      t0, g_comp_contact_cnt; lw a0, 0(t0); call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_add_contact:
    li      t0, 36; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_contact_cnt; lw t1, 0(t0)
    la      t2, g_comp_contacts; li t3, 0
.Lac_sc:
    bgeu    t3, t1, .Lac_new
    li      t4, 0; li t5, 32
1:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, t2, t4; lbu a4, 0(a4); bne t6, a4, .Lac_nx
    addi    t4, t4, 1; bltu t4, t5, 1b
    j       .Lac_fill
.Lac_nx:
    addi    t2, t2, COMP_CONT_STRIDE; addi t3, t3, 1; j .Lac_sc
.Lac_new:
    li      t4, COMP_MAX_CONTACTS; bltu t1, t4, 2f
    la      t2, (g_comp_contacts + (COMP_MAX_CONTACTS - 1) * COMP_CONT_STRIDE); j .Lac_z
2:  addi    t1, t1, 1; sw t1, 0(t0)
.Lac_z:
    li      t4, 0; li t5, COMP_CONT_STRIDE
3:  add     a4, t2, t4; sw zero, 0(a4); addi t4, t4, 4; bltu t4, t5, 3b
.Lac_fill:
    li      t4, 0; li t5, 32
4:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6); add a4, t2, t4; sb t6, 0(a4); addi t4, t4, 1; bltu t4, t5, 4b
    lbu     t4, 33(s1); sb t4, 64(t2)
    lbu     t4, 34(s1); sb t4, 65(t2)
    lbu     t4, 35(s1); sb t4, 66(t2)
    li      t0, 100; bltu s2, t0, 6f
    li      t4, 0; li t5, 64
5:  addi    t6, s1, 36; add t6, t6, t4; lbu t6, 0(t6); addi a4, t2, 68; add a4, a4, t4; sb t6, 0(a4); addi t4, t4, 1; bltu t4, t5, 5b
6:  li      t0, 132; bltu s2, t0, 8f
    li      t4, 0; li t5, 31
7:  addi    t6, s1, 100; add t6, t6, t4; lbu t6, 0(t6); addi a4, t2, 32; add a4, a4, t4; sb t6, 0(a4); addi t4, t4, 1; bltu t4, t5, 7b
    sb      zero, 63(t2)
8:  lw      t0, NODE_OFF_RTC_SEC(s0); sw t0, 136(t2)
    j       .Lcomp_ok

.Lcmd_rem_contact:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_contact_cnt; lw t1, 0(t0)
    la      t2, g_comp_contacts; li t3, 0
.Lrc_sc:
    bgeu    t3, t1, .Lcomp_err_notfound
    li      t4, 0; li t5, 32
1:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, t2, t4; lbu a4, 0(a4); bne t6, a4, .Lrc_nx
    addi    t4, t4, 1; bltu t4, t5, 1b
    addi    t1, t1, -1; sw t1, 0(t0)
.Lrc_sh:
    bgeu    t3, t1, .Lcomp_ok
    addi    a4, t2, COMP_CONT_STRIDE
    li      t4, 0; li t5, COMP_CONT_STRIDE
2:  add     t6, a4, t4; lw t6, 0(t6); add a5, t2, t4; sw t6, 0(a5); addi t4, t4, 4; bltu t4, t5, 2b
    mv      t2, a4; addi t3, t3, 1; j .Lrc_sh
.Lrc_nx:
    addi    t2, t2, COMP_CONT_STRIDE; addi t3, t3, 1; j .Lrc_sc

.Lcmd_get_contact_key:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_contact_cnt; lw t1, 0(t0)
    la      s7, g_comp_contacts; li t3, 0
.Lgck_sc:
    bgeu    t3, t1, .Lcomp_err_notfound
    li      t4, 0; li t5, 32
1:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, s7, t4; lbu a4, 0(a4); bne t6, a4, .Lgck_nx
    addi    t4, t4, 1; bltu t4, t5, 1b
    li      a0, RESP_CODE_CONTACT; call .Lcomp_put8
    mv      a0, s7; li a1, 32; call .Lcomp_put_bytes
    lbu     a0, 64(s7); call .Lcomp_put8
    lbu     a0, 65(s7); call .Lcomp_put8
    lbu     a0, 66(s7); call .Lcomp_put8
    addi    a0, s7, 68; li a1, 64; call .Lcomp_put_bytes
    addi    a0, s7, 32; li a1, 32; call .Lcomp_put_bytes
    lw      a0, 132(s7); call .Lcomp_put32_le
    lw      a0, 140(s7); call .Lcomp_put32_le
    lw      a0, 144(s7); call .Lcomp_put32_le
    lw      a0, 136(s7); call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lgck_nx:
    addi    s7, s7, COMP_CONT_STRIDE; addi t3, t3, 1; j .Lgck_sc

.Lcmd_reset_path:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_contact_cnt; lw t1, 0(t0)
    la      t2, g_comp_contacts; li t3, 0
1:  bgeu    t3, t1, .Lcomp_ok
    li      t4, 0; li t5, 32
2:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, t2, t4; lbu a4, 0(a4); bne t6, a4, 3f
    addi    t4, t4, 1; bltu t4, t5, 2b
    li      t4, 0xFF; sb t4, 66(t2); j .Lcomp_ok
3:  addi    t2, t2, COMP_CONT_STRIDE; addi t3, t3, 1; j 1b

/* --- CMD_GET_CHANNEL (31) & CMD_SET_CHANNEL (32) --- */
.Lcmd_get_channel:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     t1, 1(s1); li t0, COMP_MAX_CHANNELS; bgeu t1, t0, .Lcomp_err_notfound
    li      a0, RESP_CODE_CHANNEL_INFO; call .Lcomp_put8
    lbu     a0, 1(s1); call .Lcomp_put8
    lbu     t1, 1(s1); li t2, COMP_CHAN_STRIDE; mul t1, t1, t2; la t0, g_comp_channels; add s6, t0, t1
    addi    a0, s6, 4;  li a1, 32; call .Lcomp_put_padded
    addi    a0, s6, 36; li a1, 16; call .Lcomp_put_bytes
    j       .Lcomp_finalize

.Lcmd_set_channel:
    li      t0, 66; bgeu s2, t0, .Lcomp_err_unsup
    li      t0, 50; bltu s2, t0, .Lcomp_err_arg
    lbu     a0, 1(s1); li t0, COMP_MAX_CHANNELS; bgeu a0, t0, .Lcomp_err_notfound
    addi    a1, s1, 2; addi a2, s1, 34; li a3, 16; call mc_companion_set_channel
    j       .Lcomp_ok

/* --- CMD_SYNC_NEXT_MESSAGE (10) --- */
.Lcmd_sync_msg:
    addi    a0, s3, 3
    call    mc_companion_pop_msg
    beqz    a0, 1f
    addi    s4, a0, 3
    j       .Lcomp_finalize
1:  li      a0, RESP_CODE_NO_MORE_MSGS; call .Lcomp_put8
    j       .Lcomp_finalize

/* --- CMD_GET_BATT_AND_STORAGE (20), PRIVATE_KEY (23/24), REBOOT (19) --- */
.Lcmd_get_batt:
    li      a0, RESP_CODE_BATT_STORAGE; call .Lcomp_put8
    lhu     a0, NODE_OFF_BATT_MV(s0); call .Lcomp_put16_le
    li      a0, 0;  call .Lcomp_put32_le
    li      a0, 64; call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_export_prv:
    li      a0, RESP_CODE_PRIVATE_KEY; call .Lcomp_put8
    addi    a0, s0, NODE_OFF_PRV_KEY; li a1, MC_PRV_KEY_SIZE; call .Lcomp_put_bytes
    j       .Lcomp_finalize

.Lcmd_import_prv:
    li      t0, 65; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); andi t0, t0, 7; bnez t0, .Lcomp_err_arg
    lbu     t0, 32(s1); andi t0, t0, 0xC0; li t1, 0x40; bne t0, t1, .Lcomp_err_arg
    li      t0, 0; li t1, 64
1:  addi    t2, s1, 1; add t2, t2, t0; lbu t2, 0(t2); add t3, s0, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 1b
    addi    a0, s0, NODE_OFF_PRV_KEY; addi a1, s0, NODE_OFF_PUB_KEY; call mc_ed25519_derive_pub
    j       .Lcomp_ok

.Lcmd_do_reboot:
    li      t0, 1; beq s2, t0, .Lcrb_accept
    li      t0, 7; bltu s2, t0, .Lcomp_err_arg
    addi    t0, s1, 1; la t1, .Lcomp_reboot_kw; li t2, 6
1:  lbu     t3, 0(t0); lbu t4, 0(t1); bne t3, t4, .Lcomp_err_arg
    addi    t0, t0, 1; addi t1, t1, 1; addi t2, t2, -1; bnez t2, 1b
.Lcrb_accept:
    lhu     t0, NODE_OFF_FLAGS(s0); ori t0, t0, NODE_FLAG_REBOOT_PENDING; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- SHARE (16), EXPORT (17), IMPORT (18) CONTACT --- */
.Lcmd_share_contact:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    addi    sp, sp, -16
    addi    a0, s1, 1; mv a1, sp; call _cmp_blob_get
    beqz    a0, .Lshc_nf
    mv      a1, a0; lw a0, 0(sp); la a2, g_comp_tx_pkt; call mc_packet_parse
    beqz    a0, .Lshc_nf
    addi    sp, sp, 16
    la      s6, g_comp_tx_pkt
    li      t0, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(s6)
    sb      zero, PKT_OFF_PATH_LEN(s6); sh zero, PKT_OFF_TC0(s6); sh zero, PKT_OFF_TC1(s6)
    mv      a0, s6; call _cmp_apply_flood_scope
    mv      a0, s0; mv a1, s6; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok
.Lshc_nf:
    addi    sp, sp, 16; j .Lcomp_err_notfound

.Lcmd_export_contact:
    li      t0, 33; bltu s2, t0, .Lexp_self
    addi    sp, sp, -16
    addi    a0, s1, 1; mv a1, sp; call _cmp_blob_get
    beqz    a0, .Lexp_nf
    mv      s7, a0
    li      a0, RESP_CODE_EXPORT_CONTACT; call .Lcomp_put8
    lw      a0, 0(sp); mv a1, s7; call .Lcomp_put_bytes
    addi    sp, sp, 16
    j       .Lcomp_finalize
.Lexp_nf:
    addi    sp, sp, 16; j .Lcomp_err_notfound
.Lexp_self:
    addi    sp, sp, -528
    mv      a0, s0; mv a1, sp; call mc_advert_build_packet
    mv      a0, sp; addi a1, sp, 264; call mc_packet_encode
    blez    a0, 1f
    mv      s7, a0
    li      a0, RESP_CODE_EXPORT_CONTACT; call .Lcomp_put8
    addi    a0, sp, 264; mv a1, s7; call .Lcomp_put_bytes
    addi    sp, sp, 528; j .Lcomp_finalize
1:  addi    sp, sp, 528; j .Lcomp_err_notfound

.Lcmd_import_contact:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    addi    sp, sp, -528
    addi    a0, s1, 1; addi a1, s2, -1; mv a2, sp; call mc_packet_parse
    beqz    a0, .Limc_bad
    lbu     t0, PKT_OFF_HEADER(sp); srli t0, t0, MC_PH_TYPE_SHIFT; andi t0, t0, MC_PH_TYPE_MASK
    li      t1, MC_PT_ADVERT; bne t0, t1, .Limc_bad
    mv      a0, sp; call mc_advert_verify_packet
    li      t0, 1; bne a0, t0, .Limc_bad
    li      t0, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(sp)
    sb      zero, PKT_OFF_PATH_LEN(sp); sh zero, PKT_OFF_TC0(sp); sh zero, PKT_OFF_TC1(sp)
    mv      a0, sp; addi a1, sp, 264; call mc_packet_encode
    blez    a0, 1f
    mv      a2, a0; addi a0, sp, PKT_OFF_PAYLOAD; addi a1, sp, 264; call _cmp_blob_put
1:  mv      a0, s0; mv a1, sp; call mc_companion_upsert_advert
    addi    sp, sp, 528; j .Lcomp_ok
.Limc_bad:
    addi    sp, sp, 528; j .Lcomp_err_arg

/* --- CMD_SEND_RAW_DATA (25), CMD_SEND_CONTROL_DATA (55), CMD_SEND_RAW_PACKET (65) --- */
.Lcmd_send_raw_data:
    li      t0, 6; bltu s2, t0, .Lcomp_err_arg
    lbu     s6, 1(s1); mv a0, s6; call _cmp_path_bytes
    beqz    a1, .Lcomp_err_unsup
    addi    t2, a0, 2                   /* payload start */
    addi    t3, t2, 4; bltu s2, t3, .Lcomp_err_arg
    sub     t3, s2, t2; li t4, MC_MAX_PACKET_PAYLOAD; bgtu t3, t4, .Lcomp_err_full
    la      s7, g_comp_tx_pkt
    sw      zero, 0(s7); sw zero, 4(s7); sw zero, 8(s7)
    li      t4, ((MC_PT_RAW_CUSTOM << 2) | MC_ROUTE_DIRECT); sb t4, PKT_OFF_HEADER(s7)
    sb      s6, PKT_OFF_PATH_LEN(s7); sh t3, PKT_OFF_PAYLOAD_LEN(s7)
    li      t4, 0
1:  bgeu    t4, a0, 2f
    addi    t5, s1, 2; add t5, t5, t4; lbu t5, 0(t5)
    addi    t6, s7, PKT_OFF_PATH; add t6, t6, t4; sb t5, 0(t6); addi t4, t4, 1; j 1b
2:  li      t4, 0
3:  bgeu    t4, t3, 4f
    add     t5, s1, t2; add t5, t5, t4; lbu t5, 0(t5)
    addi    t6, s7, PKT_OFF_PAYLOAD; add t6, t6, t4; sb t5, 0(t6); addi t4, t4, 1; j 3b
4:  mv      a0, s0; mv a1, s7; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

.Lcmd_send_ctrl_data:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); andi t0, t0, 0x80; beqz t0, .Lcomp_err_unsup
    addi    t2, s2, -1; li t3, MC_MAX_PACKET_PAYLOAD; bgtu t2, t3, .Lcomp_err_full
    la      s7, g_comp_tx_pkt
    sw      zero, 0(s7); sw zero, 4(s7); sw zero, 8(s7)
    li      t0, ((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT); sb t0, PKT_OFF_HEADER(s7)
    sb      zero, PKT_OFF_PATH_LEN(s7); sh t2, PKT_OFF_PAYLOAD_LEN(s7)
    li      t3, 0
1:  bgeu    t3, t2, 2f
    addi    t4, s1, 1; add t4, t4, t3; lbu t4, 0(t4)
    addi    t5, s7, PKT_OFF_PAYLOAD; add t5, t5, t3; sb t4, 0(t5); addi t3, t3, 1; j 1b
2:  mv      a0, s0; mv a1, s7; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

.Lcmd_send_raw_pkt:
    li      t0, 4; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 2; addi a1, s2, -2; la a2, g_comp_tx_pkt; call mc_packet_parse
    beqz    a0, .Lcomp_err_arg
    mv      a0, s0; la a1, g_comp_tx_pkt; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- HAS_CONNECTION (28) & LOGOUT (29) --- */
.Lcmd_has_conn:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_conn_cnt; lw t1, 0(t0); la t2, g_comp_conns; li t3, 0
1:  bgeu    t3, t1, .Lcomp_err_notfound
    li      t4, 0; li t5, 32
2:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, t2, t4; lbu a4, 0(a4); bne t6, a4, 3f
    addi    t4, t4, 1; bltu t4, t5, 2b
    j       .Lcomp_ok
3:  addi    t2, t2, COMP_CONN_STRIDE; addi t3, t3, 1; j 1b

.Lcmd_logout:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_conn_cnt; lw t1, 0(t0); la t2, g_comp_conns; li t3, 0
1:  bgeu    t3, t1, .Lcomp_ok
    li      t4, 0; li t5, 32
2:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, t2, t4; lbu a4, 0(a4); bne t6, a4, 4f
    addi    t4, t4, 1; bltu t4, t5, 2b
    addi    t1, t1, -1; sw t1, 0(t0)
3:  bgeu    t3, t1, .Lcomp_ok
    addi    a4, t2, COMP_CONN_STRIDE; li t4, 0; li t5, COMP_CONN_STRIDE
33: add     t6, a4, t4; lw t6, 0(t6); add a5, t2, t4; sw t6, 0(a5); addi t4, t4, 4; bltu t4, t5, 33b
    mv      t2, a4; addi t3, t3, 1; j 3b
4:  addi    t2, t2, COMP_CONN_STRIDE; addi t3, t3, 1; j 1b

/* --- CMD_SEND_LOGIN (26) & CMD_SEND_ANON_REQ (57) --- */
.Lcmd_send_login:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    addi    t0, s2, -33; li t1, 15; bgtu t0, t1, .Lcomp_err_arg
    li      s6, 1; j .Lanon_common
.Lcmd_send_anon_req:
    li      t0, 34; bltu s2, t0, .Lcomp_err_arg
    addi    t0, s2, -33; li t1, 130; bgtu t0, t1, .Lcomp_err_full
    li      s6, 0
.Lanon_common:
    addi    sp, sp, -272
    mv      a0, s0; addi a1, s1, 1; li a2, 32; mv a3, sp; li a4, 0; addi a5, sp, 240
    call    _comp_lookup_peer_slot
    bnez    a0, .Lanon_peer
    bnez    s6, .Lanon_nf
    sw      zero, 240(sp)
    li      t0, 0; li t1, 32
1:  addi    t2, s1, 1; add t2, t2, t0; lbu t2, 0(t2); add t3, sp, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 1b
.Lanon_peer:
    addi    a0, s0, NODE_OFF_PRV_KEY; mv a1, sp; addi a2, sp, 32; call mc_ed25519_key_exchange
    beqz    a0, .Lanon_full
    mv      a0, s0; call _cmp_unique_ts; sw a0, 244(sp)
    addi    t2, sp, 64
    sb      a0, 0(t2); srli t0, a0, 8; sb t0, 1(t2); srli t0, a0, 16; sb t0, 2(t2); srli t0, a0, 24; sb t0, 3(t2)
    addi    t3, s2, -33; li t0, 0
2:  bgeu    t0, t3, 3f
    addi    t4, s1, 33; add t4, t4, t0; lbu t4, 0(t4)
    beqz    s6, 22f; beqz t4, 3f
22: addi    t5, sp, 68; add t5, t5, t0; sb t4, 0(t5); addi t0, t0, 1; j 2b
3:  addi    t0, t0, 4; sw t0, 248(sp)
    la      s7, g_comp_tx_pkt
    sw      zero, 0(s7); sw zero, 4(s7); sw zero, 8(s7)
    li      t0, (MC_PT_ANON_REQ << 2); sb t0, PKT_OFF_HEADER(s7)
    lbu     t0, 0(sp); sb t0, (PKT_OFF_PAYLOAD + 0)(s7)
    li      t0, 0; li t1, 32
4:  addi    t2, s0, NODE_OFF_PUB_KEY; add t2, t2, t0; lbu t2, 0(t2)
    addi    t3, s7, (PKT_OFF_PAYLOAD + 1); add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 4b
    addi    a0, sp, 32; addi a1, s7, (PKT_OFF_PAYLOAD + 33); addi a2, sp, 64; lw a3, 248(sp)
    call    mc_encrypt_then_mac
    addi    a0, a0, 33; sh a0, PKT_OFF_PAYLOAD_LEN(s7)

    lw      a2, 240(sp)
    bnez    a2, 5f; bnez s6, 5f
    li      t0, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT); sb t0, PKT_OFF_HEADER(s7)
    sb      zero, PKT_OFF_PATH_LEN(s7)
    mv      a0, s0; mv a1, s7; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    li      a2, 0; j 6f
5:  mv      a0, s0; mv a1, s7; call _cmp_route_to_contact; mv a2, a0
6:  sw      a2, 252(sp)
    call    _cmp_clear_pending_reqs
    beqz    s6, 7f
    mv      a0, sp; call .Lcomp_get32_le
    la      t0, g_comp_pending_login; sw a0, 0(t0); mv s7, a0; j 8f
7:  lw      s7, 244(sp); la t0, g_comp_pending_req; sw s7, 0(t0)
8:  lw      s6, 252(sp); addi sp, sp, 272
    li      a0, RESP_CODE_SENT; call .Lcomp_put8
    mv      a0, s6; call .Lcomp_put8
    mv      a0, s7; call .Lcomp_put32_le
    li      a0, 5000; call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lanon_nf:   addi sp, sp, 272; j .Lcomp_err_notfound
.Lanon_full: addi sp, sp, 272; j .Lcomp_err_full

/* --- Encrypted MC_PT_REQ Senders: STATUS (27), TELEM (39), BIN (50), PATH_DISC (52) --- */
.Lcmd_send_status_req:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    addi    a1, s1, 1; li s6, 1; j .Lsreq_common
.Lcmd_send_telem:
    li      t0, 4; beq s2, t0, .Lstelem_self
    li      t0, 36; bltu s2, t0, .Lcomp_err_arg
    addi    a1, s1, 4; li s6, 2; j .Lsreq_common
.Lstelem_self:
    li      a0, PUSH_CODE_TELEMETRY_RESPONSE; call .Lcomp_put8
    li      a0, 0; call .Lcomp_put8
    addi    a0, s0, NODE_OFF_PUB_KEY; li a1, 6; call .Lcomp_put_bytes
    li      a0, 1; call .Lcomp_put8
    li      a0, 116; call .Lcomp_put8
    lhu     a0, NODE_OFF_BATT_MV(s0); addi a0, a0, 5; li t0, 10; divu s6, a0, t0
    srli    a0, s6, 8; call .Lcomp_put8
    mv      a0, s6;    call .Lcomp_put8
    lbu     t0, NODE_OFF_TEMP_VALID(s0)
    beqz    t0, 1f
    li      a0, 1;               call .Lcomp_put8
    li      a0, LPP_TEMPERATURE; call .Lcomp_put8
    lhu     s6, NODE_OFF_TEMP_DC(s0)
    srli    a0, s6, 8;           call .Lcomp_put8
    mv      a0, s6;              call .Lcomp_put8
1:  la      t0, hal_sensors_poll_lpp
    beqz    t0, .Lcomp_finalize
    li      t1, 15
    bltu    s5, t1, .Lcomp_finalize
    addi    a0, s3, 11
    addi    a1, s5, -11
    addi    a2, s4, -11
    jalr    ra, t0, 0
    addi    s4, a0, 11
    j       .Lcomp_finalize
.Lcmd_send_bin_req:
    li      t0, 34; bltu s2, t0, .Lcomp_err_arg
    addi    t0, s2, -33; li t1, 160; bgtu t0, t1, .Lcomp_err_full
    addi    a1, s1, 1; li s6, 3; j .Lsreq_common
.Lcmd_send_path_disc:
    li      t0, 34; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); bnez t0, .Lcomp_err_arg
    addi    a1, s1, 2; li s6, 4
.Lsreq_common:
    addi    sp, sp, -272
    mv      a0, s0; li a2, 32; mv a3, sp; li a4, 0; addi a5, sp, 240
    call    _comp_lookup_peer_slot
    beqz    a0, .Lsreq_nf
    addi    a0, s0, NODE_OFF_PRV_KEY; mv a1, sp; addi a2, sp, 32; call mc_ed25519_key_exchange
    beqz    a0, .Lsreq_full
    mv      a0, s0; call _cmp_unique_ts; sw a0, 244(sp)
    addi    t2, sp, 64
    sb      a0, 0(t2); srli t0, a0, 8; sb t0, 1(t2); srli t0, a0, 16; sb t0, 2(t2); srli t0, a0, 24; sb t0, 3(t2)
    li      t0, 1; beq s6, t0, .Lsrq_st
    li      t0, 2; beq s6, t0, .Lsrq_tl
    li      t0, 3; beq s6, t0, .Lsrq_bn
    li      t0, REQ_TYPE_GET_TELEMETRY; sb t0, 4(t2)
    li      t0, 0xFE; sb t0, 5(t2)
    sb      zero, 6(t2); sb zero, 7(t2); sb zero, 8(t2)
    xori    t0, a0, 0x5A; sb t0, 9(t2); sb zero, 10(t2); sb zero, 11(t2); sb zero, 12(t2)
    li      a3, 13; j .Lsrq_enc
.Lsrq_st:
    li      t0, REQ_TYPE_GET_STATUS; sb t0, 4(t2)
    xori    t0, a0, 0x33; sb t0, 5(t2); sb zero, 6(t2); sb zero, 7(t2); sb zero, 8(t2)
    li      a3, 9; j .Lsrq_enc
.Lsrq_tl:
    li      t0, REQ_TYPE_GET_TELEMETRY; sb t0, 4(t2)
    sb      zero, 5(t2); sb zero, 6(t2); sb zero, 7(t2); sb zero, 8(t2)
    xori    t0, a0, 0x3C; sb t0, 9(t2); sb zero, 10(t2); sb zero, 11(t2); sb zero, 12(t2)
    li      a3, 13; j .Lsrq_enc
.Lsrq_bn:
    addi    t3, s2, -33; li t0, 0
1:  bgeu    t0, t3, 2f
    addi    t4, s1, 33; add t4, t4, t0; lbu t4, 0(t4)
    addi    t5, sp, 68; add t5, t5, t0; sb t4, 0(t5); addi t0, t0, 1; j 1b
2:  addi    a3, t3, 4
.Lsrq_enc:
    la      s7, g_comp_tx_pkt
    sw      zero, 0(s7); sw zero, 4(s7); sw zero, 8(s7)
    li      t0, (MC_PT_REQ << 2); sb t0, PKT_OFF_HEADER(s7)
    lbu     t0, 0(sp); sb t0, (PKT_OFF_PAYLOAD + 0)(s7)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s7)
    addi    a0, sp, 32; addi a1, s7, (PKT_OFF_PAYLOAD + 2); addi a2, sp, 64
    call    mc_encrypt_then_mac
    addi    a0, a0, 2; sh a0, PKT_OFF_PAYLOAD_LEN(s7)

    lw      a2, 240(sp); li t0, 4; bne s6, t0, 1f; li a2, 0
1:  mv      a0, s0; mv a1, s7; call _cmp_route_to_contact
    sw      a0, 248(sp)
    call    _cmp_clear_pending_reqs
    lw      s7, 244(sp)
    li      t0, 1; beq s6, t0, .Lsrq_pst
    li      t0, 2; beq s6, t0, .Lsrq_ptl
    li      t0, 3; beq s6, t0, .Lsrq_pbn
    la      t0, g_comp_pending_disc; sw s7, 0(t0); j .Lsrq_fin
.Lsrq_pst: mv a0, sp; call .Lcomp_get32_le; la t0, g_comp_pending_status; sw a0, 0(t0); j .Lsrq_fin
.Lsrq_ptl: la t0, g_comp_pending_telem; sw s7, 0(t0); j .Lsrq_fin
.Lsrq_pbn: la t0, g_comp_pending_req;   sw s7, 0(t0)
.Lsrq_fin:
    lw      s6, 248(sp); addi sp, sp, 272
    li      a0, RESP_CODE_SENT; call .Lcomp_put8
    mv      a0, s6; call .Lcomp_put8
    mv      a0, s7; call .Lcomp_put32_le
    li      a0, 5000; call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lsreq_nf:   addi sp, sp, 272; j .Lcomp_err_notfound
.Lsreq_full: addi sp, sp, 272; j .Lcomp_err_full

/* --- SIGN_START (33), SIGN_DATA (34), SIGN_FINISH (35) --- */
.Lcmd_sign_start:
    la      t0, g_comp_sign_len; sw zero, 0(t0)
    la      t0, g_comp_sign_active; li t1, 1; sb t1, 0(t0)
    li      a0, RESP_CODE_SIGN_START; call .Lcomp_put8
    li      a0, 0; call .Lcomp_put8
    li      a0, COMP_MAX_SIGN_LEN; call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lcmd_sign_data:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_sign_active; lbu t0, 0(t0); beqz t0, .Lcomp_err_badstate
    la      t0, g_comp_sign_len; lw t1, 0(t0)
    addi    t2, s2, -1; add t3, t1, t2
    li      t4, COMP_MAX_SIGN_LEN; bgtu t3, t4, .Lcomp_err_full
    sw      t3, 0(t0)
    la      t4, g_comp_sign_buf; add t4, t4, t1; addi t5, s1, 1; li t0, 0
1:  bgeu    t0, t2, .Lcomp_ok
    add     t6, t5, t0; lbu t6, 0(t6); add a4, t4, t0; sb t6, 0(a4); addi t0, t0, 1; j 1b
.Lcmd_sign_finish:
    la      t0, g_comp_sign_active; lbu t1, 0(t0); beqz t1, .Lcomp_err_badstate
    sb      zero, 0(t0)
    addi    sp, sp, -64
    addi    a0, s0, NODE_OFF_PRV_KEY; addi a1, s0, NODE_OFF_PUB_KEY
    la      a2, g_comp_sign_buf; la t0, g_comp_sign_len; lw a3, 0(t0); mv a4, sp
    call    mc_ed25519_sign
    li      a0, RESP_CODE_SIGNATURE; call .Lcomp_put8
    mv      a0, sp; li a1, 64; call .Lcomp_put_bytes
    addi    sp, sp, 64
    j       .Lcomp_finalize

/* --- CMD_SEND_TRACE_PATH (36), CMD_GET_ADVERT_PATH (42), CMD_FACTORY_RESET (51) --- */
.Lcmd_send_trace:
    li      t0, 11; bltu s2, t0, .Lcomp_err_arg
    addi    t2, s2, -10; li t0, (MC_MAX_PACKET_PAYLOAD - 9); bgtu t2, t0, .Lcomp_err_arg
    lbu     t3, 9(s1); andi t0, t3, 3; li t1, 1; sll t1, t1, t0; addi t4, t1, -1
    and     t4, t2, t4; bnez t4, .Lcomp_err_arg
    srl     t1, t2, t0; li t4, 63; bgtu t1, t4, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le; mv s7, a0
    la      s6, g_comp_tx_pkt
    sw      zero, 0(s6); sw zero, 4(s6); sw zero, 8(s6)
    li      t0, ((MC_PT_TRACE << 2) | MC_ROUTE_DIRECT); sb t0, PKT_OFF_HEADER(s6)
    sb      zero, PKT_OFF_PATH_LEN(s6)
    addi    t2, s2, -1; sh t2, PKT_OFF_PAYLOAD_LEN(s6); li t0, 0
1:  bgeu    t0, t2, 2f
    addi    t3, s1, 1; add t3, t3, t0; lbu t3, 0(t3)
    addi    t4, s6, PKT_OFF_PAYLOAD; add t4, t4, t0; sb t3, 0(t4); addi t0, t0, 1; j 1b
2:  mv      a0, s0; mv a1, s6; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    li      a0, RESP_CODE_SENT; call .Lcomp_put8
    li      a0, 0; call .Lcomp_put8
    mv      a0, s7; call .Lcomp_put32_le
    li      a0, 5000; call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_get_adv_path:
    li      t0, 34; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_adv_path_cnt; lw t1, 0(t0); la s7, g_comp_adv_paths; li t2, 0
1:  bgeu    t2, t1, .Lcomp_err_notfound
    li      t3, 0; li t4, 7
2:  addi    t5, s1, 2; add t5, t5, t3; lbu t5, 0(t5)
    add     t6, s7, t3; lbu t6, 0(t6); bne t5, t6, 3f
    addi    t3, t3, 1; bltu t3, t4, 2b
    li      a0, RESP_CODE_ADVERT_PATH; call .Lcomp_put8
    lw      a0, 8(s7); call .Lcomp_put32_le
    lbu     a0, 7(s7); call .Lcomp_put8
    lbu     a0, 7(s7); call _cmp_path_bytes
    mv      a1, a0; addi a0, s7, 12; call .Lcomp_put_bytes
    j       .Lcomp_finalize
3:  addi    s7, s7, COMP_ADV_PATH_STRIDE; addi t2, t2, 1; j 1b

.Lcmd_factory_reset:
    li      t0, 6; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); li t1, 'r'; bne t0, t1, .Lcomp_err_arg
    lbu     t0, 2(s1); li t1, 'e'; bne t0, t1, .Lcomp_err_arg
    lbu     t0, 3(s1); li t1, 's'; bne t0, t1, .Lcomp_err_arg
    lbu     t0, 4(s1); li t1, 'e'; bne t0, t1, .Lcomp_err_arg
    lbu     t0, 5(s1); li t1, 't'; bne t0, t1, .Lcomp_err_arg
    la      t0, g_comp_contact_cnt; sw zero, 0(t0)
    la      t0, g_msgq_count;       sw zero, 0(t0)
    la      t0, g_msgq_head;        sw zero, 0(t0)
    la      t0, g_comp_conn_cnt;    sw zero, 0(t0)
    la      t0, g_comp_chan_inited; sw zero, 0(t0)
    call    mc_companion_init_channels
    lhu     t0, NODE_OFF_FLAGS(s0); ori t0, t0, NODE_FLAG_REBOOT_PENDING; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- PIN (37), OTHER_PARAMS (38), TUNING (21/43), STATS (56), AUTOADD (58/59), FREQ (60), SCOPE/HASH (54/61/63/64) --- */
.Lcmd_set_pin:
    li      t0, 5; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le
    beqz    a0, 1f
    li      t0, 100000; bltu a0, t0, .Lcomp_err_arg
    li      t0, 999999; bgtu a0, t0, .Lcomp_err_arg
1:  la      t0, g_comp_ble_pin;   sw a0, 0(t0)
    la      t0, g_comp_pin_dirty; li t1, 1; sw t1, 0(t0)
    j       .Lcomp_ok

.Lcmd_set_other_params:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); andi t0, t0, 1; la t1, g_comp_manual_add; sb t0, 0(t1)
    li      t0, 3; bltu s2, t0, .Lcomp_ok
    lbu     t0, 2(s1); la t1, g_comp_telem_modes; sb t0, 0(t1)
    li      t0, 4; bltu s2, t0, .Lcomp_ok
    lbu     t0, 3(s1); la t1, g_comp_loc_policy; sb t0, 0(t1)
    li      t0, 5; bltu s2, t0, .Lcomp_ok
    lbu     t0, 4(s1); andi t0, t0, 1; la t1, g_comp_multi_acks; sb t0, 0(t1)
    j       .Lcomp_ok

.Lcmd_set_tuning:
    li      t0, 9; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le; la t0, g_comp_rx_delay_ms; sw a0, 0(t0)
    addi    a0, s1, 5; call .Lcomp_get32_le; la t0, g_comp_airtime_milli; sw a0, 0(t0)
    j       .Lcomp_ok

.Lcmd_get_tuning:
    li      a0, RESP_CODE_TUNING_PARAMS; call .Lcomp_put8
    la      t0, g_comp_rx_delay_ms;   lw a0, 0(t0); call .Lcomp_put32_le
    la      t0, g_comp_airtime_milli; lw a0, 0(t0); call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_get_stats:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     s6, 1(s1); li t0, 2; bgtu s6, t0, .Lcomp_err_arg
    li      a0, RESP_CODE_STATS; call .Lcomp_put8
    mv      a0, s6; call .Lcomp_put8
    beqz    s6, .Lst_core
    li      t0, 1; beq s6, t0, .Lst_radio
    lw      a0, NODE_OFF_RX_COUNT(s0); call .Lcomp_put32_le
    lw      a0, NODE_OFF_TX_COUNT(s0); call .Lcomp_put32_le
    lw      a0, NODE_OFF_TX_COUNT(s0); call .Lcomp_put32_le
    li      a0, 0;                     call .Lcomp_put32_le
    lw      a0, NODE_OFF_RX_COUNT(s0); call .Lcomp_put32_le
    li      a0, 0;                     call .Lcomp_put32_le
    lw      a0, NODE_OFF_ERR_COUNT(s0); call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lst_core:
    lhu     a0, NODE_OFF_BATT_MV(s0); call .Lcomp_put16_le
    lw      a0, NODE_OFF_UPTIME_MS(s0); li t0, 1000; divu a0, a0, t0; call .Lcomp_put32_le
    li      a0, 0; call .Lcomp_put16_le
    li      a0, 0; call .Lcomp_put8
    j       .Lcomp_finalize
.Lst_radio:
    li      a0, 0xFF90; call .Lcomp_put16_le
    li      a0, 0xAA;   call .Lcomp_put8
    lbu     a0, (NODE_OFF_NEIGHBORS + 36)(s0); call .Lcomp_put8
    li      a0, 0; call .Lcomp_put32_le
    li      a0, 0; call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_set_autoadd:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); la t1, g_comp_autoadd_cfg; sb t0, 0(t1)
    li      t0, 3; bltu s2, t0, .Lcomp_ok
    lbu     t0, 2(s1); li t1, 64; bleu t0, t1, 1f; mv t0, t1
1:  la      t1, g_comp_autoadd_hops; sb t0, 0(t1)
    j       .Lcomp_ok

.Lcmd_get_autoadd:
    li      a0, RESP_CODE_AUTOADD_CONFIG; call .Lcomp_put8
    la      t0, g_comp_autoadd_cfg;  lbu a0, 0(t0); call .Lcomp_put8
    la      t0, g_comp_autoadd_hops; lbu a0, 0(t0); call .Lcomp_put8
    j       .Lcomp_finalize

.Lcmd_get_repeat_freq:
    li      a0, RESP_CODE_ALLOWED_REPEAT_FREQ; call .Lcomp_put8
    li      a0, 433000; call .Lcomp_put32_le
    li      a0, 435000; call .Lcomp_put32_le
    li      a0, 868000; call .Lcomp_put32_le
    li      a0, 870000; call .Lcomp_put32_le
    li      a0, 902000; call .Lcomp_put32_le
    li      a0, 928000; call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_set_scope_key:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); li t1, 1; beq t0, t1, 2f
    bnez    t0, .Lcomp_err_arg
    la      t1, g_comp_send_unscoped; sb zero, 0(t1)
    la      t1, g_comp_send_scope
    li      t0, 18; bltu s2, t0, 1f
    li      t2, 0; li t3, 16
0:  addi    t4, s1, 2; add t4, t4, t2; lbu t4, 0(t4); add t5, t1, t2; sb t4, 0(t5); addi t2, t2, 1; bltu t2, t3, 0b
    j       .Lcomp_ok
1:  sw      zero, 0(t1); sw zero, 4(t1); sw zero, 8(t1); sw zero, 12(t1); j .Lcomp_ok
2:  la      t1, g_comp_send_unscoped; li t0, 1; sb t0, 0(t1); j .Lcomp_ok

.Lcmd_set_hash_mode:
    li      t0, 3; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); bnez t0, .Lcomp_err_arg
    lbu     t0, 2(s1); li t1, 3; bgeu t0, t1, .Lcomp_err_arg
    la      t1, g_comp_hash_mode; sb t0, 0(t1)
    lhu     t1, NODE_OFF_FLAGS(s0)
    andi    t1, t1, ~NODE_FLAG_HASH_MODE_MASK
    slli    t2, t0, NODE_FLAG_HASH_MODE_SHIFT
    or      t1, t1, t2
    sh      t1, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

.Lcmd_set_flood_scope:
    li      t0, 1; beq s2, t0, .Lsfs_clear
    li      t0, 48; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); beqz t0, .Lcomp_err_arg
    li      t1, 0; li t2, 31
1:  bgeu    t1, t2, .Lcomp_err_arg
    addi    t3, s1, 1; add t3, t3, t1; lbu t4, 0(t3); beqz t4, 2f
    addi    t1, t1, 1; j 1b
2:  la      t2, .Lcomp_scope_name; addi t3, s1, 1; li t4, 0; li t5, 31
3:  lbu     t6, 0(t3); sb t6, 0(t2); addi t2, t2, 1; addi t3, t3, 1; addi t4, t4, 1; bltu t4, t5, 3b
    sb      zero, 0(t2)
    la      t2, .Lcomp_scope_key; addi t3, s1, 32; li t4, 16
4:  lbu     t6, 0(t3); sb t6, 0(t2); addi t2, t2, 1; addi t3, t3, 1; addi t4, t4, -1; bnez t4, 4b
    j       .Lcomp_ok
.Lsfs_clear:
    la      t0, .Lcomp_scope_name; sb zero, 0(t0)
    la      t0, .Lcomp_scope_key; sw zero, 0(t0); sw zero, 4(t0); sw zero, 8(t0); sw zero, 12(t0)
    j       .Lcomp_ok

.Lcmd_get_flood_scope:
    li      a0, RESP_CODE_DEFAULT_FLOOD_SCOPE; call .Lcomp_put8
    la      t0, .Lcomp_scope_name; lbu t1, 0(t0); beqz t1, .Lcomp_finalize
    mv      a0, t0; li a1, 31; call .Lcomp_put_padded
    la      a0, .Lcomp_scope_key; li a1, 16; call .Lcomp_put_bytes
    j       .Lcomp_finalize

/* --- CUSTOM_VARS (40 / 41) --- */
.Lcmd_get_custom_vars:
    li      a0, RESP_CODE_CUSTOM_VARS; call .Lcomp_put8
    la      a0, .Ls_cv_gps; li a1, 4; call .Lcomp_put_bytes
    la      t0, g_comp_gps_en; lbu a0, 0(t0); addi a0, a0, '0'; call .Lcomp_put8
    la      a0, .Ls_cv_scr; li a1, 8; call .Lcomp_put_bytes
    la      t0, g_comp_screen_mode; lbu t0, 0(t0)
    beqz    t0, 1f; li t1, 2; beq t0, t1, 2f
    la      a0, .Ls_cv_manual; li a1, 6; call .Lcomp_put_bytes; j 3f
1:  la      a0, .Ls_tsm_auto;  li a1, 4; call .Lcomp_put_bytes; j 3f
2:  la      a0, .Ls_tsm_off;   li a1, 3; call .Lcomp_put_bytes
3:  la      a0, .Ls_cv_led; li a1, 5; call .Lcomp_put_bytes
    la      t0, g_comp_led_en; lbu a0, 0(t0); addi a0, a0, '0'; call .Lcomp_put8
    la      a0, .Ls_cv_fg; li a1, 13; call .Lcomp_put_bytes
    la      t0, g_comp_fg_en; lbu a0, 0(t0); addi a0, a0, '0'; call .Lcomp_put8
    la      a0, .Ls_cv_ts; li a1, 11; call .Lcomp_put_bytes
    la      t0, mc_timesync_get_mode; li a0, TIME_MODE_LISTEN; beqz t0, 4f; jalr ra, t0, 0
4:  li      t0, TIME_MODE_OFF;  beq a0, t0, 5f
    li      t0, TIME_MODE_AUTO; beq a0, t0, 6f
    la      a0, .Ls_tsm_listen; li a1, 6; call .Lcomp_put_bytes; j .Lcomp_finalize
5:  la      a0, .Ls_tsm_off;    li a1, 3; call .Lcomp_put_bytes; j .Lcomp_finalize
6:  la      a0, .Ls_tsm_auto;   li a1, 4; call .Lcomp_put_bytes; j .Lcomp_finalize

.Lcmd_set_custom_var:
    li      t0, 4; bltu s2, t0, .Lcomp_err_arg
    addi    t1, s1, 1; addi t2, s2, -1; li t3, 0
1:  bgeu    t3, t2, .Lcomp_ok
    add     t4, t1, t3; lbu t4, 0(t4); li t5, ':'; beq t4, t5, 2f; addi t3, t3, 1; j 1b
2:  addi    t4, t3, 1; add a0, t1, t4; sub t2, t2, t4
    li      t4, 3; bne t3, t4, .Lscv_fg
    lbu     t4, 0(t1); li t5, 'g'; beq t4, t5, .Lscv_gps
    li      t5, 'l'; bne t4, t5, .Lcomp_ok
    beqz    t2, .Lcomp_err_arg
    lbu     t4, 0(a0); li t5, 0; li t6, '1'; bne t4, t6, 21f; li t5, 1
21: la      t0, g_comp_led_en; sb t5, 0(t0); j .Lcomp_ok
.Lscv_gps:
    li      t5, 0
    beqz    t2, 22f
    lbu     t4, 0(a0)
    li      t6, '1'
    beq     t4, t6, 219f
    li      t6, 'o'
    bne     t4, t6, 22f
    li      t6, 2
    bltu    t2, t6, 22f
    lbu     t4, 1(a0)
    li      t6, 'n'
    bne     t4, t6, 22f
219:
    li      t5, 1
22: la      t0, g_comp_gps_en
    sb      t5, 0(t0)
    la      t0, .Lw_comp_gps_valid
    lw      t0, 0(t0)
    beqz    t0, 221f
    li      t4, 0xFF
    beqz    t5, 220f
    li      t4, 0
220:
    sb      t4, 0(t0)
221:
    la      t0, g_comp_ts_dirty
    li      t4, 1
    sb      t4, 0(t0)
    la      t0, g_comp_gps_dirty
    sb      t4, 0(t0)
    j       .Lcomp_ok
.Lscv_fg:
    li      t4, 6; bne t3, t4, .Lscv_fg_real
    lbu     t4, 0(t1); li t5, 's'; bne t4, t5, .Lscv_fg_real
    beqz    t2, .Lcomp_err_arg
    lbu     t4, 0(a0)
    li      t5, 0
    li      t6, 'a'; beq t4, t6, 25f
    li      t6, '1'; beq t4, t6, 25f
    li      t6, 'm'; bne t4, t6, 23f; li t5, 1; j 25f
23: li      t6, '0'; bne t4, t6, 24f; li t5, 2; j 25f
24: li      t6, 'o'; bne t4, t6, .Lcomp_err_arg
    li      t6, 2; bltu t2, t6, .Lcomp_err_arg
    lbu     t4, 1(a0)
    li      t6, 'n'; beq t4, t6, 25f
    li      t6, 'f'; bne t4, t6, .Lcomp_err_arg
    li      t5, 2
25: la      t0, g_comp_screen_mode; sb t5, 0(t0)
    la      t0, g_comp_screen_dirty; li t5, 1; sb t5, 0(t0)
    la      t0, g_comp_gps_dirty; sb t5, 0(t0)
    j       .Lcomp_ok
.Lscv_fg_real:
    li      t4, 11; bne t3, t4, .Lscv_ts
    beqz    t2, .Lcomp_err_arg
    lbu     t4, 0(a0); li t5, 0; li t6, '1'; beq t4, t6, 31f
    li      t6, 'o'; bne t4, t6, 32f; li t6, 2; bltu t2, t6, 32f; lbu t4, 1(a0); li t6, 'n'; bne t4, t6, 32f
31: li      t5, 1
32: la      t0, g_comp_fg_en; sb t5, 0(t0); j .Lcomp_ok
.Lscv_ts:
    li      t4, 9; bne t3, t4, .Lcomp_ok
    beqz    t2, .Lcomp_err_arg
    la      t0, mc_timesync_set_mode; beqz t0, .Lcomp_ok
    lbu     t4, 0(a0); li a0, TIME_MODE_LISTEN
    li      t5, '0'; beq t4, t5, 41f
    li      t5, '2'; beq t4, t5, 42f
    li      t5, 'a'; beq t4, t5, 42f
    j       43f
41: li      a0, TIME_MODE_OFF; j 43f
42: li      a0, TIME_MODE_AUTO
43: jalr    ra, t0, 0
    j       .Lcomp_ok

/* --- CMD_RUN_CLI_COMMAND (66) -> [29, opt "xx|", reply] --- */
.Lcmd_cli_cmd:
    li      a0, RESP_CODE_CLI_REPLY; call .Lcomp_put8
    li      t0, 2; bltu s2, t0, .Lccli_ok
    addi    s1, s1, 1; addi s2, s2, -1
1:  beqz    s2, .Lccli_ok
    lbu     t0, 0(s1); li t1, ' '; bne t0, t1, 2f; addi s1, s1, 1; addi s2, s2, -1; j 1b
2:  beqz    s2, .Lccli_ok
    addi    t0, s2, -1; add t0, s1, t0; lbu t0, 0(t0)
    beqz    t0, 3f; li t1, '\r'; beq t0, t1, 3f; li t1, '\n'; beq t0, t1, 3f; li t1, ' '; beq t0, t1, 3f; j 4f
3:  addi    s2, s2, -1; j 2b
4:  li      t0, 4; bleu s2, t0, .Lccli_disp
    lbu     t0, 2(s1); li t1, '|'; bne t0, t1, .Lccli_disp
    lbu     a0, 0(s1); call .Lcomp_put8
    lbu     a0, 1(s1); call .Lcomp_put8
    li      a0, '|';   call .Lcomp_put8
    addi    s1, s1, 3; addi s2, s2, -3
5:  beqz    s2, .Lccli_ok
    lbu     t0, 0(s1); li t1, ' '; bne t0, t1, .Lccli_disp; addi s1, s1, 1; addi s2, s2, -1; j 5b
.Lccli_disp:
    la      a1, .Ls_ccli_ver; call _ccli_eq; beqz a0, 1f
    la      a0, .Lcomp_fw_ver; li a1, 14; call .Lcomp_put_bytes; j .Lcomp_finalize
1:  la      a1, .Ls_ccli_board; call _ccli_eq; beqz a0, 2f
    la      a0, .Lcomp_mfr; li a1, 20; call .Lcomp_put_bytes; j .Lcomp_finalize
2:  la      a1, .Ls_ccli_gfg; call _ccli_eq; beqz a0, 3f
    li      a0, '>'; call .Lcomp_put8; li a0, ' '; call .Lcomp_put8
    la      t0, g_comp_fg_en; lbu t0, 0(t0); beqz t0, 21f
    la      a0, .Ls_ccli_on; li a1, 2; call .Lcomp_put_bytes; j .Lcomp_finalize
21: la      a0, .Ls_tsm_off; li a1, 3; call .Lcomp_put_bytes; j .Lcomp_finalize
3:  la      a1, .Ls_ccli_sfg; call _ccli_pfx; beqz a0, .Lccli_tsync
    lbu     t0, 0(a0); li t1, 0; li t2, '1'; bne t0, t2, 31f; li t1, 1
31: li      t2, 'o'; bne t0, t2, 32f; lbu t0, 1(a0); li t2, 'n'; bne t0, t2, 32f; li t1, 1
32: la      t0, g_comp_fg_en; sb t1, 0(t0); j .Lccli_ok

.Lccli_tsync:
    la      a1, .Ls_ccli_tsync
    call    _ccli_eq
    beqz    a0, .Lccli_gts
    la      t0, mc_timesync_build_req
    beqz    t0, .Lccli_no_gw
    mv      a0, s0
    la      a1, g_comp_tx_pkt
    jalr    ra, t0, 0
    beqz    a0, .Lccli_no_gw
    mv      a0, s0
    la      a1, g_comp_tx_pkt
    call    _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, NODE_FLAG_TX_PENDING
    or      t0, t0, t1
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, .Ls_ccli_asking
    li      a1, 19
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize
.Lccli_no_gw:
    la      a0, .Ls_ccli_nogw
    li      a1, 27
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize

.Lccli_gts:
    la      a1, .Ls_ccli_gts
    call    _ccli_eq
    beqz    a0, .Lccli_sts
    li      a0, '>'
    call    .Lcomp_put8
    li      a0, ' '
    call    .Lcomp_put8
    li      a0, TIME_MODE_LISTEN
    la      t0, mc_timesync_get_mode
    beqz    t0, 1f
    jalr    ra, t0, 0
1:  li      t0, TIME_MODE_OFF
    beq     a0, t0, 2f
    li      t0, TIME_MODE_AUTO
    beq     a0, t0, 3f
    la      a0, .Ls_tsm_listen
    li      a1, 6
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize
2:  la      a0, .Ls_tsm_off
    li      a1, 3
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize
3:  la      a0, .Ls_tsm_auto
    li      a1, 4
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize

.Lccli_sts:
    la      a1, .Ls_ccli_sts
    call    _ccli_pfx
    beqz    a0, .Lccli_gtst
    lbu     t0, 0(a0)
    li      t1, TIME_MODE_LISTEN
    li      t2, '0'
    bne     t0, t2, 1f
    li      t1, TIME_MODE_OFF
    j       4f
1:  li      t2, '2'
    bne     t0, t2, 2f
    li      t1, TIME_MODE_AUTO
    j       4f
2:  li      t2, 'a'
    bne     t0, t2, 3f
    li      t1, TIME_MODE_AUTO
    j       4f
3:  li      t2, 'o'
    bne     t0, t2, 4f
    lbu     t0, 1(a0)
    li      t2, 'f'
    bne     t0, t2, 4f
    li      t1, TIME_MODE_OFF
4:  la      t0, mc_timesync_set_mode
    beqz    t0, 5f
    mv      a0, t1
    jalr    ra, t0, 0
5:  la      t0, g_comp_ts_dirty
    li      t1, 1
    sb      t1, 0(t0)
    j       .Lccli_ok

.Lccli_gtst:
    la      a1, .Ls_ccli_gtst
    call    _ccli_eq
    beqz    a0, .Lccli_gsclk
    li      a0, '>'
    call    .Lcomp_put8
    li      a0, ' '
    call    .Lcomp_put8
    li      a0, TIME_CLOCK_UNKNOWN
    la      t0, mc_timesync_get_clock_state
    beqz    t0, 1f
    jalr    ra, t0, 0
1:  li      t0, TIME_CLOCK_TRUSTED
    beq     a0, t0, 2f
    li      t0, TIME_CLOCK_APPROX
    beq     a0, t0, 3f
    la      a0, .Ls_ccli_unk
    li      a1, 8
    call    .Lcomp_put_bytes
    j       4f
2:  la      a0, .Ls_ccli_trst
    li      a1, 8
    call    .Lcomp_put_bytes
    j       4f
3:  la      a0, .Ls_ccli_appx
    li      a1, 12
    call    .Lcomp_put_bytes
4:  lw      a0, NODE_OFF_RTC_SEC(s0)
    call    .Lcomp_put_dec_u32
    j       .Lcomp_finalize

.Lccli_gsclk:
    la      a1, .Ls_ccli_gsclk; call _ccli_eq; beqz a0, 5f
    li      a0, '>'; call .Lcomp_put8; li a0, ' '; call .Lcomp_put8
    la      t0, g_comp_ui_show_clock; lbu a0, 0(t0); addi a0, a0, '0'; call .Lcomp_put8; j .Lcomp_finalize
5:  la      a1, .Ls_ccli_ssclk; call _ccli_pfx; beqz a0, .Lccli_gscr
    lbu     t0, 0(a0); addi t0, t0, -'0'; snez s6, t0
    la      t0, g_comp_ui_show_clock; sb s6, 0(t0)
    la      t0, g_comp_ts_dirty; li t1, 1; sb t1, 0(t0)
    la      t0, g_comp_gps_dirty; sb t1, 0(t0)
    la      a0, .Ls_ccli_now; li a1, 6; call .Lcomp_put_bytes
    addi    a0, s6, '0'; call .Lcomp_put8; j .Lcomp_finalize

.Lccli_gscr:
    la      a1, .Ls_ccli_gscr
    call    _ccli_eq
    beqz    a0, .Lccli_sscr
    li      a0, '>'
    call    .Lcomp_put8
    li      a0, ' '
    call    .Lcomp_put8
    la      t0, g_comp_screen_mode
    lbu     t0, 0(t0)
    li      t1, 1
    beq     t0, t1, 1f
    li      t1, 2
    beq     t0, t1, 2f
    la      a0, .Ls_tsm_auto
    li      a1, 4
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize
1:  la      a0, .Ls_cv_manual
    li      a1, 6
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize
2:  la      a0, .Ls_tsm_off
    li      a1, 3
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize

.Lccli_sscr:
    la      a1, .Ls_ccli_sscr
    call    _ccli_pfx
    beqz    a0, .Lccli_gphm
    lbu     t0, 0(a0)
    li      t1, 0
    li      t2, 'a'
    beq     t0, t2, 3f
    li      t2, '1'
    beq     t0, t2, 3f
    li      t2, 'm'
    bne     t0, t2, 1f
    li      t1, 1
    j       3f
1:  li      t2, '0'
    bne     t0, t2, 2f
    li      t1, 2
    j       3f
2:  li      t2, 'o'
    bne     t0, t2, .Lccli_ok
    lbu     t0, 1(a0)
    li      t2, 'n'
    beq     t0, t2, 3f
    li      t1, 2
3:  la      t0, g_comp_screen_mode
    sb      t1, 0(t0)
    la      t0, g_comp_screen_dirty
    li      t1, 1
    sb      t1, 0(t0)
    la      t0, g_comp_gps_dirty
    sb      t1, 0(t0)
    j       .Lccli_ok

.Lccli_gphm:
    la      a1, .Ls_ccli_gphm
    call    _ccli_eq
    beqz    a0, .Lccli_sphm
    li      a0, '>'
    call    .Lcomp_put8
    li      a0, ' '
    call    .Lcomp_put8
    la      t0, g_comp_hash_mode
    lbu     a0, 0(t0)
    addi    a0, a0, '0'
    call    .Lcomp_put8
    j       .Lcomp_finalize

.Lccli_sphm:
    la      a1, .Ls_ccli_sphm
    call    _ccli_pfx
    beqz    a0, 6f
    li      t1, 20
    bne     s2, t1, .Lccli_phm_err
    lbu     t0, 0(a0)
    addi    t0, t0, -'0'
    li      t1, 2
    bgtu    t0, t1, .Lccli_phm_err
    la      t1, g_comp_hash_mode
    sb      t0, 0(t1)
    lhu     t1, NODE_OFF_FLAGS(s0)
    andi    t1, t1, ~NODE_FLAG_HASH_MODE_MASK
    slli    t2, t0, NODE_FLAG_HASH_MODE_SHIFT
    or      t1, t1, t2
    sh      t1, NODE_OFF_FLAGS(s0)
    la      t1, g_comp_gps_dirty
    li      t2, 1
    sb      t2, 0(t1)
    j       .Lccli_ok
.Lccli_phm_err:
    la      a0, .Ls_ccli_ephm
    li      a1, 24
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize

6:  /* v1.19 common CLI extensions: advert.loc, adc.multiplier, ble.name, fractional tz.offset, gps */
    la      t0, mc_v119_cli_ext
    beqz    t0, .Lccli_ok
    bgeu    s4, s5, .Lccli_ok
    mv      a0, s0
    mv      a1, s1
    mv      a2, s2
    add     a3, s3, s4
    sub     a4, s5, s4
    jalr    ra, t0, 0
    beqz    a0, .Lccli_ok
    add     s4, s4, a0
    j       .Lcomp_finalize
.Lccli_ok:
    li      a0, 'O'; call .Lcomp_put8
    li      a0, 'K'; call .Lcomp_put8
    j       .Lcomp_finalize

/* --- MCRS_OPCODE (0x70) --- */
.Lcmd_mcrs:
    la      t0, mc_mcrs_handle_cmd
    beqz    t0, .Lcomp_err_unsup
    mv      a0, s0; mv a1, s1; mv a2, s2; addi a3, s3, 3; addi a4, s5, -3
    jalr    ra, t0, 0
    beqz    a0, .Lcomp_err_unsup
    add     s4, s4, a0
    j       .Lcomp_finalize

.Lcomp_ok:
    li      a0, RESP_CODE_OK; call .Lcomp_put8
    j       .Lcomp_finalize
.Lcomp_err_notfound:
    li      a0, RESP_CODE_ERR; call .Lcomp_put8
    li      a0, COMP_ERR_NOT_FOUND; call .Lcomp_put8
    j       .Lcomp_finalize
.Lcomp_err_full:
    li      a0, RESP_CODE_ERR; call .Lcomp_put8
    li      a0, COMP_ERR_TABLE_FULL; call .Lcomp_put8
    j       .Lcomp_finalize
.Lcomp_err_badstate:
    li      a0, RESP_CODE_ERR; call .Lcomp_put8
    li      a0, COMP_ERR_BAD_STATE; call .Lcomp_put8
    j       .Lcomp_finalize
.Lcomp_err_arg:
    li      a0, RESP_CODE_ERR; call .Lcomp_put8
    li      a0, COMP_ERR_ILLEGAL_ARG; call .Lcomp_put8

.Lcomp_finalize:
    li      t0, COMP_FRAME_OUT; sb t0, 0(s3)
    addi    t1, s4, -3
    sb      t1, 1(s3); srli t1, t1, 8; sb t1, 2(s3)
    mv      a0, s4
    lw      s7, 12(sp); lw s6, 16(sp); lw s5, 20(sp); lw s4, 24(sp)
    lw      s3, 28(sp); lw s2, 32(sp); lw s1, 36(sp); lw s0, 40(sp); lw ra, 44(sp)
    addi    sp, sp, 48
    ret

.Lcomp_zero_ret:
    li      a0, 0
    ret
.size mc_companion_handle_frame, .-mc_companion_handle_frame


/* ============================================================================
 * u32 mc_companion_poll_iter_frame(u8 *out_frame) -> total_len (0 if idle)
 * ============================================================================ */
.section .text.mc_companion_poll_iter_frame, "ax", @progbits
.balign 4
.globl mc_companion_poll_iter_frame
.type mc_companion_poll_iter_frame, @function
mc_companion_poll_iter_frame:
    la      t0, g_comp_contact_iter
    lw      t1, 0(t0)
    beqz    t1, .Lcpi_idle
    la      t2, g_comp_contact_cnt; lw t2, 0(t2)
    la      a2, g_comp_contact_since; lw a2, 0(a2)
    addi    t3, t1, -1
.Lcpi_lp:
    bgeu    t3, t2, .Lcpi_end
    li      t4, COMP_CONT_STRIDE; mul t4, t3, t4; la t5, g_comp_contacts; add t5, t5, t4
    lw      a3, 136(t5)                 /* lastmod */
    bgtu    a3, a2, .Lcpi_emit
    or      a4, a3, a2; beqz a4, .Lcpi_emit
    addi    t3, t3, 1; j .Lcpi_lp
.Lcpi_emit:
    addi    t3, t3, 2; sw t3, 0(t0)
    la      a4, g_comp_contact_max_ts; lw a5, 0(a4); bleu a3, a5, 1f; sw a3, 0(a4)
1:  li      t4, COMP_FRAME_OUT; sb t4, 0(a0)
    li      t4, 148;            sb t4, 1(a0)
    sb      zero, 2(a0)
    li      t4, RESP_CODE_CONTACT; sb t4, 3(a0)
    li      t6, 0; li a4, 32
2:  add     a5, t5, t6; lbu a5, 0(a5); addi a6, a0, 4; add a6, a6, t6; sb a5, 0(a6); addi t6, t6, 1; bltu t6, a4, 2b
    lbu     a5, 64(t5); sb a5, 36(a0)
    lbu     a5, 65(t5); sb a5, 37(a0)
    lbu     a5, 66(t5); sb a5, 38(a0)
    li      t6, 0; li a4, 64
3:  addi    a5, t5, 68; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 39; add a6, a6, t6; sb a5, 0(a6); addi t6, t6, 1; bltu t6, a4, 3b
    li      t6, 0; li a4, 32
4:  addi    a5, t5, 32; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 103; add a6, a6, t6; sb a5, 0(a6); addi t6, t6, 1; bltu t6, a4, 4b
    li      t6, 0; li a4, 4
5:  addi    a5, t5, 132; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 135; add a6, a6, t6; sb a5, 0(a6)
    addi    a5, t5, 140; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 139; add a6, a6, t6; sb a5, 0(a6)
    addi    a5, t5, 144; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 143; add a6, a6, t6; sb a5, 0(a6)
    addi    a5, t5, 136; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 147; add a6, a6, t6; sb a5, 0(a6)
    addi    t6, t6, 1; bltu t6, a4, 5b
    li      a0, 151
    ret
.Lcpi_end:
    sw      zero, 0(t0)
    li      t4, COMP_FRAME_OUT;            sb t4, 0(a0)
    li      t4, 5;                         sb t4, 1(a0)
    sb      zero, 2(a0)
    li      t4, RESP_CODE_END_OF_CONTACTS; sb t4, 3(a0)
    la      t4, g_comp_contact_max_ts; lw t4, 0(t4)
    sb      t4, 4(a0); srli t5, t4, 8; sb t5, 5(a0); srli t5, t4, 16; sb t5, 6(a0); srli t5, t4, 24; sb t5, 7(a0)
    li      a0, 8
    ret
.Lcpi_idle:
    li      a0, 0
    ret
.size mc_companion_poll_iter_frame, .-mc_companion_poll_iter_frame
