/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * FIPS 180-4 SHA-512
 *
 * Compatible with BOTH qemu-xtensa-static (-cpu dc232b) AND ESP32-S3 silicon.
 * Uses only core Xtensa ISA + Windowed ABI (entry/call8/retw.n).
 *
 * Streaming context layout (216 bytes, 4-byte aligned):
 *   +0   u64 state[8]    (64 bytes, each u64 stored as lo32, hi32)
 *   +64  u32 bit_len[4]  (16 bytes, 128-bit LE: bits 0..31, 32..63, 64..95, 96..127)
 *   +80  u8  block[128]  (128 bytes)
 *   +208 u32 buf_len     (4 bytes)
 *   +212 u32 _pad        (4 bytes)
 * ============================================================================ */

    .section .rodata
    .align 4

.Lsha512_iv:
#include "rodata/sha512_iv.inc"

.Lsha512_k:
#include "rodata/sha512_k.inc"

    .text

/* (r_lo, r_hi) += (b_lo, b_hi). r_lo must differ from b_lo. */
.macro ADD64 r_lo, r_hi, b_lo, b_hi
    add     \r_lo, \r_lo, \b_lo
    add     \r_hi, \r_hi, \b_hi
    bgeu    \r_lo, \b_lo, 91f
    addi    \r_hi, \r_hi, 1
91:
.endm

/* ----------------------------------------------------------------------------
 * Internal: sha512_compress(u64 *state, const u8 *block128)
 *   a2 = state (64 bytes, 4-byte aligned)
 *   a3 = block128 (128 bytes, any alignment)
 * Locals (720 bytes):
 *   sp+0..639   : W[80] (lo, hi pairs)
 *   sp+640..703 : v[0..7] = a, b, c, d, e, f, g, h
 *   sp+704      : saved state ptr
 * Frame: 720 + 32 = 752 bytes
 * ---------------------------------------------------------------------------- */
    .align 4
    .type .Lsha512_compress, @function
.Lsha512_compress:
    entry   sp, 752

    s32i    a2, sp, 704             /* save state ptr */

    /* Load 16 big-endian 64-bit words into W[0..15] as (lo, hi) */
    mov     a4, sp
    movi    a5, 16
.Lsha512_load_w:
    /* high 32 bits from bytes 0..3 */
    l8ui    a6, a3, 0
    l8ui    a7, a3, 1
    l8ui    a8, a3, 2
    l8ui    a9, a3, 3
    slli    a6, a6, 24
    slli    a7, a7, 16
    slli    a8, a8, 8
    or      a6, a6, a7
    or      a6, a6, a8
    or      a6, a6, a9
    s32i    a6, a4, 4               /* W[i].hi */

    /* low 32 bits from bytes 4..7 */
    l8ui    a6, a3, 4
    l8ui    a7, a3, 5
    l8ui    a8, a3, 6
    l8ui    a9, a3, 7
    slli    a6, a6, 24
    slli    a7, a7, 16
    slli    a8, a8, 8
    or      a6, a6, a7
    or      a6, a6, a8
    or      a6, a6, a9
    s32i    a6, a4, 0               /* W[i].lo */

    addi    a3, a3, 8
    addi    a4, a4, 8
    addi    a5, a5, -1
    bnez    a5, .Lsha512_load_w

    /* Expand W[16..79]: a3 walks &W[i-16] for 64 iterations */
    mov     a3, sp
    movi    a4, 64
