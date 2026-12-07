/* ============================================================================
 * MeshCore Pure RISC-V RV32IMAC — Repeater MCRS Flash Blob Loader & OTA Policy
 * Split from arch/rv32/core/repeater.S for modular navigation.
 * ============================================================================ */

.include "meshcore_consts.inc"

.equ NODE_FLAG_ADVERT_PENDING,  0x0100
.equ NODE_FLAG_REBOOT_PENDING,  0x0200
.equ NODE_FLAG_RADIO_DIRTY,     0x0400

/* Phase 2 per-node config fields inside NodeState._pad (996..1015) */
.equ NODE_OFF_SEEN_SIZE,        1002    /* u16 (0 -> default 160; 160..512) */
.equ NODE_OFF_FLOOD_TTL,        1004    /* u8  (0=off, 5..60) */


.weak g_rptr_af
.weak g_rptr_af_set
.weak mc_storage_load_pair_safe
.weak mc_storage_save_pair_safe
.weak mc_timesync_note_set
.weak mc_timesync_build_req
.weak mc_timesync_get_mode
.weak mc_timesync_set_mode
.weak mc_timesync_get_clock_state
.weak mc_timesync_set_key
.weak mc_timeserve_set_enabled
.weak mc_timeserve_set_beacons
.weak mc_timeserve_set_server

.section .rodata.rptr_mcrs, "a", @progbits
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
.Lrpk_lat:          .asciz "lat="
.Lrpk_lon:          .asciz "lon="
.Lrpk_adc_mult:     .asciz "adc_mult="
.Lrpk_adv_loc:      .asciz "advert_loc_policy="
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
.Lrpk_powersav:     .asciz "powersaving="
.Lrps_ps_on:        .asciz "powersaving=on\n"
.Lrps_ps_off:       .asciz "powersaving=off\n"
.Lrpk_hash_mode:    .asciz "hash_mode="

.section .bss.rptr_ota_pol, "aw", @nobits
.balign 4
.globl g_rptr_ota_policy
g_rptr_ota_policy:  .space 24
.globl g_rptr_ota_roots
g_rptr_ota_roots:   .space 128
.globl g_rptr_ota_owners
g_rptr_ota_owners:  .space 128
.globl g_rptr_wifi_ssid
g_rptr_wifi_ssid:   .space 36
.globl g_rptr_wifi_pwd
g_rptr_wifi_pwd:    .space 68
.globl g_rptr_wifi_en
g_rptr_wifi_en:     .space 4
.globl g_rptr_mqtt_iata
g_rptr_mqtt_iata:   .space 16
.globl g_rptr_mqtt_brokers
g_rptr_mqtt_brokers:.space 4

.section .text.mc_repeater_load_mcrs_flash, "ax", @progbits
.balign 4
.globl mc_repeater_load_mcrs_flash
.type mc_repeater_load_mcrs_flash, @function
mc_repeater_load_mcrs_flash:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    mv      s0, a0                  /* node */
    mv      s1, a1                  /* fl */
    mv      s2, a2                  /* data_base */
    mv      s3, a3                  /* scratch_4k */
    li      s4, 0                   /* got_id = 0 */

    la      t0, g_rptr_ota_policy
    la      t1, g_rptr_ota_roots;   sw t1, 0(t0)
    sw      zero, 4(t0)
    la      t1, g_rptr_ota_owners;  sw t1, 8(t0)
    sw      zero, 12(t0)
    li      t1, MCRS_BOARD_XIAO_C6; sb t1, 16(t0)
    li      t1, MCRS_ROLE_REPEATER; sb t1, 17(t0)
    sh      zero, 18(t0)
    sw      zero, 20(t0)

    la      t0, mc_storage_load_pair_safe
    beqz    t0, .Lrvr_done

    /* 1. Blob::Identity (base + 0x0000 / +0x1000) */
    mv      a0, s1
    mv      a1, s2
    li      t0, 0x1000
    add     a2, s2, t0
    mv      a3, s3
    li      a4, 128
    call    mc_storage_load_pair_safe
    li      t0, 96
    bne     a0, t0, .Lrvr_clk
    li      t0, 0
1:  add     t1, s3, t0; lbu t2, 0(t1); add t3, s0, t0; sb t2, 0(t3)
    addi    t0, t0, 1; li t4, 64; bltu t0, t4, 1b
    li      t0, 0
