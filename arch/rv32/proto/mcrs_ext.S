/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — MCRS v3 Extension & Protocol Guards
 * Implements:
 *   mc_mcrs_handle_cmd(NodeState *n, const u8 *in, u32 in_len,
 *                      u8 *out, u32 out_cap) -> u32 out_len
 *   mc_mcrs_queue_peer_data(const u8 *frame, u32 len) -> u32 (1=ok, 0=full)
 *   mc_mcrs_queue_reset()
 *   mc_ack_table_init(AckTable *t)
 *   mc_ack_table_add(AckTable *t, u32 ack, u32 msg_sent_ms, const u8 *pub32)
 *   mc_ack_table_match(AckTable *t, u32 ack, u32 *out_ms, u8 *out_pub32) -> u32
 *   mc_flood_guard_init(FloodGuard *fg)
 *   mc_flood_guard_peer_dup(FloodGuard *fg, const u8 *sender6, u32 ts,
 *                           u32 app_id, const u8 *pay, u32 pay_len) -> u32
 *   mc_flood_guard_path_allow(FloodGuard *fg, const u8 *peer6, u32 now_ms) -> u32
 *   mc_flood_guard_note_confirmed(FloodGuard *fg, const u8 *peer6, u32 now_ms)
 *   mc_flood_guard_keep_short(FloodGuard *fg, const u8 *peer6, u32 old_hops,
 *                             u32 new_hops, u32 now_ms) -> u32
 *   mc_flood_guard_check(FloodGuard *fg, u32 op, const u8 *peer6,
 *                        u32 a3, u32 a4, u32 a5) -> u32
 *   mc_pass_throttle_check(NodeState *n, u32 now_ms, u32 failed) -> u32
 *   mc_dutycycle_allow(DutyState *d, u32 now_ms, u32 airtime_ms,
 *                      u32 factor_1_to_99) -> u32 wait_ms
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

/* Internal error codes matching companion.rs */
.equ MCRS_ERR_UNSUPPORTED,      1
.equ MCRS_ERR_NOT_FOUND,        2
.equ MCRS_ERR_ILLEGAL_ARG,      6

/* Accurate per-role XIAO ESP32-C6 capabilities bitmasks (NO SCREEN!) */
.equ MCRS_XIAO_C6_COMP_CAPS, (MCRS_CAP_LED | MCRS_CAP_WIFI | MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_TIMESYNC | MCRS_CAP_SENSORS | MCRS_CAP_POWERSAVING | MCRS_CAP_PEER_DATA)
.equ MCRS_XIAO_C6_RPTR_CAPS, (MCRS_CAP_LED | MCRS_CAP_WIFI | MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_TIMESYNC | MCRS_CAP_SENSORS | MCRS_CAP_BLE_OTA | MCRS_CAP_WIFI_OTA | MCRS_CAP_POWERSAVING | MCRS_CAP_MQTT | MCRS_CAP_ACL_PAGES)

/* NodeState._pad offsets for password throttle (996..1001) */
#include "proto_consts.inc"

/* AckTable layout (1416 bytes):
 *   +0:   u32 primary_next (0..7)
 *   +4:   u32 overflow_next (0..23)
 *   +8:   AckEntry[8]  primary  (each 44 bytes: +0 ack, +4 sent_ms, +8 valid, +12 pub32)
 *   +360: AckEntry[24] overflow
 */
.equ ACK_ENTRY_SIZE,            44
.equ ACK_TABLE_SIZE,            (8 + COMP_ACK_SLOTS * ACK_ENTRY_SIZE)

/* FloodGuard layout (912 bytes):
 *   +0:   u32 dup_head (0..31)
 *   +4:   u32 dup_count (0..32)
 *   +8:   PeerDataSeen[32] (each 20B: +0..5 sender6, +6..7 app_id, +8..11 ts, +12..19 hash8)
 *   +648: u32 peer_next (0..15)
 *   +652: u32 peer_count (0..16)
 *   +656: PeerGuard[16] (each 16B: +0..5 key6, +6 has_flood, +7 has_conf, +8 flood_ms, +12 conf_ms)
 */
.equ FG_DUP_OFF,                8
.equ FG_DUP_STRIDE,             20
.equ FG_PEER_NEXT_OFF,          648
.equ FG_PEER_CNT_OFF,           652
.equ FG_PEER_OFF,               656
.equ FG_STRUCT_SIZE,            912

/* Peer-data offline queue: PDQ_SLOTS (8) slots x 180 bytes (4B len + 176B frame) */
.equ PEER_Q_SLOTS,              PDQ_SLOTS
.equ PEER_Q_STRIDE,             180

/* Duty cycle window: 3,600,000 ms (1 hour) */

.weak g_comp_contacts
.weak g_comp_contact_cnt
.weak g_comp_tx_pkt
.weak mc_companion_apply_flood_scope
.weak mc_packet_hash
.weak mc_seen_check_add

.section .rodata.mcrs_ext, "a", @progbits
.Lmcrs_ver_str:     .ascii "ommesh-fw 1"
.Lmcrs_ver_end:

.section .bss.mcrs_ext, "aw", @nobits
.align 2
.Lpeer_q_head:      .space 4
.Lpeer_q_count:     .space 4
.Lpeer_q_buf:       .space (PEER_Q_SLOTS * PEER_Q_STRIDE)
    .globl g_rv32_default_ack_table
g_rv32_default_ack_table: .space ACK_TABLE_SIZE

/* Exported last encrypted peer-data datagram for radio TX / test verification */
.globl mc_mcrs_last_dgram_len
mc_mcrs_last_dgram_len: .space 4
.globl mc_mcrs_last_dgram
mc_mcrs_last_dgram: .space 184

/* ----------------------------------------------------------------------------
 * void mc_mcrs_queue_reset()
 * ---------------------------------------------------------------------------- */
.section .text.mc_mcrs_queue_reset, "ax", @progbits
.balign 4
.globl mc_mcrs_queue_reset
.type mc_mcrs_queue_reset, @function
mc_mcrs_queue_reset:
    la      t0, .Lpeer_q_head
    sw      zero, 0(t0)
    la      t0, .Lpeer_q_count
    sw      zero, 0(t0)
    ret
.size mc_mcrs_queue_reset, .-mc_mcrs_queue_reset

/* ----------------------------------------------------------------------------
 * u32 mc_mcrs_queue_peer_data(const u8 *frame, u32 len) -> 1=ok, 0=full/err
 * ---------------------------------------------------------------------------- */
.section .text.mc_mcrs_queue_peer_data, "ax", @progbits
.balign 4
.globl mc_mcrs_queue_peer_data
.globl mc_mcrs_push_peer_data
.type mc_mcrs_queue_peer_data, @function
mc_mcrs_push_peer_data:
mc_mcrs_queue_peer_data:
    beqz    a0, .Lpq_fail
    beqz    a1, .Lpq_fail
    li      t0, COMP_MAX_FRAME_SIZE
    bgtu    a1, t0, .Lpq_fail

    la      t0, .Lpeer_q_count
    lw      t1, 0(t0)
    la      t2, .Lpeer_q_head
    lw      t3, 0(t2)
    li      t4, PEER_Q_SLOTS
    bltu    t1, t4, .Lpq_room
    /* Queue full: drop oldest entry (advance head, keep count = PEER_Q_SLOTS - 1) */
    addi    t3, t3, 1
    andi    t3, t3, (PEER_Q_SLOTS - 1)
    sw      t3, 0(t2)
    addi    t1, t4, -1
