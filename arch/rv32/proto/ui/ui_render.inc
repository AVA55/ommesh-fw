/* ============================================================================
 * Public Render Entrypoints:
 *   mc_ui_render(UiState *ui=a0, const NodeState *node=a1, u8 *fb1024=a2) -> lit
 *   mc_ui_render_surface(ui=a0, node=a1, now_ms=a2, buf=a3, mode_and_band=a4) -> lit
 *   mc_ui_render_last_band(mode=a0, band_y0=a1, band_h=a2, buf=a3) -> lit
 * ============================================================================ */
.globl mc_ui_render_last_band
.type mc_ui_render_last_band, @function
mc_ui_render_last_band:
    andi    t0, a0, 0xFF
    slli    t1, a1, 8;  or t0, t0, t1
    slli    t1, a2, 20; or a4, t0, t1
    la      t0, g_ui_last_st;   lw a0, 0(t0)
    la      t0, g_ui_last_node; lw a1, 0(t0)
    la      t0, g_ui_last_ms;   lw a2, 0(t0)
    j       mc_ui_render_surface
.size mc_ui_render_last_band, .-mc_ui_render_last_band

.globl mc_ui_render
.type mc_ui_render, @function
mc_ui_render:
    beqz    a0, .Lsrf_ret0
    mv      a3, a2                      /* fb1024 */
    lw      a2, UI_LAST_NOW(a0)         /* now_ms */
    la      t0, g_ui_last_st;   sw a0, 0(t0)
    la      t0, g_ui_last_node; sw a1, 0(t0)
    la      t0, g_ui_last_ms;   sw a2, 0(t0)
    li      a4, 0                       /* mode 0: 128x64 OLED */
    j       mc_ui_render_surface
.Lsrf_ret0:
    li      a0, 0; ret
.size mc_ui_render, .-mc_ui_render

/* Register map: s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0). */
.globl mc_ui_render_surface
.type mc_ui_render_surface, @function
mc_ui_render_surface:
    /* Stack layout (224B, 16B aligned):
     *   [sp+0..31]    CvCtx (32B) -> s5 = sp
     *   [sp+32..79]   str_buf1 (48B)
     *   [sp+80..127]  str_buf2 (48B)
     *   [sp+128]      ota_state
     *   [sp+132]      msg_from / done_tmp
     *   [sp+136]      msg_text / total_tmp
     *   [sp+140]      scratch / msg_ts / ver_ptr
     *   [sp+144]      unread_u32 (0..9999)
     *   [sp+176..220] saved s0..s10, ra
     */
    addi    sp, sp, -224
    sw      ra, 220(sp); sw s0, 216(sp); sw s1, 212(sp); sw s2, 208(sp)
    sw      s3, 204(sp); sw s4, 200(sp); sw s5, 196(sp); sw s6, 192(sp)
    sw      s7, 188(sp); sw s8, 184(sp); sw s9, 180(sp); sw s10, 176(sp)

    beqz    a0, .Lsrf_dark
    beqz    a1, .Lsrf_dark
    beqz    a3, .Lsrf_dark

    mv      s0, a0                      /* ui */
    mv      s1, a1                      /* node */
    mv      s2, a2                      /* now_ms */
    mv      s3, a3                      /* buf */
    mv      s4, a4                      /* mode_and_band */
    mv      s5, sp                      /* &ctx */

    li      t1, 0; la t0, .Lw_ota_state; lw t0, 0(t0); beqz t0, 1f; lbu t1, 0(t0)
    li      t2, OTA_UI_PROMPT; bne t1, t2, 1f
    la      t0, .Lw_ota_decision; lw t0, 0(t0); beqz t0, 1f
    lbu     t2, 0(t0); li t3, OTA_DECISION_ACCEPT; bne t2, t3, 1f
    li      t1, OTA_UI_RECEIVING
1:  sw      t1, 128(sp)

    sw      s3, CV_BUF(s5)
    andi    t0, s4, 0xFF
    sb      t0, CV_MODE(s5)
    li      t1, 1; sb t1, CV_SCALE(s5)

    li      t1, 1; beq t0, t1, .Lsrf_m1
    li      t1, 2; beq t0, t1, .Lsrf_m2
    li      t1, 3; beq t0, t1, .Lsrf_m3
    li      t1, 4; beq t0, t1, .Lsrf_m4
    li      t1, 128; li t2, 64; li t3, 0; j .Lsrf_gm
