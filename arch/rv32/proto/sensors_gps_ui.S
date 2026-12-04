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
 * 5. Role-Split Russian UI + OTA Modals & 5-Surface Engine (Pure RV32IMAC)
 *    100% pixel-identical to ARMv7E-M across all 5 display geometries (0..4).
 *    Zero ROM mocks — driven purely by NodeState + weak runtime globals.
 * ============================================================================ */

.ifndef OTA_UI_IDLE
.equ OTA_UI_IDLE,               0
.equ OTA_UI_PROMPT,             1
.equ OTA_UI_RECEIVING,          2
.equ OTA_UI_VERIFYING,          3
.equ OTA_UI_READY,              4
.equ OTA_UI_ERROR,              5
.endif

.ifndef OTA_DECISION_NONE
.equ OTA_DECISION_NONE,         0
.equ OTA_DECISION_ACCEPT,       1
.equ OTA_DECISION_REJECT,       2
.endif

.ifndef UI_ACTION_OTA_ACCEPT
.equ UI_ACTION_OTA_ACCEPT,      0x81
.equ UI_ACTION_OTA_REJECT,      0x82
.endif

.ifndef UI_MSG_RING_CAP
.equ UI_MSG_RING_CAP,           4
.equ UI_MSG_STRIDE,             104
.equ UI_MSG_OFF_TS,             0
.equ UI_MSG_OFF_FROM,           4
.equ UI_MSG_OFF_TEXT,           36
.endif

.ifndef COMP_CONT_STRIDE_UI
.equ COMP_CONT_STRIDE_UI,       152
.endif

/* Additional RV32 UiState (32B) byte offsets in +28..31 */
.equ UI_ALERT_CODE,             28
.equ UI_UNREAD,                 29
.equ UI_MANUAL_OFF,             30

.equ UI_COMP_PAGES,             6
.equ UI_RPTR_PAGES,             5
.equ UI_HOME_AFTER_MS,          60000

.equ UI_PAGE_OTA_STATUS,        6
.equ UI_PAGE_BLE_PIN,           7
.equ UI_PAGE_OTA_PROMPT,        8

/* Canvas context offsets (32 bytes on stack) */
.equ CV_BUF,                    0
.equ CV_W,                      4
.equ CV_H,                      6
.equ CV_BY0,                    8
.equ CV_BY1,                    10
.equ CV_MODE,                   12
.equ CV_SCALE,                  13
.equ CV_STRIDE,                 14
.equ CV_FG,                     16
.equ CV_BG,                     18
.equ CV_ACC,                    20
.equ CV_DIM,                    22
.equ CV_CARDBG,                 24
.equ CV_CARDBD,                 26
.equ CV_XMAX,                   28
.equ CV_PAD,                    30

/* RGB565 Dark-Instrument Theme Palette */
.equ COL_TFT_BG,                0x0862
.equ COL_TFT_HDR,               0x10E4
.equ COL_TFT_CARDBG,            0x10E5
.equ COL_TFT_CARDBD,            0x29EB
.equ COL_TFT_FG,                0xF7BE
.equ COL_TFT_DIM,               0x8D39
.equ COL_TFT_COMP,              0x073F
.equ COL_TFT_RPTR,              0x072E
.equ COL_TFT_AMBER,             0xFD80
.equ COL_TFT_RED,               0xFA8A
.equ COL_TFT_BLE,               0x2BDF
.equ COL_TFT_BAROFF,            0x2189
.equ COL_TFT_DARKTXT,           0x0841

.weak g_ui_msg_count
.weak g_ui_msg_ring
.weak g_last_msg_from
.weak g_last_msg_text
.weak g_last_msg_ts
.weak g_ui_ota_state
.weak g_ui_ota_decision
.weak g_ui_ota_done
.weak g_ui_ota_total
.weak g_ui_ota_err
.weak g_ui_ota_ver
.weak g_ui_ota_src
.weak g_ui_ble_pin
.weak g_ui_ble_pin_active
.weak g_ui_noise_dbm
.weak g_ui_last_rssi
.weak g_ui_last_snr_x4
.weak g_ui_gps_sats
.weak g_ui_gps_valid
.weak g_ui_air_tx_permille
.weak g_ui_air_rx_permille
.weak g_ui_duty_pct
.weak g_ui_sleep_pct
.weak g_ts_ctx
.weak g_comp_tz_sec
.weak g_comp_ui_show_clock
.weak g_comp_contacts
.weak g_comp_contact_cnt
.weak g_comp_af

.section .bss.ui_rv32_state, "aw", @nobits
.balign 4
g_ui_last_st:       .word 0
g_ui_last_node:     .word 0
g_ui_last_ms:       .word 0
g_rv_last_press_ms: .word 0
.weak g_ui_msg_seen
g_ui_msg_seen:      .word 0

/* Weak-pointer table in .rodata so RV32 never emits out-of-range PCREL to 0x0! */
.section .rodata.ui_weak_ptrs, "a", @progbits
.balign 4
.Lw_msg_count:      .word g_ui_msg_count
.Lw_msg_seen:       .word g_ui_msg_seen
.Lw_msg_ring:       .word g_ui_msg_ring
.Lw_last_from:      .word g_last_msg_from
.Lw_last_text:      .word g_last_msg_text
.Lw_last_ts:        .word g_last_msg_ts
.Lw_ota_state:      .word g_ui_ota_state
.Lw_ota_decision:   .word g_ui_ota_decision
.Lw_ota_done:       .word g_ui_ota_done
.Lw_ota_total:      .word g_ui_ota_total
.Lw_ota_err:        .word g_ui_ota_err
.Lw_ota_ver:        .word g_ui_ota_ver
.Lw_ota_src:        .word g_ui_ota_src
.Lw_ble_pin:        .word g_ui_ble_pin
.Lw_ble_active:     .word g_ui_ble_pin_active
.Lw_noise_dbm:      .word g_ui_noise_dbm
.Lw_last_rssi:      .word g_ui_last_rssi
.Lw_gps_sats:       .word g_ui_gps_sats
.Lw_gps_valid:      .word g_ui_gps_valid
.Lw_air_tx:         .word g_ui_air_tx_permille
.Lw_air_rx:         .word g_ui_air_rx_permille
.Lw_duty_pct:       .word g_ui_duty_pct
.Lw_sleep_pct:      .word g_ui_sleep_pct
.Lw_ts_ctx:         .word g_ts_ctx
.Lw_tz_sec:         .word g_comp_tz_sec
.Lw_show_clk:       .word g_comp_ui_show_clock
.Lw_contacts:       .word g_comp_contacts
.Lw_contact_cnt:    .word g_comp_contact_cnt

/* ============================================================================
 * Button & Intent Handlers:
 *   mc_ui_btn_event(UiState *ui, u32 down, u32 now_ms) -> intent/action
 *   mc_ui_on_button(UiState *ui, u32 intent, u32 role, u32 now_ms) -> action
 *   mc_ui_handle_intent(UiState *ui, u32 intent, u32 role, u32 now_ms) -> action
 * ============================================================================ */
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
    lbu     t6, UI_ROLE(a0)
    li      t4, MC_ADV_TYPE_REPEATER
    beq     t6, t4, 1f
    li      t6, UI_COMP_PAGES
    j       .Lube_pc_ok
1:  li      t6, UI_RPTR_PAGES
.Lube_pc_ok:

    lbu     t0, UI_IS_DOWN(a0)
    beqz    a1, .Lube_up

    /* Button is DOWN */
    bnez    t0, .Lube_held
    li      t1, 1
    sb      t1, UI_IS_DOWN(a0)
    sw      a2, UI_DOWN_AT(a0)
    /* Check if OTA modal is active -> already awake! */
    la      t2, .Lw_ota_state; lw t2, 0(t2)
    beqz    t2, 2f
    lbu     t2, 0(t2)
    bnez    t2, .Lube_wake_upd
2:  lbu     t2, UI_SCREEN_MODE(a0)
    bnez    t2, .Lube_wake_upd
    lw      t3, UI_LIT_UNTIL(a0)
    beqz    t3, .Lube_wake_upd
    bltu    a2, t3, .Lube_wake_upd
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
    li      t1, 2                       /* BACK */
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
    li      t1, 1                       /* NEXT */

.Lube_dispatch:
    la      t3, g_rv_last_press_ms
    sw      a2, 0(t3)

    /* Check OTA modal intercept */
    la      t3, .Lw_ota_state; lw t3, 0(t3)
    beqz    t3, .Lube_no_ota
    lbu     t4, 0(t3)
    beqz    t4, .Lube_no_ota
    sb      zero, UI_WAKING(a0)
    li      t2, OTA_UI_PROMPT
    bne     t4, t2, .Lube_ota_other
    la      t4, .Lw_ota_decision; lw t4, 0(t4)
    li      t2, 3
    bne     t1, t2, .Lube_ota_rej
    beqz    t4, 3f
    li      t2, OTA_DECISION_ACCEPT
    sb      t2, 0(t4)
3:  li      a0, UI_ACTION_OTA_ACCEPT
    ret
.Lube_ota_rej:
    beqz    t4, 4f
    li      t2, OTA_DECISION_REJECT
    sb      t2, 0(t4)
4:  sb      zero, 0(t3)
    li      a0, UI_ACTION_OTA_REJECT
    ret
.Lube_ota_other:
    li      t2, OTA_UI_ERROR
    bne     t4, t2, .Lube_none
    sb      zero, 0(t3)
    li      a0, 1
    ret

.Lube_no_ota:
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

/* u32 mc_ui_on_button(UiState *ui=a0, u32 intent=a1, u32 role=a2, u32 now_ms=a3) -> action */
.section .text.mc_ui_on_button, "ax", @progbits
.balign 4
.globl mc_ui_on_button
.type mc_ui_on_button, @function
.globl mc_ui_handle_intent
.type mc_ui_handle_intent, @function
mc_ui_on_button:
mc_ui_handle_intent:
    beqz    a0, .Luob_zero
    beqz    a1, .Luob_zero
    sw      a3, UI_LAST_NOW(a0)

    /* Active OTA modal intercept */
    la      t0, .Lw_ota_state; lw t0, 0(t0)
    beqz    t0, .Luob_no_ota
    lbu     t1, 0(t0)
    beqz    t1, .Luob_no_ota

    la      t2, g_rv_last_press_ms; sw a3, 0(t2)
    lw      t2, UI_TIMEOUT(a0)
    bnez    t2, 1f; li t2, UI_DEF_TIMEOUT_MS
1:  add     t2, a3, t2; sw t2, UI_LIT_UNTIL(a0)
    sb      zero, UI_WAKING(a0)

    li      t2, OTA_UI_PROMPT
    bne     t1, t2, .Luob_ota_np
    la      t2, .Lw_ota_decision; lw t2, 0(t2)
    li      t3, 3
    bne     a1, t3, .Luob_ota_rej
    beqz    t2, 2f
    li      t3, OTA_DECISION_ACCEPT; sb t3, 0(t2)
2:  li      a0, UI_ACTION_OTA_ACCEPT
    ret
.Luob_ota_rej:
    beqz    t2, 3f
    li      t3, OTA_DECISION_REJECT; sb t3, 0(t2)
3:  sb      zero, 0(t0)
    li      a0, UI_ACTION_OTA_REJECT
    ret
.Luob_ota_np:
    li      t2, OTA_UI_ERROR
    bne     t1, t2, .Luob_zero
    sb      zero, 0(t0)
    j       .Luob_zero

.Luob_no_ota:
    li      t4, UI_RPTR_PAGES
    li      t5, MC_ADV_TYPE_CHAT
    bne     a2, t5, 4f
    li      t4, UI_COMP_PAGES
4:  lbu     t0, UI_SCREEN_MODE(a0)
    li      t1, 2
    beq     t0, t1, .Luob_zero
    la      t2, g_rv_last_press_ms; sw a3, 0(t2)
    bnez    t0, .Luob_step              /* manual mode */
    lw      t2, UI_TIMEOUT(a0)
    bnez    t2, 5f; li t2, UI_DEF_TIMEOUT_MS
5:  lw      t3, UI_LIT_UNTIL(a0)
    add     t2, a3, t2
    sw      t2, UI_LIT_UNTIL(a0)
    bgeu    a3, t3, .Luob_zero          /* dark screen -> wake only */

.Luob_step:
    lbu     t0, UI_PAGE_IDX(a0)
    li      t1, 1
    bne     a1, t1, 6f
    addi    t0, t0, 1
    bltu    t0, t4, 8f
    li      t0, 0
8:  sb      t0, UI_PAGE_IDX(a0)
    j       .Luob_zero
6:  li      t1, 2
    bne     a1, t1, 7f
    bnez    t0, 9f
    addi    t0, t4, -1
    j       10f
9:  addi    t0, t0, -1
10: sb      t0, UI_PAGE_IDX(a0)
    j       .Luob_zero
7:  li      t1, 3
    bne     a1, t1, .Luob_zero
    addi    a0, t0, 1
    ret
.Luob_zero:
    li      a0, 0
    ret
.size mc_ui_on_button, .-mc_ui_on_button


/* ============================================================================
 * 6. Multi-Surface Canvas Rasterizer, Typography & Formatters (Pure RV32IMAC)
 * ============================================================================ */
.section .text.mc_ui_render, "ax", @progbits
.balign 4

/* u32 _rv_u64_div32(u32 lo=a0, u32 hi=a1, u32 den=a2) -> quot_lo=a0 */
_rv_u64_div32:
    beqz    a2, .Lr64_z
    li      t0, 0                       /* rem */
    li      t1, 0                       /* quot */
    li      t2, 64
1:  srli    t3, a1, 31
    slli    t0, t0, 1
    or      t0, t0, t3
    srli    t3, a0, 31
    slli    a1, a1, 1
    or      a1, a1, t3
    slli    a0, a0, 1
    slli    t1, t1, 1
    bltu    t0, a2, 2f
    sub     t0, t0, a2
    ori     t1, t1, 1
2:  addi    t2, t2, -1
    bnez    t2, 1b
    mv      a0, t1
    ret
.Lr64_z:
    li      a0, 0
    ret

/* void _cv_hline(CvCtx *ctx=a0, i32 x0=a1, i32 x1_excl=a2, i32 y=a3, u32 col=a4) */
_cv_hline:
    bltz    a3, .Lhl_out
    lhu     t0, CV_BY0(a0)
    blt     a3, t0, .Lhl_out
    lhu     t1, CV_BY1(a0)
    bge     a3, t1, .Lhl_out

    bgez    a1, 1f; li a1, 0
1:  lhu     t1, CV_W(a0)
    ble     a2, t1, 2f; mv a2, t1
2:  bge     a1, a2, .Lhl_out

    lbu     t1, CV_MODE(a0)
    lw      t2, CV_BUF(a0)
    beqz    t1, .Lhl_oled
    li      t3, 3
    bgeu    t1, t3, .Lhl_epd

    /* Mode 1 & 2: RGB565 Big-Endian (2 bytes/px) */
    sub     t3, a3, t0
    lhu     t0, CV_STRIDE(a0)
    mul     t3, t3, t0
    add     t2, t2, t3
    slli    t3, a1, 1
    add     t2, t2, t3
    sub     t4, a2, a1
    srli    t5, a4, 8
3:  sb      t5, 0(t2)
    sb      a4, 1(t2)
    addi    t2, t2, 2
    addi    t4, t4, -1
    bnez    t4, 3b
    ret

.Lhl_oled:
    srli    t0, a3, 3
    slli    t0, t0, 7
    add     t2, t2, t0
    andi    t0, a3, 7
    li      t1, 1
    sll     t1, t1, t0
    beqz    a4, 5f
4:  add     t3, t2, a1
    lbu     t4, 0(t3)
    or      t4, t4, t1
    sb      t4, 0(t3)
    addi    a1, a1, 1
    bltu    a1, a2, 4b
    ret
5:  not     t1, t1
6:  add     t3, t2, a1
    lbu     t4, 0(t3)
    and     t4, t4, t1
    sb      t4, 0(t3)
    addi    a1, a1, 1
    bltu    a1, a2, 6b
    ret

.Lhl_epd:
    sub     t3, a3, t0
    lhu     t0, CV_STRIDE(a0)
    mul     t3, t3, t0
    add     t2, t2, t3
7:  srli    t0, a1, 3
    andi    t1, a1, 7
    li      t3, 0x80
    srl     t3, t3, t1
    add     t0, t2, t0
    lbu     t4, 0(t0)
    beqz    a4, 8f
    not     t5, t3
    and     t4, t4, t5
    j       9f
8:  or      t4, t4, t3
9:  sb      t4, 0(t0)
    addi    a1, a1, 1
    bltu    a1, a2, 7b
.Lhl_out:
    ret

/* void _cv_pset(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, u32 col=a3) */
_cv_pset:
    mv      a4, a3
    mv      a3, a2
    addi    a2, a1, 1
    j       _cv_hline

/* void _cv_fill_rect(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, i32 w=a3, i32 h=a4, u32 col=a5) */
_cv_fill_rect:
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
    add     s2, a1, a3                  /* x1 */
    mv      s3, a2                      /* cur_y */
    add     s4, a2, a4                  /* y1 */
    mv      s5, a5
    lhu     t0, CV_BY0(s0)
    bge     s3, t0, 1f; mv s3, t0
1:  lhu     t0, CV_BY1(s0)
    ble     s4, t0, 2f; mv s4, t0
2:  bge     s3, s4, 3f
    mv      a0, s0; mv a1, s1; mv a2, s2; mv a3, s3; mv a4, s5
    call    _cv_hline
    addi    s3, s3, 1
    j       2b
