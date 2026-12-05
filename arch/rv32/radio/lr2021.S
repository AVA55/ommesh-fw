/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Semtech LR2021 LoRa Radio Driver
 * Matches C:\projects\meshcore_rust\firmware\fw-core\src\lr2021.rs
 * Exports:
 *   lr2021_init(const RadioParams *cfg) -> u32 (0=ok, err)
 *   lr2021_set_rx() -> u32
 *   lr2021_tx(const u8 *buf, u32 len) -> u32
 *   lr2021_poll_rx(u8 *buf, u32 max_len, i8 *out_snr, u8 *out_rssi) -> i32
 *   lr2021_cad() -> u32 (1=busy, 0=clear)
 * HAL callbacks used:
 *   hal_spi_xfer(const u8 *tx, u8 *rx, u32 len)
 *   hal_radio_reset(u32 level)
 *   hal_radio_busy() -> u32
 *   hal_radio_fem_mode(u32 mode)
 *   hal_delay_ms(u32 ms)
 * ============================================================================ */

.include "meshcore_consts.inc"

/* LR2021 IRQ bitmasks */
.equ LR_IRQ_PREAMBLE_DET,       (1 << 5)
.equ LR_IRQ_HEADER_VALID,       (1 << 6)
.equ LR_IRQ_CAD_DETECTED,       (1 << 7)
.equ LR_IRQ_HDR_CRC_ERR,        (1 << 9)
.equ LR_IRQ_RX_DONE,            (1 << 18)
.equ LR_IRQ_TX_DONE,            (1 << 19)
.equ LR_IRQ_CAD_DONE,           (1 << 20)
.equ LR_IRQ_TIMEOUT,            (1 << 21)
.equ LR_IRQ_CRC_ERROR,          (1 << 22)

.equ LR_IRQ_DIO_PIN,            11      /* Waveshare Core2021-HF DIO11 */
.equ LR_DIO_FUNC_IRQ_PD,        0x11    /* DIO_FUNCTION_IRQ(0x10) | PULL_DOWN(0x01) */
.equ LR_STANDBY_RC,             0x00
.equ LR_FALLBACK_STBY_RC,       0x01
.equ LR_PACKET_TYPE_LORA,       0x00
.equ LR_CALIBRATE_ALL,          0x6F
.equ LR_SYNC_WORD_PRIVATE,      0x12
.equ LR_PA_RAMP_48U,            0x05
.equ LR_PA_HF_DC_UNUSED,        0x10
.equ LR_RX_BOOST_LEVEL,         7
.equ LR_ERR_CALIBRATION,        0xFCF8
.equ LR_ERR_SRC_SATURATION,     (1 << 14)

/* ----------------------------------------------------------------------------
 * Read-only lookup tables (exact match to lr2021.rs)
 * ---------------------------------------------------------------------------- */
.section .rodata.lr2021_tables, "a", @progbits
.align 2

/* Sub-GHz PA settings for -9..=22 dBm: (duty_cycle, slices, pa_val) */
.Lpa_table_lf:
    .byte 1,1,8,   2,2,1,   2,2,3,   2,2,5,   1,2,13,  2,1,13,  2,2,11,  2,2,13
    .byte 3,1,12,  1,1,18,  1,1,20,  1,1,23,  1,1,27,  1,1,33,  1,2,26,  1,2,31
    .byte 1,3,27,  1,1,37,  1,2,40,  2,1,38,  2,2,39,  2,4,40,  2,7,41,  3,2,39
    .byte 3,3,39,  3,6,38,  4,3,37,  4,5,37,  4,7,38,  5,3,37,  5,6,37,  6,7,35

/* CAD detection peak by SF5..12 for 2 symbols */
.Lcad_det_peak:
    .byte 56, 56, 56, 58, 58, 60, 64, 68

.align 2
/* LoRa BW table: 12 entries of (u32 bw_hz, u32 code) */
.Lbw_table:
    .word 31250,   0x02
    .word 41670,   0x0A
    .word 62500,   0x03
    .word 83340,   0x0B
    .word 101563,  0x0C
    .word 125000,  0x04
    .word 203125,  0x0D
    .word 250000,  0x05
    .word 406250,  0x0E
    .word 500000,  0x06
    .word 812500,  0x0F
    .word 1000000, 0x07

/* SF6 legacy mode off register write args (11 bytes) */
.Lsf6_legacy_off:
    .byte 0xF3, 0x0A, 0x14              /* REG_LORA_MODEM_TXRX_CFG0 */
    .byte 0x00, 0x0C, 0x00, 0x00        /* mask = 3 << 18 */
    .byte 0x00, 0x00, 0x00, 0x00        /* val  = 0 */

/* ----------------------------------------------------------------------------
 * Driver state in .bss (24 bytes)
 *   +0..15:  RadioParams cfg copy
 *   +16..19: cal_freq_hz
 *   +20:     initialized flag
 * ---------------------------------------------------------------------------- */
.section .bss.lr2021_state, "aw", @nobits
.align 2
.Llr_state:
    .space 24

/* ----------------------------------------------------------------------------
 * Internal helpers
 * ---------------------------------------------------------------------------- */
.section .text.lr2021_helpers, "ax", @progbits
.balign 4

/* u32 .Llr_wait_busy(u32 timeout_ms) -> 0=ready, 1=timeout */
.Llr_wait_busy:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0
.Lwb_loop:
    call    hal_radio_busy
    beqz    a0, .Lwb_ok
    beqz    s0, .Lwb_timeout
    li      a0, 1
    call    hal_delay_ms
    addi    s0, s0, -1
    j       .Lwb_loop
