/* ============================================================================
 * MeshCore Freestanding C Runtime — Shared Compact String & Buffer Helpers
 * Deduplicates bounded CLI writers & string matchers across all subsystems.
 * ============================================================================ */
#include "mc_types.h"

void mc_buf_putc(u8 *out, u32 cap, u32 *pos, u8 ch) {
    if (*pos < cap) {
        out[(*pos)++] = ch;
    }
}

void mc_buf_puts(u8 *out, u32 cap, u32 *pos, const char *s) {
    while (*s && *pos < cap) {
        out[(*pos)++] = (u8)*s++;
    }
}

void mc_buf_put_u32(u8 *out, u32 cap, u32 *pos, u32 v) {
    u8 tmp[12];
    u32 n = 0u;
    do {
        u32 rem = 0u;
        v = mc_udivmod32(v, 10u, &rem);
        tmp[n++] = (u8)('0' + rem);
    } while (v != 0u);
    while (n > 0u) {
        mc_buf_putc(out, cap, pos, tmp[--n]);
    }
}

bool mc_str_eq(const u8 *buf, u32 len, const char *lit) {
    u32 i = 0u;
    while (lit[i] != '\0') {
        if (i >= len || buf[i] != (u8)lit[i]) {
            return false;
        }
        i++;
    }
    return i == len;
}

u32 mc_str_starts(const u8 *buf, u32 len, const char *prefix) {
    u32 i = 0u;
    while (prefix[i] != '\0') {
        if (i >= len || buf[i] != (u8)prefix[i]) {
            return 0u;
        }
        i++;
    }
    return i;
}