.Lsha512_expand_w:
    /* sigma0(W[i-15]) = ROR(1) ^ ROR(8) ^ SHR(7) -> (a7, a8) */
    l32i    a5, a3, 8               /* x.lo */
    l32i    a6, a3, 12              /* x.hi */
    ssai    1
    src     a7, a6, a5
    src     a8, a5, a6
    ssai    8
    src     a9, a6, a5
    src     a10, a5, a6
    xor     a7, a7, a9
    xor     a8, a8, a10
    ssai    7
    src     a9, a6, a5
    srli    a10, a6, 7
    xor     a7, a7, a9
    xor     a8, a8, a10

    /* sigma1(W[i-2]) = ROR(19) ^ ROR(61) ^ SHR(6) -> (a9, a10) */
    l32i    a5, a3, 112             /* x.lo */
    l32i    a6, a3, 116             /* x.hi */
    ssai    19
    src     a9, a6, a5
    src     a10, a5, a6
    ssai    29                      /* ROR 61 = swap + ROR 29 */
    src     a11, a5, a6
    src     a12, a6, a5
    xor     a9, a9, a11
    xor     a10, a10, a12
    ssai    6
    src     a11, a6, a5
    srli    a12, a6, 6
    xor     a9, a9, a11
    xor     a10, a10, a12

    /* W[i] = sigma0 + sigma1 + W[i-16] + W[i-7] */
    ADD64   a7, a8, a9, a10
    l32i    a9, a3, 0               /* W[i-16].lo */
    l32i    a10, a3, 4              /* W[i-16].hi */
    ADD64   a7, a8, a9, a10
    l32i    a9, a3, 72              /* W[i-7].lo */
    l32i    a10, a3, 76             /* W[i-7].hi */
    ADD64   a7, a8, a9, a10

    s32i    a7, a3, 128             /* W[i].lo */
    s32i    a8, a3, 132             /* W[i].hi */

    addi    a3, a3, 8
    addi    a4, a4, -1
    bnez    a4, .Lsha512_expand_w

    /* Copy state[0..7] into working v[0..7] at sp+640..703 */
    l32i    a2, sp, 704
    movi    a3, 640
    add     a3, sp, a3
    movi    a4, 16
.Lsha512_copy_v:
    l32i    a5, a2, 0
    s32i    a5, a3, 0
    addi    a2, a2, 4
    addi    a3, a3, 4
    addi    a4, a4, -1
    bnez    a4, .Lsha512_copy_v

    movi    a2, 80                  /* 80 rounds */
    mov     a3, sp                  /* W ptr */
    movi    a4, .Lsha512_k          /* K ptr */

