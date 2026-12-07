/* ============================================================================
 * MeshCore Freestanding C Runtime — Minimal Memory Primitives
 * Weak symbols so QEMU test suites (tests/test_runtime.c) link cleanly while
 * board firmware has zero libc/newlib/libgcc dependencies.
 * ============================================================================ */
#include "mc_types.h"

__attribute__((weak))
void *memcpy(void *dst, const void *src, size_t n) {
    u8 *d = (u8 *)dst;
    const u8 *s = (const u8 *)src;
    while (n--) {
        *d++ = *s++;
    }
    return dst;
}

__attribute__((weak))
void *memset(void *dst, int v, size_t n) {
    u8 *d = (u8 *)dst;
    u8 b = (u8)v;
    while (n--) {
        *d++ = b;
    }
    return dst;
}

__attribute__((weak))
void *memmove(void *dst, const void *src, size_t n) {
    u8 *d = (u8 *)dst;
    const u8 *s = (const u8 *)src;
    if (d < s) {
        while (n--) {
            *d++ = *s++;
        }
    } else if (d > s) {
        d += n;
        s += n;
        while (n--) {
            *--d = *--s;
        }
    }
    return dst;
}

__attribute__((weak))
int memcmp(const void *a, const void *b, size_t n) {
    const u8 *pa = (const u8 *)a;
    const u8 *pb = (const u8 *)b;
    while (n--) {
        if (*pa != *pb) {
            return (int)*pa - (int)*pb;
        }
        pa++;
        pb++;
    }
    return 0;
}

__attribute__((weak))
u32 __bswapsi2(u32 x) {
    u32 b0 = (x & 0x000000FFu) << 24;
    u32 b1 = (x & 0x0000FF00u) << 8;
    u32 b2 = (x & 0x00FF0000u) >> 8;
    u32 b3 = (x & 0xFF000000u) >> 24;
    __asm__("" : "+r"(b0));
    return b0 | b1 | b2 | b3;
}

#if defined(ARCH_ARM)
__attribute__((weak)) void __aeabi_memcpy(void *d, const void *s, size_t n)  { memcpy(d, s, n); }
__attribute__((weak)) void __aeabi_memcpy4(void *d, const void *s, size_t n) { memcpy(d, s, n); }
__attribute__((weak)) void __aeabi_memcpy8(void *d, const void *s, size_t n) { memcpy(d, s, n); }
__attribute__((weak)) void __aeabi_memmove(void *d, const void *s, size_t n)  { memmove(d, s, n); }
__attribute__((weak)) void __aeabi_memmove4(void *d, const void *s, size_t n) { memmove(d, s, n); }
__attribute__((weak)) void __aeabi_memmove8(void *d, const void *s, size_t n) { memmove(d, s, n); }
__attribute__((weak)) void __aeabi_memset(void *d, size_t n, int c)  { memset(d, c, n); }
__attribute__((weak)) void __aeabi_memset4(void *d, size_t n, int c) { memset(d, c, n); }
__attribute__((weak)) void __aeabi_memset8(void *d, size_t n, int c) { memset(d, c, n); }
__attribute__((weak)) void __aeabi_memclr(void *d, size_t n)  { memset(d, 0, n); }
__attribute__((weak)) void __aeabi_memclr4(void *d, size_t n) { memset(d, 0, n); }
__attribute__((weak)) void __aeabi_memclr8(void *d, size_t n) { memset(d, 0, n); }
#endif
