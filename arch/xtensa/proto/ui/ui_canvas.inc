/* ----------------------------------------------------------------------------
 * Canvas Rasterizer & Scale2x Typography (Pure Xtensa LX7)
 * ---------------------------------------------------------------------------- */

/* _cv_hline(ctx=a2, x0=a3, x1_excl=a4, y=a5, col=a6) — leaf */
    .align 4
    .type _cv_hline, @function
_cv_hline:
    entry   sp, 32
    bltz    a5, .Lhl_out
    l16ui   a8, a2, CV_BY0
    blt     a5, a8, .Lhl_out
    l16ui   a9, a2, CV_BY1
    bge     a5, a9, .Lhl_out

    bgez    a3, 1f; movi a3, 0
1:  l16ui   a9, a2, CV_W
    blt     a4, a9, 2f; mov a4, a9
2:  bge     a3, a4, .Lhl_out

    l8ui    a9, a2, CV_MODE
    l32i    a10, a2, CV_BUF
    beqz    a9, .Lhl_oled
    movi    a11, 3
    bgeu    a9, a11, .Lhl_epd

    sub     a11, a5, a8
    l16ui   a8, a2, CV_STRIDE
    mull    a11, a11, a8
    add     a10, a10, a11
    slli    a11, a3, 1
    add     a10, a10, a11
    sub     a11, a4, a3
    srli    a12, a6, 8
3:  s8i     a12, a10, 0
    s8i     a6,  a10, 1
    addi    a10, a10, 2
    addi    a11, a11, -1
    bnez    a11, 3b
    retw.n

.Lhl_oled:
    srli    a8, a5, 3
    slli    a8, a8, 7
    add     a10, a10, a8
    extui   a8, a5, 0, 3
    movi    a9, 1
    ssl     a8
    sll     a9, a9
    beqz    a6, 5f
4:  add     a11, a10, a3
    l8ui    a12, a11, 0
    or      a12, a12, a9
    s8i     a12, a11, 0
    addi    a3, a3, 1
    bltu    a3, a4, 4b
    retw.n
5:  movi    a8, 0xFF
    xor     a9, a9, a8
6:  add     a11, a10, a3
    l8ui    a12, a11, 0
    and     a12, a12, a9
    s8i     a12, a11, 0
    addi    a3, a3, 1
    bltu    a3, a4, 6b
    retw.n

.Lhl_epd:
    sub     a11, a5, a8
    l16ui   a8, a2, CV_STRIDE
    mull    a11, a11, a8
    add     a10, a10, a11
    movi    a13, 0xFF
7:  srli    a8, a3, 3
    extui   a9, a3, 0, 3
    movi    a11, 0x80
    ssr     a9
    srl     a11, a11
    add     a8, a10, a8
    l8ui    a12, a8, 0
    beqz    a6, 8f
    xor     a9, a11, a13
    and     a12, a12, a9
    j       9f
8:  or      a12, a12, a11
9:  s8i     a12, a8, 0
    addi    a3, a3, 1
    bltu    a3, a4, 7b
.Lhl_out:
    retw.n
    .size _cv_hline, .-_cv_hline

    .align 4
    .type _cv_pset, @function
_cv_pset:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; addi a12, a3, 1; mov a13, a4; mov a14, a5
    call8   _cv_hline
    retw.n
    .size _cv_pset, .-_cv_pset

    .align 4
    .type _cv_fill_rect, @function
_cv_fill_rect:
    entry   sp, 32
    movi    a8, 1
    blt     a5, a8, .Lfr_dn
    blt     a6, a8, .Lfr_dn
    add     a5, a3, a5
    add     a6, a4, a6
    l16ui   a8, a2, CV_BY0
    bge     a4, a8, 1f; mov a4, a8
1:  l16ui   a8, a2, CV_BY1
    blt     a6, a8, 2f; mov a6, a8
2:  bge     a4, a6, .Lfr_dn
    mov     a10, a2; mov a11, a3; mov a12, a5; mov a13, a4; mov a14, a7
    call8   _cv_hline
    addi    a4, a4, 1
    j       2b
.Lfr_dn:
    retw.n
    .size _cv_fill_rect, .-_cv_fill_rect

/* _cv_round_fill(ctx=a2, x=a3, y=a4, w=a5, h=a6, col=a7) */
    .align 4
    .type _cv_round_fill, @function
