/* ============================================================================
 * u32 mc_companion_upsert_advert(NodeState *node, const Packet *pkt, u32 force_add)
 *   a2=node, a3=pkt, a4=force_add -> 0=err/full, 1=existing, 2=added, 3=manual_defer
 * ============================================================================ */
    .align 4
    .global mc_companion_upsert_advert
    .type mc_companion_upsert_advert, @function
mc_companion_upsert_advert:
    entry   sp, 224
    beqz    a2, .Lcua_ret0
    beqz    a3, .Lcua_ret0
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 100; bltu a5, a8, .Lcua_ret0
    movi    a8, 132; bltu a8, a5, .Lcua_ret0

    addi    a6, a3, PKT_OFF_PAYLOAD /* pub32 */
    addi    a10, a6, 32; call8 comp_read_u32_le
    s32i    a10, sp, 0              /* [0] = adv_ts */

    /* Record AdvertPath entry */
    movi    a8, g_comp_adv_path_next; l32i a9, a8, 0
    addi    a11, a9, 1; extui a11, a11, 0, 4; s32i a11, a8, 0
    movi    a8, COMP_ADV_PATH_STRIDE; mull a9, a9, a8
    movi    a8, g_comp_adv_paths; add a9, a8, a9
    s32i    a9, sp, 4
    mov     a10, a9; mov a11, a6; movi a12, 7; call8 comp_memcpy
    l32i    a9, sp, 4
    l8ui    a8, a3, PKT_OFF_PATH_LEN; s8i a8, a9, 7
    l32i    a8, a2, NODE_OFF_RTC_SEC; bnez a8, 1f; l32i a8, sp, 0
1:  s32i    a8, a9, 8
    addi    a10, a9, 12; addi a11, a3, PKT_OFF_PATH; movi a12, 64; call8 comp_memcpy

    /* Record raw advert blob */
    movi    a8, g_comp_adv_blob_next; l32i a9, a8, 0
    addi    a11, a9, 1; extui a11, a11, 0, 3; s32i a11, a8, 0
    movi    a8, COMP_ADV_BLOB_STRIDE; mull a9, a9, a8
    movi    a8, g_comp_adv_blobs; add a9, a8, a9
    s32i    a9, sp, 4
    mov     a10, a9; mov a11, a6; movi a12, 32; call8 comp_memcpy
    l32i    a9, sp, 4
    mov     a10, a3; addi a11, a9, 36; call8 mc_packet_encode
    l32i    a9, sp, 4
    bgez    a10, 2f; movi a10, 0
2:  s16i    a10, a9, 32

    /* Parse app_data[0..app_len) */
    addi    a7, a5, -100            /* app_len */
    movi    a8, MC_ADV_TYPE_CHAT; s32i a8, sp, 8   /* [8] = adv_type */
    movi    a8, 0; s32i a8, sp, 12; s32i a8, sp, 16 /* [12]=lat, [16]=lon */
    addi    a10, sp, 32; movi a11, 32; call8 comp_memzero

    beqz    a7, .Lcua_lookup
    XLEA    a8, a3, (PKT_OFF_PAYLOAD + 100)
    l8ui    a9, a8, 0               /* flags */
    extui   a10, a9, 0, 4; s32i a10, sp, 8
    movi    a11, 1                  /* idx */
    extui   a10, a9, 4, 1; beqz a10, 3f
    addi    a10, a11, 8; bltu a7, a10, 3f
    add     a10, a8, a11; s32i a8, sp, 20; s32i a9, sp, 24; s32i a11, sp, 28
    call8   comp_read_u32_le; s32i a10, sp, 12
    l32i    a8, sp, 20; l32i a11, sp, 28; add a10, a8, a11; addi a10, a10, 4
    call8   comp_read_u32_le; s32i a10, sp, 16
    l32i    a8, sp, 20; l32i a9, sp, 24; l32i a11, sp, 28; addi a11, a11, 8
3:  extui   a10, a9, 5, 1; beqz a10, 4f; addi a11, a11, 2
4:  extui   a10, a9, 6, 1; beqz a10, 5f; addi a11, a11, 2
5:  extui   a10, a9, 7, 1; beqz a10, .Lcua_lookup
    bgeu    a11, a7, .Lcua_lookup
    sub     a12, a7, a11
    movi    a10, 31; bgeu a10, a12, 6f; mov a12, a10
6:  addi    a10, sp, 32; add a11, a8, a11; call8 comp_memcpy

.Lcua_lookup:
    mov     a10, a6; call8 comp_find_contact32
    bnez    a10, .Lcua_upd
    bnez    a4, .Lcua_alloc
    movi    a8, g_comp_manual_add; l8ui a8, a8, 0
    movi    a9, g_comp_autoadd_cfg; l8ui a9, a9, 0; or a8, a8, a9
    extui   a8, a8, 0, 1
    beqz    a8, .Lcua_alloc
    movi    a2, 3
    retw.n

.Lcua_alloc:
    movi    a8, g_comp_contact_cnt; l32i a9, a8, 0
    movi    a10, COMP_MAX_CONTACTS; bgeu a9, a10, .Lcua_ret0
    addi    a10, a9, 1; s32i a10, a8, 0
    movi    a8, COMP_CONT_STRIDE; mull a9, a9, a8
    movi    a8, g_comp_contacts; add a7, a8, a9
    mov     a10, a7; movi a11, COMP_CONT_STRIDE; call8 comp_memzero
    mov     a10, a7; mov a11, a6; movi a12, 32; call8 comp_memcpy
    movi    a8, OUT_PATH_UNKNOWN; s8i a8, a7, 66
    movi    a5, 2
    j       .Lcua_fill

.Lcua_upd:
    mov     a7, a10
    movi    a5, 1

.Lcua_fill:
    /* Teach TimeSync any contact pubkey matching a heard #time beacon prefix */
    movi    a8, mc_timesync_learn_pub
    beqz    a8, 0f
    mov     a10, a6
    callx8  a8
0:  l8ui    a8, sp, 32
    beqz    a8, 1f
    addi    a10, a7, 32; addi a11, sp, 32; movi a12, 32; call8 comp_memcpy
1:  l32i    a8, sp, 8; s8i a8, a7, 64
    XLEA    a10, a7, 131; l32i a11, sp, 0; call8 comp_write_u32_le
    l32i    a11, a2, NODE_OFF_RTC_SEC; bnez a11, 2f; l32i a11, sp, 0
2:  XLEA    a10, a7, 135; call8 comp_write_u32_le
    XLEA    a10, a7, 139; l32i a11, sp, 12; call8 comp_write_u32_le
    XLEA    a10, a7, 143; l32i a11, sp, 16; call8 comp_write_u32_le
    mov     a2, a5
    retw.n

.Lcua_ret0:
    movi    a2, 0
    retw.n
    .size mc_companion_upsert_advert, .-mc_companion_upsert_advert

/* ============================================================================
 * RX Helpers for mc_companion_rx_packet
 * ============================================================================ */

/* Decrypt contact/neighbor 1-byte src_hash packet (a2=node, a3=pkt, a4=out_sec32,
 * a5=out_pub32, a6=out_plain, a7=out_from32) -> returns a2=dec_len (>0) or 0,
 * writes matched contact slot ptr (or 0) to [out_from32 + 32]! */
    .align 4
    .type rx_decrypt_from_peer, @function
rx_decrypt_from_peer:
    entry   sp, 64
    l16ui   a8, a3, PKT_OFF_PAYLOAD_LEN
    movi    a9, 4; bltu a8, a9, .Lrdp_fail
    movi    a9, MC_MAX_PACKET_PAYLOAD; bltu a9, a8, .Lrdp_fail
    l8ui    a9, a3, (PKT_OFF_PAYLOAD + 0)
    l8ui    a10, a2, NODE_OFF_PUB_KEY
    bne     a9, a10, .Lrdp_fail

    l8ui    a9, a3, (PKT_OFF_PAYLOAD + 1)
    s32i    a8, sp, 0               /* pay_len */
    s32i    a9, sp, 4               /* src_hash */

    movi    a10, g_comp_contact_cnt; l32i a10, a10, 0
    s32i    a10, sp, 8              /* contact_cnt */
    l32i    a11, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a12, NEIGHBOR_MAX; bgeu a12, a11, 1f; mov a11, a12
