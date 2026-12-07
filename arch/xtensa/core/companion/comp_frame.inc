    .global mc_companion_poll_iter_frame
    .type mc_companion_poll_iter_frame, @function
mc_companion_poll_iter_frame:
    /* a2 = out_frame -> a2 = total_len (0 if idle) */
    entry   sp, 32
    movi    a4, g_comp_contact_iter
    l32i    a5, a4, 0
    beqz    a5, .Lxcpi_idle
    movi    a6, g_comp_contact_cnt; l32i a6, a6, 0
    movi    a7, g_comp_contact_since; l32i a7, a7, 0

.Lxcpi_scan:
    addi    a8, a5, -1
    bgeu    a8, a6, .Lxcpi_end
    addi    a5, a5, 1
    s32i    a5, a4, 0
    movi    a9, COMP_CONT_STRIDE
    mull    a3, a8, a9
    movi    a9, g_comp_contacts
    add     a3, a9, a3              /* keep slot ptr in callee-preserved a3! */
    XLEA    a10, a3, 135; call8 comp_read_u32_le
    bltu    a10, a7, .Lxcpi_scan
    movi    a9, g_comp_contact_max_ts; l32i a11, a9, 0
    bgeu    a11, a10, 1f; s32i a10, a9, 0
1:  movi    a9, COMP_FRAME_OUT;    s8i a9, a2, 0
    movi    a9, 148;               s8i a9, a2, 1
    movi    a9, 0;                 s8i a9, a2, 2
    movi    a9, RESP_CODE_CONTACT; s8i a9, a2, 3
    mov     a10, a3; addi a11, a2, 4; call8 comp_pack_contact147
    movi    a2, 151
    retw.n

.Lxcpi_end:
    movi    a8, 0; s32i a8, a4, 0
    movi    a9, COMP_FRAME_OUT;            s8i a9, a2, 0
    movi    a9, 5;                         s8i a9, a2, 1
    s8i     a8, a2, 2
    movi    a9, RESP_CODE_END_OF_CONTACTS; s8i a9, a2, 3
    movi    a9, g_comp_contact_max_ts; l32i a11, a9, 0
    addi    a10, a2, 4; call8 comp_write_u32_le
    movi    a2, 8
    retw.n
.Lxcpi_idle:
    movi    a2, 0
    retw.n
    .size mc_companion_poll_iter_frame, .-mc_companion_poll_iter_frame

/* ============================================================================
 * u32 mc_companion_handle_frame(NodeState *node, const u8 *in_frame,
 *                               u32 in_len, u8 *out_frame, u32 out_cap)
 *   a2=node, a3=in_frame, a4=in_len, a5=out_frame, a6=out_cap
 *   Stack frame: 576B (locals in sp+0..520; sp+544..575 reserved for window spill)
 *     sp+0..31    secret32 / digest32
 *     sp+32..231  plain_buf (200B)
 *     sp+232..339 sha256_ctx (108B)
 *     sp+340..520 saved command locals
 * ============================================================================ */
    .align 4
    .global mc_companion_handle_frame
    .type mc_companion_handle_frame, @function
mc_companion_handle_frame:
    entry   sp, 576

    movi    a8, 4
    bltu    a4, a8, .Lcf_zero
    bltu    a6, a8, .Lcf_zero
    l8ui    a8, a3, 0
    movi    a9, COMP_FRAME_IN
    bne     a8, a9, .Lcf_zero

    l8ui    a8, a3, 1
    l8ui    a9, a3, 2; slli a9, a9, 8; or a7, a8, a9
    beqz    a7, .Lcf_zero
    movi    a8, COMP_MAX_FRAME_SIZE
    bltu    a8, a7, .Lcf_zero
    addi    a8, a7, 3
    bltu    a4, a8, .Lcf_zero

    call8   mc_companion_init_channels

    /* Keep a2=node, a3=cmd_ptr(in_frame+3), a4=cmd_len(a7), a5=out_frame, a6=out_cap, a7=out_body(a5+3) */
    mov     a4, a7
    addi    a3, a3, 3
    addi    a7, a5, 3

    l8ui    a8, a3, 0
    movi    a9, CMD_APP_START;               beq a8, a9, .Lcmd_app_start
    movi    a9, CMD_SEND_TXT_MSG;            beq a8, a9, .Lcmd_send_txt_msg
    movi    a9, CMD_SEND_CHANNEL_TXT_MSG;    beq a8, a9, .Lcmd_send_chan_txt
    movi    a9, CMD_GET_CONTACTS;            beq a8, a9, .Lcmd_get_contacts
    movi    a9, CMD_GET_DEVICE_TIME;         beq a8, a9, .Lcmd_get_time
    movi    a9, CMD_SET_DEVICE_TIME;         beq a8, a9, .Lcmd_set_time
    movi    a9, CMD_SEND_SELF_ADVERT;        beq a8, a9, .Lcmd_send_self_advert
    movi    a9, CMD_SET_ADVERT_NAME;         beq a8, a9, .Lcmd_set_name
    movi    a9, CMD_ADD_UPDATE_CONTACT;      beq a8, a9, .Lcmd_add_upd_contact
    movi    a9, CMD_SYNC_NEXT_MESSAGE;       beq a8, a9, .Lcmd_sync_msg
    movi    a9, CMD_SET_RADIO_PARAMS;        beq a8, a9, .Lcmd_set_radio
    movi    a9, CMD_SET_RADIO_TX_POWER;      beq a8, a9, .Lcmd_set_tx
    movi    a9, CMD_RESET_PATH;              beq a8, a9, .Lcmd_reset_path
    movi    a9, CMD_SET_ADVERT_LATLON;       beq a8, a9, .Lcmd_set_latlon
    movi    a9, CMD_REMOVE_CONTACT;          beq a8, a9, .Lcmd_remove_contact
    movi    a9, CMD_SHARE_CONTACT;           beq a8, a9, .Lcmd_share_contact
    movi    a9, CMD_EXPORT_CONTACT;          beq a8, a9, .Lcmd_export_contact
    movi    a9, CMD_IMPORT_CONTACT;          beq a8, a9, .Lcmd_import_contact
    movi    a9, CMD_REBOOT;                  beq a8, a9, .Lcmd_reboot
    movi    a9, CMD_GET_BATT_AND_STORAGE;    beq a8, a9, .Lcmd_get_batt
    movi    a9, CMD_SET_TUNING_PARAMS;       beq a8, a9, .Lcmd_set_tuning
    movi    a9, CMD_DEVICE_QUERY;            beq a8, a9, .Lcmd_device_query
    movi    a9, CMD_EXPORT_PRIVATE_KEY;      beq a8, a9, .Lcmd_export_prv
    movi    a9, CMD_IMPORT_PRIVATE_KEY;      beq a8, a9, .Lcmd_import_prv
    movi    a9, CMD_SEND_RAW_DATA;           beq a8, a9, .Lcmd_send_raw_data
    movi    a9, CMD_SEND_LOGIN;              beq a8, a9, .Lcmd_send_login
    movi    a9, CMD_SEND_STATUS_REQ;         beq a8, a9, .Lcmd_send_status_req
    movi    a9, CMD_HAS_CONNECTION;          beq a8, a9, .Lcmd_has_conn
    movi    a9, CMD_LOGOUT;                  beq a8, a9, .Lcmd_logout
    movi    a9, CMD_GET_CONTACT_BY_KEY;      beq a8, a9, .Lcmd_get_contact_by_key
    movi    a9, CMD_GET_CHANNEL;             beq a8, a9, .Lcmd_get_channel
    movi    a9, CMD_SET_CHANNEL;             beq a8, a9, .Lcmd_set_channel
    movi    a9, CMD_SIGN_START;              beq a8, a9, .Lcmd_sign_start
    movi    a9, CMD_SIGN_DATA;               beq a8, a9, .Lcmd_sign_data
    movi    a9, CMD_SIGN_FINISH;             beq a8, a9, .Lcmd_sign_finish
    movi    a9, CMD_SEND_TRACE_PATH;         beq a8, a9, .Lcmd_send_trace_path
    movi    a9, CMD_SET_DEVICE_PIN;          beq a8, a9, .Lcmd_set_pin
    movi    a9, CMD_SET_OTHER_PARAMS;        beq a8, a9, .Lcmd_set_other_params
    movi    a9, CMD_SEND_TELEMETRY_REQ;      beq a8, a9, .Lcmd_send_telem_req
    movi    a9, CMD_GET_CUSTOM_VARS;         beq a8, a9, .Lcmd_get_custom_vars
    movi    a9, CMD_SET_CUSTOM_VAR;          beq a8, a9, .Lcmd_set_custom_var
    movi    a9, CMD_GET_ADVERT_PATH;         beq a8, a9, .Lcmd_get_advert_path
    movi    a9, CMD_GET_TUNING_PARAMS;       beq a8, a9, .Lcmd_get_tuning
    movi    a9, CMD_SEND_BINARY_REQ;         beq a8, a9, .Lcmd_send_binary_req
    movi    a9, CMD_FACTORY_RESET;           beq a8, a9, .Lcmd_factory_reset
    movi    a9, CMD_SEND_PATH_DISCOVERY_REQ; beq a8, a9, .Lcmd_send_path_disc
    movi    a9, CMD_SET_FLOOD_SCOPE;         beq a8, a9, .Lcmd_set_flood_scope_54
    movi    a9, CMD_SEND_CONTROL_DATA;       beq a8, a9, .Lcmd_send_control_data
    movi    a9, CMD_GET_STATS;               beq a8, a9, .Lcmd_get_stats
    movi    a9, CMD_SEND_ANON_REQ;           beq a8, a9, .Lcmd_send_anon_req
    movi    a9, CMD_SET_AUTOADD_CONFIG;      beq a8, a9, .Lcmd_set_autoadd
    movi    a9, CMD_GET_AUTOADD_CONFIG;      beq a8, a9, .Lcmd_get_autoadd
    movi    a9, CMD_GET_ALLOWED_REPEAT_FREQ; beq a8, a9, .Lcmd_get_allowed_freq
    movi    a9, CMD_SET_PATH_HASH_MODE;      beq a8, a9, .Lcmd_set_hash_mode
    movi    a9, CMD_SEND_CHANNEL_DATA;       beq a8, a9, .Lcmd_send_chan_data
    movi    a9, CMD_SET_DEFAULT_FLOOD_SCOPE; beq a8, a9, .Lcmd_set_flood_scope
    movi    a9, CMD_GET_DEFAULT_FLOOD_SCOPE; beq a8, a9, .Lcmd_get_flood_scope
    movi    a9, CMD_SEND_RAW_PACKET;         beq a8, a9, .Lcmd_send_raw_pkt
    movi    a9, CMD_RUN_CLI_COMMAND;         beq a8, a9, .Lcmd_run_cli
    movi    a9, MCRS_OPCODE;                 beq a8, a9, .Lcmd_mcrs

.Lcmd_unsup:
    movi    a8, ERR_CODE_UNSUPPORTED_CMD
    j       .Lcmd_err

/* --- 1. CMD_APP_START --- */
.Lcmd_app_start:
    movi    a8, 0; movi a9, g_comp_contact_iter; s32i a8, a9, 0
    movi    a8, 2; bltu a4, a8, 1f
    l8ui    a8, a3, 1; movi a9, g_comp_app_ver; s32i a8, a9, 0
1:  addi    a8, a2, NODE_OFF_NAME
    movi    a9, 0; movi a10, 31
2:  beq     a9, a10, 3f
    add     a11, a8, a9; l8ui a12, a11, 0; beqz a12, 3f
    addi    a9, a9, 1; j 2b
3:  addi    a4, a9, 58
    addi    a10, a4, 3; bltu a6, a10, .Lcf_zero
    movi    a8, RESP_CODE_SELF_INFO; s8i a8, a7, 0
    l8ui    a8, a2, NODE_OFF_ROLE
    bnez    a8, 4f; movi a8, MC_ADV_TYPE_CHAT
4:  s8i     a8, a7, 1
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER; s8i a8, a7, 2
    movi    a8, 22; s8i a8, a7, 3
    addi    a10, a7, 4; addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 32; call8 comp_memcpy
    addi    a10, a7, 36; l32i a11, a2, NODE_OFF_LAT; call8 comp_write_u32_le
    addi    a10, a7, 40; l32i a11, a2, NODE_OFF_LON; call8 comp_write_u32_le
    movi    a8, g_comp_multi_acks; l8ui a8, a8, 0; s8i a8, a7, 44
    movi    a8, g_comp_loc_policy; l8ui a8, a8, 0; s8i a8, a7, 45
    movi    a8, g_comp_telem_mode; l8ui a8, a8, 0; s8i a8, a7, 46
    movi    a8, g_comp_manual_add; l8ui a8, a8, 0; s8i a8, a7, 47
    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ; movi a11, 1000; call8 xt_udiv32
    mov     a11, a10; addi a10, a7, 48; call8 comp_write_u32_le
    addi    a10, a7, 52; l32i a11, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ; call8 comp_write_u32_le
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_SF; s8i a8, a7, 56
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_CR; s8i a8, a7, 57
    addi    a12, a4, -58; beqz a12, .Lcf_finish
    addi    a10, a7, 58; addi a11, a2, NODE_OFF_NAME; call8 comp_memcpy
    j       .Lcf_finish