_cv_round_fill:
    entry   sp, 48                      /* [0]=row, [16..47]=spill */
    movi    a8, 4
    blt     a5, a8, .Lrf_pl
    blt     a6, a8, .Lrf_pl
    movi    a8, 0
.Lrf_lp:
    bge     a8, a6, .Lrf_dn
    movi    a9, 0
    beqz    a8, .Lrf_i1
    addi    a10, a6, -1
    beq     a8, a10, .Lrf_i1
    movi    a11, 16
    blt     a6, a11, .Lrf_dr
    movi    a10, 1
    beq     a8, a10, .Lrf_i2
    addi    a10, a6, -2
    bne     a8, a10, .Lrf_dr
.Lrf_i2:
    movi    a9, 1; j .Lrf_dr
.Lrf_i1:
    movi    a9, 1
    movi    a11, 16
    blt     a6, a11, .Lrf_dr
    movi    a9, 2
.Lrf_dr:
    s32i    a8, sp, 0
    mov     a10, a2
    add     a11, a3, a9
    add     a12, a3, a5
    sub     a12, a12, a9
    add     a13, a4, a8
    mov     a14, a7
    call8   _cv_hline
    l32i    a8, sp, 0
    addi    a8, a8, 1
    j       .Lrf_lp
.Lrf_pl:
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6; mov a15, a7
    call8   _cv_fill_rect
.Lrf_dn:
    retw.n
    .size _cv_round_fill, .-_cv_round_fill

    .align 4
    .type _cv_stroke_round, @function
_cv_stroke_round:
    entry   sp, 32
    movi    a8, 3
    blt     a5, a8, .Lsr_dn
    blt     a6, a8, .Lsr_dn

    mov     a10, a2; addi a11, a3, 1; add a12, a3, a5; addi a12, a12, -1; mov a13, a4; mov a14, a7
    call8   _cv_hline
    mov     a10, a2; addi a11, a3, 1; add a12, a3, a5; addi a12, a12, -1; add a13, a4, a6; addi a13, a13, -1; mov a14, a7
    call8   _cv_hline
    mov     a10, a2; mov a11, a3; addi a12, a4, 1; movi a13, 1; addi a14, a6, -2; mov a15, a7
    call8   _cv_fill_rect
    mov     a10, a2; add a11, a3, a5; addi a11, a11, -1; addi a12, a4, 1; movi a13, 1; addi a14, a6, -2; mov a15, a7
    call8   _cv_fill_rect
.Lsr_dn:
    retw.n
    .size _cv_stroke_round, .-_cv_stroke_round

/* _cv_next_glyph(str_ptr=a2) -> a2=next_ptr, a3=glyph5_ptr, a4=adv_1x (leaf) */
    .align 4
    .type _cv_next_glyph, @function
_cv_next_glyph:
    entry   sp, 32
    l8ui    a5, a2, 0
    bnez    a5, 1f
    movi    a3, 0; movi a4, 0; retw.n
1:  addi    a2, a2, 1
    movi    a6, 0xD0; beq a5, a6, .Lng_d0
    movi    a6, 0xD1; beq a5, a6, .Lng_d1
    movi    a6, 0xC2; beq a5, a6, .Lng_c2
    movi    a6, 0xE2; beq a5, a6, .Lng_e2
    movi    a6, 0xF0; bltu a5, a6, .Lng_chk_e0
    movi    a6, 0xF8; bgeu a5, a6, .Lng_unk
    movi    a7, 3
2:  l8ui    a8, a2, 0; movi a9, 0xC0; and a8, a8, a9; movi a9, 0x80; bne a8, a9, 3f
    addi    a2, a2, 1; addi a7, a7, -1; bnez a7, 2b
3:  movi    a3, .Lglyph_flame_5x7; movi a4, 6; retw.n

.Lng_c2:
    l8ui    a7, a2, 0; beqz a7, .Lng_unk; addi a2, a2, 1
    movi    a6, 0xB7; bne a7, a6, .Lng_unk
    movi    a3, .Lglyph_middot_5x7; movi a4, 4; retw.n

.Lng_e2:
    movi    a7, 2
4:  l8ui    a8, a2, 0; movi a9, 0xC0; and a8, a8, a9; movi a9, 0x80; bne a8, a9, 5f
    addi    a2, a2, 1; addi a7, a7, -1; bnez a7, 4b
