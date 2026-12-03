/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — In-Place Delta Plan & Resumable Installer
 * Port of C:\projects\meshcore_rust\crates\inplace\src\{lib.rs, plan.rs}
 *
 * Windowed ABI (entry/call8/retw.n), dc232b + ESP32-S3 compatible.
 * ZERO muluh / mulsh / quou / remu instructions!
 *
 * Struct InplaceHeader (56 bytes, 4-byte aligned):
 *   +0   u32    old_len
 *   +4   u32    new_len
 *   +8   u32    shift
 *   +12  u32    pages
 *   +16  u32    len          (total plan length including header page)
 *   +20  u8[32] new_sha256
 *   +52  u32    _reserved
 *
 * Exported functions:
 *   u32 mc_inplace_parse_header(const u8 *page, u32 len, InplaceHeader *out)
 *   u32 mc_inplace_lowest(const InplaceHeader *h, u32 p)
 *   u32 mc_inplace_make_page(const InplaceHeader *h, u32 p, const u8 *rec,
 *                            u32 rec_len, old_read_cb cb, void *ctx, u8 *out4096)
 *   i32 mc_inplace_build_plan(const u8 *old, u32 old_len, const u8 *new_img,
 *                             u32 new_len, u32 shift, u8 *plan_buf, u32 plan_cap)
 *   i32 mc_inplace_reverse_plan(const u8 *old, u32 old_len, const u8 *new_img,
 *                               u32 new_len, u32 shift, u8 *rev_buf, u32 rev_cap)
 *   u32 mc_inplace_install_step(u8 *flash_sim, u32 flash_size, u32 app_off,
 *                               u32 plan_off, u32 req_off)
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

.equ IPH_OFF_OLD_LEN,           0
.equ IPH_OFF_NEW_LEN,           4
.equ IPH_OFF_SHIFT,             8
.equ IPH_OFF_PAGES,             12
.equ IPH_OFF_LEN,               16
.equ IPH_OFF_SHA256,            20
.equ IPH_STRUCT_SIZE,           56
.equ INPLACE_MAX_PAGES,         1009    /* (4096 - 60) / 4 */

    .section .rodata
    .align 4

.Lip_req_magic:
    .ascii "MCRS-IP1"

    .text

.macro IP_LEA_SP reg, off
    .if (\off) == 0
        mov     \reg, sp
    .elseif (\off) >= -128 && (\off) <= 127
        addi    \reg, sp, (\off)
    .else
        movi    \reg, (\off)
        add     \reg, sp, \reg
    .endif
.endm

/* Internal: read unaligned LE u32 at a2 -> a2 */
    .align 4
    .type .Lip_u32_le, @function
.Lip_u32_le:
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
    .size .Lip_u32_le, .-.Lip_u32_le

/* Internal: write unaligned LE u32 val=a3 to ptr=a2 */
    .align 4
    .type .Lip_put_u32_le, @function
.Lip_put_u32_le:
    entry   sp, 16
    s8i     a3, a2, 0
    srli    a4, a3, 8
    s8i     a4, a2, 1
    extui   a4, a3, 16, 8
    s8i     a4, a2, 2
    extui   a4, a3, 24, 8
    s8i     a4, a2, 3
    retw.n
    .size .Lip_put_u32_le, .-.Lip_put_u32_le

/* Internal: decode LEB128 varint (max 3 bytes) from rec=a2, rec_len=a3, *at_ptr=a4 -> i32 val_or_neg1 */
    .align 4
    .type .Lip_get_varint, @function
.Lip_get_varint:
    entry   sp, 16
    l32i    a5, a4, 0               /* at */
    movi    a6, 0                   /* v */
    movi    a7, 0                   /* shift = 0, 7, 14 */
    movi    a11, 21
.Lgv_loop:
    bgeu    a5, a3, .Lgv_err
    add     a8, a2, a5
    l8ui    a9, a8, 0               /* b */
    addi    a5, a5, 1
    extui   a10, a9, 0, 7
    ssl     a7
    sll     a10, a10
    or      a6, a6, a10
    extui   a10, a9, 7, 1
    beqz    a10, .Lgv_ok
    addi    a7, a7, 7
    bltu    a7, a11, .Lgv_loop
.Lgv_err:
    movi    a2, -1
    retw.n
.Lgv_ok:
    s32i    a5, a4, 0
    mov     a2, a6
    retw.n
    .size .Lip_get_varint, .-.Lip_get_varint

/* Internal: encode LEB128 varint val=a2 into buf=a3, cap=a4, *pos_ptr=a5 -> 1 ok, 0 overflow */
    .align 4
    .type .Lip_put_varint, @function
.Lip_put_varint:
    entry   sp, 16
    l32i    a6, a5, 0               /* pos */
.Lpv_loop:
    bgeu    a6, a4, .Lpv_err
    bgeui   a2, 128, .Lpv_more
    add     a7, a3, a6
    s8i     a2, a7, 0
    addi    a6, a6, 1
    s32i    a6, a5, 0
    movi    a2, 1
    retw.n
.Lpv_more:
    extui   a8, a2, 0, 7
    movi    a9, 0x80
    or      a8, a8, a9
    add     a7, a3, a6
    s8i     a8, a7, 0
    addi    a6, a6, 1
    srli    a2, a2, 7
    j       .Lpv_loop
.Lpv_err:
    movi    a2, 0
    retw.n
    .size .Lip_put_varint, .-.Lip_put_varint


/* ============================================================================
 * u32 mc_inplace_parse_header(const u8 *page, u32 len, InplaceHeader *out)
 *   a2 = page, a3 = len, a4 = out (56B)
 *   Validates "MCIP" v1, shift multiple of 4096 (>=4096), pages == ceil(new_len/4096),
 *   1 <= pages <= 1009, len >= 60 + 4*pages. Returns 1 ok, 0 err.
 * ============================================================================ */
    .align 4
    .global mc_inplace_parse_header
    .type mc_inplace_parse_header, @function
