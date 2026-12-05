/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Coherent GPS NMEA Parser (FIX #48)
 * Split from arch/rv32/proto/sensors_gps_ui.S for modular navigation.
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"
#include "ui_consts.inc"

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


.section .rodata.gps_nmea, "a", @progbits
.align 2
.Lmonth_starts:
    .word 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365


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
    call    mc_sgu_div64_s                   /* a0 = deg */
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
    /* v1.19 (#3972): GpsGuard — reject GPS dates before 2020 (yy < 20) */
    li      t3, 20
    bltu    t4, t3, .Lgru_err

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
    sw      zero, GPS_UTC_EPOCH(s0)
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
