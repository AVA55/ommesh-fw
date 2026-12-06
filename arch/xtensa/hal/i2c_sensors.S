/* ============================================================================
 * MeshCore Pure Xtensa LX7 — Full ESP32-S3 I2C0 Environmental & Power Sensors
 *
 * Shares ESP32-S3 I2C0 (0x60013000) with SSD1306 OLED on Heltec V4, Heltec V3,
 * and LilyGO T3-S3 (skipped cleanly on SPI E-Paper Heltec Wireless Paper).
 * Supports all 9 standard MeshCore I2C sensors (ch2+ upstream SENSOR_TABLE order):
 *   AHTX0 (0x38), BME280 (0x76/0x77), BMP280 (0x76/0x77), SHTC3 (0x70),
 *   SHT4X (0x44/0x45), INA219 (0x40, power-down), INA226 (0x44, power-down),
 *   SHT3X (0x44/0x45), and DS3231 RTC (0x68).
 *
 * Windowed ABI, dc232b + ESP32-S3 compatible (ZERO muluh/mulsh/quou/remu!).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .weak g_esp_sim_flash_ptr
    .weak hal_read_batt_mv
    .weak hal_read_temp_dC

.equ I2C0_BASE,                 0x60013000
.equ I2C_CTR_OFF,               0x04
.equ I2C_FIFO_CONF_OFF,         0x18
.equ I2C_DATA_OFF,              0x1C
.equ I2C_INT_RAW_OFF,           0x20
.equ I2C_INT_CLR_OFF,           0x24
.equ I2C_COMD0_OFF,             0x58
.equ I2C_COMD1_OFF,             0x5C
.equ I2C_COMD2_OFF,             0x60
.equ I2C_COMD3_OFF,             0x64
.equ I2C_COMD4_OFF,             0x68
.equ I2C_COMD5_OFF,             0x6C
.equ I2C_COMD6_OFF,             0x70
.equ I2C_COMD7_OFF,             0x74

.equ I2C_CTR_MASTER_VAL,        0x0318
.equ I2C_CMD_RSTART,            0x3000
.equ I2C_CMD_WRITE_ACK,         0x0900
.equ I2C_CMD_STOP,              0x1000
.equ I2C_CMD_READ_ACK,          0x1800
.equ I2C_CMD_READ_NACK,         0x1C01
.equ I2C_INT_DONE_MASK,         0x65A0
.equ I2C_INT_ERR_MASK,          0x6520

.equ BCFG_OFF_DISPLAY_TYPE,     2

    .section .bss
    .align 4
g_xs_inited:        .word 0
g_xs_aht_addr:      .byte 0
g_xs_bme_addr:      .byte 0
g_xs_bmp_addr:      .byte 0
g_xs_shtc3_addr:    .byte 0
g_xs_sht4x_addr:    .byte 0
g_xs_ina219_addr:   .byte 0
g_xs_ina226_addr:   .byte 0
g_xs_sht3x_addr:    .byte 0
g_xs_ds3231_addr:   .byte 0
g_xs_pad:           .byte 0
g_xs_ina226_die:    .hword 0
g_xs_bme_tp26:      .space 28
g_xs_bme_h7:        .space 8
g_xs_bmp_tp26:      .space 28
g_xs_bmp_h7:        .space 8        /* always zeroed for BMP280 */
    .global g_i2c_scan_str
g_i2c_scan_str:     .space 128

    .section .rodata
    .align 4
.Lxs_hex:       .ascii "0123456789ABCDEF"
.Lxs_aht:       .asciz "AHTX0"
.Lxs_bme:       .asciz "BME280"
.Lxs_bmp:       .asciz "BMP280"
.Lxs_shtc3:     .asciz "SHTC3"
.Lxs_sht4x:     .asciz "SHT4X"
.Lxs_ina219:    .asciz "INA219"
.Lxs_ina226:    .asciz "INA226"
.Lxs_sht3x:     .asciz "SHT3X"
.Lxs_rtc:       .asciz "DS3231 "
.Lxs_ch:        .asciz "ch"
.Lxs_comma:     .asciz ", "
.Lxs_unk:       .asciz "not known: "
.Lxs_none:      .asciz "nothing answers on the I2C"
.Lxs_ch1:       .asciz "ch1 batt="
.Lxs_mv:        .asciz "mV"
.Lxs_mcu:       .asciz " mcu="
.Lxs_sep_ch:    .asciz " | ch"
.Lxs_col:       .asciz ": "
.Lxs_c_sp:      .asciz "C "
.Lxs_hpa:       .asciz "hPa"
.Lxs_hpa_sp:    .asciz "hPa "
.Lxs_v_sp:      .asciz "V "
.Lxs_ma_sp:     .asciz "mA "
.Lxs_mw:        .asciz "mW"

    .text

/* ============================================================================
 * Helpers: Signed div by positive divisor & ESP32-S3 I2C0 Master Transactions
 * ============================================================================ */

/* i32 _xts_sdiv(i32 n=a2, u32 d=a3) -> n / d (trunc toward zero) */
    .align 4
    .type _xts_sdiv, @function
_xts_sdiv:
    entry   sp, 32
    movi    a4, 0
    bgez    a2, 1f
    movi    a4, 1
    neg     a2, a2
1:  mov     a10, a2
    mov     a11, a3
    call8   xt_udiv32
    beqz    a4, 2f
    neg     a10, a10
2:  mov     a2, a10
    retw.n

/* u32 _xts_has_bus() -> 1 if board uses I2C0 (display_type == 1) and not QEMU */
    .align 4
    .type _xts_has_bus, @function
_xts_has_bus:
    entry   sp, 16
    movi    a8, g_esp_sim_flash_ptr
    beqz    a8, 1f
    l32i    a8, a8, 0
    bnez    a8, .Lxhb_no
1:  movi    a8, g_board_cfg
    l8ui    a8, a8, BCFG_OFF_DISPLAY_TYPE
    bnei    a8, 1, .Lxhb_no
    movi    a2, 1
    retw.n
.Lxhb_no:
    movi    a2, 0
    retw.n

/* Internal: reset I2C0 FIFOs & clear interrupts (a6 = I2C0_BASE) */
    .align 4
    .type _xts_i2c_prep, @function
_xts_i2c_prep:
    entry   sp, 16
    movi    a6, I2C0_BASE
    movi    a8, -1
    s32i    a8, a6, I2C_INT_CLR_OFF
    movi    a8, 0x7101
    s32i    a8, a6, I2C_FIFO_CONF_OFF
    memw
    movi    a8, 0x4101
    s32i    a8, a6, I2C_FIFO_CONF_OFF
    movi    a8, I2C_CTR_MASTER_VAL | (1 << 11)
    s32i    a8, a6, I2C_CTR_OFF
    memw
    movi    a8, 0
    s32i    a8, a6, I2C_COMD0_OFF
    s32i    a8, a6, I2C_COMD1_OFF
    s32i    a8, a6, I2C_COMD2_OFF
    s32i    a8, a6, I2C_COMD3_OFF
    s32i    a8, a6, I2C_COMD4_OFF
    s32i    a8, a6, I2C_COMD5_OFF
    s32i    a8, a6, I2C_COMD6_OFF
    s32i    a8, a6, I2C_COMD7_OFF
    retw.n

/* Internal: start I2C0 transfer and wait -> a2: 0=ok, 1=err */
    .align 4
    .type _xts_i2c_run, @function
