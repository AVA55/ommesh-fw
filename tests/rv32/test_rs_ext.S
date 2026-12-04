/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Phase 2 Extended Subsystems & Bug-Fix Suite
 * Runs under wsl qemu-riscv32-static (Linux RV32 syscalls: write=64, exit=93).
 * Links REAL arch/rv32/{crypto,core,proto} sources (no stubs).
 * Optional: also link arch/rv32/radio/lr2021.S to run the LR2021 CAD #52 checks
 * (weak refs; a minimal in-file mock HAL serves the SPI bus).
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

.equ SYS_WRITE,                 64
.equ SYS_EXIT,                  93

/* LR2021 driver is optional for this suite (weak refs -> 0 when not linked) */
.weak lr2021_init
.weak lr2021_cad
.weak lr2021_cad_timeout_ms
.equ T_LR_IRQ_CAD_DETECTED,     (1 << 7)
.equ T_LR_IRQ_CAD_DONE,         (1 << 20)

.equ CMD_SET_DEFAULT_FLOOD_SCOPE, 63
.equ CMD_GET_DEFAULT_FLOOD_SCOPE, 64
.equ RESP_CODE_DEFAULT_FLOOD_SCOPE, 28

/* Struct sizes matching the arch/rv32/proto sources */
.equ ACK_TABLE_SIZE,            1416
.equ FG_STRUCT_SIZE,            912
.equ ROOM_STRUCT_SIZE,          6644
.equ BR_STRUCT_SIZE,            1068
.equ REG_TABLE_SIZE,            324

/* Strict NOR Flash Simulator (8 sectors x 4096B = 32 KiB) */
.equ SIM_SECTORS,               8
.equ SIM_FLASH_SIZE,            (SIM_SECTORS * 4096)

.section .rodata.test_rs_ext, "a", @progbits
.Lmsg_banner:       .asciz "=== MeshCore RV32 Phase 2 Extended & Bug-Fix Test Suite ===\n"
.Lmsg_pass:         .asciz "[PASS] "
.Lmsg_fail:         .asciz "[FAIL] "
.Lmsg_nl:           .asciz "\n"
.Lmsg_all_ok:       .asciz "ALL RV32 PHASE 2 TESTS PASSED!\n"
.Lmsg_cad_skip:     .asciz "[SKIP] lr2021_cad_fix52_symbol_timeout_done_only_clear (link arch/rv32/radio/lr2021.S to run)\n"
.Lmsg_some_fail:    .asciz "SOME RV32 PHASE 2 TESTS FAILED!\n"

.Ltname_1:          .asciz "mcrs_v3_info_peer_data_sync_acl_page"
.Ltname_2:          .asciz "ack_table_32_slots_primary_overflow"
.Ltname_3:          .asciz "flood_guard_dedup_20s_and_short_route"
.Ltname_4:          .asciz "pass_throttle_10_per_10min"
.Ltname_5:          .asciz "dutycycle_shared_1_to_99"
.Ltname_6:          .asciz "regions_vectors_and_filter"
.Ltname_7:          .asciz "room_server_posts_push_ack_cli"
.Ltname_8:          .asciz "timesync_ed25519_beacon_and_nonce_rtt"
.Ltname_9:          .asciz "bridge_lvsitanos_fletcher_antiloop"
.Ltname_10:         .asciz "uplink_mqtt_ws_and_ed25519_jwt"
.Ltname_11:         .asciz "storage_log_safe_powerfail_nwrite"
.Ltname_12:         .asciz "storage_pair_safe_fix59_and_rescue_fix61"
.Ltname_13:         .asciz "lfs_v1_upstream_key_migration"
.Ltname_14:         .asciz "crash_log_e01_e08_and_noise_floor"
.Ltname_15:         .asciz "lpp_and_i2c_sensors_ina_bme_sht_ds3231_desc"
.Ltname_16:         .asciz "gps_nmea_coherent_rmc_fix48"
.Ltname_17:         .asciz "ui_button_and_russian_cyrillic_render"
.Ltname_18:         .asciz "core_bugfixes_58_50_32_57_49_22_dyncr"
.Ltname_19:         .asciz "lr2021_cad_fix52_symbol_timeout_done_only_clear"

/* Test constants & strings */
.Lstr_ver_asm:      .ascii "v1.18.0-asm"
.Lstr_europe:       .ascii "Europe"
.Lstr_russia:       .ascii "Russia"
.Lstr_hash_eu:      .ascii "#Europe"
.Lstr_hash_omsk:    .ascii "#omsk"
.Lstr_ts_ctx:       .ascii "meshcore-time/1"
.Lcli_clk_sync:     .asciz "clock sync"
    .align 2
.Lts_chan_sec32:
    .byte 0x5d,0x13,0x04,0x3d,0x9a,0x5e,0x61,0xbc,0x61,0xae,0xb6,0x32,0x08,0xf5,0xc6,0x4e
    .zero 16
.Lstr_abcde:        .ascii "abcde"
.Lstr_other_sec:    .ascii "other"
.Lstr_cid:          .ascii "xiao-c6-node"
.Lstr_user:         .ascii "observer"
.Lstr_pass:         .ascii "jwt-token"
.Lstr_topic:        .ascii "meshcore/OMS/PK/packets"
.Lstr_aud:          .ascii "meshcoretel.ru"
.Lstr_rm_hello:     .ascii "Hello room!"
.Lstr_rm_cli_post:  .ascii "room.post System announcement"
.Lstr_rm_cli_stats: .ascii "room.stats"
.Lstr_rm_exp_stats: .asciz "posts=2 pushes=1"
.Lstr_ok:           .asciz "OK"
.Lstr_snap1:        .ascii "Snapshot_One_ContactList_V1"
.Lstr_snap2:        .ascii "Snapshot_Two_Torn_Uncommitted_Data"
.Lstr_snap3:        .ascii "Snapshot_Three_After_Torn_Recovery"
.Lstr_pair1:        .ascii "PairBlobV1"
.Lstr_pair2:        .ascii "PairBlobV2_Longer"
.Lstr_pair3:        .ascii "PairBlobV3"
.Lstr_rescue_hdr:   .ascii "MCRS-LNT\x01\x00\x00\x00\x00\x00\x00\x00"
.Lstr_lfs_magic:    .ascii "littlefs"
.Lstr_main_id:      .ascii "_main.id"

/* Expected crash log format strings */
.Lexp_e01:          .asciz "last reset: E01 pc=0003a1c4 lr=0002e819 r123"
.Lexp_e02:          .asciz "last reset: E02 oom=43008 pc=0003a1c4 lr=0002e819 r123"
.Lexp_e03:          .asciz "last reset: E03 pc=0003a1c4 lr=0002e819 mm=20001234"
.Lexp_e08:          .asciz "last reset: E08 sd=0x00000001 pc=00012340 lr=00000000 r9"

/* BME280 Bosch datasheet §8.2 worked example calibration & ADC data */
.Lbme_tp26:
    .byte 0x70,0x6b,0x43,0x67,0x18,0xfc,0x7d,0x8e,0x43,0xd6,0xd0,0x0b,0x27,0x0b
    .byte 0x8c,0x00,0xf9,0xff,0x8c,0x3c,0xf8,0xc6,0x70,0x17,0x00,0x4b
.Lbme_hum7:
    .byte 0x6a,0x01,0x00,0x13,0x0d,0x00,0x1e
.Lbme_data8:
    .byte 0x65,0x5a,0xc0,0x7e,0xed,0x00,0x6d,0x60

/* SHT3x/4x replies with verified Sensirion CRC-8 */
.Lsht_ok:           .byte 0x66,0x66,0x93, 0x80,0x00,0xA2
.Lsht_zero_h:       .byte 0x66,0x66,0x93, 0x00,0x00,0x81
.Lsht_max_h:        .byte 0x66,0x66,0x93, 0xFF,0xFF,0xAC
.Lsht_bad_crc:      .byte 0x66,0x66,0x92, 0x80,0x00,0xA2

/* DS3231 leap day: 2024-02-29 23:59:59 UTC -> 1709251199 */
.Lds_leap:          .byte 0x59,0x59,0x23, 5, 0x29,0x02,0x24
.Lds_12h_noon:      .byte 0x00,0x00,0x72, 5, 0x29,0x02,0x24 /* 12:00:00 PM -> 1709208000 */
.Lds_bad_noleap:    .byte 0x00,0x00,0x12, 4, 0x29,0x02,0x23 /* 2023-02-29 invalid */

/* MLX90614 SMBus descriptor test: addr=0x5A, reg=0x07, LE u16 0x3AC2 (15042), PEC=0x67 */
.Lmlx_raw_ok:       .byte 0xC2, 0x3A, 0x67
.Lmlx_raw_bad:      .byte 0xC2, 0x3A, 0x66

/* Verified NMEA 0183 sentences */
.Lnmea_rmc_ok:      .ascii "$GNRMC,235959.00,A,5545.0000,N,03737.0500,E,0.0,0.0,311224,,,A*42"
.Lnmea_rmc_ok_end:
.Lnmea_gga_mid:     .ascii "$GNGGA,000001.00,5545.0000,N,03737.0500,E,1,08,0.9,152.345,M,0.0,M,,*42"
.Lnmea_gga_mid_end:
.Lnmea_rmc_v:       .ascii "$GNRMC,000002.00,V,5545.0000,N,03737.0500,E,0.0,0.0,010125,,,N*59"
.Lnmea_rmc_v_end:
.Lnmea_rmc_apr31:   .ascii "$GNRMC,120000.00,A,5545.0000,N,03737.0500,E,0.0,0.0,310425,,,A*46"
.Lnmea_rmc_apr31_end:
.Lnmea_bad_cs:      .ascii "$GNRMC,235959.00,A,5545.0000,N,03737.0500,E,0.0,0.0,311224,,,A*43"
.Lnmea_bad_cs_end:

/* CLI Phase 2 test strings */
.Lcli_mcrs:         .asciz "mcrs"
.Lcli_fw:           .asciz "fw"
.Lcli_set_gp:       .asciz "set guest.password secret"
.Lcli_get_gp:       .asciz "get guest.password"
.Lcli_exp_gp:       .asciz "> secret"
.Lcli_clr_gp:       .asciz "set guest.password"
.Lcli_exp_empty:    .asciz "> "
.Lcli_set_oi:       .asciz "set owner.info Ivan|Omsk"
.Lcli_get_oi:       .asciz "get owner.info"
.Lcli_exp_oi:       .asciz "> Ivan\nOmsk"
.Lcli_clr_oi:       .asciz "set owner.info"
.Lcli_set_seen_ok:  .asciz "set seen.size 256"
.Lcli_get_seen:     .asciz "get seen.size"
.Lcli_exp_256:      .asciz "> 256"
.Lcli_set_seen_bad: .asciz "set seen.size 100"
.Lcli_set_fttl_ok:  .asciz "set flood.ttl 30"
.Lcli_get_fttl:     .asciz "get flood.ttl"
.Lcli_exp_30:       .asciz "> 30"
.Lcli_set_fttl_bad: .asciz "set flood.ttl 3"
.Lcli_set_af_ok:    .asciz "set af 99"
.Lcli_get_af:       .asciz "get af"
.Lcli_exp_99:       .asciz "> 99"

/* LittleFS v1 CRC-32 nibble table for synthetic LFS image builder in test 13 */
.align 2
.Lt_lfs_rtab:
    .word 0x00000000, 0x1DB71064, 0x3B6E20C8, 0x26D930AC
    .word 0x76DC4190, 0x6B6B51F4, 0x4DB26158, 0x5005713C
    .word 0xEDB88320, 0xF00F9344, 0xD6D6A3E8, 0xCB61B38C
    .word 0x9B64C2B0, 0x86D3D2D4, 0xA00AE278, 0xBDBDF21C

.Lws_mask4:         .byte 0x37, 0xFA, 0x21, 0x3D
.Lpeer_pfx:         .byte 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF

.section .bss.test_rs_ext, "aw", @nobits
.align 2
.Lfail_count:       .space 4
.Lnode1:            .space NODE_STRUCT_SIZE
.Lnode2:            .space NODE_STRUCT_SIZE
.Lpkt1:             .space PKT_STRUCT_SIZE
.Lpkt2:             .space PKT_STRUCT_SIZE
.Lack_tbl:          .space ACK_TABLE_SIZE
.Lfg:               .space FG_STRUCT_SIZE
.Lduty:             .space 16
.Lreg_tbl:          .space REG_TABLE_SIZE
.Lroom:             .space ROOM_STRUCT_SIZE
.Lts_state:         .space 12
.Lbr_a:             .space BR_STRUCT_SIZE
.Lbr_b:             .space BR_STRUCT_SIZE
.Lbr_c:             .space BR_STRUCT_SIZE
.Llog_st:           .space 32
.Lcrash_log:        .space 24
.Lnf_state:         .space 16
.Lgps_st:           .space 32
.Lui_st:            .space 32
.Lfb1:              .space 1024
.Lfb2:              .space 1024
.Lbuf1:             .space 512
.Lbuf2:             .space 512
.Lbuf3:             .space 512
.Lseed1:            .space 32
.Lseed2:            .space 32
.Lseed3:            .space 32
.Lpub3:             .space 32
.Lprv3:             .space 64
.Lsecret:           .space 32
.Ltok85:            .space 96
.Lrcfg:             .space RCFG_STRUCT_SIZE
.Ldesc_buf:         .space 24
.Lread_buf:         .space 16
.Llfs_img:          .space 1024        /* 8 x 128B blocks */

/* Strict NOR Flash Simulator state */
.Lsim_ops:          .space 16
.Lsim_flash:        .space SIM_FLASH_SIZE
.Lsim_wcnt:         .space (SIM_FLASH_SIZE / 4) /* per-word write counter (u8), max 2! */
.Lsim_fail_read:    .space 4            /* addr >= this fails read (-1 = disabled) */
.Lsim_fail_write_n: .space 4            /* fail Nth write call (0 = disabled) */
.Lsim_write_calls:  .space 4
.Lsim_erase_calls:  .space 4
.Lsim_nwrite_err:   .space 4            /* incremented if any word written >2 times or 0->1 bit flip! */

/* Minimal LR2021 SPI mock state (test 19, only used when lr2021.S is linked) */
.Lm_flags:          .space 4
.Lm_pending:        .space 4
.Lm_cad_result:     .space 4
.Lm_cad_delay:      .space 4            /* 0 = immediate, >0 = ms, -1 = never completes */
.Lm_cad_countdown:  .space 4            /* -1 = inactive */
.Lm_cad_completed:  .space 4
.Lm_rx_restarts:    .space 4
.Lm_ms:             .space 4

/* ============================================================================
 * Test Helper Routines + Strict NOR Flash Simulator
 * ============================================================================ */
.section .text.test_rs_helpers, "ax", @progbits
.balign 4

.Lprint_str:
    mv      t0, a0
    li      t1, 0
.Lps_len:
    add     t2, t0, t1
    lbu     t3, 0(t2)
    beqz    t3, .Lps_go
    addi    t1, t1, 1
    j       .Lps_len
.Lps_go:
    mv      a1, t0
    mv      a2, t1
    li      a0, 1
    li      a7, SYS_WRITE
    ecall
    ret

.Lreport:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a1
    beqz    a0, .Lrep_fail
    la      a0, .Lmsg_pass
    call    .Lprint_str
    j       .Lrep_name
.Lrep_fail:
    la      t0, .Lfail_count
    lw      t1, 0(t0)
    addi    t1, t1, 1
    sw      t1, 0(t0)
    la      a0, .Lmsg_fail
    call    .Lprint_str
.Lrep_name:
    mv      a0, s0
    call    .Lprint_str
    la      a0, .Lmsg_nl
    call    .Lprint_str
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    addi    sp, sp, 16
    ret

.Lmemcmp:
    beqz    a2, .Lmc_eq
    lbu     t0, 0(a0)
    lbu     t1, 0(a1)
    bne     t0, t1, .Lmc_ne
    addi    a0, a0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       .Lmemcmp
.Lmc_eq:
    li      a0, 0
    ret
