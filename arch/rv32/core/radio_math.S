/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — LoRa Radio Airtime Math (Pure Integer)
 * Implements:
 *   mc_radio_airtime_ms(const RadioParams *cfg, u32 pkt_len) -> u32 ms
 * Matches meshcore::radio::RadioParams::est_airtime_ms (RadioLib formula).
 * ============================================================================ */

.include "meshcore_consts.inc"

/* ----------------------------------------------------------------------------
 * u32 mc_radio_airtime_ms(const RadioParams *cfg, u32 pkt_len)
 *   a0 = cfg, a1 = pkt_len
 *   Returns estimated airtime in milliseconds.
 * ---------------------------------------------------------------------------- */
.section .text.mc_radio_airtime_ms, "ax", @progbits
.balign 4
.globl mc_radio_airtime_ms
.type mc_radio_airtime_ms, @function
mc_radio_airtime_ms:
    beqz    a0, .Lair_zero
    lw      t0, RCFG_OFF_BW_HZ(a0)      /* t0 = bw_hz */
    beqz    t0, .Lair_zero
    lbu     t1, RCFG_OFF_SF(a0)         /* t1 = sf (5..12) */
    lbu     t2, RCFG_OFF_CR(a0)         /* t2 = cr (5..8) */
    lhu     t3, RCFG_OFF_PREAMBLE(a0)   /* t3 = preamble_len */

    /* Clamp sf to [5, 12] and cr to [5, 8] */
    li      t4, 5
    bgeu    t1, t4, .Lsf_lo_ok
    mv      t1, t4
.Lsf_lo_ok:
    li      t4, 12
    bleu    t1, t4, .Lsf_hi_ok
    mv      t1, t4
.Lsf_hi_ok:
    li      t4, 5
    bgeu    t2, t4, .Lcr_lo_ok
    mv      t2, t4
.Lcr_lo_ok:
    li      t4, 8
    bleu    t2, t4, .Lcr_hi_ok
    mv      t2, t4
.Lcr_hi_ok:

    /* Default preamble_len if 0: 32 if sf <= 8 else 16 */
    bnez    t3, .Lpre_ok
    li      t4, 8
    li      t3, 32
    bleu    t1, t4, .Lpre_ok
    li      t3, 16
.Lpre_ok:

    /* t4 = 1 << sf */
    li      t4, 1
    sll     t4, t4, t1

    /* ldro = ((1 << sf) * 1000 >= 16 * bw_hz) <=> ((1 << sf) * 125 >= 2 * bw_hz) */
    li      t5, 125
    mul     t5, t4, t5
    slli    t6, t0, 1                   /* 2 * bw_hz */
    sltu    t6, t5, t6                  /* t6 = 1 if NOT ldro, 0 if ldro */
    xori    t6, t6, 1                   /* t6 = ldro (1 or 0) */

    /* sf_divisor = ldro ? 4*(sf - 2) : 4*sf */
    mv      a2, t1
    beqz    t6, .Lno_ldro
    addi    a2, a2, -2
.Lno_ldro:
    slli    a2, a2, 2                   /* a2 = sf_divisor */

    /* bit_count = max(0, 8*pkt_len + 36 - 4*sf) */
    slli    a3, a1, 3
    addi    a3, a3, 36
    slli    t5, t1, 2
    sub     a3, a3, t5
    bgez    a3, .Lbits_pos
    li      a3, 0
.Lbits_pos:

    /* pre_coded = (bit_count + sf_divisor - 1) / sf_divisor */
    add     a3, a3, a2
    addi    a3, a3, -1
    divu    a3, a3, a2                  /* a3 = pre_coded */

    /* coeff1_x4 + coeff2_x4:
     *   sf == 5 or 6: 25 + 0 = 25
     *   sf >= 7:      17 + 32 = 49
     */
    li      t5, 6
    li      a4, 25
    bleu    t1, t5, .Lcoeff_ok
    li      a4, 49
