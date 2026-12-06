/* ----------------------------------------------------------------------------
 * Formatters & Data Resolvers
 * ---------------------------------------------------------------------------- */
_fmt_chr:
    sb      a1, 0(a0)
    addi    a0, a0, 1
    sb      zero, 0(a0)
    ret

_fmt_cstr:
1:  lbu     t0, 0(a1); sb t0, 0(a0)
    addi    a1, a1, 1; addi a0, a0, 1
    bnez    t0, 1b
    addi    a0, a0, -1
    ret

_fmt_utf8_trunc:
    mv      t4, a0                      /* dst */
    mv      t5, a1                      /* src */
    mv      t6, a2                      /* max_bytes */
    beqz    t5, 3f
1:  lbu     t0, 0(t5); beqz t0, 3f
    li      t1, 1; li t2, 0xC0; bltu t0, t2, 2f
    li      t1, 2; li t2, 0xE0; bltu t0, t2, 2f
    li      t1, 3; li t2, 0xF0; bltu t0, t2, 2f
    li      t1, 4
2:  bgtu    t1, t6, 3f
    sub     t6, t6, t1
4:  lbu     t0, 0(t5); sb t0, 0(t4)
    addi    t5, t5, 1; addi t4, t4, 1
    addi    t1, t1, -1; bnez t1, 4b
    j       1b
3:  sb      zero, 0(t4)
    mv      a0, t4
    ret

_fmt_u32_p:
    addi    sp, sp, -16
    bnez    a1, 1f
    li      t0, '0'; sb t0, 0(a0); addi a0, a0, 1; sb zero, 0(a0)
    addi    sp, sp, 16; ret
1:  li      t1, 0; li t2, 10
2:  remu    t3, a1, t2; divu a1, a1, t2
    addi    t3, t3, '0'; add t4, sp, t1; sb t3, 0(t4); addi t1, t1, 1
    bnez    a1, 2b
3:  addi    t1, t1, -1; add t4, sp, t1; lbu t3, 0(t4)
    sb      t3, 0(a0); addi a0, a0, 1
    bnez    t1, 3b
    sb      zero, 0(a0)
    addi    sp, sp, 16
    ret

_fmt_i32_p:
    bgez    a1, _fmt_u32_p
    li      t0, '-'; sb t0, 0(a0); addi a0, a0, 1
    neg     a1, a1
    j       _fmt_u32_p

_fmt_2d:
    li      t0, 10
    divu    t1, a1, t0; remu t2, a1, t0
    addi    t1, t1, '0'; addi t2, t2, '0'
    sb      t1, 0(a0); sb t2, 1(a0); sb zero, 2(a0)
    addi    a0, a0, 2
    ret

_fmt_freq_mhz:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp)
    li      t0, 1000
    divu    t1, a1, t0
    divu    a1, t1, t0
    remu    s0, t1, t0
    call    _fmt_u32_p
    beqz    s0, .Lff_done
    li      t0, '.'; sb t0, 0(a0); addi a0, a0, 1
    li      t0, 100; divu t1, s0, t0; remu s0, s0, t0; addi t1, t1, '0'; sb t1, 0(a0); addi a0, a0, 1
    li      t0, 10;  divu t1, s0, t0; remu s0, s0, t0; addi t1, t1, '0'; sb t1, 0(a0); addi a0, a0, 1
    addi    s0, s0, '0'; sb s0, 0(a0); addi a0, a0, 1
1:  lbu     t1, -1(a0); li t0, '0'; bne t1, t0, 2f
    addi    a0, a0, -1; j 1b
2:  sb      zero, 0(a0)
.Lff_done:
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_bw_khz:
    addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp)
    li      t0, 100; divu t1, a1, t0
    li      t0, 10;  divu a1, t1, t0; remu s0, t1, t0
    call    _fmt_u32_p
    beqz    s0, 1f
    li      t0, '.'; sb t0, 0(a0); addi s0, s0, '0'; sb s0, 1(a0); sb zero, 2(a0); addi a0, a0, 2
1:  lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_ble_pin6:
    la      t0, .Lw_ble_pin; lw t0, 0(t0)
    li      t1, 0; beqz t0, 1f; lw t1, 0(t0)
1:  li      t2, 1000000; remu t1, t1, t2
    li      t2, 10; li t3, 6
2:  remu    t4, t1, t2; divu t1, t1, t2
    addi    t4, t4, '0'; addi t3, t3, -1
    mv      t5, t3; li t0, 3; bltu t3, t0, 3f; addi t5, t3, 1
3:  add     t5, a0, t5; sb t4, 0(t5)
    bnez    t3, 2b
    li      t0, ' '; sb t0, 3(a0)
    sb      zero, 7(a0); addi a0, a0, 7; ret

_fmt_volts:
    bnez    a1, 1f
    sb      zero, 0(a0); ret
1:  addi    sp, sp, -16
    sw      ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s1, a2
    addi    a1, a1, 5; li t0, 10; divu a1, a1, t0
    li      t0, 100; remu s0, a1, t0; divu a1, a1, t0
    call    _fmt_u32_p
    li      t0, '.'; sb t0, 0(a0); addi a0, a0, 1
    mv      a1, s0; call _fmt_2d
    beqz    s1, 2f
    li      t0, ' '; sb t0, 0(a0); addi a0, a0, 1