.Lpq_room:
    add     t3, t3, t1
    andi    t3, t3, (PEER_Q_SLOTS - 1)  /* tail = (head + count) % PDQ_SLOTS */
    li      t4, PEER_Q_STRIDE
    mul     t3, t3, t4
    la      t4, .Lpeer_q_buf
    add     t4, t4, t3
    sw      a1, 0(t4)
    addi    t4, t4, 4
    mv      t5, a0
    mv      t6, a1
.Lpq_cp:
    lbu     a2, 0(t5)
    sb      a2, 0(t4)
    addi    t5, t5, 1
    addi    t4, t4, 1
    addi    t6, t6, -1
    bnez    t6, .Lpq_cp

    addi    t1, t1, 1
    sw      t1, 0(t0)
    li      a0, 1
    ret
.Lpq_fail:
    li      a0, 0
    ret
.size mc_mcrs_queue_peer_data, .-mc_mcrs_queue_peer_data

/* ----------------------------------------------------------------------------
 * u32 mc_mcrs_handle_cmd(NodeState *n, const u8 *in, u32 in_len,
 *                        u8 *out, u32 out_cap) -> u32 out_len
 *   a0 = n, a1 = in, a2 = in_len, a3 = out, a4 = out_cap
 * ---------------------------------------------------------------------------- */
.section .text.mc_mcrs_handle_cmd, "ax", @progbits
.balign 4
.globl mc_mcrs_handle_cmd
.type mc_mcrs_handle_cmd, @function
mc_mcrs_handle_cmd:
    beqz    a0, .Lmhc_zero
    beqz    a1, .Lmhc_zero
    beqz    a3, .Lmhc_zero
    li      t0, 2
    bltu    a4, t0, .Lmhc_zero
    bgeu    a2, t0, .Lmhc_len_ok
    li      t0, RESP_CODE_ERR
    sb      t0, 0(a3)
    li      t0, MCRS_ERR_ILLEGAL_ARG
    sb      t0, 1(a3)
    li      a0, 2
    ret
.Lmhc_len_ok:

    lbu     t0, 0(a1)
    li      t1, MCRS_OPCODE
    bne     t0, t1, .Lmhc_zero

    /* Stack frame (368 bytes, 16-byte aligned):
     *   0..159:   temp plaintext (8 + 150 + 1 = 159B)
     *   160..267: SHA-256 ctx (108B)
     *   268..299: digest / shared_secret (32B)
     *   300..303: ext_attempt scratch
     *   320..367: saved ra, s0..s7
     */
    addi    sp, sp, -368
    sw      ra, 364(sp)
    sw      s0, 360(sp)
    sw      s1, 356(sp)
    sw      s2, 352(sp)
    sw      s3, 348(sp)
    sw      s4, 344(sp)
    sw      s5, 340(sp)
    sw      s6, 336(sp)
    sw      s7, 332(sp)

    mv      s0, a0                      /* node */
    mv      s1, a1                      /* in */
    mv      s2, a2                      /* in_len */
    mv      s3, a3                      /* out */
    mv      s4, a4                      /* out_cap */

    lbu     t0, 1(s1)                   /* subcmd */
    li      t1, MCRS_SUB_INFO
    beq     t0, t1, .Lsub_info
    li      t1, MCRS_SUB_SEND_PEER_DATA
    beq     t0, t1, .Lsub_send_peer
    li      t1, MCRS_SUB_SYNC_PEER_DATA
    beq     t0, t1, .Lsub_sync_peer
    li      t1, MCRS_SUB_ACL_PAGE
    beq     t0, t1, .Lsub_acl_page

    /* Unsupported subcmd */
    li      t0, RESP_CODE_ERR
    sb      t0, 0(s3)
    li      t0, MCRS_ERR_UNSUPPORTED
    sb      t0, 1(s3)
    li      a0, 2
    j       .Lmhc_ret

/* --- SUB_INFO (0x00): [0x70, 0x00, ver=3, board, role, cnt(4), caps(4), vlen, ver...] --- */
.Lsub_info:
    li      t0, 25                      /* 1 + 13 + 11 = 25 bytes */
    bltu    s4, t0, .Lmhc_err_arg

    li      t0, MCRS_OPCODE
    sb      t0, 0(s3)
    li      t0, MCRS_SUB_INFO
    sb      t0, 1(s3)
    li      t0, MCRS_VERSION            /* 3 */
    sb      t0, 2(s3)

    /* Map board_id (BOARD_XIAO_C6=6 or 0 -> MCRS_BOARD_XIAO_C6=3) */
    lbu     t0, NODE_OFF_BOARD_ID(s0)
    beqz    t0, .Lsi_c6
    li      t1, BOARD_XIAO_C6
    bne     t0, t1, .Lsi_brd_ok
.Lsi_c6:
    li      t0, MCRS_BOARD_XIAO_C6
.Lsi_brd_ok:
    sb      t0, 3(s3)

    /* Map role (MC_ADV_TYPE_CHAT=1 -> MCRS_ROLE_COMPANION=2, else REPEATER=1) */
    lbu     t0, NODE_OFF_ROLE(s0)
    li      t1, MC_ADV_TYPE_CHAT
    li      t2, MCRS_ROLE_REPEATER
    bne     t0, t1, .Lsi_role_ok
    li      t2, MCRS_ROLE_COMPANION
.Lsi_role_ok:
    sb      t2, 4(s3)

    /* counter u32 LE = 0 at out[5..8] */
    sb      zero, 5(s3)
    sb      zero, 6(s3)
    sb      zero, 7(s3)
    sb      zero, 8(s3)

    /* caps u32 LE at out[9..12] — per-role accurate bitmask for xiao-c6 */
    li      t1, MCRS_ROLE_COMPANION
    bne     t2, t1, .Lsi_rptr_caps
    li      t0, MCRS_XIAO_C6_COMP_CAPS
    j       .Lsi_caps_wr
.Lsi_rptr_caps:
    li      t0, MCRS_XIAO_C6_RPTR_CAPS
    lhu     t1, NODE_OFF_FLAGS(s0)
    andi    t1, t1, 0x0004
    bnez    t1, .Lsi_add_room
    lbu     t1, NODE_OFF_ROLE(s0)
    li      t3, MC_ADV_TYPE_ROOM
    bne     t1, t3, .Lsi_caps_wr
.Lsi_add_room:
    li      t1, MCRS_CAP_ROOM
    or      t0, t0, t1
