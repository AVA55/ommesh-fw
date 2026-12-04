/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — CayenneLPP & I2C Sensor Decoders
 * Split from arch/rv32/proto/sensors_gps_ui.S for modular navigation.
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"
#include "ui_consts.inc"

.equ INA219_CFG_12BIT,          0x399F
.equ INA226_DIE_ID_0,           0x2260
.equ INA226_DIE_ID_1,           0x2261

.equ DS3231_EPOCH_2000,         946684800
.equ DS3231_SECS_PER_DAY,       86400


.section .rodata.sensors_gps_ui, "a", @progbits
.align 2
/*Cumulative days before month 1..13 (non-leap year) */
.Lmonth_starts:
    .word 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365

/* ============================================================================
 * 1. CayenneLPP Wire Encoders (Big-Endian, matches lpp.rs)
 * ============================================================================ */
.section .text.mc_lpp, "ax", @progbits
.balign 4

/* Internal helper: write 4-byte [ch, type, val_hi, val_lo] -> returns 4 or 0 */
.Llpp_put2:
    beqz    a0, .Llpp_z
    li      t0, 4
    bltu    a1, t0, .Llpp_z
    sb      a2, 0(a0)                   /* ch */
    sb      a4, 1(a0)                   /* type */
    srli    t1, a3, 8
    sb      t1, 2(a0)
    sb      a3, 3(a0)
    li      a0, 4
    ret
.Llpp_z:
    li      a0, 0
    ret

/* u32 mc_lpp_add_temp(u8 *buf, u32 cap, u8 ch, i32 deci_c) -> 4 or 0 */
.globl mc_lpp_add_temp
.type mc_lpp_add_temp, @function
mc_lpp_add_temp:
    li      a4, LPP_TEMPERATURE
    j       .Llpp_put2
.size mc_lpp_add_temp, .-mc_lpp_add_temp

/* u32 mc_lpp_add_hum(u8 *buf, u32 cap, u8 ch, u32 half_pct) -> 3 or 0 */
.globl mc_lpp_add_hum
.type mc_lpp_add_hum, @function
mc_lpp_add_hum:
    beqz    a0, .Llpp_z
    li      t0, 3
    bltu    a1, t0, .Llpp_z
    sb      a2, 0(a0)
    li      t0, LPP_HUMIDITY
    sb      t0, 1(a0)
    sb      a3, 2(a0)
    li      a0, 3
    ret
.size mc_lpp_add_hum, .-mc_lpp_add_hum

/* u32 mc_lpp_add_baro(u8 *buf, u32 cap, u8 ch, u32 deci_hpa) -> 4 or 0 */
.globl mc_lpp_add_baro
.type mc_lpp_add_baro, @function
mc_lpp_add_baro:
    li      a4, LPP_BAROMETER
    j       .Llpp_put2
.size mc_lpp_add_baro, .-mc_lpp_add_baro

/* u32 mc_lpp_add_volt(u8 *buf, u32 cap, u8 ch, i32 centi_v) -> 4 or 0 */
.globl mc_lpp_add_volt
.type mc_lpp_add_volt, @function
mc_lpp_add_volt:
    li      a4, LPP_VOLTAGE
    j       .Llpp_put2
.size mc_lpp_add_volt, .-mc_lpp_add_volt

/* u32 mc_lpp_add_curr(u8 *buf, u32 cap, u8 ch, i32 ma) -> 4 or 0 */
.globl mc_lpp_add_curr
.type mc_lpp_add_curr, @function
mc_lpp_add_curr:
    li      a4, LPP_CURRENT
    j       .Llpp_put2
.size mc_lpp_add_curr, .-mc_lpp_add_curr

/* u32 mc_lpp_add_power(u8 *buf, u32 cap, u8 ch, u32 watts) -> 4 or 0 */
.globl mc_lpp_add_power
.type mc_lpp_add_power, @function
mc_lpp_add_power:
    li      a4, LPP_POWER
    j       .Llpp_put2
.size mc_lpp_add_power, .-mc_lpp_add_power

/* u32 mc_lpp_add_gps(u8 *buf, u32 cap, u8 ch, i32 lat_udeg, i32 lon_udeg, i32 alt_cm) -> 11 or 0
 *   Encodes signed 24-bit BE: lat = lat_udeg / 100 (0.0001 deg), lon = lon_udeg / 100, alt_cm */
.globl mc_lpp_add_gps
.type mc_lpp_add_gps, @function
mc_lpp_add_gps:
    beqz    a0, .Llpp_z
    li      t0, 11
    bltu    a1, t0, .Llpp_z
    sb      a2, 0(a0)
    li      t0, LPP_GPS
    sb      t0, 1(a0)

    li      t1, 100
    div     t2, a3, t1                  /* lat24 */
    srli    t3, t2, 16
    sb      t3, 2(a0)
    srli    t3, t2, 8
    sb      t3, 3(a0)
    sb      t2, 4(a0)

    div     t2, a4, t1                  /* lon24 */
    srli    t3, t2, 16
    sb      t3, 5(a0)
    srli    t3, t2, 8
    sb      t3, 6(a0)
    sb      t2, 7(a0)

    /* alt24 = a5 (alt_cm) */
    srli    t3, a5, 16
    sb      t3, 8(a0)
    srli    t3, a5, 8
    sb      t3, 9(a0)
    sb      a5, 10(a0)

    li      a0, 11
    ret
.size mc_lpp_add_gps, .-mc_lpp_add_gps

/* ============================================================================
 * 2. 64-bit Integer Arithmetic Helpers (for BME280, Descriptor & GPS)
 * ============================================================================ */
.section .text.sgu_math64, "ax", @progbits
.balign 4

