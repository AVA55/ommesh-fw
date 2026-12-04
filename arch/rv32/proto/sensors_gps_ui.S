/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — CayenneLPP, I2C Sensor Decoders,
 * Coherent GPS NMEA Parser (#48) & Role-Split Russian UI (5x7 ASCII+Cyrillic)
 * Exports:
 *   mc_lpp_add_temp / hum / baro / volt / curr / power / gps
 *   mc_sensor_ina219_config / mc_sensor_decode_ina219
 *   mc_sensor_ina226_config / mc_sensor_decode_ina226 (#42/#43/#34)
 *   mc_sensor_decode_bme280
 *   mc_sensor_decode_sht3x_4x
 *   mc_sensor_decode_ds3231 (#37)
 *   mc_sensor_eval_descriptor
 *   mc_gps_parse_nmea (#48)
 *   mc_ui_btn_event / mc_ui_render
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

.equ INA219_CFG_12BIT,          0x399F
.equ INA226_CFG_TRIGGERED,      0x4523
.equ INA226_DIE_ID_0,           0x2260
.equ INA226_DIE_ID_1,           0x2261

.equ DS3231_EPOCH_2000,         946684800
.equ DS3231_SECS_PER_DAY,       86400

/* GpsState layout (32 bytes):
 *   +0:  i32 lat_udeg
 *   +4:  i32 lon_udeg
 *   +8:  i32 alt_mm
 *   +12: u32 utc_epoch
 *   +16: u32 utc_at_ms
 *   +20: u32 fix_at_ms
 *   +24: u8  valid
 *   +25: u8  satellites
 *   +26: u8  utc_valid
 *   +27: u8  last_type (1=RMC, 2=GGA)
 *   +28: u32 rmc_count
 */
.equ GPS_LAT,                   0
.equ GPS_LON,                   4
.equ GPS_ALT,                   8
.equ GPS_UTC_EPOCH,             12
.equ GPS_UTC_AT_MS,             16
.equ GPS_FIX_AT_MS,             20
.equ GPS_VALID,                 24
.equ GPS_SATS,                  25
.equ GPS_UTC_VALID,             26
.equ GPS_LAST_TYPE,             27
.equ GPS_RMC_CNT,               28
.equ GPS_FRESH_MS,              5000

/* UiState layout (32 bytes):
 *   +0:  u32 down_at_ms
 *   +4:  u32 last_up_ms
 *   +8:  u32 lit_until_ms
 *   +12: u32 screen_timeout_ms (0 -> 60000)
 *   +16: u8  is_down
 *   +17: u8  long_sent
 *   +18: u8  clicks
 *   +19: u8  waking
 *   +20: u8  screen_mode (0=auto, 1=manual, 2=off)
 *   +21: u8  page_idx
 *   +22: u8  page_count (0 -> 4)
 *   +23: u8  role (1=Companion, 2=Repeater)
 *   +24: u32 last_now_ms
 *   +28: u32 reserved
 */
.equ UI_DOWN_AT,                0
.equ UI_LAST_UP,                4
.equ UI_LIT_UNTIL,              8
.equ UI_TIMEOUT,                12
.equ UI_IS_DOWN,                16
.equ UI_LONG_SENT,              17
.equ UI_CLICKS,                 18
.equ UI_WAKING,                 19
.equ UI_SCREEN_MODE,            20
.equ UI_PAGE_IDX,               21
.equ UI_PAGE_CNT,               22
.equ UI_ROLE,                   23
.equ UI_LAST_NOW,               24
.equ UI_MULTI_CLICK_MS,         280
.equ UI_LONG_PRESS_MS,          1000
.equ UI_DEF_TIMEOUT_MS,         60000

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
.Ldiv64_s:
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
    call    .Ldiv64_s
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
    call    .Ldiv64_s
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

/* ============================================================================
 * 4. Coherent GPS NMEA Parser (mc_gps_parse_nmea) — FIX #48
 *    Verifies *XX XOR checksum; parses $GxRMC & $GxGGA.
 *    UTC epoch is updated ONLY from a valid complete RMC (never stitches GGA!).
 * ============================================================================ */
.section .text.mc_gps_parse_nmea, "ax", @progbits
.balign 4

/* Internal: hex char a0 -> 0..15 or -1 */
.Lgps_hex1:
    li      t0, '0'
    bltu    a0, t0, .Lgh_err
    li      t0, '9'
    bleu    a0, t0, .Lgh_dig
    li      t0, 'A'
    bltu    a0, t0, .Lgh_err
    li      t0, 'F'
    bleu    a0, t0, .Lgh_up
    li      t0, 'a'
    bltu    a0, t0, .Lgh_err
    li      t0, 'f'
    bgtu    a0, t0, .Lgh_err
    addi    a0, a0, -('a' - 10)
    ret
.Lgh_dig:
    addi    a0, a0, -'0'
    ret
.Lgh_up:
    addi    a0, a0, -('A' - 10)
    ret
.Lgh_err:
    li      a0, -1
    ret

/* Internal: parse unsigned decimal with `scale` fractional digits into 64-bit (a0:a1),
 *   args: a0=ptr, a1=len, a2=scale -> returns a0=lo, a1=hi, a2=ok(1/0), a3=neg(0/1) */
.Lgps_parse_num:
    beqz    a1, .Lgpn_err
    li      t6, 0                       /* neg */
    lbu     t0, 0(a0)
    li      t1, '-'
    bne     t0, t1, .Lgpn_int
    li      t6, 1
    addi    a0, a0, 1
    addi    a1, a1, -1
    beqz    a1, .Lgpn_err
.Lgpn_int:
    li      t0, 0                       /* lo */
    li      t1, 0                       /* hi */
    li      t2, 0                       /* int digits seen */
    li      t5, 10
.Lgpn_i_lp:
    beqz    a1, .Lgpn_frac_pad
    lbu     t3, 0(a0)
    li      t4, '.'
    beq     t3, t4, .Lgpn_dot
    addi    t3, t3, -'0'
    bgeu    t3, t5, .Lgpn_err
    /* (t0:t1) = (t0:t1) * 10 + t3 */
    mul     a4, t0, t5
    mulhu   a5, t0, t5
    mul     a6, t1, t5
    add     t1, a5, a6
    add     t0, a4, t3
    sltu    a4, t0, a4
    add     t1, t1, a4
    li      t2, 1
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Lgpn_i_lp

.Lgpn_dot:
    beqz    t2, .Lgpn_err
    addi    a0, a0, 1
    addi    a1, a1, -1
.Lgpn_f_lp:
    beqz    a1, .Lgpn_frac_pad
    lbu     t3, 0(a0)
    addi    t3, t3, -'0'
    bgeu    t3, t5, .Lgpn_err
    beqz    a2, .Lgpn_f_skip
    mul     a4, t0, t5
    mulhu   a5, t0, t5
    mul     a6, t1, t5
    add     t1, a5, a6
    add     t0, a4, t3
    sltu    a4, t0, a4
    add     t1, t1, a4
    addi    a2, a2, -1
.Lgpn_f_skip:
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Lgpn_f_lp

.Lgpn_frac_pad:
    beqz    t2, .Lgpn_err
.Lgpn_pad_lp:
    beqz    a2, .Lgpn_ok
    mul     a4, t0, t5
    mulhu   a5, t0, t5
    mul     a6, t1, t5
    add     t1, a5, a6
    mv      t0, a4
    addi    a2, a2, -1
    j       .Lgpn_pad_lp

.Lgpn_ok:
    mv      a0, t0
    mv      a1, t1
    li      a2, 1
    mv      a3, t6
    ret
.Lgpn_err:
    li      a0, 0
    li      a1, 0
    li      a2, 0
    li      a3, 0
    ret

/* Internal: parse NMEA ddmm.mmmm (a0=ptr, a1=len) -> a0=udeg (signed), a1=ok(1/0) */
.Lgps_parse_deg:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    li      a2, 6                       /* scale = 10^6 */
    call    .Lgps_parse_num
    beqz    a2, .Lgpd_err
    bnez    a3, .Lgpd_err               /* NMEA lat/lon magnitude is non-negative */
    /* v = (a0:a1); deg = v / 100_000_000, min = v % 100_000_000 */
    sw      a0, 0(sp)
    sw      a1, 4(sp)
    li      a2, 100000000
    li      a3, 0
    call    .Ldiv64_s                   /* a0 = deg */
    li      t0, 180
    bgtu    a0, t0, .Lgpd_err
    sw      a0, 8(sp)                   /* save deg */
    /* rem = v - deg * 100_000_000 */
    li      a2, 100000000
    mul     t1, a0, a2                  /* lo */
    lw      t2, 0(sp)
    sub     t2, t2, t1                  /* min_x1e6 (< 10^8, fits in u32!) */
    li      t0, 60000000
    bgeu    t2, t0, .Lgpd_err
    li      t0, 60
    divu    t2, t2, t0                  /* min_udeg */
    lw      t0, 8(sp)                   /* deg */
    li      t1, 1000000
    mul     t0, t0, t1
    add     a0, t0, t2
    li      a1, 1
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
.Lgpd_err:
    li      a0, 0
    li      a1, 0
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Internal: parse coherent RMC UTC from f[0]=time (a0,a1) & f[8]=ddmmyy (a2,a3)
 *   Returns a0=epoch, a1=1(ok)/0(err). Rejects ss==60 and invalid dates (e.g. Apr 31)! */
.Lgps_rmc_utc:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)

    /* Validate time: >= 6 chars, first 6 digits, optional '.' + >=1 digits */
    li      t0, 6
    bltu    a1, t0, .Lgru_err
    bne     a3, t0, .Lgru_err           /* date must be exactly 6 chars ddmmyy */

    mv      s0, a0                      /* time ptr */
    mv      s1, a1                      /* time len */
    mv      s2, a2                      /* date ptr */

    /* Check first 6 chars of time are ASCII digits */
    li      t1, 0
    li      t2, 10
.Lgru_chk_t:
    add     t3, s0, t1
    lbu     t3, 0(t3)
    addi    t3, t3, -'0'
    bgeu    t3, t2, .Lgru_err
    addi    t1, t1, 1
    bltu    t1, t0, .Lgru_chk_t

    /* If time_len > 6: must be '.' followed by 1+ ASCII digits */
    beq     s1, t0, .Lgru_chk_d
    lbu     t3, 6(s0)
    li      t4, '.'
    bne     t3, t4, .Lgru_err
    li      t4, 7
    bleu    s1, t4, .Lgru_err           /* '.' with no fractional digits */
.Lgru_chk_tf:
    add     t3, s0, t4
    lbu     t3, 0(t3)
    addi    t3, t3, -'0'
    bgeu    t3, t2, .Lgru_err
    addi    t4, t4, 1
    bltu    t4, s1, .Lgru_chk_tf

.Lgru_chk_d:
    /* Check all 6 chars of date are ASCII digits */
    li      t1, 0
.Lgru_d_lp:
    add     t3, s2, t1
    lbu     t3, 0(t3)
    addi    t3, t3, -'0'
    bgeu    t3, t2, .Lgru_err
    addi    t1, t1, 1
    bltu    t1, t0, .Lgru_d_lp

    /* Decode hh, mm, ss */
    lbu     t0, 0(s0)
    addi    t0, t0, -'0'
    mul     t0, t0, t2
    lbu     t1, 1(s0)
    addi    t1, t1, -'0'
    add     t0, t0, t1                  /* hh */
    li      t3, 24
    bgeu    t0, t3, .Lgru_err

    lbu     t1, 2(s0)
    addi    t1, t1, -'0'
    mul     t1, t1, t2
    lbu     t3, 3(s0)
    addi    t3, t3, -'0'
    add     t1, t1, t3                  /* mm */
    li      t3, 60
    bgeu    t1, t3, .Lgru_err

    lbu     t4, 4(s0)
    addi    t4, t4, -'0'
    mul     t4, t4, t2
    lbu     t5, 5(s0)
    addi    t5, t5, -'0'
    add     t4, t4, t5                  /* ss */
    bgeu    t4, t3, .Lgru_err           /* reject ss >= 60 (incl. leap 60) */

    li      t3, 3600
    mul     s3, t0, t3
    li      t3, 60
    mul     t1, t1, t3
    add     s3, s3, t1
    add     s3, s3, t4                  /* s3 = time_of_day seconds */

    /* Decode dd, mo, yy (2000 + yy) */
    lbu     t0, 0(s2)
    addi    t0, t0, -'0'
    mul     t0, t0, t2
    lbu     t1, 1(s2)
    addi    t1, t1, -'0'
    add     t0, t0, t1                  /* dd */

    lbu     t1, 2(s2)
    addi    t1, t1, -'0'
    mul     t1, t1, t2
    lbu     t3, 3(s2)
    addi    t3, t3, -'0'
    add     t1, t1, t3                  /* mo */

    lbu     t4, 4(s2)
    addi    t4, t4, -'0'
    mul     t4, t4, t2
    lbu     t5, 5(s2)
    addi    t5, t5, -'0'
    add     t4, t4, t5                  /* yy (0..99) */

    beqz    t1, .Lgru_err
    li      t3, 12
    bgtu    t1, t3, .Lgru_err
    beqz    t0, .Lgru_err

    /* Exact month length check (rejects Apr 31, Feb 29 non-leap, etc.) */
    la      t5, .Lmonth_starts
    addi    t6, t1, -1
    slli    t6, t6, 2
    add     t6, t5, t6
    lw      a4, 0(t6)                   /* month_start */
    lw      a5, 4(t6)
    sub     a5, a5, a4                  /* month_len */
    andi    a6, t4, 3                   /* leap == (a6 == 0) in 2000..2099 */
    bnez    a6, .Lgru_ml_ok
    li      a7, 2
    bne     t1, a7, .Lgru_ml_ok
    addi    a5, a5, 1
.Lgru_ml_ok:
    bgtu    t0, a5, .Lgru_err

    /* days since 2000-01-01 = yy*365 + (yy+3)/4 + month_start + (leap && mo>2) + dd - 1 */
    li      t5, 365
    mul     t5, t4, t5
    addi    t6, t4, 3
    srli    t6, t6, 2
    add     t5, t5, t6
    add     t5, t5, a4
    bnez    a6, .Lgru_nl
    li      a7, 2
    bleu    t1, a7, .Lgru_nl
    addi    t5, t5, 1
.Lgru_nl:
    add     t5, t5, t0
    addi    t5, t5, -1
    li      t6, DS3231_SECS_PER_DAY
    mul     t5, t5, t6
    li      t6, DS3231_EPOCH_2000
    add     t5, t5, t6
    add     a0, t5, s3                  /* final UTC epoch */
    li      a1, 1
    j       .Lgru_ret

.Lgru_err:
    li      a0, 0
    li      a1, 0
.Lgru_ret:
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    lw      s3, 28(sp)
    lw      s4, 24(sp)
    addi    sp, sp, 48
    ret

/* u32 mc_gps_parse_nmea(GpsState *g, const u8 *line, u32 len, u32 now_ms) -> 1=updated, 0=ignored */
.globl mc_gps_parse_nmea
.type mc_gps_parse_nmea, @function
mc_gps_parse_nmea:
    beqz    a0, .Lgps_zero
    beqz    a1, .Lgps_zero
    li      t0, 10
    bltu    a2, t0, .Lgps_zero

    /* Strip trailing CR/LF */
.Lgps_trim:
    beqz    a2, .Lgps_zero
    add     t0, a1, a2
    lbu     t1, -1(t0)
    li      t2, '\r'
    beq     t1, t2, .Lgps_tdec
    li      t2, '\n'
    bne     t1, t2, .Lgps_chk_start
.Lgps_tdec:
    addi    a2, a2, -1
    j       .Lgps_trim

.Lgps_chk_start:
    /* Must start with '$' and have '*' at len - 3 */
    lbu     t0, 0(a1)
    li      t1, '$'
    bne     t0, t1, .Lgps_zero
    li      t0, 9
    bltu    a2, t0, .Lgps_zero
    addi    t2, a2, -3                  /* star index */
    add     t3, a1, t2
    lbu     t4, 0(t3)
    li      t5, '*'
    bne     t4, t5, .Lgps_zero

    /* Stack (192B):
     *   0..63:   field_ptr[16] (16 x u32)
     *   64..127: field_len[16] (16 x u32)
     *   144..191: saved ra, s0..s6
     */
    addi    sp, sp, -192
    sw      ra, 188(sp)
    sw      s0, 184(sp)
    sw      s1, 180(sp)
    sw      s2, 176(sp)
    sw      s3, 172(sp)
    sw      s4, 168(sp)
    sw      s5, 164(sp)
    sw      s6, 160(sp)

    mv      s0, a0                      /* GpsState *g */
    mv      s1, a1                      /* line */
    mv      s2, t2                      /* star_idx */
    mv      s3, a3                      /* now_ms */

    /* Verify XOR checksum over line[1..star_idx] vs hex(line[star+1..star+2]) */
    add     t3, s1, s2
    lbu     a0, 1(t3)
    call    .Lgps_hex1
    bltz    a0, .Lgps_pop0
    slli    s4, a0, 4
    add     t3, s1, s2
    lbu     a0, 2(t3)
    call    .Lgps_hex1
    bltz    a0, .Lgps_pop0
    or      s4, s4, a0                  /* expected checksum */

    li      t0, 0                       /* xor sum */
    li      t1, 1                       /* idx = 1..star_idx-1 */
.Lgps_xor:
    bgeu    t1, s2, .Lgps_xor_done
    add     t2, s1, t1
    lbu     t2, 0(t2)
    xor     t0, t0, t2
    addi    t1, t1, 1
    j       .Lgps_xor
.Lgps_xor_done:
    bne     t0, s4, .Lgps_pop0

    /* Split body line[1..star_idx] on ',' into up to 16 fields (field[0] = ID, f[1..] = data) */
    li      t0, 0
.Lgps_ztab:
    slli    t1, t0, 2
    add     t2, sp, t1
    sw      zero, 0(t2)
    sw      zero, 64(t2)
    addi    t0, t0, 1
    li      t1, 16
    bltu    t0, t1, .Lgps_ztab

    li      t0, 0                       /* field idx */
    addi    t1, s1, 1                   /* field start ptr */
    add     t2, s1, s2                  /* body end ptr */
    mv      t3, t1                      /* scan ptr */
.Lgps_split:
    li      t4, 16
    bgeu    t0, t4, .Lgps_split_done
    bgeu    t3, t2, .Lgps_emit_last
    lbu     t5, 0(t3)
    li      t6, ','
    bne     t5, t6, .Lgps_sp_adv
    slli    t4, t0, 2
    add     t5, sp, t4
    sw      t1, 0(t5)
    sub     t6, t3, t1
    sw      t6, 64(t5)
    addi    t0, t0, 1
    addi    t1, t3, 1
.Lgps_sp_adv:
    addi    t3, t3, 1
    j       .Lgps_split
.Lgps_emit_last:
    slli    t4, t0, 2
    add     t5, sp, t4
    sw      t1, 0(t5)
    sub     t6, t3, t1
    sw      t6, 64(t5)
.Lgps_split_done:

    /* Identify sentence type from field[0] (must be 5 chars: 2-char talker + RMC/GGA) */
    lw      t0, 0(sp)                   /* id ptr */
    lw      t1, 64(sp)                  /* id len */
    li      t2, 5
    bne     t1, t2, .Lgps_pop0

    lbu     t3, 2(t0)
    lbu     t4, 3(t0)
    lbu     t5, 4(t0)
    li      t6, 'R'
    bne     t3, t6, .Lgps_chk_gga
    li      t6, 'M'
    bne     t4, t6, .Lgps_pop0
    li      t6, 'C'
    bne     t5, t6, .Lgps_pop0
    j       .Lgps_do_rmc

.Lgps_chk_gga:
    li      t6, 'G'
    bne     t3, t6, .Lgps_pop0
    bne     t4, t6, .Lgps_pop0
    li      t6, 'A'
    bne     t5, t6, .Lgps_pop0
    j       .Lgps_do_gga

/* --- RMC: f[1]=time, f[2]=status, f[3]=lat, f[4]=N/S, f[5]=lon, f[6]=E/W, f[9]=date --- */
.Lgps_do_rmc:
    li      t0, 1
    sb      t0, GPS_LAST_TYPE(s0)
    /* status = (f[2] == "A") */
    lw      t0, 8(sp)
    lw      t1, 72(sp)
    li      s4, 0                       /* valid = 0 */
    li      t2, 1
    bne     t1, t2, .Lgps_rmc_st
    lbu     t3, 0(t0)
    li      t2, 'A'
    bne     t3, t2, .Lgps_rmc_st
    li      s4, 1
.Lgps_rmc_st:
    sb      s4, GPS_VALID(s0)

    /* Parse lat/lon (f[3], f[4], f[5], f[6]) */
    lw      a0, 12(sp)
    lw      a1, 76(sp)
    call    .Lgps_parse_deg
    beqz    a1, .Lgps_rmc_utc_chk
    mv      s5, a0                      /* lat */
    lw      a0, 20(sp)
    lw      a1, 84(sp)
    call    .Lgps_parse_deg
    beqz    a1, .Lgps_rmc_utc_chk
    mv      s6, a0                      /* lon */
    /* Apply S / W signs */
    lw      t0, 16(sp)
    lw      t1, 80(sp)
    beqz    t1, .Lgps_rmc_ew
    lbu     t2, 0(t0)
    li      t3, 'S'
    bne     t2, t3, .Lgps_rmc_ew
    neg     s5, s5
.Lgps_rmc_ew:
    lw      t0, 24(sp)
    lw      t1, 88(sp)
    beqz    t1, .Lgps_rmc_stpos
    lbu     t2, 0(t0)
    li      t3, 'W'
    bne     t2, t3, .Lgps_rmc_stpos
    neg     s6, s6
.Lgps_rmc_stpos:
    sw      s5, GPS_LAT(s0)
    sw      s6, GPS_LON(s0)
    sw      s3, GPS_FIX_AT_MS(s0)

.Lgps_rmc_utc_chk:
    /* FIX #48: Coherent UTC ONLY when RMC is valid ('A') AND both time & date valid! */
    beqz    s4, .Lgps_rmc_no_utc
    lw      a0, 4(sp)                   /* f[1] time */
    lw      a1, 68(sp)
    lw      a2, 36(sp)                  /* f[9] date */
    lw      a3, 100(sp)
    call    .Lgps_rmc_utc
    beqz    a1, .Lgps_rmc_no_utc
    sw      a0, GPS_UTC_EPOCH(s0)
    sw      s3, GPS_UTC_AT_MS(s0)
    li      t0, 1
    sb      t0, GPS_UTC_VALID(s0)
    lw      t0, GPS_RMC_CNT(s0)
    addi    t0, t0, 1
    sw      t0, GPS_RMC_CNT(s0)
    li      a0, 1
    j       .Lgps_ret

.Lgps_rmc_no_utc:
    sb      zero, GPS_UTC_VALID(s0)
    li      a0, 1
    j       .Lgps_ret

/* --- GGA: f[2]=lat, f[3]=N/S, f[4]=lon, f[5]=E/W, f[6]=qual, f[7]=sats, f[9]=alt --- */
.Lgps_do_gga:
    li      t0, 2
    sb      t0, GPS_LAST_TYPE(s0)

    /* valid = f[6][0] in '1'..'5' */
    lw      t0, 24(sp)
    lw      t1, 88(sp)
    li      s4, 0
    beqz    t1, .Lgps_gga_v
    lbu     t2, 0(t0)
    li      t3, '1'
    bltu    t2, t3, .Lgps_gga_v
    li      t3, '5'
    bgtu    t2, t3, .Lgps_gga_v
    li      s4, 1
.Lgps_gga_v:
    sb      s4, GPS_VALID(s0)

    /* Parse lat/lon (f[2], f[3], f[4], f[5]) */
    lw      a0, 8(sp)
    lw      a1, 72(sp)
    call    .Lgps_parse_deg
    beqz    a1, .Lgps_gga_sats
    mv      s5, a0
    lw      a0, 16(sp)
    lw      a1, 80(sp)
    call    .Lgps_parse_deg
    beqz    a1, .Lgps_gga_sats
    mv      s6, a0
    lw      t0, 12(sp)
    lw      t1, 76(sp)
    beqz    t1, .Lgps_gga_ew
    lbu     t2, 0(t0)
    li      t3, 'S'
    bne     t2, t3, .Lgps_gga_ew
    neg     s5, s5
.Lgps_gga_ew:
    lw      t0, 20(sp)
    lw      t1, 84(sp)
    beqz    t1, .Lgps_gga_stpos
    lbu     t2, 0(t0)
    li      t3, 'W'
    bne     t2, t3, .Lgps_gga_stpos
    neg     s6, s6
.Lgps_gga_stpos:
    sw      s5, GPS_LAT(s0)
    sw      s6, GPS_LON(s0)
    sw      s3, GPS_FIX_AT_MS(s0)

.Lgps_gga_sats:
    /* Satellites f[7] */
    lw      a0, 28(sp)
    lw      a1, 92(sp)
    li      a2, 0
    call    .Lgps_parse_num
    beqz    a2, .Lgps_gga_alt
    li      t0, 255
    bleu    a0, t0, .Lgps_sat_ok
    mv      a0, t0
.Lgps_sat_ok:
    sb      a0, GPS_SATS(s0)

.Lgps_gga_alt:
    /* Altitude f[9] in mm (scale=3) */
    lw      a0, 36(sp)
    lw      a1, 100(sp)
    li      a2, 3
    call    .Lgps_parse_num
    beqz    a2, .Lgps_gga_utc
    beqz    a3, .Lgps_alt_st
    neg     a0, a0
.Lgps_alt_st:
    sw      a0, GPS_ALT(s0)

.Lgps_gga_utc:
    /* FIX #48: GGA NEVER updates utc_epoch or utc_at_ms!
     * Expire utc_valid if last valid RMC is older than GPS_FRESH_MS (5000 ms). */
    lbu     t0, GPS_UTC_VALID(s0)
    beqz    t0, .Lgps_gga_done
    lw      t1, GPS_UTC_AT_MS(s0)
    sub     t2, s3, t1
    li      t3, GPS_FRESH_MS
    bleu    t2, t3, .Lgps_gga_done
    sb      zero, GPS_UTC_VALID(s0)
.Lgps_gga_done:
    li      a0, 1
    j       .Lgps_ret

.Lgps_pop0:
    li      a0, 0
.Lgps_ret:
    lw      ra, 188(sp)
    lw      s0, 184(sp)
    lw      s1, 180(sp)
    lw      s2, 176(sp)
    lw      s3, 172(sp)
    lw      s4, 168(sp)
    lw      s5, 164(sp)
    lw      s6, 160(sp)
    addi    sp, sp, 192
    ret
.Lgps_zero:
    li      a0, 0
    ret
.size mc_gps_parse_nmea, .-mc_gps_parse_nmea

/* ============================================================================
 * 5. Role-Split Russian UI: mc_ui_btn_event & mc_ui_render
 * ============================================================================ */

/* u32 mc_ui_btn_event(UiState *ui, u32 down, u32 now_ms) -> intent (0=None,1=Next,2=Back,3=Act) */
.section .text.mc_ui_btn_event, "ax", @progbits
.balign 4
.globl mc_ui_btn_event
.type mc_ui_btn_event, @function
mc_ui_btn_event:
    beqz    a0, .Lube_none
    sw      a2, UI_LAST_NOW(a0)

    lw      t5, UI_TIMEOUT(a0)
    bnez    t5, .Lube_to_ok
    li      t5, UI_DEF_TIMEOUT_MS
.Lube_to_ok:
    lbu     t6, UI_PAGE_CNT(a0)
    bnez    t6, .Lube_pc_ok
    li      t6, 4
.Lube_pc_ok:

    lbu     t0, UI_IS_DOWN(a0)
    beqz    a1, .Lube_up

    /* Button is DOWN */
    bnez    t0, .Lube_held
    /* Transition UP -> DOWN */
    li      t1, 1
    sb      t1, UI_IS_DOWN(a0)
    sw      a2, UI_DOWN_AT(a0)
    /* Check if waking a dark auto screen */
    lbu     t2, UI_SCREEN_MODE(a0)
    bnez    t2, .Lube_wake_upd
    lw      t3, UI_LIT_UNTIL(a0)
    beqz    t3, .Lube_wake_upd          /* initial state lit */
    bltu    a2, t3, .Lube_wake_upd      /* already lit */
    sb      t1, UI_WAKING(a0)
.Lube_wake_upd:
    add     t3, a2, t5
    sw      t3, UI_LIT_UNTIL(a0)
    li      a0, 0
    ret

.Lube_held:
    lbu     t1, UI_LONG_SENT(a0)
    bnez    t1, .Lube_none
    lw      t2, UI_DOWN_AT(a0)
    sub     t3, a2, t2
    li      t4, UI_LONG_PRESS_MS
    bltu    t3, t4, .Lube_none
    li      t1, 1
    sb      t1, UI_LONG_SENT(a0)
    sb      zero, UI_CLICKS(a0)
    add     t3, a2, t5
    sw      t3, UI_LIT_UNTIL(a0)
    li      t1, 3                       /* ACT */
    j       .Lube_dispatch

.Lube_up:
    beqz    t0, .Lube_idle
    /* Transition DOWN -> UP */
    sb      zero, UI_IS_DOWN(a0)
    lbu     t1, UI_LONG_SENT(a0)
    beqz    t1, .Lube_click
    sb      zero, UI_LONG_SENT(a0)
    li      a0, 0
    ret

.Lube_click:
    lbu     t1, UI_CLICKS(a0)
    addi    t1, t1, 1
    sb      t1, UI_CLICKS(a0)
    sw      a2, UI_LAST_UP(a0)
    li      t2, 2
    bltu    t1, t2, .Lube_none
    sb      zero, UI_CLICKS(a0)
    add     t3, a2, t5
    sw      t3, UI_LIT_UNTIL(a0)
    li      t1, 2                       /* BACK (double click) */
    j       .Lube_dispatch

.Lube_idle:
    lbu     t1, UI_CLICKS(a0)
    li      t2, 1
    bne     t1, t2, .Lube_none
    lw      t2, UI_LAST_UP(a0)
    sub     t3, a2, t2
    li      t4, UI_MULTI_CLICK_MS
    bleu    t3, t4, .Lube_none
    sb      zero, UI_CLICKS(a0)
    add     t3, a2, t5
    sw      t3, UI_LIT_UNTIL(a0)
    li      t1, 1                       /* NEXT (single click) */

.Lube_dispatch:
    /* If this press woke a dark screen, absorb intent (matches nav.rs!) */
    lbu     t2, UI_WAKING(a0)
    beqz    t2, .Lube_apply
    sb      zero, UI_WAKING(a0)
    li      a0, 0
    ret

.Lube_apply:
    lbu     t2, UI_PAGE_IDX(a0)
    li      t3, 1
    beq     t1, t3, .Lube_next
    li      t3, 2
    beq     t1, t3, .Lube_back
    /* ACT (3): return 3 */
    mv      a0, t1
    ret
.Lube_next:
    addi    t2, t2, 1
    remu    t2, t2, t6
    sb      t2, UI_PAGE_IDX(a0)
    mv      a0, t1
    ret
.Lube_back:
    add     t2, t2, t6
    addi    t2, t2, -1
    remu    t2, t2, t6
    sb      t2, UI_PAGE_IDX(a0)
    mv      a0, t1
    ret

.Lube_none:
    li      a0, 0
    ret
.size mc_ui_btn_event, .-mc_ui_btn_event

/* ============================================================================
 * 6. meshcore-rs Grade 128x64 OLED Renderer (Pure RV32IMAC)
 *    Role badge ([КОМП]/[РЕП]), stepped signal bars, BLE rune, graphical
 *    battery + voltage, mixed-case Cyrillic+ASCII 5x7 font (1x/2x), icons,
 *    hold pills, OTA progress bar, and pagination dots.
 * ============================================================================ */
.section .text.mc_ui_render, "ax", @progbits
.balign 4

/* Set/clear single pixel in 128x64 SSD1306 FB:
 *   a0=fb, a1=x, a2=y, a3=col (1=lit, 0=clear) */
.Lpx:
    bltz    a1, .Lpx_out
    li      t0, 128
    bge     a1, t0, .Lpx_out
    bltz    a2, .Lpx_out
    li      t0, 64
    bge     a2, t0, .Lpx_out
    srli    t0, a2, 3
    slli    t0, t0, 7
    add     t0, t0, a1
    add     t0, a0, t0
    andi    t1, a2, 7
    li      t2, 1
    sll     t2, t2, t1
    lbu     t3, 0(t0)
    beqz    a3, 1f
    or      t3, t3, t2
    sb      t3, 0(t0)
    ret
1:  not     t2, t2
    and     t3, t3, t2
    sb      t3, 0(t0)
.Lpx_out:
    ret

/* Fill rect: a0=fb, a1=x, a2=y, a3=w, a4=h, a5=col */
.Lfill_rect:
    blez    a3, .Lfr_ret
    blez    a4, .Lfr_ret
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    sw      s4, 8(sp)
    sw      s5, 4(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    add     s3, a1, a3          /* x1 */
    add     s4, a2, a4          /* y1 */
    mv      s5, a5
1:  bge     s2, s4, 3f
    mv      t6, s1
2:  bge     t6, s3, 4f
    mv      a0, s0
    mv      a1, t6
    mv      a2, s2
    mv      a3, s5
    addi    t6, t6, 1
    /* save t6 in 0(sp) */
    sw      t6, 0(sp)
    call    .Lpx
    lw      t6, 0(sp)
    j       2b
4:  addi    s2, s2, 1
    j       1b
3:  lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    lw      s2, 16(sp)
    lw      s3, 12(sp)
    lw      s4, 8(sp)
    lw      s5, 4(sp)
    addi    sp, sp, 32
.Lfr_ret:
    ret

/* Rounded filled pill (1px cut corners): a0=fb, a1=x, a2=y, a3=w, a4=h, a5=col */
.Lround_fill:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    sw      s4, 8(sp)
    sw      s5, 4(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5
    addi    a1, s1, 1; addi a3, s3, -2; li a4, 1
    call    .Lfill_rect
    mv      a0, s0; mv a1, s1; addi a2, s2, 1; mv a3, s3; addi a4, s4, -2; mv a5, s5
    call    .Lfill_rect
    mv      a0, s0; addi a1, s1, 1; add a2, s2, s4; addi a2, a2, -1; addi a3, s3, -2; li a4, 1; mv a5, s5
    call    .Lfill_rect
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp)
    lw      s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp); addi sp, sp, 32
    ret

/* Stroke 1px rounded box: a0=fb, a1=x, a2=y, a3=w, a4=h, a5=col */
.Lstroke_round:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp)
    sw      s3, 12(sp); sw s4, 8(sp); sw s5, 4(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5
    addi    a1, s1, 1; addi a3, s3, -2; li a4, 1
    call    .Lfill_rect
    mv      a0, s0; addi a1, s1, 1; add a2, s2, s4; addi a2, a2, -1; addi a3, s3, -2; li a4, 1; mv a5, s5
    call    .Lfill_rect
    mv      a0, s0; mv a1, s1; addi a2, s2, 1; li a3, 1; addi a4, s4, -2; mv a5, s5
    call    .Lfill_rect
    mv      a0, s0; add a1, s1, s3; addi a1, a1, -1; addi a2, s2, 1; li a3, 1; addi a4, s4, -2; mv a5, s5
    call    .Lfill_rect
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp)
    lw      s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp); addi sp, sp, 32
    ret

/* Decode 1 UTF-8 codepoint from a0=cstr -> a0=next_ptr, a1=glyph5_ptr, a2=adv_cols (0 if NUL) */
.Lutf8_glyph:
    lbu     t0, 0(a0)
    bnez    t0, 1f
    li      a1, 0; li a2, 0; ret
1:  li      t1, 0xD0
    beq     t0, t1, .Lug_d0
    li      t1, 0xD1
    beq     t0, t1, .Lug_d1
    li      t1, 0xC2
    beq     t0, t1, .Lug_c2

    addi    a0, a0, 1
    li      a2, 5
    li      t1, ' '; bne t0, t1, 2f; li a2, 3; j 4f
2:  li      t1, '.'; bne t0, t1, 3f; la a1, .Lg_dot_n; li a2, 2; ret
3:  li      t1, ':'; bne t0, t1, 4f; la a1, .Lg_col_n; li a2, 2; ret
4:  li      t1, 0x20; bltu t0, t1, 5f
    li      t1, 0x7E; bgtu t0, t1, 5f
    addi    t0, t0, -0x20
    li      t1, 5; mul t0, t0, t1
    la      a1, .Lfont_ascii_5x7
    add     a1, a1, t0
    ret
5:  la      a1, .Lfont_ascii_5x7
    ret

.Lug_c2:
    lbu     t2, 1(a0); beqz t2, 5b
    addi    a0, a0, 2
    li      t1, 0xB7
    bne     t2, t1, 5b
    la      a1, .Lg_mid_n
    li      a2, 3
    ret

.Lug_d0:
    lbu     t2, 1(a0); beqz t2, 5b
    addi    a0, a0, 2
    li      a2, 5
    li      t1, 0x81; bne t2, t1, 1f
    la      a1, .Lfont_cyr_5x7 + 160; ret
1:  li      t1, 0x90; bltu t2, t1, 5b
    li      t1, 0xAF; bgtu t2, t1, 2f
    addi    t2, t2, -0x90
    li      t1, 5; mul t2, t2, t1
    la      a1, .Lfont_cyr_5x7; add a1, a1, t2; ret
2:  li      t1, 0xBF; bgtu t2, t1, 5b
    addi    t2, t2, -0xB0
    li      t1, 5; mul t2, t2, t1
    la      a1, .Lfont_cyr_lo_5x7; add a1, a1, t2; ret

.Lug_d1:
    lbu     t2, 1(a0); beqz t2, 5b
    addi    a0, a0, 2
    li      a2, 5
    li      t1, 0x91; bne t2, t1, 1f
    la      a1, .Lfont_cyr_lo_5x7 + 160; ret
1:  li      t1, 0x80; bltu t2, t1, 5b
    li      t1, 0x8F; bgtu t2, t1, 5b
    addi    t2, t2, -(0x80 - 16)
    li      t1, 5; mul t2, t2, t1
    la      a1, .Lfont_cyr_lo_5x7; add a1, a1, t2; ret

/* Measure UTF-8 pixel width: a0=cstr, a1=scale -> a0=width */
.Lutf8_width:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s0, a1              /* scale */
    li      s1, 0               /* total */
1:  call    .Lutf8_glyph
    beqz    a2, 2f
    addi    t0, a2, 1
    mul     t0, t0, s0
    add     s1, s1, t0
    j       1b
2:  beqz    s1, 3f
    sub     s1, s1, s0
3:  mv      a0, s1
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16
    ret

/* Draw UTF-8 string: a0=fb, a1=x, a2=y, a3=cstr, a4=col, a5=scale, a6=xmax -> a0=end_x */
.Ldraw_str_ex:
    addi    sp, sp, -64
    sw      ra, 60(sp); sw s0, 56(sp); sw s1, 52(sp); sw s2, 48(sp)
    sw      s3, 44(sp); sw s4, 40(sp); sw s5, 36(sp); sw s6, 32(sp)
    sw      s7, 28(sp); sw s8, 24(sp); sw s9, 20(sp); sw s10, 16(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    mv      s4, a4; mv s5, a5; mv s6, a6
.Ldse_lp:
    mv      a0, s3
    call    .Lutf8_glyph
    beqz    a2, .Ldse_done
    mv      s3, a0              /* next cstr */
    mv      s7, a1              /* glyph ptr */
    mv      s8, a2              /* adv cols */
    mul     t0, s8, s5
    add     t0, s1, t0
    bgt     t0, s6, .Ldse_done

    li      s9, 0               /* col 0..s8-1 */
.Ldse_col:
    bge     s9, s8, .Ldse_next_ch
    add     t0, s7, s9
    lbu     t5, 0(t0)
    sw      t5, 0(sp)
    li      s10, 0              /* row 0..6 */
.Ldse_row:
    li      t0, 7
    bge     s10, t0, .Ldse_ncol
    lw      t5, 0(sp)
    srl     t0, t5, s10
    andi    t0, t0, 1
    beqz    t0, .Ldse_nrow
    mv      a0, s0
    mul     a1, s9, s5; add a1, s1, a1
    mul     a2, s10, s5; add a2, s2, a2
    mv      a3, s5
    mv      a4, s5
    mv      a5, s4
    call    .Lfill_rect
.Ldse_nrow:
    addi    s10, s10, 1
    j       .Ldse_row
.Ldse_ncol:
    addi    s9, s9, 1
    j       .Ldse_col
.Ldse_next_ch:
    addi    t0, s8, 1
    mul     t0, t0, s5
    add     s1, s1, t0
    j       .Ldse_lp
.Ldse_done:
    mv      a0, s1
    lw      ra, 60(sp); lw s0, 56(sp); lw s1, 52(sp); lw s2, 48(sp)
    lw      s3, 44(sp); lw s4, 40(sp); lw s5, 36(sp); lw s6, 32(sp)
    lw      s7, 28(sp); lw s8, 24(sp); lw s9, 20(sp); lw s10, 16(sp)
    addi    sp, sp, 64
    ret

.Lstr_fg:
    li      a4, 1; li a5, 1; li a6, 128
    j       .Ldraw_str_ex

.Lstr_right:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    mv      a0, a3; li a1, 1
    call    .Lutf8_width
    sub     a1, s1, a0
    bgez    a1, 1f; li a1, 0
1:  mv      a0, s0; mv a2, s2; mv a3, s3; li a4, 1; li a5, 1; li a6, 128
    call    .Ldraw_str_ex
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp)
    addi    sp, sp, 32
    ret

.Lstr_ctr:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    mv      a0, a3; li a1, 1
    call    .Lutf8_width
    srli    a0, a0, 1
    sub     a1, s1, a0
    bgez    a1, 1f; li a1, 0
1:  mv      a0, s0; mv a2, s2; mv a3, s3; li a4, 1; li a5, 1; li a6, 128
    call    .Ldraw_str_ex
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp)
    addi    sp, sp, 32
    ret