.Lwb_ok:
    li      a0, 0
    j       .Lwb_ret
.Lwb_timeout:
    li      a0, 1
.Lwb_ret:
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    addi    sp, sp, 16
    ret

/* u32 .Llr_write(u16 cmd, const u8 *args, u32 len) -> 0=ok, err
 * Supports len <= 16 (control commands; TX FIFO handled directly in lr2021_tx). */
.Llr_write:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)

    mv      s0, a0                      /* cmd */
    mv      s1, a1                      /* args */
    mv      s2, a2                      /* len */

    li      a0, 50
    call    .Llr_wait_busy
    bnez    a0, .Lwr_ret

    /* Build [cmd_hi, cmd_lo, args[0..len]] on sp[0..] */
    srli    t0, s0, 8
    sb      t0, 0(sp)
    sb      s0, 1(sp)
    beqz    s2, .Lwr_xfer
    li      t1, 0
.Lwr_copy:
    add     t2, s1, t1
    lbu     t2, 0(t2)
    add     t3, sp, t1
    sb      t2, 2(t3)
    addi    t1, t1, 1
    bltu    t1, s2, .Lwr_copy

.Lwr_xfer:
    mv      a0, sp
    li      a1, 0
    addi    a2, s2, 2
    call    hal_spi_xfer
    li      a0, 0

.Lwr_ret:
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    addi    sp, sp, 48
    ret

/* u32 .Llr_read(u16 cmd, const u8 *args, u32 arg_len, u8 *out, u32 out_len)
 *   Returns 0=ok, 1=busy, 2=not_found (stat1==0x00 || stat1==0xFF).
 *   Supports out_len <= 16. */
.Llr_read:
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)

    mv      s0, a3                      /* out */
    mv      s1, a4                      /* out_len */

    /* Phase 1: write command + args */
    call    .Llr_write
    bnez    a0, .Lrd_ret

    /* Phase 2: wait busy, then NOP read of (2 + out_len) bytes */
    li      a0, 50
    call    .Llr_wait_busy
    bnez    a0, .Lrd_ret

    /* Zero tx_buf at sp[0..19] */
    sw      zero, 0(sp)
    sw      zero, 4(sp)
    sw      zero, 8(sp)
    sw      zero, 12(sp)
    sw      zero, 16(sp)

    mv      a0, sp                      /* tx = zeros */
    addi    a1, sp, 24                  /* rx = sp[24..43] */
    addi    a2, s1, 2
    call    hal_spi_xfer

    /* Validate stat1 = rx[0] (must not be 0x00 or 0xFF) */
    lbu     t0, 24(sp)
    beqz    t0, .Lrd_notfound
    li      t1, 0xFF
    beq     t0, t1, .Lrd_notfound

    /* Copy rx[2 .. 2+out_len] to out */
    beqz    s1, .Lrd_ok
    li      t1, 0
.Lrd_copy:
    addi    t2, sp, 26
    add     t2, t2, t1
    lbu     t3, 0(t2)
    add     t4, s0, t1
    sb      t3, 0(t4)
    addi    t1, t1, 1
    bltu    t1, s1, .Lrd_copy

.Lrd_ok:
    li      a0, 0
    j       .Lrd_ret
.Lrd_notfound:
    li      a0, 2
.Lrd_ret:
    lw      ra, 60(sp)
    lw      s0, 56(sp)
    lw      s1, 52(sp)
    addi    sp, sp, 64
    ret

/* u32 .Llr_irq_status() -> a0 = irq32 (or 0 on busy timeout) */
.Llr_irq_status:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    li      a0, 50
    call    .Llr_wait_busy
    bnez    a0, .Lirq_zero

    sw      zero, 0(sp)
    sw      zero, 4(sp)
    mv      a0, sp                      /* 6 NOP bytes */
    addi    a1, sp, 8                   /* rx[0..5] */
    li      a2, 6
    call    hal_spi_xfer

    /* irq = BE32(rx[2..5]) */
    lbu     t0, 10(sp)
    lbu     t1, 11(sp)
    lbu     t2, 12(sp)
    lbu     t3, 13(sp)
    slli    t0, t0, 24
    slli    t1, t1, 16
    slli    t2, t2, 8
    or      t0, t0, t1
    or      t2, t2, t3
    or      a0, t0, t2
    j       .Lirq_ret
.Lirq_zero:
    li      a0, 0
