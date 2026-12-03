/* ============================================================================
 * MeshCore ARM Mock HAL for QEMU SX1262 Radio Driver Verification
 * Emulates SX1262 SPI responses, registers, IRQ status, TX/RX buffers, FEM & reset.
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .bss
    .align 2
    .global mock_cmd_count
mock_cmd_count:     .word 0
    .global mock_cmd_log
mock_cmd_log:       .space 128
    .global mock_reset_count
mock_reset_count:   .word 0
    .global mock_last_fem
mock_last_fem:      .word 0
    .global mock_next_irq
mock_next_irq:      .word 0
    .global mock_rf_freq
mock_rf_freq:       .word 0
    .global mock_img_cal
mock_img_cal:       .space 4
    .global mock_reg_sw
mock_reg_sw:        .space 4
    .global mock_reg_rxgain
mock_reg_rxgain:    .word 0
    .global mock_reg_ocp
mock_reg_ocp:       .word 0
    .global mock_reg_patch
mock_reg_patch:     .word 0
    .global mock_tx_len
mock_tx_len:        .word 0
    .global mock_tx_buf
mock_tx_buf:        .space 256
    .global mock_rx_len
mock_rx_len:        .word 0
    .global mock_rx_buf
mock_rx_buf:        .space 256
    .global mock_pkt_rssi
mock_pkt_rssi:      .word 0
    .global mock_pkt_snr
mock_pkt_snr:       .word 0

    .text

/* void mock_hal_reset_state() */
    .global mock_hal_reset_state
    .type mock_hal_reset_state, %function
    .thumb_func
mock_hal_reset_state:
    movs    r0, #0
    ldr     r1, =mock_cmd_count;    str r0, [r1]
    ldr     r1, =mock_reset_count;  str r0, [r1]
    ldr     r1, =mock_last_fem;     str r0, [r1]
    ldr     r1, =mock_next_irq;     str r0, [r1]
    ldr     r1, =mock_rf_freq;      str r0, [r1]
    ldr     r1, =mock_reg_rxgain;   str r0, [r1]
    ldr     r1, =mock_reg_ocp;      str r0, [r1]
    ldr     r1, =mock_reg_patch;    str r0, [r1]
    ldr     r1, =mock_tx_len;       str r0, [r1]
    ldr     r1, =mock_rx_len;       str r0, [r1]
    /* Default SX1262 reset sync word = 0x1424 */
    ldr     r1, =mock_reg_sw
    movs    r2, #0x14; strb r2, [r1, #0]
    movs    r2, #0x24; strb r2, [r1, #1]
    bx      lr

/* void hal_radio_reset(u32 level) */
    .global hal_radio_reset
    .type hal_radio_reset, %function
    .thumb_func
hal_radio_reset:
    ldr     r1, =mock_reset_count
    ldr     r2, [r1]
    adds    r2, r2, #1
    str     r2, [r1]
    bx      lr

/* u32 hal_radio_busy() -> 0 (always ready in mock) */
    .global hal_radio_busy
    .type hal_radio_busy, %function
    .thumb_func
hal_radio_busy:
    movs    r0, #0
    bx      lr

/* void hal_radio_fem_mode(u32 mode) */
    .global hal_radio_fem_mode
    .type hal_radio_fem_mode, %function
    .thumb_func
hal_radio_fem_mode:
    ldr     r1, =mock_last_fem
    str     r0, [r1]
    bx      lr

/* void hal_delay_ms(u32 ms) */
    .global hal_delay_ms
    .type hal_delay_ms, %function
    .thumb_func
hal_delay_ms:
    bx      lr

/* void hal_spi_xfer(const u8 *tx, u8 *rx, u32 len) */
    .global hal_spi_xfer
    .type hal_spi_xfer, %function
    .thumb_func
hal_spi_xfer:
    push    {r4-r7, lr}
    mov     r4, r0                  /* tx */
    mov     r5, r1                  /* rx */
    mov     r6, r2                  /* len */

    cmp     r6, #0
    beq     .Lmock_done

    /* Zero rx buffer */
    cbz     r5, 1f
    movs    r0, #0
    movs    r1, #0
.Lmock_zrx:
    strb    r1, [r5, r0]
    adds    r0, r0, #1
    cmp     r0, r6
    blo     .Lmock_zrx