/* (a0:a1) = (a0:a1) * (a2:a3) (64x64 -> 64, works for both signed & unsigned) */
.Lmul64:
    mul     t0, a0, a2                  /* lo */
    mulhu   t1, a0, a2                  /* hi0 */
    mul     t2, a0, a3
    mul     t3, a1, a2
    add     t1, t1, t2
    add     a1, t1, t3
    mv      a0, t0
    ret

/* (a0:a1) = (a0:a1) << a2 (a2 in 0..63) */
.Lshl64:
    beqz    a2, .Lshl64_ret
    li      t0, 32
    bgeu    a2, t0, .Lshl64_ge32
    sub     t1, t0, a2
    srl     t2, a0, t1
    sll     a1, a1, a2
    or      a1, a1, t2
    sll     a0, a0, a2
    ret
.Lshl64_ge32:
    addi    t1, a2, -32
    sll     a1, a0, t1
    li      a0, 0
.Lshl64_ret:
    ret

/* (a0:a1) = (a0:a1) >> a2 arithmetic signed (a2 in 0..63) */
.Lsar64:
    beqz    a2, .Lsar64_ret
    li      t0, 32
    bgeu    a2, t0, .Lsar64_ge32
    sub     t1, t0, a2
    sll     t2, a1, t1
    srl     a0, a0, a2
    or      a0, a0, t2
    sra     a1, a1, a2
    ret
.Lsar64_ge32:
    addi    t1, a2, -32
    sra     a0, a1, t1
    srai    a1, a1, 31
.Lsar64_ret:
    ret

/* (a0:a1) = (a0:a1) / (a2:a3) signed 64-bit division (returns 0 if div==0) */
.globl mc_sgu_div64_s
mc_sgu_div64_s:
    or      t0, a2, a3
    beqz    t0, .Ld64_zero

    xor     t6, a1, a3                  /* result sign bit in bit 31 */
    /* |dividend| */
    bgez    a1, .Ld64_n_pos
    not     a0, a0
    not     a1, a1
    addi    a0, a0, 1
    seqz    t0, a0
    add     a1, a1, t0
.Ld64_n_pos:
    /* |divisor| */
    bgez    a3, .Ld64_d_pos
    not     a2, a2
    not     a3, a3
    addi    a2, a2, 1
    seqz    t0, a2
    add     a3, a3, t0
.Ld64_d_pos:
    /* Unsigned 64/64 restoring division:
     *   q = (t0:t1), rem = (t2:t3), count = t4=64 */
    li      t0, 0
    li      t1, 0
    li      t2, 0
    li      t3, 0
    li      t4, 64
.Ld64_lp:
    /* Shift (rem, dividend) left by 1 */
    srli    t5, t2, 31
    slli    t3, t3, 1
    or      t3, t3, t5
    srli    t5, a1, 31
    slli    t2, t2, 1
    or      t2, t2, t5
    srli    t5, a0, 31
    slli    a1, a1, 1
    or      a1, a1, t5
    slli    a0, a0, 1

    /* Shift q left by 1 */
    srli    t5, t0, 31
    slli    t1, t1, 1
    or      t1, t1, t5
    slli    t0, t0, 1

    /* If rem >= divisor: rem -= divisor, q |= 1 */
    bltu    t3, a3, .Ld64_next
    bgtu    t3, a3, .Ld64_sub
    bltu    t2, a2, .Ld64_next
.Ld64_sub:
    sltu    t5, t2, a2                  /* borrow */
    sub     t2, t2, a2
    sub     t3, t3, a3
    sub     t3, t3, t5
    ori     t0, t0, 1
.Ld64_next:
    addi    t4, t4, -1
    bnez    t4, .Ld64_lp

    mv      a0, t0
    mv      a1, t1
    bgez    t6, .Ld64_ret
    not     a0, a0
    not     a1, a1
    addi    a0, a0, 1
    seqz    t0, a0
    add     a1, a1, t0
.Ld64_ret:
    ret
.Ld64_zero:
    li      a0, 0
    li      a1, 0
    ret

/* ============================================================================
 * 3. I2C Sensor Decoders:
 *    INA219 (0x399F), INA226 (#42/#43/#34), BME280, SHT3x/4x, DS3231 (#37), Descriptor
 * ============================================================================ */

/* u16 mc_sensor_ina219_config() -> 0x399F (12-bit config) */
.section .text.mc_sensor_ina219, "ax", @progbits
.balign 4
.globl mc_sensor_ina219_config
.type mc_sensor_ina219_config, @function
mc_sensor_ina219_config:
    li      a0, INA219_CFG_12BIT
    ret
.size mc_sensor_ina219_config, .-mc_sensor_ina219_config

/* u32 mc_sensor_decode_ina219(u16 bus_reg, i16 cur_reg, u16 pwr_reg, InaReading *out) -> 1/0
 *   InaReading (12B): +0 i32 bus_mv, +4 i32 cur_tenth_ma (0.1 mA), +8 i32 pwr_mw */
.globl mc_sensor_decode_ina219
.type mc_sensor_decode_ina219, @function
mc_sensor_decode_ina219:
    beqz    a3, .Lina219_err
    /* bus_mv = ((u16)bus_reg >> 3) * 4 */
    slli    t0, a0, 16
    srli    t0, t0, 19                  /* (u16)bus_reg >> 3 */
    slli    t0, t0, 2                   /* * 4 mV */
    sw      t0, 0(a3)
    /* cur_tenth_ma = (i16)cur_reg (0.1 mA per step with CAL=4096) */
    slli    t1, a1, 16
    srai    t1, t1, 16
    sw      t1, 4(a3)
    /* pwr_mw = (i16)pwr_reg * 2 */
    slli    t2, a2, 16
    srai    t2, t2, 16
    slli    t2, t2, 1
    sw      t2, 8(a3)
    li      a0, 1
    ret
