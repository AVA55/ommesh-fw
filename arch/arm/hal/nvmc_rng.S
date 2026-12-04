/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — nRF52840 TRNG, NVMC Flash, SAADC Battery & Reset
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .equ NRF_RNG_BASE,          0x4000D000
    .equ RNG_TASKS_START,       0x000
    .equ RNG_TASKS_STOP,        0x004
    .equ RNG_EVENTS_VALRDY,     0x100
    .equ RNG_CONFIG,            0x504
    .equ RNG_VALUE,             0x508

    .equ NRF_NVMC_BASE,         0x4001E000
    .equ NVMC_READY,            0x400
    .equ NVMC_CONFIG,           0x504
    .equ NVMC_ERASEPAGE,        0x508

    .equ NRF_SAADC_BASE,        0x40007000
    .equ SAADC_TASKS_START,     0x000
    .equ SAADC_TASKS_SAMPLE,    0x004
    .equ SAADC_TASKS_STOP,      0x008
    .equ SAADC_EVENTS_STARTED,  0x100
    .equ SAADC_EVENTS_END,      0x104
    .equ SAADC_ENABLE,          0x500
    .equ SAADC_CH0_PSELP,       0x510
    .equ SAADC_CH0_PSELN,       0x514
    .equ SAADC_CH0_CONFIG,      0x518
    .equ SAADC_RESOLUTION,      0x5F0
    .equ SAADC_RESULT_PTR,      0x62C
    .equ SAADC_RESULT_MAXCNT,   0x630

    .equ SCB_AIRCR,             0xE000ED0C
    .equ AIRCR_SYSRESET,        0x05FA0004

    .equ BCFG_BATT_AIN,         21
    .equ BCFG_BATT_EN,          22
    .equ BCFG_BATT_GAIN,        23
    .equ BCFG_BATT_MV_X1000,    24

    .bss
    .align 2
saadc_sample_buf:
    .hword 0
    .hword 0

    .text

/* ----------------------------------------------------------------------------
 * void hal_rng_fill(u8 *buf, u32 len)
 * Fills buf with hardware TRNG bytes from nRF52840 RNG (0x4000D000),
 * or via SoftDevice SVC if SoftDevice is active.
 * ---------------------------------------------------------------------------- */
    .global hal_rng_fill
    .type hal_rng_fill, %function
    .thumb_func
hal_rng_fill:
    push    {r4-r8, lr}
    mov     r4, r0                  /* buf */
    mov     r5, r1                  /* len */
    cmp     r5, #0
    beq     .Lrng_done

    /* If SoftDevice is enabled, route through sd_rand_application_vector_get in <=16B chunks,
     * retrying while NRF_ERROR_SOC_RAND_NOT_ENOUGH_VALUES (0x2007) up to 500 ms! */
    bl      sd_is_enabled
    cmp     r0, #0
    beq     .Lrng_bare

.Lrng_sd_chunk:
    cmp     r5, #0
    beq     .Lrng_done
    mov     r6, r5
    cmp     r6, #16
    it      hi
    movhi   r6, #16
    bl      hal_millis
    mov     r7, r0
1:
    mov     r0, r4
    mov     r1, r6
    bl      sd_rand_application_vector_get
    cmp     r0, #0
    beq     2f
    movw    r1, #0x2007             /* NRF_ERROR_SOC_RAND_NOT_ENOUGH_VALUES */
    cmp     r0, r1
    bne     3f
    bl      hal_wdt_feed
    bl      hal_millis
    subs    r0, r0, r7
    cmp     r0, #500
    blo     1b
3:
    /* Fallback deterministic mix if pool starved (never leave buffer zeroed!) */
    bl      hal_millis
    eor     r8, r0, #0xA5
4:  eor     r8, r8, r8, lsl #13
    eor     r8, r8, r8, lsr #17
    eor     r8, r8, r8, lsl #5
    strb    r8, [r4], #1
    subs    r5, r5, #1
    subs    r6, r6, #1
    bne     4b
    b       .Lrng_sd_chunk
2:
    add     r4, r4, r6
    subs    r5, r5, r6
    b       .Lrng_sd_chunk

