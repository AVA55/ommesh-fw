/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — CayenneLPP, I2C Sensors, Coherent GPS NMEA,
 *                             and Role-Split Russian OLED UI
 * Zero C/Rust dependencies. Pure ARMv7E-M Thumb-2 (.syntax unified).
 * Matches C:\projects\meshcore_rust (0.9.0-dev.28):
 *   - CayenneLPP big-endian encoders (crates/meshcore/src/lpp.rs)
 *   - INA219 (0x399F 12-bit, current-first #dev.17)
 *   - INA226 (unsigned u16 power >=20W #42, DIE_ID 0x2260|0x2261 #43, trig #34)
 *   - BME280 (exact Bosch integer T/P/H compensation, datasheet §8.2)
 *   - SHT3x / SHT4x (Sensirion CRC-8 poly 0x31 init 0xFF + clamp)
 *   - DS3231 (BCD calendar + 12h/24h + EOSC/OSF validation #37)
 *   - Linear descriptor (sensor add ax+b + optional SMBus PEC CRC-8)
 *   - Coherent GPS NMEA parser (XOR *XX checksum, UTC ONLY from valid RMC #48)
 *   - Button intent state machine (short=NEXT, double=BACK, hold=ACT)
 *   - 128x64 1-bit SSD1306 UI renderer (auto/manual/off, 5x7 ASCII + Cyrillic,
 *     role-split Companion vs Repeater pages)
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .fpu fpv4-sp-d16
    .thumb

    .include "meshcore_consts.inc"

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

/* Struct offsets: GpsState (48B) */
.equ GPS_OFF_LAT,               0       /* i32 millionths of deg */
.equ GPS_OFF_LON,               4       /* i32 millionths of deg */
.equ GPS_OFF_ALT_MM,            8       /* i32 mm */
.equ GPS_OFF_UTC_SEC,           12      /* u32 coherent UTC from RMC */
.equ GPS_OFF_RMC_AT_MS,         16      /* u32 monotonic ms of RMC UTC */
.equ GPS_OFF_FIX_AT_MS,         20      /* u32 monotonic ms of last sentence */
.equ GPS_OFF_VALID,             24      /* u8 */
.equ GPS_OFF_SATS,              25      /* u8 */
.equ GPS_OFF_HAS_UTC,           26      /* u8 */
.equ GPS_OFF_LAST_RMC,          27      /* u8 */
.equ GPS_OFF_RMC_CNT,           28      /* u32 */
.equ GPS_OFF_GGA_CNT,           32      /* u32 */
.equ GPS_FRESH_MS,              5000

/* Struct offsets: UiBtnState (16B) */
.equ BTN_OFF_DOWN_AT,           0       /* u32 */
.equ BTN_OFF_LAST_UP,           4       /* u32 */
.equ BTN_OFF_IS_DOWN,           8       /* u8 */
.equ BTN_OFF_LONG_SENT,         9       /* u8 */
.equ BTN_OFF_CLICKS,            10      /* u8 */
.equ BTN_MULTI_CLICK_MS,        280
.equ BTN_LONG_PRESS_MS,         1000

.equ UI_INTENT_NONE,            0
.equ UI_INTENT_NEXT,            1
.equ UI_INTENT_BACK,            2
.equ UI_INTENT_ACT,             3

/* Struct offsets: UiState (24B) */
.equ UI_OFF_MODE,               0       /* u8: 0=AUTO, 1=MANUAL, 2=OFF */
.equ UI_OFF_PAGE_IDX,           1       /* u8 */
.equ UI_OFF_WAKING,             2       /* u8 */
.equ UI_OFF_UNREAD,             3       /* u8 */
.equ UI_OFF_TIMEOUT_MS,         4       /* u32 (0 => 60000) */
.equ UI_OFF_LIT_UNTIL,          8       /* u32 */
.equ UI_OFF_LAST_PRESS,         12      /* u32 */
.equ UI_OFF_MANUAL_OFF,         16      /* u8: 0=lit, 1=off in MANUAL mode */
.equ UI_OFF_ALERT_CODE,         17      /* u8 */
.equ UI_OFF_ALERT_UNTIL,        20      /* u32 */

.equ UI_MODE_AUTO,              0
.equ UI_MODE_MANUAL,            1
.equ UI_MODE_OFF,               2
.equ UI_DEFAULT_TIMEOUT_MS,     60000
.equ UI_HOME_AFTER_MS,          60000
.equ UI_COMP_PAGES,             6
.equ UI_RPTR_PAGES,             5

.equ EPOCH_2000,                946684800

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


/* ============================================================================
 * 3. Coherent GPS NMEA Parser (firmware/fw-core/src/gps.rs, FIX #48!)
 * ============================================================================ */

/* Local helper: ASCII hex nibble (r0) -> 0..15 or 0xFFFFFFFF */
    .type _gps_hexnib, %function
    .thumb_func
_gps_hexnib:
    cmp     r0, #'0'; blo 1f
    cmp     r0, #'9'; bhi 2f
    subs    r0, r0, #'0'; bx lr
2:
    orr     r0, r0, #0x20           /* lowercase */
    cmp     r0, #'a'; blo 1f
    cmp     r0, #'f'; bhi 1f
    subs    r0, r0, #('a' - 10); bx lr
1:
    mvn     r0, #0; bx lr

/* Local helper: parse 2 ASCII digits at r0 -> 0..99 or 0xFFFFFFFF */
    .type _gps_2dig, %function
    .thumb_func
_gps_2dig:
    ldrb    r1, [r0, #0]
    subs    r1, r1, #'0'
    cmp     r1, #9; bhi 1f
    ldrb    r2, [r0, #1]
    subs    r2, r2, #'0'
    cmp     r2, #9; bhi 1f
    movs    r3, #10
    mla     r0, r1, r3, r2
    bx      lr
1:
    mvn     r0, #0; bx lr

/* Local helper: parse NMEA coordinate ddmm.mmmm / dddmm.mmmm -> millionths of deg
 * Args: r0=ptr, r1=len, r2=out_udeg(i32*) -> r0=1 ok, 0 err */
    .type _gps_parse_coord, %function
    .thumb_func
_gps_parse_coord:
    push    {r4-r8, lr}
    cmp     r1, #4; blo .Lgc_err
    mov     r4, r0                  /* ptr */
    mov     r5, r1                  /* len */
    mov     r6, r2                  /* out */
    movs    r7, #0                  /* int_part */
    movs    r8, #0                  /* idx */
    /* Integer digits before '.' */
1:
    cmp     r8, r5; bhs .Lgc_dot_done
    ldrb    r0, [r4, r8]
    cmp     r0, #'.'; beq .Lgc_frac
    subs    r0, r0, #'0'
    cmp     r0, #9; bhi .Lgc_err
    movs    r1, #10
    mla     r7, r7, r1, r0
    adds    r8, r8, #1
    cmp     r8, #7; bhi .Lgc_err    /* max 5 integer digits (dddmm) */
    b       1b

.Lgc_frac:
    adds    r8, r8, #1              /* skip '.' */
    movs    r2, #0                  /* frac6 */
    movs    r3, #6                  /* digits left */
2:
    cmp     r8, r5; bhs 3f
    ldrb    r0, [r4, r8]
    subs    r0, r0, #'0'
    cmp     r0, #9; bhi .Lgc_err
    cmp     r3, #0
    beq     4f
    movs    r1, #10
    mla     r2, r2, r1, r0
    subs    r3, r3, #1
4:
    adds    r8, r8, #1
    b       2b
3:
    /* Pad remaining fractional digits with *10 */
    movs    r1, #10
5:
    cmp     r3, #0; beq .Lgc_calc
    mul     r2, r2, r1
    subs    r3, r3, #1
    b       5b

.Lgc_dot_done:
    movs    r2, #0                  /* frac6 = 0 */

.Lgc_calc:
    /* deg = int_part / 100, min_int = int_part % 100 */
    movs    r1, #100
    udiv    r0, r7, r1              /* deg */
    mls     r3, r0, r1, r7          /* min_int */
    cmp     r0, #180; bhi .Lgc_err
    cmp     r3, #59;  bhi .Lgc_err
    ldr     r1, =1000000
    mla     r2, r3, r1, r2          /* min_u = min_int*1e6 + frac6 (< 60_000_000) */
    movs    r3, #60
    udiv    r2, r2, r3
    mla     r0, r0, r1, r2          /* deg*1e6 + min_u/60 */
    str     r0, [r6, #0]
    movs    r0, #1
    pop     {r4-r8, pc}
.Lgc_err:
    movs    r0, #0
    pop     {r4-r8, pc}

/* Local helper: parse signed decimal with scale 0 or 3 -> i32
 * Args: r0=ptr, r1=len, r2=scale (0 or 3), r3=out(i32*) -> r0=1 ok, 0 err */
    .type _gps_parse_dec, %function
    .thumb_func
_gps_parse_dec:
    push    {r4-r8, lr}
    cmp     r1, #0; beq .Lgd_err
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    movs    r8, #0                  /* neg */
    ldrb    r0, [r4, #0]
    cmp     r0, #'-'
    bne     1f
    movs    r8, #1
    adds    r4, r4, #1
    subs    r5, r5, #1
    cmp     r5, #0; beq .Lgd_err
1:
    movs    r0, #0                  /* val */
    movs    r1, #0                  /* idx */
    movs    r2, #0                  /* saw_int */
2:
    cmp     r1, r5; bhs .Lgd_pad
    ldrb    r3, [r4, r1]
    cmp     r3, #'.'; beq .Lgd_frac
    subs    r3, r3, #'0'
    cmp     r3, #9; bhi .Lgd_err
    movs    r12, #10
    mla     r0, r0, r12, r3
    movs    r2, #1
    adds    r1, r1, #1
    b       2b
.Lgd_frac:
    cmp     r2, #0; beq .Lgd_err
    adds    r1, r1, #1
3:
    cmp     r1, r5; bhs .Lgd_pad
    ldrb    r3, [r4, r1]
    subs    r3, r3, #'0'
    cmp     r3, #9; bhi .Lgd_err
    cmp     r6, #0; beq 4f
    movs    r12, #10
    mla     r0, r0, r12, r3
    subs    r6, r6, #1
4:
    adds    r1, r1, #1
    b       3b
.Lgd_pad:
    cmp     r2, #0; beq .Lgd_err
    movs    r12, #10
5:
    cmp     r6, #0; beq 6f
    mul     r0, r0, r12
    subs    r6, r6, #1
    b       5b
6:
    cmp     r8, #0
    it      ne
    rsbne   r0, r0, #0
    str     r0, [r7, #0]
    movs    r0, #1
    pop     {r4-r8, pc}
.Lgd_err:
    movs    r0, #0
    pop     {r4-r8, pc}


/* u32 mc_gps_parse_nmea(GpsState *g, const u8 *line, u32 len, u32 now_ms)
 * Verifies *XX XOR checksum, parses $xxRMC and $xxGGA.
 * FIX #48: UTC epoch is updated ONLY from a complete valid RMC (status 'A',
 * valid hhmmss[.frac], valid ddmmyy calendar, no leap second 60), with its own
 * rmc_at_ms freshness timestamp. GGA NEVER modifies UTC or stitches yesterday's
 * date! Invalid/malformed RMC clears cached UTC immediately!
 * Returns 1 if sentence updated state, 0 if ignored/invalid checksum. */
    .global mc_gps_parse_nmea
    .type mc_gps_parse_nmea, %function
    .thumb_func
mc_gps_parse_nmea:
    push    {r4-r11, lr}            /* 36 bytes */
    /* Stack layout (132 bytes -> 36+132=168, 8B aligned):
     *   [sp+0..7]     arg5/6 for _sgu_ymd_to_epoch / temp i32 lat, lon
     *   [sp+8..11]    now_ms
     *   [sp+12..123]  14 fields x (ptr, len) = 112 bytes (f[0..13])
     *   [sp+124..127] tmp1
     *   [sp+128..131] tmp2
     */
    sub     sp, sp, #132
    cmp     r0, #0; beq .Lgn_no
    cmp     r1, #0; beq .Lgn_no
    mov     r4, r0                  /* g */
    mov     r5, r1                  /* line */
    mov     r6, r2                  /* len */
    str     r3, [sp, #8]            /* now_ms */

    /* Strip trailing \r / \n */
1:
    cmp     r6, #0; beq .Lgn_no
    subs    r0, r6, #1
    ldrb    r1, [r5, r0]
    cmp     r1, #'\r'; beq 2f
    cmp     r1, #'\n'; bne 3f
2:
    mov     r6, r0
    b       1b
3:
    /* Must start with '$', have '*' at len-3 (exact 2 hex chars after '*'), body >= 5 */
    cmp     r6, #9; blo .Lgn_no
    ldrb    r0, [r5, #0]
    cmp     r0, #'$'; bne .Lgn_no
    subs    r7, r6, #3              /* star index */
    ldrb    r0, [r5, r7]
    cmp     r0, #'*'; bne .Lgn_no

    /* Verify XOR checksum over line[1..star-1] */
    movs    r8, #0                  /* xor sum */
    movs    r1, #1
4:
    cmp     r1, r7; bhs 5f
    ldrb    r0, [r5, r1]
    cmp     r0, #'*'; beq .Lgn_no   /* disallow stray '*' */
    eor     r8, r8, r0
    adds    r1, r1, #1
    b       4b
5:
    adds    r1, r7, #1
    ldrb    r0, [r5, r1]; bl _gps_hexnib; cmp r0, #15; bhi .Lgn_no; mov r9, r0
    adds    r1, r7, #2
    ldrb    r0, [r5, r1]; bl _gps_hexnib; cmp r0, #15; bhi .Lgn_no
    orr     r0, r0, r9, lsl #4
    cmp     r0, r8; bne .Lgn_no

    /* Zero field table (14 entries x 8 bytes = 112 bytes at sp+12) */
    add     r0, sp, #12
    movs    r1, #0
    movs    r2, #28
6:
    str     r1, [r0], #4
    subs    r2, r2, #1
    bne     6b

    /* Split body line[1..star-1] by ',' into f[0..13] (f[0] = sentence ID, f[1..] = fields) */
    adds    r0, r5, #1              /* p */
    add     r1, r5, r7              /* end */
    movs    r2, #0                  /* field idx */
    add     r3, sp, #12
.Lgn_split:
    cmp     r2, #14; bhs .Lgn_split_done
    str     r0, [r3, r2, lsl #3]    /* ptr */
    mov     r8, r0                  /* field start */
7:
    cmp     r0, r1; bhs 8f
    ldrb    r9, [r0]
    cmp     r9, #','; beq 8f
    adds    r0, r0, #1
    b       7b
8:
    subs    r9, r0, r8              /* field len */
    add     r10, r3, r2, lsl #3
    str     r9, [r10, #4]
    adds    r2, r2, #1
    cmp     r0, r1; bhs .Lgn_split_done
    adds    r0, r0, #1              /* skip ',' */
    b       .Lgn_split

.Lgn_split_done:
    /* Check ID length == 5 (2-char talker + 3-char kind) */
    ldr     r8, [sp, #12]           /* id ptr */
    ldr     r9, [sp, #16]           /* id len */
    cmp     r9, #5; bne .Lgn_no

    /* Check kind == "RMC" or "GGA" */
    ldrb    r0, [r8, #2]
    ldrb    r1, [r8, #3]
    ldrb    r2, [r8, #4]
    cmp     r0, #'R'; bne .Lgn_chk_gga
    cmp     r1, #'M'; bne .Lgn_chk_gga
    cmp     r2, #'C'; beq .Lgn_rmc

.Lgn_chk_gga:
    cmp     r0, #'G'; bne .Lgn_no
    cmp     r1, #'G'; bne .Lgn_no
    cmp     r2, #'A'; bne .Lgn_no

    /* ==================== $xxGGA ====================
     * f[1]=time, f[2]=lat, f[3]=N/S, f[4]=lon, f[5]=E/W, f[6]=qual, f[7]=sats, f[9]=alt */
    ldr     r0, [sp, #8]            /* now_ms */
    str     r0, [r4, #GPS_OFF_FIX_AT_MS]
    movs    r1, #0
    strb    r1, [r4, #GPS_OFF_LAST_RMC]
    ldr     r1, [r4, #GPS_OFF_GGA_CNT]
    adds    r1, r1, #1
    str     r1, [r4, #GPS_OFF_GGA_CNT]

    /* Quality f[6]: valid if len>=1 && '1'..'5' */
    movs    r1, #0
    ldr     r2, [sp, #(12 + 6*8 + 4)]
    cmp     r2, #1; blo 1f
    ldr     r2, [sp, #(12 + 6*8)]
    ldrb    r2, [r2]
    cmp     r2, #'1'; blo 1f
    cmp     r2, #'5'; bhi 1f
    movs    r1, #1
1:
    strb    r1, [r4, #GPS_OFF_VALID]

    /* Parse lat/lon (f[2], f[3], f[4], f[5]) */
    ldr     r0, [sp, #(12 + 2*8)]
    ldr     r1, [sp, #(12 + 2*8 + 4)]
    add     r2, sp, #124
    bl      _gps_parse_coord
    cmp     r0, #0; beq .Lgga_sats
    ldr     r0, [sp, #(12 + 4*8)]
    ldr     r1, [sp, #(12 + 4*8 + 4)]
    add     r2, sp, #128
    bl      _gps_parse_coord
    cmp     r0, #0; beq .Lgga_sats
    ldr     r0, [sp, #124]          /* lat */
    ldr     r1, [sp, #(12 + 3*8 + 4)]
    cmp     r1, #1; bne 2f
    ldr     r1, [sp, #(12 + 3*8)]
    ldrb    r1, [r1]
    cmp     r1, #'S'
    it      eq
    rsbeq   r0, r0, #0
2:
    str     r0, [r4, #GPS_OFF_LAT]
    ldr     r0, [sp, #128]          /* lon */
    ldr     r1, [sp, #(12 + 5*8 + 4)]
    cmp     r1, #1; bne 3f
    ldr     r1, [sp, #(12 + 5*8)]
    ldrb    r1, [r1]
    cmp     r1, #'W'
    it      eq
    rsbeq   r0, r0, #0
3:
    str     r0, [r4, #GPS_OFF_LON]

.Lgga_sats:
    /* f[7] satellites */
    ldr     r0, [sp, #(12 + 7*8)]
    ldr     r1, [sp, #(12 + 7*8 + 4)]
    movs    r2, #0
    add     r3, sp, #124
    bl      _gps_parse_dec
    cmp     r0, #0; beq .Lgga_alt
    ldr     r0, [sp, #124]
    cmp     r0, #0; it lt; movlt r0, #0
    cmp     r0, #255; it gt; movgt r0, #255
    strb    r0, [r4, #GPS_OFF_SATS]

.Lgga_alt:
    /* f[9] altitude in meters -> alt_mm (scale 3) */
    ldr     r0, [sp, #(12 + 9*8)]
    ldr     r1, [sp, #(12 + 9*8 + 4)]
    movs    r2, #3
    add     r3, sp, #124
    bl      _gps_parse_dec
    cmp     r0, #0; beq .Lgga_fresh
    ldr     r0, [sp, #124]
    str     r0, [r4, #GPS_OFF_ALT_MM]

.Lgga_fresh:
    /* FIX #48: NEVER update utc_sec or rmc_at_ms from GGA!
     * Expire cached UTC if RMC freshness deadline (>= 5000ms) has elapsed. */
    ldrb    r0, [r4, #GPS_OFF_HAS_UTC]
    cmp     r0, #0; beq .Lgn_yes
    ldr     r1, [sp, #8]            /* now_ms */
    ldr     r2, [r4, #GPS_OFF_RMC_AT_MS]
    subs    r1, r1, r2
    movw    r2, #GPS_FRESH_MS
    cmp     r1, r2
    blo     .Lgn_yes
    movs    r0, #0
    strb    r0, [r4, #GPS_OFF_HAS_UTC]
    str     r0, [r4, #GPS_OFF_UTC_SEC]
    b       .Lgn_yes

    /* ==================== $xxRMC ====================
     * f[1]=time, f[2]=status, f[3]=lat, f[4]=N/S, f[5]=lon, f[6]=E/W, f[9]=date */
.Lgn_rmc:
    ldr     r0, [sp, #8]            /* now_ms */
    str     r0, [r4, #GPS_OFF_FIX_AT_MS]
    movs    r1, #1
    strb    r1, [r4, #GPS_OFF_LAST_RMC]
    ldr     r1, [r4, #GPS_OFF_RMC_CNT]
    adds    r1, r1, #1
    str     r1, [r4, #GPS_OFF_RMC_CNT]

    /* Status f[2] == "A" */
    movs    r1, #0
    ldr     r2, [sp, #(12 + 2*8 + 4)]
    cmp     r2, #1; bne 1f
    ldr     r2, [sp, #(12 + 2*8)]
    ldrb    r2, [r2]
    cmp     r2, #'A'
    it      eq
    moveq   r1, #1
1:
    strb    r1, [r4, #GPS_OFF_VALID]
    mov     r11, r1                 /* r11 = valid */

    /* Position f[3], f[4], f[5], f[6] */
    ldr     r0, [sp, #(12 + 3*8)]
    ldr     r1, [sp, #(12 + 3*8 + 4)]
    add     r2, sp, #124
    bl      _gps_parse_coord
    cmp     r0, #0; beq .Lrmc_utc
    ldr     r0, [sp, #(12 + 5*8)]
    ldr     r1, [sp, #(12 + 5*8 + 4)]
    add     r2, sp, #128
    bl      _gps_parse_coord
    cmp     r0, #0; beq .Lrmc_utc
    ldr     r0, [sp, #124]
    ldr     r1, [sp, #(12 + 4*8 + 4)]
    cmp     r1, #1; bne 2f
    ldr     r1, [sp, #(12 + 4*8)]
    ldrb    r1, [r1]
    cmp     r1, #'S'
    it      eq
    rsbeq   r0, r0, #0
2:
    str     r0, [r4, #GPS_OFF_LAT]
    ldr     r0, [sp, #128]
    ldr     r1, [sp, #(12 + 6*8 + 4)]
    cmp     r1, #1; bne 3f
    ldr     r1, [sp, #(12 + 6*8)]
    ldrb    r1, [r1]
    cmp     r1, #'W'
    it      eq
    rsbeq   r0, r0, #0
3:
    str     r0, [r4, #GPS_OFF_LON]

.Lrmc_utc:
    /* FIX #48: Require valid=='A', time f[1] len>=6 (hhmmss or hhmmss.digits), date f[9] len==6 (ddmmyy).
     * Any invalid/incomplete RMC clears cached UTC immediately! */
    cmp     r11, #0; beq .Lrmc_clear_utc
    ldr     r7, [sp, #(12 + 1*8)]   /* time ptr */
    ldr     r8, [sp, #(12 + 1*8 + 4)] /* time len */
    cmp     r8, #6; blo .Lrmc_clear_utc
    cmp     r8, #6; beq .Lrmc_chk_date
    /* If len > 6, byte 6 must be '.' followed by >=1 ASCII digits */
    cmp     r8, #8; blo .Lrmc_clear_utc
    ldrb    r0, [r7, #6]
    cmp     r0, #'.'; bne .Lrmc_clear_utc
    movs    r1, #7
4:
    ldrb    r0, [r7, r1]
    subs    r0, r0, #'0'
    cmp     r0, #9; bhi .Lrmc_clear_utc
    adds    r1, r1, #1
    cmp     r1, r8; blo 4b

.Lrmc_chk_date:
    ldr     r9, [sp, #(12 + 9*8)]   /* date ptr */
    ldr     r10, [sp, #(12 + 9*8 + 4)] /* date len */
    cmp     r10, #6; bne .Lrmc_clear_utc

    /* Parse hh, mm, ss (reject ss >= 60, including leap second 60!) */
    mov     r0, r7;      bl _gps_2dig; cmp r0, #23; bhi .Lrmc_clear_utc; mov r8, r0  /* hh */
    adds    r0, r7, #2;  bl _gps_2dig; cmp r0, #59; bhi .Lrmc_clear_utc; str r0, [sp, #0] /* mm */
    adds    r0, r7, #4;  bl _gps_2dig; cmp r0, #59; bhi .Lrmc_clear_utc; str r0, [sp, #4] /* ss */

    /* Parse dd, mm, yy */
    mov     r0, r9;      bl _gps_2dig; cmp r0, #31; bhi .Lrmc_clear_utc; mov r10, r0 /* dd */
    adds    r0, r9, #2;  bl _gps_2dig; cmp r0, #12; bhi .Lrmc_clear_utc; mov r11, r0 /* mon */
    adds    r0, r9, #4;  bl _gps_2dig; cmp r0, #99; bhi .Lrmc_clear_utc              /* yy in r0 */

    /* _sgu_ymd_to_epoch(yy=r0, mon=r11, day=r10, hr=r8, min=[sp+0], sec=[sp+4]) */
    mov     r1, r11
    mov     r2, r10
    mov     r3, r8
    bl      _sgu_ymd_to_epoch
    cmp     r0, #0; beq .Lrmc_clear_utc

    str     r0, [r4, #GPS_OFF_UTC_SEC]
    movs    r1, #1
    strb    r1, [r4, #GPS_OFF_HAS_UTC]
    ldr     r1, [sp, #8]
    str     r1, [r4, #GPS_OFF_RMC_AT_MS]
    b       .Lgn_yes

.Lrmc_clear_utc:
    movs    r0, #0
    strb    r0, [r4, #GPS_OFF_HAS_UTC]
    str     r0, [r4, #GPS_OFF_UTC_SEC]

.Lgn_yes:
    movs    r0, #1
    add     sp, sp, #132
    pop     {r4-r11, pc}
.Lgn_no:
    movs    r0, #0
    add     sp, sp, #132
    pop     {r4-r11, pc}
    .size mc_gps_parse_nmea, . - mc_gps_parse_nmea


/* u32 mc_gps_get_fresh_utc(const GpsState *g, u32 now_ms) -> utc_sec or 0 if stale/absent */
    .global mc_gps_get_fresh_utc
    .type mc_gps_get_fresh_utc, %function
    .thumb_func
mc_gps_get_fresh_utc:
    cmp     r0, #0; beq 1f
    ldrb    r2, [r0, #GPS_OFF_HAS_UTC]
    cmp     r2, #0; beq 1f
    ldr     r2, [r0, #GPS_OFF_RMC_AT_MS]
    subs    r1, r1, r2
    movw    r2, #GPS_FRESH_MS
    cmp     r1, r2
    bhs     1f
    ldr     r0, [r0, #GPS_OFF_UTC_SEC]
    bx      lr
1:
    movs    r0, #0
    bx      lr
    .size mc_gps_get_fresh_utc, . - mc_gps_get_fresh_utc
    .ltorg


/* ============================================================================
 * 4. Role-Split Russian UI + OTA Modal State Machine & Multi-Surface Renderer
 *    (firmware/ui/src/{input.rs, nav.rs, layout/}, zero ROM mocks!)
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

/* Page IDs for modal overlays */
.equ UI_PAGE_OTA_STATUS,        6
.equ UI_PAGE_BLE_PIN,           7
.equ UI_PAGE_OTA_PROMPT,        8

/* u32 mc_ui_btn_event(UiBtnState *b, u32 down, u32 now_ms) -> u32 intent
 * 0=NONE, 1=NEXT (short click), 2=BACK (double click <=280ms), 3=ACT (hold >=1000ms). */
    .global mc_ui_btn_event
    .type mc_ui_btn_event, %function
    .thumb_func
mc_ui_btn_event:
    cmp     r0, #0; beq .Lbtn_none
    ldrb    r3, [r0, #BTN_OFF_IS_DOWN]
    cmp     r1, #0
    beq     .Lbtn_up

    /* down == true */
    cmp     r3, #0
    bne     .Lbtn_held
    movs    r3, #1
    strb    r3, [r0, #BTN_OFF_IS_DOWN]
    str     r2, [r0, #BTN_OFF_DOWN_AT]
    b       .Lbtn_none

.Lbtn_held:
    ldrb    r3, [r0, #BTN_OFF_LONG_SENT]
    cmp     r3, #0
    bne     .Lbtn_none
    ldr     r3, [r0, #BTN_OFF_DOWN_AT]
    subs    r3, r2, r3
    movw    r12, #BTN_LONG_PRESS_MS
    cmp     r3, r12
    blo     .Lbtn_none
    movs    r3, #1
    strb    r3, [r0, #BTN_OFF_LONG_SENT]
    movs    r3, #0
    strb    r3, [r0, #BTN_OFF_CLICKS]
    movs    r0, #UI_INTENT_ACT
    bx      lr

.Lbtn_up:
    cmp     r3, #0
    beq     .Lbtn_idle
    movs    r3, #0
    strb    r3, [r0, #BTN_OFF_IS_DOWN]
    ldrb    r3, [r0, #BTN_OFF_LONG_SENT]
    cmp     r3, #0
    beq     1f
    movs    r3, #0
    strb    r3, [r0, #BTN_OFF_LONG_SENT]
    b       .Lbtn_none
1:
    ldrb    r3, [r0, #BTN_OFF_CLICKS]
    adds    r3, r3, #1
    str     r2, [r0, #BTN_OFF_LAST_UP]
    cmp     r3, #2
    blo     2f
    movs    r3, #0
    strb    r3, [r0, #BTN_OFF_CLICKS]
    movs    r0, #UI_INTENT_BACK
    bx      lr
2:
    strb    r3, [r0, #BTN_OFF_CLICKS]
    b       .Lbtn_none

.Lbtn_idle:
    ldrb    r3, [r0, #BTN_OFF_CLICKS]
    cmp     r3, #1
    bne     .Lbtn_none
    ldr     r3, [r0, #BTN_OFF_LAST_UP]
    subs    r3, r2, r3
    movw    r12, #BTN_MULTI_CLICK_MS
    cmp     r3, r12
    bls     .Lbtn_none
    movs    r3, #0
    strb    r3, [r0, #BTN_OFF_CLICKS]
    movs    r0, #UI_INTENT_NEXT
    bx      lr

.Lbtn_none:
    movs    r0, #UI_INTENT_NONE
    bx      lr
    .size mc_ui_btn_event, . - mc_ui_btn_event


/* u32 mc_ui_on_button(UiState *ui, u32 intent, u32 role, u32 now_ms) -> u32 action
 * u32 mc_ui_handle_intent(UiState *ui, u32 intent, u32 role, u32 now_ms) -> u32 action
 * Handles OTA confirmation modal (Hold=Accept -> g_ui_ota_decision=1, Click=Cancel -> 2),
 * OTA error dismissal, screen wake on AUTO mode, and role-split page navigation. */
    .global mc_ui_on_button
    .type mc_ui_on_button, %function
    .thumb_func
    .global mc_ui_handle_intent
    .type mc_ui_handle_intent, %function
    .thumb_func
mc_ui_on_button:
mc_ui_handle_intent:
    push    {r4-r6, lr}
    cmp     r0, #0; beq .Lhi_none
    cmp     r1, #UI_INTENT_NONE; beq .Lhi_none

    /* Check active OTA modal state first (auto-wakes even in OFF/dark AUTO!) */
    ldr     r6, =g_ui_ota_state
    cmp     r6, #0
    beq     .Lhi_no_ota
    ldrb    r4, [r6]
    cmp     r4, #OTA_UI_IDLE
    beq     .Lhi_no_ota

    /* Refresh press & lit_until timer while modal is visible */
    str     r3, [r0, #UI_OFF_LAST_PRESS]
    ldr     r5, [r0, #UI_OFF_TIMEOUT_MS]
    cmp     r5, #0
    it      eq
    movweq  r5, #UI_DEFAULT_TIMEOUT_MS
    adds    r5, r3, r5
    str     r5, [r0, #UI_OFF_LIT_UNTIL]
    movs    r5, #0
    strb    r5, [r0, #UI_OFF_WAKING]

    cmp     r4, #OTA_UI_PROMPT
    bne     .Lhi_ota_nonprompt

    /* OTA_UI_PROMPT: Hold (ACT=3) -> Accept (1); Click (NEXT/BACK) -> Reject (2) & dismiss */
    ldr     r5, =g_ui_ota_decision
    cmp     r1, #UI_INTENT_ACT
    bne     .Lhi_ota_reject
    cmp     r5, #0
    beq     1f
    movs    r4, #OTA_DECISION_ACCEPT
    strb    r4, [r5]
1:  movs    r0, #UI_ACTION_OTA_ACCEPT
    pop     {r4-r6, pc}

.Lhi_ota_reject:
    cmp     r5, #0
    beq     2f
    movs    r4, #OTA_DECISION_REJECT
    strb    r4, [r5]
2:  movs    r4, #OTA_UI_IDLE
    strb    r4, [r6]
    movs    r0, #UI_ACTION_OTA_REJECT
    pop     {r4-r6, pc}

.Lhi_ota_nonprompt:
    cmp     r4, #OTA_UI_ERROR
    bne     .Lhi_none               /* RECEIVING / VERIFYING / READY block page nav */
    movs    r4, #OTA_UI_IDLE
    strb    r4, [r6]                /* Click/hold dismisses OTA error overlay */
    b       .Lhi_none

.Lhi_no_ota:
    /* Determine page count by role */
    movs    r4, #UI_RPTR_PAGES
    cmp     r2, #MC_ADV_TYPE_CHAT
    it      eq
    moveq   r4, #UI_COMP_PAGES

    /* Check screen mode & wake if AUTO */
    ldrb    r5, [r0, #UI_OFF_MODE]
    cmp     r5, #UI_MODE_OFF; beq .Lhi_none
    str     r3, [r0, #UI_OFF_LAST_PRESS]
    cmp     r5, #UI_MODE_AUTO
    bne     .Lhi_step
    ldr     r5, [r0, #UI_OFF_TIMEOUT_MS]
    cmp     r5, #0
    it      eq
    movweq  r5, #UI_DEFAULT_TIMEOUT_MS
    ldr     r12, [r0, #UI_OFF_LIT_UNTIL]
    adds    r5, r3, r5
    str     r5, [r0, #UI_OFF_LIT_UNTIL]
    /* If screen was dark (now >= prev lit_until), this press only wakes it */
    cmp     r3, r12
    bhs     .Lhi_none

.Lhi_step:
    ldrb    r5, [r0, #UI_OFF_PAGE_IDX]
    cmp     r1, #UI_INTENT_NEXT
    bne     1f
    adds    r5, r5, #1
    cmp     r5, r4
    it      hs
    movhs   r5, #0
    strb    r5, [r0, #UI_OFF_PAGE_IDX]
    b       .Lhi_none
1:
    cmp     r1, #UI_INTENT_BACK
    bne     2f
    cmp     r5, #0
    ite     eq
    subeq   r5, r4, #1
    subne   r5, r5, #1
    strb    r5, [r0, #UI_OFF_PAGE_IDX]
    b       .Lhi_none
2:
    cmp     r1, #UI_INTENT_ACT
    bne     .Lhi_none
    adds    r0, r5, #1              /* action = page_idx + 1 */
    pop     {r4-r6, pc}
.Lhi_none:
    movs    r0, #0
    pop     {r4-r6, pc}
    .size mc_ui_handle_intent, . - mc_ui_handle_intent
    .ltorg


/* ============================================================================
 * 5. Multi-Surface meshcore-rs Grade UI Engine (Pure ARM Thumb-2)
 *      mode 0: 128x64  SSD1306 Monochrome OLED (paged 8x128 B, 1=lit)
 *      mode 1: 160x80  ST7735  Colour IPS TFT  (Heltec T096, RGB565 BE16)
 *      mode 2: 240x135 ST7789  Colour IPS TFT  (Heltec T114, RGB565 BE16)
 *      mode 3: 200x200 SSD1681 Square E-Paper  (LilyGO T-Echo, 1=paper, 0=ink)
 *      mode 4: 250x122 SSD1680 Wide E-Paper    (MeshPocket / Paper, 1=paper, 0=ink)
 * ============================================================================ */

/* Canvas context offsets (32 bytes on stack) */
.equ CV_BUF,            0       /* u8 *buf */
.equ CV_W,              4       /* u16 width */
.equ CV_H,              6       /* u16 height */
.equ CV_BY0,            8       /* u16 band_y0 */
.equ CV_BY1,            10      /* u16 band_y1 */
.equ CV_MODE,           12      /* u8  0..4 */
.equ CV_SCALE,          13      /* u8  1..3 */
.equ CV_STRIDE,         14      /* u16 bytes per row */
.equ CV_FG,             16      /* u16 primary ink / RGB565 */
.equ CV_BG,             18      /* u16 paper / RGB565 */
.equ CV_ACC,            20      /* u16 role accent RGB565 */
.equ CV_DIM,            22      /* u16 muted slate RGB565 */
.equ CV_CARDBG,         24      /* u16 card fill RGB565 */
.equ CV_CARDBD,         26      /* u16 card border RGB565 */
.equ CV_XMAX,           28      /* u16 right text clip x */
.equ CV_PAD,            30      /* u16 reserved */

/* RGB565 Dark-Instrument Theme Palette (native u16; byte-swapped on write) */
.equ COL_TFT_BG,        0x0862  /* #080C14 deep obsidian */
.equ COL_TFT_HDR,       0x10E4  /* #101C24 dark header bar */
.equ COL_TFT_CARDBG,    0x10E5  /* #111D2B elevated card surface */
.equ COL_TFT_CARDBD,    0x29EB  /* #293D5A subtle card border */
.equ COL_TFT_FG,        0xF7BE  /* #F0F6FC crisp ice white */
.equ COL_TFT_DIM,       0x8D39  /* #8CA6CC cool slate label */
.equ COL_TFT_COMP,      0x073F  /* #00E5FF electric cyan (Companion) */
.equ COL_TFT_RPTR,      0x072E  /* #00E676 vivid emerald (Repeater) */
.equ COL_TFT_AMBER,     0xFD80  /* #FFB300 warm amber (OTA) */
.equ COL_TFT_RED,       0xFA8A  /* #FF5252 coral red (OTA error) */
.equ COL_TFT_BLE,       0x2BDF  /* #297BFF bluetooth badge */
.equ COL_TFT_BAROFF,    0x2189  /* #21304A inactive meter bar */
.equ COL_TFT_DARKTXT,   0x0841  /* #080808 dark text on bright pills */

    .bss
    .align 2
g_ui_last_st:   .word 0
g_ui_last_node: .word 0
g_ui_last_ms:   .word 0

    .text

/* ----------------------------------------------------------------------------
 * Low-level clipped pixel & horizontal span rasterizer
 * ---------------------------------------------------------------------------- */

/* void _cv_hline(CvCtx *ctx=r0, i32 x0=r1, i32 x1_excl=r2, i32 y=r3, u32 col=sp[0]) */
    .type _cv_hline, %function
    .thumb_func
_cv_hline:
    push    {r4-r7, lr}             /* 20B -> col at [sp, #20] */
    cmp     r3, #0; blt .Lhl_out
    ldrh    r4, [r0, #CV_BY0]
    cmp     r3, r4; blt .Lhl_out
    ldrh    r5, [r0, #CV_BY1]
    cmp     r3, r5; bge .Lhl_out

    cmp     r1, #0; it lt; movlt r1, #0
    ldrh    r5, [r0, #CV_W]
    cmp     r2, r5; it gt; movgt r2, r5
    cmp     r1, r2; bge .Lhl_out

    ldr     r6, [sp, #20]           /* col16 */
    ldrb    r5, [r0, #CV_MODE]
    ldr     r7, [r0, #CV_BUF]
    cmp     r5, #0
    beq     .Lhl_oled
    cmp     r5, #3
    bhs     .Lhl_epd

    /* Mode 1 & 2: RGB565 Big-Endian (2 bytes/px) */
    subs    r3, r3, r4              /* local_y = y - band_y0 */
    ldrh    r4, [r0, #CV_STRIDE]
    mla     r7, r3, r4, r7
    rev16   r6, r6
    add     r4, r7, r1, lsl #1
    subs    r5, r2, r1
1:
    strh    r6, [r4], #2
    subs    r5, r5, #1
    bne     1b
    pop     {r4-r7, pc}

.Lhl_oled:
    /* Mode 0: SSD1306 128x64 vertical pages: fb[(y>>3)*128 + x], bit (y&7) */
    lsrs    r4, r3, #3
    add     r7, r7, r4, lsl #7
    and     r3, r3, #7
    movs    r4, #1
    lsl     r4, r4, r3
    cmp     r6, #0
    beq     3f
2:
    ldrb    r5, [r7, r1]
    orr     r5, r5, r4
    strb    r5, [r7, r1]
    adds    r1, r1, #1
    cmp     r1, r2
    blo     2b
    pop     {r4-r7, pc}
3:
    ldrb    r5, [r7, r1]
    bic     r5, r5, r4
    strb    r5, [r7, r1]
    adds    r1, r1, #1
    cmp     r1, r2
    blo     3b
    pop     {r4-r7, pc}

.Lhl_epd:
    /* Mode 3 & 4: E-Paper row-major MSB-left; col!=0 => INK (0), col==0 => PAPER (1) */
    subs    r3, r3, r4
    ldrh    r4, [r0, #CV_STRIDE]
    mla     r7, r3, r4, r7
4:
    lsrs    r3, r1, #3
    and     r4, r1, #7
    movs    r5, #0x80
    lsr     r5, r5, r4
    ldrb    r4, [r7, r3]
    cmp     r6, #0
    ite     ne
    bicne   r4, r4, r5
    orreq   r4, r4, r5
    strb    r4, [r7, r3]
    adds    r1, r1, #1
    cmp     r1, r2
    blo     4b

.Lhl_out:
    pop     {r4-r7, pc}

/* void _cv_pset(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, u32 col=r3) */
    .type _cv_pset, %function
    .thumb_func
_cv_pset:
    push    {r3, lr}
    mov     r3, r2
    adds    r2, r1, #1
    bl      _cv_hline
    pop     {r3, pc}

/* void _cv_fill_rect(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, i32 w=r3, i32 h=[sp+0], u32 col=[sp+4]) */
    .type _cv_fill_rect, %function
    .thumb_func
_cv_fill_rect:
    push    {r4-r9, lr}             /* 28B */
    sub     sp, sp, #12             /* +12 = 40B; h=[sp,#40], col=[sp,#44] */
    ldr     r8, [sp, #40]           /* h */
    ldr     r9, [sp, #44]           /* col */
    cmp     r3, #0; ble .Lfr_done
    cmp     r8, #0; ble .Lfr_done
    mov     r4, r0                  /* ctx */
    mov     r5, r1                  /* x0 */
    adds    r6, r1, r3              /* x1 */
    mov     r7, r2                  /* cur_y */
    adds    r8, r2, r8              /* y1 */
    ldrh    r0, [r4, #CV_BY0]
    cmp     r7, r0; it lt; movlt r7, r0
    ldrh    r0, [r4, #CV_BY1]
    cmp     r8, r0; it gt; movgt r8, r0
    str     r9, [sp, #0]
1:
    cmp     r7, r8; bge .Lfr_done
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r7
    bl      _cv_hline
    adds    r7, r7, #1
    b       1b
.Lfr_done:
    add     sp, sp, #12
    pop     {r4-r9, pc}

/* void _cv_round_fill(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, i32 w=r3, i32 h=[sp+0], u32 col=[sp+4]) */
    .type _cv_round_fill, %function
    .thumb_func
_cv_round_fill:
    push    {r4-r9, lr}
    sub     sp, sp, #12
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldr     r8, [sp, #40]           /* h */
    ldr     r9, [sp, #44]           /* col */
    cmp     r7, #4; blt .Lrf_plain
    cmp     r8, #4; blt .Lrf_plain

    movs    r0, #0
.Lrf_lp:
    cmp     r0, r8; bge .Lrf_done
    movs    r1, #0
    cmp     r0, #0; beq .Lrf_in1
    subs    r2, r8, #1
    cmp     r0, r2; beq .Lrf_in1
    cmp     r8, #16; blt .Lrf_draw
    cmp     r0, #1; beq .Lrf_in2
    subs    r2, r8, #2
    cmp     r0, r2; bne .Lrf_draw
.Lrf_in2:
    movs    r1, #1
    b       .Lrf_draw
.Lrf_in1:
    movs    r1, #1
    cmp     r8, #16
    it      ge
    movge   r1, #2
.Lrf_draw:
    str     r0, [sp, #4]
    str     r9, [sp, #0]
    adds    r3, r6, r0
    add     r2, r5, r7
    subs    r2, r2, r1
    adds    r1, r5, r1
    mov     r0, r4
    bl      _cv_hline
    ldr     r0, [sp, #4]
    adds    r0, r0, #1
    b       .Lrf_lp

.Lrf_plain:
    str     r8, [sp, #0]
    str     r9, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      _cv_fill_rect
.Lrf_done:
    add     sp, sp, #12
    pop     {r4-r9, pc}

/* void _cv_stroke_round(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, i32 w=r3, i32 h=[sp+0], u32 col=[sp+4]) */
    .type _cv_stroke_round, %function
    .thumb_func
_cv_stroke_round:
    push    {r4-r9, lr}
    sub     sp, sp, #12
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldr     r8, [sp, #40]           /* h */
    ldr     r9, [sp, #44]           /* col */
    cmp     r7, #3; blt .Lsr_done
    cmp     r8, #3; blt .Lsr_done

    str     r9, [sp, #0]
    adds    r1, r5, #1
    add     r2, r5, r7
    subs    r2, r2, #1
    mov     r3, r6
    mov     r0, r4
    bl      _cv_hline

    str     r9, [sp, #0]
    adds    r1, r5, #1
    add     r2, r5, r7
    subs    r2, r2, #1
    add     r3, r6, r8
    subs    r3, r3, #1
    mov     r0, r4
    bl      _cv_hline

    subs    r0, r8, #2
    str     r0, [sp, #0]
    str     r9, [sp, #4]
    mov     r0, r4
    mov     r1, r5
    adds    r2, r6, #1
    movs    r3, #1
    bl      _cv_fill_rect

    subs    r0, r8, #2
    str     r0, [sp, #0]
    str     r9, [sp, #4]
    mov     r0, r4
    add     r1, r5, r7
    subs    r1, r1, #1
    adds    r2, r6, #1
    movs    r3, #1
    bl      _cv_fill_rect
.Lsr_done:
    add     sp, sp, #12
    pop     {r4-r9, pc}

/* void _cv_card(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, i32 w=r3, i32 h=[sp+0]) */
    .type _cv_card, %function
    .thumb_func
_cv_card:
    push    {r4-r8, lr}
    sub     sp, sp, #8
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldr     r8, [sp, #32]
    ldrb    r0, [r4, #CV_MODE]
    cmp     r0, #0
    beq     .Lcd_done
    cmp     r0, #3
    bhs     .Lcd_border

    ldrh    r0, [r4, #CV_CARDBG]
    str     r8, [sp, #0]
    str     r0, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      _cv_round_fill

.Lcd_border:
    ldrh    r0, [r4, #CV_CARDBD]
    str     r8, [sp, #0]
    str     r0, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      _cv_stroke_round
.Lcd_done:
    add     sp, sp, #8
    pop     {r4-r8, pc}

/* ----------------------------------------------------------------------------
 * Typography Engine: UTF-8 (ASCII + Upper/Lower Cyrillic + Middle Dot + Emoji)
 * with Scale2x diagonal smoothing at 2x/3x and proportional punctuation!
 * ---------------------------------------------------------------------------- */

/* Decode one UTF-8 codepoint from *str_ptr (r0):
 * Returns: r0 = next_str_ptr, r1 = glyph5_ptr, r2 = base_adv_1x (4 or 6) */
    .type _cv_next_glyph, %function
    .thumb_func
_cv_next_glyph:
    ldrb    r1, [r0], #1
    cmp     r1, #0
    bne     1f
    subs    r0, r0, #1
    movs    r1, #0
    movs    r2, #0
    bx      lr
1:
    cmp     r1, #0xD0; beq .Lng_d0
    cmp     r1, #0xD1; beq .Lng_d1
    cmp     r1, #0xC2; beq .Lng_c2
    cmp     r1, #0xE2; beq .Lng_e2
    cmp     r1, #0xF0; blo .Lng_chk_e0
    cmp     r1, #0xF7; bhi .Lng_unk
    movs    r3, #3
2:  ldrb    r2, [r0]
    and     r2, r2, #0xC0
    cmp     r2, #0x80; bne 3f
    adds    r0, r0, #1
    subs    r3, r3, #1; bne 2b
3:  ldr     r1, =.Lglyph_flame_5x7
    movs    r2, #6
    bx      lr

.Lng_c2:
    ldrb    r2, [r0]
    cmp     r2, #0; beq .Lng_unk
    adds    r0, r0, #1
    cmp     r2, #0xB7; bne .Lng_unk
    ldr     r1, =.Lglyph_middot_5x7
    movs    r2, #4
    bx      lr

.Lng_e2:
    movs    r3, #2
4:  ldrb    r2, [r0]
    and     r2, r2, #0xC0
    cmp     r2, #0x80; bne 5f
    adds    r0, r0, #1
    subs    r3, r3, #1; bne 4b
5:  ldr     r1, =.Lglyph_middot_5x7
    movs    r2, #4
    bx      lr

.Lng_chk_e0:
    cmp     r1, #0xE0; blo .Lng_ascii
    cmp     r1, #0xEF; bhi .Lng_unk
    movs    r3, #2
6:  ldrb    r2, [r0]
    and     r2, r2, #0xC0
    cmp     r2, #0x80; bne .Lng_unk
    adds    r0, r0, #1
    subs    r3, r3, #1; bne 6b
    b       .Lng_unk

.Lng_ascii:
    cmp     r1, #0x20; blo .Lng_unk
    cmp     r1, #0x7E; bhi .Lng_unk
    movs    r2, #6
    cmp     r1, #' '; it eq; moveq r2, #4
    cmp     r1, #'.'; it eq; moveq r2, #4
    cmp     r1, #':'; it eq; moveq r2, #4
    cmp     r1, #'!'; it eq; moveq r2, #4
    cmp     r1, #','; it eq; moveq r2, #4
    subs    r1, r1, #0x20
    ldr     r3, =.Lfont_ascii_5x7
    add     r3, r3, r1, lsl #2
    add     r1, r3, r1
    bx      lr

.Lng_d0:
    ldrb    r2, [r0]
    cmp     r2, #0; beq .Lng_unk
    adds    r0, r0, #1
    cmp     r2, #0x81
    bne     7f
    movs    r2, #32                 /* Ё */
    b       .Lng_cyr_up
7:  cmp     r2, #0x90; blo .Lng_unk
    cmp     r2, #0xAF; bhi 8f
    subs    r2, r2, #0x90           /* А..Я -> 0..31 */
    b       .Lng_cyr_up
8:  cmp     r2, #0xB0; blo .Lng_unk
    cmp     r2, #0xBF; bhi .Lng_unk
    subs    r2, r2, #0xB0           /* а..п -> 0..15 */
    b       .Lng_cyr_lo

.Lng_d1:
    ldrb    r2, [r0]
    cmp     r2, #0; beq .Lng_unk
    adds    r0, r0, #1
    cmp     r2, #0x91
    bne     9f
    movs    r2, #32                 /* ё */
    b       .Lng_cyr_lo
9:  cmp     r2, #0x80; blo .Lng_unk
    cmp     r2, #0x8F; bhi .Lng_unk
    subs    r2, r2, #0x80
    adds    r2, r2, #16             /* р..я -> 16..31 */
    b       .Lng_cyr_lo

.Lng_cyr_up:
    ldr     r3, =.Lfont_cyr_5x7
    add     r3, r3, r2, lsl #2
    add     r1, r3, r2
    movs    r2, #6
    bx      lr

.Lng_cyr_lo:
    ldr     r3, =.Lfont_cyr_lo_5x7
    add     r3, r3, r2, lsl #2
    add     r1, r3, r2
    movs    r2, #6
    bx      lr

.Lng_unk:
    ldr     r1, =(.Lfont_ascii_5x7 + 31 * 5)
    movs    r2, #6
    bx      lr
    .ltorg

/* u32 _cv_utf8_width(const char *s=r0, u32 scale=r1) -> pixel width */
    .type _cv_utf8_width, %function
    .thumb_func
_cv_utf8_width:
    push    {r4-r6, lr}
    mov     r4, r1
    movs    r5, #0
    movs    r6, #0
    cmp     r0, #0; beq 2f
1:
    bl      _cv_next_glyph
    cmp     r1, #0; beq 2f
    adds    r5, r5, r2
    adds    r6, r6, #1
    b       1b
2:
    cmp     r6, #0
    it      hi
    subhi   r5, r5, #1
    mul     r0, r5, r4
    pop     {r4-r6, pc}

/* Helper: test bit (col=r1, row=r2) in glyph5_ptr (r0) -> r0 = 0 or 1 */
    .type _gl_bit, %function
    .thumb_func
_gl_bit:
    cmp     r1, #0; blt 1f
    cmp     r1, #5; bge 1f
    cmp     r2, #0; blt 1f
    cmp     r2, #7; bge 1f
    ldrb    r3, [r0, r1]
    lsrs    r3, r3, r2
    and     r0, r3, #1
    bx      lr
1:
    movs    r0, #0
    bx      lr

/* void _cv_draw_glyph(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, const u8 *glyph5=r3, u32 col=[sp+0]) */
    .type _cv_draw_glyph, %function
    .thumb_func
_cv_draw_glyph:
    push    {r4-r11, lr}            /* 36B */
    sub     sp, sp, #12             /* +12 = 48B; col at [sp, #48] */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldr     r8, [sp, #48]
    ldrb    r9, [r4, #CV_SCALE]
    cmp     r9, #0; it eq; moveq r9, #1

    movs    r0, #7
    mla     r0, r0, r9, r6
    ldrh    r1, [r4, #CV_BY0]
    cmp     r0, r1; ble .Ldg_done
    ldrh    r1, [r4, #CV_BY1]
    cmp     r6, r1; bge .Ldg_done

    cmp     r9, #1
    bne     .Ldg_scaled

    movs    r10, #0
1:
    ldrb    r11, [r7, r10]
    cmp     r11, #0; beq 4f
    movs    r0, #0
2:
    lsrs    r1, r11, r0
    tst     r1, #1; beq 3f
    str     r0, [sp, #0]
    add     r1, r5, r10
    add     r2, r6, r0
    mov     r0, r4
    mov     r3, r8
    bl      _cv_pset
    ldr     r0, [sp, #0]
3:
    adds    r0, r0, #1
    cmp     r0, #7; blo 2b
4:
    adds    r10, r10, #1
    cmp     r10, #5; blo 1b
    b       .Ldg_done

.Ldg_scaled:
    movs    r10, #0
.Ldg_sc_col:
    movs    r11, #0
.Ldg_sc_row:
    mov     r0, r7; mov r1, r10; mov r2, r11
    bl      _gl_bit
    cmp     r0, #0
    beq     .Ldg_sc_smooth

    str     r9, [sp, #0]
    str     r8, [sp, #4]
    mov     r0, r4
    mla     r1, r10, r9, r5
    mla     r2, r11, r9, r6
    mov     r3, r9
    bl      _cv_fill_rect
    b       .Ldg_sc_next

.Ldg_sc_smooth:
    mov     r0, r7; sub r1, r10, #1; mov r2, r11; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_tr
    mov     r0, r7; mov r1, r10; sub r2, r11, #1; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_tr
    mov     r0, r7; sub r1, r10, #1; sub r2, r11, #1; bl _gl_bit
    cmp     r0, #0; bne .Ldg_chk_tr
    mov     r0, r4; mla r1, r10, r9, r5; mla r2, r11, r9, r6; mov r3, r8
    bl      _cv_pset

.Ldg_chk_tr:
    mov     r0, r7; add r1, r10, #1; mov r2, r11; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_bl
    mov     r0, r7; mov r1, r10; sub r2, r11, #1; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_bl
    mov     r0, r7; add r1, r10, #1; sub r2, r11, #1; bl _gl_bit
    cmp     r0, #0; bne .Ldg_chk_bl
    mov     r0, r4; mla r1, r10, r9, r5; add r1, r1, r9; subs r1, r1, #1
    mla     r2, r11, r9, r6; mov r3, r8
    bl      _cv_pset

.Ldg_chk_bl:
    mov     r0, r7; sub r1, r10, #1; mov r2, r11; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_br
    mov     r0, r7; mov r1, r10; add r2, r11, #1; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_br
    mov     r0, r7; sub r1, r10, #1; add r2, r11, #1; bl _gl_bit
    cmp     r0, #0; bne .Ldg_chk_br
    mov     r0, r4; mla r1, r10, r9, r5
    mla     r2, r11, r9, r6; add r2, r2, r9; subs r2, r2, #1; mov r3, r8
    bl      _cv_pset

.Ldg_chk_br:
    mov     r0, r7; add r1, r10, #1; mov r2, r11; bl _gl_bit
    cmp     r0, #0; beq .Ldg_sc_next
    mov     r0, r7; mov r1, r10; add r2, r11, #1; bl _gl_bit
    cmp     r0, #0; beq .Ldg_sc_next
    mov     r0, r7; add r1, r10, #1; add r2, r11, #1; bl _gl_bit
    cmp     r0, #0; bne .Ldg_sc_next
    mov     r0, r4; mla r1, r10, r9, r5; add r1, r1, r9; subs r1, r1, #1
    mla     r2, r11, r9, r6; add r2, r2, r9; subs r2, r2, #1; mov r3, r8
    bl      _cv_pset

.Ldg_sc_next:
    adds    r11, r11, #1
    cmp     r11, #7; blo .Ldg_sc_row
    adds    r10, r10, #1
    cmp     r10, #5; blo .Ldg_sc_col

.Ldg_done:
    add     sp, sp, #12
    pop     {r4-r11, pc}

/* i32 _cv_text_col(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, const char *s=r3, u32 col=[sp+0]) -> end_x */
    .type _cv_text_col, %function
    .thumb_func
_cv_text_col:
    push    {r4-r10, lr}            /* 32B */
    sub     sp, sp, #16             /* +16 = 48B; col at [sp, #48] */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldr     r8, [sp, #48]
    cmp     r7, #0; beq .Ltc_done
    ldrb    r9, [r4, #CV_SCALE]
    cmp     r9, #0; it eq; moveq r9, #1
    ldrh    r10, [r4, #CV_XMAX]
.Ltc_lp:
    mov     r0, r7
    bl      _cv_next_glyph
    cmp     r1, #0; beq .Ltc_done
    mov     r7, r0
    subs    r0, r2, #1
    mla     r0, r0, r9, r5
    cmp     r0, r10; bhi .Ltc_done
    mul     r2, r2, r9
    str     r2, [sp, #8]
    str     r8, [sp, #0]
    mov     r3, r1
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    bl      _cv_draw_glyph
    ldr     r2, [sp, #8]
    adds    r5, r5, r2
    b       .Ltc_lp
.Ltc_done:
    mov     r0, r5
    add     sp, sp, #16
    pop     {r4-r10, pc}

    .type _cv_text_fg, %function
    .thumb_func
_cv_text_fg:
    push    {r4, lr}
    sub     sp, sp, #8
    ldrh    r4, [r0, #CV_FG]
    str     r4, [sp, #0]
    bl      _cv_text_col
    add     sp, sp, #8
    pop     {r4, pc}

    .type _cv_right_col, %function
    .thumb_func
_cv_right_col:
    push    {r4-r7, lr}
    sub     sp, sp, #12
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldrb    r1, [r4, #CV_SCALE]
    mov     r0, r7
    bl      _cv_utf8_width
    subs    r1, r5, r0
    cmp     r1, #0; it lt; movlt r1, #0
    ldrh    r2, [r4, #CV_XMAX]
    strh    r5, [r4, #CV_XMAX]
    str     r2, [sp, #4]
    ldr     r0, [sp, #32]
    str     r0, [sp, #0]
    mov     r0, r4
    mov     r2, r6
    mov     r3, r7
    bl      _cv_text_col
    ldr     r2, [sp, #4]
    strh    r2, [r4, #CV_XMAX]
    add     sp, sp, #12
    pop     {r4-r7, pc}

    .type _cv_center_col, %function
    .thumb_func
_cv_center_col:
    push    {r4-r7, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldrb    r1, [r4, #CV_SCALE]
    mov     r0, r7
    bl      _cv_utf8_width
    lsrs    r0, r0, #1
    subs    r1, r5, r0
    cmp     r1, #0; it lt; movlt r1, #0
    ldr     r0, [sp, #32]
    str     r0, [sp, #0]
    mov     r0, r4; mov r2, r6; mov r3, r7
    bl      _cv_text_col
    add     sp, sp, #12
    pop     {r4-r7, pc}

/* void _cv_kv_row(CvCtx *ctx=r0, i32 x0=r1, i32 x1=r2, i32 y=r3, const char *lbl=[sp+0], const char *val=[sp+4]) */
    .type _cv_kv_row, %function
    .thumb_func
_cv_kv_row:
    push    {r4-r9, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldr     r8, [sp, #40]
    ldr     r9, [sp, #44]

    ldrh    r0, [r4, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r4; mov r1, r6; mov r2, r7; mov r3, r9
    bl      _cv_right_col

    ldrb    r1, [r4, #CV_SCALE]
    mov     r0, r9
    bl      _cv_utf8_width
    subs    r0, r6, r0
    subs    r0, r0, #4
    cmp     r0, r5; it lt; movlt r0, r5
    ldrh    r1, [r4, #CV_XMAX]
    str     r1, [sp, #4]
    strh    r0, [r4, #CV_XMAX]

    ldrh    r0, [r4, #CV_DIM]
    str     r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r7; mov r3, r8
    bl      _cv_text_col

    ldr     r1, [sp, #4]
    strh    r1, [r4, #CV_XMAX]
    add     sp, sp, #12
    pop     {r4-r9, pc}

/* u32 _cv_draw_wrapped(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, i32 max_w=r3,
 *                      u32 step_and_lines=[sp+0], const char *text=[sp+4])
 * step_and_lines = line_step | (max_lines << 16). UTF-8 safe pixel word-wrap! */
    .type _cv_draw_wrapped, %function
    .thumb_func
_cv_draw_wrapped:
    push    {r4-r11, lr}            /* 36B */
    sub     sp, sp, #124            /* +124 = 160B (8B aligned)
                                     * [sp+0..7]: call args / fit_ptr [4]
                                     * [sp+8]:    last_space_ptr
                                     * [sp+12]:   line_idx
                                     * [sp+16]:   max_lines
                                     * [sp+20]:   next_start
                                     * [sp+24..123]: 100B UTF-8 line buffer */
    mov     r4, r0                  /* ctx */
    mov     r5, r1                  /* x */
    mov     r6, r2                  /* y */
    mov     r7, r3                  /* max_w */
    ldr     r0, [sp, #160]          /* step_and_lines */
    uxth    r8, r0                  /* line_step */
    lsrs    r0, r0, #16
    str     r0, [sp, #16]           /* max_lines */
    ldr     r9, [sp, #164]          /* text */
    movs    r0, #0
    str     r0, [sp, #12]           /* line_idx = 0 */
    cmp     r9, #0; beq .Ldw_done

.Ldw_line_lp:
    ldr     r0, [sp, #12]
    ldr     r1, [sp, #16]
    cmp     r0, r1; bhs .Ldw_done

    /* Skip leading spaces / CR */
1:  ldrb    r0, [r9]
    cmp     r0, #' '; beq 2f
    cmp     r0, #'\r'; bne 3f
2:  adds    r9, r9, #1; b 1b
3:  cmp     r0, #0; beq .Ldw_done
    cmp     r0, #'\n'
    bne     4f
    adds    r9, r9, #1
    adds    r6, r6, r8
    ldr     r0, [sp, #12]; adds r0, r0, #1; str r0, [sp, #12]
    b       .Ldw_line_lp
4:
    mov     r10, r9                 /* scan_p */
    movs    r11, #0                 /* cur_w */
    str     r11, [sp, #8]           /* last_space_ptr = 0 */
    str     r9, [sp, #4]            /* fit_ptr = text */

.Ldw_scan:
    ldrb    r0, [r10]
    cmp     r0, #0
    bne     5f
    mov     r1, r10                 /* end_p */
    str     r10, [sp, #20]          /* next_start */
    b       .Ldw_emit
5:  cmp     r0, #'\n'
    bne     6f
    mov     r1, r10
    adds    r0, r10, #1
    str     r0, [sp, #20]
    b       .Ldw_emit
6:  cmp     r0, #' '
    it      eq
    streq   r10, [sp, #8]

    mov     r0, r10
    bl      _cv_next_glyph          /* r0 = next_p, r2 = adv_1x */
    ldrb    r3, [r4, #CV_SCALE]
    cmp     r3, #0; it eq; moveq r3, #1
    subs    r1, r2, #1
    mla     r1, r1, r3, r11         /* right_edge */
    cmp     r1, r7
    bgt     .Ldw_wrap
    mla     r11, r2, r3, r11
    str     r0, [sp, #4]            /* fit_ptr = next_p */
    mov     r10, r0
    b       .Ldw_scan

.Ldw_wrap:
    /* Prefer breaking at last_space_ptr if another line remains */
    ldr     r1, [sp, #12]
    adds    r1, r1, #1
    ldr     r2, [sp, #16]
    cmp     r1, r2
    bhs     .Ldw_hard
    ldr     r1, [sp, #8]            /* last_space_ptr */
    cmp     r1, #0
    beq     .Ldw_hard
    adds    r2, r1, #1
    str     r2, [sp, #20]
    b       .Ldw_emit

.Ldw_hard:
    ldr     r1, [sp, #4]            /* fit_ptr */
    cmp     r1, r9
    it      eq
    moveq   r1, r0                  /* ensure >=1 codepoint progress */
    str     r1, [sp, #20]

.Ldw_emit:
    /* Copy [r9 .. r1) into [sp+24..123] (max 96 bytes) */
    subs    r2, r1, r9
    cmp     r2, #96; it hi; movhi r2, #96
    add     r3, sp, #24
    movs    r0, #0
7:  cmp     r0, r2; bhs 8f
    ldrb    r12, [r9, r0]
    strb    r12, [r3, r0]
    adds    r0, r0, #1
    b       7b
8:  movs    r12, #0
    strb    r12, [r3, r0]

    ldrh    r10, [r4, #CV_XMAX]
    adds    r0, r5, r7
    ldrh    r1, [r4, #CV_W]
    cmp     r0, r1; it gt; movgt r0, r1
    strh    r0, [r4, #CV_XMAX]
    mov     r0, r4; mov r1, r5; mov r2, r6; add r3, sp, #24
    bl      _cv_text_fg
    strh    r10, [r4, #CV_XMAX]

    adds    r6, r6, r8
    ldr     r9, [sp, #20]
    ldr     r0, [sp, #12]; adds r0, r0, #1; str r0, [sp, #12]
    b       .Ldw_line_lp

.Ldw_done:
    ldr     r0, [sp, #12]
    add     sp, sp, #124
    pop     {r4-r11, pc}
    .ltorg

/* ----------------------------------------------------------------------------
 * Number, Unit & State Formatters (Zero Mocks!)
 * ---------------------------------------------------------------------------- */

    .type _fmt_chr, %function
    .thumb_func
_fmt_chr:
    strb    r1, [r0], #1
    movs    r2, #0
    strb    r2, [r0]
    bx      lr

    .type _fmt_cstr, %function
    .thumb_func
_fmt_cstr:
1:  ldrb    r2, [r1], #1
    strb    r2, [r0], #1
    cmp     r2, #0
    bne     1b
    subs    r0, r0, #1
    bx      lr

/* Copy up to r2 bytes of UTF-8 string r1 into r0 without splitting multi-byte char -> end_p */
    .type _fmt_utf8_trunc, %function
    .thumb_func
_fmt_utf8_trunc:
    push    {r4-r6, lr}
    mov     r4, r0                  /* dst */
    mov     r5, r1                  /* src */
    mov     r6, r2                  /* max_bytes */
    cmp     r5, #0; beq 3f
1:  ldrb    r0, [r5]
    cmp     r0, #0; beq 3f
    movs    r1, #1
    cmp     r0, #0xC0; blo 2f
    movs    r1, #2
    cmp     r0, #0xE0; blo 2f
    movs    r1, #3
    cmp     r0, #0xF0; blo 2f
    movs    r1, #4
2:  cmp     r1, r6; bhi 3f
    subs    r6, r6, r1
4:  ldrb    r0, [r5], #1
    strb    r0, [r4], #1
    subs    r1, r1, #1
    bne     4b
    b       1b
3:  movs    r0, #0
    strb    r0, [r4]
    mov     r0, r4
    pop     {r4-r6, pc}

    .type _fmt_u32_p, %function
    .thumb_func
_fmt_u32_p:
    push    {r4, lr}
    mov     r4, r0
    mov     r0, r1
    mov     r1, r4
    bl      _ui_u32_str
    add     r0, r4, r0
    pop     {r4, pc}

    .type _fmt_i32_p, %function
    .thumb_func
_fmt_i32_p:
    cmp     r1, #0
    bge     _fmt_u32_p
    movs    r2, #'-'
    strb    r2, [r0], #1
    rsbs    r1, r1, #0
    b       _fmt_u32_p

    .type _fmt_2d, %function
    .thumb_func
_fmt_2d:
    movs    r2, #10
    udiv    r3, r1, r2
    mls     r1, r3, r2, r1
    adds    r3, r3, #'0'
    adds    r1, r1, #'0'
    strb    r3, [r0], #1
    strb    r1, [r0], #1
    movs    r2, #0
    strb    r2, [r0]
    bx      lr

    .type _fmt_freq_mhz, %function
    .thumb_func
_fmt_freq_mhz:
    push    {r4-r6, lr}
    mov     r4, r0
    ldr     r2, =1000
    udiv    r5, r1, r2
    udiv    r1, r5, r2
    mls     r6, r1, r2, r5
    bl      _fmt_u32_p
    cmp     r6, #0; beq .Lff_done
    mov     r4, r0
    movs    r1, #'.'; strb r1, [r4], #1
    movs    r2, #100
    udiv    r1, r6, r2
    mls     r6, r1, r2, r6
    adds    r1, r1, #'0'; strb r1, [r4], #1
    movs    r2, #10
    udiv    r1, r6, r2
    mls     r6, r1, r2, r6
    adds    r1, r1, #'0'; strb r1, [r4], #1
    adds    r6, r6, #'0'; strb r6, [r4], #1
1:  ldrb    r1, [r4, #-1]
    cmp     r1, #'0'; bne 2f
    subs    r4, r4, #1
    b       1b
2:  movs    r1, #0
    strb    r1, [r4]
    mov     r0, r4
.Lff_done:
    pop     {r4-r6, pc}

    .type _fmt_bw_khz, %function
    .thumb_func
_fmt_bw_khz:
    push    {r4-r5, lr}
    mov     r4, r0
    movs    r2, #100
    udiv    r5, r1, r2
    movs    r2, #10
    udiv    r1, r5, r2
    mls     r5, r1, r2, r5
    bl      _fmt_u32_p
    cmp     r5, #0; beq 1f
    movs    r1, #'.'; strb r1, [r0], #1
    adds    r5, r5, #'0'; strb r5, [r0], #1
    movs    r1, #0; strb r1, [r0]
1:  pop     {r4-r5, pc}

    .type _fmt_ble_pin6, %function
    .thumb_func
_fmt_ble_pin6:
    push    {r4-r5, lr}
    mov     r4, r0
    ldr     r0, =g_ui_ble_pin
    cmp     r0, #0
    ite     ne
    ldrne   r1, [r0]
    moveq   r1, #0
    ldr     r2, =1000000
    udiv    r3, r1, r2
    mls     r1, r3, r2, r1
    movs    r2, #10
    movs    r5, #6
1:  udiv    r3, r1, r2
    mls     r0, r3, r2, r1
    adds    r0, r0, #'0'
    mov     r1, r3
    subs    r5, r5, #1
    cmp     r5, #3
    ite     hs
    addhs   r3, r5, #1
    movlo   r3, r5
    strb    r0, [r4, r3]
    cmp     r5, #0
    bne     1b
    movs    r0, #' '
    strb    r0, [r4, #3]
    movs    r0, #0
    strb    r0, [r4, #7]
    adds    r0, r4, #7
    pop     {r4-r5, pc}

/* char *_fmt_volts(char *p=r0, u32 mv=r1, u32 space=r2) -> end_p
 * Zero fake voltage when mv==0 (returns empty string); rounds (mv+5)/10 when >0. */
    .type _fmt_volts, %function
    .thumb_func
_fmt_volts:
    push    {r4-r6, lr}
    mov     r4, r0
    mov     r6, r2
    cmp     r1, #0
    bne     1f
    movs    r2, #0
    strb    r2, [r4]
    mov     r0, r4
    pop     {r4-r6, pc}
1:  adds    r1, r1, #5
    movs    r2, #10
    udiv    r1, r1, r2              /* centivolts */
    movs    r2, #100
    udiv    r3, r1, r2
    mls     r5, r3, r2, r1          /* hundredths 0..99 */
    mov     r1, r3
    bl      _fmt_u32_p
    movs    r1, #'.'; strb r1, [r0], #1
    mov     r1, r5
    bl      _fmt_2d
    cmp     r6, #0
    beq     2f
    movs    r1, #' '; strb r1, [r0], #1
2:  ldr     r1, =.Ls_v_cyr
    bl      _fmt_cstr
    pop     {r4-r6, pc}

    .type _fmt_udeg, %function
    .thumb_func
_fmt_udeg:
    push    {r4-r5, lr}
    cmp     r1, #0
    bge     1f
    movs    r2, #'-'; strb r2, [r0], #1
    rsbs    r1, r1, #0
1:  ldr     r2, =1000000
    udiv    r4, r1, r2
    mls     r5, r4, r2, r1
    movs    r2, #10
    udiv    r5, r5, r2
    mov     r1, r4
    bl      _fmt_u32_p
    movs    r1, #'.'; strb r1, [r0], #1
    movw    r2, #10000
    movs    r3, #5
2:  udiv    r4, r5, r2
    mls     r5, r4, r2, r5
    adds    r4, r4, #'0'
    strb    r4, [r0], #1
    movs    r1, #10
    udiv    r2, r2, r1
    subs    r3, r3, #1
    bne     2b
    movs    r1, #0; strb r1, [r0]
    pop     {r4-r5, pc}

    .type _fmt_uptime, %function
    .thumb_func
_fmt_uptime:
    push    {r4-r5, lr}
    ldr     r2, =60000
    udiv    r4, r1, r2
    cmp     r4, #60
    bhs     1f
    mov     r1, r4
    bl      _fmt_u32_p
    ldr     r1, =.Ls_m_cyr
    bl      _fmt_cstr
    pop     {r4-r5, pc}
1:  movw    r2, #1440
    cmp     r4, r2
    bhs     2f
    movs    r2, #60
    udiv    r1, r4, r2
    mls     r5, r1, r2, r4
    bl      _fmt_u32_p
    ldr     r1, =.Ls_h_sp_cyr
    bl      _fmt_cstr
    mov     r1, r5
    bl      _fmt_u32_p
    ldr     r1, =.Ls_m_cyr
    bl      _fmt_cstr
    pop     {r4-r5, pc}
2:  udiv    r1, r4, r2
    mls     r5, r1, r2, r4
    movs    r2, #60
    udiv    r5, r5, r2
    bl      _fmt_u32_p
    ldr     r1, =.Ls_d_sp_cyr
    bl      _fmt_cstr
    mov     r1, r5
    bl      _fmt_u32_p
    ldr     r1, =.Ls_h_cyr
    bl      _fmt_cstr
    pop     {r4-r5, pc}

    .type _fmt_hex, %function
    .thumb_func
_fmt_hex:
    ldr     r3, =.Lhex_chars
1:  cmp     r2, #0; beq 2f
    ldrb    r12, [r1], #1
    lsrs    r12, r12, #4
    ldrb    r12, [r3, r12]
    strb    r12, [r0], #1
    ldrb    r12, [r1, #-1]
    and     r12, r12, #0x0F
    ldrb    r12, [r3, r12]
    strb    r12, [r0], #1
    subs    r2, r2, #1
    b       1b
2:  movs    r12, #0
    strb    r12, [r0]
    bx      lr

    .type _fmt_snr_q4, %function
    .thumb_func
_fmt_snr_q4:
    push    {r4-r5, lr}
    sxtb    r1, r1
    cmp     r1, #0
    ble     1f
    movs    r2, #'+'; strb r2, [r0], #1
    b       2f
1:  bge     2f
    movs    r2, #'-'; strb r2, [r0], #1
    rsbs    r1, r1, #0
2:  movs    r2, #10
    mul     r1, r1, r2
    lsrs    r5, r1, #2
    udiv    r1, r5, r2
    mls     r5, r1, r2, r5
    bl      _fmt_u32_p
    movs    r1, #'.'; strb r1, [r0], #1
    adds    r5, r5, #'0'; strb r5, [r0], #1
    movs    r1, #0; strb r1, [r0]
    pop     {r4-r5, pc}

/* Format permille (0..1000, e.g. 12 -> "1.2%") into p=r0, val=r1 -> end_p */
    .type _fmt_permille_pct, %function
    .thumb_func
_fmt_permille_pct:
    push    {r4, lr}
    movs    r2, #10
    udiv    r3, r1, r2
    mls     r4, r3, r2, r1
    mov     r1, r3
    bl      _fmt_u32_p
    movs    r1, #'.'; strb r1, [r0], #1
    adds    r4, r4, #'0'; strb r4, [r0], #1
    movs    r1, #'%'; strb r1, [r0], #1
    movs    r1, #0; strb r1, [r0]
    pop     {r4, pc}

/* Format relative message timestamp: r0=dst, r1=node, r2=msg_ts -> end_p
 * Returns "" if msg_ts==0 or node->rtc_sec==0 or rtc_sec < msg_ts! */
    .type _fmt_msg_ts, %function
    .thumb_func
_fmt_msg_ts:
    push    {r4, lr}
    cmp     r2, #0; beq .Lfmt_ts_empty
    ldr     r3, [r1, #NODE_OFF_RTC_SEC]
    cmp     r3, #0; beq .Lfmt_ts_empty
    cmp     r3, r2; blo .Lfmt_ts_empty
    subs    r3, r3, r2              /* diff_sec */
    cmp     r3, #60
    bhs     1f
    ldr     r1, =.Ls_lt1m
    bl      _fmt_cstr
    pop     {r4, pc}
1:  movw    r12, #3600
    cmp     r3, r12
    bhs     2f
    movs    r2, #60
    udiv    r1, r3, r2
    bl      _fmt_u32_p
    ldr     r1, =.Ls_m_cyr
    bl      _fmt_cstr
    pop     {r4, pc}
2:  ldr     r12, =86400
    cmp     r3, r12
    bhs     3f
    movw    r2, #3600
    udiv    r1, r3, r2
    bl      _fmt_u32_p
    ldr     r1, =.Ls_h_cyr
    bl      _fmt_cstr
    pop     {r4, pc}
3:  udiv    r1, r3, r12
    bl      _fmt_u32_p
    ldr     r1, =.Ls_d_cyr
    bl      _fmt_cstr
    pop     {r4, pc}
.Lfmt_ts_empty:
    movs    r2, #0
    strb    r2, [r0]
    pop     {r4, pc}

/* u32 _ui_get_msg(u32 age_idx=r0, const char **out_from=r1, const char **out_text=r2, u32 *out_ts=r3)
 * Returns avail_count (1..4) if message at age_idx exists, else 0. Pure runtime state! */
    .type _ui_get_msg, %function
    .thumb_func
_ui_get_msg:
    push    {r4-r7, lr}
    ldr     r4, =g_ui_msg_count
    ldr     r5, =g_ui_msg_ring
    cmp     r4, #0; beq .Lugm_fallback
    cmp     r5, #0; beq .Lugm_fallback
    ldr     r6, [r4]                /* total received count */
    cmp     r6, #0; beq .Lugm_fallback
    mov     r7, r6
    cmp     r7, #UI_MSG_RING_CAP
    it      hi
    movhi   r7, #UI_MSG_RING_CAP    /* avail = min(cnt, 4) */
    cmp     r0, r7
    bhs     .Lugm_none
    subs    r4, r6, #1
    subs    r4, r4, r0
    and     r4, r4, #(UI_MSG_RING_CAP - 1)
    movs    r6, #UI_MSG_STRIDE
    mla     r5, r4, r6, r5          /* slot_ptr */
    ldrb    r6, [r5, #UI_MSG_OFF_TEXT]
    cmp     r6, #0; beq .Lugm_none
    ldr     r6, [r5, #UI_MSG_OFF_TS]
    str     r6, [r3]
    adds    r6, r5, #UI_MSG_OFF_FROM
    str     r6, [r1]
    adds    r6, r5, #UI_MSG_OFF_TEXT
    str     r6, [r2]
    mov     r0, r7
    pop     {r4-r7, pc}

.Lugm_fallback:
    cmp     r0, #0; bne .Lugm_none
    ldr     r5, =g_last_msg_text
    cmp     r5, #0; beq .Lugm_none
    ldrb    r6, [r5]
    cmp     r6, #0; beq .Lugm_none
    str     r5, [r2]
    ldr     r4, =g_last_msg_from
    cmp     r4, #0
    it      eq
    ldreq   r4, =.Ls_empty
    str     r4, [r1]
    movs    r6, #0
    ldr     r4, =g_last_msg_ts
    cmp     r4, #0
    it      ne
    ldrne   r6, [r4]
    str     r6, [r3]
    movs    r0, #1
    pop     {r4-r7, pc}

.Lugm_none:
    movs    r0, #0
    pop     {r4-r7, pc}

/* Look up contact name by 32B/8B pubkey prefix in g_comp_contacts, or format #XXXX.
 * void _fmt_nbr_entry(const u8 *node=r0, u32 idx=r1, char *buf_l=r2, char *buf_r=r3, u32 wide=[sp+0]) */
    .type _fmt_nbr_entry, %function
    .thumb_func
_fmt_nbr_entry:
    push    {r4-r10, lr}            /* 32B */
    movs    r4, #NEIGHBOR_STRIDE
    mul     r4, r1, r4
    add     r5, r0, #NODE_OFF_NEIGHBORS
    adds    r4, r5, r4              /* r4 = nbr_ptr */
    mov     r6, r2                  /* buf_l */
    mov     r7, r3                  /* buf_r */
    ldr     r8, [sp, #32]           /* wide */

    /* Search g_comp_contacts for matching 8-byte pubkey prefix */
    movs    r9, #0                  /* matched name ptr */
    ldr     r0, =g_comp_contact_cnt
    ldr     r1, =g_comp_contacts
    cmp     r0, #0; beq .Lfne_chk_resv
    cmp     r1, #0; beq .Lfne_chk_resv
    ldr     r0, [r0]
    cmp     r0, #128; it hi; movhi r0, #128
    movs    r2, #0
.Lfne_clp:
    cmp     r2, r0; bhs .Lfne_chk_resv
    ldr     r3, [r1, #0]
    ldr     r12, [r4, #0]
    cmp     r3, r12; bne .Lfne_cnxt
    ldr     r3, [r1, #4]
    ldr     r12, [r4, #4]
    cmp     r3, r12; bne .Lfne_cnxt
    ldrb    r3, [r1, #32]
    cmp     r3, #0; beq .Lfne_cnxt
    adds    r9, r1, #32
    b       .Lfne_left
.Lfne_cnxt:
    adds    r1, r1, #COMP_CONT_STRIDE_UI
    adds    r2, r2, #1
    b       .Lfne_clp

.Lfne_chk_resv:
    /* Optional short name in nbr_ptr+40..47 if non-zero */
    ldrb    r0, [r4, #40]
    cmp     r0, #0
    it      ne
    addne   r9, r4, #40

.Lfne_left:
    cmp     r9, #0
    beq     .Lfne_hex_only
    mov     r0, r6
    mov     r1, r9
    cmp     r8, #0
    ite     ne
    movne   r2, #18
    moveq   r2, #14
    bl      _fmt_utf8_trunc
    cmp     r8, #0; beq .Lfne_right
    /* On wide screens append " · #XXXX" if name is short (<= 10 bytes) */
    subs    r2, r0, r6
    cmp     r2, #10; bhi .Lfne_right
    ldr     r1, =.Ls_dot_id; bl _fmt_cstr
    mov     r1, r4; movs r2, #2; bl _fmt_hex
    b       .Lfne_right

.Lfne_hex_only:
    mov     r0, r6
    ldr     r1, =.Ls_id_pfx; bl _fmt_cstr
    mov     r1, r4; movs r2, #2; bl _fmt_hex

.Lfne_right:
    mov     r0, r7
    ldrb    r1, [r4, #38]           /* hops */
    cmp     r8, #0
    beq     .Lfne_r_compact
    bl      _fmt_u32_p
    ldr     r1, =.Ls_hop_dot; bl _fmt_cstr
    ldrsb   r1, [r4, #36]           /* snr_x4 */
    bl      _fmt_snr_q4
    ldr     r1, =.Ls_db_sp; bl _fmt_cstr
    pop     {r4-r10, pc}

.Lfne_r_compact:
    ldrsb   r1, [r4, #36]
    bl      _fmt_snr_q4
    ldr     r1, =.Ls_db_sp; bl _fmt_cstr
    pop     {r4-r10, pc}

/* Format noise floor into r0=buf, r1=with_unit (1="Шум -112 дБм"/"Шум -- дБм", 0="Шум -112"/"Шум --") */
    .type _fmt_noise, %function
    .thumb_func
_fmt_noise:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    ldr     r1, =.Ls_shum_sp
    bl      _fmt_cstr
    ldr     r2, =g_ui_noise_dbm
    movs    r1, #0
    cmp     r2, #0
    it      ne
    ldrshne r1, [r2]
    cmp     r1, #0
    bne     1f
    ldr     r1, =.Ls_dash2
    bl      _fmt_cstr
    b       2f
1:  bl      _fmt_i32_p
2:  cmp     r5, #0
    beq     3f
    ldr     r1, =.Ls_sp_dbm
    bl      _fmt_cstr
3:  pop     {r4-r5, pc}

/* Format Companion Radio RSSI+RX/TX label into r0=buf, r1=node, r2=wide (1/0) */
    .type _fmt_rssi_lbl, %function
    .thumb_func
_fmt_rssi_lbl:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r2
    movs    r3, #0
    ldr     r2, =g_ui_last_rssi
    cmp     r2, #0
    it      ne
    ldrshne r3, [r2]
    cmp     r3, #0
    bne     1f
    /* Fallback to first neighbor's real rssi_abs if present */
    ldr     r2, [r1, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r2, #0; beq .Lfrl_no_rssi
    add     r2, r1, #NODE_OFF_NEIGHBORS
    ldrb    r3, [r2, #37]
    cmp     r3, #0; beq .Lfrl_no_rssi
    rsbs    r3, r3, #0
1:  mov     r0, r4
    cmp     r5, #0
    ite     ne
    ldrne   r1, =.Ls_rssi_sp
    ldreq   r1, =.Ls_rssi_nosp
    mov     r4, r3
    bl      _fmt_cstr
    mov     r1, r4
    bl      _fmt_i32_p
    cmp     r5, #0
    ite     ne
    ldrne   r1, =.Ls_dot_rxtx
    ldreq   r1, =.Ls_sp_rxtx
    bl      _fmt_cstr
    pop     {r4-r5, pc}
.Lfrl_no_rssi:
    mov     r0, r4
    ldr     r1, =.Ls_rx_sl_tx
    bl      _fmt_cstr
    pop     {r4-r5, pc}

/* Format Repeater Traffic airtime value ("TX% / RX%") from g_ui_air_tx/rx_permille */
    .type _fmt_airtime_val, %function
    .thumb_func
_fmt_airtime_val:
    push    {r4, lr}
    movs    r1, #0
    ldr     r2, =g_ui_air_tx_permille
    cmp     r2, #0; it ne; ldrhne r1, [r2]
    bl      _fmt_permille_pct
    ldr     r1, =.Ls_sl_sp
    bl      _fmt_cstr
    movs    r1, #0
    ldr     r2, =g_ui_air_rx_permille
    cmp     r2, #0; it ne; ldrhne r1, [r2]
    bl      _fmt_permille_pct
    pop     {r4, pc}

/* Format Repeater Powersave value into r0=buf, r1=node */
    .type _fmt_powersave_val, %function
    .thumb_func
_fmt_powersave_val:
    push    {r4, lr}
    ldrh    r2, [r1, #NODE_OFF_FLAGS]
    tst     r2, #2
    bne     1f
    ldr     r1, =.Ls_off_ru
    bl      _fmt_cstr
    pop     {r4, pc}
1:  movs    r3, #0
    ldr     r2, =g_ui_sleep_pct
    cmp     r2, #0; it ne; ldrbne r3, [r2]
    cmp     r3, #0
    bne     2f
    ldr     r1, =.Ls_on_ru
    bl      _fmt_cstr
    pop     {r4, pc}
2:  mov     r4, r3
    ldr     r1, =.Ls_son_sp
    bl      _fmt_cstr
    mov     r1, r4
    bl      _fmt_u32_p
    movs    r1, #'%'
    bl      _fmt_chr
    pop     {r4, pc}

/* Format Repeater Duty-Cycle limit into r0=buf */
    .type _fmt_duty_val, %function
    .thumb_func
_fmt_duty_val:
    push    {r4, lr}
    movs    r1, #0
    ldr     r2, =g_ui_duty_pct
    cmp     r2, #0; it ne; ldrbne r1, [r2]
    cmp     r1, #0
    bne     1f
    ldr     r1, =.Ls_off_ru
    bl      _fmt_cstr
    pop     {r4, pc}
1:  bl      _fmt_u32_p
    movs    r1, #'%'
    bl      _fmt_chr
    pop     {r4, pc}

/* Query GPS UI state: r0=node, r1=status_buf -> r0 = state (0=searching, 1=fix, 2=off) */
    .type _ui_gps_info, %function
    .thumb_func
_ui_gps_info:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    movs    r2, #0
    ldr     r3, =g_ui_gps_valid
    cmp     r3, #0; it ne; ldrbne r2, [r3]
    cmp     r2, #0xFF
    bne     1f
    mov     r0, r5; ldr r1, =.Ls_gps_off; bl _fmt_cstr
    movs    r0, #2
    pop     {r4-r5, pc}
1:  ldr     r0, [r4, #NODE_OFF_LAT]
    ldr     r1, [r4, #NODE_OFF_LON]
    orrs    r0, r0, r1
    orrs    r0, r0, r2
    bne     2f
    mov     r0, r5; ldr r1, =.Ls_gps_search; bl _fmt_cstr
    movs    r0, #0
    pop     {r4-r5, pc}
2:  movs    r1, #0
    ldr     r3, =g_ui_gps_sats
    cmp     r3, #0; it ne; ldrbne r1, [r3]
    cmp     r1, #0
    beq     3f
    mov     r0, r5
    bl      _fmt_u32_p
    ldr     r1, =.Ls_sats_3d
    bl      _fmt_cstr
    movs    r0, #1
    pop     {r4-r5, pc}
3:  mov     r0, r5; ldr r1, =.Ls_fix_3d; bl _fmt_cstr
    movs    r0, #1
    pop     {r4-r5, pc}

/* Resolve OTA stage string & done/total/ver:
 * r0=ota_state, r1=&done_out, r2=&total_out, r3=&ver_cstr_out -> r0=stage_cstr */
    .type _ui_ota_info, %function
    .thumb_func
_ui_ota_info:
    push    {r4-r6, lr}
    mov     r4, r0                  /* state */
    movs    r5, #0
    ldr     r0, =g_ui_ota_done
    cmp     r0, #0; it ne; ldrne r5, [r0]
    movs    r6, #0
    ldr     r0, =g_ui_ota_total
    cmp     r0, #0; it ne; ldrne r6, [r0]

    /* If state==0 (preview/manual page) and total>0, show Приём... */
    cmp     r4, #OTA_UI_IDLE
    bne     1f
    cmp     r6, #0
    it      ne
    movne   r4, #OTA_UI_RECEIVING
1:
    cmp     r4, #OTA_UI_VERIFYING; beq 2f
    cmp     r4, #OTA_UI_READY;     bne 3f
2:  cmp     r5, #0
    it      eq
    moveq   r5, r6
3:  cmp     r6, #0
    beq     4f
    cmp     r5, r6
    it      hi
    movhi   r5, r6
4:  str     r5, [r1]
    str     r6, [r2]

    ldr     r0, =g_ui_ota_ver
    cmp     r0, #0; beq 5f
    ldrb    r12, [r0]
    cmp     r12, #0; bne 6f
5:  ldr     r0, =.Ls_omcasm
6:  str     r0, [r3]

    cmp     r4, #OTA_UI_RECEIVING; beq .Luoi_rcv
    cmp     r4, #OTA_UI_VERIFYING; beq .Luoi_vfy
    cmp     r4, #OTA_UI_READY;     beq .Luoi_rdy
    cmp     r4, #OTA_UI_ERROR;     beq .Luoi_err
    ldr     r0, =.Ls_ota_idle
    pop     {r4-r6, pc}
.Luoi_rcv:
    ldr     r0, =.Ls_ota_rcv; pop {r4-r6, pc}
.Luoi_vfy:
    ldr     r0, =.Ls_ota_vfy; pop {r4-r6, pc}
.Luoi_rdy:
    ldr     r0, =.Ls_ota_rdy; pop {r4-r6, pc}
.Luoi_err:
    ldr     r0, =.Ls_ota_err; pop {r4-r6, pc}

/* Format OTA right-side percentage or error code: r0=dst, r1=ota_state, r2=done, r3=total */
    .type _fmt_ota_right, %function
    .thumb_func
_fmt_ota_right:
    push    {r4, lr}
    cmp     r1, #OTA_UI_ERROR
    bne     1f
    mov     r4, r0
    movs    r2, #0
    ldr     r3, =g_ui_ota_err
    cmp     r3, #0; it ne; ldrne r2, [r3]
    cmp     r2, #0
    beq     .Lfor_sboy
    ldr     r1, =.Ls_err_hash
    mov     r3, r2
    push    {r3, r4}
    bl      _fmt_cstr
    pop     {r1, r4}
    bl      _fmt_u32_p
    pop     {r4, pc}
.Lfor_sboy:
    ldr     r1, =.Ls_sboy
    bl      _fmt_cstr
    pop     {r4, pc}
1:  movs    r1, #0
    cmp     r3, #0
    beq     2f
    push    {r0}
    movs    r4, #100
    umull   r0, r1, r2, r4
    mov     r2, r3
    movs    r3, #0
    bl      _u64_div
    mov     r1, r0
    cmp     r1, #100; it hi; movhi r1, #100
    pop     {r0}
2:  bl      _fmt_u32_p
    movs    r1, #'%'
    bl      _fmt_chr
    pop     {r4, pc}
    .ltorg

/* ----------------------------------------------------------------------------
 * Signature meshcore-rs Graphical Icons & Widgets
 * ---------------------------------------------------------------------------- */

    .type _cv_icon_ble, %function
    .thumb_func
_cv_icon_ble:
    push    {r4-r10, lr}
    sub     sp, sp, #8
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3

    ldrh    r8, [r4, #CV_FG]
    ldrh    r9, [r4, #CV_BG]
    ldrb    r0, [r4, #CV_MODE]
    cmp     r0, #1; blo 1f
    cmp     r0, #2; bhi 1f
    movw    r8, #COL_TFT_BLE
    movw    r9, #COL_TFT_FG
1:
    cmp     r7, #0
    bne     .Lble_big

    movs    r0, #9; str r0, [sp, #0]
    str     r8, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; movs r3, #7
    bl      _cv_round_fill

    ldr     r7, =.Lglyph_ble_5x7
    movs    r10, #0
2:  ldrb    r0, [r7, r10]
    movs    r8, #0
3:  lsrs    r1, r0, r8
    tst     r1, #1; beq 4f
    push    {r0, r3}
    adds    r1, r5, #1; add r1, r1, r10
    adds    r2, r6, #1; add r2, r2, r8
    mov     r0, r4; mov r3, r9
    bl      _cv_pset
    pop     {r0, r3}
4:  adds    r8, r8, #1
    cmp     r8, #7; blo 3b
    adds    r10, r10, #1
    cmp     r10, #5; blo 2b
    b       .Lble_done

.Lble_big:
    movs    r0, #16; str r0, [sp, #0]
    str     r8, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; movs r3, #14
    bl      _cv_round_fill

    ldrb    r7, [r4, #CV_SCALE]
    movs    r0, #2; strb r0, [r4, #CV_SCALE]
    str     r9, [sp, #0]
    mov     r0, r4
    adds    r1, r5, #2
    adds    r2, r6, #1
    ldr     r3, =.Lglyph_ble_5x7
    bl      _cv_draw_glyph
    strb    r7, [r4, #CV_SCALE]

.Lble_done:
    add     sp, sp, #8
    pop     {r4-r10, pc}

    .type _cv_icon_env, %function
    .thumb_func
_cv_icon_env:
    push    {r4-r9, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldr     r8, [sp, #40]
    ldr     r9, [sp, #44]

    cmp     r9, #0
    beq     .Lenv_empty
    ldrh    r0, [r4, #CV_ACC]
    str     r8, [sp, #0]
    str     r0, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      _cv_round_fill
    ldrh    r9, [r4, #CV_BG]
    ldrb    r0, [r4, #CV_MODE]
    cmp     r0, #1; blo .Lenv_flap
    cmp     r0, #2; bhi .Lenv_flap
    movw    r9, #COL_TFT_DARKTXT
    b       .Lenv_flap

.Lenv_empty:
    ldrh    r9, [r4, #CV_FG]
    str     r8, [sp, #0]
    str     r9, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      _cv_stroke_round

.Lenv_flap:
    lsrs    r8, r8, #1
    lsrs    r7, r7, #1
    subs    r0, r7, #2
    cmp     r0, #1; ble .Lenv_done
    movs    r1, #0
1:
    cmp     r1, r0; bhi .Lenv_done
    mul     r2, r1, r8
    udiv    r2, r2, r0
    push    {r0, r1, r2, r3}
    adds    r1, r5, #2
    ldr     r3, [sp, #4]
    adds    r1, r1, r3
    adds    r2, r6, #2
    ldr     r3, [sp, #8]
    adds    r2, r2, r3
    mov     r0, r4; mov r3, r9
    bl      _cv_pset
    cmp     r7, #14; blo 2f
    ldr     r1, [sp, #4]; adds r1, r5, r1; adds r1, r1, #2
    ldr     r2, [sp, #8]; adds r2, r6, r2; adds r2, r2, #3
    mov     r0, r4; mov r3, r9; bl _cv_pset
2:
    add     r1, r5, r7, lsl #1
    subs    r1, r1, #3
    ldr     r3, [sp, #4]
    subs    r1, r1, r3
    adds    r2, r6, #2
    ldr     r3, [sp, #8]
    adds    r2, r2, r3
    mov     r0, r4; mov r3, r9
    bl      _cv_pset
    cmp     r7, #14; blo 3f
    add     r1, r5, r7, lsl #1; subs r1, r1, #3
    ldr     r3, [sp, #4]; subs r1, r1, r3
    ldr     r2, [sp, #8]; adds r2, r6, r2; adds r2, r2, #3
    mov     r0, r4; mov r3, r9; bl _cv_pset
3:
    pop     {r0, r1, r2, r3}
    adds    r1, r1, #1
    b       1b
.Lenv_done:
    add     sp, sp, #12
    pop     {r4-r9, pc}

    .type _ui_isqrt, %function
    .thumb_func
_ui_isqrt:
    movs    r1, #0
    mov     r2, #(1 << 14)
1:  cmp     r2, r0; bls 2f
    lsrs    r2, r2, #2; b 1b
2:  cmp     r2, #0; beq 4f
    adds    r3, r1, r2
    cmp     r0, r3; blo 3f
    subs    r0, r0, r3
    lsrs    r1, r1, #1
    adds    r1, r1, r2
    b       5f
3:  lsrs    r1, r1, #1
5:  lsrs    r2, r2, #2
    b       2b
4:  mov     r0, r1
    bx      lr

    .type _cv_icon_beacon, %function
    .thumb_func
_cv_icon_beacon:
    push    {r4-r10, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldr     r8, [sp, #44]
    ldrh    r9, [r4, #CV_ACC]

    movs    r10, #1
    cmp     r7, #14; it hs; movhs r10, #2
    adds    r0, r7, #1
    str     r0, [sp, #0]; str r9, [sp, #4]
    mov     r0, r4; sub r1, r5, r10, lsr #1; mov r2, r6; mov r3, r10
    bl      _cv_fill_rect

    movs    r0, #3
    cmp     r7, #14; it hs; movhs r0, #5
    str     r0, [sp, #0]; str r9, [sp, #4]
    lsrs    r1, r0, #1
    mov     r3, r0
    mov     r0, r4; subs r2, r6, r1; subs r1, r5, r1
    bl      _cv_fill_rect

    movs    r0, #3
    udiv    r1, r7, r0
    cmp     r1, #3; it lo; movlo r1, #3
    str     r10, [sp, #0]; str r9, [sp, #4]
    lsls    r3, r1, #1; adds r3, r3, #1
    subs    r1, r5, r1; add r2, r6, r7
    mov     r0, r4
    bl      _cv_fill_rect

    ldrh    r9, [r4, #CV_FG]
    movs    r0, #0
.Lbc_ring:
    movs    r1, #2
    cmp     r8, #0; it ne; movne r1, #3
    cmp     r0, r1; bhs .Lbc_done
    str     r0, [sp, #8]
    movs    r1, #32
    mul     r1, r0, r1
    adds    r1, r1, #50
    mul     r1, r7, r1
    movs    r2, #100
    udiv    r1, r1, r2
    cmp     r1, #3; it lo; movlo r1, #3
    movs    r2, #58
    mul     r2, r1, r2
    movs    r3, #100
    udiv    r2, r2, r3
    rsbs    r3, r2, #0
.Lbc_dy:
    cmp     r3, r2; bgt .Lbc_next_r
    push    {r1, r2, r3, r12}
    mul     r0, r1, r1
    mul     r12, r3, r3
    subs    r0, r0, r12
    cmp     r0, #0; it lt; movlt r0, #0
    bl      _ui_isqrt
    ldr     r3, [sp, #8]
    push    {r0, r1}
    subs    r1, r5, r0
    adds    r2, r6, r3
    mov     r0, r4; mov r3, r9; bl _cv_pset
    pop     {r0, r1}
    ldr     r3, [sp, #8]
    adds    r1, r5, r0
    adds    r2, r6, r3
    mov     r0, r4; mov r3, r9; bl _cv_pset
    pop     {r1, r2, r3, r12}
    adds    r3, r3, #1
    b       .Lbc_dy
.Lbc_next_r:
    ldr     r0, [sp, #8]
    adds    r0, r0, #1
    b       .Lbc_ring
.Lbc_done:
    add     sp, sp, #12
    pop     {r4-r10, pc}

    .type _cv_sat, %function
    .thumb_func
_cv_sat:
    push    {r4-r10, lr}
    sub     sp, sp, #8
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldrh    r8, [r4, #CV_ACC]
    movs    r0, #3
    cmp     r7, #14; it hs; movhs r0, #4
    str     r0, [sp, #0]; str r8, [sp, #4]
    adds    r1, r5, #1
    add     r2, r6, r7; subs r2, r2, r0; subs r2, r2, #1
    mov     r3, r0; mov r0, r4
    bl      _cv_fill_rect

    ldrh    r8, [r4, #CV_FG]
    lsrs    r9, r7, #1
    cmp     r9, #4; it lo; movlo r9, #4
    movs    r10, #0
1:  cmp     r10, r9; bhi 2f
    mul     r0, r9, r9
    mul     r1, r10, r10
    subs    r0, r0, r1
    bl      _ui_isqrt
    push    {r0, r1}
    adds    r1, r5, #2; adds r1, r1, r10
    add     r2, r6, r7; subs r2, r2, #3; subs r2, r2, r0
    mov     r0, r4; mov r3, r8; bl _cv_pset
    pop     {r0, r1}
    adds    r1, r5, #2; adds r1, r1, r0
    add     r2, r6, r7; subs r2, r2, #3; subs r2, r2, r10
    mov     r0, r4; mov r3, r8; bl _cv_pset
    adds    r10, r10, #1; b 1b
2:  subs    r9, r7, #3
    movs    r10, #0
3:  cmp     r10, r9; bhi 4f
    mul     r0, r9, r9
    mul     r1, r10, r10
    subs    r0, r0, r1
    bl      _ui_isqrt
    push    {r0, r1}
    adds    r1, r5, #2; adds r1, r1, r10
    add     r2, r6, r7; subs r2, r2, #3; subs r2, r2, r0
    mov     r0, r4; mov r3, r8; bl _cv_pset
    pop     {r0, r1}
    adds    r1, r5, #2; adds r1, r1, r0
    add     r2, r6, r7; subs r2, r2, #3; subs r2, r2, r10
    mov     r0, r4; mov r3, r8; bl _cv_pset
    adds    r10, r10, #1; b 3b
4:  add     sp, sp, #8
    pop     {r4-r10, pc}

    .type _cv_hold_pill, %function
    .thumb_func
_cv_hold_pill:
    push    {r4-r10, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldr     r8, [sp, #44]

    ldrb    r9, [r4, #CV_SCALE]
    mov     r0, r8; mov r1, r9
    bl      _cv_utf8_width
    movs    r1, #5
    mul     r10, r1, r9
    add     r3, r10, r7
    adds    r3, r3, r0
    adds    r3, r3, r10
    ldrh    r1, [r4, #CV_W]
    subs    r1, r1, r5
    cmp     r3, r1; it gt; movgt r3, r1

    ldrh    r0, [r4, #CV_FG]
    ldrh    r1, [r4, #CV_BG]
    ldrb    r2, [r4, #CV_MODE]
    cmp     r2, #1; blo 1f
    cmp     r2, #2; bhi 1f
    ldrh    r0, [r4, #CV_ACC]
    movw    r1, #COL_TFT_DARKTXT
1:  str     r1, [sp, #8]
    str     r7, [sp, #0]
    str     r0, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6
    bl      _cv_round_fill

    subs    r3, r7, #4
    cmp     r3, #5; it lo; movlo r3, #5
    ldr     r0, [sp, #8]
    str     r3, [sp, #0]; str r0, [sp, #4]
    add     r1, r5, r10
    subs    r2, r7, r3; lsrs r2, r2, #1; adds r2, r6, r2
    mov     r0, r4
    bl      _cv_stroke_round

    movs    r3, #3
    cmp     r7, #16; it lo; movlo r3, #1
    ldr     r0, [sp, #8]
    str     r3, [sp, #0]; str r0, [sp, #4]
    subs    r1, r7, #4; cmp r1, #5; it lo; movlo r1, #5
    subs    r1, r1, r3; lsrs r1, r1, #1
    add     r1, r1, r5; add r1, r1, r10
    subs    r2, r7, r3; lsrs r2, r2, #1; adds r2, r6, r2
    mov     r0, r4
    bl      _cv_fill_rect

    movs    r0, #7
    mul     r0, r0, r9
    subs    r2, r7, r0
    lsrs    r2, r2, #1
    adds    r2, r6, r2
    add     r1, r5, r10
    add     r1, r1, r7
    ldr     r0, [sp, #8]
    str     r0, [sp, #0]
    mov     r0, r4; mov r3, r8
    bl      _cv_text_col

    add     sp, sp, #12
    pop     {r4-r10, pc}

    .type _cv_progress, %function
    .thumb_func
_cv_progress:
    push    {r4-r10, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldr     r8, [sp, #44]           /* h */
    ldr     r9, [sp, #48]           /* done */
    ldr     r10, [sp, #52]          /* total */

    ldrh    r0, [r4, #CV_FG]
    str     r8, [sp, #0]; str r0, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      _cv_stroke_round

    cmp     r10, #0; beq .Lpg_done
    cmp     r9, r10; it hi; movhi r9, r10
    subs    r0, r7, #6
    cmp     r0, #1; ble .Lpg_done
    umull   r1, r2, r9, r0
    mov     r0, r1; mov r1, r2; mov r2, r10; movs r3, #0
    bl      _u64_div
    cmp     r0, #0; beq .Lpg_done
    mov     r3, r0
    subs    r0, r8, #6
    cmp     r0, #2; it lt; movlt r0, #2
    ldrh    r1, [r4, #CV_ACC]
    str     r0, [sp, #0]; str r1, [sp, #4]
    mov     r0, r4
    adds    r1, r5, #3
    adds    r2, r6, #3
    bl      _cv_fill_rect
.Lpg_done:
    add     sp, sp, #12
    pop     {r4-r10, pc}

    .type _cv_dots, %function
    .thumb_func
_cv_dots:
    push    {r4-r11, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    cmp     r7, #1; bls .Ldt_done

    movs    r8, #8
    movs    r9, #3
    ldrh    r0, [r4, #CV_W]
    cmp     r0, #180
    blo     1f
    movs    r8, #13
    movs    r9, #4
1:
    subs    r1, r7, #1
    mul     r1, r1, r8
    adds    r1, r1, #6
    subs    r10, r0, r1
    lsrs    r10, r10, #1

    movs    r11, #0
.Ldt_lp:
    cmp     r11, r7; bhs .Ldt_done
    cmp     r11, r6
    bne     .Ldt_inact
    movs    r3, #6
    cmp     r8, #13; it hs; movhs r3, #9
    ldrh    r1, [r4, #CV_ACC]
    str     r9, [sp, #0]; str r1, [sp, #4]
    mov     r0, r4; mov r1, r10; mov r2, r5
    bl      _cv_fill_rect
    b       .Ldt_next
.Ldt_inact:
    movs    r3, #2
    cmp     r8, #13; it hs; movhs r3, #3
    ldrh    r1, [r4, #CV_FG]
    ldrb    r2, [r4, #CV_MODE]
    cmp     r2, #1; blo 2f
    cmp     r2, #2; bhi 2f
    movw    r1, #COL_TFT_BAROFF
2:  str     r3, [sp, #0]; str r1, [sp, #4]
    mov     r0, r4; adds r1, r10, #1; adds r2, r5, #1
    bl      _cv_fill_rect
.Ldt_next:
    adds    r10, r10, r8
    adds    r11, r11, #1
    b       .Ldt_lp
.Ldt_done:
    add     sp, sp, #12
    pop     {r4-r11, pc}
    .ltorg

/* Resolve page title string:
 * r0=node, r1=is_comp (1/0), r2=page_idx (0..8) -> r0=cstr */
    .type _resolve_title, %function
    .thumb_func
_resolve_title:
    cmp     r2, #UI_PAGE_OTA_PROMPT
    bne     1f
    ldr     r0, =.Lt_ota_prompt
    bx      lr
1:  cmp     r2, #UI_PAGE_BLE_PIN
    bne     2f
    ldr     r0, =.Lt_ble_pin
    bx      lr
2:  cmp     r2, #UI_PAGE_OTA_STATUS
    bne     3f
    ldr     r0, =.Lt_ota_status
    bx      lr
3:  cmp     r2, #0
    bne     4f
    adds    r12, r0, #NODE_OFF_NAME
    ldrb    r0, [r12]
    cmp     r0, #0
    beq     4f
    mov     r0, r12
    bx      lr
4:  cmp     r1, #0
    beq     5f
    cmp     r2, #UI_COMP_PAGES; bhs .Lrt_ota_fb
    ldr     r0, =.Lui_comp_titles
    ldr     r0, [r0, r2, lsl #2]
    bx      lr
5:  cmp     r2, #UI_RPTR_PAGES; bhs .Lrt_ota_fb
    ldr     r0, =.Lui_rptr_titles
    ldr     r0, [r0, r2, lsl #2]
    bx      lr
.Lrt_ota_fb:
    ldr     r0, =.Lt_ota_status
    bx      lr

/* Format Companion Home clock ("--:--" while Unknown or rtc_sec==0, else "HH:MM" in tz_offset).
 * Args: r0=dst_buf, r1=node. Preserves r4-r11! */
    .type _ui_fmt_home_clock, %function
    .thumb_func
_ui_fmt_home_clock:
    push    {r4-r7, lr}
    mov     r6, r0
    ldr     r2, =g_ts_ctx
    cbz     r2, .Lufc_chk_rtc
    ldrb    r3, [r2, #17]
    cbz     r3, .Lufc_unknown
.Lufc_chk_rtc:
    ldr     r2, [r1, #NODE_OFF_RTC_SEC]
    cbnz    r2, .Lufc_known
.Lufc_unknown:
    movs    r2, #'-'
    strb    r2, [r6, #0]
    strb    r2, [r6, #1]
    movs    r3, #':'
    strb    r3, [r6, #2]
    strb    r2, [r6, #3]
    strb    r2, [r6, #4]
    movs    r2, #0
    strb    r2, [r6, #5]
    pop     {r4-r7, pc}

.Lufc_known:
    ldr     r4, =86400
    udiv    r5, r2, r4
    mls     r2, r5, r4, r2
    ldr     r3, =g_comp_tz_sec
    cbz     r3, 1f
    ldr     r3, [r3]
    adds    r2, r2, r3
    cmp     r2, #0
    it      lt
    addlt   r2, r2, r4
    cmp     r2, r4
    it      ge
    subge   r2, r2, r4
1:  movw    r4, #3600
    udiv    r5, r2, r4
    mls     r2, r5, r4, r2
    movs    r4, #60
    udiv    r7, r2, r4
    mov     r0, r6
    mov     r1, r5
    bl      _fmt_2d
    movs    r1, #':'
    bl      _fmt_chr
    mov     r1, r7
    bl      _fmt_2d
    pop     {r4-r7, pc}
    .ltorg

/* ============================================================================
 * Public Entrypoints:
 *   mc_ui_render(ui, node, now_ms, fb1024)
 *   mc_ui_render_surface(ui, node, now_ms, buf, mode_and_band)
 *   mc_ui_render_last_band(mode, band_y0, band_h, buf)
 * ============================================================================ */

    .global mc_ui_render_last_band
    .type mc_ui_render_last_band, %function
    .thumb_func
mc_ui_render_last_band:
    push    {r4, lr}
    sub     sp, sp, #8
    and     r0, r0, #0xFF
    orr     r0, r0, r1, lsl #8
    orr     r0, r0, r2, lsl #20
    str     r0, [sp, #0]
    ldr     r0, =g_ui_last_st;   ldr r0, [r0]
    ldr     r1, =g_ui_last_node; ldr r1, [r1]
    ldr     r2, =g_ui_last_ms;   ldr r2, [r2]
    bl      mc_ui_render_surface
    add     sp, sp, #8
    pop     {r4, pc}
    .size mc_ui_render_last_band, . - mc_ui_render_last_band

    .global mc_ui_render
    .type mc_ui_render, %function
    .thumb_func
mc_ui_render:
    push    {r4, lr}
    sub     sp, sp, #8
    ldr     r4, =g_ui_last_st;   str r0, [r4]
    ldr     r4, =g_ui_last_node; str r1, [r4]
    ldr     r4, =g_ui_last_ms;   str r2, [r4]
    movs    r4, #0
    str     r4, [sp, #0]
    bl      mc_ui_render_surface
    add     sp, sp, #8
    pop     {r4, pc}
    .size mc_ui_render, . - mc_ui_render

    .global mc_ui_render_surface
    .type mc_ui_render_surface, %function
    .thumb_func
mc_ui_render_surface:
    push    {r4-r11, lr}            /* 36B */
    /* Stack layout (156B -> 36+156 = 192B, 8B aligned):
     *   [sp+0..15]    outgoing call args [0,4,8] + scratch [12]
     *   [sp+16..47]   CvCtx (32B)
     *   [sp+48..95]   str_buf1 (48B)
     *   [sp+96..143]  str_buf2 (48B)
     *   [sp+144]      ota_state (u32)
     *   [sp+148]      msg_from / done_tmp
     *   [sp+152]      msg_text / total_tmp
     *   [sp+192]      5th arg: mode_and_band
     */
    sub     sp, sp, #156
    cmp     r0, #0; beq .Lsrf_dark_null
    cmp     r1, #0; beq .Lsrf_dark_null
    cmp     r3, #0; beq .Lsrf_dark_null

    mov     r4, r0                  /* ui */
    mov     r5, r1                  /* node */
    mov     r6, r2                  /* now_ms */
    mov     r7, r3                  /* buf */
    ldr     r8, [sp, #192]          /* mode_and_band */

    /* Read g_ui_ota_state once into [sp+144] */
    movs    r0, #0
    ldr     r1, =g_ui_ota_state
    cmp     r1, #0
    it      ne
    ldrbne  r0, [r1]
    str     r0, [sp, #144]

    /* Initialize CvCtx dimensions & palette by mode */
    add     r9, sp, #16             /* r9 = &ctx */
    str     r7, [r9, #CV_BUF]
    and     r0, r8, #0xFF
    strb    r0, [r9, #CV_MODE]
    movs    r1, #1; strb r1, [r9, #CV_SCALE]

    cmp     r0, #1; beq .Lsrf_m1
    cmp     r0, #2; beq .Lsrf_m2
    cmp     r0, #3; beq .Lsrf_m3
    cmp     r0, #4; beq .Lsrf_m4
    movs    r1, #128; movs r2, #64; movs r3, #0
    b       .Lsrf_geom
.Lsrf_m1:
    movs    r1, #160; movs r2, #80; movw r3, #320
    b       .Lsrf_geom
.Lsrf_m2:
    movs    r1, #240; movs r2, #135; movw r3, #480
    b       .Lsrf_geom
.Lsrf_m3:
    movs    r1, #200; movs r2, #200; movs r3, #25
    b       .Lsrf_geom
.Lsrf_m4:
    movs    r1, #250; movs r2, #122; movs r3, #32

.Lsrf_geom:
    strh    r1, [r9, #CV_W]
    strh    r1, [r9, #CV_XMAX]
    strh    r2, [r9, #CV_H]
    strh    r3, [r9, #CV_STRIDE]

    ubfx    r10, r8, #8, #12        /* band_y0 */
    ubfx    r11, r8, #20, #12       /* band_h */
    cmp     r11, #0; it eq; moveq r11, r2
    adds    r1, r10, r11
    cmp     r1, r2; it hi; movhi r1, r2
    strh    r10, [r9, #CV_BY0]
    strh    r1,  [r9, #CV_BY1]
    subs    r11, r1, r10

    /* Clear buffer */
    cmp     r0, #0
    bne     .Lsrf_clr_lin
    mov     r0, r7; movs r1, #0; mov r2, #256
1:  str     r1, [r0], #4; subs r2, r2, #1; bne 1b
    b       .Lsrf_chk_mode

.Lsrf_clr_lin:
    cmp     r0, #3
    bhs     .Lsrf_clr_epd
    mul     r2, r11, r3
    mov     r0, r7; movs r1, #0
2:  cmp     r2, #0; ble .Lsrf_chk_mode
    strh    r1, [r0], #2; subs r2, r2, #2; b 2b

.Lsrf_clr_epd:
    mul     r2, r11, r3
    mov     r0, r7; movs r1, #0xFF
3:  cmp     r2, #0; ble .Lsrf_chk_mode
    strb    r1, [r0], #1; subs r2, r2, #1; b 3b

.Lsrf_chk_mode:
    /* Active BLE pairing passkey OR active OTA state auto-wakes screen regardless of OFF/AUTO! */
    ldr     r0, =g_ui_ble_pin_active
    cmp     r0, #0; beq 1f
    ldr     r0, [r0]
    cmp     r0, #0; bne .Lsrf_is_lit
1:  ldr     r0, [sp, #144]          /* ota_state */
    cmp     r0, #OTA_UI_IDLE; bne .Lsrf_is_lit

    ldrb    r0, [r4, #UI_OFF_MODE]
    cmp     r0, #UI_MODE_OFF; beq .Lsrf_dark_null
    cmp     r0, #UI_MODE_MANUAL
    bne     4f
    ldrb    r1, [r4, #UI_OFF_MANUAL_OFF]
    cmp     r1, #0; bne .Lsrf_dark_null
    b       .Lsrf_is_lit
4:  ldr     r1, [r4, #UI_OFF_LIT_UNTIL]
    cmp     r6, r1; bhs .Lsrf_dark_null

.Lsrf_is_lit:
    /* Idle return to home after 60s (skip if alert_code == 0xFE or modal active) */
    ldrb    r8, [r4, #UI_OFF_PAGE_IDX]
    ldr     r0, [sp, #144]
    cmp     r0, #OTA_UI_IDLE; bne 5f
    ldrb    r0, [r4, #UI_OFF_ALERT_CODE]
    cmp     r0, #0xFE; beq 5f
    cmp     r8, #0; beq 5f
    ldr     r0, [r4, #UI_OFF_LAST_PRESS]
    cmp     r6, r0; bls 5f
    subs    r0, r6, r0
    movw    r1, #UI_HOME_AFTER_MS
    cmp     r0, r1; blo 5f
    movs    r8, #0
    strb    r8, [r4, #UI_OFF_PAGE_IDX]
5:
    /* Role setup: r10 = is_comp (1=Companion, 0=Repeater) */
    ldrb    r0, [r5, #NODE_OFF_ROLE]
    movs    r10, #0
    cmp     r0, #MC_ADV_TYPE_CHAT
    it      eq
    moveq   r10, #1

    /* Determine page_count (r11) and modal page override (r8) */
    cmp     r10, #0
    ite     ne
    movne   r11, #UI_COMP_PAGES
    moveq   r11, #UI_RPTR_PAGES

    ldr     r0, =g_ui_ble_pin_active
    cmp     r0, #0; beq 6f
    ldr     r0, [r0]
    cmp     r0, #0; beq 6f
    movs    r8, #UI_PAGE_BLE_PIN
    b       .Lsrf_pal
6:  ldr     r0, [sp, #144]          /* ota_state */
    cmp     r0, #OTA_UI_PROMPT
    bne     7f
    movs    r8, #UI_PAGE_OTA_PROMPT
    b       .Lsrf_pal
7:  cmp     r0, #OTA_UI_IDLE
    bne     .Lsrf_force_ota_st
    ldrb    r0, [r4, #UI_OFF_ALERT_CODE]
    cmp     r0, #0xFE
    beq     .Lsrf_force_ota_st
    cmp     r8, r11; it hs; movhs r8, #0
    b       .Lsrf_pal
.Lsrf_force_ota_st:
    movs    r8, #UI_PAGE_OTA_STATUS

.Lsrf_pal:
    /* Sync Companion unread count from g_ui_msg_count vs g_ui_msg_seen (immune to BLE msgq drain & reactions) */
    cmp     r10, #0; beq .Lsrf_pal_go
    ldr     r0, =g_ui_msg_count
    cmp     r0, #0; beq .Lsrf_pal_go
    ldr     r1, [r0]                /* total human chat messages */
    ldr     r2, =g_ui_msg_seen
    ldr     r3, [r2]                /* seen count */
    cmp     r3, r1; it hi; movhi r3, #0
    cmp     r8, #1; it eq; moveq r3, r1
    str     r3, [r2]
    subs    r1, r1, r3
    cmp     r1, #99; it hi; movhi r1, #99
    strb    r1, [r4, #UI_OFF_UNREAD]
.Lsrf_pal_go:
    ldrb    r0, [r9, #CV_MODE]
    cmp     r0, #1; blo .Lsrf_pal_1b
    cmp     r0, #2; bhi .Lsrf_pal_1b

    /* RGB565 Dark Instrument Palette */
    movw    r1, #COL_TFT_FG;     strh r1, [r9, #CV_FG]
    movw    r1, #COL_TFT_BG;     strh r1, [r9, #CV_BG]
    movw    r1, #COL_TFT_DIM;    strh r1, [r9, #CV_DIM]
    movw    r1, #COL_TFT_CARDBG; strh r1, [r9, #CV_CARDBG]
    movw    r1, #COL_TFT_CARDBD; strh r1, [r9, #CV_CARDBD]
    cmp     r10, #0
    ite     ne
    movwne  r1, #COL_TFT_COMP
    movweq  r1, #COL_TFT_RPTR
    cmp     r8, #UI_PAGE_OTA_STATUS; beq .Lsrf_acc_ota
    cmp     r8, #UI_PAGE_OTA_PROMPT; bne .Lsrf_acc_ok
.Lsrf_acc_ota:
    movw    r1, #COL_TFT_AMBER
    ldr     r2, [sp, #144]
    cmp     r2, #OTA_UI_ERROR
    it      eq
    movweq  r1, #COL_TFT_RED
.Lsrf_acc_ok:
    strh    r1, [r9, #CV_ACC]

    ldrh    r2, [r9, #CV_H]
    str     r2, [sp, #0]
    movw    r2, #COL_TFT_BG
    str     r2, [sp, #4]
    mov     r0, r9; movs r1, #0; movs r2, #0; ldrh r3, [r9, #CV_W]
    bl      _cv_fill_rect
    b       .Lsrf_route_mode

.Lsrf_pal_1b:
    movs    r1, #1
    movs    r2, #0
    strh    r1, [r9, #CV_FG]
    strh    r2, [r9, #CV_BG]
    strh    r1, [r9, #CV_ACC]
    strh    r1, [r9, #CV_DIM]
    strh    r2, [r9, #CV_CARDBG]
    strh    r1, [r9, #CV_CARDBD]

.Lsrf_route_mode:
    ldrb    r0, [r9, #CV_MODE]
    cmp     r0, #0; beq .Llay_oled128
    cmp     r0, #1; beq .Llay_tft160
    b       .Llay_large
    .ltorg

/* ============================================================================
 * LAYOUT A: Monochrome OLED 128x64 (mode 0)
 * ============================================================================ */
.Llay_oled128:
    /* Header right cluster: BLE icon on normal Companion pages + optional Volts */
    ldrh    r6, [r5, #NODE_OFF_BATT_MV]
    cmp     r10, #0; beq 1f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 1f
    cmp     r6, #0
    ite     ne
    movne   r1, #90
    moveq   r1, #120
    mov     r0, r9; movs r2, #0; movs r3, #0
    bl      _cv_icon_ble
1:  cmp     r6, #0; beq 2f
    add     r0, sp, #48
    mov     r1, r6; movs r2, #0; bl _fmt_volts
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #127; movs r2, #2; add r3, sp, #48
    bl      _cv_right_col
2:
    /* Page/Node Title flush-left at x=1 */
    mov     r0, r5; mov r1, r10; mov r2, r8
    bl      _resolve_title
    mov     r3, r0
    movs    r0, #96
    cmp     r10, #0; beq 3f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 3f
    movs    r0, #88
3:  cmp     r6, #0
    it      eq
    addeq   r0, r0, #28
    strh    r0, [r9, #CV_XMAX]
    mov     r0, r9; movs r1, #1; movs r2, #2
    bl      _cv_text_fg
    movs    r0, #128; strh r0, [r9, #CV_XMAX]

    /* Full-width divider rule at y=10 (x=0..127) + active page bar at y=11 */
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #128; movs r3, #10
    bl      _cv_hline

    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 4f
    lsls    r1, r8, #7
    udiv    r1, r1, r11
    adds    r2, r8, #1
    lsls    r2, r2, #7
    udiv    r2, r2, r11
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r3, #11
    bl      _cv_hline
4:
    cmp     r8, #UI_PAGE_OTA_PROMPT; beq .Loled_ota_prompt
    cmp     r8, #UI_PAGE_BLE_PIN;    beq .Loled_ble_pin
    cmp     r8, #UI_PAGE_OTA_STATUS; beq .Loled_ota_status
    cmp     r10, #0; beq .Loled_rptr

    cmp     r8, #0; beq .Loled_cp0
    cmp     r8, #1; beq .Loled_cp1
    cmp     r8, #2; beq .Loled_nb
    cmp     r8, #3; beq .Loled_radio
    cmp     r8, #4; beq .Loled_gps
    b       .Loled_adv

.Loled_cp0:
    ldr     r0, =g_comp_ui_show_clock
    cbz     r0, .Loled_cp0_noclk
    ldrb    r0, [r0]
    cbz     r0, .Loled_cp0_noclk

    add     r0, sp, #48; mov r1, r5; bl _ui_fmt_home_clock
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #64; movs r2, #17; add r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]

    ldrb    r0, [r4, #UI_OFF_UNREAD]
    movs    r1, #8; str r1, [sp, #0]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #49; movs r2, #40; movs r3, #12
    bl      _cv_icon_env
    add     r0, sp, #96; ldrb r1, [r4, #UI_OFF_UNREAD]; bl _fmt_u32_p
    mov     r0, r9; movs r1, #66; movs r2, #41; add r3, sp, #96
    bl      _cv_text_fg
    b       .Loled_dots

.Loled_cp0_noclk:
    ldrb    r0, [r4, #UI_OFF_UNREAD]
    movs    r1, #16; str r1, [sp, #0]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #43; movs r2, #27; movs r3, #24
    bl      _cv_icon_env
    add     r0, sp, #48; ldrb r1, [r4, #UI_OFF_UNREAD]; bl _fmt_u32_p
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #75; movs r2, #28; add r3, sp, #48
    bl      _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Loled_dots

.Loled_cp1: /* OLED Messages (100% real runtime state!) */
    movs    r0, #0
    add     r1, sp, #148            /* &msg_from */
    add     r2, sp, #152            /* &msg_text */
    add     r3, sp, #12             /* &msg_ts */
    bl      _ui_get_msg
    cmp     r0, #0
    beq     .Loled_msg_empty

    add     r0, sp, #96
    mov     r1, r5
    ldr     r2, [sp, #12]
    bl      _fmt_msg_ts
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #126; movs r2, #15; add r3, sp, #96
    bl      _cv_right_col

    movs    r0, #98; strh r0, [r9, #CV_XMAX]
    mov     r0, r9; movs r1, #2; movs r2, #15; ldr r3, [sp, #148]
    bl      _cv_text_fg
    movs    r0, #128; strh r0, [r9, #CV_XMAX]

    movs    r0, #22; str r0, [sp, #0]; movs r0, #1; str r0, [sp, #4]
    mov     r0, r9; movs r1, #0; movs r2, #27; movs r3, #2
    bl      _cv_fill_rect

    movw    r0, #12
    orr     r0, r0, #(2 << 16)      /* step=12, max_lines=2 */
    str     r0, [sp, #0]
    ldr     r0, [sp, #152]
    str     r0, [sp, #4]
    mov     r0, r9; movs r1, #5; movs r2, #27; movs r3, #122
    bl      _cv_draw_wrapped
    b       .Loled_dots

.Loled_msg_empty:
    movs    r0, #12; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    mov     r0, r9; movs r1, #55; movs r2, #18; movs r3, #18
    bl      _cv_icon_env
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #64; movs r2, #37; ldr r3, =.Ls_no_msgs
    bl      _cv_center_col
    b       .Loled_dots

.Loled_nb:
    ldr     r6, [r5, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r6, #0; bne 1f
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #64; movs r2, #31; ldr r3, =.Ls_pusto
    bl      _cv_center_col
    b       .Loled_dots
1:  cmp     r6, #3; it hi; movhi r6, #3
    movs    r7, #0
.Loled_nb_lp:
    cmp     r7, r6; bhs .Loled_dots
    movs    r0, #0; str r0, [sp, #0]
    mov     r0, r5; mov r1, r7; add r2, sp, #48; add r3, sp, #96
    bl      _fmt_nbr_entry
    movs    r0, #12; mul r3, r7, r0; adds r3, r3, #16
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #2; movs r2, #126
    bl      _cv_kv_row
    adds    r7, r7, #1
    b       .Loled_nb_lp

.Loled_radio:
    add     r0, sp, #48
    ldr     r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    ldr     r1, =.Ls_sp_mhz; bl _fmt_cstr
    add     r0, sp, #96
    ldrsb   r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #15
    bl      _cv_kv_row

    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr
    ldrb    r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr
    ldr     r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr
    ldrb    r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    mov     r0, r9; movs r1, #1; movs r2, #27; add r3, sp, #48; bl _cv_text_fg

    add     r0, sp, #48; mov r1, r5; movs r2, #0; bl _fmt_rssi_lbl
    add     r0, sp, #96
    ldr     r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    movs    r1, #'/'; bl _fmt_chr
    ldr     r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #39
    bl      _cv_kv_row
    b       .Loled_dots

.Loled_gps:
    mov     r0, r9; movs r1, #1; movs r2, #15; movs r3, #10; bl _cv_sat
    mov     r0, r5; add r1, sp, #96; bl _ui_gps_info
    mov     r6, r0
    mov     r0, r9; movs r1, #15; movs r2, #17; add r3, sp, #96; bl _cv_text_fg
    cmp     r6, #1; beq 1f
    cmp     r6, #2; beq 2f
    mov     r0, r9; movs r1, #1; movs r2, #31; ldr r3, =.Ls_gps_wait; bl _cv_text_fg
    b       3f
2:  mov     r0, r9; movs r1, #1; movs r2, #31; ldr r3, =.Ls_gps_pwr_off; bl _cv_text_fg
    ldr     r0, =.Ls_act_gps_on; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #49; movs r3, #13; bl _cv_hold_pill
    b       .Lsrf_ok
1:  add     r0, sp, #48
    ldr     r1, [r5, #NODE_OFF_LAT]; bl _fmt_udeg
    movs    r1, #','; bl _fmt_chr; movs r1, #' '; bl _fmt_chr
    ldr     r1, [r5, #NODE_OFF_LON]; bl _fmt_udeg
    mov     r0, r9; movs r1, #1; movs r2, #31; add r3, sp, #48; bl _cv_text_fg
3:  ldr     r0, =.Ls_act_gps; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #49; movs r3, #13; bl _cv_hold_pill
    b       .Lsrf_ok

.Loled_adv:
    movs    r0, #0; str r0, [sp, #0]
    mov     r0, r9; movs r1, #16; movs r2, #25; movs r3, #10; bl _cv_icon_beacon
    mov     r0, r9; movs r1, #34; movs r2, #17; ldr r3, =.Ls_adv_local; bl _cv_text_fg
    mov     r0, r9; movs r1, #34; movs r2, #29; ldr r3, =.Ls_adv_0hop;  bl _cv_text_fg
    ldr     r0, =.Ls_act_send; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #49; movs r3, #13; bl _cv_hold_pill
    b       .Lsrf_ok

.Loled_rptr:
    cmp     r8, #0; beq .Loled_rp0
    cmp     r8, #1; beq .Loled_nb
    cmp     r8, #2; beq .Loled_rp2
    cmp     r8, #3; beq .Loled_rp3
    b       .Loled_rp4

.Loled_rp0:
    add     r0, sp, #96
    ldr     r1, =.Ls_id_pfx; bl _fmt_cstr
    add     r1, r5, #NODE_OFF_PUB_KEY; movs r2, #2; bl _fmt_hex
    ldr     r0, =.Ls_lbl_id; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #16; bl _cv_kv_row

    add     r0, sp, #96
    ldr     r1, [r5, #NODE_OFF_UPTIME_MS]; bl _fmt_uptime
    ldr     r0, =.Ls_lbl_up; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #29; bl _cv_kv_row

    ldr     r0, =.Ls_lbl_fw; str r0, [sp, #0]
    ldr     r0, =.Ls_fw_passport; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #42; bl _cv_kv_row
    b       .Loled_dots

.Loled_rp2:
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_rx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #15; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_tx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #26; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_FWD_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_fwd; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #37; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_ERR_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_crc; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #48; bl _cv_kv_row
    b       .Loled_dots

.Loled_rp3:
    add     r0, sp, #48
    ldr     r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #1; movs r2, #15; add r3, sp, #48; bl _cv_text_fg
    mov     r6, r0
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    adds    r1, r6, #3
    mov     r0, r9; movs r2, #21; ldr r3, =.Ls_mhz; bl _cv_text_fg

    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr
    ldrb    r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr
    ldrb    r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr
    ldr     r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    mov     r0, r9; movs r1, #1; movs r2, #33; add r3, sp, #48; bl _cv_text_fg

    add     r0, sp, #48
    ldrsb   r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    add     r0, sp, #96; movs r1, #1; bl _fmt_noise
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #45; bl _cv_kv_row
    b       .Loled_dots

.Loled_rp4:
    add     r0, sp, #96; mov r1, r5; bl _fmt_powersave_val
    ldr     r0, =.Ls_lbl_powersave; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #16; bl _cv_kv_row

    add     r0, sp, #96; bl _fmt_duty_val
    ldr     r0, =.Ls_lbl_duty; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #30; bl _cv_kv_row

    ldr     r0, =.Ls_act_ble_win; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #49; movs r3, #13; bl _cv_hold_pill
    b       .Lsrf_ok

.Loled_ota_prompt: /* OLED OTA Confirmation Prompt ("Запрос OTA") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148            /* done */
    add     r2, sp, #152            /* total */
    add     r3, sp, #12             /* ver */
    bl      _ui_ota_info

    /* Row 1 (y=15): version left + source ("BLE"/"LoRa"/"USB") right */
    movs    r0, #88; strh r0, [r9, #CV_XMAX]
    mov     r0, r9; movs r1, #1; movs r2, #15; ldr r3, [sp, #12]; bl _cv_text_fg
    movs    r0, #128; strh r0, [r9, #CV_XMAX]

    ldr     r3, =g_ui_ota_src
    cmp     r3, #0; beq 1f
    ldrb    r0, [r3]; cmp r0, #0; beq 1f
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #127; movs r2, #15; bl _cv_right_col
1:
    /* Row 2 (y=28): "Нажм: Отмена" left + "<total> КиБ" right */
    mov     r0, r9; movs r1, #1; movs r2, #28; ldr r3, =.Ls_ota_cancel_s; bl _cv_text_fg
    ldr     r1, [sp, #152]
    cmp     r1, #0; beq 2f
    add     r0, sp, #96
    lsrs    r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #127; movs r2, #28; add r3, sp, #96; bl _cv_right_col
2:
    /* Row 3 (y=44, h=14): Centered Hold Pill "[ (.) Удерж: Принять ]" */
    ldr     r0, =.Ls_ota_accept_s; str r0, [sp, #0]
    mov     r0, r9; movs r1, #12; movs r2, #44; movs r3, #14; bl _cv_hold_pill
    b       .Lsrf_ok

.Loled_ota_status: /* OLED OTA Live Status & Progress ("Обновление ПО") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148
    add     r2, sp, #152
    add     r3, sp, #12
    bl      _ui_ota_info
    mov     r6, r0                  /* stage_cstr */

    add     r0, sp, #96
    ldr     r1, [sp, #144]
    ldr     r2, [sp, #148]
    ldr     r3, [sp, #152]
    bl      _fmt_ota_right
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #127; movs r2, #15; add r3, sp, #96; bl _cv_right_col

    movs    r0, #96; strh r0, [r9, #CV_XMAX]
    mov     r0, r9; movs r1, #1; movs r2, #15; mov r3, r6; bl _cv_text_fg
    movs    r0, #128; strh r0, [r9, #CV_XMAX]

    movs    r0, #12; str r0, [sp, #0]
    ldr     r0, [sp, #148]; str r0, [sp, #4]
    ldr     r0, [sp, #152]; str r0, [sp, #8]
    mov     r0, r9; movs r1, #0; movs r2, #28; movs r3, #128; bl _cv_progress

    add     r0, sp, #48
    ldr     r1, [sp, #148]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sl_sp; bl _fmt_cstr
    ldr     r1, [sp, #152]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
    add     r0, sp, #48; str r0, [sp, #0]
    ldr     r0, [sp, #12]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #1; movs r2, #127; movs r3, #46
    bl      _cv_kv_row
    b       .Lsrf_ok

.Loled_ble_pin:
    mov     r0, r9; movs r1, #6; movs r2, #18; movs r3, #1; bl _cv_icon_ble
    mov     r0, r9; movs r1, #26; movs r2, #17; ldr r3, =.Ls_ble_enter; bl _cv_text_fg
    add     r0, sp, #48; bl _fmt_ble_pin6
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #26; movs r2, #32; add r3, sp, #48; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Lsrf_ok

.Loled_dots:
    mov     r0, r9; movs r1, #60; mov r2, r8; mov r3, r11
    cmp     r2, r3; it hs; subhs r2, r3, #1
    bl      _cv_dots
    b       .Lsrf_ok
    .ltorg

/* ============================================================================
 * LAYOUT B: Full-Bleed 160x80 RGB565 IPS TFT (mode 1: Heltec T096)
 * ============================================================================ */
.Llay_tft160:
    movs    r0, #14; str r0, [sp, #0]; movw r0, #COL_TFT_HDR; str r0, [sp, #4]
    mov     r0, r9; movs r1, #0; movs r2, #0; movs r3, #160; bl _cv_fill_rect

    movw    r0, #COL_TFT_CARDBD; str r0, [sp, #0]
    mov     r0, r9; movs r1, #0; movs r2, #160; movs r3, #14; bl _cv_hline

    cmp     r8, #UI_PAGE_OTA_STATUS; bhs .Lt160_modal_bar
    movs    r3, #160; mul r1, r8, r3; udiv r1, r1, r11
    adds    r0, r8, #1; mul r2, r0, r3; udiv r2, r2, r11
    b       .Lt160_draw_bar
.Lt160_modal_bar:
    movs    r1, #0; movs r2, #160
.Lt160_draw_bar:
    str     r1, [sp, #8]
    str     r2, [sp, #12]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r3, #14; bl _cv_hline
    ldr     r1, [sp, #8]
    ldr     r2, [sp, #12]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r3, #15; bl _cv_hline

    ldrh    r6, [r5, #NODE_OFF_BATT_MV]
    cmp     r10, #0; beq 1f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 1f
    cmp     r6, #0
    ite     ne
    movne   r1, #118
    moveq   r1, #149
    mov     r0, r9; movs r2, #2; movs r3, #0; bl _cv_icon_ble
1:  cmp     r6, #0; beq 2f
    add     r0, sp, #48; mov r1, r6; movs r2, #0; bl _fmt_volts
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #156; movs r2, #3; add r3, sp, #48; bl _cv_right_col
2:
    mov     r0, r5; mov r1, r10; mov r2, r8; bl _resolve_title
    mov     r3, r0
    movs    r0, #124
    cmp     r10, #0; beq 3f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 3f
    movs    r0, #115
3:  cmp     r6, #0; it eq; addeq r0, r0, #28
    strh    r0, [r9, #CV_XMAX]
    mov     r0, r9; movs r1, #4; movs r2, #3; bl _cv_text_fg
    movs    r0, #160; strh r0, [r9, #CV_XMAX]

    cmp     r8, #UI_PAGE_OTA_STATUS
    ite     hs
    movhs   r0, #58
    movlo   r0, #52
    str     r0, [sp, #0]
    mov     r0, r9; movs r1, #3; movs r2, #18; movs r3, #154; bl _cv_card

    cmp     r8, #UI_PAGE_OTA_PROMPT; beq .Lt160_ota_prompt
    cmp     r8, #UI_PAGE_BLE_PIN;    beq .Lt160_ble_pin
    cmp     r8, #UI_PAGE_OTA_STATUS; beq .Lt160_ota_status
    cmp     r10, #0; beq .Lt160_rptr
    cmp     r8, #0; beq .Lt160_cp0
    cmp     r8, #1; beq .Lt160_cp1
    cmp     r8, #2; beq .Lt160_nb
    cmp     r8, #3; beq .Lt160_radio
    cmp     r8, #4; beq .Lt160_gps
    b       .Lt160_adv

.Lt160_cp0:
    add     r0, sp, #48; mov r1, r5; bl _ui_fmt_home_clock
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #24; movs r2, #37; add r3, sp, #48; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]

    ldrb    r0, [r4, #UI_OFF_UNREAD]
    movs    r1, #16; str r1, [sp, #0]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #96; movs r2, #36; movs r3, #24; bl _cv_icon_env

    add     r0, sp, #96; ldrb r1, [r4, #UI_OFF_UNREAD]; bl _fmt_u32_p
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #126; movs r2, #37; add r3, sp, #96; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Lt160_dots

.Lt160_cp1: /* T096 160x80 Messages (100% real runtime state!) */
    movs    r0, #0
    add     r1, sp, #148
    add     r2, sp, #152
    add     r3, sp, #12
    bl      _ui_get_msg
    cmp     r0, #0; beq .Lt160_msg_empty

    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #150; movs r2, #23; add r3, sp, #96; bl _cv_right_col

    movs    r0, #118; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #23; ldr r3, [sp, #148]; bl _cv_text_col
    movs    r0, #160; strh r0, [r9, #CV_XMAX]

    movs    r0, #24; str r0, [sp, #0]; ldrh r0, [r9, #CV_ACC]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #9; movs r2, #36; movs r3, #2; bl _cv_fill_rect

    movw    r0, #13
    orr     r0, r0, #(2 << 16)
    str     r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #15; movs r2, #37; movs r3, #136
    bl      _cv_draw_wrapped
    b       .Lt160_dots

.Lt160_msg_empty:
    movs    r0, #14; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    mov     r0, r9; movs r1, #69; movs r2, #26; movs r3, #22; bl _cv_icon_env
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #80; movs r2, #48; ldr r3, =.Ls_no_msgs; bl _cv_center_col
    b       .Lt160_dots

.Lt160_nb:
    ldr     r6, [r5, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r6, #0; bne 1f
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #80; movs r2, #40; ldr r3, =.Ls_pusto; bl _cv_center_col
    b       .Lt160_dots
1:  cmp     r6, #3; it hi; movhi r6, #3
    movs    r7, #0
2:  cmp     r7, r6; bhs .Lt160_dots
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r5; mov r1, r7; add r2, sp, #48; add r3, sp, #96
    bl      _fmt_nbr_entry
    movs    r0, #15; mul r3, r7, r0; adds r3, r3, #23
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; bl _cv_kv_row
    adds    r7, r7, #1; b 2b

.Lt160_radio:
    add     r0, sp, #48; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    ldr     r1, =.Ls_sp_mhz; bl _fmt_cstr
    add     r0, sp, #96; ldrsb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #23; add r3, sp, #48; bl _cv_text_col
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #150; movs r2, #23; add r3, sp, #96; bl _cv_right_col

    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    mov     r0, r9; movs r1, #10; movs r2, #38; add r3, sp, #48; bl _cv_text_fg

    add     r0, sp, #48; mov r1, r5; movs r2, #1; bl _fmt_rssi_lbl
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    movs    r1, #'/'; bl _fmt_chr; ldr r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    add     r0, sp, #48; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #53; bl _cv_kv_row
    b       .Lt160_dots

.Lt160_gps:
    mov     r0, r9; movs r1, #10; movs r2, #23; movs r3, #11; bl _cv_sat
    mov     r0, r5; add r1, sp, #96; bl _ui_gps_info
    mov     r6, r0
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #26; movs r2, #25; add r3, sp, #96; bl _cv_text_col
    cmp     r6, #1; beq 1f
    cmp     r6, #2; beq 2f
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #38; ldr r3, =.Ls_gps_wait; bl _cv_text_col
    b       3f
2:  ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #38; ldr r3, =.Ls_gps_pwr_off; bl _cv_text_col
    ldr     r0, =.Ls_act_gps_on; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #52; movs r3, #13; bl _cv_hold_pill
    b       .Lt160_dots
1:  add     r0, sp, #48; ldr r1, [r5, #NODE_OFF_LAT]; bl _fmt_udeg
    movs    r1, #' '; bl _fmt_chr
    ldr     r1, [r5, #NODE_OFF_LON]; bl _fmt_udeg
    mov     r0, r9; movs r1, #10; movs r2, #38; add r3, sp, #48; bl _cv_text_fg
3:  ldr     r0, =.Ls_act_gps; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #52; movs r3, #13; bl _cv_hold_pill
    b       .Lt160_dots

.Lt160_adv:
    mov     r0, r10; eor r0, r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #26; movs r2, #33; movs r3, #11; bl _cv_icon_beacon
    mov     r0, r9; movs r1, #48; movs r2, #24; ldr r3, =.Ls_adv_local; bl _cv_text_fg
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #48; movs r2, #36; ldr r3, =.Ls_adv_0hop; bl _cv_text_col
    ldr     r0, =.Ls_act_send; str r0, [sp, #0]
    mov     r0, r9; movs r1, #48; movs r2, #51; movs r3, #13; bl _cv_hold_pill
    b       .Lt160_dots

.Lt160_rptr:
    cmp     r8, #0; beq .Lt160_rp0
    cmp     r8, #1; beq .Lt160_nb
    cmp     r8, #2; beq .Lt160_rp2
    cmp     r8, #3; beq .Lt160_rp3
    b       .Lt160_rp4

.Lt160_rp0:
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #23; ldr r3, =.Ls_lbl_id; bl _cv_text_col
    add     r0, sp, #96; ldr r1, =.Ls_id_pfx; bl _fmt_cstr
    add     r1, r5, #NODE_OFF_PUB_KEY; movs r2, #2; bl _fmt_hex
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #150; movs r2, #23; add r3, sp, #96; bl _cv_right_col

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_UPTIME_MS]; bl _fmt_uptime
    ldr     r0, =.Ls_lbl_up; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #38; bl _cv_kv_row

    ldr     r0, =.Ls_lbl_fw; str r0, [sp, #0]; ldr r0, =.Ls_fw_passport; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #53; bl _cv_kv_row
    b       .Lt160_dots

.Lt160_rp2:
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_rx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #76; movs r3, #23; bl _cv_kv_row
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_tx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #84; movs r2, #150; movs r3, #23; bl _cv_kv_row
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_FWD_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_fwd; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #76; movs r3, #38; bl _cv_kv_row
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_ERR_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_crc; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #84; movs r2, #150; movs r3, #38; bl _cv_kv_row
    add     r0, sp, #96; bl _fmt_airtime_val
    ldr     r0, =.Ls_lbl_air; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #53; bl _cv_kv_row
    b       .Lt160_dots

.Lt160_rp3:
    add     r0, sp, #48; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #22; add r3, sp, #48; bl _cv_text_col
    mov     r6, r0
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    adds    r1, r6, #4
    mov     r0, r9; movs r2, #28; ldr r3, =.Ls_mhz; bl _cv_text_fg
    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    mov     r0, r9; movs r1, #10; movs r2, #40; add r3, sp, #48; bl _cv_text_fg

    add     r0, sp, #48; ldrsb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    add     r0, sp, #96; movs r1, #1; bl _fmt_noise
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #54; bl _cv_kv_row
    b       .Lt160_dots

.Lt160_rp4:
    add     r0, sp, #96; mov r1, r5; bl _fmt_powersave_val
    ldr     r0, =.Ls_lbl_powersave; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #23; bl _cv_kv_row
    add     r0, sp, #96; bl _fmt_duty_val
    ldr     r0, =.Ls_lbl_duty; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #37; bl _cv_kv_row
    ldr     r0, =.Ls_act_ble_win; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #52; movs r3, #13; bl _cv_hold_pill
    b       .Lt160_dots

.Lt160_ota_prompt: /* T096 160x80 OTA Confirmation Prompt ("Запрос OTA") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_ota_info

    /* Build right badge: "<src> · <N> КиБ" or "<N> КиБ" */
    add     r0, sp, #96
    movs    r2, #0; strb r2, [r0]
    ldr     r1, =g_ui_ota_src
    cmp     r1, #0; beq 1f
    ldrb    r2, [r1]; cmp r2, #0; beq 1f
    bl      _fmt_cstr
    ldr     r2, [sp, #152]; cmp r2, #0; beq 2f
    ldr     r1, =.Ls_middot_sp; bl _fmt_cstr
1:  ldr     r1, [sp, #152]; cmp r1, #0; beq 2f
    lsrs    r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
2:  ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #150; movs r2, #23; add r3, sp, #96; bl _cv_right_col

    movs    r0, #88; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #23; ldr r3, [sp, #12]; bl _cv_text_col
    movs    r0, #160; strh r0, [r9, #CV_XMAX]

    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #38; ldr r3, =.Ls_ota_cancel_s; bl _cv_text_col

    ldr     r0, =.Ls_ota_accept_s; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #54; movs r3, #14; bl _cv_hold_pill
    b       .Lsrf_ok

.Lt160_ota_status: /* T096 160x80 OTA Live Status & Progress ("Обновление ПО") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_ota_info
    mov     r6, r0

    add     r0, sp, #96
    ldr     r1, [sp, #144]; ldr r2, [sp, #148]; ldr r3, [sp, #152]
    bl      _fmt_ota_right
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #150; movs r2, #24; add r3, sp, #96; bl _cv_right_col

    movs    r0, #114; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #10; movs r2, #24; mov r3, r6; bl _cv_text_col
    movs    r0, #160; strh r0, [r9, #CV_XMAX]

    movs    r0, #13; str r0, [sp, #0]
    ldr     r0, [sp, #148]; str r0, [sp, #4]
    ldr     r0, [sp, #152]; str r0, [sp, #8]
    mov     r0, r9; movs r1, #10; movs r2, #39; movs r3, #140; bl _cv_progress

    add     r0, sp, #48
    ldr     r1, [sp, #148]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sl_sp; bl _fmt_cstr
    ldr     r1, [sp, #152]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
    add     r0, sp, #48; str r0, [sp, #0]; ldr r0, [sp, #12]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; movs r3, #58; bl _cv_kv_row
    b       .Lsrf_ok

.Lt160_ble_pin:
    mov     r0, r9; movs r1, #14; movs r2, #35; movs r3, #1; bl _cv_icon_ble
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #36; movs r2, #25; ldr r3, =.Ls_ble_enter; bl _cv_text_col
    add     r0, sp, #48; bl _fmt_ble_pin6
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #36; movs r2, #40; add r3, sp, #48; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Lsrf_ok

.Lt160_dots:
    mov     r0, r9; movs r1, #74; mov r2, r8; mov r3, r11
    cmp     r2, r3; it hs; subhs r2, r3, #1
    bl      _cv_dots
    b       .Lsrf_ok
    .ltorg

/* ============================================================================
 * LAYOUT C: Large High-Res Screens (240x135 ST7789 TFT, 200x200 & 250x122 EPD)
 * ============================================================================ */
.Llay_large:
    ldrh    r6, [r9, #CV_W]         /* W: 240, 200, or 250 */
    ldrh    r7, [r9, #CV_H]         /* H: 135, 200, or 122 */

    ldrb    r0, [r9, #CV_MODE]
    cmp     r0, #2; bne 1f
    movs    r0, #22; str r0, [sp, #0]; movw r0, #COL_TFT_HDR; str r0, [sp, #4]
    mov     r0, r9; movs r1, #0; movs r2, #0; mov r3, r6; bl _cv_fill_rect
1:
    ldrh    r0, [r9, #CV_FG]
    ldrb    r1, [r9, #CV_MODE]; cmp r1, #2; it eq; movweq r0, #COL_TFT_CARDBD
    str     r0, [sp, #0]; mov r0, r9; movs r1, #0; mov r2, r6; movs r3, #22; bl _cv_hline
    ldrh    r0, [r9, #CV_FG]
    ldrb    r1, [r9, #CV_MODE]; cmp r1, #2; it eq; movweq r0, #COL_TFT_CARDBD
    str     r0, [sp, #0]; mov r0, r9; movs r1, #0; mov r2, r6; movs r3, #23; bl _cv_hline

    cmp     r8, #UI_PAGE_OTA_STATUS; bhs .Llg_modal_bar
    mul     r1, r8, r6; udiv r1, r1, r11
    adds    r0, r8, #1; mul r2, r0, r6; udiv r2, r2, r11
    b       .Llg_draw_bar
.Llg_modal_bar:
    movs    r1, #0; mov r2, r6
.Llg_draw_bar:
    str     r1, [sp, #8]
    str     r2, [sp, #12]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r3, #24; bl _cv_hline
    ldr     r1, [sp, #8]
    ldr     r2, [sp, #12]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r3, #25; bl _cv_hline

    /* Right status cluster: optional Volts + BLE icon on normal Companion pages */
    ldrh    r0, [r5, #NODE_OFF_BATT_MV]
    str     r0, [sp, #12]           /* save batt_mv */
    cmp     r0, #0; beq 2f
    mov     r1, r0; add r0, sp, #48; movs r2, #0; bl _fmt_volts
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; subs r1, r6, #6; movs r2, #8; add r3, sp, #48; bl _cv_right_col
2:
    cmp     r10, #0; beq 3f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 3f
    ldr     r0, [sp, #12]
    cmp     r0, #0
    ite     ne
    subne   r1, r6, #51
    subeq   r1, r6, #20
    mov     r0, r9; movs r2, #3; movs r3, #1; bl _cv_icon_ble
3:
    mov     r0, r5; mov r1, r10; mov r2, r8; bl _resolve_title
    mov     r3, r0
    subs    r0, r6, #38
    cmp     r10, #0; beq 4f
    cmp     r8, #UI_PAGE_OTA_STATUS; bhs 4f
    subs    r0, r6, #55
4:  ldr     r1, [sp, #12]
    cmp     r1, #0; it eq; addeq r0, r0, #32
    strh    r0, [r9, #CV_XMAX]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #6; movs r2, #4; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    cmp     r8, #UI_PAGE_OTA_STATUS
    ite     hs
    subhs   r0, r7, #36
    sublo   r0, r7, #44
    str     r0, [sp, #0]
    mov     r0, r9; movs r1, #4; movs r2, #30; subs r3, r6, #8; bl _cv_card

    cmp     r8, #UI_PAGE_OTA_PROMPT; beq .Llg_ota_prompt
    cmp     r8, #UI_PAGE_BLE_PIN;    beq .Llg_ble_pin
    cmp     r8, #UI_PAGE_OTA_STATUS; beq .Llg_ota_status
    cmp     r10, #0; beq .Llg_rptr
    cmp     r8, #0; beq .Llg_cp0
    cmp     r8, #1; beq .Llg_cp1
    cmp     r8, #2; beq .Llg_nb
    cmp     r8, #3; beq .Llg_radio
    cmp     r8, #4; beq .Llg_gps
    b       .Llg_adv

.Llg_cp0:
    add     r0, sp, #48; mov r1, r5; bl _ui_fmt_home_clock
    cmp     r7, #170; bhs .Llg_cp0_sq

    movs    r0, #3; strb r0, [r9, #CV_SCALE]
    subs    r1, r6, #162; lsrs r1, r1, #1
    adds    r2, r7, #16;  lsrs r2, r2, #1; subs r2, r2, #10
    mov     r0, r9; add r3, sp, #48; bl _cv_text_fg

    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    ldrb    r0, [r4, #UI_OFF_UNREAD]
    movs    r1, #22; str r1, [sp, #0]; str r0, [sp, #4]
    subs    r1, r6, #162; lsrs r1, r1, #1; adds r1, r1, #105
    adds    r2, r7, #16;  lsrs r2, r2, #1; subs r2, r2, #11
    mov     r0, r9; movs r3, #32; bl _cv_icon_env

    add     r0, sp, #96; ldrb r1, [r4, #UI_OFF_UNREAD]; bl _fmt_u32_p
    movs    r0, #3; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    subs    r1, r6, #162; lsrs r1, r1, #1; adds r1, r1, #147
    adds    r2, r7, #16;  lsrs r2, r2, #1; subs r2, r2, #10
    mov     r0, r9; add r3, sp, #96; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Llg_dots

.Llg_cp0_sq:
    movs    r0, #3; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #100; movs r2, #74; add r3, sp, #48; bl _cv_center_col

    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    ldrb    r0, [r4, #UI_OFF_UNREAD]
    movs    r1, #24; str r1, [sp, #0]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #68; movs r2, #116; movs r3, #36; bl _cv_icon_env

    add     r0, sp, #96; ldrb r1, [r4, #UI_OFF_UNREAD]; bl _fmt_u32_p
    movs    r0, #3; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #116; movs r2, #118; add r3, sp, #96; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Llg_dots

.Llg_cp1: /* Large Messages (100% real runtime state, 1 or 2 messages!) */
    movs    r0, #0
    add     r1, sp, #148
    add     r2, sp, #152
    add     r3, sp, #12
    bl      _ui_get_msg
    cmp     r0, #0; beq .Llg_msg_empty

    /* Check if 2+ messages AND screen tall enough (H >= 130: 240x135 & 200x200) */
    cmp     r0, #2; blo .Llg_msg_single
    cmp     r7, #170; bhs .Llg_msg_two_sq
    cmp     r7, #130; blo .Llg_msg_single

    /* 240x135 2-message list */
    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #36; add r3, sp, #96; bl _cv_right_col
    subs    r0, r6, #46; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; movs r2, #36; ldr r3, [sp, #148]; bl _cv_text_col
    strh    r6, [r9, #CV_XMAX]
    movs    r0, #20; str r0, [sp, #0]; ldrh r0, [r9, #CV_ACC]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r2, #48; movs r3, #2; bl _cv_fill_rect
    movw    r0, #11; orr r0, r0, #(2 << 16); str r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    subs    r3, r6, #34; mov r0, r9; movs r1, #20; movs r2, #48; bl _cv_draw_wrapped

    ldrh    r0, [r9, #CV_CARDBD]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; subs r2, r6, #14; movs r3, #73; bl _cv_hline

    movs    r0, #1; add r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_get_msg
    cmp     r0, #0; beq .Llg_dots
    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #79; add r3, sp, #96; bl _cv_right_col
    subs    r0, r6, #46; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; movs r2, #79; ldr r3, [sp, #148]; bl _cv_text_col
    strh    r6, [r9, #CV_XMAX]
    movs    r0, #20; str r0, [sp, #0]; ldrh r0, [r9, #CV_DIM]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r2, #91; movs r3, #2; bl _cv_fill_rect
    movw    r0, #11; orr r0, r0, #(2 << 16); str r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    subs    r3, r6, #34; mov r0, r9; movs r1, #20; movs r2, #91; bl _cv_draw_wrapped
    b       .Llg_dots

.Llg_msg_two_sq: /* 200x200 Square E-Paper 2-message list */
    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #42; add r3, sp, #96; bl _cv_right_col

    subs    r0, r6, #46; strh r0, [r9, #CV_XMAX]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; movs r2, #38; ldr r3, [sp, #148]; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    movs    r0, #26; str r0, [sp, #0]; ldrh r0, [r9, #CV_ACC]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r2, #58; movs r3, #3; bl _cv_fill_rect

    movw    r0, #14; orr r0, r0, #(2 << 16); str r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    subs    r3, r6, #36; mov r0, r9; movs r1, #22; movs r2, #60; bl _cv_draw_wrapped

    ldrh    r0, [r9, #CV_CARDBD]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; subs r2, r6, #14; movs r3, #96; bl _cv_hline

    movs    r0, #1; add r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_get_msg
    cmp     r0, #0; beq .Llg_dots
    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #108; add r3, sp, #96; bl _cv_right_col

    subs    r0, r6, #46; strh r0, [r9, #CV_XMAX]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #14; movs r2, #104; ldr r3, [sp, #148]; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    movw    r0, #14; orr r0, r0, #(2 << 16); str r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    subs    r3, r6, #28; mov r0, r9; movs r1, #14; movs r2, #126; bl _cv_draw_wrapped
    b       .Llg_dots

.Llg_msg_single: /* Hero single-message view (or 250x122 wide card) */
    add     r0, sp, #96; mov r1, r5; ldr r2, [sp, #12]; bl _fmt_msg_ts
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #42; add r3, sp, #96; bl _cv_right_col

    subs    r0, r6, #48; strh r0, [r9, #CV_XMAX]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; movs r2, #38; ldr r3, [sp, #148]; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    cmp     r7, #130
    ite     hs
    movhs   r0, #40
    movlo   r0, #28
    str     r0, [sp, #0]; ldrh r0, [r9, #CV_ACC]; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r2, #58; movs r3, #3; bl _cv_fill_rect

    movw    r0, #14
    cmp     r7, #130
    ite     hs
    orrhs   r0, r0, #(3 << 16)
    orrlo   r0, r0, #(2 << 16)
    str     r0, [sp, #0]
    ldr     r0, [sp, #152]; str r0, [sp, #4]
    subs    r3, r6, #36
    mov     r0, r9; movs r1, #22; movs r2, #60; bl _cv_draw_wrapped
    b       .Llg_dots

.Llg_msg_empty:
    adds    r2, r7, #12; lsrs r2, r2, #1
    movs    r0, #20; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    subs    r1, r6, #32; lsrs r1, r1, #1
    subs    r2, r2, #22
    mov     r0, r9; movs r3, #32; bl _cv_icon_env
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    lsrs    r1, r6, #1
    adds    r2, r7, #12; lsrs r2, r2, #1; adds r2, r2, #6
    mov     r0, r9; ldr r3, =.Ls_no_msgs; bl _cv_center_col
    b       .Llg_dots

.Llg_nb:
    ldr     r0, [r5, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r0, #0; bne 1f
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    lsrs    r1, r6, #1; adds r2, r7, #10; lsrs r2, r2, #1
    mov     r0, r9; ldr r3, =.Ls_pusto; bl _cv_center_col
    b       .Llg_dots
1:  cmp     r7, #170
    ite     hs
    movhs   r2, #4
    movlo   r2, #3
    cmp     r0, r2; it hi; movhi r0, r2
    str     r0, [sp, #148]          /* max_rows */
    movs    r1, #0
    str     r1, [sp, #152]          /* row_idx */
.Llg_nb_lp:
    ldr     r1, [sp, #152]
    ldr     r0, [sp, #148]
    cmp     r1, r0; bhs .Llg_dots
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r5; add r2, sp, #48; add r3, sp, #96
    bl      _fmt_nbr_entry
    ldr     r1, [sp, #152]
    cmp     r7, #170
    ite     hs
    movhs   r0, #24
    movlo   r0, #20
    mul     r3, r1, r0
    adds    r3, r3, #40
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; bl _cv_kv_row
    ldr     r1, [sp, #152]; adds r1, r1, #1; str r1, [sp, #152]
    b       .Llg_nb_lp

.Llg_radio:
    add     r0, sp, #48; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    ldr     r1, =.Ls_sp_mhz; bl _fmt_cstr
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; movs r2, #38; add r3, sp, #48; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]

    add     r0, sp, #96; ldrsb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    subs    r1, r6, #14; mov r0, r9; movs r2, #43; add r3, sp, #96; bl _cv_right_col

    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    add     r0, sp, #96; movs r1, #0; bl _fmt_noise
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r3, #64; bl _cv_kv_row

    add     r0, sp, #48; mov r1, r5; movs r2, #1; bl _fmt_rssi_lbl
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    movs    r1, #' '; bl _fmt_chr; movs r1, #'/'; bl _fmt_chr; movs r1, #' '; bl _fmt_chr
    ldr     r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r3, #82; bl _cv_kv_row
    b       .Llg_dots

.Llg_gps:
    mov     r0, r5; add r1, sp, #96; bl _ui_gps_info
    str     r0, [sp, #148]
    cmp     r0, #1; beq .Llg_gps_fix

    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #14; movs r2, #40; add r3, sp, #96; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    ldr     r1, [sp, #148]
    cmp     r1, #2
    ite     eq
    ldreq   r3, =.Ls_gps_pwr_off
    ldrne   r3, =.Ls_gps_wait
    mov     r0, r9; movs r1, #14; movs r2, #64; bl _cv_text_col
    mov     r0, r9; movs r1, #14; movs r2, #80; movs r3, #14; bl _cv_sat
    ldr     r1, [sp, #148]
    cmp     r1, #2
    ite     eq
    ldreq   r0, =.Ls_act_gps_on
    ldrne   r0, =.Ls_act_gps
    str     r0, [sp, #0]
    subs    r1, r6, #96; subs r2, r7, #38
    mov     r0, r9; movs r3, #17; bl _cv_hold_pill
    b       .Llg_dots

.Llg_gps_fix:
    add     r0, sp, #48; ldr r1, [r5, #NODE_OFF_LAT]; bl _fmt_udeg
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #14; movs r2, #38; add r3, sp, #48; bl _cv_text_fg
    add     r0, sp, #48; ldr r1, [r5, #NODE_OFF_LON]; bl _fmt_udeg
    mov     r0, r9; movs r1, #14; movs r2, #58; add r3, sp, #48; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]

    mov     r0, r9; movs r1, #14; movs r2, #80; movs r3, #14; bl _cv_sat
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #34; movs r2, #84; add r3, sp, #96; bl _cv_text_col

    ldr     r0, =.Ls_act_gps; str r0, [sp, #0]
    subs    r1, r6, #96; subs r2, r7, #38
    mov     r0, r9; movs r3, #17; bl _cv_hold_pill
    b       .Llg_dots

.Llg_adv:
    mov     r0, r10; eor r0, r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #34; movs r2, #56; movs r3, #16; bl _cv_icon_beacon
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    mov     r0, r9; movs r1, #66; movs r2, #42
    cmp     r10, #0; ite ne; ldrne r3, =.Ls_adv_local; ldreq r3, =.Ls_adv_flood
    bl      _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #66; movs r2, #62
    cmp     r10, #0; ite ne; ldrne r3, =.Ls_adv_0hop; ldreq r3, =.Ls_adv_fsub
    bl      _cv_text_col

    ldr     r0, =.Ls_act_send; str r0, [sp, #0]
    mov     r0, r9; movs r1, #66; subs r2, r7, #38; movs r3, #17; bl _cv_hold_pill
    b       .Llg_dots

.Llg_rptr:
    cmp     r8, #0; beq .Llg_rp0
    cmp     r8, #1; beq .Llg_nb
    cmp     r8, #2; beq .Llg_rp2
    cmp     r8, #3; beq .Llg_rp3
    b       .Llg_rp4

.Llg_rp0:
    add     r0, sp, #48; ldr r1, =.Ls_id_hash; bl _fmt_cstr
    add     r1, r5, #NODE_OFF_PUB_KEY; movs r2, #2; bl _fmt_hex
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #44; movlo r2, #38
    mov     r0, r9; movs r1, #14; add r3, sp, #48; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]

    ldrh    r0, [r9, #CV_CARDBD]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r3, #70; movlo r3, #58
    mov     r0, r9; movs r1, #14; subs r2, r6, #14; bl _cv_hline

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_UPTIME_MS]; bl _fmt_uptime
    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_up; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #86; movlo r3, #66
    mov     r0, r9; movs r1, #14; bl _cv_kv_row

    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_fw; str r0, [sp, #0]; ldr r0, =.Ls_fw_passport; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #112; movlo r3, #84
    mov     r0, r9; movs r1, #14; bl _cv_kv_row
    b       .Llg_dots

.Llg_rp2:
    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_RX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_rx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; lsrs r2, r6, #1; subs r2, r2, #8; movs r3, #40; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_TX_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_tx; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    lsrs    r1, r6, #1; adds r1, r1, #6; subs r2, r6, #14
    mov     r0, r9; movs r3, #40; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_FWD_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_fwd; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; lsrs r2, r6, #1; subs r2, r2, #8; movs r3, #62; bl _cv_kv_row

    add     r0, sp, #96; ldr r1, [r5, #NODE_OFF_ERR_COUNT]; bl _fmt_u32_p
    ldr     r0, =.Ls_lbl_crc; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    lsrs    r1, r6, #1; adds r1, r1, #6; subs r2, r6, #14
    mov     r0, r9; movs r3, #62; bl _cv_kv_row

    add     r0, sp, #96; bl _fmt_airtime_val
    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_air; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r3, #84; bl _cv_kv_row
    b       .Llg_dots

.Llg_rp3:
    add     r0, sp, #48; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; bl _fmt_freq_mhz
    movs    r0, #3; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #44; movlo r2, #38
    mov     r0, r9; movs r1, #14; add r3, sp, #48; bl _cv_text_col
    mov     r2, r0
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    adds    r1, r2, #6
    cmp     r7, #170; ite hs; movhs r2, #51; movlo r2, #45
    mov     r0, r9; ldr r3, =.Ls_mhz; bl _cv_text_fg
    movs    r0, #1; strb r0, [r9, #CV_SCALE]

    add     r0, sp, #48
    ldr     r1, =.Ls_sf; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_cr; bl _fmt_cstr; ldrb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; bl _fmt_u32_p
    ldr     r1, =.Ls_dot_bw; bl _fmt_cstr; ldr r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; bl _fmt_bw_khz
    cmp     r7, #170; ite hs; movhs r2, #80; movlo r2, #68
    mov     r0, r9; movs r1, #14; add r3, sp, #48; bl _cv_text_fg

    add     r0, sp, #48; ldrsb r1, [r5, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; bl _fmt_i32_p
    ldr     r1, =.Ls_sp_dbm; bl _fmt_cstr
    add     r0, sp, #96; movs r1, #1; bl _fmt_noise
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #104; movlo r3, #86
    mov     r0, r9; movs r1, #14; bl _cv_kv_row
    b       .Llg_dots

.Llg_rp4:
    add     r0, sp, #96; mov r1, r5; bl _fmt_powersave_val
    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_powersave; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #46; movlo r3, #40
    mov     r0, r9; movs r1, #14; bl _cv_kv_row

    add     r0, sp, #96; bl _fmt_duty_val
    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_duty; str r0, [sp, #0]; add r0, sp, #96; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #70; movlo r3, #60
    mov     r0, r9; movs r1, #14; bl _cv_kv_row

    ldr     r0, =.Ls_act_ble_win; str r0, [sp, #0]
    mov     r0, r9; movs r1, #14; subs r2, r7, #36; movs r3, #16; bl _cv_hold_pill
    b       .Llg_dots

.Llg_ota_prompt: /* Large OTA Confirmation Prompt ("Запрос OTA") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_ota_info

    add     r0, sp, #96
    movs    r2, #0; strb r2, [r0]
    ldr     r1, =g_ui_ota_src
    cmp     r1, #0; beq 1f
    ldrb    r2, [r1]; cmp r2, #0; beq 1f
    bl      _fmt_cstr
    ldr     r2, [sp, #152]; cmp r2, #0; beq 2f
    ldr     r1, =.Ls_middot_sp; bl _fmt_cstr
1:  ldr     r1, [sp, #152]; cmp r1, #0; beq 2f
    lsrs    r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
2:  ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    subs    r1, r6, #14
    cmp     r7, #170; ite hs; movhs r2, #46; movlo r2, #40
    mov     r0, r9; add r3, sp, #96; bl _cv_right_col

    subs    r0, r6, #78; strh r0, [r9, #CV_XMAX]
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #42; movlo r2, #36
    mov     r0, r9; movs r1, #14; ldr r3, [sp, #12]; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    cmp     r7, #170; ite hs; movhs r2, #74; movlo r2, #56
    mov     r0, r9; movs r1, #14; ldr r3, =.Ls_ota_ask; bl _cv_text_fg

    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #96; movlo r2, #70
    mov     r0, r9; movs r1, #14; ldr r3, =.Ls_ota_cancel_s; bl _cv_text_col

    ldr     r0, =.Ls_ota_accept_s; str r0, [sp, #0]
    subs    r2, r7, #36
    mov     r0, r9; movs r1, #14; movs r3, #16; bl _cv_hold_pill
    b       .Lsrf_ok

.Llg_ota_status: /* Large OTA Live Status & Progress ("Обновление ПО") */
    ldr     r0, [sp, #144]
    add     r1, sp, #148; add r2, sp, #152; add r3, sp, #12
    bl      _ui_ota_info
    /* On W < 220 (200x200), use compact "Перезапуск" if state==READY so 2x never clips */
    ldr     r1, [sp, #144]
    cmp     r1, #OTA_UI_READY; bne 1f
    cmp     r6, #220; it lo; ldrlo r0, =.Ls_ota_rdy_s
1:  mov     r8, r0                  /* stage_cstr */

    add     r0, sp, #96
    ldr     r1, [sp, #144]; ldr r2, [sp, #148]; ldr r3, [sp, #152]
    bl      _fmt_ota_right

    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]; str r0, [sp, #0]
    subs    r1, r6, #14
    cmp     r7, #170; ite hs; movhs r2, #44; movlo r2, #38
    mov     r0, r9; add r3, sp, #96; bl _cv_right_col

    subs    r0, r6, #64; strh r0, [r9, #CV_XMAX]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    cmp     r7, #170; ite hs; movhs r2, #44; movlo r2, #38
    mov     r0, r9; movs r1, #14; mov r3, r8; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    strh    r6, [r9, #CV_XMAX]

    movs    r0, #16; str r0, [sp, #0]
    ldr     r0, [sp, #148]; str r0, [sp, #4]
    ldr     r0, [sp, #152]; str r0, [sp, #8]
    subs    r3, r6, #28
    cmp     r7, #170; ite hs; movhs r2, #72; movlo r2, #60
    mov     r0, r9; movs r1, #14; bl _cv_progress

    add     r0, sp, #48
    ldr     r1, [sp, #148]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sl_sp; bl _fmt_cstr
    ldr     r1, [sp, #152]; lsrs r1, r1, #10; bl _fmt_u32_p
    ldr     r1, =.Ls_sp_kib; bl _fmt_cstr
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]; ldr r0, [sp, #12]; str r0, [sp, #4]
    cmp     r7, #170; ite hs; movhs r3, #102; movlo r3, #84
    mov     r0, r9; movs r1, #14; bl _cv_kv_row

    cmp     r7, #170; blo .Lsrf_ok
    ldr     r1, =g_ui_ota_src
    cmp     r1, #0; beq .Lsrf_ok
    ldrb    r0, [r1]; cmp r0, #0; beq .Lsrf_ok
    subs    r2, r6, #14
    ldr     r0, =.Ls_lbl_src; str r0, [sp, #0]; str r1, [sp, #4]
    mov     r0, r9; movs r1, #14; movs r3, #126; bl _cv_kv_row
    b       .Lsrf_ok

.Llg_ble_pin:
    mov     r0, r9; movs r1, #16; movs r2, #42; movs r3, #1; bl _cv_icon_ble
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #38; movs r2, #45; ldr r3, =.Ls_ble_enter; bl _cv_text_col
    add     r0, sp, #48; bl _fmt_ble_pin6
    movs    r0, #3; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #24; movs r2, #68; add r3, sp, #48; bl _cv_text_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Lsrf_ok

.Llg_dots:
    subs    r1, r7, #8
    mov     r0, r9; mov r2, r8; mov r3, r11
    cmp     r2, r3; it hs; subhs r2, r3, #1
    bl      _cv_dots

.Lsrf_ok:
    movs    r0, #1
    add     sp, sp, #156
    pop     {r4-r11, pc}

.Lsrf_dark_null:
    movs    r0, #0
    add     sp, sp, #156
    pop     {r4-r11, pc}
    .size mc_ui_render_surface, . - mc_ui_render_surface
    .ltorg

/* ============================================================================
 * Read-Only Data: Calendar Table, Mixed-Case Russian UTF-8 Labels & Fonts
 * ============================================================================ */
    .section .rodata
    .align 2

.Lmonth_starts:
    .hword  0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365

    .align 2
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

/* 5x7 ASCII Font (0x20..0x7E, 95 chars x 5 bytes, column-major, bit0=top row) */
.Lfont_ascii_5x7:
    .byte 0x00,0x00,0x00,0x00,0x00  /* 0x20 ' ' */
    .byte 0x00,0x00,0x5F,0x00,0x00  /* 0x21 '!' */
    .byte 0x00,0x07,0x00,0x07,0x00  /* 0x22 '"' */
    .byte 0x14,0x7F,0x14,0x7F,0x14  /* 0x23 '#' */
    .byte 0x24,0x2A,0x7F,0x2A,0x12  /* 0x24 '$' */
    .byte 0x23,0x13,0x08,0x64,0x62  /* 0x25 '%' */
    .byte 0x36,0x49,0x55,0x22,0x50  /* 0x26 '&' */
    .byte 0x00,0x05,0x03,0x00,0x00  /* 0x27 ''' */
    .byte 0x00,0x1C,0x22,0x41,0x00  /* 0x28 '(' */
    .byte 0x00,0x41,0x22,0x1C,0x00  /* 0x29 ')' */
    .byte 0x14,0x08,0x3E,0x08,0x14  /* 0x2A '*' */
    .byte 0x08,0x08,0x3E,0x08,0x08  /* 0x2B '+' */
    .byte 0x00,0x50,0x30,0x00,0x00  /* 0x2C ',' */
    .byte 0x08,0x08,0x08,0x08,0x08  /* 0x2D '-' */
    .byte 0x00,0x60,0x60,0x00,0x00  /* 0x2E '.' */
    .byte 0x20,0x10,0x08,0x04,0x02  /* 0x2F '/' */
    .byte 0x3E,0x41,0x41,0x41,0x3E  /* 0x30 '0' */
    .byte 0x00,0x42,0x7F,0x40,0x00  /* 0x31 '1' */
    .byte 0x42,0x61,0x51,0x49,0x46  /* 0x32 '2' */
    .byte 0x21,0x41,0x45,0x4B,0x31  /* 0x33 '3' */
    .byte 0x18,0x14,0x12,0x7F,0x10  /* 0x34 '4' */
    .byte 0x27,0x45,0x45,0x45,0x39  /* 0x35 '5' */
    .byte 0x3C,0x4A,0x49,0x49,0x30  /* 0x36 '6' */
    .byte 0x01,0x71,0x09,0x05,0x03  /* 0x37 '7' */
    .byte 0x36,0x49,0x49,0x49,0x36  /* 0x38 '8' */
    .byte 0x06,0x49,0x49,0x29,0x1E  /* 0x39 '9' */
    .byte 0x00,0x36,0x36,0x00,0x00  /* 0x3A ':' */
    .byte 0x00,0x56,0x36,0x00,0x00  /* 0x3B ';' */
    .byte 0x08,0x14,0x22,0x41,0x00  /* 0x3C '<' */
    .byte 0x14,0x14,0x14,0x14,0x14  /* 0x3D '=' */
    .byte 0x00,0x41,0x22,0x14,0x08  /* 0x3E '>' */
    .byte 0x02,0x01,0x51,0x09,0x06  /* 0x3F '?' */
    .byte 0x32,0x49,0x79,0x41,0x3E  /* 0x40 '@' */
    .byte 0x7E,0x11,0x11,0x11,0x7E  /* 0x41 'A' */
    .byte 0x7F,0x49,0x49,0x49,0x36  /* 0x42 'B' */
    .byte 0x3E,0x41,0x41,0x41,0x22  /* 0x43 'C' */
    .byte 0x7F,0x41,0x41,0x22,0x1C  /* 0x44 'D' */
    .byte 0x7F,0x49,0x49,0x49,0x41  /* 0x45 'E' */
    .byte 0x7F,0x09,0x09,0x09,0x01  /* 0x46 'F' */
    .byte 0x3E,0x41,0x49,0x49,0x7A  /* 0x47 'G' */
    .byte 0x7F,0x08,0x08,0x08,0x7F  /* 0x48 'H' */
    .byte 0x00,0x41,0x7F,0x41,0x00  /* 0x49 'I' */
    .byte 0x20,0x40,0x41,0x3F,0x01  /* 0x4A 'J' */
    .byte 0x7F,0x08,0x14,0x22,0x41  /* 0x4B 'K' */
    .byte 0x7F,0x40,0x40,0x40,0x40  /* 0x4C 'L' */
    .byte 0x7F,0x02,0x0C,0x02,0x7F  /* 0x4D 'M' */
    .byte 0x7F,0x04,0x08,0x10,0x7F  /* 0x4E 'N' */
    .byte 0x3E,0x41,0x41,0x41,0x3E  /* 0x4F 'O' */
    .byte 0x7F,0x09,0x09,0x09,0x06  /* 0x50 'P' */
    .byte 0x3E,0x41,0x51,0x21,0x5E  /* 0x51 'Q' */
    .byte 0x7F,0x09,0x19,0x29,0x46  /* 0x52 'R' */
    .byte 0x46,0x49,0x49,0x49,0x31  /* 0x53 'S' */
    .byte 0x01,0x01,0x7F,0x01,0x01  /* 0x54 'T' */
    .byte 0x3F,0x40,0x40,0x40,0x3F  /* 0x55 'U' */
    .byte 0x1F,0x20,0x40,0x20,0x1F  /* 0x56 'V' */
    .byte 0x3F,0x40,0x38,0x40,0x3F  /* 0x57 'W' */
    .byte 0x63,0x14,0x08,0x14,0x63  /* 0x58 'X' */
    .byte 0x07,0x08,0x70,0x08,0x07  /* 0x59 'Y' */
    .byte 0x61,0x51,0x49,0x45,0x43  /* 0x5A 'Z' */
    .byte 0x00,0x7F,0x41,0x41,0x00  /* 0x5B '[' */
    .byte 0x02,0x04,0x08,0x10,0x20  /* 0x5C '\' */
    .byte 0x00,0x41,0x41,0x7F,0x00  /* 0x5D ']' */
    .byte 0x04,0x02,0x01,0x02,0x04  /* 0x5E '^' */
    .byte 0x40,0x40,0x40,0x40,0x40  /* 0x5F '_' */
    .byte 0x00,0x01,0x02,0x04,0x00  /* 0x60 '`' */
    .byte 0x20,0x54,0x54,0x54,0x78  /* 0x61 'a' */
    .byte 0x7F,0x48,0x44,0x44,0x38  /* 0x62 'b' */
    .byte 0x38,0x44,0x44,0x44,0x20  /* 0x63 'c' */
    .byte 0x38,0x44,0x44,0x48,0x7F  /* 0x64 'd' */
    .byte 0x38,0x54,0x54,0x54,0x18  /* 0x65 'e' */
    .byte 0x08,0x7E,0x09,0x01,0x02  /* 0x66 'f' */
    .byte 0x0C,0x52,0x52,0x52,0x3E  /* 0x67 'g' */
    .byte 0x7F,0x08,0x04,0x04,0x78  /* 0x68 'h' */
    .byte 0x00,0x44,0x7D,0x40,0x00  /* 0x69 'i' */
    .byte 0x20,0x40,0x44,0x3D,0x00  /* 0x6A 'j' */
    .byte 0x7F,0x10,0x28,0x44,0x00  /* 0x6B 'k' */
    .byte 0x00,0x41,0x7F,0x40,0x00  /* 0x6C 'l' */
    .byte 0x7C,0x04,0x18,0x04,0x78  /* 0x6D 'm' */
    .byte 0x7C,0x08,0x04,0x04,0x78  /* 0x6E 'n' */
    .byte 0x38,0x44,0x44,0x44,0x38  /* 0x6F 'o' */
    .byte 0x7C,0x14,0x14,0x14,0x08  /* 0x70 'p' */
    .byte 0x08,0x14,0x14,0x18,0x7C  /* 0x71 'q' */
    .byte 0x7C,0x08,0x04,0x04,0x08  /* 0x72 'r' */
    .byte 0x48,0x54,0x54,0x54,0x20  /* 0x73 's' */
    .byte 0x04,0x3F,0x44,0x40,0x20  /* 0x74 't' */
    .byte 0x3C,0x40,0x40,0x20,0x7C  /* 0x75 'u' */
    .byte 0x1C,0x20,0x40,0x20,0x1C  /* 0x76 'v' */
    .byte 0x3C,0x40,0x30,0x40,0x3C  /* 0x77 'w' */
    .byte 0x44,0x28,0x10,0x28,0x44  /* 0x78 'x' */
    .byte 0x0C,0x50,0x50,0x50,0x3C  /* 0x79 'y' */
    .byte 0x44,0x64,0x54,0x4C,0x44  /* 0x7A 'z' */
    .byte 0x00,0x08,0x36,0x41,0x00  /* 0x7B '{' */
    .byte 0x00,0x00,0x7F,0x00,0x00  /* 0x7C '|' */
    .byte 0x00,0x41,0x36,0x08,0x00  /* 0x7D '}' */
    .byte 0x08,0x04,0x08,0x10,0x08  /* 0x7E '~' */

/* 5x7 Russian Cyrillic Uppercase Font (А..Я = 0..31, Ё = 32; 33 x 5 bytes) */
.Lfont_cyr_5x7:
    .byte 0x7E,0x11,0x11,0x11,0x7E  /* 00 А */
    .byte 0x7F,0x49,0x49,0x49,0x31  /* 01 Б */
    .byte 0x7F,0x49,0x49,0x49,0x36  /* 02 В */
    .byte 0x7F,0x01,0x01,0x01,0x03  /* 03 Г */
    .byte 0x60,0x3E,0x21,0x3F,0x60  /* 04 Д */
    .byte 0x7F,0x49,0x49,0x49,0x41  /* 05 Е */
    .byte 0x77,0x08,0x7F,0x08,0x77  /* 06 Ж */
    .byte 0x22,0x41,0x49,0x49,0x36  /* 07 З */
    .byte 0x7F,0x20,0x10,0x08,0x7F  /* 08 И */
    .byte 0x7E,0x20,0x11,0x08,0x7E  /* 09 Й */
    .byte 0x7F,0x08,0x14,0x22,0x41  /* 10 К */
    .byte 0x60,0x1E,0x01,0x01,0x7F  /* 11 Л */
    .byte 0x7F,0x02,0x0C,0x02,0x7F  /* 12 М */
    .byte 0x7F,0x08,0x08,0x08,0x7F  /* 13 Н */
    .byte 0x3E,0x41,0x41,0x41,0x3E  /* 14 О */
    .byte 0x7F,0x01,0x01,0x01,0x7F  /* 15 П */
    .byte 0x7F,0x09,0x09,0x09,0x06  /* 16 Р */
    .byte 0x3E,0x41,0x41,0x41,0x22  /* 17 С */
    .byte 0x01,0x01,0x7F,0x01,0x01  /* 18 Т */
    .byte 0x47,0x48,0x48,0x48,0x3F  /* 19 У */
    .byte 0x1C,0x22,0x7F,0x22,0x1C  /* 20 Ф */
    .byte 0x63,0x14,0x08,0x14,0x63  /* 21 Х */
    .byte 0x3F,0x20,0x20,0x3F,0x60  /* 22 Ц */
    .byte 0x07,0x08,0x08,0x08,0x7F  /* 23 Ч */
    .byte 0x7F,0x40,0x7E,0x40,0x7F  /* 24 Ш */
    .byte 0x3F,0x20,0x3F,0x20,0x7F  /* 25 Щ */
    .byte 0x01,0x7F,0x48,0x48,0x30  /* 26 Ъ */
    .byte 0x7F,0x48,0x30,0x00,0x7F  /* 27 Ы */
    .byte 0x7F,0x48,0x48,0x48,0x30  /* 28 Ь */
    .byte 0x22,0x41,0x49,0x49,0x3E  /* 29 Э */
    .byte 0x7F,0x08,0x3E,0x41,0x3E  /* 30 Ю */
    .byte 0x46,0x29,0x19,0x09,0x7F  /* 31 Я */
    .byte 0x7C,0x55,0x54,0x55,0x44  /* 32 Ё */

/* 5x7 Russian Cyrillic Lowercase Font (а..я = 0..31, ё = 32; 33 x 5 bytes) */
.Lfont_cyr_lo_5x7:
    .byte 0x20,0x54,0x54,0x54,0x78  /* 00 а */
    .byte 0x3E,0x45,0x45,0x45,0x38  /* 01 б */
    .byte 0x7C,0x54,0x54,0x54,0x28  /* 02 в */
    .byte 0x7C,0x04,0x04,0x04,0x04  /* 03 г */
    .byte 0x60,0x38,0x24,0x24,0x7C  /* 04 д */
    .byte 0x38,0x54,0x54,0x54,0x18  /* 05 е */
    .byte 0x44,0x38,0x7C,0x38,0x44  /* 06 ж */
    .byte 0x44,0x54,0x54,0x54,0x28  /* 07 з */
    .byte 0x7C,0x20,0x10,0x08,0x7C  /* 08 и */
    .byte 0x7C,0x20,0x11,0x08,0x7C  /* 09 й */
    .byte 0x7C,0x10,0x28,0x44,0x00  /* 10 к */
    .byte 0x40,0x38,0x04,0x04,0x7C  /* 11 л */
    .byte 0x7C,0x08,0x10,0x08,0x7C  /* 12 м */
    .byte 0x7C,0x10,0x10,0x10,0x7C  /* 13 н */
    .byte 0x38,0x44,0x44,0x44,0x38  /* 14 о */
    .byte 0x7C,0x04,0x04,0x04,0x7C  /* 15 п */
    .byte 0x7C,0x14,0x14,0x14,0x08  /* 16 р */
    .byte 0x38,0x44,0x44,0x44,0x44  /* 17 с */
    .byte 0x04,0x04,0x7C,0x04,0x04  /* 18 т */
    .byte 0x0C,0x50,0x50,0x50,0x3C  /* 19 у */
    .byte 0x18,0x24,0x7E,0x24,0x18  /* 20 ф */
    .byte 0x44,0x28,0x10,0x28,0x44  /* 21 х */
    .byte 0x3C,0x20,0x20,0x3C,0x40  /* 22 ц */
    .byte 0x0C,0x10,0x10,0x10,0x7C  /* 23 ч */
    .byte 0x7C,0x40,0x7C,0x40,0x7C  /* 24 ш */
    .byte 0x3C,0x20,0x3C,0x20,0x5C  /* 25 щ */
    .byte 0x04,0x7C,0x50,0x50,0x20  /* 26 ъ */
    .byte 0x7C,0x50,0x70,0x00,0x7C  /* 27 ы */
    .byte 0x7C,0x50,0x50,0x50,0x20  /* 28 ь */
    .byte 0x00,0x44,0x54,0x54,0x38  /* 29 э */
    .byte 0x7C,0x28,0x54,0x44,0x38  /* 30 ю */
    .byte 0x48,0x34,0x14,0x14,0x7C  /* 31 я */
    .byte 0x38,0x55,0x54,0x55,0x18  /* 32 ё */

/* Helper: format unsigned u32 (r0) to NUL-term decimal in buf (r1) -> r0=len */
    .text
    .type _ui_u32_str, %function
    .thumb_func
_ui_u32_str:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10
    cmp     r0, #0
    bne     1f
    movs    r2, #'0'
    strb    r2, [r1, #0]
    movs    r2, #0
    strb    r2, [r1, #1]
    movs    r0, #1
    b       3f
1:  udiv    r2, r0, r6
    mls     r3, r2, r6, r0
    adds    r3, r3, #'0'
    strb    r3, [r4, r5]
    adds    r5, r5, #1
    mov     r0, r2
    cmp     r0, #0
    bne     1b
    movs    r2, #0
2:  subs    r5, r5, #1
    ldrb    r3, [r4, r5]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r5, #0
    bne     2b
    movs    r3, #0
    strb    r3, [r1, r2]
    mov     r0, r2
3:  add     sp, sp, #16
    pop     {r4-r6, pc}

    .section .bss.ui_seen, "aw", %nobits
    .align 2
    .weak g_ui_msg_seen
g_ui_msg_seen:
    .word 0