.Lkv_row:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    mv      a0, s3; li a1, 1
    call    .Lutf8_width
    li      t0, 124; sub a6, t0, a0
    mv      a0, s0; li a1, 1; mv a2, s1; mv a3, s2; li a4, 1; li a5, 1
    call    .Ldraw_str_ex
    mv      a0, s0; li a1, 127; mv a2, s1; mv a3, s3
    call    .Lstr_right
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp)
    addi    sp, sp, 32
    ret

/* Buffer append formatters: a0=dst -> returns updated dst in a0 */
.Lfmt_chr:
    sb      a1, 0(a0)
    sb      zero, 1(a0)
    addi    a0, a0, 1
    ret

.Lfmt_cstr:
1:  lbu     t0, 0(a1)
    beqz    t0, 2f
    sb      t0, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, 1
    j       1b
2:  sb      zero, 0(a0)
    ret

.Lfmt_u32:
    addi    sp, sp, -16
    li      t0, 0
    li      t1, 10
    bnez    a1, 1f
    li      t2, '0'; sb t2, 0(a0); sb zero, 1(a0); addi a0, a0, 1
    addi    sp, sp, 16; ret
1:  beqz    a1, 2f
    remu    t2, a1, t1
    divu    a1, a1, t1
    addi    t2, t2, '0'
    add     t3, sp, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    j       1b
