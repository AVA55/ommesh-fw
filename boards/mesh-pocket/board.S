/* ============================================================================
 * Board Config: Heltec MeshPocket (nRF52840 + SX1262 + SSD1680 250x122 E-Paper)
 * Pinout from C:\projects\meshcore_rust\firmware\models\mesh-pocket\src\board.rs
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .section .rodata
    .align 2
    .global board_config
board_config:
    .byte BOARD_MESHPOCKET          /* +0  board_id */
    .byte 0x03                      /* +1  radio_flags: rx_boost | use_tcxo */
    .byte 22                        /* +2  default_tx_power (dBm) */
    .byte 5                         /* +3  disp_type: SSD1680 250x122 E-Paper */
    .byte 4                         /* +4  radio_sck:  P0.04 */
    .byte 5                         /* +5  radio_mosi: P0.05 */
    .byte (32 + 9)                  /* +6  radio_miso: P1.09 */
    .byte 26                        /* +7  radio_nss:  P0.26 */
    .byte 12                        /* +8  radio_rst:  P0.12 */
    .byte 16                        /* +9  radio_dio1: P0.16 */
    .byte 15                        /* +10 radio_busy: P0.15 */
    .byte 0xFF                      /* +11 radio_rxen: DIO2 */
    .byte 0xFF                      /* +12 radio_pwr */
    .byte 0xFF                      /* +13 tcxo_pwr:   DIO3 internal */
    .byte 0xFF                      /* +14 fem_pwr */
    .byte 0xFF                      /* +15 fem_csd */
    .byte 0xFF                      /* +16 fem_ctx */
    .byte 0xFF                      /* +17 vext_pin */
    .byte 13                        /* +18 led_pin:    P0.13 */
    .byte 1                         /* +19 led_active_low: 1 */
    .byte (32 + 10)                 /* +20 btn_pin:    P1.10 */
    .byte 6                         /* +21 batt_ain:   AIN5 (P0.29) */
    .byte (32 + 2)                  /* +22 batt_en:    P1.02 (divider enable) */
    .byte 0                         /* +23 batt_gain:  1/6 (3.6V FS) */
    .hword 4307                     /* +24 batt_mv_x1000: 4.307 mV/LSB */
    .byte (32 + 15)                 /* +26 i2c_sda:    P1.15 */
    .byte (32 + 13)                 /* +27 i2c_scl:    P1.13 */
    .byte 22                        /* +28 disp_sck:   P0.22 */
    .byte 20                        /* +29 disp_mosi:  P0.20 */
    .byte 24                        /* +30 disp_cs:    P0.24 */
    .byte 31                        /* +31 disp_dc:    P0.31 */
    .byte (32 + 4)                  /* +32 disp_rst:   P1.04 */
    .byte (32 + 6)                  /* +33 disp_busy:  P1.06 */
    .byte 0xFF                      /* +34 disp_bl:    none */
    .byte 0                         /* +35 disp_i2c_addr */
    .byte 0xFF                      /* +36 uart_tx:    USB only */
    .byte 0xFF                      /* +37 uart_rx:    USB only */
    .byte 1                         /* +38 lfclk_src:  1 (External XTAL) */
    .byte 0                         /* +39 _pad */
    .word .Ls_name                  /* +40 name_ptr */
    .word .Ls_mfr                   /* +44 mfr_ptr */
    .word 0x000D4000                /* +48 flash_data_addr */
    .word 0x00010000                /* +52 flash_data_size */
    .word 0, 0                      /* +56 reserved */

.Ls_name: .asciz "Heltec MeshPocket"
.Ls_mfr:  .asciz "Heltec MeshPocket"

    .text
    .global board_init
    .type board_init, %function
    .thumb_func
board_init:
    push    {r4, lr}
    /* LED P0.13 off (high), BATT_EN P1.02 low, BTN P1.10 pull-up */
    movs    r0, #13;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #(32 + 2);  movs r1, #0; bl hal_gpio_cfg_out
    movs    r0, #(32 + 10); movs r1, #3; bl hal_gpio_cfg_in
    bl      hal_radio_gpio_spi_init
    pop     {r4, pc}
    .size board_init, . - board_init
