/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Phase 2 Extended Subsystems & Bug-Fix Suite
 * Runs live under `qemu-xtensa-static -cpu dc232b` linking REAL crypto + core + proto!
 *   Linux Xtensa syscall ABI:
 *     SYS_write = 13: a2=13, a6=fd, a3=buf, a4=len
 *     SYS_exit  = 118: a2=118, a6=code
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

/* Local copies of proto struct sizes / offsets */
.equ ACK_TBL_SIZE,              520
.equ FG_STATE_SIZE,             784
.equ DUTY_STATE_SIZE,           24
.equ REGT_SIZE,                 136
.equ ROOM_STATE_SIZE,           2872
.equ ROOM_OFF_PUB,              0
.equ ROOM_OFF_PCOUNT,           36
.equ ROOM_OFF_NUM_POSTED,       40
.equ ROOM_OFF_SUB_CNT,          48
.equ ROOM_OFF_SUBS,             56
.equ BR_STATE_SIZE,             1056
.equ MQC_SIZE,                  44
.equ LOG_STATE_SIZE,            32
.equ CRASH_REC_SIZE,            24
.equ NF_STATE_SIZE,             16
.equ GPS_STATE_SIZE,            44
.equ UI_STATE_SIZE,             48
.equ REGION_DENY_FLOOD,         1
.equ CMD_SET_DEFAULT_FLOOD_SCOPE, 63

.equ FLASH_MOCK_SIZE,           32768
.equ FLASH_WORDS,               8192

    .section .rodata
    .align 4
.Ls_pass_pfx:   .ascii "[PASS] "
.Ls_fail_pfx:   .ascii "[FAIL] "
.Ls_nl:         .ascii "\n"
.Ls_all_ok:     .ascii "=== ALL 17 XTENSA PHASE 2 RS-EXT & BUG-FIX TESTS PASSED ===\n"
.Ls_any_fail:   .ascii "=== SOME XTENSA PHASE 2 RS-EXT TESTS FAILED ===\n"

.Lt1_name:      .asciz "mcrs_v3_cmd_and_acl_page"
.Lt2_name:      .asciz "ack_table_32_slots"
.Lt3_name:      .asciz "flood_guard_dedup_path_short"
.Lt4_name:      .asciz "pass_throttle_10_per_10min"
.Lt5_name:      .asciz "dutycycle_shared_budget"
.Lt6_name:      .asciz "regions_codes_hmac_filter"
.Lt7_name:      .asciz "room_server_post_push_cli"
.Lt8_name:      .asciz "timesync_ed25519_beacon_rtt"
.Lt9_name:      .asciz "bridge_lvsitanos_dedup"
.Lt10_name:     .asciz "mqtt_ws_jwt_ed25519"
.Lt11_name:     .asciz "storage_powerfail_nwrite_rescue"
.Lt12_name:     .asciz "lfs_v1_upstream_key_ed25519"
.Lt13_name:     .asciz "crash_e01_e08_and_noise_floor"
.Lt14_name:     .asciz "lpp_and_i2c_sensors_ina_bme_sht_ds"
.Lt15_name:     .asciz "gps_nmea_coherent_utc_48"
.Lt16_name:     .asciz "ui_btn_and_russian_oled_render"
.Lt17_name:     .asciz "phase2_core_bugfixes_58_50_32_57_49_22_cr"

/* --- Test 1: MCRS v3 vectors --- */
.Lm_ver_exp:    .ascii "v1.18.0-asm"
.Lm_pd_pay:     .ascii "HelloMCRS!"
.Lm_peer6:      .byte 0x11,0x22,0x33,0x44,0x55,0x66
.Lm_qframe:     .byte 0x70, 0x02, 0xAA, 0xBB, 0xCC, 0xDD
.Lm_f_info:     .byte '<', 2, 0, MCRS_OPCODE, MCRS_SUB_INFO
.Lm_f_syncmsg:  .byte '<', 1, 0, CMD_SYNC_NEXT_MESSAGE
.Lm_f_syncpd:   .byte '<', 2, 0, MCRS_OPCODE, MCRS_SUB_SYNC_PEER_DATA
.Lm_f_acl0:     .byte '<', 3, 0, MCRS_OPCODE, MCRS_SUB_ACL_PAGE, 0
.Lm_f_acl20:    .byte '<', 3, 0, MCRS_OPCODE, MCRS_SUB_ACL_PAGE, 20

/* --- Test 6: Region vectors --- */
.Lr_europe:     .ascii "Europe"
.Lr_russia:     .ascii "Russia"
.Lr_omsk:       .ascii "#omsk"

/* --- Test 7: Room CLI vectors --- */
.Lrm_post_cmd:  .ascii "room.post hello room"
.Lrm_post_emp:  .ascii "room.post   "
.Lrm_get_role:  .ascii "get role"
.Lrm_set_rep:   .ascii "set repeat on"
.Lrm_nbrs:      .ascii "neighbors"
.Lrm_exp_ok:    .ascii "OK"
.Lrm_exp_emp:   .ascii "ERR empty message"
.Lrm_exp_role:  .ascii "> room_server"
.Lrm_exp_dep:   .ascii "ERR - repeat now deprecated"
.Lrm_exp_ns:    .ascii "not supported"
.Lrm_msg_txt:   .ascii "Alert!"

/* --- Test 8: TimeSync vectors --- */
.Lts_ctx:       .ascii "meshcore-time/1"
.Lts_nonce:     .byte 0xA1,0xB2,0xC3,0xD4,0xE5,0xF6,0x07,0x18
.Lts_bad_nonce: .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x01
.Lts_clk_sync:  .asciz "clock sync"
    .align 4
.Lts_chan_sec32:
    .byte 0x5d,0x13,0x04,0x3d,0x9a,0x5e,0x61,0xbc,0x61,0xae,0xb6,0x32,0x08,0xf5,0xc6,0x4e
    .zero 16

/* --- Test 9: Bridge vectors --- */
.Lbr_abcde:     .ascii "abcde"
.Lbr_wrong_sec: .ascii "OTHERKEY"

/* --- Test 10: MQTT / WS / JWT vectors --- */
.Lmq_cid:       .ascii "mc-1"
.Lmq_user:      .ascii "u"
.Lmq_pass:      .ascii "p"
.Lmq_topic:     .ascii "a/b"
.Lmq_pay:       .ascii "hi"
.Lmq_exp_pub:   .byte 0x33, 9, 0, 3, 'a', '/', 'b', 0, 7, 'h', 'i'
.Lmq_t1:        .ascii "t"
.Lws_hello:     .ascii "Hello"
.Lws_mask:      .byte 0x37, 0xFA, 0x21, 0x3D
.Lws_exp:       .byte 0x81, 0x85, 0x37, 0xFA, 0x21, 0x3D, 0x7F, 0x9F, 0x4D, 0x51, 0x58
.Ljwt_aud:      .asciz "test.letsmesh.net"
.Ljwt_hdr_exp:  .ascii "eyJhbGciOiJFZDI1NTE5IiwidHlwIjoiSldUIn0."

/* --- Test 11: Storage payloads --- */
.Lst_rec1:      .ascii "SNAPSHOT-ONE-DATA-01"
.Lst_rec2:      .ascii "SNAPSHOT-TWO-DATA-02"
.Lst_rec3:      .ascii "SNAPSHOT-THREE-DATA!"
.Lst_rescue_m:  .ascii "MCRS-LNT"

/* --- Test 12: LittleFS v1 precomputed valid blocks (bs=128, bc=8, root=[2,3], file in blk 4) --- */
.Llfs_sb_blk:
    .byte 0x01,0x00,0x00,0x00, 0x34,0x00,0x00,0x00
    .byte 0xFF,0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF,0xFF
    .byte 0x2E,0x14,0x00,0x08, 0x02,0x00,0x00,0x00
    .byte 0x03,0x00,0x00,0x00, 0x80,0x00,0x00,0x00
    .byte 0x08,0x00,0x00,0x00, 0x01,0x00,0x01,0x00
    .byte 0x6C,0x69,0x74,0x74, 0x6C,0x65,0x66,0x73
    .byte 0x9C,0xFB,0x94,0x8D
.Llfs_rd_blk:
    .byte 0x01,0x00,0x00,0x00, 0x28,0x00,0x00,0x00
    .byte 0xFF,0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF,0xFF
    .byte 0x11,0x08,0x00,0x08, 0x04,0x00,0x00,0x00
    .byte 0x60,0x00,0x00,0x00, 0x5F,0x6D,0x61,0x69
    .byte 0x6E,0x2E,0x69,0x64, 0xFE,0xB4,0x7A,0x4A

/* --- Test 13: Crash format expected strings --- */
.Lcr_exp_none:  .ascii "last reset: none"
.Lcr_exp_e01:   .ascii "last reset: E01 pc=42001234 lr=42005678 r28"
.Lcr_exp_e02:   .ascii "last reset: E02 oom=1024 pc=42001234 lr=42005678 r28"
.Lcr_exp_e08:   .ascii "last reset: E08 pc=00000000 info=00000007 r28"

/* --- Test 14: LPP & I2C Sensor vectors --- */
    .align 4
.Llpp_gps_vec:  .word 550205, 734094, 12050
.Lbme_tp26:
    .byte 0x70,0x6B,0x43,0x67,0x18,0xFC,0x7D,0x8E
    .byte 0x43,0xD6,0xD0,0x0B,0x27,0x0B,0x8C,0x00
    .byte 0xF9,0xFF,0x8C,0x3C,0xF8,0xC6,0x70,0x17
    .byte 0x00,0x4B
.Lbme_hum7:     .byte 0x6D,0x01,0x00,0x14,0x2E,0x03,0x1E
.Lbme_data8:    .byte 0x65,0x5A,0xC0,0x7E,0xED,0x00,0x6D,0x60
.Lsht_ok:       .byte 0x66,0x66,0x93, 0x80,0x00,0xA2
.Lsht_bad:      .byte 0x66,0x66,0x94, 0x80,0x00,0xA2
.Lds_leap:      .byte 0x59,0x59,0x23, 0x05, 0x29,0x02,0x24
.Ldesc_be_neg:  .byte 0xFF,0xCE         /* -50 big-endian i16 */

/* --- Test 15: NMEA GPS vectors --- */
.Lnmea_rmc_ok:  .ascii "$GNRMC,123519.00,A,5501.2345,N,07324.5678,E,0.02,,231026,,,A*5A"
.equ NMEA_RMC_OK_LEN, 63
.Lnmea_rmc_bad: .ascii "$GNRMC,123519.00,A,5501.2345,N,07324.5678,E,0.02,,231026,,,A*5B"
.Lnmea_rmc_inv: .ascii "$GNRMC,123520.00,V,5501.2345,N,07324.5678,E,0.02,,231026,,,N*48"
.equ NMEA_RMC_INV_LEN, 63
.Lnmea_gga_ok:  .ascii "$GNGGA,123520.00,5501.2345,N,07324.5678,E,1,08,0.9,120.5,M,0.0,M,,*4D"
.equ NMEA_GGA_OK_LEN, 69

/* --- Test 17: Phase 2 core bug-fix strings --- */
.Lb17_set_gp:   .asciz "set guest.password secret"
.Lb17_clr_gp:   .asciz "set guest.password"
.Lb17_get_gp:   .asciz "get guest.password"
.Lb17_set_oi:   .asciz "set owner.info Line1|Line2"
.Lb17_clr_oi:   .asciz "set owner.info"
.Lb17_get_oi:   .asciz "get owner.info"
.Lb17_mcrs:     .asciz "mcrs"
.Lb17_fw:       .asciz "fw"
.Lb17_ss_bad:   .asciz "set seen.size 100"
.Lb17_ss_ok:    .asciz "set seen.size 256"
.Lb17_gs:       .asciz "get seen.size"
.Lb17_gs_exp:   .asciz "> 256"
.Lb17_sft_ok:   .asciz "set flood.ttl 12"
.Lb17_gft:      .asciz "get flood.ttl"
.Lb17_gft_exp:  .asciz "> 12"
.Lb17_empty_g:  .asciz "> "

    .bss
    .align 4
g_fail_count:   .space 4
g_node:         .space NODE_STRUCT_SIZE
g_pkt1:         .space PKT_STRUCT_SIZE
g_pkt2:         .space PKT_STRUCT_SIZE
g_seen:         .space SEEN_STRUCT_SIZE
g_ack_tbl:      .space ACK_TBL_SIZE
g_fg:           .space FG_STATE_SIZE
g_duty:         .space DUTY_STATE_SIZE
g_regt:         .space REGT_SIZE
g_room:         .space ROOM_STATE_SIZE
g_bridge1:      .space BR_STATE_SIZE
g_bridge2:      .space BR_STATE_SIZE
g_mqc:          .space MQC_SIZE
g_log_st:       .space LOG_STATE_SIZE
g_crash:        .space CRASH_REC_SIZE
g_nf:           .space NF_STATE_SIZE
g_gps:          .space GPS_STATE_SIZE
g_ui:           .space UI_STATE_SIZE
g_rcfg:         .space RCFG_STRUCT_SIZE

g_seed:         .space 32
g_pub:          .space 32
g_prv:          .space 64
g_pub2:         .space 32
g_prv2:         .space 64
g_sig:          .space 64
g_tok:          .space 96
g_buf1:         .space 512
g_buf2:         .space 512
g_buf3:         .space 512
g_fb1:          .space 1024
g_fb2:          .space 1024
g_i32_out:      .space 16

/* NOR Flash Mock (32 KiB) with per-word nWRITE counter & fault injection */
g_flash_mem:    .space FLASH_MOCK_SIZE
g_flash_nwr:    .space FLASH_WORDS      /* 1 byte per 4B word */
g_flash_max_nw: .space 4                /* max nWRITE seen across any word */
g_flash_fail_r: .space 4                /* if != 0, fail reads matching addr (or -1=all) */
g_flash_fail_w: .space 4                /* countdown: fail write when reaches 1 */
g_flash_erases: .space 4                /* count of erase calls */
g_flash_ops:    .space 16               /* FlashOps vtable */

/* LittleFS v1 RAM image (1024B = 8 blocks x 128B) */
g_lfs_img:      .space 1024

    .text

/* ----------------------------------------------------------------------------
 * Linux Xtensa entry point `_start`
 * ---------------------------------------------------------------------------- */
    .align 4
    .global _start
    .type _start, @function
_start:
    movi    a8, -16
    and     sp, sp, a8
    addi    sp, sp, -32
    call8   run_all_tests
    mov     a6, a10
    movi    a2, 118                 /* SYS_exit */
    syscall
    .size _start, .- _start

/* ----------------------------------------------------------------------------
 * Helpers: write_str, strlen, memeq, memzero, memcpy, report_test, hex_val
 * ---------------------------------------------------------------------------- */
    .align 4
    .type write_str, @function
