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
.equ ROOM_MAX_SUBS,             8
.equ ROOM_OFF_POSTS,            500
.equ ROOM_POST_STRIDE,          192
.equ ROOM_MAX_POSTS,            32
.equ ROOM_MAX_TEXT,             151
.equ ROOM_STRUCT_SIZE,          6644

/* BridgeState layout (1068 bytes):
 *   +0..1031:  SeenTable seen (1032B)
 *   +1032:     u32 secret_len
 *   +1036:     u8 secret[32]
 */
.equ BR_OFF_SEEN,               0
.equ BR_OFF_SEC_LEN,            1032
.equ BR_OFF_SECRET,             1036
.equ BR_STRUCT_SIZE,            1068
.equ BR_MAX_FRAME,              250
.equ BR_MAGIC_HI,               0xC0
.equ BR_MAGIC_LO,               0x3E

.section .rodata.region_room, "a", @progbits
.Lts_ctx_str:       .ascii "meshcore-time/1"       /* 15 bytes */
.Lbr_def_secret:    .ascii "LVSITANOS"             /* 9 bytes */
.Lrm_cmd_post:      .asciz "room.post "
.Lrm_cmd_stats:     .asciz "room.stats"
.Lrm_cmd_clear:     .asciz "room.clear"
.Lrm_str_ok:        .asciz "OK"
.Lrm_str_err:       .asciz "Err"
.Lrm_str_unk:       .asciz "Unknown command"
.Lrm_str_posts:     .asciz "posts="
.Lrm_str_pushes:    .asciz " pushes="
.Ljwt_hdr_b64:      .ascii "eyJhbGciOiJFZDI1NTE5IiwidHlwIjoiSldUIn0" /* b64url({"alg":"Ed25519","typ":"JWT"}), 39B */
.Ljwt_hdr_end:
.Ljwt_p1:           .ascii "{\"publicKey\":\""     /* 14B */
.Ljwt_p2:           .ascii "\",\"aud\":\""         /* 9B */
.Ljwt_p3:           .ascii "\",\"iat\":"           /* 8B */
.Ljwt_p4:           .ascii ",\"exp\":"             /* 7B */
.Lb64url_tbl:       .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
.Lrr_hex_tbl:       .ascii "0123456789ABCDEF"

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

    /* Handle room.post <text> */
    mv      a0, s0
    addi    a1, s0, ROOM_OFF_PUB
    lw      a2, ROOM_OFF_CLOCK(s0)
    addi    a2, a2, 1
    addi    a3, s1, 10
    addi    a4, s2, -10
    call    mc_room_handle_post
    beqz    a0, .Lrcli_err
    la      a0, .Lrm_str_ok
    call    .Lrr_puts
    j       .Lrcli_done

.Lrcli_chk_stats:
    li      t0, 10
    bne     s2, t0, .Lrcli_chk_clear
    la      t1, .Lrm_cmd_stats
    li      t2, 0
.Lrcli_cp_st:
    add     t3, s1, t2
    lbu     t3, 0(t3)
    add     t4, t1, t2
    lbu     t4, 0(t4)
    bne     t3, t4, .Lrcli_chk_clear
    addi    t2, t2, 1
    bltu    t2, t0, .Lrcli_cp_st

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
    li      t0, 10
    bne     s2, t0, .Lrcli_unk
    la      t1, .Lrm_cmd_clear
    li      t2, 0
.Lrcli_cp_cl:
    add     t3, s1, t2
    lbu     t3, 0(t3)
    add     t4, t1, t2
    lbu     t4, 0(t4)
    bne     t3, t4, .Lrcli_unk
    addi    t2, t2, 1
    bltu    t2, t0, .Lrcli_cp_cl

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

/* ============================================================================
 * 3. Signed Network Time Sync:
 *    mc_timesync_verify_token(tok85, server_pub32, expected_nonce8_or_null, out_unix_ms) -> 1/0
 *    mc_timesync_apply(st, tok85, server_pub32, expected_nonce8_or_null, rtt_ms) -> 1/0
 * ============================================================================ */

.section .text.mc_timesync_verify_token, "ax", @progbits
.balign 4
.globl mc_timesync_verify_token
.type mc_timesync_verify_token, @function
mc_timesync_verify_token:
    beqz    a0, .Ltsv_fail
    beqz    a1, .Ltsv_fail

    /* Token layout (85B):
     *   [0]:     ver == 1
     *   [1..8]:  unix_ms (u64 LE)
     *   [9..16]: nonce[8]
     *   [17..20]: key_id[4] == SHA-256(server_pub32)[0..4]
     *   [21..84]: Ed25519 sig over "meshcore-time/1" || tok[0..17] (32B) */
    lbu     t0, 0(a0)
    li      t1, TIME_TOKEN_VERSION
    bne     t0, t1, .Ltsv_fail

    /* Optional nonce check */
    beqz    a2, .Ltsv_nonce_ok
    li      t0, 0
    li      t1, 8