.Lcoeff_ok:

    /* n_symbols_x4 = preamble_len*4 + coeff_sum + pre_coded*cr*4 */
    mul     t5, a3, t2
    slli    t5, t5, 2
    slli    t3, t3, 2
    add     t3, t3, a4
    add     t3, t3, t5                  /* t3 = n_symbols_x4 */

    /* 64-bit numerator = (1 << sf) * n_symbols_x4 * 250
     *   Note: (1 << sf) <= 4096, 250*(1<<sf) <= 1,024,000 (fits in u32!)
     *   So num64 = (250 * (1<<sf)) * n_symbols_x4 -> mul + mulhu!
     */
    li      t5, 250
    mul     t5, t4, t5                  /* t5 = 250 * (1 << sf) */
    mul     a4, t5, t3                  /* a4 = num_lo */
    mulhu   a5, t5, t3                  /* a5 = num_hi */

    /* Divide 64-bit (a5:a4) by 32-bit bw_hz (t0) -> quotient in a0 */
    beqz    a5, .Ldiv_fast32

    /* Shift-subtract 64/32 division (64 iterations) */
    li      a0, 0                       /* quotient */
    li      a6, 0                       /* remainder */
    li      t6, 64
.Ldiv64_loop:
    /* Shift (a6 : a5 : a4) left by 1 */
    srli    t1, a5, 31
    slli    a6, a6, 1
    or      a6, a6, t1
    srli    t2, a4, 31
    slli    a5, a5, 1
    or      a5, a5, t2
    slli    a4, a4, 1
    slli    a0, a0, 1
    bltu    a6, t0, .Ldiv64_next
    sub     a6, a6, t0
    ori     a0, a0, 1
.Ldiv64_next:
    addi    t6, t6, -1
    bnez    t6, .Ldiv64_loop
    ret

.Ldiv_fast32:
    divu    a0, a4, t0
    ret

.Lair_zero:
    li      a0, 0
    ret
.size mc_radio_airtime_ms, .-mc_radio_airtime_ms

/* ----------------------------------------------------------------------------
 * u8 mc_radio_dynamic_cr(const RadioParams *cfg, i8 snr_x4)
 *   a0 = cfg, a1 = snr_x4 (SNR * 4 in quarter-dB, signed)
 *   Matches meshcore::radio::RadioParams::dynamic_cr (dyncr):
 *     SF5..12 demod floor (x4): -10, -20, -30, -40, -50, -60, -70, -80
 *     margin_x4 = snr_x4 - thr_x4
 *     margin_x4 >= 60 (15.0 dB) -> 5 (CR 4/5)
 *     margin_x4 <  28 ( 7.0 dB) -> 8 (CR 4/8)
 *     otherwise                 -> cfg->cr (clamped 5..8)
 * ---------------------------------------------------------------------------- */
.section .text.mc_radio_dynamic_cr, "ax", @progbits
.balign 4
.globl mc_radio_dynamic_cr
.type mc_radio_dynamic_cr, @function
mc_radio_dynamic_cr:
    beqz    a0, .Ldcr_default
    lbu     t0, RCFG_OFF_SF(a0)
    lbu     t1, RCFG_OFF_CR(a0)

    /* Clamp sf to [5, 12] and cr to [5, 8] */
    li      t2, 5
    bgeu    t0, t2, .Ldcr_sf_lo
    mv      t0, t2
.Ldcr_sf_lo:
    li      t2, 12
    bleu    t0, t2, .Ldcr_sf_hi
    mv      t0, t2
.Ldcr_sf_hi:
    li      t2, 5
    bgeu    t1, t2, .Ldcr_cr_lo
    mv      t1, t2
.Ldcr_cr_lo:
    li      t2, 8
    bleu    t1, t2, .Ldcr_cr_hi
    mv      t1, t2
.Ldcr_cr_hi:

    /* Sign-extend snr_x4 from 8 bits */
    slli    t3, a1, 24
    srai    t3, t3, 24                  /* t3 = (i32)(i8)snr_x4 */

    /* thr_x4 = -10 * (sf - 4) -> margin_x4 = snr_x4 + 10 * (sf - 4) */
    addi    t0, t0, -4                  /* 1..8 */
    li      t2, 10
    mul     t0, t0, t2                  /* 10..80 */
    add     t4, t3, t0                  /* t4 = margin_x4 */

    li      t2, 60                      /* DYN_CR_STRONG_MARGIN_DB (15.0) * 4 */
    bge     t4, t2, .Ldcr_strong
    li      t2, 28                      /* DYN_CR_WEAK_MARGIN_DB (7.0) * 4 */
    blt     t4, t2, .Ldcr_weak
    mv      a0, t1                      /* keep configured CR */
    ret
.Ldcr_strong:
    li      a0, 5
    ret
.Ldcr_weak:
    li      a0, 8
    ret
.Ldcr_default:
    li      a0, 5
    ret
.size mc_radio_dynamic_cr, .-mc_radio_dynamic_cr
