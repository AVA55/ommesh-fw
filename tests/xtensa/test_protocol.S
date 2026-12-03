/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — QEMU Protocol Core & SX1262 Test Suite
 * Runs live under `qemu-xtensa-static -cpu dc232b` (Linux Xtensa syscall ABI:
 *   SYS_write = 13: a2=13, a6=fd, a3=buf, a4=len;
 *   SYS_exit  = 118: a2=118, a6=code).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .section .rodata
    .align 4
.Ls_pass_pfx:   .ascii "[PASS] "
.Ls_fail_pfx:   .ascii "[FAIL] "
.Ls_nl:         .ascii "\n"
.Ls_all_ok:     .ascii "=== ALL XTENSA PROTOCOL & SX1262 TESTS PASSED ===\n"
.Ls_any_fail:   .ascii "=== SOME XTENSA TESTS FAILED ===\n"

.Lt1_name:      .asciz "packet_roundtrip_flood"
.Lt2_name:      .asciz "packet_roundtrip_tc"
.Lt3_name:      .asciz "packet_reject_bad"
.Lt4_name:      .asciz "packet_hash_trace"
.Lt5_name:      .asciz "seen_dedup_ring"
.Lt6_name:      .asciz "advert_encode_data_utf8"
.Lt7_name:      .asciz "advert_build_verify"
.Lt8_name:      .asciz "radio_airtime_ms"
.Lt9_name:      .asciz "mesh_route_rx"
.Lt10_name:     .asciz "repeater_cli"
.Lt11_name:     .asciz "companion_v14_frames"
.Lt12_name:     .asciz "sx1262_mock_spi_fem"

/* Reference raw frames from meshcore_rust packet.rs */
.Lexp_flood:    .byte 0x09, 0x03, 0xAA, 0xBB, 0xCC, 1, 2, 3, 4, 5
.Lexp_tc:       .byte 0x10, 0x34, 0x12, 0xCD, 0xAB, 0x41, 7, 8, 9

.Lbad_1b:       .byte 0x09
.Lbad_ver:      .byte 0x49, 0x00, 0x01
.Lbad_mode3:    .byte 0x09, 0xC0, 0x01
.Lbad_trunc:    .byte 0x09, 0x05, 0x01, 0x02
.Lbad_tc:       .byte 0x00, 0x01
.Lok_empty_pay: .byte 0x09, 0x00

.Lstr_rust_rptr: .ascii "Rust Rptr"
/* Cyrillic UTF-8 string (each Cyrillic letter is 2 bytes = 58 bytes total) */
.Lstr_utf8_long:
    .byte 0xD0,0xA0, 0xD0,0xB5, 0xD1,0x82, 0xD1,0x80, 0xD0,0xB0, 0xD0,0xBD
    .byte 0xD1,0x81, 0xD0,0xBB, 0xD1,0x8F, 0xD1,0x82, 0xD0,0xBE, 0xD1,0x80
    .byte 0x2D, 0xD0,0xBD, 0xD0,0xB0, 0x2D, 0xD0,0xBA, 0xD1,0x80, 0xD1,0x8B
    .byte 0xD1,0x88, 0xD0,0xB5
.equ UTF8_LONG_LEN, 40

/* CLI test strings */
.Lcli_ver:      .asciz "ver\r\n"
.Lcli_ver_exp:  .asciz "v1.18.0-asm"
.Lcli_sname:    .asciz "set name HeltecV4"
.Lcli_gname:    .asciz "get name"
.Lcli_gname_exp:.asciz "> HeltecV4"
.Lcli_gfreq:    .asciz "get freq"
.Lcli_gfreq_exp:.asciz "> 869.618"
.Lcli_gradio:   .asciz "get radio"
.Lcli_grad_exp: .asciz "> 869.618,62.500,8,5"
.Lcli_stx_ok:   .asciz "set tx 14"
.Lcli_stx_bad:  .asciz "set tx 99"
.Lcli_clock:    .asciz "clock"
.Lcli_stats:    .asciz "stats"
.Lcli_nbrs:     .asciz "neighbors"
.Lcli_adv:      .asciz "advert"
.Lcli_prv:      .asciz "get prv.key"
.Lcli_reb:      .asciz "reboot"
.Lcli_ok:       .asciz "OK"

/* Companion binary frames */
.Lcf_devq:      .byte '<', 2, 0, CMD_DEVICE_QUERY, 3
.Lcf_appstart:  .byte '<', 8, 0, CMD_APP_START, 1, 0, 0, 0, 0, 0, 0
.Lcf_settime:   .byte '<', 5, 0, CMD_SET_DEVICE_TIME, 0x78, 0x56, 0x34, 0x12
.Lcf_gettime:   .byte '<', 1, 0, CMD_GET_DEVICE_TIME
.Lcf_setname:   .byte '<', 5, 0, CMD_SET_ADVERT_NAME, 'T','3','S','3'
.Lcf_setradio:  .byte '<', 11, 0, CMD_SET_RADIO_PARAMS
                .byte 0xF0, 0x49, 0x0D, 0x00   /* 870896 kHz */
                .byte 0x48, 0xE8, 0x01, 0x00   /* 125000 Hz */
                .byte 9, 6                     /* SF9, CR6 */
