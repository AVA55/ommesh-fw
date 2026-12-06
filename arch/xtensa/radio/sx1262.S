/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — SX1262 LoRa Radio Driver (with FEM)
 * Calls HAL callbacks (hal_spi_xfer, hal_radio_reset, hal_radio_busy,
 * hal_radio_fem_mode, hal_delay_ms). Includes Heltec V4 RX patch (0x08B5).
 * Windowed ABI, dc232b + ESP32-S3 compatible (uses xt_udiv64_32).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .weak hal_ble_poll
    .weak hal_millis
    .weak hal_wdt_feed

    .bss
    .align 4
sx_cfg:         .space RCFG_STRUCT_SIZE     /* 16B copy of RadioParams */
sx_spi_tx:      .space 272                  /* SPI TX scratch buffer */
sx_spi_rx:      .space 272                  /* SPI RX scratch buffer */

    .text

/* ----------------------------------------------------------------------------
 * Internal helper: u32 sx_wait_busy(void)
 *   Fast-polls hal_radio_busy() (256 tries), then polls every 1ms up to 100ms
 *   so long SX1262 ops (TCXO+CALIBRATE ~8.5ms, CALIBRATE_IMAGE ~3.5ms) never
 *   time out prematurely on 160-240 MHz ESP32-S3. Returns 0=ok, 1=busy.
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_wait_busy, @function
sx_wait_busy:
    entry   sp, 32
    movi    a4, 256
.Lwb_fast:
    call8   hal_radio_busy
    beqz    a10, .Lwb_ok
    addi    a4, a4, -1
    bnez    a4, .Lwb_fast
    movi    a4, 100
.Lwb_slow:
    movi    a10, 1
    call8   hal_delay_ms
    call8   hal_radio_busy
    beqz    a10, .Lwb_ok
    addi    a4, a4, -1
    bnez    a4, .Lwb_slow
    movi    a2, 1
    retw.n
.Lwb_ok:
    movi    a2, 0
    retw.n
    .size sx_wait_busy, .-sx_wait_busy


/* ----------------------------------------------------------------------------
 * Internal helper: u32 sx_xfer(const u8 *tx, u8 *rx, u32 len)
 *   FIX #46/#53: Waits busy and PROPAGATES busy error (returns 2 on timeout);
 *   executes hal_spi_xfer and memw flush barrier before returning 0.
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_xfer, @function
sx_xfer:
    entry   sp, 32
    call8   sx_wait_busy
    bnez    a10, .Lsxx_busy_err
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   hal_spi_xfer
    memw                            /* FIX #46: flush barrier before next op */
    movi    a2, 0
    retw.n
.Lsxx_busy_err:
    movi    a2, 2
    retw.n
    .size sx_xfer, .-sx_xfer


/* ----------------------------------------------------------------------------
 * Internal helper: (u32 eff_bw_hz, u8 bw_code) sx_select_bw(u32 bw_hz)
 *   FIX #27: Maps requested BW to Semtech SX126x effective BW (Hz) + code.
 *   Returns a2 = eff_bw_hz, a3 = bw_code.
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_select_bw, @function
sx_select_bw:
    entry   sp, 16
    movi    a8, 9000
    bgeu    a8, a2, .Lsbw_00
    movi    a8, 13000
    bgeu    a8, a2, .Lsbw_08
    movi    a8, 18000
    bgeu    a8, a2, .Lsbw_01
    movi    a8, 26000
    bgeu    a8, a2, .Lsbw_09
    movi    a8, 36000
    bgeu    a8, a2, .Lsbw_02
    movi    a8, 52000
    bgeu    a8, a2, .Lsbw_0A
    movi    a8, 93000
    bgeu    a8, a2, .Lsbw_03
    movi    a8, 187000
    bgeu    a8, a2, .Lsbw_04
    movi    a8, 375000
    bgeu    a8, a2, .Lsbw_05
    movi    a2, 500000
    movi    a3, 0x06
    retw.n
.Lsbw_00: movi a2, 7812;   movi a3, 0x00; retw.n
.Lsbw_08: movi a2, 10417;  movi a3, 0x08; retw.n
.Lsbw_01: movi a2, 15625;  movi a3, 0x01; retw.n
.Lsbw_09: movi a2, 20833;  movi a3, 0x09; retw.n
.Lsbw_02: movi a2, 31250;  movi a3, 0x02; retw.n
.Lsbw_0A: movi a2, 41667;  movi a3, 0x0A; retw.n
.Lsbw_03: movi a2, 62500;  movi a3, 0x03; retw.n
.Lsbw_04: movi a2, 125000; movi a3, 0x04; retw.n
.Lsbw_05: movi a2, 250000; movi a3, 0x05; retw.n
    .size sx_select_bw, .-sx_select_bw


/* ----------------------------------------------------------------------------
 * u32 sx1262_cad_timeout_ms(const RadioParams *cfg)
 *   FIX #27: CAD timeout = (3 * symbol_ms) + 20 using effective BW!
 *     = (3 * (1000 << sf)) / eff_bw_hz + 20
 * ---------------------------------------------------------------------------- */
    .align 4
    .global sx1262_cad_timeout_ms
    .type sx1262_cad_timeout_ms, @function