.Lina219_err:
    li      a0, 0
    ret
.size mc_sensor_decode_ina219, .-mc_sensor_decode_ina219

/* u16 mc_sensor_ina226_config() -> 0x4523 (triggered mode, FIX #34) */
.section .text.mc_sensor_ina226, "ax", @progbits
.balign 4
.globl mc_sensor_ina226_config
.type mc_sensor_ina226_config, @function
mc_sensor_ina226_config:
    li      a0, INA226_CFG_TRIGGERED
    ret
.size mc_sensor_ina226_config, .-mc_sensor_ina226_config

/* u32 mc_sensor_decode_ina226(u16 die_id, u16 bus_reg, i16 cur_reg, u16 pwr_reg, InaReading *out)
 *   FIX #43: accepts BOTH DIE_ID = 0x2260 and DIE_ID_REV1 = 0x2261!
 *   FIX #42: pwr_reg is UNSIGNED u16 (handles power >= 20W without sign wrap!)
 *   InaReading (12B): +0 bus_mv, +4 cur_tenth_ma (0.1 mA), +8 pwr_mw (u32) */
.globl mc_sensor_decode_ina226
.type mc_sensor_decode_ina226, @function
mc_sensor_decode_ina226:
    beqz    a4, .Lina226_err
    slli    t0, a0, 16
    srli    t0, t0, 16                  /* u16 die_id */
    li      t1, INA226_DIE_ID_0
    beq     t0, t1, .Lina226_id_ok
    li      t1, INA226_DIE_ID_1
    bne     t0, t1, .Lina226_err

.Lina226_id_ok:
    /* bus_mv = ((u16)bus_reg * 5) >> 2 (1.25 mV/LSB) */
    slli    t0, a1, 16
    srli    t0, t0, 16
    li      t1, 5
    mul     t0, t0, t1
    srli    t0, t0, 2
    sw      t0, 0(a4)

    /* cur_tenth_ma = ((i16)cur_reg * 250) / 1024 (signed) */
    slli    t0, a2, 16
    srai    t0, t0, 16
    li      t1, 250
    mul     t0, t0, t1
    li      t1, 1024
    div     t0, t0, t1
    sw      t0, 4(a4)

    /* FIX #42: UNSIGNED u16 pwr_reg -> pwr_mw = ((u32)pwr_reg * 625) >> 10
     * (0x9C40 = 40000 -> 24414 mW = 24.4 W, never wraps negative!) */
    slli    t0, a3, 16
    srli    t0, t0, 16                  /* ZERO-EXTEND u16! */
    li      t1, 625
    mul     t0, t0, t1
    srli    t0, t0, 10
    sw      t0, 8(a4)

    li      a0, 1
    ret
.Lina226_err:
    li      a0, 0
    ret
.size mc_sensor_decode_ina226, .-mc_sensor_decode_ina226

/* u32 mc_sensor_decode_bme280(const u8 *tp26, const u8 *hum7, const u8 *data8,
 *                             BmeReading *out) -> 1=ok, 0=err
 *   Exact Bosch datasheet §8.2 integer compensation (bme280.rs):
 *   BmeReading (12B): +0 i32 temp_c_x100, +4 u32 pressure_pa, +8 u32 hum_q22_10 */
