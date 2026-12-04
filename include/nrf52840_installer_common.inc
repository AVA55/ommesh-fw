/* ============================================================================
 * Shared Standalone nRF52840 OTA Installer Runtime (ARM Cortex-M4F, Thumb-2)
 * Included by boards/promicro/installer.S and boards/t-echo/installer.S.
 *
 * Provides:
 *   - Common nRF52840 POWER / WDT / NVMC / GPIO / SCB register constants
 *   - Cortex-M4F 16-entry vector table (_isr_vector)
 *   - Shared SHA-256 IV & K tables (from include/rodata/sha256_*.inc)
 *   - Fault_Handler, sys_reset, wdt_feed, nvmc_wait_ready, inst_sha256_compress
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb

    /* nRF52840 Peripheral Registers */
    .equ NRF_POWER_BASE,    0x40000000
    .equ POWER_GPREGRET,    0x51C
    .equ DFU_MAGIC_UF2,     0x57

    .equ NRF_WDT_BASE,      0x40010000
    .equ WDT_RUNSTATUS,     0x400
    .equ WDT_RREN,          0x508
    .equ WDT_RR0,           0x600
    .equ WDT_RELOAD_VAL,    0x6E524635

    .equ NRF_NVMC_BASE,     0x4001E000
    .equ NVMC_READY,        0x400
    .equ NVMC_CONFIG,       0x504
    .equ NVMC_ERASEPAGE,    0x508

    .equ NRF_P0_BASE,       0x50000000
    .equ GPIO_OUTSET,       0x508
    .equ GPIO_OUTCLR,       0x50C

    .equ SCB_VTOR,          0xE000ED08
    .equ SCB_AIRCR,         0xE000ED0C
    .equ AIRCR_SYSRESET,    0x05FA0004

    /* Common Flash & Trailer Constants */
    .equ APP_START,         0x00026000
    .equ PAGE_SIZE,         4096
    .equ TRAILER_LEN,       64
    .equ CHIP_NRF52840,     0x52840

/* ============================================================================
 * Minimal Cortex-M4F Vector Table (16 core exceptions)
 * ============================================================================ */
    .section .isr_vector, "a", %progbits
    .balign 4
    .global _isr_vector
_isr_vector:
    .word _estack                   /* 0: Initial SP */
    .word Reset_Handler             /* 1: Reset */
    .word Fault_Handler             /* 2: NMI */
    .word Fault_Handler             /* 3: HardFault -> DFU UF2 */
    .word Fault_Handler             /* 4: MemManage */
    .word Fault_Handler             /* 5: BusFault */
    .word Fault_Handler             /* 6: UsageFault */
    .word 0, 0, 0, 0                /* 7..10: Reserved */
    .word Fault_Handler             /* 11: SVCall */
    .word Fault_Handler             /* 12: DebugMon */
    .word 0                         /* 13: Reserved */
    .word Fault_Handler             /* 14: PendSV */
    .word Fault_Handler             /* 15: SysTick */

/* ============================================================================
 * Shared SHA-256 Read-Only Constants
 * ============================================================================ */
    .section .rodata, "a", %progbits
    .balign 4
.Lsha256_iv:
#include "rodata/sha256_iv.inc"
.Lsha256_k:
#include "rodata/sha256_k.inc"

/* ============================================================================
 * Shared Runtime Helpers (Fault, Reset, WDT, NVMC Ready, SHA-256 Compress)
 * ============================================================================ */
    .section .text, "ax", %progbits

/* Fault_Handler: drop into Adafruit UF2 bootloader (GPREGRET = 0x57) */
    .thumb_func
    .type Fault_Handler, %function
Fault_Handler:
    movs    r0, #DFU_MAGIC_UF2
    b       sys_reset
    .size Fault_Handler, . - Fault_Handler

/* void sys_reset(u8 gpregret) -> never returns */
    .thumb_func
    .type sys_reset, %function
