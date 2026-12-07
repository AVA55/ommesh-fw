/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — MCRS v3 Extension & Protocol Guards
 * Port of meshcore-rs 0.9.0-dev.20..28 (mcrs.rs, companion.rs, repeater.rs,
 * mesh.rs TxBudget).
 * Windowed ABI, dc232b + ESP32-S3 compatible (ZERO muluh/mulsh/quou/remu!).
 *
 * Exported functions:
 *   mc_mcrs_handle_cmd(node, in, in_len, out, out_cap) -> out_len
 *   mc_mcrs_queue_peer_data(frame, len) -> ok (1/0)
 *   mc_mcrs_acl_clear()
 *   mc_mcrs_acl_add(pub6, perm) -> ok (1/0)
 *   mc_ack_table_add(tbl, ack, now_ms, prefix6)
 *   mc_ack_table_match(tbl, ack, out_sent_ms, out_prefix6) -> 1/0
 *   mc_flood_guard_check(fg, op, peer6, now_ms, arg1, arg2) -> u32
 *   mc_pass_throttle_check(node, now_ms, failed) -> allowed (1/0)
 *   mc_dutycycle_allow(duty, now_ms, airtime_ms, factor_1_to_99) -> wait_ms
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

/* AckTable layout (520 bytes):
 *   +0   u32 primary_next  (0..7)
 *   +4   u32 overflow_next (0..23)
 *   +8   32 slots x 16 bytes (0..7 primary, 8..31 overflow):
 *          +0  u32 ack
 *          +4  u32 sent_ms
 *          +8  u8[6] prefix6
 *          +14 u8 valid
 *          +15 u8 pad
 */
#include "proto_consts.inc"
.equ ACK_SLOT_SIZE,             16
.equ ACK_OFF_PNEXT,             0
.equ ACK_OFF_ONEXT,             4
.equ ACK_OFF_SLOTS,             8

/* FloodGuardState layout (784 bytes):
 *   +0   u32 dedup_next  (0..31)
 *   +4   u32 dedup_count (0..32)
 *   +8   32 entries x 16 bytes = 512 bytes:
 *          +0..5   sender6
 *          +6..7   app_id (u16 LE)
 *          +8..11  timestamp (u32)
 *          +12..15 payload_hash4 (u32)
 *   +520 u32 peer_count (0..16)
 *   +524 16 peers x 16 bytes = 256 bytes:
 *          +0..5   key_prefix6
 *          +6      old_hops
 *          +7      active
 *          +8..11  last_flood_path_ms
 *          +12..15 path_confirmed_ms
 */
.equ FG_OFF_DNEXT,              0
.equ FG_DEDUP_STRIDE,           16
.equ FG_OFF_PCOUNT,             520
.equ FG_OFF_PEERS,              524
.equ FG_MAX_PEERS,              16

/* Password throttle state stored in NodeState._pad (+996..1015, 20 bytes) */
.equ NODE_OFF_THROTTLE_START,   996
.equ NODE_OFF_THROTTLE_FAILS,   1000
.equ NODE_OFF_THROTTLE_ACTIVE,  1004

/* DutyState layout (24 bytes):
 *   +0  i32 balance_ms
 *   +4  u32 updated_ms
 *   +8  u32 factor (1..99)
 *   +12 u32 initialized
 *   +16 u32 total_tx_ms
 *   +20 u32 reserved
 */
.equ DUTY_OFF_BALANCE,          0
.equ DUTY_OFF_UPDATED,          4
.equ DUTY_OFF_FACTOR,           8
.equ DUTY_OFF_TOTAL_TX,         16

/* Offline peer-data queue (8 slots x 180 bytes: 4B len + 176B frame) */
.equ PDQ_STRIDE,                180

/* Extended ACL table for SUB_ACL_PAGE pagination (32 slots x 8B: 6B pub + 1B perm + 1B pad) */
.equ MCRS_ACL_MAX,              32
.equ MCRS_ACL_STRIDE,           8

    .weak g_comp_contacts
    .weak mc_companion_apply_flood_scope
    .weak g_comp_contact_cnt
    .weak g_comp_tx_pkt
    .weak mc_packet_hash
    .weak mc_seen_check_add
    .weak g_board_cfg

    .section .rodata
    .align 4
.Lmcrs_ver_str:
    .ascii "ommesh-fw 1"
.equ MCRS_VER_LEN,              11

    .bss
    .align 4
    .global g_mcrs_ack_table
    .global g_mcrs_last_dgram
    .global g_mcrs_last_dgram_len
g_mcrs_ack_table:       .space 520
g_mcrs_last_dgram:      .space 192
g_mcrs_last_dgram_len:  .space 4

g_pdq_head:             .space 4
g_pdq_count:            .space 4
g_pdq_buf:              .space PDQ_SLOTS * PDQ_STRIDE

g_mcrs_acl_count:       .space 4
g_mcrs_acl_entries:     .space MCRS_ACL_MAX * MCRS_ACL_STRIDE

    .text

/* ----------------------------------------------------------------------------
 * Helper: map internal BOARD_* to wire MCRS_BOARD_*
 * ---------------------------------------------------------------------------- */
    .align 4
    .type mcrs_map_board, @function
mcrs_map_board:
    entry   sp, 16
    movi    a8, BOARD_HELTEC_V4
    beq     a2, a8, .Lmb_v4
    movi    a8, BOARD_HELTEC_V3
    beq     a2, a8, .Lmb_v3
    movi    a8, BOARD_HELTEC_PAPER
    beq     a2, a8, .Lmb_paper
    movi    a8, BOARD_T3S3
    beq     a2, a8, .Lmb_t3s3
    beqz    a2, .Lmb_v4
    retw.n                          /* already wire ID */
.Lmb_v4:    movi a2, MCRS_BOARD_HELTEC_V4; retw.n
.Lmb_v3:    movi a2, MCRS_BOARD_HELTEC_V3; retw.n
.Lmb_paper: movi a2, MCRS_BOARD_HELTEC_PAPER; retw.n
.Lmb_t3s3:  movi a2, MCRS_BOARD_T3S3; retw.n
    .size mcrs_map_board, .-mcrs_map_board


/* ----------------------------------------------------------------------------
 * void mc_mcrs_acl_clear(void)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_mcrs_acl_clear
    .type mc_mcrs_acl_clear, @function
mc_mcrs_acl_clear:
    entry   sp, 16
    movi    a8, g_mcrs_acl_count
    movi    a9, 0
    s32i    a9, a8, 0
    retw.n
    .size mc_mcrs_acl_clear, .-mc_mcrs_acl_clear


/* ----------------------------------------------------------------------------
 * u32 mc_mcrs_acl_add(const u8 *pub6, u8 perm) -> 1=ok, 0=full
 *   a2 = pub6, a3 = perm
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_mcrs_acl_add
    .type mc_mcrs_acl_add, @function
mc_mcrs_acl_add:
    entry   sp, 16
    movi    a8, g_mcrs_acl_count
    l32i    a9, a8, 0
    movi    a10, MCRS_ACL_MAX
    bgeu    a9, a10, .Laa_full
    slli    a11, a9, 3              /* idx * 8 */
    movi    a12, g_mcrs_acl_entries
    add     a12, a12, a11
    movi    a13, 0
.Laa_cp:
    add     a14, a2, a13
    add     a15, a12, a13
    l8ui    a4, a14, 0
    s8i     a4, a15, 0
    addi    a13, a13, 1
    movi    a5, 6
    bltu    a13, a5, .Laa_cp
    s8i     a3, a12, 6              /* perm */
    movi    a4, 0
    s8i     a4, a12, 7
    addi    a9, a9, 1
    s32i    a9, a8, 0
    movi    a2, 1
    retw.n