2:  la      a1, .Ls_v_cyr; call _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret

_fmt_udeg:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    bgez    a1, 1f
    li      t0, '-'; sb t0, 0(a0); addi a0, a0, 1; neg a1, a1
1:  li      t0, 1000000; remu s0, a1, t0; divu a1, a1, t0
    li      t0, 10; divu s0, s0, t0
    call    _fmt_u32_p
    li      t0, '.'; sb t0, 0(a0); addi a0, a0, 1
    li      t0, 10000; li t1, 5; li t2, 10
2:  divu    t3, s0, t0; remu s0, s0, t0; addi t3, t3, '0'; sb t3, 0(a0); addi a0, a0, 1
    divu    t0, t0, t2; addi t1, t1, -1; bnez t1, 2b
    sb      zero, 0(a0)
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_uptime:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    li      t0, 60000; divu s0, a1, t0
    li      t0, 60; bgeu s0, t0, 1f
    mv      a1, s0; call _fmt_u32_p
    la      a1, .Ls_m_cyr; call _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret
1:  li      t0, 1440; bgeu s0, t0, 2f
    li      t0, 60; divu a1, s0, t0; remu s0, s0, t0
    call    _fmt_u32_p; la a1, .Ls_h_sp_cyr; call _fmt_cstr
    mv      a1, s0; call _fmt_u32_p; la a1, .Ls_m_cyr; call _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret
2:  li      t0, 1440; divu a1, s0, t0; remu s0, s0, t0
    li      t0, 60; divu s0, s0, t0
    call    _fmt_u32_p; la a1, .Ls_d_sp_cyr; call _fmt_cstr
    mv      a1, s0; call _fmt_u32_p; la a1, .Ls_h_cyr; call _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_hex:
    la      t0, .Lhex_chars
1:  beqz    a2, 2f
    lbu     t1, 0(a1); addi a1, a1, 1
    srli    t2, t1, 4; add t2, t0, t2; lbu t2, 0(t2); sb t2, 0(a0)
    andi    t2, t1, 15; add t2, t0, t2; lbu t2, 0(t2); sb t2, 1(a0)
    addi    a0, a0, 2; addi a2, a2, -1; j 1b
2:  sb      zero, 0(a0); ret

_fmt_snr_q4:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    slli    a1, a1, 24; srai a1, a1, 24
    blez    a1, 1f
    li      t0, '+'; sb t0, 0(a0); addi a0, a0, 1; j 2f
1:  bgez    a1, 2f
    li      t0, '-'; sb t0, 0(a0); addi a0, a0, 1; neg a1, a1
2:  li      t0, 10; mul a1, a1, t0; srli t1, a1, 2
    divu    a1, t1, t0; remu s0, t1, t0
    call    _fmt_u32_p
    li      t0, '.'; sb t0, 0(a0); addi s0, s0, '0'; sb s0, 1(a0); sb zero, 2(a0); addi a0, a0, 2
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_permille_pct:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    li      t0, 10; remu s0, a1, t0; divu a1, a1, t0
    call    _fmt_u32_p
    li      t0, '.'; sb t0, 0(a0); addi s0, s0, '0'; sb s0, 1(a0)
    li      t0, '%'; sb t0, 2(a0); sb zero, 3(a0); addi a0, a0, 3
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_msg_ts:
    beqz    a2, .Lfts_e
    lw      t0, NODE_OFF_RTC_SEC(a1)
    beqz    t0, .Lfts_e
    bltu    t0, a2, .Lfts_e
    addi    sp, sp, -16; sw ra, 12(sp)
    sub     t0, t0, a2
    li      t1, 60; bgeu t0, t1, 1f
    la      a1, .Ls_lt1m; call _fmt_cstr; lw ra, 12(sp); addi sp, sp, 16; ret
1:  li      t1, 3600; bgeu t0, t1, 2f
    li      t1, 60; divu a1, t0, t1; call _fmt_u32_p
    la      a1, .Ls_m_cyr; call _fmt_cstr; lw ra, 12(sp); addi sp, sp, 16; ret
2:  li      t1, 86400; bgeu t0, t1, 3f
    li      t1, 3600; divu a1, t0, t1; call _fmt_u32_p
    la      a1, .Ls_h_cyr; call _fmt_cstr; lw ra, 12(sp); addi sp, sp, 16; ret
3:  li      t1, 86400; divu a1, t0, t1; call _fmt_u32_p
    la      a1, .Ls_d_cyr; call _fmt_cstr; lw ra, 12(sp); addi sp, sp, 16; ret
.Lfts_e:
    sb      zero, 0(a0); ret

_ui_get_msg:
    la      t0, .Lw_msg_count; lw t0, 0(t0)
    la      t1, .Lw_msg_ring;  lw t1, 0(t1)
    beqz    t0, .Lugm_fb; beqz t1, .Lugm_fb
    lw      t2, 0(t0); beqz t2, .Lugm_fb
    mv      t3, t2; li t4, UI_MSG_RING_CAP; bleu t3, t4, 1f; mv t3, t4
