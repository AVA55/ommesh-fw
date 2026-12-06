/* ----------------------------------------------------------------------------
 * Formatters & Data Resolvers (Zero Mocks! Only a2..a7 held across call8!)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type _fmt_chr, @function
_fmt_chr:
    entry   sp, 32
    s8i     a3, a2, 0; addi a2, a2, 1
    movi    a8, 0; s8i a8, a2, 0
    retw.n
    .size _fmt_chr, .-_fmt_chr

    .align 4
    .type _fmt_cstr, @function
_fmt_cstr:
    entry   sp, 32
1:  l8ui    a8, a3, 0; s8i a8, a2, 0
    addi    a3, a3, 1; addi a2, a2, 1
    bnez    a8, 1b
    addi    a2, a2, -1
    retw.n
    .size _fmt_cstr, .-_fmt_cstr

    .align 4
    .type _fmt_utf8_trunc, @function
_fmt_utf8_trunc:
    entry   sp, 32
    beqz    a3, 3f
1:  l8ui    a8, a3, 0; beqz a8, 3f
    movi    a9, 1; movi a10, 0xC0; bltu a8, a10, 2f
    movi    a9, 2; movi a10, 0xE0; bltu a8, a10, 2f
    movi    a9, 3; movi a10, 0xF0; bltu a8, a10, 2f
    movi    a9, 4
2:  bltu    a4, a9, 3f
    sub     a4, a4, a9
4:  l8ui    a8, a3, 0; s8i a8, a2, 0
    addi    a3, a3, 1; addi a2, a2, 1
    addi    a9, a9, -1; bnez a9, 4b
    j       1b
3:  movi    a8, 0; s8i a8, a2, 0
    retw.n
    .size _fmt_utf8_trunc, .-_fmt_utf8_trunc

    .align 4
    .type _fmt_u32_p, @function
_fmt_u32_p:
    entry   sp, 48
    bnez    a3, 1f
    movi    a8, '0'; s8i a8, a2, 0; addi a2, a2, 1
    movi    a8, 0;   s8i a8, a2, 0; retw.n
1:  movi    a4, 0
2:  mov     a10, a3; movi a11, 10; call8 xt_ui_divmod32
    mov     a3, a10
    addi    a11, a11, '0'; add a8, sp, a4; s8i a11, a8, 0; addi a4, a4, 1
    bnez    a3, 2b
3:  addi    a4, a4, -1; add a8, sp, a4; l8ui a8, a8, 0
    s8i     a8, a2, 0; addi a2, a2, 1
    bnez    a4, 3b
    movi    a8, 0; s8i a8, a2, 0
    retw.n
    .size _fmt_u32_p, .-_fmt_u32_p

    .align 4
    .type _fmt_i32_p, @function
_fmt_i32_p:
    entry   sp, 32
    bgez    a3, 1f
    movi    a8, '-'; s8i a8, a2, 0; addi a2, a2, 1
    neg     a3, a3
1:  mov     a10, a2; mov a11, a3; call8 _fmt_u32_p
    mov     a2, a10
    retw.n
    .size _fmt_i32_p, .-_fmt_i32_p

    .align 4
    .type _fmt_2d, @function
_fmt_2d:
    entry   sp, 32
    mov     a10, a3; movi a11, 10; call8 xt_ui_divmod32
    addi    a10, a10, '0'; addi a11, a11, '0'
    s8i     a10, a2, 0; s8i a11, a2, 1
    movi    a8, 0; s8i a8, a2, 2
    addi    a2, a2, 2
    retw.n
    .size _fmt_2d, .-_fmt_2d

    .align 4
    .type _fmt_freq_mhz, @function
_fmt_freq_mhz:
    entry   sp, 32
    mov     a10, a3; movi a11, 1000; call8 xt_ui_divmod32
    movi    a11, 1000; call8 xt_ui_divmod32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    mov     a2, a10
    beqz    a4, .Lff_dn
    movi    a8, '.'; s8i a8, a2, 0; addi a2, a2, 1
    mov     a10, a4; movi a11, 100; call8 xt_ui_divmod32
    addi    a10, a10, '0'; s8i a10, a2, 0; addi a2, a2, 1; mov a4, a11
    mov     a10, a4; movi a11, 10;  call8 xt_ui_divmod32
    addi    a10, a10, '0'; s8i a10, a2, 0; addi a11, a11, '0'; s8i a11, a2, 1; addi a2, a2, 2
1:  addi    a8, a2, -1; l8ui a9, a8, 0; movi a10, '0'; bne a9, a10, 2f
    mov     a2, a8; j 1b
2:  movi    a8, 0; s8i a8, a2, 0
.Lff_dn:
    retw.n
    .size _fmt_freq_mhz, .-_fmt_freq_mhz

    .align 4
    .type _fmt_bw_khz, @function
_fmt_bw_khz:
    entry   sp, 32
    mov     a10, a3; movi a11, 100; call8 xt_ui_divmod32
    movi    a11, 10; call8 xt_ui_divmod32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    mov     a2, a10
    beqz    a4, 1f
    movi    a8, '.'; s8i a8, a2, 0; addi a4, a4, '0'; s8i a4, a2, 1
    movi    a8, 0;   s8i a8, a2, 2; addi a2, a2, 2
1:  retw.n
    .size _fmt_bw_khz, .-_fmt_bw_khz

    .align 4
    .type _fmt_ble_pin6, @function
_fmt_ble_pin6:
    entry   sp, 32
    movi    a3, 0
    movi    a8, g_ui_ble_pin
    beqz    a8, 1f; l32i a3, a8, 0
1:  mov     a10, a3; movi a11, 1000000; call8 xt_ui_divmod32
    mov     a3, a11
    movi    a4, 6
2:  mov     a10, a3; movi a11, 10; call8 xt_ui_divmod32
    mov     a3, a10
    addi    a11, a11, '0'; addi a4, a4, -1
    mov     a5, a4; movi a8, 3; bltu a4, a8, 3f; addi a5, a4, 1
3:  add     a5, a2, a5; s8i a11, a5, 0
    bnez    a4, 2b
    movi    a8, ' '; s8i a8, a2, 3
    movi    a8, 0;   s8i a8, a2, 7
    addi    a2, a2, 7
    retw.n
    .size _fmt_ble_pin6, .-_fmt_ble_pin6

    .align 4
    .type _fmt_volts, @function
_fmt_volts:
    entry   sp, 32
    bnez    a3, 1f
    movi    a8, 0; s8i a8, a2, 0; retw.n
1:  addi    a10, a3, 5; movi a11, 10; call8 xt_ui_divmod32
    movi    a11, 100; call8 xt_ui_divmod32
    mov     a5, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    mov     a2, a10
    movi    a8, '.'; s8i a8, a2, 0; addi a10, a2, 1; mov a11, a5; call8 _fmt_2d
    mov     a2, a10
    beqz    a4, 2f
    movi    a8, ' '; s8i a8, a2, 0; addi a2, a2, 1
2:  mov     a10, a2; movi a11, .Ls_v_cyr; call8 _fmt_cstr
    mov     a2, a10
    retw.n
    .size _fmt_volts, .-_fmt_volts

    .align 4
    .type _fmt_udeg, @function
_fmt_udeg:
    entry   sp, 32
    bgez    a3, 1f
    movi    a8, '-'; s8i a8, a2, 0; addi a2, a2, 1; neg a3, a3
1:  mov     a10, a3; movi a11, 1000000; call8 xt_ui_divmod32
    mov     a4, a10
    mov     a10, a11; movi a11, 10; call8 xt_ui_divmod32
    mov     a5, a10
    mov     a10, a2; mov a11, a4; call8 _fmt_u32_p
    mov     a2, a10
    movi    a8, '.'; s8i a8, a2, 0; addi a2, a2, 1
    movi    a6, 10000; movi a7, 5
2:  mov     a10, a5; mov a11, a6; call8 xt_ui_divmod32
    mov     a5, a11
    addi    a10, a10, '0'; s8i a10, a2, 0; addi a2, a2, 1
    mov     a10, a6; movi a11, 10; call8 xt_ui_divmod32
    mov     a6, a10
    addi    a7, a7, -1; bnez a7, 2b
    movi    a8, 0; s8i a8, a2, 0
    retw.n
    .size _fmt_udeg, .-_fmt_udeg

    .align 4
    .type _fmt_uptime, @function
_fmt_uptime:
    entry   sp, 32
    mov     a10, a3; movi a11, 60000; call8 xt_ui_divmod32
    mov     a4, a10
    movi    a8, 60; bgeu a4, a8, 1f
    mov     a10, a2; mov a11, a4; call8 _fmt_u32_p
    movi    a11, .Ls_m_cyr; call8 _fmt_cstr
    mov     a2, a10; retw.n
1:  movi    a8, 1440; bgeu a4, a8, 2f
    mov     a10, a4; movi a11, 60; call8 xt_ui_divmod32
    mov     a5, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    movi    a11, .Ls_h_sp_cyr; call8 _fmt_cstr
    mov     a11, a5; call8 _fmt_u32_p
    movi    a11, .Ls_m_cyr; call8 _fmt_cstr
    mov     a2, a10; retw.n
2:  mov     a10, a4; movi a11, 1440; call8 xt_ui_divmod32
    mov     a4, a10; mov a10, a11; movi a11, 60; call8 xt_ui_divmod32
    mov     a5, a10
    mov     a10, a2; mov a11, a4; call8 _fmt_u32_p
    movi    a11, .Ls_d_sp_cyr; call8 _fmt_cstr
    mov     a11, a5; call8 _fmt_u32_p
    movi    a11, .Ls_h_cyr; call8 _fmt_cstr
    mov     a2, a10; retw.n
    .size _fmt_uptime, .-_fmt_uptime

    .align 4
    .type _fmt_hex, @function
_fmt_hex:
    entry   sp, 32
    movi    a8, .Lhex_chars
1:  beqz    a4, 2f
    l8ui    a9, a3, 0; addi a3, a3, 1
    srli    a10, a9, 4; add a10, a8, a10; l8ui a10, a10, 0; s8i a10, a2, 0
    extui   a10, a9, 0, 4; add a10, a8, a10; l8ui a10, a10, 0; s8i a10, a2, 1
    addi    a2, a2, 2; addi a4, a4, -1; j 1b
2:  movi    a9, 0; s8i a9, a2, 0
    retw.n
    .size _fmt_hex, .-_fmt_hex

    .align 4
    .type _fmt_snr_q4, @function
_fmt_snr_q4:
    entry   sp, 32
    slli    a3, a3, 24; srai a3, a3, 24
    beqz    a3, 2f
    bltz    a3, 1f
    movi    a8, '+'; s8i a8, a2, 0; addi a2, a2, 1; j 2f
1:  movi    a8, '-'; s8i a8, a2, 0; addi a2, a2, 1; neg a3, a3
2:  movi    a8, 10; mull a3, a3, a8; srli a10, a3, 2; movi a11, 10; call8 xt_ui_divmod32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    mov     a2, a10
    movi    a8, '.'; s8i a8, a2, 0; addi a4, a4, '0'; s8i a4, a2, 1
    movi    a8, 0;   s8i a8, a2, 2; addi a2, a2, 2
    retw.n
    .size _fmt_snr_q4, .-_fmt_snr_q4

    .align 4
    .type _fmt_permille_pct, @function
_fmt_permille_pct:
    entry   sp, 32
    mov     a10, a3; movi a11, 10; call8 xt_ui_divmod32
    mov     a4, a11
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    mov     a2, a10
    movi    a8, '.'; s8i a8, a2, 0; addi a4, a4, '0'; s8i a4, a2, 1
    movi    a8, '%'; s8i a8, a2, 2; movi a8, 0; s8i a8, a2, 3; addi a2, a2, 3
    retw.n
    .size _fmt_permille_pct, .-_fmt_permille_pct

    .align 4
    .type _fmt_msg_ts, @function
_fmt_msg_ts:
    entry   sp, 32
    beqz    a4, .Lfts_e
    l32i    a5, a3, NODE_OFF_RTC_SEC
    beqz    a5, .Lfts_e
    bltu    a5, a4, .Lfts_e
    sub     a5, a5, a4
    movi    a8, 60; bgeu a5, a8, 1f
    mov     a10, a2; movi a11, .Ls_lt1m; call8 _fmt_cstr; mov a2, a10; retw.n
1:  movi    a8, 3600; bgeu a5, a8, 2f
    mov     a10, a5; movi a11, 60; call8 xt_ui_divmod32
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    movi    a11, .Ls_m_cyr; call8 _fmt_cstr; mov a2, a10; retw.n
2:  movi    a8, 86400; bgeu a5, a8, 3f
    mov     a10, a5; movi a11, 3600; call8 xt_ui_divmod32
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    movi    a11, .Ls_h_cyr; call8 _fmt_cstr; mov a2, a10; retw.n
3:  mov     a10, a5; movi a11, 86400; call8 xt_ui_divmod32
    mov     a11, a10; mov a10, a2; call8 _fmt_u32_p
    movi    a11, .Ls_d_cyr; call8 _fmt_cstr; mov a2, a10; retw.n
.Lfts_e:
    movi    a8, 0; s8i a8, a2, 0; retw.n
    .size _fmt_msg_ts, .-_fmt_msg_ts

    .align 4
    .type _ui_get_msg, @function
_ui_get_msg:
    entry   sp, 32
    movi    a8, g_ui_msg_count
    movi    a9, g_ui_msg_ring
    beqz    a8, .Lugm_fb; beqz a9, .Lugm_fb
    l32i    a6, a8, 0; beqz a6, .Lugm_fb
    mov     a7, a6; movi a8, UI_MSG_RING_CAP; bltu a7, a8, 1f; mov a7, a8
1:  bgeu    a2, a7, .Lugm_no
    addi    a8, a6, -1; sub a8, a8, a2; extui a8, a8, 0, 2
    movi    a6, UI_MSG_STRIDE; mull a8, a8, a6; add a9, a9, a8
    l8ui    a6, a9, UI_MSG_OFF_TEXT; beqz a6, .Lugm_no
    l32i    a6, a9, UI_MSG_OFF_TS; s32i a6, a5, 0
    addi    a6, a9, UI_MSG_OFF_FROM; s32i a6, a3, 0
    addi    a6, a9, UI_MSG_OFF_TEXT; s32i a6, a4, 0
    mov     a2, a7; retw.n
.Lugm_fb:
    bnez    a2, .Lugm_no
    movi    a9, g_last_msg_text; beqz a9, .Lugm_no
    l8ui    a6, a9, 0; beqz a6, .Lugm_no
    s32i    a9, a4, 0
    movi    a8, g_last_msg_from; bnez a8, 2f; movi a8, .Ls_empty
2:  s32i    a8, a3, 0
    movi    a6, 0; movi a8, g_last_msg_ts; beqz a8, 3f; l32i a6, a8, 0
3:  s32i    a6, a5, 0
    movi    a2, 1; retw.n
.Lugm_no:
    movi    a2, 0; retw.n
    .size _ui_get_msg, .-_ui_get_msg

    .align 4
    .type _fmt_nbr_entry, @function
_fmt_nbr_entry:
    entry   sp, 32
    movi    a8, NEIGHBOR_STRIDE; mull a8, a3, a8
    addi    a9, a2, NODE_OFF_NEIGHBORS; add a7, a9, a8
    movi    a8, 0

    movi    a9, g_comp_contact_cnt
    movi    a10, g_comp_contacts
    beqz    a9, .Lfne_rv; beqz a10, .Lfne_rv
    l32i    a9, a9, 0; movi a11, 128; bltu a9, a11, 1f; mov a9, a11
1:  movi    a11, 0
2:  bgeu    a11, a9, .Lfne_rv
    l32i    a12, a10, 0; l32i a13, a7, 0; bne a12, a13, 3f
    l32i    a12, a10, 4; l32i a13, a7, 4; bne a12, a13, 3f
    l8ui    a12, a10, 32; beqz a12, 3f
    addi    a8, a10, 32; j .Lfne_l
3:  addi    a10, a10, COMP_CONT_STRIDE_UI; addi a11, a11, 1; j 2b

.Lfne_rv:
    l8ui    a9, a7, 40; beqz a9, .Lfne_l; addi a8, a7, 40
.Lfne_l:
    beqz    a8, .Lfne_hx
    mov     a10, a4; mov a11, a8
    movi    a12, 14; beqz a6, 4f; movi a12, 18
4:  call8   _fmt_utf8_trunc
    beqz    a6, .Lfne_r
    sub     a9, a10, a4; movi a11, 11; bgeu a9, a11, .Lfne_r
    movi    a11, .Ls_dot_id; call8 _fmt_cstr
    mov     a11, a7; movi a12, 2; call8 _fmt_hex
    j       .Lfne_r
.Lfne_hx:
    mov     a10, a4; movi a11, .Ls_id_pfx; call8 _fmt_cstr
    mov     a11, a7; movi a12, 2; call8 _fmt_hex
.Lfne_r:
    mov     a10, a5
    beqz    a6, .Lfne_rc
    l8ui    a11, a7, 38; call8 _fmt_u32_p
    movi    a11, .Ls_hop_dot; call8 _fmt_cstr
.Lfne_rc:
    l8ui    a11, a7, 36; slli a11, a11, 24; srai a11, a11, 24
    call8   _fmt_snr_q4
    movi    a11, .Ls_db_sp; call8 _fmt_cstr
    retw.n
    .size _fmt_nbr_entry, .-_fmt_nbr_entry

    .align 4
    .type _fmt_noise, @function
_fmt_noise:
    entry   sp, 32
    mov     a10, a2; movi a11, .Ls_shum_sp; call8 _fmt_cstr
    mov     a2, a10
    movi    a11, 0; movi a8, g_ui_noise_dbm; beqz a8, 1f
    l16ui   a11, a8, 0; slli a11, a11, 16; srai a11, a11, 16
1:  bnez    a11, 2f
    mov     a10, a2; movi a11, .Ls_dash2; call8 _fmt_cstr; mov a2, a10; j 3f
2:  mov     a10, a2; call8 _fmt_i32_p; mov a2, a10
3:  beqz    a3, 4f
    mov     a10, a2; movi a11, .Ls_sp_dbm; call8 _fmt_cstr; mov a2, a10
4:  retw.n
    .size _fmt_noise, .-_fmt_noise

    .align 4
    .type _fmt_rssi_lbl, @function
_fmt_rssi_lbl:
    entry   sp, 32
    movi    a5, 0; movi a8, g_ui_last_rssi; beqz a8, 1f
    l16ui   a5, a8, 0; slli a5, a5, 16; srai a5, a5, 16
1:  bnez    a5, 2f
    l32i    a8, a3, NODE_OFF_NEIGHBOR_COUNT; beqz a8, .Lfrl_nr
    addi    a8, a3, NODE_OFF_NEIGHBORS; l8ui a5, a8, 37; beqz a5, .Lfrl_nr
    neg     a5, a5
2:  mov     a10, a2
    movi    a11, .Ls_rssi_nosp; beqz a4, 3f; movi a11, .Ls_rssi_sp
3:  call8   _fmt_cstr
    mov     a11, a5; call8 _fmt_i32_p
    movi    a11, .Ls_sp_rxtx; beqz a4, 4f; movi a11, .Ls_dot_rxtx
4:  call8   _fmt_cstr; mov a2, a10; retw.n
.Lfrl_nr:
    mov     a10, a2; movi a11, .Ls_rx_sl_tx; call8 _fmt_cstr; mov a2, a10; retw.n
    .size _fmt_rssi_lbl, .-_fmt_rssi_lbl

    .align 4
    .type _fmt_airtime_val, @function
_fmt_airtime_val:
    entry   sp, 32
    movi    a11, 0; movi a8, g_ui_air_tx_permille; beqz a8, 1f; l16ui a11, a8, 0
1:  mov     a10, a2; call8 _fmt_permille_pct
    movi    a11, .Ls_sl_sp; call8 _fmt_cstr
    movi    a11, 0; movi a8, g_ui_air_rx_permille; beqz a8, 2f; l16ui a11, a8, 0
2:  call8   _fmt_permille_pct; mov a2, a10; retw.n
    .size _fmt_airtime_val, .-_fmt_airtime_val

    .align 4
    .type _fmt_powersave_val, @function
_fmt_powersave_val:
    entry   sp, 32
    l16ui   a8, a3, NODE_OFF_FLAGS; extui a8, a8, 1, 1; bnez a8, 1f
    mov     a10, a2; movi a11, .Ls_off_ru; call8 _fmt_cstr; mov a2, a10; retw.n
1:  movi    a4, 0; movi a8, g_ui_sleep_pct; beqz a8, 2f; l8ui a4, a8, 0
2:  bnez    a4, 3f
    mov     a10, a2; movi a11, .Ls_on_ru; call8 _fmt_cstr; mov a2, a10; retw.n
3:  mov     a10, a2; movi a11, .Ls_son_sp; call8 _fmt_cstr
    mov     a11, a4; call8 _fmt_u32_p
    movi    a11, '%'; call8 _fmt_chr; mov a2, a10; retw.n
    .size _fmt_powersave_val, .-_fmt_powersave_val

    .align 4
    .type _fmt_duty_val, @function
_fmt_duty_val:
    entry   sp, 32
    movi    a11, 0; movi a8, g_ui_duty_pct; beqz a8, 1f; l8ui a11, a8, 0
1:  bnez    a11, 2f
    mov     a10, a2; movi a11, .Ls_off_ru; call8 _fmt_cstr; mov a2, a10; retw.n
2:  mov     a10, a2; call8 _fmt_u32_p; movi a11, '%'; call8 _fmt_chr; mov a2, a10; retw.n
    .size _fmt_duty_val, .-_fmt_duty_val

    .align 4
    .type _ui_gps_info, @function
_ui_gps_info:
    entry   sp, 32
    movi    a4, 0; movi a8, g_ui_gps_valid; beqz a8, 1f; l8ui a4, a8, 0
1:  movi    a9, 0xFF; bne a4, a9, 2f
    mov     a10, a3; movi a11, .Ls_gps_off; call8 _fmt_cstr; movi a2, 2; retw.n
2:  l32i    a8, a2, NODE_OFF_LAT; l32i a9, a2, NODE_OFF_LON
    or      a8, a8, a9; or a8, a8, a4; bnez a8, 3f
    mov     a10, a3; movi a11, .Ls_gps_search; call8 _fmt_cstr; movi a2, 0; retw.n
3:  movi    a11, 0; movi a8, g_ui_gps_sats; beqz a8, 4f; l8ui a11, a8, 0
4:  beqz    a11, 5f
    mov     a10, a3; call8 _fmt_u32_p; movi a11, .Ls_sats_3d; call8 _fmt_cstr; movi a2, 1; retw.n
5:  mov     a10, a3; movi a11, .Ls_fix_3d; call8 _fmt_cstr; movi a2, 1; retw.n
    .size _ui_gps_info, .-_ui_gps_info

    .align 4
    .type _ui_ota_info, @function
_ui_ota_info:
    entry   sp, 32
    movi    a6, 0; movi a8, g_ui_ota_done;  beqz a8, 1f; l32i a6, a8, 0
1:  movi    a7, 0; movi a8, g_ui_ota_total; beqz a8, 2f; l32i a7, a8, 0
2:  bnez    a2, 3f
    beqz    a7, 3f; movi a2, OTA_UI_RECEIVING
3:  movi    a8, OTA_UI_VERIFYING; beq a2, a8, 4f
    movi    a8, OTA_UI_READY;     bne a2, a8, 5f
4:  bnez    a6, 5f; mov a6, a7
5:  beqz    a7, 6f; bltu a6, a7, 6f; mov a6, a7
6:  s32i    a6, a3, 0; s32i a7, a4, 0
    movi    a8, g_ui_ota_ver; beqz a8, 7f
    l8ui    a9, a8, 0; bnez a9, 8f
7:  movi    a8, .Ls_fw_brand
8:  s32i    a8, a5, 0
    movi    a8, OTA_UI_RECEIVING; beq a2, a8, 10f
    movi    a8, OTA_UI_VERIFYING; beq a2, a8, 11f
    movi    a8, OTA_UI_READY;     beq a2, a8, 12f
    movi    a8, OTA_UI_ERROR;     beq a2, a8, 13f
    movi    a2, .Ls_ota_idle; retw.n
10: movi    a2, .Ls_ota_rcv; retw.n
11: movi    a2, .Ls_ota_vfy; retw.n
12: movi    a2, .Ls_ota_rdy; retw.n
13: movi    a2, .Ls_ota_err; retw.n
    .size _ui_ota_info, .-_ui_ota_info

    .align 4
    .type _ui_ota_chk_info, @function
_ui_ota_chk_info:
    entry   sp, 32
    movi    a6, 0; movi a8, g_ui_ota_chk; beqz a8, 1f; l8ui a6, a8, 0
1:  movi    a7, 0; movi a8, g_ui_ota_src; beqz a8, 2f
    l8ui    a9, a8, 0; beqz a9, 2f; mov a7, a8
2:  movi    a9, 0; movi a8, g_ui_ota_ver; beqz a8, 3f
    l8ui    a10, a8, 0; beqz a10, 3f; mov a9, a8
3:  movi    a8, OTA_CHK_CHECKING;   beq a6, a8, .Luc_chk
    movi    a8, OTA_CHK_NO_ROOT;    beq a6, a8, .Luc_noroot
    movi    a8, OTA_CHK_NO_RPTR;    beq a6, a8, .Luc_norptr
    movi    a8, OTA_CHK_UP_TO_DATE; beq a6, a8, .Luc_ok
    movi    a8, OTA_CHK_NO_REPLY;   beq a6, a8, .Luc_noreply
    movi    a8, OTA_CHK_FETCHING;   beq a6, a8, .Luc_fetch
    movi    a8, OTA_CHK_UNAVAIL;    beq a6, a8, .Luc_unavail
    movi    a8, OTA_CHK_TOO_LARGE;  beq a6, a8, .Luc_large
    movi    a8, OTA_CHK_AVAILABLE;  beq a6, a8, .Luc_avail
    movi    a8, .Ls_ota_idle;    s32i a8, a2, 0
    movi    a8, .Ls_lbl_fw;      s32i a8, a3, 0
    movi    a8, .Ls_fw_passport; s32i a8, a4, 0
    movi    a2, 1; retw.n
.Luc_chk:
    movi    a8, .Ls_ota_vfy;  s32i a8, a2, 0
    movi    a8, .Ls_lbl_src;  s32i a8, a3, 0
    bnez    a7, 4f; movi a7, .Ls_val_lora
4:  s32i    a7, a4, 0; movi a2, 0; retw.n
.Luc_noroot:
    movi    a8, .Ls_ota_no_root;  s32i a8, a2, 0
    movi    a8, .Ls_lbl_key;      s32i a8, a3, 0
    movi    a8, .Ls_val_ota_root; s32i a8, a4, 0
    movi    a2, 1; retw.n
.Luc_norptr:
    movi    a8, .Ls_ota_no_rptr; s32i a8, a2, 0
    movi    a8, .Ls_lbl_air;     s32i a8, a3, 0
    movi    a8, .Ls_adv_0hop;    s32i a8, a4, 0
    movi    a2, 1; retw.n
.Luc_ok:
    movi    a8, .Ls_ota_uptodate; s32i a8, a2, 0
    movi    a8, .Lt_c_home;       s32i a8, a3, 0
    bnez    a7, 5f; movi a7, .Ls_fw_passport
5:  s32i    a7, a4, 0; movi a2, 1; retw.n
.Luc_noreply:
    movi    a8, .Ls_ota_noreply; s32i a8, a2, 0
    movi    a8, .Lt_c_home;      s32i a8, a3, 0
    bnez    a7, 6f; movi a7, .Ls_dash2
6:  s32i    a7, a4, 0; movi a2, 1; retw.n
.Luc_fetch:
    movi    a8, .Ls_ota_fetching; s32i a8, a2, 0
    movi    a8, .Ls_lbl_retry;    s32i a8, a3, 0
    movi    a8, .Ls_val_1min;     s32i a8, a4, 0
    movi    a2, 1; retw.n
.Luc_unavail:
    movi    a8, .Ls_ota_unavail; s32i a8, a2, 0
    movi    a8, .Lt_c_home;      s32i a8, a3, 0
    bnez    a7, 7f; movi a7, .Ls_val_no_ota
7:  s32i    a7, a4, 0; movi a2, 1; retw.n
.Luc_large:
    movi    a8, .Ls_ota_toolarge; s32i a8, a2, 0
    movi    a8, .Ls_lbl_src;      s32i a8, a3, 0
    movi    a8, .Ls_val_usb_ble;  s32i a8, a4, 0
    movi    a2, 1; retw.n
.Luc_avail:
    movi    a8, .Ls_ota_avail; s32i a8, a2, 0
    movi    a8, .Ls_lbl_ver;   s32i a8, a3, 0
    bnez    a9, 8f; movi a9, .Ls_val_usb_ble
8:  s32i    a9, a4, 0; movi a2, 1; retw.n
    .size _ui_ota_chk_info, .-_ui_ota_chk_info

    .align 4
    .type _ui_adv_comp_sub, @function
_ui_adv_comp_sub:
    entry   sp, 16
    movi    a8, g_ui_adv_feedback; beqz a8, 1f
    l8ui    a8, a8, 0; beqz a8, 1f
    movi    a2, .Ls_adv_sent; retw.n
1:  movi    a2, .Ls_adv_0hop; retw.n
    .size _ui_adv_comp_sub, .-_ui_adv_comp_sub

    .align 4
    .type _fmt_ota_right, @function
_fmt_ota_right:
    entry   sp, 32
    movi    a8, OTA_UI_ERROR; bne a3, a8, 1f
    movi    a6, 0; movi a8, g_ui_ota_err; beqz a8, 2f; l32i a6, a8, 0
2:  beqz    a6, 3f
    mov     a10, a2; movi a11, .Ls_err_hash; call8 _fmt_cstr
    mov     a11, a6; call8 _fmt_u32_p; mov a2, a10; retw.n
3:  mov     a10, a2; movi a11, .Ls_sboy; call8 _fmt_cstr; mov a2, a10; retw.n
1:  movi    a11, 0; beqz a5, 4f
    mov     a10, a4; movi a11, 100; mov a12, a5; call8 xt_mul_div32
    mov     a11, a10; movi a8, 100; bltu a11, a8, 4f; mov a11, a8
4:  mov     a10, a2; call8 _fmt_u32_p
    movi    a11, '%'; call8 _fmt_chr; mov a2, a10; retw.n
    .size _fmt_ota_right, .-_fmt_ota_right

/* ----------------------------------------------------------------------------
 * Graphical Icons & Widgets (stack-saved loop counters across call8!)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type _ui_isqrt, @function
_ui_isqrt:
    entry   sp, 32
    movi    a3, 0
    movi    a4, (1 << 14)
1:  bltu    a2, a4, 11f; j 2f
11: srli    a4, a4, 2; j 1b
2:  beqz    a4, 4f
    add     a5, a3, a4
    bltu    a2, a5, 3f
    sub     a2, a2, a5; srli a3, a3, 1; add a3, a3, a4; j 5f
3:  srli    a3, a3, 1
5:  srli    a4, a4, 2; j 2b
4:  mov     a2, a3
    retw.n
    .size _ui_isqrt, .-_ui_isqrt

    .align 4
    .type _cv_icon_ble, @function
_cv_icon_ble:
    entry   sp, 48                      /* [0]=col, [4]=row, [16..47]=spill */
    l16ui   a6, a2, CV_FG; l16ui a7, a2, CV_BG
    l8ui    a8, a2, CV_MODE; movi a9, 1; bltu a8, a9, 1f; movi a9, 3; bgeu a8, a9, 1f
    movi    a6, COL_TFT_BLE; movi a7, COL_TFT_FG
