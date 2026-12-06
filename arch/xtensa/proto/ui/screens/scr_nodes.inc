/* ============================================================================
 * UI Screen: Nodes / Neighbors Screen (Companion & Repeater Page)
 * Inherited from mc_ui_render_surface (arch/xtensa/proto/ui/ui_render.inc):
 *   a2=ui, a3=node, a4=now_ms, a5=&CvCtx(sp+0), a6=page, a7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_nb:
    l32i    a8, a3, NODE_OFF_NEIGHBOR_COUNT; bnez a8, 1f
    mov     a10, a5; movi a11, 64; movi a12, 31; movi a13, .Ls_pusto; movi a14, 1; call8 _cv_center_col
    j       .Loled_dots
1:  movi    a9, 3; bltu a8, a9, 2f; mov a8, a9
2:  s32i    a8, sp, 132; movi a9, 0; s32i a9, sp, 136
3:  l32i    a9, sp, 136; l32i a8, sp, 132; bgeu a9, a8, .Loled_dots
    mov     a10, a3; mov a11, a9; addi a12, sp, 32; addi a13, sp, 80; movi a14, 0; call8 _fmt_nbr_entry
    l32i    a9, sp, 136; movi a13, 12; mull a13, a9, a13; addi a13, a13, 16
    mov     a10, a5; movi a11, 2; movi a12, 126; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    l32i    a9, sp, 136; addi a9, a9, 1; s32i a9, sp, 136; j 3b

/* --- TFT 160x80 (RGB565) --- */
.Lt160_nb:
    l32i    a8, a3, NODE_OFF_NEIGHBOR_COUNT; bnez a8, 1f
    mov     a10, a5; movi a11, 80; movi a12, 40; movi a13, .Ls_pusto; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    j       .Lt160_dots
1:  movi    a9, 3; bltu a8, a9, 2f; mov a8, a9
2:  s32i    a8, sp, 132; movi a9, 0; s32i a9, sp, 136
3:  l32i    a9, sp, 136; l32i a8, sp, 132; bgeu a9, a8, .Lt160_dots
    mov     a10, a3; mov a11, a9; addi a12, sp, 32; addi a13, sp, 80; movi a14, 1; call8 _fmt_nbr_entry
    l32i    a9, sp, 136; movi a13, 15; mull a13, a9, a13; addi a13, a13, 23
    mov     a10, a5; movi a11, 10; movi a12, 150; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    l32i    a9, sp, 136; addi a9, a9, 1; s32i a9, sp, 136; j 3b

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_nb:
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    l32i    a10, a3, NODE_OFF_NEIGHBOR_COUNT; bnez a10, 1f
    movi    a10, 2; s8i a10, a5, CV_SCALE
    srli    a11, a8, 1; addi a12, a9, 12; srli a12, a12, 1
    mov     a10, a5; movi a13, .Ls_pusto; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    j       .Llg_dots
1:  movi    a11, 3; movi a12, 170; bltu a9, a12, 2f; movi a11, 4
2:  bltu    a10, a11, 3f; mov a10, a11
3:  s32i    a10, sp, 132; movi a11, 0; s32i a11, sp, 136
4:  l32i    a11, sp, 136; l32i a10, sp, 132; bgeu a11, a10, .Llg_dots
    mov     a10, a3; addi a12, sp, 32; addi a13, sp, 80; movi a14, 1; call8 _fmt_nbr_entry
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    l32i    a11, sp, 136
    movi    a10, 20; movi a12, 170; bltu a9, a12, 5f; movi a10, 24
5:  mull    a13, a11, a10; addi a13, a13, 40
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    l32i    a11, sp, 136; addi a11, a11, 1; s32i a11, sp, 136; j 4b
