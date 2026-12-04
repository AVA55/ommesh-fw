/* ============================================================================
 * Companion On-Device OTA Check Engine & Advert Feedback Timer (RV32IMAC)
 * ============================================================================ */
.section .text.mc_companion_ota_check, "ax", @progbits
.balign 4
.globl mc_companion_note_advert
.type mc_companion_note_advert, @function
mc_companion_note_advert:
    la      t0, g_ui_adv_feedback
    li      t1, 1
    sb      t1, 0(t0)
    la      t0, g_ota_chk_ctx
    sb      t1, 23(t0)
    li      t2, 0
    beqz    a0, 1f
    lw      t2, NODE_OFF_UPTIME_MS(a0)
1:  sw      t2, 16(t0)
    la      t0, g_comp_screen_dirty
    sb      t1, 0(t0)
    ret
.size mc_companion_note_advert, .-mc_companion_note_advert

.globl mc_companion_ota_check_poll
.type mc_companion_ota_check_poll, @function
mc_companion_ota_check_poll:
    beqz    a0, .Locp_ret0
    lw      t1, NODE_OFF_UPTIME_MS(a0)
    la      t2, g_ota_chk_ctx
    li      a0, 0

    la      t3, g_ui_adv_feedback
    lbu     t4, 0(t3)
    bnez    t4, .Locp_adv_on
    sb      zero, 23(t2)
    j       .Locp_chk
.Locp_adv_on:
    lbu     t4, 23(t2)
    bnez    t4, 1f
    li      t4, 1
    sb      t4, 23(t2)
    sw      t1, 16(t2)
    j       .Locp_chk
1:  lw      t4, 16(t2)
    sub     t4, t1, t4
    li      t5, 2500
    bltu    t4, t5, .Locp_chk
    sb      zero, 0(t3)
    sb      zero, 23(t2)
    li      a0, 1

.Locp_chk:
    lbu     t3, 20(t2)
    beqz    t3, .Locp_done
    lw      t3, 0(t2)
    sub     t3, t1, t3
    lw      t4, 4(t2)
    bltu    t3, t4, .Locp_done
    lbu     t3, 21(t2)
    sb      zero, 20(t2)
    la      t4, g_ui_ota_chk
    sb      t3, 0(t4)
    li      a0, 1

.Locp_done:
    beqz    a0, 2f
    la      t0, g_comp_screen_dirty
    li      t1, 1
    sb      t1, 0(t0)
2:  ret
.Locp_ret0:
    li      a0, 0
    ret
.size mc_companion_ota_check_poll, .-mc_companion_ota_check_poll

.globl mc_companion_ota_check_trigger
.type mc_companion_ota_check_trigger, @function
mc_companion_ota_check_trigger:
    /* Stack 176B (16B aligned):
     *   0..63    info_buf / sha_buf
     *   64..103  plain_buf[40]
     *   104      ota_sess
     *   108      out_pkt
     *   112      best_nb
     *   116      best_ct
     *   136..175 ra, s0..s8
     */
    addi    sp, sp, -176
    sw      ra, 172(sp)
    sw      s0, 168(sp)
    sw      s1, 164(sp)
    sw      s2, 160(sp)
    sw      s3, 156(sp)
    sw      s4, 152(sp)
    sw      s5, 148(sp)
    sw      s6, 144(sp)
    sw      s7, 140(sp)
    sw      s8, 136(sp)

    beqz    a0, .Loct_ret0
    mv      s0, a0                  /* node */
    sw      a1, 104(sp)             /* ota_sess */
    sw      a2, 108(sp)             /* out_pkt */

    la      t0, g_ui_ota_chk
    li      t1, OTA_CHK_CHECKING
    sb      t1, 0(t0)
    la      t0, g_comp_screen_dirty
    li      t1, 1
    sb      t1, 0(t0)

    la      s1, g_ota_chk_ctx
    la      t0, g_comp_ota_policy
    lw      t0, 4(t0)
    bnez    t0, .Loct_scan_nb
    li      s2, OTA_CHK_NO_ROOT
    j       .Loct_arm_local

.Loct_scan_nb:
    lw      s2, NODE_OFF_NEIGHBOR_COUNT(s0)
    li      t0, NEIGHBOR_MAX
    bleu    s2, t0, 1f
    mv      s2, t0
1:  sw      zero, 112(sp)           /* best_nb */
    sw      zero, 116(sp)           /* best_ct */
    li      s3, -128                /* best_snr */
    addi    s4, s0, NODE_OFF_NEIGHBORS
    li      s5, 0                   /* nb_idx */

