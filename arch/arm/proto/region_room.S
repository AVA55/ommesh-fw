/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Regions, Room Server, Signed Time Sync, Bridge,
 *                             MQTT 3.1.1, WebSocket RFC 6455 & Ed25519 JWT
 * Port of meshcore-rs crates/meshcore/src/{region.rs, repeater/room.rs,
 *                                          timesync.rs, bridge.rs, uplink.rs}
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    /* RegionTable layout (136 bytes, 4-byte aligned):
     *   +0  u32 count (0..16)
     *   +4  u32 wildcard_flags (bit 0 = REGION_DENY_FLOOD)
     *   +8  16 * 8B entries: +0 u16 code, +2 u8 flags (bit 0 = DENY_FLOOD), +3..7 pad
     */
    .equ RTBL_OFF_COUNT,        0
    .equ RTBL_OFF_WC_FLAGS,     4
    .equ RTBL_OFF_ENTRIES,      8
    .equ RTBL_ENTRY_STRIDE,     8
    .equ RTBL_MAX_ENTRIES,      16

    /* RoomState layout (3024 bytes, 4-byte aligned):
     *   +0   u32 next_post_idx (0..15)
     *   +4   u32 post_count
     *   +8   u32 sub_count     (0..8)
     *   +12  u32 push_count
     *   +16  8 * 48B subscribers:
     *          +0 pub_key(32), +32 sync_since(4), +36 pending_ack(4),
     *          +40 push_ts(4), +44 perm(1), +45 failures(1), +46 pad(2)
     *   +400 16 * 164B posts:
     *          +0 author_pub4(4), +4 timestamp(4), +8 text_len(4), +12 text[152]
     */
    .equ ROOM_OFF_NEXT_POST,    0
    .equ ROOM_OFF_POST_COUNT,   4
    .equ ROOM_OFF_SUB_COUNT,    8
    .equ ROOM_OFF_PUSH_COUNT,   12
    .equ ROOM_OFF_SUBS,         16
    .equ ROOM_SUB_STRIDE,       48
    .equ ROOM_SUB_MAX,          8
    .equ ROOM_OFF_POSTS,        400
    .equ ROOM_POST_STRIDE,      164
    .equ ROOM_POST_MAX,         16
    .equ ROOM_MAX_POST_LEN,     151
    .equ ROOM_STRUCT_SIZE,      3024

    /* Bridge constants */
    .equ BRIDGE_MAGIC_HI,       0xC0
    .equ BRIDGE_MAGIC_LO,       0x3E
    .equ BRIDGE_MAX_FRAME,      250

    /* JWT lifetime */
    .equ JWT_LIFETIME_SECS,     3600

    .text

/* ============================================================================
 * 1. Regions: mc_region_transport_code & mc_region_filter_check
 * ============================================================================ */

/* u16 mc_region_transport_code(const u8 *name, u32 len)
 * Computes SHA-256("#<name>")[0..2] LE (if name already starts with '#', hashes as-is).
 * Matches tools/vectors_phase2.json: "#Europe"/"Europe" -> 0xA347, "#Russia"/"Russia" -> 0x4068.
 */
    .global mc_region_transport_code
    .type mc_region_transport_code, %function
    .thumb_func
