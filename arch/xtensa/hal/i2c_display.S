/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — ESP32-S3 Display HAL
 * Supports BOTH:
 *   - I2C0 (0x60013000) SSD1306 128x64 OLED (Heltec V4, Heltec V3, T3-S3)
 *   - SPI SSD1682 250x122 e-paper (Heltec Wireless Paper)
 * Windowed ABI, dc232b + ESP32-S3 compatible.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

.equ I2C0_BASE,                 0x60013000
.equ I2C_SCL_LOW_OFF,           0x00
.equ I2C_CTR_OFF,               0x04
.equ I2C_SR_OFF,                0x08
.equ I2C_FIFO_CONF_OFF,         0x18
.equ I2C_DATA_OFF,              0x1C
.equ I2C_INT_RAW_OFF,           0x20
.equ I2C_INT_CLR_OFF,           0x24
.equ I2C_SDA_HOLD_OFF,          0x30
.equ I2C_SDA_SAMPLE_OFF,        0x34
.equ I2C_SCL_HIGH_OFF,          0x38
.equ I2C_SCL_START_OFF,         0x40
.equ I2C_SCL_RSTART_OFF,        0x44
.equ I2C_SCL_STOP_HOLD_OFF,     0x48
.equ I2C_SCL_STOP_SETUP_OFF,    0x4C
.equ I2C_COMD0_OFF,             0x58
.equ I2C_COMD1_OFF,             0x5C
.equ I2C_COMD2_OFF,             0x60

.equ GPIO_BASE,                 0x60004000
.equ IO_MUX_BASE,               0x60009000
.equ SYSTEM_BASE,               0x600C0000
.equ SIG_I2C0_SCL,              89
.equ SIG_I2C0_SDA,              90

.equ SSD1306_I2C_ADDR_W,        0x78    /* 0x3C << 1 */

.equ BCFG_OFF_DISPLAY_TYPE,     2
.equ BCFG_OFF_DISP_SDA,         19
.equ BCFG_OFF_DISP_SCL,         20
.equ BCFG_OFF_DISP_RST,         21
.equ BCFG_OFF_DISP_CS,          22
.equ BCFG_OFF_DISP_DC,          23
.equ BCFG_OFF_DISP_BUSY,        24

    .section .rodata
    .align 4
/* FIX #20: Keep Display OFF (0xAE) during init; clear GDDRAM BEFORE Display ON (0xAF)! */
.Lssd1306_init_seq:
    .byte 0xAE                      /* Display OFF */
    .byte 0xD5, 0x80                /* Clock divide */
    .byte 0xA8, 0x3F                /* Multiplex 1/64 */
    .byte 0xD3, 0x00                /* Display offset 0 */
    .byte 0x40                      /* Start line 0 */
    .byte 0x8D, 0x14                /* Internal charge pump ON */
    .byte 0x20, 0x00                /* Horizontal addressing mode */
    .byte 0xA1                      /* Segment remap */
    .byte 0xC8                      /* COM scan dec */
    .byte 0xDA, 0x12                /* COM pins 128x64 */
    .byte 0x81, 0xCF                /* Contrast 0xCF */
    .byte 0xD9, 0xF1                /* Pre-charge 0xF1 */
    .byte 0xDB, 0x40                /* VCOMH deselect */
    .byte 0xA4                      /* Resume RAM display */
    .byte 0xA6                      /* Normal display */
.equ SSD1306_INIT_LEN, 24

.Lssd1306_full_win:
    .byte 0x21, 0x00, 0x7F          /* Column addr 0..127 */
    .byte 0x22, 0x00, 0x07          /* Page addr 0..7 */
.Lssd1306_disp_on:
    .byte 0xAF                      /* Display ON (sent AFTER GDDRAM clear!) */
.Lssd1306_zero16:
    .byte 0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0

    .text

/* ----------------------------------------------------------------------------
 * Internal helper: I2C0 master send buffer (a2 = i2c_addr_w, a3 = ctrl_byte,
 *                  a4 = data_ptr, a5 = len <= 28)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type i2c0_send_block, @function
i2c0_send_block:
    entry   sp, 16
    movi    a6, I2C0_BASE

    /* Reset TX FIFO */
    l32i    a8, a6, I2C_FIFO_CONF_OFF
    movi    a9, (1 << 13)           /* TX_FIFO_RST */
    or      a8, a8, a9
    s32i    a8, a6, I2C_FIFO_CONF_OFF
    movi    a10, -1
    xor     a9, a9, a10
    and     a8, a8, a9
    s32i    a8, a6, I2C_FIFO_CONF_OFF

    /* Push addr_w, ctrl_byte, and len data bytes */
    s32i    a2, a6, I2C_DATA_OFF
    s32i    a3, a6, I2C_DATA_OFF
    mov     a8, a4
    mov     a9, a5
