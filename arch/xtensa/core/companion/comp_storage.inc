/* ============================================================================
 * Companion MCRS/MCLG Flash Loader (ESP32-S3)
 * ============================================================================ */
    .align 4
    .type cpk_match_pfx, @function
cpk_match_pfx:
    entry   sp, 16
1:  l8ui    a8, a3, 0; beqz a8, 2f
    l8ui    a9, a2, 0; bne a8, a9, 3f
    addi    a3, a3, 1; addi a2, a2, 1; j 1b
2:  retw.n
3:  movi    a2, 0; retw.n
    .size cpk_match_pfx, .-cpk_match_pfx

    .align 4
    .type cpk_parse_scaled, @function
cpk_parse_scaled:
    entry   sp, 32
    mov     a4, a2; mov a5, a3; movi a6, 0; movi a7, 10
1:  l8ui    a8, a4, 0; addi a9, a8, -'0'; bgeu a9, a7, 2f
    mull    a6, a6, a7; add a6, a6, a9; addi a4, a4, 1; j 1b
2:  mull    a6, a6, a5; movi a9, '.'; bne a8, a9, 4f; addi a4, a4, 1
3:  mov     a10, a5; movi a11, 10; call8 xt_udiv32; mov a5, a10; beqz a5, 4f
    l8ui    a8, a4, 0; addi a4, a4, 1; addi a9, a8, -'0'; bgeu a9, a7, 4f
    mull    a9, a9, a5; add a6, a6, a9; j 3b
4:  mov     a2, a6; retw.n
    .size cpk_parse_scaled, .-cpk_parse_scaled

    .align 4
    .type cpk_parse_i32, @function
cpk_parse_i32:
    entry   sp, 16
    mov     a3, a2; movi a2, 0; movi a4, 0; movi a5, 10
    l8ui    a8, a3, 0; movi a9, '-'; bne a8, a9, 1f; movi a4, 1; addi a3, a3, 1
1:  l8ui    a8, a3, 0; addi a3, a3, 1; addi a9, a8, -'0'; bgeu a9, a5, 2f
    mull    a2, a2, a5; add a2, a2, a9; j 1b
2:  beqz    a4, 3f; neg a2, a2
3:  retw.n
    .size cpk_parse_i32, .-cpk_parse_i32

    .align 4
    .type cpk_hex_nib, @function
cpk_hex_nib:
    entry   sp, 16
    addi    a8, a2, -'0'; movi a9, 10; bltu a8, a9, 1f
    movi    a9, 0x20; or a2, a2, a9
    addi    a8, a2, -'a'; movi a9, 6; bgeu a8, a9, 2f; addi a8, a8, 10
1:  mov     a2, a8; retw.n
2:  movi    a2, -1; retw.n
    .size cpk_hex_nib, .-cpk_hex_nib

    .align 4
    .type cpk_parse_fps, @function
cpk_parse_fps:
    entry   sp, 32
    mov     a4, a2; mov a5, a3; movi a6, 0
1:  movi    a8, 4; bgeu a6, a8, 5f; movi a7, 0
2:  movi    a8, 32; bgeu a7, a8, 4f
    l8ui    a10, a4, 0; call8 cpk_hex_nib; bltz a10, 5f; slli a8, a10, 4; s32i a8, sp, 0
    l8ui    a10, a4, 1; call8 cpk_hex_nib; bltz a10, 5f; l32i a8, sp, 0; or a8, a8, a10
    add     a9, a5, a7; s8i a8, a9, 0; addi a4, a4, 2; addi a7, a7, 1; j 2b
4:  addi    a5, a5, 32; addi a6, a6, 1
    l8ui    a8, a4, 0; movi a9, ','; bne a8, a9, 5f; addi a4, a4, 1; j 1b
5:  mov     a2, a6; retw.n
    .size cpk_parse_fps, .-cpk_parse_fps

    .align 4
    .global mc_companion_load_mcrs_flash
    .type mc_companion_load_mcrs_flash, @function
