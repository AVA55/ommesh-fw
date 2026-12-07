/* ============================================================================
 * MeshCore Pure Xtensa LX7 — Repeater MCRS Flash Blob Loader & OTA Policy
 * Split from arch/xtensa/core/repeater.S for modular navigation.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"


    .section .rodata
    .align 4
.Lrpk_name:         .asciz "name="
.Lrpk_pass:         .asciz "password="
.Lrpk_gpass:        .asciz "guest_password="
.Lrpk_owner:        .asciz "owner_info="
.Lrpk_freq:         .asciz "freq="
.Lrpk_bw:           .asciz "bw="
.Lrpk_sf:           .asciz "sf="
.Lrpk_cr:           .asciz "cr="
.Lrpk_tx:           .asciz "tx="
.Lrpk_rxgain:       .asciz "rxgain="
.Lrpk_disfwd:       .asciz "disable_fwd="
.Lrpk_af:           .asciz "af="
.Lrpk_seen:         .asciz "seen_size="
.Lrpk_fttl:         .asciz "flood_ttl="
.Lrpk_ota_root:     .asciz "ota_root="
.Lrpk_ota_owner:    .asciz "ota_owner="
.Lrpk_wifi_ssid:    .asciz "wifi_ssid="
.Lrpk_wifi_pwd:     .asciz "wifi_pwd="
.Lrpk_wifi_en:      .asciz "wifi_enabled="
.Lrpk_mqtt_iata:    .asciz "mqtt_iata="
.Lrpk_mqtt_brk:     .asciz "mqtt_brokers="
.Lrpk_time_sync:    .asciz "time_sync="
.Lrpk_time_serve:   .asciz "time_serve="
.Lrpk_time_beacons: .asciz "time_beacons="
.Lrpk_time_server:  .asciz "time_server="
.Lrpk_lat:          .asciz "lat="
.Lrpk_lon:          .asciz "lon="
.Lrpk_adc_mult:     .asciz "adc_mult="
.Lrpk_adv_loc:      .asciz "advert_loc_policy="
.Lrpk_powersav:     .asciz "powersaving="
.Lrpk_ps_on_line:   .asciz "powersaving=on\n"
.Lrpk_ps_off_line:  .asciz "powersaving=off\n"
.Lrpk_hash_mode:    .asciz "hash_mode="

    .weak mc_storage_load_pair_safe
    .weak mc_storage_save_pair_safe
    .weak mc_mcrs_acl_clear
    .weak mc_mcrs_acl_add
    .weak mc_timesync_note_set
    .weak mc_timesync_build_req
    .weak mc_timesync_get_mode
    .weak mc_timesync_set_mode
    .weak mc_timesync_get_clock_state
    .weak mc_timesync_set_key
    .weak mc_timeserve_set_enabled
    .weak mc_timeserve_set_beacons
    .weak mc_timeserve_set_server

    .bss
    .align 4
    .global g_rptr_ota_policy
    .global g_rptr_ota_roots
    .global g_rptr_ota_owners
    .global g_rptr_wifi_ssid
    .global g_rptr_wifi_pwd
    .global g_rptr_wifi_en
    .global g_rptr_mqtt_iata
    .global g_rptr_mqtt_brokers
g_rptr_ota_policy:  .space 24
g_rptr_ota_roots:   .space 128
g_rptr_ota_owners:  .space 128
g_rptr_wifi_ssid:   .space 36
g_rptr_wifi_pwd:    .space 68
g_rptr_wifi_en:     .space 4
g_rptr_mqtt_iata:   .space 16
g_rptr_mqtt_brokers:.space 4

    .text
    .align 4
    .type rpk_match_pfx, @function
rpk_match_pfx:
    /* a2=line, a3=pfx -> a2=val_ptr or 0 */
    entry   sp, 16
1:  l8ui    a8, a3, 0
    beqz    a8, 2f
    l8ui    a9, a2, 0
    bne     a8, a9, 3f
    addi    a3, a3, 1
    addi    a2, a2, 1
    j       1b
2:  retw.n
3:  movi    a2, 0
    retw.n
    .size rpk_match_pfx, .-rpk_match_pfx

    .align 4
    .type rpk_copy_cstr, @function
rpk_copy_cstr:
    /* a2=src, a3=dst, a4=max_chars */
    entry   sp, 16
    movi    a8, 0
1:  bgeu    a8, a4, 2f
    add     a9, a2, a8; l8ui a9, a9, 0; beqz a9, 2f
    add     a10, a3, a8; s8i a9, a10, 0
    addi    a8, a8, 1; j 1b
