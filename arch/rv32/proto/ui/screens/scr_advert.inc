/* ============================================================================
 * UI Screen: Advert Send Screen (Companion Page 6)
 * Inherited from mc_ui_render_surface (arch/rv32/proto/ui/ui_render.inc):
 *   s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0), s6=page, s7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_adv:
    mv      a0, s5; li a1, 16; li a2, 25; li a3, 10; li a4, 0; call _cv_icon_beacon
    mv      a0, s5; li a1, 34; li a2, 17; la a3, .Ls_adv_local; call _cv_text_fg
    call    _ui_adv_comp_sub
    mv      a3, a0; mv a0, s5; li a1, 34; li a2, 29; call _cv_text_fg
    mv      a0, s5; li a1, 0;  li a2, 49; li a3, 13; la a4, .Ls_act_send; call _cv_hold_pill
    j       .Lsrf_ok

/* --- TFT 160x80 (RGB565) --- */
.Lt160_adv:
    xori    a4, s7, 1; mv a0, s5; li a1, 26; li a2, 33; li a3, 11; call _cv_icon_beacon
    mv      a0, s5; li a1, 48; li a2, 24; la a3, .Ls_adv_local; call _cv_text_fg
    call    _ui_adv_comp_sub
    mv      a3, a0; mv a0, s5; li a1, 48; li a2, 36; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 48; li a2, 51; li a3, 13; la a4, .Ls_act_send; call _cv_hold_pill
    j       .Lt160_dots

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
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
