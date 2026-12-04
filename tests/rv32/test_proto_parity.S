/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Companion v14 + MCRS v3 + Reactions + OTA
 * Runs live under `qemu-riscv32-static` (Linux RV32 syscalls: write=64, exit=93).
 * Verifies full parity across:
 *   1. Channel Reactions (CMD_SEND_CHANNEL_DATA=62 flood w/ scope+mode & direct,
 *      self-seen echo tracking, GRP_DATA=0x06 RX -> RESP_CODE_CHANNEL_DATA_RECV=27)
 *   2. Direct Reactions vs Human Chat & Shared UI Message Ring (TXT_TYPE_CLI_DATA=1
 *      no-ACK + zero UI ring pollution; human DM & channel chat populate g_ui_msg_ring
 *      & g_last_msg_*; return PATH+ACK updates contact out_path + emits 0x82)
 *   3. MCRS v3 0x70 / 0xE0 Peer Data Roundtrip (SUB_INFO, SUB_SEND_PEER_DATA wire
 *      0xE0|(attempt&3), RX [0xE0, 0x03] + auto-ACK, isolated SUB_SYNC_PEER_DATA)
 *   4. Companion v14 Commands (ADVERT RX -> 0x80, GET_ADVERT_PATH=42, EXPORT=17 /
 *      REMOVE=15 / IMPORT=18 / SHARE=16, SIGN_START/DATA/FINISH=33..35 Ed25519
 *      verify, EXPORT/IMPORT_PRIVATE_KEY=23..24, CMD_RUN_CLI_COMMAND=66 xx| prefix)
 *   5. Over-the-Air Repeater & Discovery Flows (SEND_LOGIN=26 -> 0x85 + HAS_CONN=28
 *      + LOGOUT=29, STATUS_REQ=27 -> 0x87, TELEMETRY_REQ=39 self & remote -> 0x8B,
 *      CONTROL_DATA=55 0x80->0x92 -> 0x8E, TRACE_PATH=36 -> 0x89, RAW_DATA=25 -> 0x84)
 *   6. OTA UI Prompt, Accept/Reject & Live Progress Globals (g_ui_ota_prompt_en,
 *      MANIFEST -> PROMPT + g_ui_ota_ver, REJECT -> IDLE, ACCEPT -> RECEIVING,
 *      OTA_DATA -> g_ui_ota_done/total, OTA_COMMIT -> READY)
 * ============================================================================ */

    .include "meshcore_consts.inc"

    .equ SYS_WRITE, 64
    .equ SYS_EXIT,  93

    .section .bss.test_parity, "aw", @nobits
    .balign 16
t_node_a:       .space NODE_STRUCT_SIZE
t_node_b:       .space NODE_STRUCT_SIZE
t_node_r:       .space NODE_STRUCT_SIZE
t_pkt1:         .space PKT_STRUCT_SIZE
t_pkt2:         .space PKT_STRUCT_SIZE
t_pkt3:         .space PKT_STRUCT_SIZE
t_in:           .space 320
t_out:          .space 320
t_push:         .space 320
t_blob:         .space 320
t_ota_sess:     .space 4096
t_ota_slot:     .space 16384
t_ota_img:      .space 128
t_ota_sha:      .space 32
t_ota_env:      .space 128
t_hash:         .space 16
t_failures:     .word 0

    .section .rodata.test_parity, "a", @progbits
    .balign 4
.Ls_banner:     .asciz "=== MeshCore RV32 Protocol Parity Suite ===\n"
.Ls_pass:       .asciz "[PASS] "
.Ls_fail:       .asciz "[FAIL] "
.Ls_nl:         .asciz "\n"
.Ls_all_ok:     .asciz "=== ALL RV32 PROTOCOL PARITY TESTS PASSED ===\n"
.Ls_any_fail:   .asciz "=== SOME RV32 PARITY TESTS FAILED ===\n"

.Lt1_name:      .asciz "channel_reactions_flood_and_direct_tx_rx"
.Lt2_name:      .asciz "direct_reactions_vs_human_chat_and_ui_ring"
.Lt3_name:      .asciz "mcrs_peer_data_0x70_0xe0_roundtrip"
.Lt4_name:      .asciz "companion_v14_commands_sign_contacts_cli"
.Lt5_name:      .asciz "repeater_air_login_status_telem_disc_ctrl_trace_raw"
.Lt6_name:      .asciz "ota_ui_prompt_accept_reject_and_progress"
.Lt7_name:      .asciz "qa_adversarial_v14_scope_unique_ts_40ch_mcrs"

    .balign 4
.Lseed_a:
    .byte 0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x18
    .byte 0x19,0x1A,0x1B,0x1C,0x1D,0x1E,0x1F,0x20
    .byte 0x21,0x22,0x23,0x24,0x25,0x26,0x27,0x28
    .byte 0x29,0x2A,0x2B,0x2C,0x2D,0x2E,0x2F,0x30
.Lseed_b:
    .byte 0x41,0x42,0x43,0x44,0x45,0x46,0x47,0x48
    .byte 0x49,0x4A,0x4B,0x4C,0x4D,0x4E,0x4F,0x50
    .byte 0x51,0x52,0x53,0x54,0x55,0x56,0x57,0x58
    .byte 0x59,0x5A,0x5B,0x5C,0x5D,0x5E,0x5F,0x60
.Lseed_r:
    .byte 0x71,0x72,0x73,0x74,0x75,0x76,0x77,0x78
    .byte 0x79,0x7A,0x7B,0x7C,0x7D,0x7E,0x7F,0x80
    .byte 0x81,0x82,0x83,0x84,0x85,0x86,0x87,0x88
    .byte 0x89,0x8A,0x8B,0x8C,0x8D,0x8E,0x8F,0x90

.Lchan1_sec:
    .byte 0xA0,0xA1,0xA2,0xA3,0xA4,0xA5,0xA6,0xA7
    .byte 0xA8,0xA9,0xAA,0xAB,0xAC,0xAD,0xAE,0xAF
    .byte 0xB0,0xB1,0xB2,0xB3,0xB4,0xB5,0xB6,0xB7
    .byte 0xB8,0xB9,0xBA,0xBB,0xBC,0xBD,0xBE,0xBF

.Lscope_key:
    .byte 0x10,0x20,0x30,0x40,0x50,0x60,0x70,0x80
    .byte 0x90,0xA0,0xB0,0xC0,0xD0,0xE0,0xF0,0x01

.Lreact_pay:    .byte 0x42, 0xF0, 0x9F, 0x91, 0x8D
.Ldm_react:     .asciz "r:+"
.Ldm_human:     .asciz "Privet!"
.Lch_in_yo:     .asciz "Yo!"
.Lch_human:     .asciz "Bob: Yo!"
.Ls_bob:        .asciz "Bob"
.Ls_alice:      .asciz "Alice"
.Ls_rptr:       .asciz "Rptr1"
.Ls_yo:         .asciz "#dev"
.Ls_pass_adm:   .asciz "secret"
.Ls_sign_msg:   .ascii "MeshCoreASM"
.Ls_cli_in:     .ascii "01|ver"
.Ls_cli_exp:    .ascii "01|v1.18.0-asm"
.Ls_ota_ver:    .asciz "v2.0.0-ota"

    .balign 4
.Lota_vt_esp:
    .word mock_ota_cap
    .word mock_ota_erase
    .word mock_ota_write
    .word mock_ota_read
    .word mock_ota_activate
    .word 0
    .word 0
    .word 0                         /* format_type = 0 (ESP) */
    .word OTA_ESP_CHIP_ESP32C6      /* 0x000D */
    .word 0

    .text
    .balign 4

/* --- Syscall & Helpers --- */
sys_write_str:
    mv      a1, a0
    li      a2, 0
1:  add     t0, a1, a2
    lbu     t1, 0(t0)
    beqz    t1, 2f
    addi    a2, a2, 1
    j       1b
2:  li      a0, 1
    li      a7, SYS_WRITE
    ecall
    ret

sys_exit:
    li      a7, SYS_EXIT
    ecall
    j       sys_exit

report_test:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    sw      s1, 4(sp)
    mv      s0, a0
    mv      s1, a1
    beqz    s0, 1f
    la      a0, .Ls_pass
    call    sys_write_str
    j       2f
1:  la      t0, t_failures
    lw      t1, 0(t0)
    addi    t1, t1, 1
    sw      t1, 0(t0)
    la      a0, .Ls_fail
    call    sys_write_str
2:  mv      a0, s1
    call    sys_write_str
    la      a0, .Ls_nl
    call    sys_write_str
    lw      s1, 4(sp)
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

memeq:
    li      t0, 0
1:  bgeu    t0, a2, 2f
    add     t1, a0, t0; lbu t1, 0(t1)
    add     t2, a1, t0; lbu t2, 0(t2)
    bne     t1, t2, 3f
    addi    t0, t0, 1
    j       1b
