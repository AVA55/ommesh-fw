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
#include "proto_consts.inc"
.equ ROOM_OFF_POSTS,            248
.equ ROOM_POST_STRIDE,          164
.equ ROOM_MAX_POSTS,            16
.equ ROOM_TEXT_MAX,             151


    .section .rodata
    .align 4
.Lrcli_room_post:   .asciz "room.post"
.Lrcli_room_stats:  .asciz "room.stats"
.Lrcli_room_clear:  .asciz "room.clear"
.Lrcli_set_rep_on:  .asciz "set repeat on"
.Lrcli_neighbors:   .asciz "neighbors"
.Lrcli_disc_nbr:    .asciz "discover.neighbors"
.Lrcli_get_role:    .asciz "get role"
.Lrcli_ok:          .asciz "OK"
.Lrcli_posts_eq:    .asciz "posts="
.Lrcli_pushes_eq:   .asciz " pushes="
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
    .type rr_eq, @function
rr_eq:
    /* a2=s, a3=len, a4=lit -> 1/0 */
    entry   sp, 16
    movi    a5, 0
1:  add     a8, a4, a5
    l8ui    a9, a8, 0
    beqz    a9, 2f
    bgeu    a5, a3, 3f
    add     a10, a2, a5
    l8ui    a11, a10, 0
    bne     a9, a11, 3f
    addi    a5, a5, 1
    j       1b
2:  bne     a5, a3, 3f
    movi    a2, 1
    retw.n
3:  movi    a2, 0
    retw.n
    .size rr_eq, .-rr_eq

    .align 4
    .type rr_append_cstr, @function
rr_append_cstr:
    /* a2=dst, a3=cap, a4=pos, a5=cstr -> new_pos */
    entry   sp, 16
1:  l8ui    a8, a5, 0
    beqz    a8, 2f
    bgeu    a4, a3, 2f
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       1b
2:  mov     a2, a4
    retw.n
    .size rr_append_cstr, .-rr_append_cstr

    .align 4
    .type rr_append_u32, @function
rr_append_u32:
    /* a2=dst, a3=cap, a4=pos, a5=val -> new_pos (uses xt_udiv32) */
    entry   sp, 48
    movi    a6, 0
    bnez    a5, 1f
    movi    a8, '0'
    s8i     a8, sp, 0
    movi    a6, 1
    j       2f
1:  beqz    a5, 2f
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    addi    a11, a11, '0'
    add     a8, sp, a6
    s8i     a11, a8, 0
    addi    a6, a6, 1
    mov     a5, a10
    j       1b
2:  beqz    a6, 3f
    addi    a6, a6, -1
    bgeu    a4, a3, 3f
    add     a8, sp, a6
    l8ui    a9, a8, 0
    add     a8, a2, a4
    s8i     a9, a8, 0
    addi    a4, a4, 1
    j       2b
3:  mov     a2, a4
    retw.n
    .size rr_append_u32, .-rr_append_u32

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
    beqz    a10, .Lrc_chk_stats
    mov     a10, a6
    mov     a11, a7
    movi    a12, .Lrcli_role_resp
    call8   rr_copy_cstr
    mov     a2, a10
    retw.n

.Lrc_chk_stats:
    /* "room.stats" -> "posts=<N> pushes=<M>" */
    mov     a10, a4
    mov     a11, a5
    movi    a12, .Lrcli_room_stats
    call8   rr_eq
    beqz    a10, .Lrc_chk_clear
    mov     a10, a6
    mov     a11, a7
    movi    a12, 0
    movi    a13, .Lrcli_posts_eq
    call8   rr_append_cstr
    mov     a12, a10
    mov     a10, a6
    mov     a11, a7
    l32i    a13, a2, ROOM_OFF_PCOUNT
    call8   rr_append_u32
    mov     a12, a10
    mov     a10, a6
    mov     a11, a7
    movi    a13, .Lrcli_pushes_eq
    call8   rr_append_cstr
    mov     a12, a10
    mov     a10, a6
    mov     a11, a7
    l32i    a13, a2, ROOM_OFF_NUM_PUSHES
    call8   rr_append_u32
    mov     a2, a10
    retw.n

.Lrc_chk_clear:
    /* "room.clear" -> reset post_head & post_count and zero post ring */
    mov     a10, a4
    mov     a11, a5
    movi    a12, .Lrcli_room_clear
    call8   rr_eq
    beqz    a10, .Lrc_none
    movi    a8, 0
    s32i    a8, a2, ROOM_OFF_PHEAD
    s32i    a8, a2, ROOM_OFF_PCOUNT
    movi    a9, ROOM_OFF_POSTS
    add     a9, a2, a9
    movi    a10, (ROOM_MAX_POSTS * ROOM_POST_STRIDE)
1:  s32i    a8, a9, 0
    addi    a9, a9, 4
    addi    a10, a10, -4
    bnez    a10, 1b
    mov     a10, a6
    mov     a11, a7
    movi    a12, .Lrcli_ok
    call8   rr_copy_cstr
    mov     a2, a10
    retw.n

.Lrc_none:
    movi    a2, 0
    retw.n
    .size mc_room_cli, .-mc_room_cli
