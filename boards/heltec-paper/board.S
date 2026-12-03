/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Heltec Wireless Paper (8 MB Flash)
 * Pinout from C:\projects\meshcore_rust\firmware\models\heltec\paper:
 *   - SX1262 (SPI2): NSS=8, SCK=9, MOSI=10, MISO=11, RST=12, BUSY=13, DIO1=14
 *   - E-paper (SSD1682 250x122): MOSI=2, SCK=3, CS=4, DC=5, RST=6, BUSY=7
 *   - VEXT=45 (active LOW, powers radio & e-paper), TX LED=18, PRG BTN=0
 *   - Battery: ADC2 GPIO20, Divider Enable GPIO19 (active LOW)
 *   - Console: UART0 (0x60000000, CP2102 bridge), 8 MB Flash
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .section .rodata
    .align 4
.Lboard_name:
    .asciz "Heltec Paper"

    .align 4
    .global g_board_cfg
g_board_cfg:
    .byte BOARD_HELTEC_PAPER        /* +0  board_id = 9 */
    .byte 1                         /* +1  serial_type = UART0 (CP2102) */
    .byte 2                         /* +2  display_type = SSD1682 SPI e-paper */
    .byte 0x07                      /* +3  radio_flags: boost|tcxo|rx_patch (no FEM) */
    .byte 22                        /* +4  default_tx_dbm = 22 dBm */
    .byte 9                         /* +5  pin_spi_sck */
    .byte 10                        /* +6  pin_spi_mosi */
    .byte 11                        /* +7  pin_spi_miso */
    .byte 8                         /* +8  pin_radio_nss */
    .byte 12                        /* +9  pin_radio_rst */
    .byte 13                        /* +10 pin_radio_busy */
    .byte 14                        /* +11 pin_radio_dio1 */
    .byte 0xFF                      /* +12 pin_fem_ldo (none) */
    .byte 0xFF                      /* +13 pin_fem_csd (none) */
    .byte 0xFF                      /* +14 pin_fem_cps (none) */
    .byte 0xFF                      /* +15 pin_fem_ctx (none) */
    .byte 45                        /* +16 pin_vext (GPIO45, active LOW) */
    .byte 18                        /* +17 pin_led (GPIO18, active HIGH) */
    .byte 0                         /* +18 pin_btn (GPIO0, PRG button) */
    .byte 2                         /* +19 pin_disp_sda (EPD MOSI = GPIO2) */
    .byte 3                         /* +20 pin_disp_scl (EPD SCK  = GPIO3) */
    .byte 6                         /* +21 pin_disp_rst (EPD RST  = GPIO6) */
    .byte 4                         /* +22 pin_disp_cs  (EPD CS   = GPIO4) */
    .byte 5                         /* +23 pin_disp_dc  (EPD DC   = GPIO5) */
    .byte 7                         /* +24 pin_disp_busy (EPD BUSY = GPIO7) */
    .byte 20                        /* +25 pin_batt_adc (GPIO20 / ADC2) */
    .byte 19                        /* +26 pin_batt_ctrl (GPIO19) */
    .byte 0                         /* +27 batt_ctrl_pol (0 = active LOW) */
    .word .Lboard_name              /* +28 board_name_ptr */

    .text

    .align 4
    .global board_init
    .type board_init, @function
board_init:
    entry   sp, 32

    /* Enable VEXT rail (GPIO45 LOW — powers SX1262 and e-paper!) + 20ms settle */
    movi    a10, 45
    movi    a11, 0
    call8   hal_gpio_write
    movi    a10, 45
    call8   hal_gpio_set_output
    movi    a10, 20
    call8   hal_delay_ms

    /* TX LED (GPIO18 output LOW) and PRG button (GPIO0 input pullup) */
    movi    a10, 18
    movi    a11, 0
    call8   hal_gpio_write
    movi    a10, 18
    call8   hal_gpio_set_output
    movi    a10, 0
    movi    a11, 1
    call8   hal_gpio_set_input

    /* Initialize UART0 (CP2102), GPSPI2, and SSD1682 e-paper */
    call8   hal_serial_init
    call8   hal_spi_init
    call8   hal_display_init

    retw.n
    .size board_init, .-board_init
