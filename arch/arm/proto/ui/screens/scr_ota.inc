/* ============================================================================
 * UI Screen: OTA Screens (Check Tab, Confirm Prompt & Progress)
 * Inherited from mc_ui_render_surface (arch/arm/proto/ui/ui_render.inc):
 *   r4=ui, r5=node, r6=now_ms, r7=buf, r8=page, r9=&CvCtx(sp+16), r10=is_comp, r11=page_cnt
 *   sp+48..95=str_buf1(48B), sp+96..143=str_buf2(48B), sp+144=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_cp_ota:
    ldr     r0, [sp, #144]
    cmp     r0, #OTA_UI_IDLE; bne .Loled_ota_status
    ldr     r0, =g_ui_ota_total
    cmp     r0, #0; beq 1f
    ldr     r0, [r0]
    cmp     r0, #0; bne .Loled_ota_status
1:  add     r0, sp, #48; add r1, sp, #52; add r2, sp, #56
    bl      _ui_ota_chk_info
    mov     r6, r0
    mov     r0, r9; movs r1, #1; movs r2, #16; ldr r3, [sp, #48]; bl _cv_text_fg
    ldr     r0, [sp, #52]; str r0, [sp, #0]
    ldr     r0, [sp, #56]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #30; bl _cv_kv_row
    cmp     r6, #0; beq .Lsrf_ok
    ldr     r0, =.Ls_act_ota_chk; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #49; movs r3, #13; bl _cv_hold_pill
    b       .Lsrf_ok

.Loled_ota_prompt: /* OLED OTA Confirmation Prompt ("Запрос OTA") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148            /* done */
    add     r2, sp, #152            /* total */
    add     r3, sp, #12             /* ver */
    bl      _ui_ota_info

    /* Row 1 (y=15): version left + source ("BLE"/"LoRa"/"USB") right */
    movs    r0, #88; strh r0, [r9, #CV_XMAX]
    mov     r0, r9; movs r1, #1; movs r2, #15; ldr r3, [sp, #12]; bl _cv_text_fg
    movs    r0, #128; strh r0, [r9, #CV_XMAX]

    ldr     r3, =g_ui_ota_src
    cmp     r3, #0; beq 1f
    ldrb    r0, [r3]; cmp r0, #0; beq 1f
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #127; movs r2, #15; bl _cv_right_col
1:
    /* Row 2 (y=28): "Нажм: Отмена" left + "<total> КиБ" right */
    mov     r0, r9; movs r1, #1; movs r2, #28; ldr r3, =.Ls_ota_cancel_s; bl _cv_text_fg
    ldr     r1, [sp, #152]
    cmp     r1, #0; beq 2f
    add     r0, sp, #96
    lsrs    r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #127; movs r2, #28; add r3, sp, #96; bl _cv_right_col
2:
    /* Row 3 (y=44, h=14): Centered Hold Pill "[ (.) Удерж: Принять ]" */
    ldr     r0, =.Ls_ota_accept_s; str r0, [sp, #0]
    mov     r0, r9; movs r1, #12; movs r2, #44; movs r3, #14; bl _cv_hold_pill
    b       .Lsrf_ok

.Loled_ota_status: /* OLED OTA Live Status & Progress ("Обновление ПО") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148
    add     r2, sp, #152
    add     r3, sp, #12
    bl      _ui_ota_info
    mov     r6, r0                  /* stage_cstr */

    add     r0, sp, #96
    ldr     r1, [sp, #144]
    ldr     r2, [sp, #148]
    ldr     r3, [sp, #152]
    bl      _fmt_ota_right
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #127; movs r2, #15; add r3, sp, #96; bl _cv_right_col

    movs    r0, #96; strh r0, [r9, #CV_XMAX]
    mov     r0, r9; movs r1, #1; movs r2, #15; mov r3, r6; bl _cv_text_fg
    movs    r0, #128; strh r0, [r9, #CV_XMAX]

    movs    r0, #12; str r0, [sp, #0]
    ldr     r0, [sp, #148]; str r0, [sp, #4]
    ldr     r0, [sp, #152]; str r0, [sp, #8]
    mov     r0, r9; movs r1, #0; movs r2, #28; movs r3, #128; bl _cv_progress

    add     r0, sp, #48
    ldr     r1, [sp, #148]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sl_sp; bl _fmt_cstr
    ldr     r1, [sp, #152]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
    add     r0, sp, #48; str r0, [sp, #0]
    ldr     r0, [sp, #12]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #46
    bl      _cv_kv_row
    b       .Lsrf_ok

    .ltorg

/* --- TFT 160x80 (RGB565) --- */
.Lt160_cp_ota:
    ldr     r0, [sp, #144]
    cmp     r0, #OTA_UI_IDLE; bne .Lt160_ota_status
    ldr     r0, =g_ui_ota_total
    cmp     r0, #0; beq 1f
    ldr     r0, [r0]
    cmp     r0, #0; bne .Lt160_ota_status
1:  add     r0, sp, #48; add r1, sp, #52; add r2, sp, #56
    bl      _ui_ota_chk_info
    mov     r6, r0
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #23; ldr r3, [sp, #48]; bl _cv_text_col
    ldr     r0, [sp, #52]; str r0, [sp, #0]
    ldr     r0, [sp, #56]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #38; bl _cv_kv_row
    cmp     r6, #0; beq .Lt160_dots
    ldr     r0, =.Ls_act_ota_chk; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #52; movs r3, #13; bl _cv_hold_pill
    b       .Lt160_dots

.Lt160_ota_prompt: /* T096 160x80 OTA Confirmation Prompt ("Запрос OTA") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_ota_info

    /* Build right badge: "<src> · <N> КиБ" or "<N> КиБ" */
    add     r0, sp, #96
    movs    r2, #0; strb r2, [r0]
    ldr     r1, =g_ui_ota_src
    cmp     r1, #0; beq 1f
    ldrb    r2, [r1]; cmp r2, #0; beq 1f
    bl      _fmt_cstr
    ldr     r2, [sp, #152]; cmp r2, #0; beq 2f
    ldr     r1, =.Ls_middot_sp; bl _fmt_cstr
1:  ldr     r1, [sp, #152]; cmp r1, #0; beq 2f
    lsrs    r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
2:  ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #150; movs r2, #23; add r3, sp, #96; bl _cv_right_col

    movs    r0, #88; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #23; ldr r3, [sp, #12]; bl _cv_text_col
    movs    r0, #160; strh r0, [r9, #CV_XMAX]

    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #38; ldr r3, =.Ls_ota_cancel_s; bl _cv_text_col

    ldr     r0, =.Ls_ota_accept_s; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #54; movs r3, #14; bl _cv_hold_pill
    b       .Lsrf_ok

.Lt160_ota_status: /* T096 160x80 OTA Live Status & Progress ("Обновление ПО") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_ota_info
    mov     r6, r0

    add     r0, sp, #96
    ldr     r1, [sp, #144]; ldr r2, [sp, #148]; ldr r3, [sp, #152]
    bl      _fmt_ota_right
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #150; movs r2, #24; add r3, sp, #96; bl _cv_right_col

    movs    r0, #114; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #24; mov r3, r6; bl _cv_text_col
    movs    r0, #160; strh r0, [r9, #CV_XMAX]

    movs    r0, #13; str r0, [sp, #0]
    ldr     r0, [sp, #148]; str r0, [sp, #4]
    ldr     r0, [sp, #152]; str r0, [sp, #8]
    mov     r0, r9; movs r1, #10; movs r2, #39; movs r3, #140; bl _cv_progress

    add     r0, sp, #48
    ldr     r1, [sp, #148]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sl_sp; bl _fmt_cstr
    ldr     r1, [sp, #152]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
    add     r0, sp, #48; str r0, [sp, #0]; ldr r0, [sp, #12]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #58; bl _cv_kv_row
    b       .Lsrf_ok

    .ltorg

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_cp_ota:
    ldr     r0, [sp, #144]
    cmp     r0, #OTA_UI_IDLE; bne .Llg_ota_status
    ldr     r0, =g_ui_ota_total
    cmp     r0, #0; beq 1f
    ldr     r0, [r0]
    cmp     r0, #0; bne .Llg_ota_status
1:  add     r0, sp, #48; add r1, sp, #52; add r2, sp, #56
    bl      _ui_ota_chk_info
    str     r0, [sp, #148]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #44; movlo r2, #38
    mov     r0, r9; movs r1, #14; ldr r3, [sp, #48]; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    subs    r2, r6, #14
    ldr     r0, [sp, #52]; str r0, [sp, #0]
    ldr     r0, [sp, #56]; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #74; movlo r3, #62
    mov     r0, r9; movs r1, #14; bl _cv_kv_row
    ldr     r0, [sp, #148]
    cmp     r0, #0; beq .Llg_dots
    ldr     r0, =.Ls_act_ota_chk; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; subs r2, r7, #36; movs r3, #16; bl _cv_hold_pill
    b       .Llg_dots

.Llg_ota_prompt: /* Large OTA Confirmation Prompt ("Запрос OTA") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_ota_info

    add     r0, sp, #96
    movs    r2, #0; strb r2, [r0]
    ldr     r1, =g_ui_ota_src
    cmp     r1, #0; beq 1f
    ldrb    r2, [r1]; cmp r2, #0; beq 1f
    bl      _fmt_cstr
    ldr     r2, [sp, #152]; cmp r2, #0; beq 2f
    ldr     r1, =.Ls_middot_sp; bl _fmt_cstr
1:  ldr     r1, [sp, #152]; cmp r1, #0; beq 2f
    lsrs    r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
2:  ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    subs    r1, r6, #14
    cmp     r7, #170; ite hs; movhs r2, #46; movlo r2, #40
    mov     r0, r9; add r3, sp, #96; bl _cv_right_col

    subs    r0, r6, #78; strh r0, [r9, #CV_XMAX]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #42; movlo r2, #36
    mov     r0, r9; movs r1, #14; ldr r3, [sp, #12]; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    cmp     r7, #170; ite hs; movhs r2, #74; movlo r2, #56
    mov     r0, r9; movs r1, #14; ldr r3, =.Ls_ota_ask; bl _cv_text_fg

    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #96; movlo r2, #70
    mov     r0, r9; movs r1, #14; ldr r3, =.Ls_ota_cancel_s; bl _cv_text_col

    ldr     r0, =.Ls_ota_accept_s; str r0, [sp, #0]
    subs    r2, r7, #36
    mov     r0, r9; movs r1, #14; movs r3, #16; bl _cv_hold_pill
    b       .Lsrf_ok

.Llg_ota_status: /* Large OTA Live Status & Progress ("Обновление ПО") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_ota_info
    /* On W < 220 (200x200), use compact "Перезапуск" if state==READY so 2x never clips */
    ldr     r1, [sp, #144]
    cmp     r1, #OTA_UI_READY; bne 1f
    cmp     r6, #220; it lo; ldrlo r0, =.Ls_ota_rdy_s
1:  mov     r8, r0                  /* stage_cstr */

    add     r0, sp, #96
    ldr     r1, [sp, #144]; ldr r2, [sp, #148]; ldr r3, [sp, #152]
    bl      _fmt_ota_right

    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    subs    r1, r6, #14
    cmp     r7, #170; ite hs; movhs r2, #44; movlo r2, #38
    mov     r0, r9; add r3, sp, #96; bl _cv_right_col

    subs    r0, r6, #64; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #44; movlo r2, #38
    mov     r0, r9; movs r1, #14; mov r3, r8; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    movs    r0, #16; str r0, [sp, #0]
    ldr     r0, [sp, #148]; str r0, [sp, #4]
    ldr     r0, [sp, #152]; str r0, [sp, #8]
    subs    r3, r6, #28
    cmp     r7, #170; ite hs; movhs r2, #72; movlo r2, #60
    mov     r0, r9; movs r1, #14; bl _cv_progress

    add     r0, sp, #48
    ldr     r1, [sp, #148]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sl_sp; bl _fmt_cstr
    ldr     r1, [sp, #152]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]; ldr r0, [sp, #12]; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #102; movlo r3, #84
    mov     r0, r9; movs r1, #14; bl _cv_kv_row

    cmp     r7, #170; blo .Lsrf_ok
    ldr     r1, =g_ui_ota_src
    cmp     r1, #0; beq .Lsrf_ok
    ldrb    r0, [r1]; cmp r0, #0; beq .Lsrf_ok
    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_src; str r0, [sp, #0]; str r1, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r3, #126; bl _cv_kv_row
    b       .Lsrf_ok

    .ltorg
