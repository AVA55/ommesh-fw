/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Seeed XIAO ESP32-C6 + Core2021-HF Board
 * Pinout (matching C:\projects\meshcore_rust\firmware\models\xiao-c6\):
 *   SPI2 CLK = GPIO19, MISO = GPIO20, MOSI = GPIO18, CS = GPIO21
 *   LR2021 DIO11/IRQ = GPIO1, RST = GPIO2, BUSY = GPIO0
 *   LED = GPIO15 (active low), BOOT = GPIO9
 *   Console = USB Serial/JTAG (0x6000F000)
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

.section .rodata.xiao_c6_board, "a", @progbits
.globl board_name
board_name:
    .asciz "Xiao C6"

.globl board_pinout_info
.align 2
board_pinout_info:
    .word BOARD_XIAO_C6                 /* board_id = 6 */
    .byte 19, 20, 18, 21                /* CLK, MISO, MOSI, CS */
    .byte 1, 2, 0, 15                   /* DIO11, RST, BUSY, LED */

/* ----------------------------------------------------------------------------
 * void board_init()
 *   Initializes USB Serial/JTAG console and GPIO + GPSPI2 for LR2021 radio.
 * ---------------------------------------------------------------------------- */
.section .text.board_init, "ax", @progbits
.balign 4
.globl board_init
.type board_init, @function
board_init:
    addi    sp, sp, -16
    sw      ra, 12(sp)

    call    hal_serial_init
    call    hal_gpio_spi2_init

    /* Enable Seeed XIAO ESP32-C6 RF antenna switch: GPIO3=LOW (power), GPIO14=LOW (internal ceramic antenna) */
    li      t0, 0x60090000                  /* IO_MUX_BASE */
    li      t1, 0x00001000                  /* MCU_SEL = 1 (GPIO) */
    sw      t1, (0x04 + 3*4)(t0)            /* IO_MUX_GPIO3 */
    sw      t1, (0x04 + 14*4)(t0)           /* IO_MUX_GPIO14 */
    li      t0, 0x60091000                  /* GPIO_BASE */
    li      t1, 128                         /* SIG_GPIO_OUT */
    sw      t1, (0x554 + 3*4)(t0)           /* GPIO_FUNC3_OUT_SEL_CFG */
    sw      t1, (0x554 + 14*4)(t0)          /* GPIO_FUNC14_OUT_SEL_CFG */
    li      t1, ((1 << 3) | (1 << 14))
    sw      t1, 0x0C(t0)                    /* GPIO_OUT_W1TC: drive LOW */
    sw      t1, 0x24(t0)                    /* GPIO_ENABLE_W1TS: output enable */

    /* Ensure LED starts off (active-low -> high) */
    li      a0, 0
    call    hal_led_set

    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
.size board_init, .-board_init
