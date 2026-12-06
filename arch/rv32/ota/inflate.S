/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * RFC 1951 DEFLATE, RFC 1950 zlib, Adler-32, IEEE CRC-32, and bsdiff40 Patcher
 *
 * Port of C:\projects\meshcore_rust\crates\meshcore\src\inflate.rs & ota.rs.
 *
 * Exports:
 *   mc_adler32(u32 state, const u8 *buf, u32 len) -> u32
 *   mc_crc32(u32 state, const u8 *buf, u32 len) -> u32
 *   mc_inflate_raw(const u8 *in, u32 in_len, u8 *out, u32 out_cap) -> i32
 *   mc_zlib_decompress(const u8 *in, u32 in_len, u8 *out, u32 out_cap) -> i32
 *   mc_bsdiff_apply(const u8 *old, u32 old_len, const u8 *patch, u32 patch_len,
 *                   u8 *new_out, u32 new_cap) -> i32
 *
 * Features:
 *   - Full RFC 1951 DEFLATE: BTYPE=00 stored, BTYPE=01 fixed, BTYPE=10 dynamic
 *   - Supports empty and 1-symbol zopfli distance trees (0.9.0-dev.28)
 *   - Full RFC 1950 zlib header validation (CM=8, CINFO<=7, FDICT=0, %31==0)
 *     and trailing big-endian Adler-32 verification
 *   - bsdiff40 apply supporting BOTH raw interleaved Rust `bsdiff` crate streams
 *     (matching meshcore::ota::Patcher) AND 3-stream "BSDIFF40" header format
 *     with 64-bit sign-magnitude `offtin` seek offsets
 *   - 100% reentrant (all state on stack, zero mutable globals)
 * ============================================================================ */

    .include "meshcore_consts.inc"

    .section .rodata.inflate, "a", @progbits
    .balign 4
cl_order:
    .byte 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15
    .balign 4
bsdiff40_magic:
    .ascii "BSDIFF40"

/* ============================================================================
 * mc_adler32(u32 state, const u8 *buf, u32 len) -> u32
 *   a0 = initial state (typically 1: s1=1, s2=0)
 *   a1 = buf
 *   a2 = len
 * ============================================================================ */
    .section .text.mc_adler32, "ax", @progbits
    .balign 4
    .globl mc_adler32
    .type mc_adler32, @function
mc_adler32:
    li   t3, 65521
    li   t4, 0xFFFF
    and  t0, a0, t4             /* s1 = state & 0xFFFF */
    srli t1, a0, 16             /* s2 = state >> 16 */
    remu t0, t0, t3
    remu t1, t1, t3
    beqz a2, .Ladler_done
    add  t2, a1, a2             /* end = buf + len */
.Ladler_loop:
    lbu  t5, 0(a1)
    addi a1, a1, 1
    add  t0, t0, t5
    bltu t0, t3, 1f
    sub  t0, t0, t3
1:
    add  t1, t1, t0
    bltu t1, t3, 2f
    sub  t1, t1, t3
2:
    bltu a1, t2, .Ladler_loop
.Ladler_done:
    slli t1, t1, 16
    or   a0, t1, t0
    ret
    .size mc_adler32, .-mc_adler32

/* ============================================================================
 * mc_crc32(u32 state, const u8 *buf, u32 len) -> u32
 *   IEEE 802.3 CRC-32 (poly 0xEDB88320). Pass state=0 for initial call.
 *   a0 = state
 *   a1 = buf
 *   a2 = len
 * ============================================================================ */
    .section .text.mc_crc32, "ax", @progbits
    .balign 4
    .globl mc_crc32
    .type mc_crc32, @function
mc_crc32:
    not  t0, a0                 /* crc = ~state */
    beqz a2, .Lcrc_done
    li   t3, 0xEDB88320
    add  t1, a1, a2             /* end = buf + len */
.Lcrc_byte:
    lbu  t2, 0(a1)
    addi a1, a1, 1
    xor  t0, t0, t2
    li   t4, 8
.Lcrc_bit:
    andi t5, t0, 1
    neg  t5, t5                 /* mask = -(crc & 1) */
    srli t0, t0, 1
    and  t5, t5, t3
    xor  t0, t0, t5
    addi t4, t4, -1
    bnez t4, .Lcrc_bit
    bltu a1, t1, .Lcrc_byte
.Lcrc_done:
    not  a0, t0                 /* return ~crc */
    ret
    .size mc_crc32, .-mc_crc32

/* ============================================================================
 * Internal Huffman helpers for DEFLATE
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * build_tree(const u8 *lengths, u32 nsyms, u16 *counts16, u16 *syms, u32 mode)
 *            -> i32 max_len_or_neg1
 *   a0 = lengths (u8[nsyms])
 *   a1 = nsyms
 *   a2 = counts (u16[16])
 *   a3 = syms   (u16[nsyms])
 *   a4 = mode   (0=complete only, 1=allow single 1-bit, 2=allow empty or single 1-bit)
 * ---------------------------------------------------------------------------- */
    .section .text.inflate_core, "ax", @progbits
    .balign 4
    .type inflate_build_tree, @function
inflate_build_tree:
    /* Stack: 32 bytes for offsets[16] (u16[16]) + 16 bytes saved regs = 48 (16B aligned) */
    addi sp, sp, -48
    sw   s0, 32(sp)
    sw   s1, 36(sp)
    sw   s2, 40(sp)
    sw   s3, 44(sp)

    /* Zero counts[0..15] (32 bytes = 8 words) */
    sw   zero,  0(a2)
    sw   zero,  4(a2)
    sw   zero,  8(a2)
    sw   zero, 12(a2)
    sw   zero, 16(a2)
    sw   zero, 20(a2)
    sw   zero, 24(a2)
    sw   zero, 28(a2)

    li   t0, 0                  /* max_len = 0 */
    li   t1, 0                  /* total = 0 */
    li   t2, 0                  /* i = 0 */
    li   t6, 15
.Lbt_count_loop:
    bgeu t2, a1, .Lbt_count_done
    add  t3, a0, t2
    lbu  t4, 0(t3)              /* len = lengths[i] */
    bgtu t4, t6, .Lbt_err       /* len > 15 -> invalid */
    beqz t4, .Lbt_count_next
    slli t3, t4, 1
    add  t3, a2, t3
    lhu  t5, 0(t3)
    addi t5, t5, 1
    sh   t5, 0(t3)              /* counts[len]++ */
    addi t1, t1, 1              /* total++ */
    bleu t4, t0, .Lbt_count_next
    mv   t0, t4                 /* max_len = len */
.Lbt_count_next:
    addi t2, t2, 1
    j    .Lbt_count_loop

.Lbt_count_done:
    bnez t1, .Lbt_nonempty
    /* total == 0: ok only if mode >= 2 */
    li   t3, 2
    bltu a4, t3, .Lbt_err
    li   a0, 0                  /* max_len = 0 */
    j    .Lbt_ret

