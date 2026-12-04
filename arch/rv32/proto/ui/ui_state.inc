/* ============================================================================
 * 5. Role-Split Russian UI + OTA Modals & 5-Surface Engine (Pure RV32IMAC)
 *    100% pixel-identical to ARMv7E-M across all 5 display geometries (0..4).
 *    Zero ROM mocks — driven purely by NodeState + weak runtime globals.
 * ============================================================================ */

.ifndef OTA_UI_IDLE
.endif

.ifndef OTA_DECISION_NONE
.endif

.ifndef UI_ACTION_OTA_ACCEPT
.endif

.ifndef UI_MSG_RING_CAP
.endif

.ifndef COMP_CONT_STRIDE_UI
.endif

/* Additional RV32 UiState (32B) byte offsets in +28..31 */
.equ UI_ALERT_CODE,             28
.equ UI_UNREAD,                 29
.equ UI_MANUAL_OFF,             30



/* Canvas context offsets (32 bytes on stack) */

/* RGB565 Dark-Instrument Theme Palette */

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

.section .bss.ui_rv32_state, "aw", @nobits
.balign 4
g_ui_last_st:       .word 0
g_ui_last_node:     .word 0
g_ui_last_ms:       .word 0
g_rv_last_press_ms: .word 0
.weak g_ui_msg_seen
g_ui_msg_seen:      .word 0

/* Weak-pointer table in .rodata so RV32 never emits out-of-range PCREL to 0x0! */
.section .rodata.ui_weak_ptrs, "a", @progbits
.balign 4
.Lw_msg_count:      .word g_ui_msg_count
.Lw_msg_seen:       .word g_ui_msg_seen
.Lw_msg_ring:       .word g_ui_msg_ring
.Lw_last_from:      .word g_last_msg_from
.Lw_last_text:      .word g_last_msg_text
.Lw_last_ts:        .word g_last_msg_ts
.Lw_ota_state:      .word g_ui_ota_state
.Lw_ota_decision:   .word g_ui_ota_decision
.Lw_ota_done:       .word g_ui_ota_done
.Lw_ota_total:      .word g_ui_ota_total
.Lw_ota_err:        .word g_ui_ota_err
.Lw_ota_ver:        .word g_ui_ota_ver
.Lw_ota_src:        .word g_ui_ota_src
.Lw_ota_chk:        .word g_ui_ota_chk
.Lw_adv_feedback:   .word g_ui_adv_feedback
.Lw_ble_pin:        .word g_ui_ble_pin
.Lw_ble_active:     .word g_ui_ble_pin_active
.Lw_noise_dbm:      .word g_ui_noise_dbm
.Lw_last_rssi:      .word g_ui_last_rssi
.Lw_gps_sats:       .word g_ui_gps_sats
.Lw_gps_valid:      .word g_ui_gps_valid
.Lw_air_tx:         .word g_ui_air_tx_permille
.Lw_air_rx:         .word g_ui_air_rx_permille
.Lw_duty_pct:       .word g_ui_duty_pct
.Lw_sleep_pct:      .word g_ui_sleep_pct
.Lw_ts_ctx:         .word g_ts_ctx
.Lw_tz_sec:         .word g_comp_tz_sec
.Lw_show_clk:       .word g_comp_ui_show_clock
.Lw_contacts:       .word g_comp_contacts
.Lw_contact_cnt:    .word g_comp_contact_cnt

/* ============================================================================
 * Button & Intent Handlers:
 *   mc_ui_btn_event(UiState *ui, u32 down, u32 now_ms) -> intent/action
 *   mc_ui_on_button(UiState *ui, u32 intent, u32 role, u32 now_ms) -> action
 *   mc_ui_handle_intent(UiState *ui, u32 intent, u32 role, u32 now_ms) -> action
 * ============================================================================ */
