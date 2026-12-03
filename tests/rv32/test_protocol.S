/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Protocol Core & LR2021 QEMU Test Suite
 * Runs under wsl qemu-riscv32-static (Linux RV32 syscalls: write=64, exit=93).
 * Tests ALL 11 protocol functions + all 5 LR2021 driver functions via mock SPI.
 * ============================================================================ */

.include "meshcore_consts.inc"

.equ SYS_WRITE, 64
.equ SYS_EXIT,  93

.section .rodata.test_data, "a", @progbits
.Lmsg_banner:       .asciz "=== MeshCore RV32 Protocol & LR2021 Test Suite ===\n"
.Lmsg_pass:         .asciz "[PASS] "
.Lmsg_fail:         .asciz "[FAIL] "
.Lmsg_nl:           .asciz "\n"
.Lmsg_all_ok:       .asciz "ALL RV32 PROTOCOL & LR2021 TESTS PASSED!\n"
.Lmsg_some_fail:    .asciz "SOME TESTS FAILED!\n"

.Ltname_1:          .asciz "packet_parse_encode_flood"
.Ltname_2:          .asciz "packet_parse_encode_transport_codes"
.Ltname_3:          .asciz "packet_parse_rejects_bad"
.Ltname_4:          .asciz "packet_hash_and_trace"
.Ltname_5:          .asciz "seen_table_dedup_and_wrap"
.Ltname_6:          .asciz "advert_encode_data_utf8"
.Ltname_7:          .asciz "advert_build_verify_tamper"
.Ltname_8:          .asciz "radio_airtime_ms"
.Ltname_9:          .asciz "mesh_route_rx_flood_direct_trace_adv"
.Ltname_10:         .asciz "repeater_cli_commands"
.Ltname_11:         .asciz "companion_v14_binary_frames"
.Ltname_12:         .asciz "lr2021_mock_init_and_tx"
.Ltname_13:         .asciz "lr2021_mock_rx_crc_and_cad"

/* Golden wire frames from crates/meshcore/src/packet.rs */
.Lwire_flood:       .byte 0x09, 0x03, 0xAA, 0xBB, 0xCC, 1, 2, 3, 4, 5
.Lwire_tc:          .byte 0x10, 0x34, 0x12, 0xCD, 0xAB, 0x41, 7, 8, 9
.Lbad_1b:           .byte 0x09
.Lbad_ver:          .byte 0x49, 0x00, 1
.Lbad_mode3:        .byte 0x09, 0xC0, 1
.Lbad_trunc_path:   .byte 0x09, 0x05, 1, 2
.Lbad_trunc_tc:     .byte 0x00, 0x01
.Lok_empty_pay:     .byte 0x09, 0x00

/* Advert test strings */
.Ladv_name_ascii:   .ascii "Rust Rptr"
/* 60-byte UTF-8 Cyrillic string (30 x 2-byte chars): must truncate at 30 bytes (even!) */
.Ladv_name_utf8:
    .byte 0xD0,0xA0, 0xD0,0xB5, 0xD1,0x82, 0xD1,0x80, 0xD0,0xB0
    .byte 0xD0,0xBD, 0xD1,0x81, 0xD0,0xBB, 0xD1,0x8F, 0xD1,0x82
    .byte 0xD0,0xBE, 0xD1,0x80, 0xD0,0xA0, 0xD0,0xB5, 0xD1,0x82
    .byte 0xD1,0x80, 0xD0,0xB0, 0xD0,0xBD, 0xD1,0x81, 0xD0,0xBB

/* CLI test command & expected strings */
.Lcli_ver:          .asciz "ver"
.Lexp_ver:          .asciz "v1.18.0-asm"
.Lcli_set_name:     .asciz "set name XiaoNode\r\n"
.Lcli_get_name:     .asciz "get name"
.Lexp_get_name:     .asciz "> XiaoNode"
.Lcli_get_radio:    .asciz "get radio"
.Lexp_get_radio:    .asciz "> 869.618,62.5,8,5"
.Lcli_set_tx:       .asciz "set tx 14"
.Lcli_get_tx:       .asciz "get tx"
.Lexp_get_tx:       .asciz "> 14"
.Lcli_set_tx_bad:   .asciz "set tx 99"
.Lcli_get_freq:     .asciz "get freq"
.Lexp_get_freq:     .asciz "> 869.618"
.Lcli_clock:        .asciz "clock"
.Lexp_clock:        .asciz "00:00 - 1/1/2025 UTC"
.Lcli_stats:        .asciz "stats"
.Lcli_neighbors:    .asciz "neighbors"
.Lcli_advert:       .asciz "advert"
.Lexp_advert:       .asciz "OK - Advert sent"
.Lcli_get_prv:      .asciz "get prv.key"
.Lcli_reboot:       .asciz "reboot"
.Lexp_reboot:       .asciz "OK - rebooting"
.Lstr_ok:           .asciz "OK"
.Lstr_err_pfx:      .asciz "Err"