mc_companion_load_mcrs_flash:
    entry   sp, 64
    movi    a8, 0; s32i a8, sp, 0
    movi    a8, g_comp_ota_policy
    movi    a9, g_comp_ota_roots;  s32i a9, a8, 0
    movi    a9, 0;                 s32i a9, a8, 4
    movi    a9, g_comp_ota_owners; s32i a9, a8, 8
    movi    a9, 0;                 s32i a9, a8, 12
    s32i    a9, a8, 16
    movi    a9, MCRS_ROLE_COMPANION; s8i a9, a8, 17
    movi    a9, 0;                 s32i a9, a8, 20

    call8   mc_companion_init_channels

    movi    a8, mc_storage_load_pair_safe
    beqz    a8, .Lxcm_done

    mov     a10, a3; mov a11, a4; movi a9, 0x1000; add a12, a4, a9; mov a13, a6; movi a14, 128
    callx8  a8
    movi    a9, 96; bne a10, a9, .Lxcm_done
    mov     a10, a2; mov a11, a6; movi a12, 64; call8 comp_memcpy
    addi    a10, a2, NODE_OFF_PUB_KEY; addi a11, a6, 64; movi a12, 32; call8 comp_memcpy
    movi    a8, 1; s32i a8, sp, 0

    mov     a10, a3; movi a9, 0x6000; add a11, a4, a9; movi a9, 0x7000; add a12, a4, a9; mov a13, a6; movi a14, 32
    movi    a8, mc_storage_load_pair_safe; callx8 a8
    movi    a9, 4; blt a10, a9, .Lxcm_prefs
    mov     a7, a10
    mov     a10, a6; call8 comp_read_u32_le; s32i a10, sp, 4
    movi    a9, 8; bne a7, a9, .Lxcm_clk_set
    movi    a9, 0x6000; add a7, a4, a9
    l32i    a10, a3, 12; mov a11, a7; mov a12, a6; movi a13, 24; l32i a8, a3, 0; callx8 a8
    l32i    a8, a6, 0; movi a9, 0x5352434D; movi a14, 0; bne a8, a9, 1f; l32i a14, a6, 4
1:  s32i    a14, sp, 12
    l32i    a10, a3, 12; movi a9, 0x7000; add a11, a4, a9; mov a12, a6; movi a13, 24; l32i a8, a3, 0; callx8 a8
    l32i    a8, a6, 0; movi a9, 0x5352434D; bne a8, a9, .Lxcm_clk_rd
    l32i    a11, a6, 4; l32i a14, sp, 12; beqz a14, 2f
    sub     a12, a11, a14; bltz a12, .Lxcm_clk_rd; beqz a12, .Lxcm_clk_rd
2:  movi    a9, 0x7000; add a7, a4, a9
.Lxcm_clk_rd:
    l32i    a10, a3, 12; mov a11, a7; mov a12, a6; movi a13, 4096; l32i a8, a3, 0; callx8 a8
    beqz    a10, .Lxcm_clk_set
    movi    a8, 24; movi a9, 4096
.Lxcm_cj:
    bgeu    a8, a9, .Lxcm_clk_set
    add     a10, a6, a8; l32i a11, a10, 0; l32i a12, a10, 4; movi a13, -1
    bne     a11, a13, 1f; beq a12, a13, .Lxcm_clk_set
1:  xor     a14, a11, a13; bne a12, a14, 2f; s32i a11, sp, 4
2:  addi    a8, a8, 8; j .Lxcm_cj
.Lxcm_clk_set:
    l32i    a8, sp, 4; addi a8, a8, 1
    l32i    a9, a2, NODE_OFF_RTC_SEC; bgeu a9, a8, .Lxcm_prefs; s32i a8, a2, NODE_OFF_RTC_SEC

