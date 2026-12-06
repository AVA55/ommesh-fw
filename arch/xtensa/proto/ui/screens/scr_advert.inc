/* ============================================================================
 * UI Screen: Advert Send Screen (Companion Page 6)
 * Inherited from mc_ui_render_surface (arch/xtensa/proto/ui/ui_render.inc):
 *   a2=ui, a3=node, a4=now_ms, a5=&CvCtx(sp+0), a6=page, a7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_adv:
    mov     a10, a5; movi a11, 16; movi a12, 25; movi a13, 10; movi a14, 0; call8 _cv_icon_beacon
    mov     a10, a5; movi a11, 34; movi a12, 17; movi a13, .Ls_adv_local; call8 _cv_text_fg
    call8   _ui_adv_comp_sub
    mov     a13, a10; mov a10, a5; movi a11, 34; movi a12, 29; call8 _cv_text_fg
    mov     a10, a5; movi a11, 0;  movi a12, 49; movi a13, 13; movi a14, .Ls_act_send; call8 _cv_hold_pill
    j       .Lsrf_ok

/* --- TFT 160x80 (RGB565) --- */
.Lt160_adv:
    movi    a14, 1; xor a14, a7, a14
    mov     a10, a5; movi a11, 26; movi a12, 33; movi a13, 11; call8 _cv_icon_beacon
    mov     a10, a5; movi a11, 48; movi a12, 24; movi a13, .Ls_adv_local; call8 _cv_text_fg
    call8   _ui_adv_comp_sub
    mov     a13, a10; mov a10, a5; movi a11, 48; movi a12, 36; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 48; movi a12, 51; movi a13, 13; movi a14, .Ls_act_send; call8 _cv_hold_pill
    j       .Lt160_dots

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_adv:
    movi    a14, 1; xor a14, a7, a14; mov a10, a5; movi a11, 34; movi a12, 56; movi a13, 16; call8 _cv_icon_beacon
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a13, .Ls_adv_flood; beqz a7, 1f; movi a13, .Ls_adv_local
1:  mov     a10, a5; movi a11, 66; movi a12, 40; call8 _cv_text_fg
    beqz    a7, 3f
    call8   _ui_adv_comp_sub
    mov     a13, a10; j 2f
3:  movi    a13, .Ls_adv_fsub
2:  mov     a10, a5; movi a11, 66; movi a12, 60; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    l16ui   a9, a5, CV_H
    mov     a10, a5; movi a11, 66; addi a12, a9, -38; movi a13, 17; movi a14, .Ls_act_send; call8 _cv_hold_pill
    j       .Llg_dots
