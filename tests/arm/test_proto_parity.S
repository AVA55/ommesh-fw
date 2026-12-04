/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Companion v14 + MCRS v3 + Reactions + OTA Parity
 * Runs live under Linux EABI QEMU (`qemu-arm-static`) via `svc #0` write/exit.
 * Verifies end-to-end parity with meshcore-rs & meshnet across:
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
 *      PATH_DISCOVERY_REQ=52 -> 0x8D, CONTROL_DATA=55 0x80->0x92 -> 0x8E,
 *      TRACE_PATH=36 -> 0x89, RAW_DATA=25 -> 0x84)
 *   6. OTA UI Prompt, Accept/Reject & Live Progress Globals (g_ui_ota_prompt_en,
 *      MANIFEST -> PROMPT + g_ui_ota_ver, REJECT -> IDLE, ACCEPT -> RECEIVING,
 *      OTA_DATA -> g_ui_ota_done/total, OTA_COMMIT -> READY)
 * ============================================================================ */
    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

    .bss
    .align 4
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
    .align 2
.Ls_banner:     .asciz "=== MeshCore ARM Protocol Parity Suite ===\n"
.Ls_pass:       .asciz "[PASS] "
.Ls_fail:       .asciz "[FAIL] "
.Ls_nl:         .asciz "\n"
.Ls_all_ok:     .asciz "=== ALL ARM PROTOCOL PARITY TESTS PASSED ===\n"
.Ls_any_fail:   .asciz "=== SOME ARM PARITY TESTS FAILED ===\n"

.Lt1_name:      .asciz "channel_reactions_flood_and_direct_tx_rx"
.Lt2_name:      .asciz "direct_reactions_vs_human_chat_and_ui_ring"
.Lt3_name:      .asciz "mcrs_peer_data_0x70_0xe0_roundtrip"
.Lt4_name:      .asciz "companion_v14_commands_sign_contacts_cli"
.Lt5_name:      .asciz "repeater_air_login_status_telem_disc_ctrl_trace_raw"
.Lt6_name:      .asciz "ota_ui_prompt_accept_reject_and_progress"
.Lt7_name:      .asciz "qa_adversarial_v14_scope_unique_ts_40ch_mcrs"

    .align 2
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

.Lreact_pay:    .byte 0x42, 0xF0, 0x9F, 0x91, 0x8D  /* msg_hash + thumbs-up UTF-8 */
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

    .align 2
.Lota_vt_esp:
    .word mock_ota_cap
    .word mock_ota_erase
    .word mock_ota_write
    .word mock_ota_read
    .word mock_ota_activate
    .word 0
    .word 0
    .word mock_ota_get_format
    .word 0
    .word 0

    .text
    .align 2

/* --- Syscall & Test Helpers --- */
    .type sys_write_str, %function
    .thumb_func
sys_write_str:
    push    {r4-r7, lr}
    mov     r1, r0
    movs    r2, #0
1:  ldrb    r3, [r1, r2]
    cbz     r3, 2f
    adds    r2, r2, #1
    b       1b
2:  movs    r0, #1
    movs    r7, #4
    svc     #0
    pop     {r4-r7, pc}

    .type sys_exit, %function
    .thumb_func
sys_exit:
    movs    r7, #1
    svc     #0
    b       sys_exit

    .type report_test, %function
    .thumb_func
report_test:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    cbz     r4, 1f
    ldr     r0, =.Ls_pass
    bl      sys_write_str
    b       2f
1:  ldr     r0, =t_failures
    ldr     r2, [r0]
    adds    r2, r2, #1
    str     r2, [r0]
    ldr     r0, =.Ls_fail
    bl      sys_write_str
2:  mov     r0, r5
    bl      sys_write_str
    ldr     r0, =.Ls_nl
    bl      sys_write_str
    pop     {r4-r5, pc}

    .type memeq, %function
    .thumb_func
memeq:
    movs    r3, #0
1:  cmp     r3, r2
    bhs     2f
    ldrb    r12, [r0, r3]
    push    {r4}
    ldrb    r4, [r1, r3]
    cmp     r12, r4
    pop     {r4}
    bne     3f
    adds    r3, r3, #1
    b       1b
2:  movs    r0, #1
    bx      lr
3:  movs    r0, #0
    bx      lr

    .type memzero, %function
    .thumb_func
memzero:
    movs    r2, #0
1:  cbz     r1, 2f
    strb    r2, [r0], #1
    subs    r1, r1, #1
    b       1b
2:  bx      lr

    .type memcpy_b, %function
    .thumb_func
memcpy_b:
1:  cbz     r2, 2f
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    b       1b
2:  bx      lr

/* Send companion frame: r0=node, r1=payload_ptr, r2=payload_len -> r0=out_len (t_out) */
    .type send_cmd, %function
    .thumb_func
