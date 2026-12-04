/* ============================================================================
 * Public Render Entrypoints:
 *   mc_ui_render(UiState *ui=a0, const NodeState *node=a1, u8 *fb1024=a2) -> lit
 *   mc_ui_render_surface(ui=a0, node=a1, now_ms=a2, buf=a3, mode_and_band=a4) -> lit
 *   mc_ui_render_last_band(mode=a0, band_y0=a1, band_h=a2, buf=a3) -> lit
 * ============================================================================ */
.globl mc_ui_render_last_band
.type mc_ui_render_last_band, @function
mc_ui_render_last_band:
    andi    t0, a0, 0xFF
    slli    t1, a1, 8;  or t0, t0, t1
    slli    t1, a2, 20; or a4, t0, t1
    la      t0, g_ui_last_st;   lw a0, 0(t0)
    la      t0, g_ui_last_node; lw a1, 0(t0)
    la      t0, g_ui_last_ms;   lw a2, 0(t0)
    j       mc_ui_render_surface
.size mc_ui_render_last_band, .-mc_ui_render_last_band

.globl mc_ui_render
.type mc_ui_render, @function
mc_ui_render:
    beqz    a0, .Lsrf_ret0
    mv      a3, a2                      /* fb1024 */
    lw      a2, UI_LAST_NOW(a0)         /* now_ms */
    la      t0, g_ui_last_st;   sw a0, 0(t0)
    la      t0, g_ui_last_node; sw a1, 0(t0)
    la      t0, g_ui_last_ms;   sw a2, 0(t0)
    li      a4, 0                       /* mode 0: 128x64 OLED */
    j       mc_ui_render_surface
.Lsrf_ret0:
    li      a0, 0; ret
.size mc_ui_render, .-mc_ui_render

/* Register map: s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0). */
.globl mc_ui_render_surface
.type mc_ui_render_surface, @function
mc_ui_render_surface:
    /* Stack layout (224B, 16B aligned):
     *   [sp+0..31]    CvCtx (32B) -> s5 = sp
     *   [sp+32..79]   str_buf1 (48B)
     *   [sp+80..127]  str_buf2 (48B)
     *   [sp+128]      ota_state
     *   [sp+132]      msg_from / done_tmp
     *   [sp+136]      msg_text / total_tmp
     *   [sp+140]      scratch / msg_ts / ver_ptr
     *   [sp+144]      unread_u32 (0..9999)
     *   [sp+176..220] saved s0..s10, ra
     */
    addi    sp, sp, -224
    sw      ra, 220(sp); sw s0, 216(sp); sw s1, 212(sp); sw s2, 208(sp)
    sw      s3, 204(sp); sw s4, 200(sp); sw s5, 196(sp); sw s6, 192(sp)
    sw      s7, 188(sp); sw s8, 184(sp); sw s9, 180(sp); sw s10, 176(sp)

    beqz    a0, .Lsrf_dark
    beqz    a1, .Lsrf_dark
    beqz    a3, .Lsrf_dark

    mv      s0, a0                      /* ui */
    mv      s1, a1                      /* node */
    mv      s2, a2                      /* now_ms */
    mv      s3, a3                      /* buf */
    mv      s4, a4                      /* mode_and_band */
    mv      s5, sp                      /* &ctx */

    li      t1, 0; la t0, .Lw_ota_state; lw t0, 0(t0); beqz t0, 1f; lbu t1, 0(t0)
    li      t2, OTA_UI_PROMPT; bne t1, t2, 1f
    la      t0, .Lw_ota_decision; lw t0, 0(t0); beqz t0, 1f
    lbu     t2, 0(t0); li t3, OTA_DECISION_ACCEPT; bne t2, t3, 1f
    li      t1, OTA_UI_RECEIVING
1:  sw      t1, 128(sp)

    sw      s3, CV_BUF(s5)
    andi    t0, s4, 0xFF
    sb      t0, CV_MODE(s5)
    li      t1, 1; sb t1, CV_SCALE(s5)

    li      t1, 1; beq t0, t1, .Lsrf_m1
    li      t1, 2; beq t0, t1, .Lsrf_m2
    li      t1, 3; beq t0, t1, .Lsrf_m3
    li      t1, 4; beq t0, t1, .Lsrf_m4
    li      t1, 128; li t2, 64; li t3, 0; j .Lsrf_gm
.Lsrf_m1:
    li      t1, 160; li t2, 80; li t3, 320; j .Lsrf_gm
.Lsrf_m2:
    li      t1, 240; li t2, 135; li t3, 480; j .Lsrf_gm
.Lsrf_m3:
    li      t1, 200; li t2, 200; li t3, 25; j .Lsrf_gm
.Lsrf_m4:
    li      t1, 250; li t2, 122; li t3, 32
.Lsrf_gm:
    sh      t1, CV_W(s5); sh t1, CV_XMAX(s5); sh t2, CV_H(s5); sh t3, CV_STRIDE(s5)

    srli    t4, s4, 8;  li t6, 0xFFF; and t4, t4, t6    /* band_y0 */
    srli    t5, s4, 20; and t5, t5, t6                  /* band_h */
    bnez    t5, 2f; mv t5, t2
2:  add     t6, t4, t5
    bleu    t6, t2, 3f; mv t6, t2
3:  sh      t4, CV_BY0(s5); sh t6, CV_BY1(s5)
    sub     t5, t6, t4

    /* Clear buffer */
    bnez    t0, .Lsrf_cl_lin
    mv      t1, s3; li t2, 256
4:  sw      zero, 0(t1); addi t1, t1, 4; addi t2, t2, -1; bnez t2, 4b
    j       .Lsrf_chk
.Lsrf_cl_lin:
    li      t6, 3; bgeu t0, t6, .Lsrf_cl_epd
    mul     t2, t5, t3; mv t1, s3
5:  blez    t2, .Lsrf_chk; sb zero, 0(t1); addi t1, t1, 1; addi t2, t2, -1; j 5b
.Lsrf_cl_epd:
    mul     t2, t5, t3; mv t1, s3; li t4, 0xFF
6:  blez    t2, .Lsrf_chk; sb t4, 0(t1); addi t1, t1, 1; addi t2, t2, -1; j 6b

.Lsrf_chk:
    la      t0, .Lw_ble_active; lw t0, 0(t0); beqz t0, 7f
    lw      t0, 0(t0); bnez t0, .Lsrf_lit
7:  lw      t0, 128(sp); bnez t0, .Lsrf_lit

    lbu     t0, UI_SCREEN_MODE(s0)
    li      t1, 2; beq t0, t1, .Lsrf_dark
    li      t1, 1; bne t0, t1, 8f
    lbu     t1, UI_MANUAL_OFF(s0); bnez t1, .Lsrf_dark
    lw      t1, UI_LIT_UNTIL(s0)
    beqz    t1, .Lsrf_lit
    bltu    s2, t1, .Lsrf_lit
    li      t1, 1; sb t1, UI_MANUAL_OFF(s0)
    j       .Lsrf_dark
8:  lw      t1, UI_LIT_UNTIL(s0)
    beqz    t1, .Lsrf_lit               /* RV32 fresh-boot lit convention when lit_until==0 */
    bgeu    s2, t1, .Lsrf_dark

.Lsrf_lit:
    lbu     s6, UI_PAGE_IDX(s0)         /* s6 = page_idx */
    lw      t0, 128(sp); bnez t0, 9f
    lbu     t0, UI_ALERT_CODE(s0); li t1, 0xFE; beq t0, t1, 9f
    beqz    s6, 9f
    la      t0, g_rv_last_press_ms; lw t0, 0(t0)
    bleu    s2, t0, 9f
    sub     t0, s2, t0; li t1, UI_HOME_AFTER_MS
    bltu    t0, t1, 9f
    li      s6, 0; sb zero, UI_PAGE_IDX(s0)
9:
    /* Role: check UI_ROLE(ui) first (for RV32 test_rs_ext.S!), fallback node->role */
    lbu     t0, UI_ROLE(s0)
    bnez    t0, 10f
    lbu     t0, NODE_OFF_ROLE(s1)