1:  add     a11, a10, a11
    s32i    a11, sp, 12             /* total */
    movi    a12, 0
    s32i    a12, sp, 16             /* idx */

.Lrdp_loop:
    l32i    a12, sp, 16; l32i a11, sp, 12
    bgeu    a12, a11, .Lrdp_fail
    l32i    a10, sp, 8
    bgeu    a12, a10, .Lrdp_nbr
    movi    a13, COMP_CONT_STRIDE; mull a13, a12, a13
    movi    a14, g_comp_contacts; add a13, a14, a13
    s32i    a13, sp, 20             /* slot_or_0 */
    s32i    a13, sp, 24             /* cand_pub */
    j       .Lrdp_try
.Lrdp_nbr:
    sub     a13, a12, a10
    movi    a14, NEIGHBOR_STRIDE; mull a13, a13, a14
    movi    a14, NODE_OFF_NEIGHBORS; add a14, a2, a14; add a13, a14, a13
    movi    a14, 0; s32i a14, sp, 20
    s32i    a13, sp, 24

.Lrdp_try:
    l32i    a13, sp, 24
    l8ui    a14, a13, 0
    l32i    a9, sp, 4
    bne     a14, a9, .Lrdp_next
    /* v1.19 (#3639): skip empty/all-zero pub_key slot (prevent null-key ECDH sink) */
    movi    a8, 0
    movi    a10, 0
    movi    a11, 32
11: add     a12, a13, a10
    l8ui    a12, a12, 0
    or      a8, a8, a12
    addi    a10, a10, 1
    bltu    a10, a11, 11b
    beqz    a8, .Lrdp_next
    addi    a10, a2, NODE_OFF_PRV_KEY; mov a11, a13; mov a12, a4
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lrdp_next
    mov     a10, a4; mov a11, a6; addi a12, a3, (PKT_OFF_PAYLOAD + 2)
    l32i    a13, sp, 0; addi a13, a13, -2
    call8   mc_mac_then_decrypt
    movi    a8, 1
    blt     a10, a8, .Lrdp_next     /* SIGNED check because Xtensa returns -1 on MAC fail! */

    s32i    a10, sp, 28             /* dec_len */
    mov     a10, a5; l32i a11, sp, 24; movi a12, 32; call8 comp_memcpy
    l32i    a13, sp, 20
    s32i    a13, a7, 32             /* [out_from32 + 32] = contact_slot */
    beqz    a13, 2f
    l8ui    a8, a13, 32; beqz a8, 2f
    mov     a10, a7; addi a11, a13, 32; movi a12, 32; call8 comp_memcpy
    l32i    a2, sp, 28
    retw.n
2:  mov     a10, a7; movi a11, .Lcomp_anon_name; movi a12, 32; call8 comp_write_padded
    l32i    a2, sp, 28
    retw.n

.Lrdp_next:
    l32i    a12, sp, 16; addi a12, a12, 1; s32i a12, sp, 16; j .Lrdp_loop
.Lrdp_fail:
    movi    a2, 0
    retw.n
    .size rx_decrypt_from_peer, .-rx_decrypt_from_peer

/* Build return ACK or PATH packet (a2=rx_sp, a3=extra_type, a4=extra_ptr, a5=extra_len)
 * rx_sp layout: +0 secret32, +32 sender_pub32, +436 out_ack_pkt, +440 from32 (+472 contact_slot),
 *               +496 node, +500 pkt */
    .align 4
    .type rx_build_return_pkt, @function
rx_build_return_pkt:
    entry   sp, 224
    XLEA    a6, a2, 436; l32i a6, a6, 0 /* out_ack_pkt */
    beqz    a6, .Lrbr_done
    XLEA    a7, a2, 500; l32i a7, a7, 0 /* pkt */

    s32i    a6, sp, 176
    s32i    a7, sp, 180
    mov     a10, a6; movi a11, 16; call8 comp_memzero
    l32i    a6, sp, 176
    l32i    a7, sp, 180

    /* Check if incoming was flood from a known contact */
    l8ui    a8, a7, PKT_OFF_HEADER; extui a8, a8, 0, 2
    movi    a9, 1; bltu a9, a8, .Lrbr_no_path
    XLEA    a8, a2, 472; l32i a8, a8, 0 /* contact_slot */
    beqz    a8, .Lrbr_no_path
    l8ui    a9, a7, PKT_OFF_PATH_LEN
    extui   a10, a9, 0, 6           /* hash_count */
    movi    a11, MC_PT_ACK
    bne     a3, a11, 1f
    beqz    a10, .Lrbr_no_path      /* Guard 2: 0-hop ACK -> plain 4B MC_PT_ACK */
1:  extui   a11, a9, 6, 2
    movi    a12, 3; beq a11, a12, .Lrbr_no_path
    addi    a11, a11, 1; mull a11, a11, a10 /* path_bytes */
    add     a12, a11, a5; addi a12, a12, 2
    movi    a13, 158; bltu a13, a12, .Lrbr_no_path

    s8i     a9, sp, 0
    s32i    a11, sp, 184
    addi    a10, sp, 1; addi a11, a7, PKT_OFF_PATH; l32i a12, sp, 184
    call8   comp_memcpy
    l32i    a11, sp, 184
    addi    a8, a11, 1
    add     a9, sp, a8; s8i a3, a9, 0
    addi    a8, a8, 1
    s32i    a8, sp, 188
    add     a10, sp, a8; mov a11, a4; mov a12, a5; call8 comp_memcpy
    l32i    a6, sp, 176
    l32i    a8, sp, 188; add a13, a8, a5
    mov     a10, a2; addi a11, a6, (PKT_OFF_PAYLOAD + 2); mov a12, sp
    call8   mc_encrypt_then_mac
    beqz    a10, .Lrbr_done
    l32i    a6, sp, 176
    addi    a10, a10, 2; s16i a10, a6, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_PATH << 2) | MC_ROUTE_FLOOD); s8i a8, a6, PKT_OFF_HEADER
    l8ui    a8, a2, 32; s8i a8, a6, (PKT_OFF_PAYLOAD + 0)
    XLEA    a9, a2, 496; l32i a9, a9, 0; l8ui a8, a9, NODE_OFF_PUB_KEY
    s8i     a8, a6, (PKT_OFF_PAYLOAD + 1)
    retw.n

.Lrbr_no_path:
    movi    a8, MC_PT_ACK; bne a3, a8, .Lrbr_resp
    movi    a8, ((MC_PT_ACK << 2) | MC_ROUTE_FLOOD); s8i a8, a6, PKT_OFF_HEADER
    s16i    a5, a6, PKT_OFF_PAYLOAD_LEN
    addi    a10, a6, PKT_OFF_PAYLOAD; mov a11, a4; mov a12, a5; call8 comp_memcpy
    retw.n