.Lsrf_m1:
    li      t1, 160; li t2, 80; li t3, 320; j .Lsrf_gm
.Lsrf_m2:
    li      t1, 240; li t2, 135; li t3, 480; j .Lsrf_gm
.Lsrf_m3:
    li      t1, 200; li t2, 200; li t3, 25; j .Lsrf_gm
.Lsrf_m4:
    li      t1, 250; li t2, 122; li t3, 32
.Lsrf_gm:
    sh      t1, CV_W(s5); sh t1, CV_XMAX(s5); sh t2, CV_H(s5); sh t3, CV_STRIDE(s5)

    srli    t4, s4, 8;  li t6, 0xFFF; and t4, t4, t6    /* band_y0 */
    srli    t5, s4, 20; and t5, t5, t6                  /* band_h */
    bnez    t5, 2f; mv t5, t2
2:  add     t6, t4, t5
    bleu    t6, t2, 3f; mv t6, t2
3:  sh      t4, CV_BY0(s5); sh t6, CV_BY1(s5)
    sub     t5, t6, t4

    /* Clear buffer */
    bnez    t0, .Lsrf_cl_lin
    mv      t1, s3; li t2, 256
4:  sw      zero, 0(t1); addi t1, t1, 4; addi t2, t2, -1; bnez t2, 4b
    j       .Lsrf_chk
.Lsrf_cl_lin:
    li      t6, 3; bgeu t0, t6, .Lsrf_cl_epd
    mul     t2, t5, t3; mv t1, s3
5:  blez    t2, .Lsrf_chk; sb zero, 0(t1); addi t1, t1, 1; addi t2, t2, -1; j 5b
.Lsrf_cl_epd:
    mul     t2, t5, t3; mv t1, s3; li t4, 0xFF
6:  blez    t2, .Lsrf_chk; sb t4, 0(t1); addi t1, t1, 1; addi t2, t2, -1; j 6b

.Lsrf_chk:
    la      t0, .Lw_ble_active; lw t0, 0(t0); beqz t0, 7f
    lw      t0, 0(t0); bnez t0, .Lsrf_lit
7:  lw      t0, 128(sp); bnez t0, .Lsrf_lit

    lbu     t0, UI_SCREEN_MODE(s0)
    li      t1, 2; beq t0, t1, .Lsrf_dark
    li      t1, 1; bne t0, t1, 8f
    lbu     t1, UI_MANUAL_OFF(s0); bnez t1, .Lsrf_dark
    lw      t1, UI_LIT_UNTIL(s0)
    beqz    t1, .Lsrf_lit
    bltu    s2, t1, .Lsrf_lit
    li      t1, 1; sb t1, UI_MANUAL_OFF(s0)
    j       .Lsrf_dark
8:  lw      t1, UI_LIT_UNTIL(s0)
    beqz    t1, .Lsrf_lit               /* RV32 fresh-boot lit convention when lit_until==0 */
    bgeu    s2, t1, .Lsrf_dark

.Lsrf_lit:
    lbu     s6, UI_PAGE_IDX(s0)         /* s6 = page_idx */
    lw      t0, 128(sp); bnez t0, 9f
    lbu     t0, UI_ALERT_CODE(s0); li t1, 0xFE; beq t0, t1, 9f
    beqz    s6, 9f
    la      t0, g_rv_last_press_ms; lw t0, 0(t0)
    bleu    s2, t0, 9f
    sub     t0, s2, t0; li t1, UI_HOME_AFTER_MS
    bltu    t0, t1, 9f
    li      s6, 0; sb zero, UI_PAGE_IDX(s0)
9:
    /* Role: check UI_ROLE(ui) first (for RV32 test_rs_ext.S!), fallback node->role */
    lbu     t0, UI_ROLE(s0)
    bnez    t0, 10f
    lbu     t0, NODE_OFF_ROLE(s1)
10: li      s7, 0                       /* s7 = is_comp */
    li      t1, MC_ADV_TYPE_CHAT
    bne     t0, t1, 11f; li s7, 1
11: li      s8, UI_RPTR_PAGES           /* s8 = page_cnt */
    beqz    s7, 12f; li s8, UI_COMP_PAGES
12:
    la      t0, .Lw_ble_active; lw t0, 0(t0); beqz t0, 13f
    lw      t0, 0(t0); beqz t0, 13f
    li      s6, UI_PAGE_BLE_PIN; j .Lsrf_pal
