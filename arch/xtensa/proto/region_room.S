/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Regions, Room Server, Signed Time Sync,
 * ESP-NOW Bridge, MQTT 3.1.1, WebSocket RFC 6455 & Ed25519 JWT
 * Port of crates/meshcore/src/{region.rs, repeater/room.rs, timesync.rs,
 * bridge.rs, uplink.rs}.
 * Windowed ABI, dc232b + ESP32-S3 compatible (ZERO muluh/mulsh/quou/remu!).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

/* RegionTable layout (136 bytes):
 *   +0   u32 wildcard_flags (bit 0 = REGION_DENY_FLOOD)
 *   +4   u32 count (0..32)
 *   +8   32 entries x 4 bytes: (+0 u16 code, +2 u8 flags, +3 u8 pad)
 */
.equ REGT_OFF_WFLAGS,           0
.equ REGT_OFF_COUNT,            4
.equ REGT_OFF_ENTRIES,          8
.equ REGT_MAX_ENTRIES,          32

/* RoomState layout (2872 bytes):
 *   +0    u8[32]  pub_key
 *   +32   u32     post_head (0..15)
 *   +36   u32     post_count (0..16)
 *   +40   u32     num_posted
 *   +44   u32     num_pushes
 *   +48   u32     sub_count (0..8)
 *   +52   u32     next_sub_idx
 *   +56   subs[8] x 24B = 192B:
 *           +0..5   pub_prefix6
 *           +6      perm (0=guest, 1=rw, 2=admin)
 *           +7      push_failures
 *           +8..11  sync_since
 *           +12..15 pending_ack
 *           +16..19 push_post_ts
 *           +20..23 last_ts
 *   +248  posts[16] x 164B = 2624B:
 *           +0..3   author_pfx4
 *           +4..7   timestamp
 *           +8..9   text_len
 *           +10..11 pad
 *           +12..163 text[152] (max 151 + NUL)
 */
.equ ROOM_OFF_PUB,              0
.equ ROOM_OFF_PHEAD,            32
.equ ROOM_OFF_PCOUNT,           36
.equ ROOM_OFF_NUM_POSTED,       40
.equ ROOM_OFF_NUM_PUSHES,       44
.equ ROOM_OFF_SUB_CNT,          48
.equ ROOM_OFF_SUB_NEXT,         52
.equ ROOM_OFF_SUBS,             56
.equ ROOM_SUB_STRIDE,           24
.equ ROOM_MAX_SUBS,             8
.equ ROOM_OFF_POSTS,            248
.equ ROOM_POST_STRIDE,          164
.equ ROOM_MAX_POSTS,            16
.equ ROOM_TEXT_MAX,             151

/* BridgeState layout (1056 bytes):
 *   +0    SeenTable (1032 bytes)
 *   +1032 u32 secret_len (0 -> default "LVSITANOS")
 *   +1036 u8[20] secret
 */
.equ BR_OFF_SEEN,               0
.equ BR_OFF_SECLEN,             1032
.equ BR_OFF_SECRET,             1036
.equ BR_MAGIC_HI,               0xC0
.equ BR_MAGIC_LO,               0x3E
.equ BR_MAX_FRAME,              250

/* MqttConnectOpts layout (44 bytes):
 *   +0  const u8 *client_id, +4  u32 client_id_len
 *   +8  const u8 *user,      +12 u32 user_len
 *   +16 const u8 *pass,      +20 u32 pass_len
 *   +24 const u8 *will_topic,+28 u32 will_topic_len
 *   +32 const u8 *will_pay,  +36 u32 will_pay_len
 *   +40 u16 keepalive, +42 u8 will_qos, +43 u8 will_retain
 */
.equ MQC_OFF_CID,               0
.equ MQC_OFF_CID_LEN,           4
.equ MQC_OFF_USER,              8
.equ MQC_OFF_USER_LEN,          12
.equ MQC_OFF_PASS,              16
.equ MQC_OFF_PASS_LEN,          20
.equ MQC_OFF_WTOPIC,            24
.equ MQC_OFF_WTOPIC_LEN,        28
.equ MQC_OFF_WPAY,              32
.equ MQC_OFF_WPAY_LEN,          36
.equ MQC_OFF_KEEPALIVE,         40
.equ MQC_OFF_WQOS,              42
.equ MQC_OFF_WRETAIN,           43

    .section .rodata
    .align 4
.Lstr_time_ctx:     .ascii "meshcore-time/1"
.Lstr_lvsitanos:    .ascii "LVSITANOS"
.Lstr_mqtt_proto:   .ascii "MQTT"
.Lb64url_alpha:     .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
.Lhex_upper:        .ascii "0123456789ABCDEF"
.Ljwt_hdr_b64:      .ascii "eyJhbGciOiJFZDI1NTE5IiwidHlwIjoiSldUIn0."
.equ JWT_HDR_B64_LEN, 40
.Ljwt_p1:           .asciz "{\"publicKey\":\""
.Ljwt_p2:           .asciz "\",\"aud\":\""
.Ljwt_p3:           .asciz "\",\"iat\":"
.Ljwt_p4:           .asciz ",\"exp\":"

.Lrcli_room_post:   .asciz "room.post"
.Lrcli_set_rep_on:  .asciz "set repeat on"
.Lrcli_neighbors:   .asciz "neighbors"
.Lrcli_disc_nbr:    .asciz "discover.neighbors"
.Lrcli_get_role:    .asciz "get role"
.Lrcli_ok:          .asciz "OK"
.Lrcli_err_empty:   .asciz "ERR empty message"
.Lrcli_err_rep:     .asciz "ERR - repeat now deprecated"
.Lrcli_not_sup:     .asciz "not supported"
.Lrcli_unknown:     .asciz "Unknown command"
.Lrcli_role_resp:   .asciz "> room_server"

    .text

/* ============================================================================
 * 1. REGIONS: transport codes, keys, packet HMAC code, filter
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * void mc_region_transport_key(const u8 *name, u32 len, u8 *key16)
 *   a2 = name, a3 = len, a4 = key16
 *   Computes SHA-256("#" + name)[0..16] (if name[0] == '#', no extra '#').
 *   Stack frame (144B): [0..63] buf, [64..95] digest32, [112..143] save
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_region_transport_key
    .type mc_region_transport_key, @function
mc_region_transport_key:
    entry   sp, 144

    beqz    a3, .Lrtk_zero
    mov     a8, sp                  /* dst */
    movi    a9, 0                   /* out_len */
    l8ui    a10, a2, 0
    movi    a11, '#'
    beq     a10, a11, .Lrtk_copy
    s8i     a11, a8, 0
    addi    a8, a8, 1
    movi    a9, 1
.Lrtk_copy:
    movi    a10, 63
    sub     a10, a10, a9            /* max copy */
    bgeu    a10, a3, .Lrtk_len_ok
    mov     a3, a10
.Lrtk_len_ok:
    add     a9, a9, a3
    mov     a10, a2
.Lrtk_loop:
    beqz    a3, .Lrtk_hash
    l8ui    a11, a10, 0
    s8i     a11, a8, 0
    addi    a10, a10, 1
    addi    a8, a8, 1
    addi    a3, a3, -1
    j       .Lrtk_loop

.Lrtk_hash:
    mov     a10, sp
    mov     a11, a9
    addi    a12, sp, 64
    call8   mc_sha256

    addi    a8, sp, 64
    mov     a9, a4
    movi    a10, 16
.Lrtk_out:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lrtk_out
    retw.n

.Lrtk_zero:
    movi    a8, 0
    mov     a9, a4
    movi    a10, 16
.Lrtk_zloop:
    s8i     a8, a9, 0
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lrtk_zloop
    retw.n
    .size mc_region_transport_key, .-mc_region_transport_key