mc_inplace_parse_header:
    entry   sp, 32

    movi    a8, INPLACE_FIXED_HDR
    bltu    a3, a8, .Lph_err

    /* Check "MCIP" */
    l8ui    a8, a2, 0
    movi    a9, 0x4D                /* 'M' */
    bne     a8, a9, .Lph_err
    l8ui    a8, a2, 1
    movi    a9, 0x43                /* 'C' */
    bne     a8, a9, .Lph_err
    l8ui    a8, a2, 2
    movi    a9, 0x49                /* 'I' */
    bne     a8, a9, .Lph_err
    l8ui    a8, a2, 3
    movi    a9, 0x50                /* 'P' */
    bne     a8, a9, .Lph_err

    /* Check version == 1 */
    l8ui    a8, a2, 4
    bnei    a8, INPLACE_VERSION, .Lph_err

    /* Read old_len(+8), new_len(+12), shift(+16), pages(+20), plan_len(+24) */
    addi    a10, a2, 8
    call8   .Lip_u32_le
    s32i    a10, a4, IPH_OFF_OLD_LEN

    addi    a10, a2, 12
    call8   .Lip_u32_le
    mov     a5, a10                 /* a5 = new_len */
    s32i    a5, a4, IPH_OFF_NEW_LEN

    addi    a10, a2, 16
    call8   .Lip_u32_le
    mov     a6, a10                 /* a6 = shift */
    s32i    a6, a4, IPH_OFF_SHIFT

    addi    a10, a2, 20
    call8   .Lip_u32_le
    mov     a7, a10                 /* a7 = pages */
    s32i    a7, a4, IPH_OFF_PAGES

    addi    a10, a2, 24
    call8   .Lip_u32_le
    s32i    a10, a4, IPH_OFF_LEN
    mov     a8, a10                 /* a8 = plan_len */

    /* shift >= 4096 && (shift & 4095) == 0 */
    movi    a9, INPLACE_PAGE
    bltu    a6, a9, .Lph_err
    extui   a10, a6, 0, 12
    bnez    a10, .Lph_err

    /* plan_len >= 4096 */
    bltu    a8, a9, .Lph_err

    /* new_len > 0 && pages == ceil(new_len / 4096) && 1 <= pages <= MAX_PAGES */
    beqz    a5, .Lph_err
    addi    a10, a5, -1
    srli    a10, a10, 12
    addi    a10, a10, 1
    bne     a7, a10, .Lph_err
    beqz    a7, .Lph_err
    movi    a9, INPLACE_MAX_PAGES
    bltu    a9, a7, .Lph_err

    /* len >= 60 + 4 * pages */
    slli    a9, a7, 2
    addi    a9, a9, INPLACE_FIXED_HDR
    bltu    a3, a9, .Lph_err

    /* Copy new_sha256 from page+28 to out+20 (32 bytes) */
    addi    a8, a2, 28
    addi    a9, a4, IPH_OFF_SHA256
    movi    a10, 32
.Lph_sha:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lph_sha

    movi    a8, 0
    s32i    a8, a4, 52

    movi    a2, 1
    retw.n

.Lph_err:
    movi    a2, 0
    retw.n
    .size mc_inplace_parse_header, .-mc_inplace_parse_header


/* ============================================================================
 * u32 mc_inplace_lowest(const InplaceHeader *h, u32 p)
 *   a2 = h, a3 = p
 *   if p == 0 -> 0xFFFFFFFF else saturating_sub((p + 1) * 4096, h->shift)
 * ============================================================================ */
    .align 4
    .global mc_inplace_lowest
    .type mc_inplace_lowest, @function
mc_inplace_lowest:
    entry   sp, 16

    bnez    a3, .Llow_nz
    movi    a2, -1                  /* 0xFFFFFFFF */
    retw.n

.Llow_nz:
    addi    a4, a3, 1
    slli    a4, a4, 12              /* (p + 1) * 4096 */
    l32i    a5, a2, IPH_OFF_SHIFT
    bgeu    a5, a4, .Llow_zero      /* shift >= (p+1)*4096 -> 0 */
    sub     a2, a4, a5
    retw.n

.Llow_zero:
    movi    a2, 0
    retw.n
    .size mc_inplace_lowest, .-mc_inplace_lowest


/* ============================================================================
 * u32 mc_inplace_make_page(const InplaceHeader *h, u32 p, const u8 *rec,
 *                          u32 rec_len, old_read_cb cb, void *ctx, u8 *out4096)
 *   a2 = h, a3 = p, a4 = rec, a5 = rec_len, a6 = cb, a7 = ctx,
 *   [sp + 96] = out4096 (7th arg via Xtensa Windowed ABI)
 *   cb signature: u32 cb(void *ctx, u32 offset, u8 *dst, u32 len) -> 1=ok, 0=err
 *   Returns 1 on success, 0 on malformed/unsafe record.
 * ============================================================================ */
    .align 4
    .global mc_inplace_make_page
    .type mc_inplace_make_page, @function
mc_inplace_make_page:
    entry   sp, 96
    /* Stack locals:
     * sp+0 : h
     * sp+4 : rec
     * sp+8 : rec_len
     * sp+12: cb
     * sp+16: ctx
     * sp+20: out4096
     * sp+24: page_len
     * sp+28: lowest
     * sp+32: at
     * sp+36: pos
     * sp+40: n (op length)
     * sp+44: k (diff cursor)
     */
    s32i    a2, sp, 0
    s32i    a4, sp, 4
    s32i    a5, sp, 8
    s32i    a6, sp, 12
    s32i    a7, sp, 16
    l32i    a8, sp, 96              /* 7th arg: out4096 */
    s32i    a8, sp, 20

    /* Check p < h->pages */
    l32i    a8, a2, IPH_OFF_PAGES
    bgeu    a3, a8, .Lmp_err

    /* page_len = min(4096, h->new_len - p * 4096) */
    l32i    a8, a2, IPH_OFF_NEW_LEN
    slli    a9, a3, 12
    sub     a8, a8, a9
    movi    a9, INPLACE_PAGE
    bltu    a8, a9, .Lmp_plen_ok
    mov     a8, a9
.Lmp_plen_ok:
    s32i    a8, sp, 24              /* page_len */

    /* lowest = mc_inplace_lowest(h, p) */
    mov     a10, a2
    mov     a11, a3
    call8   mc_inplace_lowest
    s32i    a10, sp, 28             /* lowest */

    movi    a8, 0
    s32i    a8, sp, 32              /* at = 0 */
    s32i    a8, sp, 36              /* pos = 0 */