.Ltsv_ncmp:
    addi    t2, a0, 9
    add     t2, t2, t0
    lbu     t2, 0(t2)
    add     t3, a2, t0
    lbu     t3, 0(t3)
    bne     t2, t3, .Ltsv_fail
    addi    t0, t0, 1
    bltu    t0, t1, .Ltsv_ncmp
.Ltsv_nonce_ok:

    /* Stack (96B): 0..31 = sha256(pub) / sign_msg32, 64..95 = saved */
    addi    sp, sp, -96
    sw      ra, 92(sp)
    sw      s0, 88(sp)
    sw      s1, 84(sp)
    sw      s2, 80(sp)

    mv      s0, a0                      /* tok85 */
    mv      s1, a1                      /* server_pub32 */
    mv      s2, a3                      /* out_unix_ms */

    /* Verify key_id == SHA-256(server_pub32)[0..4] */
    mv      a0, s1
    li      a1, MC_PUB_KEY_SIZE
    mv      a2, sp
    call    mc_sha256

    li      t0, 0
    li      t1, 4
.Ltsv_kcmp:
    add     t2, sp, t0
    lbu     t2, 0(t2)
    addi    t3, s0, 17
    add     t3, t3, t0
    lbu     t3, 0(t3)
    bne     t2, t3, .Ltsv_pop_fail
    addi    t0, t0, 1
    bltu    t0, t1, .Ltsv_kcmp

    /* Build 32-byte sign message at sp[0..31]: "meshcore-time/1" (15B) || tok[0..17] */
    la      t0, .Lts_ctx_str
    mv      t1, sp
    li      t2, 15
.Ltsv_cp1:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Ltsv_cp1

    mv      t0, s0
    li      t2, 17
.Ltsv_cp2:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Ltsv_cp2

    /* Verify Ed25519 signature */
    mv      a0, s1                      /* pub32 */
    mv      a1, sp                      /* msg32 */
    li      a2, 32
    addi    a3, s0, 21                  /* sig64 */
    call    mc_ed25519_verify
    beqz    a0, .Ltsv_pop_fail

    /* Output unix_ms (8B LE) if out_unix_ms != NULL */
    beqz    s2, .Ltsv_ok
    li      t0, 0
    li      t1, 8
.Ltsv_cp_ms:
    addi    t2, s0, 1
    add     t2, t2, t0
    lbu     t2, 0(t2)
    add     t3, s2, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    bltu    t0, t1, .Ltsv_cp_ms

.Ltsv_ok:
    li      a0, 1
    j       .Ltsv_ret
.Ltsv_pop_fail:
    li      a0, 0
.Ltsv_ret:
    lw      ra, 92(sp)
    lw      s0, 88(sp)
    lw      s1, 84(sp)
    lw      s2, 80(sp)
    addi    sp, sp, 96
    ret
.Ltsv_fail:
    li      a0, 0
    ret
.size mc_timesync_verify_token, .-mc_timesync_verify_token

/* u32 mc_timesync_apply(TimeSyncState *st, const u8 *tok85, const u8 *pub32,
 *                       const u8 *nonce8_or_null, u32 rtt_ms) -> 1=applied, 0=rejected
 *   TimeSyncState (12B): +0 u32 unix_ms_lo, +4 u32 unix_ms_hi, +8 u32 trusted */
.section .text.mc_timesync_apply, "ax", @progbits
.balign 4
.globl mc_timesync_apply
.type mc_timesync_apply, @function
mc_timesync_apply:
    beqz    a0, .Ltsa_fail
    /* For nonce request, enforce RTT <= TIME_MAX_RTT_MS (30000 ms) */
    beqz    a3, .Ltsa_go
    li      t0, TIME_MAX_RTT_MS
    bgtu    a4, t0, .Ltsa_fail

.Ltsa_go:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)

    mv      s0, a0                      /* st */
    mv      s1, a3                      /* nonce8_or_null */
    mv      s2, a4                      /* rtt_ms */

    mv      a0, a1                      /* tok85 */
    mv      a1, a2                      /* pub32 */
    mv      a2, s1                      /* nonce */
    mv      a3, sp                      /* out_unix_ms at sp[0..7] */
    call    mc_timesync_verify_token
    beqz    a0, .Ltsa_pop_fail

    lw      t0, 0(sp)                   /* new_lo */
    lw      t1, 4(sp)                   /* new_hi */

    bnez    s1, .Ltsa_nonce_apply
    /* Beacon: enforce strictly forward-only (new > cur) */
    lw      t2, 0(s0)                   /* cur_lo */
    lw      t3, 4(s0)                   /* cur_hi */
    bltu    t1, t3, .Ltsa_pop_fail
    bgtu    t1, t3, .Ltsa_store
    bleu    t0, t2, .Ltsa_pop_fail
    j       .Ltsa_store

.Ltsa_nonce_apply:
    /* Fresh nonce answer: add rtt_ms / 2, may move clock forward OR backward */
    srli    t2, s2, 1
    add     t3, t0, t2
    sltu    t4, t3, t0                  /* carry */
    mv      t0, t3
    add     t1, t1, t4