.Lsi_caps_wr:
    sb      t0, 9(s3)
    srli    t1, t0, 8
    sb      t1, 10(s3)
    srli    t1, t0, 16
    sb      t1, 11(s3)
    srli    t1, t0, 24
    sb      t1, 12(s3)

    /* ver_len = 11 + "ommesh-fw 1" */
    li      t0, (.Lmcrs_ver_end - .Lmcrs_ver_str)
    sb      t0, 13(s3)
    la      t1, .Lmcrs_ver_str
    addi    t2, s3, 14
    mv      t3, t0
.Lsi_cp:
    lbu     t4, 0(t1)
    sb      t4, 0(t2)
    addi    t1, t1, 1
    addi    t2, t2, 1
    addi    t3, t3, -1
    bnez    t3, .Lsi_cp
    addi    a0, t0, 14                  /* 25 */
    j       .Lmhc_ret

/* --- SUB_SEND_PEER_DATA (0x01) ---
 * Input: [0x70, 0x01, attempt(1), ts(4 LE), pub_prefix(6), app_id(2 LE), payload(<=150)]
 * Reply: [0x70, 0x01, sent_flag(1), ack(4 LE), est_timeout(4 LE)] (11 bytes) */
.Lsub_send_peer:
    li      t0, 15
    bltu    s2, t0, .Lmhc_err_arg
    li      t0, 11
    bltu    s4, t0, .Lmhc_err_arg
    lbu     t0, 13(s1)
    lbu     t1, 14(s1)
    or      t0, t0, t1
    beqz    t0, .Lmhc_err_arg           /* app_id must be non-zero */
    addi    s5, s2, -15                 /* s5 = payload_len */
    li      t0, MCRS_MAX_PEER_DATA_LEN
    bgtu    s5, t0, .Lmhc_err_arg       /* reject > 150B */

    /* 1. Search g_comp_contacts first, then fallback to node->neighbors */
    li      t0, 0xFF
    sb      t0, 304(sp)                 /* out_path_len = 0xFF */
    sw      zero, 308(sp)               /* contact_slot_ptr = NULL */

    la      t0, g_comp_contact_cnt
    la      t1, g_comp_contacts
    beqz    t0, .Lsp_try_nbr
    beqz    t1, .Lsp_try_nbr
    lw      t0, 0(t0)
    mv      s6, t1
    li      t2, 0
.Lsp_cc_find:
    bgeu    t2, t0, .Lsp_try_nbr
    li      t3, 0
1:  add     t4, s6, t3; lbu t4, 0(t4)
    addi    t5, s1, 7; add t5, t5, t3; lbu t5, 0(t5)
    bne     t4, t5, 2f
    addi    t3, t3, 1; li t4, 6; bltu t3, t4, 1b
    lbu     t4, 66(s6)
    sb      t4, 304(sp)
    sw      s6, 308(sp)
    j       .Lsp_found
2:  addi    s6, s6, 152
    addi    t2, t2, 1
    j       .Lsp_cc_find

.Lsp_try_nbr:
    /* Lookup 6-byte contact prefix in node->neighbors */
    lw      t0, NODE_OFF_NEIGHBOR_COUNT(s0)
    li      t1, NEIGHBOR_MAX
    bleu    t0, t1, .Lsp_ncnt_ok
    mv      t0, t1
.Lsp_ncnt_ok:
    addi    s6, s0, NODE_OFF_NEIGHBORS
    li      t2, 0
.Lsp_find:
    bgeu    t2, t0, .Lmhc_err_notfound
    li      t3, 0
.Lsp_cmp6:
    add     t4, s6, t3
    lbu     t4, 0(t4)
    addi    t5, s1, 7
    add     t5, t5, t3
    lbu     t5, 0(t5)
    bne     t4, t5, .Lsp_next
    addi    t3, t3, 1
    li      t4, 6
    bltu    t3, t4, .Lsp_cmp6
    j       .Lsp_found
.Lsp_next:
    addi    s6, s6, NEIGHBOR_STRIDE
    addi    t2, t2, 1
    j       .Lsp_find

.Lsp_found:
    /* Build temp[0..8+payload_len] on sp[0..] */
    lbu     t0, 3(s1)
    sb      t0, 0(sp)
    lbu     t0, 4(s1)
    sb      t0, 1(sp)
    lbu     t0, 5(s1)
    sb      t0, 2(sp)
    lbu     t0, 6(s1)
    sb      t0, 3(sp)

    lbu     s7, 2(s1)                   /* s7 = attempt */
    andi    t0, s7, 3
    ori     t0, t0, (MC_TXT_TYPE_PEER_DATA << 2) /* 0xE0 | (attempt & 3) */
    sb      t0, 4(sp)
    lbu     t0, 13(s1)                  /* app_id lo */
    sb      t0, 5(sp)
    lbu     t0, 14(s1)                  /* app_id hi */
    sb      t0, 6(sp)
    sb      s5, 7(sp)                   /* payload_len */

    /* Copy payload bytes */
    beqz    s5, .Lsp_pay_done
    addi    t0, s1, 15
    addi    t1, sp, 8
    mv      t2, s5
.Lsp_pay_cp:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lsp_pay_cp
.Lsp_pay_done:

    /* Compute ACK = SHA-256(temp[0..8+pay_len] || ext_attempt || self_pub32)[0..4] */
    addi    a0, sp, 160                 /* sha256 ctx */
    call    mc_sha256_init
    addi    a0, sp, 160
    mv      a1, sp
    addi    a2, s5, 8                   /* base_len */
    call    mc_sha256_update

    li      t0, 3
    li      t1, 0
    bleu    s7, t0, .Lsp_ext_ok
    mv      t1, s7
.Lsp_ext_ok:
    sb      t1, 300(sp)
    addi    a0, sp, 160
    addi    a1, sp, 300
    li      a2, 1
    call    mc_sha256_update

    addi    a0, sp, 160
    addi    a1, s0, NODE_OFF_PUB_KEY
    li      a2, MC_PUB_KEY_SIZE
    call    mc_sha256_update

    addi    a0, sp, 160
    addi    a1, sp, 268                 /* digest32 (ack = first 4B) */
    call    mc_sha256_final

    /* Save 4-byte ack into out[3..6] and register in AckTable */
    lbu     t0, 268(sp)
    sb      t0, 3(s3)
    lbu     t1, 269(sp)
    sb      t1, 4(s3)
    lbu     t2, 270(sp)
    sb      t2, 5(s3)
    lbu     t3, 271(sp)
    sb      t3, 6(s3)
    slli    t1, t1, 8; or t0, t0, t1
    slli    t2, t2, 16; or t0, t0, t2
    slli    t3, t3, 24; or a1, t0, t3
    li      a0, 0                       /* default AckTable */
    lw      a2, NODE_OFF_UPTIME_MS(s0)
    mv      a3, s6
    call    mc_ack_table_add

    /* Compute ECDH shared secret with peer pub_key at s6[0..31] */
    addi    a0, s0, NODE_OFF_PRV_KEY
    mv      a1, s6
    addi    a2, sp, 268                 /* secret32 */
    call    mc_ed25519_key_exchange
    beqz    a0, .Lmhc_err_arg

    /* Append trailing attempt byte if attempt > 3 */
    addi    a3, s5, 8                   /* total_len */
    li      t0, 3
    bleu    s7, t0, .Lsp_enc
    add     t1, sp, a3
    sb      s7, 0(t1)
    addi    a3, a3, 1

