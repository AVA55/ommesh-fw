/* ----------------------------------------------------------------------------
 * Low-level clipped pixel & horizontal span rasterizer
 * ---------------------------------------------------------------------------- */

/* void _cv_hline(CvCtx *ctx=r0, i32 x0=r1, i32 x1_excl=r2, i32 y=r3, u32 col=sp[0]) */
    .type _cv_hline, %function
    .thumb_func
_cv_hline:
    push    {r4-r7, lr}             /* 20B -> col at [sp, #20] */
    cmp     r3, #0; blt .Lhl_out
    ldrh    r4, [r0, #CV_BY0]
    cmp     r3, r4; blt .Lhl_out
    ldrh    r5, [r0, #CV_BY1]
    cmp     r3, r5; bge .Lhl_out

    cmp     r1, #0; it lt; movlt r1, #0
    ldrh    r5, [r0, #CV_W]
    cmp     r2, r5; it gt; movgt r2, r5
    cmp     r1, r2; bge .Lhl_out

    ldr     r6, [sp, #20]           /* col16 */
    ldrb    r5, [r0, #CV_MODE]
    ldr     r7, [r0, #CV_BUF]
    cmp     r5, #0
    beq     .Lhl_oled
    cmp     r5, #3
    bhs     .Lhl_epd

    /* Mode 1 & 2: RGB565 Big-Endian (2 bytes/px) */
    subs    r3, r3, r4              /* local_y = y - band_y0 */
    ldrh    r4, [r0, #CV_STRIDE]
    mla     r7, r3, r4, r7
    rev16   r6, r6
    add     r4, r7, r1, lsl #1
    subs    r5, r2, r1
1:
    strh    r6, [r4], #2
    subs    r5, r5, #1
    bne     1b
    pop     {r4-r7, pc}

.Lhl_oled:
    /* Mode 0: SSD1306 128x64 vertical pages: fb[(y>>3)*128 + x], bit (y&7) */
    lsrs    r4, r3, #3
    add     r7, r7, r4, lsl #7
    and     r3, r3, #7
    movs    r4, #1
    lsl     r4, r4, r3
    cmp     r6, #0
    beq     3f
2:
    ldrb    r5, [r7, r1]
    orr     r5, r5, r4
    strb    r5, [r7, r1]
    adds    r1, r1, #1
    cmp     r1, r2
    blo     2b
    pop     {r4-r7, pc}
3:
    ldrb    r5, [r7, r1]
    bic     r5, r5, r4
    strb    r5, [r7, r1]
    adds    r1, r1, #1
    cmp     r1, r2
    blo     3b
    pop     {r4-r7, pc}

.Lhl_epd:
    /* Mode 3 & 4: E-Paper row-major MSB-left; col!=0 => INK (0), col==0 => PAPER (1) */
    subs    r3, r3, r4
    ldrh    r4, [r0, #CV_STRIDE]
    mla     r7, r3, r4, r7
4:
    lsrs    r3, r1, #3
    and     r4, r1, #7
    movs    r5, #0x80
    lsr     r5, r5, r4
    ldrb    r4, [r7, r3]
    cmp     r6, #0
    ite     ne
    bicne   r4, r4, r5
    orreq   r4, r4, r5
    strb    r4, [r7, r3]
    adds    r1, r1, #1
    cmp     r1, r2
    blo     4b

.Lhl_out:
    pop     {r4-r7, pc}

/* void _cv_pset(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, u32 col=r3) */
    .type _cv_pset, %function
    .thumb_func
_cv_pset:
    push    {r3, lr}
    mov     r3, r2
    adds    r2, r1, #1
    bl      _cv_hline
    pop     {r3, pc}

/* void _cv_fill_rect(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, i32 w=r3, i32 h=[sp+0], u32 col=[sp+4]) */
    .type _cv_fill_rect, %function
    .thumb_func
_cv_fill_rect:
    push    {r4-r9, lr}             /* 28B */
    sub     sp, sp, #12             /* +12 = 40B; h=[sp,#40], col=[sp,#44] */
    ldr     r8, [sp, #40]           /* h */
    ldr     r9, [sp, #44]           /* col */
    cmp     r3, #0; ble .Lfr_done
    cmp     r8, #0; ble .Lfr_done
    mov     r4, r0                  /* ctx */
    mov     r5, r1                  /* x0 */
    adds    r6, r1, r3              /* x1 */
    mov     r7, r2                  /* cur_y */
    adds    r8, r2, r8              /* y1 */
    ldrh    r0, [r4, #CV_BY0]
    cmp     r7, r0; it lt; movlt r7, r0
    ldrh    r0, [r4, #CV_BY1]
    cmp     r8, r0; it gt; movgt r8, r0
    str     r9, [sp, #0]
1:
    cmp     r7, r8; bge .Lfr_done
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r7
    bl      _cv_hline
    adds    r7, r7, #1
    b       1b
.Lfr_done:
    add     sp, sp, #12
    pop     {r4-r9, pc}

/* void _cv_round_fill(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, i32 w=r3, i32 h=[sp+0], u32 col=[sp+4]) */
    .type _cv_round_fill, %function
    .thumb_func
_cv_round_fill:
    push    {r4-r9, lr}
    sub     sp, sp, #12
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldr     r8, [sp, #40]           /* h */
    ldr     r9, [sp, #44]           /* col */
    cmp     r7, #4; blt .Lrf_plain
    cmp     r8, #4; blt .Lrf_plain

    movs    r0, #0
.Lrf_lp:
    cmp     r0, r8; bge .Lrf_done
    movs    r1, #0
    cmp     r0, #0; beq .Lrf_in1
    subs    r2, r8, #1
    cmp     r0, r2; beq .Lrf_in1
    cmp     r8, #16; blt .Lrf_draw
    cmp     r0, #1; beq .Lrf_in2
    subs    r2, r8, #2
    cmp     r0, r2; bne .Lrf_draw
.Lrf_in2:
    movs    r1, #1
    b       .Lrf_draw
.Lrf_in1:
    movs    r1, #1
    cmp     r8, #16
    it      ge
    movge   r1, #2
.Lrf_draw:
    str     r0, [sp, #4]
    str     r9, [sp, #0]
    adds    r3, r6, r0
    add     r2, r5, r7
    subs    r2, r2, r1
    adds    r1, r5, r1
    mov     r0, r4
    bl      _cv_hline
    ldr     r0, [sp, #4]
    adds    r0, r0, #1
    b       .Lrf_lp

.Lrf_plain:
    str     r8, [sp, #0]
    str     r9, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      _cv_fill_rect
.Lrf_done:
    add     sp, sp, #12
    pop     {r4-r9, pc}

/* void _cv_stroke_round(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, i32 w=r3, i32 h=[sp+0], u32 col=[sp+4]) */
    .type _cv_stroke_round, %function
    .thumb_func
_cv_stroke_round:
    push    {r4-r9, lr}
    sub     sp, sp, #12
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldr     r8, [sp, #40]           /* h */
    ldr     r9, [sp, #44]           /* col */
    cmp     r7, #3; blt .Lsr_done
    cmp     r8, #3; blt .Lsr_done

    str     r9, [sp, #0]
    adds    r1, r5, #1
    add     r2, r5, r7
    subs    r2, r2, #1
    mov     r3, r6
    mov     r0, r4
    bl      _cv_hline

    str     r9, [sp, #0]
    adds    r1, r5, #1
    add     r2, r5, r7
    subs    r2, r2, #1
    add     r3, r6, r8
    subs    r3, r3, #1
    mov     r0, r4
    bl      _cv_hline

    subs    r0, r8, #2
    str     r0, [sp, #0]
    str     r9, [sp, #4]
    mov     r0, r4
    mov     r1, r5
    adds    r2, r6, #1
    movs    r3, #1
    bl      _cv_fill_rect

    subs    r0, r8, #2
    str     r0, [sp, #0]
    str     r9, [sp, #4]
    mov     r0, r4
    add     r1, r5, r7
    subs    r1, r1, #1
    adds    r2, r6, #1
    movs    r3, #1
    bl      _cv_fill_rect
.Lsr_done:
    add     sp, sp, #12
    pop     {r4-r9, pc}

/* ----------------------------------------------------------------------------
 * Typography Engine: UTF-8 (ASCII + Upper/Lower Cyrillic + Middle Dot + Emoji)
 * with Scale2x diagonal smoothing at 2x/3x and proportional punctuation!
 * ---------------------------------------------------------------------------- */

/* Decode one UTF-8 codepoint from *str_ptr (r0):
 * Returns: r0 = next_str_ptr, r1 = glyph5_ptr, r2 = base_adv_1x (4 or 6) */
    .type _cv_next_glyph, %function
    .thumb_func
_cv_next_glyph:
    ldrb    r1, [r0], #1
    cmp     r1, #0
    bne     1f
    subs    r0, r0, #1
    movs    r1, #0
    movs    r2, #0
    bx      lr
1:
    cmp     r1, #0xD0; beq .Lng_d0
    cmp     r1, #0xD1; beq .Lng_d1
    cmp     r1, #0xC2; beq .Lng_c2
    cmp     r1, #0xE2; beq .Lng_e2
    cmp     r1, #0xF0; blo .Lng_chk_e0
    cmp     r1, #0xF7; bhi .Lng_unk
    movs    r3, #3
2:  ldrb    r2, [r0]
    and     r2, r2, #0xC0
    cmp     r2, #0x80; bne 3f
    adds    r0, r0, #1
    subs    r3, r3, #1; bne 2b
3:  ldr     r1, =.Lglyph_flame_5x7
    movs    r2, #6
    bx      lr

.Lng_c2:
    ldrb    r2, [r0]
    cmp     r2, #0; beq .Lng_unk
    adds    r0, r0, #1
    cmp     r2, #0xB7; bne .Lng_unk
    ldr     r1, =.Lglyph_middot_5x7
    movs    r2, #4
    bx      lr

.Lng_e2:
    movs    r3, #2
4:  ldrb    r2, [r0]
    and     r2, r2, #0xC0
    cmp     r2, #0x80; bne 5f
    adds    r0, r0, #1
    subs    r3, r3, #1; bne 4b
5:  ldr     r1, =.Lglyph_middot_5x7
    movs    r2, #4
    bx      lr

.Lng_chk_e0:
    cmp     r1, #0xE0; blo .Lng_ascii
    cmp     r1, #0xEF; bhi .Lng_unk
    movs    r3, #2
6:  ldrb    r2, [r0]
    and     r2, r2, #0xC0
    cmp     r2, #0x80; bne .Lng_unk
    adds    r0, r0, #1
    subs    r3, r3, #1; bne 6b
    b       .Lng_unk

.Lng_ascii:
    cmp     r1, #0x20; blo .Lng_unk
    cmp     r1, #0x7E; bhi .Lng_unk
    movs    r2, #6
    cmp     r1, #' '; it eq; moveq r2, #4
    cmp     r1, #'.'; it eq; moveq r2, #4
    cmp     r1, #':'; it eq; moveq r2, #4
    cmp     r1, #'!'; it eq; moveq r2, #4
    cmp     r1, #','; it eq; moveq r2, #4
    subs    r1, r1, #0x20
    ldr     r3, =.Lfont_ascii_5x7
    add     r3, r3, r1, lsl #2
    add     r1, r3, r1
    bx      lr

.Lng_d0:
    ldrb    r2, [r0]
    cmp     r2, #0; beq .Lng_unk
    adds    r0, r0, #1
    cmp     r2, #0x81
    bne     7f
    movs    r2, #32                 /* Ё */
    b       .Lng_cyr_up
7:  cmp     r2, #0x90; blo .Lng_unk
    cmp     r2, #0xAF; bhi 8f
    subs    r2, r2, #0x90           /* А..Я -> 0..31 */
    b       .Lng_cyr_up
8:  cmp     r2, #0xB0; blo .Lng_unk
    cmp     r2, #0xBF; bhi .Lng_unk
    subs    r2, r2, #0xB0           /* а..п -> 0..15 */
    b       .Lng_cyr_lo

.Lng_d1:
    ldrb    r2, [r0]
    cmp     r2, #0; beq .Lng_unk
    adds    r0, r0, #1
    cmp     r2, #0x91
    bne     9f
    movs    r2, #32                 /* ё */
    b       .Lng_cyr_lo
9:  cmp     r2, #0x80; blo .Lng_unk
    cmp     r2, #0x8F; bhi .Lng_unk
    subs    r2, r2, #0x80
    adds    r2, r2, #16             /* р..я -> 16..31 */
    b       .Lng_cyr_lo

.Lng_cyr_up:
    ldr     r3, =.Lfont_cyr_5x7
    add     r3, r3, r2, lsl #2
    add     r1, r3, r2
    movs    r2, #6
    bx      lr

.Lng_cyr_lo:
    ldr     r3, =.Lfont_cyr_lo_5x7
    add     r3, r3, r2, lsl #2
    add     r1, r3, r2
    movs    r2, #6
    bx      lr

.Lng_unk:
    ldr     r1, =(.Lfont_ascii_5x7 + 31 * 5)
    movs    r2, #6
    bx      lr
    .ltorg

/* u32 _cv_utf8_width(const char *s=r0, u32 scale=r1) -> pixel width */
    .type _cv_utf8_width, %function
    .thumb_func
_cv_utf8_width:
    push    {r4-r6, lr}
    mov     r4, r1
    movs    r5, #0
    movs    r6, #0
    cmp     r0, #0; beq 2f
1:
    bl      _cv_next_glyph
    cmp     r1, #0; beq 2f
    adds    r5, r5, r2
    adds    r6, r6, #1
    b       1b
2:
    cmp     r6, #0
    it      hi
    subhi   r5, r5, #1
    mul     r0, r5, r4
    pop     {r4-r6, pc}

/* Helper: test bit (col=r1, row=r2) in glyph5_ptr (r0) -> r0 = 0 or 1 */
    .type _gl_bit, %function
    .thumb_func
_gl_bit:
    cmp     r1, #0; blt 1f
    cmp     r1, #5; bge 1f
    cmp     r2, #0; blt 1f
    cmp     r2, #7; bge 1f
    ldrb    r3, [r0, r1]
    lsrs    r3, r3, r2
    and     r0, r3, #1
    bx      lr
1:
    movs    r0, #0
    bx      lr

/* void _cv_draw_glyph(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, const u8 *glyph5=r3, u32 col=[sp+0]) */
    .type _cv_draw_glyph, %function
    .thumb_func
_cv_draw_glyph:
    push    {r4-r11, lr}            /* 36B */
    sub     sp, sp, #12             /* +12 = 48B; col at [sp, #48] */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldr     r8, [sp, #48]
    ldrb    r9, [r4, #CV_SCALE]
    cmp     r9, #0; it eq; moveq r9, #1

    movs    r0, #7
    mla     r0, r0, r9, r6
    ldrh    r1, [r4, #CV_BY0]
    cmp     r0, r1; ble .Ldg_done
    ldrh    r1, [r4, #CV_BY1]
    cmp     r6, r1; bge .Ldg_done

    cmp     r9, #1
    bne     .Ldg_scaled

    movs    r10, #0
1:
    ldrb    r11, [r7, r10]
    cmp     r11, #0; beq 4f
    movs    r0, #0
2:
    lsrs    r1, r11, r0
    tst     r1, #1; beq 3f
    str     r0, [sp, #0]
    add     r1, r5, r10
    add     r2, r6, r0
    mov     r0, r4
    mov     r3, r8
    bl      _cv_pset
    ldr     r0, [sp, #0]
3:
    adds    r0, r0, #1
    cmp     r0, #7; blo 2b
4:
    adds    r10, r10, #1
    cmp     r10, #5; blo 1b
    b       .Ldg_done

.Ldg_scaled:
    movs    r10, #0
.Ldg_sc_col:
    movs    r11, #0
.Ldg_sc_row:
    mov     r0, r7; mov r1, r10; mov r2, r11
    bl      _gl_bit
    cmp     r0, #0
    beq     .Ldg_sc_smooth

    str     r9, [sp, #0]
    str     r8, [sp, #4]
    mov     r0, r4
    mla     r1, r10, r9, r5
    mla     r2, r11, r9, r6
    mov     r3, r9
    bl      _cv_fill_rect
    b       .Ldg_sc_next

.Ldg_sc_smooth:
    mov     r0, r7; sub r1, r10, #1; mov r2, r11; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_tr
    mov     r0, r7; mov r1, r10; sub r2, r11, #1; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_tr
    mov     r0, r7; sub r1, r10, #1; sub r2, r11, #1; bl _gl_bit
    cmp     r0, #0; bne .Ldg_chk_tr
    mov     r0, r4; mla r1, r10, r9, r5; mla r2, r11, r9, r6; mov r3, r8
    bl      _cv_pset

.Ldg_chk_tr:
    mov     r0, r7; add r1, r10, #1; mov r2, r11; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_bl
    mov     r0, r7; mov r1, r10; sub r2, r11, #1; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_bl
    mov     r0, r7; add r1, r10, #1; sub r2, r11, #1; bl _gl_bit
    cmp     r0, #0; bne .Ldg_chk_bl
    mov     r0, r4; mla r1, r10, r9, r5; add r1, r1, r9; subs r1, r1, #1
    mla     r2, r11, r9, r6; mov r3, r8
    bl      _cv_pset

.Ldg_chk_bl:
    mov     r0, r7; sub r1, r10, #1; mov r2, r11; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_br
    mov     r0, r7; mov r1, r10; add r2, r11, #1; bl _gl_bit
    cmp     r0, #0; beq .Ldg_chk_br
    mov     r0, r7; sub r1, r10, #1; add r2, r11, #1; bl _gl_bit
    cmp     r0, #0; bne .Ldg_chk_br
    mov     r0, r4; mla r1, r10, r9, r5
    mla     r2, r11, r9, r6; add r2, r2, r9; subs r2, r2, #1; mov r3, r8
    bl      _cv_pset

.Ldg_chk_br:
    mov     r0, r7; add r1, r10, #1; mov r2, r11; bl _gl_bit
    cmp     r0, #0; beq .Ldg_sc_next
    mov     r0, r7; mov r1, r10; add r2, r11, #1; bl _gl_bit
    cmp     r0, #0; beq .Ldg_sc_next
    mov     r0, r7; add r1, r10, #1; add r2, r11, #1; bl _gl_bit
    cmp     r0, #0; bne .Ldg_sc_next
    mov     r0, r4; mla r1, r10, r9, r5; add r1, r1, r9; subs r1, r1, #1
    mla     r2, r11, r9, r6; add r2, r2, r9; subs r2, r2, #1; mov r3, r8
    bl      _cv_pset

.Ldg_sc_next:
    adds    r11, r11, #1
    cmp     r11, #7; blo .Ldg_sc_row
    adds    r10, r10, #1
    cmp     r10, #5; blo .Ldg_sc_col

.Ldg_done:
    add     sp, sp, #12
    pop     {r4-r11, pc}

/* i32 _cv_text_col(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, const char *s=r3, u32 col=[sp+0]) -> end_x */
    .type _cv_text_col, %function
    .thumb_func
_cv_text_col:
    push    {r4-r10, lr}            /* 32B */
    sub     sp, sp, #16             /* +16 = 48B; col at [sp, #48] */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldr     r8, [sp, #48]
    cmp     r7, #0; beq .Ltc_done
    ldrb    r9, [r4, #CV_SCALE]
    cmp     r9, #0; it eq; moveq r9, #1
    ldrh    r10, [r4, #CV_XMAX]
.Ltc_lp:
    mov     r0, r7
    bl      _cv_next_glyph
    cmp     r1, #0; beq .Ltc_done
    mov     r7, r0
    subs    r0, r2, #1
    mla     r0, r0, r9, r5
    cmp     r0, r10; bhi .Ltc_done
    mul     r2, r2, r9
    str     r2, [sp, #8]
    str     r8, [sp, #0]
    mov     r3, r1
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    bl      _cv_draw_glyph
    ldr     r2, [sp, #8]
    adds    r5, r5, r2
    b       .Ltc_lp
.Ltc_done:
    mov     r0, r5
    add     sp, sp, #16
    pop     {r4-r10, pc}

    .type _cv_text_fg, %function
    .thumb_func
_cv_text_fg:
    push    {r4, lr}
    sub     sp, sp, #8
    ldrh    r4, [r0, #CV_FG]
    str     r4, [sp, #0]
    bl      _cv_text_col
    add     sp, sp, #8
    pop     {r4, pc}

    .type _cv_right_col, %function
    .thumb_func
_cv_right_col:
    push    {r4-r7, lr}
    sub     sp, sp, #12
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    ldrb    r1, [r4, #CV_SCALE]
    mov     r0, r7
    bl      _cv_utf8_width
    subs    r1, r5, r0
    cmp     r1, #0; it lt; movlt r1, #0
    ldrh    r2, [r4, #CV_XMAX]
    strh    r5, [r4, #CV_XMAX]
    str     r2, [sp, #4]
    ldr     r0, [sp, #32]
    str     r0, [sp, #0]
    mov     r0, r4
    mov     r2, r6
    mov     r3, r7
    bl      _cv_text_col
    ldr     r2, [sp, #4]
    strh    r2, [r4, #CV_XMAX]
    add     sp, sp, #12
    pop     {r4-r7, pc}

    .type _cv_center_col, %function
    .thumb_func
_cv_center_col:
    push    {r4-r7, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldrb    r1, [r4, #CV_SCALE]
    mov     r0, r7
    bl      _cv_utf8_width
    lsrs    r0, r0, #1
    subs    r1, r5, r0
    cmp     r1, #0; it lt; movlt r1, #0
    ldr     r0, [sp, #32]
    str     r0, [sp, #0]
    mov     r0, r4; mov r2, r6; mov r3, r7
    bl      _cv_text_col
    add     sp, sp, #12
    pop     {r4-r7, pc}

/* void _cv_kv_row(CvCtx *ctx=r0, i32 x0=r1, i32 x1=r2, i32 y=r3, const char *lbl=[sp+0], const char *val=[sp+4]) */
    .type _cv_kv_row, %function
    .thumb_func
_cv_kv_row:
    push    {r4-r9, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldr     r8, [sp, #40]
    ldr     r9, [sp, #44]

    ldrh    r0, [r4, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r4; mov r1, r6; mov r2, r7; mov r3, r9
    bl      _cv_right_col

    ldrb    r1, [r4, #CV_SCALE]
    mov     r0, r9
    bl      _cv_utf8_width
    subs    r0, r6, r0
    subs    r0, r0, #4
    cmp     r0, r5; it lt; movlt r0, r5
    ldrh    r1, [r4, #CV_XMAX]
    str     r1, [sp, #4]
    strh    r0, [r4, #CV_XMAX]

    ldrh    r0, [r4, #CV_DIM]
    str     r0, [sp, #0]
    mov     r0, r4; mov r1, r5; mov r2, r7; mov r3, r8
    bl      _cv_text_col

    ldr     r1, [sp, #4]
    strh    r1, [r4, #CV_XMAX]
    add     sp, sp, #12
    pop     {r4-r9, pc}

/* u32 _cv_draw_wrapped(CvCtx *ctx=r0, i32 x=r1, i32 y=r2, i32 max_w=r3,
 *                      u32 step_and_lines=[sp+0], const char *text=[sp+4])
 * step_and_lines = line_step | (max_lines << 16). UTF-8 safe pixel word-wrap! */
    .type _cv_draw_wrapped, %function
    .thumb_func
_cv_draw_wrapped:
    push    {r4-r11, lr}            /* 36B */
    sub     sp, sp, #124            /* +124 = 160B (8B aligned)
                                     * [sp+0..7]: call args / fit_ptr [4]
                                     * [sp+8]:    last_space_ptr
                                     * [sp+12]:   line_idx
                                     * [sp+16]:   max_lines
                                     * [sp+20]:   next_start
                                     * [sp+24..123]: 100B UTF-8 line buffer */
    mov     r4, r0                  /* ctx */
    mov     r5, r1                  /* x */
    mov     r6, r2                  /* y */
    mov     r7, r3                  /* max_w */
    ldr     r0, [sp, #160]          /* step_and_lines */
    uxth    r8, r0                  /* line_step */
    lsrs    r0, r0, #16
    str     r0, [sp, #16]           /* max_lines */
    ldr     r9, [sp, #164]          /* text */
    movs    r0, #0
    str     r0, [sp, #12]           /* line_idx = 0 */
    cmp     r9, #0; beq .Ldw_done

.Ldw_line_lp:
    ldr     r0, [sp, #12]
    ldr     r1, [sp, #16]
    cmp     r0, r1; bhs .Ldw_done

    /* Skip leading spaces / CR */
1:  ldrb    r0, [r9]
    cmp     r0, #' '; beq 2f
    cmp     r0, #'\r'; bne 3f
2:  adds    r9, r9, #1; b 1b
3:  cmp     r0, #0; beq .Ldw_done
    cmp     r0, #'\n'
    bne     4f
    adds    r9, r9, #1
    adds    r6, r6, r8
    ldr     r0, [sp, #12]; adds r0, r0, #1; str r0, [sp, #12]
    b       .Ldw_line_lp
4:
    mov     r10, r9                 /* scan_p */
    movs    r11, #0                 /* cur_w */
    str     r11, [sp, #8]           /* last_space_ptr = 0 */
    str     r9, [sp, #4]            /* fit_ptr = text */

.Ldw_scan:
    ldrb    r0, [r10]
    cmp     r0, #0
    bne     5f
    mov     r1, r10                 /* end_p */
    str     r10, [sp, #20]          /* next_start */
    b       .Ldw_emit
5:  cmp     r0, #'\n'
    bne     6f
    mov     r1, r10
    adds    r0, r10, #1
    str     r0, [sp, #20]
    b       .Ldw_emit
6:  cmp     r0, #' '
    it      eq
    streq   r10, [sp, #8]

    mov     r0, r10
    bl      _cv_next_glyph          /* r0 = next_p, r2 = adv_1x */
    ldrb    r3, [r4, #CV_SCALE]
    cmp     r3, #0; it eq; moveq r3, #1
    subs    r1, r2, #1
    mla     r1, r1, r3, r11         /* right_edge */
    cmp     r1, r7
    bgt     .Ldw_wrap
    mla     r11, r2, r3, r11
    str     r0, [sp, #4]            /* fit_ptr = next_p */
    mov     r10, r0
    b       .Ldw_scan

.Ldw_wrap:
    /* Prefer breaking at last_space_ptr if another line remains */
    ldr     r1, [sp, #12]
    adds    r1, r1, #1
    ldr     r2, [sp, #16]
    cmp     r1, r2
    bhs     .Ldw_hard
    ldr     r1, [sp, #8]            /* last_space_ptr */
    cmp     r1, #0
    beq     .Ldw_hard
    adds    r2, r1, #1
    str     r2, [sp, #20]
    b       .Ldw_emit

.Ldw_hard:
    ldr     r1, [sp, #4]            /* fit_ptr */
    cmp     r1, r9
    it      eq
    moveq   r1, r0                  /* ensure >=1 codepoint progress */
    str     r1, [sp, #20]

.Ldw_emit:
    /* Copy [r9 .. r1) into [sp+24..123] (max 96 bytes) */
    subs    r2, r1, r9
    cmp     r2, #96; it hi; movhi r2, #96
    add     r3, sp, #24
    movs    r0, #0
7:  cmp     r0, r2; bhs 8f
    ldrb    r12, [r9, r0]
    strb    r12, [r3, r0]
    adds    r0, r0, #1
    b       7b
8:  movs    r12, #0
    strb    r12, [r3, r0]

    ldrh    r10, [r4, #CV_XMAX]
    adds    r0, r5, r7
    ldrh    r1, [r4, #CV_W]
    cmp     r0, r1; it gt; movgt r0, r1
    strh    r0, [r4, #CV_XMAX]
    mov     r0, r4; mov r1, r5; mov r2, r6; add r3, sp, #24
    bl      _cv_text_fg
    strh    r10, [r4, #CV_XMAX]

    adds    r6, r6, r8
    ldr     r9, [sp, #20]
    ldr     r0, [sp, #12]; adds r0, r0, #1; str r0, [sp, #12]
    b       .Ldw_line_lp

.Ldw_done:
    ldr     r0, [sp, #12]
    add     sp, sp, #124
    pop     {r4-r11, pc}
    .ltorg