2:  add     a10, a3, a8; movi a9, 0; s8i a9, a10, 0
    retw.n
    .size rpk_copy_cstr, .-rpk_copy_cstr

    .align 4
    .type rpk_parse_scaled, @function
rpk_parse_scaled:
    /* a2=str, a3=scale -> a2=val */
    entry   sp, 32
    mov     a4, a2                  /* str */
    mov     a5, a3                  /* scale */
    movi    a6, 0                   /* int_part */
    movi    a7, 10
1:  l8ui    a8, a4, 0
    addi    a9, a8, -'0'
    bgeu    a9, a7, 2f
    mull    a6, a6, a7
    add     a6, a6, a9
    addi    a4, a4, 1
    j       1b
2:  mull    a6, a6, a5
    movi    a9, '.'
    bne     a8, a9, 4f
    addi    a4, a4, 1
3:  mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    mov     a5, a10
    beqz    a5, 4f
    l8ui    a8, a4, 0
    addi    a4, a4, 1
    addi    a9, a8, -'0'
    bgeu    a9, a7, 4f
    mull    a9, a9, a5
    add     a6, a6, a9
    j       3b
4:  mov     a2, a6
    retw.n
    .size rpk_parse_scaled, .-rpk_parse_scaled

    .align 4
    .type rpk_parse_i32, @function
rpk_parse_i32:
    entry   sp, 16
    mov     a3, a2
    movi    a2, 0
    movi    a4, 0
    movi    a5, 10
    l8ui    a8, a3, 0
    movi    a9, '-'
    bne     a8, a9, 1f
    movi    a4, 1
    addi    a3, a3, 1
1:  l8ui    a8, a3, 0
    addi    a3, a3, 1
    addi    a9, a8, -'0'
    bgeu    a9, a5, 2f
    mull    a2, a2, a5
    add     a2, a2, a9
    j       1b
2:  beqz    a4, 3f
    neg     a2, a2
3:  retw.n
    .size rpk_parse_i32, .-rpk_parse_i32

    .align 4
    .type rpk_hex_nib, @function
rpk_hex_nib:
    entry   sp, 16
    addi    a8, a2, -'0'
    movi    a9, 10
    bltu    a8, a9, 1f
    movi    a9, 0x20
    or      a2, a2, a9
    addi    a8, a2, -'a'
    movi    a9, 6
    bgeu    a8, a9, 2f
    addi    a8, a8, 10
1:  mov     a2, a8
    retw.n
2:  movi    a2, -1
    retw.n
    .size rpk_hex_nib, .-rpk_hex_nib

    .align 4
    .type rpk_parse_fps, @function
rpk_parse_fps:
    /* a2=str, a3=dst -> a2=count */
    entry   sp, 32
    mov     a4, a2
    mov     a5, a3
    movi    a6, 0
1:  bgeui   a6, 4, 5f
    movi    a7, 0
2:  bgeui   a7, 32, 4f
    l8ui    a10, a4, 0
    call8   rpk_hex_nib
    bltz    a10, 5f
    slli    a8, a10, 4
    s32i    a8, sp, 0
    l8ui    a10, a4, 1
    call8   rpk_hex_nib
    bltz    a10, 5f
    l32i    a8, sp, 0
    or      a8, a8, a10
    add     a9, a5, a7
    s8i     a8, a9, 0
    addi    a4, a4, 2
    addi    a7, a7, 1
    j       2b
4:  addi    a5, a5, 32
    addi    a6, a6, 1
    l8ui    a8, a4, 0
    movi    a9, ','
    bne     a8, a9, 5f
    addi    a4, a4, 1
    j       1b
5:  mov     a2, a6
    retw.n
    .size rpk_parse_fps, .-rpk_parse_fps

    .align 4
    .global mc_repeater_load_mcrs_flash
    .type mc_repeater_load_mcrs_flash, @function