sx1262_cad_timeout_ms:
    entry   sp, 32
    l32i    a10, a2, RCFG_OFF_BW_HZ
    call8   sx_select_bw            /* a10 = eff_bw_hz */
    mov     a4, a10
    l8ui    a5, a2, RCFG_OFF_SF
    movi    a8, 5
    bgeu    a5, a8, .Lct_lo
    mov     a5, a8
.Lct_lo:
    movi    a8, 12
    bgeu    a8, a5, .Lct_sf
    mov     a5, a8
.Lct_sf:
    movi    a10, 3000               /* 3 * 1000 */
    ssl     a5
    sll     a10, a10                /* 3000 << sf (max 12,288,000) */
    mov     a11, a4                 /* eff_bw_hz */
    call8   xt_udiv32               /* a10 = 3 * symbol_ms */
    addi    a2, a10, 20
    retw.n
    .size sx1262_cad_timeout_ms, .-sx1262_cad_timeout_ms


/* ----------------------------------------------------------------------------
 * Internal helper: (u8 val, u32 err) sx_read_reg1(u16 reg_addr)
 *   a2 = 16-bit register address -> returns byte in a2, err in a3.
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_read_reg1, @function
sx_read_reg1:
    entry   sp, 32
    movi    a4, sx_spi_tx
    movi    a5, sx_spi_rx
    movi    a8, SX1262_CMD_READ_REGISTER
    s8i     a8, a4, 0
    extui   a8, a2, 8, 8
    s8i     a8, a4, 1
    s8i     a2, a4, 2
    movi    a8, 0
    s8i     a8, a4, 3               /* status NOP */
    s8i     a8, a4, 4               /* dummy for data byte */
    mov     a10, a4
    mov     a11, a5
    movi    a12, 5
    call8   sx_xfer
    mov     a3, a10                 /* err */
    l8ui    a2, a5, 4
    retw.n
    .size sx_read_reg1, .-sx_read_reg1


/* ----------------------------------------------------------------------------
 * Internal helper: u32 sx_write_reg1(u16 reg_addr, u8 val)
 *   a2 = 16-bit register address, a3 = value -> returns err in a2
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_write_reg1, @function
sx_write_reg1:
    entry   sp, 32
    movi    a4, sx_spi_tx
    movi    a8, SX1262_CMD_WRITE_REGISTER
    s8i     a8, a4, 0
    extui   a8, a2, 8, 8
    s8i     a8, a4, 1
    s8i     a2, a4, 2
    s8i     a3, a4, 3
    mov     a10, a4
    movi    a11, 0
    movi    a12, 4
    call8   sx_xfer
    mov     a2, a10
    retw.n
    .size sx_write_reg1, .-sx_write_reg1


/* ----------------------------------------------------------------------------
 * Internal helper: u32 sx_modify_reg1(u16 reg_addr, u8 set_mask, u8 clr_mask)
 *   a2 = reg, a3 = set_mask, a4 = clr_mask -> returns err in a2
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_modify_reg1, @function
sx_modify_reg1:
    entry   sp, 32
    mov     a10, a2
    call8   sx_read_reg1
    bnez    a11, .Lsmr_err
    /* a10 = old value */
    movi    a8, 0xFF
    xor     a8, a4, a8              /* ~clr_mask */
    and     a10, a10, a8
    or      a11, a10, a3
    mov     a10, a2
    call8   sx_write_reg1
    mov     a2, a10
    retw.n
.Lsmr_err:
    mov     a2, a11
    retw.n
    .size sx_modify_reg1, .-sx_modify_reg1


/* ----------------------------------------------------------------------------
 * Internal helper: u32 sx_set_packet_params(u8 payload_len)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_set_packet_params, @function
sx_set_packet_params:
    entry   sp, 32
    movi    a4, sx_cfg
    l16ui   a5, a4, RCFG_OFF_PREAMBLE
    bnez    a5, .Lspp_ok
    movi    a5, 32
.Lspp_ok:
    movi    a4, sx_spi_tx
    movi    a8, SX1262_CMD_SET_PACKET_PARAMS
    s8i     a8, a4, 0
    extui   a8, a5, 8, 8
    s8i     a8, a4, 1               /* preamble_hi */
    s8i     a5, a4, 2               /* preamble_lo */
    movi    a8, 0x00                /* explicit header */
    s8i     a8, a4, 3
    s8i     a2, a4, 4               /* payload_len */
    movi    a8, 0x01                /* CRC on */
    s8i     a8, a4, 5
    movi    a8, 0x00                /* standard IQ */
    s8i     a8, a4, 6
    mov     a10, a4
    movi    a11, 0
    movi    a12, 7
    call8   sx_xfer
    mov     a2, a10
    retw.n
    .size sx_set_packet_params, .-sx_set_packet_params