send_cmd:
    push    {r4-r6, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    ldr     r0, =t_in
    movs    r1, #COMP_FRAME_IN
    strb    r1, [r0, #0]
    strb    r6, [r0, #1]
    lsrs    r1, r6, #8
    strb    r1, [r0, #2]
    adds    r0, r0, #3
    mov     r1, r5
    mov     r2, r6
    bl      memcpy_b
    sub     sp, sp, #8
    movw    r0, #300
    str     r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =t_in
    adds    r2, r6, #3
    ldr     r3, =t_out
    bl      mc_companion_handle_frame
    add     sp, sp, #8
    pop     {r4-r6, pc}

/* Init NodeState: r0=node, r1=seed32, r2=name_cstr, r3=role */
    .type init_node, %function
    .thumb_func
init_node:
    push    {r4-r7, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    movw    r1, #NODE_STRUCT_SIZE
    bl      memzero
    mov     r0, r5
    add     r1, r4, #NODE_OFF_PRV_KEY
    add     r2, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed
    add     r0, r4, #NODE_OFF_NAME
1:  ldrb    r1, [r6], #1
    strb    r1, [r0], #1
    cmp     r1, #0
    bne     1b
    strb    r7, [r4, #NODE_OFF_ROLE]
    movs    r0, #8
    strb    r0, [r4, #NODE_OFF_MAX_HOPS]
    movw    r0, #3850
    strh    r0, [r4, #NODE_OFF_BATT_MV]
    ldr     r0, =1735689600
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    movw    r0, #5000
    str     r0, [r4, #NODE_OFF_UPTIME_MS]
    ldr     r0, =869618000
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r0, =62500
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    movs    r0, #8
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    movs    r0, #5
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    movs    r0, #22
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    pop     {r4-r7, pc}

/* Add contact via CMD_ADD_UPDATE_CONTACT (9): r0=node, r1=peer_node, r2=type, r3=out_path_len */
    .type add_contact_cmd, %function
    .thumb_func
add_contact_cmd:
    push    {r4-r7, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3
    sub     sp, sp, #160
    mov     r0, sp
    movs    r1, #148
    bl      memzero
    movs    r0, #CMD_ADD_UPDATE_CONTACT
    strb    r0, [sp, #0]
    add     r0, sp, #1
    add     r1, r5, #NODE_OFF_PUB_KEY
    movs    r2, #32
    bl      memcpy_b
    strb    r6, [sp, #33]
    movs    r0, #0
    strb    r0, [sp, #34]
    strb    r7, [sp, #35]
    add     r0, sp, #100
    add     r1, r5, #NODE_OFF_NAME
    movs    r2, #16
    bl      memcpy_b
    movs    r0, #100
    str     r0, [sp, #132]
    str     r0, [sp, #144]
    mov     r0, r4
    mov     r1, sp
    movs    r2, #148
    bl      send_cmd
    add     sp, sp, #160
    pop     {r4-r7, pc}
    .ltorg

/* --- Mock ESP32 OTA Flash Target Callbacks --- */
    .type mock_ota_cap, %function
    .thumb_func
mock_ota_cap:
    movw    r0, #16384
    bx      lr

    .type mock_ota_erase, %function
    .thumb_func
mock_ota_erase:
    /* r0=ctx, r1=off, r2=len -> fill 0xFF, return 1 */
    adds    r0, r0, r1
    movs    r3, #0xFF
1:  cbz     r2, 2f
    strb    r3, [r0], #1
    subs    r2, r2, #1
    b       1b
2:  movs    r0, #1
    bx      lr

    .type mock_ota_write, %function
    .thumb_func
mock_ota_write:
    /* r0=ctx, r1=off, r2=src, r3=len -> return 1 */
    push    {r4, lr}
    adds    r0, r0, r1
    mov     r1, r2
    mov     r2, r3
    bl      memcpy_b
    movs    r0, #1
    pop     {r4, pc}

    .type mock_ota_read, %function
    .thumb_func
mock_ota_read:
    /* r0=ctx, r1=off, r2=dst, r3=len -> return 1 */
    push    {r4, lr}
    adds    r1, r0, r1
    mov     r0, r2
    mov     r2, r3
    bl      memcpy_b
    movs    r0, #1
    pop     {r4, pc}

    .type mock_ota_activate, %function
    .thumb_func
mock_ota_activate:
    movs    r0, #OTA_ERR_OK
    bx      lr

    .type mock_ota_get_format, %function
    .thumb_func
mock_ota_get_format:
    movs    r0, #0x0009             /* ESP32-S3 chip_id */
    bx      lr
    .ltorg

/* ============================================================================
 * TEST 1: Channel Reactions (Flood + Scope + HashMode, Direct Path, Self-Seen,
 *         GRP_DATA 0x06 RX -> 0x83 -> CMD_SYNC_NEXT_MESSAGE -> RESP 27)
 * ============================================================================ */
    .type test_1_channel_reactions, %function
    .thumb_func
test_1_channel_reactions:
    push    {r4-r8, lr}
    sub     sp, sp, #80

    ldr     r0, =t_node_a
    ldr     r1, =.Lseed_a
    ldr     r2, =.Ls_bob
    movs    r3, #MC_ADV_TYPE_CHAT
    bl      init_node

    ldr     r0, =t_node_b
    ldr     r1, =.Lseed_b
    ldr     r2, =.Ls_alice
    movs    r3, #MC_ADV_TYPE_CHAT
    bl      init_node

    /* Negotiate v14 (V3 message framing) */
    movs    r0, #CMD_DEVICE_QUERY; strb r0, [sp, #0]
    movs    r0, #14;               strb r0, [sp, #1]
    ldr     r0, =t_node_a
    mov     r1, sp
    movs    r2, #2
    bl      send_cmd
    cmp     r0, #10
    blo     .Lt1_fail
    ldr     r1, =t_out
    ldrb    r0, [r1, #3]
    cmp     r0, #RESP_CODE_DEVICE_INFO
    bne     .Lt1_fail

    /* CMD_SET_CHANNEL (32) idx=1, name="#dev", secret=.Lchan1_sec */
    mov     r0, sp
    movs    r1, #70
    bl      memzero
    movs    r0, #CMD_SET_CHANNEL; strb r0, [sp, #0]
    movs    r0, #1;               strb r0, [sp, #1]
    movs    r0, #'#'; strb r0, [sp, #2]
    movs    r0, #'d'; strb r0, [sp, #3]
    movs    r0, #'e'; strb r0, [sp, #4]
    movs    r0, #'v'; strb r0, [sp, #5]
    add     r0, sp, #34
    ldr     r1, =.Lchan1_sec
    movs    r2, #16
    bl      memcpy_b
    ldr     r0, =t_node_a
    mov     r1, sp
    movs    r2, #50
    bl      send_cmd
    ldr     r1, =t_out
    ldrb    r0, [r1, #3]
    cmp     r0, #RESP_CODE_OK
    bne     .Lt1_fail

    /* CMD_GET_CHANNEL (31) idx=1 -> RESP_CODE_CHANNEL_INFO (18) */
    movs    r0, #CMD_GET_CHANNEL; strb r0, [sp, #0]
    movs    r0, #1;               strb r0, [sp, #1]
    ldr     r0, =t_node_a
    mov     r1, sp
    movs    r2, #2
    bl      send_cmd
    cmp     r0, #53
    bne     .Lt1_fail
    ldr     r1, =t_out
    ldrb    r0, [r1, #3]
    cmp     r0, #RESP_CODE_CHANNEL_INFO
    bne     .Lt1_fail

    /* CMD_SET_FLOOD_SCOPE (54): [54, 0, scope_key[16]] */
    movs    r0, #CMD_SET_FLOOD_SCOPE; strb r0, [sp, #0]
    movs    r0, #0;                   strb r0, [sp, #1]
    add     r0, sp, #2
    ldr     r1, =.Lscope_key
    movs    r2, #16
    bl      memcpy_b
    ldr     r0, =t_node_a
    mov     r1, sp
    movs    r2, #18
    bl      send_cmd
    ldr     r1, =t_out
    ldrb    r0, [r1, #3]
    cmp     r0, #RESP_CODE_OK
    bne     .Lt1_fail

    /* CMD_SET_PATH_HASH_MODE (61): [61, 0, 1] -> 2-byte path hashes */
    movs    r0, #CMD_SET_PATH_HASH_MODE; strb r0, [sp, #0]
    movs    r0, #0;                      strb r0, [sp, #1]
    movs    r0, #1;                      strb r0, [sp, #2]
    ldr     r0, =t_node_a
    mov     r1, sp
    movs    r2, #3
    bl      send_cmd
    ldr     r1, =t_out
    ldrb    r0, [r1, #3]
    cmp     r0, #RESP_CODE_OK
    bne     .Lt1_fail

    /* CMD_SEND_CHANNEL_DATA (62) Flood: [62, idx=1, path_len=0xFF, 0x0E, 0xFF, 5B payload] */
    movs    r0, #CMD_SEND_CHANNEL_DATA; strb r0, [sp, #0]
    movs    r0, #1;                     strb r0, [sp, #1]
    movs    r0, #OUT_PATH_UNKNOWN;      strb r0, [sp, #2]
    movs    r0, #0x0E;                  strb r0, [sp, #3]
    movs    r0, #0xFF;                  strb r0, [sp, #4]
    add     r0, sp, #5
    ldr     r1, =.Lreact_pay
    movs    r2, #5
    bl      memcpy_b
    ldr     r0, =t_node_a
    mov     r1, sp
    movs    r2, #10
    bl      send_cmd
    ldr     r1, =t_out
    ldrb    r0, [r1, #3]
    cmp     r0, #RESP_CODE_OK
    bne     .Lt1_fail

    /* Verify TX packet: GRP_DATA + TRANSPORT_FLOOD, path_len=0x40, tc0/tc1 != 0, self-seen */
    ldr     r4, =g_comp_tx_pkt
    ldrb    r0, [r4, #PKT_OFF_HEADER]
    cmp     r0, #((MC_PT_GRP_DATA << 2) | MC_ROUTE_TRANSPORT_FLOOD)
    bne     .Lt1_fail
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]
    cmp     r0, #0x40
    bne     .Lt1_fail
    ldrh    r0, [r4, #PKT_OFF_TC0]
    ldrh    r1, [r4, #PKT_OFF_TC1]
    orrs    r0, r0, r1
    beq     .Lt1_fail
    ldr     r0, =t_node_a
    ldrh    r0, [r0, #NODE_OFF_FLAGS]
    tst     r0, #NODE_FLAG_TX_PENDING
    beq     .Lt1_fail

    mov     r0, r4
    ldr     r1, =t_hash
    bl      mc_packet_hash
    ldr     r0, =t_node_a
    add     r0, r0, #NODE_OFF_SEEN
    ldr     r1, =t_hash
    bl      mc_seen_check_add
    cmp     r0, #1                  /* MUST already be marked seen for repeater echo handling! */
    bne     .Lt1_fail

    /* Deliver TX packet to Node B via mc_companion_rx_packet */
    movs    r0, #28
    strb    r0, [r4, #PKT_OFF_SNR]
    movs    r0, #75
    strb    r0, [r4, #PKT_OFF_RSSI]
    ldr     r0, =t_node_b
    mov     r1, r4
    ldr     r2, =t_push
    ldr     r3, =t_pkt2
    bl      mc_companion_rx_packet
    cmp     r0, #4
    bne     .Lt1_fail
    ldr     r1, =t_push
    ldrb    r0, [r1, #3]
    cmp     r0, #PUSH_CODE_MSG_WAITING
    bne     .Lt1_fail

    /* Verify reactions NEVER touch g_ui_msg_count */
    ldr     r0, =g_ui_msg_count
    ldr     r0, [r0]
    cmp     r0, #0
    bne     .Lt1_fail

    /* Pop via CMD_SYNC_NEXT_MESSAGE (10) -> RESP_CODE_CHANNEL_DATA_RECV (27) */
    movs    r0, #CMD_SYNC_NEXT_MESSAGE; strb r0, [sp, #0]
    ldr     r0, =t_node_b
    mov     r1, sp
    movs    r2, #1
    bl      send_cmd
    cmp     r0, #17                 /* 3 hdr + 9 meta + 5 payload */
    bne     .Lt1_fail
    ldr     r5, =t_out
    ldrb    r0, [r5, #3];  cmp r0, #RESP_CODE_CHANNEL_DATA_RECV; bne .Lt1_fail
    ldrb    r0, [r5, #5];  cmp r0, #0;                           bne .Lt1_fail
    ldrb    r0, [r5, #6];  cmp r0, #0;                           bne .Lt1_fail
    ldrb    r0, [r5, #7];  cmp r0, #1;                           bne .Lt1_fail
    ldrb    r0, [r5, #8];  cmp r0, #0x40;                        bne .Lt1_fail
    ldrb    r0, [r5, #9];  cmp r0, #0x0E;                        bne .Lt1_fail
    ldrb    r0, [r5, #10]; cmp r0, #0xFF;                        bne .Lt1_fail
    ldrb    r0, [r5, #11]; cmp r0, #5;                           bne .Lt1_fail
    adds    r0, r5, #12
    ldr     r1, =.Lreact_pay
    movs    r2, #5
    bl      memeq
    cmp     r0, #0; beq .Lt1_fail

    /* Reset flood scope ([54, 0]) & hash mode ([61, 0, 0]) */
    movs    r0, #CMD_SET_FLOOD_SCOPE; strb r0, [sp, #0]
    movs    r0, #0;                   strb r0, [sp, #1]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #2; bl send_cmd
    movs    r0, #CMD_SET_PATH_HASH_MODE; strb r0, [sp, #0]
    movs    r0, #0; strb r0, [sp, #1]; strb r0, [sp, #2]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #3; bl send_cmd

    /* CMD_SEND_CHANNEL_DATA (62) Direct: [62, idx=1, path_len=2, 0xAA, 0xBB, 0x0E, 0xFF, 5B] */
    movs    r0, #CMD_SEND_CHANNEL_DATA; strb r0, [sp, #0]
    movs    r0, #1;    strb r0, [sp, #1]
    movs    r0, #2;    strb r0, [sp, #2]
    movs    r0, #0xAA; strb r0, [sp, #3]
    movs    r0, #0xBB; strb r0, [sp, #4]
    movs    r0, #0x0E; strb r0, [sp, #5]
    movs    r0, #0xFF; strb r0, [sp, #6]
    add     r0, sp, #7
    ldr     r1, =.Lreact_pay
    movs    r2, #5
    bl      memcpy_b
    ldr     r0, =t_node_a
    mov     r1, sp
    movs    r2, #12
    bl      send_cmd
    ldr     r1, =t_out
    ldrb    r0, [r1, #3]; cmp r0, #RESP_CODE_OK; bne .Lt1_fail

    ldr     r4, =g_comp_tx_pkt
    ldrb    r0, [r4, #PKT_OFF_HEADER]
    cmp     r0, #((MC_PT_GRP_DATA << 2) | MC_ROUTE_DIRECT)
    bne     .Lt1_fail
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]; cmp r0, #2;    bne .Lt1_fail
    ldrb    r0, [r4, #(PKT_OFF_PATH+0)]; cmp r0, #0xAA; bne .Lt1_fail
    ldrb    r0, [r4, #(PKT_OFF_PATH+1)]; cmp r0, #0xBB; bne .Lt1_fail

    ldr     r0, =t_node_b; mov r1, r4; ldr r2, =t_push; ldr r3, =t_pkt2
    bl      mc_companion_rx_packet
    cmp     r0, #4; bne .Lt1_fail

    movs    r0, #CMD_SYNC_NEXT_MESSAGE; strb r0, [sp, #0]
    ldr     r0, =t_node_b; mov r1, sp; movs r2, #1; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_CHANNEL_DATA_RECV; bne .Lt1_fail
    ldrb    r0, [r5, #8]; cmp r0, #OUT_PATH_UNKNOWN;            bne .Lt1_fail

    movs    r0, #1
    b       .Lt1_done
.Lt1_fail:
    movs    r0, #0
.Lt1_done:
    ldr     r1, =.Lt1_name
    bl      report_test
    add     sp, sp, #80
    pop     {r4-r8, pc}
    .ltorg

/* ============================================================================
 * TEST 2: Direct Reactions vs Human Chat, UI Message Ring, and Return Path+ACK
 * ============================================================================ */
    .type test_2_direct_reactions_and_ui_ring, %function
    .thumb_func
test_2_direct_reactions_and_ui_ring:
    push    {r4-r8, lr}
    sub     sp, sp, #80

    /* Register both Alice & Bob in shared contact table with out_path_len = 0xFF */
    ldr     r0, =t_node_a
    ldr     r1, =t_node_b
    movs    r2, #MC_ADV_TYPE_CHAT
    movs    r3, #OUT_PATH_UNKNOWN
    bl      add_contact_cmd
    ldr     r0, =t_node_b
    ldr     r1, =t_node_a
    movs    r2, #MC_ADV_TYPE_CHAT
    movs    r3, #OUT_PATH_UNKNOWN
    bl      add_contact_cmd

    /* 1. Send Direct Reaction (CMD_SEND_TXT_MSG=2, txt_type=1 CLI_DATA) Alice -> Bob */
    movs    r0, #CMD_SEND_TXT_MSG;     strb r0, [sp, #0]
    movs    r0, #MC_TXT_TYPE_CLI_DATA; strb r0, [sp, #1]
    movs    r0, #0;                    strb r0, [sp, #2]
    ldr     r0, =1735689610;           str  r0, [sp, #3]
    add     r0, sp, #7
    ldr     r1, =t_node_a
    adds    r1, r1, #NODE_OFF_PUB_KEY
    movs    r2, #6
    bl      memcpy_b
    add     r0, sp, #13
    ldr     r1, =.Ldm_react
    movs    r2, #3
    bl      memcpy_b
    ldr     r0, =t_node_b              /* sender = Alice */
    mov     r1, sp
    movs    r2, #16
    bl      send_cmd
    cmp     r0, #13
    bne     .Lt2_fail
    ldr     r1, =t_out
    ldrb    r0, [r1, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt2_fail
    ldrb    r0, [r1, #4]; cmp r0, #1;              bne .Lt2_fail /* sent_flag = 1 (flood) */

    /* Copy TX packet to t_pkt1 and deliver to Bob (t_node_a) */
    ldr     r0, =t_pkt1
    ldr     r1, =g_comp_tx_pkt
    movw    r2, #PKT_STRUCT_SIZE
    bl      memcpy_b
    ldr     r0, =t_pkt2
    movw    r1, #PKT_STRUCT_SIZE
    bl      memzero

    ldr     r0, =t_node_a              /* receiver = Bob */
    ldr     r1, =t_pkt1
    ldr     r2, =t_push
    ldr     r3, =t_pkt2
    bl      mc_companion_rx_packet
    cmp     r0, #4; bne .Lt2_fail
    ldr     r1, =t_push; ldrb r0, [r1, #3]; cmp r0, #PUSH_CODE_MSG_WAITING; bne .Lt2_fail

    /* CLI_DATA reaction MUST NOT auto-ACK and MUST NOT pollute g_ui_msg_count */
    ldr     r1, =t_pkt2
    ldrh    r0, [r1, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #0; bne .Lt2_fail
    ldr     r0, =g_ui_msg_count; ldr r0, [r0]
    cmp     r0, #0; bne .Lt2_fail

    /* Pop reaction from msgq -> RESP_CODE_CONTACT_MSG_V3 (16), txt_type == 1 */
    movs    r0, #CMD_SYNC_NEXT_MESSAGE; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #1; bl send_cmd
    cmp     r0, #22; bne .Lt2_fail
    ldr     r5, =t_out
    ldrb    r0, [r5, #3];  cmp r0, #RESP_CODE_CONTACT_MSG_V3; bne .Lt2_fail
    ldrb    r0, [r5, #14]; cmp r0, #MC_TXT_TYPE_CLI_DATA;     bne .Lt2_fail
    adds    r0, r5, #19; ldr r1, =.Ldm_react; movs r2, #3; bl memeq
    cmp     r0, #0; beq .Lt2_fail

    /* 2. Send Human Direct Message (txt_type=0, "Privet!") Alice -> Bob over 2-hop flood [0x11, 0x22] */
    movs    r0, #CMD_SEND_TXT_MSG;  strb r0, [sp, #0]
    movs    r0, #MC_TXT_TYPE_PLAIN; strb r0, [sp, #1]
    movs    r0, #0;                 strb r0, [sp, #2]
    ldr     r0, =1735689620;        str  r0, [sp, #3]
    add     r0, sp, #7
    ldr     r1, =t_node_a; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #6; bl memcpy_b
    add     r0, sp, #13; ldr r1, =.Ldm_human; movs r2, #7; bl memcpy_b
    ldr     r0, =t_node_b
    mov     r1, sp
    movs    r2, #20
    bl      send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt2_fail
    ldr     r8, [r5, #5]               /* save expected 4B ACK tag */

    ldr     r0, =t_pkt1; ldr r1, =g_comp_tx_pkt; movw r2, #PKT_STRUCT_SIZE; bl memcpy_b
    ldr     r4, =t_pkt1
    movs    r0, #2;    strb r0, [r4, #PKT_OFF_PATH_LEN]
    movs    r0, #0x11; strb r0, [r4, #(PKT_OFF_PATH+0)]
    movs    r0, #0x22; strb r0, [r4, #(PKT_OFF_PATH+1)]

    ldr     r0, =t_pkt2; movw r1, #PKT_STRUCT_SIZE; bl memzero
    ldr     r0, =t_node_a
    mov     r1, r4
    ldr     r2, =t_push
    ldr     r3, =t_pkt2
    bl      mc_companion_rx_packet
    cmp     r0, #4; bne .Lt2_fail

    /* Human DM MUST increment g_ui_msg_count == 1 and populate g_ui_msg_ring[0] & g_last_msg_* */
    ldr     r0, =g_ui_msg_count; ldr r0, [r0]; cmp r0, #1; bne .Lt2_fail
    ldr     r0, =g_ui_msg_ring; adds r0, r0, #4;  ldr r1, =.Ls_alice; movs r2, #6; bl memeq
    cmp     r0, #0; beq .Lt2_fail
    ldr     r0, =g_ui_msg_ring; adds r0, r0, #36; ldr r1, =.Ldm_human; movs r2, #8; bl memeq
    cmp     r0, #0; beq .Lt2_fail
    ldr     r0, =g_last_msg_from; ldr r1, =.Ls_alice;  movs r2, #6; bl memeq
    cmp     r0, #0; beq .Lt2_fail
    ldr     r0, =g_last_msg_text; ldr r1, =.Ldm_human; movs r2, #8; bl memeq
    cmp     r0, #0; beq .Lt2_fail

    /* Auto-ACK on 2-hop flood DM MUST build MC_PT_PATH bundling reversed path + ACK */
    ldr     r4, =t_pkt2
    ldrh    r0, [r4, #PKT_OFF_PAYLOAD_LEN]; cmp r0, #0; beq .Lt2_fail
    ldrb    r0, [r4, #PKT_OFF_HEADER]; lsls r0, r0, #26; lsrs r0, r0, #28
    cmp     r0, #MC_PT_PATH; bne .Lt2_fail

    /* Pop human DM from Bob's msgq */
    movs    r0, #CMD_SYNC_NEXT_MESSAGE; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #1; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_CONTACT_MSG_V3; bne .Lt2_fail

    /* Deliver MC_PT_PATH(ACK) back to Alice (t_node_b) -> PUSH_CODE_SEND_CONFIRMED (0x82)! */
    ldr     r0, =t_node_b
    ldr     r1, =t_pkt2
    ldr     r2, =t_push
    ldr     r3, =t_pkt3
    bl      mc_companion_rx_packet
    cmp     r0, #12; bne .Lt2_fail
    ldr     r5, =t_push
    ldrb    r0, [r5, #3]; cmp r0, #PUSH_CODE_SEND_CONFIRMED; bne .Lt2_fail
    ldr     r0, [r5, #4]; cmp r0, r8;                        bne .Lt2_fail

    /* Now Alice's next Direct Reaction to Bob MUST route DIRECT (sent_flag == 0, path [0x22, 0x11])! */
    movs    r0, #CMD_SEND_TXT_MSG;     strb r0, [sp, #0]
    movs    r0, #MC_TXT_TYPE_CLI_DATA; strb r0, [sp, #1]
    movs    r0, #0;                    strb r0, [sp, #2]
    ldr     r0, =1735689630;           str  r0, [sp, #3]
    add     r0, sp, #7
    ldr     r1, =t_node_a; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #6; bl memcpy_b
    add     r0, sp, #13; ldr r1, =.Ldm_react; movs r2, #3; bl memcpy_b
    ldr     r0, =t_node_b; mov r1, sp; movs r2, #16; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt2_fail
    ldrb    r0, [r5, #4]; cmp r0, #0;              bne .Lt2_fail /* sent_flag == 0 (DIRECT!) */
    ldr     r4, =g_comp_tx_pkt
    ldrb    r0, [r4, #PKT_OFF_HEADER]; cmp r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_DIRECT); bne .Lt2_fail
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]; cmp r0, #2;    bne .Lt2_fail
    ldrb    r0, [r4, #(PKT_OFF_PATH+0)]; cmp r0, #0x11; bne .Lt2_fail
    ldrb    r0, [r4, #(PKT_OFF_PATH+1)]; cmp r0, #0x22; bne .Lt2_fail

    /* Drain reaction from Bob's msgq so queue stays clean for Test 3 */
    ldr     r0, =t_node_a; ldr r1, =g_comp_tx_pkt; ldr r2, =t_push; ldr r3, =t_pkt3
    bl      mc_companion_rx_packet
    movs    r0, #CMD_SYNC_NEXT_MESSAGE; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #1; bl send_cmd

    /* 3. Human Channel Chat ("Bob: Yo!") -> g_ui_msg_count == 2, slot[1] split "Bob" / "Yo!" */
    movs    r0, #CMD_SEND_CHANNEL_TXT_MSG; strb r0, [sp, #0]
    movs    r0, #0;                        strb r0, [sp, #1]
    movs    r0, #1;                        strb r0, [sp, #2]
    ldr     r0, =1735689640;               str  r0, [sp, #3]
    add     r0, sp, #7; ldr r1, =.Lch_in_yo; movs r2, #3; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #10; bl send_cmd
    ldr     r1, =t_out; ldrb r0, [r1, #3]; cmp r0, #RESP_CODE_OK; bne .Lt2_fail

    ldr     r0, =t_node_b; ldr r1, =g_comp_tx_pkt; ldr r2, =t_push; ldr r3, =t_pkt3
    bl      mc_companion_rx_packet
    cmp     r0, #4; bne .Lt2_fail

    ldr     r0, =g_ui_msg_count; ldr r0, [r0]; cmp r0, #2; bne .Lt2_fail
    ldr     r0, =g_ui_msg_ring; adds r0, r0, #(UI_MSG_SLOT_STRIDE + 4)
    ldr     r1, =.Ls_yo; movs r2, #5; bl memeq
    cmp     r0, #0; beq .Lt2_fail
    ldr     r0, =g_ui_msg_ring; adds r0, r0, #(UI_MSG_SLOT_STRIDE + 36)
    ldr     r1, =.Lch_human; movs r2, #9; bl memeq
    cmp     r0, #0; beq .Lt2_fail

    movs    r0, #CMD_SYNC_NEXT_MESSAGE; strb r0, [sp, #0]
    ldr     r0, =t_node_b; mov r1, sp; movs r2, #1; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_CHANNEL_MSG_V3; bne .Lt2_fail

    movs    r0, #1
    b       .Lt2_done
.Lt2_fail:
    movs    r0, #0
.Lt2_done:
    ldr     r1, =.Lt2_name
    bl      report_test
    add     sp, sp, #80
    pop     {r4-r8, pc}
    .ltorg

/* ============================================================================
 * TEST 3: MCRS v3 0x70 / 0xE0 Peer Data TX -> RX -> Auto-ACK -> Sync Roundtrip
 * ============================================================================ */
    .type test_3_mcrs_peer_data, %function
    .thumb_func
test_3_mcrs_peer_data:
    push    {r4-r8, lr}
    sub     sp, sp, #80

    /* 1. MCRS SUB_INFO ([0x70, 0x00]) -> [0x70, 0x00, 3, ...] */
    movs    r0, #MCRS_OPCODE;   strb r0, [sp, #0]
    movs    r0, #MCRS_SUB_INFO; strb r0, [sp, #1]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #2; bl send_cmd
    cmp     r0, #19; blo .Lt3_fail
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #MCRS_OPCODE;   bne .Lt3_fail
    ldrb    r0, [r5, #4]; cmp r0, #MCRS_SUB_INFO; bne .Lt3_fail
    ldrb    r0, [r5, #5]; cmp r0, #MCRS_VERSION;  bne .Lt3_fail

    /* 2. MCRS SUB_SEND_PEER_DATA ([0x70, 0x01, attempt=2, ts4, pub6(Alice), app_id=0xBEEF, "PING"]) */
    movs    r0, #MCRS_OPCODE;             strb r0, [sp, #0]
    movs    r0, #MCRS_SUB_SEND_PEER_DATA; strb r0, [sp, #1]
    movs    r0, #2;                       strb r0, [sp, #2]
    ldr     r0, =0x12345678;              str  r0, [sp, #3]
    add     r0, sp, #7
    ldr     r1, =t_node_b; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #6; bl memcpy_b
    movs    r0, #0xEF; strb r0, [sp, #13]
    movs    r0, #0xBE; strb r0, [sp, #14]
    movs    r0, #'P';  strb r0, [sp, #15]
    movs    r0, #'I';  strb r0, [sp, #16]
    movs    r0, #'N';  strb r0, [sp, #17]
    movs    r0, #'G';  strb r0, [sp, #18]
    ldr     r0, =t_node_a
    mov     r1, sp
    movs    r2, #19
    bl      send_cmd
    cmp     r0, #14; bne .Lt3_fail
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #MCRS_OPCODE;             bne .Lt3_fail
    ldrb    r0, [r5, #4]; cmp r0, #MCRS_SUB_SEND_PEER_DATA; bne .Lt3_fail
    ldr     r8, [r5, #6]               /* save expected 4B ACK */

    /* Deliver g_comp_tx_pkt to Alice (t_node_b) -> [0x3E, 2, 0, 0xE0, 0x03] + auto-ACK! */
    ldr     r0, =t_pkt1; ldr r1, =g_comp_tx_pkt; movw r2, #PKT_STRUCT_SIZE; bl memcpy_b
    ldr     r0, =t_pkt2; movw r1, #PKT_STRUCT_SIZE; bl memzero
    ldr     r0, =t_node_b
    ldr     r1, =t_pkt1
    ldr     r2, =t_push
    ldr     r3, =t_pkt2
    bl      mc_companion_rx_packet
    cmp     r0, #5; bne .Lt3_fail
    ldr     r5, =t_push
    ldrb    r0, [r5, #3]; cmp r0, #MCRS_PUSH_OPCODE;            bne .Lt3_fail
    ldrb    r0, [r5, #4]; cmp r0, #MCRS_SUB_PEER_DATA_WAITING; bne .Lt3_fail

    /* Verify auto-ACK built, g_ui_msg_count untouched (== 2), normal msgq empty */
    ldr     r1, =t_pkt2; ldrh r0, [r1, #PKT_OFF_PAYLOAD_LEN]; cmp r0, #4; bne .Lt3_fail
    ldr     r0, =g_ui_msg_count; ldr r0, [r0]; cmp r0, #2; bne .Lt3_fail

    movs    r0, #CMD_SYNC_NEXT_MESSAGE; strb r0, [sp, #0]
    ldr     r0, =t_node_b; mov r1, sp; movs r2, #1; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_NO_MORE_MSGS; bne .Lt3_fail

    /* 3. Pop via SUB_SYNC_PEER_DATA ([0x70, 0x02]) -> 17B header + 4B "PING" = 21B (+3 = 24B) */
    movs    r0, #MCRS_OPCODE;             strb r0, [sp, #0]
    movs    r0, #MCRS_SUB_SYNC_PEER_DATA; strb r0, [sp, #1]
    ldr     r0, =t_node_b; mov r1, sp; movs r2, #2; bl send_cmd
    cmp     r0, #24; bne .Lt3_fail
    ldr     r5, =t_out
    ldrb    r0, [r5, #3];  cmp r0, #MCRS_OPCODE;             bne .Lt3_fail
    ldrb    r0, [r5, #4];  cmp r0, #MCRS_SUB_SYNC_PEER_DATA; bne .Lt3_fail
    ldrb    r0, [r5, #17]; cmp r0, #0xEF;                    bne .Lt3_fail
    ldrb    r0, [r5, #18]; cmp r0, #0xBE;                    bne .Lt3_fail
    ldrb    r0, [r5, #19]; cmp r0, #4;                       bne .Lt3_fail
    ldrb    r0, [r5, #20]; cmp r0, #'P';                     bne .Lt3_fail
    ldrb    r0, [r5, #23]; cmp r0, #'G';                     bne .Lt3_fail

    /* Queue now empty -> [0x70, 0x02] (5 bytes total) */
    ldr     r0, =t_node_b; mov r1, sp; movs r2, #2; bl send_cmd
    cmp     r0, #5; bne .Lt3_fail

    /* Deliver auto-ACK back to Bob (t_node_a) -> PUSH_CODE_SEND_CONFIRMED (0x82) */
    ldr     r0, =t_node_a; ldr r1, =t_pkt2; ldr r2, =t_push; ldr r3, =t_pkt3
    bl      mc_companion_rx_packet
    cmp     r0, #12; bne .Lt3_fail
    ldr     r5, =t_push
    ldrb    r0, [r5, #3]; cmp r0, #PUSH_CODE_SEND_CONFIRMED; bne .Lt3_fail
    ldr     r0, [r5, #4]; cmp r0, r8;                        bne .Lt3_fail

    movs    r0, #1
    b       .Lt3_done
.Lt3_fail:
    movs    r0, #0
.Lt3_done:
    ldr     r1, =.Lt3_name
    bl      report_test
    add     sp, sp, #80
    pop     {r4-r8, pc}
    .ltorg

/* ============================================================================
 * TEST 4: Companion v14 Commands (ADVERT -> 0x80, GET_ADVERT_PATH=42, EXPORT=17 /
 *         REMOVE=15 / IMPORT=18 / SHARE=16, SIGN=33..35, PRIVKEY=23..24, CLI=66)
 * ============================================================================ */
    .type test_4_companion_v14_cmds, %function
    .thumb_func
test_4_companion_v14_cmds:
    push    {r4-r8, lr}
    sub     sp, sp, #80

    ldr     r0, =t_node_r
    ldr     r1, =.Lseed_r
    ldr     r2, =.Ls_rptr
    movs    r3, #MC_ADV_TYPE_REPEATER
    bl      init_node

    /* Build signed ADVERT from Rptr1 with 2-hop flood path [0x77, 0x88] */
    ldr     r0, =t_node_r
    ldr     r1, =t_pkt1
    bl      mc_advert_build_packet
    cmp     r0, #0; beq .Lt4_fail
    ldr     r4, =t_pkt1
    movs    r0, #2;    strb r0, [r4, #PKT_OFF_PATH_LEN]
    movs    r0, #0x77; strb r0, [r4, #(PKT_OFF_PATH+0)]
    movs    r0, #0x88; strb r0, [r4, #(PKT_OFF_PATH+1)]

    /* Receive ADVERT on Node A -> PUSH_CODE_ADVERT (0x80), 36B frame */
    ldr     r0, =t_node_a; mov r1, r4; ldr r2, =t_push; ldr r3, =t_pkt2
    bl      mc_companion_rx_packet
    cmp     r0, #36; bne .Lt4_fail
    ldr     r5, =t_push
    ldrb    r0, [r5, #3]; cmp r0, #PUSH_CODE_ADVERT; bne .Lt4_fail

    /* CMD_GET_ADVERT_PATH (42): [42, 0, pub32] -> [22, recv_ts(4B), path_len=2, 0x77, 0x88] */
    movs    r0, #CMD_GET_ADVERT_PATH; strb r0, [sp, #0]
    movs    r0, #0;                   strb r0, [sp, #1]
    add     r0, sp, #2
    ldr     r1, =t_node_r; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #32; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #34; bl send_cmd
    cmp     r0, #11; bne .Lt4_fail
    ldr     r5, =t_out
    ldrb    r0, [r5, #3];  cmp r0, #RESP_CODE_ADVERT_PATH; bne .Lt4_fail
    ldrb    r0, [r5, #8];  cmp r0, #2;                     bne .Lt4_fail
    ldrb    r0, [r5, #9];  cmp r0, #0x77;                  bne .Lt4_fail
    ldrb    r0, [r5, #10]; cmp r0, #0x88;                  bne .Lt4_fail

    /* CMD_EXPORT_CONTACT (17) for Rptr1 -> RESP_CODE_EXPORT_CONTACT (11) */
    movs    r0, #CMD_EXPORT_CONTACT; strb r0, [sp, #0]
    add     r0, sp, #1
    ldr     r1, =t_node_r; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #32; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #33; bl send_cmd
    cmp     r0, #105; blo .Lt4_fail
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_EXPORT_CONTACT; bne .Lt4_fail
    subs    r7, r0, r0              /* r7 = raw advert len */
    ldrh    r7, [r5, #1]
    subs    r7, r7, #1              /* exclude resp code */
    ldr     r0, =t_blob; adds r1, r5, #4; mov r2, r7; bl memcpy_b

    /* CMD_REMOVE_CONTACT (15) -> OK, then GET_CONTACT_BY_KEY (30) -> NOT_FOUND */
    movs    r0, #CMD_REMOVE_CONTACT; strb r0, [sp, #0]
    add     r0, sp, #1
    ldr     r1, =t_node_r; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #32; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #33; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt4_fail

    movs    r0, #CMD_GET_CONTACT_BY_KEY; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #33; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_ERR;      bne .Lt4_fail
    ldrb    r0, [r5, #4]; cmp r0, #ERR_CODE_NOT_FOUND; bne .Lt4_fail

    /* CMD_IMPORT_CONTACT (18) from exported raw packet -> OK, then GET_CONTACT_BY_KEY -> CONTACT (3) */
    ldr     r0, =t_blob
    mov     r2, r7
    /* Build [18, raw...] in t_push */
    ldr     r6, =t_push
    movs    r0, #CMD_IMPORT_CONTACT; strb r0, [r6, #0]
    adds    r0, r6, #1; ldr r1, =t_blob; mov r2, r7; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, r6; adds r2, r7, #1; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt4_fail

    movs    r0, #CMD_GET_CONTACT_BY_KEY; strb r0, [sp, #0]
    add     r0, sp, #1
    ldr     r1, =t_node_r; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #32; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #33; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_CONTACT; bne .Lt4_fail

    /* CMD_SHARE_CONTACT (16) -> OK, builds zero-hop flood ADVERT in g_comp_tx_pkt */
    movs    r0, #CMD_SHARE_CONTACT; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #33; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt4_fail
    ldr     r4, =g_comp_tx_pkt
    ldrb    r0, [r4, #PKT_OFF_HEADER]; cmp r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); bne .Lt4_fail
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]; cmp r0, #0; bne .Lt4_fail

    /* CMD_SIGN_START (33) -> SIGN_DATA (34) -> SIGN_FINISH (35) + Ed25519 verify */
    movs    r0, #CMD_SIGN_START; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #1; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_SIGN_START; bne .Lt4_fail

    movs    r0, #CMD_SIGN_DATA; strb r0, [sp, #0]
    add     r0, sp, #1; ldr r1, =.Ls_sign_msg; movs r2, #11; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #12; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt4_fail

    movs    r0, #CMD_SIGN_FINISH; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #1; bl send_cmd
    cmp     r0, #68; bne .Lt4_fail
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_SIGNATURE; bne .Lt4_fail
    ldr     r0, =t_node_a; adds r0, r0, #NODE_OFF_PUB_KEY
    ldr     r1, =.Ls_sign_msg
    movs    r2, #11
    adds    r3, r5, #4
    bl      mc_ed25519_verify
    cmp     r0, #1; bne .Lt4_fail

    /* CMD_EXPORT_PRIVATE_KEY (23) -> 64B -> CMD_IMPORT_PRIVATE_KEY (24) */
    movs    r0, #CMD_EXPORT_PRIVATE_KEY; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #1; bl send_cmd
    cmp     r0, #68; bne .Lt4_fail
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_PRIVATE_KEY; bne .Lt4_fail
    movs    r0, #CMD_IMPORT_PRIVATE_KEY; strb r0, [sp, #0]
    add     r0, sp, #1; adds r1, r5, #4; movs r2, #64; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #65; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt4_fail

    /* CMD_RUN_CLI_COMMAND (66): "01|ver" -> [29, "01|v1.18.0-asm"] */
    movs    r0, #CMD_RUN_CLI_COMMAND; strb r0, [sp, #0]
    add     r0, sp, #1; ldr r1, =.Ls_cli_in; movs r2, #6; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #7; bl send_cmd
    cmp     r0, #18; blo .Lt4_fail
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_CLI_REPLY; bne .Lt4_fail
    adds    r0, r5, #4; ldr r1, =.Ls_cli_exp; movs r2, #14; bl memeq
    cmp     r0, #0; beq .Lt4_fail

    movs    r0, #1
    b       .Lt4_done
.Lt4_fail:
    movs    r0, #0
.Lt4_done:
    ldr     r1, =.Lt4_name
    bl      report_test
    add     sp, sp, #80
    pop     {r4-r8, pc}
    .ltorg

/* ============================================================================
 * TEST 5: Repeater Over-the-Air Login, Status, Telemetry, Discovery, Control,
 *         Trace & Raw Custom Push Codes (0x84..0x8E)
 * ============================================================================ */
    .type test_5_repeater_air_and_pushes, %function
    .thumb_func
test_5_repeater_air_and_pushes:
    push    {r4-r8, lr}
    sub     sp, sp, #80

    /* Set admin password "secret" on t_node_r */
    ldr     r0, =t_node_r; adds r0, r0, #NODE_OFF_ADMIN_PASS
    ldr     r1, =.Ls_pass_adm; movs r2, #7; bl memcpy_b

    /* 1. CMD_SEND_LOGIN (26): [26, rptr_pub32, "secret"] -> mc_repeater_rx_admin_pkt -> 0x85 */
    movs    r0, #CMD_SEND_LOGIN; strb r0, [sp, #0]
    add     r0, sp, #1; ldr r1, =t_node_r; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #32; bl memcpy_b
    add     r0, sp, #33; ldr r1, =.Ls_pass_adm; movs r2, #6; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #39; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt5_fail

    ldr     r0, =t_node_r; ldr r1, =g_comp_tx_pkt; ldr r2, =t_pkt2; movs r3, #0
    bl      mc_repeater_rx_admin_pkt
    cmp     r0, #1; bne .Lt5_fail

    ldr     r0, =t_node_a; ldr r1, =t_pkt2; ldr r2, =t_push; ldr r3, =t_pkt3
    bl      mc_companion_rx_packet
    cmp     r0, #5; blo .Lt5_fail
    ldr     r5, =t_push; ldrb r0, [r5, #3]; cmp r0, #PUSH_CODE_LOGIN_SUCCESS; bne .Lt5_fail

    /* CMD_HAS_CONNECTION (28) -> OK */
    movs    r0, #CMD_HAS_CONNECTION; strb r0, [sp, #0]
    add     r0, sp, #1; ldr r1, =t_node_r; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #32; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #33; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt5_fail

    /* 2. CMD_SEND_STATUS_REQ (27) -> mc_repeater_rx_admin_pkt -> PUSH_CODE_STATUS_RESPONSE (0x87) */
    movs    r0, #CMD_SEND_STATUS_REQ; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #33; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt5_fail

    ldr     r0, =t_node_r; ldr r1, =g_comp_tx_pkt; ldr r2, =t_pkt2; movs r3, #0
    bl      mc_repeater_rx_admin_pkt
    cmp     r0, #1; bne .Lt5_fail

    /* Note: flood REQ returns MC_PT_PATH(embedded RESPONSE); if path updated first, rx_packet
       processes embedded RESPONSE or emits 0x87 directly when out_path matched. Let's check! */
    ldr     r4, =t_pkt2
    movs    r0, #((MC_PT_RESPONSE << 2) | MC_ROUTE_DIRECT)
    /* Or pass t_pkt2 directly: on 0-hop flood, repeater wraps in MC_PT_PATH which updates path AND dispatches embedded RESPONSE! */
    ldr     r0, =t_node_a; ldr r1, =t_pkt2; ldr r2, =t_push; ldr r3, =t_pkt3
    bl      mc_companion_rx_packet
    cmp     r0, #5; blo .Lt5_fail
    ldr     r5, =t_push; ldrb r0, [r5, #3]; cmp r0, #PUSH_CODE_STATUS_RESPONSE; bne .Lt5_fail

    /* 3. CMD_SEND_TELEMETRY_REQ (39): Self ([39, 0, 0, 0]) -> 0x8B, and Remote ([39, 0,0,0, pub32]) -> 0x8B */
    movs    r0, #CMD_SEND_TELEMETRY_REQ; strb r0, [sp, #0]
    movs    r0, #0; strb r0, [sp, #1]; strb r0, [sp, #2]; strb r0, [sp, #3]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #4; bl send_cmd
    cmp     r0, #15; bne .Lt5_fail
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #PUSH_CODE_TELEMETRY_RESPONSE; bne .Lt5_fail

    add     r0, sp, #4; ldr r1, =t_node_r; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #32; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #36; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt5_fail
    ldr     r0, =t_node_r; ldr r1, =g_comp_tx_pkt; ldr r2, =t_pkt2; movs r3, #0
    bl      mc_repeater_rx_admin_pkt
    cmp     r0, #1; bne .Lt5_fail
    ldr     r0, =t_node_a; ldr r1, =t_pkt2; ldr r2, =t_push; ldr r3, =t_pkt3
    bl      mc_companion_rx_packet
    ldr     r5, =t_push; ldrb r0, [r5, #3]; cmp r0, #PUSH_CODE_TELEMETRY_RESPONSE; bne .Lt5_fail

    /* CMD_LOGOUT (29) -> OK, then HAS_CONNECTION -> ERR */
    movs    r0, #CMD_LOGOUT; strb r0, [sp, #0]
    add     r0, sp, #1; ldr r1, =t_node_r; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #32; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #33; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt5_fail
    movs    r0, #CMD_HAS_CONNECTION; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #33; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_ERR; bne .Lt5_fail

    /* 4. CMD_SEND_CONTROL_DATA (55): [55, 0x80(DISCOVER_REQ), 0xFF, 0x11,0x22,0x33,0x44] -> 0x92 -> 0x8E */
    movs    r0, #CMD_SEND_CONTROL_DATA; strb r0, [sp, #0]
    movs    r0, #0x80; strb r0, [sp, #1]
    movs    r0, #0xFF; strb r0, [sp, #2]
    ldr     r0, =0x44332211; str r0, [sp, #3]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #7; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt5_fail

    ldr     r0, =t_node_r; ldr r1, =g_comp_tx_pkt; ldr r2, =t_pkt2; movs r3, #0
    bl      mc_repeater_rx_admin_pkt
    cmp     r0, #1; bne .Lt5_fail

    ldr     r0, =t_node_a; ldr r1, =t_pkt2; ldr r2, =t_push; ldr r3, =t_pkt3
    bl      mc_companion_rx_packet
    cmp     r0, #10; blo .Lt5_fail
    ldr     r5, =t_push; ldrb r0, [r5, #3]; cmp r0, #PUSH_CODE_CONTROL_DATA; bne .Lt5_fail

    /* 5. CMD_SEND_TRACE_PATH (36): [36, tag4, auth4, flags=0, hop0=0x55] -> RX at end -> 0x89 */
    movs    r0, #CMD_SEND_TRACE_PATH; strb r0, [sp, #0]
    ldr     r0, =0xAABBCCDD; str r0, [sp, #1]
    ldr     r0, =0x01020304; str r0, [sp, #5]
    movs    r0, #0;          strb r0, [sp, #9]
    movs    r0, #0x55;       strb r0, [sp, #10]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #11; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt5_fail

    ldr     r4, =g_comp_tx_pkt
    movs    r0, #1;    strb r0, [r4, #PKT_OFF_PATH_LEN]  /* 1 hop completed */
    movs    r0, #0x14; strb r0, [r4, #(PKT_OFF_PATH+0)]  /* hop SNR */
    ldr     r0, =t_node_b; mov r1, r4; ldr r2, =t_push; ldr r3, =t_pkt3
    bl      mc_companion_rx_packet
    cmp     r0, #10; blo .Lt5_fail
    ldr     r5, =t_push; ldrb r0, [r5, #3]; cmp r0, #PUSH_CODE_TRACE_DATA; bne .Lt5_fail

    /* 6. CMD_SEND_RAW_DATA (25): [25, path_len=0, 'R','A','W','!'] -> RX -> 0x84 */
    movs    r0, #CMD_SEND_RAW_DATA; strb r0, [sp, #0]
    movs    r0, #0;   strb r0, [sp, #1]
    movs    r0, #'R'; strb r0, [sp, #2]
    movs    r0, #'A'; strb r0, [sp, #3]
    movs    r0, #'W'; strb r0, [sp, #4]
    movs    r0, #'!'; strb r0, [sp, #5]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #6; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt5_fail

    ldr     r0, =t_node_b; ldr r1, =g_comp_tx_pkt; ldr r2, =t_push; ldr r3, =t_pkt3
    bl      mc_companion_rx_packet
    cmp     r0, #11; bne .Lt5_fail
    ldr     r5, =t_push
    ldrb    r0, [r5, #3]; cmp r0, #PUSH_CODE_RAW_DATA; bne .Lt5_fail
    ldrb    r0, [r5, #7]; cmp r0, #'R';                bne .Lt5_fail

    movs    r0, #1
    b       .Lt5_done
.Lt5_fail:
    movs    r0, #0
.Lt5_done:
    ldr     r1, =.Lt5_name
    bl      report_test
    add     sp, sp, #80
    pop     {r4-r8, pc}
    .ltorg

/* ============================================================================
 * TEST 6: OTA UI Confirmation Prompt, Reject/Accept & Live Progress Globals
 * ============================================================================ */
    .type test_6_ota_ui_prompt_and_progress, %function
    .thumb_func
test_6_ota_ui_prompt_and_progress:
    push    {r4-r8, lr}
    sub     sp, sp, #80

    ldr     r0, =t_ota_sess; movw r1, #4096; bl memzero
    ldr     r0, =t_ota_img;  movs r1, #128;  bl memzero
    ldr     r0, =t_ota_env;  movs r1, #128;  bl memzero

    ldr     r0, =t_ota_sess
    ldr     r1, =.Lota_vt_esp
    ldr     r2, =t_ota_slot
    bl      mc_ota_init

    /* Build valid 128-byte ESP32-S3 image: [0xE9, seg=1, ..., chip=0x0009@12, hash_appended=1@23, sha256@96..127] */
    ldr     r4, =t_ota_img
    movs    r0, #0xE9; strb r0, [r4, #0]
    movs    r0, #1;    strb r0, [r4, #1]
    movs    r0, #0x09; strb r0, [r4, #12]
    movs    r0, #0x00; strb r0, [r4, #13]
    movs    r0, #1;    strb r0, [r4, #23]
    mov     r0, r4
    movs    r1, #96
    adds    r2, r4, #96
    bl      mc_sha256
    mov     r0, r4
    movs    r1, #128
    ldr     r2, =t_ota_sha
    bl      mc_sha256

    /* Build 64B unsigned MCFW v1 manifest ("v2.0.0-ota", len=10, n_sigs=0) in t_ota_env[5..68]
     * preceded by [off=0 u16, total=64 u16, piece_len=64 u8] at t_ota_env[0..4] */
    ldr     r5, =t_ota_env
    movs    r0, #0;   strh r0, [r5, #0]
    movs    r0, #64;  strh r0, [r5, #2]
    movs    r0, #64;  strb r0, [r5, #4]
    adds    r6, r5, #5
    movs    r0, #'M'; strb r0, [r6, #0]
    movs    r0, #'C'; strb r0, [r6, #1]
    movs    r0, #'F'; strb r0, [r6, #2]
    movs    r0, #'W'; strb r0, [r6, #3]
    movs    r0, #1;   strb r0, [r6, #4]
    movs    r0, #1;   strb r0, [r6, #5]
    movs    r0, #2;   strb r0, [r6, #6]
    movs    r0, #0;   strb r0, [r6, #7]
    movs    r0, #29;  str  r0, [r6, #8]
    movs    r0, #128; str  r0, [r6, #12]
    adds    r0, r6, #16; ldr r1, =t_ota_sha; movs r2, #32; bl memcpy_b
    ldr     r0, =1735689600; str r0, [r6, #48]
    movs    r0, #10;  strb r0, [r6, #52]
    adds    r0, r6, #53; ldr r1, =.Ls_ota_ver; movs r2, #10; bl memcpy_b
    movs    r0, #0;   strb r0, [r6, #63]

    /* Enable interactive OTA confirmation prompt */
    ldr     r0, =g_ui_ota_prompt_en; movs r1, #1; str r1, [r0]
    ldr     r0, =g_ui_ota_decision;  movs r1, #0; str r1, [r0]
    ldr     r0, =g_ui_ota_state;     movs r1, #0; str r1, [r0]

    /* 1. Send REQ_TYPE_OTA_MANIFEST (0xF5) -> g_ui_ota_state == PROMPT, g_ui_ota_ver == "v2.0.0-ota" */
    sub     sp, sp, #8
    movs    r0, #64; str r0, [sp, #0]
    movs    r0, #0;  ldr r0, =t_out; str r0, [sp, #0]
    /* Wait: ARM mc_ota_handle_req(s, req_type, in, in_len, out, out_cap):
     * r0=s, r1=req_type, r2=in, r3=in_len, [sp+0]=out, [sp+4]=out_cap! */
    ldr     r0, =t_out; str r0, [sp, #0]
    movs    r0, #64;    str r0, [sp, #4]
    ldr     r0, =t_ota_sess
    movs    r1, #REQ_TYPE_OTA_MANIFEST
    ldr     r2, =t_ota_env
    movs    r3, #69
    bl      mc_ota_handle_req
    add     sp, sp, #8
    cmp     r0, #3; bne .Lt6_fail
    ldr     r1, =t_out; ldrb r0, [r1, #0]; cmp r0, #OTA_ERR_OK; bne .Lt6_fail

    ldr     r0, =g_ui_ota_state; ldr r0, [r0]; cmp r0, #OTA_UI_PROMPT; bne .Lt6_fail
    ldr     r0, =g_ui_ota_total; ldr r0, [r0]; cmp r0, #128;           bne .Lt6_fail
    ldr     r0, =g_ui_ota_ver;   ldr r1, =.Ls_ota_ver; movs r2, #11; bl memeq
    cmp     r0, #0; beq .Lt6_fail

    /* Build 38B OTA_BEGIN payload [size=128 u32, sha256 32B, chunk_size=64 u16] in t_in */
    ldr     r5, =t_in
    movs    r0, #128; str r0, [r5, #0]
    adds    r0, r5, #4; ldr r1, =t_ota_sha; movs r2, #32; bl memcpy_b
    movs    r0, #64;  strh r0, [r5, #36]

    /* 2. Before user decision (NONE), OTA_BEGIN must be gated & keep PROMPT */
    sub     sp, sp, #8
    ldr     r0, =t_out; str r0, [sp, #0]
    movs    r0, #64;    str r0, [sp, #4]
    ldr     r0, =t_ota_sess; movs r1, #REQ_TYPE_OTA_BEGIN; ldr r2, =t_in; movs r3, #38
    bl      mc_ota_handle_req
    add     sp, sp, #8
    ldr     r1, =t_out; ldrb r0, [r1, #0]; cmp r0, #OTA_ERR_OK; beq .Lt6_fail
    ldr     r0, =g_ui_ota_state; ldr r0, [r0]; cmp r0, #OTA_UI_PROMPT; bne .Lt6_fail

    /* 3. User clicks REJECT -> OTA_BEGIN rejected and resets state to IDLE (0) */
    ldr     r0, =g_ui_ota_decision; movs r1, #OTA_DECISION_REJECT; str r1, [r0]
    sub     sp, sp, #8
    ldr     r0, =t_out; str r0, [sp, #0]
    movs    r0, #64;    str r0, [sp, #4]
    ldr     r0, =t_ota_sess; movs r1, #REQ_TYPE_OTA_BEGIN; ldr r2, =t_in; movs r3, #38
    bl      mc_ota_handle_req
    add     sp, sp, #8
    ldr     r1, =t_out; ldrb r0, [r1, #0]; cmp r0, #OTA_ERR_OK; beq .Lt6_fail
    ldr     r0, =g_ui_ota_state;    ldr r0, [r0]; cmp r0, #OTA_UI_IDLE; bne .Lt6_fail
    ldr     r0, =g_ui_ota_decision; ldr r0, [r0]; cmp r0, #0;           bne .Lt6_fail

    /* 4. Re-send MANIFEST -> PROMPT, user clicks ACCEPT -> OTA_BEGIN enters RECEIVING */
    sub     sp, sp, #8
    ldr     r0, =t_out; str r0, [sp, #0]
    movs    r0, #64;    str r0, [sp, #4]
    ldr     r0, =t_ota_sess; movs r1, #REQ_TYPE_OTA_MANIFEST; ldr r2, =t_ota_env; movs r3, #69
    bl      mc_ota_handle_req
    add     sp, sp, #8
    ldr     r0, =g_ui_ota_state; ldr r0, [r0]; cmp r0, #OTA_UI_PROMPT; bne .Lt6_fail

    ldr     r0, =g_ui_ota_decision; movs r1, #OTA_DECISION_ACCEPT; str r1, [r0]
    sub     sp, sp, #8
    ldr     r0, =t_out; str r0, [sp, #0]
    movs    r0, #64;    str r0, [sp, #4]
    ldr     r0, =t_ota_sess; movs r1, #REQ_TYPE_OTA_BEGIN; ldr r2, =t_in; movs r3, #38
    bl      mc_ota_handle_req
    add     sp, sp, #8
    cmp     r0, #3; bne .Lt6_fail
    ldr     r1, =t_out; ldrb r0, [r1, #0]; cmp r0, #OTA_ERR_OK; bne .Lt6_fail
    ldrh    r0, [r1, #1]; cmp r0, #2; bne .Lt6_fail
    ldr     r0, =g_ui_ota_state; ldr r0, [r0]; cmp r0, #OTA_UI_RECEIVING; bne .Lt6_fail

    /* 5. Send chunk 0 (64B) & chunk 1 (64B) -> verify g_ui_ota_done == 64 then 128 */
    ldr     r5, =t_in
    movs    r0, #0; strh r0, [r5, #0]
    adds    r0, r5, #2; ldr r1, =t_ota_img; movs r2, #64; bl memcpy_b
    sub     sp, sp, #8
    ldr     r0, =t_out; str r0, [sp, #0]; movs r0, #64; str r0, [sp, #4]
    ldr     r0, =t_ota_sess; movs r1, #REQ_TYPE_OTA_DATA; ldr r2, =t_in; movs r3, #66
    bl      mc_ota_handle_req
    add     sp, sp, #8
    ldr     r0, =g_ui_ota_done; ldr r0, [r0]; cmp r0, #64; bne .Lt6_fail

    ldr     r5, =t_in
    movs    r0, #1; strh r0, [r5, #0]
    adds    r0, r5, #2; ldr r1, =t_ota_img; adds r1, r1, #64; movs r2, #64; bl memcpy_b
    sub     sp, sp, #8
    ldr     r0, =t_out; str r0, [sp, #0]; movs r0, #64; str r0, [sp, #4]
    ldr     r0, =t_ota_sess; movs r1, #REQ_TYPE_OTA_DATA; ldr r2, =t_in; movs r3, #66
    bl      mc_ota_handle_req
    add     sp, sp, #8
    ldr     r0, =g_ui_ota_done; ldr r0, [r0]; cmp r0, #128; bne .Lt6_fail

    /* 6. Send REQ_TYPE_OTA_COMMIT (0xF3) -> OTA_ERR_OK + g_ui_ota_state == OTA_UI_READY (4) */
    sub     sp, sp, #8
    ldr     r0, =t_out; str r0, [sp, #0]; movs r0, #64; str r0, [sp, #4]
    ldr     r0, =t_ota_sess; movs r1, #REQ_TYPE_OTA_COMMIT; ldr r2, =t_in; movs r3, #0
    bl      mc_ota_handle_req
    add     sp, sp, #8
    cmp     r0, #1; bne .Lt6_fail
    ldr     r1, =t_out; ldrb r0, [r1, #0]; cmp r0, #OTA_ERR_OK; bne .Lt6_fail
    ldr     r0, =g_ui_ota_state; ldr r0, [r0]; cmp r0, #OTA_UI_READY; bne .Lt6_fail

    movs    r0, #1
    b       .Lt6_done
.Lt6_fail:
    movs    r0, #0
.Lt6_done:
    ldr     r1, =.Lt6_name
    bl      report_test
    add     sp, sp, #80
    pop     {r4-r8, pc}
    .ltorg

/* ============================================================================
 * TEST 7: QA Adversarial Edge Cases (40 Channels, Scope [54,0,k]/[54,1],
 *         MCRS Scoped Flood + Illegal Arg, Unique DM Reaction TS & Zero ACK,
 *         SIGN_START=9B, REPEAT_FREQ=28B, PATH_DISC=52, ANON=57, RAW_PKT=65,
 *         GET_CONTACTS=4 Iterator)
 * ============================================================================ */
    .type test_7_qa_adversarial_parity, %function
    .thumb_func
test_7_qa_adversarial_parity:
    push    {r4-r8, lr}
    sub     sp, sp, #80

    /* 1. Channel slot 39 (40th channel): SET_CHANNEL(32) + GET_CHANNEL(31) */
    mov     r0, sp; movs r1, #80; bl memzero
    movs    r0, #CMD_SET_CHANNEL; strb r0, [sp, #0]
    movs    r0, #39;              strb r0, [sp, #1]
    add     r0, sp, #2; ldr r1, =.Ls_yo; movs r2, #4; bl memcpy_b
    add     r0, sp, #34; ldr r1, =.Lchan1_sec; movs r2, #16; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #50; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt7_fail

    movs    r0, #CMD_GET_CHANNEL; strb r0, [sp, #0]
    movs    r0, #39;              strb r0, [sp, #1]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #2; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_CHANNEL_INFO; bne .Lt7_fail
    ldrb    r0, [r5, #4]; cmp r0, #39;                     bne .Lt7_fail

    /* idx=40 -> ERR_CODE_NOT_FOUND(2); data_type=0 -> ERR_CODE_ILLEGAL_ARG(6) */
    movs    r0, #CMD_SEND_CHANNEL_DATA; strb r0, [sp, #0]
    movs    r0, #40;   strb r0, [sp, #1]
    movs    r0, #0xFF; strb r0, [sp, #2]
    movs    r0, #0x0E; strb r0, [sp, #3]
    movs    r0, #0xFF; strb r0, [sp, #4]
    movs    r0, #0x42; strb r0, [sp, #5]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #6; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_ERR;      bne .Lt7_fail
    ldrb    r0, [r5, #4]; cmp r0, #ERR_CODE_NOT_FOUND; bne .Lt7_fail

    movs    r0, #39; strb r0, [sp, #1]
    movs    r0, #0;  strb r0, [sp, #3]; strb r0, [sp, #4]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #6; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_ERR;        bne .Lt7_fail
    ldrb    r0, [r5, #4]; cmp r0, #ERR_CODE_ILLEGAL_ARG; bne .Lt7_fail

    /* 2. Flood Scope [54, 0, key16] -> TC0 != 0 & TC1 == 0; [54, 1] -> unscoped FLOOD */
    movs    r0, #CMD_SET_FLOOD_SCOPE; strb r0, [sp, #0]
    movs    r0, #0;                   strb r0, [sp, #1]
    add     r0, sp, #2; ldr r1, =.Lscope_key; movs r2, #16; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #18; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt7_fail

    movs    r0, #CMD_SET_PATH_HASH_MODE; strb r0, [sp, #0]
    movs    r0, #0; strb r0, [sp, #1]
    movs    r0, #1; strb r0, [sp, #2]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #3; bl send_cmd

    movs    r0, #CMD_SEND_CHANNEL_DATA; strb r0, [sp, #0]
    movs    r0, #39;   strb r0, [sp, #1]
    movs    r0, #0xFF; strb r0, [sp, #2]
    movs    r0, #0x0E; strb r0, [sp, #3]
    movs    r0, #0xFF; strb r0, [sp, #4]
    movs    r0, #0x42; strb r0, [sp, #5]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #6; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt7_fail
    ldr     r4, =g_comp_tx_pkt
    ldrb    r0, [r4, #PKT_OFF_HEADER]; cmp r0, #((MC_PT_GRP_DATA << 2) | MC_ROUTE_TRANSPORT_FLOOD); bne .Lt7_fail
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]; cmp r0, #0x40; bne .Lt7_fail
    ldrh    r0, [r4, #PKT_OFF_TC0]; cmp r0, #0; beq .Lt7_fail
    ldrh    r0, [r4, #PKT_OFF_TC1]; cmp r0, #0; bne .Lt7_fail

    /* 3. MCRS SUB_SEND_PEER_DATA (0x70 0x01) honors active flood scope + hash mode! */
    ldr     r0, =t_node_a; ldr r1, =t_node_b; movs r2, #MC_ADV_TYPE_CHAT; movs r3, #OUT_PATH_UNKNOWN
    bl      add_contact_cmd

    movs    r0, #MCRS_OPCODE;             strb r0, [sp, #0]
    movs    r0, #MCRS_SUB_SEND_PEER_DATA; strb r0, [sp, #1]
    movs    r0, #0;                       strb r0, [sp, #2]
    ldr     r0, =0x13572468;              str  r0, [sp, #3]
    add     r0, sp, #7; ldr r1, =t_node_b; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #6; bl memcpy_b
    movs    r0, #0xEF; strb r0, [sp, #13]
    movs    r0, #0xBE; strb r0, [sp, #14]
    movs    r0, #'O';  strb r0, [sp, #15]
    movs    r0, #'K';  strb r0, [sp, #16]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #17; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #MCRS_OPCODE; bne .Lt7_fail
    ldr     r4, =g_comp_tx_pkt
    ldrb    r0, [r4, #PKT_OFF_HEADER]; cmp r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_TRANSPORT_FLOOD); bne .Lt7_fail
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]; cmp r0, #0x40; bne .Lt7_fail
    ldrh    r0, [r4, #PKT_OFF_TC0]; cmp r0, #0; beq .Lt7_fail
    ldrh    r0, [r4, #PKT_OFF_TC1]; cmp r0, #0; bne .Lt7_fail

    /* app_id == 0 -> ERR_CODE_ILLEGAL_ARG(6) */
    movs    r0, #0; strb r0, [sp, #13]; strb r0, [sp, #14]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #17; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_ERR;        bne .Lt7_fail
    ldrb    r0, [r5, #4]; cmp r0, #ERR_CODE_ILLEGAL_ARG; bne .Lt7_fail

    /* [54, 1] explicit unscoped + [61, 0, 0] */
    movs    r0, #CMD_SET_FLOOD_SCOPE; strb r0, [sp, #0]
    movs    r0, #1;                   strb r0, [sp, #1]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #2; bl send_cmd
    movs    r0, #CMD_SET_PATH_HASH_MODE; strb r0, [sp, #0]
    movs    r0, #0; strb r0, [sp, #1]; strb r0, [sp, #2]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #3; bl send_cmd

    movs    r0, #CMD_SEND_CHANNEL_DATA; strb r0, [sp, #0]
    movs    r0, #39;   strb r0, [sp, #1]
    movs    r0, #0xFF; strb r0, [sp, #2]
    movs    r0, #0x0E; strb r0, [sp, #3]
    movs    r0, #0xFF; strb r0, [sp, #4]
    movs    r0, #0x42; strb r0, [sp, #5]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #6; bl send_cmd
    ldr     r4, =g_comp_tx_pkt
    ldrb    r0, [r4, #PKT_OFF_HEADER]; cmp r0, #((MC_PT_GRP_DATA << 2) | MC_ROUTE_FLOOD); bne .Lt7_fail
    ldrh    r0, [r4, #PKT_OFF_TC0]; cmp r0, #0; bne .Lt7_fail

    /* 4. Two back-to-back DM reactions w/ same input ts4 -> ack_tag == 0 & distinct hashes! */
    movs    r0, #CMD_SEND_TXT_MSG;     strb r0, [sp, #0]
    movs    r0, #MC_TXT_TYPE_CLI_DATA; strb r0, [sp, #1]
    movs    r0, #0;                    strb r0, [sp, #2]
    ldr     r0, =1735689610;           str  r0, [sp, #3]
    add     r0, sp, #7; ldr r1, =t_node_a; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #6; bl memcpy_b
    add     r0, sp, #13; ldr r1, =.Ldm_react; movs r2, #3; bl memcpy_b
    ldr     r0, =t_node_b; mov r1, sp; movs r2, #16; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt7_fail
    ldr     r0, [r5, #5]; cmp r0, #0;              bne .Lt7_fail /* ack_tag MUST be 0! */
    ldr     r0, =g_comp_tx_pkt; ldr r1, =t_hash; bl mc_packet_hash

    ldr     r0, =t_node_b; mov r1, sp; movs r2, #16; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt7_fail
    ldr     r0, [r5, #5]; cmp r0, #0;              bne .Lt7_fail
    ldr     r0, =g_comp_tx_pkt; ldr r1, =t_ota_sha; bl mc_packet_hash
    ldr     r0, =t_hash; ldr r1, =t_ota_sha; movs r2, #8; bl memeq
    cmp     r0, #0; bne .Lt7_fail  /* hashes MUST differ! */

    /* Invalid txt_type=2 -> ERR_CODE_UNSUPPORTED_CMD(1) */
    movs    r0, #2; strb r0, [sp, #1]
    ldr     r0, =t_node_b; mov r1, sp; movs r2, #16; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_ERR;            bne .Lt7_fail
    ldrb    r0, [r5, #4]; cmp r0, #ERR_CODE_UNSUPPORTED_CMD; bne .Lt7_fail

    /* 5. SIGN_START(33)=9B, REPEAT_FREQ(60)=28B, PATH_DISC(52), ANON(57), RAW_PKT(65), GET_CONTACTS(4) */
    movs    r0, #CMD_SIGN_START; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #1; bl send_cmd
    cmp     r0, #9; bne .Lt7_fail
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_SIGN_START; bne .Lt7_fail
    ldrb    r0, [r5, #4]; cmp r0, #0;                    bne .Lt7_fail

    movs    r0, #CMD_GET_ALLOWED_REPEAT_FREQ; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #1; bl send_cmd
    cmp     r0, #28; bne .Lt7_fail
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_ALLOWED_REPEAT_FREQ; bne .Lt7_fail

    /* CMD_SEND_PATH_DISCOVERY_REQ(52): unknown key -> NOT_FOUND(2); known Rptr1 -> SENT(6) flood */
    mov     r0, sp; movs r1, #40; bl memzero
    movs    r0, #CMD_SEND_PATH_DISCOVERY_REQ; strb r0, [sp, #0]
    movs    r0, #0xEE; strb r0, [sp, #2]; strb r0, [sp, #3]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #34; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_ERR;      bne .Lt7_fail
    ldrb    r0, [r5, #4]; cmp r0, #ERR_CODE_NOT_FOUND; bne .Lt7_fail

    add     r0, sp, #2; ldr r1, =t_node_r; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #32; bl memcpy_b
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #34; bl send_cmd
    ldr     r5, =t_out
    ldrb    r0, [r5, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt7_fail
    ldrb    r0, [r5, #4]; cmp r0, #1;              bne .Lt7_fail

    /* CMD_SEND_ANON_REQ(57) & CMD_SEND_RAW_PACKET(65) */
    movs    r0, #CMD_SEND_ANON_REQ; strb r0, [sp, #0]
    add     r0, sp, #1; ldr r1, =t_node_r; adds r1, r1, #NODE_OFF_PUB_KEY; movs r2, #32; bl memcpy_b
    movs    r0, #0x01; strb r0, [sp, #33]
    movs    r0, #0x02; strb r0, [sp, #34]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #35; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt7_fail

    movs    r0, #CMD_SEND_RAW_PACKET; strb r0, [sp, #0]
    movs    r0, #0x00; strb r0, [sp, #1]  /* priority = 0 */
    movs    r0, #0x39; strb r0, [sp, #2]  /* raw_wire_pkt[0] = header */
    movs    r0, #0x00; strb r0, [sp, #3]  /* raw_wire_pkt[1] = path_len */
    movs    r0, #'Z';  strb r0, [sp, #4]  /* raw_wire_pkt[2] = payload */
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #5; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_OK; bne .Lt7_fail
    ldr     r4, =g_comp_tx_pkt; ldrb r0, [r4, #PKT_OFF_HEADER]; cmp r0, #0x39; bne .Lt7_fail

    /* CMD_GET_CONTACTS(4) + mc_companion_poll_iter_frame */
    movs    r0, #CMD_GET_CONTACTS; strb r0, [sp, #0]
    ldr     r0, =t_node_a; mov r1, sp; movs r2, #1; bl send_cmd
    ldr     r5, =t_out; ldrb r0, [r5, #3]; cmp r0, #RESP_CODE_CONTACTS_START; bne .Lt7_fail

    movs    r6, #0                  /* contact frame counter */
1:  ldr     r0, =t_out
    bl      mc_companion_poll_iter_frame
    cmp     r0, #0; beq .Lt7_fail
    ldr     r5, =t_out; ldrb r0, [r5, #3]
    cmp     r0, #RESP_CODE_END_OF_CONTACTS; beq 2f
    cmp     r0, #RESP_CODE_CONTACT; bne .Lt7_fail
    adds    r6, r6, #1
    cmp     r6, #64; blo 1b
    b       .Lt7_fail
2:  cmp     r6, #2; blo .Lt7_fail

    movs    r0, #1
    b       .Lt7_done
.Lt7_fail:
    movs    r0, #0
.Lt7_done:
    ldr     r1, =.Lt7_name
    bl      report_test
    add     sp, sp, #80
    pop     {r4-r8, pc}
    .ltorg

/* ============================================================================
 * Entry Point `_start`
 * ============================================================================ */
    .global _start
    .type _start, %function
    .thumb_func
_start:
    mov     r0, sp
    bic     r0, r0, #7
    mov     sp, r0

    ldr     r0, =.Ls_banner
    bl      sys_write_str

    bl      test_1_channel_reactions
    bl      test_2_direct_reactions_and_ui_ring
    bl      test_3_mcrs_peer_data
    bl      test_4_companion_v14_cmds
    bl      test_5_repeater_air_and_pushes
    bl      test_6_ota_ui_prompt_and_progress
    bl      test_7_qa_adversarial_parity

    ldr     r0, =t_failures
    ldr     r4, [r0]
    cbnz    r4, 1f
    ldr     r0, =.Ls_all_ok
    bl      sys_write_str
    movs    r0, #0
    b       sys_exit
1:  ldr     r0, =.Ls_any_fail
    bl      sys_write_str
    mov     r0, r4
    b       sys_exit
    .ltorg
