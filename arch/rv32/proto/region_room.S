/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Regions, Room Server, Signed Time Sync,
 * ESP-NOW Bridge (LVSITANOS), MQTT 3.1.1, WebSocket RFC 6455 & Ed25519 JWT
 * Exports:
 *   mc_region_transport_code(const u8 *name, u32 len) -> u16
 *   mc_region_pkt_code(const u8 *key16, const Packet *pkt) -> u16
 *   mc_region_table_add(RegionTable *tbl, const u8 *name, u32 len, u8 flags) -> u32
 *   mc_region_filter_check(const RegionTable *tbl, const Packet *pkt) -> u32
 *   mc_room_init(RoomState *room, const u8 *seed32)
 *   mc_room_add_sub(RoomState *room, const u8 *pub32, u8 perm) -> i32
 *   mc_room_handle_post(RoomState *room, const u8 *author32, u32 ts,
 *                       const u8 *text, u32 text_len) -> u32
 *   mc_room_push_next(RoomState *room, u32 sub_idx, u8 *out, u32 out_cap) -> u32
 *   mc_room_ack(RoomState *room, u32 ack) -> u32
 *   mc_room_cli(RoomState *room, const u8 *cmd, u32 cmd_len,
 *               u8 *resp, u32 resp_cap) -> u32
 *   mc_timesync_verify_token(const u8 *tok85, const u8 *server_pub32,
 *                            const u8 *nonce8_or_null, u64 *out_unix_ms) -> u32
 *   mc_timesync_apply(TimeSyncState *st, const u8 *tok85, const u8 *server_pub32,
 *                     const u8 *nonce8_or_null, u32 rtt_ms) -> u32
 *   mc_fletcher16(const u8 *data, u32 len) -> u16
 *   mc_bridge_init(BridgeState *b, const u8 *secret, u32 secret_len)
 *   mc_bridge_wrap(BridgeState *b, const Packet *pkt, u8 *out250, u32 cap) -> i32
 *   mc_bridge_unwrap(BridgeState *b, const u8 *frame, u32 len, Packet *out) -> u32
 *   mc_mqtt_encode_connect(cid, cid_len, user, user_len, pass, pass_len,
 *                          keepalive, out, [sp+0]=out_cap) -> u32
 *   mc_mqtt_encode_publish(topic, topic_len, pay, pay_len,
 *                          qos_retain_id, out, out_cap) -> u32
 *   mc_ws_frame_encode(opcode, pay, pay_len, mask4, out, out_cap) -> u32
 *   mc_jwt_build_ed25519(prv64, pub32, aud, aud_len, iat, out, out_cap) -> u32
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

/* RegionTable layout (324 bytes):
 *   +0: u8 wildcard_flags (bit0 = REGION_DENY_FLOOD)
 *   +1: u8 count (0..16)
 *   +2: u16 pad
 *   +4: RegionSlot[16] (20B each: +0..15 key16, +16 u16 code, +18 flags, +19 active)
 */
.equ REG_DENY_FLOOD,            0x01
.equ REG_SLOT_STRIDE,           20
.equ REG_MAX_SLOTS,             16

/* RoomState layout (6644 bytes):
 *   +0..63:    prv_key[64]
 *   +64..95:   pub_key[32]
 *   +96:       next_post_idx (0..31)
 *   +100:      post_count
 *   +104:      push_count
 *   +108:      clock_sec
 *   +112:      sub_count (0..8)
 *   +116..499: RoomSub[8] (48B each: +0..31 pub32, +32 sync_since, +36 pending_ack,
 *                                    +40 push_ts, +44 perm, +45 failures, +46 pad)
 *   +500..6643: RoomPost[32] (192B each: +0..31 author32, +32 ts, +36 text_len, +40 text[152])
 */
.equ ROOM_OFF_PRV,              0
.equ ROOM_OFF_PUB,              64
.equ ROOM_OFF_NEXT_POST,        96
.equ ROOM_OFF_POST_CNT,         100
.equ ROOM_OFF_PUSH_CNT,         104
.equ ROOM_OFF_CLOCK,            108
.equ ROOM_OFF_SUB_CNT,          112
.equ ROOM_OFF_SUBS,             116
.equ ROOM_SUB_STRIDE,           48
#include "proto_consts.inc"
.equ ROOM_OFF_POSTS,            500
.equ ROOM_POST_STRIDE,          192
.equ ROOM_MAX_POSTS,            32
.equ ROOM_MAX_TEXT,             151
.equ ROOM_STRUCT_SIZE,          6644


