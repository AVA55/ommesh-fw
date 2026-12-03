/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * In-Place Firmware Delta Planner & Power-Fail-Resumable Installer (MCIP v1)
 *
 * Port of C:\projects\meshcore_rust\crates\inplace\src\{lib.rs, plan.rs}.
 *
 * Exports:
 *   mc_inplace_parse_header(const u8 *page, u32 len, InplaceHeader *out)
 *       -> u32 (1=ok, 0=err)
 *   mc_inplace_lowest(const InplaceHeader *h, u32 p) -> u32
 *   mc_inplace_make_page(const InplaceHeader *h, u32 p, const u8 *rec,
 *                        u32 rec_len, old_read_cb cb, void *ctx, u8 *out4096)
 *       -> u32 (1=ok, 0=err)
 *       where cb(void *ctx, u32 old_off, u8 *dst, u32 len) -> u32 (1=ok, 0=err)
 *   mc_inplace_build_plan(const u8 *old, u32 old_len, const u8 *new_img,
 *                         u32 new_len, u32 shift, u8 *plan_buf, u32 plan_cap)
 *       -> i32 plan_len_or_neg1
 *   mc_inplace_reverse_plan(const u8 *old, u32 old_len, const u8 *new_img,
 *                           u32 new_len, u32 shift, u8 *rev_buf, u32 rev_cap)
 *       -> i32 rev_len_or_neg1
 *   mc_inplace_install_step(u8 *flash_sim, u32 flash_size, u32 app_off,
 *                           u32 plan_off, u32 req_off)
 *       -> u32 (1=ok, 0=err)
 *
 * Struct InplaceHeader (52 bytes, 4-byte aligned):
 *   +0   u32    old_len
 *   +4   u32    new_len
 *   +8   u32    shift
 *   +12  u32    pages
 *   +16  u32    len
 *   +20  u8[32] new_sha256
 * ============================================================================ */

    .include "meshcore_consts.inc"

    .equ IPH_OFF_OLD_LEN,   0
    .equ IPH_OFF_NEW_LEN,   4
    .equ IPH_OFF_SHIFT,     8
    .equ IPH_OFF_PAGES,     12
    .equ IPH_OFF_LEN,       16
    .equ IPH_OFF_SHA256,    20
    .equ IPH_STRUCT_SIZE,   52

    .equ INPLACE_MAX_PAGES, ((INPLACE_PAGE - INPLACE_FIXED_HDR) / 4) /* 1009 */

/* ============================================================================
 * mc_inplace_parse_header(const u8 *page, u32 len, InplaceHeader *out) -> u32
 *   a0 = page, a1 = len, a2 = out
 * ============================================================================ */
    .section .text.mc_inplace_parse_header, "ax", @progbits
    .balign 4
    .globl mc_inplace_parse_header
    .type mc_inplace_parse_header, @function
mc_inplace_parse_header:
    li   t0, INPLACE_FIXED_HDR
    bltu a1, t0, .Liph_err

    /* Check "MCIP" + version == 1 */
    lbu  t0, 0(a0)
    li   t1, 'M'
    bne  t0, t1, .Liph_err
    lbu  t0, 1(a0)
    li   t1, 'C'
    bne  t0, t1, .Liph_err
    lbu  t0, 2(a0)
    li   t1, 'I'
    bne  t0, t1, .Liph_err
    lbu  t0, 3(a0)
    li   t1, 'P'
    bne  t0, t1, .Liph_err
    lbu  t0, 4(a0)
    li   t1, INPLACE_VERSION
    bne  t0, t1, .Liph_err

    /* Read 5 little-endian u32 fields at +8, +12, +16, +20, +24 */
    addi t6, a0, 8
    mv   t5, a2
    li   a3, 5
.Liph_u32_loop:
    lbu  t0, 0(t6)
    lbu  t1, 1(t6)
    lbu  t2, 2(t6)
    lbu  t3, 3(t6)
    slli t1, t1, 8
    slli t2, t2, 16
    slli t3, t3, 24
    or   t0, t0, t1
    or   t2, t2, t3
    or   t0, t0, t2
    sw   t0, 0(t5)
    addi t6, t6, 4
    addi t5, t5, 4
    addi a3, a3, -1
    bnez a3, .Liph_u32_loop

    /* Validate header fields */
    lw   t0, IPH_OFF_NEW_LEN(a2)
    lw   t1, IPH_OFF_SHIFT(a2)
    lw   t2, IPH_OFF_PAGES(a2)
    lw   t3, IPH_OFF_LEN(a2)

    /* shift multiple of 4096 and >= 4096 */
    li   t4, (INPLACE_PAGE - 1)
    and  t5, t1, t4
    bnez t5, .Liph_err
    li   t4, INPLACE_PAGE
    bltu t1, t4, .Liph_err

    /* len >= 4096 */
    bltu t3, t4, .Liph_err

    /* pages in 1..=1009 and pages == ceil(new_len / 4096) */
    beqz t0, .Liph_err          /* new_len == 0 -> pages 0 invalid */
    beqz t2, .Liph_err
    li   t4, INPLACE_MAX_PAGES
    bgtu t2, t4, .Liph_err

    addi t5, t0, -1
    srli t5, t5, 12
    addi t5, t5, 1              /* ceil(new_len / 4096) without overflow */
    bne  t2, t5, .Liph_err

    /* len >= 60 + 4 * pages */
    slli t5, t2, 2
    addi t5, t5, INPLACE_FIXED_HDR
    bltu a1, t5, .Liph_err

    /* Copy 32-byte new_sha256 from page+28 to out+20 */
    addi t0, a0, 28
    addi t1, a2, IPH_OFF_SHA256
    li   t2, 32