10: li      s7, 0                       /* s7 = is_comp */
    li      t1, MC_ADV_TYPE_CHAT
    bne     t0, t1, 11f; li s7, 1
11: li      s8, UI_RPTR_PAGES           /* s8 = page_cnt */
    beqz    s7, 12f; li s8, UI_COMP_PAGES
12:
    la      t0, .Lw_ble_active; lw t0, 0(t0); beqz t0, 13f
    lw      t0, 0(t0); beqz t0, 13f
    li      s6, UI_PAGE_BLE_PIN; j .Lsrf_pal
13: lw      t0, 128(sp)
    li      t1, OTA_UI_PROMPT; bne t0, t1, 14f
    li      s6, UI_PAGE_OTA_PROMPT; j .Lsrf_pal
14: bnez    t0, .Lsrf_fota
    lbu     t0, UI_ALERT_CODE(s0); li t1, 0xFE; beq t0, t1, .Lsrf_fota
    bltu    s6, s8, .Lsrf_pal; li s6, 0; j .Lsrf_pal
.Lsrf_fota:
    li      s6, UI_PAGE_OTA_STATUS

.Lsrf_pal:
    /* Sync Companion unread count (0..9999) from g_ui_msg_count vs g_ui_msg_seen */
    lbu     t1, UI_UNREAD(s0)
    sw      t1, 144(sp)
    beqz    s7, .Lsrf_pal_go
    la      t0, .Lw_msg_count
    lw      t0, 0(t0)
    beqz    t0, .Lsrf_pal_go
    lw      t1, 0(t0)
    la      t2, .Lw_msg_seen
    lw      t2, 0(t2)
    lw      t3, 0(t2)
    bleu    t3, t1, 1f
    li      t3, 0
1:  li      t4, 1
    bne     s6, t4, 2f
    mv      t3, t1
2:  sw      t3, 0(t2)
    sub     t1, t1, t3
    li      t4, 9999
    bleu    t1, t4, 3f
    mv      t1, t4
3:  sw      t1, 144(sp)
    li      t4, 255
    bleu    t1, t4, 4f
    mv      t1, t4
4:  sb      t1, UI_UNREAD(s0)
.Lsrf_pal_go:
    lbu     t0, CV_MODE(s5)
    li      t1, 1; bltu t0, t1, .Lsrf_p1b
    li      t1, 2; bgtu t0, t1, .Lsrf_p1b

    li      t1, COL_TFT_FG;     sh t1, CV_FG(s5)
    li      t1, COL_TFT_BG;     sh t1, CV_BG(s5)
    li      t1, COL_TFT_DIM;    sh t1, CV_DIM(s5)
    li      t1, COL_TFT_CARDBG; sh t1, CV_CARDBG(s5)
    li      t1, COL_TFT_CARDBD; sh t1, CV_CARDBD(s5)
    li      t1, COL_TFT_RPTR; beqz s7, 15f; li t1, COL_TFT_COMP
15: li      t2, UI_PAGE_OTA_STATUS; beq s6, t2, 16f
    li      t2, UI_PAGE_OTA_PROMPT; bne s6, t2, 17f
16: li      t1, COL_TFT_AMBER
    lw      t2, 128(sp); li t3, OTA_UI_ERROR; bne t2, t3, 17f; li t1, COL_TFT_RED
17: sh      t1, CV_ACC(s5)

    mv      a0, s5; li a1, 0; li a2, 0; lhu a3, CV_W(s5); lhu a4, CV_H(s5); li a5, COL_TFT_BG
    call    _cv_fill_rect
    j       .Lsrf_route

.Lsrf_p1b:
    li      t1, 1
    sh      t1, CV_FG(s5); sh zero, CV_BG(s5); sh t1, CV_ACC(s5)
    sh      t1, CV_DIM(s5); sh zero, CV_CARDBG(s5); sh t1, CV_CARDBD(s5)

.Lsrf_route:
    lbu     t0, CV_MODE(s5)
    beqz    t0, .Llay_oled128
    li      t1, 1; beq t0, t1, .Llay_tft160
    j       .Llay_large

/* ============================================================================
 * LAYOUT A: Monochrome OLED 128x64 (mode 0)
 * ============================================================================ */
.Llay_oled128:
    lhu     s9, NODE_OFF_BATT_MV(s1)
    beqz    s7, 1f
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 1f
    li      a1, 120; beqz s9, 11f; li a1, 90
11: mv      a0, s5; li a2, 0; li a3, 0; call _cv_icon_ble
1:  beqz    s9, 2f
    addi    a0, sp, 32; mv a1, s9; li a2, 0; call _fmt_volts
    mv      a0, s5; li a1, 127; li a2, 2; addi a3, sp, 32; li a4, 1; call _cv_right_col
2:  mv      a0, s1; mv a1, s7; mv a2, s6; call _resolve_title
    mv      a3, a0
    li      t0, 96
    beqz    s7, 3f
    li      t1, UI_PAGE_OTA_STATUS; bgeu s6, t1, 3f
    li      t0, 88
3:  bnez    s9, 31f; addi t0, t0, 28
31: sh      t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 1; li a2, 2; call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)

    mv      a0, s5; li a1, 0; li a2, 128; li a3, 10; li a4, 1; call _cv_hline
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 4f
    slli    a1, s6, 7; divu a1, a1, s8
    addi    a2, s6, 1; slli a2, a2, 7; divu a2, a2, s8
    mv      a0, s5; li a3, 11; li a4, 1; call _cv_hline
4:
    li      t0, UI_PAGE_OTA_PROMPT; beq s6, t0, .Loled_ota_prompt
    li      t0, UI_PAGE_BLE_PIN;    beq s6, t0, .Loled_ble_pin
    li      t0, UI_PAGE_OTA_STATUS; beq s6, t0, .Loled_ota_status
    beqz    s7, .Loled_rptr
    beqz    s6, .Loled_cp0
    li      t0, 1; beq s6, t0, .Loled_cp1
    li      t0, 2; beq s6, t0, .Loled_nb
    li      t0, 3; beq s6, t0, .Loled_radio
    li      t0, 4; beq s6, t0, .Loled_gps
    li      t0, UI_PAGE_COMP_OTA; beq s6, t0, .Loled_cp_ota
    j       .Loled_adv

.Loled_cp0:
    la      t0, .Lw_show_clk
    lw      t0, 0(t0)
    beqz    t0, .Loled_cp0_nc
    lbu     t0, 0(t0)
    beqz    t0, .Loled_cp0_nc

    addi    a0, sp, 32
    mv      a1, s1
    call    _ui_fmt_home_clock
    lw      s9, 144(sp)                 /* unread (0..9999) */
    bnez    s9, .Loled_cp0_cm

    /* No unread messages: draw larger 4x clock centered in body */
    li      t0, 4
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    li      a1, 64
    li      a2, 24
    addi    a3, sp, 32
    li      a4, 1
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Loled_dots

.Loled_cp0_cm:
    li      t0, 2
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    li      a1, 64
    li      a2, 19
    addi    a3, sp, 32
    li      a4, 1
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)

    addi    a0, sp, 80
    mv      a1, s9
    call    _fmt_u32_p
    addi    a0, sp, 80
    li      a1, 2
    call    _cv_utf8_width
    addi    t0, a0, 26                  /* env_w(20) + gap(6) + num_w */
    li      t1, 128
    sub     s10, t1, t0
    srli    s10, s10, 1                 /* x0 = (128 - total_w) >> 1 */

    mv      a0, s5
    mv      a1, s10
    li      a2, 41
    li      a3, 20
    li      a4, 14
    mv      a5, s9
    call    _cv_icon_env

    li      t0, 2
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    addi    a1, s10, 26
    li      a2, 41
    addi    a3, sp, 80
    call    _cv_text_fg
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Loled_dots