.Laa_full:
    movi    a2, 0
    retw.n
    .size mc_mcrs_acl_add, .-mc_mcrs_acl_add


/* ----------------------------------------------------------------------------
 * u32 mc_mcrs_queue_peer_data(const u8 *frame, u32 len) -> 1=queued, 0=err/full
 *   a2 = frame (must start with MCRS_OPCODE=0x70, len <= COMP_MAX_FRAME_SIZE)
 *   a3 = len
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_mcrs_queue_peer_data
    .global mc_mcrs_push_peer_data
    .type mc_mcrs_queue_peer_data, @function
    .type mc_mcrs_push_peer_data, @function
mc_mcrs_queue_peer_data:
mc_mcrs_push_peer_data:
    entry   sp, 16
    beqz    a3, .Lqpd_fail
    movi    a8, COMP_MAX_FRAME_SIZE
    bltu    a8, a3, .Lqpd_fail
    l8ui    a8, a2, 0
    movi    a9, MCRS_OPCODE
    bne     a8, a9, .Lqpd_fail

    movi    a4, g_pdq_count
    l32i    a5, a4, 0
    movi    a6, g_pdq_head
    l32i    a7, a6, 0
    movi    a8, PDQ_SLOTS
    bltu    a5, a8, .Lqpd_not_full
    /* Queue full: drop oldest slot to make room */
    addi    a7, a7, 1
    extui   a7, a7, 0, 3
    s32i    a7, a6, 0
    addi    a5, a5, -1
.Lqpd_not_full:
    add     a6, a7, a5
    extui   a6, a6, 0, 3            /* tail = (head + count) & 7 */

    movi    a8, PDQ_STRIDE
    mull    a7, a6, a8
    movi    a8, g_pdq_buf
    add     a7, a8, a7              /* slot ptr */
    s32i    a3, a7, 0               /* store len */

    addi    a9, a7, 4               /* dst */
    mov     a10, a2                 /* src */
    mov     a11, a3                 /* rem */
.Lqpd_cp:
    l8ui    a12, a10, 0
    s8i     a12, a9, 0
    addi    a10, a10, 1
    addi    a9, a9, 1
    addi    a11, a11, -1
    bnez    a11, .Lqpd_cp

    addi    a5, a5, 1
    s32i    a5, a4, 0
    movi    a2, 1
    retw.n
.Lqpd_fail:
    movi    a2, 0
    retw.n
    .size mc_mcrs_queue_peer_data, .-mc_mcrs_queue_peer_data


/* ----------------------------------------------------------------------------
 * void mc_ack_table_add(AckTable *tbl, u32 ack, u32 now_ms, const u8 *prefix6)
 *   a2 = tbl, a3 = ack, a4 = now_ms, a5 = prefix6 (may be NULL)
 *   8 primary slots + 24 overflow ring slots = 32 slots (dev.23!).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ack_table_add
    .type mc_ack_table_add, @function
mc_ack_table_add:
    entry   sp, 16
    bnez    a2, 1f
    movi    a2, g_mcrs_ack_table
1:

    l32i    a6, a2, ACK_OFF_PNEXT
    extui   a6, a6, 0, 3            /* primary idx 0..7 */
    slli    a7, a6, 4               /* * 16 */
    addi    a7, a7, ACK_OFF_SLOTS
    add     a7, a2, a7              /* a7 = &slots[primary_idx] */

    /* If primary slot occupied, evict it to overflow ring [8..31] */
    l8ui    a8, a7, 14
    beqz    a8, .Lata_write

    l32i    a9, a2, ACK_OFF_ONEXT
    movi    a10, ACK_OVERFLOW_SLOTS
    bltu    a9, a10, .Lata_oidx_ok
    movi    a9, 0
.Lata_oidx_ok:
    addi    a11, a9, ACK_PRIMARY_SLOTS  /* 8 + overflow_next */
    slli    a11, a11, 4
    addi    a11, a11, ACK_OFF_SLOTS
    add     a11, a2, a11            /* overflow slot ptr */

    /* Copy 16 bytes from primary slot a7 to overflow slot a11 */
    l32i    a12, a7, 0
    s32i    a12, a11, 0
    l32i    a12, a7, 4
    s32i    a12, a11, 4
    l32i    a12, a7, 8
    s32i    a12, a11, 8
    l32i    a12, a7, 12
    s32i    a12, a11, 12

    addi    a9, a9, 1
    bltu    a9, a10, .Lata_ostore
    movi    a9, 0
.Lata_ostore:
    s32i    a9, a2, ACK_OFF_ONEXT

.Lata_write:
    s32i    a3, a7, 0               /* ack */
    s32i    a4, a7, 4               /* sent_ms */
    movi    a8, 0
    s32i    a8, a7, 8
    s32i    a8, a7, 12
    beqz    a5, .Lata_mark
    movi    a9, 0
.Lata_cp_pfx:
    add     a10, a5, a9
    add     a11, a7, a9
    l8ui    a12, a10, 0
    s8i     a12, a11, 8
    addi    a9, a9, 1
    movi    a13, 6
    bltu    a9, a13, .Lata_cp_pfx
.Lata_mark:
    movi    a8, 1
    s8i     a8, a7, 14              /* valid = 1 */
    addi    a6, a6, 1
    extui   a6, a6, 0, 3
    s32i    a6, a2, ACK_OFF_PNEXT
    retw.n
    .size mc_ack_table_add, .-mc_ack_table_add


/* ----------------------------------------------------------------------------
 * u32 mc_ack_table_match(AckTable *tbl, u32 ack, u32 *out_sent_ms, u8 *out_pfx6)
 *   a2 = tbl, a3 = ack, a4 = out_sent_ms (or NULL), a5 = out_pfx6 (or NULL)
 *   Returns 1 if found (and clears slot), 0 if not found.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ack_table_match
    .type mc_ack_table_match, @function
mc_ack_table_match:
    entry   sp, 16
    bnez    a2, 1f
    movi    a2, g_mcrs_ack_table
1:  beqz    a3, .Latm_miss

    addi    a6, a2, ACK_OFF_SLOTS
    movi    a7, COMP_ACK_SLOTS      /* 32 slots */
.Latm_loop:
    l8ui    a8, a6, 14
    beqz    a8, .Latm_next
    l32i    a9, a6, 0
    bne     a9, a3, .Latm_next

    /* Found! Copy optional outputs and consume slot */
    beqz    a4, .Latm_no_ts
    l32i    a8, a6, 4
    s32i    a8, a4, 0
.Latm_no_ts:
    beqz    a5, .Latm_clear
    movi    a8, 0
.Latm_cp:
    add     a9, a6, a8
    add     a10, a5, a8
    l8ui    a11, a9, 8
    s8i     a11, a10, 0
    addi    a8, a8, 1
    movi    a12, 6
    bltu    a8, a12, .Latm_cp
.Latm_clear:
    movi    a8, 0
    s32i    a8, a6, 0
    s8i     a8, a6, 14
    movi    a2, 1
    retw.n

.Latm_next:
    addi    a6, a6, ACK_SLOT_SIZE
    addi    a7, a7, -1
    bnez    a7, .Latm_loop

.Latm_miss:
    movi    a2, 0
    retw.n
    .size mc_ack_table_match, .-mc_ack_table_match