.Lbt_nonempty:
    /* Check completeness: left = 1; for l=1..max_len: left = (left<<1) - counts[l] */
    li   t2, 1                  /* left = 1 */
    li   t3, 1                  /* l = 1 */
.Lbt_chk_loop:
    bgtu t3, t0, .Lbt_chk_done
    slli t2, t2, 1
    slli t4, t3, 1
    add  t4, a2, t4
    lhu  t5, 0(t4)
    sub  t2, t2, t5
    bltz t2, .Lbt_err           /* oversubscribed */
    addi t3, t3, 1
    j    .Lbt_chk_loop

.Lbt_chk_done:
    beqz t2, .Lbt_build_off     /* left == 0 -> complete tree */
    /* left > 0: allowed ONLY if mode >= 1 && total == 1 && counts[1] == 1 */
    beqz a4, .Lbt_err
    li   t3, 1
    bne  t1, t3, .Lbt_err
    lhu  t4, 2(a2)              /* counts[1] */
    bne  t4, t3, .Lbt_err

.Lbt_build_off:
    /* offsets[1..max_len] prefix sums on stack sp[0..31] */
    li   t2, 0                  /* sum = 0 */
    li   t3, 1                  /* l = 1 */
.Lbt_off_loop:
    bgtu t3, t0, .Lbt_off_done
    slli t4, t3, 1
    add  t5, sp, t4
    sh   t2, 0(t5)              /* offsets[l] = sum */
    add  t5, a2, t4
    lhu  t5, 0(t5)
    add  t2, t2, t5             /* sum += counts[l] */
    addi t3, t3, 1
    j    .Lbt_off_loop

.Lbt_off_done:
    /* Populate syms[] */
    li   t2, 0                  /* sym = 0 */
.Lbt_sym_loop:
    bgeu t2, a1, .Lbt_ok
    add  t3, a0, t2
    lbu  t4, 0(t3)              /* len = lengths[sym] */
    beqz t4, .Lbt_sym_next
    slli t4, t4, 1
    add  t5, sp, t4             /* &offsets[len] */
    lhu  s0, 0(t5)              /* slot = offsets[len] */
    addi s1, s0, 1
    sh   s1, 0(t5)              /* offsets[len]++ */
    slli s0, s0, 1
    add  s0, a3, s0
    sh   t2, 0(s0)              /* syms[slot] = sym */
.Lbt_sym_next:
    addi t2, t2, 1
    j    .Lbt_sym_loop

.Lbt_ok:
    mv   a0, t0                 /* return max_len */
    j    .Lbt_ret

.Lbt_err:
    li   a0, -1

.Lbt_ret:
    lw   s0, 32(sp)
    lw   s1, 36(sp)
    lw   s2, 40(sp)
    lw   s3, 44(sp)
    addi sp, sp, 48
    ret
    .size inflate_build_tree, .-inflate_build_tree

/* ----------------------------------------------------------------------------
 * Internal: inflate_core(const u8 *in, u32 in_len, u8 *out, u32 out_cap, u32 zlib)
 *           -> i32 out_len_or_neg1
 *
 * Register allocation inside inflate_core:
 *   s0  = in_ptr
 *   s1  = in_end
 *   s2  = out_base
 *   s3  = out_pos
 *   s4  = out_cap
 *   s5  = bitbuf (u32)
 *   s6  = bitcnt (0..32)
 *   s7  = lit_max
 *   s8  = dist_max
 *   s9  = zlib_flag
 *   s10 = bfinal
 *   s11 = scratch (hlit/hdist/total/len)
 *
 * Stack frame (1088 bytes, 16-byte aligned):
 *   +0..+31     : lit_counts[16]  (u16[16], 32B)
 *   +32..+607   : lit_syms[288]   (u16[288], 576B)
 *   +608..+639  : dist_counts[16] (u16[16], 32B)
 *   +640..+703  : dist_syms[32]   (u16[32], 64B)
 *   +704..+1023 : code_lengths[320] (u8[320], 320B)
 *   +1024..+1031: local vars (hlit at +1024, hdist at +1028)
 *   +1032..+1087: saved ra, s0..s11 (13 words = 52B + 4B pad)
 * ---------------------------------------------------------------------------- */
    .equ INF_LIT_COUNTS,  0
    .equ INF_LIT_SYMS,    32
    .equ INF_DIST_COUNTS, 608
    .equ INF_DIST_SYMS,   640
    .equ INF_CODE_LENS,   704
    .equ INF_HLIT,        1024
    .equ INF_HDIST,       1028
    .equ INF_STREAM,      1032
    .equ INF_ADLER,       1036
    .equ INF_FLUSHED,     1040
    .equ INF_IO_EOF,      1044
    .equ INF_SAVED,       1048
    .equ INF_FRAME,       1104

    .balign 4
    .type inflate_core, @function
inflate_core:
    addi sp, sp, -INF_FRAME
    sw   ra,  (INF_SAVED +  0)(sp)
    sw   s0,  (INF_SAVED +  4)(sp)
    sw   s1,  (INF_SAVED +  8)(sp)
    sw   s2,  (INF_SAVED + 12)(sp)
    sw   s3,  (INF_SAVED + 16)(sp)
    sw   s4,  (INF_SAVED + 20)(sp)
    sw   s5,  (INF_SAVED + 24)(sp)
    sw   s6,  (INF_SAVED + 28)(sp)
    sw   s7,  (INF_SAVED + 32)(sp)
    sw   s8,  (INF_SAVED + 36)(sp)
    sw   s9,  (INF_SAVED + 40)(sp)
    sw   s10, (INF_SAVED + 44)(sp)
    sw   s11, (INF_SAVED + 48)(sp)

    sw   a5, INF_STREAM(sp)
    li   t0, 1
    sw   t0, INF_ADLER(sp)
    sw   zero, INF_FLUSHED(sp)
    sw   zero, INF_IO_EOF(sp)

    mv   s0, a0                 /* in_ptr */
    add  s1, a0, a1             /* in_end */
    mv   s2, a2                 /* out_base */
    li   s3, 0                  /* out_pos = 0 */
    mv   s4, a3                 /* out_cap */
    li   s5, 0                  /* bitbuf = 0 */
    li   s6, 0                  /* bitcnt = 0 */
    li   s7, 0                  /* lit_max = 0 */
    li   s8, 0                  /* dist_max = 0 */
    mv   s9, a4                 /* zlib_flag */
    li   s10, 0                 /* bfinal = 0 */

    /* If zlib mode, validate RFC 1950 2-byte header */
    beqz s9, .Linf_block_loop
    li   a0, 16
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    andi t0, a0, 0xFF           /* cmf */
    srli t1, a0, 8              /* flg */
    andi t2, t0, 0x0F           /* CM */
    li   t3, 8
    bne  t2, t3, .Linf_fail     /* CM must be 8 (DEFLATE) */
    srli t2, t0, 4              /* CINFO */
    li   t3, 7
    bgtu t2, t3, .Linf_fail     /* CINFO <= 7 (max 32K window) */
    andi t2, t1, 0x20           /* FDICT */
    bnez t2, .Linf_fail         /* preset dictionary unsupported */
    slli t2, t0, 8
    or   t2, t2, t1             /* (cmf << 8) | flg */
    li   t3, 31
    remu t2, t2, t3
    bnez t2, .Linf_fail         /* FCHECK % 31 != 0 */

