/* ============================================================================
 * Board Config: Heltec Mesh Node T096 (nRF52840 + SX1262 + KCT8103L FEM + ST7735)
 * Pinout from C:\projects\meshcore_rust\firmware\models\t096\src\board.rs
 * ============================================================================ */
    .syntax unified
    .thumb
#undef BOARD_T096
    .include "meshcore_consts.inc"

    .section .rodata
    .align 2
    .global board_config
board_config:
    .byte BOARD_T096                /* +0  board_id */
    .byte 0x0F                      /* +1  radio_flags: rx_boost | use_tcxo | reg_patch_8b5 (#3835) | has_fem */
    .byte 9                         /* +2  default_tx_power: 9 dBm before KCT8103L PA */
    .byte 3                         /* +3  disp_type: ST7735 160x80 SPI TFT */
    .byte (32 + 8)                  /* +4  radio_sck:  P1.08 */
    .byte 11                        /* +5  radio_mosi: P0.11 */
    .byte 14                        /* +6  radio_miso: P0.14 */
    .byte 5                         /* +7  radio_nss:  P0.05 */
    .byte 16                        /* +8  radio_rst:  P0.16 */
    .byte 21                        /* +9  radio_dio1: P0.21 */
    .byte 19                        /* +10 radio_busy: P0.19 */
    .byte 0xFF                      /* +11 radio_rxen: FEM controlled */
    .byte 0xFF                      /* +12 radio_pwr */
    .byte 0xFF                      /* +13 tcxo_pwr:   DIO3 internal */
    .byte 30                        /* +14 fem_pwr:    P0.30 (KCT8103L power) */
    .byte 12                        /* +15 fem_csd:    P0.12 (KCT8103L chip enable) */
    .byte (32 + 9)                  /* +16 fem_ctx:    P1.09 (KCT8103L TX/RX switch) */
    .byte 26                        /* +17 vext_pin:   P0.26 (VEXT TFT/GNSS) */
    .byte 28                        /* +18 led_pin:    P0.28 */
    .byte 0                         /* +19 led_active_low: 0 (active high) */
    .byte (32 + 10)                 /* +20 btn_pin:    P1.10 */
    .byte 2                         /* +21 batt_ain:   AIN1 (P0.03) */
    .byte (32 + 15)                 /* +22 batt_en:    P1.15 (divider enable) */
    .byte 0                         /* +23 batt_gain:  1/6 (3.6V FS) */
    .hword 4307                     /* +24 batt_mv_x1000: 4.307 mV/LSB */
    .byte 4                         /* +26 i2c_sda:    P0.04 */
    .byte 27                        /* +27 i2c_scl:    P0.27 */
    .byte 20                        /* +28 disp_sck:   P0.20 */
    .byte 17                        /* +29 disp_mosi:  P0.17 */
    .byte 22                        /* +30 disp_cs:    P0.22 */
    .byte 15                        /* +31 disp_dc:    P0.15 */
    .byte 13                        /* +32 disp_rst:   P0.13 */
    .byte 0xFF                      /* +33 disp_busy:  none */
    .byte (32 + 12)                 /* +34 disp_bl:    P1.12 (backlight active low) */
    .byte 0                         /* +35 disp_i2c_addr */
    .byte 25                        /* +36 uart_tx:    P0.25 */
    .byte 23                        /* +37 uart_rx:    P0.23 */
    .byte 0                         /* +38 lfclk_src:  0 (RC) */
    .byte 0                         /* +39 _pad */
    .word .Ls_name                  /* +40 name_ptr */
    .word .Ls_mfr                   /* +44 mfr_ptr */
    .word 0x000DA000                /* +48 flash_data_addr */
    .word 0x00010000                /* +52 flash_data_size */
    .word 0, 0                      /* +56 reserved */

.Ls_name: .asciz "Heltec T096"
.Ls_mfr:  .asciz "Heltec T096"

    .text
    .global board_init
    .type board_init, %function
    .thumb_func
board_init:
    push    {r4, lr}
    /* Power KCT8103L FEM: fem_pwr P0.30 high, wait 2ms, fem_csd P0.12 high, fem_ctx P1.09 high (DIO2 TX/RX bypass) */
    movs    r0, #30;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #2;                      bl hal_delay_ms
    movs    r0, #12;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #(32 + 9);  movs r1, #1; bl hal_gpio_cfg_out
    /* LED P0.28 brief boot pulse, VEXT P0.26 low, BATT_EN P1.15 low, BTN P1.10 pull-up */
    movs    r0, #28;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #26;        movs r1, #0; bl hal_gpio_cfg_out
    movs    r0, #(32 + 15); movs r1, #0; bl hal_gpio_cfg_out
    movs    r0, #(32 + 10); movs r1, #3; bl hal_gpio_cfg_in
    bl      hal_radio_gpio_spi_init
    movs    r0, #28;        movs r1, #0; bl hal_gpio_write
    pop     {r4, pc}
    .size board_init, . - board_init