1:  bgeu    a0, t3, .Lugm_no
    addi    t0, t2, -1; sub t0, t0, a0; andi t0, t0, (UI_MSG_RING_CAP - 1)
    li      t2, UI_MSG_STRIDE; mul t0, t0, t2; add t1, t1, t0
    lbu     t2, UI_MSG_OFF_TEXT(t1); beqz t2, .Lugm_no
    lw      t2, UI_MSG_OFF_TS(t1); sw t2, 0(a3)
    addi    t2, t1, UI_MSG_OFF_FROM; sw t2, 0(a1)
    addi    t2, t1, UI_MSG_OFF_TEXT; sw t2, 0(a2)
    mv      a0, t3; ret
.Lugm_fb:
    bnez    a0, .Lugm_no
    la      t1, .Lw_last_text; lw t1, 0(t1); beqz t1, .Lugm_no
    lbu     t2, 0(t1); beqz t2, .Lugm_no
    sw      t1, 0(a2)
    la      t0, .Lw_last_from; lw t0, 0(t0); bnez t0, 2f; la t0, .Ls_empty
2:  sw      t0, 0(a1)
    li      t2, 0; la t0, .Lw_last_ts; lw t0, 0(t0); beqz t0, 3f; lw t2, 0(t0)
3:  sw      t2, 0(a3)
    li      a0, 1; ret
.Lugm_no:
    li      a0, 0; ret

/* _fmt_nbr_entry(node=a0, idx=a1, buf_l=a2, buf_r=a3, wide=a4) */
_fmt_nbr_entry:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp); sw s4, 8(sp)
    li      t0, NEIGHBOR_STRIDE; mul t0, a1, t0
    addi    t1, a0, NODE_OFF_NEIGHBORS; add s0, t1, t0 /* nbr_ptr */
    mv      s1, a2; mv s2, a3; mv s3, a4
    li      s4, 0                       /* matched name */

    la      t0, .Lw_contact_cnt; lw t0, 0(t0)
    la      t1, .Lw_contacts;    lw t1, 0(t1)
    beqz    t0, .Lfne_resv; beqz t1, .Lfne_resv
    lw      t0, 0(t0); li t2, 128; bleu t0, t2, 1f; mv t0, t2
1:  li      t2, 0
2:  bgeu    t2, t0, .Lfne_resv
    lw      t3, 0(t1); lw t4, 0(s0); bne t3, t4, 3f
    lw      t3, 4(t1); lw t4, 4(s0); bne t3, t4, 3f
    lbu     t3, 32(t1); beqz t3, 3f
    addi    s4, t1, 32; j .Lfne_l
3:  addi    t1, t1, COMP_CONT_STRIDE_UI; addi t2, t2, 1; j 2b

.Lfne_resv:
    lbu     t0, 40(s0); beqz t0, .Lfne_l; addi s4, s0, 40
.Lfne_l:
    beqz    s4, .Lfne_hex
    mv      a0, s1; mv a1, s4
    li      a2, 14; beqz s3, 4f; li a2, 18
4:  call    _fmt_utf8_trunc
    beqz    s3, .Lfne_r
    sub     t0, a0, s1; li t1, 10; bgtu t0, t1, .Lfne_r
    la      a1, .Ls_dot_id; call _fmt_cstr
    mv      a1, s0; li a2, 2; call _fmt_hex
    j       .Lfne_r
.Lfne_hex:
    mv      a0, s1; la a1, .Ls_id_pfx; call _fmt_cstr
    mv      a1, s0; li a2, 2; call _fmt_hex
.Lfne_r:
    mv      a0, s2
    beqz    s3, .Lfne_rc
    lbu     a1, 38(s0); call _fmt_u32_p
    la      a1, .Ls_hop_dot; call _fmt_cstr
.Lfne_rc:
    lb      a1, 36(s0); call _fmt_snr_q4
    la      a1, .Ls_db_sp; call _fmt_cstr
    lw      ra, 28(sp); lw s0, 24(sp); lw s1, 20(sp); lw s2, 16(sp); lw s3, 12(sp); lw s4, 8(sp)
    addi    sp, sp, 32; ret

_fmt_noise:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    mv      s0, a1; la a1, .Ls_shum_sp; call _fmt_cstr
    la      t0, .Lw_noise_dbm; lw t0, 0(t0); li a1, 0; beqz t0, 1f; lh a1, 0(t0)
1:  bnez    a1, 2f
    la      a1, .Ls_dash2; call _fmt_cstr; j 3f
2:  call    _fmt_i32_p
3:  beqz    s0, 4f; la a1, .Ls_sp_dbm; call _fmt_cstr
4:  lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_rssi_lbl:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s0, a0; mv s1, a2
    li      t1, 0; la t0, .Lw_last_rssi; lw t0, 0(t0); beqz t0, 1f; lh t1, 0(t0)
1:  bnez    t1, 2f
    lw      t0, NODE_OFF_NEIGHBOR_COUNT(a1); beqz t0, .Lfrl_nr
    addi    t0, a1, NODE_OFF_NEIGHBORS; lbu t1, 37(t0); beqz t1, .Lfrl_nr
    neg     t1, t1
2:  mv      a0, s0; mv s0, t1
    la      a1, .Ls_rssi_nosp; beqz s1, 3f; la a1, .Ls_rssi_sp
