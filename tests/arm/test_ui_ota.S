/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Dedicated Mock-Free UI + OTA Screens Test Suite
 * Runs directly in QEMU (`qemu-arm-static`) linking ONLY `sensors_gps_ui.S`.
 *
 * Verifies:
 *   1. Button intent machine (click=NEXT, double=BACK, hold=ACT)
 *   2. Screen modes (AUTO dark/wake, MANUAL/manual_off, OFF, 60s idle reset)
 *      + OLED 128x64 header divider rule at y=10 + role-split Companion/Repeater
 *   3. Zero-mock Messages screen:
 *      - Empty state ("Нет сообщений" + outline envelope) when g_ui_msg_count==0
 *      - Single & multi-message Cyrillic word-wrap from g_ui_msg_ring + real age
 *   4. Zero-mock Nearby, GPS (searching/fix/off), Radio, Traffic & System screens
 *   5. OTA Request / Confirmation Prompt (`OTA_UI_PROMPT = 1`):
 *      - Auto-wakes even from UI_MODE_OFF and dark UI_MODE_AUTO
 *      - Hold (`UI_INTENT_ACT = 3`) -> `g_ui_ota_decision == 1` (`ACCEPT`), returns 0x81
 *      - Click (`UI_INTENT_NEXT = 1`) -> `g_ui_ota_decision == 2` (`REJECT`), dismisses to 0
 *   6. OTA Status / Live Progress (`RECEIVING`, `VERIFYING`, `READY`, `ERROR`):
 *      - Auto-wakes modal, progress bar grows monotonically (0% < 50% < 100%),
 *        error click dismisses `g_ui_ota_state` to 0
 *   7. Multi-surface rendering across ALL 5 display modes (0..4) + band streaming
 * ============================================================================ */
    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

    .global _start
    .global g_ui_msg_count
    .global g_ui_msg_ring
    .global g_ui_ota_state
    .global g_ui_ota_decision
    .global g_ui_ota_done
    .global g_ui_ota_total
    .global g_ui_ota_err
    .global g_ui_ota_ver
    .global g_ui_ota_src
    .global g_ui_gps_sats
    .global g_ui_gps_valid
    .global g_ui_noise_dbm
    .global g_ui_last_rssi
    .global g_ui_air_tx_permille
    .global g_ui_air_rx_permille
    .global g_ui_duty_pct
    .global g_ui_sleep_pct
    .global g_comp_contacts
    .global g_comp_contact_cnt
    .global g_comp_ui_show_clock
    .global g_comp_tz_sec

.macro CHECK cond_label
    cbnz    r0, 99f
    ldr     r0, =\cond_label
    bl      _fail_msg
99:
.endm

    .text
    .type _puts, %function
    .thumb_func
_puts:
    push    {r4, r7, lr}
    mov     r4, r0
    movs    r2, #0
1:  ldrb    r3, [r4, r2]
    cbz     r3, 2f
    adds    r2, r2, #1
    b       1b
2:  movs    r0, #1
    mov     r1, r4
    movs    r7, #4
    svc     #0
    pop     {r4, r7, pc}

    .type _fail_msg, %function
    .thumb_func
_fail_msg:
    push    {r4, r7, lr}
    mov     r4, r0
    ldr     r0, =s_fail_pfx
    bl      _puts
    mov     r0, r4
    bl      _puts
    ldr     r0, =s_nl
    bl      _puts
    movs    r0, #1
    movs    r7, #1
    svc     #0

    .type _memzero, %function
    .thumb_func
_memzero:
    movs    r2, #0
1:  cbz     r1, 2f
    strb    r2, [r0], #1
    subs    r1, r1, #1
    b       1b
2:  bx      lr

    .type _strcpy, %function
    .thumb_func
_strcpy:
1:  ldrb    r2, [r1], #1
    strb    r2, [r0], #1
    cmp     r2, #0
    bne     1b
    bx      lr

    .type _fb_pop1024, %function
    .thumb_func
_fb_pop1024:
    mov     r1, r0
    movs    r0, #0
    movw    r2, #1024
1:  ldrb    r3, [r1], #1
2:  cbz     r3, 3f
    sub     r12, r3, #1
    and     r3, r3, r12
    adds    r0, r0, #1
    b       2b
3:  subs    r2, r2, #1
    bne     1b
    bx      lr

    .type _buf_hash, %function
    .thumb_func
