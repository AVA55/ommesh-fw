/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — OTA Inflate, Checksums & bsdiff
 * Port of C:\projects\meshcore_rust\crates\meshcore\src\inflate.rs + bsdiff
 *
 * Windowed ABI (entry/call8/retw.n), dc232b + ESP32-S3 compatible.
 * ZERO muluh / mulsh / quou / remu instructions!
 *
 * Exported functions:
 *   u32 mc_adler32(u32 state, const u8 *buf, u32 len)
 *   u32 mc_crc32(u32 state, const u8 *buf, u32 len)
 *   i32 mc_inflate_raw(const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 *   i32 mc_zlib_decompress(const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 *   i32 mc_bsdiff_apply(const u8 *old, u32 old_len, const u8 *patch,
 *                       u32 patch_len, u8 *new_out, u32 new_cap)
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .section .rodata
    .align 4

/* RFC 1951 §3.2.7 code-length alphabet order */
.Lcl_order:
    .byte 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15, 0

.Lbsdiff40_magic:
    .ascii "BSDIFF40"

    .text

/* Helper: load sp + off into reg for arbitrary non-negative offset */
.macro INF_LEA_SP reg, off
    .if (\off) == 0
        mov     \reg, sp
    .elseif (\off) >= -128 && (\off) <= 127
        addi    \reg, sp, (\off)
    .else
        movi    \reg, (\off)
        add     \reg, sp, \reg
    .endif
.endm

/* ============================================================================
 * u32 mc_adler32(u32 state, const u8 *buf, u32 len)
 *   a2 = state (initial = 1), a3 = buf, a4 = len
 *   Returns updated Adler-32 (mod 65521) in a2.
 * ============================================================================ */
    .align 4
    .global mc_adler32
    .type mc_adler32, @function
mc_adler32:
    entry   sp, 16

    extui   a5, a2, 0, 16           /* s1 = state & 0xFFFF */
    extui   a6, a2, 16, 16          /* s2 = state >> 16 */
    movi    a7, 65521

    bltu    a5, a7, .Ladler_n1
    sub     a5, a5, a7
.Ladler_n1:
    bltu    a6, a7, .Ladler_n2
    sub     a6, a6, a7
.Ladler_n2:
    beqz    a4, .Ladler_done

.Ladler_loop:
    l8ui    a8, a3, 0
    add     a5, a5, a8
    bltu    a5, a7, .Ladler_s1_ok
    sub     a5, a5, a7
.Ladler_s1_ok:
    add     a6, a6, a5
    bltu    a6, a7, .Ladler_s2_ok
    sub     a6, a6, a7
.Ladler_s2_ok:
    addi    a3, a3, 1
    addi    a4, a4, -1
    bnez    a4, .Ladler_loop

.Ladler_done:
    slli    a6, a6, 16
    or      a2, a5, a6
    retw.n
    .size mc_adler32, .-mc_adler32


/* ============================================================================
 * u32 mc_crc32(u32 state, const u8 *buf, u32 len)
 *   a2 = state (initial = 0), a3 = buf, a4 = len
 *   IEEE 802.3 CRC-32 (poly 0xEDB88320). Returns updated CRC-32 in a2.
 * ============================================================================ */
    .align 4
    .global mc_crc32
    .type mc_crc32, @function
mc_crc32:
    entry   sp, 16

    movi    a8, -1
    xor     a5, a2, a8              /* c = ~state */
    movi    a6, 0xEDB88320
    beqz    a4, .Lcrc_done

.Lcrc_byte:
    l8ui    a7, a3, 0
    xor     a5, a5, a7
    movi    a9, 8
.Lcrc_bit:
    extui   a10, a5, 0, 1
    neg     a10, a10                /* 0 or 0xFFFFFFFF */
    srli    a5, a5, 1
    and     a10, a10, a6
    xor     a5, a5, a10
    addi    a9, a9, -1
    bnez    a9, .Lcrc_bit

    addi    a3, a3, 1
    addi    a4, a4, -1
    bnez    a4, .Lcrc_byte

.Lcrc_done:
    xor     a2, a5, a8              /* return ~c */
    retw.n
    .size mc_crc32, .-mc_crc32


/* ============================================================================
 * Internal: void .Lbr_refill_stream(BitReader *br)
 *   br+64 = stream_ptr, br+68 = io_eof (0=ok, 1=EOF, 2=err)
 *   Refills br+8 (in_ptr) and br+12 (in_end) via st->read_fn.
 * ============================================================================ */
    .align 4
    .type .Lbr_refill_stream, @function
.Lbr_refill_stream:
    entry   sp, 32
    l32i    a4, a2, 68              /* io_eof */
    bnez    a4, .Lbrs_ret
    l32i    a3, a2, 64              /* stream_ptr */
    beqz    a3, .Lbrs_ret
    l32i    a8, a3, 0               /* read_fn */
    l32i    a10, a3, 4              /* read_ctx */
    l32i    a11, a3, 20             /* in_buf */
    l32i    a12, a3, 24             /* in_buf_cap */
    callx8  a8
    bltz    a10, .Lbrs_err
    bnez    a10, .Lbrs_got
    movi    a4, 1                   /* EOF */
    s32i    a4, a2, 68
    retw.n
.Lbrs_err:
    movi    a4, 2                   /* read_fn error */
    s32i    a4, a2, 68
    retw.n
.Lbrs_got:
    l32i    a4, a3, 20              /* in_buf */
    s32i    a4, a2, 8               /* in_ptr */
    add     a5, a4, a10
    s32i    a5, a2, 12              /* in_end */
.Lbrs_ret:
    retw.n
    .size .Lbr_refill_stream, .-.Lbr_refill_stream


/* ============================================================================
 * Internal: i32 .Linf_flush_stream(BitReader *br, u32 out_pos)
 *   Flushes ring[flushed..out_pos) into running Adler-32 + st->write_fn.
 *   Returns 0 on success, -1 on error.
 * ============================================================================ */
    .align 4
    .type .Linf_flush_stream, @function
.Linf_flush_stream:
    entry   sp, 32
    l32i    a4, a2, 76              /* flushed */
    sub     a5, a3, a4              /* chunk_len */
    beqz    a5, .Lifs_ok
    extui   a6, a4, 0, 15           /* flushed & 0x7FFF */
    l32i    a7, a2, 20              /* ring */
    add     a6, a7, a6              /* chunk_ptr */
    l32i    a10, a2, 72             /* adler */
    mov     a11, a6
    mov     a12, a5
    call8   mc_adler32
    s32i    a10, a2, 72
    l32i    a7, a2, 64              /* stream_ptr */
    l32i    a8, a7, 8               /* write_fn */
    l32i    a10, a7, 12             /* write_ctx */
    mov     a11, a6
    mov     a12, a5
    callx8  a8
    bltz    a10, .Lifs_err
    s32i    a3, a2, 76              /* flushed = out_pos */
.Lifs_ok:
    movi    a2, 0
    retw.n
.Lifs_err:
    movi    a2, -1
    retw.n
    .size .Linf_flush_stream, .-.Linf_flush_stream


/* ============================================================================
 * Internal: i32 .Lbr_take(BitReader *br, u32 n)
 *   br layout: +0 bitbuf, +4 bitcnt, +8 in_ptr, +12 in_end (+64 stream, +68 eof)
 *   n in 0..16. Returns extracted value in a2, or -1 if truncated.
 * ============================================================================ */
    .align 4
    .type .Lbr_take, @function
.Lbr_take:
    entry   sp, 32

    beqz    a3, .Lbt_zero

    l32i    a4, a2, 0               /* bitbuf */
    l32i    a5, a2, 4               /* bitcnt */
    l32i    a6, a2, 8               /* in_ptr */
    l32i    a7, a2, 12              /* in_end */

    movi    a10, 24
.Lbt_refill:
    bltu    a10, a5, .Lbt_refill_done   /* while bitcnt <= 24 */
    bltu    a6, a7, .Lbt_load           /* && in_ptr < in_end */
    l32i    a11, a2, 64                 /* stream_ptr */
    beqz    a11, .Lbt_refill_done
    mov     a10, a2
    call8   .Lbr_refill_stream
    l32i    a6, a2, 8
    l32i    a7, a2, 12
    movi    a10, 24
    bgeu    a6, a7, .Lbt_refill_done
.Lbt_load:
    l8ui    a8, a6, 0
    ssl     a5
    sll     a8, a8
    or      a4, a4, a8
    addi    a5, a5, 8
    addi    a6, a6, 1
    j       .Lbt_refill

.Lbt_refill_done:
    s32i    a6, a2, 8
    bltu    a5, a3, .Lbt_err        /* bitcnt < n -> NeedInput / fail */

    movi    a8, 1
    ssl     a3
    sll     a8, a8
    addi    a8, a8, -1              /* mask = (1 << n) - 1 */
    and     a9, a4, a8              /* val */

    ssr     a3
    srl     a4, a4                  /* bitbuf >>= n */
    sub     a5, a5, a3              /* bitcnt -= n */
    s32i    a4, a2, 0
    s32i    a5, a2, 4

    mov     a2, a9
    retw.n

.Lbt_zero:
    movi    a2, 0
    retw.n

.Lbt_err:
    s32i    a4, a2, 0
    s32i    a5, a2, 4
    movi    a2, -1
    retw.n
    .size .Lbr_take, .-.Lbr_take


/* ============================================================================
 * Internal: i32 .Lhuff_build(const u8 *lengths, u32 num_syms,
 *                            u16 *counts16, u16 *syms, u32 mode)
 *   a2 = lengths, a3 = num_syms, a4 = counts16 (32B), a5 = syms, a6 = mode
 *   mode: 0 = complete only, 1 = allow single 1-bit code, 2 = allow empty/1-bit
 *   Returns max_len (0..15) in a2, or -1 on invalid tree.
 * ============================================================================ */
    .align 4
    .type .Lhuff_build, @function
.Lhuff_build:
    entry   sp, 64                  /* sp+0..31: u16 offsets[16] */

    /* Zero counts16 (32 bytes = 8 words) */
    movi    a7, 0
    s32i    a7, a4, 0
    s32i    a7, a4, 4
    s32i    a7, a4, 8
    s32i    a7, a4, 12
    s32i    a7, a4, 16
    s32i    a7, a4, 20
    s32i    a7, a4, 24
    s32i    a7, a4, 28

    movi    a7, 0                   /* max_len */
    movi    a8, 0                   /* total */
    movi    a9, 0                   /* i */
    movi    a14, 15

.Lhb_cnt_loop:
    bgeu    a9, a3, .Lhb_cnt_done
    add     a10, a2, a9
    l8ui    a11, a10, 0             /* len */
    bltu    a14, a11, .Lhb_err      /* len > 15 */
    beqz    a11, .Lhb_cnt_next
    addx2   a12, a11, a4
    l16ui   a13, a12, 0
    addi    a13, a13, 1
    s16i    a13, a12, 0
    addi    a8, a8, 1               /* total++ */
    bgeu    a7, a11, .Lhb_cnt_next
    mov     a7, a11                 /* max_len = len */
.Lhb_cnt_next:
    addi    a9, a9, 1
    j       .Lhb_cnt_loop

.Lhb_cnt_done:
    bnez    a8, .Lhb_nonempty
    /* total == 0: ok only if mode >= 2 (empty distance tree, e.g. zopfli) */
    bltui   a6, 2, .Lhb_err
    movi    a2, 0
    retw.n

.Lhb_nonempty:
    /* Completeness check: left = 1; for len in 1..=max_len: left = 2*left - counts[len] */
    movi    a10, 1                  /* left */
    movi    a11, 1                  /* len */
.Lhb_chk_loop:
    bltu    a7, a11, .Lhb_chk_done
    slli    a10, a10, 1
    addx2   a12, a11, a4
    l16ui   a13, a12, 0
    sub     a10, a10, a13
    bltz    a10, .Lhb_err           /* oversubscribed */
    addi    a11, a11, 1
    j       .Lhb_chk_loop

.Lhb_chk_done:
    beqz    a10, .Lhb_offsets       /* exact complete tree */
    /* Incomplete: allowed only if mode >= 1 && total == 1 && counts[1] == 1 */
    beqz    a6, .Lhb_err
    bnei    a8, 1, .Lhb_err
    l16ui   a12, a4, 2              /* counts[1] */
    bnei    a12, 1, .Lhb_err

.Lhb_offsets:
    movi    a10, 0                  /* sum */
    movi    a11, 1                  /* len */
.Lhb_off_loop:
    bltu    a7, a11, .Lhb_off_done
    addx2   a12, a11, sp
    s16i    a10, a12, 0             /* offsets[len] = sum */
    addx2   a13, a11, a4
    l16ui   a13, a13, 0
    add     a10, a10, a13
    addi    a11, a11, 1
    j       .Lhb_off_loop

.Lhb_off_done:
    movi    a9, 0                   /* sym */
.Lhb_sym_loop:
    bgeu    a9, a3, .Lhb_ok
    add     a10, a2, a9
    l8ui    a11, a10, 0             /* len */
    beqz    a11, .Lhb_sym_next
    addx2   a12, a11, sp
    l16ui   a13, a12, 0             /* slot */
    addi    a14, a13, 1
    s16i    a14, a12, 0             /* offsets[len]++ */
    addx2   a14, a13, a5
    s16i    a9, a14, 0              /* syms[slot] = sym */
.Lhb_sym_next:
    addi    a9, a9, 1
    j       .Lhb_sym_loop

.Lhb_ok:
    mov     a2, a7                  /* return max_len */
    retw.n

.Lhb_err:
    movi    a2, -1
    retw.n
    .size .Lhuff_build, .-.Lhuff_build


/* ============================================================================
 * Internal: i32 .Lhuff_decode(BitReader *br, const u16 *counts16,
 *                             const u16 *syms, u32 max_len)
 *   a2 = br, a3 = counts16, a4 = syms, a5 = max_len
 *   Refills bitbuf, decodes canonical Huffman symbol, consumes bits.
 *   Returns symbol (0..287) in a2, or -1 on invalid/truncated stream.
 * ============================================================================ */
    .align 4
    .type .Lhuff_decode, @function
.Lhuff_decode:
    entry   sp, 32

    beqz    a5, .Lhd_err

    l32i    a6, a2, 0               /* bitbuf */
    l32i    a7, a2, 4               /* bitcnt */
    l32i    a8, a2, 8               /* in_ptr */
    l32i    a9, a2, 12              /* in_end */

    movi    a10, 24
.Lhd_refill:
    bltu    a10, a7, .Lhd_refill_done
    bltu    a8, a9, .Lhd_load
    l32i    a11, a2, 64             /* stream_ptr */
    beqz    a11, .Lhd_refill_done
    mov     a10, a2
    call8   .Lbr_refill_stream
    l32i    a8, a2, 8
    l32i    a9, a2, 12
    movi    a10, 24
    bgeu    a8, a9, .Lhd_refill_done
.Lhd_load:
    l8ui    a11, a8, 0
    ssl     a7
    sll     a11, a11
    or      a6, a6, a11
    addi    a7, a7, 8
    addi    a8, a8, 1
    j       .Lhd_refill

.Lhd_refill_done:
    s32i    a8, a2, 8               /* save updated in_ptr */

    movi    a10, 0                  /* code */
    movi    a11, 0                  /* first */
    movi    a12, 0                  /* index */
    mov     a13, a6                 /* bits */
    movi    a14, 1                  /* len = 1..max_len */

.Lhd_loop:
    bltu    a5, a14, .Lhd_err       /* len > max_len */
    bltu    a7, a14, .Lhd_err       /* bitcnt < len */

    extui   a15, a13, 0, 1
    or      a10, a10, a15
    srli    a13, a13, 1

    addx2   a15, a14, a3
    l16ui   a15, a15, 0             /* count = counts[len] */
    add     a9, a11, a15            /* first + count */
    bltu    a10, a9, .Lhd_found

    add     a12, a12, a15           /* index += count */
    slli    a11, a9, 1              /* first = (first + count) << 1 */
    slli    a10, a10, 1             /* code <<= 1 */
    addi    a14, a14, 1
    j       .Lhd_loop

.Lhd_found:
    sub     a10, a10, a11           /* code - first */
    add     a12, a12, a10           /* index + (code - first) */
    addx2   a12, a12, a4
    l16ui   a12, a12, 0             /* sym */
    sub     a7, a7, a14             /* bitcnt -= len */
    s32i    a13, a2, 0              /* bitbuf = remaining bits */
    s32i    a7, a2, 4               /* bitcnt */
    mov     a2, a12
    retw.n

.Lhd_err:
    movi    a2, -1
    retw.n
    .size .Lhuff_decode, .-.Lhuff_decode


/* ============================================================================
 * Internal: i32 .Linflate_core(const u8 *in, u32 in_len, u8 *out,
 *                              u32 out_cap, u32 *out_consumed_or_null,
 *                              const McZlibStream *stream_or_null)
 *   a2 = in, a3 = in_len, a4 = out, a5 = out_cap, a6 = out_consumed_ptr, a7 = stream
 *   Full RFC 1951 DEFLATE (+ RFC 1950 header & Adler-32 when stream != NULL).
 *   Returns decompressed length in a2, or -1 on error.
 *
 * Stack frame (1136 bytes):
 *   sp+0..15   : BitReader (bitbuf, bitcnt, in_ptr, in_end)
 *   sp+16      : in_start
 *   sp+20      : out_start / ring
 *   sp+24      : out_cap / max_out
 *   sp+28      : out_consumed_ptr
 *   sp+32      : bfinal
 *   sp+36      : lit_max
 *   sp+40      : dist_max
 *   sp+44      : hlit
 *   sp+48      : hdist
 *   sp+52      : hclen
 *   sp+56      : out_pos
 *   sp+60      : scratch (match_len / rle_val)
 *   sp+64      : stream_ptr (const McZlibStream * or 0)
 *   sp+68      : io_eof (0=ok, 1=EOF, 2=read_fn err)
 *   sp+72      : adler (running Adler-32, init 1)
 *   sp+76      : flushed (flushed output bytes)
 *   sp+80..111 : lit_counts[16]  (32B)
 *   sp+112..143: dist_counts[16] (32B)
 *   sp+144..719: lit_syms[288]   (576B)
 *   sp+720..783: dist_syms[32]   (64B)
 *   sp+784..1103: code_lengths[320] (320B)
 * ============================================================================ */
    .align 4
    .type .Linflate_core, @function
.Linflate_core:
    entry   sp, 1136

    /* Initialize BitReader & scalars */
    movi    a8, 0
    s32i    a8, sp, 0               /* bitbuf = 0 */
    s32i    a8, sp, 4               /* bitcnt = 0 */
    s32i    a2, sp, 8               /* in_ptr = in */
    add     a9, a2, a3
    s32i    a9, sp, 12              /* in_end = in + in_len */
    s32i    a2, sp, 16              /* in_start */
    s32i    a4, sp, 20              /* out_start / ring */
    s32i    a5, sp, 24              /* out_cap / max_out */
    s32i    a6, sp, 28              /* out_consumed_ptr */
    s32i    a8, sp, 56              /* out_pos = 0 */
    s32i    a7, sp, 64              /* stream_ptr */
    s32i    a8, sp, 68              /* io_eof = 0 */
    s32i    a8, sp, 76              /* flushed = 0 */
    movi    a8, 1
    s32i    a8, sp, 72              /* adler = 1 */

    /* If streaming zlib mode, read & validate RFC 1950 2-byte header */
    beqz    a7, .Linf_block
    mov     a10, sp
    movi    a11, 16
    call8   .Lbr_take
    bltz    a10, .Linf_err
    extui   a6, a10, 0, 8           /* CMF */
    extui   a7, a10, 8, 8           /* FLG */
    extui   a8, a6, 0, 4
    bnei    a8, 8, .Linf_err        /* CM != 8 */
    extui   a8, a6, 4, 4
    bgeui   a8, 8, .Linf_err        /* CINFO > 7 */
    extui   a8, a7, 5, 1
    bnez    a8, .Linf_err           /* FDICT != 0 */
    /* FCHECK: ((CMF << 8) | FLG) % 31 == 0 (no remu!) */
    slli    a8, a6, 8
    or      a8, a8, a7
    movi    a9, 31
    movi    a10, 0
    movi    a11, 16
.Linf_st_mod31:
    extui   a12, a8, 15, 1
    slli    a8, a8, 1
    slli    a10, a10, 1
    or      a10, a10, a12
    bltu    a10, a9, 1f
    sub     a10, a10, a9
1:  addi    a11, a11, -1
    bnez    a11, .Linf_st_mod31
    bnez    a10, .Linf_err

.Linf_block:
    mov     a10, sp
    movi    a11, 3
    call8   .Lbr_take
    bltz    a10, .Linf_err

    extui   a8, a10, 0, 1
    s32i    a8, sp, 32              /* bfinal */
    srli    a8, a10, 1              /* btype */

    beqz    a8, .Linf_stored
    beqi    a8, 1, .Linf_fixed
    beqi    a8, 2, .Linf_dynamic
    j       .Linf_err               /* btype == 3 invalid */

/* --- BTYPE = 00: Stored block --- */
.Linf_stored:
    /* Discard partial byte bits */
    l32i    a8, sp, 0               /* bitbuf */
    l32i    a9, sp, 4               /* bitcnt */
    extui   a10, a9, 0, 3           /* skip = bitcnt & 7 */
    beqz    a10, .Linf_st_aligned
    ssr     a10
    srl     a8, a8
    sub     a9, a9, a10
    s32i    a8, sp, 0
    s32i    a9, sp, 4
.Linf_st_aligned:
    mov     a10, sp
    movi    a11, 16
    call8   .Lbr_take
    bltz    a10, .Linf_err
    mov     a4, a10                 /* a4 = len (preserved across calls!) */

    mov     a10, sp
    movi    a11, 16
    call8   .Lbr_take
    bltz    a10, .Linf_err
    xor     a8, a4, a10
    movi    a9, 0xFFFF
    bne     a8, a9, .Linf_err       /* len != ~nlen */

    /* Check out_pos + len <= out_cap */
    l32i    a5, sp, 56              /* out_pos */
    l32i    a6, sp, 24              /* out_cap */
    sub     a8, a6, a5              /* remaining room */
    bltu    a8, a4, .Linf_err

    l32i    a8, sp, 64              /* stream_ptr */
    bnez    a8, .Linf_st_copy_stream

    l32i    a6, sp, 20              /* out_start */
    add     a6, a6, a5              /* dst = out_start + out_pos */
    add     a5, a5, a4
    s32i    a5, sp, 56              /* updated out_pos */

.Linf_st_copy:
    beqz    a4, .Linf_block_end
    mov     a10, sp
    movi    a11, 8
    call8   .Lbr_take
    bltz    a10, .Linf_err
    s8i     a10, a6, 0
    addi    a6, a6, 1
    addi    a4, a4, -1
    j       .Linf_st_copy

.Linf_st_copy_stream:
    l32i    a6, sp, 20              /* ring */
.Linf_st_cs_lp:
    beqz    a4, .Linf_st_cs_done
    mov     a10, sp
    movi    a11, 8
    call8   .Lbr_take
    bltz    a10, .Linf_err
    extui   a8, a5, 0, 15
    add     a8, a6, a8
    s8i     a10, a8, 0
    addi    a5, a5, 1
    extui   a8, a5, 0, 12
    bnez    a8, 1f
    mov     a10, sp
    mov     a11, a5
    call8   .Linf_flush_stream
    bltz    a10, .Linf_err
1:  addi    a4, a4, -1
    j       .Linf_st_cs_lp
.Linf_st_cs_done:
    s32i    a5, sp, 56
    j       .Linf_block_end

/* --- BTYPE = 01: Fixed Huffman block --- */
.Linf_fixed:
    INF_LEA_SP a4, 784              /* code_lengths */
    movi    a5, 0
    movi    a8, 8
    movi    a9, 144
.Linf_fx1:
    s8i     a8, a4, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    bltu    a5, a9, .Linf_fx1

    movi    a8, 9
    movi    a9, 256
.Linf_fx2:
    s8i     a8, a4, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    bltu    a5, a9, .Linf_fx2

    movi    a8, 7
    movi    a9, 280
.Linf_fx3:
    s8i     a8, a4, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    bltu    a5, a9, .Linf_fx3

    movi    a8, 8
    movi    a9, 288
.Linf_fx4:
    s8i     a8, a4, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    bltu    a5, a9, .Linf_fx4

    INF_LEA_SP a10, 784             /* lengths */
    movi    a11, 288
    INF_LEA_SP a12, 80              /* lit_counts */
    INF_LEA_SP a13, 144             /* lit_syms */
    movi    a14, 0                  /* mode=0 */
    call8   .Lhuff_build
    bltz    a10, .Linf_err
    s32i    a10, sp, 36             /* lit_max */

    /* Fixed dist: 32 symbols of length 5 */
    INF_LEA_SP a4, 784
    movi    a5, 32
    movi    a8, 5
.Linf_fxd:
    s8i     a8, a4, 0
    addi    a4, a4, 1
    addi    a5, a5, -1
    bnez    a5, .Linf_fxd

    INF_LEA_SP a10, 784
    movi    a11, 32
    INF_LEA_SP a12, 112             /* dist_counts */
    INF_LEA_SP a13, 720             /* dist_syms */
    movi    a14, 0                  /* mode=0 */
    call8   .Lhuff_build
    bltz    a10, .Linf_err
    s32i    a10, sp, 40             /* dist_max */
    j       .Linf_decode_loop

/* --- BTYPE = 10: Dynamic Huffman block --- */
.Linf_dynamic:
    mov     a10, sp
    movi    a11, 14
    call8   .Lbr_take
    bltz    a10, .Linf_err

    extui   a4, a10, 0, 5
    movi    a8, 257
    add     a4, a4, a8              /* hlit */
    extui   a5, a10, 5, 5
    addi    a5, a5, 1               /* hdist */
    extui   a6, a10, 10, 4
    addi    a6, a6, 4               /* hclen */

    movi    a8, 286
    bltu    a8, a4, .Linf_err       /* hlit > 286 */
    movi    a8, 30
    bltu    a8, a5, .Linf_err       /* hdist > 30 */

    s32i    a4, sp, 44              /* hlit */
    s32i    a5, sp, 48              /* hdist */
    s32i    a6, sp, 52              /* hclen */

    /* Zero code_lengths[0..19] (20 bytes = 5 words) */
    INF_LEA_SP a8, 784
    movi    a9, 0
    s32i    a9, a8, 0
    s32i    a9, a8, 4
    s32i    a9, a8, 8
    s32i    a9, a8, 12
    s32i    a9, a8, 16

    /* Read hclen 3-bit code lengths into code_lengths[CL_ORDER[i]] */
    movi    a4, 0                   /* i = 0 */
    mov     a5, a6                  /* hclen */
    movi    a6, .Lcl_order
    INF_LEA_SP a7, 784              /* code_lengths base */
.Linf_cl_loop:
    bgeu    a4, a5, .Linf_cl_done
    mov     a10, sp
    movi    a11, 3
    call8   .Lbr_take
    bltz    a10, .Linf_err
    add     a8, a6, a4
    l8ui    a8, a8, 0               /* CL_ORDER[i] */
    add     a8, a7, a8
    s8i     a10, a8, 0
    addi    a4, a4, 1
    j       .Linf_cl_loop

.Linf_cl_done:
    /* Build code-length tree into lit_counts/lit_syms */
    INF_LEA_SP a10, 784
    movi    a11, 19
    INF_LEA_SP a12, 80              /* lit_counts */
    INF_LEA_SP a13, 144             /* lit_syms */
    movi    a14, 0                  /* mode=0 */
    call8   .Lhuff_build
    bltz    a10, .Linf_err
    mov     a4, a10                 /* a4 = cl_max */

    /* Decode total = hlit + hdist code lengths */
    l32i    a5, sp, 44
    l32i    a8, sp, 48
    add     a5, a5, a8              /* a5 = total */
    movi    a6, 0                   /* a6 = idx */
    INF_LEA_SP a7, 784              /* a7 = code_lengths */

.Linf_tr_loop:
    bgeu    a6, a5, .Linf_tr_done
    mov     a10, sp
    INF_LEA_SP a11, 80              /* lit_counts */
    INF_LEA_SP a12, 144             /* lit_syms */
    mov     a13, a4                 /* cl_max */
    call8   .Lhuff_decode
    bltz    a10, .Linf_err

    bgeui   a10, 16, .Linf_tr_rle
    /* Literal code length 0..15 */
    add     a8, a7, a6
    s8i     a10, a8, 0
    addi    a6, a6, 1
    j       .Linf_tr_loop

.Linf_tr_rle:
    beqi    a10, 16, .Linf_tr_16
    movi    a8, 17
    beq     a10, a8, .Linf_tr_17
    movi    a8, 18
    beq     a10, a8, .Linf_tr_18
    j       .Linf_err

.Linf_tr_16:
    beqz    a6, .Linf_err           /* repeat previous at idx==0 invalid */
    add     a8, a7, a6
    addi    a8, a8, -1
    l8ui    a9, a8, 0
    s32i    a9, sp, 60              /* rle_val */
    mov     a10, sp
    movi    a11, 2
    call8   .Lbr_take
    bltz    a10, .Linf_err
    addi    a10, a10, 3             /* count = 3 + e */
    j       .Linf_tr_fill

.Linf_tr_17:
    movi    a9, 0
    s32i    a9, sp, 60
    mov     a10, sp
    movi    a11, 3
    call8   .Lbr_take
    bltz    a10, .Linf_err
    addi    a10, a10, 3
    j       .Linf_tr_fill

.Linf_tr_18:
    movi    a9, 0
    s32i    a9, sp, 60
    mov     a10, sp
    movi    a11, 7
    call8   .Lbr_take
    bltz    a10, .Linf_err
    addi    a10, a10, 11

.Linf_tr_fill:
    add     a8, a6, a10
    bltu    a5, a8, .Linf_err       /* idx + count > total */
    l32i    a9, sp, 60              /* rle_val */
    add     a11, a7, a6
.Linf_tr_floop:
    s8i     a9, a11, 0
    addi    a11, a11, 1
    addi    a10, a10, -1
    bnez    a10, .Linf_tr_floop
    mov     a6, a8                  /* idx += count */
    j       .Linf_tr_loop

.Linf_tr_done:
    /* EOB symbol (256) must have non-zero code length */
    movi    a8, 256
    add     a8, a7, a8
    l8ui    a8, a8, 0
    beqz    a8, .Linf_err

    /* Build lit/len tree (mode=1: allow single 1-bit code) */
    mov     a10, a7                 /* code_lengths[0..hlit] */
    l32i    a11, sp, 44             /* hlit */
    INF_LEA_SP a12, 80              /* lit_counts */
    INF_LEA_SP a13, 144             /* lit_syms */
    movi    a14, 1                  /* mode=1 */
    call8   .Lhuff_build
    bltz    a10, .Linf_err
    s32i    a10, sp, 36             /* lit_max */

    /* Build dist tree (mode=2: allow empty & 1-symbol zopfli distance trees!) */
    l32i    a8, sp, 44              /* hlit */
    add     a10, a7, a8             /* code_lengths + hlit */
    l32i    a11, sp, 48             /* hdist */
    INF_LEA_SP a12, 112             /* dist_counts */
    INF_LEA_SP a13, 720             /* dist_syms */
    movi    a14, 2                  /* mode=2 */
    call8   .Lhuff_build
    bltz    a10, .Linf_err
    s32i    a10, sp, 40             /* dist_max */

/* --- Main Huffman Decode Loop --- */
.Linf_decode_loop:
    l32i    a4, sp, 56              /* a4 = out_pos */
    l32i    a5, sp, 20              /* a5 = out_start / ring */
    l32i    a6, sp, 24              /* a6 = out_cap / max_out */

.Linf_dec_next:
    mov     a10, sp
    INF_LEA_SP a11, 80              /* lit_counts */
    INF_LEA_SP a12, 144             /* lit_syms */
    l32i    a13, sp, 36             /* lit_max */
    call8   .Lhuff_decode
    bltz    a10, .Linf_err

    movi    a8, 256
    bgeu    a10, a8, .Linf_dec_not_lit

    /* Literal byte (sym < 256) */
    bgeu    a4, a6, .Linf_err       /* out_pos >= out_cap */
    l32i    a8, sp, 64              /* stream_ptr */
    bnez    a8, .Linf_lit_stream
    add     a8, a5, a4
    s8i     a10, a8, 0
    addi    a4, a4, 1
    j       .Linf_dec_next

.Linf_lit_stream:
    extui   a8, a4, 0, 15
    add     a8, a5, a8
    s8i     a10, a8, 0
    addi    a4, a4, 1
    extui   a8, a4, 0, 12
    bnez    a8, .Linf_dec_next
    mov     a10, sp
    mov     a11, a4
    call8   .Linf_flush_stream
    bltz    a10, .Linf_err
    j       .Linf_dec_next

.Linf_dec_not_lit:
    bne     a10, a8, .Linf_dec_match
    /* EOB (sym == 256) */
    s32i    a4, sp, 56
    j       .Linf_block_end

.Linf_dec_match:
    movi    a8, 285
    bltu    a8, a10, .Linf_err      /* sym > 285 invalid */

    /* RFC 1951 §3.2.5 length base & extra bits for index = sym - 257 (0..28) */
    movi    a8, 257
    sub     a8, a10, a8             /* index */
    movi    a9, 28
    bne     a8, a9, .Linf_len_not28
    movi    a7, 258                 /* base = 258, extra = 0 */
    j       .Linf_len_ready

.Linf_len_not28:
    bgeui   a8, 8, .Linf_len_extra
    addi    a7, a8, 3               /* base = index + 3, extra = 0 */
    j       .Linf_len_ready

.Linf_len_extra:
    addi    a9, a8, -4
    srli    a9, a9, 2               /* extra = (index - 4) >> 2 */
    extui   a7, a8, 0, 2            /* index & 3 */
    addi    a7, a7, 4               /* 4 | (index & 3) */
    ssl     a9
    sll     a7, a7
    addi    a7, a7, 3               /* base = ((4 | (index & 3)) << extra) + 3 */

    mov     a10, sp
    mov     a11, a9                 /* extra bits */
    call8   .Lbr_take
    bltz    a10, .Linf_err
    add     a7, a7, a10             /* a7 = match_len */

.Linf_len_ready:
    s32i    a7, sp, 60              /* save match_len */

    /* Decode distance symbol */
    mov     a10, sp
    INF_LEA_SP a11, 112             /* dist_counts */
    INF_LEA_SP a12, 720             /* dist_syms */
    l32i    a13, sp, 40             /* dist_max */
    call8   .Lhuff_decode
    bltz    a10, .Linf_err

    movi    a8, 30
    bgeu    a10, a8, .Linf_err      /* dsym >= 30 invalid */

    /* RFC 1951 §3.2.5 distance base & extra bits */
    bgeui   a10, 4, .Linf_dist_extra
    addi    a7, a10, 1              /* dist = dsym + 1, extra = 0 */
    j       .Linf_dist_ready

.Linf_dist_extra:
    addi    a9, a10, -2
    srli    a9, a9, 1               /* dextra = (dsym - 2) >> 1 */
    extui   a7, a10, 0, 1           /* dsym & 1 */
    addi    a7, a7, 2               /* 2 | (dsym & 1) */
    ssl     a9
    sll     a7, a7
    addi    a7, a7, 1               /* dbase = ((2 | (dsym & 1)) << dextra) + 1 */

    mov     a10, sp
    mov     a11, a9                 /* dextra */
    call8   .Lbr_take
    bltz    a10, .Linf_err
    add     a7, a7, a10             /* a7 = dist */

.Linf_dist_ready:
    /* Validate dist in 1..out_pos, dist <= 32768, and out_pos + match_len <= out_cap */
    beqz    a7, .Linf_err
    bltu    a4, a7, .Linf_err       /* dist > out_pos */
    movi    a8, 32768
    bltu    a8, a7, .Linf_err       /* dist > 32 KiB */
    l32i    a8, sp, 60              /* match_len */
    sub     a9, a6, a4              /* out_cap - out_pos */
    bltu    a9, a8, .Linf_err       /* match_len > remaining room */

    l32i    a9, sp, 64              /* stream_ptr */
    bnez    a9, .Linf_copy_stream

    /* Byte-by-byte copy (handles RLE overlap dist < match_len) */
    add     a9, a5, a4              /* dst = out_start + out_pos */
    sub     a10, a9, a7             /* src = dst - dist */
    add     a4, a4, a8              /* out_pos += match_len */
.Linf_copy_loop:
    l8ui    a11, a10, 0
    s8i     a11, a9, 0
    addi    a10, a10, 1
    addi    a9, a9, 1
    addi    a8, a8, -1
    bnez    a8, .Linf_copy_loop
    j       .Linf_dec_next

.Linf_copy_stream:
    sub     a7, a4, a7              /* a7 = src_idx (preserved across call8!) */
.Linf_cs_loop:
    extui   a9, a7, 0, 15
    add     a9, a5, a9
    l8ui    a10, a9, 0
    extui   a9, a4, 0, 15
    add     a9, a5, a9
    s8i     a10, a9, 0
    addi    a7, a7, 1
    addi    a4, a4, 1
    extui   a9, a4, 0, 12
    bnez    a9, 1f
    s32i    a8, sp, 60              /* save remaining match_len across call8 */
    mov     a10, sp
    mov     a11, a4
    call8   .Linf_flush_stream
    bltz    a10, .Linf_err
    l32i    a8, sp, 60
1:  addi    a8, a8, -1
    bnez    a8, .Linf_cs_loop
    j       .Linf_dec_next

/* --- End of block --- */
.Linf_block_end:
    l32i    a8, sp, 32              /* bfinal */
    beqz    a8, .Linf_block

    l32i    a8, sp, 64              /* stream_ptr */
    beqz    a8, .Linf_linear_end

    /* Streaming zlib finish: flush tail, check I/O err, verify 4-byte BE Adler-32 */
    mov     a10, sp
    l32i    a11, sp, 56             /* out_pos */
    call8   .Linf_flush_stream
    bltz    a10, .Linf_err
    l32i    a8, sp, 68              /* io_eof */
    beqi    a8, 2, .Linf_err

    /* Byte-align bitbuf */
    l32i    a8, sp, 0
    l32i    a9, sp, 4
    extui   a10, a9, 0, 3
    beqz    a10, 1f
    ssr     a10
    srl     a8, a8
    sub     a9, a9, a10
    s32i    a8, sp, 0
    s32i    a9, sp, 4
1:  /* Read 4-byte big-endian Adler-32 via two 16-bit takes */
    mov     a10, sp
    movi    a11, 16
    call8   .Lbr_take
    bltz    a10, .Linf_err
    extui   a4, a10, 0, 8
    slli    a4, a4, 24
    extui   a8, a10, 8, 8
    slli    a8, a8, 16
    or      a4, a4, a8

    mov     a10, sp
    movi    a11, 16
    call8   .Lbr_take
    bltz    a10, .Linf_err
    extui   a8, a10, 0, 8
    slli    a8, a8, 8
    extui   a9, a10, 8, 8
    or      a8, a8, a9
    or      a4, a4, a8              /* expected Adler-32 */

    l32i    a8, sp, 68              /* io_eof */
    beqi    a8, 2, .Linf_err
    l32i    a8, sp, 72              /* actual Adler-32 */
    bne     a4, a8, .Linf_err
    j       .Linf_ret_ok

.Linf_linear_end:
    /* Done! Compute byte-aligned consumed input length if requested */
    l32i    a8, sp, 28              /* out_consumed_ptr */
    beqz    a8, .Linf_ret_ok
    l32i    a9, sp, 8               /* in_ptr */
    l32i    a10, sp, 16             /* in_start */
    sub     a9, a9, a10             /* bytes read into bitbuf */
    l32i    a10, sp, 4              /* bitcnt */
    srli    a10, a10, 3             /* unread whole bytes still in bitbuf */
    sub     a9, a9, a10
    s32i    a9, a8, 0

.Linf_ret_ok:
    l32i    a2, sp, 56              /* out_pos */
    retw.n

.Linf_err:
    movi    a2, -1
    retw.n
    .size .Linflate_core, .-.Linflate_core


/* ============================================================================
 * i32 mc_inflate_raw(const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 *   a2 = in, a3 = in_len, a4 = out, a5 = out_cap
 *   Returns decompressed byte count >= 0, or -1 on error.
 * ============================================================================ */
    .align 4
    .global mc_inflate_raw
    .type mc_inflate_raw, @function
mc_inflate_raw:
    entry   sp, 32

    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a5
    movi    a14, 0                  /* out_consumed = NULL */
    movi    a15, 0                  /* stream = NULL */
    call8   .Linflate_core
    mov     a2, a10
    retw.n
    .size mc_inflate_raw, .-mc_inflate_raw


/* ============================================================================
 * i32 mc_zlib_inflate_stream(const McZlibStream *st)
 *   a2 = st (32B struct: read_fn, read_ctx, write_fn, write_ctx, ring, in_buf,
 *            in_buf_cap, max_out)
 *   Returns total decompressed bytes >= 0 on success, or -1 on error.
 * ============================================================================ */
    .align 4
    .global mc_zlib_inflate_stream
    .type mc_zlib_inflate_stream, @function
mc_zlib_inflate_stream:
    entry   sp, 32
    beqz    a2, .Lzis_err
    l32i    a8, a2, 0               /* read_fn */
    beqz    a8, .Lzis_err
    l32i    a8, a2, 8               /* write_fn */
    beqz    a8, .Lzis_err
    l32i    a12, a2, 16             /* ring */
    beqz    a12, .Lzis_err
    l32i    a10, a2, 20             /* in_buf */
    beqz    a10, .Lzis_err
    l32i    a8, a2, 24              /* in_buf_cap */
    beqz    a8, .Lzis_err
    l32i    a13, a2, 28             /* max_out */
    bnez    a13, 1f
    movi    a13, 0x7FFFFFFF
1:  bltz    a13, .Lzis_err
    movi    a11, 0                  /* in_len = 0 */
    movi    a14, 0                  /* out_consumed = NULL */
    mov     a15, a2                 /* stream = st */
    call8   .Linflate_core
    mov     a2, a10
    retw.n
.Lzis_err:
    movi    a2, -1
    retw.n
    .size mc_zlib_inflate_stream, .-mc_zlib_inflate_stream


/* ============================================================================
 * i32 mc_zlib_decompress(const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 *   a2 = in, a3 = in_len, a4 = out, a5 = out_cap
 *   RFC 1950 header check (CM=8, CINFO<=7, FDICT=0, (CMF*256+FLG)%31==0),
 *   RFC 1951 inflate, and trailing big-endian Adler-32 check.
 *   Returns decompressed byte count >= 0, or -1 on error.
 * ============================================================================ */
    .align 4
    .global mc_zlib_decompress
    .type mc_zlib_decompress, @function
mc_zlib_decompress:
    entry   sp, 48                  /* sp+0: u32 consumed */

    /* Need at least 2B header + 4B Adler-32 = 6 bytes */
    bltui   a3, 6, .Lzlib_err

    l8ui    a6, a2, 0               /* CMF */
    l8ui    a7, a2, 1               /* FLG */

    /* CM == 8 (low 4 bits of CMF) */
    extui   a8, a6, 0, 4
    bnei    a8, 8, .Lzlib_err

    /* CINFO <= 7 (high 4 bits of CMF) */
    extui   a8, a6, 4, 4
    bgeui   a8, 8, .Lzlib_err

    /* FDICT == 0 (bit 5 of FLG) */
    extui   a8, a7, 5, 1
    bnez    a8, .Lzlib_err

    /* FCHECK: ((CMF << 8) | FLG) % 31 == 0  (no remu: shift-subtract mod 31) */
    slli    a8, a6, 8
    or      a8, a8, a7              /* x in 0..65535 */
    movi    a9, 31
    movi    a10, 0                  /* rem */
    movi    a11, 16
.Lzlib_mod31:
    extui   a12, a8, 15, 1
    slli    a8, a8, 1
    slli    a10, a10, 1
    or      a10, a10, a12
    bltu    a10, a9, .Lzlib_mod31_n
    sub     a10, a10, a9
.Lzlib_mod31_n:
    addi    a11, a11, -1
    bnez    a11, .Lzlib_mod31
    bnez    a10, .Lzlib_err

    /* Inflate raw stream starting at in + 2 */
    addi    a10, a2, 2
    addi    a11, a3, -2
    mov     a12, a4
    mov     a13, a5
    mov     a14, sp                 /* &consumed */
    movi    a15, 0                  /* stream = NULL */
    call8   .Linflate_core
    bltz    a10, .Lzlib_err
    mov     a6, a10                 /* a6 = out_len */

    /* Check 2 + consumed + 4 <= in_len */
    l32i    a7, sp, 0               /* consumed */
    addi    a8, a7, 6
    bltu    a3, a8, .Lzlib_err

    /* Read big-endian Adler-32 at in + 2 + consumed */
    add     a8, a2, a7
    l8ui    a9, a8, 2
    l8ui    a10, a8, 3
    l8ui    a11, a8, 4
    l8ui    a12, a8, 5
    slli    a9, a9, 24
    slli    a10, a10, 16
    slli    a11, a11, 8
    or      a9, a9, a10
    or      a9, a9, a11
    or      a7, a9, a12             /* a7 = expected adler32 */

    /* Compute Adler-32 over out[0..out_len] */
    movi    a10, 1
    mov     a11, a4
    mov     a12, a6
    call8   mc_adler32

    bne     a10, a7, .Lzlib_err
    mov     a2, a6                  /* return out_len */
    retw.n

.Lzlib_err:
    movi    a2, -1
    retw.n
    .size mc_zlib_decompress, .-mc_zlib_decompress


/* ============================================================================
 * Internal: read LE u32 at unaligned pointer a2 -> a2
 * ============================================================================ */
    .align 4
    .type .Lbs_u32_le, @function
.Lbs_u32_le:
    entry   sp, 16
    l8ui    a3, a2, 0
    l8ui    a4, a2, 1
    l8ui    a5, a2, 2
    l8ui    a6, a2, 3
    slli    a4, a4, 8
    slli    a5, a5, 16
    slli    a6, a6, 24
    or      a2, a3, a4
    or      a2, a2, a5
    or      a2, a2, a6
    retw.n
    .size .Lbs_u32_le, .-.Lbs_u32_le


/* ============================================================================
 * i32 mc_bsdiff_apply(const u8 *old, u32 old_len, const u8 *patch,
 *                     u32 patch_len, u8 *new_out, u32 new_cap)
 *   a2 = old, a3 = old_len, a4 = patch, a5 = patch_len,
 *   a6 = new_out, a7 = new_cap
 *
 * Supports BOTH:
 *   1) Raw bsdiff-crate stream (used by meshcore_rust ota.rs & ota-delta):
 *      repeated [mix u64 LE][copy u64 LE][seek offtin64][diff[mix]][extra[copy]]
 *   2) Uncompressed BSDIFF40 container:
 *      "BSDIFF40"[ctrl_len u64][diff_len u64][new_size u64][ctrl][diff][extra]
 *
 * Returns new_len >= 0 on success, or -1 on invalid/out-of-bounds patch.
 * ============================================================================ */
    .align 4
    .global mc_bsdiff_apply
    .type mc_bsdiff_apply, @function
mc_bsdiff_apply:
    entry   sp, 80
    /* Locals:
     * sp+0 : old
     * sp+4 : old_len
     * sp+8 : new_out
     * sp+12: new_cap
     * sp+16: old_pos
     * sp+20: new_pos
     * sp+24: ctrl_ptr  (or patch_ptr for raw)
     * sp+28: ctrl_end  (or patch_end for raw)
     * sp+32: diff_ptr  (BSDIFF40 only)
     * sp+36: diff_end
     * sp+40: extra_ptr
     * sp+44: extra_end
     * sp+48: is_bsdiff40 (0 or 1)
     * sp+52: target_new_size (BSDIFF40 only)
     */
    s32i    a2, sp, 0
    s32i    a3, sp, 4
    s32i    a6, sp, 8
    s32i    a7, sp, 12
    movi    a8, 0
    s32i    a8, sp, 16              /* old_pos = 0 */
    s32i    a8, sp, 20              /* new_pos = 0 */

    /* Check if patch starts with "BSDIFF40" (and patch_len >= 32) */
    bltui   a5, 32, .Lbs_mode_raw
    movi    a8, .Lbsdiff40_magic
    movi    a9, 0
.Lbs_chk_mag:
    add     a10, a4, a9
    add     a11, a8, a9
    l8ui    a10, a10, 0
    l8ui    a11, a11, 0
    bne     a10, a11, .Lbs_mode_raw
    addi    a9, a9, 1
    bltui   a9, 8, .Lbs_chk_mag

    /* --- Mode 2: BSDIFF40 32-byte header --- */
    /* ctrl_len at +8..15 (check hi32 == 0) */
    addi    a10, a4, 12
    call8   .Lbs_u32_le
    bnez    a10, .Lbs_err
    addi    a10, a4, 8
    call8   .Lbs_u32_le
    mov     a2, a10                 /* ctrl_len */

    /* diff_len at +16..23 (check hi32 == 0) */
    addi    a10, a4, 20
    call8   .Lbs_u32_le
    bnez    a10, .Lbs_err
    addi    a10, a4, 16
    call8   .Lbs_u32_le
    mov     a3, a10                 /* diff_len */

    /* new_size at +24..31 (check hi32 == 0) */
    addi    a10, a4, 28
    call8   .Lbs_u32_le
    bnez    a10, .Lbs_err
    addi    a10, a4, 24
    call8   .Lbs_u32_le
    mov     a6, a10                 /* new_size */

    /* Validate new_size <= new_cap */
    l32i    a8, sp, 12
    bltu    a8, a6, .Lbs_err

    /* Validate 32 + ctrl_len + diff_len <= patch_len (overflow-safe) */
    addi    a8, a5, -32             /* rem = patch_len - 32 */
    bltu    a8, a2, .Lbs_err        /* ctrl_len > rem */
    sub     a8, a8, a2
    bltu    a8, a3, .Lbs_err        /* diff_len > rem - ctrl_len */

    addi    a9, a4, 32              /* ctrl_ptr */
    s32i    a9, sp, 24
    add     a9, a9, a2              /* ctrl_end = diff_ptr */
    s32i    a9, sp, 28
    s32i    a9, sp, 32
    add     a9, a9, a3              /* diff_end = extra_ptr */
    s32i    a9, sp, 36
    s32i    a9, sp, 40
    add     a9, a4, a5              /* extra_end = patch + patch_len */
    s32i    a9, sp, 44
    movi    a8, 1
    s32i    a8, sp, 48              /* is_bsdiff40 = 1 */
    s32i    a6, sp, 52              /* target_new_size */
    j       .Lbs_loop

.Lbs_mode_raw:
    /* --- Mode 1: raw bsdiff-crate stream --- */
    s32i    a4, sp, 24              /* ctrl_ptr = patch */
    add     a8, a4, a5
    s32i    a8, sp, 28              /* ctrl_end = patch + patch_len */
    movi    a8, 0
    s32i    a8, sp, 48              /* is_bsdiff40 = 0 */
    s32i    a7, sp, 52              /* limit = new_cap */

.Lbs_loop:
    l32i    a4, sp, 24              /* ctrl_ptr */
    l32i    a5, sp, 28              /* ctrl_end */
    l32i    a8, sp, 48              /* is_bsdiff40 */
    beqz    a8, .Lbs_raw_cond

    /* BSDIFF40 termination: stop when new_pos == target_new_size */
    l32i    a9, sp, 20              /* new_pos */
    l32i    a10, sp, 52             /* target_new_size */
    beq     a9, a10, .Lbs_done
    j       .Lbs_need_24

.Lbs_raw_cond:
    beq     a4, a5, .Lbs_done       /* patch exhausted cleanly */

.Lbs_need_24:
    /* Need 24 bytes of control record */
    sub     a8, a5, a4
    movi    a9, 24
    bltu    a8, a9, .Lbs_err

    /* Read mix (u64 LE: hi32 must be 0!) */
    addi    a10, a4, 4
    call8   .Lbs_u32_le
    bnez    a10, .Lbs_err
    mov     a10, a4
    call8   .Lbs_u32_le
    mov     a2, a10                 /* a2 = mix */

    /* Read copy (u64 LE: hi32 must be 0!) */
    addi    a10, a4, 12
    call8   .Lbs_u32_le
    bnez    a10, .Lbs_err
    addi    a10, a4, 8
    call8   .Lbs_u32_le
    mov     a3, a10                 /* a3 = copy */

    /* Read seek (64-bit sign-magnitude offtin at +16..23) */
    addi    a10, a4, 20
    call8   .Lbs_u32_le
    mov     a6, a10                 /* a6 = seek_hi (bit 31 = sign!) */
    addi    a10, a4, 16
    call8   .Lbs_u32_le
    mov     a7, a10                 /* a7 = seek_lo */

    /* Advance ctrl_ptr past 24-byte control tuple */
    addi    a4, a4, 24
    s32i    a4, sp, 24

    /* Validate output room: mix + copy <= target_limit - new_pos (overflow-safe) */
    l32i    a8, sp, 52              /* limit */
    l32i    a9, sp, 20              /* new_pos */
    sub     a8, a8, a9              /* room */
    bltu    a8, a2, .Lbs_err        /* mix > room */
    sub     a8, a8, a2
    bltu    a8, a3, .Lbs_err        /* copy > room - mix */

    /* Validate old bounds: mix <= old_len - old_pos */
    l32i    a8, sp, 4               /* old_len */
    l32i    a9, sp, 16              /* old_pos */
    sub     a8, a8, a9
    bltu    a8, a2, .Lbs_err

    /* Locate diff_src and extra_src based on mode */
    l32i    a8, sp, 48
    beqz    a8, .Lbs_raw_ptrs

    /* BSDIFF40 streams */
    l32i    a10, sp, 32             /* diff_ptr */
    l32i    a11, sp, 36             /* diff_end */
    sub     a12, a11, a10
    bltu    a12, a2, .Lbs_err       /* diff underflow */
    add     a11, a10, a2
    s32i    a11, sp, 32             /* diff_ptr += mix */

    l32i    a11, sp, 40             /* extra_ptr */
    l32i    a12, sp, 44             /* extra_end */
    sub     a13, a12, a11
    bltu    a13, a3, .Lbs_err       /* extra underflow */
    add     a12, a11, a3
    s32i    a12, sp, 40             /* extra_ptr += copy */
    j       .Lbs_apply_ops

.Lbs_raw_ptrs:
    /* Raw mode: diff follows ctrl immediately, then extra */
    l32i    a10, sp, 24             /* diff_src = ctrl_ptr */
    l32i    a12, sp, 28             /* patch_end */
    sub     a13, a12, a10
    bltu    a13, a2, .Lbs_err
    sub     a13, a13, a2
    bltu    a13, a3, .Lbs_err
    add     a11, a10, a2            /* extra_src = diff_src + mix */
    add     a12, a11, a3
    s32i    a12, sp, 24             /* next ctrl_ptr = extra_src + copy */

.Lbs_apply_ops:
    /* a10 = diff_src, a11 = extra_src, a2 = mix, a3 = copy */
    l32i    a8, sp, 8               /* new_out */
    l32i    a9, sp, 20              /* new_pos */
    add     a8, a8, a9              /* dst = new_out + new_pos */

    l32i    a12, sp, 0              /* old */
    l32i    a13, sp, 16             /* old_pos */
    add     a12, a12, a13           /* old_src = old + old_pos */

    /* Mix loop: dst[k] = (old_src[k] + diff_src[k]) & 0xFF */
    mov     a14, a2
    beqz    a14, .Lbs_mix_done
.Lbs_mix_loop:
    l8ui    a15, a12, 0
    l8ui    a4, a10, 0
    add     a15, a15, a4
    s8i     a15, a8, 0
    addi    a12, a12, 1
    addi    a10, a10, 1
    addi    a8, a8, 1
    addi    a14, a14, -1
    bnez    a14, .Lbs_mix_loop
.Lbs_mix_done:
    add     a13, a13, a2            /* old_pos += mix */
    add     a9, a9, a2              /* new_pos += mix */

    /* Copy loop: dst[k] = extra_src[k] */
    mov     a14, a3
    beqz    a14, .Lbs_copy_done
.Lbs_copy_loop:
    l8ui    a15, a11, 0
    s8i     a15, a8, 0
    addi    a11, a11, 1
    addi    a8, a8, 1
    addi    a14, a14, -1
    bnez    a14, .Lbs_copy_loop
.Lbs_copy_done:
    add     a9, a9, a3              /* new_pos += copy */
    s32i    a9, sp, 20              /* save new_pos */

    /* Apply signed 64-bit sign-magnitude seek (a6 = hi, a7 = lo) to old_pos (a13) */
    extui   a14, a6, 31, 1          /* sign bit */
    slli    a6, a6, 1
    srli    a6, a6, 1               /* clear sign bit -> magnitude_hi */
    bnez    a6, .Lbs_err            /* magnitude >= 2^32 always out of bounds */

    l32i    a8, sp, 4               /* old_len */
    bnez    a14, .Lbs_seek_neg

    /* Positive seek: old_pos + seek_lo <= old_len */
    sub     a15, a8, a13
    bltu    a15, a7, .Lbs_err
    add     a13, a13, a7
    j       .Lbs_seek_ok

.Lbs_seek_neg:
    /* Negative seek: seek_lo <= old_pos */
    bltu    a13, a7, .Lbs_err
    sub     a13, a13, a7

.Lbs_seek_ok:
    s32i    a13, sp, 16             /* save old_pos */
    j       .Lbs_loop

.Lbs_done:
    l32i    a2, sp, 20              /* return new_pos */
    retw.n

.Lbs_err:
    movi    a2, -1
    retw.n
    .size mc_bsdiff_apply, .-mc_bsdiff_apply
