/* ============================================================================
 * Companion On-Device OTA Check Engine & Advert Feedback Timer (Xtensa LX7)
 * ============================================================================ */
    .align 4
    .global mc_companion_note_advert
    .type mc_companion_note_advert, @function
mc_companion_note_advert:
    entry   sp, 16
    movi    a8, g_ui_adv_feedback
    movi    a9, 1
    s8i     a9, a8, 0
    movi    a8, g_ota_chk_ctx
    s8i     a9, a8, 23
    movi    a10, 0
    beqz    a2, 1f
    l32i    a10, a2, NODE_OFF_UPTIME_MS
1:  s32i    a10, a8, 16
    movi    a8, g_comp_screen_dirty
    s8i     a9, a8, 0
    retw.n
    .size mc_companion_note_advert, .-mc_companion_note_advert

    .align 4
    .global mc_companion_ota_check_poll
    .type mc_companion_ota_check_poll, @function
mc_companion_ota_check_poll:
    entry   sp, 16
    beqz    a2, .Lxocp_ret0
    l32i    a3, a2, NODE_OFF_UPTIME_MS
    movi    a4, g_ota_chk_ctx
    movi    a2, 0

    movi    a5, g_ui_adv_feedback
    l8ui    a6, a5, 0
    bnez    a6, .Lxocp_adv_on
    movi    a6, 0
    s8i     a6, a4, 23
    j       .Lxocp_chk
.Lxocp_adv_on:
    l8ui    a6, a4, 23
    bnez    a6, 1f
    movi    a6, 1
    s8i     a6, a4, 23
    s32i    a3, a4, 16
    j       .Lxocp_chk
1:  l32i    a6, a4, 16
    sub     a6, a3, a6
    movi    a7, 625
    slli    a7, a7, 2               /* 2500 ms */
    bltu    a6, a7, .Lxocp_chk
    movi    a6, 0
    s8i     a6, a5, 0
    s8i     a6, a4, 23
    movi    a2, 1

.Lxocp_chk:
    l8ui    a5, a4, 20
    beqz    a5, .Lxocp_done
    l32i    a5, a4, 0
    sub     a5, a3, a5
    l32i    a6, a4, 4
    bltu    a5, a6, .Lxocp_done
    l8ui    a5, a4, 21
    movi    a6, 0
    s8i     a6, a4, 20
    movi    a6, g_ui_ota_chk
    s8i     a5, a6, 0
    movi    a2, 1

.Lxocp_done:
    beqz    a2, 2f
    movi    a5, g_comp_screen_dirty
    movi    a6, 1
    s8i     a6, a5, 0
2:  retw.n
.Lxocp_ret0:
    movi    a2, 0
    retw.n
    .size mc_companion_ota_check_poll, .-mc_companion_ota_check_poll

    .align 4
    .global mc_companion_ota_check_trigger
    .type mc_companion_ota_check_trigger, @function
mc_companion_ota_check_trigger:
    /* Stack 160B (16B aligned):
     *   sp+0..63    info_buf / sha_buf / pkt_hash
     *   sp+64..103  plain_buf[40]
     *   sp+104      ota_sess
     *   sp+108      out_pkt
     *   sp+112      best_nb
     *   sp+116      best_ct
     */
    entry   sp, 160
    beqz    a2, .Lxoct_ret0
    s32i    a3, sp, 104
    s32i    a4, sp, 108

    movi    a8, g_ui_ota_chk
    movi    a9, OTA_CHK_CHECKING
    s8i     a9, a8, 0
    movi    a8, g_comp_screen_dirty
    movi    a9, 1
    s8i     a9, a8, 0

    movi    a3, g_ota_chk_ctx
    movi    a8, g_comp_ota_policy
    l32i    a8, a8, 4
    bnez    a8, .Lxoct_scan_nb
    movi    a6, OTA_CHK_NO_ROOT
    j       .Lxoct_arm_local

.Lxoct_scan_nb:
    l32i    a4, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a8, NEIGHBOR_MAX
    bgeu    a8, a4, 1f
    mov     a4, a8