.Ltsa_store:
    sw      t0, 0(s0)
    sw      t1, 4(s0)
    li      t2, 1
    sw      t2, 8(s0)
    li      a0, 1
    j       .Ltsa_ret

.Ltsa_pop_fail:
    li      a0, 0
.Ltsa_ret:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    lw      s2, 16(sp)
    addi    sp, sp, 32
    ret
.Ltsa_fail:
    li      a0, 0
    ret
.size mc_timesync_apply, .-mc_timesync_apply

/* ============================================================================
 * 4. ESP-NOW Bridge (LVSITANOS + Fletcher-16 + Anti-Loop SeenTable)
 * ============================================================================ */

/* u16 mc_fletcher16(const u8 *data, u32 len) -> (b << 8) | a */
.section .text.mc_fletcher16, "ax", @progbits
.balign 4
.globl mc_fletcher16
.type mc_fletcher16, @function
mc_fletcher16:
    li      t0, 0                       /* a */
    li      t1, 0                       /* b */
    li      t2, 255
.Lf16_loop:
    beqz    a1, .Lf16_done
    lbu     t3, 0(a0)
    add     t0, t0, t3
    remu    t0, t0, t2
    add     t1, t1, t0
    remu    t1, t1, t2
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Lf16_loop
.Lf16_done:
    slli    t1, t1, 8
    or      a0, t1, t0
    ret
.size mc_fletcher16, .-mc_fletcher16

/* void mc_bridge_init(BridgeState *b, const u8 *secret, u32 secret_len) */
.section .text.mc_bridge_init, "ax", @progbits
.balign 4
.globl mc_bridge_init
.type mc_bridge_init, @function
mc_bridge_init:
    beqz    a0, .Lbi_ret
    mv      t0, a0
    li      t1, BR_STRUCT_SIZE
.Lbi_zero:
    sw      zero, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, .Lbi_zero

    bnez    a1, .Lbi_custom
    la      a1, .Lbr_def_secret         /* default "LVSITANOS" */
    li      a2, 9
.Lbi_custom:
    li      t0, 32
    bleu    a2, t0, .Lbi_len_ok
    mv      a2, t0
.Lbi_len_ok:
    sw      a2, BR_OFF_SEC_LEN(a0)
    addi    t0, a0, BR_OFF_SECRET
    mv      t1, a2
.Lbi_cp:
    beqz    t1, .Lbi_ret
    lbu     t2, 0(a1)
    sb      t2, 0(t0)
    addi    a1, a1, 1
    addi    t0, t0, 1
    addi    t1, t1, -1
    j       .Lbi_cp
.Lbi_ret:
    ret
.size mc_bridge_init, .-mc_bridge_init

/* Internal XOR helper: xor(buf=a0, len=a1, secret=a2, sec_len=a3) */
.section .text.mc_bridge_xor, "ax", @progbits
.balign 4
.type mc_bridge_xor, @function
mc_bridge_xor:
    beqz    a3, .Lbx_ret
    li      t0, 0                       /* idx in secret */
.Lbx_loop:
    beqz    a1, .Lbx_ret
    lbu     t1, 0(a0)
    add     t2, a2, t0
    lbu     t2, 0(t2)
    xor     t1, t1, t2
    sb      t1, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, -1
    addi    t0, t0, 1
    bltu    t0, a3, .Lbx_loop
    li      t0, 0
    j       .Lbx_loop
.Lbx_ret:
    ret
.size mc_bridge_xor, .-mc_bridge_xor

/* i32 mc_bridge_wrap(BridgeState *b, const Packet *pkt, u8 *out250, u32 cap) -> len or -1 */
.section .text.mc_bridge_wrap, "ax", @progbits
.balign 4
.globl mc_bridge_wrap
.type mc_bridge_wrap, @function
mc_bridge_wrap:
    beqz    a0, .Lbw_err
    beqz    a1, .Lbw_err
    beqz    a2, .Lbw_err

    /* Stack: 0..7 = hash8, 16..271 = raw255, 288..319 = saved */
    addi    sp, sp, -320
    sw      ra, 316(sp)
    sw      s0, 312(sp)
    sw      s1, 308(sp)
    sw      s2, 304(sp)
    sw      s3, 300(sp)
    sw      s4, 296(sp)

    mv      s0, a0                      /* b */
    mv      s1, a1                      /* pkt */
    mv      s2, a2                      /* out */
    mv      s3, a3                      /* cap */

    /* Anti-loop check via SeenTable */
    mv      a0, s1
    mv      a1, sp
    call    mc_packet_hash
    addi    a0, s0, BR_OFF_SEEN
    mv      a1, sp
    call    mc_seen_check_add
    bnez    a0, .Lbw_pop_err            /* already bridged! */

    /* Encode packet to wire format */
    mv      a0, s1
    addi    a1, sp, 16
    call    mc_packet_encode
    blez    a0, .Lbw_pop_err
    mv      s4, a0                      /* n */
    addi    t0, s4, 4
    li      t1, BR_MAX_FRAME
    bgtu    t0, t1, .Lbw_pop_err
    bgtu    t0, s3, .Lbw_pop_err

    /* Magic 0xC03E BE */
    li      t0, BR_MAGIC_HI
    sb      t0, 0(s2)
    li      t0, BR_MAGIC_LO
    sb      t0, 1(s2)

    /* Fletcher-16 BE */
    addi    a0, sp, 16
    mv      a1, s4
    call    mc_fletcher16
    srli    t0, a0, 8
    sb      t0, 2(s2)
    sb      a0, 3(s2)

    /* Copy raw packet to out[4..4+n] */
    addi    t0, sp, 16
    addi    t1, s2, 4
    mv      t2, s4