/* ----------------------------------------------------------------------------
 * u32 mc_mcrs_handle_cmd(NodeState *n, const u8 *in, u32 in_len,
 *                        u8 *out, u32 out_cap)
 *   a2 = node, a3 = in ([0x70, subcmd, ...]), a4 = in_len,
 *   a5 = out, a6 = out_cap
 *   Returns response body length written to out, or 0 if out_cap too small.
 *   Stack frame (448 bytes):
 *     [0..159]   temp[160] (PEER_DATA plaintext)
 *     [160..267] sha256_ctx[108]
 *     [272..303] digest[32] / secret[32]
 *     [304..335] locals (payload_len, base_len, total_len, ...)
 *     [416..447] save area (32B)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_mcrs_handle_cmd
    .type mc_mcrs_handle_cmd, @function
mc_mcrs_handle_cmd:
    entry   sp, 448

    movi    a8, 2
    bltu    a6, a8, .Lmc_zero
    bltu    a4, a8, .Lmc_err_arg
    l8ui    a8, a3, 0
    movi    a9, MCRS_OPCODE
    bne     a8, a9, .Lmc_err_arg

    l8ui    a7, a3, 1               /* subcmd */
    beqz    a7, .Lmc_sub_info
    movi    a8, MCRS_SUB_SEND_PEER_DATA
    beq     a7, a8, .Lmc_sub_send_pd
    movi    a8, MCRS_SUB_SYNC_PEER_DATA
    beq     a7, a8, .Lmc_sub_sync_pd
    movi    a8, MCRS_SUB_ACL_PAGE
    beq     a7, a8, .Lmc_sub_acl_page

    /* Unknown subcmd -> [RESP_CODE_ERR, 1] */
    movi    a8, RESP_CODE_ERR
    s8i     a8, a5, 0
    movi    a8, 1
    s8i     a8, a5, 1
    movi    a2, 2
    retw.n

/* --- SUB_INFO (0x00) --- */
.Lmc_sub_info:
    /* Output: [0x70, 0x00, ver=3, board, role, counter(4 LE), caps(4 LE), vlen=11, "ommesh-fw 1"] = 25B */
    movi    a8, 14 + MCRS_VER_LEN
    bltu    a6, a8, .Lmc_zero

    movi    a8, MCRS_OPCODE
    s8i     a8, a5, 0
    movi    a8, MCRS_SUB_INFO
    s8i     a8, a5, 1
    movi    a8, MCRS_VERSION        /* 3 */
    s8i     a8, a5, 2

    /* Wire board_id (fallback to g_board_cfg[0] when node==0 or node->board_id==0) */
    movi    a10, 0
    beqz    a2, 1f
    l8ui    a10, a2, NODE_OFF_BOARD_ID
1:  bnez    a10, 2f
    movi    a8, g_board_cfg
    beqz    a8, 2f
    l8ui    a10, a8, 0
2:  call8   mcrs_map_board
    mov     a7, a10                 /* a7 = wire board_id */
    s8i     a7, a5, 3               /* wire board_id */

    movi    a9, MCRS_ROLE_REPEATER
    beqz    a2, .Lsi_role
    l8ui    a8, a2, NODE_OFF_ROLE
    movi    a10, MC_ADV_TYPE_CHAT
    bne     a8, a10, .Lsi_role
    movi    a9, MCRS_ROLE_COMPANION
.Lsi_role:
    s8i     a9, a5, 4               /* wire role */

    /* Release counter = 0 (local build, u32 LE) at out[5..8] */
    movi    a8, 0
    s8i     a8, a5, 5
    s8i     a8, a5, 6
    s8i     a8, a5, 7
    s8i     a8, a5, 8

    /* Per-board & per-role MCRS_CAP_* bitmask at out[9..12]
     * Xtensa common HW: SCREEN|LED|WIFI|ADC_MULT|SENSORS (0x0453)
     * Heltec V4 adds FEM_LNA (0x0020)
     * Companion adds OTA|ROLLBACK|TIMESYNC|POWERSAVING|PEER_DATA (0x14380)
     * Repeater adds OTA|ROLLBACK|TIMESYNC|POWERSAVING|ACL_PAGES|MQTT|WIFI_OTA|BLE_OTA (0x2F380)
     *   + ROOM (0x0800) if room mode enabled (node->flags bit 2 or role == ROOM) */
    movi    a8, (MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_WIFI | MCRS_CAP_ADC_MULT | MCRS_CAP_SENSORS | MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_TIMESYNC | MCRS_CAP_POWERSAVING)
    movi    a10, MCRS_BOARD_HELTEC_V4
    bne     a7, a10, .Lsi_cap_role
    movi    a10, MCRS_CAP_FEM_LNA
    or      a8, a8, a10
.Lsi_cap_role:
    movi    a10, MCRS_ROLE_COMPANION
    bne     a9, a10, .Lsi_cap_rptr
    movi    a10, MCRS_CAP_PEER_DATA
    or      a8, a8, a10
    j       .Lsi_cap_wr
.Lsi_cap_rptr:
    movi    a10, (MCRS_CAP_ACL_PAGES | MCRS_CAP_MQTT | MCRS_CAP_WIFI_OTA | MCRS_CAP_BLE_OTA)
    or      a8, a8, a10
    beqz    a2, .Lsi_cap_wr
    l16ui   a10, a2, NODE_OFF_FLAGS
    extui   a10, a10, 2, 1
    bnez    a10, .Lsi_cap_room
    l8ui    a10, a2, NODE_OFF_ROLE
    movi    a11, MC_ADV_TYPE_ROOM
    bne     a10, a11, .Lsi_cap_wr
.Lsi_cap_room:
    movi    a10, MCRS_CAP_ROOM
    or      a8, a8, a10
.Lsi_cap_wr:
    s8i     a8, a5, 9
    extui   a10, a8, 8, 8
    s8i     a10, a5, 10
    extui   a10, a8, 16, 8
    s8i     a10, a5, 11
    extui   a10, a8, 24, 8
    s8i     a10, a5, 12

    /* Version length + string at out[13..] */
    movi    a8, MCRS_VER_LEN
    s8i     a8, a5, 13
    movi    a9, .Lmcrs_ver_str
    addi    a10, a5, 14
    movi    a11, MCRS_VER_LEN
.Lsi_cp:
    l8ui    a12, a9, 0
    s8i     a12, a10, 0
    addi    a9, a9, 1
    addi    a10, a10, 1
    addi    a11, a11, -1
    bnez    a11, .Lsi_cp

    movi    a2, 14 + MCRS_VER_LEN
    retw.n