/* --- Main DEFLATE block loop --- */
.Linf_block_loop:
    li   a0, 3
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    andi s10, a0, 1             /* bfinal */
    srli t0, a0, 1              /* btype */
    beqz t0, .Linf_stored
    li   t1, 1
    beq  t0, t1, .Linf_fixed
    li   t1, 2
    beq  t0, t1, .Linf_dynamic
    j    .Linf_fail             /* btype == 3 invalid */

/* --- BTYPE = 00: Stored (uncompressed) block --- */
.Linf_stored:
    /* Byte-align bit stream */
    andi t0, s6, 7
    srl  s5, s5, t0
    sub  s6, s6, t0

    li   a0, 16
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    mv   s11, a0                /* len */

    li   a0, 16
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    xor  t0, s11, a0
    li   t1, 0xFFFF
    bne  t0, t1, .Linf_fail     /* len != ~nlen */

    /* Check output room: out_pos + len <= out_cap */
    sub  t0, s4, s3
    bgtu s11, t0, .Linf_fail

    beqz s11, .Linf_block_end
.Linf_stored_copy:
    li   a0, 8
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    lw   t1, INF_STREAM(sp)
    bnez t1, .Linf_stored_st
    add  t0, s2, s3
    sb   a0, 0(t0)
    addi s3, s3, 1
    addi s11, s11, -1
    bnez s11, .Linf_stored_copy
    j    .Linf_block_end
.Linf_stored_st:
    li   t0, 0x7FFF
    and  t0, s3, t0
    add  t0, s2, t0
    sb   a0, 0(t0)
    addi s3, s3, 1
    slli t0, s3, 20
    bnez t0, 1f
    jal  ra, .Linf_flush_stream
    bltz a0, .Linf_fail
1:
    addi s11, s11, -1
    bnez s11, .Linf_stored_copy
    j    .Linf_block_end

/* --- BTYPE = 01: Fixed Huffman block --- */
.Linf_fixed:
    addi t0, sp, INF_CODE_LENS
    li   t1, 0
    li   t2, 144
    li   t3, 8
1:
    add  t4, t0, t1
    sb   t3, 0(t4)
    addi t1, t1, 1
    bltu t1, t2, 1b
    li   t2, 256
    li   t3, 9
2:
    add  t4, t0, t1
    sb   t3, 0(t4)
    addi t1, t1, 1
    bltu t1, t2, 2b
    li   t2, 280
    li   t3, 7
3:
    add  t4, t0, t1
    sb   t3, 0(t4)
    addi t1, t1, 1
    bltu t1, t2, 3b
    li   t2, 288
    li   t3, 8
4:
    add  t4, t0, t1
    sb   t3, 0(t4)
    addi t1, t1, 1
    bltu t1, t2, 4b

    addi a0, sp, INF_CODE_LENS
    li   a1, 288
    addi a2, sp, INF_LIT_COUNTS
    addi a3, sp, INF_LIT_SYMS
    li   a4, 0
    call inflate_build_tree
    bltz a0, .Linf_fail
    mv   s7, a0                 /* lit_max */

    addi t0, sp, INF_CODE_LENS
    li   t1, 0
    li   t2, 32
    li   t3, 5
5:
    add  t4, t0, t1
    sb   t3, 0(t4)
    addi t1, t1, 1
    bltu t1, t2, 5b

    addi a0, sp, INF_CODE_LENS
    li   a1, 32
    addi a2, sp, INF_DIST_COUNTS
    addi a3, sp, INF_DIST_SYMS
    li   a4, 0
    call inflate_build_tree
    bltz a0, .Linf_fail
    mv   s8, a0                 /* dist_max */
    j    .Linf_decode_loop

/* --- BTYPE = 10: Dynamic Huffman block --- */
.Linf_dynamic:
    li   a0, 14
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail

    andi t0, a0, 0x1F
    addi t0, t0, 257            /* hlit */
    srli t1, a0, 5
    andi t1, t1, 0x1F
    addi t1, t1, 1              /* hdist */
    srli t2, a0, 10
    andi t2, t2, 0x0F
    addi t2, t2, 4              /* hclen */

    li   t3, 286
    bgtu t0, t3, .Linf_fail
    li   t3, 30
    bgtu t1, t3, .Linf_fail

    sw   t0, INF_HLIT(sp)
    sw   t1, INF_HDIST(sp)
    mv   s11, t2                /* hclen */

    /* Zero code_lengths[0..18] */
    addi t0, sp, INF_CODE_LENS
    li   t1, 0
    li   t2, 19
1:
    add  t3, t0, t1
    sb   zero, 0(t3)
    addi t1, t1, 1
    bltu t1, t2, 1b

    /* Read hclen 3-bit code lengths into cl_order[i] */
    li   s7, 0                  /* i = 0 */
.Linf_cl_loop:
    bgeu s7, s11, .Linf_cl_done
    li   a0, 3
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    la   t0, cl_order
    add  t0, t0, s7
    lbu  t0, 0(t0)              /* cl_order[i] */
    addi t1, sp, INF_CODE_LENS
    add  t1, t1, t0
    sb   a0, 0(t1)
    addi s7, s7, 1
    j    .Linf_cl_loop

.Linf_cl_done:
    /* Build code-length tree into lit_counts / lit_syms[..19] */
    addi a0, sp, INF_CODE_LENS
    li   a1, 19
    addi a2, sp, INF_LIT_COUNTS
    addi a3, sp, INF_LIT_SYMS
    li   a4, 0
    call inflate_build_tree
    bltz a0, .Linf_fail
    mv   s7, a0                 /* cl_max */

    /* Decode hlit + hdist code lengths */
    lw   t0, INF_HLIT(sp)
    lw   t1, INF_HDIST(sp)
    add  s11, t0, t1            /* total = hlit + hdist */
    li   s8, 0                  /* idx = 0 */

.Linf_tl_loop:
    bgeu s8, s11, .Linf_tl_done
    addi a0, sp, INF_LIT_COUNTS
    addi a1, sp, INF_LIT_SYMS
    mv   a2, s7                 /* cl_max */
    jal  ra, .Ldecode_sym
    bltz a0, .Linf_fail

    li   t0, 16
    bgeu a0, t0, .Linf_tl_rle
    /* Literal code length 0..15 */
    addi t1, sp, INF_CODE_LENS
    add  t1, t1, s8
    sb   a0, 0(t1)
    addi s8, s8, 1
    j    .Linf_tl_loop