.Lsha512_round:
    /* Load e (sp+672, 676) -> (a5, a6) */
    l32i    a5, sp, 672
    l32i    a6, sp, 676

    /* Sigma1(e) = ROR(14) ^ ROR(18) ^ ROR(41) -> (a7, a8) */
    ssai    14
    src     a7, a6, a5
    src     a8, a5, a6
    ssai    18
    src     a9, a6, a5
    src     a10, a5, a6
    xor     a7, a7, a9
    xor     a8, a8, a10
    ssai    9                       /* ROR 41 = swap + ROR 9 */
    src     a9, a5, a6
    src     a10, a6, a5
    xor     a7, a7, a9
    xor     a8, a8, a10

    /* Ch(e, f, g) = ((f ^ g) & e) ^ g -> (a9, a10) */
    l32i    a9, sp, 680             /* f.lo */
    l32i    a10, sp, 684            /* f.hi */
    l32i    a11, sp, 688            /* g.lo */
    l32i    a12, sp, 692            /* g.hi */
    xor     a9, a9, a11
    and     a9, a9, a5
    xor     a9, a9, a11
    xor     a10, a10, a12
    and     a10, a10, a6
    xor     a10, a10, a12

    /* temp1 = Sigma1 + Ch + h + K[i] + W[i] -> (a7, a8) */
    ADD64   a7, a8, a9, a10
    l32i    a9, sp, 696             /* h.lo */
    l32i    a10, sp, 700            /* h.hi */
    ADD64   a7, a8, a9, a10
    l32i    a9, a4, 0               /* K[i].lo */
    l32i    a10, a4, 4              /* K[i].hi */
    addi    a4, a4, 8
    ADD64   a7, a8, a9, a10
    l32i    a9, a3, 0               /* W[i].lo */
    l32i    a10, a3, 4              /* W[i].hi */
    addi    a3, a3, 8
    ADD64   a7, a8, a9, a10

    /* Load a (sp+640, 644) -> (a5, a6) */
    l32i    a5, sp, 640
    l32i    a6, sp, 644

    /* Sigma0(a) = ROR(28) ^ ROR(34) ^ ROR(39) -> (a9, a10) */
    ssai    28
    src     a9, a6, a5
    src     a10, a5, a6
    ssai    2                       /* ROR 34 = swap + ROR 2 */
    src     a11, a5, a6
    src     a12, a6, a5
    xor     a9, a9, a11
    xor     a10, a10, a12
    ssai    7                       /* ROR 39 = swap + ROR 7 */
    src     a11, a5, a6
    src     a12, a6, a5
    xor     a9, a9, a11
    xor     a10, a10, a12

    /* Maj(a, b, c) = (a & b) | (c & (a | b)) -> (a13, a14) */
    l32i    a11, sp, 648            /* b.lo */
    l32i    a12, sp, 652            /* b.hi */
    l32i    a13, sp, 656            /* c.lo */
    l32i    a14, sp, 660            /* c.hi */

    or      a15, a5, a11
    and     a13, a13, a15
    and     a15, a5, a11
    or      a13, a13, a15

    or      a15, a6, a12
    and     a14, a14, a15
    and     a15, a6, a12
    or      a14, a14, a15

    /* new_a = Sigma0 + Maj + temp1 -> (a9, a10) */
    ADD64   a9, a10, a13, a14
    ADD64   a9, a10, a7, a8

    /* new_e = d + temp1 -> (a11, a12) */
    l32i    a11, sp, 664            /* d.lo */
    l32i    a12, sp, 668            /* d.hi */
    ADD64   a11, a12, a7, a8

    /* Shift working state: h<-g, g<-f, f<-e, e<-new_e, d<-c, c<-b, b<-a, a<-new_a */
    l32i    a13, sp, 688            /* g -> h */
    l32i    a14, sp, 692
    s32i    a13, sp, 696
    s32i    a14, sp, 700

    l32i    a13, sp, 680            /* f -> g */
    l32i    a14, sp, 684
    s32i    a13, sp, 688
    s32i    a14, sp, 692

    l32i    a13, sp, 672            /* e -> f */
    l32i    a14, sp, 676
    s32i    a13, sp, 680
    s32i    a14, sp, 684

    s32i    a11, sp, 672            /* new_e -> e */
    s32i    a12, sp, 676

    l32i    a13, sp, 656            /* c -> d */
    l32i    a14, sp, 660
    s32i    a13, sp, 664
    s32i    a14, sp, 668

    l32i    a13, sp, 648            /* b -> c */
    l32i    a14, sp, 652
    s32i    a13, sp, 656
    s32i    a14, sp, 660

    s32i    a5, sp, 648             /* old a -> b */
    s32i    a6, sp, 652

    s32i    a9, sp, 640             /* new_a -> a */
    s32i    a10, sp, 644

    addi    a2, a2, -1
    bnez    a2, .Lsha512_round

    /* Add working v[0..7] back into state[0..7] */
    l32i    a2, sp, 704
    movi    a3, 640
    add     a3, sp, a3
    movi    a4, 8
.Lsha512_add_state:
    l32i    a5, a2, 0
    l32i    a6, a2, 4
    l32i    a7, a3, 0
    l32i    a8, a3, 4
    ADD64   a5, a6, a7, a8
    s32i    a5, a2, 0
    s32i    a6, a2, 4
    addi    a2, a2, 8
    addi    a3, a3, 8
    addi    a4, a4, -1
    bnez    a4, .Lsha512_add_state

    retw.n
    .size .Lsha512_compress, .-.Lsha512_compress

/* ----------------------------------------------------------------------------
 * void mc_sha512_init(u8 *ctx216)
 *   a2 = ctx
 * ---------------------------------------------------------------------------- */
    .global mc_sha512_init
    .align 4
    .type mc_sha512_init, @function