write_str:
    entry   sp, 16
    mov     a4, a3
    mov     a3, a2
    movi    a6, 1
    movi    a2, 13                  /* SYS_write */
    syscall
    retw.n
    .size write_str, .-write_str

    .align 4
    .type str_len, @function
str_len:
    entry   sp, 16
    movi    a3, 0
.Lsl_lp:
    add     a4, a2, a3
    l8ui    a5, a4, 0
    beqz    a5, .Lsl_dn
    addi    a3, a3, 1
    j       .Lsl_lp
.Lsl_dn:
    mov     a2, a3
    retw.n
    .size str_len, .-str_len

    .align 4
    .type report_test, @function
report_test:
    entry   sp, 32
    bnez    a3, .Lrt_pass
    movi    a8, g_fail_count
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
    movi    a10, .Ls_fail_pfx
    j       .Lrt_pr
.Lrt_pass:
    movi    a10, .Ls_pass_pfx
.Lrt_pr:
    movi    a11, 7
    call8   write_str
    mov     a10, a2
    call8   str_len
    mov     a11, a10
    mov     a10, a2
    call8   write_str
    movi    a10, .Ls_nl
    movi    a11, 1
    call8   write_str
    retw.n
    .size report_test, .-report_test

    .align 4
    .type memzero, @function
memzero:
    entry   sp, 16
    movi    a4, 0
.Lmz_lp:
    beqz    a3, .Lmz_dn
    s8i     a4, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, -1
    j       .Lmz_lp
.Lmz_dn:
    retw.n
    .size memzero, .-memzero

    .align 4
    .type memcopy, @function
memcopy:
    /* a2=dst, a3=src, a4=len */
    entry   sp, 16
.Lmcp_lp:
    beqz    a4, .Lmcp_dn
    l8ui    a5, a3, 0
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lmcp_lp
.Lmcp_dn:
    retw.n
    .size memcopy, .-memcopy

    .align 4
    .type memeq, @function
memeq:
    /* a2=p1, a3=p2, a4=len -> 1 eq, 0 neq */
    entry   sp, 16
.Lme_lp:
    beqz    a4, .Lme_ok
    l8ui    a5, a2, 0
    l8ui    a6, a3, 0
    bne     a5, a6, .Lme_no
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lme_lp
.Lme_ok:
    movi    a2, 1
    retw.n
.Lme_no:
    movi    a2, 0
    retw.n
    .size memeq, .-memeq

    .align 4
    .type hex_nibble, @function
hex_nibble:
    entry   sp, 16
    movi    a8, '0'
    bltu    a2, a8, .Lhn_bad
    movi    a8, '9'
    bltu    a8, a2, .Lhn_up
    addi    a2, a2, -'0'
    retw.n
.Lhn_up:
    movi    a8, 'A'
    bltu    a2, a8, .Lhn_bad
    movi    a8, 'F'
    bltu    a8, a2, .Lhn_lo
    addi    a2, a2, -('A' - 10)
    retw.n
.Lhn_lo:
    movi    a8, 'a'
    bltu    a2, a8, .Lhn_bad
    movi    a8, 'f'
    bltu    a8, a2, .Lhn_bad
    addi    a2, a2, -('a' - 10)
    retw.n
.Lhn_bad:
    movi    a2, -1
    retw.n
    .size hex_nibble, .-hex_nibble

/* Helper: derive deterministic Ed25519 keypair from byte tag a2 into g_prv/g_pub */
    .align 4
    .type init_test_keypair, @function
init_test_keypair:
    entry   sp, 32
    movi    a4, g_seed
    movi    a5, 0
.Litk_lp:
    add     a6, a5, a2
    add     a7, a4, a5
    s8i     a6, a7, 0
    addi    a5, a5, 1
    movi    a8, 32
    bltu    a5, a8, .Litk_lp
    movi    a10, g_seed
    movi    a11, g_prv
    movi    a12, g_pub
    call8   mc_ed25519_from_seed
    retw.n
    .size init_test_keypair, .-init_test_keypair

/* ============================================================================
 * NOR Flash Mock (models 1->0 bit transitions, per-word nWRITE tracking, faults)
 * ============================================================================ */
    .align 4
    .type mock_flash_reset, @function
mock_flash_reset:
    entry   sp, 32
    movi    a4, g_flash_mem
    movi    a5, 0xFF
    movi    a6, FLASH_MOCK_SIZE
.Lmfr_ff:
    s8i     a5, a4, 0
    addi    a4, a4, 1
    addi    a6, a6, -1
    bnez    a6, .Lmfr_ff

    movi    a10, g_flash_nwr
    movi    a11, FLASH_WORDS
    call8   memzero

    movi    a4, 0
    movi    a5, g_flash_max_nw; s32i a4, a5, 0
    movi    a5, g_flash_fail_r; s32i a4, a5, 0
    movi    a5, g_flash_fail_w; s32i a4, a5, 0
    movi    a5, g_flash_erases; s32i a4, a5, 0

    movi    a5, g_flash_ops
    movi    a6, mock_flash_read;  s32i a6, a5, 0
    movi    a6, mock_flash_write; s32i a6, a5, 4
    movi    a6, mock_flash_erase; s32i a6, a5, 8
    movi    a6, g_flash_mem;      s32i a6, a5, 12
    retw.n
    .size mock_flash_reset, .-mock_flash_reset

    .align 4
    .type mock_flash_read, @function
mock_flash_read:
    /* a2=ctx, a3=addr, a4=dst, a5=len -> 1=ok, 0=err */
    entry   sp, 16
    movi    a8, FLASH_MOCK_SIZE
    add     a9, a3, a5
    bltu    a8, a9, .Lmfrd_err
    movi    a8, g_flash_fail_r
    l32i    a8, a8, 0
    beqz    a8, .Lmfrd_go
    movi    a9, -1
    beq     a8, a9, .Lmfrd_err
    /* Fail if [addr, addr+len) contains fail_r address */
    bltu    a8, a3, .Lmfrd_go
    add     a9, a3, a5
    bgeu    a8, a9, .Lmfrd_go
    j       .Lmfrd_err
.Lmfrd_go:
    add     a8, a2, a3
.Lmfrd_cp:
    beqz    a5, .Lmfrd_ok
    l8ui    a9, a8, 0
    s8i     a9, a4, 0
    addi    a8, a8, 1
    addi    a4, a4, 1
    addi    a5, a5, -1
    j       .Lmfrd_cp
.Lmfrd_ok:
    movi    a2, 1
    retw.n
.Lmfrd_err:
    movi    a2, 0
    retw.n
    .size mock_flash_read, .-mock_flash_read

    .align 4
    .type mock_flash_write, @function
mock_flash_write:
    /* a2=ctx, a3=addr, a4=src, a5=len -> 1=ok, 0=err */
    entry   sp, 16
    movi    a8, FLASH_MOCK_SIZE
    add     a9, a3, a5
    bltu    a8, a9, .Lmfwr_err

    /* Check write fault countdown */
    movi    a8, g_flash_fail_w
    l32i    a9, a8, 0
    beqz    a9, .Lmfwr_nwr
    addi    a9, a9, -1
    s32i    a9, a8, 0
    beqz    a9, .Lmfwr_err          /* tripped! */

.Lmfwr_nwr:
    /* Count 4-byte word writes in [addr, addr+len) */
    beqz    a5, .Lmfwr_ok
    srli    a8, a3, 2               /* start word */
    add     a9, a3, a5
    addi    a9, a9, -1
    srli    a9, a9, 2               /* end word inclusive */
    movi    a10, g_flash_nwr
    movi    a11, g_flash_max_nw
    l32i    a12, a11, 0
.Lmfwr_wc:
    bltu    a9, a8, .Lmfwr_do
    add     a13, a10, a8
    l8ui    a14, a13, 0
    addi    a14, a14, 1
    s8i     a14, a13, 0
    bgeu    a12, a14, .Lmfwr_wnext
    mov     a12, a14
    s32i    a12, a11, 0
.Lmfwr_wnext:
    addi    a8, a8, 1
    j       .Lmfwr_wc

.Lmfwr_do:
    /* NOR flash semantics: dst[i] &= src[i] (only 1->0 transitions!) */
    add     a8, a2, a3
.Lmfwr_cp:
    beqz    a5, .Lmfwr_ok
    l8ui    a9, a8, 0
    l8ui    a10, a4, 0
    and     a9, a9, a10
    s8i     a9, a8, 0
    addi    a8, a8, 1
    addi    a4, a4, 1
    addi    a5, a5, -1
    j       .Lmfwr_cp
.Lmfwr_ok:
    movi    a2, 1
    retw.n
.Lmfwr_err:
    movi    a2, 0
    retw.n
    .size mock_flash_write, .-mock_flash_write

    .align 4
    .type mock_flash_erase, @function
mock_flash_erase:
    /* a2=ctx, a3=addr, a4=len -> 1=ok, 0=err */
    entry   sp, 16
    movi    a8, FLASH_MOCK_SIZE
    add     a9, a3, a4
    bltu    a8, a9, .Lmfer_err
    movi    a8, g_flash_erases
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0

    add     a8, a2, a3
    movi    a9, 0xFF
    mov     a10, a4
.Lmfer_ff:
    beqz    a10, .Lmfer_nwr
    s8i     a9, a8, 0
    addi    a8, a8, 1
    addi    a10, a10, -1
    j       .Lmfer_ff

.Lmfer_nwr:
    srli    a8, a3, 2
    srli    a9, a4, 2
    movi    a10, g_flash_nwr
    movi    a11, 0
.Lmfer_zc:
    beqz    a9, .Lmfer_ok
    add     a12, a10, a8
    s8i     a11, a12, 0
    addi    a8, a8, 1
    addi    a9, a9, -1
    j       .Lmfer_zc
.Lmfer_ok:
    movi    a2, 1
    retw.n
.Lmfer_err:
    movi    a2, 0
    retw.n
    .size mock_flash_erase, .-mock_flash_erase


/* ============================================================================
 * TEST 1: MCRS v3 (`0x70`) via companion.S + SUB_ACL_PAGE (#31)
 * ============================================================================ */
    .align 4
    .type test_mcrs_v3_cmd, @function
test_mcrs_v3_cmd:
    entry   sp, 64

    movi    a10, g_node; movi a11, NODE_STRUCT_SIZE; call8 memzero
    movi    a10, 0x10; call8 init_test_keypair
    movi    a10, g_node; movi a11, g_prv; movi a12, 64; call8 memcopy
    movi    a10, g_node + NODE_OFF_PUB_KEY; movi a11, g_pub; movi a12, 32; call8 memcopy
    movi    a4, g_node
    movi    a5, MC_ADV_TYPE_CHAT;   s8i a5, a4, NODE_OFF_ROLE
    movi    a5, BOARD_HELTEC_V4;    s8i a5, a4, NODE_OFF_BOARD_ID
    movi    a5, 12345;              s32i a5, a4, NODE_OFF_UPTIME_MS

    /* 1a. Framed SUB_INFO via mc_companion_handle_frame */
    movi    a10, g_node
    movi    a11, .Lm_f_info
    movi    a12, 5
    movi    a13, g_buf1
    movi    a14, 256
    call8   mc_companion_handle_frame
    movi    a8, 28                  /* 3B hdr + 25B body */
    bne     a10, a8, .Lt1_fail
    movi    a4, g_buf1
    l8ui    a8, a4, 0; movi a9, '>'; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 1; movi a9, 25;  bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 3; movi a9, MCRS_OPCODE; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 4; bnez a8, .Lt1_fail
    l8ui    a8, a4, 5; movi a9, MCRS_VERSION; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 6; movi a9, MCRS_BOARD_HELTEC_V4; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 7; movi a9, MCRS_ROLE_COMPANION;  bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 8; movi a9, 28;  bne a8, a9, .Lt1_fail
    movi    a10, g_buf1 + 17; movi a11, .Lm_ver_exp; movi a12, 11; call8 memeq
    beqz    a10, .Lt1_fail

    /* 1b. SUB_SEND_PEER_DATA (10B payload) via mc_companion_handle_frame */
    movi    a4, g_buf2
    movi    a8, '<'; s8i a8, a4, 0
    movi    a8, 25;  s8i a8, a4, 1   /* 15 + 10 = 25 */
    movi    a8, 0;   s8i a8, a4, 2
    movi    a8, MCRS_OPCODE; s8i a8, a4, 3
    movi    a8, MCRS_SUB_SEND_PEER_DATA; s8i a8, a4, 4
    movi    a8, 0;   s8i a8, a4, 5   /* attempt = 0 */
    movi    a8, 0x78; s8i a8, a4, 6  /* ts = 0x12345678 */
    movi    a8, 0x56; s8i a8, a4, 7
    movi    a8, 0x34; s8i a8, a4, 8
    movi    a8, 0x12; s8i a8, a4, 9
    movi    a10, g_buf2 + 10; movi a11, .Lm_peer6; movi a12, 6; call8 memcopy
    movi    a8, 0x34; s8i a8, a4, 16 /* app_id = 0x1234 LE */
    movi    a8, 0x12; s8i a8, a4, 17
    movi    a10, g_buf2 + 18; movi a11, .Lm_pd_pay; movi a12, 10; call8 memcopy

    movi    a10, g_node; movi a11, g_buf2; movi a12, 28
    movi    a13, g_buf1; movi a14, 256
    call8   mc_companion_handle_frame
    movi    a8, 14                  /* 3B hdr + 11B reply */
    bne     a10, a8, .Lt1_fail
    movi    a4, g_buf1
    l8ui    a8, a4, 3; movi a9, MCRS_OPCODE; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 4; movi a9, MCRS_SUB_SEND_PEER_DATA; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 5; movi a9, 1; bne a8, a9, .Lt1_fail
    /* Extract returned ACK (LE) from g_buf1[6..9] and match in g_mcrs_ack_table */
    l8ui    a5, a4, 6
    l8ui    a8, a4, 7;  slli a8, a8, 8;  or a5, a5, a8
    l8ui    a8, a4, 8;  slli a8, a8, 16; or a5, a5, a8
    l8ui    a8, a4, 9;  slli a8, a8, 24; or a5, a5, a8
    movi    a10, g_mcrs_ack_table; mov a11, a5; movi a12, 0; movi a13, 0
    call8   mc_ack_table_match
    movi    a8, 1
    bne     a10, a8, .Lt1_fail

    /* Decrypt g_mcrs_last_dgram with REAL mc_mac_then_decrypt and check MC_TXT_TYPE_PEER_DATA=0x38 */
    movi    a10, g_node             /* secret32 = prv[0..31] */
    movi    a11, g_buf3
    movi    a12, g_mcrs_last_dgram
    movi    a8, g_mcrs_last_dgram_len
    l32i    a13, a8, 0
    call8   mc_mac_then_decrypt
    movi    a8, 18
    bltu    a10, a8, .Lt1_fail
    movi    a4, g_buf3
    l8ui    a8, a4, 4; movi a9, MC_TXT_TYPE_PEER_DATA; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 5; movi a9, 0x34; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 6; movi a9, 0x12; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 7; movi a9, 10;   bne a8, a9, .Lt1_fail
    movi    a10, g_buf3 + 8; movi a11, .Lm_pd_pay; movi a12, 10; call8 memeq
    beqz    a10, .Lt1_fail

    /* 1c. Reject payload_len = 151 (>150B max!) */
    movi    a10, g_node; movi a11, g_buf2 + 3; movi a12, 15 + 151
    movi    a13, g_buf1; movi a14, 256
    call8   mc_mcrs_handle_cmd
    movi    a8, 2; bne a10, a8, .Lt1_fail
    movi    a4, g_buf1
    l8ui    a8, a4, 0; movi a9, RESP_CODE_ERR; bne a8, a9, .Lt1_fail

    /* 1d. SUB_SYNC_PEER_DATA does not pollute CMD_SYNC_NEXT_MESSAGE */
    movi    a10, .Lm_qframe; movi a11, 6; call8 mc_mcrs_queue_peer_data
    movi    a8, 1; bne a10, a8, .Lt1_fail
    movi    a10, g_node; movi a11, .Lm_f_syncmsg; movi a12, 4
    movi    a13, g_buf1; movi a14, 256
    call8   mc_companion_handle_frame
    movi    a4, g_buf1
    l8ui    a8, a4, 3; movi a9, RESP_CODE_NO_MORE_MSGS; bne a8, a9, .Lt1_fail
    /* Now pop via SUB_SYNC_PEER_DATA */
    movi    a10, g_node; movi a11, .Lm_f_syncpd; movi a12, 5
    movi    a13, g_buf1; movi a14, 256
    call8   mc_companion_handle_frame
    movi    a8, 9; bne a10, a8, .Lt1_fail
    movi    a10, g_buf1 + 3; movi a11, .Lm_qframe; movi a12, 6; call8 memeq
    beqz    a10, .Lt1_fail
    /* Second SUB_SYNC_PEER_DATA returns empty [0x70, 0x02] */
    movi    a10, g_node; movi a11, .Lm_f_syncpd; movi a12, 5
    movi    a13, g_buf1; movi a14, 256
    call8   mc_companion_handle_frame
    movi    a8, 5; bne a10, a8, .Lt1_fail

    /* 1e. SUB_ACL_PAGE (#31): 25 entries -> page 0 (20 rows), page 20 (5 rows) */
    call8   mc_mcrs_acl_clear
    movi    a4, 0