_xts_i2c_run:
    entry   sp, 16
    movi    a6, I2C0_BASE
    movi    a8, -1
    s32i    a8, a6, I2C_INT_CLR_OFF
    movi    a8, I2C_CTR_MASTER_VAL | (1 << 11)
    s32i    a8, a6, I2C_CTR_OFF
    memw
    movi    a8, I2C_CTR_MASTER_VAL | (1 << 5)
    s32i    a8, a6, I2C_CTR_OFF
    memw
    movi    a9, 200000
    movi    a10, I2C_INT_DONE_MASK
1:  l32i    a8, a6, I2C_INT_RAW_OFF
    and     a11, a8, a10
    bnez    a11, 2f
    addi    a9, a9, -1
    bnez    a9, 1b
    j       3f
2:  movi    a10, I2C_INT_ERR_MASK
    and     a11, a8, a10
    bnez    a11, 3f
    movi    a2, 0
    retw.n
3:  movi    a8, I2C_CTR_MASTER_VAL | (1 << 10) | (1 << 11)
    s32i    a8, a6, I2C_CTR_OFF
    memw
    movi    a8, -1
    s32i    a8, a6, I2C_INT_CLR_OFF
    movi    a2, 1
    retw.n

/* u32 _xts_i2c_write(u32 addr7=a2, const u8 *buf=a3, u32 len=a4) -> 0=ok, 1=err */
    .section .text._xts_i2c_write, "ax", @progbits
    .align 4
    .weak _xts_i2c_write
    .type _xts_i2c_write, @function
_xts_i2c_write:
    entry   sp, 32
    movi    a8, 30
    bltu    a8, a4, .Lxiw_err
    call8   _xts_i2c_prep
    movi    a6, I2C0_BASE
    slli    a8, a2, 1
    s32i    a8, a6, I2C_DATA_OFF
    mov     a8, a3
    mov     a9, a4
1:  beqz    a9, 2f
    l8ui    a10, a8, 0
    s32i    a10, a6, I2C_DATA_OFF
    addi    a8, a8, 1
    addi    a9, a9, -1
    j       1b
2:  movi    a8, I2C_CMD_RSTART; s32i a8, a6, I2C_COMD0_OFF
    addi    a8, a4, 1
    movi    a9, I2C_CMD_WRITE_ACK
    or      a8, a8, a9
    s32i    a8, a6, I2C_COMD1_OFF
    movi    a8, I2C_CMD_STOP; s32i a8, a6, I2C_COMD2_OFF
    call8   _xts_i2c_run
    mov     a2, a10
    retw.n
.Lxiw_err:
    movi    a2, 1
    retw.n

/* u32 _xts_i2c_read(u32 addr7=a2, u8 *buf=a3, u32 len=a4) -> 0=ok, 1=err */
    .section .text._xts_i2c_read, "ax", @progbits
    .align 4
    .weak _xts_i2c_read
    .type _xts_i2c_read, @function
_xts_i2c_read:
    entry   sp, 32
    beqz    a4, .Lxir_err
    movi    a8, 30
    bltu    a8, a4, .Lxir_err
    call8   _xts_i2c_prep
    movi    a6, I2C0_BASE
    slli    a8, a2, 1
    addi    a8, a8, 1
    s32i    a8, a6, I2C_DATA_OFF
    movi    a8, I2C_CMD_RSTART; s32i a8, a6, I2C_COMD0_OFF
    movi    a8, I2C_CMD_WRITE_ACK | 1; s32i a8, a6, I2C_COMD1_OFF
    beqi    a4, 1, 1f
    addi    a8, a4, -1
    movi    a9, I2C_CMD_READ_ACK
    or      a8, a8, a9
    s32i    a8, a6, I2C_COMD2_OFF
    movi    a8, I2C_CMD_READ_NACK; s32i a8, a6, I2C_COMD3_OFF
    movi    a8, I2C_CMD_STOP; s32i a8, a6, I2C_COMD4_OFF
    j       2f
1:  movi    a8, I2C_CMD_READ_NACK; s32i a8, a6, I2C_COMD2_OFF
    movi    a8, I2C_CMD_STOP; s32i a8, a6, I2C_COMD3_OFF
2:  call8   _xts_i2c_run
    bnez    a10, .Lxir_err
    mov     a8, a3
    mov     a9, a4
3:  beqz    a9, 4f
    l32i    a10, a6, I2C_DATA_OFF
    s8i     a10, a8, 0
    addi    a8, a8, 1
    addi    a9, a9, -1
    j       3b
4:  movi    a2, 0
    retw.n
.Lxir_err:
    movi    a2, 1
    retw.n

/* u32 _xts_i2c_wr_rd(u32 addr7=a2, const u8 *tx=a3, u32 tx_len=a4,
 *                    u8 *rx=a5, u32 rx_len=a6) -> 0=ok, 1=err */
    .section .text._xts_i2c_wr_rd, "ax", @progbits
    .align 4
    .weak _xts_i2c_wr_rd
    .type _xts_i2c_wr_rd, @function
_xts_i2c_wr_rd:
    entry   sp, 32
    beqz    a4, .Lxiwr_err
    beqz    a6, .Lxiwr_err
    movi    a8, 28
    bltu    a8, a4, .Lxiwr_err
    bltu    a8, a6, .Lxiwr_err
    call8   _xts_i2c_prep
    movi    a7, I2C0_BASE
    slli    a8, a2, 1
    s32i    a8, a7, I2C_DATA_OFF
    mov     a8, a3
    mov     a9, a4
1:  beqz    a9, 2f
    l8ui    a10, a8, 0
    s32i    a10, a7, I2C_DATA_OFF
    addi    a8, a8, 1
    addi    a9, a9, -1
    j       1b
2:  slli    a8, a2, 1
    addi    a8, a8, 1
    s32i    a8, a7, I2C_DATA_OFF

    movi    a8, I2C_CMD_RSTART; s32i a8, a7, I2C_COMD0_OFF
    addi    a8, a4, 1
    movi    a9, I2C_CMD_WRITE_ACK
    or      a8, a8, a9
    s32i    a8, a7, I2C_COMD1_OFF
    movi    a8, I2C_CMD_RSTART; s32i a8, a7, I2C_COMD2_OFF
    movi    a8, I2C_CMD_WRITE_ACK | 1; s32i a8, a7, I2C_COMD3_OFF
    beqi    a6, 1, 3f
    addi    a8, a6, -1
    movi    a9, I2C_CMD_READ_ACK
    or      a8, a8, a9
    s32i    a8, a7, I2C_COMD4_OFF
    movi    a8, I2C_CMD_READ_NACK; s32i a8, a7, I2C_COMD5_OFF
    movi    a8, I2C_CMD_STOP; s32i a8, a7, I2C_COMD6_OFF
    j       4f
3:  movi    a8, I2C_CMD_READ_NACK; s32i a8, a7, I2C_COMD4_OFF
    movi    a8, I2C_CMD_STOP; s32i a8, a7, I2C_COMD5_OFF
4:  call8   _xts_i2c_run
    bnez    a10, .Lxiwr_err
    mov     a8, a5
    mov     a9, a6
5:  beqz    a9, 6f
    l32i    a10, a7, I2C_DATA_OFF
    s8i     a10, a8, 0
    addi    a8, a8, 1
    addi    a9, a9, -1
    j       5b
6:  movi    a2, 0
    retw.n
.Lxiwr_err:
    movi    a2, 1
    retw.n