.Lmp_loop:
    l32i    a4, sp, 36              /* pos */
    l32i    a5, sp, 24              /* page_len */
    bgeu    a4, a5, .Lmp_done

    l32i    a6, sp, 32              /* at */
    l32i    a7, sp, 8               /* rec_len */
    bgeu    a6, a7, .Lmp_err

    l32i    a8, sp, 4               /* rec */
    add     a9, a8, a6
    l8ui    a10, a9, 0              /* op */

    beqi    a10, INPLACE_OP_COPY, .Lmp_copy
    beqi    a10, INPLACE_OP_LITERAL, .Lmp_lit
    j       .Lmp_err

/* --- COPY op: [1][from u32 LE][n u16 LE][sparse diff varints...] --- */
.Lmp_copy:
    sub     a10, a7, a6             /* rec_len - at */
    bltui   a10, 7, .Lmp_err

    addi    a10, a9, 1
    call8   .Lip_u32_le
    mov     a2, a10                 /* a2 = from */

    l32i    a8, sp, 4               /* rec */
    l32i    a6, sp, 32              /* at */
    add     a9, a8, a6
    l8ui    a10, a9, 5
    l8ui    a11, a9, 6
    slli    a11, a11, 8
    or      a3, a10, a11            /* a3 = n */

    addi    a6, a6, 7
    s32i    a6, sp, 32              /* at += 7 */
    s32i    a3, sp, 40              /* save n */

    /* Validate: n != 0, pos + n <= page_len, from >= lowest, from + n <= old_len */
    beqz    a3, .Lmp_err
    sub     a8, a5, a4              /* page_len - pos */
    bltu    a8, a3, .Lmp_err
    l32i    a8, sp, 28              /* lowest */
    bltu    a2, a8, .Lmp_err        /* from < lowest! */
    l32i    a8, sp, 0               /* h */
    l32i    a8, a8, IPH_OFF_OLD_LEN
    bltu    a8, a2, .Lmp_err        /* from > old_len */
    sub     a8, a8, a2              /* old_len - from */
    bltu    a8, a3, .Lmp_err        /* n > old_len - from */

    /* Read old bytes via cb(ctx, from, out4096 + pos, n) */
    l32i    a10, sp, 16             /* ctx */
    mov     a11, a2                 /* from */
    l32i    a12, sp, 20             /* out4096 */
    add     a12, a12, a4            /* out4096 + pos */
    mov     a13, a3                 /* n */
    l32i    a8, sp, 12              /* cb */
    beqz    a8, .Lmp_err
    callx8  a8
    beqz    a10, .Lmp_err

    /* Apply sparse diff runs: while k < n */
    movi    a8, 0
    s32i    a8, sp, 44              /* k = 0 */

.Lmp_diff_loop:
    l32i    a6, sp, 44              /* k */
    l32i    a7, sp, 40              /* n */
    bgeu    a6, a7, .Lmp_diff_done

    /* zeros = varint(rec, rec_len, &at) */
    l32i    a10, sp, 4              /* rec */
    l32i    a11, sp, 8              /* rec_len */
    addi    a12, sp, 32             /* &at */
    call8   .Lip_get_varint
    bltz    a10, .Lmp_err

    sub     a8, a7, a6              /* n - k */
    bltu    a8, a10, .Lmp_err       /* zeros > n - k */
    add     a6, a6, a10             /* k += zeros */
    s32i    a6, sp, 44

    /* m = varint(rec, rec_len, &at) */
    l32i    a10, sp, 4              /* rec */
    l32i    a11, sp, 8              /* rec_len */
    addi    a12, sp, 32             /* &at */
    call8   .Lip_get_varint
    bltz    a10, .Lmp_err

    sub     a8, a7, a6              /* n - k */
    bltu    a8, a10, .Lmp_err       /* m > n - k */

    l32i    a8, sp, 32              /* at */
    l32i    a9, sp, 8               /* rec_len */
    sub     a9, a9, a8              /* rec_len - at */
    bltu    a9, a10, .Lmp_err       /* m > rec_len - at */

    /* Add m diff bytes to out4096[pos + k .. pos + k + m] */
    beqz    a10, .Lmp_diff_loop
    l32i    a9, sp, 4               /* rec */
    add     a9, a9, a8              /* diff_src = rec + at */
    add     a8, a8, a10
    s32i    a8, sp, 32              /* at += m */

    l32i    a11, sp, 20             /* out4096 */
    add     a11, a11, a4            /* out4096 + pos */
    add     a11, a11, a6            /* dst = out4096 + pos + k */
    add     a6, a6, a10
    s32i    a6, sp, 44              /* k += m */

.Lmp_add_loop:
    l8ui    a12, a11, 0
    l8ui    a13, a9, 0
    add     a12, a12, a13
    s8i     a12, a11, 0
    addi    a11, a11, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lmp_add_loop
    j       .Lmp_diff_loop

.Lmp_diff_done:
    bne     a6, a7, .Lmp_err        /* k must equal n */
    add     a4, a4, a7
    s32i    a4, sp, 36              /* pos += n */
    j       .Lmp_loop

/* --- LITERAL op: [2][n u16 LE][n bytes] --- */
.Lmp_lit:
    sub     a10, a7, a6
    bltui   a10, 3, .Lmp_err

    l8ui    a10, a9, 1
    l8ui    a11, a9, 2
    slli    a11, a11, 8
    or      a3, a10, a11            /* a3 = n */
    addi    a6, a6, 3

    beqz    a3, .Lmp_err
    sub     a10, a5, a4             /* page_len - pos */
    bltu    a10, a3, .Lmp_err
    sub     a10, a7, a6             /* rec_len - at */
    bltu    a10, a3, .Lmp_err

    /* Copy n bytes from rec + at to out4096 + pos */
    add     a9, a8, a6              /* src */
    l32i    a10, sp, 20             /* out4096 */
    add     a10, a10, a4            /* dst */
    add     a6, a6, a3
    s32i    a6, sp, 32              /* at += n */
    add     a4, a4, a3
    s32i    a4, sp, 36              /* pos += n */

.Lmp_lit_cp:
    l8ui    a11, a9, 0
    s8i     a11, a10, 0
    addi    a9, a9, 1
    addi    a10, a10, 1
    addi    a3, a3, -1
    bnez    a3, .Lmp_lit_cp
    j       .Lmp_loop

.Lmp_done:
    /* Exact record consumption check: at == rec_len */
    l32i    a6, sp, 32
    l32i    a7, sp, 8
    bne     a6, a7, .Lmp_err
    movi    a2, 1
    retw.n

.Lmp_err:
    movi    a2, 0
    retw.n
    .size mc_inplace_make_page, .-mc_inplace_make_page


