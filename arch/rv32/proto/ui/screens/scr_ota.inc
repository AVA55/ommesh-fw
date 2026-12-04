/* ============================================================================
 * UI Screen: OTA Screens (Check Tab, Confirm Prompt & Progress)
 * Inherited from mc_ui_render_surface (arch/rv32/proto/ui/ui_render.inc):
 *   s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0), s6=page, s7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_cp_ota:
    lw      t0, 128(sp); bnez t0, .Loled_ota_status
    la      t0, .Lw_ota_total; lw t0, 0(t0); beqz t0, 1f
    lw      t0, 0(t0); bnez t0, .Loled_ota_status
1:  addi    a0, sp, 32; addi a1, sp, 36; addi a2, sp, 40; call _ui_ota_chk_info
    sw      a0, 44(sp)
    mv      a0, s5; li a1, 1; li a2, 16; lw a3, 32(sp); call _cv_text_fg
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 30; lw a4, 36(sp); lw a5, 40(sp); call _cv_kv_row
    lw      t0, 44(sp); beqz t0, .Lsrf_ok
    mv      a0, s5; li a1, 0; li a2, 49; li a3, 13; la a4, .Ls_act_ota_chk; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_prompt:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    li      t0, 88; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 1; li a2, 15; lw a3, 140(sp); call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)

    la      t0, .Lw_ota_src; lw a3, 0(t0); beqz a3, 1f
    lbu     t0, 0(a3); beqz t0, 1f
    mv      a0, s5; li a1, 127; li a2, 15; li a4, 1; call _cv_right_col
1:  mv      a0, s5; li a1, 1; li a2, 28; la a3, .Ls_ota_cancel_s; call _cv_text_fg
    lw      a1, 136(sp); beqz a1, 2f
    addi    a0, sp, 80; srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    mv      a0, s5; li a1, 127; li a2, 28; addi a3, sp, 80; li a4, 1; call _cv_right_col
2:  mv      a0, s5; li a1, 12; li a2, 44; li a3, 14; la a4, .Ls_ota_accept_s; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_status:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    mv      s9, a0
    addi    a0, sp, 80; lw a1, 128(sp); lw a2, 132(sp); lw a3, 136(sp); call _fmt_ota_right
    mv      a0, s5; li a1, 127; li a2, 15; addi a3, sp, 80; li a4, 1; call _cv_right_col
    li      t0, 96; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 1; li a2, 15; mv a3, s9; call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 0; li a2, 28; li a3, 128; li a4, 12; lw a5, 132(sp); lw a6, 136(sp); call _cv_progress
    addi    a0, sp, 32; lw a1, 132(sp); srli a1, a1, 10; call _fmt_u32_p
    la      a1, .Ls_sl_sp; call _fmt_cstr
    lw      a1, 136(sp); srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 46; addi a4, sp, 32; lw a5, 140(sp); call _cv_kv_row
    j       .Lsrf_ok

/* --- TFT 160x80 (RGB565) --- */
.Lt160_cp_ota:
    lw      t0, 128(sp); bnez t0, .Lt160_ota_status
    la      t0, .Lw_ota_total; lw t0, 0(t0); beqz t0, 1f
    lw      t0, 0(t0); bnez t0, .Lt160_ota_status
