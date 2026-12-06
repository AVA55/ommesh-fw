/* ============================================================================
 * UI Screen: Messages Feed Screen (Companion Page 1)
 * Inherited from mc_ui_render_surface (arch/rv32/proto/ui/ui_render.inc):
 *   s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0), s6=page, s7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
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

/* --- TFT 160x80 (RGB565) --- */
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

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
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
    addi    a1, s9, -36; srli a1, a1, 1
    addi    a2, s10, 26; srli a2, a2, 1; addi a2, a2, -24
    mv      a0, s5; li a3, 36; li a4, 24; li a5, 0; call _cv_icon_env
    li      t0, 2; sb t0, CV_SCALE(s5)
    srli    a1, s9, 1; addi a2, s10, 26; srli a2, a2, 1; addi a2, a2, 6
    mv      a0, s5; la a3, .Ls_no_msgs; lhu a4, CV_DIM(s5); call _cv_center_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Llg_dots