/* --- 2. CMD_SEND_TXT_MSG (2): [2, txt_type, attempt, ts4, pub6, text...] --- */
.Lcmd_send_txt_msg:
    movi    a8, 14; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    l8ui    a8, a3, 1               /* txt_type */
    movi    a9, MC_TXT_TYPE_PLAIN;    beq a8, a9, .Lstm_t_ok
    movi    a9, MC_TXT_TYPE_CLI_DATA; beq a8, a9, .Lstm_t_ok
    movi    a9, 3;                    beq a8, a9, .Lstm_t_ok /* TXT_TYPE_CLI_COMMAND = 3 */
    j       .Lcmd_unsup
.Lstm_t_ok:
    addi    a10, a3, 7
    call8   comp_find_contact6
    XLEA    a9, sp, 340
    s32i    a10, a9, 0              /* [340] = slot_or_0 */
    beqz    a10, .Lstm_chk_nbr
    s32i    a10, a9, 4              /* [344] = pub32 */
    j       .Lstm_have_peer
.Lstm_chk_nbr:
    l32i    a8, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a10, NEIGHBOR_MAX; bgeu a10, a8, 1f; mov a8, a10
1:  movi    a10, NODE_OFF_NEIGHBORS; add a10, a2, a10
    movi    a11, 0
2:  bgeu    a11, a8, .Lcmd_err_not_found
    s32i    a8, a9, 8; s32i a10, a9, 12; s32i a11, a9, 16
    mov     a11, a10; addi a10, a3, 7; movi a12, 6; call8 comp_memeq
    XLEA    a9, sp, 340
    bnez    a10, 3f
    l32i    a8, a9, 8; l32i a10, a9, 12; l32i a11, a9, 16
    addi    a10, a10, NEIGHBOR_STRIDE; addi a11, a11, 1; j 2b
3:  l32i    a10, a9, 12; s32i a10, a9, 4

.Lstm_have_peer:
    /* Measure C-string length of text at a3[13..a4), enforce <= 160 (158 if plain & attempt > 3) */
    movi    a8, 0                   /* text_len */
    movi    a10, 13
1:  bgeu    a10, a4, 2f
    add     a11, a3, a10; l8ui a11, a11, 0
    beqz    a11, 2f
    addi    a8, a8, 1; addi a10, a10, 1; j 1b
2:  movi    a10, 160; bltu a10, a8, .Lcmd_err_table_full
    l8ui    a10, a3, 1              /* txt_type */
    bnez    a10, 3f
    l8ui    a10, a3, 2              /* attempt */
    movi    a11, 3; bgeu a11, a10, 3f
    movi    a10, 158; bltu a10, a8, .Lcmd_err_table_full
3:  XLEA    a9, sp, 340
    s32i    a8, a9, 8               /* [348] = text_len */

    addi    a10, a2, NODE_OFF_PRV_KEY
    l32i    a11, a9, 4              /* peer pub32 */
    mov     a12, sp                 /* secret32 at sp+0 */
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lcmd_err_table_full

    addi    a10, sp, 32; movi a11, 184; call8 comp_memzero

    /* Timestamp: plain uses frame ts (or rtc_sec if 0); CLI_DATA/CLI_COMMAND uses comp_unique_ts */
    l8ui    a8, a3, 1
    bnez    a8, .Lstm_uniq_ts
    addi    a10, a3, 3
    call8   comp_read_u32_le
    bnez    a10, .Lstm_have_ts
    l32i    a10, a2, NODE_OFF_RTC_SEC
    j       .Lstm_have_ts
.Lstm_uniq_ts:
    mov     a10, a2
    call8   comp_unique_ts
.Lstm_have_ts:
    mov     a11, a10
    addi    a10, sp, 32
    call8   comp_write_u32_le

    addi    a10, sp, 32
    l8ui    a11, a3, 1              /* txt_type */
    l8ui    a12, a3, 2; extui a12, a12, 0, 2
    slli    a13, a11, 2; or a13, a13, a12
    s8i     a13, a10, 4

    XLEA    a9, sp, 340; l32i a12, a9, 8
    beqz    a12, 4f
    addi    a10, sp, 37; addi a11, a3, 13; call8 comp_memcpy
4:  XLEA    a9, sp, 340; l32i a8, a9, 8; addi a8, a8, 5
    s32i    a8, a9, 12              /* [352] = plain_len */

    /* ACK = SHA256(plain[0..5+text_len] || node->pub_key[0..31])[0..3] LE ONLY for txt_type == 0! */
    l8ui    a8, a3, 1
    bnez    a8, .Lstm_noack

    XLEA    a10, sp, 232; call8 mc_sha256_init
    XLEA    a10, sp, 232; addi a11, sp, 32
    XLEA    a9, sp, 340; l32i a12, a9, 12; call8 mc_sha256_update
    XLEA    a10, sp, 232; addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 32; call8 mc_sha256_update
    XLEA    a10, sp, 232; XLEA a11, sp, 360; call8 mc_sha256_final
    XLEA    a10, sp, 360; call8 comp_read_u32_le
    XLEA    a9, sp, 340; s32i a10, a9, 16   /* [356] = ack_u32 */

    /* If attempt > 3 on TXT_TYPE_PLAIN, append [0, attempt] AFTER hashing (cmd.rs:909-912)! */
    l8ui    a11, a3, 2
    movi    a12, 3; bgeu a12, a11, 5f
    l32i    a12, a9, 12
    addi    a13, sp, 32; add a13, a13, a12
    movi    a14, 0; s8i a14, a13, 0
    s8i     a11, a13, 1
    addi    a12, a12, 2; s32i a12, a9, 12
5:
    movi    a8, mc_ack_table_add
    beqz    a8, .Lstm_route
    movi    a10, 0                  /* default g_mcrs_ack_table */
    l32i    a11, a9, 16
    l32i    a12, a2, NODE_OFF_UPTIME_MS
    l32i    a13, a9, 4              /* peer pub32 (first 6B = prefix6) */
    callx8  a8
    j       .Lstm_route

.Lstm_noack:
    XLEA    a9, sp, 340
    movi    a8, 0; s32i a8, a9, 16  /* ack_u32 = 0 */

.Lstm_route:
    XLEA    a9, sp, 340
    l32i    a10, a9, 0              /* slot_or_0 */
    l32i    a11, a9, 4              /* pub32 */
    movi    a12, MC_PT_TXT_MSG
    call8   comp_prep_peer_route
    XLEA    a9, sp, 340; s32i a10, a9, 20   /* [360] = sent_flag */

    movi    a8, g_comp_tx_pkt
    l32i    a10, a9, 4; l8ui a10, a10, 0; s8i a10, a8, (PKT_OFF_PAYLOAD + 0)
    l8ui    a10, a2, NODE_OFF_PUB_KEY;    s8i a10, a8, (PKT_OFF_PAYLOAD + 1)
    mov     a10, sp
    addi    a11, a8, (PKT_OFF_PAYLOAD + 2)
    addi    a12, sp, 32
    l32i    a13, a9, 12             /* plain_len */
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 2
    movi    a8, g_comp_tx_pkt
    s16i    a10, a8, PKT_OFF_PAYLOAD_LEN

    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx

    XLEA    a9, sp, 340
    movi    a8, RESP_CODE_SENT; s8i a8, a7, 0
    l32i    a8, a9, 20;         s8i a8, a7, 1
    addi    a10, a7, 2; l32i a11, a9, 16; call8 comp_write_u32_le
    movi    a8, g_comp_tx_pkt; l16ui a11, a8, PKT_OFF_PAYLOAD_LEN; addi a11, a11, 4
    addi    a10, a2, NODE_OFF_RADIO; call8 mc_radio_airtime_ms
    XLEA    a9, sp, 340; l32i a8, a9, 20
    bnez    a8, 2f
    slli    a11, a10, 2; movi a8, 2000; add a11, a11, a8; j 3f
2:  slli    a11, a10, 4; movi a8, 4000; add a11, a11, a8
3:  addi    a10, a7, 6; call8 comp_write_u32_le
    movi    a4, 10
    j       .Lcf_finish

/* --- 3. CMD_SEND_CHANNEL_TXT_MSG (3): [3, txt_type, chan_idx, ts4, text...] --- */
.Lcmd_send_chan_txt:
    movi    a8, 7; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; bnez a8, .Lcmd_unsup
    l8ui    a8, a3, 2
    movi    a9, COMP_MAX_CHANNELS; bgeu a8, a9, .Lcmd_err_not_found
    movi    a9, COMP_CHAN_STRIDE; mull a8, a8, a9
    movi    a9, g_comp_channels; add a8, a9, a8
    l8ui    a9, a8, 0; beqz a9, .Lcmd_err_not_found
    XLEA    a9, sp, 340; s32i a8, a9, 0     /* [340] = chan_slot */

    addi    a10, sp, 32; movi a11, 184; call8 comp_memzero
    addi    a10, a3, 3; call8 comp_read_u32_le
    bnez    a10, .Lsct_ts_ok
    l32i    a10, a2, NODE_OFF_RTC_SEC
.Lsct_ts_ok:
    mov     a11, a10; addi a10, sp, 32; call8 comp_write_u32_le
    addi    a10, sp, 32
    movi    a11, 0; s8i a11, a10, 4

    movi    a11, 5
    addi    a12, a2, NODE_OFF_NAME
    l8ui    a13, a12, 0; beqz a13, 1f
    movi    a13, 0
0:  movi    a14, 31; bgeu a13, a14, 2f
    add     a14, a12, a13; l8ui a14, a14, 0; beqz a14, 2f
    add     a15, a10, a11; s8i a14, a15, 0
    addi    a11, a11, 1; addi a13, a13, 1; j 0b
2:  movi    a14, ':'; add a15, a10, a11; s8i a14, a15, 0; addi a11, a11, 1
    movi    a14, ' '; add a15, a10, a11; s8i a14, a15, 0; addi a11, a11, 1
1:  addi    a12, a4, -7
    movi    a13, 0
3:  bgeu    a13, a12, 4f
    movi    a14, 165; bgeu a11, a14, 4f
    addi    a14, a3, 7; add a14, a14, a13; l8ui a14, a14, 0; beqz a14, 4f
    add     a15, a10, a11; s8i a14, a15, 0
    addi    a11, a11, 1; addi a13, a13, 1; j 3b
4:  XLEA    a9, sp, 340; s32i a11, a9, 4    /* [344] = plain_len */

    movi    a10, 0; movi a11, 0; movi a12, MC_PT_GRP_TXT
    call8   comp_prep_peer_route

    XLEA    a9, sp, 340
    l32i    a8, a9, 0               /* chan_slot */
    movi    a11, g_comp_tx_pkt
    l8ui    a12, a8, 1; s8i a12, a11, (PKT_OFF_PAYLOAD + 0)
    addi    a10, a8, 36             /* secret */
    addi    a11, a11, (PKT_OFF_PAYLOAD + 1)
    addi    a12, sp, 32
    l32i    a13, a9, 4
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 1
    movi    a11, g_comp_tx_pkt
    s16i    a10, a11, PKT_OFF_PAYLOAD_LEN

    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

/* --- 62. CMD_SEND_CHANNEL_DATA: [62, idx, path_len, opt_path..., dt_lo, dt_hi, payload...] --- */
.Lcmd_send_chan_data:
    movi    a8, 5; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    movi    a9, COMP_MAX_CHANNELS; bgeu a8, a9, .Lcmd_err_not_found
    movi    a9, COMP_CHAN_STRIDE; mull a8, a8, a9
    movi    a9, g_comp_channels; add a8, a9, a8
    l8ui    a9, a8, 0; beqz a9, .Lcmd_err_not_found
    XLEA    a9, sp, 340; s32i a8, a9, 0     /* [340] = chan_slot */

    l8ui    a8, a3, 2               /* path_len */
    s32i    a8, a9, 4               /* [344] = path_len */
    movi    a10, OUT_PATH_UNKNOWN
    bne     a8, a10, .Lscd_direct

    movi    a10, 3                  /* off = 3 */
    s32i    a10, a9, 8
    movi    a10, 0; movi a11, 0; movi a12, MC_PT_GRP_DATA
    call8   comp_prep_peer_route
    j       .Lscd_build