.Lsp_enc:
    /* Build encrypted datagram in mc_mcrs_last_dgram: [dest_h, src_h, mac2+ct...] */
    la      t0, mc_mcrs_last_dgram
    lbu     t1, 0(s6)                   /* dest hash */
    sb      t1, 0(t0)
    lbu     t1, NODE_OFF_PUB_KEY(s0)    /* src hash */
    sb      t1, 1(t0)
    addi    a0, sp, 268                 /* secret32 */
    addi    a1, t0, 2                   /* dest */
    mv      a2, sp                      /* plaintext */
    /* a3 = total_len */
    call    mc_encrypt_then_mac
    addi    a0, a0, 2
    la      t0, mc_mcrs_last_dgram_len
    sw      a0, 0(t0)

    /* Also populate g_comp_tx_pkt + NODE_FLAG_TX_PENDING when linked with companion.S */
    li      s7, 1                       /* sent_flag = 1 (FLOOD) */
    la      t1, g_comp_tx_pkt
    beqz    t1, .Lsp_reply
    sw      zero, 0(t1); sw zero, 4(t1); sw zero, 8(t1)
    sh      a0, PKT_OFF_PAYLOAD_LEN(t1)
    la      t2, mc_mcrs_last_dgram
    addi    t3, t1, PKT_OFF_PAYLOAD
    mv      t4, a0
1:  beqz    t4, 2f
    lbu     t5, 0(t2); sb t5, 0(t3)
    addi    t2, t2, 1; addi t3, t3, 1; addi t4, t4, -1; j 1b
2:  lbu     t2, 304(sp)                 /* out_path_len */
    li      t3, 0xFF
    beq     t2, t3, .Lsp_pkt_flood
    srli    t3, t2, 6
    li      t4, 3
    beq     t3, t4, .Lsp_pkt_flood
    addi    t3, t3, 1
    andi    t4, t2, 0x3F
    mul     t3, t3, t4
    li      t4, MC_MAX_PATH_SIZE
    bgtu    t3, t4, .Lsp_pkt_flood
    li      t0, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_DIRECT)
    sb      t0, PKT_OFF_HEADER(t1)
    sb      t2, PKT_OFF_PATH_LEN(t1)
    lw      t4, 308(sp)
    addi    t4, t4, 68
    addi    t5, t1, PKT_OFF_PATH
3:  beqz    t3, 4f
    lbu     t0, 0(t4); sb t0, 0(t5)
    addi    t4, t4, 1; addi t5, t5, 1; addi t3, t3, -1; j 3b
4:  li      s7, 0                       /* sent_flag = 0 (DIRECT) */
    j       .Lsp_pkt_mark

.Lsp_pkt_flood:
    li      t0, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(t1)
    sb      zero, PKT_OFF_PATH_LEN(t1)
    la      t0, mc_companion_apply_flood_scope
    beqz    t0, .Lsp_pkt_mark
    mv      a0, t1
    jalr    ra, t0, 0
    la      t1, g_comp_tx_pkt

.Lsp_pkt_mark:
    la      t0, mc_packet_hash
    beqz    t0, 5f
    la      t2, mc_seen_check_add
    beqz    t2, 5f
    mv      a0, t1
    addi    a1, sp, 312
    jalr    ra, t0, 0
    addi    a0, s0, NODE_OFF_SEEN
    addi    a1, sp, 312
    la      t2, mc_seen_check_add
    jalr    ra, t2, 0
5:  lhu     t0, NODE_OFF_FLAGS(s0)
    li      t2, NODE_FLAG_TX_PENDING
    or      t0, t0, t2
    sh      t0, NODE_OFF_FLAGS(s0)

.Lsp_reply:
    /* Finalize 11-byte MCRS response: [0x70, 0x01, sent_flag, ack(4), est_timeout=4000(4 LE)] */
    li      t0, MCRS_OPCODE
    sb      t0, 0(s3)
    li      t0, MCRS_SUB_SEND_PEER_DATA
    sb      t0, 1(s3)
    sb      s7, 2(s3)
    li      t0, 4000                    /* default est_timeout ms */
    sb      t0, 7(s3)
    srli    t1, t0, 8
    sb      t1, 8(s3)
    sb      zero, 9(s3)
    sb      zero, 10(s3)
    li      a0, 11
    j       .Lmhc_ret

/* --- SUB_SYNC_PEER_DATA (0x02) --- */
.Lsub_sync_peer:
    la      t0, .Lpeer_q_count
    lw      t1, 0(t0)
    bnez    t1, .Lsync_pop
    /* Queue empty -> [0x70, 0x02] */
    li      t0, MCRS_OPCODE
    sb      t0, 0(s3)
    li      t0, MCRS_SUB_SYNC_PEER_DATA
    sb      t0, 1(s3)
    li      a0, 2
    j       .Lmhc_ret

.Lsync_pop:
    la      t2, .Lpeer_q_head
    lw      t3, 0(t2)
    li      t4, PEER_Q_STRIDE
    mul     t5, t3, t4
    la      t4, .Lpeer_q_buf
    add     t4, t4, t5
    lw      t6, 0(t4)                   /* frame len */
    bgtu    t6, s4, .Lmhc_err_arg
    addi    t4, t4, 4
    mv      a0, t6
    mv      t5, s3
.Lsync_cp:
    beqz    t6, .Lsync_adv
    lbu     a1, 0(t4)
    sb      a1, 0(t5)
    addi    t4, t4, 1
    addi    t5, t5, 1
    addi    t6, t6, -1
    j       .Lsync_cp
.Lsync_adv:
    addi    t3, t3, 1
    andi    t3, t3, (PEER_Q_SLOTS - 1)
    sw      t3, 0(t2)
    addi    t1, t1, -1
    sw      t1, 0(t0)
    j       .Lmhc_ret

/* --- SUB_ACL_PAGE (0x04) — FIX #31 ---
 * Input:  [0x70, 0x04, offset(1)]
 * Output: [0x70, 0x04, total(1), returned(1), (6B pub_prefix + 1B perm) * returned] */
.Lsub_acl_page:
    li      t0, 4
    bltu    s4, t0, .Lmhc_err_arg
    li      s5, 0                       /* offset = 0 default */
    li      t0, 3
    bltu    s2, t0, .Lacl_off_ok
    lbu     s5, 2(s1)
.Lacl_off_ok:
    /* max_rows = min((out_cap - 4) / 7, 20) */
    addi    t0, s4, -4
    li      t1, 7
    divu    s6, t0, t1
    li      t1, 20
    bleu    s6, t1, .Lacl_cap_ok
    mv      s6, t1
.Lacl_cap_ok:
    lw      t0, NODE_OFF_NEIGHBOR_COUNT(s0)
    li      t1, NEIGHBOR_MAX
    bleu    t0, t1, .Lacl_nc_ok
    mv      t0, t1
