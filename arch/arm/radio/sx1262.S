/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Semtech SX1262 LoRa Radio Driver
 * Uses HAL callbacks: hal_spi_xfer, hal_radio_reset, hal_radio_busy,
 *                     hal_radio_fem_mode, hal_delay_ms
 * Matches C:\projects\meshcore_rust\firmware\fw-core\src\sx1262.rs
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .bss
    .align 2
sx1262_cfg:
    .space RCFG_STRUCT_SIZE
    .align 2
sx_tx_buf:
    .space 264
    .align 2
sx_rx_buf:
    .space 264

    .text

/* ----------------------------------------------------------------------------
 * Internal helpers
 * ---------------------------------------------------------------------------- */

/* u32 _sx_wait_busy() -> 0 if ready, 1 on timeout (256 fast polls + up to 100ms) */
    .type _sx_wait_busy, %function
    .thumb_func
_sx_wait_busy:
    push    {r4, lr}
    movs    r4, #255
1:
    bl      hal_radio_busy
    cbz     r0, 3f
    subs    r4, r4, #1
    bne     1b
    movs    r4, #100
2:
    movs    r0, #1
    bl      hal_delay_ms
    bl      hal_radio_busy
    cbz     r0, 3f
    subs    r4, r4, #1
    bne     2b
    movs    r0, #1
    pop     {r4, pc}
3:
    movs    r0, #0
    pop     {r4, pc}

/* u32 _sx_cmd(u8 op, const u8 *args, u32 n) -> 0=ok, 2=busy timeout (#46/#53) */
    .type _sx_cmd, %function
    .thumb_func
_sx_cmd:
    push    {r4-r7, lr}
    sub     sp, sp, #4              /* 8-byte aligned */
    mov     r4, r0                  /* op */
    mov     r5, r1                  /* args */
    mov     r6, r2                  /* n */

    bl      _sx_wait_busy
    cbz     r0, .Lsxc_ready
    movs    r0, #2
    add     sp, sp, #4
    pop     {r4-r7, pc}