.section .rodata.region_room, "a", @progbits
.Lrm_cmd_post_bare: .asciz "room.post"
.Lrm_cmd_post:      .asciz "room.post "
.Lrm_cmd_stats:     .asciz "room.stats"
.Lrm_cmd_clear:     .asciz "room.clear"
.Lrm_cmd_setrep:    .asciz "set repeat on"
.Lrm_cmd_nbrs:      .asciz "neighbors"
.Lrm_cmd_role:      .asciz "get role"
.Lrm_str_ok:        .asciz "OK"
.Lrm_str_err:       .asciz "Err"
.Lrm_str_empty:     .asciz "ERR empty message"
.Lrm_str_rep_err:   .asciz "ERR - repeat now deprecated"
.Lrm_str_notsup:    .asciz "not supported"
.Lrm_str_role:      .asciz "> room_server"
.Lrm_str_unk:       .asciz "Unknown command"
.Lrm_str_posts:     .asciz "posts="
.Lrm_str_pushes:    .asciz " pushes="

/* ============================================================================
 * 1. Regions: mc_region_transport_code, mc_region_pkt_code,
 *             mc_region_table_add, mc_region_filter_check
 * ============================================================================ */

/* Internal helper: compute SHA-256("#name" or "name" if starts with '#') -> out32 (a2) */
.section .text.mc_region_hash_name, "ax", @progbits
.balign 4
.type mc_region_hash_name, @function
mc_region_hash_name:
    addi    sp, sp, -144
    sw      ra, 140(sp)
    sw      s0, 136(sp)
    sw      s1, 132(sp)
    sw      s2, 128(sp)

    mv      s0, a0                      /* name */
    mv      s1, a1                      /* len */
    mv      s2, a2                      /* out32 */

    mv      a0, sp                      /* ctx108 at sp[0..107] */
    call    mc_sha256_init

    beqz    s1, .Lrhn_fin
    lbu     t0, 0(s0)
    li      t1, '#'
    beq     t0, t1, .Lrhn_feed_name
    sb      t1, 112(sp)
    mv      a0, sp
    addi    a1, sp, 112
    li      a2, 1
    call    mc_sha256_update

.Lrhn_feed_name:
    mv      a0, sp
    mv      a1, s0
    mv      a2, s1
    call    mc_sha256_update

.Lrhn_fin:
    mv      a0, sp
    mv      a1, s2
    call    mc_sha256_final

    lw      ra, 140(sp)
    lw      s0, 136(sp)
    lw      s1, 132(sp)
    lw      s2, 128(sp)
    addi    sp, sp, 144
    ret
.size mc_region_hash_name, .-mc_region_hash_name

/* u16 mc_region_transport_code(const u8 *name, u32 len) -> u16 LE
 *   SHA-256("#" + name)[0..2] LE (or SHA-256(name)[0..2] if already prefixed '#').
 *   "Europe" -> 0xa347, "Russia" -> 0x4068. */
.section .text.mc_region_transport_code, "ax", @progbits
.balign 4
.globl mc_region_transport_code
.type mc_region_transport_code, @function
mc_region_transport_code:
    beqz    a0, .Lrtc_zero
    addi    sp, sp, -48
    sw      ra, 44(sp)
    mv      a2, sp                      /* digest32 at sp[0..31] */
    call    mc_region_hash_name
    lbu     t0, 0(sp)
    lbu     t1, 1(sp)
    slli    t1, t1, 8
    or      a0, t0, t1
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
.Lrtc_zero:
    li      a0, 0
    ret
.size mc_region_transport_code, .-mc_region_transport_code

/* u16 mc_region_pkt_code(const u8 *key16, const Packet *pkt) -> u16 LE
 *   HMAC-SHA256(key16, [payload_type] || payload)[0..2] LE (0->1, 0xFFFF->0xFFFE). */
.section .text.mc_region_pkt_code, "ax", @progbits
.balign 4
.globl mc_region_pkt_code
.type mc_region_pkt_code, @function
mc_region_pkt_code:
    beqz    a0, .Lrpc_zero
    beqz    a1, .Lrpc_zero
    /* Stack: 0..187 = [ptype, payload[0..184]], 192..195 = out2, 200..207 = saved */
    addi    sp, sp, -208
    sw      ra, 204(sp)

    lbu     t0, PKT_OFF_HEADER(a1)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK
    sb      t0, 0(sp)

    lhu     t1, PKT_OFF_PAYLOAD_LEN(a1)
    li      t2, MC_MAX_PACKET_PAYLOAD
    bleu    t1, t2, .Lrpc_len_ok
    mv      t1, t2