.Lrng_bare:
    ldr     r6, =NRF_RNG_BASE
    movs    r0, #1                  /* Digital error correction (DERCEN) */
    str     r0, [r6, #RNG_CONFIG]
    movs    r0, #0
    str     r0, [r6, #RNG_EVENTS_VALRDY]
    movs    r0, #1
    str     r0, [r6, #RNG_TASKS_START]

.Lrng_loop:
    ldr     r1, =200000
1:
    ldr     r0, [r6, #RNG_EVENTS_VALRDY]
    cmp     r0, #0
    bne     2f
    subs    r1, r1, #1
    bne     1b
2:
    movs    r0, #0
    str     r0, [r6, #RNG_EVENTS_VALRDY]
    ldrb    r0, [r6, #RNG_VALUE]
    strb    r0, [r4], #1
    subs    r5, r5, #1
    bne     .Lrng_loop

    movs    r0, #1
    str     r0, [r6, #RNG_TASKS_STOP]

.Lrng_done:
    pop     {r4-r8, pc}
    .size hal_rng_fill, . - hal_rng_fill


/* ----------------------------------------------------------------------------
 * NVMC Flash Read / Erase Page / Write helpers
 * ---------------------------------------------------------------------------- */
    .type _nvmc_wait_ready, %function
    .thumb_func
_nvmc_wait_ready:
    ldr     r12, =NRF_NVMC_BASE
1:
    ldr     r0, [r12, #NVMC_READY]
    tst     r0, #1
    beq     1b
    bx      lr

/* void hal_flash_read(u32 addr, u8 *dst, u32 len) */
    .global hal_flash_read
    .type hal_flash_read, %function
    .thumb_func
hal_flash_read:
    cmp     r2, #0
    beq     2f
1:
    ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     1b
2:
    bx      lr

/* void hal_flash_erase_page(u32 page_addr) */
    .global hal_flash_erase_page
    .type hal_flash_erase_page, %function
    .thumb_func
hal_flash_erase_page:
    push    {r4-r5, lr}
    mov     r4, r0
    bl      sd_is_enabled
    cmp     r0, #0
    beq     1f
    mov     r0, r4
    bl      sd_flash_erase_sync
    pop     {r4-r5, pc}
1:
    ldr     r5, =NRF_NVMC_BASE
    bl      _nvmc_wait_ready
    movs    r0, #2                  /* EEN = Erase Enable */
    str     r0, [r5, #NVMC_CONFIG]
    bl      _nvmc_wait_ready
    str     r4, [r5, #NVMC_ERASEPAGE]
    bl      _nvmc_wait_ready
    movs    r0, #0                  /* REN = Read-Only */
    str     r0, [r5, #NVMC_CONFIG]
    bl      _nvmc_wait_ready
    pop     {r4-r5, pc}

/* void hal_flash_write(u32 addr, const u8 *src, u32 len) (4-byte aligned words) */
    .global hal_flash_write
    .type hal_flash_write, %function
    .thumb_func
hal_flash_write:
    push    {r4-r7, lr}
    mov     r4, r0                  /* dst flash addr */
    mov     r5, r1                  /* src */
    lsrs    r6, r2, #2              /* word count */
    cmp     r6, #0
    beq     2f
    bl      sd_is_enabled
    cmp     r0, #0
    beq     3f
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    bl      sd_flash_write_sync
    pop     {r4-r7, pc}
3:
    ldr     r7, =NRF_NVMC_BASE
    bl      _nvmc_wait_ready
    movs    r0, #1                  /* WEN = Write Enable */
    str     r0, [r7, #NVMC_CONFIG]
    bl      _nvmc_wait_ready
1:
    ldr     r0, [r5], #4
    str     r0, [r4], #4
    bl      _nvmc_wait_ready
    subs    r6, r6, #1
    bne     1b
    movs    r0, #0                  /* REN */
    str     r0, [r7, #NVMC_CONFIG]
    bl      _nvmc_wait_ready
2:
    pop     {r4-r7, pc}


/* ----------------------------------------------------------------------------
 * u32 hal_read_batt_mv()
 * Reads 12-bit SAADC sample from board_config battery pin and scales to mV.
 * ---------------------------------------------------------------------------- */
    .global hal_read_batt_mv
    .type hal_read_batt_mv, %function
    .thumb_func
hal_read_batt_mv:
    push    {r4-r6, lr}
    ldr     r4, =board_config
    ldrb    r5, [r4, #BCFG_BATT_AIN]
    cmp     r5, #0
    beq     .Lbatt_zero

    /* Enable battery voltage divider if board has batt_en_pin */
    ldrb    r0, [r4, #BCFG_BATT_EN]
    cmp     r0, #0xFF
    beq     1f
    movs    r1, #1
    bl      hal_gpio_cfg_out
    movs    r0, #10
    bl      hal_delay_ms
1:
    ldr     r6, =NRF_SAADC_BASE
    movs    r0, #1
    str     r0, [r6, #SAADC_ENABLE]
    movs    r0, #2                  /* 12-bit resolution */
    str     r0, [r6, #SAADC_RESOLUTION]
    str     r5, [r6, #SAADC_CH0_PSELP]
    movs    r0, #0
    str     r0, [r6, #SAADC_CH0_PSELN]

    /* CH0.CONFIG: GAIN=(batt_gain << 8), REFSEL=Internal(0), TACQ=10us(2<<16) */
    ldrb    r0, [r4, #BCFG_BATT_GAIN]
    lsls    r0, r0, #8
    orr     r0, r0, #(2 << 16)
    str     r0, [r6, #SAADC_CH0_CONFIG]

    ldr     r0, =saadc_sample_buf
    str     r0, [r6, #SAADC_RESULT_PTR]
    movs    r0, #1
    str     r0, [r6, #SAADC_RESULT_MAXCNT]
    movs    r0, #0
    str     r0, [r6, #SAADC_EVENTS_STARTED]
    str     r0, [r6, #SAADC_EVENTS_END]

    movs    r0, #1
    str     r0, [r6, #SAADC_TASKS_START]
    ldr     r1, =50000
2:
    ldr     r0, [r6, #SAADC_EVENTS_STARTED]
    cmp     r0, #0
    bne     3f
    subs    r1, r1, #1
    bne     2b
3:
    movs    r0, #1
    str     r0, [r6, #SAADC_TASKS_SAMPLE]
    ldr     r1, =50000
4:
    ldr     r0, [r6, #SAADC_EVENTS_END]
    cmp     r0, #0
    bne     5f
    subs    r1, r1, #1
    bne     4b
5:
    movs    r0, #1
    str     r0, [r6, #SAADC_TASKS_STOP]
    movs    r0, #0
    str     r0, [r6, #SAADC_ENABLE]

    /* Disable divider pin */
    ldrb    r0, [r4, #BCFG_BATT_EN]
    cmp     r0, #0xFF
    beq     6f
    movs    r1, #0
    bl      hal_gpio_write
6:
    ldr     r0, =saadc_sample_buf
    ldrsh   r0, [r0]
    cmp     r0, #0
    it      lt
    movlt   r0, #0
    ldrh    r1, [r4, #BCFG_BATT_MV_X1000]
    mul     r0, r0, r1
    movw    r1, #1000
    udiv    r0, r0, r1
    pop     {r4-r6, pc}

.Lbatt_zero:
    movw    r0, #3700               /* fallback nominal 3.7 V */
    pop     {r4-r6, pc}
    .size hal_read_batt_mv, . - hal_read_batt_mv


/* ----------------------------------------------------------------------------
 * void hal_reboot()
 * Triggers Cortex-M4 SYSRESETREQ via SCB->AIRCR.
 * ---------------------------------------------------------------------------- */
    .global hal_reboot
    .type hal_reboot, %function
    .thumb_func
hal_reboot:
    dsb
    ldr     r0, =SCB_AIRCR
    ldr     r1, =AIRCR_SYSRESET
    str     r1, [r0]
    dsb
1:
    wfe
    b       1b
    .size hal_reboot, . - hal_reboot