/* ----------------------------------------------------------------------------
 * u16 mc_region_transport_code(const u8 *name, u32 len)
 *   a2 = name, a3 = len
 *   Computes SHA-256("#" + name)[0..2] LE (maps 0->1, 0xFFFF->0xFFFE).
 *   Matches vectors_phase2.json: "Europe" -> 0xA347, "Russia" -> 0x4068!
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_region_transport_code
    .type mc_region_transport_code, @function
mc_region_transport_code:
    entry   sp, 64
    beqz    a3, .Lrtc_zero
    mov     a10, a2
    mov     a11, a3
    mov     a12, sp                 /* key16 */
    call8   mc_region_transport_key

    l8ui    a8, sp, 0
    l8ui    a9, sp, 1
    slli    a9, a9, 8
    or      a2, a8, a9
    beqz    a2, .Lrtc_one
    movi    a8, 0xFFFF
    beq     a2, a8, .Lrtc_fffe
    retw.n
.Lrtc_one:
    movi    a2, 1
    retw.n
.Lrtc_fffe:
    movi    a2, 0xFFFE
    retw.n
.Lrtc_zero:
    movi    a2, 0
    retw.n
    .size mc_region_transport_code, .-mc_region_transport_code


/* ----------------------------------------------------------------------------
 * u16 mc_region_packet_code(const u8 *key16, const Packet *pkt)
 *   a2 = key16, a3 = pkt
 *   HMAC-SHA256(key16, [payload_type] || payload)[0..2] LE (0->1, FFFF->FFFE).
 *   Stack frame (256B): [0..191] msg(1+184), [192..195] out2, [224..255] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_region_packet_code
    .type mc_region_packet_code, @function
mc_region_packet_code:
    entry   sp, 256

    l8ui    a8, a3, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    s8i     a8, sp, 0

    l16ui   a9, a3, PKT_OFF_PAYLOAD_LEN
    movi    a10, MC_MAX_PACKET_PAYLOAD
    bgeu    a10, a9, .Lrpc_len_ok
    mov     a9, a10
.Lrpc_len_ok:
    beqz    a9, .Lrpc_hmac
    addi    a10, a3, PKT_OFF_PAYLOAD
    addi    a11, sp, 1
    mov     a12, a9
.Lrpc_cp:
    l8ui    a13, a10, 0
    s8i     a13, a11, 0
    addi    a10, a10, 1
    addi    a11, a11, 1
    addi    a12, a12, -1
    bnez    a12, .Lrpc_cp

.Lrpc_hmac:
    mov     a10, a2                 /* key */
    movi    a11, 16                 /* key_len */
    mov     a12, sp                 /* data */
    addi    a13, a9, 1              /* data_len */
    movi    a14, 192
    add     a14, sp, a14            /* out */
    movi    a15, 2                  /* out_len = 2 */
    call8   mc_hmac_sha256

    movi    a10, 192
    add     a10, sp, a10
    l8ui    a8, a10, 0
    l8ui    a9, a10, 1
    slli    a9, a9, 8
    or      a2, a8, a9
    beqz    a2, .Lrpc_one
    movi    a8, 0xFFFF
    beq     a2, a8, .Lrpc_fffe
    retw.n
.Lrpc_one:  movi a2, 1; retw.n
.Lrpc_fffe: movi a2, 0xFFFE; retw.n
    .size mc_region_packet_code, .-mc_region_packet_code


/* ----------------------------------------------------------------------------
 * u32 mc_region_filter_check(const RegionTable *tbl, u16 transport_code)
 *   a2 = tbl, a3 = transport_code (0 = unscoped wildcard)
 *   Returns 1 if flood allowed, 0 if denied.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_region_filter_check
    .type mc_region_filter_check, @function
mc_region_filter_check:
    entry   sp, 16
    extui   a3, a3, 0, 16
    bnez    a3, .Lrf_scoped

    /* Wildcard (unscoped) flood: allowed iff bit 0 (REGION_DENY_FLOOD) == 0 */
    l32i    a8, a2, REGT_OFF_WFLAGS
    extui   a8, a8, 0, 1
    movi    a2, 1
    sub     a2, a2, a8
    retw.n

.Lrf_scoped:
    l32i    a4, a2, REGT_OFF_COUNT
    movi    a8, REGT_MAX_ENTRIES
    bgeu    a8, a4, .Lrf_cnt_ok
    mov     a4, a8
.Lrf_cnt_ok:
    addi    a5, a2, REGT_OFF_ENTRIES
    movi    a6, 0
.Lrf_scan:
    bgeu    a6, a4, .Lrf_deny
    l16ui   a8, a5, 0
    bne     a8, a3, .Lrf_next
    l8ui    a9, a5, 2               /* flags */
    extui   a9, a9, 0, 1            /* bit 0 = DENY_FLOOD */
    movi    a2, 1
    sub     a2, a2, a9
    retw.n
.Lrf_next:
    addi    a5, a5, 4
    addi    a6, a6, 1
    j       .Lrf_scan
.Lrf_deny:
    movi    a2, 0
    retw.n
    .size mc_region_filter_check, .-mc_region_filter_check


/* ============================================================================
 * 2. ROOM SERVER (ring buffer of posts, subscriber push+ACK, CLI)
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * u32 mc_room_handle_post(RoomState *room, const u8 *author_pub32,
 *                         u32 timestamp, const u8 *text, u32 text_len)
 *   a2 = room, a3 = author_pub32, a4 = timestamp, a5 = text, a6 = text_len
 *   Stores post in 16-slot ring buffer, returns 32-bit ACK hash (0 on error).
 *   Stack frame (256B): [0..191] hash_in(5+151+32=188), [192..223] digest, [224..255] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_room_handle_post
    .type mc_room_handle_post, @function
mc_room_handle_post:
    entry   sp, 256
    beqz    a6, .Lrhp_err

    /* UTF-8 safe truncation to ROOM_TEXT_MAX (151) */
    movi    a8, ROOM_TEXT_MAX
    bgeu    a8, a6, .Lrhp_len_ok
    mov     a6, a8
.Lrhp_utf8:
    beqz    a6, .Lrhp_err
    add     a9, a5, a6
    l8ui    a10, a9, 0
    movi    a11, 0xC0
    and     a10, a10, a11
    movi    a11, 0x80
    bne     a10, a11, .Lrhp_len_ok
    addi    a6, a6, -1
    j       .Lrhp_utf8

.Lrhp_len_ok:
    /* Slot ptr = room + ROOM_OFF_POSTS + post_head * ROOM_POST_STRIDE */
    l32i    a7, a2, ROOM_OFF_PHEAD
    extui   a7, a7, 0, 4            /* 0..15 */
    movi    a8, ROOM_POST_STRIDE
    mull    a8, a7, a8
    movi    a9, ROOM_OFF_POSTS
    add     a9, a2, a9
    add     a9, a9, a8              /* a9 = post slot */

    /* Author prefix (4B), timestamp (4B), text_len (2B) */
    l8ui    a10, a3, 0; s8i a10, a9, 0
    l8ui    a10, a3, 1; s8i a10, a9, 1
    l8ui    a10, a3, 2; s8i a10, a9, 2
    l8ui    a10, a3, 3; s8i a10, a9, 3
    s32i    a4, a9, 4
    s16i    a6, a9, 8

    /* Copy text to post->text[0..len] + NUL AND build hash_in at sp */
    s8i     a4, sp, 0
    extui   a10, a4, 8, 8;  s8i a10, sp, 1
    extui   a10, a4, 16, 8; s8i a10, sp, 2
    extui   a10, a4, 24, 8; s8i a10, sp, 3
    movi    a10, 0                  /* flags = TXT_TYPE_PLAIN << 2 */
    s8i     a10, sp, 4

    addi    a10, a9, 12             /* dst slot text */
    addi    a11, sp, 5              /* hash_in + 5 */
    mov     a12, a5                 /* src text */
    mov     a13, a6                 /* rem */
.Lrhp_cp:
    l8ui    a14, a12, 0
    s8i     a14, a10, 0
    s8i     a14, a11, 0
    addi    a12, a12, 1
    addi    a10, a10, 1
    addi    a11, a11, 1
    addi    a13, a13, -1
    bnez    a13, .Lrhp_cp
    movi    a14, 0
    s8i     a14, a10, 0             /* NUL terminate */

    /* Append author_pub32 to hash_in */
    mov     a12, a3
    movi    a13, MC_PUB_KEY_SIZE