3:  call    _fmt_cstr
    mv      a1, s0; call _fmt_i32_p
    la      a1, .Ls_sp_rxtx; beqz s1, 4f; la a1, .Ls_dot_rxtx
4:  call    _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret
.Lfrl_nr:
    mv      a0, s0; la a1, .Ls_rx_sl_tx; call _fmt_cstr
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret

_fmt_airtime_val:
    addi    sp, sp, -16; sw ra, 12(sp)
    li      a1, 0; la t0, .Lw_air_tx; lw t0, 0(t0); beqz t0, 1f; lhu a1, 0(t0)
1:  call    _fmt_permille_pct
    la      a1, .Ls_sl_sp; call _fmt_cstr
    li      a1, 0; la t0, .Lw_air_rx; lw t0, 0(t0); beqz t0, 2f; lhu a1, 0(t0)
2:  call    _fmt_permille_pct
    lw      ra, 12(sp); addi sp, sp, 16; ret

_fmt_powersave_val:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp)
    lhu     t0, NODE_OFF_FLAGS(a1); andi t0, t0, 2; bnez t0, 1f
    la      a1, .Ls_off_ru; call _fmt_cstr; lw ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret
1:  li      s0, 0; la t0, .Lw_sleep_pct; lw t0, 0(t0); beqz t0, 2f; lbu s0, 0(t0)
2:  bnez    s0, 3f
    la      a1, .Ls_on_ru; call _fmt_cstr; lw ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret
3:  la      a1, .Ls_son_sp; call _fmt_cstr
    mv      a1, s0; call _fmt_u32_p; li a1, '%'; call _fmt_chr
    lw      ra, 12(sp); lw s0, 8(sp); addi sp, sp, 16; ret

_fmt_duty_val:
    addi    sp, sp, -16; sw ra, 12(sp)
    li      a1, 0; la t0, .Lw_duty_pct; lw t0, 0(t0); beqz t0, 1f; lbu a1, 0(t0)
1:  bnez    a1, 2f
    la      a1, .Ls_off_ru; call _fmt_cstr; lw ra, 12(sp); addi sp, sp, 16; ret
2:  call    _fmt_u32_p; li a1, '%'; call _fmt_chr
    lw      ra, 12(sp); addi sp, sp, 16; ret

_ui_gps_info:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s0, a0; mv s1, a1
    li      t1, 0; la t0, .Lw_gps_valid; lw t0, 0(t0); beqz t0, 1f; lbu t1, 0(t0)
1:  li      t2, 0xFF; bne t1, t2, 2f
    mv      a0, s1; la a1, .Ls_gps_off; call _fmt_cstr; li a0, 2; j .Lugi_r
2:  lw      t0, NODE_OFF_LAT(s0); lw t2, NODE_OFF_LON(s0)
    or      t0, t0, t2; or t0, t0, t1; bnez t0, 3f
    mv      a0, s1; la a1, .Ls_gps_search; call _fmt_cstr; li a0, 0; j .Lugi_r
3:  li      a1, 0; la t0, .Lw_gps_sats; lw t0, 0(t0); beqz t0, 4f; lbu a1, 0(t0)
4:  beqz    a1, 5f
    mv      a0, s1; call _fmt_u32_p; la a1, .Ls_sats_3d; call _fmt_cstr; li a0, 1; j .Lugi_r
5:  mv      a0, s1; la a1, .Ls_fix_3d; call _fmt_cstr; li a0, 1
.Lugi_r:
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret

_ui_ota_info:
    li      t1, 0; la t0, .Lw_ota_done;  lw t0, 0(t0); beqz t0, 1f; lw t1, 0(t0)
1:  li      t2, 0; la t0, .Lw_ota_total; lw t0, 0(t0); beqz t0, 2f; lw t2, 0(t0)
2:  bnez    a0, 3f
    beqz    t2, 3f; li a0, OTA_UI_RECEIVING
3:  li      t0, OTA_UI_VERIFYING; beq a0, t0, 4f
    li      t0, OTA_UI_READY;     bne a0, t0, 5f
4:  bnez    t1, 5f; mv t1, t2
5:  beqz    t2, 6f; bleu t1, t2, 6f; mv t1, t2
6:  sw      t1, 0(a1); sw t2, 0(a2)
    la      t0, .Lw_ota_ver; lw t0, 0(t0); beqz t0, 7f
    lbu     t3, 0(t0); bnez t3, 8f
7:  la      t0, .Ls_fw_brand
8:  sw      t0, 0(a3)
    li      t0, OTA_UI_RECEIVING; beq a0, t0, 10f
    li      t0, OTA_UI_VERIFYING; beq a0, t0, 11f
    li      t0, OTA_UI_READY;     beq a0, t0, 12f
    li      t0, OTA_UI_ERROR;     beq a0, t0, 13f
    la      a0, .Ls_ota_idle; ret
10: la      a0, .Ls_ota_rcv; ret
11: la      a0, .Ls_ota_vfy; ret
12: la      a0, .Ls_ota_rdy; ret
13: la      a0, .Ls_ota_err; ret