.Lacl_nc_ok:
    /* Single pass: count visible entries (perm=nbr[39]!=0) & emit slice [offset..offset+cap) */
    addi    t1, s0, NODE_OFF_NEIGHBORS  /* nbr ptr */
    li      t2, 0                       /* i = 0..ncnt */
    li      t3, 0                       /* total visible */
    li      t4, 0                       /* returned */
    addi    t5, s3, 4                   /* write cursor */
.Lacl_loop:
    bgeu    t2, t0, .Lacl_done
    lbu     t6, 39(t1)                  /* perm byte */
    beqz    t6, .Lacl_next
    /* Visible entry #t3: emit if t3 >= offset && returned < max_rows */
    bltu    t3, s5, .Lacl_inc_tot
    bgeu    t4, s6, .Lacl_inc_tot
    lbu     a1, 0(t1)
    sb      a1, 0(t5)
    lbu     a1, 1(t1)
    sb      a1, 1(t5)
    lbu     a1, 2(t1)
    sb      a1, 2(t5)
    lbu     a1, 3(t1)
    sb      a1, 3(t5)
    lbu     a1, 4(t1)
    sb      a1, 4(t5)
    lbu     a1, 5(t1)
    sb      a1, 5(t5)
    sb      t6, 6(t5)
    addi    t5, t5, 7
    addi    t4, t4, 1
.Lacl_inc_tot:
    addi    t3, t3, 1
.Lacl_next:
    addi    t1, t1, NEIGHBOR_STRIDE
    addi    t2, t2, 1
    j       .Lacl_loop

.Lacl_done:
    li      t0, MCRS_OPCODE
    sb      t0, 0(s3)
    li      t0, MCRS_SUB_ACL_PAGE
    sb      t0, 1(s3)
    sb      t3, 2(s3)                   /* total */
    sb      t4, 3(s3)                   /* returned */
    li      t0, 7
    mul     t4, t4, t0
    addi    a0, t4, 4
    j       .Lmhc_ret

.Lmhc_err_notfound:
    li      t0, RESP_CODE_ERR
    sb      t0, 0(s3)
    li      t0, MCRS_ERR_NOT_FOUND
    sb      t0, 1(s3)
    li      a0, 2
    j       .Lmhc_ret

.Lmhc_err_arg:
    li      t0, RESP_CODE_ERR
    sb      t0, 0(s3)
    li      t0, MCRS_ERR_ILLEGAL_ARG
    sb      t0, 1(s3)
    li      a0, 2

.Lmhc_ret:
    lw      ra, 364(sp)
    lw      s0, 360(sp)
    lw      s1, 356(sp)
    lw      s2, 352(sp)
    lw      s3, 348(sp)
    lw      s4, 344(sp)
    lw      s5, 340(sp)
    lw      s6, 336(sp)
    lw      s7, 332(sp)
    addi    sp, sp, 368
    ret

.Lmhc_zero:
    li      a0, 0
    ret
.size mc_mcrs_handle_cmd, .-mc_mcrs_handle_cmd

/* ============================================================================
 * 32-Slot Expected ACK Table (8 primary + 24 overflow, dev.23)
 * ============================================================================ */

.section .text.mc_ack_table_init, "ax", @progbits
.balign 4
.globl mc_ack_table_init
.type mc_ack_table_init, @function
mc_ack_table_init:
    bnez    a0, 1f
    la      a0, g_rv32_default_ack_table
1:  li      t0, ACK_TABLE_SIZE
.Lati_loop:
    sw      zero, 0(a0)
    addi    a0, a0, 4
    addi    t0, t0, -4
    bnez    t0, .Lati_loop
.Lati_ret:
    ret
.size mc_ack_table_init, .-mc_ack_table_init

/* void mc_ack_table_add(AckTable *t, u32 ack, u32 msg_sent_ms, const u8 *pub32) */
.section .text.mc_ack_table_add, "ax", @progbits
.balign 4
.globl mc_ack_table_add
.type mc_ack_table_add, @function
mc_ack_table_add:
    bnez    a0, 1f
    la      a0, g_rv32_default_ack_table
1:  lw      t0, 0(a0)                   /* primary_next (0..7) */
    andi    t0, t0, (ACK_PRIMARY_SLOTS - 1)
    li      t1, ACK_ENTRY_SIZE
    mul     t2, t0, t1
    addi    t2, t2, 8
    add     t2, a0, t2                  /* t2 = &primary[primary_next] */

    /* If primary slot is currently occupied, evict it to overflow ring (24 slots) */
    lbu     t3, 8(t2)
    beqz    t3, .Lata_write_pri

    lw      t3, 4(a0)                   /* overflow_next (0..23) */
    li      t4, ACK_OVERFLOW_SLOTS
    bltu    t3, t4, .Lata_ovf_ok
    li      t3, 0
.Lata_ovf_ok:
    mul     t5, t3, t1
    addi    t5, t5, (8 + ACK_PRIMARY_SLOTS * ACK_ENTRY_SIZE)
    add     t5, a0, t5                  /* t5 = &overflow[overflow_next] */

    /* Copy 44 bytes (11 words) from primary slot t2 -> overflow slot t5 */
    li      t6, 0
.Lata_evict:
    add     a4, t2, t6
    lw      a5, 0(a4)
    add     a6, t5, t6
    sw      a5, 0(a6)
    addi    t6, t6, 4
    bltu    t6, t1, .Lata_evict

    /* Advance overflow_next = (overflow_next + 1) % 24 */
    addi    t3, t3, 1
    bltu    t3, t4, .Lata_ovf_st
    li      t3, 0
.Lata_ovf_st:
    sw      t3, 4(a0)

.Lata_write_pri:
    sw      a1, 0(t2)                   /* ack */
    sw      a2, 4(t2)                   /* msg_sent_ms */
    li      t3, 1
    sb      t3, 8(t2)                   /* valid = 1 */
    addi    t4, t2, 12
    beqz    a3, .Lata_zero_pub
    li      t5, 0
    li      t6, MC_PUB_KEY_SIZE
.Lata_cp_pub:
    add     a4, a3, t5
    lbu     a5, 0(a4)
    add     a6, t4, t5
    sb      a5, 0(a6)
    addi    t5, t5, 1
    bltu    t5, t6, .Lata_cp_pub
    j       .Lata_adv_pri
.Lata_zero_pub:
    li      t5, 0
    li      t6, MC_PUB_KEY_SIZE
.Lata_zp_loop:
    add     a6, t4, t5
    sw      zero, 0(a6)
    addi    t5, t5, 4
    bltu    t5, t6, .Lata_zp_loop

.Lata_adv_pri:
    addi    t0, t0, 1
    andi    t0, t0, (ACK_PRIMARY_SLOTS - 1)
    sw      t0, 0(a0)
.Lata_ret:
    ret
.size mc_ack_table_add, .-mc_ack_table_add

/* u32 mc_ack_table_match(AckTable *t, u32 ack, u32 *out_ms, u8 *out_pub32) -> 1/0 */
.section .text.mc_ack_table_match, "ax", @progbits
.balign 4
.globl mc_ack_table_match
.type mc_ack_table_match, @function
mc_ack_table_match:
    bnez    a0, 1f
    la      a0, g_rv32_default_ack_table
