/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Coherent GPS NMEA Parser (FIX #48)
 * Split from arch/arm/proto/sensors_gps_ui.S for modular navigation.
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .fpu fpv4-sp-d16
    .thumb

    .include "meshcore_consts.inc"
#include "ui_consts.inc"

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

    .text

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
    /* v1.19 (#3972): GpsGuard — reject GPS dates before 2020 (yy < 20) */
    cmp     r0, #20
    blo     .Lrmc_clear_utc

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