.Lscd_direct:
    extui   a10, a8, 6, 2
    movi    a11, 3; beq a10, a11, .Lcmd_err_arg
    addi    a10, a10, 1
    extui   a11, a8, 0, 6
    mull    a10, a10, a11           /* path_bytes */
    movi    a11, 65; bgeu a10, a11, .Lcmd_err_arg
    addi    a11, a10, 5
    bltu    a4, a11, .Lcmd_err_arg
    addi    a11, a10, 3
    XLEA    a9, sp, 340
    s32i    a11, a9, 8              /* [348] = off = 3 + path_bytes */
    s32i    a10, a9, 12             /* [352] = path_bytes */

    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    XLEA    a9, sp, 340
    movi    a10, g_comp_tx_pkt
    movi    a11, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_DIRECT)
    s8i     a11, a10, PKT_OFF_HEADER
    l32i    a11, a9, 4; s8i a11, a10, PKT_OFF_PATH_LEN
    addi    a10, a10, PKT_OFF_PATH; addi a11, a3, 3; l32i a12, a9, 12
    call8   comp_memcpy

.Lscd_build:
    XLEA    a9, sp, 340
    l32i    a8, a9, 8               /* off */
    addi    a10, a8, 2              /* payload_off = off + 2 */
    sub     a11, a4, a10            /* data_len */
    movi    a12, MAX_GROUP_DATA_LENGTH
    bltu    a12, a11, .Lcmd_err_arg

    addi    a12, sp, 32             /* plain_buf */
    add     a13, a3, a8
    l8ui    a14, a13, 0
    l8ui    a15, a13, 1
    or      a10, a14, a15
    beqz    a10, .Lcmd_err_arg      /* data_type == 0 is reserved -> ILLEGAL_ARG */
    s8i     a14, a12, 0
    s8i     a15, a12, 1
    s8i     a11, a12, 2             /* payload.len() as u8 */
    s32i    a11, a9, 16             /* [356] = data_len */
    beqz    a11, 1f
    addi    a10, sp, 35
    addi    a11, a3, 2; add a11, a11, a8
    l32i    a12, a9, 16
    call8   comp_memcpy
1:

    XLEA    a9, sp, 340
    l32i    a8, a9, 0               /* chan_slot */
    movi    a11, g_comp_tx_pkt
    l8ui    a12, a8, 1; s8i a12, a11, (PKT_OFF_PAYLOAD + 0)
    addi    a10, a8, 36
    addi    a11, a11, (PKT_OFF_PAYLOAD + 1)
    addi    a12, sp, 32
    l32i    a13, a9, 16; addi a13, a13, 3
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 1
    movi    a11, g_comp_tx_pkt
    s16i    a10, a11, PKT_OFF_PAYLOAD_LEN

    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

/* --- 4. CMD_GET_CONTACTS --- */
.Lcmd_get_contacts:
    movi    a8, 8; bltu a6, a8, .Lcf_zero
    movi    a10, 0
    movi    a8, 5; bltu a4, a8, 1f
    addi    a10, a3, 1; call8 comp_read_u32_le
1:  movi    a8, g_comp_contact_since; s32i a10, a8, 0
    movi    a8, g_comp_contact_max_ts; movi a9, 0; s32i a9, a8, 0
    movi    a8, g_comp_contact_iter;   movi a9, 1; s32i a9, a8, 0
    movi    a8, RESP_CODE_CONTACTS_START; s8i a8, a7, 0
    movi    a8, g_comp_contact_cnt; l32i a11, a8, 0
    addi    a10, a7, 1; call8 comp_write_u32_le
    movi    a4, 5; j .Lcf_finish

/* --- 5 & 6. CMD_GET/SET_DEVICE_TIME --- */
.Lcmd_get_time:
    movi    a8, 8; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_CURR_TIME; s8i a8, a7, 0
    addi    a10, a7, 1; l32i a11, a2, NODE_OFF_RTC_SEC; call8 comp_write_u32_le
    movi    a4, 5; j .Lcf_finish

.Lcmd_set_time:
    movi    a8, 5; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_read_u32_le
    s32i    a10, a2, NODE_OFF_RTC_SEC
    movi    a8, mc_timesync_note_set; beqz a8, 1f
    mov     a10, a2; movi a11, TIME_CLOCK_APPROX; callx8 a8
1:  movi    a8, g_comp_ts_dirty; movi a9, 1; s8i a9, a8, 0
    j       .Lcmd_ok

/* --- 7. CMD_SEND_SELF_ADVERT --- */
.Lcmd_send_self_advert:
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_ADVERT
    or      a8, a8, a9
    movi    a9, ~NODE_FLAG_ADVERT_FLOOD
    and     a8, a8, a9
    movi    a9, 2; bltu a4, a9, 1f
    l8ui    a9, a3, 1; beqz a9, 1f
    movi    a9, NODE_FLAG_ADVERT_FLOOD; or a8, a8, a9
1:  s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lcmd_ok

/* --- 8. CMD_SET_ADVERT_NAME --- */
.Lcmd_set_name:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    addi    a8, a4, -1
    movi    a9, 31; bgeu a9, a8, 1f; mov a8, a9
1:  addi    a10, a3, 1; addi a11, a2, NODE_OFF_NAME
2:  beqz    a8, 3f
    l8ui    a12, a10, 0; beqz a12, 3f
    s8i     a12, a11, 0; addi a10, a10, 1; addi a11, a11, 1; addi a8, a8, -1; j 2b
3:  movi    a12, 0; s8i a12, a11, 0
    j       .Lcmd_ok

/* --- 9. CMD_ADD_UPDATE_CONTACT: [9, wire147] --- */
.Lcmd_add_upd_contact:
    movi    a8, 148; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    bnez    a10, 1f
    movi    a8, g_comp_contact_cnt; l32i a9, a8, 0
    movi    a11, COMP_MAX_CONTACTS
    bltu    a9, a11, 2f
    movi    a8, ERR_CODE_TABLE_FULL; j .Lcmd_err
2:  addi    a11, a9, 1; s32i a11, a8, 0
    movi    a8, COMP_CONT_STRIDE; mull a9, a9, a8
    movi    a8, g_comp_contacts; add a10, a8, a9
1:  mov     a11, a10
    addi    a10, a3, 1
    l32i    a12, a2, NODE_OFF_RTC_SEC
    call8   comp_unpack_contact147
    j       .Lcmd_ok

/* --- 10. CMD_SYNC_NEXT_MESSAGE --- */
.Lcmd_sync_msg:
    mov     a10, a7; addi a11, a6, -3
    call8   mc_companion_pop_msg
    beqz    a10, 1f
    mov     a4, a10; j .Lcf_finish
1:  movi    a8, RESP_CODE_NO_MORE_MSGS; s8i a8, a7, 0
    movi    a4, 1; j .Lcf_finish

/* --- 11 & 12. CMD_SET_RADIO_PARAMS / TX_POWER --- */
.Lcmd_set_radio:
    movi    a8, 11; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_read_u32_le
    movi    a8, 150000; bltu a10, a8, .Lcmd_err_arg
    movi    a8, 2500000; bltu a8, a10, .Lcmd_err_arg
    XLEA    a9, sp, 340; s32i a10, a9, 0
    addi    a10, a3, 5; call8 comp_read_u32_le
    movi    a8, 7000; bltu a10, a8, .Lcmd_err_arg
    movi    a8, 500000; bltu a8, a10, .Lcmd_err_arg
    XLEA    a9, sp, 340; s32i a10, a9, 4
    l8ui    a8, a3, 9
    movi    a11, 5; bltu a8, a11, .Lcmd_err_arg
    movi    a11, 12; bltu a11, a8, .Lcmd_err_arg
    l8ui    a10, a3, 10
    movi    a11, 5; bltu a10, a11, .Lcmd_err_arg
    movi    a11, 8; bltu a11, a10, .Lcmd_err_arg

    l32i    a11, a9, 0; movi a12, 1000; mull a11, a11, a12
    s32i    a11, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    l32i    a11, a9, 4
    s32i    a11, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_CR
    movi    a11, 32; movi a12, 8; bgeu a12, a8, 1f; movi a11, 16
1:  s16i    a11, a2, NODE_OFF_RADIO + RCFG_OFF_PREAMBLE
    l16ui   a11, a2, NODE_OFF_FLAGS
    movi    a12, NODE_FLAG_RADIO_DIRTY; or a11, a11, a12
    movi    a12, 12; bltu a4, a12, 2f
    movi    a12, -2; and a11, a11, a12
    l8ui    a12, a3, 11; beqz a12, 2f; movi a12, 1; or a11, a11, a12
2:  s16i    a11, a2, NODE_OFF_FLAGS
    j       .Lcmd_ok

.Lcmd_set_tx:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; slli a8, a8, 24; srai a8, a8, 24
    movi    a9, -9; blt a8, a9, .Lcmd_err_arg
    movi    a9, 22; blt a9, a8, .Lcmd_err_arg
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_RADIO_DIRTY; or a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lcmd_ok

/* --- 13. CMD_RESET_PATH: [13, pub32] --- */
.Lcmd_reset_path:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    beqz    a10, .Lcmd_err_not_found
    movi    a8, OUT_PATH_UNKNOWN; s8i a8, a10, 66
    addi    a10, a10, 67; movi a11, 64; call8 comp_memzero
    j       .Lcmd_ok

/* --- 14. CMD_SET_ADVERT_LATLON: [14, lat4, lon4] --- */
.Lcmd_set_latlon:
    movi    a8, 9; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_read_u32_le; s32i a10, a2, NODE_OFF_LAT
    addi    a10, a3, 5; call8 comp_read_u32_le; s32i a10, a2, NODE_OFF_LON
    j       .Lcmd_ok

/* --- 15. CMD_REMOVE_CONTACT: [15, pub32] --- */
.Lcmd_remove_contact:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    beqz    a10, .Lcmd_err_not_found
    movi    a8, g_comp_contact_cnt; l32i a9, a8, 0; addi a9, a9, -1; s32i a9, a8, 0
    movi    a8, COMP_CONT_STRIDE; mull a9, a9, a8
    movi    a8, g_comp_contacts; add a9, a8, a9
    beq     a10, a9, .Lcmd_ok
    mov     a11, a9; movi a12, COMP_CONT_STRIDE; call8 comp_memcpy
    j       .Lcmd_ok

/* --- 16, 17, 18. CMD_SHARE / EXPORT / IMPORT_CONTACT --- */
.Lcmd_share_contact:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    beqz    a10, .Lcmd_err_not_found
    XLEA    a9, sp, 340; s32i a10, a9, 0
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    XLEA    a9, sp, 340; l32i a8, a9, 0
    movi    a10, 0
1:  movi    a11, 31; bgeu a10, a11, 2f
    addi    a11, a8, 32; add a11, a11, a10; l8ui a11, a11, 0; beqz a11, 2f
    addi    a10, a10, 1; j 1b
2:  s32i    a10, a9, 4              /* name_len */
    addi    a10, sp, 68             /* app_data at sp+68 */
    l8ui    a11, a8, 64; extui a11, a11, 0, 4
    /* Check if any byte in lat/lon [139..146] is non-zero (unaligned safe!) */
    movi    a13, 0; movi    a14, 0
3:  movi    a15, 8; bgeu a13, a15, 31f
    XLEA    a15, a8, 139; add a15, a15, a13; l8ui a15, a15, 0
    or      a14, a14, a15
    addi    a12, a10, 1; add a12, a12, a13; s8i a15, a12, 0
    addi    a13, a13, 1; j 3b
31: movi    a12, 1
    beqz    a14, 4f
    movi    a15, MC_ADV_LATLON_MASK; or a11, a11, a15
    movi    a12, 9
4:  l32i    a13, a9, 4              /* name_len */
    beqz    a13, 6f
    movi    a15, MC_ADV_NAME_MASK; or a11, a11, a15
    movi    a14, 0
5:  bgeu    a14, a13, 6f
    movi    a15, 32; bgeu a12, a15, 6f
    addi    a15, a8, 32; add a15, a15, a14; l8ui a15, a15, 0
    add     a9, a10, a12; s8i a15, a9, 0
    addi    a12, a12, 1; addi a14, a14, 1; j 5b
6:  s8i     a11, a10, 0             /* flags, app_len = a12 */
    XLEA    a9, sp, 340; s32i a12, a9, 8    /* [348] = app_len */
    movi    a10, g_comp_tx_pkt
    movi    a11, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); s8i a11, a10, PKT_OFF_HEADER
    addi    a11, a12, 100; s16i a11, a10, PKT_OFF_PAYLOAD_LEN
    addi    a10, a10, PKT_OFF_PAYLOAD; l32i a11, a9, 0; movi a12, 32; call8 comp_memcpy
    movi    a10, g_comp_tx_pkt; addi a10, a10, (PKT_OFF_PAYLOAD + 32)
    l32i    a11, a2, NODE_OFF_RTC_SEC; call8 comp_write_u32_le
    movi    a8, g_comp_tx_pkt; XLEA a10, a8, (PKT_OFF_PAYLOAD + 36); movi a11, 64; call8 comp_memzero
    XLEA    a9, sp, 340; l32i a12, a9, 8
    movi    a8, g_comp_tx_pkt; XLEA a10, a8, (PKT_OFF_PAYLOAD + 100); addi a11, sp, 68; call8 comp_memcpy
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