.Lt1_acl_add:
    movi    a5, g_buf3
    s8i     a4, a5, 0
    movi    a8, 0xA0; s8i a8, a5, 1; s8i a8, a5, 2
    s8i     a8, a5, 3; s8i a8, a5, 4; s8i a4, a5, 5
    movi    a10, g_buf3
    addi    a11, a4, 1              /* non-zero perm */
    call8   mc_mcrs_acl_add
    beqz    a10, .Lt1_fail
    addi    a4, a4, 1
    movi    a8, 25
    bltu    a4, a8, .Lt1_acl_add

    /* Page 0: total=25, returned=20, len = 3 + 4 + 20*7 = 147 */
    movi    a10, g_node; movi a11, .Lm_f_acl0; movi a12, 6
    movi    a13, g_buf1; movi a14, 256
    call8   mc_companion_handle_frame
    movi    a8, 147; bne a10, a8, .Lt1_fail
    movi    a4, g_buf1
    l8ui    a8, a4, 5; movi a9, 25; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 6; movi a9, 20; bne a8, a9, .Lt1_fail

    /* Page 20: total=25, returned=5, len = 3 + 4 + 5*7 = 42, last row idx=24 */
    movi    a10, g_node; movi a11, .Lm_f_acl20; movi a12, 6
    movi    a13, g_buf1; movi a14, 256
    call8   mc_companion_handle_frame
    movi    a8, 42; bne a10, a8, .Lt1_fail
    movi    a4, g_buf1
    l8ui    a8, a4, 5; movi a9, 25; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 6; movi a9, 5;  bne a8, a9, .Lt1_fail
    /* 5th row (index 4) starts at offset 3+4+28 = 35 -> pub[0]=24, perm=25 */
    l8ui    a8, a4, 35; movi a9, 24; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, 41; movi a9, 25; bne a8, a9, .Lt1_fail

    movi    a2, 1
    retw.n
.Lt1_fail:
    movi    a2, 0
    retw.n
    .size test_mcrs_v3_cmd, .-test_mcrs_v3_cmd


/* ============================================================================
 * TEST 2: 32-Slot ACK Table (8 primary + 24 overflow)
 * ============================================================================ */
    .align 4
    .type test_ack_table_32_slots, @function
test_ack_table_32_slots:
    entry   sp, 32

    movi    a10, g_ack_tbl; movi a11, ACK_TBL_SIZE; call8 memzero
    movi    a4, 0
.Lt2_add32:
    movi    a10, g_ack_tbl
    movi    a11, 0x1001
    add     a11, a11, a4
    movi    a12, 5000
    add     a12, a12, a4
    movi    a13, .Lm_peer6
    call8   mc_ack_table_add
    addi    a4, a4, 1
    movi    a8, 32
    bltu    a4, a8, .Lt2_add32

    /* Match ALL 32 ACKs */
    movi    a4, 0
.Lt2_m32:
    movi    a10, g_ack_tbl
    movi    a11, 0x1001
    add     a11, a11, a4
    movi    a12, g_i32_out
    movi    a13, 0
    call8   mc_ack_table_match
    movi    a8, 1; bne a10, a8, .Lt2_fail
    movi    a8, g_i32_out
    l32i    a8, a8, 0
    movi    a9, 5000; add a9, a9, a4
    bne     a8, a9, .Lt2_fail
    addi    a4, a4, 1
    movi    a8, 32
    bltu    a4, a8, .Lt2_m32

    /* Re-matching consumed ACK returns 0 */
    movi    a10, g_ack_tbl; movi a11, 0x1001; movi a12, 0; movi a13, 0
    call8   mc_ack_table_match
    bnez    a10, .Lt2_fail

    /* Fill 33 ACKs -> 33rd evicts oldest overflow (slot 8 = 0x2009) */
    movi    a10, g_ack_tbl; movi a11, ACK_TBL_SIZE; call8 memzero
    movi    a4, 0
.Lt2_add33:
    movi    a10, g_ack_tbl
    movi    a11, 0x2001; add a11, a11, a4
    movi    a12, 100
    movi    a13, 0
    call8   mc_ack_table_add
    addi    a4, a4, 1
    movi    a8, 33
    bltu    a4, a8, .Lt2_add33

    movi    a10, g_ack_tbl; movi a11, 0x2001; movi a12, 0; movi a13, 0
    call8   mc_ack_table_match
    bnez    a10, .Lt2_fail          /* oldest entry evicted from overflow ring */
    movi    a10, g_ack_tbl; movi a11, 0x2021; movi a12, 0; movi a13, 0
    call8   mc_ack_table_match
    movi    a8, 1; bne a10, a8, .Lt2_fail
    movi    a10, g_ack_tbl; movi a11, 0x2002; movi a12, 0; movi a13, 0
    call8   mc_ack_table_match
    movi    a8, 1; bne a10, a8, .Lt2_fail

    movi    a2, 1
    retw.n
.Lt2_fail:
    movi    a2, 0
    retw.n
    .size test_ack_table_32_slots, .-test_ack_table_32_slots


/* ============================================================================
 * TEST 3: Flood Guard (32-pkt dedup + 20s PATH+ACK + <=2-hop/180s short route)
 * ============================================================================ */
    .align 4
    .type test_flood_guard, @function
test_flood_guard:
    entry   sp, 32

    movi    a10, g_fg; movi a11, FG_STATE_SIZE; call8 memzero

    /* op=0: first insert returns 0 (new), duplicate returns 1 (dup) */
    movi    a10, g_fg; movi a11, 0; movi a12, .Lm_peer6
    movi    a13, 1000; movi a14, .Lm_pd_pay; movi a15, (0x0042 << 16) | 10
    call8   mc_flood_guard_check
    bnez    a10, .Lt3_fail

    movi    a10, g_fg; movi a11, 0; movi a12, .Lm_peer6
    movi    a13, 1000; movi a14, .Lm_pd_pay; movi a15, (0x0042 << 16) | 10
    call8   mc_flood_guard_check
    movi    a8, 1; bne a10, a8, .Lt3_fail

    /* Insert 32 more distinct timestamps -> evicts ts=1000 from 32-entry ring */
    movi    a4, 1
.Lt3_ring:
    movi    a10, g_fg; movi a11, 0; movi a12, .Lm_peer6
    movi    a13, 1000; add a13, a13, a4
    movi    a14, .Lm_pd_pay; movi a15, (0x0042 << 16) | 10
    call8   mc_flood_guard_check
    bnez    a10, .Lt3_fail
    addi    a4, a4, 1
    movi    a8, 33
    bltu    a4, a8, .Lt3_ring

    /* Original ts=1000 is now evicted -> returns 0 (new) again */
    movi    a10, g_fg; movi a11, 0; movi a12, .Lm_peer6
    movi    a13, 1000; movi a14, .Lm_pd_pay; movi a15, (0x0042 << 16) | 10
    call8   mc_flood_guard_check
    bnez    a10, .Lt3_fail

    /* op=1: 20s PATH+ACK rate limit */
    movi    a10, g_fg; movi a11, 1; movi a12, .Lm_peer6; movi a13, 1000
    call8   mc_flood_guard_check
    movi    a8, 1; bne a10, a8, .Lt3_fail
    movi    a10, g_fg; movi a11, 1; movi a12, .Lm_peer6; movi a13, 15000
    call8   mc_flood_guard_check
    bnez    a10, .Lt3_fail          /* < 20s blocked */
    movi    a10, g_fg; movi a11, 1; movi a12, .Lm_peer6; movi a13, 21000
    call8   mc_flood_guard_check
    movi    a8, 1; bne a10, a8, .Lt3_fail

    /* op=2 & op=3: <=2-hop / 180s short-route guard */
    movi    a10, g_fg; movi a11, 2; movi a12, .Lm_peer6
    movi    a13, 50000; movi a14, 1 /* 1-hop confirmed */
    call8   mc_flood_guard_check
    movi    a10, g_fg; movi a11, 3; movi a12, .Lm_peer6
    movi    a13, 100000; movi a14, 4 /* +50s < 180s, worse 4 hops -> KEEP (1) */
    call8   mc_flood_guard_check
    movi    a8, 1; bne a10, a8, .Lt3_fail
    movi    a10, g_fg; movi a11, 3; movi a12, .Lm_peer6
    movi    a13, 100000; movi a14, 1 /* equal 1 hop -> accept (0) */
    call8   mc_flood_guard_check
    bnez    a10, .Lt3_fail
    movi    a10, g_fg; movi a11, 3; movi a12, .Lm_peer6
    movi    a13, 231000; movi a14, 4 /* +181s >= 180s -> expired, accept (0) */
    call8   mc_flood_guard_check
    bnez    a10, .Lt3_fail

    movi    a2, 1
    retw.n
.Lt3_fail:
    movi    a2, 0
    retw.n
    .size test_flood_guard, .-test_flood_guard


/* ============================================================================
 * TEST 4: Password Brute-Force Throttle (10 bad / 10 min)
 * ============================================================================ */
    .align 4
    .type test_pass_throttle, @function
test_pass_throttle:
    entry   sp, 32

    movi    a10, g_node; movi a11, NODE_STRUCT_SIZE; call8 memzero
    movi    a4, 0
.Lt4_lp:
    movi    a10, g_node
    movi    a11, 10000
    slli    a8, a4, 10
    add     a11, a11, a8
    movi    a12, 1                  /* bad password */
    call8   mc_pass_throttle_check
    movi    a8, 1; bne a10, a8, .Lt4_fail
    addi    a4, a4, 1
    movi    a8, 9
    bltu    a4, a8, .Lt4_lp

    /* 10th bad password triggers lockout (returns 0) */
    movi    a10, g_node; movi a11, 20000; movi a12, 1
    call8   mc_pass_throttle_check
    bnez    a10, .Lt4_fail

    /* Query inside 600,000ms window -> still blocked (0) */
    movi    a10, g_node; movi a11, 500000; movi a12, 0
    call8   mc_pass_throttle_check
    bnez    a10, .Lt4_fail

    /* Query after 10 min (10000 + 600000 = 610000) -> unlocked (1) */
    movi    a10, g_node; movi a11, 610000; movi a12, 0
    call8   mc_pass_throttle_check
    movi    a8, 1; bne a10, a8, .Lt4_fail

    movi    a2, 1
    retw.n
.Lt4_fail:
    movi    a2, 0
    retw.n
    .size test_pass_throttle, .-test_pass_throttle


/* ============================================================================
 * TEST 5: Shared Repeater + Room Duty-Cycle Budget (factor 1..99 #23/#28)
 * ============================================================================ */
    .align 4
    .type test_dutycycle_shared, @function
test_dutycycle_shared:
    entry   sp, 32

    movi    a10, g_duty; movi a11, DUTY_STATE_SIZE; call8 memzero
    /* 1st TX: 250 ms at factor=99 (1%) -> allowed (0) */
    movi    a10, g_duty; movi a11, 1000; movi a12, 250; movi a13, 99
    call8   mc_dutycycle_allow
    bnez    a10, .Lt5_fail

    /* Immediate 2nd TX on SAME shared DutyState -> wait = 250 * 100 = 25000 ms */
    movi    a10, g_duty; movi a11, 1000; movi a12, 100; movi a13, 99
    call8   mc_dutycycle_allow
    movi    a8, 25000; bne a10, a8, .Lt5_fail

    /* After +10000 ms (t=11000) -> wait = 15000 ms */
    movi    a10, g_duty; movi a11, 11000; movi a12, 100; movi a13, 99
    call8   mc_dutycycle_allow
    movi    a8, 15000; bne a10, a8, .Lt5_fail

    /* After +25000 ms (t=26000) -> allowed (0) */
    movi    a10, g_duty; movi a11, 26000; movi a12, 100; movi a13, 99
    call8   mc_dutycycle_allow
    bnez    a10, .Lt5_fail

    movi    a2, 1
    retw.n
.Lt5_fail:
    movi    a2, 0
    retw.n
    .size test_dutycycle_shared, .-test_dutycycle_shared


/* ============================================================================
 * TEST 6: Regions (Europe=0xA347, Russia=0x4068, #omsk HMAC=0x934B, Filter)
 * ============================================================================ */
    .align 4
    .type test_regions_vectors, @function