.Lrbr_resp:
    XLEA    a8, a2, 472; l32i a8, a8, 0 /* slot_or_0 */
    movi    a9, ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)
    beqz    a8, 2f
    l8ui    a10, a8, 66; movi a11, OUT_PATH_UNKNOWN; beq a10, a11, 2f
    extui   a11, a10, 6, 2; movi a12, 3; beq a11, a12, 2f
    addi    a11, a11, 1; extui a12, a10, 0, 6; mull a11, a11, a12
    movi    a12, 65; bgeu a11, a12, 2f
    movi    a9, ((MC_PT_RESPONSE << 2) | MC_ROUTE_DIRECT)
    s8i     a10, a6, PKT_OFF_PATH_LEN
    s32i    a9, sp, 184
    addi    a10, a6, PKT_OFF_PATH; addi a11, a8, 67; mov a12, a11
    /* Wait: a11 was overwritten! Compute path_bytes cleanly: */
    l8ui    a10, a8, 66; extui a12, a10, 6, 2; addi a12, a12, 1; extui a13, a10, 0, 6; mull a12, a12, a13
    addi    a10, a6, PKT_OFF_PATH; addi a11, a8, 67; call8 comp_memcpy
    l32i    a6, sp, 176; l32i a9, sp, 184
2:  s8i     a9, a6, PKT_OFF_HEADER
    mov     a10, a2; addi a11, a6, (PKT_OFF_PAYLOAD + 2); mov a12, a4; mov a13, a5
    call8   mc_encrypt_then_mac
    beqz    a10, .Lrbr_done
    l32i    a6, sp, 176
    addi    a10, a10, 2; s16i a10, a6, PKT_OFF_PAYLOAD_LEN
    l8ui    a8, a2, 32; s8i a8, a6, (PKT_OFF_PAYLOAD + 0)
    XLEA    a9, a2, 496; l32i a9, a9, 0; l8ui a8, a9, NODE_OFF_PUB_KEY
    s8i     a8, a6, (PKT_OFF_PAYLOAD + 1)
.Lrbr_done:
    retw.n
    .size rx_build_return_pkt, .-rx_build_return_pkt

/* Record active login connection for sender_pub32 at [a2 + 32] */
    .align 4
    .type rx_record_conn, @function
rx_record_conn:
    entry   sp, 32
    movi    a3, g_comp_conns; movi a4, 0
1:  movi    a5, COMP_CONN_SLOTS; bgeu a4, a5, 2f
    l8ui    a5, a3, 0; beqz a5, 3f
    addi    a10, a3, 2; addi a11, a2, 32; movi a12, 6; call8 comp_memeq
    bnez    a10, 3f
    addi    a3, a3, COMP_CONN_STRIDE; addi a4, a4, 1; j 1b
2:  movi    a3, g_comp_conns
3:  movi    a5, 1; s8i a5, a3, 0
    addi    a10, a3, 2; addi a11, a2, 32; movi a12, 6; call8 comp_memcpy
    retw.n
    .size rx_record_conn, .-rx_record_conn

/* ============================================================================
 * u32 mc_companion_rx_packet(NodeState *node, const Packet *pkt,
 *                            u8 *out_push_frame, Packet *out_ack_pkt)
 *   a2=node, a3=pkt, a4=out_push_frame, a5=out_ack_pkt -> push frame len (or 0)
 *   Stack frame: 688B (locals in sp+0..616; sp+656..687 reserved for window spill)
 *     sp+0..31    secret32
 *     sp+32..63   sender_pub32
 *     sp+64..247  plain_buf (184B)
 *     sp+248..431 frame_buf (184B)
 *     sp+432      out_push_frame
 *     sp+436      out_ack_pkt
 *     sp+440..471 from32
 *     sp+472      contact_slot
 *     sp+476      ts_u32
 *     sp+480      txt_type
 *     sp+484      ext_attempt
 *     sp+488..595 sha256_ctx (108B)
 *     sp+596      node
 *     sp+600      pkt
 *     sp+604..624 scratch
 *   Note: also store node at sp+496? Wait: sha256_ctx is at sp+504..611 so
 *         sp+496=node and sp+500=pkt stay intact for rx_build_return_pkt!
 * ============================================================================ */
    .align 4
    .global mc_companion_rx_packet
    .type mc_companion_rx_packet, @function
mc_companion_rx_packet:
    entry   sp, 688
    beqz    a2, .Lrx_none
    beqz    a3, .Lrx_none
    XLEA    a8, sp, 432
    s32i    a4, a8, 0               /* [432] = out_push_frame */
    s32i    a5, a8, 4               /* [436] = out_ack_pkt */
    s32i    a2, a8, 64              /* [496] = node */
    s32i    a3, a8, 68              /* [500] = pkt */
    beqz    a5, 1f
    movi    a9, 0; s16i a9, a5, PKT_OFF_PAYLOAD_LEN
1:
    call8   mc_companion_init_channels

    l8ui    a8, a3, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    movi    a9, MC_PT_GRP_DATA;   beq a8, a9, .Lrx_grp_data
    movi    a9, MC_PT_GRP_TXT;    beq a8, a9, .Lrx_grp_txt
    movi    a9, MC_PT_TXT_MSG;    beq a8, a9, .Lrx_txt_msg
    movi    a9, MC_PT_ADVERT;     beq a8, a9, .Lrx_advert
    movi    a9, MC_PT_ACK;        beq a8, a9, .Lrx_ack
    movi    a9, MC_PT_REQ;        beq a8, a9, .Lrx_req
    movi    a9, MC_PT_RESPONSE;   beq a8, a9, .Lrx_response
    movi    a9, MC_PT_PATH;       beq a8, a9, .Lrx_path
    movi    a9, MC_PT_TRACE;      beq a8, a9, .Lrx_trace
    movi    a9, MC_PT_CONTROL;    beq a8, a9, .Lrx_control
    movi    a9, MC_PT_RAW_CUSTOM; beq a8, a9, .Lrx_raw_custom
    j       .Lrx_none

/* --- GRP_DATA (0x06) -> RESP_CODE_CHANNEL_DATA_RECV (27) --- */
.Lrx_grp_data:
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 4; bltu a5, a8, .Lrx_none
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a5, .Lrx_none
    l8ui    a6, a3, PKT_OFF_PAYLOAD /* chan_hash */
    movi    a7, 0
.Lrx_gd_ch:
    movi    a8, COMP_MAX_CHANNELS; bgeu a7, a8, .Lrx_none
    movi    a8, COMP_CHAN_STRIDE; mull a8, a7, a8
    movi    a9, g_comp_channels; add a8, a9, a8
    l8ui    a9, a8, 0; beqz a9, .Lrx_gd_nxt
    l8ui    a9, a8, 1; bne a9, a6, .Lrx_gd_nxt
    addi    a10, a8, 36; addi a11, sp, 64; addi a12, a3, (PKT_OFF_PAYLOAD + 1); addi a13, a5, -1
    call8   mc_mac_then_decrypt
    movi    a8, 3
    bge     a10, a8, .Lrx_gd_dec
.Lrx_gd_nxt:
    addi    a7, a7, 1; j .Lrx_gd_ch
.Lrx_gd_dec:
    /* a10 = dec_len, a7 = chan_idx */
    addi    a6, sp, 64
    l8ui    a8, a6, 2               /* data_len */
    addi    a9, a8, 3; bltu a10, a9, .Lrx_none
    movi    a9, MAX_CHANNEL_DATA_LENGTH; bltu a9, a8, .Lrx_none

    XLEA    a5, sp, 248
    movi    a9, RESP_CODE_CHANNEL_DATA_RECV; s8i a9, a5, 0
    l8ui    a9, a3, PKT_OFF_SNR;  s8i a9, a5, 1
    movi    a9, 0;                s8i a9, a5, 2
                                  s8i a9, a5, 3
    s8i     a7, a5, 4
    l8ui    a9, a3, PKT_OFF_HEADER; extui a9, a9, 0, 2
    movi    a10, 1; movi a11, OUT_PATH_UNKNOWN; bltu a10, a9, 1f; l8ui a11, a3, PKT_OFF_PATH_LEN
1:  s8i     a11, a5, 5
    l8ui    a9, a6, 0; s8i a9, a5, 6
    l8ui    a9, a6, 1; s8i a9, a5, 7
    s8i     a8, a5, 8
    XLEA    a9, sp, 604; s32i a8, a9, 0
    addi    a10, a5, 9; addi a11, a6, 3; mov a12, a8; call8 comp_memcpy
    XLEA    a9, sp, 604; l32i a8, a9, 0
    mov     a10, a5; addi a11, a8, 9; call8 mc_companion_push_msg
    j       .Lrx_emit_msg_waiting