.Lcf_settx:     .byte '<', 2, 0, CMD_SET_RADIO_TX_POWER, 18
.Lcf_getcont:   .byte '<', 1, 0, CMD_GET_CONTACTS
.Lcf_syncmsg:   .byte '<', 1, 0, CMD_SYNC_NEXT_MESSAGE
.Lcf_getbatt:   .byte '<', 1, 0, CMD_GET_BATT_AND_STORAGE
.Lcf_expprv:    .byte '<', 1, 0, CMD_EXPORT_PRIVATE_KEY

.Lrf_tx_msg:    .ascii "MeshCore-Xtensa-LoRa!"
.Lrf_rx_msg:    .ascii "RX-Frame-From-Peer"

    .bss
    .align 4
g_fail_count:   .space 4
g_pkt1:         .space PKT_STRUCT_SIZE
g_pkt2:         .space PKT_STRUCT_SIZE
g_raw:          .space 264
g_hash1:        .space 8
g_hash2:        .space 8
g_seen:         .space SEEN_STRUCT_SIZE
g_adv_buf:      .space 32
g_rcfg:         .space RCFG_STRUCT_SIZE
g_node:         .space NODE_STRUCT_SIZE
g_peer_node:    .space NODE_STRUCT_SIZE
g_cli_resp:     .space 256
g_comp_out:     .space 256
g_rx_out:       .space 256
g_seed:         .space 32

    .text

/* ----------------------------------------------------------------------------
 * Linux Xtensa entry point `_start` (NOT entered via call8!)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global _start
    .type _start, @function
_start:
    /* Align stack to 16 bytes and reserve 32B save area */
    movi    a8, -16
    and     sp, sp, a8
    addi    sp, sp, -32

    call8   run_all_tests
    mov     a6, a10                 /* exit code = fail_count */
    movi    a2, 118                 /* __NR_exit */
    syscall
    .size _start, .-_start


/* ----------------------------------------------------------------------------
 * Helper: write(1, buf=a2, len=a3)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type sys_write_stdout, @function
sys_write_stdout:
    entry   sp, 16
    mov     a4, a3                  /* arg3 = len */
    mov     a3, a2                  /* arg2 = buf */
    movi    a6, 1                   /* arg1 = stdout fd */
    movi    a2, 13                  /* __NR_write */
    syscall
    retw.n
    .size sys_write_stdout, .-sys_write_stdout

/* Helper: print NUL-terminated string a2 */
    .align 4
    .type print_cstr, @function
print_cstr:
    entry   sp, 32
    mov     a3, a2
    movi    a4, 0
.Lpc_len:
    add     a8, a3, a4
    l8ui    a9, a8, 0
    beqz    a9, .Lpc_go
    addi    a4, a4, 1
    j       .Lpc_len
.Lpc_go:
    mov     a10, a3
    mov     a11, a4
    call8   sys_write_stdout
    retw.n
    .size print_cstr, .-print_cstr

/* Helper: report(name=a2, ok=a3) */
    .align 4
    .type report_test, @function
report_test:
    entry   sp, 32
    beqz    a3, .Lrt_f
    movi    a10, .Ls_pass_pfx
    movi    a11, 7
    call8   sys_write_stdout
    j       .Lrt_n
.Lrt_f:
    movi    a8, g_fail_count
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
    movi    a10, .Ls_fail_pfx
    movi    a11, 7
    call8   sys_write_stdout
.Lrt_n:
    mov     a10, a2
    call8   print_cstr
    movi    a10, .Ls_nl
    movi    a11, 1
    call8   sys_write_stdout
    retw.n
    .size report_test, .-report_test

/* Helper: memeq(a=a2, b=a3, len=a4) -> 1 if equal else 0 */
    .align 4
    .type memeq, @function
memeq:
    entry   sp, 16
.Lme_loop:
    beqz    a4, .Lme_yes
    l8ui    a8, a2, 0
    l8ui    a9, a3, 0
    bne     a8, a9, .Lme_no
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lme_loop
.Lme_yes:
    movi    a2, 1
    retw.n
.Lme_no:
    movi    a2, 0
    retw.n
    .size memeq, .-memeq

/* Helper: memzero(ptr=a2, len=a3) */
    .align 4
    .type memzero, @function
memzero:
    entry   sp, 16
    movi    a8, 0
.Lmz_loop:
    beqz    a3, .Lmz_done
    s8i     a8, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, -1
    j       .Lmz_loop
.Lmz_done:
    retw.n
    .size memzero, .-memzero


/* ----------------------------------------------------------------------------
 * Helper: init_test_node(NodeState *n=a2, u8 seed_byte=a3)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type init_test_node, @function
init_test_node:
    entry   sp, 32
    mov     a10, a2
    movi    a11, NODE_STRUCT_SIZE
    call8   memzero

    /* Fill g_seed with seed_byte + i */
    movi    a4, g_seed
    movi    a8, 0