.section .text.mc_sensor_decode_bme280, "ax", @progbits
.balign 4
.globl mc_sensor_decode_bme280
.type mc_sensor_decode_bme280, @function
mc_sensor_decode_bme280:
    beqz    a0, .Lbme_err
    beqz    a1, .Lbme_err
    beqz    a2, .Lbme_err
    beqz    a3, .Lbme_err

    /* Stack (144B):
     *   0..35:   parsed calib words (t1,t2,t3, p1..p9, h1..h6)
     *   72..95:  scratch 64-bit vars (var1, var2, p)
     *   96..143: saved ra, s0..s10
     */
    addi    sp, sp, -144
    sw      ra, 140(sp)
    sw      s0, 136(sp)
    sw      s1, 132(sp)
    sw      s2, 128(sp)
    sw      s3, 124(sp)
    sw      s4, 120(sp)
    sw      s5, 116(sp)
    sw      s6, 112(sp)
    sw      s7, 108(sp)
    sw      s8, 104(sp)
    sw      s9, 100(sp)
    sw      s10, 96(sp)

    mv      s0, a0                      /* tp26 */
    mv      s1, a1                      /* hum7 */
    mv      s2, a2                      /* data8 */
    mv      s3, a3                      /* out */

    /* Extract 20-bit adc_p, adc_t and 16-bit adc_h from data8 (MSB first) */
    lbu     t0, 0(s2)
    lbu     t1, 1(s2)
    lbu     t2, 2(s2)
    slli    t0, t0, 12
    slli    t1, t1, 4
    srli    t2, t2, 4
    or      s4, t0, t1
    or      s4, s4, t2                  /* s4 = adc_p */

    lbu     t0, 3(s2)
    lbu     t1, 4(s2)
    lbu     t2, 5(s2)
    slli    t0, t0, 12
    slli    t1, t1, 4
    srli    t2, t2, 4
    or      s5, t0, t1
    or      s5, s5, t2                  /* s5 = adc_t */

    lbu     t0, 6(s2)
    lbu     t1, 7(s2)
    slli    t0, t0, 8
    or      s6, t0, t1                  /* s6 = adc_h */

    /* --- 1. Temperature & t_fine ---
     * t1 = u16 LE tp[0..1], t2 = i16 LE tp[2..3], t3 = i16 LE tp[4..5] */
    lbu     t0, 0(s0)
    lbu     t1, 1(s0)
    slli    t1, t1, 8
    or      t0, t0, t1                  /* t1 (u16) */

    lbu     t1, 2(s0)
    lbu     t2, 3(s0)
    slli    t2, t2, 8
    or      t1, t1, t2
    slli    t1, t1, 16
    srai    t1, t1, 16                  /* t2 (i16) */

    lbu     t2, 4(s0)
    lbu     t3, 5(s0)
    slli    t3, t3, 8
    or      t2, t2, t3
    slli    t2, t2, 16
    srai    t2, t2, 16                  /* t3 (i16) */

    /* var1 = (((adc_t >> 3) - (t1 << 1)) * t2) >> 11 */
    srai    t3, s5, 3
    slli    t4, t0, 1
    sub     t3, t3, t4
    mul     t3, t3, t1
    srai    t3, t3, 11                  /* var1 */

    /* d = (adc_t >> 4) - t1; var2 = (((d * d) >> 12) * t3) >> 14 */
    srai    t4, s5, 4
    sub     t4, t4, t0
    mul     t4, t4, t4
    srai    t4, t4, 12
    mul     t4, t4, t2
    srai    t4, t4, 14                  /* var2 */

    add     s7, t3, t4                  /* s7 = t_fine */
    /* temp_c_x100 = (t_fine * 5 + 128) >> 8 */
    li      t0, 5
    mul     t0, s7, t0
    addi    t0, t0, 128
    srai    t0, t0, 8
    sw      t0, 0(s3)                   /* out->temp_c_x100 */

    /* --- 2. Pressure (64-bit Bosch reference formula) ---
     * Helper to load signed i16 LE from tp[off] inline. */
    /* var1_64 = (i64)t_fine - 128000 -> store at sp[0..7] */
    li      t0, 128000
    sub     t1, s7, t0
    srai    t2, t1, 31
    sw      t1, 0(sp)                   /* v1_lo */
    sw      t2, 4(sp)                   /* v1_hi */

    /* v1_sq = var1 * var1 -> sp[8..15] */
    mv      a0, t1
    mv      a1, t2
    mv      a2, t1
    mv      a3, t2
    call    .Lmul64
    sw      a0, 8(sp)
    sw      a1, 12(sp)

    /* var2 = v1_sq * p6 (tp[16..17]) -> sp[16..23] */
    lbu     a2, 16(s0)
    lbu     t0, 17(s0)
    slli    t0, t0, 8
    or      a2, a2, t0
    slli    a2, a2, 16
    srai    a2, a2, 16
    srai    a3, a2, 31
    call    .Lmul64
    sw      a0, 16(sp)
    sw      a1, 20(sp)

    /* var2 += (var1 * p5 (tp[14..15])) << 17 */
    lw      a0, 0(sp)
    lw      a1, 4(sp)
    lbu     a2, 14(s0)
    lbu     t0, 15(s0)
    slli    t0, t0, 8
    or      a2, a2, t0
    slli    a2, a2, 16
    srai    a2, a2, 16
    srai    a3, a2, 31
    call    .Lmul64
    li      a2, 17
    call    .Lshl64
    lw      t0, 16(sp)
    lw      t1, 20(sp)
    add     t2, t0, a0
    sltu    t3, t2, t0
    add     t1, t1, a1
    add     t1, t1, t3
    sw      t2, 16(sp)
    sw      t1, 20(sp)

    /* var2 += (i64)p4 (tp[12..13]) << 35 */
    lbu     a0, 12(s0)
    lbu     t0, 13(s0)
    slli    t0, t0, 8
    or      a0, a0, t0
    slli    a0, a0, 16
    srai    a0, a0, 16
    srai    a1, a0, 31
    li      a2, 35
    call    .Lshl64
    lw      t0, 16(sp)
    lw      t1, 20(sp)
    add     t2, t0, a0
    sltu    t3, t2, t0
    add     t1, t1, a1
    add     t1, t1, t3
    sw      t2, 16(sp)
    sw      t1, 20(sp)                  /* final var2 at sp[16..23] */

    /* t_a = (v1_sq * p3 (tp[10..11])) >> 8 -> sp[24..31] */
    lw      a0, 8(sp)
    lw      a1, 12(sp)
    lbu     a2, 10(s0)
    lbu     t0, 11(s0)
    slli    t0, t0, 8
    or      a2, a2, t0
    slli    a2, a2, 16
    srai    a2, a2, 16
    srai    a3, a2, 31
    call    .Lmul64
    li      a2, 8
    call    .Lsar64
    sw      a0, 24(sp)
    sw      a1, 28(sp)

    /* t_b = (var1 * p2 (tp[8..9])) << 12 */
    lw      a0, 0(sp)
    lw      a1, 4(sp)
    lbu     a2, 8(s0)
    lbu     t0, 9(s0)
    slli    t0, t0, 8
    or      a2, a2, t0
    slli    a2, a2, 16
    srai    a2, a2, 16
    srai    a3, a2, 31
    call    .Lmul64
    li      a2, 12
    call    .Lshl64

    /* var1 = t_a + t_b + (1LL << 47) */
    lw      t0, 24(sp)
    lw      t1, 28(sp)
    add     a0, a0, t0
    sltu    t2, a0, t0
    add     a1, a1, t1
    add     a1, a1, t2
    li      t3, (1 << 15)               /* 1LL << 47 has hi = 1<<15, lo = 0 */
    add     a1, a1, t3

    /* var1 = (var1 * (u16)p1 (tp[6..7])) >> 33 -> sp[0..7] */
    lbu     a2, 6(s0)
    lbu     t0, 7(s0)
    slli    t0, t0, 8
    or      a2, a2, t0
    li      a3, 0                       /* p1 is unsigned u16 */
    call    .Lmul64
    li      a2, 33
    call    .Lsar64
    sw      a0, 0(sp)
    sw      a1, 4(sp)

    or      t0, a0, a1
    beqz    t0, .Lbme_p_zero

    /* p = (((1048576 - adc_p) << 31) - var2) * 3125 / var1 */
    li      t0, 1048576
    sub     a0, t0, s4
    srai    a1, a0, 31
    li      a2, 31
    call    .Lshl64
    lw      t0, 16(sp)                  /* var2_lo */
    lw      t1, 20(sp)                  /* var2_hi */
    sltu    t2, a0, t0                  /* borrow */
    sub     a0, a0, t0
    sub     a1, a1, t1
    sub     a1, a1, t2
    li      a2, 3125
    li      a3, 0
    call    .Lmul64
    lw      a2, 0(sp)                   /* var1_lo */
    lw      a3, 4(sp)                   /* var1_hi */
    call    mc_sgu_div64_s
    sw      a0, 32(sp)                  /* p_lo */
    sw      a1, 36(sp)                  /* p_hi */

    /* p_s13 = p >> 13; var1 = (p9 * p_s13 * p_s13) >> 25 -> sp[0..7] */
    li      a2, 13
    call    .Lsar64
    mv      a2, a0
    mv      a3, a1
    call    .Lmul64                     /* p_s13^2 */
    lbu     a2, 22(s0)                  /* p9 */
    lbu     t0, 23(s0)
    slli    t0, t0, 8
    or      a2, a2, t0
    slli    a2, a2, 16
    srai    a2, a2, 16
    srai    a3, a2, 31
    call    .Lmul64
    li      a2, 25
    call    .Lsar64
    sw      a0, 0(sp)
    sw      a1, 4(sp)

    /* var2 = (p8 * p) >> 19 */
    lw      a0, 32(sp)
    lw      a1, 36(sp)
    lbu     a2, 20(s0)                  /* p8 */
    lbu     t0, 21(s0)
    slli    t0, t0, 8
    or      a2, a2, t0
    slli    a2, a2, 16
    srai    a2, a2, 16
    srai    a3, a2, 31
    call    .Lmul64
    li      a2, 19
    call    .Lsar64

    /* p = ((p + var1 + var2) >> 8) + (p7 << 4) */
    lw      t0, 32(sp)
    lw      t1, 36(sp)
    add     a0, a0, t0
    sltu    t2, a0, t0
    add     a1, a1, t1
    add     a1, a1, t2
    lw      t0, 0(sp)
    lw      t1, 4(sp)
    add     a0, a0, t0
    sltu    t2, a0, t0
    add     a1, a1, t1
    add     a1, a1, t2
    li      a2, 8
    call    .Lsar64
    lbu     t0, 18(s0)                  /* p7 */
    lbu     t1, 19(s0)
    slli    t1, t1, 8
    or      t0, t0, t1
    slli    t0, t0, 16
    srai    t0, t0, 16
    slli    t0, t0, 4
    add     t0, a0, t0                  /* p_q24_8 */
    srli    t0, t0, 8                   /* pressure_pa */
    sw      t0, 4(s3)
    j       .Lbme_hum