2:  addi    t0, t0, -1
    add     t3, sp, t0
    lbu     t2, 0(t3)
    sb      t2, 0(a0)
    addi    a0, a0, 1
    bnez    t0, 2b
    sb      zero, 0(a0)
    addi    sp, sp, 16
    ret

.Lfmt_i32:
    bgez    a1, .Lfmt_u32
    li      t0, '-'; sb t0, 0(a0); addi a0, a0, 1
    neg     a1, a1
    j       .Lfmt_u32

.Lfmt_2d:
    li      t0, 10
    divu    t1, a1, t0
    remu    t2, a1, t0
    addi    t1, t1, '0'; sb t1, 0(a0)
    addi    t2, t2, '0'; sb t2, 1(a0)
    sb      zero, 2(a0)
    addi    a0, a0, 2
    ret

.Lfmt_3d:
    li      t0, 100
    divu    t1, a1, t0
    remu    a1, a1, t0
    addi    t1, t1, '0'; sb t1, 0(a0); addi a0, a0, 1
    j       .Lfmt_2d

.Lfmt_volts:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    addi    a1, a1, 5
    li      t0, 10; divu s0, a1, t0
    mv      s1, a2
    li      t0, 100; divu a1, s0, t0
    remu    s0, s0, t0
    call    .Lfmt_u32
    li      a1, '.'; call .Lfmt_chr
    mv      a1, s0; call .Lfmt_2d
    beqz    s1, 1f
    li      a1, ' '; call .Lfmt_chr
