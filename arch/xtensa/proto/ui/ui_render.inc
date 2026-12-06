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
    movi    a10, 2; s8i a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -6; movi a12, 4; addi a13, sp, 32; l16ui a14, a5, CV_FG; call8 _cv_right_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
4:  beqz    a7, 5f
    movi    a10, UI_PAGE_OTA_STATUS; bgeu a6, a10, 5f
    l16ui   a8, a5, CV_W
    l32i    a10, sp, 148
    addi    a11, a8, -20; beqz a10, 41f; addi a11, a8, -78
41: mov     a10, a5; movi a12, 3; movi a13, 1; call8 _cv_icon_ble
5:  mov     a10, a3; mov a11, a7; mov a12, a6; call8 _resolve_title
    mov     a13, a10
    l16ui   a8, a5, CV_W
    addi    a10, a8, -64
    beqz    a7, 6f
    movi    a11, UI_PAGE_OTA_STATUS; bgeu a6, a11, 6f; addi a10, a8, -82
6:  l32i    a11, sp, 148; bnez a11, 61f; addi a10, a10, 58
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

/* ============================================================================
 * Modular UI Screen Renderers (OLED 128x64, TFT 160x80, Large 240x135 / EPD)
 * ============================================================================ */
#include "screens/scr_home.inc"
#include "screens/scr_messages.inc"
#include "screens/scr_nodes.inc"
#include "screens/scr_radio.inc"
#include "screens/scr_gps.inc"
#include "screens/scr_ota.inc"
#include "screens/scr_advert.inc"
#include "screens/scr_repeater.inc"
#include "screens/scr_ble_pin.inc"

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
