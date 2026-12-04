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

/* Role-split mixed-case Russian UTF-8 UI strings & 5x7 ASCII+Cyrillic fonts */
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
.Lt_r_net:      .asciz "Сеть"
.Lt_ota:        .asciz "OTA"

    .align 4
.Lui_comp_titles:
    .word .Lt_c_home, .Lt_c_msg_s, .Lt_c_near, .Lt_c_rad, .Lt_c_gps, .Lt_c_adv
.Lui_rptr_titles:
    .word .Lt_r_home, .Lt_r_near, .Lt_r_traf, .Lt_c_rad, .Lt_r_pwr, .Lt_r_net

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
.Ls_gps_coords: .asciz "54.98765, 73.36880"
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
 * 4. ROLE-SPLIT RUSSIAN UI (input.rs, nav.rs, 1-bit 128x64 FB + 5x7 Cyrillic)
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * u32 mc_ui_btn_event(UiState *ui, u32 btn_down, u32 now_ms)
 *   a2=ui, a3=btn_down (0/1), a4=now_ms
 *   Short click -> UI_EVT_NEXT(1) (next page),
 *   Double click (<=280ms) -> UI_EVT_BACK(2) (prev page),
 *   Hold (>=1000ms) -> UI_EVT_ACT(3) (page action).
 *   In auto mode, first press on a dark screen wakes it without navigating!
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ui_btn_event
    .type mc_ui_btn_event, @function
mc_ui_btn_event:
    entry   sp, 16

    /* Default page_count = 6 if 0 */
    l32i    a5, a2, UI_OFF_PAGE_CNT
    bnez    a5, .Lube_pc_ok
    movi    a5, 6
    s32i    a5, a2, UI_OFF_PAGE_CNT
.Lube_pc_ok:

    l8ui    a6, a2, UI_OFF_IS_DOWN
    movi    a7, UI_EVT_NONE

    beqz    a3, .Lube_up

    /* --- Button is DOWN --- */
    bnez    a6, .Lube_still_down

    /* Rising edge (just pressed) */
    movi    a8, 1
    s8i     a8, a2, UI_OFF_IS_DOWN
    s32i    a4, a2, UI_OFF_DOWN_AT

    /* Check if auto-timeout screen is dark -> mark waking & relight */
    l32i    a8, a2, UI_OFF_MODE
    bnez    a8, .Lube_none
    l32i    a9, a2, UI_OFF_LIT_UNTIL
    beqz    a9, .Lube_refresh       /* 0 on fresh boot -> already lit */
    bltu    a4, a9, .Lube_refresh   /* already lit */
.Lube_wake_lit:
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
    movi    a10, UI_LONG_PRESS_MS   /* 1000 ms */
    bltu    a9, a10, .Lube_none
    movi    a8, 1
    s8i     a8, a2, UI_OFF_LONG_SENT
    movi    a8, 0
    s8i     a8, a2, UI_OFF_CLICKS
    movi    a7, UI_EVT_ACT
    j       .Lube_dispatch

    /* --- Button is UP --- */
.Lube_up:
    beqz    a6, .Lube_idle_up

    /* Falling edge (just released) */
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
    movi    a10, UI_MULTI_CLICK_MS  /* 280 ms */
    bgeu    a10, a9, .Lube_none     /* wait until > 280 ms */
    movi    a8, 0
    s8i     a8, a2, UI_OFF_CLICKS
    movi    a7, UI_EVT_NEXT

.Lube_dispatch:
    s32i    a4, a2, UI_OFF_LAST_PRESS
    /* Refresh screen timeout */
    movi    a8, UI_SCREEN_TIMEOUT_MS
    add     a8, a4, a8
    s32i    a8, a2, UI_OFF_LIT_UNTIL

    /* If this gesture woke a dark screen, consume it without changing page */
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
    /* UI_EVT_ACT: record action = (role << 4) | (page_idx + 1) */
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


/* ============================================================================
 * 5. meshcore-rs Grade 128x64 OLED Renderer (Pure Xtensa LX7, Windowed ABI)
 *    ZERO muluh/mulsh/quou/remu opcodes (uses xt_udiv32 exclusively).
 * ============================================================================ */

/* Set/clear single pixel: a2=fb1024, a3=x, a4=y, a5=col (1=lit, 0=clear) */
    .align 4
    .type ui_px, @function
ui_px:
    entry   sp, 16
    bltz    a3, .Lpx_out
    movi    a8, 128
    bge     a3, a8, .Lpx_out
    bltz    a4, .Lpx_out
    movi    a8, 64
    bge     a4, a8, .Lpx_out
    srli    a8, a4, 3
    slli    a8, a8, 7
    add     a8, a8, a3
    add     a8, a2, a8
    extui   a9, a4, 0, 3
    movi    a10, 1
    ssl     a9
    sll     a10, a10
    l8ui    a11, a8, 0
    beqz    a5, 1f
    or      a11, a11, a10
    s8i     a11, a8, 0
    retw.n
1:  movi    a9, 0xFF
    xor     a10, a10, a9
    and     a11, a11, a10
    s8i     a11, a8, 0
.Lpx_out:
    retw.n
    .size ui_px, .-ui_px

/* Fill rect (pure leaf — zero call8 overhead!): a2=fb, a3=x, a4=y, a5=w, a6=h, a7=col */
    .align 4
    .type ui_fill_rect, @function
ui_fill_rect:
    entry   sp, 16
    blti    a5, 1, .Lufr_done
    blti    a6, 1, .Lufr_done
    add     a5, a3, a5              /* x1 */
    add     a6, a4, a6              /* y1 */
    bgez    a3, 1f; movi a3, 0
