/* ============================================================================
 * UI Screen: Home Screen (Clock & Unread Counter — Companion Page 0)
 * Inherited from mc_ui_render_surface (arch/xtensa/proto/ui/ui_render.inc):
 *   a2=ui, a3=node, a4=now_ms, a5=&CvCtx(sp+0), a6=page, a7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_cp0:
    movi    a8, g_comp_ui_show_clock
    beqz    a8, .Loled_cp0_nc
    l8ui    a8, a8, 0
    beqz    a8, .Loled_cp0_nc

    addi    a10, sp, 32
    mov     a11, a3
    call8   _ui_fmt_home_clock
    l32i    a8, sp, 156                 /* unread (0..9999) */
    bnez    a8, .Loled_cp0_cm

    /* No unread messages: draw larger 4x clock centered in body */
    movi    a8, 4
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    movi    a11, 64
    movi    a12, 24
    addi    a13, sp, 32
    movi    a14, 1
    call8   _cv_center_col
    movi    a8, 1
    s8i     a8, a5, CV_SCALE
    j       .Loled_dots

.Loled_cp0_cm:
    movi    a8, 2
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    movi    a11, 64
    movi    a12, 19
    addi    a13, sp, 32
    movi    a14, 1
    call8   _cv_center_col
    movi    a8, 1
    s8i     a8, a5, CV_SCALE

    addi    a10, sp, 80
    l32i    a11, sp, 156
    call8   _fmt_u32_p
    addi    a10, sp, 80
    movi    a11, 2
    call8   _cv_utf8_width
    addi    a10, a10, 26                /* env_w(20) + gap(6) + num_w */
    movi    a8, 128
    sub     a8, a8, a10
    srli    a8, a8, 1                   /* x0 = (128 - total_w) >> 1 */
    s32i    a8, sp, 132

    mov     a10, a5
    mov     a11, a8
    movi    a12, 41
    movi    a13, 20
    movi    a14, 14
    l32i    a15, sp, 156
    call8   _cv_icon_env

    movi    a8, 2
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    l32i    a11, sp, 132
    addi    a11, a11, 26
    movi    a12, 41
    addi    a13, sp, 80
    call8   _cv_text_fg
    movi    a8, 1
    s8i     a8, a5, CV_SCALE
    j       .Loled_dots

.Loled_cp0_nc:
    addi    a10, sp, 32
    l32i    a11, sp, 156
    call8   _fmt_u32_p
    addi    a10, sp, 32
    movi    a11, 2
    call8   _cv_utf8_width
    addi    a10, a10, 32                /* env_w(24) + gap(8) + num_w */
    movi    a8, 128
    sub     a8, a8, a10
    srli    a8, a8, 1                   /* x0 = (128 - total_w) >> 1 */
    s32i    a8, sp, 132

    mov     a10, a5
    mov     a11, a8
    movi    a12, 27
    movi    a13, 24
    movi    a14, 16
    l32i    a15, sp, 156
    call8   _cv_icon_env

    movi    a8, 2
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    l32i    a11, sp, 132
    addi    a11, a11, 32
    movi    a12, 28
    addi    a13, sp, 32
    call8   _cv_text_fg
    movi    a8, 1
    s8i     a8, a5, CV_SCALE
    j       .Loled_dots

/* --- TFT 160x80 (RGB565) --- */
.Lt160_cp0:
    addi    a10, sp, 32
    mov     a11, a3
    call8   _ui_fmt_home_clock
    l32i    a8, sp, 156                 /* unread (0..9999) */
    bnez    a8, .Lt160_cp0_msg

    /* No unread messages: draw larger 5x clock centered in body (y=16..79) */
    movi    a8, 5
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    movi    a11, 80
    movi    a12, 30
    addi    a13, sp, 32
    l16ui   a14, a5, CV_FG
    call8   _cv_center_col
    movi    a8, 1
    s8i     a8, a5, CV_SCALE
    j       .Lt160_dots

