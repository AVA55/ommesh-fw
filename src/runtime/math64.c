/* ============================================================================
 * MeshCore Freestanding C Runtime — Safe 32/64-bit Math & Calendar Helpers
 * Zero libgcc dependencies; zero muluh/mulsh/quou/remu on Xtensa dc232b.
 * ============================================================================ */
#include "mc_types.h"
#include "mc_consts.h"

i32 mc_sdiv32(i32 num, i32 den) {
    if (den == 0) return 0;
    int neg = 0;
    u32 un, ud;
    if (num < 0) { neg ^= 1; un = (u32)(-(i64)num); } else { un = (u32)num; }
    if (den < 0) { neg ^= 1; ud = (u32)(-(i64)den); } else { ud = (u32)den; }
    u32 q = mc_udiv32(un, ud);
    return neg ? -(i32)q : (i32)q;
}

static u64 u32_mul_u64(u32 a, u32 b) {
    u32 a0 = a & 0xFFFFu, a1 = a >> 16;
    u32 b0 = b & 0xFFFFu, b1 = b >> 16;
    u32 p0 = a0 * b0;
    u32 p1 = a0 * b1;
    u32 p2 = a1 * b0;
    u32 p3 = a1 * b1;
    u32 mid = (p0 >> 16) + (p1 & 0xFFFFu) + (p2 & 0xFFFFu);
    u32 lo = (p0 & 0xFFFFu) | (mid << 16);
    u32 hi = p3 + (p1 >> 16) + (p2 >> 16) + (mid >> 16);
    return ((u64)hi << 32) | (u64)lo;
}

u64 mc_u64_mul(u64 a, u64 b) {
    u32 a_lo = (u32)a, a_hi = (u32)(a >> 32);
    u32 b_lo = (u32)b, b_hi = (u32)(b >> 32);
    u64 p = u32_mul_u64(a_lo, b_lo);
    u32 hi = (u32)(p >> 32) + a_lo * b_hi + a_hi * b_lo;
    return ((u64)hi << 32) | (u64)(u32)p;
}

u64 mc_u64_div(u64 num, u64 den) {
    if (den == 0u) return 0u;
    u64 rem = 0u, q = 0u;
    for (u32 i = 0; i < 64u; i++) {
        rem = (rem << 1) | (num >> 63);
        num <<= 1;
        q <<= 1;
        if (rem >= den) {
            rem -= den;
            q |= 1u;
        }
    }
    return q;
}

#if defined(ARCH_ARM)
extern u64 _u64_div(u64 num, u64 den) __attribute__((alias("mc_u64_div")));
#endif

i64 mc_s64_div(i64 num, i64 den) {
    if (den == 0) return 0;
    int neg = 0;
    u64 un, ud;
    if (num < 0) { neg ^= 1; un = (u64)(-(num + 1)) + 1u; } else { un = (u64)num; }
    if (den < 0) { neg ^= 1; ud = (u64)(-(den + 1)) + 1u; } else { ud = (u64)den; }
    u64 q = mc_u64_div(un, ud);
    return neg ? -(i64)q : (i64)q;
}

u32 mc_ymd_to_epoch(u32 yy, u32 mon, u32 day, u32 hr, u32 min, u32 sec) {
    static const u16 k_month_starts[13] = {
        0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365
    };
    if (yy > 99u || mon < 1u || mon > 12u || day < 1u || hr > 23u || min > 59u || sec > 59u) {
        return 0u;
    }
    u32 leap = ((yy & 3u) == 0u) ? 1u : 0u;
    u32 mlen = (u32)(k_month_starts[mon] - k_month_starts[mon - 1u]) + ((mon == 2u) ? leap : 0u);
    if (day > mlen) return 0u;
    u32 days = yy * 365u + ((yy + 3u) >> 2) + (u32)k_month_starts[mon - 1u]
             + ((leap && mon > 2u) ? 1u : 0u) + (day - 1u);
    return EPOCH_2000 + days * 86400u + hr * 3600u + min * 60u + sec;
}
