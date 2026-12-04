/* ----------------------------------------------------------------------------
 * Public Entrypoints:
 *   mc_ui_render(ui=a2, node=a3, now_ms=a4, fb1024=a5) -> a2 (0/1)
 *   mc_ui_render_surface(ui=a2, node=a3, now_ms=a4, buf=a5, mode_and_band=a6) -> a2
 *   mc_ui_render_last_band(mode=a2, band_y0=a3, band_h=a4, buf=a5) -> a2
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ui_render_last_band
    .type mc_ui_render_last_band, @function
mc_ui_render_last_band:
    entry   sp, 32
    extui   a6, a2, 0, 8
    slli    a8, a3, 8;  or a6, a6, a8
    slli    a8, a4, 20; or a14, a6, a8
    movi    a8, g_ui_last_st;   l32i a10, a8, 0
    movi    a8, g_ui_last_node; l32i a11, a8, 0
    movi    a8, g_ui_last_ms;   l32i a12, a8, 0
    mov     a13, a5
    call8   mc_ui_render_surface
    mov     a2, a10
    retw.n
    .size mc_ui_render_last_band, .-mc_ui_render_last_band

    .align 4
    .global mc_ui_render
    .type mc_ui_render, @function
mc_ui_render:
    entry   sp, 32
    movi    a8, g_ui_last_st;   s32i a2, a8, 0
    movi    a8, g_ui_last_node; s32i a3, a8, 0
    movi    a8, g_ui_last_ms;   s32i a4, a8, 0
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; movi a14, 0
    call8   mc_ui_render_surface
    mov     a2, a10
    retw.n
    .size mc_ui_render, .-mc_ui_render

    .align 4
    .global mc_ui_render_surface
    .type mc_ui_render_surface, @function
mc_ui_render_surface:
    /* Stack frame (192B):
     *   [sp+0..31]    CvCtx (32B) -> a5 = sp
     *   [sp+32..79]   str_buf1 (48B)
     *   [sp+80..127]  str_buf2 (48B)
     *   [sp+128]      ota_state
     *   [sp+132]      msg_from / done_tmp / x0_tmp / max_rows
     *   [sp+136]      msg_text / total_tmp / x1_tmp / row_idx
     *   [sp+140]      msg_ts / ver_ptr
     *   [sp+144]      page_cnt
     *   [sp+148]      batt_mv
     *   [sp+152]      stage_cstr
     *   [sp+156]      unread_u32 (0..9999)
     *   [sp+160..191] 32B hardware window spill area!
     * Preserved across ALL call8 inside body: a2=ui, a3=node, a4=now_ms, a5=&ctx, a6=page, a7=is_comp!
     */
    entry   sp, 192
    beqz    a2, .Lsrf_dark
    beqz    a3, .Lsrf_dark
    beqz    a5, .Lsrf_dark

    movi    a8, 0; movi a9, g_ui_ota_state; beqz a9, 1f; l8ui a8, a9, 0
    movi    a10, OTA_UI_PROMPT; bne a8, a10, 1f
    movi    a9, g_ui_ota_decision; beqz a9, 1f
    l8ui    a10, a9, 0; movi a11, OTA_DECISION_ACCEPT; bne a10, a11, 1f
    movi    a8, OTA_UI_RECEIVING
1:  s32i    a8, sp, 128

    s32i    a5, sp, CV_BUF
    extui   a7, a6, 0, 8
    s8i     a7, sp, CV_MODE
    movi    a8, 1; s8i a8, sp, CV_SCALE

    movi    a8, 1; beq a7, a8, .Lsrf_m1
    movi    a8, 2; beq a7, a8, .Lsrf_m2
    movi    a8, 3; beq a7, a8, .Lsrf_m3
    movi    a8, 4; beq a7, a8, .Lsrf_m4
    movi    a8, 128; movi a9, 64; movi a10, 0; j .Lsrf_gm
.Lsrf_m1:
    movi    a8, 160; movi a9, 80; movi a10, 320; j .Lsrf_gm
.Lsrf_m2:
    movi    a8, 240; movi a9, 135; movi a10, 480; j .Lsrf_gm
.Lsrf_m3:
    movi    a8, 200; movi a9, 200; movi a10, 25; j .Lsrf_gm
.Lsrf_m4:
    movi    a8, 250; movi a9, 122; movi a10, 32
.Lsrf_gm:
    s16i    a8, sp, CV_W; s16i a8, sp, CV_XMAX; s16i a9, sp, CV_H; s16i a10, sp, CV_STRIDE

    extui   a11, a6, 8, 12
    extui   a12, a6, 20, 12
    bnez    a12, 2f; mov a12, a9
2:  add     a13, a11, a12
    bltu    a13, a9, 3f; mov a13, a9
3:  s16i    a11, sp, CV_BY0; s16i a13, sp, CV_BY1
    sub     a12, a13, a11

    bnez    a7, .Lsrf_cl_l
    mov     a11, a5; movi a12, 256; movi a13, 0
4:  s32i    a13, a11, 0; addi a11, a11, 4; addi a12, a12, -1; bnez a12, 4b
    j       .Lsrf_chk
.Lsrf_cl_l:
    movi    a13, 3; bgeu a7, a13, .Lsrf_cl_e
    mull    a12, a12, a10; mov a11, a5; movi a13, 0; movi a14, 1
5:  blt     a12, a14, .Lsrf_chk; s8i a13, a11, 0; addi a11, a11, 1; addi a12, a12, -1; j 5b
.Lsrf_cl_e:
    mull    a12, a12, a10; mov a11, a5; movi a13, 0xFF; movi a14, 1
6:  blt     a12, a14, .Lsrf_chk; s8i a13, a11, 0; addi a11, a11, 1; addi a12, a12, -1; j 6b

.Lsrf_chk:
    l16ui   a8, a3, NODE_OFF_BATT_MV
    bnez    a8, 61f; l32i a8, a2, UI_OFF_BATT_MV; extui a8, a8, 0, 16
61: s32i    a8, sp, 148

    movi    a8, g_ui_ble_pin_active; beqz a8, 7f
    l32i    a8, a8, 0; bnez a8, .Lsrf_lit
7:  l32i    a8, sp, 128; bnez a8, .Lsrf_lit

    l32i    a8, a2, UI_OFF_MODE
    movi    a9, 2; beq a8, a9, .Lsrf_dark
    movi    a9, 1; bne a8, a9, 8f
    l8ui    a9, a2, UI_OFF_MANOFF_B; bnez a9, .Lsrf_dark
    l32i    a9, a2, UI_OFF_LIT_UNTIL
    beqz    a9, .Lsrf_lit
    bltu    a4, a9, .Lsrf_lit
    movi    a9, 1; s8i a9, a2, UI_OFF_MANOFF_B
    j       .Lsrf_dark
8:  l32i    a9, a2, UI_OFF_LIT_UNTIL
    beqz    a9, .Lsrf_lit
    bgeu    a4, a9, .Lsrf_dark

.Lsrf_lit:
    mov     a5, sp
    l32i    a6, a2, UI_OFF_PAGE_IDX
    l32i    a8, sp, 128; bnez a8, 9f
    l8ui    a8, a2, UI_OFF_ALERT_B; movi a9, 0xFE; beq a8, a9, 9f
    beqz    a6, 9f
    l32i    a8, a2, UI_OFF_LAST_PRESS
    bltu    a8, a4, 91f; j 9f
91: sub     a8, a4, a8; movi a9, UI_HOME_AFTER_MS
    bltu    a8, a9, 9f
    movi    a6, 0; s32i a6, a2, UI_OFF_PAGE_IDX
9:
    l32i    a8, a2, UI_OFF_ROLE
    bnez    a8, 10f
    l8ui    a8, a3, NODE_OFF_ROLE
10: movi    a7, 0
    movi    a9, MC_ADV_TYPE_CHAT
    bne     a8, a9, 11f; movi a7, 1
11: movi    a8, UI_RPTR_PAGES
    beqz    a7, 12f; movi a8, UI_COMP_PAGES
12: s32i    a8, sp, 144

    movi    a9, g_ui_ble_pin_active; beqz a9, 13f
    l32i    a9, a9, 0; beqz a9, 13f
    movi    a6, UI_PAGE_BLE_PIN; j .Lsrf_pal