1:  bnez    a5, .Lble_bg
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, 7; movi a14, 9; mov a15, a6; call8 _cv_round_fill
    movi    a5, .Lglyph_ble_5x7
    movi    a8, 0; s32i a8, sp, 0
2:  movi    a9, 0; s32i a9, sp, 4
3:  l32i    a8, sp, 0; l32i a9, sp, 4
    add     a10, a5, a8; l8ui a10, a10, 0
    ssr     a9; srl a10, a10; extui a10, a10, 0, 1; beqz a10, 4f
    mov     a10, a2; addi a11, a3, 1; add a11, a11, a8; addi a12, a4, 1; add a12, a12, a9; mov a13, a7; call8 _cv_pset
4:  l32i    a9, sp, 4; addi a9, a9, 1; s32i a9, sp, 4
    movi    a10, 7; bltu a9, a10, 3b
    l32i    a8, sp, 0; addi a8, a8, 1; s32i a8, sp, 0
    movi    a10, 5; bltu a8, a10, 2b
    retw.n
.Lble_bg:
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, 14; movi a14, 16; mov a15, a6; call8 _cv_round_fill
    l8ui    a6, a2, CV_SCALE; movi a9, 2; s8i a9, a2, CV_SCALE
    mov     a10, a2; addi a11, a3, 2; addi a12, a4, 1; movi a13, .Lglyph_ble_5x7; mov a14, a7; call8 _cv_draw_glyph
    s8i     a6, a2, CV_SCALE
    retw.n
    .size _cv_icon_ble, .-_cv_icon_ble

    .align 4
    .type _cv_icon_env, @function