3:  lw      ra, 28(sp)
    lw      s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp)
    addi    sp, sp, 32
.Lfr_ret:
    ret

/* void _cv_round_fill(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, i32 w=a3, i32 h=a4, u32 col=a5) */
_cv_round_fill:
    li      t0, 4
    blt     a3, t0, _cv_fill_rect
    blt     a4, t0, _cv_fill_rect
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp); sw s5, 4(sp); sw s6, 0(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5
    li      s6, 0
.Lrf_lp:
    bge     s6, s4, .Lrf_done
    li      t1, 0                       /* inset */
    beqz    s6, .Lrf_in1
    addi    t2, s4, -1
    beq     s6, t2, .Lrf_in1
    li      t3, 16
    blt     s4, t3, .Lrf_draw
    li      t2, 1
    beq     s6, t2, .Lrf_in2
    addi    t2, s4, -2
    bne     s6, t2, .Lrf_draw
.Lrf_in2:
    li      t1, 1
    j       .Lrf_draw
.Lrf_in1:
    li      t1, 1
    li      t3, 16
    blt     s4, t3, .Lrf_draw
    li      t1, 2
.Lrf_draw:
    mv      a0, s0
    add     a1, s1, t1
    add     a2, s1, s3
    sub     a2, a2, t1
    add     a3, s2, s6
    mv      a4, s5
    call    _cv_hline
    addi    s6, s6, 1
    j       .Lrf_lp
.Lrf_done:
    lw      ra, 28(sp)
    lw      s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp); lw s6, 0(sp)
    addi    sp, sp, 32
    ret

/* void _cv_stroke_round(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, i32 w=a3, i32 h=a4, u32 col=a5) */
_cv_stroke_round:
    li      t0, 3
    blt     a3, t0, .Lsr_ret
    blt     a4, t0, .Lsr_ret
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp); sw s5, 4(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5

    mv      a0, s0; addi a1, s1, 1; add a2, s1, s3; addi a2, a2, -1; mv a3, s2; mv a4, s5
    call    _cv_hline
    mv      a0, s0; addi a1, s1, 1; add a2, s1, s3; addi a2, a2, -1; add a3, s2, s4; addi a3, a3, -1; mv a4, s5
    call    _cv_hline
    mv      a0, s0; mv a1, s1; addi a2, s2, 1; li a3, 1; addi a4, s4, -2; mv a5, s5
    call    _cv_fill_rect
    mv      a0, s0; add a1, s1, s3; addi a1, a1, -1; addi a2, s2, 1; li a3, 1; addi a4, s4, -2; mv a5, s5
    call    _cv_fill_rect

    lw      ra, 28(sp)
    lw      s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp)
    addi    sp, sp, 32
.Lsr_ret:
    ret

/* void _cv_card(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, i32 w=a3, i32 h=a4) */
_cv_card:
    lbu     t0, CV_MODE(a0)
    beqz    t0, .Lcd_ret
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    li      t1, 3
    bgeu    t0, t1, .Lcd_bd
    lhu     a5, CV_CARDBG(s0)
    call    _cv_round_fill
.Lcd_bd:
    mv      a0, s0; mv a1, s1; mv a2, s2; mv a3, s3; mv a4, s4; lhu a5, CV_CARDBD(s0)
    call    _cv_stroke_round
    lw      ra, 28(sp)
    lw      s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp)
    addi    sp, sp, 32
.Lcd_ret:
    ret

/* Decode one UTF-8 codepoint from *str_ptr (a0) -> a0=next_ptr, a1=glyph5_ptr, a2=adv_1x */
_cv_next_glyph:
    lbu     t0, 0(a0)
    bnez    t0, 1f
    li      a1, 0; li a2, 0; ret
1:  addi    a0, a0, 1
    li      t1, 0xD0; beq t0, t1, .Lng_d0
    li      t1, 0xD1; beq t0, t1, .Lng_d1
    li      t1, 0xC2; beq t0, t1, .Lng_c2
    li      t1, 0xE2; beq t0, t1, .Lng_e2
    li      t1, 0xF0; bltu t0, t1, .Lng_chk_e0
    li      t1, 0xF7; bgtu t0, t1, .Lng_unk
    li      t2, 3
2:  lbu     t3, 0(a0)
    andi    t3, t3, 0xC0
    li      t1, 0x80; bne t3, t1, 3f
    addi    a0, a0, 1
    addi    t2, t2, -1; bnez t2, 2b
3:  la      a1, .Lglyph_flame_5x7; li a2, 6; ret

.Lng_c2:
    lbu     t2, 0(a0)
    beqz    t2, .Lng_unk
    addi    a0, a0, 1
    li      t1, 0xB7; bne t2, t1, .Lng_unk
    la      a1, .Lglyph_middot_5x7; li a2, 4; ret

.Lng_e2:
    li      t2, 2
4:  lbu     t3, 0(a0)
    andi    t3, t3, 0xC0
    li      t1, 0x80; bne t3, t1, 5f
    addi    a0, a0, 1
    addi    t2, t2, -1; bnez t2, 4b
5:  la      a1, .Lglyph_middot_5x7; li a2, 4; ret

.Lng_chk_e0:
    li      t1, 0xE0; bltu t0, t1, .Lng_ascii
    li      t1, 0xEF; bgtu t0, t1, .Lng_unk
    li      t2, 2
6:  lbu     t3, 0(a0)
    andi    t3, t3, 0xC0
    li      t1, 0x80; bne t3, t1, .Lng_unk
    addi    a0, a0, 1
    addi    t2, t2, -1; bnez t2, 6b
    j       .Lng_unk

.Lng_ascii:
    li      t1, 0x20; bltu t0, t1, .Lng_unk
    li      t1, 0x7E; bgtu t0, t1, .Lng_unk
    li      a2, 6
    li      t1, ' '; bne t0, t1, 10f; li a2, 4
10: li      t1, '.'; bne t0, t1, 11f; li a2, 4
11: li      t1, ':'; bne t0, t1, 12f; li a2, 4
12: li      t1, '!'; bne t0, t1, 13f; li a2, 4
13: li      t1, ','; bne t0, t1, 14f; li a2, 4
14: addi    t0, t0, -0x20
    la      t2, .Lfont_ascii_5x7
    slli    t3, t0, 2
    add     t3, t3, t0
    add     a1, t2, t3
    ret

.Lng_d0:
    lbu     t2, 0(a0)
    beqz    t2, .Lng_unk
    addi    a0, a0, 1
    li      t1, 0x81; bne t2, t1, 7f
    li      t2, 32; j .Lng_cyr_up
7:  li      t1, 0x90; bltu t2, t1, .Lng_unk
    li      t1, 0xAF; bgtu t2, t1, 8f
    addi    t2, t2, -0x90; j .Lng_cyr_up
8:  li      t1, 0xB0; bltu t2, t1, .Lng_unk
    li      t1, 0xBF; bgtu t2, t1, .Lng_unk
    addi    t2, t2, -0xB0; j .Lng_cyr_lo

.Lng_d1:
    lbu     t2, 0(a0)
    beqz    t2, .Lng_unk
    addi    a0, a0, 1
    li      t1, 0x91; bne t2, t1, 9f
    li      t2, 32; j .Lng_cyr_lo
9:  li      t1, 0x80; bltu t2, t1, .Lng_unk
    li      t1, 0x8F; bgtu t2, t1, .Lng_unk
    addi    t2, t2, (-0x80 + 16); j .Lng_cyr_lo

.Lng_cyr_up:
    la      t3, .Lfont_cyr_5x7
    slli    t4, t2, 2; add t4, t4, t2; add a1, t3, t4; li a2, 6; ret
.Lng_cyr_lo:
    la      t3, .Lfont_cyr_lo_5x7
    slli    t4, t2, 2; add t4, t4, t2; add a1, t3, t4; li a2, 6; ret
.Lng_unk:
    la      a1, (.Lfont_ascii_5x7 + 31 * 5); li a2, 6; ret

/* u32 _cv_utf8_width(const char *s=a0, u32 scale=a1) -> a0 */
_cv_utf8_width:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp); sw s2, 0(sp)
    mv      s0, a1; li s1, 0; li s2, 0
    beqz    a0, 2f
1:  call    _cv_next_glyph
    beqz    a1, 2f
    add     s1, s1, a2
    addi    s2, s2, 1
    j       1b
2:  beqz    s2, 3f
    addi    s1, s1, -1
3:  mul     a0, s1, s0
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); lw s2, 0(sp)
    addi    sp, sp, 16
    ret

/* _gl_bit(glyph5=a0, col=a1, row=a2) -> a0 (0/1) */
_gl_bit:
    bltz    a1, 1f; li t0, 5; bge a1, t0, 1f
    bltz    a2, 1f; li t0, 7; bge a2, t0, 1f
    add     t0, a0, a1
    lbu     t0, 0(t0)
    srl     t0, t0, a2
    andi    a0, t0, 1
    ret
1:  li      a0, 0; ret

/* void _cv_draw_glyph(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, const u8 *glyph5=a3, u32 col=a4) */
_cv_draw_glyph:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    lbu     s5, CV_SCALE(s0)
    bnez    s5, 1f; li s5, 1
1:  li      t0, 7; mul t0, t0, s5; add t0, t0, s2
    lhu     t1, CV_BY0(s0); ble t0, t1, .Ldg_done
    lhu     t1, CV_BY1(s0); bge s2, t1, .Ldg_done

    li      t0, 1
    bne     s5, t0, .Ldg_scaled

    li      s6, 0
2:  add     t0, s3, s6
    lbu     s7, 0(t0)
    beqz    s7, 5f
    li      t2, 0
3:  srl     t1, s7, t2
    andi    t1, t1, 1
    beqz    t1, 4f
    sw      t2, 0(sp)
    mv      a0, s0; add a1, s1, s6; add a2, s2, t2; mv a3, s4
    call    _cv_pset
    lw      t2, 0(sp)
4:  addi    t2, t2, 1; li t0, 7; bltu t2, t0, 3b
5:  addi    s6, s6, 1; li t0, 5; bltu s6, t0, 2b
    j       .Ldg_done

.Ldg_scaled:
    li      s6, 0                       /* col 0..4 */
.Ldg_sc_c:
    li      s7, 0                       /* row 0..6 */
.Ldg_sc_r:
    mv      a0, s3; mv a1, s6; mv a2, s7; call _gl_bit
    beqz    a0, .Ldg_smooth
    mul     a1, s6, s5; add a1, a1, s1
    mul     a2, s7, s5; add a2, a2, s2
    mv      a0, s0; mv a3, s5; mv a4, s5; mv a5, s4
    call    _cv_fill_rect
    j       .Ldg_sc_nxt

.Ldg_smooth:
    /* TL: L=1 && U=1 && UL=0 */
    mv      a0, s3; addi a1, s6, -1; mv a2, s7; call _gl_bit; beqz a0, .Ldg_tr
    mv      a0, s3; mv a1, s6; addi a2, s7, -1; call _gl_bit; beqz a0, .Ldg_tr
    mv      a0, s3; addi a1, s6, -1; addi a2, s7, -1; call _gl_bit; bnez a0, .Ldg_tr
    mul     a1, s6, s5; add a1, a1, s1; mul a2, s7, s5; add a2, a2, s2; mv a0, s0; mv a3, s4; call _cv_pset
.Ldg_tr:
    /* TR: R=1 && U=1 && UR=0 */
    mv      a0, s3; addi a1, s6, 1; mv a2, s7; call _gl_bit; beqz a0, .Ldg_bl
    mv      a0, s3; mv a1, s6; addi a2, s7, -1; call _gl_bit; beqz a0, .Ldg_bl
    mv      a0, s3; addi a1, s6, 1; addi a2, s7, -1; call _gl_bit; bnez a0, .Ldg_bl
    mul     a1, s6, s5; add a1, a1, s1; add a1, a1, s5; addi a1, a1, -1
    mul     a2, s7, s5; add a2, a2, s2; mv a0, s0; mv a3, s4; call _cv_pset
.Ldg_bl:
    /* BL: L=1 && D=1 && DL=0 */
    mv      a0, s3; addi a1, s6, -1; mv a2, s7; call _gl_bit; beqz a0, .Ldg_br
    mv      a0, s3; mv a1, s6; addi a2, s7, 1; call _gl_bit; beqz a0, .Ldg_br
    mv      a0, s3; addi a1, s6, -1; addi a2, s7, 1; call _gl_bit; bnez a0, .Ldg_br
    mul     a1, s6, s5; add a1, a1, s1
    mul     a2, s7, s5; add a2, a2, s2; add a2, a2, s5; addi a2, a2, -1; mv a0, s0; mv a3, s4; call _cv_pset
.Ldg_br:
    /* BR: R=1 && D=1 && DR=0 */
    mv      a0, s3; addi a1, s6, 1; mv a2, s7; call _gl_bit; beqz a0, .Ldg_sc_nxt
    mv      a0, s3; mv a1, s6; addi a2, s7, 1; call _gl_bit; beqz a0, .Ldg_sc_nxt
    mv      a0, s3; addi a1, s6, 1; addi a2, s7, 1; call _gl_bit; bnez a0, .Ldg_sc_nxt
    mul     a1, s6, s5; add a1, a1, s1; add a1, a1, s5; addi a1, a1, -1
    mul     a2, s7, s5; add a2, a2, s2; add a2, a2, s5; addi a2, a2, -1; mv a0, s0; mv a3, s4; call _cv_pset

.Ldg_sc_nxt:
    addi    s7, s7, 1; li t0, 7; bltu s7, t0, .Ldg_sc_r
    addi    s6, s6, 1; li t0, 5; bltu s6, t0, .Ldg_sc_c

.Ldg_done:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp)
    addi    sp, sp, 48
    ret

/* i32 _cv_text_col(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, const char *s=a3, u32 col=a4) -> end_x */
_cv_text_col:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    beqz    s3, .Ltc_done
    lbu     s5, CV_SCALE(s0); bnez s5, 1f; li s5, 1
1:  lhu     s6, CV_XMAX(s0)
.Ltc_lp:
    mv      a0, s3; call _cv_next_glyph
    beqz    a1, .Ltc_done
    mv      s3, a0
    addi    t0, a2, -1; mul t0, t0, s5; add t0, t0, s1
    bgtu    t0, s6, .Ltc_done
    mul     s7, a2, s5
    mv      a3, a1; mv a0, s0; mv a1, s1; mv a2, s2; mv a4, s4
    call    _cv_draw_glyph
    add     s1, s1, s7
    j       .Ltc_lp
.Ltc_done:
    mv      a0, s1
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp)
    addi    sp, sp, 48
    ret

_cv_text_fg:
    lhu     a4, CV_FG(a0)
    j       _cv_text_col

/* _cv_right_col(ctx=a0, right_x=a1, y=a2, s=a3, col=a4) */
_cv_right_col:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp); sw s5, 4(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    mv      a0, s3; lbu a1, CV_SCALE(s0); call _cv_utf8_width
    sub     a1, s1, a0
    bgez    a1, 1f; li a1, 0
1:  lhu     s5, CV_XMAX(s0)
    sh      s1, CV_XMAX(s0)
    mv      a0, s0; mv a2, s2; mv a3, s3; mv a4, s4
    call    _cv_text_col
    sh      s5, CV_XMAX(s0)
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp)
    addi    sp, sp, 32
    ret

/* _cv_center_col(ctx=a0, cx=a1, y=a2, s=a3, col=a4) */
_cv_center_col:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    mv      a0, s3; lbu a1, CV_SCALE(s0); call _cv_utf8_width
    srli    a0, a0, 1
    sub     a1, s1, a0
    bgez    a1, 1f; li a1, 0
1:  mv      a0, s0; mv a2, s2; mv a3, s3; mv a4, s4
    call    _cv_text_col
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp)
    addi    sp, sp, 32
    ret

/* _cv_kv_row(ctx=a0, x0=a1, x1=a2, y=a3, lbl=a4, val=a5) */
_cv_kv_row:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp); sw s5, 4(sp); sw s6, 0(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5

    mv      a0, s0; mv a1, s2; mv a2, s3; mv a3, s5; lhu a4, CV_FG(s0)
    call    _cv_right_col

    mv      a0, s5; lbu a1, CV_SCALE(s0); call _cv_utf8_width
    sub     t0, s2, a0; addi t0, t0, -4
    bge     t0, s1, 1f; mv t0, s1
1:  lhu     s6, CV_XMAX(s0)
    sh      t0, CV_XMAX(s0)
    mv      a0, s0; mv a1, s1; mv a2, s3; mv a3, s4; lhu a4, CV_DIM(s0)
    call    _cv_text_col
    sh      s6, CV_XMAX(s0)

    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp); lw s6, 0(sp)
    addi    sp, sp, 32
    ret

/* _cv_draw_wrapped(ctx=a0, x=a1, y=a2, max_w=a3, step_and_lines=a4, text=a5) -> lines */
_cv_draw_wrapped:
    addi    sp, sp, -160
    sw      ra, 156(sp); sw s0, 152(sp); sw s1, 148(sp); sw s2, 144(sp); sw s3, 140(sp)
    sw      s4, 136(sp); sw s5, 132(sp); sw s6, 128(sp); sw s7, 124(sp)
    /* [sp+0..99] line buf, [sp+100] fit_ptr, [sp+104] last_space, [sp+108] line_idx, [sp+112] max_lines, [sp+116] next_start */
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    slli    s4, a4, 16; srli s4, s4, 16 /* line_step */
    srli    t0, a4, 16; sw t0, 112(sp)  /* max_lines */
    mv      s5, a5                      /* text */
    sw      zero, 108(sp)
    beqz    s5, .Ldw_done