.Loled_cp0_nc:
    lw      s9, 144(sp)                 /* unread (0..9999) */
    addi    a0, sp, 32
    mv      a1, s9
    call    _fmt_u32_p
    addi    a0, sp, 32
    li      a1, 2
    call    _cv_utf8_width
    addi    t0, a0, 32                  /* env_w(24) + gap(8) + num_w */
    li      t1, 128
    sub     s10, t1, t0
    srli    s10, s10, 1                 /* x0 = (128 - total_w) >> 1 */

    mv      a0, s5
    mv      a1, s10
    li      a2, 27
    li      a3, 24
    li      a4, 16
    mv      a5, s9
    call    _cv_icon_env

    li      t0, 2
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    addi    a1, s10, 32
    li      a2, 28
    addi    a3, sp, 32
    call    _cv_text_fg
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Loled_dots

.Loled_cp1:
    li      a0, 0; addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_get_msg
    beqz    a0, .Loled_msg_emp
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; li a1, 126; li a2, 15; addi a3, sp, 80; li a4, 1; call _cv_right_col
    li      t0, 98; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 2; li a2, 15; lw a3, 132(sp); call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 0; li a2, 27; li a3, 2; li a4, 22; li a5, 1; call _cv_fill_rect
    mv      a0, s5; li a1, 5; li a2, 27; li a3, 122; li a4, (12 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped
    j       .Loled_dots
.Loled_msg_emp:
    mv      a0, s5; li a1, 55; li a2, 18; li a3, 18; li a4, 12; li a5, 0; call _cv_icon_env
    mv      a0, s5; li a1, 64; li a2, 37; la a3, .Ls_no_msgs; li a4, 1; call _cv_center_col
    j       .Loled_dots

.Loled_nb:
    lw      s9, NODE_OFF_NEIGHBOR_COUNT(s1)
    bnez    s9, 1f
    mv      a0, s5; li a1, 64; li a2, 31; la a3, .Ls_pusto; li a4, 1; call _cv_center_col
    j       .Loled_dots
1:  li      t0, 3; bleu s9, t0, 2f; mv s9, t0
2:  li      s10, 0
3:  bgeu    s10, s9, .Loled_dots
    mv      a0, s1; mv a1, s10; addi a2, sp, 32; addi a3, sp, 80; li a4, 0; call _fmt_nbr_entry
    li      t0, 12; mul a3, s10, t0; addi a3, a3, 16
    mv      a0, s5; li a1, 2; li a2, 126; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    addi    s10, s10, 1; j 3b

.Loled_radio:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz
    la      a1, .Ls_sp_mhz; call _fmt_cstr
    addi    a0, sp, 80; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p
    la      a1, .Ls_sp_dbm; call _fmt_cstr
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 15; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr
    lw      a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    la      a1, .Ls_dot_cr; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 27; addi a3, sp, 32; call _cv_text_fg

    addi    a0, sp, 32; mv a1, s1; li a2, 0; call _fmt_rssi_lbl
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    li      a1, '/'; call _fmt_chr; lw a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 39; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Loled_dots

.Loled_gps:
    mv      a0, s5; li a1, 1; li a2, 15; li a3, 10; call _cv_sat
    mv      a0, s1; addi a1, sp, 80; call _ui_gps_info
    mv      s9, a0
    mv      a0, s5; li a1, 15; li a2, 17; addi a3, sp, 80; call _cv_text_fg
    li      t0, 1; beq s9, t0, 1f
    li      t0, 2; beq s9, t0, 2f
    mv      a0, s5; li a1, 1; li a2, 31; la a3, .Ls_gps_wait; call _cv_text_fg; j 3f
2:  mv      a0, s5; li a1, 1; li a2, 31; la a3, .Ls_gps_pwr_off; call _cv_text_fg
    mv      a0, s5; li a1, 0; li a2, 49; li a3, 13; la a4, .Ls_act_gps_on; call _cv_hold_pill
    j       .Lsrf_ok
1:  addi    a0, sp, 32; lw a1, NODE_OFF_LAT(s1); call _fmt_udeg
    li      a1, ','; call _fmt_chr; li a1, ' '; call _fmt_chr
    lw      a1, NODE_OFF_LON(s1); call _fmt_udeg
    mv      a0, s5; li a1, 1; li a2, 31; addi a3, sp, 32; call _cv_text_fg
3:  mv      a0, s5; li a1, 0; li a2, 49; li a3, 13; la a4, .Ls_act_gps; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_cp_ota:
    lw      t0, 128(sp); bnez t0, .Loled_ota_status
    la      t0, .Lw_ota_total; lw t0, 0(t0); beqz t0, 1f
    lw      t0, 0(t0); bnez t0, .Loled_ota_status
1:  addi    a0, sp, 32; addi a1, sp, 36; addi a2, sp, 40; call _ui_ota_chk_info
    sw      a0, 44(sp)
    mv      a0, s5; li a1, 1; li a2, 16; lw a3, 32(sp); call _cv_text_fg
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 30; lw a4, 36(sp); lw a5, 40(sp); call _cv_kv_row
    lw      t0, 44(sp); beqz t0, .Lsrf_ok
    mv      a0, s5; li a1, 0; li a2, 49; li a3, 13; la a4, .Ls_act_ota_chk; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_adv:
    mv      a0, s5; li a1, 16; li a2, 25; li a3, 10; li a4, 0; call _cv_icon_beacon
    mv      a0, s5; li a1, 34; li a2, 17; la a3, .Ls_adv_local; call _cv_text_fg
    call    _ui_adv_comp_sub
    mv      a3, a0; mv a0, s5; li a1, 34; li a2, 29; call _cv_text_fg
    mv      a0, s5; li a1, 0;  li a2, 49; li a3, 13; la a4, .Ls_act_send; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_rptr:
    beqz    s6, .Loled_rp0
    li      t0, 1; beq s6, t0, .Loled_nb
    li      t0, 2; beq s6, t0, .Loled_rp2
    li      t0, 3; beq s6, t0, .Loled_rp3
    j       .Loled_rp4

.Loled_rp0:
    addi    a0, sp, 80; la a1, .Ls_id_pfx; call _fmt_cstr
    addi    a1, s1, NODE_OFF_PUB_KEY; li a2, 2; call _fmt_hex
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 16; la a4, .Ls_lbl_id; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_UPTIME_MS(s1); call _fmt_uptime
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 29; la a4, .Ls_lbl_up; addi a5, sp, 80; call _cv_kv_row
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 42; la a4, .Ls_lbl_fw; la a5, .Ls_fw_passport; call _cv_kv_row
    j       .Loled_dots

.Loled_rp2:
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 15; la a4, .Ls_lbl_rx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 26; la a4, .Ls_lbl_tx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_FWD_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 37; la a4, .Ls_lbl_fwd; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_ERR_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 48; la a4, .Ls_lbl_crc; addi a5, sp, 80; call _cv_kv_row
    j       .Loled_dots

.Loled_rp3:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 1; li a2, 15; addi a3, sp, 32; call _cv_text_fg
    mv      s9, a0
    li      t0, 1; sb t0, CV_SCALE(s5)
    mv      a0, s5; addi a1, s9, 3; li a2, 21; la a3, .Ls_mhz; call _cv_text_fg

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_cr; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr
    lw      a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    mv      a0, s5; li a1, 1; li a2, 33; addi a3, sp, 32; call _cv_text_fg

    addi    a0, sp, 32; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p
    la      a1, .Ls_sp_dbm; call _fmt_cstr
    addi    a0, sp, 80; li a1, 1; call _fmt_noise
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 45; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Loled_dots

.Loled_rp4:
    addi    a0, sp, 80; mv a1, s1; call _fmt_powersave_val
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 16; la a4, .Ls_lbl_powersave; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; call _fmt_duty_val
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 30; la a4, .Ls_lbl_duty; addi a5, sp, 80; call _cv_kv_row
    mv      a0, s5; li a1, 0; li a2, 49; li a3, 13; la a4, .Ls_act_ble_win; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_prompt:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    li      t0, 88; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 1; li a2, 15; lw a3, 140(sp); call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)

    la      t0, .Lw_ota_src; lw a3, 0(t0); beqz a3, 1f
    lbu     t0, 0(a3); beqz t0, 1f
    mv      a0, s5; li a1, 127; li a2, 15; li a4, 1; call _cv_right_col
