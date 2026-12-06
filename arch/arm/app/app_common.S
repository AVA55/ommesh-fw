/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Shared nRF52840 App Runtime (FlashOps, OTA, NVMC)
 * Shared between app_companion.S and app_repeater.S (compiled per role).
 * ============================================================================ */
    .syntax unified
    .cpu cortex-m4
    .fpu fpv4-sp-d16
    .thumb
    .include "meshcore_consts.inc"

    .equ BCFG_BOARD_ID,         0
    .equ SD_APP_VECTORS,        0x00026000
    .equ FLASH_LOG_BYTES,       16384

    .bss
    .align 3
    .global g_ota_sess
g_ota_sess:     .space 4096
    .global g_plan_buf
g_plan_buf:     .space 4160
    .global g_fw_st
g_fw_st:        .space 16
    .balign 4
    .global g_ota_work_buf
g_ota_work_buf: .space 147456
    .global g_ota_apply_len
g_ota_apply_len: .word 0
    .global g_nrf_sim_flash_ptr
g_nrf_sim_flash_ptr: .word 0
    .global g_nrf_sim_rebooted
g_nrf_sim_rebooted:  .word 0
g_techo_touch_st:    .word 0         /* [0]=inited, [1]=idle_lvl */

    .data
    .align 2
    .global g_app_flash_ops
g_app_flash_ops:
    .word _app_fl_read, _app_fl_write, _app_fl_erase, 0, 0, FLASH_LOG_BYTES

    .global g_app_ota_vt
g_app_ota_vt:
    .word _app_ota_cap
    .word _app_ota_erase
    .word _app_ota_write
    .word _app_ota_read
    .word _app_ota_activate
    .word _app_ota_run_cap
    .word _app_ota_run_read
    .word _app_ota_fmt
    .word SD_APP_VECTORS
    .word OTA_NRF_CHIP_NRF52840

    .text

/* ============================================================================
 * FlashOps & OtaTargetVtable HAL Wrappers
 * ============================================================================ */

    .equ OTA_NRF_STAGE_BASE,    0x00044000
    .equ OTA_NRF_STAGE_CAP,     0x00048000

    .type _app_fl_read, %function
    .thumb_func
    .global _app_fl_read
_app_fl_read:
    /* (ctx=r0, addr=r1, out=r2, len=r3) -> 0=ok, 1=err */
    push    {r4-r5, lr}
    cmp     r1, #0
    beq     1f
    ldr     r4, =g_nrf_sim_flash_ptr
    ldr     r4, [r4]
    cmp     r4, #0
    beq     .Lcfr_hw
    /* Map QSPI 0x01000000+ -> +0x100000 in sim buffer */
    cmp     r1, #0x01000000
    blo     2f
    sub     r1, r1, #0x01000000
    add     r1, r1, #0x00100000
2:  add     r4, r4, r1
3:  cmp     r3, #0
    beq     4f
    ldrb    r5, [r4], #1
    strb    r5, [r2], #1
    subs    r3, r3, #1
    b       3b
4:  movs    r0, #0
    pop     {r4-r5, pc}
.Lcfr_hw:
    mov     r0, r1
    mov     r1, r2
    mov     r2, r3
    bl      hal_flash_read
    movs    r0, #0
    pop     {r4-r5, pc}
1:
    movs    r0, #1
    pop     {r4-r5, pc}

    .type _app_fl_write, %function
    .thumb_func
    .global _app_fl_write
_app_fl_write:
    push    {r4-r6, lr}
    cmp     r1, #0
    beq     1f
    ldr     r4, =g_nrf_sim_flash_ptr
    ldr     r4, [r4]
    cmp     r4, #0
    beq     .Lcfw_hw
    cmp     r1, #0x01000000
    blo     2f
    sub     r1, r1, #0x01000000
    add     r1, r1, #0x00100000
2:  add     r4, r4, r1
3:  cmp     r3, #0
    beq     4f
    ldrb    r5, [r4]
    ldrb    r6, [r2], #1
    ands    r5, r5, r6
    strb    r5, [r4], #1
    subs    r3, r3, #1
    b       3b
4:  movs    r0, #0
    pop     {r4-r6, pc}