.Loct_nb_lp:
    bgeu    s5, s2, .Loct_nb_done
    lbu     t0, 38(s4)              /* hops */
    bnez    t0, .Loct_nb_nxt

    la      t0, g_comp_contact_cnt; lw s6, 0(t0)
    la      s7, g_comp_contacts
    li      t1, 0                   /* matched_ct */
    li      t2, 0
.Loct_ct_lp:
    bgeu    t2, s6, .Loct_ct_done
    li      t3, 0; li t4, 32
2:  add     t5, s4, t3; lbu t5, 0(t5)
    add     t6, s7, t3; lbu t6, 0(t6)
    bne     t5, t6, 3f
    addi    t3, t3, 1; bltu t3, t4, 2b
    mv      t1, s7
    j       .Loct_ct_done
3:  addi    s7, s7, COMP_CONT_STRIDE
    addi    t2, t2, 1
    j       .Loct_ct_lp

.Loct_ct_done:
    lbu     t0, 39(s4)
    andi    t0, t0, 0x0F
    li      t2, MC_ADV_TYPE_REPEATER
    beq     t0, t2, .Loct_is_rptr
    beqz    t1, .Loct_nb_nxt
    lbu     t0, 64(t1)
    bne     t0, t2, .Loct_nb_nxt

.Loct_is_rptr:
    lb      t0, 36(s4)              /* signed snr */
    lw      t2, 112(sp)
    beqz    t2, .Loct_nb_win
    ble     t0, s3, .Loct_nb_nxt
.Loct_nb_win:
    mv      s3, t0
    sw      s4, 112(sp)
    sw      t1, 116(sp)

.Loct_nb_nxt:
    addi    s4, s4, NEIGHBOR_STRIDE
    addi    s5, s5, 1
    j       .Loct_nb_lp

.Loct_nb_done:
    lw      s4, 112(sp)             /* best_nb */
    beqz    s4, .Loct_no_rptr
    lw      s5, 108(sp)             /* out_pkt */
    beqz    s5, .Loct_no_rptr

    addi    a0, s0, NODE_OFF_PRV_KEY
    mv      a1, s4
    addi    a2, s1, 24
    call    mc_ed25519_key_exchange
    beqz    a0, .Loct_no_rptr

    la      t0, .Lw_comp_ota_src; lw t0, 0(t0)
    beqz    t0, .Loct_src_done
    lw      t1, 116(sp)
    beqz    t1, .Loct_src_hex
    lbu     t2, 32(t1)
    beqz    t2, .Loct_src_hex
    addi    t1, t1, 32
    li      t2, 0; li t4, 23
4:  bgeu    t2, t4, 5f
    add     t3, t1, t2; lbu t3, 0(t3)
    beqz    t3, 5f
    add     t5, t0, t2; sb t3, 0(t5)
    addi    t2, t2, 1; j 4b
5:  add     t5, t0, t2; sb zero, 0(t5)
    j       .Loct_src_done

.Loct_src_hex:
    la      t2, .Ls_hex_upper
    li      t3, '#'; sb t3, 0(t0)
    lbu     t1, 0(s4)
    srli    t3, t1, 4; add t3, t2, t3; lbu t3, 0(t3); sb t3, 1(t0)
    andi    t3, t1, 15; add t3, t2, t3; lbu t3, 0(t3); sb t3, 2(t0)
    lbu     t1, 1(s4)
    srli    t3, t1, 4; add t3, t2, t3; lbu t3, 0(t3); sb t3, 3(t0)
    andi    t3, t1, 15; add t3, t2, t3; lbu t3, 0(t3); sb t3, 4(t0)
    sb      zero, 5(t0)

.Loct_src_done:
    addi    s6, sp, 64              /* plain_buf */
    li      t0, 0; li t1, 40
6:  add     t2, s6, t0; sw zero, 0(t2); addi t0, t0, 4; bltu t0, t1, 6b

    lw      t0, 12(s1); addi t0, t0, 1; sw t0, 12(s1)
    sw      t0, 0(sp)
    lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 4(sp)
    addi    t1, s0, NODE_OFF_PUB_KEY
    li      t2, 0; li t3, 32
7:  add     t4, t1, t2; lbu t4, 0(t4); addi t5, sp, 8; add t5, t5, t2; sb t4, 0(t5); addi t2, t2, 1; bltu t2, t3, 7b
    mv      a0, sp; li a1, 40; mv a2, sp
    call    mc_sha256

    mv      a0, sp; call .Lcomp_get32_le
    bnez    a0, 8f; li a0, 1
