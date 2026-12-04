/* void _cv_hline(CvCtx *ctx=a0, i32 x0=a1, i32 x1_excl=a2, i32 y=a3, u32 col=a4) */
_cv_hline:
    bltz    a3, .Lhl_out
    lhu     t0, CV_BY0(a0)
    blt     a3, t0, .Lhl_out
    lhu     t1, CV_BY1(a0)
    bge     a3, t1, .Lhl_out

    bgez    a1, 1f; li a1, 0
1:  lhu     t1, CV_W(a0)
    ble     a2, t1, 2f; mv a2, t1
2:  bge     a1, a2, .Lhl_out

    lbu     t1, CV_MODE(a0)
    lw      t2, CV_BUF(a0)
    beqz    t1, .Lhl_oled
    li      t3, 3
    bgeu    t1, t3, .Lhl_epd

    /* Mode 1 & 2: RGB565 Big-Endian (2 bytes/px) */
    sub     t3, a3, t0
    lhu     t0, CV_STRIDE(a0)
    mul     t3, t3, t0
    add     t2, t2, t3
    slli    t3, a1, 1
    add     t2, t2, t3
    sub     t4, a2, a1
    srli    t5, a4, 8
3:  sb      t5, 0(t2)
    sb      a4, 1(t2)
    addi    t2, t2, 2
    addi    t4, t4, -1
    bnez    t4, 3b
    ret

.Lhl_oled:
    srli    t0, a3, 3
    slli    t0, t0, 7
    add     t2, t2, t0
    andi    t0, a3, 7
    li      t1, 1
    sll     t1, t1, t0
    beqz    a4, 5f
4:  add     t3, t2, a1
    lbu     t4, 0(t3)
    or      t4, t4, t1
    sb      t4, 0(t3)
    addi    a1, a1, 1
    bltu    a1, a2, 4b
    ret
5:  not     t1, t1
6:  add     t3, t2, a1
    lbu     t4, 0(t3)
    and     t4, t4, t1
    sb      t4, 0(t3)
    addi    a1, a1, 1
    bltu    a1, a2, 6b
    ret

.Lhl_epd:
    sub     t3, a3, t0
    lhu     t0, CV_STRIDE(a0)
    mul     t3, t3, t0
    add     t2, t2, t3
7:  srli    t0, a1, 3
    andi    t1, a1, 7
    li      t3, 0x80
    srl     t3, t3, t1
    add     t0, t2, t0
    lbu     t4, 0(t0)
    beqz    a4, 8f
    not     t5, t3
    and     t4, t4, t5
    j       9f
8:  or      t4, t4, t3
9:  sb      t4, 0(t0)
    addi    a1, a1, 1
    bltu    a1, a2, 7b
.Lhl_out:
    ret

/* void _cv_pset(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, u32 col=a3) */
_cv_pset:
    mv      a4, a3
    mv      a3, a2
    addi    a2, a1, 1
    j       _cv_hline

/* void _cv_fill_rect(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, i32 w=a3, i32 h=a4, u32 col=a5) */
_cv_fill_rect:
    blez    a3, .Lfr_ret
    blez    a4, .Lfr_ret
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    sw      s4, 8(sp)
    sw      s5, 4(sp)
    mv      s0, a0
    mv      s1, a1
    add     s2, a1, a3                  /* x1 */
    mv      s3, a2                      /* cur_y */
    add     s4, a2, a4                  /* y1 */
    mv      s5, a5
    lhu     t0, CV_BY0(s0)
    bge     s3, t0, 1f; mv s3, t0
1:  lhu     t0, CV_BY1(s0)
    ble     s4, t0, 2f; mv s4, t0
2:  bge     s3, s4, 3f
    mv      a0, s0; mv a1, s1; mv a2, s2; mv a3, s3; mv a4, s5
    call    _cv_hline
    addi    s3, s3, 1
    j       2b
3:  lw      ra, 28(sp)
    lw      s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp)
    addi    sp, sp, 32
.Lfr_ret:
    ret

