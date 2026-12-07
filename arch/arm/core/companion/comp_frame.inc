/* ----------------------------------------------------------------------------
 * u32 mc_companion_handle_frame(NodeState *node, const u8 *in_frame, u32 in_len,
 *                               u8 *out_frame, u32 out_cap)
 * Register map (after framing check): r4=node, r5=payload(in+3), r6=plen,
 *   r7=out_frame, r8=out_body(out+3), r9=body_pos, r10=body_cap(out_cap-3).
 * Returns total output frame length (3 + resp_body_len), or 0 on bad framing.
 * ---------------------------------------------------------------------------- */
    .section .text.mc_companion_handle_frame, "ax", %progbits
    .global mc_companion_handle_frame
    .type mc_companion_handle_frame, %function
    .thumb_func
mc_companion_handle_frame:
    push    {r4-r10, lr}            /* 32 bytes -> out_cap at [sp, #32] */
    mov     r4, r0                  /* r4 = node */
    mov     r5, r1                  /* r5 = in_frame */
    mov     r6, r2                  /* r6 = in_len */
    mov     r7, r3                  /* r7 = out_frame */
    ldr     r10, [sp, #32]          /* r10 = out_cap */

    /* Need at least 4 bytes input ('<', lo, hi, cmd) and 4 bytes output cap */
    cmp     r6, #4
    blo     .Lcmp_bad
    cmp     r10, #4
    blo     .Lcmp_bad

    /* Verify framing marker '<' (0x3C) */
    ldrb    r0, [r5, #0]
    cmp     r0, #COMP_FRAME_IN
    bne     .Lcmp_bad

    /* Read payload length (LE16); Phase 2 #49: reject frames > COMP_MAX_FRAME_SIZE (176) */
    ldrb    r0, [r5, #1]
    ldrb    r1, [r5, #2]
    orr     r1, r0, r1, lsl #8      /* r1 = plen */
    cmp     r1, #0
    beq     .Lcmp_bad
    cmp     r1, #COMP_MAX_FRAME_SIZE
    bhi     .Lcmp_bad
    adds    r2, r1, #3
    cmp     r2, r6
    bhi     .Lcmp_bad

    /* Advance r5 to payload start, r6 = plen */
    adds    r5, r5, #3
    mov     r6, r1

    /* Ensure default Public channel is ready */
    bl      mc_companion_init_channels

    /* Output body starts at out_frame + 3; body_cap = out_cap - 3 */
    add     r8, r7, #3
    movs    r9, #0                  /* body_pos = 0 */
    sub     r10, r10, #3

    /* Dispatch on cmd = payload[0] */
    ldrb    r0, [r5, #0]

    cmp     r0, #CMD_APP_START
    beq     .Lcmd_app_start
    cmp     r0, #CMD_SEND_TXT_MSG
    beq     .Lcmd_send_txt
    cmp     r0, #CMD_SEND_CHANNEL_TXT_MSG
    beq     .Lcmd_send_chan_txt
    cmp     r0, #CMD_SEND_CHANNEL_DATA
    beq     .Lcmd_send_chan_data
    cmp     r0, #CMD_DEVICE_QUERY
    beq     .Lcmd_device_query
    cmp     r0, #CMD_GET_DEVICE_TIME
    beq     .Lcmd_get_time
    cmp     r0, #CMD_SET_DEVICE_TIME
    beq     .Lcmd_set_time
    cmp     r0, #CMD_SET_ADVERT_NAME
    beq     .Lcmd_set_name
    cmp     r0, #CMD_ADD_UPDATE_CONTACT
    beq     .Lcmd_add_contact
    cmp     r0, #CMD_REMOVE_CONTACT_ID
    beq     .Lcmd_rem_contact
    cmp     r0, #CMD_SHARE_CONTACT
    beq     .Lcmd_share_contact
    cmp     r0, #CMD_IMPORT_CONTACT
    beq     .Lcmd_import_contact
    cmp     r0, #CMD_GET_CONTACT_BY_KEY
    beq     .Lcmd_get_contact_key
    cmp     r0, #CMD_SET_RADIO_PARAMS
    beq     .Lcmd_set_radio
    cmp     r0, #CMD_SET_RADIO_TX_POWER
    beq     .Lcmd_set_tx
    cmp     r0, #CMD_SEND_SELF_ADVERT
    beq     .Lcmd_send_advert
    cmp     r0, #CMD_GET_CONTACTS
    beq     .Lcmd_get_contacts
    cmp     r0, #CMD_SYNC_NEXT_MESSAGE
    beq     .Lcmd_sync_msg
    cmp     r0, #CMD_GET_BATT_AND_STORAGE
    beq     .Lcmd_get_batt
    cmp     r0, #CMD_EXPORT_PRIVATE_KEY
    beq     .Lcmd_export_prv
    cmp     r0, #CMD_IMPORT_PRIVATE_KEY
    beq     .Lcmd_import_prv
    cmp     r0, #CMD_SEND_RAW_DATA
    beq     .Lcmd_send_raw_data
    cmp     r0, #CMD_SEND_LOGIN
    beq     .Lcmd_send_login
    cmp     r0, #CMD_SEND_STATUS_REQ
    beq     .Lcmd_send_status_req
    cmp     r0, #CMD_HAS_CONNECTION
    beq     .Lcmd_has_conn
    cmp     r0, #CMD_LOGOUT
    beq     .Lcmd_logout
    cmp     r0, #CMD_GET_CHANNEL
    beq     .Lcmd_get_channel
    cmp     r0, #CMD_SET_CHANNEL
    beq     .Lcmd_set_channel
    cmp     r0, #CMD_SIGN_START
    beq     .Lcmd_sign_start
    cmp     r0, #CMD_SIGN_DATA
    beq     .Lcmd_sign_data
    cmp     r0, #CMD_SIGN_FINISH
    beq     .Lcmd_sign_finish
    cmp     r0, #CMD_SEND_TRACE_PATH
    beq     .Lcmd_send_trace
    cmp     r0, #CMD_SET_OTHER_PARAMS
    beq     .Lcmd_set_other_params
    cmp     r0, #CMD_SET_TUNING_PARAMS
    beq     .Lcmd_set_tuning
    cmp     r0, #CMD_RESET_PATH
    beq     .Lcmd_reset_path
    cmp     r0, #CMD_SET_DEVICE_PIN
    beq     .Lcmd_set_pin
    cmp     r0, #CMD_GET_CUSTOM_VARS
    beq     .Lcmd_get_custom_vars
    cmp     r0, #CMD_SET_CUSTOM_VAR
    beq     .Lcmd_set_custom_var
    cmp     r0, #CMD_GET_TUNING_PARAMS
    beq     .Lcmd_get_tuning
    cmp     r0, #CMD_SEND_BINARY_REQ
    beq     .Lcmd_send_bin_req
    cmp     r0, #CMD_FACTORY_RESET
    beq     .Lcmd_factory_reset
    cmp     r0, #CMD_SEND_PATH_DISCOVERY_REQ
    beq     .Lcmd_send_path_disc
    cmp     r0, #CMD_SET_FLOOD_SCOPE_KEY
    beq     .Lcmd_set_scope_key
    cmp     r0, #CMD_SEND_CONTROL_DATA
    beq     .Lcmd_send_ctrl_data
    cmp     r0, #CMD_GET_STATS
    beq     .Lcmd_get_stats
    cmp     r0, #CMD_SEND_ANON_REQ
    beq     .Lcmd_send_anon_req
    cmp     r0, #CMD_SET_AUTOADD_CONFIG
    beq     .Lcmd_set_autoadd
    cmp     r0, #CMD_GET_AUTOADD_CONFIG
    beq     .Lcmd_get_autoadd
    cmp     r0, #CMD_GET_ALLOWED_REPEAT_FREQ
    beq     .Lcmd_get_repeat_freq
    cmp     r0, #CMD_SET_PATH_HASH_MODE
    beq     .Lcmd_set_hash_mode
    cmp     r0, #CMD_SET_ADVERT_LATLON
    beq     .Lcmd_set_latlon
    cmp     r0, #CMD_REBOOT
    beq     .Lcmd_reboot
    cmp     r0, #CMD_SET_DEFAULT_FLOOD_SCOPE
    beq     .Lcmd_set_flood_scope
    cmp     r0, #CMD_GET_DEFAULT_FLOOD_SCOPE
    beq     .Lcmd_get_flood_scope
    cmp     r0, #CMD_EXPORT_CONTACT_ID
    beq     .Lcmd_export_contact
    cmp     r0, #CMD_SEND_TELEMETRY_REQ
    beq     .Lcmd_send_telem
    cmp     r0, #CMD_GET_ADVERT_PATH
    beq     .Lcmd_get_adv_path
    cmp     r0, #CMD_SEND_RAW_PACKET
    beq     .Lcmd_send_raw_pkt
    cmp     r0, #CMD_RUN_CLI_COMMAND
    beq     .Lcmd_cli_cmd
    cmp     r0, #MCRS_OPCODE
    beq     .Lcmd_mcrs

    /* Unsupported command -> [RESP_CODE_ERR, 1] */
.Lcmp_err_unsup:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #1
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- CMD_DEVICE_QUERY (22) -> RESP_CODE_DEVICE_INFO (13) --- */
.Lcmd_device_query:
    cmp     r6, #2
    blo     1f
    ldrb    r0, [r5, #1]
    ldr     r1, =g_comp_app_ver
    str     r0, [r1]
1:
    movs    r0, #RESP_CODE_DEVICE_INFO
    bl      _cmp_put8
    movs    r0, #14                 /* protocol/firmware ver code (v14) */
    bl      _cmp_put8
    movs    r0, #(COMP_MAX_CONTACTS / 2)
    bl      _cmp_put8
    movs    r0, #COMP_MAX_CHANNELS
    bl      _cmp_put8
    ldr     r0, =g_comp_ble_pin
    ldr     r0, [r0]
    cmp     r0, #0
    bne     2f
    ldrb    r1, [r4, #NODE_OFF_BOARD_ID]
    cmp     r1, #BOARD_PROMICRO
    it      eq
    ldreq   r0, =123456
2:  bl      _cmp_put32
    ldr     r0, =.Ls_cmp_build
    movs    r1, #12
    bl      _cmp_put_padded
    ldr     r0, =.Ls_cmp_mfr
    movs    r1, #40
    bl      _cmp_put_padded
    ldr     r0, =.Ls_cmp_fw
    movs    r1, #20
    bl      _cmp_put_padded
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    ands    r0, r0, #1              /* repeat_enabled */
    bl      _cmp_put8
    ldr     r0, =g_comp_hash_mode
    ldrb    r0, [r0]
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- CMD_APP_START (1) -> RESP_CODE_SELF_INFO (5) --- */
.Lcmd_app_start:
    movs    r0, #0
    ldr     r1, =g_comp_contact_iter
    str     r0, [r1]                /* stop any left-over contacts iterator */
    movs    r0, #RESP_CODE_SELF_INFO
    bl      _cmp_put8
    ldrb    r0, [r4, #NODE_OFF_ROLE]
    cbnz    r0, 1f
    movs    r0, #MC_ADV_TYPE_CHAT
1:
    bl      _cmp_put8
    ldrb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    bl      _cmp_put8
    movs    r0, #22                 /* max tx power */
    bl      _cmp_put8
    add     r0, r4, #NODE_OFF_PUB_KEY
    movs    r1, #MC_PUB_KEY_SIZE
    bl      _cmp_put_bytes
    ldr     r0, [r4, #NODE_OFF_LAT]
    bl      _cmp_put32
    ldr     r0, [r4, #NODE_OFF_LON]
    bl      _cmp_put32
    ldr     r1, =g_comp_multi_acks;  ldrb r0, [r1]; bl _cmp_put8
    ldr     r1, =g_comp_loc_policy;  ldrb r0, [r1]; bl _cmp_put8
    ldr     r1, =g_comp_telem_modes; ldrb r0, [r1]; bl _cmp_put8
    ldr     r1, =g_comp_manual_add;  ldrb r0, [r1]; bl _cmp_put8
    /* freq_khz = freq_hz / 1000 */
    ldr     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    movw    r1, #1000
    udiv    r0, r0, r1
    bl      _cmp_put32
    /* bw_hz */
    ldr     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    bl      _cmp_put32
    ldrb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    bl      _cmp_put8
    ldrb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    bl      _cmp_put8
    /* node_name (NUL-terminated, max 31 bytes) */
    add     r5, r4, #NODE_OFF_NAME
    movs    r6, #0
.Las_name:
    cmp     r6, #31
    bhs     .Lcmp_finish
    ldrb    r0, [r5, r6]
    cmp     r0, #0
    beq     .Lcmp_finish
    bl      _cmp_put8
    adds    r6, r6, #1
    b       .Las_name

/* --- CMD_GET_CHANNEL (31) -> RESP_CODE_CHANNEL_INFO (18) + idx(1) + name(32) + key(16) --- */
.Lcmd_get_channel:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r1, [r5, #1]
    cmp     r1, #COMP_MAX_CHANNELS
    bhs     .Lcmp_err_notfound
    movs    r0, #RESP_CODE_CHANNEL_INFO
    bl      _cmp_put8
    ldrb    r0, [r5, #1]
    bl      _cmp_put8
    ldrb    r1, [r5, #1]
    ldr     r2, =g_comp_channels
    movs    r3, #COMP_CHAN_STRIDE
    mla     r5, r1, r3, r2          /* r5 = channel slot */
    adds    r0, r5, #4              /* name[32] */
    movs    r1, #32
    bl      _cmp_put_padded
    adds    r0, r5, #36             /* secret[0..15] */
    movs    r1, #16
    bl      _cmp_put_bytes
    b       .Lcmp_finish

/* --- CMD_SET_CHANNEL (32) -> [32, idx, name32, key16] --- */
.Lcmd_set_channel:
    cmp     r6, #66
    bhs     .Lcmp_err_unsup         /* 256-bit keys unsupported per cmd.rs:620 */
    cmp     r6, #50
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]
    cmp     r0, #COMP_MAX_CHANNELS
    bhs     .Lcmp_err_notfound
    adds    r1, r5, #2              /* name32 */
    adds    r2, r5, #34             /* key16 */
    movs    r3, #16
    bl      mc_companion_set_channel
    b       .Lcmp_ok

/* --- CMD_SEND_CHANNEL_TXT_MSG (3): [3, txt_type, chan_idx, ts_le32, text...] --- */
.Lcmd_send_chan_txt:
    cmp     r6, #7
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]            /* txt_type */
    cmp     r0, #0
    bne     .Lcmp_err_unsup
    ldrb    r1, [r5, #2]            /* chan_idx */
    cmp     r1, #COMP_MAX_CHANNELS
    bhs     .Lcmp_err_notfound

    ldr     r2, =g_comp_channels
    movs    r3, #COMP_CHAN_STRIDE
    mla     r2, r1, r3, r2          /* r2 = slot */
    ldrb    r0, [r2, #0]            /* slot->used */
    cmp     r0, #0
    beq     .Lcmp_err_notfound

    /* Build plaintext on stack (184B aligned): [ts4 | 0 | "<node_name>: <text>"] */
    sub     sp, sp, #184
    str     r2, [sp, #176]          /* save slot ptr on stack */
    adds    r0, r5, #3
    bl      _cmp_get_u32
    cbnz    r0, 1f
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
1:
    strb    r0, [sp, #0]
    lsrs    r1, r0, #8;  strb r1, [sp, #1]
    lsrs    r1, r0, #16; strb r1, [sp, #2]
    lsrs    r1, r0, #24; strb r1, [sp, #3]
    movs    r0, #0
    strb    r0, [sp, #4]            /* TXT_TYPE_PLAIN = 0 */

    movs    r3, #5                  /* pos in plaintext */
    add     r1, r4, #NODE_OFF_NAME
2:
    cmp     r3, #36                 /* 5 + 31 */
    bhs     3f
    ldrb    r0, [r1], #1
    cbz     r0, 3f
    strb    r0, [sp, r3]
    adds    r3, r3, #1
    b       2b
3:
    movs    r0, #':'
    strb    r0, [sp, r3]; adds r3, r3, #1
    movs    r0, #' '
    strb    r0, [sp, r3]; adds r3, r3, #1

    /* Copy message text from r5+7 .. r5+r6, stopping at NUL or pos == 165 (5 + 160) */
    movs    r1, #7
4:
    cmp     r1, r6
    bhs     5f
    cmp     r3, #165
    bhs     5f
    ldrb    r0, [r5, r1]
    cbz     r0, 5f
    strb    r0, [sp, r3]
    adds    r3, r3, #1
    adds    r1, r1, #1
    b       4b
5:
    /* Encrypt into g_comp_tx_pkt */
    ldr     r5, [sp, #176]          /* r5 = channel slot */
    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]
    movs    r0, #((MC_PT_GRP_TXT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r6, #PKT_OFF_PATH_LEN]

    ldrb    r0, [r5, #1]            /* slot->hash */
    strb    r0, [r6, #PKT_OFF_PAYLOAD]

    adds    r0, r5, #36             /* secret32 */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 1)
    mov     r2, sp
    /* r3 = plaintext len */
    bl      mc_encrypt_then_mac
    adds    r0, r0, #1
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    add     sp, sp, #184

    /* Apply path_hash_mode & regional TransportKey scope, then mark own packet seen */
    mov     r0, r6
    bl      _cmp_apply_flood_scope
    mov     r0, r4
    mov     r1, r6
    bl      _cmp_mark_own_pkt

    /* Flag pending TX packet for main loop */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok
    .ltorg

/* --- CMD_SEND_CHANNEL_DATA (62): [62, idx, path_len, opt path..., dt_le16, payload...] --- */
.Lcmd_send_chan_data:
    cmp     r6, #5                  /* min: [62, idx, 0xFF, dt_lo, dt_hi] */
    blo     .Lcmp_err_illegal
    ldrb    r1, [r5, #1]            /* chan_idx */
    ldrb    r2, [r5, #2]            /* path_len */
    movs    r3, #0                  /* path_bytes = 0 */
    cmp     r2, #OUT_PATH_UNKNOWN
    beq     .Lscd_plen_ok
    mov     r0, r2
    push    {r1, r2}
    bl      _cmp_path_bytes         /* r0 = path_bytes, r1 = valid */
    mov     r3, r0
    mov     r12, r1
    pop     {r1, r2}
    cmp     r12, #0
    beq     .Lcmp_err_illegal
.Lscd_plen_ok:
    adds    r12, r3, #5             /* 3 + path_bytes + 2 (data_type) */
    cmp     r6, r12
    blo     .Lcmp_err_illegal

    /* Read data_type_le16 at r5 + 3 + path_bytes; 0 is reserved -> ILLEGAL_ARG */
    adds    r0, r5, #3
    add     r0, r0, r3
    ldrb    r12, [r0, #0]
    push    {r1, r2, r3}
    ldrb    r1, [r0, #1]
    orr     r12, r12, r1, lsl #8
    pop     {r1, r2, r3}
    cmp     r12, #0
    beq     .Lcmp_err_illegal

    /* Check payload_len <= MAX_GROUP_DATA_LENGTH (165) */
    adds    r0, r3, #5
    subs    r0, r6, r0              /* r0 = payload_len */
    cmp     r0, #MAX_GROUP_DATA_LENGTH
    bhi     .Lcmp_err_illegal

    /* Check channel idx & slot->used */
    cmp     r1, #COMP_MAX_CHANNELS
    bhs     .Lcmp_err_notfound
    push    {r0, r2, r3, r12}
    ldr     r2, =g_comp_channels
    movs    r3, #COMP_CHAN_STRIDE
    mla     r2, r1, r3, r2          /* r2 = slot */
    ldrb    r1, [r2, #0]
    cmp     r1, #0
    bne     .Lscd_have_ch
    pop     {r0, r2, r3, r12}
    b       .Lcmp_err_notfound

.Lscd_have_ch:
    /* Stack: [r0=pay_len, r2_orig=path_len, r3_orig=path_bytes, r12=data_type]; r2 = ch_slot */
    mov     r1, r2                  /* r1 = ch_slot */
    pop     {r0, r2, r3, r12}
    /* Allocate 184B plaintext scratch on stack: [dt_lo, dt_hi, pay_len_u8, payload...] */
    sub     sp, sp, #184
    str     r1, [sp, #172]          /* ch_slot */
    str     r2, [sp, #176]          /* path_len */
    str     r3, [sp, #180]          /* path_bytes */

    strb    r12, [sp, #0]
    lsr     r1, r12, #8
    strb    r1, [sp, #1]
    strb    r0, [sp, #2]

    adds    r1, r5, #5
    add     r1, r1, r3              /* payload src */
    movs    r2, #0
1:  cmp     r2, r0
    bhs     2f
    ldrb    r12, [r1, r2]
    adds    r3, r2, #3
    strb    r12, [sp, r3]
    adds    r2, r2, #1
    b       1b
2:  adds    r3, r0, #3              /* plain_len = 3 + payload_len */

    ldr     r1, [sp, #172]          /* ch_slot */
    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]
    ldrb    r0, [r1, #1]            /* ch.hash */
    strb    r0, [r6, #PKT_OFF_PAYLOAD]

    adds    r0, r1, #36             /* ch.secret */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 1)
    mov     r2, sp
    bl      mc_encrypt_then_mac
    adds    r0, r0, #1
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    ldr     r2, [sp, #176]          /* path_len */
    ldr     r3, [sp, #180]          /* path_bytes */
    add     sp, sp, #184

    cmp     r2, #OUT_PATH_UNKNOWN
    beq     .Lscd_flood
    movs    r0, #((MC_PT_GRP_DATA << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r6, #PKT_OFF_HEADER]
    strb    r2, [r6, #PKT_OFF_PATH_LEN]
    movs    r0, #0
3:  cmp     r0, r3
    bhs     .Lscd_mark
    adds    r1, r5, #3
    ldrb    r1, [r1, r0]
    adds    r2, r6, #PKT_OFF_PATH
    strb    r1, [r2, r0]
    adds    r0, r0, #1
    b       3b

.Lscd_flood:
    movs    r0, #((MC_PT_GRP_DATA << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r6, #PKT_OFF_PATH_LEN]
    mov     r0, r6
    bl      _cmp_apply_flood_scope

.Lscd_mark:
    mov     r0, r4
    mov     r1, r6
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SEND_TXT_MSG (2): [2, txt_type, attempt, ts4, prefix6, text...] --- */
.Lcmd_send_txt:
    cmp     r6, #14
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]            /* txt_type */
    cmp     r0, #0
    beq     1f
    cmp     r0, #1
    beq     1f
    cmp     r0, #3
    beq     1f
    b       .Lcmp_err_unsup
1:
    /* Stack scratch (304B, 8B aligned):
     *   sp+0..7     arg5/arg6
     *   sp+8..39    peer_pub32
     *   sp+40..71   secret32
     *   sp+72..103  sha_out32
     *   sp+104..287 temp[184]
     *   sp+288      u32 temp_len
     *   sp+292      u32 contact_slot_ptr
     *   sp+296      u32 expected_ack
     */
    sub     sp, sp, #304
    movs    r0, #0
    str     r0, [sp, #0]            /* out_name32 = NULL */
    add     r0, sp, #292
    str     r0, [sp, #4]            /* &contact_slot_ptr */
    mov     r0, r4
    adds    r1, r5, #7              /* prefix6 */
    movs    r2, #6
    add     r3, sp, #8              /* peer_pub32 */
    bl      _comp_lookup_peer_slot
    cmp     r0, #0
    beq     .Lsnd_txt_nf

    /* Measure C-string length of text at r5[13..r6) and enforce MAX_TEXT_LEN = 160 (158 if plain & attempt>3) */
    movs    r3, #0
    movs    r1, #13
2:  cmp     r1, r6
    bhs     3f
    ldrb    r0, [r5, r1]
    cbz     r0, 3f
    adds    r3, r3, #1
    adds    r1, r1, #1
    b       2b
3:  cmp     r3, #160
    bhi     .Lsnd_txt_full
    ldrb    r0, [r5, #1]            /* txt_type */
    cmp     r0, #0
    bne     4f
    ldrb    r1, [r5, #2]            /* attempt */
    cmp     r1, #3
    bls     4f
    cmp     r3, #158
    bhi     .Lsnd_txt_full
4:  str     r3, [sp, #288]          /* text_len */

    /* Derive ECDH shared secret: mc_ed25519_key_exchange(node->prv64, peer_pub32, secret32) */
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, sp, #8
    add     r2, sp, #40
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lsnd_txt_full

    /* Timestamp: for txt_type == 0 use frame ts (or rtc_sec if 0); for CLI_DATA/CLI_COMMAND use _cmp_unique_ts! */
    ldrb    r0, [r5, #1]
    cmp     r0, #0
    bne     .Lsnd_txt_uniq_ts
    adds    r0, r5, #3
    bl      _cmp_get_u32
    cbnz    r0, .Lsnd_txt_have_ts
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    b       .Lsnd_txt_have_ts
.Lsnd_txt_uniq_ts:
    mov     r0, r4
    bl      _cmp_unique_ts
.Lsnd_txt_have_ts:
    add     r2, sp, #104
    strb    r0, [r2, #0]
    lsrs    r1, r0, #8;  strb r1, [r2, #1]
    lsrs    r1, r0, #16; strb r1, [r2, #2]
    lsrs    r1, r0, #24; strb r1, [r2, #3]

    ldrb    r0, [r5, #1]            /* txt_type */
    ldrb    r1, [r5, #2]            /* attempt */
    and     r1, r1, #3
    orr     r0, r1, r0, lsl #2
    strb    r0, [r2, #4]

    ldr     r3, [sp, #288]          /* text_len */
    movs    r1, #0
5:  cmp     r1, r3
    bhs     6f
    adds    r0, r5, #13
    ldrb    r0, [r0, r1]
    adds    r12, r1, #5
    strb    r0, [r2, r12]
    adds    r1, r1, #1
    b       5b
6:  adds    r3, r3, #5              /* base temp_len = 5 + text_len */
    str     r3, [sp, #288]

    /* Compute expected ACK = SHA256(temp[0..5+text_len] || self_pub[0..32])[0..3] if txt_type == 0 */
    ldrb    r0, [r5, #1]
    cmp     r0, #0
    bne     .Lsnd_txt_noack

    sub     sp, sp, #112            /* 108B sha256 ctx + 4B pad */
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #(112 + 104)
    ldr     r2, [sp, #(112 + 288)]
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, r4, #NODE_OFF_PUB_KEY
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 72)     /* sha_out32 */
    bl      mc_sha256_final
    add     sp, sp, #112

    /* If attempt > 3 on TXT_TYPE_PLAIN, append [0, attempt] AFTER hashing (cmd.rs:909-912)! */
    ldrb    r1, [r5, #2]
    cmp     r1, #3
    bls     7f
    ldr     r3, [sp, #288]
    add     r2, sp, #104
    movs    r0, #0
    strb    r0, [r2, r3]
    adds    r3, r3, #1
    strb    r1, [r2, r3]
    adds    r3, r3, #1
    str     r3, [sp, #288]
7:
    add     r0, sp, #72
    bl      _cmp_get_u32
    str     r0, [sp, #296]          /* expected_ack */

    /* Record expected ACK in 32-slot table */
    mov     r1, r0
    movs    r0, #0
    ldr     r2, [r4, #NODE_OFF_UPTIME_MS]
    add     r3, sp, #8              /* peer_pub32 */
    bl      mc_ack_table_add
    b       .Lsnd_txt_enc

.Lsnd_txt_noack:
    movs    r0, #0
    str     r0, [sp, #296]

.Lsnd_txt_enc:
    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]
    movs    r0, #(MC_PT_TXT_MSG << 2)
    strb    r0, [r6, #PKT_OFF_HEADER]

    ldrb    r0, [sp, #8]            /* dest_hash = peer_pub[0] */
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY] /* src_hash = self_pub[0] */
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]

    add     r0, sp, #40             /* secret32 */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    add     r2, sp, #104            /* temp */
    ldr     r3, [sp, #288]          /* temp_len */
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    mov     r0, r4
    mov     r1, r6
    ldr     r2, [sp, #292]          /* contact_slot_ptr (NULL if neighbor) */
    bl      _cmp_route_to_contact   /* r0 = sent_flag (1=flood, 0=direct) */
    mov     r6, r0
    ldr     r5, [sp, #296]          /* expected_ack */
    add     sp, sp, #304

    /* Reply: [RESP_CODE_SENT (6), sent_flag (1=flood, 0=direct), expected_ack (4), est_timeout_ms (4)] */
    movs    r0, #RESP_CODE_SENT
    bl      _cmp_put8
    mov     r0, r6
    bl      _cmp_put8
    mov     r0, r5
    bl      _cmp_put32
    movw    r0, #5000
    bl      _cmp_put32
    b       .Lcmp_finish

.Lsnd_txt_nf:
    add     sp, sp, #304
    b       .Lcmp_err_notfound
.Lsnd_txt_full:
    add     sp, sp, #304
    b       .Lcmp_err_full
    .ltorg

/* --- CMD_GET_DEVICE_TIME (5) -> RESP_CODE_CURR_TIME (9) + u32 LE --- */
.Lcmd_get_time:
    movs    r0, #RESP_CODE_CURR_TIME
    bl      _cmp_put8
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    bl      _cmp_put32
    b       .Lcmp_finish

/* --- CMD_SET_DEVICE_TIME (6) -> RESP_CODE_OK (0) --- */
.Lcmd_set_time:
    cmp     r6, #5
    blo     .Lcmp_err_arg
    adds    r0, r5, #1
    bl      _cmp_get_u32
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    mov     r0, r4
    movs    r1, #TIME_CLOCK_APPROX
    bl      mc_timesync_note_set
    ldr     r1, =g_comp_ts_dirty
    movs    r0, #1
    strb    r0, [r1]
    b       .Lcmp_ok

/* --- CMD_SET_ADVERT_LATLON (14) -> RESP_CODE_OK (0) --- */
.Lcmd_set_latlon:
    cmp     r6, #9
    blo     .Lcmp_err_arg
    adds    r0, r5, #1
    bl      _cmp_get_u32
    str     r0, [r4, #NODE_OFF_LAT]
    adds    r0, r5, #5
    bl      _cmp_get_u32
    str     r0, [r4, #NODE_OFF_LON]
    b       .Lcmp_ok

/* --- CMD_SET_ADVERT_NAME (8) -> RESP_CODE_OK (0) --- */
.Lcmd_set_name:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    subs    r2, r6, #1
    cmp     r2, #31
    it      hi
    movhi   r2, #31
    add     r3, r4, #NODE_OFF_NAME
    adds    r1, r5, #1
    movs    r0, #0
.Lsn_loop:
    cmp     r0, r2
    bhs     .Lsn_end
    ldrb    r6, [r1, r0]
    cbz     r6, .Lsn_end
    strb    r6, [r3, r0]
    adds    r0, r0, #1
    b       .Lsn_loop
.Lsn_end:
    movs    r6, #0
    strb    r6, [r3, r0]
    ldr     r1, =g_comp_name_dirty
    movs    r0, #1
    str     r0, [r1]
    b       .Lcmp_ok

/* --- CMD_SET_RADIO_PARAMS (11) --- */
.Lcmd_set_radio:
    cmp     r6, #11
    blo     .Lcmp_err_arg
    adds    r0, r5, #1
    bl      _cmp_get_u32            /* freq_khz */
    ldr     r1, =150000
    cmp     r0, r1
    blo     .Lcmp_err_arg
    ldr     r1, =2500000
    cmp     r0, r1
    bhi     .Lcmp_err_arg
    mov     r12, r0                 /* save freq_khz */

    adds    r0, r5, #5
    bl      _cmp_get_u32            /* bw_hz */
    movw    r1, #7000
    cmp     r0, r1
    blo     .Lcmp_err_arg
    ldr     r1, =500000
    cmp     r0, r1
    bhi     .Lcmp_err_arg
    mov     r2, r0                  /* bw_hz */

    ldrb    r3, [r5, #9]            /* sf */
    cmp     r3, #5
    blo     .Lcmp_err_arg
    cmp     r3, #12
    bhi     .Lcmp_err_arg

    ldrb    r6, [r5, #10]           /* cr */
    cmp     r6, #5
    blo     .Lcmp_err_arg
    cmp     r6, #8
    bhi     .Lcmp_err_arg

    /* Store params: freq_hz = freq_khz * 1000 */
    movw    r1, #1000
    mul     r0, r12, r1
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    str     r2, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    strb    r3, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    strb    r6, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    cmp     r3, #8
    ite     ls
    movls   r0, #32
    movhi   r0, #16
    strh    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)]
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_RADIO_DIRTY
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SET_RADIO_TX_POWER (12) --- */
.Lcmd_set_tx:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrsb   r0, [r5, #1]
    cmp     r0, #-9
    blt     .Lcmp_err_arg
    cmp     r0, #22
    bgt     .Lcmp_err_arg
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_RADIO_DIRTY
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SEND_SELF_ADVERT (7): [7, opt_is_flood] --- */
.Lcmd_send_advert:
    movs    r2, #0
    cmp     r6, #2
    blo     1f
    ldrb    r0, [r5, #1]
    cmp     r0, #1
    it      eq
    moveq   r2, #1
1:  push    {r2}
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      mc_advert_build_packet
    pop     {r2}
    ldr     r1, =g_comp_tx_pkt
    cmp     r2, #0
    beq     .Lsadv_zero_hop
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    mov     r0, r1
    bl      _cmp_apply_flood_scope
    b       .Lsadv_mark
.Lsadv_zero_hop:
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    strh    r0, [r1, #PKT_OFF_TC0]
    strh    r0, [r1, #PKT_OFF_TC1]
.Lsadv_mark:
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_GET_CONTACTS (4) -> RESP_CODE_CONTACTS_START (2) + u32 count (+ async iterator) --- */
.Lcmd_get_contacts:
    movs    r0, #0
    cmp     r6, #5
    blo     1f
    adds    r0, r5, #1
    bl      _cmp_get_u32
1:
    ldr     r1, =g_comp_contact_since
    str     r0, [r1]
    movs    r0, #0
    ldr     r1, =g_comp_contact_max_ts
    str     r0, [r1]
    movs    r0, #1                  /* start at idx 0 -> iter = 1 */
    ldr     r1, =g_comp_contact_iter
    str     r0, [r1]

    movs    r0, #RESP_CODE_CONTACTS_START
    bl      _cmp_put8
    ldr     r0, =g_comp_contact_cnt
    ldr     r0, [r0]
    bl      _cmp_put32
    b       .Lcmp_finish

/* --- CMD_ADD_UPDATE_CONTACT (9): [9, pub32, type, flags, plen, path64, name32, ts4...] --- */
.Lcmd_add_contact:
    cmp     r6, #36
    blo     .Lcmp_err_arg
    /* Find existing slot by 32B pubkey or append */
    ldr     r1, =g_comp_contact_cnt
    ldr     r2, [r1]
    ldr     r3, =g_comp_contacts
    movs    r12, #0
.Lac_scan:
    cmp     r12, r2
    bhs     .Lac_new
    movs    r0, #0
1:
    adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     .Lac_next
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    b       .Lac_fill
.Lac_next:
    add     r3, r3, #COMP_CONT_STRIDE
    adds    r12, r12, #1
    b       .Lac_scan
.Lac_new:
    cmp     r2, #COMP_MAX_CONTACTS
    blo     1f
    /* Overwrite last slot if full */
    ldr     r3, =g_comp_contacts + ((COMP_MAX_CONTACTS - 1) * COMP_CONT_STRIDE)
    b       .Lac_zero
1:
    adds    r2, r2, #1
    ldr     r1, =g_comp_contact_cnt
    str     r2, [r1]
.Lac_zero:
    movs    r0, #0
    movs    r1, #0
2:  str     r0, [r3, r1]; adds r1, r1, #4; cmp r1, #COMP_CONT_STRIDE; blo 2b
.Lac_fill:
    /* Copy pubkey[32] */
    movs    r0, #0
3:  adds    r1, r5, #1; ldrb r1, [r1, r0]; strb r1, [r3, r0]; adds r0, r0, #1; cmp r0, #32; blo 3b
    ldrb    r0, [r5, #33]; strb r0, [r3, #64]   /* adv_type */
    ldrb    r0, [r5, #34]; strb r0, [r3, #65]   /* flags */
    ldrb    r0, [r5, #35]; strb r0, [r3, #66]   /* out_path_len */
    cmp     r6, #100
    blo     5f
    movs    r0, #0
4:  adds    r1, r5, #36; ldrb r1, [r1, r0]; adds r2, r3, #68; strb r1, [r2, r0]
    adds    r0, r0, #1; cmp r0, #64; blo 4b
5:
    cmp     r6, #132
    blo     7f
    movs    r0, #0
6:  adds    r1, r5, #100; ldrb r1, [r1, r0]; adds r2, r3, #32; strb r1, [r2, r0]
    adds    r0, r0, #1; cmp r0, #31; blo 6b
    movs    r1, #0; strb r1, [r3, #63]
7:
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [r3, #136]          /* lastmod */
    b       .Lcmp_ok

/* --- CMD_REMOVE_CONTACT (15) --- */
.Lcmd_rem_contact:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    ldr     r1, =g_comp_contact_cnt
    ldr     r2, [r1]
    ldr     r3, =g_comp_contacts
    movs    r12, #0
.Lrc_scan:
    cmp     r12, r2
    bhs     .Lcmp_err_notfound
    movs    r0, #0
1:
    adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     .Lrc_next
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    /* Shift remaining slots down */
    subs    r2, r2, #1
    ldr     r1, =g_comp_contact_cnt
    str     r2, [r1]
.Lrc_shift:
    cmp     r12, r2
    bhs     .Lcmp_ok
    add     r1, r3, #COMP_CONT_STRIDE
    movs    r0, #0
2:  ldr     r6, [r1, r0]; str r6, [r3, r0]; adds r0, r0, #4; cmp r0, #COMP_CONT_STRIDE; blo 2b
    mov     r3, r1
    adds    r12, r12, #1
    b       .Lrc_shift
.Lrc_next:
    add     r3, r3, #COMP_CONT_STRIDE
    adds    r12, r12, #1
    b       .Lrc_scan

/* --- CMD_GET_CONTACT_BY_KEY (30) --- */
.Lcmd_get_contact_key:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    ldr     r2, =g_comp_contact_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_contacts
    movs    r12, #0
.Lgck_scan:
    cmp     r12, r2
    bhs     .Lcmp_err_notfound
    movs    r0, #0
1:
    adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     .Lgck_next
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    mov     r5, r3
    movs    r0, #RESP_CODE_CONTACT
    bl      _cmp_put8
    mov     r0, r5; movs r1, #32; bl _cmp_put_bytes
    ldrb    r0, [r5, #64]; bl _cmp_put8
    ldrb    r0, [r5, #65]; bl _cmp_put8
    ldrb    r0, [r5, #66]; bl _cmp_put8
    adds    r0, r5, #68; movs r1, #64; bl _cmp_put_bytes
    adds    r0, r5, #32; movs r1, #32; bl _cmp_put_bytes
    ldr     r0, [r5, #132]; bl _cmp_put32
    ldr     r0, [r5, #140]; bl _cmp_put32
    ldr     r0, [r5, #144]; bl _cmp_put32
    ldr     r0, [r5, #136]; bl _cmp_put32
    b       .Lcmp_finish
.Lgck_next:
    add     r3, r3, #COMP_CONT_STRIDE
    adds    r12, r12, #1
    b       .Lgck_scan

/* --- CMD_SYNC_NEXT_MESSAGE (10) -> pop from RX queue or RESP_CODE_NO_MORE_MSGS (10) --- */
.Lcmd_sync_msg:
    mov     r0, r8
    bl      mc_companion_pop_msg
    cmp     r0, #0
    beq     1f
    mov     r9, r0
    b       .Lcmp_finish
1:
    movs    r0, #RESP_CODE_NO_MORE_MSGS
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- CMD_GET_BATT_AND_STORAGE (20) -> RESP_CODE_BATT_STORAGE (12) + mv(2) + used(4) + total(4) --- */
.Lcmd_get_batt:
    movs    r0, #RESP_CODE_BATT_STORAGE
    bl      _cmp_put8
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]
    bl      _cmp_put16
    movs    r0, #4                  /* used_kb */
    bl      _cmp_put32
    movs    r0, #64                 /* total_kb */
    bl      _cmp_put32
    b       .Lcmp_finish

/* --- CMD_EXPORT_PRIVATE_KEY (23) -> RESP_CODE_PRIVATE_KEY (14) + prv64 --- */
.Lcmd_export_prv:
    movs    r0, #RESP_CODE_PRIVATE_KEY
    bl      _cmp_put8
    add     r0, r4, #NODE_OFF_PRV_KEY
    movs    r1, #MC_PRV_KEY_SIZE
    bl      _cmp_put_bytes
    b       .Lcmp_finish

/* --- CMD_REBOOT (19) --- */
.Lcmd_reboot:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_REBOOT
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SET_DEFAULT_FLOOD_SCOPE (63) — Phase 2 #57 --- */
.Lcmd_set_flood_scope:
    cmp     r6, #1
    beq     .Lsfs_clear
    cmp     r6, #48                 /* 1 + 31 + 16 */
    blo     .Lcmp_err_arg
    adds    r1, r5, #1
    movs    r2, #0
.Lsfs_scan:
    cmp     r2, #31
    bhs     .Lcmp_err_arg
    ldrb    r0, [r1, r2]
    cbz     r0, .Lsfs_got_len
    adds    r2, r2, #1
    b       .Lsfs_scan
.Lsfs_got_len:
    cmp     r2, #0
    beq     .Lcmp_err_arg
    ldr     r3, =g_comp_scope_name
    movs    r0, #0
.Lsfs_cpy_name:
    ldrb    r12, [r1, r0]
    strb    r12, [r3, r0]
    adds    r0, r0, #1
    cmp     r0, r2
    blo     .Lsfs_cpy_name
    movs    r12, #0
    strb    r12, [r3, r2]
    ldr     r3, =g_comp_scope_key
    adds    r1, r5, #32
    movs    r0, #0
.Lsfs_cpy_key:
    ldrb    r12, [r1, r0]
    strb    r12, [r3, r0]
    adds    r0, r0, #1
    cmp     r0, #16
    blo     .Lsfs_cpy_key
    b       .Lcmp_ok

.Lsfs_clear:
    ldr     r3, =g_comp_scope_name
    movs    r0, #0
    strb    r0, [r3, #0]
    ldr     r3, =g_comp_scope_key
    str     r0, [r3, #0]
    str     r0, [r3, #4]
    str     r0, [r3, #8]
    str     r0, [r3, #12]
    b       .Lcmp_ok

/* --- CMD_GET_DEFAULT_FLOOD_SCOPE (64) --- */
.Lcmd_get_flood_scope:
    movs    r0, #RESP_CODE_DEFAULT_FLOOD_SCOPE
    bl      _cmp_put8
    ldr     r0, =g_comp_scope_name
    ldrb    r1, [r0, #0]
    cmp     r1, #0
    beq     .Lcmp_finish
    movs    r1, #31
    bl      _cmp_put_padded
    ldr     r0, =g_comp_scope_key
    movs    r1, #16
    bl      _cmp_put_bytes
    b       .Lcmp_finish
    .ltorg

/* --- CMD_RESET_PATH (13): [13, pub32] -> reset out_path_len = 0xFF --- */
.Lcmd_reset_path:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    ldr     r2, =g_comp_contact_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_contacts
    movs    r12, #0
1:  cmp     r12, r2
    bhs     .Lcmp_ok
    movs    r0, #0
2:  adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     3f
    adds    r0, r0, #1
    cmp     r0, #32
    blo     2b
    movs    r0, #0xFF
    strb    r0, [r3, #66]
    b       .Lcmp_ok
3:  add     r3, r3, #COMP_CONT_STRIDE
    adds    r12, r12, #1
    b       1b

/* --- CMD_SET_DEVICE_PIN (37): [37, pin_le32] --- */
.Lcmd_set_pin:
    cmp     r6, #5
    blo     .Lcmp_err_arg
    adds    r0, r5, #1
    bl      _cmp_get_u32
    cmp     r0, #0
    beq     1f
    ldr     r1, =100000
    cmp     r0, r1
    blo     .Lcmp_err_arg
    ldr     r1, =999999
    cmp     r0, r1
    bhi     .Lcmp_err_arg
1:  ldr     r1, =g_comp_ble_pin
    str     r0, [r1]
    ldr     r1, =g_comp_pin_dirty
    movs    r0, #1
    str     r0, [r1]
    b       .Lcmp_ok

/* --- CMD_GET_CUSTOM_VARS (40) -> [21, "gps:X,screen:...,led:X,flood_guard:X,time_sync:<mode>"] --- */
.Lcmd_get_custom_vars:
    movs    r0, #RESP_CODE_CUSTOM_VARS
    bl      _cmp_put8
    ldr     r0, =.Ls_cv_gps
    movs    r1, #4
    bl      _cmp_put_bytes
    ldr     r0, =g_comp_gps_en; ldrb r0, [r0]; adds r0, r0, #'0'; bl _cmp_put8
    ldr     r0, =.Ls_cv_scr
    movs    r1, #8
    bl      _cmp_put_bytes
    ldr     r0, =g_comp_screen_mode; ldrb r0, [r0]
    cmp     r0, #0; beq .Lgcv_s_auto
    cmp     r0, #2; beq .Lgcv_s_off
    ldr     r0, =.Ls_cv_manual; movs r1, #6; bl _cmp_put_bytes; b .Lgcv_led
.Lgcv_s_auto:
    ldr     r0, =.Ls_tsm_auto; movs r1, #4; bl _cmp_put_bytes; b .Lgcv_led
.Lgcv_s_off:
    ldr     r0, =.Ls_tsm_off;  movs r1, #3; bl _cmp_put_bytes
.Lgcv_led:
    ldr     r0, =.Ls_cv_led; movs r1, #5; bl _cmp_put_bytes
    ldr     r0, =g_comp_led_en; ldrb r0, [r0]; adds r0, r0, #'0'; bl _cmp_put8
    ldr     r0, =.Ls_cv_fg;  movs r1, #13; bl _cmp_put_bytes
    ldr     r0, =g_comp_fg_en; ldrb r0, [r0]; adds r0, r0, #'0'; bl _cmp_put8
    ldr     r0, =.Ls_cv_ts;  movs r1, #11; bl _cmp_put_bytes
    bl      mc_timesync_get_mode
    cmp     r0, #TIME_MODE_OFF
    bne     1f
    ldr     r0, =.Ls_tsm_off; movs r1, #3; bl _cmp_put_bytes; b .Lcmp_finish
1:  cmp     r0, #TIME_MODE_AUTO
    bne     2f
    ldr     r0, =.Ls_tsm_auto; movs r1, #4; bl _cmp_put_bytes; b .Lcmp_finish
2:  ldr     r0, =.Ls_tsm_listen; movs r1, #6; bl _cmp_put_bytes
    b       .Lcmp_finish

/* --- CMD_SET_CUSTOM_VAR (41): [41, "key:val"] --- */
.Lcmd_set_custom_var:
    cmp     r6, #4
    blo     .Lcmp_err_illegal
    adds    r1, r5, #1              /* key start */
    subs    r2, r6, #1              /* total len */
    /* Find ':' separator */
    movs    r3, #0
1:  cmp     r3, r2
    bhs     .Lcmp_ok
    ldrb    r0, [r1, r3]
    cmp     r0, #':'
    beq     2f
    adds    r3, r3, #1
    b       1b
2:  /* r1 = key (len r3), val = r1 + r3 + 1 (len = r2 - r3 - 1) */
    adds    r12, r3, #1
    add     r0, r1, r12             /* val_ptr */
    subs    r2, r2, r12             /* val_len */
    /* Trim trailing NUL/spaces on val */
3:  cmp     r2, #0
    beq     4f
    subs    r12, r2, #1
    push    {r3}
    ldrb    r3, [r0, r12]
    cmp     r3, #0;   it ne; cmpne r3, #' '
    pop     {r3}
    bne     4f
    subs    r2, r2, #1
    b       3b
4:
    /* gps:0/1/off/on -> sync g_comp_gps_en + g_ui_gps_valid + UI refresh */
    cmp     r3, #3
    bne     .Lscv_chk_led
    ldrb    r12, [r1, #0]; cmp r12, #'g'; bne .Lscv_chk_led
    ldrb    r12, [r1, #1]; cmp r12, #'p'; bne .Lscv_chk_led
    ldrb    r12, [r1, #2]; cmp r12, #'s'; bne .Lscv_chk_led
    movs    r3, #0
    cmp     r2, #0
    beq     5f
    ldrb    r12, [r0, #0]
    cmp     r12, #'1'
    beq     51f
    cmp     r12, #'o'
    bne     5f
    cmp     r2, #2
    blo     5f
    ldrb    r12, [r0, #1]
    cmp     r12, #'n'
    bne     5f
51: movs    r3, #1
5:  ldr     r1, =g_comp_gps_en
    strb    r3, [r1]
    ldr     r1, =g_ui_gps_valid
    cmp     r1, #0
    beq     52f
    cmp     r3, #0
    ite     eq
    moveq   r0, #0xFF
    movne   r0, #0
    strb    r0, [r1]
52: ldr     r1, =g_comp_ts_dirty
    movs    r0, #1
    strb    r0, [r1]
    ldr     r1, =g_comp_gps_dirty
    strb    r0, [r1]
    b       .Lcmp_ok

.Lscv_chk_led:
    cmp     r3, #3
    bne     .Lscv_chk_scr
    ldrb    r12, [r1, #0]; cmp r12, #'l'; bne .Lscv_chk_scr
    ldrb    r12, [r1, #1]; cmp r12, #'e'; bne .Lscv_chk_scr
    ldrb    r12, [r1, #2]; cmp r12, #'d'; bne .Lscv_chk_scr
    cmp     r2, #0; beq .Lcmp_err_illegal
    ldrb    r12, [r0, #0]
    cmp     r12, #'1'; beq .Lscv_led1
    cmp     r12, #'0'; beq .Lscv_led0
    cmp     r12, #'o'; bne .Lcmp_err_illegal
    cmp     r2, #2;    blo .Lcmp_err_illegal
    ldrb    r12, [r0, #1]
    cmp     r12, #'n'; beq .Lscv_led1
    cmp     r12, #'f'; beq .Lscv_led0
    b       .Lcmp_err_illegal
.Lscv_led1:
    ldr     r1, =g_comp_led_en; movs r0, #1; strb r0, [r1]; b .Lcmp_ok
.Lscv_led0:
    ldr     r1, =g_comp_led_en; movs r0, #0; strb r0, [r1]; b .Lcmp_ok

.Lscv_chk_scr:
    cmp     r3, #6
    bne     .Lscv_chk_fg
    ldrb    r12, [r1, #0]; cmp r12, #'s'; bne .Lscv_chk_fg
    ldrb    r12, [r1, #1]; cmp r12, #'c'; bne .Lscv_chk_fg
    cmp     r2, #0; beq .Lcmp_err_illegal
    ldrb    r12, [r0, #0]
    cmp     r12, #'a'; beq .Lscv_scr0
    cmp     r12, #'1'; beq .Lscv_scr0
    cmp     r12, #'0'; beq .Lscv_scr2
    cmp     r12, #'m'; beq .Lscv_scr1
    cmp     r12, #'o'; bne .Lcmp_err_illegal
    cmp     r2, #2;    blo .Lcmp_err_illegal
    ldrb    r12, [r0, #1]
    cmp     r12, #'n'; beq .Lscv_scr0
    cmp     r12, #'f'; beq .Lscv_scr2
    b       .Lcmp_err_illegal
.Lscv_scr1:
    movs    r0, #1; b .Lscv_scr_store
.Lscv_scr0:
    movs    r0, #0; b .Lscv_scr_store
.Lscv_scr2:
    movs    r0, #2
.Lscv_scr_store:
    ldr     r1, =g_comp_screen_mode; strb r0, [r1]
    ldr     r1, =g_comp_screen_dirty; movs r0, #1; strb r0, [r1]
    ldr     r1, =g_comp_gps_dirty; strb r0, [r1]
    b       .Lcmp_ok

.Lscv_chk_fg:
    cmp     r3, #11
    bne     .Lscv_chk_ts
    ldrb    r12, [r1, #0]; cmp r12, #'f'; bne .Lscv_chk_ts
    ldrb    r12, [r1, #6]; cmp r12, #'g'; bne .Lscv_chk_ts
    cmp     r2, #0; beq .Lcmp_err_illegal
    ldrb    r12, [r0, #0]
    cmp     r12, #'1'; beq .Lscv_fg1
    cmp     r12, #'0'; beq .Lscv_fg0
    cmp     r12, #'o'; bne .Lcmp_err_illegal
    cmp     r2, #2;    blo .Lcmp_err_illegal
    ldrb    r12, [r0, #1]
    cmp     r12, #'n'; beq .Lscv_fg1
    cmp     r12, #'f'; beq .Lscv_fg0
    b       .Lcmp_err_illegal
.Lscv_fg1:
    ldr     r1, =g_comp_fg_en; movs r0, #1; strb r0, [r1]; b .Lcmp_ok
.Lscv_fg0:
    ldr     r1, =g_comp_fg_en; movs r0, #0; strb r0, [r1]; b .Lcmp_ok

.Lscv_chk_ts:
    cmp     r3, #9
    bne     .Lcmp_ok
    ldrb    r12, [r1, #0]; cmp r12, #'t'; bne .Lcmp_ok
    ldrb    r12, [r1, #4]; cmp r12, #'_'; bne .Lcmp_ok
    mov     r1, r0                  /* val_ptr */
    cmp     r2, #3
    bne     5f
    ldrb    r0, [r1, #0]; cmp r0, #'n'; bne 5f
    ldrb    r0, [r1, #1]; cmp r0, #'o'; bne 5f
    ldrb    r0, [r1, #2]; cmp r0, #'w'; bne 5f
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      mc_timesync_build_req
    cmp     r0, #0
    beq     .Lcmp_ok
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok
5:  cmp     r2, #0
    beq     .Lcmp_err_illegal
    ldrb    r0, [r1, #0]
    cmp     r0, #'0'; beq .Lcv_ts_off
    cmp     r0, #'2'; beq .Lcv_ts_auto
    cmp     r0, #'a'; beq .Lcv_ts_auto
    cmp     r0, #'o'
    bne     .Lcv_ts_listen
    cmp     r2, #3
    bne     .Lcv_ts_listen
    ldrb    r0, [r1, #1]
    cmp     r0, #'f'
    bne     .Lcv_ts_listen
.Lcv_ts_off:
    movs    r0, #TIME_MODE_OFF;    bl mc_timesync_set_mode; b .Lcmp_ok
.Lcv_ts_auto:
    movs    r0, #TIME_MODE_AUTO;   bl mc_timesync_set_mode; b .Lcmp_ok
.Lcv_ts_listen:
    movs    r0, #TIME_MODE_LISTEN; bl mc_timesync_set_mode; b .Lcmp_ok
    .ltorg

/* --- CMD_SET_TUNING_PARAMS (21) & CMD_GET_TUNING_PARAMS (43) --- */
.Lcmd_set_tuning:
    cmp     r6, #9
    blo     .Lcmp_err_arg
    adds    r0, r5, #1; bl _cmp_get_u32
    ldr     r1, =g_comp_rx_delay_ms; str r0, [r1]
    adds    r0, r5, #5; bl _cmp_get_u32
    ldr     r1, =g_comp_airtime_milli; str r0, [r1]
    b       .Lcmp_ok

.Lcmd_get_tuning:
    movs    r0, #RESP_CODE_TUNING_PARAMS
    bl      _cmp_put8
    ldr     r0, =g_comp_rx_delay_ms;   ldr r0, [r0]; bl _cmp_put32
    ldr     r0, =g_comp_airtime_milli; ldr r0, [r0]; bl _cmp_put32
    b       .Lcmp_finish

/* --- CMD_SET_OTHER_PARAMS (38): [38, manual_add, opt telem, opt loc, opt multi_acks] --- */
.Lcmd_set_other_params:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]; ands r0, r0, #1
    ldr     r1, =g_comp_manual_add; strb r0, [r1]
    cmp     r6, #3; blo .Lcmp_ok
    ldrb    r0, [r5, #2]
    ldr     r1, =g_comp_telem_modes; strb r0, [r1]
    cmp     r6, #4; blo .Lcmp_ok
    ldrb    r0, [r5, #3]
    ldr     r1, =g_comp_loc_policy; strb r0, [r1]
    cmp     r6, #5; blo .Lcmp_ok
    ldrb    r0, [r5, #4]; ands r0, r0, #1
    ldr     r1, =g_comp_multi_acks; strb r0, [r1]
    b       .Lcmp_ok

/* --- CMD_GET_STATS (56): [56, type] -> [24, type, ...] --- */
.Lcmd_get_stats:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r5, [r5, #1]
    cmp     r5, #2
    bhi     .Lcmp_err_illegal
    movs    r0, #RESP_CODE_STATS_V14
    bl      _cmp_put8
    mov     r0, r5
    bl      _cmp_put8
    cmp     r5, #0
    beq     .Lst_core
    cmp     r5, #1
    beq     .Lst_radio
    ldr     r0, [r4, #NODE_OFF_RX_COUNT];  bl _cmp_put32
    ldr     r0, [r4, #NODE_OFF_TX_COUNT];  bl _cmp_put32
    ldr     r0, [r4, #NODE_OFF_TX_COUNT];  bl _cmp_put32
    movs    r0, #0;                        bl _cmp_put32
    ldr     r0, [r4, #NODE_OFF_RX_COUNT];  bl _cmp_put32
    movs    r0, #0;                        bl _cmp_put32
    ldr     r0, [r4, #NODE_OFF_ERR_COUNT]; bl _cmp_put32
    b       .Lcmp_finish
.Lst_core:
    ldrh    r0, [r4, #NODE_OFF_BATT_MV];   bl _cmp_put16
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    movw    r1, #1000
    udiv    r0, r0, r1
    bl      _cmp_put32
    movs    r0, #0;                        bl _cmp_put16
    movs    r0, #0;                        bl _cmp_put8
    b       .Lcmp_finish
.Lst_radio:
    movw    r0, #0xFF90
    bl      _cmp_put16
    movs    r0, #0xAA
    bl      _cmp_put8
    ldrb    r0, [r4, #(NODE_OFF_NEIGHBORS + 36)]
    bl      _cmp_put8
    movs    r0, #0;                        bl _cmp_put32
    movs    r0, #0;                        bl _cmp_put32
    b       .Lcmp_finish

/* --- CMD_SET_AUTOADD_CONFIG (58) & CMD_GET_AUTOADD_CONFIG (59) --- */
.Lcmd_set_autoadd:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]
    ldr     r1, =g_comp_autoadd_cfg
    strb    r0, [r1]
    cmp     r6, #3
    blo     .Lcmp_ok
    ldrb    r0, [r5, #2]
    cmp     r0, #64; it hi; movhi r0, #64
    ldr     r1, =g_comp_autoadd_hops
    strb    r0, [r1]
    b       .Lcmp_ok

.Lcmd_get_autoadd:
    movs    r0, #RESP_CODE_AUTOADD_CFG
    bl      _cmp_put8
    ldr     r0, =g_comp_autoadd_cfg;  ldrb r0, [r0]; bl _cmp_put8
    ldr     r0, =g_comp_autoadd_hops; ldrb r0, [r0]; bl _cmp_put8
    b       .Lcmp_finish

/* --- CMD_GET_ALLOWED_REPEAT_FREQ (60) --- */
.Lcmd_get_repeat_freq:
    movs    r0, #RESP_CODE_REPEAT_FREQ
    bl      _cmp_put8
    ldr     r0, =433000; bl _cmp_put32
    ldr     r0, =435000; bl _cmp_put32
    ldr     r0, =868000; bl _cmp_put32
    ldr     r0, =870000; bl _cmp_put32
    ldr     r0, =902000; bl _cmp_put32
    ldr     r0, =928000; bl _cmp_put32
    b       .Lcmp_finish

/* --- CMD_SET_FLOOD_SCOPE_KEY (54) & CMD_SET_PATH_HASH_MODE (61) --- */
.Lcmd_set_scope_key:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]
    cmp     r0, #1
    beq     2f
    cmp     r0, #0
    bne     .Lcmp_err_arg
    ldr     r1, =g_comp_send_unscoped
    strb    r0, [r1]
    ldr     r1, =g_comp_send_scope
    cmp     r6, #18
    blo     1f
    movs    r2, #0
0:  adds    r3, r2, #2
    ldrb    r3, [r5, r3]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r2, #16
    blo     0b
    b       .Lcmp_ok
1:  movs    r0, #0
    str     r0, [r1, #0]
    str     r0, [r1, #4]
    str     r0, [r1, #8]
    str     r0, [r1, #12]
    b       .Lcmp_ok
2:  ldr     r1, =g_comp_send_unscoped
    movs    r0, #1
    strb    r0, [r1]
    b       .Lcmp_ok

.Lcmd_set_hash_mode:
    cmp     r6, #3
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]
    cmp     r0, #0
    bne     .Lcmp_err_arg
    ldrb    r0, [r5, #2]
    cmp     r0, #3
    bhs     .Lcmp_err_arg
    ldr     r1, =g_comp_hash_mode
    strb    r0, [r1]
    ldrh    r1, [r4, #NODE_OFF_FLAGS]
    bic     r1, r1, #NODE_FLAG_HASH_MODE_MASK
    lsls    r0, r0, #NODE_FLAG_HASH_MODE_SHIFT
    orr     r1, r1, r0
    strh    r1, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok
    .ltorg

/* --- CMD_SHARE_CONTACT (16): [16, pub32] -> re-flood stored raw advert --- */
.Lcmd_share_contact:
    cmp     r6, #33
    blo     .Lcmp_err_illegal
    sub     sp, sp, #8
    adds    r0, r5, #1
    mov     r1, sp
    bl      _cmp_blob_get
    cmp     r0, #0
    beq     .Lshc_nf
    mov     r1, r0
    ldr     r0, [sp, #0]
    ldr     r2, =g_comp_tx_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Lshc_nf
    add     sp, sp, #8
    ldr     r1, =g_comp_tx_pkt
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    strh    r0, [r1, #PKT_OFF_TC0]
    strh    r0, [r1, #PKT_OFF_TC1]
    mov     r0, r1
    bl      _cmp_apply_flood_scope
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok
.Lshc_nf:
    add     sp, sp, #8
    b       .Lcmp_err_notfound

/* --- CMD_EXPORT_CONTACT (17): self (<33B) or contact (>=33B) --- */
.Lcmd_export_contact:
    cmp     r6, #33
    blo     .Lexp_self
    sub     sp, sp, #8
    adds    r0, r5, #1
    mov     r1, sp
    bl      _cmp_blob_get
    cmp     r0, #0
    beq     .Lexp_nf
    mov     r5, r0
    movs    r0, #RESP_CODE_EXPORT_CONTACT
    bl      _cmp_put8
    ldr     r0, [sp, #0]
    mov     r1, r5
    bl      _cmp_put_bytes
    add     sp, sp, #8
    b       .Lcmp_finish
.Lexp_nf:
    add     sp, sp, #8
    b       .Lcmp_err_notfound

.Lexp_self:
    sub     sp, sp, #528
    mov     r0, r4
    mov     r1, sp
    bl      mc_advert_build_packet
    mov     r0, sp
    add     r1, sp, #264
    bl      mc_packet_encode
    cmp     r0, #0
    ble     1f
    mov     r5, r0
    movs    r0, #RESP_CODE_EXPORT_CONTACT
    bl      _cmp_put8
    add     r0, sp, #264
    mov     r1, r5
    bl      _cmp_put_bytes
    add     sp, sp, #528
    b       .Lcmp_finish
1:  add     sp, sp, #528
    b       .Lcmp_err_notfound

/* --- CMD_IMPORT_CONTACT (18): [18, raw_advert...] --- */
.Lcmd_import_contact:
    cmp     r6, #2
    blo     .Lcmp_err_illegal
    sub     sp, sp, #528            /* Packet (264B) @ sp+0, canon_raw[256] @ sp+264 */
    adds    r0, r5, #1
    subs    r1, r6, #1
    mov     r2, sp
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Limc_bad
    ldrb    r0, [sp, #PKT_OFF_HEADER]
    lsrs    r0, r0, #MC_PH_TYPE_SHIFT
    and     r0, r0, #MC_PH_TYPE_MASK
    cmp     r0, #MC_PT_ADVERT
    bne     .Limc_bad
    mov     r0, sp
    bl      mc_advert_verify_packet
    cmp     r0, #1
    bne     .Limc_bad

    /* Canonicalize as 0-hop flood advert for share/export blob */
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [sp, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [sp, #PKT_OFF_PATH_LEN]
    strh    r0, [sp, #PKT_OFF_TC0]
    strh    r0, [sp, #PKT_OFF_TC1]
    mov     r0, sp
    add     r1, sp, #264
    bl      mc_packet_encode
    cmp     r0, #0
    ble     1f
    mov     r2, r0
    add     r0, sp, #PKT_OFF_PAYLOAD
    add     r1, sp, #264
    bl      _cmp_blob_put
1:  mov     r0, r4
    mov     r1, sp
    bl      mc_companion_upsert_advert
    add     sp, sp, #528
    b       .Lcmp_ok
.Limc_bad:
    add     sp, sp, #528
    b       .Lcmp_err_illegal
    .ltorg

/* --- CMD_IMPORT_PRIVATE_KEY (24): [24, prv64] --- */
.Lcmd_import_prv:
    cmp     r6, #65
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]
    ands    r0, r0, #7
    bne     .Lcmp_err_illegal
    ldrb    r0, [r5, #32]
    and     r0, r0, #0xC0
    cmp     r0, #0x40
    bne     .Lcmp_err_illegal
    movs    r0, #0
1:  adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    strb    r1, [r4, r0]
    adds    r0, r0, #1
    cmp     r0, #64
    blo     1b
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_derive_pub
    b       .Lcmp_ok

/* --- CMD_SEND_RAW_DATA (25): [25, path_len, path..., payload(>=4B)] --- */
.Lcmd_send_raw_data:
    cmp     r6, #6
    blo     .Lcmp_err_illegal
    ldrb    r2, [r5, #1]            /* path_len */
    mov     r0, r2
    push    {r2}
    bl      _cmp_path_bytes         /* r0=path_bytes, r1=valid */
    pop     {r2}
    cmp     r1, #0
    beq     .Lcmp_err_unsup         /* flood unsupported on RAW_DATA per cmd.rs:481 */
    adds    r3, r0, #2              /* payload start offset in frame */
    adds    r1, r3, #4
    cmp     r6, r1
    blo     .Lcmp_err_illegal       /* min 4B payload */
    subs    r1, r6, r3              /* pay_len */
    cmp     r1, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lcmp_err_full

    ldr     r12, =g_comp_tx_pkt
    push    {r4}
    movs    r4, #0
    str     r4, [r12, #0]
    str     r4, [r12, #4]
    str     r4, [r12, #8]
    movs    r4, #((MC_PT_RAW_CUSTOM << 2) | MC_ROUTE_DIRECT)
    strb    r4, [r12, #PKT_OFF_HEADER]
    strb    r2, [r12, #PKT_OFF_PATH_LEN]
    strh    r1, [r12, #PKT_OFF_PAYLOAD_LEN]
    movs    r4, #0
1:  cmp     r4, r0
    bhs     2f
    adds    r2, r5, #2
    ldrb    r2, [r2, r4]
    push    {r0}
    add     r0, r12, #PKT_OFF_PATH
    strb    r2, [r0, r4]
    pop     {r0}
    adds    r4, r4, #1
    b       1b
2:  movs    r4, #0
3:  cmp     r4, r1
    bhs     4f
    add     r2, r5, r3
    ldrb    r2, [r2, r4]
    push    {r0}
    add     r0, r12, #PKT_OFF_PAYLOAD
    strb    r2, [r0, r4]
    pop     {r0}
    adds    r4, r4, #1
    b       3b
4:  pop     {r4}
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_HAS_CONNECTION (28) & CMD_LOGOUT (29) --- */
.Lcmd_has_conn:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    ldr     r2, =g_comp_conn_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_conns
    movs    r12, #0
.Lhc_loop:
    cmp     r12, r2
    bhs     .Lcmp_err_notfound
    movs    r0, #0
1:  adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     2f
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    b       .Lcmp_ok
2:  add     r3, r3, #COMP_CONN_STRIDE
    adds    r12, r12, #1
    b       .Lhc_loop

.Lcmd_logout:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    ldr     r1, =g_comp_conn_cnt
    ldr     r2, [r1]
    ldr     r3, =g_comp_conns
    movs    r12, #0
.Llo_loop:
    cmp     r12, r2
    bhs     .Lcmp_ok
    movs    r0, #0
1:  adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     3f
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    subs    r2, r2, #1
    ldr     r1, =g_comp_conn_cnt
    str     r2, [r1]
2:  cmp     r12, r2
    bhs     .Lcmp_ok
    add     r1, r3, #COMP_CONN_STRIDE
    movs    r0, #0
4:  ldr     r6, [r1, r0]; str r6, [r3, r0]; adds r0, r0, #4; cmp r0, #COMP_CONN_STRIDE; blo 4b
    mov     r3, r1
    adds    r12, r12, #1
    b       2b
3:  add     r3, r3, #COMP_CONN_STRIDE
    adds    r12, r12, #1
    b       .Llo_loop
    .ltorg

/* --- CMD_SEND_LOGIN (26) & CMD_SEND_ANON_REQ (57) ---
 * Both send MC_PT_ANON_REQ: [dest_hash(1), self_pub(32), EtM(secret32, [ts4, payload...])] */
.Lcmd_send_login:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    subs    r0, r6, #33
    cmp     r0, #15
    bhi     .Lcmp_err_illegal
    movs    r12, #1                 /* is_login = 1 */
    b       .Lanon_common

.Lcmd_send_anon_req:
    cmp     r6, #34
    blo     .Lcmp_err_arg
    subs    r0, r6, #33
    cmp     r0, #130
    bhi     .Lcmp_err_full
    movs    r12, #0                 /* is_login = 0 */

.Lanon_common:
    /* Stack 272B: sp+0..7 args, sp+8..39 peer_pub, sp+40..71 secret32,
     * sp+72..239 plain[168], sp+240 slot_ptr, sp+244 is_login, sp+248 ts4, sp+252 plain_len */
    sub     sp, sp, #272
    str     r12, [sp, #244]
    movs    r0, #0
    str     r0, [sp, #0]
    add     r0, sp, #240
    str     r0, [sp, #4]
    mov     r0, r4
    adds    r1, r5, #1
    movs    r2, #32
    add     r3, sp, #8
    bl      _comp_lookup_peer_slot
    cmp     r0, #0
    bne     .Lanon_got_peer
    ldr     r0, [sp, #244]
    cmp     r0, #0
    bne     .Lanon_nf               /* CMD_SEND_LOGIN requires existing contact */
    /* CMD_SEND_ANON_REQ: copy pub32 from frame[1..33] directly, slot_ptr = NULL (0-hop direct) */
    movs    r0, #0
    str     r0, [sp, #240]
    movs    r1, #0
1:  adds    r2, r5, #1
    ldrb    r2, [r2, r1]
    add     r3, sp, #8
    strb    r2, [r3, r1]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     1b

.Lanon_got_peer:
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, sp, #8
    add     r2, sp, #40
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lanon_full

    mov     r0, r4
    bl      _cmp_unique_ts
    str     r0, [sp, #248]
    add     r2, sp, #72
    strb    r0, [r2, #0]
    lsrs    r1, r0, #8;  strb r1, [r2, #1]
    lsrs    r1, r0, #16; strb r1, [r2, #2]
    lsrs    r1, r0, #24; strb r1, [r2, #3]

    subs    r3, r6, #33             /* extra_len */
    ldr     r0, [sp, #244]          /* is_login */
    movs    r1, #0
2:  cmp     r1, r3
    bhs     3f
    adds    r12, r5, #33
    ldrb    r12, [r12, r1]
    cmp     r0, #0
    beq     22f
    cmp     r12, #0
    beq     3f                      /* stop password at NUL on login */
22: adds    r2, sp, #76
    strb    r12, [r2, r1]
    adds    r1, r1, #1
    b       2b
3:  adds    r1, r1, #4
    str     r1, [sp, #252]

    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]; str r0, [r6, #4]; str r0, [r6, #8]
    movs    r0, #(MC_PT_ANON_REQ << 2)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [sp, #8]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    movs    r1, #0
4:  add     r2, r4, #NODE_OFF_PUB_KEY
    ldrb    r0, [r2, r1]
    add     r2, r6, #(PKT_OFF_PAYLOAD + 1)
    strb    r0, [r2, r1]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     4b

    add     r0, sp, #40
    add     r1, r6, #(PKT_OFF_PAYLOAD + 33)
    add     r2, sp, #72
    ldr     r3, [sp, #252]
    bl      mc_encrypt_then_mac
    adds    r0, r0, #33
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    ldr     r2, [sp, #240]
    cmp     r2, #0
    bne     5f
    ldr     r0, [sp, #244]
    cmp     r0, #0
    bne     5f
    /* Transient ANON_REQ to non-contact defaults to zero-hop direct (cmd.rs:515) */
    movs    r0, #((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r6, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r6, #PKT_OFF_PATH_LEN]
    mov     r0, r4; mov r1, r6; bl _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]; orr r0, r0, #NODE_FLAG_TX_PENDING; strh r0, [r4, #NODE_OFF_FLAGS]
    movs    r5, #0
    b       6f
5:  mov     r0, r4
    mov     r1, r6
    bl      _cmp_route_to_contact
    mov     r5, r0
6:
    bl      _cmp_clear_pending_reqs
    ldr     r0, [sp, #244]
    cmp     r0, #0
    beq     7f
    add     r0, sp, #8
    bl      _cmp_get_u32
    ldr     r1, =g_comp_pending_login
    str     r0, [r1]
    mov     r6, r0
    b       8f
7:  ldr     r6, [sp, #248]
    ldr     r1, =g_comp_pending_req
    str     r6, [r1]
8:  add     sp, sp, #272
    movs    r0, #RESP_CODE_SENT; bl _cmp_put8
    mov     r0, r5;              bl _cmp_put8
    mov     r0, r6;              bl _cmp_put32
    movw    r0, #5000;           bl _cmp_put32
    b       .Lcmp_finish
.Lanon_nf:
    add     sp, sp, #272
    b       .Lcmp_err_notfound
.Lanon_full:
    add     sp, sp, #272
    b       .Lcmp_err_full
    .ltorg

/* --- Encrypted MC_PT_REQ Senders:
 *   CMD_SEND_STATUS_REQ (27):         [27, pub32]
 *   CMD_SEND_TELEMETRY_REQ (39):      [39, 0,0,0] (self) or [39, r0,r1,r2, pub32] (remote)
 *   CMD_SEND_BINARY_REQ (50):         [50, pub32, req_data...]
 *   CMD_SEND_PATH_DISCOVERY_REQ (52): [52, 0, pub32] --- */
.Lcmd_send_status_req:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    adds    r1, r5, #1              /* pub32 */
    movs    r2, #1                  /* kind = 1 (STATUS) */
    b       .Lsreq_common

.Lcmd_send_telem:
    cmp     r6, #4
    beq     .Lstelem_self
    cmp     r6, #36
    blo     .Lcmp_err_illegal
    adds    r1, r5, #4              /* pub32 */
    movs    r2, #2                  /* kind = 2 (TELEM) */
    b       .Lsreq_common

.Lstelem_self:
    movs    r0, #PUSH_CODE_TELEM_RESP; bl _cmp_put8
    movs    r0, #0;                    bl _cmp_put8
    add     r0, r4, #NODE_OFF_PUB_KEY; movs r1, #6; bl _cmp_put_bytes
    movs    r0, #1;                    bl _cmp_put8
    movs    r0, #116;                  bl _cmp_put8
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]
    adds    r0, r0, #5
    movs    r1, #10
    udiv    r5, r0, r1
    lsrs    r0, r5, #8;                bl _cmp_put8
    mov     r0, r5;                    bl _cmp_put8
    ldrb    r0, [r4, #NODE_OFF_TEMP_VALID]
    cmp     r0, #0
    beq     1f
    movs    r0, #1;                    bl _cmp_put8
    movs    r0, #LPP_TEMPERATURE;      bl _cmp_put8
    ldrh    r5, [r4, #NODE_OFF_TEMP_DC]
    lsrs    r0, r5, #8;                bl _cmp_put8
    mov     r0, r5;                    bl _cmp_put8
1:  ldr     r12, =hal_sensors_poll_lpp
    cmp     r12, #0
    beq     .Lcmp_finish
    cmp     r10, #12
    blo     .Lcmp_finish
    add     r0, r8, #8
    sub     r1, r10, #8
    sub     r2, r9, #8
    blx     r12
    add     r9, r0, #8
    b       .Lcmp_finish

.Lcmd_send_bin_req:
    cmp     r6, #34
    blo     .Lcmp_err_arg
    subs    r0, r6, #33
    cmp     r0, #160
    bhi     .Lcmp_err_full
    adds    r1, r5, #1              /* pub32 */
    movs    r2, #3                  /* kind = 3 (BINARY) */
    b       .Lsreq_common

.Lcmd_send_path_disc:
    cmp     r6, #34
    blo     .Lcmp_err_illegal
    ldrb    r0, [r5, #1]
    cmp     r0, #0
    bne     .Lcmp_err_illegal
    adds    r1, r5, #2              /* pub32 */
    movs    r2, #4                  /* kind = 4 (PATH_DISCOVERY) */

.Lsreq_common:
    /* Stack 272B: sp+0..7 args, sp+8..39 peer_pub, sp+40..71 secret32,
     * sp+72..243 plain[172], sp+244 slot_ptr, sp+248 kind, sp+252 ts4, sp+256 plain_len */
    sub     sp, sp, #272
    str     r2, [sp, #248]
    movs    r0, #0
    str     r0, [sp, #0]
    add     r0, sp, #244
    str     r0, [sp, #4]
    mov     r0, r4
    movs    r2, #32
    add     r3, sp, #8
    bl      _comp_lookup_peer_slot
    cmp     r0, #0
    beq     .Lsreq_nf

    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, sp, #8
    add     r2, sp, #40
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lsreq_full

    mov     r0, r4
    bl      _cmp_unique_ts
    str     r0, [sp, #252]
    add     r2, sp, #72
    strb    r0, [r2, #0]
    lsrs    r1, r0, #8;  strb r1, [r2, #1]
    lsrs    r1, r0, #16; strb r1, [r2, #2]
    lsrs    r1, r0, #24; strb r1, [r2, #3]

    ldr     r1, [sp, #248]          /* kind */
    cmp     r1, #1
    beq     .Lsreq_mk_status
    cmp     r1, #2
    beq     .Lsreq_mk_telem
    cmp     r1, #3
    beq     .Lsreq_mk_bin
    /* kind == 4: PATH_DISCOVERY -> [ts4, 0x03, 0xFE, 0,0,0, rand4] (13B) */
    movs    r3, #REQ_TYPE_GET_TELEMETRY; strb r3, [r2, #4]
    movs    r3, #0xFE;                   strb r3, [r2, #5]
    movs    r3, #0
    strb    r3, [r2, #6]; strb r3, [r2, #7]; strb r3, [r2, #8]
    eor     r0, r0, #0x5A
    str     r0, [r2, #9]
    movs    r3, #13
    b       .Lsreq_enc

.Lsreq_mk_status:
    movs    r3, #REQ_TYPE_GET_STATUS; strb r3, [r2, #4]
    eor     r0, r0, #0xA5
    str     r0, [r2, #5]
    movs    r3, #9
    b       .Lsreq_enc

.Lsreq_mk_telem:
    movs    r3, #REQ_TYPE_GET_TELEMETRY; strb r3, [r2, #4]
    movs    r3, #0
    strb    r3, [r2, #5]; strb r3, [r2, #6]; strb r3, [r2, #7]; strb r3, [r2, #8]
    eor     r0, r0, #0x3C
    str     r0, [r2, #9]
    movs    r3, #13
    b       .Lsreq_enc

.Lsreq_mk_bin:
    subs    r3, r6, #33
    movs    r1, #0
1:  cmp     r1, r3
    bhs     2f
    adds    r12, r5, #33
    ldrb    r12, [r12, r1]
    adds    r0, sp, #76
    strb    r12, [r0, r1]
    adds    r1, r1, #1
    b       1b
2:  adds    r3, r3, #4

.Lsreq_enc:
    str     r3, [sp, #256]
    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]; str r0, [r6, #4]; str r0, [r6, #8]
    movs    r0, #(MC_PT_REQ << 2)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [sp, #8]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    add     r0, sp, #40
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    add     r2, sp, #72
    ldr     r3, [sp, #256]
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    /* Route: PATH_DISCOVERY forces flood (slot_ptr = NULL), others use contact out_path */
    ldr     r2, [sp, #244]
    ldr     r0, [sp, #248]
    cmp     r0, #4
    it      eq
    moveq   r2, #0
    mov     r0, r4
    mov     r1, r6
    bl      _cmp_route_to_contact
    mov     r5, r0                  /* sent_flag */

    bl      _cmp_clear_pending_reqs
    ldr     r6, [sp, #252]          /* ts4 tag */
    ldr     r0, [sp, #248]
    cmp     r0, #1; beq .Lsreq_p_st
    cmp     r0, #2; beq .Lsreq_p_tl
    cmp     r0, #3; beq .Lsreq_p_bn
    ldr     r1, =g_comp_pending_disc; str r6, [r1]; b .Lsreq_done
.Lsreq_p_st:
    add     r0, sp, #8; bl _cmp_get_u32
    ldr     r1, =g_comp_pending_status; str r0, [r1]; b .Lsreq_done
.Lsreq_p_tl:
    ldr     r1, =g_comp_pending_telem; str r6, [r1]; b .Lsreq_done
.Lsreq_p_bn:
    ldr     r1, =g_comp_pending_req;   str r6, [r1]
.Lsreq_done:
    add     sp, sp, #272
    movs    r0, #RESP_CODE_SENT; bl _cmp_put8
    mov     r0, r5;              bl _cmp_put8
    mov     r0, r6;              bl _cmp_put32
    movw    r0, #5000;           bl _cmp_put32
    b       .Lcmp_finish
.Lsreq_nf:
    add     sp, sp, #272
    b       .Lcmp_err_notfound
.Lsreq_full:
    add     sp, sp, #272
    b       .Lcmp_err_full
    .ltorg

/* --- CMD_SIGN_START (33), CMD_SIGN_DATA (34), CMD_SIGN_FINISH (35) --- */
.Lcmd_sign_start:
    movs    r0, #0
    ldr     r1, =g_comp_sign_len; str r0, [r1]
    movs    r0, #1
    ldr     r1, =g_comp_sign_active; strb r0, [r1]
    movs    r0, #RESP_CODE_SIGN_START; bl _cmp_put8
    movs    r0, #0;                    bl _cmp_put8
    movw    r0, #COMP_MAX_SIGN_LEN;    bl _cmp_put32
    b       .Lcmp_finish

.Lcmd_sign_data:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldr     r1, =g_comp_sign_active
    ldrb    r0, [r1]
    cmp     r0, #0
    beq     .Lcmp_err_badstate
    ldr     r2, =g_comp_sign_len
    ldr     r3, [r2]
    subs    r0, r6, #1
    adds    r12, r3, r0
    cmp     r12, #COMP_MAX_SIGN_LEN
    bhi     .Lcmp_err_full
    str     r12, [r2]
    ldr     r2, =g_comp_sign_buf
    add     r2, r2, r3
    adds    r5, r5, #1
    movs    r1, #0
1:  cmp     r1, r0
    bhs     .Lcmp_ok
    ldrb    r3, [r5, r1]
    strb    r3, [r2, r1]
    adds    r1, r1, #1
    b       1b

.Lcmd_sign_finish:
    ldr     r1, =g_comp_sign_active
    ldrb    r0, [r1]
    cmp     r0, #0
    beq     .Lcmp_err_badstate
    movs    r0, #0
    strb    r0, [r1]
    sub     sp, sp, #72             /* sp+0 arg5, sp+8..71 sig64 */
    add     r0, sp, #8
    str     r0, [sp, #0]
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r4, #NODE_OFF_PUB_KEY
    ldr     r2, =g_comp_sign_buf
    ldr     r3, =g_comp_sign_len
    ldr     r3, [r3]
    bl      mc_ed25519_sign
    movs    r0, #RESP_CODE_SIGNATURE
    bl      _cmp_put8
    add     r0, sp, #8
    movs    r1, #64
    bl      _cmp_put_bytes
    add     sp, sp, #72
    b       .Lcmp_finish

/* --- CMD_SEND_TRACE_PATH (36): [36, tag4, auth4, flags, path_hashes...] --- */
.Lcmd_send_trace:
    cmp     r6, #11                 /* need >= 1 hash byte (cmd.rs:655 len > 10) */
    blo     .Lcmp_err_illegal
    subs    r2, r6, #10             /* path_bytes */
    cmp     r2, #(MC_MAX_PACKET_PAYLOAD - 9)
    bhi     .Lcmp_err_illegal
    ldrb    r3, [r5, #9]            /* flags */
    and     r0, r3, #3              /* path_sz */
    movs    r1, #1
    lsls    r1, r1, r0              /* hash_size = 1 << path_sz */
    subs    r12, r1, #1
    tst     r2, r12
    bne     .Lcmp_err_illegal
    lsrs    r1, r2, r0              /* hop_count */
    cmp     r1, #63
    bhi     .Lcmp_err_illegal

    adds    r0, r5, #1
    bl      _cmp_get_u32
    mov     r12, r0                 /* save tag4 */

    ldr     r1, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r1, #0]; str r0, [r1, #4]; str r0, [r1, #8]
    movs    r0, #((MC_PT_TRACE << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    subs    r2, r6, #1              /* 9 + path_bytes */
    strh    r2, [r1, #PKT_OFF_PAYLOAD_LEN]
    movs    r3, #0
1:  cmp     r3, r2
    bhs     2f
    adds    r0, r5, #1
    ldrb    r0, [r0, r3]
    push    {r2}
    add     r2, r1, #PKT_OFF_PAYLOAD
    strb    r0, [r2, r3]
    pop     {r2}
    adds    r3, r3, #1
    b       1b
2:  push    {r12}
    mov     r0, r4
    bl      _cmp_mark_own_pkt
    pop     {r5}                    /* tag4 */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    movs    r0, #RESP_CODE_SENT; bl _cmp_put8
    movs    r0, #0;              bl _cmp_put8
    mov     r0, r5;              bl _cmp_put32
    movw    r0, #5000;           bl _cmp_put32
    b       .Lcmp_finish

/* --- CMD_GET_ADVERT_PATH (42): [42, rsvd, pub32] --- */
.Lcmd_get_adv_path:
    cmp     r6, #34
    blo     .Lcmp_err_arg
    ldr     r2, =g_comp_adv_path_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_adv_paths
    movs    r12, #0
.Lgap_loop:
    cmp     r12, r2
    bhs     .Lcmp_err_notfound
    movs    r0, #0
1:  adds    r1, r5, #2
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     2f
    adds    r0, r0, #1
    cmp     r0, #7
    blo     1b
    mov     r5, r3
    movs    r0, #RESP_CODE_ADVERT_PATH; bl _cmp_put8
    ldr     r0, [r5, #8];               bl _cmp_put32
    ldrb    r0, [r5, #7];               bl _cmp_put8
    ldrb    r0, [r5, #7]
    bl      _cmp_path_bytes
    mov     r1, r0
    adds    r0, r5, #12
    bl      _cmp_put_bytes
    b       .Lcmp_finish
2:  add     r3, r3, #COMP_ADV_PATH_STRIDE
    adds    r12, r12, #1
    b       .Lgap_loop

/* --- CMD_FACTORY_RESET (51): [51, "reset"] --- */
.Lcmd_factory_reset:
    cmp     r6, #6
    blo     .Lcmp_err_illegal
    ldrb    r0, [r5, #1]; cmp r0, #'r'; bne .Lcmp_err_illegal
    ldrb    r0, [r5, #2]; cmp r0, #'e'; bne .Lcmp_err_illegal
    ldrb    r0, [r5, #3]; cmp r0, #'s'; bne .Lcmp_err_illegal
    ldrb    r0, [r5, #4]; cmp r0, #'e'; bne .Lcmp_err_illegal
    ldrb    r0, [r5, #5]; cmp r0, #'t'; bne .Lcmp_err_illegal
    movs    r0, #0
    ldr     r1, =g_comp_contact_cnt; str r0, [r1]
    ldr     r1, =g_msgq_count;       str r0, [r1]
    ldr     r1, =g_msgq_head;        str r0, [r1]
    ldr     r1, =g_comp_conn_cnt;    str r0, [r1]
    ldr     r1, =g_comp_ch_inited;   str r0, [r1]
    bl      mc_companion_init_channels
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_REBOOT
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SEND_CONTROL_DATA (55): [55, ctl_type(>=0x80), payload...] --- */
.Lcmd_send_ctrl_data:
    cmp     r6, #2
    blo     .Lcmp_err_illegal
    ldrb    r0, [r5, #1]
    tst     r0, #0x80
    beq     .Lcmp_err_unsup
    subs    r2, r6, #1
    cmp     r2, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lcmp_err_full
    ldr     r1, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r1, #0]; str r0, [r1, #4]; str r0, [r1, #8]
    movs    r0, #((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    strh    r2, [r1, #PKT_OFF_PAYLOAD_LEN]
    movs    r3, #0
1:  cmp     r3, r2
    bhs     2f
    adds    r0, r5, #1
    ldrb    r0, [r0, r3]
    add     r12, r1, #PKT_OFF_PAYLOAD
    strb    r0, [r12, r3]
    adds    r3, r3, #1
    b       1b
2:  mov     r0, r4
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SEND_RAW_PACKET (65): [65, priority, raw_wire_pkt...] --- */
.Lcmd_send_raw_pkt:
    cmp     r6, #4
    blo     .Lcmp_err_illegal
    adds    r0, r5, #2
    subs    r1, r6, #2
    ldr     r2, =g_comp_tx_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Lcmp_err_illegal
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok
    .ltorg

/* --- CMD_RUN_CLI_COMMAND (66) -> [29, opt "xx|", reply_text] --- */
.Lcmd_cli_cmd:
    movs    r0, #RESP_CODE_CLI_REPLY
    bl      _cmp_put8
    cmp     r6, #2
    blo     .Lccli_ok
    adds    r5, r5, #1              /* text ptr */
    subs    r6, r6, #1              /* text len */
1:  cmp     r6, #0
    beq     .Lccli_ok
    ldrb    r0, [r5]
    cmp     r0, #' '
    bne     2f
    adds    r5, r5, #1
    subs    r6, r6, #1
    b       1b
2:  cmp     r6, #0
    beq     .Lccli_ok
    subs    r1, r6, #1
    ldrb    r0, [r5, r1]
    cmp     r0, #0;    beq 3f
    cmp     r0, #'\r'; beq 3f
    cmp     r0, #'\n'; beq 3f
    cmp     r0, #' ';  beq 3f
    b       4f
3:  subs    r6, r6, #1
    b       2b
4:
    /* Companion CLI prefix protocol: if len > 4 && cmd[2] == '|', echo cmd[0..3] & strip! */
    cmp     r6, #4
    bls     .Lccli_dispatch
    ldrb    r0, [r5, #2]
    cmp     r0, #'|'
    bne     .Lccli_dispatch
    ldrb    r0, [r5, #0]; bl _cmp_put8
    ldrb    r0, [r5, #1]; bl _cmp_put8
    movs    r0, #'|';     bl _cmp_put8
    adds    r5, r5, #3
    subs    r6, r6, #3
5:  cmp     r6, #0
    beq     .Lccli_ok
    ldrb    r0, [r5]
    cmp     r0, #' '
    bne     .Lccli_dispatch
    adds    r5, r5, #1
    subs    r6, r6, #1
    b       5b

.Lccli_dispatch:
    /* "ver" */
    ldr     r1, =.Ls_ccli_ver
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_board
    ldr     r0, =.Ls_cmp_fw
    movs    r1, #11
    bl      _cmp_put_bytes
    b       .Lcmp_finish

.Lccli_chk_board:
    ldr     r1, =.Ls_ccli_board
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_gfg
    ldr     r0, =.Ls_cmp_mfr
    movs    r1, #12
    bl      _cmp_put_bytes
    b       .Lcmp_finish

.Lccli_chk_gfg:
    ldr     r1, =.Ls_ccli_gfg
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_sfg
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    ldr     r1, =g_comp_fg_en; ldrb r0, [r1]
    cmp     r0, #0
    beq     1f
    ldr     r0, =.Ls_ccli_on; movs r1, #2; bl _cmp_put_bytes; b .Lcmp_finish
1:  ldr     r0, =.Ls_tsm_off; movs r1, #3; bl _cmp_put_bytes; b .Lcmp_finish

.Lccli_chk_sfg:
    ldr     r1, =.Ls_ccli_sfg
    bl      _ccli_pfx
    cmp     r0, #0
    beq     .Lccli_chk_tsync
    ldrb    r1, [r0]
    movs    r2, #0
    cmp     r1, #'1'; it eq; moveq r2, #1
    cmp     r1, #'o'
    bne     1f
    ldrb    r1, [r0, #1]
    cmp     r1, #'n'; it eq; moveq r2, #1
1:  ldr     r1, =g_comp_fg_en
    strb    r2, [r1]
    b       .Lccli_ok

.Lccli_chk_tsync:
    /* "time sync" */
    ldr     r1, =.Ls_ccli_tsync
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_gts
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      mc_timesync_build_req
    cmp     r0, #0
    beq     .Lccli_no_gw
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_ccli_asking
    movs    r1, #19
    bl      _cmp_put_bytes
    b       .Lcmp_finish
.Lccli_no_gw:
    ldr     r0, =.Ls_ccli_nogw
    movs    r1, #27
    bl      _cmp_put_bytes
    b       .Lcmp_finish

.Lccli_chk_gts:
    ldr     r1, =.Ls_ccli_gts
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_sts
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    bl      mc_timesync_get_mode
    cmp     r0, #TIME_MODE_OFF;  beq 1f
    cmp     r0, #TIME_MODE_AUTO; beq 2f
    ldr     r0, =.Ls_tsm_listen; movs r1, #6; bl _cmp_put_bytes; b .Lcmp_finish
1:  ldr     r0, =.Ls_tsm_off;    movs r1, #3; bl _cmp_put_bytes; b .Lcmp_finish
2:  ldr     r0, =.Ls_tsm_auto;   movs r1, #4; bl _cmp_put_bytes; b .Lcmp_finish

.Lccli_chk_sts:
    ldr     r1, =.Ls_ccli_sts
    bl      _ccli_pfx
    cmp     r0, #0
    beq     .Lccli_chk_gtst
    ldrb    r1, [r0, #0]
    cmp     r1, #'0'; beq 1f
    cmp     r1, #'2'; beq 2f
    cmp     r1, #'a'; beq 2f
    cmp     r1, #'o'
    bne     3f
    ldrb    r1, [r0, #1]
    cmp     r1, #'f'
    bne     3f
1:  movs    r0, #TIME_MODE_OFF;    bl mc_timesync_set_mode; b .Lccli_ok
2:  movs    r0, #TIME_MODE_AUTO;   bl mc_timesync_set_mode; b .Lccli_ok
3:  movs    r0, #TIME_MODE_LISTEN; bl mc_timesync_set_mode; b .Lccli_ok

.Lccli_chk_gtst:
    ldr     r1, =.Ls_ccli_gtst
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_gsclk
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    bl      mc_timesync_get_clock_state
    cmp     r0, #TIME_CLOCK_TRUSTED; beq 1f
    cmp     r0, #TIME_CLOCK_APPROX;  beq 2f
    ldr     r0, =.Ls_ccli_unk;  movs r1, #8;  bl _cmp_put_bytes; b 3f
1:  ldr     r0, =.Ls_ccli_trst; movs r1, #8;  bl _cmp_put_bytes; b 3f
2:  ldr     r0, =.Ls_ccli_appx; movs r1, #12; bl _cmp_put_bytes
3:  ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    bl      _cmp_put_dec_u32
    b       .Lcmp_finish

.Lccli_chk_gsclk:
    ldr     r1, =.Ls_ccli_gsclk
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_ssclk
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    ldr     r1, =g_comp_ui_show_clock
    ldrb    r0, [r1]
    adds    r0, r0, #'0'
    bl      _cmp_put8
    b       .Lcmp_finish

.Lccli_chk_ssclk:
    ldr     r1, =.Ls_ccli_ssclk
    bl      _ccli_pfx
    cmp     r0, #0
    beq     .Lccli_chk_stz
    ldrb    r0, [r0]
    subs    r0, r0, #'0'
    cmp     r0, #0
    ite     ne
    movne   r0, #1
    moveq   r0, #0
    ldr     r1, =g_comp_ui_show_clock
    strb    r0, [r1]
    mov     r5, r0
    ldr     r1, =g_comp_ts_dirty
    movs    r0, #1
    strb    r0, [r1]
    ldr     r1, =g_comp_gps_dirty
    strb    r0, [r1]
    ldr     r0, =.Ls_ccli_now
    movs    r1, #6
    bl      _cmp_put_bytes
    adds    r0, r5, #'0'
    bl      _cmp_put8
    b       .Lcmp_finish

.Lccli_chk_stz:
    ldr     r1, =.Ls_ccli_gscr
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_sscr
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    ldr     r1, =g_comp_screen_mode
    ldrb    r0, [r1]
    cmp     r0, #1; beq 1f
    cmp     r0, #2; beq 2f
    ldr     r0, =.Ls_tsm_auto;  movs r1, #4; bl _cmp_put_bytes; b .Lcmp_finish
1:  ldr     r0, =.Ls_cv_manual; movs r1, #6; bl _cmp_put_bytes; b .Lcmp_finish
2:  ldr     r0, =.Ls_tsm_off;   movs r1, #3; bl _cmp_put_bytes; b .Lcmp_finish

.Lccli_chk_sscr:
    ldr     r1, =.Ls_ccli_sscr
    bl      _ccli_pfx
    cmp     r0, #0
    beq     .Lccli_chk_gphm
    ldrb    r1, [r0, #0]
    movs    r2, #0
    cmp     r1, #'a'; beq 3f
    cmp     r1, #'1'; beq 3f
    cmp     r1, #'m'; it eq; moveq r2, #1; beq 3f
    cmp     r1, #'0'; it eq; moveq r2, #2; beq 3f
    cmp     r1, #'o'; bne .Lccli_ok
    ldrb    r1, [r0, #1]
    cmp     r1, #'n'; beq 3f
    movs    r2, #2
3:  ldr     r1, =g_comp_screen_mode; strb r2, [r1]
    ldr     r1, =g_comp_screen_dirty; movs r0, #1; strb r0, [r1]
    ldr     r1, =g_comp_gps_dirty; strb r0, [r1]
    b       .Lccli_ok

.Lccli_chk_gphm:
    ldr     r1, =.Ls_ccli_gphm
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_sphm
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    ldr     r1, =g_comp_hash_mode
    ldrb    r0, [r1]
    adds    r0, r0, #'0'
    bl      _cmp_put8
    b       .Lcmp_finish

.Lccli_chk_sphm:
    ldr     r1, =.Ls_ccli_sphm
    bl      _ccli_pfx
    cmp     r0, #0
    beq     .Lccli_chk_stz_real
    cmp     r6, #20
    bne     .Lccli_phm_err
    ldrb    r1, [r0, #0]
    subs    r1, r1, #'0'
    cmp     r1, #2
    bhi     .Lccli_phm_err
    ldr     r2, =g_comp_hash_mode
    strb    r1, [r2]
    ldrh    r2, [r4, #NODE_OFF_FLAGS]
    bic     r2, r2, #NODE_FLAG_HASH_MODE_MASK
    lsls    r1, r1, #NODE_FLAG_HASH_MODE_SHIFT
    orr     r2, r2, r1
    strh    r2, [r4, #NODE_OFF_FLAGS]
    ldr     r2, =g_comp_gps_dirty
    movs    r0, #1
    strb    r0, [r2]
    b       .Lccli_ok
.Lccli_phm_err:
    ldr     r0, =.Ls_ccli_ephm
    movs    r1, #24
    bl      _cmp_put_bytes
    b       .Lcmp_finish

.Lccli_chk_stz_real:
    /* v1.19 common CLI extensions: advert.loc, adc.multiplier, ble.name, fractional tz.offset, gps */
    ldr     r12, =mc_v119_cli_ext
    cmp     r12, #0
    beq     .Lccli_ok
    cmp     r9, r10
    bhs     .Lccli_ok
    sub     sp, sp, #8
    sub     r0, r10, r9
    str     r0, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    add     r3, r8, r9
    blx     r12
    add     sp, sp, #8
    cmp     r0, #0
    beq     .Lccli_ok
    add     r9, r9, r0
    b       .Lcmp_finish

.Lccli_ok:
    movs    r0, #'O'
    bl      _cmp_put8
    movs    r0, #'K'
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- MCRS_OPCODE (0x70) -> dispatch to mc_mcrs_handle_cmd --- */
.Lcmd_mcrs:
    cmp     r6, #2
    blo     .Lcmp_err_illegal
    ldrb    r0, [r5, #1]
    cmp     r0, #MCRS_SUB_SEND_PEER_DATA
    bne     1f
    cmp     r6, #15
    blo     .Lcmp_err_illegal
    cmp     r6, #(15 + MCRS_MAX_PEER_DATA_LEN)
    bhi     .Lcmp_err_illegal
    ldrb    r0, [r5, #13]
    ldrb    r1, [r5, #14]
    orrs    r0, r0, r1
    beq     .Lcmp_err_illegal
1:  sub     sp, sp, #8
    str     r10, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r8
    bl      mc_mcrs_handle_cmd
    add     sp, sp, #8
    cmp     r0, #0
    beq     .Lcmp_err_unsup
    mov     r9, r0
    b       .Lcmp_finish

.Lcmp_ok:
    movs    r0, #RESP_CODE_OK
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_err_full:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #ERR_CODE_TABLE_FULL
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_err_badstate:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #ERR_CODE_BAD_STATE
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_err_illegal:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #ERR_CODE_ILLEGAL_ARG
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_err_notfound:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #2                  /* ERR_CODE_NOT_FOUND */
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_err_arg:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #2                  /* preserve existing ERR_CODE for illegal arg tests */
    bl      _cmp_put8

.Lcmp_finish:
    movs    r0, #COMP_FRAME_OUT
    strb    r0, [r7, #0]
    strb    r9, [r7, #1]
    lsrs    r0, r9, #8
    strb    r0, [r7, #2]
    add     r0, r9, #3
    pop     {r4-r10, pc}

.Lcmp_bad:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_companion_handle_frame, . - mc_companion_handle_frame
    .ltorg


/* ============================================================================
 * u32 mc_companion_poll_iter_frame(u8 *out_frame)
 * Streams one RESP_CODE_CONTACT (3) or final RESP_CODE_END_OF_CONTACTS (4) frame
 * when CMD_GET_CONTACTS iterator is active. Returns total frame bytes (0 if idle).
 * ============================================================================ */
    .section .text.mc_companion_poll_iter_frame, "ax", %progbits
    .global mc_companion_poll_iter_frame
    .type mc_companion_poll_iter_frame, %function
    .thumb_func
mc_companion_poll_iter_frame:
    push    {r4-r10, lr}
    ldr     r4, =g_comp_contact_iter
    ldr     r5, [r4]
    cmp     r5, #0
    beq     .Lpif_idle
    mov     r7, r0                  /* out_frame */
    add     r8, r7, #3
    movs    r9, #0
    movs    r10, #200

    subs    r5, r5, #1              /* r5 = idx */
    ldr     r6, =g_comp_contact_cnt
    ldr     r6, [r6]
.Lpif_loop:
    cmp     r5, r6
    bhs     .Lpif_end
    ldr     r0, =g_comp_contacts
    movs    r1, #COMP_CONT_STRIDE
    mla     r0, r5, r1, r0          /* slot */
    ldr     r1, [r0, #136]          /* lastmod */
    ldr     r2, =g_comp_contact_since
    ldr     r2, [r2]
    cmp     r1, r2
    bhi     .Lpif_emit
    /* If lastmod == 0 and since == 0, still emit */
    orrs    r3, r1, r2
    beq     .Lpif_emit
    adds    r5, r5, #1
    b       .Lpif_loop

.Lpif_emit:
    mov     r6, r0                  /* slot */
    adds    r5, r5, #2              /* next iter = (idx + 1) + 1 */
    str     r5, [r4]

    ldr     r2, =g_comp_contact_max_ts
    ldr     r3, [r2]
    cmp     r1, r3
    it      hi
    strhi   r1, [r2]

    movs    r0, #RESP_CODE_CONTACT; bl _cmp_put8
    mov     r0, r6; movs r1, #32; bl _cmp_put_bytes
    ldrb    r0, [r6, #64]; bl _cmp_put8
    ldrb    r0, [r6, #65]; bl _cmp_put8
    ldrb    r0, [r6, #66]; bl _cmp_put8
    adds    r0, r6, #68; movs r1, #64; bl _cmp_put_bytes
    adds    r0, r6, #32; movs r1, #32; bl _cmp_put_bytes
    ldr     r0, [r6, #132]; bl _cmp_put32
    ldr     r0, [r6, #140]; bl _cmp_put32
    ldr     r0, [r6, #144]; bl _cmp_put32
    ldr     r0, [r6, #136]; bl _cmp_put32
    b       .Lpif_wrap

.Lpif_end:
    movs    r0, #0
    str     r0, [r4]
    movs    r0, #RESP_CODE_END_OF_CONTACTS
    bl      _cmp_put8
    ldr     r0, =g_comp_contact_max_ts
    ldr     r0, [r0]
    bl      _cmp_put32

.Lpif_wrap:
    movs    r0, #COMP_FRAME_OUT
    strb    r0, [r7, #0]
    strb    r9, [r7, #1]
    lsrs    r0, r9, #8
    strb    r0, [r7, #2]
    adds    r0, r9, #3
    pop     {r4-r10, pc}

.Lpif_idle:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_companion_poll_iter_frame, . - mc_companion_poll_iter_frame