1:  mv      a0, s5; li a1, 1; li a2, 28; la a3, .Ls_ota_cancel_s; call _cv_text_fg
    lw      a1, 136(sp); beqz a1, 2f
    addi    a0, sp, 80; srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    mv      a0, s5; li a1, 127; li a2, 28; addi a3, sp, 80; li a4, 1; call _cv_right_col
2:  mv      a0, s5; li a1, 12; li a2, 44; li a3, 14; la a4, .Ls_ota_accept_s; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_status:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    mv      s9, a0
    addi    a0, sp, 80; lw a1, 128(sp); lw a2, 132(sp); lw a3, 136(sp); call _fmt_ota_right
    mv      a0, s5; li a1, 127; li a2, 15; addi a3, sp, 80; li a4, 1; call _cv_right_col
    li      t0, 96; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 1; li a2, 15; mv a3, s9; call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 0; li a2, 28; li a3, 128; li a4, 12; lw a5, 132(sp); lw a6, 136(sp); call _cv_progress
    addi    a0, sp, 32; lw a1, 132(sp); srli a1, a1, 10; call _fmt_u32_p
    la      a1, .Ls_sl_sp; call _fmt_cstr
    lw      a1, 136(sp); srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 46; addi a4, sp, 32; lw a5, 140(sp); call _cv_kv_row
    j       .Lsrf_ok

.Loled_ble_pin:
    mv      a0, s5; li a1, 6; li a2, 18; li a3, 1; call _cv_icon_ble
    mv      a0, s5; li a1, 26; li a2, 17; la a3, .Ls_ble_enter; call _cv_text_fg
    addi    a0, sp, 32; call _fmt_ble_pin6
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 26; li a2, 32; addi a3, sp, 32; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Lsrf_ok

.Loled_dots:
    j       .Lsrf_ok

/* ============================================================================
 * LAYOUT B: Full-Bleed 160x80 RGB565 IPS TFT (mode 1: Heltec T096)
 * ============================================================================ */
.Llay_tft160:
    mv      a0, s5; li a1, 0; li a2, 0; li a3, 160; li a4, 14; li a5, COL_TFT_HDR; call _cv_fill_rect
    mv      a0, s5; li a1, 0; li a2, 160; li a3, 14; li a4, COL_TFT_CARDBD; call _cv_hline

    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 1f
    li      t0, 160; mul s9, s6, t0; divu s9, s9, s8
    addi    s10, s6, 1; mul s10, s10, t0; divu s10, s10, s8; j 2f
1:  li      s9, 0; li s10, 160
2:  mv      a0, s5; mv a1, s9; mv a2, s10; li a3, 14; lhu a4, CV_ACC(s5); call _cv_hline
    mv      a0, s5; mv a1, s9; mv a2, s10; li a3, 15; lhu a4, CV_ACC(s5); call _cv_hline

    lhu     s9, NODE_OFF_BATT_MV(s1)
    beqz    s7, 3f
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 3f
    li      a1, 149; beqz s9, 31f; li a1, 118
31: mv      a0, s5; li a2, 2; li a3, 0; call _cv_icon_ble
3:  beqz    s9, 4f
    addi    a0, sp, 32; mv a1, s9; li a2, 0; call _fmt_volts
    mv      a0, s5; li a1, 156; li a2, 3; addi a3, sp, 32; lhu a4, CV_FG(s5); call _cv_right_col
4:  mv      a0, s1; mv a1, s7; mv a2, s6; call _resolve_title
    mv      a3, a0
    li      t0, 124; beqz s7, 5f
    li      t1, UI_PAGE_OTA_STATUS; bgeu s6, t1, 5f
    li      t0, 115
5:  bnez    s9, 51f; addi t0, t0, 28
51: sh      t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 4; li a2, 3; call _cv_text_fg
    li      t0, 160; sh t0, CV_XMAX(s5)

    li      t0, UI_PAGE_OTA_PROMPT; beq s6, t0, .Lt160_ota_prompt
    li      t0, UI_PAGE_BLE_PIN;    beq s6, t0, .Lt160_ble_pin
    li      t0, UI_PAGE_OTA_STATUS; beq s6, t0, .Lt160_ota_status
    beqz    s7, .Lt160_rptr
    beqz    s6, .Lt160_cp0
    li      t0, 1; beq s6, t0, .Lt160_cp1
    li      t0, 2; beq s6, t0, .Lt160_nb
    li      t0, 3; beq s6, t0, .Lt160_radio
    li      t0, 4; beq s6, t0, .Lt160_gps
    li      t0, UI_PAGE_COMP_OTA; beq s6, t0, .Lt160_cp_ota
    j       .Lt160_adv

.Lt160_cp0:
    addi    a0, sp, 32
    mv      a1, s1
    call    _ui_fmt_home_clock
    lw      s9, 144(sp)                 /* unread (0..9999) */
    bnez    s9, .Lt160_cp0_msg

    /* No unread messages: draw larger 5x clock centered in body (y=16..79) */
    li      t0, 5
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    li      a1, 80
    li      a2, 30
    addi    a3, sp, 32
    lhu     a4, CV_FG(s5)
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Lt160_dots

.Lt160_cp0_msg:
    li      t0, 3
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    li      a1, 80
    li      a2, 24
    addi    a3, sp, 32
    lhu     a4, CV_FG(s5)
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)

    addi    a0, sp, 80
    mv      a1, s9
    call    _fmt_u32_p
    addi    a0, sp, 80
    li      a1, 2
    call    _cv_utf8_width
    addi    t0, a0, 29                  /* env_w(22) + gap(7) + num_w */
    li      t1, 160
    sub     s10, t1, t0
    srli    s10, s10, 1                 /* x0 = (160 - total_w) >> 1 */

    mv      a0, s5
    mv      a1, s10
    li      a2, 54
    li      a3, 22
    li      a4, 15
    mv      a5, s9
    call    _cv_icon_env

    li      t0, 2
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    addi    a1, s10, 29
    li      a2, 55
    addi    a3, sp, 80
    lhu     a4, CV_ACC(s5)
    call    _cv_text_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Lt160_dots