.section .text.mc_ui_btn_event, "ax", @progbits
.balign 4
.globl mc_ui_btn_event
.type mc_ui_btn_event, @function
mc_ui_btn_event:
    beqz    a0, .Lube_none
    sw      a2, UI_LAST_NOW(a0)

    lw      t5, UI_TIMEOUT(a0)
    bnez    t5, .Lube_to_ok
    li      t5, UI_DEF_TIMEOUT_MS
.Lube_to_ok:
    lbu     t6, UI_PAGE_CNT(a0)
    bnez    t6, .Lube_pc_ok
    lbu     t6, UI_ROLE(a0)
    li      t4, MC_ADV_TYPE_REPEATER
    beq     t6, t4, 1f
    li      t6, UI_COMP_PAGES
    j       .Lube_pc_ok
1:  li      t6, UI_RPTR_PAGES
.Lube_pc_ok:

    lbu     t0, UI_IS_DOWN(a0)
    beqz    a1, .Lube_up

    /* Button is DOWN */
    bnez    t0, .Lube_held
    li      t1, 1
    sb      t1, UI_IS_DOWN(a0)
    sw      a2, UI_DOWN_AT(a0)
    /* Check if OTA modal is active -> already awake! */
    la      t2, .Lw_ota_state; lw t2, 0(t2)
    beqz    t2, 2f
    lbu     t2, 0(t2)
    bnez    t2, .Lube_wake_upd
2:  lbu     t2, UI_SCREEN_MODE(a0)
    li      t3, 2
    beq     t2, t3, .Lube_none
    beqz    t2, .Lube_chk_auto
    lbu     t3, UI_MANUAL_OFF(a0)
    lw      t4, UI_LIT_UNTIL(a0)
    or      t2, t3, t4
    beqz    t2, .Lube_none
    sb      zero, UI_MANUAL_OFF(a0)
    bnez    t3, .Lube_set_waking
    bltu    a2, t4, .Lube_wake_upd
.Lube_set_waking:
    sb      t1, UI_WAKING(a0)
    j       .Lube_wake_upd
.Lube_chk_auto:
    lw      t3, UI_LIT_UNTIL(a0)
    beqz    t3, .Lube_wake_upd
    bltu    a2, t3, .Lube_wake_upd
    sb      t1, UI_WAKING(a0)
.Lube_wake_upd:
    add     t3, a2, t5
    sw      t3, UI_LIT_UNTIL(a0)
    li      a0, 0
    ret

.Lube_held:
    lbu     t1, UI_LONG_SENT(a0)
    bnez    t1, .Lube_none
    lw      t2, UI_DOWN_AT(a0)
    sub     t3, a2, t2
    li      t4, UI_LONG_PRESS_MS
    bltu    t3, t4, .Lube_none
    li      t1, 1
    sb      t1, UI_LONG_SENT(a0)
    sb      zero, UI_CLICKS(a0)
    add     t3, a2, t5
    sw      t3, UI_LIT_UNTIL(a0)
    li      t1, 3                       /* ACT */
    j       .Lube_dispatch

.Lube_up:
    beqz    t0, .Lube_idle
    sb      zero, UI_IS_DOWN(a0)
    lbu     t1, UI_LONG_SENT(a0)
    beqz    t1, .Lube_click
    sb      zero, UI_LONG_SENT(a0)
    li      a0, 0
    ret

.Lube_click:
    lbu     t1, UI_CLICKS(a0)
    addi    t1, t1, 1
    sb      t1, UI_CLICKS(a0)
    sw      a2, UI_LAST_UP(a0)
    li      t2, 2
    bltu    t1, t2, .Lube_none
    sb      zero, UI_CLICKS(a0)
    add     t3, a2, t5
    sw      t3, UI_LIT_UNTIL(a0)
    li      t1, 2                       /* BACK */
    j       .Lube_dispatch

