/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Shared App Runtime (FlashOps, OTA Vtable)
 * Shared between app_companion.S and app_repeater.S.
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

.equ OTA_WORK_BUF_SIZE,         229376
.equ NVM_ARENA_SIZE,            16384   /* 4 x 4KB sectors */
.equ OTA_SLOT_SIZE,             16384   /* 4 x 4KB sectors */

.section .rodata.app_common, "a", @progbits
.align 2
.globl g_app_ota_vt
g_app_ota_vt:
    .word app_vt_cap
    .word app_vt_erase
    .word app_vt_write
    .word app_vt_read
    .word app_vt_activate
    .word app_vt_runcap
    .word app_vt_readrun
    .word 0                             /* format = 0 (ESP32) */
    .word OTA_ESP_CHIP_ESP32C6          /* chip_id = 0x000D */
    .word 0x42000000                    /* load_addr */

.globl g_app_flash_ops
g_app_flash_ops:
    .word app_fops_read
    .word app_fops_write
    .word app_fops_erase
    .word g_app_nvm_flash

.section .bss.app_common, "aw", @nobits
.align 4
.globl g_app_nvm_flash
g_app_nvm_flash:    .space NVM_ARENA_SIZE
.globl g_app_ota_slot
g_app_ota_slot:     .space OTA_SLOT_SIZE
.globl g_ota_work_buf
g_ota_work_buf:     .space OTA_WORK_BUF_SIZE

.section .text.app_common, "ax", @progbits
.balign 4
.balign 4

.globl app_strcpy
app_strcpy:
    addi    a2, a2, -1
.Lcsc_loop:
    beqz    a2, .Lcsc_term
    lbu     t0, 0(a1)
    beqz    t0, .Lcsc_term
    sb      t0, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       .Lcsc_loop
.Lcsc_term:
    sb      zero, 0(a0)
    ret

.globl app_memcpy
app_memcpy:
    beqz    a2, .Lcmc_done
.Lcmc_lp:
    lbu     t0, 0(a1)
    sb      t0, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    bnez    a2, .Lcmc_lp
.Lcmc_done:
    ret

/* FlashOps (0=ok, nonzero=err) over NVM_ARENA_SIZE */
.globl app_fops_read
app_fops_read:
    mv      t3, a0
    mv      t4, a1
    mv      t5, a2
    mv      t6, a3
    li      a3, NVM_ARENA_SIZE
    bgtu    t4, a3, .Lcfop_err
    sub     t0, a3, t4
    bgtu    t6, t0, .Lcfop_err
    mv      a0, t5
    add     a1, t3, t4
    mv      a2, t6
    addi    sp, sp, -16
    sw      ra, 12(sp)
    call    app_memcpy
    lw      ra, 12(sp)
    addi    sp, sp, 16
    li      a0, 0
    ret

.globl app_fops_write
app_fops_write:
    mv      t3, a0
    mv      t4, a1
    mv      t5, a2
    mv      t6, a3
    li      a3, NVM_ARENA_SIZE
    bgtu    t4, a3, .Lcfop_err
    sub     t0, a3, t4
    bgtu    t6, t0, .Lcfop_err
    add     a0, t3, t4
    mv      a1, t5
    mv      a2, t6
    addi    sp, sp, -16
    sw      ra, 12(sp)
    call    app_memcpy
    lw      ra, 12(sp)
    addi    sp, sp, 16
    li      a0, 0
    ret

.globl app_fops_erase
app_fops_erase:
    li      t0, 4096
    li      t1, NVM_ARENA_SIZE
    bgtu    a1, t1, .Lcfop_err
    sub     t2, t1, a1
    bgtu    t0, t2, .Lcfop_err
    add     a0, a0, a1
    li      t3, 0xFF
.Lcfe_lp:
    sb      t3, 0(a0)
    addi    a0, a0, 1
    addi    t0, t0, -1
    bnez    t0, .Lcfe_lp
    li      a0, 0
    ret
.Lcfop_err:
    li      a0, 1
    ret

/* OtaTargetVtable (1=ok, 0=err) over OTA_SLOT_SIZE */
.globl app_vt_cap
app_vt_cap:
.globl app_vt_runcap
app_vt_runcap:
    li      a0, OTA_SLOT_SIZE
    ret
.globl app_vt_activate
app_vt_activate:
    li      a0, 1
    ret
.globl app_vt_erase
app_vt_erase:
    li      t0, OTA_SLOT_SIZE
    bgtu    a1, t0, .Lcvt_fail
    sub     t1, t0, a1
    bgtu    a2, t1, .Lcvt_fail
    add     t2, a0, a1
    li      t3, 0xFF
.Lcvte_lp:
    beqz    a2, .Lcvt_ok
    sb      t3, 0(t2)
    addi    t2, t2, 1
    addi    a2, a2, -1
    j       .Lcvte_lp
.globl app_vt_write
app_vt_write:
    li      t0, OTA_SLOT_SIZE
    bgtu    a1, t0, .Lcvt_fail
    sub     t1, t0, a1
    bgtu    a3, t1, .Lcvt_fail
    addi    sp, sp, -16
    sw      ra, 12(sp)
    add     a0, a0, a1
    mv      a1, a2
    mv      a2, a3
    call    app_memcpy
    lw      ra, 12(sp)
    addi    sp, sp, 16
    li      a0, 1
    ret
.globl app_vt_read
app_vt_read:
.globl app_vt_readrun
app_vt_readrun:
    li      t0, OTA_SLOT_SIZE
    bgtu    a1, t0, .Lcvt_fail
    sub     t1, t0, a1
    bgtu    a3, t1, .Lcvt_fail
    addi    sp, sp, -16
    sw      ra, 12(sp)
    add     a1, a0, a1
    mv      a0, a2
    mv      a2, a3
    call    app_memcpy
    lw      ra, 12(sp)
    addi    sp, sp, 16
.Lcvt_ok:
    li      a0, 1
    ret
.Lcvt_fail:
    li      a0, 0
    ret

/* ============================================================================
 * u32 app_poll_button(void *ui_state=a0, u32 now_ms=a1) -> u32 ui_event
 *   Polls active-LOW GPIO9 BOOT button on XIAO ESP32-C6 (skipped in QEMU sim)
 *   and feeds mc_ui_btn_event(ui_state, down, now_ms).
 * ============================================================================ */
.equ GPIO_BASE,                 0x60091000
.equ GPIO_IN,                   0x3C
.equ PIN_BOOT,                  9

.globl app_poll_button
.type app_poll_button, @function
app_poll_button:
    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lapb_sim_none

    li      t0, GPIO_BASE
    lw      t1, GPIO_IN(t0)
    srli    t1, t1, PIN_BOOT
    andi    t1, t1, 1
    mv      a2, a1                  /* now_ms */
    xori    a1, t1, 1               /* active-low -> down=1 */
    addi    sp, sp, -16
    sw      ra, 12(sp)
    call    mc_ui_btn_event
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
.Lapb_sim_none:
    li      a0, 0
    ret
.size app_poll_button, .-app_poll_button
