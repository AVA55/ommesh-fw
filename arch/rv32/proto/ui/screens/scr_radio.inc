/* ============================================================================
 * UI Screen: Radio Parameters Screen (Freq / BW / SF / TX)
 * Inherited from mc_ui_render_surface (arch/rv32/proto/ui/ui_render.inc):
 *   s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0), s6=page, s7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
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

/* --- TFT 160x80 (RGB565) --- */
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

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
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