.Li2c_push:
    beqz    a9, .Li2c_cmd
    l8ui    a10, a8, 0
    s32i    a10, a6, I2C_DATA_OFF
    addi    a8, a8, 1
    addi    a9, a9, -1
    j       .Li2c_push

.Li2c_cmd:
    /* COMD0 = RSTART (0x0000), COMD1 = WRITE (opcode 1<<11) | ACK_CHECK_EN (1<<8) | (len+2), COMD2 = STOP (3<<11) */
    movi    a8, 0x0000              /* RSTART */
    s32i    a8, a6, I2C_COMD0_OFF
    addi    a8, a5, 2               /* byte_num */
    movi    a9, (1 << 11) | (1 << 8)
    or      a8, a8, a9
    s32i    a8, a6, I2C_COMD1_OFF
    movi    a8, (3 << 11)           /* STOP */
    s32i    a8, a6, I2C_COMD2_OFF

    movi    a8, -1
    s32i    a8, a6, I2C_INT_CLR_OFF

    /* Start I2C0 master transaction: TRANS_START (bit 5) | CONF_UPGATE (bit 11) */
    l32i    a8, a6, I2C_CTR_OFF
    movi    a9, (1 << 5) | (1 << 11)
    or      a8, a8, a9
    s32i    a8, a6, I2C_CTR_OFF
    memw

    /* Bounded poll for TRANS_COMPLETE_INT (bit 7) or NACK (bit 10) */
    movi    a9, 20000
.Li2c_wait:
    l32i    a8, a6, I2C_INT_RAW_OFF
    movi    a10, (1 << 7) | (1 << 10)
    and     a8, a8, a10
    bnez    a8, .Li2c_done
    addi    a9, a9, -1
    bnez    a9, .Li2c_wait

.Li2c_done:
    retw.n
    .size i2c0_send_block, .-i2c0_send_block


/* ----------------------------------------------------------------------------
 * Internal helper: SSD1682 3-wire/4-wire bit-banged SPI byte (a2 = byte)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type epd_spi_byte, @function
epd_spi_byte:
    entry   sp, 32
    movi    a4, g_board_cfg
    l8ui    a5, a4, BCFG_OFF_DISP_SCL   /* SCK = GPIO3 */
    l8ui    a6, a4, BCFG_OFF_DISP_SDA   /* MOSI = GPIO2 */
    movi    a7, 8
.Lepd_bit:
    mov     a10, a5
    movi    a11, 0
    call8   hal_gpio_write
    extui   a11, a2, 7, 1
    slli    a2, a2, 1
    mov     a10, a6
    call8   hal_gpio_write
    mov     a10, a5
    movi    a11, 1
    call8   hal_gpio_write
    addi    a7, a7, -1
    bnez    a7, .Lepd_bit
    mov     a10, a5
    movi    a11, 0
    call8   hal_gpio_write
    retw.n
    .size epd_spi_byte, .-epd_spi_byte

/* Helper: epd_cmd(a2 = cmd) */
    .align 4
    .type epd_cmd, @function
epd_cmd:
    entry   sp, 32
    movi    a4, g_board_cfg
    l8ui    a10, a4, BCFG_OFF_DISP_DC
    movi    a11, 0
    call8   hal_gpio_write
    l8ui    a10, a4, BCFG_OFF_DISP_CS
    movi    a11, 0
    call8   hal_gpio_write
    mov     a10, a2
    call8   epd_spi_byte
    l8ui    a10, a4, BCFG_OFF_DISP_CS
    movi    a11, 1
    call8   hal_gpio_write
    retw.n
    .size epd_cmd, .-epd_cmd

/* Helper: epd_data(a2 = byte) */
    .align 4
    .type epd_data, @function