.Ldw_line_lp:
    lw      t0, 108(sp); lw t1, 112(sp)
    bgeu    t0, t1, .Ldw_done
1:  lbu     t0, 0(s5)
    li      t1, ' '; beq t0, t1, 2f
    li      t1, '\r'; bne t0, t1, 3f
2:  addi    s5, s5, 1; j 1b
3:  beqz    t0, .Ldw_done
    li      t1, '\n'; bne t0, t1, 4f
    addi    s5, s5, 1; add s2, s2, s4
    lw      t0, 108(sp); addi t0, t0, 1; sw t0, 108(sp)
    j       .Ldw_line_lp
4:  mv      s6, s5                      /* scan_p */
    li      s7, 0                       /* cur_w */
    sw      zero, 104(sp)               /* last_space */
    sw      s5, 100(sp)                 /* fit_ptr */

.Ldw_scan:
    lbu     t0, 0(s6)
    bnez    t0, 5f
    mv      a1, s6; sw s6, 116(sp); j .Ldw_emit
5:  li      t1, '\n'; bne t0, t1, 6f
    mv      a1, s6; addi t0, s6, 1; sw t0, 116(sp); j .Ldw_emit
6:  li      t1, ' '; bne t0, t1, 7f
    sw      s6, 104(sp)
7:  mv      a0, s6; call _cv_next_glyph
    lbu     t3, CV_SCALE(s0); bnez t3, 8f; li t3, 1
8:  addi    t1, a2, -1; mul t1, t1, t3; add t1, t1, s7
    bgt     t1, s3, .Ldw_wrap
    mul     t2, a2, t3; add s7, s7, t2
    sw      a0, 100(sp); mv s6, a0
    j       .Ldw_scan

.Ldw_wrap:
    lw      t1, 108(sp); addi t1, t1, 1; lw t2, 112(sp)
    bgeu    t1, t2, .Ldw_hard
    lw      a1, 104(sp)
    beqz    a1, .Ldw_hard
    addi    t2, a1, 1; sw t2, 116(sp)
    j       .Ldw_emit
.Ldw_hard:
    lw      a1, 100(sp)
    bne     a1, s5, 9f; mv a1, a0
9:  sw      a1, 116(sp)

.Ldw_emit:
    sub     t2, a1, s5
    li      t3, 96; bleu t2, t3, 10f; mv t2, t3
10: mv      t3, sp; li t0, 0
11: bgeu    t0, t2, 12f
    add     t4, s5, t0; lbu t4, 0(t4)
    add     t5, t3, t0; sb t4, 0(t5)
    addi    t0, t0, 1; j 11b
12: add     t5, t3, t0; sb zero, 0(t5)

    lhu     s6, CV_XMAX(s0)
    add     t0, s1, s3; lhu t1, CV_W(s0)
    ble     t0, t1, 13f; mv t0, t1
13: sh      t0, CV_XMAX(s0)
    mv      a0, s0; mv a1, s1; mv a2, s2; mv a3, sp
    call    _cv_text_fg
    sh      s6, CV_XMAX(s0)

    add     s2, s2, s4
    lw      s5, 116(sp)
    lw      t0, 108(sp); addi t0, t0, 1; sw t0, 108(sp)
    j       .Ldw_line_lp

.Ldw_done:
    lw      a0, 108(sp)
    lw      ra, 156(sp); lw s0, 152(sp); lw s1, 148(sp); lw s2, 144(sp); lw s3, 140(sp)
    lw      s4, 136(sp); lw s5, 132(sp); lw s6, 128(sp); lw s7, 124(sp)
    addi    sp, sp, 160
    ret

/* ----------------------------------------------------------------------------
 * Formatters & Data Resolvers
 * ---------------------------------------------------------------------------- */
_fmt_chr:
    sb      a1, 0(a0)
    addi    a0, a0, 1
    sb      zero, 0(a0)
    ret

_fmt_cstr:
1:  lbu     t0, 0(a1); sb t0, 0(a0)
    addi    a1, a1, 1; addi a0, a0, 1
    bnez    t0, 1b
    addi    a0, a0, -1
    ret

_fmt_utf8_trunc:
    mv      t4, a0                      /* dst */
    mv      t5, a1                      /* src */
    mv      t6, a2                      /* max_bytes */
    beqz    t5, 3f
1:  lbu     t0, 0(t5); beqz t0, 3f
    li      t1, 1; li t2, 0xC0; bltu t0, t2, 2f
    li      t1, 2; li t2, 0xE0; bltu t0, t2, 2f
    li      t1, 3; li t2, 0xF0; bltu t0, t2, 2f
    li      t1, 4
2:  bgtu    t1, t6, 3f
    sub     t6, t6, t1
4:  lbu     t0, 0(t5); sb t0, 0(t4)
    addi    t5, t5, 1; addi t4, t4, 1
    addi    t1, t1, -1; bnez t1, 4b
    j       1b
3:  sb      zero, 0(t4)
    mv      a0, t4
    ret

_fmt_u32_p:
    addi    sp, sp, -16
    bnez    a1, 1f
    li      t0, '0'; sb t0, 0(a0); addi a0, a0, 1; sb zero, 0(a0)
    addi    sp, sp, 16; ret
1:  li      t1, 0; li t2, 10
2:  remu    t3, a1, t2; divu a1, a1, t2
    addi    t3, t3, '0'; add t4, sp, t1; sb t3, 0(t4); addi t1, t1, 1
    bnez    a1, 2b
3:  addi    t1, t1, -1; add t4, sp, t1; lbu t3, 0(t4)
    sb      t3, 0(a0); addi a0, a0, 1
    bnez    t1, 3b
    sb      zero, 0(a0)
    addi    sp, sp, 16
    ret

_fmt_i32_p:
    bgez    a1, _fmt_u32_p
    li      t0, '-'; sb t0, 0(a0); addi a0, a0, 1
    neg     a1, a1
    j       _fmt_u32_p

_fmt_2d:
    li      t0, 10
    divu    t1, a1, t0; remu t2, a1, t0
    addi    t1, t1, '0'; addi t2, t2, '0'
    sb      t1, 0(a0); sb t2, 1(a0); sb zero, 2(a0)
    addi    a0, a0, 2
    ret

_fmt_freq_mhz:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp)
    li      t0, 1000
    divu    t1, a1, t0
    divu    a1, t1, t0
    remu    s0, t1, t0
    call    _fmt_u32_p
    beqz    s0, .Lff_done
    li      t0, '.'; sb t0, 0(a0); addi a0, a0, 1
    li      t0, 100; divu t1, s0, t0; remu s0, s0, t0; addi t1, t1, '0'; sb t1, 0(a0); addi a0, a0, 1
    li      t0, 10;  divu t1, s0, t0; remu s0, s0, t0; addi t1, t1, '0'; sb t1, 0(a0); addi a0, a0, 1
    addi    s0, s0, '0'; sb s0, 0(a0); addi a0, a0, 1
1:  lbu     t1, -1(a0); li t0, '0'; bne t1, t0, 2f
    addi    a0, a0, -1; j 1b
2:  sb      zero, 0(a0)
.Lff_done:
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_bw_khz:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp)
    li      t0, 100; divu t1, a1, t0
    li      t0, 10;  divu a1, t1, t0; remu s0, t1, t0
    call    _fmt_u32_p
    beqz    s0, 1f
    li      t0, '.'; sb t0, 0(a0); addi s0, s0, '0'; sb s0, 1(a0); sb zero, 2(a0); addi a0, a0, 2
1:  lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_ble_pin6:
    la      t0, .Lw_ble_pin; lw t0, 0(t0)
    li      t1, 0; beqz t0, 1f; lw t1, 0(t0)
1:  li      t2, 1000000; remu t1, t1, t2
    li      t2, 10; li t3, 6
2:  remu    t4, t1, t2; divu t1, t1, t2
    addi    t4, t4, '0'; addi t3, t3, -1
    mv      t5, t3; li t0, 3; bltu t3, t0, 3f; addi t5, t3, 1
3:  add     t5, a0, t5; sb t4, 0(t5)
    bnez    t3, 2b
    li      t0, ' '; sb t0, 3(a0)
    sb      zero, 7(a0); addi a0, a0, 7; ret

_fmt_volts:
    bnez    a1, 1f
    sb      zero, 0(a0); ret
1:  addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s1, a2
    addi    a1, a1, 5; li t0, 10; divu a1, a1, t0
    li      t0, 100; remu s0, a1, t0; divu a1, a1, t0
    call    _fmt_u32_p
    li      t0, '.'; sb t0, 0(a0); addi a0, a0, 1
    mv      a1, s0; call _fmt_2d
    beqz    s1, 2f
    li      t0, ' '; sb t0, 0(a0); addi a0, a0, 1
2:  la      a1, .Ls_v_cyr; call _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret

_fmt_udeg:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    bgez    a1, 1f
    li      t0, '-'; sb t0, 0(a0); addi a0, a0, 1; neg a1, a1
1:  li      t0, 1000000; remu s0, a1, t0; divu a1, a1, t0
    li      t0, 10; divu s0, s0, t0
    call    _fmt_u32_p
    li      t0, '.'; sb t0, 0(a0); addi a0, a0, 1
    li      t0, 10000; li t1, 5; li t2, 10
2:  divu    t3, s0, t0; remu s0, s0, t0; addi t3, t3, '0'; sb t3, 0(a0); addi a0, a0, 1
    divu    t0, t0, t2; addi t1, t1, -1; bnez t1, 2b
    sb      zero, 0(a0)
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_uptime:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    li      t0, 60000; divu s0, a1, t0
    li      t0, 60; bgeu s0, t0, 1f
    mv      a1, s0; call _fmt_u32_p
    la      a1, .Ls_m_cyr; call _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret
1:  li      t0, 1440; bgeu s0, t0, 2f
    li      t0, 60; divu a1, s0, t0; remu s0, s0, t0
    call    _fmt_u32_p; la a1, .Ls_h_sp_cyr; call _fmt_cstr
    mv      a1, s0; call _fmt_u32_p; la a1, .Ls_m_cyr; call _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret
2:  li      t0, 1440; divu a1, s0, t0; remu s0, s0, t0
    li      t0, 60; divu s0, s0, t0
    call    _fmt_u32_p; la a1, .Ls_d_sp_cyr; call _fmt_cstr
    mv      a1, s0; call _fmt_u32_p; la a1, .Ls_h_cyr; call _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_hex:
    la      t0, .Lhex_chars
1:  beqz    a2, 2f
    lbu     t1, 0(a1); addi a1, a1, 1
    srli    t2, t1, 4; add t2, t0, t2; lbu t2, 0(t2); sb t2, 0(a0)
    andi    t2, t1, 15; add t2, t0, t2; lbu t2, 0(t2); sb t2, 1(a0)
    addi    a0, a0, 2; addi a2, a2, -1; j 1b
2:  sb      zero, 0(a0); ret

_fmt_snr_q4:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    slli    a1, a1, 24; srai a1, a1, 24
    blez    a1, 1f
    li      t0, '+'; sb t0, 0(a0); addi a0, a0, 1; j 2f
1:  bgez    a1, 2f
    li      t0, '-'; sb t0, 0(a0); addi a0, a0, 1; neg a1, a1
2:  li      t0, 10; mul a1, a1, t0; srli t1, a1, 2
    divu    a1, t1, t0; remu s0, t1, t0
    call    _fmt_u32_p
    li      t0, '.'; sb t0, 0(a0); addi s0, s0, '0'; sb s0, 1(a0); sb zero, 2(a0); addi a0, a0, 2
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_permille_pct:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    li      t0, 10; remu s0, a1, t0; divu a1, a1, t0
    call    _fmt_u32_p
    li      t0, '.'; sb t0, 0(a0); addi s0, s0, '0'; sb s0, 1(a0)
    li      t0, '%'; sb t0, 2(a0); sb zero, 3(a0); addi a0, a0, 3
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_msg_ts:
    beqz    a2, .Lfts_e
    lw      t0, NODE_OFF_RTC_SEC(a1)
    beqz    t0, .Lfts_e
    bltu    t0, a2, .Lfts_e
    addi    sp, sp, -16; sw ra, 12(sp)
    sub     t0, t0, a2
    li      t1, 60; bgeu t0, t1, 1f
    la      a1, .Ls_lt1m; call _fmt_cstr; lw ra, 12(sp); addi sp, sp, 16; ret
1:  li      t1, 3600; bgeu t0, t1, 2f
    li      t1, 60; divu a1, t0, t1; call _fmt_u32_p
    la      a1, .Ls_m_cyr; call _fmt_cstr; lw ra, 12(sp); addi sp, sp, 16; ret
2:  li      t1, 86400; bgeu t0, t1, 3f
    li      t1, 3600; divu a1, t0, t1; call _fmt_u32_p
    la      a1, .Ls_h_cyr; call _fmt_cstr; lw ra, 12(sp); addi sp, sp, 16; ret
3:  li      t1, 86400; divu a1, t0, t1; call _fmt_u32_p
    la      a1, .Ls_d_cyr; call _fmt_cstr; lw ra, 12(sp); addi sp, sp, 16; ret
.Lfts_e:
    sb      zero, 0(a0); ret

_ui_get_msg:
    la      t0, .Lw_msg_count; lw t0, 0(t0)
    la      t1, .Lw_msg_ring;  lw t1, 0(t1)
    beqz    t0, .Lugm_fb; beqz t1, .Lugm_fb
    lw      t2, 0(t0); beqz t2, .Lugm_fb
    mv      t3, t2; li t4, UI_MSG_RING_CAP; bleu t3, t4, 1f; mv t3, t4
1:  bgeu    a0, t3, .Lugm_no
    addi    t0, t2, -1; sub t0, t0, a0; andi t0, t0, (UI_MSG_RING_CAP - 1)
    li      t2, UI_MSG_STRIDE; mul t0, t0, t2; add t1, t1, t0
    lbu     t2, UI_MSG_OFF_TEXT(t1); beqz t2, .Lugm_no
    lw      t2, UI_MSG_OFF_TS(t1); sw t2, 0(a3)
    addi    t2, t1, UI_MSG_OFF_FROM; sw t2, 0(a1)
    addi    t2, t1, UI_MSG_OFF_TEXT; sw t2, 0(a2)
    mv      a0, t3; ret
.Lugm_fb:
    bnez    a0, .Lugm_no
    la      t1, .Lw_last_text; lw t1, 0(t1); beqz t1, .Lugm_no
    lbu     t2, 0(t1); beqz t2, .Lugm_no
    sw      t1, 0(a2)
    la      t0, .Lw_last_from; lw t0, 0(t0); bnez t0, 2f; la t0, .Ls_empty
2:  sw      t0, 0(a1)
    li      t2, 0; la t0, .Lw_last_ts; lw t0, 0(t0); beqz t0, 3f; lw t2, 0(t0)
3:  sw      t2, 0(a3)
    li      a0, 1; ret
.Lugm_no:
    li      a0, 0; ret

/* _fmt_nbr_entry(node=a0, idx=a1, buf_l=a2, buf_r=a3, wide=a4) */
_fmt_nbr_entry:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp)
    li      t0, NEIGHBOR_STRIDE; mul t0, a1, t0
    addi    t1, a0, NODE_OFF_NEIGHBORS; add s0, t1, t0 /* nbr_ptr */
    mv      s1, a2; mv s2, a3; mv s3, a4
    li      s4, 0                       /* matched name */

    la      t0, .Lw_contact_cnt; lw t0, 0(t0)
    la      t1, .Lw_contacts;    lw t1, 0(t1)
    beqz    t0, .Lfne_resv; beqz t1, .Lfne_resv
    lw      t0, 0(t0); li t2, 128; bleu t0, t2, 1f; mv t0, t2
1:  li      t2, 0
2:  bgeu    t2, t0, .Lfne_resv
    lw      t3, 0(t1); lw t4, 0(s0); bne t3, t4, 3f
    lw      t3, 4(t1); lw t4, 4(s0); bne t3, t4, 3f
    lbu     t3, 32(t1); beqz t3, 3f
    addi    s4, t1, 32; j .Lfne_l
3:  addi    t1, t1, COMP_CONT_STRIDE_UI; addi t2, t2, 1; j 2b

.Lfne_resv:
    lbu     t0, 40(s0); beqz t0, .Lfne_l; addi s4, s0, 40
.Lfne_l:
    beqz    s4, .Lfne_hex
    mv      a0, s1; mv a1, s4
    li      a2, 14; beqz s3, 4f; li a2, 18
4:  call    _fmt_utf8_trunc
    beqz    s3, .Lfne_r
    sub     t0, a0, s1; li t1, 10; bgtu t0, t1, .Lfne_r
    la      a1, .Ls_dot_id; call _fmt_cstr
    mv      a1, s0; li a2, 2; call _fmt_hex
    j       .Lfne_r
.Lfne_hex:
    mv      a0, s1; la a1, .Ls_id_pfx; call _fmt_cstr
    mv      a1, s0; li a2, 2; call _fmt_hex
.Lfne_r:
    mv      a0, s2
    beqz    s3, .Lfne_rc
    lbu     a1, 38(s0); call _fmt_u32_p
    la      a1, .Ls_hop_dot; call _fmt_cstr
