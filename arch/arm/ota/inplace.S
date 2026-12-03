/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) In-Place Flash Planner
 * Port of C:\projects\meshcore_rust\crates\inplace\src\{lib.rs, plan.rs}
 *
 * Struct InplaceHeader (52 bytes, 4-byte aligned):
 *   +0   u32    old_len
 *   +4   u32    new_len
 *   +8   u32    shift        (multiple of 4096, >= 4096)
 *   +12  u32    pages        (ceil(new_len / 4096), 1..=1009)
 *   +16  u32    len          (total plan bytes including 4096B header page)
 *   +20  u8[32] new_sha256
 *
 * Exported functions (AAPCS, pure Thumb-2):
 *   u32 mc_inplace_parse_header(const u8 *page, u32 len, InplaceHeader *out)
 *   u32 mc_inplace_lowest(const InplaceHeader *h, u32 p)
 *   u32 mc_inplace_make_page(const InplaceHeader *h, u32 p,
 *                            const u8 *rec, u32 rec_len,
 *                            old_read_cb cb, void *ctx, u8 *out4096)
 *       where cb: u32 (*cb)(void *ctx, u32 old_off, u8 *dst, u32 len) -> 1=ok, 0=err
 *   i32 mc_inplace_build_plan(const u8 *old, u32 old_len,
 *                             const u8 *new_img, u32 new_len,
 *                             u32 shift, u8 *plan_buf, u32 plan_cap)
 *   i32 mc_inplace_reverse_plan(const u8 *old, u32 old_len,
 *                               const u8 *new_img, u32 new_len,
 *                               u32 shift, u8 *rev_buf, u32 rev_cap)
 *   u32 mc_inplace_install_one_step(u8 *flash_sim, u32 flash_size,
 *                                   u32 app_off, u32 plan_off, u32 req_off)
 *       returns 0=err, 1=all_done, 2=one_step_logged_more_remain
 *   u32 mc_inplace_install_step(u8 *flash_sim, u32 flash_size,
 *                               u32 app_off, u32 plan_off, u32 req_off)
 *       returns 1=ok (completed/resumed), 0=err
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

    .equ IH_OFF_OLD_LEN,        0
    .equ IH_OFF_NEW_LEN,        4
    .equ IH_OFF_SHIFT,          8
    .equ IH_OFF_PAGES,          12
    .equ IH_OFF_LEN,            16
    .equ IH_OFF_SHA256,         20
    .equ IH_STRUCT_SIZE,        52
    .equ INPLACE_MAX_PAGES,     1009    /* (4096 - 60) / 4 */
    .equ INPLACE_MAX_STEPS,     1016    /* (4096 - 32) / 4 */

/* ============================================================================
 * Internal helpers: unaligned LE u16/u32 reads and LEB128 varint decode/encode
 * ============================================================================ */
    .section .text.inplace_helpers, "ax", %progbits
    .thumb_func
    .type ip_read_u32, %function