.Linf_tl_rle:
    beq  a0, t0, .Linf_rle16
    li   t0, 17
    beq  a0, t0, .Linf_rle17
    li   t0, 18
    beq  a0, t0, .Linf_rle18
    j    .Linf_fail

.Linf_rle16:
    beqz s8, .Linf_fail         /* cannot repeat before idx 0 */
    addi t1, sp, INF_CODE_LENS
    add  t1, t1, s8
    lbu  t6, -1(t1)             /* val = code_lengths[idx - 1] */
    li   a0, 2
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    addi t2, a0, 3              /* count = 3 + take(2) */
    j    .Linf_rle_fill

.Linf_rle17:
    li   t6, 0                  /* val = 0 */
    li   a0, 3
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    addi t2, a0, 3              /* count = 3 + take(3) */
    j    .Linf_rle_fill

.Linf_rle18:
    li   t6, 0                  /* val = 0 */
    li   a0, 7
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    addi t2, a0, 11             /* count = 11 + take(7) */

.Linf_rle_fill:
    /* Note: .Ltake_bits preserves t6? NO! Reload/keep val safely!
       Wait: .Ltake_bits only uses t0..t3, NOT t6! Double-checked below. */
    add  t3, s8, t2
    bgtu t3, s11, .Linf_fail    /* idx + count > total */
    addi t1, sp, INF_CODE_LENS
    add  t1, t1, s8
.Linf_rle_loop:
    sb   t6, 0(t1)
    addi t1, t1, 1
    addi s8, s8, 1
    addi t2, t2, -1
    bnez t2, .Linf_rle_loop
    j    .Linf_tl_loop

.Linf_tl_done:
    /* End-of-block symbol 256 must have non-zero length */
    addi t0, sp, INF_CODE_LENS
    lbu  t1, 256(t0)
    beqz t1, .Linf_fail

    /* Build lit/len tree (mode=1: allow single 1-bit code) */
    addi a0, sp, INF_CODE_LENS
    lw   a1, INF_HLIT(sp)
    addi a2, sp, INF_LIT_COUNTS
    addi a3, sp, INF_LIT_SYMS
    li   a4, 1
    call inflate_build_tree
    bltz a0, .Linf_fail
    mv   s7, a0                 /* lit_max */

    /* Build distance tree (mode=2: allow empty or single 1-bit zopfli code!) */
    lw   t0, INF_HLIT(sp)
    addi a0, sp, INF_CODE_LENS
    add  a0, a0, t0
    lw   a1, INF_HDIST(sp)
    addi a2, sp, INF_DIST_COUNTS
    addi a3, sp, INF_DIST_SYMS
    li   a4, 2
    call inflate_build_tree
    bltz a0, .Linf_fail
    mv   s8, a0                 /* dist_max */

/* --- Huffman symbol decode loop --- */
.Linf_decode_loop:
    addi a0, sp, INF_LIT_COUNTS
    addi a1, sp, INF_LIT_SYMS
    mv   a2, s7                 /* lit_max */
    jal  ra, .Ldecode_sym
    bltz a0, .Linf_fail

    li   t0, 256
    bltu a0, t0, .Linf_emit_lit
    beq  a0, t0, .Linf_block_end
    li   t1, 285
    bgtu a0, t1, .Linf_fail

    /* Length symbol 257..285 */
    addi t0, a0, -257           /* idx = sym - 257 */
    li   t1, 28
    beq  t0, t1, .Linf_len_258
    li   t1, 8
    bltu t0, t1, .Linf_len_short
    /* idx >= 8: extra = (idx - 4) >> 2, base = ((4 | (idx & 3)) << extra) + 3 */
    addi t2, t0, -4
    srli t2, t2, 2              /* extra */
    andi t3, t0, 3
    ori  t3, t3, 4
    sll  t3, t3, t2
    addi s11, t3, 3             /* base */
    mv   a0, t2
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    add  s11, s11, a0           /* match_len */
    j    .Linf_match_dist

.Linf_len_258:
    li   s11, 258
    j    .Linf_match_dist

.Linf_len_short:
    addi s11, t0, 3             /* base = idx + 3, extra = 0 */

.Linf_match_dist:
    addi a0, sp, INF_DIST_COUNTS
    addi a1, sp, INF_DIST_SYMS
    mv   a2, s8                 /* dist_max */
    jal  ra, .Ldecode_sym
    bltz a0, .Linf_fail
    li   t0, 30
    bgeu a0, t0, .Linf_fail     /* dsym >= 30 invalid */

    li   t0, 4
    bltu a0, t0, .Linf_dist_short
    /* dsym >= 4: extra = (dsym - 2) >> 1, base = ((2 | (dsym & 1)) << extra) + 1 */
    addi t2, a0, -2
    srli t2, t2, 1              /* extra */
    andi t3, a0, 1
    ori  t3, t3, 2
    sll  t3, t3, t2
    addi t6, t3, 1              /* dbase (preserved by .Ltake_bits!) */
    mv   a0, t2
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    add  t0, t6, a0             /* dist */
    j    .Linf_copy_match

.Linf_dist_short:
    addi t0, a0, 1              /* dist = dsym + 1 */

.Linf_copy_match:
    beqz t0, .Linf_fail         /* dist == 0 invalid */
    bgtu t0, s3, .Linf_fail     /* dist > out_pos (before output start) */
    li   t1, 32768
    bgtu t0, t1, .Linf_fail     /* dist > 32 KiB */
    sub  t1, s4, s3             /* remaining out cap */
    bgtu s11, t1, .Linf_fail    /* match overflows out_cap */

    /* Byte-by-byte LZ77 copy (supports overlapping RLE dist < len) */
    lw   t1, INF_STREAM(sp)
    bnez t1, .Linf_lz_stream
    add  t1, s2, s3             /* dst = out + out_pos */
    sub  t2, t1, t0             /* src = dst - dist */
    add  s3, s3, s11            /* out_pos += match_len */
.Linf_lz_loop:
    lbu  t3, 0(t2)
    sb   t3, 0(t1)
    addi t2, t2, 1
    addi t1, t1, 1
    addi s11, s11, -1
    bnez s11, .Linf_lz_loop
    j    .Linf_decode_loop

.Linf_lz_stream:
    sub  t2, s3, t0             /* src_idx = out_pos - dist */
    li   t4, 0x7FFF
.Linf_lz_st_loop:
    and  t5, t2, t4
    add  t5, s2, t5
    lbu  t3, 0(t5)
    and  t5, s3, t4
    add  t5, s2, t5
    sb   t3, 0(t5)
    addi t2, t2, 1
    addi s3, s3, 1
    slli t5, s3, 20
    bnez t5, 1f
    jal  ra, .Linf_flush_stream
    bltz a0, .Linf_fail
1:
    addi s11, s11, -1
    bnez s11, .Linf_lz_st_loop
    j    .Linf_decode_loop

.Linf_emit_lit:
    bgeu s3, s4, .Linf_fail     /* output buffer full */
    lw   t1, INF_STREAM(sp)
    bnez t1, .Linf_emit_lit_st
    add  t0, s2, s3
    sb   a0, 0(t0)
    addi s3, s3, 1
    j    .Linf_decode_loop