/* Register helpers: _xts_wr1(addr, reg, val), _xts_wr16(addr, reg, val16),
 * _xts_rd_reg(addr, reg, rx, len), _xts_rd16(addr, reg, u16 *out) */
    .text
    .align 4
    .type _xts_wr1, @function
_xts_wr1:
    entry   sp, 48
    s8i     a3, sp, 0
    s8i     a4, sp, 1
    mov     a10, a2; mov a11, sp; movi a12, 2
    call8   _xts_i2c_write
    mov     a2, a10
    retw.n

    .align 4
    .type _xts_wr16, @function
_xts_wr16:
    entry   sp, 48
    s8i     a3, sp, 0
    extui   a8, a4, 8, 8
    s8i     a8, sp, 1
    s8i     a4, sp, 2
    mov     a10, a2; mov a11, sp; movi a12, 3
    call8   _xts_i2c_write
    mov     a2, a10
    retw.n

    .align 4
    .type _xts_rd_reg, @function
_xts_rd_reg:
    entry   sp, 48
    s8i     a3, sp, 0
    mov     a10, a2; mov a11, sp; movi a12, 1; mov a13, a4; mov a14, a5
    call8   _xts_i2c_wr_rd
    mov     a2, a10
    retw.n

    .align 4
    .type _xts_rd16, @function
_xts_rd16:
    entry   sp, 48
    mov     a10, a2; mov a11, a3; mov a12, sp; movi a13, 2
    call8   _xts_rd_reg
    bnez    a10, 1f
    l8ui    a8, sp, 0; slli a8, a8, 8
    l8ui    a9, sp, 1; or a8, a8, a9
    s16i    a8, a4, 0
1:  mov     a2, a10
    retw.n

/* ============================================================================
 * Bounded Formatting Helpers (a2=buf, a3=cap, a4=pos, a5=arg) -> new_pos
 * ============================================================================ */
    .align 4
    .type _xf_putc, @function
_xf_putc:
    entry   sp, 16
    bgeu    a4, a3, 1f
    add     a8, a2, a4
    s8i     a5, a8, 0
    addi    a4, a4, 1
1:  mov     a2, a4
    retw.n

    .align 4
    .type _xf_puts, @function
_xf_puts:
    entry   sp, 16
1:  l8ui    a8, a5, 0
    beqz    a8, 2f
    bgeu    a4, a3, 2f
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       1b
2:  mov     a2, a4
    retw.n

    .align 4
    .type _xf_put_u32, @function
_xf_put_u32:
    entry   sp, 48
    bnez    a5, 1f
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, '0'
    call8   _xf_putc
    mov     a2, a10
    retw.n
1:  movi    a6, 0                   /* count */
    mov     a7, a5
2:  mov     a10, a7; movi a11, 10; call8 xt_udiv32
    movi    a8, 10; mull a9, a10, a8; sub a9, a7, a9
    addi    a9, a9, '0'
    add     a8, sp, a6; s8i a9, a8, 0
    addi    a6, a6, 1
    mov     a7, a10
    bnez    a7, 2b
3:  addi    a6, a6, -1
    add     a8, sp, a6; l8ui a13, a8, 0
    mov     a10, a2; mov a11, a3; mov a12, a4
    call8   _xf_putc
    mov     a4, a10
    bnez    a6, 3b
    mov     a2, a4
    retw.n

    .align 4
    .type _xf_put_hex2, @function
_xf_put_hex2:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, '0'; call8 _xf_putc
    mov     a12, a10; mov a10, a2; mov a11, a3; movi a13, 'x'; call8 _xf_putc
    movi    a6, .Lxs_hex
    extui   a8, a5, 4, 4; add a8, a6, a8; l8ui a13, a8, 0
    mov     a12, a10; mov a10, a2; mov a11, a3; call8 _xf_putc
    extui   a8, a5, 0, 4; add a8, a6, a8; l8ui a13, a8, 0
    mov     a12, a10; mov a10, a2; mov a11, a3; call8 _xf_putc
    mov     a2, a10
    retw.n

    .align 4
    .type _xf_put_tenths, @function
_xf_put_tenths:
    entry   sp, 32
    bgez    a5, 1f
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, '-'; call8 _xf_putc
    mov     a4, a10
    neg     a5, a5
1:  mov     a10, a5; movi a11, 10; call8 xt_udiv32
    mov     a6, a10
    movi    a8, 10; mull a8, a6, a8; sub a7, a5, a8
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a6; call8 _xf_put_u32
    mov     a12, a10; mov a10, a2; mov a11, a3; movi a13, '.'; call8 _xf_putc
    addi    a13, a7, '0'
    mov     a12, a10; mov a10, a2; mov a11, a3; call8 _xf_putc
    mov     a2, a10
    retw.n

    .align 4
    .type _xf_put_hund, @function
_xf_put_hund:
    entry   sp, 32
    bgez    a5, 1f
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, '-'; call8 _xf_putc
    mov     a4, a10
    neg     a5, a5
1:  mov     a10, a5; movi a11, 100; call8 xt_udiv32
    mov     a6, a10
    movi    a8, 100; mull a8, a6, a8; sub a7, a5, a8
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a6; call8 _xf_put_u32
    mov     a12, a10; mov a10, a2; mov a11, a3; movi a13, '.'; call8 _xf_putc
    mov     a4, a10
    mov     a10, a7; movi a11, 10; call8 xt_udiv32
    mov     a6, a10
    movi    a8, 10; mull a8, a6, a8; sub a7, a7, a8
    addi    a13, a6, '0'
    mov     a10, a2; mov a11, a3; mov a12, a4; call8 _xf_putc
    addi    a13, a7, '0'
    mov     a12, a10; mov a10, a2; mov a11, a3; call8 _xf_putc
    mov     a2, a10
    retw.n

/* ============================================================================
 * Sensor Probe & Read Routines (All 9 MeshCore I2C Sensors)
 * ============================================================================ */

    .align 4
    .type _xprobe_all, @function
_xprobe_all:
    entry   sp, 64
    /* a2 = node (optional for DS3231 RTC sync) */
    mov     a4, a2

    /* 1. AHTX0 @ 0x38 */
    movi    a10, 0x38; mov a11, sp; movi a12, 1; call8 _xts_i2c_read
    bnez    a10, .Lxp_bmx
    movi    a8, 0xBE; s8i a8, sp, 0
    movi    a8, 0x08; s8i a8, sp, 1
    movi    a8, 0x00; s8i a8, sp, 2
    movi    a10, 0x38; mov a11, sp; movi a12, 3; call8 _xts_i2c_write
    movi    a10, 10; call8 hal_delay_ms
    movi    a8, g_xs_aht_addr; movi a9, 0x38; s8i a9, a8, 0

.Lxp_bmx:
    /* 2 & 3. BME280 (0x60) & BMP280 (0x58) @ 0x76..0x77 */
    movi    a5, 0x76
.Lxp_bmx_lp:
    mov     a10, a5; movi a11, 0xD0; mov a12, sp; movi a13, 1; call8 _xts_rd_reg
    bnez    a10, .Lxp_bmx_nx
    l8ui    a6, sp, 0
    movi    a8, 0x60; beq a6, a8, .Lxp_bme
    movi    a8, 0x58; beq a6, a8, .Lxp_bmp
    j       .Lxp_bmx_nx
