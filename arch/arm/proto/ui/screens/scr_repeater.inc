/* ============================================================================
 * UI Screen: Repeater Screens (Status, Radio, Traffic & BLE Window)
 * Inherited from mc_ui_render_surface (arch/arm/proto/ui/ui_render.inc):
 *   r4=ui, r5=node, r6=now_ms, r7=buf, r8=page, r9=&CvCtx(sp+16), r10=is_comp, r11=page_cnt
 *   sp+48..95=str_buf1(48B), sp+96..143=str_buf2(48B), sp+144=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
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

    .ltorg

/* --- TFT 160x80 (RGB565) --- */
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

    .ltorg

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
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

    .ltorg