/* --- GRP_TXT (0x05) -> RESP_CODE_CHANNEL_MSG_V3 (17) / V1 (8) --- */
.Lrx_grp_txt:
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 4; bltu a5, a8, .Lrx_none
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a5, .Lrx_none
    l8ui    a6, a3, PKT_OFF_PAYLOAD
    movi    a7, 0
.Lrx_gt_ch:
    movi    a8, COMP_MAX_CHANNELS; bgeu a7, a8, .Lrx_none
    movi    a8, COMP_CHAN_STRIDE; mull a8, a7, a8
    movi    a9, g_comp_channels; add a8, a9, a8
    l8ui    a9, a8, 0; beqz a9, .Lrx_gt_nxt
    l8ui    a9, a8, 1; bne a9, a6, .Lrx_gt_nxt
    addi    a10, a8, 36; addi a11, sp, 64; addi a12, a3, (PKT_OFF_PAYLOAD + 1); addi a13, a5, -1
    call8   mc_mac_then_decrypt
    movi    a8, 5
    bge     a10, a8, .Lrx_gt_dec
.Lrx_gt_nxt:
    addi    a7, a7, 1; j .Lrx_gt_ch
.Lrx_gt_dec:
    mov     a5, a10                 /* dec_len */
    addi    a6, sp, 64
    l8ui    a8, a6, 4; srli a8, a8, 2
    movi    a9, 1; bltu a9, a8, .Lrx_none
    XLEA    a9, sp, 480; s32i a8, a9, 0

    XLEA    a4, sp, 248             /* frame_buf */
    movi    a9, g_comp_app_ver; l32i a9, a9, 0
    movi    a10, 3; bltu a9, a10, 1f
    movi    a9, RESP_CODE_CHANNEL_MSG_V3; s8i a9, a4, 0
    l8ui    a9, a3, PKT_OFF_SNR; s8i a9, a4, 1
    movi    a9, 0; s8i a9, a4, 2; s8i a9, a4, 3
    movi    a9, 4; j 2f
1:  movi    a9, RESP_CODE_CHANNEL_MSG_RX; s8i a9, a4, 0; movi a9, 1
2:  add     a10, a4, a9; s8i a7, a10, 0
    l8ui    a11, a3, PKT_OFF_HEADER; extui a11, a11, 0, 2
    movi    a12, 1; movi a13, OUT_PATH_UNKNOWN; bltu a12, a11, 3f; l8ui a13, a3, PKT_OFF_PATH_LEN
3:  s8i     a13, a10, 1
    s8i     a8, a10, 2
    addi    a9, a9, 3
    XLEA    a11, sp, 604; s32i a9, a11, 0
    add     a10, a4, a9; mov a11, a6; movi a12, 4; call8 comp_memcpy
    XLEA    a11, sp, 604; l32i a9, a11, 0; addi a9, a9, 4

    movi    a10, 5
4:  bgeu    a10, a5, 5f
    movi    a11, COMP_MAX_FRAME_SIZE; bgeu a9, a11, 5f
    add     a11, a6, a10; l8ui a11, a11, 0; beqz a11, 5f
    add     a12, a4, a9; s8i a11, a12, 0
    addi    a9, a9, 1; addi a10, a10, 1; j 4b
5:  addi    a7, a10, -5             /* msg_len */
    XLEA    a11, sp, 604; s32i a7, a11, 0
    mov     a10, a4; mov a11, a9; call8 mc_companion_push_msg

    XLEA    a11, sp, 480; l32i a8, a11, 0
    bnez    a8, .Lrx_emit_msg_waiting
    /* chan_idx was saved in a4[4] (or recompute slot from a4[4]): V3 has chan_idx at a4[4], V1 at a4[1] */
    movi    a9, g_comp_app_ver; l32i a9, a9, 0
    movi    a10, 3; movi a11, 4; bgeu a9, a10, 6f; movi a11, 1
6:  add     a11, a4, a11; l8ui a11, a11, 0  /* chan_idx */
    movi    a12, COMP_CHAN_STRIDE; mull a11, a11, a12
    movi    a12, g_comp_channels; add a11, a12, a11; addi a11, a11, 4 /* chan->name */
    XLEA    a13, sp, 604; l32i a7, a13, 0   /* msg_len */
    l32i    a10, a2, NODE_OFF_RTC_SEC
    bnez    a10, 8f; mov a10, a6; s32i a11, a13, 4; call8 comp_read_u32_le; XLEA a13, sp, 604; l32i a11, a13, 4; l32i a7, a13, 0
8:  addi    a12, a6, 5; mov a13, a7
    call8   mc_companion_record_ui_msg
    j       .Lrx_emit_msg_waiting

/* --- TXT_MSG (0x02): PLAIN, CLI_DATA(reactions!), SIGNED, CLI_CMD, PEER_DATA(0x38) --- */
.Lrx_txt_msg:
    mov     a10, a2; mov a11, a3; mov a12, sp; addi a13, sp, 32; addi a14, sp, 64; XLEA a15, sp, 440
    call8   rx_decrypt_from_peer
    movi    a8, 5; blt a10, a8, .Lrx_none
    mov     a5, a10                 /* dec_len */
    addi    a10, sp, 64; call8 comp_read_u32_le
    XLEA    a9, sp, 476; s32i a10, a9, 0    /* [476] = ts */
    l8ui    a8, sp, 68; srli a8, a8, 2
    s32i    a8, a9, 4                       /* [480] = txt_type */

    beqz    a8, .Lrx_dm_txt
    movi    a9, MC_TXT_TYPE_CLI_DATA;     beq a8, a9, .Lrx_dm_txt
    movi    a9, MC_TXT_TYPE_SIGNED_PLAIN; beq a8, a9, .Lrx_dm_sig
    movi    a9, MC_TXT_TYPE_CLI_COMMAND;  beq a8, a9, .Lrx_dm_txt
    movi    a9, MC_TXT_TYPE_PEER_DATA;    beq a8, a9, .Lrx_dm_pd
    j       .Lrx_none

.Lrx_dm_pd:
    movi    a8, 8; blt a5, a8, .Lrx_none
    l8ui    a8, sp, 69; l8ui a9, sp, 70; slli a9, a9, 8; or a6, a8, a9 /* app_id */
    beqz    a6, .Lrx_none
    l8ui    a7, sp, 71              /* pay_len */
    movi    a8, MCRS_MAX_PEER_DATA_LEN; bltu a8, a7, .Lrx_none
    addi    a8, a7, 8; bltu a5, a8, .Lrx_none
    movi    a9, 0; bgeu a8, a5, 1f; addi a10, sp, 64; add a10, a10, a8; l8ui a9, a10, 0
1:  XLEA    a10, sp, 484; s8i a9, a10, 0

    XLEA    a8, sp, 472; l32i a8, a8, 0
    beqz    a8, 2f
    l32i    a11, a2, NODE_OFF_RTC_SEC; XLEA a10, a8, 135; call8 comp_write_u32_le
2:  XLEA    a8, sp, 488
    movi    a9, 0
    s32i    a9, a8, 0               /* [488] = is_dup = 0 */
    movi    a8, g_comp_fg_en; l8ui a8, a8, 0; beqz a8, .Lrx_pd_q
    movi    a8, mc_flood_guard_check; beqz a8, .Lrx_pd_q
    movi    a10, g_comp_fg_state
    movi    a11, 0                  /* op = 0 (PEER_DATA dedup) */
    addi    a12, sp, 32
    XLEA    a9, sp, 476; l32i a13, a9, 0
    addi    a14, sp, 72
    slli    a15, a6, 16; or a15, a15, a7
    callx8  a8
    beqz    a10, .Lrx_pd_q
    XLEA    a8, sp, 488
    movi    a9, 1
    s32i    a9, a8, 0               /* [488] = is_dup = 1 */
    j       .Lrx_pd_ack