.Lxp_bme:
    movi    a8, g_xs_bme_addr; l8ui a9, a8, 0; bnez a9, .Lxp_bmx_nx
    mov     a10, a5; movi a11, 0x88; movi a12, g_xs_bme_tp26; movi a13, 26; call8 _xts_rd_reg
    bnez    a10, .Lxp_bmx_nx
    mov     a10, a5; movi a11, 0xE1; movi a12, g_xs_bme_h7; movi a13, 7; call8 _xts_rd_reg
    bnez    a10, .Lxp_bmx_nx
    mov     a10, a5; movi a11, 0xF2; movi a12, 0x01; call8 _xts_wr1
    bnez    a10, .Lxp_bmx_nx
    movi    a8, g_xs_bme_addr; s8i a5, a8, 0
    j       .Lxp_bmx_nx
.Lxp_bmp:
    movi    a8, g_xs_bmp_addr; l8ui a9, a8, 0; bnez a9, .Lxp_bmx_nx
    mov     a10, a5; movi a11, 0x88; movi a12, g_xs_bmp_tp26; movi a13, 24; call8 _xts_rd_reg
    bnez    a10, .Lxp_bmx_nx
    movi    a8, g_xs_bmp_addr; s8i a5, a8, 0
.Lxp_bmx_nx:
    addi    a5, a5, 1
    movi    a8, 0x78
    bltu    a5, a8, .Lxp_bmx_lp

    /* 4. SHTC3 @ 0x70 */
    movi    a8, 0x35; s8i a8, sp, 0
    movi    a8, 0x17; s8i a8, sp, 1
    movi    a10, 0x70; mov a11, sp; movi a12, 2; call8 _xts_i2c_write
    bnez    a10, .Lxp_ina19
    movi    a10, 1; call8 hal_delay_ms
    movi    a8, 0xEF; s8i a8, sp, 0
    movi    a8, 0xC8; s8i a8, sp, 1
    movi    a10, 0x70; mov a11, sp; movi a12, 2; addi a13, sp, 4; movi a14, 3; call8 _xts_i2c_wr_rd
    bnez    a10, .Lxp_ina19
    l8ui    a8, sp, 4; slli a8, a8, 8; l8ui a9, sp, 5; or a8, a8, a9
    movi    a9, 0x083F; and a8, a8, a9
    movi    a9, 0x0807; bne a8, a9, .Lxp_ina19
    movi    a8, 0xB0; s8i a8, sp, 0
    movi    a8, 0x98; s8i a8, sp, 1
    movi    a10, 0x70; mov a11, sp; movi a12, 2; call8 _xts_i2c_write
    movi    a8, g_xs_shtc3_addr; movi a9, 0x70; s8i a9, a8, 0

.Lxp_ina19:
    /* 6. INA219 @ 0x40 (power-down 0x3998 + 4096 calib) */
    movi    a10, 0x40; movi a11, 0x00; movi a12, 0x3998; call8 _xts_wr16
    bnez    a10, .Lxp_ina26
    movi    a10, 0x40; movi a11, 0x05; movi a12, 4096; call8 _xts_wr16
    bnez    a10, .Lxp_ina26
    movi    a8, g_xs_ina219_addr; movi a9, 0x40; s8i a9, a8, 0

.Lxp_ina26:
    /* 7. INA226 @ 0x44 (probe before SHT4x/SHT3x via DIE_ID 0xFF) */
    movi    a10, 0x44; movi a11, 0xFF; mov a12, sp; call8 _xts_rd16
    bnez    a10, .Lxp_sht4x
    l16ui   a5, sp, 0
    movi    a8, 0x2260; beq a5, a8, 1f
    movi    a8, 0x2261; bne a5, a8, .Lxp_sht4x
1:  movi    a10, 0x44; movi a11, 0x00; movi a12, 0x4520; call8 _xts_wr16
    bnez    a10, .Lxp_sht4x
    movi    a10, 0x44; movi a11, 0x05; movi a12, 2097; call8 _xts_wr16
    bnez    a10, .Lxp_sht4x
    movi    a8, g_xs_ina226_addr; movi a9, 0x44; s8i a9, a8, 0
    movi    a8, g_xs_ina226_die; s16i a5, a8, 0

.Lxp_sht4x:
    /* 5. SHT4X @ 0x44..0x45 */
    movi    a8, g_xs_ina226_addr; l8ui a6, a8, 0
    movi    a5, 0x44
.Lxp_s4_lp:
    beq     a5, a6, .Lxp_s4_nx
    movi    a8, 0x89; s8i a8, sp, 0
    mov     a10, a5; mov a11, sp; movi a12, 1; call8 _xts_i2c_write
    bnez    a10, .Lxp_s4_nx
    movi    a10, 2; call8 hal_delay_ms
    mov     a10, a5; addi a11, sp, 4; movi a12, 6; call8 _xts_i2c_read
    bnez    a10, .Lxp_s4_nx
    addi    a10, sp, 4; movi a11, 1; addi a12, sp, 16; call8 mc_sensor_decode_sht3x_4x
    beqz    a10, .Lxp_s4_nx
    movi    a8, g_xs_sht4x_addr; s8i a5, a8, 0
    j       .Lxp_sht3x
.Lxp_s4_nx:
    addi    a5, a5, 1
    movi    a8, 0x46; bltu a5, a8, .Lxp_s4_lp

.Lxp_sht3x:
    /* 8. SHT3X @ 0x44..0x45 */
    movi    a8, g_xs_ina226_addr; l8ui a6, a8, 0
    movi    a8, g_xs_sht4x_addr;  l8ui a7, a8, 0
    movi    a5, 0x44
.Lxp_s3_lp:
    beq     a5, a6, .Lxp_s3_nx
    beq     a5, a7, .Lxp_s3_nx
    movi    a8, 0xF3; s8i a8, sp, 0
    movi    a8, 0x2D; s8i a8, sp, 1
    mov     a10, a5; mov a11, sp; movi a12, 2; addi a13, sp, 4; movi a14, 3; call8 _xts_i2c_wr_rd
    bnez    a10, .Lxp_s3_nx
    movi    a8, g_xs_sht3x_addr; s8i a5, a8, 0
    j       .Lxp_ds3231
.Lxp_s3_nx:
    addi    a5, a5, 1
    movi    a8, 0x46; bltu a5, a8, .Lxp_s3_lp

.Lxp_ds3231:
    /* 9. DS3231 RTC @ 0x68 */
    movi    a10, 0x68; movi a11, 0x00; mov a12, sp; movi a13, 7; call8 _xts_rd_reg
    bnez    a10, .Lxp_done
    movi    a10, 0x68; movi a11, 0x0E; addi a12, sp, 8; movi a13, 2; call8 _xts_rd_reg
    bnez    a10, .Lxp_done
    movi    a8, g_xs_ds3231_addr; movi a9, 0x68; s8i a9, a8, 0
    mov     a10, sp; l8ui a11, sp, 8; l8ui a12, sp, 9; addi a13, sp, 12
    call8   mc_sensor_decode_ds3231
    beqz    a10, .Lxp_done
    beqz    a4, .Lxp_done
    l32i    a8, sp, 12
    l32i    a9, a4, NODE_OFF_RTC_SEC
    bgeu    a9, a8, .Lxp_done
    s32i    a8, a4, NODE_OFF_RTC_SEC
.Lxp_done:
    retw.n

/* Read individual sensors -> 1=ok, 0=err */
    .align 4
    .type _xread_ahtx0, @function