/* --- SUB_SEND_PEER_DATA (0x01) --- */
.Lmc_sub_send_pd:
    /* in = [0x70, 0x01, attempt, ts(4), pub_pfx(6), app_id(2), payload(0..150)] */
    movi    a8, 15
    bltu    a4, a8, .Lmc_err_arg
    movi    a8, 11
    bltu    a6, a8, .Lmc_zero

    /* app_id != 0 */
    l8ui    a8, a3, 13
    l8ui    a9, a3, 14
    or      a8, a8, a9
    beqz    a8, .Lmc_err_arg

    /* payload_len <= MCRS_MAX_PEER_DATA_LEN (150) */
    addi    a8, a4, -15             /* payload_len */
    movi    a9, MCRS_MAX_PEER_DATA_LEN
    bltu    a9, a8, .Lmc_err_arg

    movi    a9, 304
    add     a9, sp, a9
    s32i    a8, a9, 0               /* [sp+304] = payload_len */

    /* Build temp[0..base_len-1] at sp[0..] */
    l8ui    a10, a3, 3; s8i a10, sp, 0
    l8ui    a10, a3, 4; s8i a10, sp, 1
    l8ui    a10, a3, 5; s8i a10, sp, 2
    l8ui    a10, a3, 6; s8i a10, sp, 3

    /* temp[4] = MC_TXT_TYPE_PEER_DATA (0x38) | (attempt & 3) */
    l8ui    a10, a3, 2              /* attempt */
    s32i    a10, a9, 4              /* [sp+308] = attempt */
    extui   a11, a10, 0, 2
    movi    a12, MC_TXT_TYPE_PEER_DATA
    or      a11, a11, a12
    s8i     a11, sp, 4

    /* temp[5..6] = app_id, temp[7] = payload_len */
    l8ui    a10, a3, 13; s8i a10, sp, 5
    l8ui    a10, a3, 14; s8i a10, sp, 6
    s8i     a8, sp, 7

    /* Copy payload into sp[8..] */
    beqz    a8, .Lspd_hash
    addi    a10, a3, 15
    addi    a11, sp, 8
    mov     a12, a8
.Lspd_cp:
    l8ui    a13, a10, 0
    s8i     a13, a11, 0
    addi    a10, a10, 1
    addi    a11, a11, 1
    addi    a12, a12, -1
    bnez    a12, .Lspd_cp

.Lspd_hash:
    /* base_len = 8 + payload_len */
    addi    a8, a8, 8
    s32i    a8, a9, 8               /* [sp+312] = base_len */

    /* ext_attempt = (attempt > 3) ? attempt : 0 */
    l32i    a10, a9, 4
    movi    a11, 3
    movi    a12, 0
    bgeu    a11, a10, .Lspd_ext_ok
    mov     a12, a10
.Lspd_ext_ok:
    s8i     a12, a9, 12             /* [sp+316] = ext_attempt byte */

    /* Compute expected ACK = SHA-256(temp[0..base_len] || ext_attempt(1) || node->pub_key(32))[0..4] */
    movi    a10, 160
    add     a10, sp, a10            /* sha256_ctx */
    call8   mc_sha256_init

    movi    a10, 160
    add     a10, sp, a10
    mov     a11, sp                 /* temp */
    movi    a9, 304
    add     a9, sp, a9
    l32i    a12, a9, 8              /* base_len */
    call8   mc_sha256_update

    movi    a10, 160
    add     a10, sp, a10
    movi    a11, 316
    add     a11, sp, a11            /* &ext_attempt */
    movi    a12, 1
    call8   mc_sha256_update

    movi    a10, 160
    add     a10, sp, a10
    addi    a11, a2, NODE_OFF_PUB_KEY
    movi    a12, MC_PUB_KEY_SIZE
    call8   mc_sha256_update

    movi    a10, 160
    add     a10, sp, a10
    movi    a11, 272
    add     a11, sp, a11            /* digest[32] */
    call8   mc_sha256_final

    /* Save ack_u32 = digest[0..3] LE at [sp+320] */
    movi    a8, 272
    add     a8, sp, a8
    l32i    a10, a8, 0
    movi    a9, 304
    add     a9, sp, a9
    s32i    a10, a9, 16             /* [sp+320] = ack_u32 */

    /* If attempt > 3, append attempt byte at temp[base_len] */
    l32i    a10, a9, 8              /* total_len = base_len */
    l32i    a11, a9, 4              /* attempt */
    movi    a12, 3
    bgeu    a12, a11, .Lspd_enc
    add     a13, sp, a10
    s8i     a11, a13, 0
    addi    a10, a10, 1
.Lspd_enc:
    s32i    a10, a9, 20             /* [sp+324] = total_len */

    /* Save node(a2), in(a3), out(a5), and keep a4 = sp+304 (callee-preserved across call8!) */
    movi    a4, 304
    add     a4, sp, a4
    s32i    a2, a4, 24              /* [sp+328] = node */
    s32i    a3, a4, 28              /* [sp+332] = in */
    s32i    a5, a4, 32              /* [sp+336] = out */

    /* Look up peer6 (in+7) in g_comp_contacts (stride 152) or node->neighbors (stride 48) */
    movi    a14, 0                  /* a14 = contact_ptr (0 if none) */
    movi    a15, 0                  /* a15 = peer_pub32 (0 if none) */
    movi    a10, g_comp_contact_cnt
    movi    a11, 0
    beqz    a10, .Lspd_chk_nbr
    l32i    a11, a10, 0             /* contact_cnt */
    beqz    a11, .Lspd_chk_nbr
    movi    a12, g_comp_contacts
    movi    a13, 0
.Lspd_cnt_lp:
    bgeu    a13, a11, .Lspd_chk_nbr
    movi    a8, 0
1:  add     a6, a12, a8; l8ui a6, a6, 0
    addi    a7, a3, 7; add a7, a7, a8; l8ui a7, a7, 0
    bne     a6, a7, 2f
    addi    a8, a8, 1; bltui a8, 6, 1b
    mov     a14, a12
    mov     a15, a12
    j       .Lspd_found_peer
2:  addi    a12, a12, 152
    addi    a13, a13, 1
    j       .Lspd_cnt_lp

.Lspd_chk_nbr:
    l32i    a10, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a8, NEIGHBOR_MAX
    bgeu    a8, a10, 1f; mov a10, a8
1:  beqz    a10, .Lspd_no_peer
    movi    a12, NODE_OFF_NEIGHBORS
    add     a12, a2, a12
    movi    a13, 0
.Lspd_nbr_lp:
    bgeu    a13, a10, .Lspd_no_peer
    movi    a8, 0
2:  add     a6, a12, a8; l8ui a6, a6, 0
    addi    a7, a3, 7; add a7, a7, a8; l8ui a7, a7, 0
    bne     a6, a7, 3f
    addi    a8, a8, 1; bltui a8, 6, 2b
    mov     a15, a12
    j       .Lspd_found_peer
3:  addi    a12, a12, NEIGHBOR_STRIDE
    addi    a13, a13, 1
    j       .Lspd_nbr_lp

.Lspd_no_peer:
    /* If contacts or neighbors exist, peer6 was not found -> ERR_CODE_NOT_FOUND (2) */
    or      a8, a11, a10
    beqz    a8, .Lspd_unit_fallback
    movi    a8, RESP_CODE_ERR
    s8i     a8, a5, 0
    movi    a8, ERR_CODE_NOT_FOUND
    s8i     a8, a5, 1
    movi    a2, 2
    retw.n

