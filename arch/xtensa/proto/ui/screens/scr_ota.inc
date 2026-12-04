/* ============================================================================
 * UI Screen: OTA Screens (Check Tab, Confirm Prompt & Progress)
 * Inherited from mc_ui_render_surface (arch/xtensa/proto/ui/ui_render.inc):
 *   a2=ui, a3=node, a4=now_ms, a5=&CvCtx(sp+0), a6=page, a7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_cp_ota:
    l32i    a8, sp, 128; bnez a8, .Loled_ota_status
    movi    a8, g_ui_ota_total; beqz a8, 1f
    l32i    a8, a8, 0; bnez a8, .Loled_ota_status
1:  addi    a10, sp, 32; addi a11, sp, 36; addi a12, sp, 40; call8 _ui_ota_chk_info
    s32i    a10, sp, 44
    mov     a10, a5; movi a11, 1; movi a12, 16; l32i a13, sp, 32; call8 _cv_text_fg
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 30; l32i a14, sp, 36; l32i a15, sp, 40; call8 _cv_kv_row
    l32i    a8, sp, 44; beqz a8, .Lsrf_ok
    mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, 13; movi a14, .Ls_act_ota_chk; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_prompt:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    movi    a8, 88; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 1; movi a12, 15; l32i a13, sp, 140; call8 _cv_text_fg
    movi    a8, 128; s16i a8, a5, CV_XMAX
    movi    a13, g_ui_ota_src; beqz a13, 1f
    l8ui    a8, a13, 0; beqz a8, 1f
    mov     a10, a5; movi a11, 127; movi a12, 15; movi a14, 1; call8 _cv_right_col
1:  mov     a10, a5; movi a11, 1; movi a12, 28; movi a13, .Ls_ota_cancel_s; call8 _cv_text_fg
    l32i    a11, sp, 136; beqz a11, 2f
    addi    a10, sp, 80; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    mov     a10, a5; movi a11, 127; movi a12, 28; addi a13, sp, 80; movi a14, 1; call8 _cv_right_col
2:  mov     a10, a5; movi a11, 12; movi a12, 44; movi a13, 14; movi a14, .Ls_ota_accept_s; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_status:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    s32i    a10, sp, 152
    addi    a10, sp, 80; l32i a11, sp, 128; l32i a12, sp, 132; l32i a13, sp, 136; call8 _fmt_ota_right
    mov     a10, a5; movi a11, 127; movi a12, 15; addi a13, sp, 80; movi a14, 1; call8 _cv_right_col
    movi    a9, 96; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 1; movi a12, 15; l32i a13, sp, 152; call8 _cv_text_fg
    movi    a9, 128; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 0; movi a12, 28; movi a13, (128 | (12 << 16)); l32i a14, sp, 132; l32i a15, sp, 136; call8 _cv_progress
    addi    a10, sp, 32; l32i a11, sp, 132; srli a11, a11, 10; call8 _fmt_u32_p
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    l32i    a11, sp, 136; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 46; addi a14, sp, 32; l32i a15, sp, 140; call8 _cv_kv_row
    j       .Lsrf_ok

/* --- TFT 160x80 (RGB565) --- */
.Lt160_cp_ota:
    l32i    a8, sp, 128; bnez a8, .Lt160_ota_status
    movi    a8, g_ui_ota_total; beqz a8, 1f
    l32i    a8, a8, 0; bnez a8, .Lt160_ota_status
1:  addi    a10, sp, 32; addi a11, sp, 36; addi a12, sp, 40; call8 _ui_ota_chk_info
    s32i    a10, sp, 44
    mov     a10, a5; movi a11, 10; movi a12, 23; l32i a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 38; l32i a14, sp, 36; l32i a15, sp, 40; call8 _cv_kv_row
    l32i    a8, sp, 44; beqz a8, .Lt160_dots
    mov     a10, a5; movi a11, 10; movi a12, 52; movi a13, 13; movi a14, .Ls_act_ota_chk; call8 _cv_hold_pill
    j       .Lt160_dots

.Lt160_ota_prompt:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    addi    a10, sp, 80; movi a8, 0; s8i a8, a10, 0
    movi    a11, g_ui_ota_src; beqz a11, 1f
    l8ui    a8, a11, 0; beqz a8, 1f
    call8   _fmt_cstr
    l32i    a8, sp, 136; beqz a8, 2f
    movi    a11, .Ls_middot_sp; call8 _fmt_cstr
1:  l32i    a11, sp, 136; beqz a11, 2f
    srli    a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
2:  mov     a10, a5; movi a11, 150; movi a12, 23; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    movi    a8, 88; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 23; l32i a13, sp, 140; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a8, 160; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 38; movi a13, .Ls_ota_cancel_s; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 10; movi a12, 54; movi a13, 14; movi a14, .Ls_ota_accept_s; call8 _cv_hold_pill
    j       .Lsrf_ok