1:  movi    a8, 128; blt a5, a8, 2f; mov a5, a8
2:  bgez    a4, 3f; movi a4, 0
3:  movi    a8, 64;  blt a6, a8, 4f; mov a6, a8
4:  bge     a3, a5, .Lufr_done
.Lufr_ylp:
    bge     a4, a6, .Lufr_done
    srli    a8, a4, 3
    slli    a8, a8, 7
    add     a8, a2, a8              /* row_base = fb + (y>>3)*128 */
    extui   a9, a4, 0, 3
    movi    a10, 1
    ssl     a9
    sll     a10, a10                /* bit mask */
    mov     a9, a3                  /* cur_x */
    beqz    a7, .Lufr_xlp_clr
.Lufr_xlp_set:
    bge     a9, a5, .Lufr_ynext
    add     a11, a8, a9
    l8ui    a12, a11, 0
    or      a12, a12, a10
    s8i     a12, a11, 0
    addi    a9, a9, 1
    j       .Lufr_xlp_set
.Lufr_xlp_clr:
    movi    a13, 0xFF
    xor     a13, a10, a13
.Lufr_xlp_c2:
    bge     a9, a5, .Lufr_ynext
    add     a11, a8, a9
    l8ui    a12, a11, 0
    and     a12, a12, a13
    s8i     a12, a11, 0
    addi    a9, a9, 1
    j       .Lufr_xlp_c2
.Lufr_ynext:
    addi    a4, a4, 1
    j       .Lufr_ylp
.Lufr_done:
    retw.n
    .size ui_fill_rect, .-ui_fill_rect

/* Rounded filled box (1px cut corners): a2=fb, a3=x, a4=y, a5=w, a6=h, a7=col */
    .align 4
    .type ui_round_fill, @function
ui_round_fill:
    entry   sp, 32
    mov     a10, a2; addi a11, a3, 1; mov a12, a4; addi a13, a5, -2; movi a14, 1; mov a15, a7
    call8   ui_fill_rect
    mov     a10, a2; mov a11, a3; addi a12, a4, 1; mov a13, a5; addi a14, a6, -2; mov a15, a7
    call8   ui_fill_rect
    mov     a10, a2; addi a11, a3, 1; add a12, a4, a6; addi a12, a12, -1; addi a13, a5, -2; movi a14, 1; mov a15, a7
    call8   ui_fill_rect
    retw.n
    .size ui_round_fill, .-ui_round_fill

/* Stroke 1px rounded box: a2=fb, a3=x, a4=y, a5=w, a6=h, a7=col */
    .align 4
    .type ui_stroke_round, @function
ui_stroke_round:
    entry   sp, 32
    mov     a10, a2; addi a11, a3, 1; mov a12, a4; addi a13, a5, -2; movi a14, 1; mov a15, a7
    call8   ui_fill_rect
    mov     a10, a2; addi a11, a3, 1; add a12, a4, a6; addi a12, a12, -1; addi a13, a5, -2; movi a14, 1; mov a15, a7
    call8   ui_fill_rect
    mov     a10, a2; mov a11, a3; addi a12, a4, 1; movi a13, 1; addi a14, a6, -2; mov a15, a7
    call8   ui_fill_rect
    mov     a10, a2; add a11, a3, a5; addi a11, a11, -1; addi a12, a4, 1; movi a13, 1; addi a14, a6, -2; mov a15, a7
    call8   ui_fill_rect
    retw.n
    .size ui_stroke_round, .-ui_stroke_round

/* Decode 1 UTF-8 codepoint: a2=cstr -> a2=next_ptr, a3=glyph5_ptr, a4=adv_cols (0 if NUL) */
    .align 4
    .type ui_utf8_glyph, @function
ui_utf8_glyph:
    entry   sp, 16
    l8ui    a6, a2, 0
    bnez    a6, 1f
    movi    a3, 0; movi a4, 0; retw.n
1:  movi    a7, 0xD0; beq a6, a7, .Lxug_d0
    movi    a7, 0xD1; beq a6, a7, .Lxug_d1
    movi    a7, 0xC2; beq a6, a7, .Lxug_c2

    addi    a2, a2, 1
    movi    a4, 5
    movi    a7, ' '; bne a6, a7, 2f; movi a4, 3; j 4f
2:  movi    a7, '.'; bne a6, a7, 3f; movi a3, .Lg_dot_n; movi a4, 2; retw.n
3:  movi    a7, ':'; bne a6, a7, 4f; movi a3, .Lg_col_n; movi a4, 2; retw.n
4:  movi    a7, 0x20; bltu a6, a7, 5f
    movi    a7, 0x7E; bltu a7, a6, 5f
    addi    a6, a6, -0x20
    movi    a7, 5; mull a6, a6, a7
    movi    a3, .Lfont_ascii_5x7; add a3, a3, a6
    retw.n
5:  movi    a3, .Lfont_ascii_5x7
    retw.n

.Lxug_c2:
    l8ui    a8, a2, 1; beqz a8, 5b
    addi    a2, a2, 2
    movi    a7, 0xB7; bne a8, a7, 5b
    movi    a3, .Lg_mid_n; movi a4, 3; retw.n

.Lxug_d0:
    l8ui    a8, a2, 1; beqz a8, 5b
    addi    a2, a2, 2
    movi    a4, 5
    movi    a7, 0x81; bne a8, a7, 1f
    movi    a3, .Lfont_cyr_5x7 + 160; retw.n
1:  movi    a7, 0x90; bltu a8, a7, 5b
    movi    a7, 0xAF; bltu a7, a8, 2f
    addi    a8, a8, -0x90
    movi    a7, 5; mull a8, a8, a7
    movi    a3, .Lfont_cyr_5x7; add a3, a3, a8; retw.n
2:  movi    a7, 0xBF; bltu a7, a8, 5b
    addi    a8, a8, -0xB0
    movi    a7, 5; mull a8, a8, a7
    movi    a3, .Lfont_cyr_lo_5x7; add a3, a3, a8; retw.n

.Lxug_d1:
    l8ui    a8, a2, 1; beqz a8, 5b
    addi    a2, a2, 2
    movi    a4, 5
    movi    a7, 0x91; bne a8, a7, 1f
    movi    a3, .Lfont_cyr_lo_5x7 + 160; retw.n
