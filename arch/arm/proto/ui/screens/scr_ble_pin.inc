/* ============================================================================
 * UI Screen: BLE Pairing PIN Modal Screen
 * Inherited from mc_ui_render_surface (arch/arm/proto/ui/ui_render.inc):
 *   r4=ui, r5=node, r6=now_ms, r7=buf, r8=page, r9=&CvCtx(sp+16), r10=is_comp, r11=page_cnt
 *   sp+48..95=str_buf1(48B), sp+96..143=str_buf2(48B), sp+144=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_ble_pin:
    mov     r0, r9; movs r1, #6; movs r2, #18; movs r3, #1; bl _cv_icon_ble
    mov     r0, r9; movs r1, #26; movs r2, #17; ldr r3, =.Ls_ble_enter; bl _cv_text_fg
    add     r0, sp, #48; bl _fmt_ble_pin6
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #26; movs r2, #32; add r3, sp, #48; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Lsrf_ok

    .ltorg

/* --- TFT 160x80 (RGB565) --- */
.Lt160_ble_pin:
    mov     r0, r9; movs r1, #14; movs r2, #35; movs r3, #1; bl _cv_icon_ble
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #36; movs r2, #25; ldr r3, =.Ls_ble_enter; bl _cv_text_col
    add     r0, sp, #48; bl _fmt_ble_pin6
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #36; movs r2, #40; add r3, sp, #48; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Lsrf_ok

    .ltorg

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_ble_pin:
    mov     r0, r9; movs r1, #16; movs r2, #42; movs r3, #1; bl _cv_icon_ble
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #38; movs r2, #45; ldr r3, =.Ls_ble_enter; bl _cv_text_col
    add     r0, sp, #48; bl _fmt_ble_pin6
    movs    r0, #3; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #24; movs r2, #68; add r3, sp, #48; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Lsrf_ok

    .ltorg