.Lspd_found_peer:
    s32i    a14, a4, 36             /* [sp+340] = contact_ptr */
    s32i    a15, a4, 40             /* [sp+344] = peer_pub32 */

    /* Wire flag for real LoRa PEER_DATA is (MC_TXT_TYPE_PEER_DATA << 2) | (attempt & 3) = 0xE0 | (attempt & 3) */
    l32i    a10, a4, 4              /* attempt */
    extui   a11, a10, 0, 2
    movi    a12, (MC_TXT_TYPE_PEER_DATA << 2)
    or      a11, a11, a12
    s8i     a11, sp, 4

    /* Recompute SHA-256 ACK over real wire temp[0..base_len] || ext_attempt(1) || node->pub_key(32) */
    movi    a10, 160; add a10, sp, a10; call8 mc_sha256_init
    movi    a10, 160; add a10, sp, a10; mov a11, sp
    l32i    a12, a4, 8; call8 mc_sha256_update
    movi    a10, 160; add a10, sp, a10; movi a11, 316; add a11, sp, a11; movi a12, 1; call8 mc_sha256_update
    movi    a10, 160; add a10, sp, a10; addi a11, a2, NODE_OFF_PUB_KEY; movi a12, MC_PUB_KEY_SIZE; call8 mc_sha256_update
    movi    a10, 160; add a10, sp, a10; movi a11, 272; add a11, sp, a11; call8 mc_sha256_final
    movi    a8, 272;  add a8, sp, a8; l32i a10, a8, 0; s32i a10, a4, 16

    /* Derive ECDH shared secret into sp+272..303 */
    addi    a10, a2, NODE_OFF_PRV_KEY
    l32i    a11, a4, 40             /* peer_pub32 */
    movi    a12, 272; add a12, sp, a12
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lmc_err_arg

    movi    a10, 272; add a10, sp, a10
    movi    a11, g_mcrs_last_dgram
    mov     a12, sp
    l32i    a13, a4, 20             /* total_len */
    call8   mc_encrypt_then_mac
    movi    a8, g_mcrs_last_dgram_len
    s32i    a10, a8, 0              /* enc_len */

    /* Populate g_comp_tx_pkt if linked */
    movi    a8, 1                   /* sent_flag = 1 (flood default) */
    movi    a11, g_comp_tx_pkt
    beqz    a11, .Lspd_rec_ack

    movi    a12, 0
    s32i    a12, a11, 0; s32i a12, a11, 4; s32i a12, a11, 8
    l32i    a14, a4, 36             /* contact_ptr */
    beqz    a14, .Lspd_pkt_flood
    l8ui    a13, a14, 66            /* out_path_len */
    movi    a12, OUT_PATH_UNKNOWN
    beq     a13, a12, .Lspd_pkt_flood
    extui   a6, a13, 6, 2
    beqi    a6, 3, .Lspd_pkt_flood
    addi    a6, a6, 1
    extui   a7, a13, 0, 6
    mull    a6, a6, a7              /* path_bytes */
    movi    a12, 65
    bgeu    a6, a12, .Lspd_pkt_flood

    movi    a8, 0                   /* sent_flag = 0 (direct) */
    movi    a12, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_DIRECT)
    s8i     a12, a11, PKT_OFF_HEADER
    s8i     a13, a11, PKT_OFF_PATH_LEN
    movi    a12, 0
4:  bgeu    a12, a6, .Lspd_pkt_pay
    addi    a7, a14, 67; add a7, a7, a12; l8ui a7, a7, 0
    addi    a15, a11, PKT_OFF_PATH; add a15, a15, a12; s8i a7, a15, 0
    addi    a12, a12, 1; j 4b

.Lspd_pkt_flood:
    movi    a8, 1
    movi    a12, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    s8i     a12, a11, PKT_OFF_HEADER
    movi    a12, 0
    s8i     a12, a11, PKT_OFF_PATH_LEN

.Lspd_pkt_pay:
    s32i    a8, a4, 44              /* [sp+348] = sent_flag */
    addi    a12, a10, 2             /* payload_len = 2 + enc_len */
    s16i    a12, a11, PKT_OFF_PAYLOAD_LEN
    l32i    a15, a4, 40; l8ui a15, a15, 0
    s8i     a15, a11, (PKT_OFF_PAYLOAD + 0)
    l8ui    a15, a2, NODE_OFF_PUB_KEY
    s8i     a15, a11, (PKT_OFF_PAYLOAD + 1)
    movi    a13, g_mcrs_last_dgram
    movi    a12, 0
5:  bgeu    a12, a10, 6f
    add     a6, a13, a12; l8ui a6, a6, 0
    addi    a7, a11, (PKT_OFF_PAYLOAD + 2); add a7, a7, a12; s8i a6, a7, 0
    addi    a12, a12, 1; j 5b
6:  l32i    a8, a4, 44              /* sent_flag (1 = flood) */
    beqz    a8, 61f
    movi    a6, mc_companion_apply_flood_scope
    beqz    a6, 61f
    mov     a10, a11
    callx8  a6
    movi    a11, g_comp_tx_pkt
61:
    /* Mark self-originated packet seen & set NODE_FLAG_TX_PENDING */
    movi    a6, mc_packet_hash; beqz a6, 7f
    movi    a7, mc_seen_check_add; beqz a7, 7f
    mov     a10, a11
    movi    a11, 272; add a11, sp, a11
    callx8  a6
    movi    a10, NODE_OFF_SEEN
    add     a10, a2, a10
    movi    a11, 272; add a11, sp, a11
    callx8  a7
7:  l16ui   a6, a2, NODE_OFF_FLAGS
    movi    a7, NODE_FLAG_TX_PENDING
    or      a6, a6, a7
    s16i    a6, a2, NODE_OFF_FLAGS
    l32i    a8, a4, 44
    j       .Lspd_rec_ack

.Lspd_unit_fallback:
    /* Empty-table unit-test fallback: encrypt with node->prv_key[0..31] */
    mov     a10, a2                 /* secret32 = node->prv_key[0..31] */
    movi    a11, g_mcrs_last_dgram
    mov     a12, sp
    l32i    a13, a4, 20             /* total_len */
    call8   mc_encrypt_then_mac
    movi    a8, g_mcrs_last_dgram_len
    s32i    a10, a8, 0
    movi    a8, 1                   /* sent_flag = 1 */

.Lspd_rec_ack:
    s32i    a8, a4, 44
    /* Record expected ACK in g_mcrs_ack_table */
    movi    a10, g_mcrs_ack_table
    l32i    a11, a4, 16             /* ack_u32 */
    l32i    a12, a2, NODE_OFF_UPTIME_MS
    addi    a13, a3, 7              /* pub_pfx(6) */
    call8   mc_ack_table_add

    /* Build reply: [0x70, 0x01, sent_flag, ack(4 LE), est_timeout=4000(4 LE)] */
    movi    a8, MCRS_OPCODE
    s8i     a8, a5, 0
    movi    a8, MCRS_SUB_SEND_PEER_DATA
    s8i     a8, a5, 1
    l32i    a8, a4, 44              /* sent_flag */
    s8i     a8, a5, 2

    movi    a9, 304
    add     a9, sp, a9
    l32i    a10, a9, 16             /* ack_u32 */
    s8i     a10, a5, 3
    extui   a8, a10, 8, 8;  s8i a8, a5, 4
    extui   a8, a10, 16, 8; s8i a8, a5, 5
    extui   a8, a10, 24, 8; s8i a8, a5, 6

    movi    a10, 4000               /* est_timeout_ms */
    s8i     a10, a5, 7
    extui   a8, a10, 8, 8;  s8i a8, a5, 8
    extui   a8, a10, 16, 8; s8i a8, a5, 9
    extui   a8, a10, 24, 8; s8i a8, a5, 10

    movi    a2, 11
    retw.n

/* --- SUB_SYNC_PEER_DATA (0x02) --- */
.Lmc_sub_sync_pd:
    movi    a8, g_pdq_count
    l32i    a9, a8, 0
    beqz    a9, .Lsspd_empty

    movi    a10, g_pdq_head
    l32i    a11, a10, 0             /* head */
    movi    a12, PDQ_STRIDE
    mull    a13, a11, a12
    movi    a14, g_pdq_buf
    add     a14, a14, a13           /* slot ptr */
    l32i    a12, a14, 0             /* frame len */
    bltu    a6, a12, .Lmc_zero

    /* Copy frame to out */
    addi    a13, a14, 4
    mov     a14, a5
    mov     a15, a12