/* ----------------------------------------------------------------------------
 * Internal helper: u32 sx_set_irq(u16 irq_mask, u16 dio1_mask)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_set_irq, @function
sx_set_irq:
    entry   sp, 32
    movi    a4, sx_spi_tx
    movi    a8, SX1262_CMD_SET_DIO_IRQ_PARAMS
    s8i     a8, a4, 0
    extui   a8, a2, 8, 8
    s8i     a8, a4, 1
    s8i     a2, a4, 2
    extui   a8, a3, 8, 8
    s8i     a8, a4, 3
    s8i     a3, a4, 4
    movi    a8, 0
    s8i     a8, a4, 5
    s8i     a8, a4, 6
    s8i     a8, a4, 7
    s8i     a8, a4, 8
    mov     a10, a4
    movi    a11, 0
    movi    a12, 9
    call8   sx_xfer
    mov     a2, a10
    retw.n
    .size sx_set_irq, .-sx_set_irq


/* ----------------------------------------------------------------------------
 * Internal helper: u32 sx_clear_irq(u16 mask)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_clear_irq, @function
sx_clear_irq:
    entry   sp, 32
    movi    a4, sx_spi_tx
    movi    a8, SX1262_CMD_CLEAR_IRQ_STATUS
    s8i     a8, a4, 0
    extui   a8, a2, 8, 8
    s8i     a8, a4, 1
    s8i     a2, a4, 2
    mov     a10, a4
    movi    a11, 0
    movi    a12, 3
    call8   sx_xfer
    mov     a2, a10
    retw.n
    .size sx_clear_irq, .-sx_clear_irq


/* ----------------------------------------------------------------------------
 * Internal helper: (u16 irq, u32 err) sx_get_irq_status(void)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_get_irq_status, @function
sx_get_irq_status:
    entry   sp, 32
    movi    a4, sx_spi_tx
    movi    a5, sx_spi_rx
    movi    a8, SX1262_CMD_GET_IRQ_STATUS
    s8i     a8, a4, 0
    movi    a8, 0
    s8i     a8, a4, 1
    s8i     a8, a4, 2
    s8i     a8, a4, 3
    mov     a10, a4
    mov     a11, a5
    movi    a12, 4
    call8   sx_xfer
    mov     a3, a10                 /* err */
    l8ui    a8, a5, 2
    l8ui    a9, a5, 3
    slli    a8, a8, 8
    or      a2, a8, a9
    retw.n
    .size sx_get_irq_status, .-sx_get_irq_status


/* ----------------------------------------------------------------------------
 * Internal helper: u32 sx_set_standby(void)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sx_set_standby, @function
sx_set_standby:
    entry   sp, 32
    movi    a4, sx_spi_tx
    movi    a8, SX1262_CMD_SET_STANDBY
    s8i     a8, a4, 0
    movi    a8, 0x00                /* STDBY_RC */
    s8i     a8, a4, 1
    mov     a10, a4
    movi    a11, 0
    movi    a12, 2
    call8   sx_xfer
    mov     a2, a10
    retw.n
    .size sx_set_standby, .-sx_set_standby


/* ----------------------------------------------------------------------------
 * u32 sx1262_init(const RadioParams *cfg)
 *   a2 = cfg -> returns 0 on success, non-zero error code on failure.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global sx1262_init
    .type sx1262_init, @function
sx1262_init:
    entry   sp, 32

    /* Copy 16 bytes of RadioParams into sx_cfg (a3 = &sx_cfg) */
    movi    a3, sx_cfg
    movi    a8, 0
.Lsxi_cp:
    add     a9, a2, a8
    add     a10, a3, a8
    l8ui    a11, a9, 0
    s8i     a11, a10, 0
    addi    a8, a8, 1
    movi    a9, RCFG_STRUCT_SIZE
    bltu    a8, a9, .Lsxi_cp

    /* Default preamble if 0 */
    l16ui   a8, a3, RCFG_OFF_PREAMBLE
    bnez    a8, .Lsxi_pre_ok
    l8ui    a9, a3, RCFG_OFF_SF
    movi    a8, 32
    movi    a10, 8
    bgeu    a10, a9, .Lsxi_pre_store
    movi    a8, 16
.Lsxi_pre_store:
    s16i    a8, a3, RCFG_OFF_PREAMBLE
.Lsxi_pre_ok:

    /* Hardware reset pulse: LOW 2ms, HIGH 10ms */
    movi    a10, 0
    call8   hal_radio_reset
    movi    a10, 2
    call8   hal_delay_ms
    movi    a10, 1
    call8   hal_radio_reset
    movi    a10, 10
    call8   hal_delay_ms
    call8   sx_wait_busy
    bnez    a10, .Lsxi_err_busy

    call8   sx_set_standby

    /* Probe SPI: read sync word at 0x0740..0x0741 (expect 0x1424 or 0x3444) */
    movi    a4, sx_spi_tx
    movi    a5, sx_spi_rx
    movi    a8, SX1262_CMD_READ_REGISTER
    s8i     a8, a4, 0
    movi    a8, 0x07
    s8i     a8, a4, 1
    movi    a8, 0x40
    s8i     a8, a4, 2
    movi    a8, 0
    s8i     a8, a4, 3
    s8i     a8, a4, 4
    s8i     a8, a4, 5
    mov     a10, a4
    mov     a11, a5
    movi    a12, 6
    call8   sx_xfer

    l8ui    a8, a5, 4
    l8ui    a9, a5, 5
    movi    a10, 0x14
    bne     a8, a10, .Lsxi_chk_pub_sw
    movi    a10, 0x24
    beq     a9, a10, .Lsxi_sw_ok