ip_read_u32:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    ldrb    r12, [r0, #3]
    orr     r1, r1, r2, lsl #8
    orr     r1, r1, r3, lsl #16
    orr     r0, r1, r12, lsl #24
    bx      lr
    .size ip_read_u32, . - ip_read_u32

    .thumb_func
    .type ip_write_u32, %function
ip_write_u32:
    strb    r1, [r0, #0]
    lsrs    r2, r1, #8
    strb    r2, [r0, #1]
    lsrs    r2, r1, #16
    strb    r2, [r0, #2]
    lsrs    r2, r1, #24
    strb    r2, [r0, #3]
    bx      lr
    .size ip_write_u32, . - ip_write_u32

/* Decode LEB128 varint (up to 3 bytes, shifts 0/7/14, exact match to lib.rs:124).
 *   r0 = buf, r1 = len, r2 = cur_at
 *   returns: r0 = val (or -1 on error), r1 = new_at */
    .thumb_func
    .type ip_read_varint, %function
ip_read_varint:
    push    {r4-r5, lr}
    movs    r3, #0                  /* val */
    movs    r4, #0                  /* shift = 0, 7, 14 */
.Liv_loop:
    cmp     r2, r1
    bhs     .Liv_err
    ldrb    r5, [r0, r2]
    adds    r2, r2, #1
    and     r12, r5, #0x7F
    lsl     r12, r12, r4
    orr     r3, r3, r12
    tst     r5, #0x80
    beq     .Liv_ok
    adds    r4, r4, #7
    cmp     r4, #21
    blo     .Liv_loop
.Liv_err:
    mvn     r0, #0
    mov     r1, r2
    pop     {r4-r5, pc}
.Liv_ok:
    mov     r0, r3
    mov     r1, r2
    pop     {r4-r5, pc}
    .size ip_read_varint, . - ip_read_varint

/* Encode LEB128 varint into plan_buf[pos..cap].
 *   r0 = buf, r1 = cap, r2 = pos, r3 = val
 *   returns: r0 = new_pos (or -1 on overflow) */
    .thumb_func
    .type ip_write_varint, %function
ip_write_varint:
.Lwv_loop:
    cmp     r2, r1
    bhs     .Lwv_err
    cmp     r3, #0x80
    blo     .Lwv_last
    and     r12, r3, #0x7F
    orr     r12, r12, #0x80
    strb    r12, [r0, r2]
    adds    r2, r2, #1
    lsrs    r3, r3, #7
    b       .Lwv_loop
.Lwv_last:
    strb    r3, [r0, r2]
    adds    r0, r2, #1
    bx      lr
.Lwv_err:
    mvn     r0, #0
    bx      lr
    .size ip_write_varint, . - ip_write_varint

/* ============================================================================
 * u32 mc_inplace_parse_header(const u8 *page, u32 len, InplaceHeader *out)
 *   Returns 1 on valid MCIP v1 header, 0 on error.
 * ============================================================================ */
    .section .text.mc_inplace_parse_header, "ax", %progbits
    .global mc_inplace_parse_header
    .thumb_func
    .type mc_inplace_parse_header, %function
mc_inplace_parse_header:
    push    {r4-r7, lr}
    mov     r4, r0                  /* page */
    mov     r5, r1                  /* len */
    mov     r6, r2                  /* out */

    cmp     r4, #0
    beq     .Lph_err
    cmp     r6, #0
    beq     .Lph_err
    cmp     r5, #INPLACE_FIXED_HDR  /* >= 60 */
    blo     .Lph_err

    /* Check "MCIP" + version == 1 */
    ldrb    r0, [r4, #0]
    cmp     r0, #'M'
    bne     .Lph_err
    ldrb    r0, [r4, #1]
    cmp     r0, #'C'
    bne     .Lph_err
    ldrb    r0, [r4, #2]
    cmp     r0, #'I'
    bne     .Lph_err
    ldrb    r0, [r4, #3]
    cmp     r0, #'P'
    bne     .Lph_err
    ldrb    r0, [r4, #4]
    cmp     r0, #INPLACE_VERSION
    bne     .Lph_err

    /* Load u32 fields: old_len(+8), new_len(+12), shift(+16), pages(+20), len(+24) */
    adds    r0, r4, #8
    bl      ip_read_u32
    str     r0, [r6, #IH_OFF_OLD_LEN]

    adds    r0, r4, #12
    bl      ip_read_u32
    str     r0, [r6, #IH_OFF_NEW_LEN]
    mov     r7, r0                  /* new_len */

    adds    r0, r4, #16
    bl      ip_read_u32
    str     r0, [r6, #IH_OFF_SHIFT]
    /* shift must be multiple of 4096 and >= 4096 */
    movw    r1, #4095
    tst     r0, r1
    bne     .Lph_err
    cmp     r0, #INPLACE_PAGE
    blo     .Lph_err

    adds    r0, r4, #20
    bl      ip_read_u32
    str     r0, [r6, #IH_OFF_PAGES]
    /* 1 <= pages <= 1009 */
    cmp     r0, #0
    beq     .Lph_err
    movw    r1, #INPLACE_MAX_PAGES
    cmp     r0, r1
    bhi     .Lph_err
    /* pages == ceil(new_len / 4096): new_len > 0 && ((new_len - 1) >> 12) + 1 == pages */
    cmp     r7, #0
    beq     .Lph_err
    subs    r1, r7, #1
    lsrs    r1, r1, #12
    adds    r1, r1, #1
    cmp     r0, r1
    bne     .Lph_err
    /* len >= 60 + 4 * pages */
    lsls    r1, r0, #2
    adds    r1, r1, #INPLACE_FIXED_HDR
    cmp     r5, r1
    blo     .Lph_err

    adds    r0, r4, #24
    bl      ip_read_u32
    str     r0, [r6, #IH_OFF_LEN]
    cmp     r0, #INPLACE_PAGE
    blo     .Lph_err

    /* Copy new_sha256 (32B from page+28 to out+20) */
    movs    r1, #0
.Lph_sha:
    adds    r2, r1, #28
    ldrb    r0, [r4, r2]
    adds    r3, r1, #IH_OFF_SHA256
    strb    r0, [r6, r3]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     .Lph_sha

    movs    r0, #1
    pop     {r4-r7, pc}
.Lph_err:
    movs    r0, #0
    pop     {r4-r7, pc}
    .size mc_inplace_parse_header, . - mc_inplace_parse_header

/* ============================================================================
 * u32 mc_inplace_lowest(const InplaceHeader *h, u32 p)
 *   if p == 0 -> 0xFFFFFFFF
 *   else saturating_sub((p + 1) * 4096, h->shift)
 * ============================================================================ */
    .section .text.mc_inplace_lowest, "ax", %progbits
    .global mc_inplace_lowest
    .thumb_func
    .type mc_inplace_lowest, %function
mc_inplace_lowest:
    cbnz    r1, .Llow_nonzero
    mvn     r0, #0                  /* 0xFFFFFFFF */
    bx      lr
.Llow_nonzero:
    adds    r1, r1, #1
    lsls    r1, r1, #12             /* (p + 1) * 4096 */
    ldr     r2, [r0, #IH_OFF_SHIFT]
    subs    r0, r1, r2
    it      lo
    movlo   r0, #0                  /* saturating_sub */
    bx      lr
    .size mc_inplace_lowest, . - mc_inplace_lowest

/* ============================================================================
 * u32 mc_inplace_make_page(const InplaceHeader *h, u32 p,
 *                          const u8 *rec, u32 rec_len,
 *                          old_read_cb cb, void *ctx, u8 *out4096)
 *   r0=h, r1=p, r2=rec, r3=rec_len, [sp,#0]=cb, [sp,#4]=ctx, [sp,#8]=out4096
 *   Returns 1 on success, 0 on error.
 * ============================================================================ */
    .section .text.mc_inplace_make_page, "ax", %progbits
    .global mc_inplace_make_page
    .thumb_func
    .type mc_inplace_make_page, %function
mc_inplace_make_page:
    push    {r4-r11, lr}
    /* Saved 9 regs = 36 bytes: cb=[sp,#36], ctx=[sp,#40], out4096=[sp,#44] */
    ldr     r12, [sp, #36]          /* cb */
    ldr     r4,  [sp, #40]          /* ctx */
    ldr     r5,  [sp, #44]          /* out4096 */
    sub     sp, sp, #28             /* 36 + 28 = 64 (8B aligned) */
    /* Locals:
     * [sp + 0]  h
     * [sp + 4]  cb
     * [sp + 8]  ctx
     * [sp + 12] lowest
     * [sp + 16] page_len
     * [sp + 20] op_n
     * [sp + 24] op_k
     */
    str     r0, [sp, #0]
    str     r12, [sp, #4]
    str     r4, [sp, #8]

    mov     r8, r2                  /* rec */
    mov     r9, r3                  /* rec_len */
    mov     r10, r5                 /* out4096 */

    /* Validate p < h->pages */
    ldr     r2, [r0, #IH_OFF_PAGES]
    cmp     r1, r2
    bhs     .Lmp_err

    /* page_len = min(4096, h->new_len - p * 4096) */
    ldr     r2, [r0, #IH_OFF_NEW_LEN]
    lsls    r3, r1, #12
    subs    r2, r2, r3
    cmp     r2, #INPLACE_PAGE
    it      hi
    movhi   r2, #INPLACE_PAGE
    str     r2, [sp, #16]           /* page_len */

    /* lowest = mc_inplace_lowest(h, p) */
    bl      mc_inplace_lowest
    str     r0, [sp, #12]           /* lowest */

    movs    r6, #0                  /* at */
    movs    r7, #0                  /* pos */

.Lmp_loop:
    ldr     r0, [sp, #16]           /* page_len */
    cmp     r7, r0
    bhs     .Lmp_done
    cmp     r6, r9
    bhs     .Lmp_err
    ldrb    r0, [r8, r6]            /* op */
    cmp     r0, #INPLACE_OP_COPY
    beq     .Lmp_copy
    cmp     r0, #INPLACE_OP_LITERAL
    beq     .Lmp_literal
    b       .Lmp_err

/* ---- COPY op: [1][from u32 LE][n u16 LE][varint zeros, varint m, m bytes]... ---- */
.Lmp_copy:
    adds    r0, r6, #7
    cmp     r0, r9
    bhi     .Lmp_err

    adds    r0, r8, r6
    adds    r0, r0, #1
    bl      ip_read_u32
    mov     r4, r0                  /* from */

    adds    r0, r6, #5
    ldrb    r1, [r8, r0]
    adds    r0, r0, #1
    ldrb    r2, [r8, r0]
    orr     r5, r1, r2, lsl #8      /* n */
    adds    r6, r6, #7              /* at += 7 */

    /* Validate n > 0, pos + n <= page_len, from >= lowest, from + n <= old_len */
    cmp     r5, #0
    beq     .Lmp_err
    ldr     r0, [sp, #16]           /* page_len */
    subs    r0, r0, r7
    cmp     r5, r0
    bhi     .Lmp_err
    ldr     r0, [sp, #12]           /* lowest */
    cmp     r4, r0
    blo     .Lmp_err
    ldr     r1, [sp, #0]            /* h */
    ldr     r0, [r1, #IH_OFF_OLD_LEN]
    cmp     r4, r0
    bhi     .Lmp_err
    subs    r0, r0, r4
    cmp     r5, r0
    bhi     .Lmp_err

    /* Call cb(ctx, from, out4096 + pos, n) */
    ldr     r0, [sp, #8]            /* ctx */
    mov     r1, r4                  /* from */
    adds    r2, r10, r7             /* dst */
    mov     r3, r5                  /* n */
    ldr     r12, [sp, #4]           /* cb */
    blx     r12
    cmp     r0, #0
    beq     .Lmp_err

    str     r5, [sp, #20]           /* op_n */
    movs    r11, #0                 /* k = 0 */

.Lmp_diff_loop:
    ldr     r5, [sp, #20]           /* n */
    cmp     r11, r5
    bhs     .Lmp_diff_end

    /* zeros = varint() */
    mov     r0, r8
    mov     r1, r9
    mov     r2, r6
    bl      ip_read_varint
    cmp     r0, #0
    blt     .Lmp_err
    mov     r6, r1                  /* at */
    adds    r11, r11, r0            /* k += zeros */

    /* m = varint() */
    mov     r0, r8
    mov     r1, r9
    mov     r2, r6
    bl      ip_read_varint
    cmp     r0, #0
    blt     .Lmp_err
    mov     r6, r1                  /* at */
    mov     r4, r0                  /* m */

    /* Check k + m <= n and at + m <= rec_len */
    ldr     r5, [sp, #20]
    cmp     r11, r5
    bhi     .Lmp_err
    subs    r0, r5, r11
    cmp     r4, r0
    bhi     .Lmp_err
    subs    r0, r9, r6
    cmp     r4, r0
    bhi     .Lmp_err

    /* Add m diff bytes to out4096[pos + k .. pos + k + m] */
    adds    r1, r10, r7
    adds    r1, r1, r11             /* dst + k */
    cmp     r4, #0
    beq     .Lmp_diff_loop
    adds    r11, r11, r4            /* k += m */
.Lmp_add_bytes:
    ldrb    r2, [r1]
    ldrb    r3, [r8, r6]
    adds    r2, r2, r3
    strb    r2, [r1], #1
    adds    r6, r6, #1
    subs    r4, r4, #1
    bne     .Lmp_add_bytes
    b       .Lmp_diff_loop

.Lmp_diff_end:
    ldr     r5, [sp, #20]
    cmp     r11, r5
    bne     .Lmp_err
    adds    r7, r7, r5              /* pos += n */
    b       .Lmp_loop

/* ---- LITERAL op: [2][n u16 LE][n bytes] ---- */
.Lmp_literal:
    adds    r0, r6, #3
    cmp     r0, r9
    bhi     .Lmp_err
    adds    r0, r6, #1
    ldrb    r1, [r8, r0]
    adds    r0, r0, #1
    ldrb    r2, [r8, r0]
    orr     r5, r1, r2, lsl #8      /* n */
    adds    r6, r6, #3

    cmp     r5, #0
    beq     .Lmp_err
    ldr     r0, [sp, #16]           /* page_len */
    subs    r0, r0, r7
    cmp     r5, r0
    bhi     .Lmp_err
    subs    r0, r9, r6
    cmp     r5, r0
    bhi     .Lmp_err

.Lmp_lit_copy:
    ldrb    r0, [r8, r6]
    strb    r0, [r10, r7]
    adds    r6, r6, #1
    adds    r7, r7, #1
    subs    r5, r5, #1
    bne     .Lmp_lit_copy
    b       .Lmp_loop

.Lmp_done:
    /* Entire record must be consumed */
    cmp     r6, r9
    bne     .Lmp_err
    movs    r0, #1
    b       .Lmp_ret
.Lmp_err:
    movs    r0, #0
.Lmp_ret:
    add     sp, sp, #28
    pop     {r4-r11, pc}
    .size mc_inplace_make_page, . - mc_inplace_make_page

/* ============================================================================
 * i32 mc_inplace_build_plan(const u8 *old, u32 old_len,
 *                           const u8 *new_img, u32 new_len,
 *                           u32 shift, u8 *plan_buf, u32 plan_cap)
 *   r0=old, r1=old_len, r2=new_img, r3=new_len,
 *   [sp,#0]=shift, [sp,#4]=plan_buf, [sp,#8]=plan_cap
 *   Returns total plan byte length (>= 4096) or -1 on error/overflow.
 * ============================================================================ */
    .section .text.mc_inplace_build_plan, "ax", %progbits
    .global mc_inplace_build_plan
    .thumb_func
    .type mc_inplace_build_plan, %function
mc_inplace_build_plan:
    push    {r4-r11, lr}
    /* Saved 9 regs = 36B: shift=[sp,#36], plan_buf=[sp,#40], plan_cap=[sp,#44] */
    ldr     r8,  [sp, #36]          /* shift */
    ldr     r9,  [sp, #40]          /* plan_buf */
    ldr     r10, [sp, #44]          /* plan_cap */
    sub     sp, sp, #44             /* 36 + 44 = 80 (8B aligned) */
    /* Locals:
     * [sp + 0]  old
     * [sp + 4]  old_len
     * [sp + 8]  new_img
     * [sp + 12] new_len
     * [sp + 16] shift
     * [sp + 20] pages
     * [sp + 24] cur_page (p)
     * [sp + 28] page_start
     * [sp + 32] page_len
     * [sp + 36] copy_len
     * [sp + 40] write_pos
     */
    str     r0, [sp, #0]
    str     r1, [sp, #4]
    str     r2, [sp, #8]
    str     r3, [sp, #12]
    str     r8, [sp, #16]

    /* Validate args */
    cmp     r2, #0
    beq     .Lbp_err
    cmp     r3, #0
    beq     .Lbp_err
    cmp     r9, #0
    beq     .Lbp_err
    movw    r0, #4095
    tst     r8, r0
    bne     .Lbp_err
    cmp     r8, #INPLACE_PAGE
    blo     .Lbp_err
    cmp     r10, #INPLACE_PAGE
    blo     .Lbp_err

    /* pages = ((new_len - 1) >> 12) + 1 */
    subs    r0, r3, #1
    lsrs    r0, r0, #12
    adds    r0, r0, #1
    movw    r1, #INPLACE_MAX_PAGES
    cmp     r0, r1
    bhi     .Lbp_err
    str     r0, [sp, #20]           /* pages */

    /* Zero 4096-byte header page */
    movs    r0, #0
    movs    r1, #0
.Lbp_zero_hdr:
    str     r0, [r9, r1]
    adds    r1, r1, #4
    cmp     r1, #INPLACE_PAGE
    blo     .Lbp_zero_hdr

    mov     r11, #INPLACE_PAGE      /* write_pos = 4096 */
    movs    r0, #0
    str     r0, [sp, #24]           /* p = 0 */

.Lbp_page_loop:
    ldr     r4, [sp, #24]           /* p */
    ldr     r5, [sp, #20]           /* pages */
    cmp     r4, r5
    bhs     .Lbp_finish

    /* Record starts[p] = write_pos at plan_buf[60 + 4*p] */
    lsls    r0, r4, #2
    adds    r0, r0, #INPLACE_FIXED_HDR
    adds    r0, r9, r0
    mov     r1, r11
    bl      ip_write_u32

    /* page_start = p * 4096; page_len = min(4096, new_len - page_start) */
    lsls    r5, r4, #12
    str     r5, [sp, #28]           /* page_start */
    ldr     r6, [sp, #12]           /* new_len */
    subs    r6, r6, r5
    cmp     r6, #INPLACE_PAGE
    it      hi
    movhi   r6, #INPLACE_PAGE
    str     r6, [sp, #32]           /* page_len */

    /* Page 0 MUST be pure LITERAL (lowest(0) == 0xFFFFFFFF).
     * For p >= 1, since shift >= 4096, lowest(p) = (p+1)*4096 - shift <= p*4096 = page_start,
     * so old[page_start .. min(old_len, page_start + page_len)] is ALWAYS safe to COPY! */
    cmp     r4, #0
    beq     .Lbp_pure_lit
    ldr     r0, [sp, #0]            /* old */
    cmp     r0, #0
    beq     .Lbp_pure_lit
    ldr     r1, [sp, #4]            /* old_len */
    cmp     r5, r1
    bhs     .Lbp_pure_lit

    /* copy_len = min(page_len, old_len - page_start) */
    subs    r7, r1, r5
    cmp     r7, r6
    it      hi
    movhi   r7, r6
    str     r7, [sp, #36]           /* copy_len */

    /* Emit COPY header: [1][from=page_start u32 LE][copy_len u16 LE] (7 bytes) */
    subs    r0, r10, r11
    cmp     r0, #7
    blo     .Lbp_err
    movs    r0, #INPLACE_OP_COPY
    strb    r0, [r9, r11]
    adds    r0, r9, r11
    adds    r0, r0, #1
    mov     r1, r5                  /* from = page_start */
    bl      ip_write_u32
    adds    r0, r11, #5
    strb    r7, [r9, r0]
    lsrs    r1, r7, #8
    adds    r0, r0, #1
    strb    r1, [r9, r0]
    adds    r11, r11, #7

    /* Emit varint sparse diff runs for old[page_start..] vs new[page_start..] */
    ldr     r4, [sp, #0]
    adds    r4, r4, r5              /* old_p */
    ldr     r5, [sp, #8]
    ldr     r0, [sp, #28]
    adds    r5, r5, r0              /* new_p */
    movs    r6, #0                  /* i = 0 */
    /* r7 = copy_len */

.Lbp_sparse_loop:
    cmp     r6, r7
    bhs     .Lbp_copy_tail

    /* Count zero-diff run */
    movs    r8, #0                  /* zeros */
.Lbp_zloop:
    adds    r0, r6, r8
    cmp     r0, r7
    bhs     .Lbp_zdone
    ldrb    r1, [r4, r0]
    ldrb    r2, [r5, r0]
    cmp     r1, r2
    bne     .Lbp_zdone
    adds    r8, r8, #1
    b       .Lbp_zloop
.Lbp_zdone:
    adds    r0, r6, r8              /* start = i + zeros */
    mov     r1, r0                  /* end = start */
.Lbp_nzloop:
    cmp     r1, r7
    bhs     .Lbp_nzdone
    ldrb    r2, [r4, r1]
    ldrb    r3, [r5, r1]
    cmp     r2, r3
    bne     .Lbp_nz_adv
    /* Lone zero stays in run if next byte differs */
    adds    r12, r1, #1
    cmp     r12, r7
    bhs     .Lbp_nzdone
    ldrb    r2, [r4, r12]
    ldrb    r3, [r5, r12]
    cmp     r2, r3
    beq     .Lbp_nzdone
.Lbp_nz_adv:
    adds    r1, r1, #1
    b       .Lbp_nzloop
.Lbp_nzdone:
    /* Save start (r0), end (r1) across varint writes */
    str     r0, [sp, #40]           /* start */
    mov     r6, r1                  /* new i = end */

    /* Write varint(zeros) */
    mov     r0, r9
    mov     r1, r10
    mov     r2, r11
    mov     r3, r8
    bl      ip_write_varint
    cmp     r0, #0
    blt     .Lbp_err
    mov     r11, r0

    /* Write varint(end - start) */
    ldr     r8, [sp, #40]           /* start */
    subs    r3, r6, r8              /* run_len = end - start */
    mov     r0, r9
    mov     r1, r10
    mov     r2, r11
    bl      ip_write_varint
    cmp     r0, #0
    blt     .Lbp_err
    mov     r11, r0

    /* Check space for run_len bytes and write (new[j] - old[j]) & 0xFF */
    subs    r3, r6, r8              /* run_len */
    subs    r0, r10, r11
    cmp     r3, r0
    bhi     .Lbp_err
.Lbp_diff_emit:
    cmp     r8, r6
    bhs     .Lbp_sparse_loop
    ldrb    r0, [r5, r8]            /* new[j] */
    ldrb    r1, [r4, r8]            /* old[j] */
    subs    r0, r0, r1
    strb    r0, [r9, r11]
    adds    r11, r11, #1
    adds    r8, r8, #1
    b       .Lbp_diff_emit

.Lbp_copy_tail:
    /* If copy_len < page_len, emit remaining bytes as LITERAL */
    ldr     r6, [sp, #32]           /* page_len */
    ldr     r7, [sp, #36]           /* copy_len */
    subs    r6, r6, r7              /* rem_len */
    cbz     r6, .Lbp_next_page
    ldr     r5, [sp, #28]
    adds    r5, r5, r7              /* src_off = page_start + copy_len */
    b       .Lbp_emit_lit

.Lbp_pure_lit:
    ldr     r5, [sp, #28]           /* src_off = page_start */
    ldr     r6, [sp, #32]           /* rem_len = page_len */

.Lbp_emit_lit:
    /* Emit [LITERAL (2)][rem_len u16 LE][new_img[src_off .. src_off + rem_len]] */
    subs    r0, r10, r11
    adds    r1, r6, #3
    cmp     r1, r0
    bhi     .Lbp_err
    movs    r0, #INPLACE_OP_LITERAL
    strb    r0, [r9, r11]
    adds    r0, r11, #1
    strb    r6, [r9, r0]
    lsrs    r1, r6, #8
    adds    r0, r0, #1
    strb    r1, [r9, r0]
    adds    r11, r11, #3

    ldr     r4, [sp, #8]            /* new_img */
    adds    r4, r4, r5
.Lbp_lit_loop:
    ldrb    r0, [r4], #1
    strb    r0, [r9, r11]
    adds    r11, r11, #1
    subs    r6, r6, #1
    bne     .Lbp_lit_loop

.Lbp_next_page:
    ldr     r0, [sp, #24]
    adds    r0, r0, #1
    str     r0, [sp, #24]
    b       .Lbp_page_loop

.Lbp_finish:
    /* Populate MCIP v1 header in plan_buf[0..59] */
    movs    r0, #'M'
    strb    r0, [r9, #0]
    movs    r0, #'C'
    strb    r0, [r9, #1]
    movs    r0, #'I'
    strb    r0, [r9, #2]
    movs    r0, #'P'
    strb    r0, [r9, #3]
    movs    r0, #INPLACE_VERSION
    strb    r0, [r9, #4]

    adds    r0, r9, #8
    ldr     r1, [sp, #4]            /* old_len */
    bl      ip_write_u32
    adds    r0, r9, #12
    ldr     r1, [sp, #12]           /* new_len */
    bl      ip_write_u32
    adds    r0, r9, #16
    ldr     r1, [sp, #16]           /* shift */
    bl      ip_write_u32
    adds    r0, r9, #20
    ldr     r1, [sp, #20]           /* pages */
    bl      ip_write_u32
    adds    r0, r9, #24
    mov     r1, r11                 /* total plan len */
    bl      ip_write_u32

    /* SHA-256(new_img, new_len) -> plan_buf + 28 */
    ldr     r0, [sp, #8]
    ldr     r1, [sp, #12]
    adds    r2, r9, #28
    bl      mc_sha256

    mov     r0, r11                 /* return total plan_len */
    b       .Lbp_ret
.Lbp_err:
    mvn     r0, #0
.Lbp_ret:
    add     sp, sp, #44
    pop     {r4-r11, pc}
    .size mc_inplace_build_plan, . - mc_inplace_build_plan

/* ============================================================================
 * i32 mc_inplace_reverse_plan(const u8 *old, u32 old_len,
 *                             const u8 *new_img, u32 new_len,
 *                             u32 shift, u8 *rev_buf, u32 rev_cap)
 *   Builds the reverse rollback plan (new_img -> old).
 * ============================================================================ */
    .section .text.mc_inplace_reverse_plan, "ax", %progbits
    .global mc_inplace_reverse_plan
    .thumb_func
    .type mc_inplace_reverse_plan, %function
mc_inplace_reverse_plan:
    /* Swap (r0,r1) <-> (r2,r3) and tail-call mc_inplace_build_plan! */
    mov     r12, r0
    mov     r0, r2
    mov     r2, r12
    mov     r12, r1
    mov     r1, r3
    mov     r3, r12
    b       mc_inplace_build_plan
    .size mc_inplace_reverse_plan, . - mc_inplace_reverse_plan

/* ============================================================================
 * Internal callback for mc_inplace_install_one_step:
 *   u32 sim_old_read_cb(void *moved_base, u32 old_off, u8 *dst, u32 len) -> 1
 * ============================================================================ */
    .section .text.mc_inplace_install_step, "ax", %progbits
    .thumb_func
    .type sim_old_read_cb, %function
sim_old_read_cb:
    adds    r0, r0, r1
    cbz     r3, 2f
1:
    ldrb    r12, [r0], #1
    strb    r12, [r2], #1
    subs    r3, r3, #1
    bne     1b
2:
    movs    r0, #1
    bx      lr
    .size sim_old_read_cb, . - sim_old_read_cb

/* ============================================================================
 * u32 mc_inplace_install_one_step(u8 *flash_sim, u32 flash_size,
 *                                 u32 app_off, u32 plan_off, u32 req_off)
 *   Executes the next unlogged step of an MCRS-IP1 install request.
 *   Returns: 0 = error, 1 = complete (all steps logged), 2 = stepped (more remain).
 *
 *   Stack frame (4204 bytes + 36 saved = 4240, 8B aligned):
 *     [sp + 0..11]      outgoing stack args (3 words)
 *     [sp + 16..67]     InplaceHeader h (52B)
 *     [sp + 68]         plan_ptr
 *     [sp + 72]         old_pages
 *     [sp + 76]         steps
 *     [sp + 80]         done (step s being executed)
 *     [sp + 84]         req_ptr
 *     [sp + 88..4183]   page_buf[4096]
 * ============================================================================ */
    .equ IS_OFF_HDR,        16
    .equ IS_OFF_PLAN_PTR,   68
    .equ IS_OFF_OLD_PAGES,  72
    .equ IS_OFF_STEPS,      76
    .equ IS_OFF_DONE,       80
    .equ IS_OFF_REQ_PTR,    84
    .equ IS_OFF_PAGEBUF,    88
    .equ IS_FRAME_SIZE,     4204

    .global mc_inplace_install_one_step
    .thumb_func
    .type mc_inplace_install_one_step, %function
mc_inplace_install_one_step:
    push    {r4-r11, lr}
    ldr     r8, [sp, #36]           /* req_off */
    sub     sp, sp, #4096
    sub     sp, sp, #(IS_FRAME_SIZE - 4096) /* 4204 + 36 = 4240 (8B aligned) */

    mov     r4, r0                  /* flash_sim */
    mov     r5, r1                  /* flash_size */
    mov     r6, r2                  /* app_off */
    mov     r7, r3                  /* plan_off */

    cmp     r4, #0
    beq     .Lis_err
    /* Check req_off + 4096 <= flash_size */
    adds    r0, r8, #INPLACE_PAGE
    cmp     r0, r5
    bhi     .Lis_err
    cmp     r7, r5
    bhs     .Lis_err

    /* 1. Verify MCRS-IP1 request page + bitwise complements */
    adds    r9, r4, r8              /* req_ptr */
    str     r9, [sp, #IS_OFF_REQ_PTR]

    /* Word 0 == "MCRS" (0x5352434D), Word 1 == "-IP1" (0x3150492D) */
    mov     r0, r9
    bl      ip_read_u32
    movw    r1, #0x434D
    movt    r1, #0x5352
    cmp     r0, r1
    bne     .Lis_err

    adds    r0, r9, #4
    bl      ip_read_u32
    movw    r1, #0x492D
    movt    r1, #0x3150
    cmp     r0, r1
    bne     .Lis_err

    /* Word 2 = plan_at, Word 3 == ~plan_at */
    adds    r0, r9, #8
    bl      ip_read_u32
    mov     r10, r0                 /* plan_at */
    adds    r0, r9, #12
    bl      ip_read_u32
    mvn     r1, r10
    cmp     r0, r1
    bne     .Lis_err

    /* Word 4 = plan_len, Word 5 == ~plan_len */
    adds    r0, r9, #16
    bl      ip_read_u32
    mov     r11, r0                 /* plan_len */
    adds    r0, r9, #20
    bl      ip_read_u32
    mvn     r1, r11
    cmp     r0, r1
    bne     .Lis_err

    /* Word 6 = old_len, Word 7 == ~old_len */
    adds    r0, r9, #24
    bl      ip_read_u32
    str     r0, [sp, #IS_OFF_OLD_PAGES] /* temp store old_len */
    mov     r1, r0
    adds    r0, r9, #28
    push    {r1}
    bl      ip_read_u32
    pop     {r1}
    mvn     r1, r1
    cmp     r0, r1
    bne     .Lis_err

    /* 2. Locate and parse MCIP header at flash_sim + plan_off + plan_at */
    adds    r0, r7, r10             /* plan_abs_off */
    cmp     r0, r5
    bhs     .Lis_err
    subs    r1, r5, r0
    cmp     r11, r1                 /* plan_len <= flash_size - plan_abs_off */
    bhi     .Lis_err
    adds    r10, r4, r0             /* plan_ptr */
    str     r10, [sp, #IS_OFF_PLAN_PTR]

    mov     r0, r10
    mov     r1, r11
    add     r2, sp, #IS_OFF_HDR
    bl      mc_inplace_parse_header
    cmp     r0, #0
    beq     .Lis_err

    /* Verify header matches request and fits in flash_sim */
    ldr     r0, [sp, #(IS_OFF_HDR + IH_OFF_LEN)]
    cmp     r0, r11
    bne     .Lis_err
    ldr     r0, [sp, #(IS_OFF_HDR + IH_OFF_OLD_LEN)]
    ldr     r1, [sp, #IS_OFF_OLD_PAGES] /* old_len */
    cmp     r0, r1
    bne     .Lis_err
    ldr     r2, [sp, #(IS_OFF_HDR + IH_OFF_SHIFT)]
    adds    r1, r6, r0
    adds    r1, r1, r2              /* app_off + old_len + shift */
    cmp     r1, r5
    bhi     .Lis_err
    ldr     r1, [sp, #(IS_OFF_HDR + IH_OFF_NEW_LEN)]
    adds    r1, r6, r1              /* app_off + new_len */
    cmp     r1, r5
    bhi     .Lis_err

    /* old_pages = ceil(old_len / 4096); steps = old_pages + h.pages */
    cbz     r0, .Lis_old0
    subs    r0, r0, #1
    lsrs    r0, r0, #12
    adds    r0, r0, #1
.Lis_old0:
    str     r0, [sp, #IS_OFF_OLD_PAGES]
    ldr     r1, [sp, #(IS_OFF_HDR + IH_OFF_PAGES)]
    adds    r1, r0, r1              /* steps */
    movw    r2, #INPLACE_MAX_STEPS
    cmp     r1, r2
    bhi     .Lis_err
    str     r1, [sp, #IS_OFF_STEPS]

    /* 3. Scan step log at req_ptr + 32 to find first unlogged step `done` */
    movs    r11, #0                 /* done */
.Lis_scan_log:
    ldr     r1, [sp, #IS_OFF_STEPS]
    cmp     r11, r1
    bhs     .Lis_all_done           /* already completely installed! */
    adds    r0, r9, #INPLACE_REQ_LOG_OFF
    adds    r0, r0, r11, lsl #2
    bl      ip_read_u32
    cbnz    r0, .Lis_exec_step      /* non-zero => not logged yet */
    adds    r11, r11, #1
    b       .Lis_scan_log

.Lis_exec_step:
    str     r11, [sp, #IS_OFF_DONE]
    ldr     r0, [sp, #IS_OFF_OLD_PAGES]
    cmp     r11, r0
    bhs     .Lis_write_new_page

    /* --- Phase A: Shift old page k = old_pages - 1 - s up by shift --- */
    subs    r0, r0, #1
    subs    r0, r0, r11             /* k */
    lsls    r0, r0, #12             /* k * 4096 */
    adds    r1, r4, r6
    adds    r1, r1, r0              /* src = flash_sim + app_off + k*4096 */
    ldr     r2, [sp, #(IS_OFF_HDR + IH_OFF_SHIFT)]
    adds    r2, r1, r2              /* dst = src + shift */
    mov     r3, #INPLACE_PAGE
.Lis_shift_copy:
    ldr     r0, [r1], #4
    str     r0, [r2], #4
    subs    r3, r3, #4
    bne     .Lis_shift_copy
    b       .Lis_log_step

.Lis_write_new_page:
    /* --- Phase B: Reconstruct & write new page (1..N-1 first, 0 last!) --- */
    subs    r1, r11, r0             /* i = s - old_pages */
    ldr     r2, [sp, #(IS_OFF_HDR + IH_OFF_PAGES)]
    adds    r0, r1, #1
    cmp     r0, r2
    ite     lo
    movlo   r5, r0                  /* p = i + 1 */
    movhs   r5, #0                  /* p = 0 (last step!) */

    /* Read rec_from = starts[p], rec_to = (p+1 < pages ? starts[p+1] : h.len) */
    ldr     r10, [sp, #IS_OFF_PLAN_PTR]
    adds    r0, r10, #INPLACE_FIXED_HDR
    adds    r0, r0, r5, lsl #2
    bl      ip_read_u32
    mov     r7, r0                  /* rec_from */

    adds    r1, r5, #1
    ldr     r2, [sp, #(IS_OFF_HDR + IH_OFF_PAGES)]
    cmp     r1, r2
    bhs     .Lis_rec_last
    adds    r0, r10, #INPLACE_FIXED_HDR
    adds    r0, r0, r1, lsl #2
    bl      ip_read_u32
    mov     r8, r0                  /* rec_to */
    b       .Lis_rec_chk
.Lis_rec_last:
    ldr     r8, [sp, #(IS_OFF_HDR + IH_OFF_LEN)]
.Lis_rec_chk:
    cmp     r7, #INPLACE_PAGE
    blo     .Lis_err
    cmp     r7, r8
    bhi     .Lis_err
    ldr     r0, [sp, #(IS_OFF_HDR + IH_OFF_LEN)]
    cmp     r8, r0
    bhi     .Lis_err

    /* Pre-fill page_buf[4096] with 0xFF (erased NOR flash) */
    add     r0, sp, #IS_OFF_PAGEBUF
    mvn     r1, #0
    mov     r2, #INPLACE_PAGE
.Lis_fill_ff:
    str     r1, [r0], #4
    subs    r2, r2, #4
    bne     .Lis_fill_ff

    /* Call mc_inplace_make_page(&h, p, plan + rec_from, rec_to - rec_from,
     *                           sim_old_read_cb, flash_sim + app_off + shift, page_buf) */
    ldr     r0, =sim_old_read_cb
    str     r0, [sp, #0]
    ldr     r0, [sp, #(IS_OFF_HDR + IH_OFF_SHIFT)]
    adds    r0, r0, r6
    adds    r0, r0, r4              /* moved_base = flash_sim + app_off + shift */
    str     r0, [sp, #4]
    add     r0, sp, #IS_OFF_PAGEBUF
    str     r0, [sp, #8]

    add     r0, sp, #IS_OFF_HDR
    mov     r1, r5                  /* p */
    adds    r2, r10, r7             /* rec */
    subs    r3, r8, r7              /* rec_len */
    bl      mc_inplace_make_page
    cbz     r0, .Lis_err

    /* Write page_buf to flash_sim + app_off + p * 4096 (last word first, matching NOR flash!) */
    lsls    r0, r5, #12
    adds    r0, r0, r6
    adds    r0, r0, r4              /* dst */
    add     r1, sp, #IS_OFF_PAGEBUF /* src */
    mov     r2, #INPLACE_PAGE
.Lis_put_rev:
    subs    r2, r2, #4
    ldr     r3, [r1, r2]
    str     r3, [r0, r2]
    bne     .Lis_put_rev

.Lis_log_step:
    /* Write 0 to log word for step s (power-loss commit marker) */
    ldr     r9, [sp, #IS_OFF_REQ_PTR]
    ldr     r11, [sp, #IS_OFF_DONE]
    adds    r0, r9, #INPLACE_REQ_LOG_OFF
    adds    r0, r0, r11, lsl #2
    movs    r1, #0
    bl      ip_write_u32

    /* Check if that was the final step */
    adds    r11, r11, #1
    ldr     r1, [sp, #IS_OFF_STEPS]
    cmp     r11, r1
    bhs     .Lis_all_done
    movs    r0, #2                  /* stepped, more remain */
    b       .Lis_ret

.Lis_all_done:
    movs    r0, #1                  /* complete! */
    b       .Lis_ret
.Lis_err:
    movs    r0, #0
.Lis_ret:
    add     sp, sp, #4096
    add     sp, sp, #(IS_FRAME_SIZE - 4096)
    pop     {r4-r11, pc}
    .size mc_inplace_install_one_step, . - mc_inplace_install_one_step

/* ============================================================================
 * u32 mc_inplace_install_step(u8 *flash_sim, u32 flash_size,
 *                             u32 app_off, u32 plan_off, u32 req_off)
 *   Runs/resumes the MCRS-IP1 install from the first unlogged step to completion.
 *   Returns 1 on success, 0 on error.
 * ============================================================================ */
    .global mc_inplace_install_step
    .thumb_func
    .type mc_inplace_install_step, %function
mc_inplace_install_step:
    push    {r4-r8, lr}
    ldr     r8, [sp, #24]           /* req_off (6 regs = 24B) */
    sub     sp, sp, #8              /* 24 + 8 = 32 (8B aligned) */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
.Lis_run_loop:
    str     r8, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r7
    bl      mc_inplace_install_one_step
    cmp     r0, #2
    beq     .Lis_run_loop
    add     sp, sp, #8
    pop     {r4-r8, pc}
    .size mc_inplace_install_step, . - mc_inplace_install_step