5:  movi    a3, .Lglyph_middot_5x7; movi a4, 4; retw.n

.Lng_chk_e0:
    movi    a6, 0xE0; bltu a5, a6, .Lng_ascii
    movi    a6, 0xF0; bgeu a5, a6, .Lng_unk
    movi    a7, 2
6:  l8ui    a8, a2, 0; movi a9, 0xC0; and a8, a8, a9; movi a9, 0x80; bne a8, a9, .Lng_unk
    addi    a2, a2, 1; addi a7, a7, -1; bnez a7, 6b
    j       .Lng_unk

.Lng_ascii:
    movi    a6, 0x20; bltu a5, a6, .Lng_unk
    movi    a6, 0x7F; bgeu a5, a6, .Lng_unk
    movi    a4, 6
    movi    a6, ' '; bne a5, a6, 10f; movi a4, 4
10: movi    a6, '.'; bne a5, a6, 11f; movi a4, 4
11: movi    a6, ':'; bne a5, a6, 12f; movi a4, 4
12: movi    a6, '!'; bne a5, a6, 13f; movi a4, 4
13: movi    a6, ','; bne a5, a6, 14f; movi a4, 4
14: addi    a5, a5, -0x20
    movi    a7, .Lfont_ascii_5x7
    addx4   a8, a5, a5
    add     a3, a7, a8
    retw.n

.Lng_d0:
    l8ui    a7, a2, 0; beqz a7, .Lng_unk; addi a2, a2, 1
    movi    a6, 0x81; bne a7, a6, 7f; movi a7, 32; j .Lng_cu
7:  movi    a6, 0x90; bltu a7, a6, .Lng_unk
    movi    a6, 0xB0; bgeu a7, a6, 8f; addi a7, a7, -0x90; j .Lng_cu
8:  movi    a6, 0xC0; bgeu a7, a6, .Lng_unk; addi a7, a7, -0xB0; j .Lng_cl

.Lng_d1:
    l8ui    a7, a2, 0; beqz a7, .Lng_unk; addi a2, a2, 1
    movi    a6, 0x91; bne a7, a6, 9f; movi a7, 32; j .Lng_cl
9:  movi    a6, 0x80; bltu a7, a6, .Lng_unk
    movi    a6, 0x90; bgeu a7, a6, .Lng_unk; addi a7, a7, (-0x80 + 16); j .Lng_cl

.Lng_cu:
    movi    a8, .Lfont_cyr_5x7; addx4 a9, a7, a7; add a3, a8, a9; movi a4, 6; retw.n
.Lng_cl:
    movi    a8, .Lfont_cyr_lo_5x7; addx4 a9, a7, a7; add a3, a8, a9; movi a4, 6; retw.n
.Lng_unk:
    movi    a3, (.Lfont_ascii_5x7 + 31 * 5); movi a4, 6; retw.n
    .size _cv_next_glyph, .-_cv_next_glyph

    .align 4
    .type _cv_utf8_width, @function
_cv_utf8_width:
    entry   sp, 32
    movi    a4, 0
    movi    a5, 0
    beqz    a2, 2f
1:  mov     a10, a2; call8 _cv_next_glyph
    beqz    a11, 2f
    mov     a2, a10
    add     a4, a4, a12
    addi    a5, a5, 1
    j       1b
2:  beqz    a5, 3f
    addi    a4, a4, -1
3:  mull    a2, a4, a3
    retw.n
    .size _cv_utf8_width, .-_cv_utf8_width

    .align 4
    .type _gl_bit, @function
_gl_bit:
    entry   sp, 32
    bltz    a3, 1f; movi a8, 5; bge a3, a8, 1f
    bltz    a4, 1f; movi a8, 7; bge a4, a8, 1f
    add     a8, a2, a3
    l8ui    a8, a8, 0
    ssr     a4
    srl     a8, a8
    extui   a2, a8, 0, 1
    retw.n
1:  movi    a2, 0
    retw.n
    .size _gl_bit, .-_gl_bit

/* _cv_draw_glyph(ctx=a2, x=a3, y=a4, glyph5=a5, col=a6) */
    .align 4
    .type _cv_draw_glyph, @function
_cv_draw_glyph:
    entry   sp, 48                      /* [0]=bits, [4]=c, [8]=r, [16..47]=spill */
    l8ui    a7, a2, CV_SCALE
    bnez    a7, 1f; movi a7, 1