/* Companion binary frames */
.Lcf_dev_query:     .byte 0x3C, 2, 0, CMD_DEVICE_QUERY, 14
.Lcf_app_start:     .byte 0x3C, 8, 0, CMD_APP_START, 1, 0,0,0,0,0,0
.Lcf_get_time:      .byte 0x3C, 1, 0, CMD_GET_DEVICE_TIME
.Lcf_set_time:      .byte 0x3C, 5, 0, CMD_SET_DEVICE_TIME, 0x10, 0x00, 0x67, 0x67 /* 1734803472 */
.Lcf_set_name:      .byte 0x3C, 6, 0, CMD_SET_ADVERT_NAME, 'C','6','A','S','M'
.Lcf_set_radio:     .byte 0x3C, 11, 0, CMD_SET_RADIO_PARAMS, 0x82, 0x44, 0x0D, 0x00, 0x24, 0xF4, 0x00, 0x00, 7, 6 /* 869506 kHz, 62500 Hz, SF7, CR6 */
.Lcf_set_tx:        .byte 0x3C, 2, 0, CMD_SET_RADIO_TX_POWER, 17
.Lcf_send_adv:      .byte 0x3C, 2, 0, CMD_SEND_SELF_ADVERT, 1
.Lcf_get_contacts:  .byte 0x3C, 1, 0, CMD_GET_CONTACTS
.Lcf_sync_msg:      .byte 0x3C, 1, 0, CMD_SYNC_NEXT_MESSAGE
.Lcf_get_batt:      .byte 0x3C, 1, 0, CMD_GET_BATT_AND_STORAGE
.Lcf_export_prv:    .byte 0x3C, 1, 0, CMD_EXPORT_PRIVATE_KEY
.Lcf_reboot:        .byte 0x3C, 7, 0, CMD_REBOOT, 'r','e','b','o','o','t'

/* Radio TX/RX test payloads */
.Ltx_sample:        .byte 0x11, 0x00, 0xDE, 0xAD, 0xBE, 0xEF, 0x42
.Lrx_sample:        .byte 0x09, 0x01, 0x77, 'H','e','l','l','o'

.section .bss.test_bufs, "aw", @nobits
.align 2
.Lnode:             .space NODE_STRUCT_SIZE
.Lnode2:            .space NODE_STRUCT_SIZE
.Lpkt:              .space PKT_STRUCT_SIZE
.Lpkt2:             .space PKT_STRUCT_SIZE
.Lseen:             .space SEEN_STRUCT_SIZE
.Lraw:              .space 260
.Lresp:             .space 260
.Lhash1:            .space 8
.Lhash2:            .space 8
.Ladv_out:          .space 32
.Lrcfg:             .space RCFG_STRUCT_SIZE
.Lseed1:            .space 32
.Lseed2:            .space 32
.Lfail_count:       .space 4

/* ----------------------------------------------------------------------------
 * Test helper routines
 * ---------------------------------------------------------------------------- */
.section .text.test_helpers, "ax", @progbits
.balign 4

/* Print NUL-terminated string in a0 to stdout (fd=1) */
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

/* Report result: a0 = ok (1=PASS, 0=FAIL), a1 = name cstr */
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

/* memcmp(a0, a1, a2) -> 0 if equal, 1 if different */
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

/* Check buffer (a0, a1) equals NUL-terminated cstr a2 -> 1=equal, 0=diff */
.Lstreq_buf:
    li      t0, 0
.Lsb_loop:
    add     t1, a2, t0
    lbu     t2, 0(t1)
    beqz    t2, .Lsb_end
    bgeu    t0, a1, .Lsb_no
    add     t3, a0, t0
    lbu     t4, 0(t3)
    bne     t4, t2, .Lsb_no
    addi    t0, t0, 1
    j       .Lsb_loop
.Lsb_end:
    beq     t0, a1, .Lsb_yes
.Lsb_no:
    li      a0, 0
    ret
.Lsb_yes:
    li      a0, 1
    ret

/* Helper: initialize .Lnode with deterministic identity & radio config */
.Linit_test_node:
    addi    sp, sp, -16
    sw      ra, 12(sp)

    /* Zero .Lnode */
    la      t0, .Lnode
    li      t1, NODE_STRUCT_SIZE
.Litn_zero:
    sw      zero, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, .Litn_zero

    /* Fill seed1 = 0x11, 0x12, ... */
    la      t0, .Lseed1
    li      t1, 0
    li      t2, 32
.Litn_seed:
    addi    t3, t1, 0x11
    add     t4, t0, t1
    sb      t3, 0(t4)
    addi    t1, t1, 1
    bltu    t1, t2, .Litn_seed

    la      a0, .Lseed1
    la      a1, .Lnode
    addi    a2, a1, NODE_OFF_PUB_KEY
    call    mc_ed25519_from_seed

    la      t0, .Lnode
    li      t1, 869618000
    sw      t1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(t0)
    li      t1, 62500
    sw      t1, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(t0)
    li      t1, 8
    sb      t1, (NODE_OFF_RADIO + RCFG_OFF_SF)(t0)
    li      t1, 5
    sb      t1, (NODE_OFF_RADIO + RCFG_OFF_CR)(t0)
    li      t1, 22
    sb      t1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(t0)
    li      t1, 0x01
    sb      t1, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(t0)
    li      t1, 32
    sh      t1, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(t0)

    li      t1, 1735689600              /* 2025-01-01 00:00:00 UTC */
    sw      t1, NODE_OFF_RTC_SEC(t0)
    li      t1, MC_ADV_TYPE_REPEATER
    sb      t1, NODE_OFF_ROLE(t0)
    li      t1, 64
    sb      t1, NODE_OFF_MAX_HOPS(t0)
    li      t1, 1                       /* repeat_enabled = 1 */
    sh      t1, NODE_OFF_FLAGS(t0)
    li      t1, 3850
    sh      t1, NODE_OFF_BATT_MV(t0)

    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* ============================================================================
 * Entry point: _start
 * ============================================================================ */