.Linf_emit_lit_st:
    li   t0, 0x7FFF
    and  t0, s3, t0
    add  t0, s2, t0
    sb   a0, 0(t0)
    addi s3, s3, 1
    slli t0, s3, 20
    bnez t0, .Linf_decode_loop
    jal  ra, .Linf_flush_stream
    bltz a0, .Linf_fail
    j    .Linf_decode_loop

.Linf_block_end:
    beqz s10, .Linf_block_loop

    /* Stream finished! If zlib mode, verify trailing big-endian Adler-32 */
    beqz s9, .Linf_done_ok

    /* If streaming mode, flush final partial page before checking Adler-32 */
    lw   t0, INF_STREAM(sp)
    beqz t0, .Linf_adler_align
    jal  ra, .Linf_flush_stream
    bltz a0, .Linf_fail
    lw   t0, INF_IO_EOF(sp)
    li   t1, 2
    beq  t0, t1, .Linf_fail

.Linf_adler_align:
    /* Align bit stream to byte boundary */
    andi t0, s6, 7
    srl  s5, s5, t0
    sub  s6, s6, t0

    /* Read 4-byte big-endian Adler-32 */
    li   a0, 16
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    /* a0 has byte0 in [7:0], byte1 in [15:8] -> big-endian hi16 = (b0<<8)|b1 */
    andi t0, a0, 0xFF
    slli t0, t0, 24
    srli t1, a0, 8
    slli t1, t1, 16
    or   s11, t0, t1

    li   a0, 16
    jal  ra, .Ltake_bits
    bltz a0, .Linf_fail
    andi t0, a0, 0xFF
    slli t0, t0, 8
    srli t1, a0, 8
    or   t0, t0, t1
    or   s11, s11, t0           /* expected Adler-32 */

    lw   t0, INF_STREAM(sp)
    beqz t0, .Linf_adler_linear
    lw   t0, INF_IO_EOF(sp)
    li   t1, 2
    beq  t0, t1, .Linf_fail
    lw   a0, INF_ADLER(sp)
    bne  a0, s11, .Linf_fail
    j    .Linf_done_ok

.Linf_adler_linear:
    li   a0, 1
    mv   a1, s2                 /* out_base */
    mv   a2, s3                 /* out_pos */
    call mc_adler32
    bne  a0, s11, .Linf_fail    /* Adler-32 mismatch! */

.Linf_done_ok:
    mv   a0, s3                 /* return out_pos */
    j    .Linf_epilogue

.Linf_fail:
    li   a0, -1

.Linf_epilogue:
    lw   ra,  (INF_SAVED +  0)(sp)
    lw   s0,  (INF_SAVED +  4)(sp)
    lw   s1,  (INF_SAVED +  8)(sp)
    lw   s2,  (INF_SAVED + 12)(sp)
    lw   s3,  (INF_SAVED + 16)(sp)
    lw   s4,  (INF_SAVED + 20)(sp)
    lw   s5,  (INF_SAVED + 24)(sp)
    lw   s6,  (INF_SAVED + 28)(sp)
    lw   s7,  (INF_SAVED + 32)(sp)
    lw   s8,  (INF_SAVED + 36)(sp)
    lw   s9,  (INF_SAVED + 40)(sp)
    lw   s10, (INF_SAVED + 44)(sp)
    lw   s11, (INF_SAVED + 48)(sp)
    addi sp, sp, INF_FRAME
    ret

/* ----------------------------------------------------------------------------
 * Internal leaf helper: .Ltake_bits(a0 = n in 0..16) -> a0 = value or -1
 * Uses ONLY t0..t3 (PRESERVES t4..t6, s0..s11).
 * ---------------------------------------------------------------------------- */
.Ltake_bits:
    /* Refill while bitcnt <= 24 && (in_ptr < in_end || stream_refill) */
    li   t0, 24
.Ltb_refill:
    bgtu s6, t0, .Ltb_ready
    bltu s0, s1, .Ltb_load
    lw   t1, INF_STREAM(sp)
    beqz t1, .Ltb_ready
    mv   t1, ra
    jal  ra, .Linf_refill_stream
    mv   ra, t1
    bgeu s0, s1, .Ltb_ready
.Ltb_load:
    lbu  t1, 0(s0)
    addi s0, s0, 1
    sll  t1, t1, s6
    or   s5, s5, t1
    addi s6, s6, 8
    j    .Ltb_refill
.Ltb_ready:
    bltu s6, a0, .Ltb_eof
    li   t1, 1
    sll  t1, t1, a0
    addi t1, t1, -1             /* mask = (1 << n) - 1 */
    and  t2, s5, t1             /* val */
    srl  s5, s5, a0
    sub  s6, s6, a0
    mv   a0, t2
    ret
.Ltb_eof:
    li   a0, -1
    ret

/* ----------------------------------------------------------------------------
 * Internal leaf helper: .Ldecode_sym(a0=counts, a1=syms, a2=max_len) -> a0=sym or -1
 * Uses t0..t6, a0..a4. Updates s0/s5/s6 on refill & consumption.
 * ---------------------------------------------------------------------------- */
.Ldecode_sym:
    beqz a2, .Lds_err           /* empty tree (e.g. zopfli empty dist tree) */
    /* Refill while bitcnt <= 24 && (in_ptr < in_end || stream_refill) */
    li   t0, 24
.Lds_refill:
    bgtu s6, t0, .Lds_go
    bltu s0, s1, .Lds_load
    lw   t1, INF_STREAM(sp)
    beqz t1, .Lds_go
    mv   t1, ra
    jal  ra, .Linf_refill_stream
    mv   ra, t1
    bgeu s0, s1, .Lds_go
.Lds_load:
    lbu  t1, 0(s0)
    addi s0, s0, 1
    sll  t1, t1, s6
    or   s5, s5, t1
    addi s6, s6, 8
    j    .Lds_refill

.Lds_go:
    li   t0, 0                  /* code = 0 */
    li   t1, 0                  /* first = 0 */
    li   t2, 0                  /* index = 0 */
    mv   t3, s5                 /* bits = bitbuf */
    li   t4, 1                  /* len = 1 */
.Lds_loop:
    bgtu t4, a2, .Lds_err
    bltu s6, t4, .Lds_err       /* need more bits -> truncated */
    andi t5, t3, 1
    or   t0, t0, t5             /* code |= bits & 1 */
    srli t3, t3, 1              /* bits >>= 1 */
    slli t5, t4, 1
    add  t5, a0, t5
    lhu  t6, 0(t5)              /* count = counts[len] */
    add  a3, t1, t6             /* first + count */
    bgeu t0, a3, .Lds_next
    /* Match found! Consume len bits, return syms[index + (code - first)] */
    srl  s5, s5, t4
    sub  s6, s6, t4
    sub  t0, t0, t1             /* code - first */
    add  t2, t2, t0             /* index + (code - first) */
    slli t2, t2, 1
    add  t2, a1, t2
    lhu  a0, 0(t2)
    ret