test_regions_vectors:
    entry   sp, 32

    movi    a10, .Lr_europe; movi a11, 6
    call8   mc_region_transport_code
    movi    a8, 0xA347; bne a10, a8, .Lt6_fail

    movi    a10, .Lr_russia; movi a11, 6
    call8   mc_region_transport_code
    movi    a8, 0x4068; bne a10, a8, .Lt6_fail

    /* #omsk TransportKey HMAC on ADVERT payload [0..120] == 0x934B */
    movi    a10, .Lr_omsk; movi a11, 5; movi a12, g_buf1
    call8   mc_region_transport_key
    movi    a10, g_pkt1; movi a11, PKT_STRUCT_SIZE; call8 memzero
    movi    a4, g_pkt1
    movi    a8, (MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD
    s8i     a8, a4, PKT_OFF_HEADER
    movi    a8, 120; s16i a8, a4, PKT_OFF_PAYLOAD_LEN
    movi    a5, 0
.Lt6_fill:
    addi    a6, a4, PKT_OFF_PAYLOAD
    add     a6, a6, a5
    s8i     a5, a6, 0
    addi    a5, a5, 1
    movi    a8, 120
    bltu    a5, a8, .Lt6_fill

    movi    a10, g_buf1; movi a11, g_pkt1
    call8   mc_region_packet_code
    movi    a8, 0x934B; bne a10, a8, .Lt6_fail

    /* Region filter: deny wildcard, allow 0x4068 (Russia), deny 0xA347 (Europe) */
    movi    a10, g_regt; movi a11, REGT_SIZE; call8 memzero
    movi    a4, g_regt
    movi    a8, REGION_DENY_FLOOD; s32i a8, a4, 0  /* wildcard denied */
    movi    a8, 2; s32i a8, a4, 4                  /* 2 entries */
    movi    a8, 0x4068; s16i a8, a4, 8
    movi    a8, 0;      s8i  a8, a4, 10            /* allow */
    movi    a8, 0xA347; s16i a8, a4, 12
    movi    a8, REGION_DENY_FLOOD; s8i a8, a4, 14  /* deny */

    movi    a10, g_regt; movi a11, 0;      call8 mc_region_filter_check
    bnez    a10, .Lt6_fail
    movi    a10, g_regt; movi a11, 0x4068; call8 mc_region_filter_check
    movi    a8, 1; bne a10, a8, .Lt6_fail
    movi    a10, g_regt; movi a11, 0xA347; call8 mc_region_filter_check
    bnez    a10, .Lt6_fail

    movi    a2, 1
    retw.n
.Lt6_fail:
    movi    a2, 0
    retw.n
    .size test_regions_vectors, .-test_regions_vectors


/* ============================================================================
 * TEST 7: Room Server (CLI + post ring + subscriber push + ACK)
 * ============================================================================ */
    .align 4
    .type test_room_server, @function
test_room_server:
    entry   sp, 32

    movi    a10, g_room; movi a11, ROOM_STATE_SIZE; call8 memzero
    movi    a10, g_room + ROOM_OFF_PUB; movi a11, g_pub; movi a12, 32; call8 memcopy

    /* Add subscriber 0 with distinct pub prefix [0x99..] */
    movi    a4, g_room
    movi    a8, 1; s32i a8, a4, ROOM_OFF_SUB_CNT
    movi    a8, 0x99
    s8i     a8, a4, ROOM_OFF_SUBS + 0
    s8i     a8, a4, ROOM_OFF_SUBS + 1
    s8i     a8, a4, ROOM_OFF_SUBS + 2
    s8i     a8, a4, ROOM_OFF_SUBS + 3
    s8i     a8, a4, ROOM_OFF_SUBS + 4
    s8i     a8, a4, ROOM_OFF_SUBS + 5

    /* CLI: "get role" -> "> room_server" */
    movi    a10, g_room; movi a11, 1700000000
    movi    a12, .Lrm_get_role; movi a13, 8; movi a14, g_buf1; movi a15, 128
    call8   mc_room_cli
    movi    a8, 13; bne a10, a8, .Lt7_fail
    movi    a10, g_buf1; movi a11, .Lrm_exp_role; movi a12, 13; call8 memeq
    beqz    a10, .Lt7_fail

    /* CLI: "set repeat on" -> deprecated, "neighbors" -> not supported */
    movi    a10, g_room; movi a11, 1700000000
    movi    a12, .Lrm_set_rep; movi a13, 13; movi a14, g_buf1; movi a15, 128
    call8   mc_room_cli
    movi    a8, 27; bne a10, a8, .Lt7_fail
    movi    a10, g_buf1; movi a11, .Lrm_exp_dep; movi a12, 27; call8 memeq
    beqz    a10, .Lt7_fail

    movi    a10, g_room; movi a11, 1700000000
    movi    a12, .Lrm_nbrs; movi a13, 9; movi a14, g_buf1; movi a15, 128
    call8   mc_room_cli
    movi    a8, 13; bne a10, a8, .Lt7_fail
    movi    a10, g_buf1; movi a11, .Lrm_exp_ns; movi a12, 13; call8 memeq
    beqz    a10, .Lt7_fail

    /* CLI: empty "room.post   " -> "ERR empty message" */
    movi    a10, g_room; movi a11, 1700000000
    movi    a12, .Lrm_post_emp; movi a13, 12; movi a14, g_buf1; movi a15, 128
    call8   mc_room_cli
    movi    a8, 17; bne a10, a8, .Lt7_fail
    movi    a10, g_buf1; movi a11, .Lrm_exp_emp; movi a12, 17; call8 memeq
    beqz    a10, .Lt7_fail

    /* CLI: "room.post hello room" -> "OK" and posts=1 */
    movi    a10, g_room; movi a11, 1700000010
    movi    a12, .Lrm_post_cmd; movi a13, 20; movi a14, g_buf1; movi a15, 128
    call8   mc_room_cli
    movi    a8, 2; bne a10, a8, .Lt7_fail
    movi    a10, g_buf1; movi a11, .Lrm_exp_ok; movi a12, 2; call8 memeq
    beqz    a10, .Lt7_fail

    /* Direct mc_room_handle_post + mc_room_push_next + mc_room_process_ack */
    movi    a10, g_room; movi a11, g_pub; movi a12, 1700000020
    movi    a13, .Lrm_msg_txt; movi a14, 6
    call8   mc_room_handle_post
    beqz    a10, .Lt7_fail

    /* Push 1st post ("hello room", 10B) -> 9 + 10 = 19B */
    movi    a10, g_room; movi a11, 0; movi a12, g_buf1; movi a13, 200
    call8   mc_room_push_next
    movi    a8, 19; bne a10, a8, .Lt7_fail
    movi    a4, g_buf1
    l8ui    a8, a4, 4; movi a9, 0x08; bne a8, a9, .Lt7_fail /* TXT_TYPE_SIGNED_PLAIN<<2 */

    /* ACK subscriber 0's pending_ack (at ROOM_OFF_SUBS + 12) */
    movi    a4, g_room
    l32i    a11, a4, ROOM_OFF_SUBS + 12
    beqz    a11, .Lt7_fail
    movi    a10, g_room
    call8   mc_room_process_ack
    movi    a8, 1; bne a10, a8, .Lt7_fail

    /* Push 2nd post ("Alert!", 6B) -> 9 + 6 = 15B */
    movi    a10, g_room; movi a11, 0; movi a12, g_buf1; movi a13, 200
    call8   mc_room_push_next
    movi    a8, 15; bne a10, a8, .Lt7_fail

    movi    a2, 1
    retw.n
.Lt7_fail:
    movi    a2, 0
    retw.n
    .size test_room_server, .-test_room_server


/* ============================================================================
 * TEST 8: Signed Time Sync (Ed25519 "meshcore-time/1" + key_id + Beacon + RTT)
 * ============================================================================ */
    .align 4
    .type test_timesync_ed25519, @function
test_timesync_ed25519:
    entry   sp, 64

    movi    a10, 0x22; call8 init_test_keypair
    /* key_id = SHA-256(g_pub)[0..4] */
    movi    a10, g_pub; movi a11, 32; movi a12, g_buf1
    call8   mc_sha256

    /* Build 85-byte token in g_tok:
     *   [0]=1, [1..8]=unix_ms=1700000000000 (0x0000018B_CFD17C00), [9..16]=nonce, [17..20]=key_id */
    movi    a4, g_tok
    movi    a8, 1; s8i a8, a4, 0
    movi    a8, 0x00; s8i a8, a4, 1
    movi    a8, 0x7C; s8i a8, a4, 2
    movi    a8, 0xD1; s8i a8, a4, 3
    movi    a8, 0xCF; s8i a8, a4, 4
    movi    a8, 0x8B; s8i a8, a4, 5
    movi    a8, 0x01; s8i a8, a4, 6
    movi    a8, 0x00; s8i a8, a4, 7
    s8i     a8, a4, 8
    movi    a10, g_tok + 9;  movi a11, .Lts_nonce; movi a12, 8; call8 memcopy
    movi    a10, g_tok + 17; movi a11, g_buf1;     movi a12, 4; call8 memcopy

    /* Signed msg (32B) in g_buf2: "meshcore-time/1"(15) || g_tok[0..17](17) */
    movi    a10, g_buf2;      movi a11, .Lts_ctx; movi a12, 15; call8 memcopy
    movi    a10, g_buf2 + 15; movi a11, g_tok;    movi a12, 17; call8 memcopy
    movi    a10, g_prv; movi a11, g_pub; movi a12, g_buf2; movi a13, 32; movi a14, g_tok + 21
    call8   mc_ed25519_sign

    /* Verify valid token */
    movi    a10, g_tok; movi a11, g_pub; movi a12, .Lts_nonce; movi a13, g_i32_out
    call8   mc_timesync_verify_token
    movi    a8, 1; bne a10, a8, .Lt8_fail
    movi    a4, g_i32_out
    l32i    a8, a4, 0; movi a9, 0xCFD17C00; bne a8, a9, .Lt8_fail
    l32i    a8, a4, 4; movi a9, 0x0000018B; bne a8, a9, .Lt8_fail

    /* Wrong nonce -> rejected (0) */
    movi    a10, g_tok; movi a11, g_pub; movi a12, .Lts_bad_nonce; movi a13, 0
    call8   mc_timesync_verify_token
    bnez    a10, .Lt8_fail

    /* Nonce request apply: RTT=30001 rejected; RTT=400 sets cur = tok + 200 (can step backward!) */
    movi    a4, g_i32_out
    movi    a8, 0xCFD18000; s32i a8, a4, 0  /* cur ahead of token */
    movi    a8, 0x0000018B; s32i a8, a4, 4
    movi    a10, g_i32_out; movi a11, g_tok; movi a12, g_pub
    movi    a13, .Lts_nonce; movi a14, 30001
    call8   mc_timesync_apply
    bnez    a10, .Lt8_fail

    movi    a10, g_i32_out; movi a11, g_tok; movi a12, g_pub
    movi    a13, .Lts_nonce; movi a14, 400
    call8   mc_timesync_apply
    movi    a8, 1; bne a10, a8, .Lt8_fail
    movi    a4, g_i32_out
    l32i    a8, a4, 0; movi a9, 0xCFD17C00 + 200; bne a8, a9, .Lt8_fail

    /* Beacon (nonce=NULL): forward-only! Currently ahead (+200ms) -> rejected! */
    movi    a10, g_i32_out; movi a11, g_tok; movi a12, g_pub
    movi    a13, 0; movi a14, 0
    call8   mc_timesync_apply
    bnez    a10, .Lt8_fail

    /* Set cur behind by 500ms -> beacon advances forward */
    movi    a4, g_i32_out
    movi    a8, 0xCFD17C00 - 500; s32i a8, a4, 0
    movi    a10, g_i32_out; movi a11, g_tok; movi a12, g_pub
    movi    a13, 0; movi a14, 0
    call8   mc_timesync_apply
    movi    a8, 1; bne a10, a8, .Lt8_fail
    l32i    a8, a4, 0; movi a9, 0xCFD17C00; bne a8, a9, .Lt8_fail

    /* Tamper 1 bit of sig -> rejected */
    movi    a4, g_tok
    l8ui    a8, a4, 50; movi a9, 1; xor a8, a8, a9; s8i a8, a4, 50
    movi    a10, g_tok; movi a11, g_pub; movi a12, 0; movi a13, 0
    call8   mc_timesync_verify_token
    bnez    a10, .Lt8_fail

    /* --- Live over-the-air #time GRP_DATA (0x06) + ANON_REQ (0x1E) / RESPONSE round-trip! --- */
    /* Derive second keypair for gateway in g_prv2 / g_pub2 (seed byte 0x44) */
    movi    a10, g_seed; movi a11, 32; call8 memzero
    movi    a4, g_seed; movi a8, 0x44; s8i a8, a4, 0
    movi    a10, g_seed; movi a11, g_prv2; movi a12, g_pub2
    call8   mc_ed25519_from_seed

    /* Reset g_ts_ctx and configure server key = g_pub, mode = AUTO */
    movi    a10, g_ts_ctx; movi a11, 72; call8 memzero
    movi    a10, g_pub; call8 mc_timesync_set_key
    movi    a10, TIME_MODE_AUTO; call8 mc_timesync_set_mode
    call8   mc_timesync_get_clock_state
    bnez    a10, .Lt8_fail

    /* Configure g_node with valid Ed25519 keypair (seed 0x55) & fast radio (250k/SF7/CR5) */
    movi    a10, g_node; movi a11, NODE_STRUCT_SIZE; call8 memzero
    movi    a4, g_seed; movi a8, 0x55; s8i a8, a4, 0
    movi    a10, g_seed; movi a11, g_node + NODE_OFF_PRV_KEY; movi a12, g_node + NODE_OFF_PUB_KEY
    call8   mc_ed25519_from_seed
    movi    a4, g_node
    movi    a8, 250000; s32i a8, a4, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)
    movi    a8, 7;      s8i  a8, a4, (NODE_OFF_RADIO + RCFG_OFF_SF)
    movi    a8, 5;      s8i  a8, a4, (NODE_OFF_RADIO + RCFG_OFF_CR)
    movi    a8, 5000;   s32i a8, a4, NODE_OFF_UPTIME_MS
    movi    a8, 0;      s32i a8, a4, NODE_OFF_RTC_SEC

    /* Sign #time beacon token at 1765000000000 ms (0x0000019A_F232B200) */
    movi    a4, g_tok
    movi    a8, 1;    s8i a8, a4, 0
    movi    a8, 0x00; s8i a8, a4, 1
    movi    a8, 0xB2; s8i a8, a4, 2
    movi    a8, 0x32; s8i a8, a4, 3
    movi    a8, 0xF2; s8i a8, a4, 4
    movi    a8, 0x9A; s8i a8, a4, 5
    movi    a8, 0x01; s8i a8, a4, 6
    movi    a8, 0x00; s8i a8, a4, 7
    s8i     a8, a4, 8
    movi    a10, g_buf1; movi a11, .Lts_ctx; movi a12, 15; call8 memcopy
    movi    a10, g_buf1 + 15; movi a11, g_tok; movi a12, 17; call8 memcopy
    movi    a10, g_prv; movi a11, g_pub; movi a12, g_buf1; movi a13, 32; movi a14, g_tok + 21
    call8   mc_ed25519_sign

    /* Plaintext (94B) in g_buf2: [0x01, 0xFF, 91, g_pub2[0..5], g_tok[0..84]] */
    movi    a4, g_buf2
    movi    a8, 0x01; s8i a8, a4, 0
    movi    a8, 0xFF; s8i a8, a4, 1
    movi    a8, TIME_BEACON_PAYLOAD_LEN; s8i a8, a4, 2
    movi    a10, g_buf2 + 3; movi a11, g_pub2; movi a12, 6; call8 memcopy
    movi    a10, g_buf2 + 9; movi a11, g_tok;  movi a12, TIME_TOKEN_LEN; call8 memcopy

    movi    a10, g_pkt1; movi a11, PKT_STRUCT_SIZE; call8 memzero
    movi    a4, g_pkt1
    movi    a8, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_FLOOD); s8i a8, a4, PKT_OFF_HEADER
    movi    a8, 1;    s8i a8, a4, PKT_OFF_PATH_LEN
    movi    a8, 0x7E; s8i a8, a4, PKT_OFF_PATH
    movi    a8, TIME_CHAN_HASH; s8i a8, a4, PKT_OFF_PAYLOAD
    movi    a10, .Lts_chan_sec32
    movi    a11, g_pkt1 + PKT_OFF_PAYLOAD + 1
    movi    a12, g_buf2
    movi    a13, TIME_BEACON_PLAIN_LEN
    call8   mc_encrypt_then_mac
    beqz    a10, .Lt8_fail
    addi    a10, a10, 1
    movi    a4, g_pkt1
    s16i    a10, a4, PKT_OFF_PAYLOAD_LEN

    movi    a10, g_node; movi a11, g_pkt1
    call8   mc_timesync_rx_packet
    movi    a8, 2; bne a10, a8, .Lt8_fail
    call8   mc_timesync_get_clock_state
    movi    a8, TIME_CLOCK_TRUSTED; bne a10, a8, .Lt8_fail
    movi    a4, g_node
    l32i    a8, a4, NODE_OFF_RTC_SEC
    movi    a9, 1765000000; bne a8, a9, .Lt8_fail

    /* Replay same beacon -> returns 1 (not stepped) */
    movi    a10, g_node; movi a11, g_pkt1
    call8   mc_timesync_rx_packet
    movi    a8, 1; bne a10, a8, .Lt8_fail

    /* Learn gateway pub_key (g_pub2) -> build ANON_REQ (0x1E) -> RESPONSE steps backward! */
    movi    a10, g_pub2; call8 mc_timesync_learn_pub
    movi    a10, g_node; movi a11, g_pkt2
    call8   mc_timesync_build_req
    movi    a8, 1; bne a10, a8, .Lt8_fail
    movi    a4, g_pkt2
    l8ui    a8, a4, PKT_OFF_HEADER
    movi    a9, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT); bne a8, a9, .Lt8_fail
    l8ui    a8, a4, PKT_OFF_PATH_LEN
    movi    a9, 1; bne a8, a9, .Lt8_fail
    l8ui    a8, a4, PKT_OFF_PATH
    movi    a9, 0x7E; bne a8, a9, .Lt8_fail

    /* Gateway decrypts ANON_REQ into g_buf2 (shared secret in g_buf3) */
    movi    a10, g_prv2
    movi    a11, g_pkt2 + PKT_OFF_PAYLOAD + 1
    movi    a12, g_buf3
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lt8_fail
    movi    a4, g_pkt2
    l16ui   a13, a4, PKT_OFF_PAYLOAD_LEN
    addi    a13, a13, -33
    movi    a10, g_buf3
    movi    a11, g_buf2
    movi    a12, g_pkt2 + PKT_OFF_PAYLOAD + 33
    call8   mc_mac_then_decrypt
    movi    a8, 16; blt a10, a8, .Lt8_fail
    movi    a4, g_buf2
    l8ui    a8, a4, 4
    movi    a9, ANON_REQ_TYPE_TIME; bne a8, a9, .Lt8_fail

    /* Sign fresh token 15 s BEHIND (1764999985000 ms = 0x0000019A_F2327768) with req nonce8 at g_buf2+7 */
    movi    a4, g_tok
    movi    a8, 0x68; s8i a8, a4, 1
    movi    a8, 0x77; s8i a8, a4, 2
    movi    a8, 0x32; s8i a8, a4, 3
    movi    a8, 0xF2; s8i a8, a4, 4
    movi    a8, 0x9A; s8i a8, a4, 5
    movi    a8, 0x01; s8i a8, a4, 6
    movi    a8, 0x00; s8i a8, a4, 7
    s8i     a8, a4, 8
    movi    a10, g_tok + 9; movi a11, g_buf2 + 7; movi a12, 8; call8 memcopy
    movi    a10, g_buf1; movi a11, .Lts_ctx; movi a12, 15; call8 memcopy
    movi    a10, g_buf1 + 15; movi a11, g_tok; movi a12, 17; call8 memcopy
    movi    a10, g_prv; movi a11, g_pub; movi a12, g_buf1; movi a13, 32; movi a14, g_tok + 21
    call8   mc_ed25519_sign

    /* Build RESPONSE: [tag4 | 0(READY) | tok85] in g_buf1 -> encrypt into g_pkt1 */
    movi    a10, g_buf1; movi a11, g_buf2; movi a12, 4; call8 memcopy
    movi    a4, g_buf1; movi a8, 0; s8i a8, a4, 4
    movi    a10, g_buf1 + 5; movi a11, g_tok; movi a12, TIME_TOKEN_LEN; call8 memcopy

    movi    a10, g_pkt1; movi a11, PKT_STRUCT_SIZE; call8 memzero
    movi    a4, g_pkt1
    movi    a8, ((MC_PT_RESPONSE << 2) | MC_ROUTE_DIRECT); s8i a8, a4, PKT_OFF_HEADER
    movi    a5, g_node; l8ui a8, a5, NODE_OFF_PUB_KEY; s8i a8, a4, (PKT_OFF_PAYLOAD + 0)
    movi    a5, g_pub2; l8ui a8, a5, 0;                s8i a8, a4, (PKT_OFF_PAYLOAD + 1)
    movi    a10, g_buf3
    movi    a11, g_pkt1 + PKT_OFF_PAYLOAD + 2
    movi    a12, g_buf1
    movi    a13, (5 + TIME_TOKEN_LEN)
    call8   mc_encrypt_then_mac
    beqz    a10, .Lt8_fail
    addi    a10, a10, 2
    movi    a4, g_pkt1; s16i a10, a4, PKT_OFF_PAYLOAD_LEN

    movi    a4, g_node; movi a8, 5400; s32i a8, a4, NODE_OFF_UPTIME_MS
    movi    a10, g_node; movi a11, g_pkt1
    call8   mc_timesync_rx_packet
    movi    a8, 2; bne a10, a8, .Lt8_fail
    movi    a4, g_node; l32i a8, a4, NODE_OFF_RTC_SEC
    movi    a9, 1764999985; bne a8, a9, .Lt8_fail

    /* Repeater CLI "clock sync" with g_rptr_cli_sender_ts = 1765000100 -> rtc_sec = 1765000101 */
    movi    a4, g_rptr_cli_sender_ts; movi a8, 1765000100; s32i a8, a4, 0
    movi    a10, g_node; movi a11, .Lts_clk_sync; movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a4, g_rptr_cli_sender_ts; movi a8, 0; s32i a8, a4, 0
    movi    a4, g_node; l32i a8, a4, NODE_OFF_RTC_SEC
    movi    a9, 1765000101; bne a8, a9, .Lt8_fail

    movi    a2, 1
    retw.n
