/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Companion v14 + MCRS v3 + Reactions + OTA
 * Runs live under `qemu-xtensa-static -cpu dc232b` (Windowed ABI, SYS_write=13,
 * SYS_exit=118). Verifies full parity across:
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

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .bss
    .align 16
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

    .section .rodata
    .align 4
.Ls_banner:     .asciz "=== MeshCore Xtensa Protocol Parity Suite ===\n"
.Ls_pass:       .asciz "[PASS] "
.Ls_fail:       .asciz "[FAIL] "
.Ls_nl:         .asciz "\n"
.Ls_all_ok:     .asciz "=== ALL XTENSA PROTOCOL PARITY TESTS PASSED ===\n"
.Ls_any_fail:   .asciz "=== SOME XTENSA PARITY TESTS FAILED ===\n"

.Lt1_name:      .asciz "channel_reactions_flood_and_direct_tx_rx"
.Lt2_name:      .asciz "direct_reactions_vs_human_chat_and_ui_ring"
.Lt3_name:      .asciz "mcrs_peer_data_0x70_0xe0_roundtrip"
.Lt4_name:      .asciz "companion_v14_commands_sign_contacts_cli"
.Lt5_name:      .asciz "repeater_air_login_status_telem_disc_ctrl_trace_raw"
.Lt6_name:      .asciz "ota_ui_prompt_accept_reject_and_progress"
.Lt7_name:      .asciz "qa_adversarial_v14_scope_unique_ts_40ch_mcrs"

    .align 4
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
.Ls_dev_ch:     .asciz "#dev"
.Ls_pass_adm:   .asciz "secret"
.Ls_sign_msg:   .ascii "MeshCoreASM"
.Ls_cli_in:     .ascii "01|ver"
.Ls_cli_exp:    .ascii "01|v1.18.0-asm"
.Ls_ota_ver:    .asciz "v2.0.0-ota"

    .align 4
.Lota_vt_esp:
    .word mock_ota_cap
    .word mock_ota_erase
    .word mock_ota_write
    .word mock_ota_read
    .word mock_ota_activate
    .word 0
    .word 0
    .word 0                         /* format_type = 0 (ESP32) */
    .word OTA_ESP_CHIP_ESP32S3      /* 0x0009 */
    .word 0
    .word 0

    .text
    .align 4

/* --- Syscall & Helpers --- */
    .type sys_write_str, @function
sys_write_str:
    entry   sp, 32
    mov     a3, a2
    movi    a4, 0
1:  add     a8, a3, a4
    l8ui    a8, a8, 0
    beqz    a8, 2f
    addi    a4, a4, 1
    j       1b
2:  movi    a6, 1
    movi    a2, 13
    syscall
    retw.n

    .align 4
    .type report_test, @function
report_test:
    entry   sp, 32
    mov     a4, a2
    mov     a5, a3
    beqz    a4, 1f
    movi    a10, .Ls_pass
    call8   sys_write_str
    j       2f
1:  movi    a8, t_failures
    l32i    a9, a8, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
    movi    a10, .Ls_fail
    call8   sys_write_str
2:  mov     a10, a5
    call8   sys_write_str
    movi    a10, .Ls_nl
    call8   sys_write_str
    retw.n

    .align 4
    .type memeq, @function
memeq:
    entry   sp, 16
    movi    a5, 0
1:  bgeu    a5, a4, 2f
    add     a8, a2, a5; l8ui a8, a8, 0
    add     a9, a3, a5; l8ui a9, a9, 0
    bne     a8, a9, 3f
    addi    a5, a5, 1
    j       1b
2:  movi    a2, 1
    retw.n
3:  movi    a2, 0
    retw.n

    .align 4
    .type memzero, @function
memzero:
    entry   sp, 16
    movi    a8, 0
1:  beqz    a3, 2f
    s8i     a8, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, -1
    j       1b
2:  retw.n

    .align 4
    .type memcpy_b, @function
memcpy_b:
    entry   sp, 16
1:  beqz    a4, 2f
    l8ui    a8, a3, 0
    s8i     a8, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       1b
2:  retw.n

    .align 4
    .type get_u32_le, @function
get_u32_le:
    entry   sp, 16
    l8ui    a3, a2, 0
    l8ui    a4, a2, 1; slli a4, a4, 8;  or a3, a3, a4
    l8ui    a4, a2, 2; slli a4, a4, 16; or a3, a3, a4
    l8ui    a4, a2, 3; slli a4, a4, 24; or a2, a3, a4
    retw.n

    .align 4
    .type put_u32_le, @function
put_u32_le:
    entry   sp, 16
    s8i     a3, a2, 0
    extui   a8, a3, 8, 8;  s8i a8, a2, 1
    extui   a8, a3, 16, 8; s8i a8, a2, 2
    extui   a8, a3, 24, 8; s8i a8, a2, 3
    retw.n

/* send_cmd(a2=node, a3=pay_ptr, a4=pay_len) -> a2=out_len (t_out) */
    .align 4
    .type send_cmd, @function
send_cmd:
    entry   sp, 32
    movi    a5, t_in
    movi    a8, COMP_FRAME_IN; s8i a8, a5, 0
    s8i     a4, a5, 1
    extui   a8, a4, 8, 8;      s8i a8, a5, 2
    addi    a10, a5, 3
    mov     a11, a3
    mov     a12, a4
    call8   memcpy_b
    mov     a10, a2
    mov     a11, a5
    addi    a12, a4, 3
    movi    a13, t_out
    movi    a14, 300
    call8   mc_companion_handle_frame
    mov     a2, a10
    retw.n

/* init_node(a2=node, a3=seed32, a4=name_cstr, a5=role) */
    .align 4
    .type init_node, @function
init_node:
    entry   sp, 32
    mov     a10, a2
    movi    a11, NODE_STRUCT_SIZE
    call8   memzero
    mov     a10, a3
    addi    a11, a2, NODE_OFF_PRV_KEY
    addi    a12, a2, NODE_OFF_PUB_KEY
    call8   mc_ed25519_from_seed
    addi    a6, a2, NODE_OFF_NAME
    mov     a7, a4
1:  l8ui    a8, a7, 0
    s8i     a8, a6, 0
    addi    a6, a6, 1
    addi    a7, a7, 1
    bnez    a8, 1b
    s8i     a5, a2, NODE_OFF_ROLE
    movi    a8, 8;          s8i  a8, a2, NODE_OFF_MAX_HOPS
    movi    a8, 3850;       s16i a8, a2, NODE_OFF_BATT_MV
    movi    a8, 1735689600; s32i a8, a2, NODE_OFF_RTC_SEC
    movi    a8, 5000;       s32i a8, a2, NODE_OFF_UPTIME_MS
    movi    a8, 869618000;  s32i a8, a2, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)
    movi    a8, 62500;      s32i a8, a2, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)
    movi    a8, 8;          s8i  a8, a2, (NODE_OFF_RADIO + RCFG_OFF_SF)
    movi    a8, 5;          s8i  a8, a2, (NODE_OFF_RADIO + RCFG_OFF_CR)
    movi    a8, 22;         s8i  a8, a2, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)
    retw.n

/* add_contact_cmd(a2=node, a3=peer_node, a4=type, a5=out_path_len) */
    .align 4
    .type add_contact_cmd, @function
add_contact_cmd:
    entry   sp, 192
    mov     a10, sp
    movi    a11, 148
    call8   memzero
    movi    a8, CMD_ADD_UPDATE_CONTACT; s8i a8, sp, 0
    addi    a10, sp, 1
    addi    a11, a3, NODE_OFF_PUB_KEY
    movi    a12, 32
    call8   memcpy_b
    s8i     a4, sp, 33
    movi    a8, 0; s8i a8, sp, 34
    s8i     a5, sp, 35
    addi    a10, sp, 100
    addi    a11, a3, NODE_OFF_NAME
    movi    a12, 16
    call8   memcpy_b
    movi    a8, 132; add a10, sp, a8; movi a11, 100; call8 put_u32_le
    movi    a8, 144; add a10, sp, a8; movi a11, 100; call8 put_u32_le
    mov     a10, a2
    mov     a11, sp
    movi    a12, 148
    call8   send_cmd
    retw.n

/* --- Mock ESP32-S3 OTA Callbacks --- */
    .align 4
    .type mock_ota_cap, @function
mock_ota_cap:
    entry   sp, 16
    movi    a2, 16384
    retw.n

    .align 4
    .type mock_ota_erase, @function
mock_ota_erase:
    entry   sp, 16
    add     a8, a2, a3
    movi    a9, 0xFF
1:  beqz    a4, 2f
    s8i     a9, a8, 0
    addi    a8, a8, 1
    addi    a4, a4, -1
    j       1b
2:  movi    a2, 1
    retw.n

    .align 4
    .type mock_ota_write, @function
mock_ota_write:
    entry   sp, 32
    add     a10, a2, a3
    mov     a11, a4
    mov     a12, a5
    call8   memcpy_b
    movi    a2, 1
    retw.n

    .align 4
    .type mock_ota_read, @function
