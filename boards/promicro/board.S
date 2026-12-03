/* ============================================================================
 * Board Config: nRF52840 Pro Micro DIY (nice!nano + SX1262 + SSD1306 OLED)
 * Pinout from C:\projects\meshcore_rust\firmware\models\promicro\src\board.rs
 * ============================================================================ */
    .syntax unified
    .thumb
#undef BOARD_PROMICRO
    .include "meshcore_consts.inc"

    .section .rodata
    .align 2
    .global board_config
board_config:
    .byte BOARD_PROMICRO            /* +0  board_id */
    .byte 0x03                      /* +1  radio_flags: rx_boost | use_tcxo */
    .byte 22                        /* +2  default_tx_power (dBm) */
    .byte 1                         /* +3  disp_type: SSD1306 I2C OLED */
    .byte (32 + 11)                 /* +4  radio_sck:  P1.11 */
    .byte (32 + 15)                 /* +5  radio_mosi: P1.15 */
    .byte 2                         /* +6  radio_miso: P0.02 */
    .byte (32 + 13)                 /* +7  radio_nss:  P1.13 */
    .byte 9                         /* +8  radio_rst:  P0.09 */
    .byte 10                        /* +9  radio_dio1: P0.10 */
    .byte 29                        /* +10 radio_busy: P0.29 */
    .byte 17                        /* +11 radio_rxen: P0.17 */
    .byte 13                        /* +12 radio_pwr:  P0.13 (SX1262 supply) */
    .byte 0xFF                      /* +13 tcxo_pwr:   DIO3 internal */
    .byte 0xFF                      /* +14 fem_pwr:    none */
    .byte 0xFF                      /* +15 fem_csd:    none */
    .byte 0xFF                      /* +16 fem_ctx:    none */
    .byte 0xFF                      /* +17 vext_pin:   none */
    .byte 15                        /* +18 led_pin:    P0.15 */
    .byte 0                         /* +19 led_active_low: 0 (active high) */
    .byte (32 + 0)                  /* +20 btn_pin:    P1.00 */
    .byte 8                         /* +21 batt_ain:   AIN7 (P0.31) */
    .byte 0xFF                      /* +22 batt_en:    none */
    .byte 0                         /* +23 batt_gain:  1/6 (3.6V FS) */
    .hword 1815                     /* +24 batt_mv_x1000: 1.815 mV/LSB */
    .byte (32 + 4)                  /* +26 i2c_sda:    P1.04 */
    .byte 11                        /* +27 i2c_scl:    P0.11 */
    .byte 0xFF                      /* +28 disp_sck */
    .byte 0xFF                      /* +29 disp_mosi */
    .byte 0xFF                      /* +30 disp_cs */
    .byte 0xFF                      /* +31 disp_dc */
    .byte 0xFF                      /* +32 disp_rst */
    .byte 0xFF                      /* +33 disp_busy */
    .byte 0xFF                      /* +34 disp_bl */
    .byte 0x3C                      /* +35 disp_i2c_addr: SSD1306 0x3C */
    .byte 6                         /* +36 uart_tx:    P0.06 */
    .byte 8                         /* +37 uart_rx:    P0.08 */
    .byte 0                         /* +38 lfclk_src:  0 (RC) */
    .byte 0                         /* +39 _pad */
    .word .Ls_name                  /* +40 name_ptr */
    .word .Ls_mfr                   /* +44 mfr_ptr */
    .word 0x000DA000                /* +48 flash_data_addr */
    .word 0x00010000                /* +52 flash_data_size */
    .word 0, 0                      /* +56 reserved */

.Ls_name: .asciz "ProMicro"
.Ls_mfr:  .asciz "ProMicro DIY"

    .text
    .global board_init
    .type board_init, %function
    .thumb_func
board_init:
    push    {r4, lr}
    /* Power SX1262 supply P0.13 high, RXEN P0.17 high (RX), LED P0.15 off, BTN P1.00 pull-up */
    movs    r0, #13;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #17;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #15;        movs r1, #0; bl hal_gpio_cfg_out
    movs    r0, #(32 + 0);  movs r1, #3; bl hal_gpio_cfg_in
    movs    r0, #10;                     bl hal_delay_ms
    bl      hal_radio_gpio_spi_init
    pop     {r4, pc}
    .size board_init, . - board_init