.Lt160_cp0_msg:
    movi    a8, 3
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    movi    a11, 80
    movi    a12, 24
    addi    a13, sp, 32
    l16ui   a14, a5, CV_FG
    call8   _cv_center_col
    movi    a8, 1
    s8i     a8, a5, CV_SCALE

    addi    a10, sp, 80
    l32i    a11, sp, 156
    call8   _fmt_u32_p
    addi    a10, sp, 80
    movi    a11, 2
    call8   _cv_utf8_width
    addi    a10, a10, 29                /* env_w(22) + gap(7) + num_w */
    movi    a8, 160
    sub     a8, a8, a10
    srli    a8, a8, 1                   /* x0 = (160 - total_w) >> 1 */
    s32i    a8, sp, 132

    mov     a10, a5
    mov     a11, a8
    movi    a12, 54
    movi    a13, 22
    movi    a14, 15
    l32i    a15, sp, 156
    call8   _cv_icon_env

    movi    a8, 2
    s8i     a8, a5, CV_SCALE
    mov     a10, a5
    l32i    a11, sp, 132
    addi    a11, a11, 29
    movi    a12, 55
    addi    a13, sp, 80
    l16ui   a14, a5, CV_ACC
    call8   _cv_text_col
    movi    a8, 1
    s8i     a8, a5, CV_SCALE
    j       .Lt160_dots

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_cp0:
    addi    a10, sp, 32
    mov     a11, a3
    call8   _ui_fmt_home_clock
    l32i    a10, sp, 156                /* unread (0..9999) */
    bnez    a10, .Llg_cp0_msg

    /* No unread messages: draw larger 6x clock centered in body (y=26..H-1) */
    movi    a10, 6
    s8i     a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W
    l16ui   a9, a5, CV_H
    mov     a10, a5
    srli    a11, a8, 1                  /* W >> 1 */
    addi    a12, a9, -16
    srli    a12, a12, 1                 /* (H - 16) >> 1 */
    addi    a13, sp, 32
    l16ui   a14, a5, CV_FG
    call8   _cv_center_col
    movi    a10, 1
    s8i     a10, a5, CV_SCALE
    j       .Llg_dots

.Llg_cp0_msg:
    l16ui   a9, a5, CV_H
    movi    a10, 170
    bgeu    a9, a10, .Llg_cp0_sq

    /* 240x135 TFT & 250x122 EPD: 4x clock centered top, [32x22 env + 3x count] centered bottom */
    addi    a9, a9, -40
    srli    a9, a9, 1                   /* y_clk = (H - 40) >> 1 */
    s32i    a9, sp, 136
    movi    a10, 4
    s8i     a10, a5, CV_SCALE
    l16ui   a8, a5, CV_W
    mov     a10, a5
    srli    a11, a8, 1
    mov     a12, a9
    addi    a13, sp, 32
    l16ui   a14, a5, CV_FG
    call8   _cv_center_col
    movi    a10, 1
    s8i     a10, a5, CV_SCALE

    addi    a10, sp, 80
    l32i    a11, sp, 156
    call8   _fmt_u32_p
    addi    a10, sp, 80
    movi    a11, 3
    call8   _cv_utf8_width
    addi    a10, a10, 42                /* env_w(32) + gap(10) + num_w */
    l16ui   a8, a5, CV_W
    sub     a8, a8, a10
    srli    a8, a8, 1                   /* x0 = (W - total_w) >> 1 */
    s32i    a8, sp, 132

    mov     a10, a5
    mov     a11, a8
    l32i    a12, sp, 136
    addi    a12, a12, 44
    movi    a13, 32
    movi    a14, 22
    l32i    a15, sp, 156
    call8   _cv_icon_env

    movi    a10, 3
    s8i     a10, a5, CV_SCALE
    mov     a10, a5
    l32i    a11, sp, 132
    addi    a11, a11, 42
    l32i    a12, sp, 136
    addi    a12, a12, 45
    addi    a13, sp, 80
    l16ui   a14, a5, CV_ACC
    call8   _cv_text_col
    movi    a10, 1
    s8i     a10, a5, CV_SCALE
    j       .Llg_dots

.Llg_cp0_sq:
    /* 200x200 Square EPD: 4x clock centered top, [36x24 env + 3x count] centered bottom */
    movi    a10, 4
    s8i     a10, a5, CV_SCALE
    mov     a10, a5
    movi    a11, 100
    movi    a12, 75
    addi    a13, sp, 32
    l16ui   a14, a5, CV_FG
    call8   _cv_center_col
    movi    a10, 1
    s8i     a10, a5, CV_SCALE

    addi    a10, sp, 80
    l32i    a11, sp, 156
    call8   _fmt_u32_p
    addi    a10, sp, 80
    movi    a11, 3
    call8   _cv_utf8_width
    addi    a10, a10, 46                /* env_w(36) + gap(10) + num_w */
    movi    a8, 200
    sub     a8, a8, a10
    srli    a8, a8, 1                   /* x0 = (200 - total_w) >> 1 */
    s32i    a8, sp, 132

    mov     a10, a5
    mov     a11, a8
    movi    a12, 127
    movi    a13, 36
    movi    a14, 24
    l32i    a15, sp, 156
    call8   _cv_icon_env

    movi    a10, 3
    s8i     a10, a5, CV_SCALE
    mov     a10, a5
    l32i    a11, sp, 132
    addi    a11, a11, 46
    movi    a12, 129
    addi    a13, sp, 80
    l16ui   a14, a5, CV_ACC
    call8   _cv_text_col
    movi    a10, 1
    s8i     a10, a5, CV_SCALE
    j       .Llg_dots