2:  addi    t1, t0, 64; add t1, s3, t1; lbu t2, 0(t1)
    addi    t3, s0, NODE_OFF_PUB_KEY; add t3, t3, t0; sb t2, 0(t3)
    addi    t0, t0, 1; li t4, 32; bltu t0, t4, 2b
    li      s4, 1

.Lrvr_clk:
    /* 2. Blob::Clock (base + 0x6000 / +0x7000) + journal scan */
    mv      a0, s1
    li      t0, 0x6000; add a1, s2, t0
    li      t0, 0x7000; add a2, s2, t0
    mv      a3, s3
    li      a4, 32
    call    mc_storage_load_pair_safe
    li      t0, 4
    blt     a0, t0, .Lrvr_prefs
    mv      s5, a0
    lbu     t0, 0(s3); lbu t1, 1(s3); slli t1, t1, 8; or t0, t0, t1
    lbu     t1, 2(s3); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 3(s3); slli t1, t1, 24; or s6, t0, t1

    li      t0, 8
    bne     s5, t0, .Lrvr_clk_set
    li      t0, 0x6000; add s5, s2, t0
    lw      a0, 12(s1); mv a1, s5; mv a2, s3; li a3, 24
    lw      t2, 0(s1); jalr ra, t2, 0
    lw      t0, 0(s3); li t1, 0x5352434D; li t6, 0
    bne     t0, t1, 1f; lw t6, 4(s3)
1:  sw      t6, 8(sp)
    lw      a0, 12(s1); li t0, 0x7000; add a1, s2, t0; mv a2, s3; li a3, 24
    lw      t2, 0(s1); jalr ra, t2, 0
    lw      t0, 0(s3); li t1, 0x5352434D; bne t0, t1, .Lrvr_clk_rd
    lw      t3, 4(s3); lw t6, 8(sp); beqz t6, 2f
    sub     t4, t3, t6; blez t4, .Lrvr_clk_rd
2:  li      t0, 0x7000; add s5, s2, t0

.Lrvr_clk_rd:
    lw      a0, 12(s1); mv a1, s5; mv a2, s3; li a3, 4096
    lw      t2, 0(s1); jalr ra, t2, 0
    bnez    a0, .Lrvr_clk_set
    li      t0, 24
    li      t5, 4096
.Lrvr_cj:
    bgeu    t0, t5, .Lrvr_clk_set
    add     t1, s3, t0
    lw      t2, 0(t1)
    lw      t3, 4(t1)
    li      t4, -1
    bne     t2, t4, 1f
    beq     t3, t4, .Lrvr_clk_set
1:  not     t4, t2
    bne     t3, t4, 2f
    mv      s6, t2
2:  addi    t0, t0, 8
    j       .Lrvr_cj

.Lrvr_clk_set:
    addi    s6, s6, 1
    lw      t0, NODE_OFF_RTC_SEC(s0)
    bleu    s6, t0, .Lrvr_prefs
    sw      s6, NODE_OFF_RTC_SEC(s0)

.Lrvr_prefs:
    la      t0, g_rptr_wifi_en;      li t1, 1;    sw t1, 0(t0)
    la      t0, g_rptr_mqtt_brokers; li t1, 0x08; sw t1, 0(t0)
    mv      a0, s1
    li      t0, 0x2000; add a1, s2, t0
    li      t0, 0x3000; add a2, s2, t0
    mv      a3, s3
    li      a4, 3072
    call    mc_storage_load_pair_safe
    blez    a0, .Lrvr_acl
    add     t0, s3, a0
    sb      zero, 0(t0)
    mv      s5, s3                  /* line cursor */

.Lrvr_line:
    lbu     t0, 0(s5)
    beqz    t0, .Lrvr_acl
    li      t1, '\r'; beq t0, t1, .Lrvr_sk1
    li      t1, '\n'; beq t0, t1, .Lrvr_sk1

    mv      t2, s5
1:  lbu     t0, 0(t2)
    beqz    t0, 2f
    li      t1, '\r'; beq t0, t1, 2f
    li      t1, '\n'; beq t0, t1, 2f
    addi    t2, t2, 1
    j       1b
2:  mv      s6, t2
    beqz    t0, 3f
    sb      zero, 0(t2)
    addi    s6, t2, 1