_xread_ahtx0:
    /* a2 = out2 ([temp_x100, hum_x100]) */
    entry   sp, 64
    movi    a8, g_xs_aht_addr; l8ui a4, a8, 0; beqz a4, .Lxra_err
    movi    a8, 0xAC; s8i a8, sp, 0
    movi    a8, 0x33; s8i a8, sp, 1
    movi    a8, 0x00; s8i a8, sp, 2
    mov     a10, a4; mov a11, sp; movi a12, 3; call8 _xts_i2c_write
    bnez    a10, .Lxra_err
    movi    a10, 80; call8 hal_delay_ms
    mov     a10, a4; mov a11, sp; movi a12, 6; call8 _xts_i2c_read
    bnez    a10, .Lxra_err
    l8ui    a8, sp, 0; bbsi a8, 7, .Lxra_err
    /* raw_h (20-bit) -> hum_x100 = ((raw_h >> 4) * 10000) >> 16 (zero muluh!) */
    l8ui    a8, sp, 1; slli a8, a8, 8
    l8ui    a9, sp, 2; or a8, a8, a9
    movi    a9, 10000; mull a8, a8, a9; srli a8, a8, 16
    s32i    a8, a2, 4
    /* raw_t (20-bit) -> temp_x100 = (((raw_t >> 4) * 20000) >> 16) - 5000 */
    l8ui    a8, sp, 3; extui a8, a8, 0, 4; slli a8, a8, 12
    l8ui    a9, sp, 4; slli a9, a9, 4; or a8, a8, a9
    l8ui    a9, sp, 5; srli a9, a9, 4; or a8, a8, a9
    movi    a9, 20000; mull a8, a8, a9; srli a8, a8, 16
    movi    a9, -5000; add a8, a8, a9
    s32i    a8, a2, 0
    movi    a2, 1
    retw.n
.Lxra_err:
    movi    a2, 0
    retw.n

    .align 4
    .type _xread_bmx280, @function
_xread_bmx280:
    /* a2=addr, a3=tp26, a4=h7, a5=is_bme, a6=out3 -> 1=ok, 0=err */
    entry   sp, 64
    beqz    a2, .Lxrb_err
    mov     a10, a2; movi a11, 0xF4; movi a12, 0x25; call8 _xts_wr1
    bnez    a10, .Lxrb_err
    movi    a7, 10
1:  mov     a10, a2; movi a11, 0xF3; addi a12, sp, 8; movi a13, 1; call8 _xts_rd_reg
    bnez    a10, .Lxrb_err
    l8ui    a8, sp, 8; bbci a8, 3, 2f
    movi    a10, 2; call8 hal_delay_ms
    addi    a7, a7, -1; bnez a7, 1b
2:  movi    a8, 0x80; s8i a8, sp, 6
    movi    a8, 0x00; s8i a8, sp, 7
    movi    a13, 6
    beqz    a5, 3f
    movi    a13, 8
3:  mov     a10, a2; movi a11, 0xF7; mov a12, sp; call8 _xts_rd_reg
    bnez    a10, .Lxrb_err
    mov     a10, a3; mov a11, a4; mov a12, sp; mov a13, a6
    call8   mc_sensor_decode_bme280
    mov     a2, a10
    retw.n
.Lxrb_err:
    movi    a2, 0
    retw.n

    .align 4
    .type _xread_shtc3, @function
_xread_shtc3:
    entry   sp, 64
    movi    a8, g_xs_shtc3_addr; l8ui a4, a8, 0; beqz a4, .Lxrsc_err
    movi    a8, 0x35; s8i a8, sp, 0; movi a8, 0x17; s8i a8, sp, 1
    mov     a10, a4; mov a11, sp; movi a12, 2; call8 _xts_i2c_write
    bnez    a10, .Lxrsc_err
    movi    a10, 1; call8 hal_delay_ms
    movi    a8, 0x78; s8i a8, sp, 0; movi a8, 0x66; s8i a8, sp, 1
    mov     a10, a4; mov a11, sp; movi a12, 2; call8 _xts_i2c_write
    bnez    a10, .Lxrsc_err
    movi    a10, 15; call8 hal_delay_ms
    mov     a10, a4; addi a11, sp, 4; movi a12, 6; call8 _xts_i2c_read
    mov     a5, a10
    movi    a8, 0xB0; s8i a8, sp, 0; movi a8, 0x98; s8i a8, sp, 1
    mov     a10, a4; mov a11, sp; movi a12, 2; call8 _xts_i2c_write
    bnez    a5, .Lxrsc_err
    addi    a10, sp, 4; movi a11, 0; mov a12, a2
    call8   mc_sensor_decode_sht3x_4x
    mov     a2, a10
    retw.n
.Lxrsc_err:
    movi    a2, 0
    retw.n

    .align 4
    .type _xread_sht4x, @function
_xread_sht4x:
    entry   sp, 64
    movi    a8, g_xs_sht4x_addr; l8ui a4, a8, 0; beqz a4, .Lxrs4_err
    movi    a8, 0xFD; s8i a8, sp, 0
    mov     a10, a4; mov a11, sp; movi a12, 1; call8 _xts_i2c_write
    bnez    a10, .Lxrs4_err
    movi    a10, 10; call8 hal_delay_ms
    mov     a10, a4; addi a11, sp, 4; movi a12, 6; call8 _xts_i2c_read
    bnez    a10, .Lxrs4_err
    addi    a10, sp, 4; movi a11, 1; mov a12, a2
    call8   mc_sensor_decode_sht3x_4x
    mov     a2, a10
    retw.n
.Lxrs4_err:
    movi    a2, 0
    retw.n

    .align 4
    .type _xread_sht3x, @function
_xread_sht3x:
    entry   sp, 64
    movi    a8, g_xs_sht3x_addr; l8ui a4, a8, 0; beqz a4, .Lxrs3_err
    movi    a8, 0x24; s8i a8, sp, 0; movi a8, 0x00; s8i a8, sp, 1
    mov     a10, a4; mov a11, sp; movi a12, 2; call8 _xts_i2c_write
    bnez    a10, .Lxrs3_err
    movi    a10, 16; call8 hal_delay_ms
    mov     a10, a4; addi a11, sp, 4; movi a12, 6; call8 _xts_i2c_read
    bnez    a10, .Lxrs3_err
    addi    a10, sp, 4; movi a11, 0; mov a12, a2
    call8   mc_sensor_decode_sht3x_4x
    mov     a2, a10
    retw.n
.Lxrs3_err:
    movi    a2, 0
    retw.n

    .align 4
    .type _xread_ina219, @function
_xread_ina219:
    /* a2 = out3 ([bus_mv, cur_ma, pwr_mw]) */
    entry   sp, 64
    movi    a6, 0                   /* ok */
    movi    a8, g_xs_ina219_addr; l8ui a4, a8, 0; beqz a4, .Lxri19_done
    movi    a10, 0x40; movi a11, 0x05; movi a12, 4096; call8 _xts_wr16
    bnez    a10, .Lxri19_pd
    movi    a10, 0x40; movi a11, 0x00; movi a12, 0x399B; call8 _xts_wr16
    bnez    a10, .Lxri19_pd
    movi    a10, 2; call8 hal_delay_ms
    movi    a5, 4
1:  movi    a10, 0x40; movi a11, 0x02; mov a12, sp; call8 _xts_rd16
    bnez    a10, .Lxri19_pd
    l16ui   a8, sp, 0; bbsi a8, 1, 2f
    movi    a10, 1; call8 hal_delay_ms
    addi    a5, a5, -1; bnez a5, 1b
    j       .Lxri19_pd
