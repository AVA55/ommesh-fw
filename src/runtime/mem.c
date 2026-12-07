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