_cv_icon_env:
    entry   sp, 48                      /* [0]=dy, [4]=steps, [8]=dx, [16..47]=spill */
    beqz    a7, .Lenv_em
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6; l16ui a15, a2, CV_ACC; call8 _cv_round_fill
    l16ui   a7, a2, CV_BG
    l8ui    a8, a2, CV_MODE; movi a9, 1; bltu a8, a9, .Lenv_fl; movi a9, 3; bgeu a8, a9, .Lenv_fl
    movi    a7, COL_TFT_DARKTXT; j .Lenv_fl
.Lenv_em:
    l16ui   a7, a2, CV_FG
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6; mov a15, a7; call8 _cv_stroke_round
.Lenv_fl:
    srli    a6, a6, 1
    srli    a5, a5, 1
    addi    a8, a5, -2
    movi    a9, 2; blt a8, a9, .Lenv_dn
    s32i    a8, sp, 4                   /* steps */
    movi    a9, 0; s32i a9, sp, 8       /* dx */
1:  l32i    a8, sp, 4; l32i a9, sp, 8
    bltu    a8, a9, .Lenv_dn
    mull    a10, a9, a6; mov a11, a8; call8 xt_ui_divmod32
    s32i    a10, sp, 0
    l32i    a9, sp, 8
    mov     a12, a10; add a12, a12, a4; addi a12, a12, 2
    addi    a11, a3, 2; add a11, a11, a9; mov a10, a2; mov a13, a7; call8 _cv_pset
    movi    a10, 14; bltu a5, a10, 2f
    l32i    a12, sp, 0; l32i a9, sp, 8
    add     a12, a12, a4; addi a12, a12, 3
    addi    a11, a3, 2; add a11, a11, a9; mov a10, a2; mov a13, a7; call8 _cv_pset
