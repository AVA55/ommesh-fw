/* ============================================================================
 * UI Screen: Repeater Screens (Status, Radio, Traffic & BLE Window)
 * Inherited from mc_ui_render_surface (arch/rv32/proto/ui/ui_render.inc):
 *   s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0), s6=page, s7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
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

/* --- TFT 160x80 (RGB565) --- */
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

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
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