epd_data:
    entry   sp, 32
    movi    a4, g_board_cfg
    l8ui    a10, a4, BCFG_OFF_DISP_DC
    movi    a11, 1
    call8   hal_gpio_write
    l8ui    a10, a4, BCFG_OFF_DISP_CS
    movi    a11, 0
    call8   hal_gpio_write
    mov     a10, a2
    call8   epd_spi_byte
    l8ui    a10, a4, BCFG_OFF_DISP_CS
    movi    a11, 1
    call8   hal_gpio_write
    retw.n
    .size epd_data, .-epd_data


/* ----------------------------------------------------------------------------
 * void hal_display_init(void)
 *   Initializes SSD1306 OLED (display_type=1) or SSD1682 e-paper (display_type=2).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_display_init
    .type hal_display_init, @function
hal_display_init:
    entry   sp, 32
    movi    a4, g_xt_disp_hash
    movi    a5, 0
    s32i    a5, a4, 0
    movi    a4, g_board_cfg
    l8ui    a5, a4, BCFG_OFF_DISPLAY_TYPE
    beqz    a5, .Ldisp_done
    movi    a8, 2
    beq     a5, a8, .Ldisp_epd_init

    /* === SSD1306 OLED over I2C0 (0x60013000) === */
    /* Hardware reset pulse on pin_disp_rst (GPIO21) */
    l8ui    a6, a4, BCFG_OFF_DISP_RST
    mov     a10, a6
    movi    a11, 0
    call8   hal_gpio_write
    mov     a10, a6
    call8   hal_gpio_set_output
    movi    a10, 2
    call8   hal_delay_ms
    mov     a10, a6
    movi    a11, 1
    call8   hal_gpio_write
    movi    a10, 5
    call8   hal_delay_ms

    /* Enable I2C0 clock in SYSTEM_PERIP_CLK_EN0 (bit 7) */
    movi    a5, SYSTEM_BASE
    l32i    a8, a5, 0x18
    movi    a9, (1 << 7)
    or      a8, a8, a9
    s32i    a8, a5, 0x18
    l32i    a8, a5, 0x20
    movi    a10, -1
    xor     a9, a9, a10
    and     a8, a8, a9
    s32i    a8, a5, 0x20
    memw

    /* Route I2C0 SCL & SDA via GPIO Matrix (open-drain + internal pullup) */
    l8ui    a6, a4, BCFG_OFF_DISP_SCL
    l8ui    a7, a4, BCFG_OFF_DISP_SDA

    /* Configure IO_MUX for SCL and SDA: GPIO + IE + WPU (0x1300) */
    movi    a8, IO_MUX_BASE + 4
    addx4   a9, a6, a8
    movi    a10, 0x1300
    s32i    a10, a9, 0
    addx4   a9, a7, a8
    s32i    a10, a9, 0

    /* Open-drain bit (bit 2) in GPIO_PINn_REG (GPIO_BASE + 0x74 + 4*pin) */
    movi    a8, GPIO_BASE + 0x74
    addx4   a9, a6, a8
    movi    a10, 4
    s32i    a10, a9, 0
    addx4   a9, a7, a8
    s32i    a10, a9, 0

    /* GPIO_FUNC_OUT_SEL & IN_SEL for I2C0 SCL (89) and SDA (90) */
    movi    a8, GPIO_BASE + 0x0554
    addx4   a9, a6, a8
    movi    a10, SIG_I2C0_SCL
    s32i    a10, a9, 0
    addx4   a9, a7, a8
    movi    a10, SIG_I2C0_SDA
    s32i    a10, a9, 0

    movi    a8, GPIO_BASE + 0x0154 + (SIG_I2C0_SCL * 4)
    movi    a10, (1 << 6)
    or      a10, a10, a6
    s32i    a10, a8, 0
    movi    a8, GPIO_BASE + 0x0154 + (SIG_I2C0_SDA * 4)
    movi    a10, (1 << 6)
    or      a10, a10, a7
    s32i    a10, a8, 0

    /* Configure I2C0 master @ ~400 kHz (40 MHz XTAL -> half-period 50) */
    movi    a5, I2C0_BASE
    movi    a8, 0x00000013          /* MS_MODE(4) | SCL_FORCE_OUT(1) | SDA_FORCE_OUT(0) */
    s32i    a8, a5, I2C_CTR_OFF
    movi    a8, 50
    s32i    a8, a5, I2C_SCL_LOW_OFF
    s32i    a8, a5, I2C_SCL_HIGH_OFF
    movi    a8, 25
    s32i    a8, a5, I2C_SDA_HOLD_OFF
    s32i    a8, a5, I2C_SDA_SAMPLE_OFF
    s32i    a8, a5, I2C_SCL_START_OFF
    s32i    a8, a5, I2C_SCL_RSTART_OFF
    s32i    a8, a5, I2C_SCL_STOP_HOLD_OFF
    s32i    a8, a5, I2C_SCL_STOP_SETUP_OFF
    movi    a8, (1 << 11)           /* CONF_UPGATE */
    l32i    a9, a5, I2C_CTR_OFF
    or      a9, a9, a8
    s32i    a9, a5, I2C_CTR_OFF
    memw

    /* Send SSD1306 init sequence with display OFF (24 bytes, ctrl=0x00) */
    movi    a10, SSD1306_I2C_ADDR_W
    movi    a11, 0x00               /* Co=0, D/C#=0 (command stream) */
    movi    a12, .Lssd1306_init_seq
    movi    a13, SSD1306_INIT_LEN
    call8   i2c0_send_block

    /* FIX #20: Set full 128x64 GDDRAM window & zero all 1024 bytes while display is OFF */
    movi    a10, SSD1306_I2C_ADDR_W
    movi    a11, 0x00
    movi    a12, .Lssd1306_full_win
    movi    a13, 6
    call8   i2c0_send_block

    movi    a5, 64                  /* 64 * 16 = 1024 bytes */