.Lbw_cp:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lbw_cp

    /* XOR out[2..4+n] with secret */
    addi    a0, s2, 2
    addi    a1, s4, 2
    addi    a2, s0, BR_OFF_SECRET
    lw      a3, BR_OFF_SEC_LEN(s0)
    call    mc_bridge_xor

    addi    a0, s4, 4
    j       .Lbw_ret

.Lbw_pop_err:
    li      a0, -1
.Lbw_ret:
    lw      ra, 316(sp)
    lw      s0, 312(sp)
    lw      s1, 308(sp)
    lw      s2, 304(sp)
    lw      s3, 300(sp)
    lw      s4, 296(sp)
    addi    sp, sp, 320
    ret
.Lbw_err:
    li      a0, -1
    ret
.size mc_bridge_wrap, .-mc_bridge_wrap

/* u32 mc_bridge_unwrap(BridgeState *b, const u8 *frame, u32 len, Packet *out) -> 1=ok, 0=drop */
.section .text.mc_bridge_unwrap, "ax", @progbits
.balign 4
.globl mc_bridge_unwrap
.type mc_bridge_unwrap, @function
mc_bridge_unwrap:
    beqz    a0, .Lbu_fail
    beqz    a1, .Lbu_fail
    beqz    a3, .Lbu_fail
    li      t0, 4
    bltu    a2, t0, .Lbu_fail
    li      t0, BR_MAX_FRAME
    bgtu    a2, t0, .Lbu_fail

    /* Verify magic 0xC03E BE */
    lbu     t0, 0(a1)
    li      t1, BR_MAGIC_HI
    bne     t0, t1, .Lbu_fail
    lbu     t0, 1(a1)
    li      t1, BR_MAGIC_LO
    bne     t0, t1, .Lbu_fail

    /* Stack: 0..7 = hash8, 16..271 = unxored frame[2..len], 288..319 = saved */
    addi    sp, sp, -320
    sw      ra, 316(sp)
    sw      s0, 312(sp)
    sw      s1, 308(sp)
    sw      s2, 304(sp)

    mv      s0, a0                      /* b */
    addi    s1, a2, -2                  /* body_len = len - 2 */
    mv      s2, a3                      /* out_pkt */

    /* Copy frame[2..len] -> sp[16..] */
    addi    t0, a1, 2
    addi    t1, sp, 16
    mv      t2, s1
.Lbu_cp:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lbu_cp

    /* Un-XOR with bridge secret */
    addi    a0, sp, 16
    mv      a1, s1
    addi    a2, s0, BR_OFF_SECRET
    lw      a3, BR_OFF_SEC_LEN(s0)
    call    mc_bridge_xor

    /* Verify Fletcher-16 */
    addi    a0, sp, 18
    addi    a1, s1, -2
    call    mc_fletcher16
    lbu     t0, 16(sp)
    lbu     t1, 17(sp)
    slli    t0, t0, 8
    or      t0, t0, t1
    bne     a0, t0, .Lbu_pop_fail

    /* Parse wire packet */
    addi    a0, sp, 18
    addi    a1, s1, -2
    mv      a2, s2
    call    mc_packet_parse
    beqz    a0, .Lbu_pop_fail

    /* Anti-loop check via SeenTable */
    mv      a0, s2
    mv      a1, sp
    call    mc_packet_hash
    addi    a0, s0, BR_OFF_SEEN
    mv      a1, sp
    call    mc_seen_check_add
    bnez    a0, .Lbu_pop_fail

    li      a0, 1
    j       .Lbu_ret

.Lbu_pop_fail:
    li      a0, 0
.Lbu_ret:
    lw      ra, 316(sp)
    lw      s0, 312(sp)
    lw      s1, 308(sp)
    lw      s2, 304(sp)
    addi    sp, sp, 320
    ret
.Lbu_fail:
    li      a0, 0
    ret
.size mc_bridge_unwrap, .-mc_bridge_unwrap

/* ============================================================================
 * 5. Uplink: MQTT 3.1.1, WebSocket RFC 6455 & Ed25519 JWT
 * ============================================================================ */