.Lirq_ret:
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* u32 .Llr_clear_irq(u32 mask) */
.Llr_clear_irq:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    srli    t0, a0, 24
    sb      t0, 0(sp)
    srli    t0, a0, 16
    sb      t0, 1(sp)
    srli    t0, a0, 8
    sb      t0, 2(sp)
    sb      a0, 3(sp)
    li      a0, LR2021_CMD_CLEAR_IRQ
    mv      a1, sp
    li      a2, 4
    call    .Llr_write
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* u32 .Llr_set_irq(u32 mask) */
.Llr_set_irq:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    li      t0, LR_IRQ_DIO_PIN
    sb      t0, 0(sp)
    srli    t0, a0, 24
    sb      t0, 1(sp)
    srli    t0, a0, 16
    sb      t0, 2(sp)
    srli    t0, a0, 8
    sb      t0, 3(sp)
    sb      a0, 4(sp)
    li      a0, LR2021_CMD_SET_DIO_IRQ_CONFIG
    mv      a1, sp
    li      a2, 5
    call    .Llr_write
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* u32 .Llr_standby() */
.Llr_standby:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    /* Wake NOP pulls NSS low without waiting on busy */
    sh      zero, 0(sp)
    mv      a0, sp
    li      a1, 0
    li      a2, 2
    call    hal_spi_xfer
    li      t0, LR_STANDBY_RC
    sb      t0, 0(sp)
    li      a0, LR2021_CMD_SET_STANDBY
    mv      a1, sp
    li      a2, 1
    call    .Llr_write
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* u32 .Llr_set_pkt_params(u8 payload_len) */
.Llr_set_pkt_params:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    la      t0, .Llr_state
    lhu     t1, RCFG_OFF_PREAMBLE(t0)
    bnez    t1, .Lspp_pre_ok
    lbu     t2, RCFG_OFF_SF(t0)
    li      t3, 8
    li      t1, 32
    bleu    t2, t3, .Lspp_pre_ok
    li      t1, 16
.Lspp_pre_ok:
    srli    t2, t1, 8
    sb      t2, 0(sp)
    sb      t1, 1(sp)
    sb      a0, 2(sp)                   /* payload_len */
    li      t2, 0x02                    /* explicit header, CRC on, standard IQ */
    sb      t2, 3(sp)
    li      a0, LR2021_CMD_SET_LORA_PKT_PARAMS
    mv      a1, sp
    li      a2, 4
    call    .Llr_write
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* u8 .Llr_bw_code(u32 bw_hz) -> nearest match code from .Lbw_table */
.Llr_bw_code:
    la      t0, .Lbw_table
    li      t1, 12                      /* 12 entries */
    li      t2, -1                      /* best_diff = 0xFFFFFFFF */
    li      t3, 0x03                    /* best_code = 62.5 kHz default */
.Lbw_loop:
    lw      t4, 0(t0)                   /* table bw_hz */
    lw      t5, 4(t0)                   /* table code */
    sub     t6, t4, a0
    bgez    t6, .Lbw_abs
    neg     t6, t6
.Lbw_abs:
    bgeu    t6, t2, .Lbw_next
    mv      t2, t6
    mv      t3, t5
.Lbw_next:
    addi    t0, t0, 8
    addi    t1, t1, -1
    bnez    t1, .Lbw_loop
    mv      a0, t3
    ret

/* ----------------------------------------------------------------------------
 * u32 lr2021_init(const RadioParams *cfg)
 *   a0 = cfg -> returns 0 on success, non-zero on error.
 * ---------------------------------------------------------------------------- */
.section .text.lr2021_init, "ax", @progbits
.balign 4
.globl lr2021_init
.type lr2021_init, @function
lr2021_init:
    beqz    a0, .Linit_err_arg

    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)

    /* Copy 16-byte RadioParams into .Llr_state */
    la      s0, .Llr_state
    lw      t0, 0(a0)
    sw      t0, 0(s0)
    lw      t0, 4(a0)
    sw      t0, 4(s0)
    lw      t0, 8(a0)
    sw      t0, 8(s0)
    lw      t0, 12(a0)
    sw      t0, 12(s0)
    sw      zero, 16(s0)                /* cal_freq_hz = 0 */

    /* Hardware reset pulse: LOW 10ms -> HIGH 300ms -> wait busy 3000ms */
    li      a0, 0
    call    hal_radio_reset
    li      a0, 10
    call    hal_delay_ms
    li      a0, 1
    call    hal_radio_reset
    li      a0, 300
    call    hal_delay_ms
    li      a0, 3000
    call    .Llr_wait_busy
    bnez    a0, .Linit_ret

    /* GET_VERSION (0x0101) -> verify major == 0x01 */
    li      a0, LR2021_CMD_GET_VERSION
    li      a1, 0
    li      a2, 0
    mv      a3, sp
    li      a4, 2
    call    .Llr_read
    bnez    a0, .Linit_ret
    lbu     t0, 0(sp)
    li      t1, 0x01
    bne     t0, t1, .Linit_notfound

    /* Standby RC */
    call    .Llr_standby
    bnez    a0, .Linit_ret

    /* Optional TCXO mode if cfg->flags & 0x02 */
    lbu     t0, RCFG_OFF_FLAGS(s0)
    andi    t0, t0, 0x02
    beqz    t0, .Linit_no_tcxo
    li      t0, 0x02                    /* 1.8V TCXO tune */
    sb      t0, 0(sp)
    sb      zero, 1(sp)
    sb      zero, 2(sp)
    sb      zero, 3(sp)
    li      t0, 164                     /* 5 ms startup in 30.52 us steps */
    sb      t0, 4(sp)
    li      a0, LR2021_CMD_SET_TCXO_MODE
    mv      a1, sp
    li      a2, 5
    call    .Llr_write
    bnez    a0, .Linit_ret