2:  li      a0, 1
    ret
3:  li      a0, 0
    ret

memzero:
1:  beqz    a1, 2f
    sb      zero, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       1b
2:  ret

memcpy_b:
1:  beqz    a2, 2f
    lbu     t0, 0(a1)
    sb      t0, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       1b
2:  ret

/* get_u32_le(a0=ptr) -> a0 */
get_u32_le:
    lbu     t0, 0(a0)
    lbu     t1, 1(a0); slli t1, t1, 8;  or t0, t0, t1
    lbu     t1, 2(a0); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 3(a0); slli t1, t1, 24; or a0, t0, t1
    ret

/* put_u32_le(a0=ptr, a1=val) */
put_u32_le:
    sb      a1, 0(a0)
    srli    t0, a1, 8;  sb t0, 1(a0)
    srli    t0, a1, 16; sb t0, 2(a0)
    srli    t0, a1, 24; sb t0, 3(a0)
    ret

/* send_cmd(a0=node, a1=pay_ptr, a2=pay_len) -> a0=out_len (t_out) */
send_cmd:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    la      t0, t_in
    li      t1, COMP_FRAME_IN; sb t1, 0(t0)
    sb      s2, 1(t0)
    srli    t1, s2, 8;         sb t1, 2(t0)
    addi    a0, t0, 3
    mv      a1, s1
    mv      a2, s2
    call    memcpy_b
    mv      a0, s0
    la      a1, t_in
    addi    a2, s2, 3
    la      a3, t_out
    li      a4, 300
    call    mc_companion_handle_frame
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* init_node(a0=node, a1=seed32, a2=name_cstr, a3=role) */
init_node:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    li      a1, NODE_STRUCT_SIZE
    call    memzero
    mv      a0, s1
    addi    a1, s0, NODE_OFF_PRV_KEY
    addi    a2, s0, NODE_OFF_PUB_KEY
    call    mc_ed25519_from_seed
    addi    t0, s0, NODE_OFF_NAME
    mv      t1, s2
1:  lbu     t2, 0(t1)
    sb      t2, 0(t0)
    addi    t0, t0, 1
    addi    t1, t1, 1
    bnez    t2, 1b
    sb      s3, NODE_OFF_ROLE(s0)
    li      t0, 8;         sb t0, NODE_OFF_MAX_HOPS(s0)
    li      t0, 3850;      sh t0, NODE_OFF_BATT_MV(s0)
    li      t0, 1735689600; sw t0, NODE_OFF_RTC_SEC(s0)
    li      t0, 5000;      sw t0, NODE_OFF_UPTIME_MS(s0)
    li      t0, 869618000; sw t0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 62500;     sw t0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    li      t0, 8;         sb t0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    li      t0, 5;         sb t0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    li      t0, 22;        sb t0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* add_contact_cmd(a0=node, a1=peer_node, a2=type, a3=out_path_len) */