/* Internal helper: write MQTT remaining-length varint of a0 into buf a1 -> returns bytes written */
.section .text.mc_mqtt_varint, "ax", @progbits
.balign 4
.type mc_mqtt_varint, @function
mc_mqtt_varint:
    li      t0, 0
.Lmv_lp:
    andi    t1, a0, 0x7F
    srli    a0, a0, 7
    beqz    a0, .Lmv_last
    ori     t1, t1, 0x80
.Lmv_last:
    add     t2, a1, t0
    sb      t1, 0(t2)
    addi    t0, t0, 1
    bnez    a0, .Lmv_lp
    mv      a0, t0
    ret
.size mc_mqtt_varint, .-mc_mqtt_varint

/* u32 mc_mqtt_encode_connect(const u8 *cid, u32 cid_len, const u8 *user, u32 user_len,
 *                            const u8 *pass, u32 pass_len, u32 keepalive,
 *                            u8 *out, [sp+0]=u32 out_cap) -> encoded len (0 on err) */
.section .text.mc_mqtt_encode_connect, "ax", @progbits
.balign 4
.globl mc_mqtt_encode_connect
.type mc_mqtt_encode_connect, @function
mc_mqtt_encode_connect:
    lw      t6, 0(sp)                   /* 9th arg: out_cap */
    beqz    a7, .Lmec_zero

    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    /* Compute remaining length:
     *   10 (proto name+lvl+flags+ka) + (2 + cid_len) +
     *   (user_len ? 2 + user_len : 0) + (pass_len ? 2 + pass_len : 0) */
    addi    s0, a1, 12                  /* 10 + 2 + cid_len */
    li      s1, 0x02                    /* flags: clean session */
    beqz    a3, .Lmec_no_u
    ori     s1, s1, 0x80                /* username flag */
    addi    s0, s0, 2
    add     s0, s0, a3
.Lmec_no_u:
    beqz    a5, .Lmec_no_p
    ori     s1, s1, 0x40                /* password flag */
    addi    s0, s0, 2
    add     s0, s0, a5
.Lmec_no_p:

    /* Check total length <= out_cap (varint <= 4B; compute exact) */
    addi    t0, s0, 5
    bgtu    t0, t6, .Lmec_pop_zero

    mv      s2, a0                      /* cid */
    mv      s3, a1                      /* cid_len */
    mv      s4, a2                      /* user */
    mv      s5, a3                      /* user_len */
    mv      s6, a7                      /* out base */

    /* Fixed header */
    li      t0, 0x10                    /* CONNECT */
    sb      t0, 0(s6)
    mv      a0, s0
    addi    a1, s6, 1
    call    mc_mqtt_varint
    addi    t0, a0, 1
    add     t0, s6, t0                  /* write cursor t0 */

    /* Variable header: [0x00, 0x04, 'M','Q','T','T', 0x04, flags, ka_hi, ka_lo] */
    sb      zero, 0(t0)
    li      t1, 4
    sb      t1, 1(t0)
    li      t1, 'M'
    sb      t1, 2(t0)
    li      t1, 'Q'
    sb      t1, 3(t0)
    li      t1, 'T'
    sb      t1, 4(t0)
    sb      t1, 5(t0)
    li      t1, 4                       /* MQTT 3.1.1 */
    sb      t1, 6(t0)
    sb      s1, 7(t0)                   /* flags */
    srli    t1, a6, 8
    sb      t1, 8(t0)                   /* keepalive hi */
    sb      a6, 9(t0)                   /* keepalive lo */
    addi    t0, t0, 10

    /* Client ID string */
    srli    t1, s3, 8
    sb      t1, 0(t0)
    sb      s3, 1(t0)
    addi    t0, t0, 2
    mv      t1, s2
    mv      t2, s3
.Lmec_cp_cid:
    beqz    t2, .Lmec_u_str
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    j       .Lmec_cp_cid

.Lmec_u_str:
    beqz    s5, .Lmec_p_str
    srli    t1, s5, 8
    sb      t1, 0(t0)
    sb      s5, 1(t0)
    addi    t0, t0, 2
    mv      t1, s4
    mv      t2, s5
.Lmec_cp_u:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Lmec_cp_u

.Lmec_p_str:
    beqz    a5, .Lmec_done
    srli    t1, a5, 8
    sb      t1, 0(t0)
    sb      a5, 1(t0)
    addi    t0, t0, 2
    mv      t1, a4
    mv      t2, a5
.Lmec_cp_p:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Lmec_cp_p

.Lmec_done:
    sub     a0, t0, s6
    j       .Lmec_ret
.Lmec_pop_zero:
    li      a0, 0
.Lmec_ret:
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    lw      s3, 28(sp)
    lw      s4, 24(sp)
    lw      s5, 20(sp)
    lw      s6, 16(sp)
    addi    sp, sp, 48
    ret
.Lmec_zero:
    li      a0, 0
    ret
.size mc_mqtt_encode_connect, .-mc_mqtt_encode_connect

