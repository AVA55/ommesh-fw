/* ============================================================================
 * UI Screen: Advert Send Screen (Companion Page 6)
 * Inherited from mc_ui_render_surface (arch/arm/proto/ui/ui_render.inc):
 *   r4=ui, r5=node, r6=now_ms, r7=buf, r8=page, r9=&CvCtx(sp+16), r10=is_comp, r11=page_cnt
 *   sp+48..95=str_buf1(48B), sp+96..143=str_buf2(48B), sp+144=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_adv:
    movs    r0, #0; str r0, [sp, #0]
    mov     r0, r9; movs r1, #16; movs r2, #25; movs r3, #10; bl _cv_icon_beacon
    mov     r0, r9; movs r1, #34; movs r2, #17; ldr r3, =.Ls_adv_local; bl _cv_text_fg
    bl      _ui_adv_comp_sub
    mov     r3, r0
    mov     r0, r9; movs r1, #34; movs r2, #29; bl _cv_text_fg
    ldr     r0, =.Ls_act_send; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #49; movs r3, #13; bl _cv_hold_pill
    b       .Lsrf_ok

    .ltorg

/* --- TFT 160x80 (RGB565) --- */
.Lt160_adv:
    mov     r0, r10; eor r0, r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #26; movs r2, #33; movs r3, #11; bl _cv_icon_beacon
    mov     r0, r9; movs r1, #48; movs r2, #24; ldr r3, =.Ls_adv_local; bl _cv_text_fg
    bl      _ui_adv_comp_sub
    mov     r3, r0
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #48; movs r2, #36; bl _cv_text_col
    ldr     r0, =.Ls_act_send; str r0, [sp, #0]
    mov     r0, r9; movs r1, #48; movs r2, #51; movs r3, #13; bl _cv_hold_pill
    b       .Lt160_dots

    .ltorg

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_adv:
    mov     r0, r10; eor r0, r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #34; movs r2, #56; movs r3, #16; bl _cv_icon_beacon
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #66; movs r2, #42
    cmp     r10, #0; ite ne; ldrne r3, =.Ls_adv_local; ldreq r3, =.Ls_adv_flood
    bl      _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    cmp     r10, #0; beq 1f
    bl      _ui_adv_comp_sub
    mov     r3, r0
    b       2f
1:  ldr     r3, =.Ls_adv_fsub
2:  ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #66; movs r2, #62
    bl      _cv_text_col

    ldr     r0, =.Ls_act_send; str r0, [sp, #0]
    mov     r0, r9; movs r1, #66; subs r2, r7, #38; movs r3, #17; bl _cv_hold_pill
    b       .Llg_dots

    .ltorg