/* void _cv_round_fill(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, i32 w=a3, i32 h=a4, u32 col=a5) */
_cv_round_fill:
    li      t0, 4
    blt     a3, t0, _cv_fill_rect
    blt     a4, t0, _cv_fill_rect
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp); sw s5, 4(sp); sw s6, 0(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5
    li      s6, 0
.Lrf_lp:
    bge     s6, s4, .Lrf_done
    li      t1, 0                       /* inset */
    beqz    s6, .Lrf_in1
    addi    t2, s4, -1
    beq     s6, t2, .Lrf_in1
    li      t3, 16
    blt     s4, t3, .Lrf_draw
    li      t2, 1
    beq     s6, t2, .Lrf_in2
    addi    t2, s4, -2
    bne     s6, t2, .Lrf_draw
.Lrf_in2:
    li      t1, 1
    j       .Lrf_draw
.Lrf_in1:
    li      t1, 1
    li      t3, 16
    blt     s4, t3, .Lrf_draw
    li      t1, 2
.Lrf_draw:
    mv      a0, s0
    add     a1, s1, t1
    add     a2, s1, s3
    sub     a2, a2, t1
    add     a3, s2, s6
    mv      a4, s5
    call    _cv_hline
    addi    s6, s6, 1
    j       .Lrf_lp
.Lrf_done:
    lw      ra, 28(sp)
    lw      s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp); lw s6, 0(sp)
    addi    sp, sp, 32
    ret

/* void _cv_stroke_round(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, i32 w=a3, i32 h=a4, u32 col=a5) */
_cv_stroke_round:
    li      t0, 3
    blt     a3, t0, .Lsr_ret
    blt     a4, t0, .Lsr_ret
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp); sw s5, 4(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5

    mv      a0, s0; addi a1, s1, 1; add a2, s1, s3; addi a2, a2, -1; mv a3, s2; mv a4, s5
    call    _cv_hline
    mv      a0, s0; addi a1, s1, 1; add a2, s1, s3; addi a2, a2, -1; add a3, s2, s4; addi a3, a3, -1; mv a4, s5
    call    _cv_hline
    mv      a0, s0; mv a1, s1; addi a2, s2, 1; li a3, 1; addi a4, s4, -2; mv a5, s5
    call    _cv_fill_rect
    mv      a0, s0; add a1, s1, s3; addi a1, a1, -1; addi a2, s2, 1; li a3, 1; addi a4, s4, -2; mv a5, s5
    call    _cv_fill_rect

    lw      ra, 28(sp)
    lw      s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp)
    addi    sp, sp, 32
.Lsr_ret:
    ret

/* Decode one UTF-8 codepoint from *str_ptr (a0) -> a0=next_ptr, a1=glyph5_ptr, a2=adv_1x */
_cv_next_glyph:
    lbu     t0, 0(a0)
    bnez    t0, 1f
    li      a1, 0; li a2, 0; ret
1:  addi    a0, a0, 1
    li      t1, 0xD0; beq t0, t1, .Lng_d0
    li      t1, 0xD1; beq t0, t1, .Lng_d1
    li      t1, 0xC2; beq t0, t1, .Lng_c2
    li      t1, 0xE2; beq t0, t1, .Lng_e2
    li      t1, 0xF0; bltu t0, t1, .Lng_chk_e0
    li      t1, 0xF7; bgtu t0, t1, .Lng_unk
    li      t2, 3
2:  lbu     t3, 0(a0)
    andi    t3, t3, 0xC0
    li      t1, 0x80; bne t3, t1, 3f
    addi    a0, a0, 1
    addi    t2, t2, -1; bnez t2, 2b
3:  la      a1, .Lglyph_flame_5x7; li a2, 6; ret

.Lng_c2:
    lbu     t2, 0(a0)
    beqz    t2, .Lng_unk
    addi    a0, a0, 1
    li      t1, 0xB7; bne t2, t1, .Lng_unk
    la      a1, .Lglyph_middot_5x7; li a2, 4; ret

.Lng_e2:
    li      t2, 2
4:  lbu     t3, 0(a0)
    andi    t3, t3, 0xC0
    li      t1, 0x80; bne t3, t1, 5f
    addi    a0, a0, 1
    addi    t2, t2, -1; bnez t2, 4b
5:  la      a1, .Lglyph_middot_5x7; li a2, 4; ret