.Linit_no_tcxo:

    /* SET_FALLBACK_MODE = FALLBACK_STBY_RC (0x01) */
    li      t0, LR_FALLBACK_STBY_RC
    sb      t0, 0(sp)
    li      a0, LR2021_CMD_SET_FALLBACK_MODE
    mv      a1, sp
    li      a2, 1
    call    .Llr_write
    bnez    a0, .Linit_ret

    /* CLEAR_IRQ(ALL) */
    li      a0, -1
    call    .Llr_clear_irq
    bnez    a0, .Linit_ret

    /* SET_DIO_FUNCTION(DIO11, IRQ | PULL_DOWN) */
    li      t0, LR_IRQ_DIO_PIN
    sb      t0, 0(sp)
    li      t0, LR_DIO_FUNC_IRQ_PD
    sb      t0, 1(sp)
    li      a0, LR2021_CMD_SET_DIO_FUNCTION
    mv      a1, sp
    li      a2, 2
    call    .Llr_write
    bnez    a0, .Linit_ret

    /* CALIBRATE(0x6F) + 5ms + wait busy 200ms */
    li      t0, LR_CALIBRATE_ALL
    sb      t0, 0(sp)
    li      a0, LR2021_CMD_CALIBRATE
    mv      a1, sp
    li      a2, 1
    call    .Llr_write
    bnez    a0, .Linit_ret
    li      a0, 5
    call    hal_delay_ms
    li      a0, 200
    call    .Llr_wait_busy
    bnez    a0, .Linit_ret

    /* Check & clear post-calibration errors */
    li      a0, LR2021_CMD_GET_ERRORS
    li      a1, 0
    li      a2, 0
    mv      a3, sp
    li      a4, 2
    call    .Llr_read
    bnez    a0, .Linit_ret
    lbu     t0, 0(sp)
    lbu     t1, 1(sp)
    or      t0, t0, t1
    beqz    t0, .Linit_cal_clean
    li      a0, LR2021_CMD_CLEAR_ERRORS
    li      a1, 0
    li      a2, 0
    call    .Llr_write
    bnez    a0, .Linit_ret
.Linit_cal_clean:

    /* SET_PACKET_TYPE(LORA = 0x00) */
    sb      zero, 0(sp)
    li      a0, LR2021_CMD_SET_PACKET_TYPE
    mv      a1, sp
    li      a2, 1
    call    .Llr_write
    bnez    a0, .Linit_ret

    /* Disable SF6 legacy mode via WRITE_REG_MEM_MASK32 (0x0105) */
    li      a0, LR2021_CMD_WRITE_REG_MEM_MASK32
    la      a1, .Lsf6_legacy_off
    li      a2, 11
    call    .Llr_write
    bnez    a0, .Linit_ret

    /* Front-end image calibration (0x0123), up to 10 retries on SRC_SATURATION */
    lw      t0, RCFG_OFF_FREQ_HZ(s0)
    li      t1, 2000000
    add     t2, t0, t1
    li      t1, 4000000
    divu    s1, t2, t1                  /* (freq_mhz / 4 + 0.5) */
    li      t1, 1500000000
    bleu    t0, t1, .Linit_fe_lf
    li      t1, 0x8000
    or      s1, s1, t1
.Linit_fe_lf:
    li      s2, 10                      /* retry counter */
.Linit_fe_loop:
    srli    t0, s1, 8
    sb      t0, 0(sp)
    sb      s1, 1(sp)
    sb      zero, 2(sp)
    sb      zero, 3(sp)
    sb      zero, 4(sp)
    sb      zero, 5(sp)
    li      a0, LR2021_CMD_CALIB_FRONT_END
    mv      a1, sp
    li      a2, 6
    call    .Llr_write
    bnez    a0, .Linit_ret
    li      a0, 200
    call    .Llr_wait_busy
    bnez    a0, .Linit_ret

    li      a0, LR2021_CMD_GET_ERRORS
    li      a1, 0
    li      a2, 0
    mv      a3, sp
    li      a4, 2
    call    .Llr_read
    bnez    a0, .Linit_ret
    lbu     t0, 0(sp)
    lbu     t1, 1(sp)
    slli    t0, t0, 8
    or      t0, t0, t1                  /* errs */
    li      t1, LR_ERR_CALIBRATION
    and     t2, t0, t1
    beqz    t2, .Linit_fe_ok

    /* Save errs across CLEAR_ERRORS */
    sw      t0, 16(sp)
    li      a0, LR2021_CMD_CLEAR_ERRORS
    li      a1, 0
    li      a2, 0
    call    .Llr_write
    lw      t0, 16(sp)
    li      t1, LR_ERR_SRC_SATURATION
    and     t2, t0, t1
    beqz    t2, .Linit_fe_fail
    addi    s2, s2, -1
    bnez    s2, .Linit_fe_loop
.Linit_fe_fail:
    li      a0, 5
    j       .Linit_ret

.Linit_fe_ok:
    lw      t0, RCFG_OFF_FREQ_HZ(s0)
    sw      t0, 16(s0)                  /* record cal_freq_hz */

    /* SET_RF_FREQUENCY (0x0200): 4-byte BE freq_hz */
    srli    t1, t0, 24
    sb      t1, 0(sp)
    srli    t1, t0, 16
    sb      t1, 1(sp)
    srli    t1, t0, 8
    sb      t1, 2(sp)
    sb      t0, 3(sp)
    li      a0, LR2021_CMD_SET_RF_FREQUENCY
    mv      a1, sp
    li      a2, 4
    call    .Llr_write
    bnez    a0, .Linit_ret

    /* SET_LORA_MOD_PARAMS (0x0220): [(sf<<4)|bw_code, ((cr-4)<<4)|ldro] */
    lw      a0, RCFG_OFF_BW_HZ(s0)
    call    .Llr_bw_code                /* a0 = bw_code */
    lbu     t0, RCFG_OFF_SF(s0)
    slli    t1, t0, 4
    or      t1, t1, a0
    sb      t1, 0(sp)

    /* ldro = ((1 << sf) * 125 >= 2 * bw_hz) */
    li      t2, 1
    sll     t2, t2, t0
    li      t3, 125
    mul     t2, t2, t3
    lw      t3, RCFG_OFF_BW_HZ(s0)
    slli    t3, t3, 1
    sltu    t4, t2, t3
    xori    t4, t4, 1                   /* ldro (0 or 1) */

    lbu     t2, RCFG_OFF_CR(s0)
    li      t3, 5
    bgeu    t2, t3, .Linit_cr_lo
    mv      t2, t3