1:  la      a1, .Ls_v_cyr; call .Lfmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16
    ret

.Lfmt_freq_mhz:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp)
    addi    a1, a1, 500
    li      t0, 1000; divu s0, a1, t0
    divu    a1, s0, t0
    remu    s0, s0, t0
    call    .Lfmt_u32
    beqz    s0, 2f
    li      a1, '.'; call .Lfmt_chr
    mv      a1, s0; call .Lfmt_3d
    lbu     t0, -1(a0); li t1, '0'; bne t0, t1, 2f
    addi    a0, a0, -1; sb zero, 0(a0)
    lbu     t0, -1(a0); bne t0, t1, 2f
    addi    a0, a0, -1; sb zero, 0(a0)
2:  lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16
    ret

.Lfmt_bw_khz:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp)
    li      t0, 100; divu s0, a1, t0
    li      t0, 10; divu a1, s0, t0
    remu    s0, s0, t0
    call    .Lfmt_u32
    beqz    s0, 1f
    li      a1, '.'; call .Lfmt_chr
    addi    t0, s0, '0'; sb t0, 0(a0); sb zero, 1(a0); addi a0, a0, 1
1:  lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16
    ret

.Lfmt_hex:
    la      t3, .Lhex_chars
1:  beqz    a2, 2f
    lbu     t0, 0(a1); addi a1, a1, 1; addi a2, a2, -1
    srli    t1, t0, 4; add t1, t3, t1; lbu t1, 0(t1); sb t1, 0(a0)
    andi    t1, t0, 15; add t1, t3, t1; lbu t1, 0(t1); sb t1, 1(a0)
    addi    a0, a0, 2
    j       1b
