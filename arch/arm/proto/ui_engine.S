/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Multi-Surface Russian UI Engine (Top-Level Driver)
 * Includes modular UI sub-files from arch/arm/proto/ui/.
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .fpu fpv4-sp-d16
    .thumb

    .include "meshcore_consts.inc"

#include "ui_consts.inc"

/* Struct offsets: UiBtnState (16B) */
.equ BTN_OFF_DOWN_AT,           0       /* u32 */
.equ BTN_OFF_LAST_UP,           4       /* u32 */
.equ BTN_OFF_IS_DOWN,           8       /* u8 */
.equ BTN_OFF_LONG_SENT,         9       /* u8 */
.equ BTN_OFF_CLICKS,            10      /* u8 */
.equ BTN_MULTI_CLICK_MS,        280
.equ BTN_LONG_PRESS_MS,         1000

.equ UI_INTENT_NONE,            0
.equ UI_INTENT_NEXT,            1
.equ UI_INTENT_BACK,            2
.equ UI_INTENT_ACT,             3

/* Struct offsets: UiState (24B) */
.equ UI_OFF_MODE,               0       /* u8: 0=AUTO, 1=MANUAL, 2=OFF */
.equ UI_OFF_PAGE_IDX,           1       /* u8 */
.equ UI_OFF_WAKING,             2       /* u8 */
.equ UI_OFF_UNREAD,             3       /* u8 */
.equ UI_OFF_TIMEOUT_MS,         4       /* u32 (0 => 60000) */
.equ UI_OFF_LIT_UNTIL,          8       /* u32 */
.equ UI_OFF_LAST_PRESS,         12      /* u32 */
.equ UI_OFF_MANUAL_OFF,         16      /* u8: 0=lit, 1=off in MANUAL mode */
.equ UI_OFF_ALERT_CODE,         17      /* u8 */
.equ UI_OFF_ALERT_UNTIL,        20      /* u32 */

.equ UI_MODE_AUTO,              0
.equ UI_MODE_MANUAL,            1
.equ UI_MODE_OFF,               2
.equ UI_DEFAULT_TIMEOUT_MS,     60000


    .text

    .section .text._u64_div, "ax", %progbits
    .weak _u64_div
/* (r0=n_lo, r1=n_hi) / (r2=d_lo, r3=d_hi) -> (r0=q_lo, r1=q_hi). If d==0, returns 0. */
    .type _u64_div, %function
    .thumb_func
_u64_div:
    push    {r4-r9, lr}
    orrs    r4, r2, r3
    beq     .Lu64d_zero
    movs    r4, #0                  /* rem_lo */
    movs    r5, #0                  /* rem_hi */
    movs    r6, #0                  /* q_lo */
    movs    r7, #0                  /* q_hi */
    movs    r8, #64
.Lu64d_loop:
    /* Shift (rem, n) left by 1 bit */
    lsls    r5, r5, #1
    orr     r5, r5, r4, lsr #31
    lsls    r4, r4, #1
    orr     r4, r4, r1, lsr #31
    lsls    r1, r1, #1
    orr     r1, r1, r0, lsr #31
    lsls    r0, r0, #1
    /* Shift q left by 1 bit */
    lsls    r7, r7, #1
    orr     r7, r7, r6, lsr #31
    lsls    r6, r6, #1
    /* Compare rem >= d */
    cmp     r5, r3
    blo     .Lu64d_next
    bhi     .Lu64d_sub
    cmp     r4, r2
    blo     .Lu64d_next
.Lu64d_sub:
    subs    r4, r4, r2
    sbc     r5, r5, r3
    orr     r6, r6, #1
.Lu64d_next:
    subs    r8, r8, #1
    bne     .Lu64d_loop
    mov     r0, r6
    mov     r1, r7
    pop     {r4-r9, pc}
.Lu64d_zero:
    movs    r0, #0
    movs    r1, #0
    pop     {r4-r9, pc}

    .text

#include "ui/ui_state.inc"
#include "ui/ui_canvas.inc"
#include "ui/ui_format.inc"
#include "ui/ui_render.inc"
