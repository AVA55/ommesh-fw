/* ============================================================================
 * UI Screen: Home Screen (Clock & Unread Counter — Companion Page 0)
 * Inherited from mc_ui_render_surface (arch/arm/proto/ui/ui_render.inc):
 *   r4=ui, r5=node, r6=now_ms, r7=buf, r8=page, r9=&CvCtx(sp+16), r10=is_comp, r11=page_cnt
 *   sp+48..95=str_buf1(48B), sp+96..143=str_buf2(48B), sp+144=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_cp0:
    ldr     r0, =g_comp_ui_show_clock
    cmp     r0, #0
    beq     .Loled_cp0_noclk
    ldrb    r0, [r0]
    cmp     r0, #0
    beq     .Loled_cp0_noclk

    add     r0, sp, #48
    mov     r1, r5
    bl      _ui_fmt_home_clock
    ldr     r6, [sp, #156]          /* unread (0..9999) */
    cmp     r6, #0
    bne     .Loled_cp0_clk_msg

    /* No unread messages: draw larger 4x clock centered in body */
    movs    r0, #4
    strb    r0, [r9, #CV_SCALE]
    movs    r0, #1
    str     r0, [sp, #0]
    mov     r0, r9
    movs    r1, #64
    movs    r2, #24
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Loled_dots

.Loled_cp0_clk_msg:
    movs    r0, #2
    strb    r0, [r9, #CV_SCALE]
    movs    r0, #1
    str     r0, [sp, #0]
    mov     r0, r9
    movs    r1, #64
    movs    r2, #19
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]

    add     r0, sp, #96
    mov     r1, r6
    bl      _fmt_u32_p
    add     r0, sp, #96
    movs    r1, #2
    bl      _cv_utf8_width
    adds    r0, r0, #26             /* env_w(20) + gap(6) + num_w */
    rsb     r7, r0, #128
    lsrs    r7, r7, #1              /* x0 = (128 - total_w) >> 1 */

    movs    r1, #14
    str     r1, [sp, #0]
    str     r6, [sp, #4]
    mov     r0, r9
    mov     r1, r7
    movs    r2, #41
    movs    r3, #20
    bl      _cv_icon_env

    movs    r0, #2
    strb    r0, [r9, #CV_SCALE]
    mov     r0, r9
    adds    r1, r7, #26
    movs    r2, #41
    add     r3, sp, #96
    bl      _cv_text_fg
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Loled_dots

.Loled_cp0_noclk:
    ldr     r6, [sp, #156]          /* unread (0..9999) */
    add     r0, sp, #48
    mov     r1, r6
    bl      _fmt_u32_p
    add     r0, sp, #48
    movs    r1, #2
    bl      _cv_utf8_width
    adds    r0, r0, #32             /* env_w(24) + gap(8) + num_w */
    rsb     r7, r0, #128
    lsrs    r7, r7, #1              /* x0 = (128 - total_w) >> 1 */

    movs    r1, #16
    str     r1, [sp, #0]
    str     r6, [sp, #4]
    mov     r0, r9
    mov     r1, r7
    movs    r2, #27
    movs    r3, #24
    bl      _cv_icon_env

    movs    r0, #2
    strb    r0, [r9, #CV_SCALE]
    mov     r0, r9
    adds    r1, r7, #32
    movs    r2, #28
    add     r3, sp, #48
    bl      _cv_text_fg
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Loled_dots

    .ltorg

/* --- TFT 160x80 (RGB565) --- */
.Lt160_cp0:
    add     r0, sp, #48
    mov     r1, r5
    bl      _ui_fmt_home_clock
    ldr     r6, [sp, #156]          /* unread (0..9999) */
    cmp     r6, #0
    bne     .Lt160_cp0_msg

    /* No unread messages: draw larger 5x clock centered in body (y=16..79) */
    movs    r0, #5
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r9
    movs    r1, #80
    movs    r2, #30
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Lt160_dots

.Lt160_cp0_msg:
    movs    r0, #3
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r9
    movs    r1, #80
    movs    r2, #24
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]

    add     r0, sp, #96
    mov     r1, r6
    bl      _fmt_u32_p
    add     r0, sp, #96
    movs    r1, #2
    bl      _cv_utf8_width
    adds    r0, r0, #29             /* env_w(22) + gap(7) + num_w */
    rsb     r7, r0, #160
    lsrs    r7, r7, #1              /* x0 = (160 - total_w) >> 1 */

    movs    r1, #15
    str     r1, [sp, #0]
    str     r6, [sp, #4]
    mov     r0, r9
    mov     r1, r7
    movs    r2, #54
    movs    r3, #22
    bl      _cv_icon_env

    movs    r0, #2
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]
    str     r0, [sp, #0]
    mov     r0, r9
    adds    r1, r7, #29
    movs    r2, #55
    add     r3, sp, #96
    bl      _cv_text_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Lt160_dots

    .ltorg

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_cp0:
    add     r0, sp, #48
    mov     r1, r5
    bl      _ui_fmt_home_clock
    ldr     r10, [sp, #156]         /* unread (0..9999) */
    cmp     r10, #0
    bne     .Llg_cp0_msg

    /* No unread messages: draw larger 6x clock centered in body (y=26..H-1) */
    movs    r0, #6
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r9
    lsrs    r1, r6, #1              /* W >> 1 */
    subs    r2, r7, #16
    lsrs    r2, r2, #1              /* (H - 16) >> 1 */
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Llg_dots

.Llg_cp0_msg:
    cmp     r7, #170
    bhs     .Llg_cp0_sq

    /* 240x135 TFT & 250x122 EPD: 4x clock centered top, [32x22 env + 3x count] centered bottom */
    sub     r8, r7, #40
    lsr     r8, r8, #1              /* y_clk = (H - 40) >> 1 */
    movs    r0, #4
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r9
    lsrs    r1, r6, #1
    mov     r2, r8
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]

    add     r0, sp, #96
    mov     r1, r10
    bl      _fmt_u32_p
    add     r0, sp, #96
    movs    r1, #3
    bl      _cv_utf8_width
    adds    r0, r0, #42             /* env_w(32) + gap(10) + num_w */
    sub     r11, r6, r0
    lsr     r11, r11, #1            /* x0 = (W - total_w) >> 1 */

    movs    r1, #22
    str     r1, [sp, #0]
    str     r10, [sp, #4]
    mov     r0, r9
    mov     r1, r11
    add     r2, r8, #44
    movs    r3, #32
    bl      _cv_icon_env

    movs    r0, #3
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]
    str     r0, [sp, #0]
    mov     r0, r9
    add     r1, r11, #42
    add     r2, r8, #45
    add     r3, sp, #96
    bl      _cv_text_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Llg_dots

.Llg_cp0_sq:
    /* 200x200 Square EPD: 4x clock centered top, [36x24 env + 3x count] centered bottom */
    movs    r0, #4
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_FG]
    str     r0, [sp, #0]
    mov     r0, r9
    movs    r1, #100
    movs    r2, #75
    add     r3, sp, #48
    bl      _cv_center_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]

    add     r0, sp, #96
    mov     r1, r10
    bl      _fmt_u32_p
    add     r0, sp, #96
    movs    r1, #3
    bl      _cv_utf8_width
    adds    r0, r0, #46             /* env_w(36) + gap(10) + num_w */
    rsb     r11, r0, #200
    lsr     r11, r11, #1            /* x0 = (200 - total_w) >> 1 */

    movs    r1, #24
    str     r1, [sp, #0]
    str     r10, [sp, #4]
    mov     r0, r9
    mov     r1, r11
    movs    r2, #127
    movs    r3, #36
    bl      _cv_icon_env

    movs    r0, #3
    strb    r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_ACC]
    str     r0, [sp, #0]
    mov     r0, r9
    add     r1, r11, #46
    movs    r2, #129
    add     r3, sp, #96
    bl      _cv_text_col
    movs    r0, #1
    strb    r0, [r9, #CV_SCALE]
    b       .Llg_dots

    .ltorg