2:  movi    a10, 0x40; movi a11, 0x04; addi a12, sp, 2; call8 _xts_rd16
    bnez    a10, .Lxri19_pd
    movi    a10, 0x40; movi a11, 0x03; addi a12, sp, 4; call8 _xts_rd16
    bnez    a10, .Lxri19_pd
    l16ui   a10, sp, 0; l16ui a11, sp, 2; l16ui a12, sp, 4; mov a13, a2
    call8   mc_sensor_decode_ina219
    mov     a6, a10
.Lxri19_pd:
    movi    a10, 0x40; movi a11, 0x00; movi a12, 0x3998; call8 _xts_wr16
.Lxri19_done:
    mov     a2, a6
    retw.n

    .align 4
    .type _xread_ina226, @function
_xread_ina226:
    /* a2 = out3 ([bus_mv, cur_ma, pwr_mw]) */
    entry   sp, 64
    movi    a6, 0
    movi    a8, g_xs_ina226_addr; l8ui a4, a8, 0; beqz a4, .Lxri26_done
    movi    a10, 0x44; movi a11, 0x05; movi a12, 2097; call8 _xts_wr16
    bnez    a10, .Lxri26_pd
    movi    a10, 0x44; movi a11, 0x00; movi a12, 0x4523; call8 _xts_wr16
    bnez    a10, .Lxri26_pd
    movi    a10, 40; call8 hal_delay_ms
    movi    a5, 4
1:  movi    a10, 0x44; movi a11, 0x06; addi a12, sp, 6; call8 _xts_rd16
    bnez    a10, .Lxri26_pd
    l16ui   a8, sp, 6; bbsi a8, 3, 2f
    movi    a10, 2; call8 hal_delay_ms
    addi    a5, a5, -1; bnez a5, 1b
    j       .Lxri26_pd
2:  movi    a10, 0x44; movi a11, 0x02; mov a12, sp; call8 _xts_rd16
    bnez    a10, .Lxri26_pd
    movi    a10, 0x44; movi a11, 0x04; addi a12, sp, 2; call8 _xts_rd16
    bnez    a10, .Lxri26_pd
    movi    a10, 0x44; movi a11, 0x03; addi a12, sp, 4; call8 _xts_rd16
    bnez    a10, .Lxri26_pd
    movi    a8, g_xs_ina226_die; l16ui a10, a8, 0
    l16ui   a11, sp, 0; l16ui a12, sp, 2; l16ui a13, sp, 4; mov a14, a2
    call8   mc_sensor_decode_ina226
    mov     a6, a10
.Lxri26_pd:
    movi    a10, 0x44; movi a11, 0x00; movi a12, 0x4520; call8 _xts_wr16
.Lxri26_done:
    mov     a2, a6
    retw.n

/* ============================================================================
 * Public API:
 *   void hal_sensors_init(NodeState *node)
 *   u32  hal_sensors_poll_lpp(u8 *lpp_buf, u32 cap, u32 pos) -> new_pos
 *   u32  hal_sensors_format_scan(u8 *out, u32 cap) -> len
 *   u32  hal_sensors_format_readings(NodeState *node, u8 *out, u32 cap) -> len
 * ============================================================================ */

    .section .text.hal_sensors_init, "ax", @progbits
    .align 4
    .global hal_sensors_init
    .type hal_sensors_init, @function
hal_sensors_init:
    entry   sp, 32
    mov     a4, a2
    call8   _xts_has_bus
    beqz    a10, .Lxhsi_done
    movi    a8, g_xs_aht_addr
    movi    a9, 0
    s8i     a9, a8, 0; s8i a9, a8, 1; s8i a9, a8, 2; s8i a9, a8, 3
    s8i     a9, a8, 4; s8i a9, a8, 5; s8i a9, a8, 6; s8i a9, a8, 7; s8i a9, a8, 8
    mov     a10, a4
    call8   _xprobe_all
    movi    a8, g_xs_inited; movi a9, 1; s32i a9, a8, 0
.Lxhsi_done:
    retw.n
    .size hal_sensors_init, .-hal_sensors_init

/* Helper: emit "[, ]ch<N> <NAME> 0x<AA>" if addr != 0 */
    .section .text.hal_sensors_format_scan, "ax", @progbits
    .align 4
    .type _xscan_emit, @function
_xscan_emit:
    /* a2=out, a3=cap, a4=pos, a5=addr, a6=name, a7=ch_ptr (word[0]=ch, word[1]=cnt) -> new_pos */
    entry   sp, 32
    beqz    a5, .Lxse_ret
    l32i    a8, a7, 4
    beqz    a8, 1f
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, .Lxs_comma; call8 _xf_puts; mov a4, a10
1:  mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, .Lxs_ch; call8 _xf_puts
    mov     a12, a10; mov a10, a2; mov a11, a3; l32i a13, a7, 0; call8 _xf_put_u32
    mov     a12, a10; mov a10, a2; mov a11, a3; movi a13, ' '; call8 _xf_putc
    mov     a12, a10; mov a10, a2; mov a11, a3; mov a13, a6; call8 _xf_puts
    mov     a12, a10; mov a10, a2; mov a11, a3; movi a13, ' '; call8 _xf_putc
    mov     a12, a10; mov a10, a2; mov a11, a3; mov a13, a5; call8 _xf_put_hex2
    mov     a4, a10
    l32i    a8, a7, 0; addi a8, a8, 1; s32i a8, a7, 0
    l32i    a8, a7, 4; addi a8, a8, 1; s32i a8, a7, 4
.Lxse_ret:
    mov     a2, a4
    retw.n

    .align 4
    .global hal_sensors_format_scan
    .type hal_sensors_format_scan, @function
hal_sensors_format_scan:
    /* a2=out, a3=cap -> len */
    entry   sp, 64                  /* sp+0: ch, sp+4: cnt, sp+8: probe_byte */
    call8   _xts_has_bus
    beqz    a10, .Lxfs_zero
    movi    a10, 0
    call8   hal_sensors_init

    movi    a8, 2; s32i a8, sp, 0
    movi    a8, 0; s32i a8, sp, 4
    movi    a4, 0                   /* pos */
    movi    a5, g_xs_aht_addr

    mov a10, a2; mov a11, a3; mov a12, a4; l8ui a13, a5, 0; movi a14, .Lxs_aht;    mov a15, sp; call8 _xscan_emit; mov a4, a10
    mov a10, a2; mov a11, a3; mov a12, a4; l8ui a13, a5, 1; movi a14, .Lxs_bme;    mov a15, sp; call8 _xscan_emit; mov a4, a10
    mov a10, a2; mov a11, a3; mov a12, a4; l8ui a13, a5, 2; movi a14, .Lxs_bmp;    mov a15, sp; call8 _xscan_emit; mov a4, a10
    mov a10, a2; mov a11, a3; mov a12, a4; l8ui a13, a5, 3; movi a14, .Lxs_shtc3;  mov a15, sp; call8 _xscan_emit; mov a4, a10
    mov a10, a2; mov a11, a3; mov a12, a4; l8ui a13, a5, 4; movi a14, .Lxs_sht4x;  mov a15, sp; call8 _xscan_emit; mov a4, a10
    mov a10, a2; mov a11, a3; mov a12, a4; l8ui a13, a5, 5; movi a14, .Lxs_ina219; mov a15, sp; call8 _xscan_emit; mov a4, a10
    mov a10, a2; mov a11, a3; mov a12, a4; l8ui a13, a5, 6; movi a14, .Lxs_ina226; mov a15, sp; call8 _xscan_emit; mov a4, a10
    mov a10, a2; mov a11, a3; mov a12, a4; l8ui a13, a5, 7; movi a14, .Lxs_sht3x;  mov a15, sp; call8 _xscan_emit; mov a4, a10

    /* DS3231 RTC */
    l8ui    a6, a5, 8
    beqz    a6, .Lxfs_unk
    l32i    a8, sp, 4; beqz a8, 1f
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, .Lxs_comma; call8 _xf_puts; mov a4, a10
1:  mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, .Lxs_rtc; call8 _xf_puts
    mov     a12, a10; mov a10, a2; mov a11, a3; mov a13, a6; call8 _xf_put_hex2; mov a4, a10
    l32i    a8, sp, 4; addi a8, a8, 1; s32i a8, sp, 4