mock_ota_read:
    entry   sp, 32
    add     a11, a2, a3
    mov     a10, a4
    mov     a12, a5
    call8   memcpy_b
    movi    a2, 1
    retw.n

    .align 4
    .type mock_ota_activate, @function
mock_ota_activate:
    entry   sp, 16
    movi    a2, OTA_ERR_OK
    retw.n

/* ============================================================================
 * TEST 1: Channel Reactions (Flood + Scope + HashMode, Direct Path, Self-Seen,
 *         GRP_DATA 0x06 RX -> 0x83 -> CMD_SYNC_NEXT_MESSAGE -> RESP 27)
 * ============================================================================ */
    .align 4
    .type test_1_channel_reactions, @function
test_1_channel_reactions:
    entry   sp, 128

    movi    a10, t_node_a; movi a11, .Lseed_a; movi a12, .Ls_bob;   movi a13, MC_ADV_TYPE_CHAT; call8 init_node
    movi    a10, t_node_b; movi a11, .Lseed_b; movi a12, .Ls_alice; movi a13, MC_ADV_TYPE_CHAT; call8 init_node

    /* Negotiate v14 */
    movi    a8, CMD_DEVICE_QUERY; s8i a8, sp, 0
    movi    a8, 14;               s8i a8, sp, 1
    movi    a10, t_node_a; mov a11, sp; movi a12, 2; call8 send_cmd
    movi    a8, 10; bltu a10, a8, .Lt1_fail
    movi    a8, t_out; l8ui a8, a8, 3; movi a9, RESP_CODE_DEVICE_INFO; bne a8, a9, .Lt1_fail

    /* CMD_SET_CHANNEL (32) idx=1 "#dev" (50B) */
    mov     a10, sp; movi a11, 70; call8 memzero
    movi    a8, CMD_SET_CHANNEL; s8i a8, sp, 0
    movi    a8, 1;   s8i a8, sp, 1
    movi    a8, '#'; s8i a8, sp, 2
    movi    a8, 'd'; s8i a8, sp, 3
    movi    a8, 'e'; s8i a8, sp, 4
    movi    a8, 'v'; s8i a8, sp, 5
    addi    a10, sp, 34; movi a11, .Lchan1_sec; movi a12, 16; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 50; call8 send_cmd
    movi    a8, t_out; l8ui a8, a8, 3; bnez a8, .Lt1_fail

    /* CMD_GET_CHANNEL (31) idx=1 -> 53B, code 18 */
    movi    a8, CMD_GET_CHANNEL; s8i a8, sp, 0
    movi    a8, 1;               s8i a8, sp, 1
    movi    a10, t_node_a; mov a11, sp; movi a12, 2; call8 send_cmd
    movi    a8, 53; bne a10, a8, .Lt1_fail
    movi    a8, t_out; l8ui a8, a8, 3; movi a9, RESP_CODE_CHANNEL_INFO; bne a8, a9, .Lt1_fail

    /* CMD_SET_FLOOD_SCOPE (54) & CMD_SET_PATH_HASH_MODE (61) */
    movi    a8, CMD_SET_FLOOD_SCOPE; s8i a8, sp, 0
    movi    a8, 0;                   s8i a8, sp, 1
    addi    a10, sp, 2; movi a11, .Lscope_key; movi a12, 16; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 18; call8 send_cmd
    movi    a8, t_out; l8ui a8, a8, 3; bnez a8, .Lt1_fail

    movi    a8, CMD_SET_PATH_HASH_MODE; s8i a8, sp, 0
    movi    a8, 0; s8i a8, sp, 1
    movi    a8, 1; s8i a8, sp, 2
    movi    a10, t_node_a; mov a11, sp; movi a12, 3; call8 send_cmd
    movi    a8, t_out; l8ui a8, a8, 3; bnez a8, .Lt1_fail

    /* CMD_SEND_CHANNEL_DATA (62) Flood (0xFF) */
    movi    a8, CMD_SEND_CHANNEL_DATA; s8i a8, sp, 0
    movi    a8, 1;                s8i a8, sp, 1
    movi    a8, OUT_PATH_UNKNOWN; s8i a8, sp, 2
    movi    a8, 0x0E;             s8i a8, sp, 3
    movi    a8, 0xFF;             s8i a8, sp, 4
    addi    a10, sp, 5; movi a11, .Lreact_pay; movi a12, 5; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 10; call8 send_cmd
    movi    a8, t_out; l8ui a8, a8, 3; bnez a8, .Lt1_fail

    movi    a4, g_comp_tx_pkt
    l8ui    a8, a4, PKT_OFF_HEADER; movi a9, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_TRANSPORT_FLOOD); bne a8, a9, .Lt1_fail
    l8ui    a8, a4, PKT_OFF_PATH_LEN; movi a9, 0x40; bne a8, a9, .Lt1_fail
    l16ui   a8, a4, PKT_OFF_TC0; l16ui a9, a4, PKT_OFF_TC1; or a8, a8, a9; beqz a8, .Lt1_fail
    movi    a8, t_node_a; l16ui a8, a8, NODE_OFF_FLAGS; movi a9, NODE_FLAG_TX_PENDING; and a8, a8, a9; beqz a8, .Lt1_fail

    mov     a10, a4; movi a11, t_hash; call8 mc_packet_hash
    movi    a8, t_node_a; movi a9, NODE_OFF_SEEN; add a10, a8, a9; movi a11, t_hash
    call8   mc_seen_check_add
    movi    a8, 1; bne a10, a8, .Lt1_fail

    movi    a8, 28; s8i a8, a4, PKT_OFF_SNR
    movi    a8, 75; s8i a8, a4, PKT_OFF_RSSI
    movi    a10, t_node_b; mov a11, a4; movi a12, t_push; movi a13, t_pkt2
    call8   mc_companion_rx_packet
    movi    a8, 4; bne a10, a8, .Lt1_fail
    movi    a8, t_push; l8ui a8, a8, 3; movi a9, PUSH_CODE_MSG_WAITING; bne a8, a9, .Lt1_fail
    movi    a8, g_ui_msg_count; l32i a8, a8, 0; bnez a8, .Lt1_fail

    movi    a8, CMD_SYNC_NEXT_MESSAGE; s8i a8, sp, 0
    movi    a10, t_node_b; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a8, 17; bne a10, a8, .Lt1_fail
    movi    a5, t_out
    l8ui    a8, a5, 3;  movi a9, RESP_CODE_CHANNEL_DATA_RECV; bne a8, a9, .Lt1_fail
    l8ui    a8, a5, 5;  bnez a8, .Lt1_fail
    l8ui    a8, a5, 6;  bnez a8, .Lt1_fail
    l8ui    a8, a5, 7;  movi a9, 1;    bne a8, a9, .Lt1_fail
    l8ui    a8, a5, 8;  movi a9, 0x40; bne a8, a9, .Lt1_fail
    l8ui    a8, a5, 9;  movi a9, 0x0E; bne a8, a9, .Lt1_fail
    l8ui    a8, a5, 10; movi a9, 0xFF; bne a8, a9, .Lt1_fail
    l8ui    a8, a5, 11; movi a9, 5;    bne a8, a9, .Lt1_fail
    addi    a10, a5, 12; movi a11, .Lreact_pay; movi a12, 5; call8 memeq
    beqz    a10, .Lt1_fail

    /* Reset scope & hash mode */
    movi    a8, CMD_SET_FLOOD_SCOPE; s8i a8, sp, 0; movi a8, 0; s8i a8, sp, 1
    movi    a10, t_node_a; mov a11, sp; movi a12, 2; call8 send_cmd
    movi    a8, CMD_SET_PATH_HASH_MODE; s8i a8, sp, 0; movi a8, 0; s8i a8, sp, 1; s8i a8, sp, 2
    movi    a10, t_node_a; mov a11, sp; movi a12, 3; call8 send_cmd

    /* CMD_SEND_CHANNEL_DATA (62) Direct [0xAA, 0xBB] */
    movi    a8, CMD_SEND_CHANNEL_DATA; s8i a8, sp, 0
    movi    a8, 1;    s8i a8, sp, 1
    movi    a8, 2;    s8i a8, sp, 2
    movi    a8, 0xAA; s8i a8, sp, 3
    movi    a8, 0xBB; s8i a8, sp, 4
    movi    a8, 0x0E; s8i a8, sp, 5
    movi    a8, 0xFF; s8i a8, sp, 6
    addi    a10, sp, 7; movi a11, .Lreact_pay; movi a12, 5; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 12; call8 send_cmd
    movi    a8, t_out; l8ui a8, a8, 3; bnez a8, .Lt1_fail

    movi    a4, g_comp_tx_pkt
    l8ui    a8, a4, PKT_OFF_HEADER; movi a9, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_DIRECT); bne a8, a9, .Lt1_fail
    l8ui    a8, a4, PKT_OFF_PATH_LEN; movi a9, 2;    bne a8, a9, .Lt1_fail
    l8ui    a8, a4, (PKT_OFF_PATH+0); movi a9, 0xAA; bne a8, a9, .Lt1_fail
    l8ui    a8, a4, (PKT_OFF_PATH+1); movi a9, 0xBB; bne a8, a9, .Lt1_fail

    movi    a10, t_node_b; mov a11, a4; movi a12, t_push; movi a13, t_pkt2
    call8   mc_companion_rx_packet
    movi    a8, 4; bne a10, a8, .Lt1_fail
    movi    a8, CMD_SYNC_NEXT_MESSAGE; s8i a8, sp, 0
    movi    a10, t_node_b; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_CHANNEL_DATA_RECV; bne a8, a9, .Lt1_fail
    l8ui    a8, a5, 8; movi a9, OUT_PATH_UNKNOWN;            bne a8, a9, .Lt1_fail

    movi    a10, 1
    j       .Lt1_done