mc_repeater_load_mcrs_flash:
    entry   sp, 64
    /* a2=node, a3=fl, a4=data_base, a5=scratch_4k; sp+0: got_id, sp+4: cur, sp+8: next */
    movi    a8, 0
    s32i    a8, sp, 0

    movi    a8, g_rptr_ota_policy
    movi    a9, g_rptr_ota_roots;  s32i a9, a8, 0
    movi    a9, 0;                 s32i a9, a8, 4
    movi    a9, g_rptr_ota_owners; s32i a9, a8, 8
    movi    a9, 0;                 s32i a9, a8, 12
    s32i    a9, a8, 16
    movi    a9, MCRS_ROLE_REPEATER; s8i a9, a8, 17
    movi    a9, 0;                 s32i a9, a8, 20

    movi    a8, mc_storage_load_pair_safe
    beqz    a8, .Lxrm_done

    /* 1. Blob::Identity (base + 0x0000 / +0x1000) */
    mov     a10, a3
    mov     a11, a4
    movi    a9, 0x1000
    add     a12, a4, a9
    mov     a13, a5
    movi    a14, 128
    callx8  a8
    movi    a9, 96
    bne     a10, a9, .Lxrm_clk

    movi    a8, 0
1:  add     a9, a5, a8; l8ui a10, a9, 0; add a11, a2, a8; s8i a10, a11, 0
    addi    a8, a8, 1; movi a12, 64; bltu a8, a12, 1b
    movi    a8, 0
2:  addi    a9, a8, 64; add a9, a5, a9; l8ui a10, a9, 0
    addi    a11, a2, NODE_OFF_PUB_KEY; add a11, a11, a8; s8i a10, a11, 0
    addi    a8, a8, 1; movi a12, 32; bltu a8, a12, 2b
    movi    a8, 1
    s32i    a8, sp, 0

.Lxrm_clk:
    /* 2. Blob::Clock (base + 0x6000 / +0x7000) + journal */
    mov     a10, a3
    movi    a9, 0x6000; add a11, a4, a9
    movi    a9, 0x7000; add a12, a4, a9
    mov     a13, a5
    movi    a14, 32
    movi    a8, mc_storage_load_pair_safe
    callx8  a8
    movi    a9, 4
    blt     a10, a9, .Lxrm_prefs
    mov     a7, a10                 /* len */
    l8ui    a6, a5, 0
    l8ui    a8, a5, 1; slli a8, a8, 8; or a6, a6, a8
    l8ui    a8, a5, 2; slli a8, a8, 16; or a6, a6, a8
    l8ui    a8, a5, 3; slli a8, a8, 24; or a6, a6, a8

    bnei    a7, 8, .Lxrm_clk_set
    movi    a9, 0x6000; add a7, a4, a9
    l32i    a10, a3, 12; mov a11, a7; mov a12, a5; movi a13, 24
    l32i    a8, a3, 0; callx8 a8
    l32i    a8, a5, 0; movi a9, 0x5352434D; movi a14, 0
    bne     a8, a9, 1f; l32i a14, a5, 4
1:  s32i    a14, sp, 12
    l32i    a10, a3, 12; movi a9, 0x7000; add a11, a4, a9; mov a12, a5; movi a13, 24
    l32i    a8, a3, 0; callx8 a8
    l32i    a8, a5, 0; movi a9, 0x5352434D; bne a8, a9, .Lxrm_clk_rd
    l32i    a11, a5, 4; l32i a14, sp, 12; beqz a14, 2f
    sub     a12, a11, a14; bltz a12, .Lxrm_clk_rd; beqz a12, .Lxrm_clk_rd
2:  movi    a9, 0x7000; add a7, a4, a9

.Lxrm_clk_rd:
    l32i    a10, a3, 12; mov a11, a7; mov a12, a5; movi a13, 4096
    l32i    a8, a3, 0; callx8 a8
    beqz    a10, .Lxrm_clk_set      /* Xtensa FlashOps returns 1=ok, 0=err! */
    movi    a8, 24
    movi    a9, 4096
.Lxrm_cj:
    bgeu    a8, a9, .Lxrm_clk_set
    add     a10, a5, a8
    l32i    a11, a10, 0
    l32i    a12, a10, 4
    movi    a13, -1
    bne     a11, a13, 1f
    beq     a12, a13, .Lxrm_clk_set
1:  xor     a14, a11, a13
    bne     a12, a14, 2f
    mov     a6, a11
2:  addi    a8, a8, 8
    j       .Lxrm_cj

.Lxrm_clk_set:
    addi    a6, a6, 1
    l32i    a8, a2, NODE_OFF_RTC_SEC
    bgeu    a8, a6, .Lxrm_prefs
    s32i    a6, a2, NODE_OFF_RTC_SEC