.Lbme_p_zero:
    sw      zero, 4(s3)

    /* --- 3. Humidity (32-bit Bosch reference formula, Q22.10 %RH) --- */
.Lbme_hum:
    li      t0, 76800
    sub     t0, s7, t0                  /* v = t_fine - 76800 */

    /* h4 = ((i8)hum[3] << 4) | (hum[4] & 0xF) */
    lb      t1, 3(s1)
    slli    t1, t1, 4
    lbu     t2, 4(s1)
    andi    t3, t2, 0x0F
    or      t1, t1, t3                  /* h4 */
    /* h5 = ((i8)hum[5] << 4) | (hum[4] >> 4) */
    lb      t3, 5(s1)
    slli    t3, t3, 4
    srli    t2, t2, 4
    or      t3, t3, t2                  /* h5 */

    /* term_a = (((adc_h << 14) - (h4 << 20) - (h5 * v)) + 16384) >> 15 */
    slli    t4, s6, 14
    slli    t1, t1, 20
    sub     t4, t4, t1
    mul     t5, t3, t0
    sub     t4, t4, t5
    li      t5, 16384
    add     t4, t4, t5
    srai    t4, t4, 15                  /* t4 = term_a */

    /* inner = ((((v * h6) >> 10) * (((v * h3) >> 11) + 32768)) >> 10) + 2097152 */
    lb      t1, 6(s1)                   /* h6 (i8) */
    mul     t1, t0, t1
    srai    t1, t1, 10
    lbu     t2, 2(s1)                   /* h3 (u8) */
    mul     t2, t0, t2
    srai    t2, t2, 11
    li      t3, 32768
    add     t2, t2, t3
    mul     t1, t1, t2
    srai    t1, t1, 10
    li      t2, 2097152
    add     t1, t1, t2                  /* inner */

    /* term_b = (inner * h2 + 8192) >> 14 */
    lbu     t2, 0(s1)
    lbu     t3, 1(s1)
    slli    t3, t3, 8
    or      t2, t2, t3
    slli    t2, t2, 16
    srai    t2, t2, 16                  /* h2 (i16) */
    mul     t1, t1, t2
    li      t2, 8192
    add     t1, t1, t2
    srai    t1, t1, 14                  /* term_b */

    mul     t0, t4, t1                  /* v = term_a * term_b */
    srai    t1, t0, 15
    mul     t1, t1, t1
    srai    t1, t1, 7
    lbu     t2, 25(s0)                  /* h1 = tp[25] (u8) */
    mul     t1, t1, t2
    srai    t1, t1, 4
    sub     t0, t0, t1

    /* clamp(v, 0, 419430400) >> 12 */
    bgez    t0, .Lbme_h_lo
    li      t0, 0
.Lbme_h_lo:
    li      t1, 419430400
    ble     t0, t1, .Lbme_h_hi
    mv      t0, t1