.Lfne_rc:
    lb      a1, 36(s0); call _fmt_snr_q4
    la      a1, .Ls_db_sp; call _fmt_cstr
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp)
    addi    sp, sp, 32; ret

_fmt_noise:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    mv      s0, a1; la a1, .Ls_shum_sp; call _fmt_cstr
    la      t0, .Lw_noise_dbm; lw t0, 0(t0); li a1, 0; beqz t0, 1f; lh a1, 0(t0)
1:  bnez    a1, 2f
    la      a1, .Ls_dash2; call _fmt_cstr; j 3f
2:  call    _fmt_i32_p
3:  beqz    s0, 4f; la a1, .Ls_sp_dbm; call _fmt_cstr
4:  lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_rssi_lbl:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s0, a0; mv s1, a2
    li      t1, 0; la t0, .Lw_last_rssi; lw t0, 0(t0); beqz t0, 1f; lh t1, 0(t0)
1:  bnez    t1, 2f
    lw      t0, NODE_OFF_NEIGHBOR_COUNT(a1); beqz t0, .Lfrl_nr
    addi    t0, a1, NODE_OFF_NEIGHBORS; lbu t1, 37(t0); beqz t1, .Lfrl_nr
    neg     t1, t1
2:  mv      a0, s0; mv s0, t1
    la      a1, .Ls_rssi_nosp; beqz s1, 3f; la a1, .Ls_rssi_sp
3:  call    _fmt_cstr
    mv      a1, s0; call _fmt_i32_p
    la      a1, .Ls_sp_rxtx; beqz s1, 4f; la a1, .Ls_dot_rxtx
4:  call    _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret
.Lfrl_nr:
    mv      a0, s0; la a1, .Ls_rx_sl_tx; call _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret

_fmt_airtime_val:
    addi    sp, sp, -16; sw ra, 12(sp)
    li      a1, 0; la t0, .Lw_air_tx; lw t0, 0(t0); beqz t0, 1f; lhu a1, 0(t0)
1:  call    _fmt_permille_pct
    la      a1, .Ls_sl_sp; call _fmt_cstr
    li      a1, 0; la t0, .Lw_air_rx; lw t0, 0(t0); beqz t0, 2f; lhu a1, 0(t0)
2:  call    _fmt_permille_pct
    lw      ra, 12(sp); addi sp, sp, 16; ret

_fmt_powersave_val:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    lhu     t0, NODE_OFF_FLAGS(a1); andi t0, t0, 2; bnez t0, 1f
    la      a1, .Ls_off_ru; call _fmt_cstr; lw ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret
1:  li      s0, 0; la t0, .Lw_sleep_pct; lw t0, 0(t0); beqz t0, 2f; lbu s0, 0(t0)
2:  bnez    s0, 3f
    la      a1, .Ls_on_ru; call _fmt_cstr; lw ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret
3:  la      a1, .Ls_son_sp; call _fmt_cstr
    mv      a1, s0; call _fmt_u32_p; li a1, '%'; call _fmt_chr
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_duty_val:
    addi    sp, sp, -16; sw ra, 12(sp)
    li      a1, 0; la t0, .Lw_duty_pct; lw t0, 0(t0); beqz t0, 1f; lbu a1, 0(t0)
1:  bnez    a1, 2f
    la      a1, .Ls_off_ru; call _fmt_cstr; lw ra, 12(sp); addi sp, sp, 16; ret
2:  call    _fmt_u32_p; li a1, '%'; call _fmt_chr
    lw      ra, 12(sp); addi sp, sp, 16; ret

_ui_gps_info:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s0, a0; mv s1, a1
    li      t1, 0; la t0, .Lw_gps_valid; lw t0, 0(t0); beqz t0, 1f; lbu t1, 0(t0)
1:  li      t2, 0xFF; bne t1, t2, 2f
    mv      a0, s1; la a1, .Ls_gps_off; call _fmt_cstr; li a0, 2; j .Lugi_r
2:  lw      t0, NODE_OFF_LAT(s0); lw t2, NODE_OFF_LON(s0)
    or      t0, t0, t2; or t0, t0, t1; bnez t0, 3f
    mv      a0, s1; la a1, .Ls_gps_search; call _fmt_cstr; li a0, 0; j .Lugi_r
3:  li      a1, 0; la t0, .Lw_gps_sats; lw t0, 0(t0); beqz t0, 4f; lbu a1, 0(t0)
4:  beqz    a1, 5f
    mv      a0, s1; call _fmt_u32_p; la a1, .Ls_sats_3d; call _fmt_cstr; li a0, 1; j .Lugi_r
5:  mv      a0, s1; la a1, .Ls_fix_3d; call _fmt_cstr; li a0, 1
.Lugi_r:
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret

_ui_ota_info:
    li      t1, 0; la t0, .Lw_ota_done;  lw t0, 0(t0); beqz t0, 1f; lw t1, 0(t0)
1:  li      t2, 0; la t0, .Lw_ota_total; lw t0, 0(t0); beqz t0, 2f; lw t2, 0(t0)
2:  bnez    a0, 3f
    beqz    t2, 3f; li a0, OTA_UI_RECEIVING
3:  li      t0, OTA_UI_VERIFYING; beq a0, t0, 4f
    li      t0, OTA_UI_READY;     bne a0, t0, 5f
4:  bnez    t1, 5f; mv t1, t2
5:  beqz    t2, 6f; bleu t1, t2, 6f; mv t1, t2
6:  sw      t1, 0(a1); sw t2, 0(a2)
    la      t0, .Lw_ota_ver; lw t0, 0(t0); beqz t0, 7f
    lbu     t3, 0(t0); bnez t3, 8f
7:  la      t0, .Ls_omcasm
8:  sw      t0, 0(a3)
    li      t0, OTA_UI_RECEIVING; beq a0, t0, 10f
    li      t0, OTA_UI_VERIFYING; beq a0, t0, 11f
    li      t0, OTA_UI_READY;     beq a0, t0, 12f
    li      t0, OTA_UI_ERROR;     beq a0, t0, 13f
    la      a0, .Ls_ota_idle; ret
10: la      a0, .Ls_ota_rcv; ret
11: la      a0, .Ls_ota_vfy; ret
12: la      a0, .Ls_ota_rdy; ret
13: la      a0, .Ls_ota_err; ret

_fmt_ota_right:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s0, a0
    li      t0, OTA_UI_ERROR; bne a1, t0, 1f
    li      s1, 0; la t0, .Lw_ota_err; lw t0, 0(t0); beqz t0, 2f; lw s1, 0(t0)
2:  beqz    s1, 3f
    mv      a0, s0; la a1, .Ls_err_hash; call _fmt_cstr
    mv      a1, s1; call _fmt_u32_p; j .Lfor_r
3:  mv      a0, s0; la a1, .Ls_sboy; call _fmt_cstr; j .Lfor_r
1:  li      a1, 0; beqz a3, 4f
    li      t0, 100; mul a0, a2, t0; mulhu a1, a2, t0; mv a2, a3
    call    _rv_u64_div32
    mv      a1, a0; li t0, 100; bleu a1, t0, 4f; mv a1, t0
4:  mv      a0, s0; call _fmt_u32_p; li a1, '%'; call _fmt_chr
.Lfor_r:
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret

/* ----------------------------------------------------------------------------
 * Graphical Icons & Widgets (100% pixel-identical to ARM)
 * ---------------------------------------------------------------------------- */
_ui_isqrt:
    li      t0, 0
    li      t1, (1 << 14)
1:  bleu    t1, a0, 2f; srli t1, t1, 2; j 1b
2:  beqz    t1, 4f
    add     t2, t0, t1
    bltu    a0, t2, 3f
    sub     a0, a0, t2; srli t0, t0, 1; add t0, t0, t1; j 5f
3:  srli    t0, t0, 1
5:  srli    t1, t1, 2; j 2b
4:  mv      a0, t0; ret

_cv_icon_ble:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    lhu     s4, CV_FG(s0); lhu s5, CV_BG(s0)
    lbu     t0, CV_MODE(s0); li t1, 1; bltu t0, t1, 1f; li t1, 2; bgtu t0, t1, 1f
    li      s4, COL_TFT_BLE; li s5, COL_TFT_FG
1:  bnez    s3, .Lble_big
    mv      a0, s0; mv a1, s1; mv a2, s2; li a3, 7; li a4, 9; mv a5, s4; call _cv_round_fill
    la      s3, .Lglyph_ble_5x7; li s6, 0
2:  add     t0, s3, s6; lbu s7, 0(t0); li s4, 0
3:  srl     t0, s7, s4; andi t0, t0, 1; beqz t0, 4f
    mv      a0, s0; addi a1, s1, 1; add a1, a1, s6; addi a2, s2, 1; add a2, a2, s4; mv a3, s5; call _cv_pset
4:  addi    s4, s4, 1; li t0, 7; bltu s4, t0, 3b
    addi    s6, s6, 1; li t0, 5; bltu s6, t0, 2b
    j       .Lble_done
.Lble_big:
    mv      a0, s0; mv a1, s1; mv a2, s2; li a3, 14; li a4, 16; mv a5, s4; call _cv_round_fill
    lbu     s6, CV_SCALE(s0); li t0, 2; sb t0, CV_SCALE(s0)
    mv      a0, s0; addi a1, s1, 2; addi a2, s2, 1; la a3, .Lglyph_ble_5x7; mv a4, s5; call _cv_draw_glyph
    sb      s6, CV_SCALE(s0)
.Lble_done:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp); addi sp, sp, 48; ret

/* _cv_icon_env(ctx=a0, x=a1, y=a2, w=a3, h=a4, filled=a5) */
_cv_icon_env:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5
    beqz    s5, .Lenv_emp
    lhu     a5, CV_ACC(s0); call _cv_round_fill
    lhu     s5, CV_BG(s0)
    lbu     t0, CV_MODE(s0); li t1, 1; bltu t0, t1, .Lenv_fl; li t1, 2; bgtu t0, t1, .Lenv_fl
    li      s5, COL_TFT_DARKTXT; j .Lenv_fl
.Lenv_emp:
    lhu     s5, CV_FG(s0); mv a5, s5; call _cv_stroke_round
.Lenv_fl:
    srli    s4, s4, 1                   /* dy_max = h/2 */
    srli    s3, s3, 1                   /* half_w = w/2 */
    addi    s6, s3, -2                  /* steps */
    li      t0, 1; ble s6, t0, .Lenv_dn
    li      s7, 0                       /* dx */
1:  bgtu    s7, s6, .Lenv_dn
    mul     t0, s7, s4; divu t0, t0, s6; sw t0, 0(sp)
    mv      a0, s0; addi a1, s1, 2; add a1, a1, s7; addi a2, s2, 2; add a2, a2, t0; mv a3, s5; call _cv_pset
    li      t1, 14; bltu s3, t1, 2f
    lw      t0, 0(sp); mv a0, s0; addi a1, s1, 2; add a1, a1, s7; addi a2, s2, 3; add a2, a2, t0; mv a3, s5; call _cv_pset
2:  lw      t0, 0(sp); slli a1, s3, 1; add a1, s1, a1; addi a1, a1, -3; sub a1, a1, s7
    mv      a0, s0; addi a2, s2, 2; add a2, a2, t0; mv a3, s5; call _cv_pset
    li      t1, 14; bltu s3, t1, 3f
    lw      t0, 0(sp); slli a1, s3, 1; add a1, s1, a1; addi a1, a1, -3; sub a1, a1, s7
    mv      a0, s0; addi a2, s2, 3; add a2, a2, t0; mv a3, s5; call _cv_pset
3:  addi    s7, s7, 1; j 1b
.Lenv_dn:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp); addi sp, sp, 48; ret

/* _cv_icon_beacon(ctx=a0, cx=a1, cy=a2, r=a3, flood=a4) */
_cv_icon_beacon:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    lhu     s5, CV_ACC(s0)
    li      s6, 1; li t0, 14; bltu s3, t0, 1f; li s6, 2
1:  srli    t0, s6, 1; sub a1, s1, t0; mv a0, s0; mv a2, s2; mv a3, s6; addi a4, s3, 1; mv a5, s5; call _cv_fill_rect
    li      a3, 3; li t0, 14; bltu s3, t0, 2f; li a3, 5
2:  srli    t0, a3, 1; sub a1, s1, t0; sub a2, s2, t0; mv a0, s0; mv a4, a3; mv a5, s5; call _cv_fill_rect
    li      t0, 3; divu t1, s3, t0; bgeu t1, t0, 3f; mv t1, t0
3:  slli    a3, t1, 1; addi a3, a3, 1; sub a1, s1, t1; add a2, s2, s3; mv a0, s0; mv a4, s6; mv a5, s5; call _cv_fill_rect

    lhu     s5, CV_FG(s0); li s6, 0     /* ring idx */
.Lbc_rg:
    li      t0, 2; beqz s4, 4f; li t0, 3
4:  bgeu    s6, t0, .Lbc_dn
    li      t0, 32; mul t0, s6, t0; addi t0, t0, 50; mul t0, s3, t0; li t1, 100; divu t0, t0, t1
    li      t1, 3; bgeu t0, t1, 5f; mv t0, t1
5:  sw      t0, 0(sp)                   /* rr */
    li      t1, 58; mul t1, t0, t1; li t2, 100; divu t1, t1, t2; sw t1, 4(sp) /* half_dy */
    neg     s7, t1                      /* dy */
.Lbc_dy:
    lw      t1, 4(sp); bgt s7, t1, .Lbc_nrg
    lw      t0, 0(sp); mul a0, t0, t0; mul t2, s7, s7; sub a0, a0, t2
    bgez    a0, 6f; li a0, 0
6:  call    _ui_isqrt
    sw      a0, 8(sp)
    sub     a1, s1, a0; add a2, s2, s7; mv a0, s0; mv a3, s5; call _cv_pset
    lw      t0, 8(sp); add a1, s1, t0; add a2, s2, s7; mv a0, s0; mv a3, s5; call _cv_pset
    addi    s7, s7, 1; j .Lbc_dy
.Lbc_nrg:
    addi    s6, s6, 1; j .Lbc_rg
.Lbc_dn:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp); addi sp, sp, 48; ret

/* _cv_sat(ctx=a0, x=a1, y=a2, sz=a3) */
_cv_sat:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    lhu     a5, CV_ACC(s0); li a3, 3; li t0, 14; bltu s3, t0, 1f; li a3, 4
1:  addi    a1, s1, 1; add a2, s2, s3; sub a2, a2, a3; addi a2, a2, -1; mv a4, a3; mv a0, s0; call _cv_fill_rect
    lhu     s4, CV_FG(s0); srli s5, s3, 1; li t0, 4; bgeu s5, t0, 2f; mv s5, t0
2:  li      s6, 0
3:  bgtu    s6, s5, 4f
    mul     a0, s5, s5; mul t0, s6, s6; sub a0, a0, t0; call _ui_isqrt; sw a0, 0(sp)
    addi    a1, s1, 2; add a1, a1, s6; add a2, s2, s3; addi a2, a2, -3; sub a2, a2, a0; mv a0, s0; mv a3, s4; call _cv_pset
    lw      t0, 0(sp); addi a1, s1, 2; add a1, a1, t0; add a2, s2, s3; addi a2, a2, -3; sub a2, a2, s6; mv a0, s0; mv a3, s4; call _cv_pset
    addi    s6, s6, 1; j 3b
4:  addi    s5, s3, -3; li s6, 0
5:  bgtu    s6, s5, 6f
    mul     a0, s5, s5; mul t0, s6, s6; sub a0, a0, t0; call _ui_isqrt; sw a0, 0(sp)
    addi    a1, s1, 2; add a1, a1, s6; add a2, s2, s3; addi a2, a2, -3; sub a2, a2, a0; mv a0, s0; mv a3, s4; call _cv_pset
    lw      t0, 0(sp); addi a1, s1, 2; add a1, a1, t0; add a2, s2, s3; addi a2, a2, -3; sub a2, a2, s6; mv a0, s0; mv a3, s4; call _cv_pset
    addi    s6, s6, 1; j 5b
6:  lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); addi sp, sp, 48; ret

/* _cv_hold_pill(ctx=a0, x=a1, y=a2, h=a3, label=a4) */
_cv_hold_pill:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    lbu     s5, CV_SCALE(s0); mv a0, s4; mv a1, s5; call _cv_utf8_width
    li      t0, 5; mul s6, t0, s5       /* pad */
    add     a3, s6, s3; add a3, a3, a0; add a3, a3, s6
    lhu     t0, CV_W(s0); sub t0, t0, s1; ble a3, t0, 1f; mv a3, t0
1:  lhu     a5, CV_FG(s0); lhu s7, CV_BG(s0)
    lbu     t0, CV_MODE(s0); li t1, 1; bltu t0, t1, 2f; li t1, 2; bgtu t0, t1, 2f
    lhu     a5, CV_ACC(s0); li s7, COL_TFT_DARKTXT
2:  mv      a0, s0; mv a1, s1; mv a2, s2; mv a4, s3; call _cv_round_fill

    addi    a3, s3, -4; li t0, 5; bgeu a3, t0, 3f; mv a3, t0
3:  add     a1, s1, s6; sub a2, s3, a3; srli a2, a2, 1; add a2, s2, a2
    mv      a0, s0; mv a4, a3; mv a5, s7; call _cv_stroke_round

    li      a3, 3; li t0, 16; bgeu s3, t0, 4f; li a3, 1