2:  sb      zero, 0(a0)
    ret

.Lfmt_udeg:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp)
    bgez    a1, 1f
    li      t0, '-'; sb t0, 0(a0); addi a0, a0, 1
    neg     a1, a1
1:  addi    a1, a1, 5
    li      t0, 10; divu s0, a1, t0
    li      t0, 100000; divu a1, s0, t0
    remu    s0, s0, t0
    call    .Lfmt_u32
    li      a1, '.'; call .Lfmt_chr
    li      t0, 1000; divu a1, s0, t0
    remu    s0, s0, t0
    call    .Lfmt_2d
    mv      a1, s0; call .Lfmt_3d
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16
    ret

.Lfmt_snr_q4:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp)
    bgez    a1, 1f
    li      t0, '-'; sb t0, 0(a0); addi a0, a0, 1
    neg     s0, a1; j 2f
1:  beqz    a1, 3f
    li      t0, '+'; sb t0, 0(a0); addi a0, a0, 1
3:  mv      s0, a1
2:  srli    a1, s0, 2; call .Lfmt_u32
    li      a1, '.'; call .Lfmt_chr
    andi    t0, s0, 3; li t1, 25; mul t0, t0, t1; li t1, 10; divu t0, t0, t1
    addi    t0, t0, '0'; sb t0, 0(a0); sb zero, 1(a0); addi a0, a0, 1
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16
    ret

.Lfmt_uptime:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    li      t0, 60000
    divu    s0, a1, t0
    li      t0, 60
    bgeu    s0, t0, 1f
    mv      a1, s0; call .Lfmt_u32
    la      a1, .Ls_m_cyr; call .Lfmt_cstr
    j       3f
1:  li      t0, 1440
    bgeu    s0, t0, 2f
    li      t0, 60
    divu    a1, s0, t0
    remu    s1, s0, t0
    call    .Lfmt_u32
    la      a1, .Ls_h_sp_cyr; call .Lfmt_cstr
    mv      a1, s1; call .Lfmt_u32
    la      a1, .Ls_m_cyr; call .Lfmt_cstr
    j       3f
2:  li      t0, 1440
    divu    a1, s0, t0
    remu    s1, s0, t0
    li      t0, 60
    divu    s1, s1, t0
    call    .Lfmt_u32
    la      a1, .Ls_d_sp_cyr; call .Lfmt_cstr
    mv      a1, s1; call .Lfmt_u32
    la      a1, .Ls_h_cyr; call .Lfmt_cstr
3:  lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp)
    addi    sp, sp, 16
    ret

.Licon_ble:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2
    li      a3, 7; li a4, 9; li a5, 1
    call    .Lround_fill
    la      s3, .Lg_ble_5x7
    li      s4, 0
1:  li      t0, 5; bge s4, t0, 4f
    add     t0, s3, s4; lbu t4, 0(t0); sw t4, 0(sp)
    li      t5, 0
2:  li      t0, 7; bge t5, t0, 3f
    lw      t4, 0(sp); srl t0, t4, t5; andi t0, t0, 1; beqz t0, 5f
    sw      t5, 4(sp)
    mv      a0, s0; addi a1, s1, 1; add a1, a1, s4; addi a2, s2, 1; add a2, a2, t5; li a3, 0
    call    .Lpx
    lw      t5, 4(sp)
5:  addi    t5, t5, 1; j 2b
3:  addi    s4, s4, 1; j 1b
4:  lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp)
    addi    sp, sp, 32
    ret

.Licon_env:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    beqz    s3, 1f
    li      a3, 24; li a4, 16; li a5, 1; call .Lround_fill
    li      s3, 0; j 2f
1:  li      a3, 24; li a4, 16; li a5, 1; call .Lstroke_round
    li      s3, 1
2:  li      s4, 0
3:  li      t0, 11; bge s4, t0, 4f
    slli    t0, s4, 3; li t1, 10; divu t0, t0, t1
    sw      t0, 0(sp)
    mv      a0, s0; addi a1, s1, 2; add a1, a1, s4; addi a2, s2, 2; add a2, a2, t0; mv a3, s3
    call    .Lpx
    lw      t0, 0(sp)
    mv      a0, s0; addi a1, s1, 21; sub a1, a1, s4; addi a2, s2, 2; add a2, a2, t0; mv a3, s3
    call    .Lpx
    addi    s4, s4, 1; j 3b
4:  lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp)
    addi    sp, sp, 32
    ret

.Lhold_pill:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    mv      a0, s3; li a1, 1; call .Lutf8_width
    addi    a3, a0, 23
    mv      a0, s0; mv a1, s1; mv a2, s2; li a4, 13; li a5, 1; call .Lround_fill
    mv      a0, s0; addi a1, s1, 4; addi a2, s2, 2; li a3, 9; li a4, 9; li a5, 0; call .Lstroke_round
    mv      a0, s0; addi a1, s1, 8; addi a2, s2, 6; li a3, 0; call .Lpx
    mv      a0, s0; addi a1, s1, 17; addi a2, s2, 3; mv a3, s3; li a4, 0; li a5, 1; li a6, 126
    call    .Ldraw_str_ex
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp)
    addi    sp, sp, 32
    ret

.Ldots:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2
    addi    t0, s2, -1; slli t0, t0, 3; addi t0, t0, 6
    li      t1, 128; sub s3, t1, t0; srli s3, s3, 1
    li      s4, 0
1:  bge     s4, s2, 4f
    bne     s4, s1, 2f
    mv      a0, s0; mv a1, s3; li a2, 60; li a3, 6; li a4, 3; li a5, 1; call .Lfill_rect
    j       3f
2:  mv      a0, s0; addi a1, s3, 1; li a2, 61; li a3, 2; li a4, 2; li a5, 1; call .Lfill_rect
3:  addi    s3, s3, 8; addi s4, s4, 1; j 1b
4:  lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp)
    addi    sp, sp, 32
    ret

/* u32 mc_ui_render(const UiState *ui, const NodeState *node, u8 *fb1024) -> 1=rendered, 0=off */
.globl mc_ui_render
.type mc_ui_render, @function
mc_ui_render:
    beqz    a0, .Luir_off_null
    beqz    a2, .Luir_off_null

    mv      t0, a2
    li      t1, 1024