.Lbme_h_hi:
    srli    t0, t0, 12
    sw      t0, 8(s3)                   /* out->hum_q22_10 */

    li      a0, 1
    lw      ra, 140(sp)
    lw      s0, 136(sp)
    lw      s1, 132(sp)
    lw      s2, 128(sp)
    lw      s3, 124(sp)
    lw      s4, 120(sp)
    lw      s5, 116(sp)
    lw      s6, 112(sp)
    lw      s7, 108(sp)
    lw      s8, 104(sp)
    lw      s9, 100(sp)
    lw      s10, 96(sp)
    addi    sp, sp, 144
    ret
.Lbme_err:
    li      a0, 0
    ret
.size mc_sensor_decode_bme280, .-mc_sensor_decode_bme280

/* Internal: Sensirion CRC-8 (poly=0x31, init=0xFF) over 2 bytes (a0=b0, a1=b1) -> a0 */
.section .text.mc_sensor_sht, "ax", @progbits
.balign 4
.Lsht_crc2:
    li      t0, 0xFF
    xor     t0, t0, a0
    li      t1, 8
.Lsc_b0:
    andi    t2, t0, 0x80
    slli    t0, t0, 1
    beqz    t2, .Lsc_b0n
    xori    t0, t0, 0x31
.Lsc_b0n:
    andi    t0, t0, 0xFF
    addi    t1, t1, -1
    bnez    t1, .Lsc_b0

    xor     t0, t0, a1
    li      t1, 8
.Lsc_b1:
    andi    t2, t0, 0x80
    slli    t0, t0, 1
    beqz    t2, .Lsc_b1n
    xori    t0, t0, 0x31
.Lsc_b1n:
    andi    t0, t0, 0xFF
    addi    t1, t1, -1
    bnez    t1, .Lsc_b1
    mv      a0, t0
    ret

/* u32 mc_sensor_decode_sht3x_4x(const u8 *raw6, u32 is_sht4x, ShtReading *out) -> 1/0
 *   ShtReading (8B): +0 i32 temp_c_x100, +4 i32 hum_pct_x100 */