.Lt1_fail:
    movi    a10, 0
.Lt1_done:
    movi    a11, .Lt1_name
    call8   report_test
    retw.n

/* ============================================================================
 * TEST 2: Direct Reactions vs Human Chat, UI Message Ring, and Return Path+ACK
 * ============================================================================ */
    .align 4
    .type test_2_direct_reactions_and_ui_ring, @function
test_2_direct_reactions_and_ui_ring:
    entry   sp, 128

    movi    a10, t_node_a; movi a11, t_node_b; movi a12, MC_ADV_TYPE_CHAT; movi a13, OUT_PATH_UNKNOWN; call8 add_contact_cmd
    movi    a10, t_node_b; movi a11, t_node_a; movi a12, MC_ADV_TYPE_CHAT; movi a13, OUT_PATH_UNKNOWN; call8 add_contact_cmd

    /* 1. Direct Reaction (CLI_DATA=1) Alice -> Bob */
    movi    a8, CMD_SEND_TXT_MSG;     s8i a8, sp, 0
    movi    a8, MC_TXT_TYPE_CLI_DATA; s8i a8, sp, 1
    movi    a8, 0;                    s8i a8, sp, 2
    addi    a10, sp, 3; movi a11, 1735689610; call8 put_u32_le
    addi    a10, sp, 7; movi a11, t_node_a; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 6; call8 memcpy_b
    addi    a10, sp, 13; movi a11, .Ldm_react; movi a12, 3; call8 memcpy_b
    movi    a10, t_node_b; mov a11, sp; movi a12, 16; call8 send_cmd
    movi    a8, 13; bne a10, a8, .Lt2_fail
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt2_fail
    l8ui    a8, a5, 4; movi a9, 1;              bne a8, a9, .Lt2_fail

    movi    a10, t_pkt1; movi a11, g_comp_tx_pkt; movi a12, PKT_STRUCT_SIZE; call8 memcpy_b
    movi    a10, t_pkt2; movi a11, PKT_STRUCT_SIZE; call8 memzero
    movi    a10, t_node_a; movi a11, t_pkt1; movi a12, t_push; movi a13, t_pkt2
    call8   mc_companion_rx_packet
    movi    a8, 4; bne a10, a8, .Lt2_fail
    movi    a8, t_pkt2; l16ui a8, a8, PKT_OFF_PAYLOAD_LEN; bnez a8, .Lt2_fail
    movi    a8, g_ui_msg_count; l32i a8, a8, 0; bnez a8, .Lt2_fail

    movi    a8, CMD_SYNC_NEXT_MESSAGE; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a8, 22; bne a10, a8, .Lt2_fail
    movi    a5, t_out
    l8ui    a8, a5, 3;  movi a9, RESP_CODE_CONTACT_MSG_V3; bne a8, a9, .Lt2_fail
    l8ui    a8, a5, 14; movi a9, MC_TXT_TYPE_CLI_DATA;     bne a8, a9, .Lt2_fail

    /* 2. Human DM ("Privet!") over 2-hop flood [0x11, 0x22] */
    movi    a8, CMD_SEND_TXT_MSG;  s8i a8, sp, 0
    movi    a8, MC_TXT_TYPE_PLAIN; s8i a8, sp, 1
    movi    a8, 0;                 s8i a8, sp, 2
    addi    a10, sp, 3; movi a11, 1735689620; call8 put_u32_le
    addi    a10, sp, 7; movi a11, t_node_a; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 6; call8 memcpy_b
    addi    a10, sp, 13; movi a11, .Ldm_human; movi a12, 7; call8 memcpy_b
    movi    a10, t_node_b; mov a11, sp; movi a12, 20; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt2_fail
    addi    a10, a5, 5; call8 get_u32_le
    mov     a6, a10                 /* a6 = expected 4B ACK tag */

    movi    a10, t_pkt1; movi a11, g_comp_tx_pkt; movi a12, PKT_STRUCT_SIZE; call8 memcpy_b
    movi    a4, t_pkt1
    movi    a8, 2;    s8i a8, a4, PKT_OFF_PATH_LEN
    movi    a8, 0x11; s8i a8, a4, (PKT_OFF_PATH+0)
    movi    a8, 0x22; s8i a8, a4, (PKT_OFF_PATH+1)

    movi    a10, t_pkt2; movi a11, PKT_STRUCT_SIZE; call8 memzero
    movi    a10, t_node_a; mov a11, a4; movi a12, t_push; movi a13, t_pkt2
    call8   mc_companion_rx_packet
    movi    a8, 4; bne a10, a8, .Lt2_fail

    movi    a8, g_ui_msg_count; l32i a8, a8, 0; movi a9, 1; bne a8, a9, .Lt2_fail
    movi    a10, g_ui_msg_ring; addi a10, a10, 4;  movi a11, .Ls_alice; movi a12, 6; call8 memeq; beqz a10, .Lt2_fail
    movi    a10, g_ui_msg_ring; addi a10, a10, 36; movi a11, .Ldm_human; movi a12, 8; call8 memeq; beqz a10, .Lt2_fail
    movi    a10, g_last_msg_from; movi a11, .Ls_alice;  movi a12, 6; call8 memeq; beqz a10, .Lt2_fail
    movi    a10, g_last_msg_text; movi a11, .Ldm_human; movi a12, 8; call8 memeq; beqz a10, .Lt2_fail

    movi    a4, t_pkt2; l16ui a8, a4, PKT_OFF_PAYLOAD_LEN; beqz a8, .Lt2_fail
    l8ui    a8, a4, PKT_OFF_HEADER; extui a8, a8, 2, 4; movi a9, MC_PT_PATH; bne a8, a9, .Lt2_fail

    movi    a8, CMD_SYNC_NEXT_MESSAGE; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 1; call8 send_cmd

    /* Deliver return PATH+ACK to Alice -> 0x82 + learned path */
    movi    a10, t_node_b; movi a11, t_pkt2; movi a12, t_push; movi a13, t_pkt3
    call8   mc_companion_rx_packet
    movi    a8, 12; bne a10, a8, .Lt2_fail
    movi    a5, t_push
    l8ui    a8, a5, 3; movi a9, PUSH_CODE_SEND_CONFIRMED; bne a8, a9, .Lt2_fail
    addi    a10, a5, 4; call8 get_u32_le; bne a10, a6, .Lt2_fail

    /* Next Direct Reaction uses learned direct path [0x11, 0x22] (sent_flag == 0) */
    movi    a8, CMD_SEND_TXT_MSG;     s8i a8, sp, 0
    movi    a8, MC_TXT_TYPE_CLI_DATA; s8i a8, sp, 1
    movi    a8, 0;                    s8i a8, sp, 2
    addi    a10, sp, 3; movi a11, 1735689630; call8 put_u32_le
    addi    a10, sp, 7; movi a11, t_node_a; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 6; call8 memcpy_b
    addi    a10, sp, 13; movi a11, .Ldm_react; movi a12, 3; call8 memcpy_b
    movi    a10, t_node_b; mov a11, sp; movi a12, 16; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt2_fail
    l8ui    a8, a5, 4; bnez a8, .Lt2_fail
    movi    a4, g_comp_tx_pkt
    l8ui    a8, a4, PKT_OFF_HEADER; movi a9, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_DIRECT); bne a8, a9, .Lt2_fail
    l8ui    a8, a4, (PKT_OFF_PATH+0); movi a9, 0x11; bne a8, a9, .Lt2_fail
    l8ui    a8, a4, (PKT_OFF_PATH+1); movi a9, 0x22; bne a8, a9, .Lt2_fail

    movi    a10, t_node_a; movi a11, g_comp_tx_pkt; movi a12, t_push; movi a13, t_pkt3
    call8   mc_companion_rx_packet
    movi    a8, CMD_SYNC_NEXT_MESSAGE; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 1; call8 send_cmd

    /* 3. Human Channel Chat ("Yo!" -> "Bob: Yo!") */
    movi    a8, CMD_SEND_CHANNEL_TXT_MSG; s8i a8, sp, 0
    movi    a8, 0; s8i a8, sp, 1
    movi    a8, 1; s8i a8, sp, 2
    addi    a10, sp, 3; movi a11, 1735689640; call8 put_u32_le
    addi    a10, sp, 7; movi a11, .Lch_in_yo; movi a12, 3; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 10; call8 send_cmd
    movi    a8, t_out; l8ui a8, a8, 3; bnez a8, .Lt2_fail

    movi    a10, t_node_b; movi a11, g_comp_tx_pkt; movi a12, t_push; movi a13, t_pkt3
    call8   mc_companion_rx_packet
    movi    a8, 4; bne a10, a8, .Lt2_fail

    movi    a8, g_ui_msg_count; l32i a8, a8, 0; movi a9, 2; bne a8, a9, .Lt2_fail
    movi    a8, g_ui_msg_ring; movi a9, (UI_MSG_SLOT_STRIDE + 4); add a10, a8, a9
    movi    a11, .Ls_dev_ch; movi a12, 5; call8 memeq; beqz a10, .Lt2_fail
    movi    a8, g_ui_msg_ring; movi a9, (UI_MSG_SLOT_STRIDE + 36); add a10, a8, a9
    movi    a11, .Lch_human; movi a12, 9; call8 memeq; beqz a10, .Lt2_fail

    movi    a8, CMD_SYNC_NEXT_MESSAGE; s8i a8, sp, 0
    movi    a10, t_node_b; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_CHANNEL_MSG_V3; bne a8, a9, .Lt2_fail

    movi    a10, 1
    j       .Lt2_done