1:  addi    t0, a0, 8                   /* entry ptr */
    li      t1, COMP_ACK_SLOTS          /* 32 entries total (8 pri + 24 ovf) */
.Latm_loop:
    lbu     t2, 8(t0)                   /* valid */
    beqz    t2, .Latm_next
    lw      t3, 0(t0)                   /* entry.ack */
    bne     t3, a1, .Latm_next

    /* Matched! Consume slot */
    sb      zero, 8(t0)
    beqz    a2, .Latm_chk_pub
    lw      t4, 4(t0)
    sw      t4, 0(a2)
.Latm_chk_pub:
    beqz    a3, .Latm_hit
    addi    t4, t0, 12
    li      t5, 0
    li      t6, MC_PUB_KEY_SIZE
.Latm_cp:
    add     a4, t4, t5
    lbu     a5, 0(a4)
    add     a6, a3, t5
    sb      a5, 0(a6)
    addi    t5, t5, 1
    bltu    t5, t6, .Latm_cp
.Latm_hit:
    li      a0, 1
    ret

.Latm_next:
    addi    t0, t0, ACK_ENTRY_SIZE
    addi    t1, t1, -1
    bnez    t1, .Latm_loop

.Latm_miss:
    li      a0, 0
    ret
.size mc_ack_table_match, .-mc_ack_table_match

/* ============================================================================
 * Flood Guard (32-pkt PEER_DATA dedup + 20s PATH+ACK + <=2-hop/180s route guard)
 * ============================================================================ */

.section .text.mc_flood_guard_init, "ax", @progbits
.balign 4
.globl mc_flood_guard_init
.type mc_flood_guard_init, @function
mc_flood_guard_init:
    beqz    a0, .Lfgi_ret
    li      t0, FG_STRUCT_SIZE
.Lfgi_loop:
    sw      zero, 0(a0)
    addi    a0, a0, 4
    addi    t0, t0, -4
    bnez    t0, .Lfgi_loop
.Lfgi_ret:
    ret
.size mc_flood_guard_init, .-mc_flood_guard_init

/* Internal helper: find or allocate PeerGuard slot by 6-byte prefix (a0=fg, a1=peer6, a2=create)
 * Returns slot pointer in a0 (or 0 if not found and create==0). */
.section .text.mc_fg_find_peer, "ax", @progbits
.balign 4
.type mc_fg_find_peer, @function
mc_fg_find_peer:
    lw      t0, FG_PEER_CNT_OFF(a0)
    li      t1, FG_PEER_MAX
    bleu    t0, t1, .Lfp_cnt_ok
    mv      t0, t1
.Lfp_cnt_ok:
    addi    t1, a0, FG_PEER_OFF
    li      t2, 0
.Lfp_scan:
    bgeu    t2, t0, .Lfp_notfound
    li      t3, 0
.Lfp_cmp:
    add     t4, t1, t3
    lbu     t4, 0(t4)
    add     t5, a1, t3
    lbu     t5, 0(t5)
    bne     t4, t5, .Lfp_next
    addi    t3, t3, 1
    li      t4, 6
    bltu    t3, t4, .Lfp_cmp
    mv      a0, t1
    ret
.Lfp_next:
    addi    t1, t1, FG_PEER_STRIDE
    addi    t2, t2, 1
    j       .Lfp_scan

.Lfp_notfound:
    beqz    a2, .Lfp_null
    li      t2, FG_PEER_MAX
    bltu    t0, t2, .Lfp_alloc_new
    lw      t3, FG_PEER_NEXT_OFF(a0)
    andi    t3, t3, (FG_PEER_MAX - 1)
    addi    t4, t3, 1
    andi    t4, t4, (FG_PEER_MAX - 1)
    sw      t4, FG_PEER_NEXT_OFF(a0)
    j       .Lfp_init_slot
.Lfp_alloc_new:
    mv      t3, t0
    addi    t4, t0, 1
    sw      t4, FG_PEER_CNT_OFF(a0)
.Lfp_init_slot:
    slli    t3, t3, 4                   /* * 16 */
    addi    t1, a0, FG_PEER_OFF
    add     t1, t1, t3
    sw      zero, 0(t1)
    sw      zero, 4(t1)
    sw      zero, 8(t1)
    sw      zero, 12(t1)
    li      t2, 0
.Lfp_cp6:
    add     t4, a1, t2
    lbu     t4, 0(t4)
    add     t5, t1, t2
    sb      t4, 0(t5)
    addi    t2, t2, 1
    li      t4, 6
    bltu    t2, t4, .Lfp_cp6
    mv      a0, t1
    ret
.Lfp_null:
    li      a0, 0
    ret
.size mc_fg_find_peer, .-mc_fg_find_peer

/* u32 mc_flood_guard_peer_dup(FloodGuard *fg, const u8 *sender6, u32 ts,
 *                             u32 app_id, const u8 *pay, u32 pay_len) -> 1=dup, 0=new */
.section .text.mc_flood_guard_peer_dup, "ax", @progbits
.balign 4
.globl mc_flood_guard_peer_dup
.type mc_flood_guard_peer_dup, @function
mc_flood_guard_peer_dup:
    beqz    a0, .Lfpd_new_ret
    beqz    a1, .Lfpd_new_ret

    /* Stack: 0..31 = sha256 digest32, 32..63 = saved regs */
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    sw      s2, 48(sp)
    sw      s3, 44(sp)

    mv      s0, a0                      /* fg */
    mv      s1, a1                      /* sender6 */
    mv      s2, a2                      /* ts */
    mv      s3, a3                      /* app_id */

    /* Compute SHA-256(pay, pay_len) -> sp[0..31] */
    mv      a0, a4
    mv      a1, a5
    mv      a2, sp
    call    mc_sha256

    /* Scan existing entries [0..dup_count) */
    lw      t0, 4(s0)                   /* dup_count */
    li      t1, COMP_FLOOD_GUARD_DEDUP
    bleu    t0, t1, .Lfpd_cnt_ok
    mv      t0, t1
.Lfpd_cnt_ok:
    addi    t1, s0, FG_DUP_OFF
    li      t2, 0
.Lfpd_scan:
    bgeu    t2, t0, .Lfpd_insert
    /* Compare app_id and ts first */
    lhu     t3, 6(t1)
    slli    t4, s3, 16
    srli    t4, t4, 16
    bne     t3, t4, .Lfpd_next
    lw      t3, 8(t1)
    bne     t3, s2, .Lfpd_next
    /* Compare sender6 */
    li      t3, 0
.Lfpd_cs:
    add     t4, t1, t3
    lbu     t4, 0(t4)
    add     t5, s1, t3
    lbu     t5, 0(t5)
    bne     t4, t5, .Lfpd_next
    addi    t3, t3, 1
    li      t4, 6
    bltu    t3, t4, .Lfpd_cs
    /* Compare hash8 */
    li      t3, 0
