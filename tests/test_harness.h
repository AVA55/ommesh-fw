/* ============================================================================
 * Freestanding C Test Harness Header for MeshCore Pure Assembly (3 ISAs)
 * Zero libc / zero libgcc dependencies; runs identically on ARM, RV32, Xtensa.
 * ============================================================================ */
#ifndef TEST_HARNESS_H
#define TEST_HARNESS_H

#include <stdint.h>
#include <stddef.h>
#include "mc_consts.h"

typedef uint8_t  u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint64_t u64;
typedef int8_t   i8;
typedef int16_t  i16;
typedef int32_t  i32;

#define ALIGN4 __attribute__((aligned(4)))
#define ALIGN8 __attribute__((aligned(8)))

/* CRT0 syscalls */
extern void sys_write(const void *buf, u32 len);
extern void sys_exit(int code) __attribute__((noreturn));

/* Freestanding memory/string helpers (defined in tests/test_runtime.c) */
void *memcpy(void *dst, const void *src, size_t n);
void *memset(void *dst, int v, size_t n);
void *memmove(void *dst, const void *src, size_t n);
int   memcmp(const void *a, const void *b, size_t n);
size_t strlen(const char *s);
char *strcpy(char *dst, const char *src);

/* Safe software u32 division/mod (avoids Xtensa quou/remu opcodes in QEMU dc232b) */
u32 t_udivmod(u32 num, u32 den, u32 *rem_out);
int t_memfind(const u8 *hay, u32 hlen, const void *needle, u32 nlen);
int t_strfind(const char *hay, u32 hlen, const char *needle);
u32 t_fnv1a(const u8 *buf, u32 len);
u32 t_popcount_buf(const u8 *buf, u32 len);

/* Reporting */
void t_puts(const char *s);
void t_put_u32(u32 v);
void t_put_hex32(u32 v);
void t_pass(const char *name);
void t_fail(const char *name, const char *detail, u32 got, u32 exp) __attribute__((noreturn));

#define CHECK(cond, name) do { if (!(cond)) t_fail((name), #cond, 0, 1); } while (0)
#define CHECK_EQ(got, exp, name) do { \
    u32 _g = (u32)(got), _e = (u32)(exp); \
    if (_g != _e) t_fail((name), #got " == " #exp, _g, _e); \
} while (0)
#define CHECK_MEM(a, b, len, name) do { \
    if (memcmp((a), (b), (len)) != 0) t_fail((name), "memcmp mismatch", 0, (u32)(len)); \
} while (0)

/* Unaligned little-endian / big-endian helpers */
static inline u16 rd_le16(const u8 *p) { return (u16)p[0] | ((u16)p[1] << 8); }
static inline u32 rd_le32(const u8 *p) {
    return (u32)p[0] | ((u32)p[1] << 8) | ((u32)p[2] << 16) | ((u32)p[3] << 24);
}
static inline void wr_le16(u8 *p, u16 v) { p[0] = (u8)v; p[1] = (u8)(v >> 8); }
static inline void wr_le32(u8 *p, u32 v) {
    p[0] = (u8)v; p[1] = (u8)(v >> 8); p[2] = (u8)(v >> 16); p[3] = (u8)(v >> 24);
}
static inline u32 rd_be32(const u8 *p) {
    return ((u32)p[0] << 24) | ((u32)p[1] << 16) | ((u32)p[2] << 8) | (u32)p[3];
}
static inline void wr_be32(u8 *p, u32 v) {
    p[0] = (u8)(v >> 24); p[1] = (u8)(v >> 16); p[2] = (u8)(v >> 8); p[3] = (u8)v;
}

#endif /* TEST_HARNESS_H */
