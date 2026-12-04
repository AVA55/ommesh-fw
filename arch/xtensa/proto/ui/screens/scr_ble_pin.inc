/* ============================================================================
 * UI Screen: BLE Pairing PIN Modal Screen
 * Inherited from mc_ui_render_surface (arch/xtensa/proto/ui/ui_render.inc):
 *   a2=ui, a3=node, a4=now_ms, a5=&CvCtx(sp+0), a6=page, a7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_ble_pin:
    mov     a10, a5; movi a11, 6; movi a12, 18; movi a13, 1; call8 _cv_icon_ble
    mov     a10, a5; movi a11, 26; movi a12, 17; movi a13, .Ls_ble_enter; call8 _cv_text_fg
    addi    a10, sp, 32; call8 _fmt_ble_pin6
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 26; movi a12, 32; addi a13, sp, 32; call8 _cv_text_fg
    movi    a8, 1; s8i a8, a5, CV_SCALE
    j       .Lsrf_ok

/* --- TFT 160x80 (RGB565) --- */
.Lt160_ble_pin:
    mov     a10, a5; movi a11, 14; movi a12, 35; movi a13, 1; call8 _cv_icon_ble
    mov     a10, a5; movi a11, 36; movi a12, 25; movi a13, .Ls_ble_enter; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    addi    a10, sp, 32; call8 _fmt_ble_pin6
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 36; movi a12, 40; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a8, 1; s8i a8, a5, CV_SCALE
    j       .Lsrf_ok

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_ble_pin:
    mov     a10, a5; movi a11, 16; movi a12, 42; movi a13, 1; call8 _cv_icon_ble
    mov     a10, a5; movi a11, 38; movi a12, 45; movi a13, .Ls_ble_enter; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    addi    a10, sp, 32; call8 _fmt_ble_pin6
    movi    a10, 3; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 24; movi a12, 68; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    j       .Lsrf_ok
