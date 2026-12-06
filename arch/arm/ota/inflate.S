/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) DEFLATE/zlib/CRC32/bsdiff
 * Port of C:\projects\meshcore_rust\crates\meshcore\src\inflate.rs + ota.rs
 *
 * Exported functions (AAPCS, 100% pure Thumb-2, zero external deps):
 *   u32 mc_adler32(u32 state, const u8 *buf, u32 len)
 *   u32 mc_crc32(u32 state, const u8 *buf, u32 len)
 *   i32 mc_inflate_raw(const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 *   i32 mc_zlib_decompress(const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 *   i32 mc_bsdiff_apply(const u8 *old, u32 old_len,
 *                       const u8 *patch, u32 patch_len,
 *                       u8 *new_out, u32 new_cap)
 *
 * Supports RFC 1951 stored, fixed Huffman, and dynamic Huffman blocks,
 * including empty and 1-symbol zopfli distance trees (meshcore-rs dev.28).
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb

    .section .rodata.inflate_consts, "a", %progbits
    .balign 4
/* RFC 1951 §3.2.7 code-length alphabet order (19 bytes) */
.Lcl_order:
    .byte 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15
    .balign 4
.Lbsdiff_magic:
    .ascii "BSDIFF40"

/* ============================================================================
 * u32 mc_adler32(u32 state, const u8 *buf, u32 len)
 *   r0 = state (initial 1: s1 = state & 0xFFFF, s2 = state >> 16)
 *   r1 = buf
 *   r2 = len
 *   returns (s2 << 16) | s1
 * ============================================================================ */
    .section .text.mc_adler32, "ax", %progbits
    .global mc_adler32
    .thumb_func
    .type mc_adler32, %function
mc_adler32:
    push    {r4-r5, lr}
    uxth    r3, r0                  /* s1 */
    lsrs    r4, r0, #16             /* s2 */
    movw    r5, #65521              /* BASE = 65521 */
    cmp     r3, r5
    it      hs
    subhs   r3, r3, r5
    cmp     r4, r5
    it      hs
    subhs   r4, r4, r5
    cbz     r2, .Ladler_done
.Ladler_loop:
    ldrb    r0, [r1], #1
    adds    r3, r3, r0
    cmp     r3, r5
    it      hs
    subhs   r3, r3, r5
    adds    r4, r4, r3
    cmp     r4, r5
    it      hs
    subhs   r4, r4, r5
    subs    r2, r2, #1
    bne     .Ladler_loop
.Ladler_done:
    orr     r0, r3, r4, lsl #16
    pop     {r4-r5, pc}
    .size mc_adler32, . - mc_adler32

/* ============================================================================
 * u32 mc_crc32(u32 state, const u8 *buf, u32 len)
 *   IEEE 802.3 CRC-32 (reflected polynomial 0xEDB88320).
 *   Pass state=0 for initial call; supports streaming by passing prior return.
 * ============================================================================ */
    .section .text.mc_crc32, "ax", %progbits
    .global mc_crc32
    .thumb_func
    .type mc_crc32, %function
mc_crc32:
    push    {r4-r5, lr}
    mvn     r0, r0                  /* crc = ~state */
    cbz     r2, .Lcrc_done
    movw    r4, #0x8320
    movt    r4, #0xEDB8             /* poly = 0xEDB88320 */
.Lcrc_byte:
    ldrb    r3, [r1], #1
    eor     r0, r0, r3
    movs    r5, #8
.Lcrc_bit:
    lsrs    r0, r0, #1              /* C = old bit 0 */
    it      cs
    eorcs   r0, r0, r4
    subs    r5, r5, #1
    bne     .Lcrc_bit
    subs    r2, r2, #1
    bne     .Lcrc_byte
.Lcrc_done:
    mvn     r0, r0                  /* return ~crc */
    pop     {r4-r5, pc}
    .size mc_crc32, . - mc_crc32

/* ============================================================================
 * Internal: i32 inflate_build_tree(const u8 *lengths, u32 n_syms,
 *                                  u16 *counts16, u16 *symbols, u32 mode)
 *   r0 = lengths, r1 = n_syms, r2 = counts16, r3 = symbols, [sp,#0] = mode
 *   mode: 0 = complete only, 1 = allow single 1-bit code, 2 = allow empty or 1-bit
 *   Returns: max_len (0..15) on success, -1 on invalid/over-subscribed/incomplete.
 * ============================================================================ */
    .section .text.inflate_build_tree, "ax", %progbits
    .thumb_func
    .type inflate_build_tree, %function
inflate_build_tree:
    push    {r4-r11, lr}
    /* Saved 9 regs (36 bytes) -> arg4 (mode) is at [sp, #36].
     * Allocate 36 bytes on stack: [sp..sp+31] = offsets[16] (u16), [sp+32] = mode
     * (36 + 36 = 72, 8-byte aligned). */
    ldr     r12, [sp, #36]          /* mode */
    sub     sp, sp, #36
    str     r12, [sp, #32]

    /* Zero counts[0..15] (32 bytes) */
    movs    r4, #0
    str     r4, [r2, #0]
    str     r4, [r2, #4]
    str     r4, [r2, #8]
    str     r4, [r2, #12]
    str     r4, [r2, #16]
    str     r4, [r2, #20]
    str     r4, [r2, #24]
    str     r4, [r2, #28]

    /* Count symbol lengths */
    movs    r5, #0                  /* max_len */
    movs    r6, #0                  /* total */
    movs    r7, #0                  /* i */
.Lbt_cnt_loop:
    cmp     r7, r1
    bhs     .Lbt_cnt_done
    ldrb    r8, [r0, r7]            /* len = lengths[i] */
    cmp     r8, #15
    bhi     .Lbt_err
    cmp     r8, #0
    beq     .Lbt_cnt_next
    lsls    r9, r8, #1
    ldrh    r10, [r2, r9]
    adds    r10, r10, #1
    strh    r10, [r2, r9]
    adds    r6, r6, #1              /* total++ */
    cmp     r8, r5
    it      hi
    movhi   r5, r8                  /* max_len = len */
.Lbt_cnt_next:
    adds    r7, r7, #1
    b       .Lbt_cnt_loop

.Lbt_cnt_done:
    ldr     r12, [sp, #32]          /* mode */
    cbnz    r6, .Lbt_nonempty
    /* total == 0: allowed only if mode >= 2 */
    cmp     r12, #2
    blo     .Lbt_err
    movs    r0, #0                  /* max_len = 0 (empty tree) */
    b       .Lbt_ret

.Lbt_nonempty:
    /* Completeness check: left = 1; for len=1..=max_len: left = (left<<1) - counts[len] */
    movs    r7, #1                  /* left (signed) */
    movs    r8, #1                  /* len = 1 */
.Lbt_chk_loop:
    cmp     r8, r5
    bhi     .Lbt_chk_done
    lsls    r9, r8, #1
    ldrh    r10, [r2, r9]
    lsls    r7, r7, #1
    subs    r7, r7, r10
    bmi     .Lbt_err                /* over-subscribed */
    adds    r8, r8, #1
    b       .Lbt_chk_loop

.Lbt_chk_done:
    cbz     r7, .Lbt_complete
    /* Incomplete (left > 0): allowed iff mode >= 1 && total == 1 && counts[1] == 1 */
    cmp     r12, #1
    blo     .Lbt_err
    cmp     r6, #1
    bne     .Lbt_err
    ldrh    r10, [r2, #2]           /* counts[1] */
    cmp     r10, #1
    bne     .Lbt_err

.Lbt_complete:
    /* Build offsets[1..=max_len] on stack */
    movs    r7, #0                  /* sum */
    movs    r8, #1                  /* len = 1 */
.Lbt_off_loop:
    cmp     r8, r5
    bhi     .Lbt_off_done
    lsls    r9, r8, #1
    strh    r7, [sp, r9]            /* offsets[len] = sum */
    ldrh    r10, [r2, r9]
    adds    r7, r7, r10             /* sum += counts[len] */
    adds    r8, r8, #1
    b       .Lbt_off_loop

.Lbt_off_done:
    /* Fill symbols[] sorted by code length then symbol index */
    movs    r7, #0                  /* sym = 0 */
.Lbt_sym_loop:
    cmp     r7, r1
    bhs     .Lbt_ok
    ldrb    r8, [r0, r7]            /* len = lengths[sym] */
    cmp     r8, #0
    beq     .Lbt_sym_next
    lsls    r9, r8, #1
    ldrh    r10, [sp, r9]           /* slot = offsets[len] */
    strh    r7, [r3, r10, lsl #1]   /* symbols[slot] = sym */
    adds    r10, r10, #1
    strh    r10, [sp, r9]           /* offsets[len] = slot + 1 */
.Lbt_sym_next:
    adds    r7, r7, #1
    b       .Lbt_sym_loop

.Lbt_ok:
    mov     r0, r5                  /* return max_len */
    b       .Lbt_ret
.Lbt_err:
    mvn     r0, #0                  /* return -1 */
.Lbt_ret:
    add     sp, sp, #36
    pop     {r4-r11, pc}
    .size inflate_build_tree, . - inflate_build_tree

/* ============================================================================
 * Internal: (r0=sym_or_neg1, r1=nbits) inflate_decode_sym(
 *               u32 bitbuf, u32 bitcnt, const u16 *counts16,
 *               const u16 *symbols, u32 max_len)
 *   r0 = bitbuf, r1 = bitcnt, r2 = counts16, r3 = symbols, [sp,#0] = max_len
 *   Returns r0 = decoded symbol (0..287) or -1 on error/truncated; r1 = bit len
 * ============================================================================ */
    .section .text.inflate_decode_sym, "ax", %progbits
    .thumb_func
    .type inflate_decode_sym, %function
inflate_decode_sym:
    push    {r4-r9, lr}
    ldr     r9, [sp, #28]           /* max_len (7 regs * 4 = 28) */
    cmp     r9, #0
    beq     .Lds_err                /* empty tree -> invalid */
    movs    r4, #0                  /* code */
    movs    r5, #0                  /* first */
    movs    r6, #0                  /* index */
    movs    r7, #1                  /* len = 1 */
.Lds_loop:
    cmp     r7, r9
    bhi     .Lds_err
    cmp     r1, r7                  /* bitcnt < len? */
    blo     .Lds_err
    and     r8, r0, #1              /* bits & 1 */
    lsrs    r0, r0, #1              /* bits >>= 1 */
    orr     r4, r4, r8              /* code |= (bits & 1) */
    ldrh    r8, [r2, r7, lsl #1]    /* count = counts[len] */
    adds    r12, r5, r8             /* first + count */
    cmp     r4, r12
    blo     .Lds_found
    adds    r6, r6, r8              /* index += count */
    lsls    r5, r12, #1             /* first = (first + count) << 1 */
    lsls    r4, r4, #1              /* code <<= 1 */
    adds    r7, r7, #1
    b       .Lds_loop
.Lds_found:
    subs    r4, r4, r5              /* code - first */
    adds    r6, r6, r4              /* index + (code - first) */
    ldrh    r0, [r3, r6, lsl #1]    /* sym = symbols[...] */
    mov     r1, r7                  /* nbits = len */
    pop     {r4-r9, pc}
.Lds_err:
    mvn     r0, #0
    movs    r1, #0
    pop     {r4-r9, pc}
    .size inflate_decode_sym, . - inflate_decode_sym

/* ============================================================================
 * Internal: i32 mc_inflate_raw_ex(const u8 *in, u32 in_len, u8 *out,
 *                                 u32 out_cap, u32 *out_consumed)
 *   r0 = in, r1 = in_len, r2 = out, r3 = out_cap, [sp,#0] = out_consumed (or NULL)
 *   Returns decompressed length >= 0, or -1 on error.
 *
 * Register allocation inside main loop:
 *   r4  = bitbuf (LSB-first up to 32 bits)
 *   r5  = bitcnt (0..32)
 *   r6  = in_pos
 *   r7  = out_pos
 *   r8  = in_ptr
 *   r9  = in_len
 *   r10 = out_ptr
 *   r11 = out_cap
 *
 * Stack frame (1088 bytes, 8-byte aligned):
 *   [sp + 0]    scratch arg slot (8 bytes)
 *   [sp + 8]    out_consumed ptr (4B)
 *   [sp + 12]   bfinal (4B)
 *   [sp + 16]   lit_max (4B)
 *   [sp + 20]   dist_max (4B)
 *   [sp + 24]   hlit (4B)
 *   [sp + 28]   hdist (4B)
 *   [sp + 32]   hclen (4B)
 *   [sp + 36]   tmp0 (4B)
 *   [sp + 40]   tmp1 (4B)
 *   [sp + 44]   pad (4B)
 *   [sp + 48]   lit_counts[16]  (32B:  48..79)
 *   [sp + 80]   dist_counts[16] (32B:  80..111)
 *   [sp + 112]  dist_syms[32]   (64B:  112..175)
 *   [sp + 176]  lit_syms[288]   (576B: 176..751)
 *   [sp + 752]  code_lengths[320] (320B: 752..1071)
 *   Total = 1072 bytes (1072 + 36 saved = 1108 -> use 1084 so 1084+36=1120 % 8 == 0!)
 * ============================================================================ */
    .equ INF_OFF_CONSUMED,    8
    .equ INF_OFF_BFINAL,      12
    .equ INF_OFF_LIT_MAX,     16
    .equ INF_OFF_DIST_MAX,    20
    .equ INF_OFF_HLIT,        24
    .equ INF_OFF_HDIST,       28
    .equ INF_OFF_HCLEN,       32
    .equ INF_OFF_TMP0,        36
    .equ INF_OFF_TMP1,        40
    .equ INF_OFF_LIT_CNT,     48
    .equ INF_OFF_DIST_CNT,    80
    .equ INF_OFF_DIST_SYM,    112
    .equ INF_OFF_LIT_SYM,     176
    .equ INF_OFF_CODELEN,     752
    .equ INF_OFF_STREAM,      1072
    .equ INF_OFF_ADLER,       1076
    .equ INF_OFF_FLUSHED,     1080
    .equ INF_OFF_IO_EOF,      1084
    .equ INF_FRAME_SIZE,      1100

    .section .text.mc_inflate_raw_ex, "ax", %progbits
    .thumb_func
    .type mc_inflate_raw_ex, %function
mc_inflate_raw_ex:
    push    {r4-r11, lr}
    ldr     r12, [sp, #36]          /* out_consumed */
    ldr     r4,  [sp, #40]          /* stream_ptr (or NULL) */
    sub     sp, sp, #INF_FRAME_SIZE
    str     r12, [sp, #INF_OFF_CONSUMED]
    str     r4,  [sp, #INF_OFF_STREAM]
    movs    r5, #1
    str     r5,  [sp, #INF_OFF_ADLER]
    movs    r5, #0
    str     r5,  [sp, #INF_OFF_FLUSHED]
    str     r5,  [sp, #INF_OFF_IO_EOF]

    mov     r8, r0                  /* in_ptr */
    mov     r9, r1                  /* in_len */
    mov     r10, r2                 /* out_ptr / ring */
    mov     r11, r3                 /* out_cap / max_out */
    movs    r4, #0                  /* bitbuf */
    movs    r5, #0                  /* bitcnt */
    movs    r6, #0                  /* in_pos */
    movs    r7, #0                  /* out_pos */

/* Macro: refill bitbuf so bitcnt >= 25 whenever input bytes remain (clobbers only r12) */
.macro INF_REFILL
90:
    cmp     r5, #24
    bhi     91f
    cmp     r6, r9
    blo     93f
    ldr     r12, [sp, #INF_OFF_STREAM]
    cmp     r12, #0
    beq     91f
    mov     r12, sp
    bl      .Linf_refill_stream
    cmp     r6, r9
    bhs     91f
93:
    ldrb    r12, [r8, r6]
    adds    r6, r6, #1
    lsl     r12, r12, r5
    orr     r4, r4, r12
    adds    r5, r5, #8
    b       90b
91:
.endm

    /* If streaming zlib mode, read & validate RFC 1950 2-byte header */
    ldr     r0, [sp, #INF_OFF_STREAM]
    cbz     r0, .Linf_block
    INF_REFILL
    cmp     r5, #16
    blo     .Linf_fail
    and     r0, r4, #0xFF           /* CMF */
    ubfx    r1, r4, #8, #8          /* FLG */
    lsrs    r4, r4, #16
    subs    r5, r5, #16
    and     r2, r0, #0x0F
    cmp     r2, #8
    bne     .Linf_fail              /* CM != 8 */
    lsrs    r2, r0, #4
    cmp     r2, #7
    bhi     .Linf_fail              /* CINFO > 7 */
    tst     r1, #0x20
    bne     .Linf_fail              /* FDICT != 0 */
    orr     r2, r1, r0, lsl #8
    movs    r3, #31
    udiv    r12, r2, r3
    mls     r12, r12, r3, r2
    cmp     r12, #0
    bne     .Linf_fail              /* FCHECK % 31 != 0 */

/* ---- Block loop ---- */
.Linf_block:
    INF_REFILL
    cmp     r5, #3
    blo     .Linf_fail
    and     r0, r4, #1              /* bfinal */
    str     r0, [sp, #INF_OFF_BFINAL]
    ubfx    r1, r4, #1, #2          /* btype = (bitbuf >> 1) & 3 */
    lsrs    r4, r4, #3
    subs    r5, r5, #3

    cmp     r1, #0
    beq     .Linf_stored
    cmp     r1, #1
    beq     .Linf_fixed
    cmp     r1, #2
    beq     .Linf_dynamic
    b       .Linf_fail              /* btype == 3 invalid */

/* ---- BTYPE = 0: Stored (uncompressed) block ---- */
.Linf_stored:
    /* Align bitbuf to next byte boundary */
    and     r0, r5, #7
    lsr     r4, r4, r0
    subs    r5, r5, r0

    INF_REFILL
    cmp     r5, #16
    blo     .Linf_fail
    uxth    r2, r4                  /* len */
    lsrs    r4, r4, #16
    subs    r5, r5, #16

    INF_REFILL
    cmp     r5, #16
    blo     .Linf_fail
    uxth    r3, r4                  /* nlen */
    lsrs    r4, r4, #16
    subs    r5, r5, #16

    eor     r0, r2, r3
    movw    r1, #0xFFFF
    cmp     r0, r1
    bne     .Linf_fail              /* len != ~nlen */

    /* Bounds check output capacity */
    subs    r0, r11, r7             /* remaining out room */
    cmp     r2, r0
    bhi     .Linf_fail

.Linf_stored_copy:
    cmp     r2, #0
    beq     .Linf_block_end
    INF_REFILL
    cmp     r5, #8
    blo     .Linf_fail
    and     r0, r4, #0xFF
    lsrs    r4, r4, #8
    subs    r5, r5, #8
    ldr     r12, [sp, #INF_OFF_STREAM]
    cmp     r12, #0
    bne     .Linf_stored_st
    strb    r0, [r10, r7]
    adds    r7, r7, #1
    subs    r2, r2, #1
    b       .Linf_stored_copy
.Linf_stored_st:
    ubfx    r1, r7, #0, #15
    strb    r0, [r10, r1]
    adds    r7, r7, #1
    lsls    r1, r7, #20
    bne     1f
    mov     r12, sp
    bl      .Linf_flush_stream
    cmp     r0, #0
    blt     .Linf_fail
1:
    subs    r2, r2, #1
    b       .Linf_stored_copy

/* ---- BTYPE = 1: Fixed Huffman tables (RFC 1951 §3.2.6) ---- */
.Linf_fixed:
    add     r0, sp, #INF_OFF_CODELEN
    movs    r1, #0
.Linf_fix_lit:
    cmp     r1, #144
    blo     1f
    cmp     r1, #256
    blo     2f
    cmp     r1, #280
    blo     3f
    movs    r2, #8
    b       4f
1:  movs    r2, #8
    b       4f
2:  movs    r2, #9
    b       4f
3:  movs    r2, #7
4:  strb    r2, [r0, r1]
    adds    r1, r1, #1
    cmp     r1, #288
    blo     .Linf_fix_lit

    movs    r1, #0
    str     r1, [sp, #0]            /* mode = 0 */
    add     r0, sp, #INF_OFF_CODELEN
    movw    r1, #288
    add     r2, sp, #INF_OFF_LIT_CNT
    add     r3, sp, #INF_OFF_LIT_SYM
    bl      inflate_build_tree
    cmp     r0, #0
    blt     .Linf_fail
    str     r0, [sp, #INF_OFF_LIT_MAX]

    add     r0, sp, #INF_OFF_CODELEN
    movs    r1, #0
    movs    r2, #5
.Linf_fix_dist:
    strb    r2, [r0, r1]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     .Linf_fix_dist

    movs    r1, #0
    str     r1, [sp, #0]            /* mode = 0 */
    add     r0, sp, #INF_OFF_CODELEN
    movs    r1, #32
    add     r2, sp, #INF_OFF_DIST_CNT
    add     r3, sp, #INF_OFF_DIST_SYM
    bl      inflate_build_tree
    cmp     r0, #0
    blt     .Linf_fail
    str     r0, [sp, #INF_OFF_DIST_MAX]
    b       .Linf_decode

/* ---- BTYPE = 2: Dynamic Huffman tables (RFC 1951 §3.2.7) ---- */
.Linf_dynamic:
    INF_REFILL
    cmp     r5, #14
    blo     .Linf_fail
    and     r0, r4, #0x1F
    addw    r0, r0, #257            /* hlit */
    ubfx    r1, r4, #5, #5
    adds    r1, r1, #1              /* hdist */
    ubfx    r2, r4, #10, #4
    adds    r2, r2, #4              /* hclen */
    lsrs    r4, r4, #14
    subs    r5, r5, #14

    cmp     r0, #286
    bhi     .Linf_fail
    cmp     r1, #30
    bhi     .Linf_fail
    str     r0, [sp, #INF_OFF_HLIT]
    str     r1, [sp, #INF_OFF_HDIST]
    str     r2, [sp, #INF_OFF_HCLEN]

    /* Zero code_lengths[0..19] */
    add     r0, sp, #INF_OFF_CODELEN
    movs    r1, #0
    str     r1, [r0, #0]
    str     r1, [r0, #4]
    str     r1, [r0, #8]
    str     r1, [r0, #12]
    str     r1, [r0, #16]

    /* Read hclen 3-bit code-length code lengths */
    movs    r3, #0                  /* idx */
.Linf_cl_loop:
    ldr     r2, [sp, #INF_OFF_HCLEN]
    cmp     r3, r2
    bhs     .Linf_cl_build
    INF_REFILL
    cmp     r5, #3
    blo     .Linf_fail
    and     r0, r4, #7
    lsrs    r4, r4, #3
    subs    r5, r5, #3
    ldr     r1, =.Lcl_order
    ldrb    r1, [r1, r3]
    add     r2, sp, #INF_OFF_CODELEN
    strb    r0, [r2, r1]
    adds    r3, r3, #1
    b       .Linf_cl_loop

.Linf_cl_build:
    /* Build code-length tree in lit_counts/lit_syms (mode=0, or allow 1-sym?
     * Using mode=0 matches crates/meshcore/src/inflate.rs line 287). */
    movs    r0, #0
    str     r0, [sp, #0]
    add     r0, sp, #INF_OFF_CODELEN
    movs    r1, #19
    add     r2, sp, #INF_OFF_LIT_CNT
    add     r3, sp, #INF_OFF_LIT_SYM
    bl      inflate_build_tree
    cmp     r0, #0
    blt     .Linf_fail
    str     r0, [sp, #INF_OFF_LIT_MAX]

    /* Decode hlit + hdist code lengths using CL tree */
    ldr     r0, [sp, #INF_OFF_HLIT]
    ldr     r1, [sp, #INF_OFF_HDIST]
    adds    r0, r0, r1              /* total */
    str     r0, [sp, #INF_OFF_TMP0] /* total */
    movs    r0, #0
    str     r0, [sp, #INF_OFF_TMP1] /* idx = 0 */

.Linf_lens_loop:
    ldr     r0, [sp, #INF_OFF_TMP1] /* idx */
    ldr     r1, [sp, #INF_OFF_TMP0] /* total */
    cmp     r0, r1
    bhs     .Linf_lens_done

    INF_REFILL
    ldr     r0, [sp, #INF_OFF_LIT_MAX]
    str     r0, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #INF_OFF_LIT_CNT
    add     r3, sp, #INF_OFF_LIT_SYM
    bl      inflate_decode_sym
    cmp     r0, #0
    blt     .Linf_fail
    /* Drop nbits (r1) */
    lsr     r4, r4, r1
    subs    r5, r5, r1

    cmp     r0, #16
    bhs     .Linf_lens_rle
    /* Literal code length 0..15 */
    ldr     r1, [sp, #INF_OFF_TMP1]
    add     r2, sp, #INF_OFF_CODELEN
    strb    r0, [r2, r1]
    adds    r1, r1, #1
    str     r1, [sp, #INF_OFF_TMP1]
    b       .Linf_lens_loop

.Linf_lens_rle:
    INF_REFILL
    cmp     r0, #16
    beq     .Linf_rle_16
    cmp     r0, #17
    beq     .Linf_rle_17
    cmp     r0, #18
    beq     .Linf_rle_18
    b       .Linf_fail

.Linf_rle_16:
    ldr     r1, [sp, #INF_OFF_TMP1]
    cmp     r1, #0
    beq     .Linf_fail              /* cannot repeat before idx 0 */
    cmp     r5, #2
    blo     .Linf_fail
    and     r2, r4, #3
    adds    r2, r2, #3              /* count = 3 + e */
    lsrs    r4, r4, #2
    subs    r5, r5, #2
    add     r3, sp, #INF_OFF_CODELEN
    subs    r0, r1, #1
    ldrb    r0, [r3, r0]            /* val = code_lengths[idx - 1] */
    b       .Linf_rle_fill

.Linf_rle_17:
    cmp     r5, #3
    blo     .Linf_fail
    and     r2, r4, #7
    adds    r2, r2, #3              /* count = 3 + e */
    lsrs    r4, r4, #3
    subs    r5, r5, #3
    movs    r0, #0                  /* val = 0 */
    b       .Linf_rle_fill

.Linf_rle_18:
    cmp     r5, #7
    blo     .Linf_fail
    and     r2, r4, #0x7F
    adds    r2, r2, #11             /* count = 11 + e */
    lsrs    r4, r4, #7
    subs    r5, r5, #7
    movs    r0, #0                  /* val = 0 */

.Linf_rle_fill:
    /* r0 = val, r2 = count */
    ldr     r1, [sp, #INF_OFF_TMP1] /* idx */
    ldr     r3, [sp, #INF_OFF_TMP0] /* total */
    adds    r12, r1, r2
    cmp     r12, r3
    bhi     .Linf_fail
    add     r3, sp, #INF_OFF_CODELEN
.Linf_rle_loop:
    strb    r0, [r3, r1]
    adds    r1, r1, #1
    subs    r2, r2, #1
    bne     .Linf_rle_loop
    str     r1, [sp, #INF_OFF_TMP1]
    b       .Linf_lens_loop

.Linf_lens_done:
    /* End-of-block symbol (256) must have non-zero code length */
    add     r0, sp, #INF_OFF_CODELEN
    ldrb    r1, [r0, #256]
    cmp     r1, #0
    beq     .Linf_fail

    /* Build lit/len tree with mode=1 (allows single 1-bit code) */
    movs    r1, #1
    str     r1, [sp, #0]
    ldr     r1, [sp, #INF_OFF_HLIT]
    add     r2, sp, #INF_OFF_LIT_CNT
    add     r3, sp, #INF_OFF_LIT_SYM
    bl      inflate_build_tree
    cmp     r0, #0
    blt     .Linf_fail
    str     r0, [sp, #INF_OFF_LIT_MAX]

    /* Build dist tree with mode=2 (allows empty AND 1-symbol zopfli distance trees!) */
    movs    r1, #2
    str     r1, [sp, #0]
    add     r0, sp, #INF_OFF_CODELEN
    ldr     r1, [sp, #INF_OFF_HLIT]
    adds    r0, r0, r1
    ldr     r1, [sp, #INF_OFF_HDIST]
    add     r2, sp, #INF_OFF_DIST_CNT
    add     r3, sp, #INF_OFF_DIST_SYM
    bl      inflate_build_tree
    cmp     r0, #0
    blt     .Linf_fail
    str     r0, [sp, #INF_OFF_DIST_MAX]

/* ---- Huffman Symbol Decode Loop ---- */
.Linf_decode:
    INF_REFILL
    ldr     r0, [sp, #INF_OFF_LIT_MAX]
    str     r0, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #INF_OFF_LIT_CNT
    add     r3, sp, #INF_OFF_LIT_SYM
    bl      inflate_decode_sym
    cmp     r0, #0
    blt     .Linf_fail
    lsr     r4, r4, r1
    subs    r5, r5, r1

    cmp     r0, #256
    blo     .Linf_emit_lit
    beq     .Linf_block_end
    /* Back-reference length: index = sym - 257 (0..28) */
    subw    r0, r0, #257
    cmp     r0, #28
    bhi     .Linf_fail
    cmp     r0, #28
    beq     .Linf_len_258
    cmp     r0, #8
    blo     .Linf_len_small
    subs    r2, r0, #4
    lsrs    r2, r2, #2              /* extra = (index - 4) >> 2 */
    and     r3, r0, #3
    orr     r3, r3, #4
    lsl     r3, r3, r2
    adds    r3, r3, #3              /* base = ((4 | (index & 3)) << extra) + 3 */
    b       .Linf_len_extra
.Linf_len_258:
    movw    r3, #258
    movs    r2, #0
    b       .Linf_len_extra
.Linf_len_small:
    adds    r3, r0, #3
    movs    r2, #0

.Linf_len_extra:
    cbz     r2, .Linf_len_ready
    INF_REFILL
    cmp     r5, r2
    blo     .Linf_fail
    movs    r0, #1
    lsl     r0, r0, r2
    subs    r0, r0, #1
    and     r0, r4, r0
    lsr     r4, r4, r2
    subs    r5, r5, r2
    adds    r3, r3, r0              /* match_len = base + extra_val */
.Linf_len_ready:
    str     r3, [sp, #INF_OFF_TMP0] /* save match_len */

    /* Decode distance symbol */
    INF_REFILL
    ldr     r0, [sp, #INF_OFF_DIST_MAX]
    str     r0, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #INF_OFF_DIST_CNT
    add     r3, sp, #INF_OFF_DIST_SYM
    bl      inflate_decode_sym
    cmp     r0, #0
    blt     .Linf_fail
    lsr     r4, r4, r1
    subs    r5, r5, r1
    cmp     r0, #30
    bhs     .Linf_fail

    /* RFC 1951 distance base & extra bits */
    cmp     r0, #4
    blo     .Linf_dist_small
    subs    r2, r0, #2
    lsrs    r2, r2, #1              /* extra = (dsym - 2) >> 1 */
    and     r3, r0, #1
    orr     r3, r3, #2
    lsl     r3, r3, r2
    adds    r3, r3, #1              /* base = ((2 | (dsym & 1)) << extra) + 1 */
    b       .Linf_dist_extra
.Linf_dist_small:
    adds    r3, r0, #1
    movs    r2, #0

.Linf_dist_extra:
    cbz     r2, .Linf_dist_ready
    INF_REFILL
    cmp     r5, r2
    blo     .Linf_fail
    movs    r0, #1
    lsl     r0, r0, r2
    subs    r0, r0, #1
    and     r0, r4, r0
    lsr     r4, r4, r2
    subs    r5, r5, r2
    adds    r3, r3, r0              /* dist = base + extra_val */
.Linf_dist_ready:
    /* Validate 1 <= dist <= out_pos && dist <= 32768 */
    cmp     r3, #0
    beq     .Linf_fail
    cmp     r3, r7
    bhi     .Linf_fail
    cmp     r3, #32768
    bhi     .Linf_fail

    /* Validate out_pos + match_len <= out_cap */
    ldr     r2, [sp, #INF_OFF_TMP0] /* match_len */
    subs    r0, r11, r7
    cmp     r2, r0
    bhi     .Linf_fail

    /* Byte-by-byte LZ77 copy (handles overlapping RLE when dist < match_len) */
    subs    r1, r7, r3              /* src_idx = out_pos - dist */
    ldr     r12, [sp, #INF_OFF_STREAM]
    cmp     r12, #0
    bne     .Linf_copy_stream
.Linf_copy_loop:
    ldrb    r0, [r10, r1]
    strb    r0, [r10, r7]
    adds    r1, r1, #1
    adds    r7, r7, #1
    subs    r2, r2, #1
    bne     .Linf_copy_loop
    b       .Linf_decode

.Linf_copy_stream:
    ubfx    r0, r1, #0, #15
    ldrb    r0, [r10, r0]
    ubfx    r3, r7, #0, #15
    strb    r0, [r10, r3]
    adds    r1, r1, #1
    adds    r7, r7, #1
    lsls    r0, r7, #20
    bne     1f
    mov     r12, sp
    bl      .Linf_flush_stream
    cmp     r0, #0
    blt     .Linf_fail
1:
    subs    r2, r2, #1
    bne     .Linf_copy_stream
    b       .Linf_decode

.Linf_emit_lit:
    cmp     r7, r11
    bhs     .Linf_fail
    ldr     r12, [sp, #INF_OFF_STREAM]
    cmp     r12, #0
    bne     .Linf_emit_lit_st
    strb    r0, [r10, r7]
    adds    r7, r7, #1
    b       .Linf_decode
.Linf_emit_lit_st:
    ubfx    r1, r7, #0, #15
    strb    r0, [r10, r1]
    adds    r7, r7, #1
    lsls    r1, r7, #20
    bne     .Linf_decode
    mov     r12, sp
    bl      .Linf_flush_stream
    cmp     r0, #0
    blt     .Linf_fail
    b       .Linf_decode

.Linf_block_end:
    ldr     r0, [sp, #INF_OFF_BFINAL]
    cmp     r0, #0
    beq     .Linf_block

    ldr     r12, [sp, #INF_OFF_STREAM]
    cmp     r12, #0
    beq     .Linf_linear_done

    /* Streaming zlib finish: flush tail, check I/O err, verify 4-byte BE Adler-32 */
    mov     r12, sp
    bl      .Linf_flush_stream
    cmp     r0, #0
    blt     .Linf_fail
    ldr     r0, [sp, #INF_OFF_IO_EOF]
    cmp     r0, #2
    beq     .Linf_fail

    /* Byte-align bitbuf */
    and     r0, r5, #7
    lsr     r4, r4, r0
    subs    r5, r5, r0

    movs    r2, #0
    movs    r3, #4
.Linf_st_adler:
    INF_REFILL
    cmp     r5, #8
    blo     .Linf_fail
    and     r0, r4, #0xFF
    lsrs    r4, r4, #8
    subs    r5, r5, #8
    lsls    r2, r2, #8
    orr     r2, r2, r0
    subs    r3, r3, #1
    bne     .Linf_st_adler

    ldr     r0, [sp, #INF_OFF_IO_EOF]
    cmp     r0, #2
    beq     .Linf_fail
    ldr     r0, [sp, #INF_OFF_ADLER]
    cmp     r0, r2
    bne     .Linf_fail
    b       .Linf_ok

.Linf_linear_done:
    /* Done! Compute exact consumed input bytes (discard partial byte bits,
     * rewind whole unread bytes still buffered in bitbuf). */
    ldr     r1, [sp, #INF_OFF_CONSUMED]
    cbz     r1, .Linf_ok
    lsrs    r0, r5, #3              /* unread whole bytes in bitbuf */
    subs    r2, r6, r0              /* exact consumed bytes */
    str     r2, [r1]

.Linf_ok:
    mov     r0, r7                  /* return out_pos */
    b       .Linf_ret

.Linf_fail:
    mvn     r0, #0                  /* return -1 */
.Linf_ret:
    add     sp, sp, #INF_FRAME_SIZE
    pop     {r4-r11, pc}

/* Internal helper: refill streaming input via st->read_fn (r12 = caller sp).
 * Preserves r0-r5, r7, r10-r11; updates r6=0, r8=in_buf, r9=bytes_read. */
.Linf_refill_stream:
    push    {r0-r4, lr}
    mov     r4, r12
    ldr     r0, [r4, #INF_OFF_IO_EOF]
    cbnz    r0, 1f
    ldr     r3, [r4, #INF_OFF_STREAM]
    ldr     r0, [r3, #4]            /* read_ctx */
    ldr     r1, [r3, #20]           /* in_buf */
    ldr     r2, [r3, #24]           /* in_buf_cap */
    ldr     r12, [r3, #0]           /* read_fn */
    blx     r12
    cmp     r0, #0
    bgt     2f
    movs    r1, #1
    it      lt
    movlt   r1, #2
    str     r1, [r4, #INF_OFF_IO_EOF]
    b       1f
2:
    ldr     r3, [r4, #INF_OFF_STREAM]
    ldr     r8, [r3, #20]           /* in_ptr = in_buf */
    mov     r9, r0                  /* in_len = n */
    movs    r6, #0                  /* in_pos = 0 */
1:
    pop     {r0-r4, pc}

/* Internal helper: flush ring[flushed..out_pos) to Adler-32 + st->write_fn
 * (r12 = caller sp). Preserves r1-r11; returns r0 = 0 (ok) or -1 (err). */
.Linf_flush_stream:
    push    {r1-r5, lr}
    mov     r4, r12
    ldr     r5, [r4, #INF_OFF_FLUSHED]
    subs    r2, r7, r5
    beq     .Lfs_ok
    ubfx    r1, r5, #0, #15
    adds    r1, r10, r1             /* chunk_ptr */
    push    {r1, r2}
    ldr     r0, [r4, #INF_OFF_ADLER]
    bl      mc_adler32
    str     r0, [r4, #INF_OFF_ADLER]
    pop     {r1, r2}
    ldr     r3, [r4, #INF_OFF_STREAM]
    ldr     r0, [r3, #12]           /* write_ctx */
    ldr     r12, [r3, #8]           /* write_fn */
    blx     r12
    cmp     r0, #0
    blt     .Lfs_err
    str     r7, [r4, #INF_OFF_FLUSHED]
.Lfs_ok:
    movs    r0, #0
    pop     {r1-r5, pc}
.Lfs_err:
    mvn     r0, #0
    pop     {r1-r5, pc}
    .size mc_inflate_raw_ex, . - mc_inflate_raw_ex

/* ============================================================================
 * i32 mc_inflate_raw(const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 * ============================================================================ */
    .section .text.mc_inflate_raw, "ax", %progbits
    .global mc_inflate_raw
    .thumb_func
    .type mc_inflate_raw, %function
mc_inflate_raw:
    push    {lr}
    sub     sp, sp, #12             /* 8B aligned (4+12=16) */
    movs    r12, #0
    str     r12, [sp, #0]           /* out_consumed = NULL */
    str     r12, [sp, #4]           /* stream = NULL */
    bl      mc_inflate_raw_ex
    add     sp, sp, #12
    pop     {pc}
    .size mc_inflate_raw, . - mc_inflate_raw

/* ============================================================================
 * i32 mc_zlib_inflate_stream(const McZlibStream *st)
 *   Streaming RFC 1950 + RFC 1951 decompressor using a 32 KiB sliding ring
 *   buffer, chunked read callback, and 4 KiB sector write callback.
 *   Returns total decompressed bytes >= 0 on success, or -1 on error.
 * ============================================================================ */
    .section .text.mc_zlib_inflate_stream, "ax", %progbits
    .global mc_zlib_inflate_stream
    .thumb_func
    .type mc_zlib_inflate_stream, %function
mc_zlib_inflate_stream:
    push    {r4, lr}
    sub     sp, sp, #8              /* 8B aligned (8+8=16) */
    cbz     r0, .Lzis_err
    ldr     r1, [r0, #0]            /* read_fn */
    cbz     r1, .Lzis_err
    ldr     r1, [r0, #8]            /* write_fn */
    cbz     r1, .Lzis_err
    ldr     r2, [r0, #16]           /* ring (32 KiB) */
    cbz     r2, .Lzis_err
    ldr     r4, [r0, #20]           /* in_buf */
    cbz     r4, .Lzis_err
    ldr     r1, [r0, #24]           /* in_buf_cap */
    cbz     r1, .Lzis_err
    ldr     r3, [r0, #28]           /* max_out (0 = unlimited 0x7FFFFFFF) */
    cmp     r3, #0
    bne     1f
    mvn     r3, #0x80000000         /* 0x7FFFFFFF */
1:  cmp     r3, #0
    blt     .Lzis_err

    movs    r12, #0
    str     r12, [sp, #0]           /* out_consumed = NULL */
    str     r0,  [sp, #4]           /* stream = st */
    mov     r0, r4                  /* in = in_buf */
    movs    r1, #0                  /* in_len = 0 (force refill) */
    /* r2 = ring, r3 = max_out */
    bl      mc_inflate_raw_ex
    add     sp, sp, #8
    pop     {r4, pc}
.Lzis_err:
    mvn     r0, #0
    add     sp, sp, #8
    pop     {r4, pc}
    .size mc_zlib_inflate_stream, . - mc_zlib_inflate_stream

/* ============================================================================
 * i32 mc_zlib_decompress(const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 *   RFC 1950 header validation + raw DEFLATE + trailing BE Adler-32 check.
 * ============================================================================ */
    .section .text.mc_zlib_decompress, "ax", %progbits
    .global mc_zlib_decompress
    .thumb_func
    .type mc_zlib_decompress, %function
mc_zlib_decompress:
    push    {r4-r7, lr}
    sub     sp, sp, #12             /* [sp,#0]=arg4, [sp,#4]=consumed; 20+12=32 (8B aligned) */
    cmp     r1, #6
    blo     .Lzlib_err

    ldrb    r4, [r0, #0]            /* CMF */
    ldrb    r5, [r0, #1]            /* FLG */
    /* CM must be 8 */
    and     r6, r4, #0x0F
    cmp     r6, #8
    bne     .Lzlib_err
    /* CINFO must be <= 7 */
    lsrs    r6, r4, #4
    cmp     r6, #7
    bhi     .Lzlib_err
    /* FDICT (bit 5 of FLG) must be 0 */
    tst     r5, #0x20
    bne     .Lzlib_err
    /* (CMF*256 + FLG) % 31 == 0 */
    orr     r6, r5, r4, lsl #8
    movs    r7, #31
    udiv    r12, r6, r7
    mls     r12, r12, r7, r6
    cmp     r12, #0
    bne     .Lzlib_err

    /* Save in, in_len, out */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2

    /* Call mc_inflate_raw_ex(in + 2, in_len - 2, out, out_cap, &consumed, NULL) */
    adds    r0, r0, #2
    subs    r1, r1, #2
    add     r7, sp, #8
    str     r7, [sp, #0]
    movs    r7, #0
    str     r7, [sp, #4]            /* stream = NULL */
    bl      mc_inflate_raw_ex
    cmp     r0, #0
    blt     .Lzlib_err
    mov     r7, r0                  /* out_len */

    /* Verify 4-byte Adler-32 trailer fits within in_len */
    ldr     r1, [sp, #8]            /* consumed */
    adds    r1, r1, #2              /* trailer offset in `in` */
    adds    r2, r1, #4
    cmp     r2, r5
    bhi     .Lzlib_err

    /* Load big-endian expected Adler-32 */
    adds    r4, r4, r1
    ldrb    r0, [r4, #0]
    ldrb    r1, [r4, #1]
    ldrb    r2, [r4, #2]
    ldrb    r3, [r4, #3]
    lsls    r0, r0, #24
    orr     r0, r0, r1, lsl #16
    orr     r0, r0, r2, lsl #8
    orr     r4, r0, r3              /* expected adler32 */

    /* Compute actual Adler-32 over out[0..out_len] */
    movs    r0, #1
    mov     r1, r6
    mov     r2, r7
    bl      mc_adler32
    cmp     r0, r4
    bne     .Lzlib_err

    mov     r0, r7                  /* return out_len */
    b       .Lzlib_ret
.Lzlib_err:
    mvn     r0, #0
.Lzlib_ret:
    add     sp, sp, #12
    pop     {r4-r7, pc}
    .size mc_zlib_decompress, . - mc_zlib_decompress

/* ============================================================================
 * Internal: read_u64_le_offtin(const u8 *p) -> (r0=lo, r1=hi, r2=neg_flag)
 *   Decodes bsdiff 64-bit sign-magnitude little-endian integer (`offtin`).
 *   neg_flag = 1 if bit 63 was set (magnitude returned in r0:r1), else 0.
 * ============================================================================ */
    .section .text.bsdiff_offtin, "ax", %progbits
    .thumb_func
    .type bsdiff_offtin, %function
bsdiff_offtin:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    ldrb    r12, [r0, #3]
    orr     r1, r1, r2, lsl #8
    orr     r1, r1, r3, lsl #16
    orr     r1, r1, r12, lsl #24    /* lo */
    push    {r1}
    ldrb    r1, [r0, #4]
    ldrb    r2, [r0, #5]
    ldrb    r3, [r0, #6]
    ldrb    r12, [r0, #7]
    orr     r1, r1, r2, lsl #8
    orr     r1, r1, r3, lsl #16
    lsrs    r2, r12, #7             /* sign bit (bit 63) */
    bic     r12, r12, #0x80
    orr     r1, r1, r12, lsl #24    /* hi without sign bit */
    pop     {r0}
    bx      lr
    .size bsdiff_offtin, . - bsdiff_offtin

/* ============================================================================
 * i32 mc_bsdiff_apply(const u8 *old, u32 old_len,
 *                     const u8 *patch, u32 patch_len,
 *                     u8 *new_out, u32 new_cap)
 *   r0 = old, r1 = old_len, r2 = patch, r3 = patch_len,
 *   [sp,#0] = new_out, [sp,#4] = new_cap
 *
 *   Supports BOTH:
 *     1) Raw interleaved bsdiff stream (Rust `bsdiff` crate & `meshcore::ota`):
 *        repeated [mix u64][copy u64][seek offtin64][diff x mix][extra x copy]
 *     2) Uncompressed BSDIFF40 header container:
 *        "BSDIFF40"[ctrl_len 8][diff_len 8][new_size 8][ctrl][diff][extra]
 * ============================================================================ */
    .section .text.mc_bsdiff_apply, "ax", %progbits
    .global mc_bsdiff_apply
    .thumb_func
    .type mc_bsdiff_apply, %function
mc_bsdiff_apply:
    push    {r4-r11, lr}
    /* Saved 9 regs = 36 bytes -> new_out=[sp,#36], new_cap=[sp,#40] */
    ldr     r10, [sp, #36]          /* new_out */
    ldr     r11, [sp, #40]          /* new_cap */
    sub     sp, sp, #44             /* locals, 36+44=80 (8B aligned) */
    /* Locals:
     * [sp + 0]  old
     * [sp + 4]  old_len
     * [sp + 8]  ctrl_end
     * [sp + 12] diff_end
     * [sp + 16] extra_end
     * [sp + 20] expected_new_size (0xFFFFFFFF if raw stream)
     * [sp + 24] mix
     * [sp + 28] copy
     * [sp + 32] seek_mag
     * [sp + 36] seek_neg
     * [sp + 40] is_container
     */
    str     r0, [sp, #0]
    str     r1, [sp, #4]

    movs    r4, #0                  /* old_pos */
    movs    r5, #0                  /* out_pos */

    /* Check if patch starts with "BSDIFF40" (32-byte header) */
    cmp     r3, #32
    blo     .Lbs_raw_init
    ldr     r0, =.Lbsdiff_magic
    movs    r1, #0
.Lbs_chk_magic:
    ldrb    r6, [r2, r1]
    ldrb    r7, [r0, r1]
    cmp     r6, r7
    bne     .Lbs_raw_init
    adds    r1, r1, #1
    cmp     r1, #8
    blo     .Lbs_chk_magic

    /* --- BSDIFF40 container mode --- */
    movs    r0, #1
    str     r0, [sp, #40]
    mov     r9, r2                  /* patch base */
    adds    r8, r2, r3              /* patch_end */
    str     r8, [sp, #16]           /* extra_end = patch_end */

    /* ctrl_len at +8 */
    adds    r0, r9, #8
    bl      bsdiff_offtin
    orr     r12, r1, r2
    cmp     r12, #0
    bne     .Lbs_fail
    mov     r6, r0                  /* ctrl_len */

    /* diff_len at +16 */
    adds    r0, r9, #16
    bl      bsdiff_offtin
    orr     r12, r1, r2
    cmp     r12, #0
    bne     .Lbs_fail
    mov     r7, r0                  /* diff_len */

    /* new_size at +24 */
    adds    r0, r9, #24
    bl      bsdiff_offtin
    orr     r12, r1, r2
    cmp     r12, #0
    bne     .Lbs_fail
    cmp     r0, r11                 /* new_size > new_cap? */
    bhi     .Lbs_fail
    str     r0, [sp, #20]           /* expected_new_size */

    /* Validate 32 + ctrl_len + diff_len <= patch_len */
    subs    r0, r8, r9              /* patch_len */
    subs    r0, r0, #32
    cmp     r6, r0
    bhi     .Lbs_fail
    subs    r0, r0, r6
    cmp     r7, r0
    bhi     .Lbs_fail

    /* Setup pointers: r6 = ctrl_ptr, r7 = diff_ptr, r8 = extra_ptr */
    adds    r9, r9, #32             /* ctrl_start */
    adds    r0, r9, r6              /* ctrl_end = diff_start */
    str     r0, [sp, #8]
    adds    r1, r0, r7              /* diff_end = extra_start */
    str     r1, [sp, #12]
    mov     r6, r9                  /* ctrl_ptr */
    mov     r7, r0                  /* diff_ptr */
    mov     r8, r1                  /* extra_ptr */
    b       .Lbs_loop

.Lbs_raw_init:
    /* --- Raw interleaved stream mode (crates/meshcore/src/ota.rs) --- */
    movs    r0, #0
    str     r0, [sp, #40]
    mvn     r0, #0
    str     r0, [sp, #20]           /* expected_new_size = -1 (any) */
    mov     r6, r2                  /* cur patch ptr */
    adds    r0, r2, r3              /* patch_end */
    str     r0, [sp, #8]
    str     r0, [sp, #12]
    str     r0, [sp, #16]

.Lbs_loop:
    ldr     r0, [sp, #8]            /* ctrl_end / patch_end */
    cmp     r6, r0
    bhs     .Lbs_done
    subs    r1, r0, r6
    cmp     r1, #24
    blo     .Lbs_fail

    /* Parse 24-byte control triple: mix (u64), copy (u64), seek (offtin64) */
    mov     r0, r6
    bl      bsdiff_offtin
    orr     r12, r1, r2
    cmp     r12, #0
    bne     .Lbs_fail               /* mix must be >= 0 and 32-bit */
    str     r0, [sp, #24]           /* mix */

    adds    r0, r6, #8
    bl      bsdiff_offtin
    orr     r12, r1, r2
    cmp     r12, #0
    bne     .Lbs_fail               /* copy must be >= 0 and 32-bit */
    str     r0, [sp, #28]           /* copy */

    adds    r0, r6, #16
    bl      bsdiff_offtin
    cmp     r1, #0
    bne     .Lbs_fail               /* |seek| must fit 32-bit */
    str     r0, [sp, #32]           /* seek_mag */
    str     r2, [sp, #36]           /* seek_neg */

    adds    r6, r6, #24

    /* In raw mode, diff follows ctrl immediately, and extra follows diff */
    ldr     r0, [sp, #40]
    cbnz    r0, .Lbs_check_bounds
    mov     r7, r6                  /* diff_ptr = cur */

.Lbs_check_bounds:
    ldr     r0, [sp, #24]           /* mix */
    ldr     r1, [sp, #28]           /* copy */
    /* Check old_pos + mix <= old_len */
    ldr     r2, [sp, #4]            /* old_len */
    subs    r2, r2, r4
    cmp     r0, r2
    bhi     .Lbs_fail
    /* Check out_pos + mix + copy <= new_cap */
    subs    r2, r11, r5
    cmp     r0, r2
    bhi     .Lbs_fail
    subs    r2, r2, r0
    cmp     r1, r2
    bhi     .Lbs_fail

    /* Check diff_ptr + mix <= diff_end */
    ldr     r2, [sp, #12]
    subs    r2, r2, r7
    cmp     r0, r2
    bhi     .Lbs_fail

    /* Mix: new_out[out_pos++] = old[old_pos++] + diff[diff_ptr++] */
    ldr     r3, [sp, #0]            /* old */
    cbz     r0, .Lbs_mix_done
.Lbs_mix_loop:
    ldrb    r1, [r3, r4]
    ldrb    r2, [r7], #1
    adds    r1, r1, r2
    strb    r1, [r10, r5]
    adds    r4, r4, #1
    adds    r5, r5, #1
    subs    r0, r0, #1
    bne     .Lbs_mix_loop
.Lbs_mix_done:

    /* In raw mode, extra_ptr = diff_ptr */
    ldr     r0, [sp, #40]
    cbnz    r0, .Lbs_do_copy
    mov     r8, r7

.Lbs_do_copy:
    ldr     r0, [sp, #28]           /* copy */
    ldr     r2, [sp, #16]           /* extra_end */
    subs    r2, r2, r8
    cmp     r0, r2
    bhi     .Lbs_fail
    cbz     r0, .Lbs_copy_done
.Lbs_copy_loop:
    ldrb    r1, [r8], #1
    strb    r1, [r10, r5]
    adds    r5, r5, #1
    subs    r0, r0, #1
    bne     .Lbs_copy_loop
.Lbs_copy_done:

    /* In raw mode, advance cur ptr = extra_ptr */
    ldr     r0, [sp, #40]
    cbnz    r0, .Lbs_do_seek
    mov     r6, r8

.Lbs_do_seek:
    /* Apply signed seek to old_pos; validate 0 <= old_pos <= old_len */
    ldr     r0, [sp, #32]           /* seek_mag */
    ldr     r1, [sp, #36]           /* seek_neg */
    ldr     r2, [sp, #4]            /* old_len */
    cbnz    r1, .Lbs_seek_neg
    /* Positive seek: check old_pos + mag <= old_len */
    subs    r3, r2, r4
    cmp     r0, r3
    bhi     .Lbs_fail
    adds    r4, r4, r0
    b       .Lbs_loop
.Lbs_seek_neg:
    /* Negative seek: check mag <= old_pos */
    cmp     r0, r4
    bhi     .Lbs_fail
    subs    r4, r4, r0
    b       .Lbs_loop

.Lbs_done:
    ldr     r0, [sp, #20]           /* expected_new_size */
    cmn     r0, #1
    beq     .Lbs_ok
    cmp     r5, r0
    bne     .Lbs_fail
.Lbs_ok:
    mov     r0, r5
    b       .Lbs_ret
.Lbs_fail:
    mvn     r0, #0
.Lbs_ret:
    add     sp, sp, #44
    pop     {r4-r11, pc}
    .size mc_bsdiff_apply, . - mc_bsdiff_apply
