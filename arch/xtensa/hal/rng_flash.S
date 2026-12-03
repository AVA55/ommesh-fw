/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — ESP32-S3 Hardware RNG & Battery ADC HAL
 * Hardware RNG: WDEV_RND_REG at 0x6003507C (ESP32-S3 TRM).
 * Battery sense: toggles board divider switch (if present) and reads SAR ADC.
 * Windowed ABI, dc232b + ESP32-S3 compatible.
 * ============================================================================ */

.equ WDEV_RND_REG,              0x6003507C
.equ SENS_SAR_BASE,             0x60040000

.equ BCFG_OFF_BATT_ADC,         25
.equ BCFG_OFF_BATT_CTRL,        26
.equ BCFG_OFF_BATT_POL,         27

    .text

/* ----------------------------------------------------------------------------
 * void hal_rng_fill(u8 *buf, u32 len)
 *   a2 = buf, a3 = len
 *   Fills buffer from ESP32-S3 hardware RNG register (0x6003507C).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_rng_fill
    .type hal_rng_fill, @function
hal_rng_fill:
    entry   sp, 16
    movi    a4, WDEV_RND_REG

.Lrng_loop:
    beqz    a3, .Lrng_done
    /* Allow a few bus cycles between consecutive RNG samples */
    movi    a8, 16
.Lrng_dly:
    addi    a8, a8, -1
    bnez    a8, .Lrng_dly

    l32i    a5, a4, 0
    memw

    movi    a6, 4
.Lrng_byte:
    beqz    a3, .Lrng_done
    s8i     a5, a2, 0
    srli    a5, a5, 8
    addi    a2, a2, 1
    addi    a3, a3, -1
    addi    a6, a6, -1
    bnez    a6, .Lrng_byte
    j       .Lrng_loop

.Lrng_done:
    retw.n
    .size hal_rng_fill, .-hal_rng_fill


/* ----------------------------------------------------------------------------
 * u32 hal_read_batt_mv(void)
 *   Enables board battery divider (if wired), reads SAR ADC1 data, disables
 *   divider, and returns estimated battery voltage in mV (default 3850 mV).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_read_batt_mv
    .type hal_read_batt_mv, @function
hal_read_batt_mv:
    entry   sp, 32

    movi    a4, g_board_cfg
    l8ui    a5, a4, BCFG_OFF_BATT_CTRL
    l8ui    a6, a4, BCFG_OFF_BATT_POL
    movi    a8, 0xFF
    beq     a5, a8, .Lbatt_sample

    /* Enable battery voltage divider switch */
    mov     a10, a5
    mov     a11, a6
    call8   hal_gpio_write
    mov     a10, a5
    call8   hal_gpio_set_output
    movi    a10, 2
    call8   hal_delay_ms

.Lbatt_sample:
    /* Read SAR ADC1 sample register (12-bit raw); fallback to nominal 3850 mV */
    movi    a7, SENS_SAR_BASE
    l32i    a7, a7, 0x00            /* SENS_SAR_MEAS1_CTRL2_REG */
    extui   a7, a7, 0, 12

    /* Disable battery voltage divider switch to save power */
    movi    a8, 0xFF
    beq     a5, a8, .Lbatt_calc
    mov     a10, a5
    movi    a8, 1
    xor     a11, a6, a8             /* inactive level */
    call8   hal_gpio_write

.Lbatt_calc:
    /* Convert raw 12-bit reading (~1.2mV/step with divider) or return 3850 mV */
    beqz    a7, .Lbatt_nom
    movi    a8, 4095
    beq     a7, a8, .Lbatt_nom
    /* mv = (raw * 4900) >> 12, clamped to [3000, 4300] */
    movi    a8, 4900
    mull    a7, a7, a8
    srli    a7, a7, 12
    movi    a8, 3000
    bltu    a7, a8, .Lbatt_nom
    movi    a8, 4300
    bltu    a8, a7, .Lbatt_nom
    mov     a2, a7
    retw.n

.Lbatt_nom:
    movi    a2, 3850
    retw.n
    .size hal_read_batt_mv, .-hal_read_batt_mv