.Lxcm_prefs:
    mov     a10, a3; movi a9, 0x2000; add a11, a4, a9; movi a9, 0x3000; add a12, a4, a9; mov a13, a6; movi a14, 3072
    movi    a8, mc_storage_load_pair_safe; callx8 a8
    blti    a10, 1, .Lxcm_ch
    add     a8, a6, a10; movi a9, 0; s8i a9, a8, 0; s32i a6, sp, 4
.Lxcm_line:
    l32i    a7, sp, 4; l8ui a8, a7, 0; beqz a8, .Lxcm_ch
    movi    a9, '\r'; beq a8, a9, .Lxcm_sk1
    movi    a9, '\n'; beq a8, a9, .Lxcm_sk1
    mov     a9, a7
1:  l8ui    a8, a9, 0; beqz a8, 2f
    movi    a10, '\r'; beq a8, a10, 2f
    movi    a10, '\n'; beq a8, a10, 2f
    addi    a9, a9, 1; j 1b
2:  mov     a11, a9; beqz a8, 3f; movi a10, 0; s8i a10, a9, 0; addi a11, a9, 1
3:  s32i    a11, sp, 8
    mov a10, a7; movi a11, .Lcpk_name;      call8 cpk_match_pfx; bnez a10, .Lxcm_k_name
    mov a10, a7; movi a11, .Lcpk_freq;      call8 cpk_match_pfx; bnez a10, .Lxcm_k_freq
    mov a10, a7; movi a11, .Lcpk_bw;        call8 cpk_match_pfx; bnez a10, .Lxcm_k_bw
    mov a10, a7; movi a11, .Lcpk_sf;        call8 cpk_match_pfx; bnez a10, .Lxcm_k_sf
    mov a10, a7; movi a11, .Lcpk_cr;        call8 cpk_match_pfx; bnez a10, .Lxcm_k_cr
    mov a10, a7; movi a11, .Lcpk_tx;        call8 cpk_match_pfx; bnez a10, .Lxcm_k_tx
    mov a10, a7; movi a11, .Lcpk_rxgain;    call8 cpk_match_pfx; bnez a10, .Lxcm_k_rxgain
    mov a10, a7; movi a11, .Lcpk_ota_root;  call8 cpk_match_pfx; bnez a10, .Lxcm_k_root
    mov a10, a7; movi a11, .Lcpk_ota_owner; call8 cpk_match_pfx; bnez a10, .Lxcm_k_owner
    mov a10, a7; movi a11, .Lcpk_tz_off;    call8 cpk_match_pfx; bnez a10, .Lxcm_k_tz
    mov a10, a7; movi a11, .Lcpk_show_clk;  call8 cpk_match_pfx; bnez a10, .Lxcm_k_sclk
    mov a10, a7; movi a11, .Lcpk_time_sync; call8 cpk_match_pfx; bnez a10, .Lxcm_k_tsync
    mov a10, a7; movi a11, .Lcpk_time_key;  call8 cpk_match_pfx; bnez a10, .Lxcm_k_tkey
    j       .Lxcm_next
.Lxcm_k_name:
    l8ui    a8, a10, 0; beqz a8, .Lxcm_next
    addi    a11, a2, NODE_OFF_NAME; movi a12, 0
1:  movi    a13, 31; bgeu a12, a13, 2f; add a8, a10, a12; l8ui a8, a8, 0; beqz a8, 2f
    add     a9, a11, a12; s8i a8, a9, 0; addi a12, a12, 1; j 1b
2:  add     a9, a11, a12; movi a8, 0; s8i a8, a9, 0; j .Lxcm_next
.Lxcm_k_freq:
    movi    a11, 1000000; call8 cpk_parse_scaled
    movi    a8, 150000000; bltu a10, a8, .Lxcm_next
    movi    a8, 0x9502F900; bltu a8, a10, .Lxcm_next
    s32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ; j .Lxcm_next
.Lxcm_k_bw:
    movi    a11, 1000; call8 cpk_parse_scaled
    movi    a8, 7000; bltu a10, a8, .Lxcm_next
    movi    a8, 500000; bltu a8, a10, .Lxcm_next
    s32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ; j .Lxcm_next
