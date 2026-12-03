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
 * 4. Role-Split Russian UI: Button Intent Machine + 128x64 OLED Renderer
 *    (firmware/ui/src/{input.rs, nav.rs, layout/mono_128x64.rs})
 * ============================================================================ */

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
    /* Rising edge: press started */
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
    /* down == false */
    cmp     r3, #0
    beq     .Lbtn_idle
    /* Falling edge: released */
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
    /* down == false && !is_down: check single-click expiry (> 280ms) */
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


/* u32 mc_ui_handle_intent(UiState *ui, u32 intent, u32 role, u32 now_ms) -> u32 action
 * Advances/retreats pages according to role (Companion=6 pages, Repeater=5 pages),
 * wakes dark screen on AUTO mode, returns non-zero action code on ACT (page_idx+1). */
    .global mc_ui_handle_intent
    .type mc_ui_handle_intent, %function
    .thumb_func
mc_ui_handle_intent:
    push    {r4-r5, lr}
    cmp     r0, #0; beq .Lhi_none
    cmp     r1, #UI_INTENT_NONE; beq .Lhi_none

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
    pop     {r4-r5, pc}
.Lhi_none:
    movs    r0, #0
    pop     {r4-r5, pc}
    .size mc_ui_handle_intent, . - mc_ui_handle_intent


/* --- 128x64 1-bit SSD1306 Framebuffer Drawing Helpers ---
 * Layout: 8 pages x 128 bytes. Pixel (x, y) is bit (y & 7) of fb[(y >> 3)*128 + x]. */

/* Local helper: set pixel (r0=fb, r1=x, r2=y) */
    .type _ui_pset, %function
    .thumb_func
_ui_pset:
    cmp     r1, #128; bhs 1f
    cmp     r2, #64;  bhs 1f
    lsrs    r3, r2, #3
    add     r3, r1, r3, lsl #7
    and     r2, r2, #7
    movs    r12, #1
    lsl     r12, r12, r2
    ldrb    r2, [r0, r3]
    orr     r2, r2, r12
    strb    r2, [r0, r3]
1:
    bx      lr

/* Local helper: draw horizontal line (r0=fb, r1=x0, r2=x1_excl, r3=y) */
    .type _ui_hline, %function
    .thumb_func
_ui_hline:
    push    {r4-r6, lr}
    mov     r4, r0; mov r5, r1; mov r6, r2
1:
    cmp     r5, r6; bhs 2f
    mov     r0, r4; mov r1, r5; mov r2, r3
    push    {r3}
    bl      _ui_pset
    pop     {r3}
    adds    r5, r5, #1
    b       1b
2:
    pop     {r4-r6, pc}

/* Local helper: draw one 5x7 glyph at (x, y) from 5-byte column bitmap ptr.
 * Args: r0=fb, r1=x, r2=y, r3=glyph5_ptr */
    .type _ui_draw_glyph5, %function
    .thumb_func
_ui_draw_glyph5:
    push    {r4-r9, lr}
    mov     r4, r0                  /* fb */
    mov     r5, r1                  /* x */
    mov     r6, r2                  /* y */
    mov     r7, r3                  /* glyph ptr */
    movs    r8, #0                  /* col 0..4 */
1:
    ldrb    r9, [r7, r8]            /* column bitmap (bits 0..6 = rows 0..6) */
    movs    r3, #0                  /* row 0..6 */
2:
    lsrs    r0, r9, r3
    tst     r0, #1
    beq     3f
    mov     r0, r4
    add     r1, r5, r8
    add     r2, r6, r3
    push    {r3}
    bl      _ui_pset
    pop     {r3}
3:
    adds    r3, r3, #1
    cmp     r3, #7; blo 2b
    adds    r8, r8, #1
    cmp     r8, #5; blo 1b
    pop     {r4-r9, pc}

/* Local helper: draw NUL-terminated UTF-8 string (ASCII + Cyrillic!) at (x, y)
 * Args: r0=fb, r1=x, r2=y, r3=utf8_str -> r0=final_x */
    .type _ui_draw_utf8, %function
    .thumb_func
_ui_draw_utf8:
    push    {r4-r9, lr}
    mov     r4, r0                  /* fb */
    mov     r5, r1                  /* x */
    mov     r6, r2                  /* y */
    mov     r7, r3                  /* str ptr */