.Lsxi_chk_pub_sw:
    movi    a10, 0x34
    bne     a8, a10, .Lsxi_err_notfound
    movi    a10, 0x44
    bne     a9, a10, .Lsxi_err_notfound
.Lsxi_sw_ok:

    /* CLEAR_DEVICE_ERRORS(0, 0) */
    movi    a8, SX1262_CMD_CLEAR_DEVICE_ERRORS
    s8i     a8, a4, 0
    movi    a8, 0
    s8i     a8, a4, 1
    s8i     a8, a4, 2
    mov     a10, a4
    movi    a11, 0
    movi    a12, 3
    call8   sx_xfer

    /* Optional DIO3 TCXO control (1.8V, 5ms = 0x000140) if flags bit 1 */
    l8ui    a6, a3, RCFG_OFF_FLAGS
    bbci    a6, 1, .Lsxi_no_tcxo
    movi    a8, SX1262_CMD_SET_DIO3_TCXO
    s8i     a8, a4, 0
    movi    a8, 0x02                /* 1.8V */
    s8i     a8, a4, 1
    movi    a8, 0x00
    s8i     a8, a4, 2
    movi    a8, 0x01
    s8i     a8, a4, 3
    movi    a8, 0x40
    s8i     a8, a4, 4
    mov     a10, a4
    movi    a11, 0
    movi    a12, 5
    call8   sx_xfer
.Lsxi_no_tcxo:

    /* CALIBRATE(0x7F) + 10ms settle + full busy wait (TCXO 5ms + cal ~3.5ms) */
    movi    a8, SX1262_CMD_CALIBRATE
    s8i     a8, a4, 0
    movi    a8, 0x7F
    s8i     a8, a4, 1
    mov     a10, a4
    movi    a11, 0
    movi    a12, 2
    call8   sx_xfer
    bnez    a10, .Lsxi_err_busy
    movi    a10, 10
    call8   hal_delay_ms
    call8   sx_wait_busy
    bnez    a10, .Lsxi_err_busy

    /* SET_REGULATOR_MODE(DCDC = 0x01) */
    movi    a8, SX1262_CMD_SET_REGULATOR_MODE
    s8i     a8, a4, 0
    movi    a8, 0x01
    s8i     a8, a4, 1
    mov     a10, a4
    movi    a11, 0
    movi    a12, 2
    call8   sx_xfer
    bnez    a10, .Lsxi_err_busy

    /* SET_DIO2_RF_SWITCH(0x01) */
    movi    a8, SX1262_CMD_SET_DIO2_RF_SWITCH
    s8i     a8, a4, 0
    movi    a8, 0x01
    s8i     a8, a4, 1
    mov     a10, a4
    movi    a11, 0
    movi    a12, 2
    call8   sx_xfer
    bnez    a10, .Lsxi_err_busy

    /* SET_PACKET_TYPE(LoRa = 0x01) */
    movi    a8, SX1262_CMD_SET_PACKET_TYPE
    s8i     a8, a4, 0
    movi    a8, 0x01
    s8i     a8, a4, 1
    mov     a10, a4
    movi    a11, 0
    movi    a12, 2
    call8   sx_xfer
    bnez    a10, .Lsxi_err_busy

    /* SET_BUFFER_BASE(0, 0) */
    movi    a8, SX1262_CMD_SET_BUFFER_BASE
    s8i     a8, a4, 0
    movi    a8, 0
    s8i     a8, a4, 1
    s8i     a8, a4, 2
    mov     a10, a4
    movi    a11, 0
    movi    a12, 3
    call8   sx_xfer
    bnez    a10, .Lsxi_err_busy

    /* CALIBRATE_IMAGE based on freq_hz */
    l32i    a7, a3, RCFG_OFF_FREQ_HZ
    movi    a8, 900000000
    bltu    a8, a7, .Lcal_902
    movi    a8, 850000000
    bltu    a8, a7, .Lcal_863
    movi    a8, 770000000
    bltu    a8, a7, .Lcal_779
    movi    a8, 460000000
    bltu    a8, a7, .Lcal_470
    movi    a8, 0x6B
    movi    a9, 0x6F
    j       .Lcal_send
.Lcal_902:
    movi    a8, 0xE1
    movi    a9, 0xE9
    j       .Lcal_send
.Lcal_863:
    movi    a8, 0xD7
    movi    a9, 0xDB
    j       .Lcal_send
.Lcal_779:
    movi    a8, 0xC1
    movi    a9, 0xC5
    j       .Lcal_send
.Lcal_470:
    movi    a8, 0x75
    movi    a9, 0x81