.Lrpc_len_ok:
    beqz    t1, .Lrpc_hmac
    addi    t2, a1, PKT_OFF_PAYLOAD
    addi    t3, sp, 1
    mv      t4, t1
.Lrpc_cp:
    lbu     t5, 0(t2)
    sb      t5, 0(t3)
    addi    t2, t2, 1
    addi    t3, t3, 1
    addi    t4, t4, -1
    bnez    t4, .Lrpc_cp

.Lrpc_hmac:
    /* mc_hmac_sha256(key16, 16, msg, 1 + pay_len, out2, 2) */
    mv      a2, sp
    addi    a3, t1, 1
    li      a1, 16
    addi    a4, sp, 192
    li      a5, 2
    call    mc_hmac_sha256

    lbu     t0, 192(sp)
    lbu     t1, 193(sp)
    slli    t1, t1, 8
    or      a0, t0, t1
    beqz    a0, .Lrpc_one
    li      t0, 0xFFFF
    bne     a0, t0, .Lrpc_ret
    li      a0, 0xFFFE
    j       .Lrpc_ret
.Lrpc_one:
    li      a0, 1
.Lrpc_ret:
    lw      ra, 204(sp)
    addi    sp, sp, 208
    ret
.Lrpc_zero:
    li      a0, 0
    ret
.size mc_region_pkt_code, .-mc_region_pkt_code

/* u32 mc_region_table_add(RegionTable *tbl, const u8 *name, u32 len, u8 flags) -> 1=ok, 0=full */
.section .text.mc_region_table_add, "ax", @progbits
.balign 4
.globl mc_region_table_add
.type mc_region_table_add, @function
mc_region_table_add:
    beqz    a0, .Lrta_fail
    beqz    a1, .Lrta_fail
    beqz    a2, .Lrta_fail
    lbu     t0, 1(a0)                   /* count */
    li      t1, REG_MAX_SLOTS
    bgeu    t0, t1, .Lrta_fail

    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    mv      s0, a0
    mv      s1, a3                      /* flags */

    mv      a0, a1
    mv      a1, a2
    mv      a2, sp                      /* digest32 */
    call    mc_region_hash_name

    lbu     t0, 1(s0)
    li      t1, REG_SLOT_STRIDE
    mul     t2, t0, t1
    addi    t2, t2, 4
    add     t2, s0, t2                  /* slot ptr */

    /* Copy key16 */
    li      t3, 0
    li      t4, 16
.Lrta_cp:
    add     t5, sp, t3
    lbu     t5, 0(t5)
    add     t6, t2, t3
    sb      t5, 0(t6)
    addi    t3, t3, 1
    bltu    t3, t4, .Lrta_cp

    lbu     t3, 0(sp)
    lbu     t4, 1(sp)
    slli    t4, t4, 8
    or      t3, t3, t4
    sh      t3, 16(t2)                  /* code */
    sb      s1, 18(t2)                  /* flags */
    li      t3, 1
    sb      t3, 19(t2)                  /* active */

    addi    t0, t0, 1
    sb      t0, 1(s0)

    li      a0, 1
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    addi    sp, sp, 48
    ret
.Lrta_fail:
    li      a0, 0
    ret
.size mc_region_table_add, .-mc_region_table_add

/* u32 mc_region_filter_check(const RegionTable *tbl, const Packet *pkt) -> 1=allow, 0=deny */
.section .text.mc_region_filter_check, "ax", @progbits
.balign 4
.globl mc_region_filter_check
.type mc_region_filter_check, @function
mc_region_filter_check:
    beqz    a0, .Lrfc_allow
    beqz    a1, .Lrfc_deny

    lbu     t0, PKT_OFF_HEADER(a1)
    andi    t0, t0, MC_PH_ROUTE_MASK
    bnez    t0, .Lrfc_wildcard          /* only TRANSPORT_FLOOD (0) is scoped */
    lhu     t1, PKT_OFF_TC0(a1)
    beqz    t1, .Lrfc_wildcard

    /* Scoped transport-flood: check matching allowed region */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)

    mv      s0, a0                      /* tbl */
    mv      s1, a1                      /* pkt */
    mv      s2, t1                      /* pkt.tc0 */
    lbu     s3, 1(s0)                   /* count */
    li      t0, REG_MAX_SLOTS
    bleu    s3, t0, .Lrfc_cnt_ok
    mv      s3, t0
.Lrfc_cnt_ok:
    addi    s0, s0, 4                   /* slot ptr */