1:  movi    a8, 0
    s32i    a8, sp, 112             /* best_nb = NULL */
    s32i    a8, sp, 116             /* best_ct = NULL */
    movi    a5, -128                /* best_snr */
    movi    a6, NODE_OFF_NEIGHBORS
    add     a6, a2, a6              /* nb_ptr */
    movi    a7, 0                   /* nb_idx */

.Lxoct_nb_lp:
    bgeu    a7, a4, .Lxoct_nb_done
    l8ui    a8, a6, 38              /* hops */
    bnez    a8, .Lxoct_nb_nxt

    mov     a10, a6
    call8   comp_find_contact32     /* a10 = matched_ct or 0 */

    l8ui    a8, a6, 39
    extui   a8, a8, 0, 4
    movi    a9, MC_ADV_TYPE_REPEATER
    beq     a8, a9, .Lxoct_is_rptr
    beqz    a10, .Lxoct_nb_nxt
    l8ui    a8, a10, 64
    bne     a8, a9, .Lxoct_nb_nxt

.Lxoct_is_rptr:
    l8ui    a8, a6, 36
    slli    a8, a8, 24
    srai    a8, a8, 24              /* signed snr */
    l32i    a9, sp, 112
    beqz    a9, .Lxoct_nb_win
    bge     a5, a8, .Lxoct_nb_nxt   /* if best_snr >= snr -> skip */
.Lxoct_nb_win:
    mov     a5, a8
    s32i    a6, sp, 112
    s32i    a10, sp, 116

.Lxoct_nb_nxt:
    addi    a6, a6, NEIGHBOR_STRIDE
    addi    a7, a7, 1
    j       .Lxoct_nb_lp

.Lxoct_nb_done:
    l32i    a4, sp, 112             /* best_nb */
    beqz    a4, .Lxoct_no_rptr
    l32i    a5, sp, 108             /* out_pkt */
    beqz    a5, .Lxoct_no_rptr

    addi    a10, a2, NODE_OFF_PRV_KEY
    mov     a11, a4
    addi    a12, a3, 24
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lxoct_no_rptr

    movi    a8, g_ui_ota_src
    beqz    a8, .Lxoct_src_done
    l32i    a9, sp, 116             /* best_ct */
    beqz    a9, .Lxoct_src_hex
    l8ui    a10, a9, 32
    beqz    a10, .Lxoct_src_hex
    addi    a9, a9, 32
    movi    a10, 0
    movi    a11, 23
2:  bgeu    a10, a11, 3f
    add     a12, a9, a10; l8ui a12, a12, 0
    beqz    a12, 3f
    add     a13, a8, a10; s8i a12, a13, 0
    addi    a10, a10, 1; j 2b
3:  add     a13, a8, a10; movi a12, 0; s8i a12, a13, 0
    j       .Lxoct_src_done

.Lxoct_src_hex:
    movi    a9, .Ls_hex_upper
    movi    a10, '#'; s8i a10, a8, 0
    l8ui    a11, a4, 0
    extui   a10, a11, 4, 4; add a10, a9, a10; l8ui a10, a10, 0; s8i a10, a8, 1
    extui   a10, a11, 0, 4; add a10, a9, a10; l8ui a10, a10, 0; s8i a10, a8, 2
    l8ui    a11, a4, 1
    extui   a10, a11, 4, 4; add a10, a9, a10; l8ui a10, a10, 0; s8i a10, a8, 3
    extui   a10, a11, 0, 4; add a10, a9, a10; l8ui a10, a10, 0; s8i a10, a8, 4
    movi    a10, 0; s8i a10, a8, 5

.Lxoct_src_done:
    addi    a10, sp, 64; movi a11, 40; call8 comp_memzero
    addi    a6, sp, 64              /* plain_buf */

    l32i    a8, a3, 12; addi a8, a8, 1; s32i a8, a3, 12
    s32i    a8, sp, 0
    l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, sp, 4
    addi    a10, sp, 8; addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 32; call8 comp_memcpy
    mov     a10, sp; movi a11, 40; mov a12, sp
    call8   mc_sha256

    mov     a10, sp; call8 comp_read_u32_le
    bnez    a10, 4f; movi a10, 1