1:  movi    a7, 0x80; bltu a8, a7, 5b
    movi    a7, 0x8F; bltu a7, a8, 5b
    addi    a8, a8, -(0x80 - 16)
    movi    a7, 5; mull a8, a8, a7
    movi    a3, .Lfont_cyr_lo_5x7; add a3, a3, a8; retw.n
    .size ui_utf8_glyph, .-ui_utf8_glyph

/* Measure UTF-8 width: a2=cstr, a3=scale -> a2=width */
    .align 4
    .type ui_utf8_width, @function
ui_utf8_width:
    entry   sp, 32
    mov     a4, a2
    movi    a5, 0
1:  mov     a10, a4
    call8   ui_utf8_glyph
    beqz    a12, 2f
    mov     a4, a10
    addi    a6, a12, 1
    mull    a6, a6, a3
    add     a5, a5, a6
    j       1b
2:  beqz    a5, 3f
    sub     a5, a5, a3
3:  mov     a2, a5
    retw.n
    .size ui_utf8_width, .-ui_utf8_width

/* Draw UTF-8 string:
 *   a2=fb, a3=x, a4=y, a5=cstr, a6=col, a7=(xmax<<8)|scale -> a2=end_x */
    .align 4
    .type ui_draw_str_ex, @function
ui_draw_str_ex:
    entry   sp, 64                  /* [0..23] locals, [32..63] window spill */
    extui   a8, a7, 0, 8
    s32i    a8, sp, 0               /* scale */
    srli    a8, a7, 8
    s32i    a8, sp, 4               /* xmax */
.Lxdse_lp:
    mov     a10, a5
    call8   ui_utf8_glyph
    beqz    a12, .Lxdse_done
    mov     a5, a10
    mov     a7, a11
    s32i    a12, sp, 8              /* adv cols */

    l32i    a8, sp, 0
    mull    a9, a12, a8
    add     a9, a3, a9
    l32i    a13, sp, 4
    bltu    a13, a9, .Lxdse_done

    movi    a8, 0
    s32i    a8, sp, 12              /* col */
.Lxdse_col:
    l32i    a8, sp, 12
    l32i    a9, sp, 8
    bge     a8, a9, .Lxdse_nch
    movi    a9, 0
    s32i    a9, sp, 16              /* row */
.Lxdse_row:
    l32i    a8, sp, 12
    l32i    a9, sp, 16
    movi    a13, 7
    bge     a9, a13, .Lxdse_ncol
    add     a13, a7, a8
    l8ui    a13, a13, 0
    ssr     a9
    srl     a13, a13
    extui   a13, a13, 0, 1
    beqz    a13, .Lxdse_nrow

    l32i    a14, sp, 0
    mov     a10, a2
    mull    a11, a8, a14; add a11, a3, a11
    mull    a12, a9, a14; add a12, a4, a12
    mov     a13, a14
    mov     a15, a6
    call8   ui_fill_rect
.Lxdse_nrow:
    l32i    a9, sp, 16
    addi    a9, a9, 1
    s32i    a9, sp, 16
    j       .Lxdse_row
.Lxdse_ncol:
    l32i    a8, sp, 12
    addi    a8, a8, 1
    s32i    a8, sp, 12
    j       .Lxdse_col
.Lxdse_nch:
    l32i    a8, sp, 8
    addi    a8, a8, 1
    l32i    a9, sp, 0
    mull    a8, a8, a9
    add     a3, a3, a8
    j       .Lxdse_lp
.Lxdse_done:
    mov     a2, a3
    retw.n
    .size ui_draw_str_ex, .-ui_draw_str_ex

    .align 4
    .type ui_str_fg, @function
ui_str_fg:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5
    movi    a14, 1
    movi    a15, (128 << 8) | 1
    call8   ui_draw_str_ex
    mov     a2, a10
    retw.n
    .size ui_str_fg, .-ui_str_fg

    .align 4
    .type ui_str_right, @function
ui_str_right:
    entry   sp, 32
    mov     a10, a5; movi a11, 1; call8 ui_utf8_width
    sub     a11, a3, a10
    bgez    a11, 1f; movi a11, 0
1:  mov     a10, a2; mov a12, a4; mov a13, a5; movi a14, 1; movi a15, (128 << 8) | 1
    call8   ui_draw_str_ex
    retw.n
    .size ui_str_right, .-ui_str_right

    .align 4
    .type ui_str_ctr, @function
ui_str_ctr:
    entry   sp, 32
    mov     a10, a5; movi a11, 1; call8 ui_utf8_width
    srli    a10, a10, 1
    sub     a11, a3, a10
    bgez    a11, 1f; movi a11, 0
1:  mov     a10, a2; mov a12, a4; mov a13, a5; movi a14, 1; movi a15, (128 << 8) | 1
    call8   ui_draw_str_ex
    retw.n
    .size ui_str_ctr, .-ui_str_ctr

    .align 4
    .type ui_kv_row, @function
ui_kv_row:
    entry   sp, 32
    mov     a10, a5; movi a11, 1; call8 ui_utf8_width
    movi    a15, 124; sub a15, a15, a10; slli a15, a15, 8; addi a15, a15, 1
    mov     a10, a2; movi a11, 1; mov a12, a3; mov a13, a4; movi a14, 1
    call8   ui_draw_str_ex
    mov     a10, a2; movi a11, 127; mov a12, a3; mov a13, a5
    call8   ui_str_right
    retw.n
    .size ui_kv_row, .-ui_kv_row

    .align 4
    .type ui_fmt_chr, @function
ui_fmt_chr:
    entry   sp, 16
    s8i     a3, a2, 0
    movi    a8, 0; s8i a8, a2, 1
    addi    a2, a2, 1
    retw.n
    .size ui_fmt_chr, .-ui_fmt_chr

    .align 4
    .type ui_fmt_cstr, @function
ui_fmt_cstr:
    entry   sp, 16
1:  l8ui    a8, a3, 0
    beqz    a8, 2f
    s8i     a8, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, 1
    j       1b