13: lw      t0, 128(sp)
    li      t1, OTA_UI_PROMPT; bne t0, t1, 14f
    li      s6, UI_PAGE_OTA_PROMPT; j .Lsrf_pal
14: bnez    t0, .Lsrf_fota
    lbu     t0, UI_ALERT_CODE(s0); li t1, 0xFE; beq t0, t1, .Lsrf_fota
    bltu    s6, s8, .Lsrf_pal; li s6, 0; j .Lsrf_pal
.Lsrf_fota:
    li      s6, UI_PAGE_OTA_STATUS

.Lsrf_pal:
    /* Sync Companion unread count (0..9999) from g_ui_msg_count vs g_ui_msg_seen */
    lbu     t1, UI_UNREAD(s0)
    sw      t1, 144(sp)
    beqz    s7, .Lsrf_pal_go
    la      t0, .Lw_msg_count
    lw      t0, 0(t0)
    beqz    t0, .Lsrf_pal_go
    lw      t1, 0(t0)
    la      t2, .Lw_msg_seen
    lw      t2, 0(t2)
    lw      t3, 0(t2)
    bleu    t3, t1, 1f
    li      t3, 0
1:  li      t4, 1
    bne     s6, t4, 2f
    mv      t3, t1
2:  sw      t3, 0(t2)
    sub     t1, t1, t3
    li      t4, 9999
    bleu    t1, t4, 3f
    mv      t1, t4
3:  sw      t1, 144(sp)
    li      t4, 255
    bleu    t1, t4, 4f
    mv      t1, t4
4:  sb      t1, UI_UNREAD(s0)
.Lsrf_pal_go:
    lbu     t0, CV_MODE(s5)
    li      t1, 1; bltu t0, t1, .Lsrf_p1b
    li      t1, 2; bgtu t0, t1, .Lsrf_p1b

    li      t1, COL_TFT_FG;     sh t1, CV_FG(s5)
    li      t1, COL_TFT_BG;     sh t1, CV_BG(s5)
    li      t1, COL_TFT_DIM;    sh t1, CV_DIM(s5)
    li      t1, COL_TFT_CARDBG; sh t1, CV_CARDBG(s5)
    li      t1, COL_TFT_CARDBD; sh t1, CV_CARDBD(s5)
    li      t1, COL_TFT_RPTR; beqz s7, 15f; li t1, COL_TFT_COMP
15: li      t2, UI_PAGE_OTA_STATUS; beq s6, t2, 16f
    li      t2, UI_PAGE_OTA_PROMPT; bne s6, t2, 17f
16: li      t1, COL_TFT_AMBER
    lw      t2, 128(sp); li t3, OTA_UI_ERROR; bne t2, t3, 17f; li t1, COL_TFT_RED
17: sh      t1, CV_ACC(s5)

    mv      a0, s5; li a1, 0; li a2, 0; lhu a3, CV_W(s5); lhu a4, CV_H(s5); li a5, COL_TFT_BG
    call    _cv_fill_rect
    j       .Lsrf_route

.Lsrf_p1b:
    li      t1, 1
    sh      t1, CV_FG(s5); sh zero, CV_BG(s5); sh t1, CV_ACC(s5)
    sh      t1, CV_DIM(s5); sh zero, CV_CARDBG(s5); sh t1, CV_CARDBD(s5)

.Lsrf_route:
    lbu     t0, CV_MODE(s5)
    beqz    t0, .Llay_oled128
    li      t1, 1; beq t0, t1, .Llay_tft160
    j       .Llay_large

/* ============================================================================
 * LAYOUT A: Monochrome OLED 128x64 (mode 0)
 * ============================================================================ */
.Llay_oled128:
    lhu     s9, NODE_OFF_BATT_MV(s1)
    beqz    s7, 1f
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 1f
    li      a1, 120; beqz s9, 11f; li a1, 90
11: mv      a0, s5; li a2, 0; li a3, 0; call _cv_icon_ble
1:  beqz    s9, 2f
    addi    a0, sp, 32; mv a1, s9; li a2, 0; call _fmt_volts
    mv      a0, s5; li a1, 127; li a2, 2; addi a3, sp, 32; li a4, 1; call _cv_right_col
2:  mv      a0, s1; mv a1, s7; mv a2, s6; call _resolve_title
    mv      a3, a0
    li      t0, 96
    beqz    s7, 3f
    li      t1, UI_PAGE_OTA_STATUS; bgeu s6, t1, 3f
    li      t0, 88
3:  bnez    s9, 31f; addi t0, t0, 28
31: sh      t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 1; li a2, 2; call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)

    mv      a0, s5; li a1, 0; li a2, 128; li a3, 10; li a4, 1; call _cv_hline
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 4f
    slli    a1, s6, 7; divu a1, a1, s8
    addi    a2, s6, 1; slli a2, a2, 7; divu a2, a2, s8
    mv      a0, s5; li a3, 11; li a4, 1; call _cv_hline
4:
    li      t0, UI_PAGE_OTA_PROMPT; beq s6, t0, .Loled_ota_prompt
    li      t0, UI_PAGE_BLE_PIN;    beq s6, t0, .Loled_ble_pin
    li      t0, UI_PAGE_OTA_STATUS; beq s6, t0, .Loled_ota_status
    beqz    s7, .Loled_rptr
    beqz    s6, .Loled_cp0
    li      t0, 1; beq s6, t0, .Loled_cp1
    li      t0, 2; beq s6, t0, .Loled_nb
    li      t0, 3; beq s6, t0, .Loled_radio
    li      t0, 4; beq s6, t0, .Loled_gps
    li      t0, UI_PAGE_COMP_OTA; beq s6, t0, .Loled_cp_ota
    j       .Loled_adv

.Loled_dots:
    j       .Lsrf_ok

/* ============================================================================
 * LAYOUT B: Full-Bleed 160x80 RGB565 IPS TFT (mode 1: Heltec T096)
 * ============================================================================ */
.Llay_tft160:
    mv      a0, s5; li a1, 0; li a2, 0; li a3, 160; li a4, 14; li a5, COL_TFT_HDR; call _cv_fill_rect
    mv      a0, s5; li a1, 0; li a2, 160; li a3, 14; li a4, COL_TFT_CARDBD; call _cv_hline

    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 1f
    li      t0, 160; mul s9, s6, t0; divu s9, s9, s8
    addi    s10, s6, 1; mul s10, s10, t0; divu s10, s10, s8; j 2f
1:  li      s9, 0; li s10, 160
2:  mv      a0, s5; mv a1, s9; mv a2, s10; li a3, 14; lhu a4, CV_ACC(s5); call _cv_hline
    mv      a0, s5; mv a1, s9; mv a2, s10; li a3, 15; lhu a4, CV_ACC(s5); call _cv_hline

    lhu     s9, NODE_OFF_BATT_MV(s1)
    beqz    s7, 3f
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 3f
    li      a1, 149; beqz s9, 31f; li a1, 118
31: mv      a0, s5; li a2, 2; li a3, 0; call _cv_icon_ble
3:  beqz    s9, 4f
    addi    a0, sp, 32; mv a1, s9; li a2, 0; call _fmt_volts
    mv      a0, s5; li a1, 156; li a2, 3; addi a3, sp, 32; lhu a4, CV_FG(s5); call _cv_right_col
4:  mv      a0, s1; mv a1, s7; mv a2, s6; call _resolve_title
    mv      a3, a0
    li      t0, 124; beqz s7, 5f
    li      t1, UI_PAGE_OTA_STATUS; bgeu s6, t1, 5f
    li      t0, 115
5:  bnez    s9, 51f; addi t0, t0, 28
51: sh      t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 4; li a2, 3; call _cv_text_fg
    li      t0, 160; sh t0, CV_XMAX(s5)

    li      t0, UI_PAGE_OTA_PROMPT; beq s6, t0, .Lt160_ota_prompt
    li      t0, UI_PAGE_BLE_PIN;    beq s6, t0, .Lt160_ble_pin
    li      t0, UI_PAGE_OTA_STATUS; beq s6, t0, .Lt160_ota_status
    beqz    s7, .Lt160_rptr
    beqz    s6, .Lt160_cp0
    li      t0, 1; beq s6, t0, .Lt160_cp1
    li      t0, 2; beq s6, t0, .Lt160_nb
    li      t0, 3; beq s6, t0, .Lt160_radio
    li      t0, 4; beq s6, t0, .Lt160_gps
    li      t0, UI_PAGE_COMP_OTA; beq s6, t0, .Lt160_cp_ota
    j       .Lt160_adv

.Lt160_dots:
    j       .Lsrf_ok

/* ============================================================================
 * LAYOUT C: Large High-Res Screens (240x135 ST7789 TFT, 200x200 & 250x122 EPD)
 * ============================================================================ */