.Lmc_ne:
    li      a0, 1
    ret

/* Check buffer (a0, a1) == cstr a2 -> 1/0 */
.Lstreq_buf:
    li      t0, 0
.Lsb_lp:
    add     t1, a2, t0
    lbu     t2, 0(t1)
    beqz    t2, .Lsb_end
    bgeu    t0, a1, .Lsb_no
    add     t3, a0, t0
    lbu     t4, 0(t3)
    bne     t4, t2, .Lsb_no
    addi    t0, t0, 1
    j       .Lsb_lp
.Lsb_end:
    beq     t0, a1, .Lsb_yes
.Lsb_no:
    li      a0, 0
    ret
.Lsb_yes:
    li      a0, 1
    ret

/* Zero memory (a0 = ptr, a1 = word-multiple bytes) */
.Lzero_mem:
    beqz    a1, .Lzm_done
    sw      zero, 0(a0)
    addi    a0, a0, 4
    addi    a1, a1, -4
    j       .Lzero_mem
.Lzm_done:
    ret

/* Init test node (a0 = NodeState*, a1 = seed_base_byte) */
.Linit_node:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    mv      s0, a0
    mv      s1, a1

    li      a1, NODE_STRUCT_SIZE
    call    .Lzero_mem

    la      t0, .Lseed1
    li      t1, 0
    li      t2, 32
.Lin_sd:
    add     t3, s1, t1
    add     t4, t0, t1
    sb      t3, 0(t4)
    addi    t1, t1, 1
    bltu    t1, t2, .Lin_sd

    la      a0, .Lseed1
    mv      a1, s0
    addi    a2, s0, NODE_OFF_PUB_KEY
    call    mc_ed25519_from_seed

    li      t0, 869618000
    sw      t0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 62500
    sw      t0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    li      t0, 8
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    li      t0, 5
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    li      t0, 22
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    li      t0, 32
    sh      t0, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(s0)
    li      t0, 1735689600
    sw      t0, NODE_OFF_RTC_SEC(s0)
    li      t0, MC_ADV_TYPE_REPEATER
    sb      t0, NODE_OFF_ROLE(s0)
    li      t0, 64
    sb      t0, NODE_OFF_MAX_HOPS(s0)
    li      t0, 6                       /* BOARD_XIAO_C6 */
    sb      t0, NODE_OFF_BOARD_ID(s0)
    li      t0, 1
    sh      t0, NODE_OFF_FLAGS(s0)
    li      t0, 3920
    sh      t0, NODE_OFF_BATT_MV(s0)
    li      t0, 'X'
    sb      t0, (NODE_OFF_NAME + 0)(s0)
    li      t0, 'I'
    sb      t0, (NODE_OFF_NAME + 1)(s0)
    li      t0, 'A'
    sb      t0, (NODE_OFF_NAME + 2)(s0)
    li      t0, 'O'
    sb      t0, (NODE_OFF_NAME + 3)(s0)
    sb      zero, (NODE_OFF_NAME + 4)(s0)

    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    addi    sp, sp, 32
    ret

/* --- Strict NOR Flash Simulator (enforces 1->0 only & nWRITE <= 2!) --- */
.Lsim_reset:
    la      t0, .Lsim_flash
    li      t1, SIM_FLASH_SIZE
    li      t2, -1                      /* erased = 0xFFFFFFFF */
.Lsr_ff:
    sw      t2, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, .Lsr_ff

    la      t0, .Lsim_wcnt
    li      t1, (SIM_FLASH_SIZE / 4)
.Lsr_wc:
    sw      zero, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, .Lsr_wc

    la      t0, .Lsim_fail_read
    li      t1, -1
    sw      t1, 0(t0)
    la      t0, .Lsim_fail_write_n
    sw      zero, 0(t0)
    la      t0, .Lsim_write_calls
    sw      zero, 0(t0)
    la      t0, .Lsim_erase_calls
    sw      zero, 0(t0)
    la      t0, .Lsim_nwrite_err
    sw      zero, 0(t0)

    la      t0, .Lsim_ops
    la      t1, .Lsim_cb_read
    sw      t1, 0(t0)
    la      t1, .Lsim_cb_write
    sw      t1, 4(t0)
    la      t1, .Lsim_cb_erase
    sw      t1, 8(t0)
    sw      zero, 12(t0)
    ret

/* u32 read(ctx, addr, buf, len) -> 0=ok, 1=err */
.Lsim_cb_read:
    la      t0, .Lsim_fail_read
    lw      t0, 0(t0)
    bltz    t0, .Lscbr_ok_chk
    bgeu    a1, t0, .Lscbr_err
.Lscbr_ok_chk:
    add     t0, a1, a3
    li      t1, SIM_FLASH_SIZE
    bgtu    t0, t1, .Lscbr_err
    la      t0, .Lsim_flash
    add     t0, t0, a1
    mv      t1, a2
    mv      t2, a3
.Lscbr_cp:
    beqz    t2, .Lscbr_ok
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    j       .Lscbr_cp
.Lscbr_ok:
    li      a0, 0
    ret
.Lscbr_err:
    li      a0, 1
    ret

/* u32 write(ctx, addr, buf, len) -> 0=ok, 1=err; enforces nWRITE <= 2 & NOR 1->0! */
.Lsim_cb_write:
    la      t0, .Lsim_write_calls
    lw      t1, 0(t0)
    addi    t1, t1, 1
    sw      t1, 0(t0)
    la      t0, .Lsim_fail_write_n
    lw      t2, 0(t0)
    beqz    t2, .Lscbw_go
    beq     t1, t2, .Lscbw_err          /* injected power-fail/write error! */
.Lscbw_go:
    add     t0, a1, a3
    li      t1, SIM_FLASH_SIZE
    bgtu    t0, t1, .Lscbw_err

    la      t0, .Lsim_flash
    la      t1, .Lsim_wcnt
    li      t2, 0                       /* offset in 4B steps */
.Lscbw_wlp:
    bgeu    t2, a3, .Lscbw_ok
    add     t3, a1, t2                  /* flash addr */
    srli    t4, t3, 2                   /* word idx */
    add     t5, t1, t4
    lbu     t6, 0(t5)                   /* prev nWRITE */
    addi    t6, t6, 1
    sb      t6, 0(t5)
    li      a4, 2
    bleu    t6, a4, .Lscbw_nor
    la      a5, .Lsim_nwrite_err
    lw      a6, 0(a5)
    addi    a6, a6, 1
    sw      a6, 0(a5)
.Lscbw_nor:
    /* Check each byte only clears bits (old & new == new) and apply old &= new */
    add     t5, t0, t3                  /* flash byte ptr */
    add     a4, a2, t2                  /* src byte ptr */
    li      a5, 0
.Lscbw_blp:
    lbu     a6, 0(t5)                   /* old */
    lbu     a7, 0(a4)                   /* new */
    and     t6, a6, a7
    beq     t6, a7, .Lscbw_bst
    /* Illegal 0->1 bit flip without erase! */
    la      t4, .Lsim_nwrite_err
    lw      t3, 0(t4)
    addi    t3, t3, 1
    sw      t3, 0(t4)
.Lscbw_bst:
    sb      t6, 0(t5)
    addi    t5, t5, 1
    addi    a4, a4, 1
    addi    a5, a5, 1
    li      t4, 4
    bltu    a5, t4, .Lscbw_blp
    addi    t2, t2, 4
    j       .Lscbw_wlp
.Lscbw_ok:
    li      a0, 0
    ret
.Lscbw_err:
    li      a0, 1
    ret

/* u32 erase_sector(ctx, addr) -> 0=ok */
.Lsim_cb_erase:
    la      t0, .Lsim_erase_calls
    lw      t1, 0(t0)
    addi    t1, t1, 1
    sw      t1, 0(t0)
    li      t0, -4096
    and     a1, a1, t0
    li      t1, SIM_FLASH_SIZE
    bgeu    a1, t1, .Lscbe_err
    la      t0, .Lsim_flash
    add     t0, t0, a1
    li      t1, 4096
    li      t2, -1
.Lscbe_ff:
    sw      t2, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, .Lscbe_ff
    la      t0, .Lsim_wcnt
    srli    t2, a1, 2
    add     t0, t0, t2
    li      t1, 1024
.Lscbe_wc:
    sw      zero, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, .Lscbe_wc
    li      a0, 0
    ret
.Lscbe_err:
    li      a0, 1
    ret

/* ============================================================================
 * Minimal LR2021 mock HAL (SPI bus + busy/reset/fem/delay) for test 19.
 * Models delayed CAD completion so the #52 symbol-based timeout is exercised.
 * Not referenced unless arch/rv32/radio/lr2021.S is linked (gc-sections drops it).
 * ============================================================================ */
.section .text.test_rs_mock_hal, "ax", @progbits
.balign 4
.globl hal_radio_busy
.type hal_radio_busy, @function
hal_radio_busy:
    li      a0, 0
    ret
.size hal_radio_busy, .-hal_radio_busy

.globl hal_radio_reset
.type hal_radio_reset, @function
hal_radio_reset:
    ret
.size hal_radio_reset, .-hal_radio_reset

.globl hal_radio_fem_mode
.type hal_radio_fem_mode, @function
hal_radio_fem_mode:
    ret
.size hal_radio_fem_mode, .-hal_radio_fem_mode

.globl hal_delay_ms
.type hal_delay_ms, @function
hal_delay_ms:
    la      t0, .Lm_ms
    lw      t1, 0(t0)
    add     t1, t1, a0
    sw      t1, 0(t0)
    la      t0, .Lm_cad_countdown
    lw      t1, 0(t0)
    bltz    t1, .Lmhd_ret
    sub     t1, t1, a0
    sw      t1, 0(t0)
    bgtz    t1, .Lmhd_ret
    li      t2, -1
    sw      t2, 0(t0)
    la      t0, .Lm_cad_result
    lw      t2, 0(t0)
    la      t0, .Lm_flags
    lw      t3, 0(t0)
    or      t3, t3, t2
    sw      t3, 0(t0)
    la      t0, .Lm_cad_completed
    li      t2, 1
    sw      t2, 0(t0)
.Lmhd_ret:
    ret
.size hal_delay_ms, .-hal_delay_ms

.globl hal_spi_xfer
.type hal_spi_xfer, @function
hal_spi_xfer:
    li      t0, 2
    bltu    a2, t0, .Lmsx_ret
    li      t1, 0
    beqz    a0, .Lmsx_op
    lbu     t1, 0(a0)
    lbu     t2, 1(a0)
    slli    t1, t1, 8
    or      t1, t1, t2
.Lmsx_op:
    bnez    t1, .Lmsx_cmd
    /* NOP: status read / pending read response / IRQ flags */
    beqz    a1, .Lmsx_ret
    li      t2, 0x04
    sb      t2, 0(a1)
    sb      zero, 1(a1)
    la      t3, .Lm_pending
    lw      t4, 0(t3)
    sw      zero, 0(t3)
    beqz    t4, .Lmsx_irq
    /* Pending read: zero the payload, GET_VERSION -> major 0x01 */
    li      t5, 2
.Lmsx_z:
    bgeu    t5, a2, .Lmsx_ver
    add     t6, a1, t5
    sb      zero, 0(t6)
    addi    t5, t5, 1
    j       .Lmsx_z
.Lmsx_ver:
    li      t5, LR2021_CMD_GET_VERSION
    bne     t4, t5, .Lmsx_ret
    li      t5, 4
    bltu    a2, t5, .Lmsx_ret
    li      t5, 0x01
    sb      t5, 2(a1)
    li      t5, 0x19
    sb      t5, 3(a1)
    ret
.Lmsx_irq:
    li      t5, 6
    bltu    a2, t5, .Lmsx_ret
    la      t3, .Lm_flags
    lw      t4, 0(t3)
    srli    t5, t4, 24
    sb      t5, 2(a1)
    srli    t5, t4, 16
    sb      t5, 3(a1)
    srli    t5, t4, 8
    sb      t5, 4(a1)
    sb      t4, 5(a1)
    ret

.Lmsx_cmd:
    li      t2, LR2021_CMD_GET_VERSION
    beq     t1, t2, .Lmsx_pend
    li      t2, LR2021_CMD_GET_ERRORS
    beq     t1, t2, .Lmsx_pend
    li      t2, LR2021_CMD_GET_RX_PKT_LENGTH
    beq     t1, t2, .Lmsx_pend
    li      t2, LR2021_CMD_GET_LORA_PKT_STATUS
    beq     t1, t2, .Lmsx_pend

    li      t2, LR2021_CMD_CLEAR_IRQ
    bne     t1, t2, .Lmsx_chk_cad
    li      t5, 6
    bltu    a2, t5, .Lmsx_ret
    lbu     t2, 2(a0)
    lbu     t3, 3(a0)
    lbu     t4, 4(a0)
    lbu     t5, 5(a0)
    slli    t2, t2, 24
    slli    t3, t3, 16
    slli    t4, t4, 8
    or      t2, t2, t3
    or      t4, t4, t5
    or      t2, t2, t4
    not     t2, t2
    la      t3, .Lm_flags
    lw      t4, 0(t3)
    and     t4, t4, t2
    sw      t4, 0(t3)
    ret

.Lmsx_chk_cad:
    li      t2, LR2021_CMD_SET_LORA_CAD
    bne     t1, t2, .Lmsx_chk_rx
    la      t3, .Lm_flags
    sw      zero, 0(t3)
    la      t3, .Lm_cad_completed
    sw      zero, 0(t3)
    la      t3, .Lm_cad_delay
    lw      t4, 0(t3)
    la      t5, .Lm_cad_countdown
    bltz    t4, .Lmsx_cad_never
    bnez    t4, .Lmsx_cad_later
    /* Immediate completion */
    li      t6, -1
    sw      t6, 0(t5)
    la      t3, .Lm_cad_result
    lw      t4, 0(t3)
    la      t3, .Lm_flags
    sw      t4, 0(t3)
    la      t3, .Lm_cad_completed
    li      t4, 1
    sw      t4, 0(t3)
    ret
.Lmsx_cad_later:
    sw      t4, 0(t5)
    ret
.Lmsx_cad_never:
    li      t6, -1
    sw      t6, 0(t5)
    ret

.Lmsx_chk_rx:
    li      t2, LR2021_CMD_SET_RX
    bne     t1, t2, .Lmsx_ret
    la      t3, .Lm_rx_restarts
    lw      t4, 0(t3)
    addi    t4, t4, 1
    sw      t4, 0(t3)
    ret

.Lmsx_pend:
    la      t3, .Lm_pending
    sw      t1, 0(t3)
.Lmsx_ret:
    ret
.size hal_spi_xfer, .-hal_spi_xfer

/* Test 19 helper: run one CAD with (a0 = result flags, a1 = delay) -> a0 = lr2021_cad() */
.Lt19_run_cad:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    la      t0, .Lm_cad_result
    sw      a0, 0(t0)
    la      t0, .Lm_cad_delay
    sw      a1, 0(t0)
    la      t0, .Lm_cad_countdown
    li      t1, -1
    sw      t1, 0(t0)
    la      t0, .Lm_flags
    sw      zero, 0(t0)
    la      t0, .Lm_rx_restarts
    sw      zero, 0(t0)
    call    lr2021_cad
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Helper for test 13: LittleFS CRC-32 (a0=ptr, a1=len) -> a0 */
.Lt_lfs_crc:
    li      t5, -1
    la      t6, .Lt_lfs_rtab
.Ltlc_lp:
    beqz    a1, .Ltlc_done
    lbu     t0, 0(a0)
    xor     t1, t5, t0
    andi    t1, t1, 0x0F
    slli    t1, t1, 2
    add     t1, t6, t1
    lw      t1, 0(t1)
    srli    t5, t5, 4
    xor     t5, t5, t1
    srli    t0, t0, 4
    xor     t1, t5, t0
    andi    t1, t1, 0x0F
    slli    t1, t1, 2
    add     t1, t6, t1
    lw      t1, 0(t1)
    srli    t5, t5, 4
    xor     t5, t5, t1
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Ltlc_lp
.Ltlc_done:
    mv      a0, t5
    ret