.Lssd_clr_ram:
    movi    a10, SSD1306_I2C_ADDR_W
    movi    a11, 0x40               /* Co=0, D/C#=1 (GDDRAM data) */
    movi    a12, .Lssd1306_zero16
    movi    a13, 16
    call8   i2c0_send_block
    addi    a5, a5, -1
    bnez    a5, .Lssd_clr_ram

    /* Leave Display OFF (0xAE, g_xt_disp_state = 1 INITED_DARK) until first hal_display_blit_1bit */
    movi    a4, g_xt_disp_state
    movi    a5, 1
    s32i    a5, a4, 0
    retw.n

    /* === SSD1682 250x122 E-Paper (Heltec Wireless Paper) === */
.Ldisp_epd_init:
    l8ui    a10, a4, BCFG_OFF_DISP_CS
    movi    a11, 1
    call8   hal_gpio_write
    l8ui    a10, a4, BCFG_OFF_DISP_CS
    call8   hal_gpio_set_output

    l8ui    a10, a4, BCFG_OFF_DISP_DC
    call8   hal_gpio_set_output
    l8ui    a10, a4, BCFG_OFF_DISP_SCL
    call8   hal_gpio_set_output
    l8ui    a10, a4, BCFG_OFF_DISP_SDA
    call8   hal_gpio_set_output
    l8ui    a10, a4, BCFG_OFF_DISP_BUSY
    movi    a11, 0
    call8   hal_gpio_set_input

    /* Hardware reset pulse */
    l8ui    a6, a4, BCFG_OFF_DISP_RST
    mov     a10, a6
    movi    a11, 0
    call8   hal_gpio_write
    mov     a10, a6
    call8   hal_gpio_set_output
    movi    a10, 10
    call8   hal_delay_ms
    mov     a10, a6
    movi    a11, 1
    call8   hal_gpio_write
    movi    a10, 10
    call8   hal_delay_ms

    /* SSD1682 software reset + 250-gate setup (from heltec/paper/src/epaper.rs) */
    movi    a10, 0x12               /* SWRESET */
    call8   epd_cmd
    movi    a10, 10
    call8   hal_delay_ms
    movi    a10, 0x01               /* Driver output control: 249 (250 rows) */
    call8   epd_cmd
    movi    a10, 249
    call8   epd_data
    movi    a10, 0x00
    call8   epd_data
    movi    a10, 0x18               /* Internal temperature sensor */
    call8   epd_cmd
    movi    a10, 0x80
    call8   epd_data
    movi    a10, 0x11               /* Data entry mode: X+, Y+ */
    call8   epd_cmd
    movi    a10, 0x03
    call8   epd_data
    movi    a10, 0x3C               /* Border waveform */
    call8   epd_cmd
    movi    a10, 0x01
    call8   epd_data
    movi    a4, g_xt_disp_state
    movi    a5, 1
    s32i    a5, a4, 0

.Ldisp_done:
    retw.n
    .size hal_display_init, .-hal_display_init