8:  sw      a0, 8(s1)               /* ctx.tag */
    sb      a0, 0(s6); srli t0, a0, 8; sb t0, 1(s6); srli t0, a0, 16; sb t0, 2(s6); srli t0, a0, 24; sb t0, 3(s6)
    li      t0, ANON_REQ_TYPE_FW_QUERY; sb t0, 4(s6)
    sb      zero, 5(s6)

    li      s7, 163840              /* max_file = 160 KB */
    lw      a0, 104(sp)             /* ota_sess */
    beqz    a0, .Loct_meta_fb
    la      t0, .Lw_comp_ota_hreq; lw t0, 0(t0)
    beqz    t0, .Loct_meta_fb
    li      a1, REQ_TYPE_OTA_INFO
    li      a2, 0; li a3, 0; mv a4, sp; li a5, 64
    jalr    ra, t0, 0
    li      t0, 26; bltu a0, t0, .Loct_meta_fb
    add     t1, sp, a0; addi t1, t1, -20
    lbu     t2, 12(t1); sb t2, 6(s6)
    lbu     t2, 13(t1); sb t2, 7(s6)
    li      t2, 0; li t3, 4
9:  addi    t4, t1, 14; add t4, t4, t2; lbu t4, 0(t4); addi t5, s6, 8; add t5, t5, t2; sb t4, 0(t5); addi t2, t2, 1; bltu t2, t3, 9b
    li      t2, 0; li t3, 12
10: add     t4, t1, t2; lbu t4, 0(t4); addi t5, s6, 12; add t5, t5, t2; sb t4, 0(t5); addi t2, t2, 1; bltu t2, t3, 10b
    addi    a0, sp, 1; call .Lcomp_get32_le
    beqz    a0, .Loct_meta_done
    bgeu    a0, s7, .Loct_meta_done
    mv      s7, a0
    j       .Loct_meta_done

.Loct_meta_fb:
    lbu     t0, NODE_OFF_BOARD_ID(s0)
    li      t1, 10; bleu t0, t1, 11f; li t0, 0
11: la      t1, .Lb_mcrs_board_map; add t1, t1, t0; lbu t0, 0(t1)
    sb      t0, 6(s6)
    li      t0, MCRS_ROLE_COMPANION; sb t0, 7(s6)

.Loct_meta_done:
    la      t0, g_comp_fw_chan; lbu t0, 0(t0); andi t0, t0, 1; ori t0, t0, 0x80
    sb      t0, 24(s6)

    la      t0, g_comp_ota_policy
    lw      t1, 12(t0); beqz t1, .Loct_no_owner
    lw      t1, 8(t0);  beqz t1, .Loct_no_owner
    li      t2, 0; li t3, 8
12: add     t4, t1, t2; lbu t4, 0(t4); addi t5, s6, 25; add t5, t5, t2; sb t4, 0(t5); addi t2, t2, 1; bltu t2, t3, 12b
.Loct_no_owner:
    sb      s7, 33(s6); srli t0, s7, 8; sb t0, 34(s6); srli t0, s7, 16; sb t0, 35(s6); srli t0, s7, 24; sb t0, 36(s6)

    sw      zero, 0(s5); sw zero, 4(s5); sw zero, 8(s5)
    addi    a0, s1, 24
    addi    a1, s5, (PKT_OFF_PAYLOAD + 33)
    mv      a2, s6
    li      a3, 37
    call    mc_encrypt_then_mac
    beqz    a0, .Loct_no_rptr

    addi    a0, a0, 33
    sh      a0, PKT_OFF_PAYLOAD_LEN(s5)
    li      t0, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    sb      t0, PKT_OFF_HEADER(s5)
    sb      zero, PKT_OFF_PATH_LEN(s5)

    lbu     t0, 0(s4)
    sb      t0, PKT_OFF_PAYLOAD(s5)
    sb      t0, 22(s1)              /* ctx.rptr_pub0 */
    addi    t1, s0, NODE_OFF_PUB_KEY
    addi    t2, s5, (PKT_OFF_PAYLOAD + 1)
    li      t3, 0; li t4, 32
13: add     t5, t1, t3; lbu t5, 0(t5); add t6, t2, t3; sb t5, 0(t6); addi t3, t3, 1; bltu t3, t4, 13b

    mv      a0, s0; mv a1, s5; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, NODE_FLAG_TX_PENDING
    or      t0, t0, t1
    sh      t0, NODE_OFF_FLAGS(s0)

    lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 0(s1)
    li      t0, 8000; sw t0, 4(s1)
    li      t0, OTA_CHK_NO_REPLY; sb t0, 21(s1)
    li      t0, 2; sb t0, 20(s1)
    li      a0, 1
    j       .Loct_epilog

.Loct_no_rptr:
    li      s2, OTA_CHK_NO_RPTR
.Loct_arm_local:
    la      t0, .Lw_comp_ota_src; lw t0, 0(t0)
    beqz    t0, 14f; sb zero, 0(t0)
14: lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 0(s1)
    li      t0, 600; sw t0, 4(s1)
    sb      s2, 21(s1)
    li      t0, 1; sb t0, 20(s1)