1:
    /* Record opcode */
    ldrb    r7, [r4, #0]
    ldr     r0, =mock_cmd_count
    ldr     r1, [r0]
    cmp     r1, #128
    bhs     2f
    ldr     r2, =mock_cmd_log
    strb    r7, [r2, r1]
    adds    r1, r1, #1
    str     r1, [r0]
2:
    /* Dispatch SX1262 opcodes */
    cmp     r7, #SX1262_CMD_READ_REGISTER
    beq     .Lm_read_reg
    cmp     r7, #SX1262_CMD_WRITE_REGISTER
    beq     .Lm_write_reg
    cmp     r7, #SX1262_CMD_SET_RF_FREQUENCY
    beq     .Lm_set_freq
    cmp     r7, #SX1262_CMD_CALIBRATE_IMAGE
    beq     .Lm_cal_img
    cmp     r7, #SX1262_CMD_WRITE_BUFFER
    beq     .Lm_write_buf
    cmp     r7, #SX1262_CMD_GET_IRQ_STATUS
    beq     .Lm_get_irq
    cmp     r7, #SX1262_CMD_GET_RX_BUFFER_STATUS
    beq     .Lm_rx_status
    cmp     r7, #SX1262_CMD_READ_BUFFER
    beq     .Lm_read_buf
    cmp     r7, #SX1262_CMD_GET_PACKET_STATUS
    beq     .Lm_pkt_status
    b       .Lmock_done

.Lm_read_reg:
    /* tx = [0x1D, addr_hi, addr_lo, 0, ...], rx[4..] = reg data */
    ldrb    r0, [r4, #1]
    ldrb    r1, [r4, #2]
    orr     r0, r1, r0, lsl #8
    movw    r1, #SX1262_REG_SYNC_WORD
    cmp     r0, r1
    bne     .Lm_rr_patch
    ldr     r1, =mock_reg_sw
    ldrb    r2, [r1, #0]; strb r2, [r5, #4]
    ldrb    r2, [r1, #1]; strb r2, [r5, #5]
    b       .Lmock_done
.Lm_rr_patch:
    movw    r1, #SX1262_REG_HELTEC_V4_PATCH
    cmp     r0, r1
    bne     .Lmock_done
    ldr     r1, =mock_reg_patch
    ldrb    r2, [r1]
    strb    r2, [r5, #4]
    b       .Lmock_done

.Lm_write_reg:
    /* tx = [0x0D, addr_hi, addr_lo, data...] */
    ldrb    r0, [r4, #1]
    ldrb    r1, [r4, #2]
    orr     r0, r1, r0, lsl #8
    movw    r1, #SX1262_REG_SYNC_WORD
    cmp     r0, r1
    bne     1f
    ldr     r1, =mock_reg_sw
    ldrb    r2, [r4, #3]; strb r2, [r1, #0]
    ldrb    r2, [r4, #4]; strb r2, [r1, #1]
    b       .Lmock_done
1:
    movw    r1, #SX1262_REG_RX_GAIN
    cmp     r0, r1
    bne     2f
    ldr     r1, =mock_reg_rxgain
    ldrb    r2, [r4, #3]; str r2, [r1]
    b       .Lmock_done
2:
    movw    r1, #SX1262_REG_OCP
    cmp     r0, r1
    bne     3f
    ldr     r1, =mock_reg_ocp
    ldrb    r2, [r4, #3]; str r2, [r1]
    b       .Lmock_done
3:
    movw    r1, #SX1262_REG_HELTEC_V4_PATCH
    cmp     r0, r1
    bne     .Lmock_done
    ldr     r1, =mock_reg_patch
    ldrb    r2, [r4, #3]; str r2, [r1]
    b       .Lmock_done

.Lm_set_freq:
    /* tx = [0x86, b3, b2, b1, b0] BE */
    ldrb    r0, [r4, #1]
    ldrb    r1, [r4, #2]
    ldrb    r2, [r4, #3]
    ldrb    r3, [r4, #4]
    orr     r0, r1, r0, lsl #8
    orr     r0, r2, r0, lsl #8
    orr     r0, r3, r0, lsl #8
    ldr     r1, =mock_rf_freq
    str     r0, [r1]
    b       .Lmock_done

.Lm_cal_img:
    ldr     r1, =mock_img_cal
    ldrb    r2, [r4, #1]; strb r2, [r1, #0]
    ldrb    r2, [r4, #2]; strb r2, [r1, #1]
    b       .Lmock_done

.Lm_write_buf:
    /* tx = [0x0E, offset, data[0..len-3]] */
    subs    r2, r6, #2
    ble     .Lmock_done
    ldr     r0, =mock_tx_len
    str     r2, [r0]
    ldr     r1, =mock_tx_buf
    movs    r0, #0
.Lm_wb_cpy:
    adds    r3, r0, #2
    ldrb    r3, [r4, r3]
    strb    r3, [r1, r0]
    adds    r0, r0, #1
    cmp     r0, r2
    blo     .Lm_wb_cpy
    b       .Lmock_done

.Lm_get_irq:
    /* rx[2]=hi, rx[3]=lo */
    ldr     r0, =mock_next_irq
    ldr     r1, [r0]
    lsrs    r2, r1, #8
    strb    r2, [r5, #2]
    strb    r1, [r5, #3]
    b       .Lmock_done

.Lm_rx_status:
    /* rx[2]=len, rx[3]=ptr(0) */
    ldr     r0, =mock_rx_len
    ldr     r1, [r0]
    strb    r1, [r5, #2]
    movs    r1, #0
    strb    r1, [r5, #3]
    b       .Lmock_done

.Lm_read_buf:
    /* tx=[0x1E, ptr, 0, ...], rx[3..] = mock_rx_buf */
    subs    r2, r6, #3
    ble     .Lmock_done
    ldr     r1, =mock_rx_buf
    movs    r0, #0
.Lm_rb_cpy:
    ldrb    r3, [r1, r0]
    adds    r7, r0, #3
    strb    r3, [r5, r7]
    adds    r0, r0, #1
    cmp     r0, r2
    blo     .Lm_rb_cpy
    b       .Lmock_done

.Lm_pkt_status:
    /* rx[2]=rssi_raw, rx[3]=snr_raw, rx[4]=0 */
    ldr     r0, =mock_pkt_rssi
    ldrb    r1, [r0]
    strb    r1, [r5, #2]
    ldr     r0, =mock_pkt_snr
    ldrb    r1, [r0]
    strb    r1, [r5, #3]
    movs    r1, #0
    strb    r1, [r5, #4]

.Lmock_done:
    pop     {r4-r7, pc}
    .size hal_spi_xfer, . - hal_spi_xfer