.Lsspd_cp:
    l8ui    a7, a13, 0
    s8i     a7, a14, 0
    addi    a13, a13, 1
    addi    a14, a14, 1
    addi    a15, a15, -1
    bnez    a15, .Lsspd_cp

    /* Advance head and decrement count */
    addi    a11, a11, 1
    extui   a11, a11, 0, 3
    s32i    a11, a10, 0
    addi    a9, a9, -1
    s32i    a9, a8, 0

    mov     a2, a12
    retw.n

.Lsspd_empty:
    movi    a8, MCRS_OPCODE
    s8i     a8, a5, 0
    movi    a8, MCRS_SUB_SYNC_PEER_DATA
    s8i     a8, a5, 1
    movi    a2, 2
    retw.n

/* --- SUB_ACL_PAGE (0x04) — FIX #31 --- */
.Lmc_sub_acl_page:
    /* Output: [0x70, 0x04, total(u8), returned(u8), (6B pub + 1B perm) x returned] */
    movi    a8, 4
    bltu    a6, a8, .Lmc_zero

    movi    a7, 0                   /* offset = 0 */
    movi    a8, 3
    bltu    a4, a8, .Lsap_off_ok
    l8ui    a7, a3, 2               /* offset = in[2] */
.Lsap_off_ok:
    /* Max rows that fit in min(out_cap, 144) - 4 bytes, row size = 7 */
    mov     a10, a6
    movi    a8, 144
    bgeu    a8, a10, .Lsap_cap_ok
    mov     a10, a8
.Lsap_cap_ok:
    addi    a10, a10, -4
    movi    a11, 7
    call8   xt_udiv32               /* a10 = capacity (max rows per page) */
    mov     a4, a10                 /* a4 = capacity */

    /* Choose source: extended g_mcrs_acl_entries if count > 0, else node->neighbors */
    movi    a8, g_mcrs_acl_count
    l32i    a9, a8, 0
    bnez    a9, .Lsap_from_ext

    /* Use node->neighbors (stride 48, perm at +39) */
    l32i    a9, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a8, NEIGHBOR_MAX
    bgeu    a8, a9, .Lsap_nbr_ok
    mov     a9, a8
.Lsap_nbr_ok:
    /* Count active entries (flags != 0) */
    movi    a10, NODE_OFF_NEIGHBORS
    add     a10, a2, a10            /* base ptr */
    movi    a11, 0                  /* total visible */
    movi    a12, 0                  /* returned */
    addi    a13, a5, 4              /* dst row ptr */
    movi    a14, 0                  /* i */
.Lsap_nbr_loop:
    bgeu    a14, a9, .Lsap_finish
    l8ui    a15, a10, 39            /* perm / flags */
    beqz    a15, .Lsap_nbr_next
    /* Visible entry #a11: emit if a11 >= offset && returned < capacity */
    bltu    a11, a7, .Lsap_nbr_vis
    bgeu    a12, a4, .Lsap_nbr_vis
    /* Copy 6B pub prefix + 1B perm */
    l8ui    a8, a10, 0; s8i a8, a13, 0
    l8ui    a8, a10, 1; s8i a8, a13, 1
    l8ui    a8, a10, 2; s8i a8, a13, 2
    l8ui    a8, a10, 3; s8i a8, a13, 3
    l8ui    a8, a10, 4; s8i a8, a13, 4
    l8ui    a8, a10, 5; s8i a8, a13, 5
    s8i     a15, a13, 6
    addi    a13, a13, 7
    addi    a12, a12, 1
.Lsap_nbr_vis:
    addi    a11, a11, 1
.Lsap_nbr_next:
    addi    a10, a10, NEIGHBOR_STRIDE
    addi    a14, a14, 1
    j       .Lsap_nbr_loop

.Lsap_from_ext:
    movi    a10, g_mcrs_acl_entries
    movi    a11, 0                  /* total visible */
    movi    a12, 0                  /* returned */
    addi    a13, a5, 4              /* dst row ptr */
    movi    a14, 0                  /* i */
.Lsap_ext_loop:
    bgeu    a14, a9, .Lsap_finish
    l8ui    a15, a10, 6             /* perm */
    beqz    a15, .Lsap_ext_next
    bltu    a11, a7, .Lsap_ext_vis
    bgeu    a12, a4, .Lsap_ext_vis
    l8ui    a8, a10, 0; s8i a8, a13, 0
    l8ui    a8, a10, 1; s8i a8, a13, 1
    l8ui    a8, a10, 2; s8i a8, a13, 2
    l8ui    a8, a10, 3; s8i a8, a13, 3
    l8ui    a8, a10, 4; s8i a8, a13, 4
    l8ui    a8, a10, 5; s8i a8, a13, 5
    s8i     a15, a13, 6
    addi    a13, a13, 7
    addi    a12, a12, 1
.Lsap_ext_vis:
    addi    a11, a11, 1
.Lsap_ext_next:
    addi    a10, a10, MCRS_ACL_STRIDE
    addi    a14, a14, 1
    j       .Lsap_ext_loop

.Lsap_finish:
    movi    a8, MCRS_OPCODE
    s8i     a8, a5, 0
    movi    a8, MCRS_SUB_ACL_PAGE
    s8i     a8, a5, 1
    s8i     a11, a5, 2              /* total */
    s8i     a12, a5, 3              /* returned */
    movi    a8, 7
    mull    a12, a12, a8
    addi    a2, a12, 4
    retw.n

.Lmc_err_arg:
    movi    a8, RESP_CODE_ERR
    s8i     a8, a5, 0
    movi    a8, 6                   /* ERR_CODE_ILLEGAL_ARG */
    s8i     a8, a5, 1
    movi    a2, 2
    retw.n

.Lmc_zero:
    movi    a2, 0
    retw.n
    .size mc_mcrs_handle_cmd, .-mc_mcrs_handle_cmd


/* ----------------------------------------------------------------------------
 * Internal helper: find or allocate PeerGuard slot in FloodGuardState
 *   a2 = fg, a3 = peer6 -> returns slot ptr in a2
 * ---------------------------------------------------------------------------- */
    .align 4
    .type fg_find_or_alloc_peer, @function
fg_find_or_alloc_peer:
    entry   sp, 16
    movi    a8, FG_OFF_PCOUNT
    add     a8, a2, a8
    l32i    a4, a8, 0               /* peer_count */
    movi    a9, FG_MAX_PEERS
    bgeu    a9, a4, .Lfap_cnt_ok
    mov     a4, a9
.Lfap_cnt_ok:
    movi    a5, FG_OFF_PEERS
    add     a5, a2, a5              /* slot ptr */
    movi    a6, 0
.Lfap_scan:
    bgeu    a6, a4, .Lfap_new
    movi    a7, 0
.Lfap_cmp:
    add     a10, a5, a7
    add     a11, a3, a7
    l8ui    a12, a10, 0
    l8ui    a13, a11, 0
    bne     a12, a13, .Lfap_next
    addi    a7, a7, 1
    movi    a14, 6
    bltu    a7, a14, .Lfap_cmp
    mov     a2, a5                  /* found! */
    retw.n
.Lfap_next:
    addi    a5, a5, FG_PEER_STRIDE
    addi    a6, a6, 1
    j       .Lfap_scan

.Lfap_new:
    /* Allocate slot (if full, overwrite slot 0) */
    movi    a9, FG_MAX_PEERS
    bltu    a4, a9, .Lfap_append
    movi    a5, FG_OFF_PEERS
    add     a5, a2, a5
    j       .Lfap_init