.Lcal_send:
    movi    a10, SX1262_CMD_CALIBRATE_IMAGE
    s8i     a10, a4, 0
    s8i     a8, a4, 1
    s8i     a9, a4, 2
    mov     a10, a4
    movi    a11, 0
    movi    a12, 3
    call8   sx_xfer
    bnez    a10, .Lsxi_err_busy
    call8   sx_wait_busy
    bnez    a10, .Lsxi_err_busy

    /* SET_RF_FREQUENCY: frf = ((u64)freq_hz << 20) / 1_000_000 */
    srli    a10, a7, 12             /* hi = freq_hz >> 12 */
    slli    a11, a7, 20             /* lo = freq_hz << 20 */
    movi    a12, 1000000
    call8   xt_udiv64_32            /* a10 = frf */
    movi    a8, SX1262_CMD_SET_RF_FREQUENCY
    s8i     a8, a4, 0
    extui   a8, a10, 24, 8
    s8i     a8, a4, 1
    extui   a8, a10, 16, 8
    s8i     a8, a4, 2
    extui   a8, a10, 8, 8
    s8i     a8, a4, 3
    s8i     a10, a4, 4
    mov     a10, a4
    movi    a11, 0
    movi    a12, 5
    call8   sx_xfer
    bnez    a10, .Lsxi_err_busy

    /* SET_MODULATION_PARAMS(sf, bw_code, cr - 4, ldro) using effective BW (#27) */
    l32i    a10, a3, RCFG_OFF_BW_HZ
    call8   sx_select_bw            /* a10 = eff_bw_hz, a11 = bw_code */
    s32i    a10, a3, RCFG_OFF_BW_HZ /* store effective BW for CAD/LDRO timing */
    mov     a8, a10                 /* a8 = eff_bw_hz */
    mov     a9, a11                 /* a9 = bw_code */
    l8ui    a10, a3, RCFG_OFF_SF
    l8ui    a11, a3, RCFG_OFF_CR
    addi    a11, a11, -4

    /* LDRO: (1000 << sf) >= (eff_bw_hz << 4) */
    movi    a12, 1000
    ssl     a10
    sll     a12, a12
    slli    a13, a8, 4
    movi    a14, 0
    bltu    a12, a13, .Lsxi_ldro_set
    movi    a14, 1
.Lsxi_ldro_set:
    movi    a8, SX1262_CMD_SET_MODULATION_PARAMS
    s8i     a8, a4, 0
    s8i     a10, a4, 1
    s8i     a9, a4, 2
    s8i     a11, a4, 3
    s8i     a14, a4, 4
    mov     a10, a4
    movi    a11, 0
    movi    a12, 5
    call8   sx_xfer
    bnez    a10, .Lsxi_err_busy

    /* SET_PACKET_PARAMS(255) */
    movi    a10, 255
    call8   sx_set_packet_params

    /* Errata 15.4: IQ polarity reg 0x0736 |= 0x04 */
    movi    a10, SX1262_REG_IQ_POLARITY
    movi    a11, 0x04
    movi    a12, 0x00
    call8   sx_modify_reg1

    /* Write sync word at 0x0740..0x0741 */
    l8ui    a8, a3, RCFG_OFF_SW_HI
    l8ui    a9, a3, RCFG_OFF_SW_LO
    or      a10, a8, a9
    bnez    a10, .Lsxi_sw_write
    movi    a8, 0x14
    movi    a9, 0x24
.Lsxi_sw_write:
    movi    a10, SX1262_CMD_WRITE_REGISTER
    s8i     a10, a4, 0
    movi    a10, 0x07
    s8i     a10, a4, 1
    movi    a10, 0x40
    s8i     a10, a4, 2
    s8i     a8, a4, 3
    s8i     a9, a4, 4
    mov     a10, a4
    movi    a11, 0
    movi    a12, 5
    call8   sx_xfer

    /* SET_PA_CONFIG(0x04, 0x07, 0x00, 0x01) for SX1262 +22dBm PA */
    movi    a8, SX1262_CMD_SET_PA_CONFIG
    s8i     a8, a4, 0
    movi    a8, 0x04
    s8i     a8, a4, 1
    movi    a8, 0x07
    s8i     a8, a4, 2
    movi    a8, 0x00
    s8i     a8, a4, 3
    movi    a8, 0x01
    s8i     a8, a4, 4
    mov     a10, a4
    movi    a11, 0
    movi    a12, 5
    call8   sx_xfer

    /* SET_TX_PARAMS(clamped(-9..22), PA_RAMP_200U=0x04) */
    l8ui    a8, a3, RCFG_OFF_TX_POWER
    slli    a8, a8, 24
    srai    a8, a8, 24
    movi    a9, -9
    bge     a8, a9, .Lsxi_pwr_lo_ok
    mov     a8, a9
.Lsxi_pwr_lo_ok:
    movi    a9, 22
    bge     a9, a8, .Lsxi_pwr_ok
    mov     a8, a9
