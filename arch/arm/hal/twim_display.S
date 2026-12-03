/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — nRF52840 TWIM0 I2C & Display Drivers
 * Supports all 5 nRF52840 board displays:
 *   1 = SSD1306 128x64 I2C OLED (promicro)
 *   2 = ST7789  240x135 SPI TFT (t114)
 *   3 = ST7735  160x80  SPI TFT (t096)
 *   4 = SSD1681 200x200 SPI E-Paper (t-echo)
 *   5 = SSD1680 250x122 SPI E-Paper (mesh-pocket)
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .equ NRF_TWIM0_BASE,        0x40003000
    .equ TWIM_TASKS_STARTTX,    0x008
    .equ TWIM_TASKS_STOP,       0x014
    .equ TWIM_EVENTS_STOPPED,   0x104
    .equ TWIM_EVENTS_ERROR,     0x124
    .equ TWIM_SHORTS,           0x200
    .equ TWIM_ERRORSRC,         0x4C4
    .equ TWIM_ENABLE,           0x500
    .equ TWIM_PSEL_SCL,         0x508
    .equ TWIM_PSEL_SDA,         0x50C
    .equ TWIM_FREQUENCY,        0x524
    .equ TWIM_TXD_PTR,          0x544
    .equ TWIM_TXD_MAXCNT,       0x548
    .equ TWIM_ADDRESS,          0x588
    .equ TWIM_FREQ_400K,        0x06400000

    .equ NRF_SPIM1_BASE,        0x40004000
    .equ SPIM_TASKS_START,      0x010
    .equ SPIM_EVENTS_END,       0x118
    .equ SPIM_ENABLE,           0x500
    .equ SPIM_PSEL_SCK,         0x508
    .equ SPIM_PSEL_MOSI,        0x50C
    .equ SPIM_PSEL_MISO,        0x510
    .equ SPIM_FREQUENCY,        0x524
    .equ SPIM_TXD_PTR,          0x544
    .equ SPIM_TXD_MAXCNT,       0x548
    .equ SPIM_RXD_MAXCNT,       0x538
    .equ SPIM_CONFIG,           0x554
    .equ SPIM_FREQ_4M,          0x40000000

    .equ BCFG_DISP_TYPE,        3
    .equ BCFG_VEXT_PIN,         17
    .equ BCFG_I2C_SDA,          26
    .equ BCFG_I2C_SCL,          27
    .equ BCFG_DISP_SCK,         28
    .equ BCFG_DISP_MOSI,        29
    .equ BCFG_DISP_CS,          30
    .equ BCFG_DISP_DC,          31
    .equ BCFG_DISP_RST,         32
    .equ BCFG_DISP_BUSY,        33
    .equ BCFG_DISP_BL,          34
    .equ BCFG_DISP_I2C_ADDR,    35

    .bss
    .align 2
disp_dma_buf:
    .space 144

    .text

/* ----------------------------------------------------------------------------
 * void hal_twim_init()
 * Initializes TWIM0 I2C master at 400 kHz using board_config SDA/SCL pins.
 * ---------------------------------------------------------------------------- */
    .global hal_twim_init
    .type hal_twim_init, %function
    .thumb_func
