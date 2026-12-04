/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — CayenneLPP & I2C Sensor Decoders
 * Split from arch/xtensa/proto/sensors_gps_ui.S for modular navigation.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"
#include "ui_consts.inc"

/* INA219 / INA226 constants (#34, #42, #43, dev.17) */
.equ INA219_CFG_12BIT_CONT,     0x399F
.equ INA219_CFG_POWER_DOWN,     0x3998
.equ INA219_CFG_TRIGGERED,      0x399B
.equ INA226_DIE_ID_REV0,        0x2260
.equ INA226_DIE_ID_REV1,        0x2261
.equ INA226_CFG_POWER_DOWN,     0x4520
/* DS3231 / calendar constants */
.equ SECS_PER_DAY,              86400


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
    .global ymdhms_to_epoch2000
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