1:  movi    a8, 7; mull a8, a8, a7; add a8, a8, a4
    l16ui   a9, a2, CV_BY0; blt a9, a8, 11f; retw.n
11: l16ui   a9, a2, CV_BY1; bge a4, a9, .Ldg_dn

    movi    a8, 1
    bne     a7, a8, .Ldg_sc

    movi    a8, 0
    s32i    a8, sp, 4                   /* c = 0 */
2:  l32i    a8, sp, 4
    add     a9, a5, a8; l8ui a9, a9, 0
    beqz    a9, 5f
    s32i    a9, sp, 0
    movi    a9, 0
    s32i    a9, sp, 8                   /* r = 0 */
3:  l32i    a10, sp, 0
    l32i    a9,  sp, 8
    ssr     a9; srl a10, a10; extui a10, a10, 0, 1
    beqz    a10, 4f
    l32i    a8, sp, 4
    mov     a10, a2; add a11, a3, a8; add a12, a4, a9; mov a13, a6
    call8   _cv_pset
4:  l32i    a9, sp, 8; addi a9, a9, 1; s32i a9, sp, 8
    movi    a10, 7; bltu a9, a10, 3b
5:  l32i    a8, sp, 4; addi a8, a8, 1; s32i a8, sp, 4
    movi    a10, 5; bltu a8, a10, 2b
    retw.n

.Ldg_sc:
    movi    a8, 0; s32i a8, sp, 4       /* c = 0..4 */
.Ldg_c:
    movi    a9, 0; s32i a9, sp, 8       /* r = 0..6 */
.Ldg_r:
    l32i    a11, sp, 4; l32i a12, sp, 8; mov a10, a5; call8 _gl_bit
    beqz    a10, .Ldg_sm
    l32i    a8, sp, 4; l32i a9, sp, 8
    mull    a11, a8, a7; add a11, a11, a3
    mull    a12, a9, a7; add a12, a12, a4
    mov     a10, a2; mov a13, a7; mov a14, a7; mov a15, a6
    call8   _cv_fill_rect
    j       .Ldg_nx

.Ldg_sm:
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, -1; mov a12, a9; call8 _gl_bit; beqz a10, .Ldg_tr
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; mov a11, a8; addi a12, a9, -1; call8 _gl_bit; beqz a10, .Ldg_tr
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, -1; addi a12, a9, -1; call8 _gl_bit; bnez a10, .Ldg_tr
    l32i    a8, sp, 4; l32i a9, sp, 8
    mull    a11, a8, a7; add a11, a11, a3; mull a12, a9, a7; add a12, a12, a4; mov a10, a2; mov a13, a6; call8 _cv_pset
.Ldg_tr:
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, 1; mov a12, a9; call8 _gl_bit; beqz a10, .Ldg_bl
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; mov a11, a8; addi a12, a9, -1; call8 _gl_bit; beqz a10, .Ldg_bl
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, 1; addi a12, a9, -1; call8 _gl_bit; bnez a10, .Ldg_bl
    l32i    a8, sp, 4; l32i a9, sp, 8
    mull    a11, a8, a7; add a11, a11, a3; add a11, a11, a7; addi a11, a11, -1
    mull    a12, a9, a7; add a12, a12, a4; mov a10, a2; mov a13, a6; call8 _cv_pset
.Ldg_bl:
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, -1; mov a12, a9; call8 _gl_bit; beqz a10, .Ldg_br
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; mov a11, a8; addi a12, a9, 1; call8 _gl_bit; beqz a10, .Ldg_br
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, -1; addi a12, a9, 1; call8 _gl_bit; bnez a10, .Ldg_br
    l32i    a8, sp, 4; l32i a9, sp, 8
    mull    a11, a8, a7; add a11, a11, a3
    mull    a12, a9, a7; add a12, a12, a4; add a12, a12, a7; addi a12, a12, -1; mov a10, a2; mov a13, a6; call8 _cv_pset
.Ldg_br:
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, 1; mov a12, a9; call8 _gl_bit; beqz a10, .Ldg_nx
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; mov a11, a8; addi a12, a9, 1; call8 _gl_bit; beqz a10, .Ldg_nx
    l32i    a8, sp, 4; l32i a9, sp, 8
    mov     a10, a5; addi a11, a8, 1; addi a12, a9, 1; call8 _gl_bit; bnez a10, .Ldg_nx
    l32i    a8, sp, 4; l32i a9, sp, 8
    mull    a11, a8, a7; add a11, a11, a3; add a11, a11, a7; addi a11, a11, -1
    mull    a12, a9, a7; add a12, a12, a4; add a12, a12, a7; addi a12, a12, -1; mov a10, a2; mov a13, a6; call8 _cv_pset

