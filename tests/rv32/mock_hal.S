/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Mock HAL & Semtech LR2021 SPI Simulator
 * Runs under qemu-riscv32-static to verify lr2021.S command sequences,
 * PA_TABLE_LF, CAD_DET_PEAK, syncword 0x12, calibration, TX FIFO, and RX FIFO!
 * ============================================================================ */

.include "meshcore_consts.inc"

.section .bss.mock_hal, "aw", @nobits
.align 2
.globl mock_cmd_count
mock_cmd_count:         .space 4
.globl mock_cmd_log
mock_cmd_log:           .space 128      /* up to 64 u16 opcodes */
.globl mock_pending_cmd
mock_pending_cmd:       .space 4
.globl mock_irq_flags
mock_irq_flags:         .space 4
.globl mock_cad_irq
mock_cad_irq:           .space 4
.globl mock_reset_count
mock_reset_count:       .space 4
.globl mock_fem_mode
mock_fem_mode:          .space 4
.globl mock_millis
mock_millis:            .space 4

/* Captured radio parameters from SPI commands */
.globl mock_last_freq
mock_last_freq:         .space 4        /* 4 BE bytes from SET_RF_FREQUENCY */
.globl mock_last_mod
mock_last_mod:          .space 4        /* 2 bytes from SET_LORA_MOD_PARAMS */
.globl mock_last_pa
mock_last_pa:           .space 4        /* 3 bytes from SET_PA_CONFIG */
.globl mock_last_txp
mock_last_txp:          .space 4        /* 2 bytes from SET_TX_PARAMS */
.globl mock_last_cad
mock_last_cad:          .space 8        /* 7 bytes from SET_LORA_CAD_PARAMS */
.globl mock_last_sync
mock_last_sync:         .space 4        /* sync word byte */
.globl mock_cal_seen
mock_cal_seen:          .space 4        /* bit0=CALIBRATE, bit1=CALIB_FRONT_END */

/* Captured TX FIFO & injected RX FIFO */
.globl mock_tx_len
mock_tx_len:            .space 4
.globl mock_tx_fifo
mock_tx_fifo:           .space 260
.globl mock_rx_len
mock_rx_len:            .space 4
.globl mock_rx_snr
mock_rx_snr:            .space 4
.globl mock_rx_rssi
mock_rx_rssi:           .space 4
.globl mock_rx_fifo
mock_rx_fifo:           .space 260

/* ----------------------------------------------------------------------------
 * void mock_hal_reset() — zeroes all mock state
 * ---------------------------------------------------------------------------- */
.section .text.mock_hal_reset, "ax", @progbits
.balign 4
.globl mock_hal_reset
.type mock_hal_reset, @function
mock_hal_reset:
    la      t0, mock_cmd_count
    la      t1, mock_rx_fifo + 260
.Lmr_loop:
    bgeu    t0, t1, .Lmr_done
    sw      zero, 0(t0)
    addi    t0, t0, 4
    j       .Lmr_loop
.Lmr_done:
    ret
.size mock_hal_reset, .-mock_hal_reset

/* ----------------------------------------------------------------------------
 * void mock_hal_inject_rx(const u8 *data, u32 len, i8 snr, u8 rssi, u32 irq)
 *   a0 = data, a1 = len, a2 = snr, a3 = rssi, a4 = irq
 * ---------------------------------------------------------------------------- */
.section .text.mock_hal_inject_rx, "ax", @progbits
.balign 4
.globl mock_hal_inject_rx
.type mock_hal_inject_rx, @function
mock_hal_inject_rx:
    la      t0, mock_rx_len
    sw      a1, 0(t0)
    la      t0, mock_rx_snr
    sw      a2, 0(t0)
    la      t0, mock_rx_rssi
    sw      a3, 0(t0)
    la      t0, mock_irq_flags
    sw      a4, 0(t0)
    la      t0, mock_rx_fifo
    li      t1, 0
.Lmir_copy:
    bgeu    t1, a1, .Lmir_done
    add     t2, a0, t1
    lbu     t3, 0(t2)
    add     t4, t0, t1
    sb      t3, 0(t4)
    addi    t1, t1, 1
    j       .Lmir_copy
.Lmir_done:
    ret
.size mock_hal_inject_rx, .-mock_hal_inject_rx