/* ============================================================================
 * Entry Point: _start
 * ============================================================================ */
.section .text._start, "ax", @progbits
.balign 4
.globl _start
.type _start, @function
_start:
    la      a0, .Lmsg_banner
    call    .Lprint_str

    /* ========================================================================
     * TEST 1: MCRS v3 (0x70 wired via companion.S, SUB_INFO, SUB_SEND_PEER_DATA,
     *         SUB_SYNC_PEER_DATA, SUB_ACL_PAGE #31)
     * ======================================================================== */
    la      a0, .Lnode1
    li      a1, 0x11
    call    .Linit_node
    la      a0, .Lnode2
    li      a1, 0x71
    call    .Linit_node

    /* 1a. Companion framed '<' [0x70, 0x00] -> '>' 25B MCRS v3 SUB_INFO */
    la      t0, .Lbuf1
    li      t1, COMP_FRAME_IN
    sb      t1, 0(t0)
    li      t1, 2
    sb      t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, MCRS_OPCODE
    sb      t1, 3(t0)
    li      t1, MCRS_SUB_INFO
    sb      t1, 4(t0)
    la      a0, .Lnode1
    mv      a1, t0
    li      a2, 5
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_companion_handle_frame
    li      t0, 28                      /* 3B header + 25B SUB_INFO */
    bne     a0, t0, .Lt1_fail
    la      t0, .Lbuf2
    lbu     t1, 3(t0)
    li      t2, MCRS_OPCODE
    bne     t1, t2, .Lt1_fail
    lbu     t1, 5(t0)                   /* MCRS_VERSION */
    li      t2, MCRS_VERSION
    bne     t1, t2, .Lt1_fail
    lbu     t1, 6(t0)                   /* MCRS_BOARD_XIAO_C6 == 3 */
    li      t2, MCRS_BOARD_XIAO_C6
    bne     t1, t2, .Lt1_fail
    addi    a0, t0, 17
    la      a1, .Lstr_ver_asm
    li      a2, 11
    call    .Lmemcmp
    bnez    a0, .Lt1_fail

    /* 1b. Add node2 as neighbor[0] with perm=3, plus 4 more ACL entries for #31 */
    la      t0, .Lnode1
    li      t1, 5
    sw      t1, NODE_OFF_NEIGHBOR_COUNT(t0)
    addi    t2, t0, NODE_OFF_NEIGHBORS
    la      t3, .Lnode2
    addi    t3, t3, NODE_OFF_PUB_KEY
    li      t4, 0
.Lt1_cp_n2:
    add     t5, t3, t4
    lbu     t5, 0(t5)
    add     t6, t2, t4
    sb      t5, 0(t6)
    addi    t4, t4, 1
    li      t5, 32
    bltu    t4, t5, .Lt1_cp_n2
    li      t4, 3
    sb      t4, 39(t2)                  /* perm = 3 (admin) */
    /* Populate neighbors[1..4] with distinct prefixes & perms */
    li      t4, 1
.Lt1_fill_acl:
    li      t5, NEIGHBOR_STRIDE
    mul     t5, t4, t5
    add     t6, t2, t5
    addi    a0, t4, 0xA0
    sb      a0, 0(t6)
    sb      a0, 5(t6)
    sb      t4, 39(t6)                  /* perm = 1..4 */
    addi    t4, t4, 1
    li      t5, 5
    bltu    t4, t5, .Lt1_fill_acl

    /* 1c. SUB_SEND_PEER_DATA (0x01) valid 4B payload -> returns 11B + decryptable by node2! */
    la      t0, .Lbuf1
    li      t1, MCRS_OPCODE
    sb      t1, 0(t0)
    li      t1, MCRS_SUB_SEND_PEER_DATA
    sb      t1, 1(t0)
    li      t1, 0                       /* attempt 0 */
    sb      t1, 2(t0)
    li      t1, 1000                    /* ts */
    sb      t1, 3(t0)
    srli    t1, t1, 8
    sb      t1, 4(t0)
    sb      zero, 5(t0)
    sb      zero, 6(t0)
    /* 6B peer prefix = node2.pub_key[0..5] */
    la      t2, .Lnode2
    addi    t2, t2, NODE_OFF_PUB_KEY
    li      t3, 0
.Lt1_cp_pfx:
    add     t4, t2, t3
    lbu     t4, 0(t4)
    addi    t5, t0, 7
    add     t5, t5, t3
    sb      t4, 0(t5)
    addi    t3, t3, 1
    li      t4, 6
    bltu    t3, t4, .Lt1_cp_pfx
    li      t1, 0x42                    /* app_id = 0x0042 */
    sb      t1, 13(t0)
    sb      zero, 14(t0)
    li      t1, 0xDE
    sb      t1, 15(t0)
    li      t1, 0xAD
    sb      t1, 16(t0)
    li      t1, 0xBE
    sb      t1, 17(t0)
    li      t1, 0xEF
    sb      t1, 18(t0)

    la      a0, .Lnode1
    mv      a1, t0
    li      a2, 19                      /* 15 + 4 */
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_mcrs_handle_cmd
    li      t0, 11
    bne     a0, t0, .Lt1_fail
    /* Verify node2 can decrypt mc_mcrs_last_dgram using real ECDH + mac_then_decrypt! */
    la      a0, .Lnode2                 /* node2 prv64 */
    la      a1, .Lnode1
    addi    a1, a1, NODE_OFF_PUB_KEY    /* node1 pub32 */
    la      a2, .Lsecret
    call    mc_ed25519_key_exchange
    beqz    a0, .Lt1_fail
    la      a0, .Lsecret
    la      a1, .Lbuf3
    la      a2, mc_mcrs_last_dgram
    addi    a2, a2, 2
    la      t0, mc_mcrs_last_dgram_len
    lw      a3, 0(t0)
    addi    a3, a3, -2
    call    mc_mac_then_decrypt
    bltz    a0, .Lt1_fail
    la      t0, .Lbuf3
    lbu     t1, 4(t0)                   /* (TXT_TYPE_PEER_DATA(0x38) << 2) == 0xE0 */
    li      t2, 0xE0
    bne     t1, t2, .Lt1_fail
    lbu     t1, 8(t0)
    li      t2, 0xDE
    bne     t1, t2, .Lt1_fail

    /* 1d. Reject SUB_SEND_PEER_DATA > 150B (15 + 151 = 166B) -> RESP_CODE_ERR */
    la      a0, .Lnode1
    la      a1, .Lbuf1
    li      a2, 166
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_mcrs_handle_cmd
    la      t0, .Lbuf2
    lbu     t1, 0(t0)
    li      t2, RESP_CODE_ERR
    bne     t1, t2, .Lt1_fail

    /* 1e. SUB_SYNC_PEER_DATA (0x02): empty -> [0x70, 0x02], then enqueue & pop */
    call    mc_mcrs_queue_reset
    la      t0, .Lbuf1
    li      t1, MCRS_OPCODE
    sb      t1, 0(t0)
    li      t1, MCRS_SUB_SYNC_PEER_DATA
    sb      t1, 1(t0)
    la      a0, .Lnode1
    mv      a1, t0
    li      a2, 2
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_mcrs_handle_cmd
    li      t0, 2
    bne     a0, t0, .Lt1_fail
    /* Queue a 5B frame and pop it */
    la      t0, .Lbuf3
    li      t1, MCRS_OPCODE
    sb      t1, 0(t0)
    li      t1, MCRS_SUB_SYNC_PEER_DATA
    sb      t1, 1(t0)
    li      t1, 0x77
    sb      t1, 2(t0)
    mv      a0, t0
    li      a1, 3
    call    mc_mcrs_queue_peer_data
    beqz    a0, .Lt1_fail
    la      a0, .Lnode1
    la      a1, .Lbuf1
    li      a2, 2
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_mcrs_handle_cmd
    li      t0, 3
    bne     a0, t0, .Lt1_fail
    la      t0, .Lbuf2
    lbu     t1, 2(t0)
    li      t2, 0x77
    bne     t1, t2, .Lt1_fail

    /* 1f. SUB_ACL_PAGE (0x04, #31): 5 entries, cap=18 (2 rows/page) -> pages 2, 2, 1 */
    la      t0, .Lbuf1
    li      t1, MCRS_OPCODE
    sb      t1, 0(t0)
    li      t1, MCRS_SUB_ACL_PAGE
    sb      t1, 1(t0)
    li      t1, 0                       /* offset = 0 */
    sb      t1, 2(t0)
    la      a0, .Lnode1
    mv      a1, t0
    li      a2, 3
    la      a3, .Lbuf2
    li      a4, 18                      /* 4 + 2*7 = 18 -> 2 rows */
    call    mc_mcrs_handle_cmd
    li      t0, 18
    bne     a0, t0, .Lt1_fail
    la      t0, .Lbuf2
    lbu     t1, 2(t0)                   /* total == 5 */
    li      t2, 5
    bne     t1, t2, .Lt1_fail
    lbu     t1, 3(t0)                   /* returned == 2 */
    li      t2, 2
    bne     t1, t2, .Lt1_fail

    /* Offset = 4 -> total=5, returned=1 */
    la      t0, .Lbuf1
    li      t1, 4
    sb      t1, 2(t0)
    la      a0, .Lnode1
    mv      a1, t0
    li      a2, 3
    la      a3, .Lbuf2
    li      a4, 18
    call    mc_mcrs_handle_cmd
    li      t0, 11                      /* 4 + 1*7 */
    bne     a0, t0, .Lt1_fail
    la      t0, .Lbuf2
    lbu     t1, 3(t0)
    li      t2, 1
    bne     t1, t2, .Lt1_fail

    li      a0, 1
    j       .Lt1_rep
.Lt1_fail:
    li      a0, 0
.Lt1_rep:
    la      a1, .Ltname_1
    call    .Lreport

    /* ========================================================================
     * TEST 2: 32-Slot Expected ACK Table (8 primary + 24 overflow)
     * ======================================================================== */
    la      a0, .Lack_tbl
    call    mc_ack_table_init
    li      s0, 1
.Lt2_add:
    la      a0, .Lack_tbl
    li      t0, 0x1000
    add     a1, t0, s0                  /* ack = 0x1001..0x1020 */
    mv      a2, s0                      /* sent_ms */
    la      a3, .Lnode2
    addi    a3, a3, NODE_OFF_PUB_KEY
    call    mc_ack_table_add
    addi    s0, s0, 1
    li      t0, 33
    bltu    s0, t0, .Lt2_add

    /* All 32 ACKs must match once and consume! */
    li      s0, 1
.Lt2_match:
    la      a0, .Lack_tbl
    li      t0, 0x1000
    add     a1, t0, s0
    la      a2, .Lbuf1                  /* out_ms */
    la      a3, .Lbuf2                  /* out_pub */
    call    mc_ack_table_match
    beqz    a0, .Lt2_fail
    la      t0, .Lbuf1
    lw      t0, 0(t0)
    bne     t0, s0, .Lt2_fail
    /* Second match on same ACK must return 0 */
    la      a0, .Lack_tbl
    li      t0, 0x1000
    add     a1, t0, s0
    li      a2, 0
    li      a3, 0
    call    mc_ack_table_match
    bnez    a0, .Lt2_fail
    addi    s0, s0, 1
    li      t0, 33
    bltu    s0, t0, .Lt2_match

    li      a0, 1
    j       .Lt2_rep
.Lt2_fail:
    li      a0, 0
.Lt2_rep:
    la      a1, .Ltname_2
    call    .Lreport

    /* ========================================================================
     * TEST 3: Flood Guard (32-pkt dedup + 20s PATH+ACK + <=2-hop/180s guard)
     * ======================================================================== */
    la      a0, .Lfg
    call    mc_flood_guard_init

    /* 3a. 32 unique PEER_DATA entries */
    li      s0, 0
.Lt3_dedup:
    la      a0, .Lfg
    la      a1, .Lpeer_pfx
    mv      a2, s0                      /* distinct ts */
    li      a3, 1                       /* app_id */
    la      a4, .Lstr_abcde
    li      a5, 5
    call    mc_flood_guard_peer_dup
    bnez    a0, .Lt3_fail
    addi    s0, s0, 1
    li      t0, 32
    bltu    s0, t0, .Lt3_dedup

    /* Re-checking entry 0 -> dup (1)! */
    la      a0, .Lfg
    la      a1, .Lpeer_pfx
    li      a2, 0
    li      a3, 1
    la      a4, .Lstr_abcde
    li      a5, 5
    call    mc_flood_guard_peer_dup
    beqz    a0, .Lt3_fail

    /* 3b. 20s PATH+ACK flood cooldown via unified mc_flood_guard_check(op=1) */
    la      a0, .Lfg
    li      a1, 1
    la      a2, .Lpeer_pfx
    li      a3, 1000                    /* t=1000 -> allow (1) */
    call    mc_flood_guard_check
    beqz    a0, .Lt3_fail
    la      a0, .Lfg
    li      a1, 1
    la      a2, .Lpeer_pfx
    li      a3, 20999                   /* +19999 ms -> rate-limited (0) */
    call    mc_flood_guard_check
    bnez    a0, .Lt3_fail
    la      a0, .Lfg
    li      a1, 1
    la      a2, .Lpeer_pfx
    li      a3, 21000                   /* +20000 ms -> allow (1) */
    call    mc_flood_guard_check
    beqz    a0, .Lt3_fail

    /* 3c. <=2-hop / 180s short-route guard */
    la      a0, .Lfg
    la      a1, .Lpeer_pfx
    li      a2, 10000                   /* confirmed at t=10s */
    call    mc_flood_guard_note_confirmed
    /* old=1, new=3 at t=190000 (+180s) -> keep short (1)! */
    la      a0, .Lfg
    li      a1, 3
    la      a2, .Lpeer_pfx
    li      a3, 1
    li      a4, 3
    li      a5, 190000
    call    mc_flood_guard_check
    beqz    a0, .Lt3_fail
    /* old=1, new=2 (only +1 hop) -> allow replace (0) */
    la      a0, .Lfg
    la      a1, .Lpeer_pfx
    li      a2, 1
    li      a3, 2
    li      a4, 50000
    call    mc_flood_guard_keep_short
    bnez    a0, .Lt3_fail
    /* old=1, new=3 at t=190001 (>180s expired) -> allow replace (0) */
    la      a0, .Lfg
    la      a1, .Lpeer_pfx
    li      a2, 1
    li      a3, 3
    li      a4, 190001
    call    mc_flood_guard_keep_short
    bnez    a0, .Lt3_fail

    li      a0, 1
    j       .Lt3_rep
.Lt3_fail:
    li      a0, 0
.Lt3_rep:
    la      a1, .Ltname_3
    call    .Lreport

    /* ========================================================================
     * TEST 4: Password Brute-Force Throttle (10 bad / 10 min)
     * ======================================================================== */
    la      a0, .Lnode1
    li      a1, 0x11
    call    .Linit_node
    li      s0, 0
.Lt4_fails:
    la      a0, .Lnode1
    li      a1, 5000
    add     a1, a1, s0
    li      a2, 1                       /* failed */
    call    mc_pass_throttle_check
    li      t0, 9
    bltu    s0, t0, .Lt4_exp1
    bnez    a0, .Lt4_fail               /* 10th bad attempt triggers lockout (0)! */
    j       .Lt4_nx
.Lt4_exp1:
    beqz    a0, .Lt4_fail
.Lt4_nx:
    addi    s0, s0, 1
    li      t0, 10
    bltu    s0, t0, .Lt4_fails

    /* At t = 5000 + 599999 -> still blocked (0) even on check-only (failed=0)! */
    la      a0, .Lnode1
    li      a1, 604999
    li      a2, 0
    call    mc_pass_throttle_check
    bnez    a0, .Lt4_fail

    /* At t = 5000 + 600000 -> window expired, allowed (1)! */
    la      a0, .Lnode1
    li      a1, 605000
    li      a2, 0
    call    mc_pass_throttle_check
    beqz    a0, .Lt4_fail

    li      a0, 1
    j       .Lt4_rep