4:  addi    t1, s3, -4; li t0, 5; bgeu t1, t0, 5f; mv t1, t0
5:  sub     a1, t1, a3; srli a1, a1, 1; add a1, a1, s1; add a1, a1, s6
    sub     a2, s3, a3; srli a2, a2, 1; add a2, s2, a2
    mv      a0, s0; mv a4, a3; mv a5, s7; call _cv_fill_rect

    li      t0, 7; mul t0, t0, s5; sub a2, s3, t0; srli a2, a2, 1; add a2, s2, a2
    add     a1, s1, s6; add a1, a1, s3
    mv      a0, s0; mv a3, s4; mv a4, s7; call _cv_text_col

    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp); addi sp, sp, 48; ret

/* _cv_progress(ctx=a0, x=a1, y=a2, w=a3, h=a4, done=a5, total=a6) */
_cv_progress:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5; mv s6, a6
    lhu     a5, CV_FG(s0); call _cv_stroke_round
    beqz    s6, .Lpg_dn
    bleu    s5, s6, 1f; mv s5, s6
1:  addi    t0, s3, -6; li t1, 1; ble t0, t1, .Lpg_dn
    mul     a0, s5, t0; mulhu a1, s5, t0; mv a2, s6; call _rv_u64_div32
    beqz    a0, .Lpg_dn
    mv      a3, a0
    addi    a4, s4, -6; li t0, 2; bge a4, t0, 2f; mv a4, t0
2:  mv      a0, s0; addi a1, s1, 3; addi a2, s2, 3; lhu a5, CV_ACC(s0); call _cv_fill_rect
.Lpg_dn:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); addi sp, sp, 48; ret

/* _cv_dots(ctx=a0, y=a1, idx=a2, count=a3) */
_cv_dots:
    li      t0, 1; bleu a3, t0, .Ldt_ret
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    li      s4, 8; li s5, 3
    lhu     t0, CV_W(s0); li t1, 180; bltu t0, t1, 1f
    li      s4, 13; li s5, 4
1:  addi    t1, s3, -1; mul t1, t1, s4; addi t1, t1, 6; sub s6, t0, t1; srli s6, s6, 1
    li      s7, 0
.Ldt_lp:
    bgeu    s7, s3, .Ldt_dn
    bne     s7, s2, .Ldt_in
    li      a3, 6; li t0, 13; bltu s4, t0, 2f; li a3, 9
2:  mv      a0, s0; mv a1, s6; mv a2, s1; mv a4, s5; lhu a5, CV_ACC(s0); call _cv_fill_rect
    j       .Ldt_nx
.Ldt_in:
    li      a3, 2; li t0, 13; bltu s4, t0, 3f; li a3, 3
3:  lhu     a5, CV_FG(s0)
    lbu     t0, CV_MODE(s0); li t1, 1; bltu t0, t1, 4f; li t1, 2; bgtu t0, t1, 4f
    li      a5, COL_TFT_BAROFF
4:  mv      a0, s0; addi a1, s6, 1; addi a2, s1, 1; mv a4, a3; call _cv_fill_rect
.Ldt_nx:
    add     s6, s6, s4; addi s7, s7, 1; j .Ldt_lp
.Ldt_dn:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp); addi sp, sp, 48
.Ldt_ret:
    ret

_resolve_title:
    li      t0, UI_PAGE_OTA_PROMPT; bne a2, t0, 1f; la a0, .Lt_ota_prompt; ret
1:  li      t0, UI_PAGE_BLE_PIN;    bne a2, t0, 2f; la a0, .Lt_ble_pin; ret
2:  li      t0, UI_PAGE_OTA_STATUS; bne a2, t0, 3f; la a0, .Lt_ota_status; ret
3:  bnez    a2, 4f
    addi    t0, a0, NODE_OFF_NAME; lbu t1, 0(t0); beqz t1, 4f
    mv      a0, t0; ret
4:  beqz    a1, 5f
    li      t0, UI_COMP_PAGES; bgeu a2, t0, 6f
    la      t0, .Lui_comp_titles; slli t1, a2, 2; add t0, t0, t1; lw a0, 0(t0); ret
5:  li      t0, UI_RPTR_PAGES; bgeu a2, t0, 6f
    la      t0, .Lui_rptr_titles; slli t1, a2, 2; add t0, t0, t1; lw a0, 0(t0); ret
6:  la      a0, .Lt_ota_status; ret

_ui_fmt_home_clock:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s0, a0
    la      t0, .Lw_ts_ctx; lw t0, 0(t0); beqz t0, 1f
    lbu     t1, 17(t0); beqz t1, .Lufc_unk
1:  lw      t2, NODE_OFF_RTC_SEC(a1); bnez t2, .Lufc_kn
.Lufc_unk:
    li      t0, '-'; sb t0, 0(s0); sb t0, 1(s0); sb t0, 3(s0); sb t0, 4(s0)
    li      t0, ':'; sb t0, 2(s0); sb zero, 5(s0)
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret
.Lufc_kn:
    li      t0, 86400; remu t2, t2, t0
    la      t1, .Lw_tz_sec; lw t1, 0(t1); beqz t1, 2f
    lw      t1, 0(t1); add t2, t2, t1
    bgez    t2, 3f; add t2, t2, t0
3:  blt     t2, t0, 2f; sub t2, t2, t0
2:  li      t0, 3600; divu a1, t2, t0; remu t2, t2, t0
    li      t0, 60;   divu s1, t2, t0
    mv      a0, s0; call _fmt_2d
    li      a1, ':'; call _fmt_chr
    mv      a1, s1; call _fmt_2d
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret

/* ============================================================================
 * Public Render Entrypoints:
 *   mc_ui_render(UiState *ui=a0, const NodeState *node=a1, u8 *fb1024=a2) -> lit
 *   mc_ui_render_surface(ui=a0, node=a1, now_ms=a2, buf=a3, mode_and_band=a4) -> lit
 *   mc_ui_render_last_band(mode=a0, band_y0=a1, band_h=a2, buf=a3) -> lit
 * ============================================================================ */
.globl mc_ui_render_last_band
.type mc_ui_render_last_band, @function
mc_ui_render_last_band:
    andi    t0, a0, 0xFF
    slli    t1, a1, 8;  or t0, t0, t1
    slli    t1, a2, 20; or a4, t0, t1
    la      t0, g_ui_last_st;   lw a0, 0(t0)
    la      t0, g_ui_last_node; lw a1, 0(t0)
    la      t0, g_ui_last_ms;   lw a2, 0(t0)
    j       mc_ui_render_surface
.size mc_ui_render_last_band, .-mc_ui_render_last_band

.globl mc_ui_render
.type mc_ui_render, @function
mc_ui_render:
    beqz    a0, .Lsrf_ret0
    mv      a3, a2                      /* fb1024 */
    lw      a2, UI_LAST_NOW(a0)         /* now_ms */
    la      t0, g_ui_last_st;   sw a0, 0(t0)
    la      t0, g_ui_last_node; sw a1, 0(t0)
    la      t0, g_ui_last_ms;   sw a2, 0(t0)
    li      a4, 0                       /* mode 0: 128x64 OLED */
    j       mc_ui_render_surface
.Lsrf_ret0:
    li      a0, 0; ret
.size mc_ui_render, .-mc_ui_render

.globl mc_ui_render_surface
.type mc_ui_render_surface, @function
mc_ui_render_surface:
    /* Stack layout (224B, 16B aligned):
     *   [sp+0..31]    CvCtx (32B) -> s5 = sp
     *   [sp+32..79]   str_buf1 (48B)
     *   [sp+80..127]  str_buf2 (48B)
     *   [sp+128]      ota_state
     *   [sp+132]      msg_from / done_tmp
     *   [sp+136]      msg_text / total_tmp
     *   [sp+140]      scratch / msg_ts / ver_ptr
     *   [sp+176..220] saved s0..s10, ra
     */
    addi    sp, sp, -224
    sw      ra, 220(sp); sw s0, 216(sp); sw s1, 212(sp); sw s2, 208(sp)
    sw      s3, 204(sp); sw s4, 200(sp); sw s5, 196(sp); sw s6, 192(sp)
    sw      s7, 188(sp); sw s8, 184(sp); sw s9, 180(sp); sw s10, 176(sp)

    beqz    a0, .Lsrf_dark
    beqz    a1, .Lsrf_dark
    beqz    a3, .Lsrf_dark

    mv      s0, a0                      /* ui */
    mv      s1, a1                      /* node */
    mv      s2, a2                      /* now_ms */
    mv      s3, a3                      /* buf */
    mv      s4, a4                      /* mode_and_band */
    mv      s5, sp                      /* &ctx */

    li      t1, 0; la t0, .Lw_ota_state; lw t0, 0(t0); beqz t0, 1f; lbu t1, 0(t0)
1:  sw      t1, 128(sp)

    sw      s3, CV_BUF(s5)
    andi    t0, s4, 0xFF
    sb      t0, CV_MODE(s5)
    li      t1, 1; sb t1, CV_SCALE(s5)

    li      t1, 1; beq t0, t1, .Lsrf_m1
    li      t1, 2; beq t0, t1, .Lsrf_m2
    li      t1, 3; beq t0, t1, .Lsrf_m3
    li      t1, 4; beq t0, t1, .Lsrf_m4
    li      t1, 128; li t2, 64; li t3, 0; j .Lsrf_gm
.Lsrf_m1:
    li      t1, 160; li t2, 80; li t3, 320; j .Lsrf_gm
.Lsrf_m2:
    li      t1, 240; li t2, 135; li t3, 480; j .Lsrf_gm
.Lsrf_m3:
    li      t1, 200; li t2, 200; li t3, 25; j .Lsrf_gm
.Lsrf_m4:
    li      t1, 250; li t2, 122; li t3, 32
.Lsrf_gm:
    sh      t1, CV_W(s5); sh t1, CV_XMAX(s5); sh t2, CV_H(s5); sh t3, CV_STRIDE(s5)

    srli    t4, s4, 8;  li t6, 0xFFF; and t4, t4, t6    /* band_y0 */
    srli    t5, s4, 20; and t5, t5, t6                  /* band_h */
    bnez    t5, 2f; mv t5, t2
2:  add     t6, t4, t5
    bleu    t6, t2, 3f; mv t6, t2
3:  sh      t4, CV_BY0(s5); sh t6, CV_BY1(s5)
    sub     t5, t6, t4

    /* Clear buffer */
    bnez    t0, .Lsrf_cl_lin
    mv      t1, s3; li t2, 256
4:  sw      zero, 0(t1); addi t1, t1, 4; addi t2, t2, -1; bnez t2, 4b
    j       .Lsrf_chk
.Lsrf_cl_lin:
    li      t6, 3; bgeu t0, t6, .Lsrf_cl_epd
    mul     t2, t5, t3; mv t1, s3
5:  blez    t2, .Lsrf_chk; sb zero, 0(t1); addi t1, t1, 1; addi t2, t2, -1; j 5b
.Lsrf_cl_epd:
    mul     t2, t5, t3; mv t1, s3; li t4, 0xFF
6:  blez    t2, .Lsrf_chk; sb t4, 0(t1); addi t1, t1, 1; addi t2, t2, -1; j 6b

.Lsrf_chk:
    la      t0, .Lw_ble_active; lw t0, 0(t0); beqz t0, 7f
    lw      t0, 0(t0); bnez t0, .Lsrf_lit
7:  lw      t0, 128(sp); bnez t0, .Lsrf_lit

    lbu     t0, UI_SCREEN_MODE(s0)
    li      t1, 2; beq t0, t1, .Lsrf_dark
    li      t1, 1; bne t0, t1, 8f
    lbu     t1, UI_MANUAL_OFF(s0); bnez t1, .Lsrf_dark
    j       .Lsrf_lit
8:  lw      t1, UI_LIT_UNTIL(s0)
    beqz    t1, .Lsrf_lit               /* RV32 fresh-boot lit convention when lit_until==0 */
    bgeu    s2, t1, .Lsrf_dark

.Lsrf_lit:
    lbu     s6, UI_PAGE_IDX(s0)         /* s6 = page_idx */
    lw      t0, 128(sp); bnez t0, 9f
    lbu     t0, UI_ALERT_CODE(s0); li t1, 0xFE; beq t0, t1, 9f
    beqz    s6, 9f
    la      t0, g_rv_last_press_ms; lw t0, 0(t0)
    bleu    s2, t0, 9f
    sub     t0, s2, t0; li t1, UI_HOME_AFTER_MS
    bltu    t0, t1, 9f
    li      s6, 0; sb zero, UI_PAGE_IDX(s0)
9:
    /* Role: check UI_ROLE(ui) first (for RV32 test_rs_ext.S!), fallback node->role */
    lbu     t0, UI_ROLE(s0)
    bnez    t0, 10f
    lbu     t0, NODE_OFF_ROLE(s1)
10: li      s7, 0                       /* s7 = is_comp */
    li      t1, MC_ADV_TYPE_CHAT
    bne     t0, t1, 11f; li s7, 1
11: li      s8, UI_RPTR_PAGES           /* s8 = page_cnt */
    beqz    s7, 12f; li s8, UI_COMP_PAGES
12:
    la      t0, .Lw_ble_active; lw t0, 0(t0); beqz t0, 13f
    lw      t0, 0(t0); beqz t0, 13f
    li      s6, UI_PAGE_BLE_PIN; j .Lsrf_pal
13: lw      t0, 128(sp)
    li      t1, OTA_UI_PROMPT; bne t0, t1, 14f
    li      s6, UI_PAGE_OTA_PROMPT; j .Lsrf_pal
14: bnez    t0, .Lsrf_fota
    lbu     t0, UI_ALERT_CODE(s0); li t1, 0xFE; beq t0, t1, .Lsrf_fota
    bltu    s6, s8, .Lsrf_pal; li s6, 0; j .Lsrf_pal
.Lsrf_fota:
    li      s6, UI_PAGE_OTA_STATUS

.Lsrf_pal:
    /* Sync Companion unread count from g_ui_msg_count vs g_ui_msg_seen */
    beqz    s7, .Lsrf_pal_go
    la      t0, .Lw_msg_count; lw t0, 0(t0); beqz t0, .Lsrf_pal_go
    lw      t1, 0(t0)
    la      t2, .Lw_msg_seen;  lw t2, 0(t2)
    lw      t3, 0(t2)
    bleu    t3, t1, 1f; li t3, 0
1:  li      t4, 1; bne s6, t4, 2f; mv t3, t1
2:  sw      t3, 0(t2)
    sub     t1, t1, t3
    li      t4, 99; bleu t1, t4, 3f; mv t1, t4
3:  sb      t1, UI_UNREAD(s0)
.Lsrf_pal_go:
    lbu     t0, CV_MODE(s5)
    li      t1, 1; bltu t0, t1, .Lsrf_p1b
    li      t1, 2; bgtu t0, t1, .Lsrf_p1b

    li      t1, COL_TFT_FG;     sh t1, CV_FG(s5)
    li      t1, COL_TFT_BG;     sh t1, CV_BG(s5)
    li      t1, COL_TFT_DIM;    sh t1, CV_DIM(s5)
    li      t1, COL_TFT_CARDBG; sh t1, CV_CARDBG(s5)
    li      t1, COL_TFT_CARDBD; sh t1, CV_CARDBD(s5)
    li      t1, COL_TFT_RPTR; beqz s7, 15f; li t1, COL_TFT_COMP
15: li      t2, UI_PAGE_OTA_STATUS; beq s6, t2, 16f
    li      t2, UI_PAGE_OTA_PROMPT; bne s6, t2, 17f
16: li      t1, COL_TFT_AMBER
    lw      t2, 128(sp); li t3, OTA_UI_ERROR; bne t2, t3, 17f; li t1, COL_TFT_RED
17: sh      t1, CV_ACC(s5)

    mv      a0, s5; li a1, 0; li a2, 0; lhu a3, CV_W(s5); lhu a4, CV_H(s5); li a5, COL_TFT_BG
    call    _cv_fill_rect
    j       .Lsrf_route

.Lsrf_p1b:
    li      t1, 1
    sh      t1, CV_FG(s5); sh zero, CV_BG(s5); sh t1, CV_ACC(s5)
    sh      t1, CV_DIM(s5); sh zero, CV_CARDBG(s5); sh t1, CV_CARDBD(s5)

.Lsrf_route:
    lbu     t0, CV_MODE(s5)
    beqz    t0, .Llay_oled128
    li      t1, 1; beq t0, t1, .Llay_tft160
    j       .Llay_large

/* ============================================================================
 * LAYOUT A: Monochrome OLED 128x64 (mode 0)
 * ============================================================================ */
.Llay_oled128:
    lhu     s9, NODE_OFF_BATT_MV(s1)
    beqz    s7, 1f
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 1f
    li      a1, 120; beqz s9, 11f; li a1, 90
11: mv      a0, s5; li a2, 0; li a3, 0; call _cv_icon_ble
1:  beqz    s9, 2f
    addi    a0, sp, 32; mv a1, s9; li a2, 0; call _fmt_volts
    mv      a0, s5; li a1, 127; li a2, 2; addi a3, sp, 32; li a4, 1; call _cv_right_col
2:  mv      a0, s1; mv a1, s7; mv a2, s6; call _resolve_title
    mv      a3, a0
    li      t0, 96
    beqz    s7, 3f
    li      t1, UI_PAGE_OTA_STATUS; bgeu s6, t1, 3f
    li      t0, 88