.Lube_idle:
    lbu     t1, UI_CLICKS(a0)
    li      t2, 1
    bne     t1, t2, .Lube_none
    lw      t2, UI_LAST_UP(a0)
    sub     t3, a2, t2
    li      t4, UI_MULTI_CLICK_MS
    bleu    t3, t4, .Lube_none
    sb      zero, UI_CLICKS(a0)
    add     t3, a2, t5
    sw      t3, UI_LIT_UNTIL(a0)
    li      t1, 1                       /* NEXT */

.Lube_dispatch:
    la      t3, g_rv_last_press_ms
    sw      a2, 0(t3)

    /* Check OTA modal intercept */
    la      t3, .Lw_ota_state; lw t3, 0(t3)
    beqz    t3, .Lube_no_ota
    lbu     t4, 0(t3)
    beqz    t4, .Lube_no_ota
    sb      zero, UI_WAKING(a0)
    li      t2, OTA_UI_PROMPT
    bne     t4, t2, .Lube_ota_other
    la      t4, .Lw_ota_decision; lw t4, 0(t4)
    li      t2, 3
    bne     t1, t2, .Lube_ota_rej
    beqz    t4, 3f
    li      t2, OTA_DECISION_ACCEPT
    sb      t2, 0(t4)
3:  li      a0, UI_ACTION_OTA_ACCEPT
    ret
.Lube_ota_rej:
    beqz    t4, 4f
    li      t2, OTA_DECISION_REJECT
    sb      t2, 0(t4)
4:  sb      zero, 0(t3)
    li      a0, UI_ACTION_OTA_REJECT
    ret
.Lube_ota_other:
    li      t2, OTA_UI_ERROR
    bne     t4, t2, .Lube_none
    sb      zero, 0(t3)
    li      a0, 1
    ret

.Lube_no_ota:
    lbu     t2, UI_WAKING(a0)
    beqz    t2, .Lube_apply
    sb      zero, UI_WAKING(a0)
    li      a0, 0
    ret

.Lube_apply:
    lbu     t2, UI_PAGE_IDX(a0)
    li      t3, 1
    beq     t1, t3, .Lube_next
    li      t3, 2
    beq     t1, t3, .Lube_back
    mv      a0, t1
    ret
.Lube_next:
    addi    t2, t2, 1
    remu    t2, t2, t6
    sb      t2, UI_PAGE_IDX(a0)
    mv      a0, t1
    ret
.Lube_back:
    add     t2, t2, t6
    addi    t2, t2, -1
    remu    t2, t2, t6
    sb      t2, UI_PAGE_IDX(a0)
    mv      a0, t1
    ret

.Lube_none:
    li      a0, 0
    ret
.size mc_ui_btn_event, .-mc_ui_btn_event

/* u32 mc_ui_on_button(UiState *ui=a0, u32 intent=a1, u32 role=a2, u32 now_ms=a3) -> action */
.section .text.mc_ui_on_button, "ax", @progbits
.balign 4
.globl mc_ui_on_button
.type mc_ui_on_button, @function
.globl mc_ui_handle_intent
.type mc_ui_handle_intent, @function
mc_ui_on_button:
mc_ui_handle_intent:
    beqz    a0, .Luob_zero
    beqz    a1, .Luob_zero
    sw      a3, UI_LAST_NOW(a0)

    /* Active OTA modal intercept */
    la      t0, .Lw_ota_state; lw t0, 0(t0)
    beqz    t0, .Luob_no_ota
    lbu     t1, 0(t0)
    beqz    t1, .Luob_no_ota

    la      t2, g_rv_last_press_ms; sw a3, 0(t2)
    lw      t2, UI_TIMEOUT(a0)
    bnez    t2, 1f; li t2, UI_DEF_TIMEOUT_MS
1:  add     t2, a3, t2; sw t2, UI_LIT_UNTIL(a0)
    sb      zero, UI_WAKING(a0)

    li      t2, OTA_UI_PROMPT
    bne     t1, t2, .Luob_ota_np
    la      t2, .Lw_ota_decision; lw t2, 0(t2)
    li      t3, 3
    bne     a1, t3, .Luob_ota_rej
    beqz    t2, 2f
    li      t3, OTA_DECISION_ACCEPT; sb t3, 0(t2)