.Lt4_fail:
    li      a0, 0
.Lt4_rep:
    la      a1, .Ltname_4
    call    .Lreport

    /* ========================================================================
     * TEST 5: Shared Duty Cycle Budget (airtime_factor 1..99, #23/#28)
     * ======================================================================== */
    la      a0, .Lduty
    li      a1, 16
    call    .Lzero_mem

    /* Factor 99 = 1% duty cycle: Repeater sends 200 ms at t=0 -> wait=0 */
    la      a0, .Lduty
    li      a1, 0
    li      a2, 200
    li      a3, 99
    call    mc_dutycycle_allow
    bnez    a0, .Lt5_fail

    /* Room Server shares same DutyState at t=5000 -> refilled 50ms, owes 150ms -> wait 15000ms! */
    la      a0, .Lduty
    li      a1, 5000
    li      a2, 100
    li      a3, 99
    call    mc_dutycycle_allow
    li      t0, 15000
    bne     a0, t0, .Lt5_fail

    /* At t=20000 -> refilled full 200ms -> allowed (wait=0)! */
    la      a0, .Lduty
    li      a1, 20000
    li      a2, 100
    li      a3, 99
    call    mc_dutycycle_allow
    bnez    a0, .Lt5_fail

    li      a0, 1
    j       .Lt5_rep
.Lt5_fail:
    li      a0, 0
.Lt5_rep:
    la      a1, .Ltname_5
    call    .Lreport

    /* ========================================================================
     * TEST 6: Regions (golden vectors Europe=0xa347, Russia=0x4068, #omsk=0x934B + filter)
     * ======================================================================== */
    la      a0, .Lstr_europe
    li      a1, 6
    call    mc_region_transport_code
    li      t0, 0xA347
    bne     a0, t0, .Lt6_fail

    la      a0, .Lstr_russia
    li      a1, 6
    call    mc_region_transport_code
    li      t0, 0x4068
    bne     a0, t0, .Lt6_fail

    la      a0, .Lstr_hash_eu
    li      a1, 7
    call    mc_region_transport_code
    li      t0, 0xA347
    bne     a0, t0, .Lt6_fail

    /* Per-packet HMAC code: #omsk + ADVERT(0..120) == 0x934B (region.rs golden vector!) */
    la      a0, .Lstr_hash_omsk
    li      a1, 5
    la      a2, .Lbuf1                  /* sha256("#omsk") */
    call    mc_sha256
    la      t0, .Lpkt1
    li      t1, (MC_PT_ADVERT << 2) | MC_ROUTE_TRANSPORT_FLOOD
    sb      t1, PKT_OFF_HEADER(t0)
    li      t1, 120
    sh      t1, PKT_OFF_PAYLOAD_LEN(t0)
    li      t2, 0
.Lt6_fill_p:
    addi    t3, t0, PKT_OFF_PAYLOAD
    add     t3, t3, t2
    sb      t2, 0(t3)
    addi    t2, t2, 1
    bltu    t2, t1, .Lt6_fill_p

    la      a0, .Lbuf1
    la      a1, .Lpkt1
    call    mc_region_pkt_code
    li      t0, 0x934B
    bne     a0, t0, .Lt6_fail

    /* RegionTable filter check: add #omsk (allow) & Russia (deny) */
    la      a0, .Lreg_tbl
    li      a1, REG_TABLE_SIZE
    call    .Lzero_mem
    la      a0, .Lreg_tbl
    la      a1, .Lstr_hash_omsk
    li      a2, 5
    li      a3, 0                       /* allow flood */
    call    mc_region_table_add
    beqz    a0, .Lt6_fail
    la      a0, .Lreg_tbl
    la      a1, .Lstr_russia
    li      a2, 6
    li      a3, 1                       /* DENY flood */
    call    mc_region_table_add
    beqz    a0, .Lt6_fail

    la      t0, .Lpkt1
    li      t1, 0x934B
    sh      t1, PKT_OFF_TC0(t0)
    la      a0, .Lreg_tbl
    mv      a1, t0
    call    mc_region_filter_check
    beqz    a0, .Lt6_fail               /* #omsk allowed! */

    la      t0, .Lpkt1
    li      t1, 0x4068                  /* Russia denied! */
    sh      t1, PKT_OFF_TC0(t0)
    la      a0, .Lreg_tbl
    mv      a1, t0
    call    mc_region_filter_check
    bnez    a0, .Lt6_fail

    li      a0, 1
    j       .Lt6_rep
.Lt6_fail:
    li      a0, 0
.Lt6_rep:
    la      a1, .Ltname_6
    call    .Lreport

    /* ========================================================================
     * TEST 7: Room Server (separate key, posts, subscriber push + ACK, room.post CLI)
     * ======================================================================== */
    la      t0, .Lseed3
    li      t1, 0
.Lt7_sd:
    addi    t2, t1, 0x33
    add     t3, t0, t1
    sb      t2, 0(t3)
    addi    t1, t1, 1
    li      t2, 32
    bltu    t1, t2, .Lt7_sd

    la      a0, .Lroom
    la      a1, .Lseed3
    call    mc_room_init

    /* Add sub0 = node1, sub1 = node2 */
    la      a0, .Lroom
    la      a1, .Lnode1
    addi    a1, a1, NODE_OFF_PUB_KEY
    li      a2, 2
    call    mc_room_add_sub
    bnez    a0, .Lt7_fail
    la      a0, .Lroom
    la      a1, .Lnode2
    addi    a1, a1, NODE_OFF_PUB_KEY
    li      a2, 2
    call    mc_room_add_sub
    li      t0, 1
    bne     a0, t0, .Lt7_fail

    /* Post from node1 -> sub0 should get nothing, sub1 should get pushed! */
    la      a0, .Lroom
    la      a1, .Lnode1
    addi    a1, a1, NODE_OFF_PUB_KEY
    li      a2, 1000
    la      a3, .Lstr_rm_hello
    li      a4, 11
    call    mc_room_handle_post
    li      t0, 1
    bne     a0, t0, .Lt7_fail

    la      a0, .Lroom
    li      a1, 0                       /* sub0 == author -> 0 */
    la      a2, .Lbuf1
    li      a3, 256
    call    mc_room_push_next
    bnez    a0, .Lt7_fail

    la      a0, .Lroom
    li      a1, 1                       /* sub1 -> 9 + 11 = 20B */
    la      a2, .Lbuf1
    li      a3, 256
    call    mc_room_push_next
    li      t0, 20
    bne     a0, t0, .Lt7_fail

    /* Read sub1's pending_ack at room + 116 + 48 + 36 = room + 200, ACK it */
    la      t0, .Lroom
    lw      a1, 200(t0)
    beqz    a1, .Lt7_fail
    mv      a0, t0
    call    mc_room_ack
    beqz    a0, .Lt7_fail
    /* Now sub1 has no more unsynced posts */
    la      a0, .Lroom
    li      a1, 1
    la      a2, .Lbuf1
    li      a3, 256
    call    mc_room_push_next
    bnez    a0, .Lt7_fail

    /* room.post CLI + room.stats -> "posts=2 pushes=1" */
    la      a0, .Lroom
    la      a1, .Lstr_rm_cli_post
    li      a2, 29
    la      a3, .Lbuf1
    li      a4, 128
    call    mc_room_cli
    mv      a1, a0
    la      a0, .Lbuf1
    la      a2, .Lstr_ok
    call    .Lstreq_buf
    beqz    a0, .Lt7_fail

    la      a0, .Lroom
    la      a1, .Lstr_rm_cli_stats
    li      a2, 10
    la      a3, .Lbuf1
    li      a4, 128
    call    mc_room_cli
    mv      a1, a0
    la      a0, .Lbuf1
    la      a2, .Lstr_rm_exp_stats
    call    .Lstreq_buf
    beqz    a0, .Lt7_fail

    li      a0, 1
    j       .Lt7_rep
.Lt7_fail:
    li      a0, 0
.Lt7_rep:
    la      a1, .Ltname_7
    call    .Lreport

    /* ========================================================================
     * TEST 8: Signed Network Time Sync (Ed25519 + key_id + beacon forward + RTT<=30s)
     * ======================================================================== */
    /* Derive server keypair into .Lprv3 / .Lpub3 */
    la      a0, .Lseed3
    la      a1, .Lprv3
    la      a2, .Lpub3
    call    mc_ed25519_from_seed

    /* Compute key_id = SHA-256(.Lpub3)[0..4] -> .Lbuf2 */
    la      a0, .Lpub3
    li      a1, 32
    la      a2, .Lbuf2
    call    mc_sha256

    /* Build signed 85-byte token in .Ltok85:
     *   ver=1, unix_ms=0x00000194_00001000, nonce=01..08, key_id, sig */
    la      s0, .Ltok85
    li      t0, TIME_TOKEN_VERSION
    sb      t0, 0(s0)
    li      t0, 0x00001000              /* lo */
    sw      t0, 1(s0)
    li      t0, 0x00000194              /* hi */
    sw      t0, 5(s0)
    li      t1, 0
.Lt8_nc:
    addi    t2, t1, 1
    addi    t3, s0, 9
    add     t3, t3, t1
    sb      t2, 0(t3)
    addi    t1, t1, 1
    li      t2, 8
    bltu    t1, t2, .Lt8_nc
    la      t2, .Lbuf2
    lbu     t3, 0(t2)
    sb      t3, 17(s0)
    lbu     t3, 1(t2)
    sb      t3, 18(s0)
    lbu     t3, 2(t2)
    sb      t3, 19(s0)
    lbu     t3, 3(t2)
    sb      t3, 20(s0)

    /* Sign "meshcore-time/1" || tok[0..17] (32B) into .Ltok85[21..84] */
    la      t0, .Lstr_ts_ctx
    la      t1, .Lbuf1
    li      t2, 15
.Lt8_m1:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lt8_m1
    mv      t0, s0
    li      t2, 17
.Lt8_m2:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lt8_m2

    la      a0, .Lprv3
    la      a1, .Lpub3
    la      a2, .Lbuf1
    li      a3, 32
    addi    a4, s0, 21
    call    mc_ed25519_sign

    /* Verify valid token with matching nonce -> 1 & exact unix_ms */
    mv      a0, s0
    la      a1, .Lpub3
    addi    a2, s0, 9
    la      a3, .Lbuf3
    call    mc_timesync_verify_token
    beqz    a0, .Lt8_fail
    la      t0, .Lbuf3
    lw      t1, 0(t0)
    li      t2, 0x00001000
    bne     t1, t2, .Lt8_fail
    lw      t1, 4(t0)
    li      t2, 0x00000194
    bne     t1, t2, .Lt8_fail

    /* Tamper 1 bit in signature -> MUST fail (0) */
    lbu     t0, 25(s0)
    xori    t0, t0, 1
    sb      t0, 25(s0)
    mv      a0, s0
    la      a1, .Lpub3
    li      a2, 0
    li      a3, 0
    call    mc_timesync_verify_token
    bnez    a0, .Lt8_fail
    /* Restore signature */
    lbu     t0, 25(s0)
    xori    t0, t0, 1
    sb      t0, 25(s0)

    /* Apply as beacon (forward-only): 0 -> accepted, replay same -> rejected! */
    la      a0, .Lts_state
    li      a1, 12
    call    .Lzero_mem
    la      a0, .Lts_state
    mv      a1, s0
    la      a2, .Lpub3
    li      a3, 0                       /* beacon */
    li      a4, 0
    call    mc_timesync_apply
    beqz    a0, .Lt8_fail
    la      a0, .Lts_state
    mv      a1, s0
    la      a2, .Lpub3
    li      a3, 0                       /* replay beacon -> MUST reject! */
    li      a4, 0
    call    mc_timesync_apply
    bnez    a0, .Lt8_fail

    /* Nonce apply with RTT=30001 -> MUST reject! RTT=1000 -> accepted (+500ms)! */
    la      a0, .Lts_state
    mv      a1, s0
    la      a2, .Lpub3
    addi    a3, s0, 9
    li      a4, 30001
    call    mc_timesync_apply
    bnez    a0, .Lt8_fail
    la      a0, .Lts_state
    mv      a1, s0
    la      a2, .Lpub3
    addi    a3, s0, 9
    li      a4, 1000
    call    mc_timesync_apply
    beqz    a0, .Lt8_fail
    la      t0, .Lts_state
    lw      t1, 0(t0)
    li      t2, (0x00001000 + 500)
    bne     t1, t2, .Lt8_fail

    /* Live over-the-air #time GRP_DATA (0x06) beacon + ANON_REQ (0x1E) / RESPONSE round-trip!
     * Use year-2025/2026 64-bit timestamp 1765000000000 ms = 0x0000019A_F232B200 (hi != 0!) */
    la      a0, g_ts_ctx
    li      a1, 72
    call    .Lzero_mem
    la      a0, .Lpub3
    call    mc_timesync_set_key
    li      a0, TIME_MODE_AUTO
    call    mc_timesync_set_mode
    call    mc_timesync_get_clock_state
    bnez    a0, .Lt8_fail

    /* Configure fast radio params on .Lnode1 (250k/SF7/CR5 -> air_ms < 200ms) */
    la      s1, .Lnode1
    li      t0, 250000
    sw      t0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s1)
    li      t0, 7
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s1)
    li      t0, 5
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s1)
    li      t0, 5000
    sw      t0, NODE_OFF_UPTIME_MS(s1)
    sw      zero, NODE_OFF_RTC_SEC(s1)

    /* Sign beacon token at 0x0000019A_F232B200 (1765000000000 ms) */
    li      t0, 0xF232B200
    sw      t0, 1(s0)
    li      t0, 0x0000019A
    sw      t0, 5(s0)
    la      t0, .Lstr_ts_ctx
    la      t1, .Lbuf1
    li      t2, 15
1:  lbu     t3, 0(t0); sb t3, 0(t1); addi t0, t0, 1; addi t1, t1, 1; addi t2, t2, -1; bnez t2, 1b
    mv      t0, s0
    li      t2, 17
2:  lbu     t3, 0(t0); sb t3, 0(t1); addi t0, t0, 1; addi t1, t1, 1; addi t2, t2, -1; bnez t2, 2b
    la      a0, .Lprv3
    la      a1, .Lpub3
    la      a2, .Lbuf1
    li      a3, 32
    addi    a4, s0, 21
    call    mc_ed25519_sign

    /* Build 94B #time beacon plaintext in .Lbuf2: [0x01, 0xFF, 91, node2_pub6, tok85] */
    la      t0, .Lbuf2
    li      t1, 0x01; sb t1, 0(t0)
    li      t1, 0xFF; sb t1, 1(t0)
    li      t1, TIME_BEACON_PAYLOAD_LEN; sb t1, 2(t0)
    la      t1, .Lnode2 + NODE_OFF_PUB_KEY
    li      t2, 0; li t3, 6
3:  add     t4, t1, t2; lbu t4, 0(t4); addi t5, t0, 3; add t5, t5, t2; sb t4, 0(t5)
    addi    t2, t2, 1; bltu t2, t3, 3b
    li      t2, 0; li t3, TIME_TOKEN_LEN