/* u32 mc_mqtt_encode_publish(const u8 *topic, u32 topic_len, const u8 *pay, u32 pay_len,
 *                            u32 qos_retain_id, u8 *out, u32 out_cap) -> encoded len
 *   qos_retain_id: bit0=retain, bits1..2=qos (0..1), bits16..31=packet_id */
.section .text.mc_mqtt_encode_publish, "ax", @progbits
.balign 4
.globl mc_mqtt_encode_publish
.type mc_mqtt_encode_publish, @function
mc_mqtt_encode_publish:
    beqz    a0, .Lmep_zero
    beqz    a5, .Lmep_zero

    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)

    mv      s0, a0                      /* topic */
    mv      s1, a1                      /* topic_len */
    mv      s2, a5                      /* out */

    srli    t1, a4, 1
    andi    t1, t1, 3                   /* qos */
    andi    t2, a4, 1                   /* retain */

    /* rem_len = 2 + topic_len + (qos>0 ? 2 : 0) + pay_len */
    addi    t0, s1, 2
    add     t0, t0, a3
    beqz    t1, .Lmep_no_id_len
    addi    t0, t0, 2
.Lmep_no_id_len:
    addi    t3, t0, 5
    bgtu    t3, a6, .Lmep_pop_zero

    /* Fixed header byte: 0x30 | (qos << 1) | retain */
    slli    t3, t1, 1
    or      t3, t3, t2
    ori     t3, t3, 0x30
    sb      t3, 0(s2)

    mv      a0, t0
    addi    a1, s2, 1
    call    mc_mqtt_varint
    addi    t0, a0, 1
    add     t0, s2, t0                  /* cursor */

    /* Topic BE16 + bytes */
    srli    t3, s1, 8
    sb      t3, 0(t0)
    sb      s1, 1(t0)
    addi    t0, t0, 2
    mv      t3, s0
    mv      t4, s1
.Lmep_cp_t:
    beqz    t4, .Lmep_chk_id
    lbu     t5, 0(t3)
    sb      t5, 0(t0)
    addi    t3, t3, 1
    addi    t0, t0, 1
    addi    t4, t4, -1
    j       .Lmep_cp_t

.Lmep_chk_id:
    srli    t1, a4, 1
    andi    t1, t1, 3
    beqz    t1, .Lmep_cp_pay_pre
    srli    t3, a4, 24                  /* id hi */
    sb      t3, 0(t0)
    srli    t3, a4, 16                  /* id lo */
    sb      t3, 1(t0)
    addi    t0, t0, 2

.Lmep_cp_pay_pre:
    beqz    a3, .Lmep_done
    mv      t3, a2
    mv      t4, a3
.Lmep_cp_p:
    lbu     t5, 0(t3)
    sb      t5, 0(t0)
    addi    t3, t3, 1
    addi    t0, t0, 1
    addi    t4, t4, -1
    bnez    t4, .Lmep_cp_p

.Lmep_done:
    sub     a0, t0, s2
    j       .Lmep_ret
.Lmep_pop_zero:
    li      a0, 0
.Lmep_ret:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    lw      s2, 16(sp)
    addi    sp, sp, 32
    ret
.Lmep_zero:
    li      a0, 0
    ret
.size mc_mqtt_encode_publish, .-mc_mqtt_encode_publish

/* u32 mc_ws_frame_encode(u8 opcode, const u8 *pay, u32 pay_len,
 *                        const u8 *mask4, u8 *out, u32 out_cap) -> encoded len */
.section .text.mc_ws_frame_encode, "ax", @progbits
.balign 4
.globl mc_ws_frame_encode
.type mc_ws_frame_encode, @function
mc_ws_frame_encode:
    beqz    a3, .Lws_zero
    beqz    a4, .Lws_zero

    /* Header len: 6 if pay_len < 126 else 8 (up to 65535) */
    li      t0, 126
    bltu    a2, t0, .Lws_short_hdr
    li      t1, 65535
    bgtu    a2, t1, .Lws_zero
    addi    t2, a2, 8
    bgtu    t2, a5, .Lws_zero
    andi    t3, a0, 0x0F
    ori     t3, t3, 0x80                /* FIN=1 */
    sb      t3, 0(a4)
    li      t3, (0x80 | 126)            /* MASK=1, len=126 */
    sb      t3, 1(a4)
    srli    t3, a2, 8
    sb      t3, 2(a4)
    sb      a2, 3(a4)
    addi    t4, a4, 4
    j       .Lws_mask

.Lws_short_hdr:
    addi    t2, a2, 6
    bgtu    t2, a5, .Lws_zero
    andi    t3, a0, 0x0F
    ori     t3, t3, 0x80
    sb      t3, 0(a4)
    ori     t3, a2, 0x80                /* MASK=1 | len */
    sb      t3, 1(a4)
    addi    t4, a4, 2

.Lws_mask:
    /* Write 4-byte mask */
    lbu     t0, 0(a3)
    sb      t0, 0(t4)
    lbu     t0, 1(a3)
    sb      t0, 1(t4)
    lbu     t0, 2(a3)
    sb      t0, 2(t4)
    lbu     t0, 3(a3)
    sb      t0, 3(t4)
    addi    t4, t4, 4

    /* Masked payload */
    li      t0, 0