2:  li      a0, UI_ACTION_OTA_ACCEPT
    ret
.Luob_ota_rej:
    beqz    t2, 3f
    li      t3, OTA_DECISION_REJECT; sb t3, 0(t2)
3:  sb      zero, 0(t0)
    li      a0, UI_ACTION_OTA_REJECT
    ret
.Luob_ota_np:
    li      t2, OTA_UI_ERROR
    bne     t1, t2, .Luob_zero
    sb      zero, 0(t0)
    j       .Luob_zero

.Luob_no_ota:
    li      t4, UI_RPTR_PAGES
    li      t5, MC_ADV_TYPE_CHAT
    bne     a2, t5, 4f
    li      t4, UI_COMP_PAGES
4:  lbu     t0, UI_SCREEN_MODE(a0)
    li      t1, 2
    beq     t0, t1, .Luob_zero
    la      t2, g_rv_last_press_ms; sw a3, 0(t2)
    beqz    t0, .Luob_auto
    lbu     t1, UI_MANUAL_OFF(a0)
    lw      t3, UI_LIT_UNTIL(a0)
    or      t2, t1, t3
    beqz    t2, .Luob_step              /* static manual-on */
    sb      zero, UI_MANUAL_OFF(a0)
    lw      t2, UI_TIMEOUT(a0)
    bnez    t2, 11f; li t2, UI_DEF_TIMEOUT_MS
11: add     t2, a3, t2
    sw      t2, UI_LIT_UNTIL(a0)
    bnez    t1, .Luob_zero
    bgeu    a3, t3, .Luob_zero
    j       .Luob_step
.Luob_auto:
    lw      t2, UI_TIMEOUT(a0)
    bnez    t2, 5f; li t2, UI_DEF_TIMEOUT_MS
5:  lw      t3, UI_LIT_UNTIL(a0)
    add     t2, a3, t2
    sw      t2, UI_LIT_UNTIL(a0)
    bgeu    a3, t3, .Luob_zero          /* dark screen -> wake only */

.Luob_step:
    lbu     t0, UI_PAGE_IDX(a0)
    li      t1, 1
    bne     a1, t1, 6f
    addi    t0, t0, 1
    bltu    t0, t4, 8f
    li      t0, 0
8:  sb      t0, UI_PAGE_IDX(a0)
    j       .Luob_zero
6:  li      t1, 2
    bne     a1, t1, 7f
    bnez    t0, 9f
    addi    t0, t4, -1
    j       10f
9:  addi    t0, t0, -1
10: sb      t0, UI_PAGE_IDX(a0)
    j       .Luob_zero
7:  li      t1, 3
    bne     a1, t1, .Luob_zero
    addi    a0, t0, 1
    ret
.Luob_zero:
    li      a0, 0
    ret
.size mc_ui_on_button, .-mc_ui_on_button


/* ============================================================================
 * 6. Multi-Surface Canvas Rasterizer, Typography & Formatters (Pure RV32IMAC)
 * ============================================================================ */
.section .text.mc_ui_render, "ax", @progbits
.balign 4

/* u32 _rv_u64_div32(u32 lo=a0, u32 hi=a1, u32 den=a2) -> quot_lo=a0 */
_rv_u64_div32:
    beqz    a2, .Lr64_z
    li      t0, 0                       /* rem */
    li      t1, 0                       /* quot */
    li      t2, 64
1:  srli    t3, a1, 31
    slli    t0, t0, 1
    or      t0, t0, t3
    srli    t3, a0, 31
    slli    a1, a1, 1
    or      a1, a1, t3
    slli    a0, a0, 1
    slli    t1, t1, 1
    bltu    t0, a2, 2f
    sub     t0, t0, a2
    ori     t1, t1, 1
2:  addi    t2, t2, -1
    bnez    t2, 1b
    mv      a0, t1
    ret
.Lr64_z:
    li      a0, 0
    ret
