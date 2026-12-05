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

/* Local bounded writers operating on (r8=resp, r10=pos, r9=cap) */
    .type _rr_putc, %function
    .thumb_func
_rr_putc:
    cmp     r10, r9
    bhs     1f
    strb    r0, [r8, r10]
    add     r10, r10, #1
1:  bx      lr

    .type _rr_puts, %function
    .thumb_func
_rr_puts:
    push    {r4, lr}
    mov     r4, r0
1:  ldrb    r0, [r4], #1
    cbz     r0, 2f
    bl      _rr_putc
    b       1b
2:  pop     {r4, pc}

    .type _rr_put_u32, %function
    .thumb_func
_rr_put_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    movs    r4, #0
    movs    r5, #10
    cmp     r0, #0
    bne     1f
    movs    r0, #'0'
    bl      _rr_putc
    b       3f
1:  cbz     r0, 2f
    udiv    r6, r0, r5
    mls     r1, r6, r5, r0
    adds    r1, r1, #'0'
    strb    r1, [sp, r4]
    adds    r4, r4, #1
    mov     r0, r6
    b       1b
2:  cbz     r4, 3f
    subs    r4, r4, #1
    ldrb    r0, [sp, r4]
    bl      _rr_putc
    b       2b
3:  add     sp, sp, #16
    pop     {r4-r6, pc}

/* u32 mc_room_cli(RoomState *r, u32 now_sec, const u8 *cmd, u32 cmd_len, u8 *resp, u32 resp_cap)
 * Args: r0=r, r1=now_sec, r2=cmd, r3=cmd_len, [sp+0]=resp, [sp+4]=resp_cap
 * Returns response byte length, or 0 if not a room-specific CLI command.
 */
    .global mc_room_cli
    .type mc_room_cli, %function
    .thumb_func
mc_room_cli:
    push    {r4-r10, lr}            /* 32 bytes (8B aligned) -> [sp+32]=resp, [sp+36]=resp_cap */
    mov     r4, r0                  /* room */
    mov     r5, r1                  /* now_sec */
    mov     r6, r2                  /* cmd */
    mov     r7, r3                  /* cmd_len */
    ldr     r8, [sp, #32]           /* resp */
    ldr     r9, [sp, #36]           /* resp_cap */
    movs    r10, #0                 /* pos */

    /* 1. "room.post" */
    mov     r0, r6
    mov     r1, r7
    ldr     r2, =.Ls_rm_post
    bl      _rr_starts
    cbz     r0, .Lrc_chk_stats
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
    pop     {r4-r10, pc}

.Lrc_empty_post:
    ldr     r0, =.Ls_rm_empty
    mov     r1, r8
    mov     r2, r9
    bl      _rr_copy_cstr
    pop     {r4-r10, pc}

    /* 2. "room.stats" -> "posts=<N> pushes=<M>" */
.Lrc_chk_stats:
    mov     r0, r6
    mov     r1, r7
    ldr     r2, =.Ls_rm_stats
    bl      _rr_starts
    cbz     r0, .Lrc_chk_clear
    ldr     r0, =.Ls_rm_posts_pfx
    bl      _rr_puts
    ldr     r0, [r4, #ROOM_OFF_POST_COUNT]
    bl      _rr_put_u32
    ldr     r0, =.Ls_rm_pushes_pfx
    bl      _rr_puts
    ldr     r0, [r4, #ROOM_OFF_PUSH_COUNT]
    bl      _rr_put_u32
    mov     r0, r10
    pop     {r4-r10, pc}

    /* 3. "room.clear" -> reset next_post/post_count and zero post ring, reply "OK" */
.Lrc_chk_clear:
    mov     r0, r6
    mov     r1, r7
    ldr     r2, =.Ls_rm_clear
    bl      _rr_starts
    cbz     r0, .Lrc_chk_disc
    movs    r0, #0
    str     r0, [r4, #ROOM_OFF_NEXT_POST]
    str     r0, [r4, #ROOM_OFF_POST_COUNT]
    add     r1, r4, #ROOM_OFF_POSTS
    movw    r2, #(ROOM_POST_MAX * ROOM_POST_STRIDE)
1:  cbz     r2, 2f
    str     r0, [r1], #4
    subs    r2, r2, #4
    b       1b
2:  ldr     r0, =.Ls_rm_ok
    mov     r1, r8
    mov     r2, r9
    bl      _rr_copy_cstr
    pop     {r4-r10, pc}

    /* 4. "discover.neighbors" -> "Unknown command" */
.Lrc_chk_disc:
    mov     r0, r6
    mov     r1, r7
    ldr     r2, =.Ls_rm_disc_nbr
    bl      _rr_starts
    cbz     r0, .Lrc_chk_rep
    ldr     r0, =.Ls_rm_unk
    mov     r1, r8
    mov     r2, r9
    bl      _rr_copy_cstr
    pop     {r4-r10, pc}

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
    pop     {r4-r10, pc}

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
    pop     {r4-r10, pc}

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
    pop     {r4-r10, pc}

.Lrc_none:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_room_cli, . - mc_room_cli


    .section .rodata
.Ls_rm_post:        .asciz "room.post"
.Ls_rm_stats:       .asciz "room.stats"
.Ls_rm_clear:       .asciz "room.clear"
.Ls_rm_disc_nbr:    .asciz "discover.neighbors"
.Ls_rm_setrep:      .asciz "set repeat on"
.Ls_rm_nbr:         .asciz "neighbors"
.Ls_rm_role:        .asciz "get role"
.Ls_rm_ok:          .asciz "OK"
.Ls_rm_empty:       .asciz "ERR empty message"
.Ls_rm_posts_pfx:   .asciz "posts="
.Ls_rm_pushes_pfx:  .asciz " pushes="
.Ls_rm_unk:         .asciz "Unknown command"
.Ls_rm_rep_err:     .asciz "ERR - repeat now deprecated"
.Ls_rm_notsup:      .asciz "not supported"
.Ls_rm_role_resp:   .asciz "> room_server"