.Liph_sha:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, .Liph_sha

    li   a0, 1
    ret

.Liph_err:
    li   a0, 0
    ret
    .size mc_inplace_parse_header, .-mc_inplace_parse_header

/* ============================================================================
 * mc_inplace_lowest(const InplaceHeader *h, u32 p) -> u32
 *   if p == 0 -> 0xFFFFFFFF else saturating_sub((p + 1) * 4096, h->shift)
 * ============================================================================ */
    .section .text.mc_inplace_lowest, "ax", @progbits
    .balign 4
    .globl mc_inplace_lowest
    .type mc_inplace_lowest, @function
mc_inplace_lowest:
    beqz a1, .Lipl_p0
    addi t0, a1, 1
    slli t0, t0, 12             /* (p + 1) * 4096 */
    lw   t1, IPH_OFF_SHIFT(a0)
    bleu t0, t1, .Lipl_zero
    sub  a0, t0, t1
    ret
.Lipl_zero:
    li   a0, 0
    ret
.Lipl_p0:
    li   a0, -1                 /* 0xFFFFFFFF */
    ret
    .size mc_inplace_lowest, .-mc_inplace_lowest

/* ============================================================================
 * mc_inplace_make_page(const InplaceHeader *h, u32 p, const u8 *rec,
 *                      u32 rec_len, old_read_cb cb, void *ctx, u8 *out4096)
 *                      -> u32 (1=ok, 0=err)
 *   a0 = h, a1 = p, a2 = rec, a3 = rec_len, a4 = cb, a5 = ctx, a6 = out4096
 * ============================================================================ */
    .section .text.mc_inplace_make_page, "ax", @progbits
    .balign 4
    .globl mc_inplace_make_page
    .type mc_inplace_make_page, @function
mc_inplace_make_page:
    addi sp, sp, -64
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

    mv   s0, a0                 /* h */
    mv   s1, a1                 /* p */
    mv   s2, a2                 /* rec */
    mv   s3, a3                 /* rec_len */
    mv   s4, a4                 /* cb */
    mv   s5, a5                 /* ctx */
    mv   s6, a6                 /* out4096 */

    /* Check p < h->pages */
    lw   t0, IPH_OFF_PAGES(s0)
    bgeu s1, t0, .Lmp_err

    /* page_len = min(4096, new_len - p * 4096) */
    lw   t0, IPH_OFF_NEW_LEN(s0)
    slli t1, s1, 12
    sub  s7, t0, t1             /* s7 = page_len */
    li   t2, INPLACE_PAGE
    bleu s7, t2, 1f
    mv   s7, t2
1:
    /* lowest = mc_inplace_lowest(h, p) */
    mv   a0, s0
    mv   a1, s1
    call mc_inplace_lowest
    mv   s8, a0                 /* s8 = lowest */

    li   s9, 0                  /* at = 0 */
    li   s10, 0                 /* pos = 0 */

.Lmp_loop:
    bgeu s10, s7, .Lmp_done
    bgeu s9, s3, .Lmp_err
    add  t0, s2, s9
    lbu  t1, 0(t0)              /* op */
    li   t2, INPLACE_OP_COPY
    beq  t1, t2, .Lmp_copy
    li   t2, INPLACE_OP_LITERAL
    beq  t1, t2, .Lmp_literal
    j    .Lmp_err

/* --- OP_COPY: [1][from u32 LE][n u16 LE][varint(zeros), varint(m), diff[m]]* --- */
.Lmp_copy:
    /* Need at + 7 <= rec_len */
    sub  t0, s3, s9
    li   t1, 7
    bltu t0, t1, .Lmp_err

    add  t2, s2, s9
    /* from (u32 LE at +1..+4) */
    lbu  t0, 1(t2)
    lbu  t1, 2(t2)
    lbu  t3, 3(t2)
    lbu  t4, 4(t2)
    slli t1, t1, 8
    slli t3, t3, 16
    slli t4, t4, 24
    or   t0, t0, t1
    or   t3, t3, t4
    or   t0, t0, t3             /* from */

    /* n (u16 LE at +5..+6) */
    lbu  t1, 5(t2)
    lbu  t3, 6(t2)
    slli t3, t3, 8
    or   s11, t1, t3            /* s11 = n */
    addi s9, s9, 7              /* at += 7 */

    /* Validate: n != 0, pos + n <= page_len, from >= lowest, from + n <= old_len */
    beqz s11, .Lmp_err
    sub  t1, s7, s10
    bgtu s11, t1, .Lmp_err
    bltu t0, s8, .Lmp_err       /* from < lowest -> forbidden! */
    lw   t1, IPH_OFF_OLD_LEN(s0)
    bgtu t0, t1, .Lmp_err
    sub  t1, t1, t0             /* old_len - from */
    bgtu s11, t1, .Lmp_err

    /* Call cb(ctx, from, out4096 + pos, n) */
    mv   a0, s5                 /* ctx */
    mv   a1, t0                 /* from */
    add  a2, s6, s10            /* dst = out4096 + pos */
    mv   a3, s11                /* len = n */
    jalr ra, s4, 0
    beqz a0, .Lmp_err

    /* Apply sparse diff runs until k == n */
    li   t6, 0                  /* k = 0 */