.Linit_cr_lo:
    li      t3, 8
    bleu    t2, t3, .Linit_cr_hi
    mv      t2, t3
.Linit_cr_hi:
    addi    t2, t2, -4
    slli    t2, t2, 4
    or      t2, t2, t4
    sb      t2, 1(sp)

    li      a0, LR2021_CMD_SET_LORA_MOD_PARAMS
    mv      a1, sp
    li      a2, 2
    call    .Llr_write
    bnez    a0, .Linit_ret

    /* SET_LORA_SYNCWORD (0x0223): 0x12 (private MeshCore sync word) */
    li      t0, LR_SYNC_WORD_PRIVATE
    sb      t0, 0(sp)
    li      a0, LR2021_CMD_SET_LORA_SYNCWORD
    mv      a1, sp
    li      a2, 1
    call    .Llr_write
    bnez    a0, .Linit_ret

    /* SET_LORA_PKT_PARAMS (0x0221): max payload 255 */
    li      a0, 255
    call    .Llr_set_pkt_params
    bnez    a0, .Linit_ret

    /* PA_TABLE_LF lookup for tx_power clamped to [-9, 22] */
    lb      t0, RCFG_OFF_TX_POWER(s0)
    li      t1, -9
    bge     t0, t1, .Lpa_lo_ok
    mv      t0, t1
.Lpa_lo_ok:
    li      t1, 22
    ble     t0, t1, .Lpa_hi_ok
    mv      t0, t1
.Lpa_hi_ok:
    addi    t0, t0, 9                   /* index 0..31 */
    li      t1, 3
    mul     t0, t0, t1
    la      t2, .Lpa_table_lf
    add     t2, t2, t0
    lbu     t3, 0(t2)                   /* duty */
    lbu     t4, 1(t2)                   /* slices */
    lbu     s1, 2(t2)                   /* pa_val */

    /* SET_PA_CONFIG (0x0202): [0x00, (duty<<4)|(slices&0xF), 0x10] */
    sb      zero, 0(sp)
    slli    t3, t3, 4
    andi    t4, t4, 0x0F
    or      t3, t3, t4
    sb      t3, 1(sp)
    li      t3, LR_PA_HF_DC_UNUSED
    sb      t3, 2(sp)
    li      a0, LR2021_CMD_SET_PA_CONFIG
    mv      a1, sp
    li      a2, 3
    call    .Llr_write
    bnez    a0, .Linit_ret

    /* SET_TX_PARAMS (0x0203): [pa_val, PA_RAMP_48U (0x05)] */
    sb      s1, 0(sp)
    li      t0, LR_PA_RAMP_48U
    sb      t0, 1(sp)
    li      a0, LR2021_CMD_SET_TX_PARAMS
    mv      a1, sp
    li      a2, 2
    call    .Llr_write
    bnez    a0, .Linit_ret

    /* Mark initialized and enter continuous RX */
    li      t0, 1
    sb      t0, 20(s0)
    call    lr2021_set_rx
    j       .Linit_ret

.Linit_notfound:
    li      a0, 2
.Linit_ret:
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    addi    sp, sp, 48
    ret

.Linit_err_arg:
    li      a0, 3
    ret
.size lr2021_init, .-lr2021_init

/* ----------------------------------------------------------------------------
 * u32 lr2021_set_rx() -> 0=ok, err
 * ---------------------------------------------------------------------------- */
.section .text.lr2021_set_rx, "ax", @progbits
.balign 4
.globl lr2021_set_rx
.type lr2021_set_rx, @function
lr2021_set_rx:
    addi    sp, sp, -16
    sw      ra, 12(sp)

    li      a0, 1                       /* FEM RX mode */
    call    hal_radio_fem_mode

    call    .Llr_standby
    bnez    a0, .Lsrx_ret

    /* SET_RX_PATH (0x0201): [0x00, rx_boost ? 7 : 0] */
    la      t0, .Llr_state
    lbu     t1, RCFG_OFF_FLAGS(t0)
    andi    t1, t1, 0x01
    li      t2, 0
    beqz    t1, .Lsrx_boost_ok
    li      t2, LR_RX_BOOST_LEVEL