2:  l32i    a12, sp, 0; l32i a9, sp, 8
    add     a12, a12, a4; addi a12, a12, 2
    slli    a11, a5, 1; add a11, a3, a11; addi a11, a11, -3; sub a11, a11, a9
    mov     a10, a2; mov a13, a7; call8 _cv_pset
    movi    a10, 14; bltu a5, a10, 3f
    l32i    a12, sp, 0; l32i a9, sp, 8
    add     a12, a12, a4; addi a12, a12, 3
    slli    a11, a5, 1; add a11, a3, a11; addi a11, a11, -3; sub a11, a11, a9
    mov     a10, a2; mov a13, a7; call8 _cv_pset
3:  l32i    a9, sp, 8; addi a9, a9, 1; s32i a9, sp, 8; j 1b
.Lenv_dn:
    retw.n
    .size _cv_icon_env, .-_cv_icon_env

    .align 4
    .type _cv_icon_beacon, @function
_cv_icon_beacon:
    /* [0]=rr, [4]=half_dy, [8]=dx, [12]=mast_w, [16]=ring_idx, [20]=dy, [32..63]=spill */
    entry   sp, 64
    l16ui   a7, a2, CV_ACC
    movi    a8, 1; movi a9, 14; bltu a5, a9, 1f; movi a8, 2
