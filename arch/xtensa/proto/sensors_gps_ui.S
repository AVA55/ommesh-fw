/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — CayenneLPP, I2C Sensor Decoders,
 * Coherent GPS NMEA Parser (#48) & Role-Split Russian OLED UI
 * Port of crates/meshcore/src/{lpp.rs, sensor/*},
 * firmware/fw-core/src/{sensors/*, ds3231.rs, gps.rs}, firmware/ui/src/*.
 * Windowed ABI, dc232b + ESP32-S3 compatible (ZERO muluh/mulsh/quou/remu!).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

/* INA219 / INA226 constants (#34, #42, #43, dev.17) */
.equ INA219_CFG_12BIT_CONT,     0x399F
.equ INA219_CFG_POWER_DOWN,     0x3998
.equ INA219_CFG_TRIGGERED,      0x399B
.equ INA226_DIE_ID_REV0,        0x2260
.equ INA226_DIE_ID_REV1,        0x2261
.equ INA226_CFG_POWER_DOWN,     0x4520
.equ INA226_CFG_TRIGGERED,      0x4523

/* DS3231 / calendar constants */
.equ EPOCH_2000,                946684800
.equ SECS_PER_DAY,              86400

/* GpsState layout (44 bytes):
 *   +0  u32 valid
 *   +4  i32 lat_udeg
 *   +8  i32 lon_udeg
 *   +12 i32 alt_mm
 *   +16 u32 satellites
 *   +20 u32 utc_epoch
 *   +24 u32 utc_valid
 *   +28 u32 rmc_updated_ms
 *   +32 u32 fix_updated_ms
 *   +36 u32 last_was_rmc (0=other/GGA, 1=valid RMC, 2=invalid RMC)
 *   +40 u32 _pad
 */
.equ GPS_OFF_VALID,             0
.equ GPS_OFF_LAT,               4
.equ GPS_OFF_LON,               8
.equ GPS_OFF_ALT,               12
.equ GPS_OFF_SATS,              16
.equ GPS_OFF_UTC,               20
.equ GPS_OFF_UTC_VALID,         24
.equ GPS_OFF_RMC_MS,            28
.equ GPS_OFF_FIX_MS,            32
.equ GPS_OFF_LAST_RMC,          36
.equ GPS_FRESH_MS,              5000

/* UiState layout (48 bytes):
 *   +0  u32 down_at_ms
 *   +4  u8  is_down
 *   +5  u8  long_sent
 *   +6  u8  clicks
 *   +7  u8  waking
 *   +8  u32 last_up_ms
 *   +12 u32 page_idx
 *   +16 u32 page_count
 *   +20 u32 screen_mode (0=auto, 1=manual, 2=off)
 *   +24 u32 lit_until_ms
 *   +28 u32 last_press_ms
 *   +32 u32 role (1=companion, 2=repeater)
 *   +36 u32 stat_val
 *   +40 u32 batt_mv
 *   +44 u32 last_action
 */
.equ UI_OFF_DOWN_AT,            0
.equ UI_OFF_IS_DOWN,            4
.equ UI_OFF_LONG_SENT,          5
.equ UI_OFF_CLICKS,             6
.equ UI_OFF_WAKING,             7
.equ UI_OFF_LAST_UP,            8
.equ UI_OFF_PAGE_IDX,           12
.equ UI_OFF_PAGE_CNT,           16
.equ UI_OFF_MODE,               20
.equ UI_OFF_LIT_UNTIL,          24
.equ UI_OFF_LAST_PRESS,         28
.equ UI_OFF_ROLE,               32
.equ UI_OFF_STAT,               36
.equ UI_OFF_BATT_MV,            40
.equ UI_OFF_ACTION,             44

.equ UI_EVT_NONE,               0
.equ UI_EVT_NEXT,               1
.equ UI_EVT_BACK,               2
.equ UI_EVT_ACT,                3
.equ UI_MULTI_CLICK_MS,         280
.equ UI_LONG_PRESS_MS,          1000
.equ UI_SCREEN_TIMEOUT_MS,      60000

    .section .rodata
    .align 4
.Lmonth_starts:
    .word 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365

    .text

/* ============================================================================
 * 1. CAYENNELPP WIRE ENCODERS (lpp.rs)
 *    Signature: u32 mc_lpp_add_*(u8 *buf, u32 pos, u32 cap, u8 ch, i32 val)
 *    Returns new pos (unchanged if insufficient cap).
 * ============================================================================ */

/* Helper: emit [ch, type, hi, lo] (4 bytes) */
    .align 4
    .type lpp_emit2, @function
lpp_emit2:
    /* a2=buf, a3=pos, a4=cap, a5=ch, a6=type, a7=val16 -> new pos */
    entry   sp, 16
    addi    a8, a3, 4
    bltu    a4, a8, .Lle2_full
    add     a9, a2, a3
    s8i     a5, a9, 0
    s8i     a6, a9, 1
    extui   a10, a7, 8, 8
    s8i     a10, a9, 2
    s8i     a7, a9, 3
    mov     a2, a8
    retw.n
.Lle2_full:
    mov     a2, a3
    retw.n
    .size lpp_emit2, .-lpp_emit2

    .align 4
    .global mc_lpp_add_temp
    .type mc_lpp_add_temp, @function
mc_lpp_add_temp:
    /* val = 0.1 C signed */
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5
    movi    a14, LPP_TEMPERATURE
    mov     a15, a6
    call8   lpp_emit2
    mov     a2, a10
    retw.n
    .size mc_lpp_add_temp, .-mc_lpp_add_temp

    .align 4
    .global mc_lpp_add_hum
    .type mc_lpp_add_hum, @function
mc_lpp_add_hum:
    /* val = 0.5 % unsigned (1 byte, magnitude if negative) */
    entry   sp, 16
    addi    a8, a3, 3
    bltu    a4, a8, .Llh_full
    bgez    a6, .Llh_pos
    neg     a6, a6
.Llh_pos:
    add     a9, a2, a3
    s8i     a5, a9, 0
    movi    a10, LPP_HUMIDITY
    s8i     a10, a9, 1
    s8i     a6, a9, 2
    mov     a2, a8
    retw.n
.Llh_full:
    mov     a2, a3
    retw.n
    .size mc_lpp_add_hum, .-mc_lpp_add_hum

    .align 4
    .global mc_lpp_add_baro
    .type mc_lpp_add_baro, @function
mc_lpp_add_baro:
    /* val = 0.1 hPa unsigned */
    entry   sp, 32
    bgez    a6, .Llb_pos
    neg     a6, a6
.Llb_pos:
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5
    movi    a14, LPP_BAROMETER
    mov     a15, a6
    call8   lpp_emit2
    mov     a2, a10
    retw.n
    .size mc_lpp_add_baro, .-mc_lpp_add_baro

    .align 4
    .global mc_lpp_add_volt
    .type mc_lpp_add_volt, @function
mc_lpp_add_volt:
    /* val = 0.01 V signed */
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5
    movi    a14, LPP_VOLTAGE
    mov     a15, a6
    call8   lpp_emit2
    mov     a2, a10
    retw.n
    .size mc_lpp_add_volt, .-mc_lpp_add_volt

    .align 4
    .global mc_lpp_add_curr
    .type mc_lpp_add_curr, @function
mc_lpp_add_curr:
    /* val = 0.001 A (1 mA) signed */
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5
    movi    a14, LPP_CURRENT
    mov     a15, a6
    call8   lpp_emit2
    mov     a2, a10
    retw.n
    .size mc_lpp_add_curr, .-mc_lpp_add_curr

    .align 4
    .global mc_lpp_add_power
    .type mc_lpp_add_power, @function
mc_lpp_add_power:
    /* val = 1 W unsigned (takes magnitude if negative) */
    entry   sp, 32
    bgez    a6, .Llp_pos
    neg     a6, a6
.Llp_pos:
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5
    movi    a14, LPP_POWER
    mov     a15, a6
    call8   lpp_emit2
    mov     a2, a10
    retw.n
    .size mc_lpp_add_power, .-mc_lpp_add_power

    .align 4
    .global mc_lpp_add_gps
    .type mc_lpp_add_gps, @function
mc_lpp_add_gps:
    /* a2=buf, a3=pos, a4=cap, a5=ch, a6=const i32 *lat_lon_alt3 (0.0001 deg, 0.0001 deg, 0.01 m)
     * Emits 11 bytes: [ch, 0x88, lat(3B BE), lon(3B BE), alt(3B BE)] */
    entry   sp, 16
    addi    a8, a3, 11
    bltu    a4, a8, .Llg_full
    add     a9, a2, a3
    s8i     a5, a9, 0
    movi    a10, LPP_GPS
    s8i     a10, a9, 1

    l32i    a10, a6, 0              /* lat_e4 */
    extui   a11, a10, 16, 8; s8i a11, a9, 2
    extui   a11, a10, 8, 8;  s8i a11, a9, 3
    s8i     a10, a9, 4

    l32i    a10, a6, 4              /* lon_e4 */
    extui   a11, a10, 16, 8; s8i a11, a9, 5
    extui   a11, a10, 8, 8;  s8i a11, a9, 6
    s8i     a10, a9, 7

    l32i    a10, a6, 8              /* alt_cm */
    extui   a11, a10, 16, 8; s8i a11, a9, 8
    extui   a11, a10, 8, 8;  s8i a11, a9, 9
    s8i     a10, a9, 10

    mov     a2, a8
    retw.n
.Llg_full:
    mov     a2, a3
    retw.n
    .size mc_lpp_add_gps, .-mc_lpp_add_gps


/* ============================================================================
 * 2. I2C SENSOR DECODERS (INA219, INA226, BME280, SHT3x/4x, DS3231, Descriptor)
 * ============================================================================ */

/* Helper: signed i32 divide by positive u32 (a2=num_s, a3=den_u) -> a2=quot_s */
    .align 4
    .type sdiv32_pos, @function
sdiv32_pos:
    entry   sp, 32
    beqz    a3, .Lsd_zero
    movi    a4, 0                   /* neg = 0 */
    bgez    a2, .Lsd_go
    neg     a2, a2
    movi    a4, 1
.Lsd_go:
    mov     a10, a2
    mov     a11, a3
    call8   xt_udiv32
    beqz    a4, .Lsd_ret
    neg     a10, a10
.Lsd_ret:
    mov     a2, a10
    retw.n
.Lsd_zero:
    movi    a2, 0
    retw.n
    .size sdiv32_pos, .-sdiv32_pos

/* ----------------------------------------------------------------------------
 * u16 mc_sensor_ina219_config(u32 mode) -> 0: 0x399F (12-bit cont), 1: 0x399B (trig), 2: 0x3998 (pd)
 * void mc_sensor_decode_ina219(u16 bus_reg, i16 cur_reg, i16 pwr_reg, i32 *out3)
 *   a2=bus_reg, a3=cur_reg, a4=pwr_reg, a5=out3 ([bus_mv, cur_ma, pwr_mw])
 *   Matches ina219.rs (0x399F 12-bit, read current first #dev.17).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_sensor_ina219_config
    .type mc_sensor_ina219_config, @function
mc_sensor_ina219_config:
    entry   sp, 16
    beqz    a2, .Li19c_cont
    movi    a8, 1
    beq     a2, a8, .Li19c_trig
    movi    a2, INA219_CFG_POWER_DOWN
    retw.n
.Li19c_cont:
    movi    a2, INA219_CFG_12BIT_CONT   /* 0x399F */
    retw.n
.Li19c_trig:
    movi    a2, INA219_CFG_TRIGGERED    /* 0x399B */
    retw.n
    .size mc_sensor_ina219_config, .-mc_sensor_ina219_config

    .align 4
    .global mc_sensor_decode_ina219
    .type mc_sensor_decode_ina219, @function
mc_sensor_decode_ina219:
    entry   sp, 32
    /* bus_mv = ((bus_reg & 0xFFFF) >> 3) * 4 */
    extui   a8, a2, 3, 13
    slli    a8, a8, 2
    s32i    a8, a5, 0

    /* cur_ma = sign_ext16(cur_reg) / 10 */
    slli    a10, a3, 16
    srai    a10, a10, 16
    movi    a11, 10
    call8   sdiv32_pos
    s32i    a10, a5, 4

    /* pwr_mw = abs(sign_ext16(pwr_reg)) * 2 */
    slli    a8, a4, 16
    srai    a8, a8, 16
    bgez    a8, .Li19_ppos
    neg     a8, a8
.Li19_ppos:
    slli    a8, a8, 1
    s32i    a8, a5, 8
    movi    a2, 1
    retw.n
    .size mc_sensor_decode_ina219, .-mc_sensor_decode_ina219


/* ----------------------------------------------------------------------------
 * u16 mc_sensor_ina226_config(u32 triggered) -> 0x4523 (triggered #34) or 0x4520 (pd)
 * u32 mc_sensor_decode_ina226(u16 die_id, u16 bus_reg, i16 cur_reg,
 *                             u16 pwr_reg, i32 *out3) -> 1=ok, 0=bad_die_id
 *   FIX #43: Accepts BOTH DIE_ID 0x2260 and DIE_ID_REV1 0x2261!
 *   FIX #42: Treats pwr_reg as UNSIGNED u16 (>= 20W works up to 40W without sign wrap!)
 *   out3 = [bus_mv, cur_ma, pwr_mw]
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_sensor_ina226_config
    .type mc_sensor_ina226_config, @function
mc_sensor_ina226_config:
    entry   sp, 16
    beqz    a2, .Li26c_pd
    movi    a2, INA226_CFG_TRIGGERED    /* 0x4523 (#34) */
    retw.n
.Li26c_pd:
    movi    a2, INA226_CFG_POWER_DOWN   /* 0x4520 */
    retw.n
    .size mc_sensor_ina226_config, .-mc_sensor_ina226_config

    .align 4
    .global mc_sensor_decode_ina226
    .type mc_sensor_decode_ina226, @function
mc_sensor_decode_ina226:
    entry   sp, 32
    extui   a2, a2, 0, 16
    movi    a8, INA226_DIE_ID_REV0      /* 0x2260 */
    beq     a2, a8, .Li26_id_ok
    movi    a8, INA226_DIE_ID_REV1      /* 0x2261 (#43) */
    bne     a2, a8, .Li26_bad_id

.Li26_id_ok:
    /* bus_mv = (u16(bus_reg) * 125) / 100  (1.25 mV/LSB) */
    extui   a8, a3, 0, 16
    movi    a9, 125
    mull    a10, a8, a9
    movi    a11, 100
    call8   xt_udiv32
    s32i    a10, a6, 0

    /* cur_ma = (sign_ext16(cur_reg) * 800) / 32768  (0.8A full scale / 2^15) */
    slli    a8, a4, 16
    srai    a8, a8, 16
    movi    a9, 800
    mull    a10, a8, a9
    movi    a11, 32768
    call8   sdiv32_pos
    s32i    a10, a6, 4

    /* FIX #42: UNSIGNED u16 pwr_reg! power_mw = (u32(pwr_reg) * 625) >> 10
     *   POWER_LSB = 25 * (0.8 / 32768) W = 20000 / 32768 mW = 625 / 1024 mW */
    extui   a8, a5, 0, 16           /* strictly ZERO-extended u16! */
    movi    a9, 625
    mull    a8, a8, a9
    srli    a8, a8, 10
    s32i    a8, a6, 8

    movi    a2, 1
    retw.n
.Li26_bad_id:
    movi    a2, 0
    retw.n
    .size mc_sensor_decode_ina226, .-mc_sensor_decode_ina226


/* ----------------------------------------------------------------------------
 * u32 mc_sensor_decode_bme280(const u8 *tp26, const u8 *hum7,
 *                             const u8 *data8, i32 *out3)
 *   a2=tp26 (0x88..0xA1), a3=hum7 (0xE1..0xE7), a4=data8 (0xF7..0xFE),
 *   a5=out3 ([temp_x100 (0.01 C), press_pa (Pa), hum_x100 (0.01 %RH)])
 *   Exact Bosch BME280 §8.2 / §4.2.3 32-bit integer formulas (zero muluh!).
 *   Stack frame (80B): locals [0..39], save [48..79].
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_sensor_decode_bme280
    .type mc_sensor_decode_bme280, @function
mc_sensor_decode_bme280:
    entry   sp, 80

    /* Unpack raw 20-bit press, 20-bit temp, 16-bit hum from data8 (MSB first) */
    l8ui    a8, a4, 0; slli a8, a8, 12
    l8ui    a9, a4, 1; slli a9, a9, 4; or a8, a8, a9
    l8ui    a9, a4, 2; srli a9, a9, 4; or a8, a8, a9
    s32i    a8, sp, 0               /* adc_p */

    l8ui    a8, a4, 3; slli a8, a8, 12
    l8ui    a9, a4, 4; slli a9, a9, 4; or a8, a8, a9
    l8ui    a9, a4, 5; srli a9, a9, 4; or a8, a8, a9
    s32i    a8, sp, 4               /* adc_t */

    l8ui    a8, a4, 6; slli a8, a8, 8
    l8ui    a9, a4, 7; or a8, a8, a9
    s32i    a8, sp, 8               /* adc_h */

    /* --- 1. Temperature & t_fine --- */
    /* t1 (u16 LE at tp[0..1]), t2 (i16 at tp[2..3]), t3 (i16 at tp[4..5]) */
    l8ui    a8, a2, 0; l8ui a9, a2, 1; slli a9, a9, 8; or a6, a8, a9       /* t1 */
    l8ui    a8, a2, 2; l8ui a9, a2, 3; slli a9, a9, 8; or a7, a8, a9
    slli    a7, a7, 16; srai a7, a7, 16                                     /* t2 */
    l8ui    a8, a2, 4; l8ui a9, a2, 5; slli a9, a9, 8; or a10, a8, a9
    slli    a10, a10, 16; srai a10, a10, 16                                 /* t3 */

    l32i    a11, sp, 4              /* adc_t */
    /* var1 = (((adc_t >> 3) - (t1 << 1)) * t2) >> 11 */
    srai    a12, a11, 3
    slli    a13, a6, 1
    sub     a12, a12, a13
    mull    a12, a12, a7
    srai    a12, a12, 11            /* var1 */

    /* d = (adc_t >> 4) - t1; var2 = (((d * d) >> 12) * t3) >> 14 */
    srai    a13, a11, 4
    sub     a13, a13, a6
    mull    a13, a13, a13
    srai    a13, a13, 12
    mull    a13, a13, a10
    srai    a13, a13, 14            /* var2 */

    add     a6, a12, a13            /* a6 = t_fine! */
    s32i    a6, sp, 12              /* save t_fine */

    /* temp_x100 = (t_fine * 5 + 128) >> 8 */
    movi    a8, 5
    mull    a8, a6, a8
    addi    a8, a8, 128
    srai    a8, a8, 8
    s32i    a8, a5, 0               /* out3[0] = temp_x100 */

    /* --- 2. Pressure (Bosch 32-bit integer formula -> Pa) --- */
    /* var1 = (t_fine >> 1) - 64000 */
    srai    a7, a6, 1
    movi    a8, 64000
    sub     a7, a7, a8              /* a7 = var1 */

    /* var2 = (((var1 >> 2) * (var1 >> 2)) >> 11) * p6 */
    srai    a8, a7, 2
    mull    a8, a8, a8
    srai    a8, a8, 11
    l8ui    a9, a2, 16; l8ui a10, a2, 17; slli a10, a10, 8; or a9, a9, a10
    slli    a9, a9, 16; srai a9, a9, 16                                     /* p6 */
    mull    a11, a8, a9             /* var2 */

    /* var2 += (var1 * p5) << 1 */
    l8ui    a9, a2, 14; l8ui a10, a2, 15; slli a10, a10, 8; or a9, a9, a10
    slli    a9, a9, 16; srai a9, a9, 16                                     /* p5 */
    mull    a9, a7, a9
    slli    a9, a9, 1
    add     a11, a11, a9

    /* var2 = (var2 >> 2) + (p4 << 16) */
    srai    a11, a11, 2
    l8ui    a9, a2, 12; l8ui a10, a2, 13; slli a10, a10, 8; or a9, a9, a10
    slli    a9, a9, 16              /* p4 << 16 (sign-preserving!) */
    add     a11, a11, a9            /* a11 = var2 */
    s32i    a11, sp, 16             /* save var2 */

    /* var1 = (((p3 * (((var1>>2)*(var1>>2))>>13)) >> 3) + ((p2 * var1) >> 1)) >> 18 */
    srai    a8, a7, 2
    mull    a8, a8, a8
    srai    a8, a8, 13
    l8ui    a9, a2, 10; l8ui a10, a2, 11; slli a10, a10, 8; or a9, a9, a10
    slli    a9, a9, 16; srai a9, a9, 16                                     /* p3 */
    mull    a8, a8, a9
    srai    a8, a8, 3
    l8ui    a9, a2, 8; l8ui a10, a2, 9; slli a10, a10, 8; or a9, a9, a10
    slli    a9, a9, 16; srai a9, a9, 16                                     /* p2 */
    mull    a9, a9, a7
    srai    a9, a9, 1
    add     a7, a8, a9
    srai    a7, a7, 18

    /* var1 = ((32768 + var1) * p1) >> 15 */
    movi    a8, 32768
    add     a7, a7, a8
    l8ui    a9, a2, 6; l8ui a10, a2, 7; slli a10, a10, 8; or a9, a9, a10    /* p1 (u16) */
    mull    a7, a7, a9
    srai    a7, a7, 15              /* a7 = var1 (divisor) */
    beqz    a7, .Lbme_pzero

    /* p = ((1048576 - adc_p) - (var2 >> 12)) * 3125 */
    movi    a8, 1048576
    l32i    a9, sp, 0               /* adc_p */
    sub     a8, a8, a9
    l32i    a9, sp, 16              /* var2 */
    srai    a9, a9, 12
    sub     a8, a8, a9
    movi    a9, 3125
    mull    a8, a8, a9              /* p (u32) */

    /* If p < 0x80000000: p = (p << 1) / var1; else p = (p / var1) << 1 */
    bltz    a8, .Lbme_phi
    slli    a10, a8, 1
    mov     a11, a7
    call8   xt_udiv32
    mov     a8, a10
    j       .Lbme_pfin
.Lbme_phi:
    mov     a10, a8
    mov     a11, a7
    call8   xt_udiv32
    slli    a8, a10, 1

.Lbme_pfin:
    /* var1 = (p9 * (((p>>3)*(p>>3))>>13)) >> 12 */
    srli    a9, a8, 3
    mull    a9, a9, a9
    srli    a9, a9, 13
    l8ui    a10, a2, 22; l8ui a11, a2, 23; slli a11, a11, 8; or a10, a10, a11
    slli    a10, a10, 16; srai a10, a10, 16                                 /* p9 */
    mull    a9, a9, a10
    srai    a9, a9, 12              /* var1 */

    /* var2 = ((p >> 2) * p8) >> 13 */
    srli    a10, a8, 2
    l8ui    a11, a2, 20; l8ui a12, a2, 21; slli a12, a12, 8; or a11, a11, a12
    slli    a11, a11, 16; srai a11, a11, 16                                 /* p8 */
    mull    a10, a10, a11
    srai    a10, a10, 13            /* var2 */

    /* p = p + ((var1 + var2 + p7) >> 4) */
    l8ui    a11, a2, 18; l8ui a12, a2, 19; slli a12, a12, 8; or a11, a11, a12
    slli    a11, a11, 16; srai a11, a11, 16                                 /* p7 */
    add     a9, a9, a10
    add     a9, a9, a11
    srai    a9, a9, 4
    add     a8, a8, a9
    j       .Lbme_pstore
.Lbme_pzero:
    movi    a8, 0
.Lbme_pstore:
    s32i    a8, a5, 4               /* out3[1] = press_pa */

    /* --- 3. Humidity (exact Bosch 32-bit Q22.10 -> 0.01 %RH) --- */
    /* h1 = tp[25] (u8), h2 = i16(hum[0..1]), h3 = hum[2] (u8),
     * h4 = (i8(hum[3]) << 4) | (hum[4] & 0x0F),
     * h5 = (i8(hum[5]) << 4) | (hum[4] >> 4),
     * h6 = i8(hum[6]) */
    l32i    a6, sp, 12              /* t_fine */
    movi    a8, 76800
    sub     a6, a6, a8              /* v = t_fine - 76800 */

    /* h4 and h5 */
    l8ui    a8, a3, 3; slli a8, a8, 24; srai a8, a8, 20     /* i8(hum[3]) << 4 */
    l8ui    a9, a3, 4; extui a10, a9, 0, 4; or a8, a8, a10  /* h4 */
    l8ui    a10, a3, 5; slli a10, a10, 24; srai a10, a10, 20
    srli    a9, a9, 4; or a9, a10, a9                       /* h5 */

    /* term_a = (((adc_h << 14) - (h4 << 20) - (h5 * v)) + 16384) >> 15 */
    l32i    a10, sp, 8              /* adc_h */
    slli    a10, a10, 14
    slli    a8, a8, 20
    sub     a10, a10, a8
    mull    a9, a9, a6
    sub     a10, a10, a9
    movi    a8, 16384
    add     a10, a10, a8
    srai    a7, a10, 15             /* a7 = term_a */

    /* inner = ((((v * h6) >> 10) * (((v * h3) >> 11) + 32768)) >> 10) + 2097152 */
    l8ui    a8, a3, 6; slli a8, a8, 24; srai a8, a8, 24     /* h6 (i8) */
    mull    a8, a6, a8
    srai    a8, a8, 10
    l8ui    a9, a3, 2                                       /* h3 (u8) */
    mull    a9, a6, a9
    srai    a9, a9, 11
    movi    a10, 32768
    add     a9, a9, a10
    mull    a8, a8, a9
    srai    a8, a8, 10
    movi    a10, 2097152
    add     a8, a8, a10             /* inner */

    /* term_b = (inner * h2 + 8192) >> 14 */
    l8ui    a9, a3, 0; l8ui a10, a3, 1; slli a10, a10, 8; or a9, a9, a10
    slli    a9, a9, 16; srai a9, a9, 16                     /* h2 (i16) */
    mull    a8, a8, a9
    movi    a10, 8192
    add     a8, a8, a10
    srai    a8, a8, 14              /* term_b */

    mull    a6, a7, a8              /* v = term_a * term_b */
    /* v -= ((((v >> 15) * (v >> 15)) >> 7) * h1) >> 4 */
    srai    a8, a6, 15
    mull    a8, a8, a8
    srai    a8, a8, 7
    l8ui    a9, a2, 25              /* h1 (u8) */
    mull    a8, a8, a9
    srai    a8, a8, 4
    sub     a6, a6, a8

    /* Clamp v to [0, 419430400] */
    bgez    a6, .Lbme_hpos
    movi    a6, 0
.Lbme_hpos:
    movi    a8, 419430400
    bge     a8, a6, .Lbme_hclamped
    mov     a6, a8
.Lbme_hclamped:
    /* Q22.10 = v >> 12 (0..102400); hum_x100 = (q10 * 100) >> 10 */
    srli    a6, a6, 12
    movi    a8, 100
    mull    a6, a6, a8
    srli    a6, a6, 10
    s32i    a6, a5, 8               /* out3[2] = hum_x100 */

    movi    a2, 1
    retw.n
    .size mc_sensor_decode_bme280, .-mc_sensor_decode_bme280


/* ----------------------------------------------------------------------------
 * Internal: Sensirion CRC-8 (poly 0x31, init 0xFF) over 2 bytes (a2=b0, a3=b1)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sensirion_crc8_2, @function
sensirion_crc8_2:
    entry   sp, 16
    movi    a4, 0xFF
    movi    a5, 0x31
    xor     a4, a4, a2
    movi    a6, 8
.Lsc_b0:
    extui   a8, a4, 7, 1
    slli    a4, a4, 1
    beqz    a8, .Lsc_b0n
    xor     a4, a4, a5
.Lsc_b0n:
    addi    a6, a6, -1
    bnez    a6, .Lsc_b0
    extui   a4, a4, 0, 8

    xor     a4, a4, a3
    movi    a6, 8
.Lsc_b1:
    extui   a8, a4, 7, 1
    slli    a4, a4, 1
    beqz    a8, .Lsc_b1n
    xor     a4, a4, a5
.Lsc_b1n:
    addi    a6, a6, -1
    bnez    a6, .Lsc_b1
    extui   a2, a4, 0, 8
    retw.n
    .size sensirion_crc8_2, .-sensirion_crc8_2


/* ----------------------------------------------------------------------------
 * u32 mc_sensor_decode_sht3x_4x(const u8 *data6, u32 is_sht4x, i32 *out2)
 *   a2=data6 ([t_hi, t_lo, crc_t, h_hi, h_lo, crc_h]), a3=is_sht4x (0=SHT3x, 1=SHT4x),
 *   a4=out2 ([temp_x100, hum_x100]). Returns 1=ok, 0=CRC fail.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_sensor_decode_sht3x_4x
    .type mc_sensor_decode_sht3x_4x, @function
mc_sensor_decode_sht3x_4x:
    entry   sp, 32

    l8ui    a10, a2, 0
    l8ui    a11, a2, 1
    call8   sensirion_crc8_2
    l8ui    a8, a2, 2
    bne     a10, a8, .Lsht_fail

    l8ui    a10, a2, 3
    l8ui    a11, a2, 4
    call8   sensirion_crc8_2
    l8ui    a8, a2, 5
    bne     a10, a8, .Lsht_fail

    /* raw_t -> temp_x100 = -4500 + (17500 * raw_t) / 65535 */
    l8ui    a8, a2, 0; slli a8, a8, 8
    l8ui    a9, a2, 1; or a8, a8, a9
    movi    a9, 17500
    mull    a10, a8, a9
    movi    a11, 65535
    call8   xt_udiv32
    movi    a8, -4500
    add     a10, a10, a8
    s32i    a10, a4, 0

    /* raw_h */
    l8ui    a8, a2, 3; slli a8, a8, 8
    l8ui    a9, a2, 4; or a8, a8, a9
    bnez    a3, .Lsht4_h

    /* SHT3x: hum_x100 = (10000 * raw_h) / 65535 */
    movi    a9, 10000
    mull    a10, a8, a9
    movi    a11, 65535
    call8   xt_udiv32
    s32i    a10, a4, 4
    movi    a2, 1
    retw.n

.Lsht4_h:
    /* SHT4x: hum_x100 = clamp(-600 + (12500 * raw_h) / 65535, 0, 10000) */
    movi    a9, 12500
    mull    a10, a8, a9
    movi    a11, 65535
    call8   xt_udiv32
    movi    a8, -600
    add     a10, a10, a8
    bgez    a10, .Lsht4_lo
    movi    a10, 0
.Lsht4_lo:
    movi    a8, 10000
    bge     a8, a10, .Lsht4_ok
    mov     a10, a8
.Lsht4_ok:
    s32i    a10, a4, 4
    movi    a2, 1
    retw.n

.Lsht_fail:
    movi    a2, 0
    retw.n
    .size mc_sensor_decode_sht3x_4x, .-mc_sensor_decode_sht3x_4x


/* ----------------------------------------------------------------------------
 * Internal: (u32 val, u32 ok) bcd_decode(u8 raw, u32 min_v, u32 max_v)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type bcd_decode, @function
bcd_decode:
    entry   sp, 16
    extui   a8, a2, 4, 4            /* tens */
    extui   a9, a2, 0, 4            /* units */
    movi    a10, 10
    bgeu    a8, a10, .Lbcd_bad
    bgeu    a9, a10, .Lbcd_bad
    mull    a8, a8, a10
    add     a8, a8, a9
    bltu    a8, a3, .Lbcd_bad
    bltu    a4, a8, .Lbcd_bad
    mov     a2, a8
    movi    a3, 1
    retw.n
.Lbcd_bad:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size bcd_decode, .-bcd_decode


/* Internal: compute Unix epoch for 2000..2099 (a2=yr_0_99, a3=mon_1_12, a4=day,
 *           a5=hr, a6=min, a7=sec) -> (a2=epoch, a3=1 if valid date else 0) */
    .align 4
    .type ymdhms_to_epoch2000, @function
ymdhms_to_epoch2000:
    entry   sp, 16
    movi    a8, 100
    bgeu    a2, a8, .Lye_bad
    beqz    a3, .Lye_bad
    movi    a8, 12
    bltu    a8, a3, .Lye_bad
    beqz    a4, .Lye_bad

    /* leap = (year & 3) == 0 (true for 2000..2099!) */
    extui   a8, a2, 0, 2
    movi    a9, 0
    bnez    a8, .Lye_noleap
    movi    a9, 1                   /* a9 = leap */
.Lye_noleap:
    movi    a10, .Lmonth_starts
    addi    a11, a3, -1
    addx4   a11, a11, a10
    l32i    a12, a11, 0             /* month_start */
    l32i    a13, a11, 4             /* next month_start */
    sub     a13, a13, a12           /* month_length */
    movi    a14, 2
    bne     a3, a14, .Lye_chk_day
    add     a13, a13, a9            /* Feb +1 on leap year */
.Lye_chk_day:
    bltu    a13, a4, .Lye_bad       /* day > month_length (e.g. Apr 31, Feb 29 non-leap) */

    /* days = year*365 + (year+3)/4 + month_start + (leap && month>2) + day - 1 */
    movi    a10, 365
    mull    a10, a2, a10
    addi    a11, a2, 3
    srli    a11, a11, 2
    add     a10, a10, a11
    add     a10, a10, a12
    movi    a14, 2
    bgeu    a14, a3, .Lye_no_lday
    add     a10, a10, a9
.Lye_no_lday:
    add     a10, a10, a4
    addi    a10, a10, -1

    /* epoch = EPOCH_2000 + days*86400 + hr*3600 + min*60 + sec */
    movi    a11, SECS_PER_DAY
    mull    a10, a10, a11
    movi    a11, EPOCH_2000
    add     a10, a10, a11
    movi    a11, 3600
    mull    a11, a5, a11
    add     a10, a10, a11
    movi    a11, 60
    mull    a11, a6, a11
    add     a10, a10, a11
    add     a2, a10, a7
    movi    a3, 1
    retw.n
.Lye_bad:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size ymdhms_to_epoch2000, .-ymdhms_to_epoch2000


/* ----------------------------------------------------------------------------
 * u32 mc_sensor_decode_ds3231(const u8 *cal7, u8 ctrl, u8 status, u32 *out_epoch)
 *   a2=cal7 ([sec, min, hr, wday, day, mon, yr]), a3=ctrl, a4=status, a5=out_epoch
 *   FIX #37: Validates EOSC/OSF/reserved bits, all-zero reset signature,
 *   12h/24h BCD hours, leap-year calendar -> UTC epoch (2000..2099).
 *   Returns 1=valid, 0=invalid.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_sensor_decode_ds3231
    .type mc_sensor_decode_ds3231, @function
mc_sensor_decode_ds3231:
    entry   sp, 48

    /* Reject stopped oscillator (ctrl & 0x80), OSF (status & 0x80), reserved (status & 0x70) */
    bbsi    a3, 7, .Lds_fail
    movi    a8, 0xF0
    and     a8, a4, a8
    bnez    a8, .Lds_fail

    /* Layout checks & all-zero check */
    l8ui    a8, a2, 0               /* sec */
    l8ui    a9, a2, 1               /* min */
    l8ui    a10, a2, 2              /* hr */
    or      a11, a8, a9
    or      a11, a11, a10
    bbsi    a11, 7, .Lds_fail
    l8ui    a12, a2, 3              /* weekday */
    movi    a13, 0xF8
    and     a13, a12, a13
    bnez    a13, .Lds_fail
    beqz    a12, .Lds_fail          /* weekday must be 1..7 */
    l8ui    a13, a2, 4              /* day */
    movi    a14, 0xC0
    and     a14, a13, a14
    bnez    a14, .Lds_fail
    l8ui    a14, a2, 5              /* month (bit 7 century must be 0, bits 6..5 must be 0) */
    movi    a15, 0xE0
    and     a15, a14, a15
    bnez    a15, .Lds_fail

    /* Decode sec, min, day, month, year */
    mov     a10, a8;  movi a11, 0; movi a12, 59; call8 bcd_decode
    beqz    a11, .Lds_fail
    s32i    a10, sp, 0              /* sec */

    l8ui    a10, a2, 1; movi a11, 0; movi a12, 59; call8 bcd_decode
    beqz    a11, .Lds_fail
    s32i    a10, sp, 4              /* min */

    /* Hour: 24h (bit 6 == 0) or 12h (bit 6 == 1, bit 5 = PM) */
    l8ui    a6, a2, 2
    bbsi    a6, 6, .Lds_hr12
    mov     a10, a6; movi a11, 0; movi a12, 23; call8 bcd_decode
    beqz    a11, .Lds_fail
    s32i    a10, sp, 8
    j       .Lds_dmy
.Lds_hr12:
    extui   a10, a6, 0, 5
    movi    a11, 1; movi a12, 12; call8 bcd_decode
    beqz    a11, .Lds_fail
    movi    a8, 12
    bne     a10, a8, .Lds_hr12_pm
    movi    a10, 0
.Lds_hr12_pm:
    bbci    a6, 5, .Lds_hr12_st
    addi    a10, a10, 12
.Lds_hr12_st:
    s32i    a10, sp, 8

.Lds_dmy:
    l8ui    a10, a2, 4; movi a11, 1; movi a12, 31; call8 bcd_decode
    beqz    a11, .Lds_fail
    s32i    a10, sp, 12             /* day */

    l8ui    a10, a2, 5; movi a11, 1; movi a12, 12; call8 bcd_decode
    beqz    a11, .Lds_fail
    s32i    a10, sp, 16             /* month */

    l8ui    a10, a2, 6; movi a11, 0; movi a12, 99; call8 bcd_decode
    beqz    a11, .Lds_fail

    /* Call ymdhms_to_epoch2000(yr, mon, day, hr, min, sec) */
    /* a10 = yr already */
    l32i    a11, sp, 16             /* mon */
    l32i    a12, sp, 12             /* day */
    l32i    a13, sp, 8              /* hr */
    l32i    a14, sp, 4              /* min */
    l32i    a15, sp, 0              /* sec */
    call8   ymdhms_to_epoch2000
    beqz    a11, .Lds_fail

    beqz    a5, .Lds_ok
    s32i    a10, a5, 0
.Lds_ok:
    movi    a2, 1
    retw.n
.Lds_fail:
    movi    a2, 0
    retw.n
    .size mc_sensor_decode_ds3231, .-mc_sensor_decode_ds3231


/* ----------------------------------------------------------------------------
 * i32 mc_sensor_eval_descriptor(const u8 *raw, u32 len_flags,
 *                               i32 scale_num, i32 scale_den, i32 offset_milli)
 *   a2=raw, a3=len_flags (bits0..3=len 1..4, bit4=BE, bit5=signed),
 *   a4=scale_num, a5=scale_den, a6=offset_milli
 *   Evaluates linear descriptor ax+b -> (raw_val * scale_num) / scale_den + offset_milli.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_sensor_eval_descriptor
    .type mc_sensor_eval_descriptor, @function
mc_sensor_eval_descriptor:
    entry   sp, 32

    extui   a7, a3, 0, 4            /* len (1..4) */
    beqz    a7, .Ldes_zero
    movi    a8, 4
    bltu    a8, a7, .Ldes_zero

    movi    a8, 0                   /* accum u32 */
    bbci    a3, 4, .Ldes_le

    /* Big-endian read */
    movi    a9, 0
.Ldes_be_l:
    add     a10, a2, a9
    l8ui    a10, a10, 0
    slli    a8, a8, 8
    or      a8, a8, a10
    addi    a9, a9, 1
    bltu    a9, a7, .Ldes_be_l
    j       .Ldes_sign

.Ldes_le:
    /* Little-endian read */
    mov     a9, a7
.Ldes_le_l:
    addi    a9, a9, -1
    add     a10, a2, a9
    l8ui    a10, a10, 0
    slli    a8, a8, 8
    or      a8, a8, a10
    bnez    a9, .Ldes_le_l

.Ldes_sign:
    bbci    a3, 5, .Ldes_mul
    /* Sign-extend from (len * 8) bits */
    movi    a9, 4
    beq     a7, a9, .Ldes_mul
    slli    a9, a7, 3               /* bits = len * 8 */
    movi    a10, 32
    sub     a10, a10, a9            /* sh = 32 - bits */
    ssl     a10
    sll     a8, a8
    ssr     a10
    sra     a8, a8

.Ldes_mul:
    beqz    a5, .Ldes_zero
    /* Sign handling for (raw * scale_num) / scale_den */
    mull    a10, a8, a4
    mov     a11, a5
    bgez    a11, .Ldes_div
    neg     a10, a10
    neg     a11, a11
.Ldes_div:
    call8   sdiv32_pos
    add     a2, a10, a6
    retw.n
.Ldes_zero:
    mov     a2, a6
    retw.n
    .size mc_sensor_eval_descriptor, .-mc_sensor_eval_descriptor


/* ============================================================================
 * 3. COHERENT GPS NMEA PARSER (gps.rs — FIX #48!)
 * ============================================================================ */

/* Helper: hex nibble (a2=char) -> (a2=0..15, a3=1 ok / 0 bad) */
    .align 4
    .type nmea_hex_nib, @function
nmea_hex_nib:
    entry   sp, 16
    movi    a8, '0'
    bltu    a2, a8, .Lnhn_bad
    movi    a8, '9'
    bgeu    a8, a2, .Lnhn_dig
    movi    a8, 'A'
    bltu    a2, a8, .Lnhn_bad
    movi    a8, 'F'
    bgeu    a8, a2, .Lnhn_up
    movi    a8, 'a'
    bltu    a2, a8, .Lnhn_bad
    movi    a8, 'f'
    bltu    a8, a2, .Lnhn_bad
    addi    a2, a2, -('a' - 10)
    movi    a3, 1
    retw.n
.Lnhn_dig:
    addi    a2, a2, -'0'
    movi    a3, 1
    retw.n
.Lnhn_up:
    addi    a2, a2, -('A' - 10)
    movi    a3, 1
    retw.n
.Lnhn_bad:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size nmea_hex_nib, .-nmea_hex_nib

/* Helper: parse decimal with `scale` digits after '.' (a2=ptr, a3=len, a4=scale)
 *   Returns (a2=val_i32, a3=1 ok / 0 bad). */
    .align 4
    .type nmea_parse_num, @function
nmea_parse_num:
    entry   sp, 16
    beqz    a3, .Lnpn_bad
    movi    a5, 0                   /* neg */
    movi    a6, 0                   /* val */
    movi    a7, 0                   /* int_digits */
    l8ui    a8, a2, 0
    movi    a9, '-'
    bne     a8, a9, .Lnpn_int
    movi    a5, 1
    addi    a2, a2, 1
    addi    a3, a3, -1
    beqz    a3, .Lnpn_bad

.Lnpn_int:
    beqz    a3, .Lnpn_scale_pad
    l8ui    a8, a2, 0
    movi    a9, '.'
    beq     a8, a9, .Lnpn_dot
    movi    a9, '0'
    bltu    a8, a9, .Lnpn_bad
    movi    a9, '9'
    bltu    a9, a8, .Lnpn_bad
    addi    a8, a8, -'0'
    movi    a9, 10
    mull    a6, a6, a9
    add     a6, a6, a8
    addi    a7, a7, 1
    addi    a2, a2, 1
    addi    a3, a3, -1
    j       .Lnpn_int

.Lnpn_dot:
    addi    a2, a2, 1
    addi    a3, a3, -1
.Lnpn_frac:
    beqz    a3, .Lnpn_scale_pad
    l8ui    a8, a2, 0
    movi    a9, '0'
    bltu    a8, a9, .Lnpn_bad
    movi    a9, '9'
    bltu    a9, a8, .Lnpn_bad
    beqz    a4, .Lnpn_fskip
    addi    a8, a8, -'0'
    movi    a9, 10
    mull    a6, a6, a9
    add     a6, a6, a8
    addi    a4, a4, -1
.Lnpn_fskip:
    addi    a2, a2, 1
    addi    a3, a3, -1
    j       .Lnpn_frac

.Lnpn_scale_pad:
    beqz    a7, .Lnpn_bad
    movi    a9, 10
.Lnpn_padl:
    beqz    a4, .Lnpn_fin
    mull    a6, a6, a9
    addi    a4, a4, -1
    j       .Lnpn_padl

.Lnpn_fin:
    beqz    a5, .Lnpn_ok
    neg     a6, a6
.Lnpn_ok:
    mov     a2, a6
    movi    a3, 1
    retw.n
.Lnpn_bad:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size nmea_parse_num, .-nmea_parse_num

/* Helper: parse NMEA coordinate ddmm.mmmm / dddmm.mmmm -> micro-degrees!
 *   a2 = ptr, a3 = len -> (a2 = udeg_i32, a3 = 1 ok / 0 bad).
 *   Splits at (dot_pos - 2) into degrees integer and minutes*10^6, avoids 64-bit div! */
    .align 4
    .type nmea_parse_deg, @function
nmea_parse_deg:
    entry   sp, 32
    /* Find '.' position */
    movi    a4, 0
.Lnpd_dot:
    bgeu    a4, a3, .Lnpd_bad
    add     a8, a2, a4
    l8ui    a9, a8, 0
    movi    a10, '.'
    beq     a9, a10, .Lnpd_found
    addi    a4, a4, 1
    j       .Lnpd_dot
.Lnpd_found:
    /* Need at least 3 chars before '.' (e.g. "dmm.") */
    movi    a8, 3
    bltu    a4, a8, .Lnpd_bad
    addi    a5, a4, -2              /* deg_len = dot_pos - 2 (1..3) */

    /* Parse degrees integer: a2[0..deg_len] */
    mov     a10, a2
    mov     a11, a5
    movi    a12, 0
    call8   nmea_parse_num
    beqz    a11, .Lnpd_bad
    movi    a8, 180
    bltu    a8, a10, .Lnpd_bad
    mov     a6, a10                 /* a6 = deg */

    /* Parse minutes * 10^6: a2[deg_len..len] with scale=6 */
    add     a10, a2, a5
    sub     a11, a3, a5
    movi    a12, 6
    call8   nmea_parse_num          /* a10 = min_u6 (< 60_000_000) */
    beqz    a11, .Lnpd_bad
    movi    a8, 60000000
    bgeu    a10, a8, .Lnpd_bad

    /* udeg = deg * 1_000_000 + min_u6 / 60 */
    movi    a11, 60
    call8   xt_udiv32               /* a10 = min_u6 / 60 */
    movi    a8, 1000000
    mull    a6, a6, a8
    add     a2, a6, a10
    movi    a3, 1
    retw.n
.Lnpd_bad:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size nmea_parse_deg, .-nmea_parse_deg

/* Helper: parse 2 ASCII digits at ptr a2 -> (a2=0..99, a3=1 ok / 0 bad) */
    .align 4
    .type nmea_2dig, @function
nmea_2dig:
    entry   sp, 16
    l8ui    a8, a2, 0
    l8ui    a9, a2, 1
    movi    a10, '0'
    bltu    a8, a10, .Ln2d_bad
    bltu    a9, a10, .Ln2d_bad
    movi    a10, '9'
    bltu    a10, a8, .Ln2d_bad
    bltu    a10, a9, .Ln2d_bad
    addi    a8, a8, -'0'
    addi    a9, a9, -'0'
    movi    a10, 10
    mull    a8, a8, a10
    add     a2, a8, a9
    movi    a3, 1
    retw.n
.Ln2d_bad:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size nmea_2dig, .-nmea_2dig


/* ----------------------------------------------------------------------------
 * u32 mc_gps_parse_nmea(GpsState *g, const u8 *line, u32 len, u32 now_ms)
 *   a2=g, a3=line, a4=len, a5=now_ms
 *   Verifies *XX XOR checksum; parses $GPRMC/$GNRMC and $GPGGA/$GNGGA.
 *   FIX #48: UTC epoch updated ONLY from valid complete RMC with independent
 *   freshness timestamp (`rmc_updated_ms`). GGA NEVER updates or extends UTC!
 *   Returns 1 if sentence parsed and updated state, 0 otherwise.
 *   Stack frame (160B):
 *     [0..95]   f_ptr[12] (48B) + f_len[12] (48B) = 96B (fields 0..11)
 *     [96..127] locals (kind, hh, mm, ss, dd, mo, yy)
 *     [128..159] save area
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_gps_parse_nmea
    .type mc_gps_parse_nmea, @function
mc_gps_parse_nmea:
    entry   sp, 160

    /* Trim trailing \r \n */
.Lgps_rtrim:
    beqz    a4, .Lgps_fail
    addi    a8, a4, -1
    add     a9, a3, a8
    l8ui    a10, a9, 0
    movi    a11, '\r'
    beq     a10, a11, .Lgps_rpop
    movi    a11, '\n'
    bne     a10, a11, .Lgps_chk_hdr
.Lgps_rpop:
    mov     a4, a8
    j       .Lgps_rtrim

.Lgps_chk_hdr:
    /* Need at least "$GPRMC,*XX" (10 bytes), line[0] == '$', line[len-3] == '*' */
    movi    a8, 10
    bltu    a4, a8, .Lgps_fail
    l8ui    a8, a3, 0
    movi    a9, '$'
    bne     a8, a9, .Lgps_fail
    addi    a6, a4, -3              /* star index */
    add     a8, a3, a6
    l8ui    a9, a8, 0
    movi    a10, '*'
    bne     a9, a10, .Lgps_fail

    /* Parse hex checksum at line[star+1..star+2] */
    l8ui    a10, a8, 1
    call8   nmea_hex_nib
    beqz    a11, .Lgps_fail
    slli    a7, a10, 4
    add     a8, a3, a6
    l8ui    a10, a8, 2
    call8   nmea_hex_nib
    beqz    a11, .Lgps_fail
    or      a7, a7, a10             /* a7 = expected checksum */

    /* Compute XOR over line[1..star-1] */
    movi    a8, 0
    movi    a9, 1
.Lgps_xor:
    bgeu    a9, a6, .Lgps_xor_chk
    add     a10, a3, a9
    l8ui    a10, a10, 0
    xor     a8, a8, a10
    addi    a9, a9, 1
    j       .Lgps_xor
.Lgps_xor_chk:
    bne     a8, a7, .Lgps_fail

    /* Check sentence header: line[1..5] must end with "RMC" or "GGA" followed by ',' at [6] */
    l8ui    a8, a3, 6
    movi    a9, ','
    bne     a8, a9, .Lgps_fail

    /* Zero 12 field ptrs & lens */
    movi    a8, 0
    movi    a9, 0
.Lgps_zf:
    add     a10, sp, a8
    s32i    a9, a10, 0
    addi    a8, a8, 4
    movi    a11, 96
    bltu    a8, a11, .Lgps_zf

    /* Split fields starting at index 7 up to star (a6) */
    movi    a8, 7                   /* cur pos */
    movi    a9, 0                   /* field idx (0..11) */
.Lgps_split:
    movi    a10, 12
    bgeu    a9, a10, .Lgps_dispatch
    add     a11, a3, a8             /* field start ptr */
    slli    a12, a9, 2
    add     a13, sp, a12
    s32i    a11, a13, 0             /* f_ptr[idx] */
    mov     a14, a8
.Lgps_fscan:
    bgeu    a8, a6, .Lgps_fend
    add     a15, a3, a8
    l8ui    a15, a15, 0
    movi    a7, ','
    beq     a15, a7, .Lgps_fend
    addi    a8, a8, 1
    j       .Lgps_fscan
.Lgps_fend:
    sub     a15, a8, a14            /* field len */
    s32i    a15, a13, 48            /* f_len[idx] */
    addi    a9, a9, 1
    bgeu    a8, a6, .Lgps_dispatch
    addi    a8, a8, 1               /* skip ',' */
    j       .Lgps_split

.Lgps_dispatch:
    /* Check kind at line[3..5]: "RMC" or "GGA" */
    l8ui    a8, a3, 3
    l8ui    a9, a3, 4
    l8ui    a10, a3, 5
    movi    a11, 'R'
    bne     a8, a11, .Lgps_chk_gga
    movi    a11, 'M'
    bne     a9, a11, .Lgps_fail
    movi    a11, 'C'
    bne     a10, a11, .Lgps_fail

    /* ===== RMC: f0=time, f1=status('A'), f2=lat, f3=NS, f4=lon, f5=EW, f8=date ===== */
    l32i    a8, sp, 4               /* f_ptr[1] (status) */
    l32i    a9, sp, 52              /* f_len[1] */
    movi    a6, 0                   /* valid = 0 */
    movi    a10, 1
    bne     a9, a10, .Lrmc_st_set
    l8ui    a11, a8, 0
    movi    a12, 'A'
    bne     a11, a12, .Lrmc_st_set
    movi    a6, 1
.Lrmc_st_set:
    s32i    a6, a2, GPS_OFF_VALID
    s32i    a5, a2, GPS_OFF_FIX_MS

    /* Position from f2, f3, f4, f5 */
    l32i    a10, sp, 8              /* f_ptr[2] lat */
    l32i    a11, sp, 56             /* f_len[2] */
    call8   nmea_parse_deg
    beqz    a11, .Lrmc_utc
    mov     a7, a10                 /* lat_udeg */
    l32i    a10, sp, 16             /* f_ptr[4] lon */
    l32i    a11, sp, 64             /* f_len[4] */
    call8   nmea_parse_deg
    beqz    a11, .Lrmc_utc
    /* Apply N/S (f3) and E/W (f5) */
    l32i    a8, sp, 12; l32i a9, sp, 60
    beqz    a9, .Lrmc_lat_st
    l8ui    a8, a8, 0; movi a9, 'S'
    bne     a8, a9, .Lrmc_lat_st
    neg     a7, a7
.Lrmc_lat_st:
    s32i    a7, a2, GPS_OFF_LAT
    l32i    a8, sp, 20; l32i a9, sp, 68
    beqz    a9, .Lrmc_lon_st
    l8ui    a8, a8, 0; movi a9, 'W'
    bne     a8, a9, .Lrmc_lon_st
    neg     a10, a10
.Lrmc_lon_st:
    s32i    a10, a2, GPS_OFF_LON

.Lrmc_utc:
    /* FIX #48: Parse coherent UTC ONLY when RMC is valid ('A') with complete hhmmss + ddmmyy */
    beqz    a6, .Lrmc_utc_clear
    l32i    a7, sp, 0               /* f_ptr[0] = time */
    l32i    a8, sp, 48              /* f_len[0] */
    movi    a9, 6
    bltu    a8, a9, .Lrmc_utc_clear
    /* Validate optional fractional suffix: either len==6, or [6]=='.' with >=1 digits */
    beq     a8, a9, .Lrmc_t_ok
    l8ui    a10, a7, 6
    movi    a11, '.'
    bne     a10, a11, .Lrmc_utc_clear
    movi    a10, 7
    bgeu    a10, a8, .Lrmc_utc_clear    /* '.' with no digits */
.Lrmc_frac_chk:
    add     a11, a7, a10
    l8ui    a11, a11, 0
    movi    a12, '0'
    bltu    a11, a12, .Lrmc_utc_clear
    movi    a12, '9'
    bltu    a12, a11, .Lrmc_utc_clear
    addi    a10, a10, 1
    bltu    a10, a8, .Lrmc_frac_chk

.Lrmc_t_ok:
    /* Date f8 must be exactly 6 digits ddmmyy */
    l32i    a8, sp, 80              /* f_len[8] */
    movi    a9, 6
    bne     a8, a9, .Lrmc_utc_clear

    /* Parse hh, mm, ss from f_ptr[0] */
    mov     a10, a7; call8 nmea_2dig; beqz a11, .Lrmc_utc_clear
    movi    a8, 24; bgeu a10, a8, .Lrmc_utc_clear
    s32i    a10, sp, 96             /* hh */
    addi    a10, a7, 2; call8 nmea_2dig; beqz a11, .Lrmc_utc_clear
    movi    a8, 60; bgeu a10, a8, .Lrmc_utc_clear
    s32i    a10, sp, 100            /* mm */
    addi    a10, a7, 4; call8 nmea_2dig; beqz a11, .Lrmc_utc_clear
    movi    a8, 60; bgeu a10, a8, .Lrmc_utc_clear   /* reject leap second 60 per gps.rs:298 */
    s32i    a10, sp, 104            /* ss */

    /* Parse dd, mo, yy from f_ptr[8] */
    l32i    a7, sp, 32              /* f_ptr[8] */
    mov     a10, a7; call8 nmea_2dig; beqz a11, .Lrmc_utc_clear
    s32i    a10, sp, 108            /* dd */
    addi    a10, a7, 2; call8 nmea_2dig; beqz a11, .Lrmc_utc_clear
    s32i    a10, sp, 112            /* mo */
    addi    a10, a7, 4; call8 nmea_2dig; beqz a11, .Lrmc_utc_clear
    /* a10 = yy (0..99) */
    l32i    a11, sp, 112            /* mo */
    l32i    a12, sp, 108            /* dd */
    l32i    a13, sp, 96             /* hh */
    l32i    a14, sp, 100            /* mm */
    l32i    a15, sp, 104            /* ss */
    call8   ymdhms_to_epoch2000
    beqz    a11, .Lrmc_utc_clear

    s32i    a10, a2, GPS_OFF_UTC
    movi    a8, 1
    s32i    a8, a2, GPS_OFF_UTC_VALID
    s32i    a5, a2, GPS_OFF_RMC_MS
    s32i    a8, a2, GPS_OFF_LAST_RMC
    movi    a2, 1
    retw.n

.Lrmc_utc_clear:
    movi    a8, 0
    s32i    a8, a2, GPS_OFF_UTC
    s32i    a8, a2, GPS_OFF_UTC_VALID
    movi    a8, 2                   /* invalid RMC */
    s32i    a8, a2, GPS_OFF_LAST_RMC
    movi    a2, 1
    retw.n

.Lgps_chk_gga:
    /* ===== GGA: f1=lat, f2=NS, f3=lon, f4=EW, f5=qual('1'..'5'), f6=sats, f8=alt ===== */
    movi    a11, 'G'
    bne     a8, a11, .Lgps_fail
    bne     a9, a11, .Lgps_fail
    movi    a11, 'A'
    bne     a10, a11, .Lgps_fail

    /* valid = quality in '1'..'5' */
    l32i    a8, sp, 20              /* f_ptr[5] */
    l32i    a9, sp, 68              /* f_len[5] */
    movi    a6, 0
    beqz    a9, .Lgga_val_st
    l8ui    a10, a8, 0
    movi    a11, '1'
    bltu    a10, a11, .Lgga_val_st
    movi    a11, '5'
    bltu    a11, a10, .Lgga_val_st
    movi    a6, 1
.Lgga_val_st:
    s32i    a6, a2, GPS_OFF_VALID
    s32i    a5, a2, GPS_OFF_FIX_MS

    /* Position from f1, f2, f3, f4 */
    l32i    a10, sp, 4;  l32i a11, sp, 52; call8 nmea_parse_deg
    beqz    a11, .Lgga_sats
    mov     a7, a10
    l32i    a10, sp, 12; l32i a11, sp, 60; call8 nmea_parse_deg
    beqz    a11, .Lgga_sats
    l32i    a8, sp, 8; l32i a9, sp, 56
    beqz    a9, .Lgga_lat_st
    l8ui    a8, a8, 0; movi a9, 'S'
    bne     a8, a9, .Lgga_lat_st
    neg     a7, a7
.Lgga_lat_st:
    s32i    a7, a2, GPS_OFF_LAT
    l32i    a8, sp, 16; l32i a9, sp, 64
    beqz    a9, .Lgga_lon_st
    l8ui    a8, a8, 0; movi a9, 'W'
    bne     a8, a9, .Lgga_lon_st
    neg     a10, a10
.Lgga_lon_st:
    s32i    a10, a2, GPS_OFF_LON

.Lgga_sats:
    l32i    a10, sp, 24; l32i a11, sp, 72; movi a12, 0
    call8   nmea_parse_num
    beqz    a11, .Lgga_alt
    s32i    a10, a2, GPS_OFF_SATS

.Lgga_alt:
    l32i    a10, sp, 32; l32i a11, sp, 80; movi a12, 3
    call8   nmea_parse_num
    beqz    a11, .Lgga_rmc_fresh
    s32i    a10, a2, GPS_OFF_ALT

.Lgga_rmc_fresh:
    /* FIX #48: GGA NEVER sets/refreshes UTC! Expire stale RMC UTC if >= 5000ms old! */
    movi    a8, 0
    s32i    a8, a2, GPS_OFF_LAST_RMC
    l32i    a9, a2, GPS_OFF_UTC_VALID
    beqz    a9, .Lgga_done
    l32i    a10, a2, GPS_OFF_RMC_MS
    sub     a11, a5, a10
    movi    a12, GPS_FRESH_MS       /* 5000 ms */
    bltu    a11, a12, .Lgga_done
    s32i    a8, a2, GPS_OFF_UTC_VALID
    s32i    a8, a2, GPS_OFF_UTC
.Lgga_done:
    movi    a2, 1
    retw.n

.Lgps_fail:
    movi    a2, 0
    retw.n
    .size mc_gps_parse_nmea, .-mc_gps_parse_nmea

/* ============================================================================
 * 4. ROLE-SPLIT RUSSIAN UI + OTA MODALS & 5-SURFACE ENGINE (Pure Xtensa LX7)
 *    Windowed ABI (`entry`/`call8`/`retw.n`): ONLY a2..a7 are live across
 *    `call8` (a8..a15 are callee a0..a7); all extra locals live on stack below
 *    the top-32B hardware window spill area. ZERO muluh/mulsh/quou/remu!
 *    100% pixel-identical to ARMv7E-M & RV32IMAC across all 5 display modes!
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

/* Sub-bytes inside UI_OFF_STAT (+36..39) */
.equ UI_OFF_ALERT_B,            36
.equ UI_OFF_UNREAD_B,           37
.equ UI_OFF_MANOFF_B,           38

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

    .bss
    .align 4
g_ui_last_st:       .word 0
g_ui_last_node:     .word 0
g_ui_last_ms:       .word 0
    .weak g_ui_msg_seen
g_ui_msg_seen:      .word 0

    .text

/* ----------------------------------------------------------------------------
 * Division helpers (leaf functions — ZERO quou/remu/muluh!)
 * Also provides `.weak xt_udiv32` so sensors_gps_ui.S links standalone!
 * ---------------------------------------------------------------------------- */

/* xt_ui_divmod32(num=a2, den=a3) -> a2=quot, a3=rem */
    .align 4
    .weak xt_udiv32
    .type xt_udiv32, @function
xt_udiv32:
    .type xt_ui_divmod32, @function
xt_ui_divmod32:
    entry   sp, 32
    movi    a8, 0
    movi    a9, 0
    beqz    a3, 3f
    movi    a10, 32
1:  srli    a11, a2, 31
    slli    a9, a9, 1
    or      a9, a9, a11
    slli    a2, a2, 1
    slli    a8, a8, 1
    bltu    a9, a3, 2f
    sub     a9, a9, a3
    addi    a8, a8, 1
2:  addi    a10, a10, -1
    bnez    a10, 1b
3:  mov     a2, a8
    mov     a3, a9
    retw.n
    .size xt_ui_divmod32, .-xt_ui_divmod32

/* xt_mul_div32(val=a2, mul_small=a3, den=a4) -> a2 = ((u64)val * mul_small) / den */
    .align 4
    .type xt_mul_div32, @function
xt_mul_div32:
    entry   sp, 32
    beqz    a4, .Lxmd_z
    extui   a5, a2, 0, 16
    srli    a6, a2, 16
    mull    a5, a5, a3
    mull    a6, a6, a3
    srli    a7, a5, 16
    add     a6, a6, a7
    extui   a5, a5, 0, 16
    slli    a7, a6, 16
    or      a5, a5, a7
    srli    a6, a6, 16

    movi    a7, 0
    movi    a8, 0
    movi    a9, 64
1:  srli    a10, a6, 31
    slli    a7, a7, 1
    or      a7, a7, a10
    srli    a10, a5, 31
    slli    a6, a6, 1
    or      a6, a6, a10
    slli    a5, a5, 1
    slli    a8, a8, 1
    bltu    a7, a4, 2f
    sub     a7, a7, a4
    addi    a8, a8, 1
2:  addi    a9, a9, -1
    bnez    a9, 1b
    mov     a2, a8
    retw.n
.Lxmd_z:
    movi    a2, 0
    retw.n
    .size xt_mul_div32, .-xt_mul_div32

/* ----------------------------------------------------------------------------
 * Button & Intent Handlers (leaf functions)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ui_btn_event
    .type mc_ui_btn_event, @function
mc_ui_btn_event:
    entry   sp, 32
    beqz    a2, .Lube_none

    l32i    a5, a2, UI_OFF_PAGE_CNT
    bnez    a5, .Lube_pc_ok
    l32i    a8, a2, UI_OFF_ROLE
    movi    a9, MC_ADV_TYPE_REPEATER
    movi    a5, UI_COMP_PAGES
    bne     a8, a9, 1f
    movi    a5, UI_RPTR_PAGES
1:  s32i    a5, a2, UI_OFF_PAGE_CNT
.Lube_pc_ok:

    l8ui    a6, a2, UI_OFF_IS_DOWN
    movi    a7, UI_EVT_NONE
    beqz    a3, .Lube_up

    bnez    a6, .Lube_still_down
    movi    a8, 1
    s8i     a8, a2, UI_OFF_IS_DOWN
    s32i    a4, a2, UI_OFF_DOWN_AT

    movi    a8, g_ui_ota_state
    beqz    a8, 2f
    l8ui    a8, a8, 0
    bnez    a8, .Lube_refresh
2:  l32i    a8, a2, UI_OFF_MODE
    bnez    a8, .Lube_none
    l32i    a9, a2, UI_OFF_LIT_UNTIL
    beqz    a9, .Lube_refresh
    bltu    a4, a9, .Lube_refresh
    movi    a8, 1
    s8i     a8, a2, UI_OFF_WAKING
.Lube_refresh:
    movi    a8, UI_SCREEN_TIMEOUT_MS
    add     a8, a4, a8
    s32i    a8, a2, UI_OFF_LIT_UNTIL
    j       .Lube_none

.Lube_still_down:
    l8ui    a8, a2, UI_OFF_LONG_SENT
    bnez    a8, .Lube_none
    l32i    a9, a2, UI_OFF_DOWN_AT
    sub     a9, a4, a9
    movi    a10, UI_LONG_PRESS_MS
    bltu    a9, a10, .Lube_none
    movi    a8, 1
    s8i     a8, a2, UI_OFF_LONG_SENT
    movi    a8, 0
    s8i     a8, a2, UI_OFF_CLICKS
    movi    a7, UI_EVT_ACT
    j       .Lube_dispatch

.Lube_up:
    beqz    a6, .Lube_idle_up
    movi    a8, 0
    s8i     a8, a2, UI_OFF_IS_DOWN
    l8ui    a9, a2, UI_OFF_LONG_SENT
    beqz    a9, .Lube_count_click
    s8i     a8, a2, UI_OFF_LONG_SENT
    j       .Lube_none

.Lube_count_click:
    l8ui    a8, a2, UI_OFF_CLICKS
    addi    a8, a8, 1
    s32i    a4, a2, UI_OFF_LAST_UP
    movi    a9, 2
    bgeu    a8, a9, .Lube_double
    s8i     a8, a2, UI_OFF_CLICKS
    j       .Lube_none

.Lube_double:
    movi    a8, 0
    s8i     a8, a2, UI_OFF_CLICKS
    movi    a7, UI_EVT_BACK
    j       .Lube_dispatch

.Lube_idle_up:
    l8ui    a8, a2, UI_OFF_CLICKS
    movi    a9, 1
    bne     a8, a9, .Lube_none
    l32i    a9, a2, UI_OFF_LAST_UP
    sub     a9, a4, a9
    movi    a10, UI_MULTI_CLICK_MS
    bgeu    a10, a9, .Lube_none
    movi    a8, 0
    s8i     a8, a2, UI_OFF_CLICKS
    movi    a7, UI_EVT_NEXT

.Lube_dispatch:
    s32i    a4, a2, UI_OFF_LAST_PRESS
    movi    a8, UI_SCREEN_TIMEOUT_MS
    add     a8, a4, a8
    s32i    a8, a2, UI_OFF_LIT_UNTIL

    movi    a8, g_ui_ota_state
    beqz    a8, .Lube_no_ota
    l8ui    a9, a8, 0
    beqz    a9, .Lube_no_ota
    movi    a10, 0
    s8i     a10, a2, UI_OFF_WAKING
    movi    a10, OTA_UI_PROMPT
    bne     a9, a10, .Lube_ota_np
    movi    a9, g_ui_ota_decision
    movi    a10, UI_EVT_ACT
    bne     a7, a10, .Lube_ota_rej
    beqz    a9, 3f
    movi    a10, OTA_DECISION_ACCEPT
    s8i     a10, a9, 0
3:  movi    a2, UI_ACTION_OTA_ACCEPT
    retw.n
.Lube_ota_rej:
    beqz    a9, 4f
    movi    a10, OTA_DECISION_REJECT
    s8i     a10, a9, 0
4:  movi    a10, 0
    s8i     a10, a8, 0
    movi    a2, UI_ACTION_OTA_REJECT
    retw.n
.Lube_ota_np:
    movi    a10, OTA_UI_ERROR
    bne     a9, a10, .Lube_none
    movi    a10, 0
    s8i     a10, a8, 0
    movi    a2, 1
    retw.n

.Lube_no_ota:
    l8ui    a8, a2, UI_OFF_WAKING
    beqz    a8, .Lube_apply
    movi    a9, 0
    s8i     a9, a2, UI_OFF_WAKING
    j       .Lube_none

.Lube_apply:
    l32i    a8, a2, UI_OFF_PAGE_IDX
    movi    a9, UI_EVT_NEXT
    beq     a7, a9, .Lube_next_pg
    movi    a9, UI_EVT_BACK
    beq     a7, a9, .Lube_prev_pg
    l32i    a9, a2, UI_OFF_ROLE
    slli    a9, a9, 4
    addi    a8, a8, 1
    or      a9, a9, a8
    s32i    a9, a2, UI_OFF_ACTION
    mov     a2, a7
    retw.n

.Lube_next_pg:
    addi    a8, a8, 1
    bltu    a8, a5, .Lube_pg_st
    movi    a8, 0
    j       .Lube_pg_st
.Lube_prev_pg:
    bnez    a8, .Lube_pg_dec
    addi    a8, a5, -1
    j       .Lube_pg_st
.Lube_pg_dec:
    addi    a8, a8, -1
.Lube_pg_st:
    s32i    a8, a2, UI_OFF_PAGE_IDX
    mov     a2, a7
    retw.n

.Lube_none:
    movi    a2, UI_EVT_NONE
    retw.n
    .size mc_ui_btn_event, .-mc_ui_btn_event

    .align 4
    .global mc_ui_on_button
    .type mc_ui_on_button, @function
    .global mc_ui_handle_intent
    .type mc_ui_handle_intent, @function
mc_ui_on_button:
mc_ui_handle_intent:
    entry   sp, 32
    beqz    a2, .Luob_zero
    beqz    a3, .Luob_zero

    movi    a8, g_ui_ota_state
    beqz    a8, .Luob_no_ota
    l8ui    a9, a8, 0
    beqz    a9, .Luob_no_ota

    s32i    a5, a2, UI_OFF_LAST_PRESS
    movi    a10, UI_SCREEN_TIMEOUT_MS
    add     a10, a5, a10
    s32i    a10, a2, UI_OFF_LIT_UNTIL
    movi    a10, 0
    s8i     a10, a2, UI_OFF_WAKING

    movi    a10, OTA_UI_PROMPT
    bne     a9, a10, .Luob_ota_np
    movi    a11, g_ui_ota_decision
    movi    a10, UI_EVT_ACT
    bne     a3, a10, .Luob_ota_rej
    beqz    a11, 1f
    movi    a10, OTA_DECISION_ACCEPT
    s8i     a10, a11, 0
1:  movi    a2, UI_ACTION_OTA_ACCEPT
    retw.n
.Luob_ota_rej:
    beqz    a11, 2f
    movi    a10, OTA_DECISION_REJECT
    s8i     a10, a11, 0
2:  movi    a10, 0
    s8i     a10, a8, 0
    movi    a2, UI_ACTION_OTA_REJECT
    retw.n
.Luob_ota_np:
    movi    a10, OTA_UI_ERROR
    bne     a9, a10, .Luob_zero
    movi    a10, 0
    s8i     a10, a8, 0
    j       .Luob_zero

.Luob_no_ota:
    movi    a6, UI_RPTR_PAGES
    movi    a7, MC_ADV_TYPE_CHAT
    bne     a4, a7, 3f
    movi    a6, UI_COMP_PAGES
3:  l32i    a8, a2, UI_OFF_MODE
    movi    a9, 2
    beq     a8, a9, .Luob_zero
    s32i    a5, a2, UI_OFF_LAST_PRESS
    bnez    a8, .Luob_step
    l32i    a9, a2, UI_OFF_LIT_UNTIL
    movi    a10, UI_SCREEN_TIMEOUT_MS
    add     a10, a5, a10
    s32i    a10, a2, UI_OFF_LIT_UNTIL
    bgeu    a5, a9, .Luob_zero

.Luob_step:
    l32i    a8, a2, UI_OFF_PAGE_IDX
    movi    a9, UI_EVT_NEXT
    bne     a3, a9, 4f
    addi    a8, a8, 1
    bltu    a8, a6, 5f
    movi    a8, 0
5:  s32i    a8, a2, UI_OFF_PAGE_IDX
    j       .Luob_zero
4:  movi    a9, UI_EVT_BACK
    bne     a3, a9, 6f
    bnez    a8, 7f
    addi    a8, a6, -1
    j       8f
7:  addi    a8, a8, -1
8:  s32i    a8, a2, UI_OFF_PAGE_IDX
    j       .Luob_zero
6:  movi    a9, UI_EVT_ACT
    bne     a3, a9, .Luob_zero
    addi    a2, a8, 1
    retw.n
.Luob_zero:
    movi    a2, 0
    retw.n
    .size mc_ui_on_button, .-mc_ui_on_button

/* ----------------------------------------------------------------------------
 * Canvas Rasterizer & Scale2x Typography (Pure Xtensa LX7)
 * ---------------------------------------------------------------------------- */

/* _cv_hline(ctx=a2, x0=a3, x1_excl=a4, y=a5, col=a6) — leaf */
    .align 4
    .type _cv_hline, @function
_cv_hline:
    entry   sp, 32
    bltz    a5, .Lhl_out
    l16ui   a8, a2, CV_BY0
    blt     a5, a8, .Lhl_out
    l16ui   a9, a2, CV_BY1
    bge     a5, a9, .Lhl_out

    bgez    a3, 1f; movi a3, 0
1:  l16ui   a9, a2, CV_W
    blt     a4, a9, 2f; mov a4, a9
2:  bge     a3, a4, .Lhl_out

    l8ui    a9, a2, CV_MODE
    l32i    a10, a2, CV_BUF
    beqz    a9, .Lhl_oled
    movi    a11, 3
    bgeu    a9, a11, .Lhl_epd

    sub     a11, a5, a8
    l16ui   a8, a2, CV_STRIDE
    mull    a11, a11, a8
    add     a10, a10, a11
    slli    a11, a3, 1
    add     a10, a10, a11
    sub     a11, a4, a3
    srli    a12, a6, 8
3:  s8i     a12, a10, 0
    s8i     a6,  a10, 1
    addi    a10, a10, 2
    addi    a11, a11, -1
    bnez    a11, 3b
    retw.n

.Lhl_oled:
    srli    a8, a5, 3
    slli    a8, a8, 7
    add     a10, a10, a8
    extui   a8, a5, 0, 3
    movi    a9, 1
    ssl     a8
    sll     a9, a9
    beqz    a6, 5f
4:  add     a11, a10, a3
    l8ui    a12, a11, 0
    or      a12, a12, a9
    s8i     a12, a11, 0
    addi    a3, a3, 1
    bltu    a3, a4, 4b
    retw.n
5:  movi    a8, 0xFF
    xor     a9, a9, a8
6:  add     a11, a10, a3
    l8ui    a12, a11, 0
    and     a12, a12, a9
    s8i     a12, a11, 0
    addi    a3, a3, 1
    bltu    a3, a4, 6b
    retw.n

.Lhl_epd:
    sub     a11, a5, a8
    l16ui   a8, a2, CV_STRIDE
    mull    a11, a11, a8
    add     a10, a10, a11
    movi    a13, 0xFF
7:  srli    a8, a3, 3
    extui   a9, a3, 0, 3
    movi    a11, 0x80
    ssr     a9
    srl     a11, a11
    add     a8, a10, a8
    l8ui    a12, a8, 0
    beqz    a6, 8f
    xor     a9, a11, a13
    and     a12, a12, a9
    j       9f
8:  or      a12, a12, a11
9:  s8i     a12, a8, 0
    addi    a3, a3, 1
    bltu    a3, a4, 7b
.Lhl_out:
    retw.n
    .size _cv_hline, .-_cv_hline

    .align 4
    .type _cv_pset, @function
_cv_pset:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; addi a12, a3, 1; mov a13, a4; mov a14, a5
    call8   _cv_hline
    retw.n
    .size _cv_pset, .-_cv_pset

    .align 4
    .type _cv_fill_rect, @function
_cv_fill_rect:
    entry   sp, 32
    movi    a8, 1
    blt     a5, a8, .Lfr_dn
    blt     a6, a8, .Lfr_dn
    add     a5, a3, a5
    add     a6, a4, a6
    l16ui   a8, a2, CV_BY0
    bge     a4, a8, 1f; mov a4, a8
1:  l16ui   a8, a2, CV_BY1
    blt     a6, a8, 2f; mov a6, a8
2:  bge     a4, a6, .Lfr_dn
    mov     a10, a2; mov a11, a3; mov a12, a5; mov a13, a4; mov a14, a7
    call8   _cv_hline
    addi    a4, a4, 1
    j       2b
.Lfr_dn:
    retw.n
    .size _cv_fill_rect, .-_cv_fill_rect

/* _cv_round_fill(ctx=a2, x=a3, y=a4, w=a5, h=a6, col=a7) */
    .align 4
    .type _cv_round_fill, @function
_cv_round_fill:
    entry   sp, 48                      /* [0]=row, [16..47]=spill */
    movi    a8, 4
    blt     a5, a8, .Lrf_pl
    blt     a6, a8, .Lrf_pl
    movi    a8, 0
.Lrf_lp:
    bge     a8, a6, .Lrf_dn
    movi    a9, 0
    beqz    a8, .Lrf_i1
    addi    a10, a6, -1
    beq     a8, a10, .Lrf_i1
    movi    a11, 16
    blt     a6, a11, .Lrf_dr
    movi    a10, 1
    beq     a8, a10, .Lrf_i2
    addi    a10, a6, -2
    bne     a8, a10, .Lrf_dr
.Lrf_i2:
    movi    a9, 1; j .Lrf_dr
.Lrf_i1:
    movi    a9, 1
    movi    a11, 16
    blt     a6, a11, .Lrf_dr
    movi    a9, 2
.Lrf_dr:
    s32i    a8, sp, 0
    mov     a10, a2
    add     a11, a3, a9
    add     a12, a3, a5
    sub     a12, a12, a9
    add     a13, a4, a8
    mov     a14, a7
    call8   _cv_hline
    l32i    a8, sp, 0
    addi    a8, a8, 1
    j       .Lrf_lp
.Lrf_pl:
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6; mov a15, a7
    call8   _cv_fill_rect
.Lrf_dn:
    retw.n
    .size _cv_round_fill, .-_cv_round_fill

    .align 4
    .type _cv_stroke_round, @function
_cv_stroke_round:
    entry   sp, 32
    movi    a8, 3
    blt     a5, a8, .Lsr_dn
    blt     a6, a8, .Lsr_dn

    mov     a10, a2; addi a11, a3, 1; add a12, a3, a5; addi a12, a12, -1; mov a13, a4; mov a14, a7
    call8   _cv_hline
    mov     a10, a2; addi a11, a3, 1; add a12, a3, a5; addi a12, a12, -1; add a13, a4, a6; addi a13, a13, -1; mov a14, a7
    call8   _cv_hline
    mov     a10, a2; mov a11, a3; addi a12, a4, 1; movi a13, 1; addi a14, a6, -2; mov a15, a7
    call8   _cv_fill_rect
    mov     a10, a2; add a11, a3, a5; addi a11, a11, -1; addi a12, a4, 1; movi a13, 1; addi a14, a6, -2; mov a15, a7
    call8   _cv_fill_rect
.Lsr_dn:
    retw.n
    .size _cv_stroke_round, .-_cv_stroke_round

    .align 4
    .type _cv_card, @function
_cv_card:
    entry   sp, 32
    l8ui    a8, a2, CV_MODE
    beqz    a8, .Lcd_dn
    movi    a9, 3
    bgeu    a8, a9, .Lcd_bd
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6; l16ui a15, a2, CV_CARDBG
    call8   _cv_round_fill
.Lcd_bd:
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6; l16ui a15, a2, CV_CARDBD
    call8   _cv_stroke_round
.Lcd_dn:
    retw.n
    .size _cv_card, .-_cv_card

/* _cv_next_glyph(str_ptr=a2) -> a2=next_ptr, a3=glyph5_ptr, a4=adv_1x (leaf) */
    .align 4
    .type _cv_next_glyph, @function
_cv_next_glyph:
    entry   sp, 32
    l8ui    a5, a2, 0
    bnez    a5, 1f
    movi    a3, 0; movi a4, 0; retw.n
1:  addi    a2, a2, 1
    movi    a6, 0xD0; beq a5, a6, .Lng_d0
    movi    a6, 0xD1; beq a5, a6, .Lng_d1
    movi    a6, 0xC2; beq a5, a6, .Lng_c2
    movi    a6, 0xE2; beq a5, a6, .Lng_e2
    movi    a6, 0xF0; bltu a5, a6, .Lng_chk_e0
    movi    a6, 0xF8; bgeu a5, a6, .Lng_unk
    movi    a7, 3
2:  l8ui    a8, a2, 0; movi a9, 0xC0; and a8, a8, a9; movi a9, 0x80; bne a8, a9, 3f
    addi    a2, a2, 1; addi a7, a7, -1; bnez a7, 2b
3:  movi    a3, .Lglyph_flame_5x7; movi a4, 6; retw.n

.Lng_c2:
    l8ui    a7, a2, 0; beqz a7, .Lng_unk; addi a2, a2, 1
    movi    a6, 0xB7; bne a7, a6, .Lng_unk
    movi    a3, .Lglyph_middot_5x7; movi a4, 4; retw.n

.Lng_e2:
    movi    a7, 2
4:  l8ui    a8, a2, 0; movi a9, 0xC0; and a8, a8, a9; movi a9, 0x80; bne a8, a9, 5f
    addi    a2, a2, 1; addi a7, a7, -1; bnez a7, 4b
5:  movi    a3, .Lglyph_middot_5x7; movi a4, 4; retw.n

.Lng_chk_e0:
    movi    a6, 0xE0; bltu a5, a6, .Lng_ascii
    movi    a6, 0xF0; bgeu a5, a6, .Lng_unk
    movi    a7, 2
6:  l8ui    a8, a2, 0; movi a9, 0xC0; and a8, a8, a9; movi a9, 0x80; bne a8, a9, .Lng_unk
    addi    a2, a2, 1; addi a7, a7, -1; bnez a7, 6b
    j       .Lng_unk

.Lng_ascii:
    movi    a6, 0x20; bltu a5, a6, .Lng_unk
    movi    a6, 0x7F; bgeu a5, a6, .Lng_unk
    movi    a4, 6
    movi    a6, ' '; bne a5, a6, 10f; movi a4, 4
10: movi    a6, '.'; bne a5, a6, 11f; movi a4, 4
11: movi    a6, ':'; bne a5, a6, 12f; movi a4, 4
12: movi    a6, '!'; bne a5, a6, 13f; movi a4, 4
13: movi    a6, ','; bne a5, a6, 14f; movi a4, 4
14: addi    a5, a5, -0x20
    movi    a7, .Lfont_ascii_5x7
    addx4   a8, a5, a5
    add     a3, a7, a8
    retw.n

.Lng_d0:
    l8ui    a7, a2, 0; beqz a7, .Lng_unk; addi a2, a2, 1
    movi    a6, 0x81; bne a7, a6, 7f; movi a7, 32; j .Lng_cu
7:  movi    a6, 0x90; bltu a7, a6, .Lng_unk
    movi    a6, 0xB0; bgeu a7, a6, 8f; addi a7, a7, -0x90; j .Lng_cu
8:  movi    a6, 0xC0; bgeu a7, a6, .Lng_unk; addi a7, a7, -0xB0; j .Lng_cl

.Lng_d1:
    l8ui    a7, a2, 0; beqz a7, .Lng_unk; addi a2, a2, 1
    movi    a6, 0x91; bne a7, a6, 9f; movi a7, 32; j .Lng_cl
9:  movi    a6, 0x80; bltu a7, a6, .Lng_unk
    movi    a6, 0x90; bgeu a7, a6, .Lng_unk; addi a7, a7, (-0x80 + 16); j .Lng_cl

.Lng_cu:
    movi    a8, .Lfont_cyr_5x7; addx4 a9, a7, a7; add a3, a8, a9; movi a4, 6; retw.n
.Lng_cl:
    movi    a8, .Lfont_cyr_lo_5x7; addx4 a9, a7, a7; add a3, a8, a9; movi a4, 6; retw.n
.Lng_unk:
    movi    a3, (.Lfont_ascii_5x7 + 31 * 5); movi a4, 6; retw.n
    .size _cv_next_glyph, .-_cv_next_glyph

    .align 4
    .type _cv_utf8_width, @function
_cv_utf8_width:
    entry   sp, 32
    movi    a4, 0
    movi    a5, 0
    beqz    a2, 2f
1:  mov     a10, a2; call8 _cv_next_glyph
    beqz    a11, 2f
    mov     a2, a10
    add     a4, a4, a12
    addi    a5, a5, 1
    j       1b
2:  beqz    a5, 3f
    addi    a4, a4, -1
3:  mull    a2, a4, a3
    retw.n
    .size _cv_utf8_width, .-_cv_utf8_width

    .align 4
    .type _gl_bit, @function
_gl_bit:
    entry   sp, 32
    bltz    a3, 1f; movi a8, 5; bge a3, a8, 1f
    bltz    a4, 1f; movi a8, 7; bge a4, a8, 1f
    add     a8, a2, a3
    l8ui    a8, a8, 0
    ssr     a4
    srl     a8, a8
    extui   a2, a8, 0, 1
    retw.n
1:  movi    a2, 0
    retw.n
    .size _gl_bit, .-_gl_bit

/* _cv_draw_glyph(ctx=a2, x=a3, y=a4, glyph5=a5, col=a6) */
    .align 4
    .type _cv_draw_glyph, @function
_cv_draw_glyph:
    entry   sp, 48                      /* [0]=bits, [4]=c, [8]=r, [16..47]=spill */
    l8ui    a7, a2, CV_SCALE
    bnez    a7, 1f; movi a7, 1
1:  movi    a8, 7; mull a8, a8, a7; add a8, a8, a4
    l16ui   a9, a2, CV_BY0; blt a9, a8, 11f; retw.n
11: l16ui   a9, a2, CV_BY1; bge a4, a9, .Ldg_dn

    movi    a8, 1
    bne     a7, a8, .Ldg_sc

    movi    a8, 0
    s32i    a8, sp, 4                   /* c = 0 */
2:  l32i    a8, sp, 4
    add     a9, a5, a8; l8ui a9, a9, 0
    beqz    a9, 5f
    s32i    a9, sp, 0
    movi    a9, 0
    s32i    a9, sp, 8                   /* r = 0 */
3:  l32i    a10, sp, 0
    l32i    a9,  sp, 8
    ssr     a9; srl a10, a10; extui a10, a10, 0, 1
    beqz    a10, 4f
    l32i    a8, sp, 4
    mov     a10, a2; add a11, a3, a8; add a12, a4, a9; mov a13, a6
    call8   _cv_pset
4:  l32i    a9, sp, 8; addi a9, a9, 1; s32i a9, sp, 8
    movi    a10, 7; bltu a9, a10, 3b
5:  l32i    a8, sp, 4; addi a8, a8, 1; s32i a8, sp, 4
    movi    a10, 5; bltu a8, a10, 2b
    retw.n

.Ldg_sc:
    movi    a8, 0; s32i a8, sp, 4       /* c = 0..4 */
.Ldg_c:
    movi    a9, 0; s32i a9, sp, 8       /* r = 0..6 */
.Ldg_r:
    l32i    a11, sp, 4; l32i a12, sp, 8; mov a10, a5; call8 _gl_bit
    beqz    a10, .Ldg_sm
    l32i    a8, sp, 4; l32i a9, sp, 8
    mull    a11, a8, a7; add a11, a11, a3
    mull    a12, a9, a7; add a12, a12, a4
    mov     a10, a2; mov a13, a7; mov a14, a7; mov a15, a6
    call8   _cv_fill_rect
    j       .Ldg_nx

.Ldg_sm:
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, -1; mov a12, a9; call8 _gl_bit; beqz a10, .Ldg_tr
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; mov a11, a8; addi a12, a9, -1; call8 _gl_bit; beqz a10, .Ldg_tr
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, -1; addi a12, a9, -1; call8 _gl_bit; bnez a10, .Ldg_tr
    l32i    a8, sp, 4; l32i a9, sp, 8
    mull    a11, a8, a7; add a11, a11, a3; mull a12, a9, a7; add a12, a12, a4; mov a10, a2; mov a13, a6; call8 _cv_pset
.Ldg_tr:
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, 1; mov a12, a9; call8 _gl_bit; beqz a10, .Ldg_bl
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; mov a11, a8; addi a12, a9, -1; call8 _gl_bit; beqz a10, .Ldg_bl
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, 1; addi a12, a9, -1; call8 _gl_bit; bnez a10, .Ldg_bl
    l32i    a8, sp, 4; l32i a9, sp, 8
    mull    a11, a8, a7; add a11, a11, a3; add a11, a11, a7; addi a11, a11, -1
    mull    a12, a9, a7; add a12, a12, a4; mov a10, a2; mov a13, a6; call8 _cv_pset
.Ldg_bl:
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, -1; mov a12, a9; call8 _gl_bit; beqz a10, .Ldg_br
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; mov a11, a8; addi a12, a9, 1; call8 _gl_bit; beqz a10, .Ldg_br
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, -1; addi a12, a9, 1; call8 _gl_bit; bnez a10, .Ldg_br
    l32i    a8, sp, 4; l32i a9, sp, 8
    mull    a11, a8, a7; add a11, a11, a3
    mull    a12, a9, a7; add a12, a12, a4; add a12, a12, a7; addi a12, a12, -1; mov a10, a2; mov a13, a6; call8 _cv_pset
.Ldg_br:
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, 1; mov a12, a9; call8 _gl_bit; beqz a10, .Ldg_nx
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; mov a11, a8; addi a12, a9, 1; call8 _gl_bit; beqz a10, .Ldg_nx
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, 1; addi a12, a9, 1; call8 _gl_bit; bnez a10, .Ldg_nx
    l32i    a8, sp, 4; l32i a9, sp, 8
    mull    a11, a8, a7; add a11, a11, a3; add a11, a11, a7; addi a11, a11, -1
    mull    a12, a9, a7; add a12, a12, a4; add a12, a12, a7; addi a12, a12, -1; mov a10, a2; mov a13, a6; call8 _cv_pset

.Ldg_nx:
    l32i    a9, sp, 8; addi a9, a9, 1; s32i a9, sp, 8
    movi    a10, 7; bltu a9, a10, .Ldg_r
    l32i    a8, sp, 4; addi a8, a8, 1; s32i a8, sp, 4
    movi    a10, 5; bltu a8, a10, .Ldg_c
.Ldg_dn:
    retw.n
    .size _cv_draw_glyph, .-_cv_draw_glyph

/* _cv_text_col(ctx=a2, x=a3, y=a4, s=a5, col=a6) -> a2=end_x */
    .align 4
    .type _cv_text_col, @function
_cv_text_col:
    entry   sp, 48                      /* [0]=scaled_adv, [16..47]=spill */
    beqz    a5, .Ltc_dn
    l8ui    a7, a2, CV_SCALE; bnez a7, .Ltc_lp; movi a7, 1
.Ltc_lp:
    mov     a10, a5; call8 _cv_next_glyph
    beqz    a11, .Ltc_dn
    mov     a5, a10
    l16ui   a8, a2, CV_XMAX
    addi    a9, a12, -1; mull a9, a9, a7; add a9, a9, a3
    bltu    a8, a9, .Ltc_dn
    mull    a9, a12, a7
    s32i    a9, sp, 0
    mov     a13, a11; mov a10, a2; mov a11, a3; mov a12, a4; mov a14, a6
    call8   _cv_draw_glyph
    l32i    a9, sp, 0
    add     a3, a3, a9
    j       .Ltc_lp
.Ltc_dn:
    mov     a2, a3
    retw.n
    .size _cv_text_col, .-_cv_text_col

    .align 4
    .type _cv_text_fg, @function
_cv_text_fg:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; l16ui a14, a2, CV_FG
    call8   _cv_text_col
    mov     a2, a10
    retw.n
    .size _cv_text_fg, .-_cv_text_fg

    .align 4
    .type _cv_right_col, @function
_cv_right_col:
    entry   sp, 32
    mov     a10, a5; l8ui a11, a2, CV_SCALE; call8 _cv_utf8_width
    sub     a11, a3, a10
    bgez    a11, 1f; movi a11, 0
1:  l16ui   a7, a2, CV_XMAX
    s16i    a3, a2, CV_XMAX
    mov     a10, a2; mov a12, a4; mov a13, a5; mov a14, a6
    call8   _cv_text_col
    s16i    a7, a2, CV_XMAX
    retw.n
    .size _cv_right_col, .-_cv_right_col

    .align 4
    .type _cv_center_col, @function
_cv_center_col:
    entry   sp, 32
    mov     a10, a5; l8ui a11, a2, CV_SCALE; call8 _cv_utf8_width
    srli    a10, a10, 1
    sub     a11, a3, a10
    bgez    a11, 1f; movi a11, 0
1:  mov     a10, a2; mov a12, a4; mov a13, a5; mov a14, a6
    call8   _cv_text_col
    retw.n
    .size _cv_center_col, .-_cv_center_col

    .align 4
    .type _cv_kv_row, @function
_cv_kv_row:
    entry   sp, 48                      /* [0]=old_xmax, [16..47]=spill */
    mov     a10, a2; mov a11, a4; mov a12, a5; mov a13, a7; l16ui a14, a2, CV_FG
    call8   _cv_right_col
    mov     a10, a7; l8ui a11, a2, CV_SCALE; call8 _cv_utf8_width
    sub     a8, a4, a10; addi a8, a8, -4
    bge     a8, a3, 1f; mov a8, a3
1:  l16ui   a9, a2, CV_XMAX
    s32i    a9, sp, 0
    s16i    a8, a2, CV_XMAX
    mov     a10, a2; mov a11, a3; mov a12, a5; mov a13, a6; l16ui a14, a2, CV_DIM
    call8   _cv_text_col
    l32i    a9, sp, 0
    s16i    a9, a2, CV_XMAX
    retw.n
    .size _cv_kv_row, .-_cv_kv_row

/* _cv_draw_wrapped(ctx=a2, x=a3, y=a4, max_w=a5, step_and_lines=a6, text=a7) -> lines */
    .align 4
    .type _cv_draw_wrapped, @function
_cv_draw_wrapped:
    /* [0..99] line buf, [100] fit_ptr, [104] last_sp, [108] idx, [112] max_l, [116] next_s,
     * [120] line_step, [124] cur_w, [128] old_xmax, [144..175] spill */
    entry   sp, 176
    extui   a8, a6, 0, 16; s32i a8, sp, 120
    srli    a9, a6, 16;    s32i a9, sp, 112
    movi    a9, 0;         s32i a9, sp, 108
    beqz    a7, .Ldw_dn

.Ldw_llp:
    l32i    a9, sp, 108; l32i a10, sp, 112
    bgeu    a9, a10, .Ldw_dn
1:  l8ui    a9, a7, 0
    movi    a10, ' '; beq a9, a10, 2f
    movi    a10, '\r'; bne a9, a10, 3f
2:  addi    a7, a7, 1; j 1b
3:  beqz    a9, .Ldw_dn
    movi    a10, '\n'; bne a9, a10, 4f
    addi    a7, a7, 1
    l32i    a8, sp, 120; add a4, a4, a8
    l32i    a9, sp, 108; addi a9, a9, 1; s32i a9, sp, 108
    j       .Ldw_llp
4:  mov     a6, a7                      /* a6 = scan_p (preserved!) */
    movi    a9, 0
    s32i    a9, sp, 124                 /* cur_w = 0 */
    s32i    a9, sp, 104                 /* last_sp = 0 */
    s32i    a7, sp, 100                 /* fit_ptr = text */

.Ldw_sc:
    l8ui    a10, a6, 0
    bnez    a10, 5f
    mov     a11, a6; s32i a6, sp, 116; j .Ldw_em
5:  movi    a11, '\n'; bne a10, a11, 6f
    mov     a11, a6; addi a10, a6, 1; s32i a10, sp, 116; j .Ldw_em
6:  movi    a11, ' '; bne a10, a11, 7f
    s32i    a6, sp, 104
7:  mov     a10, a6; call8 _cv_next_glyph
    l8ui    a13, a2, CV_SCALE; bnez a13, 8f; movi a13, 1
8:  l32i    a9, sp, 124
    addi    a14, a12, -1; mull a14, a14, a13; add a14, a14, a9
    blt     a5, a14, .Ldw_wr
    mull    a14, a12, a13; add a9, a9, a14; s32i a9, sp, 124
    s32i    a10, sp, 100; mov a6, a10
    j       .Ldw_sc

.Ldw_wr:
    l32i    a13, sp, 108; addi a13, a13, 1; l32i a14, sp, 112
    bgeu    a13, a14, .Ldw_hd
    l32i    a11, sp, 104
    beqz    a11, .Ldw_hd
    addi    a13, a11, 1; s32i a13, a1, 116
    j       .Ldw_em
.Ldw_hd:
    l32i    a11, sp, 100
    bne     a11, a7, 9f; mov a11, a10
9:  s32i    a11, sp, 116

.Ldw_em:
    sub     a12, a11, a7
    movi    a13, 96; bltu a12, a13, 10f; mov a12, a13
10: movi    a13, 0
11: bgeu    a13, a12, 12f
    add     a14, a7, a13; l8ui a14, a14, 0
    add     a15, sp, a13; s8i  a14, a15, 0
    addi    a13, a13, 1; j 11b
12: add     a15, sp, a13; movi a14, 0; s8i a14, a15, 0

    l16ui   a9, a2, CV_XMAX; s32i a9, sp, 128
    add     a13, a3, a5; l16ui a14, a2, CV_W
    blt     a13, a14, 13f; mov a13, a14
13: s16i    a13, a2, CV_XMAX
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, sp
    call8   _cv_text_fg
    l32i    a9, sp, 128; s16i a9, a2, CV_XMAX

    l32i    a8, sp, 120; add a4, a4, a8
    l32i    a7, sp, 116
    l32i    a9, sp, 108; addi a9, a9, 1; s32i a9, sp, 108
    j       .Ldw_llp

.Ldw_dn:
    l32i    a2, sp, 108
    retw.n
    .size _cv_draw_wrapped, .-_cv_draw_wrapped

/* ----------------------------------------------------------------------------
 * Formatters & Data Resolvers (Zero Mocks! Only a2..a7 held across call8!)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type _fmt_chr, @function
_fmt_chr:
    entry   sp, 32
    s8i     a3, a2, 0; addi a2, a2, 1
    movi    a8, 0; s8i a8, a2, 0
    retw.n
    .size _fmt_chr, .-_fmt_chr

    .align 4
    .type _fmt_cstr, @function
_fmt_cstr:
    entry   sp, 32
1:  l8ui    a8, a3, 0; s8i a8, a2, 0
    addi    a3, a3, 1; addi a2, a2, 1
    bnez    a8, 1b
    addi    a2, a2, -1
    retw.n
    .size _fmt_cstr, .-_fmt_cstr

    .align 4
    .type _fmt_utf8_trunc, @function
_fmt_utf8_trunc:
    entry   sp, 32
    beqz    a3, 3f
1:  l8ui    a8, a3, 0; beqz a8, 3f
    movi    a9, 1; movi a10, 0xC0; bltu a8, a10, 2f
    movi    a9, 2; movi a10, 0xE0; bltu a8, a10, 2f
    movi    a9, 3; movi a10, 0xF0; bltu a8, a10, 2f
    movi    a9, 4
2:  bltu    a4, a9, 3f
    sub     a4, a4, a9
4:  l8ui    a8, a3, 0; s8i a8, a2, 0
    addi    a3, a3, 1; addi a2, a2, 1
    addi    a9, a9, -1; bnez a9, 4b
    j       1b
3:  movi    a8, 0; s8i a8, a2, 0
    retw.n
    .size _fmt_utf8_trunc, .-_fmt_utf8_trunc

    .align 4
    .type _fmt_u32_p, @function
_fmt_u32_p:
    entry   sp, 48
    bnez    a3, 1f
    movi    a8, '0'; s8i a8, a2, 0; addi a2, a2, 1
    movi    a8, 0;   s8i a8, a2, 0; retw.n
1:  movi    a4, 0
2:  mov     a10, a3; movi a11, 10; call8 xt_ui_divmod32
    mov     a3, a10
    addi    a11, a11, '0'; add a8, sp, a4; s8i a11, a8, 0; addi a4, a4, 1
    bnez    a3, 2b
3:  addi    a4, a4, -1; add a8, sp, a4; l8ui a8, a8, 0
    s8i     a8, a2, 0; addi a2, a2, 1
    bnez    a4, 3b
    movi    a8, 0; s8i a8, a2, 0
    retw.n
    .size _fmt_u32_p, .-_fmt_u32_p

    .align 4
    .type _fmt_i32_p, @function
_fmt_i32_p:
    entry   sp, 32
    bgez    a3, 1f
    movi    a8, '-'; s8i a8, a2, 0; addi a2, a2, 1
    neg     a3, a3
1:  mov     a10, a2; mov a11, a3; call8 _fmt_u32_p
    mov     a2, a10
    retw.n
    .size _fmt_i32_p, .-_fmt_i32_p

    .align 4
    .type _fmt_2d, @function
_fmt_2d:
    entry   sp, 32
    mov     a10, a3; movi a11, 10; call8 xt_ui_divmod32
    addi    a10, a10, '0'; addi a11, a11, '0'
    s8i     a10, a2, 0; s8i a11, a2, 1
    movi    a8, 0; s8i a8, a2, 2
    addi    a2, a2, 2
    retw.n
    .size _fmt_2d, .-_fmt_2d

    .align 4
    .type _fmt_freq_mhz, @function
_fmt_freq_mhz:
    entry   sp, 32
    mov     a10, a3; movi a11, 1000; call8 xt_ui_divmod32
    movi    a11, 1000; call8 xt_ui_divmod32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    mov     a2, a10
    beqz    a4, .Lff_dn
    movi    a8, '.'; s8i a8, a2, 0; addi a2, a2, 1
    mov     a10, a4; movi a11, 100; call8 xt_ui_divmod32
    addi    a10, a10, '0'; s8i a10, a2, 0; addi a2, a2, 1; mov a4, a11
    mov     a10, a4; movi a11, 10;  call8 xt_ui_divmod32
    addi    a10, a10, '0'; s8i a10, a2, 0; addi a11, a11, '0'; s8i a11, a2, 1; addi a2, a2, 2
1:  addi    a8, a2, -1; l8ui a9, a8, 0; movi a10, '0'; bne a9, a10, 2f
    mov     a2, a8; j 1b
2:  movi    a8, 0; s8i a8, a2, 0
.Lff_dn:
    retw.n
    .size _fmt_freq_mhz, .-_fmt_freq_mhz

    .align 4
    .type _fmt_bw_khz, @function
_fmt_bw_khz:
    entry   sp, 32
    mov     a10, a3; movi a11, 100; call8 xt_ui_divmod32
    movi    a11, 10; call8 xt_ui_divmod32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    mov     a2, a10
    beqz    a4, 1f
    movi    a8, '.'; s8i a8, a2, 0; addi a4, a4, '0'; s8i a4, a2, 1
    movi    a8, 0;   s8i a8, a2, 2; addi a2, a2, 2
1:  retw.n
    .size _fmt_bw_khz, .-_fmt_bw_khz

    .align 4
    .type _fmt_ble_pin6, @function
_fmt_ble_pin6:
    entry   sp, 32
    movi    a3, 0
    movi    a8, g_ui_ble_pin
    beqz    a8, 1f; l32i a3, a8, 0
1:  mov     a10, a3; movi a11, 1000000; call8 xt_ui_divmod32
    mov     a3, a11
    movi    a4, 6
2:  mov     a10, a3; movi a11, 10; call8 xt_ui_divmod32
    mov     a3, a10
    addi    a11, a11, '0'; addi a4, a4, -1
    mov     a5, a4; movi a8, 3; bltu a4, a8, 3f; addi a5, a4, 1
3:  add     a5, a2, a5; s8i a11, a5, 0
    bnez    a4, 2b
    movi    a8, ' '; s8i a8, a2, 3
    movi    a8, 0;   s8i a8, a2, 7
    addi    a2, a2, 7
    retw.n
    .size _fmt_ble_pin6, .-_fmt_ble_pin6

    .align 4
    .type _fmt_volts, @function
_fmt_volts:
    entry   sp, 32
    bnez    a3, 1f
    movi    a8, 0; s8i a8, a2, 0; retw.n
1:  addi    a10, a3, 5; movi a11, 10; call8 xt_ui_divmod32
    movi    a11, 100; call8 xt_ui_divmod32
    mov     a5, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    mov     a2, a10
    movi    a8, '.'; s8i a8, a2, 0; addi a10, a2, 1; mov a11, a5; call8 _fmt_2d
    mov     a2, a10
    beqz    a4, 2f
    movi    a8, ' '; s8i a8, a2, 0; addi a2, a2, 1
2:  mov     a10, a2; movi a11, .Ls_v_cyr; call8 _fmt_cstr
    mov     a2, a10
    retw.n
    .size _fmt_volts, .-_fmt_volts

    .align 4
    .type _fmt_udeg, @function
_fmt_udeg:
    entry   sp, 32
    bgez    a3, 1f
    movi    a8, '-'; s8i a8, a2, 0; addi a2, a2, 1; neg a3, a3
1:  mov     a10, a3; movi a11, 1000000; call8 xt_ui_divmod32
    mov     a4, a10
    mov     a10, a11; movi a11, 10; call8 xt_ui_divmod32
    mov     a5, a10
    mov     a10, a2; mov a11, a4; call8 _fmt_u32_p
    mov     a2, a10
    movi    a8, '.'; s8i a8, a2, 0; addi a2, a2, 1
    movi    a6, 10000; movi a7, 5
2:  mov     a10, a5; mov a11, a6; call8 xt_ui_divmod32
    mov     a5, a11
    addi    a10, a10, '0'; s8i a10, a2, 0; addi a2, a2, 1
    mov     a10, a6; movi a11, 10; call8 xt_ui_divmod32
    mov     a6, a10
    addi    a7, a7, -1; bnez a7, 2b
    movi    a8, 0; s8i a8, a2, 0
    retw.n
    .size _fmt_udeg, .-_fmt_udeg

    .align 4
    .type _fmt_uptime, @function
_fmt_uptime:
    entry   sp, 32
    mov     a10, a3; movi a11, 60000; call8 xt_ui_divmod32
    mov     a4, a10
    movi    a8, 60; bgeu a4, a8, 1f
    mov     a10, a2; mov a11, a4; call8 _fmt_u32_p
    movi    a11, .Ls_m_cyr; call8 _fmt_cstr
    mov     a2, a10; retw.n
1:  movi    a8, 1440; bgeu a4, a8, 2f
    mov     a10, a4; movi a11, 60; call8 xt_ui_divmod32
    mov     a5, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    movi    a11, .Ls_h_sp_cyr; call8 _fmt_cstr
    mov     a11, a5; call8 _fmt_u32_p
    movi    a11, .Ls_m_cyr; call8 _fmt_cstr
    mov     a2, a10; retw.n
2:  mov     a10, a4; movi a11, 1440; call8 xt_ui_divmod32
    mov     a4, a10; mov a10, a11; movi a11, 60; call8 xt_ui_divmod32
    mov     a5, a10
    mov     a10, a2; mov a11, a4; call8 _fmt_u32_p
    movi    a11, .Ls_d_sp_cyr; call8 _fmt_cstr
    mov     a11, a5; call8 _fmt_u32_p
    movi    a11, .Ls_h_cyr; call8 _fmt_cstr
    mov     a2, a10; retw.n
    .size _fmt_uptime, .-_fmt_uptime

    .align 4
    .type _fmt_hex, @function
_fmt_hex:
    entry   sp, 32
    movi    a8, .Lhex_chars
1:  beqz    a4, 2f
    l8ui    a9, a3, 0; addi a3, a3, 1
    srli    a10, a9, 4; add a10, a8, a10; l8ui a10, a10, 0; s8i a10, a2, 0
    extui   a10, a9, 0, 4; add a10, a8, a10; l8ui a10, a10, 0; s8i a10, a2, 1
    addi    a2, a2, 2; addi a4, a4, -1; j 1b
2:  movi    a9, 0; s8i a9, a2, 0
    retw.n
    .size _fmt_hex, .-_fmt_hex

    .align 4
    .type _fmt_snr_q4, @function
_fmt_snr_q4:
    entry   sp, 32
    slli    a3, a3, 24; srai a3, a3, 24
    beqz    a3, 2f
    bltz    a3, 1f
    movi    a8, '+'; s8i a8, a2, 0; addi a2, a2, 1; j 2f
1:  movi    a8, '-'; s8i a8, a2, 0; addi a2, a2, 1; neg a3, a3
2:  movi    a8, 10; mull a3, a3, a8; srli a10, a3, 2; movi a11, 10; call8 xt_ui_divmod32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    mov     a2, a10
    movi    a8, '.'; s8i a8, a2, 0; addi a4, a4, '0'; s8i a4, a2, 1
    movi    a8, 0;   s8i a8, a2, 2; addi a2, a2, 2
    retw.n
    .size _fmt_snr_q4, .-_fmt_snr_q4

    .align 4
    .type _fmt_permille_pct, @function
_fmt_permille_pct:
    entry   sp, 32
    mov     a10, a3; movi a11, 10; call8 xt_ui_divmod32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    mov     a2, a10
    movi    a8, '.'; s8i a8, a2, 0; addi a4, a4, '0'; s8i a4, a2, 1
    movi    a8, '%'; s8i a8, a2, 2; movi a8, 0; s8i a8, a2, 3; addi a2, a2, 3
    retw.n
    .size _fmt_permille_pct, .-_fmt_permille_pct

    .align 4
    .type _fmt_msg_ts, @function
_fmt_msg_ts:
    entry   sp, 32
    beqz    a4, .Lfts_e
    l32i    a5, a3, NODE_OFF_RTC_SEC
    beqz    a5, .Lfts_e
    bltu    a5, a4, .Lfts_e
    sub     a5, a5, a4
    movi    a8, 60; bgeu a5, a8, 1f
    mov     a10, a2; movi a11, .Ls_lt1m; call8 _fmt_cstr; mov a2, a10; retw.n
1:  movi    a8, 3600; bgeu a5, a8, 2f
    mov     a10, a5; movi a11, 60; call8 xt_ui_divmod32
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    movi    a11, .Ls_m_cyr; call8 _fmt_cstr; mov a2, a10; retw.n
2:  movi    a8, 86400; bgeu a5, a8, 3f
    mov     a10, a5; movi a11, 3600; call8 xt_ui_divmod32
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    movi    a11, .Ls_h_cyr; call8 _fmt_cstr; mov a2, a10; retw.n
3:  mov     a10, a5; movi a11, 86400; call8 xt_ui_divmod32
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    movi    a11, .Ls_d_cyr; call8 _fmt_cstr; mov a2, a10; retw.n
.Lfts_e:
    movi    a8, 0; s8i a8, a2, 0; retw.n
    .size _fmt_msg_ts, .-_fmt_msg_ts

    .align 4
    .type _ui_get_msg, @function
_ui_get_msg:
    entry   sp, 32
    movi    a8, g_ui_msg_count
    movi    a9, g_ui_msg_ring
    beqz    a8, .Lugm_fb; beqz a9, .Lugm_fb
    l32i    a6, a8, 0; beqz a6, .Lugm_fb
    mov     a7, a6; movi a8, UI_MSG_RING_CAP; bltu a7, a8, 1f; mov a7, a8
1:  bgeu    a2, a7, .Lugm_no
    addi    a8, a6, -1; sub a8, a8, a2; extui a8, a8, 0, 2
    movi    a6, UI_MSG_STRIDE; mull a8, a8, a6; add a9, a9, a8
    l8ui    a6, a9, UI_MSG_OFF_TEXT; beqz a6, .Lugm_no
    l32i    a6, a9, UI_MSG_OFF_TS; s32i a6, a5, 0
    addi    a6, a9, UI_MSG_OFF_FROM; s32i a6, a3, 0
    addi    a6, a9, UI_MSG_OFF_TEXT; s32i a6, a4, 0
    mov     a2, a7; retw.n
.Lugm_fb:
    bnez    a2, .Lugm_no
    movi    a9, g_last_msg_text; beqz a9, .Lugm_no
    l8ui    a6, a9, 0; beqz a6, .Lugm_no
    s32i    a9, a4, 0
    movi    a8, g_last_msg_from; bnez a8, 2f; movi a8, .Ls_empty
2:  s32i    a8, a3, 0
    movi    a6, 0; movi a8, g_last_msg_ts; beqz a8, 3f; l32i a6, a8, 0
3:  s32i    a6, a5, 0
    movi    a2, 1; retw.n
.Lugm_no:
    movi    a2, 0; retw.n
    .size _ui_get_msg, .-_ui_get_msg

    .align 4
    .type _fmt_nbr_entry, @function
_fmt_nbr_entry:
    entry   sp, 32
    movi    a8, NEIGHBOR_STRIDE; mull a8, a3, a8
    addi    a9, a2, NODE_OFF_NEIGHBORS; add a7, a9, a8
    movi    a8, 0

    movi    a9, g_comp_contact_cnt
    movi    a10, g_comp_contacts
    beqz    a9, .Lfne_rv; beqz a10, .Lfne_rv
    l32i    a9, a9, 0; movi a11, 128; bltu a9, a11, 1f; mov a9, a11
1:  movi    a11, 0
2:  bgeu    a11, a9, .Lfne_rv
    l32i    a12, a10, 0; l32i a13, a7, 0; bne a12, a13, 3f
    l32i    a12, a10, 4; l32i a13, a7, 4; bne a12, a13, 3f
    l8ui    a12, a10, 32; beqz a12, 3f
    addi    a8, a10, 32; j .Lfne_l
3:  addi    a10, a10, COMP_CONT_STRIDE_UI; addi a11, a11, 1; j 2b

.Lfne_rv:
    l8ui    a9, a7, 40; beqz a9, .Lfne_l; addi a8, a7, 40
.Lfne_l:
    beqz    a8, .Lfne_hx
    mov     a10, a4; mov a11, a8
    movi    a12, 14; beqz a6, 4f; movi a12, 18
4:  call8   _fmt_utf8_trunc
    beqz    a6, .Lfne_r
    sub     a9, a10, a4; movi a11, 11; bgeu a9, a11, .Lfne_r
    movi    a11, .Ls_dot_id; call8 _fmt_cstr
    mov     a11, a7; movi a12, 2; call8 _fmt_hex
    j       .Lfne_r
.Lfne_hx:
    mov     a10, a4; movi a11, .Ls_id_pfx; call8 _fmt_cstr
    mov     a11, a7; movi a12, 2; call8 _fmt_hex
.Lfne_r:
    mov     a10, a5
    beqz    a6, .Lfne_rc
    l8ui    a11, a7, 38; call8 _fmt_u32_p
    movi    a11, .Ls_hop_dot; call8 _fmt_cstr
.Lfne_rc:
    l8ui    a11, a7, 36; slli a11, a11, 24; srai a11, a11, 24
    call8   _fmt_snr_q4
    movi    a11, .Ls_db_sp; call8 _fmt_cstr
    retw.n
    .size _fmt_nbr_entry, .-_fmt_nbr_entry

    .align 4
    .type _fmt_noise, @function
_fmt_noise:
    entry   sp, 32
    mov     a10, a2; movi a11, .Ls_shum_sp; call8 _fmt_cstr
    mov     a2, a10
    movi    a11, 0; movi a8, g_ui_noise_dbm; beqz a8, 1f
    l16ui   a11, a8, 0; slli a11, a11, 16; srai a11, a11, 16
1:  bnez    a11, 2f
    mov     a10, a2; movi a11, .Ls_dash2; call8 _fmt_cstr; mov a2, a10; j 3f
2:  mov     a10, a2; call8 _fmt_i32_p; mov a2, a10
3:  beqz    a3, 4f
    mov     a10, a2; movi a11, .Ls_sp_dbm; call8 _fmt_cstr; mov a2, a10
4:  retw.n
    .size _fmt_noise, .-_fmt_noise

    .align 4
    .type _fmt_rssi_lbl, @function
_fmt_rssi_lbl:
    entry   sp, 32
    movi    a5, 0; movi a8, g_ui_last_rssi; beqz a8, 1f
    l16ui   a5, a8, 0; slli a5, a5, 16; srai a5, a5, 16
1:  bnez    a5, 2f
    l32i    a8, a3, NODE_OFF_NEIGHBOR_COUNT; beqz a8, .Lfrl_nr
    addi    a8, a3, NODE_OFF_NEIGHBORS; l8ui a5, a8, 37; beqz a5, .Lfrl_nr
    neg     a5, a5
2:  mov     a10, a2
    movi    a11, .Ls_rssi_nosp; beqz a4, 3f; movi a11, .Ls_rssi_sp
3:  call8   _fmt_cstr
    mov     a11, a5; call8 _fmt_i32_p
    movi    a11, .Ls_sp_rxtx; beqz a4, 4f; movi a11, .Ls_dot_rxtx
4:  call8   _fmt_cstr; mov a2, a10; retw.n
.Lfrl_nr:
    mov     a10, a2; movi a11, .Ls_rx_sl_tx; call8 _fmt_cstr; mov a2, a10; retw.n
    .size _fmt_rssi_lbl, .-_fmt_rssi_lbl

    .align 4
    .type _fmt_airtime_val, @function
_fmt_airtime_val:
    entry   sp, 32
    movi    a11, 0; movi a8, g_ui_air_tx_permille; beqz a8, 1f; l16ui a11, a8, 0
1:  mov     a10, a2; call8 _fmt_permille_pct
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    movi    a11, 0; movi a8, g_ui_air_rx_permille; beqz a8, 2f; l16ui a11, a8, 0
2:  call8   _fmt_permille_pct; mov a2, a10; retw.n
    .size _fmt_airtime_val, .-_fmt_airtime_val

    .align 4
    .type _fmt_powersave_val, @function
_fmt_powersave_val:
    entry   sp, 32
    l16ui   a8, a3, NODE_OFF_FLAGS; extui a8, a8, 1, 1; bnez a8, 1f
    mov     a10, a2; movi a11, .Ls_off_ru; call8 _fmt_cstr; mov a2, a10; retw.n
1:  movi    a4, 0; movi a8, g_ui_sleep_pct; beqz a8, 2f; l8ui a4, a8, 0
2:  bnez    a4, 3f
    mov     a10, a2; movi a11, .Ls_on_ru; call8 _fmt_cstr; mov a2, a10; retw.n
3:  mov     a10, a2; movi a11, .Ls_son_sp; call8 _fmt_cstr
    mov     a11, a4; call8 _fmt_u32_p
    movi    a11, '%'; call8 _fmt_chr; mov a2, a10; retw.n
    .size _fmt_powersave_val, .-_fmt_powersave_val

    .align 4
    .type _fmt_duty_val, @function
_fmt_duty_val:
    entry   sp, 32
    movi    a11, 0; movi a8, g_ui_duty_pct; beqz a8, 1f; l8ui a11, a8, 0
1:  bnez    a11, 2f
    mov     a10, a2; movi a11, .Ls_off_ru; call8 _fmt_cstr; mov a2, a10; retw.n
2:  mov     a10, a2; call8 _fmt_u32_p; movi a11, '%'; call8 _fmt_chr; mov a2, a10; retw.n
    .size _fmt_duty_val, .-_fmt_duty_val

    .align 4
    .type _ui_gps_info, @function
_ui_gps_info:
    entry   sp, 32
    movi    a4, 0; movi a8, g_ui_gps_valid; beqz a8, 1f; l8ui a4, a8, 0
1:  movi    a9, 0xFF; bne a4, a9, 2f
    mov     a10, a3; movi a11, .Ls_gps_off; call8 _fmt_cstr; movi a2, 2; retw.n
2:  l32i    a8, a2, NODE_OFF_LAT; l32i a9, a2, NODE_OFF_LON
    or      a8, a8, a9; or a8, a8, a4; bnez a8, 3f
    mov     a10, a3; movi a11, .Ls_gps_search; call8 _fmt_cstr; movi a2, 0; retw.n
3:  movi    a11, 0; movi a8, g_ui_gps_sats; beqz a8, 4f; l8ui a11, a8, 0
4:  beqz    a11, 5f
    mov     a10, a3; call8 _fmt_u32_p; movi a11, .Ls_sats_3d; call8 _fmt_cstr; movi a2, 1; retw.n
5:  mov     a10, a3; movi a11, .Ls_fix_3d; call8 _fmt_cstr; movi a2, 1; retw.n
    .size _ui_gps_info, .-_ui_gps_info

    .align 4
    .type _ui_ota_info, @function
_ui_ota_info:
    entry   sp, 32
    movi    a6, 0; movi a8, g_ui_ota_done;  beqz a8, 1f; l32i a6, a8, 0
1:  movi    a7, 0; movi a8, g_ui_ota_total; beqz a8, 2f; l32i a7, a8, 0
2:  bnez    a2, 3f
    beqz    a7, 3f; movi a2, OTA_UI_RECEIVING
3:  movi    a8, OTA_UI_VERIFYING; beq a2, a8, 4f
    movi    a8, OTA_UI_READY;     bne a2, a8, 5f
4:  bnez    a6, 5f; mov a6, a7
5:  beqz    a7, 6f; bltu a6, a7, 6f; mov a6, a7
6:  s32i    a6, a3, 0; s32i a7, a4, 0
    movi    a8, g_ui_ota_ver; beqz a8, 7f
    l8ui    a9, a8, 0; bnez a9, 8f
7:  movi    a8, .Ls_omcasm
8:  s32i    a8, a5, 0
    movi    a8, OTA_UI_RECEIVING; beq a2, a8, 10f
    movi    a8, OTA_UI_VERIFYING; beq a2, a8, 11f
    movi    a8, OTA_UI_READY;     beq a2, a8, 12f
    movi    a8, OTA_UI_ERROR;     beq a2, a8, 13f
    movi    a2, .Ls_ota_idle; retw.n
10: movi    a2, .Ls_ota_rcv; retw.n
11: movi    a2, .Ls_ota_vfy; retw.n
12: movi    a2, .Ls_ota_rdy; retw.n
13: movi    a2, .Ls_ota_err; retw.n
    .size _ui_ota_info, .-_ui_ota_info

    .align 4
    .type _fmt_ota_right, @function
_fmt_ota_right:
    entry   sp, 32
    movi    a8, OTA_UI_ERROR; bne a3, a8, 1f
    movi    a6, 0; movi a8, g_ui_ota_err; beqz a8, 2f; l32i a6, a8, 0
2:  beqz    a6, 3f
    mov     a10, a2; movi a11, .Ls_err_hash; call8 _fmt_cstr
    mov     a11, a6; call8 _fmt_u32_p; mov a2, a10; retw.n
3:  mov     a10, a2; movi a11, .Ls_sboy; call8 _fmt_cstr; mov a2, a10; retw.n
1:  movi    a11, 0; beqz a5, 4f
    mov     a10, a4; movi a11, 100; mov a12, a5; call8 xt_mul_div32
    mov     a11, a10; movi a8, 100; bltu a11, a8, 4f; mov a11, a8
4:  mov     a10, a2; call8 _fmt_u32_p
    movi    a11, '%'; call8 _fmt_chr; mov a2, a10; retw.n
    .size _fmt_ota_right, .-_fmt_ota_right

/* ----------------------------------------------------------------------------
 * Graphical Icons & Widgets (stack-saved loop counters across call8!)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type _ui_isqrt, @function
_ui_isqrt:
    entry   sp, 32
    movi    a3, 0
    movi    a4, (1 << 14)
1:  bltu    a2, a4, 11f; j 2f
11: srli    a4, a4, 2; j 1b
2:  beqz    a4, 4f
    add     a5, a3, a4
    bltu    a2, a5, 3f
    sub     a2, a2, a5; srli a3, a3, 1; add a3, a3, a4; j 5f
3:  srli    a3, a3, 1
5:  srli    a4, a4, 2; j 2b
4:  mov     a2, a3
    retw.n
    .size _ui_isqrt, .-_ui_isqrt

    .align 4
    .type _cv_icon_ble, @function
_cv_icon_ble:
    entry   sp, 48                      /* [0]=col, [4]=row, [16..47]=spill */
    l16ui   a6, a2, CV_FG; l16ui a7, a2, CV_BG
    l8ui    a8, a2, CV_MODE; movi a9, 1; bltu a8, a9, 1f; movi a9, 3; bgeu a8, a9, 1f
    movi    a6, COL_TFT_BLE; movi a7, COL_TFT_FG
1:  bnez    a5, .Lble_bg
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, 7; movi a14, 9; mov a15, a6; call8 _cv_round_fill
    movi    a5, .Lglyph_ble_5x7
    movi    a8, 0; s32i a8, sp, 0
2:  movi    a9, 0; s32i a9, sp, 4
3:  l32i    a8, sp, 0; l32i a9, sp, 4
    add     a10, a5, a8; l8ui a10, a10, 0
    ssr     a9; srl a10, a10; extui a10, a10, 0, 1; beqz a10, 4f
    mov     a10, a2; addi a11, a3, 1; add a11, a11, a8; addi a12, a4, 1; add a12, a12, a9; mov a13, a7; call8 _cv_pset
4:  l32i    a9, sp, 4; addi a9, a9, 1; s32i a9, sp, 4
    movi    a10, 7; bltu a9, a10, 3b
    l32i    a8, sp, 0; addi a8, a8, 1; s32i a8, sp, 0
    movi    a10, 5; bltu a8, a10, 2b
    retw.n
.Lble_bg:
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, 14; movi a14, 16; mov a15, a6; call8 _cv_round_fill
    l8ui    a6, a2, CV_SCALE; movi a9, 2; s8i a9, a2, CV_SCALE
    mov     a10, a2; addi a11, a3, 2; addi a12, a4, 1; movi a13, .Lglyph_ble_5x7; mov a14, a7; call8 _cv_draw_glyph
    s8i     a6, a2, CV_SCALE
    retw.n
    .size _cv_icon_ble, .-_cv_icon_ble

    .align 4
    .type _cv_icon_env, @function
_cv_icon_env:
    entry   sp, 48                      /* [0]=dy, [4]=steps, [8]=dx, [16..47]=spill */
    beqz    a7, .Lenv_em
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6; l16ui a15, a2, CV_ACC; call8 _cv_round_fill
    l16ui   a7, a2, CV_BG
    l8ui    a8, a2, CV_MODE; movi a9, 1; bltu a8, a9, .Lenv_fl; movi a9, 3; bgeu a8, a9, .Lenv_fl
    movi    a7, COL_TFT_DARKTXT; j .Lenv_fl
.Lenv_em:
    l16ui   a7, a2, CV_FG
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6; mov a15, a7; call8 _cv_stroke_round
.Lenv_fl:
    srli    a6, a6, 1
    srli    a5, a5, 1
    addi    a8, a5, -2
    movi    a9, 2; blt a8, a9, .Lenv_dn
    s32i    a8, sp, 4                   /* steps */
    movi    a9, 0; s32i a9, sp, 8       /* dx */
1:  l32i    a8, sp, 4; l32i a9, sp, 8
    bltu    a8, a9, .Lenv_dn
    mull    a10, a9, a6; mov a11, a8; call8 xt_ui_divmod32
    s32i    a10, sp, 0
    l32i    a9, sp, 8
    mov     a12, a10; add a12, a12, a4; addi a12, a12, 2
    addi    a11, a3, 2; add a11, a11, a9; mov a10, a2; mov a13, a7; call8 _cv_pset
    movi    a10, 14; bltu a5, a10, 2f
    l32i    a12, sp, 0; l32i a9, sp, 8
    add     a12, a12, a4; addi a12, a12, 3
    addi    a11, a3, 2; add a11, a11, a9; mov a10, a2; mov a13, a7; call8 _cv_pset
2:  l32i    a12, sp, 0; l32i a9, sp, 8
    add     a12, a12, a4; addi a12, a12, 2
    slli    a11, a5, 1; add a11, a3, a11; addi a11, a11, -3; sub a11, a11, a9
    mov     a10, a2; mov a13, a7; call8 _cv_pset
    movi    a10, 14; bltu a5, a10, 3f
    l32i    a12, sp, 0; l32i a9, sp, 8
    add     a12, a12, a4; addi a12, a12, 3
    slli    a11, a5, 1; add a11, a3, a11; addi a11, a11, -3; sub a11, a11, a9
    mov     a10, a2; mov a13, a7; call8 _cv_pset
3:  l32i    a9, sp, 8; addi a9, a9, 1; s32i a9, sp, 8; j 1b
.Lenv_dn:
    retw.n
    .size _cv_icon_env, .-_cv_icon_env

    .align 4
    .type _cv_icon_beacon, @function
_cv_icon_beacon:
    /* [0]=rr, [4]=half_dy, [8]=dx, [12]=mast_w, [16]=ring_idx, [20]=dy, [32..63]=spill */
    entry   sp, 64
    l16ui   a7, a2, CV_ACC
    movi    a8, 1; movi a9, 14; bltu a5, a9, 1f; movi a8, 2
1:  s32i    a8, sp, 12
    srli    a9, a8, 1; sub a11, a3, a9; mov a10, a2; mov a12, a4; mov a13, a8; addi a14, a5, 1; mov a15, a7; call8 _cv_fill_rect
    movi    a13, 3; movi a9, 14; bltu a5, a9, 2f; movi a13, 5
2:  srli    a9, a13, 1; sub a11, a3, a9; sub a12, a4, a9; mov a10, a2; mov a14, a13; mov a15, a7; call8 _cv_fill_rect
    mov     a10, a5; movi a11, 3; call8 xt_ui_divmod32
    movi    a9, 3; bgeu a10, a9, 3f; mov a10, a9
3:  l32i    a14, sp, 12
    slli    a13, a10, 1; addi a13, a13, 1; sub a11, a3, a10; add a12, a4, a5; mov a10, a2; mov a15, a7; call8 _cv_fill_rect

    l16ui   a7, a2, CV_FG
    movi    a8, 0; s32i a8, sp, 16
.Lbc_rg:
    l32i    a8, sp, 16
    movi    a9, 2; beqz a6, 4f; movi a9, 3
4:  bgeu    a8, a9, .Lbc_dn
    movi    a9, 32; mull a9, a8, a9; addi a9, a9, 50; mull a10, a5, a9; movi a11, 100; call8 xt_ui_divmod32
    movi    a9, 3; bgeu a10, a9, 5f; mov a10, a9
5:  s32i    a10, sp, 0
    movi    a9, 58; mull a10, a10, a9; movi a11, 100; call8 xt_ui_divmod32
    s32i    a10, sp, 4
    neg     a9, a10; s32i a9, sp, 20
.Lbc_dy:
    l32i    a9, sp, 20; l32i a10, sp, 4; blt a10, a9, .Lbc_nrg
    l32i    a10, sp, 0; mull a10, a10, a10; mull a11, a9, a9; sub a10, a10, a11
    bgez    a10, 6f; movi a10, 0
6:  call8   _ui_isqrt
    s32i    a10, sp, 8
    l32i    a9, sp, 20
    sub     a11, a3, a10; add a12, a4, a9; mov a10, a2; mov a13, a7; call8 _cv_pset
    l32i    a11, sp, 8; l32i a9, sp, 20
    add     a11, a3, a11; add a12, a4, a9; mov a10, a2; mov a13, a7; call8 _cv_pset
    l32i    a9, sp, 20; addi a9, a9, 1; s32i a9, sp, 20; j .Lbc_dy
.Lbc_nrg:
    l32i    a8, sp, 16; addi a8, a8, 1; s32i a8, sp, 16; j .Lbc_rg
.Lbc_dn:
    retw.n
    .size _cv_icon_beacon, .-_cv_icon_beacon

    .align 4
    .type _cv_sat, @function
_cv_sat:
    entry   sp, 48                      /* [0]=dx, [4]=i, [16..47]=spill */
    l16ui   a15, a2, CV_ACC; movi a13, 3; movi a8, 14; bltu a5, a8, 1f; movi a13, 4
1:  addi    a11, a3, 1; add a12, a4, a5; sub a12, a12, a13; addi a12, a12, -1; mov a14, a13; mov a10, a2; call8 _cv_fill_rect
    l16ui   a6, a2, CV_FG; srli a7, a5, 1; movi a8, 4; bgeu a7, a8, 2f; mov a7, a8
2:  movi    a8, 0; s32i a8, sp, 4
3:  l32i    a8, sp, 4; bltu a7, a8, 4f
    mull    a10, a7, a7; mull a11, a8, a8; sub a10, a10, a11; call8 _ui_isqrt; s32i a10, sp, 0
    l32i    a8, sp, 4
    add     a12, a4, a5; addi a12, a12, -3; sub a12, a12, a10
    addi    a11, a3, 2; add a11, a11, a8; mov a10, a2; mov a13, a6; call8 _cv_pset
    l32i    a11, sp, 0; l32i a8, sp, 4
    addi    a11, a11, 2; add a11, a11, a3
    add     a12, a4, a5; addi a12, a12, -3; sub a12, a12, a8; mov a10, a2; mov a13, a6; call8 _cv_pset
    l32i    a8, sp, 4; addi a8, a8, 1; s32i a8, sp, 4; j 3b
4:  addi    a7, a5, -3; movi a8, 0; s32i a8, sp, 4
5:  l32i    a8, sp, 4; bltu a7, a8, 6f
    mull    a10, a7, a7; mull a11, a8, a8; sub a10, a10, a11; call8 _ui_isqrt; s32i a10, sp, 0
    l32i    a8, sp, 4
    add     a12, a4, a5; addi a12, a12, -3; sub a12, a12, a10
    addi    a11, a3, 2; add a11, a11, a8; mov a10, a2; mov a13, a6; call8 _cv_pset
    l32i    a11, sp, 0; l32i a8, sp, 4
    addi    a11, a11, 2; add a11, a11, a3
    add     a12, a4, a5; addi a12, a12, -3; sub a12, a12, a8; mov a10, a2; mov a13, a6; call8 _cv_pset
    l32i    a8, sp, 4; addi a8, a8, 1; s32i a8, sp, 4; j 5b
6:  retw.n
    .size _cv_sat, .-_cv_sat

    .align 4
    .type _cv_hold_pill, @function
_cv_hold_pill:
    entry   sp, 48                      /* [0]=pad, [4]=fg_in, [16..47]=spill */
    l8ui    a7, a2, CV_SCALE
    mov     a10, a6; mov a11, a7; call8 _cv_utf8_width
    movi    a8, 5; mull a8, a8, a7; s32i a8, sp, 0
    add     a13, a8, a5; add a13, a13, a10; add a13, a13, a8
    l16ui   a9, a2, CV_W; sub a9, a9, a3; blt a13, a9, 1f; mov a13, a9
1:  l16ui   a15, a2, CV_FG; l16ui a9, a2, CV_BG
    l8ui    a10, a2, CV_MODE; movi a11, 1; bltu a10, a11, 2f; movi a11, 3; bgeu a10, a11, 2f
    l16ui   a15, a2, CV_ACC; movi a9, COL_TFT_DARKTXT
2:  s32i    a9, sp, 4
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a14, a5; call8 _cv_round_fill

    l32i    a8, sp, 0; l32i a9, sp, 4
    addi    a13, a5, -4; movi a10, 5; bgeu a13, a10, 3f; mov a13, a10
3:  add     a11, a3, a8; sub a12, a5, a13; srli a12, a12, 1; add a12, a4, a12
    mov     a10, a2; mov a14, a13; mov a15, a9; call8 _cv_stroke_round

    l32i    a8, sp, 0; l32i a9, sp, 4
    movi    a13, 3; movi a10, 16; bgeu a5, a10, 4f; movi a13, 1
4:  addi    a11, a5, -4; movi a10, 5; bgeu a11, a10, 5f; mov a11, a10
5:  sub     a11, a11, a13; srli a11, a11, 1; add a11, a11, a3; add a11, a11, a8
    sub     a12, a5, a13; srli a12, a12, 1; add a12, a4, a12
    mov     a10, a2; mov a14, a13; mov a15, a9; call8 _cv_fill_rect

    l32i    a8, sp, 0; l32i a9, sp, 4
    movi    a10, 7; mull a10, a10, a7; sub a12, a5, a10; srli a12, a12, 1; add a12, a4, a12
    add     a11, a3, a8; add a11, a11, a5
    mov     a10, a2; mov a13, a6; mov a14, a9; call8 _cv_text_col
    retw.n
    .size _cv_hold_pill, .-_cv_hold_pill

    .align 4
    .type _cv_progress, @function
_cv_progress:
    entry   sp, 48                      /* [0]=w, [4]=h, [16..47]=spill */
    extui   a8, a5, 0, 16; s32i a8, sp, 0
    srli    a9, a5, 16;    s32i a9, sp, 4
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a8; mov a14, a9; l16ui a15, a2, CV_FG
    call8   _cv_stroke_round
    beqz    a7, .Lpg_dn
    bltu    a6, a7, 1f; mov a6, a7
1:  l32i    a8, sp, 0
    addi    a11, a8, -6; movi a10, 2; blt a11, a10, .Lpg_dn
    mov     a10, a6; mov a12, a7; call8 xt_mul_div32
    beqz    a10, .Lpg_dn
    mov     a13, a10
    l32i    a9, sp, 4
    addi    a14, a9, -6; movi a10, 2; bge a14, a10, 2f; mov a14, a10
2:  mov     a10, a2; addi a11, a3, 3; addi a12, a4, 3; l16ui a15, a2, CV_ACC
    call8   _cv_fill_rect
.Lpg_dn:
    retw.n
    .size _cv_progress, .-_cv_progress

    .align 4
    .type _cv_dots, @function
_cv_dots:
    entry   sp, 48                      /* [0]=x_cur, [4]=i, [16..47]=spill */
    movi    a8, 2; bltu a5, a8, .Ldt_dn
    movi    a6, 8; movi a7, 3
    l16ui   a8, a2, CV_W; movi a9, 180; bltu a8, a9, 1f
    movi    a6, 13; movi a7, 4
1:  addi    a9, a5, -1; mull a9, a9, a6; addi a9, a9, 6; sub a8, a8, a9; srli a8, a8, 1
    s32i    a8, sp, 0
    movi    a9, 0; s32i a9, sp, 4
.Ldt_lp:
    l32i    a8, sp, 0; l32i a9, sp, 4
    bgeu    a9, a5, .Ldt_dn
    bne     a9, a4, .Ldt_in
    movi    a13, 6; movi a10, 13; bltu a6, a10, 2f; movi a13, 9
2:  mov     a10, a2; mov a11, a8; mov a12, a3; mov a14, a7; l16ui a15, a2, CV_ACC; call8 _cv_fill_rect
    j       .Ldt_nx
.Ldt_in:
    movi    a13, 2; movi a10, 13; bltu a6, a10, 3f; movi a13, 3
3:  l16ui   a15, a2, CV_FG
    l8ui    a10, a2, CV_MODE; movi a11, 1; bltu a10, a11, 4f; movi a11, 3; bgeu a10, a11, 4f
    movi    a15, COL_TFT_BAROFF
4:  mov     a10, a2; addi a11, a8, 1; addi a12, a3, 1; mov a14, a13; call8 _cv_fill_rect
.Ldt_nx:
    l32i    a8, sp, 0; add a8, a8, a6; s32i a8, sp, 0
    l32i    a9, sp, 4; addi a9, a9, 1; s32i a9, sp, 4
    j       .Ldt_lp
.Ldt_dn:
    retw.n
    .size _cv_dots, .-_cv_dots

    .align 4
    .type _resolve_title, @function
_resolve_title:
    entry   sp, 32
    movi    a8, UI_PAGE_OTA_PROMPT; bne a4, a8, 1f; movi a2, .Lt_ota_prompt; retw.n
1:  movi    a8, UI_PAGE_BLE_PIN;    bne a4, a8, 2f; movi a2, .Lt_ble_pin; retw.n
2:  movi    a8, UI_PAGE_OTA_STATUS; bne a4, a8, 3f; movi a2, .Lt_ota_status; retw.n
3:  bnez    a4, 4f
    addi    a8, a2, NODE_OFF_NAME; l8ui a9, a8, 0; beqz a9, 4f
    mov     a2, a8; retw.n
4:  beqz    a3, 5f
    movi    a8, UI_COMP_PAGES; bgeu a4, a8, 6f
    movi    a8, .Lui_comp_titles; addx4 a8, a4, a8; l32i a2, a8, 0; retw.n
5:  movi    a8, UI_RPTR_PAGES; bgeu a4, a8, 6f
    movi    a8, .Lui_rptr_titles; addx4 a8, a4, a8; l32i a2, a8, 0; retw.n
6:  movi    a2, .Lt_ota_status; retw.n
    .size _resolve_title, .-_resolve_title

    .align 4
    .type _ui_fmt_home_clock, @function
_ui_fmt_home_clock:
    entry   sp, 32
    movi    a8, g_ts_ctx; beqz a8, 1f
    l8ui    a9, a8, 17; beqz a9, .Lufc_unk
1:  l32i    a4, a3, NODE_OFF_RTC_SEC; bnez a4, .Lufc_kn
.Lufc_unk:
    movi    a8, '-'; s8i a8, a2, 0; s8i a8, a2, 1; s8i a8, a2, 3; s8i a8, a2, 4
    movi    a8, ':'; s8i a8, a2, 2; movi a8, 0; s8i a8, a2, 5
    retw.n
.Lufc_kn:
    mov     a10, a4; movi a11, 86400; call8 xt_ui_divmod32
    mov     a4, a11
    movi    a8, g_comp_tz_sec; beqz a8, 2f
    l32i    a8, a8, 0; movi a9, 86400; add a4, a4, a8
    bgez    a4, 3f; add a4, a4, a9
3:  blt     a4, a9, 2f; sub a4, a4, a9
2:  mov     a10, a4; movi a11, 3600; call8 xt_ui_divmod32
    mov     a5, a10; mov a10, a11; movi a11, 60; call8 xt_ui_divmod32
    mov     a6, a10
    mov     a10, a2; mov a11, a5; call8 _fmt_2d
    movi    a11, ':'; call8 _fmt_chr
    mov     a11, a6; call8 _fmt_2d
    retw.n
    .size _ui_fmt_home_clock, .-_ui_fmt_home_clock

/* ----------------------------------------------------------------------------
 * Public Entrypoints:
 *   mc_ui_render(ui=a2, node=a3, now_ms=a4, fb1024=a5) -> a2 (0/1)
 *   mc_ui_render_surface(ui=a2, node=a3, now_ms=a4, buf=a5, mode_and_band=a6) -> a2
 *   mc_ui_render_last_band(mode=a2, band_y0=a3, band_h=a4, buf=a5) -> a2
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ui_render_last_band
    .type mc_ui_render_last_band, @function
mc_ui_render_last_band:
    entry   sp, 32
    extui   a6, a2, 0, 8
    slli    a8, a3, 8;  or a6, a6, a8
    slli    a8, a4, 20; or a14, a6, a8
    movi    a8, g_ui_last_st;   l32i a10, a8, 0
    movi    a8, g_ui_last_node; l32i a11, a8, 0
    movi    a8, g_ui_last_ms;   l32i a12, a8, 0
    mov     a13, a5
    call8   mc_ui_render_surface
    mov     a2, a10
    retw.n
    .size mc_ui_render_last_band, .-mc_ui_render_last_band

    .align 4
    .global mc_ui_render
    .type mc_ui_render, @function
mc_ui_render:
    entry   sp, 32
    movi    a8, g_ui_last_st;   s32i a2, a8, 0
    movi    a8, g_ui_last_node; s32i a3, a8, 0
    movi    a8, g_ui_last_ms;   s32i a4, a8, 0
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; movi a14, 0
    call8   mc_ui_render_surface
    mov     a2, a10
    retw.n
    .size mc_ui_render, .-mc_ui_render

    .align 4
    .global mc_ui_render_surface
    .type mc_ui_render_surface, @function
mc_ui_render_surface:
    /* Stack frame (192B):
     *   [sp+0..31]    CvCtx (32B) -> a5 = sp
     *   [sp+32..79]   str_buf1 (48B)
     *   [sp+80..127]  str_buf2 (48B)
     *   [sp+128]      ota_state
     *   [sp+132]      msg_from / done_tmp / x0_tmp / max_rows
     *   [sp+136]      msg_text / total_tmp / x1_tmp / row_idx
     *   [sp+140]      msg_ts / ver_ptr
     *   [sp+144]      page_cnt
     *   [sp+148]      batt_mv
     *   [sp+152]      stage_cstr
     *   [sp+160..191] 32B hardware window spill area!
     * Preserved across ALL call8 inside body: a2=ui, a3=node, a4=now_ms, a5=&ctx, a6=page, a7=is_comp!
     */
    entry   sp, 192
    beqz    a2, .Lsrf_dark
    beqz    a3, .Lsrf_dark
    beqz    a5, .Lsrf_dark

    movi    a8, 0; movi a9, g_ui_ota_state; beqz a9, 1f; l8ui a8, a9, 0
1:  s32i    a8, sp, 128

    s32i    a5, sp, CV_BUF
    extui   a7, a6, 0, 8
    s8i     a7, sp, CV_MODE
    movi    a8, 1; s8i a8, sp, CV_SCALE

    movi    a8, 1; beq a7, a8, .Lsrf_m1
    movi    a8, 2; beq a7, a8, .Lsrf_m2
    movi    a8, 3; beq a7, a8, .Lsrf_m3
    movi    a8, 4; beq a7, a8, .Lsrf_m4
    movi    a8, 128; movi a9, 64; movi a10, 0; j .Lsrf_gm
.Lsrf_m1:
    movi    a8, 160; movi a9, 80; movi a10, 320; j .Lsrf_gm
.Lsrf_m2:
    movi    a8, 240; movi a9, 135; movi a10, 480; j .Lsrf_gm
.Lsrf_m3:
    movi    a8, 200; movi a9, 200; movi a10, 25; j .Lsrf_gm
.Lsrf_m4:
    movi    a8, 250; movi a9, 122; movi a10, 32
.Lsrf_gm:
    s16i    a8, sp, CV_W; s16i a8, sp, CV_XMAX; s16i a9, sp, CV_H; s16i a10, sp, CV_STRIDE

    extui   a11, a6, 8, 12
    extui   a12, a6, 20, 12
    bnez    a12, 2f; mov a12, a9
2:  add     a13, a11, a12
    bltu    a13, a9, 3f; mov a13, a9
3:  s16i    a11, sp, CV_BY0; s16i a13, sp, CV_BY1
    sub     a12, a13, a11

    bnez    a7, .Lsrf_cl_l
    mov     a11, a5; movi a12, 256; movi a13, 0
4:  s32i    a13, a11, 0; addi a11, a11, 4; addi a12, a12, -1; bnez a12, 4b
    j       .Lsrf_chk
.Lsrf_cl_l:
    movi    a13, 3; bgeu a7, a13, .Lsrf_cl_e
    mull    a12, a12, a10; mov a11, a5; movi a13, 0; movi a14, 1
5:  blt     a12, a14, .Lsrf_chk; s8i a13, a11, 0; addi a11, a11, 1; addi a12, a12, -1; j 5b
.Lsrf_cl_e:
    mull    a12, a12, a10; mov a11, a5; movi a13, 0xFF; movi a14, 1
6:  blt     a12, a14, .Lsrf_chk; s8i a13, a11, 0; addi a11, a11, 1; addi a12, a12, -1; j 6b

.Lsrf_chk:
    l16ui   a8, a3, NODE_OFF_BATT_MV
    bnez    a8, 61f; l32i a8, a2, UI_OFF_BATT_MV; extui a8, a8, 0, 16
61: s32i    a8, sp, 148

    movi    a8, g_ui_ble_pin_active; beqz a8, 7f
    l32i    a8, a8, 0; bnez a8, .Lsrf_lit
7:  l32i    a8, sp, 128; bnez a8, .Lsrf_lit

    l32i    a8, a2, UI_OFF_MODE
    movi    a9, 2; beq a8, a9, .Lsrf_dark
    movi    a9, 1; bne a8, a9, 8f
    l8ui    a9, a2, UI_OFF_MANOFF_B; bnez a9, .Lsrf_dark
    j       .Lsrf_lit
8:  l32i    a9, a2, UI_OFF_LIT_UNTIL
    beqz    a9, .Lsrf_lit
    bgeu    a4, a9, .Lsrf_dark

.Lsrf_lit:
    mov     a5, sp
    l32i    a6, a2, UI_OFF_PAGE_IDX
    l32i    a8, sp, 128; bnez a8, 9f
    l8ui    a8, a2, UI_OFF_ALERT_B; movi a9, 0xFE; beq a8, a9, 9f
    beqz    a6, 9f
    l32i    a8, a2, UI_OFF_LAST_PRESS
    bltu    a8, a4, 91f; j 9f
91: sub     a8, a4, a8; movi a9, UI_HOME_AFTER_MS
    bltu    a8, a9, 9f
    movi    a6, 0; s32i a6, a2, UI_OFF_PAGE_IDX
9:
    l32i    a8, a2, UI_OFF_ROLE
    bnez    a8, 10f
    l8ui    a8, a3, NODE_OFF_ROLE
10: movi    a7, 0
    movi    a9, MC_ADV_TYPE_CHAT
    bne     a8, a9, 11f; movi a7, 1
11: movi    a8, UI_RPTR_PAGES
    beqz    a7, 12f; movi a8, UI_COMP_PAGES
12: s32i    a8, sp, 144

    movi    a9, g_ui_ble_pin_active; beqz a9, 13f
    l32i    a9, a9, 0; beqz a9, 13f
    movi    a6, UI_PAGE_BLE_PIN; j .Lsrf_pal
13: l32i    a9, sp, 128
    movi    a10, OTA_UI_PROMPT; bne a9, a10, 14f
    movi    a6, UI_PAGE_OTA_PROMPT; j .Lsrf_pal
14: bnez    a9, .Lsrf_fota
    l8ui    a9, a2, UI_OFF_ALERT_B; movi a10, 0xFE; beq a9, a10, .Lsrf_fota
    bltu    a6, a8, .Lsrf_pal; movi a6, 0; j .Lsrf_pal
.Lsrf_fota:
    movi    a6, UI_PAGE_OTA_STATUS

.Lsrf_pal:
    /* Sync Companion unread count from g_ui_msg_count vs g_ui_msg_seen */
    beqz    a7, .Lsrf_pal_go
    movi    a8, g_ui_msg_count; beqz a8, .Lsrf_pal_go
    l32i    a9, a8, 0
    movi    a10, g_ui_msg_seen
    l32i    a11, a10, 0
    bltu    a9, a11, 1f; j 2f
1:  movi    a11, 0
2:  movi    a12, 1; bne a6, a12, 3f; mov a11, a9
3:  s32i    a11, a10, 0
    sub     a9, a9, a11
    movi    a12, 99; bltu a9, a12, 4f; mov a9, a12
4:  s8i     a9, a2, UI_OFF_UNREAD_B
.Lsrf_pal_go:
    l8ui    a8, a5, CV_MODE
    movi    a9, 1; bltu a8, a9, .Lsrf_p1b
    movi    a9, 3; bgeu a8, a9, .Lsrf_p1b

    movi    a9, COL_TFT_FG;     s16i a9, a5, CV_FG
    movi    a9, COL_TFT_BG;     s16i a9, a5, CV_BG
    movi    a9, COL_TFT_DIM;    s16i a9, a5, CV_DIM
    movi    a9, COL_TFT_CARDBG; s16i a9, a5, CV_CARDBG
    movi    a9, COL_TFT_CARDBD; s16i a9, a5, CV_CARDBD
    movi    a9, COL_TFT_RPTR; beqz a7, 15f; movi a9, COL_TFT_COMP
15: movi    a10, UI_PAGE_OTA_STATUS; beq a6, a10, 16f
    movi    a10, UI_PAGE_OTA_PROMPT; bne a6, a10, 17f
16: movi    a9, COL_TFT_AMBER
    l32i    a10, sp, 128; movi a11, OTA_UI_ERROR; bne a10, a11, 17f; movi a9, COL_TFT_RED
17: s16i    a9, a5, CV_ACC

    mov     a10, a5; movi a11, 0; movi a12, 0; l16ui a13, a5, CV_W; l16ui a14, a5, CV_H; movi a15, COL_TFT_BG
    call8   _cv_fill_rect
    j       .Lsrf_rt

.Lsrf_p1b:
    movi    a9, 1; movi a10, 0
    s16i    a9, a5, CV_FG; s16i a10, a5, CV_BG; s16i a9, a5, CV_ACC
    s16i    a9, a5, CV_DIM; s16i a10, a5, CV_CARDBG; s16i a9, a5, CV_CARDBD

.Lsrf_rt:
    l8ui    a8, a5, CV_MODE
    beqz    a8, .Llay_oled128
    movi    a9, 1; beq a8, a9, .Llay_tft160
    j       .Llay_large

/* ============================================================================
 * LAYOUT A: Monochrome OLED 128x64 (mode 0)
 * ============================================================================ */
.Llay_oled128:
    l32i    a8, sp, 148
    beqz    a7, 1f
    movi    a9, UI_PAGE_OTA_STATUS; bgeu a6, a9, 1f
    movi    a11, 120; beqz a8, 11f; movi a11, 90
11: mov     a10, a5; movi a12, 0; movi a13, 0; call8 _cv_icon_ble
1:  l32i    a11, sp, 148; beqz a11, 2f
    addi    a10, sp, 32; movi a12, 0; call8 _fmt_volts
    mov     a10, a5; movi a11, 127; movi a12, 2; addi a13, sp, 32; movi a14, 1; call8 _cv_right_col
2:  mov     a10, a3; mov a11, a7; mov a12, a6; call8 _resolve_title
    mov     a13, a10
    movi    a9, 96; beqz a7, 3f
    movi    a10, UI_PAGE_OTA_STATUS; bgeu a6, a10, 3f; movi a9, 88
3:  l32i    a8, sp, 148; bnez a8, 31f; addi a9, a9, 28
31: s16i    a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 1; movi a12, 2; call8 _cv_text_fg
    movi    a9, 128; s16i a9, a5, CV_XMAX

    mov     a10, a5; movi a11, 0; movi a12, 128; movi a13, 10; movi a14, 1; call8 _cv_hline
    movi    a9, UI_PAGE_OTA_STATUS; bgeu a6, a9, 4f
    slli    a10, a6, 7; l32i a11, sp, 144; call8 xt_ui_divmod32; s32i a10, sp, 132
    addi    a10, a6, 1; slli a10, a10, 7; l32i a11, sp, 144; call8 xt_ui_divmod32
    mov     a12, a10; mov a10, a5; l32i a11, sp, 132; movi a13, 11; movi a14, 1; call8 _cv_hline
4:
    movi    a9, UI_PAGE_OTA_PROMPT; beq a6, a9, .Loled_ota_prompt
    movi    a9, UI_PAGE_BLE_PIN;    beq a6, a9, .Loled_ble_pin
    movi    a9, UI_PAGE_OTA_STATUS; beq a6, a9, .Loled_ota_status
    beqz    a7, .Loled_rptr
    beqz    a6, .Loled_cp0
    movi    a9, 1; beq a6, a9, .Loled_cp1
    movi    a9, 2; beq a6, a9, .Loled_nb
    movi    a9, 3; beq a6, a9, .Loled_radio
    movi    a9, 4; beq a6, a9, .Loled_gps
    j       .Loled_adv

.Loled_cp0:
    movi    a8, g_comp_ui_show_clock; beqz a8, .Loled_cp0_nc
    l8ui    a8, a8, 0; beqz a8, .Loled_cp0_nc
    addi    a10, sp, 32; mov a11, a3; call8 _ui_fmt_home_clock
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 64; movi a12, 17; addi a13, sp, 32; movi a14, 1; call8 _cv_center_col
    movi    a8, 1; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 49; movi a12, 40; movi a13, 12; movi a14, 8; l8ui a15, a2, UI_OFF_UNREAD_B; call8 _cv_icon_env
    addi    a10, sp, 80; l8ui a11, a2, UI_OFF_UNREAD_B; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 66; movi a12, 41; addi a13, sp, 80; call8 _cv_text_fg
    j       .Loled_dots
.Loled_cp0_nc:
    mov     a10, a5; movi a11, 43; movi a12, 27; movi a13, 24; movi a14, 16; l8ui a15, a2, UI_OFF_UNREAD_B; call8 _cv_icon_env
    addi    a10, sp, 32; l8ui a11, a2, UI_OFF_UNREAD_B; call8 _fmt_u32_p
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 75; movi a12, 28; addi a13, sp, 32; call8 _cv_text_fg
    movi    a8, 1; s8i a8, a5, CV_SCALE
    j       .Loled_dots

.Loled_cp1:
    movi    a10, 0; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Loled_msg_emp
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    mov     a10, a5; movi a11, 126; movi a12, 15; addi a13, sp, 80; movi a14, 1; call8 _cv_right_col
    movi    a8, 98; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 2; movi a12, 15; l32i a13, sp, 132; call8 _cv_text_fg
    movi    a8, 128; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 0; movi a12, 27; movi a13, 2; movi a14, 22; movi a15, 1; call8 _cv_fill_rect
    mov     a10, a5; movi a11, 5; movi a12, 27; movi a13, 122; movi a14, (12 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Loled_dots
.Loled_msg_emp:
    mov     a10, a5; movi a11, 55; movi a12, 18; movi a13, 18; movi a14, 12; movi a15, 0; call8 _cv_icon_env
    mov     a10, a5; movi a11, 64; movi a12, 37; movi a13, .Ls_no_msgs; movi a14, 1; call8 _cv_center_col
    j       .Loled_dots

.Loled_nb:
    l32i    a8, a3, NODE_OFF_NEIGHBOR_COUNT; bnez a8, 1f
    mov     a10, a5; movi a11, 64; movi a12, 31; movi a13, .Ls_pusto; movi a14, 1; call8 _cv_center_col
    j       .Loled_dots
1:  movi    a9, 3; bltu a8, a9, 2f; mov a8, a9
2:  s32i    a8, sp, 132; movi a9, 0; s32i a9, sp, 136
3:  l32i    a9, sp, 136; l32i a8, sp, 132; bgeu a9, a8, .Loled_dots
    mov     a10, a3; mov a11, a9; addi a12, sp, 32; addi a13, sp, 80; movi a14, 0; call8 _fmt_nbr_entry
    l32i    a9, sp, 136; movi a13, 12; mull a13, a9, a13; addi a13, a13, 16
    mov     a10, a5; movi a11, 2; movi a12, 126; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    l32i    a9, sp, 136; addi a9, a9, 1; s32i a9, sp, 136; j 3b

.Loled_radio:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz
    movi    a11, .Ls_sp_mhz; call8 _fmt_cstr
    addi    a10, sp, 80; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p
    movi    a11, .Ls_sp_dbm; call8 _fmt_cstr
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 15; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr
    l8ui    a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 27; addi a13, sp, 32; call8 _cv_text_fg

    addi    a10, sp, 32; mov a11, a3; movi a12, 0; call8 _fmt_rssi_lbl
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    movi    a11, '/'; call8 _fmt_chr; l32i a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 39; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Loled_dots

.Loled_gps:
    mov     a10, a5; movi a11, 1; movi a12, 15; movi a13, 10; call8 _cv_sat
    mov     a10, a3; addi a11, sp, 80; call8 _ui_gps_info; s32i a10, sp, 132
    mov     a10, a5; movi a11, 15; movi a12, 17; addi a13, sp, 80; call8 _cv_text_fg
    l32i    a8, sp, 132
    movi    a9, 1; beq a8, a9, 1f
    movi    a9, 2; beq a8, a9, 2f
    mov     a10, a5; movi a11, 1; movi a12, 31; movi a13, .Ls_gps_wait; call8 _cv_text_fg; j 3f
2:  mov     a10, a5; movi a11, 1; movi a12, 31; movi a13, .Ls_gps_pwr_off; call8 _cv_text_fg
    mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, 13; movi a14, .Ls_act_gps_on; call8 _cv_hold_pill
    j       .Lsrf_ok
1:  addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LAT; call8 _fmt_udeg
    movi    a11, ','; call8 _fmt_chr; movi a11, ' '; call8 _fmt_chr
    l32i    a11, a3, NODE_OFF_LON; call8 _fmt_udeg
    mov     a10, a5; movi a11, 1; movi a12, 31; addi a13, sp, 32; call8 _cv_text_fg
3:  mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, 13; movi a14, .Ls_act_gps; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_adv:
    mov     a10, a5; movi a11, 16; movi a12, 25; movi a13, 10; movi a14, 0; call8 _cv_icon_beacon
    mov     a10, a5; movi a11, 34; movi a12, 17; movi a13, .Ls_adv_local; call8 _cv_text_fg
    mov     a10, a5; movi a11, 34; movi a12, 29; movi a13, .Ls_adv_0hop;  call8 _cv_text_fg
    mov     a10, a5; movi a11, 0;  movi a12, 49; movi a13, 13; movi a14, .Ls_act_send; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_rptr:
    beqz    a6, .Loled_rp0
    movi    a9, 1; beq a6, a9, .Loled_nb
    movi    a9, 2; beq a6, a9, .Loled_rp2
    movi    a9, 3; beq a6, a9, .Loled_rp3
    j       .Loled_rp4

.Loled_rp0:
    addi    a10, sp, 80; movi a11, .Ls_id_pfx; call8 _fmt_cstr
    addi    a11, a3, NODE_OFF_PUB_KEY; movi a12, 2; call8 _fmt_hex
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 16; movi a14, .Ls_lbl_id; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_UPTIME_MS; call8 _fmt_uptime
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 29; movi a14, .Ls_lbl_up; addi a15, sp, 80; call8 _cv_kv_row
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 42; movi a14, .Ls_lbl_fw; movi a15, .Ls_fw_passport; call8 _cv_kv_row
    j       .Loled_dots

.Loled_rp2:
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 15; movi a14, .Ls_lbl_rx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 26; movi a14, .Ls_lbl_tx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_FWD_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 37; movi a14, .Ls_lbl_fwd; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_ERR_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 48; movi a14, .Ls_lbl_crc; addi a15, sp, 80; call8 _cv_kv_row
    j       .Loled_dots

.Loled_rp3:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 1; movi a12, 15; addi a13, sp, 32; call8 _cv_text_fg
    addi    a11, a10, 3; movi a9, 1; s8i a9, a5, CV_SCALE
    mov     a10, a5; movi a12, 21; movi a13, .Ls_mhz; call8 _cv_text_fg

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr
    l8ui    a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    mov     a10, a5; movi a11, 1; movi a12, 33; addi a13, sp, 32; call8 _cv_text_fg

    addi    a10, sp, 32; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p
    movi    a11, .Ls_sp_dbm; call8 _fmt_cstr
    addi    a10, sp, 80; movi a11, 1; call8 _fmt_noise
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 45; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Loled_dots

.Loled_rp4:
    addi    a10, sp, 80; mov a11, a3; call8 _fmt_powersave_val
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 16; movi a14, .Ls_lbl_powersave; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; call8 _fmt_duty_val
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 30; movi a14, .Ls_lbl_duty; addi a15, sp, 80; call8 _cv_kv_row
    mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, 13; movi a14, .Ls_act_ble_win; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_prompt:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    movi    a8, 88; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 1; movi a12, 15; l32i a13, sp, 140; call8 _cv_text_fg
    movi    a8, 128; s16i a8, a5, CV_XMAX
    movi    a13, g_ui_ota_src; beqz a13, 1f
    l8ui    a8, a13, 0; beqz a8, 1f
    mov     a10, a5; movi a11, 127; movi a12, 15; movi a14, 1; call8 _cv_right_col
1:  mov     a10, a5; movi a11, 1; movi a12, 28; movi a13, .Ls_ota_cancel_s; call8 _cv_text_fg
    l32i    a11, sp, 136; beqz a11, 2f
    addi    a10, sp, 80; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    mov     a10, a5; movi a11, 127; movi a12, 28; addi a13, sp, 80; movi a14, 1; call8 _cv_right_col
2:  mov     a10, a5; movi a11, 12; movi a12, 44; movi a13, 14; movi a14, .Ls_ota_accept_s; call8 _cv_hold_pill
    j       .Lsrf_ok

.Loled_ota_status:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    s32i    a10, sp, 152
    addi    a10, sp, 80; l32i a11, sp, 128; l32i a12, sp, 132; l32i a13, sp, 136; call8 _fmt_ota_right
    mov     a10, a5; movi a11, 127; movi a12, 15; addi a13, sp, 80; movi a14, 1; call8 _cv_right_col
    movi    a9, 96; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 1; movi a12, 15; l32i a13, sp, 152; call8 _cv_text_fg
    movi    a9, 128; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 0; movi a12, 28; movi a13, (128 | (12 << 16)); l32i a14, sp, 132; l32i a15, sp, 136; call8 _cv_progress
    addi    a10, sp, 32; l32i a11, sp, 132; srli a11, a11, 10; call8 _fmt_u32_p
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    l32i    a11, sp, 136; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    mov     a10, a5; movi a11, 1; movi a12, 127; movi a13, 46; addi a14, sp, 32; l32i a15, sp, 140; call8 _cv_kv_row
    j       .Lsrf_ok

.Loled_ble_pin:
    mov     a10, a5; movi a11, 6; movi a12, 18; movi a13, 1; call8 _cv_icon_ble
    mov     a10, a5; movi a11, 26; movi a12, 17; movi a13, .Ls_ble_enter; call8 _cv_text_fg
    addi    a10, sp, 32; call8 _fmt_ble_pin6
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 26; movi a12, 32; addi a13, sp, 32; call8 _cv_text_fg
    movi    a8, 1; s8i a8, a5, CV_SCALE
    j       .Lsrf_ok

.Loled_dots:
    l32i    a13, sp, 144
    mov     a12, a6; bltu a12, a13, 1f; addi a12, a13, -1
1:  mov     a10, a5; movi a11, 60; call8 _cv_dots
    j       .Lsrf_ok

/* ============================================================================
 * LAYOUT B: Full-Bleed 160x80 RGB565 IPS TFT (mode 1: Heltec T096)
 * ============================================================================ */
.Llay_tft160:
    mov     a10, a5; movi a11, 0; movi a12, 0; movi a13, 160; movi a14, 14; movi a15, COL_TFT_HDR; call8 _cv_fill_rect
    mov     a10, a5; movi a11, 0; movi a12, 160; movi a13, 14; movi a14, COL_TFT_CARDBD; call8 _cv_hline

    movi    a8, UI_PAGE_OTA_STATUS; bgeu a6, a8, 1f
    movi    a9, 160; mull a10, a6, a9; l32i a11, sp, 144; call8 xt_ui_divmod32; s32i a10, sp, 132
    addi    a9, a6, 1; movi a10, 160; mull a10, a9, a10; l32i a11, sp, 144; call8 xt_ui_divmod32; s32i a10, sp, 136; j 2f
1:  movi    a8, 0; s32i a8, sp, 132; movi a9, 160; s32i a9, sp, 136
2:  mov     a10, a5; l32i a11, sp, 132; l32i a12, sp, 136; movi a13, 14; l16ui a14, a5, CV_ACC; call8 _cv_hline
    mov     a10, a5; l32i a11, sp, 132; l32i a12, sp, 136; movi a13, 15; l16ui a14, a5, CV_ACC; call8 _cv_hline

    l32i    a8, sp, 148
    beqz    a7, 3f
    movi    a9, UI_PAGE_OTA_STATUS; bgeu a6, a9, 3f
    movi    a11, 149; beqz a8, 31f; movi a11, 118
31: mov     a10, a5; movi a12, 2; movi a13, 0; call8 _cv_icon_ble
3:  l32i    a11, sp, 148; beqz a11, 4f
    addi    a10, sp, 32; movi a12, 0; call8 _fmt_volts
    mov     a10, a5; movi a11, 156; movi a12, 3; addi a13, sp, 32; l16ui a14, a5, CV_FG; call8 _cv_right_col
4:  mov     a10, a3; mov a11, a7; mov a12, a6; call8 _resolve_title
    mov     a13, a10
    movi    a9, 124; beqz a7, 5f
    movi    a10, UI_PAGE_OTA_STATUS; bgeu a6, a10, 5f; movi a9, 115
5:  l32i    a8, sp, 148; bnez a8, 51f; addi a9, a9, 28
51: s16i    a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 4; movi a12, 3; call8 _cv_text_fg
    movi    a9, 160; s16i a9, a5, CV_XMAX

    movi    a14, 52; movi a9, UI_PAGE_OTA_STATUS; bltu a6, a9, 6f; movi a14, 58
6:  mov     a10, a5; movi a11, 3; movi a12, 18; movi a13, 154; call8 _cv_card

    movi    a9, UI_PAGE_OTA_PROMPT; beq a6, a9, .Lt160_ota_prompt
    movi    a9, UI_PAGE_BLE_PIN;    beq a6, a9, .Lt160_ble_pin
    movi    a9, UI_PAGE_OTA_STATUS; beq a6, a9, .Lt160_ota_status
    beqz    a7, .Lt160_rptr
    beqz    a6, .Lt160_cp0
    movi    a9, 1; beq a6, a9, .Lt160_cp1
    movi    a9, 2; beq a6, a9, .Lt160_nb
    movi    a9, 3; beq a6, a9, .Lt160_radio
    movi    a9, 4; beq a6, a9, .Lt160_gps
    j       .Lt160_adv

.Lt160_cp0:
    addi    a10, sp, 32; mov a11, a3; call8 _ui_fmt_home_clock
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 24; movi a12, 37; addi a13, sp, 32; call8 _cv_text_fg
    movi    a8, 1; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 96; movi a12, 36; movi a13, 24; movi a14, 16; l8ui a15, a2, UI_OFF_UNREAD_B; call8 _cv_icon_env
    addi    a10, sp, 80; l8ui a11, a2, UI_OFF_UNREAD_B; call8 _fmt_u32_p
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 126; movi a12, 37; addi a13, sp, 80; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a8, 1; s8i a8, a5, CV_SCALE
    j       .Lt160_dots

.Lt160_cp1:
    movi    a10, 0; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Lt160_msg_emp
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    mov     a10, a5; movi a11, 150; movi a12, 23; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    movi    a8, 118; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 23; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a8, 160; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 9; movi a12, 36; movi a13, 2; movi a14, 24; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    mov     a10, a5; movi a11, 15; movi a12, 37; movi a13, 136; movi a14, (13 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Lt160_dots
.Lt160_msg_emp:
    mov     a10, a5; movi a11, 69; movi a12, 26; movi a13, 22; movi a14, 14; movi a15, 0; call8 _cv_icon_env
    mov     a10, a5; movi a11, 80; movi a12, 48; movi a13, .Ls_no_msgs; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    j       .Lt160_dots

.Lt160_nb:
    l32i    a8, a3, NODE_OFF_NEIGHBOR_COUNT; bnez a8, 1f
    mov     a10, a5; movi a11, 80; movi a12, 40; movi a13, .Ls_pusto; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    j       .Lt160_dots
1:  movi    a9, 3; bltu a8, a9, 2f; mov a8, a9
2:  s32i    a8, sp, 132; movi a9, 0; s32i a9, sp, 136
3:  l32i    a9, sp, 136; l32i a8, sp, 132; bgeu a9, a8, .Lt160_dots
    mov     a10, a3; mov a11, a9; addi a12, sp, 32; addi a13, sp, 80; movi a14, 1; call8 _fmt_nbr_entry
    l32i    a9, sp, 136; movi a13, 15; mull a13, a9, a13; addi a13, a13, 23
    mov     a10, a5; movi a11, 10; movi a12, 150; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    l32i    a9, sp, 136; addi a9, a9, 1; s32i a9, sp, 136; j 3b

.Lt160_radio:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz; movi a11, .Ls_sp_mhz; call8 _fmt_cstr
    addi    a10, sp, 80; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p; movi a11, .Ls_sp_dbm; call8 _fmt_cstr
    mov     a10, a5; movi a11, 10; movi a12, 23; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    mov     a10, a5; movi a11, 150; movi a12, 23; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    mov     a10, a5; movi a11, 10; movi a12, 38; addi a13, sp, 32; call8 _cv_text_fg

    addi    a10, sp, 32; mov a11, a3; movi a12, 1; call8 _fmt_rssi_lbl
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    movi    a11, '/'; call8 _fmt_chr; l32i a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 53; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Lt160_dots

.Lt160_gps:
    mov     a10, a5; movi a11, 10; movi a12, 23; movi a13, 11; call8 _cv_sat
    mov     a10, a3; addi a11, sp, 80; call8 _ui_gps_info; s32i a10, sp, 132
    mov     a10, a5; movi a11, 26; movi a12, 25; addi a13, sp, 80; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l32i    a8, sp, 132
    movi    a9, 1; beq a8, a9, 1f
    movi    a9, 2; beq a8, a9, 2f
    mov     a10, a5; movi a11, 10; movi a12, 38; movi a13, .Ls_gps_wait; l16ui a14, a5, CV_DIM; call8 _cv_text_col; j 3f
2:  mov     a10, a5; movi a11, 10; movi a12, 38; movi a13, .Ls_gps_pwr_off; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 10; movi a12, 52; movi a13, 13; movi a14, .Ls_act_gps_on; call8 _cv_hold_pill
    j       .Lt160_dots
1:  addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LAT; call8 _fmt_udeg
    movi    a11, ' '; call8 _fmt_chr; l32i a11, a3, NODE_OFF_LON; call8 _fmt_udeg
    mov     a10, a5; movi a11, 10; movi a12, 38; addi a13, sp, 32; call8 _cv_text_fg
3:  mov     a10, a5; movi a11, 10; movi a12, 52; movi a13, 13; movi a14, .Ls_act_gps; call8 _cv_hold_pill
    j       .Lt160_dots

.Lt160_adv:
    movi    a14, 1; xor a14, a7, a14
    mov     a10, a5; movi a11, 26; movi a12, 33; movi a13, 11; call8 _cv_icon_beacon
    mov     a10, a5; movi a11, 48; movi a12, 24; movi a13, .Ls_adv_local; call8 _cv_text_fg
    mov     a10, a5; movi a11, 48; movi a12, 36; movi a13, .Ls_adv_0hop; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 48; movi a12, 51; movi a13, 13; movi a14, .Ls_act_send; call8 _cv_hold_pill
    j       .Lt160_dots

.Lt160_rptr:
    beqz    a6, .Lt160_rp0
    movi    a9, 1; beq a6, a9, .Lt160_nb
    movi    a9, 2; beq a6, a9, .Lt160_rp2
    movi    a9, 3; beq a6, a9, .Lt160_rp3
    j       .Lt160_rp4

.Lt160_rp0:
    mov     a10, a5; movi a11, 10; movi a12, 23; movi a13, .Ls_lbl_id; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    addi    a10, sp, 80; movi a11, .Ls_id_pfx; call8 _fmt_cstr
    addi    a11, a3, NODE_OFF_PUB_KEY; movi a12, 2; call8 _fmt_hex
    mov     a10, a5; movi a11, 150; movi a12, 23; addi a13, sp, 80; l16ui a14, a5, CV_ACC; call8 _cv_right_col
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_UPTIME_MS; call8 _fmt_uptime
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 38; movi a14, .Ls_lbl_up; addi a15, sp, 80; call8 _cv_kv_row
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 53; movi a14, .Ls_lbl_fw; movi a15, .Ls_fw_passport; call8 _cv_kv_row
    j       .Lt160_dots

.Lt160_rp2:
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 10; movi a12, 76; movi a13, 23; movi a14, .Ls_lbl_rx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 84; movi a12, 150; movi a13, 23; movi a14, .Ls_lbl_tx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_FWD_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 10; movi a12, 76; movi a13, 38; movi a14, .Ls_lbl_fwd; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_ERR_COUNT; call8 _fmt_u32_p
    mov     a10, a5; movi a11, 84; movi a12, 150; movi a13, 38; movi a14, .Ls_lbl_crc; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; call8 _fmt_airtime_val
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 53; movi a14, .Ls_lbl_air; addi a15, sp, 80; call8 _cv_kv_row
    j       .Lt160_dots

.Lt160_rp3:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 10; movi a12, 22; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    addi    a11, a10, 4; movi a9, 1; s8i a9, a5, CV_SCALE
    mov     a10, a5; movi a12, 28; movi a13, .Ls_mhz; call8 _cv_text_fg

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    mov     a10, a5; movi a11, 10; movi a12, 40; addi a13, sp, 32; call8 _cv_text_fg

    addi    a10, sp, 32; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p; movi a11, .Ls_sp_dbm; call8 _fmt_cstr
    addi    a10, sp, 80; movi a11, 1; call8 _fmt_noise
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 54; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Lt160_dots

.Lt160_rp4:
    addi    a10, sp, 80; mov a11, a3; call8 _fmt_powersave_val
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 23; movi a14, .Ls_lbl_powersave; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; call8 _fmt_duty_val
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 37; movi a14, .Ls_lbl_duty; addi a15, sp, 80; call8 _cv_kv_row
    mov     a10, a5; movi a11, 10; movi a12, 52; movi a13, 13; movi a14, .Ls_act_ble_win; call8 _cv_hold_pill
    j       .Lt160_dots

.Lt160_ota_prompt:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    addi    a10, sp, 80; movi a8, 0; s8i a8, a10, 0
    movi    a11, g_ui_ota_src; beqz a11, 1f
    l8ui    a8, a11, 0; beqz a8, 1f
    call8   _fmt_cstr
    l32i    a8, sp, 136; beqz a8, 2f
    movi    a11, .Ls_middot_sp; call8 _fmt_cstr
1:  l32i    a11, sp, 136; beqz a11, 2f
    srli    a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
2:  mov     a10, a5; movi a11, 150; movi a12, 23; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    movi    a8, 88; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 23; l32i a13, sp, 140; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a8, 160; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 38; movi a13, .Ls_ota_cancel_s; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 10; movi a12, 54; movi a13, 14; movi a14, .Ls_ota_accept_s; call8 _cv_hold_pill
    j       .Lsrf_ok

.Lt160_ota_status:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    s32i    a10, sp, 152
    addi    a10, sp, 80; l32i a11, sp, 128; l32i a12, sp, 132; l32i a13, sp, 136; call8 _fmt_ota_right
    mov     a10, a5; movi a11, 150; movi a12, 24; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col
    movi    a9, 114; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 24; l32i a13, sp, 152; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a9, 160; s16i a9, a5, CV_XMAX
    mov     a10, a5; movi a11, 10; movi a12, 39; movi a13, (140 | (13 << 16)); l32i a14, sp, 132; l32i a15, sp, 136; call8 _cv_progress
    addi    a10, sp, 32; l32i a11, sp, 132; srli a11, a11, 10; call8 _fmt_u32_p
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    l32i    a11, sp, 136; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    mov     a10, a5; movi a11, 10; movi a12, 150; movi a13, 58; addi a14, sp, 32; l32i a15, sp, 140; call8 _cv_kv_row
    j       .Lsrf_ok

.Lt160_ble_pin:
    mov     a10, a5; movi a11, 14; movi a12, 35; movi a13, 1; call8 _cv_icon_ble
    mov     a10, a5; movi a11, 36; movi a12, 25; movi a13, .Ls_ble_enter; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    addi    a10, sp, 32; call8 _fmt_ble_pin6
    movi    a8, 2; s8i a8, a5, CV_SCALE
    mov     a10, a5; movi a11, 36; movi a12, 40; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a8, 1; s8i a8, a5, CV_SCALE
    j       .Lsrf_ok

.Lt160_dots:
    l32i    a13, sp, 144
    mov     a12, a6; bltu a12, a13, 1f; addi a12, a13, -1
1:  mov     a10, a5; movi a11, 74; call8 _cv_dots
    j       .Lsrf_ok

/* ============================================================================
 * LAYOUT C: Large High-Res Screens (240x135 ST7789 TFT, 200x200 & 250x122 EPD)
 *           Reloads W/H via `l16ui ..., a5, CV_W/CV_H` after every `call8`!
 * ============================================================================ */
.Llay_large:
    l8ui    a10, a5, CV_MODE; movi a11, 2; bne a10, a11, 1f
    mov     a10, a5; movi a11, 0; movi a12, 0; l16ui a13, a5, CV_W; movi a14, 22; movi a15, COL_TFT_HDR; call8 _cv_fill_rect
1:  l16ui   a14, a5, CV_FG
    l8ui    a10, a5, CV_MODE; movi a11, 2; bne a10, a11, 11f; movi a14, COL_TFT_CARDBD
11: mov     a10, a5; movi a11, 0; l16ui a12, a5, CV_W; movi a13, 22; call8 _cv_hline
    l16ui   a14, a5, CV_FG
    l8ui    a10, a5, CV_MODE; movi a11, 2; bne a10, a11, 12f; movi a14, COL_TFT_CARDBD
12: mov     a10, a5; movi a11, 0; l16ui a12, a5, CV_W; movi a13, 23; call8 _cv_hline

    l16ui   a8, a5, CV_W
    movi    a10, UI_PAGE_OTA_STATUS; bgeu a6, a10, 2f
    mull    a10, a6, a8; l32i a11, sp, 144; call8 xt_ui_divmod32; s32i a10, sp, 132
    l16ui   a8, a5, CV_W
    addi    a10, a6, 1; mull a10, a10, a8; l32i a11, sp, 144; call8 xt_ui_divmod32; s32i a10, sp, 136; j 3f
2:  movi    a10, 0; s32i a10, sp, 132; s32i a8, sp, 136
3:  mov     a10, a5; l32i a11, sp, 132; l32i a12, sp, 136; movi a13, 24; l16ui a14, a5, CV_ACC; call8 _cv_hline
    mov     a10, a5; l32i a11, sp, 132; l32i a12, sp, 136; movi a13, 25; l16ui a14, a5, CV_ACC; call8 _cv_hline

    l32i    a11, sp, 148
    beqz    a11, 4f
    addi    a10, sp, 32; movi a12, 0; call8 _fmt_volts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -6; movi a12, 8; addi a13, sp, 32; l16ui a14, a5, CV_FG; call8 _cv_right_col
4:  beqz    a7, 5f
    movi    a10, UI_PAGE_OTA_STATUS; bgeu a6, a10, 5f
    l16ui   a8, a5, CV_W
    l32i    a10, sp, 148
    addi    a11, a8, -20; beqz a10, 41f; addi a11, a8, -51
41: mov     a10, a5; movi a12, 3; movi a13, 1; call8 _cv_icon_ble
5:  mov     a10, a3; mov a11, a7; mov a12, a6; call8 _resolve_title
    mov     a13, a10
    l16ui   a8, a5, CV_W
    addi    a10, a8, -38
    beqz    a7, 6f
    movi    a11, UI_PAGE_OTA_STATUS; bgeu a6, a11, 6f; addi a10, a8, -55
6:  l32i    a11, sp, 148; bnez a11, 61f; addi a10, a10, 32
61: s16i    a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 6; movi a12, 4; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    s16i    a8, a5, CV_XMAX

    addi    a14, a9, -44
    movi    a10, UI_PAGE_OTA_STATUS; bltu a6, a10, 7f; addi a14, a9, -36
7:  mov     a10, a5; movi a11, 4; movi a12, 30; addi a13, a8, -8; call8 _cv_card

    movi    a10, UI_PAGE_OTA_PROMPT; beq a6, a10, .Llg_ota_prompt
    movi    a10, UI_PAGE_BLE_PIN;    beq a6, a10, .Llg_ble_pin
    movi    a10, UI_PAGE_OTA_STATUS; beq a6, a10, .Llg_ota_status
    beqz    a7, .Llg_rptr
    beqz    a6, .Llg_cp0
    movi    a10, 1; beq a6, a10, .Llg_cp1
    movi    a10, 2; beq a6, a10, .Llg_nb
    movi    a10, 3; beq a6, a10, .Llg_radio
    movi    a10, 4; beq a6, a10, .Llg_gps
    j       .Llg_adv

.Llg_cp0:
    addi    a10, sp, 32; mov a11, a3; call8 _ui_fmt_home_clock
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 170; bgeu a9, a10, .Llg_cp0_sq

    movi    a10, 3; s8i a10, a5, CV_SCALE
    addi    a11, a8, -162; srli a11, a11, 1
    addi    a12, a9, 16;   srli a12, a12, 1; addi a12, a12, -10
    mov     a10, a5; addi a13, sp, 32; call8 _cv_text_fg

    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 1; s8i a10, a5, CV_SCALE
    addi    a11, a8, -162; srli a11, a11, 1; addi a11, a11, 105
    addi    a12, a9, 16;   srli a12, a12, 1; addi a12, a12, -11
    mov     a10, a5; movi a13, 32; movi a14, 22; l8ui a15, a2, UI_OFF_UNREAD_B; call8 _cv_icon_env

    addi    a10, sp, 80; l8ui a11, a2, UI_OFF_UNREAD_B; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 3; s8i a10, a5, CV_SCALE
    addi    a11, a8, -162; srli a11, a11, 1; addi a11, a11, 147
    addi    a12, a9, 16;   srli a12, a12, 1; addi a12, a12, -10
    mov     a10, a5; addi a13, sp, 80; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    j       .Llg_dots

.Llg_cp0_sq:
    movi    a10, 3; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 100; movi a12, 74; addi a13, sp, 32; l16ui a14, a5, CV_FG; call8 _cv_center_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 68; movi a12, 116; movi a13, 36; movi a14, 24; l8ui a15, a2, UI_OFF_UNREAD_B; call8 _cv_icon_env
    addi    a10, sp, 80; l8ui a11, a2, UI_OFF_UNREAD_B; call8 _fmt_u32_p
    movi    a10, 3; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 116; movi a12, 118; addi a13, sp, 80; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE
    j       .Llg_dots

.Llg_cp1:
    movi    a10, 0; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Llg_msg_emp
    l16ui   a9, a5, CV_H
    movi    a11, 2; bltu a10, a11, .Llg_msg_1
    movi    a11, 170; bgeu a9, a11, .Llg_msg_2sq
    movi    a11, 130; bltu a9, a11, .Llg_msg_1

    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 36; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 36; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 48; movi a13, 2; movi a14, 20; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 20; movi a12, 48; addi a13, a8, -34; movi a14, (11 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped

    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 73; l16ui a14, a5, CV_CARDBD; call8 _cv_hline

    movi    a10, 1; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Llg_dots
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 79; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 79; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 91; movi a13, 2; movi a14, 20; l16ui a15, a5, CV_DIM; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 20; movi a12, 91; addi a13, a8, -34; movi a14, (11 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_2sq:
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 42; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; movi a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 58; movi a13, 3; movi a14, 26; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 22; movi a12, 60; addi a13, a8, -36; movi a14, (14 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped

    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 96; l16ui a14, a5, CV_CARDBD; call8 _cv_hline

    movi    a10, 1; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_get_msg
    beqz    a10, .Llg_dots
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 108; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -46; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 104; l32i a13, sp, 132; call8 _cv_text_fg
    l16ui   a8, a5, CV_W; movi a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX
    mov     a10, a5; movi a11, 14; movi a12, 126; addi a13, a8, -28; movi a14, (14 | (2 << 16)); l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_1:
    addi    a10, sp, 80; mov a11, a3; l32i a12, sp, 140; call8 _fmt_msg_ts
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 42; addi a13, sp, 80; l16ui a14, a5, CV_DIM; call8 _cv_right_col
    l16ui   a8, a5, CV_W; addi a10, a8, -48; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; l32i a13, sp, 132; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX
    movi    a14, 28; movi a10, 130; bltu a9, a10, 1f; movi a14, 40
1:  mov     a10, a5; movi a11, 14; movi a12, 58; movi a13, 3; l16ui a15, a5, CV_ACC; call8 _cv_fill_rect
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a14, (14 | (2 << 16)); movi a10, 130; bltu a9, a10, 2f; movi a14, (14 | (3 << 16))
2:  mov     a10, a5; movi a11, 22; movi a12, 60; addi a13, a8, -36; l32i a15, sp, 136; call8 _cv_draw_wrapped
    j       .Llg_dots

.Llg_msg_emp:
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    addi    a11, a8, -32; srli a11, a11, 1
    addi    a12, a9, 12;  srli a12, a12, 1; addi a12, a12, -22
    mov     a10, a5; movi a13, 32; movi a14, 20; movi a15, 0; call8 _cv_icon_env
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    srli    a11, a8, 1; addi a12, a9, 12; srli a12, a12, 1; addi a12, a12, 6
    mov     a10, a5; movi a13, .Ls_no_msgs; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    j       .Llg_dots

.Llg_nb:
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    l32i    a10, a3, NODE_OFF_NEIGHBOR_COUNT; bnez a10, 1f
    srli    a11, a8, 1; addi a12, a9, 10; srli a12, a12, 1
    mov     a10, a5; movi a13, .Ls_pusto; l16ui a14, a5, CV_DIM; call8 _cv_center_col
    j       .Llg_dots
1:  movi    a11, 3; movi a12, 170; bltu a9, a12, 2f; movi a11, 4
2:  bltu    a10, a11, 3f; mov a10, a11
3:  s32i    a10, sp, 132; movi a11, 0; s32i a11, sp, 136
4:  l32i    a11, sp, 136; l32i a10, sp, 132; bgeu a11, a10, .Llg_dots
    mov     a10, a3; addi a12, sp, 32; addi a13, sp, 80; movi a14, 1; call8 _fmt_nbr_entry
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    l32i    a11, sp, 136
    movi    a10, 20; movi a12, 170; bltu a9, a12, 5f; movi a10, 24
5:  mull    a13, a11, a10; addi a13, a13, 40
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    l32i    a11, sp, 136; addi a11, a11, 1; s32i a11, sp, 136; j 4b

.Llg_radio:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz; movi a11, .Ls_sp_mhz; call8 _fmt_cstr
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE

    addi    a10, sp, 80; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p; movi a11, .Ls_sp_dbm; call8 _fmt_cstr
    l16ui   a8, a5, CV_W
    mov     a10, a5; addi a11, a8, -14; movi a12, 43; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    addi    a10, sp, 80; movi a11, 0; call8 _fmt_noise
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 64; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row

    addi    a10, sp, 32; mov a11, a3; movi a12, 1; call8 _fmt_rssi_lbl
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    movi    a11, ' '; call8 _fmt_chr; movi a11, '/'; call8 _fmt_chr; movi a11, ' '; call8 _fmt_chr
    l32i    a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 82; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Llg_dots

.Llg_gps:
    mov     a10, a3; addi a11, sp, 80; call8 _ui_gps_info
    s32i    a10, sp, 132
    movi    a11, 1; beq a10, a11, .Llg_gps_fix

    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 40; addi a13, sp, 80; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE
    l32i    a10, sp, 132; movi a11, 2
    movi    a13, .Ls_gps_wait; bne a10, a11, 1f; movi a13, .Ls_gps_pwr_off
1:  mov     a10, a5; movi a11, 14; movi a12, 64; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    mov     a10, a5; movi a11, 14; movi a12, 80; movi a13, 14; call8 _cv_sat
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    l32i    a10, sp, 132; movi a11, 2
    movi    a14, .Ls_act_gps; bne a10, a11, 2f; movi a14, .Ls_act_gps_on
2:  mov     a10, a5; addi a11, a8, -96; addi a12, a9, -38; movi a13, 17; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_gps_fix:
    addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LAT; call8 _fmt_udeg
    movi    a10, 2; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 38; addi a13, sp, 32; call8 _cv_text_fg
    addi    a10, sp, 32; l32i a11, a3, NODE_OFF_LON; call8 _fmt_udeg
    mov     a10, a5; movi a11, 14; movi a12, 58; addi a13, sp, 32; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 14; movi a12, 80; movi a13, 14; call8 _cv_sat
    mov     a10, a5; movi a11, 34; movi a12, 84; addi a13, sp, 80; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    mov     a10, a5; addi a11, a8, -96; addi a12, a9, -38; movi a13, 17; movi a14, .Ls_act_gps; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_adv:
    movi    a14, 1; xor a14, a7, a14; mov a10, a5; movi a11, 34; movi a12, 56; movi a13, 16; call8 _cv_icon_beacon
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a13, .Ls_adv_flood; beqz a7, 1f; movi a13, .Ls_adv_local
1:  mov     a10, a5; movi a11, 66; movi a12, 42; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE
    movi    a13, .Ls_adv_fsub; beqz a7, 2f; movi a13, .Ls_adv_0hop
2:  mov     a10, a5; movi a11, 66; movi a12, 62; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    l16ui   a9, a5, CV_H
    mov     a10, a5; movi a11, 66; addi a12, a9, -38; movi a13, 17; movi a14, .Ls_act_send; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_rptr:
    beqz    a6, .Llg_rp0
    movi    a10, 1; beq a6, a10, .Llg_nb
    movi    a10, 2; beq a6, a10, .Llg_rp2
    movi    a10, 3; beq a6, a10, .Llg_rp3
    j       .Llg_rp4

.Llg_rp0:
    addi    a10, sp, 32; movi a11, .Ls_id_hash; call8 _fmt_cstr
    addi    a11, a3, NODE_OFF_PUB_KEY; movi a12, 2; call8 _fmt_hex
    l16ui   a9, a5, CV_H
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a12, 38; movi a10, 170; bltu a9, a10, 1f; movi a12, 44
1:  mov     a10, a5; movi a11, 14; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 58; movi a10, 170; bltu a9, a10, 2f; movi a13, 70
2:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; l16ui a14, a5, CV_CARDBD; call8 _cv_hline
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_UPTIME_MS; call8 _fmt_uptime
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 66; movi a10, 170; bltu a9, a10, 3f; movi a13, 86
3:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a14, .Ls_lbl_up; addi a15, sp, 80; call8 _cv_kv_row
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 84; movi a10, 170; bltu a9, a10, 4f; movi a13, 112
4:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a14, .Ls_lbl_fw; movi a15, .Ls_fw_passport; call8 _cv_kv_row
    j       .Llg_dots

.Llg_rp2:
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_RX_COUNT; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W; srli a12, a8, 1; addi a12, a12, -8
    mov     a10, a5; movi a11, 14; movi a13, 40; movi a14, .Ls_lbl_rx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_TX_COUNT; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W; srli a11, a8, 1; addi a11, a11, 6; addi a12, a8, -14
    mov     a10, a5; movi a13, 40; movi a14, .Ls_lbl_tx; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_FWD_COUNT; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W; srli a12, a8, 1; addi a12, a12, -8
    mov     a10, a5; movi a11, 14; movi a13, 62; movi a14, .Ls_lbl_fwd; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; l32i a11, a3, NODE_OFF_ERR_COUNT; call8 _fmt_u32_p
    l16ui   a8, a5, CV_W; srli a11, a8, 1; addi a11, a11, 6; addi a12, a8, -14
    mov     a10, a5; movi a13, 62; movi a14, .Ls_lbl_crc; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; call8 _fmt_airtime_val
    l16ui   a8, a5, CV_W
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 84; movi a14, .Ls_lbl_air; addi a15, sp, 80; call8 _cv_kv_row
    j       .Llg_dots

.Llg_rp3:
    addi    a10, sp, 32; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ); call8 _fmt_freq_mhz
    l16ui   a9, a5, CV_H
    movi    a10, 3; s8i a10, a5, CV_SCALE
    movi    a12, 38; movi a10, 170; bltu a9, a10, 1f; movi a12, 44
1:  mov     a10, a5; movi a11, 14; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    addi    a11, a10, 6; movi a10, 2; s8i a10, a5, CV_SCALE
    l16ui   a9, a5, CV_H
    movi    a12, 45; movi a10, 170; bltu a9, a10, 2f; movi a12, 51
2:  mov     a10, a5; movi a13, .Ls_mhz; call8 _cv_text_fg
    movi    a10, 1; s8i a10, a5, CV_SCALE

    addi    a10, sp, 32; movi a11, .Ls_sf; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_SF); call8 _fmt_u32_p
    movi    a11, .Ls_dot_cr; call8 _fmt_cstr; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_CR); call8 _fmt_u32_p
    movi    a11, .Ls_dot_bw; call8 _fmt_cstr; l32i a11, a3, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ); call8 _fmt_bw_khz
    l16ui   a9, a5, CV_H
    movi    a12, 68; movi a10, 170; bltu a9, a10, 3f; movi a12, 80
3:  mov     a10, a5; movi a11, 14; addi a13, sp, 32; call8 _cv_text_fg

    addi    a10, sp, 32; l8ui a11, a3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER); slli a11, a11, 24; srai a11, a11, 24; call8 _fmt_i32_p; movi a11, .Ls_sp_dbm; call8 _fmt_cstr
    addi    a10, sp, 80; movi a11, 1; call8 _fmt_noise
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 86; movi a10, 170; bltu a9, a10, 4f; movi a13, 104
4:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; addi a14, sp, 32; addi a15, sp, 80; call8 _cv_kv_row
    j       .Llg_dots

.Llg_rp4:
    addi    a10, sp, 80; mov a11, a3; call8 _fmt_powersave_val
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 40; movi a10, 170; bltu a9, a10, 1f; movi a13, 46
1:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a14, .Ls_lbl_powersave; addi a15, sp, 80; call8 _cv_kv_row
    addi    a10, sp, 80; call8 _fmt_duty_val
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 60; movi a10, 170; bltu a9, a10, 2f; movi a13, 70
2:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a14, .Ls_lbl_duty; addi a15, sp, 80; call8 _cv_kv_row
    l16ui   a9, a5, CV_H
    mov     a10, a5; movi a11, 14; addi a12, a9, -36; movi a13, 16; movi a14, .Ls_act_ble_win; call8 _cv_hold_pill
    j       .Llg_dots

.Llg_ota_prompt:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    addi    a10, sp, 80; movi a11, 0; s8i a11, a10, 0
    movi    a11, g_ui_ota_src; beqz a11, 1f
    l8ui    a12, a11, 0; beqz a12, 1f
    call8   _fmt_cstr
    l32i    a12, sp, 136; beqz a12, 2f
    movi    a11, .Ls_middot_sp; call8 _fmt_cstr
1:  l32i    a11, sp, 136; beqz a11, 2f
    srli    a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
2:  l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a12, 40; movi a10, 170; bltu a9, a10, 3f; movi a12, 46
3:  mov     a10, a5; addi a11, a8, -14; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    addi    a10, a8, -78; s16i a10, a5, CV_XMAX
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a12, 36; movi a10, 170; bltu a9, a10, 4f; movi a12, 42
4:  mov     a10, a5; movi a11, 14; l32i a13, sp, 140; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX

    movi    a12, 56; movi a10, 170; bltu a9, a10, 5f; movi a12, 74
5:  mov     a10, a5; movi a11, 14; movi a13, .Ls_ota_ask; call8 _cv_text_fg
    l16ui   a9, a5, CV_H
    movi    a12, 70; movi a10, 170; bltu a9, a10, 6f; movi a12, 96
6:  mov     a10, a5; movi a11, 14; movi a13, .Ls_ota_cancel_s; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    l16ui   a9, a5, CV_H
    mov     a10, a5; movi a11, 14; addi a12, a9, -36; movi a13, 16; movi a14, .Ls_ota_accept_s; call8 _cv_hold_pill
    j       .Lsrf_ok

.Llg_ota_status:
    l32i    a10, sp, 128; addi a11, sp, 132; addi a12, sp, 136; addi a13, sp, 140; call8 _ui_ota_info
    l16ui   a8, a5, CV_W
    l32i    a11, sp, 128; movi a12, OTA_UI_READY; bne a11, a12, 1f
    movi    a12, 220; bgeu a8, a12, 1f; movi a10, .Ls_ota_rdy_s
1:  s32i    a10, sp, 152

    addi    a10, sp, 80; l32i a11, sp, 128; l32i a12, sp, 132; l32i a13, sp, 136; call8 _fmt_ota_right
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 2; s8i a10, a5, CV_SCALE
    movi    a12, 38; movi a10, 170; bltu a9, a10, 2f; movi a12, 44
2:  mov     a10, a5; addi a11, a8, -14; addi a13, sp, 80; l16ui a14, a5, CV_FG; call8 _cv_right_col

    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    addi    a10, a8, -64; s16i a10, a5, CV_XMAX
    movi    a12, 38; movi a10, 170; bltu a9, a10, 3f; movi a12, 44
3:  mov     a10, a5; movi a11, 14; l32i a13, sp, 152; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 1; s8i a10, a5, CV_SCALE; s16i a8, a5, CV_XMAX

    movi    a12, 60; movi a10, 170; bltu a9, a10, 4f; movi a12, 72
4:  addi    a13, a8, -28; movi a10, (16 << 16); or a13, a13, a10
    mov     a10, a5; movi a11, 14; l32i a14, sp, 132; l32i a15, sp, 136; call8 _cv_progress

    addi    a10, sp, 32; l32i a11, sp, 132; srli a11, a11, 10; call8 _fmt_u32_p
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    l32i    a11, sp, 136; srli a11, a11, 10; call8 _fmt_u32_p; movi a11, .Ls_sp_kib; call8 _fmt_cstr
    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a13, 84; movi a10, 170; bltu a9, a10, 5f; movi a13, 102
5:  mov     a10, a5; movi a11, 14; addi a12, a8, -14; addi a14, sp, 32; l32i a15, sp, 140; call8 _cv_kv_row

    l16ui   a8, a5, CV_W; l16ui a9, a5, CV_H
    movi    a10, 170; bltu a9, a10, .Lsrf_ok
    movi    a15, g_ui_ota_src; beqz a15, .Lsrf_ok
    l8ui    a10, a15, 0; beqz a10, .Lsrf_ok
    mov     a10, a5; movi a11, 14; addi a12, a8, -14; movi a13, 126; movi a14, .Ls_lbl_src; call8 _cv_kv_row
    j       .Lsrf_ok

.Llg_ble_pin:
    mov     a10, a5; movi a11, 16; movi a12, 42; movi a13, 1; call8 _cv_icon_ble
    mov     a10, a5; movi a11, 38; movi a12, 45; movi a13, .Ls_ble_enter; l16ui a14, a5, CV_DIM; call8 _cv_text_col
    addi    a10, sp, 32; call8 _fmt_ble_pin6
    movi    a10, 3; s8i a10, a5, CV_SCALE
    mov     a10, a5; movi a11, 24; movi a12, 68; addi a13, sp, 32; l16ui a14, a5, CV_ACC; call8 _cv_text_col
    movi    a10, 1; s8i a10, a5, CV_SCALE
    j       .Lsrf_ok

.Llg_dots:
    l16ui   a9, a5, CV_H
    l32i    a13, sp, 144
    mov     a12, a6; bltu a12, a13, 1f; addi a12, a13, -1
1:  mov     a10, a5; addi a11, a9, -8; call8 _cv_dots

.Lsrf_ok:
    movi    a2, 1
    retw.n
.Lsrf_dark:
    movi    a2, 0
    retw.n
    .size mc_ui_render_surface, .-mc_ui_render_surface

/* ============================================================================
 * Read-Only UI Strings & 5x7 ASCII + Cyrillic Fonts
 * ============================================================================ */
    .section .rodata
    .align 4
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

    .align 4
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

    .align 4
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

    .align 4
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