.Lrhp_cppub:
    l8ui    a14, a12, 0
    s8i     a14, a11, 0
    addi    a12, a12, 1
    addi    a11, a11, 1
    addi    a13, a13, -1
    bnez    a13, .Lrhp_cppub

    /* Advance head, count, num_posted */
    addi    a7, a7, 1
    extui   a7, a7, 0, 4
    s32i    a7, a2, ROOM_OFF_PHEAD
    l32i    a8, a2, ROOM_OFF_PCOUNT
    movi    a9, ROOM_MAX_POSTS
    bgeu    a8, a9, .Lrhp_cnt_max
    addi    a8, a8, 1
    s32i    a8, a2, ROOM_OFF_PCOUNT
.Lrhp_cnt_max:
    l32i    a8, a2, ROOM_OFF_NUM_POSTED
    addi    a8, a8, 1
    s32i    a8, a2, ROOM_OFF_NUM_POSTED

    /* SHA-256(hash_in, 5 + text_len + 32) -> digest[0..3] LE */
    mov     a10, sp
    addi    a11, a6, 37
    movi    a12, 192
    add     a12, sp, a12
    call8   mc_sha256

    movi    a8, 192
    add     a8, sp, a8
    l32i    a2, a8, 0
    bnez    a2, .Lrhp_ret
    movi    a2, 1
.Lrhp_ret:
    retw.n
.Lrhp_err:
    movi    a2, 0
    retw.n
    .size mc_room_handle_post, .-mc_room_handle_post


/* ----------------------------------------------------------------------------
 * u32 mc_room_push_next(RoomState *room, u32 sub_idx, u8 *out_buf, u32 out_cap)
 *   Finds oldest unsynced post for subscriber sub_idx (not authored by them),
 *   writes [ts(4 LE), 0x08 (TXT_TYPE_SIGNED_PLAIN<<2), author_pfx4(4), text(N)]
 *   into out_buf, sets pending_ack & push_post_ts, returns written len or 0.
 *   Stack frame (80B): [0..31] digest, [48..79] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_room_push_next
    .type mc_room_push_next, @function
mc_room_push_next:
    entry   sp, 80

    l32i    a8, a2, ROOM_OFF_SUB_CNT
    bgeu    a3, a8, .Lrpn_none
    movi    a8, ROOM_SUB_STRIDE
    mull    a8, a3, a8
    addi    a6, a2, ROOM_OFF_SUBS
    add     a6, a6, a8              /* a6 = sub* */

    /* If subscriber already has pending_ack != 0 or push_failures >= 3 -> none */
    l32i    a8, a6, 12              /* pending_ack */
    bnez    a8, .Lrpn_none
    l8ui    a8, a6, 7               /* push_failures */
    movi    a9, 3
    bgeu    a8, a9, .Lrpn_none

    l32i    a7, a2, ROOM_OFF_PCOUNT
    beqz    a7, .Lrpn_none

    /* Scan posts oldest-first starting at (post_head - post_count) & 15 */
    l32i    a8, a2, ROOM_OFF_PHEAD
    sub     a8, a8, a7
    extui   a8, a8, 0, 4            /* oldest idx */
    l32i    a9, a6, 8               /* sub->sync_since */
    l32i    a10, a6, 0              /* sub->pub_prefix6[0..3] (u32 LE) */

    movi    a11, 0                  /* k = 0..post_count-1 */
.Lrpn_scan:
    bgeu    a11, a7, .Lrpn_none
    add     a12, a8, a11
    extui   a12, a12, 0, 4
    movi    a13, ROOM_POST_STRIDE
    mull    a13, a12, a13
    movi    a14, ROOM_OFF_POSTS
    add     a14, a2, a14
    add     a14, a14, a13           /* post* */

    l32i    a15, a14, 4             /* post->timestamp */
    bgeu    a9, a15, .Lrpn_next     /* timestamp <= sync_since -> skip */
    l32i    a13, a14, 0             /* post->author_pfx4 */
    beq     a13, a10, .Lrpn_next    /* own post -> skip */

    /* Found unsynced post at a14! Check out_cap >= 9 + text_len */
    l16ui   a7, a14, 8              /* text_len */
    addi    a8, a7, 9
    bltu    a5, a8, .Lrpn_none

    /* Write [ts(4 LE), 0x08, author_pfx4(4), text] into out_buf (a4) */
    s8i     a15, a4, 0
    extui   a9, a15, 8, 8;  s8i a9, a4, 1
    extui   a9, a15, 16, 8; s8i a9, a4, 2
    extui   a9, a15, 24, 8; s8i a9, a4, 3
    movi    a9, 0x08                /* TXT_TYPE_SIGNED_PLAIN (2) << 2 */
    s8i     a9, a4, 4
    l8ui    a9, a14, 0; s8i a9, a4, 5
    l8ui    a9, a14, 1; s8i a9, a4, 6
    l8ui    a9, a14, 2; s8i a9, a4, 7
    l8ui    a9, a14, 3; s8i a9, a4, 8

    addi    a9, a14, 12             /* src text */
    addi    a10, a4, 9              /* dst text */
    mov     a11, a7
.Lrpn_cp:
    beqz    a11, .Lrpn_ack
    l8ui    a12, a9, 0
    s8i     a12, a10, 0
    addi    a9, a9, 1
    addi    a10, a10, 1
    addi    a11, a11, -1
    j       .Lrpn_cp

.Lrpn_ack:
    /* Save push_post_ts, compute pending_ack = SHA-256(out_buf, 9 + text_len)[0..4] */
    s32i    a15, a6, 16             /* sub->push_post_ts */
    addi    a7, a7, 9               /* total len */
    mov     a10, a4
    mov     a11, a7
    mov     a12, sp
    call8   mc_sha256

    l32i    a8, sp, 0
    bnez    a8, .Lrpn_ack_ok
    movi    a8, 1
.Lrpn_ack_ok:
    s32i    a8, a6, 12              /* sub->pending_ack */
    l32i    a8, a2, ROOM_OFF_NUM_PUSHES
    addi    a8, a8, 1
    s32i    a8, a2, ROOM_OFF_NUM_PUSHES
    mov     a2, a7
    retw.n

.Lrpn_next:
    addi    a11, a11, 1
    j       .Lrpn_scan

.Lrpn_none:
    movi    a2, 0
    retw.n
    .size mc_room_push_next, .-mc_room_push_next


/* ----------------------------------------------------------------------------
 * u32 mc_room_process_ack(RoomState *room, u32 ack) -> 1=matched, 0=miss
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_room_process_ack
    .type mc_room_process_ack, @function
mc_room_process_ack:
    entry   sp, 16
    beqz    a3, .Lrpa_miss
    l32i    a4, a2, ROOM_OFF_SUB_CNT
    movi    a8, ROOM_MAX_SUBS
    bgeu    a8, a4, .Lrpa_ok
    mov     a4, a8
.Lrpa_ok:
    addi    a5, a2, ROOM_OFF_SUBS
    movi    a6, 0
.Lrpa_loop:
    bgeu    a6, a4, .Lrpa_miss
    l32i    a8, a5, 12              /* pending_ack */
    bne     a8, a3, .Lrpa_next
    movi    a8, 0
    s32i    a8, a5, 12              /* pending_ack = 0 */
    s8i     a8, a5, 7               /* push_failures = 0 */
    l32i    a9, a5, 16              /* push_post_ts */
    s32i    a9, a5, 8               /* sync_since = push_post_ts */
    movi    a2, 1
    retw.n
.Lrpa_next:
    addi    a5, a5, ROOM_SUB_STRIDE
    addi    a6, a6, 1
    j       .Lrpa_loop
.Lrpa_miss:
    movi    a2, 0
    retw.n
    .size mc_room_process_ack, .-mc_room_process_ack


/* Internal string helpers for room CLI */
    .align 4
    .type rr_prefix, @function
rr_prefix:
    entry   sp, 16
    movi    a5, 0