.Lxrm_prefs:
    movi    a8, g_rptr_wifi_en
    movi    a9, 1
    s32i    a9, a8, 0
    movi    a8, g_rptr_mqtt_brokers
    movi    a9, 0x08
    s32i    a9, a8, 0
    mov     a10, a3
    movi    a9, 0x2000; add a11, a4, a9
    movi    a9, 0x3000; add a12, a4, a9
    mov     a13, a5
    movi    a14, 3072
    movi    a8, mc_storage_load_pair_safe
    callx8  a8
    blti    a10, 1, .Lxrm_acl
    add     a8, a5, a10
    movi    a9, 0; s8i a9, a8, 0
    s32i    a5, sp, 4

.Lxrm_line:
    l32i    a6, sp, 4
    l8ui    a8, a6, 0
    beqz    a8, .Lxrm_acl
    movi    a9, '\r'; beq a8, a9, .Lxrm_sk1
    movi    a9, '\n'; beq a8, a9, .Lxrm_sk1

    mov     a7, a6
1:  l8ui    a8, a7, 0
    beqz    a8, 2f
    movi    a9, '\r'; beq a8, a9, 2f
    movi    a9, '\n'; beq a8, a9, 2f
    addi    a7, a7, 1
    j       1b
2:  mov     a9, a7
    beqz    a8, 3f
    movi    a10, 0; s8i a10, a7, 0
    addi    a9, a7, 1
3:  s32i    a9, sp, 8

    mov a10, a6; movi a11, .Lrpk_name;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_name
    mov a10, a6; movi a11, .Lrpk_pass;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_pass
    mov a10, a6; movi a11, .Lrpk_gpass;     call8 rpk_match_pfx; bnez a10, .Lxrm_k_gpass
    mov a10, a6; movi a11, .Lrpk_owner;     call8 rpk_match_pfx; bnez a10, .Lxrm_k_owner
    mov a10, a6; movi a11, .Lrpk_freq;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_freq
    mov a10, a6; movi a11, .Lrpk_bw;        call8 rpk_match_pfx; bnez a10, .Lxrm_k_bw
    mov a10, a6; movi a11, .Lrpk_sf;        call8 rpk_match_pfx; bnez a10, .Lxrm_k_sf
    mov a10, a6; movi a11, .Lrpk_cr;        call8 rpk_match_pfx; bnez a10, .Lxrm_k_cr
    mov a10, a6; movi a11, .Lrpk_tx;        call8 rpk_match_pfx; bnez a10, .Lxrm_k_tx
    mov a10, a6; movi a11, .Lrpk_rxgain;    call8 rpk_match_pfx; bnez a10, .Lxrm_k_rxgain
    mov a10, a6; movi a11, .Lrpk_disfwd;    call8 rpk_match_pfx; bnez a10, .Lxrm_k_disfwd
    mov a10, a6; movi a11, .Lrpk_af;        call8 rpk_match_pfx; bnez a10, .Lxrm_k_af
    mov a10, a6; movi a11, .Lrpk_seen;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_seen
    mov a10, a6; movi a11, .Lrpk_fttl;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_fttl
    mov a10, a6; movi a11, .Lrpk_ota_root;  call8 rpk_match_pfx; bnez a10, .Lxrm_k_root
    mov a10, a6; movi a11, .Lrpk_ota_owner; call8 rpk_match_pfx; bnez a10, .Lxrm_k_otaown
    mov a10, a6; movi a11, .Lrpk_wifi_ssid; call8 rpk_match_pfx; bnez a10, .Lxrm_k_wssid
    mov a10, a6; movi a11, .Lrpk_wifi_pwd;  call8 rpk_match_pfx; bnez a10, .Lxrm_k_wpwd
    mov a10, a6; movi a11, .Lrpk_wifi_en;   call8 rpk_match_pfx; bnez a10, .Lxrm_k_wen
    mov a10, a6; movi a11, .Lrpk_mqtt_iata; call8 rpk_match_pfx; bnez a10, .Lxrm_k_miata
    mov a10, a6; movi a11, .Lrpk_mqtt_brk;  call8 rpk_match_pfx; bnez a10, .Lxrm_k_mbrk
    mov a10, a6; movi a11, .Lrpk_time_sync;    call8 rpk_match_pfx; bnez a10, .Lxrm_k_tsync
    mov a10, a6; movi a11, .Lrpk_time_serve;   call8 rpk_match_pfx; bnez a10, .Lxrm_k_tserve
    mov a10, a6; movi a11, .Lrpk_time_beacons; call8 rpk_match_pfx; bnez a10, .Lxrm_k_tbeac
    mov a10, a6; movi a11, .Lrpk_time_server;  call8 rpk_match_pfx; bnez a10, .Lxrm_k_tsrv
    mov a10, a6; movi a11, .Lrpk_lat;          call8 rpk_match_pfx; bnez a10, .Lxrm_k_lat
    mov a10, a6; movi a11, .Lrpk_lon;          call8 rpk_match_pfx; bnez a10, .Lxrm_k_lon
    mov a10, a6; movi a11, .Lrpk_adc_mult;     call8 rpk_match_pfx; bnez a10, .Lxrm_k_adcm
    mov a10, a6; movi a11, .Lrpk_adv_loc;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_aloc
    mov a10, a6; movi a11, .Lrpk_powersav;     call8 rpk_match_pfx; bnez a10, .Lxrm_k_ps
    mov a10, a6; movi a11, .Lrpk_hash_mode;    call8 rpk_match_pfx; bnez a10, .Lxrm_k_hm
    j       .Lxrm_next