/* ============================================================================
 * Internal: u32 .Lip_emit_literal(u8 *plan_buf, u32 plan_cap, u32 *pos_ptr,
 *                                 const u8 *data, u32 n) -> 1 ok, 0 overflow
 * ============================================================================ */
    .align 4
    .type .Lip_emit_literal, @function
.Lip_emit_literal:
    entry   sp, 16
    l32i    a7, a4, 0               /* pos */
    sub     a8, a3, a7              /* room */
    addi    a9, a6, 3               /* need 3 + n */
    bltu    a8, a9, .Lel_err

    add     a8, a2, a7              /* dst = plan_buf + pos */
    movi    a10, INPLACE_OP_LITERAL
    s8i     a10, a8, 0
    s8i     a6, a8, 1
    srli    a10, a6, 8
    s8i     a10, a8, 2
    addi    a8, a8, 3

    add     a7, a7, a9
    s32i    a7, a4, 0

    beqz    a6, .Lel_ok
.Lel_cp:
    l8ui    a10, a5, 0
    s8i     a10, a8, 0
    addi    a5, a5, 1
    addi    a8, a8, 1
    addi    a6, a6, -1
    bnez    a6, .Lel_cp

.Lel_ok:
    movi    a2, 1
    retw.n
.Lel_err:
    movi    a2, 0
    retw.n
    .size .Lip_emit_literal, .-.Lip_emit_literal


/* ============================================================================
 * Internal: u32 .Lip_emit_copy(u8 *plan_buf, u32 plan_cap, u32 *pos_ptr,
 *                              u32 from, const u8 *old_slice,
 *                              const u8 *new_slice, u32 n) -> 1 ok, 0 overflow
 *   a2=plan_buf, a3=plan_cap, a4=pos_ptr, a5=from, a6=old_slice, a7=new_slice,
 *   [sp + 64] = n
 * ============================================================================ */
    .align 4
    .type .Lip_emit_copy, @function
.Lip_emit_copy:
    entry   sp, 64
    /* sp+0: plan_buf, sp+4: plan_cap, sp+8: pos_ptr,
     * sp+12: old_slice, sp+16: new_slice, sp+20: n, sp+24: i, sp+28: start, sp+32: end */
    s32i    a2, sp, 0
    s32i    a3, sp, 4
    s32i    a4, sp, 8
    s32i    a6, sp, 12
    s32i    a7, sp, 16
    l32i    a8, sp, 64              /* 7th arg: n */
    s32i    a8, sp, 20

    /* Write 7-byte COPY header: [1][from u32 LE][n u16 LE] */
    l32i    a9, a4, 0               /* pos */
    sub     a10, a3, a9
    bltui   a10, 7, .Lec_err
    add     a11, a2, a9             /* dst */
    movi    a12, INPLACE_OP_COPY
    s8i     a12, a11, 0

    addi    a10, a11, 1
    mov     a11, a5                 /* from */
    call8   .Lip_put_u32_le

    l32i    a2, sp, 0
    l32i    a4, sp, 8
    l32i    a9, a4, 0               /* pos */
    l32i    a8, sp, 20              /* n */
    add     a11, a2, a9
    s8i     a8, a11, 5
    srli    a10, a8, 8
    s8i     a10, a11, 6
    addi    a9, a9, 7
    s32i    a9, a4, 0

    movi    a8, 0
    s32i    a8, sp, 24              /* i = 0 */

.Lec_run_loop:
    l32i    a4, sp, 24              /* i */
    l32i    a5, sp, 20              /* n */
    bgeu    a4, a5, .Lec_ok

    l32i    a6, sp, 12              /* old_slice */
    l32i    a7, sp, 16              /* new_slice */

    /* Count leading zeros where new[j] == old[j] */
    mov     a8, a4                  /* j = i */
.Lec_z_loop:
    bgeu    a8, a5, .Lec_z_done
    add     a9, a6, a8
    add     a10, a7, a8
    l8ui    a9, a9, 0
    l8ui    a10, a10, 0
    bne     a9, a10, .Lec_z_done
    addi    a8, a8, 1
    j       .Lec_z_loop
.Lec_z_done:
    sub     a9, a8, a4              /* zeros = start - i */
    s32i    a8, sp, 28              /* start = a8 */

    /* Scan non-zero run (coalesce lone single zero inside non-zero run) */
    mov     a10, a8                 /* end = start */
.Lec_nz_loop:
    bgeu    a10, a5, .Lec_nz_done
    add     a11, a6, a10
    add     a12, a7, a10
    l8ui    a11, a11, 0
    l8ui    a12, a12, 0
    bne     a11, a12, .Lec_nz_inc
    /* Check if next byte is also zero (or at end): if so, stop run */
    addi    a13, a10, 1
    bgeu    a13, a5, .Lec_nz_done
    add     a11, a6, a13
    add     a12, a7, a13
    l8ui    a11, a11, 0
    l8ui    a12, a12, 0
    beq     a11, a12, .Lec_nz_done
.Lec_nz_inc:
    addi    a10, a10, 1
    j       .Lec_nz_loop
.Lec_nz_done:
    s32i    a10, sp, 32             /* end = a10 */

    /* Emit varint(zeros) */
    mov     a10, a9
    l32i    a11, sp, 0              /* plan_buf */
    l32i    a12, sp, 4              /* plan_cap */
    l32i    a13, sp, 8              /* pos_ptr */
    call8   .Lip_put_varint
    beqz    a10, .Lec_err

    /* Emit varint(end - start) */
    l32i    a8, sp, 28              /* start */
    l32i    a9, sp, 32              /* end */
    sub     a10, a9, a8             /* m */
    l32i    a11, sp, 0
    l32i    a12, sp, 4
    l32i    a13, sp, 8
    call8   .Lip_put_varint
    beqz    a10, .Lec_err

    /* Emit m diff bytes: (new[k] - old[k]) & 0xFF */
    l32i    a8, sp, 28              /* start */
    l32i    a9, sp, 32              /* end */
    s32i    a9, sp, 24              /* next i = end */
    sub     a10, a9, a8             /* m */
    beqz    a10, .Lec_run_loop

    l32i    a11, sp, 8              /* pos_ptr */
    l32i    a12, a11, 0             /* pos */
    l32i    a13, sp, 4              /* plan_cap */
    sub     a13, a13, a12           /* room */
    bltu    a13, a10, .Lec_err

    l32i    a13, sp, 0              /* plan_buf */
    add     a13, a13, a12           /* dst */
    add     a12, a12, a10
    s32i    a12, a11, 0             /* pos += m */

    l32i    a6, sp, 12              /* old_slice */
    l32i    a7, sp, 16              /* new_slice */
    add     a6, a6, a8
    add     a7, a7, a8