.Lng_chk_e0:
    li      t1, 0xE0; bltu t0, t1, .Lng_ascii
    li      t1, 0xEF; bgtu t0, t1, .Lng_unk
    li      t2, 2
6:  lbu     t3, 0(a0)
    andi    t3, t3, 0xC0
    li      t1, 0x80; bne t3, t1, .Lng_unk
    addi    a0, a0, 1
    addi    t2, t2, -1; bnez t2, 6b
    j       .Lng_unk

.Lng_ascii:
    li      t1, 0x20; bltu t0, t1, .Lng_unk
    li      t1, 0x7E; bgtu t0, t1, .Lng_unk
    li      a2, 6
    li      t1, ' '; bne t0, t1, 10f; li a2, 4
10: li      t1, '.'; bne t0, t1, 11f; li a2, 4
11: li      t1, ':'; bne t0, t1, 12f; li a2, 4
12: li      t1, '!'; bne t0, t1, 13f; li a2, 4
13: li      t1, ','; bne t0, t1, 14f; li a2, 4
14: addi    t0, t0, -0x20
    la      t2, .Lfont_ascii_5x7
    slli    t3, t0, 2
    add     t3, t3, t0
    add     a1, t2, t3
    ret

.Lng_d0:
    lbu     t2, 0(a0)
    beqz    t2, .Lng_unk
    addi    a0, a0, 1
    li      t1, 0x81; bne t2, t1, 7f
    li      t2, 32; j .Lng_cyr_up
7:  li      t1, 0x90; bltu t2, t1, .Lng_unk
    li      t1, 0xAF; bgtu t2, t1, 8f
    addi    t2, t2, -0x90; j .Lng_cyr_up
8:  li      t1, 0xB0; bltu t2, t1, .Lng_unk
    li      t1, 0xBF; bgtu t2, t1, .Lng_unk
    addi    t2, t2, -0xB0; j .Lng_cyr_lo

.Lng_d1:
    lbu     t2, 0(a0)
    beqz    t2, .Lng_unk
    addi    a0, a0, 1
    li      t1, 0x91; bne t2, t1, 9f
    li      t2, 32; j .Lng_cyr_lo
9:  li      t1, 0x80; bltu t2, t1, .Lng_unk
    li      t1, 0x8F; bgtu t2, t1, .Lng_unk
    addi    t2, t2, (-0x80 + 16); j .Lng_cyr_lo

.Lng_cyr_up:
    la      t3, .Lfont_cyr_5x7
    slli    t4, t2, 2; add t4, t4, t2; add a1, t3, t4; li a2, 6; ret
.Lng_cyr_lo:
    la      t3, .Lfont_cyr_lo_5x7
    slli    t4, t2, 2; add t4, t4, t2; add a1, t3, t4; li a2, 6; ret
.Lng_unk:
    la      a1, (.Lfont_ascii_5x7 + 31 * 5); li a2, 6; ret

/* u32 _cv_utf8_width(const char *s=a0, u32 scale=a1) -> a0 */
_cv_utf8_width:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp); sw s2, 0(sp)
    mv      s0, a1; li s1, 0; li s2, 0
    beqz    a0, 2f
1:  call    _cv_next_glyph
    beqz    a1, 2f
    add     s1, s1, a2
    addi    s2, s2, 1
    j       1b
2:  beqz    s2, 3f
    addi    s1, s1, -1
3:  mul     a0, s1, s0
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); lw s2, 0(sp)
    addi    sp, sp, 16
    ret

/* _gl_bit(glyph5=a0, col=a1, row=a2) -> a0 (0/1) */
_gl_bit:
    bltz    a1, 1f; li t0, 5; bge a1, t0, 1f
    bltz    a2, 1f; li t0, 7; bge a2, t0, 1f
    add     t0, a0, a1
    lbu     t0, 0(t0)
    srl     t0, t0, a2
    andi    a0, t0, 1
    ret
1:  li      a0, 0; ret

/* void _cv_draw_glyph(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, const u8 *glyph5=a3, u32 col=a4) */
_cv_draw_glyph:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    lbu     s5, CV_SCALE(s0)
    bnez    s5, 1f; li s5, 1