.Lmp_diff_loop:
    bgeu t6, s11, .Lmp_diff_done

    /* zeros = read_varint(rec, rec_len, &at) */
    jal  ra, .Lread_varint
    bltz a0, .Lmp_err
    add  t6, t6, a0             /* k += zeros */
    bgtu t6, s11, .Lmp_err

    /* m = read_varint(rec, rec_len, &at) */
    jal  ra, .Lread_varint
    bltz a0, .Lmp_err
    sub  t0, s11, t6            /* n - k */
    bgtu a0, t0, .Lmp_err       /* m > n - k */
    sub  t0, s3, s9             /* rec_len - at */
    bgtu a0, t0, .Lmp_err       /* m > rec_rem */

    /* Add diff[0..m] to out4096[pos + k .. pos + k + m] */
    beqz a0, .Lmp_diff_loop
    add  t0, s6, s10
    add  t0, t0, t6             /* dst = out4096 + pos + k */
    add  t1, s2, s9             /* diff_src = rec + at */
    add  t6, t6, a0
    add  s9, s9, a0
.Lmp_add_loop:
    lbu  t2, 0(t0)
    lbu  t3, 0(t1)
    add  t2, t2, t3
    sb   t2, 0(t0)
    addi t0, t0, 1
    addi t1, t1, 1
    addi a0, a0, -1
    bnez a0, .Lmp_add_loop
    j    .Lmp_diff_loop

.Lmp_diff_done:
    bne  t6, s11, .Lmp_err
    add  s10, s10, s11          /* pos += n */
    j    .Lmp_loop

/* --- OP_LITERAL: [2][n u16 LE][bytes[n]] --- */
.Lmp_literal:
    sub  t0, s3, s9
    li   t1, 3
    bltu t0, t1, .Lmp_err
    add  t2, s2, s9
    lbu  t0, 1(t2)
    lbu  t1, 2(t2)
    slli t1, t1, 8
    or   s11, t0, t1            /* n */
    addi s9, s9, 3

    beqz s11, .Lmp_err
    sub  t0, s7, s10
    bgtu s11, t0, .Lmp_err
    sub  t0, s3, s9
    bgtu s11, t0, .Lmp_err

    add  t0, s6, s10            /* dst */
    add  t1, s2, s9             /* src */
    add  s10, s10, s11
    add  s9, s9, s11
.Lmp_lit_copy:
    lbu  t2, 0(t1)
    sb   t2, 0(t0)
    addi t1, t1, 1
    addi t0, t0, 1
    addi s11, s11, -1
    bnez s11, .Lmp_lit_copy
    j    .Lmp_loop

.Lmp_done:
    /* Entire record must have been consumed (at == rec_len) */
    bne  s9, s3, .Lmp_err
    li   a0, 1
    j    .Lmp_ret

.Lmp_err:
    li   a0, 0

.Lmp_ret:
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
    addi sp, sp, 64
    ret

/* Leaf helper: .Lread_varint uses s2=rec, s3=rec_len, s9=at (updated).
 * Preserves t6! Uses t0..t4. Returns a0 = value or -1 on error. */
.Lread_varint:
    li   t0, 0                  /* v = 0 */
    li   t1, 0                  /* shift = 0 */
    li   t4, 21                 /* max shift + 7 (0, 7, 14) */
.Lrv_loop:
    bgeu s9, s3, .Lrv_err
    add  t2, s2, s9
    lbu  t3, 0(t2)
    addi s9, s9, 1
    andi t2, t3, 0x7F
    sll  t2, t2, t1
    or   t0, t0, t2
    andi t2, t3, 0x80
    beqz t2, .Lrv_ok
    addi t1, t1, 7
    bltu t1, t4, .Lrv_loop
.Lrv_err:
    li   a0, -1
    ret
.Lrv_ok:
    mv   a0, t0
    ret
    .size mc_inplace_make_page, .-mc_inplace_make_page

/* ============================================================================
 * mc_inplace_build_plan(const u8 *old, u32 old_len, const u8 *new_img,
 *                       u32 new_len, u32 shift, u8 *plan_buf, u32 plan_cap)
 *                       -> i32 plan_len_or_neg1
 *
 *   a0 = old, a1 = old_len, a2 = new_img, a3 = new_len,
 *   a4 = shift, a5 = plan_buf, a6 = plan_cap
 *
 * Builds an MCIP v1 plan respecting lowest(p):
 *   - Page 0 is always pure LITERAL (written last by installer).
 *   - Pages 1..N-1 emit sparse-diff COPY against old[page_off..] when smaller
 *     than LITERAL, automatically falling back to LITERAL if larger or past old_len.
 *   - Computes SHA-256(new_img) into header +28..+59.
 * ============================================================================ */
    .section .text.mc_inplace_build_plan, "ax", @progbits
    .balign 4
    .globl mc_inplace_build_plan
    .type mc_inplace_build_plan, @function