.Lt2_fail:
    movi    a10, 0
.Lt2_done:
    movi    a11, .Lt2_name
    call8   report_test
    retw.n

/* ============================================================================
 * TEST 3: MCRS v3 0x70 / 0xE0 Peer Data TX -> RX -> Auto-ACK -> Sync Roundtrip
 * ============================================================================ */
    .align 4
    .type test_3_mcrs_peer_data, @function
test_3_mcrs_peer_data:
    entry   sp, 128

    movi    a8, MCRS_OPCODE;   s8i a8, sp, 0
    movi    a8, MCRS_SUB_INFO; s8i a8, sp, 1
    movi    a10, t_node_a; mov a11, sp; movi a12, 2; call8 send_cmd
    movi    a8, 19; bltu a10, a8, .Lt3_fail
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, MCRS_OPCODE;   bne a8, a9, .Lt3_fail
    l8ui    a8, a5, 4; movi a9, MCRS_SUB_INFO; bne a8, a9, .Lt3_fail
    l8ui    a8, a5, 5; movi a9, MCRS_VERSION;  bne a8, a9, .Lt3_fail

    movi    a8, MCRS_OPCODE;             s8i a8, sp, 0
    movi    a8, MCRS_SUB_SEND_PEER_DATA; s8i a8, sp, 1
    movi    a8, 2;                       s8i a8, sp, 2
    addi    a10, sp, 3; movi a11, 0x12345678; call8 put_u32_le
    addi    a10, sp, 7; movi a11, t_node_b; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 6; call8 memcpy_b
    movi    a8, 0xEF; s8i a8, sp, 13
    movi    a8, 0xBE; s8i a8, sp, 14
    movi    a8, 'P';  s8i a8, sp, 15
    movi    a8, 'I';  s8i a8, sp, 16
    movi    a8, 'N';  s8i a8, sp, 17
    movi    a8, 'G';  s8i a8, sp, 18
    movi    a10, t_node_a; mov a11, sp; movi a12, 19; call8 send_cmd
    movi    a8, 14; bne a10, a8, .Lt3_fail
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, MCRS_OPCODE;             bne a8, a9, .Lt3_fail
    l8ui    a8, a5, 4; movi a9, MCRS_SUB_SEND_PEER_DATA; bne a8, a9, .Lt3_fail
    addi    a10, a5, 6; call8 get_u32_le
    mov     a6, a10                 /* a6 = expected 4B ACK */

    movi    a10, t_pkt1; movi a11, g_comp_tx_pkt; movi a12, PKT_STRUCT_SIZE; call8 memcpy_b
    movi    a10, t_pkt2; movi a11, PKT_STRUCT_SIZE; call8 memzero
    movi    a10, t_node_b; movi a11, t_pkt1; movi a12, t_push; movi a13, t_pkt2
    call8   mc_companion_rx_packet
    movi    a8, 5; bne a10, a8, .Lt3_fail
    movi    a5, t_push
    l8ui    a8, a5, 3; movi a9, MCRS_PUSH_OPCODE;          bne a8, a9, .Lt3_fail
    l8ui    a8, a5, 4; movi a9, MCRS_SUB_PEER_DATA_WAITING; bne a8, a9, .Lt3_fail

    movi    a8, t_pkt2; l16ui a8, a8, PKT_OFF_PAYLOAD_LEN; movi a9, 4; bne a8, a9, .Lt3_fail
    movi    a8, g_ui_msg_count; l32i a8, a8, 0; movi a9, 2; bne a8, a9, .Lt3_fail

    movi    a8, CMD_SYNC_NEXT_MESSAGE; s8i a8, sp, 0
    movi    a10, t_node_b; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_NO_MORE_MSGS; bne a8, a9, .Lt3_fail

    movi    a8, MCRS_OPCODE;             s8i a8, sp, 0
    movi    a8, MCRS_SUB_SYNC_PEER_DATA; s8i a8, sp, 1
    movi    a10, t_node_b; mov a11, sp; movi a12, 2; call8 send_cmd
    movi    a8, 24; bne a10, a8, .Lt3_fail
    movi    a5, t_out
    l8ui    a8, a5, 3;  movi a9, MCRS_OPCODE;             bne a8, a9, .Lt3_fail
    l8ui    a8, a5, 4;  movi a9, MCRS_SUB_SYNC_PEER_DATA; bne a8, a9, .Lt3_fail
    l8ui    a8, a5, 17; movi a9, 0xEF; bne a8, a9, .Lt3_fail
    l8ui    a8, a5, 18; movi a9, 0xBE; bne a8, a9, .Lt3_fail
    l8ui    a8, a5, 19; movi a9, 4;    bne a8, a9, .Lt3_fail
    l8ui    a8, a5, 20; movi a9, 'P';  bne a8, a9, .Lt3_fail
    l8ui    a8, a5, 23; movi a9, 'G';  bne a8, a9, .Lt3_fail

    movi    a10, t_node_b; mov a11, sp; movi a12, 2; call8 send_cmd
    movi    a8, 5; bne a10, a8, .Lt3_fail

    movi    a10, t_node_a; movi a11, t_pkt2; movi a12, t_push; movi a13, t_pkt3
    call8   mc_companion_rx_packet
    movi    a8, 12; bne a10, a8, .Lt3_fail
    movi    a5, t_push
    l8ui    a8, a5, 3; movi a9, PUSH_CODE_SEND_CONFIRMED; bne a8, a9, .Lt3_fail
    addi    a10, a5, 4; call8 get_u32_le; bne a10, a6, .Lt3_fail

    movi    a10, 1
    j       .Lt3_done
.Lt3_fail:
    movi    a10, 0
.Lt3_done:
    movi    a11, .Lt3_name
    call8   report_test
    retw.n

/* ============================================================================
 * TEST 4: Companion v14 Commands (ADVERT -> 0x80, GET_ADVERT_PATH=42, EXPORT=17 /
 *         REMOVE=15 / IMPORT=18 / SHARE=16, SIGN=33..35, PRIVKEY=23..24, CLI=66)
 * ============================================================================ */
    .align 4
    .type test_4_companion_v14_cmds, @function
