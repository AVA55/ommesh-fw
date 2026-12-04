/* ============================================================================
 * UI Screen: Radio Parameters Screen (Freq / BW / SF / TX)
 * Inherited from mc_ui_render_surface (arch/arm/proto/ui/ui_render.inc):
 *   r4=ui, r5=node, r6=now_ms, r7=buf, r8=page, r9=&CvCtx(sp+16), r10=is_comp, r11=page_cnt
 *   sp+48..95=str_buf1(48B), sp+96..143=str_buf2(48B), sp+144=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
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

    .ltorg

/* --- TFT 160x80 (RGB565) --- */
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

    .ltorg

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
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

    .ltorg
