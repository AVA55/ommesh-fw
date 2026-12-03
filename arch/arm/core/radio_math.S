/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Pure Integer LoRa Airtime Calculation
 * Matches meshcore::radio::RadioParams::est_airtime_ms (RadioLib formula).
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .text

/* ----------------------------------------------------------------------------
 * u32 mc_radio_airtime_ms(const RadioParams *cfg, u32 pkt_len)
 * Exact pure-integer computation using quarter-symbols and 64/32 division:
 *   time_ms = (n_sym_x4 * (1 << sf) * 250) / bw_hz
 * ---------------------------------------------------------------------------- */
    .global mc_radio_airtime_ms
    .type mc_radio_airtime_ms, %function
    .thumb_func
mc_radio_airtime_ms:
    push    {r4-r10, lr}
    /* r0 = cfg, r1 = pkt_len */
    ldr     r4, [r0, #RCFG_OFF_BW_HZ]
    cmp     r4, #0
    beq     .Lair_zero

    ldrb    r5, [r0, #RCFG_OFF_SF]
    /* Clamp SF to 5..12 */
    cmp     r5, #5
    it      lo
    movlo   r5, #5
    cmp     r5, #12
    it      hi
    movhi   r5, #12

    ldrb    r6, [r0, #RCFG_OFF_CR]
    cmp     r6, #5
    it      lo
    movlo   r6, #5
    cmp     r6, #8
    it      hi
    movhi   r6, #8

    /* preamble_len (if 0, default 32 for sf<=8 else 16) */
    ldrh    r7, [r0, #RCFG_OFF_PREAMBLE]
    cbnz    r7, .Lair_have_pre
    cmp     r5, #8
    ite     ls
    movls   r7, #32
    movhi   r7, #16
.Lair_have_pre:

    /* sym_pow = 1 << sf */
    movs    r8, #1
    lsl     r8, r8, r5

    /* LDRO: symbol_ms >= 16.0  <=>  (1 << sf) * 1000 >= 16 * bw_hz */
    movw    r2, #1000
    mul     r2, r8, r2
    lsls    r3, r4, #4              /* 16 * bw_hz */
    cmp     r2, r3
    ite     hs
    movhs   r9, #1                  /* ldro = 1 */
    movlo   r9, #0                  /* ldro = 0 */

    /* sf_divisor = ldro ? 4*(sf - 2) : 4*sf */
    sub     r2, r5, r9, lsl #1      /* sf - 2*ldro */
    lsls    r2, r2, #2              /* r2 = sf_divisor */

    /* bit_count = max(0, 8*pkt_len + 36 - 4*sf) */
    lsls    r3, r1, #3              /* 8 * pkt_len */
    adds    r3, r3, #36             /* + 16(CRC) + 20(header) */
    sub     r3, r3, r5, lsl #2      /* - 4*sf */
    cmp     r3, #0
    it      lt
    movlt   r3, #0

    /* pre_coded = ceil(bit_count / sf_divisor) = (bit_count + sf_divisor - 1) / sf_divisor */
    add     r3, r3, r2
    subs    r3, r3, #1
    udiv    r3, r3, r2              /* r3 = pre_coded */

    /* n_sym_x4 = preamble*4 + coeff1_x4 + (pre_coded * cr)*4 + coeff2_x4 */
    mul     r3, r3, r6              /* pre_coded * cr */
    add     r3, r3, r7              /* + preamble */
    lsls    r3, r3, #2              /* * 4 */

    cmp     r5, #6
    bhi     .Lair_sf7plus
    adds    r3, r3, #25             /* sf 5..6: coeff1_x4=25, coeff2_x4=0 */
    b       .Lair_mul
.Lair_sf7plus:
    adds    r3, r3, #(17 + 32)      /* sf 7..12: coeff1_x4=17, coeff2_x4=32 */

.Lair_mul:
    /* 64-bit numerator: (n_sym_x4 * (1 << sf)) * 250 */
    mul     r0, r3, r8              /* fits easily in 32-bit (max ~2700*4096 = 11M) */
    movs    r1, #250
    umull   r2, r3, r0, r1          /* r3:r2 = 64-bit numerator */

    /* 64-bit by 32-bit unsigned division: (r3:r2) / r4 -> r0 */
    movs    r0, #0                  /* quotient */
    movs    r1, #0                  /* remainder */
    movs    r9, #64
.Lair_div64:
    /* Shift (r1 : r3 : r2) left by 1 */
    lsls    r2, r2, #1
    adcs    r3, r3, r3
    adcs    r1, r1, r1
    lsls    r0, r0, #1
    cmp     r1, r4
    blo     .Lair_div_next
    subs    r1, r1, r4
    adds    r0, r0, #1
.Lair_div_next:
    subs    r9, r9, #1
    bne     .Lair_div64

    pop     {r4-r10, pc}

.Lair_zero:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_radio_airtime_ms, . - mc_radio_airtime_ms


/* ----------------------------------------------------------------------------
 * u8 mc_radio_dynamic_cr(const RadioParams *cfg, i8 snr_x4)
 * Dynamic coding rate per meshcore-rs radio.rs (dyncr):
 *   snr_threshold_x4(sf) = -10 * (clamp(sf, 5, 12) - 4)
 *   margin_x4 = (i32)snr_x4 - snr_threshold_x4
 *   margin_x4 >= 60 (15.0 dB) -> CR 5 (4/5)
 *   margin_x4 <  28 ( 7.0 dB) -> CR 8 (4/8)
 *   otherwise                 -> cfg->cr (clamped 5..8)
 * ---------------------------------------------------------------------------- */
    .global mc_radio_dynamic_cr
    .type mc_radio_dynamic_cr, %function
    .thumb_func
mc_radio_dynamic_cr:
    /* r0 = cfg, r1 = snr_x4 (i8) */
    sxtb    r1, r1                  /* sign-extend i8 snr_x4 */
    ldrb    r2, [r0, #RCFG_OFF_SF]
    cmp     r2, #5
    it      lo
    movlo   r2, #5
    cmp     r2, #12
    it      hi
    movhi   r2, #12

    /* snr_thr_x4 = -10 * (sf - 4) -> margin_x4 = snr_x4 + 10 * (sf - 4) */
    subs    r2, r2, #4
    movs    r3, #10
    mla     r1, r2, r3, r1          /* r1 = margin_x4 */

    /* DYN_CR_STRONG_MARGIN_DB = 15 dB -> 60 quarter-dB */
    cmp     r1, #60
    blt     .Ldcr_chk_weak
    movs    r0, #5
    bx      lr

.Ldcr_chk_weak:
    /* DYN_CR_WEAK_MARGIN_DB = 7 dB -> 28 quarter-dB */
    cmp     r1, #28
    bge     .Ldcr_default
    movs    r0, #8
    bx      lr

.Ldcr_default:
    ldrb    r0, [r0, #RCFG_OFF_CR]
    cmp     r0, #5
    it      lo
    movlo   r0, #5
    cmp     r0, #8
    it      hi
    movhi   r0, #8
    bx      lr
    .size mc_radio_dynamic_cr, . - mc_radio_dynamic_cr