add_contact_cmd:
    addi    sp, sp, -192
    sw      ra, 188(sp)
    sw      s0, 184(sp)
    sw      s1, 180(sp)
    sw      s2, 176(sp)
    sw      s3, 172(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    mv      a0, sp
    li      a1, 148
    call    memzero
    li      t0, CMD_ADD_UPDATE_CONTACT; sb t0, 0(sp)
    addi    a0, sp, 1
    addi    a1, s1, NODE_OFF_PUB_KEY
    li      a2, 32
    call    memcpy_b
    sb      s2, 33(sp)
    sb      zero, 34(sp)
    sb      s3, 35(sp)
    addi    a0, sp, 100
    addi    a1, s1, NODE_OFF_NAME
    li      a2, 16
    call    memcpy_b
    addi    a0, sp, 132; li a1, 100; call put_u32_le
    addi    a0, sp, 144; li a1, 100; call put_u32_le
    mv      a0, s0
    mv      a1, sp
    li      a2, 148
    call    send_cmd
    lw      s3, 172(sp)
    lw      s2, 176(sp)
    lw      s1, 180(sp)
    lw      s0, 184(sp)
    lw      ra, 188(sp)
    addi    sp, sp, 192
    ret

/* --- Mock ESP32-C6 OTA Callbacks --- */
mock_ota_cap:
    li      a0, 16384
    ret

mock_ota_erase:
    add     t0, a0, a1
    li      t1, 0xFF
1:  beqz    a2, 2f
    sb      t1, 0(t0)
    addi    t0, t0, 1
    addi    a2, a2, -1
    j       1b
2:  li      a0, 1
    ret

mock_ota_write:
    addi    sp, sp, -16; sw ra, 12(sp)
    add     a0, a0, a1
    mv      a1, a2
    mv      a2, a3
    call    memcpy_b
    li      a0, 1
    lw      ra, 12(sp); addi sp, sp, 16
    ret

mock_ota_read:
    addi    sp, sp, -16; sw ra, 12(sp)
    add     t0, a0, a1
    mv      a0, a2
    mv      a1, t0
    mv      a2, a3
    call    memcpy_b
    li      a0, 1
    lw      ra, 12(sp); addi sp, sp, 16
    ret

mock_ota_activate:
    li      a0, OTA_ERR_OK
    ret

/* ============================================================================
 * TEST 1: Channel Reactions (Flood + Scope + HashMode, Direct Path, Self-Seen,
 *         GRP_DATA 0x06 RX -> 0x83 -> CMD_SYNC_NEXT_MESSAGE -> RESP 27)
 * ============================================================================ */
test_1_channel_reactions:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)

    la      a0, t_node_a; la a1, .Lseed_a; la a2, .Ls_bob;   li a3, MC_ADV_TYPE_CHAT; call init_node
    la      a0, t_node_b; la a1, .Lseed_b; la a2, .Ls_alice; li a3, MC_ADV_TYPE_CHAT; call init_node

    /* Negotiate v14 */
    li      t0, CMD_DEVICE_QUERY; sb t0, 0(sp)
    li      t0, 14;               sb t0, 1(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 2; call send_cmd
    li      t0, 10; bltu a0, t0, .Lt1_fail
    la      t0, t_out; lbu t1, 3(t0); li t2, RESP_CODE_DEVICE_INFO; bne t1, t2, .Lt1_fail

    /* CMD_SET_CHANNEL (32) idx=1 "#dev" */
    mv      a0, sp; li a1, 70; call memzero
    li      t0, CMD_SET_CHANNEL; sb t0, 0(sp)
    li      t0, 1;   sb t0, 1(sp)
    li      t0, '#'; sb t0, 2(sp)
    li      t0, 'd'; sb t0, 3(sp)
    li      t0, 'e'; sb t0, 4(sp)
    li      t0, 'v'; sb t0, 5(sp)
    addi    a0, sp, 34; la a1, .Lchan1_sec; li a2, 16; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 50; call send_cmd
    la      t0, t_out; lbu t1, 3(t0); bnez t1, .Lt1_fail

    /* CMD_GET_CHANNEL (31) idx=1 -> 18 */
    li      t0, CMD_GET_CHANNEL; sb t0, 0(sp)
    li      t0, 1;               sb t0, 1(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 2; call send_cmd
    li      t0, 53; bne a0, t0, .Lt1_fail
    la      t0, t_out; lbu t1, 3(t0); li t2, RESP_CODE_CHANNEL_INFO; bne t1, t2, .Lt1_fail

    /* CMD_SET_FLOOD_SCOPE (54) & CMD_SET_PATH_HASH_MODE (61) */
    li      t0, CMD_SET_FLOOD_SCOPE; sb t0, 0(sp)
    sb      zero, 1(sp)
    addi    a0, sp, 2; la a1, .Lscope_key; li a2, 16; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 18; call send_cmd
    la      t0, t_out; lbu t1, 3(t0); bnez t1, .Lt1_fail

    li      t0, CMD_SET_PATH_HASH_MODE; sb t0, 0(sp)
    sb      zero, 1(sp)
    li      t0, 1; sb t0, 2(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 3; call send_cmd
    la      t0, t_out; lbu t1, 3(t0); bnez t1, .Lt1_fail

    /* CMD_SEND_CHANNEL_DATA (62) Flood (0xFF) */
    li      t0, CMD_SEND_CHANNEL_DATA; sb t0, 0(sp)
    li      t0, 1;                sb t0, 1(sp)
    li      t0, OUT_PATH_UNKNOWN; sb t0, 2(sp)
    li      t0, 0x0E;             sb t0, 3(sp)
    li      t0, 0xFF;             sb t0, 4(sp)
    addi    a0, sp, 5; la a1, .Lreact_pay; li a2, 5; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 10; call send_cmd
    la      t0, t_out; lbu t1, 3(t0); bnez t1, .Lt1_fail

    la      s0, g_comp_tx_pkt
    lbu     t0, PKT_OFF_HEADER(s0); li t1, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_TRANSPORT_FLOOD); bne t0, t1, .Lt1_fail
    lbu     t0, PKT_OFF_PATH_LEN(s0); li t1, 0x40; bne t0, t1, .Lt1_fail
    lhu     t0, PKT_OFF_TC0(s0); lhu t1, PKT_OFF_TC1(s0); or t0, t0, t1; beqz t0, .Lt1_fail
    la      t0, t_node_a; lhu t0, NODE_OFF_FLAGS(t0); li t1, NODE_FLAG_TX_PENDING; and t0, t0, t1; beqz t0, .Lt1_fail

    mv      a0, s0; la a1, t_hash; call mc_packet_hash
    la      a0, t_node_a; li t0, NODE_OFF_SEEN; add a0, a0, t0; la a1, t_hash; call mc_seen_check_add
    li      t0, 1; bne a0, t0, .Lt1_fail

    li      t0, 28; sb t0, PKT_OFF_SNR(s0)
    li      t0, 75; sb t0, PKT_OFF_RSSI(s0)
    la      a0, t_node_b; mv a1, s0; la a2, t_push; la a3, t_pkt2
    call    mc_companion_rx_packet
    li      t0, 4; bne a0, t0, .Lt1_fail
    la      t0, t_push; lbu t0, 3(t0); li t1, PUSH_CODE_MSG_WAITING; bne t0, t1, .Lt1_fail
    la      t0, g_ui_msg_count; lw t0, 0(t0); bnez t0, .Lt1_fail

    li      t0, CMD_SYNC_NEXT_MESSAGE; sb t0, 0(sp)
    la      a0, t_node_b; mv a1, sp; li a2, 1; call send_cmd
    li      t0, 17; bne a0, t0, .Lt1_fail
    la      s1, t_out
    lbu     t0, 3(s1);  li t1, RESP_CODE_CHANNEL_DATA_RECV; bne t0, t1, .Lt1_fail
    lbu     t0, 5(s1);  bnez t0, .Lt1_fail
    lbu     t0, 6(s1);  bnez t0, .Lt1_fail
    lbu     t0, 7(s1);  li t1, 1;    bne t0, t1, .Lt1_fail
    lbu     t0, 8(s1);  li t1, 0x40; bne t0, t1, .Lt1_fail
    lbu     t0, 9(s1);  li t1, 0x0E; bne t0, t1, .Lt1_fail
    lbu     t0, 10(s1); li t1, 0xFF; bne t0, t1, .Lt1_fail
    lbu     t0, 11(s1); li t1, 5;    bne t0, t1, .Lt1_fail
    addi    a0, s1, 12; la a1, .Lreact_pay; li a2, 5; call memeq
    beqz    a0, .Lt1_fail

    /* Reset scope & hash mode */
    li      t0, CMD_SET_FLOOD_SCOPE; sb t0, 0(sp); sb zero, 1(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 2; call send_cmd
    li      t0, CMD_SET_PATH_HASH_MODE; sb t0, 0(sp); sb zero, 1(sp); sb zero, 2(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 3; call send_cmd

    /* CMD_SEND_CHANNEL_DATA (62) Direct [0xAA, 0xBB] */
    li      t0, CMD_SEND_CHANNEL_DATA; sb t0, 0(sp)
    li      t0, 1;    sb t0, 1(sp)
    li      t0, 2;    sb t0, 2(sp)
    li      t0, 0xAA; sb t0, 3(sp)
    li      t0, 0xBB; sb t0, 4(sp)
    li      t0, 0x0E; sb t0, 5(sp)
    li      t0, 0xFF; sb t0, 6(sp)
    addi    a0, sp, 7; la a1, .Lreact_pay; li a2, 5; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 12; call send_cmd
    la      t0, t_out; lbu t0, 3(t0); bnez t0, .Lt1_fail

    la      s0, g_comp_tx_pkt
    lbu     t0, PKT_OFF_HEADER(s0); li t1, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_DIRECT); bne t0, t1, .Lt1_fail
    lbu     t0, PKT_OFF_PATH_LEN(s0); li t1, 2;    bne t0, t1, .Lt1_fail
    lbu     t0, (PKT_OFF_PATH+0)(s0); li t1, 0xAA; bne t0, t1, .Lt1_fail
    lbu     t0, (PKT_OFF_PATH+1)(s0); li t1, 0xBB; bne t0, t1, .Lt1_fail

    la      a0, t_node_b; mv a1, s0; la a2, t_push; la a3, t_pkt2
    call    mc_companion_rx_packet
    li      t0, 4; bne a0, t0, .Lt1_fail
    li      t0, CMD_SYNC_NEXT_MESSAGE; sb t0, 0(sp)
    la      a0, t_node_b; mv a1, sp; li a2, 1; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_CHANNEL_DATA_RECV; bne t0, t1, .Lt1_fail
    lbu     t0, 8(s1); li t1, OUT_PATH_UNKNOWN;            bne t0, t1, .Lt1_fail

    li      a0, 1
    j       .Lt1_done
.Lt1_fail:
    li      a0, 0
.Lt1_done:
    la      a1, .Lt1_name
    call    report_test
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret

/* ============================================================================
 * TEST 2: Direct Reactions vs Human Chat, UI Message Ring, and Return Path+ACK
 * ============================================================================ */
test_2_direct_reactions_and_ui_ring:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)
    sw      s2, 96(sp)

    la      a0, t_node_a; la a1, t_node_b; li a2, MC_ADV_TYPE_CHAT; li a3, OUT_PATH_UNKNOWN; call add_contact_cmd
    la      a0, t_node_b; la a1, t_node_a; li a2, MC_ADV_TYPE_CHAT; li a3, OUT_PATH_UNKNOWN; call add_contact_cmd

    /* 1. Direct Reaction (CLI_DATA=1) Alice -> Bob */
    li      t0, CMD_SEND_TXT_MSG;     sb t0, 0(sp)
    li      t0, MC_TXT_TYPE_CLI_DATA; sb t0, 1(sp)
    sb      zero, 2(sp)
    addi    a0, sp, 3; li a1, 1735689610; call put_u32_le
    addi    a0, sp, 7; la a1, t_node_a; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 6; call memcpy_b
    addi    a0, sp, 13; la a1, .Ldm_react; li a2, 3; call memcpy_b
    la      a0, t_node_b; mv a1, sp; li a2, 16; call send_cmd
    li      t0, 13; bne a0, t0, .Lt2_fail
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt2_fail
    lbu     t0, 4(s1); li t1, 1;              bne t0, t1, .Lt2_fail

    la      a0, t_pkt1; la a1, g_comp_tx_pkt; li a2, PKT_STRUCT_SIZE; call memcpy_b
    la      a0, t_pkt2; li a1, PKT_STRUCT_SIZE; call memzero
    la      a0, t_node_a; la a1, t_pkt1; la a2, t_push; la a3, t_pkt2
    call    mc_companion_rx_packet
    li      t0, 4; bne a0, t0, .Lt2_fail
    la      t0, t_pkt2; lhu t0, PKT_OFF_PAYLOAD_LEN(t0); bnez t0, .Lt2_fail
    la      t0, g_ui_msg_count; lw t0, 0(t0); bnez t0, .Lt2_fail

    li      t0, CMD_SYNC_NEXT_MESSAGE; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 1; call send_cmd
    li      t0, 22; bne a0, t0, .Lt2_fail
    la      s1, t_out
    lbu     t0, 3(s1);  li t1, RESP_CODE_CONTACT_MSG_V3; bne t0, t1, .Lt2_fail
    lbu     t0, 14(s1); li t1, MC_TXT_TYPE_CLI_DATA;     bne t0, t1, .Lt2_fail

    /* 2. Human DM ("Privet!") over 2-hop flood [0x11, 0x22] */
    li      t0, CMD_SEND_TXT_MSG;  sb t0, 0(sp)
    li      t0, MC_TXT_TYPE_PLAIN; sb t0, 1(sp)
    sb      zero, 2(sp)
    addi    a0, sp, 3; li a1, 1735689620; call put_u32_le
    addi    a0, sp, 7; la a1, t_node_a; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 6; call memcpy_b
    addi    a0, sp, 13; la a1, .Ldm_human; li a2, 7; call memcpy_b
    la      a0, t_node_b; mv a1, sp; li a2, 20; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt2_fail
    addi    a0, s1, 5; call get_u32_le; mv s2, a0

    la      a0, t_pkt1; la a1, g_comp_tx_pkt; li a2, PKT_STRUCT_SIZE; call memcpy_b
    la      s0, t_pkt1
    li      t0, 2;    sb t0, PKT_OFF_PATH_LEN(s0)
    li      t0, 0x11; sb t0, (PKT_OFF_PATH+0)(s0)
    li      t0, 0x22; sb t0, (PKT_OFF_PATH+1)(s0)

    la      a0, t_pkt2; li a1, PKT_STRUCT_SIZE; call memzero
    la      a0, t_node_a; mv a1, s0; la a2, t_push; la a3, t_pkt2
    call    mc_companion_rx_packet
    li      t0, 4; bne a0, t0, .Lt2_fail

    la      t0, g_ui_msg_count; lw t0, 0(t0); li t1, 1; bne t0, t1, .Lt2_fail
    la      a0, g_ui_msg_ring; addi a0, a0, 4;  la a1, .Ls_alice; li a2, 6; call memeq; beqz a0, .Lt2_fail
    la      a0, g_ui_msg_ring; addi a0, a0, 36; la a1, .Ldm_human; li a2, 8; call memeq; beqz a0, .Lt2_fail
    la      a0, g_last_msg_from; la a1, .Ls_alice;  li a2, 6; call memeq; beqz a0, .Lt2_fail
    la      a0, g_last_msg_text; la a1, .Ldm_human; li a2, 8; call memeq; beqz a0, .Lt2_fail

    la      s0, t_pkt2; lhu t0, PKT_OFF_PAYLOAD_LEN(s0); beqz t0, .Lt2_fail
    lbu     t0, PKT_OFF_HEADER(s0); srli t0, t0, 2; andi t0, t0, 15; li t1, MC_PT_PATH; bne t0, t1, .Lt2_fail

    li      t0, CMD_SYNC_NEXT_MESSAGE; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 1; call send_cmd

    /* Deliver return PATH+ACK to Alice -> 0x82 + learned path */
    la      a0, t_node_b; la a1, t_pkt2; la a2, t_push; la a3, t_pkt3
    call    mc_companion_rx_packet
    li      t0, 12; bne a0, t0, .Lt2_fail
    la      s1, t_push
    lbu     t0, 3(s1); li t1, PUSH_CODE_SEND_CONFIRMED; bne t0, t1, .Lt2_fail
    addi    a0, s1, 4; call get_u32_le; bne a0, s2, .Lt2_fail

    /* Next Direct Reaction uses learned direct path [0x22, 0x11] (sent_flag == 0) */
    li      t0, CMD_SEND_TXT_MSG;     sb t0, 0(sp)
    li      t0, MC_TXT_TYPE_CLI_DATA; sb t0, 1(sp)
    sb      zero, 2(sp)
    addi    a0, sp, 3; li a1, 1735689630; call put_u32_le
    addi    a0, sp, 7; la a1, t_node_a; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 6; call memcpy_b
    addi    a0, sp, 13; la a1, .Ldm_react; li a2, 3; call memcpy_b
    la      a0, t_node_b; mv a1, sp; li a2, 16; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt2_fail
    lbu     t0, 4(s1); bnez t0, .Lt2_fail
    la      s0, g_comp_tx_pkt
    lbu     t0, PKT_OFF_HEADER(s0); li t1, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_DIRECT); bne t0, t1, .Lt2_fail
    lbu     t0, (PKT_OFF_PATH+0)(s0); li t1, 0x11; bne t0, t1, .Lt2_fail
    lbu     t0, (PKT_OFF_PATH+1)(s0); li t1, 0x22; bne t0, t1, .Lt2_fail

    la      a0, t_node_a; la a1, g_comp_tx_pkt; la a2, t_push; la a3, t_pkt3
    call    mc_companion_rx_packet
    li      t0, CMD_SYNC_NEXT_MESSAGE; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 1; call send_cmd

    /* 3. Human Channel Chat ("Bob: Yo!") */
    li      t0, CMD_SEND_CHANNEL_TXT_MSG; sb t0, 0(sp)
    sb      zero, 1(sp)
    li      t0, 1; sb t0, 2(sp)
    addi    a0, sp, 3; li a1, 1735689640; call put_u32_le
    addi    a0, sp, 7; la a1, .Lch_in_yo; li a2, 3; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 10; call send_cmd
    la      t0, t_out; lbu t0, 3(t0); bnez t0, .Lt2_fail

    la      a0, t_node_b; la a1, g_comp_tx_pkt; la a2, t_push; la a3, t_pkt3
    call    mc_companion_rx_packet
    li      t0, 4; bne a0, t0, .Lt2_fail

    la      t0, g_ui_msg_count; lw t0, 0(t0); li t1, 2; bne t0, t1, .Lt2_fail
    la      a0, g_ui_msg_ring; addi a0, a0, (UI_MSG_SLOT_STRIDE + 4);  la a1, .Ls_yo;      li a2, 5; call memeq; beqz a0, .Lt2_fail
    la      a0, g_ui_msg_ring; addi a0, a0, (UI_MSG_SLOT_STRIDE + 36); la a1, .Lch_human; li a2, 9; call memeq; beqz a0, .Lt2_fail

    li      t0, CMD_SYNC_NEXT_MESSAGE; sb t0, 0(sp)
    la      a0, t_node_b; mv a1, sp; li a2, 1; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_CHANNEL_MSG_V3; bne t0, t1, .Lt2_fail

    li      a0, 1
    j       .Lt2_done
.Lt2_fail:
    li      a0, 0
.Lt2_done:
    la      a1, .Lt2_name
    call    report_test
    lw      s2, 96(sp)
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret

/* ============================================================================
 * TEST 3: MCRS v3 0x70 / 0xE0 Peer Data TX -> RX -> Auto-ACK -> Sync Roundtrip
 * ============================================================================ */
test_3_mcrs_peer_data:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)
    sw      s2, 96(sp)

    li      t0, MCRS_OPCODE;   sb t0, 0(sp)
    li      t0, MCRS_SUB_INFO; sb t0, 1(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 2; call send_cmd
    li      t0, 19; bltu a0, t0, .Lt3_fail
    la      s1, t_out
    lbu     t0, 3(s1); li t1, MCRS_OPCODE;   bne t0, t1, .Lt3_fail
    lbu     t0, 4(s1); li t1, MCRS_SUB_INFO; bne t0, t1, .Lt3_fail
    lbu     t0, 5(s1); li t1, MCRS_VERSION;  bne t0, t1, .Lt3_fail

    li      t0, MCRS_OPCODE;             sb t0, 0(sp)
    li      t0, MCRS_SUB_SEND_PEER_DATA; sb t0, 1(sp)
    li      t0, 2;                       sb t0, 2(sp)
    addi    a0, sp, 3; li a1, 0x12345678; call put_u32_le
    addi    a0, sp, 7; la a1, t_node_b; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 6; call memcpy_b
    li      t0, 0xEF; sb t0, 13(sp)
    li      t0, 0xBE; sb t0, 14(sp)
    li      t0, 'P';  sb t0, 15(sp)
    li      t0, 'I';  sb t0, 16(sp)
    li      t0, 'N';  sb t0, 17(sp)
    li      t0, 'G';  sb t0, 18(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 19; call send_cmd
    li      t0, 14; bne a0, t0, .Lt3_fail
    la      s1, t_out
    lbu     t0, 3(s1); li t1, MCRS_OPCODE;             bne t0, t1, .Lt3_fail
    lbu     t0, 4(s1); li t1, MCRS_SUB_SEND_PEER_DATA; bne t0, t1, .Lt3_fail
    addi    a0, s1, 6; call get_u32_le; mv s2, a0

    la      a0, t_pkt1; la a1, g_comp_tx_pkt; li a2, PKT_STRUCT_SIZE; call memcpy_b
    la      a0, t_pkt2; li a1, PKT_STRUCT_SIZE; call memzero
    la      a0, t_node_b; la a1, t_pkt1; la a2, t_push; la a3, t_pkt2
    call    mc_companion_rx_packet
    li      t0, 5; bne a0, t0, .Lt3_fail
    la      s1, t_push
    lbu     t0, 3(s1); li t1, MCRS_PUSH_OPCODE;          bne t0, t1, .Lt3_fail
    lbu     t0, 4(s1); li t1, MCRS_SUB_PEER_DATA_WAITING; bne t0, t1, .Lt3_fail

    la      t0, t_pkt2; lhu t0, PKT_OFF_PAYLOAD_LEN(t0); li t1, 4; bne t0, t1, .Lt3_fail
    la      t0, g_ui_msg_count; lw t0, 0(t0); li t1, 2; bne t0, t1, .Lt3_fail

    li      t0, CMD_SYNC_NEXT_MESSAGE; sb t0, 0(sp)
    la      a0, t_node_b; mv a1, sp; li a2, 1; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_NO_MORE_MSGS; bne t0, t1, .Lt3_fail

    li      t0, MCRS_OPCODE;             sb t0, 0(sp)
    li      t0, MCRS_SUB_SYNC_PEER_DATA; sb t0, 1(sp)
    la      a0, t_node_b; mv a1, sp; li a2, 2; call send_cmd
    li      t0, 24; bne a0, t0, .Lt3_fail
    la      s1, t_out
    lbu     t0, 3(s1);  li t1, MCRS_OPCODE;             bne t0, t1, .Lt3_fail
    lbu     t0, 4(s1);  li t1, MCRS_SUB_SYNC_PEER_DATA; bne t0, t1, .Lt3_fail
    lbu     t0, 17(s1); li t1, 0xEF; bne t0, t1, .Lt3_fail
    lbu     t0, 18(s1); li t1, 0xBE; bne t0, t1, .Lt3_fail
    lbu     t0, 19(s1); li t1, 4;    bne t0, t1, .Lt3_fail
    lbu     t0, 20(s1); li t1, 'P';  bne t0, t1, .Lt3_fail
    lbu     t0, 23(s1); li t1, 'G';  bne t0, t1, .Lt3_fail

    la      a0, t_node_b; mv a1, sp; li a2, 2; call send_cmd
    li      t0, 5; bne a0, t0, .Lt3_fail

    la      a0, t_node_a; la a1, t_pkt2; la a2, t_push; la a3, t_pkt3
    call    mc_companion_rx_packet
    li      t0, 12; bne a0, t0, .Lt3_fail
    la      s1, t_push
    lbu     t0, 3(s1); li t1, PUSH_CODE_SEND_CONFIRMED; bne t0, t1, .Lt3_fail
    addi    a0, s1, 4; call get_u32_le; bne a0, s2, .Lt3_fail

    li      a0, 1
    j       .Lt3_done
.Lt3_fail:
    li      a0, 0
.Lt3_done:
    la      a1, .Lt3_name
    call    report_test
    lw      s2, 96(sp)
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret

/* ============================================================================
 * TEST 4: Companion v14 Commands (ADVERT -> 0x80, GET_ADVERT_PATH=42, EXPORT=17 /
 *         REMOVE=15 / IMPORT=18 / SHARE=16, SIGN=33..35, PRIVKEY=23..24, CLI=66)
 * ============================================================================ */
test_4_companion_v14_cmds:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)
    sw      s2, 96(sp)

    la      a0, t_node_r; la a1, .Lseed_r; la a2, .Ls_rptr; li a3, MC_ADV_TYPE_REPEATER; call init_node

    la      a0, t_node_r; la a1, t_pkt1; call mc_advert_build_packet
    beqz    a0, .Lt4_fail
    la      s0, t_pkt1
    li      t0, 2;    sb t0, PKT_OFF_PATH_LEN(s0)
    li      t0, 0x77; sb t0, (PKT_OFF_PATH+0)(s0)
    li      t0, 0x88; sb t0, (PKT_OFF_PATH+1)(s0)

    la      a0, t_node_a; mv a1, s0; la a2, t_push; la a3, t_pkt2
    call    mc_companion_rx_packet
    li      t0, 36; bne a0, t0, .Lt4_fail
    la      s1, t_push; lbu t0, 3(s1); li t1, PUSH_CODE_ADVERT; bne t0, t1, .Lt4_fail

    li      t0, CMD_GET_ADVERT_PATH; sb t0, 0(sp)
    sb      zero, 1(sp)
    addi    a0, sp, 2; la a1, t_node_r; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 32; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 34; call send_cmd
    li      t0, 11; bne a0, t0, .Lt4_fail
    la      s1, t_out
    lbu     t0, 3(s1);  li t1, RESP_CODE_ADVERT_PATH; bne t0, t1, .Lt4_fail
    lbu     t0, 8(s1);  li t1, 2;                     bne t0, t1, .Lt4_fail
    lbu     t0, 9(s1);  li t1, 0x77;                  bne t0, t1, .Lt4_fail
    lbu     t0, 10(s1); li t1, 0x88;                  bne t0, t1, .Lt4_fail

    li      t0, CMD_EXPORT_CONTACT; sb t0, 0(sp)
    addi    a0, sp, 1; la a1, t_node_r; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 32; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 33; call send_cmd
    li      t0, 105; bltu a0, t0, .Lt4_fail
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_EXPORT_CONTACT; bne t0, t1, .Lt4_fail
    lbu     t0, 1(s1); lbu t1, 2(s1); slli t1, t1, 8; or s2, t0, t1; addi s2, s2, -1
    la      a0, t_blob; addi a1, s1, 4; mv a2, s2; call memcpy_b

    li      t0, CMD_REMOVE_CONTACT; sb t0, 0(sp)
    addi    a0, sp, 1; la a1, t_node_r; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 32; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 33; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt4_fail

    li      t0, CMD_GET_CONTACT_BY_KEY; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 33; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_ERR;      bne t0, t1, .Lt4_fail
    lbu     t0, 4(s1); li t1, ERR_CODE_NOT_FOUND; bne t0, t1, .Lt4_fail

    la      s0, t_push
    li      t0, CMD_IMPORT_CONTACT; sb t0, 0(s0)
    addi    a0, s0, 1; la a1, t_blob; mv a2, s2; call memcpy_b
    la      a0, t_node_a; mv a1, s0; addi a2, s2, 1; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt4_fail

    li      t0, CMD_GET_CONTACT_BY_KEY; sb t0, 0(sp)
    addi    a0, sp, 1; la a1, t_node_r; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 32; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 33; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_CONTACT; bne t0, t1, .Lt4_fail

    li      t0, CMD_SHARE_CONTACT; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 33; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt4_fail
    la      s0, g_comp_tx_pkt
    lbu     t0, PKT_OFF_HEADER(s0); li t1, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); bne t0, t1, .Lt4_fail
    lbu     t0, PKT_OFF_PATH_LEN(s0); bnez t0, .Lt4_fail

    /* SIGN_START (33) -> SIGN_DATA (34) -> SIGN_FINISH (35) */
    li      t0, CMD_SIGN_START; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 1; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_SIGN_START; bne t0, t1, .Lt4_fail

    li      t0, CMD_SIGN_DATA; sb t0, 0(sp)
    addi    a0, sp, 1; la a1, .Ls_sign_msg; li a2, 11; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 12; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt4_fail

    li      t0, CMD_SIGN_FINISH; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 1; call send_cmd
    li      t0, 68; bne a0, t0, .Lt4_fail
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_SIGNATURE; bne t0, t1, .Lt4_fail
    la      a0, t_node_a; addi a0, a0, NODE_OFF_PUB_KEY
    la      a1, .Ls_sign_msg; li a2, 11; addi a3, s1, 4
    call    mc_ed25519_verify
    li      t0, 1; bne a0, t0, .Lt4_fail

    /* EXPORT_PRIVATE_KEY (23) & IMPORT_PRIVATE_KEY (24) */
    li      t0, CMD_EXPORT_PRIVATE_KEY; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 1; call send_cmd
    li      t0, 68; bne a0, t0, .Lt4_fail
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_PRIVATE_KEY; bne t0, t1, .Lt4_fail
    li      t0, CMD_IMPORT_PRIVATE_KEY; sb t0, 0(sp)
    addi    a0, sp, 1; addi a1, s1, 4; li a2, 64; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 65; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt4_fail

    /* CMD_RUN_CLI_COMMAND (66): "01|ver" -> [29, "01|v1.18.0-asm"] */
    li      t0, CMD_RUN_CLI_COMMAND; sb t0, 0(sp)
    addi    a0, sp, 1; la a1, .Ls_cli_in; li a2, 6; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 7; call send_cmd
    li      t0, 18; bltu a0, t0, .Lt4_fail
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_CLI_REPLY; bne t0, t1, .Lt4_fail
    addi    a0, s1, 4; la a1, .Ls_cli_exp; li a2, 14; call memeq; beqz a0, .Lt4_fail

    li      a0, 1
    j       .Lt4_done
