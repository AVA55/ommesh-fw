/* ============================================================================
 * UI Screen: Messages Feed Screen (Companion Page 1)
 * Inherited from mc_ui_render_surface (arch/xtensa/proto/ui/ui_render.inc):
 *   a2=ui, a3=node, a4=now_ms, a5=&CvCtx(sp+0), a6=page, a7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_cp1:
    movi    a10, 0; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Loled_msg_emp
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    mov     a10, a5; movi a11, 126; movi a12, 15; addi a13, sp, 80; movi a14, 1; call8 _cv_right_col
    movi    a8, 98; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 2; movi a12, 15; l32i a13, sp, 132; call8 _cv_text_fg
    movi    a8, 128; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 0; movi a12, 27; movi a13, 2; movi a14, 22; movi a15, 1; call8 _cv_fill_rect
    mov     a10, a5; movi a11, 5; movi a12, 27; movi a13, 122; movi a14, (12 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Loled_dots
.Loled_msg_emp:
    mov     a10, a5; movi a11, 55; movi a12, 18; movi a13, 18; movi a14, 12; movi a15, 0; call8 _cv_icon_env
    mov     a10, a5; movi a11, 64; movi a12, 37; movi a13, .Ls_no_msgs; movi a14, 1; call8 _cv_center_col
    j       .Loled_dots

/* --- TFT 160x80 (RGB565) --- */
.Lt160_cp1:
    movi    a10, 0; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Lt160_msg_emp
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    mov     a10, a5; movi a11, 150; movi a12, 23; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    movi    a8, 118; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 23; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a8, 160; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 9; movi a12, 36; movi a13, 2; movi a14, 24; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    mov     a10, a5; movi a11, 15; movi a12, 37; movi a13, 136; movi a14, (13 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Lt160_dots
.Lt160_msg_emp:
    mov     a10, a5; movi a11, 69; movi a12, 26; movi a13, 22; movi a14, 14; movi a15, 0; call8 _cv_icon_env
    mov     a10, a5; movi a11, 80; movi a12, 48; movi a13, .Ls_no_msgs; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    j       .Lt160_dots

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_cp1:
    movi    a10, 0; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Llg_msg_emp
    l16ui   a9, a5, CV_H
    movi    a11, 2; bltu a10, a11, .Llg_msg_1
    movi    a11, 170; bgeu a9, a11, .Llg_msg_2sq
    movi    a11, 130; bltu a9, a11, .Llg_msg_1

    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 36; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 36; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 48; movi a13, 2; movi a14, 20; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 20; movi a12, 48; addi a13, a8, -34; movi a14, (11 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped

    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 73; l16ui a14, a5, CV_CARDBD; call8 _cv_hline

    movi    a10, 1; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Llg_dots
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 79; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 79; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 91; movi a13, 2; movi a14, 20; l16ui a15, a5, CV_DIM; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 20; movi a12, 91; addi a13, a8, -34; movi a14, (11 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_2sq:
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 42; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; movi a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 58; movi a13, 3; movi a14, 26; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 22; movi a12, 60; addi a13, a8, -36; movi a14, (14 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped

    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 96; l16ui a14, a5, CV_CARDBD; call8 _cv_hline

    movi    a10, 1; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Llg_dots
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 108; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 104; l32i a13, sp, 132; call8 _cv_text_fg
    l16ui   a8, a5, CV_W; movi a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 126; addi a13, a8, -28; movi a14, (14 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_1:
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 42; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -48; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX
    movi    a14, 28; movi a10, 130; bltu a9, a10, 1f; movi a14, 40
1:  mov     a10, a5; movi a11, 14; movi a12, 58; movi a13, 3; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a14, (14 | (2 << 16)); movi a10, 130; bltu a9, a10, 2f; movi a14, (14 | (3 << 16))
2:  mov     a10, a5; movi a11, 22; movi a12, 60; addi a13, a8, -36; l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_emp:
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    addi    a11, a8, -36; srli a11, a11, 1
    addi    a12, a9, 26;  srli a12, a12, 1; addi a12, a12, -24
    mov     a10, a5; movi a13, 36; movi a14, 24; movi a15, 0; call8 _cv_icon_env
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 2; s8i a10, a5, CV_SCALE
    srli    a11, a8, 1; addi a12, a9, 26; srli a12, a12, 1; addi a12, a12, 6
    mov     a10, a5; movi a13, .Ls_no_msgs; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    j       .Llg_dots