.Lrx_pd_q:
    XLEA    a4, sp, 248
    movi    a8, MCRS_OPCODE;            s8i a8, a4, 0
    movi    a8, MCRS_SUB_SYNC_PEER_DATA; s8i a8, a4, 1
    l8ui    a8, a3, PKT_OFF_SNR;        s8i a8, a4, 2
    addi    a10, a4, 3; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    l8ui    a8, a3, PKT_OFF_HEADER; extui a8, a8, 0, 2
    movi    a9, 1; movi a10, OUT_PATH_UNKNOWN; bltu a9, a8, 3f; l8ui a10, a3, PKT_OFF_PATH_LEN
3:  s8i     a10, a4, 9
    addi    a10, a4, 10; addi a11, sp, 64; movi a12, 4; call8 comp_memcpy
    addi    a10, a4, 14; addi a11, sp, 69; addi a12, a7, 3; call8 comp_memcpy
    movi    a8, mc_mcrs_push_peer_data; bnez a8, 4f
    movi    a8, mc_mcrs_queue_peer_data; beqz a8, .Lrx_pd_ack
4:  mov     a10, a4; addi a11, a7, 17; callx8 a8

.Lrx_pd_ack:
    XLEA    a10, sp, 504; call8 mc_sha256_init
    XLEA    a10, sp, 504; addi a11, sp, 64; addi a12, a7, 8; call8 mc_sha256_update
    XLEA    a10, sp, 504; XLEA a11, sp, 484; movi a12, 1; call8 mc_sha256_update
    XLEA    a10, sp, 504; addi a11, sp, 32; movi a12, 32; call8 mc_sha256_update
    XLEA    a10, sp, 504; XLEA a11, sp, 248; call8 mc_sha256_final
    /* Build 6-byte auto-ACK: [ack4, ext_attempt, rand1] */
    XLEA    a11, sp, 248
    l8ui    a9, a11, 4
    l32i    a10, a2, NODE_OFF_UPTIME_MS
    xor     a9, a9, a10
    l32i    a10, a2, NODE_OFF_RX_COUNT
    xor     a9, a9, a10
    XLEA    a10, sp, 484
    l8ui    a8, a10, 0
    s8i     a8, a11, 4
    s8i     a9, a11, 5
    mov     a10, sp; movi a11, MC_PT_ACK; XLEA a12, sp, 248; movi a13, 6
    call8   rx_build_return_pkt

    /* Do NOT emit PUSH_MCRS on FloodGuard duplicate */
    XLEA    a8, sp, 488
    l32i    a8, a8, 0
    bnez    a8, .Lrx_none

    XLEA    a8, sp, 432; l32i a8, a8, 0; beqz a8, .Lrx_none
    movi    a9, COMP_FRAME_OUT;             s8i a9, a8, 0
    movi    a9, 2;                          s8i a9, a8, 1
    movi    a9, 0;                          s8i a9, a8, 2
    movi    a9, MCRS_PUSH_OPCODE;           s8i a9, a8, 3
    movi    a9, MCRS_SUB_PEER_DATA_WAITING; s8i a9, a8, 4
    movi    a2, 5
    retw.n

.Lrx_dm_sig:
    movi    a8, 9; blt a5, a8, .Lrx_none
    movi    a6, 9; j .Lrx_dm_fmt
.Lrx_dm_txt:
    movi    a6, 5
.Lrx_dm_fmt:
    XLEA    a4, sp, 248
    movi    a8, g_comp_app_ver; l32i a8, a8, 0
    movi    a9, 3; bltu a8, a9, 1f
    movi    a8, RESP_CODE_CONTACT_MSG_V3; s8i a8, a4, 0
    l8ui    a8, a3, PKT_OFF_SNR;          s8i a8, a4, 1
    movi    a8, 0; s8i a8, a4, 2; s8i a8, a4, 3; movi a7, 4; j 2f
1:  movi    a8, RESP_CODE_CONTACT_MSG_RX; s8i a8, a4, 0; movi a7, 1
2:  add     a10, a4, a7; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    addi    a7, a7, 6
    l8ui    a8, a3, PKT_OFF_HEADER; extui a8, a8, 0, 2
    movi    a9, 1; movi a10, OUT_PATH_UNKNOWN; bltu a9, a8, 3f; l8ui a10, a3, PKT_OFF_PATH_LEN
3:  add     a8, a4, a7; s8i a10, a8, 0
    XLEA    a9, sp, 480; l32i a9, a9, 0; s8i a9, a8, 1
    addi    a7, a7, 2
    add     a10, a4, a7; addi a11, sp, 64; movi a12, 4; call8 comp_memcpy
    addi    a7, a7, 4
    movi    a8, 9; bne a6, a8, 4f
    add     a10, a4, a7; addi a11, sp, 69; movi a12, 4; call8 comp_memcpy
    addi    a7, a7, 4
4:  mov     a8, a6
5:  bgeu    a8, a5, 6f
    movi    a9, COMP_MAX_FRAME_SIZE; bgeu a7, a9, 6f
    addi    a9, sp, 64; add a9, a9, a8; l8ui a9, a9, 0; beqz a9, 6f
    add     a10, a4, a7; s8i a9, a10, 0
    addi    a7, a7, 1; addi a8, a8, 1; j 5b
6:  XLEA    a9, sp, 604; s32i a8, a9, 0     /* text_end */
    mov     a10, a4; mov a11, a7; call8 mc_companion_push_msg

    /* CLI_DATA(1) reactions & CLI_COMMAND(3): NO auto-ACK and NO UI msg ring! */
    XLEA    a9, sp, 480; l32i a8, a9, 0
    beqz    a8, .Lrx_dm_ui
    movi    a9, MC_TXT_TYPE_SIGNED_PLAIN; beq a8, a9, .Lrx_dm_ui
    j       .Lrx_emit_msg_waiting

.Lrx_dm_ui:
    XLEA    a9, sp, 472; l32i a8, a9, 0
    beqz    a8, 1f
    XLEA    a10, a8, 135; l32i a11, a2, NODE_OFF_RTC_SEC; call8 comp_write_u32_le
1:  l32i    a10, a2, NODE_OFF_RTC_SEC
    bnez    a10, 2f; XLEA a9, sp, 476; l32i a10, a9, 0
2:  XLEA    a11, sp, 440
    addi    a12, sp, 64; add a12, a12, a6
    XLEA    a9, sp, 604; l32i a8, a9, 0
    sub     a13, a8, a6
    call8   mc_companion_record_ui_msg

    XLEA    a10, sp, 504; call8 mc_sha256_init
    XLEA    a9, sp, 604; l32i a12, a9, 0
    XLEA    a10, sp, 504; addi a11, sp, 64; call8 mc_sha256_update
    XLEA    a9, sp, 480; l32i a8, a9, 0
    movi    a9, MC_TXT_TYPE_SIGNED_PLAIN
    addi    a11, sp, 32; bne a8, a9, 3f; addi a11, a2, NODE_OFF_PUB_KEY
3:  XLEA    a10, sp, 504; movi a12, 32; call8 mc_sha256_update
    XLEA    a10, sp, 504; XLEA a11, sp, 248; call8 mc_sha256_final
    mov     a10, sp; movi a11, MC_PT_ACK; XLEA a12, sp, 248; movi a13, 4
    call8   rx_build_return_pkt
    j       .Lrx_emit_msg_waiting