mc_inplace_build_plan:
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
    mv   s2, a2                 /* new_img */
    mv   s3, a3                 /* new_len */
    mv   s4, a4                 /* shift */
    mv   s5, a5                 /* plan_buf */
    mv   s6, a6                 /* plan_cap */

    /* Validate args */
    beqz s3, .Lbp_err           /* new_len == 0 */
    li   t0, (INPLACE_PAGE - 1)
    and  t1, s4, t0
    bnez t1, .Lbp_err           /* shift not 4096-aligned */
    li   t0, INPLACE_PAGE
    bltu s4, t0, .Lbp_err       /* shift < 4096 */
    bltu s6, t0, .Lbp_err       /* plan_cap < 4096 */

    /* pages = ceil(new_len / 4096), must be 1..=1009 */
    addi s7, s3, -1
    srli s7, s7, 12
    addi s7, s7, 1              /* s7 = pages */
    li   t0, INPLACE_MAX_PAGES
    bgtu s7, t0, .Lbp_err

    /* Zero first page (header page, 4096 bytes) */
    mv   t0, s5
    li   t1, INPLACE_PAGE
    add  t1, s5, t1
.Lbp_zero_hdr:
    sb   zero, 0(t0)
    addi t0, t0, 1
    bltu t0, t1, .Lbp_zero_hdr

    li   s8, INPLACE_PAGE       /* s8 = write_pos (starts at 4096) */
    li   s9, 0                  /* s9 = p = 0 */

.Lbp_page_loop:
    bgeu s9, s7, .Lbp_pages_done

    /* Record starts[p] = write_pos at plan_buf + 60 + 4*p (LE) */
    slli t0, s9, 2
    addi t0, t0, INPLACE_FIXED_HDR
    add  t0, s5, t0
    sb   s8, 0(t0)
    srli t1, s8, 8
    sb   t1, 1(t0)
    srli t1, s8, 16
    sb   t1, 2(t0)
    srli t1, s8, 24
    sb   t1, 3(t0)

    /* page_off = p * 4096, page_len = min(4096, new_len - page_off) */
    slli s10, s9, 12            /* s10 = page_off */
    sub  s11, s3, s10           /* s11 = page_len */
    li   t0, INPLACE_PAGE
    bleu s11, t0, 1f
    mv   s11, t0
1:
    /* Page 0 MUST be pure LITERAL; also if page_off >= old_len emit pure LITERAL */
    beqz s9, .Lbp_pure_literal
    bgeu s10, s1, .Lbp_pure_literal

    /* Compute copy_len = min(page_len, old_len - page_off) */
    sub  t0, s1, s10
    mv   a2, s11                /* a2 = copy_len */
    bleu a2, t0, 2f
    mv   a2, t0
2:
    /* Save copy_len (52), write_pos before COPY (56), limit (60) on stack */
    sw   a2, 52(sp)             /* copy_len */
    sw   s8, 56(sp)             /* saved write_pos */
    addi t0, s8, 3
    add  t0, t0, a2             /* lit_cost_end = saved + 3 + copy_len */
    bleu t0, s6, 3f
    mv   t0, s6
3:
    sw   t0, 60(sp)             /* max write_pos for COPY before falling back to LITERAL */

    /* Need at least 7 bytes for COPY header */
    addi t1, s8, 7
    bgtu t1, t0, .Lbp_copy_fallback

    /* Emit COPY header: [1][from=page_off u32 LE][copy_len u16 LE] */
    add  t2, s5, s8
    li   t3, INPLACE_OP_COPY
    sb   t3, 0(t2)
    sb   s10, 1(t2)
    srli t3, s10, 8
    sb   t3, 2(t2)
    srli t3, s10, 16
    sb   t3, 3(t2)
    srli t3, s10, 24
    sb   t3, 4(t2)
    sb   a2, 5(t2)
    srli t3, a2, 8
    sb   t3, 6(t2)
    addi s8, s8, 7

    /* Encode sparse diff runs for i in 0..copy_len */
    li   a3, 0                  /* a3 = i = 0 */
    add  a4, s0, s10            /* a4 = old + page_off */
    add  a5, s2, s10            /* a5 = new_img + page_off */

.Lbp_diff_run:
    bgeu a3, a2, .Lbp_copy_ok

    /* Count zeros: diff[i + z] == 0 */
    mv   t0, a3                 /* start scan */
.Lbp_zloop:
    bgeu t0, a2, .Lbp_zdone
    add  t1, a5, t0
    lbu  t1, 0(t1)
    add  t2, a4, t0
    lbu  t2, 0(t2)
    bne  t1, t2, .Lbp_zdone
    addi t0, t0, 1
    j    .Lbp_zloop
.Lbp_zdone:
    sub  t3, t0, a3             /* zeros = start - i */
    mv   t4, t0                 /* end = start */

    /* Scan non-zero run (keeping isolated single zeros inside run) */