.globl mc_sensor_decode_sht3x_4x
.type mc_sensor_decode_sht3x_4x, @function
mc_sensor_decode_sht3x_4x:
    beqz    a0, .Lsht_fail
    beqz    a2, .Lsht_fail

    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    sw      s1, 4(sp)
    sw      s2, 0(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2

    lbu     a0, 0(s0)
    lbu     a1, 1(s0)
    call    .Lsht_crc2
    lbu     t0, 2(s0)
    bne     a0, t0, .Lsht_pop_fail

    lbu     a0, 3(s0)
    lbu     a1, 4(s0)
    call    .Lsht_crc2
    lbu     t0, 5(s0)
    bne     a0, t0, .Lsht_pop_fail

    /* raw_t = BE16(raw[0..1]); temp_c_x100 = -4500 + (17500 * raw_t) / 65535 */
    lbu     t0, 0(s0)
    lbu     t1, 1(s0)
    slli    t0, t0, 8
    or      t0, t0, t1
    li      t2, 17500
    mul     t0, t0, t2
    li      t3, 65535
    divu    t0, t0, t3
    li      t2, -4500
    add     t0, t0, t2
    sw      t0, 0(s2)

    /* raw_h = BE16(raw[3..4]) */
    lbu     t0, 3(s0)
    lbu     t1, 4(s0)
    slli    t0, t0, 8
    or      t0, t0, t1
    bnez    s1, .Lsht4x_hum
    /* SHT3x: 10000 * raw_h / 65535 */
    li      t2, 10000
    mul     t0, t0, t2
    divu    t0, t0, t3
    sw      t0, 4(s2)
    j       .Lsht_ok

.Lsht4x_hum:
    /* SHT4x: clamp(-600 + (12500 * raw_h) / 65535, 0, 10000) */
    li      t2, 12500
    mul     t0, t0, t2
    divu    t0, t0, t3
    addi    t0, t0, -600
    bgez    t0, .Lsht4_lo
    li      t0, 0
.Lsht4_lo:
    li      t2, 10000
    ble     t0, t2, .Lsht4_hi
    mv      t0, t2
.Lsht4_hi:
    sw      t0, 4(s2)

.Lsht_ok:
    li      a0, 1
    j       .Lsht_ret
.Lsht_pop_fail:
    li      a0, 0
.Lsht_ret:
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    lw      s1, 4(sp)
    lw      s2, 0(sp)
    addi    sp, sp, 16
    ret
.Lsht_fail:
    li      a0, 0
    ret
.size mc_sensor_decode_sht3x_4x, .-mc_sensor_decode_sht3x_4x

/* Internal: decode BCD byte a0 in [a1, a2] -> returns val in a0, a1=1(ok)/0(err) */
.section .text.mc_sensor_ds3231, "ax", @progbits
.balign 4
.Lbcd_dec:
    srli    t0, a0, 4
    andi    t1, a0, 0x0F
    li      t2, 10
    bgeu    t0, t2, .Lbcd_err
    bgeu    t1, t2, .Lbcd_err
    mul     t0, t0, t2
    add     t0, t0, t1
    bltu    t0, a1, .Lbcd_err
    bgtu    t0, a2, .Lbcd_err
    mv      a0, t0
    li      a1, 1
    ret
.Lbcd_err:
    li      a0, 0
    li      a1, 0
    ret

/* u32 mc_sensor_decode_ds3231(const u8 *cal7, u32 ctrl, u32 status, u32 *out_epoch) -> 1/0
 *   FIX #37: exact BCD UTC decoder matching firmware/fw-core/src/ds3231.rs */
.globl mc_sensor_decode_ds3231
.type mc_sensor_decode_ds3231, @function
mc_sensor_decode_ds3231:
    beqz    a0, .Lds_fail
    beqz    a3, .Lds_fail

    /* Check control/status flags: !EOSC, !OSF, reserved status bits == 0 */
    andi    t0, a1, 0x80
    bnez    t0, .Lds_fail
    andi    t0, a2, 0xF0                /* OSF (0x80) | STATUS_RESERVED (0x70) */
    bnez    t0, .Lds_fail

    /* Layout checks */
    lbu     t0, 0(a0)                   /* sec */
    lbu     t1, 1(a0)                   /* min */
    lbu     t2, 2(a0)                   /* hour */
    lbu     t3, 3(a0)                   /* wday */
    lbu     t4, 4(a0)                   /* day */
    lbu     t5, 5(a0)                   /* month */
    lbu     t6, 6(a0)                   /* year */

    or      a4, t0, t1
    or      a4, a4, t2
    andi    a4, a4, 0x80
    bnez    a4, .Lds_fail
    andi    a4, t3, 0xF8
    bnez    a4, .Lds_fail
    andi    a4, t4, 0xC0
    bnez    a4, .Lds_fail
    andi    a4, t5, 0xE0                /* century bit 0x80 | reserved 0x60 */
    bnez    a4, .Lds_fail
    beqz    t3, .Lds_fail               /* wday in 1..7 */
    li      a4, 7
    bgtu    t3, a4, .Lds_fail

    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    mv      s0, a0                      /* cal7 */
    mv      s1, a3                      /* out_epoch */

    /* Year (0..99) */
    lbu     a0, 6(s0)
    li      a1, 0
    li      a2, 99
    call    .Lbcd_dec
    beqz    a1, .Lds_pop_fail
    mv      s2, a0                      /* year */

    /* Month (1..12) */
    lbu     a0, 5(s0)
    li      a1, 1
    li      a2, 12
    call    .Lbcd_dec
    beqz    a1, .Lds_pop_fail
    mv      s3, a0                      /* month */

    /* Compute month_length (accounting for leap year: year % 4 == 0 in 2000..2099) */
    la      t0, .Lmonth_starts
    addi    t1, s3, -1
    slli    t1, t1, 2
    add     t1, t0, t1
    lw      t2, 0(t1)                   /* month_start */
    lw      t3, 4(t1)                   /* next_month_start */
    sub     a2, t3, t2                  /* month_len */
    andi    t4, s2, 3                   /* leap == (t4 == 0) */
    bnez    t4, .Lds_mlen_ok
    li      t5, 2
    bne     s3, t5, .Lds_mlen_ok
    addi    a2, a2, 1                   /* Feb has 29 days in leap year */
.Lds_mlen_ok:
    sw      t2, 0(sp)                   /* save month_start */

    /* Day (1..month_len) */
    lbu     a0, 4(s0)
    li      a1, 1
    call    .Lbcd_dec
    beqz    a1, .Lds_pop_fail
    mv      s4, a0                      /* day */

    /* Hour (24h or 12h AM/PM) */
    lbu     t0, 2(s0)
    andi    t1, t0, 0x40
    bnez    t1, .Lds_12h
    mv      a0, t0
    li      a1, 0
    li      a2, 23
    call    .Lbcd_dec
    beqz    a1, .Lds_pop_fail
    mv      s5, a0                      /* hour */
    j       .Lds_min
.Lds_12h:
    andi    a0, t0, 0x1F
    li      a1, 1
    li      a2, 12
    call    .Lbcd_dec
    beqz    a1, .Lds_pop_fail
    li      t1, 12
    remu    s5, a0, t1                  /* 12 -> 0 */
    lbu     t0, 2(s0)
    andi    t0, t0, 0x20                /* PM bit */
    beqz    t0, .Lds_min
    addi    s5, s5, 12

.Lds_min:
    lbu     a0, 1(s0)
    li      a1, 0
    li      a2, 59
    call    .Lbcd_dec
    beqz    a1, .Lds_pop_fail
    mv      s6, a0                      /* min */

    lbu     a0, 0(s0)
    li      a1, 0
    li      a2, 59
    call    .Lbcd_dec
    beqz    a1, .Lds_pop_fail           /* a0 = sec */

    /* days = year*365 + (year+3)/4 + month_start + (leap && month>2) + day - 1 */
    li      t0, 365
    mul     t0, s2, t0
    addi    t1, s2, 3
    srli    t1, t1, 2
    add     t0, t0, t1
    lw      t2, 0(sp)                   /* month_start */
    add     t0, t0, t2
    andi    t3, s2, 3
    bnez    t3, .Lds_noleap_add
    li      t4, 2
    bleu    s3, t4, .Lds_noleap_add
    addi    t0, t0, 1
.Lds_noleap_add:
    add     t0, t0, s4
    addi    t0, t0, -1                  /* days since 2000-01-01 */

    li      t1, DS3231_SECS_PER_DAY
    mul     t0, t0, t1
    li      t1, DS3231_EPOCH_2000
    add     t0, t0, t1
    li      t1, 3600
    mul     t2, s5, t1
    add     t0, t0, t2
    li      t1, 60
    mul     t2, s6, t1
    add     t0, t0, t2
    add     t0, t0, a0                  /* + sec */
    sw      t0, 0(s1)

    li      a0, 1
    j       .Lds_ret
.Lds_pop_fail:
    li      a0, 0
.Lds_ret:
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    lw      s3, 28(sp)
    lw      s4, 24(sp)
    lw      s5, 20(sp)
    lw      s6, 16(sp)
    addi    sp, sp, 48
    ret
.Lds_fail:
    li      a0, 0
    ret
.size mc_sensor_decode_ds3231, .-mc_sensor_decode_ds3231

/* u32 mc_sensor_eval_descriptor(const SensorFieldDesc *desc, const u8 *raw,
 *                               u32 raw_len, i32 *out_val) -> 1=ok, 0=err
 *   SensorFieldDesc (20B):
 *     +0 u8 addr, +1 u8 reg, +2 u8 len (1..4), +3 u8 flags (bit0=BE, bit1=signed, bit2=PEC)
 *     +4 i32 mul_num, +8 i32 mul_den, +12 i32 offset, +16 u8 lpp_type
 *   Computes: (raw_val * mul_num) / mul_den + offset (64-bit intermediate). */
.section .text.mc_sensor_eval_descriptor, "ax", @progbits
.balign 4
.globl mc_sensor_eval_descriptor
.type mc_sensor_eval_descriptor, @function
mc_sensor_eval_descriptor:
    beqz    a0, .Lsed_fail
    beqz    a1, .Lsed_fail
    beqz    a3, .Lsed_fail

    lbu     t0, 2(a0)                   /* len (1..4) */
    beqz    t0, .Lsed_fail
    li      t1, 4
    bgtu    t0, t1, .Lsed_fail
    lw      t2, 8(a0)                   /* mul_den */
    beqz    t2, .Lsed_fail

    lbu     t3, 3(a0)                   /* flags */
    andi    t4, t3, 4                   /* PEC bit */
    beqz    t4, .Lsed_no_pec
    addi    t5, t0, 1
    bltu    a2, t5, .Lsed_fail

    /* SMBus PEC CRC-8 (poly 0x07, init 0) over [addr<<1, reg, (addr<<1)|1, raw[0..len]] */
    li      t5, 0                       /* crc */
    lbu     t6, 0(a0)                   /* addr */
    slli    t6, t6, 1
    /* Feed byte t6 */
    xor     t5, t5, t6
    li      a4, 8
.Lpec_0:
    andi    a5, t5, 0x80
    slli    t5, t5, 1
    beqz    a5, .Lpec_0n
    xori    t5, t5, 0x07
.Lpec_0n:
    andi    t5, t5, 0xFF
    addi    a4, a4, -1
    bnez    a4, .Lpec_0

    lbu     a6, 1(a0)                   /* reg */
    xor     t5, t5, a6
    li      a4, 8
.Lpec_1:
    andi    a5, t5, 0x80
    slli    t5, t5, 1
    beqz    a5, .Lpec_1n
    xori    t5, t5, 0x07
.Lpec_1n:
    andi    t5, t5, 0xFF
    addi    a4, a4, -1
    bnez    a4, .Lpec_1

    ori     t6, t6, 1                   /* (addr<<1)|1 */
    xor     t5, t5, t6
    li      a4, 8
.Lpec_2:
    andi    a5, t5, 0x80
    slli    t5, t5, 1
    beqz    a5, .Lpec_2n
    xori    t5, t5, 0x07
.Lpec_2n:
    andi    t5, t5, 0xFF
    addi    a4, a4, -1
    bnez    a4, .Lpec_2

    li      a6, 0
.Lpec_data:
    bgeu    a6, t0, .Lpec_chk
    add     a7, a1, a6
    lbu     a7, 0(a7)
    xor     t5, t5, a7
    li      a4, 8
.Lpec_d:
    andi    a5, t5, 0x80
    slli    t5, t5, 1
    beqz    a5, .Lpec_dn
    xori    t5, t5, 0x07
.Lpec_dn:
    andi    t5, t5, 0xFF
    addi    a4, a4, -1
    bnez    a4, .Lpec_d
    addi    a6, a6, 1
    j       .Lpec_data

.Lpec_chk:
    add     a7, a1, t0
    lbu     a7, 0(a7)
    bne     t5, a7, .Lsed_fail
    j       .Lsed_unpack

.Lsed_no_pec:
    bltu    a2, t0, .Lsed_fail

.Lsed_unpack:
    /* Unpack t0 bytes into t5 (u32) according to big_endian (bit 0) */
    li      t5, 0
    andi    t4, t3, 1
    bnez    t4, .Lsed_be
    /* Little-endian */
    mv      t6, t0
.Lsed_le_lp:
    addi    t6, t6, -1
    add     a4, a1, t6
    lbu     a4, 0(a4)
    slli    t5, t5, 8
    or      t5, t5, a4
    bnez    t6, .Lsed_le_lp
    j       .Lsed_sign
.Lsed_be:
    li      t6, 0
.Lsed_be_lp:
    add     a4, a1, t6
    lbu     a4, 0(a4)
    slli    t5, t5, 8
    or      t5, t5, a4
    addi    t6, t6, 1
    bltu    t6, t0, .Lsed_be_lp

.Lsed_sign:
    /* Sign-extend if signed (bit 1) -> 64-bit (t5:t6) */
    li      t6, 0
    andi    t4, t3, 2
    beqz    t4, .Lsed_eval
    li      a4, 4
    sub     a4, a4, t0
    slli    a4, a4, 3                   /* shift = (4 - len) * 8 */
    sll     t5, t5, a4
    sra     t5, t5, a4
    srai    t6, t5, 31

.Lsed_eval:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    mv      s0, a0                      /* desc */
    mv      s1, a3                      /* out_val */

    mv      a0, t5
    mv      a1, t6
    lw      a2, 4(s0)                   /* mul_num */
    srai    a3, a2, 31
    call    .Lmul64
    lw      a2, 8(s0)                   /* mul_den */
    srai    a3, a2, 31
    call    mc_sgu_div64_s
    lw      t0, 12(s0)                  /* offset */
    add     a0, a0, t0
    sw      a0, 0(s1)

    li      a0, 1
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    addi    sp, sp, 32
    ret
.Lsed_fail:
    li      a0, 0
    ret
.size mc_sensor_eval_descriptor, .-mc_sensor_eval_descriptor