_ui_ota_chk_info:
    li      t1, 0; la t0, .Lw_ota_chk; lw t0, 0(t0); beqz t0, 1f; lbu t1, 0(t0)
1:  li      t2, 0; la t0, .Lw_ota_src; lw t0, 0(t0); beqz t0, 2f
    lbu     t3, 0(t0); beqz t3, 2f; mv t2, t0
2:  li      t4, 0; la t0, .Lw_ota_ver; lw t0, 0(t0); beqz t0, 3f
    lbu     t3, 0(t0); beqz t3, 3f; mv t4, t0
3:  li      t0, OTA_CHK_CHECKING;   beq t1, t0, .Luc_chk
    li      t0, OTA_CHK_NO_ROOT;    beq t1, t0, .Luc_noroot
    li      t0, OTA_CHK_NO_RPTR;    beq t1, t0, .Luc_norptr
    li      t0, OTA_CHK_UP_TO_DATE; beq t1, t0, .Luc_ok
    li      t0, OTA_CHK_NO_REPLY;   beq t1, t0, .Luc_noreply
    li      t0, OTA_CHK_FETCHING;   beq t1, t0, .Luc_fetch
    li      t0, OTA_CHK_UNAVAIL;    beq t1, t0, .Luc_unavail
    li      t0, OTA_CHK_TOO_LARGE;  beq t1, t0, .Luc_large
    li      t0, OTA_CHK_AVAILABLE;  beq t1, t0, .Luc_avail
    la      t0, .Ls_ota_idle;    sw t0, 0(a0)
    la      t0, .Ls_lbl_fw;      sw t0, 0(a1)
    la      t0, .Ls_fw_passport; sw t0, 0(a2)
    li      a0, 1; ret
.Luc_chk:
    la      t0, .Ls_ota_vfy;  sw t0, 0(a0)
    la      t0, .Ls_lbl_src;  sw t0, 0(a1)
    bnez    t2, 4f; la t2, .Ls_val_lora
4:  sw      t2, 0(a2); li a0, 0; ret
.Luc_noroot:
    la      t0, .Ls_ota_no_root;  sw t0, 0(a0)
    la      t0, .Ls_lbl_key;      sw t0, 0(a1)
    la      t0, .Ls_val_ota_root; sw t0, 0(a2)
    li      a0, 1; ret
.Luc_norptr:
    la      t0, .Ls_ota_no_rptr; sw t0, 0(a0)
    la      t0, .Ls_lbl_air;     sw t0, 0(a1)
    la      t0, .Ls_adv_0hop;    sw t0, 0(a2)
    li      a0, 1; ret
.Luc_ok:
    la      t0, .Ls_ota_uptodate; sw t0, 0(a0)
    la      t0, .Lt_c_home;       sw t0, 0(a1)
    bnez    t2, 5f; la t2, .Ls_fw_passport
5:  sw      t2, 0(a2); li a0, 1; ret
.Luc_noreply:
    la      t0, .Ls_ota_noreply; sw t0, 0(a0)
    la      t0, .Lt_c_home;      sw t0, 0(a1)
    bnez    t2, 6f; la t2, .Ls_dash2
6:  sw      t2, 0(a2); li a0, 1; ret
.Luc_fetch:
    la      t0, .Ls_ota_fetching; sw t0, 0(a0)
    la      t0, .Ls_lbl_retry;    sw t0, 0(a1)
    la      t0, .Ls_val_1min;     sw t0, 0(a2)
    li      a0, 1; ret
.Luc_unavail:
    la      t0, .Ls_ota_unavail; sw t0, 0(a0)
    la      t0, .Lt_c_home;      sw t0, 0(a1)
    bnez    t2, 7f; la t2, .Ls_val_no_ota
7:  sw      t2, 0(a2); li a0, 1; ret
.Luc_large:
    la      t0, .Ls_ota_toolarge; sw t0, 0(a0)
    la      t0, .Ls_lbl_src;      sw t0, 0(a1)
    la      t0, .Ls_val_usb_ble;  sw t0, 0(a2)
    li      a0, 1; ret
.Luc_avail:
    la      t0, .Ls_ota_avail; sw t0, 0(a0)
    la      t0, .Ls_lbl_ver;   sw t0, 0(a1)
    bnez    t4, 8f; la t4, .Ls_val_usb_ble
8:  sw      t4, 0(a2); li a0, 1; ret

_ui_adv_comp_sub:
    la      t0, .Lw_adv_feedback; lw t0, 0(t0); beqz t0, 1f
    lbu     t0, 0(t0); beqz t0, 1f
    la      a0, .Ls_adv_sent; ret
1:  la      a0, .Ls_adv_0hop; ret

_fmt_ota_right:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s0, a0
    li      t0, OTA_UI_ERROR; bne a1, t0, 1f
    li      s1, 0; la t0, .Lw_ota_err; lw t0, 0(t0); beqz t0, 2f; lw s1, 0(t0)
2:  beqz    s1, 3f
    mv      a0, s0; la a1, .Ls_err_hash; call _fmt_cstr
    mv      a1, s1; call _fmt_u32_p; j .Lfor_r