.Lt160_ota_status:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    s32i    a10, sp, 152
    addi    a10, sp, 80; l32i a11, sp, 128; l32i a12, sp, 132; l32i a13, sp, 136; call8 _fmt_ota_right
    mov     a10, a5; movi a11, 150; movi a12, 24; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col
    movi    a9, 114; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 24; l32i a13, sp, 152; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a9, 160; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 39; movi a13, (140 | (13 << 16)); l32i a14, sp, 132; l32i a15, sp, 136; call8 _cv_progress
    addi    a10, sp, 32; l32i a11, sp, 132; srli a11, a11, 10; call8 _fmt_u32_p
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    l32i    a11, sp, 136; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 58; addi a14, sp, 32; l32i a15, sp, 140; call8 _cv_kv_row
    j       .Lsrf_ok

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_cp_ota:
    l32i    a10, sp, 128; bnez a10, .Llg_ota_status
    movi    a10, g_ui_ota_total; beqz a10, 1f
    l32i    a10, a10, 0; bnez a10, .Llg_ota_status
1:  addi    a10, sp, 32; addi a11, sp, 36; addi a12, sp, 40; call8 _ui_ota_chk_info
    s32i    a10, sp, 44
    l16ui   a9, a5, CV_H
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a12, 38; movi a10, 170; bltu a9, a10, 2f; movi a12, 44
2:  mov     a10, a5; movi a11, 14; l32i a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 62; movi a10, 170; bltu a9, a10, 3f; movi a13, 74
3:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; l32i a14, sp, 36; l32i a15, sp, 40; call8 _cv_kv_row
    l32i    a8, sp, 44; beqz a8, .Llg_dots
    l16ui   a9, a5, CV_H
    mov     a10, a5; movi a11, 14; addi a12, a9, -36; movi a13, 16; movi a14, .Ls_act_ota_chk; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_ota_prompt:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    addi    a10, sp, 80; movi a11, 0; s8i a11, a10, 0
    movi    a11, g_ui_ota_src; beqz a11, 1f
    l8ui    a12, a11, 0; beqz a12, 1f
    call8   _fmt_cstr
    l32i    a12, sp, 136; beqz a12, 2f
    movi    a11, .Ls_middot_sp; call8 _fmt_cstr
1:  l32i    a11, sp, 136; beqz a11, 2f
    srli    a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
2:  l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a12, 40; movi a10, 170; bltu a9, a10, 3f; movi a12, 46
3:  mov     a10, a5; addi a11, a8, -14; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    addi    a10, a8, -78; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a12, 36; movi a10, 170; bltu a9, a10, 4f; movi a12, 42
4:  mov     a10, a5; movi a11, 14; l32i a13, sp, 140; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX

    movi    a12, 56; movi a10, 170; bltu a9, a10, 5f; movi a12, 74
5:  mov     a10, a5; movi a11, 14; movi a13, .Ls_ota_ask; call8 _cv_text_fg
    l16ui   a9, a5, CV_H
    movi    a12, 70; movi a10, 170; bltu a9, a10, 6f; movi a12, 96
6:  mov     a10, a5; movi a11, 14; movi a13, .Ls_ota_cancel_s; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    l16ui   a9, a5, CV_H
    mov     a10, a5; movi a11, 14; addi a12, a9, -36; movi a13, 16; movi a14, .Ls_ota_accept_s; call8 _cv_hold_pill
    j       .Lsrf_ok

.Llg_ota_status:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    l16ui   a8, a5, CV_W
    l32i    a11, sp, 128; movi a12, OTA_UI_READY; bne a11, a12, 1f
    movi    a12, 220; bgeu a8, a12, 1f; movi a10, .Ls_ota_rdy_s
1:  s32i    a10, sp, 152

    addi    a10, sp, 80; l32i a11, sp, 128; l32i a12, sp, 132; l32i a13, sp, 136; call8 _fmt_ota_right
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a12, 38; movi a10, 170; bltu a9, a10, 2f; movi a12, 44
2:  mov     a10, a5; addi a11, a8, -14; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    addi    a10, a8, -64; s16i a10, a5, CV_XMAX
    movi    a12, 38; movi a10, 170; bltu a9, a10, 3f; movi a12, 44
3:  mov     a10, a5; movi a11, 14; l32i a13, sp, 152; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX

    movi    a12, 60; movi a10, 170; bltu a9, a10, 4f; movi a12, 72
4:  addi    a13, a8, -28; movi a10, (16 << 16); or a13, a13, a10
    mov     a10, a5; movi a11, 14; l32i a14, sp, 132; l32i a15, sp, 136; call8 _cv_progress

    addi    a10, sp, 32; l32i a11, sp, 132; srli a11, a11, 10; call8 _fmt_u32_p
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    l32i    a11, sp, 136; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 84; movi a10, 170; bltu a9, a10, 5f; movi a13, 102
5:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; addi a14, sp, 32; l32i a15, sp, 140; call8 _cv_kv_row

    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 170; bltu a9, a10, .Lsrf_ok
    movi    a15, g_ui_ota_src; beqz a15, .Lsrf_ok
    l8ui    a10, a15, 0; beqz a10, .Lsrf_ok
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 126; movi a14, .Ls_lbl_src; call8 _cv_kv_row
    j       .Lsrf_ok