.Ldu_loop:
    cmp     r5, #124; bhs .Ldu_done
    ldrb    r0, [r7], #1
    cmp     r0, #0; beq .Ldu_done

    /* Check UTF-8 2-byte Cyrillic (0xD0 / 0xD1), 3-byte (0xE0..0xEF), 4-byte emoji (0xF0..0xF7) */
    cmp     r0, #0xD0; beq .Ldu_d0
    cmp     r0, #0xD1; beq .Ldu_d1
    cmp     r0, #0xF0
    blo     .Ldu_chk_e0
    cmp     r0, #0xF7
    bhi     .Ldu_unk
    /* 4-byte UTF-8 emoji (e.g. 🔥): skip up to 3 continuation bytes (0x80..0xBF) and draw flame */
    movs    r2, #3
.Ldu_skip4:
    ldrb    r1, [r7]
    and     r1, r1, #0xC0
    cmp     r1, #0x80
    bne     1f
    adds    r7, r7, #1
    subs    r2, r2, #1
    bne     .Ldu_skip4
1:
    ldr     r3, =.Lglyph_flame_5x7
    b       .Ldu_blit

.Ldu_chk_e0:
    cmp     r0, #0xE0
    blo     .Ldu_chk_ascii
    cmp     r0, #0xEF
    bhi     .Ldu_unk
    /* 3-byte UTF-8 symbol: skip up to 2 continuation bytes */
    movs    r2, #2
.Ldu_skip3:
    ldrb    r1, [r7]
    and     r1, r1, #0xC0
    cmp     r1, #0x80
    bne     .Ldu_unk
    adds    r7, r7, #1
    subs    r2, r2, #1
    bne     .Ldu_skip3
    b       .Ldu_unk

.Ldu_chk_ascii:
    /* Printable ASCII 0x20..0x7E */
    cmp     r0, #0x20; blo .Ldu_unk
    cmp     r0, #0x7E; bhi .Ldu_unk
    subs    r0, r0, #0x20
    ldr     r3, =.Lfont_ascii_5x7
    add     r3, r3, r0, lsl #2
    add     r3, r3, r0              /* * 5 */
    b       .Ldu_blit

.Ldu_d0:
    ldrb    r1, [r7], #1
    cmp     r1, #0; beq .Ldu_done
    cmp     r1, #0x81; beq .Ldu_yo  /* Ё */
    cmp     r1, #0x90; blo .Ldu_unk
    cmp     r1, #0xAF; bhi 1f
    subs    r0, r1, #0x90           /* А..Я -> 0..31 */
    b       .Ldu_cyr
1:
    cmp     r1, #0xB0; blo .Ldu_unk
    cmp     r1, #0xBF; bhi .Ldu_unk
    subs    r0, r1, #0xB0           /* а..п -> 0..15 */
    b       .Ldu_cyr

.Ldu_d1:
    ldrb    r1, [r7], #1
    cmp     r1, #0; beq .Ldu_done
    cmp     r1, #0x91; beq .Ldu_yo  /* ё */
    cmp     r1, #0x80; blo .Ldu_unk
    cmp     r1, #0x8F; bhi .Ldu_unk
    subs    r0, r1, #0x80
    adds    r0, r0, #16             /* р..я -> 16..31 */
    b       .Ldu_cyr

.Ldu_yo:
    movs    r0, #32                 /* Ё index */
.Ldu_cyr:
    ldr     r3, =.Lfont_cyr_5x7
    add     r3, r3, r0, lsl #2
    add     r3, r3, r0              /* * 5 */
    b       .Ldu_blit

.Ldu_unk:
    /* '?' glyph at ASCII index ('?' - 0x20 = 31) */
    ldr     r3, =.Lfont_ascii_5x7
    adds    r3, r3, #(31 * 5)

.Ldu_blit:
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    bl      _ui_draw_glyph5
    adds    r5, r5, #6              /* 5px glyph + 1px spacing */
    b       .Ldu_loop

.Ldu_done:
    mov     r0, r5
    pop     {r4-r9, pc}

/* Local helper: format unsigned u32 (r0) to NUL-term decimal in buf (r1) -> r0=len */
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
1:
    udiv    r2, r0, r6
    mls     r3, r2, r6, r0
    adds    r3, r3, #'0'
    strb    r3, [r4, r5]
    adds    r5, r5, #1
    mov     r0, r2
    cmp     r0, #0
    bne     1b
    movs    r2, #0
2:
    subs    r5, r5, #1
    ldrb    r3, [r4, r5]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r5, #0
    bne     2b
    movs    r3, #0
    strb    r3, [r1, r2]
    mov     r0, r2