1:  sw      zero, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, 1b

    lbu     t0, UI_SCREEN_MODE(a0)
    li      t1, 2
    beq     t0, t1, .Luir_off_null
    bnez    t0, .Luir_draw
    lw      t1, UI_LIT_UNTIL(a0)
    beqz    t1, .Luir_draw
    lw      t2, UI_LAST_NOW(a0)
    bgeu    t2, t1, .Luir_off_null

.Luir_draw:
    addi    sp, sp, -144
    sw      ra, 140(sp); sw s0, 136(sp); sw s1, 132(sp); sw s2, 128(sp)
    sw      s3, 124(sp); sw s4, 120(sp); sw s5, 116(sp); sw s6, 112(sp)

    mv      s0, a0                      /* ui */
    mv      s1, a1                      /* node (nullable) */
    mv      s2, a2                      /* fb1024 */

    lbu     t0, UI_ROLE(s0)
    bnez    t0, 2f
    beqz    s1, 1f
    lbu     t0, NODE_OFF_ROLE(s1)
    bnez    t0, 2f
1:  li      t0, MC_ADV_TYPE_REPEATER
2:  li      s3, 0                       /* s3 = is_comp */
    li      t1, MC_ADV_TYPE_CHAT
    bne     t0, t1, 3f
    li      s3, 1
3:
    lbu     s5, UI_PAGE_CNT(s0)
    bnez    s5, 4f
    li      s5, 5
    beqz    s3, 4f
    li      s5, 6
4:  lbu     s4, UI_PAGE_IDX(s0)
    bltu    s4, s5, 5f
    li      s4, 0
5:  lbu     t0, 28(s0)
    li      t1, 0xFE
    bne     t0, t1, 6f
    li      s4, 6
6:
    /* Header: clean flush-left title + BLE (Companion) + flush-right Volts */
    beqz    s3, 11f
    mv      a0, s2; li a1, 90; li a2, 0; call .Licon_ble
11:
    li      s6, 4050
    beqz    s1, 12f
    lhu     t0, NODE_OFF_BATT_MV(s1)
    beqz    t0, 12f
    mv      s6, t0
12: mv      a0, sp; mv a1, s6; li a2, 0; call .Lfmt_volts
    mv      a0, s2; li a1, 127; li a2, 2; mv a3, sp; call .Lstr_right

    /* Resolve title flush-left at x=1 */
    li      t0, 6; beq s4, t0, .Lr_t_ota
    bnez    s4, .Lr_t_tbl
    beqz    s1, .Lr_t_tbl
    addi    a3, s1, NODE_OFF_NAME
    lbu     t0, 0(a3); bnez t0, .Lr_t_draw
.Lr_t_tbl:
    li      t1, 5; beqz s3, 16f; li t1, 6
16: mv      t2, s4; bltu t2, t1, 17f; li t2, 0
17: la      t0, .Lui_rptr_titles; beqz s3, 13f; la t0, .Lui_comp_titles
13: slli    t2, t2, 2; add t0, t0, t2; lw a3, 0(t0)
    j       .Lr_t_draw
.Lr_t_ota:
    la      a3, .Lt_ota
.Lr_t_draw:
    mv      a0, s2
    li      a1, 1; li a6, 96
    beqz    s3, 14f
    li      a6, 88
14: li      a2, 2; li a4, 1; li a5, 1; call .Ldraw_str_ex

    /* Full horizontal divider at y=10 + page share bar at y=11 */
    mv      a0, s2; li a1, 0; li a2, 10; li a3, 128; li a4, 1; li a5, 1; call .Lfill_rect
    li      t0, 6; bgeu s4, t0, 15f
    slli    t0, s4, 7; divu a1, t0, s5
    addi    t0, s4, 1; slli t0, t0, 7; divu t1, t0, s5
    sub     a3, t1, a1
    mv      a0, s2; li a2, 11; li a4, 1; li a5, 1; call .Lfill_rect
15:
    li      t0, 6; beq s4, t0, .Lr_ota
    beqz    s3, .Lr_rptr

    beqz    s4, .Lr_cp0
    li      t0, 1; beq s4, t0, .Lr_cp1
    li      t0, 2; beq s4, t0, .Lr_nb
    li      t0, 3; beq s4, t0, .Lr_radio
    li      t0, 4; beq s4, t0, .Lr_gps
    j       .Lr_adv

.Lr_cp0: /* Companion Home: optional 2x Clock (ui.show_clock=1) or calm Envelope + 2x Unread */
    la      t0, g_comp_ui_show_clock
    beqz    t0, .Lr_cp0_noclk
    lbu     t0, 0(t0)
    beqz    t0, .Lr_cp0_noclk

    mv      a0, sp; mv a1, s1; call .Lrv_fmt_home_clk
    mv      a0, s2; li a1, 34; li a2, 17; mv a3, sp; li a4, 1; li a5, 2; li a6, 126; call .Ldraw_str_ex
    lbu     s6, 29(s0)
    mv      a0, s2; li a1, 49; li a2, 41; mv a3, s6; call .Licon_env
    mv      a0, sp; mv a1, s6; call .Lfmt_u32
    mv      a0, s2; li a1, 70; li a2, 42; mv a3, sp; call .Lstr_fg
    j       .Lr_dots

.Lr_cp0_noclk:
    lbu     s6, 29(s0)
    bnez    s6, 1f; li s6, 3
1:  mv      a0, s2; li a1, 43; li a2, 27; mv a3, s6; call .Licon_env
    mv      a0, sp; mv a1, s6; call .Lfmt_u32
    mv      a0, s2; li a1, 75; li a2, 28; mv a3, sp; li a4, 1; li a5, 2; li a6, 126; call .Ldraw_str_ex
    j       .Lr_dots

.Lr_cp1:
    mv      a0, s2; li a1, 2; li a2, 15; la a3, .Ls_def_chan; call .Lstr_fg
    mv      a0, s2; li a1, 126; li a2, 15; la a3, .Ls_2m; call .Lstr_right
    mv      a0, s2; li a1, 0; li a2, 27; li a3, 2; li a4, 22; li a5, 1; call .Lfill_rect
    mv      a0, s2; li a1, 5; li a2, 27; la a3, .Ls_def_msg1; call .Lstr_fg
    mv      a0, s2; li a1, 5; li a2, 39; la a3, .Ls_def_msg2; call .Lstr_fg
    j       .Lr_dots

.Lr_nb:
    beqz    s1, .Lr_nb_empty
    lw      s6, NODE_OFF_NEIGHBOR_COUNT(s1)
    beqz    s6, .Lr_nb_empty
    li      t0, 3; bleu s6, t0, 1f; mv s6, t0
1:  li      t6, 0
.Lr_nb_lp:
    bgeu    t6, s6, .Lr_dots
    sw      t6, 92(sp)
    li      t0, NEIGHBOR_STRIDE; mul t0, t6, t0
    add     t1, s1, t0; addi t1, t1, NODE_OFF_NEIGHBORS
    sw      t1, 88(sp)
    mv      a0, sp; li a1, '#'; call .Lfmt_chr
    lw      a1, 88(sp); li a2, 2; call .Lfmt_hex
    addi    a0, sp, 48
    lw      t1, 88(sp); lb a1, 36(t1); call .Lfmt_snr_q4
    la      a1, .Ls_db_sp; call .Lfmt_cstr
    lw      t6, 92(sp)
    li      t0, 12; mul a1, t6, t0; addi a1, a1, 16
    mv      a0, s2; mv a2, sp; addi a3, sp, 48; call .Lkv_row
    lw      t6, 92(sp); addi t6, t6, 1; j .Lr_nb_lp
.Lr_nb_empty:
    mv      a0, s2; li a1, 64; li a2, 31; la a3, .Ls_pusto; call .Lstr_ctr
    j       .Lr_dots

.Lr_radio: /* Companion Radio (Exclusive place for Freq/Power/SF/BW/CR/RSSI) */
    mv      a0, sp; li a1, 868731000
    beqz    s1, 1f; lw t0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); beqz t0, 1f; mv a1, t0
1:  call    .Lfmt_freq_mhz; la a1, .Ls_sp_mhz; call .Lfmt_cstr
    addi    a0, sp, 48; li a1, 22
    beqz    s1, 2f; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1)
2:  call    .Lfmt_i32; la a1, .Ls_sp_dbm; call .Lfmt_cstr
    mv      a0, s2; li a1, 15; mv a2, sp; addi a3, sp, 48; call .Lkv_row

    mv      a0, sp; la a1, .Ls_sf; call .Lfmt_cstr
    li      a1, 7; beqz s1, 3f; lbu t0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); beqz t0, 3f; mv a1, t0
3:  call    .Lfmt_u32; la a1, .Ls_dot_bw; call .Lfmt_cstr
    li      a1, 62500; beqz s1, 4f; lw t0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); beqz t0, 4f; mv a1, t0
4:  call    .Lfmt_bw_khz; la a1, .Ls_dot_cr; call .Lfmt_cstr
    li      a1, 5; beqz s1, 5f; lbu t0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); beqz t0, 5f; mv a1, t0
5:  call    .Lfmt_u32
    mv      a0, s2; li a1, 1; li a2, 27; mv a3, sp; call .Lstr_fg

    addi    a0, sp, 48; li a1, 0; beqz s1, 6f; lw a1, NODE_OFF_RX_COUNT(s1)
6:  call    .Lfmt_u32; li a1, '/'; call .Lfmt_chr
    li      a1, 0; beqz s1, 7f; lw a1, NODE_OFF_TX_COUNT(s1)
7:  call    .Lfmt_u32
    mv      a0, s2; li a1, 39; la a2, .Ls_rssi_rxtx_s; addi a3, sp, 48; call .Lkv_row
    j       .Lr_dots

.Lr_gps:
    mv      a0, s2; li a1, 15; li a2, 17; la a3, .Ls_gps_fix; call .Lstr_fg
    mv      a0, sp
    li      a1, 54987650; beqz s1, 1f; lw t0, NODE_OFF_LAT(s1); beqz t0, 1f; mv a1, t0
1:  call    .Lfmt_udeg; li a1, ','; call .Lfmt_chr; li a1, ' '; call .Lfmt_chr
    li      a1, 73368800; beqz s1, 2f; lw t0, NODE_OFF_LON(s1); beqz t0, 2f; mv a1, t0
2:  call    .Lfmt_udeg
    mv      a0, s2; li a1, 1; li a2, 31; mv a3, sp; call .Lstr_fg
    mv      a0, s2; li a1, 0; li a2, 49; la a3, .Ls_act_gps; call .Lhold_pill
    j       .Luir_done