mc_sha512_init:
    entry   sp, 32

    movi    a3, .Lsha512_iv
    mov     a4, a2
    movi    a5, 16
.Lsha512_init_loop:
    l32i    a6, a3, 0
    s32i    a6, a4, 0
    addi    a3, a3, 4
    addi    a4, a4, 4
    addi    a5, a5, -1
    bnez    a5, .Lsha512_init_loop

    movi    a6, 0
    s32i    a6, a2, 64              /* bit_len[0..3] = 0 */
    s32i    a6, a2, 68
    s32i    a6, a2, 72
    s32i    a6, a2, 76
    s32i    a6, a2, 208             /* buf_len = 0 */
    s32i    a6, a2, 212             /* pad = 0 */

    retw.n
    .size mc_sha512_init, .-mc_sha512_init

/* ----------------------------------------------------------------------------
 * void mc_sha512_update(u8 *ctx216, const u8 *data, u32 len)
 *   a2 = ctx, a3 = data, a4 = len
 * ---------------------------------------------------------------------------- */
    .global mc_sha512_update
    .align 4
    .type mc_sha512_update, @function
mc_sha512_update:
    entry   sp, 32

    beqz    a4, .Lsha512_upd_done

    /* 128-bit bit_len += len * 8 */
    slli    a5, a4, 3               /* add0 */
    extui   a6, a4, 29, 3           /* add1 */

    l32i    a7, a2, 64
    add     a8, a7, a5
    s32i    a8, a2, 64
    bgeu    a8, a7, .Lsha512_nc0
    addi    a6, a6, 1
.Lsha512_nc0:
    l32i    a7, a2, 68
    add     a8, a7, a6
    s32i    a8, a2, 68
    bgeu    a8, a7, .Lsha512_nc1
    l32i    a7, a2, 72
    addi    a8, a7, 1
    s32i    a8, a2, 72
    bnez    a8, .Lsha512_nc1
    l32i    a7, a2, 76
    addi    a7, a7, 1
    s32i    a7, a2, 76
.Lsha512_nc1:

    l32i    a5, a2, 208             /* buf_len (preserved across call8) */
    addi    a6, a2, 80              /* &ctx->block[0] */

.Lsha512_upd_loop:
    l8ui    a8, a3, 0
    add     a9, a6, a5
    s8i     a8, a9, 0
    addi    a3, a3, 1
    addi    a5, a5, 1
    addi    a4, a4, -1

    bnei    a5, 128, .Lsha512_upd_next
    mov     a10, a2
    mov     a11, a6
    call8   .Lsha512_compress
    movi    a5, 0
.Lsha512_upd_next:
    bnez    a4, .Lsha512_upd_loop

    s32i    a5, a2, 208

.Lsha512_upd_done:
    retw.n
    .size mc_sha512_update, .-mc_sha512_update

/* ----------------------------------------------------------------------------
 * void mc_sha512_final(u8 *ctx216, u8 *out64)
 *   a2 = ctx, a3 = out64
 * ---------------------------------------------------------------------------- */
    .global mc_sha512_final
    .align 4
    .type mc_sha512_final, @function
mc_sha512_final:
    entry   sp, 32

    l32i    a4, a2, 208             /* buf_len */
    addi    a5, a2, 80              /* &ctx->block[0] */

    /* Append 0x80 */
    movi    a6, 0x80
    add     a7, a5, a4
    s8i     a6, a7, 0
    addi    a4, a4, 1

    movi    a6, 112
    bgeu    a6, a4, .Lsha512_pad_zero   /* fits in current block if buf_len <= 112 */

    /* Zero block[buf_len..127] and compress */
    movi    a8, 0
.Lsha512_pad_hi:
    bgeui   a4, 128, .Lsha512_pad_hi_done
    add     a7, a5, a4
    s8i     a8, a7, 0
    addi    a4, a4, 1
    j       .Lsha512_pad_hi
