/* ============================================================================
 * 4. ROLE-SPLIT RUSSIAN UI + OTA MODALS & 5-SURFACE ENGINE (Pure Xtensa LX7)
 *    Windowed ABI (`entry`/`call8`/`retw.n`): ONLY a2..a7 are live across
 *    `call8` (a8..a15 are callee a0..a7); all extra locals live on stack below
 *    the top-32B hardware window spill area. ZERO muluh/mulsh/quou/remu!
 *    100% pixel-identical to ARMv7E-M & RV32IMAC across all 5 display modes!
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

/* Sub-bytes inside UI_OFF_STAT (+36..39) */
.equ UI_OFF_ALERT_B,            36
.equ UI_OFF_UNREAD_B,           37
.equ UI_OFF_MANOFF_B,           38



/* Canvas context offsets (32 bytes on stack) */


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

    .bss
    .align 4
g_ui_last_st:       .word 0
g_ui_last_node:     .word 0
g_ui_last_ms:       .word 0
    .weak g_ui_msg_seen
g_ui_msg_seen:      .word 0

    .text

/* ----------------------------------------------------------------------------
 * Division helpers (leaf functions — ZERO quou/remu/muluh!)
 * Also provides `.weak xt_udiv32` so sensors_gps_ui.S links standalone!
 * ---------------------------------------------------------------------------- */

/* xt_ui_divmod32(num=a2, den=a3) -> a2=quot, a3=rem */
    .align 4
    .weak xt_udiv32
    .type xt_udiv32, @function
xt_udiv32:
    .type xt_ui_divmod32, @function
xt_ui_divmod32:
    entry   sp, 32
    movi    a8, 0
    movi    a9, 0
    beqz    a3, 3f
    movi    a10, 32
1:  srli    a11, a2, 31
    slli    a9, a9, 1
    or      a9, a9, a11
    slli    a2, a2, 1
    slli    a8, a8, 1
    bltu    a9, a3, 2f
    sub     a9, a9, a3
    addi    a8, a8, 1
2:  addi    a10, a10, -1
    bnez    a10, 1b
3:  mov     a2, a8
    mov     a3, a9
    retw.n
    .size xt_ui_divmod32, .-xt_ui_divmod32

/* xt_mul_div32(val=a2, mul_small=a3, den=a4) -> a2 = ((u64)val * mul_small) / den */
    .align 4
    .type xt_mul_div32, @function
xt_mul_div32:
    entry   sp, 32
    beqz    a4, .Lxmd_z
    extui   a5, a2, 0, 16
    srli    a6, a2, 16
    mull    a5, a5, a3
    mull    a6, a6, a3
    srli    a7, a5, 16
    add     a6, a6, a7
    extui   a5, a5, 0, 16
    slli    a7, a6, 16
    or      a5, a5, a7
    srli    a6, a6, 16

    movi    a7, 0
    movi    a8, 0
    movi    a9, 64
1:  srli    a10, a6, 31
    slli    a7, a7, 1
    or      a7, a7, a10
    srli    a10, a5, 31
    slli    a6, a6, 1
    or      a6, a6, a10
    slli    a5, a5, 1
    slli    a8, a8, 1
    bltu    a7, a4, 2f
    sub     a7, a7, a4
    addi    a8, a8, 1
2:  addi    a9, a9, -1
    bnez    a9, 1b
    mov     a2, a8
    retw.n
.Lxmd_z:
    movi    a2, 0
    retw.n
    .size xt_mul_div32, .-xt_mul_div32