.Ldg_nx:
    l32i    a9, sp, 8; addi a9, a9, 1; s32i a9, sp, 8
    movi    a10, 7; bltu a9, a10, .Ldg_r
    l32i    a8, sp, 4; addi a8, a8, 1; s32i a8, sp, 4
    movi    a10, 5; bltu a8, a10, .Ldg_c
.Ldg_dn:
    retw.n
    .size _cv_draw_glyph, .-_cv_draw_glyph

/* _cv_text_col(ctx=a2, x=a3, y=a4, s=a5, col=a6) -> a2=end_x */
    .align 4
    .type _cv_text_col, @function
_cv_text_col:
    entry   sp, 48                      /* [0]=scaled_adv, [16..47]=spill */
    beqz    a5, .Ltc_dn
    l8ui    a7, a2, CV_SCALE; bnez a7, .Ltc_lp; movi a7, 1
.Ltc_lp:
    mov     a10, a5; call8 _cv_next_glyph
    beqz    a11, .Ltc_dn
    mov     a5, a10
    l16ui   a8, a2, CV_XMAX
    addi    a9, a12, -1; mull a9, a9, a7; add a9, a9, a3
    bltu    a8, a9, .Ltc_dn
    mull    a9, a12, a7
    s32i    a9, sp, 0
    mov     a13, a11; mov a10, a2; mov a11, a3; mov a12, a4; mov a14, a6
    call8   _cv_draw_glyph
    l32i    a9, sp, 0
    add     a3, a3, a9
    j       .Ltc_lp
.Ltc_dn:
    mov     a2, a3
    retw.n
    .size _cv_text_col, .-_cv_text_col

    .align 4
    .type _cv_text_fg, @function
_cv_text_fg:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; l16ui a14, a2, CV_FG
    call8   _cv_text_col
    mov     a2, a10
    retw.n
    .size _cv_text_fg, .-_cv_text_fg

    .align 4
    .type _cv_right_col, @function
_cv_right_col:
    entry   sp, 32
    mov     a10, a5; l8ui a11, a2, CV_SCALE; call8 _cv_utf8_width
    sub     a11, a3, a10
    bgez    a11, 1f; movi a11, 0
1:  l16ui   a7, a2, CV_XMAX
    s16i    a3, a2, CV_XMAX
    mov     a10, a2; mov a12, a4; mov a13, a5; mov a14, a6
    call8   _cv_text_col
    s16i    a7, a2, CV_XMAX
    retw.n
    .size _cv_right_col, .-_cv_right_col

    .align 4
    .type _cv_center_col, @function
_cv_center_col:
    entry   sp, 32
    mov     a10, a5; l8ui a11, a2, CV_SCALE; call8 _cv_utf8_width
    srli    a10, a10, 1
    sub     a11, a3, a10
    bgez    a11, 1f; movi a11, 0
1:  mov     a10, a2; mov a12, a4; mov a13, a5; mov a14, a6
    call8   _cv_text_col
    retw.n
    .size _cv_center_col, .-_cv_center_col

    .align 4
    .type _cv_kv_row, @function
_cv_kv_row:
    entry   sp, 48                      /* [0]=old_xmax, [16..47]=spill */
    mov     a10, a2; mov a11, a4; mov a12, a5; mov a13, a7; l16ui a14, a2, CV_FG
    call8   _cv_right_col
    mov     a10, a7; l8ui a11, a2, CV_SCALE; call8 _cv_utf8_width
    sub     a8, a4, a10; addi a8, a8, -4
    bge     a8, a3, 1f; mov a8, a3
1:  l16ui   a9, a2, CV_XMAX
    s32i    a9, sp, 0
    s16i    a8, a2, CV_XMAX
    mov     a10, a2; mov a11, a3; mov a12, a5; mov a13, a6; l16ui a14, a2, CV_DIM
    call8   _cv_text_col
    l32i    a9, sp, 0
    s16i    a9, a2, CV_XMAX
    retw.n
    .size _cv_kv_row, .-_cv_kv_row