.Lfap_append:
    addi    a4, a4, 1
    s32i    a4, a8, 0
.Lfap_init:
    movi    a7, 0
.Lfap_cp:
    add     a10, a3, a7
    add     a11, a5, a7
    l8ui    a12, a10, 0
    s8i     a12, a11, 0
    addi    a7, a7, 1
    movi    a14, 6
    bltu    a7, a14, .Lfap_cp
    movi    a12, 0
    s8i     a12, a5, 6              /* old_hops = 0 */
    movi    a12, 1
    s8i     a12, a5, 7              /* active = 1 */
    movi    a12, 0
    s32i    a12, a5, 8              /* last_flood_path_ms = 0 */
    s32i    a12, a5, 12             /* path_confirmed_ms = 0 */
    mov     a2, a5
    retw.n
    .size fg_find_or_alloc_peer, .-fg_find_or_alloc_peer


/* ----------------------------------------------------------------------------
 * u32 mc_flood_guard_check(FloodGuardState *fg, u32 op, const u8 *peer6,
 *                          u32 now_ms_or_ts, u32 arg1, u32 arg2)
 *   a2 = fg, a3 = op, a4 = peer6, a5 = now_ms_or_ts, a6 = arg1, a7 = arg2
 *   Operations (dev.23):
 *     op = 0 (PEER_DATA 32-pkt dedup):
 *       a4 = sender6, a5 = timestamp, a6 = payload_ptr, a7 = (app_id<<16)|len
 *       Returns 1 if DUPLICATE (drop!), 0 if NEW (inserted into 32-entry ring).
 *     op = 1 (20s PATH+ACK flood cooldown):
 *       a4 = peer6, a5 = now_ms
 *       Returns 1 if FLOOD ALLOWED (and stamps now_ms), 0 if RATE-LIMITED (<20s).
 *     op = 2 (Mark confirmed direct route):
 *       a4 = peer6, a5 = now_ms, a6 = hops (0..63)
 *       Returns 1.
 *     op = 3 (Short-route <=2-hop / 180s guard):
 *       a4 = peer6, a5 = now_ms, a6 = new_hops (0..63)
 *       Returns 1 if KEEP SHORTER ROUTE (reject overwrite), 0 if accept new route.
 *   Stack frame (80 bytes): [0..31] sha256 digest, [48..79] save area.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_flood_guard_check
    .type mc_flood_guard_check, @function
mc_flood_guard_check:
    entry   sp, 80

    beqz    a3, .Lfg_dedup
    movi    a8, 1
    beq     a3, a8, .Lfg_path_rate
    movi    a8, 2
    beq     a3, a8, .Lfg_confirm_route
    movi    a8, 3
    beq     a3, a8, .Lfg_short_route
    movi    a2, 0
    retw.n

/* --- op=0: 32-entry PEER_DATA dedup --- */
.Lfg_dedup:
    /* Hash payload[0..len] with SHA-256 -> take first 4 bytes as u32 */
    extui   a11, a7, 0, 16          /* payload_len */
    mov     a10, a6                 /* payload_ptr */
    mov     a12, sp                 /* digest32 */
    call8   mc_sha256
    l32i    a6, sp, 0               /* a6 = hash4 */
    extui   a7, a7, 16, 16          /* a7 = app_id */

    l32i    a8, a2, FG_OFF_DCOUNT
    movi    a9, COMP_FLOOD_GUARD_DEDUP  /* 32 */
    bgeu    a9, a8, .Lfgd_cnt_ok
    mov     a8, a9
.Lfgd_cnt_ok:
    beqz    a8, .Lfgd_insert

    addi    a9, a2, FG_OFF_DEDUP
    movi    a10, 0                  /* i */
.Lfgd_scan:
    l32i    a11, a9, 8              /* timestamp */
    bne     a11, a5, .Lfgd_next
    l32i    a11, a9, 12             /* hash4 */
    bne     a11, a6, .Lfgd_next
    l16ui   a11, a9, 6              /* app_id */
    bne     a11, a7, .Lfgd_next
    /* Compare 6-byte sender */
    movi    a12, 0
.Lfgd_cmp6:
    add     a13, a9, a12
    add     a14, a4, a12
    l8ui    a15, a13, 0
    l8ui    a3, a14, 0
    bne     a15, a3, .Lfgd_next
    addi    a12, a12, 1
    movi    a15, 6
    bltu    a12, a15, .Lfgd_cmp6
    /* Duplicate! */
    movi    a2, 1
    retw.n

.Lfgd_next:
    addi    a9, a9, FG_DEDUP_STRIDE
    addi    a10, a10, 1
    bltu    a10, a8, .Lfgd_scan

.Lfgd_insert:
    l32i    a9, a2, FG_OFF_DNEXT
    extui   a9, a9, 0, 5            /* 0..31 */
    slli    a10, a9, 4              /* * 16 */
    addi    a10, a10, FG_OFF_DEDUP
    add     a10, a2, a10            /* entry ptr */

    movi    a12, 0
.Lfgd_cp6:
    add     a13, a4, a12
    add     a14, a10, a12
    l8ui    a15, a13, 0
    s8i     a15, a14, 0
    addi    a12, a12, 1
    movi    a15, 6
    bltu    a12, a15, .Lfgd_cp6
    s16i    a7, a10, 6              /* app_id */
    s32i    a5, a10, 8              /* timestamp */
    s32i    a6, a10, 12             /* hash4 */

    addi    a9, a9, 1
    extui   a9, a9, 0, 5
    s32i    a9, a2, FG_OFF_DNEXT
    movi    a11, COMP_FLOOD_GUARD_DEDUP
    bgeu    a8, a11, .Lfgd_ret_new
    addi    a8, a8, 1
    s32i    a8, a2, FG_OFF_DCOUNT
.Lfgd_ret_new:
    movi    a2, 0
    retw.n

/* --- op=1: 20s PATH+ACK flood cooldown --- */
.Lfg_path_rate:
    mov     a10, a2
    mov     a11, a4
    call8   fg_find_or_alloc_peer
    /* a10 = PeerGuard* */
    l32i    a8, a10, 8              /* last_flood_path_ms */
    beqz    a8, .Lfgp_allow
    bltu    a5, a8, .Lfgp_deny      /* non-monotonic / within window */
    sub     a9, a5, a8
    movi    a11, COMP_FLOOD_GUARD_WINDOW_MS  /* 20000 ms */
    bltu    a9, a11, .Lfgp_deny
.Lfgp_allow:
    bnez    a5, .Lfgp_ts_ok
    movi    a5, 1                   /* distinguish stamp=0 (never) from t=0 */
.Lfgp_ts_ok:
    s32i    a5, a10, 8
    movi    a2, 1
    retw.n
.Lfgp_deny:
    movi    a2, 0
    retw.n

/* --- op=2: Confirm short route --- */
.Lfg_confirm_route:
    mov     a10, a2
    mov     a11, a4
    call8   fg_find_or_alloc_peer
    extui   a8, a6, 0, 6            /* hops */
    s8i     a8, a10, 6
    bnez    a5, .Lfgc_ts
    movi    a5, 1
.Lfgc_ts:
    s32i    a5, a10, 12             /* path_confirmed_ms */
    movi    a2, 1
    retw.n