.Lrrp_loop:
    add     a8, a4, a5
    l8ui    a9, a8, 0
    beqz    a9, .Lrrp_yes
    bgeu    a5, a3, .Lrrp_no
    add     a10, a2, a5
    l8ui    a11, a10, 0
    bne     a9, a11, .Lrrp_no
    addi    a5, a5, 1
    j       .Lrrp_loop
.Lrrp_yes:
    mov     a2, a5
    retw.n
.Lrrp_no:
    movi    a2, 0
    retw.n
    .size rr_prefix, .-rr_prefix

    .align 4
    .type rr_copy_cstr, @function
rr_copy_cstr:
    /* a2=dst, a3=cap, a4=cstr -> returns len */
    entry   sp, 16
    movi    a5, 0
.Lrrc_loop:
    l8ui    a8, a4, 0
    beqz    a8, .Lrrc_done
    bgeu    a5, a3, .Lrrc_done
    add     a9, a2, a5
    s8i     a8, a9, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       .Lrrc_loop
.Lrrc_done:
    mov     a2, a5
    retw.n
    .size rr_copy_cstr, .-rr_copy_cstr


/* ----------------------------------------------------------------------------
 * u32 mc_room_cli(RoomState *room, u32 now_sec, const u8 *cmd, u32 cmd_len,
 *                 u8 *resp, u32 resp_cap)
 *   a2=room, a3=now_sec, a4=cmd, a5=cmd_len, a6=resp, a7=resp_cap
 *   Returns resp_len > 0 if handled as room CLI, 0 if not a room command.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_room_cli
    .type mc_room_cli, @function
mc_room_cli:
    entry   sp, 32

    /* Trim trailing whitespace */
.Lrc_rtrim:
    beqz    a5, .Lrc_none
    addi    a8, a5, -1
    add     a9, a4, a8
    l8ui    a10, a9, 0
    movi    a11, ' '
    beq     a10, a11, .Lrc_rpop
    movi    a11, '\r'
    beq     a10, a11, .Lrc_rpop
    movi    a11, '\n'
    bne     a10, a11, .Lrc_chk_post
.Lrc_rpop:
    mov     a5, a8
    j       .Lrc_rtrim

.Lrc_chk_post:
    /* "room.post..." */
    mov     a10, a4
    mov     a11, a5
    movi    a12, .Lrcli_room_post
    call8   rr_prefix
    beqz    a10, .Lrc_chk_rep
    add     a8, a4, a10             /* rest ptr */
    sub     a9, a5, a10             /* rest len */
    /* Skip leading spaces */
.Lrc_skip_sp:
    beqz    a9, .Lrc_empty_post
    l8ui    a11, a8, 0
    movi    a12, ' '
    bne     a11, a12, .Lrc_do_post
    addi    a8, a8, 1
    addi    a9, a9, -1
    j       .Lrc_skip_sp
.Lrc_do_post:
    /* Must be separated from "room.post" (either consumed >=1 space or non-empty) */
    mov     a10, a2                 /* room */
    addi    a11, a2, ROOM_OFF_PUB   /* server's own pubkey */
    mov     a12, a3                 /* now_sec */
    mov     a13, a8                 /* text */
    mov     a14, a9                 /* text_len */
    call8   mc_room_handle_post
    mov     a10, a6
    mov     a11, a7
    movi    a12, .Lrcli_ok
    call8   rr_copy_cstr
    mov     a2, a10
    retw.n
.Lrc_empty_post:
    mov     a10, a6
    mov     a11, a7
    movi    a12, .Lrcli_err_empty
    call8   rr_copy_cstr
    mov     a2, a10
    retw.n

.Lrc_chk_rep:
    mov     a10, a4
    mov     a11, a5
    movi    a12, .Lrcli_set_rep_on
    call8   rr_prefix
    beqz    a10, .Lrc_chk_nbr
    mov     a10, a6
    mov     a11, a7
    movi    a12, .Lrcli_err_rep
    call8   rr_copy_cstr
    mov     a2, a10
    retw.n

.Lrc_chk_nbr:
    mov     a10, a4
    mov     a11, a5
    movi    a12, .Lrcli_neighbors
    call8   rr_prefix
    beqz    a10, .Lrc_chk_disc
    mov     a10, a6
    mov     a11, a7
    movi    a12, .Lrcli_not_sup
    call8   rr_copy_cstr
    mov     a2, a10
    retw.n

.Lrc_chk_disc:
    mov     a10, a4
    mov     a11, a5
    movi    a12, .Lrcli_disc_nbr
    call8   rr_prefix
    beqz    a10, .Lrc_chk_role
    mov     a10, a6
    mov     a11, a7
    movi    a12, .Lrcli_unknown
    call8   rr_copy_cstr
    mov     a2, a10
    retw.n

.Lrc_chk_role:
    mov     a10, a4
    mov     a11, a5
    movi    a12, .Lrcli_get_role
    call8   rr_prefix
    beqz    a10, .Lrc_none
    mov     a10, a6
    mov     a11, a7
    movi    a12, .Lrcli_role_resp
    call8   rr_copy_cstr
    mov     a2, a10
    retw.n

.Lrc_none:
    movi    a2, 0
    retw.n
    .size mc_room_cli, .-mc_room_cli


/* ============================================================================
 * 3. SIGNED NETWORK TIME SYNC (timesync.rs)
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * u32 mc_timesync_verify_token(const u8 *tok85, const u8 *server_pub32,
 *                              const u8 *expected_nonce8_or_null,
 *                              u64 *out_unix_ms)
 *   a2 = tok85, a3 = server_pub32, a4 = expected_nonce8_or_null, a5 = out_unix_ms
 *   Token: [ver(1)=1][unix_ms(8 LE)][nonce(8)][key_id(4)][Ed25519 sig(64)]
 *   Signed message (32B): "meshcore-time/1" (15B) || tok85[0..17] (17B).
 *   key_id == SHA-256(server_pub32)[0..4].
 *   Returns 1 if valid, 0 otherwise.
 *   Stack frame (112B): [0..31] digest32, [32..63] msg32, [80..111] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_timesync_verify_token
    .type mc_timesync_verify_token, @function
mc_timesync_verify_token:
    entry   sp, 112

    /* Check version == TIME_TOKEN_VERSION (1) */
    l8ui    a8, a2, 0
    movi    a9, TIME_TOKEN_VERSION
    bne     a8, a9, .Ltsv_fail

    /* If expected_nonce8 != NULL, verify tok85[9..16] == expected_nonce8[0..7] */
    beqz    a4, .Ltsv_chk_kid
    movi    a8, 0
.Ltsv_ncmp:
    addi    a9, a2, 9
    add     a9, a9, a8
    add     a10, a4, a8
    l8ui    a11, a9, 0
    l8ui    a12, a10, 0
    bne     a11, a12, .Ltsv_fail
    addi    a8, a8, 1
    movi    a9, 8
    bltu    a8, a9, .Ltsv_ncmp

.Ltsv_chk_kid:
    /* Compute SHA-256(server_pub32, 32) -> sp[0..31] */
    mov     a10, a3
    movi    a11, MC_PUB_KEY_SIZE
    mov     a12, sp
    call8   mc_sha256

    /* Compare digest[0..3] with tok85[17..20] */
    movi    a8, 0
.Ltsv_kcmp:
    add     a9, sp, a8
    addi    a10, a2, 17
    add     a10, a10, a8
    l8ui    a11, a9, 0
    l8ui    a12, a10, 0
    bne     a11, a12, .Ltsv_fail
    addi    a8, a8, 1
    movi    a9, 4
    bltu    a8, a9, .Ltsv_kcmp

    /* Build signed message at sp+32: "meshcore-time/1" (15B) || tok85[0..17] */
    movi    a8, .Lstr_time_ctx
    addi    a9, sp, 32
    movi    a10, 15
.Ltsv_cpctx:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Ltsv_cpctx

    mov     a8, a2
    movi    a10, 17
.Ltsv_cpbody:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Ltsv_cpbody

    /* mc_ed25519_verify(server_pub32, sp+32, 32, tok85+21) */
    mov     a10, a3
    addi    a11, sp, 32
    movi    a12, 32
    addi    a13, a2, 21
    call8   mc_ed25519_verify
    beqz    a10, .Ltsv_fail

    /* Copy unix_ms (8B LE from tok85[1..8]) to out_unix_ms if non-NULL */
    beqz    a5, .Ltsv_ok
    movi    a8, 0