.Lxcm_k_sf:
    movi    a11, 1; call8 cpk_parse_scaled
    movi    a8, 5; bltu a10, a8, .Lxcm_next
    movi    a8, 12; bltu a8, a10, .Lxcm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    movi    a8, 32; movi a9, 8; bgeu a9, a10, 1f; movi a8, 16
1:  s16i    a8, a2, NODE_OFF_RADIO + RCFG_OFF_PREAMBLE; j .Lxcm_next
.Lxcm_k_cr:
    movi    a11, 1; call8 cpk_parse_scaled
    movi    a8, 5; bltu a10, a8, .Lxcm_next
    movi    a8, 8; bltu a8, a10, .Lxcm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_CR; j .Lxcm_next
.Lxcm_k_tx:
    call8   cpk_parse_i32
    movi    a8, -9; blt a10, a8, .Lxcm_next
    movi    a8, 22; blt a8, a10, .Lxcm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER; j .Lxcm_next
.Lxcm_k_rxgain:
    movi    a11, 1; call8 cpk_parse_scaled
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_FLAGS; movi a9, -2; and a8, a8, a9
    beqz    a10, 1f; movi a9, 1; or a8, a8, a9
1:  s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_FLAGS; j .Lxcm_next
.Lxcm_k_root:
    movi    a11, g_comp_ota_roots; call8 cpk_parse_fps
    movi    a8, g_comp_ota_policy; s32i a10, a8, 4; j .Lxcm_next
.Lxcm_k_owner:
    movi    a11, g_comp_ota_owners; call8 cpk_parse_fps
    movi    a8, g_comp_ota_policy; s32i a10, a8, 12; j .Lxcm_next
.Lxcm_k_tz:
    movi    a8, 0; l8ui a9, a10, 0
    movi    a11, '-'; bne a9, a11, 1f; movi a8, 1; addi a10, a10, 1; j 2f
1:  movi    a11, '+'; bne a9, a11, 2f; addi a10, a10, 1
2:  s32i    a8, sp, 12
    movi    a11, 3600; call8 cpk_parse_scaled
    movi    a8, 50400; bgeu a8, a10, 3f; mov a10, a8
3:  s32i    a10, sp, 16
    movi    a11, 900; call8 xt_udiv32
    l32i    a8, sp, 12; beqz a8, 4f; neg a10, a10
4:  movi    a8, NODE_OFF_TZ_QUARTER_HRS; add a8, a2, a8; s8i a10, a8, 0
    l32i    a10, sp, 16
    l32i    a8, sp, 12; beqz a8, 5f; neg a10, a10
5:  movi    a8, g_comp_tz_sec; s32i a10, a8, 0; j .Lxcm_next
.Lxcm_k_sclk:
    movi    a11, 1; call8 cpk_parse_scaled
    beqz    a10, 1f; movi a10, 1
1:  movi    a8, g_comp_ui_show_clock; s8i a10, a8, 0; j .Lxcm_next
.Lxcm_k_tsync:
    movi    a11, 1; call8 cpk_parse_scaled
    movi    a8, mc_timesync_set_mode; beqz a8, .Lxcm_next
    callx8  a8; j .Lxcm_next
.Lxcm_k_tkey:
    addi    a11, sp, 16; call8 cpk_parse_fps
    beqz    a10, .Lxcm_next
    movi    a8, mc_timesync_set_key; beqz a8, .Lxcm_next
    addi    a10, sp, 16; callx8 a8
.Lxcm_next:
    l32i    a9, sp, 8; s32i a9, sp, 4; j .Lxcm_line
.Lxcm_sk1:
    addi    a7, a7, 1; s32i a7, sp, 4; j .Lxcm_line