/* ----------------------------------------------------------------------------
 * Button & Intent Handlers (leaf functions)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ui_btn_event
    .type mc_ui_btn_event, @function
mc_ui_btn_event:
    entry   sp, 32
    beqz    a2, .Lube_none

    l32i    a5, a2, UI_OFF_PAGE_CNT
    bnez    a5, .Lube_pc_ok
    l32i    a8, a2, UI_OFF_ROLE
    movi    a9, MC_ADV_TYPE_REPEATER
    movi    a5, UI_COMP_PAGES
    bne     a8, a9, 1f
    movi    a5, UI_RPTR_PAGES
1:  s32i    a5, a2, UI_OFF_PAGE_CNT
.Lube_pc_ok:

    l8ui    a6, a2, UI_OFF_IS_DOWN
    movi    a7, UI_EVT_NONE
    beqz    a3, .Lube_up

    bnez    a6, .Lube_still_down
    movi    a8, 1
    s8i     a8, a2, UI_OFF_IS_DOWN
    s32i    a4, a2, UI_OFF_DOWN_AT

    movi    a8, g_ui_ota_state
    beqz    a8, 2f
    l8ui    a8, a8, 0
    bnez    a8, .Lube_refresh
2:  l32i    a8, a2, UI_OFF_MODE
    movi    a9, 2
    beq     a8, a9, .Lube_none
    movi    a9, 1
    bne     a8, a9, .Lube_chk_auto
    l8ui    a9, a2, UI_OFF_MANOFF_B
    l32i    a10, a2, UI_OFF_LIT_UNTIL
    or      a11, a9, a10
    beqz    a11, .Lube_none
    movi    a11, 0
    s8i     a11, a2, UI_OFF_MANOFF_B
    bnez    a9, .Lube_set_waking
    bltu    a4, a10, .Lube_refresh
.Lube_set_waking:
    movi    a8, 1
    s8i     a8, a2, UI_OFF_WAKING
    j       .Lube_refresh
.Lube_chk_auto:
    l32i    a9, a2, UI_OFF_LIT_UNTIL
    beqz    a9, .Lube_refresh
    bltu    a4, a9, .Lube_refresh
    movi    a8, 1
    s8i     a8, a2, UI_OFF_WAKING
.Lube_refresh:
    movi    a8, UI_SCREEN_TIMEOUT_MS
    add     a8, a4, a8
    s32i    a8, a2, UI_OFF_LIT_UNTIL
    j       .Lube_none

.Lube_still_down:
    l8ui    a8, a2, UI_OFF_LONG_SENT
    bnez    a8, .Lube_none
    l32i    a9, a2, UI_OFF_DOWN_AT
    sub     a9, a4, a9
    movi    a10, UI_LONG_PRESS_MS
    bltu    a9, a10, .Lube_none
    movi    a8, 1
    s8i     a8, a2, UI_OFF_LONG_SENT
    movi    a8, 0
    s8i     a8, a2, UI_OFF_CLICKS
    movi    a7, UI_EVT_ACT
    j       .Lube_dispatch

.Lube_up:
    beqz    a6, .Lube_idle_up
    movi    a8, 0
    s8i     a8, a2, UI_OFF_IS_DOWN
    l8ui    a9, a2, UI_OFF_LONG_SENT
    beqz    a9, .Lube_count_click
    s8i     a8, a2, UI_OFF_LONG_SENT
    j       .Lube_none

.Lube_count_click:
    l8ui    a8, a2, UI_OFF_CLICKS
    addi    a8, a8, 1
    s32i    a4, a2, UI_OFF_LAST_UP
    movi    a9, 2
    bgeu    a8, a9, .Lube_double
    s8i     a8, a2, UI_OFF_CLICKS
    j       .Lube_none

.Lube_double:
    movi    a8, 0
    s8i     a8, a2, UI_OFF_CLICKS
    movi    a7, UI_EVT_BACK
    j       .Lube_dispatch

.Lube_idle_up:
    l8ui    a8, a2, UI_OFF_CLICKS
    movi    a9, 1
    bne     a8, a9, .Lube_none
    l32i    a9, a2, UI_OFF_LAST_UP
    sub     a9, a4, a9
    movi    a10, UI_MULTI_CLICK_MS
    bgeu    a10, a9, .Lube_none
    movi    a8, 0
    s8i     a8, a2, UI_OFF_CLICKS
    movi    a7, UI_EVT_NEXT

.Lube_dispatch:
    s32i    a4, a2, UI_OFF_LAST_PRESS
    l32i    a8, a2, UI_OFF_MODE
    movi    a9, 2
    beq     a8, a9, .Lube_chk_ota_only
    movi    a9, 1
    bne     a8, a9, 1f
    l8ui    a9, a2, UI_OFF_MANOFF_B
    l32i    a10, a2, UI_OFF_LIT_UNTIL
    or      a9, a9, a10
    beqz    a9, .Lube_chk_ota_only
    movi    a9, 0
    s8i     a9, a2, UI_OFF_MANOFF_B
1:  movi    a8, UI_SCREEN_TIMEOUT_MS
    add     a8, a4, a8
    s32i    a8, a2, UI_OFF_LIT_UNTIL
.Lube_chk_ota_only:

    movi    a8, g_ui_ota_state
    beqz    a8, .Lube_no_ota
    l8ui    a9, a8, 0
    beqz    a9, .Lube_no_ota
    movi    a10, 0
    s8i     a10, a2, UI_OFF_WAKING
    movi    a10, OTA_UI_PROMPT
    bne     a9, a10, .Lube_ota_np
    movi    a9, g_ui_ota_decision
    movi    a10, UI_EVT_ACT
    bne     a7, a10, .Lube_ota_rej
    beqz    a9, 3f
    movi    a10, OTA_DECISION_ACCEPT
    s8i     a10, a9, 0
3:  movi    a2, UI_ACTION_OTA_ACCEPT
    retw.n
.Lube_ota_rej:
    beqz    a9, 4f
    movi    a10, OTA_DECISION_REJECT
    s8i     a10, a9, 0
4:  movi    a10, 0
    s8i     a10, a8, 0
    movi    a2, UI_ACTION_OTA_REJECT
    retw.n
.Lube_ota_np:
    movi    a10, OTA_UI_ERROR
    bne     a9, a10, .Lube_none
    movi    a10, 0
    s8i     a10, a8, 0
    movi    a2, 1
    retw.n

.Lube_no_ota:
    l8ui    a8, a2, UI_OFF_WAKING
    beqz    a8, .Lube_apply
    movi    a9, 0
    s8i     a9, a2, UI_OFF_WAKING
    j       .Lube_none

.Lube_apply:
    l32i    a8, a2, UI_OFF_PAGE_IDX
    movi    a9, UI_EVT_NEXT
    beq     a7, a9, .Lube_next_pg
    movi    a9, UI_EVT_BACK
    beq     a7, a9, .Lube_prev_pg
    l32i    a9, a2, UI_OFF_ROLE
    slli    a9, a9, 4
    addi    a8, a8, 1
    or      a9, a9, a8
    s32i    a9, a2, UI_OFF_ACTION
    mov     a2, a7
    retw.n

.Lube_next_pg:
    addi    a8, a8, 1
    bltu    a8, a5, .Lube_pg_st
    movi    a8, 0
    j       .Lube_pg_st
.Lube_prev_pg:
    bnez    a8, .Lube_pg_dec
    addi    a8, a5, -1
    j       .Lube_pg_st
.Lube_pg_dec:
    addi    a8, a8, -1
.Lube_pg_st:
    s32i    a8, a2, UI_OFF_PAGE_IDX
    mov     a2, a7
    retw.n

.Lube_none:
    movi    a2, UI_EVT_NONE
    retw.n
    .size mc_ui_btn_event, .-mc_ui_btn_event

    .align 4
    .global mc_ui_on_button
    .type mc_ui_on_button, @function
    .global mc_ui_handle_intent
    .type mc_ui_handle_intent, @function
mc_ui_on_button:
mc_ui_handle_intent:
    entry   sp, 32
    beqz    a2, .Luob_zero
    beqz    a3, .Luob_zero

    movi    a8, g_ui_ota_state
    beqz    a8, .Luob_no_ota
    l8ui    a9, a8, 0
    beqz    a9, .Luob_no_ota

    s32i    a5, a2, UI_OFF_LAST_PRESS
    movi    a10, UI_SCREEN_TIMEOUT_MS
    add     a10, a5, a10
    s32i    a10, a2, UI_OFF_LIT_UNTIL
    movi    a10, 0
    s8i     a10, a2, UI_OFF_WAKING

    movi    a10, OTA_UI_PROMPT
    bne     a9, a10, .Luob_ota_np
    movi    a11, g_ui_ota_decision
    movi    a10, UI_EVT_ACT
    bne     a3, a10, .Luob_ota_rej
    beqz    a11, 1f
    movi    a10, OTA_DECISION_ACCEPT
    s8i     a10, a11, 0
1:  movi    a2, UI_ACTION_OTA_ACCEPT
    retw.n
.Luob_ota_rej:
    beqz    a11, 2f
    movi    a10, OTA_DECISION_REJECT
    s8i     a10, a11, 0
2:  movi    a10, 0
    s8i     a10, a8, 0
    movi    a2, UI_ACTION_OTA_REJECT
    retw.n
.Luob_ota_np:
    movi    a10, OTA_UI_ERROR
    bne     a9, a10, .Luob_zero
    movi    a10, 0
    s8i     a10, a8, 0
    j       .Luob_zero

.Luob_no_ota:
    movi    a6, UI_RPTR_PAGES
    movi    a7, MC_ADV_TYPE_CHAT
    bne     a4, a7, 3f
    movi    a6, UI_COMP_PAGES
3:  l32i    a8, a2, UI_OFF_MODE
    movi    a9, 2
    beq     a8, a9, .Luob_zero
    s32i    a5, a2, UI_OFF_LAST_PRESS
    beqz    a8, .Luob_auto
    l8ui    a9, a2, UI_OFF_MANOFF_B
    l32i    a10, a2, UI_OFF_LIT_UNTIL
    or      a11, a9, a10
    beqz    a11, .Luob_step
    movi    a11, 0
    s8i     a11, a2, UI_OFF_MANOFF_B
    movi    a11, UI_SCREEN_TIMEOUT_MS
    add     a11, a5, a11
    s32i    a11, a2, UI_OFF_LIT_UNTIL
    bnez    a9, .Luob_zero
    bgeu    a5, a10, .Luob_zero
    j       .Luob_step
.Luob_auto:
    l32i    a9, a2, UI_OFF_LIT_UNTIL
    movi    a10, UI_SCREEN_TIMEOUT_MS
    add     a10, a5, a10
    s32i    a10, a2, UI_OFF_LIT_UNTIL
    bgeu    a5, a9, .Luob_zero

.Luob_step:
    l32i    a8, a2, UI_OFF_PAGE_IDX
    movi    a9, UI_EVT_NEXT
    bne     a3, a9, 4f
    addi    a8, a8, 1
    bltu    a8, a6, 5f
    movi    a8, 0
5:  s32i    a8, a2, UI_OFF_PAGE_IDX
    j       .Luob_zero
4:  movi    a9, UI_EVT_BACK
    bne     a3, a9, 6f
    bnez    a8, 7f
    addi    a8, a6, -1
    j       8f
7:  addi    a8, a8, -1
8:  s32i    a8, a2, UI_OFF_PAGE_IDX
    j       .Luob_zero
6:  movi    a9, UI_EVT_ACT
    bne     a3, a9, .Luob_zero
    addi    a2, a8, 1
    retw.n
.Luob_zero:
    movi    a2, 0
    retw.n
    .size mc_ui_on_button, .-mc_ui_on_button