.Lws_cp:
    bgeu    t0, a2, .Lws_done
    add     t1, a1, t0
    lbu     t1, 0(t1)
    andi    t3, t0, 3
    add     t3, a3, t3
    lbu     t3, 0(t3)
    xor     t1, t1, t3
    add     t5, t4, t0
    sb      t1, 0(t5)
    addi    t0, t0, 1
    j       .Lws_cp

.Lws_done:
    mv      a0, t2
    ret
.Lws_zero:
    li      a0, 0
    ret
.size mc_ws_frame_encode, .-mc_ws_frame_encode

/* Internal helper: base64url (no padding) a0=in, a1=in_len, a2=out -> returns out_len */
.section .text.mc_base64url, "ax", @progbits
.balign 4
.type mc_base64url, @function
mc_base64url:
    la      t6, .Lb64url_tbl
    mv      t0, a2                      /* out cursor */
.Lb64_loop:
    beqz    a1, .Lb64_done
    lbu     t1, 0(a0)
    slli    t1, t1, 16
    li      t2, 1                       /* chunk len = 1..3 */
    li      t3, 1
    beq     a1, t3, .Lb64_emit
    lbu     t4, 1(a0)
    slli    t4, t4, 8
    or      t1, t1, t4
    li      t2, 2
    li      t3, 2
    beq     a1, t3, .Lb64_emit
    lbu     t4, 2(a0)
    or      t1, t1, t4
    li      t2, 3

.Lb64_emit:
    /* Emit (t2 + 1) base64url chars */
    srli    t3, t1, 18
    andi    t3, t3, 63
    add     t3, t6, t3
    lbu     t3, 0(t3)
    sb      t3, 0(t0)
    srli    t3, t1, 12
    andi    t3, t3, 63
    add     t3, t6, t3
    lbu     t3, 0(t3)
    sb      t3, 1(t0)
    addi    t0, t0, 2

    li      t4, 2
    bltu    t2, t4, .Lb64_adv
    srli    t3, t1, 6
    andi    t3, t3, 63
    add     t3, t6, t3
    lbu     t3, 0(t3)
    sb      t3, 0(t0)
    addi    t0, t0, 1

    li      t4, 3
    bltu    t2, t4, .Lb64_adv
    andi    t3, t1, 63
    add     t3, t6, t3
    lbu     t3, 0(t3)
    sb      t3, 0(t0)
    addi    t0, t0, 1

.Lb64_adv:
    add     a0, a0, t2
    sub     a1, a1, t2
    j       .Lb64_loop

.Lb64_done:
    sub     a0, t0, a2
    ret
.size mc_base64url, .-mc_base64url

/* u32 mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32, const u8 *aud, u32 aud_len,
 *                          u32 iat, u8 *out, u32 out_cap) -> jwt_len
 *   Builds exact LetsMesh/ommesh Ed25519 JWT (uplink.rs):
 *     b64url({"alg":"Ed25519","typ":"JWT"}) + "." +
 *     b64url({"publicKey":"<64HEX>","aud":"<aud>","iat":<iat>,"exp":<iat+3600>}) + "." +
 *     <128 UPPER HEX of Ed25519 signature> */
.section .text.mc_jwt_build_ed25519, "ax", @progbits
.balign 4
.globl mc_jwt_build_ed25519
.type mc_jwt_build_ed25519, @function
mc_jwt_build_ed25519:
    beqz    a0, .Ljwt_zero
    beqz    a1, .Ljwt_zero
    beqz    a5, .Ljwt_zero
    li      t0, 64
    bgtu    a3, t0, .Ljwt_zero          /* cap aud_len <= 64 */
    li      t0, 420
    bltu    a6, t0, .Ljwt_zero          /* require >= 420B out_cap */

    /* Stack (320B):
     *   0..223:   payload JSON buffer (max ~190B)
     *   224..287: sig64 (64B)
     *   288..319: saved ra, s0..s6
     */
    addi    sp, sp, -320
    sw      ra, 316(sp)
    sw      s0, 312(sp)
    sw      s1, 308(sp)
    sw      s2, 304(sp)
    sw      s3, 300(sp)
    sw      s4, 296(sp)
    sw      s5, 292(sp)
    sw      s6, 288(sp)

    mv      s0, a0                      /* prv64 */
    mv      s1, a1                      /* pub32 */
    mv      s2, a2                      /* aud */
    mv      s3, a3                      /* aud_len */
    mv      s4, a4                      /* iat */
    mv      s5, a5                      /* out */

    /* 1. Build payload JSON into sp[0..] */
    mv      t0, sp                      /* json cursor */
    la      t1, .Ljwt_p1
    li      t2, 14
.Ljwt_cp1:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Ljwt_cp1

    /* 64 uppercase hex chars of pub32 */
    la      t6, .Lrr_hex_tbl
    mv      t1, s1
    li      t2, MC_PUB_KEY_SIZE