.Lxrm_k_name:
    l8ui    a8, a10, 0; beqz a8, .Lxrm_next
    addi    a11, a2, NODE_OFF_NAME; movi a12, 31; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_pass:
    l8ui    a8, a10, 0; beqz a8, .Lxrm_next
    movi    a11, NODE_OFF_ADMIN_PASS; add a11, a2, a11; movi a12, 15; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_gpass:
    movi    a11, NODE_OFF_GUEST_PASS; add a11, a2, a11; movi a12, 15; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_owner:
    movi    a11, g_owner_info; movi a12, 120; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_freq:
    movi    a11, 1000000; call8 rpk_parse_scaled
    movi    a8, 150000000; bltu a10, a8, .Lxrm_next
    movi    a8, 0x9502F900; bltu a8, a10, .Lxrm_next
    s32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ; j .Lxrm_next
.Lxrm_k_bw:
    movi    a11, 1000; call8 rpk_parse_scaled
    movi    a8, 7000; bltu a10, a8, .Lxrm_next
    movi    a8, 500000; bltu a8, a10, .Lxrm_next
    s32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ; j .Lxrm_next
.Lxrm_k_sf:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, 5; bltu a10, a8, .Lxrm_next
    movi    a8, 12; bltu a8, a10, .Lxrm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    movi    a8, 32; movi a9, 8; bgeu a9, a10, 1f; movi a8, 16
1:  s16i    a8, a2, NODE_OFF_RADIO + RCFG_OFF_PREAMBLE; j .Lxrm_next
.Lxrm_k_cr:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, 5; bltu a10, a8, .Lxrm_next
    movi    a8, 8; bltu a8, a10, .Lxrm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_CR; j .Lxrm_next
.Lxrm_k_tx:
    call8   rpk_parse_i32
    movi    a8, -9; blt a10, a8, .Lxrm_next
    movi    a8, 22; blt a8, a10, .Lxrm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER; j .Lxrm_next
.Lxrm_k_rxgain:
    movi    a11, 1; call8 rpk_parse_scaled
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_FLAGS
    movi    a9, -2; and a8, a8, a9
    beqz    a10, 1f; movi a9, 1; or a8, a8, a9
1:  s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_FLAGS; j .Lxrm_next
.Lxrm_k_disfwd:
    movi    a11, 1; call8 rpk_parse_scaled
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, -2; and a8, a8, a9
    bnez    a10, 1f; movi a9, 1; or a8, a8, a9
1:  s16i    a8, a2, NODE_OFF_FLAGS; j .Lxrm_next
.Lxrm_k_af:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, 99; bltu a8, a10, .Lxrm_next
    movi    a8, g_rptr_af; s32i a10, a8, 0; j .Lxrm_next
.Lxrm_k_seen:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, RPTR_SEEN_MIN; bltu a10, a8, .Lxrm_next
    movi    a8, RPTR_SEEN_MAX; bltu a8, a10, .Lxrm_next
    movi    a8, g_rptr_seen_size; s32i a10, a8, 0; j .Lxrm_next
.Lxrm_k_fttl:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, 60; bltu a8, a10, .Lxrm_next
    movi    a8, g_rptr_flood_ttl; s32i a10, a8, 0; j .Lxrm_next
.Lxrm_k_root:
    movi    a11, g_rptr_ota_roots; call8 rpk_parse_fps
    movi    a8, g_rptr_ota_policy; s32i a10, a8, 4; j .Lxrm_next
.Lxrm_k_otaown:
    movi    a11, g_rptr_ota_owners; call8 rpk_parse_fps
    movi    a8, g_rptr_ota_policy; s32i a10, a8, 12; j .Lxrm_next
