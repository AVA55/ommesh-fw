/* ============================================================================
 * MeshCore Core — Pure Integer LoRa Airtime & Dynamic Coding Rate
 * Matches meshcore::radio::RadioParams::{est_airtime_ms, dynamic_cr}.
 * ============================================================================ */
#include "mc_core.h"

static inline u32 clamp_u32(u32 v, u32 lo, u32 hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

u32 mc_radio_airtime_ms(const RadioParams *cfg, u32 pkt_len) {
    if (!cfg || cfg->bw_hz == 0u) {
        return 0u;
    }

    u32 bw_hz = cfg->bw_hz;
    u32 sf = clamp_u32(cfg->sf, 5u, 12u);
    u32 cr = clamp_u32(cfg->cr, 5u, 8u);
    u32 preamble = cfg->preamble_len;
    if (preamble == 0u) {
        preamble = (sf <= 8u) ? 32u : 16u;
    }

    /* LDRO: symbol_ms >= 16.0  <=>  (1000 << sf) >= 16 * bw_hz */
    u32 ldro = ((1000u << sf) >= (bw_hz << 4)) ? 1u : 0u;

    /* sf_divisor = 4 * (sf - 2 * ldro) */
    u32 sf_div = (sf - (ldro << 1)) << 2;

    /* bit_count = max(0, 8 * pkt_len + 36 - 4 * sf) */
    i32 bits_i = (i32)(pkt_len << 3) + 36 - (i32)(sf << 2);
    u32 bit_count = (bits_i > 0) ? (u32)bits_i : 0u;

    /* pre_coded = ceil(bit_count / sf_div) */
    u32 pre_coded = mc_udiv32(bit_count + sf_div - 1u, sf_div);

    /* n_sym_x4 = 4 * preamble + 4 * pre_coded * cr + (sf <= 6 ? 25 : 49) */
    u32 n_sym_x4 = ((preamble + pre_coded * cr) << 2) + ((sf <= 6u) ? 25u : 49u);

    /* 64-bit numerator: ((n_sym_x4 * 250) << sf) / bw_hz */
    u32 val = n_sym_x4 * 250u;
    u32 hi = val >> (32u - sf);
    u32 lo = val << sf;
    return mc_udiv64_32(hi, lo, bw_hz);
}

u8 mc_radio_dynamic_cr(const RadioParams *cfg, i8 snr_x4) {
    if (!cfg) {
        return 5u;
    }

    u32 sf = clamp_u32(cfg->sf, 5u, 12u);
    u32 cr = clamp_u32(cfg->cr, 5u, 8u);

    /* floor_x4 = -10 * (sf - 4)  =>  margin_x4 = snr_x4 + 10 * (sf - 4) */
    i32 margin_x4 = (i32)snr_x4 + (i32)((sf - 4u) * 10u);

    if (margin_x4 >= 60) {
        return 5u;  /* >= +15.0 dB margin -> CR 4/5 */
    }
    if (margin_x4 < 28) {
        return 8u;  /* < +7.0 dB margin   -> CR 4/8 */
    }
    return (u8)cr;
}