.Lds_next:
    add  t2, t2, t6             /* index += count */
    slli t1, a3, 1              /* first = (first + count) << 1 */
    slli t0, t0, 1              /* code <<= 1 */
    addi t4, t4, 1
    j    .Lds_loop

.Lds_err:
    li   a0, -1
    ret

/* ----------------------------------------------------------------------------
 * Internal helper: .Linf_refill_stream (called from .Ltake_bits / .Ldecode_sym)
 *   Preserves a0..a2, t0, t1 (caller ra!), t4..t6, and s2..s11.
 *   Updates s0 = in_buf, s1 = in_buf + n (or sets INF_IO_EOF = 1/2).
 * ---------------------------------------------------------------------------- */
.Linf_refill_stream:
    addi sp, sp, -48
    sw   ra,  0(sp)
    sw   a0,  4(sp)
    sw   a1,  8(sp)
    sw   a2, 12(sp)
    sw   t0, 16(sp)
    sw   t1, 20(sp)
    sw   t4, 24(sp)
    sw   t5, 28(sp)
    sw   t6, 32(sp)

    lw   t2, (INF_IO_EOF + 48)(sp)
    bnez t2, .Lirs_ret
    lw   t2, (INF_STREAM + 48)(sp)
    lw   t3, 0(t2)              /* read_fn */
    lw   a0, 4(t2)              /* read_ctx */
    lw   a1, 20(t2)             /* in_buf */
    lw   a2, 24(t2)             /* in_buf_cap */
    jalr ra, t3, 0
    bgtz a0, .Lirs_got
    li   t2, 1
    bgez a0, 1f
    li   t2, 2
1:  sw   t2, (INF_IO_EOF + 48)(sp)
    j    .Lirs_ret
.Lirs_got:
    lw   t2, (INF_STREAM + 48)(sp)
    lw   s0, 20(t2)             /* in_ptr = in_buf */
    add  s1, s0, a0             /* in_end = in_buf + n */
.Lirs_ret:
    lw   ra,  0(sp)
    lw   a0,  4(sp)
    lw   a1,  8(sp)
    lw   a2, 12(sp)
    lw   t0, 16(sp)
    lw   t1, 20(sp)
    lw   t4, 24(sp)
    lw   t5, 28(sp)
    lw   t6, 32(sp)
    addi sp, sp, 48
    ret

/* ----------------------------------------------------------------------------
 * Internal helper: .Linf_flush_stream
 *   Flushes ring[flushed..s3) to Adler-32 + st->write_fn.
 *   Preserves t2, t4, and s0..s11. Returns a0 = 0 (ok) or -1 (err).
 * ---------------------------------------------------------------------------- */
.Linf_flush_stream:
    addi sp, sp, -32
    sw   ra,  0(sp)
    sw   t2,  4(sp)
    sw   t4,  8(sp)
    lw   t0, (INF_FLUSHED + 32)(sp)
    sub  t1, s3, t0             /* chunk_len */
    beqz t1, .Lifs_ok
    li   t3, 0x7FFF
    and  t0, t0, t3
    add  t0, s2, t0             /* chunk_ptr */
    sw   t0, 12(sp)
    sw   t1, 16(sp)
    lw   a0, (INF_ADLER + 32)(sp)
    mv   a1, t0
    mv   a2, t1
    call mc_adler32
    sw   a0, (INF_ADLER + 32)(sp)
    lw   t2, (INF_STREAM + 32)(sp)
    lw   t3, 8(t2)              /* write_fn */
    lw   a0, 12(t2)             /* write_ctx */
    lw   a1, 12(sp)             /* chunk_ptr */
    lw   a2, 16(sp)             /* chunk_len */
    jalr ra, t3, 0
    bltz a0, .Lifs_err
    sw   s3, (INF_FLUSHED + 32)(sp)
.Lifs_ok:
    li   a0, 0
    j    .Lifs_ret
.Lifs_err:
    li   a0, -1
.Lifs_ret:
    lw   ra,  0(sp)
    lw   t2,  4(sp)
    lw   t4,  8(sp)
    addi sp, sp, 32
    ret
    .size inflate_core, .-inflate_core

/* ============================================================================
 * mc_inflate_raw(const u8 *in, u32 in_len, u8 *out, u32 out_cap) -> i32
 * ============================================================================ */
    .section .text.mc_inflate_raw, "ax", @progbits
    .balign 4
    .globl mc_inflate_raw
    .type mc_inflate_raw, @function
mc_inflate_raw:
    li   a4, 0
    li   a5, 0
    tail inflate_core
    .size mc_inflate_raw, .-mc_inflate_raw

/* ============================================================================
 * mc_zlib_decompress(const u8 *in, u32 in_len, u8 *out, u32 out_cap) -> i32
 * ============================================================================ */
    .section .text.mc_zlib_decompress, "ax", @progbits
    .balign 4
    .globl mc_zlib_decompress
    .type mc_zlib_decompress, @function
mc_zlib_decompress:
    li   a4, 1
    li   a5, 0
    tail inflate_core
    .size mc_zlib_decompress, .-mc_zlib_decompress

/* ============================================================================
 * mc_zlib_inflate_stream(const McZlibStream *st) -> i32 total_out_or_neg1
 * ============================================================================ */
    .section .text.mc_zlib_inflate_stream, "ax", @progbits
    .balign 4
    .globl mc_zlib_inflate_stream
    .type mc_zlib_inflate_stream, @function
mc_zlib_inflate_stream:
    beqz a0, .Lzis_err
    lw   t0, 0(a0)              /* read_fn */
    beqz t0, .Lzis_err
    lw   t0, 8(a0)              /* write_fn */
    beqz t0, .Lzis_err
    lw   a2, 16(a0)             /* ring (32 KiB) */
    beqz a2, .Lzis_err
    lw   t1, 20(a0)             /* in_buf */
    beqz t1, .Lzis_err
    lw   t0, 24(a0)             /* in_buf_cap */
    beqz t0, .Lzis_err
    lw   a3, 28(a0)             /* max_out */
    bnez a3, 1f
    li   a3, 0x7FFFFFFF
1:  bltz a3, .Lzis_err
    mv   a5, a0                 /* stream = st */
    mv   a0, t1                 /* in = in_buf */
    li   a1, 0                  /* in_len = 0 (force refill) */
    li   a4, 1                  /* zlib_flag = 1 */
    tail inflate_core
.Lzis_err:
    li   a0, -1
    ret
    .size mc_zlib_inflate_stream, .-mc_zlib_inflate_stream