/* ----------------------------------------------------------------------------
 * void mock_hal_set_cad_irq(u32 irq_val)
 * ---------------------------------------------------------------------------- */
.section .text.mock_hal_set_cad_irq, "ax", @progbits
.balign 4
.globl mock_hal_set_cad_irq
.type mock_hal_set_cad_irq, @function
mock_hal_set_cad_irq:
    la      t0, mock_cad_irq
    sw      a0, 0(t0)
    ret
.size mock_hal_set_cad_irq, .-mock_hal_set_cad_irq

/* ----------------------------------------------------------------------------
 * void hal_spi_xfer(const u8 *tx, u8 *rx, u32 len)
 *   Simulates LR2021 16-bit SPI protocol accurately.
 * ---------------------------------------------------------------------------- */
.section .text.hal_spi_xfer, "ax", @progbits
.balign 4
.globl hal_spi_xfer
.type hal_spi_xfer, @function
hal_spi_xfer:
    li      t0, 2
    bltu    a2, t0, .Lmx_ret

    /* Read 16-bit BE opcode from tx[0..1] (0x0000 if tx == NULL) */
    li      t1, 0
    beqz    a0, .Lmx_got_op
    lbu     t1, 0(a0)
    lbu     t2, 1(a0)
    slli    t1, t1, 8
    or      t1, t1, t2                  /* t1 = opcode */

.Lmx_got_op:
    /* If opcode == 0x0000 (NOP), serve pending read response or IRQ status */
    bnez    t1, .Lmx_cmd

    beqz    a1, .Lmx_ret                /* wake-up NOP (rx == NULL) */
    /* Default stat1 = 0x04 (valid chip status), stat2 = 0x00 */
    li      t0, 0x04
    sb      t0, 0(a1)
    sb      zero, 1(a1)

    la      t2, mock_pending_cmd
    lw      t3, 0(t2)
    sw      zero, 0(t2)                 /* consume pending read */

    /* Pending GET_VERSION (0x0101) -> major=0x01, minor=0x19 */
    li      t0, LR2021_CMD_GET_VERSION
    bne     t3, t0, .Lmx_nop_err
    li      t0, 0x01
    sb      t0, 2(a1)
    li      t0, 0x19
    sb      t0, 3(a1)
    ret

.Lmx_nop_err:
    /* Pending GET_ERRORS (0x0110) -> 0x0000 */
    li      t0, LR2021_CMD_GET_ERRORS
    bne     t3, t0, .Lmx_nop_rxlen
    sb      zero, 2(a1)
    sb      zero, 3(a1)
    ret

.Lmx_nop_rxlen:
    /* Pending GET_RX_PKT_LENGTH (0x0212) -> BE16(mock_rx_len) */
    li      t0, LR2021_CMD_GET_RX_PKT_LENGTH
    bne     t3, t0, .Lmx_nop_pktst
    la      t4, mock_rx_len
    lw      t4, 0(t4)
    srli    t5, t4, 8
    sb      t5, 2(a1)
    sb      t4, 3(a1)
    ret

.Lmx_nop_pktst:
    /* Pending GET_LORA_PKT_STATUS (0x022A) -> 6 bytes, st[2]=snr, st[3]=rssi */
    li      t0, LR2021_CMD_GET_LORA_PKT_STATUS
    bne     t3, t0, .Lmx_nop_irq
    sb      zero, 2(a1)
    sb      zero, 3(a1)
    la      t4, mock_rx_snr
    lw      t4, 0(t4)
    sb      t4, 4(a1)                   /* st[2] = snr_x4 */
    la      t4, mock_rx_rssi
    lw      t4, 0(t4)
    sb      t4, 5(a1)                   /* st[3] = rssi_abs */
    sb      zero, 6(a1)
    sb      zero, 7(a1)
    ret

.Lmx_nop_irq:
    /* Plain 6-byte NOP IRQ read -> BE32(mock_irq_flags) at rx[2..5] */
    li      t0, 6
    bltu    a2, t0, .Lmx_ret
    la      t4, mock_irq_flags
    lw      t4, 0(t4)
    srli    t5, t4, 24
    sb      t5, 2(a1)
    srli    t5, t4, 16
    sb      t5, 3(a1)
    srli    t5, t4, 8
    sb      t5, 4(a1)
    sb      t4, 5(a1)
    ret

    /* --- Non-zero 16-bit command --- */