2:  s8i     a8, a2, 0
    retw.n
    .size ui_fmt_cstr, .-ui_fmt_cstr

    .align 4
    .type ui_fmt_u32, @function
ui_fmt_u32:
    entry   sp, 64
    bnez    a3, 1f
    movi    a8, '0'; s8i a8, a2, 0
    movi    a8, 0;   s8i a8, a2, 1
    addi    a2, a2, 1
    retw.n
1:  movi    a4, 0
2:  beqz    a3, 3f
    mov     a10, a3; movi a11, 10
    call8   xt_udiv32
    mov     a3, a10
    addi    a11, a11, '0'
    add     a8, sp, a4
    s8i     a11, a8, 0
    addi    a4, a4, 1
    j       2b
3:  addi    a4, a4, -1
    add     a8, sp, a4
    l8ui    a9, a8, 0
    s8i     a9, a2, 0
    addi    a2, a2, 1
    bnez    a4, 3b
    movi    a9, 0; s8i a9, a2, 0
    retw.n
    .size ui_fmt_u32, .-ui_fmt_u32

    .align 4
    .type ui_fmt_i32, @function
ui_fmt_i32:
    entry   sp, 32
    bgez    a3, 1f
    movi    a8, '-'; s8i a8, a2, 0; addi a2, a2, 1
    neg     a3, a3
1:  mov     a10, a2; mov a11, a3; call8 ui_fmt_u32
    mov     a2, a10
    retw.n
    .size ui_fmt_i32, .-ui_fmt_i32

    .align 4
    .type ui_fmt_2d, @function
ui_fmt_2d:
    entry   sp, 32
    mov     a10, a3; movi a11, 10; call8 xt_udiv32
    addi    a10, a10, '0'; s8i a10, a2, 0
    addi    a11, a11, '0'; s8i a11, a2, 1
    movi    a8, 0; s8i a8, a2, 2
    addi    a2, a2, 2
    retw.n
    .size ui_fmt_2d, .-ui_fmt_2d

    .align 4
    .type ui_fmt_volts, @function
ui_fmt_volts:
    entry   sp, 32
    addi    a10, a3, 5; movi a11, 10; call8 xt_udiv32
    movi    a11, 100; call8 xt_udiv32
    mov     a5, a11
    mov     a11, a10; mov a10, a2; call8 ui_fmt_u32
    mov     a2, a10
    movi    a8, '.'; s8i a8, a2, 0; addi a2, a2, 1
    mov     a10, a2; mov a11, a5; call8 ui_fmt_2d
    mov     a2, a10
    beqz    a4, 1f
    movi    a8, ' '; s8i a8, a2, 0; addi a2, a2, 1
1:  mov     a10, a2; movi a11, .Ls_v_cyr; call8 ui_fmt_cstr
    mov     a2, a10
    retw.n
    .size ui_fmt_volts, .-ui_fmt_volts

    .align 4
    .type ui_fmt_freq_mhz, @function
ui_fmt_freq_mhz:
    entry   sp, 32
    addi    a10, a3, 500; movi a11, 1000; call8 xt_udiv32
    movi    a11, 1000; call8 xt_udiv32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 ui_fmt_u32
    mov     a2, a10
    beqz    a4, 2f
    movi    a8, '.'; s8i a8, a2, 0; addi a2, a2, 1
    mov     a10, a4; movi a11, 100; call8 xt_udiv32
    addi    a10, a10, '0'; s8i a10, a2, 0; addi a2, a2, 1
    mov     a10, a2; call8 ui_fmt_2d
    mov     a2, a10
    addi    a8, a2, -1; l8ui a9, a8, 0; movi a7, '0'; bne a9, a7, 2f
    mov     a2, a8; movi a9, 0; s8i a9, a2, 0
    addi    a8, a2, -1; l8ui a9, a8, 0; bne a9, a7, 2f
    mov     a2, a8; movi a9, 0; s8i a9, a2, 0
2:  retw.n
    .size ui_fmt_freq_mhz, .-ui_fmt_freq_mhz

    .align 4
    .type ui_fmt_bw_khz, @function
ui_fmt_bw_khz:
    entry   sp, 32
    mov     a10, a3; movi a11, 100; call8 xt_udiv32
    movi    a11, 10; call8 xt_udiv32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 ui_fmt_u32
    mov     a2, a10
    beqz    a4, 1f
    movi    a8, '.'; s8i a8, a2, 0; addi a2, a2, 1
    addi    a4, a4, '0'; s8i a4, a2, 0; movi a8, 0; s8i a8, a2, 1; addi a2, a2, 1
1:  retw.n
    .size ui_fmt_bw_khz, .-ui_fmt_bw_khz

    .align 4
    .type ui_fmt_hex, @function
ui_fmt_hex:
    entry   sp, 16
    movi    a6, .Lhex_chars
1:  beqz    a4, 2f
    l8ui    a7, a3, 0; addi a3, a3, 1; addi a4, a4, -1
    srli    a8, a7, 4; add a8, a6, a8; l8ui a8, a8, 0; s8i a8, a2, 0
    extui   a8, a7, 0, 4; add a8, a6, a8; l8ui a8, a8, 0; s8i a8, a2, 1
    addi    a2, a2, 2
    j       1b
2:  movi    a8, 0; s8i a8, a2, 0
    retw.n
    .size ui_fmt_hex, .-ui_fmt_hex

    .align 4
    .type ui_fmt_uptime, @function
ui_fmt_uptime:
    entry   sp, 32
    mov     a10, a3; movi a11, 60000; call8 xt_udiv32
    movi    a8, 60; bgeu a10, a8, 1f
    mov     a11, a10; mov a10, a2; call8 ui_fmt_u32
    movi    a11, .Ls_m_cyr; call8 ui_fmt_cstr
    mov     a2, a10
    retw.n