.Lxrm_k_wssid:
    movi    a11, g_rptr_wifi_ssid; movi a12, 32; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_wpwd:
    movi    a11, g_rptr_wifi_pwd;  movi a12, 64; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_wen:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, g_rptr_wifi_en; s32i a10, a8, 0; j .Lxrm_next
.Lxrm_k_miata:
    movi    a11, g_rptr_mqtt_iata; movi a12, 15; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_mbrk:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, g_rptr_mqtt_brokers; s32i a10, a8, 0; j .Lxrm_next
.Lxrm_k_tsync:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, mc_timesync_set_mode; beqz a8, .Lxrm_next; callx8 a8; j .Lxrm_next
.Lxrm_k_lat:
    movi    a7, 0
    l8ui    a8, a10, 0; movi a9, '-'; bne a8, a9, 1f; movi a7, 1; addi a10, a10, 1
1:  movi    a11, 1000000; call8 rpk_parse_scaled
    beqz    a7, 2f; neg a10, a10
2:  movi    a8, NODE_OFF_LAT; add a8, a2, a8; s32i a10, a8, 0; j .Lxrm_next
.Lxrm_k_lon:
    movi    a7, 0
    l8ui    a8, a10, 0; movi a9, '-'; bne a8, a9, 1f; movi a7, 1; addi a10, a10, 1
1:  movi    a11, 1000000; call8 rpk_parse_scaled
    beqz    a7, 2f; neg a10, a10
2:  movi    a8, NODE_OFF_LON; add a8, a2, a8; s32i a10, a8, 0; j .Lxrm_next
.Lxrm_k_adcm:
    movi    a11, 1000; call8 rpk_parse_scaled
    movi    a8, 10000; bltu a8, a10, .Lxrm_next
    movi    a8, NODE_OFF_ADC_MULT_X1000; add a8, a2, a8; s16i a10, a8, 0; j .Lxrm_next
.Lxrm_k_aloc:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, 2; bltu a8, a10, .Lxrm_next
    movi    a8, NODE_OFF_ADVERT_LOC_POLICY; add a8, a2, a8; s8i a10, a8, 0; j .Lxrm_next
.Lxrm_k_ps:
    l8ui    a8, a10, 0
    movi    a9, '1'; beq a8, a9, 1f
    movi    a9, 't'; beq a8, a9, 1f
    movi    a9, 'T'; beq a8, a9, 1f
    movi    a9, '0'; beq a8, a9, 2f
    movi    a9, 'f'; beq a8, a9, 2f
    movi    a9, 'F'; beq a8, a9, 2f
    movi    a9, 'o'; beq a8, a9, 3f
    movi    a9, 'O'; bne a8, a9, .Lxrm_next
3:  l8ui    a8, a10, 1
    movi    a9, 'n'; beq a8, a9, 1f
    movi    a9, 'N'; beq a8, a9, 1f
    movi    a9, 'f'; beq a8, a9, 2f
    movi    a9, 'F'; bne a8, a9, .Lxrm_next
2:  l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, ~NODE_FLAG_POWERSAVING
    and     a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lxrm_next
1:  l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_POWERSAVING
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lxrm_next
.Lxrm_k_hm:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, 2; bltu a8, a10, .Lxrm_next
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, ~NODE_FLAG_HASH_MODE_MASK
    and     a8, a8, a9
    slli    a10, a10, NODE_FLAG_HASH_MODE_SHIFT
    or      a8, a8, a10
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lxrm_next
.Lxrm_k_tserve:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, mc_timeserve_set_enabled; beqz a8, .Lxrm_next
    mov     a11, a10; mov a10, a2; callx8 a8; j .Lxrm_next
.Lxrm_k_tbeac:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, mc_timeserve_set_beacons; beqz a8, .Lxrm_next; callx8 a8; j .Lxrm_next
.Lxrm_k_tsrv:
    movi    a11, 0; movi a12, 63
1:  bgeu    a11, a12, 2f
    add     a13, a10, a11; l8ui a13, a13, 0; beqz a13, 2f
    addi    a11, a11, 1; j 1b
2:  beqz    a11, .Lxrm_next
    movi    a8, mc_timeserve_set_server; beqz a8, .Lxrm_next; callx8 a8

.Lxrm_next:
    l32i    a9, sp, 8; s32i a9, sp, 4; j .Lxrm_line
.Lxrm_sk1:
    addi    a6, a6, 1; s32i a6, sp, 4; j .Lxrm_line

