/* ============================================================================
 * Board Config: LilyGO T-Echo (nRF52840 + SX1262 + SSD1681 200x200 E-Paper)
 * Pinout from C:\projects\meshcore_rust\firmware\models\t-echo\src\
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .section .rodata
    .align 2
    .global board_config
board_config:
    .byte BOARD_TECHO               /* +0  board_id */
    .byte 0x07                      /* +1  radio_flags: rx_boost | use_tcxo | rx_patch */
    .byte 22                        /* +2  default_tx_power (dBm) */
    .byte 4                         /* +3  disp_type: SSD1681 200x200 E-Paper */
    .byte 19                        /* +4  radio_sck:  P0.19 */
    .byte 22                        /* +5  radio_mosi: P0.22 */
    .byte 23                        /* +6  radio_miso: P0.23 */
    .byte 24                        /* +7  radio_nss:  P0.24 */
    .byte 25                        /* +8  radio_rst:  P0.25 */
    .byte 20                        /* +9  radio_dio1: P0.20 */
    .byte 17                        /* +10 radio_busy: P0.17 */
    .byte 0xFF                      /* +11 radio_rxen: DIO2 */
    .byte 12                        /* +12 radio_pwr:  P0.12 (3.3V peripherals) */
    .byte 21                        /* +13 tcxo_pwr:   P0.21 (TCXO enable) */
    .byte 0xFF                      /* +14 fem_pwr:    none */
    .byte 0xFF                      /* +15 fem_csd:    none */
    .byte 0xFF                      /* +16 fem_ctx:    none */
    .byte 0xFF                      /* +17 vext_pin:   none */
    .byte 15                        /* +18 led_pin:    P0.15 (green LED) */
    .byte 1                         /* +19 led_active_low: 1 */
    .byte (32 + 10)                 /* +20 btn_pin:    P1.10 */
    .byte 3                         /* +21 batt_ain:   AIN2 (P0.04) */
    .byte 0xFF                      /* +22 batt_en:    none */
    .byte 1                         /* +23 batt_gain:  1/5 (3.0V FS) */
    .hword 1465                     /* +24 batt_mv_x1000: 1.465 mV/LSB */
    .byte 26                        /* +26 i2c_sda:    P0.26 */
    .byte 27                        /* +27 i2c_scl:    P0.27 */
    .byte 31                        /* +28 disp_sck:   P0.31 */
    .byte 29                        /* +29 disp_mosi:  P0.29 */
    .byte 30                        /* +30 disp_cs:    P0.30 */
    .byte 28                        /* +31 disp_dc:    P0.28 */
    .byte 2                         /* +32 disp_rst:   P0.02 */
    .byte 3                         /* +33 disp_busy:  P0.03 */
    .byte (32 + 11)                 /* +34 disp_bl:    P1.11 (frontlight) */
    .byte 0                         /* +35 disp_i2c_addr */
    .byte (32 + 8)                  /* +36 uart_tx:    P1.08 */
    .byte (32 + 9)                  /* +37 uart_rx:    P1.09 */
    .byte 1                         /* +38 lfclk_src:  1 (External XTAL) */
    .byte 0                         /* +39 _pad */
    .word .Ls_name                  /* +40 name_ptr */
    .word .Ls_mfr                   /* +44 mfr_ptr */
    .word 0x000DA000                /* +48 flash_data_addr */
    .word 0x00010000                /* +52 flash_data_size */
    .word 0, 0                      /* +56 reserved */

.Ls_name: .asciz "T-Echo"
.Ls_mfr:  .asciz "LilyGo T-Echo"

    .text
    .global board_init
    .type board_init, %function
    .thumb_func
board_init:
    push    {r4, lr}
    /* Enable REG1 DC/DC (T-Echo has L2/L3 DCC inductor; matches meshcore-rs & TechoBoard) */
    ldr     r0, =0x40000578
    movs    r1, #1
    str     r1, [r0]
    /* Power peripherals P0.12 high, TCXO P0.21 high, GPS P1.02/P1.05 low, RGB LEDs P0.13/14/15 off (high) */
    movs    r0, #12;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #21;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #(32 + 2);  movs r1, #0; bl hal_gpio_cfg_out /* GPS enable off */
    movs    r0, #(32 + 5);  movs r1, #0; bl hal_gpio_cfg_out /* GPS reset low */
    movs    r0, #13;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #14;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #15;        movs r1, #1; bl hal_gpio_cfg_out
    movs    r0, #(32 + 11); movs r1, #0; bl hal_gpio_cfg_out /* frontlight off */
    movs    r0, #11;        movs r1, #3; bl hal_gpio_cfg_in  /* capacitive touch pad (pull-up) */
    movs    r0, #(32 + 10); movs r1, #3; bl hal_gpio_cfg_in
    movs    r0, #10;                     bl hal_delay_ms
    bl      hal_radio_gpio_spi_init
    pop     {r4, pc}
    .size board_init, . - board_init

    /* Embedded ~2.2 KiB pure-ASM QSPI OTA installer for UF2-flashed T-Echo boards
     * whose 0xED000 page is empty (Adafruit UF2 stops at 0xEA000). */
    .section .rodata.techo_installer, "a", %progbits
    .align 4
    .globl g_techo_inst_bin
    .globl g_techo_inst_end
g_techo_inst_bin:
    .incbin "t-echo-installer.bin"
g_techo_inst_end:
