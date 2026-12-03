/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — In-Memory Mock SX1262 SPI & HAL
 * Enables live QEMU verification of arch/xtensa/radio/sx1262.S.
 * Windowed ABI, dc232b + ESP32-S3 compatible.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .data
    .align 4
    .global mock_sync_hi
    .global mock_sync_lo
mock_sync_hi:       .byte 0x14
mock_sync_lo:       .byte 0x24
    .align 4

    .bss
    .align 4
    .global mock_reg_08b5
    .global mock_reg_08ac
    .global mock_reg_0736
    .global mock_reg_08d8
    .global mock_reg_08e7
    .global mock_irq_status
    .global mock_fem_mode
    .global mock_fem_tx_seen
    .global mock_fem_rx_seen
    .global mock_tx_fem_was_tx
    .global mock_reset_count
    .global mock_spi_count
    .global mock_frf_word
    .global mock_cad_busy
    .global mock_tx_len
    .global mock_tx_buf
    .global mock_rx_len
    .global mock_rx_snr
    .global mock_rx_rssi
    .global mock_rx_buf
    .global mock_millis_val

mock_reg_08b5:      .space 4
mock_reg_08ac:      .space 4
mock_reg_0736:      .space 4
mock_reg_08d8:      .space 4
mock_reg_08e7:      .space 4
mock_irq_status:    .space 4
mock_fem_mode:      .space 4
mock_fem_tx_seen:   .space 4
mock_fem_rx_seen:   .space 4
mock_tx_fem_was_tx: .space 4
mock_reset_count:   .space 4
mock_spi_count:     .space 4
mock_frf_word:      .space 4
mock_cad_busy:      .space 4
mock_tx_len:        .space 4
mock_tx_buf:        .space 256
mock_rx_len:        .space 4
mock_rx_snr:        .space 4
mock_rx_rssi:       .space 4
mock_rx_buf:        .space 256
mock_millis_val:    .space 4

    .text

/* ----------------------------------------------------------------------------
 * void mock_sx1262_inject_rx(const u8 *buf, u32 len, i8 snr, u8 rssi_raw)
 *   a2 = buf, a3 = len, a4 = snr, a5 = rssi_raw
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mock_sx1262_inject_rx
    .type mock_sx1262_inject_rx, @function
mock_sx1262_inject_rx:
    entry   sp, 16
    movi    a8, mock_rx_len
    s32i    a3, a8, 0
    movi    a8, mock_rx_snr
    s32i    a4, a8, 0
    movi    a8, mock_rx_rssi
    s32i    a5, a8, 0

    movi    a8, mock_rx_buf
    mov     a9, a2
    mov     a10, a3
.Minj_cp:
    beqz    a10, .Minj_irq
    l8ui    a11, a9, 0
    s8i     a11, a8, 0
    addi    a9, a9, 1
    addi    a8, a8, 1
    addi    a10, a10, -1
    j       .Minj_cp
.Minj_irq:
    movi    a8, mock_irq_status
    movi    a9, SX1262_IRQ_RX_DONE
    s32i    a9, a8, 0
    retw.n
    .size mock_sx1262_inject_rx, .-mock_sx1262_inject_rx


/* ----------------------------------------------------------------------------
 * HAL Callbacks
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_radio_reset
    .type hal_radio_reset, @function
hal_radio_reset:
    entry   sp, 16
    movi    a8, mock_reset_count
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
    retw.n
    .size hal_radio_reset, .-hal_radio_reset

    .align 4
    .global hal_radio_busy
    .type hal_radio_busy, @function
hal_radio_busy:
    entry   sp, 16
    movi    a2, 0
    retw.n
    .size hal_radio_busy, .-hal_radio_busy

    .align 4
    .global hal_radio_fem_mode
    .type hal_radio_fem_mode, @function
hal_radio_fem_mode:
    entry   sp, 16
    movi    a8, mock_fem_mode
    s32i    a2, a8, 0
    movi    a9, 1
    bne     a2, a9, .Mfem_chk_tx
    movi    a8, mock_fem_rx_seen
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
    retw.n
.Mfem_chk_tx:
    movi    a9, 2
    bne     a2, a9, .Mfem_done
    movi    a8, mock_fem_tx_seen
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
.Mfem_done:
    retw.n
    .size hal_radio_fem_mode, .-hal_radio_fem_mode

    .align 4
    .global hal_delay_ms
    .type hal_delay_ms, @function
hal_delay_ms:
    entry   sp, 16
    movi    a8, mock_millis_val
    l32i    a9, a8, 0
    add     a9, a9, a2
    s32i    a9, a8, 0
    retw.n
    .size hal_delay_ms, .-hal_delay_ms

    .align 4
    .global hal_millis
    .type hal_millis, @function
hal_millis:
    entry   sp, 16
    movi    a8, mock_millis_val
    l32i    a2, a8, 0
    retw.n
    .size hal_millis, .-hal_millis


/* ----------------------------------------------------------------------------
 * void hal_spi_xfer(const u8 *tx, u8 *rx, u32 len)
 *   a2 = tx, a3 = rx, a4 = len
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_spi_xfer
    .type hal_spi_xfer, @function
hal_spi_xfer:
    entry   sp, 16

    /* Count SPI transactions */
    movi    a8, mock_spi_count
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0

    beqz    a4, .Mspi_done
    /* Zero rx buffer if non-NULL */
    beqz    a3, .Mspi_no_zrx
    mov     a8, a3
    mov     a9, a4
    movi    a10, 0
.Mspi_zrx:
    s8i     a10, a8, 0
    addi    a8, a8, 1
    addi    a9, a9, -1
    bnez    a9, .Mspi_zrx
.Mspi_no_zrx:

    l8ui    a5, a2, 0               /* opcode */

    /* READ_REGISTER (0x1D): tx = [0x1D, addr_hi, addr_lo, 0, ...] */
    movi    a8, SX1262_CMD_READ_REGISTER
    beq     a5, a8, .Mspi_rd_reg

    /* WRITE_REGISTER (0x0D): tx = [0x0D, addr_hi, addr_lo, val...] */
    movi    a8, SX1262_CMD_WRITE_REGISTER
    beq     a5, a8, .Mspi_wr_reg

    /* SET_RF_FREQUENCY (0x86) */
    movi    a8, SX1262_CMD_SET_RF_FREQUENCY
    beq     a5, a8, .Mspi_set_rf

    /* WRITE_BUFFER (0x0E) */
    movi    a8, SX1262_CMD_WRITE_BUFFER
    beq     a5, a8, .Mspi_wr_buf

    /* READ_BUFFER (0x1E) */
    movi    a8, SX1262_CMD_READ_BUFFER
    beq     a5, a8, .Mspi_rd_buf

    /* SET_TX (0x83) */
    movi    a8, SX1262_CMD_SET_TX
    beq     a5, a8, .Mspi_set_tx

    /* SET_CAD (0xC5) */
    movi    a8, SX1262_CMD_SET_CAD
    beq     a5, a8, .Mspi_set_cad

    /* GET_IRQ_STATUS (0x12) */
    movi    a8, SX1262_CMD_GET_IRQ_STATUS
    beq     a5, a8, .Mspi_get_irq

    /* CLEAR_IRQ_STATUS (0x02) */
    movi    a8, SX1262_CMD_CLEAR_IRQ_STATUS
    beq     a5, a8, .Mspi_clr_irq

    /* GET_RX_BUFFER_STATUS (0x13) */
    movi    a8, SX1262_CMD_GET_RX_BUFFER_STATUS
    beq     a5, a8, .Mspi_rx_st

    /* GET_PACKET_STATUS (0x14) */
    movi    a8, SX1262_CMD_GET_PACKET_STATUS
    beq     a5, a8, .Mspi_pkt_st

    retw.n

.Mspi_rd_reg:
    beqz    a3, .Mspi_done
    l8ui    a6, a2, 1
    l8ui    a7, a2, 2
    slli    a6, a6, 8
    or      a6, a6, a7              /* reg addr */

    movi    a8, SX1262_REG_SYNC_WORD
    bne     a6, a8, .Mrd_08b5
    movi    a9, mock_sync_hi
    l8ui    a10, a9, 0
    s8i     a10, a3, 4
    movi    a8, 6
    bltu    a4, a8, .Mspi_done
    movi    a9, mock_sync_lo
    l8ui    a10, a9, 0
    s8i     a10, a3, 5
    retw.n
.Mrd_08b5:
    movi    a8, SX1262_REG_HELTEC_V4_PATCH
    bne     a6, a8, .Mrd_0736
    movi    a9, mock_reg_08b5
    l32i    a10, a9, 0
    s8i     a10, a3, 4
    retw.n
.Mrd_0736:
    movi    a8, SX1262_REG_IQ_POLARITY
    bne     a6, a8, .Mrd_08d8
    movi    a9, mock_reg_0736
    l32i    a10, a9, 0
    s8i     a10, a3, 4
    retw.n
.Mrd_08d8:
    movi    a8, SX1262_REG_TX_CLAMP
    bne     a6, a8, .Mspi_done
    movi    a9, mock_reg_08d8
    l32i    a10, a9, 0
    s8i     a10, a3, 4
    retw.n

.Mspi_wr_reg:
    l8ui    a6, a2, 1
    l8ui    a7, a2, 2
    slli    a6, a6, 8
    or      a6, a6, a7
    l8ui    a9, a2, 3

    movi    a8, SX1262_REG_HELTEC_V4_PATCH
    bne     a6, a8, .Mwr_08ac
    movi    a10, mock_reg_08b5
    s32i    a9, a10, 0
    retw.n
.Mwr_08ac:
    movi    a8, SX1262_REG_RX_GAIN
    bne     a6, a8, .Mwr_0736
    movi    a10, mock_reg_08ac
    s32i    a9, a10, 0
    retw.n
.Mwr_0736:
    movi    a8, SX1262_REG_IQ_POLARITY
    bne     a6, a8, .Mwr_08d8
    movi    a10, mock_reg_0736
    s32i    a9, a10, 0
    retw.n
.Mwr_08d8:
    movi    a8, SX1262_REG_TX_CLAMP
    bne     a6, a8, .Mwr_08e7
    movi    a10, mock_reg_08d8
    s32i    a9, a10, 0
    retw.n
.Mwr_08e7:
    movi    a8, SX1262_REG_OCP
    bne     a6, a8, .Mwr_sw
    movi    a10, mock_reg_08e7
    s32i    a9, a10, 0
    retw.n
.Mwr_sw:
    movi    a8, SX1262_REG_SYNC_WORD
    bne     a6, a8, .Mspi_done
    movi    a10, mock_sync_hi
    s8i     a9, a10, 0
    movi    a8, 5
    bltu    a4, a8, .Mspi_done
    l8ui    a9, a2, 4
    movi    a10, mock_sync_lo
    s8i     a9, a10, 0
    retw.n

.Mspi_set_rf:
    l8ui    a8, a2, 1
    l8ui    a9, a2, 2
    l8ui    a10, a2, 3
    l8ui    a11, a2, 4
    slli    a8, a8, 24
    slli    a9, a9, 16
    slli    a10, a10, 8
    or      a8, a8, a9
    or      a8, a8, a10
    or      a8, a8, a11
    movi    a9, mock_frf_word
    s32i    a8, a9, 0
    retw.n

.Mspi_wr_buf:
    addi    a8, a4, -2              /* payload len */
    movi    a9, mock_tx_len
    s32i    a8, a9, 0
    movi    a9, mock_tx_buf
    addi    a10, a2, 2
.Mwbuf_cp:
    beqz    a8, .Mspi_done
    l8ui    a11, a10, 0
    s8i     a11, a9, 0
    addi    a10, a10, 1
    addi    a9, a9, 1
    addi    a8, a8, -1
    j       .Mwbuf_cp

.Mspi_rd_buf:
    beqz    a3, .Mspi_done
    addi    a8, a4, -3              /* bytes requested */
    movi    a9, mock_rx_buf
    addi    a10, a3, 3
.Mrbuf_cp:
    beqz    a8, .Mspi_done
    l8ui    a11, a9, 0
    s8i     a11, a10, 0
    addi    a9, a9, 1
    addi    a10, a10, 1
    addi    a8, a8, -1
    j       .Mrbuf_cp

.Mspi_set_tx:
    /* Record whether FEM was switched to TX (2) before SET_TX */
    movi    a8, mock_fem_mode
    l32i    a9, a8, 0
    movi    a10, mock_tx_fem_was_tx
    s32i    a9, a10, 0
    /* Signal immediate TX_DONE */
    movi    a8, mock_irq_status
    l32i    a9, a8, 0
    movi    a10, SX1262_IRQ_TX_DONE
    or      a9, a9, a10
    s32i    a9, a8, 0
    retw.n

.Mspi_set_cad:
    movi    a8, mock_cad_busy
    l32i    a9, a8, 0
    movi    a10, SX1262_IRQ_CAD_DONE
    beqz    a9, .Mcad_set
    movi    a11, SX1262_IRQ_CAD_DETECTED
    or      a10, a10, a11
.Mcad_set:
    movi    a8, mock_irq_status
    s32i    a10, a8, 0
    retw.n

.Mspi_get_irq:
    beqz    a3, .Mspi_done
    movi    a8, mock_irq_status
    l32i    a9, a8, 0
    extui   a10, a9, 8, 8
    s8i     a10, a3, 2
    s8i     a9, a3, 3
    retw.n

.Mspi_clr_irq:
    l8ui    a8, a2, 1
    l8ui    a9, a2, 2
    slli    a8, a8, 8
    or      a8, a8, a9
    movi    a10, -1
    xor     a8, a8, a10
    movi    a9, mock_irq_status
    l32i    a10, a9, 0
    and     a10, a10, a8
    s32i    a10, a9, 0
    retw.n

.Mspi_rx_st:
    beqz    a3, .Mspi_done
    movi    a8, mock_rx_len
    l32i    a9, a8, 0
    s8i     a9, a3, 2
    movi    a9, 0                   /* rx_ptr = 0 */
    s8i     a9, a3, 3
    retw.n

.Mspi_pkt_st:
    beqz    a3, .Mspi_done
    movi    a8, mock_rx_rssi
    l32i    a9, a8, 0
    s8i     a9, a3, 2
    movi    a8, mock_rx_snr
    l32i    a9, a8, 0
    s8i     a9, a3, 3

.Mspi_done:
    retw.n
    .size hal_spi_xfer, .-hal_spi_xfer