1:  s32i    a8, sp, 12
    srli    a9, a8, 1; sub a11, a3, a9; mov a10, a2; mov a12, a4; mov a13, a8; addi a14, a5, 1; mov a15, a7; call8 _cv_fill_rect
    movi    a13, 3; movi a9, 14; bltu a5, a9, 2f; movi a13, 5
2:  srli    a9, a13, 1; sub a11, a3, a9; sub a12, a4, a9; mov a10, a2; mov a14, a13; mov a15, a7; call8 _cv_fill_rect
    mov     a10, a5; movi a11, 3; call8 xt_ui_divmod32
    movi    a9, 3; bgeu a10, a9, 3f; mov a10, a9
3:  l32i    a14, sp, 12
    slli    a13, a10, 1; addi a13, a13, 1; sub a11, a3, a10; add a12, a4, a5; mov a10, a2; mov a15, a7; call8 _cv_fill_rect

    l16ui   a7, a2, CV_FG
    movi    a8, 0; s32i a8, sp, 16
.Lbc_rg:
    l32i    a8, sp, 16
    movi    a9, 2; beqz a6, 4f; movi a9, 3
4:  bgeu    a8, a9, .Lbc_dn
    movi    a9, 32; mull a9, a8, a9; addi a9, a9, 50; mull a10, a5, a9; movi a11, 100; call8 xt_ui_divmod32
    movi    a9, 3; bgeu a10, a9, 5f; mov a10, a9