.Lxfs_unk:
    /* Scan 0x08..0x77 (skipping OLED 0x3C so active display isn't disturbed) */
    movi    a6, 0x08
    movi    a7, 0                   /* unk_cnt */
    movi    a8, 0; s8i a8, sp, 8
.Lxfs_lp:
    movi    a8, 0x3C; beq a6, a8, .Lxfs_nx
    mov     a10, a6; addi a11, sp, 8; movi a12, 1; call8 _xts_i2c_write
    bnez    a10, .Lxfs_nx
    /* Check if taken */
    movi    a8, 0
2:  add     a9, a5, a8; l8ui a9, a9, 0; beq a9, a6, .Lxfs_nx
    addi    a8, a8, 1; movi a9, 9; bltu a8, a9, 2b
    bnez    a7, 3f
    l32i    a8, sp, 4; beqz a8, 4f
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, .Lxs_comma; call8 _xf_puts; mov a4, a10
4:  mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, .Lxs_unk; call8 _xf_puts; mov a4, a10
    j       5f
3:  mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, ' '; call8 _xf_putc; mov a4, a10
5:  mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a6; call8 _xf_put_hex2; mov a4, a10
    addi    a7, a7, 1
    l32i    a8, sp, 4; addi a8, a8, 1; s32i a8, sp, 4
.Lxfs_nx:
    addi    a6, a6, 1
    movi    a8, 0x78; bltu a6, a8, .Lxfs_lp

    l32i    a8, sp, 4
    bnez    a8, .Lxfs_ret
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, .Lxs_none; call8 _xf_puts; mov a4, a10
.Lxfs_ret:
    mov     a2, a4
    retw.n
.Lxfs_zero:
    movi    a2, 0
    retw.n
    .size hal_sensors_format_scan, .-hal_sensors_format_scan

/* u32 hal_sensors_poll_lpp(u8 *lpp_buf=a2, u32 cap=a3, u32 pos=a4) -> new_pos */
    .section .text.hal_sensors_poll_lpp, "ax", @progbits
    .align 4
    .global hal_sensors_poll_lpp
    .type hal_sensors_poll_lpp, @function
hal_sensors_poll_lpp:
    entry   sp, 64                  /* sp+0..15: reading scratch */
    movi    a8, g_xs_inited; l32i a8, a8, 0; beqz a8, .Lxpl_done
    mov     a5, a4                  /* pos */
    movi    a6, 2                   /* ch */

    /* 1. AHTX0 */
    movi    a8, g_xs_aht_addr; l8ui a8, a8, 0; beqz a8, .Lxpl_bme
    mov     a10, sp; call8 _xread_ahtx0; beqz a10, 1f
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_temp; mov a5, a10
    l32i    a10, sp, 4; addi a10, a10, 25; movi a11, 50; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_hum; mov a5, a10
1:  addi    a6, a6, 1

.Lxpl_bme:
    movi    a8, g_xs_bme_addr; l8ui a10, a8, 0; beqz a10, .Lxpl_bmp
    movi    a11, g_xs_bme_tp26; movi a12, g_xs_bme_h7; movi a13, 1; mov a14, sp; call8 _xread_bmx280; beqz a10, 1f
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_temp; mov a5, a10
    l32i    a10, sp, 4; movi a11, 10; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_baro; mov a5, a10
    l32i    a10, sp, 8; addi a10, a10, 25; movi a11, 50; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_hum; mov a5, a10
1:  addi    a6, a6, 1

.Lxpl_bmp:
    movi    a8, g_xs_bmp_addr; l8ui a10, a8, 0; beqz a10, .Lxpl_shtc3
    movi    a11, g_xs_bmp_tp26; movi a12, g_xs_bmp_h7; movi a13, 0; mov a14, sp; call8 _xread_bmx280; beqz a10, 1f
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_temp; mov a5, a10
    l32i    a10, sp, 4; movi a11, 10; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_baro; mov a5, a10
1:  addi    a6, a6, 1

.Lxpl_shtc3:
    movi    a8, g_xs_shtc3_addr; l8ui a8, a8, 0; beqz a8, .Lxpl_sht4x
    mov     a10, sp; call8 _xread_shtc3; beqz a10, 1f
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_temp; mov a5, a10
    l32i    a10, sp, 4; addi a10, a10, 25; movi a11, 50; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_hum; mov a5, a10
1:  addi    a6, a6, 1

.Lxpl_sht4x:
    movi    a8, g_xs_sht4x_addr; l8ui a8, a8, 0; beqz a8, .Lxpl_ina19
    mov     a10, sp; call8 _xread_sht4x; beqz a10, 1f
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_temp; mov a5, a10
    l32i    a10, sp, 4; addi a10, a10, 25; movi a11, 50; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_hum; mov a5, a10
1:  addi    a6, a6, 1

.Lxpl_ina19:
    movi    a8, g_xs_ina219_addr; l8ui a8, a8, 0; beqz a8, .Lxpl_ina26
    mov     a10, sp; call8 _xread_ina219; beqz a10, 1f
    l32i    a10, sp, 0; movi a11, 10; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_volt; mov a5, a10
    l32i    a14, sp, 4; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_curr; mov a5, a10
    l32i    a10, sp, 8; movi a11, 1000; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_power; mov a5, a10
1:  addi    a6, a6, 1

.Lxpl_ina26:
    movi    a8, g_xs_ina226_addr; l8ui a8, a8, 0; beqz a8, .Lxpl_sht3x
    mov     a10, sp; call8 _xread_ina226; beqz a10, 1f
    l32i    a10, sp, 0; movi a11, 10; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_volt; mov a5, a10
    l32i    a14, sp, 4; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_curr; mov a5, a10
    l32i    a10, sp, 8; movi a11, 1000; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_power; mov a5, a10
1:  addi    a6, a6, 1

.Lxpl_sht3x:
    movi    a8, g_xs_sht3x_addr; l8ui a8, a8, 0; beqz a8, .Lxpl_ret
    mov     a10, sp; call8 _xread_sht3x; beqz a10, .Lxpl_ret
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_temp; mov a5, a10
    l32i    a10, sp, 4; addi a10, a10, 25; movi a11, 50; call8 xt_udiv32
    mov     a14, a10; mov a10, a2; mov a11, a5; mov a12, a3; mov a13, a6; call8 mc_lpp_add_hum; mov a5, a10
.Lxpl_ret:
    mov     a2, a5
    retw.n
.Lxpl_done:
    mov     a2, a4
    retw.n
    .size hal_sensors_poll_lpp, .-hal_sensors_poll_lpp

/* u32 hal_sensors_format_readings(NodeState *node=a2, u8 *out=a3, u32 cap=a4) -> len */
    .section .text.hal_sensors_format_readings, "ax", @progbits
    .align 4
    .global hal_sensors_format_readings
    .type hal_sensors_format_readings, @function