.Llay_large:
    lhu     s9, CV_W(s5)                /* W */
    lhu     s10, CV_H(s5)               /* H */

    lbu     t0, CV_MODE(s5); li t1, 2; bne t0, t1, 1f
    mv      a0, s5; li a1, 0; li a2, 0; mv a3, s9; li a4, 22; li a5, COL_TFT_HDR; call _cv_fill_rect
1:  lhu     a4, CV_FG(s5)
    lbu     t0, CV_MODE(s5); li t1, 2; bne t0, t1, 11f; li a4, COL_TFT_CARDBD
11: mv      a0, s5; li a1, 0; mv a2, s9; li a3, 22; call _cv_hline
    lhu     a4, CV_FG(s5)
    lbu     t0, CV_MODE(s5); li t1, 2; bne t0, t1, 12f; li a4, COL_TFT_CARDBD
12: mv      a0, s5; li a1, 0; mv a2, s9; li a3, 23; call _cv_hline

    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 2f
    mul     t1, s6, s9; divu t1, t1, s8
    addi    t2, s6, 1; mul t2, t2, s9; divu t2, t2, s8; j 3f
2:  li      t1, 0; mv t2, s9
3:  sw      t1, 132(sp); sw t2, 136(sp)
    mv      a0, s5; mv a1, t1; mv a2, t2; li a3, 24; lhu a4, CV_ACC(s5); call _cv_hline
    lw      a1, 132(sp); lw a2, 136(sp)
    mv      a0, s5; li a3, 25; lhu a4, CV_ACC(s5); call _cv_hline

    lhu     t0, NODE_OFF_BATT_MV(s1); sw t0, 140(sp)
    beqz    t0, 4f
    addi    a0, sp, 32; mv a1, t0; li a2, 0; call _fmt_volts
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; addi a1, s9, -6; li a2, 4; addi a3, sp, 32; lhu a4, CV_FG(s5); call _cv_right_col
    li      t0, 1; sb t0, CV_SCALE(s5)
4:  beqz    s7, 5f
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 5f
    lw      t0, 140(sp)
    addi    a1, s9, -20; beqz t0, 41f; addi a1, s9, -78
41: mv      a0, s5; li a2, 3; li a3, 1; call _cv_icon_ble
5:  mv      a0, s1; mv a1, s7; mv a2, s6; call _resolve_title
    mv      a3, a0
    addi    t0, s9, -64
    beqz    s7, 6f
    li      t1, UI_PAGE_OTA_STATUS; bgeu s6, t1, 6f
    addi    t0, s9, -82
6:  lw      t1, 140(sp); bnez t1, 61f; addi t0, t0, 58
61: sh      t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 6; li a2, 4; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    sh      s9, CV_XMAX(s5)

    li      t0, UI_PAGE_OTA_PROMPT; beq s6, t0, .Llg_ota_prompt
    li      t0, UI_PAGE_BLE_PIN;    beq s6, t0, .Llg_ble_pin
    li      t0, UI_PAGE_OTA_STATUS; beq s6, t0, .Llg_ota_status
    beqz    s7, .Llg_rptr
    beqz    s6, .Llg_cp0
    li      t0, 1; beq s6, t0, .Llg_cp1
    li      t0, 2; beq s6, t0, .Llg_nb
    li      t0, 3; beq s6, t0, .Llg_radio
    li      t0, 4; beq s6, t0, .Llg_gps
    li      t0, UI_PAGE_COMP_OTA; beq s6, t0, .Llg_cp_ota
    j       .Llg_adv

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
    li      a0, 1
    j       .Lsrf_epi
.Lsrf_dark:
    li      a0, 0
.Lsrf_epi:
    lw      ra, 220(sp); lw s0, 216(sp); lw s1, 212(sp); lw s2, 208(sp)
    lw      s3, 204(sp); lw s4, 200(sp); lw s5, 196(sp); lw s6, 192(sp)
    lw      s7, 188(sp); lw s8, 184(sp); lw s9, 180(sp); lw s10, 176(sp)
    addi    sp, sp, 224
    ret
.size mc_ui_render_surface, .-mc_ui_render_surface

/* ============================================================================
 * Read-Only UI Strings & 5x7 ASCII + Cyrillic Fonts
 * ============================================================================ */
.section .rodata.ui_strings, "a", @progbits
#include "rodata/ui_resources.inc"