.Ljwt_phex:
    lbu     t3, 0(t1)
    srli    t4, t3, 4
    add     t4, t6, t4
    lbu     t4, 0(t4)
    sb      t4, 0(t0)
    andi    t4, t3, 0x0F
    add     t4, t6, t4
    lbu     t4, 0(t4)
    sb      t4, 1(t0)
    addi    t1, t1, 1
    addi    t0, t0, 2
    addi    t2, t2, -1
    bnez    t2, .Ljwt_phex

    la      t1, .Ljwt_p2
    li      t2, 9
.Ljwt_cp2:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Ljwt_cp2

    /* Copy aud */
    mv      t1, s2
    mv      t2, s3
.Ljwt_cpaud:
    beqz    t2, .Ljwt_p3_go
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    j       .Ljwt_cpaud

.Ljwt_p3_go:
    la      t1, .Ljwt_p3
    li      t2, 8
.Ljwt_cp3:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Ljwt_cp3

    /* Decimal iat */
    mv      a0, s4
    mv      a1, t0
    call    .Ljwt_write_u32
    mv      t0, a0

    la      t1, .Ljwt_p4
    li      t2, 7
.Ljwt_cp4:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Ljwt_cp4

    /* Decimal exp = iat + 3600 */
    li      t1, 3600
    add     a0, s4, t1
    mv      a1, t0
    call    .Ljwt_write_u32
    mv      t0, a0
    li      t1, '}'
    sb      t1, 0(t0)
    addi    t0, t0, 1
    sub     s6, t0, sp                  /* s6 = payload_json_len */

    /* 2. Write b64url(header) + "." + b64url(payload) into out (s5) */
    la      t1, .Ljwt_hdr_b64
    mv      t0, s5
    li      t2, (.Ljwt_hdr_end - .Ljwt_hdr_b64) /* 39 */
.Ljwt_cph:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Ljwt_cph
    li      t3, '.'
    sb      t3, 0(t0)
    addi    t0, t0, 1

    mv      a0, sp
    mv      a1, s6
    mv      a2, t0
    call    mc_base64url
    addi    s6, a0, 40                  /* signed_len = 39 + 1 + b64_payload_len */

    /* 3. Ed25519 sign out[0..signed_len] -> sp[224..287] */
    mv      a0, s0                      /* prv64 */
    mv      a1, s1                      /* pub32 */
    mv      a2, s5                      /* msg */
    mv      a3, s6                      /* msg_len */
    addi    a4, sp, 224                 /* sig64 */
    call    mc_ed25519_sign

    /* 4. Append "." + 128 uppercase hex chars of sig64 */
    add     t0, s5, s6
    li      t1, '.'
    sb      t1, 0(t0)
    addi    t0, t0, 1
    la      t6, .Lrr_hex_tbl
    addi    t1, sp, 224
    li      t2, MC_SIGNATURE_SIZE       /* 64 */
.Ljwt_shex:
    lbu     t3, 0(t1)
    srli    t4, t3, 4
    add     t4, t6, t4
    lbu     t4, 0(t4)
    sb      t4, 0(t0)
    andi    t4, t3, 0x0F
    add     t4, t6, t4
    lbu     t4, 0(t4)
    sb      t4, 1(t0)
    addi    t1, t1, 1
    addi    t0, t0, 2
    addi    t2, t2, -1
    bnez    t2, .Ljwt_shex

    sub     a0, t0, s5                  /* total JWT length */
    lw      ra, 316(sp)
    lw      s0, 312(sp)
    lw      s1, 308(sp)
    lw      s2, 304(sp)
    lw      s3, 300(sp)
    lw      s4, 296(sp)
    lw      s5, 292(sp)
    lw      s6, 288(sp)
    addi    sp, sp, 320
    ret
.Ljwt_zero:
    li      a0, 0
    ret

/* Local helper: write decimal u32 a0 to buf a1 -> returns updated ptr in a0 */
.Ljwt_write_u32:
    addi    sp, sp, -16
    li      t1, 0
    li      t2, 10
    bnez    a0, .Ljwu_div
    li      t3, '0'
    sb      t3, 0(a1)
    addi    a0, a1, 1
    addi    sp, sp, 16
    ret
.Ljwu_div:
    beqz    a0, .Ljwu_emit
    remu    t3, a0, t2
    divu    a0, a0, t2
    addi    t3, t3, '0'
    add     t4, sp, t1
    sb      t3, 0(t4)
    addi    t1, t1, 1
    j       .Ljwu_div
.Ljwu_emit:
    addi    t1, t1, -1
    add     t4, sp, t1
    lbu     t3, 0(t4)
    sb      t3, 0(a1)
    addi    a1, a1, 1
    bnez    t1, .Ljwu_emit
    mv      a0, a1
    addi    sp, sp, 16
    ret
.size mc_jwt_build_ed25519, .-mc_jwt_build_ed25519