.Lcmd_export_contact:
    movi    a8, 176; bltu a6, a8, .Lcf_zero
    movi    a8, 33; bltu a4, a8, .Lexp_self
    /* Search g_comp_adv_blobs (8 * 184B: +0 pub32, +32 len(u16), +36 raw[148]) */
    movi    a8, g_comp_adv_blobs
    movi    a9, 0
1:  movi    a10, COMP_ADV_BLOB_SLOTS; bgeu a9, a10, 2f
    XLEA    a11, sp, 340; s32i a8, a11, 0; s32i a9, a11, 4
    mov     a10, a8; addi a11, a3, 1; movi a12, 32; call8 comp_memeq
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    bnez    a10, .Lexp_blob_hit
    addi    a8, a8, COMP_ADV_BLOB_STRIDE; addi a9, a9, 1; j 1b
2:  addi    a10, a3, 1; call8 comp_find_contact32
    beqz    a10, .Lcmd_err_not_found
    XLEA    a9, sp, 340; s32i a10, a9, 0
    movi    a8, RESP_CODE_EXPORT_CONTACT; s8i a8, a7, 0
    movi    a8, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); s8i a8, a7, 1
    movi    a8, 0; s8i a8, a7, 2
    addi    a10, a7, 3; l32i a11, a9, 0; movi a12, 32; call8 comp_memcpy
    XLEA    a9, sp, 340; l32i a8, a9, 0; XLEA a10, a8, 131; call8 comp_read_u32_le
    mov     a11, a10; addi a10, a7, 35; call8 comp_write_u32_le
    addi    a10, a7, 39; movi a11, 64; call8 comp_memzero
    XLEA    a9, sp, 340; l32i a8, a9, 0
    l8ui    a10, a8, 64; extui a10, a10, 0, 4; movi a11, MC_ADV_NAME_MASK; or a10, a10, a11
    s8i     a10, a7, 103
    movi    a11, 104; movi a12, 0
3:  movi    a13, 31; bgeu a12, a13, 4f
    addi    a13, a8, 32; add a13, a13, a12; l8ui a13, a13, 0; beqz a13, 4f
    add     a14, a7, a11; s8i a13, a14, 0
    addi    a11, a11, 1; addi a12, a12, 1; j 3b
4:  mov     a4, a11; j .Lcf_finish
.Lexp_blob_hit:
    l16ui   a9, a8, 32; beqz a9, .Lcmd_err_not_found
    movi    a10, RESP_CODE_EXPORT_CONTACT; s8i a10, a7, 0
    XLEA    a11, sp, 340; s32i a9, a11, 8
    addi    a10, a7, 1; addi a11, a8, 36; mov a12, a9; call8 comp_memcpy
    XLEA    a11, sp, 340; l32i a9, a11, 8; addi a4, a9, 1
    j       .Lcf_finish
.Lexp_self:
    mov     a10, a2; movi a11, g_comp_tx_pkt; call8 mc_advert_build_packet
    beqz    a10, .Lcmd_err_arg
    movi    a10, g_comp_tx_pkt; addi a11, a7, 1; call8 mc_packet_encode
    blti    a10, 1, .Lcmd_err_arg
    movi    a8, RESP_CODE_EXPORT_CONTACT; s8i a8, a7, 0
    addi    a4, a10, 1; j .Lcf_finish

.Lcmd_import_contact:
    movi    a8, 103; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; addi a11, a4, -1; movi a12, g_comp_tx_pkt
    call8   mc_packet_parse
    beqz    a10, .Lcmd_err_arg
    movi    a10, g_comp_tx_pkt; call8 mc_advert_verify_packet
    beqz    a10, .Lcmd_err_arg
    mov     a10, a2; movi a11, g_comp_tx_pkt; movi a12, 1
    call8   mc_companion_upsert_advert
    beqz    a10, .Lcmd_err_arg
    j       .Lcmd_ok

/* --- 19, 20, 21, 22 --- */
.Lcmd_reboot:
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_REBOOT; or a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lcmd_ok

.Lcmd_get_batt:
    movi    a8, 14; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_BATT_STORAGE; s8i a8, a7, 0
    l16ui   a8, a2, NODE_OFF_BATT_MV
    s8i     a8, a7, 1; extui a9, a8, 8, 8; s8i a9, a7, 2
    addi    a10, a7, 3; movi a11, 0;  call8 comp_write_u32_le
    addi    a10, a7, 7; movi a11, 64; call8 comp_write_u32_le
    movi    a4, 11; j .Lcf_finish

.Lcmd_set_tuning:
    movi    a8, 9; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_read_u32_le; movi a8, g_comp_rx_delay; s32i a10, a8, 0
    addi    a10, a3, 5; call8 comp_read_u32_le; movi a8, g_comp_af_x1000; s32i a10, a8, 0
    j       .Lcmd_ok

.Lcmd_get_tuning:
    movi    a8, 12; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_TUNING_PARAMS; s8i a8, a7, 0
    movi    a8, g_comp_rx_delay; l32i a11, a8, 0; addi a10, a7, 1; call8 comp_write_u32_le
    movi    a8, g_comp_af_x1000; l32i a11, a8, 0; addi a10, a7, 5; call8 comp_write_u32_le
    movi    a4, 9; j .Lcf_finish

.Lcmd_device_query:
    movi    a8, 85; bltu a6, a8, .Lcf_zero
    movi    a8, 2; bltu a4, a8, 1f
    l8ui    a8, a3, 1; movi a9, g_comp_app_ver; s32i a8, a9, 0
1:  movi    a8, RESP_CODE_DEVICE_INFO; s8i a8, a7, 0
    movi    a8, 14; s8i a8, a7, 1
    movi    a8, (COMP_MAX_CONTACTS / 2); s8i a8, a7, 2
    movi    a8, COMP_MAX_CHANNELS;       s8i a8, a7, 3
    movi    a8, g_comp_pin; l32i a11, a8, 0; addi a10, a7, 4; call8 comp_write_u32_le
    addi    a10, a7, 8;  movi a11, .Lcomp_build_date; movi a12, 12; call8 comp_write_padded
    addi    a10, a7, 20; movi a11, .Lcomp_mfr;        movi a12, 40; call8 comp_write_padded
    addi    a10, a7, 60; movi a11, .Lcomp_fw_ver;     movi a12, 20; call8 comp_write_padded
    l16ui   a8, a2, NODE_OFF_FLAGS; extui a8, a8, 0, 1; s8i a8, a7, 80
    movi    a8, g_comp_hash_mode; l8ui a8, a8, 0; s8i a8, a7, 81
    movi    a4, 82; j .Lcf_finish

/* --- 23 & 24. CMD_EXPORT / IMPORT_PRIVATE_KEY --- */
.Lcmd_export_prv:
    movi    a8, 68; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_PRIVATE_KEY; s8i a8, a7, 0
    addi    a10, a7, 1; addi a11, a2, NODE_OFF_PRV_KEY; movi a12, 64; call8 comp_memcpy
    movi    a4, 65; j .Lcf_finish

.Lcmd_import_prv:
    movi    a8, 65; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 0; movi a9, 0
1:  movi    a10, 32; bgeu a8, a10, 2f
    addi    a10, a3, 1; add a10, a10, a8; l8ui a10, a10, 0; or a9, a9, a10
    addi    a8, a8, 1; j 1b
2:  beqz    a9, .Lcmd_err_arg
    l8ui    a8, a3, 1; extui a8, a8, 0, 3; bnez a8, .Lcmd_err_arg
    l8ui    a8, a3, 32; movi a9, 0xC0; and a8, a8, a9; movi a9, 0x40; bne a8, a9, .Lcmd_err_arg
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a3, 1; movi a12, 64; call8 comp_memcpy
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a2, NODE_OFF_PUB_KEY; call8 mc_ed25519_derive_pub
    j       .Lcmd_ok

/* --- 25. CMD_SEND_RAW_DATA: [25, path_len, path..., payload...] --- */
.Lcmd_send_raw_data:
    movi    a8, 3; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    movi    a9, 64; bltu a9, a8, .Lcmd_err_arg
    addi    a9, a8, 2; bltu a4, a9, .Lcmd_err_arg
    sub     a10, a4, a9; beqz a10, .Lcmd_err_arg
    movi    a11, MC_MAX_PACKET_PAYLOAD; bltu a11, a10, .Lcmd_err_arg
    XLEA    a11, sp, 340
    s32i    a8, a11, 0; s32i a9, a11, 4; s32i a10, a11, 8
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    XLEA    a11, sp, 340
    l32i    a8, a11, 0; l32i a9, a11, 4; l32i a10, a11, 8
    movi    a12, g_comp_tx_pkt
    movi    a13, ((MC_PT_RAW_CUSTOM << 2) | MC_ROUTE_FLOOD)
    beqz    a8, 1f; movi a13, ((MC_PT_RAW_CUSTOM << 2) | MC_ROUTE_DIRECT)
1:  s8i     a13, a12, PKT_OFF_HEADER
    s8i     a8, a12, PKT_OFF_PATH_LEN
    s16i    a10, a12, PKT_OFF_PAYLOAD_LEN
    addi    a10, a12, PKT_OFF_PATH; addi a11, a3, 2; mov a12, a8; call8 comp_memcpy
    XLEA    a11, sp, 340; l32i a9, a11, 4; l32i a12, a11, 8
    movi    a10, g_comp_tx_pkt; addi a10, a10, PKT_OFF_PAYLOAD; add a11, a3, a9; call8 comp_memcpy
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

/* --- 26. CMD_SEND_LOGIN: [26, pub32, password...] --- */
.Lcmd_send_login:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a3, 1; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    XLEA    a9, sp, 340; s32i a10, a9, 0
    mov     a12, a10                /* save slot */
    addi    a10, sp, 32; l32i a11, a2, NODE_OFF_RTC_SEC; call8 comp_write_u32_le
    addi    a8, a4, -33
    movi    a9, 15; bgeu a9, a8, 1f; mov a8, a9
1:  XLEA    a9, sp, 340; s32i a8, a9, 4
    addi    a10, sp, 36; addi a11, a3, 33; mov a12, a8; call8 comp_memcpy
    XLEA    a9, sp, 340; l32i a8, a9, 4
    addi    a10, sp, 36; add a10, a10, a8; movi a11, 0; s8i a11, a10, 0
    l32i    a10, a9, 0; addi a11, a3, 1; movi a12, MC_PT_ANON_REQ
    call8   comp_prep_peer_route
    XLEA    a9, sp, 340; s32i a10, a9, 8
    movi    a8, g_comp_tx_pkt
    l8ui    a10, a3, 1; s8i a10, a8, PKT_OFF_PAYLOAD
    addi    a10, a8, (PKT_OFF_PAYLOAD + 1); addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 32; call8 comp_memcpy
    XLEA    a9, sp, 340; l32i a13, a9, 4; addi a13, a13, 5
    mov     a10, sp; movi a11, g_comp_tx_pkt; addi a11, a11, (PKT_OFF_PAYLOAD + 33); addi a12, sp, 32
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 33
    movi    a8, g_comp_tx_pkt; s16i a10, a8, PKT_OFF_PAYLOAD_LEN
    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    movi    a10, g_comp_pending_login; addi a11, a3, 1; movi a12, 6; call8 comp_memcpy
    movi    a8, g_comp_pending_login_ok; movi a9, 1; s32i a9, a8, 0
    XLEA    a9, sp, 340; l32i a8, a9, 8
    movi    a10, RESP_CODE_SENT; s8i a10, a7, 0; s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, a3, 1; movi a12, 4; call8 comp_memcpy
    addi    a10, a7, 6; movi a11, 5000; call8 comp_write_u32_le
    movi    a4, 10; j .Lcf_finish

/* --- 27. CMD_SEND_STATUS_REQ: [27, pub32] --- */
.Lcmd_send_status_req:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    movi    a8, g_comp_tag_ctr; l32i a9, a8, 0; addi a10, a9, 1; bnez a10, 1f; movi a10, 1
1:  s32i    a10, a8, 0
    movi    a8, g_comp_pending_status; s32i a9, a8, 0
    addi    a10, sp, 32; mov a11, a9; call8 comp_write_u32_le
    addi    a8, sp, 32
    movi    a9, REQ_TYPE_GET_STATUS; s8i a9, a8, 4
    XLEA    a9, sp, 340; movi a10, 5; s32i a10, a9, 4
    j       .Lsend_req_common