3:
    la      a1, .Lrpk_name;      call .Lrvr_pfx; bnez a0, .Lrvr_k_name
    la      a1, .Lrpk_pass;      call .Lrvr_pfx; bnez a0, .Lrvr_k_pass
    la      a1, .Lrpk_gpass;     call .Lrvr_pfx; bnez a0, .Lrvr_k_gpass
    la      a1, .Lrpk_owner;     call .Lrvr_pfx; bnez a0, .Lrvr_k_owner
    la      a1, .Lrpk_freq;      call .Lrvr_pfx; bnez a0, .Lrvr_k_freq
    la      a1, .Lrpk_bw;        call .Lrvr_pfx; bnez a0, .Lrvr_k_bw
    la      a1, .Lrpk_sf;        call .Lrvr_pfx; bnez a0, .Lrvr_k_sf
    la      a1, .Lrpk_cr;        call .Lrvr_pfx; bnez a0, .Lrvr_k_cr
    la      a1, .Lrpk_tx;        call .Lrvr_pfx; bnez a0, .Lrvr_k_tx
    la      a1, .Lrpk_rxgain;    call .Lrvr_pfx; bnez a0, .Lrvr_k_rxgain
    la      a1, .Lrpk_disfwd;    call .Lrvr_pfx; bnez a0, .Lrvr_k_disfwd
    la      a1, .Lrpk_af;        call .Lrvr_pfx; bnez a0, .Lrvr_k_af
    la      a1, .Lrpk_seen;      call .Lrvr_pfx; bnez a0, .Lrvr_k_seen
    la      a1, .Lrpk_fttl;      call .Lrvr_pfx; bnez a0, .Lrvr_k_fttl
    la      a1, .Lrpk_ota_root;  call .Lrvr_pfx; bnez a0, .Lrvr_k_root
    la      a1, .Lrpk_ota_owner; call .Lrvr_pfx; bnez a0, .Lrvr_k_otaown
    la      a1, .Lrpk_wifi_ssid; call .Lrvr_pfx; bnez a0, .Lrvr_k_wssid
    la      a1, .Lrpk_wifi_pwd;  call .Lrvr_pfx; bnez a0, .Lrvr_k_wpwd
    la      a1, .Lrpk_wifi_en;   call .Lrvr_pfx; bnez a0, .Lrvr_k_wen
    la      a1, .Lrpk_mqtt_iata; call .Lrvr_pfx; bnez a0, .Lrvr_k_miata
    la      a1, .Lrpk_mqtt_brk;  call .Lrvr_pfx; bnez a0, .Lrvr_k_mbrk
    la      a1, .Lrpk_time_sync;    call .Lrvr_pfx; bnez a0, .Lrvr_k_tsync
    la      a1, .Lrpk_time_serve;   call .Lrvr_pfx; bnez a0, .Lrvr_k_tserve
    la      a1, .Lrpk_time_beacons; call .Lrvr_pfx; bnez a0, .Lrvr_k_tbeac
    la      a1, .Lrpk_time_server;  call .Lrvr_pfx; bnez a0, .Lrvr_k_tsrv
    la      a1, .Lrpk_lat;          call .Lrvr_pfx; bnez a0, .Lrvr_k_lat
    la      a1, .Lrpk_lon;          call .Lrvr_pfx; bnez a0, .Lrvr_k_lon
    la      a1, .Lrpk_adc_mult;     call .Lrvr_pfx; bnez a0, .Lrvr_k_adcm
    la      a1, .Lrpk_adv_loc;      call .Lrvr_pfx; bnez a0, .Lrvr_k_aloc
    la      a1, .Lrpk_powersav;     call .Lrvr_pfx; bnez a0, .Lrvr_k_powersav
    la      a1, .Lrpk_hash_mode;    call .Lrvr_pfx; bnez a0, .Lrvr_k_hm
    j       .Lrvr_next

