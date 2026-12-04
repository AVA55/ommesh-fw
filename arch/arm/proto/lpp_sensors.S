/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — CayenneLPP & I2C Sensor Decoders
 * Split from arch/arm/proto/sensors_gps_ui.S for modular navigation.
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .fpu fpv4-sp-d16
    .thumb

    .include "meshcore_consts.inc"
#include "ui_consts.inc"

/* Struct offsets: InaReading (12B) */
.equ INA_OFF_BUS_MV,            0       /* i32 */
.equ INA_OFF_CUR_UA,            4       /* i32 */
.equ INA_OFF_POW_MW,            8       /* i32 */

/* Struct offsets: BmeReading (16B) */
.equ BME_OFF_TEMP_X100,         0       /* i32 */
.equ BME_OFF_PRESS_PA,          4       /* u32 */
.equ BME_OFF_HUM_X100,          8       /* u32 */
.equ BME_OFF_T_FINE,            12      /* i32 */

/* Struct offsets: ShtReading (8B) */
.equ SHT_OFF_TEMP_X100,         0       /* i32 */
.equ SHT_OFF_HUM_X100,          4       /* u32 */

/* Struct offsets: SensorDesc (24B) */
.equ SDESC_OFF_I2C_ADDR,        0       /* u8 */
.equ SDESC_OFF_REG_ADDR,        1       /* u8 */
.equ SDESC_OFF_WIDTH,           2       /* u8 (1..4) */
.equ SDESC_OFF_FLAGS,           3       /* u8: bit0=signed, bit1=LE, bit2=PEC */
.equ SDESC_OFF_SCALE_NUM,       4       /* i32 */
.equ SDESC_OFF_SCALE_DEN,       8       /* i32 */
.equ SDESC_OFF_OFFSET,          12      /* i32 */
.equ SDESC_OFF_LPP_KIND,        16      /* u8 */
.equ SDESC_OFF_CHANNEL,         17      /* u8 */


    .text

/* ============================================================================
 * Shared math & calendar helpers
 * ============================================================================ */

/* Local helper: signed 64-bit multiply: (r0=a_lo, r1=a_hi) * (r2=b_lo, r3=b_hi) -> (r0=lo, r1=hi) */
    .type _s64_mul, %function
    .thumb_func
_s64_mul:
    push    {r4-r5, lr}
    umull   r4, r5, r0, r2          /* a_lo * b_lo -> (r4=lo, r5=hi) */
    mla     r5, r0, r3, r5          /* hi += a_lo * b_hi */
    mla     r5, r1, r2, r5          /* hi += a_hi * b_lo */
    mov     r0, r4
    mov     r1, r5
    pop     {r4-r5, pc}

/* Local helper: unsigned 64-bit / unsigned 64-bit restoring division:
 * (r0=n_lo, r1=n_hi) / (r2=d_lo, r3=d_hi) -> (r0=q_lo, r1=q_hi). If d==0, returns 0. */
    .type _u64_div, %function
    .thumb_func
    .global _u64_div
_u64_div:
    push    {r4-r9, lr}
    orrs    r4, r2, r3
    beq     .Lu64d_zero
    movs    r4, #0                  /* rem_lo */
    movs    r5, #0                  /* rem_hi */
    movs    r6, #0                  /* q_lo */
    movs    r7, #0                  /* q_hi */
    movs    r8, #64
.Lu64d_loop:
    /* Shift (rem, n) left by 1 bit */
    lsls    r5, r5, #1
    orr     r5, r5, r4, lsr #31
    lsls    r4, r4, #1
    orr     r4, r4, r1, lsr #31
    lsls    r1, r1, #1
    orr     r1, r1, r0, lsr #31
    lsls    r0, r0, #1
    /* Shift q left by 1 bit */
    lsls    r7, r7, #1
    orr     r7, r7, r6, lsr #31
    lsls    r6, r6, #1
    /* Compare rem >= d */
    cmp     r5, r3
    blo     .Lu64d_next
    bhi     .Lu64d_sub
    cmp     r4, r2
    blo     .Lu64d_next
.Lu64d_sub:
    subs    r4, r4, r2
    sbc     r5, r5, r3
    orr     r6, r6, #1
.Lu64d_next:
    subs    r8, r8, #1
    bne     .Lu64d_loop
    mov     r0, r6
    mov     r1, r7
    pop     {r4-r9, pc}
.Lu64d_zero:
    movs    r0, #0
    movs    r1, #0
    pop     {r4-r9, pc}

/* Local helper: signed 64-bit / signed 64-bit division:
 * (r0=n_lo, r1=n_hi) / (r2=d_lo, r3=d_hi) -> (r0=q_lo, r1=q_hi) */
    .type _s64_div, %function
    .thumb_func
_s64_div:
    push    {r4, lr}
    eor     r4, r1, r3              /* sign bit of quotient in bit 31 */
    cmp     r1, #0
    bge     1f
    rsbs    r0, r0, #0
    movs    r12, #0
    sbc     r1, r12, r1
1:
    cmp     r3, #0
    bge     2f
    rsbs    r2, r2, #0
    movs    r12, #0
    sbc     r3, r12, r3
2:
    bl      _u64_div
    cmp     r4, #0
    bge     3f
    rsbs    r0, r0, #0
    movs    r12, #0
    sbc     r1, r12, r1
3:
    pop     {r4, pc}

/* Local helper: 2000..2099 calendar -> UTC Unix epoch (validates month/day/leap/time!)
 * Args: r0=yy(0..99), r1=month(1..12), r2=day(1..31), r3=hour(0..23),
 *       [sp+0]=min(0..59), [sp+4]=sec(0..59)
 * Returns: r0 = epoch (>= EPOCH_2000) on valid date/time, or 0 on invalid!
 */
    .type _sgu_ymd_to_epoch, %function
    .thumb_func
    .global _sgu_ymd_to_epoch