/* --- 28 & 29. CMD_HAS_CONNECTION / CMD_LOGOUT --- */
.Lcmd_has_conn:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    movi    a8, g_comp_conns; movi a9, 0
1:  movi    a10, COMP_CONN_SLOTS; bgeu a9, a10, .Lcmd_err_not_found
    l8ui    a10, a8, 0; beqz a10, 2f
    XLEA    a11, sp, 340; s32i a8, a11, 0; s32i a9, a11, 4
    addi    a10, a8, 2; addi a11, a3, 1; movi a12, 6; call8 comp_memeq
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    bnez    a10, .Lcmd_ok
2:  addi    a8, a8, COMP_CONN_STRIDE; addi a9, a9, 1; j 1b

.Lcmd_logout:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    movi    a8, g_comp_conns; movi a9, 0
1:  movi    a10, COMP_CONN_SLOTS; bgeu a9, a10, .Lcmd_ok
    l8ui    a10, a8, 0; beqz a10, 2f
    XLEA    a11, sp, 340; s32i a8, a11, 0; s32i a9, a11, 4
    addi    a10, a8, 2; addi a11, a3, 1; movi a12, 6; call8 comp_memeq
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    beqz    a10, 2f
    movi    a10, 0; s8i a10, a8, 0
2:  addi    a8, a8, COMP_CONN_STRIDE; addi a9, a9, 1; j 1b

/* --- 30. CMD_GET_CONTACT_BY_KEY --- */
.Lcmd_get_contact_by_key:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 151; bltu a6, a8, .Lcf_zero
    addi    a10, a3, 1; call8 comp_find_contact32
    beqz    a10, .Lcmd_err_not_found
    movi    a8, RESP_CODE_CONTACT; s8i a8, a7, 0
    addi    a11, a7, 1; call8 comp_pack_contact147
    movi    a4, 148; j .Lcf_finish

/* --- 31 & 32. CMD_GET / SET_CHANNEL --- */
.Lcmd_get_channel:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    movi    a9, COMP_MAX_CHANNELS; bgeu a8, a9, .Lcmd_err_not_found
    movi    a9, 53; bltu a6, a9, .Lcf_zero
    movi    a9, RESP_CODE_CHANNEL_INFO; s8i a9, a7, 0
    s8i     a8, a7, 1
    movi    a9, COMP_CHAN_STRIDE; mull a8, a8, a9
    movi    a9, g_comp_channels; add a8, a9, a8
    XLEA    a9, sp, 340; s32i a8, a9, 0
    addi    a10, a7, 2; addi a11, a8, 4; movi a12, 32; call8 comp_write_padded
    XLEA    a9, sp, 340; l32i a8, a9, 0
    addi    a10, a7, 34; addi a11, a8, 36; movi a12, 16; call8 comp_memcpy
    movi    a4, 50; j .Lcf_finish

.Lcmd_set_channel:
    movi    a8, 50; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 66; bgeu a4, a8, .Lcmd_unsup
    l8ui    a10, a3, 1
    movi    a8, COMP_MAX_CHANNELS; bgeu a10, a8, .Lcmd_err_not_found
    addi    a11, a3, 2; addi a12, a3, 34; movi a13, 16
    call8   mc_companion_set_channel
    j       .Lcmd_ok

/* --- 33, 34, 35. CMD_SIGN_START / DATA / FINISH --- */
.Lcmd_sign_start:
    movi    a8, 9; bltu a6, a8, .Lcf_zero
    movi    a8, 1; movi a9, g_sign_active; s32i a8, a9, 0
    movi    a8, 0; movi a9, g_sign_len;    s32i a8, a9, 0
    movi    a9, g_sign_total; s32i a8, a9, 0
    movi    a8, RESP_CODE_SIGN_START; s8i a8, a7, 0
    movi    a8, 0;                    s8i a8, a7, 1
    addi    a10, a7, 2; movi a11, COMP_SIGN_MAX; call8 comp_write_u32_le
    movi    a4, 6; j .Lcf_finish

.Lcmd_sign_data:
    movi    a8, g_sign_active; l32i a8, a8, 0; beqz a8, .Lcmd_err_bad_state
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    addi    a8, a4, -1
    movi    a9, g_sign_len; l32i a10, a9, 0
    add     a11, a10, a8
    movi    a12, COMP_SIGN_MAX; bltu a12, a11, .Lcmd_err_table_full
    s32i    a11, a9, 0
    movi    a9, g_sign_buf; add a10, a9, a10; addi a11, a3, 1; mov a12, a8
    call8   comp_memcpy
    j       .Lcmd_ok

.Lcmd_sign_finish:
    movi    a8, g_sign_active; l32i a9, a8, 0; beqz a9, .Lcmd_err_bad_state
    movi    a9, 0; s32i a9, a8, 0
    movi    a8, 68; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_SIGNATURE; s8i a8, a7, 0
    addi    a10, a2, NODE_OFF_PRV_KEY
    addi    a11, a2, NODE_OFF_PUB_KEY
    movi    a12, g_sign_buf
    movi    a8, g_sign_len; l32i a13, a8, 0
    addi    a14, a7, 1
    call8   mc_ed25519_sign
    movi    a4, 65; j .Lcf_finish

/* --- 36. CMD_SEND_TRACE_PATH: [36, tag4, auth4, flags1, hops...] --- */
.Lcmd_send_trace_path:
    movi    a8, 10; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    addi    a8, a4, -10
    movi    a9, 64; bltu a9, a8, .Lcmd_err_arg
    XLEA    a9, sp, 340; s32i a8, a9, 0
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    XLEA    a9, sp, 340; l32i a8, a9, 0
    movi    a10, g_comp_tx_pkt
    movi    a11, ((MC_PT_TRACE << 2) | MC_ROUTE_DIRECT); s8i a11, a10, PKT_OFF_HEADER
    movi    a11, 0; s8i a11, a10, PKT_OFF_PATH_LEN
    addi    a11, a8, 9; s16i a11, a10, PKT_OFF_PAYLOAD_LEN
    addi    a10, a10, PKT_OFF_PAYLOAD; addi a11, a3, 1; mov a12, a8; addi a12, a12, 9
    call8   comp_memcpy
    mov     a10, a2; call8 comp_queue_tx
    movi    a8, RESP_CODE_SENT; s8i a8, a7, 0
    movi    a8, 0;              s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, a3, 1; movi a12, 4; call8 comp_memcpy
    addi    a10, a7, 6; movi a11, 5000; call8 comp_write_u32_le
    movi    a4, 10; j .Lcf_finish

/* --- 37 & 38. CMD_SET_DEVICE_PIN / OTHER_PARAMS --- */
.Lcmd_set_pin:
    movi    a8, 5; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_read_u32_le; movi a8, g_comp_pin; s32i a10, a8, 0
    j       .Lcmd_ok

.Lcmd_set_other_params:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; movi a9, g_comp_manual_add; s8i a8, a9, 0
    movi    a8, 3; bltu a4, a8, 1f; l8ui a8, a3, 2; movi a9, g_comp_telem_mode; s8i a8, a9, 0
1:  movi    a8, 4; bltu a4, a8, 2f; l8ui a8, a3, 3; movi a9, g_comp_loc_policy; s8i a8, a9, 0
2:  movi    a8, 5; bltu a4, a8, .Lcmd_ok; l8ui a8, a3, 4; movi a9, g_comp_multi_acks; s8i a8, a9, 0
    j       .Lcmd_ok

/* --- 39. CMD_SEND_TELEMETRY_REQ --- */
.Lcmd_send_telem_req:
    movi    a8, 5; bltu a4, a8, .Ltelem_self
    movi    a8, 36; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    l32i    a11, a2, NODE_OFF_RTC_SEC; bnez a11, 1f; movi a11, 1
1:  movi    a8, g_comp_pending_telem; s32i a11, a8, 0
    addi    a10, sp, 32; call8 comp_write_u32_le
    addi    a8, sp, 32
    movi    a9, REQ_TYPE_GET_TELEMETRY; s8i a9, a8, 4
    movi    a9, 0; s8i a9, a8, 5; s8i a9, a8, 6; s8i a9, a8, 7; s8i a9, a8, 8
    XLEA    a9, sp, 340; movi a10, 9; s32i a10, a9, 4
    addi    a3, a3, 3               /* shift so a3+1 == pub32 */
    j       .Lsend_req_common

.Ltelem_self:
    movi    a8, 16; bltu a6, a8, .Lcf_zero
    movi    a8, PUSH_CODE_TELEMETRY_RESPONSE; s8i a8, a7, 0
    movi    a8, 0; s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 6; call8 comp_memcpy
    movi    a8, 1; s8i a8, a7, 8
    movi    a8, LPP_VOLTAGE; s8i a8, a7, 9
    l16ui   a10, a2, NODE_OFF_BATT_MV; addi a10, a10, 5; movi a11, 10; call8 xt_udiv32
    extui   a8, a10, 8, 8; s8i a8, a7, 10; s8i a10, a7, 11
    movi    a4, 12
    movi    a8, NODE_OFF_TEMP_VALID
    add     a8, a2, a8
    l8ui    a8, a8, 0
    beqz    a8, 1f
    movi    a8, 1;               s8i a8, a7, 12
    movi    a8, LPP_TEMPERATURE; s8i a8, a7, 13
    movi    a8, NODE_OFF_TEMP_DC
    add     a8, a2, a8
    l16ui   a10, a8, 0
    extui   a8, a10, 8, 8; s8i a8, a7, 14; s8i a10, a7, 15
    movi    a4, 16
1:  movi    a8, hal_sensors_poll_lpp
    beqz    a8, .Lcf_finish
    addi    a10, a7, 8
    addi    a11, a6, -8
    addi    a12, a4, -8
    callx8  a8
    addi    a4, a10, 8
    j       .Lcf_finish

/* --- 40, 41, 42 --- */
.Lcmd_get_custom_vars:
    movi    a8, RESP_CODE_CUSTOM_VARS
    s8i     a8, a7, 0
    movi    a8, g_comp_custom_vars
    movi    a12, 0
    l8ui    a9, a8, 0
    bnez    a9, 3f
    movi    a9, g_comp_screen_mode
    l8ui    a9, a9, 0
    movi    a8, .Lcv_def_auto
    movi    a12, 16
    beqi    a9, 0, 3f
    movi    a8, .Lcv_def_manual
    movi    a12, 18
    beqi    a9, 1, 3f
    movi    a8, .Lcv_def_off
    movi    a12, 15
3:  movi    a9, 0
1:  movi    a10, 127
    bgeu    a9, a10, 2f
    add     a10, a8, a9
    l8ui    a10, a10, 0
    beqz    a10, 2f
    addi    a11, a7, 1
    add     a11, a11, a9
    s8i     a10, a11, 0
    addi    a9, a9, 1
    j       1b
2:  beqz    a12, 21f
    movi    a10, g_comp_gps_en
    l8ui    a10, a10, 0
    addi    a10, a10, '0'
    addi    a11, a7, 1
    add     a11, a11, a12
    s8i     a10, a11, 0
21: addi    a4, a9, 1
    j       .Lcf_finish

.Lcmd_set_custom_var:
    movi    a8, 2
    bltu    a4, a8, .Lcmd_err_arg
    addi    a8, a4, -1
    movi    a9, 127
    bgeu    a9, a8, 1f
    mov     a8, a9
1:  /* Check "gps:<0|1|off|on>" -> sync g_comp_gps_en + g_ui_gps_valid + UI refresh */
    movi    a9, 5
    bltu    a8, a9, .Lscv_chk_scr
    l8ui    a11, a3, 1
    movi    a12, 'g'
    bne     a11, a12, .Lscv_chk_scr
    l8ui    a11, a3, 2
    movi    a12, 'p'
    bne     a11, a12, .Lscv_chk_scr
    l8ui    a11, a3, 3
    movi    a12, 's'
    bne     a11, a12, .Lscv_chk_scr
    l8ui    a11, a3, 4
    movi    a12, ':'
    bne     a11, a12, .Lscv_chk_scr
    movi    a13, 0
    l8ui    a11, a3, 5
    movi    a12, '1'
    beq     a11, a12, .Lscv_gps_1
    movi    a12, 'o'
    bne     a11, a12, .Lscv_gps_st
    movi    a9, 6
    bltu    a8, a9, .Lscv_gps_st
    l8ui    a11, a3, 6
    movi    a12, 'n'
    bne     a11, a12, .Lscv_gps_st
.Lscv_gps_1:
    movi    a13, 1
.Lscv_gps_st:
    movi    a10, g_comp_gps_en
    s8i     a13, a10, 0
    movi    a10, g_ui_gps_valid
    beqz    a10, .Lscv_gps_ui
    movi    a11, 0xFF
    beqz    a13, 11f
    movi    a11, 0