.Lbp_nzloop:
    bgeu t4, a2, .Lbp_nzdone
    add  t1, a5, t4
    lbu  t1, 0(t1)
    add  t2, a4, t4
    lbu  t2, 0(t2)
    bne  t1, t2, .Lbp_nz_adv
    /* diff[end] == 0: stop unless end + 1 < copy_len && diff[end+1] != 0 */
    addi t5, t4, 1
    bgeu t5, a2, .Lbp_nzdone
    add  t1, a5, t5
    lbu  t1, 0(t1)
    add  t2, a4, t5
    lbu  t2, 0(t2)
    beq  t1, t2, .Lbp_nzdone
.Lbp_nz_adv:
    addi t4, t4, 1
    j    .Lbp_nzloop
.Lbp_nzdone:
    /* Emit varint(zeros=t3), varint(m=t4-t0), then m diff bytes */
    mv   a0, t3                 /* zeros */
    lw   a1, 60(sp)             /* limit */
    jal  ra, .Lput_varint
    beqz a0, .Lbp_copy_fallback

    sub  t5, t4, t0             /* m = end - start */
    mv   a0, t5
    lw   a1, 60(sp)
    jal  ra, .Lput_varint
    beqz a0, .Lbp_copy_fallback

    /* Check space for m diff bytes: write_pos + m <= limit */
    lw   a1, 60(sp)
    sub  t1, a1, s8
    bgtu t5, t1, .Lbp_copy_fallback

    /* Emit m diff bytes: (new[k] - old[k]) & 0xFF */
    mv   t3, t0                 /* k = start */
.Lbp_emit_diff:
    bgeu t3, t4, .Lbp_emit_diff_done
    add  t1, a5, t3
    lbu  t1, 0(t1)
    add  t2, a4, t3
    lbu  t2, 0(t2)
    sub  t1, t1, t2
    add  t2, s5, s8
    sb   t1, 0(t2)
    addi s8, s8, 1
    addi t3, t3, 1
    j    .Lbp_emit_diff
.Lbp_emit_diff_done:
    mv   a3, t4                 /* i = end */
    j    .Lbp_diff_run

.Lbp_copy_fallback:
    /* Rewind write_pos and emit LITERAL for copy_len bytes */
    lw   s8, 56(sp)
    lw   a2, 52(sp)
    add  a0, s2, s10            /* src = new_img + page_off */
    mv   a1, a2                 /* len = copy_len */
    jal  ra, .Lemit_literal
    beqz a0, .Lbp_err

.Lbp_copy_ok:
    /* If page_len > copy_len, emit LITERAL for remaining tail bytes */
    lw   a2, 52(sp)
    bgeu a2, s11, .Lbp_page_next
    add  a0, s2, s10
    add  a0, a0, a2             /* src = new_img + page_off + copy_len */
    sub  a1, s11, a2            /* rem = page_len - copy_len */
    jal  ra, .Lemit_literal
    beqz a0, .Lbp_err
    j    .Lbp_page_next

.Lbp_pure_literal:
    add  a0, s2, s10            /* src = new_img + page_off */
    mv   a1, s11                /* len = page_len */
    jal  ra, .Lemit_literal
    beqz a0, .Lbp_err

.Lbp_page_next:
    addi s9, s9, 1
    j    .Lbp_page_loop

.Lbp_pages_done:
    /* Fill fixed header fields at plan_buf + 0..+59 */
    li   t0, 'M'
    sb   t0, 0(s5)
    li   t0, 'C'
    sb   t0, 1(s5)
    li   t0, 'I'
    sb   t0, 2(s5)
    li   t0, 'P'
    sb   t0, 3(s5)
    li   t0, INPLACE_VERSION
    sb   t0, 4(s5)

    /* old_len (+8), new_len (+12), shift (+16), pages (+20), plan_len (+24) */
    addi a0, s5, 8
    mv   a1, s1
    jal  ra, .Lstore_u32_le
    addi a0, s5, 12
    mv   a1, s3
    jal  ra, .Lstore_u32_le
    addi a0, s5, 16
    mv   a1, s4
    jal  ra, .Lstore_u32_le
    addi a0, s5, 20
    mv   a1, s7
    jal  ra, .Lstore_u32_le
    addi a0, s5, 24
    mv   a1, s8
    jal  ra, .Lstore_u32_le

    /* Compute SHA-256(new_img, new_len) into plan_buf + 28 */
    mv   a0, s2
    mv   a1, s3
    addi a2, s5, 28
    call mc_sha256

    mv   a0, s8                 /* return total plan length */
    j    .Lbp_ret

.Lbp_err:
    li   a0, -1

.Lbp_ret:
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

/* Leaf helper: .Lput_varint(a0=val, a1=limit) -> a0 (1=ok, 0=overflow).
 * Writes into s5[s8++]. Preserves t0, t4, a2..a5! Uses ONLY t1, t2. */
.Lput_varint:
.Lpv_loop:
    bgeu s8, a1, .Lpv_err
    li   t1, 0x80
    bltu a0, t1, .Lpv_last
    ori  t2, a0, 0x80
    add  t1, s5, s8
    sb   t2, 0(t1)
    addi s8, s8, 1
    srli a0, a0, 7
    j    .Lpv_loop