.Lrfc_loop:
    beqz    s3, .Lrfc_pop_deny
    lbu     t0, 19(s0)                  /* active */
    beqz    t0, .Lrfc_next
    lbu     t0, 18(s0)                  /* flags */
    andi    t0, t0, REG_DENY_FLOOD
    bnez    t0, .Lrfc_next

    /* Direct static code match OR per-packet HMAC transport code match */
    lhu     t0, 16(s0)
    beq     t0, s2, .Lrfc_pop_allow
    mv      a0, s0                      /* key16 */
    mv      a1, s1                      /* pkt */
    call    mc_region_pkt_code
    beq     a0, s2, .Lrfc_pop_allow

.Lrfc_next:
    addi    s0, s0, REG_SLOT_STRIDE
    addi    s3, s3, -1
    j       .Lrfc_loop

.Lrfc_pop_allow:
    li      a0, 1
    j       .Lrfc_pop
.Lrfc_pop_deny:
    li      a0, 0
.Lrfc_pop:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    lw      s2, 16(sp)
    lw      s3, 12(sp)
    addi    sp, sp, 32
    ret

.Lrfc_wildcard:
    lbu     t0, 0(a0)                   /* wildcard_flags */
    andi    t0, t0, REG_DENY_FLOOD
    seqz    a0, t0
    ret
.Lrfc_allow:
    li      a0, 1
    ret
.Lrfc_deny:
    li      a0, 0
    ret
.size mc_region_filter_check, .-mc_region_filter_check

/* ============================================================================
 * 2. Room Server Virtual Node:
 *    mc_room_init, mc_room_add_sub, mc_room_handle_post,
 *    mc_room_push_next, mc_room_ack, mc_room_cli
 * ============================================================================ */

.section .text.mc_room_init, "ax", @progbits
.balign 4
.globl mc_room_init
.type mc_room_init, @function
mc_room_init:
    beqz    a0, .Lri_ret
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    sw      s1, 4(sp)
    mv      s0, a0
    mv      s1, a1

    /* Zero entire RoomState (6644 bytes) */
    mv      t0, s0
    li      t1, ROOM_STRUCT_SIZE
.Lri_zero:
    sw      zero, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, .Lri_zero

    beqz    s1, .Lri_done
    mv      a0, s1
    addi    a1, s0, ROOM_OFF_PRV
    addi    a2, s0, ROOM_OFF_PUB
    call    mc_ed25519_from_seed
.Lri_done:
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    lw      s1, 4(sp)
    addi    sp, sp, 16
.Lri_ret:
    ret
.size mc_room_init, .-mc_room_init

/* i32 mc_room_add_sub(RoomState *room, const u8 *pub32, u8 perm) -> idx or -1 */
.section .text.mc_room_add_sub, "ax", @progbits
.balign 4
.globl mc_room_add_sub
.type mc_room_add_sub, @function
mc_room_add_sub:
    beqz    a0, .Lras_err
    beqz    a1, .Lras_err
    lw      t0, ROOM_OFF_SUB_CNT(a0)
    li      t1, ROOM_MAX_SUBS
    bgeu    t0, t1, .Lras_err

    li      t2, ROOM_SUB_STRIDE
    mul     t2, t0, t2
    addi    t3, a0, ROOM_OFF_SUBS
    add     t3, t3, t2

    li      t4, 0
    li      t5, MC_PUB_KEY_SIZE
.Lras_cp:
    add     t6, a1, t4
    lbu     t6, 0(t6)
    add     a3, t3, t4
    sb      t6, 0(a3)
    addi    t4, t4, 1
    bltu    t4, t5, .Lras_cp

    sw      zero, 32(t3)                /* sync_since = 0 */
    sw      zero, 36(t3)                /* pending_ack = 0 */
    sw      zero, 40(t3)                /* push_ts = 0 */
    sb      a2, 44(t3)                  /* perm */
    sb      zero, 45(t3)                /* failures = 0 */

    addi    t1, t0, 1
    sw      t1, ROOM_OFF_SUB_CNT(a0)
    mv      a0, t0
    ret
.Lras_err:
    li      a0, -1
    ret
.size mc_room_add_sub, .-mc_room_add_sub

/* u32 mc_room_handle_post(RoomState *room, const u8 *author32, u32 ts,
 *                         const u8 *text, u32 text_len) -> slot_idx+1 or 0 */