.Lsxi_pwr_ok:
    movi    a9, SX1262_CMD_SET_TX_PARAMS
    s8i     a9, a4, 0
    s8i     a8, a4, 1
    movi    a9, 0x04                /* 200us ramp */
    s8i     a9, a4, 2
    mov     a10, a4
    movi    a11, 0
    movi    a12, 3
    call8   sx_xfer

    /* OCP 140mA (56 = 0x38) at 0x08E7 */
    movi    a10, SX1262_REG_OCP
    movi    a11, 56
    call8   sx_write_reg1

    /* Errata 15.2: TX clamp reg 0x08D8 |= 0x1E */
    movi    a10, SX1262_REG_TX_CLAMP
    movi    a11, 0x1E
    movi    a12, 0x00
    call8   sx_modify_reg1

    /* RX gain reg 0x08AC: 0x96 if rx_boost (bit 0) else 0x94 */
    movi    a11, 0x94
    bbci    a6, 0, .Lsxi_rxgain
    movi    a11, 0x96
.Lsxi_rxgain:
    movi    a10, SX1262_REG_RX_GAIN
    call8   sx_write_reg1

    /* Heltec V4/V3/Paper improved RX register patch: 0x08B5 |= 0x01 if flags bit 2 */
    bbci    a6, 2, .Lsxi_no_patch
    movi    a10, SX1262_REG_HELTEC_V4_PATCH
    movi    a11, 0x01
    movi    a12, 0x00
    call8   sx_modify_reg1
.Lsxi_no_patch:

    /* Enter continuous RX (also puts FEM into RX mode); propagate error (#53) */
    call8   sx1262_set_rx
    mov     a2, a10
    retw.n

.Lsxi_err_notfound:
    movi    a2, 1
    retw.n
.Lsxi_err_busy:
    movi    a2, 2
    retw.n
    .size sx1262_init, .-sx1262_init


/* ----------------------------------------------------------------------------
 * u32 sx1262_set_rx(void)
 *   Switches FEM to RX, configures RX IRQs, enters continuous RX.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global sx1262_set_rx
    .type sx1262_set_rx, @function
sx1262_set_rx:
    entry   sp, 32

    movi    a10, 1                  /* FEM RX mode */
    call8   hal_radio_fem_mode
    call8   sx_set_standby
    bnez    a10, .Lsxrx_set_err

    movi    a10, 0x027E             /* RX_DONE|TIMEOUT|CRC_ERR|HDR_ERR|HDR_VAL|PREAMBLE */
    movi    a11, 0x0202             /* DIO1: RX_DONE|TIMEOUT */
    call8   sx_set_irq
    bnez    a10, .Lsxrx_set_err

    movi    a10, SX1262_IRQ_ALL
    call8   sx_clear_irq
    bnez    a10, .Lsxrx_set_err

    movi    a10, 255
    call8   sx_set_packet_params
    bnez    a10, .Lsxrx_set_err

    movi    a4, sx_spi_tx
    movi    a8, SX1262_CMD_SET_RX
    s8i     a8, a4, 0
    movi    a8, 0xFF
    s8i     a8, a4, 1
    s8i     a8, a4, 2
    s8i     a8, a4, 3
    mov     a10, a4
    movi    a11, 0
    movi    a12, 4
    call8   sx_xfer
.Lsxrx_set_err:
    mov     a2, a10
    retw.n
    .size sx1262_set_rx, .-sx1262_set_rx


/* ----------------------------------------------------------------------------
 * u32 sx1262_tx(const u8 *buf, u32 len)
 *   a2 = buf, a3 = len (1..255) -> returns 0 on TX_DONE, non-zero on error/timeout.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global sx1262_tx
    .type sx1262_tx, @function
sx1262_tx:
    entry   sp, 32

    beqz    a3, .Lsxtx_err
    movi    a8, MC_MAX_TRANS_UNIT
    bltu    a8, a3, .Lsxtx_err

    call8   sx_set_standby
    bnez    a10, .Lsxtx_timeout

    mov     a10, a3
    call8   sx_set_packet_params
    bnez    a10, .Lsxtx_timeout

    /* WRITE_BUFFER: [0x0E, 0x00, buf[0..len-1]] */
    movi    a4, sx_spi_tx
    movi    a8, SX1262_CMD_WRITE_BUFFER
    s8i     a8, a4, 0
    movi    a8, 0x00
    s8i     a8, a4, 1
    addi    a9, a4, 2
    mov     a10, a2
    mov     a11, a3
.Lsxtx_cp:
    l8ui    a12, a10, 0
    s8i     a12, a9, 0
    addi    a10, a10, 1
    addi    a9, a9, 1
    addi    a11, a11, -1
    bnez    a11, .Lsxtx_cp

    mov     a10, a4
    movi    a11, 0
    addi    a12, a3, 2
    call8   sx_xfer

    /* Configure TX_DONE | TIMEOUT IRQ and clear */
    movi    a10, SX1262_IRQ_TX_DONE | SX1262_IRQ_TIMEOUT
    movi    a11, SX1262_IRQ_TX_DONE | SX1262_IRQ_TIMEOUT
    call8   sx_set_irq
    movi    a10, SX1262_IRQ_ALL
    call8   sx_clear_irq

    /* Switch FEM to TX mode before asserting RF! */
    movi    a10, 2                  /* FEM TX mode */
    call8   hal_radio_fem_mode

    /* SET_TX with 5000ms hardware deadline (320000 ticks = 0x04E200) */
    movi    a8, SX1262_CMD_SET_TX
    s8i     a8, a4, 0
    movi    a8, 0x04
    s8i     a8, a4, 1
    movi    a8, 0xE2
    s8i     a8, a4, 2
    movi    a8, 0x00
    s8i     a8, a4, 3
    mov     a10, a4
    movi    a11, 0
    movi    a12, 4
    call8   sx_xfer
    bnez    a10, .Lsxtx_timeout

    /* Poll GET_IRQ_STATUS until TX_DONE or TIMEOUT */
    movi    a5, 5000
    movi    a6, 0