3:  bnez    s9, 31f; addi t0, t0, 28
31: sh      t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 1; li a2, 2; call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)

    mv      a0, s5; li a1, 0; li a2, 128; li a3, 10; li a4, 1; call _cv_hline
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 4f
    slli    a1, s6, 7; divu a1, a1, s8
    addi    a2, s6, 1; slli a2, a2, 7; divu a2, a2, s8
    mv      a0, s5; li a3, 11; li a4, 1; call _cv_hline
4:
    li      t0, UI_PAGE_OTA_PROMPT; beq s6, t0, .Loled_ota_prompt
    li      t0, UI_PAGE_BLE_PIN;    beq s6, t0, .Loled_ble_pin
    li      t0, UI_PAGE_OTA_STATUS; beq s6, t0, .Loled_ota_status
    beqz    s7, .Loled_rptr
    beqz    s6, .Loled_cp0
    li      t0, 1; beq s6, t0, .Loled_cp1
    li      t0, 2; beq s6, t0, .Loled_nb
    li      t0, 3; beq s6, t0, .Loled_radio
    li      t0, 4; beq s6, t0, .Loled_gps
    j       .Loled_adv

.Loled_cp0:
    la      t0, .Lw_show_clk; lw t0, 0(t0); beqz t0, .Loled_cp0_nc
    lbu     t0, 0(t0); beqz t0, .Loled_cp0_nc

    addi    a0, sp, 32; mv a1, s1; call _ui_fmt_home_clock
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 64; li a2, 17; addi a3, sp, 32; li a4, 1; call _cv_center_col
    li      t0, 1; sb t0, CV_SCALE(s5)

    mv      a0, s5; li a1, 49; li a2, 40; li a3, 12; li a4, 8; lbu a5, UI_UNREAD(s0); call _cv_icon_env
    addi    a0, sp, 80; lbu a1, UI_UNREAD(s0); call _fmt_u32_p
    mv      a0, s5; li a1, 66; li a2, 41; addi a3, sp, 80; call _cv_text_fg
    j       .Loled_dots

.Loled_cp0_nc:
    mv      a0, s5; li a1, 43; li a2, 27; li a3, 24; li a4, 16; lbu a5, UI_UNREAD(s0); call _cv_icon_env
    addi    a0, sp, 32; lbu a1, UI_UNREAD(s0); call _fmt_u32_p
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 75; li a2, 28; addi a3, sp, 32; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Loled_dots

.Loled_cp1:
    li      a0, 0; addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_get_msg
    beqz    a0, .Loled_msg_emp
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; li a1, 126; li a2, 15; addi a3, sp, 80; li a4, 1; call _cv_right_col
    li      t0, 98; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 2; li a2, 15; lw a3, 132(sp); call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 0; li a2, 27; li a3, 2; li a4, 22; li a5, 1; call _cv_fill_rect
    mv      a0, s5; li a1, 5; li a2, 27; li a3, 122; li a4, (12 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped
    j       .Loled_dots
.Loled_msg_emp:
    mv      a0, s5; li a1, 55; li a2, 18; li a3, 18; li a4, 12; li a5, 0; call _cv_icon_env
    mv      a0, s5; li a1, 64; li a2, 37; la a3, .Ls_no_msgs; li a4, 1; call _cv_center_col
    j       .Loled_dots

.Loled_nb:
    lw      s9, NODE_OFF_NEIGHBOR_COUNT(s1)
    bnez    s9, 1f
    mv      a0, s5; li a1, 64; li a2, 31; la a3, .Ls_pusto; li a4, 1; call _cv_center_col
    j       .Loled_dots
1:  li      t0, 3; bleu s9, t0, 2f; mv s9, t0
2:  li      s10, 0
3:  bgeu    s10, s9, .Loled_dots
    mv      a0, s1; mv a1, s10; addi a2, sp, 32; addi a3, sp, 80; li a4, 0; call _fmt_nbr_entry
    li      t0, 12; mul a3, s10, t0; addi a3, a3, 16
    mv      a0, s5; li a1, 2; li a2, 126; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    addi    s10, s10, 1; j 3b

.Loled_radio:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz
    la      a1, .Ls_sp_mhz; call _fmt_cstr
    addi    a0, sp, 80; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p
    la      a1, .Ls_sp_dbm; call _fmt_cstr
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 15; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr
    lw      a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    la      a1, .Ls_dot_cr; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 27; addi a3, sp, 32; call _cv_text_fg

    addi    a0, sp, 32; mv a1, s1; li a2, 0; call _fmt_rssi_lbl
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    li      a1, '/'; call _fmt_chr; lw a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 39; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Loled_dots

.Loled_gps:
    mv      a0, s5; li a1, 1; li a2, 15; li a3, 10; call _cv_sat
    mv      a0, s1; addi a1, sp, 80; call _ui_gps_info
    mv      s9, a0
    mv      a0, s5; li a1, 15; li a2, 17; addi a3, sp, 80; call _cv_text_fg
    li      t0, 1; beq s9, t0, 1f
    li      t0, 2; beq s9, t0, 2f
    mv      a0, s5; li a1, 1; li a2, 31; la a3, .Ls_gps_wait; call _cv_text_fg; j 3f
2:  mv      a0, s5; li a1, 1; li a2, 31; la a3, .Ls_gps_pwr_off; call _cv_text_fg
    mv      a0, s5; li a1, 0; li a2, 49; li a3, 13; la a4, .Ls_act_gps_on; call _cv_hold_pill
    j       .Lsrf_ok
1:  addi    a0, sp, 32; lw a1, NODE_OFF_LAT(s1); call _fmt_udeg
    li      a1, ','; call _fmt_chr; li a1, ' '; call _fmt_chr
    lw      a1, NODE_OFF_LON(s1); call _fmt_udeg
    mv      a0, s5; li a1, 1; li a2, 31; addi a3, sp, 32; call _cv_text_fg
3:  mv      a0, s5; li a1, 0; li a2, 49; li a3, 13; la a4, .Ls_act_gps; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_adv:
    mv      a0, s5; li a1, 16; li a2, 25; li a3, 10; li a4, 0; call _cv_icon_beacon
    mv      a0, s5; li a1, 34; li a2, 17; la a3, .Ls_adv_local; call _cv_text_fg
    mv      a0, s5; li a1, 34; li a2, 29; la a3, .Ls_adv_0hop;  call _cv_text_fg
    mv      a0, s5; li a1, 0;  li a2, 49; li a3, 13; la a4, .Ls_act_send; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_rptr:
    beqz    s6, .Loled_rp0
    li      t0, 1; beq s6, t0, .Loled_nb
    li      t0, 2; beq s6, t0, .Loled_rp2
    li      t0, 3; beq s6, t0, .Loled_rp3
    j       .Loled_rp4

.Loled_rp0:
    addi    a0, sp, 80; la a1, .Ls_id_pfx; call _fmt_cstr
    addi    a1, s1, NODE_OFF_PUB_KEY; li a2, 2; call _fmt_hex
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 16; la a4, .Ls_lbl_id; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_UPTIME_MS(s1); call _fmt_uptime
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 29; la a4, .Ls_lbl_up; addi a5, sp, 80; call _cv_kv_row
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 42; la a4, .Ls_lbl_fw; la a5, .Ls_fw_passport; call _cv_kv_row
    j       .Loled_dots

.Loled_rp2:
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 15; la a4, .Ls_lbl_rx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 26; la a4, .Ls_lbl_tx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_FWD_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 37; la a4, .Ls_lbl_fwd; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_ERR_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 48; la a4, .Ls_lbl_crc; addi a5, sp, 80; call _cv_kv_row
    j       .Loled_dots

.Loled_rp3:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 1; li a2, 15; addi a3, sp, 32; call _cv_text_fg
    mv      s9, a0
    li      t0, 1; sb t0, CV_SCALE(s5)
    mv      a0, s5; addi a1, s9, 3; li a2, 21; la a3, .Ls_mhz; call _cv_text_fg

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_cr; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr
    lw      a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    mv      a0, s5; li a1, 1; li a2, 33; addi a3, sp, 32; call _cv_text_fg

    addi    a0, sp, 32; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p
    la      a1, .Ls_sp_dbm; call _fmt_cstr
    addi    a0, sp, 80; li a1, 1; call _fmt_noise
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 45; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Loled_dots

.Loled_rp4:
    addi    a0, sp, 80; mv a1, s1; call _fmt_powersave_val
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 16; la a4, .Ls_lbl_powersave; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; call _fmt_duty_val
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 30; la a4, .Ls_lbl_duty; addi a5, sp, 80; call _cv_kv_row
    mv      a0, s5; li a1, 0; li a2, 49; li a3, 13; la a4, .Ls_act_ble_win; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_prompt:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    li      t0, 88; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 1; li a2, 15; lw a3, 140(sp); call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)

    la      t0, .Lw_ota_src; lw a3, 0(t0); beqz a3, 1f
    lbu     t0, 0(a3); beqz t0, 1f
    mv      a0, s5; li a1, 127; li a2, 15; li a4, 1; call _cv_right_col
1:  mv      a0, s5; li a1, 1; li a2, 28; la a3, .Ls_ota_cancel_s; call _cv_text_fg
    lw      a1, 136(sp); beqz a1, 2f
    addi    a0, sp, 80; srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    mv      a0, s5; li a1, 127; li a2, 28; addi a3, sp, 80; li a4, 1; call _cv_right_col
2:  mv      a0, s5; li a1, 12; li a2, 44; li a3, 14; la a4, .Ls_ota_accept_s; call _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_status:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    mv      s9, a0
    addi    a0, sp, 80; lw a1, 128(sp); lw a2, 132(sp); lw a3, 136(sp); call _fmt_ota_right
    mv      a0, s5; li a1, 127; li a2, 15; addi a3, sp, 80; li a4, 1; call _cv_right_col
    li      t0, 96; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 1; li a2, 15; mv a3, s9; call _cv_text_fg
    li      t0, 128; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 0; li a2, 28; li a3, 128; li a4, 12; lw a5, 132(sp); lw a6, 136(sp); call _cv_progress
    addi    a0, sp, 32; lw a1, 132(sp); srli a1, a1, 10; call _fmt_u32_p
    la      a1, .Ls_sl_sp; call _fmt_cstr
    lw      a1, 136(sp); srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    mv      a0, s5; li a1, 1; li a2, 127; li a3, 46; addi a4, sp, 32; lw a5, 140(sp); call _cv_kv_row
    j       .Lsrf_ok

.Loled_ble_pin:
    mv      a0, s5; li a1, 6; li a2, 18; li a3, 1; call _cv_icon_ble
    mv      a0, s5; li a1, 26; li a2, 17; la a3, .Ls_ble_enter; call _cv_text_fg
    addi    a0, sp, 32; call _fmt_ble_pin6
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 26; li a2, 32; addi a3, sp, 32; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Lsrf_ok

.Loled_dots:
    mv      a2, s6; bltu a2, s8, 1f; addi a2, s8, -1
1:  mv      a0, s5; li a1, 60; mv a3, s8; call _cv_dots
    j       .Lsrf_ok

/* ============================================================================
 * LAYOUT B: Full-Bleed 160x80 RGB565 IPS TFT (mode 1: Heltec T096)
 * ============================================================================ */
.Llay_tft160:
    mv      a0, s5; li a1, 0; li a2, 0; li a3, 160; li a4, 14; li a5, COL_TFT_HDR; call _cv_fill_rect
    mv      a0, s5; li a1, 0; li a2, 160; li a3, 14; li a4, COL_TFT_CARDBD; call _cv_hline

    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 1f
    li      t0, 160; mul s9, s6, t0; divu s9, s9, s8
    addi    s10, s6, 1; mul s10, s10, t0; divu s10, s10, s8; j 2f
1:  li      s9, 0; li s10, 160
2:  mv      a0, s5; mv a1, s9; mv a2, s10; li a3, 14; lhu a4, CV_ACC(s5); call _cv_hline
    mv      a0, s5; mv a1, s9; mv a2, s10; li a3, 15; lhu a4, CV_ACC(s5); call _cv_hline

    lhu     s9, NODE_OFF_BATT_MV(s1)
    beqz    s7, 3f
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 3f
    li      a1, 149; beqz s9, 31f; li a1, 118
31: mv      a0, s5; li a2, 2; li a3, 0; call _cv_icon_ble
3:  beqz    s9, 4f
    addi    a0, sp, 32; mv a1, s9; li a2, 0; call _fmt_volts
    mv      a0, s5; li a1, 156; li a2, 3; addi a3, sp, 32; lhu a4, CV_FG(s5); call _cv_right_col
4:  mv      a0, s1; mv a1, s7; mv a2, s6; call _resolve_title
    mv      a3, a0
    li      t0, 124; beqz s7, 5f
    li      t1, UI_PAGE_OTA_STATUS; bgeu s6, t1, 5f
    li      t0, 115
5:  bnez    s9, 51f; addi t0, t0, 28
51: sh      t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 4; li a2, 3; call _cv_text_fg
    li      t0, 160; sh t0, CV_XMAX(s5)

    li      a4, 52; li t0, UI_PAGE_OTA_STATUS; bltu s6, t0, 6f; li a4, 58
6:  mv      a0, s5; li a1, 3; li a2, 18; li a3, 154; call _cv_card

    li      t0, UI_PAGE_OTA_PROMPT; beq s6, t0, .Lt160_ota_prompt
    li      t0, UI_PAGE_BLE_PIN;    beq s6, t0, .Lt160_ble_pin
    li      t0, UI_PAGE_OTA_STATUS; beq s6, t0, .Lt160_ota_status
    beqz    s7, .Lt160_rptr
    beqz    s6, .Lt160_cp0
    li      t0, 1; beq s6, t0, .Lt160_cp1
    li      t0, 2; beq s6, t0, .Lt160_nb
    li      t0, 3; beq s6, t0, .Lt160_radio
    li      t0, 4; beq s6, t0, .Lt160_gps
    j       .Lt160_adv

.Lt160_cp0:
    addi    a0, sp, 32; mv a1, s1; call _ui_fmt_home_clock
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 24; li a2, 37; addi a3, sp, 32; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 96; li a2, 36; li a3, 24; li a4, 16; lbu a5, UI_UNREAD(s0); call _cv_icon_env
    addi    a0, sp, 80; lbu a1, UI_UNREAD(s0); call _fmt_u32_p
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 126; li a2, 37; addi a3, sp, 80; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Lt160_dots