.Ltsv_cpms:
    addi    a9, a2, 1
    add     a9, a9, a8
    add     a10, a5, a8
    l8ui    a11, a9, 0
    s8i     a11, a10, 0
    addi    a8, a8, 1
    movi    a9, 8
    bltu    a8, a9, .Ltsv_cpms

.Ltsv_ok:
    movi    a2, 1
    retw.n
.Ltsv_fail:
    movi    a2, 0
    retw.n
    .size mc_timesync_verify_token, .-mc_timesync_verify_token


/* ----------------------------------------------------------------------------
 * u32 mc_timesync_apply(u64 *cur_unix_ms, const u8 *tok85, const u8 *pub32,
 *                       const u8 *expected_nonce8_or_null, u32 rtt_ms)
 *   a2=cur_unix_ms, a3=tok85, a4=pub32, a5=expected_nonce8_or_null, a6=rtt_ms
 *   - Nonce request (a5 != NULL): rejects RTT > TIME_MAX_RTT_MS (30000); sets
 *     *cur_unix_ms = token_ms + (rtt_ms / 2) (can step forward or backward).
 *   - Beacon (a5 == NULL): forward-only! Rejects if token_ms <= *cur_unix_ms
 *     (or step < 250ms). Sets *cur_unix_ms = token_ms.
 *   Returns 1 if clock updated, 0 if rejected.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_timesync_apply
    .type mc_timesync_apply, @function
mc_timesync_apply:
    entry   sp, 48

    beqz    a5, .Ltsa_verify
    movi    a8, TIME_MAX_RTT_MS     /* 30000 ms */
    bltu    a8, a6, .Ltsa_rej

.Ltsa_verify:
    mov     a10, a3
    mov     a11, a4
    mov     a12, a5
    mov     a13, sp                 /* tok_ms u64 at sp[0..7] */
    call8   mc_timesync_verify_token
    beqz    a10, .Ltsa_rej

    l32i    a8, sp, 0               /* tok_lo */
    l32i    a9, sp, 4               /* tok_hi */

    bnez    a5, .Ltsa_nonce_set

    /* Beacon mode: strictly forward-only (tok_ms - cur_ms >= 250) */
    l32i    a10, a2, 0              /* cur_lo */
    l32i    a11, a2, 4              /* cur_hi */
    /* Compare 64-bit unsigned: tok <= cur -> reject */
    bltu    a9, a11, .Ltsa_rej
    bne     a9, a11, .Ltsa_beacon_diff
    bgeu    a10, a8, .Ltsa_rej      /* tok_lo <= cur_lo */
.Ltsa_beacon_diff:
    /* diff = tok - cur; if hi == 0 and lo < 250 -> reject */
    sub     a12, a8, a10            /* diff_lo */
    sub     a13, a9, a11            /* diff_hi */
    bgeu    a8, a10, .Ltsa_nb
    addi    a13, a13, -1
.Ltsa_nb:
    bnez    a13, .Ltsa_store
    movi    a14, 250
    bltu    a12, a14, .Ltsa_rej
    j       .Ltsa_store

.Ltsa_nonce_set:
    /* tok_ms += rtt_ms >> 1 */
    srli    a10, a6, 1
    add     a11, a8, a10
    bgeu    a11, a8, .Ltsa_nc
    addi    a9, a9, 1
.Ltsa_nc:
    mov     a8, a11

.Ltsa_store:
    s32i    a8, a2, 0
    s32i    a9, a2, 4
    movi    a2, 1
    retw.n

.Ltsa_rej:
    movi    a2, 0
    retw.n
    .size mc_timesync_apply, .-mc_timesync_apply


/* ============================================================================
 * 4. ESP-NOW BRIDGE (bridge.rs: 0xC03E + Fletcher-16 + LVSITANOS XOR + dedup)
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * u16 mc_bridge_fletcher16(const u8 *data, u32 len)
 *   a2 = data, a3 = len -> returns (b << 8) | a (mod 255, zero div!)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_bridge_fletcher16
    .type mc_bridge_fletcher16, @function
mc_bridge_fletcher16:
    entry   sp, 16
    movi    a4, 0                   /* a = 0 */
    movi    a5, 0                   /* b = 0 */
    movi    a8, 255
.Lf16_loop:
    beqz    a3, .Lf16_done
    l8ui    a9, a2, 0
    add     a4, a4, a9
    bltu    a4, a8, .Lf16_a1
    sub     a4, a4, a8
    bltu    a4, a8, .Lf16_a1
    sub     a4, a4, a8
.Lf16_a1:
    add     a5, a5, a4
    bltu    a5, a8, .Lf16_b1
    sub     a5, a5, a8
.Lf16_b1:
    addi    a2, a2, 1
    addi    a3, a3, -1
    j       .Lf16_loop
.Lf16_done:
    slli    a5, a5, 8
    or      a2, a5, a4
    retw.n
    .size mc_bridge_fletcher16, .-mc_bridge_fletcher16


/* Internal helper: XOR buf[0..len] in place with bridge secret ("LVSITANOS" if len==0) */
    .align 4
    .type bridge_xor_buf, @function
bridge_xor_buf:
    /* a2 = br, a3 = buf, a4 = len */
    entry   sp, 16
    movi    a8, BR_OFF_SECLEN
    add     a8, a2, a8
    l32i    a5, a8, 0               /* secret_len */
    bnez    a5, .Lbxb_custom
    movi    a6, .Lstr_lvsitanos
    movi    a5, 9
    j       .Lbxb_go
.Lbxb_custom:
    movi    a6, BR_OFF_SECRET
    add     a6, a2, a6
.Lbxb_go:
    movi    a7, 0                   /* key idx */
.Lbxb_loop:
    beqz    a4, .Lbxb_done
    l8ui    a8, a3, 0
    add     a9, a6, a7
    l8ui    a10, a9, 0
    xor     a8, a8, a10
    s8i     a8, a3, 0
    addi    a3, a3, 1
    addi    a4, a4, -1
    addi    a7, a7, 1
    bltu    a7, a5, .Lbxb_loop
    movi    a7, 0
    j       .Lbxb_loop
.Lbxb_done:
    retw.n
    .size bridge_xor_buf, .-bridge_xor_buf


/* ----------------------------------------------------------------------------
 * u32 mc_bridge_wrap(BridgeState *br, const Packet *pkt, u8 *out, u32 out_cap)
 *   a2 = br, a3 = pkt, a4 = out, a5 = out_cap
 *   Returns frame length (4 + raw_len <= 250), or 0 if duplicate/too large.
 *   Stack frame (304B): [0..7] hash8, [8..263] raw[256], [272..303] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_bridge_wrap
    .type mc_bridge_wrap, @function
mc_bridge_wrap:
    entry   sp, 304

    /* Anti-loop dedup check */
    mov     a10, a3
    mov     a11, sp                 /* hash8 */
    call8   mc_packet_hash

    mov     a10, a2                 /* &br->seen */
    mov     a11, sp
    call8   mc_seen_check_add
    bnez    a10, .Lbw_drop

    /* Encode packet into sp+8 */
    mov     a10, a3
    addi    a11, sp, 8
    call8   mc_packet_encode
    bltz    a10, .Lbw_drop
    mov     a6, a10                 /* raw_len */

    addi    a7, a6, 4               /* total frame len */
    movi    a8, BR_MAX_FRAME
    bltu    a8, a7, .Lbw_drop
    bltu    a5, a7, .Lbw_drop

    /* Compute Fletcher-16 over raw */
    addi    a10, sp, 8
    mov     a11, a6
    call8   mc_bridge_fletcher16    /* a10 = sum16 */

    /* Write magic 0xC03E BE + sum16 BE + raw */
    movi    a8, BR_MAGIC_HI
    s8i     a8, a4, 0
    movi    a8, BR_MAGIC_LO
    s8i     a8, a4, 1
    extui   a8, a10, 8, 8
    s8i     a8, a4, 2
    s8i     a10, a4, 3

    addi    a8, sp, 8
    addi    a9, a4, 4
    mov     a11, a6
