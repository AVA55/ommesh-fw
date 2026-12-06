/* ============================================================================
 * Public Entrypoints:
 *   mc_ui_render(ui, node, now_ms, fb1024)
 *   mc_ui_render_surface(ui, node, now_ms, buf, mode_and_band)
 *   mc_ui_render_last_band(mode, band_y0, band_h, buf)
 * ============================================================================ */

    .global mc_ui_render_last_band
    .type mc_ui_render_last_band, %function
    .thumb_func
mc_ui_render_last_band:
    push    {r4, lr}
    sub     sp, sp, #8
    and     r0, r0, #0xFF
    orr     r0, r0, r1, lsl #8
    orr     r0, r0, r2, lsl #20
    str     r0, [sp, #0]
    ldr     r0, =g_ui_last_st;   ldr r0, [r0]
    ldr     r1, =g_ui_last_node; ldr r1, [r1]
    ldr     r2, =g_ui_last_ms;   ldr r2, [r2]
    bl      mc_ui_render_surface
    add     sp, sp, #8
    pop     {r4, pc}
    .size mc_ui_render_last_band, . - mc_ui_render_last_band

    .global mc_ui_render
    .type mc_ui_render, %function
    .thumb_func
mc_ui_render:
    push    {r4, lr}
    sub     sp, sp, #8
    ldr     r4, =g_ui_last_st;   str r0, [r4]
    ldr     r4, =g_ui_last_node; str r1, [r4]
    ldr     r4, =g_ui_last_ms;   str r2, [r4]
    movs    r4, #0
    str     r4, [sp, #0]
    bl      mc_ui_render_surface
    add     sp, sp, #8
    pop     {r4, pc}
    .size mc_ui_render, . - mc_ui_render

/* Register map: r4=ui, r5=node, r6=now_ms, r7=buf, r8=mode_and_band, r9=&CvCtx(sp+16). */
    .global mc_ui_render_surface
    .type mc_ui_render_surface, %function
    .thumb_func
mc_ui_render_surface:
    push    {r4-r11, lr}            /* 36B */
    /* Stack layout (164B -> 36+164 = 200B, 8B aligned):
     *   [sp+0..15]    outgoing call args [0,4,8] + scratch [12]
     *   [sp+16..47]   CvCtx (32B)
     *   [sp+48..95]   str_buf1 (48B)
     *   [sp+96..143]  str_buf2 (48B)
     *   [sp+144]      ota_state (u32)
     *   [sp+148]      msg_from / done_tmp
     *   [sp+152]      msg_text / total_tmp
     *   [sp+156]      unread_u32 (0..9999)
     *   [sp+200]      5th arg: mode_and_band
     */
    sub     sp, sp, #164
    cmp     r0, #0; beq .Lsrf_dark_null
    cmp     r1, #0; beq .Lsrf_dark_null
    cmp     r3, #0; beq .Lsrf_dark_null

    mov     r4, r0                  /* ui */
    mov     r5, r1                  /* node */
    mov     r6, r2                  /* now_ms */
    mov     r7, r3                  /* buf */
    ldr     r8, [sp, #200]          /* mode_and_band */

    /* Read g_ui_ota_state once into [sp+144]; promote PROMPT->RECEIVING once user accepted */
    movs    r0, #0
    ldr     r1, =g_ui_ota_state
    cmp     r1, #0
    it      ne
    ldrbne  r0, [r1]
    cmp     r0, #OTA_UI_PROMPT
    bne     1f
    ldr     r1, =g_ui_ota_decision
    cmp     r1, #0
    beq     1f
    ldrb    r1, [r1]
    cmp     r1, #OTA_DECISION_ACCEPT
    it      eq
    moveq   r0, #OTA_UI_RECEIVING
1:  str     r0, [sp, #144]

    /* Initialize CvCtx dimensions & palette by mode */
    add     r9, sp, #16             /* r9 = &ctx */
    str     r7, [r9, #CV_BUF]
    and     r0, r8, #0xFF
    strb    r0, [r9, #CV_MODE]
    movs    r1, #1; strb r1, [r9, #CV_SCALE]

    cmp     r0, #1; beq .Lsrf_m1
    cmp     r0, #2; beq .Lsrf_m2
    cmp     r0, #3; beq .Lsrf_m3
    cmp     r0, #4; beq .Lsrf_m4
    movs    r1, #128; movs r2, #64; movs r3, #0
    b       .Lsrf_geom
.Lsrf_m1:
    movs    r1, #160; movs r2, #80; movw r3, #320
    b       .Lsrf_geom
.Lsrf_m2:
    movs    r1, #240; movs r2, #135; movw r3, #480
    b       .Lsrf_geom
.Lsrf_m3:
    movs    r1, #200; movs r2, #200; movs r3, #25
    b       .Lsrf_geom
.Lsrf_m4:
    movs    r1, #250; movs r2, #122; movs r3, #32

.Lsrf_geom:
    strh    r1, [r9, #CV_W]
    strh    r1, [r9, #CV_XMAX]
    strh    r2, [r9, #CV_H]
    strh    r3, [r9, #CV_STRIDE]

    ubfx    r10, r8, #8, #12        /* band_y0 */
    ubfx    r11, r8, #20, #12       /* band_h */
    cmp     r11, #0; it eq; moveq r11, r2
    adds    r1, r10, r11
    cmp     r1, r2; it hi; movhi r1, r2
    strh    r10, [r9, #CV_BY0]
    strh    r1,  [r9, #CV_BY1]
    subs    r11, r1, r10

    /* Clear buffer */
    cmp     r0, #0
    bne     .Lsrf_clr_lin
    mov     r0, r7; movs r1, #0; mov r2, #256
1:  str     r1, [r0], #4; subs r2, r2, #1; bne 1b
    b       .Lsrf_chk_mode

.Lsrf_clr_lin:
    cmp     r0, #3
    bhs     .Lsrf_clr_epd
    mul     r2, r11, r3
    mov     r0, r7; movs r1, #0
2:  cmp     r2, #0; ble .Lsrf_chk_mode
    strh    r1, [r0], #2; subs r2, r2, #2; b 2b

.Lsrf_clr_epd:
    mul     r2, r11, r3
    mov     r0, r7; movs r1, #0xFF
3:  cmp     r2, #0; ble .Lsrf_chk_mode
    strb    r1, [r0], #1; subs r2, r2, #1; b 3b

.Lsrf_chk_mode:
    /* Active BLE pairing passkey OR active OTA state auto-wakes screen regardless of OFF/AUTO! */
    ldr     r0, =g_ui_ble_pin_active
    cmp     r0, #0; beq 1f
    ldr     r0, [r0]
    cmp     r0, #0; bne .Lsrf_is_lit
1:  ldr     r0, [sp, #144]          /* ota_state */
    cmp     r0, #OTA_UI_IDLE; bne .Lsrf_is_lit

    ldrb    r0, [r4, #UI_OFF_MODE]
    cmp     r0, #UI_MODE_OFF; beq .Lsrf_dark_null
    cmp     r0, #UI_MODE_MANUAL
    bne     4f
    ldrb    r1, [r4, #UI_OFF_MANUAL_OFF]
    cmp     r1, #0; bne .Lsrf_dark_null
    ldr     r1, [r4, #UI_OFF_LIT_UNTIL]
    cmp     r1, #0; beq .Lsrf_is_lit
    cmp     r6, r1; blo .Lsrf_is_lit
    movs    r1, #1
    strb    r1, [r4, #UI_OFF_MANUAL_OFF]
    b       .Lsrf_dark_null
4:  ldr     r1, [r4, #UI_OFF_LIT_UNTIL]
    cmp     r6, r1; bhs .Lsrf_dark_null

.Lsrf_is_lit:
    /* Idle return to home after 60s (skip if alert_code == 0xFE or modal active) */
    ldrb    r8, [r4, #UI_OFF_PAGE_IDX]
    ldr     r0, [sp, #144]
    cmp     r0, #OTA_UI_IDLE; bne 5f
    ldrb    r0, [r4, #UI_OFF_ALERT_CODE]
    cmp     r0, #0xFE; beq 5f
    cmp     r8, #0; beq 5f
    ldr     r0, [r4, #UI_OFF_LAST_PRESS]
    cmp     r6, r0; bls 5f
    subs    r0, r6, r0
    movw    r1, #UI_HOME_AFTER_MS
    cmp     r0, r1; blo 5f
    movs    r8, #0
    strb    r8, [r4, #UI_OFF_PAGE_IDX]
5:
    /* Role setup: r10 = is_comp (1=Companion, 0=Repeater) */
    ldrb    r0, [r5, #NODE_OFF_ROLE]
    movs    r10, #0
    cmp     r0, #MC_ADV_TYPE_CHAT
    it      eq
    moveq   r10, #1

    /* Determine page_count (r11) and modal page override (r8) */
    cmp     r10, #0
    ite     ne
    movne   r11, #UI_COMP_PAGES
    moveq   r11, #UI_RPTR_PAGES

    ldr     r0, =g_ui_ble_pin_active
    cmp     r0, #0; beq 6f
    ldr     r0, [r0]
    cmp     r0, #0; beq 6f
    movs    r8, #UI_PAGE_BLE_PIN
    b       .Lsrf_pal
6:  ldr     r0, [sp, #144]          /* ota_state */
    cmp     r0, #OTA_UI_PROMPT
    bne     7f
    movs    r8, #UI_PAGE_OTA_PROMPT
    b       .Lsrf_pal
7:  cmp     r0, #OTA_UI_IDLE
    bne     .Lsrf_force_ota_st
    ldrb    r0, [r4, #UI_OFF_ALERT_CODE]
    cmp     r0, #0xFE
    beq     .Lsrf_force_ota_st
    cmp     r8, r11; it hs; movhs r8, #0
    b       .Lsrf_pal
.Lsrf_force_ota_st:
    movs    r8, #UI_PAGE_OTA_STATUS

.Lsrf_pal:
    /* Sync Companion unread count (0..9999) from g_ui_msg_count vs g_ui_msg_seen (immune to BLE msgq drain & reactions) */
    ldrb    r1, [r4, #UI_OFF_UNREAD]
    str     r1, [sp, #156]
    cmp     r10, #0; beq .Lsrf_pal_go
    ldr     r0, =g_ui_msg_count
    cmp     r0, #0; beq .Lsrf_pal_go
    ldr     r1, [r0]                /* total human chat messages */
    ldr     r2, =g_ui_msg_seen
    ldr     r3, [r2]                /* seen count */
    cmp     r3, r1; it hi; movhi r3, #0
    cmp     r8, #1; it eq; moveq r3, r1
    str     r3, [r2]
    subs    r1, r1, r3
    movw    r3, #9999
    cmp     r1, r3; it hi; movhi r1, r3
    str     r1, [sp, #156]
    cmp     r1, #255; it hi; movhi r1, #255
    strb    r1, [r4, #UI_OFF_UNREAD]
.Lsrf_pal_go:
    ldrb    r0, [r9, #CV_MODE]
    cmp     r0, #1; blo .Lsrf_pal_1b
    cmp     r0, #2; bhi .Lsrf_pal_1b

    /* RGB565 Dark Instrument Palette */
    movw    r1, #COL_TFT_FG;     strh r1, [r9, #CV_FG]
    movw    r1, #COL_TFT_BG;     strh r1, [r9, #CV_BG]
    movw    r1, #COL_TFT_DIM;    strh r1, [r9, #CV_DIM]
    movw    r1, #COL_TFT_CARDBG; strh r1, [r9, #CV_CARDBG]
    movw    r1, #COL_TFT_CARDBD; strh r1, [r9, #CV_CARDBD]
    cmp     r10, #0
    ite     ne
    movwne  r1, #COL_TFT_COMP
    movweq  r1, #COL_TFT_RPTR
    cmp     r8, #UI_PAGE_OTA_STATUS; beq .Lsrf_acc_ota
    cmp     r8, #UI_PAGE_OTA_PROMPT; bne .Lsrf_acc_ok
.Lsrf_acc_ota:
    movw    r1, #COL_TFT_AMBER
    ldr     r2, [sp, #144]
    cmp     r2, #OTA_UI_ERROR
    it      eq
    movweq  r1, #COL_TFT_RED
.Lsrf_acc_ok:
    strh    r1, [r9, #CV_ACC]

    ldrh    r2, [r9, #CV_H]
    str     r2, [sp, #0]
    movw    r2, #COL_TFT_BG
    str     r2, [sp, #4]
    mov     r0, r9; movs r1, #0; movs r2, #0; ldrh r3, [r9, #CV_W]
    bl      _cv_fill_rect
    b       .Lsrf_route_mode

.Lsrf_pal_1b:
    movs    r1, #1
    movs    r2, #0
    strh    r1, [r9, #CV_FG]
    strh    r2, [r9, #CV_BG]
    strh    r1, [r9, #CV_ACC]
    strh    r1, [r9, #CV_DIM]
    strh    r2, [r9, #CV_CARDBG]
    strh    r1, [r9, #CV_CARDBD]

.Lsrf_route_mode:
    ldrb    r0, [r9, #CV_MODE]
    cmp     r0, #0; beq .Llay_oled128
    cmp     r0, #1; beq .Llay_tft160
    b       .Llay_large
    .ltorg

/* ============================================================================
 * LAYOUT A: Monochrome OLED 128x64 (mode 0)
 * ============================================================================ */
.Llay_oled128:
    /* Header right cluster: BLE icon on normal Companion pages + optional Volts */
    ldrh    r6, [r5, #NODE_OFF_BATT_MV]
    cmp     r10, #0; beq 1f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 1f
    cmp     r6, #0
    ite     ne
    movne   r1, #90
    moveq   r1, #120
    mov     r0, r9; movs r2, #0; movs r3, #0
    bl      _cv_icon_ble
1:  cmp     r6, #0; beq 2f
    add     r0, sp, #48
    mov     r1, r6; movs r2, #0; bl _fmt_volts
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #127; movs r2, #2; add r3, sp, #48
    bl      _cv_right_col
2:
    /* Page/Node Title flush-left at x=1 */
    mov     r0, r5; mov r1, r10; mov r2, r8
    bl      _resolve_title
    mov     r3, r0
    movs    r0, #96
    cmp     r10, #0; beq 3f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 3f
    movs    r0, #88
3:  cmp     r6, #0
    it      eq
    addeq   r0, r0, #28
    strh    r0, [r9, #CV_XMAX]
    mov     r0, r9; movs r1, #1; movs r2, #2
    bl      _cv_text_fg
    movs    r0, #128; strh r0, [r9, #CV_XMAX]

    /* Full-width divider rule at y=10 (x=0..127) + active page bar at y=11 */
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #128; movs r3, #10
    bl      _cv_hline

    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 4f
    lsls    r1, r8, #7
    udiv    r1, r1, r11
    adds    r2, r8, #1
    lsls    r2, r2, #7
    udiv    r2, r2, r11
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r3, #11
    bl      _cv_hline
4:
    cmp     r8, #UI_PAGE_OTA_PROMPT; beq .Loled_ota_prompt
    cmp     r8, #UI_PAGE_BLE_PIN;    beq .Loled_ble_pin
    cmp     r8, #UI_PAGE_OTA_STATUS; beq .Loled_ota_status
    cmp     r10, #0; beq .Loled_rptr

    cmp     r8, #0; beq .Loled_cp0
    cmp     r8, #1; beq .Loled_cp1
    cmp     r8, #2; beq .Loled_nb
    cmp     r8, #3; beq .Loled_radio
    cmp     r8, #4; beq .Loled_gps
    cmp     r8, #UI_PAGE_COMP_OTA; beq .Loled_cp_ota
    b       .Loled_adv

    .ltorg

.Loled_dots:
    b       .Lsrf_ok
    .ltorg

/* ============================================================================
 * LAYOUT B: Full-Bleed 160x80 RGB565 IPS TFT (mode 1: Heltec T096)
 * ============================================================================ */
.Llay_tft160:
    movs    r0, #14; str r0, [sp, #0]; movw r0, #COL_TFT_HDR; str r0, [sp, #4]
    mov     r0, r9; movs r1, #0; movs r2, #0; movs r3, #160; bl _cv_fill_rect

    movw    r0, #COL_TFT_CARDBD; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #160; movs r3, #14; bl _cv_hline

    cmp     r8, #UI_PAGE_OTA_STATUS; bhs .Lt160_modal_bar
    movs    r3, #160; mul r1, r8, r3; udiv r1, r1, r11
    adds    r0, r8, #1; mul r2, r0, r3; udiv r2, r2, r11
    b       .Lt160_draw_bar
.Lt160_modal_bar:
    movs    r1, #0; movs r2, #160
.Lt160_draw_bar:
    str     r1, [sp, #8]
    str     r2, [sp, #12]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r3, #14; bl _cv_hline
    ldr     r1, [sp, #8]
    ldr     r2, [sp, #12]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r3, #15; bl _cv_hline

    ldrh    r6, [r5, #NODE_OFF_BATT_MV]
    cmp     r10, #0; beq 1f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 1f
    cmp     r6, #0
    ite     ne
    movne   r1, #118
    moveq   r1, #149
    mov     r0, r9; movs r2, #2; movs r3, #0; bl _cv_icon_ble
1:  cmp     r6, #0; beq 2f
    add     r0, sp, #48; mov r1, r6; movs r2, #0; bl _fmt_volts
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #156; movs r2, #3; add r3, sp, #48; bl _cv_right_col
2:
    mov     r0, r5; mov r1, r10; mov r2, r8; bl _resolve_title
    mov     r3, r0
    movs    r0, #124
    cmp     r10, #0; beq 3f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 3f
    movs    r0, #115
3:  cmp     r6, #0; it eq; addeq r0, r0, #28
    strh    r0, [r9, #CV_XMAX]
    mov     r0, r9; movs r1, #4; movs r2, #3; bl _cv_text_fg
    movs    r0, #160; strh r0, [r9, #CV_XMAX]

    cmp     r8, #UI_PAGE_OTA_PROMPT; beq .Lt160_ota_prompt
    cmp     r8, #UI_PAGE_BLE_PIN;    beq .Lt160_ble_pin
    cmp     r8, #UI_PAGE_OTA_STATUS; beq .Lt160_ota_status
    cmp     r10, #0; beq .Lt160_rptr
    cmp     r8, #0; beq .Lt160_cp0
    cmp     r8, #1; beq .Lt160_cp1
    cmp     r8, #2; beq .Lt160_nb
    cmp     r8, #3; beq .Lt160_radio
    cmp     r8, #4; beq .Lt160_gps
    cmp     r8, #UI_PAGE_COMP_OTA; beq .Lt160_cp_ota
    b       .Lt160_adv

    .ltorg

.Lt160_dots:
    b       .Lsrf_ok
    .ltorg

/* ============================================================================
 * LAYOUT C: Large High-Res Screens (240x135 ST7789 TFT, 200x200 & 250x122 EPD)
 * ============================================================================ */
.Llay_large:
    ldrh    r6, [r9, #CV_W]         /* W: 240, 200, or 250 */
    ldrh    r7, [r9, #CV_H]         /* H: 135, 200, or 122 */

    ldrb    r0, [r9, #CV_MODE]
    cmp     r0, #2; bne 1f
    movs    r0, #22; str r0, [sp, #0]; movw r0, #COL_TFT_HDR; str r0, [sp, #4]
    mov     r0, r9; movs r1, #0; movs r2, #0; mov r3, r6; bl _cv_fill_rect
1:
    ldrh    r0, [r9, #CV_FG]
    ldrb    r1, [r9, #CV_MODE]; cmp r1, #2; it eq; movweq r0, #COL_TFT_CARDBD
    str     r0, [sp, #0]; mov r0, r9; movs r1, #0; mov r2, r6; movs r3, #22; bl _cv_hline
    ldrh    r0, [r9, #CV_FG]
    ldrb    r1, [r9, #CV_MODE]; cmp r1, #2; it eq; movweq r0, #COL_TFT_CARDBD
    str     r0, [sp, #0]; mov r0, r9; movs r1, #0; mov r2, r6; movs r3, #23; bl _cv_hline

    cmp     r8, #UI_PAGE_OTA_STATUS; bhs .Llg_modal_bar
    mul     r1, r8, r6; udiv r1, r1, r11
    adds    r0, r8, #1; mul r2, r0, r6; udiv r2, r2, r11
    b       .Llg_draw_bar
.Llg_modal_bar:
    movs    r1, #0; mov r2, r6
.Llg_draw_bar:
    str     r1, [sp, #8]
    str     r2, [sp, #12]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r3, #24; bl _cv_hline
    ldr     r1, [sp, #8]
    ldr     r2, [sp, #12]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r3, #25; bl _cv_hline

    /* Right status cluster: optional 2x bold Volts + BLE icon on normal Companion pages */
    ldrh    r0, [r5, #NODE_OFF_BATT_MV]
    str     r0, [sp, #12]           /* save batt_mv */
    cmp     r0, #0; beq 2f
    mov     r1, r0; add r0, sp, #48; movs r2, #0; bl _fmt_volts
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; subs r1, r6, #6; movs r2, #4; add r3, sp, #48; bl _cv_right_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
2:
    cmp     r10, #0; beq 3f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 3f
    ldr     r0, [sp, #12]
    cmp     r0, #0
    ite     ne
    subne   r1, r6, #78
    subeq   r1, r6, #20
    mov     r0, r9; movs r2, #3; movs r3, #1; bl _cv_icon_ble
3:
    mov     r0, r5; mov r1, r10; mov r2, r8; bl _resolve_title
    mov     r3, r0
    subs    r0, r6, #64
    cmp     r10, #0; beq 4f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 4f
    subs    r0, r6, #82
4:  ldr     r1, [sp, #12]
    cmp     r1, #0; it eq; addeq r0, r0, #58
    strh    r0, [r9, #CV_XMAX]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #6; movs r2, #4; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    cmp     r8, #UI_PAGE_OTA_PROMPT; beq .Llg_ota_prompt
    cmp     r8, #UI_PAGE_BLE_PIN;    beq .Llg_ble_pin
    cmp     r8, #UI_PAGE_OTA_STATUS; beq .Llg_ota_status
    cmp     r10, #0; beq .Llg_rptr
    cmp     r8, #0; beq .Llg_cp0
    cmp     r8, #1; beq .Llg_cp1
    cmp     r8, #2; beq .Llg_nb
    cmp     r8, #3; beq .Llg_radio
    cmp     r8, #4; beq .Llg_gps
    cmp     r8, #UI_PAGE_COMP_OTA; beq .Llg_cp_ota
    b       .Llg_adv

    .ltorg

/* ============================================================================
 * Modular UI Screen Renderers (OLED 128x64, TFT 160x80, Large 240x135 / EPD)
 * ============================================================================ */
#include "screens/scr_home.inc"
#include "screens/scr_messages.inc"
#include "screens/scr_nodes.inc"
#include "screens/scr_radio.inc"
#include "screens/scr_gps.inc"
#include "screens/scr_ota.inc"
#include "screens/scr_advert.inc"
#include "screens/scr_repeater.inc"
#include "screens/scr_ble_pin.inc"

.Llg_dots:
.Lsrf_ok:
    movs    r0, #1
    add     sp, sp, #164
    pop     {r4-r11, pc}

.Lsrf_dark_null:
    movs    r0, #0
    add     sp, sp, #164
    pop     {r4-r11, pc}
    .size mc_ui_render_surface, . - mc_ui_render_surface
    .ltorg

/* ============================================================================
 * Read-Only Data: Mixed-Case Russian UTF-8 Labels & Fonts + Weak UI Symbols
 * ============================================================================ */
    .section .rodata
    .align 2
#include "rodata/ui_resources.inc"

    .weak g_ui_msg_count
    .weak g_ui_msg_ring
    .weak g_last_msg_from
    .weak g_last_msg_text
    .weak g_last_msg_ts
    .weak g_ui_ota_state
    .weak g_ui_ota_decision
    .weak g_ui_ota_done
    .weak g_ui_ota_total
    .weak g_ui_ota_err
    .weak g_ui_ota_ver
    .weak g_ui_ota_src
    .weak g_ui_ota_chk
    .weak g_ui_adv_feedback
    .weak g_ui_ble_pin
    .weak g_ui_ble_pin_active
    .weak g_ui_noise_dbm
    .weak g_ui_last_rssi
    .weak g_ui_last_snr_x4
    .weak g_ui_gps_sats
    .weak g_ui_gps_valid
    .weak g_ui_air_tx_permille
    .weak g_ui_air_rx_permille
    .weak g_ui_duty_pct
    .weak g_ui_sleep_pct
    .weak g_ts_ctx
    .weak g_comp_tz_sec
    .weak g_comp_ui_show_clock
    .weak g_comp_contacts
    .weak g_comp_contact_cnt
    .weak g_comp_af

/* Helper: format unsigned u32 (r0) to NUL-term decimal in buf (r1) -> r0=len */
    .text
    .type _ui_u32_str, %function
    .thumb_func
_ui_u32_str:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10
    cmp     r0, #0
    bne     1f
    movs    r2, #'0'
    strb    r2, [r1, #0]
    movs    r2, #0
    strb    r2, [r1, #1]
    movs    r0, #1
    b       3f
1:  udiv    r2, r0, r6
    mls     r3, r2, r6, r0
    adds    r3, r3, #'0'
    strb    r3, [r4, r5]
    adds    r5, r5, #1
    mov     r0, r2
    cmp     r0, #0
    bne     1b
    movs    r2, #0
2:  subs    r5, r5, #1
    ldrb    r3, [r4, r5]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r5, #0
    bne     2b
    movs    r3, #0
    strb    r3, [r1, r2]
    mov     r0, r2
3:  add     sp, sp, #16
    pop     {r4-r6, pc}

    .section .bss.ui_seen, "aw", %nobits
    .align 2
    .weak g_ui_msg_seen
g_ui_msg_seen:
    .word 0
