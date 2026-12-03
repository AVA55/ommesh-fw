/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Integer Division & LoRa Airtime Math
 * Windowed ABI, dc232b + ESP32-S3 compatible (NO quou/remu/muluh/mulsh!).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .text

/* ----------------------------------------------------------------------------
 * (u32 quot, u32 rem) xt_udiv32(u32 num, u32 den)
 *   a2 = num, a3 = den
 *   Returns quotient in a2, remainder in a3. (Returns 0, 0 if den == 0.)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global xt_udiv32
    .type xt_udiv32, @function
xt_udiv32:
    entry   sp, 16

    beqz    a3, .Ludiv32_zero
    movi    a4, 0                   /* quot */
    movi    a5, 0                   /* rem */
    movi    a6, 32

.Ludiv32_loop:
    extui   a8, a5, 31, 1           /* carry out of rem << 1 */
    extui   a7, a2, 31, 1           /* MSB of num */
    slli    a2, a2, 1
    slli    a5, a5, 1
    or      a5, a5, a7
    slli    a4, a4, 1
    bnez    a8, .Ludiv32_sub
    bltu    a5, a3, .Ludiv32_next
.Ludiv32_sub:
    sub     a5, a5, a3
    addi    a4, a4, 1
.Ludiv32_next:
    addi    a6, a6, -1
    bnez    a6, .Ludiv32_loop

    mov     a2, a4
    mov     a3, a5
    retw.n

.Ludiv32_zero:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size xt_udiv32, .-xt_udiv32


/* ----------------------------------------------------------------------------
 * (u32 quot, u32 rem) xt_udiv64_32(u32 hi, u32 lo, u32 den)
 *   a2 = hi, a3 = lo, a4 = den
 *   Returns low 32 bits of quotient in a2, remainder in a3.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global xt_udiv64_32
    .type xt_udiv64_32, @function
xt_udiv64_32:
    entry   sp, 16

    beqz    a4, .Ludiv64_zero
    movi    a5, 0                   /* quot */
    movi    a6, 0                   /* rem */
    movi    a7, 64

.Ludiv64_loop:
    extui   a8, a6, 31, 1           /* carry out of rem << 1 */
    extui   a9, a2, 31, 1           /* MSB of hi */
    extui   a10, a3, 31, 1          /* MSB of lo */
    slli    a2, a2, 1
    or      a2, a2, a10
    slli    a3, a3, 1
    slli    a6, a6, 1
    or      a6, a6, a9
    slli    a5, a5, 1
    bnez    a8, .Ludiv64_sub
    bltu    a6, a4, .Ludiv64_next
.Ludiv64_sub:
    sub     a6, a6, a4
    addi    a5, a5, 1
.Ludiv64_next:
    addi    a7, a7, -1
    bnez    a7, .Ludiv64_loop

    mov     a2, a5
    mov     a3, a6
    retw.n

.Ludiv64_zero:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size xt_udiv64_32, .-xt_udiv64_32


/* ----------------------------------------------------------------------------
 * u32 mc_radio_airtime_ms(const RadioParams *cfg, u32 pkt_len)
 *   a2 = cfg, a3 = pkt_len
 *   Pure integer port of meshcore::radio::RadioParams::est_airtime_ms:
 *     ldro       = ((1000 << sf) >= 16 * bw_hz)
 *     sf_div     = 4 * (sf - 2*ldro)
 *     bit_count  = max(0, 8*pkt_len + 36 - 4*sf)
 *     pre_coded  = ceil(bit_count / sf_div)
 *     n_syms_x4  = 4*preamble + (sf<=6 ? 25 : 49) + 4*pre_coded*cr
 *     airtime_ms = ((n_syms_x4 * 250) << sf) / bw_hz
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_radio_airtime_ms
    .type mc_radio_airtime_ms, @function
mc_radio_airtime_ms:
    entry   sp, 32

    l32i    a8, a2, RCFG_OFF_BW_HZ
    beqz    a8, .Lair_zero

    l8ui    a4, a2, RCFG_OFF_SF
    movi    a9, 5
    bgeu    a4, a9, .Lair_sf_lo_ok
    mov     a4, a9
.Lair_sf_lo_ok:
    movi    a9, 12
    bgeu    a9, a4, .Lair_sf_ok
    mov     a4, a9
.Lair_sf_ok:

    l8ui    a5, a2, RCFG_OFF_CR
    movi    a9, 5
    bgeu    a5, a9, .Lair_cr_lo_ok
    mov     a5, a9
.Lair_cr_lo_ok:
    movi    a9, 8
    bgeu    a9, a5, .Lair_cr_ok
    mov     a5, a9
.Lair_cr_ok:

    l16ui   a6, a2, RCFG_OFF_PREAMBLE
    bnez    a6, .Lair_pre_ok
    movi    a6, 32
    movi    a9, 8
    bgeu    a9, a4, .Lair_pre_ok
    movi    a6, 16
.Lair_pre_ok:

    mov     a2, a8                  /* a2 = bw_hz (preserved across call8) */

    /* LDRO: (1000 << sf) >= (bw_hz << 4) */
    movi    a8, 1000
    ssl     a4
    sll     a8, a8
    slli    a9, a2, 4
    movi    a7, 0
    bltu    a8, a9, .Lair_ldro_done
    movi    a7, 1