.Lfpd_ch:
    addi    t4, t1, 12
    add     t4, t4, t3
    lbu     t4, 0(t4)
    add     t5, sp, t3
    lbu     t5, 0(t5)
    bne     t4, t5, .Lfpd_next
    addi    t3, t3, 1
    li      t4, 8
    bltu    t3, t4, .Lfpd_ch

    /* Duplicate! */
    li      a0, 1
    j       .Lfpd_ret

.Lfpd_next:
    addi    t1, t1, FG_DUP_STRIDE
    addi    t2, t2, 1
    j       .Lfpd_scan

.Lfpd_insert:
    lw      t1, 0(s0)                   /* dup_head (0..31) */
    andi    t1, t1, (COMP_FLOOD_GUARD_DEDUP - 1)
    li      t2, FG_DUP_STRIDE
    mul     t2, t1, t2
    addi    t2, t2, FG_DUP_OFF
    add     t2, s0, t2

    li      t3, 0
.Lfpd_ws:
    add     t4, s1, t3
    lbu     t4, 0(t4)
    add     t5, t2, t3
    sb      t4, 0(t5)
    addi    t3, t3, 1
    li      t4, 6
    bltu    t3, t4, .Lfpd_ws
    sh      s3, 6(t2)
    sw      s2, 8(t2)
    li      t3, 0
.Lfpd_wh:
    add     t4, sp, t3
    lbu     t4, 0(t4)
    addi    t5, t2, 12
    add     t5, t5, t3
    sb      t4, 0(t5)
    addi    t3, t3, 1
    li      t4, 8
    bltu    t3, t4, .Lfpd_wh

    addi    t1, t1, 1
    andi    t1, t1, (COMP_FLOOD_GUARD_DEDUP - 1)
    sw      t1, 0(s0)
    li      t2, COMP_FLOOD_GUARD_DEDUP
    bgeu    t0, t2, .Lfpd_new
    addi    t0, t0, 1
    sw      t0, 4(s0)
.Lfpd_new:
    li      a0, 0

.Lfpd_ret:
    lw      ra, 60(sp)
    lw      s0, 56(sp)
    lw      s1, 52(sp)
    lw      s2, 48(sp)
    lw      s3, 44(sp)
    addi    sp, sp, 64
    ret
.Lfpd_new_ret:
    li      a0, 0
    ret
.size mc_flood_guard_peer_dup, .-mc_flood_guard_peer_dup

/* u32 mc_flood_guard_path_allow(FloodGuard *fg, const u8 *peer6, u32 now_ms)
 *   Returns 1 if flooding PATH+ACK is allowed (records timestamp),
 *   0 if within 20s cooldown (rate-limited -> send direct instead). */
.section .text.mc_flood_guard_path_allow, "ax", @progbits
.balign 4
.globl mc_flood_guard_path_allow
.type mc_flood_guard_path_allow, @function
mc_flood_guard_path_allow:
    beqz    a0, .Lfpa_allow
    beqz    a1, .Lfpa_allow
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a2                      /* now_ms */
    li      a2, 1                       /* create = 1 */
    call    mc_fg_find_peer
    beqz    a0, .Lfpa_ret1
    lbu     t0, 6(a0)                   /* has_flood */
    beqz    t0, .Lfpa_record
    lw      t1, 8(a0)                   /* last_flood_ms */
    sub     t2, s0, t1
    li      t3, COMP_FLOOD_GUARD_WINDOW_MS /* 20000 ms */
    bltu    t2, t3, .Lfpa_ret0          /* within 20s cooldown! */
.Lfpa_record:
    li      t0, 1
    sb      t0, 6(a0)
    sw      s0, 8(a0)
.Lfpa_ret1:
    li      a0, 1
    j       .Lfpa_done
.Lfpa_ret0:
    li      a0, 0
.Lfpa_done:
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    addi    sp, sp, 16
    ret
.Lfpa_allow:
    li      a0, 1
    ret
.size mc_flood_guard_path_allow, .-mc_flood_guard_path_allow

/* void mc_flood_guard_note_confirmed(FloodGuard *fg, const u8 *peer6, u32 now_ms) */
.section .text.mc_flood_guard_note_confirmed, "ax", @progbits
.balign 4
.globl mc_flood_guard_note_confirmed
.type mc_flood_guard_note_confirmed, @function
mc_flood_guard_note_confirmed:
    beqz    a0, .Lfnc_ret
    beqz    a1, .Lfnc_ret
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a2
    li      a2, 1
    call    mc_fg_find_peer
    beqz    a0, .Lfnc_pop
    li      t0, 1
    sb      t0, 7(a0)                   /* has_conf = 1 */
    sw      s0, 12(a0)                  /* confirmed_ms */
.Lfnc_pop:
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    addi    sp, sp, 16
.Lfnc_ret:
    ret
.size mc_flood_guard_note_confirmed, .-mc_flood_guard_note_confirmed

/* u32 mc_flood_guard_keep_short(FloodGuard *fg, const u8 *peer6,
 *                               u32 old_hops, u32 new_hops, u32 now_ms) -> 1=keep, 0=replace */
.section .text.mc_flood_guard_keep_short, "ax", @progbits
.balign 4
.globl mc_flood_guard_keep_short
.type mc_flood_guard_keep_short, @function
mc_flood_guard_keep_short:
    beqz    a0, .Lfks_no
    beqz    a1, .Lfks_no
    /* Must have old_hops <= 2 and new_hops > old_hops + 1 */
    li      t0, 2
    bgtu    a2, t0, .Lfks_no
    addi    t0, a2, 1
    bleu    a3, t0, .Lfks_no

    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a4                      /* now_ms */
    li      a2, 0                       /* create = 0 */
    call    mc_fg_find_peer
    beqz    a0, .Lfks_pop0
    lbu     t0, 7(a0)                   /* has_conf */
    beqz    t0, .Lfks_pop0
    lw      t1, 12(a0)                  /* confirmed_ms */
    sub     t2, s0, t1
    li      t3, COMP_SHORT_ROUTE_GUARD_MS /* 180000 ms */
    bgtu    t2, t3, .Lfks_pop0
    li      a0, 1                       /* protect short route! */
    j       .Lfks_pop
.Lfks_pop0:
    li      a0, 0
.Lfks_pop:
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    addi    sp, sp, 16
    ret
.Lfks_no:
    li      a0, 0
    ret
.size mc_flood_guard_keep_short, .-mc_flood_guard_keep_short

/* Unified dispatcher:
 * u32 mc_flood_guard_check(FloodGuard *fg, u32 op, const u8 *peer6,
 *                          u32 a3, u32 a4, u32 a5)
 *   op=0: peer_dup(fg, peer6, ts=a3, app_id=a4>>16, pay=a5, pay_len=a4&0xFFFF)
 *   op=1: path_allow(fg, peer6, now_ms=a3)
 *   op=2: note_confirmed(fg, peer6, now_ms=a3) -> 1
 *   op=3: keep_short(fg, peer6, old_hops=a3, new_hops=a4, now_ms=a5)
 */
