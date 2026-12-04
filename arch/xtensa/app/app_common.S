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
.equ OTA_WORK_BUF_SIZE,         262144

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
    entry   sp, 16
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
    entry   sp, 16
    movi    a8, hal_display_off
    beqz    a8, 1f
    callx8  a8
1:  retw.n
    .size app_off_ui, .-app_off_ui

    .align 4
    .type app_refresh_ui, @function