.section .text.mc_room_handle_post, "ax", @progbits
.balign 4
.globl mc_room_handle_post
.type mc_room_handle_post, @function
mc_room_handle_post:
    beqz    a0, .Lrhp_zero
    beqz    a3, .Lrhp_zero
    beqz    a4, .Lrhp_zero

    /* Unique monotonic timestamp */
    lw      t0, ROOM_OFF_CLOCK(a0)
    bgtu    a2, t0, .Lrhp_ts_ok
    addi    a2, t0, 1
.Lrhp_ts_ok:
    sw      a2, ROOM_OFF_CLOCK(a0)

    /* Clamp text_len <= ROOM_MAX_TEXT (151) */
    li      t0, ROOM_MAX_TEXT
    bleu    a4, t0, .Lrhp_len_ok
    mv      a4, t0
.Lrhp_len_ok:

    lw      t0, ROOM_OFF_NEXT_POST(a0)
    andi    t0, t0, (ROOM_MAX_POSTS - 1)
    li      t1, ROOM_POST_STRIDE
    mul     t1, t0, t1
    addi    t2, a0, ROOM_OFF_POSTS
    add     t2, t2, t1                  /* post slot ptr */

    /* Copy author32 (or room->pub_key if author32 == NULL) */
    mv      t3, a1
    bnez    t3, .Lrhp_auth_ok
    addi    t3, a0, ROOM_OFF_PUB
.Lrhp_auth_ok:
    li      t4, 0
    li      t5, MC_PUB_KEY_SIZE
.Lrhp_cp_auth:
    add     t6, t3, t4
    lbu     t6, 0(t6)
    add     a5, t2, t4
    sb      t6, 0(a5)
    addi    t4, t4, 1
    bltu    t4, t5, .Lrhp_cp_auth

    sw      a2, 32(t2)                  /* timestamp */
    sw      a4, 36(t2)                  /* text_len */
    addi    t3, t2, 40                  /* dst text */
    mv      t4, a3                      /* src text */
    mv      t5, a4
.Lrhp_cp_txt:
    lbu     t6, 0(t4)
    sb      t6, 0(t3)
    addi    t4, t4, 1
    addi    t3, t3, 1
    addi    t5, t5, -1
    bnez    t5, .Lrhp_cp_txt
    sb      zero, 0(t3)

    /* Advance next_post_idx & post_count */
    addi    t1, t0, 1
    andi    t2, t1, (ROOM_MAX_POSTS - 1)
    sw      t2, ROOM_OFF_NEXT_POST(a0)
    lw      t3, ROOM_OFF_POST_CNT(a0)
    addi    t3, t3, 1
    sw      t3, ROOM_OFF_POST_CNT(a0)

    mv      a0, t1                      /* slot_idx + 1 */
    ret
.Lrhp_zero:
    li      a0, 0
    ret
.size mc_room_handle_post, .-mc_room_handle_post

/* u32 mc_room_push_next(RoomState *room, u32 sub_idx, u8 *out, u32 out_cap) -> len (0=none) */
.section .text.mc_room_push_next, "ax", @progbits
.balign 4
.globl mc_room_push_next
.type mc_room_push_next, @function
mc_room_push_next:
    beqz    a0, .Lrpn_zero
    beqz    a2, .Lrpn_zero
    lw      t0, ROOM_OFF_SUB_CNT(a0)
    bgeu    a1, t0, .Lrpn_zero

    addi    sp, sp, -176
    sw      ra, 172(sp)
    sw      s0, 168(sp)
    sw      s1, 164(sp)
    sw      s2, 160(sp)
    sw      s3, 156(sp)
    sw      s4, 152(sp)

    mv      s0, a0                      /* room */
    li      t0, ROOM_SUB_STRIDE
    mul     t0, a1, t0
    addi    s1, s0, ROOM_OFF_SUBS
    add     s1, s1, t0                  /* s1 = sub ptr */
    mv      s2, a2                      /* out */
    mv      s3, a3                      /* out_cap */

    /* Skip if pending_ack != 0 or failures >= 3 */
    lw      t0, 36(s1)
    bnez    t0, .Lrpn_none
    lbu     t0, 45(s1)
    li      t1, 3
    bgeu    t0, t1, .Lrpn_none

    /* Scan ring from oldest (next_post_idx) to newest for post.ts > sub.sync_since
     * and post.author != sub.pub */
    lw      t0, ROOM_OFF_NEXT_POST(s0)
    lw      t1, 32(s1)                  /* sub.sync_since */
    li      t2, 0                       /* k = 0..31 */