3:
    add     sp, sp, #16
    pop     {r4-r6, pc}


/* u32 mc_ui_render(UiState *ui, const NodeState *node, u32 now_ms, u8 *fb1024) -> u32 lit
 * Screen modes: AUTO(0), MANUAL(1), OFF(2).
 * Clears fb1024; if dark returns 0. If lit, renders top status bar (Russian page title +
 * battery voltage), active page indicator rule, and role-split Companion/Repeater page body! */
    .global mc_ui_render
    .type mc_ui_render, %function
    .thumb_func
mc_ui_render:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #44             /* num/text scratch buffer (44B; 36+44=80 8B aligned) */
    cmp     r0, #0; beq .Luir_dark_ret
    cmp     r1, #0; beq .Luir_dark_ret
    cmp     r3, #0; beq .Luir_dark_ret
    mov     r4, r0                  /* ui */
    mov     r5, r1                  /* node */
    mov     r6, r2                  /* now_ms */
    mov     r7, r3                  /* fb1024 */

    /* Clear 1024-byte framebuffer */
    mov     r0, r7
    movs    r1, #0
    mov     r2, #256
1:
    str     r1, [r0], #4
    subs    r2, r2, #1
    bne     1b

    /* Evaluate screen mode */
    ldrb    r0, [r4, #UI_OFF_MODE]
    cmp     r0, #UI_MODE_OFF; beq .Luir_dark_ret
    cmp     r0, #UI_MODE_MANUAL
    bne     2f
    ldrb    r1, [r4, #UI_OFF_MANUAL_OFF]
    cmp     r1, #0; bne .Luir_dark_ret
    b       .Luir_lit
2:
    /* AUTO mode: lit iff now_ms < lit_until */
    ldr     r1, [r4, #UI_OFF_LIT_UNTIL]
    cmp     r6, r1; bhs .Luir_dark_ret

.Luir_lit:
    /* Idle return to home page after 60s */
    ldrb    r8, [r4, #UI_OFF_PAGE_IDX]
    cmp     r8, #0; beq 3f
    ldr     r0, [r4, #UI_OFF_LAST_PRESS]
    subs    r0, r6, r0
    movw    r1, #UI_HOME_AFTER_MS
    cmp     r0, r1
    blo     3f
    movs    r8, #0
    strb    r8, [r4, #UI_OFF_PAGE_IDX]
3:
    /* Role split: Companion (MC_ADV_TYPE_CHAT==1) vs Repeater/Room */
    ldrb    r9, [r5, #NODE_OFF_ROLE]
    cmp     r9, #MC_ADV_TYPE_CHAT
    beq     .Luir_is_comp
    movs    r10, #UI_RPTR_PAGES
    cmp     r8, r10; it hs; movhs r8, #0
    ldr     r11, =.Lui_rptr_titles
    b       .Luir_bar
.Luir_is_comp:
    movs    r10, #UI_COMP_PAGES
    cmp     r8, r10; it hs; movhs r8, #0
    ldr     r11, =.Lui_comp_titles

.Luir_bar:
    /* Top-left: Russian page title */
    ldr     r3, [r11, r8, lsl #2]
    mov     r0, r7; movs r1, #0; movs r2, #1
    bl      _ui_draw_utf8

    /* Top-right: battery voltage "X.XXV" at x=96, y=1 */
    ldrh    r0, [r5, #NODE_OFF_BATT_MV]
    movw    r1, #1000
    udiv    r2, r0, r1              /* whole volts */
    mls     r3, r2, r1, r0          /* rem mV */
    movs    r1, #10
    udiv    r3, r3, r1              /* 0..99 */
    adds    r2, r2, #'0'
    strb    r2, [sp, #0]
    movs    r2, #'.'; strb r2, [sp, #1]
    udiv    r2, r3, r1
    mls     r1, r2, r1, r3
    adds    r2, r2, #'0'; strb r2, [sp, #2]
    adds    r1, r1, #'0'; strb r1, [sp, #3]
    movs    r2, #'V'; strb r2, [sp, #4]
    movs    r2, #0;   strb r2, [sp, #5]
    mov     r0, r7; movs r1, #96; movs r2, #1; mov r3, sp
    bl      _ui_draw_utf8

    /* Divider rule at y=10 + active page segment at y=11 */
    mov     r0, r7; movs r1, #0; movs r2, #128; movs r3, #10
    bl      _ui_hline
    lsls    r1, r8, #7
    udiv    r1, r1, r10             /* seg_x0 = page * 128 / n_pages */
    adds    r2, r8, #1
    lsls    r2, r2, #7
    udiv    r2, r2, r10             /* seg_x1 */
    mov     r0, r7; movs r3, #11
    bl      _ui_hline

    /* Dispatch role-specific body */
    cmp     r9, #MC_ADV_TYPE_CHAT
    beq     .Luir_comp_body

    /* ==================== REPEATER PAGES (0..4) ==================== */
    cmp     r8, #0; beq .Lrp_p0
    cmp     r8, #1; beq .Lrp_p1
    cmp     r8, #2; beq .Lrp_p2
    cmp     r8, #3; beq .Lrp_p3
    b       .Lrp_p4

.Lrp_p0: /* Repeater Home: node name + RX/FWD summary */
    mov     r0, r7; movs r1, #0; movs r2, #18
    adds    r3, r5, #NODE_OFF_NAME
    bl      _ui_draw_utf8
    mov     r0, r7; movs r1, #0; movs r2, #32
    ldr     r3, =.Ls_ui_fwd
    bl      _ui_draw_utf8
    ldr     r0, [r5, #NODE_OFF_FWD_COUNT]; mov r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #48; movs r2, #32; mov r3, sp
    bl      _ui_draw_utf8
    mov     r0, r7; movs r1, #0; movs r2, #48
    ldr     r3, =.Ls_ui_rptr_hint
    bl      _ui_draw_utf8
    b       .Luir_done

.Lrp_p1: /* Neighbours */
    mov     r0, r7; movs r1, #0; movs r2, #22
    ldr     r3, =.Ls_ui_neigh
    bl      _ui_draw_utf8
    ldr     r0, [r5, #NODE_OFF_NEIGHBOR_COUNT]; mov r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #60; movs r2, #22; mov r3, sp
    bl      _ui_draw_utf8
    b       .Luir_done

.Lrp_p2: /* Traffic: RX, TX, FWD, DUP */
    mov     r0, r7; movs r1, #0; movs r2, #18; ldr r3, =.Ls_ui_rx; bl _ui_draw_utf8
    ldr     r0, [r5, #NODE_OFF_RX_COUNT]; mov r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #36; movs r2, #18; mov r3, sp; bl _ui_draw_utf8

    mov     r0, r7; movs r1, #0; movs r2, #30; ldr r3, =.Ls_ui_tx; bl _ui_draw_utf8
    ldr     r0, [r5, #NODE_OFF_TX_COUNT]; mov r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #36; movs r2, #30; mov r3, sp; bl _ui_draw_utf8

    mov     r0, r7; movs r1, #0; movs r2, #42; ldr r3, =.Ls_ui_fwd; bl _ui_draw_utf8
    ldr     r0, [r5, #NODE_OFF_FWD_COUNT]; mov r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #36; movs r2, #42; mov r3, sp; bl _ui_draw_utf8
    b       .Luir_done

.Lrp_p3: /* Radio Preset */
    b       .Luir_draw_radio

.Lrp_p4: /* Power / Shutdown */
    mov     r0, r7; movs r1, #0; movs r2, #22; ldr r3, =.Ls_ui_batt; bl _ui_draw_utf8
    ldrh    r0, [r5, #NODE_OFF_BATT_MV]; mov r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #48; movs r2, #22; mov r3, sp; bl _ui_draw_utf8
    mov     r0, r7; movs r1, #0; movs r2, #48; ldr r3, =.Ls_ui_off_hint; bl _ui_draw_utf8
    b       .Luir_done

    /* ==================== COMPANION PAGES (0..5) ==================== */
.Luir_comp_body:
    cmp     r8, #0; beq .Lcp_p0
    cmp     r8, #1; beq .Lcp_p1
    cmp     r8, #2; beq .Lrp_p1     /* Nearby = neighbor count */
    cmp     r8, #3; beq .Luir_draw_radio
    cmp     r8, #4; beq .Lcp_p4
    b       .Lcp_p5

.Lcp_p0: /* Companion Home: name + unread count */
    mov     r0, r7; movs r1, #0; movs r2, #18
    adds    r3, r5, #NODE_OFF_NAME
    bl      _ui_draw_utf8
    mov     r0, r7; movs r1, #0; movs r2, #34
    ldr     r3, =.Ls_ui_msgs
    bl      _ui_draw_utf8
    ldrb    r0, [r4, #UI_OFF_UNREAD]; mov r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #60; movs r2, #34; mov r3, sp
    bl      _ui_draw_utf8
    b       .Luir_done

.Lcp_p1: /* Messages: show last received message if present, else unread / ПУСТО */
    ldr     r3, =g_last_msg_text
    cmp     r3, #0
    beq     .Lcp_p1_cnt
    ldrb    r0, [r3, #0]
    cbz     r0, .Lcp_p1_cnt
    /* Row y=16: channel / sender name */
    ldr     r3, =g_last_msg_from
    cmp     r3, #0
    beq     1f
    mov     r0, r7; movs r1, #0; movs r2, #16
    bl      _ui_draw_utf8
1:
    /* Row y=28 & y=40: message text lines */
    ldr     r3, =g_last_msg_text
    mov     r0, r7; movs r1, #0; movs r2, #28
    bl      _ui_draw_utf8
    /* Check if longer than 20 bytes -> draw continuation at y=40 */
    ldr     r3, =g_last_msg_text
    movs    r1, #0
2:  cmp     r1, #20; bhs 3f
    ldrb    r0, [r3, r1]; cmp r0, #0; beq .Luir_done
    adds    r1, r1, #1; b 2b
3:
    /* Advance to UTF-8 lead boundary */
4:  ldrb    r0, [r3, r1]
    cmp     r0, #0
    beq     .Luir_done
    and     r0, r0, #0xC0
    cmp     r0, #0x80
    bne     5f
    adds    r1, r1, #1
    b       4b
5:
    adds    r3, r3, r1
    mov     r0, r7; movs r1, #0; movs r2, #40
    bl      _ui_draw_utf8
    b       .Luir_done

.Lcp_p1_cnt:
    ldrb    r0, [r4, #UI_OFF_UNREAD]
    cmp     r0, #0
    bne     1f
    mov     r0, r7; movs r1, #36; movs r2, #30; ldr r3, =.Ls_ui_empty; bl _ui_draw_utf8
    b       .Luir_done
1:
    mov     r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #0; movs r2, #24; ldr r3, =.Ls_ui_msgs; bl _ui_draw_utf8
    mov     r0, r7; movs r1, #60; movs r2, #24; mov r3, sp; bl _ui_draw_utf8
    b       .Luir_done

.Lcp_p4: /* GPS */
    mov     r0, r7; movs r1, #0; movs r2, #22; ldr r3, =.Ls_ui_lat; bl _ui_draw_utf8
    ldr     r0, [r5, #NODE_OFF_LAT]
    cmp     r0, #0; it lt; rsblt r0, r0, #0
    ldr     r1, =1000000
    udiv    r0, r0, r1
    mov     r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #36; movs r2, #22; mov r3, sp; bl _ui_draw_utf8
    b       .Luir_done

.Lcp_p5: /* Advert */
    mov     r0, r7; movs r1, #0; movs r2, #22
    adds    r3, r5, #NODE_OFF_NAME
    bl      _ui_draw_utf8
    mov     r0, r7; movs r1, #0; movs r2, #48; ldr r3, =.Ls_ui_adv_hint; bl _ui_draw_utf8
    b       .Luir_done

.Luir_draw_radio: /* Shared Radio info page */
    mov     r0, r7; movs r1, #0; movs r2, #18; ldr r3, =.Ls_ui_freq; bl _ui_draw_utf8
    ldr     r0, [r5, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r1, =1000
    udiv    r0, r0, r1              /* kHz */
    mov     r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #42; movs r2, #18; mov r3, sp; bl _ui_draw_utf8

    mov     r0, r7; movs r1, #0; movs r2, #32; ldr r3, =.Ls_ui_sf; bl _ui_draw_utf8
    ldrb    r0, [r5, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    mov     r1, sp; bl _ui_u32_str
    mov     r0, r7; movs r1, #24; movs r2, #32; mov r3, sp; bl _ui_draw_utf8

.Luir_done:
    movs    r0, #1
    add     sp, sp, #44
    pop     {r4-r11, pc}

.Luir_dark_ret:
    movs    r0, #0
    add     sp, sp, #44
    pop     {r4-r11, pc}
    .size mc_ui_render, . - mc_ui_render
    .ltorg


/* ============================================================================
 * Read-Only Data: Calendar Table, Russian UTF-8 UI Labels, 5x7 ASCII + Cyrillic
 * ============================================================================ */
    .section .rodata
    .align 2

.Lmonth_starts:
    .hword  0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365

    .align 2
.Lui_comp_titles:
    .word   .Lt_c_home, .Lt_c_msg, .Lt_c_near, .Lt_c_rad, .Lt_c_gps, .Lt_c_adv
.Lui_rptr_titles:
    .word   .Lt_r_home, .Lt_r_near, .Lt_r_traf, .Lt_c_rad, .Lt_r_pwr

/* Russian UTF-8 strings */
.Lt_c_home:     .asciz "\xD0\x94\xD0\x9E\xD0\x9C"                         /* ДОМ */
.Lt_c_msg:      .asciz "\xD0\xA1\xD0\x9E\xD0\x9E\xD0\x91\xD0\xA9"         /* СООБЩ */
.Lt_c_near:     .asciz "\xD0\xA0\xD0\xAF\xD0\x94\xD0\x9E\xD0\x9C"         /* РЯДОМ */
.Lt_c_rad:      .asciz "\xD0\xA0\xD0\x90\xD0\x94\xD0\x98\xD0\x9E"         /* РАДИО */
.Lt_c_gps:      .asciz "GPS"
.Lt_c_adv:      .asciz "\xD0\x90\xD0\x94\xD0\x92\xD0\x95\xD0\xA0\xD0\xA2" /* АДВЕРТ */

.Lt_r_home:     .asciz "\xD0\xA0\xD0\x95\xD0\x9F\xD0\x98\xD0\xA2"         /* РЕПИТ */
.Lt_r_near:     .asciz "\xD0\xA1\xD0\x9E\xD0\xA1\xD0\x95\xD0\x94\xD0\x98" /* СОСЕДИ */
.Lt_r_traf:     .asciz "\xD0\xA2\xD0\xA0\xD0\x90\xD0\xA4\xD0\x98\xD0\x9A" /* ТРАФИК */
.Lt_r_pwr:      .asciz "\xD0\x9F\xD0\x98\xD0\xA2\xD0\x90\xD0\x9D\xD0\x98\xD0\x95" /* ПИТАНИЕ */

.Ls_ui_fwd:     .asciz "FWD:"
.Ls_ui_rx:      .asciz "RX:"
.Ls_ui_tx:      .asciz "TX:"
.Ls_ui_neigh:   .asciz "\xD0\xA3\xD0\x97\xD0\x9B\xD0\x9E\xD0\x92:"        /* УЗЛОВ: */
.Ls_ui_msgs:    .asciz "\xD0\xA1\xD0\x9E\xD0\x9E\xD0\x91\xD0\xA9:"        /* СООБЩ: */
.Ls_ui_empty:   .asciz "\xD0\x9F\xD0\xA3\xD0\xA1\xD0\xA2\xD0\x9E"         /* ПУСТО */
.Ls_ui_batt:    .asciz "\xD0\x90\xD0\x9A\xD0\x91 mV:"                     /* АКБ mV: */
.Ls_ui_freq:    .asciz "kHz:"
.Ls_ui_sf:      .asciz "SF:"
.Ls_ui_lat:     .asciz "LAT:"
.Ls_ui_rptr_hint: .asciz "[\xD0\xA3\xD0\x94\xD0\x95\xD0\xA0\xD0\x96] \xD0\x92\xD0\xAB\xD0\x9A\xD0\x9B" /* [УДЕРЖ] ВЫКЛ */
.Ls_ui_off_hint:  .asciz "[\xD0\xA3\xD0\x94\xD0\x95\xD0\xA0\xD0\x96] \xD0\x92\xD0\xAB\xD0\x9A\xD0\x9B"
.Ls_ui_adv_hint:  .asciz "[\xD0\xA3\xD0\x94\xD0\x95\xD0\xA0\xD0\x96] \xD0\x9E\xD0\xA2\xD0\x9F\xD0\xA0" /* [УДЕРЖ] ОТПР */
.Lglyph_flame_5x7: .byte 0x30,0x78,0x7E,0x7D,0x30  /* 5x7 pixel flame icon */

    .weak g_last_msg_from
    .weak g_last_msg_text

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
    .byte 0x3E,0x51,0x49,0x45,0x3E  /* 0x30 '0' */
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
    .byte 0x7F,0x10,0x08,0x04,0x7F  /* 08 И */
    .byte 0x7E,0x10,0x09,0x04,0x7E  /* 09 Й */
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
