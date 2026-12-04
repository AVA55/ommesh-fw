/* ============================================================================
 * UI Screen: Repeater Screens (Status, Radio, Traffic & BLE Window)
 * Inherited from mc_ui_render_surface (arch/xtensa/proto/ui/ui_render.inc):
 *   a2=ui, a3=node, a4=now_ms, a5=&CvCtx(sp+0), a6=page, a7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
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

/* --- TFT 160x80 (RGB565) --- */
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

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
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