.Lin_seed:
    add     a9, a3, a8
    add     a10, a4, a8
    s8i     a9, a10, 0
    addi    a8, a8, 1
    movi    a9, 32
    bltu    a8, a9, .Lin_seed

    /* Derive keypair */
    mov     a10, a4
    addi    a11, a2, NODE_OFF_PRV_KEY
    addi    a12, a2, NODE_OFF_PUB_KEY
    call8   mc_ed25519_from_seed

    /* Default radio: 869.618 MHz, 62.5 kHz, SF8, CR5, TX 10dBm, pre 32 */
    movi    a8, 869618000
    s32i    a8, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    movi    a8, 62500
    s32i    a8, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    movi    a8, 8
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    movi    a8, 5
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_CR
    movi    a8, 10
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    movi    a8, 0x0F
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_FLAGS
    movi    a8, 32
    s16i    a8, a2, NODE_OFF_RADIO + RCFG_OFF_PREAMBLE
    movi    a8, 0x14
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_SW_HI
    movi    a8, 0x24
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_SW_LO

    /* Role=REPEATER(2), max_hops=64, flags=1 (repeat_enabled), batt=4120mV, rtc=1700000000 */
    movi    a8, MC_ADV_TYPE_REPEATER
    s8i     a8, a2, NODE_OFF_ROLE
    movi    a8, 64
    s8i     a8, a2, NODE_OFF_MAX_HOPS
    movi    a8, 1
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a8, 4120
    s16i    a8, a2, NODE_OFF_BATT_MV
    movi    a8, 1700000000
    s32i    a8, a2, NODE_OFF_RTC_SEC
    retw.n
    .size init_test_node, .-init_test_node


/* ----------------------------------------------------------------------------
 * Main Test Suite
 * ---------------------------------------------------------------------------- */
    .align 4
    .type run_all_tests, @function
run_all_tests:
    entry   sp, 64

    /* ===== TEST 1: packet_roundtrip_flood ===== */
    movi    a2, g_pkt1
    mov     a10, a2
    movi    a11, PKT_STRUCT_SIZE
    call8   memzero

    /* TXT_MSG (2) << 2 | FLOOD (1) = 0x09, path_len=3, path=[AA,BB,CC], payload=[1..5] */
    movi    a8, 0x09
    s8i     a8, a2, PKT_OFF_HEADER
    movi    a8, 3
    s8i     a8, a2, PKT_OFF_PATH_LEN
    movi    a8, 0xAA
    s8i     a8, a2, PKT_OFF_PATH + 0
    movi    a8, 0xBB
    s8i     a8, a2, PKT_OFF_PATH + 1
    movi    a8, 0xCC
    s8i     a8, a2, PKT_OFF_PATH + 2
    movi    a8, 5
    s16i    a8, a2, PKT_OFF_PAYLOAD_LEN
    movi    a8, 1
    s8i     a8, a2, PKT_OFF_PAYLOAD + 0
    movi    a8, 2
    s8i     a8, a2, PKT_OFF_PAYLOAD + 1
    movi    a8, 3
    s8i     a8, a2, PKT_OFF_PAYLOAD + 2
    movi    a8, 4
    s8i     a8, a2, PKT_OFF_PAYLOAD + 3
    movi    a8, 5
    s8i     a8, a2, PKT_OFF_PAYLOAD + 4

    mov     a10, a2
    movi    a11, g_raw
    call8   mc_packet_encode
    movi    a3, 0
    movi    a8, 10
    bne     a10, a8, .Lt1_rep
    movi    a10, g_raw
    movi    a11, .Lexp_flood
    movi    a12, 10
    call8   memeq
    beqz    a10, .Lt1_rep
    movi    a10, g_raw
    movi    a11, 10
    movi    a12, g_pkt2
    call8   mc_packet_parse
    beqz    a10, .Lt1_rep
    movi    a4, g_pkt2
    l16ui   a8, a4, PKT_OFF_PAYLOAD_LEN
    movi    a9, 5
    bne     a8, a9, .Lt1_rep
    movi    a3, 1
.Lt1_rep:
    movi    a10, .Lt1_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 2: packet_roundtrip_tc ===== */
    movi    a2, g_pkt1
    mov     a10, a2
    movi    a11, PKT_STRUCT_SIZE
    call8   memzero
    movi    a8, 0x10                /* ADVERT(4)<<2 | TRANSPORT_FLOOD(0) */
    s8i     a8, a2, PKT_OFF_HEADER
    movi    a8, 0x1234
    s16i    a8, a2, PKT_OFF_TC0
    movi    a8, 0xABCD
    s16i    a8, a2, PKT_OFF_TC1
    movi    a8, 0x41                /* hash_size=2, count=1 */
    s8i     a8, a2, PKT_OFF_PATH_LEN
    movi    a8, 7
    s8i     a8, a2, PKT_OFF_PATH + 0
    movi    a8, 8
    s8i     a8, a2, PKT_OFF_PATH + 1
    movi    a8, 1
    s16i    a8, a2, PKT_OFF_PAYLOAD_LEN
    movi    a8, 9
    s8i     a8, a2, PKT_OFF_PAYLOAD + 0

    mov     a10, a2
    movi    a11, g_raw
    call8   mc_packet_encode
    movi    a3, 0
    movi    a8, 9
    bne     a10, a8, .Lt2_rep
    movi    a10, g_raw
    movi    a11, .Lexp_tc
    movi    a12, 9
    call8   memeq
    beqz    a10, .Lt2_rep
    movi    a10, g_raw
    movi    a11, 9
    movi    a12, g_pkt2
    call8   mc_packet_parse
    beqz    a10, .Lt2_rep
    movi    a4, g_pkt2
    l16ui   a8, a4, PKT_OFF_TC0
    movi    a9, 0x1234
    bne     a8, a9, .Lt2_rep
    l16ui   a8, a4, PKT_OFF_TC1
    movi    a9, 0xABCD
    bne     a8, a9, .Lt2_rep
    movi    a3, 1
