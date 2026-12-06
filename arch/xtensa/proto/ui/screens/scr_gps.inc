/* ============================================================================
 * UI Screen: GPS Status & Toggle Screen (Companion Page 4)
 * Inherited from mc_ui_render_surface (arch/xtensa/proto/ui/ui_render.inc):
 *   a2=ui, a3=node, a4=now_ms, a5=&CvCtx(sp+0), a6=page, a7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_gps:
    mov     a10, a5; movi a11, 1; movi a12, 15; movi a13, 10; call8 _cv_sat
    mov     a10, a3; addi a11, sp, 80; call8 _ui_gps_info; s32i a10, sp, 132
    mov     a10, a5; movi a11, 15; movi a12, 17; addi a13, sp, 80; call8 _cv_text_fg
    l32i    a8, sp, 132
    movi    a9, 1; beq a8, a9, 1f
    movi    a9, 2; beq a8, a9, 2f
    mov     a10, a5; movi a11, 1; movi a12, 31; movi a13, .Ls_gps_wait; call8 _cv_text_fg; j 3f
2:  mov     a10, a5; movi a11, 1; movi a12, 31; movi a13, .Ls_gps_pwr_off; call8 _cv_text_fg
    mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, 13; movi a14, .Ls_act_gps_on; call8 _cv_hold_pill
    j       .Lsrf_ok
1:  addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LAT; call8 _fmt_udeg
    movi    a11, ','; call8 _fmt_chr; movi a11, ' '; call8 _fmt_chr
    l32i    a11, a3, NODE_OFF_LON; call8 _fmt_udeg
    mov     a10, a5; movi a11, 1; movi a12, 31; addi a13, sp, 32; call8 _cv_text_fg
3:  mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, 13; movi a14, .Ls_act_gps; call8 _cv_hold_pill
    j       .Lsrf_ok

/* --- TFT 160x80 (RGB565) --- */
.Lt160_gps:
    mov     a10, a5; movi a11, 10; movi a12, 23; movi a13, 11; call8 _cv_sat
    mov     a10, a3; addi a11, sp, 80; call8 _ui_gps_info; s32i a10, sp, 132
    mov     a10, a5; movi a11, 26; movi a12, 25; addi a13, sp, 80; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l32i    a8, sp, 132
    movi    a9, 1; beq a8, a9, 1f
    movi    a9, 2; beq a8, a9, 2f
    mov     a10, a5; movi a11, 10; movi a12, 38; movi a13, .Ls_gps_wait; l16ui a14, a5, CV_DIM; call8 _cv_text_col; j 3f
2:  mov     a10, a5; movi a11, 10; movi a12, 38; movi a13, .Ls_gps_pwr_off; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 10; movi a12, 52; movi a13, 13; movi a14, .Ls_act_gps_on; call8 _cv_hold_pill
    j       .Lt160_dots
1:  addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LAT; call8 _fmt_udeg
    movi    a11, ' '; call8 _fmt_chr; l32i a11, a3, NODE_OFF_LON; call8 _fmt_udeg
    mov     a10, a5; movi a11, 10; movi a12, 38; addi a13, sp, 32; call8 _cv_text_fg
3:  mov     a10, a5; movi a11, 10; movi a12, 52; movi a13, 13; movi a14, .Ls_act_gps; call8 _cv_hold_pill
    j       .Lt160_dots

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_gps:
    mov     a10, a3; addi a11, sp, 80; call8 _ui_gps_info
    s32i    a10, sp, 132
    movi    a11, 1; beq a10, a11, .Llg_gps_fix

    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; addi a13, sp, 80; call8 _cv_text_fg
    l32i    a10, sp, 132; movi a11, 2
    movi    a13, .Ls_gps_wait; bne a10, a11, 1f; movi a13, .Ls_gps_pwr_off
1:  mov     a10, a5; movi a11, 14; movi a12, 58; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 82; movi a13, 14; call8 _cv_sat
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    l32i    a10, sp, 132; movi a11, 2
    movi    a14, .Ls_act_gps; bne a10, a11, 2f; movi a14, .Ls_act_gps_on
2:  mov     a10, a5; addi a11, a8, -96; addi a12, a9, -38; movi a13, 17; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_gps_fix:
    addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LAT; call8 _fmt_udeg
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; addi a13, sp, 32; call8 _cv_text_fg
    addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LON; call8 _fmt_udeg
    mov     a10, a5; movi a11, 14; movi a12, 58; addi a13, sp, 32; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 80; movi a13, 14; call8 _cv_sat
    mov     a10, a5; movi a11, 34; movi a12, 84; addi a13, sp, 80; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    mov     a10, a5; addi a11, a8, -96; addi a12, a9, -38; movi a13, 17; movi a14, .Ls_act_gps; call8 _cv_hold_pill
    j       .Llg_dots
