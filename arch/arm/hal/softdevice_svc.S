/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Nordic SoftDevice S140 6.1.1 SVC Call Wrappers
 * Compatible with Adafruit nRF52840 UF2 bootloader memory map (0x00026000).
 * SVC numbers match Nordic S140 6.1.1 headers & promicro/src/sd.rs.
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .equ SD_INFO_BASE,          0x00003000
    .equ SD_INFO_MAGIC,         0x51B1E5DB
    .equ SD_APP_VECTORS,        0x00026000
    .equ SD_FWID_S140_6_1_1,    0x00B6
    .equ SCB_VTOR,              0xE000ED08

    /* S140 6.1.1 SVC numbers */
    .equ SVC_SD_ENABLE,         0x10
    .equ SVC_SD_DISABLE,        0x11
    .equ SVC_SD_VTOR_SET,       0x13
    .equ SVC_SD_FLASH_ERASE,    0x28
    .equ SVC_SD_FLASH_WRITE,    0x29
    .equ SVC_SD_RAND_GET,       0x31
    .equ SVC_SD_SYS_OFF,        0x33
    .equ SVC_SD_HFCLK_REQ,      0x42
    .equ SVC_SD_BLE_ENABLE,     0x60
    .equ SVC_SD_GAP_ADV_START,  0x73

    .bss
    .align 2
sd_enabled_flag:
    .word 0
sd_evt_pending:
    .word 0

    .text

/* u32 sd_present() -> 1 if S140 6.1.1 is resident in flash below 0x26000 */
    .global sd_present
    .type sd_present, %function
    .thumb_func
sd_present:
    ldr     r0, =SD_INFO_BASE
    ldr     r1, [r0, #4]
    ldr     r2, =SD_INFO_MAGIC
    cmp     r1, r2
    bne     1f
    ldr     r1, [r0, #8]
    ldr     r2, =SD_APP_VECTORS
    cmp     r1, r2
    bne     1f
    ldrh    r1, [r0, #12]
    movw    r2, #SD_FWID_S140_6_1_1
    cmp     r1, r2
    bne     1f
    movs    r0, #1
    bx      lr
1:
    movs    r0, #0
    bx      lr

/* u32 sd_is_enabled() -> 0 or 1 */
    .global sd_is_enabled
    .type sd_is_enabled, %function
    .thumb_func
sd_is_enabled:
    ldr     r0, =sd_enabled_flag
    ldr     r0, [r0]
    bx      lr

/* Direct S140 SVC wrappers (AAPCS r0..r3 -> r0) */
    .global sd_softdevice_enable
    .type sd_softdevice_enable, %function
    .thumb_func
sd_softdevice_enable:
    svc     #SVC_SD_ENABLE
    bx      lr

    .global sd_softdevice_disable
    .type sd_softdevice_disable, %function
    .thumb_func
sd_softdevice_disable:
    svc     #SVC_SD_DISABLE
    bx      lr

    .global sd_softdevice_vector_table_base_set
    .type sd_softdevice_vector_table_base_set, %function
    .thumb_func
sd_softdevice_vector_table_base_set:
    svc     #SVC_SD_VTOR_SET
    bx      lr

    .global sd_flash_page_erase
    .type sd_flash_page_erase, %function
    .thumb_func
sd_flash_page_erase:
    svc     #SVC_SD_FLASH_ERASE
    bx      lr

    .global sd_flash_write
    .type sd_flash_write, %function
    .thumb_func
sd_flash_write:
    svc     #SVC_SD_FLASH_WRITE
    bx      lr

    .global sd_rand_application_vector_get
    .type sd_rand_application_vector_get, %function
    .thumb_func
sd_rand_application_vector_get:
    svc     #SVC_SD_RAND_GET
    bx      lr

    .global sd_power_system_off
    .type sd_power_system_off, %function
    .thumb_func
sd_power_system_off:
    svc     #SVC_SD_SYS_OFF
    bx      lr

    .global sd_clock_hfclk_request
    .type sd_clock_hfclk_request, %function
    .thumb_func
sd_clock_hfclk_request:
    svc     #SVC_SD_HFCLK_REQ
    bx      lr

    .global sd_ble_enable
    .type sd_ble_enable, %function
    .thumb_func
sd_ble_enable:
    svc     #SVC_SD_BLE_ENABLE
    bx      lr

    .global sd_ble_gap_adv_start
    .type sd_ble_gap_adv_start, %function
    .thumb_func
sd_ble_gap_adv_start:
    svc     #SVC_SD_GAP_ADV_START
    bx      lr

/* Default fault handler for SoftDevice assertions -> safe reboot */
    .type _sd_fault_handler, %function
    .thumb_func
_sd_fault_handler:
    b       hal_reboot

/* SWI2_EGU2_IRQHandler: latches SoftDevice BLE/SoC event wakeup */
    .global SWI2_EGU2_IRQHandler
    .type SWI2_EGU2_IRQHandler, %function
    .thumb_func
SWI2_EGU2_IRQHandler:
    ldr     r0, =sd_evt_pending
    movs    r1, #1
    str     r1, [r0]
    sev
    bx      lr

/* u32 sd_ble_init_hook()
 * Safe BLE/SoftDevice enable hook for companion firmware on S140-equipped boards.
 * Returns 0 on success or if SoftDevice is absent/skipped (e.g. T-Echo).
 */
    .global sd_ble_init_hook
    .type sd_ble_init_hook, %function
    .thumb_func
sd_ble_init_hook:
    push    {r4, lr}
    sub     sp, sp, #8
    /* T-Echo uses RAM at 0x20000008 (no SoftDevice RAM reservation) */
    ldr     r0, =board_config
    ldrb    r0, [r0, #0]
    cmp     r0, #BOARD_TECHO
    beq     .Lsd_skip

    bl      sd_present
    cmp     r0, #0
    beq     .Lsd_skip

    /* Forward interrupts through MBR -> S140 -> 0x26000 */
    ldr     r0, =SCB_VTOR
    movs    r1, #0
    str     r1, [r0]
    dsb
    isb
    ldr     r0, =SD_APP_VECTORS
    bl      sd_softdevice_vector_table_base_set

    /* RC LFCLK config [0, 16, 2, 1] */
    movs    r0, #0;  strb r0, [sp, #0]
    movs    r0, #16; strb r0, [sp, #1]
    movs    r0, #2;  strb r0, [sp, #2]
    movs    r0, #1;  strb r0, [sp, #3]
    mov     r0, sp
    ldr     r1, =_sd_fault_handler
    bl      sd_softdevice_enable
    cmp     r0, #0
    bne     .Lsd_restore_vtor

    ldr     r1, =sd_enabled_flag
    movs    r2, #1
    str     r2, [r1]

    /* Enable BLE stack with RAM base 0x20004000 */
    ldr     r0, =0x20004000
    str     r0, [sp, #4]
    add     r0, sp, #4
    bl      sd_ble_enable
    b       .Lsd_done

.Lsd_restore_vtor:
    ldr     r1, =SCB_VTOR
    ldr     r2, =SD_APP_VECTORS
    str     r2, [r1]
    dsb
    isb
.Lsd_skip:
    movs    r0, #0
.Lsd_done:
    add     sp, sp, #8
    pop     {r4, pc}
    .size sd_ble_init_hook, . - sd_ble_init_hook