.Lec_diff_cp:
    l8ui    a14, a7, 0              /* new */
    l8ui    a15, a6, 0              /* old */
    sub     a14, a14, a15           /* diff = new - old mod 256 */
    s8i     a14, a13, 0
    addi    a6, a6, 1
    addi    a7, a7, 1
    addi    a13, a13, 1
    addi    a10, a10, -1
    bnez    a10, .Lec_diff_cp
    j       .Lec_run_loop

.Lec_ok:
    movi    a2, 1
    retw.n
.Lec_err:
    movi    a2, 0
    retw.n
    .size .Lip_emit_copy, .-.Lip_emit_copy


/* ============================================================================
 * i32 mc_inplace_build_plan(const u8 *old, u32 old_len, const u8 *new_img,
 *                           u32 new_len, u32 shift, u8 *plan_buf, u32 plan_cap)
 *   a2=old, a3=old_len, a4=new_img, a5=new_len, a6=shift, a7=plan_buf,
 *   [sp + 96] = plan_cap (7th arg)
 *   Produces valid MCIP v1 plan respecting lowest(p) with SHA-256(new_img).
 *   Returns plan_len >= 4096 on success, or -1 on error / plan_cap overflow.
 * ============================================================================ */
    .align 4
    .global mc_inplace_build_plan
    .type mc_inplace_build_plan, @function
mc_inplace_build_plan:
    entry   sp, 96
    /* sp+0 : outgoing arg 7
     * sp+4 : old
     * sp+8 : old_len
     * sp+12: new_img
     * sp+16: new_len
     * sp+20: shift
     * sp+24: plan_buf
     * sp+28: plan_cap
     * sp+32: pages
     * sp+36: plan_pos
     * sp+40: p
     * sp+44: p_off
     * sp+48: p_len
     * sp+52: copy_len
     * sp+56: saved_pos
     */
    s32i    a2, sp, 4
    s32i    a3, sp, 8
    s32i    a4, sp, 12
    s32i    a5, sp, 16
    s32i    a6, sp, 20
    s32i    a7, sp, 24
    l32i    a8, sp, 96              /* plan_cap */
    s32i    a8, sp, 28

    /* Validate shift >= 4096, multiple of 4096 */
    movi    a9, INPLACE_PAGE
    bltu    a6, a9, .Lbp_err
    extui   a10, a6, 0, 12
    bnez    a10, .Lbp_err

    /* Validate plan_cap >= 4096 and new_len > 0 */
    bltu    a8, a9, .Lbp_err
    beqz    a5, .Lbp_err

    /* pages = ceil(new_len / 4096), 1..=MAX_PAGES */
    addi    a10, a5, -1
    srli    a10, a10, 12
    addi    a10, a10, 1
    movi    a11, INPLACE_MAX_PAGES
    bltu    a11, a10, .Lbp_err
    s32i    a10, sp, 32             /* pages */

    /* Zero first 4096-byte header page */
    mov     a11, a7
    movi    a12, 0
    movi    a13, INPLACE_PAGE
.Lbp_zero:
    s8i     a12, a11, 0
    addi    a11, a11, 1
    addi    a13, a13, -1
    bnez    a13, .Lbp_zero

    /* Write "MCIP", version=1 */
    movi    a11, 0x4D
    s8i     a11, a7, 0
    movi    a11, 0x43
    s8i     a11, a7, 1
    movi    a11, 0x49
    s8i     a11, a7, 2
    movi    a11, 0x50
    s8i     a11, a7, 3
    movi    a11, INPLACE_VERSION
    s8i     a11, a7, 4

    /* Write old_len(+8), new_len(+12), shift(+16), pages(+20) */
    addi    a10, a7, 8
    mov     a11, a3
    call8   .Lip_put_u32_le

    l32i    a7, sp, 24
    addi    a10, a7, 12
    l32i    a11, sp, 16
    call8   .Lip_put_u32_le

    l32i    a7, sp, 24
    addi    a10, a7, 16
    l32i    a11, sp, 20
    call8   .Lip_put_u32_le

    l32i    a7, sp, 24
    addi    a10, a7, 20
    l32i    a11, sp, 32
    call8   .Lip_put_u32_le

    /* Compute SHA-256(new_img, new_len) into plan_buf + 28 */
    l32i    a10, sp, 12
    l32i    a11, sp, 16
    l32i    a12, sp, 24
    addi    a12, a12, 28
    call8   mc_sha256

    /* Plan records page by page from offset 4096 */
    movi    a8, INPLACE_PAGE
    s32i    a8, sp, 36              /* plan_pos = 4096 */
    movi    a8, 0
    s32i    a8, sp, 40              /* p = 0 */

.Lbp_page_loop:
    l32i    a4, sp, 40              /* p */
    l32i    a5, sp, 32              /* pages */
    bgeu    a4, a5, .Lbp_done

    /* Record start offset in header page: plan_buf + 60 + 4*p = plan_pos */
    l32i    a10, sp, 24             /* plan_buf */
    slli    a8, a4, 2
    addi    a8, a8, INPLACE_FIXED_HDR
    add     a10, a10, a8
    l32i    a11, sp, 36             /* plan_pos */
    call8   .Lip_put_u32_le

    /* p_off = p * 4096, p_len = min(4096, new_len - p_off) */
    slli    a5, a4, 12              /* p_off */
    s32i    a5, sp, 44
    l32i    a6, sp, 16              /* new_len */
    sub     a6, a6, a5
    movi    a8, INPLACE_PAGE
    bltu    a6, a8, .Lbp_plen_ok
    mov     a6, a8
.Lbp_plen_ok:
    s32i    a6, sp, 48              /* p_len */

    /* Page 0 MUST be pure LITERAL (lowest(0) == 0xFFFFFFFF).
     * Also pure LITERAL if p_off >= old_len. */
    beqz    a4, .Lbp_full_lit
    l32i    a7, sp, 8               /* old_len */
    bgeu    a5, a7, .Lbp_full_lit

    /* For p >= 1 and p_off < old_len: p_off >= lowest(p) always holds (shift >= 4096).
     * copy_len = min(p_len, old_len - p_off). */
    sub     a7, a7, a5              /* old_len - p_off */
    bltu    a7, a6, .Lbp_clen_ok
    mov     a7, a6
