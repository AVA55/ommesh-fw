/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — LilyGo LoRa32 T3-S3 (4 MB Flash)
 * Pinout from C:\projects\meshcore_rust\firmware\models\t3s3:
 *   - SX1262 (SPI2): NSS=7, SCK=5, MOSI=6, MISO=3, RST=8, BUSY=34, DIO1=33
 *   - No FEM, no Heltec RX register patch (DIO2 RF switch, DIO3 1.8V TCXO)
 *   - OLED SSD1306 (I2C0): SDA=18, SCL=17, RST=21 (swapped vs Heltec!)
 *   - TX LED=37 (active HIGH), BOOT BTN=0
 *   - Battery: ADC1 GPIO1 (always-on 100k/100k divider, no enable switch)
 *   - Console: Native USB-Serial/JTAG (0x60038000), 4 MB Flash
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .section .rodata
    .align 4
.Lboard_name:
    .asciz "LilyGo T3-S3"

    .align 4
    .global g_board_cfg
g_board_cfg:
    .byte BOARD_T3S3                /* +0  board_id = 10 */
    .byte 0                         /* +1  serial_type = USB_SERIAL_JTAG */
    .byte 1                         /* +2  display_type = SSD1306 I2C OLED */
    .byte 0x03                      /* +3  radio_flags: boost|tcxo (NO rx_patch, NO fem) */
    .byte 22                        /* +4  default_tx_dbm = 22 dBm */
    .byte 5                         /* +5  pin_spi_sck  (GPIO5) */
    .byte 6                         /* +6  pin_spi_mosi (GPIO6) */
    .byte 3                         /* +7  pin_spi_miso (GPIO3) */
    .byte 7                         /* +8  pin_radio_nss  (GPIO7) */
    .byte 8                         /* +9  pin_radio_rst  (GPIO8) */
    .byte 34                        /* +10 pin_radio_busy (GPIO34) */
    .byte 33                        /* +11 pin_radio_dio1 (GPIO33) */
    .byte 0xFF                      /* +12 pin_fem_ldo (none) */
    .byte 0xFF                      /* +13 pin_fem_csd (none) */
    .byte 0xFF                      /* +14 pin_fem_cps (none) */
    .byte 0xFF                      /* +15 pin_fem_ctx (none) */
    .byte 0xFF                      /* +16 pin_vext (none) */
    .byte 37                        /* +17 pin_led (GPIO37, active HIGH) */
    .byte 0                         /* +18 pin_btn (GPIO0, BOOT button) */
    .byte 18                        /* +19 pin_disp_sda (I2C0 SDA = GPIO18) */
    .byte 17                        /* +20 pin_disp_scl (I2C0 SCL = GPIO17) */
    .byte 21                        /* +21 pin_disp_rst (OLED RST = GPIO21) */
    .byte 0xFF                      /* +22 pin_disp_cs */
    .byte 0xFF                      /* +23 pin_disp_dc */
    .byte 0xFF                      /* +24 pin_disp_busy */
    .byte 1                         /* +25 pin_batt_adc (GPIO1 / ADC1) */
    .byte 0xFF                      /* +26 pin_batt_ctrl (none, always wired) */
    .byte 0                         /* +27 batt_ctrl_pol */
    .word .Lboard_name              /* +28 board_name_ptr */

    .text

    .align 4
    .global board_init
    .type board_init, @function
board_init:
    entry   sp, 32

    /* TX LED (GPIO37 output LOW) and BOOT button (GPIO0 input pullup) */
    movi    a10, 37
    movi    a11, 0
    call8   hal_gpio_write
    movi    a10, 37
    call8   hal_gpio_set_output
    movi    a10, 0
    movi    a11, 1
    call8   hal_gpio_set_input

    /* Initialize USB-Serial/JTAG, GPSPI2 (SCK5/MOSI6/MISO3/NSS7), and SSD1306 OLED */
    call8   hal_serial_init
    call8   hal_spi_init
    call8   hal_display_init

    retw.n
    .size board_init, .-board_init