3:  mv      a0, s0; la a1, .Ls_sboy; call _fmt_cstr; j .Lfor_r
1:  li      a1, 0; beqz a3, 4f
    li      t0, 100; mul a0, a2, t0; mulhu a1, a2, t0; mv a2, a3
    call    _rv_u64_div32
    mv      a1, a0; li t0, 100; bleu a1, t0, 4f; mv a1, t0
4:  mv      a0, s0; call _fmt_u32_p; li a1, '%'; call _fmt_chr
.Lfor_r:
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret

/* ----------------------------------------------------------------------------
 * Graphical Icons & Widgets (100% pixel-identical to ARM)
 * ---------------------------------------------------------------------------- */
_ui_isqrt:
    li      t0, 0
    li      t1, (1 << 14)
1:  bleu    t1, a0, 2f; srli t1, t1, 2; j 1b
2:  beqz    t1, 4f
    add     t2, t0, t1
    bltu    a0, t2, 3f
    sub     a0, a0, t2; srli t0, t0, 1; add t0, t0, t1; j 5f
3:  srli    t0, t0, 1
5:  srli    t1, t1, 2; j 2b
4:  mv      a0, t0; ret

_cv_icon_ble:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    lhu     s4, CV_FG(s0); lhu s5, CV_BG(s0)
    lbu     t0, CV_MODE(s0); li t1, 1; bltu t0, t1, 1f; li t1, 2; bgtu t0, t1, 1f
    li      s4, COL_TFT_BLE; li s5, COL_TFT_FG
1:  bnez    s3, .Lble_big
    mv      a0, s0; mv a1, s1; mv a2, s2; li a3, 7; li a4, 9; mv a5, s4; call _cv_round_fill
    la      s3, .Lglyph_ble_5x7; li s6, 0
2:  add     t0, s3, s6; lbu s7, 0(t0); li s4, 0
3:  srl     t0, s7, s4; andi t0, t0, 1; beqz t0, 4f
    mv      a0, s0; addi a1, s1, 1; add a1, a1, s6; addi a2, s2, 1; add a2, a2, s4; mv a3, s5; call _cv_pset
4:  addi    s4, s4, 1; li t0, 7; bltu s4, t0, 3b
    addi    s6, s6, 1; li t0, 5; bltu s6, t0, 2b
    j       .Lble_done
.Lble_big:
    mv      a0, s0; mv a1, s1; mv a2, s2; li a3, 14; li a4, 16; mv a5, s4; call _cv_round_fill
    lbu     s6, CV_SCALE(s0); li t0, 2; sb t0, CV_SCALE(s0)
    mv      a0, s0; addi a1, s1, 2; addi a2, s2, 1; la a3, .Lglyph_ble_5x7; mv a4, s5; call _cv_draw_glyph
    sb      s6, CV_SCALE(s0)
.Lble_done:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp); addi sp, sp, 48; ret

/* _cv_icon_env(ctx=a0, x=a1, y=a2, w=a3, h=a4, filled=a5) */
_cv_icon_env:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5
    beqz    s5, .Lenv_emp
    lhu     a5, CV_ACC(s0); call _cv_round_fill
    lhu     s5, CV_BG(s0)
    lbu     t0, CV_MODE(s0); li t1, 1; bltu t0, t1, .Lenv_fl; li t1, 2; bgtu t0, t1, .Lenv_fl
    li      s5, COL_TFT_DARKTXT; j .Lenv_fl
.Lenv_emp:
    lhu     s5, CV_FG(s0); mv a5, s5; call _cv_stroke_round
.Lenv_fl:
    srli    s4, s4, 1                   /* dy_max = h/2 */
    srli    s3, s3, 1                   /* half_w = w/2 */
    addi    s6, s3, -2                  /* steps */
    li      t0, 1; ble s6, t0, .Lenv_dn
    li      s7, 0                       /* dx */
1:  bgtu    s7, s6, .Lenv_dn
    mul     t0, s7, s4; divu t0, t0, s6; sw t0, 0(sp)
    mv      a0, s0; addi a1, s1, 2; add a1, a1, s7; addi a2, s2, 2; add a2, a2, t0; mv a3, s5; call _cv_pset
    li      t1, 14; bltu s3, t1, 2f
    lw      t0, 0(sp); mv a0, s0; addi a1, s1, 2; add a1, a1, s7; addi a2, s2, 3; add a2, a2, t0; mv a3, s5; call _cv_pset
2:  lw      t0, 0(sp); slli a1, s3, 1; add a1, s1, a1; addi a1, a1, -3; sub a1, a1, s7
    mv      a0, s0; addi a2, s2, 2; add a2, a2, t0; mv a3, s5; call _cv_pset
    li      t1, 14; bltu s3, t1, 3f
    lw      t0, 0(sp); slli a1, s3, 1; add a1, s1, a1; addi a1, a1, -3; sub a1, a1, s7
    mv      a0, s0; addi a2, s2, 3; add a2, a2, t0; mv a3, s5; call _cv_pset
3:  addi    s7, s7, 1; j 1b
.Lenv_dn:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp); addi sp, sp, 48; ret

/* _cv_icon_beacon(ctx=a0, cx=a1, cy=a2, r=a3, flood=a4) */
_cv_icon_beacon:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    lhu     s5, CV_ACC(s0)
    li      s6, 1; li t0, 14; bltu s3, t0, 1f; li s6, 2