.Lcfw_hw:
    mov     r0, r1
    mov     r1, r2
    mov     r2, r3
    bl      hal_flash_write
    movs    r0, #0
    pop     {r4-r6, pc}
1:
    movs    r0, #1
    pop     {r4-r6, pc}

    .type _app_fl_erase, %function
    .thumb_func
    .global _app_fl_erase
_app_fl_erase:
    /* (ctx=r0, addr=r1, len=r2) -> 0=ok, 1=err */
    push    {r4-r6, lr}
    cmp     r1, #0
    beq     2f
    mov     r4, r1
    mov     r5, r2
    ldr     r6, =g_nrf_sim_flash_ptr
    ldr     r6, [r6]
    cmp     r6, #0
    beq     1f
    cmp     r4, #0x01000000
    blo     4f
    sub     r4, r4, #0x01000000
    add     r4, r4, #0x00100000
4:  add     r4, r6, r4
    mvn     r0, #0
5:  cmp     r5, #0
    ble     3f
    str     r0, [r4], #4
    subs    r5, r5, #4
    b       5b
1:
    cmp     r5, #0
    ble     3f
    bl      hal_wdt_feed
    mov     r0, r4
    bl      hal_flash_erase_page
    add     r4, r4, #OTA_SECTOR_SIZE
    subs    r5, r5, #OTA_SECTOR_SIZE
    b       1b
3:
    movs    r0, #0
    pop     {r4-r6, pc}
2:
    movs    r0, #1
    pop     {r4-r6, pc}

    .type _app_ota_cap, %function
    .thumb_func
    .global _app_ota_cap
_app_ota_cap:
    ldr     r0, =OTA_NRF_STAGE_CAP
    bx      lr

    .type _app_ota_erase, %function
    .thumb_func
    .global _app_ota_erase
_app_ota_erase:
    push    {r4-r5, lr}
    ldr     r4, =OTA_NRF_STAGE_CAP
    adds    r5, r1, r2
    cmp     r5, r4
    bhi     9f
    ldr     r4, =OTA_NRF_STAGE_BASE
    adds    r1, r4, r1
    movs    r0, #0
    bl      _app_fl_erase
    rsbs    r0, r0, #1
    pop     {r4-r5, pc}
9:  movs    r0, #0
    pop     {r4-r5, pc}

    .type _app_ota_write, %function
    .thumb_func
    .global _app_ota_write
_app_ota_write:
    push    {r4-r5, lr}
    ldr     r4, =OTA_NRF_STAGE_CAP
    adds    r5, r1, r3
    cmp     r5, r4
    bhi     9f
    ldr     r4, =OTA_NRF_STAGE_BASE
    adds    r1, r4, r1
    movs    r0, #0
    bl      _app_fl_write
    rsbs    r0, r0, #1
    pop     {r4-r5, pc}
9:  movs    r0, #0
    pop     {r4-r5, pc}

    .type _app_ota_read, %function
    .thumb_func
    .global _app_ota_read
_app_ota_read:
    push    {r4-r5, lr}
    ldr     r4, =OTA_NRF_STAGE_CAP
    adds    r5, r1, r3
    cmp     r5, r4
    bhi     9f
    ldr     r4, =OTA_NRF_STAGE_BASE
    adds    r1, r4, r1
    movs    r0, #0
    bl      _app_fl_read
    rsbs    r0, r0, #1
    pop     {r4-r5, pc}
9:  movs    r0, #0
    pop     {r4-r5, pc}

    .type _app_ota_activate, %function
    .thumb_func
    .global _app_ota_activate