hal_sensors_format_readings:
    entry   sp, 64                  /* sp+0..15: reading scratch */
    movi    a5, 0                   /* pos */
    movi    a6, 2                   /* ch */

    /* ch1: battery + MCU temp */
    mov     a10, a3; mov a11, a4; mov a12, a5; movi a13, .Lxs_ch1; call8 _xf_puts; mov a5, a10
    movi    a13, 0
    beqz    a2, 1f
    l16ui   a13, a2, NODE_OFF_BATT_MV
1:  movi    a8, hal_read_batt_mv; beqz a8, 2f
    callx8  a8; mov a13, a10
    beqz    a2, 2f; s16i a13, a2, NODE_OFF_BATT_MV
2:  mov     a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_mv; call8 _xf_puts; mov a5, a10

    movi    a8, hal_read_temp_dC; beqz a8, 3f
    callx8  a8
    movi    a9, MC_TEMP_INVALID; beq a10, a9, 3f
    mov     a7, a10
    mov     a10, a3; mov a11, a4; mov a12, a5; movi a13, .Lxs_mcu; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; mov a13, a7; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, 'C'; call8 _xf_putc; mov a5, a10
3:
    movi    a8, g_xs_inited; l32i a8, a8, 0; beqz a8, .Lxfr_done

    /* AHTX0 */
    movi    a8, g_xs_aht_addr; l8ui a8, a8, 0; beqz a8, .Lxfr_bme
    mov     a10, sp; call8 _xread_ahtx0; beqz a10, 4f
    mov     a10, a3; mov a11, a4; mov a12, a5; movi a13, .Lxs_sep_ch; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; mov a13, a6; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, ' '; call8 _xf_putc
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_aht; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_col; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_c_sp; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 4; movi a11, 10; call8 xt_udiv32
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, '%'; call8 _xf_putc; mov a5, a10
4:  addi    a6, a6, 1

.Lxfr_bme:
    movi    a8, g_xs_bme_addr; l8ui a10, a8, 0; beqz a10, .Lxfr_bmp
    movi    a11, g_xs_bme_tp26; movi a12, g_xs_bme_h7; movi a13, 1; mov a14, sp; call8 _xread_bmx280; beqz a10, 4f
    mov     a10, a3; mov a11, a4; mov a12, a5; movi a13, .Lxs_sep_ch; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; mov a13, a6; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, ' '; call8 _xf_putc
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_bme; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_col; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_c_sp; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 4; movi a11, 10; call8 xt_udiv32
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_hpa_sp; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 8; movi a11, 10; call8 xt_udiv32
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, '%'; call8 _xf_putc; mov a5, a10
4:  addi    a6, a6, 1

.Lxfr_bmp:
    movi    a8, g_xs_bmp_addr; l8ui a10, a8, 0; beqz a10, .Lxfr_shtc3
    movi    a11, g_xs_bmp_tp26; movi a12, g_xs_bmp_h7; movi a13, 0; mov a14, sp; call8 _xread_bmx280; beqz a10, 4f
    mov     a10, a3; mov a11, a4; mov a12, a5; movi a13, .Lxs_sep_ch; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; mov a13, a6; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, ' '; call8 _xf_putc
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_bmp; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_col; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_c_sp; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 4; movi a11, 10; call8 xt_udiv32
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_hpa; call8 _xf_puts; mov a5, a10
4:  addi    a6, a6, 1

.Lxfr_shtc3:
    movi    a8, g_xs_shtc3_addr; l8ui a8, a8, 0; beqz a8, .Lxfr_sht4x
    mov     a10, sp; call8 _xread_shtc3; beqz a10, 4f
    mov     a10, a3; mov a11, a4; mov a12, a5; movi a13, .Lxs_sep_ch; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; mov a13, a6; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, ' '; call8 _xf_putc
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_shtc3; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_col; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_c_sp; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 4; movi a11, 10; call8 xt_udiv32
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, '%'; call8 _xf_putc; mov a5, a10
4:  addi    a6, a6, 1

.Lxfr_sht4x:
    movi    a8, g_xs_sht4x_addr; l8ui a8, a8, 0; beqz a8, .Lxfr_ina19
    mov     a10, sp; call8 _xread_sht4x; beqz a10, 4f
    mov     a10, a3; mov a11, a4; mov a12, a5; movi a13, .Lxs_sep_ch; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; mov a13, a6; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, ' '; call8 _xf_putc
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_sht4x; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_col; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_c_sp; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 4; movi a11, 10; call8 xt_udiv32
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, '%'; call8 _xf_putc; mov a5, a10
4:  addi    a6, a6, 1

.Lxfr_ina19:
    movi    a8, g_xs_ina219_addr; l8ui a8, a8, 0; beqz a8, .Lxfr_ina26
    mov     a10, sp; call8 _xread_ina219; beqz a10, 4f
    mov     a10, a3; mov a11, a4; mov a12, a5; movi a13, .Lxs_sep_ch; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; mov a13, a6; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, ' '; call8 _xf_putc
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_ina219; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_col; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 0; movi a11, 10; call8 xt_udiv32
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_hund
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_v_sp; call8 _xf_puts; mov a5, a10
    l32i    a13, sp, 4; movi a8, 10; mull a13, a13, a8
    mov     a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_ma_sp; call8 _xf_puts; mov a5, a10
    l32i    a13, sp, 8; bgez a13, 5f; neg a13, a13
5:  mov     a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_mw; call8 _xf_puts; mov a5, a10
4:  addi    a6, a6, 1

.Lxfr_ina26:
    movi    a8, g_xs_ina226_addr; l8ui a8, a8, 0; beqz a8, .Lxfr_sht3x
    mov     a10, sp; call8 _xread_ina226; beqz a10, 4f
    mov     a10, a3; mov a11, a4; mov a12, a5; movi a13, .Lxs_sep_ch; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; mov a13, a6; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, ' '; call8 _xf_putc
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_ina226; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_col; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 0; movi a11, 10; call8 xt_udiv32
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_hund
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_v_sp; call8 _xf_puts; mov a5, a10
    l32i    a13, sp, 4; movi a8, 10; mull a13, a13, a8
    mov     a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_ma_sp; call8 _xf_puts; mov a5, a10
    l32i    a13, sp, 8; bgez a13, 5f; neg a13, a13
5:  mov     a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_mw; call8 _xf_puts; mov a5, a10
4:  addi    a6, a6, 1

.Lxfr_sht3x:
    movi    a8, g_xs_sht3x_addr; l8ui a8, a8, 0; beqz a8, .Lxfr_done
    mov     a10, sp; call8 _xread_sht3x; beqz a10, .Lxfr_done
    mov     a10, a3; mov a11, a4; mov a12, a5; movi a13, .Lxs_sep_ch; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; mov a13, a6; call8 _xf_put_u32
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, ' '; call8 _xf_putc
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_sht3x; call8 _xf_puts
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_col; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 0; movi a11, 10; call8 _xts_sdiv
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, .Lxs_c_sp; call8 _xf_puts; mov a5, a10
    l32i    a10, sp, 4; movi a11, 10; call8 xt_udiv32
    mov     a13, a10; mov a10, a3; mov a11, a4; mov a12, a5; call8 _xf_put_tenths
    mov     a12, a10; mov a10, a3; mov a11, a4; movi a13, '%'; call8 _xf_putc; mov a5, a10

.Lxfr_done:
    mov     a2, a5
    retw.n
    .size hal_sensors_format_readings, .-hal_sensors_format_readings