1:  li      t0, 7; mul t0, t0, s5; add t0, t0, s2
    lhu     t1, CV_BY0(s0); ble t0, t1, .Ldg_done
    lhu     t1, CV_BY1(s0); bge s2, t1, .Ldg_done

    li      t0, 1
    bne     s5, t0, .Ldg_scaled

    li      s6, 0
2:  add     t0, s3, s6
    lbu     s7, 0(t0)
    beqz    s7, 5f
    li      t2, 0
3:  srl     t1, s7, t2
    andi    t1, t1, 1
    beqz    t1, 4f
    sw      t2, 0(sp)
    mv      a0, s0; add a1, s1, s6; add a2, s2, t2; mv a3, s4
    call    _cv_pset
    lw      t2, 0(sp)
4:  addi    t2, t2, 1; li t0, 7; bltu t2, t0, 3b
5:  addi    s6, s6, 1; li t0, 5; bltu s6, t0, 2b
    j       .Ldg_done

.Ldg_scaled:
    li      s6, 0                       /* col 0..4 */
.Ldg_sc_c:
    li      s7, 0                       /* row 0..6 */
.Ldg_sc_r:
    mv      a0, s3; mv a1, s6; mv a2, s7; call _gl_bit
    beqz    a0, .Ldg_smooth
    mul     a1, s6, s5; add a1, a1, s1
    mul     a2, s7, s5; add a2, a2, s2
    mv      a0, s0; mv a3, s5; mv a4, s5; mv a5, s4
    call    _cv_fill_rect
    j       .Ldg_sc_nxt

.Ldg_smooth:
    /* TL: L=1 && U=1 && UL=0 */
    mv      a0, s3; addi a1, s6, -1; mv a2, s7; call _gl_bit; beqz a0, .Ldg_tr
    mv      a0, s3; mv a1, s6; addi a2, s7, -1; call _gl_bit; beqz a0, .Ldg_tr
    mv      a0, s3; addi a1, s6, -1; addi a2, s7, -1; call _gl_bit; bnez a0, .Ldg_tr
    mul     a1, s6, s5; add a1, a1, s1; mul a2, s7, s5; add a2, a2, s2; mv a0, s0; mv a3, s4; call _cv_pset
.Ldg_tr:
    /* TR: R=1 && U=1 && UR=0 */
    mv      a0, s3; addi a1, s6, 1; mv a2, s7; call _gl_bit; beqz a0, .Ldg_bl
    mv      a0, s3; mv a1, s6; addi a2, s7, -1; call _gl_bit; beqz a0, .Ldg_bl
    mv      a0, s3; addi a1, s6, 1; addi a2, s7, -1; call _gl_bit; bnez a0, .Ldg_bl
    mul     a1, s6, s5; add a1, a1, s1; add a1, a1, s5; addi a1, a1, -1
    mul     a2, s7, s5; add a2, a2, s2; mv a0, s0; mv a3, s4; call _cv_pset
.Ldg_bl:
    /* BL: L=1 && D=1 && DL=0 */
    mv      a0, s3; addi a1, s6, -1; mv a2, s7; call _gl_bit; beqz a0, .Ldg_br
    mv      a0, s3; mv a1, s6; addi a2, s7, 1; call _gl_bit; beqz a0, .Ldg_br
    mv      a0, s3; addi a1, s6, -1; addi a2, s7, 1; call _gl_bit; bnez a0, .Ldg_br
    mul     a1, s6, s5; add a1, a1, s1
    mul     a2, s7, s5; add a2, a2, s2; add a2, a2, s5; addi a2, a2, -1; mv a0, s0; mv a3, s4; call _cv_pset
.Ldg_br:
    /* BR: R=1 && D=1 && DR=0 */
    mv      a0, s3; addi a1, s6, 1; mv a2, s7; call _gl_bit; beqz a0, .Ldg_sc_nxt
    mv      a0, s3; mv a1, s6; addi a2, s7, 1; call _gl_bit; beqz a0, .Ldg_sc_nxt
    mv      a0, s3; addi a1, s6, 1; addi a2, s7, 1; call _gl_bit; bnez a0, .Ldg_sc_nxt
    mul     a1, s6, s5; add a1, a1, s1; add a1, a1, s5; addi a1, a1, -1
    mul     a2, s7, s5; add a2, a2, s2; add a2, a2, s5; addi a2, a2, -1; mv a0, s0; mv a3, s4; call _cv_pset