.Lsrx_boost_ok:
    sb      zero, 0(sp)
    sb      t2, 1(sp)
    li      a0, LR2021_CMD_SET_RX_PATH
    mv      a1, sp
    li      a2, 2
    call    .Llr_write
    bnez    a0, .Lsrx_ret

    /* SET_DIO_IRQ_CONFIG(IRQ_RX_DONE) */
    li      a0, LR_IRQ_RX_DONE
    call    .Llr_set_irq
    bnez    a0, .Lsrx_ret

    /* CLEAR_IRQ(ALL) */
    li      a0, -1
    call    .Llr_clear_irq
    bnez    a0, .Lsrx_ret

    /* SET_LORA_PKT_PARAMS(255) */
    li      a0, 255
    call    .Llr_set_pkt_params
    bnez    a0, .Lsrx_ret

    /* SET_RX (0x020C): continuous [0xFF, 0xFF, 0xFF] */
    li      t0, 0xFF
    sb      t0, 0(sp)
    sb      t0, 1(sp)
    sb      t0, 2(sp)
    li      a0, LR2021_CMD_SET_RX
    mv      a1, sp
    li      a2, 3
    call    .Llr_write

.Lsrx_ret:
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
.size lr2021_set_rx, .-lr2021_set_rx

/* ----------------------------------------------------------------------------
 * u32 lr2021_tx(const u8 *buf, u32 len) -> 0=ok, non-zero=err
 *   a0 = buf, a1 = len (1..255)
 * ---------------------------------------------------------------------------- */
.section .text.lr2021_tx, "ax", @progbits
.balign 4
.globl lr2021_tx
.type lr2021_tx, @function
lr2021_tx:
    beqz    a0, .Ltx_bad_arg
    beqz    a1, .Ltx_bad_arg
    li      t0, 255
    bgtu    a1, t0, .Ltx_bad_arg

    /* Stack: 0..263 = SPI FIFO TX buffer (2 + 255 = 257B), 272..287 = saved regs */
    addi    sp, sp, -288
    sw      ra, 284(sp)
    sw      s0, 280(sp)
    sw      s1, 276(sp)
    sw      s2, 272(sp)

    mv      s0, a0                      /* buf */
    mv      s1, a1                      /* len */

    call    .Llr_standby
    bnez    a0, .Ltx_ret

    li      a0, 2                       /* FEM TX mode */
    call    hal_radio_fem_mode

    /* SET_LORA_PKT_PARAMS(len) */
    mv      a0, s1
    call    .Llr_set_pkt_params
    bnez    a0, .Ltx_ret

    /* SET_DIO_IRQ_CONFIG(IRQ_TX_DONE | IRQ_TIMEOUT) */
    li      a0, (LR_IRQ_TX_DONE | LR_IRQ_TIMEOUT)
    call    .Llr_set_irq
    bnez    a0, .Ltx_ret

    /* WRITE_TX_FIFO (0x0002): single SPI transaction [0x00, 0x02, buf[0..len]] */
    li      a0, 50
    call    .Llr_wait_busy
    bnez    a0, .Ltx_ret

    sb      zero, 0(sp)
    li      t0, 0x02
    sb      t0, 1(sp)
    li      t1, 0
.Ltx_copy:
    add     t2, s0, t1
    lbu     t2, 0(t2)
    add     t3, sp, t1
    sb      t2, 2(t3)
    addi    t1, t1, 1
    bltu    t1, s1, .Ltx_copy

    mv      a0, sp
    li      a1, 0
    addi    a2, s1, 2
    call    hal_spi_xfer

    /* CLEAR_IRQ(ALL) */
    li      a0, -1
    call    .Llr_clear_irq
    bnez    a0, .Ltx_ret

    /* SET_TX (0x020D): [0, 0, 0] */
    sb      zero, 0(sp)
    sb      zero, 1(sp)
    sb      zero, 2(sp)
    li      a0, LR2021_CMD_SET_TX
    mv      a1, sp
    li      a2, 3
    call    .Llr_write
    bnez    a0, .Ltx_ret

    /* Wait PA ramp-up */
    li      a0, 50
    call    .Llr_wait_busy
    bnez    a0, .Ltx_ret

    /* Poll IRQ status for TX_DONE or TIMEOUT (up to 5000 ms) */
    li      s2, 5000
.Ltx_poll:
    call    .Llr_irq_status
    li      t0, (LR_IRQ_TX_DONE | LR_IRQ_TIMEOUT)
    and     t1, a0, t0
    bnez    t1, .Ltx_poll_done
    beqz    s2, .Ltx_poll_done
    li      a0, 1
    call    hal_delay_ms
    addi    s2, s2, -1
    j       .Ltx_poll

.Ltx_poll_done:
    mv      s2, a0                      /* save final irq flags */
    li      a0, -1
    call    .Llr_clear_irq
    call    .Llr_standby
    li      a0, 1                       /* FEM back to RX */
    call    hal_radio_fem_mode

    li      t0, LR_IRQ_TX_DONE
    and     t1, s2, t0
    bnez    t1, .Ltx_ok
    li      a0, 4                       /* TX timeout */
    j       .Ltx_ret

.Ltx_ok:
    li      a0, 0
.Ltx_ret:
    lw      ra, 284(sp)
    lw      s0, 280(sp)
    lw      s1, 276(sp)
    lw      s2, 272(sp)
    addi    sp, sp, 288
    ret

.Ltx_bad_arg:
    li      a0, 3
    ret
.size lr2021_tx, .-lr2021_tx

/* ----------------------------------------------------------------------------
 * i32 lr2021_poll_rx(u8 *buf, u32 max_len, i8 *out_snr, u8 *out_rssi)
 *   a0 = buf, a1 = max_len, a2 = out_snr, a3 = out_rssi
 *   Returns >0 packet length, 0 if nothing ready, -1 on CRC/header error.
 * ---------------------------------------------------------------------------- */