.Lxcm_ch:
    mov     a10, a3; movi a9, 0x4000; add a11, a4, a9; movi a9, 0x5000; add a12, a4, a9; mov a13, a6; movi a14, 3072
    movi    a8, mc_storage_load_pair_safe; callx8 a8
    movi    a9, 65; blt a10, a9, .Lxcm_layout
    s32i    a10, sp, 4; movi a7, 0
1:  l32i    a8, sp, 4; addi a9, a7, 65; bltu a8, a9, .Lxcm_layout
    add     a9, a6, a7; l8ui a10, a9, 0; addi a11, a9, 1; addi a12, a9, 33; movi a13, 32
    call8   mc_companion_set_channel
    addi    a7, a7, 65; j 1b

.Lxcm_layout:
    mov     a10, a3; movi a9, 0xA000; add a11, a4, a9; movi a9, 0xB000; add a12, a4, a9; mov a13, a6; movi a14, 32
    movi    a8, mc_storage_load_pair_safe; callx8 a8
    movi    a7, 0x28000
    movi    a9, 4; bne a10, a9, .Lxcm_mclg
    l32i    a8, a6, 0; movi a9, 0x676E6972; bne a8, a9, .Lxcm_mclg
    movi    a7, 0x14000
.Lxcm_mclg:
    bgeu    a7, a5, .Lxcm_done
    add     a7, a4, a7; add a8, a4, a5; s32i a8, sp, 12
    movi    a9, 0; s32i a9, sp, 16; s32i a9, sp, 20; s32i a9, sp, 24
.Lxcm_scan:
    l32i    a8, sp, 12; addi a9, a7, 16; bltu a8, a9, .Lxcm_lrecs
    l32i    a10, a3, 12; mov a11, a7; mov a12, a6; movi a13, 16; l32i a8, a3, 0; callx8 a8
    beqz    a10, .Lxcm_lrecs
    l32i    a8, a6, 0; movi a9, 0x474C434D; beq a8, a9, .Lxcm_hok
    srli    a7, a7, 12; addi a7, a7, 1; slli a7, a7, 12; j .Lxcm_scan
.Lxcm_hok:
    l32i    a9, a6, 4; l32i a10, a6, 8; addi a11, a7, 16; add a12, a11, a10
    l32i    a8, sp, 12; bltu a8, a12, .Lxcm_lrecs
    l32i    a13, sp, 16; beqz a13, 1f; sub a14, a9, a13; bltz a14, 2f; beqz a14, 2f
1:  s32i    a9, sp, 16; s32i a11, sp, 20; s32i a10, sp, 24
2:  addi    a10, a10, 19; movi a8, -4; and a10, a10, a8; add a7, a7, a10; j .Lxcm_scan

.Lxcm_lrecs:
    l32i    a7, sp, 20; l32i a8, sp, 24; s32i a8, sp, 12
    movi    a9, COMP_CONT_DISK_LEN; bltu a8, a9, .Lxcm_done
    movi    a4, 0
.Lxcm_clp:
    l32i    a8, sp, 12; movi a9, COMP_CONT_DISK_LEN; bltu a8, a9, .Lxcm_cset
    movi    a9, COMP_MAX_CONTACTS; bgeu a4, a9, .Lxcm_cset
    movi    a9, COMP_CONT_STRIDE; mull a9, a4, a9; movi a10, g_comp_contacts; add a12, a10, a9
    l32i    a10, a3, 12; mov a11, a7; movi a13, COMP_CONT_DISK_LEN; l32i a9, a3, 0; callx8 a9
    beqz    a10, .Lxcm_cset
    addi    a7, a7, COMP_CONT_DISK_LEN
    l32i    a8, sp, 12; movi a9, -COMP_CONT_DISK_LEN; add a8, a8, a9; s32i a8, sp, 12
    addi    a4, a4, 1; j .Lxcm_clp
.Lxcm_cset:
    movi    a8, g_comp_contact_cnt; s32i a4, a8, 0
.Lxcm_done:
    l32i    a2, sp, 0
    retw.n
    .size mc_companion_load_mcrs_flash, .-mc_companion_load_mcrs_flash
