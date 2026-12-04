/* ============================================================================
 * UI Screen: Radio Parameters Screen (Freq / BW / SF / TX)
 * Inherited from mc_ui_render_surface (arch/xtensa/proto/ui/ui_render.inc):
 *   a2=ui, a3=node, a4=now_ms, a5=&CvCtx(sp+0), a6=page, a7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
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

/* --- TFT 160x80 (RGB565) --- */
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

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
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