4:  s32i    a10, a3, 8              /* ctx.tag */
    mov     a11, a10; mov a10, a6; call8 comp_write_u32_le
    movi    a8, ANON_REQ_TYPE_FW_QUERY; s8i a8, a6, 4
    movi    a8, 0; s8i a8, a6, 5

    movi    a7, 160; slli a7, a7, 10 /* max_file = 163840 */
    l32i    a10, sp, 104            /* ota_sess */
    beqz    a10, .Lxoct_meta_fb
    movi    a8, mc_ota_handle_req
    beqz    a8, .Lxoct_meta_fb
    movi    a11, REQ_TYPE_OTA_INFO
    movi    a12, 0; movi a13, 0; mov a14, sp; movi a15, 64
    callx8  a8
    movi    a8, 26; bltu a10, a8, .Lxoct_meta_fb
    add     a9, sp, a10; addi a9, a9, -20
    l8ui    a8, a9, 12; s8i a8, a6, 6
    l8ui    a8, a9, 13; s8i a8, a6, 7
    addi    a10, a6, 8; addi a11, a9, 14; movi a12, 4; call8 comp_memcpy
    addi    a10, a6, 12; mov a11, a9; movi a12, 12; call8 comp_memcpy
    addi    a10, sp, 1; call8 comp_read_u32_le
    beqz    a10, .Lxoct_meta_done
    bgeu    a10, a7, .Lxoct_meta_done
    mov     a7, a10
    j       .Lxoct_meta_done

.Lxoct_meta_fb:
    l8ui    a8, a2, NODE_OFF_BOARD_ID
    movi    a9, 10; bgeu a9, a8, 5f; movi a8, 0
5:  movi    a9, .Lb_mcrs_board_map; add a9, a9, a8; l8ui a8, a9, 0
    s8i     a8, a6, 6
    movi    a8, MCRS_ROLE_COMPANION; s8i a8, a6, 7

.Lxoct_meta_done:
    movi    a8, g_comp_fw_chan; l8ui a8, a8, 0; extui a8, a8, 0, 1
    movi    a9, 0x80; or a8, a8, a9
    s8i     a8, a6, 24

    movi    a8, g_comp_ota_policy
    l32i    a9, a8, 12; beqz a9, .Lxoct_no_owner
    l32i    a11, a8, 8; beqz a11, .Lxoct_no_owner
    addi    a10, a6, 25; movi a12, 8; call8 comp_memcpy
.Lxoct_no_owner:
    addi    a10, a6, 33; mov a11, a7; call8 comp_write_u32_le

    movi    a8, 0; s32i a8, a5, 0; s32i a8, a5, 4; s32i a8, a5, 8
    addi    a10, a3, 24
    addi    a11, a5, (PKT_OFF_PAYLOAD + 33)
    mov     a12, a6
    movi    a13, 37
    call8   mc_encrypt_then_mac
    beqz    a10, .Lxoct_no_rptr

    addi    a10, a10, 33
    s16i    a10, a5, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    s8i     a8, a5, PKT_OFF_HEADER
    movi    a8, 0
    s8i     a8, a5, PKT_OFF_PATH_LEN

    l8ui    a8, a4, 0
    s8i     a8, a5, PKT_OFF_PAYLOAD
    s8i     a8, a3, 22              /* ctx.rptr_pub0 */
    addi    a10, a5, (PKT_OFF_PAYLOAD + 1)
    addi    a11, a2, NODE_OFF_PUB_KEY
    movi    a12, 32
    call8   comp_memcpy

    mov     a10, a5; mov a11, sp; call8 mc_packet_hash
    movi    a10, NODE_OFF_SEEN; add a10, a2, a10; mov a11, sp; call8 mc_seen_check_add
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_TX_PENDING
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS

    l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, a3, 0
    movi    a8, 1000; slli a8, a8, 3; s32i a8, a3, 4 /* 8000 ms */
    movi    a8, OTA_CHK_NO_REPLY; s8i a8, a3, 21
    movi    a8, 2; s8i a8, a3, 20
    movi    a2, 1
    retw.n

.Lxoct_no_rptr:
    movi    a6, OTA_CHK_NO_RPTR