.Lsxtx_poll:
    call8   sx_get_irq_status
    bnez    a11, .Lsxtx_done        /* FIX #53: propagate SPI/busy error */
    mov     a6, a10
    movi    a8, SX1262_IRQ_TX_DONE | SX1262_IRQ_TIMEOUT
    and     a8, a6, a8
    bnez    a8, .Lsxtx_done
    movi    a8, hal_wdt_feed
    beqz    a8, 1f
    callx8  a8
1:  movi    a8, hal_ble_poll
    beqz    a8, 2f
    movi    a10, 0
    movi    a9, hal_millis
    beqz    a9, 3f
    callx8  a9
3:  movi    a8, hal_ble_poll
    callx8  a8
2:  movi    a10, 1
    call8   hal_delay_ms
    addi    a5, a5, -1
    bnez    a5, .Lsxtx_poll

.Lsxtx_done:
    movi    a10, SX1262_IRQ_ALL
    call8   sx_clear_irq

    /* Restore RX (switches FEM back to RX mode) */
    call8   sx1262_set_rx

    bbci    a6, 0, .Lsxtx_timeout   /* bit 0 = SX1262_IRQ_TX_DONE */
    movi    a2, 0
    retw.n

.Lsxtx_timeout:
    movi    a2, 2
    retw.n
.Lsxtx_err:
    movi    a2, 1
    retw.n
    .size sx1262_tx, .-sx1262_tx


/* ----------------------------------------------------------------------------
 * i32 sx1262_poll_rx(u8 *buf, u32 max_len, i8 *out_snr, u8 *out_rssi)
 *   a2 = buf, a3 = max_len, a4 = out_snr, a5 = out_rssi
 *   Returns >0 received length, 0 if nothing ready, <0 on CRC/header/overflow err.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global sx1262_poll_rx
    .type sx1262_poll_rx, @function
sx1262_poll_rx:
    entry   sp, 32

    call8   sx_get_irq_status
    bnez    a11, .Lsxrx_crc_err     /* FIX #53: propagate SPI/busy error */
    mov     a6, a10                 /* a6 = irq */

    /* Check RX_DONE (bit 1) */
    bbsi    a6, 1, .Lsxrx_got_pkt
    /* If TIMEOUT (bit 9), clear and re-arm RX */
    bbci    a6, 9, .Lsxrx_none
    movi    a10, SX1262_IRQ_ALL
    call8   sx_clear_irq
    call8   sx1262_set_rx
.Lsxrx_none:
    movi    a2, 0
    retw.n

.Lsxrx_got_pkt:
    movi    a10, SX1262_IRQ_ALL
    call8   sx_clear_irq

    /* Reject CRC_ERR (bit 6) or HEADER_ERR (bit 5) */
    movi    a8, SX1262_IRQ_CRC_ERR | SX1262_IRQ_HEADER_ERR
    and     a8, a6, a8
    bnez    a8, .Lsxrx_crc_err

    /* v1.19 (#3739): drop LoRa packets whose explicit header says CRC=0 */
    movi    a10, SX1262_REG_RX_HEADER_CRC
    call8   sx_read_reg1
    bnez    a11, .Lsxrx_crc_err
    bbci    a10, 4, .Lsxrx_crc_err

    /* GET_RX_BUFFER_STATUS: [0x13, 0, 0, 0] -> rx[2]=len, rx[3]=ptr */
    movi    a6, sx_spi_tx
    movi    a7, sx_spi_rx
    movi    a8, SX1262_CMD_GET_RX_BUFFER_STATUS
    s8i     a8, a6, 0
    movi    a8, 0
    s8i     a8, a6, 1
    s8i     a8, a6, 2
    s8i     a8, a6, 3
    mov     a10, a6
    mov     a11, a7
    movi    a12, 4
    call8   sx_xfer

    l8ui    a8, a7, 2               /* pkt_len */
    l8ui    a9, a7, 3               /* rx_ptr */
    beqz    a8, .Lsxrx_none
    bltu    a3, a8, .Lsxrx_overflow

    /* READ_BUFFER: [0x1E, rx_ptr, 0, 0...] (3 + pkt_len bytes) */
    mov     a3, a8                  /* save pkt_len in a3 (preserved!) */
    movi    a10, SX1262_CMD_READ_BUFFER
    s8i     a10, a6, 0
    s8i     a9, a6, 1
    movi    a10, 0
    s8i     a10, a6, 2
    /* zero remaining tx bytes */
    addi    a11, a6, 3
    mov     a12, a3
