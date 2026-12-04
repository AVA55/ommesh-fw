/* ============================================================================
 * 4. Role-Split Russian UI + OTA Modal State Machine & Multi-Surface Renderer
 *    (firmware/ui/src/{input.rs, nav.rs, layout/}, zero ROM mocks!)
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

/* Page IDs for modal overlays */

/* u32 mc_ui_btn_event(UiBtnState *b, u32 down, u32 now_ms) -> u32 intent
 * 0=NONE, 1=NEXT (short click), 2=BACK (double click <=280ms), 3=ACT (hold >=1000ms). */
    .global mc_ui_btn_event
    .type mc_ui_btn_event, %function
    .thumb_func
mc_ui_btn_event:
    cmp     r0, #0; beq .Lbtn_none
    ldrb    r3, [r0, #BTN_OFF_IS_DOWN]
    cmp     r1, #0
    beq     .Lbtn_up

    /* down == true */
    cmp     r3, #0
    bne     .Lbtn_held
    movs    r3, #1
    strb    r3, [r0, #BTN_OFF_IS_DOWN]
    str     r2, [r0, #BTN_OFF_DOWN_AT]
    b       .Lbtn_none

.Lbtn_held:
    ldrb    r3, [r0, #BTN_OFF_LONG_SENT]
    cmp     r3, #0
    bne     .Lbtn_none
    ldr     r3, [r0, #BTN_OFF_DOWN_AT]
    subs    r3, r2, r3
    movw    r12, #BTN_LONG_PRESS_MS
    cmp     r3, r12
    blo     .Lbtn_none
    movs    r3, #1
    strb    r3, [r0, #BTN_OFF_LONG_SENT]
    movs    r3, #0
    strb    r3, [r0, #BTN_OFF_CLICKS]
    movs    r0, #UI_INTENT_ACT
    bx      lr

.Lbtn_up:
    cmp     r3, #0
    beq     .Lbtn_idle
    movs    r3, #0
    strb    r3, [r0, #BTN_OFF_IS_DOWN]
    ldrb    r3, [r0, #BTN_OFF_LONG_SENT]
    cmp     r3, #0
    beq     1f
    movs    r3, #0
    strb    r3, [r0, #BTN_OFF_LONG_SENT]
    b       .Lbtn_none
1:
    ldrb    r3, [r0, #BTN_OFF_CLICKS]
    adds    r3, r3, #1
    str     r2, [r0, #BTN_OFF_LAST_UP]
    cmp     r3, #2
    blo     2f
    movs    r3, #0
    strb    r3, [r0, #BTN_OFF_CLICKS]
    movs    r0, #UI_INTENT_BACK
    bx      lr
2:
    strb    r3, [r0, #BTN_OFF_CLICKS]
    b       .Lbtn_none

.Lbtn_idle:
    ldrb    r3, [r0, #BTN_OFF_CLICKS]
    cmp     r3, #1
    bne     .Lbtn_none
    ldr     r3, [r0, #BTN_OFF_LAST_UP]
    subs    r3, r2, r3
    movw    r12, #BTN_MULTI_CLICK_MS
    cmp     r3, r12
    bls     .Lbtn_none
    movs    r3, #0
    strb    r3, [r0, #BTN_OFF_CLICKS]
    movs    r0, #UI_INTENT_NEXT
    bx      lr

.Lbtn_none:
    movs    r0, #UI_INTENT_NONE
    bx      lr
    .size mc_ui_btn_event, . - mc_ui_btn_event


/* u32 mc_ui_on_button(UiState *ui, u32 intent, u32 role, u32 now_ms) -> u32 action
 * u32 mc_ui_handle_intent(UiState *ui, u32 intent, u32 role, u32 now_ms) -> u32 action
 * Handles OTA confirmation modal (Hold=Accept -> g_ui_ota_decision=1, Click=Cancel -> 2),
 * OTA error dismissal, screen wake on AUTO mode, and role-split page navigation. */
    .global mc_ui_on_button
    .type mc_ui_on_button, %function
    .thumb_func
    .global mc_ui_handle_intent
    .type mc_ui_handle_intent, %function
    .thumb_func
mc_ui_on_button:
mc_ui_handle_intent:
    push    {r4-r6, lr}
    cmp     r0, #0; beq .Lhi_none
    cmp     r1, #UI_INTENT_NONE; beq .Lhi_none

    /* Check active OTA modal state first (auto-wakes even in OFF/dark AUTO!) */
    ldr     r6, =g_ui_ota_state
    cmp     r6, #0
    beq     .Lhi_no_ota
    ldrb    r4, [r6]
    cmp     r4, #OTA_UI_IDLE
    beq     .Lhi_no_ota

    /* Refresh press & lit_until timer while modal is visible */
    str     r3, [r0, #UI_OFF_LAST_PRESS]
    ldr     r5, [r0, #UI_OFF_TIMEOUT_MS]
    cmp     r5, #0
    it      eq
    movweq  r5, #UI_DEFAULT_TIMEOUT_MS
    adds    r5, r3, r5
    str     r5, [r0, #UI_OFF_LIT_UNTIL]
    movs    r5, #0
    strb    r5, [r0, #UI_OFF_WAKING]

    cmp     r4, #OTA_UI_PROMPT
    bne     .Lhi_ota_nonprompt

    /* OTA_UI_PROMPT: Hold (ACT=3) -> Accept (1); Click (NEXT/BACK) -> Reject (2) & dismiss */
    ldr     r5, =g_ui_ota_decision
    cmp     r1, #UI_INTENT_ACT
    bne     .Lhi_ota_reject
    cmp     r5, #0
    beq     1f
    movs    r4, #OTA_DECISION_ACCEPT
    strb    r4, [r5]
1:  movs    r0, #UI_ACTION_OTA_ACCEPT
    pop     {r4-r6, pc}

.Lhi_ota_reject:
    cmp     r5, #0
    beq     2f
    movs    r4, #OTA_DECISION_REJECT
    strb    r4, [r5]
2:  movs    r4, #OTA_UI_IDLE
    strb    r4, [r6]
    movs    r0, #UI_ACTION_OTA_REJECT
    pop     {r4-r6, pc}

.Lhi_ota_nonprompt:
    cmp     r4, #OTA_UI_ERROR
    bne     .Lhi_none               /* RECEIVING / VERIFYING / READY block page nav */
    movs    r4, #OTA_UI_IDLE
    strb    r4, [r6]                /* Click/hold dismisses OTA error overlay */
    b       .Lhi_none

.Lhi_no_ota:
    /* Determine page count by role */
    movs    r4, #UI_RPTR_PAGES
    cmp     r2, #MC_ADV_TYPE_CHAT
    it      eq
    moveq   r4, #UI_COMP_PAGES

    /* Check screen mode & wake if AUTO or timed MANUAL */
    ldrb    r5, [r0, #UI_OFF_MODE]
    cmp     r5, #UI_MODE_OFF; beq .Lhi_none
    str     r3, [r0, #UI_OFF_LAST_PRESS]
    cmp     r5, #UI_MODE_AUTO
    bne     .Lhi_chk_man
    ldr     r5, [r0, #UI_OFF_TIMEOUT_MS]
    cmp     r5, #0
    it      eq
    movweq  r5, #UI_DEFAULT_TIMEOUT_MS
    ldr     r12, [r0, #UI_OFF_LIT_UNTIL]
    adds    r5, r3, r5
    str     r5, [r0, #UI_OFF_LIT_UNTIL]
    ldrb    r5, [r0, #UI_OFF_WAKING]
    cmp     r5, #0
    beq     3f
    movs    r5, #0
    strb    r5, [r0, #UI_OFF_WAKING]
    b       .Lhi_none
3:  /* If screen was dark (now >= prev lit_until), this press only wakes it */
    cmp     r3, r12
    bhs     .Lhi_none
    b       .Lhi_step

.Lhi_chk_man:
    ldrb    r5, [r0, #UI_OFF_MANUAL_OFF]
    ldr     r12, [r0, #UI_OFF_LIT_UNTIL]
    orrs    r6, r5, r12
    beq     .Lhi_step
    movs    r6, #0
    strb    r6, [r0, #UI_OFF_MANUAL_OFF]
    ldr     r6, [r0, #UI_OFF_TIMEOUT_MS]
    cmp     r6, #0
    it      eq
    movweq  r6, #UI_DEFAULT_TIMEOUT_MS
    adds    r6, r3, r6
    str     r6, [r0, #UI_OFF_LIT_UNTIL]
    cmp     r5, #0
    bne     4f
    ldrb    r5, [r0, #UI_OFF_WAKING]
    cmp     r5, #0
    bne     4f
    cmp     r3, r12
    blo     .Lhi_step
4:  movs    r5, #0
    strb    r5, [r0, #UI_OFF_WAKING]
    b       .Lhi_none

.Lhi_step:
    ldrb    r5, [r0, #UI_OFF_PAGE_IDX]
    cmp     r1, #UI_INTENT_NEXT
    bne     1f
    adds    r5, r5, #1
    cmp     r5, r4
    it      hs
    movhs   r5, #0
    strb    r5, [r0, #UI_OFF_PAGE_IDX]
    b       .Lhi_none
1:
    cmp     r1, #UI_INTENT_BACK
    bne     2f
    cmp     r5, #0
    ite     eq
    subeq   r5, r4, #1
    subne   r5, r5, #1
    strb    r5, [r0, #UI_OFF_PAGE_IDX]
    b       .Lhi_none
2:
    cmp     r1, #UI_INTENT_ACT
    bne     .Lhi_none
    adds    r0, r5, #1              /* action = page_idx + 1 */
    pop     {r4-r6, pc}
.Lhi_none:
    movs    r0, #0
    pop     {r4-r6, pc}
    .size mc_ui_handle_intent, . - mc_ui_handle_intent
    .ltorg


/* ============================================================================
 * 5. Multi-Surface meshcore-rs Grade UI Engine (Pure ARM Thumb-2)
 *      mode 0: 128x64  SSD1306 Monochrome OLED (paged 8x128 B, 1=lit)
 *      mode 1: 160x80  ST7735  Colour IPS TFT  (Heltec T096, RGB565 BE16)
 *      mode 2: 240x135 ST7789  Colour IPS TFT  (Heltec T114, RGB565 BE16)
 *      mode 3: 200x200 SSD1681 Square E-Paper  (LilyGO T-Echo, 1=paper, 0=ink)
 *      mode 4: 250x122 SSD1680 Wide E-Paper    (MeshPocket / Paper, 1=paper, 0=ink)
 * ============================================================================ */

/* Canvas context offsets (32 bytes on stack) */

/* RGB565 Dark-Instrument Theme Palette (native u16; byte-swapped on write) */

    .bss
    .align 2
g_ui_last_st:   .word 0
g_ui_last_node: .word 0
g_ui_last_ms:   .word 0

    .text
