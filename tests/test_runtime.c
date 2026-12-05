/* ============================================================================
 * Freestanding C Test Runtime (zero libc/libgcc, Xtensa-dc232b safe)
 * ============================================================================ */
#include "test_harness.h"

void *memcpy(void *dst, const void *src, size_t n) {
    u8 *d = (u8 *)dst;
    const u8 *s = (const u8 *)src;
    for (size_t i = 0; i < n; i++) d[i] = s[i];
    return dst;
}

void *memset(void *dst, int v, size_t n) {
    u8 *d = (u8 *)dst;
    for (size_t i = 0; i < n; i++) d[i] = (u8)v;
    return dst;
}

void *memmove(void *dst, const void *src, size_t n) {
    u8 *d = (u8 *)dst;
    const u8 *s = (const u8 *)src;
    if (d < s) {
        for (size_t i = 0; i < n; i++) d[i] = s[i];
    } else if (d > s) {
        for (size_t i = n; i > 0; i--) d[i - 1] = s[i - 1];
    }
    return dst;
}

int memcmp(const void *a, const void *b, size_t n) {
    const u8 *pa = (const u8 *)a;
    const u8 *pb = (const u8 *)b;
    for (size_t i = 0; i < n; i++) {
        if (pa[i] != pb[i]) return (int)pa[i] - (int)pb[i];
    }
    return 0;
}

size_t strlen(const char *s) {
    size_t n = 0;
    while (s[n]) n++;
    return n;
}

char *strcpy(char *dst, const char *src) {
    char *d = dst;
    while ((*d++ = *src++) != 0) {}
    return dst;
}

u32 t_udivmod(u32 num, u32 den, u32 *rem_out) {
    u32 q = 0, r = 0;
    if (den == 0) { if (rem_out) *rem_out = 0; return 0; }
    for (int i = 31; i >= 0; i--) {
        r = (r << 1) | ((num >> i) & 1u);
        if (r >= den) {
            r -= den;
            q |= (1u << i);
        }
    }
    if (rem_out) *rem_out = r;
    return q;
}

int t_memfind(const u8 *hay, u32 hlen, const void *needle, u32 nlen) {
    const u8 *nd = (const u8 *)needle;
    if (nlen == 0) return 0;
    if (nlen > hlen) return -1;
    for (u32 i = 0; i <= hlen - nlen; i++) {
        if (memcmp(hay + i, nd, nlen) == 0) return (int)i;
    }
    return -1;
}

int t_strfind(const char *hay, u32 hlen, const char *needle) {
    return t_memfind((const u8 *)hay, hlen, needle, (u32)strlen(needle));
}

u32 t_fnv1a(const u8 *buf, u32 len) {
    u32 h = 0x811C9DC5u;
    for (u32 i = 0; i < len; i++) {
        h ^= buf[i];
        h *= 16777619u;
    }
    return h;
}

u32 t_popcount_buf(const u8 *buf, u32 len) {
    u32 cnt = 0;
    for (u32 i = 0; i < len; i++) {
        u8 b = buf[i];
        while (b) { b &= (u8)(b - 1); cnt++; }
    }
    return cnt;
}

void t_puts(const char *s) {
    sys_write(s, (u32)strlen(s));
}

void t_put_u32(u32 v) {
    char buf[12];
    int i = 0;
    if (v == 0) { t_puts("0"); return; }
    while (v > 0) {
        u32 rem = 0;
        v = t_udivmod(v, 10, &rem);
        buf[i++] = (char)('0' + rem);
    }
    while (i > 0) {
        char c = buf[--i];
        sys_write(&c, 1);
    }
}

void t_put_hex32(u32 v) {
    static const char hex[] = "0123456789abcdef";
    char buf[10];
    buf[0] = '0'; buf[1] = 'x';
    for (int i = 0; i < 8; i++) {
        buf[2 + i] = hex[(v >> (28 - 4 * i)) & 0xFu];
    }
    sys_write(buf, 10);
}

void t_pass(const char *name) {
    t_puts("[PASS] ");
    t_puts(name);
    t_puts("\n");
}

void t_fail(const char *name, const char *detail, u32 got, u32 exp) {
    t_puts("[FAIL] ");
    t_puts(name);
    t_puts(" (");
    t_puts(detail);
    t_puts(") got=");
    t_put_hex32(got);
    t_puts(" exp=");
    t_put_hex32(exp);
    t_puts("\n");
    sys_exit(1);
}

/* libgcc helper emitted by GCC -Os on Xtensa when optimizing rd_be32/wr_be32.
 * Use volatile intermediates so GCC does not optimize the body back into a
 * self-recursive call to __bswapsi2! */
u32 __bswapsi2(u32 x) {
    volatile u32 b0 = (x & 0x000000FFu) << 24;
    volatile u32 b1 = (x & 0x0000FF00u) << 8;
    volatile u32 b2 = (x & 0x00FF0000u) >> 8;
    volatile u32 b3 = (x & 0xFF000000u) >> 24;
    return b0 | b1 | b2 | b3;
}

#ifdef ARCH_ARM
/* ARM EABI memory helpers emitted by older LLVM/Clang (e.g. clang-18 on
 * Ubuntu 24.04) for struct copies and zero-init in freestanding C tests.
 * Note: __aeabi_memset takes (dest, n, c) — count and value are swapped vs memset! */
void __aeabi_memcpy(void *dst, const void *src, size_t n) {
    volatile u8 *d = (volatile u8 *)dst;
    const u8 *s = (const u8 *)src;
    for (size_t i = 0; i < n; i++) d[i] = s[i];
}
void __aeabi_memcpy4(void *dst, const void *src, size_t n) { __aeabi_memcpy(dst, src, n); }
void __aeabi_memcpy8(void *dst, const void *src, size_t n) { __aeabi_memcpy(dst, src, n); }

void __aeabi_memmove(void *dst, const void *src, size_t n) {
    volatile u8 *d = (volatile u8 *)dst;
    const u8 *s = (const u8 *)src;
    if ((const u8 *)dst < s) {
        for (size_t i = 0; i < n; i++) d[i] = s[i];
    } else if ((const u8 *)dst > s) {
        for (size_t i = n; i > 0; i--) d[i - 1] = s[i - 1];
    }
}
void __aeabi_memmove4(void *dst, const void *src, size_t n) { __aeabi_memmove(dst, src, n); }
void __aeabi_memmove8(void *dst, const void *src, size_t n) { __aeabi_memmove(dst, src, n); }

void __aeabi_memset(void *dst, size_t n, int c) {
    volatile u8 *d = (volatile u8 *)dst;
    for (size_t i = 0; i < n; i++) d[i] = (u8)c;
}
void __aeabi_memset4(void *dst, size_t n, int c) { __aeabi_memset(dst, n, c); }
void __aeabi_memset8(void *dst, size_t n, int c) { __aeabi_memset(dst, n, c); }

void __aeabi_memclr(void *dst, size_t n) { __aeabi_memset(dst, n, 0); }
void __aeabi_memclr4(void *dst, size_t n) { __aeabi_memset(dst, n, 0); }
void __aeabi_memclr8(void *dst, size_t n) { __aeabi_memset(dst, n, 0); }
#endif
