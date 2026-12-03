/* ============================================================================
 * Board Config: Heltec Mesh Node T114 (nRF52840 + SX1262 + ST7789 240x135 TFT)
 * Pinout from C:\projects\meshcore_rust\firmware\models\t114\src\board.rs
 * ============================================================================ */
    .syntax unified
    .thumb
#undef BOARD_T114
    .include "meshcore_consts.inc"

    .section .rodata
    .align 2
    .global board_config
board_config:
    .byte BOARD_T114                /* +0  board_id */
    .byte 0x03                      /* +1  radio_flags: rx_boost | use_tcxo */
    .byte 22                        /* +2  default_tx_power (dBm) */
    .byte 2                         /* +3  disp_type: ST7789 240x135 SPI TFT */
    .byte 19                        /* +4  radio_sck:  P0.19 */
    .byte 22                        /* +5  radio_mosi: P0.22 */
    .byte 23                        /* +6  radio_miso: P0.23 */
    .byte 24                        /* +7  radio_nss:  P0.24 */
    .byte 25                        /* +8  radio_rst:  P0.25 */
    .byte 20                        /* +9  radio_dio1: P0.20 */
    .byte 17                        /* +10 radio_busy: P0.17 */
    .byte 0xFF                      /* +11 radio_rxen: DIO2 */
    .byte 0xFF                      /* +12 radio_pwr */
    .byte 0xFF                      /* +13 tcxo_pwr:   DIO3 internal */
    .byte 0xFF                      /* +14 fem_pwr */
    .byte 0xFF                      /* +15 fem_csd */
    .byte 0xFF                      /* +16 fem_ctx */
    .byte 21                        /* +17 vext_pin:   P0.21 (VEXT screen/GPS/I2C) */
    .byte (32 + 3)                  /* +18 led_pin:    P1.03 */
    .byte 1                         /* +19 led_active_low: 1 */
    .byte (32 + 10)                 /* +20 btn_pin:    P1.10 */
    .byte 3                         /* +21 batt_ain:   AIN2 (P0.04) */
    .byte 6                         /* +22 batt_en:    P0.06 (divider enable) */
    .byte 0                         /* +23 batt_gain:  1/6 (3.6V FS) */
    .hword 4307                     /* +24 batt_mv_x1000: 4.307 mV/LSB */
    .byte 26                        /* +26 i2c_sda:    P0.26 */
    .byte 27                        /* +27 i2c_scl:    P0.27 */
    .byte (32 + 8)                  /* +28 disp_sck:   P1.08 */
    .byte (32 + 9)                  /* +29 disp_mosi:  P1.09 */
    .byte 11                        /* +30 disp_cs:    P0.11 */
    .byte 12                        /* +31 disp_dc:    P0.12 */
    .byte 2                         /* +32 disp_rst:   P0.02 */
    .byte 3                         /* +33 disp_busy:  P0.03 (TFT power active low) */
    .byte 15                        /* +34 disp_bl:    P0.15 (TFT backlight active low) */
    .byte 0                         /* +35 disp_i2c_addr */
    .byte (32 + 7)                  /* +36 uart_tx:    P1.07 */
    .byte (32 + 5)                  /* +37 uart_rx:    P1.05 */
    .byte 0                         /* +38 lfclk_src:  0 (RC) */
    .byte 0                         /* +39 _pad */
    .word .Ls_name                  /* +40 name_ptr */
    .word .Ls_mfr                   /* +44 mfr_ptr */
    .word 0x000DA000                /* +48 flash_data_addr */
    .word 0x00010000                /* +52 flash_data_size */
    .word 0, 0                      /* +56 reserved */

.Ls_name: .asciz "Heltec T114"
.Ls_mfr:  .asciz "Heltec T114"

    .text
    .global board_init
    .type board_init, %function
    .thumb_func
board_init:
    push    {r4, lr}
    /* LED P1.03 off (high), VEXT P0.21 low until display init, BTN P1.10 pull-up, BATT_EN P0.06 low */
    movs    r0, #(32 + 3);  movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #21;        movs r1, #0; bl hal_gpio_cfg_out
    movs    r0, #6;         movs r1, #0; bl hal_gpio_cfg_out
    movs    r0, #(32 + 10); movs r1, #3; bl hal_gpio_cfg_in
    bl      hal_radio_gpio_spi_init
    pop     {r4, pc}
    .size board_init, . - board_init