.Lbw_cp:
    beqz    a11, .Lbw_xor
    l8ui    a12, a8, 0
    s8i     a12, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a11, a11, -1
    j       .Lbw_cp

.Lbw_xor:
    /* XOR out[2..4+raw_len] with bridge secret */
    mov     a10, a2
    addi    a11, a4, 2
    addi    a12, a6, 2
    call8   bridge_xor_buf

    mov     a2, a7
    retw.n
.Lbw_drop:
    movi    a2, 0
    retw.n
    .size mc_bridge_wrap, .-mc_bridge_wrap


/* ----------------------------------------------------------------------------
 * u32 mc_bridge_unwrap(BridgeState *br, const u8 *frame, u32 frame_len,
 *                      Packet *out_pkt)
 *   a2 = br, a3 = frame, a4 = frame_len, a5 = out_pkt
 *   Returns 1 if valid & new (populates out_pkt), 0 on error/bad secret/dup.
 *   Stack frame (304B): [0..7] hash8, [8..263] scratch[256], [272..303] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_bridge_unwrap
    .type mc_bridge_unwrap, @function
mc_bridge_unwrap:
    entry   sp, 304

    movi    a8, 4
    bltu    a4, a8, .Lbu_drop
    movi    a8, BR_MAX_FRAME
    bltu    a8, a4, .Lbu_drop
    l8ui    a8, a3, 0
    movi    a9, BR_MAGIC_HI
    bne     a8, a9, .Lbu_drop
    l8ui    a8, a3, 1
    movi    a9, BR_MAGIC_LO
    bne     a8, a9, .Lbu_drop

    /* Copy frame[2..frame_len] into sp+8 and XOR with secret */
    addi    a6, a4, -2              /* body_len = 2 + raw_len */
    addi    a8, a3, 2
    addi    a9, sp, 8
    mov     a10, a6
.Lbu_cp:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lbu_cp

    mov     a10, a2
    addi    a11, sp, 8
    mov     a12, a6
    call8   bridge_xor_buf

    /* Verify Fletcher-16 checksum */
    addi    a10, sp, 10             /* raw ptr */
    addi    a11, a6, -2             /* raw_len */
    call8   mc_bridge_fletcher16    /* a10 = computed sum */

    l8ui    a8, sp, 8
    l8ui    a9, sp, 9
    slli    a8, a8, 8
    or      a8, a8, a9
    bne     a8, a10, .Lbu_drop

    /* Parse packet */
    addi    a10, sp, 10
    addi    a11, a6, -2
    mov     a12, a5
    call8   mc_packet_parse
    beqz    a10, .Lbu_drop

    /* Anti-loop dedup */
    mov     a10, a5
    mov     a11, sp                 /* hash8 */
    call8   mc_packet_hash
    mov     a10, a2
    mov     a11, sp
    call8   mc_seen_check_add
    bnez    a10, .Lbu_drop

    movi    a2, 1
    retw.n
.Lbu_drop:
    movi    a2, 0
    retw.n
    .size mc_bridge_unwrap, .-mc_bridge_unwrap


/* ============================================================================
 * 5. UPLINK: MQTT 3.1.1, WebSocket RFC 6455, Base64url & Ed25519 JWT
 * ============================================================================ */

/* Helper: encode MQTT base-128 remaining length (a2=n, a3=dst) -> returns bytes written (1..4) */
    .align 4
    .type mqtt_write_remlen, @function
mqtt_write_remlen:
    entry   sp, 16
    movi    a4, 0
.Lmwr_loop:
    extui   a8, a2, 0, 7
    srli    a2, a2, 7
    beqz    a2, .Lmwr_st
    movi    a9, 0x80
    or      a8, a8, a9
.Lmwr_st:
    add     a9, a3, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    bnez    a2, .Lmwr_loop
    mov     a2, a4
    retw.n
    .size mqtt_write_remlen, .-mqtt_write_remlen

/* Helper: write MQTT length-prefixed string (a2=dst, a3=src, a4=len) -> returns dst + 2 + len */
    .align 4
    .type mqtt_write_str, @function
mqtt_write_str:
    entry   sp, 16
    extui   a8, a4, 8, 8
    s8i     a8, a2, 0
    s8i     a4, a2, 1
    addi    a2, a2, 2
.Lmws_cp:
    beqz    a4, .Lmws_done
    l8ui    a8, a3, 0
    s8i     a8, a2, 0
    addi    a3, a3, 1
    addi    a2, a2, 1
    addi    a4, a4, -1
    j       .Lmws_cp
.Lmws_done:
    retw.n
    .size mqtt_write_str, .-mqtt_write_str


/* ----------------------------------------------------------------------------
 * u32 mc_mqtt_encode_connect(const MqttConnectOpts *opts, u8 *out, u32 out_cap)
 *   a2 = opts, a3 = out, a4 = out_cap -> returns encoded bytes or 0 on overflow.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_mqtt_encode_connect
    .type mc_mqtt_encode_connect, @function
mc_mqtt_encode_connect:
    entry   sp, 48

    /* Compute body_len = 10 + (2+cid) + (2+user) + (2+pass) + optional will */
    movi    a5, 10                  /* "MQTT"(6) + level(1) + flags(1) + keepalive(2) */
    l32i    a8, a2, MQC_OFF_CID_LEN
    addi    a5, a5, 2
    add     a5, a5, a8
    l32i    a8, a2, MQC_OFF_USER_LEN
    addi    a5, a5, 2
    add     a5, a5, a8
    l32i    a8, a2, MQC_OFF_PASS_LEN
    addi    a5, a5, 2
    add     a5, a5, a8

    movi    a6, 0xC2                /* CleanSession(0x02) | User(0x80) | Pass(0x40) */
    l32i    a8, a2, MQC_OFF_WTOPIC
    beqz    a8, .Lmc_no_will
    l32i    a9, a2, MQC_OFF_WTOPIC_LEN
    addi    a5, a5, 2
    add     a5, a5, a9
    l32i    a9, a2, MQC_OFF_WPAY_LEN
    addi    a5, a5, 2
    add     a5, a5, a9
    /* Will flags: 0x04 | ((qos & 3) << 3) | (retain ? 0x20 : 0) */
    movi    a9, 0x04
    or      a6, a6, a9
    l8ui    a9, a2, MQC_OFF_WQOS
    extui   a9, a9, 0, 2
    slli    a9, a9, 3
    or      a6, a6, a9
    l8ui    a9, a2, MQC_OFF_WRETAIN
    beqz    a9, .Lmc_no_will
    movi    a9, 0x20
    or      a6, a6, a9
.Lmc_no_will:
    /* Encode remaining length into sp[0..3] to know exact header size */
    mov     a10, a5
    mov     a11, sp
    call8   mqtt_write_remlen       /* a10 = rlen_bytes (1..4) */
    mov     a7, a10

    /* Check total = 1 + rlen_bytes + body_len <= out_cap */
    addi    a8, a7, 1
    add     a8, a8, a5
    bltu    a4, a8, .Lmqc_err
    s32i    a8, sp, 8               /* save total_len */

    /* Write fixed header: 0x10 + rlen bytes */
    movi    a8, 0x10
    s8i     a8, a3, 0
    addi    a9, a3, 1
    movi    a10, 0