.Lxrm_acl:
    movi    a8, mc_mcrs_acl_add
    beqz    a8, .Lxrm_done
    mov     a10, a3
    movi    a9, 0x4000; add a11, a4, a9
    movi    a9, 0x5000; add a12, a4, a9
    mov     a13, a5
    movi    a14, 3584
    movi    a8, mc_storage_load_pair_safe
    callx8  a8
    movi    a9, 136
    blt     a10, a9, .Lxrm_done
    mov     a6, a10                 /* len */
    movi    a8, mc_mcrs_acl_clear
    beqz    a8, 1f; callx8 a8
1:  movi    a7, 0                   /* off */
.Lxrm_acl_lp:
    addi    a8, a7, 136
    bltu    a6, a8, .Lxrm_done
    add     a10, a5, a7
    l8ui    a11, a10, 32
    beqz    a11, 2f
    movi    a8, mc_mcrs_acl_add
    callx8  a8
    add     a10, a5, a7
    l8ui    a11, a10, 32
    movi    a12, 0
    call8   mc_repeater_acl_upsert
2:  addi    a7, a7, 136
    j       .Lxrm_acl_lp

.Lxrm_done:
    l32i    a2, sp, 0
    retw.n
    .size mc_repeater_load_mcrs_flash, .-mc_repeater_load_mcrs_flash

/* ============================================================================
 * u32 mc_repeater_save_powersaving(NodeState *node, const FlashOps *fl,
 *                                  u32 data_base, u8 *scratch_4k) -> 1/0
 *   a2=node, a3=fl, a4=data_base, a5=scratch_4k
 *   Preserves all other lines in Blob::Prefs (+0x2000/+0x3000) while updating
 *   or appending "powersaving=on\n" / "powersaving=off\n".
 * ============================================================================ */
    .section .text.mc_repeater_save_powersaving, "ax", @progbits
    .align 4
    .global mc_repeater_save_powersaving
    .type mc_repeater_save_powersaving, @function
mc_repeater_save_powersaving:
    entry   sp, 48
    beqz    a2, .Lsps_fail
    beqz    a3, .Lsps_fail
    beqz    a5, .Lsps_fail

    movi    a8, mc_storage_load_pair_safe
    beqz    a8, .Lsps_fail
    movi    a9, mc_storage_save_pair_safe
    beqz    a9, .Lsps_fail

    /* Load existing Blob::Prefs into scratch_4k[0..1999] */
    mov     a10, a3
    movi    a9, 0x2000
    add     a11, a4, a9
    movi    a9, 0x3000
    add     a12, a4, a9
    mov     a13, a5
    movi    a14, 2000
    callx8  a8
    bgez    a10, 1f
    movi    a10, 0
1:
    movi    a8, 2000
    bgeu    a8, a10, 2f
    mov     a10, a8
2:
    add     a8, a5, a10
    movi    a9, 0
    s8i     a9, a8, 0               /* NUL-terminate loaded prefs */

    /* Copy all non-powersaving lines from scratch_4k[0..] into scratch_4k[2048..] */
    movi    a8, 2048
    add     a6, a5, a8              /* dst_base = scratch_4k + 2048 */
    movi    a7, 0                   /* out_len = 0 */
    s32i    a5, sp, 0               /* cur_ptr = scratch_4k */

.Lsps_line:
    l32i    a8, sp, 0
    l8ui    a9, a8, 0
    beqz    a9, .Lsps_append
    movi    a10, '\r'
    beq     a9, a10, .Lsps_skip1
    movi    a10, '\n'
    beq     a9, a10, .Lsps_skip1

    /* Find end of current line */
    mov     a9, a8
3:
    l8ui    a10, a9, 0
    beqz    a10, 4f
    movi    a11, '\r'
    beq     a10, a11, 4f
    movi    a11, '\n'
    beq     a10, a11, 4f
    addi    a9, a9, 1
    j       3b
4:
    mov     a11, a9                 /* next_ptr */
    beqz    a10, 5f
    movi    a12, 0
    s8i     a12, a9, 0              /* terminate line for prefix check */
    addi    a11, a9, 1
