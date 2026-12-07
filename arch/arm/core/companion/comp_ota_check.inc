/* ============================================================================
 * Companion On-Device OTA Check Engine & Advert Feedback Timer
 *   void mc_companion_note_advert(const NodeState *node)
 *   u32  mc_companion_ota_check_trigger(NodeState *node, void *ota_sess, Packet *out_pkt)
 *   u32  mc_companion_ota_check_poll(NodeState *node)
 *   u32  mc_companion_ota_check_rx(NodeState *node, const Packet *pkt)
 * ============================================================================ */
    .section .text.mc_companion_ota_check, "ax", %progbits
    .global mc_companion_note_advert
    .type mc_companion_note_advert, %function
    .thumb_func
mc_companion_note_advert:
    ldr     r1, =g_ui_adv_feedback
    movs    r2, #1
    strb    r2, [r1]
    ldr     r1, =g_ota_chk_ctx
    strb    r2, [r1, #23]
    movs    r2, #0
    cmp     r0, #0
    it      ne
    ldrne   r2, [r0, #NODE_OFF_UPTIME_MS]
    str     r2, [r1, #16]
    ldr     r1, =g_comp_ts_dirty
    movs    r2, #1
    strb    r2, [r1]
    bx      lr
    .size mc_companion_note_advert, . - mc_companion_note_advert

    .global mc_companion_ota_check_poll
    .type mc_companion_ota_check_poll, %function
    .thumb_func
mc_companion_ota_check_poll:
    cmp     r0, #0
    beq     .Locp_ret0
    ldr     r1, [r0, #NODE_OFF_UPTIME_MS]
    ldr     r2, =g_ota_chk_ctx
    movs    r0, #0                  /* changed = 0 */

    /* 1. Auto-clear g_ui_adv_feedback after 2500 ms */
    ldr     r3, =g_ui_adv_feedback
    ldrb    r12, [r3]
    cmp     r12, #0
    bne     .Locp_adv_on
    movs    r12, #0
    strb    r12, [r2, #23]
    b       .Locp_chk
.Locp_adv_on:
    ldrb    r12, [r2, #23]
    cmp     r12, #0
    bne     1f
    movs    r12, #1
    strb    r12, [r2, #23]
    str     r1, [r2, #16]
    b       .Locp_chk
1:  ldr     r12, [r2, #16]
    subs    r12, r1, r12
    movw    r3, #2500
    cmp     r12, r3
    blo     .Locp_chk
    ldr     r3, =g_ui_adv_feedback
    movs    r12, #0
    strb    r12, [r3]
    strb    r12, [r2, #23]
    movs    r0, #1

.Locp_chk:
    /* 2. Check pending OTA check timer */
    ldrb    r3, [r2, #20]           /* active */
    cmp     r3, #0
    beq     .Locp_done
    ldr     r3, [r2, #0]            /* start_ms */
    subs    r3, r1, r3
    ldr     r12, [r2, #4]           /* wait_ms */
    cmp     r3, r12
    blo     .Locp_done
    ldrb    r3, [r2, #21]           /* pending_res */
    movs    r12, #0
    strb    r12, [r2, #20]          /* active = 0 */
    ldr     r1, =g_ui_ota_chk
    strb    r3, [r1]
    movs    r0, #1

.Locp_done:
    cmp     r0, #0
    beq     2f
    ldr     r1, =g_comp_ts_dirty
    movs    r2, #1
    strb    r2, [r1]
2:  bx      lr
.Locp_ret0:
    movs    r0, #0
    bx      lr
    .size mc_companion_ota_check_poll, . - mc_companion_ota_check_poll

    .global mc_companion_ota_check_trigger
    .type mc_companion_ota_check_trigger, %function
    .thumb_func
mc_companion_ota_check_trigger:
    push    {r4-r11, lr}            /* 36B */
    sub     sp, sp, #148            /* 36+148 = 184B (8B aligned) */
    cmp     r0, #0
    beq     .Loct_ret0
    mov     r4, r0                  /* node */
    str     r1, [sp, #112]          /* ota_sess */
    str     r2, [sp, #116]          /* out_pkt */

    /* Immediately switch UI to OTA_CHK_CHECKING (1) so hold press responds at once */
    ldr     r0, =g_ui_ota_chk
    movs    r1, #OTA_CHK_CHECKING
    strb    r1, [r0]
    ldr     r0, =g_comp_ts_dirty
    movs    r1, #1
    strb    r1, [r0]

    ldr     r5, =g_ota_chk_ctx

    /* Require at least 1 pinned OTA root key */
    ldr     r0, =g_comp_ota_policy
    ldr     r0, [r0, #4]            /* roots_count */
    cmp     r0, #0
    bne     .Loct_scan_nb
    movs    r6, #OTA_CHK_NO_ROOT
    b       .Loct_arm_local

.Loct_scan_nb:
    /* Find highest-SNR direct (0-hop) Repeater neighbor */
    ldr     r6, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r6, #NEIGHBOR_MAX
    it      hi
    movhi   r6, #NEIGHBOR_MAX
    movs    r0, #0
    str     r0, [sp, #120]          /* best_nb = NULL */
    str     r0, [sp, #124]          /* best_ct = NULL */
    mvn     r7, #0x7F               /* best_snr = -128 */
    add     r8, r4, #NODE_OFF_NEIGHBORS
    movs    r9, #0                  /* nb_idx */

.Loct_nb_lp:
    cmp     r9, r6
    bhs     .Loct_nb_done
    ldrb    r0, [r8, #38]           /* hops */
    cmp     r0, #0
    bne     .Loct_nb_nxt

    /* Match against g_comp_contacts for saved name / adv_type */
    ldr     r10, =g_comp_contact_cnt
    ldr     r10, [r10]
    ldr     r11, =g_comp_contacts
    movs    r1, #0                  /* matched_ct = NULL */
    movs    r2, #0
.Loct_ct_lp:
    cmp     r2, r10
    bhs     .Loct_ct_done
    movs    r3, #0
1:  ldrb    r0, [r8, r3]
    ldrb    r12, [r11, r3]
    cmp     r0, r12
    bne     2f
    adds    r3, r3, #1
    cmp     r3, #32
    blo     1b
    mov     r1, r11
    b       .Loct_ct_done
2:  add     r11, r11, #COMP_CONT_STRIDE
    adds    r2, r2, #1
    b       .Loct_ct_lp

.Loct_ct_done:
    ldrb    r0, [r8, #39]           /* advert flags */
    and     r0, r0, #0x0F
    cmp     r0, #MC_ADV_TYPE_REPEATER
    beq     .Loct_is_rptr
    cmp     r1, #0
    beq     .Loct_nb_nxt
    ldrb    r0, [r1, #64]           /* ct->adv_type */
    cmp     r0, #MC_ADV_TYPE_REPEATER
    bne     .Loct_nb_nxt

.Loct_is_rptr:
    ldrsb   r0, [r8, #36]           /* signed snr */
    ldr     r2, [sp, #120]
    cmp     r2, #0
    beq     .Loct_nb_win
    cmp     r0, r7
    ble     .Loct_nb_nxt
.Loct_nb_win:
    mov     r7, r0
    str     r8, [sp, #120]
    str     r1, [sp, #124]

.Loct_nb_nxt:
    add     r8, r8, #NEIGHBOR_STRIDE
    adds    r9, r9, #1
    b       .Loct_nb_lp

.Loct_nb_done:
    ldr     r8, [sp, #120]          /* best_nb */
    cmp     r8, #0
    beq     .Loct_no_rptr
    ldr     r9, [sp, #116]          /* out_pkt */
    cmp     r9, #0
    beq     .Loct_no_rptr

    /* Derive X25519 shared secret into g_ota_chk_ctx.secret32 (r5 + 24) */
    add     r0, r4, #NODE_OFF_PRV_KEY
    mov     r1, r8
    adds    r2, r5, #24
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Loct_no_rptr

    /* Populate g_ui_ota_src with repeater contact name or #XXXX pubkey prefix */
    ldr     r0, =g_ui_ota_src
    cmp     r0, #0
    beq     .Loct_src_done
    ldr     r1, [sp, #124]          /* best_ct */
    cmp     r1, #0
    beq     .Loct_src_hex
    ldrb    r2, [r1, #32]
    cmp     r2, #0
    beq     .Loct_src_hex
    adds    r1, r1, #32
    movs    r2, #0
3:  cmp     r2, #23
    bhs     4f
    ldrb    r3, [r1, r2]
    cmp     r3, #0
    beq     4f
    strb    r3, [r0, r2]
    adds    r2, r2, #1
    b       3b
4:  movs    r3, #0
    strb    r3, [r0, r2]
    b       .Loct_src_done

.Loct_src_hex:
    ldr     r2, =.Ls_hex_upper
    movs    r3, #'#'
    strb    r3, [r0, #0]
    ldrb    r1, [r8, #0]
    lsrs    r3, r1, #4
    ldrb    r3, [r2, r3]
    strb    r3, [r0, #1]
    and     r3, r1, #0x0F
    ldrb    r3, [r2, r3]
    strb    r3, [r0, #2]
    ldrb    r1, [r8, #1]
    lsrs    r3, r1, #4
    ldrb    r3, [r2, r3]
    strb    r3, [r0, #3]
    and     r3, r1, #0x0F
    ldrb    r3, [r2, r3]
    strb    r3, [r0, #4]
    movs    r3, #0
    strb    r3, [r0, #5]

.Loct_src_done:
    /* Zero plain_buf (sp + 72 .. sp + 111) */
    add     r6, sp, #72
    movs    r0, #0
    movs    r1, #0
5:  str     r0, [r6, r1]
    adds    r1, r1, #4
    cmp     r1, #40
    blo     5b

    /* Deterministic 4B tag = SHA256(nonce_ctr || uptime_ms || self_pub32)[0..3] */
    ldr     r0, [r5, #12]
    adds    r0, r0, #1
    str     r0, [r5, #12]
    add     r1, sp, #8
    str     r0, [r1, #0]
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    str     r0, [r1, #4]
    add     r2, r4, #NODE_OFF_PUB_KEY
    movs    r3, #0
6:  ldrb    r0, [r2, r3]
    adds    r12, r1, #8
    strb    r0, [r12, r3]
    adds    r3, r3, #1
    cmp     r3, #32
    blo     6b
    mov     r0, r1
    movs    r1, #40
    add     r2, sp, #8
    bl      mc_sha256

    add     r0, sp, #8
    bl      _cmp_get_u32
    cmp     r0, #0
    it      eq
    moveq   r0, #1
    str     r0, [r5, #8]            /* ctx.tag */
    strb    r0, [r6, #0]
    lsrs    r1, r0, #8;  strb r1, [r6, #1]
    lsrs    r1, r0, #16; strb r1, [r6, #2]
    lsrs    r1, r0, #24; strb r1, [r6, #3]
    movs    r0, #ANON_REQ_TYPE_FW_QUERY
    strb    r0, [r6, #4]
    movs    r0, #0
    strb    r0, [r6, #5]            /* reply_path_len = 0 (direct 0-hop) */

    mov     r7, #163840             /* default max_file = 160 KB */
    ldr     r0, [sp, #112]          /* ota_sess */
    cmp     r0, #0
    beq     .Loct_meta_fb
    ldr     r12, =mc_ota_handle_req
    cmp     r12, #0
    beq     .Loct_meta_fb
    add     r2, sp, #8
    str     r2, [sp, #0]            /* out = info_buf */
    movs    r2, #64
    str     r2, [sp, #4]            /* out_cap = 64 */
    movs    r1, #REQ_TYPE_OTA_INFO
    movs    r2, #0
    movs    r3, #0
    blx     r12
    cmp     r0, #26
    blo     .Loct_meta_fb
    /* tail = info_buf + ret_len - 20 */
    add     r1, sp, #8
    add     r1, r1, r0
    subs    r1, r1, #20
    ldrb    r2, [r1, #12]; strb r2, [r6, #6]    /* board */
    ldrb    r2, [r1, #13]; strb r2, [r6, #7]    /* role */
    movs    r2, #0
7:  adds    r3, r1, #14; ldrb r3, [r3, r2]; adds r12, r6, #8; strb r3, [r12, r2]
    adds    r2, r2, #1; cmp r2, #4; blo 7b      /* counter[4] */
    movs    r2, #0
8:  ldrb    r3, [r1, r2]; adds r12, r6, #12; strb r3, [r12, r2]
    adds    r2, r2, #1; cmp r2, #12; blo 8b     /* base_len[4] + base_sha8[8] */
    add     r0, sp, #9              /* info_buf + 1 = cap u32 LE */
    bl      _cmp_get_u32
    cmp     r0, #0
    beq     .Loct_meta_done
    cmp     r0, r7
    it      lo
    movlo   r7, r0
    b       .Loct_meta_done

.Loct_meta_fb:
    ldrb    r0, [r4, #NODE_OFF_BOARD_ID]
    cmp     r0, #10
    it      hi
    movhi   r0, #0
    ldr     r1, =.Lb_mcrs_board_map
    ldrb    r0, [r1, r0]
    strb    r0, [r6, #6]
    movs    r0, #MCRS_ROLE_COMPANION
    strb    r0, [r6, #7]

.Loct_meta_done:
    ldr     r0, =g_comp_fw_chan
    ldrb    r0, [r0]
    and     r0, r0, #1
    orr     r0, r0, #0x80           /* FRESH (bit 7) | channel */
    strb    r0, [r6, #24]

    /* Copy first 8 bytes of pinned owner fingerprint if owners_count > 0 */
    ldr     r0, =g_comp_ota_policy
    ldr     r1, [r0, #12]           /* owners_count */
    cmp     r1, #0
    beq     .Loct_no_owner
    ldr     r1, [r0, #8]            /* owners_ptr */
    cmp     r1, #0
    beq     .Loct_no_owner
    movs    r2, #0
9:  ldrb    r3, [r1, r2]
    adds    r12, r6, #25
    strb    r3, [r12, r2]
    adds    r2, r2, #1
    cmp     r2, #8
    blo     9b
.Loct_no_owner:
    strb    r7, [r6, #33]
    lsrs    r0, r7, #8;  strb r0, [r6, #34]
    lsrs    r0, r7, #16; strb r0, [r6, #35]
    lsrs    r0, r7, #24; strb r0, [r6, #36]

    /* Encrypt 37B FW_QUERY into out_pkt (r9) */
    movs    r0, #0
    str     r0, [r9, #0]
    str     r0, [r9, #4]
    str     r0, [r9, #8]
    adds    r0, r5, #24             /* secret32 */
    add     r1, r9, #(PKT_OFF_PAYLOAD + 33)
    mov     r2, r6
    movs    r3, #37
    bl      mc_encrypt_then_mac
    cmp     r0, #0
    beq     .Loct_no_rptr

    adds    r0, r0, #33
    strh    r0, [r9, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r9, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r9, #PKT_OFF_PATH_LEN]

    ldrb    r0, [r8, #0]            /* rptr_pub[0] */
    strb    r0, [r9, #PKT_OFF_PAYLOAD]
    strb    r0, [r5, #22]           /* ctx.rptr_pub0 */
    add     r1, r4, #NODE_OFF_PUB_KEY
    add     r2, r9, #(PKT_OFF_PAYLOAD + 1)
    movs    r3, #0
10: ldrb    r0, [r1, r3]
    strb    r0, [r2, r3]
    adds    r3, r3, #1
    cmp     r3, #32
    blo     10b

    mov     r0, r4
    mov     r1, r9
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]

    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    str     r0, [r5, #0]            /* start_ms */
    movw    r0, #8000
    str     r0, [r5, #4]            /* wait_ms = 8000 */
    movs    r0, #OTA_CHK_NO_REPLY
    strb    r0, [r5, #21]           /* pending_res */
    movs    r0, #2
    strb    r0, [r5, #20]           /* active = 2 (awaiting LoRa reply) */
    movs    r0, #1
    add     sp, sp, #148
    pop     {r4-r11, pc}

.Loct_no_rptr:
    movs    r6, #OTA_CHK_NO_RPTR
.Loct_arm_local:
    ldr     r0, =g_ui_ota_src
    cmp     r0, #0
    beq     11f
    movs    r1, #0
    strb    r1, [r0]
11: ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    str     r0, [r5, #0]
    movw    r0, #600
    str     r0, [r5, #4]            /* 600 ms visual "Проверка..." feedback */
    strb    r6, [r5, #21]
    movs    r0, #1
    strb    r0, [r5, #20]           /* active = 1 (local transition) */
.Loct_ret0:
    movs    r0, #0
    add     sp, sp, #148
    pop     {r4-r11, pc}
    .ltorg
    .size mc_companion_ota_check_trigger, . - mc_companion_ota_check_trigger

    .global mc_companion_ota_check_rx
    .type mc_companion_ota_check_rx, %function
    .thumb_func
mc_companion_ota_check_rx:
    push    {r4-r8, lr}             /* 24B */
    sub     sp, sp, #192            /* 24+192 = 216B (8B aligned): plain_buf[184] */
    cmp     r0, #0
    beq     .Locr_ret0
    cmp     r1, #0
    beq     .Locr_ret0
    ldr     r6, =g_ota_chk_ctx
    ldrb    r2, [r6, #20]
    cmp     r2, #2
    bne     .Locr_ret0

    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    lsrs    r0, r0, #MC_PH_TYPE_SHIFT
    ands    r0, r0, #MC_PH_TYPE_MASK
    cmp     r0, #MC_PT_RESPONSE
    bne     .Locr_ret0

    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #20
    blo     .Locr_ret0
    cmp     r7, #MC_MAX_PACKET_PAYLOAD
    bhi     .Locr_ret0

    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Locr_ret0
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 1)]
    ldrb    r1, [r6, #22]           /* ctx.rptr_pub0 */
    cmp     r0, r1
    bne     .Locr_ret0

    adds    r0, r6, #24             /* secret32 */
    mov     r1, sp
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r7, #2
    bl      mc_mac_then_decrypt
    cmp     r0, #5
    blt     .Locr_ret0
    mov     r8, r0                  /* dec_len */

    mov     r0, sp
    bl      _cmp_get_u32
    ldr     r1, [r6, #8]            /* ctx.tag */
    cmp     r0, r1
    bne     .Locr_ret0

    /* Matched our FW_QUERY! Disarm pending check */
    movs    r0, #0
    strb    r0, [r6, #20]

    ldrb    r0, [sp, #4]            /* status */
    cmp     r0, #0                  /* READY */
    beq     .Locr_ready
    cmp     r0, #1                  /* FETCHING */
    beq     .Locr_fetching
    cmp     r0, #2                  /* NONE */
    beq     .Locr_uptodate
    cmp     r0, #6                  /* TOO_LARGE */
    beq     .Locr_toolarge
    movs    r2, #OTA_CHK_UNAVAIL
    b       .Locr_commit

.Locr_fetching:
    movs    r2, #OTA_CHK_FETCHING
    b       .Locr_commit
.Locr_uptodate:
    movs    r2, #OTA_CHK_UP_TO_DATE
    b       .Locr_commit
.Locr_toolarge:
    movs    r2, #OTA_CHK_TOO_LARGE
    b       .Locr_commit

.Locr_ready:
    cmp     r8, #18
    blt     .Locr_unavail
    add     r0, sp, #5
    bl      _cmp_get_u32            /* file len */
    mov     r1, #163840
    cmp     r0, r1
    bhi     .Locr_toolarge

    ldr     r0, =g_ui_ota_ver
    cmp     r0, #0
    beq     .Locr_ready_ok
    ldrb    r1, [sp, #17]           /* ver_len */
    subs    r2, r8, #18
    cmp     r1, r2
    it      hi
    movhi   r1, r2
    cmp     r1, #31
    it      hi
    movhi   r1, #31
    add     r2, sp, #18
    movs    r3, #0
1:  cmp     r3, r1
    bhs     2f
    ldrb    r12, [r2, r3]
    strb    r12, [r0, r3]
    adds    r3, r3, #1
    b       1b
2:  movs    r12, #0
    strb    r12, [r0, r3]
.Locr_ready_ok:
    movs    r2, #OTA_CHK_AVAILABLE
    b       .Locr_commit
.Locr_unavail:
    movs    r2, #OTA_CHK_UNAVAIL

.Locr_commit:
    ldr     r0, =g_ui_ota_chk
    strb    r2, [r0]
    ldr     r0, =g_comp_ts_dirty
    movs    r1, #1
    strb    r1, [r0]
    movs    r0, #1
    add     sp, sp, #192
    pop     {r4-r8, pc}
.Locr_ret0:
    movs    r0, #0
    add     sp, sp, #192
    pop     {r4-r8, pc}
    .ltorg
    .size mc_companion_ota_check_rx, . - mc_companion_ota_check_rx

    .section .rodata
    .align 2
.Ls_cmp_build:  .asciz "2026-12-04"
#if defined(TARGET_BOARD_PROMICRO)
.Ls_cmp_mfr:    .asciz "ProMicro (ommesh-fw)"
#elif defined(TARGET_BOARD_T_ECHO)
.Ls_cmp_mfr:    .asciz "T-Echo (ommesh-fw)"
#elif defined(TARGET_BOARD_T096)
.Ls_cmp_mfr:    .asciz "Heltec-T096 (ommesh-fw)"
#elif defined(TARGET_BOARD_T114)
.Ls_cmp_mfr:    .asciz "Heltec-T114 (ommesh-fw)"
#elif defined(TARGET_BOARD_MESH_POCKET)
.Ls_cmp_mfr:    .asciz "MeshPocket (ommesh-fw)"
#else
.Ls_cmp_mfr:    .asciz "ommesh-fw"
#endif
.Ls_cmp_fw:     .asciz "ommesh-fw 1-rs"
.Ls_pub_name:   .asciz "Public"
.Lb_pub_psk:    .byte 0x8b, 0x33, 0x87, 0xe9, 0xc5, 0xcd, 0xea, 0x6a
                .byte 0xc9, 0xe5, 0xed, 0xba, 0xa1, 0x15, 0xcd, 0x72
.Lb_mcrs_board_map:
                .byte 5, 5, 4, 7, 9, 10, 3, 1, 2, 6, 8
    .align 2

.Lk_name:       .asciz "name="
.Lk_freq:       .asciz "freq="
.Lk_bw:         .asciz "bw="
.Lk_sf:         .asciz "sf="
.Lk_cr:         .asciz "cr="
.Lk_tx:         .asciz "tx="
.Lk_rxgain:     .asciz "rxgain="
.Lk_femgain:    .asciz "fem_rxgain="
.Lk_pin:        .asciz "pin="
.Lk_hash_mode:  .asciz "hash_mode="
.Lk_defs_nm:    .asciz "defs_nm="
.Lk_defs_key:   .asciz "defs_key="
.Lk_ota_root:   .asciz "ota_root="
.Lk_ota_owner:  .asciz "ota_owner="
.Lk_tz_off:     .asciz "tz_offset="
.Lk_show_clk:   .asciz "ui_show_clock="
.Lk_screen:     .asciz "screen="
.Lk_time_sync:  .asciz "time_sync="
.Lk_time_key:   .asciz "time_key="
.Ls_custom_vars:.asciz "gps:0,screen:auto,led:1,time_sync:"
.Ls_cv_ts_pfx:  .asciz "time_sync:"
.Ls_cv_gps:     .ascii "gps:"
.Ls_cv_scr:     .ascii ",screen:"
.Ls_cv_manual:  .ascii "manual"
.Ls_cv_led:     .ascii ",led:"
.Ls_cv_fg:      .ascii ",flood_guard:"
.Ls_cv_ts:      .ascii ",time_sync:"
.Ls_hex_upper:  .ascii "0123456789ABCDEF"
.Ls_tsm_off:    .asciz "off"
.Ls_tsm_listen: .asciz "listen"
.Ls_tsm_auto:   .asciz "auto"
.Ls_ccli_on:    .asciz "on"
.Ls_ccli_ver:   .asciz "ver"
.Ls_ccli_board: .asciz "board"
.Ls_ccli_gfg:   .asciz "get flood.guard"
.Ls_ccli_sfg:   .asciz "set flood.guard "
.Ls_ccli_tsync: .asciz "time sync"
.Ls_ccli_asking:.asciz "OK - asking gateway"
.Ls_ccli_nogw:  .asciz "Error: no gateway heard yet"
.Ls_ccli_gts:   .asciz "get time.sync"
.Ls_ccli_sts:   .asciz "set time.sync "
.Ls_ccli_gtst:  .asciz "get time.status"
.Ls_ccli_unk:   .asciz "unknown "
.Ls_ccli_trst:  .asciz "trusted "
.Ls_ccli_appx:  .asciz "approximate "
.Ls_ccli_gsclk: .asciz "get ui.show_clock"
.Ls_ccli_ssclk: .asciz "set ui.show_clock "
.Ls_ccli_now:   .asciz "> now "
.Ls_ccli_gscr:  .asciz "get screen"
.Ls_ccli_sscr:  .asciz "set screen "
.Ls_ccli_gphm:  .asciz "get path.hash.mode"
.Ls_ccli_sphm:  .asciz "set path.hash.mode "
.Ls_ccli_ephm:  .asciz "Error, must be 0,1, or 2"
.Ls_ccli_stz:   .asciz "set tz.offset "