.Lmqc_cprl:
    add     a11, sp, a10
    l8ui    a12, a11, 0
    s8i     a12, a9, 0
    addi    a9, a9, 1
    addi    a10, a10, 1
    bltu    a10, a7, .Lmqc_cprl

    /* Write variable header: "MQTT", proto=4, flags=a6, keepalive BE */
    mov     a10, a9
    movi    a11, .Lstr_mqtt_proto
    movi    a12, 4
    call8   mqtt_write_str
    mov     a9, a10                 /* ptr after "MQTT" */

    movi    a8, 4
    s8i     a8, a9, 0               /* protocol level 3.1.1 */
    s8i     a6, a9, 1               /* connect flags */
    l16ui   a8, a2, MQC_OFF_KEEPALIVE
    extui   a10, a8, 8, 8
    s8i     a10, a9, 2
    s8i     a8, a9, 3
    addi    a9, a9, 4

    /* Payload: client_id, [will_topic, will_payload], user, pass */
    mov     a10, a9
    l32i    a11, a2, MQC_OFF_CID
    l32i    a12, a2, MQC_OFF_CID_LEN
    call8   mqtt_write_str
    mov     a9, a10

    l32i    a8, a2, MQC_OFF_WTOPIC
    beqz    a8, .Lmqc_user
    mov     a10, a9
    mov     a11, a8
    l32i    a12, a2, MQC_OFF_WTOPIC_LEN
    call8   mqtt_write_str
    mov     a11, a10
    l32i    a12, a2, MQC_OFF_WPAY_LEN
    l32i    a8, a2, MQC_OFF_WPAY
    mov     a10, a11
    mov     a11, a8
    call8   mqtt_write_str
    mov     a9, a10

.Lmqc_user:
    mov     a10, a9
    l32i    a11, a2, MQC_OFF_USER
    l32i    a12, a2, MQC_OFF_USER_LEN
    call8   mqtt_write_str
    mov     a11, a10
    l32i    a8, a2, MQC_OFF_PASS
    l32i    a12, a2, MQC_OFF_PASS_LEN
    mov     a10, a11
    mov     a11, a8
    call8   mqtt_write_str

    l32i    a2, sp, 8               /* total_len */
    retw.n
.Lmqc_err:
    movi    a2, 0
    retw.n
    .size mc_mqtt_encode_connect, .-mc_mqtt_encode_connect


/* ----------------------------------------------------------------------------
 * u32 mc_mqtt_encode_publish(const u8 *topic, u32 topic_len,
 *                            const u8 *payload, u32 payload_len,
 *                            u32 flags_and_id, u8 *out)
 *   a2=topic, a3=topic_len, a4=payload, a5=payload_len,
 *   a6=(retain<<18)|(qos<<16)|packet_id, a7=out
 *   Returns total encoded bytes.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_mqtt_encode_publish
    .type mc_mqtt_encode_publish, @function
mc_mqtt_encode_publish:
    entry   sp, 48

    extui   a8, a6, 16, 2           /* qos (0..2) */
    extui   a9, a6, 18, 1           /* retain (0..1) */
    slli    a10, a8, 1
    or      a10, a10, a9
    movi    a11, 0x30
    or      a10, a10, a11           /* fixed header byte */
    s8i     a10, a7, 0

    /* body_len = 2 + topic_len + (qos>0 ? 2 : 0) + payload_len */
    addi    a10, a3, 2
    beqz    a8, .Lmqp_no_idlen
    addi    a10, a10, 2
.Lmqp_no_idlen:
    add     a10, a10, a5
    s32i    a10, sp, 0              /* save body_len */

    /* Write remaining length at out+1 */
    addi    a11, a7, 1
    call8   mqtt_write_remlen       /* a10 = rlen_bytes */
    addi    a9, a7, 1
    add     a9, a9, a10             /* ptr after header */

    /* Write topic */
    mov     a10, a9
    mov     a11, a2
    mov     a12, a3
    call8   mqtt_write_str
    mov     a9, a10

    /* Write packet_id BE if qos > 0 */
    extui   a8, a6, 16, 2
    beqz    a8, .Lmqp_pay
    extui   a10, a6, 8, 8
    s8i     a10, a9, 0
    s8i     a6, a9, 1
    addi    a9, a9, 2

.Lmqp_pay:
    mov     a10, a4
    mov     a11, a5
.Lmqp_cp:
    beqz    a11, .Lmqp_done
    l8ui    a12, a10, 0
    s8i     a12, a9, 0
    addi    a10, a10, 1
    addi    a9, a9, 1
    addi    a11, a11, -1
    j       .Lmqp_cp

.Lmqp_done:
    sub     a2, a9, a7
    retw.n
    .size mc_mqtt_encode_publish, .-mc_mqtt_encode_publish


/* ----------------------------------------------------------------------------
 * u32 mc_ws_frame_encode(u8 opcode, const u8 *payload, u32 payload_len,
 *                        const u8 *mask4, u8 *out, u32 out_cap)
 *   a2=opcode, a3=payload, a4=payload_len, a5=mask4, a6=out, a7=out_cap
 *   Encodes RFC 6455 FIN=1 masked client frame. Returns total bytes or 0.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ws_frame_encode
    .type mc_ws_frame_encode, @function
mc_ws_frame_encode:
    entry   sp, 16

    /* Compute header size: 2 + ext + 4(mask) */
    movi    a8, 126
    bltu    a4, a8, .Lws_h2
    movi    a8, 65536
    bltu    a4, a8, .Lws_h4
    movi    a9, 14                  /* 2 + 8 + 4 */
    j       .Lws_chk
.Lws_h2:
    movi    a9, 6                   /* 2 + 0 + 4 */
    j       .Lws_chk
.Lws_h4:
    movi    a9, 8                   /* 2 + 2 + 4 */
.Lws_chk:
    add     a10, a9, a4             /* total_len */
    bltu    a7, a10, .Lws_err

    /* Byte 0: FIN(0x80) | (opcode & 0x0F) */
    extui   a8, a2, 0, 4
    movi    a9, 0x80
    or      a8, a8, a9
    s8i     a8, a6, 0

    addi    a11, a6, 2              /* write cursor */
    movi    a8, 126
    bgeu    a4, a8, .Lws_ext16
    movi    a9, 0x80
    or      a8, a4, a9              /* MASK=1 | len */
    s8i     a8, a6, 1
    j       .Lws_mask
.Lws_ext16:
    movi    a8, 65536
    bgeu    a4, a8, .Lws_ext64
    movi    a8, 0xFE                /* MASK=1 | 126 */
    s8i     a8, a6, 1
    extui   a8, a4, 8, 8
    s8i     a8, a6, 2
    s8i     a4, a6, 3
    addi    a11, a6, 4
    j       .Lws_mask
.Lws_ext64:
    movi    a8, 0xFF                /* MASK=1 | 127 */
    s8i     a8, a6, 1
    movi    a8, 0
    s8i     a8, a6, 2
    s8i     a8, a6, 3
    s8i     a8, a6, 4
    s8i     a8, a6, 5
    extui   a8, a4, 24, 8; s8i a8, a6, 6
    extui   a8, a4, 16, 8; s8i a8, a6, 7
    extui   a8, a4, 8, 8;  s8i a8, a6, 8
    s8i     a4, a6, 9
    addi    a11, a6, 10

.Lws_mask:
    /* Write 4-byte mask */
    l8ui    a8, a5, 0; s8i a8, a11, 0
    l8ui    a8, a5, 1; s8i a8, a11, 1
    l8ui    a8, a5, 2; s8i a8, a11, 2
    l8ui    a8, a5, 3; s8i a8, a11, 3
    addi    a11, a11, 4

    /* Write masked payload */
    movi    a12, 0
.Lws_cp:
    bgeu    a12, a4, .Lws_done
    add     a13, a3, a12
    l8ui    a14, a13, 0
    extui   a15, a12, 0, 2
    add     a15, a5, a15
    l8ui    a8, a15, 0
    xor     a14, a14, a8
    s8i     a14, a11, 0
    addi    a11, a11, 1
    addi    a12, a12, 1
    j       .Lws_cp

.Lws_done:
    mov     a2, a10
    retw.n
.Lws_err:
    movi    a2, 0
    retw.n
    .size mc_ws_frame_encode, .-mc_ws_frame_encode


/* ----------------------------------------------------------------------------
 * u32 mc_base64url_encode(const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 *   a2=in, a3=in_len, a4=out, a5=out_cap -> returns encoded bytes (no '=' pad).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_base64url_encode
    .type mc_base64url_encode, @function
mc_base64url_encode:
    entry   sp, 16
    movi    a6, .Lb64url_alpha
    movi    a7, 0                   /* out_pos */