/* --- ADVERT (0x04) --- */
.Lrx_advert:
    mov     a10, a3; call8 mc_advert_verify_packet
    beqz    a10, .Lrx_none
    mov     a10, a2; mov a11, a3; movi a12, 0; call8 mc_companion_upsert_advert
    mov     a5, a10
    XLEA    a8, sp, 432; l32i a6, a8, 0
    beqz    a6, .Lrx_none
    beqz    a5, .Lrx_adv_full
    movi    a8, 3; beq a5, a8, .Lrx_adv_new
    movi    a8, COMP_FRAME_OUT;   s8i a8, a6, 0
    movi    a8, 33;               s8i a8, a6, 1
    movi    a8, 0;                s8i a8, a6, 2
    movi    a8, PUSH_CODE_ADVERT; s8i a8, a6, 3
    addi    a10, a6, 4; addi a11, a3, PKT_OFF_PAYLOAD; movi a12, 32; call8 comp_memcpy
    movi    a2, 36; retw.n
.Lrx_adv_full:
    movi    a8, COMP_FRAME_OUT;          s8i a8, a6, 0
    movi    a8, 1;                       s8i a8, a6, 1
    movi    a8, 0;                       s8i a8, a6, 2
    movi    a8, PUSH_CODE_CONTACTS_FULL; s8i a8, a6, 3
    movi    a2, 4; retw.n
.Lrx_adv_new:
    movi    a10, 0; XLEA a11, sp, 248; movi a12, 148; s32i a10, a11, 0
    addi    a10, sp, 64; movi a11, 152; call8 comp_memzero
    addi    a10, sp, 64; addi a11, a3, PKT_OFF_PAYLOAD; movi a12, 32; call8 comp_memcpy
    movi    a8, OUT_PATH_UNKNOWN; s8i a8, sp, (64 + 66)
    l8ui    a8, a3, PKT_OFF_HEADER; extui a8, a8, 0, 2
    movi    a9, 1; bltu a9, a8, 1f
    l8ui    a8, a3, PKT_OFF_PATH_LEN; s8i a8, sp, (64 + 66)
    XLEA    a10, sp, (64 + 67); addi a11, a3, PKT_OFF_PATH; movi a12, 64; call8 comp_memcpy
1:  movi    a8, COMP_FRAME_OUT;       s8i a8, a6, 0
    movi    a8, 148;                  s8i a8, a6, 1
    movi    a8, 0;                    s8i a8, a6, 2
    movi    a8, PUSH_CODE_NEW_ADVERT; s8i a8, a6, 3
    addi    a10, sp, 64; addi a11, a6, 4; call8 comp_pack_contact147
    movi    a2, 151; retw.n

/* --- ACK (0x03) --- */
.Lrx_ack:
    l16ui   a8, a3, PKT_OFF_PAYLOAD_LEN
    movi    a9, 4; bltu a8, a9, .Lrx_none
    addi    a10, a3, PKT_OFF_PAYLOAD; call8 comp_read_u32_le
    mov     a5, a10
.Lrx_ack_val:
    movi    a8, mc_ack_table_match; beqz a8, .Lrx_none
    movi    a10, 0
    mov     a11, a5
    XLEA    a12, sp, 476            /* out_sent_ms */
    addi    a13, sp, 32             /* out_pfx6 */
    callx8  a8
    beqz    a10, .Lrx_none

    movi    a8, mc_flood_guard_check; beqz a8, 1f
    movi    a10, g_comp_fg_state; movi a11, 2; addi a12, sp, 32
    l32i    a13, a2, NODE_OFF_UPTIME_MS; movi a14, 0; movi a15, 0
    callx8  a8
1:  XLEA    a8, sp, 432; l32i a6, a8, 0; beqz a6, .Lrx_none
    movi    a8, COMP_FRAME_OUT;           s8i a8, a6, 0
    movi    a8, 9;                        s8i a8, a6, 1
    movi    a8, 0;                        s8i a8, a6, 2
    movi    a8, PUSH_CODE_SEND_CONFIRMED; s8i a8, a6, 3
    addi    a10, a6, 4; mov a11, a5; call8 comp_write_u32_le
    l32i    a11, a2, NODE_OFF_UPTIME_MS; XLEA a8, sp, 476; l32i a8, a8, 0; sub a11, a11, a8
    addi    a10, a6, 8; call8 comp_write_u32_le
    movi    a2, 12; retw.n

/* --- REQ (0x00) --- */
.Lrx_req:
    mov     a10, a2; mov a11, a3; mov a12, sp; addi a13, sp, 32; addi a14, sp, 64; XLEA a15, sp, 440
    call8   rx_decrypt_from_peer
    movi    a8, 5; blt a10, a8, .Lrx_none
    mov     a6, a10                 /* dec_len */
    XLEA    a10, sp, 248; movi a11, 64; call8 comp_memzero
    XLEA    a5, sp, 248
    addi    a10, a5, 0; addi a11, sp, 64; movi a12, 4; call8 comp_memcpy
    l8ui    a8, sp, 68
    movi    a9, REQ_TYPE_GET_STATUS;    beq a8, a9, .Lrx_req_st
    movi    a9, REQ_TYPE_GET_TELEMETRY; beq a8, a9, .Lrx_req_tl
    movi    a9, REQ_TYPE_KEEP_ALIVE;    beq a8, a9, .Lrx_req_ka
    movi    a9, MCRS_OPCODE;            beq a8, a9, .Lrx_req_mcrs
    j       .Lrx_none
.Lrx_req_mcrs:
    /* Companion LoRa REQ_TYPE_MCRS: SUB_INFO (0x00) only, NO leading 0x70! */
    movi    a8, 6
    bltu    a6, a8, .Lrx_none
    l8ui    a8, sp, 69
    bnez    a8, .Lrx_none
    movi    a8, mc_mcrs_handle_cmd
    beqz    a8, .Lrx_none
    mov     a10, a2
    addi    a11, sp, 68
    addi    a12, a6, -4
    addi    a13, a5, 4
    movi    a14, 120
    callx8  a8
    movi    a8, 2
    bltu    a10, a8, .Lrx_none
    l8ui    a8, a5, 4
    movi    a9, MCRS_OPCODE
    bne     a8, a9, .Lrx_none
    /* Strip leading 0x70: shift a5[5..4+n-1] -> a5[4..4+n-2] */
    addi    a11, a10, -1
    movi    a12, 0
1:  bgeu    a12, a11, 2f
    add     a8, a5, a12
    l8ui    a9, a8, 5
    s8i     a9, a8, 4
    addi    a12, a12, 1
    j       1b
2:  addi    a13, a11, 4
    j       .Lrx_req_send
.Lrx_req_st:
    l16ui   a8, a2, NODE_OFF_BATT_MV; s8i a8, a5, 4; extui a9, a8, 8, 8; s8i a9, a5, 5
    addi    a10, a5, 12; l32i a11, a2, NODE_OFF_RX_COUNT; call8 comp_write_u32_le
    addi    a10, a5, 16; l32i a11, a2, NODE_OFF_TX_COUNT; call8 comp_write_u32_le
    movi    a13, 56; j .Lrx_req_send
.Lrx_req_tl:
    .weak hal_sensors_poll_lpp
    movi    a8, 1; s8i a8, a5, 4; movi a8, LPP_VOLTAGE; s8i a8, a5, 5
    l16ui   a10, a2, NODE_OFF_BATT_MV; addi a10, a10, 5; movi a11, 10; call8 xt_udiv32
    extui   a8, a10, 8, 8; s8i a8, a5, 6; s8i a10, a5, 7
    movi    a13, 8
    movi    a8, NODE_OFF_TEMP_VALID
    add     a8, a2, a8
    l8ui    a8, a8, 0
    beqz    a8, 1f
    movi    a8, 1; s8i a8, a5, 8; movi a8, LPP_TEMPERATURE; s8i a8, a5, 9
    movi    a8, NODE_OFF_TEMP_DC
    add     a8, a2, a8
    l16ui   a10, a8, 0
    extui   a8, a10, 8, 8; s8i a8, a5, 10; s8i a10, a5, 11
    movi    a13, 12