.section .text.lr2021_poll_rx, "ax", @progbits
.balign 4
.globl lr2021_poll_rx
.type lr2021_poll_rx, @function
lr2021_poll_rx:
    /* Stack:
     *   0..259:   tx_buf (260 bytes)
     *   260..519: rx_buf (260 bytes)
     *   520..527: small scratch (len2 / st6)
     *   528..559: saved ra, s0..s5
     */
    addi    sp, sp, -560
    sw      ra, 556(sp)
    sw      s0, 552(sp)
    sw      s1, 548(sp)
    sw      s2, 544(sp)
    sw      s3, 540(sp)
    sw      s4, 536(sp)
    sw      s5, 532(sp)

    mv      s0, a0                      /* buf */
    mv      s1, a1                      /* max_len */
    mv      s2, a2                      /* out_snr */
    mv      s3, a3                      /* out_rssi */

    call    .Llr_irq_status
    mv      s4, a0                      /* s4 = irq */

    /* Check RX_DONE */
    li      t0, LR_IRQ_RX_DONE
    and     t1, s4, t0
    bnez    t1, .Lprx_got_done

    /* Not done: if TIMEOUT, clear and restart RX */
    li      t0, LR_IRQ_TIMEOUT
    and     t1, s4, t0
    beqz    t1, .Lprx_nothing
    li      a0, -1
    call    .Llr_clear_irq
    call    lr2021_set_rx
.Lprx_nothing:
    li      a0, 0
    j       .Lprx_ret

.Lprx_got_done:
    /* Check CRC / header error or missing HEADER_VALID */
    li      t0, (LR_IRQ_CRC_ERROR | LR_IRQ_HDR_CRC_ERR)
    and     t1, s4, t0
    bnez    t1, .Lprx_crc_err
    li      t0, LR_IRQ_HEADER_VALID
    and     t1, s4, t0
    beqz    t1, .Lprx_crc_err

    /* GET_RX_PKT_LENGTH (0x0212) -> 2 bytes BE */
    li      a0, LR2021_CMD_GET_RX_PKT_LENGTH
    li      a1, 0
    li      a2, 0
    addi    a3, sp, 520
    li      a4, 2
    call    .Llr_read
    bnez    a0, .Lprx_crc_err

    lbu     t0, 520(sp)
    lbu     t1, 521(sp)
    slli    t0, t0, 8
    or      s5, t0, t1                  /* s5 = pkt_len */
    li      t0, 255
    bleu    s5, t0, .Lprx_clamp_max
    mv      s5, t0
.Lprx_clamp_max:
    bleu    s5, s1, .Lprx_read_fifo
    mv      s5, s1

.Lprx_read_fifo:
    /* Single SPI transaction: [0x00, 0x01, 0...0] -> rx[2..2+s5] */
    li      a0, 50
    call    .Llr_wait_busy
    bnez    a0, .Lprx_crc_err

    /* Zero tx_buf[0 .. 2+s5] and write opcode 0x0001 */
    addi    t0, s5, 2
    mv      t1, sp
.Lprx_ztx:
    sb      zero, 0(t1)
    addi    t1, t1, 1
    addi    t0, t0, -1
    bnez    t0, .Lprx_ztx
    li      t0, 0x01
    sb      t0, 1(sp)

    mv      a0, sp
    addi    a1, sp, 260
    addi    a2, s5, 2
    call    hal_spi_xfer

    /* Copy rx_buf[2 .. 2+s5] into buf */
    beqz    s5, .Lprx_pkt_status
    beqz    s0, .Lprx_pkt_status
    addi    t0, sp, 262
    mv      t1, s0
    mv      t2, s5
.Lprx_copy:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lprx_copy

.Lprx_pkt_status:
    /* GET_LORA_PKT_STATUS (0x022A) -> 6 bytes:
     *   st[0] bit 4 = CRC present in LoRa RX header (#3739)
     *   st[2] = snr_x4 (i8), st[3] = rssi_abs (-RSSI dBm) */
    li      a0, LR2021_CMD_GET_LORA_PKT_STATUS
    li      a1, 0
    li      a2, 0
    addi    a3, sp, 520
    li      a4, 6
    call    .Llr_read
    bnez    a0, .Lprx_finish_ok
    lbu     t0, 520(sp)
    andi    t0, t0, 0x10
    beqz    t0, .Lprx_crc_err
    beqz    s2, .Lprx_chk_rssi
    lbu     t0, 522(sp)                 /* st[2] = snr_x4 */
    sb      t0, 0(s2)
.Lprx_chk_rssi:
    beqz    s3, .Lprx_finish_ok
    lbu     t0, 523(sp)                 /* st[3] = -rssi dBm */
    sb      t0, 0(s3)

.Lprx_finish_ok:
    li      a0, LR2021_CMD_CLEAR_RX_FIFO
    li      a1, 0
    li      a2, 0
    call    .Llr_write
    call    lr2021_set_rx
    mv      a0, s5
    j       .Lprx_ret

.Lprx_crc_err:
    li      a0, LR2021_CMD_CLEAR_RX_FIFO
    li      a1, 0
    li      a2, 0
    call    .Llr_write
    call    lr2021_set_rx
    li      a0, -1

.Lprx_ret:
    lw      ra, 556(sp)
    lw      s0, 552(sp)
    lw      s1, 548(sp)
    lw      s2, 544(sp)
    lw      s3, 540(sp)
    lw      s4, 536(sp)
    lw      s5, 532(sp)
    addi    sp, sp, 560
    ret