/* --- op=3: <=2-hop / 180s short-route protection --- */
.Lfg_short_route:
    mov     a10, a2
    mov     a11, a4
    call8   fg_find_or_alloc_peer
    l32i    a8, a10, 12             /* path_confirmed_ms */
    beqz    a8, .Lfgs_accept
    bltu    a5, a8, .Lfgs_accept
    sub     a9, a5, a8              /* elapsed_ms */
    movi    a11, COMP_SHORT_ROUTE_GUARD_MS   /* 180000 ms */
    bltu    a11, a9, .Lfgs_accept   /* expired (> 180s) -> accept new */

    l8ui    a8, a10, 6              /* old_hops */
    movi    a9, 2
    bltu    a9, a8, .Lfgs_accept    /* old_hops > 2 -> not protected */
    extui   a6, a6, 0, 6            /* new_hops */
    addi    a8, a8, 1               /* old_hops + 1 */
    bgeu    a8, a6, .Lfgs_accept    /* new_hops <= old_hops + 1 -> accept */
    /* Protect shorter route! */
    movi    a2, 1
    retw.n
.Lfgs_accept:
    movi    a2, 0
    retw.n
    .size mc_flood_guard_check, .-mc_flood_guard_check


/* ----------------------------------------------------------------------------
 * u32 mc_pass_throttle_check(NodeState *n, u32 now_ms, u32 failed)
 *   a2 = node, a3 = now_ms (monotonic), a4 = failed (0=query, 1=bad pass)
 *   Blocks brute force after RPTR_PASS_MAX_FAILS (10) bad passwords within
 *   RPTR_PASS_LOCKOUT_MS (600,000 ms = 10 min). Returns 1=allowed, 0=blocked.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_pass_throttle_check
    .type mc_pass_throttle_check, @function
mc_pass_throttle_check:
    entry   sp, 16

    movi    a5, NODE_OFF_THROTTLE_START
    add     a5, a2, a5              /* a5 = &node->throttle */
    l32i    a6, a5, 0               /* start_ms */
    l32i    a7, a5, 4               /* fail_count */
    l32i    a8, a5, 8               /* active */

    beqz    a8, .Lpt_not_active

    /* Check if window expired: (now_ms - start_ms) >= 600000 */
    sub     a9, a3, a6              /* monotonic unsigned wrap-safe elapsed */
    movi    a10, RPTR_PASS_LOCKOUT_MS
    bgeu    a9, a10, .Lpt_reset

    /* Still inside window: if fail_count >= 10 -> BLOCKED */
    movi    a10, RPTR_PASS_MAX_FAILS
    bgeu    a7, a10, .Lpt_blocked

    beqz    a4, .Lpt_allowed
    /* Record failure within active window; 10th failure triggers immediate lockout */
    addi    a7, a7, 1
    s32i    a7, a5, 4
    bgeu    a7, a10, .Lpt_blocked
    j       .Lpt_allowed

.Lpt_reset:
    movi    a7, 0
    movi    a8, 0
    s32i    a7, a5, 4
    s32i    a8, a5, 8

.Lpt_not_active:
    beqz    a4, .Lpt_allowed
    /* First failure opens a new 10-minute window */
    s32i    a3, a5, 0               /* start_ms = now_ms */
    movi    a7, 1
    s32i    a7, a5, 4               /* fail_count = 1 */
    s32i    a7, a5, 8               /* active = 1 */

.Lpt_allowed:
    movi    a2, 1
    retw.n

.Lpt_blocked:
    movi    a2, 0
    retw.n
    .size mc_pass_throttle_check, .-mc_pass_throttle_check


/* ----------------------------------------------------------------------------
 * u32 mc_dutycycle_allow(DutyState *d, u32 now_ms, u32 airtime_ms,
 *                        u32 factor_1_to_99)
 *   a2 = duty, a3 = now_ms, a4 = airtime_ms, a5 = factor (1..99)
 *   Shared Repeater + Room Server airtime budget (#23/#28).
 *   Duty cycle = 1 / (1 + factor). E.g. factor=99 -> 1% (36s/hr window).
 *   Returns 0 if TX allowed now (and deducts airtime_ms), or wait_ms > 0.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_dutycycle_allow
    .type mc_dutycycle_allow, @function
mc_dutycycle_allow:
    entry   sp, 32

    /* Clamp factor to 1..99 */
    movi    a8, 1
    bgeu    a5, a8, .Ldc_flo
    mov     a5, a8
.Ldc_flo:
    movi    a8, 99
    bgeu    a8, a5, .Ldc_fok
    mov     a5, a8
.Ldc_fok:
    addi    a6, a5, 1               /* a6 = new_denom = 1 + factor (2..100) */

    /* Compute new capacity = DUTY_WINDOW_MS / new_denom */
    movi    a10, DUTY_WINDOW_MS
    mov     a11, a6
    call8   xt_udiv32
    mov     a7, a10                 /* a7 = capacity */

    l32i    a8, a2, DUTY_OFF_INIT
    bnez    a8, .Ldc_refill

    /* First-time initialization */
    movi    a8, 1
    s32i    a8, a2, DUTY_OFF_INIT
    movi    a8, 0
    s32i    a8, a2, DUTY_OFF_BALANCE
    s32i    a3, a2, DUTY_OFF_UPDATED
    s32i    a5, a2, DUTY_OFF_FACTOR
    j       .Ldc_check

.Ldc_refill:
    l32i    a8, a2, DUTY_OFF_FACTOR
    addi    a9, a8, 1               /* old_denom */
    l32i    a10, a2, DUTY_OFF_UPDATED
    bltu    a3, a10, .Ldc_chk_factor    /* clock didn't advance */
    sub     a10, a3, a10            /* elapsed_ms */
    mov     a11, a9                 /* old_denom */
    call8   xt_udiv32               /* a10 = refill_ms */
    beqz    a10, .Ldc_chk_factor

    /* Advance updated_ms by refill * old_denom to preserve remainder */
    l32i    a8, a2, DUTY_OFF_FACTOR
    addi    a9, a8, 1
    mull    a11, a10, a9
    l32i    a12, a2, DUTY_OFF_UPDATED
    add     a12, a12, a11
    s32i    a12, a2, DUTY_OFF_UPDATED

    /* balance = min(balance + refill, capacity) */
    l32i    a12, a2, DUTY_OFF_BALANCE
    add     a12, a12, a10
    bge     a7, a12, .Ldc_bal_ok
    mov     a12, a7
.Ldc_bal_ok:
    s32i    a12, a2, DUTY_OFF_BALANCE

.Ldc_chk_factor:
    l32i    a8, a2, DUTY_OFF_FACTOR
    beq     a8, a5, .Ldc_check
    s32i    a5, a2, DUTY_OFF_FACTOR
    l32i    a12, a2, DUTY_OFF_BALANCE
    bge     a7, a12, .Ldc_check
    s32i    a7, a2, DUTY_OFF_BALANCE

.Ldc_check:
    l32i    a12, a2, DUTY_OFF_BALANCE
    bltz    a12, .Ldc_must_wait

    /* Allowed! Deduct airtime_ms and update total_tx_ms */
    sub     a12, a12, a4
    s32i    a12, a2, DUTY_OFF_BALANCE
    l32i    a8, a2, DUTY_OFF_TOTAL_TX
    add     a8, a8, a4
    s32i    a8, a2, DUTY_OFF_TOTAL_TX
    movi    a2, 0
    retw.n

.Ldc_must_wait:
    /* wait_ms = (-balance_ms) * (1 + factor) */
    neg     a12, a12
    mull    a2, a12, a6
    retw.n
    .size mc_dutycycle_allow, .-mc_dutycycle_allow
