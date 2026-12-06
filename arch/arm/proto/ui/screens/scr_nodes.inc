/* ============================================================================
 * UI Screen: Nodes / Neighbors Screen (Companion & Repeater Page)
 * Inherited from mc_ui_render_surface (arch/arm/proto/ui/ui_render.inc):
 *   r4=ui, r5=node, r6=now_ms, r7=buf, r8=page, r9=&CvCtx(sp+16), r10=is_comp, r11=page_cnt
 *   sp+48..95=str_buf1(48B), sp+96..143=str_buf2(48B), sp+144=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_nb:
    ldr     r6, [r5, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r6, #0; bne 1f
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r9; movs r1, #64; movs r2, #31; ldr r3, =.Ls_pusto
    bl      _cv_center_col
    b       .Loled_dots
1:  cmp     r6, #3; it hi; movhi r6, #3
    movs    r7, #0
.Loled_nb_lp:
    cmp     r7, r6; bhs .Loled_dots
    movs    r0, #0; str r0, [sp, #0]
    mov     r0, r5; mov r1, r7; add r2, sp, #48; add r3, sp, #96
    bl      _fmt_nbr_entry
    movs    r0, #12; mul r3, r7, r0; adds r3, r3, #16
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #2; movs r2, #126
    bl      _cv_kv_row
    adds    r7, r7, #1
    b       .Loled_nb_lp

    .ltorg

/* --- TFT 160x80 (RGB565) --- */
.Lt160_nb:
    ldr     r6, [r5, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r6, #0; bne 1f
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    mov     r0, r9; movs r1, #80; movs r2, #40; ldr r3, =.Ls_pusto; bl _cv_center_col
    b       .Lt160_dots
1:  cmp     r6, #3; it hi; movhi r6, #3
    movs    r7, #0
2:  cmp     r7, r6; bhs .Lt160_dots
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r5; mov r1, r7; add r2, sp, #48; add r3, sp, #96
    bl      _fmt_nbr_entry
    movs    r0, #15; mul r3, r7, r0; adds r3, r3, #23
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #10; movs r2, #150; bl _cv_kv_row
    adds    r7, r7, #1; b 2b

    .ltorg

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_nb:
    ldr     r0, [r5, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r0, #0; bne 1f
    movs    r0, #2; strb r0, [r9, #CV_SCALE]
    ldrh    r0, [r9, #CV_DIM]; str r0, [sp, #0]
    lsrs    r1, r6, #1; adds r2, r7, #12; lsrs r2, r2, #1
    mov     r0, r9; ldr r3, =.Ls_pusto; bl _cv_center_col
    movs    r0, #1; strb r0, [r9, #CV_SCALE]
    b       .Llg_dots
1:  cmp     r7, #170
    ite     hs
    movhs   r2, #4
    movlo   r2, #3
    cmp     r0, r2; it hi; movhi r0, r2
    str     r0, [sp, #148]          /* max_rows */
    movs    r1, #0
    str     r1, [sp, #152]          /* row_idx */
.Llg_nb_lp:
    ldr     r1, [sp, #152]
    ldr     r0, [sp, #148]
    cmp     r1, r0; bhs .Llg_dots
    movs    r0, #1; str r0, [sp, #0]
    mov     r0, r5; add r2, sp, #48; add r3, sp, #96
    bl      _fmt_nbr_entry
    ldr     r1, [sp, #152]
    cmp     r7, #170
    ite     hs
    movhs   r0, #24
    movlo   r0, #20
    mul     r3, r1, r0
    adds    r3, r3, #40
    subs    r2, r6, #14
    add     r0, sp, #48; str r0, [sp, #0]
    add     r0, sp, #96; str r0, [sp, #4]
    mov     r0, r9; movs r1, #14; bl _cv_kv_row
    ldr     r1, [sp, #152]; adds r1, r1, #1; str r1, [sp, #152]
    b       .Llg_nb_lp

    .ltorg