.size lr2021_poll_rx, .-lr2021_poll_rx

/* ----------------------------------------------------------------------------
 * u32 lr2021_cad() -> 1=busy, 0=clear
 * ---------------------------------------------------------------------------- */
.section .text.lr2021_cad, "ax", @progbits
.balign 4
.globl lr2021_cad
.type lr2021_cad, @function
lr2021_cad:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)

    call    .Llr_standby
    bnez    a0, .Lcad_busy

    /* Lookup CAD_DET_PEAK[clamp(sf, 5, 12) - 5] */
    la      t0, .Llr_state
    lbu     t1, RCFG_OFF_SF(t0)
    li      t2, 5
    bgeu    t1, t2, .Lcad_sf_lo
    mv      t1, t2
.Lcad_sf_lo:
    li      t2, 12
    bleu    t1, t2, .Lcad_sf_hi
    mv      t1, t2
.Lcad_sf_hi:
    addi    t1, t1, -5
    la      t2, .Lcad_det_peak
    add     t2, t2, t1
    lbu     t3, 0(t2)
    andi    t3, t3, 0x7F

    /* SET_LORA_CAD_PARAMS (0x0227): [2, 0, 0, 0, 0, 0, peak] */
    li      t0, 2
    sb      t0, 0(sp)
    sb      zero, 1(sp)
    sb      zero, 2(sp)
    sb      zero, 3(sp)
    sb      zero, 4(sp)
    sb      zero, 5(sp)
    sb      t3, 6(sp)
    li      a0, LR2021_CMD_SET_LORA_CAD_PARAMS
    mv      a1, sp
    li      a2, 7
    call    .Llr_write
    bnez    a0, .Lcad_busy

    /* SET_DIO_IRQ_CONFIG(IRQ_CAD_DETECTED | IRQ_CAD_DONE) */
    li      a0, (LR_IRQ_CAD_DETECTED | LR_IRQ_CAD_DONE)
    call    .Llr_set_irq
    bnez    a0, .Lcad_busy

    /* FIX #46/#53: propagate SPI/busy error from CLEAR_IRQ */
    li      a0, -1
    call    .Llr_clear_irq
    bnez    a0, .Lcad_err_restore

    /* SET_LORA_CAD (0x0228) */
    li      a0, LR2021_CMD_SET_LORA_CAD
    li      a1, 0
    li      a2, 0
    call    .Llr_write
    bnez    a0, .Lcad_err_restore

    /* FIX #52: compute symbol-based CAD timeout: 3 * symbol_ms + 20 ms
     * (at SF12/BW31.25 two symbols alone exceed 250 ms!). */
    la      a0, .Llr_state
    call    lr2021_cad_timeout_ms
    mv      s0, a0
.Lcad_poll:
    call    .Llr_irq_status
    li      t0, LR_IRQ_CAD_DONE
    and     t1, a0, t0
    bnez    t1, .Lcad_done
    beqz    s0, .Lcad_done
    li      a0, 1
    call    hal_delay_ms
    addi    s0, s0, -1
    j       .Lcad_poll

.Lcad_done:
    mv      s0, a0
    call    lr2021_set_rx
    /* FIX #52: report clear (0) ONLY when IRQ_CAD_DONE && !IRQ_CAD_DETECTED;
     * timeout, unrelated IRQ, or CAD_DETECTED all report busy (1)! */
    li      t0, LR_IRQ_CAD_DONE
    and     t1, s0, t0
    beqz    t1, .Lcad_busy
    li      t0, LR_IRQ_CAD_DETECTED
    and     t1, s0, t0
    bnez    t1, .Lcad_busy
    li      a0, 0
    j       .Lcad_ret

.Lcad_err_restore:
    call    lr2021_set_rx
.Lcad_busy:
    li      a0, 1
.Lcad_ret:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    addi    sp, sp, 32
    ret
.size lr2021_cad, .-lr2021_cad

/* ----------------------------------------------------------------------------
 * u32 lr2021_cad_timeout_ms(const RadioParams *cfg)
 *   FIX #52: 3 * symbol_ms + 20 = (3000 << clamp(sf, 5, 12)) / bw_hz + 20
 *   (e.g. SF12/BW31.25k -> 413 ms; SF8/BW62.5k -> 32 ms)
 * ---------------------------------------------------------------------------- */
.section .text.lr2021_cad_timeout_ms, "ax", @progbits
.balign 4
.globl lr2021_cad_timeout_ms
.type lr2021_cad_timeout_ms, @function
lr2021_cad_timeout_ms:
    li      t0, 8
    li      t1, 62500
    beqz    a0, .Lct_calc
    lbu     t0, RCFG_OFF_SF(a0)
    lw      t1, RCFG_OFF_BW_HZ(a0)
    li      t2, 5
    bgeu    t0, t2, .Lct_sf_lo
    mv      t0, t2
.Lct_sf_lo:
    li      t2, 12
    bleu    t0, t2, .Lct_sf_hi
    mv      t0, t2
.Lct_sf_hi:
    bnez    t1, .Lct_calc
    li      t1, 62500
.Lct_calc:
    li      t2, 3000
    sll     t2, t2, t0                  /* 3000 << sf (max 12,288,000, fits u32) */
    divu    a0, t2, t1
    addi    a0, a0, 20
    ret
.size lr2021_cad_timeout_ms, .-lr2021_cad_timeout_ms
