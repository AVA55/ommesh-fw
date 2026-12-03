/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — ESP32-C6 Hardware RNG & Battery Stub
 * Peripheral (verified against esp32c6 PAC):
 *   LP_PERI = 0x600B2800
 *     +0x00 CLK_EN   (bit24 = RNG_CK_EN)
 *     +0x08 RNG_DATA (32-bit hardware RNG output)
 * Exports:
 *   hal_rng_fill(u8 *buf, u32 len)
 *   hal_read_batt_mv() -> u32
 * ============================================================================ */

.equ LP_PERI_BASE,              0x600B2800
.equ LP_PERI_CLK_EN,            0x00
.equ LP_PERI_RNG_DATA,          0x08
.equ LP_PERI_RNG_CK_EN_BIT,     (1 << 24)

/* ----------------------------------------------------------------------------
 * void hal_rng_fill(u8 *buf, u32 len)
 *   a0 = buf, a1 = len
 *   Enables RNG clock and fills `buf` with bytes from ESP32-C6 hardware RNG.
 * ---------------------------------------------------------------------------- */
.section .text.hal_rng_fill, "ax", @progbits
.balign 4
.globl hal_rng_fill
.type hal_rng_fill, @function
hal_rng_fill:
    beqz    a0, .Lrng_ret
    beqz    a1, .Lrng_ret

    li      t0, LP_PERI_BASE
    lw      t1, LP_PERI_CLK_EN(t0)
    li      t2, LP_PERI_RNG_CK_EN_BIT
    or      t1, t1, t2
    sw      t1, LP_PERI_CLK_EN(t0)

.Lrng_word_loop:
    beqz    a1, .Lrng_ret
    /* Short APB wait between entropy reads (~32 cycles) */
    li      t3, 32
.Lrng_spin:
    addi    t3, t3, -1
    bnez    t3, .Lrng_spin

    lw      t4, LP_PERI_RNG_DATA(t0)
    li      t5, 4
.Lrng_byte_loop:
    beqz    a1, .Lrng_ret
    sb      t4, 0(a0)
    srli    t4, t4, 8
    addi    a0, a0, 1
    addi    a1, a1, -1
    addi    t5, t5, -1
    bnez    t5, .Lrng_byte_loop
    j       .Lrng_word_loop

.Lrng_ret:
    ret
.size hal_rng_fill, .-hal_rng_fill

/* ----------------------------------------------------------------------------
 * u32 hal_read_batt_mv()
 *   Seeed XIAO ESP32-C6 has no battery voltage divider wired; returns 0.
 * ---------------------------------------------------------------------------- */
.section .text.hal_read_batt_mv, "ax", @progbits
.balign 4
.globl hal_read_batt_mv
.type hal_read_batt_mv, @function
hal_read_batt_mv:
    li      a0, 0
    ret
.size hal_read_batt_mv, .-hal_read_batt_mv