.Lsha512_pad_hi_done:
    mov     a10, a2
    mov     a11, a5
    call8   .Lsha512_compress
    movi    a4, 0

.Lsha512_pad_zero:
    movi    a6, 112
    movi    a8, 0
.Lsha512_pad_zloop:
    bgeu    a4, a6, .Lsha512_pad_len
    add     a7, a5, a4
    s8i     a8, a7, 0
    addi    a4, a4, 1
    j       .Lsha512_pad_zloop

.Lsha512_pad_len:
    /* Write 128-bit bit_len big-endian at block[112..127] */
    /* word 3 (bits 96..127) -> 112..115 */
    l32i    a6, a2, 76
    extui   a7, a6, 24, 8
    s8i     a7, a5, 112
    extui   a7, a6, 16, 8
    s8i     a7, a5, 113
    extui   a7, a6, 8, 8
    s8i     a7, a5, 114
    s8i     a6, a5, 115

    /* word 2 (bits 64..95) -> 116..119 */
    l32i    a6, a2, 72
    extui   a7, a6, 24, 8
    s8i     a7, a5, 116
    extui   a7, a6, 16, 8
    s8i     a7, a5, 117
    extui   a7, a6, 8, 8
    s8i     a7, a5, 118
    s8i     a6, a5, 119

    /* word 1 (bits 32..63) -> 120..123 */
    l32i    a6, a2, 68
    extui   a7, a6, 24, 8
    s8i     a7, a5, 120
    extui   a7, a6, 16, 8
    s8i     a7, a5, 121
    extui   a7, a6, 8, 8
    s8i     a7, a5, 122
    s8i     a6, a5, 123

    /* word 0 (bits 0..31) -> 124..127 */
    l32i    a6, a2, 64
    extui   a7, a6, 24, 8
    s8i     a7, a5, 124
    extui   a7, a6, 16, 8
    s8i     a7, a5, 125
    extui   a7, a6, 8, 8
    s8i     a7, a5, 126
    s8i     a6, a5, 127

    mov     a10, a2
    mov     a11, a5
    call8   .Lsha512_compress

    /* Emit 8 big-endian 64-bit words to out64 (hi then lo) */
    mov     a4, a2
    mov     a5, a3
    movi    a6, 8
.Lsha512_out_loop:
    l32i    a7, a4, 4               /* state[i].hi */
    extui   a8, a7, 24, 8
    s8i     a8, a5, 0
    extui   a8, a7, 16, 8
    s8i     a8, a5, 1
    extui   a8, a7, 8, 8
    s8i     a8, a5, 2
    s8i     a7, a5, 3

    l32i    a7, a4, 0               /* state[i].lo */
    extui   a8, a7, 24, 8
    s8i     a8, a5, 4
    extui   a8, a7, 16, 8
    s8i     a8, a5, 5
    extui   a8, a7, 8, 8
    s8i     a8, a5, 6
    s8i     a7, a5, 7

    addi    a4, a4, 8
    addi    a5, a5, 8
    addi    a6, a6, -1
    bnez    a6, .Lsha512_out_loop

    retw.n
    .size mc_sha512_final, .-mc_sha512_final

/* ----------------------------------------------------------------------------
 * void mc_sha512(const u8 *data, u32 len, u8 *out64)
 *   a2 = data, a3 = len, a4 = out64
 * Locals: ctx216 at sp+0..215 (224 bytes) -> frame 224 + 32 = 256
 * ---------------------------------------------------------------------------- */
    .global mc_sha512
    .align 4
    .type mc_sha512, @function
mc_sha512:
    entry   sp, 256

    mov     a10, sp
    call8   mc_sha512_init

    mov     a10, sp
    mov     a11, a2
    mov     a12, a3
    call8   mc_sha512_update

    mov     a10, sp
    mov     a11, a4
    call8   mc_sha512_final

    retw.n
    .size mc_sha512, .-mc_sha512