.Lrvr_k_name:
    lbu     t0, 0(a0); beqz t0, .Lrvr_next
    addi    a1, s0, NODE_OFF_NAME; li a2, 31; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_pass:
    lbu     t0, 0(a0); beqz t0, .Lrvr_next
    addi    a1, s0, NODE_OFF_ADMIN_PASS; li a2, 15; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_gpass:
    addi    a1, s0, NODE_OFF_GUEST_PASS; li a2, 15; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_owner:
    la      a1, g_rptr_owner_info; li a2, 63; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_freq:
    li      a1, 1000000; call .Lrvr_scaled
    li      t0, 150000000; bltu a0, t0, .Lrvr_next
    li      t0, 0x9502F900; bgtu a0, t0, .Lrvr_next
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0); j .Lrvr_next
.Lrvr_k_bw:
    li      a1, 1000; call .Lrvr_scaled
    li      t0, 7000; bltu a0, t0, .Lrvr_next
    li      t0, 500000; bgtu a0, t0, .Lrvr_next
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0); j .Lrvr_next
.Lrvr_k_sf:
    li      a1, 1; call .Lrvr_scaled
    li      t0, 5; bltu a0, t0, .Lrvr_next
    li      t0, 12; bgtu a0, t0, .Lrvr_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    li      t0, 8; li t1, 32; bleu a0, t0, 1f; li t1, 16
1:  sh      t1, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(s0); j .Lrvr_next
.Lrvr_k_cr:
    li      a1, 1; call .Lrvr_scaled
    li      t0, 5; bltu a0, t0, .Lrvr_next
    li      t0, 8; bgtu a0, t0, .Lrvr_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0); j .Lrvr_next
.Lrvr_k_tx:
    call    .Lrvr_i32
    li      t0, -9; blt a0, t0, .Lrvr_next
    li      t0, 22; bgt a0, t0, .Lrvr_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0); j .Lrvr_next
.Lrvr_k_rxgain:
    li      a1, 1; call .Lrvr_scaled
    lbu     t0, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(s0)
    andi    t0, t0, ~1
    beqz    a0, 1f; ori t0, t0, 1
1:  sb      t0, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(s0); j .Lrvr_next
.Lrvr_k_disfwd:
    li      a1, 1; call .Lrvr_scaled
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, ~1
    bnez    a0, 1f; ori t0, t0, 1
1:  sh      t0, NODE_OFF_FLAGS(s0); j .Lrvr_next
.Lrvr_k_af:
    li      a1, 1
    call    .Lrvr_scaled
    li      t0, 99
    bgtu    a0, t0, .Lrvr_next
    la      t1, g_rptr_af
    beqz    t1, .Lrvr_next
    sw      a0, 0(t1)
    la      t1, g_rptr_af_set
    beqz    t1, .Lrvr_next
    li      t0, 1
    sw      t0, 0(t1)
    j       .Lrvr_next
.Lrvr_k_seen:
    li      a1, 1; call .Lrvr_scaled
    li      t0, RPTR_SEEN_MIN; bltu a0, t0, .Lrvr_next
    li      t0, RPTR_SEEN_MAX; bgtu a0, t0, .Lrvr_next
    sh      a0, NODE_OFF_SEEN_SIZE(s0); j .Lrvr_next
.Lrvr_k_fttl:
    li      a1, 1; call .Lrvr_scaled
    li      t0, 60; bgtu a0, t0, .Lrvr_next
    sb      a0, NODE_OFF_FLOOD_TTL(s0); j .Lrvr_next
.Lrvr_k_root:
    la      a1, g_rptr_ota_roots; call .Lrvr_fps
    la      t0, g_rptr_ota_policy; sw a0, 4(t0); j .Lrvr_next
.Lrvr_k_otaown:
    la      a1, g_rptr_ota_owners; call .Lrvr_fps
    la      t0, g_rptr_ota_policy; sw a0, 12(t0)
    j       .Lrvr_next
.Lrvr_k_wssid:
    la      a1, g_rptr_wifi_ssid; li a2, 32; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_wpwd:
    la      a1, g_rptr_wifi_pwd;  li a2, 64; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_wen:
    li      a1, 1; call .Lrvr_scaled
    la      t0, g_rptr_wifi_en; sw a0, 0(t0); j .Lrvr_next
.Lrvr_k_miata:
    la      a1, g_rptr_mqtt_iata; li a2, 15; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_mbrk:
    li      a1, 1; call .Lrvr_scaled
    la      t0, g_rptr_mqtt_brokers; sw a0, 0(t0); j .Lrvr_next
.Lrvr_k_tsync:
    li      a1, 1; call .Lrvr_scaled
    la      t0, mc_timesync_set_mode; beqz t0, .Lrvr_next; jalr ra, t0, 0
    j       .Lrvr_next