5:  s32i    a10, sp, 0
    movi    a9, 58; mull a10, a10, a9; movi a11, 100; call8 xt_ui_divmod32
    s32i    a10, sp, 4
    neg     a9, a10; s32i a9, sp, 20
.Lbc_dy:
    l32i    a9, sp, 20; l32i a10, sp, 4; blt a10, a9, .Lbc_nrg
    l32i    a10, sp, 0; mull a10, a10, a10; mull a11, a9, a9; sub a10, a10, a11
    bgez    a10, 6f; movi a10, 0
6:  call8   _ui_isqrt
    s32i    a10, sp, 8
    l32i    a9, sp, 20
    sub     a11, a3, a10; add a12, a4, a9; mov a10, a2; mov a13, a7; call8 _cv_pset
    l32i    a11, sp, 8; l32i a9, sp, 20
    add     a11, a3, a11; add a12, a4, a9; mov a10, a2; mov a13, a7; call8 _cv_pset
    l32i    a9, sp, 20; addi a9, a9, 1; s32i a9, sp, 20; j .Lbc_dy
.Lbc_nrg:
    l32i    a8, sp, 16; addi a8, a8, 1; s32i a8, sp, 16; j .Lbc_rg
.Lbc_dn:
    retw.n
    .size _cv_icon_beacon, .-_cv_icon_beacon

    .align 4
    .type _cv_sat, @function