.Lrpn_scan:
    li      t3, ROOM_MAX_POSTS
    bgeu    t2, t3, .Lrpn_none
    add     t4, t0, t2
    andi    t4, t4, (ROOM_MAX_POSTS - 1)
    li      t5, ROOM_POST_STRIDE
    mul     t5, t4, t5
    addi    s4, s0, ROOM_OFF_POSTS
    add     s4, s4, t5                  /* s4 = post ptr */

    lw      t5, 32(s4)                  /* post.ts */
    beqz    t5, .Lrpn_next_post
    bleu    t5, t1, .Lrpn_next_post

    /* Check author != sub.pub (32 bytes) */
    li      t6, 0
.Lrpn_cmp_auth:
    add     a4, s4, t6
    lbu     a4, 0(a4)
    add     a5, s1, t6
    lbu     a5, 0(a5)
    bne     a4, a5, .Lrpn_found
    addi    t6, t6, 1
    li      a4, MC_PUB_KEY_SIZE
    bltu    t6, a4, .Lrpn_cmp_auth
    /* Same author -> skip */
.Lrpn_next_post:
    addi    t2, t2, 1
    j       .Lrpn_scan

.Lrpn_found:
    lw      t0, 36(s4)                  /* text_len */
    addi    t1, t0, 9                   /* total_len = 4 ts + 1 flags + 4 author + text */
    bgtu    t1, s3, .Lrpn_none

    /* Write [ts LE(4), (2<<2), author[0..4], text] into out (s2) */
    lw      t2, 32(s4)
    sb      t2, 0(s2)
    srli    t3, t2, 8
    sb      t3, 1(s2)
    srli    t3, t2, 16
    sb      t3, 2(s2)
    srli    t3, t2, 24
    sb      t3, 3(s2)
    li      t3, (2 << 2)                /* TXT_TYPE_SIGNED_PLAIN << 2 */
    sb      t3, 4(s2)
    lbu     t3, 0(s4)
    sb      t3, 5(s2)
    lbu     t3, 1(s4)
    sb      t3, 6(s2)
    lbu     t3, 2(s4)
    sb      t3, 7(s2)
    lbu     t3, 3(s4)
    sb      t3, 8(s2)

    addi    t3, s4, 40
    addi    t4, s2, 9
    mv      t5, t0
.Lrpn_cp_t:
    beqz    t5, .Lrpn_ack_hash
    lbu     t6, 0(t3)
    sb      t6, 0(t4)
    addi    t3, t3, 1
    addi    t4, t4, 1
    addi    t5, t5, -1
    j       .Lrpn_cp_t

.Lrpn_ack_hash:
    /* ack = SHA-256(out[0..9+text_len] || sub.pub32)[0..4] LE */
    mv      a0, sp                      /* ctx108 */
    call    mc_sha256_init
    mv      a0, sp
    mv      a1, s2
    lw      t0, 36(s4)
    addi    a2, t0, 9
    call    mc_sha256_update
    mv      a0, sp
    mv      a1, s1                      /* sub.pub32 */
    li      a2, MC_PUB_KEY_SIZE
    call    mc_sha256_update
    mv      a0, sp
    addi    a1, sp, 112                 /* digest32 */
    call    mc_sha256_final

    lbu     t0, 112(sp)
    lbu     t1, 113(sp)
    lbu     t2, 114(sp)
    lbu     t3, 115(sp)
    slli    t1, t1, 8
    slli    t2, t2, 16
    slli    t3, t3, 24
    or      t0, t0, t1
    or      t2, t2, t3
    or      t0, t0, t2
    bnez    t0, .Lrpn_ack_nz
    li      t0, 1
.Lrpn_ack_nz:
    sw      t0, 36(s1)                  /* sub.pending_ack */
    lw      t1, 32(s4)
    sw      t1, 40(s1)                  /* sub.push_ts */
    lw      t1, ROOM_OFF_PUSH_CNT(s0)
    addi    t1, t1, 1
    sw      t1, ROOM_OFF_PUSH_CNT(s0)

    lw      t0, 36(s4)
    addi    a0, t0, 9
    j       .Lrpn_ret

.Lrpn_none:
    li      a0, 0
.Lrpn_ret:
    lw      ra, 172(sp)
    lw      s0, 168(sp)
    lw      s1, 164(sp)
    lw      s2, 160(sp)
    lw      s3, 156(sp)
    lw      s4, 152(sp)
    addi    sp, sp, 176
    ret
.Lrpn_zero:
    li      a0, 0
    ret
.size mc_room_push_next, .-mc_room_push_next

