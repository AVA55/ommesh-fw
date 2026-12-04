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

.Loled_cp0:
    ldr     r0, =g_comp_ui_show_clock
    cmp     r0, #0
    beq     .Loled_cp0_noclk
    ldrb    r0, [r0]
    cmp     r0, #0
    beq     .Loled_cp0_noclk

    add     r0, sp, #48
    mov     r1, r5
    bl      _ui_fmt_home_clock
    ldr     r6, [sp, #156]          /* unread (0..9999) */
    cmp     r6, #0
    bne     .Loled_cp0_clk_msg

    /* No unread messages: draw larger 4x clock centered in body */
    movs    r0, #4
    strb    r0, [r9, #CV_SCALE]
    movs    r0, #1
    str     r0, [sp, #0]
    mov     r0, r9
    movs    r1, #64
    movs    r2, #24
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Loled_dots

.Loled_cp0_clk_msg:
    movs    r0, #2
    strb    r0, [r9, #CV_SCALE]
    movs    r0, #1
    str     r0, [sp, #0]
    mov     r0, r9
    movs    r1, #64
    movs    r2, #19
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]

    add     r0, sp, #96
    mov     r1, r6
    bl      _fmt_u32_p
    add     r0, sp, #96
    movs    r1, #2
    bl      _cv_utf8_width
    adds    r0, r0, #26             /* env_w(20) + gap(6) + num_w */
    rsb     r7, r0, #128
    lsrs    r7, r7, #1              /* x0 = (128 - total_w) >> 1 */

    movs    r1, #14
    str     r1, [sp, #0]
    str     r6, [sp, #4]
    mov     r0, r9
    mov     r1, r7
    movs    r2, #41
    movs    r3, #20
    bl      _cv_icon_env

    movs    r0, #2
    strb    r0, [r9, #CV_SCALE]
    mov     r0, r9
    adds    r1, r7, #26
    movs    r2, #41
    add     r3, sp, #96
    bl      _cv_text_fg
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Loled_dots

.Loled_cp0_noclk:
    ldr     r6, [sp, #156]          /* unread (0..9999) */
    add     r0, sp, #48
    mov     r1, r6
    bl      _fmt_u32_p
    add     r0, sp, #48
    movs    r1, #2
    bl      _cv_utf8_width
    adds    r0, r0, #32             /* env_w(24) + gap(8) + num_w */
    rsb     r7, r0, #128
    lsrs    r7, r7, #1              /* x0 = (128 - total_w) >> 1 */

    movs    r1, #16
    str     r1, [sp, #0]
    str     r6, [sp, #4]
    mov     r0, r9
    mov     r1, r7
    movs    r2, #27
    movs    r3, #24
    bl      _cv_icon_env

    movs    r0, #2
    strb    r0, [r9, #CV_SCALE]
    mov     r0, r9
    adds    r1, r7, #32
    movs    r2, #28
    add     r3, sp, #48
    bl      _cv_text_fg
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Loled_dots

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

.Loled_nb:
    ldr     r6, [r5, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r6, #0; bne 1f
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #64; movs r2, #31; ldr r3, =.Ls_pusto
    bl      _cv_center_col
    b       .Loled_dots
1:  cmp     r6, #3; it hi; movhi r6, #3
    movs    r7, #0
.Loled_nb_lp:
    cmp     r7, r6; bhs .Loled_dots
    movs    r0, #0; str r0, [sp, #0]
    mov     r0, r5; mov r1, r7; add r2, sp, #48; add r3, sp, #96
    bl      _fmt_nbr_entry
    movs    r0, #12; mul r3, r7, r0; adds r3, r3, #16
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #2; movs r2, #126
    bl      _cv_kv_row
    adds    r7, r7, #1
    b       .Loled_nb_lp

.Loled_radio:
    add     r0, sp, #48
    ldr     r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    ldr     r1, =.Ls_sp_mhz; bl _fmt_cstr
    add     r0, sp, #96
    ldrsb   r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #15
    bl      _cv_kv_row

    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr
    ldrb    r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr
    ldr     r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr
    ldrb    r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    mov     r0, r9; movs r1, #1; movs r2, #27; add r3, sp, #48; bl _cv_text_fg

    add     r0, sp, #48; mov r1, r5; movs r2, #0; bl _fmt_rssi_lbl
    add     r0, sp, #96
    ldr     r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    movs    r1, #'/'; bl _fmt_chr
    ldr     r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #39
    bl      _cv_kv_row
    b       .Loled_dots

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

.Loled_rptr:
    cmp     r8, #0; beq .Loled_rp0
    cmp     r8, #1; beq .Loled_nb
    cmp     r8, #2; beq .Loled_rp2
    cmp     r8, #3; beq .Loled_rp3
    b       .Loled_rp4

.Loled_rp0:
    add     r0, sp, #96
    ldr     r1, =.Ls_id_pfx; bl _fmt_cstr
    add     r1, r5, #NODE_OFF_PUB_KEY; movs r2, #2; bl _fmt_hex
    ldr     r0, =.Ls_lbl_id; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #16; bl _cv_kv_row

    add     r0, sp, #96
    ldr     r1, [r5, #NODE_OFF_UPTIME_MS]; bl _fmt_uptime
    ldr     r0, =.Ls_lbl_up; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #29; bl _cv_kv_row

    ldr     r0, =.Ls_lbl_fw; str r0, [sp, #0]
    ldr     r0, =.Ls_fw_passport; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #42; bl _cv_kv_row
    b       .Loled_dots

.Loled_rp2:
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_rx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #15; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_tx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #26; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_FWD_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_fwd; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #37; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_ERR_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_crc; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #48; bl _cv_kv_row
    b       .Loled_dots

.Loled_rp3:
    add     r0, sp, #48
    ldr     r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #1; movs r2, #15; add r3, sp, #48; bl _cv_text_fg
    mov     r6, r0
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    adds    r1, r6, #3
    mov     r0, r9; movs r2, #21; ldr r3, =.Ls_mhz; bl _cv_text_fg

    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr
    ldrb    r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr
    ldrb    r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr
    ldr     r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    mov     r0, r9; movs r1, #1; movs r2, #33; add r3, sp, #48; bl _cv_text_fg

    add     r0, sp, #48
    ldrsb   r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    add     r0, sp, #96; movs r1, #1; bl _fmt_noise
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #45; bl _cv_kv_row
    b       .Loled_dots

.Loled_rp4:
    add     r0, sp, #96; mov r1, r5; bl _fmt_powersave_val
    ldr     r0, =.Ls_lbl_powersave; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #16; bl _cv_kv_row

    add     r0, sp, #96; bl _fmt_duty_val
    ldr     r0, =.Ls_lbl_duty; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #30; bl _cv_kv_row

    ldr     r0, =.Ls_act_ble_win; str r0, [sp, #0]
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

.Loled_ble_pin:
    mov     r0, r9; movs r1, #6; movs r2, #18; movs r3, #1; bl _cv_icon_ble
    mov     r0, r9; movs r1, #26; movs r2, #17; ldr r3, =.Ls_ble_enter; bl _cv_text_fg
    add     r0, sp, #48; bl _fmt_ble_pin6
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #26; movs r2, #32; add r3, sp, #48; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Lsrf_ok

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

.Lt160_cp0:
    add     r0, sp, #48
    mov     r1, r5
    bl      _ui_fmt_home_clock
    ldr     r6, [sp, #156]          /* unread (0..9999) */
    cmp     r6, #0
    bne     .Lt160_cp0_msg

    /* No unread messages: draw larger 5x clock centered in body (y=16..79) */
    movs    r0, #5
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r9
    movs    r1, #80
    movs    r2, #30
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Lt160_dots

.Lt160_cp0_msg:
    movs    r0, #3
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r9
    movs    r1, #80
    movs    r2, #24
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]

    add     r0, sp, #96
    mov     r1, r6
    bl      _fmt_u32_p
    add     r0, sp, #96
    movs    r1, #2
    bl      _cv_utf8_width
    adds    r0, r0, #29             /* env_w(22) + gap(7) + num_w */
    rsb     r7, r0, #160
    lsrs    r7, r7, #1              /* x0 = (160 - total_w) >> 1 */

    movs    r1, #15
    str     r1, [sp, #0]
    str     r6, [sp, #4]
    mov     r0, r9
    mov     r1, r7
    movs    r2, #54
    movs    r3, #22
    bl      _cv_icon_env

    movs    r0, #2
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]
    str     r0, [sp, #0]
    mov     r0, r9
    adds    r1, r7, #29
    movs    r2, #55
    add     r3, sp, #96
    bl      _cv_text_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Lt160_dots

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

.Lt160_nb:
    ldr     r6, [r5, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r6, #0; bne 1f
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #80; movs r2, #40; ldr r3, =.Ls_pusto; bl _cv_center_col
    b       .Lt160_dots
1:  cmp     r6, #3; it hi; movhi r6, #3
    movs    r7, #0
2:  cmp     r7, r6; bhs .Lt160_dots
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r5; mov r1, r7; add r2, sp, #48; add r3, sp, #96
    bl      _fmt_nbr_entry
    movs    r0, #15; mul r3, r7, r0; adds r3, r3, #23
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; bl _cv_kv_row
    adds    r7, r7, #1; b 2b

.Lt160_radio:
    add     r0, sp, #48; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    ldr     r1, =.Ls_sp_mhz; bl _fmt_cstr
    add     r0, sp, #96; ldrsb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #23; add r3, sp, #48; bl _cv_text_col
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #150; movs r2, #23; add r3, sp, #96; bl _cv_right_col

    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    mov     r0, r9; movs r1, #10; movs r2, #38; add r3, sp, #48; bl _cv_text_fg

    add     r0, sp, #48; mov r1, r5; movs r2, #1; bl _fmt_rssi_lbl
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    movs    r1, #'/'; bl _fmt_chr; ldr r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    add     r0, sp, #48; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #53; bl _cv_kv_row
    b       .Lt160_dots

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

.Lt160_rptr:
    cmp     r8, #0; beq .Lt160_rp0
    cmp     r8, #1; beq .Lt160_nb
    cmp     r8, #2; beq .Lt160_rp2
    cmp     r8, #3; beq .Lt160_rp3
    b       .Lt160_rp4

.Lt160_rp0:
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #23; ldr r3, =.Ls_lbl_id; bl _cv_text_col
    add     r0, sp, #96; ldr r1, =.Ls_id_pfx; bl _fmt_cstr
    add     r1, r5, #NODE_OFF_PUB_KEY; movs r2, #2; bl _fmt_hex
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #150; movs r2, #23; add r3, sp, #96; bl _cv_right_col

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_UPTIME_MS]; bl _fmt_uptime
    ldr     r0, =.Ls_lbl_up; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #38; bl _cv_kv_row

    ldr     r0, =.Ls_lbl_fw; str r0, [sp, #0]; ldr r0, =.Ls_fw_passport; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #53; bl _cv_kv_row
    b       .Lt160_dots

.Lt160_rp2:
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_rx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #76; movs r3, #23; bl _cv_kv_row
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_tx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #84; movs r2, #150; movs r3, #23; bl _cv_kv_row
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_FWD_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_fwd; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #76; movs r3, #38; bl _cv_kv_row
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_ERR_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_crc; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #84; movs r2, #150; movs r3, #38; bl _cv_kv_row
    add     r0, sp, #96; bl _fmt_airtime_val
    ldr     r0, =.Ls_lbl_air; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #53; bl _cv_kv_row
    b       .Lt160_dots

.Lt160_rp3:
    add     r0, sp, #48; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #22; add r3, sp, #48; bl _cv_text_col
    mov     r6, r0
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    adds    r1, r6, #4
    mov     r0, r9; movs r2, #28; ldr r3, =.Ls_mhz; bl _cv_text_fg
    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    mov     r0, r9; movs r1, #10; movs r2, #40; add r3, sp, #48; bl _cv_text_fg

    add     r0, sp, #48; ldrsb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    add     r0, sp, #96; movs r1, #1; bl _fmt_noise
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #54; bl _cv_kv_row
    b       .Lt160_dots

.Lt160_rp4:
    add     r0, sp, #96; mov r1, r5; bl _fmt_powersave_val
    ldr     r0, =.Ls_lbl_powersave; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #23; bl _cv_kv_row
    add     r0, sp, #96; bl _fmt_duty_val
    ldr     r0, =.Ls_lbl_duty; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #37; bl _cv_kv_row
    ldr     r0, =.Ls_act_ble_win; str r0, [sp, #0]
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

    /* Right status cluster: optional Volts + BLE icon on normal Companion pages */
    ldrh    r0, [r5, #NODE_OFF_BATT_MV]
    str     r0, [sp, #12]           /* save batt_mv */
    cmp     r0, #0; beq 2f
    mov     r1, r0; add r0, sp, #48; movs r2, #0; bl _fmt_volts
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; subs r1, r6, #6; movs r2, #8; add r3, sp, #48; bl _cv_right_col
2:
    cmp     r10, #0; beq 3f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 3f
    ldr     r0, [sp, #12]
    cmp     r0, #0
    ite     ne
    subne   r1, r6, #51
    subeq   r1, r6, #20
    mov     r0, r9; movs r2, #3; movs r3, #1; bl _cv_icon_ble
3:
    mov     r0, r5; mov r1, r10; mov r2, r8; bl _resolve_title
    mov     r3, r0
    subs    r0, r6, #38
    cmp     r10, #0; beq 4f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 4f
    subs    r0, r6, #55
4:  ldr     r1, [sp, #12]
    cmp     r1, #0; it eq; addeq r0, r0, #32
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

.Llg_cp0:
    add     r0, sp, #48
    mov     r1, r5
    bl      _ui_fmt_home_clock
    ldr     r10, [sp, #156]         /* unread (0..9999) */
    cmp     r10, #0
    bne     .Llg_cp0_msg

    /* No unread messages: draw larger 6x clock centered in body (y=26..H-1) */
    movs    r0, #6
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r9
    lsrs    r1, r6, #1              /* W >> 1 */
    subs    r2, r7, #16
    lsrs    r2, r2, #1              /* (H - 16) >> 1 */
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Llg_dots

.Llg_cp0_msg:
    cmp     r7, #170
    bhs     .Llg_cp0_sq

    /* 240x135 TFT & 250x122 EPD: 4x clock centered top, [32x22 env + 3x count] centered bottom */
    sub     r8, r7, #40
    lsr     r8, r8, #1              /* y_clk = (H - 40) >> 1 */
    movs    r0, #4
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r9
    lsrs    r1, r6, #1
    mov     r2, r8
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]

    add     r0, sp, #96
    mov     r1, r10
    bl      _fmt_u32_p
    add     r0, sp, #96
    movs    r1, #3
    bl      _cv_utf8_width
    adds    r0, r0, #42             /* env_w(32) + gap(10) + num_w */
    sub     r11, r6, r0
    lsr     r11, r11, #1            /* x0 = (W - total_w) >> 1 */

    movs    r1, #22
    str     r1, [sp, #0]
    str     r10, [sp, #4]
    mov     r0, r9
    mov     r1, r11
    add     r2, r8, #44
    movs    r3, #32
    bl      _cv_icon_env

    movs    r0, #3
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]
    str     r0, [sp, #0]
    mov     r0, r9
    add     r1, r11, #42
    add     r2, r8, #45
    add     r3, sp, #96
    bl      _cv_text_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Llg_dots

.Llg_cp0_sq:
    /* 200x200 Square EPD: 4x clock centered top, [36x24 env + 3x count] centered bottom */
    movs    r0, #4
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r9
    movs    r1, #100
    movs    r2, #75
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]

    add     r0, sp, #96
    mov     r1, r10
    bl      _fmt_u32_p
    add     r0, sp, #96
    movs    r1, #3
    bl      _cv_utf8_width
    adds    r0, r0, #46             /* env_w(36) + gap(10) + num_w */
    rsb     r11, r0, #200
    lsr     r11, r11, #1            /* x0 = (200 - total_w) >> 1 */

    movs    r1, #24
    str     r1, [sp, #0]
    str     r10, [sp, #4]
    mov     r0, r9
    mov     r1, r11
    movs    r2, #127
    movs    r3, #36
    bl      _cv_icon_env

    movs    r0, #3
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]
    str     r0, [sp, #0]
    mov     r0, r9
    add     r1, r11, #46
    movs    r2, #129
    add     r3, sp, #96
    bl      _cv_text_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Llg_dots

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
    adds    r2, r7, #12; lsrs r2, r2, #1
    movs    r0, #20; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    subs    r1, r6, #32; lsrs r1, r1, #1
    subs    r2, r2, #22
    mov     r0, r9; movs r3, #32; bl _cv_icon_env
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    lsrs    r1, r6, #1
    adds    r2, r7, #12; lsrs r2, r2, #1; adds r2, r2, #6
    mov     r0, r9; ldr r3, =.Ls_no_msgs; bl _cv_center_col
    b       .Llg_dots

.Llg_nb:
    ldr     r0, [r5, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r0, #0; bne 1f
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    lsrs    r1, r6, #1; adds r2, r7, #10; lsrs r2, r2, #1
    mov     r0, r9; ldr r3, =.Ls_pusto; bl _cv_center_col
    b       .Llg_dots
1:  cmp     r7, #170
    ite     hs
    movhs   r2, #4
    movlo   r2, #3
    cmp     r0, r2; it hi; movhi r0, r2
    str     r0, [sp, #148]          /* max_rows */
    movs    r1, #0
    str     r1, [sp, #152]          /* row_idx */
.Llg_nb_lp:
    ldr     r1, [sp, #152]
    ldr     r0, [sp, #148]
    cmp     r1, r0; bhs .Llg_dots
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r5; add r2, sp, #48; add r3, sp, #96
    bl      _fmt_nbr_entry
    ldr     r1, [sp, #152]
    cmp     r7, #170
    ite     hs
    movhs   r0, #24
    movlo   r0, #20
    mul     r3, r1, r0
    adds    r3, r3, #40
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; bl _cv_kv_row
    ldr     r1, [sp, #152]; adds r1, r1, #1; str r1, [sp, #152]
    b       .Llg_nb_lp

.Llg_radio:
    add     r0, sp, #48; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    ldr     r1, =.Ls_sp_mhz; bl _fmt_cstr
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; movs r2, #38; add r3, sp, #48; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]

    add     r0, sp, #96; ldrsb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #43; add r3, sp, #96; bl _cv_right_col

    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    add     r0, sp, #96; movs r1, #0; bl _fmt_noise
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r3, #64; bl _cv_kv_row

    add     r0, sp, #48; mov r1, r5; movs r2, #1; bl _fmt_rssi_lbl
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    movs    r1, #' '; bl _fmt_chr; movs r1, #'/'; bl _fmt_chr; movs r1, #' '; bl _fmt_chr
    ldr     r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r3, #82; bl _cv_kv_row
    b       .Llg_dots

.Llg_gps:
    mov     r0, r5; add r1, sp, #96; bl _ui_gps_info
    str     r0, [sp, #148]
    cmp     r0, #1; beq .Llg_gps_fix

    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #14; movs r2, #40; add r3, sp, #96; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    ldr     r1, [sp, #148]
    cmp     r1, #2
    ite     eq
    ldreq   r3, =.Ls_gps_pwr_off
    ldrne   r3, =.Ls_gps_wait
    mov     r0, r9; movs r1, #14; movs r2, #64; bl _cv_text_col
    mov     r0, r9; movs r1, #14; movs r2, #80; movs r3, #14; bl _cv_sat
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

.Llg_rptr:
    cmp     r8, #0; beq .Llg_rp0
    cmp     r8, #1; beq .Llg_nb
    cmp     r8, #2; beq .Llg_rp2
    cmp     r8, #3; beq .Llg_rp3
    b       .Llg_rp4

.Llg_rp0:
    add     r0, sp, #48; ldr r1, =.Ls_id_hash; bl _fmt_cstr
    add     r1, r5, #NODE_OFF_PUB_KEY; movs r2, #2; bl _fmt_hex
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #44; movlo r2, #38
    mov     r0, r9; movs r1, #14; add r3, sp, #48; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]

    ldrh    r0, [r9, #CV_CARDBD]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r3, #70; movlo r3, #58
    mov     r0, r9; movs r1, #14; subs r2, r6, #14; bl _cv_hline

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_UPTIME_MS]; bl _fmt_uptime
    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_up; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #86; movlo r3, #66
    mov     r0, r9; movs r1, #14; bl _cv_kv_row

    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_fw; str r0, [sp, #0]; ldr r0, =.Ls_fw_passport; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #112; movlo r3, #84
    mov     r0, r9; movs r1, #14; bl _cv_kv_row
    b       .Llg_dots

.Llg_rp2:
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_rx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; lsrs r2, r6, #1; subs r2, r2, #8; movs r3, #40; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_tx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    lsrs    r1, r6, #1; adds r1, r1, #6; subs r2, r6, #14
    mov     r0, r9; movs r3, #40; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_FWD_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_fwd; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; lsrs r2, r6, #1; subs r2, r2, #8; movs r3, #62; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_ERR_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_crc; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    lsrs    r1, r6, #1; adds r1, r1, #6; subs r2, r6, #14
    mov     r0, r9; movs r3, #62; bl _cv_kv_row

    add     r0, sp, #96; bl _fmt_airtime_val
    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_air; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r3, #84; bl _cv_kv_row
    b       .Llg_dots

.Llg_rp3:
    add     r0, sp, #48; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    movs    r0, #3; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #44; movlo r2, #38
    mov     r0, r9; movs r1, #14; add r3, sp, #48; bl _cv_text_col
    mov     r2, r0
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    adds    r1, r2, #6
    cmp     r7, #170; ite hs; movhs r2, #51; movlo r2, #45
    mov     r0, r9; ldr r3, =.Ls_mhz; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]

    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    cmp     r7, #170; ite hs; movhs r2, #80; movlo r2, #68
    mov     r0, r9; movs r1, #14; add r3, sp, #48; bl _cv_text_fg

    add     r0, sp, #48; ldrsb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    add     r0, sp, #96; movs r1, #1; bl _fmt_noise
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #104; movlo r3, #86
    mov     r0, r9; movs r1, #14; bl _cv_kv_row
    b       .Llg_dots

.Llg_rp4:
    add     r0, sp, #96; mov r1, r5; bl _fmt_powersave_val
    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_powersave; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #46; movlo r3, #40
    mov     r0, r9; movs r1, #14; bl _cv_kv_row

    add     r0, sp, #96; bl _fmt_duty_val
    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_duty; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #70; movlo r3, #60
    mov     r0, r9; movs r1, #14; bl _cv_kv_row

    ldr     r0, =.Ls_act_ble_win; str r0, [sp, #0]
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