4:  add     t4, s0, t2; lbu t4, 0(t4); addi t5, t0, 9; add t5, t5, t2; sb t4, 0(t5)
    addi    t2, t2, 1; bltu t2, t3, 4b

    la      a0, .Lpkt1
    li      a1, PKT_STRUCT_SIZE
    call    .Lzero_mem
    la      s2, .Lpkt1
    li      t0, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s2)
    li      t0, 1                       /* 1 hop [0x7E] */
    sb      t0, PKT_OFF_PATH_LEN(s2)
    li      t0, 0x7E
    sb      t0, PKT_OFF_PATH(s2)
    li      t0, TIME_CHAN_HASH
    sb      t0, PKT_OFF_PAYLOAD(s2)
    la      a0, .Lts_chan_sec32
    addi    a1, s2, (PKT_OFF_PAYLOAD + 1)
    la      a2, .Lbuf2
    li      a3, TIME_BEACON_PLAIN_LEN
    call    mc_encrypt_then_mac
    beqz    a0, .Lt8_fail
    addi    a0, a0, 1
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)

    mv      a0, s1
    mv      a1, s2
    call    mc_timesync_rx_packet
    li      t0, 2                       /* 2 = clock updated! */
    bne     a0, t0, .Lt8_fail
    call    mc_timesync_get_clock_state
    li      t0, TIME_CLOCK_TRUSTED
    bne     a0, t0, .Lt8_fail
    lw      t0, NODE_OFF_RTC_SEC(s1)
    li      t1, 1765000000
    bne     t0, t1, .Lt8_fail

    /* Replay of same beacon -> returns 1 (handled, NOT stepped) */
    mv      a0, s1
    mv      a1, s2
    call    mc_timesync_rx_packet
    li      t0, 1
    bne     a0, t0, .Lt8_fail

    /* Learn full gateway pub_key (.Lnode2) -> build ANON_REQ (0x1E) -> RESPONSE steps backward! */
    la      a0, .Lnode2 + NODE_OFF_PUB_KEY
    call    mc_timesync_learn_pub
    mv      a0, s1
    la      a1, .Lpkt2
    call    mc_timesync_build_req
    li      t0, 1
    bne     a0, t0, .Lt8_fail

    la      s3, .Lpkt2
    lbu     t0, PKT_OFF_HEADER(s3)
    li      t1, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    bne     t0, t1, .Lt8_fail
    lbu     t0, PKT_OFF_PATH_LEN(s3)
    li      t1, 1
    bne     t0, t1, .Lt8_fail
    lbu     t0, PKT_OFF_PATH(s3)
    li      t1, 0x7E
    bne     t0, t1, .Lt8_fail

    /* Gateway (.Lnode2) decrypts ANON_REQ */
    la      a0, .Lnode2 + NODE_OFF_PRV_KEY
    addi    a1, s3, (PKT_OFF_PAYLOAD + 1)
    la      a2, .Lsecret
    call    mc_ed25519_key_exchange
    beqz    a0, .Lt8_fail
    la      a0, .Lsecret
    la      a1, .Lbuf2
    addi    a2, s3, (PKT_OFF_PAYLOAD + 33)
    lhu     a3, PKT_OFF_PAYLOAD_LEN(s3)
    addi    a3, a3, -33
    call    mc_mac_then_decrypt
    li      t0, 16
    blt     a0, t0, .Lt8_fail
    la      t0, .Lbuf2
    lbu     t1, 4(t0)
    li      t2, ANON_REQ_TYPE_TIME
    bne     t1, t2, .Lt8_fail

    /* Sign fresh token 15 s BEHIND (1764999985000 ms = 0x0000019A_F2327768) with req nonce8 at .Lbuf2+7 */
    li      t1, 0xF2327768
    sw      t1, 1(s0)
    li      t1, 0x0000019A
    sw      t1, 5(s0)
    li      t2, 0; li t3, 8
5:  addi    t4, t0, 7; add t4, t4, t2; lbu t4, 0(t4)
    addi    t5, s0, 9; add t5, t5, t2; sb  t4, 0(t5)
    addi    t2, t2, 1; bltu t2, t3, 5b
    la      t0, .Lstr_ts_ctx
    la      t1, .Lbuf1
    li      t2, 15
6:  lbu     t3, 0(t0); sb t3, 0(t1); addi t0, t0, 1; addi t1, t1, 1; addi t2, t2, -1; bnez t2, 6b
    mv      t0, s0
    li      t2, 17
7:  lbu     t3, 0(t0); sb t3, 0(t1); addi t0, t0, 1; addi t1, t1, 1; addi t2, t2, -1; bnez t2, 7b
    la      a0, .Lprv3
    la      a1, .Lpub3
    la      a2, .Lbuf1
    li      a3, 32
    addi    a4, s0, 21
    call    mc_ed25519_sign

    /* Build RESPONSE: [tag4 | 0(READY) | tok85] in .Lbuf3 -> encrypt into .Lpkt1 */
    la      t0, .Lbuf2
    la      t1, .Lbuf3
    lw      t2, 0(t0)
    sw      t2, 0(t1)
    sb      zero, 4(t1)
    li      t2, 0; li t3, TIME_TOKEN_LEN
8:  add     t4, s0, t2; lbu t4, 0(t4); addi t5, t1, 5; add t5, t5, t2; sb t4, 0(t5)
    addi    t2, t2, 1; bltu t2, t3, 8b

    mv      a0, s2
    li      a1, PKT_STRUCT_SIZE
    call    .Lzero_mem
    li      t0, ((MC_PT_RESPONSE << 2) | MC_ROUTE_DIRECT)
    sb      t0, PKT_OFF_HEADER(s2)
    lbu     t0, NODE_OFF_PUB_KEY(s1)
    sb      t0, (PKT_OFF_PAYLOAD + 0)(s2)
    la      t1, .Lnode2 + NODE_OFF_PUB_KEY
    lbu     t0, 0(t1)
    sb      t0, (PKT_OFF_PAYLOAD + 1)(s2)
    la      a0, .Lsecret
    addi    a1, s2, (PKT_OFF_PAYLOAD + 2)
    la      a2, .Lbuf3
    li      a3, (5 + TIME_TOKEN_LEN)
    call    mc_encrypt_then_mac
    beqz    a0, .Lt8_fail
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)

    li      t0, 5400                    /* RTT = 400 ms */
    sw      t0, NODE_OFF_UPTIME_MS(s1)
    mv      a0, s1
    mv      a1, s2
    call    mc_timesync_rx_packet
    li      t0, 2
    bne     a0, t0, .Lt8_fail
    lw      t0, NODE_OFF_RTC_SEC(s1)
    li      t1, 1764999985
    bne     t0, t1, .Lt8_fail

    /* Repeater CLI "clock sync" with g_rptr_cli_sender_ts = 1765000100 -> rtc_sec = 1765000101 */
    la      t0, g_rptr_cli_sender_ts
    li      t1, 1765000100
    sw      t1, 0(t0)
    mv      a0, s1
    la      a1, .Lcli_clk_sync
    li      a2, 10
    la      a3, .Lbuf1
    li      a4, 128
    call    mc_repeater_cli
    la      t0, g_rptr_cli_sender_ts
    sw      zero, 0(t0)
    lw      t0, NODE_OFF_RTC_SEC(s1)
    li      t1, 1765000101
    bne     t0, t1, .Lt8_fail

    li      a0, 1
    j       .Lt8_rep
.Lt8_fail:
    li      a0, 0