mc_region_transport_code:
    push    {r4-r6, lr}
    sub     sp, sp, #64             /* sp+0..31: hashtag buf, sp+32..63: sha256 digest */
    mov     r4, r0                  /* name */
    mov     r5, r1                  /* len */
    cmp     r5, #0
    beq     .Lrtc_zero

    mov     r6, #0                  /* out_len */
    ldrb    r0, [r4, #0]
    cmp     r0, #'#'
    beq     .Lrtc_copy
    movs    r0, #'#'
    strb    r0, [sp, #0]
    movs    r6, #1

.Lrtc_copy:
    movs    r1, #0
.Lrtc_loop:
    cmp     r1, r5
    bhs     .Lrtc_hash
    cmp     r6, #32
    bhs     .Lrtc_hash
    ldrb    r2, [r4, r1]
    strb    r2, [sp, r6]
    adds    r1, r1, #1
    adds    r6, r6, #1
    b       .Lrtc_loop

.Lrtc_hash:
    mov     r0, sp
    mov     r1, r6
    add     r2, sp, #32
    bl      mc_sha256

    ldrb    r0, [sp, #32]
    ldrb    r1, [sp, #33]
    orr     r0, r0, r1, lsl #8
    /* Reserved codes: 0x0000 -> 0x0001, 0xFFFF -> 0xFFFE */
    cmp     r0, #0
    it      eq
    moveq   r0, #1
    movw    r1, #0xFFFF
    cmp     r0, r1
    it      eq
    subeq   r0, r0, #1
    add     sp, sp, #64
    pop     {r4-r6, pc}

.Lrtc_zero:
    movs    r0, #0
    add     sp, sp, #64
    pop     {r4-r6, pc}
    .size mc_region_transport_code, . - mc_region_transport_code


/* u32 mc_region_filter_check(const RegionTable *tbl, const Packet *pkt)
 * Returns 1 if flood is permitted by region table, 0 if denied.
 */
    .global mc_region_filter_check
    .type mc_region_filter_check, %function
    .thumb_func
mc_region_filter_check:
    push    {r4-r6, lr}
    ldrb    r2, [r1, #PKT_OFF_HEADER]
    and     r2, r2, #MC_PH_ROUTE_MASK
    cmp     r2, #MC_ROUTE_TRANSPORT_FLOOD
    bne     .Lrf_wildcard
    ldrh    r3, [r1, #PKT_OFF_TC0]
    cbz     r3, .Lrf_wildcard

    /* Scoped flood: look up tc0 in tbl->entries */
    ldr     r4, [r0, #RTBL_OFF_COUNT]
    cmp     r4, #RTBL_MAX_ENTRIES
    it      hi
    movhi   r4, #RTBL_MAX_ENTRIES
    adds    r5, r0, #RTBL_OFF_ENTRIES
    movs    r6, #0
.Lrf_scan:
    cmp     r6, r4
    bhs     .Lrf_deny
    ldrh    r2, [r5, #0]
    cmp     r2, r3
    bne     .Lrf_next
    ldrb    r2, [r5, #2]            /* flags: bit 0 = DENY_FLOOD */
    tst     r2, #1
    beq     .Lrf_allow
    b       .Lrf_deny
.Lrf_next:
    adds    r5, r5, #RTBL_ENTRY_STRIDE
    adds    r6, r6, #1
    b       .Lrf_scan

.Lrf_wildcard:
    ldr     r2, [r0, #RTBL_OFF_WC_FLAGS]
    tst     r2, #1
    beq     .Lrf_allow
.Lrf_deny:
    movs    r0, #0
    pop     {r4-r6, pc}
.Lrf_allow:
    movs    r0, #1
    pop     {r4-r6, pc}
    .size mc_region_filter_check, . - mc_region_filter_check


/* ============================================================================
 * 2. Room Server: mc_room_add_sub, mc_room_handle_post, mc_room_ack_push, mc_room_cli
 * ============================================================================ */

/* u32 mc_room_add_sub(RoomState *r, const u8 *pub32, u8 perm) -> 1=ok, 0=full */
    .global mc_room_add_sub
    .type mc_room_add_sub, %function
    .thumb_func
mc_room_add_sub:
    push    {r4-r6, lr}
    ldr     r3, [r0, #ROOM_OFF_SUB_COUNT]
    cmp     r3, #ROOM_SUB_MAX
    bhs     .Lras_full
    movs    r4, #ROOM_SUB_STRIDE
    add     r5, r0, #ROOM_OFF_SUBS
    mla     r5, r3, r4, r5
    /* Zero 48-byte subscriber slot */
    movs    r6, #0
    movs    r4, #0
1:
    str     r6, [r5, r4]
    adds    r4, r4, #4
    cmp     r4, #ROOM_SUB_STRIDE
    blo     1b
    /* Copy 32-byte pubkey */
    movs    r4, #0
2:
    ldrb    r6, [r1, r4]
    strb    r6, [r5, r4]
    adds    r4, r4, #1
    cmp     r4, #MC_PUB_KEY_SIZE
    blo     2b
    strb    r2, [r5, #44]           /* perm */
    adds    r3, r3, #1
    str     r3, [r0, #ROOM_OFF_SUB_COUNT]
    movs    r0, #1
    pop     {r4-r6, pc}
.Lras_full:
    movs    r0, #0
    pop     {r4-r6, pc}
    .size mc_room_add_sub, . - mc_room_add_sub


/* u32 mc_room_handle_post(RoomState *r, const u8 *author_pub32, u32 timestamp,
 *                         const u8 *text, u32 text_len)
 * Args: r0=r, r1=author_pub32, r2=timestamp, r3=text, [sp+0]=text_len
 * Stores post in 16-entry ring buffer and queues subscriber pushes + expected ACKs.
 */
    .global mc_room_handle_post
    .type mc_room_handle_post, %function
    .thumb_func
mc_room_handle_post:
    push    {r4-r10, lr}            /* 32 bytes -> text_len at [sp, #32] */
    mov     r4, r0                  /* room */
    mov     r5, r1                  /* author_pub32 */
    mov     r6, r2                  /* timestamp */
    mov     r7, r3                  /* text */
    ldr     r8, [sp, #32]           /* text_len */

    cmp     r8, #0
    beq     .Lrp_err
    cmp     r8, #ROOM_MAX_POST_LEN
    it      hi
    movhi   r8, #ROOM_MAX_POST_LEN

    /* Slot ptr = r + ROOM_OFF_POSTS + (next_post_idx & 15) * 164 */
    ldr     r9, [r4, #ROOM_OFF_NEXT_POST]
    and     r9, r9, #(ROOM_POST_MAX - 1)
    movw    r0, #ROOM_POST_STRIDE
    add     r10, r4, #ROOM_OFF_POSTS
    mla     r10, r9, r0, r10

    /* Write author_pub4 (or 0 if author_pub32 == NULL) */
    movs    r0, #0
    cbz     r5, 1f
    ldrb    r0, [r5, #0]
    ldrb    r1, [r5, #1]; orr r0, r0, r1, lsl #8
    ldrb    r1, [r5, #2]; orr r0, r0, r1, lsl #16
    ldrb    r1, [r5, #3]; orr r0, r0, r1, lsl #24
1:
    str     r0, [r10, #0]           /* author_pub4 */
    str     r6, [r10, #4]           /* timestamp */
    str     r8, [r10, #8]           /* text_len */

    /* Copy text + NUL */
    adds    r1, r10, #12
    movs    r2, #0
2:
    ldrb    r3, [r7, r2]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r2, r8
    blo     2b
    movs    r3, #0
    strb    r3, [r1, r8]

    /* Advance ring head & post_count */
    adds    r9, r9, #1
    and     r9, r9, #(ROOM_POST_MAX - 1)
    str     r9, [r4, #ROOM_OFF_NEXT_POST]
    ldr     r0, [r4, #ROOM_OFF_POST_COUNT]
    adds    r0, r0, #1
    str     r0, [r4, #ROOM_OFF_POST_COUNT]

    /* Push to eligible subscribers (author != sub && pending_ack == 0):
     * Build push header+text on stack: [ts(4), flags=0x08, author_pub4(4), text(r8), sub_pub(32)]
     */
    ldr     r9, [r4, #ROOM_OFF_SUB_COUNT]
    cmp     r9, #0
    beq     .Lrp_ok
    cmp     r9, #ROOM_SUB_MAX
    it      hi
    movhi   r9, #ROOM_SUB_MAX

    sub     sp, sp, #232            /* sp+0..199: hash input (max 9+151+32=192), sp+200..231: digest */
    str     r6, [sp, #0]            /* ts LE32 */
    movs    r0, #(2 << 2)           /* TXT_TYPE_SIGNED_PLAIN << 2 */
    strb    r0, [sp, #4]
    ldr     r0, [r10, #0]           /* author_pub4 */
    strb    r0, [sp, #5]
    lsrs    r1, r0, #8;  strb r1, [sp, #6]
    lsrs    r1, r0, #16; strb r1, [sp, #7]
    lsrs    r1, r0, #24; strb r1, [sp, #8]
    /* Copy text into sp+9 */
    movs    r1, #0
3:
    ldrb    r2, [r7, r1]
    adds    r3, r1, #9
    strb    r2, [sp, r3]
    adds    r1, r1, #1
    cmp     r1, r8
    blo     3b

    add     r5, r4, #ROOM_OFF_SUBS  /* r5 = sub ptr */
    movs    r7, #0                  /* sub index */
.Lrp_sub_loop:
    cmp     r7, r9
    bhs     .Lrp_sub_done
    /* Skip if author matches subscriber's first 4 bytes */
    ldr     r0, [r10, #0]
    ldr     r1, [r5, #0]
    cmp     r0, r1
    beq     .Lrp_sub_next
    /* Skip if pending_ack already non-zero */
    ldr     r0, [r5, #36]
    cbnz    r0, .Lrp_sub_next

    /* Append sub->pub_key[0..31] at sp + 9 + text_len */
    adds    r1, r8, #9
    add     r2, sp, r1
    movs    r3, #0
4:
    ldrb    r0, [r5, r3]
    strb    r0, [r2, r3]
    adds    r3, r3, #1
    cmp     r3, #MC_PUB_KEY_SIZE
    blo     4b

    /* SHA-256 -> sp+200 -> pending_ack */
    mov     r0, sp
    adds    r1, r8, #(9 + MC_PUB_KEY_SIZE)
    add     r2, sp, #200
    bl      mc_sha256

    ldr     r0, [sp, #200]
    cmp     r0, #0
    it      eq
    moveq   r0, #1                  /* non-zero pending ACK */
    str     r0, [r5, #36]           /* pending_ack */
    str     r6, [r5, #40]           /* push_ts */
    ldr     r0, [r4, #ROOM_OFF_PUSH_COUNT]
    adds    r0, r0, #1
    str     r0, [r4, #ROOM_OFF_PUSH_COUNT]

.Lrp_sub_next:
    adds    r5, r5, #ROOM_SUB_STRIDE
    adds    r7, r7, #1
    b       .Lrp_sub_loop

.Lrp_sub_done:
    add     sp, sp, #232
.Lrp_ok:
    movs    r0, #1
    pop     {r4-r10, pc}
.Lrp_err:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_room_handle_post, . - mc_room_handle_post


/* u32 mc_room_ack_push(RoomState *r, u32 ack) -> 1=matched & advanced sync_since, 0=miss */
    .global mc_room_ack_push
    .type mc_room_ack_push, %function
    .thumb_func
mc_room_ack_push:
    push    {r4-r5, lr}
    cbz     r1, .Lra_miss
    ldr     r2, [r0, #ROOM_OFF_SUB_COUNT]
    cmp     r2, #ROOM_SUB_MAX
    it      hi
    movhi   r2, #ROOM_SUB_MAX
    add     r3, r0, #ROOM_OFF_SUBS
    movs    r4, #0
1:
    cmp     r4, r2
    bhs     .Lra_miss
    ldr     r5, [r3, #36]           /* pending_ack */
    cmp     r5, r1
    bne     2f
    /* Matched! Clear pending_ack & failures, advance sync_since */
    movs    r5, #0
    str     r5, [r3, #36]
    strb    r5, [r3, #45]
    ldr     r5, [r3, #40]           /* push_ts */
    str     r5, [r3, #32]           /* sync_since */
    movs    r0, #1
    pop     {r4-r5, pc}
2:
    adds    r3, r3, #ROOM_SUB_STRIDE
    adds    r4, r4, #1
    b       1b
.Lra_miss:
    movs    r0, #0
    pop     {r4-r5, pc}
    .size mc_room_ack_push, . - mc_room_ack_push


/* Local string helper: copy NUL-term src (r0) to dst (r1) bounded by cap (r2) -> r0=len */
    .type _rr_copy_cstr, %function
    .thumb_func
_rr_copy_cstr:
    movs    r3, #0
1:
    cmp     r3, r2
    bhs     2f
    ldrb    r12, [r0, r3]
    cmp     r12, #0
    beq     2f
    strb    r12, [r1, r3]
    adds    r3, r3, #1
    b       1b
2:
    mov     r0, r3
    bx      lr

/* Local prefix match: r0=buf, r1=len, r2=lit(NUL-term) -> r0=lit_len if prefix else 0 */
    .type _rr_starts, %function
    .thumb_func
_rr_starts:
    push    {r4, lr}
    movs    r3, #0
1:
    ldrb    r4, [r2, r3]
    cbz     r4, 2f
    cmp     r3, r1
    bhs     3f
    ldrb    r12, [r0, r3]
    cmp     r12, r4
    bne     3f
    adds    r3, r3, #1
    b       1b
2:
    mov     r0, r3
    pop     {r4, pc}
3:
    movs    r0, #0
    pop     {r4, pc}

/* u32 mc_room_cli(RoomState *r, u32 now_sec, const u8 *cmd, u32 cmd_len, u8 *resp, u32 resp_cap)
 * Args: r0=r, r1=now_sec, r2=cmd, r3=cmd_len, [sp+0]=resp, [sp+4]=resp_cap
 * Returns response byte length, or 0 if not a room-specific CLI command.
 */
    .global mc_room_cli
    .type mc_room_cli, %function
    .thumb_func
mc_room_cli:
    push    {r4-r9, lr}             /* 28 bytes -> [sp+28]=resp, [sp+32]=resp_cap */
    mov     r4, r0                  /* room */
    mov     r5, r1                  /* now_sec */
    mov     r6, r2                  /* cmd */
    mov     r7, r3                  /* cmd_len */
    ldr     r8, [sp, #28]           /* resp */
    ldr     r9, [sp, #32]           /* resp_cap */

    /* 1. "room.post" */
    mov     r0, r6
    mov     r1, r7
    ldr     r2, =.Ls_rm_post
    bl      _rr_starts
    cbz     r0, .Lrc_chk_rep
    add     r1, r6, r0              /* rest ptr */
    sub     r2, r7, r0              /* rest len */
    /* Skip spaces */
1:
    cbz     r2, .Lrc_empty_post
    ldrb    r0, [r1]
    cmp     r0, #' '
    bne     2f
    adds    r1, r1, #1
    subs    r2, r2, #1
    b       1b
2:
    /* Call mc_room_handle_post(r, NULL, now_sec, msg, msg_len) */
    sub     sp, sp, #8
    str     r2, [sp, #0]
    mov     r0, r4
    movs    r3, r1
    movs    r1, #0                  /* system author */
    mov     r2, r5                  /* now_sec */
    bl      mc_room_handle_post
    add     sp, sp, #8
    ldr     r0, =.Ls_rm_ok
    mov     r1, r8
    mov     r2, r9
    bl      _rr_copy_cstr
    pop     {r4-r9, pc}

.Lrc_empty_post:
    ldr     r0, =.Ls_rm_empty
    mov     r1, r8
    mov     r2, r9
    bl      _rr_copy_cstr
    pop     {r4-r9, pc}

.Lrc_chk_rep:
    mov     r0, r6
    mov     r1, r7
    ldr     r2, =.Ls_rm_setrep
    bl      _rr_starts
    cbz     r0, .Lrc_chk_nbr
    ldr     r0, =.Ls_rm_rep_err
    mov     r1, r8
    mov     r2, r9
    bl      _rr_copy_cstr
    pop     {r4-r9, pc}

.Lrc_chk_nbr:
    mov     r0, r6
    mov     r1, r7
    ldr     r2, =.Ls_rm_nbr
    bl      _rr_starts
    cbz     r0, .Lrc_chk_role
    ldr     r0, =.Ls_rm_notsup
    mov     r1, r8
    mov     r2, r9
    bl      _rr_copy_cstr
    pop     {r4-r9, pc}

.Lrc_chk_role:
    mov     r0, r6
    mov     r1, r7
    ldr     r2, =.Ls_rm_role
    bl      _rr_starts
    cbz     r0, .Lrc_none
    ldr     r0, =.Ls_rm_role_resp
    mov     r1, r8
    mov     r2, r9
    bl      _rr_copy_cstr
    pop     {r4-r9, pc}

.Lrc_none:
    movs    r0, #0
    pop     {r4-r9, pc}
    .size mc_room_cli, . - mc_room_cli


/* ============================================================================
 * 3. Signed Network Time Sync (timesync.rs)
 * ============================================================================ */

/* u32 mc_timesync_verify_token(const u8 *tok85, const u8 *server_pub32,
 *                              const u8 *expected_nonce8_or_null, u64 *out_unix_ms)
 * Verifies:
 *   - tok[0] == TIME_TOKEN_VERSION (1)
 *   - optional nonce match at tok[9..16]
 *   - key_id == SHA-256(server_pub32)[0..4] at tok[17..20]
 *   - Ed25519 signature at tok[21..84] over "meshcore-time/1" || tok[0..16] (32 bytes)
 * Returns 1 if valid (and writes u64 LE unix_ms to *out_unix_ms if non-NULL), else 0.
 */
    .global mc_timesync_verify_token
    .type mc_timesync_verify_token, %function
    .thumb_func
mc_timesync_verify_token:
    push    {r4-r7, lr}             /* 20 bytes */
    sub     sp, sp, #68             /* 20+68=88 (8B aligned): sp+0..31 digest, sp+32..63 msg32 */
    mov     r4, r0                  /* tok85 */
    mov     r5, r1                  /* server_pub32 */
    mov     r6, r2                  /* expected_nonce8_or_null */
    mov     r7, r3                  /* out_unix_ms */

    /* 1. Version == 1 */
    ldrb    r0, [r4, #0]
    cmp     r0, #TIME_TOKEN_VERSION
    bne     .Lts_fail

    /* 2. Optional nonce match (tok[9..16] == expected_nonce[0..7]) */
    cbz     r6, .Lts_key_id
    movs    r0, #0
1:
    adds    r1, r0, #9
    ldrb    r2, [r4, r1]
    ldrb    r3, [r6, r0]
    cmp     r2, r3
    bne     .Lts_fail
    adds    r0, r0, #1
    cmp     r0, #8
    blo     1b

.Lts_key_id:
    /* 3. key_id = SHA-256(server_pub32)[0..3] must equal tok[17..20] */
    mov     r0, r5
    movs    r1, #MC_PUB_KEY_SIZE
    mov     r2, sp                  /* digest32 */
    bl      mc_sha256

    movs    r0, #0
2:
    ldrb    r1, [sp, r0]
    adds    r2, r0, #17
    ldrb    r3, [r4, r2]
    cmp     r1, r3
    bne     .Lts_fail
    adds    r0, r0, #1
    cmp     r0, #4
    blo     2b

    /* 4. Construct 32-byte signed message at sp+32: "meshcore-time/1"(15) || tok[0..16](17) */
    ldr     r0, =.Ls_ts_ctx
    add     r1, sp, #32
    movs    r2, #15
3:
    ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     3b

    mov     r0, r4
    movs    r2, #17
4:
    ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     4b

    /* 5. Verify Ed25519 signature at tok + 21 */
    mov     r0, r5                  /* server_pub32 */
    add     r1, sp, #32             /* msg32 */
    movs    r2, #32                 /* msg_len */
    adds    r3, r4, #21             /* sig64 */
    bl      mc_ed25519_verify
    cmp     r0, #1
    bne     .Lts_fail

    /* 6. Write u64 LE unix_ms from tok[1..8] to out_unix_ms (if non-NULL) */
    cbz     r7, .Lts_ok
    movs    r0, #0
5:
    adds    r1, r0, #1
    ldrb    r2, [r4, r1]
    strb    r2, [r7, r0]
    adds    r0, r0, #1
    cmp     r0, #8
    blo     5b

.Lts_ok:
    movs    r0, #1
    add     sp, sp, #68
    pop     {r4-r7, pc}
.Lts_fail:
    movs    r0, #0
    add     sp, sp, #68
    pop     {r4-r7, pc}
    .size mc_timesync_verify_token, . - mc_timesync_verify_token


/* u32 mc_timesync_apply(u64 *cur_unix_ms, const u8 *tok85, const u8 *server_pub32,
 *                       const u8 *expected_nonce8_or_null, u32 rtt_ms)
 * Args: r0=cur_unix_ms, r1=tok85, r2=server_pub32, r3=nonce_or_null, [sp+0]=rtt_ms
 * Beacon (nonce==NULL): forward-only (rejects tok_ms <= *cur_unix_ms).
 * Request (nonce!=NULL): requires rtt_ms <= 30000 ms; sets *cur_unix_ms = tok_ms + rtt/2.
 */
    .global mc_timesync_apply
    .type mc_timesync_apply, %function
    .thumb_func
mc_timesync_apply:
    push    {r4-r7, lr}             /* 20 bytes -> rtt_ms at [sp, #20] */
    sub     sp, sp, #12             /* sp+0..7: tok_ms (u64); 20+12=32 (8B aligned) */
    mov     r4, r0                  /* cur_unix_ms */
    mov     r5, r3                  /* nonce_or_null */
    ldr     r6, [sp, #32]           /* rtt_ms (20 + 12) */

    /* If nonce request, enforce RTT <= TIME_MAX_RTT_MS (30000) */
    cbz     r5, .Ltsa_verify
    ldr     r0, =TIME_MAX_RTT_MS
    cmp     r6, r0
    bhi     .Ltsa_fail

.Ltsa_verify:
    mov     r0, r1                  /* tok85 */
    mov     r1, r2                  /* server_pub32 */
    mov     r2, r5                  /* nonce_or_null */
    mov     r3, sp                  /* &tok_ms */
    bl      mc_timesync_verify_token
    cmp     r0, #1
    bne     .Ltsa_fail

    ldr     r0, [sp, #0]            /* tok_lo */
    ldr     r1, [sp, #4]            /* tok_hi */
    cbz     r5, .Ltsa_beacon

    /* Request mode: est = tok_ms + rtt_ms / 2 (may step forward or back) */
    lsrs    r2, r6, #1
    adds    r0, r0, r2
    adc     r1, r1, #0
    str     r0, [r4, #0]
    str     r1, [r4, #4]
    movs    r0, #1
    add     sp, sp, #12
    pop     {r4-r7, pc}

.Ltsa_beacon:
    /* Beacon mode: strictly forward-only (tok_ms > *cur_unix_ms) */
    ldr     r2, [r4, #0]            /* cur_lo */
    ldr     r3, [r4, #4]            /* cur_hi */
    cmp     r1, r3
    blo     .Ltsa_fail
    bhi     .Ltsa_b_set
    cmp     r0, r2
    bls     .Ltsa_fail
.Ltsa_b_set:
    str     r0, [r4, #0]
    str     r1, [r4, #4]
    movs    r0, #1
    add     sp, sp, #12
    pop     {r4-r7, pc}

.Ltsa_fail:
    movs    r0, #0
    add     sp, sp, #12
    pop     {r4-r7, pc}
    .size mc_timesync_apply, . - mc_timesync_apply


/* ============================================================================
 * 3b. Live Air Network Time Engine (timesync.rs wire parity)
 *   - Passive #time GRP_DATA (0x06) beacon receiver (AES-128 + HMAC-SHA256 +
 *     0xFF01 header + nw.ommesh.ru Ed25519 verify + hop airtime lag + drift window)
 *   - ADVERT FEAT1_TIME_SERVER (0x4000) gateway & route discovery
 *   - Active ANON_REQ (0x1E) builder (X25519 ECDH + reversed direct route + nonce8)
 *   - RESPONSE (0x01) & bundled PATH+RESPONSE (0x08) answer verifier (RTT/2, steps
 *     forward OR backward, works even when gateway is also a contact/ACL peer)
 * ============================================================================ */
    .weak mc_companion_find_pub_by_prefix6
    .weak hal_rng_fill

.equ TS_GW_MAX,         4
.equ TS_GW_STRIDE,      112
/* Gateway slot (112B):
 *   +0   u8[6]  prefix6
 *   +6   u8     has_pub
 *   +7   u8     has_route
 *   +8   u8[32] pub_key
 *   +40  u8     path_len
 *   +41  u8[64] path
 *   +105 u8[3]  _pad
 *   +108 u32    heard_ms
 */

/* Helper: unsigned 64-bit (r0=lo, r1=hi) / 1000 -> r0 = u32 seconds */
    .type _ts_u64_div1000, %function
    .thumb_func
_ts_u64_div1000:
    movs    r2, #0
    movw    r3, #1000
    movs    r12, #64
1:  adds    r0, r0, r0
    adcs    r1, r1, r1
    adcs    r2, r2, r2
    cmp     r2, r3
    blo     2f
    subs    r2, r2, r3
    adds    r0, r0, #1
2:  subs    r12, r12, #1
    bne     1b
    bx      lr

/* Helper: sync g_ts_ctx.unix_ms with node->rtc_sec if node->rtc_sec changed */
    .type _ts_sync_from_node, %function
    .thumb_func
_ts_sync_from_node:
    ldr     r1, =g_ts_ctx
    ldr     r2, [r0, #NODE_OFF_RTC_SEC]
    ldr     r3, [r1, #8]            /* last_rtc_sec */
    cmp     r2, r3
    beq     2f
    /* Check if +1s tick from non-zero last_rtc_sec (preserves sub-second ms!) */
    cmp     r3, #0
    beq     1f
    adds    r12, r3, #1
    cmp     r2, r12
    bne     1f
    str     r2, [r1, #8]
    ldr     r3, [r1, #0]
    ldr     r12, [r1, #4]
    adds    r3, r3, #1000
    adc     r12, r12, #0
    str     r3, [r1, #0]
    str     r12, [r1, #4]
    bx      lr
1:  str     r2, [r1, #8]
    movw    r3, #1000
    umull   r3, r12, r2, r3
    str     r3, [r1, #0]
    str     r12, [r1, #4]
2:  bx      lr

/* u32 mc_timesync_get_mode(void) -> 0=off, 1=listen (default), 2=auto */
    .global mc_timesync_get_mode
    .type mc_timesync_get_mode, %function
    .thumb_func
mc_timesync_get_mode:
    ldr     r1, =g_ts_ctx
    ldrb    r0, [r1, #16]           /* mode_plus1 (0 -> default LISTEN=1) */
    cmp     r0, #0
    beq     1f
    subs    r0, r0, #1
    bx      lr
1:  movs    r0, #TIME_MODE_LISTEN
    bx      lr
    .size mc_timesync_get_mode, . - mc_timesync_get_mode

/* void mc_timesync_set_mode(u32 mode) */
    .global mc_timesync_set_mode
    .type mc_timesync_set_mode, %function
    .thumb_func
mc_timesync_set_mode:
    cmp     r0, #2
    it      hi
    movhi   r0, #TIME_MODE_LISTEN
    adds    r0, r0, #1
    ldr     r1, =g_ts_ctx
    strb    r0, [r1, #16]
    movs    r0, #0
    strb    r0, [r1, #19]           /* clear ask_due */
    bx      lr
    .size mc_timesync_set_mode, . - mc_timesync_set_mode

/* u32 mc_timesync_get_clock_state(void) -> 0=Unknown, 1=Approx, 2=Trusted */
    .global mc_timesync_get_clock_state
    .type mc_timesync_get_clock_state, %function
    .thumb_func
mc_timesync_get_clock_state:
    ldr     r1, =g_ts_ctx
    ldrb    r0, [r1, #17]
    bx      lr
    .size mc_timesync_get_clock_state, . - mc_timesync_get_clock_state

/* void mc_timesync_note_set(NodeState *node, u32 clock_state) */
    .global mc_timesync_note_set
    .type mc_timesync_note_set, %function
    .thumb_func
mc_timesync_note_set:
    ldr     r2, =g_ts_ctx
    strb    r1, [r2, #17]
    cbz     r0, 1f
    ldr     r3, [r0, #NODE_OFF_RTC_SEC]
    str     r3, [r2, #8]
    movw    r12, #1000
    umull   r3, r12, r3, r12
    str     r3, [r2, #0]
    str     r12, [r2, #4]
    cmp     r1, #TIME_CLOCK_TRUSTED
    bne     1f
    ldr     r3, [r0, #NODE_OFF_UPTIME_MS]
    str     r3, [r2, #12]
1:  bx      lr
    .size mc_timesync_note_set, . - mc_timesync_note_set

/* void mc_timesync_set_key(const u8 *pub32_or_null) */
    .global mc_timesync_set_key
    .type mc_timesync_set_key, %function
    .thumb_func
mc_timesync_set_key:
    ldr     r1, =g_ts_ctx
    cbnz    r0, 1f
    movs    r2, #0
    strb    r2, [r1, #18]
    bx      lr
1:  adds    r2, r1, #40
    movs    r3, #0
2:  ldrb    r12, [r0, r3]
    strb    r12, [r2, r3]
    adds    r3, r3, #1
    cmp     r3, #32
    blo     2b
    movs    r2, #1
    strb    r2, [r1, #18]
    bx      lr
    .size mc_timesync_set_key, . - mc_timesync_set_key

/* void mc_timesync_learn_pub(const u8 *pub32) */
    .global mc_timesync_learn_pub
    .type mc_timesync_learn_pub, %function
    .thumb_func
mc_timesync_learn_pub:
    push    {r4-r6, lr}
    cbz     r0, .Ltlp_done
    ldr     r1, =g_ts_ctx
    ldrb    r2, [r1, #31]           /* gw_count */
    ldr     r3, =g_ts_gateways
    movs    r4, #0
.Ltlp_loop:
    cmp     r4, r2
    bhs     .Ltlp_done
    movs    r5, #0
1:  ldrb    r6, [r3, r5]
    ldrb    r12, [r0, r5]
    cmp     r6, r12
    bne     .Ltlp_next
    adds    r5, r5, #1
    cmp     r5, #6
    blo     1b
    /* Match! Copy pub32 into slot+8 */
    adds    r5, r3, #8
    movs    r6, #0
2:  ldrb    r12, [r0, r6]
    strb    r12, [r5, r6]
    adds    r6, r6, #1
    cmp     r6, #32
    blo     2b
    movs    r6, #1
    strb    r6, [r3, #6]            /* has_pub = 1 */
    b       .Ltlp_done
.Ltlp_next:
    adds    r3, r3, #TS_GW_STRIDE
    adds    r4, r4, #1
    b       .Ltlp_loop
.Ltlp_done:
    pop     {r4-r6, pc}
    .size mc_timesync_learn_pub, . - mc_timesync_learn_pub

/* Internal helper: upsert gateway slot and record incoming route from pkt
 * Args: r0=node, r1=pkt, r2=prefix6, r3=full_pub32_or_null */
    .type _ts_upsert_gw_route, %function
    .thumb_func
_ts_upsert_gw_route:
    push    {r4-r10, lr}
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    mov     r6, r2                  /* prefix6 */
    mov     r7, r3                  /* pub32 or NULL */

    ldr     r8, =g_ts_ctx
    ldrb    r9, [r8, #31]           /* gw_count */
    ldr     r10, =g_ts_gateways
    movs    r0, #0
.Ltug_find:
    cmp     r0, r9
    bhs     .Ltug_alloc
    movs    r1, #0
1:  ldrb    r2, [r10, r1]
    ldrb    r3, [r6, r1]
    cmp     r2, r3
    bne     .Ltug_fnext
    adds    r1, r1, #1
    cmp     r1, #6
    blo     1b
    b       .Ltug_fill              /* found in r10 */
.Ltug_fnext:
    adds    r10, r10, #TS_GW_STRIDE
    adds    r0, r0, #1
    b       .Ltug_find

.Ltug_alloc:
    cmp     r9, #TS_GW_MAX
    bhs     .Ltug_evict
    adds    r0, r9, #1
    strb    r0, [r8, #31]
    b       .Ltug_init
.Ltug_evict:
    /* Evict oldest heard_ms among 4 slots */
    ldr     r10, =g_ts_gateways
    mov     r0, r10                 /* best_ptr */
    ldr     r1, [r10, #108]         /* best_heard */
    movs    r2, #1
    adds    r3, r10, #TS_GW_STRIDE
2:  cmp     r2, #TS_GW_MAX
    bhs     3f
    ldr     r12, [r3, #108]
    cmp     r12, r1
    bhs     4f
    mov     r1, r12
    mov     r0, r3
4:  adds    r3, r3, #TS_GW_STRIDE
    adds    r2, r2, #1
    b       2b
3:  mov     r10, r0

.Ltug_init:
    movs    r0, #0
    strb    r0, [r10, #6]           /* has_pub = 0 */
    strb    r0, [r10, #7]           /* has_route = 0 */
    movs    r1, #0
5:  ldrb    r2, [r6, r1]
    strb    r2, [r10, r1]
    adds    r1, r1, #1
    cmp     r1, #6
    blo     5b

.Ltug_fill:
    /* Store full pub32 if provided */
    cbz     r7, .Ltug_try_lookup
    adds    r0, r10, #8
    movs    r1, #0
6:  ldrb    r2, [r7, r1]
    strb    r2, [r0, r1]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     6b
    movs    r0, #1
    strb    r0, [r10, #6]
    b       .Ltug_route

.Ltug_try_lookup:
    ldrb    r0, [r10, #6]
    cbnz    r0, .Ltug_route
    /* Search node->neighbors for matching 6B prefix */
    ldr     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r0, #NEIGHBOR_MAX
    it      hi
    movhi   r0, #NEIGHBOR_MAX
    add     r1, r4, #NODE_OFF_NEIGHBORS
    movs    r2, #0
.Ltug_nb_lp:
    cmp     r2, r0
    bhs     .Ltug_try_comp
    movs    r3, #0
7:  ldrb    r12, [r1, r3]
    ldrb    r8, [r10, r3]
    cmp     r12, r8
    bne     8f
    adds    r3, r3, #1
    cmp     r3, #6
    blo     7b
    /* Found in neighbors! Copy 32B pubkey */
    adds    r0, r10, #8
    movs    r3, #0
9:  ldrb    r12, [r1, r3]
    strb    r12, [r0, r3]
    adds    r3, r3, #1
    cmp     r3, #32
    blo     9b
    movs    r0, #1
    strb    r0, [r10, #6]
    b       .Ltug_route
8:  adds    r1, r1, #NEIGHBOR_STRIDE
    adds    r2, r2, #1
    b       .Ltug_nb_lp

.Ltug_try_comp:
    ldr     r12, =mc_companion_find_pub_by_prefix6
    cmp     r12, #0
    beq     .Ltug_route
    mov     r0, r10                 /* prefix6 */
    adds    r1, r10, #8             /* out_pub32 */
    blx     r12
    cbz     r0, .Ltug_route
    movs    r0, #1
    strb    r0, [r10, #6]

.Ltug_route:
    /* Record route from pkt: flood -> pkt->path_len & path; direct -> zero-hop (0) */
    cbz     r5, .Ltug_done
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #MC_ROUTE_FLOOD
    beq     .Ltug_rflood
    cmp     r0, #MC_ROUTE_TRANSPORT_FLOOD
    beq     .Ltug_rflood
    movs    r0, #0
    strb    r0, [r10, #40]          /* path_len = 0 (direct neighbour) */
    movs    r0, #1
    strb    r0, [r10, #7]
    b       .Ltug_stamp
.Ltug_rflood:
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    strb    r0, [r10, #40]
    lsrs    r1, r0, #6
    cmp     r1, #3
    beq     .Ltug_done
    adds    r1, r1, #1
    and     r0, r0, #MC_PATH_HASH_COUNT_MASK
    mul     r1, r0, r1
    cmp     r1, #MC_MAX_PATH_SIZE
    it      hi
    movhi   r1, #MC_MAX_PATH_SIZE
    add     r2, r5, #PKT_OFF_PATH
    adds    r3, r10, #41
    movs    r0, #0
1:  cmp     r0, r1
    bhs     2f
    ldrb    r12, [r2, r0]
    strb    r12, [r3, r0]
    adds    r0, r0, #1
    b       1b
2:  movs    r0, #1
    strb    r0, [r10, #7]
.Ltug_stamp:
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    str     r0, [r10, #108]
.Ltug_done:
    pop     {r4-r10, pc}
    .ltorg

/* Internal helper: apply trusted est_ms (r1:r0 = hi:lo? No: r0=est_lo, r1=est_hi, r2=node)
 * Enforces drift window (30s + elapsed/200) if already Trusted.
 * Returns 1 if applied (updates g_ts_ctx.unix_ms, node->rtc_sec, clock_state=Trusted), else 0. */
    .type _ts_commit_trusted, %function
    .thumb_func
_ts_commit_trusted:
    push    {r4-r8, lr}
    mov     r4, r0                  /* est_lo */
    mov     r5, r1                  /* est_hi */
    mov     r6, r2                  /* node */
    ldr     r7, =g_ts_ctx

    ldrb    r0, [r7, #17]           /* clock_state */
    cmp     r0, #TIME_CLOCK_TRUSTED
    bne     .Ltct_ok

    /* |est_ms - cur_ms| <= 30000 + (uptime_ms - trusted_at_ms) / 200 */
    ldr     r2, [r7, #0]            /* cur_lo */
    ldr     r3, [r7, #4]            /* cur_hi */
    subs    r0, r4, r2
    sbcs    r1, r5, r3
    bhs     1f
    subs    r0, r2, r4
    sbcs    r1, r3, r5
1:  /* If |delta| >= 2^32 ms (~49 days), definitely outside window */
    cmp     r1, #0
    bne     .Ltct_rej
    ldr     r2, [r6, #NODE_OFF_UPTIME_MS]
    ldr     r3, [r7, #12]           /* trusted_at_ms */
    subs    r2, r2, r3
    movs    r3, #200
    udiv    r2, r2, r3
    ldr     r3, =30000
    adds    r2, r2, r3              /* window_ms */
    cmp     r0, r2
    bhi     .Ltct_rej

.Ltct_ok:
    str     r4, [r7, #0]
    str     r5, [r7, #4]
    mov     r0, r4
    mov     r1, r5
    bl      _ts_u64_div1000
    str     r0, [r6, #NODE_OFF_RTC_SEC]
    str     r0, [r7, #8]            /* last_rtc_sec */
    movs    r0, #TIME_CLOCK_TRUSTED
    strb    r0, [r7, #17]
    ldr     r0, [r6, #NODE_OFF_UPTIME_MS]
    str     r0, [r7, #12]           /* trusted_at_ms */
    movs    r0, #0
    strb    r0, [r7, #19]           /* clear ask_due */
    movs    r0, #1
    pop     {r4-r8, pc}
.Ltct_rej:
    movs    r0, #0
    pop     {r4-r8, pc}

/* u32 mc_timesync_rx_packet(NodeState *node, const Packet *pkt)
 * Returns:
 *   0 = unrelated packet (or ADVERT learned passively)
 *   1 = valid #time beacon or pending RESPONSE handled (clock not stepped)
 *   2 = clock updated! (node->rtc_sec & g_ts_ctx.unix_ms set to verified network time)
 */
    .global mc_timesync_rx_packet
    .type mc_timesync_rx_packet, %function
    .thumb_func
mc_timesync_rx_packet:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #212            /* 36+212=248 (8B aligned): sp+0..7 tok_ms, sp+16..207 plain_buf */
    cmp     r0, #0
    beq     .Ltsrx_ret0
    cmp     r1, #0
    beq     .Ltsrx_ret0
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */

    bl      _ts_sync_from_node
    bl      mc_timesync_get_mode
    mov     r8, r0                  /* mode */

    ldrb    r6, [r5, #PKT_OFF_HEADER]
    lsrs    r7, r6, #MC_PH_TYPE_SHIFT
    ands    r7, r7, #MC_PH_TYPE_MASK

    cmp     r7, #MC_PT_GRP_DATA
    beq     .Ltsrx_grp_data
    cmp     r7, #MC_PT_ADVERT
    beq     .Ltsrx_advert
    cmp     r7, #MC_PT_RESPONSE
    beq     .Ltsrx_response
    cmp     r7, #MC_PT_PATH
    beq     .Ltsrx_path
    b       .Ltsrx_ret0

/* --- Case A: ADVERT (0x04) -> check FEAT1_TIME_SERVER (0x4000) --- */
.Ltsrx_advert:
    cmp     r8, #TIME_MODE_OFF
    beq     .Ltsrx_ret0
    ldrh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #103                /* 32 pub + 4 ts + 64 sig + 1 flags + 2 feat1 */
    blo     .Ltsrx_ret0
    subs    r0, r0, #100            /* app_len */
    add     r1, r5, #(PKT_OFF_PAYLOAD + 100)
    ldrb    r2, [r1, #0]            /* flags */
    tst     r2, #MC_ADV_FEAT1_MASK
    beq     .Ltsrx_ret0
    movs    r3, #1
    tst     r2, #MC_ADV_LATLON_MASK
    it      ne
    addne   r3, r3, #8
    adds    r12, r3, #2
    cmp     r12, r0
    bhi     .Ltsrx_ret0
    ldrb    r2, [r1, r3]
    adds    r3, r3, #1
    ldrb    r3, [r1, r3]
    orr     r2, r2, r3, lsl #8      /* feat1 u16 LE */
    tst     r2, #FEAT1_TIME_SERVER
    beq     .Ltsrx_ret0
    mov     r0, r4
    mov     r1, r5
    add     r2, r5, #PKT_OFF_PAYLOAD
    mov     r3, r2                  /* full 32B pub_key */
    bl      _ts_upsert_gw_route
    b       .Ltsrx_ret0

/* --- Case B: GRP_DATA (0x06) in #time channel (hash 0xE4) --- */
.Ltsrx_grp_data:
    ldrh    r6, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r6, #TIME_BEACON_MIN_RAW_LEN /* 1B hash + 2B mac + 96B (6 AES blocks) = 99 */
    blo     .Ltsrx_ret0
    cmp     r6, #MC_MAX_PACKET_PAYLOAD
    bhi     .Ltsrx_ret0
    ldrb    r0, [r5, #PKT_OFF_PAYLOAD]
    cmp     r0, #TIME_CHAN_HASH
    bne     .Ltsrx_ret0

    /* Decrypt using #time channel secret32 */
    ldr     r0, =.Ls_time_chan_secret32
    add     r1, sp, #16             /* plain_buf */
    add     r2, r5, #(PKT_OFF_PAYLOAD + 1)
    subs    r3, r6, #1
    bl      mc_mac_then_decrypt
    cmp     r0, #TIME_BEACON_PLAIN_LEN /* 94 bytes */
    blt     .Ltsrx_ret0

    /* Check beacon header: u16_le == 0xFF01 && len == 91 */
    ldrb    r0, [sp, #16]
    ldrb    r1, [sp, #17]
    orr     r0, r0, r1, lsl #8
    movw    r1, #TIME_BEACON_DATA_TYPE
    cmp     r0, r1
    bne     .Ltsrx_ret0
    ldrb    r0, [sp, #18]
    cmp     r0, #TIME_BEACON_PAYLOAD_LEN
    bne     .Ltsrx_ret0

    /* Select active server Ed25519 key (custom_key or nw.ommesh.ru TIME_KEYS[0]) */
    ldr     r9, =g_ts_ctx
    ldrb    r0, [r9, #18]
    cbnz    r0, 1f
    ldr     r1, =.Ls_time_server_pub32
    b       2f
1:  adds    r1, r9, #40
2:  add     r0, sp, #25             /* plain_buf + 9 = tok85 */
    movs    r2, #0                  /* beacon -> no expected nonce */
    mov     r3, sp                  /* &tok_ms */
    bl      mc_timesync_verify_token
    cmp     r0, #1
    bne     .Ltsrx_ret0

    /* Valid signed #time beacon! */
    movs    r0, #1
    strb    r0, [r9, #30]           /* beacon_heard = 1 */
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    str     r0, [r9, #32]           /* beacon_at_ms */

    cmp     r8, #TIME_MODE_OFF
    beq     .Ltsrx_ret1

    /* Record gateway prefix6 (sp+19..24) and incoming route */
    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #19
    movs    r3, #0
    bl      _ts_upsert_gw_route

    /* Compute airtime lag correction: air_ms * min(hops + 1, 8) */
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r1, r0, #MC_PH_ROUTE_MASK
    movs    r7, #0                  /* hops = 0 if direct */
    movs    r2, #2                  /* raw hdr + path_len = 2 */
    cmp     r1, #MC_ROUTE_TRANSPORT_FLOOD
    beq     1f
    cmp     r1, #MC_ROUTE_TRANSPORT_DIRECT
    bne     2f
1:  adds    r2, r2, #4
2:  ldrb    r3, [r5, #PKT_OFF_PATH_LEN]
    lsrs    r12, r3, #6
    adds    r12, r12, #1            /* hash_size */
    and     r3, r3, #MC_PATH_HASH_COUNT_MASK
    mul     r12, r3, r12            /* path_bytes */
    cmp     r1, #MC_ROUTE_FLOOD
    beq     3f
    cmp     r1, #MC_ROUTE_TRANSPORT_FLOOD
    bne     4f
3:  mov     r7, r3                  /* hops = path_hash_count */
4:  add     r1, r2, r12
    add     r1, r1, r6              /* raw_len */
    add     r0, r4, #NODE_OFF_RADIO
    bl      mc_radio_airtime_ms     /* r0 = air_ms */

    adds    r1, r7, #1              /* hops + 1 */
    cmp     r1, #TIME_MAX_CORRECTED_HOPS
    it      hi
    movhi   r1, #TIME_MAX_CORRECTED_HOPS
    mul     r0, r0, r1              /* lag_ms */

    ldr     r10, [sp, #0]           /* tok_lo */
    ldr     r11, [sp, #4]           /* tok_hi */
    adds    r10, r10, r0
    adc     r11, r11, #0            /* r11:r10 = est_ms */

    ldr     r2, [r9, #0]            /* cur_lo */
    ldr     r3, [r9, #4]            /* cur_hi */
    subs    r0, r2, r10
    str     r0, [r9, #36]           /* beacon_ahead_ms (low 32b for status) */

    /* Check est_ms >= cur_ms + TIME_MIN_STEP_MS (250 ms) */
    adds    r0, r2, #TIME_MIN_STEP_MS
    adcs    r1, r3, #0
    cmp     r11, r1
    blo     .Ltsrx_b_behind
    bhi     .Ltsrx_b_step
    cmp     r10, r0
    blo     .Ltsrx_b_behind

.Ltsrx_b_step:
    mov     r0, r10
    mov     r1, r11
    mov     r2, r4
    bl      _ts_commit_trusted
    cmp     r0, #0
    beq     .Ltsrx_ret1
    movs    r0, #1                  /* src_type = beacon */
    strb    r0, [r9, #20]
    strb    r7, [r9, #21]           /* src_hops */
    movs    r0, #0
    strh    r0, [r9, #22]
    add     r1, sp, #19
    adds    r2, r9, #24
    movs    r3, #0
5:  ldrb    r0, [r1, r3]; strb r0, [r2, r3]; adds r3, r3, #1; cmp r3, #6; blo 5b
    b       .Ltsrx_ret2

.Ltsrx_b_behind:
    /* Check cur_ms > est_ms + TIME_AHEAD_MS (60000 ms) */
    ldr     r0, =TIME_AHEAD_MS
    adds    r0, r10, r0
    adcs    r1, r11, #0
    cmp     r3, r1
    blo     .Ltsrx_b_approx
    bhi     .Ltsrx_b_ahead
    cmp     r2, r0
    bls     .Ltsrx_b_approx
.Ltsrx_b_ahead:
    cmp     r8, #TIME_MODE_AUTO
    bne     .Ltsrx_ret1
    movs    r0, #1
    strb    r0, [r9, #19]           /* ask_due = 1 */
    b       .Ltsrx_ret1

.Ltsrx_b_approx:
    ldrb    r0, [r9, #17]
    cmp     r0, #TIME_CLOCK_UNKNOWN
    bne     .Ltsrx_ret1
    movs    r0, #TIME_CLOCK_APPROX
    strb    r0, [r9, #17]
    b       .Ltsrx_ret1
    .ltorg

/* --- Case C: RESPONSE (0x01) or PATH (0x08) bundling RESPONSE --- */
.Ltsrx_response:
.Ltsrx_path:
    ldr     r10, =g_ts_pending
    ldrb    r0, [r10, #0]           /* pending.active */
    cmp     r0, #0
    beq     .Ltsrx_ret0

    ldrh    r6, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r6, #20
    blo     .Ltsrx_ret0
    cmp     r6, #MC_MAX_PACKET_PAYLOAD
    bhi     .Ltsrx_ret0

    /* dest_hash == node->pub_key[0] && src_hash == pending.gw_pub[0] */
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Ltsrx_ret0
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 1)]
    ldrb    r1, [r10, #20]
    cmp     r0, r1
    bne     .Ltsrx_ret0

    /* Decrypt with pending.secret32 (r10 + 52) */
    adds    r0, r10, #52
    add     r1, sp, #16             /* plain_buf */
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r6, #2
    bl      mc_mac_then_decrypt
    cmp     r0, #5
    blt     .Ltsrx_ret0

    add     r11, sp, #16            /* data ptr */
    mov     r8, r0                  /* data len */
    cmp     r7, #MC_PT_PATH
    bne     .Ltsrx_chk_ans

    /* Unwrap PATH: [path_len, path..., extra_type, extra...] */
    ldrb    r0, [r11, #0]
    lsrs    r1, r0, #6
    cmp     r1, #3
    beq     .Ltsrx_ret0
    adds    r1, r1, #1
    and     r0, r0, #MC_PATH_HASH_COUNT_MASK
    mul     r1, r0, r1
    cmp     r1, #MC_MAX_PATH_SIZE
    bhi     .Ltsrx_ret0
    adds    r1, r1, #1              /* offset of extra_type */
    cmp     r1, r8
    bhs     .Ltsrx_ret0
    ldrb    r0, [r11, r1]
    and     r0, r0, #0x0F
    cmp     r0, #MC_PT_RESPONSE
    bne     .Ltsrx_ret0
    adds    r1, r1, #1
    add     r11, r11, r1
    subs    r8, r8, r1
    cmp     r8, #5
    blt     .Ltsrx_ret0

.Ltsrx_chk_ans:
    /* Match u32 LE tag at r11[0..3] == pending.tag */
    ldrb    r0, [r11, #0]
    ldrb    r1, [r11, #1]; orr r0, r0, r1, lsl #8
    ldrb    r1, [r11, #2]; orr r0, r0, r1, lsl #16
    ldrb    r1, [r11, #3]; orr r0, r0, r1, lsl #24
    ldr     r1, [r10, #4]           /* pending.tag */
    cmp     r0, r1
    bne     .Ltsrx_ret0

    /* Matched pending request -> consume pending.active */
    movs    r0, #0
    strb    r0, [r10, #0]

    /* Check status == TIME_STATUS_READY (0) and remaining >= 85B token */
    ldrb    r0, [r11, #4]
    cmp     r0, #TIME_STATUS_READY
    bne     .Ltsrx_ret1
    cmp     r8, #(5 + TIME_TOKEN_LEN)
    blo     .Ltsrx_ret1

    /* Check RTT <= TIME_MAX_RTT_MS (30000 ms) */
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    ldr     r1, [r10, #8]           /* sent_ms */
    subs    r6, r0, r1              /* rtt_ms */
    ldr     r1, =TIME_MAX_RTT_MS
    cmp     r6, r1
    bhi     .Ltsrx_ret1

    /* Verify token with expected_nonce = pending.nonce (r10 + 12) */
    ldr     r9, =g_ts_ctx
    ldrb    r0, [r9, #18]
    cbnz    r0, 1f
    ldr     r1, =.Ls_time_server_pub32
    b       2f
1:  adds    r1, r9, #40
2:  adds    r0, r11, #5             /* tok85 */
    adds    r2, r10, #12            /* expected_nonce8 */
    mov     r3, sp                  /* &tok_ms */
    bl      mc_timesync_verify_token
    cmp     r0, #1
    bne     .Ltsrx_ret1

    /* est_ms = tok_ms + rtt_ms / 2 (may step forward OR backward!) */
    ldr     r0, [sp, #0]
    ldr     r1, [sp, #4]
    lsrs    r2, r6, #1
    adds    r0, r0, r2
    adc     r1, r1, #0
    mov     r2, r4
    bl      _ts_commit_trusted
    cmp     r0, #0
    beq     .Ltsrx_ret1

    movs    r0, #2                  /* src_type = answer */
    strb    r0, [r9, #20]
    ldrb    r0, [r10, #1]
    strb    r0, [r9, #21]           /* src_hops */
    strh    r6, [r9, #22]           /* last_rtt_ms */
    adds    r1, r10, #20
    adds    r2, r9, #24
    movs    r3, #0
3:  ldrb    r0, [r1, r3]; strb r0, [r2, r3]; adds r3, r3, #1; cmp r3, #6; blo 3b
    b       .Ltsrx_ret2

.Ltsrx_ret2:
    movs    r0, #2
    add     sp, sp, #212
    pop     {r4-r11, pc}
.Ltsrx_ret1:
    movs    r0, #1
    add     sp, sp, #212
    pop     {r4-r11, pc}
.Ltsrx_ret0:
    movs    r0, #0
    add     sp, sp, #212
    pop     {r4-r11, pc}
    .size mc_timesync_rx_packet, . - mc_timesync_rx_packet
    .ltorg

/* u32 mc_timesync_build_req(NodeState *node, Packet *out_pkt)
 * Picks best known gateway (fewest hops, then newest), builds encrypted
 * ANON_REQ (0x1E) [tag4 | 0x1E | reply_path_len | reply_path | nonce8],
 * sets zero-hop or reversed direct path, and arms g_ts_pending.
 * Returns 1 if packet built, 0 if no gateway known.
 */
    .global mc_timesync_build_req
    .type mc_timesync_build_req, %function
    .thumb_func
mc_timesync_build_req:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #140            /* 36+140=176 (8B aligned): sp+0..31 rng/sha, sp+32..127 plain */
    cmp     r0, #0
    beq     .Ltsreq_fail
    cmp     r1, #0
    beq     .Ltsreq_fail
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* out_pkt */

    ldr     r6, =g_ts_ctx
    ldrb    r7, [r6, #31]           /* gw_count */
    cmp     r7, #0
    beq     .Ltsreq_fail

    /* Resolve any unknown gateway pub_key from contacts/neighbors first */
    ldr     r8, =g_ts_gateways
    movs    r9, #0
.Ltsreq_res:
    cmp     r9, r7
    bhs     .Ltsreq_pick
    ldrb    r0, [r8, #6]            /* has_pub */
    cbnz    r0, 2f
    ldr     r12, =mc_companion_find_pub_by_prefix6
    cmp     r12, #0
    beq     2f
    mov     r0, r8
    adds    r1, r8, #8
    blx     r12
    cbz     r0, 2f
    movs    r0, #1
    strb    r0, [r8, #6]
2:  adds    r8, r8, #TS_GW_STRIDE
    adds    r9, r9, #1
    b       .Ltsreq_res

.Ltsreq_pick:
    /* Pick gateway with has_pub==1 && has_route==1, minimum hops, latest heard */
    ldr     r8, =g_ts_gateways
    movs    r9, #0                  /* best_ptr = NULL */
    movs    r10, #255               /* best_hops */
    movs    r11, #0                 /* idx */
.Ltsreq_plp:
    cmp     r11, r7
    bhs     .Ltsreq_picked
    ldrb    r0, [r8, #6]
    cbz     r0, .Ltsreq_pnxt
    ldrb    r0, [r8, #7]
    cbz     r0, .Ltsreq_pnxt
    ldrb    r1, [r8, #40]
    and     r1, r1, #MC_PATH_HASH_COUNT_MASK /* hops */
    cmp     r1, r10
    blo     .Ltsreq_pwin
    bne     .Ltsreq_pnxt
    cmp     r9, #0
    beq     .Ltsreq_pwin
    ldr     r2, [r8, #108]
    ldr     r3, [r9, #108]
    cmp     r2, r3
    bls     .Ltsreq_pnxt
.Ltsreq_pwin:
    mov     r9, r8
    mov     r10, r1
.Ltsreq_pnxt:
    adds    r8, r8, #TS_GW_STRIDE
    adds    r11, r11, #1
    b       .Ltsreq_plp

.Ltsreq_picked:
    cmp     r9, #0
    beq     .Ltsreq_fail

    /* Derive X25519 shared secret into g_ts_pending.secret32 */
    ldr     r8, =g_ts_pending
    add     r0, r4, #NODE_OFF_PRV_KEY
    adds    r1, r9, #8              /* gw.pub_key */
    adds    r2, r8, #52             /* pending.secret32 */
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Ltsreq_fail

    /* Generate 12 random bytes (4B tag + 8B nonce) via hal_rng_fill or SHA-256 fallback */
    ldr     r12, =hal_rng_fill
    cmp     r12, #0
    beq     .Ltsreq_prng
    mov     r0, sp
    movs    r1, #12
    blx     r12
    b       .Ltsreq_have_rng
.Ltsreq_prng:
    ldr     r0, [r8, #84]
    adds    r0, r0, #1
    str     r0, [r8, #84]
    add     r1, sp, #32
    str     r0, [r1, #0]
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    str     r0, [r1, #4]
    add     r2, r4, #NODE_OFF_PUB_KEY
    movs    r3, #0
1:  ldrb    r0, [r2, r3]; adds r12, r1, #8; strb r0, [r12, r3]; adds r3, r3, #1; cmp r3, #32; blo 1b
    mov     r0, r1
    movs    r1, #40
    mov     r2, sp
    bl      mc_sha256

.Ltsreq_have_rng:
    /* Build plaintext at sp+32: [tag4 | 0x1E | reply_path_len | reply_path[0..n] | nonce8] */
    add     r6, sp, #32
    ldr     r0, [sp, #0]
    cmp     r0, #0
    it      eq
    moveq   r0, #1
    str     r0, [r8, #4]            /* pending.tag */
    strb    r0, [r6, #0]
    lsrs    r1, r0, #8;  strb r1, [r6, #1]
    lsrs    r1, r0, #16; strb r1, [r6, #2]
    lsrs    r1, r0, #24; strb r1, [r6, #3]
    movs    r0, #ANON_REQ_TYPE_TIME
    strb    r0, [r6, #4]

    ldrb    r7, [r9, #40]           /* reply_path_len */
    strb    r7, [r6, #5]
    lsrs    r11, r7, #6
    adds    r11, r11, #1            /* hash_size */
    and     r10, r7, #MC_PATH_HASH_COUNT_MASK /* hops */
    mul     r2, r10, r11            /* path_bytes n */
    cmp     r2, #MC_MAX_PATH_SIZE
    it      hi
    movhi   r2, #MC_MAX_PATH_SIZE

    adds    r3, r9, #41             /* gw.path */
    adds    r12, r6, #6
    movs    r0, #0
2:  cmp     r0, r2
    bhs     3f
    ldrb    r1, [r3, r0]
    strb    r1, [r12, r0]
    adds    r0, r0, #1
    b       2b
3:  add     r12, r12, r2
    /* Append 8B nonce & save to pending.nonce (r8 + 12) */
    movs    r0, #0
4:  adds    r1, sp, #4
    ldrb    r1, [r1, r0]
    strb    r1, [r12, r0]
    adds    r3, r8, #12
    strb    r1, [r3, r0]
    adds    r0, r0, #1
    cmp     r0, #8
    blo     4b

    adds    r3, r2, #14             /* plain_len = 6 + n + 8 */

    /* Clear out_pkt header words */
    movs    r0, #0
    str     r0, [r5, #0]
    str     r0, [r5, #4]
    str     r0, [r5, #8]

    /* Encrypt into out_pkt->payload + 33 */
    adds    r0, r8, #52             /* pending.secret32 */
    add     r1, r5, #(PKT_OFF_PAYLOAD + 33)
    mov     r2, r6                  /* plain */
    bl      mc_encrypt_then_mac
    cmp     r0, #0
    beq     .Ltsreq_fail

    adds    r0, r0, #33             /* total payload_len */
    strh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r5, #PKT_OFF_HEADER]

    /* payload[0] = gw.pub_key[0]; payload[1..32] = node->pub_key[0..31] */
    ldrb    r0, [r9, #8]
    strb    r0, [r5, #PKT_OFF_PAYLOAD]
    add     r1, r4, #NODE_OFF_PUB_KEY
    add     r2, r5, #(PKT_OFF_PAYLOAD + 1)
    movs    r3, #0
5:  ldrb    r0, [r1, r3]; strb r0, [r2, r3]; adds r3, r3, #1; cmp r3, #32; blo 5b

    /* Direct path: 0 if hops==0, else reverse chunks of hash_size (r11) from gw.path */
    cmp     r10, #0
    bne     .Ltsreq_revpath
    movs    r0, #0
    strb    r0, [r5, #PKT_OFF_PATH_LEN]
    b       .Ltsreq_arm

.Ltsreq_revpath:
    strb    r7, [r5, #PKT_OFF_PATH_LEN]
    add     r1, r5, #PKT_OFF_PATH   /* dst */
    adds    r2, r9, #41             /* src = gw.path */
    movs    r0, #0                  /* k = 0..hops-1 */
.Ltsreq_rev_outer:
    cmp     r0, r10
    bhs     .Ltsreq_arm
    subs    r3, r10, #1
    subs    r3, r3, r0              /* src_idx = hops - 1 - k */
    mul     r3, r3, r11
    add     r3, r2, r3              /* src chunk */
    movs    r6, #0
6:  ldrb    r12, [r3, r6]
    strb    r12, [r1, r6]
    adds    r6, r6, #1
    cmp     r6, r11
    blo     6b
    add     r1, r1, r11
    adds    r0, r0, #1
    b       .Ltsreq_rev_outer

.Ltsreq_arm:
    /* Copy gw.pub_key to pending.gw_pub (r8 + 20), set sent_ms, hops, active=1 */
    adds    r1, r9, #8
    adds    r2, r8, #20
    movs    r3, #0
7:  ldrb    r0, [r1, r3]; strb r0, [r2, r3]; adds r3, r3, #1; cmp r3, #32; blo 7b
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    str     r0, [r8, #8]            /* sent_ms */
    strb    r10, [r8, #1]           /* hops */
    movs    r0, #1
    strb    r0, [r8, #0]            /* active = 1 */
    ldr     r1, =g_ts_ctx
    movs    r2, #0
    strb    r2, [r1, #19]           /* clear ask_due */

    movs    r0, #1
    add     sp, sp, #140
    pop     {r4-r11, pc}

.Ltsreq_fail:
    movs    r0, #0
    add     sp, sp, #140
    pop     {r4-r11, pc}
    .size mc_timesync_build_req, . - mc_timesync_build_req
    .ltorg

/* u32 mc_timesync_poll(NodeState *node, Packet *out_pkt) -> 1 if ANON_REQ built */
    .global mc_timesync_poll
    .type mc_timesync_poll, %function
    .thumb_func
mc_timesync_poll:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    ldr     r2, =g_ts_pending
    ldrb    r0, [r2, #0]
    cbz     r0, 1f
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    ldr     r1, [r2, #8]
    subs    r0, r0, r1
    ldr     r1, =TIME_MAX_RTT_MS
    cmp     r0, r1
    bls     2f
    movs    r0, #0
    strb    r0, [r2, #0]            /* expire timed-out request */
1:  ldr     r2, =g_ts_ctx
    ldrb    r0, [r2, #19]           /* ask_due */
    cbz     r0, 2f
    bl      mc_timesync_get_mode
    cmp     r0, #TIME_MODE_AUTO
    bne     2f
    mov     r0, r4
    mov     r1, r5
    pop     {r4-r5, lr}
    b       mc_timesync_build_req
2:  movs    r0, #0
    pop     {r4-r5, pc}
    .size mc_timesync_poll, . - mc_timesync_poll



/* ============================================================================
 * 4. ESP-NOW Bridge Codec (bridge.rs): MAGIC 0xC03E + Fletcher-16 + Secret XOR + Dedup
 * ============================================================================ */

/* u16 mc_fletcher16(const u8 *data, u32 len) -> (b << 8) | a */
    .global mc_fletcher16
    .type mc_fletcher16, %function
    .thumb_func
mc_fletcher16:
    push    {r4-r5, lr}
    movs    r2, #0                  /* a */
    movs    r3, #0                  /* b */
    movs    r4, #255
1:
    cbz     r1, 2f
    ldrb    r5, [r0], #1
    adds    r2, r2, r5
    cmp     r2, r4
    it      hs
    subhs   r2, r2, r4
    adds    r3, r3, r2
    cmp     r3, r4
    it      hs
    subhs   r3, r3, r4
    subs    r1, r1, #1
    b       1b
2:
    orr     r0, r2, r3, lsl #8
    pop     {r4-r5, pc}
    .size mc_fletcher16, . - mc_fletcher16

/* Local XOR helper: _br_xor(u8 *data, u32 len, const u8 *secret, u32 slen)
 * If secret == NULL, defaults to "LVSITANOS" (len 9).
 */
    .type _br_xor, %function
    .thumb_func
_br_xor:
    push    {r4-r6, lr}
    cbnz    r2, 1f
    ldr     r2, =.Ls_br_def_secret
    movs    r3, #9
1:
    cbz     r3, 3f                  /* empty secret -> no-op */
    movs    r4, #0                  /* i */
    movs    r5, #0                  /* j = i % slen */
2:
    cmp     r4, r1
    bhs     3f
    ldrb    r6, [r0, r4]
    ldrb    r12, [r2, r5]
    eor     r6, r6, r12
    strb    r6, [r0, r4]
    adds    r4, r4, #1
    adds    r5, r5, #1
    cmp     r5, r3
    it      hs
    movhs   r5, #0
    b       2b
3:
    pop     {r4-r6, pc}


/* i32 mc_bridge_wrap(SeenTable *seen_or_null, const u8 *secret, u32 secret_len,
 *                    const Packet *pkt, u8 *out250)
 * Args: r0=seen, r1=secret, r2=secret_len, r3=pkt, [sp+0]=out250
 * Returns frame length (4 + raw_len) or -1 if already seen or > 250 bytes.
 */
    .global mc_bridge_wrap
    .type mc_bridge_wrap, %function
    .thumb_func
mc_bridge_wrap:
    push    {r4-r9, lr}             /* 28 bytes -> out250 at [sp, #28] */
    sub     sp, sp, #268            /* sp+0..7: hash8, sp+8..263: raw255; 28+268=296 (8B aligned) */
    mov     r4, r0                  /* seen */
    mov     r5, r1                  /* secret */
    mov     r6, r2                  /* secret_len */
    mov     r7, r3                  /* pkt */
    ldr     r8, [sp, #296]          /* out250 (28 + 268) */

    /* Optional anti-loop dedup via SeenTable */
    cbz     r4, .Lbw_encode
    mov     r0, r7
    mov     r1, sp
    bl      mc_packet_hash
    mov     r0, r4
    mov     r1, sp
    bl      mc_seen_check_add
    cbnz    r0, .Lbw_err

.Lbw_encode:
    mov     r0, r7
    add     r1, sp, #8
    bl      mc_packet_encode
    cmp     r0, #0
    blt     .Lbw_err
    mov     r9, r0                  /* raw_len */
    adds    r0, r9, #4
    cmp     r0, #BRIDGE_MAX_FRAME
    bhi     .Lbw_err

    /* Fletcher-16 over raw[0..raw_len-1] */
    add     r0, sp, #8
    mov     r1, r9
    bl      mc_fletcher16

    /* Write MAGIC (0xC0, 0x3E) + Fletcher-16 BE + raw */
    movs    r1, #BRIDGE_MAGIC_HI; strb r1, [r8, #0]
    movs    r1, #BRIDGE_MAGIC_LO; strb r1, [r8, #1]
    lsrs    r1, r0, #8;           strb r1, [r8, #2]
    strb    r0, [r8, #3]

    add     r1, sp, #8
    adds    r2, r8, #4
    movs    r3, #0
1:
    cmp     r3, r9
    bhs     2f
    ldrb    r0, [r1, r3]
    strb    r0, [r2, r3]
    adds    r3, r3, #1
    b       1b
2:
    /* XOR out[2 .. 4+raw_len-1] with secret */
    adds    r0, r8, #2
    adds    r1, r9, #2
    mov     r2, r5
    mov     r3, r6
    bl      _br_xor

    adds    r0, r9, #4
    add     sp, sp, #268
    pop     {r4-r9, pc}

.Lbw_err:
    mov     r0, #-1
    add     sp, sp, #268
    pop     {r4-r9, pc}
    .size mc_bridge_wrap, . - mc_bridge_wrap


/* u32 mc_bridge_unwrap(SeenTable *seen_or_null, const u8 *secret, u32 secret_len,
 *                      const u8 *frame, u32 frame_len, Packet *out_pkt)
 * Args: r0=seen, r1=secret, r2=secret_len, r3=frame, [sp+0]=frame_len, [sp+4]=out_pkt
 * Returns 1 if valid & fresh, 0 otherwise.
 */
    .global mc_bridge_unwrap
    .type mc_bridge_unwrap, %function
    .thumb_func
mc_bridge_unwrap:
    push    {r4-r10, lr}            /* 32 bytes -> frame_len at +32, out_pkt at +36 */
    sub     sp, sp, #264            /* sp+0..7: hash8, sp+8..263: scratch; 32+264=296 (8B aligned) */
    mov     r4, r0                  /* seen */
    mov     r5, r1                  /* secret */
    mov     r6, r2                  /* secret_len */
    mov     r7, r3                  /* frame */
    ldr     r8, [sp, #296]          /* frame_len */
    ldr     r9, [sp, #300]          /* out_pkt */

    cmp     r8, #4
    blo     .Lbu_fail
    cmp     r8, #BRIDGE_MAX_FRAME
    bhi     .Lbu_fail
    ldrb    r0, [r7, #0]
    cmp     r0, #BRIDGE_MAGIC_HI
    bne     .Lbu_fail
    ldrb    r0, [r7, #1]
    cmp     r0, #BRIDGE_MAGIC_LO
    bne     .Lbu_fail

    /* Copy frame[2..frame_len-1] to sp+8 and XOR with secret */
    subs    r10, r8, #2             /* payload+sum len */
    add     r0, sp, #8
    adds    r1, r7, #2
    movs    r2, #0
1:
    cmp     r2, r10
    bhs     2f
    ldrb    r3, [r1, r2]
    strb    r3, [r0, r2]
    adds    r2, r2, #1
    b       1b
2:
    add     r0, sp, #8
    mov     r1, r10
    mov     r2, r5
    mov     r3, r6
    bl      _br_xor

    /* Verify Fletcher-16 BE */
    add     r0, sp, #10             /* raw bytes */
    subs    r1, r8, #4              /* raw len */
    bl      mc_fletcher16
    ldrb    r1, [sp, #8]
    ldrb    r2, [sp, #9]
    orr     r1, r2, r1, lsl #8
    cmp     r0, r1
    bne     .Lbu_fail

    /* Parse wire packet */
    add     r0, sp, #10
    subs    r1, r8, #4
    mov     r2, r9
    bl      mc_packet_parse
    cmp     r0, #1
    bne     .Lbu_fail

    /* Optional anti-loop dedup */
    cbz     r4, .Lbu_ok
    mov     r0, r9
    mov     r1, sp
    bl      mc_packet_hash
    mov     r0, r4
    mov     r1, sp
    bl      mc_seen_check_add
    cbnz    r0, .Lbu_fail

.Lbu_ok:
    movs    r0, #1
    add     sp, sp, #264
    pop     {r4-r10, pc}
.Lbu_fail:
    movs    r0, #0
    add     sp, sp, #264
    pop     {r4-r10, pc}
    .size mc_bridge_unwrap, . - mc_bridge_unwrap


/* ============================================================================
 * 5. Uplink: MQTT 3.1.1, WebSocket RFC 6455, Base64url + Ed25519 JWT (uplink.rs)
 * ============================================================================ */

/* Local helper: strlen(r0) -> r0 */
    .type _up_strlen, %function
    .thumb_func
_up_strlen:
    movs    r1, #0
1:
    ldrb    r2, [r0, r1]
    cbz     r2, 2f
    adds    r1, r1, #1
    b       1b
2:
    mov     r0, r1
    bx      lr

/* Local helper: encode MQTT remaining length r0 into dst r1 -> r0 = bytes written (1..4) */
    .type _mqtt_put_remlen, %function
    .thumb_func
_mqtt_put_remlen:
    movs    r2, #0
1:
    and     r3, r0, #0x7F
    lsrs    r0, r0, #7
    cbz     r0, 2f
    orr     r3, r3, #0x80
2:
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r0, #0
    bne     1b
    mov     r0, r2
    bx      lr

/* Local helper: write MQTT UTF-8 string (BE16 len + bytes): r0=dst, r1=src, r2=len -> r0=new_dst */
    .type _mqtt_put_str, %function
    .thumb_func
_mqtt_put_str:
    lsrs    r3, r2, #8
    strb    r3, [r0], #1
    strb    r2, [r0], #1
    cbz     r2, 2f
1:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     1b
2:
    bx      lr


/* u32 mc_mqtt_encode_connect(const u8 *client_id, const u8 *user, const u8 *pass,
 *                            u16 keepalive, u8 *out, u32 out_cap)
 * Args: r0=client_id, r1=user, r2=pass, r3=keepalive, [sp+0]=out, [sp+4]=out_cap
 * Returns total encoded length, or 0 if buffer too small.
 */
    .global mc_mqtt_encode_connect
    .type mc_mqtt_encode_connect, %function
    .thumb_func
mc_mqtt_encode_connect:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #12             /* sp+0: pass_len, sp+4: total_len; 36+12=48 (8B aligned) */
    /* Incoming stack args are now at sp+48 (out) and sp+52 (out_cap) */
    mov     r4, r0                  /* client_id */
    mov     r5, r1                  /* user */
    mov     r6, r2                  /* pass */
    mov     r7, r3                  /* keepalive */
    ldr     r8, [sp, #48]           /* out */
    ldr     r9, [sp, #52]           /* out_cap */

    mov     r0, r4; bl _up_strlen; mov r10, r0 /* cid_len */
    mov     r0, r5; bl _up_strlen; mov r11, r0 /* user_len */
    mov     r0, r6; bl _up_strlen
    str     r0, [sp, #0]            /* save pass_len */

    /* body_len = 10 + (2+cid_len) + (2+user_len) + (2+pass_len) */
    add     r1, r10, r11
    add     r1, r1, r0
    adds    r1, r1, #16             /* r1 = body_len */

    /* Compute remlen size (1..4) */
    movs    r2, #1
    cmp     r1, #128;   it hs; movhs r2, #2
    cmp     r1, #16384; it hs; movhs r2, #3
    adds    r3, r1, r2
    adds    r3, r3, #1              /* total_len */
    cmp     r3, r9
    bhi     .Lmc_too_small
    str     r3, [sp, #4]            /* save total_len */

    /* Fixed header: 0x10 + remlen */
    movs    r0, #0x10
    strb    r0, [r8, #0]
    mov     r0, r1                  /* body_len */
    adds    r1, r8, #1
    bl      _mqtt_put_remlen        /* r0 = remlen_sz */
    adds    r0, r8, #1
    add     r0, r0, r2              /* dst = out + 1 + remlen_sz (r2 preserved? No, reload!) */
    /* Recompute safely: out + 1 + remlen_sz where r0 was remlen_sz before overwrite! */
    b       .Lmc_recompute_dst
.Lmc_too_small:
    movs    r0, #0
    add     sp, sp, #12
    pop     {r4-r11, pc}

.Lmc_recompute_dst:
    /* Easier: compute dst = out + total_len - body_len */
    ldr     r0, [sp, #0]            /* pass_len */
    add     r1, r10, r11
    add     r1, r1, r0
    adds    r1, r1, #16             /* body_len */
    ldr     r2, [sp, #4]            /* total_len */
    sub     r2, r2, r1              /* hdr_len */
    add     r0, r8, r2              /* r0 = dst ptr */

    /* Variable header: [0x00, 0x04, 'M','Q','T','T', 0x04, 0xC2, ka_hi, ka_lo] */
    movs    r1, #0x00; strb r1, [r0], #1
    movs    r1, #0x04; strb r1, [r0], #1
    movs    r1, #'M';  strb r1, [r0], #1
    movs    r1, #'Q';  strb r1, [r0], #1
    movs    r1, #'T';  strb r1, [r0], #1
    movs    r1, #'T';  strb r1, [r0], #1
    movs    r1, #0x04; strb r1, [r0], #1 /* MQTT 3.1.1 */
    movs    r1, #0xC2; strb r1, [r0], #1 /* CleanSession | Username | Password */
    lsrs    r1, r7, #8; strb r1, [r0], #1
    strb    r7, [r0], #1

    /* Payload strings: client_id, user, pass */
    mov     r1, r4; mov r2, r10; bl _mqtt_put_str
    mov     r1, r5; mov r2, r11; bl _mqtt_put_str
    mov     r1, r6; ldr r2, [sp, #0]; bl _mqtt_put_str

    ldr     r0, [sp, #4]            /* total_len */
    add     sp, sp, #12
    pop     {r4-r11, pc}
    .size mc_mqtt_encode_connect, . - mc_mqtt_encode_connect


/* u32 mc_mqtt_encode_publish(const u8 *topic, const u8 *payload, u32 pay_len,
 *                            u32 qos_retain_id, u8 *out, u32 out_cap)
 * Args: r0=topic(NUL), r1=payload, r2=pay_len,
 *       r3 = (qos & 3) | ((retain & 1) << 2) | (pkt_id << 16),
 *       [sp+0]=out, [sp+4]=out_cap
 * Exact match to uplink.rs::mqtt::publish.
 */
    .global mc_mqtt_encode_publish
    .type mc_mqtt_encode_publish, %function
    .thumb_func
mc_mqtt_encode_publish:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #12             /* 48 bytes -> [sp+48]=out, [sp+52]=out_cap */
    mov     r4, r0                  /* topic */
    mov     r5, r1                  /* payload */
    mov     r6, r2                  /* pay_len */
    mov     r7, r3                  /* packed qos_retain_id */
    ldr     r8, [sp, #48]           /* out */
    ldr     r9, [sp, #52]           /* out_cap */

    mov     r0, r4
    bl      _up_strlen
    mov     r10, r0                 /* topic_len */

    and     r11, r7, #3             /* qos */
    /* body_len = 2 + topic_len + (qos>0 ? 2 : 0) + pay_len */
    adds    r1, r10, #2
    cmp     r11, #0
    it      ne
    addne   r1, r1, #2
    add     r1, r1, r6              /* r1 = body_len */

    /* remlen size */
    movs    r2, #1
    cmp     r1, #128;   it hs; movhs r2, #2
    cmp     r1, #16384; it hs; movhs r2, #3
    adds    r3, r1, r2
    adds    r3, r3, #1              /* total_len */
    cmp     r3, r9
    bhi     .Lmp_err
    str     r3, [sp, #0]            /* save total_len */

    /* Fixed header byte: 0x30 | (qos << 1) | retain */
    lsls    r0, r11, #1
    orr     r0, r0, #0x30
    tst     r7, #4                  /* retain bit */
    it      ne
    orrne   r0, r0, #1
    strb    r0, [r8, #0]

    /* Encode remaining length */
    mov     r0, r1                  /* body_len */
    adds    r1, r8, #1
    bl      _mqtt_put_remlen        /* r0 = remlen_sz */
    adds    r0, r0, #1
    add     r0, r8, r0              /* dst ptr */

    /* Topic string */
    mov     r1, r4
    mov     r2, r10
    bl      _mqtt_put_str

    /* Optional Packet Identifier (BE16) if qos > 0 */
    cmp     r11, #0
    beq     .Lmp_pay
    lsrs    r1, r7, #24             /* pkt_id hi */
    strb    r1, [r0], #1
    lsrs    r1, r7, #16             /* pkt_id lo */
    strb    r1, [r0], #1

.Lmp_pay:
    mov     r1, r5
    mov     r2, r6
    cbz     r2, .Lmp_done
1:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     1b

.Lmp_done:
    ldr     r0, [sp, #0]
    add     sp, sp, #12
    pop     {r4-r11, pc}

.Lmp_err:
    movs    r0, #0
    add     sp, sp, #12
    pop     {r4-r11, pc}
    .size mc_mqtt_encode_publish, . - mc_mqtt_encode_publish


/* u32 mc_ws_frame_encode(u8 opcode, const u8 *payload, u32 pay_len,
 *                        const u8 *mask4, u8 *out, u32 out_cap)
 * Args: r0=opcode, r1=payload, r2=pay_len, r3=mask4, [sp+0]=out, [sp+4]=out_cap
 * RFC 6455 masked client frame (FIN=1, MASK=1). Exact match to uplink.rs::ws::frame.
 */
    .global mc_ws_frame_encode
    .type mc_ws_frame_encode, %function
    .thumb_func
mc_ws_frame_encode:
    push    {r4-r9, lr}             /* 28 bytes -> [sp+28]=out, [sp+32]=out_cap */
    mov     r4, r0                  /* opcode */
    mov     r5, r1                  /* payload */
    mov     r6, r2                  /* pay_len */
    mov     r7, r3                  /* mask4 */
    ldr     r8, [sp, #28]           /* out */
    ldr     r9, [sp, #32]           /* out_cap */

    /* Compute header size: 6 (<126), 8 (126..65535), 14 (>=65536) */
    movs    r0, #6
    cmp     r6, #126
    blo     1f
    movw    r1, #0xFFFF
    cmp     r6, r1
    bls     2f
    movs    r0, #14
    b       1f
2:
    movs    r0, #8
1:
    adds    r1, r0, r6              /* total_len */
    cmp     r1, r9
    bhi     .Lws_err

    /* Byte 0: 0x80 | (opcode & 0x0F) */
    and     r2, r4, #0x0F
    orr     r2, r2, #0x80
    strb    r2, [r8, #0]
    adds    r3, r8, #1              /* cursor */

    /* Length field with MASK bit (0x80) */
    cmp     r6, #126
    bhs     .Lws_len16
    orr     r2, r6, #0x80
    strb    r2, [r3], #1
    b       .Lws_mask
.Lws_len16:
    movw    r2, #0xFFFF
    cmp     r6, r2
    bhi     .Lws_len64
    movs    r2, #(0x80 | 126)
    strb    r2, [r3], #1
    lsrs    r2, r6, #8; strb r2, [r3], #1
    strb    r6, [r3], #1
    b       .Lws_mask
.Lws_len64:
    movs    r2, #(0x80 | 127)
    strb    r2, [r3], #1
    movs    r2, #0
    strb    r2, [r3], #1; strb r2, [r3], #1; strb r2, [r3], #1; strb r2, [r3], #1
    lsrs    r2, r6, #24; strb r2, [r3], #1
    lsrs    r2, r6, #16; strb r2, [r3], #1
    lsrs    r2, r6, #8;  strb r2, [r3], #1
    strb    r6, [r3], #1

.Lws_mask:
    /* Write 4-byte mask */
    ldrb    r2, [r7, #0]; strb r2, [r3], #1
    ldrb    r2, [r7, #1]; strb r2, [r3], #1
    ldrb    r2, [r7, #2]; strb r2, [r3], #1
    ldrb    r2, [r7, #3]; strb r2, [r3], #1

    /* Masked payload: payload[i] ^ mask4[i & 3] */
    movs    r0, #0
.Lws_pay:
    cmp     r0, r6
    bhs     .Lws_done
    ldrb    r2, [r5, r0]
    and     r4, r0, #3
    ldrb    r4, [r7, r4]
    eor     r2, r2, r4
    strb    r2, [r3], #1
    adds    r0, r0, #1
    b       .Lws_pay

.Lws_done:
    mov     r0, r1                  /* total_len */
    pop     {r4-r9, pc}
.Lws_err:
    movs    r0, #0
    pop     {r4-r9, pc}
    .size mc_ws_frame_encode, . - mc_ws_frame_encode


/* Local helper: base64url encode (no '=' padding): r0=src, r1=len, r2=dst -> r0=out_len */
    .type _b64url_encode, %function
    .thumb_func
_b64url_encode:
    push    {r4-r8, lr}
    mov     r4, r0                  /* src */
    mov     r5, r1                  /* remaining */
    mov     r6, r2                  /* dst */
    mov     r7, r2                  /* dst_start */
    ldr     r8, =.Ls_b64url_tbl

.Lb64_loop:
    cmp     r5, #0
    beq     .Lb64_done
    ldrb    r0, [r4], #1            /* b0 */
    movs    r1, #0                  /* b1 */
    movs    r2, #0                  /* b2 */
    cmp     r5, #1
    beq     .Lb64_1
    ldrb    r1, [r4], #1
    cmp     r5, #2
    beq     .Lb64_2
    ldrb    r2, [r4], #1
    subs    r5, r5, #3

    /* 3 bytes -> 4 chars */
    lsrs    r3, r0, #2
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r0, #3
    orr     r3, r1, r3, lsl #8
    lsrs    r3, r3, #4
    and     r3, r3, #63
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r1, #15
    lsls    r3, r3, #2
    orr     r3, r3, r2, lsr #6
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r2, #63
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    b       .Lb64_loop

.Lb64_2:
    /* 2 bytes -> 3 chars */
    lsrs    r3, r0, #2
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r0, #3
    orr     r3, r1, r3, lsl #8
    lsrs    r3, r3, #4
    and     r3, r3, #63
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r1, #15
    lsls    r3, r3, #2
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    b       .Lb64_done

.Lb64_1:
    /* 1 byte -> 2 chars */
    lsrs    r3, r0, #2
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r0, #3
    lsls    r3, r3, #4
    ldrb    r3, [r8, r3]; strb r3, [r6], #1

.Lb64_done:
    subs    r0, r6, r7
    pop     {r4-r8, pc}

/* Local helper: append uppercase hex bytes (r0=dst, r1=src, r2=len) -> r0=new_dst */
    .type _jwt_put_hex, %function
    .thumb_func
_jwt_put_hex:
    push    {r4-r5, lr}
    ldr     r4, =.Ls_jwt_hex
1:
    cbz     r2, 2f
    ldrb    r3, [r1], #1
    lsrs    r5, r3, #4
    ldrb    r5, [r4, r5]; strb r5, [r0], #1
    and     r5, r3, #15
    ldrb    r5, [r4, r5]; strb r5, [r0], #1
    subs    r2, r2, #1
    b       1b
2:
    pop     {r4-r5, pc}

/* Local helper: append NUL-term string (r0=dst, r1=src) -> r0=new_dst */
    .type _jwt_put_str, %function
    .thumb_func
_jwt_put_str:
1:
    ldrb    r2, [r1], #1
    cbz     r2, 2f
    strb    r2, [r0], #1
    b       1b
2:
    bx      lr

/* Local helper: append unsigned decimal u32 (r0=dst, r1=val) -> r0=new_dst */
    .type _jwt_put_u32, %function
    .thumb_func
_jwt_put_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10
    cbnz    r1, 1f
    movs    r2, #'0'
    strb    r2, [r0], #1
    b       3f
1:
    udiv    r2, r1, r6
    mls     r3, r2, r6, r1
    adds    r3, r3, #'0'
    strb    r3, [r4, r5]
    adds    r5, r5, #1
    mov     r1, r2
    cmp     r1, #0
    bne     1b
2:
    subs    r5, r5, #1
    ldrb    r2, [r4, r5]
    strb    r2, [r0], #1
    cmp     r5, #0
    bne     2b
3:
    add     sp, sp, #16
    pop     {r4-r6, pc}


/* ----------------------------------------------------------------------------
 * u32 mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32, const u8 *aud_str,
 *                          u32 iat_sec, u8 *out, u32 out_cap)
 * Args: r0=prv64, r1=pub32, r2=aud_str, r3=iat_sec, [sp+0]=out, [sp+4]=out_cap
 * Exact match to uplink.rs::jwt:
 *   b64url({"alg":"Ed25519","typ":"JWT"}) . b64url(payload_json) . UPPER_HEX(ed25519_sig)
 * Returns total JWT length (or 0 on overflow).
 * ---------------------------------------------------------------------------- */
    .global mc_jwt_build_ed25519
    .type mc_jwt_build_ed25519, %function
    .thumb_func
mc_jwt_build_ed25519:
    push    {r4-r11, lr}            /* 36 bytes */
    /* Stack layout (332 bytes -> 36+332=368, 8B aligned):
     *   [sp + 0..7]     arg5 slot for mc_ed25519_sign
     *   [sp + 8..71]    sig64 (64B)
     *   [sp + 72..327]  payload_json (256B)
     */
    sub     sp, sp, #332
    /* Incoming args at sp+368 (out) and sp+372 (out_cap) */
    mov     r4, r0                  /* prv64 */
    mov     r5, r1                  /* pub32 */
    mov     r6, r2                  /* aud_str */
    mov     r7, r3                  /* iat_sec */
    ldr     r8, [sp, #368]          /* out */
    ldr     r9, [sp, #372]          /* out_cap */

    /* 1. Build payload JSON into sp+72 */
    add     r0, sp, #72
    ldr     r1, =.Ls_jwt_p1         /* {"publicKey":" */
    bl      _jwt_put_str
    mov     r1, r5
    movs    r2, #MC_PUB_KEY_SIZE
    bl      _jwt_put_hex
    ldr     r1, =.Ls_jwt_p2         /* ","aud":" */
    bl      _jwt_put_str
    mov     r1, r6
    bl      _jwt_put_str
    ldr     r1, =.Ls_jwt_p3         /* ","iat": */
    bl      _jwt_put_str
    mov     r1, r7
    bl      _jwt_put_u32
    ldr     r1, =.Ls_jwt_p4         /* ,"exp": */
    bl      _jwt_put_str
    ldr     r1, =JWT_LIFETIME_SECS
    add     r1, r7, r1
    bl      _jwt_put_u32
    movs    r1, #'}'
    strb    r1, [r0], #1

    add     r1, sp, #72
    subs    r10, r0, r1             /* r10 = json_len */

    /* Check out_cap >= 40 + ((json_len + 2)/3)*4 + 129 */
    adds    r0, r10, #2
    movs    r1, #3
    udiv    r0, r0, r1
    lsls    r0, r0, #2
    adds    r0, r0, #169            /* 40 + 129 */
    cmp     r0, r9
    bhi     .Ljwt_err

    /* 2. Copy fixed 39-byte b64url header + '.' into out[0..39] */
    mov     r0, r8
    ldr     r1, =.Ls_jwt_hdr_b64
    bl      _jwt_put_str
    movs    r1, #'.'
    strb    r1, [r0], #1            /* out + 40 */

    /* 3. Base64url-encode JSON payload into out + 40 */
    mov     r2, r0                  /* dst = out + 40 */
    add     r0, sp, #72             /* src = payload_json */
    mov     r1, r10                 /* len */
    bl      _b64url_encode          /* r0 = b64_len */
    adds    r11, r0, #40            /* r11 = signed_len = 40 + b64_len */

    /* 4. Sign out[0..signed_len-1] via real mc_ed25519_sign */
    add     r0, sp, #8              /* sig64 */
    str     r0, [sp, #0]            /* 5th arg */
    mov     r0, r4                  /* prv64 */
    mov     r1, r5                  /* pub32 */
    mov     r2, r8                  /* msg = out */
    mov     r3, r11                 /* msg_len = signed_len */
    bl      mc_ed25519_sign

    /* 5. Append '.' + 128 uppercase hex chars of sig64 */
    add     r0, r8, r11
    movs    r1, #'.'
    strb    r1, [r0], #1
    add     r1, sp, #8
    movs    r2, #MC_SIGNATURE_SIZE
    bl      _jwt_put_hex

    subs    r0, r0, r8              /* total JWT length */
    cmp     r0, r9
    bhs     1f
    movs    r1, #0
    strb    r1, [r8, r0]            /* NUL terminate if room */
1:
    add     sp, sp, #332
    pop     {r4-r11, pc}

.Ljwt_err:
    movs    r0, #0
    add     sp, sp, #332
    pop     {r4-r11, pc}
    .size mc_jwt_build_ed25519, . - mc_jwt_build_ed25519


    .section .rodata
.Ls_rm_post:        .asciz "room.post"
.Ls_rm_setrep:      .asciz "set repeat on"
.Ls_rm_nbr:         .asciz "neighbors"
.Ls_rm_role:        .asciz "get role"
.Ls_rm_ok:          .asciz "OK"
.Ls_rm_empty:       .asciz "ERR empty message"
.Ls_rm_rep_err:     .asciz "ERR - repeat now deprecated"
.Ls_rm_notsup:      .asciz "not supported"
.Ls_rm_role_resp:   .asciz "> room_server"
.Ls_ts_ctx:         .ascii "meshcore-time/1"
    .balign 4
/* SHA-256("#time")[0..16] padded with 16 zero bytes for 32B HMAC-SHA256 secret */
.Ls_time_chan_secret32:
    .byte 0x5d, 0x13, 0x04, 0x3d, 0x9a, 0x5e, 0x61, 0xbc
    .byte 0x61, 0xae, 0xb6, 0x32, 0x08, 0xf5, 0xc6, 0x4e
    .zero 16
/* Built-in nw.ommesh.ru Ed25519 time server public key (key_id = be02833c) */
.Ls_time_server_pub32:
    .byte 0x98, 0xe9, 0x6c, 0x7e, 0x4b, 0xa3, 0x76, 0xea
    .byte 0xa8, 0x19, 0xd9, 0xac, 0xc4, 0x6a, 0xc4, 0x30
    .byte 0x6a, 0xe0, 0xf9, 0xdb, 0x9e, 0xbd, 0x7d, 0x7c
    .byte 0x01, 0x3d, 0xd7, 0xc2, 0xf1, 0xfe, 0x65, 0x80
.Ls_br_def_secret:  .ascii "LVSITANOS"
.Ls_b64url_tbl:     .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
.Ls_jwt_hex:        .ascii "0123456789ABCDEF"
.Ls_jwt_hdr_b64:    .asciz "eyJhbGciOiJFZDI1NTE5IiwidHlwIjoiSldUIn0"
.Ls_jwt_p1:         .asciz "{\"publicKey\":\""
.Ls_jwt_p2:         .asciz "\",\"aud\":\""
.Ls_jwt_p3:         .asciz "\",\"iat\":"
.Ls_jwt_p4:         .asciz ",\"exp\":"

    .section .bss.timesync_live, "aw", %nobits
    .balign 8
    .global g_ts_ctx
g_ts_ctx:           .space 72
g_ts_gateways:      .space (TS_GW_MAX * TS_GW_STRIDE)
g_ts_pending:       .space 92