.Loct_ret0:
    li      a0, 0
.Loct_epilog:
    lw      s8, 136(sp); lw s7, 140(sp); lw s6, 144(sp); lw s5, 148(sp); lw s4, 152(sp)
    lw      s3, 156(sp); lw s2, 160(sp); lw s1, 164(sp); lw s0, 168(sp); lw ra, 172(sp)
    addi    sp, sp, 176
    ret
.size mc_companion_ota_check_trigger, .-mc_companion_ota_check_trigger

.globl mc_companion_ota_check_rx
.type mc_companion_ota_check_rx, @function
mc_companion_ota_check_rx:
    addi    sp, sp, -224
    sw      ra, 220(sp)
    sw      s0, 216(sp)
    sw      s1, 212(sp)
    sw      s2, 208(sp)
    sw      s3, 204(sp)

    beqz    a0, .Locr_ret0
    beqz    a1, .Locr_ret0
    la      s2, g_ota_chk_ctx
    lbu     t0, 20(s2)
    li      t1, 2
    bne     t0, t1, .Locr_ret0

    mv      s0, a0
    mv      s1, a1
    lbu     t0, PKT_OFF_HEADER(s1)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK
    li      t1, MC_PT_RESPONSE
    bne     t0, t1, .Locr_ret0

    lhu     t2, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 20; bltu t2, t0, .Locr_ret0
    li      t0, MC_MAX_PACKET_PAYLOAD; bgtu t2, t0, .Locr_ret0

    lbu     t0, PKT_OFF_PAYLOAD(s1)
    lbu     t1, NODE_OFF_PUB_KEY(s0)
    bne     t0, t1, .Locr_ret0
    lbu     t0, (PKT_OFF_PAYLOAD + 1)(s1)
    lbu     t1, 22(s2)
    bne     t0, t1, .Locr_ret0

    addi    a0, s2, 24
    mv      a1, sp
    addi    a2, s1, (PKT_OFF_PAYLOAD + 2)
    addi    a3, t2, -2
    call    mc_mac_then_decrypt
    li      t0, 5; blt a0, t0, .Locr_ret0
    mv      s3, a0                  /* dec_len */

    mv      a0, sp; call .Lcomp_get32_le
    lw      t0, 8(s2)
    bne     a0, t0, .Locr_ret0

    sb      zero, 20(s2)

    lbu     t0, 4(sp)
    beqz    t0, .Locr_ready
    li      t1, 1; beq t0, t1, .Locr_fetching
    li      t1, 2; beq t0, t1, .Locr_uptodate
    li      t1, 6; beq t0, t1, .Locr_toolarge
    li      t2, OTA_CHK_UNAVAIL
    j       .Locr_commit

.Locr_fetching:
    li      t2, OTA_CHK_FETCHING; j .Locr_commit
.Locr_uptodate:
    li      t2, OTA_CHK_UP_TO_DATE; j .Locr_commit
.Locr_toolarge:
    li      t2, OTA_CHK_TOO_LARGE; j .Locr_commit

.Locr_ready:
    li      t0, 18; blt s3, t0, .Locr_unavail
    addi    a0, sp, 5; call .Lcomp_get32_le
    li      t0, 163840; bgtu a0, t0, .Locr_toolarge

    la      t0, .Lw_comp_ota_ver; lw t0, 0(t0)
    beqz    t0, .Locr_ready_ok
    lbu     t1, 17(sp)
    addi    t2, s3, -18
    bleu    t1, t2, 1f; mv t1, t2
1:  li      t2, 31; bleu t1, t2, 2f; mv t1, t2
2:  addi    t3, sp, 18; li t4, 0
3:  bgeu    t4, t1, 4f
    add     t5, t3, t4; lbu t5, 0(t5); add t6, t0, t4; sb t5, 0(t6)
    addi    t4, t4, 1; j 3b
4:  add     t6, t0, t4; sb zero, 0(t6)
.Locr_ready_ok:
    li      t2, OTA_CHK_AVAILABLE; j .Locr_commit
.Locr_unavail:
    li      t2, OTA_CHK_UNAVAIL

.Locr_commit:
    la      t0, g_ui_ota_chk; sb t2, 0(t0)
    la      t0, g_comp_screen_dirty; li t1, 1; sb t1, 0(t0)
    li      a0, 1
    j       .Locr_epilog
.Locr_ret0:
    li      a0, 0
.Locr_epilog:
    lw      s3, 204(sp); lw s2, 208(sp); lw s1, 212(sp); lw s0, 216(sp); lw ra, 220(sp)
    addi    sp, sp, 224
    ret
.size mc_companion_ota_check_rx, .-mc_companion_ota_check_rx
