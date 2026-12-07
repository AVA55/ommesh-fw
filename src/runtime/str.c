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

void mc_buf_put_i32(u8 *out, u32 cap, u32 *pos, i32 v) {
    u32 uv;
    if (v < 0) {
        mc_buf_putc(out, cap, pos, '-');
        uv = (u32)(-(v + 1)) + 1u;
    } else {
        uv = (u32)v;
    }
    mc_buf_put_u32(out, cap, pos, uv);
}

void mc_buf_put_3dig(u8 *out, u32 cap, u32 *pos, u32 v) {
    u32 r1 = 0u, d2 = 0u;
    u32 d0 = mc_udivmod32(v, 100u, &r1);
    u32 d1 = mc_udivmod32(r1, 10u, &d2);
    mc_buf_putc(out, cap, pos, (u8)('0' + d0));
    mc_buf_putc(out, cap, pos, (u8)('0' + d1));
    mc_buf_putc(out, cap, pos, (u8)('0' + d2));
}

void mc_buf_put_hex_byte(u8 *out, u32 cap, u32 *pos, u8 b) {
    static const char k_hex[] = "0123456789ABCDEF";
    mc_buf_putc(out, cap, pos, (u8)k_hex[b >> 4]);
    mc_buf_putc(out, cap, pos, (u8)k_hex[b & 0x0Fu]);
}

void mc_buf_put_hex(u8 *out, u32 cap, u32 *pos, const u8 *buf, u32 len) {
    for (u32 i = 0u; i < len; i++) {
        mc_buf_put_hex_byte(out, cap, pos, buf[i]);
    }
}

i32 mc_hex_nibble(u8 c) {
    if (c >= '0' && c <= '9') return (i32)(c - '0');
    if (c >= 'A' && c <= 'F') return (i32)(c - 'A' + 10u);
    if (c >= 'a' && c <= 'f') return (i32)(c - 'a' + 10u);
    return -1;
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