.Lr_adv:
    mv      a0, s2; li a1, 14; li a2, 17; la a3, .Ls_adv_local; call .Lstr_fg
    mv      a0, s2; li a1, 14; li a2, 29; la a3, .Ls_adv_0hop; call .Lstr_fg
    mv      a0, s2; li a1, 0; li a2, 49; la a3, .Ls_act_send; call .Lhold_pill
    j       .Luir_done

.Lr_rptr:
    beqz    s4, .Lr_rp0
    li      t0, 1; beq s4, t0, .Lr_nb
    li      t0, 2; beq s4, t0, .Lr_rp2
    li      t0, 3; beq s4, t0, .Lr_rp3
    j       .Lr_rp4

.Lr_rp0: /* Repeater Home: Node Passport (ID #3FA2, Uptime, Build OMCASM v1.18) */
    addi    a0, sp, 48; li a1, '#'; call .Lfmt_chr
    beqz    s1, 1f
    addi    a1, s1, NODE_OFF_PUB_KEY; li a2, 2; call .Lfmt_hex; j 2f
1:  la      a1, .Ls_def_idhex; call .Lfmt_cstr
2:  mv      a0, s2; li a1, 16; la a2, .Ls_lbl_id; addi a3, sp, 48; call .Lkv_row

    li      a1, 264000000
    beqz    s1, 3f; lw t0, NODE_OFF_UPTIME_MS(s1); beqz t0, 3f; mv a1, t0
3:  addi    a0, sp, 48; call .Lfmt_uptime
    mv      a0, s2; li a1, 29; la a2, .Ls_lbl_up; addi a3, sp, 48; call .Lkv_row

    mv      a0, s2; li a1, 42; la a2, .Ls_lbl_fw; la a3, .Ls_fw_passport; call .Lkv_row
    j       .Lr_dots

.Lr_rp2:
    addi    a0, sp, 48; li a1, 0; beqz s1, 1f; lw a1, NODE_OFF_RX_COUNT(s1)
1:  call    .Lfmt_u32; mv a0, s2; li a1, 15; la a2, .Ls_lbl_rx; addi a3, sp, 48; call .Lkv_row
    addi    a0, sp, 48; li a1, 0; beqz s1, 2f; lw a1, NODE_OFF_TX_COUNT(s1)
2:  call    .Lfmt_u32; mv a0, s2; li a1, 26; la a2, .Ls_lbl_tx; addi a3, sp, 48; call .Lkv_row
    addi    a0, sp, 48; li a1, 0; beqz s1, 3f; lw a1, NODE_OFF_FWD_COUNT(s1)
3:  call    .Lfmt_u32; mv a0, s2; li a1, 37; la a2, .Ls_lbl_fwd; addi a3, sp, 48; call .Lkv_row
    addi    a0, sp, 48; li a1, 0; beqz s1, 4f; lw a1, NODE_OFF_ERR_COUNT(s1)
4:  call    .Lfmt_u32; mv a0, s2; li a1, 48; la a2, .Ls_lbl_crc; addi a3, sp, 48; call .Lkv_row
    j       .Lr_dots

.Lr_rp3: /* Repeater Radio (ONLY place for Freq, SF/CR/BW, TX dBm & Noise) */
    mv      a0, sp; li a1, 868731000
    beqz    s1, 1f; lw t0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); beqz t0, 1f; mv a1, t0
1:  call    .Lfmt_freq_mhz
    mv      a0, s2; li a1, 1; li a2, 15; mv a3, sp; li a4, 1; li a5, 2; li a6, 100; call .Ldraw_str_ex
    addi    a1, a0, 2; mv a0, s2; li a2, 21; la a3, .Ls_mhz; call .Lstr_fg

    mv      a0, sp; la a1, .Ls_sf; call .Lfmt_cstr
    li      a1, 7; beqz s1, 2f; lbu t0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); beqz t0, 2f; mv a1, t0
2:  call    .Lfmt_u32; la a1, .Ls_dot_cr; call .Lfmt_cstr
    li      a1, 5; beqz s1, 3f; lbu t0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); beqz t0, 3f; mv a1, t0
3:  call    .Lfmt_u32; la a1, .Ls_dot_bw; call .Lfmt_cstr
    li      a1, 62500; beqz s1, 4f; lw t0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); beqz t0, 4f; mv a1, t0
4:  call    .Lfmt_bw_khz
    mv      a0, s2; li a1, 1; li a2, 33; mv a3, sp; call .Lstr_fg

    mv      a0, sp; li a1, 22
    beqz    s1, 5f; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1)
5:  call    .Lfmt_i32; la a1, .Ls_sp_dbm; call .Lfmt_cstr
    mv      a0, s2; li a1, 45; mv a2, sp; la a3, .Ls_noise_112; call .Lkv_row
    j       .Lr_dots

.Lr_rp4: /* Repeater System / Power Saving (NO Batt V, NO Uptime!) */
    mv      a0, s2; li a1, 16; la a2, .Ls_lbl_powersave; la a3, .Ls_val_sleep_full; call .Lkv_row
    mv      a0, s2; li a1, 30; la a2, .Ls_lbl_duty; la a3, .Ls_val_duty10; call .Lkv_row
    mv      a0, s2; li a1, 0; li a2, 49; la a3, .Ls_act_ble_win; call .Lhold_pill
    j       .Luir_done

.Lr_ota:
    mv      a0, s2; li a1, 15; la a2, .Ls_ota_hdr; la a3, .Ls_83pct; call .Lkv_row
    mv      a0, s2; li a1, 0; li a2, 28; li a3, 128; li a4, 12; li a5, 1; call .Lstroke_round
    mv      a0, s2; li a1, 3; li a2, 31; li a3, 101; li a4, 6; li a5, 1; call .Lfill_rect
    mv      a0, s2; li a1, 45; la a2, .Ls_39_47kb; la a3, .Ls_omcasm; call .Lkv_row

.Lr_dots:
    mv      a0, s2; mv a1, s4; mv a2, s5
    bltu    a1, a2, 1f; addi a1, a2, -1
1:  call    .Ldots

.Luir_done:
    li      a0, 1
    lw      ra, 140(sp); lw s0, 136(sp); lw s1, 132(sp); lw s2, 128(sp)
    lw      s3, 124(sp); lw s4, 120(sp); lw s5, 116(sp); lw s6, 112(sp)
    addi    sp, sp, 144
    ret

.Luir_off_null:
    li      a0, 0
    ret
.size mc_ui_render, .-mc_ui_render

.section .rodata.ui_fonts, "a", @progbits
.balign 4
.Lui_comp_titles:
    .word   .Lt_c_home, .Lt_c_msg_s, .Lt_c_near, .Lt_c_rad, .Lt_c_gps, .Lt_c_adv
.Lui_rptr_titles:
    .word   .Lt_r_home, .Lt_r_near, .Lt_r_traf, .Lt_c_rad, .Lt_r_pwr

.Lt_c_home:     .asciz "Узел"
.Lt_c_msg_s:    .asciz "Сообщения"
.Lt_c_near:     .asciz "Рядом"
.Lt_c_rad:      .asciz "Радио"
.Lt_c_gps:      .asciz "GPS"
.Lt_c_adv:      .asciz "Анонс"
.Lt_r_home:     .asciz "Репитер"
.Lt_r_near:     .asciz "Соседи"
.Lt_r_traf:     .asciz "Трафик"
.Lt_r_pwr:      .asciz "Система"
.Lt_ota:        .asciz "OTA"
.Ls_v_cyr:      .asciz "В"
.Ls_m_cyr:      .asciz "м"
.Ls_h_cyr:      .asciz "ч"
.Ls_h_sp_cyr:   .asciz "ч "
.Ls_d_sp_cyr:   .asciz "д "
.Ls_mhz:        .asciz "МГц"
.Ls_sp_mhz:     .asciz " МГц"
.Ls_sp_dbm:     .asciz " дБм"
.Ls_db_sp:      .asciz " дБ"
.Ls_sf:         .asciz "SF"
.Ls_dot_bw:     .asciz " · BW "
.Ls_dot_cr:     .asciz " · CR"
.Ls_rssi_rxtx_s:.asciz "RSSI-95 RX/TX"
.Ls_lbl_id:     .asciz "ID узла"
.Ls_def_idhex:  .asciz "3FA2"
.Ls_lbl_up:     .asciz "Аптайм"
.Ls_lbl_fw:     .asciz "Сборка"
.Ls_fw_passport:.asciz "OMCASM v1.18"
.Ls_pusto:      .asciz "Пусто"
.Ls_2m:         .asciz "2м"
.Ls_def_chan:   .asciz "Public"
.Ls_def_msg1:   .asciz "Вася: Привет всем,"
.Ls_def_msg2:   .asciz "кто на связи?"
.Ls_gps_fix:    .asciz "7 спутн. · 3D"
.Ls_adv_local:  .asciz "Локальный"
.Ls_adv_0hop:   .asciz "0 хопов"
.Ls_act_gps:    .asciz "Выкл GPS"
.Ls_act_send:   .asciz "Отправить"
.Ls_act_ble_win:.asciz "Окно BLE"
.Ls_lbl_rx:     .asciz "RX"
.Ls_lbl_tx:     .asciz "TX"
.Ls_lbl_fwd:    .asciz "FWD"
.Ls_lbl_crc:    .asciz "CRC"
.Ls_noise_112:  .asciz "Шум -112 дБм"
.Ls_lbl_powersave: .asciz "Энергосб."
.Ls_val_sleep_full:.asciz "Сон 94%"
.Ls_lbl_duty:   .asciz "Лимит эфира"
.Ls_val_duty10: .asciz "10%"
.Ls_ota_hdr:    .asciz "Загрузка"
.Ls_83pct:      .asciz "83%"
.Ls_39_47kb:    .asciz "39 / 47 КБ"
.Ls_omcasm:     .asciz "OMCASM"
.Lhex_chars:    .ascii "0123456789ABCDEF"

.Lg_dot_n:      .byte 0x60,0x60,0x00,0x00,0x00
.Lg_col_n:      .byte 0x36,0x36,0x00,0x00,0x00
.Lg_mid_n:      .byte 0x00,0x18,0x18,0x00,0x00
.Lg_ble_5x7:    .byte 0x22,0x14,0x7F,0x2A,0x14

.weak g_ts_ctx
.weak g_comp_tz_sec
.weak g_comp_ui_show_clock

.section .text.rv_home_clk, "ax", @progbits
.balign 4
/* a0 = dst_buf, a1 = node */
.Lrv_fmt_home_clk:
    la      t0, g_ts_ctx
    beqz    t0, .Lrvfc_known
    lbu     t1, 17(t0)
    bnez    t1, .Lrvfc_known
    li      t2, '-'
    sb      t2, 0(a0); sb t2, 1(a0); sb t2, 3(a0); sb t2, 4(a0)
    li      t2, ':'; sb t2, 2(a0)
    sb      zero, 5(a0)
    ret