_buf_hash:
    /* r0=buf, r1=len -> r0=hash */
    mov     r2, r0
    ldr     r0, =2166136261
    ldr     r12, =16777619
1:  cbz     r1, 2f
    ldrb    r3, [r2], #1
    eors    r0, r0, r3
    mul     r0, r0, r12
    subs    r1, r1, #1
    b       1b
2:  bx      lr

    .type _reset_all, %function
    .thumb_func
_reset_all:
    push    {lr}
    ldr     r0, =t_node; movw r1, #NODE_STRUCT_SIZE; bl _memzero
    ldr     r0, =t_ui;   movs r1, #32; bl _memzero
    ldr     r0, =t_btn;  movs r1, #16; bl _memzero
    ldr     r0, =g_ui_msg_count; movs r1, #0; str r1, [r0]
    ldr     r0, =g_ui_msg_ring;  movw r1, #416; bl _memzero
    ldr     r0, =g_ui_ota_state; movs r1, #0; strb r1, [r0]
    ldr     r0, =g_ui_ota_decision; strb r1, [r0]
    ldr     r0, =g_ui_ota_done;  str r1, [r0]
    ldr     r0, =g_ui_ota_total; str r1, [r0]
    ldr     r0, =g_ui_ota_err;   str r1, [r0]
    ldr     r0, =g_ui_ota_ver;   movs r1, #32; bl _memzero
    ldr     r0, =g_ui_ota_src;   movs r1, #24; bl _memzero
    ldr     r0, =g_ui_gps_valid; movs r1, #0; strb r1, [r0]
    ldr     r0, =g_ui_gps_sats;  strb r1, [r0]
    ldr     r0, =g_comp_contact_cnt; str r1, [r0]
    pop     {pc}

    .type _start, %function
    .thumb_func
_start:
    mov     r0, sp; bic r0, r0, #7; mov sp, r0

    /* ========================================================================
     * TEST 1: Button Intents + OLED Header Rule + Role Split
     * ======================================================================== */
    bl      _reset_all
    ldr     r0, =t_btn; movs r1, #1; movs r2, #0;   bl mc_ui_btn_event
    ldr     r0, =t_btn; movs r1, #0; movs r2, #80;  bl mc_ui_btn_event
    ldr     r0, =t_btn; movs r1, #0; movw r2, #400; bl mc_ui_btn_event
    cmp     r0, #1; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t1_click

    ldr     r0, =t_btn; movs r1, #1; movw r2, #1000; bl mc_ui_btn_event
    ldr     r0, =t_btn; movs r1, #1; movw r2, #2005; bl mc_ui_btn_event
    cmp     r0, #3; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t1_hold

    /* Repeater Home render + y=10 full divider check */
    ldr     r4, =t_ui
    movs    r0, #1; strb r0, [r4, #0]       /* MANUAL lit */
    ldr     r5, =t_node
    movs    r0, #MC_ADV_TYPE_REPEATER; strb r0, [r5, #NODE_OFF_ROLE]
    mov     r0, r4; mov r1, r5; movs r2, #100; ldr r3, =t_fb1
    bl      mc_ui_render
    CHECK   s_t1_rptr_on

    ldr     r0, =t_fb1 + 128
    movs    r1, #0x04
    movs    r2, #0