.section .text.mc_flood_guard_check, "ax", @progbits
.balign 4
.globl mc_flood_guard_check
.type mc_flood_guard_check, @function
mc_flood_guard_check:
    beqz    a1, .Lfgc_dup
    li      t0, 1
    beq     a1, t0, .Lfgc_path
    li      t0, 2
    beq     a1, t0, .Lfgc_conf
    li      t0, 3
    beq     a1, t0, .Lfgc_short
    li      a0, 0
    ret
.Lfgc_dup:
    mv      a1, a2                      /* sender6 */
    mv      a2, a3                      /* ts */
    srli    a3, a4, 16                  /* app_id */
    li      t0, 0xFFFF
    and     t1, a4, t0                  /* pay_len */
    mv      a4, a5                      /* pay_ptr */
    mv      a5, t1
    tail    mc_flood_guard_peer_dup
.Lfgc_path:
    mv      a1, a2
    mv      a2, a3
    tail    mc_flood_guard_path_allow
.Lfgc_conf:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    mv      a1, a2
    mv      a2, a3
    call    mc_flood_guard_note_confirmed
    li      a0, 1
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
.Lfgc_short:
    mv      a1, a2
    mv      a2, a3
    mv      a3, a4
    mv      a4, a5
    tail    mc_flood_guard_keep_short
.size mc_flood_guard_check, .-mc_flood_guard_check

/* ============================================================================
 * u32 mc_pass_throttle_check(NodeState *n, u32 now_ms, u32 failed) -> 1=ok, 0=blocked
 *   Blocks brute-force attempts after 10 bad passwords within 10 minutes
 *   (600,000 ms monotonic clock, 0.9.0-dev.25).
 * ============================================================================ */
.section .text.mc_pass_throttle_check, "ax", @progbits
.balign 4
.globl mc_pass_throttle_check
.type mc_pass_throttle_check, @function
mc_pass_throttle_check:
    beqz    a0, .Lpt_block
    lhu     t0, NODE_OFF_PASS_FAILS(a0)
    lw      t1, NODE_OFF_PASS_WIN_MS(a0)
    sub     t2, a1, t1                  /* elapsed = now_ms - win_start_ms */
    li      t3, RPTR_PASS_LOCKOUT_MS    /* 600,000 ms */
    li      t4, RPTR_PASS_MAX_FAILS     /* 10 */

    /* If count >= 10 && elapsed < 600000 -> locked out! */
    bltu    t0, t4, .Lpt_not_locked
    bltu    t2, t3, .Lpt_block
    /* Window expired -> reset count */
    li      t0, 0
    sh      zero, NODE_OFF_PASS_FAILS(a0)

.Lpt_not_locked:
    beqz    a2, .Lpt_allow              /* check-only or valid login -> allowed */

    /* Record failed attempt */
    beqz    t0, .Lpt_new_win
    bgeu    t2, t3, .Lpt_new_win
    addi    t0, t0, 1
    sh      t0, NODE_OFF_PASS_FAILS(a0)
    bltu    t0, t4, .Lpt_allow
    j       .Lpt_block

.Lpt_new_win:
    sw      a1, NODE_OFF_PASS_WIN_MS(a0)
    li      t0, 1
    sh      t0, NODE_OFF_PASS_FAILS(a0)
.Lpt_allow:
    li      a0, 1
    ret
.Lpt_block:
    li      a0, 0
    ret
.size mc_pass_throttle_check, .-mc_pass_throttle_check

/* ============================================================================
 * u32 mc_dutycycle_allow(DutyState *d, u32 now_ms, u32 airtime_ms,
 *                        u32 factor_1_to_99) -> u32 wait_ms
 *   Shared Repeater + Room Server airtime token bucket (#23/#28).
 *   DutyState (16 bytes):
 *     +0:  i32 balance_ms
 *     +4:  u32 updated_at_ms
 *     +8:  u32 factor (1..99; 0 = uninitialized)
 *     +12: u32 total_airtime_ms
 *   duty_cycle = 1 / (1 + factor), so factor=99 -> 1% duty cycle!
 *   Returns 0 if TX allowed now (deducts airtime_ms), else wait_ms > 0.
 * ============================================================================ */
.section .text.mc_dutycycle_allow, "ax", @progbits
.balign 4
.globl mc_dutycycle_allow
.type mc_dutycycle_allow, @function
mc_dutycycle_allow:
    beqz    a0, .Ldc_zero

    /* Clamp factor to [1, 99] */
    li      t0, 1
    bgeu    a3, t0, .Ldc_flo
    mv      a3, t0
.Ldc_flo:
    li      t0, 99
    bleu    a3, t0, .Ldc_fhi
    mv      a3, t0
.Ldc_fhi:
    addi    t1, a3, 1                   /* t1 = new_denom (2..100) */

    /* First-time initialization if d->factor == 0 */
    lw      t2, 8(a0)                   /* old_factor */
    bnez    t2, .Ldc_refill
    sw      a3, 8(a0)
    sw      a1, 4(a0)                   /* updated_at = now_ms */
    lw      t4, 0(a0)                   /* balance_ms (starts at 0) */
    j       .Ldc_check

.Ldc_refill:
    /* Refill using active old_denom = old_factor + 1 */
    addi    t3, t2, 1                   /* old_denom */
    lw      t4, 0(a0)                   /* balance_ms */
    lw      t5, 4(a0)                   /* updated_at */
    sub     t6, a1, t5                  /* elapsed_ms */
    bltz    t6, .Ldc_after_refill       /* guard backwards clock */

    divu    a4, t6, t3                  /* refill_ms = elapsed / old_denom */
    beqz    a4, .Ldc_after_refill
    mul     a5, a4, t3                  /* consumed elapsed */
    add     t5, t5, a5
    sw      t5, 4(a0)                   /* updated_at += refill * old_denom */

    /* capacity = DUTY_WINDOW_MS / old_denom */
    li      a5, DUTY_WINDOW_MS
    divu    a5, a5, t3
    add     t4, t4, a4
    ble     t4, a5, .Ldc_after_refill
    mv      t4, a5

.Ldc_after_refill:
    /* If factor changed, update factor and clamp balance to new capacity */
    beq     t2, a3, .Ldc_store_bal
    sw      a3, 8(a0)
    li      a5, DUTY_WINDOW_MS
    divu    a5, a5, t1
    ble     t4, a5, .Ldc_store_bal
    mv      t4, a5
.Ldc_store_bal:
    sw      t4, 0(a0)

.Ldc_check:
    /* Allowed if balance_ms >= 0 */
    bltz    t4, .Ldc_wait
    beqz    a2, .Ldc_zero               /* query-only */
    sub     t4, t4, a2
    sw      t4, 0(a0)
    lw      t5, 12(a0)
    add     t5, t5, a2
    sw      t5, 12(a0)
.Ldc_zero:
    li      a0, 0
    ret

.Ldc_wait:
    /* wait_ms = (-balance_ms) * new_denom */
    neg     t4, t4
    mul     a0, t4, t1
    ret
.size mc_dutycycle_allow, .-mc_dutycycle_allow