5:
    s32i    a11, sp, 4              /* save next_ptr */
    s32i    a8, sp, 8               /* save line_start */
    sub     a12, a9, a8             /* line_len */
    s32i    a12, sp, 12             /* save line_len */

    /* Skip if line starts with "powersaving=" or "hash_mode=" */
    mov     a10, a8
    movi    a11, .Lrpk_powersav
    call8   rpk_match_pfx
    bnez    a10, .Lsps_next
    l32i    a10, sp, 8
    movi    a11, .Lrpk_hash_mode
    call8   rpk_match_pfx
    bnez    a10, .Lsps_next

    /* Copy line_len bytes + '\n' if space remains (<= 1980 bytes) */
    l32i    a8, sp, 8               /* src */
    l32i    a9, sp, 12              /* len */
    add     a10, a7, a9
    addi    a10, a10, 1
    movi    a11, 1980
    bltu    a11, a10, .Lsps_next
    movi    a12, 0
6:
    bgeu    a12, a9, 7f
    add     a13, a8, a12
    l8ui    a13, a13, 0
    add     a14, a6, a7
    s8i     a13, a14, 0
    addi    a7, a7, 1
    addi    a12, a12, 1
    j       6b
7:
    add     a14, a6, a7
    movi    a13, '\n'
    s8i     a13, a14, 0
    addi    a7, a7, 1

.Lsps_next:
    l32i    a8, sp, 4
    s32i    a8, sp, 0
    j       .Lsps_line

.Lsps_skip1:
    addi    a8, a8, 1
    s32i    a8, sp, 0
    j       .Lsps_line

.Lsps_append:
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_POWERSAVING
    and     a8, a8, a9
    movi    a9, .Lrpk_ps_on_line
    bnez    a8, 8f
    movi    a9, .Lrpk_ps_off_line
8:
    l8ui    a10, a9, 0
    beqz    a10, .Lsps_put_hm
    movi    a11, 1988
    bgeu    a7, a11, .Lsps_save
    add     a12, a6, a7
    s8i     a10, a12, 0
    addi    a7, a7, 1
    addi    a9, a9, 1
    j       8b

.Lsps_put_hm:
    /* Append "hash_mode=<0|1|2>\n" (12B) */
    movi    a9, .Lrpk_hash_mode
9:  l8ui    a10, a9, 0
    beqz    a10, 10f
    add     a12, a6, a7
    s8i     a10, a12, 0
    addi    a7, a7, 1
    addi    a9, a9, 1
    j       9b
10: l16ui   a10, a2, NODE_OFF_FLAGS
    extui   a10, a10, NODE_FLAG_HASH_MODE_SHIFT, 2
    movi    a11, 2
    bgeu    a11, a10, 11f
    movi    a10, 0
11: addi    a10, a10, '0'
    add     a12, a6, a7
    s8i     a10, a12, 0
    movi    a10, '\n'
    s8i     a10, a12, 1
    addi    a7, a7, 2

.Lsps_save:
    movi    a8, mc_storage_save_pair_safe
    mov     a10, a3
    movi    a9, 0x2000
    add     a11, a4, a9
    movi    a9, 0x3000
    add     a12, a4, a9
    mov     a13, a6
    mov     a14, a7
    callx8  a8
    mov     a2, a10
    retw.n

.Lsps_fail:
    movi    a2, 0
    retw.n
    .size mc_repeater_save_powersaving, .-mc_repeater_save_powersaving

/* ============================================================================
 * u32 mc_repeater_save_clock(NodeState *node, const FlashOps *fl, u32 data_base)
 *   a2=node, a3=fl, a4=data_base -> 1/0
 *   Saves 4B LE rtc_sec to Blob::Clock (+0x6000/+0x7000) via mc_storage_save_pair_safe.
 * ============================================================================ */
    .section .text.mc_repeater_save_clock, "ax", @progbits
    .align 4
    .global mc_repeater_save_clock
    .type mc_repeater_save_clock, @function
mc_repeater_save_clock:
    entry   sp, 32
    beqz    a2, .Lsclk_fail
    beqz    a3, .Lsclk_fail
    movi    a8, mc_storage_save_pair_safe
    beqz    a8, .Lsclk_fail
    l32i    a9, a2, NODE_OFF_RTC_SEC
    movi    a10, 1715806200
    bltu    a9, a10, .Lsclk_fail
    s32i    a9, sp, 0
    mov     a10, a3
    movi    a9, 0x6000
    add     a11, a4, a9
    movi    a9, 0x7000
    add     a12, a4, a9
    mov     a13, sp
    movi    a14, 4
    callx8  a8
    mov     a2, a10
    retw.n
.Lsclk_fail:
    movi    a2, 0
    retw.n
    .size mc_repeater_save_clock, .-mc_repeater_save_clock