.Lt8_fail:
    movi    a2, 0
    retw.n
    .size test_timesync_ed25519, .-test_timesync_ed25519


/* ============================================================================
 * TEST 9: ESP-NOW Bridge (Fletcher-16 + 0xC03E + "LVSITANOS" + anti-loop)
 * ============================================================================ */
    .align 4
    .type test_bridge_lvsitanos, @function
test_bridge_lvsitanos:
    entry   sp, 32

    /* Fletcher-16("abcde") == 0xC8F0 */
    movi    a10, .Lbr_abcde; movi a11, 5
    call8   mc_bridge_fletcher16
    movi    a8, 0xC8F0; bne a10, a8, .Lt9_fail

    movi    a10, g_bridge1; movi a11, BR_STATE_SIZE; call8 memzero
    movi    a10, g_bridge2; movi a11, BR_STATE_SIZE; call8 memzero
    movi    a10, g_pkt1; movi a11, PKT_STRUCT_SIZE; call8 memzero
    movi    a4, g_pkt1
    movi    a8, (MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD
    s8i     a8, a4, PKT_OFF_HEADER
    movi    a8, 5; s16i a8, a4, PKT_OFF_PAYLOAD_LEN
    movi    a10, g_pkt1 + PKT_OFF_PAYLOAD; movi a11, .Lbr_abcde; movi a12, 5; call8 memcopy

    /* Wrap on bridge1 (default "LVSITANOS") */
    movi    a10, g_bridge1; movi a11, g_pkt1; movi a12, g_buf1; movi a13, 256
    call8   mc_bridge_wrap
    beqz    a10, .Lt9_fail
    mov     a5, a10                 /* save frame_len */

    /* Anti-loop: re-wrapping same packet on bridge1 returns 0 */
    movi    a10, g_bridge1; movi a11, g_pkt1; movi a12, g_buf2; movi a13, 256
    call8   mc_bridge_wrap
    bnez    a10, .Lt9_fail

    /* Unwrap on bridge2 -> succeeds and matches payload */
    movi    a10, g_bridge2; movi a11, g_buf1; mov a12, a5; movi a13, g_pkt2
    call8   mc_bridge_unwrap
    movi    a8, 1; bne a10, a8, .Lt9_fail
    movi    a10, g_pkt2 + PKT_OFF_PAYLOAD; movi a11, .Lbr_abcde; movi a12, 5; call8 memeq
    beqz    a10, .Lt9_fail

    /* Anti-loop: re-unwrapping same frame on bridge2 returns 0 */
    movi    a10, g_bridge2; movi a11, g_buf1; mov a12, a5; movi a13, g_pkt2
    call8   mc_bridge_unwrap
    bnez    a10, .Lt9_fail

    /* Wrong secret rejected */
    movi    a10, g_bridge2; movi a11, BR_STATE_SIZE; call8 memzero
    movi    a4, g_bridge2
    movi    a9, 1032; add a9, a4, a9
    movi    a8, 8; s32i a8, a9, 0
    movi    a10, g_bridge2 + 1036; movi a11, .Lbr_wrong_sec; movi a12, 8; call8 memcopy
    movi    a10, g_bridge2; movi a11, g_buf1; mov a12, a5; movi a13, g_pkt2
    call8   mc_bridge_unwrap
    bnez    a10, .Lt9_fail

    /* Bit flip rejected */
    movi    a10, g_bridge2; movi a11, BR_STATE_SIZE; call8 memzero
    movi    a4, g_buf1
    l8ui    a8, a4, 4; movi a9, 1; xor a8, a8, a9; s8i a8, a4, 4
    movi    a10, g_bridge2; movi a11, g_buf1; mov a12, a5; movi a13, g_pkt2
    call8   mc_bridge_unwrap
    bnez    a10, .Lt9_fail

    movi    a2, 1
    retw.n
.Lt9_fail:
    movi    a2, 0
    retw.n
    .size test_bridge_lvsitanos, .-test_bridge_lvsitanos


/* ============================================================================
 * TEST 10: MQTT 3.1.1 + WebSocket RFC 6455 + Ed25519 JWT
 * ============================================================================ */
    .align 4
    .type test_mqtt_ws_jwt, @function
test_mqtt_ws_jwt:
    entry   sp, 64

    /* 10a. MQTT CONNECT */
    movi    a10, g_mqc; movi a11, MQC_SIZE; call8 memzero
    movi    a4, g_mqc
    movi    a8, .Lmq_cid;  s32i a8, a4, 0
    movi    a8, 4;         s32i a8, a4, 4
    movi    a8, .Lmq_user; s32i a8, a4, 8
    movi    a8, 1;         s32i a8, a4, 12
    movi    a8, .Lmq_pass; s32i a8, a4, 16
    movi    a8, 1;         s32i a8, a4, 20
    movi    a8, 60;        s16i a8, a4, 40
    movi    a10, g_mqc; movi a11, g_buf1; movi a12, 256
    call8   mc_mqtt_encode_connect
    movi    a8, 24; bne a10, a8, .Lt10_fail /* 2 fixed + 10 var + 6 cid + 3 user + 3 pass = 24 */
    movi    a4, g_buf1
    l8ui    a8, a4, 0; movi a9, 0x10; bne a8, a9, .Lt10_fail
    l8ui    a8, a4, 1; movi a9, 22;   bne a8, a9, .Lt10_fail
    l8ui    a8, a4, 9; movi a9, 0xC2; bne a8, a9, .Lt10_fail /* user+pass+clean */

    /* 10b. MQTT PUBLISH QoS=1, retain=1, id=7 exact vector */
    movi    a10, .Lmq_topic; movi a11, 3; movi a12, .Lmq_pay; movi a13, 2
    movi    a14, (1 << 18) | (1 << 16) | 7
    movi    a15, g_buf1
    call8   mc_mqtt_encode_publish
    movi    a8, 11; bne a10, a8, .Lt10_fail
    movi    a10, g_buf1; movi a11, .Lmq_exp_pub; movi a12, 11; call8 memeq
    beqz    a10, .Lt10_fail

    /* 10c. MQTT PUBLISH 200B multi-byte varint remaining length (203 = 0xCB, 0x01) */
    movi    a10, g_buf2; movi a11, 200; call8 memzero
    movi    a10, .Lmq_t1; movi a11, 1; movi a12, g_buf2; movi a13, 200
    movi    a14, 0; movi a15, g_buf1
    call8   mc_mqtt_encode_publish
    movi    a8, 206; bne a10, a8, .Lt10_fail
    movi    a4, g_buf1
    l8ui    a8, a4, 0; movi a9, 0x30; bne a8, a9, .Lt10_fail
    l8ui    a8, a4, 1; movi a9, 0xCB; bne a8, a9, .Lt10_fail
    l8ui    a8, a4, 2; movi a9, 0x01; bne a8, a9, .Lt10_fail

    /* 10d. WebSocket RFC 6455 masked "Hello" exact vector + 300B 16-bit len */
    movi    a10, 1; movi a11, .Lws_hello; movi a12, 5
    movi    a13, .Lws_mask; movi a14, g_buf1; movi a15, 64
    call8   mc_ws_frame_encode
    movi    a8, 11; bne a10, a8, .Lt10_fail
    movi    a10, g_buf1; movi a11, .Lws_exp; movi a12, 11; call8 memeq
    beqz    a10, .Lt10_fail

    movi    a10, 2; movi a11, g_buf2; movi a12, 300
    movi    a13, .Lws_mask; movi a14, g_buf1; movi a15, 512
    call8   mc_ws_frame_encode
    movi    a8, 308; bne a10, a8, .Lt10_fail
    movi    a4, g_buf1
    l8ui    a8, a4, 0; movi a9, 0x82; bne a8, a9, .Lt10_fail
    l8ui    a8, a4, 1; movi a9, 0xFE; bne a8, a9, .Lt10_fail
    l8ui    a8, a4, 2; movi a9, 0x01; bne a8, a9, .Lt10_fail
    l8ui    a8, a4, 3; movi a9, 0x2C; bne a8, a9, .Lt10_fail

    /* 10e. Ed25519 JWT build + decode 128 hex chars + REAL mc_ed25519_verify! */
    movi    a10, 0x33; call8 init_test_keypair
    movi    a10, g_prv; movi a11, g_pub; movi a12, .Ljwt_aud
    movi    a13, 1700000000; movi a14, g_buf1; movi a15, 512
    call8   mc_jwt_build_ed25519
    movi    a8, 200; bltu a10, a8, .Lt10_fail
    mov     a5, a10                 /* total JWT len */

    /* Header matches */
    movi    a10, g_buf1; movi a11, .Ljwt_hdr_exp; movi a12, 40; call8 memeq
    beqz    a10, .Lt10_fail

    /* Byte at [len - 129] must be '.', followed by 128 hex chars */
    addi    a6, a5, -129            /* signed_len */
    movi    a4, g_buf1
    add     a7, a4, a6
    l8ui    a8, a7, 0
    movi    a9, '.'; bne a8, a9, .Lt10_fail

    /* Decode 128 hex chars at g_buf1 + signed_len + 1 into g_sig (64B) */
    addi    a7, a7, 1
    movi    a4, 0
.Lt10_hex:
    add     a3, a7, a4
    add     a3, a3, a4
    l8ui    a10, a3, 0; call8 hex_nibble; bltz a10, .Lt10_fail
    slli    a5, a10, 4
    l8ui    a10, a3, 1; call8 hex_nibble; bltz a10, .Lt10_fail
    or      a5, a5, a10
    movi    a9, g_sig; add a9, a9, a4; s8i a5, a9, 0
    addi    a4, a4, 1
    movi    a8, 64
    bltu    a4, a8, .Lt10_hex

    /* Real Ed25519 verification of JWT signing input! */
    movi    a10, g_pub; movi a11, g_buf1; mov a12, a6; movi a13, g_sig
    call8   mc_ed25519_verify
    movi    a8, 1; bne a10, a8, .Lt10_fail

    movi    a2, 1
    retw.n
.Lt10_fail:
    movi    a2, 0
    retw.n
    .size test_mqtt_ws_jwt, .-test_mqtt_ws_jwt


/* ============================================================================
 * TEST 11: Power-Fail-Safe Storage (#54/#55/#51, nWRITE<=2 #26/#33, #59, #61/#62)
 * ============================================================================ */
    .align 4
    .type test_storage_powerfail, @function
test_storage_powerfail:
    entry   sp, 32

    call8   mock_flash_reset

    /* 11a. Append 2 records to circular log [0x1000..0x5000] */
    movi    a10, g_log_st; movi a11, LOG_STATE_SIZE; call8 memzero
    movi    a4, g_log_st
    movi    a8, 0x1000; s32i a8, a4, 0
    movi    a8, 0x5000; s32i a8, a4, 4

    movi    a10, g_flash_ops; movi a11, g_log_st; movi a12, .Lst_rec1; movi a13, 20
    call8   mc_log_append_safe
    movi    a8, 1; bne a10, a8, .Lt11_fail

    movi    a10, g_flash_ops; movi a11, g_log_st; movi a12, .Lst_rec2; movi a13, 20
    call8   mc_log_append_safe
    movi    a8, 1; bne a10, a8, .Lt11_fail

    /* 11b. Power-fail simulation (#54/#55): fail the 3rd write (LOG_MAGIC commit!)
     *   Write 1 = meta(+4..15), Write 2 = body, Write 3 = LOG_MAGIC(+0..3). */
    movi    a8, g_flash_fail_w
    movi    a9, 3
    s32i    a9, a8, 0
    movi    a10, g_flash_ops; movi a11, g_log_st; movi a12, .Lst_rec3; movi a13, 20
    call8   mc_log_append_safe
    bnez    a10, .Lt11_fail         /* must report error */

    /* Read latest MUST still recover rec2 intact! */
    movi    a10, g_flash_ops; movi a11, 0x1000; movi a12, 0x5000
    movi    a13, g_buf1; movi a14, 128
    call8   mc_log_read_latest
    movi    a8, 20; bne a10, a8, .Lt11_fail
    movi    a10, g_buf1; movi a11, .Lst_rec2; movi a12, 20; call8 memeq
    beqz    a10, .Lt11_fail

    /* Next append after torn write (#51 + #26/#33) succeeds and recovers */
    movi    a10, g_flash_ops; movi a11, g_log_st; movi a12, .Lst_rec3; movi a13, 20
    call8   mc_log_append_safe
    movi    a8, 1; bne a10, a8, .Lt11_fail
    movi    a10, g_flash_ops; movi a11, 0x1000; movi a12, 0x5000
    movi    a13, g_buf1; movi a14, 128
    call8   mc_log_read_latest
    movi    a8, 20; bne a10, a8, .Lt11_fail
    movi    a10, g_buf1; movi a11, .Lst_rec3; movi a12, 20; call8 memeq
    beqz    a10, .Lt11_fail

    /* Verify NOR nWRITE limit <= 2 across the ENTIRE flash! (#26/#33) */
    movi    a8, g_flash_max_nw
    l32i    a8, a8, 0
    movi    a9, 2
    bltu    a9, a8, .Lt11_fail

    /* 11c. Double-buffered pair save + FIX #59 (read error MUST NOT erase!) */
    movi    a10, g_flash_ops; movi a11, 0x5000; movi a12, 0x6000
    movi    a13, .Lst_rec1; movi a14, 20
    call8   mc_storage_save_pair_safe
    movi    a8, 1; bne a10, a8, .Lt11_fail

    movi    a8, g_flash_erases
    l32i    a5, a8, 0               /* save erase count */
    /* Inject read failure on slot 1 (0x6000) */
    movi    a8, g_flash_fail_r; movi a9, 0x6000; s32i a9, a8, 0
    movi    a10, g_flash_ops; movi a11, 0x5000; movi a12, 0x6000
    movi    a13, .Lst_rec2; movi a14, 20
    call8   mc_storage_save_pair_safe
    bnez    a10, .Lt11_fail         /* must abort! */
    movi    a8, g_flash_erases; l32i a8, a8, 0
    bne     a8, a5, .Lt11_fail      /* ZERO erases performed on read error! */

    /* Clear read fault -> slot 0 still holds rec1 intact */
    movi    a8, g_flash_fail_r; movi a9, 0; s32i a9, a8, 0
    movi    a10, g_flash_ops; movi a11, 0x5000; movi a12, 0x6000
    movi    a13, g_buf1; movi a14, 128
    call8   mc_storage_load_pair_safe
    movi    a8, 20; bne a10, a8, .Lt11_fail
    movi    a10, g_buf1; movi a11, .Lst_rec1; movi a12, 20; call8 memeq
    beqz    a10, .Lt11_fail

    /* 11d. Rescue retire (#61/#62): zeroes "MCRS-LNT" in place WITHOUT erasing! */
    movi    a10, g_flash_mem + 0x7000; movi a11, .Lst_rescue_m; movi a12, 8; call8 memcopy
    movi    a8, g_flash_erases; l32i a5, a8, 0
    movi    a10, g_flash_ops; movi a11, 0x7000
    call8   mc_storage_rescue_retire
    movi    a8, 1; bne a10, a8, .Lt11_fail
    movi    a8, g_flash_erases; l32i a8, a8, 0
    bne     a8, a5, .Lt11_fail      /* NO sector erase! */
    movi    a4, g_flash_mem + 0x7000
    l32i    a8, a4, 0; bnez a8, .Lt11_fail
    l32i    a8, a4, 4; bnez a8, .Lt11_fail

    movi    a2, 1
    retw.n
.Lt11_fail:
    movi    a2, 0
    retw.n
    .size test_storage_powerfail, .-test_storage_powerfail


/* ============================================================================
 * TEST 12: Read-Only LittleFS v1 Upstream Key Migrator (with Ed25519 check)
 * ============================================================================ */
    .align 4
    .type test_lfs_upstream_key, @function
test_lfs_upstream_key:
    entry   sp, 32

    /* Fill 1024B image with 0xFF */
    movi    a4, g_lfs_img; movi a5, 0xFF; movi a6, 1024
.Lt12_ff:
    s8i     a5, a4, 0; addi a4, a4, 1; addi a6, a6, -1; bnez a6, .Lt12_ff

    /* Block 0 = superblock (52B), Block 2 = root dir (40B), Block 4 = _main.id (96B) */
    movi    a10, g_lfs_img;         movi a11, .Llfs_sb_blk; movi a12, 52; call8 memcopy
    movi    a10, g_lfs_img + 256;   movi a11, .Llfs_rd_blk; movi a12, 40; call8 memcopy

    movi    a10, 0x44; call8 init_test_keypair
    movi    a10, g_lfs_img + 512;      movi a11, g_pub; movi a12, 32; call8 memcopy
    movi    a10, g_lfs_img + 512 + 32; movi a11, g_prv; movi a12, 64; call8 memcopy

    /* Scan and extract valid Ed25519 keypair */
    movi    a10, g_lfs_img; movi a11, 1024; movi a12, g_pub2; movi a13, g_prv2
    call8   mc_lfs_read_upstream_key
    movi    a8, 1; bne a10, a8, .Lt12_fail
    movi    a10, g_pub2; movi a11, g_pub; movi a12, 32; call8 memeq
    beqz    a10, .Lt12_fail
    movi    a10, g_prv2; movi a11, g_prv; movi a12, 64; call8 memeq
    beqz    a10, .Lt12_fail

    /* Corrupt 1 byte of pubkey in _main.id -> Ed25519 self-check MUST reject! */
    movi    a4, g_lfs_img + 512
    l8ui    a8, a4, 0; movi a9, 1; xor a8, a8, a9; s8i a8, a4, 0
    movi    a10, g_lfs_img; movi a11, 1024; movi a12, g_pub2; movi a13, g_prv2
    call8   mc_lfs_read_upstream_key
    bnez    a10, .Lt12_fail

    movi    a2, 1
    retw.n
.Lt12_fail:
    movi    a2, 0
    retw.n
    .size test_lfs_upstream_key, .-test_lfs_upstream_key


/* ============================================================================
 * TEST 13: Crash Log (E01..E08) & Noise Floor Tracker
 * ============================================================================ */
    .align 4
    .type test_crash_and_noise, @function
test_crash_and_noise:
    entry   sp, 32

    /* 13a. Crash Log: none, E01, E02, E08 */
    movi    a10, g_crash; movi a11, CRASH_REC_SIZE; call8 memzero
    movi    a10, g_crash; movi a11, g_buf1; movi a12, 128
    call8   mc_crash_format
    movi    a8, 16; bne a10, a8, .Lt13_fail
    movi    a10, g_buf1; movi a11, .Lcr_exp_none; movi a12, 16; call8 memeq
    beqz    a10, .Lt13_fail

    movi    a10, g_crash; movi a11, 1
    movi    a12, 0x42001234; movi a13, 0x42005678; movi a14, 0; movi a15, 28
    call8   mc_crash_record
    movi    a10, g_crash; movi a11, g_buf1; movi a12, 128
    call8   mc_crash_format
    movi    a8, 43; bne a10, a8, .Lt13_fail
    movi    a10, g_buf1; movi a11, .Lcr_exp_e01; movi a12, 43; call8 memeq
    beqz    a10, .Lt13_fail

    movi    a10, g_crash; movi a11, 2
    movi    a12, 0x42001234; movi a13, 0x42005678; movi a14, 1024; movi a15, 28
    call8   mc_crash_record
    movi    a10, g_crash; movi a11, g_buf1; movi a12, 128
    call8   mc_crash_format
    movi    a8, 52; bne a10, a8, .Lt13_fail
    movi    a10, g_buf1; movi a11, .Lcr_exp_e02; movi a12, 52; call8 memeq
    beqz    a10, .Lt13_fail

    movi    a10, g_crash; movi a11, 8; movi a12, 0; movi a13, 0; movi a14, 7; movi a15, 28
    call8   mc_crash_record
    movi    a10, g_crash; movi a11, g_buf1; movi a12, 128
    call8   mc_crash_format
    movi    a8, 45; bne a10, a8, .Lt13_fail
    movi    a10, g_buf1; movi a11, .Lcr_exp_e08; movi a12, 45; call8 memeq
    beqz    a10, .Lt13_fail

    /* 13b. Noise Floor: 64 samples of -110 -> floor=-110 */
    movi    a10, g_nf; movi a11, NF_STATE_SIZE; call8 memzero
    movi    a4, 0
.Lt13_nf1:
    movi    a10, g_nf; movi a11, -110
    call8   mc_noise_floor_update
    addi    a4, a4, 1
    movi    a8, 64
    bltu    a4, a8, .Lt13_nf1
    movi    a8, 1; bne a10, a8, .Lt13_fail
    movi    a4, g_nf; l32i a8, a4, 0; movi a9, -110; bne a8, a9, .Lt13_fail

    /* +14 dB spike rejection: 20 samples of -90 (>= -96) ignored, floor stays -110 */
    movi    a4, 0
.Lt13_spk:
    movi    a10, g_nf; movi a11, -90
    call8   mc_noise_floor_update
    bnez    a10, .Lt13_fail
    addi    a4, a4, 1
    movi    a8, 20
    bltu    a4, a8, .Lt13_spk
    movi    a4, g_nf; l32i a8, a4, 0; movi a9, -110; bne a8, a9, .Lt13_fail

    /* Stuck-low auto-recovery: 108 more spikes (128 total) reopen floor, then 64 x -90 -> floor=-90 */
    movi    a4, 0
.Lt13_rec:
    movi    a10, g_nf; movi a11, -90
    call8   mc_noise_floor_update
    addi    a4, a4, 1
    movi    a8, 108 + 64
    bltu    a4, a8, .Lt13_rec
    movi    a8, 1; bne a10, a8, .Lt13_fail
    movi    a4, g_nf; l32i a8, a4, 0; movi a9, -90; bne a8, a9, .Lt13_fail

    /* Silent radio (64 zeros) rejected */
    movi    a10, g_nf; movi a11, NF_STATE_SIZE; call8 memzero
    movi    a4, 0
.Lt13_sil:
    movi    a10, g_nf; movi a11, 0
    call8   mc_noise_floor_update
    bnez    a10, .Lt13_fail
    addi    a4, a4, 1
    movi    a8, 64
    bltu    a4, a8, .Lt13_sil

    movi    a2, 1
    retw.n
.Lt13_fail:
    movi    a2, 0
    retw.n
    .size test_crash_and_noise, .-test_crash_and_noise


/* ============================================================================
 * TEST 14: CayenneLPP & I2C Sensors (INA219, INA226 #34/#42/#43, BME280, SHT3/4, DS3231 #37, Desc)
 * ============================================================================ */
    .align 4
    .type test_lpp_and_sensors, @function
test_lpp_and_sensors:
    entry   sp, 32

    /* 14a. CayenneLPP: temp(ch1,-4.5C=-45), hum(ch2,100=50%), baro(ch3,10132), volt(ch4,385), curr(ch5,250), pwr(ch6,12), gps(ch7) */
    movi    a4, 0
    movi    a10, g_buf1; mov a11, a4; movi a12, 64; movi a13, 1; movi a14, -45
    call8   mc_lpp_add_temp; mov a4, a10
    movi    a10, g_buf1; mov a11, a4; movi a12, 64; movi a13, 2; movi a14, 100
    call8   mc_lpp_add_hum; mov a4, a10
    movi    a10, g_buf1; mov a11, a4; movi a12, 64; movi a13, 3; movi a14, 10132
    call8   mc_lpp_add_baro; mov a4, a10
    movi    a10, g_buf1; mov a11, a4; movi a12, 64; movi a13, 4; movi a14, 385
    call8   mc_lpp_add_volt; mov a4, a10
    movi    a10, g_buf1; mov a11, a4; movi a12, 64; movi a13, 5; movi a14, 250
    call8   mc_lpp_add_curr; mov a4, a10
    movi    a10, g_buf1; mov a11, a4; movi a12, 64; movi a13, 6; movi a14, 12
    call8   mc_lpp_add_power; mov a4, a10
    movi    a10, g_buf1; mov a11, a4; movi a12, 64; movi a13, 7; movi a14, .Llpp_gps_vec
    call8   mc_lpp_add_gps; mov a4, a10
    movi    a8, 34; bne a4, a8, .Lt14_fail /* 4+3+4+4+4+4+11 = 34 */
    movi    a5, g_buf1
    l8ui    a8, a5, 0; movi a9, 1;    bne a8, a9, .Lt14_fail
    l8ui    a8, a5, 1; movi a9, 0x67; bne a8, a9, .Lt14_fail
    l8ui    a8, a5, 2; movi a9, 0xFF; bne a8, a9, .Lt14_fail
    l8ui    a8, a5, 3; movi a9, 0xD3; bne a8, a9, .Lt14_fail /* -45 BE */
    l8ui    a8, a5, 24; movi a9, 0x88; bne a8, a9, .Lt14_fail

    /* 14b. INA219: config=0x399F + decode */
    movi    a10, 0; call8 mc_sensor_ina219_config
    movi    a8, 0x399F; bne a10, a8, .Lt14_fail
    movi    a10, 0x2000; movi a11, -2500; movi a12, 512; movi a13, g_i32_out
    call8   mc_sensor_decode_ina219
    movi    a5, g_i32_out
    l32i    a8, a5, 0; movi a9, 4096; bne a8, a9, .Lt14_fail
    l32i    a8, a5, 4; movi a9, -250; bne a8, a9, .Lt14_fail
    l32i    a8, a5, 8; movi a9, 1024; bne a8, a9, .Lt14_fail

    /* 14c. INA226: #34 triggered=0x4523, #43 DIE_ID 0x2260 & 0x2261 (reject 0x2262), #42 unsigned u16 power=40000 -> 24414 mW! */
    movi    a10, 1; call8 mc_sensor_ina226_config
    movi    a8, 0x4523; bne a10, a8, .Lt14_fail
    movi    a10, 0x2262; movi a11, 9600; movi a12, 16384; movi a13, 40000; movi a14, g_i32_out
    call8   mc_sensor_decode_ina226
    bnez    a10, .Lt14_fail
    movi    a10, 0x2261; movi a11, 9600; movi a12, 16384; movi a13, 40000; movi a14, g_i32_out
    call8   mc_sensor_decode_ina226
    movi    a8, 1; bne a10, a8, .Lt14_fail
    movi    a5, g_i32_out
    l32i    a8, a5, 0; movi a9, 12000; bne a8, a9, .Lt14_fail
    l32i    a8, a5, 4; movi a9, 400;   bne a8, a9, .Lt14_fail
    l32i    a8, a5, 8; movi a9, 24414; bne a8, a9, .Lt14_fail /* UNSIGNED u16! */

    /* 14d. BME280 Bosch §8.2 datasheet vector -> T=2508 (25.08 C), P~100653 Pa, H in 0..10000 */
    movi    a10, .Lbme_tp26; movi a11, .Lbme_hum7; movi a12, .Lbme_data8; movi a13, g_i32_out
    call8   mc_sensor_decode_bme280
    movi    a8, 1; bne a10, a8, .Lt14_fail
    movi    a5, g_i32_out
    l32i    a8, a5, 0; movi a9, 2508; bne a8, a9, .Lt14_fail
    l32i    a8, a5, 4
    movi    a9, 100600; blt a8, a9, .Lt14_fail
    movi    a9, 100700; blt a9, a8, .Lt14_fail
    l32i    a8, a5, 8
    movi    a9, 1000;   blt a8, a9, .Lt14_fail
    movi    a9, 10000;  blt a9, a8, .Lt14_fail

    /* 14e. SHT3x / SHT4x CRC-8 + scaling */
    movi    a10, .Lsht_bad; movi a11, 0; movi a12, g_i32_out
    call8   mc_sensor_decode_sht3x_4x
    bnez    a10, .Lt14_fail
    movi    a10, .Lsht_ok; movi a11, 0; movi a12, g_i32_out
    call8   mc_sensor_decode_sht3x_4x
    movi    a8, 1; bne a10, a8, .Lt14_fail
    movi    a5, g_i32_out
    l32i    a8, a5, 0; movi a9, 2500; bne a8, a9, .Lt14_fail
    l32i    a8, a5, 4; movi a9, 5000; bne a8, a9, .Lt14_fail
    movi    a10, .Lsht_ok; movi a11, 1; movi a12, g_i32_out
    call8   mc_sensor_decode_sht3x_4x
    movi    a8, 1; bne a10, a8, .Lt14_fail
    l32i    a8, a5, 4; movi a9, 5650; bne a8, a9, .Lt14_fail

    /* 14f. DS3231 (#37): leap day 2024-02-29 23:59:59 -> 1709251199; OSF/EOSC rejected */
    movi    a10, .Lds_leap; movi a11, 0x00; movi a12, 0x00; movi a13, g_i32_out
    call8   mc_sensor_decode_ds3231
    movi    a8, 1; bne a10, a8, .Lt14_fail
    movi    a5, g_i32_out
    l32i    a8, a5, 0; movi a9, 1709251199; bne a8, a9, .Lt14_fail
    movi    a10, .Lds_leap; movi a11, 0x00; movi a12, 0x80; movi a13, g_i32_out /* OSF=1 */
    call8   mc_sensor_decode_ds3231
    bnez    a10, .Lt14_fail
    movi    a10, .Lds_leap; movi a11, 0x80; movi a12, 0x00; movi a13, g_i32_out /* EOSC=1 */
    call8   mc_sensor_decode_ds3231
    bnez    a10, .Lt14_fail

    /* 14g. Linear descriptor: BE signed i16 (-50) * 100 / 10 + 1000 = 500 */
    movi    a10, .Ldesc_be_neg; movi a11, 2 | 0x10 | 0x20
    movi    a12, 100; movi a13, 10; movi a14, 1000
    call8   mc_sensor_eval_descriptor
    movi    a8, 500; bne a10, a8, .Lt14_fail

    movi    a2, 1
    retw.n
.Lt14_fail:
    movi    a2, 0
    retw.n
    .size test_lpp_and_sensors, .-test_lpp_and_sensors


/* ============================================================================
 * TEST 15: Coherent GPS NMEA Parser (FIX #48: UTC ONLY from valid RMC!)
 * ============================================================================ */
    .align 4
    .type test_gps_nmea_coherent, @function
test_gps_nmea_coherent:
    entry   sp, 32

    movi    a10, g_gps; movi a11, GPS_STATE_SIZE; call8 memzero

    /* Bad checksum rejected */
    movi    a10, g_gps; movi a11, .Lnmea_rmc_bad; movi a12, NMEA_RMC_OK_LEN; movi a13, 1000
    call8   mc_gps_parse_nmea
    bnez    a10, .Lt15_fail

    /* GGA alone MUST NOT set utc_valid (#48)! */
    movi    a10, g_gps; movi a11, .Lnmea_gga_ok; movi a12, NMEA_GGA_OK_LEN; movi a13, 2000
    call8   mc_gps_parse_nmea
    movi    a8, 1; bne a10, a8, .Lt15_fail
    movi    a4, g_gps
    l32i    a8, a4, 24; bnez a8, .Lt15_fail         /* utc_valid == 0 */
    l32i    a8, a4, 16; movi a9, 8; bne a8, a9, .Lt15_fail      /* sats == 8 */
    l32i    a8, a4, 12; movi a9, 120500; bne a8, a9, .Lt15_fail /* alt_mm == 120500 */

    /* Valid RMC at t=3000 sets lat, lon, AND coherent utc_epoch=1792758919 */
    movi    a10, g_gps; movi a11, .Lnmea_rmc_ok; movi a12, NMEA_RMC_OK_LEN; movi a13, 3000
    call8   mc_gps_parse_nmea
    movi    a8, 1; bne a10, a8, .Lt15_fail
    l32i    a8, a4, 0;  movi a9, 1; bne a8, a9, .Lt15_fail
    l32i    a8, a4, 4;  movi a9, 55020575; bne a8, a9, .Lt15_fail
    l32i    a8, a4, 8;  movi a9, 73409463; bne a8, a9, .Lt15_fail
    l32i    a8, a4, 20; movi a9, 1792758919; bne a8, a9, .Lt15_fail
    l32i    a8, a4, 24; movi a9, 1; bne a8, a9, .Lt15_fail
    l32i    a8, a4, 28; movi a9, 3000; bne a8, a9, .Lt15_fail

    /* GGA at t=4000 (+1s) keeps UTC valid but MUST NOT refresh rmc_updated_ms! */
    movi    a10, g_gps; movi a11, .Lnmea_gga_ok; movi a12, NMEA_GGA_OK_LEN; movi a13, 4000
    call8   mc_gps_parse_nmea
    l32i    a8, a4, 24; movi a9, 1; bne a8, a9, .Lt15_fail
    l32i    a8, a4, 28; movi a9, 3000; bne a8, a9, .Lt15_fail

    /* GGA at t=8500 (+5.5s > 5000ms freshness!) EXPIRES utc_valid (#48)! */
    movi    a10, g_gps; movi a11, .Lnmea_gga_ok; movi a12, NMEA_GGA_OK_LEN; movi a13, 8500
    call8   mc_gps_parse_nmea
    l32i    a8, a4, 24; bnez a8, .Lt15_fail

    /* Valid RMC at t=9000 restores UTC, then invalid RMC ('V') at t=9500 immediately clears UTC */
    movi    a10, g_gps; movi a11, .Lnmea_rmc_ok; movi a12, NMEA_RMC_OK_LEN; movi a13, 9000
    call8   mc_gps_parse_nmea
    l32i    a8, a4, 24; movi a9, 1; bne a8, a9, .Lt15_fail
    movi    a10, g_gps; movi a11, .Lnmea_rmc_inv; movi a12, NMEA_RMC_INV_LEN; movi a13, 9500
    call8   mc_gps_parse_nmea
    l32i    a8, a4, 24; bnez a8, .Lt15_fail

    movi    a2, 1
    retw.n
.Lt15_fail:
    movi    a2, 0
    retw.n
    .size test_gps_nmea_coherent, .-test_gps_nmea_coherent


/* ============================================================================
 * TEST 16: Button Gesture Machine & Role-Split Russian OLED Render
 * ============================================================================ */
    .align 4
    .type test_ui_btn_and_render, @function
test_ui_btn_and_render:
    entry   sp, 32

    movi    a10, g_ui; movi a11, UI_STATE_SIZE; call8 memzero
    movi    a4, g_ui
    movi    a8, 1;    s32i a8, a4, 32   /* role = Companion */
    movi    a8, 4120; s32i a8, a4, 40   /* batt_mv = 4120 */

    /* Short click (down t=100, up t=160, idle t=460 > +280ms) -> UI_EVT_NEXT(1), page=1 */
    movi    a10, g_ui; movi a11, 1; movi a12, 100; call8 mc_ui_btn_event
    bnez    a10, .Lt16_fail
    movi    a10, g_ui; movi a11, 0; movi a12, 160; call8 mc_ui_btn_event
    bnez    a10, .Lt16_fail
    movi    a10, g_ui; movi a11, 0; movi a12, 460; call8 mc_ui_btn_event
    movi    a8, 1; bne a10, a8, .Lt16_fail
    l32i    a8, a4, 12; movi a9, 1; bne a8, a9, .Lt16_fail

    /* Double click (down 1000, up 1050, down 1120, up 1170) -> UI_EVT_BACK(2), page=0 */
    movi    a10, g_ui; movi a11, 1; movi a12, 1000; call8 mc_ui_btn_event
    movi    a10, g_ui; movi a11, 0; movi a12, 1050; call8 mc_ui_btn_event
    movi    a10, g_ui; movi a11, 1; movi a12, 1120; call8 mc_ui_btn_event
    movi    a10, g_ui; movi a11, 0; movi a12, 1170; call8 mc_ui_btn_event
    movi    a8, 2; bne a10, a8, .Lt16_fail
    l32i    a8, a4, 12; bnez a8, .Lt16_fail

    /* Hold >= 1000ms (down 2000, held 3050) -> UI_EVT_ACT(3), release -> 0 */
    movi    a10, g_ui; movi a11, 1; movi a12, 2000; call8 mc_ui_btn_event
    movi    a10, g_ui; movi a11, 1; movi a12, 3050; call8 mc_ui_btn_event
    movi    a8, 3; bne a10, a8, .Lt16_fail
    movi    a10, g_ui; movi a11, 0; movi a12, 3100; call8 mc_ui_btn_event
    bnez    a10, .Lt16_fail

    /* Auto-off after 60s (lit_until=63050): at t=70000 render returns 0 (screen OFF) */
    movi    a10, g_ui; movi a11, g_node; movi a12, 70000; movi a13, g_fb1
    call8   mc_ui_render
    bnez    a10, .Lt16_fail

    /* First click on dark screen wakes it WITHOUT changing page! */
    movi    a10, g_ui; movi a11, 1; movi a12, 71000; call8 mc_ui_btn_event
    movi    a10, g_ui; movi a11, 0; movi a12, 71050; call8 mc_ui_btn_event
    movi    a10, g_ui; movi a11, 0; movi a12, 71400; call8 mc_ui_btn_event
    bnez    a10, .Lt16_fail
    l32i    a8, a4, 12; bnez a8, .Lt16_fail

    /* Render Companion Russian page 0 ("Дом") -> ON (1) with non-zero pixels */
    movi    a10, g_ui; movi a11, g_node; movi a12, 71500; movi a13, g_fb1
    call8   mc_ui_render
    movi    a8, 1; bne a10, a8, .Lt16_fail

    /* Switch role to Repeater ("Репитер") -> ON (1) and distinct framebuffer */
    movi    a8, 2; s32i a8, a4, 32
    movi    a10, g_ui; movi a11, g_node; movi a12, 71500; movi a13, g_fb2
    call8   mc_ui_render
    movi    a8, 1; bne a10, a8, .Lt16_fail

    movi    a10, g_fb1; movi a11, g_fb2; movi a12, 1024; call8 memeq
    bnez    a10, .Lt16_fail         /* Companion vs Repeater Russian screens MUST differ! */

    /* Check screen_mode = 2 (OFF) returns 0 */
    movi    a8, 2; s32i a8, a4, 20
    movi    a10, g_ui; movi a11, g_node; movi a12, 71500; movi a13, g_fb1
    call8   mc_ui_render
    bnez    a10, .Lt16_fail

    movi    a2, 1
    retw.n
.Lt16_fail:
    movi    a2, 0
    retw.n
    .size test_ui_btn_and_render, .-test_ui_btn_and_render


/* Helper: call mc_repeater_cli with NUL-terminated cmd (a2=node, a3=cmd_cstr, a4=resp, a5=cap) */
    .align 4
    .type cli_cstr, @function
cli_cstr:
    entry   sp, 32
    mov     a10, a3
    call8   str_len
    mov     a12, a10                /* cmd_len */
    mov     a10, a2                 /* node */
    mov     a11, a3                 /* cmd */
    mov     a13, a4                 /* resp */
    mov     a14, a5                 /* cap */
    call8   mc_repeater_cli
    mov     a2, a10
    retw.n
    .size cli_cstr, .-cli_cstr

/* ============================================================================
 * TEST 17: Phase 2 Core Bug-Fix Patches (#58, #50, #32, #57, #49, #22, dynamic CR)
 * ============================================================================ */
    .align 4
    .type test_phase2_core_bugfixes, @function
test_phase2_core_bugfixes:
    entry   sp, 64

    /* Init node as Repeater with real keypair */
    movi    a10, g_node; movi a11, NODE_STRUCT_SIZE; call8 memzero
    movi    a10, 0x55; call8 init_test_keypair
    movi    a10, g_node; movi a11, g_prv; movi a12, 64; call8 memcopy
    movi    a10, g_node + NODE_OFF_PUB_KEY; movi a11, g_pub; movi a12, 32; call8 memcopy
    movi    a4, g_node
    movi    a8, MC_ADV_TYPE_REPEATER; s8i a8, a4, NODE_OFF_ROLE
    movi    a8, 1;  s16i a8, a4, NODE_OFF_FLAGS   /* repeat_enabled = 1 */
    movi    a8, 64; s8i a8, a4, NODE_OFF_MAX_HOPS /* test hard 63-hop cap even if cfg=64 */
    movi    a8, 1700000000; s32i a8, a4, NODE_OFF_RTC_SEC
    movi    a10, g_node + NODE_OFF_NAME; movi a11, .Lr_europe; movi a12, 6; call8 memcopy

    /* 17a. FIX #58: ADVERT with unsigned tail > 32B (payload_len = 133) rejected by advert.S & mesh.S BEFORE SeenTable! */
    movi    a10, g_pkt1; movi a11, PKT_STRUCT_SIZE; call8 memzero
    movi    a10, g_node; movi a11, g_pkt1
    call8   mc_advert_build_packet
    movi    a8, 1; bne a10, a8, .Lt17_fail
    /* Valid advert verifies */
    movi    a10, g_pkt1; call8 mc_advert_verify_packet
    movi    a8, 1; bne a10, a8, .Lt17_fail
    /* Extend payload_len to 133 (> 132 = 100 + 32) -> MUST FAIL #58! */
    movi    a4, g_pkt1
    movi    a8, 133; s16i a8, a4, PKT_OFF_PAYLOAD_LEN
    movi    a10, g_pkt1; call8 mc_advert_verify_packet
    bnez    a10, .Lt17_fail
    /* Also check mesh.S drops it BEFORE adding to node's embedded SeenTable! */
    movi    a10, g_node; movi a11, g_pkt1
    call8   mc_mesh_route_rx
    bnez    a10, .Lt17_fail
    movi    a4, g_node
    movi    a9, NODE_OFF_SEEN + SEEN_OFF_COUNT
    add     a9, a4, a9
    l32i    a8, a9, 0
    bnez    a8, .Lt17_fail          /* SeenTable MUST remain clean! */

    /* 17b. FIX #50: TRACE with path_len == 63 is NOT forwarded (ROUTE_DROP)! */
    movi    a10, g_pkt1; movi a11, PKT_STRUCT_SIZE; call8 memzero
    movi    a4, g_pkt1
    movi    a8, (MC_PT_TRACE << 2) | MC_ROUTE_DIRECT
    s8i     a8, a4, PKT_OFF_HEADER
    movi    a8, 63; s8i a8, a4, PKT_OFF_PATH_LEN
    movi    a8, 73; s16i a8, a4, PKT_OFF_PAYLOAD_LEN  /* 9B hdr + 64 1-byte hashes */
    movi    a5, g_node
    l8ui    a8, a5, NODE_OFF_PUB_KEY
    addi    a9, a4, PKT_OFF_PAYLOAD + 9 + 63
    s8i     a8, a9, 0               /* match our pub[0] at hop 63 */
    movi    a10, g_node; movi a11, g_pkt1
    call8   mc_mesh_route_rx
    bnez    a10, .Lt17_fail         /* MUST drop (0), NOT forward (4) at 63 hops! */

    /* 17c. FIX #32: FLOOD with 63 hops is capped (NOT forwarded) */
    movi    a10, g_pkt1; movi a11, PKT_STRUCT_SIZE; call8 memzero
    movi    a4, g_pkt1
    movi    a8, (MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD
    s8i     a8, a4, PKT_OFF_HEADER
    movi    a8, 63; s8i a8, a4, PKT_OFF_PATH_LEN
    movi    a8, 4;  s16i a8, a4, PKT_OFF_PAYLOAD_LEN
    movi    a10, g_node; movi a11, g_pkt1
    call8   mc_mesh_route_rx
    movi    a8, ROUTE_FORWARD_FLOOD; beq a10, a8, .Lt17_fail /* MUST NOT forward at 63 hops! */

    /* 17d. FIX #57: Truncated CMD_SET_DEFAULT_FLOOD_SCOPE (len=10 in 2..47) -> ERR; len=1 -> OK */
    movi    a4, g_buf2
    movi    a8, '<'; s8i a8, a4, 0
    movi    a8, 10;  s8i a8, a4, 1
    movi    a8, 0;   s8i a8, a4, 2
    movi    a8, CMD_SET_DEFAULT_FLOOD_SCOPE; s8i a8, a4, 3
    movi    a10, g_node; movi a11, g_buf2; movi a12, 13; movi a13, g_buf1; movi a14, 128
    call8   mc_companion_handle_frame
    movi    a4, g_buf1
    l8ui    a8, a4, 3; movi a9, RESP_CODE_ERR; bne a8, a9, .Lt17_fail

    /* 1-byte CMD_SET_DEFAULT_FLOOD_SCOPE clears scope -> RESP_CODE_OK */
    movi    a4, g_buf2
    movi    a8, 1; s8i a8, a4, 1
    movi    a10, g_node; movi a11, g_buf2; movi a12, 4; movi a13, g_buf1; movi a14, 128
    call8   mc_companion_handle_frame
    movi    a4, g_buf1
    l8ui    a8, a4, 3; movi a9, RESP_CODE_OK; bne a8, a9, .Lt17_fail

    /* 17e. FIX #49: Companion frame > COMP_MAX_FRAME_SIZE (177B) dropped (returns 0)! */
    movi    a4, g_buf2
    movi    a8, '<'; s8i a8, a4, 0
    movi    a8, 177; s8i a8, a4, 1
    movi    a8, 0;   s8i a8, a4, 2
    movi    a8, CMD_GET_DEVICE_TIME; s8i a8, a4, 3
    movi    a10, g_node; movi a11, g_buf2; movi a12, 180; movi a13, g_buf1; movi a14, 256
    call8   mc_companion_handle_frame
    bnez    a10, .Lt17_fail

    /* 17f. FIX #22 + Phase 2 Repeater CLI (empty guest.password/owner.info reset, mcrs, fw, seen.size 160..512, flood.ttl) */
    movi    a10, g_node; movi a11, .Lb17_set_gp; movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a10, g_node; movi a11, .Lb17_clr_gp; movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a10, g_node; movi a11, .Lb17_get_gp; movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a8, 2; bne a10, a8, .Lt17_fail
    movi    a10, g_buf1; movi a11, .Lb17_empty_g; movi a12, 2; call8 memeq
    beqz    a10, .Lt17_fail

    movi    a10, g_node; movi a11, .Lb17_set_oi; movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a10, g_node; movi a11, .Lb17_clr_oi; movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a10, g_node; movi a11, .Lb17_get_oi; movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a8, 2; bne a10, a8, .Lt17_fail

    /* mcrs & fw return non-empty responses */
    movi    a10, g_node; movi a11, .Lb17_mcrs; movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a8, 10; bltu a10, a8, .Lt17_fail
    movi    a10, g_node; movi a11, .Lb17_fw;   movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a8, 5;  bltu a10, a8, .Lt17_fail

    /* seen.size rejects 100 (<160), accepts 256, reports "> 256" */
    movi    a10, g_node; movi a11, .Lb17_ss_bad; movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a4, g_buf1; l8ui a8, a4, 0; movi a9, 'E'; bne a8, a9, .Lt17_fail
    movi    a10, g_node; movi a11, .Lb17_ss_ok;  movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a10, g_node; movi a11, .Lb17_gs;     movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a8, 5; bne a10, a8, .Lt17_fail
    movi    a10, g_buf1; movi a11, .Lb17_gs_exp; movi a12, 5; call8 memeq
    beqz    a10, .Lt17_fail

    /* flood.ttl */
    movi    a10, g_node; movi a11, .Lb17_sft_ok; movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a10, g_node; movi a11, .Lb17_gft;    movi a12, g_buf1; movi a13, 128; call8 cli_cstr
    movi    a8, 4; bne a10, a8, .Lt17_fail
    movi    a10, g_buf1; movi a11, .Lb17_gft_exp; movi a12, 4; call8 memeq
    beqz    a10, .Lt17_fail

    /* 17g. mc_radio_dynamic_cr: SF8 (thr_x4=-40), base CR=6
     *   snr_x4=+24 (+6 dB -> margin=64 >= 60) -> CR 5
     *   snr_x4=0   (0 dB  -> margin=40 mid)   -> base CR 6
     *   snr_x4=-20 (-5 dB -> margin=20 < 28)  -> CR 8 */
    movi    a4, g_rcfg
    movi    a8, 8; s8i a8, a4, RCFG_OFF_SF
    movi    a8, 6; s8i a8, a4, RCFG_OFF_CR
    movi    a10, g_rcfg; movi a11, 24;  call8 mc_radio_dynamic_cr
    movi    a8, 5; bne a10, a8, .Lt17_fail
    movi    a10, g_rcfg; movi a11, 0;   call8 mc_radio_dynamic_cr
    movi    a8, 6; bne a10, a8, .Lt17_fail
    movi    a10, g_rcfg; movi a11, -20; call8 mc_radio_dynamic_cr
    movi    a8, 8; bne a10, a8, .Lt17_fail

    movi    a2, 1
    retw.n
.Lt17_fail:
    movi    a2, 0
    retw.n
    .size test_phase2_core_bugfixes, .-test_phase2_core_bugfixes


/* ============================================================================
 * Master Test Runner
 * ============================================================================ */
    .align 4
    .type run_all_tests, @function
run_all_tests:
    entry   sp, 32
    movi    a4, g_fail_count; movi a5, 0; s32i a5, a4, 0

    call8   test_mcrs_v3_cmd;           mov a11, a10; movi a10, .Lt1_name;  call8 report_test
    call8   test_ack_table_32_slots;    mov a11, a10; movi a10, .Lt2_name;  call8 report_test
    call8   test_flood_guard;           mov a11, a10; movi a10, .Lt3_name;  call8 report_test
    call8   test_pass_throttle;         mov a11, a10; movi a10, .Lt4_name;  call8 report_test
    call8   test_dutycycle_shared;      mov a11, a10; movi a10, .Lt5_name;  call8 report_test
    call8   test_regions_vectors;       mov a11, a10; movi a10, .Lt6_name;  call8 report_test
    call8   test_room_server;           mov a11, a10; movi a10, .Lt7_name;  call8 report_test
    call8   test_timesync_ed25519;      mov a11, a10; movi a10, .Lt8_name;  call8 report_test
    call8   test_bridge_lvsitanos;      mov a11, a10; movi a10, .Lt9_name;  call8 report_test
    call8   test_mqtt_ws_jwt;           mov a11, a10; movi a10, .Lt10_name; call8 report_test
    call8   test_storage_powerfail;     mov a11, a10; movi a10, .Lt11_name; call8 report_test
    call8   test_lfs_upstream_key;      mov a11, a10; movi a10, .Lt12_name; call8 report_test
    call8   test_crash_and_noise;       mov a11, a10; movi a10, .Lt13_name; call8 report_test
    call8   test_lpp_and_sensors;       mov a11, a10; movi a10, .Lt14_name; call8 report_test
    call8   test_gps_nmea_coherent;     mov a11, a10; movi a10, .Lt15_name; call8 report_test
    call8   test_ui_btn_and_render;     mov a11, a10; movi a10, .Lt16_name; call8 report_test
    call8   test_phase2_core_bugfixes;  mov a11, a10; movi a10, .Lt17_name; call8 report_test

    movi    a4, g_fail_count
    l32i    a5, a4, 0
    bnez    a5, .Lrat_fail
    movi    a10, .Ls_all_ok
    movi    a11, 60
    call8   write_str
    movi    a2, 0
    retw.n
.Lrat_fail:
    movi    a10, .Ls_any_fail
    movi    a11, 48
    call8   write_str
    movi    a2, 1
    retw.n
    .size run_all_tests, .-run_all_tests
