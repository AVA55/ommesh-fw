/* ============================================================================
 * UI Screen: Nodes / Neighbors Screen (Companion & Repeater Page)
 * Inherited from mc_ui_render_surface (arch/rv32/proto/ui/ui_render.inc):
 *   s0=ui, s1=node, s2=now_ms, s3=buf, s4=mode_and_band, s5=&CvCtx(sp+0), s6=page, s7=is_comp
 *   sp+32..79=str_buf1(48B), sp+80..127=str_buf2(48B), sp+128=ota_state
 * ============================================================================ */

/* --- OLED 128x64 (1-bit) --- */
.Loled_nb:
    lw      s9, NODE_OFF_NEIGHBOR_COUNT(s1)
    bnez    s9, 1f
    mv      a0, s5; li a1, 64; li a2, 31; la a3, .Ls_pusto; li a4, 1; call _cv_center_col
    j       .Loled_dots
1:  li      t0, 3; bleu s9, t0, 2f; mv s9, t0
2:  li      s10, 0
3:  bgeu    s10, s9, .Loled_dots
    mv      a0, s1; mv a1, s10; addi a2, sp, 32; addi a3, sp, 80; li a4, 0; call _fmt_nbr_entry
    li      t0, 12; mul a3, s10, t0; addi a3, a3, 16
    mv      a0, s5; li a1, 2; li a2, 126; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    addi    s10, s10, 1; j 3b

/* --- TFT 160x80 (RGB565) --- */
.Lt160_nb:
    lw      s9, NODE_OFF_NEIGHBOR_COUNT(s1)
    bnez    s9, 1f
    mv      a0, s5; li a1, 80; li a2, 40; la a3, .Ls_pusto; lhu a4, CV_DIM(s5); call _cv_center_col
    j       .Lt160_dots
1:  li      t0, 3; bleu s9, t0, 2f; mv s9, t0
2:  li      s10, 0
3:  bgeu    s10, s9, .Lt160_dots
    mv      a0, s1; mv a1, s10; addi a2, sp, 32; addi a3, sp, 80; li a4, 1; call _fmt_nbr_entry
    li      t0, 15; mul a3, s10, t0; addi a3, a3, 23
    mv      a0, s5; li a1, 10; li a2, 150; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    addi    s10, s10, 1; j 3b

/* --- Large Surfaces (TFT 240x135 / EPD 200x200 & 250x122) --- */
.Llg_nb:
    lw      t0, NODE_OFF_NEIGHBOR_COUNT(s1); bnez t0, 1f
    li      t0, 2; sb t0, CV_SCALE(s5)
    srli    a1, s9, 1; addi a2, s10, 12; srli a2, a2, 1
    mv      a0, s5; la a3, .Ls_pusto; lhu a4, CV_DIM(s5); call _cv_center_col
    li      t0, 1; sb t0, CV_SCALE(s5)
    j       .Llg_dots
1:  li      t1, 3; li t2, 170; bltu s10, t2, 2f; li t1, 4
2:  bleu    t0, t1, 3f; mv t0, t1
3:  sw      t0, 132(sp); sw zero, 136(sp)
4:  lw      a1, 136(sp); lw t0, 132(sp); bgeu a1, t0, .Llg_dots
    mv      a0, s1; addi a2, sp, 32; addi a3, sp, 80; li a4, 1; call _fmt_nbr_entry
    lw      t1, 136(sp)
    li      t0, 20; li t2, 170; bltu s10, t2, 5f; li t0, 24
5:  mul     a3, t1, t0; addi a3, a3, 40
    mv      a0, s5; li a1, 14; addi a2, s9, -14; addi a4, sp, 32; addi a5, sp, 80; call _cv_kv_row
    lw      t1, 136(sp); addi t1, t1, 1; sw t1, 136(sp); j 4b