1:  movi    a8, 1440; bgeu a10, a8, 2f
    movi    a11, 60; call8 xt_udiv32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 ui_fmt_u32
    movi    a11, .Ls_h_sp_cyr; call8 ui_fmt_cstr
    mov     a11, a4; call8 ui_fmt_u32
    movi    a11, .Ls_m_cyr; call8 ui_fmt_cstr
    mov     a2, a10
    retw.n
2:  movi    a11, 1440; call8 xt_udiv32
    mov     a4, a10
    mov     a10, a11; movi a11, 60; call8 xt_udiv32
    mov     a5, a10
    mov     a10, a2; mov a11, a4; call8 ui_fmt_u32
    movi    a11, .Ls_d_sp_cyr; call8 ui_fmt_cstr
    mov     a11, a5; call8 ui_fmt_u32
    movi    a11, .Ls_h_cyr; call8 ui_fmt_cstr
    mov     a2, a10
    retw.n
    .size ui_fmt_uptime, .-ui_fmt_uptime

    .align 4
    .type ui_icon_ble, @function
ui_icon_ble:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, 7; movi a14, 9; movi a15, 1
    call8   ui_round_fill
    movi    a5, .Lg_ble_5x7
    movi    a6, 0
1:  movi    a8, 5; bge a6, a8, 4f
    movi    a7, 0
2:  movi    a8, 7; bge a7, a8, 3f
    add     a8, a5, a6; l8ui a8, a8, 0
    ssr     a7; srl a8, a8; extui a8, a8, 0, 1; beqz a8, 5f
    mov     a10, a2; addi a11, a3, 1; add a11, a11, a6; addi a12, a4, 1; add a12, a12, a7; movi a13, 0
    call8   ui_px
5:  addi    a7, a7, 1; j 2b
3:  addi    a6, a6, 1; j 1b
4:  retw.n
    .size ui_icon_ble, .-ui_icon_ble

    .align 4
    .type ui_icon_env, @function
ui_icon_env:
    entry   sp, 32
    beqz    a5, 1f
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, 24; movi a14, 16; movi a15, 1
    call8   ui_round_fill
    movi    a5, 0; j 2f
1:  mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, 24; movi a14, 16; movi a15, 1
    call8   ui_stroke_round
    movi    a5, 1
2:  movi    a6, 0
3:  movi    a8, 11; bge a6, a8, 4f
    slli    a10, a6, 3; movi a11, 10; call8 xt_udiv32
    mov     a7, a10
    mov     a10, a2; addi a11, a3, 2; add a11, a11, a6; addi a12, a4, 2; add a12, a12, a7; mov a13, a5
    call8   ui_px
    mov     a10, a2; addi a11, a3, 21; sub a11, a11, a6; addi a12, a4, 2; add a12, a12, a7; mov a13, a5
    call8   ui_px
    addi    a6, a6, 1; j 3b
4:  retw.n
    .size ui_icon_env, .-ui_icon_env

    .align 4
    .type ui_hold_pill, @function
ui_hold_pill:
    entry   sp, 32
    mov     a10, a5; movi a11, 1; call8 ui_utf8_width
    addi    a13, a10, 23
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a14, 13; movi a15, 1; call8 ui_round_fill
    mov     a10, a2; addi a11, a3, 4; addi a12, a4, 2; movi a13, 9; movi a14, 9; movi a15, 0; call8 ui_stroke_round
    mov     a10, a2; addi a11, a3, 8; addi a12, a4, 6; movi a13, 0; call8 ui_px
    mov     a10, a2; addi a11, a3, 17; addi a12, a4, 3; mov a13, a5; movi a14, 0; movi a15, (126 << 8) | 1
    call8   ui_draw_str_ex
    retw.n
    .size ui_hold_pill, .-ui_hold_pill

    .align 4
    .type ui_dots, @function
ui_dots:
    entry   sp, 32
    addi    a8, a4, -1; slli a8, a8, 3; addi a8, a8, 6
    movi    a9, 128; sub a5, a9, a8; srli a5, a5, 1
    movi    a6, 0
1:  bge     a6, a4, 4f
    bne     a6, a3, 2f
    mov     a10, a2; mov a11, a5; movi a12, 60; movi a13, 6; movi a14, 3; movi a15, 1; call8 ui_fill_rect
    j       3f
2:  mov     a10, a2; addi a11, a5, 1; movi a12, 61; movi a13, 2; movi a14, 2; movi a15, 1; call8 ui_fill_rect
3:  addi    a5, a5, 8; addi a6, a6, 1; j 1b
4:  retw.n
    .size ui_dots, .-ui_dots

/* ----------------------------------------------------------------------------
 * u32 mc_ui_render(const UiState *ui, const NodeState *node,
 *                  u32 now_ms, u8 *fb1024)
 *   a2=ui, a3=node, a4=now_ms, a5=fb1024
 *   Stack frame (160B): [0..47] buf1, [48..95] buf2, [96..103] scratch, [128..159] spill.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ui_render
    .type mc_ui_render, @function
mc_ui_render:
    entry   sp, 160
    beqz    a2, .Lxuir_off
    beqz    a5, .Lxuir_off

    mov     a8, a5
    movi    a9, 0
    movi    a10, 1024
1:  s32i    a9, a8, 0
    addi    a8, a8, 4
    addi    a10, a10, -4
    bnez    a10, 1b

    l32i    a8, a2, UI_OFF_MODE
    movi    a9, 2
    beq     a8, a9, .Lxuir_off
    bnez    a8, .Lxuir_on
    l32i    a9, a2, UI_OFF_LIT_UNTIL
    beqz    a9, .Lxuir_on
    bgeu    a4, a9, .Lxuir_off

.Lxuir_on:
    l32i    a8, a2, UI_OFF_ROLE
    bnez    a8, 2f
    beqz    a3, 3f
    l8ui    a8, a3, NODE_OFF_ROLE
    bnez    a8, 2f
3:  movi    a8, 2
2:  movi    a4, 0
    movi    a9, 1
    bne     a8, a9, 4f
    movi    a4, 1
4:
    l32i    a7, a2, UI_OFF_PAGE_CNT
    bnez    a7, 5f
    movi    a7, 5
    beqz    a4, 5f
    movi    a7, 6
5:  l32i    a6, a2, UI_OFF_PAGE_IDX
    bltu    a6, a7, 6f
    movi    a6, 0
6:  l32i    a8, a2, UI_OFF_STAT
    movi    a9, 0xFE
    bne     a8, a9, 7f
    movi    a6, 6
7:
    /* Header: clean flush-left Title + BLE (Companion) + flush-right Volts */
    beqz    a4, 11f
    mov     a10, a5; movi a11, 90; movi a12, 0; call8 ui_icon_ble