.Lpv_last:
    add  t1, s5, s8
    sb   a0, 0(t1)
    addi s8, s8, 1
    li   a0, 1
    ret
.Lpv_err:
    li   a0, 0
    ret

/* Leaf helper: .Lemit_literal(a0=src, a1=len) -> a0 (1=ok, 0=overflow).
 * Appends [LITERAL][len u16 LE][bytes] to s5[s8..] within s6=plan_cap. */
.Lemit_literal:
    sub  t0, s6, s8
    addi t1, a1, 3
    bgtu t1, t0, .Lel_err
    add  t2, s5, s8
    li   t3, INPLACE_OP_LITERAL
    sb   t3, 0(t2)
    sb   a1, 1(t2)
    srli t3, a1, 8
    sb   t3, 2(t2)
    addi s8, s8, 3
    addi t2, t2, 3
    beqz a1, .Lel_ok
    mv   t0, a1
.Lel_cpy:
    lbu  t3, 0(a0)
    sb   t3, 0(t2)
    addi a0, a0, 1
    addi t2, t2, 1
    addi t0, t0, -1
    bnez t0, .Lel_cpy
    add  s8, s8, a1
.Lel_ok:
    li   a0, 1
    ret
.Lel_err:
    li   a0, 0
    ret

.Lstore_u32_le:
    sb   a1, 0(a0)
    srli t0, a1, 8
    sb   t0, 1(a0)
    srli t0, a1, 16
    sb   t0, 2(a0)
    srli t0, a1, 24
    sb   t0, 3(a0)
    ret
    .size mc_inplace_build_plan, .-mc_inplace_build_plan

/* ============================================================================
 * mc_inplace_reverse_plan(const u8 *old, u32 old_len, const u8 *new_img,
 *                         u32 new_len, u32 shift, u8 *rev_buf, u32 rev_cap)
 *                         -> i32 rev_len_or_neg1
 *   Builds rollback plan: new_img -> old.
 * ============================================================================ */
    .section .text.mc_inplace_reverse_plan, "ax", @progbits
    .balign 4
    .globl mc_inplace_reverse_plan
    .type mc_inplace_reverse_plan, @function
mc_inplace_reverse_plan:
    mv   t0, a0
    mv   t1, a1
    mv   a0, a2
    mv   a1, a3
    mv   a2, t0
    mv   a3, t1
    tail mc_inplace_build_plan
    .size mc_inplace_reverse_plan, .-mc_inplace_reverse_plan

/* ============================================================================
 * mc_inplace_install_step(u8 *flash_sim, u32 flash_size, u32 app_off,
 *                         u32 plan_off, u32 req_off) -> u32 (1=ok, 0=err)
 *
 *   a0 = flash_sim
 *   a1 = flash_size
 *   a2 = app_off
 *   a3 = plan_off
 *   a4 = req_off
 *
 * Request page at flash_sim + req_off (MCRS-IP1):
 *   +0..+7   : "MCRS-IP1"
 *   +8..+11  : plan_at (offset from plan_off)
 *   +12..+15 : ~plan_at
 *   +16..+19 : plan_len
 *   +20..+23 : ~plan_len
 *   +24..+27 : old_len
 *   +28..+31 : ~old_len
 *   +32..    : step log (u32[steps], 0xFFFFFFFF -> 0x00000000 when completed)
 *
 * Stack frame (4224 bytes, 16-byte aligned; all low offsets <= 124):
 *   +0..+55    : saved ra, s0..s11 (13 words = 52B + 4B pad)
 *   +56..+63   : locals: plan_ptr (+56), old_pages (+60)
 *   +64..+115  : InplaceHeader (52B)
 *   +116..+127 : locals: steps (+116), req_ptr (+120)
 *   +128..+4223: page_buf[4096]
 * ============================================================================ */
    .equ IS_PLAN_PTR,  56
    .equ IS_OLD_PAGES, 60
    .equ IS_HDR_OFF,   64
    .equ IS_STEPS,     116
    .equ IS_REQ_PTR,   120
    .equ IS_PAGE_BUF,  128
    .equ IS_FRAME,     4224

    .section .text.mc_inplace_install_step, "ax", @progbits
    .balign 4
    .globl mc_inplace_install_step
    .type mc_inplace_install_step, @function