.Lt2_rep:
    movi    a10, .Lt2_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 3: packet_reject_bad ===== */
    movi    a3, 0
    movi    a10, .Lbad_1b
    movi    a11, 0
    movi    a12, g_pkt1
    call8   mc_packet_parse
    bnez    a10, .Lt3_rep
    movi    a10, .Lbad_1b
    movi    a11, 1
    movi    a12, g_pkt1
    call8   mc_packet_parse
    bnez    a10, .Lt3_rep
    movi    a10, .Lbad_ver
    movi    a11, 3
    movi    a12, g_pkt1
    call8   mc_packet_parse
    bnez    a10, .Lt3_rep
    movi    a10, .Lbad_mode3
    movi    a11, 3
    movi    a12, g_pkt1
    call8   mc_packet_parse
    bnez    a10, .Lt3_rep
    movi    a10, .Lbad_trunc
    movi    a11, 4
    movi    a12, g_pkt1
    call8   mc_packet_parse
    bnez    a10, .Lt3_rep
    movi    a10, .Lbad_tc
    movi    a11, 2
    movi    a12, g_pkt1
    call8   mc_packet_parse
    bnez    a10, .Lt3_rep
    /* Empty payload must succeed */
    movi    a10, .Lok_empty_pay
    movi    a11, 2
    movi    a12, g_pkt1
    call8   mc_packet_parse
    beqz    a10, .Lt3_rep
    movi    a3, 1