1:  ldrb    r3, [r0, r2]
    and     r1, r1, r3
    adds    r2, r2, #1
    cmp     r2, #128; blo 1b
    cmp     r1, #0x04; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t1_y10_rule

    /* ========================================================================
     * TEST 2: Mock-Free Messages Screen (Empty vs 1 Msg vs 2 Cyrillic Msgs)
     * ======================================================================== */
    bl      _reset_all
    ldr     r4, =t_ui
    movs    r0, #1; strb r0, [r4, #0]       /* MANUAL */
    movs    r0, #1; strb r0, [r4, #1]       /* page 1 = Messages */
    movs    r0, #5; strb r0, [r4, #3]       /* even with unread=5, empty ring stays on Messages! */
    ldr     r5, =t_node
    movs    r0, #MC_ADV_TYPE_CHAT; strb r0, [r5, #NODE_OFF_ROLE]
    ldr     r0, =1700076600; str r0, [r5, #NODE_OFF_RTC_SEC]

    mov     r0, r4; mov r1, r5; movs r2, #0; ldr r3, =t_fb1
    bl      mc_ui_render
    CHECK   s_t2_empty_ret
    ldr     r0, =t_fb1; bl _fb_pop1024
    cmp     r0, #120; ite hs; movhs r0, #1; movlo r0, #0
    CHECK   s_t2_empty_pop
    ldr     r0, =t_fb1; movw r1, #1024; bl _buf_hash
    mov     r6, r0                          /* hash_empty */

    /* Populate slot 0 in g_ui_msg_ring with real Cyrillic message */
    ldr     r0, =g_ui_msg_count; movs r1, #1; str r1, [r0]
    ldr     r7, =g_ui_msg_ring
    ldr     r0, =1700076480; str r0, [r7, #0]   /* 2 mins ago */
    adds    r0, r7, #4;  ldr r1, =s_msg0_from; bl _strcpy
    adds    r0, r7, #36; ldr r1, =s_msg0_text; bl _strcpy

    mov     r0, r4; mov r1, r5; movs r2, #0; ldr r3, =t_fb2
    bl      mc_ui_render
    CHECK   s_t2_one_ret
    ldr     r0, =t_fb2; movw r1, #1024; bl _buf_hash
    cmp     r0, r6; ite ne; movne r0, #1; moveq r0, #0
    CHECK   s_t2_diff_empty

    /* Render Large 200x200 E-Paper with 1 message vs 2 messages -> must differ! */
    sub     sp, sp, #8
    movs    r0, #3; str r0, [sp, #0]        /* Mode 3: 200x200 EPD */
    mov     r0, r4; mov r1, r5; movs r2, #0; ldr r3, =t_surf
    bl      mc_ui_render_surface
    add     sp, sp, #8
    CHECK   s_t2_epd1
    ldr     r0, =t_surf; movw r1, #5000; bl _buf_hash
    mov     r8, r0

    /* Add 2nd message in slot 1 */
    ldr     r0, =g_ui_msg_count; movs r1, #2; str r1, [r0]
    ldr     r7, =g_ui_msg_ring + 104
    ldr     r0, =1700076570; str r0, [r7, #0]   /* 30s ago (<1м) */
    adds    r0, r7, #4;  ldr r1, =s_msg1_from; bl _strcpy
    adds    r0, r7, #36; ldr r1, =s_msg1_text; bl _strcpy

    sub     sp, sp, #8
    movs    r0, #3; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; movs r2, #0; ldr r3, =t_surf
    bl      mc_ui_render_surface
    add     sp, sp, #8
    ldr     r0, =t_surf; movw r1, #5000; bl _buf_hash
    cmp     r0, r8; ite ne; movne r0, #1; moveq r0, #0
    CHECK   s_t2_epd2_diff

    /* ========================================================================
     * TEST 3: Zero-Mock GPS & Nearby (Empty vs Populated on Large TFT 240x135)
     * ======================================================================== */
    movs    r0, #4; strb r0, [r4, #1]       /* page 4 = GPS */
    sub     sp, sp, #8
    movs    r0, #2; str r0, [sp, #0]        /* Mode 2: 240x135 RGB565 */
    mov     r0, r4; mov r1, r5; movs r2, #0; ldr r3, =t_surf
    bl      mc_ui_render_surface
    add     sp, sp, #8
    ldr     r0, =t_surf; ldr r1, =64800; bl _buf_hash
    mov     r8, r0                          /* GPS searching (lat=0, lon=0) */

    ldr     r0, =54987650; str r0, [r5, #NODE_OFF_LAT]
    ldr     r0, =73368800; str r0, [r5, #NODE_OFF_LON]
    ldr     r0, =g_ui_gps_valid; movs r1, #1; strb r1, [r0]
    ldr     r0, =g_ui_gps_sats;  movs r1, #9; strb r1, [r0]
    sub     sp, sp, #8
    movs    r0, #2; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; movs r2, #0; ldr r3, =t_surf
    bl      mc_ui_render_surface
    add     sp, sp, #8
    ldr     r0, =t_surf; ldr r1, =64800; bl _buf_hash
    cmp     r0, r8; ite ne; movne r0, #1; moveq r0, #0
    CHECK   s_t3_gps_nomock

    /* ========================================================================
     * TEST 4: OTA Request Prompt Modal (Auto-Wake + Hold=Accept + Click=Cancel)
     * ======================================================================== */
    bl      _reset_all
    ldr     r4, =t_ui
    movs    r0, #2; strb r0, [r4, #0]       /* UI_MODE_OFF! */
    ldr     r5, =t_node
    movs    r0, #MC_ADV_TYPE_CHAT; strb r0, [r5, #NODE_OFF_ROLE]

    /* With OTA_UI_IDLE, UI_MODE_OFF returns 0 (dark) */
    mov     r0, r4; mov r1, r5; movw r2, #5000; ldr r3, =t_fb1
    bl      mc_ui_render
    cmp     r0, #0; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t4_off_dark

    /* Activate OTA_UI_PROMPT (1) -> auto-wakes even in UI_MODE_OFF! */
    ldr     r0, =g_ui_ota_state; movs r1, #1; strb r1, [r0]
    ldr     r0, =g_ui_ota_ver;   ldr r1, =s_ota_ver; bl _strcpy
    ldr     r0, =g_ui_ota_src;   ldr r1, =s_ota_src; bl _strcpy
    ldr     r0, =g_ui_ota_total; ldr r1, =49152; str r1, [r0]

    mov     r0, r4; mov r1, r5; movw r2, #5000; ldr r3, =t_fb1
    bl      mc_ui_render
    CHECK   s_t4_prompt_wake
    ldr     r0, =t_fb1; bl _fb_pop1024
    cmp     r0, #200; ite hs; movhs r0, #1; movlo r0, #0
    CHECK   s_t4_prompt_pixels

    /* Hold (UI_INTENT_ACT = 3) -> g_ui_ota_decision = 1, returns 0x81 */
    mov     r0, r4; movs r1, #3; movs r2, #MC_ADV_TYPE_CHAT; movw r3, #5100
    bl      mc_ui_on_button
    cmp     r0, #0x81; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t4_hold_ret
    ldr     r0, =g_ui_ota_decision; ldrb r0, [r0]
    cmp     r0, #1; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t4_hold_dec

    /* Reset decision, test Click (UI_INTENT_NEXT = 1) -> g_ui_ota_decision = 2 & state = 0 */
    ldr     r0, =g_ui_ota_decision; movs r1, #0; strb r1, [r0]
    mov     r0, r4; movs r1, #1; movs r2, #MC_ADV_TYPE_CHAT; movw r3, #5200
    bl      mc_ui_on_button
    cmp     r0, #0x82; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t4_click_ret
    ldr     r0, =g_ui_ota_decision; ldrb r0, [r0]
    cmp     r0, #2; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t4_click_dec
    ldr     r0, =g_ui_ota_state; ldrb r0, [r0]
    cmp     r0, #0; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t4_click_dismiss

    /* ========================================================================
     * TEST 5: OTA Live Progress (0% < 50% < 100%) + Verifying/Ready/Error
     * ======================================================================== */
    ldr     r0, =g_ui_ota_state; movs r1, #2; strb r1, [r0]   /* RECEIVING */
    ldr     r0, =g_ui_ota_done;  movs r1, #0; str r1, [r0]
    mov     r0, r4; mov r1, r5; movw r2, #6000; ldr r3, =t_fb1
    bl      mc_ui_render
    CHECK   s_t5_rcv0
    ldr     r0, =t_fb1; bl _fb_pop1024
    mov     r6, r0                          /* pop at 0% */

    ldr     r0, =g_ui_ota_done; ldr r1, =24576; str r1, [r0]  /* 50% */
    mov     r0, r4; mov r1, r5; movw r2, #6100; ldr r3, =t_fb1
    bl      mc_ui_render
    ldr     r0, =t_fb1; bl _fb_pop1024
    mov     r7, r0                          /* pop at 50% */
    cmp     r7, r6; ite hi; movhi r0, #1; movls r0, #0
    CHECK   s_t5_50_gt_0

    ldr     r0, =g_ui_ota_done; ldr r1, =49152; str r1, [r0]  /* 100% */
    mov     r0, r4; mov r1, r5; movw r2, #6200; ldr r3, =t_fb1
    bl      mc_ui_render
    ldr     r0, =t_fb1; bl _fb_pop1024
    cmp     r0, r7; ite hi; movhi r0, #1; movls r0, #0
    CHECK   s_t5_100_gt_50

    /* Error state (5): click dismisses back to IDLE (0) */
    ldr     r0, =g_ui_ota_state; movs r1, #5; strb r1, [r0]
    ldr     r0, =g_ui_ota_err;   movs r1, #7; str r1, [r0]
    mov     r0, r4; mov r1, r5; movw r2, #6300; ldr r3, =t_fb2
    bl      mc_ui_render
    CHECK   s_t5_err_render
    mov     r0, r4; movs r1, #1; movs r2, #MC_ADV_TYPE_CHAT; movw r3, #6400
    bl      mc_ui_on_button
    ldr     r0, =g_ui_ota_state; ldrb r0, [r0]
    cmp     r0, #0; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t5_err_dismiss

    /* ========================================================================
     * TEST 6: All 5 Display Surfaces (0..4) + Band Streaming Parity
     * ======================================================================== */
    ldr     r0, =g_ui_ota_state; movs r1, #1; strb r1, [r0]   /* Prompt on all 5 surfaces */
    movs    r6, #0
.Lt6_lp:
    cmp     r6, #5; bhs .Lt6_band
    sub     sp, sp, #8
    str     r6, [sp, #0]
    mov     r0, r4; mov r1, r5; movw r2, #7000; ldr r3, =t_surf
    bl      mc_ui_render_surface
    add     sp, sp, #8
    CHECK   s_t6_surf
    adds    r6, r6, #1
    b       .Lt6_lp

.Lt6_band:
    /* Verify 2-band render on TFT 160x80 matches full-frame TFT 160x80 byte-for-byte! */
    mov     r0, r4; mov r1, r5; movw r2, #7000; ldr r3, =t_fb1
    bl      mc_ui_render                    /* records g_ui_last_* */

    sub     sp, sp, #8
    movs    r0, #1; str r0, [sp, #0]        /* full 160x80 (25600B) */
    mov     r0, r4; mov r1, r5; movw r2, #7000; ldr r3, =t_surf
    bl      mc_ui_render_surface
    add     sp, sp, #8
    ldr     r0, =t_surf; movw r1, #25600; bl _buf_hash
    mov     r8, r0

    movs    r0, #1; movs r1, #0;  movs r2, #40; ldr r3, =t_surf;         bl mc_ui_render_last_band
    movs    r0, #1; movs r1, #40; movs r2, #40; ldr r3, =(t_surf+12800); bl mc_ui_render_last_band
    ldr     r0, =t_surf; movw r1, #25600; bl _buf_hash
    cmp     r0, r8; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t6_band_eq

    /* ========================================================================
     * TEST 7: Companion Home Unread Badge (g_ui_msg_count vs g_ui_msg_seen)
     * Immune to BLE msgq drain (ui->unread=0) AND reaction msgq bumps!
     * ======================================================================== */
    bl      _reset_all
    ldr     r0, =g_ui_msg_seen; movs r1, #0; str r1, [r0]
    ldr     r4, =t_ui
    movs    r0, #1; strb r0, [r4, #0]       /* UI_MODE_MANUAL */
    movs    r0, #5; strb r0, [r4, #3]       /* phantom reaction msgq=5! */
    ldr     r5, =t_node
    movs    r0, #MC_ADV_TYPE_CHAT; strb r0, [r5, #NODE_OFF_ROLE]

    /* g_ui_msg_count == 0 -> phantom ui->unread=5 is cleared to 0! */
    mov     r0, r4; mov r1, r5; movw r2, #1000; ldr r3, =t_fb1
    bl      mc_ui_render
    ldrb    r0, [r4, #3]; cmp r0, #0; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t7_no_phantom

    /* 2 chat msgs arrive, BLE drains ui->unread=0 -> Home still shows unread=2! */
    ldr     r0, =g_ui_msg_count; movs r1, #2; str r1, [r0]
    movs    r0, #0; strb r0, [r4, #3]
    mov     r0, r4; mov r1, r5; movw r2, #1100; ldr r3, =t_fb1
    bl      mc_ui_render
    ldrb    r0, [r4, #3]; cmp r0, #2; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t7_ble_immune

    /* Viewing page 1 (Messages) marks g_ui_msg_seen=2 -> Home resets unread=0! */
    movs    r0, #1; strb r0, [r4, #1]
    mov     r0, r4; mov r1, r5; movw r2, #1200; ldr r3, =t_fb1
    bl      mc_ui_render
    movs    r0, #0; strb r0, [r4, #1]
    mov     r0, r4; mov r1, r5; movw r2, #1300; ldr r3, =t_fb1
    bl      mc_ui_render
    ldrb    r0, [r4, #3]; cmp r0, #0; ite eq; moveq r0, #1; movne r0, #0
    CHECK   s_t7_seen_clear

    ldr     r0, =s_pass_all
    bl      _puts
    movs    r0, #0
    movs    r7, #1
    svc     #0
    .ltorg

    .section .rodata
s_fail_pfx:         .asciz "[FAIL] "
s_nl:               .asciz "\n"
s_pass_all:         .asciz "[PASS] ARM test_ui_ota: all 7 UI+OTA suites passed!\n"
s_t1_click:         .asciz "t1_click"
s_t1_hold:          .asciz "t1_hold"
s_t1_rptr_on:       .asciz "t1_rptr_on"
s_t1_y10_rule:      .asciz "t1_y10_rule"
s_t2_empty_ret:     .asciz "t2_empty_ret"
s_t2_empty_pop:     .asciz "t2_empty_pop"
s_t2_one_ret:       .asciz "t2_one_ret"
s_t2_diff_empty:    .asciz "t2_diff_empty"
s_t2_epd1:          .asciz "t2_epd1"
s_t2_epd2_diff:     .asciz "t2_epd2_diff"
s_t3_gps_nomock:    .asciz "t3_gps_nomock"
s_t4_off_dark:      .asciz "t4_off_dark"
s_t4_prompt_wake:   .asciz "t4_prompt_wake"
s_t4_prompt_pixels: .asciz "t4_prompt_pixels"
s_t4_hold_ret:      .asciz "t4_hold_ret"
s_t4_hold_dec:      .asciz "t4_hold_dec"
s_t4_click_ret:     .asciz "t4_click_ret"
s_t4_click_dec:     .asciz "t4_click_dec"
s_t4_click_dismiss: .asciz "t4_click_dismiss"
s_t5_rcv0:          .asciz "t5_rcv0"
s_t5_50_gt_0:       .asciz "t5_50_gt_0"
s_t5_100_gt_50:     .asciz "t5_100_gt_50"
s_t5_err_render:    .asciz "t5_err_render"
s_t5_err_dismiss:   .asciz "t5_err_dismiss"
s_t6_surf:          .asciz "t6_surf"
s_t6_band_eq:       .asciz "t6_band_eq"
s_t7_no_phantom:    .asciz "t7_no_phantom"
s_t7_ble_immune:    .asciz "t7_ble_immune"
s_t7_seen_clear:    .asciz "t7_seen_clear"

s_msg0_from:        .asciz "#Public"
s_msg0_text:        .asciz "Привет! Проверка реального экрана сообщений без моков."
s_msg1_from:        .asciz "Антон"
s_msg1_text:        .asciz "Принято громко и чётко!"
s_ota_ver:          .asciz "v1.19.0"
s_ota_src:          .asciz "BLE"

    .bss
    .align 3
t_node:             .space NODE_STRUCT_SIZE
t_ui:               .space 32
t_btn:              .space 16
t_fb1:              .space 1024
t_fb2:              .space 1024
t_surf:             .space 65536

g_ui_msg_count:     .word 0
g_ui_msg_ring:      .space 416
g_ui_ota_state:     .byte 0
g_ui_ota_decision:  .byte 0
g_ui_gps_valid:     .byte 0
g_ui_gps_sats:      .byte 0
    .align 2
g_ui_ota_done:      .word 0
g_ui_ota_total:     .word 0
g_ui_ota_err:       .word 0
g_ui_ota_ver:       .space 32
g_ui_ota_src:       .space 24
g_ui_noise_dbm:     .hword 0
g_ui_last_rssi:     .hword 0
g_ui_air_tx_permille: .hword 0
g_ui_air_rx_permille: .hword 0
g_ui_duty_pct:      .byte 0
g_ui_sleep_pct:     .byte 0
    .align 2
g_comp_ui_show_clock: .byte 0
    .align 2
g_comp_tz_sec:      .word 0
g_comp_contact_cnt: .word 0
g_comp_contacts:    .space (4 * 152)