.Lb64_loop:
    beqz    a3, .Lb64_done
    l8ui    a8, a2, 0
    slli    a9, a8, 16              /* n = b0 << 16 */
    movi    a10, 2                  /* emit_chars = 2 for 1 byte */
    movi    a11, 1
    beq     a3, a11, .Lb64_emit
    l8ui    a8, a2, 1
    slli    a8, a8, 8
    or      a9, a9, a8
    movi    a10, 3                  /* emit_chars = 3 for 2 bytes */
    movi    a11, 2
    beq     a3, a11, .Lb64_emit
    l8ui    a8, a2, 2
    or      a9, a9, a8
    movi    a10, 4                  /* emit_chars = 4 for 3 bytes */

.Lb64_emit:
    /* Emit a10 chars from shifts 18, 12, 6, 0 */
    movi    a11, 18
    mov     a12, a10
.Lb64_ch:
    bgeu    a7, a5, .Lb64_done
    ssr     a11
    srl     a13, a9
    extui   a13, a13, 0, 6
    add     a13, a6, a13
    l8ui    a14, a13, 0
    add     a15, a4, a7
    s8i     a14, a15, 0
    addi    a7, a7, 1
    addi    a11, a11, -6
    addi    a12, a12, -1
    bnez    a12, .Lb64_ch

    movi    a11, 3
    bltu    a3, a11, .Lb64_done
    addi    a2, a2, 3
    addi    a3, a3, -3
    j       .Lb64_loop

.Lb64_done:
    mov     a2, a7
    retw.n
    .size mc_base64url_encode, .-mc_base64url_encode


/* Internal helpers for JWT JSON formatting */
    .align 4
    .type jwt_put_cstr, @function
jwt_put_cstr:
    /* a2=buf, a3=cap, a4=pos, a5=cstr -> new pos */
    entry   sp, 16
.Ljpc_loop:
    l8ui    a8, a5, 0
    beqz    a8, .Ljpc_done
    bgeu    a4, a3, .Ljpc_done
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       .Ljpc_loop
.Ljpc_done:
    mov     a2, a4
    retw.n
    .size jwt_put_cstr, .-jwt_put_cstr

    .align 4
    .type jwt_put_hex_upper, @function
jwt_put_hex_upper:
    /* a2=buf, a3=cap, a4=pos, a5=src, a6=len -> new pos */
    entry   sp, 16
    movi    a7, .Lhex_upper
.Ljph_loop:
    beqz    a6, .Ljph_done
    l8ui    a8, a5, 0
    extui   a9, a8, 4, 4
    add     a9, a7, a9
    l8ui    a10, a9, 0
    bgeu    a4, a3, .Ljph_done
    add     a11, a2, a4
    s8i     a10, a11, 0
    addi    a4, a4, 1
    extui   a9, a8, 0, 4
    add     a9, a7, a9
    l8ui    a10, a9, 0
    bgeu    a4, a3, .Ljph_done
    add     a11, a2, a4
    s8i     a10, a11, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    addi    a6, a6, -1
    j       .Ljph_loop
.Ljph_done:
    mov     a2, a4
    retw.n
    .size jwt_put_hex_upper, .-jwt_put_hex_upper

    .align 4
    .type jwt_put_u32, @function
jwt_put_u32:
    /* a2=buf, a3=cap, a4=pos, a5=val -> new pos */
    entry   sp, 48
    movi    a6, 0
    bnez    a5, .Ljpu_loop
    movi    a8, '0'
    s8i     a8, sp, 0
    movi    a6, 1
    j       .Ljpu_emit
.Ljpu_loop:
    beqz    a5, .Ljpu_emit
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    mov     a5, a10
    addi    a11, a11, '0'
    add     a8, sp, a6
    s8i     a11, a8, 0
    addi    a6, a6, 1
    j       .Ljpu_loop
.Ljpu_emit:
    beqz    a6, .Ljpu_done
    addi    a6, a6, -1
    bgeu    a4, a3, .Ljpu_done
    add     a8, sp, a6
    l8ui    a9, a8, 0
    add     a10, a2, a4
    s8i     a9, a10, 0
    addi    a4, a4, 1
    j       .Ljpu_emit
.Ljpu_done:
    mov     a2, a4
    retw.n
    .size jwt_put_u32, .-jwt_put_u32


/* ----------------------------------------------------------------------------
 * u32 mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32, const u8 *aud_cstr,
 *                          u32 iat_sec, u8 *out, u32 out_cap)
 *   a2=prv64, a3=pub32, a4=aud_cstr, a5=iat_sec, a6=out, a7=out_cap
 *   Builds MeshCoreTel/LetsMesh Ed25519 JWT:
 *     b64url({"alg":"Ed25519","typ":"JWT"}).b64url(payload).HEX128(sig)
 *   Returns total length written to out, or 0 if out_cap too small.
 *   Stack frame (320B): [0..223] json_buf, [224..287] sig64, [288..319] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_jwt_build_ed25519
    .type mc_jwt_build_ed25519, @function
mc_jwt_build_ed25519:
    entry   sp, 320

    /* Build JSON payload in sp[0..223] */
    mov     a10, sp
    movi    a11, 224
    movi    a12, 0
    movi    a13, .Ljwt_p1
    call8   jwt_put_cstr
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    mov     a13, a3                 /* pub32 */
    movi    a14, MC_PUB_KEY_SIZE
    call8   jwt_put_hex_upper
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    movi    a13, .Ljwt_p2
    call8   jwt_put_cstr
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    mov     a13, a4                 /* aud */
    call8   jwt_put_cstr
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    movi    a13, .Ljwt_p3
    call8   jwt_put_cstr
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    mov     a13, a5                 /* iat */
    call8   jwt_put_u32
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    movi    a13, .Ljwt_p4
    call8   jwt_put_cstr
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    movi    a8, 3600
    add     a13, a5, a8             /* exp = iat + 3600 */
    call8   jwt_put_u32
    /* Append '}' */
    movi    a8, 224
    bgeu    a10, a8, .Ljwt_err
    add     a9, sp, a10
    movi    a11, '}'
    s8i     a11, a9, 0
    addi    a4, a10, 1              /* a4 = json_len (reusing a4) */

    /* Need at least JWT_HDR_B64_LEN (40) + b64(json) + 1 + 128 in out_cap */
    movi    a8, JWT_HDR_B64_LEN + 130
    bltu    a7, a8, .Ljwt_err

    /* Copy pre-encoded header + '.' (40 bytes) to out[0..39] */
    movi    a8, .Ljwt_hdr_b64
    mov     a9, a6
    movi    a10, JWT_HDR_B64_LEN
.Ljwt_cph:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Ljwt_cph

    /* Base64url-encode JSON payload to out + 40 */
    mov     a10, sp
    mov     a11, a4
    addi    a12, a6, JWT_HDR_B64_LEN
    addi    a13, a7, -(JWT_HDR_B64_LEN + 129)
    call8   mc_base64url_encode
    addi    a5, a10, JWT_HDR_B64_LEN    /* a5 = signed_len */

    /* Check space for '.' + 128 hex chars */
    addi    a8, a5, 129
    bltu    a7, a8, .Ljwt_err

    /* Sign out[0..signed_len] with Ed25519 -> sig64 at sp+224 */
    mov     a10, a2                 /* prv64 */
    mov     a11, a3                 /* pub32 */
    mov     a12, a6                 /* msg = out */
    mov     a13, a5                 /* msg_len = signed_len */
    movi    a14, 224
    add     a14, sp, a14            /* sig64 */
    call8   mc_ed25519_sign

    /* Append '.' and 128 uppercase hex chars of sig64 */
    add     a8, a6, a5
    movi    a9, '.'
    s8i     a9, a8, 0
    addi    a12, a5, 1

    mov     a10, a6
    mov     a11, a7
    movi    a13, 224
    add     a13, sp, a13
    movi    a14, MC_SIGNATURE_SIZE
    call8   jwt_put_hex_upper
    mov     a2, a10
    retw.n

.Ljwt_err:
    movi    a2, 0
    retw.n
    .size mc_jwt_build_ed25519, .-mc_jwt_build_ed25519