mc_inplace_install_step:
    li   t0, -IS_FRAME
    add  sp, sp, t0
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

    mv   s0, a0                 /* flash_sim */
    mv   s1, a1                 /* flash_size */
    mv   s2, a2                 /* app_off */
    mv   s3, a3                 /* plan_off */
    mv   s4, a4                 /* req_off */

    /* Validate req_off + 4096 <= flash_size */
    li   t0, INPLACE_PAGE
    bgtu s4, s1, .Lis_err
    sub  t1, s1, s4
    bltu t1, t0, .Lis_err

    /* Verify MCRS-IP1 request magic + bitwise complements */
    add  s5, s0, s4             /* req_ptr = flash_sim + req_off */
    sw   s5, IS_REQ_PTR(sp)

    mv   a0, s5
    jal  ra, .Lload_u32_le
    li   t0, 0x5352434D         /* "MCRS" LE */
    bne  a0, t0, .Lis_err

    addi a0, s5, 4
    jal  ra, .Lload_u32_le
    li   t0, 0x3150492D         /* "-IP1" LE */
    bne  a0, t0, .Lis_err

    /* plan_at (+8) and ~plan_at (+12) */
    addi a0, s5, 8
    jal  ra, .Lload_u32_le
    mv   s6, a0                 /* plan_at */
    addi a0, s5, 12
    jal  ra, .Lload_u32_le
    not  t0, s6
    bne  a0, t0, .Lis_err

    /* plan_len (+16) and ~plan_len (+20) */
    addi a0, s5, 16
    jal  ra, .Lload_u32_le
    mv   s7, a0                 /* plan_len */
    addi a0, s5, 20
    jal  ra, .Lload_u32_le
    not  t0, s7
    bne  a0, t0, .Lis_err

    /* old_len (+24) and ~old_len (+28) */
    addi a0, s5, 24
    jal  ra, .Lload_u32_le
    mv   s8, a0                 /* old_len */
    addi a0, s5, 28
    jal  ra, .Lload_u32_le
    not  t0, s8
    bne  a0, t0, .Lis_err

    /* Validate plan bounds: plan_off + plan_at + plan_len <= flash_size */
    bgtu s3, s1, .Lis_err
    sub  t0, s1, s3
    bgtu s6, t0, .Lis_err
    add  t1, s3, s6             /* total plan offset */
    sub  t0, s1, t1
    li   t2, INPLACE_PAGE
    bltu t0, t2, .Lis_err
    bgtu s7, t0, .Lis_err

    add  s9, s0, t1             /* s9 = plan_ptr */
    sw   s9, IS_PLAN_PTR(sp)

    /* Parse MCIP v1 header */
    mv   a0, s9
    li   a1, INPLACE_PAGE
    addi a2, sp, IS_HDR_OFF
    call mc_inplace_parse_header
    beqz a0, .Lis_err

    /* Verify header matches request */
    lw   t0, (IS_HDR_OFF + IPH_OFF_LEN)(sp)
    bne  t0, s7, .Lis_err
    lw   t0, (IS_HDR_OFF + IPH_OFF_OLD_LEN)(sp)
    bne  t0, s8, .Lis_err

    /* Check app_off + old_len + shift <= flash_size and app_off + new_len <= flash_size */
    lw   t1, (IS_HDR_OFF + IPH_OFF_SHIFT)(sp)
    lw   t2, (IS_HDR_OFF + IPH_OFF_NEW_LEN)(sp)
    bgtu s2, s1, .Lis_err
    sub  t0, s1, s2             /* room = flash_size - app_off */
    bgtu s8, t0, .Lis_err
    sub  t3, t0, s8
    bgtu t1, t3, .Lis_err       /* old_len + shift > room */
    bgtu t2, t0, .Lis_err       /* new_len > room */

    /* Compute old_pages = ceil(old_len / 4096) and total steps = old_pages + new_pages */
    li   s10, 0
    beqz s8, 1f
    addi s10, s8, -1
    srli s10, s10, 12
    addi s10, s10, 1            /* s10 = old_pages */
1:
    sw   s10, IS_OLD_PAGES(sp)
    lw   t0, (IS_HDR_OFF + IPH_OFF_PAGES)(sp)
    add  s11, s10, t0           /* s11 = steps */
    /* Log fits in request page: (4096 - 32) / 4 = 1016 entries */
    li   t1, ((INPLACE_PAGE - INPLACE_REQ_LOG_OFF) / 4)
    bgtu s11, t1, .Lis_err
    sw   s11, IS_STEPS(sp)

    /* Scan log at req_ptr + 32 to find first unlogged step `done` */
    li   s6, 0                  /* s = 0 */
.Lis_scan_log:
    bgeu s6, s11, .Lis_ok       /* all steps already logged! */
    slli t0, s6, 2
    addi t0, t0, INPLACE_REQ_LOG_OFF
    add  a0, s5, t0
    jal  ra, .Lload_u32_le
    bnez a0, .Lis_step_loop     /* found first unlogged step */
    addi s6, s6, 1
    j    .Lis_scan_log

/* --- Execute steps s = done .. steps - 1 --- */
.Lis_step_loop:
    lw   s11, IS_STEPS(sp)
    bgeu s6, s11, .Lis_ok
    lw   s10, IS_OLD_PAGES(sp)
    bgeu s6, s10, .Lis_write_new

    /* Phase 1: Shift old page k = old_pages - 1 - s up by shift */
    sub  t0, s10, s6
    addi t0, t0, -1             /* k */
    slli t0, t0, 12             /* k * 4096 */
    add  t1, s0, s2
    add  t1, t1, t0             /* src = flash_sim + app_off + k*4096 */
    lw   t2, (IS_HDR_OFF + IPH_OFF_SHIFT)(sp)
    add  t2, t1, t2             /* dst = src + shift */
    /* Bounds check dst + 4096 <= flash_sim + flash_size */
    add  t3, s0, s1
    li   t4, INPLACE_PAGE
    sub  t3, t3, t4
    bgtu t2, t3, .Lis_err

    /* Copy 4096 bytes */
    add  t4, t1, t4             /* src_end */