/* ----------------------------------------------------------------------------
 * void hal_display_blit_1bit(const u8 *fb1024)
 *   Streams full 128x64 1-bit framebuffer to SSD1306 I2C0 GDDRAM (64 x 16B)
 *   or to SSD1682 250x122 SPI e-paper RAM (0x24, 1=white, 0=black).
 * ---------------------------------------------------------------------------- */
    .bss
    .align 4
g_xt_disp_ui:    .space 48
g_xt_disp_fb:    .space 1024
g_xt_disp_state: .space 4
g_xt_disp_hash:  .space 4

    .text
    .align 4
    .global hal_display_blit_1bit
    .type hal_display_blit_1bit, @function
hal_display_blit_1bit:
    entry   sp, 48
    bnez    a2, 1f
    call8   hal_display_off
    retw.n
1:  movi    a4, g_board_cfg
    l8ui    a5, a4, BCFG_OFF_DISPLAY_TYPE
    beqz    a5, .Ldb_done

    /* Wake & re-init display controller if previously turned off (g_xt_disp_state == 0) */
    movi    a6, g_xt_disp_state
    l32i    a7, a6, 0
    bnez    a7, 2f
    call8   hal_display_init
    movi    a4, g_board_cfg
    l8ui    a5, a4, BCFG_OFF_DISPLAY_TYPE
2:
    /* DJB2 hash over 1024B fb: skip I2C/E-Paper refresh when already lit & unchanged */
    movi    a8, 5381
    mov     a6, a2
    movi    a7, 1024
3:  l8ui    a9, a6, 0
    slli    a10, a8, 5
    add     a8, a10, a8
    xor     a8, a8, a9
    addi    a6, a6, 1
    addi    a7, a7, -1
    bnez    a7, 3b
    movi    a9, 1
    or      a8, a8, a9

    movi    a6, g_xt_disp_state
    l32i    a7, a6, 0
    movi    a9, g_xt_disp_hash
    movi    a10, 2
    bne     a7, a10, 4f
    l32i    a7, a9, 0
    beq     a7, a8, .Ldb_done
4:  s32i    a8, a9, 0

    movi    a8, 2
    beq     a5, a8, .Ldb_epd

    /* === SSD1306 128x64 OLED: set full window & stream 64 x 16B === */
    movi    a10, SSD1306_I2C_ADDR_W
    movi    a11, 0x00
    movi    a12, .Lssd1306_full_win
    movi    a13, 6
    call8   i2c0_send_block

    mov     a6, a2                  /* cur ptr */
    movi    a7, 64                  /* 64 blocks of 16 bytes = 1024 bytes */
.Ldb_oled_lp:
    movi    a10, SSD1306_I2C_ADDR_W
    movi    a11, 0x40
    mov     a12, a6
    movi    a13, 16
    call8   i2c0_send_block
    addi    a6, a6, 16
    addi    a7, a7, -1
    bnez    a7, .Ldb_oled_lp

    movi    a6, g_xt_disp_state
    l32i    a7, a6, 0
    movi    a8, 2
    beq     a7, a8, .Ldb_done
    movi    a10, SSD1306_I2C_ADDR_W
    movi    a11, 0x00
    movi    a12, .Lssd1306_disp_on
    movi    a13, 1
    call8   i2c0_send_block
    s32i    a8, a6, 0
    retw.n

.Ldb_epd:
    /* === SSD1682 250x122 E-Paper: set RAM window + stream 250 x 16B + refresh === */
    movi    a10, 0x44; call8 epd_cmd
    movi    a10, 0x00; call8 epd_data
    movi    a10, 0x0F; call8 epd_data
    movi    a10, 0x45; call8 epd_cmd
    movi    a10, 0x00; call8 epd_data
    movi    a10, 0x00; call8 epd_data
    movi    a10, 249;  call8 epd_data
    movi    a10, 0x00; call8 epd_data
    movi    a10, 0x4E; call8 epd_cmd
    movi    a10, 0x00; call8 epd_data
    movi    a10, 0x4F; call8 epd_cmd
    movi    a10, 0x00; call8 epd_data
    movi    a10, 0x00; call8 epd_data

    movi    a10, 0x24; call8 epd_cmd
    /* Stream 250 gate rows (x_epd = 0..249 -> center 128px at gates 61..188,
     * 16 bytes per gate across 122px height, white=0xFF, ink=0) */
    movi    a6, 0                   /* gate = 0..249 */