_sgu_ymd_to_epoch:
    push    {r4-r8, lr}             /* 24 bytes */
    ldr     r4, [sp, #24]           /* min */
    ldr     r5, [sp, #28]           /* sec */
    cmp     r0, #99;  bhi .Lymd_err
    cmp     r1, #1;   blo .Lymd_err
    cmp     r1, #12;  bhi .Lymd_err
    cmp     r2, #1;   blo .Lymd_err
    cmp     r3, #23;  bhi .Lymd_err
    cmp     r4, #59;  bhi .Lymd_err
    cmp     r5, #59;  bhi .Lymd_err

    /* leap = (yy % 4 == 0) ? 1 : 0  (2000..2099: 2000 is leap, 2100 excluded) */
    movs    r6, #0
    tst     r0, #3
    it      eq
    moveq   r6, #1                  /* r6 = leap */

    ldr     r7, =.Lmonth_starts
    subs    r8, r1, #1
    ldrh    r12, [r7, r8, lsl #1]   /* month_start = MONTH_STARTS[m-1] */
    ldrh    r7, [r7, r1, lsl #1]    /* MONTH_STARTS[m] */
    subs    r7, r7, r12             /* month_len */
    cmp     r1, #2
    it      eq
    addeq   r7, r7, r6              /* Feb leap day */
    cmp     r2, r7
    bhi     .Lymd_err

    /* days = yy*365 + (yy+3)/4 + month_start + (leap && m>2 ? 1 : 0) + (day - 1) */
    movw    r7, #365
    mul     r7, r0, r7
    adds    r8, r0, #3
    lsrs    r8, r8, #2
    adds    r7, r7, r8
    add     r7, r7, r12
    cmp     r1, #2
    it      hi
    addhi   r7, r7, r6
    adds    r7, r7, r2
    subs    r7, r7, #1              /* r7 = days since 2000-01-01 */

    ldr     r8, =86400
    mul     r7, r7, r8
    ldr     r8, =EPOCH_2000
    adds    r7, r7, r8
    movw    r8, #3600
    mla     r7, r3, r8, r7
    movs    r8, #60
    mla     r7, r4, r8, r7
    adds    r0, r7, r5
    pop     {r4-r8, pc}
.Lymd_err:
    movs    r0, #0
    pop     {r4-r8, pc}
    .ltorg


/* ============================================================================
 * 1. CayenneLPP Encoders (crates/meshcore/src/lpp.rs)
 *    All take: (u8 *buf, u32 cap, u32 pos, u8 ch, ...val) -> u32 new_pos (0=overflow)
 * ============================================================================ */

/* Local helper: write 4-byte LPP record [ch, kind, hi16, lo16]
 * r0=buf, r1=cap, r2=pos, r3=ch, r12=kind, [sp+0]=val16 -> r0=pos+4 or 0 */
    .type _lpp_put2, %function
    .thumb_func
_lpp_put2:
    adds    r2, r2, #4
    cmp     r2, r1
    bhi     1f
    subs    r2, r2, #4
    add     r0, r0, r2
    strb    r3, [r0, #0]
    strb    r12, [r0, #1]
    ldr     r1, [sp, #0]
    lsrs    r3, r1, #8
    strb    r3, [r0, #2]
    strb    r1, [r0, #3]
    adds    r0, r2, #4
    bx      lr
1:
    movs    r0, #0
    bx      lr

/* u32 mc_lpp_add_temp(u8 *buf, u32 cap, u32 pos, u8 ch, i32 temp_x10)
 * 0.1 degC signed BE16 (LPP_TEMPERATURE = 0x67). */
    .global mc_lpp_add_temp
    .type mc_lpp_add_temp, %function
    .thumb_func
mc_lpp_add_temp:
    movs    r12, #LPP_TEMPERATURE
    b       _lpp_put2
    .size mc_lpp_add_temp, . - mc_lpp_add_temp

/* u32 mc_lpp_add_hum(u8 *buf, u32 cap, u32 pos, u8 ch, u32 hum_x2)
 * 0.5 %RH unsigned u8 (LPP_HUMIDITY = 0x68). Clamped to 0..200. */
    .global mc_lpp_add_hum
    .type mc_lpp_add_hum, %function
    .thumb_func
mc_lpp_add_hum:
    adds    r2, r2, #3
    cmp     r2, r1
    bhi     1f
    subs    r2, r2, #3
    add     r0, r0, r2
    strb    r3, [r0, #0]
    movs    r1, #LPP_HUMIDITY
    strb    r1, [r0, #1]
    ldr     r1, [sp, #0]
    cmp     r1, #200
    it      hi
    movhi   r1, #200
    strb    r1, [r0, #2]
    adds    r0, r2, #3
    bx      lr
1:
    movs    r0, #0
    bx      lr
    .size mc_lpp_add_hum, . - mc_lpp_add_hum

/* u32 mc_lpp_add_baro(u8 *buf, u32 cap, u32 pos, u8 ch, u32 hpa_x10)
 * 0.1 hPa unsigned BE16 (LPP_BAROMETER = 0x73). */
    .global mc_lpp_add_baro
    .type mc_lpp_add_baro, %function
    .thumb_func
mc_lpp_add_baro:
    movs    r12, #LPP_BAROMETER
    b       _lpp_put2
    .size mc_lpp_add_baro, . - mc_lpp_add_baro

/* u32 mc_lpp_add_volt(u8 *buf, u32 cap, u32 pos, u8 ch, i32 mv)
 * 0.01 V signed BE16 (LPP_VOLTAGE = 0x74), truncated toward zero: mv / 10. */
    .global mc_lpp_add_volt
    .type mc_lpp_add_volt, %function
    .thumb_func
mc_lpp_add_volt:
    push    {r4, lr}
    adds    r4, r2, #4
    cmp     r4, r1
    bhi     1f
    add     r0, r0, r2
    strb    r3, [r0, #0]
    movs    r1, #LPP_VOLTAGE
    strb    r1, [r0, #1]
    ldr     r1, [sp, #8]            /* mv */
    movs    r3, #10
    sdiv    r1, r1, r3              /* centivolts, cut toward zero */
    lsrs    r3, r1, #8
    strb    r3, [r0, #2]
    strb    r1, [r0, #3]
    mov     r0, r4
    pop     {r4, pc}
1:
    movs    r0, #0
    pop     {r4, pc}
    .size mc_lpp_add_volt, . - mc_lpp_add_volt

/* u32 mc_lpp_add_curr(u8 *buf, u32 cap, u32 pos, u8 ch, i32 ma)
 * 0.001 A (= 1 mA) signed BE16 (LPP_CURRENT = 0x75). */
    .global mc_lpp_add_curr
    .type mc_lpp_add_curr, %function
    .thumb_func
mc_lpp_add_curr:
    movs    r12, #LPP_CURRENT
    b       _lpp_put2
    .size mc_lpp_add_curr, . - mc_lpp_add_curr

/* u32 mc_lpp_add_power(u8 *buf, u32 cap, u32 pos, u8 ch, i32 watts)
 * 1 W unsigned BE16 (LPP_POWER = 0x80), keeping magnitude if negative (per lpp.rs). */
    .global mc_lpp_add_power
    .type mc_lpp_add_power, %function
    .thumb_func
mc_lpp_add_power:
    push    {r4, lr}
    adds    r4, r2, #4
    cmp     r4, r1
    bhi     1f
    add     r0, r0, r2
    strb    r3, [r0, #0]
    movs    r1, #LPP_POWER
    strb    r1, [r0, #1]
    ldr     r1, [sp, #8]
    cmp     r1, #0
    it      lt
    rsblt   r1, r1, #0              /* magnitude of negative power */
    lsrs    r3, r1, #8
    strb    r3, [r0, #2]
    strb    r1, [r0, #3]
    mov     r0, r4
    pop     {r4, pc}
1:
    movs    r0, #0
    pop     {r4, pc}
    .size mc_lpp_add_power, . - mc_lpp_add_power

/* u32 mc_lpp_add_gps(u8 *buf, u32 cap, u32 pos, u8 ch, i32 lat_udeg, i32 lon_udeg, i32 alt_mm)
 * Args: r0=buf, r1=cap, r2=pos, r3=ch, [sp+0]=lat_udeg, [sp+4]=lon_udeg, [sp+8]=alt_mm
 * 9 bytes BE signed 24-bit: lat/100 (0.0001 deg), lon/100 (0.0001 deg), alt_mm/10 (0.01 m).
 * Total record = 11 bytes. Returns pos+11 or 0 on overflow. */
    .global mc_lpp_add_gps
    .type mc_lpp_add_gps, %function
    .thumb_func
mc_lpp_add_gps:
    push    {r4-r5, lr}             /* 12 bytes */
    adds    r4, r2, #11
    cmp     r4, r1
    bhi     1f
    add     r0, r0, r2
    strb    r3, [r0, #0]
    movs    r1, #LPP_GPS
    strb    r1, [r0, #1]

    /* lat_udeg / 100 -> 3B BE */
    ldr     r1, [sp, #12]
    movs    r5, #100
    sdiv    r1, r1, r5
    lsrs    r3, r1, #16; strb r3, [r0, #2]
    lsrs    r3, r1, #8;  strb r3, [r0, #3]
    strb    r1, [r0, #4]

    /* lon_udeg / 100 -> 3B BE */
    ldr     r1, [sp, #16]
    sdiv    r1, r1, r5
    lsrs    r3, r1, #16; strb r3, [r0, #5]
    lsrs    r3, r1, #8;  strb r3, [r0, #6]
    strb    r1, [r0, #7]

    /* alt_mm / 10 -> 3B BE (0.01 m = cm) */
    ldr     r1, [sp, #20]
    movs    r5, #10
    sdiv    r1, r1, r5
    lsrs    r3, r1, #16; strb r3, [r0, #8]
    lsrs    r3, r1, #8;  strb r3, [r0, #9]
    strb    r1, [r0, #10]

    mov     r0, r4
    pop     {r4-r5, pc}
1:
    movs    r0, #0
    pop     {r4-r5, pc}
    .size mc_lpp_add_gps, . - mc_lpp_add_gps


/* ============================================================================
 * 2. I2C Sensor Decoders (INA219, INA226, BME280, SHT3x/4x, DS3231, Descriptor)
 * ============================================================================ */

/* u32 mc_sensor_decode_ina219(const u8 *regs6, u16 config_word, InaReading *out)
 * regs6 = [bus_hi, bus_lo, cur_hi, cur_lo, pow_hi, pow_lo] (read current first #dev.17).
 * Rejects 128-avg 0x39FF config (#dev.17); accepts 12-bit 0x3998..0x399F. */
    .global mc_sensor_decode_ina219
    .type mc_sensor_decode_ina219, %function
    .thumb_func
mc_sensor_decode_ina219:
    cmp     r0, #0; beq 1f
    cmp     r2, #0; beq 1f
    /* Reject 0x39FF (128-sample averaging clone-breaking config, #dev.17).
     * Valid 12-bit BADC/SADC bits [6:3] == 0b0011 (0x18), e.g. 0x399F / 0x399B / 0x3998. */
    and     r3, r1, #0x0078
    cmp     r3, #0x0018
    bne     1f

    /* bus_mv = (be16(regs6+0) >> 3) * 4 */
    ldrb    r3, [r0, #0]
    ldrb    r12, [r0, #1]
    orr     r3, r12, r3, lsl #8
    lsrs    r3, r3, #3
    lsls    r3, r3, #2
    str     r3, [r2, #INA_OFF_BUS_MV]

    /* current_ua = (i16)be16(regs6+2) * 100 (0.1 mA/step = 100 uA/step) */
    ldrb    r3, [r0, #2]
    ldrb    r12, [r0, #3]
    orr     r3, r12, r3, lsl #8
    sxth    r3, r3
    movs    r12, #100
    mul     r3, r3, r12
    str     r3, [r2, #INA_OFF_CUR_UA]

    /* power_mw = (i16)be16(regs6+4) * 2 (2 mW/step) */
    ldrb    r3, [r0, #4]
    ldrb    r12, [r0, #5]
    orr     r3, r12, r3, lsl #8
    sxth    r3, r3
    lsls    r3, r3, #1
    str     r3, [r2, #INA_OFF_POW_MW]

    movs    r0, #1
    bx      lr
1:
    movs    r0, #0
    bx      lr
    .size mc_sensor_decode_ina219, . - mc_sensor_decode_ina219


/* u32 mc_sensor_decode_ina226(const u8 *regs6, u16 die_id, u16 config_word, InaReading *out)
 * FIX #43: accepts BOTH DIE_ID 0x2260 AND 0x2261!
 * FIX #34: accepts power-down 0x4520 or triggered 0x4523 (rejects continuous mode 0b111).
 * FIX #42: decodes REG_POWER as UNSIGNED u16 so power >= 20W (>= 0x8000) never wraps negative! */
    .global mc_sensor_decode_ina226
    .type mc_sensor_decode_ina226, %function
    .thumb_func
mc_sensor_decode_ina226:
    push    {r4, lr}
    cmp     r0, #0; beq .L226_err
    cmp     r3, #0; beq .L226_err
    /* Check DIE_ID == 0x2260 || 0x2261 (#43) */
    movw    r4, #0x2260
    cmp     r1, r4
    beq     1f
    movw    r4, #0x2261
    cmp     r1, r4
    bne     .L226_err
1:
    /* Check triggered or power-down mode (#34): mode bits [2:0] != 7 and config != 0 */
    cmp     r2, #0
    beq     .L226_err
    and     r4, r2, #7
    cmp     r4, #7
    beq     .L226_err

    /* bus_mv = (u16(be16(regs6+0)) * 5) >> 2  (1.25 mV/LSB) */
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    orr     r1, r2, r1, lsl #8
    add     r1, r1, r1, lsl #2      /* * 5 */
    lsrs    r1, r1, #2
    str     r1, [r3, #INA_OFF_BUS_MV]

    /* current_ua = ((i16)be16(regs6+2) * 3125) / 128  (0.8 A / 32768 = 3125/128 uA) */
    ldrb    r1, [r0, #2]
    ldrb    r2, [r0, #3]
    orr     r1, r2, r1, lsl #8
    sxth    r1, r1
    movw    r2, #3125
    mul     r1, r1, r2
    movs    r2, #128
    sdiv    r1, r1, r2
    str     r1, [r3, #INA_OFF_CUR_UA]

    /* FIX #42: power_mw = (u16(be16(regs6+4)) * 625) >> 10  (UNSIGNED u16! 20000/32768 = 625/1024 mW)
     * At 0x8000 (32768): (32768 * 625) >> 10 = 20000 mW = +20.0 W (never negative!). */
    ldrb    r1, [r0, #4]
    ldrb    r2, [r0, #5]
    orr     r1, r2, r1, lsl #8      /* unsigned u16 in r1 */
    movw    r2, #625
    mul     r1, r1, r2
    lsrs    r1, r1, #10
    str     r1, [r3, #INA_OFF_POW_MW]

    movs    r0, #1
    pop     {r4, pc}
.L226_err:
    movs    r0, #0
    pop     {r4, pc}
    .size mc_sensor_decode_ina226, . - mc_sensor_decode_ina226


/* Local helpers: unaligned LE u16 / i16 read */
    .type _le_u16, %function
    .thumb_func
_le_u16:
    ldrb    r2, [r0, r1]
    adds    r1, r1, #1
    ldrb    r3, [r0, r1]
    orr     r0, r2, r3, lsl #8
    bx      lr

    .type _le_i16, %function
    .thumb_func
_le_i16:
    ldrb    r2, [r0, r1]
    adds    r1, r1, #1
    ldrb    r3, [r0, r1]
    orr     r0, r2, r3, lsl #8
    sxth    r0, r0
    bx      lr


/* u32 mc_sensor_decode_bme280(const u8 *calib33, const u8 *data8, BmeReading *out)
 * calib33: 26 bytes (0x88..=0xA1) + 7 bytes (0xE1..=0xE7)
 * data8:   8 bytes  (0xF7..=0xFE: press[0..2], temp[3..5], hum[6..7])
 * Exact Bosch datasheet §8.2 integer compensation matching bme280.rs! */
    .global mc_sensor_decode_bme280
    .type mc_sensor_decode_bme280, %function
    .thumb_func
mc_sensor_decode_bme280:
    push    {r4-r11, lr}            /* 36 bytes */
    /* Stack layout (44 bytes -> 36+44=80, 8B aligned):
     *   [sp+0]  adc_p
     *   [sp+4]  adc_t
     *   [sp+8]  adc_h
     *   [sp+12] t_fine
     *   [sp+16] var1_lo (64-bit)
     *   [sp+20] var1_hi
     *   [sp+24] var2_lo (64-bit)
     *   [sp+28] var2_hi
     *   [sp+32] p_lo (64-bit)
     *   [sp+36] p_hi
     *   [sp+40] tmp
     */
    sub     sp, sp, #44
    cmp     r0, #0; beq .Lbme_err
    cmp     r1, #0; beq .Lbme_err
    cmp     r2, #0; beq .Lbme_err
    mov     r4, r0                  /* calib33 */
    mov     r5, r1                  /* data8 */
    mov     r6, r2                  /* out */

    /* Unpack raw 20-bit adc_p, 20-bit adc_t, 16-bit adc_h */
    ldrb    r0, [r5, #0]
    ldrb    r1, [r5, #1]
    ldrb    r2, [r5, #2]
    lsls    r0, r0, #12
    orr     r0, r0, r1, lsl #4
    orr     r0, r0, r2, lsr #4
    str     r0, [sp, #0]            /* adc_p */

    ldrb    r0, [r5, #3]
    ldrb    r1, [r5, #4]
    ldrb    r2, [r5, #5]
    lsls    r0, r0, #12
    orr     r0, r0, r1, lsl #4
    orr     r0, r0, r2, lsr #4
    str     r0, [sp, #4]            /* adc_t */

    ldrb    r0, [r5, #6]
    ldrb    r1, [r5, #7]
    orr     r0, r1, r0, lsl #8
    str     r0, [sp, #8]            /* adc_h */

    /* --- 1. Temperature (t_fine & temp_c_x100) --- */
    mov     r0, r4; movs r1, #0; bl _le_u16; mov r7, r0   /* t1 */
    mov     r0, r4; movs r1, #2; bl _le_i16; mov r8, r0   /* t2 */
    mov     r0, r4; movs r1, #4; bl _le_i16; mov r9, r0   /* t3 */
    ldr     r10, [sp, #4]           /* adc_t */

    /* var1 = (((adc_t >> 3) - (t1 << 1)) * t2) >> 11 */
    asr     r0, r10, #3
    sub     r0, r0, r7, lsl #1
    mul     r0, r0, r8
    asr     r0, r0, #11

    /* d = (adc_t >> 4) - t1; var2 = (((d * d) >> 12) * t3) >> 14 */
    asr     r1, r10, #4
    subs    r1, r1, r7
    mul     r1, r1, r1
    asr     r1, r1, #12
    mul     r1, r1, r9
    asr     r1, r1, #14

    adds    r11, r0, r1             /* r11 = t_fine */
    str     r11, [sp, #12]
    str     r11, [r6, #BME_OFF_T_FINE]

    /* temp_c_x100 = (t_fine * 5 + 128) >> 8 */
    add     r0, r11, r11, lsl #2
    adds    r0, r0, #128
    asr     r0, r0, #8
    str     r0, [r6, #BME_OFF_TEMP_X100]

    /* --- 2. Pressure (exact 64-bit Bosch Q24.8 -> Pa) --- */
    /* v = t_fine - 128000 (sign-extended i64 in r8:r9) */
    ldr     r0, =128000
    subs    r8, r11, r0             /* v_lo */
    asr     r9, r8, #31             /* v_hi */

    /* vv = v * v -> (r10:r11) */
    smull   r10, r11, r8, r8        /* v fits in i32, so v*v exact via smull! */

    /* var2 = vv * p6 */
    mov     r0, r4; movs r1, #16; bl _le_i16
    mov     r2, r0; asr r3, r0, #31
    mov     r0, r10; mov r1, r11
    bl      _s64_mul
    str     r0, [sp, #24]; str r1, [sp, #28] /* var2 */

    /* var2 += (v * p5) << 17 */
    mov     r0, r4; movs r1, #14; bl _le_i16
    smull   r2, r3, r8, r0          /* v * p5 (i64) */
    lsls    r3, r3, #17
    orr     r3, r3, r2, lsr #15
    lsls    r2, r2, #17
    ldr     r0, [sp, #24]; ldr r1, [sp, #28]
    adds    r0, r0, r2
    adc     r1, r1, r3
    str     r0, [sp, #24]; str r1, [sp, #28]

    /* var2 += (i64)p4 << 35 */
    mov     r0, r4; movs r1, #12; bl _le_i16
    lsls    r3, r0, #3              /* (p4 << 35) has lo=0, hi=p4<<3 */
    ldr     r1, [sp, #28]
    adds    r1, r1, r3
    str     r1, [sp, #28]

    /* var1 = ((vv * p3) >> 8) + ((v * p2) << 12) */
    mov     r0, r4; movs r1, #10; bl _le_i16
    mov     r2, r0; asr r3, r0, #31
    mov     r0, r10; mov r1, r11
    bl      _s64_mul
    /* arithmetic >> 8 */
    lsrs    r0, r0, #8
    orr     r0, r0, r1, lsl #24
    asrs    r1, r1, #8
    str     r0, [sp, #16]; str r1, [sp, #20]

    mov     r0, r4; movs r1, #8; bl _le_i16
    smull   r2, r3, r8, r0          /* v * p2 */
    lsls    r3, r3, #12
    orr     r3, r3, r2, lsr #20
    lsls    r2, r2, #12
    ldr     r0, [sp, #16]; ldr r1, [sp, #20]
    adds    r0, r0, r2
    adc     r1, r1, r3

    /* var1 = (((1<<47) + var1) * p1) >> 33 */
    add     r1, r1, #(1 << 15)      /* + (1i64 << 47) */
    str     r0, [sp, #16]; str r1, [sp, #20]
    mov     r0, r4; movs r1, #6; bl _le_u16 /* p1 (u16) */
    mov     r2, r0; movs r3, #0
    ldr     r0, [sp, #16]; ldr r1, [sp, #20]
    bl      _s64_mul
    /* arithmetic >> 33: new_lo = r1 >> 1 (arith), new_hi = r1 >> 31 */
    asrs    r0, r1, #1
    asrs    r1, r1, #31
    str     r0, [sp, #16]; str r1, [sp, #20]
    orrs    r2, r0, r1
    beq     .Lbme_p_zero

    /* p = 1048576 - adc_p; p = (((p << 31) - var2) * 3125) / var1 */
    ldr     r2, [sp, #0]            /* adc_p */
    mov     r0, #1048576
    subs    r0, r0, r2              /* p32 */
    /* p << 31 -> lo = p32 << 31, hi = p32 >> 1 (arith) */
    asrs    r1, r0, #1
    lsls    r0, r0, #31
    ldr     r2, [sp, #24]; ldr r3, [sp, #28] /* var2 */
    subs    r0, r0, r2
    sbc     r1, r1, r3
    movw    r2, #3125
    movs    r3, #0
    bl      _s64_mul
    ldr     r2, [sp, #16]; ldr r3, [sp, #20] /* var1 */
    bl      _s64_div
    str     r0, [sp, #32]; str r1, [sp, #36] /* p */

    /* p13 = p >> 13; var1 = (p9 * p13 * p13) >> 25 */
    lsrs    r8, r0, #13
    orr     r8, r8, r1, lsl #19
    asrs    r9, r1, #13             /* r8:r9 = p >> 13 */
    mov     r0, r8; mov r1, r9; mov r2, r8; mov r3, r9
    bl      _s64_mul                /* p13 * p13 */
    str     r0, [sp, #16]; str r1, [sp, #20]
    mov     r0, r4; movs r1, #22; bl _le_i16 /* p9 */
    mov     r2, r0; asr r3, r0, #31
    ldr     r0, [sp, #16]; ldr r1, [sp, #20]
    bl      _s64_mul
    /* >> 25 */
    lsrs    r0, r0, #25
    orr     r0, r0, r1, lsl #7
    asrs    r1, r1, #25
    str     r0, [sp, #16]; str r1, [sp, #20] /* var1 */

    /* var2 = (p8 * p) >> 19 */
    mov     r0, r4; movs r1, #20; bl _le_i16 /* p8 */
    mov     r2, r0; asr r3, r0, #31
    ldr     r0, [sp, #32]; ldr r1, [sp, #36]
    bl      _s64_mul
    lsrs    r0, r0, #19
    orr     r0, r0, r1, lsl #13
    asrs    r1, r1, #19

    /* p = ((p + var1 + var2) >> 8) + (p7 << 4)  (p7 fetched first: _le_i16 clobbers r2/r3) */
    mov     r10, r0
    mov     r11, r1                 /* var2 */
    mov     r0, r4; movs r1, #18; bl _le_i16 /* p7 */
    lsls    r9, r0, #4              /* r9 = p7 << 4 */
    mov     r0, r10
    mov     r1, r11
    ldr     r2, [sp, #32]; ldr r3, [sp, #36]
    adds    r2, r2, r0
    adc     r3, r3, r1
    ldr     r0, [sp, #16]; ldr r1, [sp, #20]
    adds    r2, r2, r0
    adc     r3, r3, r1
    lsrs    r2, r2, #8
    orr     r2, r2, r3, lsl #24
    asrs    r3, r3, #8
    adds    r0, r2, r9              /* pressure_q24_8 (u32) */
    lsrs    r0, r0, #8              /* pressure_pa */
    b       .Lbme_p_store
.Lbme_p_zero:
    movs    r0, #0
.Lbme_p_store:
    str     r0, [r6, #BME_OFF_PRESS_PA]

    /* --- 3. Humidity (exact 32-bit Bosch Q22.10 -> hum_x100) --- */
    /* h1=calib[25], h2=le_i16(calib+26), h3=calib[28],
     * h4=(i8)calib[29]<<4 | (calib[30]&0xF),
     * h5=(i8)calib[31]<<4 | (calib[30]>>4),
     * h6=(i8)calib[32] */
    ldr     r7, [sp, #12]           /* t_fine */
    ldr     r0, =76800
    subs    r7, r7, r0              /* v = t_fine - 76800 */

    ldrsb   r8, [r4, #29]
    ldrb    r9, [r4, #30]
    and     r0, r9, #0x0F
    orr     r8, r0, r8, lsl #4      /* h4 */
    ldrsb   r10, [r4, #31]
    lsls    r10, r10, #4
    orr     r10, r10, r9, lsr #4    /* h5 */

    /* term_a = (((adc_h << 14) - (h4 << 20) - (h5 * v)) + 16384) >> 15 */
    ldr     r0, [sp, #8]            /* adc_h */
    lsls    r0, r0, #14
    sub     r0, r0, r8, lsl #20
    mls     r0, r10, r7, r0
    add     r0, r0, #16384
    asrs    r8, r0, #15             /* r8 = term_a */

    /* inner = ((((v * h6) >> 10) * (((v * h3) >> 11) + 32768)) >> 10) + 2097152 */
    ldrsb   r0, [r4, #32]           /* h6 */
    mul     r0, r7, r0
    asrs    r0, r0, #10
    ldrb    r1, [r4, #28]           /* h3 */
    mul     r1, r7, r1
    asrs    r1, r1, #11
    add     r1, r1, #32768
    mul     r0, r0, r1
    asrs    r0, r0, #10
    add     r0, r0, #2097152
    /* term_b = (inner * h2 + 8192) >> 14 */
    push    {r0}
    mov     r0, r4; movs r1, #26; bl _le_i16 /* h2 */
    pop     {r1}
    mul     r0, r1, r0
    add     r0, r0, #8192
    asrs    r0, r0, #14             /* term_b */

    mul     r7, r8, r0              /* v = term_a * term_b */
    asrs    r0, r7, #15
    mul     r0, r0, r0
    asrs    r0, r0, #7
    ldrb    r1, [r4, #25]           /* h1 */
    mul     r0, r0, r1
    asrs    r0, r0, #4
    subs    r7, r7, r0

    /* Clamp v to [0, 419430400] */
    cmp     r7, #0
    it      lt
    movlt   r7, #0
    ldr     r0, =419430400
    cmp     r7, r0
    it      gt
    movgt   r7, r0
    lsrs    r7, r7, #12             /* Q22.10 %RH */
    movs    r0, #100
    mul     r7, r7, r0
    lsrs    r7, r7, #10             /* hum_x100 */
    str     r7, [r6, #BME_OFF_HUM_X100]

    movs    r0, #1
    add     sp, sp, #44
    pop     {r4-r11, pc}
.Lbme_err:
    movs    r0, #0
    add     sp, sp, #44
    pop     {r4-r11, pc}
    .size mc_sensor_decode_bme280, . - mc_sensor_decode_bme280
    .ltorg


/* Local helper: CRC-8 generic: r0=buf, r1=len, r2=poly, r3=init -> r0=crc8 */
    .type _sgu_crc8, %function
    .thumb_func
_sgu_crc8:
    push    {r4-r5, lr}
    mov     r4, r3                  /* crc */
1:
    cmp     r1, #0
    beq     3f
    ldrb    r5, [r0], #1
    eor     r4, r4, r5
    movs    r5, #8
2:
    tst     r4, #0x80
    lsl     r4, r4, #1              /* non-flag-setting: keep tst result */
    it      ne
    eorne   r4, r4, r2
    and     r4, r4, #0xFF
    subs    r5, r5, #1
    bne     2b
    subs    r1, r1, #1
    bne     1b
3:
    mov     r0, r4
    pop     {r4-r5, pc}


/* u32 mc_sensor_decode_sht3x_4x(const u8 *raw6, u32 is_sht4x, ShtReading *out)
 * Verifies Sensirion CRC-8 (poly 0x31, init 0xFF) on both 2-byte words.
 * SHT3x: temp=-4500 + 17500*raw_t/65535, hum=10000*raw_h/65535
 * SHT4x: temp=-4500 + 17500*raw_t/65535, hum=clamp(-600 + 12500*raw_h/65535, 0, 10000) */
    .global mc_sensor_decode_sht3x_4x
    .type mc_sensor_decode_sht3x_4x, %function
    .thumb_func
mc_sensor_decode_sht3x_4x:
    push    {r4-r7, lr}
    cmp     r0, #0; beq .Lsht_err
    cmp     r2, #0; beq .Lsht_err
    mov     r4, r0                  /* raw6 */
    mov     r5, r1                  /* is_sht4x */
    mov     r6, r2                  /* out */

    /* Check temp CRC */
    mov     r0, r4; movs r1, #2; movs r2, #0x31; movs r3, #0xFF
    bl      _sgu_crc8
    ldrb    r1, [r4, #2]
    cmp     r0, r1
    bne     .Lsht_err

    /* Check hum CRC */
    adds    r0, r4, #3; movs r1, #2; movs r2, #0x31; movs r3, #0xFF
    bl      _sgu_crc8
    ldrb    r1, [r4, #5]
    cmp     r0, r1
    bne     .Lsht_err

    /* raw_t -> temp_c_x100 */
    ldrb    r0, [r4, #0]
    ldrb    r1, [r4, #1]
    orr     r0, r1, r0, lsl #8
    movw    r1, #17500
    mul     r0, r0, r1
    movw    r7, #65535
    udiv    r0, r0, r7
    movw    r1, #4500
    subs    r0, r0, r1
    str     r0, [r6, #SHT_OFF_TEMP_X100]

    /* raw_h -> hum_x100 */
    ldrb    r0, [r4, #3]
    ldrb    r1, [r4, #4]
    orr     r0, r1, r0, lsl #8
    cmp     r5, #0
    bne     1f
    /* SHT3x */
    movw    r1, #10000
    mul     r0, r0, r1
    udiv    r0, r0, r7
    b       2f
1:
    /* SHT4x: clamp(-600 + 12500*raw_h/65535, 0, 10000) */
    movw    r1, #12500
    mul     r0, r0, r1
    udiv    r0, r0, r7
    movw    r1, #600
    subs    r0, r0, r1
    cmp     r0, #0
    it      lt
    movlt   r0, #0
    movw    r1, #10000
    cmp     r0, r1
    it      gt
    movgt   r0, r1
2:
    str     r0, [r6, #SHT_OFF_HUM_X100]
    movs    r0, #1
    pop     {r4-r7, pc}
.Lsht_err:
    movs    r0, #0
    pop     {r4-r7, pc}
    .size mc_sensor_decode_sht3x_4x, . - mc_sensor_decode_sht3x_4x


/* Local helper: decode BCD byte (r0) -> r0=0..99, or 0xFFFFFFFF if invalid nibbles */
    .type _from_bcd, %function
    .thumb_func
_from_bcd:
    lsrs    r1, r0, #4
    and     r2, r0, #0x0F
    cmp     r1, #10; bhs 1f
    cmp     r2, #10; bhs 1f
    movs    r3, #10
    mla     r0, r1, r3, r2
    bx      lr
1:
    mvn     r0, #0
    bx      lr


/* u32 mc_sensor_decode_ds3231(const u8 *cal7, u8 ctrl, u8 status, u32 *out_epoch)
 * FIX #37: Validates EOSC/OSF/reserved/century/BCD/12h-24h/leap-year calendar! */
    .global mc_sensor_decode_ds3231
    .type mc_sensor_decode_ds3231, %function
    .thumb_func
mc_sensor_decode_ds3231:
    push    {r4-r10, lr}            /* 32 bytes */
    sub     sp, sp, #8              /* arg5/6 for _sgu_ymd_to_epoch */
    cmp     r0, #0; beq .Lds_err
    cmp     r3, #0; beq .Lds_err
    mov     r4, r0                  /* cal7 */
    mov     r5, r3                  /* out_epoch */

    /* Reject EOSC (ctrl & 0x80), OSF (status & 0x80), STATUS_RESERVED (status & 0x70) */
    tst     r1, #0x80; bne .Lds_err
    tst     r2, #0xF0; bne .Lds_err

    /* Check calendar reserved bits (has_calendar_layout + no century bit) */
    ldrb    r6, [r4, #0]            /* sec */
    ldrb    r7, [r4, #1]            /* min */
    ldrb    r8, [r4, #2]            /* hr */
    orr     r0, r6, r7
    orr     r0, r0, r8
    tst     r0, #0x80; bne .Lds_err

    ldrb    r0, [r4, #3]            /* wday */
    cmp     r0, #1; blo .Lds_err
    cmp     r0, #7; bhi .Lds_err

    ldrb    r9, [r4, #4]            /* day */
    tst     r9, #0xC0; bne .Lds_err
    ldrb    r10, [r4, #5]           /* month */
    tst     r10, #0xE0; bne .Lds_err /* century (0x80) or reserved (0x60) */

    /* Decode sec, min */
    mov     r0, r6; bl _from_bcd; cmp r0, #59; bhi .Lds_err; mov r6, r0
    mov     r0, r7; bl _from_bcd; cmp r0, #59; bhi .Lds_err; mov r7, r0

    /* Decode hour (24h or 12h AM/PM) */
    tst     r8, #0x40
    bne     1f
    mov     r0, r8; bl _from_bcd; cmp r0, #23; bhi .Lds_err; mov r8, r0
    b       2f
1:
    and     r0, r8, #0x1F
    bl      _from_bcd
    cmp     r0, #1;  blo .Lds_err
    cmp     r0, #12; bhi .Lds_err
    cmp     r0, #12
    it      eq
    moveq   r0, #0
    tst     r8, #0x20               /* PM bit */
    it      ne
    addne   r0, r0, #12
    mov     r8, r0
2:
    /* Decode day, month, year */
    mov     r0, r9;  bl _from_bcd; cmp r0, #31; bhi .Lds_err; mov r9, r0
    mov     r0, r10; bl _from_bcd; cmp r0, #12; bhi .Lds_err; mov r10, r0
    ldrb    r0, [r4, #6]
    bl      _from_bcd
    cmp     r0, #99; bhi .Lds_err

    /* Call _sgu_ymd_to_epoch(yy=r0, mon=r10, day=r9, hr=r8, min=r7, sec=r6) */
    str     r7, [sp, #0]
    str     r6, [sp, #4]
    mov     r1, r10
    mov     r2, r9
    mov     r3, r8
    bl      _sgu_ymd_to_epoch
    cmp     r0, #0
    beq     .Lds_err
    str     r0, [r5, #0]
    movs    r0, #1
    add     sp, sp, #8
    pop     {r4-r10, pc}
.Lds_err:
    movs    r0, #0
    add     sp, sp, #8
    pop     {r4-r10, pc}
    .size mc_sensor_decode_ds3231, . - mc_sensor_decode_ds3231


/* u32 mc_sensor_eval_descriptor(const SensorDesc *desc, const u8 *raw, u32 raw_len, i32 *out_val)
 * Generic `sensor add` linear descriptor: ax + b on 1..4B BE/LE signed/unsigned + optional SMBus PEC! */
    .global mc_sensor_eval_descriptor
    .type mc_sensor_eval_descriptor, %function
    .thumb_func
mc_sensor_eval_descriptor:
    push    {r4-r9, lr}             /* 28 bytes */
    sub     sp, sp, #12             /* pec_buf[8] + align */
    cmp     r0, #0; beq .Lsd_err
    cmp     r1, #0; beq .Lsd_err
    cmp     r3, #0; beq .Lsd_err
    mov     r4, r0                  /* desc */
    mov     r5, r1                  /* raw */
    mov     r6, r2                  /* raw_len */
    mov     r7, r3                  /* out_val */

    ldrb    r8, [r4, #SDESC_OFF_WIDTH]
    cmp     r8, #1; blo .Lsd_err
    cmp     r8, #4; bhi .Lsd_err
    ldrb    r9, [r4, #SDESC_OFF_FLAGS]
    ldr     r0, [r4, #SDESC_OFF_SCALE_DEN]
    cmp     r0, #0; beq .Lsd_err

    /* Check required length = width + ((flags >> 2) & 1) */
    lsrs    r0, r9, #2
    and     r0, r0, #1
    add     r1, r8, r0
    cmp     r6, r1
    blo     .Lsd_err

    /* Optional SMBus PEC CRC-8 (poly 0x07, init 0x00) over [addr<<1, reg, (addr<<1)|1, raw[0..w-1]] */
    cmp     r0, #0
    beq     .Lsd_unpack
    ldrb    r0, [r4, #SDESC_OFF_I2C_ADDR]
    lsls    r0, r0, #1
    strb    r0, [sp, #0]
    ldrb    r1, [r4, #SDESC_OFF_REG_ADDR]
    strb    r1, [sp, #1]
    orr     r0, r0, #1
    strb    r0, [sp, #2]
    movs    r2, #0
1:
    ldrb    r0, [r5, r2]
    adds    r1, r2, #3
    strb    r0, [sp, r1]
    adds    r2, r2, #1
    cmp     r2, r8
    blo     1b
    mov     r0, sp
    adds    r1, r8, #3
    movs    r2, #0x07
    movs    r3, #0x00
    bl      _sgu_crc8
    ldrb    r1, [r5, r8]
    cmp     r0, r1
    bne     .Lsd_err

.Lsd_unpack:
    movs    r0, #0
    tst     r9, #2                  /* bit1: 1=LE, 0=BE */
    bne     .Lsd_le
    /* Big-endian */
    movs    r1, #0
2:
    ldrb    r2, [r5, r1]
    orr     r0, r2, r0, lsl #8
    adds    r1, r1, #1
    cmp     r1, r8
    blo     2b
    b       .Lsd_sign
.Lsd_le:
    mov     r1, r8
3:
    subs    r1, r1, #1
    ldrb    r2, [r5, r1]
    orr     r0, r2, r0, lsl #8
    cmp     r1, #0
    bne     3b

.Lsd_sign:
    /* Sign-extend from width*8 bits if flags & 1 */
    tst     r9, #1
    beq     .Lsd_unsigned
    rsbs    r1, r8, #4              /* 4 - width */
    lsls    r1, r1, #3              /* (4 - width) * 8 */
    lsl     r0, r0, r1
    asr     r0, r0, r1
    asr     r1, r0, #31             /* sign-extend to 64-bit (r0:r1) */
    b       .Lsd_math
.Lsd_unsigned:
    movs    r1, #0                  /* zero-extend to 64-bit (r0:r1) */

.Lsd_math:
    /* (i64(raw) * i64(scale_num)) / i64(scale_den) + offset */
    ldr     r2, [r4, #SDESC_OFF_SCALE_NUM]
    asr     r3, r2, #31
    bl      _s64_mul
    ldr     r2, [r4, #SDESC_OFF_SCALE_DEN]
    asr     r3, r2, #31
    bl      _s64_div
    ldr     r2, [r4, #SDESC_OFF_OFFSET]
    adds    r0, r0, r2
    str     r0, [r7, #0]
    movs    r0, #1
    add     sp, sp, #12
    pop     {r4-r9, pc}
.Lsd_err:
    movs    r0, #0
    add     sp, sp, #12
    pop     {r4-r9, pc}
    .size mc_sensor_eval_descriptor, . - mc_sensor_eval_descriptor



    .section .rodata
    .align 2
.Lmonth_starts:
    .hword  0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365