1:  addi    a0, sp, 32; addi a1, sp, 36; addi a2, sp, 40; call _ui_ota_chk_info
    sw      a0, 44(sp)
    mv      a0, s5; li a1, 10; li a2, 23; lw a3, 32(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 38; lw a4, 36(sp); lw a5, 40(sp); call _cv_kv_row
    lw      t0, 44(sp); beqz t0, .Lt160_dots
    mv      a0, s5; li a1, 10; li a2, 52; li a3, 13; la a4, .Ls_act_ota_chk; call _cv_hold_pill
    j       .Lt160_dots

.Lt160_ota_prompt:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    addi    a0, sp, 80; sb zero, 0(a0)
    la      t0, .Lw_ota_src; lw a1, 0(t0); beqz a1, 1f
    lbu     t0, 0(a1); beqz t0, 1f
    call    _fmt_cstr
    lw      t0, 136(sp); beqz t0, 2f
    la      a1, .Ls_middot_sp; call _fmt_cstr
1:  lw      a1, 136(sp); beqz a1, 2f
    srli    a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
2:  mv      a0, s5; li a1, 150; li a2, 23; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    li      t0, 88; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 23; lw a3, 140(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 160; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 38; la a3, .Ls_ota_cancel_s; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 10; li a2, 54; li a3, 14; la a4, .Ls_ota_accept_s; call _cv_hold_pill
    j       .Lsrf_ok

.Lt160_ota_status:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    mv      s9, a0
    addi    a0, sp, 80; lw a1, 128(sp); lw a2, 132(sp); lw a3, 136(sp); call _fmt_ota_right
    mv      a0, s5; li a1, 150; li a2, 24; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col
    li      t0, 114; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 24; mv a3, s9; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 160; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 39; li a3, 140; li a4, 13; lw a5, 132(sp); lw a6, 136(sp); call _cv_progress
    addi    a0, sp, 32; lw a1, 132(sp); srli a1, a1, 10; call _fmt_u32_p
    la      a1, .Ls_sl_sp; call _fmt_cstr
    lw      a1, 136(sp); srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 58; addi a4, sp, 32; lw a5, 140(sp); call _cv_kv_row
    j       .Lsrf_ok

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_cp_ota:
    lw      t0, 128(sp); bnez t0, .Llg_ota_status
    la      t0, .Lw_ota_total; lw t0, 0(t0); beqz t0, 1f
    lw      t0, 0(t0); bnez t0, .Llg_ota_status
1:  addi    a0, sp, 32; addi a1, sp, 36; addi a2, sp, 40; call _ui_ota_chk_info
    sw      a0, 44(sp)
    li      t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 2f; li a2, 44
2:  mv      a0, s5; li a1, 14; lw a3, 32(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    li      a3, 62; li t0, 170; bltu s10, t0, 3f; li a3, 74
3:  mv      a0, s5; li a1, 14; addi a2, s9, -14; lw a4, 36(sp); lw a5, 40(sp); call _cv_kv_row
    lw      t0, 44(sp); beqz t0, .Llg_dots
    mv      a0, s5; li a1, 14; addi a2, s10, -36; li a3, 16; la a4, .Ls_act_ota_chk; call _cv_hold_pill
    j       .Llg_dots

.Llg_ota_prompt:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    addi    a0, sp, 80; sb zero, 0(a0)
    la      t0, .Lw_ota_src; lw a1, 0(t0); beqz a1, 1f
    lbu     t0, 0(a1); beqz t0, 1f
    call    _fmt_cstr
    lw      t0, 136(sp); beqz t0, 2f
    la      a1, .Ls_middot_sp; call _fmt_cstr
1:  lw      a1, 136(sp); beqz a1, 2f
    srli    a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
2:  li      a2, 40; li t0, 170; bltu s10, t0, 3f; li a2, 46
3:  mv      a0, s5; addi a1, s9, -14; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    addi    t0, s9, -78; sh t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 36; li t0, 170; bltu s10, t0, 4f; li a2, 42
4:  mv      a0, s5; li a1, 14; lw a3, 140(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)

    li      a2, 56; li t0, 170; bltu s10, t0, 5f; li a2, 74
5:  mv      a0, s5; li a1, 14; la a3, .Ls_ota_ask; call _cv_text_fg
    li      a2, 70; li t0, 170; bltu s10, t0, 6f; li a2, 96
6:  mv      a0, s5; li a1, 14; la a3, .Ls_ota_cancel_s; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 14; addi a2, s10, -36; li a3, 16; la a4, .Ls_ota_accept_s; call _cv_hold_pill
    j       .Lsrf_ok

.Llg_ota_status:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    lw      t0, 128(sp); li t1, OTA_UI_READY; bne t0, t1, 1f
    li      t1, 220; bgeu s9, t1, 1f; la a0, .Ls_ota_rdy_s
1:  mv      s6, a0                      /* stage_cstr */

    addi    a0, sp, 80; lw a1, 128(sp); lw a2, 132(sp); lw a3, 136(sp); call _fmt_ota_right
    li      t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 2f; li a2, 44
2:  mv      a0, s5; addi a1, s9, -14; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    addi    t0, s9, -64; sh t0, CV_XMAX(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 3f; li a2, 44
3:  mv      a0, s5; li a1, 14; mv a3, s6; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)

    li      a2, 60; li t0, 170; bltu s10, t0, 4f; li a2, 72
4:  mv      a0, s5; li a1, 14; addi a3, s9, -28; li a4, 16; lw a5, 132(sp); lw a6, 136(sp); call _cv_progress

    addi    a0, sp, 32; lw a1, 132(sp); srli a1, a1, 10; call _fmt_u32_p
    la      a1, .Ls_sl_sp; call _fmt_cstr
    lw      a1, 136(sp); srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    li      a3, 84; li t0, 170; bltu s10, t0, 5f; li a3, 102
5:  mv      a0, s5; li a1, 14; addi a2, s9, -14; addi a4, sp, 32; lw a5, 140(sp); call _cv_kv_row

    li      t0, 170; bltu s10, t0, .Lsrf_ok
    la      t0, .Lw_ota_src; lw a5, 0(t0); beqz a5, .Lsrf_ok
    lbu     t0, 0(a5); beqz t0, .Lsrf_ok
    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 126; la a4, .Ls_lbl_src; call _cv_kv_row
    j       .Lsrf_ok