/* u32 mc_room_ack(RoomState *room, u32 ack) -> 1=matched, 0=miss */
.section .text.mc_room_ack, "ax", @progbits
.balign 4
.globl mc_room_ack
.type mc_room_ack, @function
mc_room_ack:
    beqz    a0, .Lrack_no
    beqz    a1, .Lrack_no
    lw      t0, ROOM_OFF_SUB_CNT(a0)
    li      t1, ROOM_MAX_SUBS
    bleu    t0, t1, .Lrack_cnt_ok
    mv      t0, t1
.Lrack_cnt_ok:
    addi    t1, a0, ROOM_OFF_SUBS
.Lrack_loop:
    beqz    t0, .Lrack_no
    lw      t2, 36(t1)                  /* pending_ack */
    bne     t2, a1, .Lrack_next
    lw      t3, 40(t1)                  /* push_ts */
    sw      t3, 32(t1)                  /* sync_since = push_ts */
    sw      zero, 36(t1)                /* pending_ack = 0 */
    sb      zero, 45(t1)                /* failures = 0 */
    li      a0, 1
    ret
.Lrack_next:
    addi    t1, t1, ROOM_SUB_STRIDE
    addi    t0, t0, -1
    j       .Lrack_loop
.Lrack_no:
    li      a0, 0
    ret
.size mc_room_ack, .-mc_room_ack

/* u32 mc_room_cli(RoomState *room, const u8 *cmd, u32 cmd_len, u8 *resp, u32 resp_cap) -> len */
.section .text.mc_room_cli, "ax", @progbits
.balign 4
.globl mc_room_cli
.type mc_room_cli, @function
mc_room_cli:
    beqz    a0, .Lrcli_zero
    beqz    a1, .Lrcli_zero
    beqz    a3, .Lrcli_zero

    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)

    mv      s0, a0                      /* room */
    mv      s1, a1                      /* cmd */
    mv      s2, a2                      /* cmd_len */
    mv      s3, a3                      /* resp */
    li      s4, 0                       /* resp_len */
    mv      s5, a4                      /* resp_cap */

    /* Trim leading spaces */
.Lrcli_ltrim:
    beqz    s2, .Lrcli_done
    lbu     t1, 0(s1)
    li      t2, ' '
    bne     t1, t2, .Lrcli_trim
    addi    s1, s1, 1
    addi    s2, s2, -1
    j       .Lrcli_ltrim

    /* Trim trailing CR/LF/space */
.Lrcli_trim:
    beqz    s2, .Lrcli_done
    add     t0, s1, s2
    lbu     t1, -1(t0)
    li      t2, '\r'
    beq     t1, t2, .Lrcli_tdec
    li      t2, '\n'
    beq     t1, t2, .Lrcli_tdec
    li      t2, ' '
    bne     t1, t2, .Lrcli_dispatch
.Lrcli_tdec:
    addi    s2, s2, -1
    j       .Lrcli_trim

.Lrcli_dispatch:
    /* Check exact "room.post" (empty message) */
    la      a0, .Lrm_cmd_post_bare
    call    .Lrr_eq
    bnez    a0, .Lrcli_empty_post

    /* Check prefix "room.post " (10 bytes) */
    li      t0, 10
    bltu    s2, t0, .Lrcli_chk_stats
    la      t1, .Lrm_cmd_post
    li      t2, 0
.Lrcli_cp_post:
    add     t3, s1, t2
    lbu     t3, 0(t3)
    add     t4, t1, t2
    lbu     t4, 0(t4)
    bne     t3, t4, .Lrcli_chk_stats
    addi    t2, t2, 1
    bltu    t2, t0, .Lrcli_cp_post

    /* Handle room.post <text>, skipping extra leading spaces */
    addi    a3, s1, 10
    addi    a4, s2, -10
.Lrcli_post_sp:
    beqz    a4, .Lrcli_empty_post
    lbu     t0, 0(a3)
    li      t1, ' '
    bne     t0, t1, .Lrcli_post_go
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lrcli_post_sp
.Lrcli_post_go:
    mv      a0, s0
    addi    a1, s0, ROOM_OFF_PUB
    lw      a2, ROOM_OFF_CLOCK(s0)
    addi    a2, a2, 1
    call    mc_room_handle_post
    beqz    a0, .Lrcli_err
    la      a0, .Lrm_str_ok
    call    .Lrr_puts
    j       .Lrcli_done

.Lrcli_empty_post:
    la      a0, .Lrm_str_empty
    call    .Lrr_puts
    j       .Lrcli_done