.Lt160_cp1:
    li      a0, 0; addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_get_msg
    beqz    a0, .Lt160_msg_emp
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; li a1, 150; li a2, 23; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    li      t0, 118; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 23; lw a3, 132(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 160; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 9; li a2, 36; li a3, 2; li a4, 24; lhu a5, CV_ACC(s5); call _cv_fill_rect
    mv      a0, s5; li a1, 15; li a2, 37; li a3, 136; li a4, (13 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped
    j       .Lt160_dots
.Lt160_msg_emp:
    mv      a0, s5; li a1, 69; li a2, 26; li a3, 22; li a4, 14; li a5, 0; call _cv_icon_env
    mv      a0, s5; li a1, 80; li a2, 48; la a3, .Ls_no_msgs; lhu a4, CV_DIM(s5); call _cv_center_col
    j       .Lt160_dots

.Lt160_nb:
    lw      s9, NODE_OFF_NEIGHBOR_COUNT(s1)
    bnez    s9, 1f
    mv      a0, s5; li a1, 80; li a2, 40; la a3, .Ls_pusto; lhu a4, CV_DIM(s5); call _cv_center_col
    j       .Lt160_dots
1:  li      t0, 3; bleu s9, t0, 2f; mv s9, t0
2:  li      s10, 0
3:  bgeu    s10, s9, .Lt160_dots
    mv      a0, s1; mv a1, s10; addi a2, sp, 32; addi a3, sp, 80; li a4, 1; call _fmt_nbr_entry
    li      t0, 15; mul a3, s10, t0; addi a3, a3, 23
    mv      a0, s5; li a1, 10; li a2, 150; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    addi    s10, s10, 1; j 3b

.Lt160_radio:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz
    la      a1, .Ls_sp_mhz; call _fmt_cstr
    addi    a0, sp, 80; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p
    la      a1, .Ls_sp_dbm; call _fmt_cstr
    mv      a0, s5; li a1, 10; li a2, 23; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    mv      a0, s5; li a1, 150; li a2, 23; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr; lw a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    la      a1, .Ls_dot_cr; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 10; li a2, 38; addi a3, sp, 32; call _cv_text_fg

    addi    a0, sp, 32; mv a1, s1; li a2, 1; call _fmt_rssi_lbl
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    li      a1, '/'; call _fmt_chr; lw a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 53; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Lt160_dots

.Lt160_gps:
    mv      a0, s5; li a1, 10; li a2, 23; li a3, 11; call _cv_sat
    mv      a0, s1; addi a1, sp, 80; call _ui_gps_info
    mv      s9, a0
    mv      a0, s5; li a1, 26; li a2, 25; addi a3, sp, 80; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; beq s9, t0, 1f
    li      t0, 2; beq s9, t0, 2f
    mv      a0, s5; li a1, 10; li a2, 38; la a3, .Ls_gps_wait; lhu a4, CV_DIM(s5); call _cv_text_col; j 3f
2:  mv      a0, s5; li a1, 10; li a2, 38; la a3, .Ls_gps_pwr_off; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 10; li a2, 52; li a3, 13; la a4, .Ls_act_gps_on; call _cv_hold_pill
    j       .Lt160_dots
1:  addi    a0, sp, 32; lw a1, NODE_OFF_LAT(s1); call _fmt_udeg
    li      a1, ' '; call _fmt_chr; lw a1, NODE_OFF_LON(s1); call _fmt_udeg
    mv      a0, s5; li a1, 10; li a2, 38; addi a3, sp, 32; call _cv_text_fg
3:  mv      a0, s5; li a1, 10; li a2, 52; li a3, 13; la a4, .Ls_act_gps; call _cv_hold_pill
    j       .Lt160_dots

.Lt160_cp_ota:
    lw      t0, 128(sp); bnez t0, .Lt160_ota_status
    la      t0, .Lw_ota_total; lw t0, 0(t0); beqz t0, 1f
    lw      t0, 0(t0); bnez t0, .Lt160_ota_status
1:  addi    a0, sp, 32; addi a1, sp, 36; addi a2, sp, 40; call _ui_ota_chk_info
    sw      a0, 44(sp)
    mv      a0, s5; li a1, 10; li a2, 23; lw a3, 32(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 38; lw a4, 36(sp); lw a5, 40(sp); call _cv_kv_row
    lw      t0, 44(sp); beqz t0, .Lt160_dots
    mv      a0, s5; li a1, 10; li a2, 52; li a3, 13; la a4, .Ls_act_ota_chk; call _cv_hold_pill
    j       .Lt160_dots

.Lt160_adv:
    xori    a4, s7, 1; mv a0, s5; li a1, 26; li a2, 33; li a3, 11; call _cv_icon_beacon
    mv      a0, s5; li a1, 48; li a2, 24; la a3, .Ls_adv_local; call _cv_text_fg
    call    _ui_adv_comp_sub
    mv      a3, a0; mv a0, s5; li a1, 48; li a2, 36; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 48; li a2, 51; li a3, 13; la a4, .Ls_act_send; call _cv_hold_pill
    j       .Lt160_dots

.Lt160_rptr:
    beqz    s6, .Lt160_rp0
    li      t0, 1; beq s6, t0, .Lt160_nb
    li      t0, 2; beq s6, t0, .Lt160_rp2
    li      t0, 3; beq s6, t0, .Lt160_rp3
    j       .Lt160_rp4

.Lt160_rp0:
    mv      a0, s5; li a1, 10; li a2, 23; la a3, .Ls_lbl_id; lhu a4, CV_DIM(s5); call _cv_text_col
    addi    a0, sp, 80; la a1, .Ls_id_pfx; call _fmt_cstr
    addi    a1, s1, NODE_OFF_PUB_KEY; li a2, 2; call _fmt_hex
    mv      a0, s5; li a1, 150; li a2, 23; addi a3, sp, 80; lhu a4, CV_ACC(s5); call _cv_right_col
    addi    a0, sp, 80; lw a1, NODE_OFF_UPTIME_MS(s1); call _fmt_uptime
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 38; la a4, .Ls_lbl_up; addi a5, sp, 80; call _cv_kv_row
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 53; la a4, .Ls_lbl_fw; la a5, .Ls_fw_passport; call _cv_kv_row
    j       .Lt160_dots

.Lt160_rp2:
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 10; li a2, 76; li a3, 23; la a4, .Ls_lbl_rx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 84; li a2, 150; li a3, 23; la a4, .Ls_lbl_tx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_FWD_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 10; li a2, 76; li a3, 38; la a4, .Ls_lbl_fwd; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_ERR_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 84; li a2, 150; li a3, 38; la a4, .Ls_lbl_crc; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; call _fmt_airtime_val
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 53; la a4, .Ls_lbl_air; addi a5, sp, 80; call _cv_kv_row
    j       .Lt160_dots

.Lt160_rp3:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 10; li a2, 22; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    mv      s9, a0; li t0, 1; sb t0, CV_SCALE(s5)
    mv      a0, s5; addi a1, s9, 4; li a2, 28; la a3, .Ls_mhz; call _cv_text_fg

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_cr; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr; lw a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    mv      a0, s5; li a1, 10; li a2, 40; addi a3, sp, 32; call _cv_text_fg

    addi    a0, sp, 32; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p; la a1, .Ls_sp_dbm; call _fmt_cstr
    addi    a0, sp, 80; li a1, 1; call _fmt_noise
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 54; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Lt160_dots

.Lt160_rp4:
    addi    a0, sp, 80; mv a1, s1; call _fmt_powersave_val
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 23; la a4, .Ls_lbl_powersave; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; call _fmt_duty_val
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 37; la a4, .Ls_lbl_duty; addi a5, sp, 80; call _cv_kv_row
    mv      a0, s5; li a1, 10; li a2, 52; li a3, 13; la a4, .Ls_act_ble_win; call _cv_hold_pill
    j       .Lt160_dots

.Lt160_ota_prompt:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    addi    a0, sp, 80; sb zero, 0(a0)
    la      t0, .Lw_ota_src; lw a1, 0(t0); beqz a1, 1f
    lbu     t0, 0(a1); beqz t0, 1f
    call    _fmt_cstr
    lw      t0, 136(sp); beqz t0, 2f
    la      a1, .Ls_middot_sp; call _fmt_cstr
1:  lw      a1, 136(sp); beqz a1, 2f
    srli    a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
2:  mv      a0, s5; li a1, 150; li a2, 23; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    li      t0, 88; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 23; lw a3, 140(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 160; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 38; la a3, .Ls_ota_cancel_s; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 10; li a2, 54; li a3, 14; la a4, .Ls_ota_accept_s; call _cv_hold_pill
    j       .Lsrf_ok

.Lt160_ota_status:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    mv      s9, a0
    addi    a0, sp, 80; lw a1, 128(sp); lw a2, 132(sp); lw a3, 136(sp); call _fmt_ota_right
    mv      a0, s5; li a1, 150; li a2, 24; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col
    li      t0, 114; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 24; mv a3, s9; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 160; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 39; li a3, 140; li a4, 13; lw a5, 132(sp); lw a6, 136(sp); call _cv_progress
    addi    a0, sp, 32; lw a1, 132(sp); srli a1, a1, 10; call _fmt_u32_p
    la      a1, .Ls_sl_sp; call _fmt_cstr
    lw      a1, 136(sp); srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 58; addi a4, sp, 32; lw a5, 140(sp); call _cv_kv_row
    j       .Lsrf_ok

.Lt160_ble_pin:
    mv      a0, s5; li a1, 14; li a2, 35; li a3, 1; call _cv_icon_ble
    mv      a0, s5; li a1, 36; li a2, 25; la a3, .Ls_ble_enter; lhu a4, CV_DIM(s5); call _cv_text_col
    addi    a0, sp, 32; call _fmt_ble_pin6
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 36; li a2, 40; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Lsrf_ok

.Lt160_dots:
    j       .Lsrf_ok

/* ============================================================================
 * LAYOUT C: Large High-Res Screens (240x135 ST7789 TFT, 200x200 & 250x122 EPD)
 * ============================================================================ */
.Llay_large:
    lhu     s9, CV_W(s5)                /* W */
    lhu     s10, CV_H(s5)               /* H */

    lbu     t0, CV_MODE(s5); li t1, 2; bne t0, t1, 1f
    mv      a0, s5; li a1, 0; li a2, 0; mv a3, s9; li a4, 22; li a5, COL_TFT_HDR; call _cv_fill_rect
1:  lhu     a4, CV_FG(s5)
    lbu     t0, CV_MODE(s5); li t1, 2; bne t0, t1, 11f; li a4, COL_TFT_CARDBD
11: mv      a0, s5; li a1, 0; mv a2, s9; li a3, 22; call _cv_hline
    lhu     a4, CV_FG(s5)
    lbu     t0, CV_MODE(s5); li t1, 2; bne t0, t1, 12f; li a4, COL_TFT_CARDBD
12: mv      a0, s5; li a1, 0; mv a2, s9; li a3, 23; call _cv_hline

    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 2f
    mul     t1, s6, s9; divu t1, t1, s8
    addi    t2, s6, 1; mul t2, t2, s9; divu t2, t2, s8; j 3f
2:  li      t1, 0; mv t2, s9
3:  sw      t1, 132(sp); sw t2, 136(sp)
    mv      a0, s5; mv a1, t1; mv a2, t2; li a3, 24; lhu a4, CV_ACC(s5); call _cv_hline
    lw      a1, 132(sp); lw a2, 136(sp)
    mv      a0, s5; li a3, 25; lhu a4, CV_ACC(s5); call _cv_hline

    lhu     t0, NODE_OFF_BATT_MV(s1); sw t0, 140(sp)
    beqz    t0, 4f
    addi    a0, sp, 32; mv a1, t0; li a2, 0; call _fmt_volts
    mv      a0, s5; addi a1, s9, -6; li a2, 8; addi a3, sp, 32; lhu a4, CV_FG(s5); call _cv_right_col
4:  beqz    s7, 5f
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 5f
    lw      t0, 140(sp)
    addi    a1, s9, -20; beqz t0, 41f; addi a1, s9, -51
41: mv      a0, s5; li a2, 3; li a3, 1; call _cv_icon_ble
5:  mv      a0, s1; mv a1, s7; mv a2, s6; call _resolve_title
    mv      a3, a0
    addi    t0, s9, -38
    beqz    s7, 6f
    li      t1, UI_PAGE_OTA_STATUS; bgeu s6, t1, 6f
    addi    t0, s9, -55
6:  lw      t1, 140(sp); bnez t1, 61f; addi t0, t0, 32
61: sh      t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 6; li a2, 4; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    sh      s9, CV_XMAX(s5)

    li      t0, UI_PAGE_OTA_PROMPT; beq s6, t0, .Llg_ota_prompt
    li      t0, UI_PAGE_BLE_PIN;    beq s6, t0, .Llg_ble_pin
    li      t0, UI_PAGE_OTA_STATUS; beq s6, t0, .Llg_ota_status
    beqz    s7, .Llg_rptr
    beqz    s6, .Llg_cp0
    li      t0, 1; beq s6, t0, .Llg_cp1
    li      t0, 2; beq s6, t0, .Llg_nb
    li      t0, 3; beq s6, t0, .Llg_radio
    li      t0, 4; beq s6, t0, .Llg_gps
    li      t0, UI_PAGE_COMP_OTA; beq s6, t0, .Llg_cp_ota
    j       .Llg_adv

.Llg_cp0:
    addi    a0, sp, 32
    mv      a1, s1
    call    _ui_fmt_home_clock
    lw      s6, 144(sp)                 /* unread (0..9999) */
    bnez    s6, .Llg_cp0_msg

    /* No unread messages: draw larger 6x clock centered in body (y=26..H-1) */
    li      t0, 6
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    srli    a1, s9, 1                   /* W >> 1 */
    addi    a2, s10, -16
    srli    a2, a2, 1                   /* (H - 16) >> 1 */
    addi    a3, sp, 32
    lhu     a4, CV_FG(s5)
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Llg_dots

.Llg_cp0_msg:
    li      t0, 170
    bgeu    s10, t0, .Llg_cp0_sq

    /* 240x135 TFT & 250x122 EPD: 4x clock centered top, [32x22 env + 3x count] centered bottom */
    addi    s8, s10, -40
    srli    s8, s8, 1                   /* y_clk = (H - 40) >> 1 */
    li      t0, 4
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    srli    a1, s9, 1
    mv      a2, s8
    addi    a3, sp, 32
    lhu     a4, CV_FG(s5)
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)

    addi    a0, sp, 80
    mv      a1, s6
    call    _fmt_u32_p
    addi    a0, sp, 80
    li      a1, 3
    call    _cv_utf8_width
    addi    t0, a0, 42                  /* env_w(32) + gap(10) + num_w */
    sub     s7, s9, t0
    srli    s7, s7, 1                   /* x0 = (W - total_w) >> 1 */

    mv      a0, s5
    mv      a1, s7
    addi    a2, s8, 44
    li      a3, 32
    li      a4, 22
    mv      a5, s6
    call    _cv_icon_env

    li      t0, 3
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    addi    a1, s7, 42
    addi    a2, s8, 45
    addi    a3, sp, 80
    lhu     a4, CV_ACC(s5)
    call    _cv_text_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Llg_dots

.Llg_cp0_sq:
    /* 200x200 Square EPD: 4x clock centered top, [36x24 env + 3x count] centered bottom */
    li      t0, 4
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    li      a1, 100
    li      a2, 75
    addi    a3, sp, 32
    lhu     a4, CV_FG(s5)
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)

    addi    a0, sp, 80
    mv      a1, s6
    call    _fmt_u32_p
    addi    a0, sp, 80
    li      a1, 3
    call    _cv_utf8_width
    addi    t0, a0, 46                  /* env_w(36) + gap(10) + num_w */
    li      t1, 200
    sub     s7, t1, t0
    srli    s7, s7, 1                   /* x0 = (200 - total_w) >> 1 */

    mv      a0, s5
    mv      a1, s7
    li      a2, 127
    li      a3, 36
    li      a4, 24
    mv      a5, s6
    call    _cv_icon_env

    li      t0, 3
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    addi    a1, s7, 46
    li      a2, 129
    addi    a3, sp, 80
    lhu     a4, CV_ACC(s5)
    call    _cv_text_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Llg_dots

.Llg_cp1:
    li      a0, 0; addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_get_msg
    beqz    a0, .Llg_msg_emp
    li      t0, 2; bltu a0, t0, .Llg_msg_1
    li      t0, 170; bgeu s10, t0, .Llg_msg_2sq
    li      t0, 130; bltu s10, t0, .Llg_msg_1

    /* 240x135 2-message list */
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; addi a1, s9, -14; li a2, 36; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    addi    t0, s9, -46; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 36; lw a3, 132(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    sh      s9, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 48; li a3, 2; li a4, 20; lhu a5, CV_ACC(s5); call _cv_fill_rect
    mv      a0, s5; li a1, 20; li a2, 48; addi a3, s9, -34; li a4, (11 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped

    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 73; lhu a4, CV_CARDBD(s5); call _cv_hline

    li      a0, 1; addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_get_msg
    beqz    a0, .Llg_dots
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; addi a1, s9, -14; li a2, 79; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    addi    t0, s9, -46; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 79; lw a3, 132(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    sh      s9, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 91; li a3, 2; li a4, 20; lhu a5, CV_DIM(s5); call _cv_fill_rect
    mv      a0, s5; li a1, 20; li a2, 91; addi a3, s9, -34; li a4, (11 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_2sq:
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; addi a1, s9, -14; li a2, 42; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    addi    t0, s9, -46; sh t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 38; lw a3, 132(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 58; li a3, 3; li a4, 26; lhu a5, CV_ACC(s5); call _cv_fill_rect
    mv      a0, s5; li a1, 22; li a2, 60; addi a3, s9, -36; li a4, (14 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped

    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 96; lhu a4, CV_CARDBD(s5); call _cv_hline

    li      a0, 1; addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_get_msg
    beqz    a0, .Llg_dots
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; addi a1, s9, -14; li a2, 108; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    addi    t0, s9, -46; sh t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 104; lw a3, 132(sp); call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 126; addi a3, s9, -28; li a4, (14 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_1:
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; addi a1, s9, -14; li a2, 42; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    addi    t0, s9, -48; sh t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 38; lw a3, 132(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)
    li      a4, 28; li t0, 130; bltu s10, t0, 1f; li a4, 40
1:  mv      a0, s5; li a1, 14; li a2, 58; li a3, 3; lhu a5, CV_ACC(s5); call _cv_fill_rect
    li      a4, (14 | (2 << 16)); li t0, 130; bltu s10, t0, 2f; li a4, (14 | (3 << 16))
2:  mv      a0, s5; li a1, 22; li a2, 60; addi a3, s9, -36; lw a5, 136(sp); call _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_emp:
    addi    a1, s9, -32; srli a1, a1, 1
    addi    a2, s10, 12; srli a2, a2, 1; addi a2, a2, -22
    mv      a0, s5; li a3, 32; li a4, 20; li a5, 0; call _cv_icon_env
    srli    a1, s9, 1; addi a2, s10, 12; srli a2, a2, 1; addi a2, a2, 6
    mv      a0, s5; la a3, .Ls_no_msgs; lhu a4, CV_DIM(s5); call _cv_center_col
    j       .Llg_dots

.Llg_nb:
    lw      t0, NODE_OFF_NEIGHBOR_COUNT(s1); bnez t0, 1f
    srli    a1, s9, 1; addi a2, s10, 10; srli a2, a2, 1
    mv      a0, s5; la a3, .Ls_pusto; lhu a4, CV_DIM(s5); call _cv_center_col
    j       .Llg_dots
1:  li      t1, 3; li t2, 170; bltu s10, t2, 2f; li t1, 4
2:  bleu    t0, t1, 3f; mv t0, t1
3:  sw      t0, 132(sp); sw zero, 136(sp)
4:  lw      a1, 136(sp); lw t0, 132(sp); bgeu a1, t0, .Llg_dots
    mv      a0, s1; addi a2, sp, 32; addi a3, sp, 80; li a4, 1; call _fmt_nbr_entry
    lw      t1, 136(sp)
    li      t0, 20; li t2, 170; bltu s10, t2, 5f; li t0, 24
5:  mul     a3, t1, t0; addi a3, a3, 40
    mv      a0, s5; li a1, 14; addi a2, s9, -14; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    lw      t1, 136(sp); addi t1, t1, 1; sw t1, 136(sp); j 4b

.Llg_radio:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz; la a1, .Ls_sp_mhz; call _fmt_cstr
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 38; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)

    addi    a0, sp, 80; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p; la a1, .Ls_sp_dbm; call _fmt_cstr
    mv      a0, s5; addi a1, s9, -14; li a2, 43; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr; lw a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    la      a1, .Ls_dot_cr; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    addi    a0, sp, 80; li a1, 0; call _fmt_noise
    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 64; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row

    addi    a0, sp, 32; mv a1, s1; li a2, 1; call _fmt_rssi_lbl
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    li      a1, ' '; call _fmt_chr; li a1, '/'; call _fmt_chr; li a1, ' '; call _fmt_chr
    lw      a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 82; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Llg_dots

.Llg_gps:
    mv      a0, s1; addi a1, sp, 80; call _ui_gps_info
    sw      a0, 132(sp)
    li      t0, 1; beq a0, t0, .Llg_gps_fix

    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 40; addi a3, sp, 80; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    lw      t0, 132(sp); li t1, 2
    la      a3, .Ls_gps_wait; bne t0, t1, 1f; la a3, .Ls_gps_pwr_off
1:  mv      a0, s5; li a1, 14; li a2, 64; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 14; li a2, 80; li a3, 14; call _cv_sat
    lw      t0, 132(sp); li t1, 2
    la      a4, .Ls_act_gps; bne t0, t1, 2f; la a4, .Ls_act_gps_on
2:  mv      a0, s5; addi a1, s9, -96; addi a2, s10, -38; li a3, 17; call _cv_hold_pill
    j       .Llg_dots

.Llg_gps_fix:
    addi    a0, sp, 32; lw a1, NODE_OFF_LAT(s1); call _fmt_udeg
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 38; addi a3, sp, 32; call _cv_text_fg
    addi    a0, sp, 32; lw a1, NODE_OFF_LON(s1); call _fmt_udeg
    mv      a0, s5; li a1, 14; li a2, 58; addi a3, sp, 32; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 80; li a3, 14; call _cv_sat
    mv      a0, s5; li a1, 34; li a2, 84; addi a3, sp, 80; lhu a4, CV_ACC(s5); call _cv_text_col
    mv      a0, s5; addi a1, s9, -96; addi a2, s10, -38; li a3, 17; la a4, .Ls_act_gps; call _cv_hold_pill
    j       .Llg_dots

.Llg_cp_ota:
    lw      t0, 128(sp); bnez t0, .Llg_ota_status
    la      t0, .Lw_ota_total; lw t0, 0(t0); beqz t0, 1f
    lw      t0, 0(t0); bnez t0, .Llg_ota_status
1:  addi    a0, sp, 32; addi a1, sp, 36; addi a2, sp, 40; call _ui_ota_chk_info
    sw      a0, 44(sp)
    li      t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 2f; li a2, 44
2:  mv      a0, s5; li a1, 14; lw a3, 32(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    li      a3, 62; li t0, 170; bltu s10, t0, 3f; li a3, 74
3:  mv      a0, s5; li a1, 14; addi a2, s9, -14; lw a4, 36(sp); lw a5, 40(sp); call _cv_kv_row
    lw      t0, 44(sp); beqz t0, .Llg_dots
    mv      a0, s5; li a1, 14; addi a2, s10, -36; li a3, 16; la a4, .Ls_act_ota_chk; call _cv_hold_pill
    j       .Llg_dots

.Llg_adv:
    xori    a4, s7, 1; mv a0, s5; li a1, 34; li a2, 56; li a3, 16; call _cv_icon_beacon
    li      t0, 2; sb t0, CV_SCALE(s5)
    la      a3, .Ls_adv_flood; beqz s7, 1f; la a3, .Ls_adv_local
1:  mv      a0, s5; li a1, 66; li a2, 42; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    beqz    s7, 3f
    call    _ui_adv_comp_sub
    mv      a3, a0; j 2f
3:  la      a3, .Ls_adv_fsub
2:  mv      a0, s5; li a1, 66; li a2, 62; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 66; addi a2, s10, -38; li a3, 17; la a4, .Ls_act_send; call _cv_hold_pill
    j       .Llg_dots

.Llg_rptr:
    beqz    s6, .Llg_rp0
    li      t0, 1; beq s6, t0, .Llg_nb
    li      t0, 2; beq s6, t0, .Llg_rp2
    li      t0, 3; beq s6, t0, .Llg_rp3
    j       .Llg_rp4

.Llg_rp0:
    addi    a0, sp, 32; la a1, .Ls_id_hash; call _fmt_cstr
    addi    a1, s1, NODE_OFF_PUB_KEY; li a2, 2; call _fmt_hex
    li      t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 1f; li a2, 44
1:  mv      a0, s5; li a1, 14; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    li      a3, 58; li t0, 170; bltu s10, t0, 2f; li a3, 70
2:  mv      a0, s5; li a1, 14; addi a2, s9, -14; lhu a4, CV_CARDBD(s5); call _cv_hline
    addi    a0, sp, 80; lw a1, NODE_OFF_UPTIME_MS(s1); call _fmt_uptime
    li      a3, 66; li t0, 170; bltu s10, t0, 3f; li a3, 86
3:  mv      a0, s5; li a1, 14; addi a2, s9, -14; la a4, .Ls_lbl_up; addi a5, sp, 80; call _cv_kv_row
    li      a3, 84; li t0, 170; bltu s10, t0, 4f; li a3, 112
4:  mv      a0, s5; li a1, 14; addi a2, s9, -14; la a4, .Ls_lbl_fw; la a5, .Ls_fw_passport; call _cv_kv_row
    j       .Llg_dots

.Llg_rp2:
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    srli    a2, s9, 1; addi a2, a2, -8
    mv      a0, s5; li a1, 14; li a3, 40; la a4, .Ls_lbl_rx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    srli    a1, s9, 1; addi a1, a1, 6; addi a2, s9, -14
    mv      a0, s5; li a3, 40; la a4, .Ls_lbl_tx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_FWD_COUNT(s1); call _fmt_u32_p
    srli    a2, s9, 1; addi a2, a2, -8
    mv      a0, s5; li a1, 14; li a3, 62; la a4, .Ls_lbl_fwd; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_ERR_COUNT(s1); call _fmt_u32_p
    srli    a1, s9, 1; addi a1, a1, 6; addi a2, s9, -14
    mv      a0, s5; li a3, 62; la a4, .Ls_lbl_crc; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; call _fmt_airtime_val
    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 84; la a4, .Ls_lbl_air; addi a5, sp, 80; call _cv_kv_row
    j       .Llg_dots

.Llg_rp3:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz
    li      t0, 3; sb t0, CV_SCALE(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 1f; li a2, 44
1:  mv      a0, s5; li a1, 14; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    addi    a1, a0, 6; li t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 45; li t0, 170; bltu s10, t0, 2f; li a2, 51
2:  mv      a0, s5; la a3, .Ls_mhz; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_cr; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr; lw a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    li      a2, 68; li t0, 170; bltu s10, t0, 3f; li a2, 80
3:  mv      a0, s5; li a1, 14; addi a3, sp, 32; call _cv_text_fg

    addi    a0, sp, 32; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p; la a1, .Ls_sp_dbm; call _fmt_cstr
    addi    a0, sp, 80; li a1, 1; call _fmt_noise
    li      a3, 86; li t0, 170; bltu s10, t0, 4f; li a3, 104
4:  mv      a0, s5; li a1, 14; addi a2, s9, -14; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Llg_dots

.Llg_rp4:
    addi    a0, sp, 80; mv a1, s1; call _fmt_powersave_val
    li      a3, 40; li t0, 170; bltu s10, t0, 1f; li a3, 46
1:  mv      a0, s5; li a1, 14; addi a2, s9, -14; la a4, .Ls_lbl_powersave; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; call _fmt_duty_val
    li      a3, 60; li t0, 170; bltu s10, t0, 2f; li a3, 70
2:  mv      a0, s5; li a1, 14; addi a2, s9, -14; la a4, .Ls_lbl_duty; addi a5, sp, 80; call _cv_kv_row
    mv      a0, s5; li a1, 14; addi a2, s10, -36; li a3, 16; la a4, .Ls_act_ble_win; call _cv_hold_pill
    j       .Llg_dots

.Llg_ota_prompt:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    addi    a0, sp, 80; sb zero, 0(a0)
    la      t0, .Lw_ota_src; lw a1, 0(t0); beqz a1, 1f
    lbu     t0, 0(a1); beqz t0, 1f
    call    _fmt_cstr
    lw      t0, 136(sp); beqz t0, 2f
    la      a1, .Ls_middot_sp; call _fmt_cstr
1:  lw      a1, 136(sp); beqz a1, 2f
    srli    a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
2:  li      a2, 40; li t0, 170; bltu s10, t0, 3f; li a2, 46
3:  mv      a0, s5; addi a1, s9, -14; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    addi    t0, s9, -78; sh t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 36; li t0, 170; bltu s10, t0, 4f; li a2, 42
4:  mv      a0, s5; li a1, 14; lw a3, 140(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)

    li      a2, 56; li t0, 170; bltu s10, t0, 5f; li a2, 74
5:  mv      a0, s5; li a1, 14; la a3, .Ls_ota_ask; call _cv_text_fg
    li      a2, 70; li t0, 170; bltu s10, t0, 6f; li a2, 96
6:  mv      a0, s5; li a1, 14; la a3, .Ls_ota_cancel_s; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 14; addi a2, s10, -36; li a3, 16; la a4, .Ls_ota_accept_s; call _cv_hold_pill
    j       .Lsrf_ok

.Llg_ota_status:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    lw      t0, 128(sp); li t1, OTA_UI_READY; bne t0, t1, 1f
    li      t1, 220; bgeu s9, t1, 1f; la a0, .Ls_ota_rdy_s
1:  mv      s6, a0                      /* stage_cstr */

    addi    a0, sp, 80; lw a1, 128(sp); lw a2, 132(sp); lw a3, 136(sp); call _fmt_ota_right
    li      t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 2f; li a2, 44
2:  mv      a0, s5; addi a1, s9, -14; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    addi    t0, s9, -64; sh t0, CV_XMAX(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 3f; li a2, 44
3:  mv      a0, s5; li a1, 14; mv a3, s6; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)

    li      a2, 60; li t0, 170; bltu s10, t0, 4f; li a2, 72
4:  mv      a0, s5; li a1, 14; addi a3, s9, -28; li a4, 16; lw a5, 132(sp); lw a6, 136(sp); call _cv_progress

    addi    a0, sp, 32; lw a1, 132(sp); srli a1, a1, 10; call _fmt_u32_p
    la      a1, .Ls_sl_sp; call _fmt_cstr
    lw      a1, 136(sp); srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    li      a3, 84; li t0, 170; bltu s10, t0, 5f; li a3, 102
5:  mv      a0, s5; li a1, 14; addi a2, s9, -14; addi a4, sp, 32; lw a5, 140(sp); call _cv_kv_row

    li      t0, 170; bltu s10, t0, .Lsrf_ok
    la      t0, .Lw_ota_src; lw a5, 0(t0); beqz a5, .Lsrf_ok
    lbu     t0, 0(a5); beqz t0, .Lsrf_ok
    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 126; la a4, .Ls_lbl_src; call _cv_kv_row
    j       .Lsrf_ok

.Llg_ble_pin:
    mv      a0, s5; li a1, 16; li a2, 42; li a3, 1; call _cv_icon_ble
    mv      a0, s5; li a1, 38; li a2, 45; la a3, .Ls_ble_enter; lhu a4, CV_DIM(s5); call _cv_text_col
    addi    a0, sp, 32; call _fmt_ble_pin6
    li      t0, 3; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 24; li a2, 68; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Lsrf_ok

.Llg_dots:
.Lsrf_ok:
    li      a0, 1
    j       .Lsrf_epi
.Lsrf_dark:
    li      a0, 0
.Lsrf_epi:
    lw      ra, 220(sp); lw s0, 216(sp); lw s1, 212(sp); lw s2, 208(sp)
    lw      s3, 204(sp); lw s4, 200(sp); lw s5, 196(sp); lw s6, 192(sp)
    lw      s7, 188(sp); lw s8, 184(sp); lw s9, 180(sp); lw s10, 176(sp)
    addi    sp, sp, 224
    ret
.size mc_ui_render_surface, .-mc_ui_render_surface

/* ============================================================================
 * Read-Only UI Strings & 5x7 ASCII + Cyrillic Fonts
 * ============================================================================ */
.section .rodata.ui_strings, "a", @progbits
#include "rodata/ui_resources.inc"
