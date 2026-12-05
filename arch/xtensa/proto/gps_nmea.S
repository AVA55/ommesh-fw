/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Coherent GPS NMEA Parser (FIX #48)
 * Split from arch/xtensa/proto/sensors_gps_ui.S for modular navigation.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"
#include "ui_consts.inc"

/* DS3231 / calendar constants */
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


    .text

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
    /* v1.19 (#3972): GpsGuard — reject GPS dates before 2020 (yy < 20) */
    movi    a8, 20
    bltu    a10, a8, .Lrmc_utc_clear
    /* a10 = yy (20..99) */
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