.Lrvr_k_lat:
    li      t2, 0
    lbu     t0, 0(a0); li t1, '-'; bne t0, t1, 1f; li t2, 1; addi a0, a0, 1
1:  sw      t2, 12(sp); li a1, 1000000; call .Lrvr_scaled; lw t2, 12(sp)
    beqz    t2, 2f; neg a0, a0
2:  sw      a0, NODE_OFF_LAT(s0); j .Lrvr_next
.Lrvr_k_lon:
    li      t2, 0
    lbu     t0, 0(a0); li t1, '-'; bne t0, t1, 1f; li t2, 1; addi a0, a0, 1
1:  sw      t2, 12(sp); li a1, 1000000; call .Lrvr_scaled; lw t2, 12(sp)
    beqz    t2, 2f; neg a0, a0
2:  sw      a0, NODE_OFF_LON(s0); j .Lrvr_next
.Lrvr_k_adcm:
    li      a1, 1000; call .Lrvr_scaled
    li      t0, 10000; bgtu a0, t0, .Lrvr_next
    sh      a0, NODE_OFF_ADC_MULT_X1000(s0); j .Lrvr_next
.Lrvr_k_aloc:
    li      a1, 1; call .Lrvr_scaled
    li      t0, 2; bgtu a0, t0, .Lrvr_next
    sb      a0, NODE_OFF_ADVERT_LOC_POLICY(s0); j .Lrvr_next
.Lrvr_k_powersav:
    lbu     t0, 0(a0)
    li      t1, '1'
    beq     t0, t1, .Lrvr_ps_set
    li      t1, 't'
    beq     t0, t1, .Lrvr_ps_set
    li      t1, 'o'
    bne     t0, t1, .Lrvr_ps_chk_off
    lbu     t2, 1(a0)
    li      t1, 'n'
    beq     t2, t1, .Lrvr_ps_set
    li      t1, 'f'
    beq     t2, t1, .Lrvr_ps_clr
    j       .Lrvr_next
.Lrvr_ps_chk_off:
    li      t1, '0'
    beq     t0, t1, .Lrvr_ps_clr
    li      t1, 'f'
    beq     t0, t1, .Lrvr_ps_clr
    j       .Lrvr_next
.Lrvr_ps_set:
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_POWERSAVING
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lrvr_next
.Lrvr_ps_clr:
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, ~NODE_FLAG_POWERSAVING
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lrvr_next
.Lrvr_k_hm:
    li      a1, 1
    call    .Lrvr_scaled
    li      t1, 2
    bgtu    a0, t1, .Lrvr_next
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, ~NODE_FLAG_HASH_MODE_MASK
    slli    a0, a0, NODE_FLAG_HASH_MODE_SHIFT
    or      t0, t0, a0
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lrvr_next
.Lrvr_k_tserve:
    li      a1, 1; call .Lrvr_scaled
    la      t0, mc_timeserve_set_enabled; beqz t0, .Lrvr_next
    mv      a1, a0; mv a0, s0; jalr ra, t0, 0
    j       .Lrvr_next
.Lrvr_k_tbeac:
    li      a1, 1; call .Lrvr_scaled
    la      t0, mc_timeserve_set_beacons; beqz t0, .Lrvr_next; jalr ra, t0, 0
    j       .Lrvr_next
.Lrvr_k_tsrv:
    li      a1, 0; li t1, 63
1:  bgeu    a1, t1, 2f
    add     t2, a0, a1; lbu t2, 0(t2); beqz t2, 2f
    addi    a1, a1, 1; j 1b
2:  beqz    a1, .Lrvr_next
    la      t0, mc_timeserve_set_server; beqz t0, .Lrvr_next; jalr ra, t0, 0

.Lrvr_next:
    mv      s5, s6
    j       .Lrvr_line
.Lrvr_sk1:
    addi    s5, s5, 1
    j       .Lrvr_line