test_4_companion_v14_cmds:
    entry   sp, 128

    movi    a10, t_node_r; movi a11, .Lseed_r; movi a12, .Ls_rptr; movi a13, MC_ADV_TYPE_REPEATER; call8 init_node

    movi    a10, t_node_r; movi a11, t_pkt1; call8 mc_advert_build_packet
    beqz    a10, .Lt4_fail
    movi    a4, t_pkt1
    movi    a8, 2;    s8i a8, a4, PKT_OFF_PATH_LEN
    movi    a8, 0x77; s8i a8, a4, (PKT_OFF_PATH+0)
    movi    a8, 0x88; s8i a8, a4, (PKT_OFF_PATH+1)

    movi    a10, t_node_a; mov a11, a4; movi a12, t_push; movi a13, t_pkt2
    call8   mc_companion_rx_packet
    movi    a8, 36; bne a10, a8, .Lt4_fail
    movi    a5, t_push; l8ui a8, a5, 3; movi a9, PUSH_CODE_ADVERT; bne a8, a9, .Lt4_fail

    movi    a8, CMD_GET_ADVERT_PATH; s8i a8, sp, 0
    movi    a8, 0;                   s8i a8, sp, 1
    addi    a10, sp, 2; movi a11, t_node_r; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 32; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 34; call8 send_cmd
    movi    a8, 11; bne a10, a8, .Lt4_fail
    movi    a5, t_out
    l8ui    a8, a5, 3;  movi a9, RESP_CODE_ADVERT_PATH; bne a8, a9, .Lt4_fail
    l8ui    a8, a5, 8;  movi a9, 2;                     bne a8, a9, .Lt4_fail
    l8ui    a8, a5, 9;  movi a9, 0x77;                  bne a8, a9, .Lt4_fail
    l8ui    a8, a5, 10; movi a9, 0x88;                  bne a8, a9, .Lt4_fail

    movi    a8, CMD_EXPORT_CONTACT; s8i a8, sp, 0
    addi    a10, sp, 1; movi a11, t_node_r; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 32; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 33; call8 send_cmd
    movi    a8, 105; bltu a10, a8, .Lt4_fail
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_EXPORT_CONTACT; bne a8, a9, .Lt4_fail
    l8ui    a8, a5, 1; l8ui a9, a5, 2; slli a9, a9, 8; or a6, a8, a9; addi a6, a6, -1
    movi    a10, t_blob; addi a11, a5, 4; mov a12, a6; call8 memcpy_b

    movi    a8, CMD_REMOVE_CONTACT; s8i a8, sp, 0
    addi    a10, sp, 1; movi a11, t_node_r; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 32; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 33; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt4_fail

    movi    a8, CMD_GET_CONTACT_BY_KEY; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 33; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_ERR;      bne a8, a9, .Lt4_fail
    l8ui    a8, a5, 4; movi a9, ERR_CODE_NOT_FOUND; bne a8, a9, .Lt4_fail

    movi    a4, t_push
    movi    a8, CMD_IMPORT_CONTACT; s8i a8, a4, 0
    addi    a10, a4, 1; movi a11, t_blob; mov a12, a6; call8 memcpy_b
    movi    a10, t_node_a; mov a11, a4; addi a12, a6, 1; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt4_fail

    movi    a8, CMD_GET_CONTACT_BY_KEY; s8i a8, sp, 0
    addi    a10, sp, 1; movi a11, t_node_r; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 32; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 33; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_CONTACT; bne a8, a9, .Lt4_fail

    movi    a8, CMD_SHARE_CONTACT; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 33; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt4_fail
    movi    a4, g_comp_tx_pkt
    l8ui    a8, a4, PKT_OFF_HEADER; movi a9, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); bne a8, a9, .Lt4_fail
    l8ui    a8, a4, PKT_OFF_PATH_LEN; bnez a8, .Lt4_fail

    /* SIGN_START (33) -> SIGN_DATA (34) -> SIGN_FINISH (35) */
    movi    a8, CMD_SIGN_START; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_SIGN_START; bne a8, a9, .Lt4_fail

    movi    a8, CMD_SIGN_DATA; s8i a8, sp, 0
    addi    a10, sp, 1; movi a11, .Ls_sign_msg; movi a12, 11; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 12; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt4_fail

    movi    a8, CMD_SIGN_FINISH; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a8, 68; bne a10, a8, .Lt4_fail
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_SIGNATURE; bne a8, a9, .Lt4_fail
    movi    a10, t_node_a; addi a10, a10, NODE_OFF_PUB_KEY
    movi    a11, .Ls_sign_msg; movi a12, 11; addi a13, a5, 4
    call8   mc_ed25519_verify
    movi    a8, 1; bne a10, a8, .Lt4_fail

    /* EXPORT_PRIVATE_KEY (23) & IMPORT_PRIVATE_KEY (24) */
    movi    a8, CMD_EXPORT_PRIVATE_KEY; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a8, 68; bne a10, a8, .Lt4_fail
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_PRIVATE_KEY; bne a8, a9, .Lt4_fail
    movi    a8, CMD_IMPORT_PRIVATE_KEY; s8i a8, sp, 0
    addi    a10, sp, 1; addi a11, a5, 4; movi a12, 64; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 65; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt4_fail

    /* CMD_RUN_CLI_COMMAND (66): "01|ver" -> [29, "01|v1.18.0-asm"] */
    movi    a8, CMD_RUN_CLI_COMMAND; s8i a8, sp, 0
    addi    a10, sp, 1; movi a11, .Ls_cli_in; movi a12, 6; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 7; call8 send_cmd
    movi    a8, 18; bltu a10, a8, .Lt4_fail
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_CLI_REPLY; bne a8, a9, .Lt4_fail
    addi    a10, a5, 4; movi a11, .Ls_cli_exp; movi a12, 14; call8 memeq; beqz a10, .Lt4_fail

    movi    a10, 1
    j       .Lt4_done
.Lt4_fail:
    movi    a10, 0
.Lt4_done:
    movi    a11, .Lt4_name
    call8   report_test
    retw.n

/* ============================================================================
 * TEST 5: Repeater Over-the-Air Login, Status, Telemetry, Control, Trace & Raw
 * ============================================================================ */
    .align 4
    .type test_5_repeater_air_and_pushes, @function
test_5_repeater_air_and_pushes:
    entry   sp, 128

    movi    a8, t_node_r; movi a9, NODE_OFF_ADMIN_PASS; add a10, a8, a9
    movi    a11, .Ls_pass_adm; movi a12, 7; call8 memcpy_b

    /* 1. CMD_SEND_LOGIN (26) -> mc_repeater_rx_admin_pkt -> 0x85 */
    movi    a8, CMD_SEND_LOGIN; s8i a8, sp, 0
    addi    a10, sp, 1; movi a11, t_node_r; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 32; call8 memcpy_b
    addi    a10, sp, 33; movi a11, .Ls_pass_adm; movi a12, 6; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 39; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt5_fail

    movi    a10, t_node_r; movi a11, g_comp_tx_pkt; movi a12, t_pkt2; movi a13, 0
    call8   mc_repeater_rx_admin_pkt
    movi    a8, 1; bne a10, a8, .Lt5_fail

    movi    a10, t_node_a; movi a11, t_pkt2; movi a12, t_push; movi a13, t_pkt3
    call8   mc_companion_rx_packet
    movi    a8, 5; bltu a10, a8, .Lt5_fail
    movi    a5, t_push; l8ui a8, a5, 3; movi a9, PUSH_CODE_LOGIN_SUCCESS; bne a8, a9, .Lt5_fail

    movi    a8, CMD_HAS_CONNECTION; s8i a8, sp, 0
    addi    a10, sp, 1; movi a11, t_node_r; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 32; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 33; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt5_fail

    /* 2. CMD_SEND_STATUS_REQ (27) -> 0x87 */
    movi    a8, CMD_SEND_STATUS_REQ; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 33; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt5_fail

    movi    a10, t_node_r; movi a11, g_comp_tx_pkt; movi a12, t_pkt2; movi a13, 0
    call8   mc_repeater_rx_admin_pkt
    movi    a8, 1; bne a10, a8, .Lt5_fail
    movi    a10, t_node_a; movi a11, t_pkt2; movi a12, t_push; movi a13, t_pkt3
    call8   mc_companion_rx_packet
    movi    a5, t_push; l8ui a8, a5, 3; movi a9, PUSH_CODE_STATUS_RESPONSE; bne a8, a9, .Lt5_fail

    /* 3. CMD_SEND_TELEMETRY_REQ (39) self & remote -> 0x8B */
    movi    a8, CMD_SEND_TELEMETRY_REQ; s8i a8, sp, 0
    movi    a8, 0; s8i a8, sp, 1; s8i a8, sp, 2; s8i a8, sp, 3
    movi    a10, t_node_a; mov a11, sp; movi a12, 4; call8 send_cmd
    movi    a8, 15; bne a10, a8, .Lt5_fail
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, PUSH_CODE_TELEMETRY_RESPONSE; bne a8, a9, .Lt5_fail

    addi    a10, sp, 4; movi a11, t_node_r; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 32; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 36; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt5_fail
    movi    a10, t_node_r; movi a11, g_comp_tx_pkt; movi a12, t_pkt2; movi a13, 0
    call8   mc_repeater_rx_admin_pkt
    movi    a8, 1; bne a10, a8, .Lt5_fail
    movi    a10, t_node_a; movi a11, t_pkt2; movi a12, t_push; movi a13, t_pkt3
    call8   mc_companion_rx_packet
    movi    a5, t_push; l8ui a8, a5, 3; movi a9, PUSH_CODE_TELEMETRY_RESPONSE; bne a8, a9, .Lt5_fail

    /* CMD_LOGOUT (29) */
    movi    a8, CMD_LOGOUT; s8i a8, sp, 0
    addi    a10, sp, 1; movi a11, t_node_r; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 32; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 33; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt5_fail
    movi    a8, CMD_HAS_CONNECTION; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 33; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_ERR; bne a8, a9, .Lt5_fail

    /* 4. CMD_SEND_CONTROL_DATA (55) 0x80 -> 0x92 -> 0x8E */
    movi    a8, CMD_SEND_CONTROL_DATA; s8i a8, sp, 0
    movi    a8, 0x80; s8i a8, sp, 1
    movi    a8, 0xFF; s8i a8, sp, 2
    addi    a10, sp, 3; movi a11, 0x44332211; call8 put_u32_le
    movi    a10, t_node_a; mov a11, sp; movi a12, 7; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt5_fail

    movi    a10, t_node_r; movi a11, g_comp_tx_pkt; movi a12, t_pkt2; movi a13, 0
    call8   mc_repeater_rx_admin_pkt
    movi    a8, 1; bne a10, a8, .Lt5_fail
    movi    a10, t_node_a; movi a11, t_pkt2; movi a12, t_push; movi a13, t_pkt3
    call8   mc_companion_rx_packet
    movi    a8, 10; bltu a10, a8, .Lt5_fail
    movi    a5, t_push; l8ui a8, a5, 3; movi a9, PUSH_CODE_CONTROL_DATA; bne a8, a9, .Lt5_fail

    /* 5. CMD_SEND_TRACE_PATH (36) -> 0x89 */
    movi    a8, CMD_SEND_TRACE_PATH; s8i a8, sp, 0
    addi    a10, sp, 1; movi a11, 0xAABBCCDD; call8 put_u32_le
    addi    a10, sp, 5; movi a11, 0x01020304; call8 put_u32_le
    movi    a8, 0;    s8i a8, sp, 9
    movi    a8, 0x55; s8i a8, sp, 10
    movi    a10, t_node_a; mov a11, sp; movi a12, 11; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt5_fail

    movi    a4, g_comp_tx_pkt
    movi    a8, 1;    s8i a8, a4, PKT_OFF_PATH_LEN
    movi    a8, 0x14; s8i a8, a4, (PKT_OFF_PATH+0)
    movi    a10, t_node_b; mov a11, a4; movi a12, t_push; movi a13, t_pkt3
    call8   mc_companion_rx_packet
    movi    a8, 10; bltu a10, a8, .Lt5_fail
    movi    a5, t_push; l8ui a8, a5, 3; movi a9, PUSH_CODE_TRACE_DATA; bne a8, a9, .Lt5_fail

    /* 6. CMD_SEND_RAW_DATA (25) -> 0x84 */
    movi    a8, CMD_SEND_RAW_DATA; s8i a8, sp, 0
    movi    a8, 0;   s8i a8, sp, 1
    movi    a8, 'R'; s8i a8, sp, 2
    movi    a8, 'A'; s8i a8, sp, 3
    movi    a8, 'W'; s8i a8, sp, 4
    movi    a8, '!'; s8i a8, sp, 5
    movi    a10, t_node_a; mov a11, sp; movi a12, 6; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt5_fail

    movi    a10, t_node_b; movi a11, g_comp_tx_pkt; movi a12, t_push; movi a13, t_pkt3
    call8   mc_companion_rx_packet
    movi    a8, 11; bne a10, a8, .Lt5_fail
    movi    a5, t_push; l8ui a8, a5, 3; movi a9, PUSH_CODE_RAW_DATA; bne a8, a9, .Lt5_fail
    l8ui    a8, a5, 7; movi a9, 'R'; bne a8, a9, .Lt5_fail

    movi    a10, 1
    j       .Lt5_done
