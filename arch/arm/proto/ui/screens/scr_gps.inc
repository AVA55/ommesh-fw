/* ============================================================================
 * UI Screen: GPS Status & Toggle Screen (Companion Page 4)
 * Inherited from mc_ui_render_surface (arch/arm/proto/ui/ui_render.inc):
 *   r4=ui, r5=node, r6=now_ms, r7=buf, r8=page, r9=&CvCtx(sp+16), r10=is_comp, r11=page_cnt
 *   sp+48..95=str_buf1(48B), sp+96..143=str_buf2(48B), sp+144=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_gps:
    mov     r0, r9; movs r1, #1; movs r2, #15; movs r3, #10; bl _cv_sat
    mov     r0, r5; add r1, sp, #96; bl _ui_gps_info
    mov     r6, r0
    mov     r0, r9; movs r1, #15; movs r2, #17; add r3, sp, #96; bl _cv_text_fg
    cmp     r6, #1; beq 1f
    cmp     r6, #2; beq 2f
    mov     r0, r9; movs r1, #1; movs r2, #31; ldr r3, =.Ls_gps_wait; bl _cv_text_fg
    b       3f
2:  mov     r0, r9; movs r1, #1; movs r2, #31; ldr r3, =.Ls_gps_pwr_off; bl _cv_text_fg
    ldr     r0, =.Ls_act_gps_on; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #49; movs r3, #13; bl _cv_hold_pill
    b       .Lsrf_ok
1:  add     r0, sp, #48
    ldr     r1, [r5, #NODE_OFF_LAT]; bl _fmt_udeg
    movs    r1, #','; bl _fmt_chr; movs r1, #' '; bl _fmt_chr
    ldr     r1, [r5, #NODE_OFF_LON]; bl _fmt_udeg
    mov     r0, r9; movs r1, #1; movs r2, #31; add r3, sp, #48; bl _cv_text_fg
3:  ldr     r0, =.Ls_act_gps; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #49; movs r3, #13; bl _cv_hold_pill
    b       .Lsrf_ok

    .ltorg

/* --- TFT 160x80 (RGB565) --- */
.Lt160_gps:
    mov     r0, r9; movs r1, #10; movs r2, #23; movs r3, #11; bl _cv_sat
    mov     r0, r5; add r1, sp, #96; bl _ui_gps_info
    mov     r6, r0
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #26; movs r2, #25; add r3, sp, #96; bl _cv_text_col
    cmp     r6, #1; beq 1f
    cmp     r6, #2; beq 2f
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #38; ldr r3, =.Ls_gps_wait; bl _cv_text_col
    b       3f
2:  ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #38; ldr r3, =.Ls_gps_pwr_off; bl _cv_text_col
    ldr     r0, =.Ls_act_gps_on; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #52; movs r3, #13; bl _cv_hold_pill
    b       .Lt160_dots
1:  add     r0, sp, #48; ldr r1, [r5, #NODE_OFF_LAT]; bl _fmt_udeg
    movs    r1, #' '; bl _fmt_chr
    ldr     r1, [r5, #NODE_OFF_LON]; bl _fmt_udeg
    mov     r0, r9; movs r1, #10; movs r2, #38; add r3, sp, #48; bl _cv_text_fg
3:  ldr     r0, =.Ls_act_gps; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #52; movs r3, #13; bl _cv_hold_pill
    b       .Lt160_dots

    .ltorg

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_gps:
    mov     r0, r5; add r1, sp, #96; bl _ui_gps_info
    str     r0, [sp, #148]
    cmp     r0, #1; beq .Llg_gps_fix

    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #14; movs r2, #38; add r3, sp, #96; bl _cv_text_fg
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    ldr     r1, [sp, #148]
    cmp     r1, #2
    ite     eq
    ldreq   r3, =.Ls_gps_pwr_off
    ldrne   r3, =.Ls_gps_wait
    mov     r0, r9; movs r1, #14; movs r2, #58; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #14; movs r2, #82; movs r3, #14; bl _cv_sat
    ldr     r1, [sp, #148]
    cmp     r1, #2
    ite     eq
    ldreq   r0, =.Ls_act_gps_on
    ldrne   r0, =.Ls_act_gps
    str     r0, [sp, #0]
    subs    r1, r6, #96; subs r2, r7, #38
    mov     r0, r9; movs r3, #17; bl _cv_hold_pill
    b       .Llg_dots

.Llg_gps_fix:
    add     r0, sp, #48; ldr r1, [r5, #NODE_OFF_LAT]; bl _fmt_udeg
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #14; movs r2, #38; add r3, sp, #48; bl _cv_text_fg
    add     r0, sp, #48; ldr r1, [r5, #NODE_OFF_LON]; bl _fmt_udeg
    mov     r0, r9; movs r1, #14; movs r2, #58; add r3, sp, #48; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]

    mov     r0, r9; movs r1, #14; movs r2, #80; movs r3, #14; bl _cv_sat
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #34; movs r2, #84; add r3, sp, #96; bl _cv_text_col

    ldr     r0, =.Ls_act_gps; str r0, [sp, #0]
    subs    r1, r6, #96; subs r2, r7, #38
    mov     r0, r9; movs r3, #17; bl _cv_hold_pill
    b       .Llg_dots

    .ltorg