.Lair_ldro_done:

    /* sf_divisor = 4 * (sf - 2*ldro) */
    mov     a8, a4
    beqz    a7, .Lair_sf_div
    addi    a8, a8, -2
.Lair_sf_div:
    slli    a8, a8, 2               /* a8 = sf_divisor */

    /* bit_count = max(0, 8*pkt_len + 36 - 4*sf) */
    slli    a9, a3, 3
    addi    a9, a9, 36
    slli    a10, a4, 2
    sub     a9, a9, a10
    bgez    a9, .Lair_bits_pos
    movi    a9, 0
.Lair_bits_pos:

    /* pre_coded = (bit_count + sf_divisor - 1) / sf_divisor */
    add     a10, a9, a8
    addi    a10, a10, -1
    mov     a11, a8
    call8   xt_udiv32
    /* a10 = pre_coded */

    /* n_syms_x4 = 4*preamble + 4*pre_coded*cr + (sf<=6 ? 25 : 49) */
    mull    a10, a10, a5
    slli    a10, a10, 2
    slli    a8, a6, 2
    add     a10, a10, a8
    movi    a8, 6
    bltu    a8, a4, .Lair_sf7
    addi    a10, a10, 25
    j       .Lair_calc_ms
.Lair_sf7:
    addi    a10, a10, 49

.Lair_calc_ms:
    /* ((n_syms_x4 * 250) << sf) / bw_hz via 64/32 division */
    movi    a8, 250
    mull    a8, a10, a8             /* val = n_syms_x4 * 250 */
    ssl     a4
    sll     a11, a8                 /* lo = val << sf */
    movi    a9, 32
    sub     a9, a9, a4
    ssr     a9
    srl     a10, a8                 /* hi = val >> (32 - sf) */
    mov     a12, a2                 /* den = bw_hz */
    call8   xt_udiv64_32

    mov     a2, a10
    retw.n

.Lair_zero:
    movi    a2, 0
    retw.n
    .size mc_radio_airtime_ms, .-mc_radio_airtime_ms


/* ----------------------------------------------------------------------------
 * u8 mc_radio_dynamic_cr(const RadioParams *cfg, i8 snr_x4)
 *   a2 = cfg, a3 = snr_x4 (SNR * 4, signed 8-bit)
 *   Link margins above SF demodulation floor (meshcore::radio::dynamic_cr):
 *     SF 5..12 floor*4 = -10 * (clamp(sf, 5, 12) - 4)  [-10 .. -80]
 *     margin_x4 = snr_x4 - floor_x4
 *     margin_x4 >= 60 (+15.0 dB) -> CR 5 (4/5)
 *     margin_x4 <  28 (+7.0 dB)  -> CR 8 (4/8)
 *     otherwise                  -> cfg->cr (clamped 5..8)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_radio_dynamic_cr
    .type mc_radio_dynamic_cr, @function
mc_radio_dynamic_cr:
    entry   sp, 16

    /* Clamp sf to 5..12 */
    l8ui    a4, a2, RCFG_OFF_SF
    movi    a8, 5
    bgeu    a4, a8, .Ldcr_sf_lo
    mov     a4, a8
.Ldcr_sf_lo:
    movi    a8, 12
    bgeu    a8, a4, .Ldcr_sf_ok
    mov     a4, a8
.Ldcr_sf_ok:

    /* Clamp default cr to 5..8 */
    l8ui    a5, a2, RCFG_OFF_CR
    movi    a8, 5
    bgeu    a5, a8, .Ldcr_cr_lo
    mov     a5, a8
.Ldcr_cr_lo:
    movi    a8, 8
    bgeu    a8, a5, .Ldcr_cr_ok
    mov     a5, a8
.Ldcr_cr_ok:

    /* Sign-extend snr_x4 (i8) */
    slli    a3, a3, 24
    srai    a3, a3, 24

    /* floor_x4 = -10 * (sf - 4) -> margin_x4 = snr_x4 + 10 * (sf - 4) */
    addi    a8, a4, -4
    movi    a9, 10
    mull    a8, a8, a9              /* +10 * (sf - 4) = -floor_x4 */
    add     a6, a3, a8              /* a6 = margin_x4 */

    movi    a8, 60                  /* DYN_CR_STRONG_MARGIN_DB * 4 = 15 * 4 */
    blt     a6, a8, .Ldcr_chk_weak
    movi    a2, 5
    retw.n

.Ldcr_chk_weak:
    movi    a8, 28                  /* DYN_CR_WEAK_MARGIN_DB * 4 = 7 * 4 */
    bge     a6, a8, .Ldcr_keep
    movi    a2, 8
    retw.n

.Ldcr_keep:
    mov     a2, a5
    retw.n
    .size mc_radio_dynamic_cr, .-mc_radio_dynamic_cr