.Lbp_clen_ok:
    s32i    a7, sp, 52              /* copy_len */
    l32i    a8, sp, 36
    s32i    a8, sp, 56              /* saved_pos = plan_pos */

    /* Try emitting COPY(from = p_off, copy_len) */
    s32i    a7, sp, 0               /* 7th arg = copy_len */
    l32i    a10, sp, 24             /* plan_buf */
    l32i    a11, sp, 28             /* plan_cap */
    addi    a12, sp, 36             /* &plan_pos */
    mov     a13, a5                 /* from = p_off */
    l32i    a14, sp, 4              /* old */
    add     a14, a14, a5            /* old + p_off */
    l32i    a15, sp, 12             /* new_img */
    add     a15, a15, a5            /* new_img + p_off */
    call8   .Lip_emit_copy

    /* Check if COPY succeeded AND is no larger than LITERAL (3 + copy_len) */
    beqz    a10, .Lbp_fallback_lit
    l32i    a8, sp, 36              /* new plan_pos */
    l32i    a9, sp, 56              /* saved_pos */
    sub     a8, a8, a9              /* encoded COPY size */
    l32i    a7, sp, 52              /* copy_len */
    addi    a9, a7, 3               /* LITERAL size */
    bltu    a9, a8, .Lbp_fallback_lit
    j       .Lbp_tail_check

.Lbp_fallback_lit:
    /* Rewind plan_pos and emit LITERAL for copy_len */
    l32i    a8, sp, 56
    s32i    a8, sp, 36
    l32i    a10, sp, 24             /* plan_buf */
    l32i    a11, sp, 28             /* plan_cap */
    addi    a12, sp, 36             /* &plan_pos */
    l32i    a13, sp, 12             /* new_img */
    l32i    a5, sp, 44              /* p_off */
    add     a13, a13, a5
    l32i    a14, sp, 52             /* copy_len */
    call8   .Lip_emit_literal
    beqz    a10, .Lbp_err

.Lbp_tail_check:
    /* If copy_len < p_len, emit LITERAL for remaining tail bytes */
    l32i    a6, sp, 48              /* p_len */
    l32i    a7, sp, 52              /* copy_len */
    bgeu    a7, a6, .Lbp_page_next

    l32i    a10, sp, 24
    l32i    a11, sp, 28
    addi    a12, sp, 36
    l32i    a13, sp, 12
    l32i    a5, sp, 44
    add     a13, a13, a5
    add     a13, a13, a7            /* new_img + p_off + copy_len */
    sub     a14, a6, a7             /* p_len - copy_len */
    call8   .Lip_emit_literal
    beqz    a10, .Lbp_err
    j       .Lbp_page_next

.Lbp_full_lit:
    l32i    a10, sp, 24             /* plan_buf */
    l32i    a11, sp, 28             /* plan_cap */
    addi    a12, sp, 36             /* &plan_pos */
    l32i    a13, sp, 12             /* new_img */
    add     a13, a13, a5            /* new_img + p_off */
    mov     a14, a6                 /* p_len */
    call8   .Lip_emit_literal
    beqz    a10, .Lbp_err

.Lbp_page_next:
    l32i    a4, sp, 40
    addi    a4, a4, 1
    s32i    a4, sp, 40
    j       .Lbp_page_loop

.Lbp_done:
    /* Write final plan_len into header offset +24 */
    l32i    a10, sp, 24
    addi    a10, a10, 24
    l32i    a11, sp, 36             /* plan_pos */
    call8   .Lip_put_u32_le

    l32i    a2, sp, 36              /* return plan_len */
    retw.n

.Lbp_err:
    movi    a2, -1
    retw.n
    .size mc_inplace_build_plan, .-mc_inplace_build_plan


/* ============================================================================
 * i32 mc_inplace_reverse_plan(const u8 *old, u32 old_len, const u8 *new_img,
 *                             u32 new_len, u32 shift, u8 *rev_buf, u32 rev_cap)
 *   Builds reverse rollback plan (new_img -> old).
 *   a2=old, a3=old_len, a4=new_img, a5=new_len, a6=shift, a7=rev_buf, [sp+48]=rev_cap
 * ============================================================================ */
    .align 4
    .global mc_inplace_reverse_plan
    .type mc_inplace_reverse_plan, @function
mc_inplace_reverse_plan:
    entry   sp, 48
    l32i    a8, sp, 48              /* rev_cap */
    s32i    a8, sp, 0               /* 7th arg to build_plan */
    mov     a10, a4                 /* new_img becomes old */
    mov     a11, a5                 /* new_len becomes old_len */
    mov     a12, a2                 /* old becomes new_img */
    mov     a13, a3                 /* old_len becomes new_len */
    mov     a14, a6                 /* shift */
    mov     a15, a7                 /* rev_buf */
    call8   mc_inplace_build_plan
    mov     a2, a10
    retw.n
    .size mc_inplace_reverse_plan, .-mc_inplace_reverse_plan


/* ============================================================================
 * Internal old_read_cb for mc_inplace_install_step:
 *   u32 .Lip_sim_read_old(void *ctx, u32 offset, u8 *dst, u32 len) -> 1/0
 *   ctx layout: +0 u8 *shifted_old_base, +4 u32 old_len
 * ============================================================================ */
    .align 4
    .type .Lip_sim_read_old, @function
.Lip_sim_read_old:
    entry   sp, 16
    l32i    a6, a2, 0               /* base */
    l32i    a7, a2, 4               /* old_len */
    bltu    a7, a3, .Lsro_err
    sub     a7, a7, a3
    bltu    a7, a5, .Lsro_err
    add     a6, a6, a3              /* src = base + offset */
    beqz    a5, .Lsro_ok
.Lsro_cp:
    l8ui    a8, a6, 0
    s8i     a8, a4, 0
    addi    a6, a6, 1
    addi    a4, a4, 1
    addi    a5, a5, -1
    bnez    a5, .Lsro_cp
.Lsro_ok:
    movi    a2, 1
    retw.n
.Lsro_err:
    movi    a2, 0
    retw.n
    .size .Lip_sim_read_old, .-.Lip_sim_read_old