sys_reset:
    ldr     r1, =NRF_POWER_BASE
    str     r0, [r1, #POWER_GPREGRET]
    dsb
    ldr     r1, =SCB_AIRCR
    ldr     r2, =AIRCR_SYSRESET
    str     r2, [r1]
    dsb
1:  wfe
    b       1b
    .size sys_reset, . - sys_reset

/* void wdt_feed(void): reload every enabled WDT channel if WDT is running */
    .thumb_func
    .type wdt_feed, %function
wdt_feed:
    ldr     r0, =NRF_WDT_BASE
    ldr     r1, [r0, #WDT_RUNSTATUS]
    tst     r1, #1
    beq     2f
    ldr     r1, [r0, #WDT_RREN]
    ldr     r2, =WDT_RELOAD_VAL
    adds    r0, r0, #WDT_RR0
    movs    r3, #8
1:
    lsrs    r1, r1, #1
    it      cs
    strcs   r2, [r0]
    adds    r0, r0, #4
    subs    r3, r3, #1
    bne     1b
2:
    bx      lr
    .size wdt_feed, . - wdt_feed

/* void nvmc_wait_ready(void) */
    .thumb_func
    .type nvmc_wait_ready, %function
nvmc_wait_ready:
    ldr     r12, =NRF_NVMC_BASE
1:
    ldr     r0, [r12, #NVMC_READY]
    tst     r0, #1
    beq     1b
    bx      lr
    .size nvmc_wait_ready, . - nvmc_wait_ready

/* void inst_sha256_compress(u32 *state, const u8 *block64) */
    .thumb_func
    .type inst_sha256_compress, %function
inst_sha256_compress:
    push    {r4-r11, lr}
    sub     sp, sp, #268            /* W[64] + ctx */
    str     r0, [sp, #256]

    mov     r2, sp
    movs    r3, #16
1:  ldrb    r4, [r1], #1
    ldrb    r5, [r1], #1
    ldrb    r6, [r1], #1
    ldrb    r7, [r1], #1
    lsls    r4, r4, #24
    orr     r4, r4, r5, lsl #16
    orr     r4, r4, r6, lsl #8
    orr     r4, r4, r7
    str     r4, [r2], #4
    subs    r3, r3, #1
    bne     1b

    movs    r3, #48
2:  ldr     r4, [r2, #-60]
    ror     r5, r4, #7
    eor     r5, r5, r4, ror #18
    eor     r5, r5, r4, lsr #3
    ldr     r6, [r2, #-8]
    ror     r7, r6, #17
    eor     r7, r7, r6, ror #19
    eor     r7, r7, r6, lsr #10
    ldr     r4, [r2, #-64]
    ldr     r6, [r2, #-28]
    add     r4, r4, r5
    add     r4, r4, r6
    add     r4, r4, r7
    str     r4, [r2], #4
    subs    r3, r3, #1
    bne     2b

    ldr     r0, [sp, #256]
    ldr     r4,  [r0, #0]
    ldr     r5,  [r0, #4]
    ldr     r6,  [r0, #8]
    ldr     r7,  [r0, #12]
    ldr     r8,  [r0, #16]
    ldr     r9,  [r0, #20]
    ldr     r10, [r0, #24]
    ldr     r11, [r0, #28]
    mov     r12, sp
    ldr     lr, =.Lsha256_k
3:
    ldr     r0, [r12], #4
    ldr     r1, [lr], #4
    add     r0, r0, r1
    add     r0, r0, r11
    ror     r1, r8, #6
    eor     r1, r1, r8, ror #11
    eor     r1, r1, r8, ror #25
    add     r0, r0, r1
    and     r1, r8, r9
    bic     r2, r10, r8
    eor     r1, r1, r2
    add     r0, r0, r1              /* T1 */

    ror     r1, r4, #2
    eor     r1, r1, r4, ror #13
    eor     r1, r1, r4, ror #22
    and     r2, r4, r5
    and     r3, r4, r6
    orr     r2, r2, r3
    and     r3, r5, r6
    orr     r2, r2, r3
    add     r1, r1, r2              /* T2 */

    mov     r11, r10
    mov     r10, r9
    mov     r9, r8
    add     r8, r7, r0
    mov     r7, r6
    mov     r6, r5
    mov     r5, r4
    add     r4, r0, r1

    add     r0, sp, #256
    cmp     r12, r0
    bne     3b

    ldr     r0, [sp, #256]
    ldr     r1, [r0, #0];  add r1, r1, r4;  str r1, [r0, #0]
    ldr     r1, [r0, #4];  add r1, r1, r5;  str r1, [r0, #4]
    ldr     r1, [r0, #8];  add r1, r1, r6;  str r1, [r0, #8]
    ldr     r1, [r0, #12]; add r1, r1, r7;  str r1, [r0, #12]
    ldr     r1, [r0, #16]; add r1, r1, r8;  str r1, [r0, #16]
    ldr     r1, [r0, #20]; add r1, r1, r9;  str r1, [r0, #20]
    ldr     r1, [r0, #24]; add r1, r1, r10; str r1, [r0, #24]
    ldr     r1, [r0, #28]; add r1, r1, r11; str r1, [r0, #28]
    add     sp, sp, #268
    pop     {r4-r11, pc}
    .size inst_sha256_compress, . - inst_sha256_compress