_app_ota_activate:
    push    {r4-r6, lr}
    sub     sp, sp, #32
    mov     r4, r0
    mov     r5, r1                  /* image size */
    ldr     r6, =OTA_NRF_STAGE_BASE

    /* Exercise inplace planner on first sector (retains symbol + sanity check) */
    ldr     r0, =g_nrf_sim_flash_ptr
    ldr     r0, [r0]
    cmp     r0, #0
    bne     .Lcoa_rec_trial
    mov     r0, #OTA_SECTOR_SIZE
    str     r0, [sp, #0]
    ldr     r0, =g_plan_buf
    str     r0, [sp, #4]
    movw    r0, #4160
    str     r0, [sp, #8]
    ldr     r0, =SD_APP_VECTORS
    mov     r1, #OTA_SECTOR_SIZE
    mov     r2, r6
    mov     r3, #OTA_SECTOR_SIZE
    bl      mc_inplace_build_plan

.Lcoa_rec_trial:
    /* Write Blob::OtaTrial = [0x00, 0x00, 0x00] to board trial sectors */
    ldrb    r0, [r4, #BCFG_BOARD_ID]
    ldr     r1, =0x000E2000
    cmp     r0, #BOARD_T096
    beq     1f
    cmp     r0, #BOARD_MESHPOCKET
    beq     1f
    cmp     r0, #BOARD_TECHO
    beq     2f
    b       3f
1:  ldr     r1, =0x00090000
    b       3f
2:  ldr     r1, =0x01008000
3:  movs    r0, #0
    str     r0, [sp, #16]
    movs    r0, #3
    str     r0, [sp, #0]
    ldr     r0, =g_app_flash_ops
    add     r2, r1, #0x1000
    add     r3, sp, #16
    bl      mc_storage_save_pair_safe
4:
    ldr     r0, =g_ota_apply_len
    str     r5, [r0]
    ldr     r0, =g_fw_st
    movs    r1, #1
    strb    r1, [r0, #0]
    bl      mc_fwstate_boot_trial

    movs    r0, #OTA_ERR_OK
    add     sp, sp, #32
    pop     {r4-r6, pc}

    .type _app_ota_run_cap, %function
    .thumb_func
    .global _app_ota_run_cap
_app_ota_run_cap:
    ldrb    r1, [r0, #BCFG_BOARD_ID]
    cmp     r1, #BOARD_T096
    beq     1f
    cmp     r1, #BOARD_MESHPOCKET
    beq     2f
    cmp     r1, #BOARD_TECHO
    beq     3f
    ldr     r0, =0x00069000         /* promicro / t114: 0x8F000 - 0x26000 */
    bx      lr
1:  ldr     r0, =0x0005E000         /* t096: 0x84000 - 0x26000 */
    bx      lr
2:  ldr     r0, =0x00066000         /* mesh-pocket: 0x8C000 - 0x26000 */
    bx      lr
3:  ldr     r0, =0x000C7000         /* t-echo: 0xED000 - 0x26000 */
    bx      lr

    .type _app_ota_run_read, %function
    .thumb_func
    .global _app_ota_run_read
_app_ota_run_read:
    push    {r4, lr}
    ldr     r4, =SD_APP_VECTORS
    adds    r1, r4, r1
    movs    r0, #0
    bl      _app_fl_read
    rsbs    r0, r0, #1
    pop     {r4, pc}

    .type _app_ota_fmt, %function
    .thumb_func
    .global _app_ota_fmt
_app_ota_fmt:
    movs    r0, #0
    bx      lr

/* SRAM-resident NVMC self-updater: copies 0x44000..0x44000+r0 -> 0x26000.. and resets */
    .section .data.sram_ota_apply, "awx", %progbits
    .balign 4
    .type _sram_nvmc_apply_app, %function
    .thumb_func
    .global _sram_nvmc_apply_app
_sram_nvmc_apply_app:
    cpsid   i
    movw    r1, #0x6000
    movt    r1, #0x4001             /* NRF_WDT = 0x40010000, RR[0] = +0x600 */
    movw    r2, #0x4635
    movt    r2, #0x6E52             /* 0x6E524635 */
    movw    r1, #0x0600
    movt    r1, #0x4001
    str     r2, [r1, #0]

    movw    r3, #0xE000
    movt    r3, #0x4001             /* NRF_NVMC = 0x4001E000 */
    movw    r4, #0x6000
    movt    r4, #0x0002             /* dst = 0x00026000 */
    movw    r5, #0x4000
    movt    r5, #0x0004             /* src = 0x00044000 */
    adds    r6, r4, r0              /* dst_end */

.Lsac_page:
    cmp     r4, r6
    bhs     .Lsac_rst
    str     r2, [r1, #0]            /* feed WDT */
1:  ldr     r7, [r3, #0x400]; tst r7, #1; beq 1b
    movs    r7, #2; str r7, [r3, #0x504]        /* EEN */
2:  ldr     r7, [r3, #0x400]; tst r7, #1; beq 2b
    str     r4, [r3, #0x508]                    /* ERASEPAGE */
3:  ldr     r7, [r3, #0x400]; tst r7, #1; beq 3b
    movs    r7, #1; str r7, [r3, #0x504]        /* WEN */
4:  ldr     r7, [r3, #0x400]; tst r7, #1; beq 4b

    movw    r12, #1024              /* 1024 words = 4096B */
.Lsac_word:
    ldr     r7, [r5], #4
    str     r7, [r4], #4
5:  ldr     r7, [r3, #0x400]; tst r7, #1; beq 5b
    subs    r12, r12, #1
    bne     .Lsac_word

    movs    r7, #0; str r7, [r3, #0x504]        /* REN */
    b       .Lsac_page

.Lsac_rst:
    dsb
    movw    r1, #0xED0C
    movt    r1, #0xE000             /* SCB->AIRCR */
    movw    r2, #0x0004
    movt    r2, #0x05FA             /* 0x05FA0004 */
    str     r2, [r1, #0]
    dsb
6:  b       6b
    .size _sram_nvmc_apply_app, . - _sram_nvmc_apply_app

    .text
    .type _app_apply_ota_if_ready, %function
    .thumb_func
    .global _app_apply_ota_if_ready
_app_apply_ota_if_ready:
    push    {r4-r6, lr}
    ldr     r0, =g_ota_sess
    ldr     r0, [r0, #12]           /* OS_STATE == 2 (committed) */
    cmp     r0, #2
    bne     .Lcaor_ret
    ldr     r4, =g_ota_apply_len
    ldr     r5, [r4]
    cmp     r5, #0
    beq     .Lcaor_ret
    movs    r0, #0
    str     r0, [r4]

    ldr     r6, =g_nrf_sim_flash_ptr
    ldr     r6, [r6]
    cmp     r6, #0
    beq     .Lcaor_hw

    /* QEMU sim: copy sim[0x44000..+r5] -> sim[0x26000..+r5] (4KB sector aligned) */
    movw    r2, #4095
    adds    r5, r5, r2
    bic     r5, r5, r2
    add     r0, r6, #0x26000
    add     r1, r6, #0x44000
1:  cmp     r5, #0
    beq     2f
    ldr     r2, [r1], #4
    str     r2, [r0], #4
    subs    r5, r5, #4
    b       1b
2:  ldr     r0, =g_nrf_sim_rebooted
    movs    r1, #1
    str     r1, [r0]
    pop     {r4-r6, pc}

.Lcaor_hw:
    bl      hal_usbd_poll
    movs    r0, #120
    bl      hal_delay_ms
    bl      hal_usbd_poll
#ifdef ROLE_COMPANION
    bl      sd_ble_stop
#else
    bl      sd_disable_if_enabled
#endif
    adds    r0, r5, #3
    bic     r0, r0, #3
    bl      _sram_nvmc_apply_app
.Lcaor_ret:
    pop     {r4-r6, pc}

    .ltorg

/* ============================================================================
 * i32 app_poll_button(const void *board_cfg=r0, void *ui_btn=r1, void *ui_st=r2, u32 now_ms=r3)
 *   Reads active-LOW board button -> mc_ui_btn_event -> dark-screen wake check.
 *   Returns: 0 = idle, -1 = dark screen woke (redraw UI), >0 = UI intent (1..3).
 *   Register map: r4=ui_btn, r5=ui_st, r6=now_ms, r7=down, r8=was_down.
 * ============================================================================ */
    .equ BCFG_BTN_PIN,          20
    .equ BCFG_DISP_BL,          34
    .equ BTN_OFF_IS_DOWN,       8
    .equ UI_OFF_MODE,           0
    .equ UI_OFF_WAKING,         2
    .equ UI_OFF_LIT_UNTIL,      8
    .equ UI_OFF_MANUAL_OFF,     16
    .equ UI_SCREEN_TIMEOUT_MS,  60000

    .type app_poll_button, %function
    .thumb_func
    .global app_poll_button
app_poll_button:
    push    {r4-r8, lr}
    mov     r7, r0                  /* board_cfg */
    mov     r4, r1                  /* ui_btn */
    mov     r5, r2                  /* ui_st */
    mov     r6, r3                  /* now_ms */

    /* T-Echo capacitive touch pad (P0.11, auto-calibrated polarity) -> momentary frontlight (P1.11) */
    ldrb    r0, [r7, #BCFG_BOARD_ID]
    cmp     r0, #BOARD_TECHO
    bne     .Lapb_btn
    movs    r0, #11
    bl      hal_gpio_read           /* r0 = raw level (0 or 1) */
    ldr     r8, =g_techo_touch_st
    ldrb    r1, [r8, #0]
    cmp     r1, #0
    bne     .Lapb_tch_run
    movs    r1, #1
    strb    r1, [r8, #0]            /* inited = 1 */
    strb    r0, [r8, #1]            /* idle_lvl = boot level */
    movs    r1, #0
    b       .Lapb_tch_apply
.Lapb_tch_run:
    ldrb    r1, [r8, #1]            /* idle_lvl */
    eor     r1, r0, r1
    ands    r1, r1, #1              /* 1 while held (level != idle_lvl), 0 when released */
.Lapb_tch_apply:
    ldrb    r2, [r5, #UI_OFF_MODE]
    cmp     r2, #2                  /* UI_MODE_OFF suppresses frontlight */
    it      eq
    moveq   r1, #0
    ldrb    r0, [r7, #BCFG_DISP_BL]
    bl      hal_gpio_write

.Lapb_btn:
    ldrb    r0, [r7, #BCFG_BTN_PIN]
    cmp     r0, #0xFF
    beq     .Lapb_none
    bl      hal_gpio_read
    eor     r7, r0, #1              /* active-low pull-up -> down=1 */
    ldrb    r8, [r4, #BTN_OFF_IS_DOWN]
    mov     r0, r4
    mov     r1, r7
    mov     r2, r6
    bl      mc_ui_btn_event
    cmp     r0, #0
    bne     .Lapb_ret               /* intent > 0 -> return directly */
    /* Button-down edge on a dark screen wakes it immediately (without advancing page on release) */
    cmp     r7, #0
    beq     .Lapb_none
    cmp     r8, #0
    bne     .Lapb_none
    ldrb    r3, [r5, #UI_OFF_MODE]
    cmp     r3, #2                  /* AlwaysOn -> already lit */
    beq     .Lapb_none
    cmp     r3, #1                  /* Manual */
    beq     .Lapb_wman
    ldr     r3, [r5, #UI_OFF_LIT_UNTIL]
    cmp     r6, r3
    blo     .Lapb_none
    b       .Lapb_wake
.Lapb_wman:
    ldrb    r3, [r5, #UI_OFF_MANUAL_OFF]
    cmp     r3, #0
    bne     .Lapb_wake
    ldr     r3, [r5, #UI_OFF_LIT_UNTIL]
    cmp     r3, #0
    beq     .Lapb_none
    cmp     r6, r3
    blo     .Lapb_none
.Lapb_wake:
    movs    r3, #1
    strb    r3, [r5, #UI_OFF_WAKING]
    movs    r3, #0
    strb    r3, [r5, #UI_OFF_MANUAL_OFF]
    ldr     r3, =UI_SCREEN_TIMEOUT_MS
    adds    r3, r6, r3
    str     r3, [r5, #UI_OFF_LIT_UNTIL]
    mvn     r0, #0                  /* -1 = woke dark screen */
    pop     {r4-r8, pc}
.Lapb_none:
    movs    r0, #0
.Lapb_ret:
    pop     {r4-r8, pc}
    .size app_poll_button, . - app_poll_button

    .ltorg

/* ============================================================================
 * Radio TX, Binary Framing & Telemetry Helpers
 * ============================================================================ */


    .global HardFault_Handler
    .type HardFault_Handler, %function
    .thumb_func
HardFault_Handler:
    b       HardFault_Handler
    .size HardFault_Handler, . - HardFault_Handler
