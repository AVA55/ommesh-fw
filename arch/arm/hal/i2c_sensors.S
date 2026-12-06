/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Full nRF52840 I2C Environmental & Power Sensors
 *
 * Probes and reads all 9 standard MeshCore I2C sensors over shared TWIM0:
 *   ch2+ in upstream SENSOR_TABLE order:
 *     1. AHTX0  (0x38)           -> temp, hum
 *     2. BME280 (0x76 / 0x77)    -> temp, baro, hum  (chip_id 0x60)
 *     3. BMP280 (0x76 / 0x77)    -> temp, baro       (chip_id 0x58)
 *     4. SHTC3  (0x70)           -> temp, hum
 *     5. SHT4X  (0x44 / 0x45)    -> temp, hum
 *     6. INA219 (0x40)           -> volt, curr, power (power-down after sample!)
 *     7. INA226 (0x44)           -> volt, curr, power (power-down after sample!)
 *     8. SHT3X  (0x44 / 0x45)    -> temp, hum
 *   Plus external RTC:
 *     9. DS3231 (0x68)           -> UTC RTC sync on boot
 * ============================================================================ */
    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

    .equ BCFG_I2C_SDA,          26

    /* Reading struct offsets (matching lpp_sensors.S) */
    .equ INA_OFF_BUS_MV,        0
    .equ INA_OFF_CUR_UA,        4
    .equ INA_OFF_POW_MW,        8
    .equ BME_OFF_TEMP_X100,     0
    .equ BME_OFF_PRESS_PA,      4
    .equ BME_OFF_HUM_X100,      8
    .equ SHT_OFF_TEMP_X100,     0
    .equ SHT_OFF_HUM_X100,      4

    /* Sensor state flags & addresses (0 = absent) */
    .section .bss.i2c_sensors, "aw", %nobits
    .balign 4
g_s_inited:         .word 0
g_s_aht_addr:       .byte 0
g_s_bme_addr:       .byte 0
g_s_bmp_addr:       .byte 0
g_s_shtc3_addr:     .byte 0
g_s_sht4x_addr:     .byte 0
g_s_ina219_addr:    .byte 0
g_s_ina226_addr:    .byte 0
g_s_sht3x_addr:     .byte 0
g_s_ds3231_addr:    .byte 0
g_s_pad:            .byte 0
g_s_ina226_die:     .hword 0
g_s_bme_calib:      .space 36       /* 33 bytes used */
g_s_bmp_calib:      .space 36       /* 24 bytes used + 9 zero pad */
    .global g_i2c_scan_str
g_i2c_scan_str:     .space 128

    .text

/* ============================================================================
 * Small I2C Register Helpers
 * ============================================================================ */

/* _i2c_wr1(addr=r0, reg=r1, val=r2) -> 0=ok, 1=err */
    .type _i2c_wr1, %function
    .thumb_func