.Lt4_fail:
    li      a0, 0
.Lt4_done:
    la      a1, .Lt4_name
    call    report_test
    lw      s2, 96(sp)
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret

/* ============================================================================
 * TEST 5: Repeater Over-the-Air Login, Status, Telemetry, Control, Trace & Raw
 * ============================================================================ */
test_5_repeater_air_and_pushes:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)

    la      a0, t_node_r; addi a0, a0, NODE_OFF_ADMIN_PASS; la a1, .Ls_pass_adm; li a2, 7; call memcpy_b

    /* 1. CMD_SEND_LOGIN (26) -> mc_repeater_rx_admin_pkt -> 0x85 */
    li      t0, CMD_SEND_LOGIN; sb t0, 0(sp)
    addi    a0, sp, 1; la a1, t_node_r; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 32; call memcpy_b
    addi    a0, sp, 33; la a1, .Ls_pass_adm; li a2, 6; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 39; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt5_fail

    la      a0, t_node_r; la a1, g_comp_tx_pkt; la a2, t_pkt2; li a3, 0
    call    mc_repeater_rx_admin_pkt
    li      t0, 1; bne a0, t0, .Lt5_fail

    la      a0, t_node_a; la a1, t_pkt2; la a2, t_push; la a3, t_pkt3
    call    mc_companion_rx_packet
    li      t0, 5; bltu a0, t0, .Lt5_fail
    la      s1, t_push; lbu t0, 3(s1); li t1, PUSH_CODE_LOGIN_SUCCESS; bne t0, t1, .Lt5_fail

    li      t0, CMD_HAS_CONNECTION; sb t0, 0(sp)
    addi    a0, sp, 1; la a1, t_node_r; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 32; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 33; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt5_fail

    /* 2. CMD_SEND_STATUS_REQ (27) -> 0x87 */
    li      t0, CMD_SEND_STATUS_REQ; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 33; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt5_fail

    la      a0, t_node_r; la a1, g_comp_tx_pkt; la a2, t_pkt2; li a3, 0
    call    mc_repeater_rx_admin_pkt
    li      t0, 1; bne a0, t0, .Lt5_fail
    la      a0, t_node_a; la a1, t_pkt2; la a2, t_push; la a3, t_pkt3
    call    mc_companion_rx_packet
    la      s1, t_push; lbu t0, 3(s1); li t1, PUSH_CODE_STATUS_RESPONSE; bne t0, t1, .Lt5_fail

    /* 3. CMD_SEND_TELEMETRY_REQ (39) self & remote -> 0x8B */
    li      t0, CMD_SEND_TELEMETRY_REQ; sb t0, 0(sp)
    sb      zero, 1(sp); sb zero, 2(sp); sb zero, 3(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 4; call send_cmd
    li      t0, 15; bne a0, t0, .Lt5_fail
    la      s1, t_out; lbu t0, 3(s1); li t1, PUSH_CODE_TELEMETRY_RESPONSE; bne t0, t1, .Lt5_fail

    addi    a0, sp, 4; la a1, t_node_r; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 32; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 36; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt5_fail
    la      a0, t_node_r; la a1, g_comp_tx_pkt; la a2, t_pkt2; li a3, 0
    call    mc_repeater_rx_admin_pkt
    li      t0, 1; bne a0, t0, .Lt5_fail
    la      a0, t_node_a; la a1, t_pkt2; la a2, t_push; la a3, t_pkt3
    call    mc_companion_rx_packet
    la      s1, t_push; lbu t0, 3(s1); li t1, PUSH_CODE_TELEMETRY_RESPONSE; bne t0, t1, .Lt5_fail

    /* CMD_LOGOUT (29) */
    li      t0, CMD_LOGOUT; sb t0, 0(sp)
    addi    a0, sp, 1; la a1, t_node_r; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 32; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 33; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt5_fail
    li      t0, CMD_HAS_CONNECTION; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 33; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_ERR; bne t0, t1, .Lt5_fail

    /* 4. CMD_SEND_CONTROL_DATA (55) 0x80 -> 0x92 -> 0x8E */
    li      t0, CMD_SEND_CONTROL_DATA; sb t0, 0(sp)
    li      t0, 0x80; sb t0, 1(sp)
    li      t0, 0xFF; sb t0, 2(sp)
    addi    a0, sp, 3; li a1, 0x44332211; call put_u32_le
    la      a0, t_node_a; mv a1, sp; li a2, 7; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt5_fail

    la      a0, t_node_r; la a1, g_comp_tx_pkt; la a2, t_pkt2; li a3, 0
    call    mc_repeater_rx_admin_pkt
    li      t0, 1; bne a0, t0, .Lt5_fail
    la      a0, t_node_a; la a1, t_pkt2; la a2, t_push; la a3, t_pkt3
    call    mc_companion_rx_packet
    li      t0, 10; bltu a0, t0, .Lt5_fail
    la      s1, t_push; lbu t0, 3(s1); li t1, PUSH_CODE_CONTROL_DATA; bne t0, t1, .Lt5_fail

    /* 5. CMD_SEND_TRACE_PATH (36) -> 0x89 */
    li      t0, CMD_SEND_TRACE_PATH; sb t0, 0(sp)
    addi    a0, sp, 1; li a1, 0xAABBCCDD; call put_u32_le
    addi    a0, sp, 5; li a1, 0x01020304; call put_u32_le
    sb      zero, 9(sp)
    li      t0, 0x55; sb t0, 10(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 11; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt5_fail

    la      s0, g_comp_tx_pkt
    li      t0, 1;    sb t0, PKT_OFF_PATH_LEN(s0)
    li      t0, 0x14; sb t0, (PKT_OFF_PATH+0)(s0)
    la      a0, t_node_b; mv a1, s0; la a2, t_push; la a3, t_pkt3
    call    mc_companion_rx_packet
    li      t0, 10; bltu a0, t0, .Lt5_fail
    la      s1, t_push; lbu t0, 3(s1); li t1, PUSH_CODE_TRACE_DATA; bne t0, t1, .Lt5_fail

    /* 6. CMD_SEND_RAW_DATA (25) -> 0x84 */
    li      t0, CMD_SEND_RAW_DATA; sb t0, 0(sp)
    sb      zero, 1(sp)
    li      t0, 'R'; sb t0, 2(sp)
    li      t0, 'A'; sb t0, 3(sp)
    li      t0, 'W'; sb t0, 4(sp)
    li      t0, '!'; sb t0, 5(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 6; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt5_fail

    la      a0, t_node_b; la a1, g_comp_tx_pkt; la a2, t_push; la a3, t_pkt3
    call    mc_companion_rx_packet
    li      t0, 11; bne a0, t0, .Lt5_fail
    la      s1, t_push; lbu t0, 3(s1); li t1, PUSH_CODE_RAW_DATA; bne t0, t1, .Lt5_fail
    lbu     t0, 7(s1); li t1, 'R'; bne t0, t1, .Lt5_fail

    li      a0, 1
    j       .Lt5_done
.Lt5_fail:
    li      a0, 0
.Lt5_done:
    la      a1, .Lt5_name
    call    report_test
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret

/* ============================================================================
 * TEST 6: OTA UI Confirmation Prompt, Reject/Accept & Live Progress Globals
 * ============================================================================ */
test_6_ota_ui_prompt_and_progress:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)

    la      a0, t_ota_sess; li a1, 4096; call memzero
    la      a0, t_ota_img;  li a1, 128;  call memzero
    la      a0, t_ota_env;  li a1, 128;  call memzero

    la      a0, t_ota_sess; la a1, .Lota_vt_esp; la a2, t_ota_slot
    call    mc_ota_init

    /* Build valid 128-byte ESP32-C6 image (chip_id = 0x000D) */
    la      s0, t_ota_img
    li      t0, 0xE9; sb t0, 0(s0)
    li      t0, 1;    sb t0, 1(s0)
    li      t0, 0x0D; sb t0, 12(s0)
    sb      zero, 13(s0)
    li      t0, 1;    sb t0, 23(s0)
    mv      a0, s0; li a1, 96;  addi a2, s0, 96; call mc_sha256
    mv      a0, s0; li a1, 128; la   a2, t_ota_sha; call mc_sha256

    /* Build 64B unsigned MCFW v1 manifest ("v2.0.0-ota") at t_ota_env[5..68] */
    la      s1, t_ota_env
    sh      zero, 0(s1)
    li      t0, 64;  sh t0, 2(s1)
    sb      t0, 4(s1)
    addi    s0, s1, 5
    li      t0, 'M'; sb t0, 0(s0)
    li      t0, 'C'; sb t0, 1(s0)
    li      t0, 'F'; sb t0, 2(s0)
    li      t0, 'W'; sb t0, 3(s0)
    li      t0, 1;   sb t0, 4(s0)
    li      t0, 1;   sb t0, 5(s0)
    li      t0, 2;   sb t0, 6(s0)
    sb      zero, 7(s0)
    addi    a0, s0, 8;  li a1, 29;  call put_u32_le
    addi    a0, s0, 12; li a1, 128; call put_u32_le
    addi    a0, s0, 16; la a1, t_ota_sha; li a2, 32; call memcpy_b
    addi    a0, s0, 48; li a1, 1735689600; call put_u32_le
    li      t0, 10;  sb t0, 52(s0)
    addi    a0, s0, 53; la a1, .Ls_ota_ver; li a2, 10; call memcpy_b
    sb      zero, 63(s0)

    la      t0, g_ui_ota_prompt_en; li t1, 1; sw t1, 0(t0)
    la      t0, g_ui_ota_decision;  sw zero, 0(t0)
    la      t0, g_ui_ota_state;     sw zero, 0(t0)

    /* 1. MANIFEST -> PROMPT */
    la      a0, t_ota_sess; li a1, REQ_TYPE_OTA_MANIFEST; la a2, t_ota_env; li a3, 69; la a4, t_out; li a5, 64
    call    mc_ota_handle_req
    li      t0, 3; bne a0, t0, .Lt6_fail
    la      t0, t_out; lbu t0, 0(t0); bnez t0, .Lt6_fail
    la      t0, g_ui_ota_state; lw t0, 0(t0); li t1, OTA_UI_PROMPT; bne t0, t1, .Lt6_fail
    la      t0, g_ui_ota_total; lw t0, 0(t0); li t1, 128;           bne t0, t1, .Lt6_fail
    la      a0, g_ui_ota_ver;   la a1, .Ls_ota_ver; li a2, 11; call memeq; beqz a0, .Lt6_fail

    /* Prepare OTA_BEGIN in t_in */
    la      s0, t_in
    mv      a0, s0; li a1, 128; call put_u32_le
    addi    a0, s0, 4; la a1, t_ota_sha; li a2, 32; call memcpy_b
    li      t0, 64; sb t0, 36(s0); sb zero, 37(s0)

    /* 2. Before decision -> gated in PROMPT */
    la      a0, t_ota_sess; li a1, REQ_TYPE_OTA_BEGIN; la a2, t_in; li a3, 38; la a4, t_out; li a5, 64
    call    mc_ota_handle_req
    la      t0, t_out; lbu t0, 0(t0); beqz t0, .Lt6_fail
    la      t0, g_ui_ota_state; lw t0, 0(t0); li t1, OTA_UI_PROMPT; bne t0, t1, .Lt6_fail

    /* 3. REJECT -> resets to IDLE */
    la      t0, g_ui_ota_decision; li t1, OTA_DECISION_REJECT; sw t1, 0(t0)
    la      a0, t_ota_sess; li a1, REQ_TYPE_OTA_BEGIN; la a2, t_in; li a3, 38; la a4, t_out; li a5, 64
    call    mc_ota_handle_req
    la      t0, t_out; lbu t0, 0(t0); beqz t0, .Lt6_fail
    la      t0, g_ui_ota_state;    lw t0, 0(t0); bnez t0, .Lt6_fail
    la      t0, g_ui_ota_decision; lw t0, 0(t0); bnez t0, .Lt6_fail

    /* 4. Re-send MANIFEST -> ACCEPT -> RECEIVING */
    la      a0, t_ota_sess; li a1, REQ_TYPE_OTA_MANIFEST; la a2, t_ota_env; li a3, 69; la a4, t_out; li a5, 64
    call    mc_ota_handle_req
    la      t0, g_ui_ota_state; lw t0, 0(t0); li t1, OTA_UI_PROMPT; bne t0, t1, .Lt6_fail

    la      t0, g_ui_ota_decision; li t1, OTA_DECISION_ACCEPT; sw t1, 0(t0)
    la      a0, t_ota_sess; li a1, REQ_TYPE_OTA_BEGIN; la a2, t_in; li a3, 38; la a4, t_out; li a5, 64
    call    mc_ota_handle_req
    li      t0, 3; bne a0, t0, .Lt6_fail
    la      t0, t_out; lbu t0, 0(t0); bnez t0, .Lt6_fail
    la      t0, g_ui_ota_state; lw t0, 0(t0); li t1, OTA_UI_RECEIVING; bne t0, t1, .Lt6_fail

    /* 5. Send chunk 0 & chunk 1 -> g_ui_ota_done == 64 -> 128 */
    la      s0, t_in; sh zero, 0(s0)
    addi    a0, s0, 2; la a1, t_ota_img; li a2, 64; call memcpy_b
    la      a0, t_ota_sess; li a1, REQ_TYPE_OTA_DATA; la a2, t_in; li a3, 66; la a4, t_out; li a5, 64
    call    mc_ota_handle_req
    la      t0, g_ui_ota_done; lw t0, 0(t0); li t1, 64; bne t0, t1, .Lt6_fail

    la      s0, t_in; li t0, 1; sb t0, 0(s0); sb zero, 1(s0)
    addi    a0, s0, 2; la a1, t_ota_img; addi a1, a1, 64; li a2, 64; call memcpy_b
    la      a0, t_ota_sess; li a1, REQ_TYPE_OTA_DATA; la a2, t_in; li a3, 66; la a4, t_out; li a5, 64
    call    mc_ota_handle_req
    la      t0, g_ui_ota_done; lw t0, 0(t0); li t1, 128; bne t0, t1, .Lt6_fail

    /* 6. OTA_COMMIT -> READY */
    la      a0, t_ota_sess; li a1, REQ_TYPE_OTA_COMMIT; la a2, t_in; li a3, 0; la a4, t_out; li a5, 64
    call    mc_ota_handle_req
    li      t0, 1; bne a0, t0, .Lt6_fail
    la      t0, t_out; lbu t0, 0(t0); bnez t0, .Lt6_fail
    la      t0, g_ui_ota_state; lw t0, 0(t0); li t1, OTA_UI_READY; bne t0, t1, .Lt6_fail

    li      a0, 1
    j       .Lt6_done
.Lt6_fail:
    li      a0, 0
.Lt6_done:
    la      a1, .Lt6_name
    call    report_test
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret

/* ============================================================================
 * TEST 7: QA Adversarial Edge Cases (40 Channels, Scope [54,0,k]/[54,1],
 *         MCRS Scoped Flood + Illegal Arg, Unique DM Reaction TS & Zero ACK,
 *         SIGN_START=9B, REPEAT_FREQ=28B, PATH_DISC=52, ANON=57, RAW_PKT=65,
 *         GET_CONTACTS=4 Iterator)
 * ============================================================================ */
test_7_qa_adversarial_parity:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)
    sw      s2, 96(sp)

    /* 1. Channel slot 39 (40th channel): SET_CHANNEL(32) + GET_CHANNEL(31) */
    mv      a0, sp; li a1, 80; call memzero
    li      t0, CMD_SET_CHANNEL; sb t0, 0(sp)
    li      t0, 39;              sb t0, 1(sp)
    addi    a0, sp, 2;  la a1, .Ls_yo;      li a2, 4;  call memcpy_b
    addi    a0, sp, 34; la a1, .Lchan1_sec; li a2, 16; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 50; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt7_fail

    li      t0, CMD_GET_CHANNEL; sb t0, 0(sp)
    li      t0, 39;              sb t0, 1(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 2; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_CHANNEL_INFO; bne t0, t1, .Lt7_fail
    lbu     t0, 4(s1); li t1, 39;                     bne t0, t1, .Lt7_fail

    /* idx=40 -> ERR_CODE_NOT_FOUND(2); data_type=0 -> ERR_CODE_ILLEGAL_ARG(6) */
    li      t0, CMD_SEND_CHANNEL_DATA; sb t0, 0(sp)
    li      t0, 40;   sb t0, 1(sp)
    li      t0, 0xFF; sb t0, 2(sp)
    li      t0, 0x0E; sb t0, 3(sp)
    li      t0, 0xFF; sb t0, 4(sp)
    li      t0, 0x42; sb t0, 5(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 6; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_ERR;      bne t0, t1, .Lt7_fail
    lbu     t0, 4(s1); li t1, ERR_CODE_NOT_FOUND; bne t0, t1, .Lt7_fail

    li      t0, 39; sb t0, 1(sp)
    sb      zero, 3(sp); sb zero, 4(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 6; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_ERR;        bne t0, t1, .Lt7_fail
    lbu     t0, 4(s1); li t1, ERR_CODE_ILLEGAL_ARG; bne t0, t1, .Lt7_fail

    /* 2. Flood Scope [54, 0, key16] -> TC0 != 0 & TC1 == 0 */
    li      t0, CMD_SET_FLOOD_SCOPE; sb t0, 0(sp)
    sb      zero, 1(sp)
    addi    a0, sp, 2; la a1, .Lscope_key; li a2, 16; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 18; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt7_fail

    li      t0, CMD_SET_PATH_HASH_MODE; sb t0, 0(sp)
    sb      zero, 1(sp)
    li      t0, 1; sb t0, 2(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 3; call send_cmd

    li      t0, CMD_SEND_CHANNEL_DATA; sb t0, 0(sp)
    li      t0, 39;   sb t0, 1(sp)
    li      t0, 0xFF; sb t0, 2(sp)
    li      t0, 0x0E; sb t0, 3(sp)
    li      t0, 0xFF; sb t0, 4(sp)
    li      t0, 0x42; sb t0, 5(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 6; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt7_fail
    la      s0, g_comp_tx_pkt
    lbu     t0, PKT_OFF_HEADER(s0); li t1, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_TRANSPORT_FLOOD); bne t0, t1, .Lt7_fail
    lbu     t0, PKT_OFF_PATH_LEN(s0); li t1, 0x40; bne t0, t1, .Lt7_fail
    lhu     t0, PKT_OFF_TC0(s0); beqz t0, .Lt7_fail
    lhu     t0, PKT_OFF_TC1(s0); bnez t0, .Lt7_fail

    /* 3. MCRS SUB_SEND_PEER_DATA (0x70 0x01) honors active flood scope + hash mode */
    la      a0, t_node_a; la a1, t_node_b; li a2, MC_ADV_TYPE_CHAT; li a3, OUT_PATH_UNKNOWN; call add_contact_cmd

    li      t0, MCRS_OPCODE;             sb t0, 0(sp)
    li      t0, MCRS_SUB_SEND_PEER_DATA; sb t0, 1(sp)
    sb      zero, 2(sp)
    addi    a0, sp, 3; li a1, 0x13572468; call put_u32_le
    addi    a0, sp, 7; la a1, t_node_b; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 6; call memcpy_b
    li      t0, 0xEF; sb t0, 13(sp)
    li      t0, 0xBE; sb t0, 14(sp)
    li      t0, 'O';  sb t0, 15(sp)
    li      t0, 'K';  sb t0, 16(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 17; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, MCRS_OPCODE; bne t0, t1, .Lt7_fail
    la      s0, g_comp_tx_pkt
    lbu     t0, PKT_OFF_HEADER(s0); li t1, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_TRANSPORT_FLOOD); bne t0, t1, .Lt7_fail
    lbu     t0, PKT_OFF_PATH_LEN(s0); li t1, 0x40; bne t0, t1, .Lt7_fail
    lhu     t0, PKT_OFF_TC0(s0); beqz t0, .Lt7_fail
    lhu     t0, PKT_OFF_TC1(s0); bnez t0, .Lt7_fail

    /* app_id == 0 -> ERR_CODE_ILLEGAL_ARG(6) */
    sb      zero, 13(sp); sb zero, 14(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 17; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_ERR;        bne t0, t1, .Lt7_fail
    lbu     t0, 4(s1); li t1, ERR_CODE_ILLEGAL_ARG; bne t0, t1, .Lt7_fail

    /* [54, 1] explicit unscoped + [61, 0, 0] */
    li      t0, CMD_SET_FLOOD_SCOPE; sb t0, 0(sp)
    li      t0, 1;                   sb t0, 1(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 2; call send_cmd
    li      t0, CMD_SET_PATH_HASH_MODE; sb t0, 0(sp)
    sb      zero, 1(sp); sb zero, 2(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 3; call send_cmd

    li      t0, CMD_SEND_CHANNEL_DATA; sb t0, 0(sp)
    li      t0, 39;   sb t0, 1(sp)
    li      t0, 0xFF; sb t0, 2(sp)
    li      t0, 0x0E; sb t0, 3(sp)
    li      t0, 0xFF; sb t0, 4(sp)
    li      t0, 0x42; sb t0, 5(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 6; call send_cmd
    la      s0, g_comp_tx_pkt
    lbu     t0, PKT_OFF_HEADER(s0); li t1, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_FLOOD); bne t0, t1, .Lt7_fail
    lhu     t0, PKT_OFF_TC0(s0); bnez t0, .Lt7_fail

    /* 4. Two back-to-back DM reactions w/ same input ts4 -> ack_tag == 0 & distinct hashes! */
    li      t0, CMD_SEND_TXT_MSG;     sb t0, 0(sp)
    li      t0, MC_TXT_TYPE_CLI_DATA; sb t0, 1(sp)
    sb      zero, 2(sp)
    addi    a0, sp, 3; li a1, 1735689610; call put_u32_le
    addi    a0, sp, 7; la a1, t_node_a; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 6; call memcpy_b
    addi    a0, sp, 13; la a1, .Ldm_react; li a2, 3; call memcpy_b
    la      a0, t_node_b; mv a1, sp; li a2, 16; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt7_fail
    addi    a0, s1, 5; call get_u32_le; bnez a0, .Lt7_fail
    la      a0, g_comp_tx_pkt; la a1, t_hash; call mc_packet_hash

    la      a0, t_node_b; mv a1, sp; li a2, 16; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt7_fail
    addi    a0, s1, 5; call get_u32_le; bnez a0, .Lt7_fail
    la      a0, g_comp_tx_pkt; la a1, t_ota_sha; call mc_packet_hash
    la      a0, t_hash; la a1, t_ota_sha; li a2, 8; call memeq
    bnez    a0, .Lt7_fail

    /* Invalid txt_type=2 -> ERR_CODE_UNSUPPORTED_CMD(1) */
    li      t0, 2; sb t0, 1(sp)
    la      a0, t_node_b; mv a1, sp; li a2, 16; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_ERR;            bne t0, t1, .Lt7_fail
    lbu     t0, 4(s1); li t1, ERR_CODE_UNSUPPORTED_CMD; bne t0, t1, .Lt7_fail

    /* 5. SIGN_START(33)=9B, REPEAT_FREQ(60)=28B, PATH_DISC(52), ANON(57), RAW_PKT(65), GET_CONTACTS(4) */
    li      t0, CMD_SIGN_START; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 1; call send_cmd
    li      t0, 9; bne a0, t0, .Lt7_fail
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_SIGN_START; bne t0, t1, .Lt7_fail
    lbu     t0, 4(s1); bnez t0, .Lt7_fail

    li      t0, CMD_GET_ALLOWED_REPEAT_FREQ; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 1; call send_cmd
    li      t0, 28; bne a0, t0, .Lt7_fail
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_ALLOWED_REPEAT_FREQ; bne t0, t1, .Lt7_fail

    mv      a0, sp; li a1, 40; call memzero
    li      t0, CMD_SEND_PATH_DISCOVERY_REQ; sb t0, 0(sp)
    li      t0, 0xEE; sb t0, 2(sp); sb t0, 3(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 34; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_ERR;      bne t0, t1, .Lt7_fail
    lbu     t0, 4(s1); li t1, ERR_CODE_NOT_FOUND; bne t0, t1, .Lt7_fail

    addi    a0, sp, 2; la a1, t_node_r; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 32; call memcpy_b
    la      a0, t_node_a; mv a1, sp; li a2, 34; call send_cmd
    la      s1, t_out
    lbu     t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt7_fail
    lbu     t0, 4(s1); li t1, 1;              bne t0, t1, .Lt7_fail

    li      t0, CMD_SEND_ANON_REQ; sb t0, 0(sp)
    addi    a0, sp, 1; la a1, t_node_r; addi a1, a1, NODE_OFF_PUB_KEY; li a2, 32; call memcpy_b
    li      t0, 0x01; sb t0, 33(sp)
    li      t0, 0x02; sb t0, 34(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 35; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_SENT; bne t0, t1, .Lt7_fail

    li      t0, CMD_SEND_RAW_PACKET; sb t0, 0(sp)
    sb      zero, 1(sp)
    li      t0, 0x39; sb t0, 2(sp)
    sb      zero, 3(sp)
    li      t0, 'Z';  sb t0, 4(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 5; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); bnez t0, .Lt7_fail
    la      s0, g_comp_tx_pkt; lbu t0, PKT_OFF_HEADER(s0); li t1, 0x39; bne t0, t1, .Lt7_fail

    li      t0, CMD_GET_CONTACTS; sb t0, 0(sp)
    la      a0, t_node_a; mv a1, sp; li a2, 1; call send_cmd
    la      s1, t_out; lbu t0, 3(s1); li t1, RESP_CODE_CONTACTS_START; bne t0, t1, .Lt7_fail

    li      s2, 0
1:  la      a0, t_out
    call    mc_companion_poll_iter_frame
    beqz    a0, .Lt7_fail
    la      s1, t_out; lbu t0, 3(s1)
    li      t1, RESP_CODE_END_OF_CONTACTS; beq t0, t1, 2f
    li      t1, RESP_CODE_CONTACT;         bne t0, t1, .Lt7_fail
    addi    s2, s2, 1
    li      t1, 64; bltu s2, t1, 1b
    j       .Lt7_fail
2:  li      t1, 2; bltu s2, t1, .Lt7_fail

    li      a0, 1
    j       .Lt7_done
.Lt7_fail:
    li      a0, 0
.Lt7_done:
    la      a1, .Lt7_name
    call    report_test
    lw      s2, 96(sp)
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret

/* ============================================================================
 * Entry Point `_start`
 * ============================================================================ */
    .globl _start
    .type _start, @function
_start:
    la      a0, .Ls_banner
    call    sys_write_str

    call    test_1_channel_reactions
    call    test_2_direct_reactions_and_ui_ring
    call    test_3_mcrs_peer_data
    call    test_4_companion_v14_cmds
    call    test_5_repeater_air_and_pushes
    call    test_6_ota_ui_prompt_and_progress
    call    test_7_qa_adversarial_parity

    la      t0, t_failures
    lw      s0, 0(t0)
    bnez    s0, 1f
    la      a0, .Ls_all_ok
    call    sys_write_str
    li      a0, 0
    j       sys_exit
1:  la      a0, .Ls_any_fail
    call    sys_write_str
    mv      a0, s0
    j       sys_exit