/* _cv_draw_wrapped(ctx=a2, x=a3, y=a4, max_w=a5, step_and_lines=a6, text=a7) -> lines */
    .align 4
    .type _cv_draw_wrapped, @function
_cv_draw_wrapped:
    /* [0..99] line buf, [100] fit_ptr, [104] last_sp, [108] idx, [112] max_l, [116] next_s,
     * [120] line_step, [124] cur_w, [128] old_xmax, [144..175] spill */
    entry   sp, 176
    extui   a8, a6, 0, 16; s32i a8, sp, 120
    srli    a9, a6, 16;    s32i a9, sp, 112
    movi    a9, 0;         s32i a9, sp, 108
    beqz    a7, .Ldw_dn

.Ldw_llp:
    l32i    a9, sp, 108; l32i a10, sp, 112
    bgeu    a9, a10, .Ldw_dn
1:  l8ui    a9, a7, 0
    movi    a10, ' '; beq a9, a10, 2f
    movi    a10, '\r'; bne a9, a10, 3f
2:  addi    a7, a7, 1; j 1b
3:  beqz    a9, .Ldw_dn
    movi    a10, '\n'; bne a9, a10, 4f
    addi    a7, a7, 1
    l32i    a8, sp, 120; add a4, a4, a8
    l32i    a9, sp, 108; addi a9, a9, 1; s32i a9, sp, 108
    j       .Ldw_llp
4:  mov     a6, a7                      /* a6 = scan_p (preserved!) */
    movi    a9, 0
    s32i    a9, sp, 124                 /* cur_w = 0 */
    s32i    a9, sp, 104                 /* last_sp = 0 */
    s32i    a7, sp, 100                 /* fit_ptr = text */

.Ldw_sc:
    l8ui    a10, a6, 0
    bnez    a10, 5f
    mov     a11, a6; s32i a6, sp, 116; j .Ldw_em
5:  movi    a11, '\n'; bne a10, a11, 6f
    mov     a11, a6; addi a10, a6, 1; s32i a10, sp, 116; j .Ldw_em
6:  movi    a11, ' '; bne a10, a11, 7f
    s32i    a6, sp, 104
7:  mov     a10, a6; call8 _cv_next_glyph
    l8ui    a13, a2, CV_SCALE; bnez a13, 8f; movi a13, 1
8:  l32i    a9, sp, 124
    addi    a14, a12, -1; mull a14, a14, a13; add a14, a14, a9
    blt     a5, a14, .Ldw_wr
    mull    a14, a12, a13; add a9, a9, a14; s32i a9, sp, 124
    s32i    a10, sp, 100; mov a6, a10
    j       .Ldw_sc

.Ldw_wr:
    l32i    a13, sp, 108; addi a13, a13, 1; l32i a14, sp, 112
    bgeu    a13, a14, .Ldw_hd
    l32i    a11, sp, 104
    beqz    a11, .Ldw_hd
    addi    a13, a11, 1; s32i a13, a1, 116
    j       .Ldw_em
.Ldw_hd:
    l32i    a11, sp, 100
    bne     a11, a7, 9f; mov a11, a10
9:  s32i    a11, sp, 116

.Ldw_em:
    sub     a12, a11, a7
    movi    a13, 96; bltu a12, a13, 10f; mov a12, a13
10: movi    a13, 0
11: bgeu    a13, a12, 12f
    add     a14, a7, a13; l8ui a14, a14, 0
    add     a15, sp, a13; s8i  a14, a15, 0
    addi    a13, a13, 1; j 11b
12: add     a15, sp, a13; movi a14, 0; s8i a14, a15, 0

    l16ui   a9, a2, CV_XMAX; s32i a9, sp, 128
    add     a13, a3, a5; l16ui a14, a2, CV_W
    blt     a13, a14, 13f; mov a13, a14
13: s16i    a13, a2, CV_XMAX
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, sp
    call8   _cv_text_fg
    l32i    a9, sp, 128; s16i a9, a2, CV_XMAX

    l32i    a8, sp, 120; add a4, a4, a8
    l32i    a7, sp, 116
    l32i    a9, sp, 108; addi a9, a9, 1; s32i a9, sp, 108
    j       .Ldw_llp

.Ldw_dn:
    l32i    a2, sp, 108
    retw.n
    .size _cv_draw_wrapped, .-_cv_draw_wrapped