11:
    l32i    a8, a2, UI_OFF_BATT_MV
    bnez    a8, 12f
    beqz    a3, 13f
    l16ui   a8, a3, NODE_OFF_BATT_MV
    bnez    a8, 12f
13: movi    a8, 4050
12: s32i    a8, sp, 96
    mov     a10, sp; mov a11, a8; movi a12, 0; call8 ui_fmt_volts
    mov     a10, a5; movi a11, 127; movi a12, 2; mov a13, sp; call8 ui_str_right

    movi    a8, 6; beq a6, a8, .Lxt_t_ota
    bnez    a6, .Lxt_t_tbl
    beqz    a3, .Lxt_t_tbl
    addi    a13, a3, NODE_OFF_NAME
    l8ui    a8, a13, 0; bnez a8, .Lxt_t_draw
.Lxt_t_tbl:
    mov     a8, a6; movi a9, 6; bltu a8, a9, 14f; movi a8, 0
14: movi    a9, .Lui_rptr_titles; beqz a4, 15f; movi a9, .Lui_comp_titles
15: addx4   a9, a8, a9; l32i a13, a9, 0
    j       .Lxt_t_draw
.Lxt_t_ota:
    movi    a13, .Lt_ota
.Lxt_t_draw:
    mov     a10, a5; movi a11, 1; movi a15, (96 << 8) | 1
    beqz    a4, 16f
    movi    a15, (88 << 8) | 1
16: movi    a12, 2; movi a14, 1; call8 ui_draw_str_ex

    mov     a10, a5; movi a11, 0; movi a12, 10; movi a13, 128; movi a14, 1; movi a15, 1; call8 ui_fill_rect
    movi    a8, 6; bgeu a6, a8, 17f
    slli    a10, a6, 7; mov a11, a7; call8 xt_udiv32
    s32i    a10, sp, 100
    addi    a10, a6, 1; slli a10, a10, 7; mov a11, a7; call8 xt_udiv32
    l32i    a11, sp, 100
    sub     a13, a10, a11
    mov     a10, a5; movi a12, 11; movi a14, 1; movi a15, 1; call8 ui_fill_rect
17:
    movi    a8, 6; beq a6, a8, .Lxt_ota
    beqz    a4, .Lxt_rptr

    beqz    a6, .Lxt_cp0
    movi    a8, 1; beq a6, a8, .Lxt_cp1
    movi    a8, 2; beq a6, a8, .Lxt_nb
    movi    a8, 3; beq a6, a8, .Lxt_radio
    movi    a8, 4; beq a6, a8, .Lxt_gps
    j       .Lxt_adv

.Lxt_cp0: /* Companion Home: optional 2x Clock (ui.show_clock=1) or calm Envelope + 2x Unread */
    movi    a8, g_comp_ui_show_clock
    beqz    a8, .Lxt_cp0_noclk
    l8ui    a8, a8, 0
    beqz    a8, .Lxt_cp0_noclk

    mov     a10, sp; mov a11, a3; call8 xt_ui_fmt_home_clk
    mov     a10, a5; movi a11, 34; movi a12, 17; mov a13, sp; movi a14, 1; movi a15, (126 << 8) | 2
    call8   ui_draw_str_ex
    mov     a10, a5; movi a11, 49; movi a12, 41; movi a13, 3; call8 ui_icon_env
    mov     a10, sp; movi a11, 3; call8 ui_fmt_u32
    mov     a10, a5; movi a11, 70; movi a12, 42; mov a13, sp; call8 ui_str_fg
    j       .Lxt_dots

.Lxt_cp0_noclk:
    mov     a10, a5; movi a11, 43; movi a12, 27; movi a13, 3; call8 ui_icon_env
    mov     a10, sp; movi a11, 3; call8 ui_fmt_u32
    mov     a10, a5; movi a11, 75; movi a12, 28; mov a13, sp; movi a14, 1; movi a15, (126 << 8) | 2
    call8   ui_draw_str_ex
    j       .Lxt_dots

.Lxt_cp1:
    mov     a10, a5; movi a11, 2; movi a12, 15; movi a13, .Ls_def_chan; call8 ui_str_fg
    mov     a10, a5; movi a11, 126; movi a12, 15; movi a13, .Ls_2m; call8 ui_str_right
    mov     a10, a5; movi a11, 0; movi a12, 27; movi a13, 2; movi a14, 22; movi a15, 1; call8 ui_fill_rect
    mov     a10, a5; movi a11, 5; movi a12, 27; movi a13, .Ls_def_msg1; call8 ui_str_fg
    mov     a10, a5; movi a11, 5; movi a12, 39; movi a13, .Ls_def_msg2; call8 ui_str_fg
    j       .Lxt_dots

.Lxt_nb:
    mov     a10, a5; movi a11, 64; movi a12, 31; movi a13, .Ls_pusto; call8 ui_str_ctr
    j       .Lxt_dots

.Lxt_radio: /* Companion Radio (Exclusive place for Freq/Power/SF/BW/CR/RSSI) */
    movi    a11, 868731000
    beqz    a3, 1f; l32i a8, a3, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ; beqz a8, 1f; mov a11, a8
1:  mov     a10, sp; call8 ui_fmt_freq_mhz
    movi    a11, .Ls_sp_mhz; call8 ui_fmt_cstr
    movi    a11, 22
    beqz    a3, 2f; l8ui a11, a3, NODE_OFF_RADIO + RCFG_OFF_TX_POWER; slli a11, a11, 24; srai a11, a11, 24