.Lrvr_acl:
    /* 4. Blob::Acl (base + 0x4000 / +0x5000): 136B records -> NODE_OFF_NEIGHBORS (perm @ +39) */
    mv      a0, s1
    li      t0, 0x4000; add a1, s2, t0
    li      t0, 0x5000; add a2, s2, t0
    mv      a3, s3
    li      a4, 3584
    call    mc_storage_load_pair_safe
    li      t0, 136
    blt     a0, t0, .Lrvr_done
    mv      s5, a0
    li      s6, 0                   /* byte off */
    li      t5, 0                   /* nbr count */
    addi    t6, s0, NODE_OFF_NEIGHBORS
.Lrvr_acl_lp:
    addi    t0, s6, 136
    bgtu    t0, s5, .Lrvr_acl_set
    li      t0, NEIGHBOR_MAX
    bgeu    t5, t0, .Lrvr_acl_set
    add     t1, s3, s6
    lbu     t2, 32(t1)
    beqz    t2, 3f
    li      t3, 0
1:  add     t4, t6, t3; sb zero, 0(t4); addi t3, t3, 1; li a2, NEIGHBOR_STRIDE; bltu t3, a2, 1b
    li      t3, 0
2:  add     a2, t1, t3; lbu a2, 0(a2); add t4, t6, t3; sb a2, 0(t4)
    addi    t3, t3, 1; li a3, 32; bltu t3, a3, 2b
    sb      t2, 39(t6)
    addi    sp, sp, -16
    sw      t5, 0(sp)
    sw      t6, 4(sp)
    mv      a0, t6
    mv      a1, t2
    li      a2, 0
    call    mc_repeater_acl_upsert
    lw      t5, 0(sp)
    lw      t6, 4(sp)
    addi    sp, sp, 16
    addi    t6, t6, NEIGHBOR_STRIDE
    addi    t5, t5, 1
3:  addi    s6, s6, 136
    j       .Lrvr_acl_lp
.Lrvr_acl_set:
    sw      t5, NODE_OFF_NEIGHBOR_COUNT(s0)

.Lrvr_done:
    mv      a0, s4
    lw      s6, 16(sp)
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret

.Lrvr_pfx:
    mv      a0, s5
1:  lbu     t0, 0(a1); beqz t0, 2f
    lbu     t1, 0(a0); bne t0, t1, 3f
    addi    a1, a1, 1; addi a0, a0, 1; j 1b
2:  ret
3:  li      a0, 0; ret

.Lrvr_cstr:
    li      t0, 0
1:  bgeu    t0, a2, 2f
    add     t1, a0, t0; lbu t1, 0(t1); beqz t1, 2f
    add     t2, a1, t0; sb t1, 0(t2); addi t0, t0, 1; j 1b
2:  add     t2, a1, t0; sb zero, 0(t2); ret

.Lrvr_scaled:
    mv      t0, a0; mv t1, a1; li a0, 0; li t2, 10
1:  lbu     t3, 0(t0); addi t4, t3, -'0'; bgeu t4, t2, 2f
    mul     a0, a0, t2; add a0, a0, t4; addi t0, t0, 1; j 1b
2:  mul     a0, a0, t1; li t4, '.'; bne t3, t4, 4f; addi t0, t0, 1
3:  divu    t1, t1, t2; beqz t1, 4f
    lbu     t3, 0(t0); addi t0, t0, 1; addi t4, t3, -'0'; bgeu t4, t2, 4f
    mul     t4, t4, t1; add a0, a0, t4; j 3b
4:  ret

.Lrvr_i32:
    mv      t0, a0; li a0, 0; li t1, 0; li t2, 10
    lbu     t3, 0(t0); li t4, '-'; bne t3, t4, 1f; li t1, 1; addi t0, t0, 1
1:  lbu     t3, 0(t0); addi t0, t0, 1; addi t4, t3, -'0'; bgeu t4, t2, 2f
    mul     a0, a0, t2; add a0, a0, t4; j 1b
2:  beqz    t1, 3f; neg a0, a0
3:  ret

.Lrvr_fps:
    addi    sp, sp, -16; sw ra, 12(sp)
    mv      t0, a0; mv t1, a1; li t2, 0
1:  li      t3, 4; bgeu t2, t3, 5f; li t3, 0
2:  li      t4, 32; bgeu t3, t4, 4f
    lbu     a0, 0(t0); call .Lrvr_nib; bltz a0, 5f; slli t5, a0, 4
    lbu     a0, 1(t0); call .Lrvr_nib; bltz a0, 5f; or t5, t5, a0
    add     t4, t1, t3; sb t5, 0(t4); addi t0, t0, 2; addi t3, t3, 1; j 2b