/* ============================================================================
 * u32 mc_inplace_install_step(u8 *flash_sim, u32 flash_size, u32 app_off,
 *                             u32 plan_off, u32 req_off)
 *   a2 = flash_sim, a3 = flash_size, a4 = app_off, a5 = plan_off, a6 = req_off
 *
 * Power-fail-resumable installer:
 *   1. Verifies MCRS-IP1 request page (at, ~at, plan_len, ~plan_len, old_len, ~old_len)
 *   2. Parses & validates MCIP header
 *   3. Resumes from first non-zero log word at req_off + 32 + 4*s:
 *      - s < old_pages: shifts old page k = old_pages - 1 - s up by shift
 *      - s >= old_pages: rebuilds new pages 1..N-1, then page 0 LAST
 *      - Logs word s = 0 after each completed step!
 *   Returns 1 on success, 0 on invalid request/plan/bounds.
 *
 * Stack frame (4256 bytes):
 *   sp+0     : outgoing arg 7 (out4096)
 *   sp+4     : flash_sim
 *   sp+8     : flash_size
 *   sp+12    : app_off
 *   sp+16    : plan_off
 *   sp+20    : req_off
 *   sp+24    : plan_ptr
 *   sp+28    : old_pages
 *   sp+32    : steps
 *   sp+36    : s (step index)
 *   sp+40..47: old_ctx { shifted_old_base, old_len }
 *   sp+48..103: InplaceHeader hdr (56B)
 *   sp+112..4207: page_buf[4096]
 * ============================================================================ */
    .align 4
    .global mc_inplace_install_step
    .type mc_inplace_install_step, @function
mc_inplace_install_step:
    entry   sp, 4256

    s32i    a2, sp, 4               /* flash_sim */
    s32i    a3, sp, 8               /* flash_size */
    s32i    a4, sp, 12              /* app_off */
    s32i    a5, sp, 16              /* plan_off */
    s32i    a6, sp, 20              /* req_off */

    /* Validate req_off + 4096 <= flash_size */
    movi    a8, INPLACE_PAGE
    bltu    a3, a6, .Lis_err
    sub     a9, a3, a6
    bltu    a9, a8, .Lis_err

    /* Check request magic "MCRS-IP1" at flash_sim + req_off */
    add     a7, a2, a6              /* a7 = req_ptr */
    movi    a8, .Lip_req_magic
    movi    a9, 0
.Lis_mag:
    add     a10, a7, a9
    add     a11, a8, a9
    l8ui    a10, a10, 0
    l8ui    a11, a11, 0
    bne     a10, a11, .Lis_err
    addi    a9, a9, 1
    bltui   a9, 8, .Lis_mag

    /* Verify value + bitwise complement pairs: (at, ~at), (plan_len, ~plan_len), (old_len, ~old_len) */
    addi    a10, a7, 8
    call8   .Lip_u32_le
    mov     a2, a10                 /* a2 = at */
    addi    a10, a7, 12
    call8   .Lip_u32_le
    xor     a8, a2, a10
    addi    a8, a8, 1
    bnez    a8, .Lis_err

    addi    a10, a7, 16
    call8   .Lip_u32_le
    mov     a3, a10                 /* a3 = plan_len */
    addi    a10, a7, 20
    call8   .Lip_u32_le
    xor     a8, a3, a10
    addi    a8, a8, 1
    bnez    a8, .Lis_err

    addi    a10, a7, 24
    call8   .Lip_u32_le
    mov     a4, a10                 /* a4 = old_len */
    addi    a10, a7, 28
    call8   .Lip_u32_le
    xor     a8, a4, a10
    addi    a8, a8, 1
    bnez    a8, .Lis_err

    /* Validate plan bounds in flash_sim: plan_off + at + plan_len <= flash_size */
    l32i    a5, sp, 8               /* flash_size */
    l32i    a6, sp, 16              /* plan_off */
    bltu    a5, a6, .Lis_err
    sub     a5, a5, a6
    bltu    a5, a2, .Lis_err        /* at > flash_size - plan_off */
    sub     a5, a5, a2              /* remaining from plan_ptr */
    movi    a8, INPLACE_PAGE
    bltu    a5, a8, .Lis_err
    bltu    a5, a3, .Lis_err        /* plan_len > remaining */

    l32i    a8, sp, 4               /* flash_sim */
    add     a8, a8, a6
    add     a8, a8, a2              /* plan_ptr = flash_sim + plan_off + at */
    s32i    a8, sp, 24

    /* Parse MCIP header into sp+48 */
    mov     a10, a8
    movi    a11, INPLACE_PAGE
    addi    a12, sp, 48
    call8   mc_inplace_parse_header
    beqz    a10, .Lis_err

    /* Cross-check header against request: hdr.len == plan_len, hdr.old_len == old_len */
    l32i    a8, sp, 48 + IPH_OFF_LEN
    bne     a8, a3, .Lis_err
    l32i    a8, sp, 48 + IPH_OFF_OLD_LEN
    bne     a8, a4, .Lis_err

    /* Compute old_pages = ceil(old_len / 4096) */
    movi    a5, 0
    beqz    a4, .Lis_op_ok
    addi    a5, a4, -1
    srli    a5, a5, 12
    addi    a5, a5, 1
.Lis_op_ok:
    s32i    a5, sp, 28              /* old_pages */

    /* Validate app region fits shifted old image and new image */
    l32i    a6, sp, 8               /* flash_size */
    l32i    a7, sp, 12              /* app_off */
    bltu    a6, a7, .Lis_err
    sub     a6, a6, a7              /* room from app_off */
    l32i    a8, sp, 48 + IPH_OFF_SHIFT
    bltu    a6, a8, .Lis_err
    sub     a9, a6, a8              /* room after shift */
    slli    a10, a5, 12             /* old_pages * 4096 */
    bltu    a9, a10, .Lis_err
    l32i    a9, sp, 48 + IPH_OFF_PAGES
    slli    a10, a9, 12             /* new_pages * 4096 */
    bltu    a6, a10, .Lis_err

    /* steps = old_pages + hdr.pages; log must fit in req page (32 + 4*steps <= 4096) */
    add     a6, a5, a9              /* steps */
    s32i    a6, sp, 32
    slli    a10, a6, 2
    addi    a10, a10, INPLACE_REQ_LOG_OFF
    movi    a11, INPLACE_PAGE
    bltu    a11, a10, .Lis_err

    /* Prepare old_ctx at sp+40: { flash_sim + app_off + shift, old_len } */
    l32i    a9, sp, 4               /* flash_sim */
    add     a9, a9, a7              /* + app_off */
    add     a9, a9, a8              /* + shift */
    s32i    a9, sp, 40
    s32i    a4, sp, 44              /* old_len */

    /* Find first unlogged step s in 0..steps-1 */
    movi    a2, 0                   /* s = 0 */
    l32i    a3, sp, 4
    l32i    a7, sp, 20
    add     a3, a3, a7              /* req_ptr */