.Lmx_cmd:
    /* Record opcode in mock_cmd_log (up to 64 entries) */
    la      t2, mock_cmd_count
    lw      t3, 0(t2)
    li      t4, 64
    bgeu    t3, t4, .Lmx_dispatch
    la      t4, mock_cmd_log
    slli    t5, t3, 1
    add     t4, t4, t5
    sh      t1, 0(t4)
    addi    t3, t3, 1
    sw      t3, 0(t2)

.Lmx_dispatch:
    /* Read-type commands set mock_pending_cmd */
    li      t0, LR2021_CMD_GET_VERSION
    beq     t1, t0, .Lmx_set_pending
    li      t0, LR2021_CMD_GET_ERRORS
    beq     t1, t0, .Lmx_set_pending
    li      t0, LR2021_CMD_GET_RX_PKT_LENGTH
    beq     t1, t0, .Lmx_set_pending
    li      t0, LR2021_CMD_GET_LORA_PKT_STATUS
    beq     t1, t0, .Lmx_set_pending

    /* WRITE_TX_FIFO (0x0002) */
    li      t0, LR2021_CMD_WRITE_TX_FIFO
    bne     t1, t0, .Lmx_chk_rdfifo
    addi    t2, a2, -2
    la      t3, mock_tx_len
    sw      t2, 0(t3)
    la      t3, mock_tx_fifo
    li      t4, 0
.Lmx_wtx_loop:
    bgeu    t4, t2, .Lmx_ret
    add     t5, a0, t4
    lbu     t5, 2(t5)
    add     t6, t3, t4
    sb      t5, 0(t6)
    addi    t4, t4, 1
    j       .Lmx_wtx_loop

.Lmx_chk_rdfifo:
    /* READ_RX_FIFO (0x0001): single transaction -> rx[2..len] */
    li      t0, LR2021_CMD_READ_RX_FIFO
    bne     t1, t0, .Lmx_chk_clr_irq
    beqz    a1, .Lmx_ret
    addi    t2, a2, -2
    la      t3, mock_rx_fifo
    li      t4, 0
.Lmx_rrx_loop:
    bgeu    t4, t2, .Lmx_ret
    add     t5, t3, t4
    lbu     t5, 0(t5)
    add     t6, a1, t4
    sb      t5, 2(t6)
    addi    t4, t4, 1
    j       .Lmx_rrx_loop

.Lmx_chk_clr_irq:
    /* CLEAR_IRQ (0x0116) */
    li      t0, LR2021_CMD_CLEAR_IRQ
    bne     t1, t0, .Lmx_chk_cal
    lbu     t2, 2(a0)
    lbu     t3, 3(a0)
    lbu     t4, 4(a0)
    lbu     t5, 5(a0)
    slli    t2, t2, 24
    slli    t3, t3, 16
    slli    t4, t4, 8
    or      t2, t2, t3
    or      t4, t4, t5
    or      t2, t2, t4                  /* mask */
    not     t2, t2
    la      t3, mock_irq_flags
    lw      t4, 0(t3)
    and     t4, t4, t2
    sw      t4, 0(t3)
    ret

.Lmx_chk_cal:
    li      t0, LR2021_CMD_CALIBRATE
    bne     t1, t0, .Lmx_chk_fe
    la      t2, mock_cal_seen
    lw      t3, 0(t2)
    ori     t3, t3, 1
    sw      t3, 0(t2)
    ret

.Lmx_chk_fe:
    li      t0, LR2021_CMD_CALIB_FRONT_END
    bne     t1, t0, .Lmx_chk_freq
    la      t2, mock_cal_seen
    lw      t3, 0(t2)
    ori     t3, t3, 2
    sw      t3, 0(t2)
    ret

.Lmx_chk_freq:
    li      t0, LR2021_CMD_SET_RF_FREQUENCY
    bne     t1, t0, .Lmx_chk_mod
    la      t2, mock_last_freq
    lbu     t3, 2(a0)
    sb      t3, 0(t2)
    lbu     t3, 3(a0)
    sb      t3, 1(t2)
    lbu     t3, 4(a0)
    sb      t3, 2(t2)
    lbu     t3, 5(a0)
    sb      t3, 3(t2)
    ret

.Lmx_chk_mod:
    li      t0, LR2021_CMD_SET_LORA_MOD_PARAMS
    bne     t1, t0, .Lmx_chk_sync
    la      t2, mock_last_mod
    lbu     t3, 2(a0)
    sb      t3, 0(t2)
    lbu     t3, 3(a0)
    sb      t3, 1(t2)
    ret