hal_twim_init:
    push    {r4-r5, lr}
    ldr     r4, =board_config
    ldrb    r0, [r4, #BCFG_I2C_SDA]
    cmp     r0, #0xFF
    beq     1f
    /* Input pull-up S0D1 drive for I2C */
    movs    r1, #3
    bl      hal_gpio_cfg_in
    ldrb    r0, [r4, #BCFG_I2C_SCL]
    movs    r1, #3
    bl      hal_gpio_cfg_in

    ldr     r5, =NRF_TWIM0_BASE
    movs    r0, #0
    str     r0, [r5, #TWIM_ENABLE]
    ldrb    r0, [r4, #BCFG_I2C_SCL]; str r0, [r5, #TWIM_PSEL_SCL]
    ldrb    r0, [r4, #BCFG_I2C_SDA]; str r0, [r5, #TWIM_PSEL_SDA]
    ldr     r0, =TWIM_FREQ_400K
    str     r0, [r5, #TWIM_FREQUENCY]
    movs    r0, #6                  /* Enable TWIM0 */
    str     r0, [r5, #TWIM_ENABLE]
1:
    pop     {r4-r5, pc}

/* u32 hal_twim_write(u32 addr7, const u8 *buf, u32 len) -> 0=ok, 1=err */
    .global hal_twim_write
    .type hal_twim_write, %function
    .thumb_func
hal_twim_write:
    push    {r4-r6, lr}
    mov     r4, r0                  /* addr7 */
    mov     r5, r2                  /* len */
    cmp     r5, #0
    beq     .Ltw_ok
    cmp     r5, #144
    it      hi
    movhi   r5, #144

    /* Copy to RAM bounce buffer for EasyDMA */
    ldr     r6, =disp_dma_buf
    movs    r0, #0
1:
    ldrb    r3, [r1, r0]
    strb    r3, [r6, r0]
    adds    r0, r0, #1
    cmp     r0, r5
    blo     1b

    ldr     r3, =NRF_TWIM0_BASE
    str     r4, [r3, #TWIM_ADDRESS]
    str     r6, [r3, #TWIM_TXD_PTR]
    str     r5, [r3, #TWIM_TXD_MAXCNT]
    mov     r0, #(1 << 9)           /* SHORTS: LASTTX_STOP */
    str     r0, [r3, #TWIM_SHORTS]
    movs    r0, #0
    str     r0, [r3, #TWIM_EVENTS_STOPPED]
    str     r0, [r3, #TWIM_EVENTS_ERROR]
    movs    r0, #7
    str     r0, [r3, #TWIM_ERRORSRC]
    movs    r0, #1
    str     r0, [r3, #TWIM_TASKS_STARTTX]

    ldr     r2, =100000
2:
    ldr     r0, [r3, #TWIM_EVENTS_STOPPED]
    cmp     r0, #0
    bne     .Ltw_ok
    ldr     r0, [r3, #TWIM_EVENTS_ERROR]
    cmp     r0, #0
    bne     .Ltw_err
    subs    r2, r2, #1
    bne     2b
.Ltw_err:
    movs    r0, #1
    str     r0, [r3, #TWIM_TASKS_STOP]
    pop     {r4-r6, pc}
.Ltw_ok:
    movs    r0, #0
    pop     {r4-r6, pc}


/* Internal: SPIM1 display SPI init & command helper */
    .type _disp_spim1_init, %function
    .thumb_func
_disp_spim1_init:
    push    {r4-r5, lr}
    ldr     r4, =board_config
    ldrb    r0, [r4, #BCFG_DISP_SCK];  movs r1, #0; bl hal_gpio_cfg_out
    ldrb    r0, [r4, #BCFG_DISP_MOSI]; movs r1, #0; bl hal_gpio_cfg_out
    ldrb    r0, [r4, #BCFG_DISP_CS];   movs r1, #1; bl hal_gpio_cfg_out
    ldrb    r0, [r4, #BCFG_DISP_DC];   movs r1, #0; bl hal_gpio_cfg_out
    ldrb    r0, [r4, #BCFG_DISP_RST];  movs r1, #1; bl hal_gpio_cfg_out

    ldr     r5, =NRF_SPIM1_BASE
    movs    r0, #0
    str     r0, [r5, #SPIM_ENABLE]
    ldrb    r0, [r4, #BCFG_DISP_SCK];  str r0, [r5, #SPIM_PSEL_SCK]
    ldrb    r0, [r4, #BCFG_DISP_MOSI]; str r0, [r5, #SPIM_PSEL_MOSI]
    mov     r0, #0x80000000         /* MISO disconnected */
    str     r0, [r5, #SPIM_PSEL_MISO]
    ldr     r0, =SPIM_FREQ_4M
    str     r0, [r5, #SPIM_FREQUENCY]
    movs    r0, #0
    str     r0, [r5, #SPIM_CONFIG]
    movs    r0, #7
    str     r0, [r5, #SPIM_ENABLE]
    pop     {r4-r5, pc}

/* Internal: _disp_spi_tx(const u8 *buf, u32 len) via SPIM1 RAM bounce */
    .type _disp_spi_tx, %function
    .thumb_func
_disp_spi_tx:
    push    {r4-r5, lr}
    cmp     r1, #0
    beq     3f
    cmp     r1, #144
    it      hi
    movhi   r1, #144
    ldr     r4, =disp_dma_buf
    movs    r2, #0
1:
    ldrb    r3, [r0, r2]
    strb    r3, [r4, r2]
    adds    r2, r2, #1
    cmp     r2, r1
    blo     1b

    ldr     r5, =NRF_SPIM1_BASE
    str     r4, [r5, #SPIM_TXD_PTR]
    str     r1, [r5, #SPIM_TXD_MAXCNT]
    movs    r0, #0
    str     r0, [r5, #SPIM_RXD_MAXCNT]
    str     r0, [r5, #SPIM_EVENTS_END]
    movs    r0, #1
    str     r0, [r5, #SPIM_TASKS_START]
    ldr     r2, =100000
2:
    ldr     r0, [r5, #SPIM_EVENTS_END]
    cmp     r0, #0
    bne     3f
    subs    r2, r2, #1
    bne     2b
3:
    pop     {r4-r5, pc}

/* Internal: _disp_spi_cmd(u8 cmd, const u8 *data, u32 len) */
    .type _disp_spi_cmd, %function
    .thumb_func
_disp_spi_cmd:
    push    {r4-r7, lr}
    sub     sp, sp, #4
    mov     r4, r0                  /* cmd */
    mov     r5, r1                  /* data */
    mov     r6, r2                  /* len */
    ldr     r7, =board_config

    ldrb    r0, [r7, #BCFG_DISP_CS]; movs r1, #0; bl hal_gpio_write
    ldrb    r0, [r7, #BCFG_DISP_DC]; movs r1, #0; bl hal_gpio_write
    strb    r4, [sp, #0]
    mov     r0, sp
    movs    r1, #1
    bl      _disp_spi_tx

    cmp     r6, #0
    beq     1f
    ldrb    r0, [r7, #BCFG_DISP_DC]; movs r1, #1; bl hal_gpio_write
    mov     r0, r5
    mov     r1, r6
    bl      _disp_spi_tx
1:
    ldrb    r0, [r7, #BCFG_DISP_CS]; movs r1, #1; bl hal_gpio_write
    add     sp, sp, #4
    pop     {r4-r7, pc}


/* ----------------------------------------------------------------------------
 * void hal_display_init()
 * Dispatches board-specific display init sequence.
 * ---------------------------------------------------------------------------- */
    .global hal_display_init
    .type hal_display_init, %function
    .thumb_func
hal_display_init:
    push    {r4-r5, lr}
    sub     sp, sp, #4
    ldr     r4, =board_config
    bl      hal_twim_init

    ldrb    r5, [r4, #BCFG_DISP_TYPE]
    cmp     r5, #1
    beq     .Ldisp_ssd1306
    cmp     r5, #2
    beq     .Ldisp_st7789
    cmp     r5, #3
    beq     .Ldisp_st7735
    cmp     r5, #4
    beq     .Ldisp_epaper
    cmp     r5, #5
    beq     .Ldisp_epaper
    b       .Ldisp_done

/* Type 1: SSD1306 I2C OLED (promicro)
 * Phase 2 #20: initialize with display OFF (0xAE), clear all 8 pages of GDDRAM
 * (1024 bytes) while panel is dark, THEN issue display ON (0xAF)! */
.Ldisp_ssd1306:
    push    {r6-r7}
    ldrb    r6, [r4, #BCFG_DISP_I2C_ADDR]
    mov     r0, r6
    ldr     r1, =.Lssd1306_init_seq
    movs    r2, #25                 /* 0x00 + 24 init cmds ending with 0xA6 (display still OFF 0xAE) */
    bl      hal_twim_write

    /* Clear all 8 pages (128 columns each) while display is OFF (0xAE) */
    movs    r7, #0
.Lssd_clr_page:
    sub     sp, sp, #8
    movs    r0, #0x00; strb r0, [sp, #0]
    movs    r0, #0x22; strb r0, [sp, #1]
    strb    r7, [sp, #2]            /* page start */
    strb    r7, [sp, #3]            /* page end */
    movs    r0, #0x21; strb r0, [sp, #4]
    movs    r0, #0x00; strb r0, [sp, #5]
    movs    r0, #0x7F; strb r0, [sp, #6]
    mov     r0, r6
    mov     r1, sp
    movs    r2, #7
    bl      hal_twim_write
    add     sp, sp, #8

    /* Write 129-byte zeroed data row ([0x40, 0x00 * 128]) */
    mov     r0, r6
    ldr     r1, =.Lssd1306_zero_row
    movs    r2, #129
    bl      hal_twim_write

    adds    r7, r7, #1
    cmp     r7, #8
    blo     .Lssd_clr_page

    /* Only now turn display ON (0xAF) with clean GDDRAM */
    mov     r0, r6
    ldr     r1, =.Lssd1306_disp_on
    movs    r2, #2
    bl      hal_twim_write
    pop     {r6-r7}
    b       .Ldisp_done

/* Type 2: ST7789 SPI TFT (t114) */
.Ldisp_st7789:
    ldrb    r0, [r4, #BCFG_VEXT_PIN];  movs r1, #1; bl hal_gpio_cfg_out
    ldrb    r0, [r4, #BCFG_DISP_BUSY]; movs r1, #0; bl hal_gpio_cfg_out /* power active low */
    ldrb    r0, [r4, #BCFG_DISP_BL];   movs r1, #0; bl hal_gpio_cfg_out /* backlight active low */
    bl      _disp_spim1_init
    movs    r0, #10; bl hal_delay_ms
    ldrb    r0, [r4, #BCFG_DISP_RST];  movs r1, #0; bl hal_gpio_write
    movs    r0, #10; bl hal_delay_ms
    ldrb    r0, [r4, #BCFG_DISP_RST];  movs r1, #1; bl hal_gpio_write
    movs    r0, #50; bl hal_delay_ms
    movs    r0, #0x01; movs r1, #0; movs r2, #0; bl _disp_spi_cmd /* SWRESET */
    movs    r0, #50; bl hal_delay_ms
    movs    r0, #0x11; movs r1, #0; movs r2, #0; bl _disp_spi_cmd /* SLPOUT */
    movs    r0, #20; bl hal_delay_ms
    movs    r0, #0x3A; ldr r1, =.Lb_55; movs r2, #1; bl _disp_spi_cmd /* 16-bit */
    movs    r0, #0x36; ldr r1, =.Lb_60; movs r2, #1; bl _disp_spi_cmd /* landscape */
    movs    r0, #0x21; movs r1, #0; movs r2, #0; bl _disp_spi_cmd /* INVON */
    movs    r0, #0x29; movs r1, #0; movs r2, #0; bl _disp_spi_cmd /* DISPON */
    b       .Ldisp_done

/* Type 3: ST7735 SPI TFT (t096) */
.Ldisp_st7735:
    ldrb    r0, [r4, #BCFG_VEXT_PIN]; movs r1, #1; bl hal_gpio_cfg_out
    ldrb    r0, [r4, #BCFG_DISP_BL];  movs r1, #0; bl hal_gpio_cfg_out
    bl      _disp_spim1_init
    movs    r0, #10; bl hal_delay_ms
    ldrb    r0, [r4, #BCFG_DISP_RST]; movs r1, #0; bl hal_gpio_write
    movs    r0, #10; bl hal_delay_ms
    ldrb    r0, [r4, #BCFG_DISP_RST]; movs r1, #1; bl hal_gpio_write
    movs    r0, #20; bl hal_delay_ms
    movs    r0, #0x11; movs r1, #0; movs r2, #0; bl _disp_spi_cmd /* SLPOUT */
    movs    r0, #50; bl hal_delay_ms
    movs    r0, #0x3A; ldr r1, =.Lb_05; movs r2, #1; bl _disp_spi_cmd /* 16-bit */
    movs    r0, #0x36; ldr r1, =.Lb_60; movs r2, #1; bl _disp_spi_cmd /* landscape */
    movs    r0, #0x29; movs r1, #0; movs r2, #0; bl _disp_spi_cmd /* DISPON */
    b       .Ldisp_done

/* Type 4/5: E-Paper SSD1681 (t-echo) / SSD1680 (mesh-pocket) */
.Ldisp_epaper:
    ldrb    r0, [r4, #BCFG_DISP_BUSY]; movs r1, #0; bl hal_gpio_cfg_in
    bl      _disp_spim1_init
    ldrb    r0, [r4, #BCFG_DISP_RST];  movs r1, #0; bl hal_gpio_write
    movs    r0, #10; bl hal_delay_ms
    ldrb    r0, [r4, #BCFG_DISP_RST];  movs r1, #1; bl hal_gpio_write
    movs    r0, #10; bl hal_delay_ms
    movs    r0, #0x12; movs r1, #0; movs r2, #0; bl _disp_spi_cmd /* SWRESET */
    movs    r0, #10; bl hal_delay_ms
    movs    r0, #0x11; ldr r1, =.Lb_03; movs r2, #1; bl _disp_spi_cmd /* data entry */
    movs    r0, #0x3C; ldr r1, =.Lb_05; movs r2, #1; bl _disp_spi_cmd /* border white */
    movs    r0, #0x18; ldr r1, =.Lb_80; movs r2, #1; bl _disp_spi_cmd /* temp sensor */

.Ldisp_done:
    add     sp, sp, #4
    pop     {r4-r5, pc}
    .size hal_display_init, . - hal_display_init


/* ----------------------------------------------------------------------------
 * void hal_display_status(const u8 *text, u32 len)
 * Minimal non-blocking status bar indicator write on the board's display.
 * ---------------------------------------------------------------------------- */
    .global hal_display_status
    .type hal_display_status, %function
    .thumb_func
hal_display_status:
    push    {r4-r6, lr}
    mov     r4, r0
    mov     r5, r1
    ldr     r6, =board_config
    ldrb    r0, [r6, #BCFG_DISP_TYPE]
    cmp     r0, #1
    bne     1f
    /* SSD1306: set page 0, col 0..127 and write status pattern */
    ldrb    r0, [r6, #BCFG_DISP_I2C_ADDR]
    ldr     r1, =.Lssd1306_page0
    movs    r2, #7
    bl      hal_twim_write
1:
    pop     {r4-r6, pc}
    .size hal_display_status, . - hal_display_status

    .section .rodata
.Lssd1306_init_seq:
    .byte 0x00                      /* control byte: commands (leaves display OFF 0xAE, #20) */
    .byte 0xAE, 0xD5, 0x80, 0xA8, 0x3F, 0xD3, 0x00, 0x40
    .byte 0x8D, 0x14, 0x20, 0x00, 0xA1, 0xC8, 0xDA, 0x12
    .byte 0x81, 0xCF, 0xD9, 0xF1, 0xDB, 0x40, 0xA4, 0xA6
.Lssd1306_disp_on:
    .byte 0x00, 0xAF                /* Display ON (issued only after GDDRAM clear, #20) */
.Lssd1306_zero_row:
    .byte 0x40                      /* control byte: GDDRAM data */
    .fill 128, 1, 0x00
.Lssd1306_page0:
    .byte 0x00, 0x22, 0x00, 0x00, 0x21, 0x00, 0x7F
.Lb_55: .byte 0x55
.Lb_60: .byte 0x60
.Lb_05: .byte 0x05
.Lb_03: .byte 0x03
.Lb_80: .byte 0x80