.Lt5_fail:
    movi    a10, 0
.Lt5_done:
    movi    a11, .Lt5_name
    call8   report_test
    retw.n

/* ============================================================================
 * TEST 6: OTA UI Confirmation Prompt, Reject/Accept & Live Progress Globals
 * ============================================================================ */
    .align 4
    .type test_6_ota_ui_prompt_and_progress, @function
test_6_ota_ui_prompt_and_progress:
    entry   sp, 128

    movi    a10, t_ota_sess; movi a11, 4096; call8 memzero
    movi    a10, t_ota_img;  movi a11, 128;  call8 memzero
    movi    a10, t_ota_env;  movi a11, 128;  call8 memzero

    movi    a10, t_ota_sess; movi a11, .Lota_vt_esp; movi a12, t_ota_slot
    call8   mc_ota_init

    /* Build valid 128-byte ESP32-S3 image (chip_id = 0x0009) */
    movi    a4, t_ota_img
    movi    a8, 0xE9; s8i a8, a4, 0
    movi    a8, 1;    s8i a8, a4, 1
    movi    a8, 0x09; s8i a8, a4, 12
    movi    a8, 0;    s8i a8, a4, 13
    movi    a8, 1;    s8i a8, a4, 23
    mov     a10, a4; movi a11, 96;  addi a12, a4, 96;   call8 mc_sha256
    mov     a10, a4; movi a11, 128; movi a12, t_ota_sha; call8 mc_sha256

    /* Build 64B unsigned MCFW v1 manifest ("v2.0.0-ota") at t_ota_env[5..68] */
    movi    a5, t_ota_env
    movi    a8, 0;  s8i a8, a5, 0; s8i a8, a5, 1
    movi    a8, 64; s8i a8, a5, 2; movi a8, 0; s8i a8, a5, 3
    movi    a8, 64; s8i a8, a5, 4
    addi    a4, a5, 5
    movi    a8, 'M'; s8i a8, a4, 0
    movi    a8, 'C'; s8i a8, a4, 1
    movi    a8, 'F'; s8i a8, a4, 2
    movi    a8, 'W'; s8i a8, a4, 3
    movi    a8, 1;   s8i a8, a4, 4
    movi    a8, 1;   s8i a8, a4, 5
    movi    a8, 2;   s8i a8, a4, 6
    movi    a8, 0;   s8i a8, a4, 7
    addi    a10, a4, 8;  movi a11, 29;  call8 put_u32_le
    addi    a10, a4, 12; movi a11, 128; call8 put_u32_le
    addi    a10, a4, 16; movi a11, t_ota_sha; movi a12, 32; call8 memcpy_b
    addi    a10, a4, 48; movi a11, 1735689600; call8 put_u32_le
    movi    a8, 10;  s8i a8, a4, 52
    addi    a10, a4, 53; movi a11, .Ls_ota_ver; movi a12, 10; call8 memcpy_b
    movi    a8, 0;   s8i a8, a4, 63

    movi    a8, g_ui_ota_prompt_en; movi a9, 1; s32i a9, a8, 0
    movi    a8, g_ui_ota_decision;  movi a9, 0; s32i a9, a8, 0
    movi    a8, g_ui_ota_state;     movi a9, 0; s32i a9, a8, 0

    /* 1. MANIFEST -> PROMPT */
    movi    a10, t_ota_sess; movi a11, REQ_TYPE_OTA_MANIFEST; movi a12, t_ota_env; movi a13, 69; movi a14, t_out; movi a15, 64
    call8   mc_ota_handle_req
    movi    a8, 3; bne a10, a8, .Lt6_fail
    movi    a8, t_out; l8ui a8, a8, 0; bnez a8, .Lt6_fail
    movi    a8, g_ui_ota_state; l32i a8, a8, 0; movi a9, OTA_UI_PROMPT; bne a8, a9, .Lt6_fail
    movi    a8, g_ui_ota_total; l32i a8, a8, 0; movi a9, 128;           bne a8, a9, .Lt6_fail
    movi    a10, g_ui_ota_ver; movi a11, .Ls_ota_ver; movi a12, 11; call8 memeq; beqz a10, .Lt6_fail

    /* Prepare OTA_BEGIN in t_in */
    movi    a4, t_in
    mov     a10, a4; movi a11, 128; call8 put_u32_le
    addi    a10, a4, 4; movi a11, t_ota_sha; movi a12, 32; call8 memcpy_b
    movi    a8, 64; s8i a8, a4, 36; movi a8, 0; s8i a8, a4, 37

    /* 2. Before decision -> gated in PROMPT */
    movi    a10, t_ota_sess; movi a11, REQ_TYPE_OTA_BEGIN; movi a12, t_in; movi a13, 38; movi a14, t_out; movi a15, 64
    call8   mc_ota_handle_req
    movi    a8, t_out; l8ui a8, a8, 0; beqz a8, .Lt6_fail
    movi    a8, g_ui_ota_state; l32i a8, a8, 0; movi a9, OTA_UI_PROMPT; bne a8, a9, .Lt6_fail

    /* 3. REJECT -> resets to IDLE */
    movi    a8, g_ui_ota_decision; movi a9, OTA_DECISION_REJECT; s32i a9, a8, 0
    movi    a10, t_ota_sess; movi a11, REQ_TYPE_OTA_BEGIN; movi a12, t_in; movi a13, 38; movi a14, t_out; movi a15, 64
    call8   mc_ota_handle_req
    movi    a8, t_out; l8ui a8, a8, 0; beqz a8, .Lt6_fail
    movi    a8, g_ui_ota_state;    l32i a8, a8, 0; bnez a8, .Lt6_fail
    movi    a8, g_ui_ota_decision; l32i a8, a8, 0; bnez a8, .Lt6_fail

    /* 4. Re-send MANIFEST -> ACCEPT -> RECEIVING */
    movi    a10, t_ota_sess; movi a11, REQ_TYPE_OTA_MANIFEST; movi a12, t_ota_env; movi a13, 69; movi a14, t_out; movi a15, 64
    call8   mc_ota_handle_req
    movi    a8, g_ui_ota_state; l32i a8, a8, 0; movi a9, OTA_UI_PROMPT; bne a8, a9, .Lt6_fail

    movi    a8, g_ui_ota_decision; movi a9, OTA_DECISION_ACCEPT; s32i a9, a8, 0
    movi    a10, t_ota_sess; movi a11, REQ_TYPE_OTA_BEGIN; movi a12, t_in; movi a13, 38; movi a14, t_out; movi a15, 64
    call8   mc_ota_handle_req
    movi    a8, 3; bne a10, a8, .Lt6_fail
    movi    a8, t_out; l8ui a8, a8, 0; bnez a8, .Lt6_fail
    movi    a8, g_ui_ota_state; l32i a8, a8, 0; movi a9, OTA_UI_RECEIVING; bne a8, a9, .Lt6_fail

    /* 5. Send chunk 0 & chunk 1 -> g_ui_ota_done == 64 -> 128 */
    movi    a4, t_in; movi a8, 0; s8i a8, a4, 0; s8i a8, a4, 1
    addi    a10, a4, 2; movi a11, t_ota_img; movi a12, 64; call8 memcpy_b
    movi    a10, t_ota_sess; movi a11, REQ_TYPE_OTA_DATA; movi a12, t_in; movi a13, 66; movi a14, t_out; movi a15, 64
    call8   mc_ota_handle_req
    movi    a8, g_ui_ota_done; l32i a8, a8, 0; movi a9, 64; bne a8, a9, .Lt6_fail

    movi    a4, t_in; movi a8, 1; s8i a8, a4, 0; movi a8, 0; s8i a8, a4, 1
    addi    a10, a4, 2; movi a11, t_ota_img; addi a11, a11, 64; movi a12, 64; call8 memcpy_b
    movi    a10, t_ota_sess; movi a11, REQ_TYPE_OTA_DATA; movi a12, t_in; movi a13, 66; movi a14, t_out; movi a15, 64
    call8   mc_ota_handle_req
    movi    a8, g_ui_ota_done; l32i a8, a8, 0; movi a9, 128; bne a8, a9, .Lt6_fail

    /* 6. OTA_COMMIT -> READY */
    movi    a10, t_ota_sess; movi a11, REQ_TYPE_OTA_COMMIT; movi a12, t_in; movi a13, 0; movi a14, t_out; movi a15, 64
    call8   mc_ota_handle_req
    movi    a8, 1; bne a10, a8, .Lt6_fail
    movi    a8, t_out; l8ui a8, a8, 0; bnez a8, .Lt6_fail
    movi    a8, g_ui_ota_state; l32i a8, a8, 0; movi a9, OTA_UI_READY; bne a8, a9, .Lt6_fail

    movi    a10, 1
    j       .Lt6_done