.Lmx_chk_sync:
    li      t0, LR2021_CMD_SET_LORA_SYNCWORD
    bne     t1, t0, .Lmx_chk_pa
    la      t2, mock_last_sync
    lbu     t3, 2(a0)
    sw      t3, 0(t2)
    ret

.Lmx_chk_pa:
    li      t0, LR2021_CMD_SET_PA_CONFIG
    bne     t1, t0, .Lmx_chk_txp
    la      t2, mock_last_pa
    lbu     t3, 2(a0)
    sb      t3, 0(t2)
    lbu     t3, 3(a0)
    sb      t3, 1(t2)
    lbu     t3, 4(a0)
    sb      t3, 2(t2)
    ret

.Lmx_chk_txp:
    li      t0, LR2021_CMD_SET_TX_PARAMS
    bne     t1, t0, .Lmx_chk_cadp
    la      t2, mock_last_txp
    lbu     t3, 2(a0)
    sb      t3, 0(t2)
    lbu     t3, 3(a0)
    sb      t3, 1(t2)
    ret

.Lmx_chk_cadp:
    li      t0, LR2021_CMD_SET_LORA_CAD_PARAMS
    bne     t1, t0, .Lmx_chk_settx
    la      t2, mock_last_cad
    li      t3, 0
    li      t4, 7
.Lmx_cadp_cp:
    add     t5, a0, t3
    lbu     t5, 2(t5)
    add     t6, t2, t3
    sb      t5, 0(t6)
    addi    t3, t3, 1
    bltu    t3, t4, .Lmx_cadp_cp
    ret

.Lmx_chk_settx:
    /* SET_TX (0x020D) -> assert IRQ_TX_DONE (1 << 19) */
    li      t0, LR2021_CMD_SET_TX
    bne     t1, t0, .Lmx_chk_setcad
    la      t2, mock_irq_flags
    li      t3, (1 << 19)
    sw      t3, 0(t2)
    ret

.Lmx_chk_setcad:
    /* SET_LORA_CAD (0x0228) -> assert mock_cad_irq */
    li      t0, LR2021_CMD_SET_LORA_CAD
    bne     t1, t0, .Lmx_ret
    la      t2, mock_cad_irq
    lw      t3, 0(t2)
    la      t2, mock_irq_flags
    sw      t3, 0(t2)
    ret

.Lmx_set_pending:
    la      t2, mock_pending_cmd
    sw      t1, 0(t2)
.Lmx_ret:
    ret
.size hal_spi_xfer, .-hal_spi_xfer

/* ----------------------------------------------------------------------------
 * Remaining HAL callbacks for QEMU tests
 * ---------------------------------------------------------------------------- */
.section .text.mock_hal_misc, "ax", @progbits
.balign 4
.globl hal_radio_reset
.type hal_radio_reset, @function
hal_radio_reset:
    la      t0, mock_reset_count
    lw      t1, 0(t0)
    addi    t1, t1, 1
    sw      t1, 0(t0)
    ret
.size hal_radio_reset, .-hal_radio_reset

.globl hal_radio_busy
.type hal_radio_busy, @function
hal_radio_busy:
    li      a0, 0                       /* always ready */
    ret
.size hal_radio_busy, .-hal_radio_busy

.globl hal_radio_fem_mode
.type hal_radio_fem_mode, @function
hal_radio_fem_mode:
    la      t0, mock_fem_mode
    sw      a0, 0(t0)
    ret
.size hal_radio_fem_mode, .-hal_radio_fem_mode

.globl hal_delay_ms
.type hal_delay_ms, @function
hal_delay_ms:
    la      t0, mock_millis
    lw      t1, 0(t0)
    add     t1, t1, a0
    sw      t1, 0(t0)
    ret
.size hal_delay_ms, .-hal_delay_ms

.globl hal_millis
.type hal_millis, @function
hal_millis:
    la      t0, mock_millis
    lw      a0, 0(t0)
    ret
.size hal_millis, .-hal_millis

.globl hal_read_batt_mv
.type hal_read_batt_mv, @function
hal_read_batt_mv:
    li      a0, 0
    ret
.size hal_read_batt_mv, .-hal_read_batt_mv