1:  srli    t0, s6, 1; sub a1, s1, t0; mv a0, s0; mv a2, s2; mv a3, s6; addi a4, s3, 1; mv a5, s5; call _cv_fill_rect
    li      a3, 3; li t0, 14; bltu s3, t0, 2f; li a3, 5
2:  srli    t0, a3, 1; sub a1, s1, t0; sub a2, s2, t0; mv a0, s0; mv a4, a3; mv a5, s5; call _cv_fill_rect
    li      t0, 3; divu t1, s3, t0; bgeu t1, t0, 3f; mv t1, t0
3:  slli    a3, t1, 1; addi a3, a3, 1; sub a1, s1, t1; add a2, s2, s3; mv a0, s0; mv a4, s6; mv a5, s5; call _cv_fill_rect

    lhu     s5, CV_FG(s0); li s6, 0     /* ring idx */
.Lbc_rg:
    li      t0, 2; beqz s4, 4f; li t0, 3
4:  bgeu    s6, t0, .Lbc_dn
    li      t0, 32; mul t0, s6, t0; addi t0, t0, 50; mul t0, s3, t0; li t1, 100; divu t0, t0, t1
    li      t1, 3; bgeu t0, t1, 5f; mv t0, t1
5:  sw      t0, 0(sp)                   /* rr */
    li      t1, 58; mul t1, t0, t1; li t2, 100; divu t1, t1, t2; sw t1, 4(sp) /* half_dy */
    neg     s7, t1                      /* dy */
.Lbc_dy:
    lw      t1, 4(sp); bgt s7, t1, .Lbc_nrg
    lw      t0, 0(sp); mul a0, t0, t0; mul t2, s7, s7; sub a0, a0, t2
    bgez    a0, 6f; li a0, 0
6:  call    _ui_isqrt
    sw      a0, 8(sp)
    sub     a1, s1, a0; add a2, s2, s7; mv a0, s0; mv a3, s5; call _cv_pset
    lw      t0, 8(sp); add a1, s1, t0; add a2, s2, s7; mv a0, s0; mv a3, s5; call _cv_pset
    addi    s7, s7, 1; j .Lbc_dy
.Lbc_nrg:
    addi    s6, s6, 1; j .Lbc_rg
.Lbc_dn:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp); addi sp, sp, 48; ret

/* _cv_sat(ctx=a0, x=a1, y=a2, sz=a3) */
_cv_sat:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3
    lhu     a5, CV_ACC(s0); li a3, 3; li t0, 14; bltu s3, t0, 1f; li a3, 4
1:  addi    a1, s1, 1; add a2, s2, s3; sub a2, a2, a3; addi a2, a2, -1; mv a4, a3; mv a0, s0; call _cv_fill_rect
    lhu     s4, CV_FG(s0); srli s5, s3, 1; li t0, 4; bgeu s5, t0, 2f; mv s5, t0
2:  li      s6, 0
3:  bgtu    s6, s5, 4f
    mul     a0, s5, s5; mul t0, s6, s6; sub a0, a0, t0; call _ui_isqrt; sw a0, 0(sp)
    addi    a1, s1, 2; add a1, a1, s6; add a2, s2, s3; addi a2, a2, -3; sub a2, a2, a0; mv a0, s0; mv a3, s4; call _cv_pset
    lw      t0, 0(sp); addi a1, s1, 2; add a1, a1, t0; add a2, s2, s3; addi a2, a2, -3; sub a2, a2, s6; mv a0, s0; mv a3, s4; call _cv_pset
    addi    s6, s6, 1; j 3b
4:  addi    s5, s3, -3; li s6, 0
5:  bgtu    s6, s5, 6f
    mul     a0, s5, s5; mul t0, s6, s6; sub a0, a0, t0; call _ui_isqrt; sw a0, 0(sp)
    addi    a1, s1, 2; add a1, a1, s6; add a2, s2, s3; addi a2, a2, -3; sub a2, a2, a0; mv a0, s0; mv a3, s4; call _cv_pset
    lw      t0, 0(sp); addi a1, s1, 2; add a1, a1, t0; add a2, s2, s3; addi a2, a2, -3; sub a2, a2, s6; mv a0, s0; mv a3, s4; call _cv_pset
    addi    s6, s6, 1; j 5b
6:  lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); addi sp, sp, 48; ret

/* _cv_hold_pill(ctx=a0, x=a1, y=a2, h=a3, label=a4) */
_cv_hold_pill:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4
    lbu     s5, CV_SCALE(s0); mv a0, s4; mv a1, s5; call _cv_utf8_width
    li      t0, 5; mul s6, t0, s5       /* pad */
    add     a3, s6, s3; add a3, a3, a0; add a3, a3, s6
    lhu     t0, CV_W(s0); sub t0, t0, s1; ble a3, t0, 1f; mv a3, t0
1:  lhu     a5, CV_FG(s0); lhu s7, CV_BG(s0)
    lbu     t0, CV_MODE(s0); li t1, 1; bltu t0, t1, 2f; li t1, 2; bgtu t0, t1, 2f
    lhu     a5, CV_ACC(s0); li s7, COL_TFT_DARKTXT
