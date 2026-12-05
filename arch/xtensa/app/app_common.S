/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Shared ESP32-S3 App Runtime
 * Shared NVM, OTA FlashOps/Vtable helpers, and Display Blit/Off helpers.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

.equ NVM_STAGE_SIZE,            8192
.equ OTA_WORK_BUF_SIZE,         196608

    .weak hal_display_blit_1bit

    .section .rodata
    .align 4
    .global g_app_flash_ops
g_app_flash_ops:
    .word app_nvm_read
    .word app_nvm_write
    .word app_nvm_erase
    .word g_nvm_stage

    .bss
    .align 4
    .global g_oled_fb
g_oled_fb:      .space 1024
    .global g_nvm_stage
g_nvm_stage:    .space NVM_STAGE_SIZE
    .global g_ota_work_buf
g_ota_work_buf: .space OTA_WORK_BUF_SIZE

    .text

    .align 4
    .type app_nvm_read, @function
    .global app_nvm_read
app_nvm_read:
    entry   sp, 16
    movi    a8, NVM_STAGE_SIZE
    add     a9, a3, a5
    bltu    a8, a9, .Lcnr_err
    add     a8, a2, a3
.Lcnr_cp:
    beqz    a5, .Lcnr_ok
    l8ui    a9, a8, 0
    s8i     a9, a4, 0
    addi    a8, a8, 1
    addi    a4, a4, 1
    addi    a5, a5, -1
    j       .Lcnr_cp
.Lcnr_ok:
    movi    a2, 1
    retw.n
.Lcnr_err:
    movi    a2, 0
    retw.n
    .size app_nvm_read, .-app_nvm_read

    .align 4
    .type app_nvm_write, @function
    .global app_nvm_write
app_nvm_write:
    entry   sp, 16
    movi    a8, NVM_STAGE_SIZE
    add     a9, a3, a5
    bltu    a8, a9, .Lcnw_err
    add     a8, a2, a3
.Lcnw_cp:
    beqz    a5, .Lcnw_ok
    l8ui    a9, a8, 0
    l8ui    a10, a4, 0
    and     a9, a9, a10
    s8i     a9, a8, 0
    addi    a8, a8, 1
    addi    a4, a4, 1
    addi    a5, a5, -1
    j       .Lcnw_cp
.Lcnw_ok:
    movi    a2, 1
    retw.n
.Lcnw_err:
    movi    a2, 0
    retw.n
    .size app_nvm_write, .-app_nvm_write

    .align 4
    .type app_nvm_erase, @function
    .global app_nvm_erase
app_nvm_erase:
    entry   sp, 16
    movi    a8, NVM_STAGE_SIZE
    add     a9, a3, a4
    bltu    a8, a9, .Lcne_err
    add     a8, a2, a3
    movi    a9, 0xFF
.Lcne_ff:
    beqz    a4, .Lcne_ok
    s8i     a9, a8, 0
    addi    a8, a8, 1
    addi    a4, a4, -1
    j       .Lcne_ff
.Lcne_ok:
    movi    a2, 1
    retw.n
.Lcne_err:
    movi    a2, 0
    retw.n
    .size app_nvm_erase, .-app_nvm_erase

    .align 4
    .type app_ota_cap, @function
    .global app_ota_cap
app_ota_cap:
    entry   sp, 16
    movi    a2, NVM_STAGE_SIZE
    retw.n
    .size app_ota_cap, .-app_ota_cap

    .align 4
    .type app_ota_erase, @function
    .global app_ota_erase
app_ota_erase:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4
    call8   app_nvm_erase
    mov     a2, a10
    retw.n
    .size app_ota_erase, .-app_ota_erase

    .align 4
    .type app_ota_write, @function
    .global app_ota_write
app_ota_write:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5
    call8   app_nvm_write
    mov     a2, a10
    retw.n
    .size app_ota_write, .-app_ota_write

    .align 4
    .type app_ota_read, @function
    .global app_ota_read
app_ota_read:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5
    call8   app_nvm_read
    mov     a2, a10
    retw.n
    .size app_ota_read, .-app_ota_read

    .align 4
    .type app_ota_read_run, @function
    .global app_ota_read_run
app_ota_read_run:
    entry   sp, 16
    movi    a8, 0x3C000020
    add     a8, a8, a3
.Lcor_cp:
    beqz    a5, .Lcor_ok
    l8ui    a9, a8, 0
    s8i     a9, a4, 0
    addi    a8, a8, 1
    addi    a4, a4, 1
    addi    a5, a5, -1
    j       .Lcor_cp
.Lcor_ok:
    movi    a2, 1
    retw.n
    .size app_ota_read_run, .-app_ota_read_run


    .align 4
    .type app_blit_ui, @function
    .global app_blit_ui
app_blit_ui:
    entry   sp, 32
    movi    a8, hal_display_blit_1bit
    beqz    a8, 1f
    movi    a10, g_oled_fb
    callx8  a8
1:  retw.n
    .size app_blit_ui, .-app_blit_ui

    .align 4
    .type app_off_ui, @function
    .global app_off_ui
app_off_ui:
    entry   sp, 32
    movi    a8, hal_display_off
    beqz    a8, 1f
    callx8  a8
1:  retw.n
    .size app_off_ui, .-app_off_ui

/* ============================================================================
 * i32 app_poll_button(void *ui=a2, u32 now_ms=a3) -> i32
 *   Reads active-LOW board PRG/BOOT button (g_board_cfg[+18]) -> mc_ui_btn_event.
 *   Returns: 0 = idle, -1 = button-down edge (wake screen), >0 = UI event.
 *   Register map: a2=ui, a3=now_ms, a6=was_down, a7=down.
 * ============================================================================ */
.equ BCFG_OFF_BTN,              18

    .align 4
    .type app_poll_button, @function
    .global app_poll_button
app_poll_button:
    entry   sp, 32
    movi    a4, g_board_cfg
    l8ui    a10, a4, BCFG_OFF_BTN
    movi    a8, 0xFF
    beq     a10, a8, .Lapb_none
    call8   hal_gpio_read
    movi    a7, 0
    bnez    a10, .Lapb_ev
    movi    a7, 1                   /* active-LOW: down = (gpio == 0) */
.Lapb_ev:
    l8ui    a6, a2, 4               /* was_down (UI_OFF_IS_DOWN) */
    mov     a10, a2
    mov     a11, a7
    mov     a12, a3
    call8   mc_ui_btn_event
    bnez    a10, .Lapb_ret          /* event > 0 */
    beqz    a7, .Lapb_none          /* not down */
    bnez    a6, .Lapb_none          /* already down */
    movi    a2, -1                  /* button-down edge -> wake redraw */
    retw.n
.Lapb_none:
    movi    a2, 0
    retw.n
.Lapb_ret:
    mov     a2, a10
    retw.n
    .size app_poll_button, .-app_poll_button