_cv_sat:
    entry   sp, 48                      /* [0]=dx, [4]=i, [16..47]=spill */
    l16ui   a15, a2, CV_ACC; movi a13, 3; movi a8, 14; bltu a5, a8, 1f; movi a13, 4
1:  addi    a11, a3, 1; add a12, a4, a5; sub a12, a12, a13; addi a12, a12, -1; mov a14, a13; mov a10, a2; call8 _cv_fill_rect
    l16ui   a6, a2, CV_FG; srli a7, a5, 1; movi a8, 4; bgeu a7, a8, 2f; mov a7, a8
2:  movi    a8, 0; s32i a8, sp, 4
3:  l32i    a8, sp, 4; bltu a7, a8, 4f
    mull    a10, a7, a7; mull a11, a8, a8; sub a10, a10, a11; call8 _ui_isqrt; s32i a10, sp, 0
    l32i    a8, sp, 4
    add     a12, a4, a5; addi a12, a12, -3; sub a12, a12, a10
    addi    a11, a3, 2; add a11, a11, a8; mov a10, a2; mov a13, a6; call8 _cv_pset
    l32i    a11, sp, 0; l32i a8, sp, 4
    addi    a11, a11, 2; add a11, a11, a3
    add     a12, a4, a5; addi a12, a12, -3; sub a12, a12, a8; mov a10, a2; mov a13, a6; call8 _cv_pset
    l32i    a8, sp, 4; addi a8, a8, 1; s32i a8, sp, 4; j 3b
4:  addi    a7, a5, -3; movi a8, 0; s32i a8, sp, 4
5:  l32i    a8, sp, 4; bltu a7, a8, 6f
    mull    a10, a7, a7; mull a11, a8, a8; sub a10, a10, a11; call8 _ui_isqrt; s32i a10, sp, 0
    l32i    a8, sp, 4
    add     a12, a4, a5; addi a12, a12, -3; sub a12, a12, a10
    addi    a11, a3, 2; add a11, a11, a8; mov a10, a2; mov a13, a6; call8 _cv_pset
    l32i    a11, sp, 0; l32i a8, sp, 4
    addi    a11, a11, 2; add a11, a11, a3
    add     a12, a4, a5; addi a12, a12, -3; sub a12, a12, a8; mov a10, a2; mov a13, a6; call8 _cv_pset
    l32i    a8, sp, 4; addi a8, a8, 1; s32i a8, sp, 4; j 5b
6:  retw.n
    .size _cv_sat, .-_cv_sat

    .align 4
    .type _cv_hold_pill, @function
_cv_hold_pill:
    entry   sp, 48                      /* [0]=pad, [4]=fg_in, [16..47]=spill */
    l8ui    a7, a2, CV_SCALE
    mov     a10, a6; mov a11, a7; call8 _cv_utf8_width
    movi    a8, 5; mull a8, a8, a7; s32i a8, sp, 0
    add     a13, a8, a5; add a13, a13, a10; add a13, a13, a8
    l16ui   a9, a2, CV_W; sub a9, a9, a3; blt a13, a9, 1f; mov a13, a9