2:  addi    a10, sp, 48; call8 ui_fmt_i32
    movi    a11, .Ls_sp_dbm; call8 ui_fmt_cstr
    mov     a10, a5; movi a11, 15; mov a12, sp; addi a13, sp, 48; call8 ui_kv_row

    mov     a10, sp; movi a11, .Ls_sf; call8 ui_fmt_cstr
    movi    a11, 7; beqz a3, 3f; l8ui a8, a3, NODE_OFF_RADIO + RCFG_OFF_SF; beqz a8, 3f; mov a11, a8
3:  call8   ui_fmt_u32; movi a11, .Ls_dot_bw; call8 ui_fmt_cstr
    movi    a11, 62500; beqz a3, 4f; l32i a8, a3, NODE_OFF_RADIO + RCFG_OFF_BW_HZ; beqz a8, 4f; mov a11, a8
4:  call8   ui_fmt_bw_khz; movi a11, .Ls_dot_cr; call8 ui_fmt_cstr
    movi    a11, 5; beqz a3, 5f; l8ui a8, a3, NODE_OFF_RADIO + RCFG_OFF_CR; beqz a8, 5f; mov a11, a8
5:  call8   ui_fmt_u32
    mov     a10, a5; movi a11, 1; movi a12, 27; mov a13, sp; call8 ui_str_fg

    addi    a10, sp, 48; movi a11, 0; beqz a3, 6f; l32i a11, a3, NODE_OFF_RX_COUNT
6:  call8   ui_fmt_u32; movi a11, '/'; call8 ui_fmt_chr
    movi    a11, 0; beqz a3, 7f; l32i a11, a3, NODE_OFF_TX_COUNT
7:  call8   ui_fmt_u32
    mov     a10, a5; movi a11, 39; movi a12, .Ls_rssi_rxtx_s; addi a13, sp, 48; call8 ui_kv_row
    j       .Lxt_dots

.Lxt_gps:
    mov     a10, a5; movi a11, 15; movi a12, 17; movi a13, .Ls_gps_fix; call8 ui_str_fg
    mov     a10, a5; movi a11, 1;  movi a12, 31; movi a13, .Ls_gps_coords; call8 ui_str_fg
    mov     a10, a5; movi a11, 0;  movi a12, 49; movi a13, .Ls_act_gps; call8 ui_hold_pill
    j       .Lxuir_done

.Lxt_adv:
    mov     a10, a5; movi a11, 14; movi a12, 17; movi a13, .Ls_adv_local; call8 ui_str_fg
    mov     a10, a5; movi a11, 14; movi a12, 29; movi a13, .Ls_adv_0hop; call8 ui_str_fg
    mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, .Ls_act_send; call8 ui_hold_pill
    j       .Lxuir_done

.Lxt_rptr:
    beqz    a6, .Lxt_rp0
    movi    a8, 1; beq a6, a8, .Lxt_nb
    movi    a8, 2; beq a6, a8, .Lxt_rp2
    movi    a8, 3; beq a6, a8, .Lxt_rp3
    j       .Lxt_rp4

.Lxt_rp0: /* Repeater Home: Node Passport (ID #3FA2, Uptime, Build OMCASM v1.18) */
    addi    a10, sp, 48; movi a11, '#'; call8 ui_fmt_chr
    beqz    a3, 1f
    addi    a11, a3, NODE_OFF_PUB_KEY; movi a12, 2; call8 ui_fmt_hex; j 2f
1:  movi    a11, .Ls_def_idhex; call8 ui_fmt_cstr
2:  mov     a10, a5; movi a11, 16; movi a12, .Ls_lbl_id; addi a13, sp, 48; call8 ui_kv_row

    movi    a11, 264000000
    beqz    a3, 3f; l32i a8, a3, NODE_OFF_UPTIME_MS; beqz a8, 3f; mov a11, a8
3:  addi    a10, sp, 48; call8 ui_fmt_uptime
    mov     a10, a5; movi a11, 29; movi a12, .Ls_lbl_up; addi a13, sp, 48; call8 ui_kv_row

    mov     a10, a5; movi a11, 42; movi a12, .Ls_lbl_fw; movi a13, .Ls_fw_passport; call8 ui_kv_row
    j       .Lxt_dots

.Lxt_rp2:
    addi    a10, sp, 48; movi a11, 0; beqz a3, 1f; l32i a11, a3, NODE_OFF_RX_COUNT
1:  call8   ui_fmt_u32; mov a10, a5; movi a11, 15; movi a12, .Ls_lbl_rx; addi a13, sp, 48; call8 ui_kv_row
    addi    a10, sp, 48; movi a11, 0; beqz a3, 2f; l32i a11, a3, NODE_OFF_TX_COUNT
2:  call8   ui_fmt_u32; mov a10, a5; movi a11, 26; movi a12, .Ls_lbl_tx; addi a13, sp, 48; call8 ui_kv_row
    addi    a10, sp, 48; movi a11, 0; beqz a3, 3f; l32i a11, a3, NODE_OFF_FWD_COUNT
3:  call8   ui_fmt_u32; mov a10, a5; movi a11, 37; movi a12, .Ls_lbl_fwd; addi a13, sp, 48; call8 ui_kv_row
    addi    a10, sp, 48; movi a11, 0; beqz a3, 4f; l32i a11, a3, NODE_OFF_ERR_COUNT
4:  call8   ui_fmt_u32; mov a10, a5; movi a11, 48; movi a12, .Ls_lbl_crc; addi a13, sp, 48; call8 ui_kv_row
    j       .Lxt_dots

.Lxt_rp3: /* Repeater Radio (ONLY place for Freq, SF/CR/BW, TX dBm & Noise) */
    movi    a11, 868731000
    beqz    a3, 1f; l32i a8, a3, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ; beqz a8, 1f; mov a11, a8