.Lrvfc_known:
    li      t1, 1700076480
    beqz    a1, 1f
    lw      t0, NODE_OFF_RTC_SEC(a1)
    beqz    t0, 1f; mv t1, t0
1:  li      t2, 86400
    remu    t1, t1, t2
    la      t0, g_comp_tz_sec
    beqz    t0, 2f
    lw      t0, 0(t0)
    add     t1, t1, t0
    bgez    t1, 3f; add t1, t1, t2
3:  blt     t1, t2, 2f; sub t1, t1, t2
2:  li      t2, 3600
    divu    t3, t1, t2                  /* hh */
    remu    t1, t1, t2
    li      t2, 60
    divu    t4, t1, t2                  /* mm */
    li      t2, 10
    divu    t5, t3, t2; addi t5, t5, '0'; sb t5, 0(a0)
    remu    t5, t3, t2; addi t5, t5, '0'; sb t5, 1(a0)
    li      t5, ':'; sb t5, 2(a0)
    divu    t5, t4, t2; addi t5, t5, '0'; sb t5, 3(a0)
    remu    t5, t4, t2; addi t5, t5, '0'; sb t5, 4(a0)
    sb      zero, 5(a0)
    ret

.section .rodata, "a", @progbits

.Lfont_ascii_5x7:
    .byte 0x00,0x00,0x00,0x00,0x00, 0x00,0x00,0x5F,0x00,0x00, 0x00,0x07,0x00,0x07,0x00, 0x14,0x7F,0x14,0x7F,0x14
    .byte 0x24,0x2A,0x7F,0x2A,0x12, 0x23,0x13,0x08,0x64,0x62, 0x36,0x49,0x55,0x22,0x50, 0x00,0x05,0x03,0x00,0x00
    .byte 0x00,0x1C,0x22,0x41,0x00, 0x00,0x41,0x22,0x1C,0x00, 0x14,0x08,0x3E,0x08,0x14, 0x08,0x08,0x3E,0x08,0x08
    .byte 0x00,0x50,0x30,0x00,0x00, 0x08,0x08,0x08,0x08,0x08, 0x00,0x60,0x60,0x00,0x00, 0x20,0x10,0x08,0x04,0x02
    .byte 0x3E,0x41,0x41,0x41,0x3E, 0x00,0x42,0x7F,0x40,0x00, 0x42,0x61,0x51,0x49,0x46, 0x21,0x41,0x45,0x4B,0x31
    .byte 0x18,0x14,0x12,0x7F,0x10, 0x27,0x45,0x45,0x45,0x39, 0x3C,0x4A,0x49,0x49,0x30, 0x01,0x71,0x09,0x05,0x03
    .byte 0x36,0x49,0x49,0x49,0x36, 0x06,0x49,0x49,0x29,0x1E, 0x00,0x36,0x36,0x00,0x00, 0x00,0x56,0x36,0x00,0x00
    .byte 0x08,0x14,0x22,0x41,0x00, 0x14,0x14,0x14,0x14,0x14, 0x00,0x41,0x22,0x14,0x08, 0x02,0x01,0x51,0x09,0x06
    .byte 0x32,0x49,0x79,0x41,0x3E, 0x7E,0x11,0x11,0x11,0x7E, 0x7F,0x49,0x49,0x49,0x36, 0x3E,0x41,0x41,0x41,0x22
    .byte 0x7F,0x41,0x41,0x22,0x1C, 0x7F,0x49,0x49,0x49,0x41, 0x7F,0x09,0x09,0x09,0x01, 0x3E,0x41,0x49,0x49,0x7A
    .byte 0x7F,0x08,0x08,0x08,0x7F, 0x00,0x41,0x7F,0x41,0x00, 0x20,0x40,0x41,0x3F,0x01, 0x7F,0x08,0x14,0x22,0x41
    .byte 0x7F,0x40,0x40,0x40,0x40, 0x7F,0x02,0x0C,0x02,0x7F, 0x7F,0x04,0x08,0x10,0x7F, 0x3E,0x41,0x41,0x41,0x3E
    .byte 0x7F,0x09,0x09,0x09,0x06, 0x3E,0x41,0x51,0x21,0x5E, 0x7F,0x09,0x19,0x29,0x46, 0x46,0x49,0x49,0x49,0x31
    .byte 0x01,0x01,0x7F,0x01,0x01, 0x3F,0x40,0x40,0x40,0x3F, 0x1F,0x20,0x40,0x20,0x1F, 0x3F,0x40,0x38,0x40,0x3F
    .byte 0x63,0x14,0x08,0x14,0x63, 0x07,0x08,0x70,0x08,0x07, 0x61,0x51,0x49,0x45,0x43, 0x00,0x7F,0x41,0x41,0x00
    .byte 0x02,0x04,0x08,0x10,0x20, 0x00,0x41,0x41,0x7F,0x00, 0x04,0x02,0x01,0x02,0x04, 0x40,0x40,0x40,0x40,0x40
    .byte 0x00,0x01,0x02,0x04,0x00, 0x20,0x54,0x54,0x54,0x78, 0x7F,0x48,0x44,0x44,0x38, 0x38,0x44,0x44,0x44,0x20
    .byte 0x38,0x44,0x44,0x48,0x7F, 0x38,0x54,0x54,0x54,0x18, 0x08,0x7E,0x09,0x01,0x02, 0x0C,0x52,0x52,0x52,0x3E
    .byte 0x7F,0x08,0x04,0x04,0x78, 0x00,0x44,0x7D,0x40,0x00, 0x20,0x40,0x44,0x3D,0x00, 0x7F,0x10,0x28,0x44,0x00
    .byte 0x00,0x41,0x7F,0x40,0x00, 0x7C,0x04,0x18,0x04,0x78, 0x7C,0x08,0x04,0x04,0x78, 0x38,0x44,0x44,0x44,0x38
    .byte 0x7C,0x14,0x14,0x14,0x08, 0x08,0x14,0x14,0x18,0x7C, 0x7C,0x08,0x04,0x04,0x08, 0x48,0x54,0x54,0x54,0x20
    .byte 0x04,0x3F,0x44,0x40,0x20, 0x3C,0x40,0x40,0x20,0x7C, 0x1C,0x20,0x40,0x20,0x1C, 0x3C,0x40,0x30,0x40,0x3C
    .byte 0x44,0x28,0x10,0x28,0x44, 0x0C,0x50,0x50,0x50,0x3C, 0x44,0x64,0x54,0x4C,0x44, 0x00,0x08,0x36,0x41,0x00
    .byte 0x00,0x00,0x7F,0x00,0x00, 0x00,0x41,0x36,0x08,0x00, 0x08,0x04,0x08,0x10,0x08

.Lfont_cyr_5x7:
    .byte 0x7E,0x11,0x11,0x11,0x7E, 0x7F,0x49,0x49,0x49,0x31, 0x7F,0x49,0x49,0x49,0x36, 0x7F,0x01,0x01,0x01,0x03
    .byte 0x60,0x3E,0x21,0x3F,0x60, 0x7F,0x49,0x49,0x49,0x41, 0x77,0x08,0x7F,0x08,0x77, 0x22,0x41,0x49,0x49,0x36
    .byte 0x7F,0x20,0x10,0x08,0x7F, 0x7E,0x20,0x11,0x08,0x7E, 0x7F,0x08,0x14,0x22,0x41, 0x60,0x1E,0x01,0x01,0x7F
    .byte 0x7F,0x02,0x0C,0x02,0x7F, 0x7F,0x08,0x08,0x08,0x7F, 0x3E,0x41,0x41,0x41,0x3E, 0x7F,0x01,0x01,0x01,0x7F
    .byte 0x7F,0x09,0x09,0x09,0x06, 0x3E,0x41,0x41,0x41,0x22, 0x01,0x01,0x7F,0x01,0x01, 0x47,0x48,0x48,0x48,0x3F
    .byte 0x1C,0x22,0x7F,0x22,0x1C, 0x63,0x14,0x08,0x14,0x63, 0x3F,0x20,0x20,0x3F,0x60, 0x07,0x08,0x08,0x08,0x7F
    .byte 0x7F,0x40,0x7E,0x40,0x7F, 0x3F,0x20,0x3F,0x20,0x7F, 0x01,0x7F,0x48,0x48,0x30, 0x7F,0x48,0x30,0x00,0x7F
    .byte 0x7F,0x48,0x48,0x48,0x30, 0x22,0x41,0x49,0x49,0x3E, 0x7F,0x08,0x3E,0x41,0x3E, 0x46,0x29,0x19,0x09,0x7F
    .byte 0x7C,0x55,0x54,0x55,0x44

.Lfont_cyr_lo_5x7:
    .byte 0x20,0x54,0x54,0x54,0x78, 0x3E,0x45,0x45,0x45,0x38, 0x7C,0x54,0x54,0x54,0x28, 0x7C,0x04,0x04,0x04,0x04
    .byte 0x60,0x38,0x24,0x24,0x7C, 0x38,0x54,0x54,0x54,0x18, 0x44,0x38,0x7C,0x38,0x44, 0x44,0x54,0x54,0x54,0x28
    .byte 0x7C,0x20,0x10,0x08,0x7C, 0x7C,0x20,0x11,0x08,0x7C, 0x7C,0x10,0x28,0x44,0x00, 0x40,0x38,0x04,0x04,0x7C
    .byte 0x7C,0x08,0x10,0x08,0x7C, 0x7C,0x10,0x10,0x10,0x7C, 0x38,0x44,0x44,0x44,0x38, 0x7C,0x04,0x04,0x04,0x7C
    .byte 0x7C,0x14,0x14,0x14,0x08, 0x38,0x44,0x44,0x44,0x44, 0x04,0x04,0x7C,0x04,0x04, 0x0C,0x50,0x50,0x50,0x3C
    .byte 0x18,0x24,0x7E,0x24,0x18, 0x44,0x28,0x10,0x28,0x44, 0x3C,0x20,0x20,0x3C,0x40, 0x0C,0x10,0x10,0x10,0x7C
    .byte 0x7C,0x40,0x7C,0x40,0x7C, 0x3C,0x20,0x3C,0x20,0x5C, 0x04,0x7C,0x50,0x50,0x20, 0x7C,0x50,0x70,0x00,0x7C
    .byte 0x7C,0x50,0x50,0x50,0x20, 0x00,0x44,0x54,0x54,0x38, 0x7C,0x28,0x54,0x44,0x38, 0x48,0x34,0x14,0x14,0x7C
    .byte 0x38,0x55,0x54,0x55,0x18