.Lrcli_chk_stats:
    la      a0, .Lrm_cmd_stats
    call    .Lrr_eq
    beqz    a0, .Lrcli_chk_clear

    la      a0, .Lrm_str_posts
    call    .Lrr_puts
    lw      a0, ROOM_OFF_POST_CNT(s0)
    call    .Lrr_put_u32
    la      a0, .Lrm_str_pushes
    call    .Lrr_puts
    lw      a0, ROOM_OFF_PUSH_CNT(s0)
    call    .Lrr_put_u32
    j       .Lrcli_done

.Lrcli_chk_clear:
    la      a0, .Lrm_cmd_clear
    call    .Lrr_eq
    beqz    a0, .Lrcli_chk_setrep

    sw      zero, ROOM_OFF_NEXT_POST(s0)
    sw      zero, ROOM_OFF_POST_CNT(s0)
    addi    t0, s0, ROOM_OFF_POSTS
    li      t1, (ROOM_MAX_POSTS * ROOM_POST_STRIDE)
.Lrcli_clr_lp:
    sw      zero, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, .Lrcli_clr_lp
    la      a0, .Lrm_str_ok
    call    .Lrr_puts
    j       .Lrcli_done

.Lrcli_chk_setrep:
    la      a0, .Lrm_cmd_setrep
    call    .Lrr_eq
    beqz    a0, .Lrcli_chk_nbrs
    la      a0, .Lrm_str_rep_err
    call    .Lrr_puts
    j       .Lrcli_done

.Lrcli_chk_nbrs:
    la      a0, .Lrm_cmd_nbrs
    call    .Lrr_eq
    beqz    a0, .Lrcli_chk_role
    la      a0, .Lrm_str_notsup
    call    .Lrr_puts
    j       .Lrcli_done

.Lrcli_chk_role:
    la      a0, .Lrm_cmd_role
    call    .Lrr_eq
    beqz    a0, .Lrcli_unk
    la      a0, .Lrm_str_role
    call    .Lrr_puts
    j       .Lrcli_done

.Lrcli_err:
    la      a0, .Lrm_str_err
    call    .Lrr_puts
    j       .Lrcli_done

.Lrcli_unk:
    la      a0, .Lrm_str_unk
    call    .Lrr_puts

.Lrcli_done:
    mv      a0, s4
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    lw      s3, 28(sp)
    lw      s4, 24(sp)
    lw      s5, 20(sp)
    addi    sp, sp, 48
    ret
.Lrcli_zero:
    li      a0, 0
    ret

/* Exact match (s1=cmd, s2=len) == NUL-term a0 -> a0=1/0 */
.Lrr_eq:
    li      t0, 0
1:  add     t1, a0, t0
    lbu     t1, 0(t1)
    beqz    t1, 2f
    bgeu    t0, s2, 3f
    add     t2, s1, t0
    lbu     t2, 0(t2)
    bne     t2, t1, 3f
    addi    t0, t0, 1
    j       1b
2:  bne     t0, s2, 3f
    li      a0, 1
    ret
3:  li      a0, 0
    ret

/* Local puts & put_u32 into (s3, s4, s5) */
.Lrr_puts:
    mv      t0, a0
.Lrr_ps_lp:
    lbu     t1, 0(t0)
    beqz    t1, .Lrr_ps_end
    bgeu    s4, s5, .Lrr_ps_end
    add     t2, s3, s4
    sb      t1, 0(t2)
    addi    s4, s4, 1
    addi    t0, t0, 1
    j       .Lrr_ps_lp
.Lrr_ps_end:
    ret

.Lrr_put_u32:
    addi    sp, sp, -16
    mv      t0, a0
    li      t1, 0
    li      t2, 10
    bnez    t0, .Lrr_u_div
    li      t3, '0'
    sb      t3, 0(sp)
    li      t1, 1
    j       .Lrr_u_emit
.Lrr_u_div:
    beqz    t0, .Lrr_u_emit
    remu    t3, t0, t2
    divu    t0, t0, t2
    addi    t3, t3, '0'
    add     t4, sp, t1
    sb      t3, 0(t4)
    addi    t1, t1, 1
    j       .Lrr_u_div
.Lrr_u_emit:
    addi    t1, t1, -1
    bgeu    s4, s5, .Lrr_u_skip
    add     t4, sp, t1
    lbu     t3, 0(t4)
    add     t5, s3, s4
    sb      t3, 0(t5)
    addi    s4, s4, 1
.Lrr_u_skip:
    bnez    t1, .Lrr_u_emit
    addi    sp, sp, 16
    ret
.size mc_room_cli, .-mc_room_cli