/* ============================================================================
 * mc_bsdiff_apply(const u8 *old, u32 old_len, const u8 *patch, u32 patch_len,
 *                 u8 *new_out, u32 new_cap) -> i32 new_len_or_neg1
 *
 * Supports BOTH:
 *   1. Raw interleaved bsdiff stream (Rust `bsdiff` crate / meshcore::ota::Patcher):
 *      Repeating `[mix u64 LE][copy u64 LE][seek i64 sign-mag LE][diff mix][extra copy]`
 *   2. Classic 3-stream "BSDIFF40" header format (uncompressed streams):
 *      `["BSDIFF40"][ctrl_len u64][diff_len u64][new_size u64][ctrl][diff][extra]`
 * ============================================================================ */
    .section .text.mc_bsdiff_apply, "ax", @progbits
    .balign 4
    .globl mc_bsdiff_apply
    .type mc_bsdiff_apply, @function
mc_bsdiff_apply:
    addi sp, sp, -80
    sw   ra,  0(sp)
    sw   s0,  4(sp)
    sw   s1,  8(sp)
    sw   s2, 12(sp)
    sw   s3, 16(sp)
    sw   s4, 20(sp)
    sw   s5, 24(sp)
    sw   s6, 28(sp)
    sw   s7, 32(sp)
    sw   s8, 36(sp)
    sw   s9, 40(sp)
    sw   s10, 44(sp)
    sw   s11, 48(sp)

    mv   s0, a0                 /* old */
    mv   s1, a1                 /* old_len */
    mv   s2, a2                 /* patch */
    mv   s3, a3                 /* patch_len */
    mv   s4, a4                 /* new_out */
    mv   s5, a5                 /* new_cap */

    /* Check for 32-byte "BSDIFF40" header */
    li   t0, 32
    bltu s3, t0, .Lbs_raw_mode
    la   t1, bsdiff40_magic
    li   t2, 0
    li   t3, 8
.Lbs_chk_magic:
    add  t4, s2, t2
    lbu  t4, 0(t4)
    add  t5, t1, t2
    lbu  t5, 0(t5)
    bne  t4, t5, .Lbs_raw_mode
    addi t2, t2, 1
    bltu t2, t3, .Lbs_chk_magic

/* --- 3-stream BSDIFF40 mode --- */
    /* Read ctrl_len (offset 8), diff_len (offset 16), new_size (offset 24) */
    addi a0, s2, 8
    jal  ra, .Lread_u64_nonneg
    bltz a1, .Lbs_err           /* hi != 0 or negative */
    mv   s6, a0                 /* ctrl_len */

    addi a0, s2, 16
    jal  ra, .Lread_u64_nonneg
    bltz a1, .Lbs_err
    mv   s7, a0                 /* diff_len */

    addi a0, s2, 24
    jal  ra, .Lread_u64_nonneg
    bltz a1, .Lbs_err
    mv   s8, a0                 /* new_size */
    bgtu s8, s5, .Lbs_err       /* new_size > new_cap */

    /* Validate 32 + ctrl_len + diff_len <= patch_len (overflow-safe) */
    addi t0, s3, -32
    bgtu s6, t0, .Lbs_err
    sub  t0, t0, s6
    bgtu s7, t0, .Lbs_err

    /* Store stream pointers and ends on stack (+52..+64) & regs */
    addi t0, s2, 32             /* ctrl_ptr */
    add  t1, t0, s6             /* ctrl_end = diff_ptr */
    add  t2, t1, s7             /* diff_end = extra_ptr */
    add  t3, s2, s3             /* extra_end */
    sw   t1, 52(sp)             /* diff_ptr */
    sw   t2, 56(sp)             /* extra_ptr */
    sw   t3, 60(sp)             /* extra_end */
    sw   t2, 64(sp)             /* diff_end (constant!) */

    mv   s6, t0                 /* s6 = ctrl_ptr */
    mv   s7, t1                 /* s7 = ctrl_end */
    mv   s9, zero               /* s9 = old_pos = 0 */
    mv   s10, zero              /* s10 = out_pos = 0 */

.Lbs40_loop:
    bgeu s10, s8, .Lbs40_done
    /* Need 24 bytes in ctrl */
    sub  t0, s7, s6
    li   t1, 24
    bltu t0, t1, .Lbs_err

    /* mix */
    mv   a0, s6
    jal  ra, .Lread_u64_nonneg
    bltz a1, .Lbs_err
    mv   s11, a0                /* mix */

    /* copy */
    addi a0, s6, 8
    jal  ra, .Lread_u64_nonneg
    bltz a1, .Lbs_err
    mv   t6, a0                 /* copy */

    /* Bounds check mix & copy against out, old, diff, extra */
    sub  t0, s8, s10            /* out_rem */
    bgtu s11, t0, .Lbs_err
    sub  t0, t0, s11
    bgtu t6, t0, .Lbs_err
    sub  t0, s1, s9             /* old_rem */
    bgtu s11, t0, .Lbs_err

    lw   t1, 52(sp)             /* diff_ptr */
    lw   t2, 64(sp)             /* diff_end */
    sub  t0, t2, t1
    bgtu s11, t0, .Lbs_err      /* mix > diff_rem */

    /* Mix: out[out_pos++] = old[old_pos++] + *diff_ptr++ */
    beqz s11, .Lbs40_mix_done
    add  t3, s4, s10            /* dst */
    add  t4, s0, s9             /* old_src */
    add  s10, s10, s11
    add  s9, s9, s11
.Lbs40_mix_loop:
    lbu  t5, 0(t4)
    lbu  t0, 0(t1)
    add  t5, t5, t0
    sb   t5, 0(t3)
    addi t4, t4, 1
    addi t1, t1, 1
    addi t3, t3, 1
    addi s11, s11, -1
    bnez s11, .Lbs40_mix_loop
    sw   t1, 52(sp)             /* updated diff_ptr */
.Lbs40_mix_done:

    /* Copy: out[out_pos++] = *extra_ptr++ */
    lw   t1, 56(sp)             /* extra_ptr */
    lw   t2, 60(sp)             /* extra_end */
    sub  t0, t2, t1
    bgtu t6, t0, .Lbs_err       /* copy > extra_rem */
    beqz t6, .Lbs40_copy_done
    add  t3, s4, s10
    add  s10, s10, t6
.Lbs40_copy_loop:
    lbu  t0, 0(t1)
    sb   t0, 0(t3)
    addi t1, t1, 1
    addi t3, t3, 1
    addi t6, t6, -1
    bnez t6, .Lbs40_copy_loop
    sw   t1, 56(sp)             /* updated extra_ptr */
.Lbs40_copy_done:

    /* Seek: 64-bit sign-magnitude at ctrl_ptr + 16 */
    addi a0, s6, 16
    mv   a1, s9                 /* old_pos */
    mv   a2, s1                 /* old_len */
    addi s6, s6, 24             /* advance ctrl_ptr */
    bgeu s10, s8, .Lbs40_done   /* finished new_size */
    jal  ra, .Lapply_seek64
    bltz a1, .Lbs_err
    mv   s9, a0
    j    .Lbs40_loop

.Lbs40_done:
    mv   a0, s10
    j    .Lbs_ret