.Ldg_sc_nxt:
    addi    s7, s7, 1; li t0, 7; bltu s7, t0, .Ldg_sc_r
    addi    s6, s6, 1; li t0, 5; bltu s6, t0, .Ldg_sc_c

.Ldg_done:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp)
    addi    sp, sp, 48
    ret

/* i32 _cv_text_col(CvCtx *ctx=a0, i32 x=a1, i32 y=a2, const char *s=a3, u32 col=a4) -> end_x */
_cv_text_col:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    beqz    s3, .Ltc_done
    lbu     s5, CV_SCALE(s0); bnez s5, 1f; li s5, 1
1:  lhu     s6, CV_XMAX(s0)
.Ltc_lp:
    mv      a0, s3; call _cv_next_glyph
    beqz    a1, .Ltc_done
    mv      s3, a0
    addi    t0, a2, -1; mul t0, t0, s5; add t0, t0, s1
    bgtu    t0, s6, .Ltc_done
    mul     s7, a2, s5
    mv      a3, a1; mv a0, s0; mv a1, s1; mv a2, s2; mv a4, s4
    call    _cv_draw_glyph
    add     s1, s1, s7
    j       .Ltc_lp
.Ltc_done:
    mv      a0, s1
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp)
    addi    sp, sp, 48
    ret

_cv_text_fg:
    lhu     a4, CV_FG(a0)
    j       _cv_text_col

/* _cv_right_col(ctx=a0, right_x=a1, y=a2, s=a3, col=a4) */
_cv_right_col:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp); sw s5, 4(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    mv      a0, s3; lbu a1, CV_SCALE(s0); call _cv_utf8_width
    sub     a1, s1, a0
    bgez    a1, 1f; li a1, 0
1:  lhu     s5, CV_XMAX(s0)
    sh      s1, CV_XMAX(s0)
    mv      a0, s0; mv a2, s2; mv a3, s3; mv a4, s4
    call    _cv_text_col
    sh      s5, CV_XMAX(s0)
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp)
    addi    sp, sp, 32
    ret

/* _cv_center_col(ctx=a0, cx=a1, y=a2, s=a3, col=a4) */
_cv_center_col:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    mv      a0, s3; lbu a1, CV_SCALE(s0); call _cv_utf8_width
    srli    a0, a0, 1
    sub     a1, s1, a0
    bgez    a1, 1f; li a1, 0
1:  mv      a0, s0; mv a2, s2; mv a3, s3; mv a4, s4
    call    _cv_text_col
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp)
    addi    sp, sp, 32
    ret

/* _cv_kv_row(ctx=a0, x0=a1, x1=a2, y=a3, lbl=a4, val=a5) */
_cv_kv_row:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp); sw s5, 4(sp); sw s6, 0(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5

    mv      a0, s0; mv a1, s2; mv a2, s3; mv a3, s5; lhu a4, CV_FG(s0)
    call    _cv_right_col

    mv      a0, s5; lbu a1, CV_SCALE(s0); call _cv_utf8_width
    sub     t0, s2, a0; addi t0, t0, -4
    bge     t0, s1, 1f; mv t0, s1
1:  lhu     s6, CV_XMAX(s0)
    sh      t0, CV_XMAX(s0)
    mv      a0, s0; mv a1, s1; mv a2, s3; mv a3, s4; lhu a4, CV_DIM(s0)
    call    _cv_text_col
    sh      s6, CV_XMAX(s0)

    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp); lw s5, 4(sp); lw s6, 0(sp)
    addi    sp, sp, 32
    ret