.Lt6_fail:
    movi    a10, 0
.Lt6_done:
    movi    a11, .Lt6_name
    call8   report_test
    retw.n

/* ============================================================================
 * TEST 7: QA Adversarial Edge Cases (40 Channels, Scope [54,0,k]/[54,1],
 *         MCRS Scoped Flood + Illegal Arg, Unique DM Reaction TS & Zero ACK,
 *         SIGN_START=9B, REPEAT_FREQ=28B, PATH_DISC=52, ANON=57, RAW_PKT=65,
 *         GET_CONTACTS=4 Iterator)
 * ============================================================================ */
    .align 4
    .type test_7_qa_adversarial_parity, @function
test_7_qa_adversarial_parity:
    entry   sp, 128

    /* 1. Channel slot 39 (40th channel): SET_CHANNEL(32) + GET_CHANNEL(31) */
    mov     a10, sp; movi a11, 80; call8 memzero
    movi    a8, CMD_SET_CHANNEL; s8i a8, sp, 0
    movi    a8, 39;              s8i a8, sp, 1
    addi    a10, sp, 2;  movi a11, .Ls_dev_ch; movi a12, 4;  call8 memcpy_b
    addi    a10, sp, 34; movi a11, .Lchan1_sec; movi a12, 16; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 50; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt7_fail

    movi    a8, CMD_GET_CHANNEL; s8i a8, sp, 0
    movi    a8, 39;              s8i a8, sp, 1
    movi    a10, t_node_a; mov a11, sp; movi a12, 2; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_CHANNEL_INFO; bne a8, a9, .Lt7_fail
    l8ui    a8, a5, 4; movi a9, 39;                     bne a8, a9, .Lt7_fail

    /* idx=40 -> ERR_CODE_NOT_FOUND(2); data_type=0 -> ERR_CODE_ILLEGAL_ARG(6) */
    movi    a8, CMD_SEND_CHANNEL_DATA; s8i a8, sp, 0
    movi    a8, 40;   s8i a8, sp, 1
    movi    a8, 0xFF; s8i a8, sp, 2
    movi    a8, 0x0E; s8i a8, sp, 3
    movi    a8, 0xFF; s8i a8, sp, 4
    movi    a8, 0x42; s8i a8, sp, 5
    movi    a10, t_node_a; mov a11, sp; movi a12, 6; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_ERR;      bne a8, a9, .Lt7_fail
    l8ui    a8, a5, 4; movi a9, ERR_CODE_NOT_FOUND; bne a8, a9, .Lt7_fail

    movi    a8, 39; s8i a8, sp, 1
    movi    a8, 0;  s8i a8, sp, 3; s8i a8, sp, 4
    movi    a10, t_node_a; mov a11, sp; movi a12, 6; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_ERR;        bne a8, a9, .Lt7_fail
    l8ui    a8, a5, 4; movi a9, ERR_CODE_ILLEGAL_ARG; bne a8, a9, .Lt7_fail

    /* 2. Flood Scope [54, 0, key16] -> TC0 != 0 & TC1 == 0 */
    movi    a8, CMD_SET_FLOOD_SCOPE; s8i a8, sp, 0
    movi    a8, 0;                   s8i a8, sp, 1
    addi    a10, sp, 2; movi a11, .Lscope_key; movi a12, 16; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 18; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt7_fail

    movi    a8, CMD_SET_PATH_HASH_MODE; s8i a8, sp, 0
    movi    a8, 0; s8i a8, sp, 1
    movi    a8, 1; s8i a8, sp, 2
    movi    a10, t_node_a; mov a11, sp; movi a12, 3; call8 send_cmd

    movi    a8, CMD_SEND_CHANNEL_DATA; s8i a8, sp, 0
    movi    a8, 39;   s8i a8, sp, 1
    movi    a8, 0xFF; s8i a8, sp, 2
    movi    a8, 0x0E; s8i a8, sp, 3
    movi    a8, 0xFF; s8i a8, sp, 4
    movi    a8, 0x42; s8i a8, sp, 5
    movi    a10, t_node_a; mov a11, sp; movi a12, 6; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt7_fail
    movi    a4, g_comp_tx_pkt
    l8ui    a8, a4, PKT_OFF_HEADER; movi a9, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_TRANSPORT_FLOOD); bne a8, a9, .Lt7_fail
    l8ui    a8, a4, PKT_OFF_PATH_LEN; movi a9, 0x40; bne a8, a9, .Lt7_fail
    l16ui   a8, a4, PKT_OFF_TC0; beqz a8, .Lt7_fail
    l16ui   a8, a4, PKT_OFF_TC1; bnez a8, .Lt7_fail

    /* 3. MCRS SUB_SEND_PEER_DATA (0x70 0x01) honors active flood scope + hash mode */
    movi    a10, t_node_a; movi a11, t_node_b; movi a12, MC_ADV_TYPE_CHAT; movi a13, OUT_PATH_UNKNOWN; call8 add_contact_cmd

    movi    a8, MCRS_OPCODE;             s8i a8, sp, 0
    movi    a8, MCRS_SUB_SEND_PEER_DATA; s8i a8, sp, 1
    movi    a8, 0;                       s8i a8, sp, 2
    addi    a10, sp, 3; movi a11, 0x13572468; call8 put_u32_le
    addi    a10, sp, 7; movi a11, t_node_b; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 6; call8 memcpy_b
    movi    a8, 0xEF; s8i a8, sp, 13
    movi    a8, 0xBE; s8i a8, sp, 14
    movi    a8, 'O';  s8i a8, sp, 15
    movi    a8, 'K';  s8i a8, sp, 16
    movi    a10, t_node_a; mov a11, sp; movi a12, 17; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, MCRS_OPCODE; bne a8, a9, .Lt7_fail
    movi    a4, g_comp_tx_pkt
    l8ui    a8, a4, PKT_OFF_HEADER; movi a9, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_TRANSPORT_FLOOD); bne a8, a9, .Lt7_fail
    l8ui    a8, a4, PKT_OFF_PATH_LEN; movi a9, 0x40; bne a8, a9, .Lt7_fail
    l16ui   a8, a4, PKT_OFF_TC0; beqz a8, .Lt7_fail
    l16ui   a8, a4, PKT_OFF_TC1; bnez a8, .Lt7_fail

    /* app_id == 0 -> ERR_CODE_ILLEGAL_ARG(6) */
    movi    a8, 0; s8i a8, sp, 13; s8i a8, sp, 14
    movi    a10, t_node_a; mov a11, sp; movi a12, 17; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_ERR;        bne a8, a9, .Lt7_fail
    l8ui    a8, a5, 4; movi a9, ERR_CODE_ILLEGAL_ARG; bne a8, a9, .Lt7_fail

    /* [54, 1] explicit unscoped + [61, 0, 0] */
    movi    a8, CMD_SET_FLOOD_SCOPE; s8i a8, sp, 0
    movi    a8, 1;                   s8i a8, sp, 1
    movi    a10, t_node_a; mov a11, sp; movi a12, 2; call8 send_cmd
    movi    a8, CMD_SET_PATH_HASH_MODE; s8i a8, sp, 0
    movi    a8, 0; s8i a8, sp, 1; s8i a8, sp, 2
    movi    a10, t_node_a; mov a11, sp; movi a12, 3; call8 send_cmd

    movi    a8, CMD_SEND_CHANNEL_DATA; s8i a8, sp, 0
    movi    a8, 39;   s8i a8, sp, 1
    movi    a8, 0xFF; s8i a8, sp, 2
    movi    a8, 0x0E; s8i a8, sp, 3
    movi    a8, 0xFF; s8i a8, sp, 4
    movi    a8, 0x42; s8i a8, sp, 5
    movi    a10, t_node_a; mov a11, sp; movi a12, 6; call8 send_cmd
    movi    a4, g_comp_tx_pkt
    l8ui    a8, a4, PKT_OFF_HEADER; movi a9, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_FLOOD); bne a8, a9, .Lt7_fail
    l16ui   a8, a4, PKT_OFF_TC0; bnez a8, .Lt7_fail

    /* 4. Two back-to-back DM reactions w/ same input ts4 -> ack_tag == 0 & distinct hashes! */
    movi    a8, CMD_SEND_TXT_MSG;     s8i a8, sp, 0
    movi    a8, MC_TXT_TYPE_CLI_DATA; s8i a8, sp, 1
    movi    a8, 0;                    s8i a8, sp, 2
    addi    a10, sp, 3; movi a11, 1735689610; call8 put_u32_le
    addi    a10, sp, 7; movi a11, t_node_a; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 6; call8 memcpy_b
    addi    a10, sp, 13; movi a11, .Ldm_react; movi a12, 3; call8 memcpy_b
    movi    a10, t_node_b; mov a11, sp; movi a12, 16; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt7_fail
    addi    a10, a5, 5; call8 get_u32_le; bnez a10, .Lt7_fail
    movi    a10, g_comp_tx_pkt; movi a11, t_hash; call8 mc_packet_hash

    movi    a10, t_node_b; mov a11, sp; movi a12, 16; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt7_fail
    addi    a10, a5, 5; call8 get_u32_le; bnez a10, .Lt7_fail
    movi    a10, g_comp_tx_pkt; movi a11, t_ota_sha; call8 mc_packet_hash
    movi    a10, t_hash; movi a11, t_ota_sha; movi a12, 8; call8 memeq
    bnez    a10, .Lt7_fail

    /* Invalid txt_type=2 -> ERR_CODE_UNSUPPORTED_CMD(1) */
    movi    a8, 2; s8i a8, sp, 1
    movi    a10, t_node_b; mov a11, sp; movi a12, 16; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_ERR;            bne a8, a9, .Lt7_fail
    l8ui    a8, a5, 4; movi a9, ERR_CODE_UNSUPPORTED_CMD; bne a8, a9, .Lt7_fail

    /* 5. SIGN_START(33)=9B, REPEAT_FREQ(60)=28B, PATH_DISC(52), ANON(57), RAW_PKT(65), GET_CONTACTS(4) */
    movi    a8, CMD_SIGN_START; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a8, 9; bne a10, a8, .Lt7_fail
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_SIGN_START; bne a8, a9, .Lt7_fail
    l8ui    a8, a5, 4; bnez a8, .Lt7_fail

    movi    a8, CMD_GET_ALLOWED_REPEAT_FREQ; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a8, 28; bne a10, a8, .Lt7_fail
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_ALLOWED_REPEAT_FREQ; bne a8, a9, .Lt7_fail

    mov     a10, sp; movi a11, 40; call8 memzero
    movi    a8, CMD_SEND_PATH_DISCOVERY_REQ; s8i a8, sp, 0
    movi    a8, 0xEE; s8i a8, sp, 2; s8i a8, sp, 3
    movi    a10, t_node_a; mov a11, sp; movi a12, 34; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_ERR;      bne a8, a9, .Lt7_fail
    l8ui    a8, a5, 4; movi a9, ERR_CODE_NOT_FOUND; bne a8, a9, .Lt7_fail

    addi    a10, sp, 2; movi a11, t_node_r; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 32; call8 memcpy_b
    movi    a10, t_node_a; mov a11, sp; movi a12, 34; call8 send_cmd
    movi    a5, t_out
    l8ui    a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt7_fail
    l8ui    a8, a5, 4; movi a9, 1;              bne a8, a9, .Lt7_fail

    movi    a8, CMD_SEND_ANON_REQ; s8i a8, sp, 0
    addi    a10, sp, 1; movi a11, t_node_r; addi a11, a11, NODE_OFF_PUB_KEY; movi a12, 32; call8 memcpy_b
    movi    a8, 0x01; s8i a8, sp, 33
    movi    a8, 0x02; s8i a8, sp, 34
    movi    a10, t_node_a; mov a11, sp; movi a12, 35; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_SENT; bne a8, a9, .Lt7_fail

    movi    a8, CMD_SEND_RAW_PACKET; s8i a8, sp, 0
    movi    a8, 0;    s8i a8, sp, 1
    movi    a8, 0x39; s8i a8, sp, 2
    movi    a8, 0;    s8i a8, sp, 3
    movi    a8, 'Z';  s8i a8, sp, 4
    movi    a10, t_node_a; mov a11, sp; movi a12, 5; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; bnez a8, .Lt7_fail
    movi    a4, g_comp_tx_pkt; l8ui a8, a4, PKT_OFF_HEADER; movi a9, 0x39; bne a8, a9, .Lt7_fail

    movi    a8, CMD_GET_CONTACTS; s8i a8, sp, 0
    movi    a10, t_node_a; mov a11, sp; movi a12, 1; call8 send_cmd
    movi    a5, t_out; l8ui a8, a5, 3; movi a9, RESP_CODE_CONTACTS_START; bne a8, a9, .Lt7_fail

    movi    a6, 0