1:  movi    a8, hal_sensors_poll_lpp
    beqz    a8, .Lrx_req_send
    addi    a10, a5, 4
    movi    a11, 140
    addi    a12, a13, -4
    callx8  a8
    addi    a13, a10, 4
    j       .Lrx_req_send
.Lrx_req_ka:
    movi    a13, 4
.Lrx_req_send:
    mov     a10, sp; movi a11, MC_PT_RESPONSE; mov a12, a5
    call8   rx_build_return_pkt
    j       .Lrx_none

/* --- RESPONSE (0x01) --- */
.Lrx_response:
    mov     a10, a2; mov a11, a3
    call8   mc_companion_ota_check_rx
    bnez    a10, .Lrx_none
    mov     a10, a2; mov a11, a3; mov a12, sp; addi a13, sp, 32; addi a14, sp, 64; XLEA a15, sp, 440
    call8   rx_decrypt_from_peer
    movi    a8, 4; blt a10, a8, .Lrx_none
    mov     a5, a10                 /* resp_len */
    addi    a6, sp, 64              /* resp_ptr */
.Lrx_rsp_body:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    mov     a10, a6; call8 comp_read_u32_le
    mov     a7, a10                 /* tag */

    movi    a8, g_comp_pending_login_ok; l32i a9, a8, 0; beqz a9, .Lrx_rsp_st
    s32i    a8, sp, 608
    movi    a10, g_comp_pending_login; addi a11, sp, 32; movi a12, 6; call8 comp_memeq
    beqz    a10, .Lrx_rsp_st
    l32i    a8, sp, 608; movi a9, 0; s32i a9, a8, 0
    movi    a8, 6; bltu a5, a8, 1f
    l8ui    a8, a6, 4; movi a9, 'O'; bne a8, a9, 1f
    l8ui    a8, a6, 5; movi a9, 'K'; bne a8, a9, 1f
    mov     a10, sp; call8 rx_record_conn
    movi    a8, COMP_FRAME_OUT;          s8i a8, a4, 0
    movi    a8, 8;                       s8i a8, a4, 1
    movi    a8, 0;                       s8i a8, a4, 2
    movi    a8, PUSH_CODE_LOGIN_SUCCESS; s8i a8, a4, 3
    s8i     a8, a4, 4; movi a8, 0; s8i a8, a4, 4
    addi    a10, a4, 5; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    movi    a2, 11; retw.n
1:  movi    a8, 5; bltu a5, a8, .Lrx_rsp_lfail
    l8ui    a8, a6, 4; bnez a8, .Lrx_rsp_lfail
    mov     a10, sp; call8 rx_record_conn
    movi    a8, COMP_FRAME_OUT;          s8i a8, a4, 0
    movi    a8, 14;                      s8i a8, a4, 1
    movi    a8, 0;                       s8i a8, a4, 2
    movi    a8, PUSH_CODE_LOGIN_SUCCESS; s8i a8, a4, 3
    movi    a8, 0; movi a9, 7; bltu a5, a9, 11f; l8ui a8, a6, 6
11: s8i     a8, a4, 4
    addi    a10, a4, 5; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    addi    a10, a4, 11; mov a11, a7; call8 comp_write_u32_le
    movi    a8, 0; movi a9, 8;  bltu a5, a9, 12f; l8ui a8, a6, 7
12: s8i     a8, a4, 15
    movi    a8, 0; movi a9, 13; bltu a5, a9, 13f; l8ui a8, a6, 12
13: s8i     a8, a4, 16
    movi    a2, 17; retw.n
.Lrx_rsp_lfail:
    movi    a8, COMP_FRAME_OUT;       s8i a8, a4, 0
    movi    a8, 8;                    s8i a8, a4, 1
    movi    a8, 0;                    s8i a8, a4, 2
    movi    a8, PUSH_CODE_LOGIN_FAIL; s8i a8, a4, 3
    s8i     a8, a4, 4; movi a8, 0; s8i a8, a4, 4
    addi    a10, a4, 5; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    movi    a2, 11; retw.n

.Lrx_rsp_st:
    movi    a8, 5; bltu a5, a8, .Lrx_rsp_bin
    movi    a8, g_comp_pending_status; l32i a9, a8, 0
    beqz    a9, .Lrx_rsp_tl
    /* Match sender tag at a7 (or at a6+4) */
    beq     a9, a7, 1f
    addi    a10, a6, 4; call8 comp_read_u32_le
    movi    a8, g_comp_pending_status; l32i a9, a8, 0
    bne     a9, a10, .Lrx_rsp_tl
1:  movi    a9, 0; s32i a9, a8, 0
    movi    a9, PUSH_CODE_STATUS_RESPONSE; j .Lrx_rsp_pfx6
.Lrx_rsp_tl:
    movi    a8, g_comp_pending_telem; l32i a9, a8, 0
    beqz    a9, .Lrx_rsp_rq; bne a9, a7, .Lrx_rsp_rq
    movi    a9, 0; s32i a9, a8, 0
    movi    a9, PUSH_CODE_TELEMETRY_RESPONSE
.Lrx_rsp_pfx6:
    addi    a8, a5, -4
    movi    a10, 168; bgeu a10, a8, 1f; mov a8, a10
1:  addi    a10, a8, 8
    movi    a11, COMP_FRAME_OUT; s8i a11, a4, 0
    s8i     a10, a4, 1; movi a11, 0; s8i a11, a4, 2; s8i a9, a4, 3; s8i a11, a4, 4
    XLEA    a9, sp, 604; s32i a8, a9, 0
    addi    a10, a4, 5; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    XLEA    a9, sp, 604; l32i a12, a9, 0
    addi    a10, a4, 11; addi a11, a6, 4; call8 comp_memcpy
    XLEA    a9, sp, 604; l32i a8, a9, 0; addi a2, a8, 11
    retw.n
.Lrx_rsp_rq:
    movi    a8, g_comp_pending_req; l32i a9, a8, 0; bne a9, a7, .Lrx_rsp_bin
    movi    a9, 0; s32i a9, a8, 0
.Lrx_rsp_bin:
    movi    a8, 174; bgeu a8, a5, 1f; mov a5, a8
1:  addi    a8, a5, 2
    movi    a9, COMP_FRAME_OUT;            s8i a9, a4, 0
    s8i     a8, a4, 1; movi a9, 0;         s8i a9, a4, 2
    movi    a9, PUSH_CODE_BINARY_RESPONSE; s8i a9, a4, 3
    s8i     a9, a4, 4; movi a9, 0;         s8i a9, a4, 4
    addi    a10, a4, 5; mov a11, a6; mov a12, a5; call8 comp_memcpy
    addi    a2, a5, 5; retw.n

/* --- PATH (0x08) --- */
.Lrx_path:
    mov     a10, a2; mov a11, a3; mov a12, sp; addi a13, sp, 32; addi a14, sp, 64; XLEA a15, sp, 440
    call8   rx_decrypt_from_peer
    movi    a8, 2; blt a10, a8, .Lrx_none
    mov     a5, a10                 /* dec_len */
    l8ui    a6, sp, 64              /* ret_plen */
    extui   a8, a6, 6, 2; movi a9, 3; beq a8, a9, .Lrx_none
    addi    a8, a8, 1; extui a9, a6, 0, 6; mull a7, a8, a9 /* path_bytes */
    movi    a8, 64; bltu a8, a7, .Lrx_none
    addi    a8, a7, 2; bltu a5, a8, .Lrx_none

    XLEA    a8, sp, 472; l32i a8, a8, 0
    beqz    a8, 1f
    s8i     a6, a8, 66
    XLEA    a9, sp, 604; s32i a8, a9, 0
    addi    a10, a8, 67; movi a11, 64; call8 comp_memzero
    XLEA    a9, sp, 604; l32i a8, a9, 0
    addi    a10, a8, 67; addi a11, sp, 65; mov a12, a7; call8 comp_memcpy