.Lsxrx_ztx:
    s8i     a10, a11, 0
    addi    a11, a11, 1
    addi    a12, a12, -1
    bnez    a12, .Lsxrx_ztx

    mov     a10, a6
    mov     a11, a7
    addi    a12, a3, 3
    call8   sx_xfer

    /* Copy rx[3 .. 3+pkt_len-1] to buf (a2) */
    addi    a8, a7, 3
    mov     a9, a2
    mov     a10, a3
.Lsxrx_cp:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lsxrx_cp

    /* GET_PACKET_STATUS: [0x14, 0, 0, 0, 0] -> rx[2]=rssi_raw, rx[3]=snr_raw */
    movi    a8, SX1262_CMD_GET_PACKET_STATUS
    s8i     a8, a6, 0
    movi    a8, 0
    s8i     a8, a6, 1
    s8i     a8, a6, 2
    s8i     a8, a6, 3
    s8i     a8, a6, 4
    mov     a10, a6
    mov     a11, a7
    movi    a12, 5
    call8   sx_xfer

    beqz    a4, .Lsxrx_no_snr
    l8ui    a8, a7, 3               /* snr_raw = SNR * 4 (i8) */
    s8i     a8, a4, 0
.Lsxrx_no_snr:
    beqz    a5, .Lsxrx_ret
    l8ui    a8, a7, 2               /* rssi_raw = -RSSI * 2 -> rssi_abs = rssi_raw >> 1 */
    srli    a8, a8, 1
    s8i     a8, a5, 0

.Lsxrx_ret:
    mov     a2, a3
    retw.n

.Lsxrx_crc_err:
    movi    a2, -1
    retw.n
.Lsxrx_overflow:
    movi    a2, -2
    retw.n
    .size sx1262_poll_rx, .-sx1262_poll_rx


/* ----------------------------------------------------------------------------
 * u32 sx1262_cad(void)
 *   Returns 1 if channel busy (or CAD timed out), 0 if clear. Restores RX.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global sx1262_cad
    .type sx1262_cad, @function
sx1262_cad:
    entry   sp, 32

    call8   sx_set_standby
    bnez    a10, .Lsxcad_busy

    movi    a4, sx_cfg
    l8ui    a8, a4, RCFG_OFF_SF
    addi    a8, a8, 13              /* detPeak = SF + 13 */

    movi    a4, sx_spi_tx
    movi    a9, SX1262_CMD_SET_CAD_PARAMS
    s8i     a9, a4, 0
    movi    a9, 0x01                /* 2 CAD symbols */
    s8i     a9, a4, 1
    s8i     a8, a4, 2               /* detPeak */
    movi    a9, 10                  /* detMin */
    s8i     a9, a4, 3
    movi    a9, 0x00                /* CAD only */
    s8i     a9, a4, 4
    s8i     a9, a4, 5
    s8i     a9, a4, 6
    s8i     a9, a4, 7
    mov     a10, a4
    movi    a11, 0
    movi    a12, 8
    call8   sx_xfer
    bnez    a10, .Lsxcad_busy

    movi    a10, SX1262_IRQ_CAD_DONE | SX1262_IRQ_CAD_DETECTED
    movi    a11, SX1262_IRQ_CAD_DONE
    call8   sx_set_irq
    bnez    a10, .Lsxcad_busy
    movi    a10, SX1262_IRQ_ALL
    call8   sx_clear_irq
    bnez    a10, .Lsxcad_busy

    movi    a10, 1                  /* FEM RX */
    call8   hal_radio_fem_mode

    movi    a8, SX1262_CMD_SET_CAD
    s8i     a8, a4, 0
    mov     a10, a4
    movi    a11, 0
    movi    a12, 1
    call8   sx_xfer
    bnez    a10, .Lsxcad_busy

    /* FIX #27: Dynamic CAD timeout from effective BW = 3 * symbol_ms + 20 */
    movi    a10, sx_cfg
    call8   sx1262_cad_timeout_ms
    mov     a5, a10
    movi    a6, 0
.Lsxcad_poll:
    call8   sx_get_irq_status
    bnez    a11, .Lsxcad_err_rx     /* FIX #53: error -> report busy after restoring RX */
    mov     a6, a10
    bbsi    a6, 7, .Lsxcad_done     /* bit 7 = SX1262_IRQ_CAD_DONE */
    movi    a10, 1
    call8   hal_delay_ms
    addi    a5, a5, -1
    bnez    a5, .Lsxcad_poll

.Lsxcad_done:
    call8   sx1262_set_rx

    /* Clear iff CAD_DONE (bit 7) == 1 and CAD_DETECTED (bit 8) == 0 */
    bbci    a6, 7, .Lsxcad_busy
    bbsi    a6, 8, .Lsxcad_busy
    movi    a2, 0
    retw.n
.Lsxcad_err_rx:
    call8   sx1262_set_rx
.Lsxcad_busy:
    movi    a2, 1
    retw.n
    .size sx1262_cad, .-sx1262_cad
