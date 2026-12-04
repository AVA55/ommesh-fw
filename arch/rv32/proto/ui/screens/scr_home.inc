/* ============================================================================
 * UI Screen: Home Screen (Clock & Unread Counter — Companion Page 0)
 * Inherited from mc_ui_render_surface (arch/rv32/proto/ui/ui_render.inc):
 *   s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0), s6=page, s7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_cp0:
    la      t0, .Lw_show_clk
    lw      t0, 0(t0)
    beqz    t0, .Loled_cp0_nc
    lbu     t0, 0(t0)
    beqz    t0, .Loled_cp0_nc

    addi    a0, sp, 32
    mv      a1, s1
    call    _ui_fmt_home_clock
    lw      s9, 144(sp)                 /* unread (0..9999) */
    bnez    s9, .Loled_cp0_cm

    /* No unread messages: draw larger 4x clock centered in body */
    li      t0, 4
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    li      a1, 64
    li      a2, 24
    addi    a3, sp, 32
    li      a4, 1
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Loled_dots

.Loled_cp0_cm:
    li      t0, 2
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    li      a1, 64
    li      a2, 19
    addi    a3, sp, 32
    li      a4, 1
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)

    addi    a0, sp, 80
    mv      a1, s9
    call    _fmt_u32_p
    addi    a0, sp, 80
    li      a1, 2
    call    _cv_utf8_width
    addi    t0, a0, 26                  /* env_w(20) + gap(6) + num_w */
    li      t1, 128
    sub     s10, t1, t0
    srli    s10, s10, 1                 /* x0 = (128 - total_w) >> 1 */

    mv      a0, s5
    mv      a1, s10
    li      a2, 41
    li      a3, 20
    li      a4, 14
    mv      a5, s9
    call    _cv_icon_env

    li      t0, 2
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    addi    a1, s10, 26
    li      a2, 41
    addi    a3, sp, 80
    call    _cv_text_fg
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Loled_dots

.Loled_cp0_nc:
    lw      s9, 144(sp)                 /* unread (0..9999) */
    addi    a0, sp, 32
    mv      a1, s9
    call    _fmt_u32_p
    addi    a0, sp, 32
    li      a1, 2
    call    _cv_utf8_width
    addi    t0, a0, 32                  /* env_w(24) + gap(8) + num_w */
    li      t1, 128
    sub     s10, t1, t0
    srli    s10, s10, 1                 /* x0 = (128 - total_w) >> 1 */

    mv      a0, s5
    mv      a1, s10
    li      a2, 27
    li      a3, 24
    li      a4, 16
    mv      a5, s9
    call    _cv_icon_env

    li      t0, 2
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    addi    a1, s10, 32
    li      a2, 28
    addi    a3, sp, 32
    call    _cv_text_fg
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Loled_dots

/* --- TFT 160x80 (RGB565) --- */
.Lt160_cp0:
    addi    a0, sp, 32
    mv      a1, s1
    call    _ui_fmt_home_clock
    lw      s9, 144(sp)                 /* unread (0..9999) */
    bnez    s9, .Lt160_cp0_msg

    /* No unread messages: draw larger 5x clock centered in body (y=16..79) */
    li      t0, 5
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    li      a1, 80
    li      a2, 30
    addi    a3, sp, 32
    lhu     a4, CV_FG(s5)
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Lt160_dots

.Lt160_cp0_msg:
    li      t0, 3
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    li      a1, 80
    li      a2, 24
    addi    a3, sp, 32
    lhu     a4, CV_FG(s5)
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)

    addi    a0, sp, 80
    mv      a1, s9
    call    _fmt_u32_p
    addi    a0, sp, 80
    li      a1, 2
    call    _cv_utf8_width
    addi    t0, a0, 29                  /* env_w(22) + gap(7) + num_w */
    li      t1, 160
    sub     s10, t1, t0
    srli    s10, s10, 1                 /* x0 = (160 - total_w) >> 1 */

    mv      a0, s5
    mv      a1, s10
    li      a2, 54
    li      a3, 22
    li      a4, 15
    mv      a5, s9
    call    _cv_icon_env

    li      t0, 2
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    addi    a1, s10, 29
    li      a2, 55
    addi    a3, sp, 80
    lhu     a4, CV_ACC(s5)
    call    _cv_text_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Lt160_dots

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_cp0:
    addi    a0, sp, 32
    mv      a1, s1
    call    _ui_fmt_home_clock
    lw      s6, 144(sp)                 /* unread (0..9999) */
    bnez    s6, .Llg_cp0_msg

    /* No unread messages: draw larger 6x clock centered in body (y=26..H-1) */
    li      t0, 6
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    srli    a1, s9, 1                   /* W >> 1 */
    addi    a2, s10, -16
    srli    a2, a2, 1                   /* (H - 16) >> 1 */
    addi    a3, sp, 32
    lhu     a4, CV_FG(s5)
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Llg_dots

.Llg_cp0_msg:
    li      t0, 170
    bgeu    s10, t0, .Llg_cp0_sq

    /* 240x135 TFT & 250x122 EPD: 4x clock centered top, [32x22 env + 3x count] centered bottom */
    addi    s8, s10, -40
    srli    s8, s8, 1                   /* y_clk = (H - 40) >> 1 */
    li      t0, 4
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    srli    a1, s9, 1
    mv      a2, s8
    addi    a3, sp, 32
    lhu     a4, CV_FG(s5)
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)

    addi    a0, sp, 80
    mv      a1, s6
    call    _fmt_u32_p
    addi    a0, sp, 80
    li      a1, 3
    call    _cv_utf8_width
    addi    t0, a0, 42                  /* env_w(32) + gap(10) + num_w */
    sub     s7, s9, t0
    srli    s7, s7, 1                   /* x0 = (W - total_w) >> 1 */

    mv      a0, s5
    mv      a1, s7
    addi    a2, s8, 44
    li      a3, 32
    li      a4, 22
    mv      a5, s6
    call    _cv_icon_env

    li      t0, 3
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    addi    a1, s7, 42
    addi    a2, s8, 45
    addi    a3, sp, 80
    lhu     a4, CV_ACC(s5)
    call    _cv_text_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Llg_dots

.Llg_cp0_sq:
    /* 200x200 Square EPD: 4x clock centered top, [36x24 env + 3x count] centered bottom */
    li      t0, 4
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    li      a1, 100
    li      a2, 75
    addi    a3, sp, 32
    lhu     a4, CV_FG(s5)
    call    _cv_center_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)

    addi    a0, sp, 80
    mv      a1, s6
    call    _fmt_u32_p
    addi    a0, sp, 80
    li      a1, 3
    call    _cv_utf8_width
    addi    t0, a0, 46                  /* env_w(36) + gap(10) + num_w */
    li      t1, 200
    sub     s7, t1, t0
    srli    s7, s7, 1                   /* x0 = (200 - total_w) >> 1 */

    mv      a0, s5
    mv      a1, s7
    li      a2, 127
    li      a3, 36
    li      a4, 24
    mv      a5, s6
    call    _cv_icon_env

    li      t0, 3
    sb      t0, CV_SCALE(s5)
    mv      a0, s5
    addi    a1, s7, 46
    li      a2, 129
    addi    a3, sp, 80
    lhu     a4, CV_ACC(s5)
    call    _cv_text_col
    li      t0, 1
    sb      t0, CV_SCALE(s5)
    j       .Llg_dots