.Lt8_rep:
    la      a1, .Ltname_8
    call    .Lreport

    /* ========================================================================
     * TEST 9: ESP-NOW Bridge (LVSITANOS + Fletcher-16 + Anti-Loop)
     * ======================================================================== */
    la      a0, .Lstr_abcde
    li      a1, 5
    call    mc_fletcher16
    li      t0, 0xC8F0
    bne     a0, t0, .Lt9_fail

    la      a0, .Lbr_a
    li      a1, 0                       /* default "LVSITANOS" */
    li      a2, 0
    call    mc_bridge_init
    la      a0, .Lbr_b
    li      a1, 0
    li      a2, 0
    call    mc_bridge_init
    la      a0, .Lbr_c
    la      a1, .Lstr_other_sec
    li      a2, 5
    call    mc_bridge_init

    la      t0, .Lpkt1
    sw      zero, 0(t0)
    sw      zero, 4(t0)
    sw      zero, 8(t0)
    li      t1, (MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD
    sb      t1, PKT_OFF_HEADER(t0)
    li      t1, 5
    sh      t1, PKT_OFF_PAYLOAD_LEN(t0)
    li      t1, 'H'
    sb      t1, (PKT_OFF_PAYLOAD + 0)(t0)
    li      t1, 'i'
    sb      t1, (PKT_OFF_PAYLOAD + 1)(t0)

    la      a0, .Lbr_a
    mv      a1, t0
    la      a2, .Lbuf1
    li      a3, 250
    call    mc_bridge_wrap
    li      t0, 11                      /* 4B bridge hdr + 2B pkt hdr + 5B payload */
    bne     a0, t0, .Lt9_fail
    la      t1, .Lbuf1
    lbu     t2, 0(t1)
    li      t3, 0xC0
    bne     t2, t3, .Lt9_fail
    lbu     t2, 1(t1)
    li      t3, 0x3E
    bne     t2, t3, .Lt9_fail

    /* Duplicate wrap on A -> -1 */
    la      a0, .Lbr_a
    la      a1, .Lpkt1
    la      a2, .Lbuf2
    li      a3, 250
    call    mc_bridge_wrap
    bgez    a0, .Lt9_fail

    /* Wrong secret C unwrap -> 0 */
    la      a0, .Lbr_c
    la      a1, .Lbuf1
    li      a2, 11
    la      a3, .Lpkt2
    call    mc_bridge_unwrap
    bnez    a0, .Lt9_fail

    /* Valid unwrap on B -> 1; repeat unwrap -> 0; re-wrap on B (loop!) -> -1 */
    la      a0, .Lbr_b
    la      a1, .Lbuf1
    li      a2, 11
    la      a3, .Lpkt2
    call    mc_bridge_unwrap
    beqz    a0, .Lt9_fail
    la      a0, .Lbr_b
    la      a1, .Lbuf1
    li      a2, 11
    la      a3, .Lpkt2
    call    mc_bridge_unwrap
    bnez    a0, .Lt9_fail
    la      a0, .Lbr_b
    la      a1, .Lpkt2
    la      a2, .Lbuf2
    li      a3, 250
    call    mc_bridge_wrap
    bgez    a0, .Lt9_fail

    li      a0, 1
    j       .Lt9_rep
.Lt9_fail:
    li      a0, 0
.Lt9_rep:
    la      a1, .Ltname_9
    call    .Lreport

    /* ========================================================================
     * TEST 10: Uplink MQTT 3.1.1, WebSocket RFC 6455 & Ed25519 JWT
     * ======================================================================== */
    /* 10a. MQTT CONNECT (9th arg out_cap on stack!) */
    addi    sp, sp, -16
    li      t0, 256
    sw      t0, 0(sp)
    la      a0, .Lstr_cid
    li      a1, 12
    la      a2, .Lstr_user
    li      a3, 8
    la      a4, .Lstr_pass
    li      a5, 9
    li      a6, 60
    la      a7, .Lbuf1
    call    mc_mqtt_encode_connect
    addi    sp, sp, 16
    li      t0, 47                      /* 2 + 10 + 14 + 10 + 11 = 47 */
    bne     a0, t0, .Lt10_fail
    la      t0, .Lbuf1
    lbu     t1, 0(t0)
    li      t2, 0x10
    bne     t1, t2, .Lt10_fail
    lbu     t1, 8(t0)                   /* proto level == 4 (3.1.1) */
    li      t2, 4
    bne     t1, t2, .Lt10_fail
    lbu     t1, 9(t0)                   /* flags == 0xC2 */
    li      t2, 0xC2
    bne     t1, t2, .Lt10_fail

    /* 10b. MQTT PUBLISH QoS=1, retain=1, id=0x1234 -> header 0x33 */
    la      a0, .Lstr_topic
    li      a1, 23
    la      a2, .Lstr_abcde
    li      a3, 5
    li      a4, ((0x1234 << 16) | (1 << 1) | 1)
    la      a5, .Lbuf1
    li      a6, 256
    call    mc_mqtt_encode_publish
    li      t0, 34                      /* 2 + 2 + 23 + 2 + 5 = 34 */
    bne     a0, t0, .Lt10_fail
    la      t0, .Lbuf1
    lbu     t1, 0(t0)
    li      t2, 0x33
    bne     t1, t2, .Lt10_fail

    /* 10c. WebSocket masked frame (binary op=2, 5B payload) */
    li      a0, 2
    la      a1, .Lstr_abcde
    li      a2, 5
    la      a3, .Lws_mask4
    la      a4, .Lbuf1
    li      a5, 256
    call    mc_ws_frame_encode
    li      t0, 11                      /* 2 + 4 + 5 */
    bne     a0, t0, .Lt10_fail
    la      t0, .Lbuf1
    lbu     t1, 0(t0)
    li      t2, 0x82                    /* FIN | BINARY */
    bne     t1, t2, .Lt10_fail
    lbu     t1, 1(t0)
    li      t2, 0x85                    /* MASK | 5 */
    bne     t1, t2, .Lt10_fail
    /* Unmask byte 0: 'a' ^ 0x37 -> verify */
    lbu     t1, 6(t0)
    xori    t1, t1, 0x37
    li      t2, 'a'
    bne     t1, t2, .Lt10_fail

    /* 10d. Real Ed25519 JWT build & live signature verification! */
    la      a0, .Lprv3
    la      a1, .Lpub3
    la      a2, .Lstr_aud
    li      a3, 14
    li      a4, 1735689600
    la      a5, .Lbuf1
    li      a6, 512
    call    mc_jwt_build_ed25519
    beqz    a0, .Lt10_fail
    /* Last 128 bytes are hex signature after second '.' -> signed_len = total - 129 */
    addi    s0, a0, -129
    la      t0, .Lbuf1
    add     t1, t0, s0
    lbu     t2, 0(t1)
    li      t3, '.'
    bne     t2, t3, .Lt10_fail
    /* Decode 128 uppercase hex chars at (t1 + 1) -> .Lbuf2 (64B sig) */
    addi    t1, t1, 1
    la      t2, .Lbuf2
    li      t3, 0
.Lt10_unhex:
    lbu     t4, 0(t1)
    li      t5, 'A'
    bltu    t4, t5, .Lt10_h0d
    addi    t4, t4, -('A' - 10)
    j       .Lt10_h1
.Lt10_h0d:
    addi    t4, t4, -'0'
.Lt10_h1:
    lbu     t6, 1(t1)
    bltu    t6, t5, .Lt10_h1d
    addi    t6, t6, -('A' - 10)
    j       .Lt10_hb
.Lt10_h1d:
    addi    t6, t6, -'0'
.Lt10_hb:
    slli    t4, t4, 4
    or      t4, t4, t6
    add     t5, t2, t3
    sb      t4, 0(t5)
    addi    t1, t1, 2
    addi    t3, t3, 1
    li      t5, 64
    bltu    t3, t5, .Lt10_unhex

    /* Verify JWT signature via real mc_ed25519_verify! */
    la      a0, .Lpub3
    la      a1, .Lbuf1
    mv      a2, s0
    la      a3, .Lbuf2
    call    mc_ed25519_verify
    beqz    a0, .Lt10_fail

    li      a0, 1
    j       .Lt10_rep
.Lt10_fail:
    li      a0, 0
.Lt10_rep:
    la      a1, .Ltname_10
    call    .Lreport

    /* ========================================================================
     * TEST 11: Power-Fail-Safe Ring Log (LOG_MAGIC last #54/#55/#51, nWRITE<=2 #26/#33)
     * ======================================================================== */
    call    .Lsim_reset
    la      t0, .Llog_st
    li      a1, 32
    mv      a0, t0
    call    .Lzero_mem
    la      t0, .Llog_st
    sw      zero, 0(t0)                 /* start = 0 */
    li      t1, (4 * 4096)              /* 4 sectors = 16 KiB */
    sw      t1, 4(t0)

    /* Append snapshot 1 -> must succeed */
    la      a0, .Llog_st
    la      a1, .Lsim_ops
    la      a2, .Lstr_snap1
    li      a3, 27
    call    mc_log_append_safe
    beqz    a0, .Lt11_fail

    /* Inject write failure on the 6th write call (= LOG_MAGIC commit of snap 2, since snap1 used 3 writes,
     * snap2 meta=4th, body=5th, LOG_MAGIC=6th -> simulates power cut right before LOG_MAGIC!) */
    la      t0, .Lsim_fail_write_n
    li      t1, 6
    sw      t1, 0(t0)
    la      a0, .Llog_st
    la      a1, .Lsim_ops
    la      a2, .Lstr_snap2
    li      a3, 34
    call    mc_log_append_safe
    bnez    a0, .Lt11_fail              /* must report failure! */
    la      t0, .Lsim_fail_write_n
    sw      zero, 0(t0)

    /* Reset LogState (simulate cold reboot!) and read latest -> MUST recover snapshot 1 intact! */
    la      a0, .Llog_st
    li      a1, 32
    call    .Lzero_mem
    la      t0, .Llog_st
    sw      zero, 0(t0)
    li      t1, (4 * 4096)
    sw      t1, 4(t0)
    mv      a0, t0
    la      a1, .Lsim_ops
    la      a2, .Lbuf1
    li      a3, 256
    call    mc_log_read_latest
    li      t0, 27
    bne     a0, t0, .Lt11_fail
    la      a0, .Lbuf1
    la      a1, .Lstr_snap1
    li      a2, 27
    call    .Lmemcmp
    bnez    a0, .Lt11_fail

    /* Append snapshot 3 after torn uncommitted snap2 -> skips torn bytes cleanly, nWRITE<=2! */
    la      a0, .Llog_st
    la      a1, .Lsim_ops
    la      a2, .Lstr_snap3
    li      a3, 34
    call    mc_log_append_safe
    beqz    a0, .Lt11_fail

    la      a0, .Llog_st
    la      a1, .Lsim_ops
    la      a2, .Lbuf1
    li      a3, 256
    call    mc_log_read_latest
    li      t0, 34
    bne     a0, t0, .Lt11_fail
    la      a0, .Lbuf1
    la      a1, .Lstr_snap3
    li      a2, 34
    call    .Lmemcmp
    bnez    a0, .Lt11_fail

    /* Verify ZERO nWRITE > 2 or NOR 0->1 violations! */
    la      t0, .Lsim_nwrite_err
    lw      t0, 0(t0)
    bnez    t0, .Lt11_fail

    li      a0, 1
    j       .Lt11_rep
.Lt11_fail:
    li      a0, 0
.Lt11_rep:
    la      a1, .Ltname_11
    call    .Lreport

    /* ========================================================================
     * TEST 12: Safe Pair Storage (#59) & Rescue Magic Invalidate (#61/#62)
     * ======================================================================== */
    call    .Lsim_reset
    /* Save V1 (sector 4 = 0x4000), V2 (sector 5 = 0x5000), V3 (sector 4) */
    la      a0, .Lsim_ops
    li      a1, 0x4000
    li      a2, 0x5000
    la      a3, .Lstr_pair1
    li      a4, 10
    call    mc_storage_save_pair_safe
    beqz    a0, .Lt12_fail
    la      a0, .Lsim_ops
    li      a1, 0x4000
    li      a2, 0x5000
    la      a3, .Lstr_pair2
    li      a4, 17
    call    mc_storage_save_pair_safe
    beqz    a0, .Lt12_fail
    la      a0, .Lsim_ops
    li      a1, 0x4000
    li      a2, 0x5000
    la      a3, .Lstr_pair3
    li      a4, 10
    call    mc_storage_save_pair_safe
    beqz    a0, .Lt12_fail

    /* FIX #59: inject read error on peer sector 0x5000 -> MUST fail with ZERO erases! */
    la      t0, .Lsim_erase_calls
    lw      s0, 0(t0)
    la      t0, .Lsim_fail_read
    li      t1, 0x5000
    sw      t1, 0(t0)
    la      a0, .Lsim_ops
    li      a1, 0x4000
    li      a2, 0x5000
    la      a3, .Lstr_pair1
    li      a4, 10
    call    mc_storage_save_pair_safe
    bnez    a0, .Lt12_fail              /* MUST fail! */
    la      t0, .Lsim_erase_calls
    lw      t1, 0(t0)
    bne     t1, s0, .Lt12_fail          /* MUST NOT erase active slot! */
    /* Clear read error & confirm V3 still intact */
    la      t0, .Lsim_fail_read
    li      t1, -1
    sw      t1, 0(t0)
    la      a0, .Lsim_ops
    li      a1, 0x4000
    li      a2, 0x5000
    la      a3, .Lbuf1
    li      a4, 256
    call    mc_storage_load_pair_safe
    li      t0, 10
    bne     a0, t0, .Lt12_fail
    la      a0, .Lbuf1
    la      a1, .Lstr_pair3
    li      a2, 10
    call    .Lmemcmp
    bnez    a0, .Lt12_fail

    /* FIX #61/#62: write rescue header at 0x6000, invalidate magic in place with ZERO erases! */
    la      t0, .Lsim_ops
    lw      t6, 4(t0)                   /* write cb */
    li      a0, 0
    li      a1, 0x6000
    la      a2, .Lstr_rescue_hdr
    li      a3, 16
    jalr    ra, t6, 0
    bnez    a0, .Lt12_fail
    la      t0, .Lsim_erase_calls
    lw      s0, 0(t0)
    la      a0, .Lsim_ops
    li      a1, 0x6000
    call    mc_storage_rescue_invalidate
    beqz    a0, .Lt12_fail
    la      t0, .Lsim_erase_calls
    lw      t1, 0(t0)
    bne     t1, s0, .Lt12_fail          /* ZERO erases! */
    la      t0, .Lsim_flash
    li      t1, 0x6000
    add     t0, t0, t1
    lw      t2, 0(t0)
    lw      t3, 4(t0)
    or      t2, t2, t3
    bnez    t2, .Lt12_fail              /* 8-byte rescue magic zeroed! */
    la      t0, .Lsim_nwrite_err
    lw      t0, 0(t0)
    bnez    t0, .Lt12_fail              /* nWRITE <= 2 preserved! */

    li      a0, 1
    j       .Lt12_rep
.Lt12_fail:
    li      a0, 0
.Lt12_rep:
    la      a1, .Ltname_12
    call    .Lreport

    /* ========================================================================
     * TEST 13: LittleFS v1 Read-Only Scanner (_main.id migration, dev.23)
     * ======================================================================== */
    /* Build a valid 8-block (1024B) LittleFS v1 image in .Llfs_img:
     *   Block 0: superblock (rev=1, size=52, root=[2,3], bs=128, bc=8, ver=0x00010001, "littlefs")
     *   Block 2: root dir (rev=1, size=40, reg file "_main.id", head=4, size=96)
     *   Block 4: CTZ data block 0 holding [pub3(32) || prv3(64)] (96 bytes) */
    la      a0, .Llfs_img
    li      a1, 1024
    call    .Lzero_mem

    /* Block 0: Superblock */
    la      s0, .Llfs_img
    li      t0, 1
    sw      t0, 0(s0)                   /* rev = 1 */
    li      t0, 52                      /* size = 16 + 32 + 4 = 52 */
    sw      t0, 4(s0)
    li      t0, 0xFF
    sw      t0, 8(s0)
    sw      t0, 12(s0)
    /* Entry at +16: type=0x2E, elen=20, alen=0, nlen=8 */
    li      t0, 0x2E
    sb      t0, 16(s0)
    li      t0, 20
    sb      t0, 17(s0)
    sb      zero, 18(s0)
    li      t0, 8
    sb      t0, 19(s0)
    li      t0, 2
    sw      t0, 20(s0)                  /* root[0] = 2 */
    li      t0, 3
    sw      t0, 24(s0)                  /* root[1] = 3 */
    li      t0, 128
    sw      t0, 28(s0)                  /* block_size = 128 */
    li      t0, 8
    sw      t0, 32(s0)                  /* block_count = 8 */
    li      t0, 0x00010001
    sw      t0, 36(s0)                  /* version 1.1 */
    la      t1, .Lstr_lfs_magic
    addi    t2, s0, 40
    li      t3, 8
.Lt13_cm:
    lbu     t4, 0(t1)
    sb      t4, 0(t2)
    addi    t1, t1, 1
    addi    t2, t2, 1
    addi    t3, t3, -1
    bnez    t3, .Lt13_cm
    /* Append lfs_crc(blk0[0..48]) at +48 so lfs_crc(blk0[0..52]) == 0! */
    mv      a0, s0
    li      a1, 48
    call    .Lt_lfs_crc
    sw      a0, 48(s0)

    /* Block 2 (offset 256): Root Dir containing "_main.id" (head=4, size=96) */
    addi    s1, s0, 256
    li      t0, 1
    sw      t0, 0(s1)                   /* rev = 1 */
    li      t0, 40                      /* size = 16 + (4+8+0+8) + 4 = 40 */
    sw      t0, 4(s1)
    li      t0, 0x11                    /* LFS_TYPE_REG */
    sb      t0, 16(s1)
    li      t0, 8                       /* elen = 8 */
    sb      t0, 17(s1)
    sb      zero, 18(s1)                /* alen = 0 */
    li      t0, 8                       /* nlen = 8 ("_main.id") */
    sb      t0, 19(s1)
    li      t0, 4                       /* head = block 4 */
    sw      t0, 20(s1)
    li      t0, 96                      /* file size = 96 */
    sw      t0, 24(s1)
    la      t1, .Lstr_main_id
    addi    t2, s1, 28
    li      t3, 8
.Lt13_cn:
    lbu     t4, 0(t1)
    sb      t4, 0(t2)
    addi    t1, t1, 1
    addi    t2, t2, 1
    addi    t3, t3, -1
    bnez    t3, .Lt13_cn
    mv      a0, s1
    li      a1, 36
    call    .Lt_lfs_crc
    sw      a0, 36(s1)

    /* Block 4 (offset 512): [pub3(32) || prv3(64)] */
    addi    s2, s0, 512
    la      t1, .Lpub3
    li      t2, 32
.Lt13_cp1:
    lbu     t3, 0(t1)
    sb      t3, 0(s2)
    addi    t1, t1, 1
    addi    s2, s2, 1
    addi    t2, t2, -1
    bnez    t2, .Lt13_cp1
    la      t1, .Lprv3
    li      t2, 64
.Lt13_cp2:
    lbu     t3, 0(t1)
    sb      t3, 0(s2)
    addi    t1, t1, 1
    addi    s2, s2, 1
    addi    t2, t2, -1
    bnez    t2, .Lt13_cp2

    /* Run mc_lfs_read_upstream_key! */
    la      a0, .Llfs_img
    li      a1, 1024
    la      a2, .Lbuf1                  /* out_pub32 */
    la      a3, .Lbuf2                  /* out_prv64 */
    call    mc_lfs_read_upstream_key
    beqz    a0, .Lt13_fail
    la      a0, .Lbuf1
    la      a1, .Lpub3
    li      a2, 32
    call    .Lmemcmp
    bnez    a0, .Lt13_fail
    la      a0, .Lbuf2
    la      a1, .Lprv3
    li      a2, 64
    call    .Lmemcmp
    bnez    a0, .Lt13_fail

    /* Flip 1 bit in block 2 CRC -> MUST fail (0) */
    la      t0, .Llfs_img
    lbu     t1, (256 + 36)(t0)
    xori    t1, t1, 1
    sb      t1, (256 + 36)(t0)
    mv      a0, t0
    li      a1, 1024
    la      a2, .Lbuf1
    la      a3, .Lbuf2
    call    mc_lfs_read_upstream_key
    bnez    a0, .Lt13_fail

    li      a0, 1
    j       .Lt13_rep
.Lt13_fail:
    li      a0, 0
.Lt13_rep:
    la      a1, .Ltname_13
    call    .Lreport

    /* ========================================================================
     * TEST 14: Crash Log (E01..E08) & EWMA Noise Floor Tracker
     * ======================================================================== */
    /* E01 */
    la      a0, .Lcrash_log
    li      a1, 1
    li      a2, 0x0003a1c4
    li      a3, 0x0002e819
    li      a4, 0
    li      a5, 123
    call    mc_crash_record
    la      a0, .Lcrash_log
    la      a1, .Lbuf1
    li      a2, 128
    call    mc_crash_format
    mv      a1, a0
    la      a0, .Lbuf1
    la      a2, .Lexp_e01
    call    .Lstreq_buf
    beqz    a0, .Lt14_fail

    /* E02 (OOM) */
    la      a0, .Lcrash_log
    li      a1, 2
    li      a2, 0x0003a1c4
    li      a3, 0x0002e819
    li      a4, 43008
    li      a5, 123
    call    mc_crash_record
    la      a0, .Lcrash_log
    la      a1, .Lbuf1
    li      a2, 128
    call    mc_crash_format
    mv      a1, a0
    la      a0, .Lbuf1
    la      a2, .Lexp_e02
    call    .Lstreq_buf
    beqz    a0, .Lt14_fail

    /* E03 (MemManage) */
    la      a0, .Lcrash_log
    li      a1, 3
    li      a2, 0x0003a1c4
    li      a3, 0x0002e819
    li      a4, 0x20001234
    li      a5, 0
    call    mc_crash_record
    la      a0, .Lcrash_log
    la      a1, .Lbuf1
    li      a2, 128
    call    mc_crash_format
    mv      a1, a0
    la      a0, .Lbuf1
    la      a2, .Lexp_e03
    call    .Lstreq_buf
    beqz    a0, .Lt14_fail

    /* E08 (SoftDevice) */
    la      a0, .Lcrash_log
    li      a1, 8
    li      a2, 0x00012340
    li      a3, 0
    li      a4, 1
    li      a5, 9
    call    mc_crash_record
    la      a0, .Lcrash_log
    la      a1, .Lbuf1
    li      a2, 128
    call    mc_crash_format
    mv      a1, a0
    la      a0, .Lbuf1
    la      a2, .Lexp_e08
    call    .Lstreq_buf
    beqz    a0, .Lt14_fail

    /* Noise floor tracker */
    la      a0, .Lnf_state
    li      a1, 16
    call    .Lzero_mem
    la      a0, .Lnf_state
    li      a1, -110
    call    mc_noise_floor_update
    li      t0, -110
    bne     a0, t0, .Lt14_fail
    /* Silent 0 & busy -60 spike must NOT lift floor! */
    la      a0, .Lnf_state
    li      a1, 0
    call    mc_noise_floor_update
    li      t0, -110
    bne     a0, t0, .Lt14_fail
    la      a0, .Lnf_state
    li      a1, -60
    call    mc_noise_floor_update
    li      t0, -110
    bne     a0, t0, .Lt14_fail
    /* 65 readings of -85 (> -110+14) trigger stuck-low recovery -> snaps to -85! */
    li      s0, 0
.Lt14_rec:
    la      a0, .Lnf_state
    li      a1, -85
    call    mc_noise_floor_update
    addi    s0, s0, 1
    li      t0, 65
    bltu    s0, t0, .Lt14_rec
    li      t0, -85
    bne     a0, t0, .Lt14_fail

    li      a0, 1
    j       .Lt14_rep
.Lt14_fail:
    li      a0, 0
.Lt14_rep:
    la      a1, .Ltname_14
    call    .Lreport

    /* ========================================================================
     * TEST 15: CayenneLPP & I2C Sensors (INA219, INA226 #42/#43/#34, BME280,
     *          SHT3x/4x, DS3231 #37, Linear Descriptor + SMBus PEC)
     * ======================================================================== */
    /* 15a. CayenneLPP golden bytes */
    la      a0, .Lbuf1
    li      a1, 64
    li      a2, 2
    li      a3, 413                     /* 4.13 V -> 0x01, 0x9D */
    call    mc_lpp_add_volt
    li      t0, 4
    bne     a0, t0, .Lt15_fail
    la      t0, .Lbuf1
    lbu     t1, 1(t0)
    li      t2, LPP_VOLTAGE
    bne     t1, t2, .Lt15_fail
    lbu     t1, 2(t0)
    li      t2, 0x01
    bne     t1, t2, .Lt15_fail
    lbu     t1, 3(t0)
    li      t2, 0x9D
    bne     t1, t2, .Lt15_fail

    /* Negative current -12 mA -> 0xFF, 0xF4 */
    la      a0, .Lbuf1
    li      a1, 64
    li      a2, 2
    li      a3, -12
    call    mc_lpp_add_curr
    la      t0, .Lbuf1
    lbu     t1, 2(t0)
    li      t2, 0xFF
    bne     t1, t2, .Lt15_fail
    lbu     t1, 3(t0)
    li      t2, 0xF4
    bne     t1, t2, .Lt15_fail

    /* Negative temp -2.5C (-25) -> 0xFF, 0xE7 */
    la      a0, .Lbuf1
    li      a1, 64
    li      a2, 1
    li      a3, -25
    call    mc_lpp_add_temp
    la      t0, .Lbuf1
    lbu     t1, 3(t0)
    li      t2, 0xE7
    bne     t1, t2, .Lt15_fail

    /* Humidity 46% (92 -> 0x5C), Baro 1013.2 (10132 -> 0x27,0x94), Power, GPS */
    la      a0, .Lbuf1
    li      a1, 64
    li      a2, 2
    li      a3, 92
    call    mc_lpp_add_hum
    li      t0, 3
    bne     a0, t0, .Lt15_fail
    la      a0, .Lbuf1
    li      a1, 64
    li      a2, 2
    li      a3, 10132
    call    mc_lpp_add_baro
    li      t0, 4
    bne     a0, t0, .Lt15_fail
    la      a0, .Lbuf1
    li      a1, 64
    li      a2, 2
    li      a3, 25
    call    mc_lpp_add_power
    li      t0, 4
    bne     a0, t0, .Lt15_fail
    la      a0, .Lbuf1
    li      a1, 64
    li      a2, 1
    li      a3, 55750000
    li      a4, 37617500
    li      a5, 15000
    call    mc_lpp_add_gps
    li      t0, 11
    bne     a0, t0, .Lt15_fail

    /* 15b. INA219 (0x399F) */
    call    mc_sensor_ina219_config
    li      t0, 0x399F
    bne     a0, t0, .Lt15_fail
    li      a0, (1000 << 3)             /* bus_mv = 4000 mV */
    li      a1, -250                    /* -25.0 mA */
    li      a2, 500                     /* 1000 mW */
    la      a3, .Lread_buf
    call    mc_sensor_decode_ina219
    beqz    a0, .Lt15_fail
    la      t0, .Lread_buf
    lw      t1, 0(t0)
    li      t2, 4000
    bne     t1, t2, .Lt15_fail
    lw      t1, 8(t0)
    li      t2, 1000
    bne     t1, t2, .Lt15_fail

    /* 15c. INA226: triggered cfg 0x4523 (#34), DIE_ID=0x2261 (#43), unsigned u16 power >=20W (#42) */
    call    mc_sensor_ina226_config
    li      t0, 0x4523
    bne     a0, t0, .Lt15_fail
    li      a0, 0x2261                  /* REV1 DIE_ID (#43) */
    li      a1, 10000                   /* 12500 mV */
    li      a2, 4096                    /* 100.0 mA (1000 tenth_ma) */
    li      a3, 40000                   /* 0x9C40 > 32767 UNSIGNED (#42) -> 24414 mW! */
    la      a4, .Lread_buf
    call    mc_sensor_decode_ina226
    beqz    a0, .Lt15_fail
    la      t0, .Lread_buf
    lw      t1, 0(t0)
    li      t2, 12500
    bne     t1, t2, .Lt15_fail
    lw      t1, 8(t0)
    li      t2, 24414                   /* positive 24.414 W! */
    bne     t1, t2, .Lt15_fail
    /* Bad DIE_ID rejected */
    li      a0, 0x1234
    li      a1, 10000
    li      a2, 0
    li      a3, 0
    la      a4, .Lread_buf
    call    mc_sensor_decode_ina226
    bnez    a0, .Lt15_fail

    /* 15d. BME280 Bosch §8.2 exact integer compensation: temp=2508 (25.08C), press=100653 Pa */
    la      a0, .Lbme_tp26
    la      a1, .Lbme_hum7
    la      a2, .Lbme_data8
    la      a3, .Lread_buf
    call    mc_sensor_decode_bme280
    beqz    a0, .Lt15_fail
    la      t0, .Lread_buf
    lw      t1, 0(t0)
    li      t2, 2508
    bne     t1, t2, .Lt15_fail
    lw      t1, 4(t0)
    li      t2, 100653
    bne     t1, t2, .Lt15_fail

    /* 15e. SHT3x & SHT4x + CRC-8 */
    la      a0, .Lsht_ok
    li      a1, 0                       /* SHT3x */
    la      a2, .Lread_buf
    call    mc_sensor_decode_sht3x_4x
    beqz    a0, .Lt15_fail
    la      t0, .Lread_buf
    lw      t1, 0(t0)                   /* ~2500 (2499) */
    li      t2, 2498
    blt     t1, t2, .Lt15_fail
    li      t2, 2502
    bgt     t1, t2, .Lt15_fail
    lw      t1, 4(t0)                   /* 5000 (50.00%) */
    li      t2, 5000
    bne     t1, t2, .Lt15_fail
    /* SHT4x clamp at 0 and 10000 */
    la      a0, .Lsht_zero_h
    li      a1, 1
    la      a2, .Lread_buf
    call    mc_sensor_decode_sht3x_4x
    beqz    a0, .Lt15_fail
    la      t0, .Lread_buf
    lw      t1, 4(t0)
    bnez    t1, .Lt15_fail
    la      a0, .Lsht_max_h
    li      a1, 1
    la      a2, .Lread_buf
    call    mc_sensor_decode_sht3x_4x
    beqz    a0, .Lt15_fail
    la      t0, .Lread_buf
    lw      t1, 4(t0)
    li      t2, 10000
    bne     t1, t2, .Lt15_fail
    /* Bad CRC rejected */
    la      a0, .Lsht_bad_crc
    li      a1, 0
    la      a2, .Lread_buf
    call    mc_sensor_decode_sht3x_4x
    bnez    a0, .Lt15_fail

    /* 15f. DS3231 (#37): leap day 2024-02-29 23:59:59 -> 1709251199, 12h noon -> 1709208000, OSF/non-leap rejected */
    la      a0, .Lds_leap
    li      a1, 0
    li      a2, 0
    la      a3, .Lread_buf
    call    mc_sensor_decode_ds3231
    beqz    a0, .Lt15_fail
    la      t0, .Lread_buf
    lw      t1, 0(t0)
    li      t2, 1709251199
    bne     t1, t2, .Lt15_fail
    /* 12-hour noon */
    la      a0, .Lds_12h_noon
    li      a1, 0
    li      a2, 0
    la      a3, .Lread_buf
    call    mc_sensor_decode_ds3231
    beqz    a0, .Lt15_fail
    la      t0, .Lread_buf
    lw      t1, 0(t0)
    li      t2, 1709208000
    bne     t1, t2, .Lt15_fail
    /* OSF set -> rejected */
    la      a0, .Lds_leap
    li      a1, 0
    li      a2, 0x80
    la      a3, .Lread_buf
    call    mc_sensor_decode_ds3231
    bnez    a0, .Lt15_fail
    /* Non-leap Feb 29 2023 -> rejected */
    la      a0, .Lds_bad_noleap
    li      a1, 0
    li      a2, 0
    la      a3, .Lread_buf
    call    mc_sensor_decode_ds3231
    bnez    a0, .Lt15_fail

    /* 15g. Linear descriptor + SMBus PEC (MLX90614: 15042 * 2 / 1 - 27315 = 2769 centi-C) */
    la      t0, .Ldesc_buf
    li      t1, 0x5A
    sb      t1, 0(t0)                   /* addr */
    li      t1, 0x07
    sb      t1, 1(t0)                   /* reg */
    li      t1, 2
    sb      t1, 2(t0)                   /* len = 2 */
    li      t1, 4                       /* LE, unsigned, PEC=1 */
    sb      t1, 3(t0)
    li      t1, 2
    sw      t1, 4(t0)                   /* mul_num = 2 */
    li      t1, 1
    sw      t1, 8(t0)                   /* mul_den = 1 */
    li      t1, -27315
    sw      t1, 12(t0)                  /* offset = -27315 */
    mv      a0, t0
    la      a1, .Lmlx_raw_ok
    li      a2, 3
    la      a3, .Lread_buf
    call    mc_sensor_eval_descriptor
    beqz    a0, .Lt15_fail
    la      t0, .Lread_buf
    lw      t1, 0(t0)
    li      t2, 2769
    bne     t1, t2, .Lt15_fail
    /* Bad PEC rejected */
    la      a0, .Ldesc_buf
    la      a1, .Lmlx_raw_bad
    li      a2, 3
    la      a3, .Lread_buf
    call    mc_sensor_eval_descriptor
    bnez    a0, .Lt15_fail

    li      a0, 1
    j       .Lt15_rep
.Lt15_fail:
    li      a0, 0
.Lt15_rep:
    la      a1, .Ltname_15
    call    .Lreport

    /* ========================================================================
     * TEST 16: Coherent GPS NMEA Parser (#48: UTC ONLY from valid RMC, never GGA!)
     * ======================================================================== */
    la      a0, .Lgps_st
    li      a1, 32
    call    .Lzero_mem

    /* Bad checksum rejected */
    la      a0, .Lgps_st
    la      a1, .Lnmea_bad_cs
    li      a2, (.Lnmea_bad_cs_end - .Lnmea_bad_cs)
    li      a3, 1000
    call    mc_gps_parse_nmea
    bnez    a0, .Lt16_fail

    /* Valid RMC 2024-12-31 23:59:59 UTC -> 1735689599, lat=55750000, lon=37617500 */
    la      a0, .Lgps_st
    la      a1, .Lnmea_rmc_ok
    li      a2, (.Lnmea_rmc_ok_end - .Lnmea_rmc_ok)
    li      a3, 1000
    call    mc_gps_parse_nmea
    beqz    a0, .Lt16_fail
    la      t0, .Lgps_st
    lw      t1, 0(t0)                   /* lat */
    li      t2, 55750000
    bne     t1, t2, .Lt16_fail
    lw      t1, 4(t0)                   /* lon */
    li      t2, 37617500
    bne     t1, t2, .Lt16_fail
    lw      t1, 12(t0)                  /* utc_epoch */
    li      t2, 1735689599
    bne     t1, t2, .Lt16_fail
    lbu     t1, 26(t0)                  /* utc_valid == 1 */
    beqz    t1, .Lt16_fail

    /* FIX #48: GGA at 00:00:01 (+1000ms) updates alt=152345mm & sats=8,
     * MUST NOT touch utc_epoch (never stitches 00:00:01 with 31/12/24!) */
    la      a0, .Lgps_st
    la      a1, .Lnmea_gga_mid
    li      a2, (.Lnmea_gga_mid_end - .Lnmea_gga_mid)
    li      a3, 2000
    call    mc_gps_parse_nmea
    beqz    a0, .Lt16_fail
    la      t0, .Lgps_st
    lw      t1, 8(t0)                   /* alt_mm == 152345 */
    li      t2, 152345
    bne     t1, t2, .Lt16_fail
    lbu     t1, 25(t0)                  /* sats == 8 */
    li      t2, 8
    bne     t1, t2, .Lt16_fail
    lw      t1, 12(t0)                  /* utc_epoch STILL 1735689599! */
    li      t2, 1735689599
    bne     t1, t2, .Lt16_fail

    /* GGA past 5s freshness window (t=7000) -> utc_valid expires to 0! */
    la      a0, .Lgps_st
    la      a1, .Lnmea_gga_mid
    li      a2, (.Lnmea_gga_mid_end - .Lnmea_gga_mid)
    li      a3, 7000
    call    mc_gps_parse_nmea
    la      t0, .Lgps_st
    lbu     t1, 26(t0)
    bnez    t1, .Lt16_fail

    /* Invalid date RMC (April 31!) -> utc_valid stays 0 */
    la      a0, .Lgps_st
    la      a1, .Lnmea_rmc_apr31
    li      a2, (.Lnmea_rmc_apr31_end - .Lnmea_rmc_apr31)
    li      a3, 8000
    call    mc_gps_parse_nmea
    la      t0, .Lgps_st
    lbu     t1, 26(t0)
    bnez    t1, .Lt16_fail

    /* Void RMC (status=V) -> valid == 0 & utc_valid == 0 */
    la      a0, .Lgps_st
    la      a1, .Lnmea_rmc_v
    li      a2, (.Lnmea_rmc_v_end - .Lnmea_rmc_v)
    li      a3, 9000
    call    mc_gps_parse_nmea
    la      t0, .Lgps_st
    lbu     t1, 24(t0)
    bnez    t1, .Lt16_fail

    li      a0, 1
    j       .Lt16_rep
.Lt16_fail:
    li      a0, 0
.Lt16_rep:
    la      a1, .Ltname_16
    call    .Lreport

    /* ========================================================================
     * TEST 17: Role-Split Russian UI (mc_ui_btn_event & mc_ui_render)
     * ======================================================================== */
    la      a0, .Lui_st
    li      a1, 32
    call    .Lzero_mem

    /* Single click: down@0, up@100, idle@400 (>280ms) -> NEXT(1), page_idx=1 */
    la      a0, .Lui_st
    li      a1, 1
    li      a2, 0
    call    mc_ui_btn_event
    bnez    a0, .Lt17_fail
    la      a0, .Lui_st
    li      a1, 0
    li      a2, 100
    call    mc_ui_btn_event
    bnez    a0, .Lt17_fail
    la      a0, .Lui_st
    li      a1, 0
    li      a2, 400
    call    mc_ui_btn_event
    li      t0, 1
    bne     a0, t0, .Lt17_fail
    la      t0, .Lui_st
    lbu     t1, 21(t0)                  /* page_idx == 1 */
    li      t2, 1
    bne     t1, t2, .Lt17_fail

    /* Double click: down@1000, up@1050, down@1150, up@1200 -> BACK(2), page_idx=0 */
    la      a0, .Lui_st
    li      a1, 1
    li      a2, 1000
    call    mc_ui_btn_event
    la      a0, .Lui_st
    li      a1, 0
    li      a2, 1050
    call    mc_ui_btn_event
    la      a0, .Lui_st
    li      a1, 1
    li      a2, 1150
    call    mc_ui_btn_event
    la      a0, .Lui_st
    li      a1, 0
    li      a2, 1200
    call    mc_ui_btn_event
    li      t0, 2
    bne     a0, t0, .Lt17_fail
    la      t0, .Lui_st
    lbu     t1, 21(t0)
    bnez    t1, .Lt17_fail              /* back to page 0 */

    /* Long hold >= 1000 ms -> ACT(3) */
    la      a0, .Lui_st
    li      a1, 1
    li      a2, 2000
    call    mc_ui_btn_event
    la      a0, .Lui_st
    li      a1, 1
    li      a2, 3000
    call    mc_ui_btn_event
    li      t0, 3
    bne     a0, t0, .Lt17_fail

    /* Render Repeater page 0 vs Companion page 0 -> both render (1) and differ! */
    la      t0, .Lui_st
    li      t1, 1                       /* manual mode */
    sb      t1, 20(t0)
    li      t1, MC_ADV_TYPE_REPEATER
    sb      t1, 23(t0)
    mv      a0, t0
    la      a1, .Lnode1
    la      a2, .Lfb1
    call    mc_ui_render
    beqz    a0, .Lt17_fail

    la      t0, .Lui_st
    li      t1, MC_ADV_TYPE_CHAT
    sb      t1, 23(t0)
    mv      a0, t0
    la      a1, .Lnode1
    la      a2, .Lfb2
    call    mc_ui_render
    beqz    a0, .Lt17_fail
    /* Repeater & Companion headers ("РЕТРАНСЛЯТОР" vs "КОМПАНЬОН") MUST differ! */
    la      a0, .Lfb1
    la      a1, .Lfb2
    li      a2, 128
    call    .Lmemcmp
    beqz    a0, .Lt17_fail

    /* Screen mode = 2 (off) -> returns 0 and fb1 all zero */
    la      t0, .Lui_st
    li      t1, 2
    sb      t1, 20(t0)
    mv      a0, t0
    la      a1, .Lnode1
    la      a2, .Lfb1
    call    mc_ui_render
    bnez    a0, .Lt17_fail

    li      a0, 1
    j       .Lt17_rep
.Lt17_fail:
    li      a0, 0
.Lt17_rep:
    la      a1, .Ltname_17
    call    .Lreport

    /* ========================================================================
     * TEST 18: Phase 2 Core Bug Fixes (#58, #50/#32, #57/#49, #22, dyncr, CLI)
     * ======================================================================== */
    la      a0, .Lnode1
    li      a1, 0x11
    call    .Linit_node

    /* 18a. FIX #58: ADVERT with unsigned tail > 32B (payload_len=133) MUST be rejected! */
    la      a0, .Lnode2
    la      a1, .Lpkt1
    call    mc_advert_build_packet
    beqz    a0, .Lt18_fail
    la      t0, .Lpkt1
    li      t1, 133
    sh      t1, PKT_OFF_PAYLOAD_LEN(t0)
    mv      a0, t0
    call    mc_advert_verify_packet
    bnez    a0, .Lt18_fail
    la      t0, .Lnode1
    lw      s0, (NODE_OFF_SEEN + SEEN_OFF_COUNT)(t0)
    la      a0, .Lnode1
    la      a1, .Lpkt1
    call    mc_mesh_route_rx
    bnez    a0, .Lt18_fail              /* ROUTE_DROP (0) */
    /* #58: oversized advert must be rejected BEFORE SeenTable insertion (no dedup pollution) */
    la      t0, .Lnode1
    lw      t1, (NODE_OFF_SEEN + SEEN_OFF_COUNT)(t0)
    bne     t1, s0, .Lt18_fail

    /* 18b. FIX #50 & #32: cap TRACE & FLOOD at 63 hops! */
    /* FLOOD at 63 hops (even with max_hops=64) -> MUST return ROUTE_LOCAL (1), NOT forward! */
    la      t0, .Lpkt1
    sw      zero, 0(t0)
    sw      zero, 4(t0)
    sw      zero, 8(t0)
    li      t1, (MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD
    sb      t1, PKT_OFF_HEADER(t0)
    li      t1, 63
    sb      t1, PKT_OFF_PATH_LEN(t0)
    li      t1, 4
    sh      t1, PKT_OFF_PAYLOAD_LEN(t0)
    li      t1, 0xAB
    sb      t1, PKT_OFF_PAYLOAD(t0)
    la      a0, .Lnode1
    mv      a1, t0
    call    mc_mesh_route_rx
    li      t0, ROUTE_LOCAL
    bne     a0, t0, .Lt18_fail

    /* TRACE with 64-hop trace path (payload_len = 9 + 64 = 73) -> MUST drop (0)! */
    la      t0, .Lpkt1
    li      t1, (MC_PT_TRACE << 2) | MC_ROUTE_DIRECT
    sb      t1, PKT_OFF_HEADER(t0)
    sb      zero, PKT_OFF_PATH_LEN(t0)
    li      t1, 73
    sh      t1, PKT_OFF_PAYLOAD_LEN(t0)
    sb      zero, (PKT_OFF_PAYLOAD + 8)(t0)
    la      t2, .Lnode1
    lbu     t3, NODE_OFF_PUB_KEY(t2)
    sb      t3, (PKT_OFF_PAYLOAD + 9)(t0)
    mv      a0, t2
    mv      a1, t0
    call    mc_mesh_route_rx
    bnez    a0, .Lt18_fail

    /* 18c. FIX #57 & #49: truncated CMD_SET_DEFAULT_FLOOD_SCOPE (2..47B) & >176B drop */
    la      t0, .Lbuf1
    li      t1, COMP_FRAME_IN
    sb      t1, 0(t0)
    li      t1, 10                      /* truncated: 2 <= 10 <= 47 -> ERR! */
    sb      t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, CMD_SET_DEFAULT_FLOOD_SCOPE
    sb      t1, 3(t0)
    la      a0, .Lnode1
    mv      a1, t0
    li      a2, 13
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_companion_handle_frame
    la      t0, .Lbuf2
    lbu     t1, 3(t0)
    li      t2, RESP_CODE_ERR
    bne     t1, t2, .Lt18_fail

    /* Valid 48B CMD_SET_DEFAULT_FLOOD_SCOPE -> OK! */
    la      a0, .Lbuf1
    li      a1, 64
    call    .Lzero_mem
    la      t0, .Lbuf1
    li      t1, COMP_FRAME_IN
    sb      t1, 0(t0)
    li      t1, 48
    sb      t1, 1(t0)
    li      t1, CMD_SET_DEFAULT_FLOOD_SCOPE
    sb      t1, 3(t0)
    li      t1, 'E'
    sb      t1, 4(t0)
    li      t1, 'U'
    sb      t1, 5(t0)
    la      a0, .Lnode1
    mv      a1, t0
    li      a2, 51
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_companion_handle_frame
    la      t0, .Lbuf2
    lbu     t1, 3(t0)
    bnez    t1, .Lt18_fail              /* RESP_CODE_OK == 0 */

    /* FIX #49: frame with payload_len = 177 > 176 -> MUST return 0 (dropped)! */
    la      t0, .Lbuf1
    li      t1, COMP_FRAME_IN
    sb      t1, 0(t0)
    li      t1, 177
    sb      t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, CMD_GET_DEVICE_TIME
    sb      t1, 3(t0)
    la      a0, .Lnode1
    mv      a1, t0
    li      a2, 180
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_companion_handle_frame
    bnez    a0, .Lt18_fail

    /* 18d. FIX #22 & Repeater CLI: empty guest.password / owner.info reset, mcrs, fw, seen.size, flood.ttl, af */
    la      a0, .Lnode1
    la      a1, .Lcli_set_gp
    li      a2, 25
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    la      a0, .Lnode1
    la      a1, .Lcli_get_gp
    li      a2, 18
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lbuf2
    la      a2, .Lcli_exp_gp
    call    .Lstreq_buf
    beqz    a0, .Lt18_fail
    /* Empty reset WITHOUT trailing space (#22)! */
    la      a0, .Lnode1
    la      a1, .Lcli_clr_gp
    li      a2, 18
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lbuf2
    la      a2, .Lstr_ok
    call    .Lstreq_buf
    beqz    a0, .Lt18_fail
    la      a0, .Lnode1
    la      a1, .Lcli_get_gp
    li      a2, 18
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lbuf2
    la      a2, .Lcli_exp_empty
    call    .Lstreq_buf
    beqz    a0, .Lt18_fail

    /* owner.info set & empty reset (#22) */
    la      a0, .Lnode1
    la      a1, .Lcli_set_oi
    li      a2, 24
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    la      a0, .Lnode1
    la      a1, .Lcli_get_oi
    li      a2, 14
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lbuf2
    la      a2, .Lcli_exp_oi
    call    .Lstreq_buf
    beqz    a0, .Lt18_fail
    la      a0, .Lnode1
    la      a1, .Lcli_clr_oi
    li      a2, 14
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lbuf2
    la      a2, .Lstr_ok
    call    .Lstreq_buf
    beqz    a0, .Lt18_fail

    /* mcrs, fw, seen.size, flood.ttl, af */
    la      a0, .Lnode1
    la      a1, .Lcli_mcrs
    li      a2, 4
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    li      t0, 20
    bltu    a0, t0, .Lt18_fail
    la      a0, .Lnode1
    la      a1, .Lcli_fw
    li      a2, 2
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    li      t0, 10
    bltu    a0, t0, .Lt18_fail

    la      a0, .Lnode1
    la      a1, .Lcli_set_seen_ok
    li      a2, 17
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    la      a0, .Lnode1
    la      a1, .Lcli_get_seen
    li      a2, 13
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lbuf2
    la      a2, .Lcli_exp_256
    call    .Lstreq_buf
    beqz    a0, .Lt18_fail
    /* seen.size 100 (<160) must error */
    la      a0, .Lnode1
    la      a1, .Lcli_set_seen_bad
    li      a2, 17
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    la      t0, .Lbuf2
    lbu     t1, 0(t0)
    li      t2, 'E'
    bne     t1, t2, .Lt18_fail

    la      a0, .Lnode1
    la      a1, .Lcli_set_fttl_ok
    li      a2, 16
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    la      a0, .Lnode1
    la      a1, .Lcli_get_fttl
    li      a2, 13
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lbuf2
    la      a2, .Lcli_exp_30
    call    .Lstreq_buf
    beqz    a0, .Lt18_fail
    la      a0, .Lnode1
    la      a1, .Lcli_set_fttl_bad
    li      a2, 15
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    la      t0, .Lbuf2
    lbu     t1, 0(t0)
    li      t2, 'E'
    bne     t1, t2, .Lt18_fail

    la      a0, .Lnode1
    la      a1, .Lcli_set_af_ok
    li      a2, 9
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    la      a0, .Lnode1
    la      a1, .Lcli_get_af
    li      a2, 6
    la      a3, .Lbuf2
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lbuf2
    la      a2, .Lcli_exp_99
    call    .Lstreq_buf
    beqz    a0, .Lt18_fail

    /* 18e. Dynamic Coding Rate (mc_radio_dynamic_cr) */
    la      t0, .Lrcfg
    li      t1, 8                       /* SF8 (floor -10.0 dB = -40) */
    sb      t1, RCFG_OFF_SF(t0)
    li      t1, 6                       /* base CR = 6 */
    sb      t1, RCFG_OFF_CR(t0)
    /* Strong: +5.0 dB (snr_x4=20, margin=15.0 dB >= 15) -> 5 */
    mv      a0, t0
    li      a1, 20
    call    mc_radio_dynamic_cr
    li      t1, 5
    bne     a0, t1, .Lt18_fail
    /* Mid: +3.0 dB (snr_x4=12, margin=13.0 dB in [7,15)) -> cfg.cr (6) */
    la      a0, .Lrcfg
    li      a1, 12
    call    mc_radio_dynamic_cr
    li      t1, 6
    bne     a0, t1, .Lt18_fail
    /* Weak: -3.25 dB (snr_x4=-13, margin=6.75 dB < 7) -> 8 */
    la      a0, .Lrcfg
    li      a1, -13
    call    mc_radio_dynamic_cr
    li      t1, 8
    bne     a0, t1, .Lt18_fail

    li      a0, 1
    j       .Lt18_rep
.Lt18_fail:
    li      a0, 0
.Lt18_rep:
    la      a1, .Ltname_18
    call    .Lreport

    /* ========================================================================
     * TEST 19: LR2021 CAD FIX #52 (symbol-based timeout 3*symbol_ms+20, clear ONLY
     *          when IRQ_CAD_DONE && !IRQ_CAD_DETECTED, RX always restarted)
     *   Runs live when arch/rv32/radio/lr2021.S is linked; otherwise reports skip.
     * ======================================================================== */
    la      t0, lr2021_cad
    bnez    t0, .Lt19_live
    la      a0, .Lmsg_cad_skip
    call    .Lprint_str
    j       .Lt19_end

.Lt19_live:
    /* 19a. Timeout math: SF12/BW31.25k -> 413 ms (> old fixed 250!), SF8/BW62.5k -> 32 ms */
    la      t0, .Lrcfg
    li      t1, 869618000
    sw      t1, RCFG_OFF_FREQ_HZ(t0)
    li      t1, 31250
    sw      t1, RCFG_OFF_BW_HZ(t0)
    li      t1, 12
    sb      t1, RCFG_OFF_SF(t0)
    li      t1, 5
    sb      t1, RCFG_OFF_CR(t0)
    li      t1, 22
    sb      t1, RCFG_OFF_TX_POWER(t0)
    sb      zero, RCFG_OFF_FLAGS(t0)
    li      t1, 16
    sh      t1, RCFG_OFF_PREAMBLE(t0)
    mv      a0, t0
    call    lr2021_cad_timeout_ms
    li      t0, 413
    bne     a0, t0, .Lt19_fail
    la      t0, .Lrcfg
    li      t1, 62500
    sw      t1, RCFG_OFF_BW_HZ(t0)
    li      t1, 8
    sb      t1, RCFG_OFF_SF(t0)
    mv      a0, t0
    call    lr2021_cad_timeout_ms
    li      t0, 32
    bne     a0, t0, .Lt19_fail

    /* 19b. Init driver at SF12/BW31.25k via mock SPI bus */
    la      t0, .Lrcfg
    li      t1, 31250
    sw      t1, RCFG_OFF_BW_HZ(t0)
    li      t1, 12
    sb      t1, RCFG_OFF_SF(t0)
    la      t0, .Lm_cad_countdown
    li      t1, -1
    sw      t1, 0(t0)
    la      a0, .Lrcfg
    call    lr2021_init
    bnez    a0, .Lt19_fail

    /* 19c. Slow two-symbol CAD (263 ms > 250 ms old limit) MUST be allowed to finish
     *      before RX restarts: DONE|DETECTED -> busy (1), completed == 1 */
    li      a0, (T_LR_IRQ_CAD_DONE | T_LR_IRQ_CAD_DETECTED)
    li      a1, 263
    call    .Lt19_run_cad
    li      t0, 1
    bne     a0, t0, .Lt19_fail
    la      t0, .Lm_cad_completed
    lw      t0, 0(t0)
    beqz    t0, .Lt19_fail
    la      t0, .Lm_rx_restarts
    lw      t0, 0(t0)
    beqz    t0, .Lt19_fail

    /* Slow CAD (300 ms) with DONE only -> clear (0) — old 250 ms timeout reported busy! */
    li      a0, T_LR_IRQ_CAD_DONE
    li      a1, 300
    call    .Lt19_run_cad
    bnez    a0, .Lt19_fail
    la      t0, .Lm_cad_completed
    lw      t0, 0(t0)
    beqz    t0, .Lt19_fail

    /* 19d. Truth table (immediate): 0 -> busy, DETECTED only -> busy,
     *      DONE -> clear, DONE|DETECTED -> busy; RX restarted every time */
    li      a0, 0
    li      a1, 0
    call    .Lt19_run_cad
    li      t0, 1
    bne     a0, t0, .Lt19_fail
    la      t0, .Lm_rx_restarts
    lw      t0, 0(t0)
    beqz    t0, .Lt19_fail

    li      a0, T_LR_IRQ_CAD_DETECTED
    li      a1, 0
    call    .Lt19_run_cad
    li      t0, 1
    bne     a0, t0, .Lt19_fail

    li      a0, T_LR_IRQ_CAD_DONE
    li      a1, 0
    call    .Lt19_run_cad
    bnez    a0, .Lt19_fail
    la      t0, .Lm_rx_restarts
    lw      t0, 0(t0)
    beqz    t0, .Lt19_fail

    li      a0, (T_LR_IRQ_CAD_DONE | T_LR_IRQ_CAD_DETECTED)
    li      a1, 0
    call    .Lt19_run_cad
    li      t0, 1
    bne     a0, t0, .Lt19_fail

    /* 19e. CAD never completes -> timeout reports busy & restores continuous RX */
    la      t0, .Lm_ms
    lw      s0, 0(t0)
    li      a0, T_LR_IRQ_CAD_DONE
    li      a1, -1
    call    .Lt19_run_cad
    li      t0, 1
    bne     a0, t0, .Lt19_fail
    la      t0, .Lm_cad_completed
    lw      t0, 0(t0)
    bnez    t0, .Lt19_fail
    la      t0, .Lm_rx_restarts
    lw      t0, 0(t0)
    beqz    t0, .Lt19_fail
    /* Waited ~413 ms (symbol-based), not the old fixed 250 ms */
    la      t0, .Lm_ms
    lw      t1, 0(t0)
    sub     t1, t1, s0
    li      t2, 413
    bltu    t1, t2, .Lt19_fail

    li      a0, 1
    j       .Lt19_rep
.Lt19_fail:
    li      a0, 0
.Lt19_rep:
    la      a1, .Ltname_19
    call    .Lreport
.Lt19_end:

    /* ---- Summary & Exit ---- */
    la      t0, .Lfail_count
    lw      s0, 0(t0)
    bnez    s0, .Lexit_fail
    la      a0, .Lmsg_all_ok
    call    .Lprint_str
    li      a0, 0
    li      a7, SYS_EXIT
    ecall

.Lexit_fail:
    la      a0, .Lmsg_some_fail
    call    .Lprint_str
    li      a0, 1
    li      a7, SYS_EXIT
    ecall
.size _start, .-_start