2:  mv      a0, s0; mv a1, s1; mv a2, s2; mv a4, s3; call _cv_round_fill

    addi    a3, s3, -4; li t0, 5; bgeu a3, t0, 3f; mv a3, t0
3:  add     a1, s1, s6; sub a2, s3, a3; srli a2, a2, 1; add a2, s2, a2
    mv      a0, s0; mv a4, a3; mv a5, s7; call _cv_stroke_round

    li      a3, 3; li t0, 16; bgeu s3, t0, 4f; li a3, 1
4:  addi    t1, s3, -4; li t0, 5; bgeu t1, t0, 5f; mv t1, t0
5:  sub     a1, t1, a3; srli a1, a1, 1; add a1, a1, s1; add a1, a1, s6
    sub     a2, s3, a3; srli a2, a2, 1; add a2, s2, a2
    mv      a0, s0; mv a4, a3; mv a5, s7; call _cv_fill_rect

    li      t0, 7; mul t0, t0, s5; sub a2, s3, t0; srli a2, a2, 1; add a2, s2, a2
    add     a1, s1, s6; add a1, a1, s3
    mv      a0, s0; mv a3, s4; mv a4, s7; call _cv_text_col

    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); lw s7, 12(sp); addi sp, sp, 48; ret

/* _cv_progress(ctx=a0, x=a1, y=a2, w=a3, h=a4, done=a5, total=a6) */
_cv_progress:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4; mv s5, a5; mv s6, a6
    lhu     a5, CV_FG(s0); call _cv_stroke_round
    beqz    s6, .Lpg_dn
    bleu    s5, s6, 1f; mv s5, s6
1:  addi    t0, s3, -6; li t1, 1; ble t0, t1, .Lpg_dn
    mul     a0, s5, t0; mulhu a1, s5, t0; mv a2, s6; call _rv_u64_div32
    beqz    a0, .Lpg_dn
    mv      a3, a0
    addi    a4, s4, -6; li t0, 2; bge a4, t0, 2f; mv a4, t0
2:  mv      a0, s0; addi a1, s1, 3; addi a2, s2, 3; lhu a5, CV_ACC(s0); call _cv_fill_rect
.Lpg_dn:
    lw      ra, 44(sp); lw s0, 40(sp); lw s1, 36(sp); lw s2, 32(sp); lw s3, 28(sp)
    lw      s4, 24(sp); lw s5, 20(sp); lw s6, 16(sp); addi sp, sp, 48; ret

_resolve_title:
    li      t0, UI_PAGE_OTA_PROMPT; bne a2, t0, 1f; la a0, .Lt_ota_prompt; ret
1:  li      t0, UI_PAGE_BLE_PIN;    bne a2, t0, 2f; la a0, .Lt_ble_pin; ret
2:  li      t0, UI_PAGE_OTA_STATUS; bne a2, t0, 3f; la a0, .Lt_ota_status; ret
3:  bnez    a2, 4f
    addi    t0, a0, NODE_OFF_NAME; lbu t1, 0(t0); beqz t1, 4f
    mv      a0, t0; ret
4:  beqz    a1, 5f
    li      t0, UI_COMP_PAGES; bgeu a2, t0, 6f
    la      t0, .Lui_comp_titles; slli t1, a2, 2; add t0, t0, t1; lw a0, 0(t0); ret
5:  li      t0, UI_RPTR_PAGES; bgeu a2, t0, 6f
    la      t0, .Lui_rptr_titles; slli t1, a2, 2; add t0, t0, t1; lw a0, 0(t0); ret
6:  la      a0, .Lt_ota_status; ret

_ui_fmt_home_clock:
    addi    sp, sp, -16; sw ra, 12(sp); sw s0, 8(sp); sw s1, 4(sp)
    mv      s0, a0
    la      t0, .Lw_ts_ctx; lw t0, 0(t0); beqz t0, 1f
    lbu     t1, 17(t0); beqz t1, .Lufc_unk
1:  lw      t2, NODE_OFF_RTC_SEC(a1)
    /* v1.19 (#3966): RTC guard — require >= 2025-01-01 UTC (1735689600) */
    li      t0, 1735689600
    bgeu    t2, t0, .Lufc_kn
.Lufc_unk:
    li      t0, '-'; sb t0, 0(s0); sb t0, 1(s0); sb t0, 3(s0); sb t0, 4(s0)
    li      t0, ':'; sb t0, 2(s0); sb zero, 5(s0)
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret
.Lufc_kn:
    li      t0, 86400; remu t2, t2, t0
    la      t1, .Lw_tz_sec; lw t1, 0(t1); beqz t1, 2f
    lw      t1, 0(t1); add t2, t2, t1
    bgez    t2, 3f; add t2, t2, t0
3:  blt     t2, t0, 2f; sub t2, t2, t0
2:  li      t0, 3600; divu a1, t2, t0; remu t2, t2, t0
    li      t0, 60;   divu s1, t2, t0
    mv      a0, s0; call _fmt_2d
    li      a1, ':'; call _fmt_chr
    mv      a1, s1; call _fmt_2d
    lw      ra, 12(sp); lw s0, 8(sp); lw s1, 4(sp); addi sp, sp, 16; ret