.Lxoct_arm_local:
    movi    a8, g_ui_ota_src
    beqz    a8, 6f; movi a9, 0; s8i a9, a8, 0
6:  l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, a3, 0
    movi    a8, 600; s32i a8, a3, 4
    s8i     a6, a3, 21
    movi    a8, 1; s8i a8, a3, 20
.Lxoct_ret0:
    movi    a2, 0
    retw.n
    .size mc_companion_ota_check_trigger, .-mc_companion_ota_check_trigger

    .align 4
    .global mc_companion_ota_check_rx
    .type mc_companion_ota_check_rx, @function
mc_companion_ota_check_rx:
    entry   sp, 256
    beqz    a2, .Lxocr_ret0
    beqz    a3, .Lxocr_ret0
    movi    a4, g_ota_chk_ctx
    l8ui    a8, a4, 20
    movi    a9, 2
    bne     a8, a9, .Lxocr_ret0

    l8ui    a8, a3, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    movi    a9, MC_PT_RESPONSE
    bne     a8, a9, .Lxocr_ret0

    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 20; bltu a5, a8, .Lxocr_ret0
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a5, .Lxocr_ret0

    l8ui    a8, a3, PKT_OFF_PAYLOAD
    l8ui    a9, a2, NODE_OFF_PUB_KEY
    bne     a8, a9, .Lxocr_ret0
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 1)
    l8ui    a9, a4, 22
    bne     a8, a9, .Lxocr_ret0

    addi    a10, a4, 24
    mov     a11, sp
    addi    a12, a3, (PKT_OFF_PAYLOAD + 2)
    addi    a13, a5, -2
    call8   mc_mac_then_decrypt
    movi    a8, 5; blt a10, a8, .Lxocr_ret0
    mov     a6, a10                 /* dec_len */

    mov     a10, sp; call8 comp_read_u32_le
    l32i    a8, a4, 8
    bne     a10, a8, .Lxocr_ret0

    movi    a8, 0; s8i a8, a4, 20

    l8ui    a8, sp, 4
    beqz    a8, .Lxocr_ready
    movi    a9, 1; beq a8, a9, .Lxocr_fetching
    movi    a9, 2; beq a8, a9, .Lxocr_uptodate
    movi    a9, 6; beq a8, a9, .Lxocr_toolarge
    movi    a7, OTA_CHK_UNAVAIL
    j       .Lxocr_commit

.Lxocr_fetching:
    movi    a7, OTA_CHK_FETCHING; j .Lxocr_commit
.Lxocr_uptodate:
    movi    a7, OTA_CHK_UP_TO_DATE; j .Lxocr_commit
.Lxocr_toolarge:
    movi    a7, OTA_CHK_TOO_LARGE; j .Lxocr_commit

.Lxocr_ready:
    movi    a8, 18; blt a6, a8, .Lxocr_unavail
    addi    a10, sp, 5; call8 comp_read_u32_le
    movi    a8, 160; slli a8, a8, 10
    bltu    a8, a10, .Lxocr_toolarge

    movi    a8, g_ui_ota_ver
    beqz    a8, .Lxocr_ready_ok
    l8ui    a12, sp, 17
    addi    a9, a6, -18
    bgeu    a9, a12, 1f; mov a12, a9
1:  movi    a9, 31; bgeu a9, a12, 2f; mov a12, a9
2:  s32i    a8, sp, 192
    s32i    a12, sp, 196
    mov     a10, a8; addi a11, sp, 18; call8 comp_memcpy
    l32i    a8, sp, 192; l32i a12, sp, 196
    add     a8, a8, a12; movi a9, 0; s8i a9, a8, 0
.Lxocr_ready_ok:
    movi    a7, OTA_CHK_AVAILABLE; j .Lxocr_commit
.Lxocr_unavail:
    movi    a7, OTA_CHK_UNAVAIL

.Lxocr_commit:
    movi    a8, g_ui_ota_chk; s8i a7, a8, 0
    movi    a8, g_comp_screen_dirty; movi a9, 1; s8i a9, a8, 0
    movi    a2, 1
    retw.n
.Lxocr_ret0:
    movi    a2, 0
    retw.n
    .size mc_companion_ota_check_rx, .-mc_companion_ota_check_rx