1:  mov     a10, sp; call8 ui_fmt_freq_mhz
    mov     a10, a5; movi a11, 1; movi a12, 15; mov a13, sp; movi a14, 1; movi a15, (100 << 8) | 2
    call8   ui_draw_str_ex
    addi    a11, a10, 2; mov a10, a5; movi a12, 21; movi a13, .Ls_mhz; call8 ui_str_fg

    mov     a10, sp; movi a11, .Ls_sf; call8 ui_fmt_cstr
    movi    a11, 7; beqz a3, 2f; l8ui a8, a3, NODE_OFF_RADIO + RCFG_OFF_SF; beqz a8, 2f; mov a11, a8
2:  call8   ui_fmt_u32; movi a11, .Ls_dot_cr; call8 ui_fmt_cstr
    movi    a11, 5; beqz a3, 3f; l8ui a8, a3, NODE_OFF_RADIO + RCFG_OFF_CR; beqz a8, 3f; mov a11, a8
3:  call8   ui_fmt_u32; movi a11, .Ls_dot_bw; call8 ui_fmt_cstr
    movi    a11, 62500; beqz a3, 4f; l32i a8, a3, NODE_OFF_RADIO + RCFG_OFF_BW_HZ; beqz a8, 4f; mov a11, a8
4:  call8   ui_fmt_bw_khz
    mov     a10, a5; movi a11, 1; movi a12, 33; mov a13, sp; call8 ui_str_fg

    movi    a11, 22
    beqz    a3, 5f; l8ui a11, a3, NODE_OFF_RADIO + RCFG_OFF_TX_POWER; slli a11, a11, 24; srai a11, a11, 24
5:  mov     a10, sp; call8 ui_fmt_i32; movi a11, .Ls_sp_dbm; call8 ui_fmt_cstr
    mov     a10, a5; movi a11, 45; mov a12, sp; movi a13, .Ls_noise_112; call8 ui_kv_row
    j       .Lxt_dots

.Lxt_rp4: /* Repeater System / Power Saving (NO Batt V, NO Uptime!) */
    mov     a10, a5; movi a11, 16; movi a12, .Ls_lbl_powersave; movi a13, .Ls_val_sleep_full; call8 ui_kv_row
    mov     a10, a5; movi a11, 30; movi a12, .Ls_lbl_duty; movi a13, .Ls_val_duty10; call8 ui_kv_row
    mov     a10, a5; movi a11, 0; movi a12, 49; movi a13, .Ls_act_ble_win; call8 ui_hold_pill
    j       .Lxuir_done

.Lxt_ota:
    mov     a10, a5; movi a11, 15; movi a12, .Ls_ota_hdr; movi a13, .Ls_83pct; call8 ui_kv_row
    mov     a10, a5; movi a11, 0; movi a12, 28; movi a13, 128; movi a14, 12; movi a15, 1; call8 ui_stroke_round
    mov     a10, a5; movi a11, 3; movi a12, 31; movi a13, 101; movi a14, 6; movi a15, 1; call8 ui_fill_rect
    mov     a10, a5; movi a11, 45; movi a12, .Ls_39_47kb; movi a13, .Ls_omcasm; call8 ui_kv_row

.Lxt_dots:
    mov     a10, a5; mov a11, a6; mov a12, a7
    bltu    a11, a12, 1f; addi a11, a12, -1
1:  call8   ui_dots

.Lxuir_done:
    movi    a2, 1
    retw.n

.Lxuir_off:
    movi    a2, 0
    retw.n
    .size mc_ui_render, .-mc_ui_render

    .weak g_ts_ctx
    .weak g_comp_tz_sec
    .weak g_comp_ui_show_clock

/* Helper: u32 a2 / u32 a3 -> a2=quot, a3=rem (zero quou/remu!) */
    .align 4
    .type xt_ui_divmod32, @function
xt_ui_divmod32:
    entry   sp, 16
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

/* Format Companion Home clock ("--:--" while Unknown, else "HH:MM" in tz_offset).
 * a2 = dst_buf, a3 = node */
    .align 4
    .type xt_ui_fmt_home_clk, @function
xt_ui_fmt_home_clk:
    entry   sp, 32
    movi    a8, g_ts_ctx
    beqz    a8, .Lxtfc_known
    l8ui    a9, a8, 17
    bnez    a9, .Lxtfc_known
    movi    a8, '-'
    s8i     a8, a2, 0; s8i a8, a2, 1; s8i a8, a2, 3; s8i a8, a2, 4
    movi    a8, ':'; s8i a8, a2, 2
    movi    a8, 0;   s8i a8, a2, 5
    retw.n
.Lxtfc_known:
    movi    a4, 1700076480
    beqz    a3, 1f
    l32i    a8, a3, NODE_OFF_RTC_SEC
    beqz    a8, 1f; mov a4, a8
1:  mov     a10, a4
    movi    a11, 86400
    call8   xt_ui_divmod32              /* a11 = utc_day_sec */
    mov     a4, a11
    movi    a8, g_comp_tz_sec
    beqz    a8, 2f
    l32i    a8, a8, 0
    movi    a9, 86400
    add     a4, a4, a8
    bgez    a4, 3f; add a4, a4, a9
3:  blt     a4, a9, 2f; sub a4, a4, a9
2:  mov     a10, a4
    movi    a11, 3600
    call8   xt_ui_divmod32              /* a10 = hh, a11 = rem */
    mov     a5, a10
    mov     a10, a11
    movi    a11, 60
    call8   xt_ui_divmod32              /* a10 = mm */
    mov     a6, a10
    mov     a10, a5; movi a11, 10; call8 xt_ui_divmod32
    addi    a10, a10, '0'; s8i a10, a2, 0
    addi    a11, a11, '0'; s8i a11, a2, 1
    movi    a8, ':'; s8i a8, a2, 2
    mov     a10, a6; movi a11, 10; call8 xt_ui_divmod32
    addi    a10, a10, '0'; s8i a10, a2, 3
    addi    a11, a11, '0'; s8i a11, a2, 4
    movi    a8, 0; s8i a8, a2, 5
    retw.n