.section .text._start, "ax", @progbits
.balign 4
.globl _start
.type _start, @function
_start:
    la      a0, .Lmsg_banner
    call    .Lprint_str

    /* ---- TEST 1: packet_parse_encode_flood ---- */
    la      a0, .Lwire_flood
    li      a1, 10
    la      a2, .Lpkt
    call    mc_packet_parse
    li      t0, 1
    bne     a0, t0, .Lt1_fail
    la      a0, .Lpkt
    la      a1, .Lraw
    call    mc_packet_encode
    li      t0, 10
    bne     a0, t0, .Lt1_fail
    la      a0, .Lraw
    la      a1, .Lwire_flood
    li      a2, 10
    call    .Lmemcmp
    bnez    a0, .Lt1_fail
    li      a0, 1
    j       .Lt1_rep
.Lt1_fail:
    li      a0, 0
.Lt1_rep:
    la      a1, .Ltname_1
    call    .Lreport

    /* ---- TEST 2: packet_parse_encode_transport_codes ---- */
    la      a0, .Lwire_tc
    li      a1, 9
    la      a2, .Lpkt
    call    mc_packet_parse
    beqz    a0, .Lt2_fail
    la      t0, .Lpkt
    lhu     t1, PKT_OFF_TC0(t0)
    li      t2, 0x1234
    bne     t1, t2, .Lt2_fail
    lhu     t1, PKT_OFF_TC1(t0)
    li      t2, 0xABCD
    bne     t1, t2, .Lt2_fail
    la      a0, .Lpkt
    la      a1, .Lraw
    call    mc_packet_encode
    li      t0, 9
    bne     a0, t0, .Lt2_fail
    la      a0, .Lraw
    la      a1, .Lwire_tc
    li      a2, 9
    call    .Lmemcmp
    bnez    a0, .Lt2_fail
    li      a0, 1
    j       .Lt2_rep
.Lt2_fail:
    li      a0, 0
.Lt2_rep:
    la      a1, .Ltname_2
    call    .Lreport

    /* ---- TEST 3: packet_parse_rejects_bad ---- */
    la      a0, .Lbad_1b
    li      a1, 0
    la      a2, .Lpkt
    call    mc_packet_parse
    bnez    a0, .Lt3_fail

    la      a0, .Lbad_1b
    li      a1, 1
    la      a2, .Lpkt
    call    mc_packet_parse
    bnez    a0, .Lt3_fail

    la      a0, .Lbad_ver
    li      a1, 3
    la      a2, .Lpkt
    call    mc_packet_parse
    bnez    a0, .Lt3_fail

    la      a0, .Lbad_mode3
    li      a1, 3
    la      a2, .Lpkt
    call    mc_packet_parse
    bnez    a0, .Lt3_fail

    la      a0, .Lbad_trunc_path
    li      a1, 4
    la      a2, .Lpkt
    call    mc_packet_parse
    bnez    a0, .Lt3_fail

    la      a0, .Lbad_trunc_tc
    li      a1, 2
    la      a2, .Lpkt
    call    mc_packet_parse
    bnez    a0, .Lt3_fail

    /* Empty payload MUST succeed */
    la      a0, .Lok_empty_pay
    li      a1, 2
    la      a2, .Lpkt
    call    mc_packet_parse
    beqz    a0, .Lt3_fail
    li      a0, 1
    j       .Lt3_rep
.Lt3_fail:
    li      a0, 0