4:  addi    t1, t1, 32; addi t2, t2, 1
    lbu     t4, 0(t0); li t5, ','; bne t4, t5, 5f; addi t0, t0, 1; j 1b
5:  mv      a0, t2; lw ra, 12(sp); addi sp, sp, 16; ret

.Lrvr_nib:
    addi    t4, a0, -'0'; li t6, 10; bltu t4, t6, 1f
    ori     a0, a0, 0x20; addi t4, a0, -'a'; li t6, 6; bgeu t4, t6, 2f; addi t4, t4, 10
1:  mv      a0, t4; ret
2:  li      a0, -1; ret
.size mc_repeater_load_mcrs_flash, .-mc_repeater_load_mcrs_flash

/* ============================================================================
 * u32 mc_repeater_save_powersaving(NodeState *node, const FlashOps *fl,
 *                                  u32 data_base, u8 *scratch_4k) -> 1=ok, 0=err
 *   Loads Blob::Prefs (+0x2000/+0x3000), preserves all lines except any
 *   existing "powersaving=..." line, appends "powersaving=on\n" or
 *   "powersaving=off\n", and saves back via mc_storage_save_pair_safe.
 * ============================================================================ */
.section .text.mc_repeater_save_powersaving, "ax", @progbits
.balign 4
.globl mc_repeater_save_powersaving
.type mc_repeater_save_powersaving, @function
mc_repeater_save_powersaving:
    beqz    a0, .Lrsp_zero
    beqz    a1, .Lrsp_zero
    beqz    a3, .Lrsp_zero

    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    mv      s0, a0                      /* node */
    mv      s1, a1                      /* fl */
    mv      s2, a2                      /* data_base */
    mv      s3, a3                      /* scratch_4k: [0..2047]=in, [2048..4095]=out */

    la      t0, mc_storage_load_pair_safe
    beqz    t0, .Lrsp_fail
    la      t1, mc_storage_save_pair_safe
    beqz    t1, .Lrsp_fail

    /* 1. Read existing Blob::Prefs into scratch_4k[0..1999] */
    mv      a0, s1
    li      t2, 0x2000
    add     a1, s2, t2
    li      t2, 0x3000
    add     a2, s2, t2
    mv      a3, s3
    li      a4, 2000
    jalr    ra, t0, 0
    mv      s4, a0                      /* in_len */
    bgez    s4, 1f
    li      s4, 0
1:  li      t0, 2000
    bleu    s4, t0, 2f
    mv      s4, t0
2:
    /* 2. Filter lines from in_buf (s3, len s4) -> out_buf (s3 + 2048, pos s5) */
    li      s5, 0                       /* out_pos */
    li      s6, 0                       /* in_pos */
    li      t6, 2048
    add     t6, s3, t6                  /* out_buf */

.Lrsp_line:
    bgeu    s6, s4, .Lrsp_append
    /* Find line end (index of '\n' + 1, or s4) */
    mv      t0, s6
.Lrsp_scan:
    bgeu    t0, s4, .Lrsp_scan_done
    add     t1, s3, t0
    lbu     t1, 0(t1)
    addi    t0, t0, 1
    li      t2, '\n'
    bne     t1, t2, .Lrsp_scan
.Lrsp_scan_done:
    /* Line is [s6 .. t0). Check if it starts with "powersaving=" (12B) or "hash_mode=" (10B) */
    sub     t3, t0, s6                  /* line_len */
    li      t4, 12
    bltu    t3, t4, .Lrsp_chk_hm
    la      t5, .Lrpk_powersav
    li      a4, 0
.Lrsp_cmp:
    bgeu    a4, t4, .Lrsp_skip          /* matched all 12 bytes -> skip line */
    add     a5, s3, s6
    add     a5, a5, a4
    lbu     a5, 0(a5)
    add     a6, t5, a4
    lbu     a6, 0(a6)
    bne     a5, a6, .Lrsp_chk_hm
    addi    a4, a4, 1
    j       .Lrsp_cmp
.Lrsp_chk_hm:
    li      t4, 10
    bltu    t3, t4, .Lrsp_keep
    la      t5, .Lrpk_hash_mode
    li      a4, 0
