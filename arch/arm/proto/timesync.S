/* ============================================================================
 * MeshCore-RS Phase 2 — ARM Cortex-M4F (Thumb-2) Signed Network Time Sync
 * Split from arch/arm/proto/region_room.S for modular navigation.
 * ============================================================================ */

    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .text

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
    .weak mc_timeserve_on_beacon_heard

#include "proto_consts.inc"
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
    ldr     r12, =mc_timeserve_on_beacon_heard
    cmp     r12, #0
    beq     1f
    mov     r0, r4
    add     r1, sp, #19
    blx     r12
1:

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


    .section .rodata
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

    .section .bss.timesync_live, "aw", %nobits
    .balign 8
    .global g_ts_ctx
g_ts_ctx:           .space 72
g_ts_gateways:      .space (TS_GW_MAX * TS_GW_STRIDE)
g_ts_pending:       .space 92
