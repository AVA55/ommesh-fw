/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Heltec WiFi LoRa 32 V4 (V4.2 / V4.3)
 * Pinout from C:\projects\meshcore_rust\firmware\models\heltec\{shared,v4}:
 *   - SX1262 (SPI2): NSS=8, SCK=9, MOSI=10, MISO=11, RST=12, BUSY=13, DIO1=14
 *   - FEM (GC1109 / KCT8103L): LDO=7, CSD=2, GC1109_CPS=46, KCT8103L_CTX=5
 *   - VEXT=36 (active LOW), TX LED=35, PRG BTN=0
 *   - OLED SSD1306 (I2C0): SDA=17, SCL=18, RST=21
 *   - Battery: ADC1 GPIO1, Divider Enable GPIO37 (active HIGH)
 *   - Console: Native USB-Serial/JTAG (0x60038000), 16 MB Flash
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .section .rodata
    .align 4
.Lboard_name:
    .asciz "Heltec V4"

    .align 4
    .global g_board_cfg
g_board_cfg:
    .byte BOARD_HELTEC_V4           /* +0  board_id = 7 */
    .byte 0                         /* +1  serial_type = USB_SERIAL_JTAG */
    .byte 1                         /* +2  display_type = SSD1306 I2C OLED */
    .byte 0x0F                      /* +3  radio_flags: boost|tcxo|rx_patch|fem */
    .byte 10                        /* +4  default_tx_dbm (10dBm + ~12dB FEM PA) */
    .byte 9                         /* +5  pin_spi_sck */
    .byte 10                        /* +6  pin_spi_mosi */
    .byte 11                        /* +7  pin_spi_miso */
    .byte 8                         /* +8  pin_radio_nss */
    .byte 12                        /* +9  pin_radio_rst */
    .byte 13                        /* +10 pin_radio_busy */
    .byte 14                        /* +11 pin_radio_dio1 */
    .byte 7                         /* +12 pin_fem_ldo (GPIO7) */
    .byte 2                         /* +13 pin_fem_csd (GPIO2, pull probes type) */
    .byte 46                        /* +14 pin_fem_cps (GPIO46, GC1109 PA mode) */
    .byte 5                         /* +15 pin_fem_ctx (GPIO5, KCT8103L CTX) */
    .byte 36                        /* +16 pin_vext (GPIO36, active LOW) */
    .byte 35                        /* +17 pin_led (GPIO35, active HIGH) */
    .byte 0                         /* +18 pin_btn (GPIO0, PRG button) */
    .byte 17                        /* +19 pin_disp_sda (I2C0 SDA = GPIO17) */
    .byte 18                        /* +20 pin_disp_scl (I2C0 SCL = GPIO18) */
    .byte 21                        /* +21 pin_disp_rst (OLED RST = GPIO21) */
    .byte 0xFF                      /* +22 pin_disp_cs (unused for I2C) */
    .byte 0xFF                      /* +23 pin_disp_dc (unused for I2C) */
    .byte 0xFF                      /* +24 pin_disp_busy (unused for I2C) */
    .byte 1                         /* +25 pin_batt_adc (GPIO1 / ADC1) */
    .byte 37                        /* +26 pin_batt_ctrl (GPIO37) */
    .byte 1                         /* +27 batt_ctrl_pol (1 = active HIGH) */
    .word .Lboard_name              /* +28 board_name_ptr */

    .text

    .align 4
    .global board_init
    .type board_init, @function
board_init:
    entry   sp, 32

    /* Enable VEXT rail (GPIO36 LOW) + 20ms power stabilization */
    movi    a10, 36
    movi    a11, 0
    call8   hal_gpio_write
    movi    a10, 36
    call8   hal_gpio_set_output
    movi    a10, 20
    call8   hal_delay_ms

    /* TX LED (GPIO35 output LOW) and PRG button (GPIO0 input pullup) */
    movi    a10, 35
    movi    a11, 0
    call8   hal_gpio_write
    movi    a10, 35
    call8   hal_gpio_set_output
    movi    a10, 0
    movi    a11, 1
    call8   hal_gpio_set_input

    /* Initialize USB-Serial/JTAG, GPSPI2, FEM (GC1109/KCT8103L), and SSD1306 OLED */
    call8   hal_serial_init
    call8   hal_spi_init
    call8   hal_radio_fem_init
    call8   hal_display_init

    retw.n
    .size board_init, .-board_init