/* _cv_draw_wrapped(ctx=a0, x=a1, y=a2, max_w=a3, step_and_lines=a4, text=a5) -> lines */
_cv_draw_wrapped:
    addi    sp, sp, -160
    sw      ra, 156(sp); sw s0, 152(sp); sw s1, 148(sp); sw s2, 144(sp); sw s3, 140(sp)
    sw      s4, 136(sp); sw s5, 132(sp); sw s6, 128(sp); sw s7, 124(sp)
    /* [sp+0..99] line buf, [sp+100] fit_ptr, [sp+104] last_space, [sp+108] line_idx, [sp+112] max_lines, [sp+116] next_start */
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    slli    s4, a4, 16; srli s4, s4, 16 /* line_step */
    srli    t0, a4, 16; sw t0, 112(sp)  /* max_lines */
    mv      s5, a5                      /* text */
    sw      zero, 108(sp)
    beqz    s5, .Ldw_done

.Ldw_line_lp:
    lw      t0, 108(sp); lw t1, 112(sp)
    bgeu    t0, t1, .Ldw_done
1:  lbu     t0, 0(s5)
    li      t1, ' '; beq t0, t1, 2f
    li      t1, '\r'; bne t0, t1, 3f
2:  addi    s5, s5, 1; j 1b
3:  beqz    t0, .Ldw_done
    li      t1, '\n'; bne t0, t1, 4f
    addi    s5, s5, 1; add s2, s2, s4
    lw      t0, 108(sp); addi t0, t0, 1; sw t0, 108(sp)
    j       .Ldw_line_lp
4:  mv      s6, s5                      /* scan_p */
    li      s7, 0                       /* cur_w */
    sw      zero, 104(sp)               /* last_space */
    sw      s5, 100(sp)                 /* fit_ptr */

.Ldw_scan:
    lbu     t0, 0(s6)
    bnez    t0, 5f
    mv      a1, s6; sw s6, 116(sp); j .Ldw_emit
5:  li      t1, '\n'; bne t0, t1, 6f
    mv      a1, s6; addi t0, s6, 1; sw t0, 116(sp); j .Ldw_emit
6:  li      t1, ' '; bne t0, t1, 7f
    sw      s6, 104(sp)
7:  mv      a0, s6; call _cv_next_glyph
    lbu     t3, CV_SCALE(s0); bnez t3, 8f; li t3, 1
8:  addi    t1, a2, -1; mul t1, t1, t3; add t1, t1, s7
    bgt     t1, s3, .Ldw_wrap
    mul     t2, a2, t3; add s7, s7, t2
    sw      a0, 100(sp); mv s6, a0
    j       .Ldw_scan

.Ldw_wrap:
    lw      t1, 108(sp); addi t1, t1, 1; lw t2, 112(sp)
    bgeu    t1, t2, .Ldw_hard
    lw      a1, 104(sp)
    beqz    a1, .Ldw_hard
    addi    t2, a1, 1; sw t2, 116(sp)
    j       .Ldw_emit
.Ldw_hard:
    lw      a1, 100(sp)
    bne     a1, s5, 9f; mv a1, a0
9:  sw      a1, 116(sp)

.Ldw_emit:
    sub     t2, a1, s5
    li      t3, 96; bleu t2, t3, 10f; mv t2, t3
10: mv      t3, sp; li t0, 0
11: bgeu    t0, t2, 12f
    add     t4, s5, t0; lbu t4, 0(t4)
    add     t5, t3, t0; sb t4, 0(t5)
    addi    t0, t0, 1; j 11b
12: add     t5, t3, t0; sb zero, 0(t5)

    lhu     s6, CV_XMAX(s0)
    add     t0, s1, s3; lhu t1, CV_W(s0)
    ble     t0, t1, 13f; mv t0, t1
13: sh      t0, CV_XMAX(s0)
    mv      a0, s0; mv a1, s1; mv a2, s2; mv a3, sp
    call    _cv_text_fg
    sh      s6, CV_XMAX(s0)

    add     s2, s2, s4
    lw      s5, 116(sp)
    lw      t0, 108(sp); addi t0, t0, 1; sw t0, 108(sp)
    j       .Ldw_line_lp

.Ldw_done:
    lw      a0, 108(sp)
    lw      ra, 156(sp); lw s0, 152(sp); lw s1, 148(sp); lw s2, 144(sp); lw s3, 140(sp)
    lw      s4, 136(sp); lw s5, 132(sp); lw s6, 128(sp); lw s7, 124(sp)
    addi    sp, sp, 160
    ret