.Ldb_epd_gate:
    movi    a8, 250
    bgeu    a6, a8, .Ldb_epd_upd
    movi    a7, 0                   /* col_byte = 0..15 */
.Ldb_epd_col:
    movi    a8, 16
    bgeu    a7, a8, .Ldb_epd_ngate
    movi    a10, 0xFF               /* default white paper */
    movi    a8, 61
    bltu    a6, a8, .Ldb_epd_send
    movi    a8, 189
    bgeu    a6, a8, .Ldb_epd_send
    movi    a8, 4
    bltu    a7, a8, .Ldb_epd_send
    movi    a8, 12
    bgeu    a7, a8, .Ldb_epd_send
    addi    a8, a6, -61             /* ux = 0..127 */
    addi    a9, a7, -4              /* oled page = 0..7 */
    slli    a9, a9, 7
    add     a9, a9, a8
    add     a9, a2, a9
    l8ui    a9, a9, 0
    movi    a10, 0xFF
    xor     a10, a9, a10            /* invert: lit(1) -> ink(0) */
.Ldb_epd_send:
    call8   epd_data
    addi    a7, a7, 1
    j       .Ldb_epd_col
.Ldb_epd_ngate:
    addi    a6, a6, 1
    j       .Ldb_epd_gate

.Ldb_epd_upd:
    movi    a10, 0x22; call8 epd_cmd
    movi    a10, 0xF7; call8 epd_data
    movi    a10, 0x20; call8 epd_cmd
    movi    a6, g_xt_disp_state
    movi    a8, 2
    s32i    a8, a6, 0
.Ldb_done:
    retw.n
    .size hal_display_blit_1bit, .-hal_display_blit_1bit


/* ----------------------------------------------------------------------------
 * void hal_display_off(void)
 *   Turns SSD1306 OLED OFF (0xAE) or puts SSD1682 E-Paper controller in deep sleep.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_display_off
    .type hal_display_off, @function
hal_display_off:
    entry   sp, 32
    movi    a4, g_xt_disp_state
    l32i    a5, a4, 0
    beqz    a5, .Ldoff_done
    movi    a5, 0
    s32i    a5, a4, 0
    movi    a4, g_xt_disp_hash
    s32i    a5, a4, 0

    movi    a4, g_board_cfg
    l8ui    a5, a4, BCFG_OFF_DISPLAY_TYPE
    beqz    a5, .Ldoff_done
    movi    a8, 2
    beq     a5, a8, .Ldoff_epd

    /* SSD1306 Display OFF (0xAE = first byte of .Lssd1306_init_seq) */
    movi    a10, SSD1306_I2C_ADDR_W
    movi    a11, 0x00
    movi    a12, .Lssd1306_init_seq
    movi    a13, 1
    call8   i2c0_send_block
    retw.n

.Ldoff_epd:
    movi    a10, 0x10; call8 epd_cmd
    movi    a10, 0x01; call8 epd_data
.Ldoff_done:
    retw.n
    .size hal_display_off, .-hal_display_off


/* ----------------------------------------------------------------------------
 * void hal_display_status(const NodeState *node)
 *   Renders full Russian MeshCore screen for `node` and blits to OLED/E-Paper.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_display_status
    .type hal_display_status, @function
hal_display_status:
    entry   sp, 32
    beqz    a2, .Lds_done
    movi    a4, g_board_cfg
    l8ui    a5, a4, BCFG_OFF_DISPLAY_TYPE
    beqz    a5, .Lds_done

    movi    a6, g_xt_disp_ui
    movi    a8, 1
    s32i    a8, a6, 20              /* UI_OFF_MODE = 1 (manual lit) */
    l8ui    a8, a2, NODE_OFF_ROLE
    s32i    a8, a6, 32              /* UI_OFF_ROLE */
    l16ui   a8, a2, NODE_OFF_BATT_MV
    s32i    a8, a6, 40              /* UI_OFF_BATT_MV */

    mov     a10, a6
    mov     a11, a2
    l32i    a12, a2, NODE_OFF_UPTIME_MS
    movi    a13, g_xt_disp_fb
    call8   mc_ui_render

    movi    a10, g_xt_disp_fb
    call8   hal_display_blit_1bit

.Lds_done:
    retw.n
    .size hal_display_status, .-hal_display_status