11: s8i     a11, a10, 0
.Lscv_gps_ui:
    movi    a10, g_comp_ts_dirty
    movi    a13, 1
    s8i     a13, a10, 0
    movi    a10, g_comp_gps_dirty
    s8i     a13, a10, 0
    j       .Lcmd_ok

.Lscv_chk_scr:
    /* Parse "screen:<auto|on|1|manual|off|0>" into g_comp_screen_mode + g_comp_screen_dirty */
    movi    a9, 8
    bltu    a8, a9, .Lscv_raw
    l8ui    a11, a3, 1
    movi    a12, 's'
    bne     a11, a12, .Lscv_raw
    l8ui    a11, a3, 2
    movi    a12, 'c'
    bne     a11, a12, .Lscv_raw
    l8ui    a11, a3, 7
    movi    a12, ':'
    bne     a11, a12, .Lscv_raw
    l8ui    a11, a3, 8
    movi    a13, 0
    movi    a12, 'a'
    beq     a11, a12, 2f
    movi    a12, '1'
    beq     a11, a12, 2f
    movi    a12, 'm'
    bne     a11, a12, 3f
    movi    a13, 1
    j       2f
3:  movi    a12, '0'
    bne     a11, a12, 4f
    movi    a13, 2
    j       2f
4:  movi    a12, 'o'
    bne     a11, a12, .Lcmd_ok
    l8ui    a11, a3, 9
    movi    a12, 'n'
    beq     a11, a12, 2f
    movi    a12, 'f'
    bne     a11, a12, .Lcmd_ok
    movi    a13, 2
2:  movi    a10, g_comp_screen_mode
    s8i     a13, a10, 0
    movi    a10, g_comp_screen_dirty
    movi    a13, 1
    s8i     a13, a10, 0
    movi    a10, g_comp_gps_dirty
    s8i     a13, a10, 0
    j       .Lcmd_ok

.Lscv_raw:
    movi    a10, g_comp_custom_vars
    addi    a11, a3, 1
    mov     a12, a8
    XLEA    a9, sp, 340
    s32i    a8, a9, 0
    call8   comp_memcpy
    XLEA    a9, sp, 340
    l32i    a8, a9, 0
    movi    a10, g_comp_custom_vars
    add     a10, a10, a8
    movi    a11, 0
    s8i     a11, a10, 0
    j       .Lcmd_ok

.Lcmd_get_advert_path:
    movi    a8, 34; bltu a4, a8, .Lcmd_err_arg
    movi    a8, g_comp_adv_paths; movi a9, 0
1:  movi    a10, COMP_ADV_PATH_SLOTS; bgeu a9, a10, .Lcmd_err_not_found
    l32i    a10, a8, 8; beqz a10, 2f
    XLEA    a11, sp, 340; s32i a8, a11, 0; s32i a9, a11, 4
    mov     a10, a8; addi a11, a3, 2; movi a12, 7; call8 comp_memeq
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    bnez    a10, .Lgap_hit
2:  addi    a8, a8, COMP_ADV_PATH_STRIDE; addi a9, a9, 1; j 1b
.Lgap_hit:
    l8ui    a9, a8, 7
    extui   a10, a9, 6, 2; addi a10, a10, 1; extui a11, a9, 0, 6; mull a10, a10, a11
    movi    a11, 64; bgeu a11, a10, 3f; mov a10, a11
3:  addi    a11, a10, 9; bltu a6, a11, .Lcf_zero
    XLEA    a11, sp, 340; s32i a8, a11, 0; s32i a10, a11, 8
    movi    a11, RESP_CODE_ADVERT_PATH; s8i a11, a7, 0
    addi    a10, a7, 1; l32i a11, a8, 8; call8 comp_write_u32_le
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a12, a11, 8
    l8ui    a9, a8, 7; s8i a9, a7, 5
    addi    a10, a7, 6; addi a11, a8, 12; call8 comp_memcpy
    XLEA    a11, sp, 340; l32i a10, a11, 8; addi a4, a10, 6
    j       .Lcf_finish

/* --- 50, 51, 52 --- */
.Lcmd_send_binary_req:
    movi    a8, 34; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    addi    a8, a4, -33
    movi    a9, 140; bltu a9, a8, .Lcmd_err_arg
    XLEA    a9, sp, 340; addi a10, a8, 4; s32i a10, a9, 4; s32i a8, a9, 12
    l32i    a11, a2, NODE_OFF_RTC_SEC; bnez a11, 1f; movi a11, 1
1:  movi    a8, g_comp_pending_req; s32i a11, a8, 0
    addi    a10, sp, 32; call8 comp_write_u32_le
    XLEA    a9, sp, 340; l32i a12, a9, 12
    addi    a10, sp, 36; addi a11, a3, 33; call8 comp_memcpy

.Lsend_req_common:
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a3, 1; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    addi    a11, a3, 1; movi a12, MC_PT_REQ
    call8   comp_prep_peer_route
    XLEA    a9, sp, 340; s32i a10, a9, 8
    movi    a8, g_comp_tx_pkt
    l8ui    a10, a3, 1; s8i a10, a8, (PKT_OFF_PAYLOAD + 0)
    l8ui    a10, a2, NODE_OFF_PUB_KEY; s8i a10, a8, (PKT_OFF_PAYLOAD + 1)
    mov     a10, sp; addi a11, a8, (PKT_OFF_PAYLOAD + 2); addi a12, sp, 32; l32i a13, a9, 4
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 2
    movi    a8, g_comp_tx_pkt; s16i a10, a8, PKT_OFF_PAYLOAD_LEN
    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    XLEA    a9, sp, 340; l32i a8, a9, 8
    movi    a10, RESP_CODE_SENT; s8i a10, a7, 0; s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, sp, 32; movi a12, 4; call8 comp_memcpy
    addi    a10, a7, 6; movi a11, 5000; call8 comp_write_u32_le
    movi    a4, 10; j .Lcf_finish

.Lcmd_factory_reset:
    movi    a8, 0
    movi    a9, g_comp_contact_cnt;  s32i a8, a9, 0
    movi    a9, g_msgq_count;        s32i a8, a9, 0
    movi    a9, g_msgq_head;         s32i a8, a9, 0
    movi    a9, g_comp_chan_inited;  s32i a8, a9, 0
    call8   mc_companion_init_channels
    j       .Lcmd_reboot

.Lcmd_send_path_disc:
    movi    a8, 34; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; bnez a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    addi    a3, a3, 1               /* skip reserved byte -> a3+1 = pub32 */
    /* Require known contact or neighbor (cmd.rs:795) */
    addi    a10, a3, 1; call8 comp_find_contact32
    bnez    a10, .Lspd_peer_ok
    l32i    a8, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a10, NEIGHBOR_MAX; bgeu a10, a8, 1f; mov a8, a10
1:  movi    a10, NODE_OFF_NEIGHBORS; add a10, a2, a10
    movi    a11, 0
2:  bgeu    a11, a8, .Lcmd_err_not_found
    XLEA    a9, sp, 340; s32i a8, a9, 0; s32i a10, a9, 4; s32i a11, a9, 8
    mov     a11, a10; addi a10, a3, 1; movi a12, 32; call8 comp_memeq
    XLEA    a9, sp, 340
    bnez    a10, .Lspd_peer_ok
    l32i    a8, a9, 0; l32i a10, a9, 4; l32i a11, a9, 8
    addi    a10, a10, NEIGHBOR_STRIDE; addi a11, a11, 1; j 2b
.Lspd_peer_ok:
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a3, 1; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lcmd_err_table_full
    mov     a10, a2; call8 comp_unique_ts
    mov     a11, a10
    movi    a8, g_comp_pending_disc; s32i a11, a8, 0
    XLEA    a9, sp, 340; s32i a11, a9, 0
    addi    a10, sp, 32; call8 comp_write_u32_le
    addi    a8, sp, 32
    movi    a9, REQ_TYPE_GET_TELEMETRY; s8i a9, a8, 4
    movi    a9, 0xFE;                   s8i a9, a8, 5
    movi    a9, 0; s8i a9, a8, 6; s8i a9, a8, 7; s8i a9, a8, 8
    XLEA    a9, sp, 340; l32i a11, a9, 0; movi a10, 0x5A; xor a11, a11, a10
    addi    a10, sp, 41; call8 comp_write_u32_le
    movi    a10, 0; addi a11, a3, 1; movi a12, MC_PT_REQ
    call8   comp_prep_peer_route
    movi    a8, g_comp_tx_pkt
    l8ui    a10, a3, 1; s8i a10, a8, (PKT_OFF_PAYLOAD + 0)
    l8ui    a10, a2, NODE_OFF_PUB_KEY; s8i a10, a8, (PKT_OFF_PAYLOAD + 1)
    mov     a10, sp; addi a11, a8, (PKT_OFF_PAYLOAD + 2); addi a12, sp, 32; movi a13, 13
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 2
    movi    a8, g_comp_tx_pkt; s16i a10, a8, PKT_OFF_PAYLOAD_LEN
    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    movi    a8, RESP_CODE_SENT; s8i a8, a7, 0
    movi    a8, 1;              s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, sp, 32; movi a12, 4; call8 comp_memcpy
    addi    a10, a7, 6; movi a11, 5000; call8 comp_write_u32_le
    movi    a4, 10; j .Lcf_finish

/* --- 54, 55, 56, 57, 58, 59, 60, 61, 65 --- */
.Lcmd_set_flood_scope_54:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    movi    a9, 1; beq a8, a9, .Lsfs54_unsc
    bnez    a8, .Lcmd_err_arg
    movi    a9, g_comp_send_unscoped; s8i a8, a9, 0
    movi    a9, 18; bltu a4, a9, .Lsfs54_zero
    movi    a10, g_comp_send_scope; addi a11, a3, 2; movi a12, 16
    call8   comp_memcpy
    j       .Lcmd_ok
.Lsfs54_zero:
    movi    a10, g_comp_send_scope; movi a11, 16; call8 comp_memzero
    j       .Lcmd_ok
.Lsfs54_unsc:
    movi    a8, g_comp_send_unscoped; movi a9, 1; s8i a9, a8, 0
    j       .Lcmd_ok

/* --- 57. CMD_SEND_ANON_REQ: [57, pub32, data...] --- */
.Lcmd_send_anon_req:
    movi    a8, 34; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    addi    a8, a4, -33
    movi    a9, 130; bltu a9, a8, .Lcmd_err_table_full
    XLEA    a9, sp, 340; s32i a8, a9, 4     /* [344] = extra_len */
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a3, 1; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lcmd_err_table_full
    addi    a10, a3, 1; call8 comp_find_contact32
    XLEA    a9, sp, 340; s32i a10, a9, 0    /* [340] = slot_or_0 */
    mov     a10, a2; call8 comp_unique_ts
    mov     a11, a10
    movi    a8, g_comp_pending_req; s32i a11, a8, 0
    addi    a10, sp, 32; call8 comp_write_u32_le
    XLEA    a9, sp, 340; l32i a12, a9, 4
    addi    a10, sp, 36; addi a11, a3, 33; call8 comp_memcpy
    XLEA    a9, sp, 340; l32i a10, a9, 0
    beqz    a10, .Lsar_direct0
    addi    a11, a3, 1; movi a12, MC_PT_ANON_REQ
    call8   comp_prep_peer_route
    XLEA    a9, sp, 340; s32i a10, a9, 8    /* [348] = sent_flag */
    j       .Lsar_enc
.Lsar_direct0:
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    movi    a8, g_comp_tx_pkt
    movi    a10, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    s8i     a10, a8, PKT_OFF_HEADER
    movi    a10, 0; s8i a10, a8, PKT_OFF_PATH_LEN
    XLEA    a9, sp, 340; s32i a10, a9, 8
.Lsar_enc:
    movi    a8, g_comp_tx_pkt
    l8ui    a10, a3, 1; s8i a10, a8, PKT_OFF_PAYLOAD
    addi    a10, a8, (PKT_OFF_PAYLOAD + 1); addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 32; call8 comp_memcpy
    XLEA    a9, sp, 340; l32i a13, a9, 4; addi a13, a13, 4
    mov     a10, sp; movi a11, g_comp_tx_pkt; addi a11, a11, (PKT_OFF_PAYLOAD + 33); addi a12, sp, 32
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 33
    movi    a8, g_comp_tx_pkt; s16i a10, a8, PKT_OFF_PAYLOAD_LEN
    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    XLEA    a9, sp, 340; l32i a8, a9, 8
    movi    a10, RESP_CODE_SENT; s8i a10, a7, 0; s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, sp, 32; movi a12, 4; call8 comp_memcpy
    addi    a10, a7, 6; movi a11, 5000; call8 comp_write_u32_le
    movi    a4, 10; j .Lcf_finish