/* --- Raw interleaved bsdiff mode (meshcore::ota::Patcher / Rust bsdiff crate) --- */
.Lbs_raw_mode:
    mv   s6, s2                 /* patch_ptr */
    add  s7, s2, s3             /* patch_end */
    li   s9, 0                  /* old_pos = 0 */
    li   s10, 0                 /* out_pos = 0 */

.Lbsr_loop:
    bgeu s6, s7, .Lbsr_done
    sub  t0, s7, s6
    li   t1, 24
    bltu t0, t1, .Lbs_err       /* truncated 24-byte control header */

    /* mix */
    mv   a0, s6
    jal  ra, .Lread_u64_nonneg
    bltz a1, .Lbs_err
    mv   s11, a0                /* mix */

    /* copy */
    addi a0, s6, 8
    jal  ra, .Lread_u64_nonneg
    bltz a1, .Lbs_err
    mv   s8, a0                 /* copy */

    /* Save seek header ptr before advancing patch_ptr past 24B control */
    addi t6, s6, 16             /* seek_ptr */
    addi s6, s6, 24

    /* Bounds check: mix + copy <= new_cap - out_pos, mix <= old_len - old_pos, mix + copy <= patch_rem */
    sub  t0, s5, s10            /* out_rem */
    bgtu s11, t0, .Lbs_err
    sub  t0, t0, s11
    bgtu s8, t0, .Lbs_err

    sub  t0, s1, s9             /* old_rem */
    bgtu s11, t0, .Lbs_err

    sub  t0, s7, s6             /* patch_rem */
    bgtu s11, t0, .Lbs_err
    sub  t0, t0, s11
    bgtu s8, t0, .Lbs_err

    /* Apply mix bytes */
    beqz s11, .Lbsr_mix_done
    add  t1, s4, s10            /* dst */
    add  t2, s0, s9             /* old_src */
    add  s10, s10, s11
    add  s9, s9, s11
.Lbsr_mix_loop:
    lbu  t3, 0(t2)
    lbu  t4, 0(s6)
    add  t3, t3, t4
    sb   t3, 0(t1)
    addi t2, t2, 1
    addi s6, s6, 1
    addi t1, t1, 1
    addi s11, s11, -1
    bnez s11, .Lbsr_mix_loop
.Lbsr_mix_done:

    /* Copy extra literal bytes */
    beqz s8, .Lbsr_copy_done
    add  t1, s4, s10
    add  s10, s10, s8
.Lbsr_copy_loop:
    lbu  t3, 0(s6)
    sb   t3, 0(t1)
    addi s6, s6, 1
    addi t1, t1, 1
    addi s8, s8, -1
    bnez s8, .Lbsr_copy_loop
.Lbsr_copy_done:

    /* If more records remain, apply & bounds-check seek64 */
    bgeu s6, s7, .Lbsr_done
    mv   a0, t6                 /* seek_ptr */
    mv   a1, s9                 /* old_pos */
    mv   a2, s1                 /* old_len */
    jal  ra, .Lapply_seek64
    bltz a1, .Lbs_err
    mv   s9, a0
    j    .Lbsr_loop

.Lbsr_done:
    mv   a0, s10                /* return out_pos */
    j    .Lbs_ret

.Lbs_err:
    li   a0, -1

.Lbs_ret:
    lw   ra,  0(sp)
    lw   s0,  4(sp)
    lw   s1,  8(sp)
    lw   s2, 12(sp)
    lw   s3, 16(sp)
    lw   s4, 20(sp)
    lw   s5, 24(sp)
    lw   s6, 28(sp)
    lw   s7, 32(sp)
    lw   s8, 36(sp)
    lw   s9, 40(sp)
    lw   s10, 44(sp)
    lw   s11, 48(sp)
    addi sp, sp, 80
    ret

/* ----------------------------------------------------------------------------
 * Leaf helper: .Lread_u64_nonneg(a0 = ptr) -> a0 = lo32, a1 = 0 (ok) or -1 (err)
 * Unaligned-safe little-endian u64 read; rejects hi32 != 0. Uses t0..t3.
 * ---------------------------------------------------------------------------- */
.Lread_u64_nonneg:
    lbu  t0, 4(a0)
    lbu  t1, 5(a0)
    lbu  t2, 6(a0)
    lbu  t3, 7(a0)
    or   t0, t0, t1
    or   t2, t2, t3
    or   t0, t0, t2
    bnez t0, .Lr64_bad
    lbu  t0, 0(a0)
    lbu  t1, 1(a0)
    lbu  t2, 2(a0)
    lbu  t3, 3(a0)
    slli t1, t1, 8
    slli t2, t2, 16
    slli t3, t3, 24
    or   t0, t0, t1
    or   t2, t2, t3
    or   a0, t0, t2
    li   a1, 0
    ret
.Lr64_bad:
    li   a0, 0
    li   a1, -1
    ret

/* ----------------------------------------------------------------------------
 * Leaf helper: .Lapply_seek64(a0 = seek_ptr, a1 = old_pos, a2 = old_len)
 *              -> a0 = new_old_pos, a1 = 0 (ok) or -1 (err)
 * Decodes bsdiff40 sign-magnitude 64-bit `offtin` and validates 0 <= new <= old_len.
 * Uses t0..t5.
 * ---------------------------------------------------------------------------- */
.Lapply_seek64:
    /* Load lo32 into t0, hi32 into t1 (unaligned-safe LE) */
    lbu  t0, 0(a0)
    lbu  t2, 1(a0)
    lbu  t3, 2(a0)
    lbu  t4, 3(a0)
    slli t2, t2, 8
    slli t3, t3, 16
    slli t4, t4, 24
    or   t0, t0, t2
    or   t3, t3, t4
    or   t0, t0, t3             /* mag_lo */

    lbu  t1, 4(a0)
    lbu  t2, 5(a0)
    lbu  t3, 6(a0)
    lbu  t4, 7(a0)
    slli t2, t2, 8
    slli t3, t3, 16
    slli t4, t4, 24
    or   t1, t1, t2
    or   t3, t3, t4
    or   t1, t1, t3             /* raw_hi */

    bltz t1, .Lsk_neg           /* bit 63 set => negative seek */
    /* Positive seek: hi must be 0, old_pos + mag_lo must not overflow or exceed old_len */
    bnez t1, .Lsk_bad
    sub  t2, a2, a1             /* old_len - old_pos */
    bgtu t0, t2, .Lsk_bad
    add  a0, a1, t0
    li   a1, 0
    ret

.Lsk_neg:
    /* Negative seek: strip bit 63 -> mag_hi must be 0, mag_lo <= old_pos */
    slli t1, t1, 1              /* clear bit 31 */
    bnez t1, .Lsk_bad
    bgtu t0, a1, .Lsk_bad
    sub  a0, a1, t0
    li   a1, 0
    ret

.Lsk_bad:
    li   a0, 0
    li   a1, -1
    ret
    .size mc_bsdiff_apply, .-mc_bsdiff_apply