13: l32i    a9, sp, 128
    movi    a10, OTA_UI_PROMPT; bne a9, a10, 14f
    movi    a6, UI_PAGE_OTA_PROMPT; j .Lsrf_pal
14: bnez    a9, .Lsrf_fota
    l8ui    a9, a2, UI_OFF_ALERT_B; movi a10, 0xFE; beq a9, a10, .Lsrf_fota
    bltu    a6, a8, .Lsrf_pal; movi a6, 0; j .Lsrf_pal
.Lsrf_fota:
    movi    a6, UI_PAGE_OTA_STATUS

.Lsrf_pal:
    /* Sync Companion unread count (0..9999) from g_ui_msg_count vs g_ui_msg_seen */
    l8ui    a9, a2, UI_OFF_UNREAD_B
    s32i    a9, sp, 156
    beqz    a7, .Lsrf_pal_go
    movi    a8, g_ui_msg_count
    beqz    a8, .Lsrf_pal_go
    l32i    a9, a8, 0
    movi    a10, g_ui_msg_seen
    l32i    a11, a10, 0
    bltu    a9, a11, 1f
    j       2f
1:  movi    a11, 0
2:  movi    a12, 1
    bne     a6, a12, 3f
    mov     a11, a9
3:  s32i    a11, a10, 0
    sub     a9, a9, a11
    movi    a12, 9999
    bltu    a9, a12, 4f
    mov     a9, a12
4:  s32i    a9, sp, 156
    movi    a12, 255
    bltu    a9, a12, 5f
    mov     a9, a12
5:  s8i     a9, a2, UI_OFF_UNREAD_B
.Lsrf_pal_go:
    l8ui    a8, a5, CV_MODE
    movi    a9, 1; bltu a8, a9, .Lsrf_p1b
    movi    a9, 3; bgeu a8, a9, .Lsrf_p1b

    movi    a9, COL_TFT_FG;     s16i a9, a5, CV_FG
    movi    a9, COL_TFT_BG;     s16i a9, a5, CV_BG
    movi    a9, COL_TFT_DIM;    s16i a9, a5, CV_DIM
    movi    a9, COL_TFT_CARDBG; s16i a9, a5, CV_CARDBG
    movi    a9, COL_TFT_CARDBD; s16i a9, a5, CV_CARDBD
    movi    a9, COL_TFT_RPTR; beqz a7, 15f; movi a9, COL_TFT_COMP
15: movi    a10, UI_PAGE_OTA_STATUS; beq a6, a10, 16f
    movi    a10, UI_PAGE_OTA_PROMPT; bne a6, a10, 17f
16: movi    a9, COL_TFT_AMBER
    l32i    a10, sp, 128; movi a11, OTA_UI_ERROR; bne a10, a11, 17f; movi a9, COL_TFT_RED
17: s16i    a9, a5, CV_ACC

    mov     a10, a5; movi a11, 0; movi a12, 0; l16ui a13, a5, CV_W; l16ui a14, a5, CV_H; movi a15, COL_TFT_BG
    call8   _cv_fill_rect
    j       .Lsrf_rt

.Lsrf_p1b:
    movi    a9, 1; movi a10, 0
    s16i    a9, a5, CV_FG; s16i a10, a5, CV_BG; s16i a9, a5, CV_ACC
    s16i    a9, a5, CV_DIM; s16i a10, a5, CV_CARDBG; s16i a9, a5, CV_CARDBD

.Lsrf_rt:
    l8ui    a8, a5, CV_MODE
    beqz    a8, .Llay_oled128
    movi    a9, 1; beq a8, a9, .Llay_tft160
    j       .Llay_large

/* ============================================================================
 * LAYOUT A: Monochrome OLED 128x64 (mode 0)
 * ============================================================================ */
.Llay_oled128:
    l32i    a8, sp, 148
    beqz    a7, 1f
    movi    a9, UI_PAGE_OTA_STATUS; bgeu a6, a9, 1f
    movi    a11, 120; beqz a8, 11f; movi a11, 90
11: mov     a10, a5; movi a12, 0; movi a13, 0; call8 _cv_icon_ble
1:  l32i    a11, sp, 148; beqz a11, 2f
    addi    a10, sp, 32; movi a12, 0; call8 _fmt_volts
    mov     a10, a5; movi a11, 127; movi a12, 2; addi a13, sp, 32; movi a14, 1; call8 _cv_right_col
2:  mov     a10, a3; mov a11, a7; mov a12, a6; call8 _resolve_title
    mov     a13, a10
    movi    a9, 96; beqz a7, 3f
    movi    a10, UI_PAGE_OTA_STATUS; bgeu a6, a10, 3f; movi a9, 88
3:  l32i    a8, sp, 148; bnez a8, 31f; addi a9, a9, 28
31: s16i    a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 1; movi a12, 2; call8 _cv_text_fg
    movi    a9, 128; s16i a9, a5, CV_XMAX

    mov     a10, a5; movi a11, 0; movi a12, 128; movi a13, 10; movi a14, 1; call8 _cv_hline
    movi    a9, UI_PAGE_OTA_STATUS; bgeu a6, a9, 4f
    slli    a10, a6, 7; l32i a11, sp, 144; call8 xt_ui_divmod32; s32i a10, sp, 132
    addi    a10, a6, 1; slli a10, a10, 7; l32i a11, sp, 144; call8 xt_ui_divmod32
    mov     a12, a10; mov a10, a5; l32i a11, sp, 132; movi a13, 11; movi a14, 1; call8 _cv_hline
4:
    movi    a9, UI_PAGE_OTA_PROMPT; beq a6, a9, .Loled_ota_prompt
    movi    a9, UI_PAGE_BLE_PIN;    beq a6, a9, .Loled_ble_pin
    movi    a9, UI_PAGE_OTA_STATUS; beq a6, a9, .Loled_ota_status
    beqz    a7, .Loled_rptr
    beqz    a6, .Loled_cp0
    movi    a9, 1; beq a6, a9, .Loled_cp1
    movi    a9, 2; beq a6, a9, .Loled_nb
    movi    a9, 3; beq a6, a9, .Loled_radio
    movi    a9, 4; beq a6, a9, .Loled_gps
    movi    a9, UI_PAGE_COMP_OTA; beq a6, a9, .Loled_cp_ota
    j       .Loled_adv

.Loled_cp0:
    movi    a8, g_comp_ui_show_clock
    beqz    a8, .Loled_cp0_nc
    l8ui    a8, a8, 0
    beqz    a8, .Loled_cp0_nc

    addi    a10, sp, 32
    mov     a11, a3
    call8   _ui_fmt_home_clock
    l32i    a8, sp, 156                 /* unread (0..9999) */
    bnez    a8, .Loled_cp0_cm

    /* No unread messages: draw larger 4x clock centered in body */
    movi    a8, 4
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    movi    a11, 64
    movi    a12, 24
    addi    a13, sp, 32
    movi    a14, 1
    call8   _cv_center_col
    movi    a8, 1
    s8i     a8, a5, CV_SCALE
    j       .Loled_dots

.Loled_cp0_cm:
    movi    a8, 2
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    movi    a11, 64
    movi    a12, 19
    addi    a13, sp, 32
    movi    a14, 1
    call8   _cv_center_col
    movi    a8, 1
    s8i     a8, a5, CV_SCALE

    addi    a10, sp, 80
    l32i    a11, sp, 156
    call8   _fmt_u32_p
    addi    a10, sp, 80
    movi    a11, 2
    call8   _cv_utf8_width
    addi    a10, a10, 26                /* env_w(20) + gap(6) + num_w */
    movi    a8, 128
    sub     a8, a8, a10
    srli    a8, a8, 1                   /* x0 = (128 - total_w) >> 1 */
    s32i    a8, sp, 132

    mov     a10, a5
    mov     a11, a8
    movi    a12, 41
    movi    a13, 20
    movi    a14, 14
    l32i    a15, sp, 156
    call8   _cv_icon_env

    movi    a8, 2
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    l32i    a11, sp, 132
    addi    a11, a11, 26
    movi    a12, 41
    addi    a13, sp, 80
    call8   _cv_text_fg
    movi    a8, 1
    s8i     a8, a5, CV_SCALE
    j       .Loled_dots