1:  addi    a8, sp, 65; add a8, a8, a7
    l8ui    a9, a8, 0               /* extra_type */
    addi    a6, a8, 1               /* extra_ptr */
    sub     a5, a5, a7; addi a5, a5, -2 /* extra_len */

    movi    a8, MC_PT_ACK; bne a9, a8, 2f
    movi    a8, 4; bltu a5, a8, .Lrx_path_upd
    mov     a10, a6; call8 comp_read_u32_le
    mov     a5, a10; j .Lrx_ack_val
2:  movi    a8, MC_PT_RESPONSE; bne a9, a8, .Lrx_path_upd
    movi    a8, 4; bltu a5, a8, .Lrx_path_upd
    movi    a8, g_comp_pending_disc; l32i a9, a8, 0; beqz a9, .Lrx_rsp_body
    mov     a10, a6; call8 comp_read_u32_le
    movi    a8, g_comp_pending_disc; l32i a9, a8, 0; bne a9, a10, .Lrx_rsp_body
    movi    a9, 0; s32i a9, a8, 0
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    l8ui    a8, sp, 64              /* ret_plen */
    l8ui    a9, a3, PKT_OFF_PATH_LEN
    extui   a10, a9, 6, 2; movi a11, 3; bne a10, a11, 21f; movi a9, 0; movi a10, 0
21: addi    a10, a10, 1; extui a11, a9, 0, 6; mull a10, a10, a11 /* in_bytes */
    movi    a11, 64; bgeu a11, a10, 22f; mov a10, a11
22: add     a11, a7, a10; addi a11, a11, 10
    movi    a12, COMP_FRAME_OUT;             s8i a12, a4, 0
    s8i     a11, a4, 1; movi a12, 0;         s8i a12, a4, 2
    movi    a12, PUSH_CODE_PATH_DISCOVERY_RESP; s8i a12, a4, 3
    s8i     a12, a4, 4; movi a12, 0;         s8i a12, a4, 4
    XLEA    a12, sp, 604; s32i a8, a12, 0; s32i a9, a12, 4; s32i a10, a12, 8
    addi    a10, a4, 5; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    XLEA    a12, sp, 604; l32i a8, a12, 0
    s8i     a8, a4, 11
    addi    a10, a4, 12; addi a11, sp, 65; mov a12, a7; call8 comp_memcpy
    XLEA    a12, sp, 604; l32i a9, a12, 4; l32i a10, a12, 8
    addi    a8, a7, 12; add a11, a4, a8; s8i a9, a11, 0
    addi    a8, a8, 1
    s32i    a8, a12, 12
    mov     a12, a10; add a10, a4, a8; addi a11, a3, PKT_OFF_PATH; call8 comp_memcpy
    XLEA    a12, sp, 604; l32i a8, a12, 12; l32i a10, a12, 8
    add     a2, a8, a10; retw.n

.Lrx_path_upd:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    movi    a8, COMP_FRAME_OUT;         s8i a8, a4, 0
    movi    a8, 33;                     s8i a8, a4, 1
    movi    a8, 0;                      s8i a8, a4, 2
    movi    a8, PUSH_CODE_PATH_UPDATED; s8i a8, a4, 3
    addi    a10, a4, 4; addi a11, sp, 32; movi a12, 32; call8 comp_memcpy
    movi    a2, 36; retw.n

/* --- TRACE (0x09) -> PUSH_CODE_TRACE_DATA (0x89) --- */
.Lrx_trace:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 9; bltu a5, a8, .Lrx_none
    l8ui    a6, a3, PKT_OFF_PATH_LEN; movi a8, 64; bgeu a8, a6, 1f; mov a6, a8
1:  addi    a7, a5, -9; add a7, a7, a6; movi a8, 120; bgeu a8, a7, 2f; mov a7, a8
2:  addi    a8, a7, 12
    movi    a9, COMP_FRAME_OUT;       s8i a9, a4, 0
    s8i     a8, a4, 1; movi a9, 0;    s8i a9, a4, 2
    movi    a9, PUSH_CODE_TRACE_DATA; s8i a9, a4, 3
    s8i     a9, a4, 4; movi a9, 0;    s8i a9, a4, 4
    s8i     a6, a4, 5
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 8); s8i a8, a4, 6
    addi    a10, a4, 7; addi a11, a3, PKT_OFF_PAYLOAD; movi a12, 8; call8 comp_memcpy
    addi    a10, a4, 15; addi a11, a3, (PKT_OFF_PAYLOAD + 9); sub a12, a7, a6; call8 comp_memcpy
    addi    a8, a7, 15; sub a8, a8, a6
    XLEA    a9, sp, 604; s32i a8, a9, 0
    add     a10, a4, a8; addi a11, a3, PKT_OFF_PATH; mov a12, a6; call8 comp_memcpy
    XLEA    a9, sp, 604; l32i a8, a9, 0; add a8, a8, a6
    l8ui    a9, a3, PKT_OFF_SNR; add a10, a4, a8; s8i a9, a10, 0
    addi    a2, a8, 1; retw.n

/* --- CONTROL (0x0B) -> PUSH_CODE_CONTROL_DATA (0x8E) --- */
.Lrx_control:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN; beqz a5, .Lrx_none
    l8ui    a8, a3, PKT_OFF_PAYLOAD; movi a9, 0x80; bltu a8, a9, .Lrx_none
    movi    a8, 172; bgeu a8, a5, 1f; mov a5, a8
1:  addi    a8, a5, 4
    movi    a9, COMP_FRAME_OUT;         s8i a9, a4, 0
    s8i     a8, a4, 1; movi a9, 0;      s8i a9, a4, 2
    movi    a9, PUSH_CODE_CONTROL_DATA; s8i a9, a4, 3
    l8ui    a9, a3, PKT_OFF_SNR;        s8i a9, a4, 4
    l8ui    a9, a3, PKT_OFF_RSSI; neg a9, a9; s8i a9, a4, 5
    l8ui    a9, a3, PKT_OFF_PATH_LEN;   s8i a9, a4, 6
    addi    a10, a4, 7; addi a11, a3, PKT_OFF_PAYLOAD; mov a12, a5; call8 comp_memcpy
    addi    a2, a5, 7; retw.n

/* --- RAW_CUSTOM (0x0F) -> PUSH_CODE_RAW_DATA (0x84) --- */
.Lrx_raw_custom:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN; beqz a5, .Lrx_none
    movi    a8, 172; bgeu a8, a5, 1f; mov a5, a8
1:  addi    a8, a5, 4
    movi    a9, COMP_FRAME_OUT;     s8i a9, a4, 0
    s8i     a8, a4, 1; movi a9, 0;  s8i a9, a4, 2
    movi    a9, PUSH_CODE_RAW_DATA; s8i a9, a4, 3
    l8ui    a9, a3, PKT_OFF_SNR;    s8i a9, a4, 4
    l8ui    a9, a3, PKT_OFF_RSSI; neg a9, a9; s8i a9, a4, 5
    movi    a9, 0xFF;               s8i a9, a4, 6
    addi    a10, a4, 7; addi a11, a3, PKT_OFF_PAYLOAD; mov a12, a5; call8 comp_memcpy
    addi    a2, a5, 7; retw.n

.Lrx_emit_msg_waiting:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    movi    a8, COMP_FRAME_OUT;        s8i a8, a4, 0
    movi    a8, 1;                     s8i a8, a4, 1
    movi    a8, 0;                     s8i a8, a4, 2
    movi    a8, PUSH_CODE_MSG_WAITING; s8i a8, a4, 3
    movi    a2, 4
    retw.n

.Lrx_none:
    movi    a2, 0
    retw.n
    .size mc_companion_rx_packet, .-mc_companion_rx_packet