.Lt3_rep:
    la      a1, .Ltname_3
    call    .Lreport

    /* ---- TEST 4: packet_hash_and_trace ---- */
    /* TXT_MSG: path_len=0 vs path_len=2 MUST give identical hash */
    la      t0, .Lpkt
    li      t1, (MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD
    sb      t1, PKT_OFF_HEADER(t0)
    sb      zero, PKT_OFF_PATH_LEN(t0)
    li      t1, 3
    sh      t1, PKT_OFF_PAYLOAD_LEN(t0)
    li      t1, 1
    sb      t1, (PKT_OFF_PAYLOAD + 0)(t0)
    li      t1, 2
    sb      t1, (PKT_OFF_PAYLOAD + 1)(t0)
    li      t1, 3
    sb      t1, (PKT_OFF_PAYLOAD + 2)(t0)
    mv      a0, t0
    la      a1, .Lhash1
    call    mc_packet_hash

    la      t0, .Lpkt
    li      t1, 2
    sb      t1, PKT_OFF_PATH_LEN(t0)
    mv      a0, t0
    la      a1, .Lhash2
    call    mc_packet_hash

    la      a0, .Lhash1
    la      a1, .Lhash2
    li      a2, 8
    call    .Lmemcmp
    bnez    a0, .Lt4_fail

    /* TRACE: path_len=0 vs path_len=2 MUST give DIFFERENT hash */
    la      t0, .Lpkt
    li      t1, (MC_PT_TRACE << 2) | MC_ROUTE_DIRECT
    sb      t1, PKT_OFF_HEADER(t0)
    sb      zero, PKT_OFF_PATH_LEN(t0)
    mv      a0, t0
    la      a1, .Lhash1
    call    mc_packet_hash

    la      t0, .Lpkt
    li      t1, 2
    sb      t1, PKT_OFF_PATH_LEN(t0)
    mv      a0, t0
    la      a1, .Lhash2
    call    mc_packet_hash

    la      a0, .Lhash1
    la      a1, .Lhash2
    li      a2, 8
    call    .Lmemcmp
    beqz    a0, .Lt4_fail
    li      a0, 1
    j       .Lt4_rep
.Lt4_fail:
    li      a0, 0
.Lt4_rep:
    la      a1, .Ltname_4
    call    .Lreport

    /* ---- TEST 5: seen_table_dedup_and_wrap ---- */
    /* Insert 128 distinct hashes -> all return 0; dup returns 1;
     * 129th evicts #0 -> re-inserting #0 returns 0! */
    li      s0, 0
.Lt5_fill:
    la      t0, .Lhash1
    sw      s0, 0(t0)
    sw      s0, 4(t0)
    la      a0, .Lseen
    mv      a1, t0
    call    mc_seen_check_add
    bnez    a0, .Lt5_fail
    addi    s0, s0, 1
    li      t1, 128
    bltu    s0, t1, .Lt5_fill

    /* Duplicate check on entry #0 -> must return 1 */
    la      t0, .Lhash1
    sw      zero, 0(t0)
    sw      zero, 4(t0)
    la      a0, .Lseen
    mv      a1, t0
    call    mc_seen_check_add
    beqz    a0, .Lt5_fail

    /* Insert #128 -> evicts #0, returns 0 */
    la      t0, .Lhash1
    li      t1, 128
    sw      t1, 0(t0)
    sw      t1, 4(t0)
    la      a0, .Lseen
    mv      a1, t0
    call    mc_seen_check_add
    bnez    a0, .Lt5_fail

    /* Now #0 was evicted -> re-inserting #0 returns 0! */
    la      t0, .Lhash1
    sw      zero, 0(t0)
    sw      zero, 4(t0)
    la      a0, .Lseen
    mv      a1, t0
    call    mc_seen_check_add
    bnez    a0, .Lt5_fail
    li      a0, 1
    j       .Lt5_rep
.Lt5_fail:
    li      a0, 0
.Lt5_rep:
    la      a1, .Ltname_5
    call    .Lreport

    /* ---- TEST 6: advert_encode_data_utf8 ---- */
    li      a0, MC_ADV_TYPE_REPEATER
    li      a1, 55750000
    li      a2, 37617500
    li      a3, 1
    la      a4, .Ladv_name_ascii
    li      a5, 9
    la      a6, .Ladv_out
    call    mc_advert_encode_data
    li      t0, 18                      /* 1 + 8 + 9 = 18 */
    bne     a0, t0, .Lt6_fail
    la      t0, .Ladv_out
    lbu     t1, 0(t0)
    li      t2, (MC_ADV_TYPE_REPEATER | MC_ADV_LATLON_MASK | MC_ADV_NAME_MASK)
    bne     t1, t2, .Lt6_fail
    /* Verify name bytes */
    addi    a0, t0, 9
    la      a1, .Ladv_name_ascii
    li      a2, 9
    call    .Lmemcmp
    bnez    a0, .Lt6_fail

    /* UTF-8 truncation test: 40 bytes of 2-byte Cyrillic chars, max 31 bytes ->
     * MUST truncate cleanly to 30 bytes (15 chars) so total len = 31 (NOT 32)! */
    li      a0, MC_ADV_TYPE_REPEATER
    li      a1, 0
    li      a2, 0
    li      a3, 0
    la      a4, .Ladv_name_utf8
    li      a5, 40
    la      a6, .Ladv_out
    call    mc_advert_encode_data
    li      t0, 31                      /* 1 flag + 30 UTF-8 bytes */
    bne     a0, t0, .Lt6_fail
    li      a0, 1
    j       .Lt6_rep
.Lt6_fail:
    li      a0, 0
.Lt6_rep:
    la      a1, .Ltname_6
    call    .Lreport

    /* ---- TEST 7: advert_build_verify_tamper ---- */
    call    .Linit_test_node
    la      a0, .Lnode
    la      a1, .Lpkt
    call    mc_advert_build_packet
    beqz    a0, .Lt7_fail

    la      a0, .Lpkt
    call    mc_advert_verify_packet
    beqz    a0, .Lt7_fail

    /* Tamper timestamp byte -> verify MUST fail (0) */
    la      t0, .Lpkt
    lbu     t1, (PKT_OFF_PAYLOAD + 32)(t0)
    xori    t1, t1, 0x01
    sb      t1, (PKT_OFF_PAYLOAD + 32)(t0)
    mv      a0, t0
    call    mc_advert_verify_packet
    bnez    a0, .Lt7_fail
    li      a0, 1
    j       .Lt7_rep
.Lt7_fail:
    li      a0, 0
.Lt7_rep:
    la      a1, .Ltname_7
    call    .Lreport

    /* ---- TEST 8: radio_airtime_ms ---- */
    /* SF8/BW62.5k/CR5/pre32, 10 bytes -> exact 242 ms (radio.rs golden value) */
    la      t0, .Lrcfg
    li      t1, 869618000
    sw      t1, RCFG_OFF_FREQ_HZ(t0)
    li      t1, 62500
    sw      t1, RCFG_OFF_BW_HZ(t0)
    li      t1, 8
    sb      t1, RCFG_OFF_SF(t0)
    li      t1, 5
    sb      t1, RCFG_OFF_CR(t0)
    li      t1, 32
    sh      t1, RCFG_OFF_PREAMBLE(t0)
    mv      a0, t0
    li      a1, 10
    call    mc_radio_airtime_ms
    li      t0, 242
    bne     a0, t0, .Lt8_fail

    /* SF12/BW125k/CR5/pre16, 255 bytes -> > 8000 ms (LDRO enabled: 9281 ms) */
    la      t0, .Lrcfg
    li      t1, 125000
    sw      t1, RCFG_OFF_BW_HZ(t0)
    li      t1, 12
    sb      t1, RCFG_OFF_SF(t0)
    li      t1, 16
    sh      t1, RCFG_OFF_PREAMBLE(t0)
    mv      a0, t0
    li      a1, 255
    call    mc_radio_airtime_ms
    li      t0, 9281
    bne     a0, t0, .Lt8_fail
    li      a0, 1
    j       .Lt8_rep
.Lt8_fail:
    li      a0, 0
.Lt8_rep:
    la      a1, .Ltname_8
    call    .Lreport

    /* ---- TEST 9: mesh_route_rx_flood_direct_trace_adv ---- */
    call    .Linit_test_node

    /* 9a. FLOOD TXT_MSG -> ROUTE_FORWARD_FLOOD, appends own pub_key[0] */
    la      t0, .Lpkt
    sw      zero, 0(t0)
    sw      zero, 4(t0)
    sw      zero, 8(t0)
    li      t1, (MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD
    sb      t1, PKT_OFF_HEADER(t0)
    li      t1, 1                       /* 1 existing hop: 0xAA */
    sb      t1, PKT_OFF_PATH_LEN(t0)
    li      t1, 0xAA
    sb      t1, PKT_OFF_PATH(t0)
    li      t1, 4
    sh      t1, PKT_OFF_PAYLOAD_LEN(t0)
    li      t1, 0x55
    sb      t1, PKT_OFF_PAYLOAD(t0)
    la      a0, .Lnode
    mv      a1, t0
    call    mc_mesh_route_rx
    li      t1, ROUTE_FORWARD_FLOOD
    bne     a0, t1, .Lt9_fail
    /* Check path_len == 2 and path[1] == node.pub_key[0] */
    la      t0, .Lpkt
    lbu     t1, PKT_OFF_PATH_LEN(t0)
    li      t2, 2
    bne     t1, t2, .Lt9_fail
    lbu     t1, (PKT_OFF_PATH + 1)(t0)
    la      t2, .Lnode
    lbu     t2, NODE_OFF_PUB_KEY(t2)
    bne     t1, t2, .Lt9_fail

    /* 9b. Same packet again -> duplicate ROUTE_DROP */
    la      a0, .Lnode
    la      a1, .Lpkt
    call    mc_mesh_route_rx
    bnez    a0, .Lt9_fail

    /* 9c. FLOOD loop detection (new payload, own hash already in path) -> ROUTE_LOCAL */
    la      t0, .Lpkt
    li      t1, 0x66
    sb      t1, PKT_OFF_PAYLOAD(t0)     /* new hash */
    la      a0, .Lnode
    mv      a1, t0
    call    mc_mesh_route_rx
    li      t1, ROUTE_LOCAL
    bne     a0, t1, .Lt9_fail

    /* 9d. DIRECT matching first hop -> strip hop & ROUTE_FORWARD_DIRECT */
    la      t0, .Lpkt
    li      t1, (MC_PT_TXT_MSG << 2) | MC_ROUTE_DIRECT
    sb      t1, PKT_OFF_HEADER(t0)
    li      t1, 2
    sb      t1, PKT_OFF_PATH_LEN(t0)
    la      t2, .Lnode
    lbu     t3, NODE_OFF_PUB_KEY(t2)
    sb      t3, (PKT_OFF_PATH + 0)(t0)
    li      t3, 0xBB
    sb      t3, (PKT_OFF_PATH + 1)(t0)
    li      t3, 0x77
    sb      t3, PKT_OFF_PAYLOAD(t0)
    mv      a0, t2
    mv      a1, t0
    call    mc_mesh_route_rx
    li      t1, ROUTE_FORWARD_DIRECT
    bne     a0, t1, .Lt9_fail
    la      t0, .Lpkt
    lbu     t1, PKT_OFF_PATH_LEN(t0)
    li      t2, 1
    bne     t1, t2, .Lt9_fail
    lbu     t1, PKT_OFF_PATH(t0)
    li      t2, 0xBB
    bne     t1, t2, .Lt9_fail

    /* 9e. DIRECT TRACE matching hop -> append SNR & ROUTE_FORWARD_TRACE */
    la      t0, .Lpkt
    li      t1, (MC_PT_TRACE << 2) | MC_ROUTE_DIRECT
    sb      t1, PKT_OFF_HEADER(t0)
    sb      zero, PKT_OFF_PATH_LEN(t0)
    li      t1, 28                      /* SNR = +7.0 dB (28/4) */
    sb      t1, PKT_OFF_SNR(t0)
    li      t1, 10                      /* 9 header + 1 hop hash */
    sh      t1, PKT_OFF_PAYLOAD_LEN(t0)
    sb      zero, (PKT_OFF_PAYLOAD + 8)(t0) /* flags: 1-byte hashes */
    la      t2, .Lnode
    lbu     t3, NODE_OFF_PUB_KEY(t2)
    sb      t3, (PKT_OFF_PAYLOAD + 9)(t0)
    mv      a0, t2
    mv      a1, t0
    call    mc_mesh_route_rx
    li      t1, ROUTE_FORWARD_TRACE
    bne     a0, t1, .Lt9_fail
    la      t0, .Lpkt
    lbu     t1, PKT_OFF_PATH_LEN(t0)
    li      t2, 1
    bne     t1, t2, .Lt9_fail
    lbu     t1, PKT_OFF_PATH(t0)
    li      t2, 28
    bne     t1, t2, .Lt9_fail

    /* 9f. Verified peer ADVERT -> adds neighbor (neighbor_count == 1) */
    la      t0, .Lseed2
    li      t1, 0
.Lt9_s2:
    addi    t2, t1, 0x81
    add     t3, t0, t1
    sb      t2, 0(t3)
    addi    t1, t1, 1
    li      t2, 32
    bltu    t1, t2, .Lt9_s2

    la      a0, .Lseed2
    la      a1, .Lnode2
    addi    a2, a1, NODE_OFF_PUB_KEY
    call    mc_ed25519_from_seed
    la      t0, .Lnode2
    li      t1, MC_ADV_TYPE_CHAT
    sb      t1, NODE_OFF_ROLE(t0)
    la      a0, .Lnode2
    la      a1, .Lpkt2
    call    mc_advert_build_packet
    beqz    a0, .Lt9_fail

    la      a0, .Lnode
    la      a1, .Lpkt2
    call    mc_mesh_route_rx
    li      t1, ROUTE_FORWARD_FLOOD
    bne     a0, t1, .Lt9_fail
    la      t0, .Lnode
    lw      t1, NODE_OFF_NEIGHBOR_COUNT(t0)
    li      t2, 1
    bne     t1, t2, .Lt9_fail

    li      a0, 1
    j       .Lt9_rep
.Lt9_fail:
    li      a0, 0
.Lt9_rep:
    la      a1, .Ltname_9
    call    .Lreport

    /* ---- TEST 10: repeater_cli_commands ---- */
    /* ver */
    la      a0, .Lnode
    la      a1, .Lcli_ver
    li      a2, 3
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lresp
    la      a2, .Lexp_ver
    call    .Lstreq_buf
    beqz    a0, .Lt10_fail

    /* set name XiaoNode + get name */
    la      a0, .Lnode
    la      a1, .Lcli_set_name
    li      a2, 19
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lresp
    la      a2, .Lstr_ok
    call    .Lstreq_buf
    beqz    a0, .Lt10_fail

    la      a0, .Lnode
    la      a1, .Lcli_get_name
    li      a2, 8
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lresp
    la      a2, .Lexp_get_name
    call    .Lstreq_buf
    beqz    a0, .Lt10_fail

    /* get radio */
    la      a0, .Lnode
    la      a1, .Lcli_get_radio
    li      a2, 9
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lresp
    la      a2, .Lexp_get_radio
    call    .Lstreq_buf
    beqz    a0, .Lt10_fail

    /* set tx 14 + get tx + set tx 99 (error) */
    la      a0, .Lnode
    la      a1, .Lcli_set_tx
    li      a2, 9
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lresp
    la      a2, .Lstr_ok
    call    .Lstreq_buf
    beqz    a0, .Lt10_fail

    la      a0, .Lnode
    la      a1, .Lcli_get_tx
    li      a2, 6
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lresp
    la      a2, .Lexp_get_tx
    call    .Lstreq_buf
    beqz    a0, .Lt10_fail

    la      a0, .Lnode
    la      a1, .Lcli_set_tx_bad
    li      a2, 9
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    la      a0, .Lresp
    la      a1, .Lstr_err_pfx
    li      a2, 3
    call    .Lmemcmp
    bnez    a0, .Lt10_fail

    /* get freq */
    la      a0, .Lnode
    la      a1, .Lcli_get_freq
    li      a2, 8
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lresp
    la      a2, .Lexp_get_freq
    call    .Lstreq_buf
    beqz    a0, .Lt10_fail

    /* clock -> "00:00 - 1/1/2025 UTC" */
    la      a0, .Lnode
    la      a1, .Lcli_clock
    li      a2, 5
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lresp
    la      a2, .Lexp_clock
    call    .Lstreq_buf
    beqz    a0, .Lt10_fail

    /* stats & neighbors (verify non-empty) */
    la      a0, .Lnode
    la      a1, .Lcli_stats
    li      a2, 5
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    beqz    a0, .Lt10_fail

    la      a0, .Lnode
    la      a1, .Lcli_neighbors
    li      a2, 9
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    li      t0, 8
    bltu    a0, t0, .Lt10_fail          /* 1 neighbor formatted as 8hex:snr:hops */

    /* advert */
    la      a0, .Lnode
    la      a1, .Lcli_advert
    li      a2, 6
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lresp
    la      a2, .Lexp_advert
    call    .Lstreq_buf
    beqz    a0, .Lt10_fail

    /* get prv.key -> len == 2 + 128 = 130 */
    la      a0, .Lnode
    la      a1, .Lcli_get_prv
    li      a2, 11
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    li      t0, 130
    bne     a0, t0, .Lt10_fail

    /* reboot */
    la      a0, .Lnode
    la      a1, .Lcli_reboot
    li      a2, 6
    la      a3, .Lresp
    li      a4, 256
    call    mc_repeater_cli
    mv      a1, a0
    la      a0, .Lresp
    la      a2, .Lexp_reboot
    call    .Lstreq_buf
    beqz    a0, .Lt10_fail

    li      a0, 1
    j       .Lt10_rep
.Lt10_fail:
    li      a0, 0
.Lt10_rep:
    la      a1, .Ltname_10
    call    .Lreport

    /* ---- TEST 11: companion_v14_binary_frames ---- */
    call    .Linit_test_node

    /* CMD_DEVICE_QUERY -> '>' len=82, RESP_CODE_DEVICE_INFO(13), ver=14 */
    la      a0, .Lnode
    la      a1, .Lcf_dev_query
    li      a2, 5
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    li      t0, 85                      /* 3 + 82 */
    bne     a0, t0, .Lt11_fail
    la      t0, .Lresp
    lbu     t1, 0(t0)
    li      t2, COMP_FRAME_OUT
    bne     t1, t2, .Lt11_fail
    lbu     t1, 3(t0)
    li      t2, RESP_CODE_DEVICE_INFO
    bne     t1, t2, .Lt11_fail
    lbu     t1, 4(t0)
    li      t2, 14
    bne     t1, t2, .Lt11_fail

    /* CMD_SET_ADVERT_NAME -> OK */
    la      a0, .Lnode
    la      a1, .Lcf_set_name
    li      a2, 9
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    li      t0, 4
    bne     a0, t0, .Lt11_fail
    la      t0, .Lresp
    lbu     t1, 3(t0)
    bnez    t1, .Lt11_fail              /* RESP_CODE_OK == 0 */

    /* CMD_APP_START -> RESP_CODE_SELF_INFO(5), total = 3 + 58 + 5 ("C6ASM") = 66 */
    la      a0, .Lnode
    la      a1, .Lcf_app_start
    li      a2, 11
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    li      t0, 66
    bne     a0, t0, .Lt11_fail
    la      t0, .Lresp
    lbu     t1, 3(t0)
    li      t2, RESP_CODE_SELF_INFO
    bne     t1, t2, .Lt11_fail

    /* CMD_GET_DEVICE_TIME -> RESP_CODE_CURR_TIME(9) + 4B */
    la      a0, .Lnode
    la      a1, .Lcf_get_time
    li      a2, 4
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    li      t0, 8
    bne     a0, t0, .Lt11_fail
    la      t0, .Lresp
    lbu     t1, 3(t0)
    li      t2, RESP_CODE_CURR_TIME
    bne     t1, t2, .Lt11_fail

    /* CMD_SET_DEVICE_TIME (older than 1735689600 -> ERR) */
    la      a0, .Lnode
    la      a1, .Lcf_set_time
    li      a2, 8
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    la      t0, .Lresp
    lbu     t1, 3(t0)
    li      t2, RESP_CODE_ERR
    bne     t1, t2, .Lt11_fail

    /* CMD_SET_RADIO_PARAMS -> OK */
    la      a0, .Lnode
    la      a1, .Lcf_set_radio
    li      a2, 14
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    la      t0, .Lresp
    lbu     t1, 3(t0)
    bnez    t1, .Lt11_fail

    /* CMD_SET_RADIO_TX_POWER -> OK, verify tx_power == 17 */
    la      a0, .Lnode
    la      a1, .Lcf_set_tx
    li      a2, 5
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    la      t0, .Lnode
    lb      t1, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(t0)
    li      t2, 17
    bne     t1, t2, .Lt11_fail

    /* CMD_SEND_SELF_ADVERT -> OK */
    la      a0, .Lnode
    la      a1, .Lcf_send_adv
    li      a2, 5
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    la      t0, .Lresp
    lbu     t1, 3(t0)
    bnez    t1, .Lt11_fail

    /* CMD_GET_CONTACTS -> RESP_CODE_CONTACTS_START(2) + 4B */
    la      a0, .Lnode
    la      a1, .Lcf_get_contacts
    li      a2, 4
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    li      t0, 8
    bne     a0, t0, .Lt11_fail
    la      t0, .Lresp
    lbu     t1, 3(t0)
    li      t2, RESP_CODE_CONTACTS_START
    bne     t1, t2, .Lt11_fail

    /* CMD_SYNC_NEXT_MESSAGE -> RESP_CODE_NO_MORE_MSGS(10) */
    la      a0, .Lnode
    la      a1, .Lcf_sync_msg
    li      a2, 4
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    li      t0, 4
    bne     a0, t0, .Lt11_fail
    la      t0, .Lresp
    lbu     t1, 3(t0)
    li      t2, RESP_CODE_NO_MORE_MSGS
    bne     t1, t2, .Lt11_fail

    /* CMD_GET_BATT_AND_STORAGE -> RESP_CODE_BATT_STORAGE(12), 14 bytes total */
    la      a0, .Lnode
    la      a1, .Lcf_get_batt
    li      a2, 4
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    li      t0, 14
    bne     a0, t0, .Lt11_fail
    la      t0, .Lresp
    lbu     t1, 3(t0)
    li      t2, RESP_CODE_BATT_STORAGE
    bne     t1, t2, .Lt11_fail

    /* CMD_EXPORT_PRIVATE_KEY -> RESP_CODE_PRIVATE_KEY(14), 68 bytes total */
    la      a0, .Lnode
    la      a1, .Lcf_export_prv
    li      a2, 4
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    li      t0, 68
    bne     a0, t0, .Lt11_fail
    la      t0, .Lresp
    lbu     t1, 3(t0)
    li      t2, RESP_CODE_PRIVATE_KEY
    bne     t1, t2, .Lt11_fail

    /* CMD_REBOOT -> OK */
    la      a0, .Lnode
    la      a1, .Lcf_reboot
    li      a2, 10
    la      a3, .Lresp
    li      a4, 256
    call    mc_companion_handle_frame
    la      t0, .Lresp
    lbu     t1, 3(t0)
    bnez    t1, .Lt11_fail

    li      a0, 1
    j       .Lt11_rep
.Lt11_fail:
    li      a0, 0
.Lt11_rep:
    la      a1, .Ltname_11
    call    .Lreport

    /* ---- TEST 12: lr2021_mock_init_and_tx ---- */
    call    mock_hal_reset
    la      t0, .Lrcfg
    li      t1, 869618000               /* 0x33D5A360 */
    sw      t1, RCFG_OFF_FREQ_HZ(t0)
    li      t1, 62500
    sw      t1, RCFG_OFF_BW_HZ(t0)
    li      t1, 8
    sb      t1, RCFG_OFF_SF(t0)
    li      t1, 5
    sb      t1, RCFG_OFF_CR(t0)
    li      t1, 22
    sb      t1, RCFG_OFF_TX_POWER(t0)
    li      t1, 0x01                    /* rx_boost=1 */
    sb      t1, RCFG_OFF_FLAGS(t0)
    li      t1, 32
    sh      t1, RCFG_OFF_PREAMBLE(t0)

    mv      a0, t0
    call    lr2021_init
    bnez    a0, .Lt12_fail

    /* Verify calibration ran (both CALIBRATE and CALIB_FRONT_END) */
    la      t0, mock_cal_seen
    lw      t1, 0(t0)
    li      t2, 3
    bne     t1, t2, .Lt12_fail

    /* Verify sync word == 0x12 */
    la      t0, mock_last_sync
    lw      t1, 0(t0)
    li      t2, 0x12
    bne     t1, t2, .Lt12_fail

    /* Verify RF freq BE bytes: 869618000 = 0x33, 0xD5, 0x51, 0x50 */
    la      t0, mock_last_freq
    lbu     t1, 0(t0)
    li      t2, 0x33
    bne     t1, t2, .Lt12_fail
    lbu     t1, 1(t0)
    li      t2, 0xD5
    bne     t1, t2, .Lt12_fail
    lbu     t1, 2(t0)
    li      t2, 0x51
    bne     t1, t2, .Lt12_fail
    lbu     t1, 3(t0)
    li      t2, 0x50
    bne     t1, t2, .Lt12_fail

    /* Verify PA_TABLE_LF[+22 dBm = idx 31] = (duty=6, slices=7, pa_val=35) */
    la      t0, mock_last_pa
    lbu     t1, 1(t0)
    li      t2, 0x67                    /* (6 << 4) | 7 */
    bne     t1, t2, .Lt12_fail
    la      t0, mock_last_txp
    lbu     t1, 0(t0)
    li      t2, 35
    bne     t1, t2, .Lt12_fail

    /* Verify modulation params: SF8 (0x80) | BW62.5 (0x03) = 0x83, CR5 (0x10) | LDRO(0) = 0x10 */
    la      t0, mock_last_mod
    lbu     t1, 0(t0)
    li      t2, 0x83
    bne     t1, t2, .Lt12_fail
    lbu     t1, 1(t0)
    li      t2, 0x10
    bne     t1, t2, .Lt12_fail

    /* Test lr2021_tx with 7-byte sample frame */
    la      a0, .Ltx_sample
    li      a1, 7
    call    lr2021_tx
    bnez    a0, .Lt12_fail
    la      t0, mock_tx_len
    lw      t1, 0(t0)
    li      t2, 7
    bne     t1, t2, .Lt12_fail
    la      a0, mock_tx_fifo
    la      a1, .Ltx_sample
    li      a2, 7
    call    .Lmemcmp
    bnez    a0, .Lt12_fail

    li      a0, 1
    j       .Lt12_rep
.Lt12_fail:
    li      a0, 0
.Lt12_rep:
    la      a1, .Ltname_12
    call    .Lreport

    /* ---- TEST 13: lr2021_mock_rx_crc_and_cad ---- */
    /* Inject valid RX frame: IRQ_RX_DONE (1<<18) | IRQ_HEADER_VALID (1<<6) */
    la      a0, .Lrx_sample
    li      a1, 8
    li      a2, 36                      /* snr_x4 = +9.0 dB */
    li      a3, 82                      /* rssi_abs = -82 dBm */
    li      a4, ((1 << 18) | (1 << 6))
    call    mock_hal_inject_rx

    la      a0, .Lraw
    li      a1, 255
    la      a2, .Lhash1                 /* out_snr */
    la      a3, .Lhash2                 /* out_rssi */
    call    lr2021_poll_rx
    li      t0, 8
    bne     a0, t0, .Lt13_fail
    la      a0, .Lraw
    la      a1, .Lrx_sample
    li      a2, 8
    call    .Lmemcmp
    bnez    a0, .Lt13_fail
    la      t0, .Lhash1
    lb      t1, 0(t0)
    li      t2, 36
    bne     t1, t2, .Lt13_fail
    la      t0, .Lhash2
    lbu     t1, 0(t0)
    li      t2, 82
    bne     t1, t2, .Lt13_fail

    /* Inject CRC error frame -> lr2021_poll_rx MUST return -1 */
    la      a0, .Lrx_sample
    li      a1, 8
    li      a2, 0
    li      a3, 100
    li      a4, ((1 << 18) | (1 << 6) | (1 << 22))
    call    mock_hal_inject_rx
    la      a0, .Lraw
    li      a1, 255
    li      a2, 0
    li      a3, 0
    call    lr2021_poll_rx
    li      t0, -1
    bne     a0, t0, .Lt13_fail

    /* Test CAD clear: IRQ_CAD_DONE (1<<20) only -> returns 0 */
    li      a0, (1 << 20)
    call    mock_hal_set_cad_irq
    call    lr2021_cad
    bnez    a0, .Lt13_fail
    /* Check CAD_DET_PEAK[SF8 = idx 3] == 58 sent at byte 6 of CAD params */
    la      t0, mock_last_cad
    lbu     t1, 6(t0)
    li      t2, 58
    bne     t1, t2, .Lt13_fail

    /* Test CAD busy: IRQ_CAD_DONE | IRQ_CAD_DETECTED (1<<7) -> returns 1 */
    li      a0, ((1 << 20) | (1 << 7))
    call    mock_hal_set_cad_irq
    call    lr2021_cad
    li      t0, 1
    bne     a0, t0, .Lt13_fail

    li      a0, 1
    j       .Lt13_rep
.Lt13_fail:
    li      a0, 0
.Lt13_rep:
    la      a1, .Ltname_13
    call    .Lreport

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