.Loled_cp0_nc:
    addi    a10, sp, 32
    l32i    a11, sp, 156
    call8   _fmt_u32_p
    addi    a10, sp, 32
    movi    a11, 2
    call8   _cv_utf8_width
    addi    a10, a10, 32                /* env_w(24) + gap(8) + num_w */
    movi    a8, 128
    sub     a8, a8, a10
    srli    a8, a8, 1                   /* x0 = (128 - total_w) >> 1 */
    s32i    a8, sp, 132

    mov     a10, a5
    mov     a11, a8
    movi    a12, 27
    movi    a13, 24
    movi    a14, 16
    l32i    a15, sp, 156
    call8   _cv_icon_env

    movi    a8, 2
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    l32i    a11, sp, 132
    addi    a11, a11, 32
    movi    a12, 28
    addi    a13, sp, 32
    call8   _cv_text_fg
    movi    a8, 1
    s8i     a8, a5, CV_SCALE
    j       .Loled_dots

.Loled_cp1:
    movi    a10, 0; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Loled_msg_emp
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    mov     a10, a5; movi a11, 126; movi a12, 15; addi a13, sp, 80; movi a14, 1; call8 _cv_right_col
    movi    a8, 98; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 2; movi a12, 15; l32i a13, sp, 132; call8 _cv_text_fg
    movi    a8, 128; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 0; movi a12, 27; movi a13, 2; movi a14, 22; movi a15, 1; call8 _cv_fill_rect
    mov     a10, a5; movi a11, 5; movi a12, 27; movi a13, 122; movi a14, (12 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Loled_dots
.Loled_msg_emp:
    mov     a10, a5; movi a11, 55; movi a12, 18; movi a13, 18; movi a14, 12; movi a15, 0; call8 _cv_icon_env
    mov     a10, a5; movi a11, 64; movi a12, 37; movi a13, .Ls_no_msgs; movi a14, 1; call8 _cv_center_col
    j       .Loled_dots

.Loled_nb:
    l32i    a8, a3, NODE_OFF_NEIGHBOR_COUNT; bnez a8, 1f
    mov     a10, a5; movi a11, 64; movi a12, 31; movi a13, .Ls_pusto; movi a14, 1; call8 _cv_center_col
    j       .Loled_dots
1:  movi    a9, 3; bltu a8, a9, 2f; mov a8, a9
2:  s32i    a8, sp, 132; movi a9, 0; s32i a9, sp, 136
3:  l32i    a9, sp, 136; l32i a8, sp, 132; bgeu a9, a8, .Loled_dots
    mov     a10, a3; mov a11, a9; addi a12, sp, 32; addi a13, sp, 80; movi a14, 0; call8 _fmt_nbr_entry
    l32i    a9, sp, 136; movi a13, 12; mull a13, a9, a13; addi a13, a13, 16
    mov     a10, a5; movi a11, 2; movi a12, 126; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    l32i    a9, sp, 136; addi a9, a9, 1; s32i a9, sp, 136; j 3b

.Loled_radio:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz
    movi    a11, .Ls_sp_mhz; call8 _fmt_cstr
    addi    a10, sp, 80; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p
    movi    a11, .Ls_sp_dbm; call8 _fmt_cstr
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 15; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr
    l8ui    a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 27; addi a13, sp, 32; call8 _cv_text_fg

    addi    a10, sp, 32; mov a11, a3; movi a12, 0; call8 _fmt_rssi_lbl
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    movi    a11, '/'; call8 _fmt_chr; l32i a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 39; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Loled_dots

.Loled_gps:
    mov     a10, a5; movi a11, 1; movi a12, 15; movi a13, 10; call8 _cv_sat
    mov     a10, a3; addi a11, sp, 80; call8 _ui_gps_info; s32i a10, sp, 132
    mov     a10, a5; movi a11, 15; movi a12, 17; addi a13, sp, 80; call8 _cv_text_fg
    l32i    a8, sp, 132
    movi    a9, 1; beq a8, a9, 1f
    movi    a9, 2; beq a8, a9, 2f
    mov     a10, a5; movi a11, 1; movi a12, 31; movi a13, .Ls_gps_wait; call8 _cv_text_fg; j 3f
2:  mov     a10, a5; movi a11, 1; movi a12, 31; movi a13, .Ls_gps_pwr_off; call8 _cv_text_fg
    mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, 13; movi a14, .Ls_act_gps_on; call8 _cv_hold_pill
    j       .Lsrf_ok
1:  addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LAT; call8 _fmt_udeg
    movi    a11, ','; call8 _fmt_chr; movi a11, ' '; call8 _fmt_chr
    l32i    a11, a3, NODE_OFF_LON; call8 _fmt_udeg
    mov     a10, a5; movi a11, 1; movi a12, 31; addi a13, sp, 32; call8 _cv_text_fg
3:  mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, 13; movi a14, .Ls_act_gps; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_cp_ota:
    l32i    a8, sp, 128; bnez a8, .Loled_ota_status
    movi    a8, g_ui_ota_total; beqz a8, 1f
    l32i    a8, a8, 0; bnez a8, .Loled_ota_status
1:  addi    a10, sp, 32; addi a11, sp, 36; addi a12, sp, 40; call8 _ui_ota_chk_info
    s32i    a10, sp, 44
    mov     a10, a5; movi a11, 1; movi a12, 16; l32i a13, sp, 32; call8 _cv_text_fg
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 30; l32i a14, sp, 36; l32i a15, sp, 40; call8 _cv_kv_row
    l32i    a8, sp, 44; beqz a8, .Lsrf_ok
    mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, 13; movi a14, .Ls_act_ota_chk; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_adv:
    mov     a10, a5; movi a11, 16; movi a12, 25; movi a13, 10; movi a14, 0; call8 _cv_icon_beacon
    mov     a10, a5; movi a11, 34; movi a12, 17; movi a13, .Ls_adv_local; call8 _cv_text_fg
    call8   _ui_adv_comp_sub
    mov     a13, a10; mov a10, a5; movi a11, 34; movi a12, 29; call8 _cv_text_fg
    mov     a10, a5; movi a11, 0;  movi a12, 49; movi a13, 13; movi a14, .Ls_act_send; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_rptr:
    beqz    a6, .Loled_rp0
    movi    a9, 1; beq a6, a9, .Loled_nb
    movi    a9, 2; beq a6, a9, .Loled_rp2
    movi    a9, 3; beq a6, a9, .Loled_rp3
    j       .Loled_rp4

.Loled_rp0:
    addi    a10, sp, 80; movi a11, .Ls_id_pfx; call8 _fmt_cstr
    addi    a11, a3, NODE_OFF_PUB_KEY; movi a12, 2; call8 _fmt_hex
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 16; movi a14, .Ls_lbl_id; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_UPTIME_MS; call8 _fmt_uptime
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 29; movi a14, .Ls_lbl_up; addi a15, sp, 80; call8 _cv_kv_row
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 42; movi a14, .Ls_lbl_fw; movi a15, .Ls_fw_passport; call8 _cv_kv_row
    j       .Loled_dots

.Loled_rp2:
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 15; movi a14, .Ls_lbl_rx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 26; movi a14, .Ls_lbl_tx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_FWD_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 37; movi a14, .Ls_lbl_fwd; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_ERR_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 48; movi a14, .Ls_lbl_crc; addi a15, sp, 80; call8 _cv_kv_row
    j       .Loled_dots

.Loled_rp3:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 1; movi a12, 15; addi a13, sp, 32; call8 _cv_text_fg
    addi    a11, a10, 3; movi a9, 1; s8i a9, a5, CV_SCALE
    mov     a10, a5; movi a12, 21; movi a13, .Ls_mhz; call8 _cv_text_fg

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr
    l8ui    a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    mov     a10, a5; movi a11, 1; movi a12, 33; addi a13, sp, 32; call8 _cv_text_fg

    addi    a10, sp, 32; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p
    movi    a11, .Ls_sp_dbm; call8 _fmt_cstr
    addi    a10, sp, 80; movi a11, 1; call8 _fmt_noise
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 45; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Loled_dots

.Loled_rp4:
    addi    a10, sp, 80; mov a11, a3; call8 _fmt_powersave_val
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 16; movi a14, .Ls_lbl_powersave; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; call8 _fmt_duty_val
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 30; movi a14, .Ls_lbl_duty; addi a15, sp, 80; call8 _cv_kv_row
    mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, 13; movi a14, .Ls_act_ble_win; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_prompt:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    movi    a8, 88; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 1; movi a12, 15; l32i a13, sp, 140; call8 _cv_text_fg
    movi    a8, 128; s16i a8, a5, CV_XMAX
    movi    a13, g_ui_ota_src; beqz a13, 1f
    l8ui    a8, a13, 0; beqz a8, 1f
    mov     a10, a5; movi a11, 127; movi a12, 15; movi a14, 1; call8 _cv_right_col
1:  mov     a10, a5; movi a11, 1; movi a12, 28; movi a13, .Ls_ota_cancel_s; call8 _cv_text_fg
    l32i    a11, sp, 136; beqz a11, 2f
    addi    a10, sp, 80; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    mov     a10, a5; movi a11, 127; movi a12, 28; addi a13, sp, 80; movi a14, 1; call8 _cv_right_col
2:  mov     a10, a5; movi a11, 12; movi a12, 44; movi a13, 14; movi a14, .Ls_ota_accept_s; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_status:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    s32i    a10, sp, 152
    addi    a10, sp, 80; l32i a11, sp, 128; l32i a12, sp, 132; l32i a13, sp, 136; call8 _fmt_ota_right
    mov     a10, a5; movi a11, 127; movi a12, 15; addi a13, sp, 80; movi a14, 1; call8 _cv_right_col
    movi    a9, 96; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 1; movi a12, 15; l32i a13, sp, 152; call8 _cv_text_fg
    movi    a9, 128; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 0; movi a12, 28; movi a13, (128 | (12 << 16)); l32i a14, sp, 132; l32i a15, sp, 136; call8 _cv_progress
    addi    a10, sp, 32; l32i a11, sp, 132; srli a11, a11, 10; call8 _fmt_u32_p
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    l32i    a11, sp, 136; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 46; addi a14, sp, 32; l32i a15, sp, 140; call8 _cv_kv_row
    j       .Lsrf_ok

.Loled_ble_pin:
    mov     a10, a5; movi a11, 6; movi a12, 18; movi a13, 1; call8 _cv_icon_ble
    mov     a10, a5; movi a11, 26; movi a12, 17; movi a13, .Ls_ble_enter; call8 _cv_text_fg
    addi    a10, sp, 32; call8 _fmt_ble_pin6
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 26; movi a12, 32; addi a13, sp, 32; call8 _cv_text_fg
    movi    a8, 1; s8i a8, a5, CV_SCALE
    j       .Lsrf_ok

.Loled_dots:
    j       .Lsrf_ok

/* ============================================================================
 * LAYOUT B: Full-Bleed 160x80 RGB565 IPS TFT (mode 1: Heltec T096)
 * ============================================================================ */
.Llay_tft160:
    mov     a10, a5; movi a11, 0; movi a12, 0; movi a13, 160; movi a14, 14; movi a15, COL_TFT_HDR; call8 _cv_fill_rect
    mov     a10, a5; movi a11, 0; movi a12, 160; movi a13, 14; movi a14, COL_TFT_CARDBD; call8 _cv_hline

    movi    a8, UI_PAGE_OTA_STATUS; bgeu a6, a8, 1f
    movi    a9, 160; mull a10, a6, a9; l32i a11, sp, 144; call8 xt_ui_divmod32; s32i a10, sp, 132
    addi    a9, a6, 1; movi a10, 160; mull a10, a9, a10; l32i a11, sp, 144; call8 xt_ui_divmod32; s32i a10, sp, 136; j 2f
1:  movi    a8, 0; s32i a8, sp, 132; movi a9, 160; s32i a9, sp, 136
2:  mov     a10, a5; l32i a11, sp, 132; l32i a12, sp, 136; movi a13, 14; l16ui a14, a5, CV_ACC; call8 _cv_hline
    mov     a10, a5; l32i a11, sp, 132; l32i a12, sp, 136; movi a13, 15; l16ui a14, a5, CV_ACC; call8 _cv_hline

    l32i    a8, sp, 148
    beqz    a7, 3f
    movi    a9, UI_PAGE_OTA_STATUS; bgeu a6, a9, 3f
    movi    a11, 149; beqz a8, 31f; movi a11, 118
31: mov     a10, a5; movi a12, 2; movi a13, 0; call8 _cv_icon_ble
3:  l32i    a11, sp, 148; beqz a11, 4f
    addi    a10, sp, 32; movi a12, 0; call8 _fmt_volts
    mov     a10, a5; movi a11, 156; movi a12, 3; addi a13, sp, 32; l16ui a14, a5, CV_FG; call8 _cv_right_col
4:  mov     a10, a3; mov a11, a7; mov a12, a6; call8 _resolve_title
    mov     a13, a10
    movi    a9, 124; beqz a7, 5f
    movi    a10, UI_PAGE_OTA_STATUS; bgeu a6, a10, 5f; movi a9, 115
5:  l32i    a8, sp, 148; bnez a8, 51f; addi a9, a9, 28
51: s16i    a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 4; movi a12, 3; call8 _cv_text_fg
    movi    a9, 160; s16i a9, a5, CV_XMAX

    movi    a9, UI_PAGE_OTA_PROMPT; beq a6, a9, .Lt160_ota_prompt
    movi    a9, UI_PAGE_BLE_PIN;    beq a6, a9, .Lt160_ble_pin
    movi    a9, UI_PAGE_OTA_STATUS; beq a6, a9, .Lt160_ota_status
    beqz    a7, .Lt160_rptr
    beqz    a6, .Lt160_cp0
    movi    a9, 1; beq a6, a9, .Lt160_cp1
    movi    a9, 2; beq a6, a9, .Lt160_nb
    movi    a9, 3; beq a6, a9, .Lt160_radio
    movi    a9, 4; beq a6, a9, .Lt160_gps
    movi    a9, UI_PAGE_COMP_OTA; beq a6, a9, .Lt160_cp_ota
    j       .Lt160_adv

.Lt160_cp0:
    addi    a10, sp, 32
    mov     a11, a3
    call8   _ui_fmt_home_clock
    l32i    a8, sp, 156                 /* unread (0..9999) */
    bnez    a8, .Lt160_cp0_msg

    /* No unread messages: draw larger 5x clock centered in body (y=16..79) */
    movi    a8, 5
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    movi    a11, 80
    movi    a12, 30
    addi    a13, sp, 32
    l16ui   a14, a5, CV_FG
    call8   _cv_center_col
    movi    a8, 1
    s8i     a8, a5, CV_SCALE
    j       .Lt160_dots

.Lt160_cp0_msg:
    movi    a8, 3
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    movi    a11, 80
    movi    a12, 24
    addi    a13, sp, 32
    l16ui   a14, a5, CV_FG
    call8   _cv_center_col
    movi    a8, 1
    s8i     a8, a5, CV_SCALE

    addi    a10, sp, 80
    l32i    a11, sp, 156
    call8   _fmt_u32_p
    addi    a10, sp, 80
    movi    a11, 2
    call8   _cv_utf8_width
    addi    a10, a10, 29                /* env_w(22) + gap(7) + num_w */
    movi    a8, 160
    sub     a8, a8, a10
    srli    a8, a8, 1                   /* x0 = (160 - total_w) >> 1 */
    s32i    a8, sp, 132

    mov     a10, a5
    mov     a11, a8
    movi    a12, 54
    movi    a13, 22
    movi    a14, 15
    l32i    a15, sp, 156
    call8   _cv_icon_env

    movi    a8, 2
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    l32i    a11, sp, 132
    addi    a11, a11, 29
    movi    a12, 55
    addi    a13, sp, 80
    l16ui   a14, a5, CV_ACC
    call8   _cv_text_col
    movi    a8, 1
    s8i     a8, a5, CV_SCALE
    j       .Lt160_dots

.Lt160_cp1:
    movi    a10, 0; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Lt160_msg_emp
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    mov     a10, a5; movi a11, 150; movi a12, 23; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    movi    a8, 118; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 23; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a8, 160; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 9; movi a12, 36; movi a13, 2; movi a14, 24; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    mov     a10, a5; movi a11, 15; movi a12, 37; movi a13, 136; movi a14, (13 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Lt160_dots
.Lt160_msg_emp:
    mov     a10, a5; movi a11, 69; movi a12, 26; movi a13, 22; movi a14, 14; movi a15, 0; call8 _cv_icon_env
    mov     a10, a5; movi a11, 80; movi a12, 48; movi a13, .Ls_no_msgs; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    j       .Lt160_dots

.Lt160_nb:
    l32i    a8, a3, NODE_OFF_NEIGHBOR_COUNT; bnez a8, 1f
    mov     a10, a5; movi a11, 80; movi a12, 40; movi a13, .Ls_pusto; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    j       .Lt160_dots
1:  movi    a9, 3; bltu a8, a9, 2f; mov a8, a9
2:  s32i    a8, sp, 132; movi a9, 0; s32i a9, sp, 136
3:  l32i    a9, sp, 136; l32i a8, sp, 132; bgeu a9, a8, .Lt160_dots
    mov     a10, a3; mov a11, a9; addi a12, sp, 32; addi a13, sp, 80; movi a14, 1; call8 _fmt_nbr_entry
    l32i    a9, sp, 136; movi a13, 15; mull a13, a9, a13; addi a13, a13, 23
    mov     a10, a5; movi a11, 10; movi a12, 150; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    l32i    a9, sp, 136; addi a9, a9, 1; s32i a9, sp, 136; j 3b

.Lt160_radio:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz; movi a11, .Ls_sp_mhz; call8 _fmt_cstr
    addi    a10, sp, 80; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p; movi a11, .Ls_sp_dbm; call8 _fmt_cstr
    mov     a10, a5; movi a11, 10; movi a12, 23; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    mov     a10, a5; movi a11, 150; movi a12, 23; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    mov     a10, a5; movi a11, 10; movi a12, 38; addi a13, sp, 32; call8 _cv_text_fg

    addi    a10, sp, 32; mov a11, a3; movi a12, 1; call8 _fmt_rssi_lbl
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    movi    a11, '/'; call8 _fmt_chr; l32i a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 53; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Lt160_dots

.Lt160_gps:
    mov     a10, a5; movi a11, 10; movi a12, 23; movi a13, 11; call8 _cv_sat
    mov     a10, a3; addi a11, sp, 80; call8 _ui_gps_info; s32i a10, sp, 132
    mov     a10, a5; movi a11, 26; movi a12, 25; addi a13, sp, 80; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l32i    a8, sp, 132
    movi    a9, 1; beq a8, a9, 1f
    movi    a9, 2; beq a8, a9, 2f
    mov     a10, a5; movi a11, 10; movi a12, 38; movi a13, .Ls_gps_wait; l16ui a14, a5, CV_DIM; call8 _cv_text_col; j 3f
2:  mov     a10, a5; movi a11, 10; movi a12, 38; movi a13, .Ls_gps_pwr_off; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 10; movi a12, 52; movi a13, 13; movi a14, .Ls_act_gps_on; call8 _cv_hold_pill
    j       .Lt160_dots
1:  addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LAT; call8 _fmt_udeg
    movi    a11, ' '; call8 _fmt_chr; l32i a11, a3, NODE_OFF_LON; call8 _fmt_udeg
    mov     a10, a5; movi a11, 10; movi a12, 38; addi a13, sp, 32; call8 _cv_text_fg
3:  mov     a10, a5; movi a11, 10; movi a12, 52; movi a13, 13; movi a14, .Ls_act_gps; call8 _cv_hold_pill
    j       .Lt160_dots

.Lt160_cp_ota:
    l32i    a8, sp, 128; bnez a8, .Lt160_ota_status
    movi    a8, g_ui_ota_total; beqz a8, 1f
    l32i    a8, a8, 0; bnez a8, .Lt160_ota_status
1:  addi    a10, sp, 32; addi a11, sp, 36; addi a12, sp, 40; call8 _ui_ota_chk_info
    s32i    a10, sp, 44
    mov     a10, a5; movi a11, 10; movi a12, 23; l32i a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 38; l32i a14, sp, 36; l32i a15, sp, 40; call8 _cv_kv_row
    l32i    a8, sp, 44; beqz a8, .Lt160_dots
    mov     a10, a5; movi a11, 10; movi a12, 52; movi a13, 13; movi a14, .Ls_act_ota_chk; call8 _cv_hold_pill
    j       .Lt160_dots

.Lt160_adv:
    movi    a14, 1; xor a14, a7, a14
    mov     a10, a5; movi a11, 26; movi a12, 33; movi a13, 11; call8 _cv_icon_beacon
    mov     a10, a5; movi a11, 48; movi a12, 24; movi a13, .Ls_adv_local; call8 _cv_text_fg
    call8   _ui_adv_comp_sub
    mov     a13, a10; mov a10, a5; movi a11, 48; movi a12, 36; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 48; movi a12, 51; movi a13, 13; movi a14, .Ls_act_send; call8 _cv_hold_pill
    j       .Lt160_dots

.Lt160_rptr:
    beqz    a6, .Lt160_rp0
    movi    a9, 1; beq a6, a9, .Lt160_nb
    movi    a9, 2; beq a6, a9, .Lt160_rp2
    movi    a9, 3; beq a6, a9, .Lt160_rp3
    j       .Lt160_rp4

.Lt160_rp0:
    mov     a10, a5; movi a11, 10; movi a12, 23; movi a13, .Ls_lbl_id; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    addi    a10, sp, 80; movi a11, .Ls_id_pfx; call8 _fmt_cstr
    addi    a11, a3, NODE_OFF_PUB_KEY; movi a12, 2; call8 _fmt_hex
    mov     a10, a5; movi a11, 150; movi a12, 23; addi a13, sp, 80; l16ui a14, a5, CV_ACC; call8 _cv_right_col
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_UPTIME_MS; call8 _fmt_uptime
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 38; movi a14, .Ls_lbl_up; addi a15, sp, 80; call8 _cv_kv_row
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 53; movi a14, .Ls_lbl_fw; movi a15, .Ls_fw_passport; call8 _cv_kv_row
    j       .Lt160_dots

.Lt160_rp2:
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 10; movi a12, 76; movi a13, 23; movi a14, .Ls_lbl_rx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 84; movi a12, 150; movi a13, 23; movi a14, .Ls_lbl_tx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_FWD_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 10; movi a12, 76; movi a13, 38; movi a14, .Ls_lbl_fwd; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_ERR_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 84; movi a12, 150; movi a13, 38; movi a14, .Ls_lbl_crc; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; call8 _fmt_airtime_val
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 53; movi a14, .Ls_lbl_air; addi a15, sp, 80; call8 _cv_kv_row
    j       .Lt160_dots

.Lt160_rp3:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 10; movi a12, 22; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    addi    a11, a10, 4; movi a9, 1; s8i a9, a5, CV_SCALE
    mov     a10, a5; movi a12, 28; movi a13, .Ls_mhz; call8 _cv_text_fg

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    mov     a10, a5; movi a11, 10; movi a12, 40; addi a13, sp, 32; call8 _cv_text_fg

    addi    a10, sp, 32; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p; movi a11, .Ls_sp_dbm; call8 _fmt_cstr
    addi    a10, sp, 80; movi a11, 1; call8 _fmt_noise
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 54; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Lt160_dots

.Lt160_rp4:
    addi    a10, sp, 80; mov a11, a3; call8 _fmt_powersave_val
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 23; movi a14, .Ls_lbl_powersave; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; call8 _fmt_duty_val
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 37; movi a14, .Ls_lbl_duty; addi a15, sp, 80; call8 _cv_kv_row
    mov     a10, a5; movi a11, 10; movi a12, 52; movi a13, 13; movi a14, .Ls_act_ble_win; call8 _cv_hold_pill
    j       .Lt160_dots

.Lt160_ota_prompt:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    addi    a10, sp, 80; movi a8, 0; s8i a8, a10, 0
    movi    a11, g_ui_ota_src; beqz a11, 1f
    l8ui    a8, a11, 0; beqz a8, 1f
    call8   _fmt_cstr
    l32i    a8, sp, 136; beqz a8, 2f
    movi    a11, .Ls_middot_sp; call8 _fmt_cstr
1:  l32i    a11, sp, 136; beqz a11, 2f
    srli    a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
2:  mov     a10, a5; movi a11, 150; movi a12, 23; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    movi    a8, 88; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 23; l32i a13, sp, 140; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a8, 160; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 38; movi a13, .Ls_ota_cancel_s; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 10; movi a12, 54; movi a13, 14; movi a14, .Ls_ota_accept_s; call8 _cv_hold_pill
    j       .Lsrf_ok

.Lt160_ota_status:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    s32i    a10, sp, 152
    addi    a10, sp, 80; l32i a11, sp, 128; l32i a12, sp, 132; l32i a13, sp, 136; call8 _fmt_ota_right
    mov     a10, a5; movi a11, 150; movi a12, 24; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col
    movi    a9, 114; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 24; l32i a13, sp, 152; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a9, 160; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 39; movi a13, (140 | (13 << 16)); l32i a14, sp, 132; l32i a15, sp, 136; call8 _cv_progress
    addi    a10, sp, 32; l32i a11, sp, 132; srli a11, a11, 10; call8 _fmt_u32_p
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    l32i    a11, sp, 136; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 58; addi a14, sp, 32; l32i a15, sp, 140; call8 _cv_kv_row
    j       .Lsrf_ok

.Lt160_ble_pin:
    mov     a10, a5; movi a11, 14; movi a12, 35; movi a13, 1; call8 _cv_icon_ble
    mov     a10, a5; movi a11, 36; movi a12, 25; movi a13, .Ls_ble_enter; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    addi    a10, sp, 32; call8 _fmt_ble_pin6
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 36; movi a12, 40; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a8, 1; s8i a8, a5, CV_SCALE
    j       .Lsrf_ok

.Lt160_dots:
    j       .Lsrf_ok

/* ============================================================================
 * LAYOUT C: Large High-Res Screens (240x135 ST7789 TFT, 200x200 & 250x122 EPD)
 *           Reloads W/H via `l16ui ..., a5, CV_W/CV_H` after every `call8`!
 * ============================================================================ */
.Llay_large:
    l8ui    a10, a5, CV_MODE; movi a11, 2; bne a10, a11, 1f
    mov     a10, a5; movi a11, 0; movi a12, 0; l16ui a13, a5, CV_W; movi a14, 22; movi a15, COL_TFT_HDR; call8 _cv_fill_rect
1:  l16ui   a14, a5, CV_FG
    l8ui    a10, a5, CV_MODE; movi a11, 2; bne a10, a11, 11f; movi a14, COL_TFT_CARDBD
11: mov     a10, a5; movi a11, 0; l16ui a12, a5, CV_W; movi a13, 22; call8 _cv_hline
    l16ui   a14, a5, CV_FG
    l8ui    a10, a5, CV_MODE; movi a11, 2; bne a10, a11, 12f; movi a14, COL_TFT_CARDBD
12: mov     a10, a5; movi a11, 0; l16ui a12, a5, CV_W; movi a13, 23; call8 _cv_hline

    l16ui   a8, a5, CV_W
    movi    a10, UI_PAGE_OTA_STATUS; bgeu a6, a10, 2f
    mull    a10, a6, a8; l32i a11, sp, 144; call8 xt_ui_divmod32; s32i a10, sp, 132
    l16ui   a8, a5, CV_W
    addi    a10, a6, 1; mull a10, a10, a8; l32i a11, sp, 144; call8 xt_ui_divmod32; s32i a10, sp, 136; j 3f
2:  movi    a10, 0; s32i a10, sp, 132; s32i a8, sp, 136
3:  mov     a10, a5; l32i a11, sp, 132; l32i a12, sp, 136; movi a13, 24; l16ui a14, a5, CV_ACC; call8 _cv_hline
    mov     a10, a5; l32i a11, sp, 132; l32i a12, sp, 136; movi a13, 25; l16ui a14, a5, CV_ACC; call8 _cv_hline

    l32i    a11, sp, 148
    beqz    a11, 4f
    addi    a10, sp, 32; movi a12, 0; call8 _fmt_volts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -6; movi a12, 8; addi a13, sp, 32; l16ui a14, a5, CV_FG; call8 _cv_right_col
4:  beqz    a7, 5f
    movi    a10, UI_PAGE_OTA_STATUS; bgeu a6, a10, 5f
    l16ui   a8, a5, CV_W
    l32i    a10, sp, 148
    addi    a11, a8, -20; beqz a10, 41f; addi a11, a8, -51
41: mov     a10, a5; movi a12, 3; movi a13, 1; call8 _cv_icon_ble
5:  mov     a10, a3; mov a11, a7; mov a12, a6; call8 _resolve_title
    mov     a13, a10
    l16ui   a8, a5, CV_W
    addi    a10, a8, -38
    beqz    a7, 6f
    movi    a11, UI_PAGE_OTA_STATUS; bgeu a6, a11, 6f; addi a10, a8, -55
6:  l32i    a11, sp, 148; bnez a11, 61f; addi a10, a10, 32
61: s16i    a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 6; movi a12, 4; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    s16i    a8, a5, CV_XMAX

    movi    a10, UI_PAGE_OTA_PROMPT; beq a6, a10, .Llg_ota_prompt
    movi    a10, UI_PAGE_BLE_PIN;    beq a6, a10, .Llg_ble_pin
    movi    a10, UI_PAGE_OTA_STATUS; beq a6, a10, .Llg_ota_status
    beqz    a7, .Llg_rptr
    beqz    a6, .Llg_cp0
    movi    a10, 1; beq a6, a10, .Llg_cp1
    movi    a10, 2; beq a6, a10, .Llg_nb
    movi    a10, 3; beq a6, a10, .Llg_radio
    movi    a10, 4; beq a6, a10, .Llg_gps
    movi    a10, UI_PAGE_COMP_OTA; beq a6, a10, .Llg_cp_ota
    j       .Llg_adv

.Llg_cp0:
    addi    a10, sp, 32
    mov     a11, a3
    call8   _ui_fmt_home_clock
    l32i    a10, sp, 156                /* unread (0..9999) */
    bnez    a10, .Llg_cp0_msg

    /* No unread messages: draw larger 6x clock centered in body (y=26..H-1) */
    movi    a10, 6
    s8i     a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W
    l16ui   a9, a5, CV_H
    mov     a10, a5
    srli    a11, a8, 1                  /* W >> 1 */
    addi    a12, a9, -16
    srli    a12, a12, 1                 /* (H - 16) >> 1 */
    addi    a13, sp, 32
    l16ui   a14, a5, CV_FG
    call8   _cv_center_col
    movi    a10, 1
    s8i     a10, a5, CV_SCALE
    j       .Llg_dots

.Llg_cp0_msg:
    l16ui   a9, a5, CV_H
    movi    a10, 170
    bgeu    a9, a10, .Llg_cp0_sq

    /* 240x135 TFT & 250x122 EPD: 4x clock centered top, [32x22 env + 3x count] centered bottom */
    addi    a9, a9, -40
    srli    a9, a9, 1                   /* y_clk = (H - 40) >> 1 */
    s32i    a9, sp, 136
    movi    a10, 4
    s8i     a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W
    mov     a10, a5
    srli    a11, a8, 1
    mov     a12, a9
    addi    a13, sp, 32
    l16ui   a14, a5, CV_FG
    call8   _cv_center_col
    movi    a10, 1
    s8i     a10, a5, CV_SCALE

    addi    a10, sp, 80
    l32i    a11, sp, 156
    call8   _fmt_u32_p
    addi    a10, sp, 80
    movi    a11, 3
    call8   _cv_utf8_width
    addi    a10, a10, 42                /* env_w(32) + gap(10) + num_w */
    l16ui   a8, a5, CV_W
    sub     a8, a8, a10
    srli    a8, a8, 1                   /* x0 = (W - total_w) >> 1 */
    s32i    a8, sp, 132

    mov     a10, a5
    mov     a11, a8
    l32i    a12, sp, 136
    addi    a12, a12, 44
    movi    a13, 32
    movi    a14, 22
    l32i    a15, sp, 156
    call8   _cv_icon_env

    movi    a10, 3
    s8i     a10, a5, CV_SCALE
    mov     a10, a5
    l32i    a11, sp, 132
    addi    a11, a11, 42
    l32i    a12, sp, 136
    addi    a12, a12, 45
    addi    a13, sp, 80
    l16ui   a14, a5, CV_ACC
    call8   _cv_text_col
    movi    a10, 1
    s8i     a10, a5, CV_SCALE
    j       .Llg_dots

.Llg_cp0_sq:
    /* 200x200 Square EPD: 4x clock centered top, [36x24 env + 3x count] centered bottom */
    movi    a10, 4
    s8i     a10, a5, CV_SCALE
    mov     a10, a5
    movi    a11, 100
    movi    a12, 75
    addi    a13, sp, 32
    l16ui   a14, a5, CV_FG
    call8   _cv_center_col
    movi    a10, 1
    s8i     a10, a5, CV_SCALE

    addi    a10, sp, 80
    l32i    a11, sp, 156
    call8   _fmt_u32_p
    addi    a10, sp, 80
    movi    a11, 3
    call8   _cv_utf8_width
    addi    a10, a10, 46                /* env_w(36) + gap(10) + num_w */
    movi    a8, 200
    sub     a8, a8, a10
    srli    a8, a8, 1                   /* x0 = (200 - total_w) >> 1 */
    s32i    a8, sp, 132

    mov     a10, a5
    mov     a11, a8
    movi    a12, 127
    movi    a13, 36
    movi    a14, 24
    l32i    a15, sp, 156
    call8   _cv_icon_env

    movi    a10, 3
    s8i     a10, a5, CV_SCALE
    mov     a10, a5
    l32i    a11, sp, 132
    addi    a11, a11, 46
    movi    a12, 129
    addi    a13, sp, 80
    l16ui   a14, a5, CV_ACC
    call8   _cv_text_col
    movi    a10, 1
    s8i     a10, a5, CV_SCALE
    j       .Llg_dots

.Llg_cp1:
    movi    a10, 0; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Llg_msg_emp
    l16ui   a9, a5, CV_H
    movi    a11, 2; bltu a10, a11, .Llg_msg_1
    movi    a11, 170; bgeu a9, a11, .Llg_msg_2sq
    movi    a11, 130; bltu a9, a11, .Llg_msg_1

    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 36; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 36; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 48; movi a13, 2; movi a14, 20; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 20; movi a12, 48; addi a13, a8, -34; movi a14, (11 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped

    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 73; l16ui a14, a5, CV_CARDBD; call8 _cv_hline

    movi    a10, 1; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Llg_dots
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 79; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 79; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 91; movi a13, 2; movi a14, 20; l16ui a15, a5, CV_DIM; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 20; movi a12, 91; addi a13, a8, -34; movi a14, (11 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_2sq:
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 42; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; movi a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 58; movi a13, 3; movi a14, 26; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 22; movi a12, 60; addi a13, a8, -36; movi a14, (14 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped

    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 96; l16ui a14, a5, CV_CARDBD; call8 _cv_hline

    movi    a10, 1; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Llg_dots
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 108; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 104; l32i a13, sp, 132; call8 _cv_text_fg
    l16ui   a8, a5, CV_W; movi a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 126; addi a13, a8, -28; movi a14, (14 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_1:
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 42; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -48; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX
    movi    a14, 28; movi a10, 130; bltu a9, a10, 1f; movi a14, 40
1:  mov     a10, a5; movi a11, 14; movi a12, 58; movi a13, 3; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a14, (14 | (2 << 16)); movi a10, 130; bltu a9, a10, 2f; movi a14, (14 | (3 << 16))
2:  mov     a10, a5; movi a11, 22; movi a12, 60; addi a13, a8, -36; l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_emp:
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    addi    a11, a8, -32; srli a11, a11, 1
    addi    a12, a9, 12;  srli a12, a12, 1; addi a12, a12, -22
    mov     a10, a5; movi a13, 32; movi a14, 20; movi a15, 0; call8 _cv_icon_env
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    srli    a11, a8, 1; addi a12, a9, 12; srli a12, a12, 1; addi a12, a12, 6
    mov     a10, a5; movi a13, .Ls_no_msgs; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    j       .Llg_dots

.Llg_nb:
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    l32i    a10, a3, NODE_OFF_NEIGHBOR_COUNT; bnez a10, 1f
    srli    a11, a8, 1; addi a12, a9, 10; srli a12, a12, 1
    mov     a10, a5; movi a13, .Ls_pusto; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    j       .Llg_dots
1:  movi    a11, 3; movi a12, 170; bltu a9, a12, 2f; movi a11, 4
2:  bltu    a10, a11, 3f; mov a10, a11
3:  s32i    a10, sp, 132; movi a11, 0; s32i a11, sp, 136
4:  l32i    a11, sp, 136; l32i a10, sp, 132; bgeu a11, a10, .Llg_dots
    mov     a10, a3; addi a12, sp, 32; addi a13, sp, 80; movi a14, 1; call8 _fmt_nbr_entry
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    l32i    a11, sp, 136
    movi    a10, 20; movi a12, 170; bltu a9, a12, 5f; movi a10, 24
5:  mull    a13, a11, a10; addi a13, a13, 40
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    l32i    a11, sp, 136; addi a11, a11, 1; s32i a11, sp, 136; j 4b

.Llg_radio:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz; movi a11, .Ls_sp_mhz; call8 _fmt_cstr
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE

    addi    a10, sp, 80; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p; movi a11, .Ls_sp_dbm; call8 _fmt_cstr
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 43; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    addi    a10, sp, 80; movi a11, 0; call8 _fmt_noise
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 64; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row

    addi    a10, sp, 32; mov a11, a3; movi a12, 1; call8 _fmt_rssi_lbl
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    movi    a11, ' '; call8 _fmt_chr; movi a11, '/'; call8 _fmt_chr; movi a11, ' '; call8 _fmt_chr
    l32i    a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 82; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Llg_dots

.Llg_gps:
    mov     a10, a3; addi a11, sp, 80; call8 _ui_gps_info
    s32i    a10, sp, 132
    movi    a11, 1; beq a10, a11, .Llg_gps_fix

    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 40; addi a13, sp, 80; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE
    l32i    a10, sp, 132; movi a11, 2
    movi    a13, .Ls_gps_wait; bne a10, a11, 1f; movi a13, .Ls_gps_pwr_off
1:  mov     a10, a5; movi a11, 14; movi a12, 64; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 14; movi a12, 80; movi a13, 14; call8 _cv_sat
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    l32i    a10, sp, 132; movi a11, 2
    movi    a14, .Ls_act_gps; bne a10, a11, 2f; movi a14, .Ls_act_gps_on
2:  mov     a10, a5; addi a11, a8, -96; addi a12, a9, -38; movi a13, 17; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_gps_fix:
    addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LAT; call8 _fmt_udeg
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; addi a13, sp, 32; call8 _cv_text_fg
    addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LON; call8 _fmt_udeg
    mov     a10, a5; movi a11, 14; movi a12, 58; addi a13, sp, 32; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 80; movi a13, 14; call8 _cv_sat
    mov     a10, a5; movi a11, 34; movi a12, 84; addi a13, sp, 80; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    mov     a10, a5; addi a11, a8, -96; addi a12, a9, -38; movi a13, 17; movi a14, .Ls_act_gps; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_cp_ota:
    l32i    a10, sp, 128; bnez a10, .Llg_ota_status
    movi    a10, g_ui_ota_total; beqz a10, 1f
    l32i    a10, a10, 0; bnez a10, .Llg_ota_status
1:  addi    a10, sp, 32; addi a11, sp, 36; addi a12, sp, 40; call8 _ui_ota_chk_info
    s32i    a10, sp, 44
    l16ui   a9, a5, CV_H
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a12, 38; movi a10, 170; bltu a9, a10, 2f; movi a12, 44
2:  mov     a10, a5; movi a11, 14; l32i a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 62; movi a10, 170; bltu a9, a10, 3f; movi a13, 74
3:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; l32i a14, sp, 36; l32i a15, sp, 40; call8 _cv_kv_row
    l32i    a8, sp, 44; beqz a8, .Llg_dots
    l16ui   a9, a5, CV_H
    mov     a10, a5; movi a11, 14; addi a12, a9, -36; movi a13, 16; movi a14, .Ls_act_ota_chk; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_adv:
    movi    a14, 1; xor a14, a7, a14; mov a10, a5; movi a11, 34; movi a12, 56; movi a13, 16; call8 _cv_icon_beacon
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a13, .Ls_adv_flood; beqz a7, 1f; movi a13, .Ls_adv_local
1:  mov     a10, a5; movi a11, 66; movi a12, 42; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE
    beqz    a7, 3f
    call8   _ui_adv_comp_sub
    mov     a13, a10; j 2f
3:  movi    a13, .Ls_adv_fsub
2:  mov     a10, a5; movi a11, 66; movi a12, 62; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    l16ui   a9, a5, CV_H
    mov     a10, a5; movi a11, 66; addi a12, a9, -38; movi a13, 17; movi a14, .Ls_act_send; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_rptr:
    beqz    a6, .Llg_rp0
    movi    a10, 1; beq a6, a10, .Llg_nb
    movi    a10, 2; beq a6, a10, .Llg_rp2
    movi    a10, 3; beq a6, a10, .Llg_rp3
    j       .Llg_rp4

.Llg_rp0:
    addi    a10, sp, 32; movi a11, .Ls_id_hash; call8 _fmt_cstr
    addi    a11, a3, NODE_OFF_PUB_KEY; movi a12, 2; call8 _fmt_hex
    l16ui   a9, a5, CV_H
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a12, 38; movi a10, 170; bltu a9, a10, 1f; movi a12, 44
1:  mov     a10, a5; movi a11, 14; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 58; movi a10, 170; bltu a9, a10, 2f; movi a13, 70
2:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; l16ui a14, a5, CV_CARDBD; call8 _cv_hline
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_UPTIME_MS; call8 _fmt_uptime
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 66; movi a10, 170; bltu a9, a10, 3f; movi a13, 86
3:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a14, .Ls_lbl_up; addi a15, sp, 80; call8 _cv_kv_row
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 84; movi a10, 170; bltu a9, a10, 4f; movi a13, 112
4:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a14, .Ls_lbl_fw; movi a15, .Ls_fw_passport; call8 _cv_kv_row
    j       .Llg_dots

.Llg_rp2:
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W; srli a12, a8, 1; addi a12, a12, -8
    mov     a10, a5; movi a11, 14; movi a13, 40; movi a14, .Ls_lbl_rx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W; srli a11, a8, 1; addi a11, a11, 6; addi a12, a8, -14
    mov     a10, a5; movi a13, 40; movi a14, .Ls_lbl_tx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_FWD_COUNT; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W; srli a12, a8, 1; addi a12, a12, -8
    mov     a10, a5; movi a11, 14; movi a13, 62; movi a14, .Ls_lbl_fwd; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_ERR_COUNT; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W; srli a11, a8, 1; addi a11, a11, 6; addi a12, a8, -14
    mov     a10, a5; movi a13, 62; movi a14, .Ls_lbl_crc; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; call8 _fmt_airtime_val
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 84; movi a14, .Ls_lbl_air; addi a15, sp, 80; call8 _cv_kv_row
    j       .Llg_dots

.Llg_rp3:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz
    l16ui   a9, a5, CV_H
    movi    a10, 3; s8i a10, a5, CV_SCALE
    movi    a12, 38; movi a10, 170; bltu a9, a10, 1f; movi a12, 44
1:  mov     a10, a5; movi a11, 14; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    addi    a11, a10, 6; movi a10, 2; s8i a10, a5, CV_SCALE
    l16ui   a9, a5, CV_H
    movi    a12, 45; movi a10, 170; bltu a9, a10, 2f; movi a12, 51
2:  mov     a10, a5; movi a13, .Ls_mhz; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    l16ui   a9, a5, CV_H
    movi    a12, 68; movi a10, 170; bltu a9, a10, 3f; movi a12, 80
3:  mov     a10, a5; movi a11, 14; addi a13, sp, 32; call8 _cv_text_fg

    addi    a10, sp, 32; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p; movi a11, .Ls_sp_dbm; call8 _fmt_cstr
    addi    a10, sp, 80; movi a11, 1; call8 _fmt_noise
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 86; movi a10, 170; bltu a9, a10, 4f; movi a13, 104
4:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Llg_dots

.Llg_rp4:
    addi    a10, sp, 80; mov a11, a3; call8 _fmt_powersave_val
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 40; movi a10, 170; bltu a9, a10, 1f; movi a13, 46
1:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a14, .Ls_lbl_powersave; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; call8 _fmt_duty_val
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 60; movi a10, 170; bltu a9, a10, 2f; movi a13, 70
2:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a14, .Ls_lbl_duty; addi a15, sp, 80; call8 _cv_kv_row
    l16ui   a9, a5, CV_H
    mov     a10, a5; movi a11, 14; addi a12, a9, -36; movi a13, 16; movi a14, .Ls_act_ble_win; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_ota_prompt:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    addi    a10, sp, 80; movi a11, 0; s8i a11, a10, 0
    movi    a11, g_ui_ota_src; beqz a11, 1f
    l8ui    a12, a11, 0; beqz a12, 1f
    call8   _fmt_cstr
    l32i    a12, sp, 136; beqz a12, 2f
    movi    a11, .Ls_middot_sp; call8 _fmt_cstr
1:  l32i    a11, sp, 136; beqz a11, 2f
    srli    a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
2:  l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a12, 40; movi a10, 170; bltu a9, a10, 3f; movi a12, 46
3:  mov     a10, a5; addi a11, a8, -14; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    addi    a10, a8, -78; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a12, 36; movi a10, 170; bltu a9, a10, 4f; movi a12, 42
4:  mov     a10, a5; movi a11, 14; l32i a13, sp, 140; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX

    movi    a12, 56; movi a10, 170; bltu a9, a10, 5f; movi a12, 74
5:  mov     a10, a5; movi a11, 14; movi a13, .Ls_ota_ask; call8 _cv_text_fg
    l16ui   a9, a5, CV_H
    movi    a12, 70; movi a10, 170; bltu a9, a10, 6f; movi a12, 96
6:  mov     a10, a5; movi a11, 14; movi a13, .Ls_ota_cancel_s; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    l16ui   a9, a5, CV_H
    mov     a10, a5; movi a11, 14; addi a12, a9, -36; movi a13, 16; movi a14, .Ls_ota_accept_s; call8 _cv_hold_pill
    j       .Lsrf_ok

.Llg_ota_status:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    l16ui   a8, a5, CV_W
    l32i    a11, sp, 128; movi a12, OTA_UI_READY; bne a11, a12, 1f
    movi    a12, 220; bgeu a8, a12, 1f; movi a10, .Ls_ota_rdy_s
1:  s32i    a10, sp, 152

    addi    a10, sp, 80; l32i a11, sp, 128; l32i a12, sp, 132; l32i a13, sp, 136; call8 _fmt_ota_right
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a12, 38; movi a10, 170; bltu a9, a10, 2f; movi a12, 44
2:  mov     a10, a5; addi a11, a8, -14; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    addi    a10, a8, -64; s16i a10, a5, CV_XMAX
    movi    a12, 38; movi a10, 170; bltu a9, a10, 3f; movi a12, 44
3:  mov     a10, a5; movi a11, 14; l32i a13, sp, 152; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX

    movi    a12, 60; movi a10, 170; bltu a9, a10, 4f; movi a12, 72
4:  addi    a13, a8, -28; movi a10, (16 << 16); or a13, a13, a10
    mov     a10, a5; movi a11, 14; l32i a14, sp, 132; l32i a15, sp, 136; call8 _cv_progress

    addi    a10, sp, 32; l32i a11, sp, 132; srli a11, a11, 10; call8 _fmt_u32_p
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    l32i    a11, sp, 136; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 84; movi a10, 170; bltu a9, a10, 5f; movi a13, 102
5:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; addi a14, sp, 32; l32i a15, sp, 140; call8 _cv_kv_row

    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 170; bltu a9, a10, .Lsrf_ok
    movi    a15, g_ui_ota_src; beqz a15, .Lsrf_ok
    l8ui    a10, a15, 0; beqz a10, .Lsrf_ok
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 126; movi a14, .Ls_lbl_src; call8 _cv_kv_row
    j       .Lsrf_ok

.Llg_ble_pin:
    mov     a10, a5; movi a11, 16; movi a12, 42; movi a13, 1; call8 _cv_icon_ble
    mov     a10, a5; movi a11, 38; movi a12, 45; movi a13, .Ls_ble_enter; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    addi    a10, sp, 32; call8 _fmt_ble_pin6
    movi    a10, 3; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 24; movi a12, 68; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    j       .Lsrf_ok

.Llg_dots:
.Lsrf_ok:
    movi    a2, 1
    retw.n
.Lsrf_dark:
    movi    a2, 0
    retw.n
    .size mc_ui_render_surface, .-mc_ui_render_surface

/* ============================================================================
 * Read-Only UI Strings & 5x7 ASCII + Cyrillic Fonts
 * ============================================================================ */
    .section .rodata
#include "rodata/ui_resources.inc"