.Lt160_cp1:
    li      a0, 0; addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_get_msg
    beqz    a0, .Lt160_msg_emp
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; li a1, 150; li a2, 23; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    li      t0, 118; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 23; lw a3, 132(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 160; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 9; li a2, 36; li a3, 2; li a4, 24; lhu a5, CV_ACC(s5); call _cv_fill_rect
    mv      a0, s5; li a1, 15; li a2, 37; li a3, 136; li a4, (13 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped
    j       .Lt160_dots
.Lt160_msg_emp:
    mv      a0, s5; li a1, 69; li a2, 26; li a3, 22; li a4, 14; li a5, 0; call _cv_icon_env
    mv      a0, s5; li a1, 80; li a2, 48; la a3, .Ls_no_msgs; lhu a4, CV_DIM(s5); call _cv_center_col
    j       .Lt160_dots

.Lt160_nb:
    lw      s9, NODE_OFF_NEIGHBOR_COUNT(s1)
    bnez    s9, 1f
    mv      a0, s5; li a1, 80; li a2, 40; la a3, .Ls_pusto; lhu a4, CV_DIM(s5); call _cv_center_col
    j       .Lt160_dots
1:  li      t0, 3; bleu s9, t0, 2f; mv s9, t0
2:  li      s10, 0
3:  bgeu    s10, s9, .Lt160_dots
    mv      a0, s1; mv a1, s10; addi a2, sp, 32; addi a3, sp, 80; li a4, 1; call _fmt_nbr_entry
    li      t0, 15; mul a3, s10, t0; addi a3, a3, 23
    mv      a0, s5; li a1, 10; li a2, 150; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    addi    s10, s10, 1; j 3b

.Lt160_radio:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz
    la      a1, .Ls_sp_mhz; call _fmt_cstr
    addi    a0, sp, 80; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p
    la      a1, .Ls_sp_dbm; call _fmt_cstr
    mv      a0, s5; li a1, 10; li a2, 23; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    mv      a0, s5; li a1, 150; li a2, 23; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr; lw a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    la      a1, .Ls_dot_cr; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 10; li a2, 38; addi a3, sp, 32; call _cv_text_fg

    addi    a0, sp, 32; mv a1, s1; li a2, 1; call _fmt_rssi_lbl
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    li      a1, '/'; call _fmt_chr; lw a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 53; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Lt160_dots

.Lt160_gps:
    mv      a0, s5; li a1, 10; li a2, 23; li a3, 11; call _cv_sat
    mv      a0, s1; addi a1, sp, 80; call _ui_gps_info
    mv      s9, a0
    mv      a0, s5; li a1, 26; li a2, 25; addi a3, sp, 80; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; beq s9, t0, 1f
    li      t0, 2; beq s9, t0, 2f
    mv      a0, s5; li a1, 10; li a2, 38; la a3, .Ls_gps_wait; lhu a4, CV_DIM(s5); call _cv_text_col; j 3f
2:  mv      a0, s5; li a1, 10; li a2, 38; la a3, .Ls_gps_pwr_off; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 10; li a2, 52; li a3, 13; la a4, .Ls_act_gps_on; call _cv_hold_pill
    j       .Lt160_dots
1:  addi    a0, sp, 32; lw a1, NODE_OFF_LAT(s1); call _fmt_udeg
    li      a1, ' '; call _fmt_chr; lw a1, NODE_OFF_LON(s1); call _fmt_udeg
    mv      a0, s5; li a1, 10; li a2, 38; addi a3, sp, 32; call _cv_text_fg
3:  mv      a0, s5; li a1, 10; li a2, 52; li a3, 13; la a4, .Ls_act_gps; call _cv_hold_pill
    j       .Lt160_dots

.Lt160_adv:
    xori    a4, s7, 1; mv a0, s5; li a1, 26; li a2, 33; li a3, 11; call _cv_icon_beacon
    mv      a0, s5; li a1, 48; li a2, 24; la a3, .Ls_adv_local; call _cv_text_fg
    mv      a0, s5; li a1, 48; li a2, 36; la a3, .Ls_adv_0hop; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 48; li a2, 51; li a3, 13; la a4, .Ls_act_send; call _cv_hold_pill
    j       .Lt160_dots

.Lt160_rptr:
    beqz    s6, .Lt160_rp0
    li      t0, 1; beq s6, t0, .Lt160_nb
    li      t0, 2; beq s6, t0, .Lt160_rp2
    li      t0, 3; beq s6, t0, .Lt160_rp3
    j       .Lt160_rp4

.Lt160_rp0:
    mv      a0, s5; li a1, 10; li a2, 23; la a3, .Ls_lbl_id; lhu a4, CV_DIM(s5); call _cv_text_col
    addi    a0, sp, 80; la a1, .Ls_id_pfx; call _fmt_cstr
    addi    a1, s1, NODE_OFF_PUB_KEY; li a2, 2; call _fmt_hex
    mv      a0, s5; li a1, 150; li a2, 23; addi a3, sp, 80; lhu a4, CV_ACC(s5); call _cv_right_col
    addi    a0, sp, 80; lw a1, NODE_OFF_UPTIME_MS(s1); call _fmt_uptime
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 38; la a4, .Ls_lbl_up; addi a5, sp, 80; call _cv_kv_row
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 53; la a4, .Ls_lbl_fw; la a5, .Ls_fw_passport; call _cv_kv_row
    j       .Lt160_dots

.Lt160_rp2:
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 10; li a2, 76; li a3, 23; la a4, .Ls_lbl_rx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 84; li a2, 150; li a3, 23; la a4, .Ls_lbl_tx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_FWD_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 10; li a2, 76; li a3, 38; la a4, .Ls_lbl_fwd; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_ERR_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 84; li a2, 150; li a3, 38; la a4, .Ls_lbl_crc; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; call _fmt_airtime_val
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 53; la a4, .Ls_lbl_air; addi a5, sp, 80; call _cv_kv_row
    j       .Lt160_dots

.Lt160_rp3:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 10; li a2, 22; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    mv      s9, a0; li t0, 1; sb t0, CV_SCALE(s5)
    mv      a0, s5; addi a1, s9, 4; li a2, 28; la a3, .Ls_mhz; call _cv_text_fg

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr
    lbu     a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_cr; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr; lw a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    mv      a0, s5; li a1, 10; li a2, 40; addi a3, sp, 32; call _cv_text_fg

    addi    a0, sp, 32; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p; la a1, .Ls_sp_dbm; call _fmt_cstr
    addi    a0, sp, 80; li a1, 1; call _fmt_noise
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 54; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Lt160_dots

.Lt160_rp4:
    addi    a0, sp, 80; mv a1, s1; call _fmt_powersave_val
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 23; la a4, .Ls_lbl_powersave; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; call _fmt_duty_val
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 37; la a4, .Ls_lbl_duty; addi a5, sp, 80; call _cv_kv_row
    mv      a0, s5; li a1, 10; li a2, 52; li a3, 13; la a4, .Ls_act_ble_win; call _cv_hold_pill
    j       .Lt160_dots

.Lt160_ota_prompt:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    addi    a0, sp, 80; sb zero, 0(a0)
    la      t0, .Lw_ota_src; lw a1, 0(t0); beqz a1, 1f
    lbu     t0, 0(a1); beqz t0, 1f
    call    _fmt_cstr
    lw      t0, 136(sp); beqz t0, 2f
    la      a1, .Ls_middot_sp; call _fmt_cstr
1:  lw      a1, 136(sp); beqz a1, 2f
    srli    a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
2:  mv      a0, s5; li a1, 150; li a2, 23; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    li      t0, 88; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 23; lw a3, 140(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 160; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 38; la a3, .Ls_ota_cancel_s; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 10; li a2, 54; li a3, 14; la a4, .Ls_ota_accept_s; call _cv_hold_pill
    j       .Lsrf_ok

.Lt160_ota_status:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    mv      s9, a0
    addi    a0, sp, 80; lw a1, 128(sp); lw a2, 132(sp); lw a3, 136(sp); call _fmt_ota_right
    mv      a0, s5; li a1, 150; li a2, 24; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col
    li      t0, 114; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 24; mv a3, s9; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 160; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 10; li a2, 39; li a3, 140; li a4, 13; lw a5, 132(sp); lw a6, 136(sp); call _cv_progress
    addi    a0, sp, 32; lw a1, 132(sp); srli a1, a1, 10; call _fmt_u32_p
    la      a1, .Ls_sl_sp; call _fmt_cstr
    lw      a1, 136(sp); srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    mv      a0, s5; li a1, 10; li a2, 150; li a3, 58; addi a4, sp, 32; lw a5, 140(sp); call _cv_kv_row
    j       .Lsrf_ok

.Lt160_ble_pin:
    mv      a0, s5; li a1, 14; li a2, 35; li a3, 1; call _cv_icon_ble
    mv      a0, s5; li a1, 36; li a2, 25; la a3, .Ls_ble_enter; lhu a4, CV_DIM(s5); call _cv_text_col
    addi    a0, sp, 32; call _fmt_ble_pin6
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 36; li a2, 40; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Lsrf_ok

.Lt160_dots:
    mv      a2, s6; bltu a2, s8, 1f; addi a2, s8, -1
1:  mv      a0, s5; li a1, 74; mv a3, s8; call _cv_dots
    j       .Lsrf_ok

/* ============================================================================
 * LAYOUT C: Large High-Res Screens (240x135 ST7789 TFT, 200x200 & 250x122 EPD)
 * ============================================================================ */
.Llay_large:
    lhu     s9, CV_W(s5)                /* W */
    lhu     s10, CV_H(s5)               /* H */

    lbu     t0, CV_MODE(s5); li t1, 2; bne t0, t1, 1f
    mv      a0, s5; li a1, 0; li a2, 0; mv a3, s9; li a4, 22; li a5, COL_TFT_HDR; call _cv_fill_rect
1:  lhu     a4, CV_FG(s5)
    lbu     t0, CV_MODE(s5); li t1, 2; bne t0, t1, 11f; li a4, COL_TFT_CARDBD
11: mv      a0, s5; li a1, 0; mv a2, s9; li a3, 22; call _cv_hline
    lhu     a4, CV_FG(s5)
    lbu     t0, CV_MODE(s5); li t1, 2; bne t0, t1, 12f; li a4, COL_TFT_CARDBD
12: mv      a0, s5; li a1, 0; mv a2, s9; li a3, 23; call _cv_hline

    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 2f
    mul     t1, s6, s9; divu t1, t1, s8
    addi    t2, s6, 1; mul t2, t2, s9; divu t2, t2, s8; j 3f
2:  li      t1, 0; mv t2, s9
3:  sw      t1, 132(sp); sw t2, 136(sp)
    mv      a0, s5; mv a1, t1; mv a2, t2; li a3, 24; lhu a4, CV_ACC(s5); call _cv_hline
    lw      a1, 132(sp); lw a2, 136(sp)
    mv      a0, s5; li a3, 25; lhu a4, CV_ACC(s5); call _cv_hline

    lhu     t0, NODE_OFF_BATT_MV(s1); sw t0, 140(sp)
    beqz    t0, 4f
    addi    a0, sp, 32; mv a1, t0; li a2, 0; call _fmt_volts
    mv      a0, s5; addi a1, s9, -6; li a2, 8; addi a3, sp, 32; lhu a4, CV_FG(s5); call _cv_right_col
4:  beqz    s7, 5f
    li      t0, UI_PAGE_OTA_STATUS; bgeu s6, t0, 5f
    lw      t0, 140(sp)
    addi    a1, s9, -20; beqz t0, 41f; addi a1, s9, -51
41: mv      a0, s5; li a2, 3; li a3, 1; call _cv_icon_ble
5:  mv      a0, s1; mv a1, s7; mv a2, s6; call _resolve_title
    mv      a3, a0
    addi    t0, s9, -38
    beqz    s7, 6f
    li      t1, UI_PAGE_OTA_STATUS; bgeu s6, t1, 6f
    addi    t0, s9, -55
6:  lw      t1, 140(sp); bnez t1, 61f; addi t0, t0, 32
61: sh      t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 6; li a2, 4; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    sh      s9, CV_XMAX(s5)

    addi    a4, s10, -44
    li      t0, UI_PAGE_OTA_STATUS; bltu s6, t0, 7f; addi a4, s10, -36
7:  mv      a0, s5; li a1, 4; li a2, 30; addi a3, s9, -8; call _cv_card

    li      t0, UI_PAGE_OTA_PROMPT; beq s6, t0, .Llg_ota_prompt
    li      t0, UI_PAGE_BLE_PIN;    beq s6, t0, .Llg_ble_pin
    li      t0, UI_PAGE_OTA_STATUS; beq s6, t0, .Llg_ota_status
    beqz    s7, .Llg_rptr
    beqz    s6, .Llg_cp0
    li      t0, 1; beq s6, t0, .Llg_cp1
    li      t0, 2; beq s6, t0, .Llg_nb
    li      t0, 3; beq s6, t0, .Llg_radio
    li      t0, 4; beq s6, t0, .Llg_gps
    j       .Llg_adv

.Llg_cp0:
    addi    a0, sp, 32; mv a1, s1; call _ui_fmt_home_clock
    li      t0, 170; bgeu s10, t0, .Llg_cp0_sq

    li      t0, 3; sb t0, CV_SCALE(s5)
    addi    a1, s9, -162; srli a1, a1, 1
    addi    a2, s10, 16;  srli a2, a2, 1; addi a2, a2, -10
    mv      a0, s5; addi a3, sp, 32; call _cv_text_fg

    li      t0, 1; sb t0, CV_SCALE(s5)
    addi    a1, s9, -162; srli a1, a1, 1; addi a1, a1, 105
    addi    a2, s10, 16;  srli a2, a2, 1; addi a2, a2, -11
    mv      a0, s5; li a3, 32; li a4, 22; lbu a5, UI_UNREAD(s0); call _cv_icon_env

    addi    a0, sp, 80; lbu a1, UI_UNREAD(s0); call _fmt_u32_p
    li      t0, 3; sb t0, CV_SCALE(s5)
    addi    a1, s9, -162; srli a1, a1, 1; addi a1, a1, 147
    addi    a2, s10, 16;  srli a2, a2, 1; addi a2, a2, -10
    mv      a0, s5; addi a3, sp, 80; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Llg_dots

.Llg_cp0_sq:
    li      t0, 3; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 100; li a2, 74; addi a3, sp, 32; lhu a4, CV_FG(s5); call _cv_center_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 68; li a2, 116; li a3, 36; li a4, 24; lbu a5, UI_UNREAD(s0); call _cv_icon_env
    addi    a0, sp, 80; lbu a1, UI_UNREAD(s0); call _fmt_u32_p
    li      t0, 3; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 116; li a2, 118; addi a3, sp, 80; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Llg_dots

.Llg_cp1:
    li      a0, 0; addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_get_msg
    beqz    a0, .Llg_msg_emp
    li      t0, 2; bltu a0, t0, .Llg_msg_1
    li      t0, 170; bgeu s10, t0, .Llg_msg_2sq
    li      t0, 130; bltu s10, t0, .Llg_msg_1

    /* 240x135 2-message list */
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; addi a1, s9, -14; li a2, 36; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    addi    t0, s9, -46; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 36; lw a3, 132(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    sh      s9, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 48; li a3, 2; li a4, 20; lhu a5, CV_ACC(s5); call _cv_fill_rect
    mv      a0, s5; li a1, 20; li a2, 48; addi a3, s9, -34; li a4, (11 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped

    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 73; lhu a4, CV_CARDBD(s5); call _cv_hline

    li      a0, 1; addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_get_msg
    beqz    a0, .Llg_dots
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; addi a1, s9, -14; li a2, 79; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    addi    t0, s9, -46; sh t0, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 79; lw a3, 132(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    sh      s9, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 91; li a3, 2; li a4, 20; lhu a5, CV_DIM(s5); call _cv_fill_rect
    mv      a0, s5; li a1, 20; li a2, 91; addi a3, s9, -34; li a4, (11 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_2sq:
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; addi a1, s9, -14; li a2, 42; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    addi    t0, s9, -46; sh t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 38; lw a3, 132(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 58; li a3, 3; li a4, 26; lhu a5, CV_ACC(s5); call _cv_fill_rect
    mv      a0, s5; li a1, 22; li a2, 60; addi a3, s9, -36; li a4, (14 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped

    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 96; lhu a4, CV_CARDBD(s5); call _cv_hline

    li      a0, 1; addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_get_msg
    beqz    a0, .Llg_dots
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; addi a1, s9, -14; li a2, 108; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    addi    t0, s9, -46; sh t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 104; lw a3, 132(sp); call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)
    mv      a0, s5; li a1, 14; li a2, 126; addi a3, s9, -28; li a4, (14 | (2 << 16)); lw a5, 136(sp); call _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_1:
    addi    a0, sp, 80; mv a1, s1; lw a2, 140(sp); call _fmt_msg_ts
    mv      a0, s5; addi a1, s9, -14; li a2, 42; addi a3, sp, 80; lhu a4, CV_DIM(s5); call _cv_right_col
    addi    t0, s9, -48; sh t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 38; lw a3, 132(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)
    li      a4, 28; li t0, 130; bltu s10, t0, 1f; li a4, 40
1:  mv      a0, s5; li a1, 14; li a2, 58; li a3, 3; lhu a5, CV_ACC(s5); call _cv_fill_rect
    li      a4, (14 | (2 << 16)); li t0, 130; bltu s10, t0, 2f; li a4, (14 | (3 << 16))
2:  mv      a0, s5; li a1, 22; li a2, 60; addi a3, s9, -36; lw a5, 136(sp); call _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_emp:
    addi    a1, s9, -32; srli a1, a1, 1
    addi    a2, s10, 12; srli a2, a2, 1; addi a2, a2, -22
    mv      a0, s5; li a3, 32; li a4, 20; li a5, 0; call _cv_icon_env
    srli    a1, s9, 1; addi a2, s10, 12; srli a2, a2, 1; addi a2, a2, 6
    mv      a0, s5; la a3, .Ls_no_msgs; lhu a4, CV_DIM(s5); call _cv_center_col
    j       .Llg_dots

.Llg_nb:
    lw      t0, NODE_OFF_NEIGHBOR_COUNT(s1); bnez t0, 1f
    srli    a1, s9, 1; addi a2, s10, 10; srli a2, a2, 1
    mv      a0, s5; la a3, .Ls_pusto; lhu a4, CV_DIM(s5); call _cv_center_col
    j       .Llg_dots
1:  li      t1, 3; li t2, 170; bltu s10, t2, 2f; li t1, 4
2:  bleu    t0, t1, 3f; mv t0, t1
3:  sw      t0, 132(sp); sw zero, 136(sp)
4:  lw      a1, 136(sp); lw t0, 132(sp); bgeu a1, t0, .Llg_dots
    mv      a0, s1; addi a2, sp, 32; addi a3, sp, 80; li a4, 1; call _fmt_nbr_entry
    lw      t1, 136(sp)
    li      t0, 20; li t2, 170; bltu s10, t2, 5f; li t0, 24
5:  mul     a3, t1, t0; addi a3, a3, 40
    mv      a0, s5; li a1, 14; addi a2, s9, -14; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    lw      t1, 136(sp); addi t1, t1, 1; sw t1, 136(sp); j 4b

.Llg_radio:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz; la a1, .Ls_sp_mhz; call _fmt_cstr
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 38; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)

    addi    a0, sp, 80; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p; la a1, .Ls_sp_dbm; call _fmt_cstr
    mv      a0, s5; addi a1, s9, -14; li a2, 43; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr; lw a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    la      a1, .Ls_dot_cr; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    addi    a0, sp, 80; li a1, 0; call _fmt_noise
    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 64; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row

    addi    a0, sp, 32; mv a1, s1; li a2, 1; call _fmt_rssi_lbl
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    li      a1, ' '; call _fmt_chr; li a1, '/'; call _fmt_chr; li a1, ' '; call _fmt_chr
    lw      a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 82; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Llg_dots

.Llg_gps:
    mv      a0, s1; addi a1, sp, 80; call _ui_gps_info
    sw      a0, 132(sp)
    li      t0, 1; beq a0, t0, .Llg_gps_fix

    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 40; addi a3, sp, 80; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    lw      t0, 132(sp); li t1, 2
    la      a3, .Ls_gps_wait; bne t0, t1, 1f; la a3, .Ls_gps_pwr_off
1:  mv      a0, s5; li a1, 14; li a2, 64; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 14; li a2, 80; li a3, 14; call _cv_sat
    lw      t0, 132(sp); li t1, 2
    la      a4, .Ls_act_gps; bne t0, t1, 2f; la a4, .Ls_act_gps_on
2:  mv      a0, s5; addi a1, s9, -96; addi a2, s10, -38; li a3, 17; call _cv_hold_pill
    j       .Llg_dots

.Llg_gps_fix:
    addi    a0, sp, 32; lw a1, NODE_OFF_LAT(s1); call _fmt_udeg
    li      t0, 2; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 38; addi a3, sp, 32; call _cv_text_fg
    addi    a0, sp, 32; lw a1, NODE_OFF_LON(s1); call _fmt_udeg
    mv      a0, s5; li a1, 14; li a2, 58; addi a3, sp, 32; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 14; li a2, 80; li a3, 14; call _cv_sat
    mv      a0, s5; li a1, 34; li a2, 84; addi a3, sp, 80; lhu a4, CV_ACC(s5); call _cv_text_col
    mv      a0, s5; addi a1, s9, -96; addi a2, s10, -38; li a3, 17; la a4, .Ls_act_gps; call _cv_hold_pill
    j       .Llg_dots

.Llg_adv:
    xori    a4, s7, 1; mv a0, s5; li a1, 34; li a2, 56; li a3, 16; call _cv_icon_beacon
    li      t0, 2; sb t0, CV_SCALE(s5)
    la      a3, .Ls_adv_flood; beqz s7, 1f; la a3, .Ls_adv_local
1:  mv      a0, s5; li a1, 66; li a2, 42; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)
    la      a3, .Ls_adv_fsub; beqz s7, 2f; la a3, .Ls_adv_0hop
2:  mv      a0, s5; li a1, 66; li a2, 62; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 66; addi a2, s10, -38; li a3, 17; la a4, .Ls_act_send; call _cv_hold_pill
    j       .Llg_dots

.Llg_rptr:
    beqz    s6, .Llg_rp0
    li      t0, 1; beq s6, t0, .Llg_nb
    li      t0, 2; beq s6, t0, .Llg_rp2
    li      t0, 3; beq s6, t0, .Llg_rp3
    j       .Llg_rp4

.Llg_rp0:
    addi    a0, sp, 32; la a1, .Ls_id_hash; call _fmt_cstr
    addi    a1, s1, NODE_OFF_PUB_KEY; li a2, 2; call _fmt_hex
    li      t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 1f; li a2, 44
1:  mv      a0, s5; li a1, 14; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    li      a3, 58; li t0, 170; bltu s10, t0, 2f; li a3, 70
2:  mv      a0, s5; li a1, 14; addi a2, s9, -14; lhu a4, CV_CARDBD(s5); call _cv_hline
    addi    a0, sp, 80; lw a1, NODE_OFF_UPTIME_MS(s1); call _fmt_uptime
    li      a3, 66; li t0, 170; bltu s10, t0, 3f; li a3, 86
3:  mv      a0, s5; li a1, 14; addi a2, s9, -14; la a4, .Ls_lbl_up; addi a5, sp, 80; call _cv_kv_row
    li      a3, 84; li t0, 170; bltu s10, t0, 4f; li a3, 112
4:  mv      a0, s5; li a1, 14; addi a2, s9, -14; la a4, .Ls_lbl_fw; la a5, .Ls_fw_passport; call _cv_kv_row
    j       .Llg_dots

.Llg_rp2:
    addi    a0, sp, 80; lw a1, NODE_OFF_RX_COUNT(s1); call _fmt_u32_p
    srli    a2, s9, 1; addi a2, a2, -8
    mv      a0, s5; li a1, 14; li a3, 40; la a4, .Ls_lbl_rx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_TX_COUNT(s1); call _fmt_u32_p
    srli    a1, s9, 1; addi a1, a1, 6; addi a2, s9, -14
    mv      a0, s5; li a3, 40; la a4, .Ls_lbl_tx; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_FWD_COUNT(s1); call _fmt_u32_p
    srli    a2, s9, 1; addi a2, a2, -8
    mv      a0, s5; li a1, 14; li a3, 62; la a4, .Ls_lbl_fwd; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; lw a1, NODE_OFF_ERR_COUNT(s1); call _fmt_u32_p
    srli    a1, s9, 1; addi a1, a1, 6; addi a2, s9, -14
    mv      a0, s5; li a3, 62; la a4, .Ls_lbl_crc; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; call _fmt_airtime_val
    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 84; la a4, .Ls_lbl_air; addi a5, sp, 80; call _cv_kv_row
    j       .Llg_dots

.Llg_rp3:
    addi    a0, sp, 32; lw a1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s1); call _fmt_freq_mhz
    li      t0, 3; sb t0, CV_SCALE(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 1f; li a2, 44
1:  mv      a0, s5; li a1, 14; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    addi    a1, a0, 6; li t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 45; li t0, 170; bltu s10, t0, 2f; li a2, 51
2:  mv      a0, s5; la a3, .Ls_mhz; call _cv_text_fg
    li      t0, 1; sb t0, CV_SCALE(s5)

    addi    a0, sp, 32; la a1, .Ls_sf; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_cr; call _fmt_cstr; lbu a1, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1); call _fmt_u32_p
    la      a1, .Ls_dot_bw; call _fmt_cstr; lw a1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1); call _fmt_bw_khz
    li      a2, 68; li t0, 170; bltu s10, t0, 3f; li a2, 80
3:  mv      a0, s5; li a1, 14; addi a3, sp, 32; call _cv_text_fg

    addi    a0, sp, 32; lb a1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s1); call _fmt_i32_p; la a1, .Ls_sp_dbm; call _fmt_cstr
    addi    a0, sp, 80; li a1, 1; call _fmt_noise
    li      a3, 86; li t0, 170; bltu s10, t0, 4f; li a3, 104
4:  mv      a0, s5; li a1, 14; addi a2, s9, -14; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    j       .Llg_dots

.Llg_rp4:
    addi    a0, sp, 80; mv a1, s1; call _fmt_powersave_val
    li      a3, 40; li t0, 170; bltu s10, t0, 1f; li a3, 46
1:  mv      a0, s5; li a1, 14; addi a2, s9, -14; la a4, .Ls_lbl_powersave; addi a5, sp, 80; call _cv_kv_row
    addi    a0, sp, 80; call _fmt_duty_val
    li      a3, 60; li t0, 170; bltu s10, t0, 2f; li a3, 70
2:  mv      a0, s5; li a1, 14; addi a2, s9, -14; la a4, .Ls_lbl_duty; addi a5, sp, 80; call _cv_kv_row
    mv      a0, s5; li a1, 14; addi a2, s10, -36; li a3, 16; la a4, .Ls_act_ble_win; call _cv_hold_pill
    j       .Llg_dots

.Llg_ota_prompt:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    addi    a0, sp, 80; sb zero, 0(a0)
    la      t0, .Lw_ota_src; lw a1, 0(t0); beqz a1, 1f
    lbu     t0, 0(a1); beqz t0, 1f
    call    _fmt_cstr
    lw      t0, 136(sp); beqz t0, 2f
    la      a1, .Ls_middot_sp; call _fmt_cstr
1:  lw      a1, 136(sp); beqz a1, 2f
    srli    a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
2:  li      a2, 40; li t0, 170; bltu s10, t0, 3f; li a2, 46
3:  mv      a0, s5; addi a1, s9, -14; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    addi    t0, s9, -78; sh t0, CV_XMAX(s5)
    li      t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 36; li t0, 170; bltu s10, t0, 4f; li a2, 42
4:  mv      a0, s5; li a1, 14; lw a3, 140(sp); lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)

    li      a2, 56; li t0, 170; bltu s10, t0, 5f; li a2, 74
5:  mv      a0, s5; li a1, 14; la a3, .Ls_ota_ask; call _cv_text_fg
    li      a2, 70; li t0, 170; bltu s10, t0, 6f; li a2, 96
6:  mv      a0, s5; li a1, 14; la a3, .Ls_ota_cancel_s; lhu a4, CV_DIM(s5); call _cv_text_col
    mv      a0, s5; li a1, 14; addi a2, s10, -36; li a3, 16; la a4, .Ls_ota_accept_s; call _cv_hold_pill
    j       .Lsrf_ok

.Llg_ota_status:
    lw      a0, 128(sp); addi a1, sp, 132; addi a2, sp, 136; addi a3, sp, 140; call _ui_ota_info
    lw      t0, 128(sp); li t1, OTA_UI_READY; bne t0, t1, 1f
    li      t1, 220; bgeu s9, t1, 1f; la a0, .Ls_ota_rdy_s
1:  mv      s6, a0                      /* stage_cstr */

    addi    a0, sp, 80; lw a1, 128(sp); lw a2, 132(sp); lw a3, 136(sp); call _fmt_ota_right
    li      t0, 2; sb t0, CV_SCALE(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 2f; li a2, 44
2:  mv      a0, s5; addi a1, s9, -14; addi a3, sp, 80; lhu a4, CV_FG(s5); call _cv_right_col

    addi    t0, s9, -64; sh t0, CV_XMAX(s5)
    li      a2, 38; li t0, 170; bltu s10, t0, 3f; li a2, 44
3:  mv      a0, s5; li a1, 14; mv a3, s6; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5); sh s9, CV_XMAX(s5)

    li      a2, 60; li t0, 170; bltu s10, t0, 4f; li a2, 72
4:  mv      a0, s5; li a1, 14; addi a3, s9, -28; li a4, 16; lw a5, 132(sp); lw a6, 136(sp); call _cv_progress

    addi    a0, sp, 32; lw a1, 132(sp); srli a1, a1, 10; call _fmt_u32_p
    la      a1, .Ls_sl_sp; call _fmt_cstr
    lw      a1, 136(sp); srli a1, a1, 10; call _fmt_u32_p; la a1, .Ls_sp_kib; call _fmt_cstr
    li      a3, 84; li t0, 170; bltu s10, t0, 5f; li a3, 102
5:  mv      a0, s5; li a1, 14; addi a2, s9, -14; addi a4, sp, 32; lw a5, 140(sp); call _cv_kv_row

    li      t0, 170; bltu s10, t0, .Lsrf_ok
    la      t0, .Lw_ota_src; lw a5, 0(t0); beqz a5, .Lsrf_ok
    lbu     t0, 0(a5); beqz t0, .Lsrf_ok
    mv      a0, s5; li a1, 14; addi a2, s9, -14; li a3, 126; la a4, .Ls_lbl_src; call _cv_kv_row
    j       .Lsrf_ok

.Llg_ble_pin:
    mv      a0, s5; li a1, 16; li a2, 42; li a3, 1; call _cv_icon_ble
    mv      a0, s5; li a1, 38; li a2, 45; la a3, .Ls_ble_enter; lhu a4, CV_DIM(s5); call _cv_text_col
    addi    a0, sp, 32; call _fmt_ble_pin6
    li      t0, 3; sb t0, CV_SCALE(s5)
    mv      a0, s5; li a1, 24; li a2, 68; addi a3, sp, 32; lhu a4, CV_ACC(s5); call _cv_text_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Lsrf_ok

.Llg_dots:
    mv      a2, s6; bltu a2, s8, 1f; addi a2, s8, -1
1:  mv      a0, s5; addi a1, s10, -8; mv a3, s8; call _cv_dots

.Lsrf_ok:
    li      a0, 1
    j       .Lsrf_epi
.Lsrf_dark:
    li      a0, 0
.Lsrf_epi:
    lw      ra, 220(sp); lw s0, 216(sp); lw s1, 212(sp); lw s2, 208(sp)
    lw      s3, 204(sp); lw s4, 200(sp); lw s5, 196(sp); lw s6, 192(sp)
    lw      s7, 188(sp); lw s8, 184(sp); lw s9, 180(sp); lw s10, 176(sp)
    addi    sp, sp, 224
    ret
.size mc_ui_render_surface, .-mc_ui_render_surface

/* ============================================================================
 * Read-Only UI Strings & 5x7 ASCII + Cyrillic Fonts
 * ============================================================================ */
.section .rodata.ui_strings, "a", @progbits
.balign 4
.Lui_comp_titles:
    .word   .Lt_c_home, .Lt_c_msg_w, .Lt_c_near, .Lt_c_rad, .Lt_c_gps, .Lt_c_adv
.Lui_rptr_titles:
    .word   .Lt_r_home, .Lt_r_near, .Lt_r_traf, .Lt_c_rad, .Lt_r_pwr

.Lt_c_home:         .asciz "Узел"
.Lt_c_msg_w:        .asciz "Сообщения"
.Lt_c_near:         .asciz "Рядом"
.Lt_c_rad:          .asciz "Радио"
.Lt_c_gps:          .asciz "GPS"
.Lt_c_adv:          .asciz "Анонс"
.Lt_r_home:         .asciz "Репитер"
.Lt_r_near:         .asciz "Соседи"
.Lt_r_traf:         .asciz "Трафик"
.Lt_r_pwr:          .asciz "Система"
.Lt_ota_prompt:     .asciz "Запрос OTA"
.Lt_ota_status:     .asciz "Обновление ПО"
.Lt_ble_pin:        .asciz "Bluetooth · PIN"
.Ls_ble_enter:      .asciz "Код сопряжения"

.Ls_empty:          .asciz ""
.Ls_v_cyr:          .asciz "В"
.Ls_m_cyr:          .asciz "м"
.Ls_h_cyr:          .asciz "ч"
.Ls_d_cyr:          .asciz "д"
.Ls_lt1m:           .asciz "<1м"
.Ls_h_sp_cyr:       .asciz "ч "
.Ls_d_sp_cyr:       .asciz "д "
.Ls_mhz:            .asciz "МГц"
.Ls_sp_mhz:         .asciz " МГц"
.Ls_sp_dbm:         .asciz " дБм"
.Ls_db_sp:          .asciz " дБ"
.Ls_sf:             .asciz "SF"
.Ls_dot_bw:         .asciz " · BW "
.Ls_dot_cr:         .asciz " · CR"
.Ls_id_hash:        .asciz "ID #"
.Ls_id_pfx:         .asciz "#"
.Ls_dot_id:         .asciz " · #"
.Ls_hop_dot:        .asciz "х · "
.Ls_middot_sp:      .asciz " · "
.Ls_lbl_id:         .asciz "ID узла"
.Ls_lbl_fw:         .asciz "Сборка"
.Ls_fw_passport:    .asciz "OMCASM v1.18"
.Ls_pusto:          .asciz "Пусто"
.Ls_no_msgs:        .asciz "Нет сообщений"
.Ls_gps_search:     .asciz "Поиск..."
.Ls_gps_wait:       .asciz "Ожидание NMEA"
.Ls_gps_off:        .asciz "GPS выкл"
.Ls_gps_pwr_off:    .asciz "Питание откл."
.Ls_sats_3d:        .asciz " спутн. · 3D"
.Ls_fix_3d:         .asciz "Фикс 3D"
.Ls_adv_local:      .asciz "Локальный"
.Ls_adv_flood:      .asciz "На всю сеть"
.Ls_adv_0hop:       .asciz "0 хопов"
.Ls_adv_fsub:       .asciz "flood · сеть"
.Ls_act_gps:        .asciz "Выкл GPS"
.Ls_act_gps_on:     .asciz "Вкл GPS"
.Ls_act_send:       .asciz "Отправить"
.Ls_act_ble_win:    .asciz "Окно BLE"
.Ls_lbl_rx:         .asciz "RX"
.Ls_lbl_tx:         .asciz "TX"
.Ls_lbl_fwd:        .asciz "FWD"
.Ls_lbl_crc:        .asciz "CRC"
.Ls_lbl_air:        .asciz "Эфир"
.Ls_shum_sp:        .asciz "Шум "
.Ls_dash2:          .asciz "--"
.Ls_rssi_sp:        .asciz "RSSI "
.Ls_rssi_nosp:      .asciz "RSSI"
.Ls_dot_rxtx:       .asciz " · RX/TX"
.Ls_sp_rxtx:        .asciz " RX/TX"
.Ls_rx_sl_tx:       .asciz "RX / TX"
.Ls_lbl_powersave:  .asciz "Энергосб."
.Ls_son_sp:         .asciz "Сон "
.Ls_on_ru:          .asciz "вкл"
.Ls_off_ru:         .asciz "выкл"
.Ls_lbl_duty:       .asciz "Лимит эфира"
.Ls_lbl_up:         .asciz "Аптайм"
.Ls_lbl_src:        .asciz "Канал"
.Ls_ota_idle:       .asciz "Нет обновлений"
.Ls_ota_rcv:        .asciz "Приём..."
.Ls_ota_vfy:        .asciz "Проверка..."
.Ls_ota_rdy:        .asciz "Перезапуск..."
.Ls_ota_rdy_s:      .asciz "Перезапуск"
.Ls_ota_err:        .asciz "Ошибка OTA"
.Ls_ota_ask:        .asciz "Установить обновление ПО?"
.Ls_ota_accept_s:   .asciz "Удерж: Принять"
.Ls_ota_cancel_s:   .asciz "Нажм: Отмена"
.Ls_err_hash:       .asciz "Код #"
.Ls_sboy:           .asciz "Сбой"
.Ls_omcasm:         .asciz "OMCASM"
.Ls_sp_kib:         .asciz " КиБ"
.Ls_sl_sp:          .asciz " / "
.Lhex_chars:        .ascii "0123456789ABCDEF"

.Lglyph_flame_5x7:  .byte 0x30,0x78,0x7E,0x7D,0x30
.Lglyph_middot_5x7: .byte 0x00,0x18,0x18,0x00,0x00
.Lglyph_ble_5x7:    .byte 0x22,0x14,0x7F,0x2A,0x14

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
