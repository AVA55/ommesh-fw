/* ============================================================================
 * UI Screen: BLE Pairing PIN Modal Screen
 * Inherited from mc_ui_render_surface (arch/rv32/proto/ui/ui_render.inc):
 *   s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0), s6=page, s7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_ble_pin:
    mv      a0, s5; li a1, 6; li a2, 18; li a3, 1; call _cv_icon_ble
    mv      a0, s5; li a1, 26; li a2, 17; la a3, .Ls_ble_enter; call _cv_text_fg
    addi    a0, sp, 32; call _fmt_ble_pin6
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 26; li a2, 32; addi a3, sp, 32; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Lsrf_ok

/* --- TFT 160x80 (RGB565) --- */
.Lt160_ble_pin:
    mv      a0, s5; li a1, 14; li a2, 35; li a3, 1; call _cv_icon_ble
    mv      a0, s5; li a1, 36; li a2, 25; la a3, .Ls_ble_enter; lhu a4, CV_DIM(s5); call _cv_text_col
    addi    a0, sp, 32; call _fmt_ble_pin6
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 36; li a2, 40; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Lsrf_ok

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_ble_pin:
    mv      a0, s5; li a1, 16; li a2, 42; li a3, 1; call _cv_icon_ble
    mv      a0, s5; li a1, 38; li a2, 45; la a3, .Ls_ble_enter; lhu a4, CV_DIM(s5); call _cv_text_col
    addi    a0, sp, 32; call _fmt_ble_pin6
    li      t0, 3; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 24; li a2, 68; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Lsrf_ok
