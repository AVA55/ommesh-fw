/* ============================================================================
 * UI Screen: Messages Feed Screen (Companion Page 1)
 * Inherited from mc_ui_render_surface (arch/arm/proto/ui/ui_render.inc):
 *   r4=ui, r5=node, r6=now_ms, r7=buf, r8=page, r9=&CvCtx(sp+16), r10=is_comp, r11=page_cnt
 *   sp+48..95=str_buf1(48B), sp+96..143=str_buf2(48B), sp+144=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_cp1: /* OLED Messages (100% real runtime state!) */
    movs    r0, #0
    add     r1, sp, #148            /* &msg_from */
    add     r2, sp, #152            /* &msg_text */
    add     r3, sp, #12             /* &msg_ts */
    bl      _ui_get_msg
    cmp     r0, #0
    beq     .Loled_msg_empty

    add     r0, sp, #96
    mov     r1, r5
    ldr     r2, [sp, #12]
    bl      _fmt_msg_ts
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #126; movs r2, #15; add r3, sp, #96
    bl      _cv_right_col

    movs    r0, #98; strh r0, [r9, #CV_XMAX]
    mov     r0, r9; movs r1, #2; movs r2, #15; ldr r3, [sp, #148]
    bl      _cv_text_fg
    movs    r0, #128; strh r0, [r9, #CV_XMAX]

    movs    r0, #22; str r0, [sp, #0]; movs r0, #1; str r0, [sp, #4]
    mov     r0, r9; movs r1, #0; movs r2, #27; movs r3, #2
    bl      _cv_fill_rect

    movw    r0, #12
    orr     r0, r0, #(2 << 16)      /* step=12, max_lines=2 */
    str     r0, [sp, #0]
    ldr     r0, [sp, #152]
    str     r0, [sp, #4]
    mov     r0, r9; movs r1, #5; movs r2, #27; movs r3, #122
    bl      _cv_draw_wrapped
    b       .Loled_dots

.Loled_msg_empty:
    movs    r0, #12; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    mov     r0, r9; movs r1, #55; movs r2, #18; movs r3, #18
    bl      _cv_icon_env
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #64; movs r2, #37; ldr r3, =.Ls_no_msgs
    bl      _cv_center_col
    b       .Loled_dots

    .ltorg

/* --- TFT 160x80 (RGB565) --- */
.Lt160_cp1: /* T096 160x80 Messages (100% real runtime state!) */
    movs    r0, #0
    add     r1, sp, #148
    add     r2, sp, #152
    add     r3, sp, #12
    bl      _ui_get_msg
    cmp     r0, #0; beq .Lt160_msg_empty

    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #150; movs r2, #23; add r3, sp, #96; bl _cv_right_col

    movs    r0, #118; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #23; ldr r3, [sp, #148]; bl _cv_text_col
    movs    r0, #160; strh r0, [r9, #CV_XMAX]

    movs    r0, #24; str r0, [sp, #0]; ldrh r0, [r9, #CV_ACC]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #9; movs r2, #36; movs r3, #2; bl _cv_fill_rect

    movw    r0, #13
    orr     r0, r0, #(2 << 16)
    str     r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #15; movs r2, #37; movs r3, #136
    bl      _cv_draw_wrapped
    b       .Lt160_dots

.Lt160_msg_empty:
    movs    r0, #14; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    mov     r0, r9; movs r1, #69; movs r2, #26; movs r3, #22; bl _cv_icon_env
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #80; movs r2, #48; ldr r3, =.Ls_no_msgs; bl _cv_center_col
    b       .Lt160_dots

    .ltorg

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_cp1: /* Large Messages (100% real runtime state, 1 or 2 messages!) */
    movs    r0, #0
    add     r1, sp, #148
    add     r2, sp, #152
    add     r3, sp, #12
    bl      _ui_get_msg
    cmp     r0, #0; beq .Llg_msg_empty

    /* Check if 2+ messages AND screen tall enough (H >= 130: 240x135 & 200x200) */
    cmp     r0, #2; blo .Llg_msg_single
    cmp     r7, #170; bhs .Llg_msg_two_sq
    cmp     r7, #130; blo .Llg_msg_single

    /* 240x135 2-message list */
    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #36; add r3, sp, #96; bl _cv_right_col
    subs    r0, r6, #46; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; movs r2, #36; ldr r3, [sp, #148]; bl _cv_text_col
    strh    r6, [r9, #CV_XMAX]
    movs    r0, #20; str r0, [sp, #0]; ldrh r0, [r9, #CV_ACC]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r2, #48; movs r3, #2; bl _cv_fill_rect
    movw    r0, #11; orr r0, r0, #(2 << 16); str r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    subs    r3, r6, #34; mov r0, r9; movs r1, #20; movs r2, #48; bl _cv_draw_wrapped

    ldrh    r0, [r9, #CV_CARDBD]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; subs r2, r6, #14; movs r3, #73; bl _cv_hline

    movs    r0, #1; add r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_get_msg
    cmp     r0, #0; beq .Llg_dots
    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #79; add r3, sp, #96; bl _cv_right_col
    subs    r0, r6, #46; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; movs r2, #79; ldr r3, [sp, #148]; bl _cv_text_col
    strh    r6, [r9, #CV_XMAX]
    movs    r0, #20; str r0, [sp, #0]; ldrh r0, [r9, #CV_DIM]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r2, #91; movs r3, #2; bl _cv_fill_rect
    movw    r0, #11; orr r0, r0, #(2 << 16); str r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    subs    r3, r6, #34; mov r0, r9; movs r1, #20; movs r2, #91; bl _cv_draw_wrapped
    b       .Llg_dots

.Llg_msg_two_sq: /* 200x200 Square E-Paper 2-message list */
    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #42; add r3, sp, #96; bl _cv_right_col

    subs    r0, r6, #46; strh r0, [r9, #CV_XMAX]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; movs r2, #38; ldr r3, [sp, #148]; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    movs    r0, #26; str r0, [sp, #0]; ldrh r0, [r9, #CV_ACC]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r2, #58; movs r3, #3; bl _cv_fill_rect

    movw    r0, #14; orr r0, r0, #(2 << 16); str r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    subs    r3, r6, #36; mov r0, r9; movs r1, #22; movs r2, #60; bl _cv_draw_wrapped

    ldrh    r0, [r9, #CV_CARDBD]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; subs r2, r6, #14; movs r3, #96; bl _cv_hline

    movs    r0, #1; add r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_get_msg
    cmp     r0, #0; beq .Llg_dots
    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #108; add r3, sp, #96; bl _cv_right_col

    subs    r0, r6, #46; strh r0, [r9, #CV_XMAX]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #14; movs r2, #104; ldr r3, [sp, #148]; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    movw    r0, #14; orr r0, r0, #(2 << 16); str r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    subs    r3, r6, #28; mov r0, r9; movs r1, #14; movs r2, #126; bl _cv_draw_wrapped
    b       .Llg_dots

.Llg_msg_single: /* Hero single-message view (or 250x122 wide card) */
    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #42; add r3, sp, #96; bl _cv_right_col

    subs    r0, r6, #48; strh r0, [r9, #CV_XMAX]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; movs r2, #38; ldr r3, [sp, #148]; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    cmp     r7, #130
    ite     hs
    movhs   r0, #40
    movlo   r0, #28
    str     r0, [sp, #0]; ldrh r0, [r9, #CV_ACC]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r2, #58; movs r3, #3; bl _cv_fill_rect

    movw    r0, #14
    cmp     r7, #130
    ite     hs
    orrhs   r0, r0, #(3 << 16)
    orrlo   r0, r0, #(2 << 16)
    str     r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    subs    r3, r6, #36
    mov     r0, r9; movs r1, #22; movs r2, #60; bl _cv_draw_wrapped
    b       .Llg_dots

.Llg_msg_empty:
    adds    r2, r7, #26; lsrs r2, r2, #1
    movs    r0, #24; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    subs    r1, r6, #36; lsrs r1, r1, #1
    subs    r2, r2, #24
    mov     r0, r9; movs r3, #36; bl _cv_icon_env
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    lsrs    r1, r6, #1
    adds    r2, r7, #26; lsrs r2, r2, #1; adds r2, r2, #6
    mov     r0, r9; ldr r3, =.Ls_no_msgs; bl _cv_center_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Llg_dots

    .ltorg