.Lsxc_ready:
    ldr     r7, =sx_tx_buf
    strb    r4, [r7, #0]
    movs    r0, #0
1:
    cmp     r0, r6
    bhs     2f
    ldrb    r1, [r5, r0]
    adds    r2, r0, #1
    strb    r1, [r7, r2]
    adds    r0, r0, #1
    b       1b
2:
    mov     r0, r7
    ldr     r1, =sx_rx_buf
    adds    r2, r6, #1
    bl      hal_spi_xfer
    dsb

    movs    r0, #0
    add     sp, sp, #4
    pop     {r4-r7, pc}

/* u32 _sx_cmd_read(u8 op, const u8 *args, u32 n_args, u8 *out, u32 n_out) -> 0=ok, 2=busy (#46/#53)
 * Args: r0=op, r1=args, r2=n_args, r3=out, [sp+0]=n_out
 */
    .type _sx_cmd_read, %function
    .thumb_func
_sx_cmd_read:
    push    {r4-r10, lr}            /* 32 bytes -> n_out at [sp, #32] */
    mov     r4, r0                  /* op */
    mov     r5, r1                  /* args */
    mov     r6, r2                  /* n_args */
    mov     r7, r3                  /* out */
    ldr     r8, [sp, #32]           /* n_out */

    bl      _sx_wait_busy
    cbz     r0, .Lsxcr_ready
    movs    r0, #2
    pop     {r4-r10, pc}
.Lsxcr_ready:
    ldr     r9, =sx_tx_buf
    strb    r4, [r9, #0]

    /* Copy args */
    movs    r0, #0
1:
    cmp     r0, r6
    bhs     2f
    ldrb    r1, [r5, r0]
    adds    r2, r0, #1
    strb    r1, [r9, r2]
    adds    r0, r0, #1
    b       1b
2:
    /* Write 1 NOP status byte + n_out zero bytes */
    adds    r10, r6, #1             /* offset of status byte */
    add     r2, r8, #1              /* 1 + n_out */
    movs    r1, #0
3:
    strb    r1, [r9, r10]
    add     r10, r10, #1
    subs    r2, r2, #1
    bne     3b

    /* SPI xfer of total length r10 */
    mov     r0, r9
    ldr     r1, =sx_rx_buf
    mov     r2, r10
    bl      hal_spi_xfer
    dsb

    /* Copy rx_buf[2 + n_args .. + n_out] -> out */
    ldr     r1, =sx_rx_buf
    adds    r1, r1, #2
    add     r1, r1, r6
    movs    r0, #0
4:
    cmp     r0, r8
    bhs     5f
    ldrb    r2, [r1, r0]
    strb    r2, [r7, r0]
    adds    r0, r0, #1
    b       4b
5:
    movs    r0, #0
    pop     {r4-r10, pc}

/* u32 _sx_write_reg(u16 addr, const u8 *data, u32 len) -> 0=ok, 2=busy (#46/#53) */
    .type _sx_write_reg, %function
    .thumb_func
_sx_write_reg:
    push    {r4-r7, lr}
    sub     sp, sp, #4
    mov     r4, r0                  /* addr */
    mov     r5, r1                  /* data */
    mov     r6, r2                  /* len */

    bl      _sx_wait_busy
    cbz     r0, .Lsxwr_ready
    movs    r0, #2
    add     sp, sp, #4
    pop     {r4-r7, pc}
.Lsxwr_ready:
    ldr     r7, =sx_tx_buf
    movs    r0, #SX1262_CMD_WRITE_REGISTER
    strb    r0, [r7, #0]
    lsrs    r0, r4, #8
    strb    r0, [r7, #1]
    strb    r4, [r7, #2]

    movs    r0, #0
1:
    cmp     r0, r6
    bhs     2f
    ldrb    r1, [r5, r0]
    adds    r2, r0, #3
    strb    r1, [r7, r2]
    adds    r0, r0, #1
    b       1b
2:
    mov     r0, r7
    ldr     r1, =sx_rx_buf
    adds    r2, r6, #3
    bl      hal_spi_xfer
    dsb

    movs    r0, #0
    add     sp, sp, #4
    pop     {r4-r7, pc}

/* void _sx_read_reg(u16 addr, u8 *out, u32 len) */
    .type _sx_read_reg, %function
    .thumb_func
_sx_read_reg:
    push    {r4-r6, lr}
    sub     sp, sp, #16             /* sp+0: n_out arg; sp+8: 2-byte addr */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2

    lsrs    r0, r4, #8
    strb    r0, [sp, #8]
    strb    r4, [sp, #9]

    str     r6, [sp, #0]            /* 5th arg: n_out */
    movs    r0, #SX1262_CMD_READ_REGISTER
    add     r1, sp, #8              /* args = [addr_hi, addr_lo] */
    movs    r2, #2
    mov     r3, r5                  /* out */
    bl      _sx_cmd_read

    add     sp, sp, #16
    pop     {r4-r6, pc}

/* void _sx_modify_reg(u16 addr, u8 set_bits, u8 clr_bits) */
    .type _sx_modify_reg, %function
    .thumb_func
_sx_modify_reg:
    push    {r4-r6, lr}
    sub     sp, sp, #8
    mov     r4, r0                  /* addr */
    mov     r5, r1                  /* set_bits */
    mov     r6, r2                  /* clr_bits */

    mov     r0, r4
    mov     r1, sp
    movs    r2, #1
    bl      _sx_read_reg

    ldrb    r0, [sp, #0]
    bic     r0, r0, r6
    orr     r0, r0, r5
    strb    r0, [sp, #0]

    mov     r0, r4
    mov     r1, sp
    movs    r2, #1
    bl      _sx_write_reg

    add     sp, sp, #8
    pop     {r4-r6, pc}

/* void _sx_set_pkt_params(u8 payload_len) */
    .type _sx_set_pkt_params, %function
    .thumb_func
_sx_set_pkt_params:
    push    {r4, lr}
    sub     sp, sp, #8
    ldr     r1, =sx1262_cfg
    ldrh    r2, [r1, #RCFG_OFF_PREAMBLE]
    cbnz    r2, 1f
    ldrb    r3, [r1, #RCFG_OFF_SF]
    cmp     r3, #8
    ite     ls
    movls   r2, #32
    movhi   r2, #16
1:
    lsrs    r3, r2, #8
    strb    r3, [sp, #0]            /* preamble_hi */
    strb    r2, [sp, #1]            /* preamble_lo */
    movs    r3, #0x00               /* explicit header */
    strb    r3, [sp, #2]
    strb    r0, [sp, #3]            /* payload_len */
    movs    r3, #0x01               /* CRC on */
    strb    r3, [sp, #4]
    movs    r3, #0x00               /* standard IQ */
    strb    r3, [sp, #5]

    movs    r0, #SX1262_CMD_SET_PACKET_PARAMS
    mov     r1, sp
    movs    r2, #6
    bl      _sx_cmd

    add     sp, sp, #8
    pop     {r4, pc}

/* void _sx_set_irq(u16 irq_mask, u16 dio1_mask) */
    .type _sx_set_irq, %function
    .thumb_func
_sx_set_irq:
    push    {r4, lr}
    sub     sp, sp, #8
    lsrs    r2, r0, #8
    strb    r2, [sp, #0]
    strb    r0, [sp, #1]
    lsrs    r2, r1, #8
    strb    r2, [sp, #2]
    strb    r1, [sp, #3]
    movs    r2, #0
    str     r2, [sp, #4]            /* dio2=0, dio3=0 */

    movs    r0, #SX1262_CMD_SET_DIO_IRQ_PARAMS
    mov     r1, sp
    movs    r2, #8
    bl      _sx_cmd

    add     sp, sp, #8
    pop     {r4, pc}

/* void _sx_clear_irq(u16 mask) */
    .type _sx_clear_irq, %function
    .thumb_func
_sx_clear_irq:
    push    {r4, lr}
    sub     sp, sp, #8
    lsrs    r1, r0, #8
    strb    r1, [sp, #0]
    strb    r0, [sp, #1]
    movs    r0, #SX1262_CMD_CLEAR_IRQ_STATUS
    mov     r1, sp
    movs    r2, #2
    bl      _sx_cmd
    add     sp, sp, #8
    pop     {r4, pc}

/* u16 _sx_get_irq() */
    .type _sx_get_irq, %function
    .thumb_func
_sx_get_irq:
    push    {r4, lr}
    sub     sp, sp, #16
    movs    r0, #0
    strh    r0, [sp, #8]
    movs    r0, #2
    str     r0, [sp, #0]            /* n_out = 2 */
    movs    r0, #SX1262_CMD_GET_IRQ_STATUS
    movs    r1, #0
    movs    r2, #0
    add     r3, sp, #8
    bl      _sx_cmd_read
    cmp     r0, #0
    bne     1f
    ldrb    r0, [sp, #8]
    ldrb    r1, [sp, #9]
    orr     r0, r1, r0, lsl #8
    b       2f
1:
    movs    r0, #0
2:
    add     sp, sp, #16
    pop     {r4, pc}


/* ----------------------------------------------------------------------------
 * u32 sx1262_init(const RadioParams *cfg)
 * Returns 0 on success, nonzero error code (1=chip not found, 2=busy timeout).
 * ---------------------------------------------------------------------------- */
    .global sx1262_init
    .type sx1262_init, %function
    .thumb_func
sx1262_init:
    push    {r4-r10, lr}            /* 32 bytes */
    sub     sp, sp, #24             /* 8-byte aligned; sp+0..15 scratch/args */
    mov     r4, r0                  /* r4 = cfg */

    /* Copy 16-byte RadioParams into sx1262_cfg */
    ldr     r5, =sx1262_cfg
    movs    r1, #0
.Linit_cpy:
    ldrb    r2, [r4, r1]
    strb    r2, [r5, r1]
    adds    r1, r1, #1
    cmp     r1, #RCFG_STRUCT_SIZE
    blo     .Linit_cpy

    /* Set default sync word 0x1424 if zero */
    ldrb    r0, [r5, #RCFG_OFF_SW_HI]
    ldrb    r1, [r5, #RCFG_OFF_SW_LO]
    orrs    r2, r0, r1
    bne     1f
    movs    r0, #0x14
    movs    r1, #0x24
    strb    r0, [r5, #RCFG_OFF_SW_HI]
    strb    r1, [r5, #RCFG_OFF_SW_LO]
1:
    /* Track use_tcxo in r6 (can fall back to 0 if XOSC start error) */
    ldrb    r6, [r5, #RCFG_OFF_FLAGS]
    lsrs    r6, r6, #1
    ands    r6, r6, #1

    /* FEM off during init */
    movs    r0, #0
    bl      hal_radio_fem_mode

.Linit_reset_loop:
    /* Hardware reset pulse: low 2ms, high 10ms */
    movs    r0, #0
    bl      hal_radio_reset
    movs    r0, #2
    bl      hal_delay_ms
    movs    r0, #1
    bl      hal_radio_reset
    movs    r0, #10
    bl      hal_delay_ms

    bl      _sx_wait_busy
    cmp     r0, #0
    bne     .Linit_err_busy

    /* SET_STANDBY(STDBY_RC = 0x00) */
    movs    r0, #0x00
    strb    r0, [sp, #8]
    movs    r0, #SX1262_CMD_SET_STANDBY
    add     r1, sp, #8
    movs    r2, #1
    bl      _sx_cmd
    cmp     r0, #0
    bne     .Linit_err_busy

    /* Probe chip: READ_REGISTER(0x0740, 2) must be 0x1424 or 0x3444 */
    movw    r0, #SX1262_REG_SYNC_WORD
    add     r1, sp, #8
    movs    r2, #2
    bl      _sx_read_reg
    ldrb    r0, [sp, #8]
    ldrb    r1, [sp, #9]
    orr     r2, r1, r0, lsl #8
    movw    r3, #0x1424
    cmp     r2, r3
    beq     .Linit_chip_ok
    movw    r3, #0x3444
    cmp     r2, r3
    bne     .Linit_err_notfound

.Linit_chip_ok:
    /* CLEAR_DEVICE_ERRORS(0, 0) */
    movs    r0, #0
    strh    r0, [sp, #8]
    movs    r0, #SX1262_CMD_CLEAR_DEVICE_ERRORS
    add     r1, sp, #8
    movs    r2, #2
    bl      _sx_cmd

    /* Optional DIO3 TCXO control: 1.8V (0x02), 5ms (0x000140) */
    cbz     r6, .Linit_cal
    movs    r0, #0x02
    strb    r0, [sp, #8]
    movs    r0, #0x00
    strb    r0, [sp, #9]
    movs    r0, #0x01
    strb    r0, [sp, #10]
    movs    r0, #0x40
    strb    r0, [sp, #11]
    movs    r0, #SX1262_CMD_SET_DIO3_TCXO
    add     r1, sp, #8
    movs    r2, #4
    bl      _sx_cmd

.Linit_cal:
    /* CALIBRATE(0x7F) */
    movs    r0, #0x7F
    strb    r0, [sp, #8]
    movs    r0, #SX1262_CMD_CALIBRATE
    add     r1, sp, #8
    movs    r2, #1
    bl      _sx_cmd
    movs    r0, #5
    bl      hal_delay_ms
    bl      _sx_wait_busy

    /* Check GET_DEVICE_ERRORS for XOSC_START_ERR (bit 5) */
    movs    r0, #2
    str     r0, [sp, #0]
    movs    r0, #SX1262_CMD_GET_DEVICE_ERRORS
    movs    r1, #0
    movs    r2, #0
    add     r3, sp, #8
    bl      _sx_cmd_read
    cmp     r0, #0
    bne     .Linit_err_busy
    ldrb    r0, [sp, #8]
    ldrb    r1, [sp, #9]
    orr     r2, r1, r0, lsl #8
    tst     r2, #(1 << 5)
    beq     .Linit_osc_ok
    cbz     r6, .Linit_osc_ok
    movs    r6, #0                  /* Retry without TCXO */
    b       .Linit_reset_loop

.Linit_osc_ok:
    /* SET_REGULATOR_MODE(DCDC = 0x01) */
    movs    r0, #0x01
    strb    r0, [sp, #8]
    movs    r0, #SX1262_CMD_SET_REGULATOR_MODE
    add     r1, sp, #8
    movs    r2, #1
    bl      _sx_cmd

    /* SET_DIO2_AS_RF_SWITCH(0x01) */
    movs    r0, #0x01
    strb    r0, [sp, #8]
    movs    r0, #SX1262_CMD_SET_DIO2_RF_SWITCH
    add     r1, sp, #8
    movs    r2, #1
    bl      _sx_cmd

    /* SET_PACKET_TYPE(LORA = 0x01) */
    movs    r0, #0x01
    strb    r0, [sp, #8]
    movs    r0, #SX1262_CMD_SET_PACKET_TYPE
    add     r1, sp, #8
    movs    r2, #1
    bl      _sx_cmd

    /* SET_BUFFER_BASE(0x00, 0x00) */
    movs    r0, #0
    strh    r0, [sp, #8]
    movs    r0, #SX1262_CMD_SET_BUFFER_BASE
    add     r1, sp, #8
    movs    r2, #2
    bl      _sx_cmd

    /* CALIBRATE_IMAGE based on freq_hz */
    ldr     r7, [r5, #RCFG_OFF_FREQ_HZ]
    ldr     r0, =900000000
    cmp     r7, r0
    bhi     .Lcal_900
    ldr     r0, =850000000
    cmp     r7, r0
    bhi     .Lcal_868
    ldr     r0, =770000000
    cmp     r7, r0
    bhi     .Lcal_780
    ldr     r0, =460000000
    cmp     r7, r0
    bhi     .Lcal_470
    movs    r0, #0x6B
    movs    r1, #0x6F
    b       .Lcal_send
.Lcal_900:
    movs    r0, #0xE1
    movs    r1, #0xE9
    b       .Lcal_send
.Lcal_868:
    movs    r0, #0xD7
    movs    r1, #0xDB
    b       .Lcal_send
.Lcal_780:
    movs    r0, #0xC1
    movs    r1, #0xC5
    b       .Lcal_send
.Lcal_470:
    movs    r0, #0x75
    movs    r1, #0x81
.Lcal_send:
    strb    r0, [sp, #8]
    strb    r1, [sp, #9]
    movs    r0, #SX1262_CMD_CALIBRATE_IMAGE
    add     r1, sp, #8
    movs    r2, #2
    bl      _sx_cmd
    cmp     r0, #0
    bne     .Linit_err_busy
    bl      _sx_wait_busy
    cmp     r0, #0
    bne     .Linit_err_busy

    /* SET_RF_FREQUENCY: frf = (freq_hz << 14) / 15625 (64/32 exact unsigned div) */
    lsls    r2, r7, #14             /* lo */
    lsrs    r3, r7, #18             /* hi */
    movw    r8, #15625
    movs    r0, #0                  /* quotient */
    movs    r1, #0                  /* remainder */
    movs    r9, #64
.Lfrf_div:
    lsls    r2, r2, #1
    adcs    r3, r3, r3
    adcs    r1, r1, r1
    lsls    r0, r0, #1
    cmp     r1, r8
    blo     1f
    subs    r1, r1, r8
    adds    r0, r0, #1
1:
    subs    r9, r9, #1
    bne     .Lfrf_div

    lsrs    r1, r0, #24
    strb    r1, [sp, #8]
    lsrs    r1, r0, #16
    strb    r1, [sp, #9]
    lsrs    r1, r0, #8
    strb    r1, [sp, #10]
    strb    r0, [sp, #11]
    movs    r0, #SX1262_CMD_SET_RF_FREQUENCY
    add     r1, sp, #8
    movs    r2, #4
    bl      _sx_cmd
    cmp     r0, #0
    bne     .Linit_err_busy

    /* SET_MODULATION_PARAMS: [sf, bw_code, cr - 4, ldro]
     * Phase 2 #27: map requested bw_hz to effective Semtech bandwidth (Hz) and store in sx1262_cfg
     * so LDRO and CAD deadlines match actual hardware symbol duration! */
    ldr     r0, [r5, #RCFG_OFF_BW_HZ]
    bl      _sx_select_bw           /* r0 = eff_bw_hz, r1 = bw_code */
    mov     r7, r0
    mov     r8, r1
    str     r7, [r5, #RCFG_OFF_BW_HZ]
    ldrb    r9, [r5, #RCFG_OFF_SF]
    ldrb    r10, [r5, #RCFG_OFF_CR]
    subs    r10, r10, #4            /* cr_code = cr - 4 */
    /* ldro = ((1 << sf) * 1000 >= 16 * eff_bw_hz) */
    movs    r0, #1
    lsl     r0, r0, r9
    movw    r1, #1000
    mul     r0, r0, r1
    lsls    r1, r7, #4
    cmp     r0, r1
    ite     hs
    movhs   r2, #1
    movlo   r2, #0

    strb    r9, [sp, #8]
    strb    r8, [sp, #9]
    strb    r10, [sp, #10]
    strb    r2, [sp, #11]
    movs    r0, #SX1262_CMD_SET_MODULATION_PARAMS
    add     r1, sp, #8
    movs    r2, #4
    bl      _sx_cmd

    /* SET_PACKET_PARAMS(255) */
    movs    r0, #255
    bl      _sx_set_pkt_params

    /* Errata 15.4: IQ polarity bit 2 of 0x0736 */
    movw    r0, #SX1262_REG_IQ_POLARITY
    movs    r1, #0x04
    movs    r2, #0x00
    bl      _sx_modify_reg

    /* Write Sync Word (0x1424) */
    ldrb    r0, [r5, #RCFG_OFF_SW_HI]
    ldrb    r1, [r5, #RCFG_OFF_SW_LO]
    strb    r0, [sp, #8]
    strb    r1, [sp, #9]
    movw    r0, #SX1262_REG_SYNC_WORD
    add     r1, sp, #8
    movs    r2, #2
    bl      _sx_write_reg

    /* SET_PA_CONFIG(0x04, 0x07, 0x00, 0x01) */
    movs    r0, #0x04
    strb    r0, [sp, #8]
    movs    r0, #0x07
    strb    r0, [sp, #9]
    movs    r0, #0x00
    strb    r0, [sp, #10]
    movs    r0, #0x01
    strb    r0, [sp, #11]
    movs    r0, #SX1262_CMD_SET_PA_CONFIG
    add     r1, sp, #8
    movs    r2, #4
    bl      _sx_cmd

    /* SET_TX_PARAMS(clamp(tx_power, -9, 22), PA_RAMP_200U=0x04) */
    ldrsb   r0, [r5, #RCFG_OFF_TX_POWER]
    cmp     r0, #-9
    it      lt
    movlt   r0, #-9
    cmp     r0, #22
    it      gt
    movgt   r0, #22
    strb    r0, [sp, #8]
    movs    r0, #0x04
    strb    r0, [sp, #9]
    movs    r0, #SX1262_CMD_SET_TX_PARAMS
    add     r1, sp, #8
    movs    r2, #2
    bl      _sx_cmd

    /* OCP 140 mA (0x38 = 56) */
    movs    r0, #56
    strb    r0, [sp, #8]
    movw    r0, #SX1262_REG_OCP
    add     r1, sp, #8
    movs    r2, #1
    bl      _sx_write_reg

    /* Errata 15.2: TX clamp register 0x08D8 |= 0x1E */
    movw    r0, #SX1262_REG_TX_CLAMP
    movs    r1, #0x1E
    movs    r2, #0x00
    bl      _sx_modify_reg

    /* RX Gain register 0x08AC: 0x96 if rx_boost (flags bit 0), else 0x94 */
    ldrb    r7, [r5, #RCFG_OFF_FLAGS]
    tst     r7, #0x01
    ite     ne
    movne   r0, #0x96
    moveq   r0, #0x94
    strb    r0, [sp, #8]
    movw    r0, #SX1262_REG_RX_GAIN
    add     r1, sp, #8
    movs    r2, #1
    bl      _sx_write_reg

    /* Optional Heltec RX register patch (flags bit 2): 0x08B5 |= 0x01 */
    tst     r7, #0x04
    beq     .Linit_ok
    movw    r0, #SX1262_REG_HELTEC_V4_PATCH
    movs    r1, #0x01
    movs    r2, #0x00
    bl      _sx_modify_reg

.Linit_ok:
    movs    r0, #0
    b       .Linit_ret
.Linit_err_notfound:
    movs    r0, #1
    b       .Linit_ret
.Linit_err_busy:
    movs    r0, #2
.Linit_ret:
    add     sp, sp, #24
    pop     {r4-r10, pc}
    .size sx1262_init, . - sx1262_init


/* ----------------------------------------------------------------------------
 * u32 sx1262_set_rx() -> 0
 * Enters continuous RX mode.
 * ---------------------------------------------------------------------------- */
    .global sx1262_set_rx
    .type sx1262_set_rx, %function
    .thumb_func
sx1262_set_rx:
    push    {r4, lr}
    sub     sp, sp, #8

    /* FEM -> RX (1) */
    movs    r0, #1
    bl      hal_radio_fem_mode

    /* SET_STANDBY(0) */
    movs    r0, #0
    strb    r0, [sp, #0]
    movs    r0, #SX1262_CMD_SET_STANDBY
    mov     r1, sp
    movs    r2, #1
    bl      _sx_cmd

    /* IRQ mask = RX_DONE|TIMEOUT|CRC_ERR|HEADER_ERR|HEADER_VALID|PREAMBLE|SW (0x027E), DIO1 = 0x0202 */
    movw    r0, #0x027E
    movw    r1, #0x0202
    bl      _sx_set_irq

    movw    r0, #SX1262_IRQ_ALL
    bl      _sx_clear_irq

    movs    r0, #255
    bl      _sx_set_pkt_params

    /* SET_RX(0xFF, 0xFF, 0xFF) = continuous RX */
    movs    r0, #0xFF
    strb    r0, [sp, #0]
    strb    r0, [sp, #1]
    strb    r0, [sp, #2]
    movs    r0, #SX1262_CMD_SET_RX
    mov     r1, sp
    movs    r2, #3
    bl      _sx_cmd

    movs    r0, #0
    add     sp, sp, #8
    pop     {r4, pc}
    .size sx1262_set_rx, . - sx1262_set_rx


/* ----------------------------------------------------------------------------
 * u32 sx1262_tx(const u8 *buf, u32 len) -> 0 on TX_DONE, nonzero on err/timeout
 * ---------------------------------------------------------------------------- */
    .global sx1262_tx
    .type sx1262_tx, %function
    .thumb_func
sx1262_tx:
    push    {r4-r7, lr}
    sub     sp, sp, #12             /* 5*4+12=32 (8-byte aligned) */
    mov     r4, r0                  /* buf */
    mov     r5, r1                  /* len */

    cmp     r5, #0
    beq     .Ltx_err_arg
    cmp     r5, #255
    bhi     .Ltx_err_arg

    /* FEM -> TX (2) */
    movs    r0, #2
    bl      hal_radio_fem_mode

    /* SET_STANDBY(0) */
    movs    r0, #0
    strb    r0, [sp, #0]
    movs    r0, #SX1262_CMD_SET_STANDBY
    mov     r1, sp
    movs    r2, #1
    bl      _sx_cmd
    cmp     r0, #0
    bne     .Ltx_timeout

    /* SET_PACKET_PARAMS(len) */
    mov     r0, r5
    bl      _sx_set_pkt_params

    /* WRITE_BUFFER(0x0E, 0x00, buf[0..len-1]) */
    bl      _sx_wait_busy
    cmp     r0, #0
    bne     .Ltx_timeout
    ldr     r6, =sx_tx_buf
    movs    r0, #SX1262_CMD_WRITE_BUFFER
    strb    r0, [r6, #0]
    movs    r0, #0x00
    strb    r0, [r6, #1]
    movs    r0, #0
.Ltx_cpy:
    ldrb    r1, [r4, r0]
    adds    r2, r0, #2
    strb    r1, [r6, r2]
    adds    r0, r0, #1
    cmp     r0, r5
    blo     .Ltx_cpy

    mov     r0, r6
    ldr     r1, =sx_rx_buf
    adds    r2, r5, #2
    bl      hal_spi_xfer

    /* Set IRQ for TX_DONE | TIMEOUT (0x0201) */
    movw    r0, #0x0201
    movw    r1, #0x0201
    bl      _sx_set_irq

    movw    r0, #SX1262_IRQ_ALL
    bl      _sx_clear_irq

    /* SET_TX(0x04, 0xE2, 0x00) -> 5000 ms hardware deadline */
    movs    r0, #0x04
    strb    r0, [sp, #0]
    movs    r0, #0xE2
    strb    r0, [sp, #1]
    movs    r0, #0x00
    strb    r0, [sp, #2]
    movs    r0, #SX1262_CMD_SET_TX
    mov     r1, sp
    movs    r2, #3
    bl      _sx_cmd
    cmp     r0, #0
    bne     .Ltx_timeout

    /* Poll GET_IRQ_STATUS until TX_DONE or TIMEOUT */
    movw    r7, #5000
.Ltx_wait:
    bl      _sx_get_irq
    tst     r0, #SX1262_IRQ_TX_DONE
    bne     .Ltx_done_ok
    tst     r0, #SX1262_IRQ_TIMEOUT
    bne     .Ltx_timeout
    movs    r0, #1
    bl      hal_delay_ms
    subs    r7, r7, #1
    bne     .Ltx_wait

.Ltx_timeout:
    movw    r0, #SX1262_IRQ_ALL
    bl      _sx_clear_irq
    movs    r0, #1
    bl      hal_radio_fem_mode
    movs    r0, #2
    b       .Ltx_ret

.Ltx_done_ok:
    movw    r0, #SX1262_IRQ_ALL
    bl      _sx_clear_irq
    movs    r0, #1
    bl      hal_radio_fem_mode
    movs    r0, #0
    b       .Ltx_ret

.Ltx_err_arg:
    movs    r0, #1
.Ltx_ret:
    add     sp, sp, #12
    pop     {r4-r7, pc}
    .size sx1262_tx, . - sx1262_tx


/* ----------------------------------------------------------------------------
 * i32 sx1262_poll_rx(u8 *buf, u32 max_len, i8 *out_snr, u8 *out_rssi)
 * Returns >0 frame len, 0 if no frame yet, -1 on CRC/header error.
 * ---------------------------------------------------------------------------- */
    .global sx1262_poll_rx
    .type sx1262_poll_rx, %function
    .thumb_func
sx1262_poll_rx:
    push    {r4-r10, lr}            /* 32 bytes */
    sub     sp, sp, #16             /* 8-byte aligned; sp+0: arg5, sp+8..15: temp */
    mov     r4, r0                  /* buf */
    mov     r5, r1                  /* max_len */
    mov     r6, r2                  /* out_snr */
    mov     r7, r3                  /* out_rssi */

    bl      _sx_get_irq
    mov     r8, r0

    /* Check if any terminal RX event fired */
    movw    r1, #(SX1262_IRQ_RX_DONE | SX1262_IRQ_CRC_ERR | SX1262_IRQ_HEADER_ERR | SX1262_IRQ_TIMEOUT)
    tst     r8, r1
    beq     .Lrx_nothing

    movw    r0, #SX1262_IRQ_ALL
    bl      _sx_clear_irq

    tst     r8, #SX1262_IRQ_RX_DONE
    bne     .Lrx_got_done

    /* Timeout without RX_DONE -> restart RX */
    tst     r8, #SX1262_IRQ_TIMEOUT
    beq     .Lrx_nothing
    bl      sx1262_set_rx
    b       .Lrx_nothing

.Lrx_got_done:
    tst     r8, #(SX1262_IRQ_CRC_ERR | SX1262_IRQ_HEADER_ERR)
    bne     .Lrx_crc_err

    /* v1.19 (#3739): drop LoRa packets whose explicit header says CRC=0 */
    movw    r0, #SX1262_REG_RX_HEADER_CRC
    add     r1, sp, #8
    movs    r2, #1
    bl      _sx_read_reg
    cmp     r0, #0
    bne     .Lrx_crc_err
    ldrb    r0, [sp, #8]
    tst     r0, #0x10
    beq     .Lrx_crc_err

    /* GET_RX_BUFFER_STATUS (0x13) -> [len, ptr] */
    movs    r0, #2
    str     r0, [sp, #0]
    movs    r0, #SX1262_CMD_GET_RX_BUFFER_STATUS
    movs    r1, #0
    movs    r2, #0
    add     r3, sp, #8
    bl      _sx_cmd_read
    cmp     r0, #0
    bne     .Lrx_nothing

    ldrb    r9, [sp, #8]            /* r9 = rx len */
    ldrb    r10, [sp, #9]           /* r10 = rx start ptr */
    cmp     r9, r5
    it      hi
    movhi   r9, r5

    /* READ_BUFFER (0x1E, ptr) -> buf[0..r9-1] */
    cmp     r9, #0
    beq     .Lrx_pkt_status
    strb    r10, [sp, #12]
    str     r9, [sp, #0]
    movs    r0, #SX1262_CMD_READ_BUFFER
    add     r1, sp, #12
    movs    r2, #1
    mov     r3, r4
    bl      _sx_cmd_read
    cmp     r0, #0
    bne     .Lrx_crc_err

.Lrx_pkt_status:
    /* GET_PACKET_STATUS (0x14) -> [rssi_pkt, snr_pkt, signal_rssi] */
    movs    r0, #3
    str     r0, [sp, #0]
    movs    r0, #SX1262_CMD_GET_PACKET_STATUS
    movs    r1, #0
    movs    r2, #0
    add     r3, sp, #8
    bl      _sx_cmd_read
    cmp     r0, #0
    bne     .Lrx_crc_err

    /* rssi_abs = rssi_pkt / 2; snr = (i8)snr_pkt (already SNR * 4) */
    cbz     r7, 1f
    ldrb    r0, [sp, #8]
    lsrs    r0, r0, #1
    strb    r0, [r7, #0]
1:
    cbz     r6, 2f
    ldrb    r0, [sp, #9]
    strb    r0, [r6, #0]
2:
    mov     r0, r9
    b       .Lrx_ret

.Lrx_crc_err:
    mov     r0, #-1
    b       .Lrx_ret

.Lrx_nothing:
    movs    r0, #0
.Lrx_ret:
    add     sp, sp, #16
    pop     {r4-r10, pc}
    .size sx1262_poll_rx, . - sx1262_poll_rx


/* ----------------------------------------------------------------------------
 * u32 sx1262_cad() -> 1 if channel busy (or timeout), 0 if clear.
 * Leaves radio back in RX mode.
 * ---------------------------------------------------------------------------- */
    .global sx1262_cad
    .type sx1262_cad, %function
    .thumb_func
sx1262_cad:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    movs    r5, #0

    /* SET_STANDBY(0) */
    movs    r0, #0
    strb    r0, [sp, #0]
    movs    r0, #SX1262_CMD_SET_STANDBY
    mov     r1, sp
    movs    r2, #1
    bl      _sx_cmd
    cmp     r0, #0
    bne     .Lcad_done

    /* SET_CAD_PARAMS: [0x01 (2 sym), sf + 13, 10, 0x00, 0, 0, 0] */
    ldr     r1, =sx1262_cfg
    ldrb    r2, [r1, #RCFG_OFF_SF]
    adds    r2, r2, #13
    movs    r0, #0x01
    strb    r0, [sp, #0]
    strb    r2, [sp, #1]
    movs    r0, #10
    strb    r0, [sp, #2]
    movs    r0, #0
    strb    r0, [sp, #3]
    strb    r0, [sp, #4]
    strb    r0, [sp, #5]
    strb    r0, [sp, #6]
    movs    r0, #SX1262_CMD_SET_CAD_PARAMS
    mov     r1, sp
    movs    r2, #7
    bl      _sx_cmd

    movw    r0, #(SX1262_IRQ_CAD_DONE | SX1262_IRQ_CAD_DETECTED)
    movw    r1, #SX1262_IRQ_CAD_DONE
    bl      _sx_set_irq

    movw    r0, #SX1262_IRQ_ALL
    bl      _sx_clear_irq

    /* SET_CAD (0xC5) */
    movs    r0, #SX1262_CMD_SET_CAD
    movs    r1, #0
    movs    r2, #0
    bl      _sx_cmd
    cmp     r0, #0
    bne     .Lcad_done

    /* Poll for CAD_DONE with effective-BW symbol-based timeout (#27):
     * cad_timeout_ms = (3 * (1 << sf) * 1000) / eff_bw_hz + 20 */
    ldr     r0, =sx1262_cfg
    bl      sx1262_cad_timeout_ms
    mov     r4, r0
.Lcad_wait:
    bl      _sx_get_irq
    mov     r5, r0
    tst     r5, #SX1262_IRQ_CAD_DONE
    bne     .Lcad_done
    movs    r0, #1
    bl      hal_delay_ms
    subs    r4, r4, #1
    bne     .Lcad_wait

.Lcad_done:
    bl      sx1262_set_rx

    /* Clear (0) iff CAD_DONE set AND CAD_DETECTED clear; else busy (1) */
    tst     r5, #SX1262_IRQ_CAD_DONE
    beq     .Lcad_busy
    tst     r5, #SX1262_IRQ_CAD_DETECTED
    bne     .Lcad_busy
    movs    r0, #0
    b       .Lcad_ret
.Lcad_busy:
    movs    r0, #1
.Lcad_ret:
    add     sp, sp, #16
    pop     {r4-r6, pc}
    .size sx1262_cad, . - sx1262_cad


/* ----------------------------------------------------------------------------
 * Internal helper: (r0=eff_bw_hz, r1=bw_code) _sx_select_bw(u32 req_bw_hz)
 * Selects nearest Semtech SX126x bandwidth mode and returns its exact Hz (#27).
 * ---------------------------------------------------------------------------- */
    .type _sx_select_bw, %function
    .thumb_func
_sx_select_bw:
    movw    r2, #9100
    cmp     r0, r2
    bls     .Lsbw_00
    movw    r2, #13000
    cmp     r0, r2
    bls     .Lsbw_08
    movw    r2, #18200
    cmp     r0, r2
    bls     .Lsbw_01
    movw    r2, #26000
    cmp     r0, r2
    bls     .Lsbw_09
    movw    r2, #36400
    cmp     r0, r2
    bls     .Lsbw_02
    movw    r2, #52000
    cmp     r0, r2
    bls     .Lsbw_0A
    ldr     r2, =93750
    cmp     r0, r2
    bls     .Lsbw_03
    ldr     r2, =187500
    cmp     r0, r2
    bls     .Lsbw_04
    ldr     r2, =375000
    cmp     r0, r2
    bls     .Lsbw_05
    ldr     r0, =500000; movs r1, #0x06; bx lr
.Lsbw_00: movw r0, #7812;    movs r1, #0x00; bx lr
.Lsbw_08: movw r0, #10417;   movs r1, #0x08; bx lr
.Lsbw_01: movw r0, #15625;   movs r1, #0x01; bx lr
.Lsbw_09: movw r0, #20833;   movs r1, #0x09; bx lr
.Lsbw_02: movw r0, #31250;   movs r1, #0x02; bx lr
.Lsbw_0A: movw r0, #41667;   movs r1, #0x0A; bx lr
.Lsbw_03: ldr  r0, =62500;   movs r1, #0x03; bx lr
.Lsbw_04: ldr  r0, =125000;  movs r1, #0x04; bx lr
.Lsbw_05: ldr  r0, =250000;  movs r1, #0x05; bx lr
    .size _sx_select_bw, . - _sx_select_bw


/* ----------------------------------------------------------------------------
 * u32 sx1262_cad_timeout_ms(const RadioParams *cfg)
 * Phase 2 #27: effective-BW CAD deadline = (3 * (1 << sf) * 1000) / eff_bw_hz + 20.
 * ---------------------------------------------------------------------------- */
    .global sx1262_cad_timeout_ms
    .type sx1262_cad_timeout_ms, %function
    .thumb_func
sx1262_cad_timeout_ms:
    push    {r4, lr}
    mov     r4, r0
    ldr     r0, [r4, #RCFG_OFF_BW_HZ]
    bl      _sx_select_bw           /* r0 = eff_bw_hz */
    mov     r2, r0
    ldrb    r3, [r4, #RCFG_OFF_SF]
    cmp     r3, #5
    it      lo
    movlo   r3, #5
    cmp     r3, #12
    it      hi
    movhi   r3, #12
    movs    r0, #1
    lsl     r0, r0, r3              /* 1 << sf (32..4096) */
    movw    r1, #3000               /* 3 * 1000 */
    mul     r0, r0, r1              /* max 4096 * 3000 = 12,288,000 (fits u32!) */
    udiv    r0, r0, r2
    adds    r0, r0, #20
    pop     {r4, pc}
    .size sx1262_cad_timeout_ms, . - sx1262_cad_timeout_ms
