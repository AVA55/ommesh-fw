/* ============================================================================
 * UI Screen: GPS Status & Toggle Screen (Companion Page 4)
 * Inherited from mc_ui_render_surface (arch/rv32/proto/ui/ui_render.inc):
 *   s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0), s6=page, s7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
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

/* --- TFT 160x80 (RGB565) --- */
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

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_gps:
    mv      a0, s1; addi a1, sp, 80; call _ui_gps_info
    sw      a0, 132(sp)
    li      t0, 1; beq a0, t0, .Llg_gps_fix

    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 38; addi a3, sp, 80; call _cv_text_fg
    lw      t0, 132(sp); li t1, 2
    la      a3, .Ls_gps_wait; bne t0, t1, 1f; la a3, .Ls_gps_pwr_off
1:  mv      a0, s5; li a1, 14; li a2, 58; lhu a4, CV_DIM(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 82; li a3, 14; call _cv_sat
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