.Lrsp_cmp_hm:
    bgeu    a4, t4, .Lrsp_skip
    add     a5, s3, s6
    add     a5, a5, a4
    lbu     a5, 0(a5)
    add     a6, t5, a4
    lbu     a6, 0(a6)
    bne     a5, a6, .Lrsp_keep
    addi    a4, a4, 1
    j       .Lrsp_cmp_hm

.Lrsp_keep:
    /* Copy [s6 .. t0) into out_buf while s5 < 1980 */
    mv      a4, s6
    li      t4, 1980
.Lrsp_cp:
    bgeu    a4, t0, .Lrsp_skip
    bgeu    s5, t4, .Lrsp_skip
    add     a5, s3, a4
    lbu     a5, 0(a5)
    add     a6, t6, s5
    sb      a5, 0(a6)
    addi    s5, s5, 1
    addi    a4, a4, 1
    j       .Lrsp_cp

.Lrsp_skip:
    mv      s6, t0
    j       .Lrsp_line

.Lrsp_append:
    /* 3. Ensure trailing '\n' if out_pos > 0 and last byte != '\n' */
    beqz    s5, .Lrsp_put_ps
    addi    t0, s5, -1
    add     t0, t6, t0
    lbu     t0, 0(t0)
    li      t1, '\n'
    beq     t0, t1, .Lrsp_put_ps
    add     t0, t6, s5
    sb      t1, 0(t0)
    addi    s5, s5, 1

.Lrsp_put_ps:
    /* 4. Append "powersaving=on\n" or "powersaving=off\n" */
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, NODE_FLAG_POWERSAVING
    la      t1, .Lrps_ps_off
    beqz    t0, 1f
    la      t1, .Lrps_ps_on
1:  lbu     t2, 0(t1)
    beqz    t2, .Lrsp_put_hm
    add     t3, t6, s5
    sb      t2, 0(t3)
    addi    s5, s5, 1
    addi    t1, t1, 1
    j       1b

.Lrsp_put_hm:
    la      t1, .Lrpk_hash_mode
2:  lbu     t2, 0(t1)
    beqz    t2, 3f
    add     t3, t6, s5
    sb      t2, 0(t3)
    addi    s5, s5, 1
    addi    t1, t1, 1
    j       2b
3:  lhu     t0, NODE_OFF_FLAGS(s0)
    srli    t0, t0, NODE_FLAG_HASH_MODE_SHIFT
    andi    t0, t0, 3
    li      t1, 2
    bleu    t0, t1, 4f
    li      t0, 0
4:  addi    t0, t0, '0'
    add     t3, t6, s5
    sb      t0, 0(t3)
    li      t0, '\n'
    sb      t0, 1(t3)
    addi    s5, s5, 2

.Lrsp_save:
    /* 5. Save out_buf (t6, len s5) to Blob::Prefs (+0x2000/+0x3000) */
    mv      a0, s1
    li      t0, 0x2000
    add     a1, s2, t0
    li      t0, 0x3000
    add     a2, s2, t0
    mv      a3, t6
    mv      a4, s5
    la      t0, mc_storage_save_pair_safe
    jalr    ra, t0, 0
    j       .Lrsp_ret

.Lrsp_fail:
    li      a0, 0
.Lrsp_ret:
    lw      s6, 16(sp)
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
.Lrsp_zero:
    li      a0, 0
    ret
.size mc_repeater_save_powersaving, .-mc_repeater_save_powersaving

.section .text.mc_repeater_save_clock, "ax", @progbits
.balign 4
.globl mc_repeater_save_clock
.type mc_repeater_save_clock, @function
mc_repeater_save_clock:
    beqz    a0, .Lsc_zero
    beqz    a1, .Lsc_zero
    la      t0, mc_storage_save_pair_safe
    beqz    t0, .Lsc_zero
    lw      t1, NODE_OFF_RTC_SEC(a0)
    li      t2, 1715806200
    bltu    t1, t2, .Lsc_zero
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      t1, 0(sp)
    mv      a0, a1
    li      t1, 0x6000
    add     a1, a2, t1
    li      t1, 0x7000
    add     a2, a2, t1
    mv      a3, sp
    li      a4, 4
    jalr    ra, t0, 0
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
.Lsc_zero:
    li      a0, 0
    ret
.size mc_repeater_save_clock, .-mc_repeater_save_clock