_i2c_wr1:
    push    {lr}
    sub     sp, sp, #4
    strb    r1, [sp, #0]
    strb    r2, [sp, #1]
    mov     r1, sp
    movs    r2, #2
    bl      hal_twim_write
    add     sp, sp, #4
    pop     {pc}

/* _i2c_wr_be16(addr=r0, reg=r1, val16=r2) -> 0=ok, 1=err */
    .type _i2c_wr_be16, %function
    .thumb_func
_i2c_wr_be16:
    push    {lr}
    sub     sp, sp, #4
    strb    r1, [sp, #0]
    lsrs    r3, r2, #8
    strb    r3, [sp, #1]
    strb    r2, [sp, #2]
    mov     r1, sp
    movs    r2, #3
    bl      hal_twim_write
    add     sp, sp, #4
    pop     {pc}

/* _i2c_rd_reg(addr=r0, reg=r1, rx_buf=r2, rx_len=r3) -> 0=ok, 1=err */
    .type _i2c_rd_reg, %function
    .thumb_func
_i2c_rd_reg:
    push    {lr}
    sub     sp, sp, #12             /* [sp+0]=rx_len, [sp+4]=reg_byte (8B aligned) */
    strb    r1, [sp, #4]
    str     r3, [sp, #0]
    mov     r3, r2                  /* rx_buf */
    add     r1, sp, #4              /* &reg_byte */
    movs    r2, #1                  /* tx_len = 1 */
    bl      hal_twim_write_read
    add     sp, sp, #12
    pop     {pc}

/* _i2c_rd_be16(addr=r0, reg=r1, u16 *out=r2) -> 0=ok, 1=err */
    .type _i2c_rd_be16, %function
    .thumb_func
_i2c_rd_be16:
    push    {r4, lr}
    sub     sp, sp, #8
    mov     r4, r2
    mov     r2, sp
    movs    r3, #2
    bl      _i2c_rd_reg
    cmp     r0, #0
    bne     1f
    ldrb    r1, [sp, #0]
    ldrb    r2, [sp, #1]
    orr     r1, r2, r1, lsl #8
    strh    r1, [r4]
1:
    add     sp, sp, #8
    pop     {r4, pc}

/* _i2c_has_bus() -> 1 if board has I2C pins, 0 otherwise */
    .type _i2c_has_bus, %function
    .thumb_func
_i2c_has_bus:
    ldr     r0, =board_config
    ldrb    r0, [r0, #BCFG_I2C_SDA]
    cmp     r0, #0xFF
    ite     eq
    moveq   r0, #0
    movne   r0, #1
    bx      lr

/* ============================================================================
 * Bounded String Formatting Helpers (r8=buf, r9=pos, r10=cap)
 * ============================================================================ */
    .type _sf_putc, %function
    .thumb_func
_sf_putc:
    cmp     r9, r10
    bhs     1f
    strb    r0, [r8, r9]
    add     r9, r9, #1
1:  bx      lr

    .type _sf_puts, %function
    .thumb_func
_sf_puts:
    push    {r4, lr}
    mov     r4, r0
1:  ldrb    r0, [r4], #1
    cbz     r0, 2f
    bl      _sf_putc
    b       1b
2:  pop     {r4, pc}

    .type _sf_put_u32, %function
    .thumb_func
_sf_put_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10
    cbnz    r0, 1f
    movs    r0, #'0'
    bl      _sf_putc
    b       3f
1:  udiv    r1, r0, r6
    mls     r2, r1, r6, r0
    adds    r2, r2, #'0'
    strb    r2, [r4, r5]
    adds    r5, r5, #1
    mov     r0, r1
    cmp     r0, #0
    bne     1b
2:  subs    r5, r5, #1
    ldrb    r0, [r4, r5]
    bl      _sf_putc
    cmp     r5, #0
    bne     2b
3:  add     sp, sp, #16
    pop     {r4-r6, pc}

/* Append 2-digit uppercase hex byte r0 as "0xXX" */
    .type _sf_put_hex2, %function
    .thumb_func
_sf_put_hex2:
    push    {r4-r5, lr}
    mov     r4, r0
    adr     r5, .Lsf_hex
    movs    r0, #'0'; bl _sf_putc
    movs    r0, #'x'; bl _sf_putc
    lsrs    r0, r4, #4
    and     r0, r0, #0x0F
    ldrb    r0, [r5, r0]
    bl      _sf_putc
    and     r0, r4, #0x0F
    ldrb    r0, [r5, r0]
    bl      _sf_putc
    pop     {r4-r5, pc}
    .balign 4
.Lsf_hex: .ascii "0123456789ABCDEF"

/* Append signed tenths (r0 = val * 10) -> e.g. -52 -> "-5.2", 245 -> "24.5" */
    .type _sf_put_tenths, %function
    .thumb_func
_sf_put_tenths:
    push    {r4-r5, lr}
    mov     r4, r0
    cmp     r4, #0
    bge     1f
    movs    r0, #'-'; bl _sf_putc
    rsbs    r4, r4, #0
1:  movs    r5, #10
    udiv    r0, r4, r5
    mls     r4, r0, r5, r4
    bl      _sf_put_u32
    movs    r0, #'.'; bl _sf_putc
    adds    r0, r4, #'0'
    bl      _sf_putc
    pop     {r4-r5, pc}

/* Append signed hundredths (r0 = val * 100) -> e.g. 419 -> "4.19" */
    .type _sf_put_hund, %function
    .thumb_func
_sf_put_hund:
    push    {r4-r5, lr}
    mov     r4, r0
    cmp     r4, #0
    bge     1f
    movs    r0, #'-'; bl _sf_putc
    rsbs    r4, r4, #0
1:  movs    r5, #100
    udiv    r0, r4, r5
    mls     r4, r0, r5, r4
    bl      _sf_put_u32
    movs    r0, #'.'; bl _sf_putc
    movs    r5, #10
    udiv    r0, r4, r5
    mls     r4, r0, r5, r4
    adds    r0, r0, #'0'; bl _sf_putc
    adds    r0, r4, #'0'; bl _sf_putc
    pop     {r4-r5, pc}

/* ============================================================================
 * Individual Sensor Probe & Read Drivers
 * ============================================================================ */

/* Probe AHTX0 @ 0x38 */
    .type _probe_ahtx0, %function
    .thumb_func
_probe_ahtx0:
    push    {lr}
    sub     sp, sp, #8
    movs    r0, #0x38
    mov     r1, sp
    movs    r2, #1
    bl      hal_twim_read
    cmp     r0, #0
    bne     1f
    /* Send soft init [0xBE, 0x08, 0x00] (tolerates NACK on AHT21) */
    movs    r0, #0xBE; strb r0, [sp, #0]
    movs    r0, #0x08; strb r0, [sp, #1]
    movs    r0, #0x00; strb r0, [sp, #2]
    movs    r0, #0x38; mov r1, sp; movs r2, #3
    bl      hal_twim_write
    movs    r0, #10
    bl      hal_delay_ms
    ldr     r1, =g_s_aht_addr
    movs    r0, #0x38
    strb    r0, [r1]
1:  add     sp, sp, #8
    pop     {pc}

/* _read_ahtx0(ShtReading *out=r0) -> 1=ok, 0=err */
    .type _read_ahtx0, %function
    .thumb_func
_read_ahtx0:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, r0
    ldr     r0, =g_s_aht_addr
    ldrb    r5, [r0]
    cmp     r5, #0
    beq     .Lra_err
    movs    r0, #0xAC; strb r0, [sp, #0]
    movs    r0, #0x33; strb r0, [sp, #1]
    movs    r0, #0x00; strb r0, [sp, #2]
    mov     r0, r5; mov r1, sp; movs r2, #3
    bl      hal_twim_write
    cmp     r0, #0
    bne     .Lra_err
    movs    r0, #80
    bl      hal_delay_ms
    mov     r0, r5; mov r1, sp; movs r2, #6
    bl      hal_twim_read
    cmp     r0, #0
    bne     .Lra_err
    ldrb    r0, [sp, #0]
    tst     r0, #0x80
    bne     .Lra_err
    /* raw_h = (d[1]<<12) | (d[2]<<4) | (d[3]>>4) */
    ldrb    r0, [sp, #1]
    ldrb    r1, [sp, #2]
    ldrb    r2, [sp, #3]
    lsls    r0, r0, #12
    orr     r0, r0, r1, lsl #4
    orr     r0, r0, r2, lsr #4
    movw    r3, #10000
    umull   r0, r1, r0, r3
    lsrs    r0, r0, #20
    orr     r0, r0, r1, lsl #12
    str     r0, [r4, #SHT_OFF_HUM_X100]
    /* raw_t = ((d[3]&0xF)<<16) | (d[4]<<8) | d[5] */
    and     r0, r2, #0x0F
    ldrb    r1, [sp, #4]
    ldrb    r2, [sp, #5]
    lsls    r0, r0, #16
    orr     r0, r0, r1, lsl #8
    orr     r0, r0, r2
    movw    r3, #20000
    umull   r0, r1, r0, r3
    lsrs    r0, r0, #20
    orr     r0, r0, r1, lsl #12
    movw    r3, #5000
    subs    r0, r0, r3
    str     r0, [r4, #SHT_OFF_TEMP_X100]
    movs    r0, #1
    add     sp, sp, #16
    pop     {r4-r6, pc}
.Lra_err:
    movs    r0, #0
    add     sp, sp, #16
    pop     {r4-r6, pc}

/* Probe BME280 (chip_id 0x60) and BMP280 (chip_id 0x58) at 0x76 then 0x77 */
    .type _probe_bmx280, %function
    .thumb_func
_probe_bmx280:
    push    {r4-r5, lr}
    sub     sp, sp, #8
    movs    r4, #0x76
.Lpbx_lp:
    mov     r0, r4
    movs    r1, #0xD0               /* REG_ID */
    mov     r2, sp
    movs    r3, #1
    bl      _i2c_rd_reg
    cmp     r0, #0
    bne     .Lpbx_next
    ldrb    r5, [sp, #0]
    cmp     r5, #0x60               /* BME280 */
    beq     .Lpbx_bme
    cmp     r5, #0x58               /* BMP280 */
    beq     .Lpbx_bmp
    b       .Lpbx_next

.Lpbx_bme:
    ldr     r0, =g_s_bme_addr
    ldrb    r1, [r0]
    cbnz    r1, .Lpbx_next
    /* Read 26B @ 0x88 + 7B @ 0xE1 */
    mov     r0, r4; movs r1, #0x88; ldr r2, =g_s_bme_calib; movs r3, #26
    bl      _i2c_rd_reg
    cmp     r0, #0; bne .Lpbx_next
    mov     r0, r4; movs r1, #0xE1; ldr r2, =(g_s_bme_calib + 26); movs r3, #7
    bl      _i2c_rd_reg
    cmp     r0, #0; bne .Lpbx_next
    mov     r0, r4; movs r1, #0xF2; movs r2, #0x01 /* ctrl_hum = x1 */
    bl      _i2c_wr1
    cmp     r0, #0; bne .Lpbx_next
    ldr     r0, =g_s_bme_addr
    strb    r4, [r0]
    b       .Lpbx_next

.Lpbx_bmp:
    ldr     r0, =g_s_bmp_addr
    ldrb    r1, [r0]
    cbnz    r1, .Lpbx_next
    /* Zero 33B calib then read 24B @ 0x88 */
    ldr     r0, =g_s_bmp_calib
    movs    r1, #0
    movs    r2, #0
1:  strb    r1, [r0, r2]; adds r2, r2, #1; cmp r2, #36; blo 1b
    mov     r0, r4; movs r1, #0x88; ldr r2, =g_s_bmp_calib; movs r3, #24
    bl      _i2c_rd_reg
    cmp     r0, #0; bne .Lpbx_next
    ldr     r0, =g_s_bmp_addr
    strb    r4, [r0]

.Lpbx_next:
    adds    r4, r4, #1
    cmp     r4, #0x78
    blo     .Lpbx_lp
    add     sp, sp, #8
    pop     {r4-r5, pc}

/* _read_bmx280(u32 addr=r0, const u8 *calib=r1, u32 is_bme=r2, BmeReading *out=r3) -> 1=ok, 0=err */
    .type _read_bmx280, %function
    .thumb_func
_read_bmx280:
    push    {r4-r8, lr}
    sub     sp, sp, #16             /* [sp+0..7] data8, [sp+8] status */
    mov     r4, r0                  /* addr */
    mov     r5, r1                  /* calib */
    mov     r6, r2                  /* is_bme */
    mov     r7, r3                  /* out */
    cbz     r4, .Lrbx_err

    /* Trigger forced x1/x1 measurement (0x25 -> 0xF4); chip auto-sleeps after! */
    mov     r0, r4; movs r1, #0xF4; movs r2, #0x25
    bl      _i2c_wr1
    cmp     r0, #0
    bne     .Lrbx_err

    /* Poll status (0xF3) bit 3 up to 10 x 2ms */
    movs    r8, #10
1:  mov     r0, r4; movs r1, #0xF3; add r2, sp, #8; movs r3, #1
    bl      _i2c_rd_reg
    cmp     r0, #0
    bne     .Lrbx_err
    ldrb    r0, [sp, #8]
    tst     r0, #0x08
    beq     2f
    movs    r0, #2
    bl      hal_delay_ms
    subs    r8, r8, #1
    bne     1b

2:  /* Read 8B (BME280) or 6B (BMP280) from 0xF7 */
    movs    r0, #0x80; strb r0, [sp, #6]
    movs    r0, #0x00; strb r0, [sp, #7]
    mov     r0, r4
    movs    r1, #0xF7
    mov     r2, sp
    cmp     r6, #0
    ite     ne
    movne   r3, #8
    moveq   r3, #6
    bl      _i2c_rd_reg
    cmp     r0, #0
    bne     .Lrbx_err

    mov     r0, r5                  /* calib33 */
    mov     r1, sp                  /* data8 */
    mov     r2, r7                  /* BmeReading* */
    bl      mc_sensor_decode_bme280
    add     sp, sp, #16
    pop     {r4-r8, pc}
.Lrbx_err:
    movs    r0, #0
    add     sp, sp, #16
    pop     {r4-r8, pc}

/* Probe SHTC3 @ 0x70 */
    .type _probe_shtc3, %function
    .thumb_func
_probe_shtc3:
    push    {lr}
    sub     sp, sp, #12
    movs    r0, #0x35; strb r0, [sp, #0]
    movs    r0, #0x17; strb r0, [sp, #1]
    movs    r0, #0x70; mov r1, sp; movs r2, #2
    bl      hal_twim_write
    cmp     r0, #0; bne 1f
    movs    r0, #1; bl hal_delay_ms
    movs    r0, #0xEF; strb r0, [sp, #0]
    movs    r0, #0xC8; strb r0, [sp, #1]
    movs    r0, #3; str r0, [sp, #8]
    /* hal_twim_write_read(0x70, sp, 2, sp+4, 3) */
    sub     sp, sp, #8
    movs    r0, #3; str r0, [sp, #0]
    movs    r0, #0x70; add r1, sp, #8; movs r2, #2; add r3, sp, #12
    bl      hal_twim_write_read
    add     sp, sp, #8
    cmp     r0, #0; bne 1f
    ldrb    r1, [sp, #4]; ldrb r2, [sp, #5]
    orr     r1, r2, r1, lsl #8
    movw    r2, #0x083F
    and     r1, r1, r2
    movw    r2, #0x0807
    cmp     r1, r2; bne 1f
    /* Sleep SHTC3 */
    movs    r0, #0xB0; strb r0, [sp, #0]
    movs    r0, #0x98; strb r0, [sp, #1]
    movs    r0, #0x70; mov r1, sp; movs r2, #2
    bl      hal_twim_write
    ldr     r1, =g_s_shtc3_addr
    movs    r0, #0x70
    strb    r0, [r1]
1:  add     sp, sp, #12
    pop     {pc}

/* _read_shtc3(ShtReading *out=r0) -> 1=ok, 0=err */
    .type _read_shtc3, %function
    .thumb_func
_read_shtc3:
    push    {r4-r5, lr}
    sub     sp, sp, #20             /* 12+20=32B (8B aligned) */
    mov     r4, r0
    ldr     r0, =g_s_shtc3_addr
    ldrb    r0, [r0]
    cbz     r0, .Lrsc_err
    movs    r0, #0x35; strb r0, [sp, #0]
    movs    r0, #0x17; strb r0, [sp, #1]
    movs    r0, #0x70; mov r1, sp; movs r2, #2
    bl      hal_twim_write
    cmp     r0, #0; bne .Lrsc_err
    movs    r0, #1; bl hal_delay_ms
    movs    r0, #0x78; strb r0, [sp, #0]
    movs    r0, #0x66; strb r0, [sp, #1]
    movs    r0, #0x70; mov r1, sp; movs r2, #2
    bl      hal_twim_write
    cmp     r0, #0; bne .Lrsc_err
    movs    r0, #15; bl hal_delay_ms
    movs    r0, #0x70; add r1, sp, #4; movs r2, #6
    bl      hal_twim_read
    mov     r5, r0
    movs    r0, #0xB0; strb r0, [sp, #0]
    movs    r0, #0x98; strb r0, [sp, #1]
    movs    r0, #0x70; mov r1, sp; movs r2, #2
    bl      hal_twim_write
    cmp     r5, #0; bne .Lrsc_err
    add     r0, sp, #4
    movs    r1, #0
    mov     r2, r4
    bl      mc_sensor_decode_sht3x_4x
    add     sp, sp, #20
    pop     {r4-r5, pc}
.Lrsc_err:
    movs    r0, #0
    add     sp, sp, #20
    pop     {r4-r5, pc}

/* Probe INA219 @ 0x40 (sets power-down 0x3998 & 32V/2A calibration 4096) */
    .type _probe_ina219, %function
    .thumb_func
_probe_ina219:
    push    {lr}
    movs    r0, #0x40; movs r1, #0x00; movw r2, #0x3998
    bl      _i2c_wr_be16
    cmp     r0, #0; bne 1f
    movs    r0, #0x40; movs r1, #0x05; movw r2, #4096
    bl      _i2c_wr_be16
    cmp     r0, #0; bne 1f
    ldr     r1, =g_s_ina219_addr
    movs    r0, #0x40
    strb    r0, [r1]
1:  pop     {pc}

/* _read_ina219(InaReading *out=r0) -> 1=ok, 0=err */
    .type _read_ina219, %function
    .thumb_func
_read_ina219:
    push    {r4-r6, lr}
    sub     sp, sp, #16             /* [sp+0..5]=regs6 (bus, cur, pow) */
    mov     r4, r0
    movs    r6, #0                  /* ok = 0 */
    ldr     r0, =g_s_ina219_addr
    ldrb    r0, [r0]
    cmp     r0, #0
    beq     .Lr19_done

    /* Restore calibration 4096 & trigger single-shot 0x399B */
    movs    r0, #0x40; movs r1, #0x05; movw r2, #4096
    bl      _i2c_wr_be16
    cmp     r0, #0; bne .Lr19_pd
    movs    r0, #0x40; movs r1, #0x00; movw r2, #0x399B
    bl      _i2c_wr_be16
    cmp     r0, #0; bne .Lr19_pd

    movs    r0, #2
    bl      hal_delay_ms

    /* Wait for CNVR bit 1 in REG_BUS_VOLTAGE (0x02), up to 4 tries */
    movs    r5, #4
1:  movs    r0, #0x40; movs r1, #0x02; mov r2, sp; movs r3, #2
    bl      _i2c_rd_reg
    cmp     r0, #0; bne .Lr19_pd
    ldrb    r0, [sp, #1]
    tst     r0, #0x02               /* CONVERSION_READY bit 1 */
    bne     2f
    movs    r0, #1
    bl      hal_delay_ms
    subs    r5, r5, #1
    bne     1b
    b       .Lr19_pd

2:  /* Read current (0x04) then power (0x03) */
    movs    r0, #0x40; movs r1, #0x04; add r2, sp, #2; movs r3, #2
    bl      _i2c_rd_reg
    cmp     r0, #0; bne .Lr19_pd
    movs    r0, #0x40; movs r1, #0x03; add r2, sp, #4; movs r3, #2
    bl      _i2c_rd_reg
    cmp     r0, #0; bne .Lr19_pd

    mov     r0, sp
    movw    r1, #0x399B
    mov     r2, r4
    bl      mc_sensor_decode_ina219
    mov     r6, r0

.Lr19_pd:
    /* Always put INA219 back into power-down (0x3998) for solar battery life! */
    movs    r0, #0x40; movs r1, #0x00; movw r2, #0x3998
    bl      _i2c_wr_be16
.Lr19_done:
    mov     r0, r6
    add     sp, sp, #16
    pop     {r4-r6, pc}

/* Probe INA226 @ 0x44 (verifies DIE_ID 0x2260/0x2261 before touching config!) */
    .type _probe_ina226, %function
    .thumb_func
_probe_ina226:
    push    {r4, lr}
    sub     sp, sp, #8
    movs    r0, #0x44; movs r1, #0xFF; mov r2, sp
    bl      _i2c_rd_be16
    cmp     r0, #0; bne 1f
    ldrh    r4, [sp, #0]
    movw    r1, #0x2260; cmp r4, r1; beq 2f
    movw    r1, #0x2261; cmp r4, r1; bne 1f
2:  movs    r0, #0x44; movs r1, #0x00; movw r2, #0x4520
    bl      _i2c_wr_be16
    cmp     r0, #0; bne 1f
    movs    r0, #0x44; movs r1, #0x05; movw r2, #2097
    bl      _i2c_wr_be16
    cmp     r0, #0; bne 1f
    ldr     r1, =g_s_ina226_addr
    movs    r0, #0x44
    strb    r0, [r1]
    ldr     r1, =g_s_ina226_die
    strh    r4, [r1]
1:  add     sp, sp, #8
    pop     {r4, pc}

/* _read_ina226(InaReading *out=r0) -> 1=ok, 0=err */
    .type _read_ina226, %function
    .thumb_func
_read_ina226:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, r0
    movs    r6, #0
    ldr     r0, =g_s_ina226_addr
    ldrb    r0, [r0]
    cmp     r0, #0
    beq     .Lr26_done

    movs    r0, #0x44; movs r1, #0x05; movw r2, #2097
    bl      _i2c_wr_be16
    cmp     r0, #0; bne .Lr26_pd
    movs    r0, #0x44; movs r1, #0x00; movw r2, #0x4523
    bl      _i2c_wr_be16
    cmp     r0, #0; bne .Lr26_pd

    movs    r0, #40
    bl      hal_delay_ms
    movs    r5, #4
1:  movs    r0, #0x44; movs r1, #0x06; add r2, sp, #8
    bl      _i2c_rd_be16
    cmp     r0, #0; bne .Lr26_pd
    ldrh    r0, [sp, #8]
    tst     r0, #0x0008             /* CVRF bit 3 */
    bne     2f
    movs    r0, #2
    bl      hal_delay_ms
    subs    r5, r5, #1
    bne     1b
    b       .Lr26_pd

2:  movs    r0, #0x44; movs r1, #0x02; mov r2, sp; movs r3, #2
    bl      _i2c_rd_reg
    cmp     r0, #0; bne .Lr26_pd
    movs    r0, #0x44; movs r1, #0x04; add r2, sp, #2; movs r3, #2
    bl      _i2c_rd_reg
    cmp     r0, #0; bne .Lr26_pd
    movs    r0, #0x44; movs r1, #0x03; add r2, sp, #4; movs r3, #2
    bl      _i2c_rd_reg
    cmp     r0, #0; bne .Lr26_pd

    mov     r0, sp
    ldr     r1, =g_s_ina226_die; ldrh r1, [r1]
    movw    r2, #0x4523
    mov     r3, r4
    bl      mc_sensor_decode_ina226
    mov     r6, r0

.Lr26_pd:
    movs    r0, #0x44; movs r1, #0x00; movw r2, #0x4520
    bl      _i2c_wr_be16
.Lr26_done:
    mov     r0, r6
    add     sp, sp, #16
    pop     {r4-r6, pc}

/* Probe SHT4X @ 0x44..0x45 (skips address if INA226 took 0x44) */
    .type _probe_sht4x, %function
    .thumb_func
_probe_sht4x:
    push    {r4-r5, lr}
    sub     sp, sp, #20
    ldr     r0, =g_s_ina226_addr
    ldrb    r5, [r0]
    movs    r4, #0x44
.Lp4x_lp:
    cmp     r4, r5
    beq     .Lp4x_next
    movs    r0, #0x89; strb r0, [sp, #0]
    mov     r0, r4; mov r1, sp; movs r2, #1
    bl      hal_twim_write
    cmp     r0, #0; bne .Lp4x_next
    movs    r0, #2; bl hal_delay_ms
    mov     r0, r4; add r1, sp, #4; movs r2, #6
    bl      hal_twim_read
    cmp     r0, #0; bne .Lp4x_next
    /* Verify both Sensirion CRCs via mc_sensor_decode_sht3x_4x */
    add     r0, sp, #4; movs r1, #1; add r2, sp, #12
    bl      mc_sensor_decode_sht3x_4x
    cmp     r0, #0; beq .Lp4x_next
    ldr     r0, =g_s_sht4x_addr
    strb    r4, [r0]
    b       .Lp4x_done
.Lp4x_next:
    adds    r4, r4, #1
    cmp     r4, #0x46
    blo     .Lp4x_lp
.Lp4x_done:
    add     sp, sp, #20
    pop     {r4-r5, pc}

/* _read_sht4x(ShtReading *out=r0) -> 1=ok, 0=err */
    .type _read_sht4x, %function
    .thumb_func
_read_sht4x:
    push    {r4-r5, lr}
    sub     sp, sp, #16
    mov     r4, r0
    ldr     r0, =g_s_sht4x_addr
    ldrb    r5, [r0]
    cbz     r5, .Lr4x_err
    movs    r0, #0xFD; strb r0, [sp, #0]
    mov     r0, r5; mov r1, sp; movs r2, #1
    bl      hal_twim_write
    cmp     r0, #0; bne .Lr4x_err
    movs    r0, #10; bl hal_delay_ms
    mov     r0, r5; add r1, sp, #4; movs r2, #6
    bl      hal_twim_read
    cmp     r0, #0; bne .Lr4x_err
    add     r0, sp, #4; movs r1, #1; mov r2, r4
    bl      mc_sensor_decode_sht3x_4x
    add     sp, sp, #16
    pop     {r4-r5, pc}
.Lr4x_err:
    movs    r0, #0
    add     sp, sp, #16
    pop     {r4-r5, pc}

/* Probe SHT3X @ 0x44..0x45 (skips addresses already taken by INA226 or SHT4X) */
    .type _probe_sht3x, %function
    .thumb_func
_probe_sht3x:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    ldr     r0, =g_s_ina226_addr; ldrb r5, [r0]
    ldr     r0, =g_s_sht4x_addr;  ldrb r6, [r0]
    movs    r4, #0x44
.Lp3x_lp:
    cmp     r4, r5; beq .Lp3x_next
    cmp     r4, r6; beq .Lp3x_next
    movs    r0, #0xF3; strb r0, [sp, #8]
    movs    r0, #0x2D; strb r0, [sp, #9]
    movs    r0, #3;    str  r0, [sp, #0]
    mov     r0, r4; add r1, sp, #8; movs r2, #2; add r3, sp, #12
    bl      hal_twim_write_read
    cmp     r0, #0; bne .Lp3x_next
    ldr     r0, =g_s_sht3x_addr
    strb    r4, [r0]
    b       .Lp3x_done
.Lp3x_next:
    adds    r4, r4, #1
    cmp     r4, #0x46
    blo     .Lp3x_lp
.Lp3x_done:
    add     sp, sp, #16
    pop     {r4-r6, pc}

/* _read_sht3x(ShtReading *out=r0) -> 1=ok, 0=err */
    .type _read_sht3x, %function
    .thumb_func
_read_sht3x:
    push    {r4-r5, lr}
    sub     sp, sp, #16
    mov     r4, r0
    ldr     r0, =g_s_sht3x_addr
    ldrb    r5, [r0]
    cbz     r5, .Lr3x_err
    movs    r0, #0x24; strb r0, [sp, #0]
    movs    r0, #0x00; strb r0, [sp, #1]
    mov     r0, r5; mov r1, sp; movs r2, #2
    bl      hal_twim_write
    cmp     r0, #0; bne .Lr3x_err
    movs    r0, #16; bl hal_delay_ms
    mov     r0, r5; add r1, sp, #4; movs r2, #6
    bl      hal_twim_read
    cmp     r0, #0; bne .Lr3x_err
    add     r0, sp, #4; movs r1, #0; mov r2, r4
    bl      mc_sensor_decode_sht3x_4x
    add     sp, sp, #16
    pop     {r4-r5, pc}
.Lr3x_err:
    movs    r0, #0
    add     sp, sp, #16
    pop     {r4-r5, pc}

/* Probe DS3231 RTC @ 0x68 and sync node->rtc_sec if valid */
    .type _probe_ds3231, %function
    .thumb_func
_probe_ds3231:
    push    {r4, lr}
    sub     sp, sp, #16             /* sp+0..6: cal7, sp+8..9: ctrl/status, sp+12: epoch */
    mov     r4, r0                  /* node (may be NULL) */
    movs    r0, #0x68; movs r1, #0x00; mov r2, sp; movs r3, #7
    bl      _i2c_rd_reg
    cmp     r0, #0; bne 1f
    movs    r0, #0x68; movs r1, #0x0E; add r2, sp, #8; movs r3, #2
    bl      _i2c_rd_reg
    cmp     r0, #0; bne 1f
    ldr     r0, =g_s_ds3231_addr
    movs    r1, #0x68
    strb    r1, [r0]
    mov     r0, sp
    ldrb    r1, [sp, #8]
    ldrb    r2, [sp, #9]
    add     r3, sp, #12
    bl      mc_sensor_decode_ds3231
    cmp     r0, #0; beq 1f
    cmp     r4, #0; beq 1f
    ldr     r0, [sp, #12]
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, r1
    it      hi
    strhi   r0, [r4, #NODE_OFF_RTC_SEC]
1:  add     sp, sp, #16
    pop     {r4, pc}

/* ============================================================================
 * Public API:
 *   void hal_sensors_init(NodeState *node)
 *   u32  hal_sensors_poll_lpp(u8 *lpp_buf, u32 cap, u32 pos) -> new_pos
 *   u32  hal_sensors_format_scan(u8 *out, u32 cap) -> len
 *   u32  hal_sensors_format_readings(NodeState *node, u8 *out, u32 cap) -> len
 * ============================================================================ */

    .section .text.hal_sensors_init, "ax", %progbits
    .balign 4
    .global hal_sensors_init
    .type hal_sensors_init, %function
    .thumb_func
hal_sensors_init:
    push    {r4, lr}
    mov     r4, r0                  /* node (optional) */
    bl      _i2c_has_bus
    cmp     r0, #0
    beq     .Lhsi_done
    bl      hal_twim_init

    /* Clear detected addresses */
    movs    r0, #0
    ldr     r1, =g_s_aht_addr
    strb    r0, [r1, #0]            /* aht */
    strb    r0, [r1, #1]            /* bme */
    strb    r0, [r1, #2]            /* bmp */
    strb    r0, [r1, #3]            /* shtc3 */
    strb    r0, [r1, #4]            /* sht4x */
    strb    r0, [r1, #5]            /* ina219 */
    strb    r0, [r1, #6]            /* ina226 */
    strb    r0, [r1, #7]            /* sht3x */
    strb    r0, [r1, #8]            /* ds3231 */

    /* Probe INA226 before SHT4x/SHT3x so 0x44 is identified by DIE_ID first */
    bl      _probe_ahtx0
    bl      _probe_bmx280
    bl      _probe_shtc3
    bl      _probe_ina219
    bl      _probe_ina226
    bl      _probe_sht4x
    bl      _probe_sht3x
    mov     r0, r4
    bl      _probe_ds3231

    ldr     r0, =g_s_inited
    movs    r1, #1
    str     r1, [r0]

    /* Populate cached scan string in g_i2c_scan_str */
    ldr     r0, =g_i2c_scan_str
    movs    r1, #127
    bl      _sensors_build_scan_str
    ldr     r1, =g_i2c_scan_str
    movs    r2, #0
    strb    r2, [r1, r0]
.Lhsi_done:
    pop     {r4, pc}
    .size hal_sensors_init, . - hal_sensors_init

/* Helper: _is_addr_taken(u8 addr=r0) -> 1 if claimed by a probed driver, 0 else */
    .type _is_addr_taken, %function
    .thumb_func
_is_addr_taken:
    ldr     r1, =g_s_aht_addr
    movs    r2, #0
1:  ldrb    r3, [r1, r2]
    cmp     r3, r0
    beq     2f
    adds    r2, r2, #1
    cmp     r2, #9
    blo     1b
    movs    r0, #0
    bx      lr
2:  movs    r0, #1
    bx      lr

/* Helper: emit "[, ]ch<N> <NAME> 0x<AA>" if addr != 0; updates ch=r6, cnt=r7 */
    .type _scan_emit_sensor, %function
    .thumb_func
_scan_emit_sensor:
    /* r0=addr, r1=name_cstr, r6=ch (in/out), r7=emitted_cnt (in/out) */
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    cbz     r4, 2f
    cbz     r7, 1f
    ldr     r0, =.Ls_comma_sp; bl _sf_puts
1:  ldr     r0, =.Ls_ch; bl _sf_puts
    mov     r0, r6; bl _sf_put_u32
    movs    r0, #' '; bl _sf_putc
    mov     r0, r5; bl _sf_puts
    movs    r0, #' '; bl _sf_putc
    mov     r0, r4; bl _sf_put_hex2
    adds    r6, r6, #1
    adds    r7, r7, #1
2:  pop     {r4-r5, pc}

/* Internal: _sensors_build_scan_str(u8 *out=r0, u32 cap=r1) -> len */
    .type _sensors_build_scan_str, %function
    .thumb_func
_sensors_build_scan_str:
    push    {r4-r11, lr}
    mov     r8, r0
    movs    r9, #0
    mov     r10, r1
    movs    r6, #2                  /* ch starts at 2 (upstream SENSOR_TABLE order) */
    movs    r7, #0                  /* emitted_cnt */

    ldr     r4, =g_s_aht_addr
    ldrb    r0, [r4, #0]; ldr r1, =.Ls_aht;    bl _scan_emit_sensor
    ldrb    r0, [r4, #1]; ldr r1, =.Ls_bme;    bl _scan_emit_sensor
    ldrb    r0, [r4, #2]; ldr r1, =.Ls_bmp;    bl _scan_emit_sensor
    ldrb    r0, [r4, #3]; ldr r1, =.Ls_shtc3;  bl _scan_emit_sensor
    ldrb    r0, [r4, #4]; ldr r1, =.Ls_sht4x;  bl _scan_emit_sensor
    ldrb    r0, [r4, #5]; ldr r1, =.Ls_ina219; bl _scan_emit_sensor
    ldrb    r0, [r4, #6]; ldr r1, =.Ls_ina226; bl _scan_emit_sensor
    ldrb    r0, [r4, #7]; ldr r1, =.Ls_sht3x;  bl _scan_emit_sensor

    /* Optional DS3231 RTC */
    ldrb    r0, [r4, #8]
    cbz     r0, 1f
    cbz     r7, 2f
    push    {r0}; ldr r0, =.Ls_comma_sp; bl _sf_puts; pop {r0}
2:  push    {r0}; ldr r0, =.Ls_rtc; bl _sf_puts; pop {r0}
    bl      _sf_put_hex2
    adds    r7, r7, #1
1:
    /* Scan full 0x08..0x77 for any unknown devices */
    movs    r4, #0x08
    movs    r5, #0                  /* unknown_cnt */
    movs    r11, #0                 /* stuck */
.Lsbs_lp:
    mov     r0, r4
    bl      hal_twim_probe
    cmp     r0, #2
    beq     .Lsbs_stuck
    cmp     r0, #0
    bne     .Lsbs_nxt
    mov     r0, r4
    bl      _is_addr_taken
    cmp     r0, #0
    bne     .Lsbs_nxt
    cbnz    r5, 3f
    cbz     r7, 4f
    ldr     r0, =.Ls_comma_sp; bl _sf_puts
4:  ldr     r0, =.Ls_unk; bl _sf_puts
    b       5f
3:  movs    r0, #' '; bl _sf_putc
5:  mov     r0, r4; bl _sf_put_hex2
    adds    r5, r5, #1
    adds    r7, r7, #1
.Lsbs_nxt:
    adds    r4, r4, #1
    cmp     r4, #0x78
    blo     .Lsbs_lp
    b       .Lsbs_fin
.Lsbs_stuck:
    movs    r11, #1
.Lsbs_fin:
    cbnz    r7, 6f
    ldr     r0, =.Ls_none; bl _sf_puts
6:  cmp     r11, #0
    beq     7f
    ldr     r0, =.Ls_stuck; bl _sf_puts
7:  mov     r0, r9
    pop     {r4-r11, pc}

/* u32 hal_sensors_format_scan(u8 *out=r0, u32 cap=r1) -> len */
    .section .text.hal_sensors_format_scan, "ax", %progbits
    .balign 4
    .global hal_sensors_format_scan
    .type hal_sensors_format_scan, %function
    .thumb_func
hal_sensors_format_scan:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    bl      _i2c_has_bus
    cmp     r0, #0
    beq     1f
    /* Re-probe live so hot-plugged sensors are seen immediately */
    movs    r0, #0
    bl      hal_sensors_init
    mov     r0, r4
    mov     r1, r5
    bl      _sensors_build_scan_str
    pop     {r4-r5, pc}
1:  movs    r0, #0
    pop     {r4-r5, pc}
    .size hal_sensors_format_scan, . - hal_sensors_format_scan

/* ============================================================================
 * u32 hal_sensors_poll_lpp(u8 *lpp_buf=r0, u32 cap=r1, u32 pos=r2) -> new_pos
 * Appends CayenneLPP records for all detected I2C sensors starting at ch2.
 * ============================================================================ */
    .section .text.hal_sensors_poll_lpp, "ax", %progbits
    .balign 4
    .global hal_sensors_poll_lpp
    .type hal_sensors_poll_lpp, %function
    .thumb_func
hal_sensors_poll_lpp:
    push    {r4-r9, lr}
    sub     sp, sp, #28             /* [sp+0..3] stack arg5, [sp+8..23] reading scratch */
    mov     r4, r0                  /* lpp_buf */
    mov     r5, r1                  /* cap */
    mov     r6, r2                  /* pos */
    movs    r7, #2                  /* channel = 2 */

    ldr     r0, =g_s_inited
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Lpl_done

    /* 1. AHTX0 */
    ldr     r0, =g_s_aht_addr; ldrb r0, [r0]; cbz r0, .Lpl_bme
    add     r0, sp, #8
    bl      _read_ahtx0
    cbz     r0, 1f
    ldr     r0, [sp, #(8 + SHT_OFF_TEMP_X100)]
    movs    r1, #10; sdiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_temp
    cbnz    r0, 2f; b 1f
2:  mov     r6, r0
    ldr     r0, [sp, #(8 + SHT_OFF_HUM_X100)]
    adds    r0, r0, #25; movs r1, #50; udiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_hum
    cmp     r0, #0; it ne; movne r6, r0
1:  adds    r7, r7, #1

.Lpl_bme:
    /* 2. BME280 */
    ldr     r0, =g_s_bme_addr; ldrb r0, [r0]; cbz r0, .Lpl_bmp
    ldr     r1, =g_s_bme_calib; movs r2, #1; add r3, sp, #8
    bl      _read_bmx280
    cbz     r0, 1f
    ldr     r0, [sp, #(8 + BME_OFF_TEMP_X100)]
    movs    r1, #10; sdiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_temp
    cmp     r0, #0; it ne; movne r6, r0
    ldr     r0, [sp, #(8 + BME_OFF_PRESS_PA)]
    movs    r1, #10; udiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_baro
    cmp     r0, #0; it ne; movne r6, r0
    ldr     r0, [sp, #(8 + BME_OFF_HUM_X100)]
    adds    r0, r0, #25; movs r1, #50; udiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_hum
    cmp     r0, #0; it ne; movne r6, r0
1:  adds    r7, r7, #1

.Lpl_bmp:
    /* 3. BMP280 */
    ldr     r0, =g_s_bmp_addr; ldrb r0, [r0]; cbz r0, .Lpl_shtc3
    ldr     r1, =g_s_bmp_calib; movs r2, #0; add r3, sp, #8
    bl      _read_bmx280
    cbz     r0, 1f
    ldr     r0, [sp, #(8 + BME_OFF_TEMP_X100)]
    movs    r1, #10; sdiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_temp
    cmp     r0, #0; it ne; movne r6, r0
    ldr     r0, [sp, #(8 + BME_OFF_PRESS_PA)]
    movs    r1, #10; udiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_baro
    cmp     r0, #0; it ne; movne r6, r0
1:  adds    r7, r7, #1

.Lpl_shtc3:
    /* 4. SHTC3 */
    ldr     r0, =g_s_shtc3_addr; ldrb r0, [r0]; cbz r0, .Lpl_sht4x
    add     r0, sp, #8
    bl      _read_shtc3
    cbz     r0, 1f
    ldr     r0, [sp, #(8 + SHT_OFF_TEMP_X100)]
    movs    r1, #10; sdiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_temp
    cmp     r0, #0; it ne; movne r6, r0
    ldr     r0, [sp, #(8 + SHT_OFF_HUM_X100)]
    adds    r0, r0, #25; movs r1, #50; udiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_hum
    cmp     r0, #0; it ne; movne r6, r0
1:  adds    r7, r7, #1

.Lpl_sht4x:
    /* 5. SHT4X */
    ldr     r0, =g_s_sht4x_addr; ldrb r0, [r0]; cbz r0, .Lpl_ina219
    add     r0, sp, #8
    bl      _read_sht4x
    cbz     r0, 1f
    ldr     r0, [sp, #(8 + SHT_OFF_TEMP_X100)]
    movs    r1, #10; sdiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_temp
    cmp     r0, #0; it ne; movne r6, r0
    ldr     r0, [sp, #(8 + SHT_OFF_HUM_X100)]
    adds    r0, r0, #25; movs r1, #50; udiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_hum
    cmp     r0, #0; it ne; movne r6, r0
1:  adds    r7, r7, #1

.Lpl_ina219:
    /* 6. INA219 */
    ldr     r0, =g_s_ina219_addr; ldrb r0, [r0]; cbz r0, .Lpl_ina226
    add     r0, sp, #8
    bl      _read_ina219
    cbz     r0, 1f
    ldr     r0, [sp, #(8 + INA_OFF_BUS_MV)]; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_volt
    cmp     r0, #0; it ne; movne r6, r0
    ldr     r0, [sp, #(8 + INA_OFF_CUR_UA)]
    movw    r1, #1000; sdiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_curr
    cmp     r0, #0; it ne; movne r6, r0
    ldr     r0, [sp, #(8 + INA_OFF_POW_MW)]
    movw    r1, #1000; sdiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_power
    cmp     r0, #0; it ne; movne r6, r0
1:  adds    r7, r7, #1

.Lpl_ina226:
    /* 7. INA226 */
    ldr     r0, =g_s_ina226_addr; ldrb r0, [r0]; cbz r0, .Lpl_sht3x
    add     r0, sp, #8
    bl      _read_ina226
    cbz     r0, 1f
    ldr     r0, [sp, #(8 + INA_OFF_BUS_MV)]; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_volt
    cmp     r0, #0; it ne; movne r6, r0
    ldr     r0, [sp, #(8 + INA_OFF_CUR_UA)]
    movw    r1, #1000; sdiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_curr
    cmp     r0, #0; it ne; movne r6, r0
    ldr     r0, [sp, #(8 + INA_OFF_POW_MW)]
    movw    r1, #1000; sdiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_power
    cmp     r0, #0; it ne; movne r6, r0
1:  adds    r7, r7, #1

.Lpl_sht3x:
    /* 8. SHT3X */
    ldr     r0, =g_s_sht3x_addr; ldrb r0, [r0]; cbz r0, .Lpl_done
    add     r0, sp, #8
    bl      _read_sht3x
    cbz     r0, .Lpl_done
    ldr     r0, [sp, #(8 + SHT_OFF_TEMP_X100)]
    movs    r1, #10; sdiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_temp
    cmp     r0, #0; it ne; movne r6, r0
    ldr     r0, [sp, #(8 + SHT_OFF_HUM_X100)]
    adds    r0, r0, #25; movs r1, #50; udiv r0, r0, r1; str r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      mc_lpp_add_hum
    cmp     r0, #0; it ne; movne r6, r0

.Lpl_done:
    mov     r0, r6
    add     sp, sp, #28
    pop     {r4-r9, pc}
    .size hal_sensors_poll_lpp, . - hal_sensors_poll_lpp

/* ============================================================================
 * u32 hal_sensors_format_readings(NodeState *node=r0, u8 *out=r1, u32 cap=r2) -> len
 * Live-reads battery, MCU die temp, and all detected I2C sensors into text.
 * ============================================================================ */
    .section .text.hal_sensors_format_readings, "ax", %progbits
    .balign 4
    .global hal_sensors_format_readings
    .type hal_sensors_format_readings, %function
    .thumb_func
hal_sensors_format_readings:
    push    {r4-r11, lr}
    sub     sp, sp, #20             /* sp+0..15 reading scratch */
    mov     r4, r0                  /* node */
    mov     r8, r1                  /* out */
    movs    r9, #0                  /* pos */
    mov     r10, r2                 /* cap */
    movs    r7, #2                  /* ch */

    /* ch1: battery mV + internal MCU temp */
    ldr     r0, =.Ls_ch1_batt; bl _sf_puts
    bl      hal_read_batt_mv
    cmp     r4, #0; it ne; strhne r0, [r4, #NODE_OFF_BATT_MV]
    bl      _sf_put_u32
    ldr     r0, =.Ls_mv; bl _sf_puts

    bl      hal_read_temp_dC
    ldr     r1, =MC_TEMP_INVALID
    cmp     r0, r1
    beq     1f
    cmp     r4, #0; beq 2f
    strh    r0, [r4, #NODE_OFF_TEMP_DC]
    movs    r1, #1; strb r1, [r4, #NODE_OFF_TEMP_VALID]
2:  push    {r0}
    ldr     r0, =.Ls_mcu; bl _sf_puts
    pop     {r0}
    bl      _sf_put_tenths
    movs    r0, #'C'; bl _sf_putc
1:
    ldr     r0, =g_s_inited; ldr r0, [r0]; cmp r0, #0; beq .Lfr_done

    /* AHTX0 */
    ldr     r0, =g_s_aht_addr; ldrb r5, [r0]; cbz r5, .Lfr_bme
    mov     r0, sp; bl _read_ahtx0; cbz r0, 3f
    ldr     r0, =.Ls_sep_ch; bl _sf_puts; mov r0, r7; bl _sf_put_u32
    movs    r0, #' '; bl _sf_putc; ldr r0, =.Ls_aht; bl _sf_puts
    ldr     r0, =.Ls_col; bl _sf_puts
    ldr     r0, [sp, #SHT_OFF_TEMP_X100]; movs r1, #10; sdiv r0, r0, r1; bl _sf_put_tenths
    ldr     r0, =.Ls_c_sp; bl _sf_puts
    ldr     r0, [sp, #SHT_OFF_HUM_X100]; movs r1, #10; udiv r0, r0, r1; bl _sf_put_tenths
    movs    r0, #'%'; bl _sf_putc
3:  adds    r7, r7, #1

.Lfr_bme:
    ldr     r0, =g_s_bme_addr; ldrb r5, [r0]; cbz r5, .Lfr_bmp
    mov     r0, r5; ldr r1, =g_s_bme_calib; movs r2, #1; mov r3, sp
    bl      _read_bmx280; cbz r0, 3f
    ldr     r0, =.Ls_sep_ch; bl _sf_puts; mov r0, r7; bl _sf_put_u32
    movs    r0, #' '; bl _sf_putc; ldr r0, =.Ls_bme; bl _sf_puts
    ldr     r0, =.Ls_col; bl _sf_puts
    ldr     r0, [sp, #BME_OFF_TEMP_X100]; movs r1, #10; sdiv r0, r0, r1; bl _sf_put_tenths
    ldr     r0, =.Ls_c_sp; bl _sf_puts
    ldr     r0, [sp, #BME_OFF_PRESS_PA]; movs r1, #10; udiv r0, r0, r1; bl _sf_put_tenths
    ldr     r0, =.Ls_hpa_sp; bl _sf_puts
    ldr     r0, [sp, #BME_OFF_HUM_X100]; movs r1, #10; udiv r0, r0, r1; bl _sf_put_tenths
    movs    r0, #'%'; bl _sf_putc
3:  adds    r7, r7, #1

.Lfr_bmp:
    ldr     r0, =g_s_bmp_addr; ldrb r5, [r0]; cbz r5, .Lfr_shtc3
    mov     r0, r5; ldr r1, =g_s_bmp_calib; movs r2, #0; mov r3, sp
    bl      _read_bmx280; cbz r0, 3f
    ldr     r0, =.Ls_sep_ch; bl _sf_puts; mov r0, r7; bl _sf_put_u32
    movs    r0, #' '; bl _sf_putc; ldr r0, =.Ls_bmp; bl _sf_puts
    ldr     r0, =.Ls_col; bl _sf_puts
    ldr     r0, [sp, #BME_OFF_TEMP_X100]; movs r1, #10; sdiv r0, r0, r1; bl _sf_put_tenths
    ldr     r0, =.Ls_c_sp; bl _sf_puts
    ldr     r0, [sp, #BME_OFF_PRESS_PA]; movs r1, #10; udiv r0, r0, r1; bl _sf_put_tenths
    ldr     r0, =.Ls_hpa; bl _sf_puts
3:  adds    r7, r7, #1

.Lfr_shtc3:
    ldr     r0, =g_s_shtc3_addr; ldrb r5, [r0]; cbz r5, .Lfr_sht4x
    mov     r0, sp; bl _read_shtc3; cbz r0, 3f
    ldr     r0, =.Ls_sep_ch; bl _sf_puts; mov r0, r7; bl _sf_put_u32
    movs    r0, #' '; bl _sf_putc; ldr r0, =.Ls_shtc3; bl _sf_puts
    ldr     r0, =.Ls_col; bl _sf_puts
    ldr     r0, [sp, #SHT_OFF_TEMP_X100]; movs r1, #10; sdiv r0, r0, r1; bl _sf_put_tenths
    ldr     r0, =.Ls_c_sp; bl _sf_puts
    ldr     r0, [sp, #SHT_OFF_HUM_X100]; movs r1, #10; udiv r0, r0, r1; bl _sf_put_tenths
    movs    r0, #'%'; bl _sf_putc
3:  adds    r7, r7, #1

.Lfr_sht4x:
    ldr     r0, =g_s_sht4x_addr; ldrb r5, [r0]; cbz r5, .Lfr_ina219
    mov     r0, sp; bl _read_sht4x; cbz r0, 3f
    ldr     r0, =.Ls_sep_ch; bl _sf_puts; mov r0, r7; bl _sf_put_u32
    movs    r0, #' '; bl _sf_putc; ldr r0, =.Ls_sht4x; bl _sf_puts
    ldr     r0, =.Ls_col; bl _sf_puts
    ldr     r0, [sp, #SHT_OFF_TEMP_X100]; movs r1, #10; sdiv r0, r0, r1; bl _sf_put_tenths
    ldr     r0, =.Ls_c_sp; bl _sf_puts
    ldr     r0, [sp, #SHT_OFF_HUM_X100]; movs r1, #10; udiv r0, r0, r1; bl _sf_put_tenths
    movs    r0, #'%'; bl _sf_putc
3:  adds    r7, r7, #1

.Lfr_ina219:
    ldr     r0, =g_s_ina219_addr; ldrb r5, [r0]; cbz r5, .Lfr_ina226
    mov     r0, sp; bl _read_ina219; cbz r0, 3f
    ldr     r0, =.Ls_sep_ch; bl _sf_puts; mov r0, r7; bl _sf_put_u32
    movs    r0, #' '; bl _sf_putc; ldr r0, =.Ls_ina219; bl _sf_puts
    ldr     r0, =.Ls_col; bl _sf_puts
    ldr     r0, [sp, #INA_OFF_BUS_MV]; movs r1, #10; sdiv r0, r0, r1; bl _sf_put_hund
    ldr     r0, =.Ls_v_sp; bl _sf_puts
    ldr     r0, [sp, #INA_OFF_CUR_UA]; movs r1, #100; sdiv r0, r0, r1; bl _sf_put_tenths
    ldr     r0, =.Ls_ma_sp; bl _sf_puts
    ldr     r0, [sp, #INA_OFF_POW_MW]
    cmp     r0, #0; it lt; rsblt r0, r0, #0
    bl      _sf_put_u32
    ldr     r0, =.Ls_mw; bl _sf_puts
3:  adds    r7, r7, #1

.Lfr_ina226:
    ldr     r0, =g_s_ina226_addr; ldrb r5, [r0]; cbz r5, .Lfr_sht3x
    mov     r0, sp; bl _read_ina226; cbz r0, 3f
    ldr     r0, =.Ls_sep_ch; bl _sf_puts; mov r0, r7; bl _sf_put_u32
    movs    r0, #' '; bl _sf_putc; ldr r0, =.Ls_ina226; bl _sf_puts
    ldr     r0, =.Ls_col; bl _sf_puts
    ldr     r0, [sp, #INA_OFF_BUS_MV]; movs r1, #10; sdiv r0, r0, r1; bl _sf_put_hund
    ldr     r0, =.Ls_v_sp; bl _sf_puts
    ldr     r0, [sp, #INA_OFF_CUR_UA]; movs r1, #100; sdiv r0, r0, r1; bl _sf_put_tenths
    ldr     r0, =.Ls_ma_sp; bl _sf_puts
    ldr     r0, [sp, #INA_OFF_POW_MW]
    cmp     r0, #0; it lt; rsblt r0, r0, #0
    bl      _sf_put_u32
    ldr     r0, =.Ls_mw; bl _sf_puts
3:  adds    r7, r7, #1

.Lfr_sht3x:
    ldr     r0, =g_s_sht3x_addr; ldrb r5, [r0]; cbz r5, .Lfr_done
    mov     r0, sp; bl _read_sht3x; cbz r0, .Lfr_done
    ldr     r0, =.Ls_sep_ch; bl _sf_puts; mov r0, r7; bl _sf_put_u32
    movs    r0, #' '; bl _sf_putc; ldr r0, =.Ls_sht3x; bl _sf_puts
    ldr     r0, =.Ls_col; bl _sf_puts
    ldr     r0, [sp, #SHT_OFF_TEMP_X100]; movs r1, #10; sdiv r0, r0, r1; bl _sf_put_tenths
    ldr     r0, =.Ls_c_sp; bl _sf_puts
    ldr     r0, [sp, #SHT_OFF_HUM_X100]; movs r1, #10; udiv r0, r0, r1; bl _sf_put_tenths
    movs    r0, #'%'; bl _sf_putc

.Lfr_done:
    mov     r0, r9
    add     sp, sp, #20
    pop     {r4-r11, pc}
    .size hal_sensors_format_readings, . - hal_sensors_format_readings

    .section .rodata.i2c_sensors, "a", %progbits
.Ls_aht:        .asciz "AHTX0"
.Ls_bme:        .asciz "BME280"
.Ls_bmp:        .asciz "BMP280"
.Ls_shtc3:      .asciz "SHTC3"
.Ls_sht4x:      .asciz "SHT4X"
.Ls_ina219:     .asciz "INA219"
.Ls_ina226:     .asciz "INA226"
.Ls_sht3x:      .asciz "SHT3X"
.Ls_rtc:        .asciz "DS3231 "
.Ls_ch:         .asciz "ch"
.Ls_comma_sp:   .asciz ", "
.Ls_unk:        .asciz "not known: "
.Ls_none:       .asciz "nothing answers on the I2C"
.Ls_stuck:      .asciz "; the bus is stuck"
.Ls_ch1_batt:   .asciz "ch1 batt="
.Ls_mv:         .asciz "mV"
.Ls_mcu:        .asciz " mcu="
.Ls_sep_ch:     .asciz " | ch"
.Ls_col:        .asciz ": "
.Ls_c_sp:       .asciz "C "
.Ls_hpa:        .asciz "hPa"
.Ls_hpa_sp:     .asciz "hPa "
.Ls_v_sp:       .asciz "V "
.Ls_ma_sp:      .asciz "mA "
.Ls_mw:         .asciz "mW"