1:  l16ui   a15, a2, CV_FG; l16ui a9, a2, CV_BG
    l8ui    a10, a2, CV_MODE; movi a11, 1; bltu a10, a11, 2f; movi a11, 3; bgeu a10, a11, 2f
    l16ui   a15, a2, CV_ACC; movi a9, COL_TFT_DARKTXT
2:  s32i    a9, sp, 4
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a14, a5; call8 _cv_round_fill

    l32i    a8, sp, 0; l32i a9, sp, 4
    addi    a13, a5, -4; movi a10, 5; bgeu a13, a10, 3f; mov a13, a10
3:  add     a11, a3, a8; sub a12, a5, a13; srli a12, a12, 1; add a12, a4, a12
    mov     a10, a2; mov a14, a13; mov a15, a9; call8 _cv_stroke_round

    l32i    a8, sp, 0; l32i a9, sp, 4
    movi    a13, 3; movi a10, 16; bgeu a5, a10, 4f; movi a13, 1
4:  addi    a11, a5, -4; movi a10, 5; bgeu a11, a10, 5f; mov a11, a10
5:  sub     a11, a11, a13; srli a11, a11, 1; add a11, a11, a3; add a11, a11, a8
    sub     a12, a5, a13; srli a12, a12, 1; add a12, a4, a12
    mov     a10, a2; mov a14, a13; mov a15, a9; call8 _cv_fill_rect

    l32i    a8, sp, 0; l32i a9, sp, 4
    movi    a10, 7; mull a10, a10, a7; sub a12, a5, a10; srli a12, a12, 1; add a12, a4, a12
    add     a11, a3, a8; add a11, a11, a5
    mov     a10, a2; mov a13, a6; mov a14, a9; call8 _cv_text_col
    retw.n
    .size _cv_hold_pill, .-_cv_hold_pill

    .align 4
    .type _cv_progress, @function
_cv_progress:
    entry   sp, 48                      /* [0]=w, [4]=h, [16..47]=spill */
    extui   a8, a5, 0, 16; s32i a8, sp, 0
    srli    a9, a5, 16;    s32i a9, sp, 4
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a8; mov a14, a9; l16ui a15, a2, CV_FG
    call8   _cv_stroke_round
    beqz    a7, .Lpg_dn
    bltu    a6, a7, 1f; mov a6, a7
1:  l32i    a8, sp, 0
    addi    a11, a8, -6; movi a10, 2; blt a11, a10, .Lpg_dn
    mov     a10, a6; mov a12, a7; call8 xt_mul_div32
    beqz    a10, .Lpg_dn
    mov     a13, a10
    l32i    a9, sp, 4
    addi    a14, a9, -6; movi a10, 2; bge a14, a10, 2f; mov a14, a10
2:  mov     a10, a2; addi a11, a3, 3; addi a12, a4, 3; l16ui a15, a2, CV_ACC
    call8   _cv_fill_rect
.Lpg_dn:
    retw.n
    .size _cv_progress, .-_cv_progress

    .align 4
    .type _resolve_title, @function
_resolve_title:
    entry   sp, 32
    movi    a8, UI_PAGE_OTA_PROMPT; bne a4, a8, 1f; movi a2, .Lt_ota_prompt; retw.n
1:  movi    a8, UI_PAGE_BLE_PIN;    bne a4, a8, 2f; movi a2, .Lt_ble_pin; retw.n
2:  movi    a8, UI_PAGE_OTA_STATUS; bne a4, a8, 3f; movi a2, .Lt_ota_status; retw.n
3:  bnez    a4, 4f
    addi    a8, a2, NODE_OFF_NAME; l8ui a9, a8, 0; beqz a9, 4f
    mov     a2, a8; retw.n
4:  beqz    a3, 5f
    movi    a8, UI_COMP_PAGES; bgeu a4, a8, 6f
    movi    a8, .Lui_comp_titles; addx4 a8, a4, a8; l32i a2, a8, 0; retw.n
5:  movi    a8, UI_RPTR_PAGES; bgeu a4, a8, 6f
    movi    a8, .Lui_rptr_titles; addx4 a8, a4, a8; l32i a2, a8, 0; retw.n
6:  movi    a2, .Lt_ota_status; retw.n
    .size _resolve_title, .-_resolve_title

    .align 4
    .type _ui_fmt_home_clock, @function
_ui_fmt_home_clock:
    entry   sp, 32
    movi    a8, g_ts_ctx; beqz a8, 1f
    l8ui    a9, a8, 17; beqz a9, .Lufc_unk
1:  l32i    a4, a3, NODE_OFF_RTC_SEC
    /* v1.19 (#3966): RTC guard — require >= 2025-01-01 UTC (1735689600) */
    movi    a8, 1735689600
    bgeu    a4, a8, .Lufc_kn
.Lufc_unk:
    movi    a8, '-'; s8i a8, a2, 0; s8i a8, a2, 1; s8i a8, a2, 3; s8i a8, a2, 4
    movi    a8, ':'; s8i a8, a2, 2; movi a8, 0; s8i a8, a2, 5
    retw.n
.Lufc_kn:
    mov     a10, a4; movi a11, 86400; call8 xt_ui_divmod32
    mov     a4, a11
    movi    a8, g_comp_tz_sec; beqz a8, 2f
    l32i    a8, a8, 0; movi a9, 86400; add a4, a4, a8
    bgez    a4, 3f; add a4, a4, a9
3:  blt     a4, a9, 2f; sub a4, a4, a9
2:  mov     a10, a4; movi a11, 3600; call8 xt_ui_divmod32
    mov     a5, a10; mov a10, a11; movi a11, 60; call8 xt_ui_divmod32
    mov     a6, a10
    mov     a10, a2; mov a11, a5; call8 _fmt_2d
    movi    a11, ':'; call8 _fmt_chr
    mov     a11, a6; call8 _fmt_2d
    retw.n
    .size _ui_fmt_home_clock, .-_ui_fmt_home_clock