.Lcmd_send_control_data:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; movi a9, 0x80; bltu a8, a9, .Lcmd_err_arg
    addi    a8, a4, -1
    movi    a9, MC_MAX_PACKET_PAYLOAD; bltu a9, a8, .Lcmd_err_arg
    XLEA    a9, sp, 340; s32i a8, a9, 0
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    XLEA    a9, sp, 340; l32i a8, a9, 0
    movi    a10, g_comp_tx_pkt
    movi    a11, ((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT); s8i a11, a10, PKT_OFF_HEADER
    s16i    a8, a10, PKT_OFF_PAYLOAD_LEN
    addi    a10, a10, PKT_OFF_PAYLOAD; addi a11, a3, 1; mov a12, a8; call8 comp_memcpy
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

.Lcmd_get_stats:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    beqz    a8, .Lgs_core
    movi    a9, 1; beq a8, a9, .Lgs_radio
    movi    a9, 2; beq a8, a9, .Lgs_pkts
    j       .Lcmd_err_arg
.Lgs_core:
    movi    a8, 14; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_STATS; s8i a8, a7, 0; movi a8, 0; s8i a8, a7, 1
    l16ui   a8, a2, NODE_OFF_BATT_MV; s8i a8, a7, 2; extui a9, a8, 8, 8; s8i a9, a7, 3
    l32i    a10, a2, NODE_OFF_UPTIME_MS; movi a11, 1000; call8 xt_udiv32
    mov     a11, a10; addi a10, a7, 4; call8 comp_write_u32_le
    l32i    a8, a2, NODE_OFF_ERR_COUNT; s8i a8, a7, 8; extui a9, a8, 8, 8; s8i a9, a7, 9
    movi    a8, g_msgq_count; l32i a8, a8, 0; s8i a8, a7, 10
    movi    a4, 11; j .Lcf_finish
.Lgs_radio:
    movi    a8, 17; bltu a6, a8, .Lcf_zero
    mov     a10, a7; movi a11, 14; call8 comp_memzero
    movi    a8, RESP_CODE_STATS; s8i a8, a7, 0; movi a8, 1; s8i a8, a7, 1
    movi    a8, 0x90; s8i a8, a7, 2; movi a8, 0xFF; s8i a8, a7, 3
    movi    a4, 14; j .Lcf_finish
.Lgs_pkts:
    movi    a8, 37; bltu a6, a8, .Lcf_zero
    mov     a10, a7; movi a11, 34; call8 comp_memzero
    movi    a8, RESP_CODE_STATS; s8i a8, a7, 0; movi a8, 2; s8i a8, a7, 1
    addi    a10, a7, 2;  l32i a11, a2, NODE_OFF_RX_COUNT; call8 comp_write_u32_le
    addi    a10, a7, 6;  l32i a11, a2, NODE_OFF_TX_COUNT; call8 comp_write_u32_le
    addi    a10, a7, 10; l32i a11, a2, NODE_OFF_TX_COUNT; call8 comp_write_u32_le
    addi    a10, a7, 18; l32i a11, a2, NODE_OFF_RX_COUNT; call8 comp_write_u32_le
    addi    a10, a7, 26; l32i a11, a2, NODE_OFF_ERR_COUNT; call8 comp_write_u32_le
    movi    a4, 34; j .Lcf_finish

.Lcmd_set_autoadd:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; movi a9, g_comp_autoadd_cfg; s8i a8, a9, 0
    movi    a8, 3; bltu a4, a8, .Lcmd_ok
    l8ui    a8, a3, 2; movi a9, g_comp_autoadd_hops; s8i a8, a9, 0
    j       .Lcmd_ok

.Lcmd_get_autoadd:
    movi    a8, 6; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_AUTOADD_CONFIG; s8i a8, a7, 0
    movi    a8, g_comp_autoadd_cfg;  l8ui a8, a8, 0; s8i a8, a7, 1
    movi    a8, g_comp_autoadd_hops; l8ui a8, a8, 0; s8i a8, a7, 2
    movi    a4, 3; j .Lcf_finish

.Lcmd_get_allowed_freq:
    movi    a8, 28; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_ALLOWED_REPEAT_FREQ; s8i a8, a7, 0
    addi    a10, a7, 1;  movi a11, 433000; call8 comp_write_u32_le
    addi    a10, a7, 5;  movi a11, 435000; call8 comp_write_u32_le
    addi    a10, a7, 9;  movi a11, 868000; call8 comp_write_u32_le
    addi    a10, a7, 13; movi a11, 870000; call8 comp_write_u32_le
    addi    a10, a7, 17; movi a11, 902000; call8 comp_write_u32_le
    addi    a10, a7, 21; movi a11, 928000; call8 comp_write_u32_le
    movi    a4, 25; j .Lcf_finish

/* --- 65. CMD_SEND_RAW_PACKET: [65, priority, raw_wire_pkt...] --- */
.Lcmd_send_raw_pkt:
    movi    a8, 4; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 2
    addi    a11, a4, -2
    movi    a12, g_comp_tx_pkt
    call8   mc_packet_parse
    beqz    a10, .Lcmd_err_arg
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

.Lcmd_set_hash_mode:
    movi    a8, 3; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; bnez a8, .Lcmd_err_arg
    l8ui    a8, a3, 2; movi a9, 2; bltu a9, a8, .Lcmd_err_arg
    movi    a9, g_comp_hash_mode; s8i a8, a9, 0
    l16ui   a9, a2, NODE_OFF_FLAGS
    movi    a10, ~NODE_FLAG_HASH_MODE_MASK; and a9, a9, a10
    slli    a8, a8, NODE_FLAG_HASH_MODE_SHIFT; or a9, a9, a8
    s16i    a9, a2, NODE_OFF_FLAGS
    j       .Lcmd_ok

/* --- 63 & 64. CMD_SET/GET_DEFAULT_FLOOD_SCOPE --- */
.Lcmd_set_flood_scope:
    movi    a8, 1; beq a4, a8, .Lsfs_clear
    movi    a8, 48; bltu a4, a8, .Lcmd_err_arg
    addi    a8, a3, 1; movi a9, 0; movi a10, 31
.Lsfs_scan:
    beq     a9, a10, .Lcmd_err_arg
    add     a11, a8, a9; l8ui a12, a11, 0; beqz a12, .Lsfs_scanned
    addi    a9, a9, 1; j .Lsfs_scan
.Lsfs_scanned:
    beqz    a9, .Lcmd_err_arg
    XLEA    a11, sp, 340; s32i a9, a11, 0
    movi    a10, g_comp_scope_name; mov a11, a8; mov a12, a9; call8 comp_memcpy
    XLEA    a11, sp, 340; l32i a9, a11, 0
    movi    a10, g_comp_scope_name; add a10, a10, a9; movi a11, 0; s8i a11, a10, 0
    movi    a10, g_comp_scope_key; addi a11, a3, 32; movi a12, 16; call8 comp_memcpy
    movi    a8, g_comp_send_unscoped; movi a9, 0; s8i a9, a8, 0
    j       .Lcmd_ok
.Lsfs_clear:
    movi    a10, g_comp_scope_name; movi a11, 32; call8 comp_memzero
    movi    a10, g_comp_scope_key;  movi a11, 16; call8 comp_memzero
    j       .Lcmd_ok

.Lcmd_get_flood_scope:
    movi    a8, g_comp_scope_name; l8ui a8, a8, 0; beqz a8, .Lgfs_empty
    movi    a8, 51; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_DEFAULT_FLOOD_SCOPE; s8i a8, a7, 0
    addi    a10, a7, 1; movi a11, g_comp_scope_name; movi a12, 31; call8 comp_write_padded
    addi    a10, a7, 32; movi a11, g_comp_scope_key; movi a12, 16; call8 comp_memcpy
    movi    a4, 48; j .Lcf_finish
.Lgfs_empty:
    movi    a8, RESP_CODE_DEFAULT_FLOOD_SCOPE; s8i a8, a7, 0
    movi    a4, 1; j .Lcf_finish

/* --- 66. CMD_RUN_CLI_COMMAND: [66, utf8...] -> [29, opt "xx|", reply...] --- */
.Lcmd_run_cli:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 10; bltu a6, a8, .Lcf_zero
    addi    a8, a3, 1               /* p */
    addi    a9, a4, -1              /* len */
1:  beqz    a9, 2f
    l8ui    a10, a8, 0
    movi    a11, ' ';  beq a10, a11, 3f
    movi    a11, '\t'; beq a10, a11, 3f
    j       2f
3:  addi    a8, a8, 1; addi a9, a9, -1; j 1b
2:  beqz    a9, 4f
    add     a10, a8, a9; addi a10, a10, -1; l8ui a10, a10, 0
    movi    a11, ' ';  beq a10, a11, 5f
    movi    a11, '\r'; beq a10, a11, 5f
    movi    a11, '\n'; beq a10, a11, 5f
    j       4f
5:  addi    a9, a9, -1; j 2b
4:  movi    a10, RESP_CODE_CLI_REPLY; s8i a10, a7, 0
    movi    a10, 1                  /* out_pos = 1 */
    movi    a11, 4; bltu a9, a11, .Lrcli_nopfx
    l8ui    a11, a8, 2; movi a12, '|'; bne a11, a12, .Lrcli_nopfx
    l8ui    a11, a8, 0; s8i a11, a7, 1
    l8ui    a11, a8, 1; s8i a11, a7, 2
    s8i     a12, a7, 3
    movi    a10, 4
    addi    a8, a8, 3; addi a9, a9, -3
6:  beqz    a9, .Lrcli_nopfx
    l8ui    a11, a8, 0
    movi    a12, ' '
    bne     a11, a12, .Lrcli_nopfx
    addi    a8, a8, 1; addi a9, a9, -1; j 6b
.Lrcli_nopfx:
    XLEA    a11, sp, 340
    s32i    a8, a11, 0; s32i a9, a11, 4; s32i a10, a11, 8
    /* "ver" */
    movi    a12, 3; bne a9, a12, .Lrcli_chk_gfg
    mov     a10, a8; movi a11, .Lcli_ver; call8 comp_memeq
    beqz    a10, .Lrcli_chk_gfg
    movi    a11, .Lcomp_fw_ver; j .Lrcli_emit

.Lrcli_chk_gfg:
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 15; bne a9, a12, .Lrcli_chk_sfg
    mov     a10, a8; movi a11, .Lcli_get_fg; call8 comp_memeq
    beqz    a10, .Lrcli_chk_sfg
    movi    a8, g_comp_fg_en; l8ui a8, a8, 0
    movi    a11, .Lcli_on; bnez a8, .Lrcli_emit; movi a11, .Lcli_off; j .Lrcli_emit

.Lrcli_chk_sfg:
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 17; bltu a9, a12, .Lrcli_chk_tsync
    mov     a10, a8; movi a11, .Lcli_set_fg; movi a12, 16; call8 comp_memeq
    beqz    a10, .Lrcli_chk_tsync
    XLEA    a11, sp, 340; l32i a8, a11, 0; l8ui a8, a8, 16
    movi    a9, 1
    movi    a10, '0'; bne a8, a10, 31f; movi a9, 0
31: movi    a10, 'f'; l32i a12, a11, 0; l8ui a12, a12, 17; bne a12, a10, 32f; movi a9, 0
32: movi    a10, g_comp_fg_en; s8i a9, a10, 0
    movi    a11, .Lcli_ok; j .Lrcli_emit

.Lrcli_chk_tsync:
    /* "time sync" */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 9; bne a9, a12, .Lrcli_chk_gts
    mov     a10, a8; movi a11, .Lcli_tsync; call8 comp_memeq
    beqz    a10, .Lrcli_chk_gts
    movi    a8, mc_timesync_build_req
    beqz    a8, .Lrcli_ts_nogw
    mov     a10, a2; movi a11, g_comp_tx_pkt; callx8 a8
    beqz    a10, .Lrcli_ts_nogw
    mov     a10, a2; call8 comp_queue_tx
    movi    a11, .Lcli_ts_asking; j .Lrcli_emit
.Lrcli_ts_nogw:
    movi    a11, .Lcli_ts_nogw; j .Lrcli_emit

.Lrcli_chk_gts:
    /* "get time.sync" */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 13; bne a9, a12, .Lrcli_chk_sts
    mov     a10, a8; movi a11, .Lcli_get_ts; call8 comp_memeq
    beqz    a10, .Lrcli_chk_sts
    movi    a10, TIME_MODE_LISTEN
    movi    a8, mc_timesync_get_mode
    beqz    a8, 1f
    callx8  a8
1:  movi    a11, .Lcli_gt_off
    beqz    a10, .Lrcli_emit
    movi    a11, .Lcli_gt_auto
    movi    a8, TIME_MODE_AUTO
    beq     a10, a8, .Lrcli_emit
    movi    a11, .Lcli_gt_listen
    j       .Lrcli_emit

.Lrcli_chk_sts:
    /* "set time.sync <off|listen|auto>" */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 15; bltu a9, a12, .Lrcli_chk_gtst
    mov     a10, a8; movi a11, .Lcli_set_ts; movi a12, 14; call8 comp_memeq
    beqz    a10, .Lrcli_chk_gtst
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    l8ui    a12, a8, 14
    movi    a10, TIME_MODE_LISTEN
    movi    a13, '0'; bne a12, a13, 1f; movi a10, TIME_MODE_OFF;  j 4f
1:  movi    a13, '2'; bne a12, a13, 2f; movi a10, TIME_MODE_AUTO; j 4f
2:  movi    a13, 'a'; bne a12, a13, 3f; movi a10, TIME_MODE_AUTO; j 4f
3:  movi    a13, 'o'; bne a12, a13, 4f
    movi    a13, 16; bltu a9, a13, 4f
    l8ui    a12, a8, 15; movi a13, 'f'; bne a12, a13, 4f
    movi    a10, TIME_MODE_OFF
4:  movi    a8, mc_timesync_set_mode
    beqz    a8, 5f
    callx8  a8
5:  movi    a8, g_comp_ts_dirty; movi a9, 1; s8i a9, a8, 0
    movi    a11, .Lcli_ok; j .Lrcli_emit

.Lrcli_chk_gtst:
    /* "get time.status" */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 15; bne a9, a12, .Lrcli_chk_gsclk
    mov     a10, a8; movi a11, .Lcli_get_tstat; call8 comp_memeq
    beqz    a10, .Lrcli_chk_gsclk
    movi    a10, TIME_CLOCK_UNKNOWN
    movi    a8, mc_timesync_get_clock_state
    beqz    a8, 1f
    callx8  a8
1:  movi    a11, .Lcli_gt_trst
    movi    a8, TIME_CLOCK_TRUSTED; beq a10, a8, 2f
    movi    a11, .Lcli_gt_appx
    movi    a8, TIME_CLOCK_APPROX;  beq a10, a8, 2f
    movi    a11, .Lcli_gt_unk
2:  XLEA    a12, sp, 340; l32i a10, a12, 8
    addi    a13, a6, -3             /* body_cap */
3:  l8ui    a8, a11, 0; beqz a8, 4f
    bgeu    a10, a13, 4f
    add     a9, a7, a10; s8i a8, a9, 0
    addi    a10, a10, 1; addi a11, a11, 1; j 3b
4:  mov     a12, a10                /* pos */
    mov     a10, a7                 /* dst_base */
    addi    a11, a6, -3             /* body_cap */
    l32i    a13, a2, NODE_OFF_RTC_SEC
    call8   comp_append_u32
    mov     a4, a10
    j       .Lcf_finish

.Lrcli_chk_gsclk:
    /* "get ui.show_clock" */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 17; bne a9, a12, .Lrcli_chk_ssclk
    mov     a10, a8; movi a11, .Lcli_get_sclk; call8 comp_memeq
    beqz    a10, .Lrcli_chk_ssclk
    movi    a8, g_comp_ui_show_clock; l8ui a8, a8, 0
    movi    a11, .Lcli_gt_1; bnez a8, .Lrcli_emit
    movi    a11, .Lcli_gt_0; j .Lrcli_emit

.Lrcli_chk_ssclk:
    /* "set ui.show_clock <0|1>" */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 19; bltu a9, a12, .Lrcli_chk_gscr
    mov     a10, a8; movi a11, .Lcli_set_sclk; movi a12, 18; call8 comp_memeq
    beqz    a10, .Lrcli_chk_gscr
    XLEA    a11, sp, 340; l32i a8, a11, 0; l8ui a8, a8, 18
    movi    a9, 1
    movi    a10, '0'; bne a8, a10, 1f; movi a9, 0
1:  movi    a10, g_comp_ui_show_clock; s8i a9, a10, 0
    movi    a10, g_comp_ts_dirty; movi a12, 1; s8i a12, a10, 0
    movi    a10, g_comp_gps_dirty; s8i a12, a10, 0
    movi    a11, .Lcli_now_1; bnez a9, .Lrcli_emit
    movi    a11, .Lcli_now_0; j .Lrcli_emit

.Lrcli_chk_gscr:
    /* "get screen" */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 10; bne a9, a12, .Lrcli_chk_sscr
    mov     a10, a8; movi a11, .Lcli_get_scr; call8 comp_memeq
    beqz    a10, .Lrcli_chk_sscr
    movi    a8, g_comp_screen_mode; l8ui a8, a8, 0
    movi    a11, .Lcli_gt_auto;   beqz a8, .Lrcli_emit
    movi    a11, .Lcli_gt_manual; movi a9, 1; beq a8, a9, .Lrcli_emit
    movi    a11, .Lcli_gt_off;    j .Lrcli_emit

.Lrcli_chk_sscr:
    /* "set screen <auto|manual|off>" */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 12; bltu a9, a12, .Lrcli_chk_gphm
    mov     a10, a8; movi a11, .Lcli_set_scr; movi a12, 11; call8 comp_memeq
    beqz    a10, .Lrcli_chk_gphm
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    l8ui    a12, a8, 11
    movi    a10, 0
    movi    a13, 'a'; beq a12, a13, 3f
    movi    a13, '1'; beq a12, a13, 3f
    movi    a13, 'm'; bne a12, a13, 1f; movi a10, 1; j 3f
1:  movi    a13, '0'; bne a12, a13, 2f; movi a10, 2; j 3f
2:  movi    a13, 'o'; bne a12, a13, 4f
    movi    a13, 13; bltu a9, a13, 4f
    l8ui    a12, a8, 12
    movi    a13, 'n'; beq a12, a13, 3f
    movi    a13, 'f'; bne a12, a13, 4f
    movi    a10, 2
3:  movi    a8, g_comp_screen_mode;  s8i a10, a8, 0
    movi    a8, g_comp_screen_dirty; movi a9, 1; s8i a9, a8, 0
    movi    a8, g_comp_gps_dirty; s8i a9, a8, 0
4:  movi    a11, .Lcli_ok; j .Lrcli_emit

.Lrcli_chk_gphm:
    /* "get path.hash.mode" -> "> 0|1|2" */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 18; bne a9, a12, .Lrcli_chk_sphm
    mov     a10, a8; movi a11, .Lcli_get_phm; call8 comp_memeq
    beqz    a10, .Lrcli_chk_sphm
    movi    a8, g_comp_hash_mode; l8ui a8, a8, 0
    movi    a11, .Lcli_gt_0; beqz a8, .Lrcli_emit
    movi    a11, .Lcli_gt_1; movi a9, 1; beq a8, a9, .Lrcli_emit
    movi    a11, .Lcli_gt_2; j .Lrcli_emit

.Lrcli_chk_sphm:
    /* "set path.hash.mode <0|1|2>" */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 20; bltu a9, a12, .Lrcli_chk_v119
    mov     a10, a8; movi a11, .Lcli_set_phm; movi a12, 19; call8 comp_memeq
    beqz    a10, .Lrcli_chk_v119
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 20; bne a9, a12, .Lrcli_phm_err
    l8ui    a10, a8, 19
    addi    a10, a10, -'0'
    movi    a12, 2; bltu a12, a10, .Lrcli_phm_err
    movi    a8, g_comp_hash_mode; s8i a10, a8, 0
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, ~NODE_FLAG_HASH_MODE_MASK; and a8, a8, a9
    slli    a10, a10, NODE_FLAG_HASH_MODE_SHIFT; or a8, a8, a10
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a8, g_comp_gps_dirty; movi a9, 1; s8i a9, a8, 0
    movi    a11, .Lcli_ok; j .Lrcli_emit
.Lrcli_phm_err:
    movi    a11, .Lcli_err_phm; j .Lrcli_emit

.Lrcli_chk_v119:
    /* "ble diag" (4 words) or "ble log" (16 words) */
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 8; bne a9, a12, .Lrcli_chk_ble_log
    mov     a10, a8; movi a11, .Lcli_ble_diag; call8 comp_memeq
    beqz    a10, .Lrcli_do_v119
    movi    a8, hal_ble_diag
    beqz    a8, .Lrcli_do_v119
    XLEA    a10, sp, 360
    callx8  a8
    movi    a12, 4
    j       .Lbd_emit
.Lrcli_chk_ble_log:
    movi    a12, 7; bne a9, a12, .Lrcli_do_v119
    mov     a10, a8; movi a11, .Lcli_ble_log; call8 comp_memeq
    beqz    a10, .Lrcli_do_v119
    movi    a8, hal_ble_log
    beqz    a8, .Lrcli_do_v119
    XLEA    a10, sp, 360
    callx8  a8
    movi    a12, 16
.Lbd_emit:
    XLEA    a11, sp, 340; s32i a12, a11, 12      /* word count (4 or 16) */
    l32i    a10, a11, 8                          /* out_pos */
    movi    a8, 0                                /* word idx */
.Lbd_wlp:
    XLEA    a11, sp, 340; l32i a12, a11, 12
    bgeu    a8, a12, .Lbd_done
    beqz    a8, 1f
    add     a9, a7, a10; movi a11, ' '; s8i a11, a9, 0; addi a10, a10, 1
1:  slli    a9, a8, 2
    XLEA    a11, sp, 360; add a11, a11, a9; l32i a12, a11, 0
    movi    a13, 28
.Lbd_nlp:
    ssr     a13; srl a14, a12; extui a14, a14, 0, 4
    movi    a15, 10; bltu a14, a15, 2f; addi a14, a14, 7
2:  addi    a14, a14, '0'
    add     a9, a7, a10; s8i a14, a9, 0; addi a10, a10, 1
    beqz    a13, 3f
    addi    a13, a13, -4
    j       .Lbd_nlp
3:  addi    a8, a8, 1
    j       .Lbd_wlp
.Lbd_done:
    mov     a4, a10
    j       .Lcf_finish

.Lrcli_do_v119:
    /* v1.19 common CLI extensions + mc_cli_ext */
    movi    a8, mc_v119_cli_ext
    beqz    a8, 41f
    XLEA    a11, sp, 340
    l32i    a9, a11, 8              /* out_pos */
    addi    a14, a6, -3
    bgeu    a9, a14, 41f
    sub     a14, a14, a9            /* rem_cap */
    add     a13, a7, a9             /* dst */
    mov     a10, a2                 /* node */
    l32i    a12, a11, 4             /* cmd_len */
    l32i    a11, a11, 0             /* cmd_ptr */
    callx8  a8
    beqz    a10, 41f
    XLEA    a11, sp, 340
    l32i    a9, a11, 8
    add     a4, a9, a10
    j       .Lcf_finish
41: movi    a11, .Lcli_unknown
.Lrcli_emit:
    XLEA    a12, sp, 340; l32i a10, a12, 8
1:  l8ui    a8, a11, 0; beqz a8, 2f
    addi    a9, a10, 4; bgeu a9, a6, 2f
    add     a9, a7, a10; s8i a8, a9, 0
    addi    a10, a10, 1; addi a11, a11, 1; j 1b
2:  mov     a4, a10; j .Lcf_finish

/* --- 0x70 MCRS --- */
.Lcmd_mcrs:
    movi    a8, mc_mcrs_handle_cmd; beqz a8, .Lcmd_unsup
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a7; addi a14, a6, -3
    callx8  a8
    beqz    a10, .Lcf_zero
    mov     a4, a10; j .Lcf_finish

/* --- Common Responses --- */
.Lcmd_ok:
    movi    a8, RESP_CODE_OK; s8i a8, a7, 0
    movi    a4, 1; j .Lcf_finish

.Lcmd_err_not_found:
    movi    a8, ERR_CODE_NOT_FOUND; j .Lcmd_err
.Lcmd_err_table_full:
    movi    a8, ERR_CODE_TABLE_FULL; j .Lcmd_err
.Lcmd_err_bad_state:
    movi    a8, ERR_CODE_BAD_STATE; j .Lcmd_err
.Lcmd_err_arg:
    movi    a8, ERR_CODE_ILLEGAL_ARG
.Lcmd_err:
    movi    a9, 5; bltu a6, a9, .Lcf_zero
    movi    a9, RESP_CODE_ERR; s8i a9, a7, 0
    s8i     a8, a7, 1
    movi    a4, 2

.Lcf_finish:
    movi    a8, COMP_FRAME_OUT; s8i a8, a5, 0
    s8i     a4, a5, 1
    extui   a8, a4, 8, 8;       s8i a8, a5, 2
    addi    a2, a4, 3
    retw.n

.Lcf_zero:
    movi    a2, 0
    retw.n
    .size mc_companion_handle_frame, .-mc_companion_handle_frame