1:  movi    a10, t_out
    call8   mc_companion_poll_iter_frame
    beqz    a10, .Lt7_fail
    movi    a5, t_out; l8ui a8, a5, 3
    movi    a9, RESP_CODE_END_OF_CONTACTS; beq a8, a9, 2f
    movi    a9, RESP_CODE_CONTACT;         bne a8, a9, .Lt7_fail
    addi    a6, a6, 1
    movi    a9, 64; bltu a6, a9, 1b
    j       .Lt7_fail
2:  movi    a9, 2; bltu a6, a9, .Lt7_fail

    movi    a10, 1
    j       .Lt7_done
.Lt7_fail:
    movi    a10, 0
.Lt7_done:
    movi    a11, .Lt7_name
    call8   report_test
    retw.n

/* ============================================================================
 * Runner & Entry Point `_start`
 * ============================================================================ */
    .align 4
    .type run_all_tests, @function
run_all_tests:
    entry   sp, 32
    movi    a10, .Ls_banner
    call8   sys_write_str

    call8   test_1_channel_reactions
    call8   test_2_direct_reactions_and_ui_ring
    call8   test_3_mcrs_peer_data
    call8   test_4_companion_v14_cmds
    call8   test_5_repeater_air_and_pushes
    call8   test_6_ota_ui_prompt_and_progress
    call8   test_7_qa_adversarial_parity

    movi    a8, t_failures
    l32i    a4, a8, 0
    bnez    a4, 1f
    movi    a10, .Ls_all_ok
    call8   sys_write_str
    movi    a2, 0
    retw.n
1:  movi    a10, .Ls_any_fail
    call8   sys_write_str
    mov     a2, a4
    retw.n

    .align 4
    .global _start
    .type _start, @function
_start:
    movi    a8, -16
    and     sp, sp, a8
    addi    sp, sp, -32
    call8   run_all_tests
    mov     a6, a10
    movi    a2, 118
    syscall
1:  j       1b