.Lt3_rep:
    movi    a10, .Lt3_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 4: packet_hash_trace ===== */
    movi    a3, 0
    movi    a2, g_pkt1
    mov     a10, a2
    movi    a11, PKT_STRUCT_SIZE
    call8   memzero
    movi    a8, (MC_PT_TRACE << 2) | MC_ROUTE_DIRECT
    s8i     a8, a2, PKT_OFF_HEADER
    movi    a8, 0
    s8i     a8, a2, PKT_OFF_PATH_LEN
    movi    a8, 3
    s16i    a8, a2, PKT_OFF_PAYLOAD_LEN
    movi    a8, 0x11
    s8i     a8, a2, PKT_OFF_PAYLOAD
    mov     a10, a2
    movi    a11, g_hash1
    call8   mc_packet_hash
    movi    a8, 2
    s8i     a8, a2, PKT_OFF_PATH_LEN
    mov     a10, a2
    movi    a11, g_hash2
    call8   mc_packet_hash
    /* Must differ for TRACE! */
    movi    a10, g_hash1
    movi    a11, g_hash2
    movi    a12, 8
    call8   memeq
    bnez    a10, .Lt4_rep
    /* Must be equal for TXT_MSG even with different path_len */
    movi    a8, (MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD
    s8i     a8, a2, PKT_OFF_HEADER
    movi    a8, 0
    s8i     a8, a2, PKT_OFF_PATH_LEN
    mov     a10, a2
    movi    a11, g_hash1
    call8   mc_packet_hash
    movi    a8, 4
    s8i     a8, a2, PKT_OFF_PATH_LEN
    mov     a10, a2
    movi    a11, g_hash2
    call8   mc_packet_hash
    movi    a10, g_hash1
    movi    a11, g_hash2
    movi    a12, 8
    call8   memeq
    beqz    a10, .Lt4_rep
    movi    a3, 1
.Lt4_rep:
    movi    a10, .Lt4_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 5: seen_dedup_ring ===== */
    movi    a3, 0
    movi    a10, g_seen
    movi    a11, SEEN_STRUCT_SIZE
    call8   memzero
    movi    a10, g_seen
    movi    a11, g_hash1
    call8   mc_seen_check_add
    bnez    a10, .Lt5_rep           /* first add -> 0 */
    movi    a10, g_seen
    movi    a11, g_hash1
    call8   mc_seen_check_add
    beqz    a10, .Lt5_rep           /* duplicate -> 1 */
    /* Insert 130 distinct hashes to test ring wrap-around */
    movi    a4, 0
.Lt5_wrap:
    movi    a5, g_hash2
    s32i    a4, a5, 0
    movi    a8, 0xCAFEBABE
    s32i    a8, a5, 4
    movi    a10, g_seen
    mov     a11, a5
    call8   mc_seen_check_add
    bnez    a10, .Lt5_rep
    addi    a4, a4, 1
    movi    a8, 130
    bltu    a4, a8, .Lt5_wrap
    /* Original g_hash1 was evicted -> returns 0 now */
    movi    a10, g_seen
    movi    a11, g_hash1
    call8   mc_seen_check_add
    bnez    a10, .Lt5_rep
    movi    a3, 1
.Lt5_rep:
    movi    a10, .Lt5_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 6: advert_encode_data_utf8 ===== */
    movi    a3, 0
    movi    a8, g_adv_buf
    s32i    a8, sp, 0               /* 7th arg = out32 */
    movi    a10, MC_ADV_TYPE_REPEATER
    movi    a11, 55750000
    movi    a12, 37617500
    movi    a13, 1
    movi    a14, .Lstr_rust_rptr
    movi    a15, 9
    call8   mc_advert_encode_data
    movi    a8, 18                  /* 1 + 8 + 9 */
    bne     a10, a8, .Lt6_rep
    movi    a4, g_adv_buf
    l8ui    a8, a4, 0
    movi    a9, MC_ADV_TYPE_REPEATER | MC_ADV_LATLON_MASK | MC_ADV_NAME_MASK
    bne     a8, a9, .Lt6_rep
    /* Test UTF-8 safe cut on long Cyrillic string (no loc, 31 bytes max -> must cut at 30, not split 2B char!) */
    movi    a8, g_adv_buf
    s32i    a8, sp, 0
    movi    a10, MC_ADV_TYPE_REPEATER
    movi    a11, 0
    movi    a12, 0
    movi    a13, 0
    movi    a14, .Lstr_utf8_long
    movi    a15, UTF8_LONG_LEN
    call8   mc_advert_encode_data
    /* Bytes [0..29] of .Lstr_utf8_long: 24 bytes (12 Cyr) + '-' (24) + 'н'(25,26) + 'а'(27,28) + '-'(29) + 'к'(30,31) -> cut at 30! + 1 flag = 31 */
    movi    a8, 31
    bne     a10, a8, .Lt6_rep
    movi    a3, 1
.Lt6_rep:
    movi    a10, .Lt6_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 7: advert_build_verify ===== */
    movi    a3, 0
    movi    a10, g_node
    movi    a11, 0x11
    call8   init_test_node
    /* Set node name = "V4" */
    movi    a4, g_node
    movi    a8, 'V'
    s8i     a8, a4, NODE_OFF_NAME + 0
    movi    a8, '4'
    s8i     a8, a4, NODE_OFF_NAME + 1
    movi    a8, 0
    s8i     a8, a4, NODE_OFF_NAME + 2

    mov     a10, a4
    movi    a11, g_pkt1
    call8   mc_advert_build_packet
    beqz    a10, .Lt7_rep

    movi    a10, g_pkt1
    call8   mc_advert_verify_packet
    beqz    a10, .Lt7_rep

    /* Tamper 1 byte in timestamp -> verify MUST return 0 */
    movi    a4, g_pkt1
    l8ui    a8, a4, PKT_OFF_PAYLOAD + 32
    addi    a8, a8, 1
    s8i     a8, a4, PKT_OFF_PAYLOAD + 32
    mov     a10, a4
    call8   mc_advert_verify_packet
    bnez    a10, .Lt7_rep
    movi    a3, 1
.Lt7_rep:
    movi    a10, .Lt7_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 8: radio_airtime_ms ===== */
    movi    a3, 0
    /* SF8, BW 62500, CR 5, pre 32, len 10 -> exact 242 ms */
    movi    a4, g_rcfg
    movi    a8, 869618000
    s32i    a8, a4, RCFG_OFF_FREQ_HZ
    movi    a8, 62500
    s32i    a8, a4, RCFG_OFF_BW_HZ
    movi    a8, 8
    s8i     a8, a4, RCFG_OFF_SF
    movi    a8, 5
    s8i     a8, a4, RCFG_OFF_CR
    movi    a8, 32
    s16i    a8, a4, RCFG_OFF_PREAMBLE

    mov     a10, a4
    movi    a11, 10
    call8   mc_radio_airtime_ms
    movi    a8, 242
    bne     a10, a8, .Lt8_rep

    /* SF12, BW 125000, CR 5, pre 16, len 255 -> 9281 ms (> 8000) */
    movi    a8, 125000
    s32i    a8, a4, RCFG_OFF_BW_HZ
    movi    a8, 12
    s8i     a8, a4, RCFG_OFF_SF
    movi    a8, 16
    s16i    a8, a4, RCFG_OFF_PREAMBLE
    mov     a10, a4
    movi    a11, 255
    call8   mc_radio_airtime_ms
    movi    a8, 9281
    bne     a10, a8, .Lt8_rep
    movi    a3, 1
.Lt8_rep:
    movi    a10, .Lt8_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 9: mesh_route_rx ===== */
    movi    a3, 0
    movi    a10, g_node
    movi    a11, 0x22
    call8   init_test_node
    movi    a10, g_peer_node
    movi    a11, 0x33
    call8   init_test_node

    /* 9a. Peer ADVERT FLOOD -> updates neighbor & returns ROUTE_FORWARD_FLOOD(2) */
    movi    a10, g_peer_node
    movi    a11, g_pkt1
    call8   mc_advert_build_packet
    movi    a4, g_pkt1
    movi    a8, 28                  /* snr = +7.0 dB */
    s8i     a8, a4, PKT_OFF_SNR
    movi    a10, g_node
    mov     a11, a4
    call8   mc_mesh_route_rx
    movi    a8, ROUTE_FORWARD_FLOOD
    bne     a10, a8, .Lt9_rep
    /* Verify neighbor_count == 1 and path_len incremented to 1 with our pub_key[0] */
    movi    a5, g_node
    l32i    a8, a5, NODE_OFF_NEIGHBOR_COUNT
    movi    a9, 1
    bne     a8, a9, .Lt9_rep
    l8ui    a8, a4, PKT_OFF_PATH_LEN
    bne     a8, a9, .Lt9_rep
    l8ui    a8, a4, PKT_OFF_PATH
    l8ui    a9, a5, NODE_OFF_PUB_KEY
    bne     a8, a9, .Lt9_rep

    /* 9b. Duplicate same packet -> ROUTE_DROP(0) */
    mov     a10, a5
    mov     a11, a4
    call8   mc_mesh_route_rx
    bnez    a10, .Lt9_rep

    /* 9c. DIRECT packet with our hop first -> strips hop, ROUTE_FORWARD_DIRECT(3) */
    mov     a10, a4
    movi    a11, PKT_STRUCT_SIZE
    call8   memzero
    movi    a8, (MC_PT_TXT_MSG << 2) | MC_ROUTE_DIRECT
    s8i     a8, a4, PKT_OFF_HEADER
    movi    a8, 2                   /* 2 hops of 1 byte */
    s8i     a8, a4, PKT_OFF_PATH_LEN
    l8ui    a8, a5, NODE_OFF_PUB_KEY
    s8i     a8, a4, PKT_OFF_PATH + 0
    movi    a8, 0xEE
    s8i     a8, a4, PKT_OFF_PATH + 1
    movi    a8, 4
    s16i    a8, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, 0x55
    s8i     a8, a4, PKT_OFF_PAYLOAD
    mov     a10, a5
    mov     a11, a4
    call8   mc_mesh_route_rx
    movi    a8, ROUTE_FORWARD_DIRECT
    bne     a10, a8, .Lt9_rep
    l8ui    a8, a4, PKT_OFF_PATH_LEN
    movi    a9, 1
    bne     a8, a9, .Lt9_rep
    l8ui    a8, a4, PKT_OFF_PATH
    movi    a9, 0xEE
    bne     a8, a9, .Lt9_rep

    /* 9d. TRACE packet matching our hop -> appends SNR, ROUTE_FORWARD_TRACE(4) */
    mov     a10, a4
    movi    a11, PKT_STRUCT_SIZE
    call8   memzero
    movi    a8, (MC_PT_TRACE << 2) | MC_ROUTE_DIRECT
    s8i     a8, a4, PKT_OFF_HEADER
    movi    a8, 0
    s8i     a8, a4, PKT_OFF_PATH_LEN
    movi    a8, 36                  /* SNR*4 = +9.0 dB */
    s8i     a8, a4, PKT_OFF_SNR
    movi    a8, 10                  /* 9B trace hdr + 1B hash */
    s16i    a8, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, 0                   /* flags=0 -> 1B hash */
    s8i     a8, a4, PKT_OFF_PAYLOAD + 8
    l8ui    a8, a5, NODE_OFF_PUB_KEY
    s8i     a8, a4, PKT_OFF_PAYLOAD + 9
    mov     a10, a5
    mov     a11, a4
    call8   mc_mesh_route_rx
    movi    a8, ROUTE_FORWARD_TRACE
    bne     a10, a8, .Lt9_rep
    l8ui    a8, a4, PKT_OFF_PATH_LEN
    movi    a9, 1
    bne     a8, a9, .Lt9_rep
    l8ui    a8, a4, PKT_OFF_PATH
    movi    a9, 36
    bne     a8, a9, .Lt9_rep
    movi    a3, 1
.Lt9_rep:
    movi    a10, .Lt9_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 10: repeater_cli ===== */
    movi    a3, 0
    /* "ver" -> "v1.18.0-asm" (11B) */
    movi    a10, g_node
    movi    a11, .Lcli_ver
    movi    a12, 5
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_repeater_cli
    movi    a8, 11
    bne     a10, a8, .Lt10_rep
    movi    a10, g_cli_resp
    movi    a11, .Lcli_ver_exp
    movi    a12, 11
    call8   memeq
    beqz    a10, .Lt10_rep

    /* "set name HeltecV4" -> "OK" */
    movi    a10, g_node
    movi    a11, .Lcli_sname
    movi    a12, 17
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_repeater_cli
    movi    a8, 2
    bne     a10, a8, .Lt10_rep

    /* "get name" -> "> HeltecV4" (10B) */
    movi    a10, g_node
    movi    a11, .Lcli_gname
    movi    a12, 8
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_repeater_cli
    movi    a8, 10
    bne     a10, a8, .Lt10_rep
    movi    a10, g_cli_resp
    movi    a11, .Lcli_gname_exp
    movi    a12, 10
    call8   memeq
    beqz    a10, .Lt10_rep

    /* "get freq" -> "> 869.618" (9B) */
    movi    a10, g_node
    movi    a11, .Lcli_gfreq
    movi    a12, 8
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_repeater_cli
    movi    a8, 9
    bne     a10, a8, .Lt10_rep
    movi    a10, g_cli_resp
    movi    a11, .Lcli_gfreq_exp
    movi    a12, 9
    call8   memeq
    beqz    a10, .Lt10_rep

    /* "get radio" -> "> 869.618,62.500,8,5" (20B) */
    movi    a10, g_node
    movi    a11, .Lcli_gradio
    movi    a12, 9
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_repeater_cli
    movi    a8, 20
    bne     a10, a8, .Lt10_rep
    movi    a10, g_cli_resp
    movi    a11, .Lcli_grad_exp
    movi    a12, 20
    call8   memeq
    beqz    a10, .Lt10_rep

    /* "set tx 14" -> OK & updates tx_power; "set tx 99" -> Error */
    movi    a10, g_node
    movi    a11, .Lcli_stx_ok
    movi    a12, 9
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_repeater_cli
    movi    a4, g_node
    l8ui    a8, a4, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    movi    a9, 14
    bne     a8, a9, .Lt10_rep

    movi    a10, g_node
    movi    a11, .Lcli_stx_bad
    movi    a12, 9
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_repeater_cli
    l8ui    a8, a4, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    movi    a9, 14
    bne     a8, a9, .Lt10_rep

    /* "get prv.key" -> "> " + 128 hex chars = 130 bytes */
    movi    a10, g_node
    movi    a11, .Lcli_prv
    movi    a12, 11
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_repeater_cli
    movi    a8, 130
    bne     a10, a8, .Lt10_rep

    /* Exercise clock, stats, neighbors, advert, reboot */
    movi    a10, g_node; movi a11, .Lcli_clock; movi a12, 5; movi a13, g_cli_resp; movi a14, 256
    call8   mc_repeater_cli
    beqz    a10, .Lt10_rep
    movi    a10, g_node; movi a11, .Lcli_stats; movi a12, 5; movi a13, g_cli_resp; movi a14, 256
    call8   mc_repeater_cli
    beqz    a10, .Lt10_rep
    movi    a10, g_node; movi a11, .Lcli_nbrs; movi a12, 9; movi a13, g_cli_resp; movi a14, 256
    call8   mc_repeater_cli
    beqz    a10, .Lt10_rep
    movi    a10, g_node; movi a11, .Lcli_adv; movi a12, 6; movi a13, g_cli_resp; movi a14, 256
    call8   mc_repeater_cli
    beqz    a10, .Lt10_rep
    movi    a10, g_node; movi a11, .Lcli_reb; movi a12, 6; movi a13, g_cli_resp; movi a14, 256
    call8   mc_repeater_cli
    beqz    a10, .Lt10_rep
    movi    a3, 1
.Lt10_rep:
    movi    a10, .Lt10_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 11: companion_v14_frames ===== */
    movi    a3, 0
    movi    a5, g_comp_out

    /* CMD_DEVICE_QUERY -> '>' 82 0 RESP_CODE_DEVICE_INFO(13) v14 ... */
    movi    a10, g_node; movi a11, .Lcf_devq; movi a12, 5; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    movi    a8, 85
    bne     a10, a8, .Lt11_rep
    l8ui    a8, a5, 0
    movi    a9, COMP_FRAME_OUT
    bne     a8, a9, .Lt11_rep
    l8ui    a8, a5, 3
    movi    a9, RESP_CODE_DEVICE_INFO
    bne     a8, a9, .Lt11_rep
    l8ui    a8, a5, 4
    movi    a9, 14
    bne     a8, a9, .Lt11_rep

    /* CMD_APP_START -> RESP_CODE_SELF_INFO(5) */
    movi    a10, g_node; movi a11, .Lcf_appstart; movi a12, 11; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    beqz    a10, .Lt11_rep
    l8ui    a8, a5, 3
    movi    a9, RESP_CODE_SELF_INFO
    bne     a8, a9, .Lt11_rep

    /* CMD_SET_DEVICE_TIME (0x12345678) + CMD_GET_DEVICE_TIME */
    movi    a10, g_node; movi a11, .Lcf_settime; movi a12, 8; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    l8ui    a8, a5, 3
    bnez    a8, .Lt11_rep           /* RESP_CODE_OK == 0 */
    movi    a10, g_node; movi a11, .Lcf_gettime; movi a12, 4; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    movi    a8, 8
    bne     a10, a8, .Lt11_rep
    l8ui    a8, a5, 3
    movi    a9, RESP_CODE_CURR_TIME
    bne     a8, a9, .Lt11_rep
    l8ui    a8, a5, 4
    movi    a9, 0x78
    bne     a8, a9, .Lt11_rep

    /* CMD_SET_ADVERT_NAME, CMD_SET_RADIO_PARAMS, CMD_SET_RADIO_TX_POWER */
    movi    a10, g_node; movi a11, .Lcf_setname; movi a12, 8; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    l8ui    a8, a5, 3
    bnez    a8, .Lt11_rep
    movi    a10, g_node; movi a11, .Lcf_setradio; movi a12, 14; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    l8ui    a8, a5, 3
    bnez    a8, .Lt11_rep
    movi    a10, g_node; movi a11, .Lcf_settx; movi a12, 5; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    l8ui    a8, a5, 3
    bnez    a8, .Lt11_rep

    /* CMD_GET_CONTACTS, CMD_SYNC_NEXT_MESSAGE, CMD_GET_BATT_AND_STORAGE, CMD_EXPORT_PRIVATE_KEY */
    movi    a10, g_node; movi a11, .Lcf_getcont; movi a12, 4; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    l8ui    a8, a5, 3
    movi    a9, RESP_CODE_CONTACTS_START
    bne     a8, a9, .Lt11_rep

    movi    a10, g_node; movi a11, .Lcf_syncmsg; movi a12, 4; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    l8ui    a8, a5, 3
    movi    a9, RESP_CODE_NO_MORE_MSGS
    bne     a8, a9, .Lt11_rep

    movi    a10, g_node; movi a11, .Lcf_getbatt; movi a12, 4; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    movi    a8, 14
    bne     a10, a8, .Lt11_rep
    l8ui    a8, a5, 3
    movi    a9, RESP_CODE_BATT_STORAGE
    bne     a8, a9, .Lt11_rep

    movi    a10, g_node; movi a11, .Lcf_expprv; movi a12, 4; mov a13, a5; movi a14, 256
    call8   mc_companion_handle_frame
    movi    a8, 68
    bne     a10, a8, .Lt11_rep
    l8ui    a8, a5, 3
    movi    a9, RESP_CODE_PRIVATE_KEY
    bne     a8, a9, .Lt11_rep
    movi    a3, 1
.Lt11_rep:
    movi    a10, .Lt11_name
    mov     a11, a3
    call8   report_test

    /* ===== TEST 12: sx1262_mock_spi_fem ===== */
    movi    a3, 0
    movi    a4, g_rcfg
    movi    a8, 869618000
    s32i    a8, a4, RCFG_OFF_FREQ_HZ
    movi    a8, 62500
    s32i    a8, a4, RCFG_OFF_BW_HZ
    movi    a8, 8
    s8i     a8, a4, RCFG_OFF_SF
    movi    a8, 5
    s8i     a8, a4, RCFG_OFF_CR
    movi    a8, 10
    s8i     a8, a4, RCFG_OFF_TX_POWER
    movi    a8, 0x0F                /* rx_boost | use_tcxo | rx_patch(0x08B5) | has_fem */
    s8i     a8, a4, RCFG_OFF_FLAGS
    movi    a8, 32
    s16i    a8, a4, RCFG_OFF_PREAMBLE
    movi    a8, 0x14
    s8i     a8, a4, RCFG_OFF_SW_HI
    movi    a8, 0x24
    s8i     a8, a4, RCFG_OFF_SW_LO

    mov     a10, a4
    call8   sx1262_init
    bnez    a10, .Lt12_rep

    /* Verify Heltec V4 patch 0x08B5 bit 0 set, RX gain 0x96, IQ errata 0x04, TX clamp 0x1E, FRF */
    movi    a8, mock_reg_08b5
    l32i    a8, a8, 0
    movi    a9, 1
    bne     a8, a9, .Lt12_rep
    movi    a8, mock_reg_08ac
    l32i    a8, a8, 0
    movi    a9, 0x96
    bne     a8, a9, .Lt12_rep
    movi    a8, mock_reg_0736
    l32i    a8, a8, 0
    movi    a9, 0x04
    bne     a8, a9, .Lt12_rep
    movi    a8, mock_reg_08d8
    l32i    a8, a8, 0
    movi    a9, 0x1E
    bne     a8, a9, .Lt12_rep
    movi    a8, mock_frf_word
    l32i    a8, a8, 0
    movi    a9, 0x3659E353          /* exact frf = (869618000 << 20) / 1000000 */
    bne     a8, a9, .Lt12_rep

    /* TX test: verify payload captured & FEM was TX (2) during SET_TX and RX (1) after */
    movi    a10, .Lrf_tx_msg
    movi    a11, 21
    call8   sx1262_tx
    bnez    a10, .Lt12_rep
    movi    a8, mock_tx_fem_was_tx
    l32i    a8, a8, 0
    movi    a9, 2
    bne     a8, a9, .Lt12_rep
    movi    a8, mock_fem_mode
    l32i    a8, a8, 0
    movi    a9, 1
    bne     a8, a9, .Lt12_rep
    movi    a10, mock_tx_buf
    movi    a11, .Lrf_tx_msg
    movi    a12, 21
    call8   memeq
    beqz    a10, .Lt12_rep

    /* RX test: inject frame, poll via sx1262_poll_rx, check bytes + SNR + RSSI */
    movi    a10, .Lrf_rx_msg
    movi    a11, 18
    movi    a12, 32                 /* snr*4 = +8.0 dB */
    movi    a13, 180                /* -90 dBm -> rssi_abs = 90 */
    call8   mock_sx1262_inject_rx

    movi    a10, g_rx_out
    movi    a11, 256
    addi    a12, sp, 16             /* out_snr */
    addi    a13, sp, 17             /* out_rssi */
    call8   sx1262_poll_rx
    movi    a8, 18
    bne     a10, a8, .Lt12_rep
    movi    a10, g_rx_out
    movi    a11, .Lrf_rx_msg
    movi    a12, 18
    call8   memeq
    beqz    a10, .Lt12_rep
    l8ui    a8, sp, 16
    movi    a9, 32
    bne     a8, a9, .Lt12_rep
    l8ui    a8, sp, 17
    movi    a9, 90
    bne     a8, a9, .Lt12_rep

    /* CAD test: clear channel -> returns 0 */
    call8   sx1262_cad
    bnez    a10, .Lt12_rep
    movi    a3, 1
.Lt12_rep:
    movi    a10, .Lt12_name
    mov     a11, a3
    call8   report_test

    /* Summary */
    movi    a8, g_fail_count
    l32i    a4, a8, 0
    bnez    a4, .Lsum_fail
    movi    a10, .Ls_all_ok
    movi    a11, 50
    call8   sys_write_stdout
    movi    a2, 0
    retw.n
.Lsum_fail:
    movi    a10, .Ls_any_fail
    movi    a11, 33
    call8   sys_write_stdout
    mov     a2, a4
    retw.n
    .size run_all_tests, .-run_all_tests