.Lis_find_done:
    bgeu    a2, a6, .Lis_ok         /* all steps already logged as 0! */
    slli    a8, a2, 2
    addi    a8, a8, INPLACE_REQ_LOG_OFF
    add     a10, a3, a8
    call8   .Lip_u32_le
    bnez    a10, .Lis_exec_steps    /* found first unlogged step */
    addi    a2, a2, 1
    j       .Lis_find_done

.Lis_exec_steps:
    s32i    a2, sp, 36              /* current s */

.Lis_step_loop:
    l32i    a2, sp, 36              /* s */
    l32i    a3, sp, 32              /* steps */
    bgeu    a2, a3, .Lis_ok

    l32i    a4, sp, 28              /* old_pages */
    bgeu    a2, a4, .Lis_write_new

    /* --- Shift step (s < old_pages): copy page k = old_pages - 1 - s up by shift --- */
    sub     a5, a4, a2
    addi    a5, a5, -1              /* k = old_pages - 1 - s */
    slli    a5, a5, 12              /* k * 4096 */

    l32i    a6, sp, 4               /* flash_sim */
    l32i    a7, sp, 12              /* app_off */
    add     a6, a6, a7
    add     a6, a6, a5              /* src = flash_sim + app_off + k*4096 */
    l32i    a8, sp, 48 + IPH_OFF_SHIFT
    add     a7, a6, a8              /* dst = src + shift */

    movi    a9, INPLACE_PAGE
.Lis_shift_cp:
    l8ui    a10, a6, 0
    s8i     a10, a7, 0
    addi    a6, a6, 1
    addi    a7, a7, 1
    addi    a9, a9, -1
    bnez    a9, .Lis_shift_cp
    j       .Lis_log_step

    /* --- New page step (s >= old_pages): write pages 1..N-1, then page 0 LAST --- */
.Lis_write_new:
    sub     a5, a2, a4              /* i = s - old_pages */
    l32i    a6, sp, 48 + IPH_OFF_PAGES
    addi    a7, a5, 1               /* p = i + 1 */
    bltu    a7, a6, .Lis_p_ok
    movi    a7, 0                   /* last step writes page 0! */
.Lis_p_ok:
    /* a7 = p (preserved across calls!) */
    l32i    a5, sp, 24              /* plan_ptr */
    slli    a8, a7, 2
    addi    a8, a8, INPLACE_FIXED_HDR
    add     a10, a5, a8
    call8   .Lip_u32_le
    mov     a3, a10                 /* a3 = rec_from */

    addi    a8, a7, 1
    l32i    a6, sp, 48 + IPH_OFF_PAGES
    bgeu    a8, a6, .Lis_rec_last
    slli    a8, a8, 2
    addi    a8, a8, INPLACE_FIXED_HDR
    add     a10, a5, a8
    call8   .Lip_u32_le
    mov     a4, a10                 /* a4 = rec_to */
    j       .Lis_rec_chk
.Lis_rec_last:
    l32i    a4, sp, 48 + IPH_OFF_LEN
.Lis_rec_chk:
    /* Validate 4096 <= rec_from <= rec_to <= hdr.len */
    movi    a8, INPLACE_PAGE
    bltu    a3, a8, .Lis_err
    bltu    a4, a3, .Lis_err
    l32i    a8, sp, 48 + IPH_OFF_LEN
    bltu    a8, a4, .Lis_err

    /* Fill page_buf[0..4095] with 0xFF (erased flash pattern) */
    IP_LEA_SP a8, 112
    movi    a9, -1
    movi    a10, INPLACE_PAGE
.Lis_ff:
    s32i    a9, a8, 0
    addi    a8, a8, 4
    addi    a10, a10, -4
    bnez    a10, .Lis_ff

    /* Build page p via mc_inplace_make_page(&hdr, p, plan_ptr+rec_from, rec_to-rec_from, cb, &old_ctx, page_buf) */
    IP_LEA_SP a8, 112
    s32i    a8, sp, 0               /* 7th arg = page_buf */
    addi    a10, sp, 48             /* &hdr */
    mov     a11, a7                 /* p */
    add     a12, a5, a3             /* rec = plan_ptr + rec_from */
    sub     a13, a4, a3             /* rec_len = rec_to - rec_from */
    movi    a14, .Lip_sim_read_old  /* cb */
    addi    a15, sp, 40             /* &old_ctx */
    call8   mc_inplace_make_page
    beqz    a10, .Lis_err

    /* Write page_buf to flash_sim + app_off + p*4096 (last byte down to 0, like put_page!) */
    l32i    a8, sp, 4               /* flash_sim */
    l32i    a9, sp, 12              /* app_off */
    add     a8, a8, a9
    slli    a9, a7, 12
    add     a8, a8, a9              /* dst_base */
    IP_LEA_SP a9, 112               /* src_base = page_buf */
    movi    a10, INPLACE_PAGE
.Lis_put_rev:
    addi    a10, a10, -1
    add     a11, a9, a10
    add     a12, a8, a10
    l8ui    a13, a11, 0
    s8i     a13, a12, 0
    bnez    a10, .Lis_put_rev

.Lis_log_step:
    /* Mark step s completed by writing 0x00000000 to req_off + 32 + 4*s */
    l32i    a2, sp, 36              /* s */
    l32i    a8, sp, 4               /* flash_sim */
    l32i    a9, sp, 20              /* req_off */
    add     a8, a8, a9
    slli    a9, a2, 2
    addi    a9, a9, INPLACE_REQ_LOG_OFF
    add     a10, a8, a9
    movi    a11, 0
    call8   .Lip_put_u32_le

    addi    a2, a2, 1
    s32i    a2, sp, 36
    j       .Lis_step_loop

.Lis_ok:
    movi    a2, 1
    retw.n

.Lis_err:
    movi    a2, 0
    retw.n
    .size mc_inplace_install_step, .-mc_inplace_install_step