.Lis_shift_cpy:
    lbu  t5, 0(t1)
    sb   t5, 0(t2)
    addi t1, t1, 1
    addi t2, t2, 1
    bltu t1, t4, .Lis_shift_cpy
    j    .Lis_log_step

.Lis_write_new:
    /* Phase 2: Build new page p (pages 1..N-1 first, page 0 LAST) */
    sub  t0, s6, s10            /* i = s - old_pages */
    lw   t1, (IS_HDR_OFF + IPH_OFF_PAGES)(sp)
    addi t2, t0, 1
    mv   s7, t2                 /* p = i + 1 */
    bltu t2, t1, 1f
    li   s7, 0                  /* final step -> p = 0 */
1:
    /* Look up record range [rec_from, rec_to) from plan header table */
    lw   s9, IS_PLAN_PTR(sp)
    slli t0, s7, 2
    addi t0, t0, INPLACE_FIXED_HDR
    add  a0, s9, t0
    jal  ra, .Lload_u32_le
    mv   s8, a0                 /* rec_from */

    lw   t1, (IS_HDR_OFF + IPH_OFF_PAGES)(sp)
    addi t2, s7, 1
    bgeu t2, t1, 2f
    slli t0, t2, 2
    addi t0, t0, INPLACE_FIXED_HDR
    add  a0, s9, t0
    jal  ra, .Lload_u32_le
    j    3f
2:
    lw   a0, (IS_HDR_OFF + IPH_OFF_LEN)(sp)
3:
    /* Validate 4096 <= rec_from <= rec_to <= hdr.len */
    li   t0, INPLACE_PAGE
    bltu s8, t0, .Lis_err
    bgtu s8, a0, .Lis_err
    lw   t1, (IS_HDR_OFF + IPH_OFF_LEN)(sp)
    bgtu a0, t1, .Lis_err
    sub  a3, a0, s8             /* rec_len = rec_to - rec_from */

    /* Fill page_buf[4096] at sp + IS_PAGE_BUF with 0xFF (erased NOR flash) */
    addi t0, sp, IS_PAGE_BUF
    li   t1, INPLACE_PAGE
    add  t1, t0, t1
    li   t2, 0xFF
.Lis_fill_ff:
    sb   t2, 0(t0)
    addi t0, t0, 1
    bltu t0, t1, .Lis_fill_ff

    /* Call mc_inplace_make_page(&hdr, p, plan + rec_from, rec_len,
     *                           inplace_mem_read_cb, flash_sim + app_off + shift, page_buf) */
    addi a0, sp, IS_HDR_OFF
    mv   a1, s7                 /* p */
    add  a2, s9, s8             /* rec */
    /* a3 already rec_len */
    la   a4, inplace_mem_read_cb
    lw   t0, (IS_HDR_OFF + IPH_OFF_SHIFT)(sp)
    add  a5, s0, s2
    add  a5, a5, t0             /* ctx = flash_sim + app_off + shift */
    addi a6, sp, IS_PAGE_BUF    /* out4096 */
    call mc_inplace_make_page
    beqz a0, .Lis_err

    /* Write page_buf to flash_sim + app_off + p * 4096 */
    slli t0, s7, 12
    add  t1, s0, s2
    add  t1, t1, t0             /* dst */
    addi t2, sp, IS_PAGE_BUF    /* src */
    li   t3, INPLACE_PAGE
    add  t3, t2, t3             /* src_end */
.Lis_wr_page:
    lbu  t4, 0(t2)
    sb   t4, 0(t1)
    addi t2, t2, 1
    addi t1, t1, 1
    bltu t2, t3, .Lis_wr_page

.Lis_log_step:
    /* Mark step s complete by zeroing u32 at req_ptr + 32 + 4*s */
    lw   s5, IS_REQ_PTR(sp)
    slli t0, s6, 2
    addi t0, t0, INPLACE_REQ_LOG_OFF
    add  t0, s5, t0
    sb   zero, 0(t0)
    sb   zero, 1(t0)
    sb   zero, 2(t0)
    sb   zero, 3(t0)

    addi s6, s6, 1
    j    .Lis_step_loop

.Lis_ok:
    li   a0, 1
    j    .Lis_ret

.Lis_err:
    li   a0, 0

.Lis_ret:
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
    li   t0, IS_FRAME
    add  sp, sp, t0
    ret

.Lload_u32_le:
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
    ret
    .size mc_inplace_install_step, .-mc_inplace_install_step

/* Internal callback: inplace_mem_read_cb(ctx=base_ptr, old_off, dst, len) -> 1 */
    .balign 4
    .type inplace_mem_read_cb, @function
inplace_mem_read_cb:
    beqz a3, 2f
    add  t0, a0, a1             /* src = base_ptr + old_off */
    add  t1, t0, a3             /* end */
1:
    lbu  t2, 0(t0)
    sb   t2, 0(a2)
    addi t0, t0, 1
    addi a2, a2, 1
    bltu t0, t1, 1b
2:
    li   a0, 1
    ret
    .size inplace_mem_read_cb, .-inplace_mem_read_cb
